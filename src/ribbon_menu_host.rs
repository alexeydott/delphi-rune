// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Owner-managed regular Ribbon menus. All logical state lives on the host
//! worker; only inert offers/receipts cross to the native owning UI thread.
use super::*;
use crate::ribbon::{
    owner_menu::{
        actor::{
            Actor, Branch, CloseReason, Delivery, Lease, Lifecycle, Owner, Proof, Request, Trigger,
        },
        Declaration, ManagedDoc,
    },
    RibbonControl, RibbonKind, RibbonModel,
};
use crate::{OUT_OF_RANGE, STALE};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    thread::ThreadId,
    time::{Duration, Instant},
};

const OFFER_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Clone)]
pub(crate) struct MenuGuiScope {
    pub(crate) id: u64,
    pub(crate) thread: ThreadId,
    pub(crate) embedded: bool,
    pub(crate) native_eligible: bool,
    pub(crate) viewport: u64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct NativeMenuFence {
    pub(crate) session: u64,
    pub(crate) binding: u32,
    pub(crate) viewport: u64,
    pub(crate) frame: u64,
    pub(crate) popup: u64,
}
#[derive(Clone, Copy, Debug)]
struct DrawReceipt {
    frame: u64,
    revision: u64,
    native: Option<NativeMenuFence>,
}
#[derive(Clone)]
pub(crate) struct OwnerMenuView {
    pub(crate) registered: bool,
    pub(crate) target: String,
    pub(crate) owner: Owner,
    pub(crate) model: Arc<RibbonModel>,
    pub(crate) activation: u64,
    pub(crate) viewport: u64,
    pub(crate) eligible: bool,
    pub(crate) providers: Arc<std::collections::BTreeMap<String, u64>>,
    pub(crate) transient: Arc<std::collections::BTreeSet<String>>,
    pub(crate) branch: Option<Branch>,
    pub(crate) render_path: Vec<String>,
    pub(crate) pending: Option<Request>,
    pub(crate) accepted: bool,
    pub(crate) proof: Option<Proof>,
    pub(crate) pending_effects: bool,
}
impl OwnerMenuView {
    pub(crate) fn managed_root(&self, id: &str) -> bool {
        if self.providers.contains_key(id) {
            return true;
        }
        self.providers.keys().any(|child| {
            let mut at = self
                .model
                .controls
                .get(child)
                .and_then(|n| n.parent.as_deref());
            while let Some(p) = at {
                if p == id {
                    return true;
                }
                at = self.model.controls.get(p).and_then(|n| n.parent.as_deref());
            }
            false
        })
    }
    pub(crate) fn owns(&self, id: &str) -> bool {
        self.providers.contains_key(id) || self.transient.contains(id)
    }
}
#[derive(Clone)]
struct ProviderReceipt {
    provider: u64,
    request: Request,
    presented: bool,
    drawn: Option<DrawReceipt>,
    shown_since: Option<Instant>,
}
#[derive(Clone)]
struct ActionReceipt {
    owner: Owner,
    activation: u64,
    viewport: u64,
    branch: Branch,
    row: Arc<RibbonControl>,
    provider: ProviderReceipt,
    created: Instant,
}
#[derive(Clone)]
enum OfferedKind {
    Life(Delivery, ProviderReceipt),
    Action(ActionReceipt),
}
#[derive(Clone)]
struct Offered {
    ticket: u64,
    kind: OfferedKind,
    created: Instant,
}
impl Offered {
    fn wire(&self) -> Value {
        let (kind, branch, provider, reason, presented, leaf, pressed, revision) = match &self.kind
        {
            OfferedKind::Life(d, p) => {
                let (kind, reason, revision) = match &d.effect {
                    Lifecycle::Requested(r) => ("requested", None, r.revision),
                    Lifecycle::Opened { revision, .. } => ("opened", None, *revision),
                    Lifecycle::Closed { reason, .. } => (
                        "closed",
                        Some(match reason {
                            CloseReason::Dismissed => "dismissed",
                            CloseReason::Replaced => "replaced",
                            CloseReason::BranchChanged => "branch_changed",
                            CloseReason::Invalidated => "invalidated",
                            CloseReason::Rejected => "rejected",
                            CloseReason::Deactivated => "deactivated",
                        }),
                        p.drawn.map_or(p.request.revision, |d| d.revision),
                    ),
                };
                (
                    kind,
                    &p.request.branch,
                    p,
                    reason,
                    p.presented,
                    None,
                    None,
                    revision,
                )
            }
            OfferedKind::Action(a) => (
                "action",
                &a.branch,
                &a.provider,
                None,
                true,
                Some(a.row.id.as_str()),
                (a.row.kind == RibbonKind::ToggleButton).then_some(!a.row.pressed),
                a.branch.model_revision,
            ),
        };
        json!({"ticket":self.ticket,"kind":kind,"mount":branch.owner.mount,
            "generation":branch.owner.generation,"revision":revision,"gui_scope":branch.owner.gui_scope,
            "gesture":branch.gesture,"branch":branch.serial,"request":provider.request.id,"provider":provider.provider,
            "path":branch.path,"presented":presented,"reason":reason,"leaf":leaf,"pressed":pressed,"epoch":branch.owner.epoch,
            "drawn_frame":provider.drawn.map(|d|d.frame),"native_session":provider.drawn.and_then(|d|d.native).map(|n|n.session),
            "native_binding":provider.drawn.and_then(|d|d.native).map(|n|n.binding),"native_viewport":provider.drawn.and_then(|d|d.native).map(|n|n.viewport),
            "native_frame":provider.drawn.and_then(|d|d.native).map(|n|n.frame),"native_popup":provider.drawn.and_then(|d|d.native).map(|n|n.popup)})
    }
}
pub(super) struct OwnerMenuHost {
    target: String,
    registered: bool,
    actor: Actor,
    // Bounded by Ledger's 32 claimed close credits; original provider is saved
    // before source invocation and never rebound through a newer model.
    providers: HashMap<u64, ProviderReceipt>,
    action: Option<ActionReceipt>,
    offer: Option<Offered>,
    turn: Option<Offered>,
    next_ticket: u64,
    draining: bool,
    turn_thread: Option<ThreadId>,
    pending_since: Option<(Request, bool, Instant)>,
}
impl OwnerMenuHost {
    fn new(target: String, doc: ManagedDoc) -> Self {
        Self {
            target,
            registered: true,
            actor: Actor::new(doc),
            providers: HashMap::new(),
            action: None,
            offer: None,
            turn: None,
            next_ticket: 0,
            draining: false,
            turn_thread: None,
            pending_since: None,
        }
    }
    fn owner(&self, epoch: u64, scope: &MenuGuiScope) -> Owner {
        Owner {
            epoch,
            gui_scope: scope.id,
            mount: self.target.clone(),
            generation: self.actor.doc.model.generation,
        }
    }
    fn attach(&mut self, epoch: u64, scope: &MenuGuiScope) -> Result<(), Code> {
        if !scope.embedded {
            return Err(crate::UNSUPPORTED);
        }
        self.actor.attach(Lease {
            owner: self.owner(epoch, scope),
            receiver: scope.id,
            viewport: scope.viewport,
        })?;
        if !scope.native_eligible {
            self.actor.eligibility(false)?;
        }
        Ok(())
    }
    fn detach(&mut self) {
        self.actor.detach();
        self.providers.clear();
        self.action = None;
        self.offer = None;
        self.draining = false; /* keep actual executing turn until finish */
        self.pending_since = None;
    }
    fn view(&self) -> Option<OwnerMenuView> {
        // A retired registration still owes already claimed close credits
        // to the original live receiver. Poll it without rendering old content.
        if !self.registered && !self.actor.has_pending_effects() && self.offer.is_none() {
            return None;
        }
        let (l, activation, eligible) = self.actor.scope()?;
        let (branch, render_path, pending, accepted) = self
            .actor
            .view()
            .map_or((None, vec![], None, false), |(b, p, r, a)| {
                (Some(b), p, r, a)
            });
        Some(OwnerMenuView {
            registered: self.registered,
            target: self.target.clone(),
            owner: l.owner,
            model: self.actor.doc.model.clone(),
            activation,
            viewport: l.viewport,
            eligible,
            providers: Arc::new(self.actor.doc.declarations.clone()),
            transient: Arc::new(self.actor.doc.transient.clone()),
            branch,
            render_path,
            pending: pending.clone(),
            accepted,
            proof: self.actor.proof(),
            pending_effects: self.actor.has_pending_effects()
                || self.action.is_some()
                || self.offer.is_some()
                || pending.is_some(),
        })
    }
    fn sync(&mut self, eligible: bool) -> Result<(), Code> {
        let on = eligible && self.registered;
        if self.actor.scope().is_some_and(|(_, _, old)| old != on) {
            self.actor.eligibility(on)?;
            if !on {
                self.action = None;
            }
        }
        Ok(())
    }
    fn retire(&mut self) -> Result<(), Code> {
        self.registered = false;
        self.action = None;
        self.actor.retire_model()
    }
    fn begin(
        &mut self,
        owner: &Owner,
        input: Trigger,
        revision: u64,
        previous: Option<&Branch>,
        id: &str,
        now: Instant,
    ) -> Result<(Result<(), Code>, bool), Code> {
        // Even if no owner has fetched a wake and the idle callback has not
        // executed, a genuine new gesture may retire expired pending work.
        let expired = self.expire(now)?;
        if self.action.is_some()
            || self
                .offer
                .as_ref()
                .is_some_and(|o| matches!(&o.kind, OfferedKind::Action(_)))
            || self
                .turn
                .as_ref()
                .is_some_and(|o| matches!(&o.kind, OfferedKind::Action(_)))
        {
            return Ok((Err(crate::BUSY), expired));
        }
        let result = self
            .actor
            .begin(owner, input, revision, previous, id)
            .map(|_| ());
        if result.is_ok() {
            self.track_pending(now);
        }
        let changed = expired || result.is_ok();
        Ok((result, changed))
    }
    fn action_current(&self, a: &ActionReceipt) -> bool {
        self.registered
            && self.actor.current().is_none()
            && self.actor.scope().is_some_and(|(l, epoch, eligible)| {
                eligible && l.owner == a.owner && epoch == a.activation && l.viewport == a.viewport
            })
            && self.actor.doc.model.revision == a.branch.model_revision
            && self
                .actor
                .doc
                .model
                .controls
                .get(&a.row.id)
                .is_some_and(|r| Arc::ptr_eq(r, &a.row))
            && self.actor.doc.model.can_activate(&a.row.id)
    }
    fn offer_receipt(&self, d: &Delivery) -> Result<ProviderReceipt, Code> {
        match &d.effect {
            Lifecycle::Requested(r) => Ok(ProviderReceipt {
                provider: self
                    .actor
                    .doc
                    .provider(r.branch.path.last().ok_or(STALE)?)
                    .ok_or(STALE)?,
                request: r.clone(),
                presented: false,
                drawn: None,
                shown_since: None,
            }),
            Lifecycle::Opened { request, .. } | Lifecycle::Closed { request, .. } => {
                self.providers.get(&request.id).cloned().ok_or(STALE)
            }
        }
    }

