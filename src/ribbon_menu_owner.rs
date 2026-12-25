// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal candidate: authority for owner-populated menu gestures. No FFI,
//! runtime or production call sites until the independently reviewed next wave.
//! Invoke only inside the authoritative host actor; the caller validates each
//! path/placement and constructs the replacement model transaction separately.

use std::collections::{HashMap, HashSet, VecDeque};

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Owner {
    pub epoch: u64,
    // Non-reused GUI/runtime incarnation, including detach and rebind.
    pub gui_scope: u64,
    pub mount: String,
    pub generation: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Placement {
    Control,
    QuickAccess(String),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Branch {
    pub owner: Owner,
    pub gesture: u64,
    pub serial: u64,
    pub placement: Placement,
    pub path: Vec<String>,
    // Exact owner-controlled declarations from root to leaf, not just the leaf.
    pub managed: Vec<bool>,
    // Every renderer callback captures this full Branch at construction.
    pub model_revision: u64,
}
impl Branch {
    fn same_identity(&self, other: &Self) -> bool {
        self.owner == other.owner
            && self.gesture == other.gesture
            && self.serial == other.serial
            && self.placement == other.placement
            && self.path == other.path
            && self.managed == other.managed
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Request {
    pub branch: Branch,
    pub id: u64,
    pub revision: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum CloseReason {
    Dismissed,
    Replaced,
    BranchChanged,
    Invalidated,
    Rejected,
    Deactivated,
    // Separate from generic eligibility loss.
    OutsideObserved,
    OwnerDeactivated,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Lifecycle {
    Requested(Request),
    Opened {
        request: Request,
        revision: u64,
    },
    Closed {
        request: Request,
        was_opened: bool,
        reason: CloseReason,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Reject {
    Stale,
    Invalid,
    Exhausted,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Phase {
    Pending,
    Accepted(u64),
    Opened(u64),
}

#[derive(Clone, Debug)]
struct Level {
    request: Request,
    phase: Phase,
    // Requested is an effect, not proof that the source OnPopup ran. Only the
    // live recipient can claim delivery immediately before entering its handler.
    delivered: bool,
    opened_delivered: bool,
}
impl Level {
    fn new(request: Request) -> Self {
        Self {
            request,
            phase: Phase::Pending,
            delivered: false,
            opened_delivered: false,
        }
    }
}

#[derive(Clone, Debug)]
struct Gesture {
    branch: Branch,
    levels: Vec<Level>,
}

/// One host actor owns this counter independently of model/runtime incarnations.
/// No callback may be executed while this ledger/model transaction is borrowed.
#[derive(Clone, Default, Debug)]
pub(crate) struct Ledger {
    last_id: u64,
    active: Option<Gesture>,
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 256
        && id
            .chars()
            .all(|c| c.is_alphanumeric() || matches!(c, '_' | '-' | '.' | ':'))
}
fn valid_path(path: &[String]) -> bool {
    !path.is_empty()
        && path.len() <= 32
        && path
            .iter()
            .enumerate()
            .all(|(i, id)| valid_id(id) && !path[..i].contains(id))
}
fn retired(level: Level, reason: CloseReason) -> Option<Lifecycle> {
    // Closing an undelivered request must not invoke source OnCloseUp. Queued
    // stale Requested effects are refused when the dispatcher claims delivery.
    level.delivered.then_some(Lifecycle::Closed {
        request: level.request,
        was_opened: matches!(level.phase, Phase::Opened(_)),
        reason,
    })
}
fn close_levels(g: Gesture, reason: CloseReason) -> Vec<Lifecycle> {
    g.levels
        .into_iter()
        .rev()
        .filter_map(|l| retired(l, reason))
        .collect()
}

/// Structural-policy preflight; the actual Ribbon parser/graph validator must
/// also verify parent/kind/hierarchy, labels, images, quotas and references.
/// External QAT/utility/etc references to transient descendants are rejected,
/// including IDs reintroduced by the replacement. The declared root is outside.
pub(crate) fn validate_transient_membership(
    outside: &[String],
    old: &[String],
    proposed: &[String],
    external_refs: &[String],
) -> Result<(), Reject> {
    let set = |ids: &[String]| -> Result<HashSet<String>, Reject> {
        if ids.len() > 4096 || ids.iter().any(|s| !valid_id(s)) {
            return Err(Reject::Invalid);
        }
        let result: HashSet<_> = ids.iter().cloned().collect();
        if result.len() != ids.len() {
            return Err(Reject::Invalid);
        }
        Ok(result)
    };
    let outside = set(outside)?;
    let old = set(old)?;
    let proposed = set(proposed)?;
    if outside.len() + proposed.len() > 4096
        || !outside.is_disjoint(&old)
        || !outside.is_disjoint(&proposed)
        || external_refs
            .iter()
            .any(|r| old.contains(r) || proposed.contains(r))
    {
        return Err(Reject::Invalid);
    }
    Ok(())
}

impl Ledger {
    fn reserve(&mut self, count: u64) -> Result<u64, Reject> {
        let end = self.last_id.checked_add(count).ok_or(Reject::Exhausted)?;
        let first = self.last_id + 1;
        self.last_id = end;
        Ok(first)
    }
    /// Caller validates the root, actual placement and visibility before begin.
    /// Empty explicitly owner-managed menus are eligible; static empty menus are not.
    pub(crate) fn begin(
        &mut self,
        owner: Owner,
        placement: Placement,
        root: String,
        controlled: bool,
        revision: u64,
    ) -> Result<(Branch, Vec<Lifecycle>), Reject> {
        if owner.epoch == 0
            || owner.gui_scope == 0
            || owner.generation == 0
            || revision == 0
            || owner.mount.is_empty()
            || owner.mount.len() > 256
            || owner.mount.contains('\0')
            || !valid_id(&root)
            || matches!(&placement,Placement::QuickAccess(id) if !valid_id(id))
        {
            return Err(Reject::Invalid);
        }
        let first = self.reserve(if controlled { 3 } else { 2 })?;
        let branch = Branch {
            owner,
            gesture: first,
            serial: first + 1,
            placement,
            path: vec![root],
            managed: vec![controlled],
            model_revision: revision,
        };
        let mut events = self
            .active
            .take()
            .map(|g| close_levels(g, CloseReason::Replaced))
            .unwrap_or_default();
        let mut levels = Vec::new();
        if controlled {
            let request = Request {
                branch: branch.clone(),
                id: first + 2,
                revision,
            };
            events.push(Lifecycle::Requested(request.clone()));
            levels.push(Level::new(request));
        }
        self.active = Some(Gesture {
            branch: branch.clone(),
            levels,
        });
        Ok((branch, events))
    }
    /// One newly entered edge from the current authorized common prefix. A
    /// move to an ancestor may close many levels; no new path may silently cross
    /// a dynamic ancestor. Caller validates the full current model path/flags.
    /// Use the exact Branch captured by the renderer, never read-current-at-click.
    pub(crate) fn navigate(
        &mut self,
        from: &Branch,
        path: Vec<String>,
        managed: Vec<bool>,
        live_revision: u64,
    ) -> Result<(Branch, Vec<Lifecycle>), Reject> {
        let g = self
            .active
            .as_ref()
            .filter(|g| g.branch == *from && g.branch.model_revision == live_revision)
            .ok_or(Reject::Stale)?;
        if live_revision == 0
            || !valid_path(&path)
            || path.len() != managed.len()
            || path.first() != from.path.first()
        {
            return Err(Reject::Invalid);
        }
        let common = path
            .iter()
            .zip(&from.path)
            .take_while(|(a, b)| a == b)
            .count();
        if managed[..common] != from.managed[..common] {
            return Err(Reject::Stale);
        }
        if path.len() > common + 1 {
            return Err(Reject::Invalid);
        }
        if path == from.path {
            return Ok((from.clone(), vec![]));
        }
        for l in &g.levels {
            let parent = &l.request.branch.path;
            if path.starts_with(parent)
                && path.len() > parent.len()
                && !matches!(l.phase, Phase::Opened(_))
            {
                return Err(Reject::Stale);
            }
        }
        let new_request =
            *managed.last().unwrap() && !g.levels.iter().any(|l| l.request.branch.path == path);
        let first = self.reserve(if new_request { 2 } else { 1 })?;
        let mut g = self.active.take().expect("validated gesture");
        let keep = g
            .levels
            .iter()
            .take_while(|l| path.starts_with(&l.request.branch.path))
            .count();
        let mut events: Vec<_> = g
            .levels
            .drain(keep..)
            .rev()
            .filter_map(|l| retired(l, CloseReason::BranchChanged))
            .collect();
        g.branch.serial = first;
        g.branch.path = path;
        g.branch.managed = managed;
        if new_request {
            let request = Request {
                branch: g.branch.clone(),
                id: first + 1,
                revision: live_revision,
            };
            events.push(Lifecycle::Requested(request.clone()));
            g.levels.push(Level::new(request));
        }
        let branch = g.branch.clone();
        self.active = Some(g);
        Ok((branch, events))
    }
    fn request_current(&self, request: &Request) -> Result<&Level, Reject> {
        let g = self
            .active
            .as_ref()
            .filter(|g| g.branch.same_identity(&request.branch))
            .ok_or(Reject::Stale)?;
        g.levels
            .last()
            .filter(|l| l.request == *request)
            .ok_or(Reject::Stale)
    }
    pub(super) fn active_request(&self, request: &Request) -> bool {
        self.active
            .as_ref()
            .is_some_and(|g| g.levels.iter().any(|l| l.request == *request))
    }
    fn request_effect_live(&self, request: &Request) -> bool {
        self.active
            .as_ref()
            .is_some_and(|g| g.branch.model_revision == request.revision)
            && self
                .request_current(request)
                .is_ok_and(|l| l.phase == Phase::Pending && !l.delivered)
    }
    fn opened_effect_live(&self, request: &Request, revision: u64) -> bool {
        self.active.as_ref().is_some_and(|g| {
            g.branch.owner == request.branch.owner
                && g.branch.gesture == request.branch.gesture
                && g.levels.iter().any(|l| {
                    l.request == *request
                        && l.phase == Phase::Opened(revision)
                        && l.delivered
                        && !l.opened_delivered
                })
        })
    }
    fn volatile_effect_live(&self, event: &Lifecycle) -> bool {
        match event {
            Lifecycle::Requested(r) => self.request_effect_live(r),
            Lifecycle::Opened { request, revision } => self.opened_effect_live(request, *revision),
            Lifecycle::Closed { .. } => true,
        }
    }
    /// Dispatch-time check/claim on the actor, immediately before the live owner
    /// callback begins. No sink means cancel the request without claiming it.
    /// A duplicate, retired or stale effect is never delivered.
    pub(crate) fn claim_request(&mut self, request: &Request, live_revision: u64) -> bool {
        if !self
            .active
            .as_ref()
            .is_some_and(|g| g.branch.model_revision == live_revision)
            || !self.request_current(request).is_ok_and(|l| {
                l.phase == Phase::Pending && !l.delivered && request.revision == live_revision
            })
        {
            return false;
        }
        self.active
            .as_mut()
            .unwrap()
            .levels
            .last_mut()
            .unwrap()
            .delivered = true;
        true
    }
    /// Recheck after arbitrary owner callback/modal and before preparing the
    /// replacement. Never auto-resolve an unclaimed or already consumed request.
    pub(crate) fn validate_resolution(
        &self,
        request: &Request,
        live_revision: u64,
    ) -> Result<(), Reject> {
        let l = self.request_current(request)?;
        if l.phase != Phase::Pending
            || !l.delivered
            || request.revision != live_revision
            || self.active.as_ref().unwrap().branch.model_revision != live_revision
        {
            return Err(Reject::Stale);
        }
        Ok(())
    }
    /// Prepare/validate candidate model externally first; consume the request
    /// and publish model+ledger atomically inside the actor, no callbacks between.
    pub(crate) fn accept_prepared(
        &mut self,
        request: &Request,
        live_revision: u64,
        accepted_revision: u64,
    ) -> Result<Branch, Reject> {
        self.validate_resolution(request, live_revision)?;
        if accepted_revision < live_revision {
            return Err(Reject::Invalid);
        }
        let g = self.active.as_mut().unwrap();
        g.levels.last_mut().unwrap().phase = Phase::Accepted(accepted_revision);
        g.branch.model_revision = accepted_revision;
        Ok(g.branch.clone())
    }
    /// Logical, not presented, open acknowledgment from the matching runtime.
    pub(crate) fn opened(
        &mut self,
        request: &Request,
        live_revision: u64,
    ) -> Result<Option<Lifecycle>, Reject> {
        if self
            .active
            .as_ref()
            .is_none_or(|g| g.branch.model_revision != live_revision)
        {
            return Err(Reject::Stale);
        }
        match self.request_current(request)?.phase {
            Phase::Accepted(revision) if revision == live_revision => {
                self.active
                    .as_mut()
                    .unwrap()
                    .levels
                    .last_mut()
                    .unwrap()
                    .phase = Phase::Opened(revision);
                Ok(Some(Lifecycle::Opened {
                    request: request.clone(),
                    revision,
                }))
            }
            Phase::Opened(revision) if revision == live_revision => Ok(None),
            _ => Err(Reject::Stale),
        }
    }
    /// Delivery of Opened is also fenced. A valid open ancestor can still be
    /// observed after moving to its descendant; a retired ancestor cannot.
    pub(crate) fn claim_opened(
        &mut self,
        request: &Request,
        opened_revision: u64,
        live_revision: u64,
    ) -> bool {
        let Some(g) = self.active.as_mut().filter(|g| {
            g.branch.owner == request.branch.owner
                && g.branch.gesture == request.branch.gesture
                && g.branch.model_revision == live_revision
        }) else {
            return false;
        };
        let Some(l) = g.levels.iter_mut().find(|l| {
            l.request == *request
                && l.phase == Phase::Opened(opened_revision)
                && l.delivered
                && !l.opened_delivered
        }) else {
            return false;
        };
        l.opened_delivered = true;
        true
    }
    /// Authoritative model commit reconciliation (also on eligibility/scope/
    /// placement/GUI change). A malformed or changed declaration/path retires
    /// the gesture. An unrelated revision advance invalidates pending/accepted
    /// levels immediately; fully open eligible scopes may be retained with a
    /// refreshed revision fence, rejecting prior renderer callbacks.
    pub(crate) fn reconcile(
        &mut self,
        owner: &Owner,
        placement: &Placement,
        path: &[String],
        managed: &[bool],
        live_revision: u64,
        eligible: bool,
    ) -> (Option<Branch>, Vec<Lifecycle>) {
        let Some(g) = self.active.as_ref() else {
            return (None, vec![]);
        };
        let valid = eligible
            && g.branch.owner == *owner
            && g.branch.placement == *placement
            && g.branch.path == path
            && g.branch.managed == managed
            && live_revision >= g.branch.model_revision;
        let stale_request = live_revision != g.branch.model_revision
            && g.levels
                .iter()
                .any(|l| !matches!(l.phase, Phase::Opened(_)));
        if !valid || stale_request {
            return (
                None,
                close_levels(self.active.take().unwrap(), CloseReason::Invalidated),
            );
        }
        let g = self.active.as_mut().unwrap();
        g.branch.model_revision = live_revision;
        (Some(g.branch.clone()), vec![])
    }
    /// Reject exact pending/accepted request; parent was previously authorized
    /// by one-edge navigation. If model eligibility changed, call reconcile
    /// first, rather than restoring a now-invalid parent. No leaf action/replay.
    pub(crate) fn cancel_request(
        &mut self,
        request: &Request,
        reason: CloseReason,
    ) -> Result<(Option<Branch>, Vec<Lifecycle>), Reject> {
        if !matches!(reason, CloseReason::Rejected | CloseReason::Invalidated) {
            return Err(Reject::Invalid);
        }
        if matches!(self.request_current(request)?.phase, Phase::Opened(_)) {
            return Err(Reject::Stale);
        }
        if request.branch.path.len() == 1 {
            return Ok((None, close_levels(self.active.take().unwrap(), reason)));
        }
        let Ok(serial) = self.reserve(1) else {
            return Ok((
                None,
                close_levels(self.active.take().unwrap(), CloseReason::Invalidated),
            ));
        };
        let g = self.active.as_mut().unwrap();
        let events = retired(g.levels.pop().unwrap(), reason)
            .into_iter()
            .collect();
        g.branch.path.pop();
        g.branch.managed.pop();
        g.branch.serial = serial;
        Ok((Some(g.branch.clone()), events))
    }
    /// Cancel current logical gesture; older branch of same gesture may close
    /// whole, never a newer root. Exact branch is required for navigation/hits.
    pub(crate) fn dismiss(
        &mut self,
        owner: &Owner,
        gesture: u64,
        reason: CloseReason,
    ) -> Vec<Lifecycle> {
        if !self
            .active
            .as_ref()
            .is_some_and(|g| g.branch.owner == *owner && g.branch.gesture == gesture)
        {
            return vec![];
        }
        close_levels(self.active.take().unwrap(), reason)
    }
    /// Host destruction/receiver failure: do not execute source callbacks after
    /// teardown. Counter survives logical retirement; the actor tears it down.
    pub(crate) fn abandon(&mut self) {
        self.active = None;
    }
}

/// Every admitted source OnPopup reserves one irrevocable close credit before
/// invoking the live receiver. Maximum logical depth is 32; old close effects
/// drain before another request can enter an owner callback. At most 32 live
/// open notifications plus one pending request are needed. Coalesce only
/// obsolete/unclaimed Request/Opened effects, never delivered Closed effects.
const MAX_CLOSE_CREDITS: usize = 32;
const MAX_EFFECTS: usize = MAX_CLOSE_CREDITS * 2 + 1;

/// Owner-side effect FIFO design. Reserve/claim via the actor immediately
/// before invoking the original weak occurrence receiver, outside actor lock.
/// Admission is transactional: callers retain the input slice on refusal, and
/// must not silently lose delivered Close. Credit exhaustion refuses a new
/// source callback (cancel the still-unclaimed request). Invariant violations
/// fault/tear down explicitly, never choose a different recipient.
#[derive(Clone, Default)]
pub(crate) struct EffectFifo {
    pending: VecDeque<Lifecycle>,
    in_flight: Option<Lifecycle>,
    close_credits: HashMap<u64, Request>,
    draining: bool,
    dead: bool,
}
impl EffectFifo {
    pub(crate) fn has_pending(&self) -> bool {
        !self.pending.is_empty() || self.in_flight.is_some()
    }
    pub(crate) fn enqueue(&mut self, ledger: &Ledger, events: &[Lifecycle]) -> Result<(), Reject> {
        if self.dead {
            return Err(Reject::Stale);
        }
        if events.len() > MAX_EFFECTS {
            return Err(Reject::Exhausted);
        }
        // Only clone bounded state; no change on rejected admission. Current
        // ledger eligibility is checked after any preceding owner reentry.
        let mut next: VecDeque<_> = self
            .pending
            .iter()
            .filter(|e| ledger.volatile_effect_live(e))
            .cloned()
            .collect();
        for e in events {
            if !ledger.volatile_effect_live(e) {
                continue;
            }
            if let Lifecycle::Closed { request, .. } = e {
                if self.close_credits.get(&request.id) != Some(request)
                    || next.iter().chain(self.in_flight.iter()).any(|v|
                        matches!(v, Lifecycle::Closed { request: old, .. } if old.id == request.id)) {
                    return Err(Reject::Invalid);
                }
            } else if next.contains(e) || self.in_flight.as_ref() == Some(e) {
                // Repeated still-eligible volatile request/open notification
                // is one callback, not an excuse to grow the pending queue.
                continue;
            }
            next.push_back(e.clone());
            if next.len() + usize::from(self.in_flight.is_some()) > MAX_EFFECTS {
                return Err(Reject::Exhausted);
            }
        }
        self.pending = next;
        Ok(())
    }
    pub(crate) fn begin_drain(&mut self) -> bool {
        if self.dead || self.draining || self.in_flight.is_some() {
            return false;
        }
        self.draining = true;
        true
    }
    pub(crate) fn pop(&mut self) -> Option<Lifecycle> {
        if !self.draining || self.dead || self.in_flight.is_some() {
            return None;
        }
        self.in_flight = self.pending.pop_front();
        self.in_flight.clone()
    }
    fn take_in_flight(&mut self, event: &Lifecycle) -> bool {
        if !self.draining || self.dead || self.in_flight.as_ref() != Some(event) {
            return false;
        }
        self.in_flight = None;
        true
    }
    /// Refuse an unclaimed stale/no-sink volatile event; the actor may separately
    /// cancel the still-current request. Closed can only be consumed via its
    /// exact reserved credit, even if the original weak receiver died.
    pub(crate) fn skip_volatile(&mut self, event: &Lifecycle) -> bool {
        !matches!(event, Lifecycle::Closed { .. }) && self.take_in_flight(event)
    }
    pub(crate) fn claim_request(
        &mut self,
        ledger: &mut Ledger,
        request: &Request,
        live_revision: u64,
    ) -> bool {
        if !self.take_in_flight(&Lifecycle::Requested(request.clone())) {
            return false;
        }
        if self.close_credits.len() >= MAX_CLOSE_CREDITS
            || self.close_credits.contains_key(&request.id)
        {
            return false;
        }
        // No externally visible callback between actor claim and close credit.
        if !ledger.claim_request(request, live_revision) {
            return false;
        }
        self.close_credits.insert(request.id, request.clone());
        true
    }
    pub(crate) fn claim_opened(
        &mut self,
        ledger: &mut Ledger,
        request: &Request,
        revision: u64,
        live_revision: u64,
    ) -> bool {
        if !self.take_in_flight(&Lifecycle::Opened {
            request: request.clone(),
            revision,
        }) {
            return false;
        }
        self.close_credits.get(&request.id) == Some(request)
            && ledger.claim_opened(request, revision, live_revision)
    }
    pub(crate) fn claim_closed(&mut self, event: &Lifecycle) -> bool {
        let Lifecycle::Closed { request, .. } = event else {
            return false;
        };
        if self.close_credits.get(&request.id) != Some(request) || !self.take_in_flight(event) {
            return false;
        }
        self.close_credits.remove(&request.id);
        true
    }
    // A production owner runner caps each UI wake, then continues later.
    pub(crate) fn end_drain(&mut self) -> Result<(), Reject> {
        if self.in_flight.is_some() {
            return Err(Reject::Invalid);
        }
        self.draining = false;
        Ok(())
    }
    /// Terminal host teardown: clear both authorities, including already queued
    /// effects/credits. No callback is permitted after the source is destroyed.
    pub(crate) fn kill(&mut self, ledger: &mut Ledger) {
        self.dead = true;
        self.draining = false;
        self.pending.clear();
        self.in_flight = None;
        self.close_credits.clear();
        ledger.abandon();
    }
}

#[cfg(test)]
#[path = "ribbon_menu_owner_tests.rs"]
mod tests;
