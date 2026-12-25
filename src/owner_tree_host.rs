// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal owner-tree host transaction. Not part of the C/Pascal SDK.
use super::{reserve_generation, RuneHost, State, DOCUMENT_GENERATIONS};
#[cfg(any(windows, target_os = "linux"))]
use super::{GuiClient, ViewStamp};
use crate::data_nav::{
    owner::{Scope, Version},
    owner_tree::{self, wire::Update, BufferedPreparation, PreparedModel, Publication, Resolved},
    Spec,
};
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL};
use std::sync::Arc;

#[derive(Clone, Debug)]
pub(crate) struct TreeState {
    pub version: Version,
    pub scope: Scope,
    pub source: Arc<Resolved>,
}

/// No public wire export yet. A short output is known-no-effect (including
/// no source retirement, scope/generation stamp mutation, redraw or wake).
#[must_use]
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum BufferedTreePublication {
    Short { required: usize },
    Accepted { bytes: Vec<u8> },
}

enum HostPublication {
    Short { required: usize },
    Committed { publication: Publication, bytes: Option<Vec<u8>> },
}

impl State {
    /// Source publication is independent of interactive eligibility. Internal
    /// typed users and future external buffered users share this same exact
    /// worker-owned prepare/commit; internal users don't acquire a public
    /// readback budget or interactive source-action capability.
    pub(crate) fn owner_tree_update(
        &mut self,
        name: &str,
        update: Update,
    ) -> Result<Publication, Code> {
        match self.owner_tree_publish(name, update, None)? {
            HostPublication::Committed { publication, bytes: None } => Ok(publication),
            _ => unreachable!("internal tree publication cannot be short or encoded"),
        }
    }

    pub(crate) fn owner_tree_update_buffered(
        &mut self,
        name: &str,
        update: Update,
        capacity: usize,
    ) -> Result<BufferedTreePublication, Code> {
        match self.owner_tree_publish(name, update, Some(capacity))? {
            HostPublication::Short { required } => Ok(BufferedTreePublication::Short { required }),
            HostPublication::Committed { bytes: Some(bytes), .. } =>
                Ok(BufferedTreePublication::Accepted { bytes }),
            _ => unreachable!("buffered tree publication requires encoded result"),
        }
    }

    fn owner_tree_publish(
        &mut self,
        name: &str,
        update: Update,
        capacity: Option<usize>,
    ) -> Result<HostPublication, Code> {
        // Borrow exact live node and model together. No source callback,
        // no second fallible lookup after commit, no foreign pointer.
        // Preparation, bounded result and final commit stay in this turn.
        let install = matches!(&update, Update::Install(_));
        let missing = if install { UNKNOWN_CONTROL } else { STALE };
        let wrong_kind = if install { INVALID_SCHEMA } else { STALE };
        let n = self
            .tree
            .as_mut()
            .and_then(|root| root.find(name, false))
            .ok_or(missing)?;
        if n.kind != "tree" {
            return Err(wrong_kind);
        }
        let prior = &n.data_nav.as_ref().ok_or(wrong_kind)?.0;
        let (prepared, existing) = if let Update::Install(snapshot) = update {
            if prior.owner_version.is_some()
                || prior.owner_tree.is_some()
                || self.owner_trees.contains_key(name)
            {
                return Err(STALE);
            }
            // Global generation gaps from rejected preparation/short output
            // are nonobservable as installed owner identities and never reused.
            (PreparedModel::install(reserve_generation(&DOCUMENT_GENERATIONS)?, snapshot)?, None)
        } else {
            let m = self.owner_trees.get_mut(name).ok_or(STALE)?;
            // External receipt registry and readback admission only begin
            // at successful buffered Install. Never adopt an internal tree
            // or let a legacy typed mutation bypass the external profile.
            if m.external_profile() != capacity.is_some() { return Err(STALE); }
            if prior.owner_version != Some(m.version())
                || prior.owner_tree_external_passive != m.external_profile()
                || !prior
                    .owner_tree
                    .as_ref()
                    .is_some_and(|source| Arc::ptr_eq(source, m.snapshot()))
            {
                return Err(STALE);
            }
            let next = match update {
                Update::Replace { expected, snapshot } => m.prepare_replace(expected, snapshot)?,
                Update::CompletePage { receipt, snapshot } => {
                    m.prepare_complete_page(&receipt, snapshot)?
                }
                Update::Install(_) => unreachable!(),
            };
            (next, Some(m))
        };

        // The raw wrapper receives only owned bytes or exact required
        // size. It preflights caller pointers BEFORE submitting this job.
        let (prepared, bytes) = match capacity {
            Some(capacity) => match prepared.for_external(capacity)? {
                BufferedPreparation::Short { required } => return Ok(HostPublication::Short { required }),
                BufferedPreparation::Ready { prepared, bytes } => (prepared, Some(bytes)),
            },
            None => (prepared, None),
        };
        // Resolve candidate renderer specification before replacing any
        // live model. Both projections share the very same new source Arc.
        let spec = Arc::new(Spec {
            title: prior.title.clone(),
            owner_version: Some(prepared.version()),
            owner_scope: prior.owner_scope,
            owner_tree: Some(prepared.snapshot().clone()),
            owner_tree_external_passive: capacity.is_some(),
            ..Spec::default()
        });
        let publication = match existing {
            Some(m) => prepared.commit_replace(m)?,
            None => {
                let key = name.to_owned();
                self.owner_trees.try_reserve(1).map_err(|_| OUT_OF_RANGE)?;
                let (m, publication) = prepared.commit_install()?;
                self.owner_trees.insert(key, m);
                publication
            }
        };
        // Exact original node borrow is still live; no fallible lookup,
        // serialization or callback after accepted commit.
        n.data_nav.as_mut().unwrap().0 = spec;
        if install {
            self.activate_owner_table_scope();
        }
        Ok(HostPublication::Committed { publication, bytes })
    }