    // Do not make the timeout depend on a consumer fetching an offer.
    // Claimed owner code has its own synchronous lifetime and is never retried.
    fn track_pending(&mut self, now: Instant) {
        let pending = self
            .actor
            .view()
            .and_then(|(_, _, r, accepted)| r.map(|r| (r, accepted)));
        if self.pending_since.as_ref().map(|(r, a, _)| (r, *a))
            != pending.as_ref().map(|(r, a)| (r, *a))
        {
            self.pending_since = pending.map(|(r, a)| (r, a, now));
        }
    }
    fn branch_contains(&self, request: &Request) -> bool {
        self.actor.active_request(request)
    }
    fn opened_draw(&self, p: &ProviderReceipt) -> Option<DrawReceipt> {
        let proof = self.actor.proof()?;
        let current = self.providers.get(&p.request.id)?;
        let draw = current.drawn?;
        if self.branch_contains(&p.request)
            && !current.presented
            && proof.frame == draw.frame
            && proof.branch.model_revision == draw.revision
        {
            Some(draw)
        } else {
            None
        }
    }
    // A subsequent repaint of the same bounded physical portal is compatible;
    // a new viewport/token/binding is not. In the latter case reserve a NEW ticket
    // so an old owner-side receipt cannot acknowledge a different presentation.
    fn compatible_draw(old: Option<DrawReceipt>, current: DrawReceipt) -> bool {
        old.is_some_and(|old| {
            old.revision == current.revision
                && old.frame <= current.frame
                && match (old.native, current.native) {
                    (None, None) => true,
                    (Some(a), Some(b)) => {
                        a.session == b.session
                            && a.binding == b.binding
                            && a.viewport == b.viewport
                            && a.popup == b.popup
                            && a.frame <= b.frame
                    }
                    _ => false,
                }
        })
    }
    fn acknowledged(&self, branch: &Branch) -> bool {
        self.providers.values().all(|p| {
            p.request.branch.owner != branch.owner
                || p.request.branch.gesture != branch.gesture
                || !branch.path.starts_with(&p.request.branch.path)
                || !self.actor.active_request(&p.request)
                || p.presented
        })
    }
    fn refresh_reserved(&mut self, now: Instant) -> Result<Option<Value>, Code> {
        let Some(mut o) = self.offer.take() else {
            return Ok(None);
        };
        if let OfferedKind::Life(d, p) = &mut o.kind {
            if matches!(&d.effect, Lifecycle::Opened { .. }) {
                if !self.branch_contains(&p.request) {
                    self.actor.claim_effect(d, false)?;
                    return Ok(None);
                }
                let Some(draw) = self.opened_draw(p) else {
                    self.offer = Some(o);
                    return Ok(None);
                };
                if !Self::compatible_draw(p.drawn, draw) {
                    self.next_ticket = self.next_ticket.checked_add(1).ok_or(OUT_OF_RANGE)?;
                    o.ticket = self.next_ticket;
                    p.drawn = Some(draw);
                }
            }
        }
        let wire = o.wire();
        self.offer = Some(o);
        let _ = now;
        Ok(Some(wire))
    }
    fn next(&mut self, receiver: u64, now: Instant) -> Result<Option<Value>, Code> {
        self.expire(now)?;
        if self.turn.is_some() {
            return Err(crate::BUSY);
        }
        if self.offer.is_some() {
            let ready = self.refresh_reserved(now)?;
            if ready.is_some() || self.offer.is_some() {
                return Ok(ready);
            }
        }
        if !self.draining {
            if !self.actor.begin_drain() {
                return Ok(None);
            }
            self.draining = true;
        }
        // At most bounded FIFO entries. A stale offer with no original live
        // provider is consumed as no-sink; never invoke unverified source.
        for _ in 0..65 {
            let Some(d) = self.actor.offer_effect(receiver)? else {
                break;
            };
            if let Ok(p) = self.offer_receipt(&d) {
                let ticket = self.next_ticket.checked_add(1).ok_or(OUT_OF_RANGE)?;
                self.next_ticket = ticket;
                let offered = Offered {
                    ticket,
                    kind: OfferedKind::Life(d, p),
                    created: now,
                };
                self.offer = Some(offered);
                let ready = self.refresh_reserved(now)?;
                if ready.is_some() || self.offer.is_some() {
                    return Ok(ready);
                }
                continue;
            }
            self.actor.claim_effect(&d, false)?;
        }
        self.actor.end_drain()?;
        self.draining = false;
        if let Some(a) = self.action.take() {
            if self.action_current(&a) {
                let ticket = self.next_ticket.checked_add(1).ok_or(OUT_OF_RANGE)?;
                self.next_ticket = ticket;
                let offered = Offered {
                    ticket,
                    created: a.created,
                    kind: OfferedKind::Action(a),
                };
                let v = offered.wire();
                self.offer = Some(offered);
                return Ok(Some(v));
            }
        }
        Ok(None)
    }
    fn claim(&mut self, ticket: u64, accept: bool, now: Instant) -> Result<bool, Code> {
        self.expire(now)?;
        if self.turn.is_some() {
            return Err(crate::BUSY);
        }
        if !self.offer.as_ref().is_some_and(|o| o.ticket == ticket) {
            return Err(STALE);
        }
        if accept {
            if let Some(Offered {
                kind: OfferedKind::Life(d, p),
                ..
            }) = &self.offer
            {
                if matches!(&d.effect, Lifecycle::Opened { .. })
                    && self.branch_contains(&p.request)
                    && !self
                        .opened_draw(p)
                        .is_some_and(|draw| Self::compatible_draw(p.drawn, draw))
                {
                    return Ok(false); // keep parked until a new actual presentation
                }
            }
        }
        let o = self.offer.take().unwrap();
        let claimed = match &o.kind {
            OfferedKind::Life(d, p) => {
                let accept = accept
                    && (!matches!(&d.effect, Lifecycle::Opened { .. }) || p.drawn.is_some())
                    && (!matches!(&d.effect, Lifecycle::Requested(_)) || self.providers.len() < 32);
                let claimed = self.actor.claim_effect(d, accept)?;
                match &d.effect {
                    Lifecycle::Requested(r) if claimed => {
                        self.providers.insert(r.id, p.clone());
                    }
                    Lifecycle::Opened { request, .. } if claimed => {
                        if let Some(original) = self.providers.get_mut(&request.id) {
                            original.presented = true;
                        }
                    }
                    Lifecycle::Closed { request, .. } => {
                        self.providers.remove(&request.id);
                    }
                    Lifecycle::Opened { .. } if !claimed && self.branch_contains(&p.request) => {
                        if let Some(b) = self.actor.current().cloned() {
                            self.actor.dismiss_owner(&b, CloseReason::Rejected)?;
                        }
                    }
                    _ => {}
                }
                claimed
            }
            OfferedKind::Action(a) => accept && self.action_current(a),
        };
        if claimed {
            self.turn = Some(o);
        }
        self.track_pending(now);
        Ok(claimed)
    }

