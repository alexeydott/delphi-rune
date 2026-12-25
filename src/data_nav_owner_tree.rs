// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Pure bounded owner-tree model. No cursor, widget, provider callback or
//! data-loading work runs here. The host supplies scope and fresh generation.
use super::{
    cell_value, key,
    owner::{self, Scope, Selection, Version},
};
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL};
use serde::Serialize;
use std::{
    collections::{HashMap, HashSet},
    io::{self, Write},
    sync::Arc,
};

pub(crate) const MAX_NODES: usize = 4096;
pub(crate) const MAX_DEPTH: usize = 64;

/// Branch metadata is explicit; an empty persistent folder is not a leaf and
/// an unloaded branch does not need a fake selectable child.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "state", rename_all = "snake_case")]
pub(crate) enum Children {
    Leaf,
    Unloaded,
    Complete,
    Partial {
        continuation: String,
    },
    /// Owner has begun an explicit async load. A continuation means a
    /// subsequent page; None is the initial expansion. Requests are opaque
    /// source-owned identities, never dataset cursors in the interface.
    Loading {
        request: String,
        continuation: Option<String>,
    },
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct Node {
    /// Stable occurrence identity, not object caption, visible index, or
    /// shared domain-object id. Several occurrences of one object are legal.
    pub key: String,
    pub parent: Option<String>,
    pub label: String,
    /// Row eligibility only; ancestors must be expanded, but do not imply
    /// descendant Enabled. An owner may disable an entire subtree itself.
    pub enabled: bool,
    pub has_children: bool,
    pub expanded: bool,
    pub children: Children,
}

/// Parent before child; sibling order follows declaration order. A source
/// sends a complete bounded window of loaded branches, not a virtual provider.
#[derive(Clone, Debug, Serialize)]
pub(crate) struct Snapshot {
    pub nodes: Vec<Node>,
    pub selection: Selection,
}

/// Derived immutable indices. Tree drawing must only consume this snapshot.
#[derive(Clone, Debug)]
pub(crate) struct Resolved {
    pub nodes: Vec<Node>,
    pub selected: Option<String>,
    pub roots: Vec<usize>,
    pub children: Vec<Vec<usize>>,
    pub depths: Vec<usize>,
    pub visible: Vec<usize>,
    index: HashMap<String, usize>,
    visible_set: HashSet<usize>,
}

impl Resolved {
    pub(crate) fn node(&self, id: &str) -> Option<&Node> {
        self.index.get(id).map(|i| &self.nodes[*i])
    }