    // The eventual public boundary may use this strict bounded wire decoder;
    // the internal typed API is also useful for prepared source transactions.
    pub(crate) fn owner_tree_update_wire(
        &mut self,
        name: &str,
        wire: &str,
    ) -> Result<Publication, Code> {
        self.owner_tree_update(name, owner_tree::wire::parse_update(wire)?)
    }

    pub(crate) fn owner_tree_pending(
        &mut self,
        name: &str,
        parent: &str,
    ) -> Result<owner_tree::PageReceipt, Code> {
        self.owner_tree_authority(name, false)?;
        self.owner_trees
            .get(name)
            .ok_or(STALE)?
            .pending_page(parent)
    }

    /// Check all three parts of the currently published authority, not just
    /// the name-keyed model. A removed/replaced node is stale, as is an
    /// inconsistent owner version or source Arc even in release builds.
    fn owner_tree_authority(&mut self, name: &str, interactive: bool) -> Result<Scope, Code> {
        let n = self.node(name, interactive).map_err(|_| STALE)?;
        if n.kind != "tree" {
            return Err(STALE);
        }
        let spec = n.data_nav.as_ref().map(|v| v.0.clone()).ok_or(STALE)?;
        let (allowed, token) = self.owner_table_scope(name).map_err(|_| STALE)?;
        let scope = Scope {
            interactive: allowed,
            token,
        };
        let m = self.owner_trees.get(name).ok_or(STALE)?;
        if (interactive && !allowed)
            || spec.owner_tree_external_passive != m.external_profile()
            || (m.external_profile() && scope.interactive)
            || spec.owner_scope != Some(scope)
            || spec.owner_version != Some(m.version())
            || !spec
                .owner_tree
                .as_ref()
                .is_some_and(|source| Arc::ptr_eq(source, m.snapshot()))
        {
            return Err(STALE);
        }
        Ok(scope)
    }

    /// Revalidate a captured proposal again at owner dispatch, after any
    /// external callback/modal or deferred work, before changing the source.
    pub(crate) fn owner_tree_check_proposal(
        &mut self,
        name: &str,
        version: Version,
        displayed_scope: u64,
        action: owner_tree::Action,
    ) -> Result<owner_tree::Proposal, Code> {
        let scope = self.owner_tree_authority(name, true)?;
        if scope.token != displayed_scope {
            return Err(STALE);
        }
        let model = self.owner_trees.get(name).ok_or(STALE)?;
        // External v1 has no trusted full-child native receipt yet. Stock
        // kit proposals are deliberately unavailable even if a forged view
        // supplied a current looking scope. Legacy internal mode unchanged.
        if model.external_profile() { return Err(STALE); }
        owner_tree::Proposal::from_action(model, version, displayed_scope, scope, action)
    }

    pub(crate) fn owner_tree_read_bytes(&mut self, name: &str) -> Result<Vec<u8>, Code> {
        let scope = self.owner_tree_authority(name, false)?;
        let model = self.owner_trees.get(name).ok_or(STALE)?;
        if !model.external_profile() { return Err(STALE); }
        model.readback_wire(scope)
    }