    fn expire(&mut self, now: Instant) -> Result<bool, Code> {
        self.track_pending(now);
        if self.turn.is_some() {
            return Ok(false);
        }
        let mut changed = false;
        // A spent but never-fetched action must not hold the owner input
        // gate forever. Reservation never renews its consumption deadline.
        if self
            .action
            .as_ref()
            .is_some_and(|a| now.saturating_duration_since(a.created) >= OFFER_TIMEOUT)
        {
            self.action = None;
            changed = true;
        }
        let expired_pending = self
            .pending_since
            .as_ref()
            .filter(|(_, _, at)| now.saturating_duration_since(*at) >= OFFER_TIMEOUT)
            .map(|(r, _, _)| r.clone());
        if let Some(r) = expired_pending {
            if self.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Life(d,_) if matches!(&d.effect,Lifecycle::Requested(q) if q==&r))){
                let o=self.offer.take().unwrap();
                if let OfferedKind::Life(d,_)=o.kind{self.actor.claim_effect(&d,false)?;}
            }else{self.actor.cancel(&r)?;}
            self.track_pending(now);
            changed = true;
        }
        let expired_shown = self.providers.values().any(|p| {
            !p.presented
                && self.branch_contains(&p.request)
                && p.shown_since
                    .is_some_and(|at| now.saturating_duration_since(at) >= OFFER_TIMEOUT)
        });
        if expired_shown {
            if let Some(b) = self.actor.current().cloned() {
                self.actor.dismiss_owner(&b, CloseReason::Rejected)?;
                changed = true;
            }
        }
        if self
            .offer
            .as_ref()
             .is_some_and(|o| now.saturating_duration_since(o.created) >= OFFER_TIMEOUT &&
                !matches!(&o.kind,OfferedKind::Life(d,_) if matches!(&d.effect,Lifecycle::Closed{..})))
        {
            let o = self.offer.take().unwrap();
            if let OfferedKind::Life(d, p) = o.kind {
                self.actor.claim_effect(&d, false)?;
                match d.effect {
                    Lifecycle::Closed { request, .. } => {
                        self.providers.remove(&request.id);
                    }
                    Lifecycle::Opened { .. } if self.branch_contains(&p.request) => {
                        if let Some(b) = self.actor.current().cloned() {
                            self.actor.dismiss_owner(&b, CloseReason::Rejected)?;
                        }
                    }
                    _ => {}
                }
            }
            changed = true;
        }
        Ok(changed)
    }
    fn reply(&mut self, ticket: u64, xml: &str, nested: Vec<Declaration>) -> Result<(), Code> {
        let o = self
            .turn
            .as_ref()
            .filter(|o| o.ticket == ticket)
            .ok_or(STALE)?;
        if let OfferedKind::Life(d, _) = &o.kind {
            self.actor.reply(d, xml, nested)
        } else {
            Err(STALE)
        }
    }
    fn finish(&mut self, ticket: u64, success: bool) -> Result<(), Code> {
        if !self.turn.as_ref().is_some_and(|o| o.ticket == ticket) {
            return Err(STALE);
        }
        let o = self.turn.take().unwrap();
        if let OfferedKind::Life(d, p) = o.kind {
            self.actor.finish(&d, success)?;
            if !success
                && matches!(&d.effect, Lifecycle::Opened { .. })
                && self.branch_contains(&p.request)
            {
                if let Some(b) = self.actor.current().cloned() {
                    self.actor.dismiss_owner(&b, CloseReason::Rejected)?;
                }
            }
        }
        self.track_pending(Instant::now());
        Ok(())
    }
    fn actual_presented(
        &mut self,
        branch: &Branch,
        viewport: u64,
        activation: u64,
        frame: u64,
        native: Option<NativeMenuFence>,
    ) -> Result<bool, Code> {
        let Some((b, path, pending, accepted)) = self.actor.view() else {
            return Err(STALE);
        };
        if b != *branch || path != branch.path || !accepted {
            return Err(STALE);
        }
        self.actor
            .presentation_candidate(branch, viewport, activation, frame)?;
        let mut changed = pending.is_some();
        let proof_was_missing = self.actor.proof().is_none();
        if let Some(r) = pending {
            self.actor.logical_opened(branch, &r)?;
        }
        self.actor.presented(branch, viewport, activation, frame)?;
        for p in self.providers.values_mut() {
            if self.actor.active_request(&p.request)
                && p.request.branch.owner == branch.owner
                && p.request.branch.gesture == branch.gesture
                && branch.path.starts_with(&p.request.branch.path)
            {
                if p.shown_since.is_none() {
                    p.shown_since = Some(Instant::now());
                }
                let draw = DrawReceipt {
                    frame,
                    revision: branch.model_revision,
                    native,
                };
                if !p.presented && (proof_was_missing || !Self::compatible_draw(p.drawn, draw)) {
                    changed = true;
                }
                p.drawn = Some(draw);
            }
        }
        self.track_pending(Instant::now());
        Ok(changed)
    }
    fn leaf(
        &mut self,
        proof: &Proof,
        input: Trigger,
        row: &Arc<RibbonControl>,
    ) -> Result<bool, Code> {
        if self.action.is_some()
            || self
                .offer
                .as_ref()
                .is_some_and(|o| matches!(&o.kind, OfferedKind::Action(_)))
            || self
                .turn
                .as_ref()
                .is_some_and(|o| matches!(&o.kind, OfferedKind::Action(_)))
        {
            return Err(crate::BUSY);
        }
        if !self.acknowledged(&proof.branch) {
            return Err(STALE);
        }
        let is_dynamic = self.actor.doc.is_transient(&row.id);
        let provider = if is_dynamic {
            Some(
                self.providers
                    .values()
                    .filter(|p| {
                        p.presented
                            && self.actor.active_request(&p.request)
                            && p.request.branch.owner == proof.branch.owner
                            && p.request.branch.gesture == proof.branch.gesture
                            && proof.branch.path.starts_with(&p.request.branch.path)
                    })
                    .max_by_key(|p| p.request.branch.path.len())
                    .cloned()
                    .ok_or(STALE)?,
            )
        } else {
            None
        };
        let claim = self.actor.claim_leaf(proof, input, row)?;
        if let Some(provider) = provider {
            self.action = Some(ActionReceipt {
                owner: proof.branch.owner.clone(),
                activation: proof.activation,
                viewport: proof.viewport,
                branch: proof.branch.clone(),
                row: claim,
                provider,
                created: Instant::now(),
            });
        }
        Ok(is_dynamic)
    }
}