    pub(crate) fn reachable(&self, id: &str) -> bool {
        self.index
            .get(id)
            .is_some_and(|i| self.visible_set.contains(i) && self.nodes[*i].enabled)
    }
}

struct Budget(usize);
impl Write for Budget {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0 = self
            .0
            .checked_add(bytes.len())
            .filter(|n| *n <= owner::MAX_SNAPSHOT_BYTES)
            .ok_or_else(|| {
                io::Error::new(
                    io::ErrorKind::InvalidData,
                    "tree snapshot exceeds byte budget",
                )
            })?;
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

impl Snapshot {
    fn resolve(self, old_selected: Option<&str>) -> Result<Resolved, Code> {
        if self.nodes.len() > MAX_NODES {
            return Err(OUT_OF_RANGE);
        }
        serde_json::to_writer(Budget(0), &self).map_err(|_| OUT_OF_RANGE)?;
        let count = self.nodes.len();
        let mut index: HashMap<String, usize> = HashMap::with_capacity(count);
        let mut roots = Vec::new();
        let mut children = vec![Vec::new(); count];
        let mut depths = vec![0; count];
        let mut requests = HashSet::new();

        for (i, node) in self.nodes.iter().enumerate() {
            if !key(&node.key) || !cell_value(&node.label) || index.contains_key(&node.key) {
                return Err(INVALID_SCHEMA);
            }
            if node.has_children == matches!(&node.children, Children::Leaf)
                || (!node.has_children && node.expanded)
            {
                return Err(INVALID_SCHEMA);
            }
            match &node.children {
                Children::Unloaded if node.expanded => return Err(INVALID_SCHEMA),
                Children::Partial { continuation } if !key(continuation) => {
                    return Err(INVALID_SCHEMA)
                }
                Children::Loading {
                    request,
                    continuation,
                } => {
                    if !key(request)
                        || !requests.insert(request.clone())
                        || continuation.as_deref().is_some_and(|c| !key(c))
                    {
                        return Err(INVALID_SCHEMA);
                    }
                }
                _ => (),
            }

            if let Some(parent) = &node.parent {
                let p = *index.get(parent).ok_or(INVALID_SCHEMA)?;
                // Parent-before-child simultaneously rejects self, missing and
                // cyclic ancestry. Sibling order is never sorted by label here.
                if !self.nodes[p].has_children {
                    return Err(INVALID_SCHEMA);
                }
                depths[i] = depths[p] + 1;
                if depths[i] > MAX_DEPTH {
                    return Err(OUT_OF_RANGE);
                }
                children[p].push(i);
            } else {
                roots.push(i);
            }
            index.insert(node.key.clone(), i);
        }
        for (i, node) in self.nodes.iter().enumerate() {
            if !children[i].is_empty()
                && matches!(
                    &node.children,
                    Children::Unloaded
                        | Children::Loading {
                            continuation: None,
                            ..
                        }
                )
            {
                return Err(INVALID_SCHEMA);
            }
        }

        // Derive the accessible outline once. Input need not be a contiguous
        // depth-first listing, only parent-before-child and ordered siblings.
        let mut visible = Vec::with_capacity(count);
        let mut pending: Vec<usize> = roots.iter().rev().copied().collect();
        while let Some(i) = pending.pop() {
            visible.push(i);
            if self.nodes[i].expanded {
                pending.extend(children[i].iter().rev().copied());
            }
        }
        let visible_set: HashSet<usize> = visible.iter().copied().collect();
        let eligible = |id: &str| {
            index
                .get(id)
                .is_some_and(|i| visible_set.contains(i) && self.nodes[*i].enabled)
        };
        let selected = match self.selection {
            Selection::Keep => old_selected.filter(|id| eligible(id)).map(str::to_owned),
            Selection::Clear => None,
            Selection::Key(id) if eligible(&id) => Some(id),
            Selection::Key(_) => return Err(INVALID_SCHEMA),
        };
        Ok(Resolved {
            nodes: self.nodes,
            selected,
            roots,
            children,
            depths,
            visible,
            index,
            visible_set,
        })
    }
}

/// Source-owned model. A generation is reserved by the host (never reused
/// across tree/host recreation); every accepted snapshot advances revision
/// even if all display properties happen to be identical.
#[derive(Debug)]
pub(crate) struct Model {
    version: Version,
    snapshot: Arc<Resolved>,
    pending: HashMap<String, PageReceipt>,
    // Internal typed model or externally buffer-admitted source. Once
    // external, an ordinary internal mutation must not bypass the full
    // readback budget or owner's exact complete receipt publication.
    external_profile: bool,
}

impl Model {
    pub(crate) fn install(generation: u64, snapshot: Snapshot) -> Result<Self, Code> {
        // Internal typed callers share the exact preparation path. They do
        // not require the stricter external readback/capacity contract.
        PreparedModel::install(generation, snapshot)?.commit_install().map(|(model, _)| model)
    }

    pub(crate) fn version(&self) -> Version {
        self.version
    }
    pub(crate) fn snapshot(&self) -> &Arc<Resolved> {
        &self.snapshot
    }

    pub(crate) fn external_profile(&self) -> bool { self.external_profile }

    /// Every accepted full snapshot opens a new revision. A prior request must
    /// be explicitly retired or replaced by a newly issued request, never
    /// silently rebased. The owner can cancel the reported work after commit.
    pub(crate) fn replace(
        &mut self,
        expected: Version,
        snapshot: Snapshot,
    ) -> Result<Publication, Code> {
        if self.external_profile { return Err(STALE); }
        self.prepare_replace(expected, snapshot)?.commit_replace(self)
    }

    pub(crate) fn prepare_replace(
        &self,
        expected: Version,
        snapshot: Snapshot,
    ) -> Result<PreparedModel, Code> {
        self.prepare(expected, snapshot, None)
    }