    pub(crate) fn owner_tree_state(&mut self, name: &str) -> Result<TreeState, Code> {
        let scope = self.owner_tree_authority(name, false)?;
        let model = self.owner_trees.get(name).ok_or(STALE)?;
        Ok(TreeState {
            version: model.version(),
            scope,
            source: model.snapshot().clone(),
        })
    }
}

impl RuneHost {
    /// Internal prospective external host seam, no C export. A size probe
    /// returns Short with changed=false so current render/scope stay exact.
    /// Accepted output is fully encoded on the FIFO worker before commit.
    pub(crate) fn owner_tree_patch_bytes(
        &self,
        name: String,
        wire: String,
        capacity: usize,
    ) -> Result<BufferedTreePublication, Code> {
        self.run(move |s| s.mutate_if(false, |s| {
            let update = owner_tree::wire::parse_update(&wire)?;
            let outcome = s.owner_tree_update_buffered(&name, update, capacity)?;
            let changed = matches!(&outcome, BufferedTreePublication::Accepted { .. });
            Ok((outcome, changed))
        }))
    }

    /// Detached exact model readback. No caller pointer crosses this worker.
    pub(crate) fn owner_tree_get_bytes(&self, name: String) -> Result<Vec<u8>, Code> {
        self.run(move |s| s.owner_tree_read_bytes(&name))
    }
}

#[cfg(any(windows, target_os = "linux"))]
impl GuiClient {
    pub(crate) fn owner_tree_action(
        &self,
        stamp: ViewStamp,
        name: &str,
        displayed_version: Version,
        displayed_scope: u64,
        action: owner_tree::Action,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        let target = name.to_owned();
        let payload = endpoint.queue.run(move |s| {
            s.check_origin(stamp, &target)?;
            let proposal =
                s.owner_tree_check_proposal(&target, displayed_version, displayed_scope, action)?;
            serde_json::to_string(&proposal).map_err(|_| crate::HOST_ERROR)
        })?;
        // Native gestures emit a proposal, never update the owner model. No
        // owner code or provider runs while the worker owns the model.
        endpoint.events.emit(name, "tree_proposal", &payload)
    }
}

#[cfg(test)]
mod prepared_host_tests {
    use super::*;
    use crate::{
        data_nav::{owner::Selection, owner_tree::{Children, Node, Snapshot}},
        UiNode,
    };
    use serde_json::{json, Value};
    use std::ptr::null_mut;

    fn authored() -> UiNode {
        let mut root:UiNode=serde_json::from_value(json!({
            "kind":"form","name":"Form","w":320,"h":240,"children":[
                {"kind":"tree","name":"Tree","x":4,"y":4,"w":280,"h":200,
                 "data_nav":{"title":"Prepared outline"}}
            ]
        })).unwrap();
        root.prepare(&mut Default::default()).unwrap();
        root
    }
    fn source(one:&str,two:&str)->Snapshot {
        let node=|key:&str,request:&str| Node {
            key:key.into(), parent:None,label:"Shared label".into(),
            enabled:true,has_children:true,expanded:false,
            children:Children::Loading {request:request.into(),continuation:None},
        };
        Snapshot {nodes:vec![node("branch.b",one),node("branch.a",two)],selection:Selection::Clear}
    }
    fn wire_install(one:&str,two:&str)->String {
        json!({"op":"install","snapshot":source(one,two)}).to_string()
    }
    fn parse(bytes:Vec<u8>)->Value {
        assert_eq!(bytes.last(),Some(&0));
        serde_json::from_slice(&bytes[..bytes.len()-1]).unwrap()
    }
    fn accepted(out:BufferedTreePublication)->Value {
        match out {BufferedTreePublication::Accepted{bytes}=>parse(bytes),_=>panic!("not accepted")}
    }
    fn required(out:BufferedTreePublication)->usize {
        match out {BufferedTreePublication::Short{required}=>required,_=>panic!("not a size probe")}
    }