impl State {
    fn owner_menu_eligible(&mut self, target: &str) -> bool {
        let Some(scope) = &self.menu_gui_scope else {
            return false;
        };
        if !scope.native_eligible {
            return false;
        }
        if self
            .overlays
            .popup
            .as_ref()
            .and_then(|p| {
                self.tree
                    .as_ref()
                    .and_then(|t| crate::overlay_model::target(t, &p.name))
            })
            .is_some_and(|p| {
                matches!(
                    p.kind,
                    crate::overlay_model::Kind::Modal
                        | crate::overlay_model::Kind::ContextMenu
                        | crate::overlay_model::Kind::Popover
                )
            })
        {
            return false;
        }
        if self
            .tree
            .as_ref()
            .and_then(UiNode::foremost_ribbon_file)
            .is_some()
        {
            return false;
        }
        self.ribbon_model(target, true).is_ok()
    }
    pub(super) fn owner_menu_sync(&mut self) {
        if let Some(mut m) = self.owner_menu.take() {
            let on = self.owner_menu_eligible(&m.target);
            if m.sync(on).is_err() {
                m.detach();
            }
            self.owner_menu = Some(m);
        }
    }
    pub(super) fn owner_menu_retire_target(&mut self, target: &str) {
        if self.owner_menu.as_ref().is_some_and(|m| m.target == target) {
            self.owner_menu_retire();
        }
    }
    pub(super) fn owner_menu_retire(&mut self) {
        if let Some(m) = self.owner_menu.as_mut() {
            if m.retire().is_err() {
                m.detach();
            }
        }
    }
    pub(super) fn owner_menu_register(
        &mut self,
        target: &str,
        generation: u64,
        revision: u64,
        decl: Vec<Declaration>,
    ) -> Result<(), Code> {
        if decl.is_empty() {
            return Err(crate::INVALID_SCHEMA);
        }
        let old = self.ribbon_model(target, false)?;
        if old.generation != generation || old.revision != revision {
            return Err(STALE);
        }
        if self
            .owner_menu
            .as_ref()
            .is_some_and(|m| m.registered && m.target != target)
        {
            return Err(crate::UNSUPPORTED);
        }
        if self.menu_gui_scope.as_ref().is_some_and(|s| !s.embedded) {
            return Err(crate::UNSUPPORTED);
        }
        let mut model = (*old).clone();
        model.revision = model.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let doc = ManagedDoc::new(model, decl)?;
        let shared = doc.model.clone();
        let scope = self.menu_gui_scope.clone();
        let epoch = self.stamp.epoch;
        let mut m = if let Some(mut old) = self.owner_menu.take() {
            if old.target != target && old.turn.is_some() {
                self.owner_menu = Some(old);
                return Err(crate::BUSY);
            }
            let owner = Owner {
                epoch,
                gui_scope: scope.as_ref().map_or(0, |s| s.id),
                mount: target.into(),
                generation,
            };
            if let Err(e) = old.actor.replace_doc(
                doc,
                owner,
                scope.as_ref().is_some_and(|s| s.native_eligible),
            ) {
                self.owner_menu = Some(old);
                return Err(e);
            }
            old.target = target.into();
            old.registered = true;
            old
        } else {
            OwnerMenuHost::new(target.into(), doc)
        };
        if let Some(scope) = &scope {
            if m.actor.scope().is_none() {
                m.attach(epoch, scope)?;
            }
        }
        self.node(target, false)?.ribbon = Some(shared);
        self.owner_menu = Some(m);
        self.owner_menu_sync();
        Ok(())
    }
    pub(super) fn owner_menu_gui_attach(&mut self, scope: MenuGuiScope) -> Result<(), Code> {
        if let Some(m) = self.owner_menu.as_mut().filter(|m| m.registered) {
            m.attach(self.stamp.epoch, &scope)?;
        }
        self.menu_gui_scope = Some(scope);
        Ok(())
    }
    pub(super) fn owner_menu_gui_detach(&mut self, id: u64) {
        if self.menu_gui_scope.as_ref().is_some_and(|s| s.id == id) {
            self.menu_gui_scope = None;
            if let Some(m) = &mut self.owner_menu {
                m.detach();
            }
        }
    }
    pub(super) fn owner_menu_scope_change(
        &mut self,
        id: u64,
        native: Option<bool>,
        viewport: Option<u64>,
    ) -> Result<bool, Code> {
        let s = self
            .menu_gui_scope
            .as_mut()
            .filter(|s| s.id == id)
            .ok_or(STALE)?;
        let before = s.native_eligible;
        if let Some(n) = native {
            s.native_eligible = n;
        }
        if let Some(v) = viewport {
            if v <= s.viewport {
                return Err(STALE);
            }
            s.viewport = v;
            if let Some(m) = self.owner_menu.as_mut() {
                if m.actor.scope().is_some() {
                    m.actor.relayout(v)?;
                    // The bounded overlay keeps the full client HWND extent.
                    // Retracting only its native region does NOT resize this
                    // surface. Every actual viewport change retires unclaimed
                    // action receipts; it is never a permission to rebase.
                    m.action = None;
                    if m.offer
                        .as_ref()
                        .is_some_and(|o| matches!(&o.kind, OfferedKind::Action(_)))
                    {
                        m.offer = None;
                    }
                }
            }
        }
        let changed = before != s.native_eligible || viewport.is_some();
        self.owner_menu_sync();
        Ok(changed && self.owner_menu.is_some())
    }
    pub(super) fn owner_menu_view(&self) -> Option<OwnerMenuView> {
        self.owner_menu.as_ref()?.view()
    }
    pub(super) fn owner_menu_legacy_allowed(&self, target: &str, id: &str) -> Result<(), Code> {
        if self.owner_menu.as_ref().is_some_and(|m| {
            m.registered
                && m.target == target
                && (m.actor.doc.is_transient(id) || m.actor.doc.provider(id).is_some())
        }) {
            Err(STALE)
        } else {
            Ok(())
        }
    }
    pub(super) fn publish_ribbon_candidate(
        &mut self,
        target: &str,
        new: RibbonModel,
    ) -> Result<(), Code> {
        let shared = if let Some(m) = self
            .owner_menu
            .as_mut()
            .filter(|m| m.registered && m.target == target)
        {
            let mut candidate = m.actor.doc.clone();
            candidate.model = Arc::new(new);
            candidate.validate()?;
            if m.actor.current().is_some_and(|b| !m.acknowledged(b))
                && candidate.model.revision != m.actor.doc.model.revision
            {
                if let Some(b) = m.actor.current().cloned() {
                    m.actor.dismiss_owner(&b, CloseReason::Invalidated)?;
                }
            }
            m.actor.publish(candidate)?;
            m.actor.doc.model.clone()
        } else {
            Arc::new(new)
        };
        self.node(target, false)?.ribbon = Some(shared);
        Ok(())
    }
    fn owner_menu_thread(&self, thread: ThreadId) -> Result<u64, Code> {
        let scope = self.menu_gui_scope.as_ref().ok_or(STALE)?;
        if scope.thread != thread {
            return Err(crate::WRONG_THREAD);
        }
        Ok(scope.id)
    }
    pub(super) fn owner_menu_busy(&self) -> bool {
        self.owner_menu
            .as_ref()
            .is_some_and(|m| m.turn.is_some() || m.actor.turn_active())
    }
    pub(super) fn owner_menu_next(&mut self, thread: ThreadId) -> Result<Option<Value>, Code> {
        let id = self.owner_menu_thread(thread)?;
        self.owner_menu
            .as_mut()
            .ok_or(UNKNOWN_CONTROL)?
            .next(id, Instant::now())
    }
    pub(super) fn owner_menu_claim(
        &mut self,
        thread: ThreadId,
        ticket: u64,
        accept: bool,
    ) -> Result<bool, Code> {
        self.owner_menu_thread(thread)?;
        let m = self.owner_menu.as_mut().ok_or(UNKNOWN_CONTROL)?;
        let claimed = m.claim(ticket, accept, Instant::now())?;
        if claimed {
            m.turn_thread = Some(thread);
        }
        Ok(claimed)
    }
    pub(super) fn owner_menu_reply(
        &mut self,
        thread: ThreadId,
        ticket: u64,
        xml: &str,
        nested: Vec<Declaration>,
    ) -> Result<(), Code> {
        self.owner_menu_thread(thread)?;
        self.owner_menu
            .as_mut()
            .ok_or(UNKNOWN_CONTROL)?
            .reply(ticket, xml, nested)
    }
    pub(super) fn owner_menu_finish(
        &mut self,
        thread: ThreadId,
        ticket: u64,
        success: bool,
    ) -> Result<bool, Code> {
        let m = self.owner_menu.as_mut().ok_or(UNKNOWN_CONTROL)?;
        if m.turn_thread != Some(thread) {
            return Err(crate::WRONG_THREAD);
        }
        let old = m.actor.doc.model.clone();
        m.finish(ticket, success)?;
        m.turn_thread = None;
        let target = m.target.clone();
        let registered = m.registered;
        let model = m.actor.doc.model.clone();
        if registered && !Arc::ptr_eq(&old, &model) {
            self.node(&target, false)?.ribbon = Some(model);
        }
        Ok(true)
    }
}