    fn prepare(
        &self,
        expected: Version,
        snapshot: Snapshot,
        completed: Option<&PageReceipt>,
    ) -> Result<PreparedModel, Code> {
        if self.version != expected {
            return Err(STALE);
        }
        let next = Version {
            generation: expected.generation,
            revision: expected.revision.checked_add(1).ok_or(OUT_OF_RANGE)?,
        };
        let resolved = Arc::new(snapshot.resolve(self.snapshot.selected.as_deref())?);
        let pending = collect_pending(&resolved, next, Some(&self.pending))?;
        // Copy the complete deterministic prior declaration order without
        // mutating the old model. A short output or failed preparation is
        // observable as no commit, no source request retirement and no redraw.
        let retired = self.snapshot.nodes.iter()
            .filter_map(|node| self.pending.get(&node.key))
            .filter(|old| Some(*old) != completed)
            .cloned().collect();
        Ok(PreparedModel {
            prior: Some((expected, self.snapshot.clone())),
            next: Self { version: next, snapshot: resolved, pending, external_profile: self.external_profile },
            publication: Publication { version: next, retired },
            external_ready: false,
        })
    }

    /// Create an immutable async request receipt only for an owner-published
    /// pending branch. A later page must use this exact captured version,
    /// not the host's new version at the time the result happens to arrive.
    pub(crate) fn pending_page(&self, parent: &str) -> Result<PageReceipt, Code> {
        self.snapshot.node(parent).ok_or(UNKNOWN_CONTROL)?;
        self.pending.get(parent).cloned().ok_or(INVALID_SCHEMA)
    }

    /// Change only a detached owner draft, never the active snapshot or any
    /// external operation. Initial cancellation collapses the now-unloaded
    /// branch. Paged cancellation restores its cursor and keeps loaded children.
    /// Reissue reserves a different token for genuinely new work after commit.
    pub(crate) fn prepare_pending(
        &self,
        draft: &mut Snapshot,
        receipt: &PageReceipt,
        decision: PendingDecision<'_>,
    ) -> Result<(), Code> {
        if self.version != receipt.expected || self.pending.get(&receipt.parent) != Some(receipt) {
            return Err(STALE);
        }
        if draft.nodes.len() > MAX_NODES {
            return Err(OUT_OF_RANGE);
        }
        if let PendingDecision::Reissue(token) = decision {
            if !key(token) || self.pending.values().any(|p| p.request == token)
                || draft.nodes.iter().any(|node| matches!(&node.children, Children::Loading { request, .. } if request == token))
            {
                return Err(INVALID_SCHEMA);
            }
        }
        let node = draft
            .nodes
            .iter_mut()
            .find(|n| n.key == receipt.parent)
            .ok_or(STALE)?;
        if !matches!(&node.children, Children::Loading { request, continuation }
            if request == &receipt.request && continuation == &receipt.continuation)
        {
            return Err(STALE);
        }
        node.children = match decision {
            PendingDecision::Cancel => match &receipt.continuation {
                Some(cursor) => Children::Partial {
                    continuation: cursor.clone(),
                },
                None => {
                    node.expanded = false;
                    Children::Unloaded
                }
            },
            PendingDecision::Reissue(token) => Children::Loading {
                request: token.to_owned(),
                continuation: receipt.continuation.clone(),
            },
        };
        Ok(())
    }

    /// Accept a detached full authoritative snapshot from a completed page.
    /// Current interactive scope is irrelevant to source publication: a
    /// hidden tree may receive fresh source data. If a source changed/removes
    /// or collapses the branch before completion the old receipt is stale;
    /// no automatic merge/retry.
    pub(crate) fn complete_page(
        &mut self,
        receipt: &PageReceipt,
        snapshot: Snapshot,
    ) -> Result<Publication, Code> {
        if self.external_profile { return Err(STALE); }
        self.prepare_complete_page(receipt, snapshot)?.commit_replace(self)
    }

    pub(crate) fn prepare_complete_page(
        &self,
        receipt: &PageReceipt,
        snapshot: Snapshot,
    ) -> Result<PreparedModel, Code> {
        if self.version != receipt.expected {
            return Err(STALE);
        }
        let current = self.pending_page(&receipt.parent).map_err(|_| STALE)?;
        if &current != receipt {
            return Err(STALE);
        }
        // A successful completion must resolve the same requested occurrence
        // to a branch with known or still-partial children. Error/cancellation
        // is an explicit ordinary owner replacement, not a forged completion.
        if snapshot.nodes.len() > MAX_NODES {
            return Err(OUT_OF_RANGE);
        }
        let parent = snapshot
            .nodes
            .iter()
            .find(|row| row.key == receipt.parent)
            .ok_or(INVALID_SCHEMA)?;
        match &parent.children {
            Children::Complete => (),
            Children::Partial { continuation }
                if receipt.continuation.as_ref() != Some(continuation) =>
            {
                ()
            }
            _ => return Err(INVALID_SCHEMA),
        }
        self.prepare(receipt.expected, snapshot, Some(receipt))
    }