    #[test]
    fn buffered_install_and_replace_short_leave_live_stamp_spec_and_model_untouched() {
        let host=RuneHost::start(None,null_mut()).unwrap();
        host.change(|s|s.try_replace_tree(authored())).unwrap();
        let (old_stamp,old_spec)=host.run(|s|{
            let n=s.tree.as_mut().unwrap().find("Tree",false).unwrap();
            Ok((s.stamp,n.data_nav.as_ref().unwrap().0.clone()))
        }).unwrap();
        let n=required(host.owner_tree_patch_bytes("Tree".into(),wire_install("old.b","old.a"),0).unwrap());
        assert!(n>1 && n<crate::MAX_INPUT_BYTES);
        let (same_stamp,same_spec,absent)=host.run(|s|{
            let node=s.tree.as_mut().unwrap().find("Tree",false).unwrap();
            Ok((s.stamp,node.data_nav.as_ref().unwrap().0.clone(),s.owner_trees.is_empty()))
        }).unwrap();
        assert_eq!(same_stamp,old_stamp);
        assert!(Arc::ptr_eq(&old_spec,&same_spec));
        assert!(absent);
        assert!(host.owner_tree_get_bytes("Tree".into()).is_err());
        let installed=accepted(host.owner_tree_patch_bytes("Tree".into(),
            wire_install("old.b","old.a"),crate::MAX_INPUT_BYTES).unwrap());
        let established=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        assert_eq!(installed["version"],json!(established.version));
        assert_eq!(established.version.revision,1);
        assert_eq!(installed["current"].as_array().unwrap().len(),2);
        let (stamp,spec)=host.run(|s|{
            let n=s.tree.as_mut().unwrap().find("Tree",false).unwrap();
            Ok((s.stamp,n.data_nav.as_ref().unwrap().0.clone()))
        }).unwrap();
        let old_b=host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap();
        let old_a=host.run(|s|s.owner_tree_pending("Tree","branch.a")).unwrap();
        let replace=json!({"op":"replace","expected":established.version,
            "snapshot":source("new.b","new.a")}).to_string();
        let n=required(host.owner_tree_patch_bytes("Tree".into(),replace.clone(),0).unwrap());
        assert_eq!(required(host.owner_tree_patch_bytes("Tree".into(),replace.clone(),n-1).unwrap()),n);
        let same=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        let (stamp2,spec2)=host.run(|s|{
            let n=s.tree.as_mut().unwrap().find("Tree",false).unwrap();
            Ok((s.stamp,n.data_nav.as_ref().unwrap().0.clone()))
        }).unwrap();
        assert_eq!(stamp2,stamp);
        assert!(Arc::ptr_eq(&spec,&spec2));
        assert_eq!(same.version,established.version);
        assert_eq!(same.scope,established.scope);
        assert!(Arc::ptr_eq(&same.source,&established.source));
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap(),old_b);
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch.a")).unwrap(),old_a);
        let output=accepted(host.owner_tree_patch_bytes("Tree".into(),replace,n).unwrap());
        let live=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        let stamp3=host.run(|s|Ok(s.stamp)).unwrap();
        assert_eq!(stamp3.generation,stamp.generation.wrapping_add(1));
        assert_eq!(live.version.revision,established.version.revision+1);
        assert_eq!(output["retired"],json!([old_b,old_a]));
        assert_eq!(output["current"][0]["parent"],"branch.b");
        assert_eq!(output["current"][1]["parent"],"branch.a");
        assert!(!Arc::ptr_eq(&live.source,&established.source));
        let read=host.owner_tree_get_bytes("Tree".into()).unwrap();
        let state=parse(read);
        assert_eq!(state["version"],output["version"]);
        assert_eq!(state["pending"],output["current"]);
        assert_eq!(host.run(|s|Ok(s.stamp)).unwrap(),stamp3,"pure readback never redraws");
    }

    #[test]
    fn buffered_complete_and_document_replacement_do_not_rebase_old_receipts() {
        let host=RuneHost::start(None,null_mut()).unwrap();
        host.change(|s|s.try_replace_tree(authored())).unwrap();
        accepted(host.owner_tree_patch_bytes("Tree".into(),wire_install("B","A"),crate::MAX_INPUT_BYTES).unwrap());
        let b=host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap();
        let a=host.run(|s|s.owner_tree_pending("Tree","branch.a")).unwrap();
        let before=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        let stamp=host.run(|s|Ok(s.stamp)).unwrap();
        let mut done=source("unused","A.next");
        done.nodes[0].children=Children::Complete;
        let wire=json!({"op":"complete_page","receipt":b,"snapshot":done}).to_string();
        let n=required(host.owner_tree_patch_bytes("Tree".into(),wire.clone(),0).unwrap());
        assert_eq!(host.run(|s|Ok(s.stamp)).unwrap(),stamp);
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap(),b);
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch.a")).unwrap(),a);
        let current=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        assert!(Arc::ptr_eq(&before.source,&current.source));
        let result=accepted(host.owner_tree_patch_bytes("Tree".into(),wire.clone(),n).unwrap());
        assert_eq!(result["retired"],json!([a]));
        assert_eq!(result["current"][0]["request"],"A.next");
        assert_eq!(host.owner_tree_patch_bytes("Tree".into(),wire.clone(),n),Err(STALE));
        // Exact structural replacement removes old model/requests; the
        // future wrapper registry will cancel these full issued identities.
        // A same-name same-token fresh install can't accept the old receipt.
        host.change(|s|s.try_replace_tree(authored())).unwrap();
        assert!(host.owner_tree_get_bytes("Tree".into()).is_err());
        accepted(host.owner_tree_patch_bytes("Tree".into(),wire_install("B","A"),crate::MAX_INPUT_BYTES).unwrap());
        let fresh=host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap();
        assert_eq!(fresh.request,b.request);
        assert_ne!(fresh.expected.generation,b.expected.generation);
        let st=host.run(|s|Ok(s.stamp)).unwrap();
        assert_eq!(host.owner_tree_patch_bytes("Tree".into(),wire,n),Err(STALE));
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch.b")).unwrap(),fresh);
        assert_eq!(host.run(|s|Ok(s.stamp)).unwrap(),st);
    }
}