#[cfg(any(windows, target_os = "linux"))]
impl GuiClient {
    pub(crate) fn owner_menu_gui_id(&self) -> Option<u64> {
        self.0.upgrade().map(|e| e.menu_gui_scope)
    }
    pub(crate) fn owner_menu_poll(&self) -> Result<(), Code> {
        let Some(e) = self.0.upgrade() else {
            return Ok(());
        };
        let wake = e.queue.run(|s| {
            s.mutate_if(false, |s| {
                if let Some(m) = s.owner_menu.as_mut() {
                    let expired = m.expire(Instant::now())?;
                    let pending =
                        m.actor.has_pending_effects() || m.action.is_some() || m.offer.is_some();
                    Ok((pending.then(|| m.target.clone()), expired))
                } else {
                    Ok((None, false))
                }
            })
        })?;
        if let Some(target) = wake {
            let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        }
        Ok(())
    }
    pub(crate) fn owner_menu_native_scope(
        &self,
        id: u64,
        native: Option<bool>,
        viewport: Option<u64>,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                Ok(((), s.owner_menu_scope_change(id, native, viewport)?))
            })
        })
    }
    pub(crate) fn owner_menu_root_presented(
        &self,
        owner: Owner,
        viewport: u64,
        activation: u64,
        revision: u64,
        frame: u64,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(move |s| {
            s.owner_menu
                .as_mut()
                .filter(|m| m.registered)
                .ok_or(STALE)?
                .actor
                .root_presented(&owner, viewport, activation, revision, frame)
        })
    }
    pub(crate) fn owner_menu_presented(
        &self,
        branch: Branch,
        viewport: u64,
        activation: u64,
        frame: u64,
        native: Option<NativeMenuFence>,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = branch.owner.mount.clone();
        let changed = e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let m = s
                    .owner_menu
                    .as_mut()
                    .filter(|m| m.registered)
                    .ok_or(STALE)?;
                let c = m.actual_presented(&branch, viewport, activation, frame, native)?;
                Ok((c, c))
            })
        })?;
        if changed {
            let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        }
        Ok(())
    }
    pub(crate) fn owner_menu_begin(
        &self,
        owner: Owner,
        input: Trigger,
        revision: u64,
        previous: Option<Branch>,
        id: String,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = owner.mount.clone();
        let (result, changed) = e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let m = s
                    .owner_menu
                    .as_mut()
                    .filter(|m| m.registered)
                    .ok_or(STALE)?;
                let (result, changed) = m.begin(
                    &owner,
                    input,
                    revision,
                    previous.as_ref(),
                    &id,
                    Instant::now(),
                )?;
                // Expiry remains a real published state change even when the
                // captured new gesture is stale and must be retried.
                Ok(((result, changed), changed))
            })
        })?;
        if changed {
            let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        }
        result
    }

    pub(crate) fn owner_menu_navigate(
        &self,
        branch: Branch,
        input: Trigger,
        proof: Option<Proof>,
        path: Vec<String>,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = branch.owner.mount.clone();
        e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let m = s
                    .owner_menu
                    .as_mut()
                    .filter(|m| m.registered)
                    .ok_or(STALE)?;
                // A provider must acknowledge actual presentation before
                // another managed level can be opened from it. Back/close remains available.
                if path.len()
                    > branch
                        .path
                        .iter()
                        .zip(&path)
                        .take_while(|(a, b)| a == b)
                        .count()
                    && !m.acknowledged(&branch)
                {
                    return Err(STALE);
                }
                let b = m.actor.navigate(&branch, input, proof.as_ref(), path)?;
                m.track_pending(Instant::now());
                Ok(((), b != branch))
            })
        })?;
        let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        Ok(())
    }
    pub(crate) fn owner_menu_dismiss(
        &self,
        branch: Branch,
        input: Option<Trigger>,
    ) -> Result<(), Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = branch.owner.mount.clone();
        e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let m = s
                    .owner_menu
                    .as_mut()
                    .filter(|m| m.registered)
                    .ok_or(STALE)?;
                let changed = if let Some(i) = input {
                    m.actor.dismiss_ui(&branch, i)?
                } else {
                    if m.actor.current() != Some(&branch) {
                        return Err(STALE);
                    }
                    m.actor.dismiss_owner(&branch, CloseReason::Invalidated)?
                };
                Ok(((), changed))
            })
        })?;
        let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        Ok(())
    }
    pub(crate) fn owner_menu_leaf(
        &self,
        proof: Proof,
        input: Trigger,
        row: Arc<RibbonControl>,
    ) -> Result<bool, Code> {
        let e = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = proof.branch.owner.mount.clone();
        let dynamic = e.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let m = s
                    .owner_menu
                    .as_mut()
                    .filter(|m| m.registered)
                    .ok_or(STALE)?;
                let d = m.leaf(&proof, input, &row)?;
                Ok((d, true))
            })
        })?;
        let _ = e.events.emit(&target, "ribbon_menu_wake", "{}");
        Ok(dynamic)
    }
}