    /// Complete exact state readback for the external profile. Admission
    /// checks the worst-width copy before publication; existing internal
    /// model consumers do not acquire a fictitious external capability.
    pub(crate) fn readback_wire(&self, scope: Scope) -> Result<Vec<u8>, Code> {
        let value = StateWire {
            version: self.version,
            scope: ScopeWire { interactive: scope.interactive, token: scope.token },
            nodes: &self.snapshot.nodes,
            selected: self.snapshot.selected.as_deref(),
            pending: self.ordered_pending(None),
        };
        encode_bounded(&value)
    }

    fn ordered_pending(&self, worst_version: Option<Version>) -> Vec<ReceiptWireRef<'_>> {
        // Pending is keyed for exact lookup, but wire order follows the
        // original source declaration order, never HashMap iteration.
        self.snapshot.nodes.iter().filter_map(|node| self.pending.get(&node.key))
            .map(|r| ReceiptWireRef {
                expected: worst_version.unwrap_or(r.expected), parent: &r.parent, request: &r.request,
                continuation: r.continuation.as_deref(),
            }).collect()
    }

    fn validate_external_readback(&self) -> Result<(), Code> {
        // A near-budget tree plus repeated pending receipts could be
        // unreadable even though the source snapshot alone fits. Reserve
        // maximum decimal widths for every version and scope marker.
        let version = Version { generation: u64::MAX, revision: u64::MAX };
        let value = StateWire {
            version,
            scope: ScopeWire { interactive: false, token: u64::MAX },
            nodes: &self.snapshot.nodes,
            selected: self.snapshot.selected.as_deref(),
            pending: self.ordered_pending(Some(version)),
        };
        bounded_len(&value).map(|_| ())
    }
}

/// Worker-local detached preparation. No Clone, no external permit,
/// no source work or mutation. Host consumes in the same FIFO turn after
/// exact authority/capacity proof. Defensively reject an alien model even
/// if a future caller accidentally tries to retain this preparation.
#[derive(Debug)]
pub(crate) struct PreparedModel {
    prior: Option<(Version, Arc<Resolved>)>,
    next: Model,
    publication: Publication,
    external_ready: bool,
}

impl PreparedModel {
    pub(crate) fn install(generation: u64, snapshot: Snapshot) -> Result<Self, Code> {
        if generation == 0 { return Err(INVALID_SCHEMA); }
        let version = Version { generation, revision: 1 };
        let snapshot = Arc::new(snapshot.resolve(None)?);
        let pending = collect_pending(&snapshot, version, None)?;
        Ok(Self {
            prior: None,
            next: Model { version, snapshot, pending, external_profile: false },
            publication: Publication { version, retired: Vec::new() },
            external_ready: false,
        })
    }

    pub(crate) fn version(&self) -> Version { self.next.version }
    pub(crate) fn snapshot(&self) -> &Arc<Resolved> { &self.next.snapshot }

    pub(crate) fn commit_install(self) -> Result<(Model, Publication), Code> {
        if self.prior.is_some() || (self.next.external_profile && !self.external_ready) {
            return Err(STALE);
        }
        Ok((self.next, self.publication))
    }

    pub(crate) fn commit_replace(self, model: &mut Model) -> Result<Publication, Code> {
        let Some((version, source)) = self.prior.as_ref() else { return Err(STALE); };
        if model.version != *version || !Arc::ptr_eq(&model.snapshot, source)
            || model.external_profile != self.next.external_profile
            || (model.external_profile && !self.external_ready)
        {
            return Err(STALE);
        }
        *model = self.next;
        Ok(self.publication)
    }

    /// Serialize exact complete old retired/new current lists and preflight
    /// the future full readback before any live mutation. A short capacity
    /// is a known-no-effect result with required bytes including NUL.
    fn external_wire(&self, capacity: usize) -> Result<PreparedWire, Code> {
        self.next.validate_external_readback()?;
        let value = PublicationWire {
            version: self.next.version,
            retired: &self.publication.retired,
            current: self.next.ordered_pending(None),
        };
        let required = bounded_len(&value)?;
        if capacity < required {
            return Ok(PreparedWire::Short { required });
        }
        let bytes = encode_bounded_at(&value, required)?;
        Ok(PreparedWire::Ready { bytes })
    }

