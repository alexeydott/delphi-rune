// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Isolated worker-transaction candidate. Actual RibbonModel and bounded ledger;
//! UI delivery and presented-geometry observations are external integration gates.
use super::*;
#[path = "ribbon_menu_owner.rs"]
mod ledger;
pub(crate) use ledger::{Branch, CloseReason, Lifecycle, Owner, Placement, Request};
use ledger::{EffectFifo, Ledger, Reject};
#[path = "ribbon_menu_root_switch.rs"]
mod root_switch;
pub(crate) use root_switch::{SwitchFence,SwitchTarget,SwitchPoint,RootSwitchView,SwitchAppliedPlan};
fn code(e: Reject) -> Code {
    match e {
        Reject::Stale => STALE,
        Reject::Invalid => INVALID_SCHEMA,
        Reject::Exhausted => OUT_OF_RANGE,
    }
}
#[derive(Clone)]
struct Active {
    pub(crate) branch: Branch,
    identity: PathIdentity,
    pending: Option<Request>,
    accepted: bool,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Lease {
    pub(crate) owner: Owner,
    pub(crate) receiver: u64,
    pub(crate) viewport: u64,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Delivery {
    pub(crate) receiver: u64,
    pub(crate) effect: Lifecycle,
}
#[derive(Clone)]
enum Reply {
    None,
    Reject,
    Candidate(ManagedDoc),
}
struct Turn {
    delivery: Delivery,
    reply: Reply,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Proof {
    pub(crate) branch: Branch,
    pub(crate) viewport: u64,
    pub(crate) activation: u64,
    pub(crate) frame: u64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Trigger {
    pub(crate) viewport: u64,
    pub(crate) activation: u64,
    pub(crate) frame: u64,
    pub(crate) serial: u64,
}
/// Actor returns inert deliveries; no foreign callback is executed under this
/// borrow. Production also checks actual owner thread/weak sink/TLS exact scope.
pub(crate) struct Actor {
    pub(crate) doc: ManagedDoc,
    lease: Option<Lease>,
    last_gui: u64,
    eligible: bool,
    ledger: Ledger,
    fx: EffectFifo,
    active: Option<Active>,
    offer: Option<Delivery>,
    turn: Option<Turn>,
    proof: Option<Proof>,
    pub(crate) activation: u64,
    anchor_frame: Option<(u64, u64)>,
    last_frame: u64,
    last_trigger: u64,
    root_switch: Option<root_switch::RootSwitch>,
    root_switch_debt: std::collections::VecDeque<Lifecycle>,
    root_switch_execution: Option<root_switch::SwitchExecution>,
    switched_gesture: Option<u64>,
}
impl Actor {
    pub(crate) fn new(doc: ManagedDoc) -> Self {
        Self {
            doc,
            lease: None,
            last_gui: 0,
            eligible: false,
            ledger: Ledger::default(),
            fx: EffectFifo::default(),
            active: None,
            offer: None,
            turn: None,
            proof: None,
            activation: 0,
            anchor_frame: None,
            last_frame: 0,
            last_trigger: 0,
            root_switch: None,
            root_switch_debt: Default::default(),
            root_switch_execution: None,
            switched_gesture: None,
        }
    }
    pub(crate) fn attach(&mut self, l: Lease) -> Result<(), Code> {
        checked(
            self.lease.is_none()
                && self.turn.is_none()
                && l.owner.gui_scope > self.last_gui
                && l.owner.generation == self.doc.model.generation
                && l.owner.epoch != 0
                && l.receiver != 0
                && l.viewport != 0
                && !l.owner.mount.is_empty(),
            STALE,
        )?;
        self.last_gui = l.owner.gui_scope;
        self.lease = Some(l);
        self.fx = EffectFifo::default();
        self.last_frame = 0;
        self.last_trigger = 0;
        self.activation = 1;
        self.anchor_frame = None;
        self.eligible = true;
        Ok(())
    }
    pub(crate) fn detach(&mut self) {
        self.root_switch = None;
        self.root_switch_debt.clear();
        self.root_switch_execution=None;
        self.switched_gesture = None;
        self.lease = None;
        self.eligible = false;
        self.active = None;
        self.offer = None;
        self.proof = None;
        self.anchor_frame = None;
        self.fx.kill(&mut self.ledger);
    }
    pub(crate) fn owner(&self) -> Result<&Owner, Code> {
        checked(self.eligible, STALE)?;
        self.lease.as_ref().map(|l| &l.owner).ok_or(STALE)
    }
    pub(crate) fn current(&self) -> Option<&Branch> {
        self.active.as_ref().map(|a| &a.branch)
    }
    fn live(&self, b: &Branch) -> bool {
        self.owner().is_ok_and(|o| o == &b.owner)
            && self.doc.model.revision == b.model_revision
            && self.active.as_ref().is_some_and(|a| {
                a.branch == *b
                    && self
                        .doc
                        .path_identity(&b.path)
                        .is_ok_and(|p| p == a.identity)
            })
    }
    // Bounded trial ledger/FIFO: failure never publishes partial branches or model.
    fn install(&mut self, l: Ledger, e: Vec<Lifecycle>, a: Option<Active>) -> Result<(), Code> {
        let mut f = self.fx.clone();
        f.enqueue(&l, &e).map_err(code)?;
        self.ledger = l;
        self.fx = f;
        if self.switched_gesture.is_some_and(|g| !a.as_ref().is_some_and(|a|a.branch.gesture==g)){self.switched_gesture=None;}
        self.active = a;
        self.proof = None;
        Ok(())
    }
    fn active_from(branch: Branch, identity: PathIdentity, events: &[Lifecycle]) -> Active {
        let pending = events.iter().find_map(|e| match e {
            Lifecycle::Requested(r) => Some(r.clone()),
            _ => None,
        });
        Active {
            branch,
            identity,
            accepted: pending.is_none(),
            pending,
        }
    }
    fn input(&mut self, owner: &Owner, i: Trigger) -> Result<(), Code> {
        checked(
            self.owner()? == owner
                && i.activation == self.activation
                && self
                    .lease
                    .as_ref()
                    .is_some_and(|l| l.viewport == i.viewport)
                && i.serial > self.last_trigger,
            STALE,
        )?;
        // Spend the trusted same-owner native input serial even on a stale hit.
        self.root_switch_boundary(owner,i.activation,i.viewport,i.serial);
        self.last_trigger = i.serial;
        checked(
            self.anchor_frame == Some((i.frame, self.doc.model.revision)),
            STALE,
        )
    }
    // Trusted actual base Ribbon presentation in current activation/viewport.
    pub(crate) fn root_presented(
        &mut self,
        owner: &Owner,
        viewport: u64,
        activation: u64,
        revision: u64,
        frame: u64,
    ) -> Result<(), Code> {
        checked(
            self.owner()? == owner
                && activation == self.activation
                && revision == self.doc.model.revision
                && self.lease.as_ref().is_some_and(|l| l.viewport == viewport)
                && frame > self.last_frame,
            STALE,
        )?;
        self.last_frame = frame;
        self.anchor_frame = Some((frame, self.doc.model.revision));
        self.proof = None;
        Ok(())
    }
    pub(crate) fn begin(
        &mut self,
        owner: &Owner,
        trigger: Trigger,
        revision: u64,
        previous: Option<&Branch>,
        id: &str,
    ) -> Result<Branch, Code> {
        self.input(owner, trigger)?;
        checked(
            self.doc.model.revision == revision && self.current() == previous
                && !self.root_switch_settlement_pending(),
            STALE,
        )?;
        let identity = self.doc.path_identity(&[id.to_owned()])?;
        let mut l = self.ledger.clone();
        let (b, e) = l
            .begin(
                owner.clone(),
                Placement::Control,
                id.into(),
                self.doc.provider(id).is_some(),
                revision,
            )
            .map_err(code)?;
        self.install(
            l,
            e.clone(),
            Some(Self::active_from(b.clone(), identity, &e)),
        )?;
        Ok(b)
    }
    pub(crate) fn navigate(
        &mut self,
        from: &Branch,
        input: Trigger,
        proof: Option<&Proof>,
        path: Vec<String>,
    ) -> Result<Branch, Code> {
        self.input(&from.owner, input)?;
        checked(self.live(from), STALE)?;
        let common = from
            .path
            .iter()
            .zip(&path)
            .take_while(|(a, b)| a == b)
            .count();
        if path.len() > common {
            checked(
                proof.is_some_and(|p| {
                    self.proof.as_ref() == Some(p) && p.branch == *from && p.frame == input.frame
                }),
                STALE,
            )?;
        }
        let identity = self.doc.path_identity(&path)?;
        let managed = identity.path.iter().map(|p| p.1.is_some()).collect();
        let mut l = self.ledger.clone();
        let (b, e) = l
            .navigate(from, path, managed, from.model_revision)
            .map_err(code)?;
        if b != *from {
            self.install(
                l,
                e.clone(),
                Some(Self::active_from(b.clone(), identity, &e)),
            )?;
        }
        Ok(b)
    }
    pub(crate) fn dismiss_owner(&mut self, b: &Branch, reason: CloseReason) -> Result<bool, Code> {
        if !self
            .current()
            .is_some_and(|x| x.owner == b.owner && x.gesture == b.gesture)
        {
            return Ok(false);
        }
        let mut l = self.ledger.clone();
        let e = l.dismiss(&b.owner, b.gesture, reason);
        self.install(l, e, None)?;
        Ok(true)
    }
    // UI close is exact; logical owner-global cancel is a separate API.
    // Narrow whole-popup key dismissal after the host has proved native
    // presentation and selection-only lineage. Spend a serial exactly once;
    // unlike a row hit, no revision rebasing can create a new action.
    pub(crate) fn dismiss_checked_escape(&mut self,b:&Branch,activation:u64,viewport:u64,serial:u64)->Result<bool,Code>{
        checked(self.owner()?==&b.owner&&self.live(b)&&activation==self.activation&&
            self.lease.as_ref().is_some_and(|l|l.viewport==viewport)&&serial>self.last_trigger,STALE)?;
        self.last_trigger=serial;
        self.dismiss_owner(b,CloseReason::Dismissed)
    }
    pub(crate) fn dismiss_ui(&mut self, b: &Branch, input: Trigger) -> Result<bool, Code> {
        self.input(&b.owner, input)?;
        checked(self.live(b), STALE)?;
        self.dismiss_owner(b, CloseReason::Dismissed)
    }
    pub(crate) fn eligibility(&mut self, on: bool) -> Result<(), Code> {
        if !on {
            self.root_switch = None;
            self.eligible = false;
            self.proof = None;
            self.anchor_frame = None;
            let Some(epoch) = self.activation.checked_add(1) else {
                self.detach();
                return Err(OUT_OF_RANGE);
            };
            self.activation = epoch;
            if let Some(b) = self.current().cloned() {
                self.dismiss_owner(&b, CloseReason::Deactivated)?;
            }
        } else {
            checked(self.lease.is_some(), STALE)?;
            self.eligible = true;
        }
        Ok(())
    }
    pub(crate) fn viewport(&mut self, v: u64) -> Result<(), Code> {
        checked(v > self.lease.as_ref().ok_or(STALE)?.viewport, STALE)?;
        self.root_switch = None;
        if let Some(b) = self.current().cloned() {
            self.dismiss_owner(&b, CloseReason::Invalidated)?;
        }
        self.lease.as_mut().unwrap().viewport = v;
        self.proof = None;
        self.anchor_frame = None;
        Ok(())
    }
    // Native overlay expands/shrinks the same client child. Accepted/open
    // logical menu survives a relayout, never its old physical input proof.
    // A not-yet-accepted provider request is retired on size change.
    pub(crate) fn relayout(&mut self, v: u64) -> Result<(), Code> {
        checked(v > self.lease.as_ref().ok_or(STALE)?.viewport, STALE)?;
        self.root_switch = None;
        if self.active.as_ref().is_some_and(|a| !a.accepted) {
            if let Some(b) = self.current().cloned() {
                self.dismiss_owner(&b, CloseReason::Invalidated)?;
            }
        }
        self.lease.as_mut().unwrap().viewport = v;
        self.proof = None;
        self.anchor_frame = None;
        Ok(())
    }
    pub(crate) fn publish(&mut self, next: ManagedDoc) -> Result<(), Code> {
        self.doc.preserve_checked(&next)?;
        self.publish_checked_source(next)
    }
    // Only the exact owner-acknowledged candidate may bypass ordinary
    // transient checked-row immutability. Caller stages and verifies scope.
    pub(crate) fn publish_checked_source(&mut self, next: ManagedDoc) -> Result<(), Code> {
        self.publish_checked_source_inner(next,false)
    }
    fn publish_checked_source_inner(&mut self,next:ManagedDoc,switch_source_lineage:bool)->Result<(),Code>{
        checked(
            next.model.generation == self.doc.model.generation
                && next.model.revision >= self.doc.model.revision,
            STALE,
        )?;
        if let Some(a) = self.active.clone() {
            let valid = self.eligible
                && next
                    .path_identity(&a.branch.path)
                    .is_ok_and(|p| p == a.identity);
            let mut l = self.ledger.clone();
            let (b, e) = l.reconcile(
                &a.branch.owner,
                &a.branch.placement,
                &a.branch.path,
                &a.branch.managed,
                next.model.revision,
                valid,
            );
            self.install(l, e, b.map(|branch| Active { branch, ..a }))?;
        }
        self.root_switch_publication(&next,switch_source_lineage);
        self.doc = next;
        Ok(())
    }
    pub(crate) fn patch(&mut self, wire: &str) -> Result<(), Code> {
        let n = self.doc.patch(wire)?;
        self.publish(n)
    }
    fn requested(&self, r: &Request) -> bool {
        self.active
            .as_ref()
            .is_some_and(|a| a.pending.as_ref() == Some(r) && self.live(&a.branch))
    }
    pub(crate) fn cancel(&mut self, r: &Request) -> Result<bool, Code> {
        if !self.requested(r) {
            return Ok(false);
        }
        let mut l = self.ledger.clone();
        let (b, e) = l.cancel_request(r, CloseReason::Rejected).map_err(code)?;
        let a = b
            .map(|branch| {
                self.doc.path_identity(&branch.path).map(|identity| Active {
                    branch,
                    identity,
                    pending: None,
                    accepted: true,
                })
            })
            .transpose()?;
        self.install(l, e, a)?;
        Ok(true)
    }
    pub(crate) fn begin_drain(&mut self) -> bool {
        self.turn.is_none() && self.offer.is_none() && self.lease.is_some() && self.fx.begin_drain()
    }
    /// Bounded UI runner first receives an inert offer, resolves its exact
    /// weak source sink, then claims it immediately before source invocation.
    pub(crate) fn offer_effect(&mut self, receiver: u64) -> Result<Option<Delivery>, Code> {
        checked(
            self.turn.is_none()
                && self.offer.is_none()
                && self.lease.as_ref().is_some_and(|l| l.receiver == receiver),
            STALE,
        )?;
        let d = self.fx.pop().map(|effect| Delivery { receiver, effect });
        self.offer = d.clone();
        Ok(d)
    }
    pub(crate) fn claim_effect(&mut self, d: &Delivery, has_sink: bool) -> Result<bool, Code> {
        checked(
            self.turn.is_none()
                && self.offer.as_ref() == Some(d)
                && self
                    .lease
                    .as_ref()
                    .is_some_and(|l| l.receiver == d.receiver),
            STALE,
        )?;
        self.offer = None;
        let effect = &d.effect;
        let accepted = match effect {
            Lifecycle::Requested(r) => {
                if has_sink && self.requested(r) {
                    if self
                        .fx
                        .claim_request(&mut self.ledger, r, self.doc.model.revision)
                    {
                        true
                    } else {
                        self.cancel(r)?;
                        false
                    }
                } else {
                    self.fx.skip_volatile(effect);
                    self.cancel(r)?;
                    false
                }
            }
            Lifecycle::Opened { request, revision } => {
                if has_sink && self.eligible {
                    self.fx.claim_opened(
                        &mut self.ledger,
                        request,
                        *revision,
                        self.doc.model.revision,
                    )
                } else {
                    self.fx.skip_volatile(effect);
                    false
                }
            }
            Lifecycle::Closed { .. } => self.fx.claim_closed(effect) && has_sink,
        };
        self.root_switch_claim(effect,accepted);
        if accepted {
            self.turn = Some(Turn {
                delivery: d.clone(),
                reply: Reply::None,
            });
        }
        Ok(accepted)
    }
    pub(crate) fn end_drain(&mut self) -> Result<(), Code> {
        checked(self.turn.is_none() && self.offer.is_none(), STALE)?;
        self.fx.end_drain().map_err(code)
    }
    // Exact one-shot reply only during claimed Requested delivery; prepare now,
    // publish only after that callback completes and the same scope survives.
    pub(crate) fn reply(
        &mut self,
        d: &Delivery,
        xml: &str,
        nested: Vec<Declaration>,
    ) -> Result<(), Code> {
        let Lifecycle::Requested(r) = &d.effect else {
            return Err(STALE);
        };
        checked(
            self.turn
                .as_ref()
                .is_some_and(|t| t.delivery == *d && matches!(&t.reply, Reply::None))
                && self.requested(r),
            STALE,
        )?;
        self.ledger
            .validate_resolution(r, self.doc.model.revision)
            .map_err(code)?;
        let id = r.branch.path.last().ok_or(STALE)?;
        let provider = self.doc.provider(id).ok_or(STALE)?;
        let result = self.doc.prepare(id, provider, r.revision, xml, nested);
        let t = self.turn.as_mut().unwrap();
        match result {
            Ok(Prepared::Publish(n)) => {
                t.reply = Reply::Candidate(n);
                Ok(())
            }
            Ok(Prepared::Empty) => {
                t.reply = Reply::Reject;
                Ok(())
            }
            Err(e) => {
                t.reply = Reply::Reject;
                Err(e)
            }
        }
    }
    pub(crate) fn finish(&mut self, d: &Delivery, success: bool) -> Result<(), Code> {
        checked(self.turn.as_ref().is_some_and(|t| t.delivery == *d), STALE)?;
        let t = self.turn.take().unwrap();
        self.root_switch_finish_closed(d,success);
        if let Lifecycle::Requested(r) = &d.effect {
            if !self.requested(r) {
                return Ok(());
            } // reentrant replacement or retirement
            if let (true, Reply::Candidate(next)) = (success, t.reply) {
                let mut l = self.ledger.clone();
                let b = l
                    .accept_prepared(r, self.doc.model.revision, next.model.revision)
                    .map_err(code)?;
                let identity = next.path_identity(&b.path)?;
                self.install(
                    l,
                    vec![],
                    Some(Active {
                        branch: b,
                        identity,
                        pending: Some(r.clone()),
                        accepted: true,
                    }),
                )?;
                self.doc = next;
            } else {
                self.cancel(r)?;
            }
        }
        Ok(())
    }
    pub(crate) fn logical_opened(&mut self, b: &Branch, r: &Request) -> Result<(), Code> {
        checked(
            self.live(b) && self.requested(r) && self.turn.is_none(),
            STALE,
        )?;
        let mut l = self.ledger.clone();
        let e = l
            .opened(r, b.model_revision)
            .map_err(code)?
            .into_iter()
            .collect();
        let identity = self.doc.path_identity(&b.path)?;
        self.install(
            l,
            e,
            Some(Active {
                branch: b.clone(),
                identity,
                pending: None,
                accepted: true,
            }),
        )
    }
    // Caller supplies real completed presentation evidence (not pending layout).
    // This isolated actor model cannot attest native pixels or owner CloseUp.
    pub(crate) fn presentation_candidate(
        &self,
        b: &Branch,
        viewport: u64,
        activation: u64,
        frame: u64,
    ) -> Result<(), Code> {
        checked(
            self.live(b)
                && self.turn.is_none()
                && activation == self.activation
                && self.active.as_ref().is_some_and(|a| a.accepted)
                && self.lease.as_ref().is_some_and(|l| l.viewport == viewport)
                && frame > self.last_frame,
            STALE,
        )
    }
    pub(crate) fn presented(
        &mut self,
        b: &Branch,
        viewport: u64,
        activation: u64,
        frame: u64,
    ) -> Result<Proof, Code> {
        checked(
            self.live(b)
                && activation == self.activation
                && self.turn.is_none()
                && self.active.as_ref().is_some_and(|a| a.pending.is_none())
                && self.lease.as_ref().is_some_and(|l| l.viewport == viewport)
                && frame > self.last_frame,
            STALE,
        )?;
        let p = Proof {
            branch: b.clone(),
            viewport,
            activation,
            frame,
        };
        self.last_frame = frame;
        self.anchor_frame = Some((frame, self.doc.model.revision));
        self.proof = Some(p.clone());
        Ok(p)
    }
    // Cached descendants are data only. Pending/accepted levels render no rows;
    // a legacy action (even with a current model revision) may not reach a
    // transient row or managed root. All real production routes must share
    // this choke point, including keyboard, KeyTips, direct GUI gestures.
    pub(crate) fn render_rows(&self, b: &Branch) -> Result<&[String], Code> {
        checked(
            self.live(b) && self.active.as_ref().is_some_and(|a| a.pending.is_none()),
            STALE,
        )?;
        Ok(&self
            .doc
            .model
            .controls
            .get(b.path.last().ok_or(STALE)?)
            .ok_or(STALE)?
            .children)
    }
    pub(crate) fn legacy_activate(&mut self, id: &str, item: Option<usize>) -> Result<Value, Code> {
        checked(
            self.eligible && !self.doc.is_transient(id) && self.doc.provider(id).is_none()&&!self.root_switch_legacy_blocked(id),
            STALE,
        )?;
        let (model, event) = self.doc.model.activate(id, item)?;
        let mut n = self.doc.clone();
        n.model = Arc::new(model);
        n.validate()?;
        self.publish(n)?;
        self.root_switch = None; // only a successful separate command is a meaningful boundary
        Ok(event)
    }
    /// A one-use inert command authorization, before any owner business action.
    /// Exact immutable row and physical proof, never current ordinal/path lookup.
    pub(crate) fn view(&self) -> Option<(Branch, Vec<String>, Option<Request>, bool)> {
        let a = self.active.as_ref()?;
        let mut path = a.branch.path.clone();
        if !a.accepted {
            path.pop();
        }
        Some((a.branch.clone(), path, a.pending.clone(), a.accepted))
    }
    pub(crate) fn active_request(&self, request: &Request) -> bool {
        self.ledger.active_request(request)
    }
    pub(crate) fn scope(&self) -> Option<(Lease, u64, bool)> {
        self.lease
            .as_ref()
            .map(|l| (l.clone(), self.activation, self.eligible))
    }
    pub(crate) fn proof(&self) -> Option<Proof> {
        self.proof.clone()
    }
    pub(crate) fn turn_active(&self) -> bool {
        self.turn.is_some()
    }
    pub(crate) fn has_pending_effects(&self) -> bool {
        self.fx.has_pending() || self.offer.is_some()
    }
    // Actual tree reimport retires the old branch and input lease, preserving
    // already delivered source OnPopup credits for exact weak cleanup.
    pub(crate) fn retire_model(&mut self) -> Result<(), Code> {
        self.eligibility(false)
    }
    pub(crate) fn replace_doc(
        &mut self,
        doc: ManagedDoc,
        owner: Owner,
        eligible: bool,
    ) -> Result<(), Code> {
        self.retire_model()?;
        if let Some(l) = self.lease.as_mut() {
            checked(owner.gui_scope == l.owner.gui_scope, STALE)?;
            l.owner = owner;
        }
        self.doc = doc;
        self.eligible = eligible && self.lease.is_some();
        self.anchor_frame = None;
        self.proof = None;
        Ok(())
    }
    pub(crate) fn claim_leaf(
        &mut self,
        p: &Proof,
        input: Trigger,
        row: &Arc<RibbonControl>,
    ) -> Result<Arc<RibbonControl>, Code> {
        self.input(&p.branch.owner, input)?;
        checked(
            self.proof.as_ref() == Some(p)
                && p.activation == input.activation
                && p.frame == input.frame
                && self.live(&p.branch)
                && self.turn.is_none(),
            STALE,
        )?;
        let level = p.branch.path.last().ok_or(STALE)?;
        let actual = self.doc.model.controls.get(&row.id).ok_or(STALE)?;
        checked(
            Arc::ptr_eq(actual, row)
                && actual.parent.as_ref() == Some(level)
                && matches!(actual.kind, RibbonKind::Button | RibbonKind::ToggleButton)
                && self.doc.model.can_activate(&row.id),
            STALE,
        )?;
        let result = actual.clone();
        self.dismiss_owner(&p.branch, CloseReason::Dismissed)?;
        Ok(result)
    }
    pub(crate) fn claim_persistent_checked(
        &mut self,p:&Proof,input:Trigger,row:&Arc<RibbonControl>
    )->Result<Arc<RibbonControl>,Code>{
        self.input(&p.branch.owner,input)?;
        checked(self.proof.as_ref()==Some(p)&&p.activation==input.activation&&
            p.frame==input.frame&&self.live(&p.branch)&&self.turn.is_none(),STALE)?;
        let level=p.branch.path.last().ok_or(STALE)?;
        let actual=self.doc.model.controls.get(&row.id).ok_or(STALE)?;
        checked(self.doc.profile(level)==Profile::PersistentChecked&&
            Arc::ptr_eq(actual,row)&&actual.parent.as_ref()==Some(level)&&
            actual.kind==RibbonKind::ToggleButton&&self.doc.model.can_activate(&row.id),STALE)?;
        let result=actual.clone();
        // No close or optimistic model update. A second source action cannot
        // be minted until a new actual Drawn and the host's pending gate clear.
        self.proof=None;
        Ok(result)
    }
}
#[cfg(test)]
#[path = "ribbon_menu_actor_tests.rs"]
mod tests;