impl RuneHost {
    pub(crate) fn menu_register(
        &self,
        target: String,
        generation: u64,
        revision: u64,
        decl: Vec<Declaration>,
    ) -> Result<(), Code> {
        self.change_content(move |s| s.owner_menu_register(&target, generation, revision, decl))
    }
    pub(crate) fn menu_next(&self) -> Result<Option<Value>, Code> {
        let thread = std::thread::current().id();
        self.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let before = s
                    .owner_menu
                    .as_ref()
                    .and_then(|m| m.actor.current().cloned());
                let value = s.owner_menu_next(thread)?;
                let after = s
                    .owner_menu
                    .as_ref()
                    .and_then(|m| m.actor.current().cloned());
                Ok((value, before != after))
            })
        })
    }
    pub(crate) fn menu_claim(&self, ticket: u64, accept: bool) -> Result<bool, Code> {
        let thread = std::thread::current().id();
        self.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let before = s
                    .owner_menu
                    .as_ref()
                    .and_then(|m| m.actor.current().cloned());
                let value = s.owner_menu_claim(thread, ticket, accept);
                let after = s
                    .owner_menu
                    .as_ref()
                    .and_then(|m| m.actor.current().cloned());
                Ok((value, before != after))
            })
        })?
    }
    pub(crate) fn menu_reply(
        &self,
        ticket: u64,
        xml: String,
        nested: Vec<Declaration>,
    ) -> Result<(), Code> {
        let thread = std::thread::current().id();
        self.run(move |s| s.owner_menu_reply(thread, ticket, &xml, nested))
    }
    pub(crate) fn menu_finish(&self, ticket: u64, success: bool) -> Result<(), Code> {
        let thread = std::thread::current().id();
        self.change_if(false, move |s| s.owner_menu_finish(thread, ticket, success))
    }
    pub(crate) fn menu_busy(&self) -> bool {
        self.run(|s| Ok(s.owner_menu_busy())).unwrap_or(false)
    }
}

#[cfg(test)]
#[path = "ribbon_menu_host_tests.rs"]
mod tests;