#[cfg(test)]
mod external_profile_tests {
    use super::*;
    use crate::{
        data_nav::{owner::Selection, owner_tree::{Children, Node, Snapshot}},
        UiNode,
    };
    use serde_json::json;
    use std::ptr::null_mut;

    fn authored() -> UiNode {
        let mut root:UiNode=serde_json::from_value(json!({
            "kind":"form","name":"Form","w":320,"h":240,"children":[
                {"kind":"tree","name":"Tree","x":4,"y":4,"w":280,"h":200,
                 "data_nav":{"title":"Explicit external profile"}}
            ]
        })).unwrap();
        root.prepare(&mut Default::default()).unwrap(); root
    }
    fn source(request:&str)->Snapshot {
        Snapshot { nodes:vec![Node {
            key:"branch".into(),parent:None,label:"Branch".into(),
            enabled:true,has_children:true,expanded:false,
            children:Children::Loading{request:request.into(),continuation:None},
        }],selection:Selection::Clear }
    }
    #[test]
    fn buffered_profile_cannot_adopt_internal_registry_or_bypass_external_admission() {
        let host=RuneHost::start(None,null_mut()).unwrap();
        let v=host.change(|s|{
            s.try_replace_tree(authored())?;
            s.owner_tree_update("Tree",Update::Install(source("internal"))).map(|p|p.version)
        }).unwrap();
        let old=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        let stamp=host.run(|s|Ok(s.stamp)).unwrap();
        assert_eq!(host.owner_tree_get_bytes("Tree".into()),Err(STALE));
        let replace=json!({"op":"replace","expected":v,"snapshot":source("alien")}).to_string();
        assert_eq!(host.owner_tree_patch_bytes("Tree".into(),replace,crate::MAX_INPUT_BYTES),Err(STALE));
        assert_eq!(host.run(|s|Ok(s.stamp)).unwrap(),stamp);
        assert!(Arc::ptr_eq(&host.run(|s|s.owner_tree_state("Tree")).unwrap().source,&old.source));
        let v2=host.change_content(move |s|s.owner_tree_update("Tree",
            Update::Replace{expected:v,snapshot:source("internal.next")}).map(|p|p.version)).unwrap();
        assert_eq!(v2.revision,v.revision+1,"internal model keeps its existing typed route");
        host.change(|s|s.try_replace_tree(authored())).unwrap();
        assert!(matches!(host.owner_tree_patch_bytes("Tree".into(),
            json!({"op":"install","snapshot":source("external")}).to_string(),crate::MAX_INPUT_BYTES).unwrap(),
            BufferedTreePublication::Accepted{..}));
        let before=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        let stamp=host.run(|s|Ok(s.stamp)).unwrap();
        let receipt=host.run(|s|s.owner_tree_pending("Tree","branch")).unwrap();
        let v=before.version;
        let inherited=host.change_content(move |s|s.owner_tree_update("Tree",Update::Replace {
            expected:v,snapshot:source("forbidden")
        }));
        assert_eq!(inherited,Err(STALE));
        assert_eq!(host.run(|s|Ok(s.stamp)).unwrap(),stamp);
        let live=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        assert_eq!(live.version,before.version);
        assert!(Arc::ptr_eq(&live.source,&before.source));
        assert_eq!(host.run(|s|s.owner_tree_pending("Tree","branch")).unwrap(),receipt);
        assert!(host.owner_tree_get_bytes("Tree".into()).is_ok());
        assert!(matches!(host.owner_tree_patch_bytes("Tree".into(),
            json!({"op":"replace","expected":v,"snapshot":source("external.next")}).to_string(),
            crate::MAX_INPUT_BYTES).unwrap(),BufferedTreePublication::Accepted{..}));
    }
}
