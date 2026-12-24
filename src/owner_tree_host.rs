// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal owner-tree host transaction. Not part of the C/Pascal SDK.
use super::{reserve_generation, State, DOCUMENT_GENERATIONS};
#[cfg(any(windows, target_os = "linux"))]
use super::{GuiClient, ViewStamp};
use crate::data_nav::{
    owner::{Scope, Version},
    owner_tree::{self, wire::Update, Model, Publication, Resolved},
    Spec,
};
use crate::{Code, INVALID_SCHEMA, STALE, UNKNOWN_CONTROL};
use std::sync::Arc;

#[derive(Clone, Debug)]
pub(crate) struct TreeState {
    pub version: Version,
    pub scope: Scope,
    pub source: Arc<Resolved>,
}

impl State {
    /// Source publication is independent of interactive eligibility. The tree
    /// writer and its immutable render snapshot share the same FIFO transaction.
    pub(crate) fn owner_tree_update(
        &mut self,
        name: &str,
        update: Update,
    ) -> Result<Publication, Code> {
        // Borrow both state components together; after a Model commit there
        // must not be any second fallible name/control lookup.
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
        let published = if let Update::Install(snapshot) = update {
            if prior.owner_version.is_some()
                || prior.owner_tree.is_some()
                || self.owner_trees.contains_key(name)
            {
                return Err(STALE);
            }
            let m = Model::install(reserve_generation(&DOCUMENT_GENERATIONS)?, snapshot)?;
            let result = Publication {
                version: m.version(),
                retired: Vec::new(),
            };
            self.owner_trees.insert(name.to_owned(), m);
            result
        } else {
            let m = self.owner_trees.get_mut(name).ok_or(STALE)?;
            if prior.owner_version != Some(m.version())
                || !prior
                    .owner_tree
                    .as_ref()
                    .is_some_and(|source| Arc::ptr_eq(source, m.snapshot()))
            {
                return Err(STALE);
            }
            match update {
                Update::Replace { expected, snapshot } => m.replace(expected, snapshot)?,
                Update::CompletePage { receipt, snapshot } => {
                    m.complete_page(&receipt, snapshot)?
                }
                Update::Install(_) => unreachable!(),
            }
        };
        let m = &self.owner_trees[name];
        let spec = Spec {
            title: prior.title.clone(),
            owner_version: Some(published.version),
            owner_scope: prior.owner_scope,
            owner_tree: Some(m.snapshot().clone()),
            ..Spec::default()
        };
        n.data_nav.as_mut().unwrap().0 = Arc::new(spec);
        if install {
            self.activate_owner_table_scope();
        }
        Ok(published)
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
        owner_tree::Proposal::from_action(model, version, displayed_scope, scope, action)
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