    /// Consume the local preparation into a bounded external commit result.
    /// A successful install gains external ownership only after complete
    /// readback/response preflight. Existing internal models cannot be
    /// adopted without their original registry; a short drops the inert
    /// preparation and leaves the actual live model untouched.
    pub(crate) fn for_external(mut self, capacity: usize) -> Result<BufferedPreparation, Code> {
        if self.prior.is_some() && !self.next.external_profile { return Err(STALE); }
        match self.external_wire(capacity)? {
            PreparedWire::Short { required } => Ok(BufferedPreparation::Short { required }),
            PreparedWire::Ready { bytes } => {
                if self.prior.is_none() { self.next.external_profile = true; }
                self.external_ready = true;
                Ok(BufferedPreparation::Ready { prepared: self, bytes })
            }
        }
    }
}

#[must_use]
#[derive(Debug)]
pub(crate) enum BufferedPreparation {
    Short { required: usize },
    Ready { prepared: PreparedModel, bytes: Vec<u8> },
}

#[derive(Debug, PartialEq, Eq)]
enum PreparedWire {
    Short { required: usize },
    Ready { bytes: Vec<u8> },
}

#[derive(Serialize)]
struct ReceiptWireRef<'a> {
    expected: Version,
    parent: &'a str,
    request: &'a str,
    continuation: Option<&'a str>,
}

#[derive(Serialize)]
struct ScopeWire {
    interactive: bool,
    token: u64,
}

#[derive(Serialize)]
struct StateWire<'a> {
    version: Version,
    scope: ScopeWire,
    nodes: &'a [Node],
    selected: Option<&'a str>,
    pending: Vec<ReceiptWireRef<'a>>,
}

#[derive(Serialize)]
struct PublicationWire<'a> {
    version: Version,
    retired: &'a [PageReceipt],
    current: Vec<ReceiptWireRef<'a>>,
}

/// Count the actual escaped output and reserve its final NUL in the same
/// 16 MiB ABI bound. Unlike the existing source snapshot budget, this is
/// the complete readback/publication envelope.
struct OutputBudget(usize);
impl Write for OutputBudget {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0 = self.0.checked_add(bytes.len())
            .filter(|n| *n < crate::MAX_INPUT_BYTES)
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData,
                "tree external output exceeds byte budget"))?;
        Ok(bytes.len())
    }
    fn flush(&mut self) -> io::Result<()> { Ok(()) }
}

fn bounded_len(value: &impl Serialize) -> Result<usize, Code> {
    let mut budget = OutputBudget(0);
    serde_json::to_writer(&mut budget, value).map_err(|_| OUT_OF_RANGE)?;
    budget.0.checked_add(1).ok_or(OUT_OF_RANGE)
}

struct ExactOutput {
    bytes: Vec<u8>,
    limit: usize,
}
impl Write for ExactOutput {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        self.bytes.len().checked_add(data.len()).filter(|n| *n <= self.limit)
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData,
                "tree encoded output diverged from measured length"))?;
        self.bytes.extend_from_slice(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> io::Result<()> { Ok(()) }
}

fn encode_bounded_at(value: &impl Serialize, required: usize) -> Result<Vec<u8>, Code> {
    // Check allocation and actual length before a caller can commit this
    // preparation. Encoded bytes are owned, not external caller memory.
    // Even a future divergent serializer cannot grow past measured size.
    if required == 0 || required > crate::MAX_INPUT_BYTES { return Err(OUT_OF_RANGE); }
    let mut out = ExactOutput { bytes: Vec::new(), limit: required - 1 };
    out.bytes.try_reserve_exact(required).map_err(|_| OUT_OF_RANGE)?;
    serde_json::to_writer(&mut out, value).map_err(|_| OUT_OF_RANGE)?;
    if out.bytes.len() != out.limit { return Err(OUT_OF_RANGE); }
    out.bytes.push(0);
    Ok(out.bytes)
}

fn encode_bounded(value: &impl Serialize) -> Result<Vec<u8>, Code> {
    encode_bounded_at(value, bounded_len(value)?)
}

