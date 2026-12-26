// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Test-only candidate for owner-managed ordinary menu subtree transactions.
//! The containing actor must authorize the exact branch before calling prepare,
//! then publish this immutable candidate and consume the request in one turn.
//! No ABI, public XML dialect, source callback, or GUI behavior is changed here.
use super::*;
use std::collections::BTreeSet;

const MAX_DYNAMIC_DEPTH: usize = MAX_DEPTH;
const MAX_DYNAMIC_METADATA: usize = MAX_XML_BYTES;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Profile {
    #[default]
    Regular,
    PersistentChecked,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Declaration {
    pub(crate) id: String,
    // An opaque nonzero *incarnation*, not a source pointer, name, or callback.
    // A re-bound owner must issue a different one before using the same ID.
    pub(crate) provider: u64,
    pub(crate) profile: Profile,
}

#[derive(Clone, Debug)]
pub(crate) struct ManagedDoc {
    pub(crate) model: Arc<RibbonModel>,
    pub(crate) declarations: BTreeMap<String, u64>,
    pub(crate) transient: BTreeSet<String>,
    pub(crate) profiles: BTreeMap<String, Profile>,
    // Source incarnation is the declared provider. Revision is authoritative
    // owner snapshot version for that incarnation, not the Rune revision.
    pub(crate) source_revisions: BTreeMap<String, u64>,
}

#[derive(Debug)]
pub(crate) enum Prepared {
    Empty,
    Publish(ManagedDoc),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(super) struct PathIdentity {
    // Actual control anchor ancestry, not just its menu path. The renderer
    // additionally proves the exact live physical placement.
    pub(super) anchor: Vec<String>,
    pub(super) path: Vec<(String, Option<u64>)>,
}

fn positive(s:&str)->Result<u64,Code>{
    checked(!s.is_empty() && !s.starts_with('0') &&
        s.bytes().all(|b|b.is_ascii_digit()),INVALID_SCHEMA)?;
    s.parse().map_err(|_|OUT_OF_RANGE)
}

fn ordinary(k: RibbonKind) -> bool {
    matches!(
        k,
        RibbonKind::Menu
            | RibbonKind::Button
            | RibbonKind::ToggleButton
            | RibbonKind::MenuSeparator
            | RibbonKind::Separator
    )
}

fn descendants(m: &RibbonModel, root: &str) -> Result<BTreeSet<String>, Code> {
    let root = m.controls.get(root).ok_or(UNKNOWN_CONTROL)?;
    let mut pending: Vec<&str> = root.children.iter().map(String::as_str).collect();
    let mut found = BTreeSet::<String>::new();
    while let Some(id) = pending.pop() {
        let c = m.controls.get(id).ok_or(INVALID_SCHEMA)?;
        checked(found.insert(id.to_owned()), INVALID_SCHEMA)?;
        pending.extend(c.children.iter().map(String::as_str));
    }
    Ok(found)
}

fn ancestors(m: &RibbonModel, id: &str) -> Result<Vec<String>, Code> {
    let mut result = Vec::new();
    let mut current = Some(id);
    while let Some(id) = current {
        let c = m.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(
            result.len() < MAX_DYNAMIC_DEPTH && !result.iter().any(|s| s == id),
            INVALID_SCHEMA,
        )?;
        result.push(id.to_owned());
        current = c.parent.as_deref();
    }
    result.reverse();
    Ok(result)
}

fn external_refs(m: &RibbonModel) -> impl Iterator<Item = &str> {
    m.qat
        .iter()
        .flat_map(|q| q.items.iter().map(|i| i.command_id.as_str()))
        .chain(
            m.utilities
                .iter()
                .flat_map(|u| u.items.iter().map(|i| i.command_id.as_str())),
        )
}

fn declaration_map(entries: Vec<Declaration>) -> Result<(BTreeMap<String, u64>, BTreeMap<String, Profile>), Code> {
    checked(entries.len() <= MAX_CONTROLS, OUT_OF_RANGE)?;
    let mut ids = BTreeMap::new();
    let mut providers = HashSet::new();
    let mut profiles = BTreeMap::new();
    for Declaration { id, provider, profile } in entries {
        checked(
            key_ok(&id)
                && !id.starts_with(ANON)
                && provider != 0
                && providers.insert(provider)
                && ids.insert(id.clone(), provider).is_none(),
            INVALID_SCHEMA,
        )?;
        profiles.insert(id, profile);
    }
    Ok((ids, profiles))
}

// Bound aggregate non-raster metadata retained across *all* owner subtrees;
// the existing IconAssets independently caps canonical/expanded raster sources.
fn metadata_bytes(c: &RibbonControl) -> usize {
    let maybe = |s: &Option<String>| s.as_ref().map_or(0, String::len);
    let icon_meta = match &c.icon {
        Some(RibbonIcon::Font { family, glyph, .. }) => family.len() + glyph.len(),
        _ => 0,
    };
    c.id.len()
        + c.parent.as_ref().map_or(0, String::len)
        + c.children.iter().map(String::len).sum::<usize>()
        + c.label.len()
        + c.tag.len()
        + c.size.len()
        + c.keytip.len()
        + maybe(&c.image_mso)
        + maybe(&c.on_action)
        + maybe(&c.get_label)
        + maybe(&c.get_visible)
        + maybe(&c.get_enabled)
        + maybe(&c.get_pressed)
        + maybe(&c.tooltip)
        + icon_meta
        + c.search_box.as_ref().map_or(0, SearchBox::text_bytes)
}

fn collect_retained_ids(m: &RibbonModel, old: &BTreeSet<String>) -> (HashSet<String>, usize) {
    let mut ids = HashSet::new();
    let mut items = 0;
    for c in m.controls.values().filter(|c| !old.contains(&c.id)) {
        ids.insert(c.id.clone());
        for i in &c.items {
            ids.insert(i.id.clone());
            items += 1;
        }
        if let Some(c) = &c.collection {
            for i in c.groups.iter() {
                ids.insert(i.id.clone());
                items += 1;
            }
            for i in c.entries.iter() {
                ids.insert(i.id.clone());
                items += 1;
            }
        }
    }
    if let Some(q) = &m.qat {
        ids.insert(q.id.clone());
        items += 1; // shell ID is not a Builder control
        for i in &q.items {
            ids.insert(i.id.clone());
            items += 1;
        }
    }
    if let Some(u) = &m.utilities {
        ids.insert(u.id.clone());
        items += 1;
        for i in u.items.iter() {
            ids.insert(i.id.clone());
            items += 1;
        }
    }
    (ids, items)
}

impl ManagedDoc {
    // Prototype initial registration is declaration-only: begin with an empty
    // authored menu. Nested declarations are installed with a prepared reply.
    pub(crate) fn new(model: RibbonModel, declarations: Vec<Declaration>) -> Result<Self, Code> {
        let (declarations, profiles) = declaration_map(declarations)?;
        for id in declarations.keys() {
            let c = model.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
            checked(
                c.kind == RibbonKind::Menu && c.children.is_empty(),
                INVALID_SCHEMA,
            )?;
        }
        let mut result = Self {
            model: Arc::new(model),
            declarations,
            transient: BTreeSet::new(),
            profiles,
            source_revisions: BTreeMap::new(),
        };
        result.validate()?;
        Ok(result)
    }

    pub(crate) fn validate(&mut self) -> Result<(), Code> {
        self.model.validate_graph()?;
        checked(self.model.controls.len() <= MAX_CONTROLS, OUT_OF_RANGE)?;
        checked(self.profiles.len() == self.declarations.len() &&
            self.profiles.keys().all(|id| self.declarations.contains_key(id)) &&
            self.source_revisions.iter().all(|(id, v)| *v != 0 &&
                self.profile(id) == Profile::PersistentChecked &&
                self.declarations.contains_key(id)), INVALID_SCHEMA)?;
        let mut transient = BTreeSet::new();
        let mut providers = HashSet::new();
        for (id, provider) in &self.declarations {
            let c = self.model.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
            checked(
                c.kind == RibbonKind::Menu && *provider != 0 && providers.insert(*provider),
                INVALID_SCHEMA,
            )?;
            let children = descendants(&self.model, id)?;
            if self.profile(id) == Profile::PersistentChecked {
                checked(children.len() <= 128 &&
                    children.len() == c.children.len() &&
                    (children.is_empty() || self.source_revisions.contains_key(id)) &&
                    children.iter().all(|child| self.model.controls.get(child).is_some_and(|r|
                        matches!(r.kind, RibbonKind::ToggleButton | RibbonKind::MenuSeparator | RibbonKind::Separator) &&
                        r.parent.as_deref() == Some(id.as_str()) && !self.declarations.contains_key(child)
                    )), INVALID_SCHEMA)?;
            }
            transient.extend(children);
        }
        checked(
            !external_refs(&self.model).any(|id| transient.contains(id)),
            INVALID_SCHEMA,
        )?;
        let mut bytes = 0usize;
        for id in &transient {
            let c = self.model.controls.get(id).ok_or(INVALID_SCHEMA)?;
            checked(ordinary(c.kind) && !id.starts_with(ANON), INVALID_SCHEMA)?;
            bytes = bytes.checked_add(metadata_bytes(c)).ok_or(OUT_OF_RANGE)?;
            checked(bytes <= MAX_DYNAMIC_METADATA, OUT_OF_RANGE)?;
        }
        self.transient = transient;
        Ok(())
    }

    pub(crate) fn provider(&self, id: &str) -> Option<u64> {
        self.declarations.get(id).copied()
    }
    pub(crate) fn profile(&self, id: &str) -> Profile {
        self.profiles.get(id).copied().unwrap_or_default()
    }
    pub(crate) fn source_revision(&self, id: &str) -> Option<u64> {
        self.source_revisions.get(id).copied()
    }
    pub(crate) fn checked_rows(&self, id: &str) -> Result<Vec<(String, bool)>, Code> {
        checked(self.profile(id) == Profile::PersistentChecked, INVALID_SCHEMA)?;
        let c = self.model.controls.get(id).ok_or(STALE)?;
        Ok(c.children.iter().filter_map(|id| self.model.controls.get(id)
            .filter(|c| c.kind == RibbonKind::ToggleButton)
            .map(|c|(c.id.clone(),c.pressed))).collect())
    }
    // Ordinary public patches cannot mutate a provider-owned selection's
    // authored occurrence/state. A checked acknowledgement is the sole CAS.
    pub(crate) fn preserve_checked(&self, next: &Self) -> Result<(), Code> {
        for (id, profile) in &self.profiles {
            if *profile != Profile::PersistentChecked { continue; }
            checked(next.profile(id) == *profile &&
                next.provider(id) == self.provider(id) &&
                next.source_revision(id) == self.source_revision(id), STALE)?;
            let old = self.model.controls.get(id).ok_or(STALE)?;
            let new = next.model.controls.get(id).ok_or(STALE)?;
            checked(old.children == new.children && old.children.iter().all(|row|
                self.model.controls.get(row).zip(next.model.controls.get(row))
                    .is_some_and(|(a,b)|Arc::ptr_eq(a,b))), STALE)?;
        }
        Ok(())
    }
    pub(crate) fn checked_ack(
        &self, root: &str, expected_source: u64, expected_revision: u64, xml: &str
    ) -> Result<Self, Code> {
        checked(self.model.revision == expected_revision &&
            self.source_revision(root) == Some(expected_source) &&
            self.profile(root) == Profile::PersistentChecked, STALE)?;
        checked(xml.len() <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        check_prolog(xml)?;
        let doc=Document::parse_with_options(xml,ParsingOptions{
            allow_dtd:false,nodes_limit:512,entity_resolver:None,
        }).map_err(|_|INVALID_SCHEMA)?;
        let fragment=doc.root_element();
        checked(fragment.tag_name().name()=="checkedState" &&
            fragment.tag_name().namespace().is_none(),INVALID_SCHEMA)?;
        check_element(fragment,None,|a| a=="sourceRevision")?;
        let source=positive(fragment.attribute("sourceRevision").ok_or(INVALID_SCHEMA)?)?;
        checked(source > expected_source, STALE)?;
        let old=self.checked_rows(root)?;
        let mut rows=Vec::new();
        for n in fragment.children().filter(Node::is_element) {
            checked(n.tag_name().name()=="item" && n.tag_name().namespace().is_none() &&
                n.children().all(|n|!n.is_element()),INVALID_SCHEMA)?;
            check_element(n,None,|a|matches!(a,"id"|"pressed"))?;
            let id=n.attribute("id").ok_or(INVALID_SCHEMA)?;
            checked(rows.len()<old.len() && id==old[rows.len()].0,INVALID_SCHEMA)?;
            let pressed=match n.attribute("pressed"){
                Some("true")=>true,Some("false")=>false,_=>return Err(INVALID_SCHEMA)
            };
            rows.push((id.to_owned(),pressed));
        }
        checked(rows.len()==old.len(),INVALID_SCHEMA)?;
        let mut next=self.clone();
        let model=Arc::make_mut(&mut next.model);
        let controls=Arc::make_mut(&mut model.controls);
        for (id,pressed) in rows {
            let c=controls.get_mut(&id).ok_or(STALE)?;
            if c.pressed!=pressed { Arc::make_mut(c).pressed=pressed; }
        }
        model.revision=model.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        next.source_revisions.insert(root.to_owned(),source);
        next.validate()?;
        Ok(next)
    }
    pub(crate) fn is_transient(&self, id: &str) -> bool {
        self.transient.contains(id)
    }

    // Generic property updates must share this validation: users cannot
    // smuggle a reference to a cached transient control through QAT/utilities.
    pub(crate) fn patch(&self, json: &str) -> Result<Self, Code> {
        let mut next = self.clone();
        next.model = Arc::new(self.model.patched(json)?);
        next.validate()?;
        self.preserve_checked(&next)?;
        Ok(next)
    }

    pub(super) fn path_identity(&self, path: &[String]) -> Result<PathIdentity, Code> {
        checked(
            !path.is_empty() && path.len() <= MAX_DYNAMIC_DEPTH,
            INVALID_SCHEMA,
        )?;
        let mut seen = HashSet::new();
        for (i, id) in path.iter().enumerate() {
            let c = self.model.controls.get(id).ok_or(STALE)?;
            checked(seen.insert(id) && self.model.can_activate(id), STALE)?;
            checked(
                if i == 0 {
                    matches!(
                        c.kind,
                        RibbonKind::Menu | RibbonKind::Group | RibbonKind::SplitButton
                    )
                } else {
                    c.kind == RibbonKind::Menu && c.parent.as_ref() == Some(&path[i - 1])
                },
                STALE,
            )?;
            checked(
                self.provider(id).is_some()
                    || c.children.iter().any(|child| {
                        self.model.controls.get(child).is_some_and(|n| {
                            n.visible
                                && !matches!(
                                    n.kind,
                                    RibbonKind::MenuSeparator | RibbonKind::Separator
                                )
                        })
                    }),
                STALE,
            )?;
        }
        let identity = PathIdentity {
            anchor: ancestors(&self.model, &path[0])?,
            path: path
                .iter()
                .map(|id| (id.clone(), self.provider(id)))
                .collect(),
        };
        // A transient menu cannot be opened as a fresh root: the complete
        // static/managed ancestor path has to be entered first.
        checked(
            !self.is_transient(&path[0])
                && identity.anchor[..identity.anchor.len() - 1]
                    .iter()
                    .all(|id| {
                        self.model
                            .controls
                            .get(id)
                            .is_some_and(|c| c.kind != RibbonKind::Menu)
                    }),
            STALE,
        )?;
        Ok(identity)
    }

    pub(super) fn prepare(
        &self,
        root: &str,
        provider: u64,
        expected_revision: u64,
        xml: &str,
        nested: Vec<Declaration>,
    ) -> Result<Prepared, Code> {
        checked(
            self.model.revision == expected_revision
                && self.provider(root) == Some(provider)
                && self.model.can_activate(root),
            STALE,
        )?;
        checked(xml.len() <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        check_prolog(xml)?;
        let doc = Document::parse_with_options(
            xml,
            ParsingOptions {
                allow_dtd: false,
                nodes_limit: 32768,
                entity_resolver: None,
            },
        )
        .map_err(|_| INVALID_SCHEMA)?;
        let fragment = doc.root_element();
        let ns = fragment.tag_name().namespace();
        checked(
            fragment.tag_name().name() == "menuContents"
                && matches!(ns, None | Some(NS_2006 | NS_2009 | NS_PROPOSAL)),
            INVALID_SCHEMA,
        )?;
        let profile=self.profile(root);
        check_element(fragment, ns, |a| profile==Profile::PersistentChecked && a=="sourceRevision")?;
        let source=if profile==Profile::PersistentChecked {
            let v=positive(fragment.attribute("sourceRevision").ok_or(INVALID_SCHEMA)?)?;
            checked(self.source_revision(root).is_none_or(|old|v>old),STALE)?;
            Some(v)
        }else{None};
        // Constrain this first supported subset *before* allocating/rasterizing.
        // Explicit IDs even for separators; no automatic ordinal identity.
        for n in fragment.descendants().skip(1).filter(Node::is_element) {
            checked(
                n.attribute("id").is_some_and(key_ok)
                    && n.attribute("idMso").is_none()
                    && !n.attributes().any(|a| a.name().starts_with("get"))
                    && RibbonKind::from_xml(n.tag_name().name()).is_some_and(|kind|
                        if profile==Profile::PersistentChecked {
                            n.parent()==Some(fragment) &&
                            matches!(kind,RibbonKind::ToggleButton|RibbonKind::MenuSeparator|RibbonKind::Separator)
                        }else{ordinary(kind)}),
                INVALID_SCHEMA,
            )?;
        }
        let old = descendants(&self.model, root)?;
        checked(
            !external_refs(&self.model).any(|id| old.contains(id)),
            INVALID_SCHEMA,
        )?;
        let (new_decl,new_profiles) = declaration_map(nested)?;
        checked(profile!=Profile::PersistentChecked || new_decl.is_empty(), INVALID_SCHEMA)?;
        let mut assets = IconAssets::default();
        for c in self.model.controls.values() {
            if let Some(search)=&c.search_box {
                search.seed_assets(&mut assets);
                if !old.contains(&c.id) { search.keep_assets(&mut assets)?; }
            }
            for icon in c.icon.iter().chain(
                c.collection
                    .iter()
                    .flat_map(|co| co.entries.iter().filter_map(|e| e.icon.as_ref())),
            ) {
                assets.seed(icon);
                if !old.contains(&c.id) {
                    assets.keep(icon)?;
                }
            }
        }
        let retained = self
            .model
            .controls
            .iter()
            .filter(|(id, _)| !old.contains(*id))
            .map(|(id, c)| (id.clone(), c.clone()))
            .collect();
        let (ids, item_count) = collect_retained_ids(&self.model, &old);
        let mut b = Builder {
            namespace: ns,
            controls: retained,
            ids,
            item_count,
            anon: 0,
            assets,
        };
        let depth = ancestors(&self.model, root)?.len() + 1;
        let children = fragment
            .children()
            .filter(Node::is_element)
            .map(|n| b.control(n, Some(root), Some(RibbonKind::Menu), depth))
            .collect::<Result<Vec<_>, _>>()?;
        let mut root_ctl = (**b.controls.get(root).ok_or(INVALID_SCHEMA)?).clone();
        root_ctl.children = children;
        b.controls.insert(root.to_owned(), Arc::new(root_ctl));
        let mut next = self.clone();
        Arc::make_mut(&mut next.model).controls = Arc::new(b.controls);
        let text_bytes = next
            .model
            .controls
            .values()
            .map(|c| c.dynamic_text_bytes())
            .sum();
        checked(text_bytes <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        Arc::make_mut(&mut next.model).text_bytes = text_bytes;
        let new = descendants(&next.model, root)?;
        checked(
            !external_refs(&next.model).any(|id| new.contains(id)),
            INVALID_SCHEMA,
        )?;
        next.declarations.retain(|id, _| !old.contains(id));
        next.profiles.retain(|id,_|!old.contains(id));
        next.source_revisions.retain(|id,_|!old.contains(id));
        if let Some(v)=source{next.source_revisions.insert(root.to_owned(),v);}
        next.profiles.extend(new_profiles);
        for (id, provider) in new_decl {
            checked(new.contains(&id), INVALID_SCHEMA)?;
            let c = next.model.controls.get(&id).ok_or(INVALID_SCHEMA)?;
            checked(
                c.kind == RibbonKind::Menu && c.children.is_empty(),
                INVALID_SCHEMA,
            )?;
            checked(
                next.declarations.insert(id, provider).is_none(),
                INVALID_SCHEMA,
            )?;
        }
        // No unsupported fetch callbacks or empty static submenu pretending
        // to be a lazy provider. Dynamic descendants are resolved owner values.
        for id in &new {
            let c = next.model.controls.get(id).ok_or(INVALID_SCHEMA)?;
            checked(
                c.kind != RibbonKind::Menu || !c.children.is_empty() || next.provider(id).is_some(),
                INVALID_SCHEMA,
            )?;
        }
        next.validate()?;
        let c = next.model.controls.get(root).ok_or(INVALID_SCHEMA)?;
        // An empty/hidden/separator-only valid reply is a veto, not a license
        // to open old cached rows or a publication of a different document.
        if !c.children.iter().any(|id| {
            next.model.controls.get(id).is_some_and(|r| {
                r.visible && !matches!(r.kind, RibbonKind::MenuSeparator | RibbonKind::Separator)
            })
        }) {
            return Ok(Prepared::Empty);
        }
        // Every successful population has a new revision, even identical data.
        // No old renderer action can alias a new owner's reused descendant ID.
        let revision = next.model.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        Arc::make_mut(&mut next.model).revision = revision;
        Ok(Prepared::Publish(next))
    }
}

#[cfg(test)]
#[path = "ribbon_menu_subtree_tests.rs"]
mod tests;

#[path = "ribbon_menu_actor.rs"]
pub(crate) mod actor;