fn collect_pending(
    rows: &Resolved,
    version: Version,
    prior: Option<&HashMap<String, PageReceipt>>,
) -> Result<HashMap<String, PageReceipt>, Code> {
    let prior_tokens: HashSet<&str> = prior
        .into_iter()
        .flat_map(|requests| requests.values())
        .map(|p| p.request.as_str())
        .collect();
    let mut pending = HashMap::new();
    for node in &rows.nodes {
        let Children::Loading {
            request,
            continuation,
        } = &node.children
        else {
            continue;
        };
        // A full-tree CAS invalidates every old full-snapshot receipt. Keeping
        // its token in Loading would advertise work which cannot ever complete.
        if prior_tokens.contains(request.as_str()) {
            return Err(INVALID_SCHEMA);
        }
        let issued = PageReceipt {
            expected: version,
            parent: node.key.clone(),
            request: request.clone(),
            continuation: continuation.clone(),
        };
        pending.insert(node.key.clone(), issued);
    }
    Ok(pending)
}

/// Accepted state and requests cancelled/superseded by it. Does not include
/// the receipt which just completed. Host callbacks must run after commit.
#[must_use]
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Publication {
    pub version: Version,
    pub retired: Vec<PageReceipt>,
}

#[derive(Clone, Copy, Debug)]
pub(crate) enum PendingDecision<'a> {
    Cancel,
    Reissue(&'a str),
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct PageReceipt {
    pub expected: Version,
    pub parent: String,
    pub request: String,
    pub continuation: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub(crate) enum Action {
    Select {
        key: String,
    },
    Expand {
        key: String,
        open: bool,
    },
    /// A Rune branch-row press may select and toggle in the same native event
    /// turn. Send one compound owner decision, never sequential partial CAS.
    SelectExpand {
        key: String,
        open: bool,
    },
    Open {
        key: String,
    },
    /// Dedicated non-data action for a visible incomplete branch. No magic
    /// selectable "more" row or collision-prone synthetic business key.
    MoreChildren {
        parent: String,
        continuation: String,
    },
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct Proposal {
    pub version: Version,
    pub scope: u64,
    pub action: Action,
}

impl Proposal {
    /// Validate a rendered gesture against exact source version plus actual
    /// eligibility token supplied by the host. No provider or mutation follows
    /// unless the owner explicitly acts and publishes a replacement.
    pub(crate) fn from_action(
        model: &Model,
        displayed_version: Version,
        displayed_scope: u64,
        current_scope: Scope,
        action: Action,
    ) -> Result<Self, Code> {
        if displayed_version != model.version
            || !current_scope.interactive
            || displayed_scope != current_scope.token
        {
            return Err(STALE);
        }
        let id = match &action {
            Action::Select { key }
            | Action::Expand { key, .. }
            | Action::SelectExpand { key, .. }
            | Action::Open { key } => key,
            Action::MoreChildren { parent, .. } => parent,
        };
        let node = model.snapshot.node(id).ok_or(UNKNOWN_CONTROL)?;
        if !model.snapshot.reachable(id) {
            return Err(STALE);
        }
        match &action {
            Action::Select { .. } | Action::Open { .. } => (),
            Action::Expand { open, .. } | Action::SelectExpand { open, .. }
                if node.has_children && node.expanded != *open =>
            {
                ()
            }
            Action::MoreChildren { continuation, .. }
                if node.expanded
                    && matches!(&node.children, Children::Partial { continuation: current } if current == continuation) =>
            {
                ()
            }
            _ => return Err(INVALID_SCHEMA),
        }
        Ok(Self {
            version: displayed_version,
            scope: displayed_scope,
            action,
        })
    }
}

/// Private candidate wire grammar only. There is no C entry point, endpoint,
/// renderer, or implicit provider behind these decoding functions.
pub(crate) mod wire {
    use super::*;
    use serde::{
        de::{
            value::MapAccessDeserializer, DeserializeOwned, DeserializeSeed, Error as _, MapAccess,
            SeqAccess, Visitor,
        },
        Deserialize, Deserializer,
    };
    use std::{fmt, marker::PhantomData};

    const EXCESS: &str = "owner tree node count exceeded";

    /// Named records only. Forward the original streaming map, never a generic
    /// Content/Value tree or the positional form accepted by derived structs.
    struct Object<T>(T);
    impl<'de, T: Deserialize<'de>> Deserialize<'de> for Object<T> {
        fn deserialize<D: Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
            struct Named<T>(PhantomData<T>);
            impl<'de, T: Deserialize<'de>> Visitor<'de> for Named<T> {
                type Value = Object<T>;
                fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                    f.write_str("a named owner tree object")
                }
                fn visit_map<A: MapAccess<'de>>(self, map: A) -> Result<Self::Value, A::Error> {
                    T::deserialize(MapAccessDeserializer::new(map)).map(Object)
                }
            }
            de.deserialize_map(Named(PhantomData))
        }
    }

    /// Check field size/characters before retaining ordinary borrowed JSON
    /// strings. Escaped source strings may use serde_json's input-bounded scratch.
    struct Text<const KEY: bool>(String);
    impl<'de, const KEY: bool> Deserialize<'de> for Text<KEY> {
        fn deserialize<D: Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
            struct Short<const KEY: bool>;
            impl<'de, const KEY: bool> Visitor<'de> for Short<KEY> {
                type Value = Text<KEY>;
                fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                    f.write_str("a bounded tree string")
                }
                fn visit_str<E: serde::de::Error>(self, s: &str) -> Result<Self::Value, E> {
                    if if KEY { key(s) } else { cell_value(s) } {
                        Ok(Text(s.to_owned()))
                    } else {
                        Err(E::custom("invalid tree key or label"))
                    }
                }
            }
            de.deserialize_str(Short::<KEY>)
        }
    }
    type Key = Text<true>;

    // Missing fields are distinct from explicit null. A nullable parent and
    // loading/receipt continuation are explicitly present in the wire grammar.
    fn present<'de, D: Deserializer<'de>, T: Deserialize<'de>>(
        de: D,
    ) -> Result<Option<T>, D::Error> {
        T::deserialize(de).map(Some)
    }
    fn nullable<'de, D: Deserializer<'de>, T: Deserialize<'de>>(
        de: D,
    ) -> Result<Option<T>, D::Error> {
        Option::<T>::deserialize(de)
    }

    // field_identifier asks the JSON decoder for an identifier/string, not
    // serde's externally-tagged enum representation (which also permits maps).
    #[derive(Deserialize)]
    #[serde(field_identifier, rename_all = "snake_case")]
    enum StateTag {
        Leaf,
        Unloaded,
        Complete,
        Partial,
        Loading,
    }
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct ChildWire {
        state: StateTag,
        #[serde(default, deserialize_with = "present")]
        request: Option<Key>,
        #[serde(default, deserialize_with = "present")]
        continuation: Option<Option<Key>>,
    }
    impl ChildWire {
        fn value(self) -> Option<Children> {
            match (self.state, self.request, self.continuation) {
                (StateTag::Leaf, None, None) => Some(Children::Leaf),
                (StateTag::Unloaded, None, None) => Some(Children::Unloaded),
                (StateTag::Complete, None, None) => Some(Children::Complete),
                (StateTag::Partial, None, Some(Some(c))) => {
                    Some(Children::Partial { continuation: c.0 })
                }
                (StateTag::Loading, Some(r), Some(c)) => Some(Children::Loading {
                    request: r.0,
                    continuation: c.map(|x| x.0),
                }),
                _ => None,
            }
        }
    }

    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct NodeWire {
        key: Key,
        #[serde(deserialize_with = "nullable")]
        parent: Option<Key>,
        label: Text<false>,
        enabled: bool,
        has_children: bool,
        expanded: bool,
        children: Object<ChildWire>,
    }
    struct Extra;
    impl<'de> DeserializeSeed<'de> for Extra {
        type Value = ();
        fn deserialize<D: Deserializer<'de>>(self, _: D) -> Result<(), D::Error> {
            Err(D::Error::custom(EXCESS))
        }
    }
    fn nodes<'de, D: Deserializer<'de>>(de: D) -> Result<Vec<Node>, D::Error> {
        struct Items;
        impl<'de> Visitor<'de> for Items {
            type Value = Vec<Node>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a bounded array of owner tree nodes")
            }
            fn visit_seq<A: SeqAccess<'de>>(self, mut a: A) -> Result<Self::Value, A::Error> {
                let mut v = Vec::with_capacity(a.size_hint().unwrap_or(0).min(MAX_NODES));
                while v.len() < MAX_NODES {
                    let Some(Object(n)) = a.next_element::<Object<NodeWire>>()? else {
                        return Ok(v);
                    };
                    v.push(Node {
                        key: n.key.0,
                        parent: n.parent.map(|x| x.0),
                        label: n.label.0,
                        enabled: n.enabled,
                        has_children: n.has_children,
                        expanded: n.expanded,
                        children: n
                            .children
                            .0
                            .value()
                            .ok_or_else(|| A::Error::custom("invalid tree children fields"))?,
                    });
                }
                if a.next_element_seed(Extra)?.is_some() {
                    return Err(A::Error::custom(EXCESS));
                }
                Ok(v)
            }
        }
        de.deserialize_seq(Items)
    }

    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct SnapshotWire {
        #[serde(deserialize_with = "nodes")]
        nodes: Vec<Node>,
        selection: Selection,
    }
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct ReceiptWire {
        expected: Object<Version>,
        parent: Key,
        request: Key,
        #[serde(deserialize_with = "nullable")]
        continuation: Option<Key>,
    }
    #[derive(Deserialize)]
    #[serde(field_identifier, rename_all = "snake_case")]
    enum UpdateTag {
        Install,
        Replace,
        CompletePage,
    }
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct UpdateWire {
        op: UpdateTag,
        snapshot: Object<SnapshotWire>,
        #[serde(default, deserialize_with = "present")]
        expected: Option<Object<Version>>,
        #[serde(default, deserialize_with = "present")]
        receipt: Option<Object<ReceiptWire>>,
    }
    #[derive(Debug)]
    pub(crate) enum Update {
        Install(Snapshot),
        Replace {
            expected: Version,
            snapshot: Snapshot,
        },
        CompletePage {
            receipt: PageReceipt,
            snapshot: Snapshot,
        },
    }

    fn read<T: DeserializeOwned>(raw: &str) -> Result<T, Code> {
        if raw.len() > crate::MAX_INPUT_BYTES {
            return Err(OUT_OF_RANGE);
        }
        serde_json::from_str(raw).map_err(|e| {
            if e.is_data() && e.to_string().starts_with(EXCESS) {
                OUT_OF_RANGE
            } else {
                INVALID_SCHEMA
            }
        })
    }

    /// Only decode here; typed model publication performs structural, CAS,
    /// and encoded snapshot-budget validation before changing any state.
    pub(crate) fn parse_update(raw: &str) -> Result<Update, Code> {
        let Object(w): Object<UpdateWire> = read(raw)?;
        let s = w.snapshot.0;
        if matches!(&s.selection,Selection::Key(k) if !key(k)) {
            return Err(INVALID_SCHEMA);
        }
        let snapshot = Snapshot {
            nodes: s.nodes,
            selection: s.selection,
        };
        match (w.op, w.expected, w.receipt) {
            (UpdateTag::Install, None, None) => Ok(Update::Install(snapshot)),
            (UpdateTag::Replace, Some(Object(expected)), None) => {
                Ok(Update::Replace { expected, snapshot })
            }
            (UpdateTag::CompletePage, None, Some(Object(r))) => Ok(Update::CompletePage {
                receipt: PageReceipt {
                    expected: r.expected.0,
                    parent: r.parent.0,
                    request: r.request.0,
                    continuation: r.continuation.map(|x| x.0),
                },
                snapshot,
            }),
            _ => Err(INVALID_SCHEMA),
        }
    }

    #[derive(Deserialize)]
    #[serde(field_identifier, rename_all = "snake_case")]
    enum Op {
        Select,
        Expand,
        SelectExpand,
        Open,
        MoreChildren,
    }
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct Gesture {
        op: Op,
        #[serde(default, deserialize_with = "present")]
        key: Option<Key>,
        #[serde(default, deserialize_with = "present")]
        open: Option<bool>,
        #[serde(default, deserialize_with = "present")]
        parent: Option<Key>,
        #[serde(default, deserialize_with = "present")]
        continuation: Option<Key>,
    }
    /// An accepted payload is still inert. Validate the rendered version and
    /// host scope with Proposal::from_action before attempting owner dispatch.
    pub(crate) fn parse_action(raw: &str) -> Result<Action, Code> {
        let Object(g): Object<Gesture> = read(raw)?;
        match (g.op, g.key, g.open, g.parent, g.continuation) {
            (Op::Select, Some(k), None, None, None) => Ok(Action::Select { key: k.0 }),
            (Op::Open, Some(k), None, None, None) => Ok(Action::Open { key: k.0 }),
            (Op::Expand, Some(k), Some(open), None, None) => Ok(Action::Expand { key: k.0, open }),
            (Op::SelectExpand, Some(k), Some(open), None, None) => {
                Ok(Action::SelectExpand { key: k.0, open })
            }
            (Op::MoreChildren, None, None, Some(p), Some(c)) => Ok(Action::MoreChildren {
                parent: p.0,
                continuation: c.0,
            }),
            _ => Err(INVALID_SCHEMA),
        }
    }
}

#[cfg(test)]
#[path = "data_nav_owner_tree_tests.rs"]
mod tests;
