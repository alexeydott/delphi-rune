// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Owner-managed regular Ribbon menus. All logical state lives on the host
//! worker; only inert offers/receipts cross to the native owning UI thread.
use super::*;
use crate::ribbon::{
    owner_menu::{
        actor::{
            Actor, Branch, CloseReason, Delivery, Lease, Lifecycle, Owner, Proof, Request, Trigger,
            SwitchFence,SwitchTarget,SwitchPoint,RootSwitchView,SwitchAppliedPlan,
        },
        Declaration, ManagedDoc, Profile,
    },
    RibbonControl, RibbonKind, RibbonModel,
};
use crate::{INVALID_SCHEMA, OUT_OF_RANGE, STALE};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    thread::ThreadId,
    time::{Duration, Instant},
};

const OFFER_TIMEOUT: Duration = Duration::from_secs(5);
/// Late native owner focus-loss attestation only, never durable Closed expiry.
pub(crate) const RETIRED_FOCUS_TIMEOUT: Duration = Duration::from_millis(250);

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
    pub(crate) checked_pending: bool,
    pub(crate) switch_settling:bool,
    pub(crate) root_switch:Option<RootSwitchView>,
}
impl OwnerMenuView {
    pub(crate) fn managed_root(&self, id: &str) -> bool {
        if self.branch.as_ref().and_then(|b|b.path.first()).is_some_and(|root|root==id){return true}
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
    profile: Profile,
    source_revision: u64,
    selection_revision: u64,
    // Exact current model revision derived from the last actual draw solely
    // through accepted selection-only acknowledgement(s). External patch
    // does not renew this receipt.
    close_revision: u64,
    rows: Vec<(String,bool)>,
    dirty: bool,
    source_uncertain: bool,
    attested_close: Option<CloseReason>,
    // Actual installed original applied frame, distinct from a newer Rust
    // Drawn frame in the same compatible geometry run.
    attested_switch: Option<NativeMenuFence>,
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
    closed_cause: Option<CloseReason>,
    outside_focus_epoch: Option<u64>,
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
impl ProviderReceipt {
    fn checked(&self)->bool{self.profile==Profile::PersistentChecked}
    fn commit(&self,reason:CloseReason)->bool{
        self.checked() && self.presented && self.dirty && !self.source_uncertain &&
            (matches!(reason,CloseReason::Dismissed|CloseReason::OutsideObserved|
                CloseReason::OwnerDeactivated|CloseReason::BranchChanged)||
                (reason==CloseReason::Replaced&&self.attested_close==Some(CloseReason::Replaced)&&self.attested_switch.is_some()))
    }
}
impl Offered {
    fn wire(&self) -> Value {
        let (kind, branch, provider, reason, presented, leaf, pressed, revision, commit) = match &self.kind
        {
            OfferedKind::Life(d, p) => {
                let (kind, reason, revision, commit) = match &d.effect {
                    Lifecycle::Requested(r) => ("requested", None, r.revision, false),
                    Lifecycle::Opened { revision, .. } => ("opened", None, *revision, false),
                    Lifecycle::Closed { reason, .. } => {
                        let reason=if *reason==CloseReason::Deactivated{
                            p.attested_close.unwrap_or(*reason)
                        }else{*reason};
                        (
                        "closed",
                        Some(match reason {
                            CloseReason::Dismissed => "dismissed",
                            CloseReason::Replaced => "replaced",
                            CloseReason::BranchChanged => "branch_changed",
                            CloseReason::Invalidated => "invalidated",
                            CloseReason::Rejected => "rejected",
                            CloseReason::Deactivated => "deactivated",
                            CloseReason::OutsideObserved=>"outside_observed",
                            CloseReason::OwnerDeactivated=>"owner_deactivated",
                        }),
                        if p.checked(){p.selection_revision.max(p.request.revision)}else{
                            p.drawn.map_or(p.request.revision, |d| d.revision)
                        },
                        p.commit(reason),
                    )},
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
                    commit,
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
                false,
            ),
        };
        let native=if reason==Some("replaced"){provider.attested_switch.or_else(||provider.drawn.and_then(|d|d.native))}
            else{provider.drawn.and_then(|d|d.native)};
        json!({"ticket":self.ticket,"kind":kind,"mount":branch.owner.mount,
            "generation":branch.owner.generation,"revision":revision,"gui_scope":branch.owner.gui_scope,
            "gesture":branch.gesture,"branch":branch.serial,"request":provider.request.id,"provider":provider.provider,
            "path":branch.path,"presented":presented,"reason":reason,"leaf":leaf,"pressed":pressed,"epoch":branch.owner.epoch,
            "drawn_frame":provider.drawn.map(|d|d.frame),"native_session":native.map(|n|n.session),
            "native_binding":native.map(|n|n.binding),"native_viewport":native.map(|n|n.viewport),
            "native_frame":native.map(|n|n.frame),"native_popup":native.map(|n|n.popup),
            "profile":if provider.checked(){"persistent_checked"}else{"regular"},
            "source_revision":(provider.checked()&&provider.source_revision!=0).then_some(provider.source_revision),
            "checked_state":(provider.checked()&&provider.source_revision!=0).then(||provider.rows.iter().map(|(id,pressed)|json!({"id":id,"pressed":pressed})).collect::<Vec<_>>()),
            "dirty":provider.checked()&&provider.dirty,"commit":commit})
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
    selection_reply: Option<ManagedDoc>,
    selection_attempted: bool,
    // Bounded same-gesture candidate for true native owner activation which
    // may be observed *after* child WM_KILLFOCUS. Generic loss itself never
    // authorizes commit. One exact attestation, before durable Closed claim.
    retired_focus: Option<(Branch,u64,u64,Instant)>,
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
            selection_reply:None,
            selection_attempted:false,
            retired_focus:None,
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
        self.retired_focus=None;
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
                || pending.is_some() || self.actor.root_switch_view().is_some()||self.actor.root_switch_settlement_pending(),
            checked_pending:self.checked_pending(),
            switch_settling:self.actor.root_switch_settlement_pending(),
            root_switch:self.actor.root_switch_view(),
        })
    }
    fn checked_pending(&self)->bool{
        self.action.as_ref().is_some_and(|a|a.provider.checked()) ||
          self.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(a) if a.provider.checked())) ||
          self.turn.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(a) if a.provider.checked()))
    }
    // Logical close may precede owner delivery. Preserve only an already
    // consumed checked action belonging to that exact *ordinary* close.
    // Generic focus loss/reimport/viewport changes still retire it.
    fn ordinary_closed(&mut self,b:&Branch,cause:CloseReason){
        let mark=|a:&mut ActionReceipt|{
            if a.provider.checked() && a.branch==*b && a.closed_cause.is_none(){a.closed_cause=Some(cause);}
        };
        if let Some(a)=&mut self.action{mark(a)}
        if let Some(Offered{kind:OfferedKind::Action(a),..})=&mut self.offer{mark(a)}
        if let Some(Offered{kind:OfferedKind::Action(a),..})=&mut self.turn{mark(a)}
    }
    fn native_close(&mut self,branch:&Branch,fence:NativeMenuFence,reason:CloseReason)->Result<bool,Code>{
        if self.actor.current()!=Some(branch){return Err(STALE)}
        let relevant=|p:&ProviderReceipt|p.request.branch.owner==branch.owner&&
            p.request.branch.gesture==branch.gesture&&branch.path.starts_with(&p.request.branch.path)&&
            self.actor.active_request(&p.request);
        let matches_fence=|p:&ProviderReceipt|p.drawn.and_then(|d|d.native).is_some_and(|n|
            n.session==fence.session&&n.binding==fence.binding&&n.viewport==fence.viewport&&
            n.popup==fence.popup&&fence.frame!=0&&fence.frame<=n.frame);
        // Every checked level that could commit must itself prove actual
        // current lineage and native fence. An ordinary ancestor's matching
        // whole-popup mask can never authorize a stale nested checked source.
        let observed=self.providers.values().any(|p|relevant(p)&&matches_fence(p));
        let all_checked=self.providers.values().filter(|p|relevant(p)&&p.checked())
            .all(|p|p.close_revision==branch.model_revision&&matches_fence(p));
        if !observed||!all_checked{return Err(STALE)}
        let changed=self.actor.dismiss_owner(branch,reason)?;
        if changed&&reason==CloseReason::OutsideObserved{self.ordinary_closed(branch,reason);}
        if changed&&reason==CloseReason::OwnerDeactivated{
            self.action=None;
            if self.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(_))){self.offer=None;}
        }
        Ok(changed)
    }
    fn publish_external(&mut self,candidate:ManagedDoc)->Result<(),Code>{
        let changed=candidate.model.revision!=self.actor.doc.model.revision;
        self.actor.publish(candidate)?;
        if changed{
            self.retired_focus=None;
            for p in self.providers.values_mut(){p.close_revision=0;}
        }
        Ok(())
    }
    fn revoke_retired_business(&mut self){
        self.retired_focus=None;
        // Layout/focus proof cannot upgrade a pending terminal candidate.
        // Preserve a previously genuine close obligation for the exact live
        // source; source/receiver retirement independently revokes it.
    }
    fn attest_retired_deactivation(&mut self,b:&Branch,fence:NativeMenuFence,activation:u64,viewport:u64,now:Instant)->Result<bool,Code>{
        let Some((old,old_activation,old_viewport,created))=&self.retired_focus else{return Ok(false)};
        if now.saturating_duration_since(*created)>=RETIRED_FOCUS_TIMEOUT{
            self.retired_focus=None;return Ok(false);
        }
        if old!=b||*old_activation!=activation||*old_viewport!=viewport{return Err(STALE)}
        let valid=self.registered&&self.actor.current().is_none()&&self.actor.scope().is_some_and(|(l,a,eligible)|
            !eligible&&l.owner==b.owner&&Some(a)==activation.checked_add(1)&&l.viewport==viewport);
        if !valid{return Err(STALE)}
        // Original provider must still owe its durable Closed, not have
        // been claimed/retired/reimported. Only upgrade generic focus loss.
        let same_source=|p:&ProviderReceipt|p.checked()&&
            p.close_revision==b.model_revision&&
            p.request.branch.owner==b.owner&&p.request.branch.gesture==b.gesture&&
            b.path.starts_with(&p.request.branch.path);
        let same_fence=|p:&ProviderReceipt|p.drawn.and_then(|d|d.native).is_some_and(|n|
            n.session==fence.session&&n.binding==fence.binding&&n.viewport==fence.viewport&&
            n.popup==fence.popup&&fence.frame<=n.frame);
        if self.providers.values().any(|p|same_source(p)) &&
            !self.providers.values().any(|p|same_source(p)&&same_fence(p)){return Err(STALE)}
        let mut changed=false;
        for p in self.providers.values_mut(){
            if same_source(p)&&same_fence(p)&&p.presented&&!p.source_uncertain&&p.attested_close.is_none(){
                p.attested_close=Some(CloseReason::OwnerDeactivated);changed=true;
            }
        }
        self.retired_focus=None;
        Ok(changed)
    }
    #[cfg(test)]
    fn sync(&mut self, eligible: bool) -> Result<(), Code> { self.sync_at(eligible,Instant::now()) }
    fn sync_at(&mut self, eligible: bool, now:Instant) -> Result<(), Code> {
        let on = eligible && self.registered;
        if let Some((lease,activation,_old))=self.actor.scope().filter(|(_,_,old)|*old!=on){
            if !on {
                self.retired_focus=self.actor.current().cloned().map(|b|(b,activation,lease.viewport,now));
                let next=activation.checked_add(1).ok_or(OUT_OF_RANGE)?;
                // OutsideObserved may transfer focus to a native sibling
                // immediately after the exact already-consumed check. This
                // gate preserves one transition only; all other loss cancels
                // unclaimed action. Source receiver reattests actual owner.
                let permit=|a:&mut ActionReceipt|{
                    if a.provider.checked()&&a.closed_cause==Some(CloseReason::OutsideObserved)&&
                        a.outside_focus_epoch.is_none()&&a.owner==lease.owner&&
                        a.activation==activation&&a.viewport==lease.viewport{
                        a.outside_focus_epoch=Some(next);
                    }
                };
                if let Some(a)=&mut self.action{permit(a);}
                if let Some(Offered{kind:OfferedKind::Action(a),..})=&mut self.offer{permit(a);}
                if let Some(Offered{kind:OfferedKind::Action(a),..})=&mut self.turn{permit(a);}
            }else{
                self.retired_focus=None;
                if self.action.as_ref().is_some_and(|a|a.outside_focus_epoch.is_some()){self.action=None;}
                if self.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(a) if a.outside_focus_epoch.is_some())){self.offer=None;}
            }
            self.actor.eligibility(on)?;
            if !on {
                if self.action.as_ref().is_some_and(|a|a.outside_focus_epoch.is_none()){self.action=None;}
            }
        }
        Ok(())
    }
    fn retire(&mut self) -> Result<(), Code> {
        self.registered = false;
        self.retired_focus=None;
        self.action = None;
        self.selection_reply=None;
        for p in self.providers.values_mut(){p.source_uncertain=true;}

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
        let before_switch=self.actor.root_switch_state();
        let expired = self.expire(now)?;
        self.retired_focus=None;
        // An ordinary begin cannot bypass exact native replacement proof for
        // a currently shown persistent source. The V2 root switch is separate.
        if previous.is_some_and(|b|b.path.first().is_some_and(|r|r!=id)&&self.providers.values().any(|p|
            p.checked()&&p.presented&&p.request.branch.owner==b.owner&&p.request.branch.gesture==b.gesture&&
            b.path.starts_with(&p.request.branch.path)&&self.actor.active_request(&p.request))){
            self.actor.reject_root_switch_input(owner,input);
            return Ok((Err(STALE),expired||before_switch!=self.actor.root_switch_state()))
        }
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
        let changed = expired || result.is_ok()||before_switch!=self.actor.root_switch_state();
        Ok((result, changed))
    }
    // Exact actual physical root switch. Prior displayed provider obligations
    // are independently attested here before the actor spends the Up receipt.
    fn reserve_root_switch(&mut self,proof:&Proof,input:Trigger,native:SwitchFence,row:Arc<RibbonControl>,rect:[u32;4],base:[u32;4],point:SwitchPoint,
        arrived:Instant,now:Instant)->Result<(),Code>{
        if self.checked_pending()||self.action.is_some()||self.turn.is_some()||self.offer.is_some()||
            !self.acknowledged(&proof.branch){self.actor.reject_root_switch_input(&proof.branch.owner,input);return Err(STALE)}
        let target=match SwitchTarget::capture(&self.actor.doc,row,rect,base,point){Ok(t)=>t,Err(e)=>{
            self.actor.reject_root_switch_input(&proof.branch.owner,input);return Err(e)
        }};
        let branch=&proof.branch;
        let mut providers:Vec<_>=self.providers.values().filter(|p|
            p.request.branch.owner==branch.owner&&p.request.branch.gesture==branch.gesture&&
            branch.path.starts_with(&p.request.branch.path)&&self.actor.active_request(&p.request)).collect();
        providers.sort_by_key(|p|std::cmp::Reverse(p.request.branch.path.len()));
        let exact=|p:&&ProviderReceipt|p.presented&&!p.source_uncertain&&p.drawn.and_then(|d|d.native).is_some_and(|n|
            n.session==native.session&&n.binding==native.binding&&n.viewport==native.viewport&&native.frame<=n.frame&&n.popup==native.popup)&&
            (!p.checked()||p.close_revision==branch.model_revision);
        if !providers.iter().all(exact){self.actor.reject_root_switch_input(&proof.branch.owner,input);return Err(STALE)}
        let requests:Vec<Request>=providers.iter().map(|p|p.request.clone()).collect();
        self.actor.reserve_root_switch(proof,input,native,target,&requests,arrived,now)?;
        // Exact prior native close proof is durable and checked-specific; an
        // ordinary unproven Replaced lifecycle is only cleanup, not business.
        let applied=NativeMenuFence{session:native.session,binding:native.binding,viewport:native.viewport,frame:native.frame,popup:native.popup};
        for r in &requests{if let Some(p)=self.providers.get_mut(&r.id){
            p.attested_switch=Some(applied);
            if p.checked(){p.attested_close=Some(CloseReason::Replaced);}
        }}
        self.track_pending(now);Ok(())
    }
    fn resume_root_switch(&mut self,serial:u64,row:Arc<RibbonControl>,rect:[u32;4],base:[u32;4],point:SwitchPoint,frame:u64,native:SwitchFence,now:Instant)->Result<(),Code>{
        let actual=match SwitchTarget::capture(&self.actor.doc,row,rect,base,point){Ok(t)=>t,Err(e)=>{self.actor.cancel_root_switch_serial(serial);return Err(e)}};
        self.actor.resume_root_switch(serial,&actual,frame,native,now)?;
        self.track_pending(now);Ok(())
    }
    fn action_current(&self, a: &ActionReceipt) -> bool {
        self.registered
            && (if a.provider.checked(){
                self.actor.current()==Some(&a.branch) ||
                    (a.closed_cause.is_some() && self.actor.current().is_none())
            }else{self.actor.current().is_none()})
            && self.actor.scope().is_some_and(|(l, epoch, eligible)| {
                l.owner==a.owner&&l.viewport==a.viewport&&(
                    (eligible&&epoch==a.activation) ||
                    (!eligible&&a.provider.checked()&&
                        a.closed_cause==Some(CloseReason::OutsideObserved)&&
                        a.outside_focus_epoch==Some(epoch)&&self.actor.current().is_none())
                )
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
            && (!a.provider.checked() || self.providers.get(&a.provider.request.id).is_some_and(|p|
                p.presented && !p.source_uncertain && p.source_revision==a.provider.source_revision &&
                p.provider==a.provider.provider))
    }
    // After the one-shot source callback was claimed, authoritative result
    // acceptance is distinct from the GUI's current eligibility. A reentrant
    // owner focus loss may close the branch; it cannot undo the original
    // accepted source operation or authorize a new one. Same source/model
    // identity/viewport required, no rebase onto another occurrence.
    fn action_ack_current(&self,a:&ActionReceipt)->bool{
        if !a.provider.checked(){return self.action_current(a)}
        self.registered&&self.actor.scope().is_some_and(|(l,epoch,_)|
            l.owner==a.owner&&l.viewport==a.viewport&&
            (epoch==a.activation||Some(epoch)==a.activation.checked_add(1)))&&
            (self.actor.current().is_none()||self.actor.current()==Some(&a.branch))&&
            self.actor.doc.model.revision==a.branch.model_revision&&
            self.actor.doc.model.controls.get(&a.row.id).is_some_and(|r|Arc::ptr_eq(r,&a.row))&&
            self.providers.get(&a.provider.request.id).is_some_and(|p|
                p.presented&&!p.source_uncertain&&p.source_revision==a.provider.source_revision&&
                p.provider==a.provider.provider)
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
                profile:self.actor.doc.profile(r.branch.path.last().ok_or(STALE)?),
                source_revision:0,selection_revision:0,close_revision:0,rows:vec![],dirty:false,source_uncertain:false,attested_close:None,attested_switch:None,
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
            if (p.checked()||p.attested_switch.is_some()) && matches!(&d.effect,Lifecycle::Closed{..}) {
                // Never renew ticket or source snapshot. Retirement may only
                // revoke its commit authorization, requiring a fresh offer.
                let live=self.providers.get(&p.request.id);
                let revoke=!self.registered || live.is_none_or(|live|
                    live.source_uncertain || live.source_revision!=p.source_revision ||
                    live.provider!=p.provider);
                let attested=live.and_then(|live|live.attested_close);
                let switch_fence=live.and_then(|live|live.attested_switch);
                let revoke=revoke||switch_fence!=p.attested_switch;
                if (revoke&&!p.source_uncertain)||(!revoke&&attested!=p.attested_close){
                    if revoke{self.actor.revoke_root_switch_request(&p.request);p.source_uncertain=true;}else{p.attested_close=attested;}
                    self.next_ticket=self.next_ticket.checked_add(1).ok_or(OUT_OF_RANGE)?;
                    o.ticket=self.next_ticket;
                }
            }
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
    fn reserve_action(&mut self)->Result<Option<Value>,Code>{
        if let Some(a)=self.action.take(){
            if self.action_current(&a){
                self.next_ticket=self.next_ticket.checked_add(1).ok_or(OUT_OF_RANGE)?;
                let offered=Offered{ticket:self.next_ticket,created:a.created,kind:OfferedKind::Action(a)};
                let wire=offered.wire();self.offer=Some(offered);return Ok(Some(wire))
            }
        }
        Ok(None)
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
        // A consumed persistent check may already have a durable Closed
        // behind it. Do not offer Closed snapshot before this exact action
        // has accepted/failed/expired. Ordinary actions retain old ordering.
        if self.action.as_ref().is_some_and(|a|a.provider.checked()) {
            if let Some(v)=self.reserve_action()?{return Ok(Some(v));}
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
        self.reserve_action()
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
            if let Some(Offered{kind:OfferedKind::Life(d,p),..})=&self.offer {
                if (p.checked()||p.attested_switch.is_some()) && matches!(&d.effect,Lifecycle::Closed{..}) &&
                    !p.source_uncertain && (!self.registered ||
                        self.providers.get(&p.request.id).is_none_or(|live|
                            live.source_uncertain||live.source_revision!=p.source_revision||
                            live.provider!=p.provider||live.attested_close!=p.attested_close||live.attested_switch!=p.attested_switch)){
                    return Ok(false);
                }
            }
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
                if self.actor.root_switch_debt_matches(&d.effect)&&
                    (p.source_uncertain||p.attested_switch.is_none()||p.checked()&&p.dirty&&!p.commit(CloseReason::Replaced)){
                    self.actor.revoke_root_switch_request(&p.request);
                }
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
            self.selection_reply=None;
            self.selection_attempted=false;
            self.turn = Some(o);
        }
        self.track_pending(now);
        Ok(claimed)
    }

    fn expire(&mut self, now: Instant) -> Result<bool, Code> {
        self.track_pending(now);
        let switch_expired=self.actor.root_switch_expire(now);
        if self.turn.is_some() {
            return Ok(switch_expired);
        }
        let mut changed = switch_expired;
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
            if matches!(&d.effect,Lifecycle::Closed{reason:CloseReason::Replaced,..}) {
                if xml=="<rootSwitchSourceBegin/>"{
                    if !self.actor.root_switch_debt_matches(&d.effect){
                        return if nested.is_empty(){Err(crate::NO_CALLBACK)}else{Err(INVALID_SCHEMA)}
                    }
                    if !nested.is_empty(){return self.actor.root_switch_bad_source_patch(d)}
                    return self.actor.begin_root_switch_source_execution(d)
                }
                if !nested.is_empty()||!xml.starts_with("<rootSwitchSourcePatch>")||!xml.ends_with("</rootSwitchSourcePatch>"){
                    return self.actor.root_switch_bad_source_patch(d)
                }
                let doc=match roxmltree::Document::parse(xml){Ok(doc)=>doc,Err(_)=>return self.actor.root_switch_bad_source_patch(d)};
                let root=doc.root_element();
                if root.tag_name().name()!="rootSwitchSourcePatch"||root.tag_name().namespace().is_some()||
                    root.attributes().len()!=0||root.children().count()!=1||root.children().any(|n|!n.is_text())||
                    doc.root().children().any(|n|n!=root&&!n.is_text()) {return self.actor.root_switch_bad_source_patch(d)}
                let Some(body)=root.text()else{return self.actor.root_switch_bad_source_patch(d)};
                return self.actor.root_switch_source_patch(d,body)
            }
            self.actor.reply(d, xml, nested)
        } else if let OfferedKind::Action(a)=&o.kind {
            if !a.provider.checked() || self.selection_attempted || !nested.is_empty(){return Err(STALE)}
            self.selection_attempted=true;
            if !self.action_ack_current(a){return Err(STALE)}
            let root=a.provider.request.branch.path.last().ok_or(STALE)?;
            self.selection_reply=Some(self.actor.doc.checked_ack(root,a.provider.source_revision,a.branch.model_revision,xml)?);
            Ok(())
        }else{Err(STALE)}
    }
    fn finish(&mut self, ticket: u64, success: bool) -> Result<(), Code> {
        if !self.turn.as_ref().is_some_and(|o| o.ticket == ticket) {
            return Err(STALE);
        }
        let o = self.turn.take().unwrap();
        if let OfferedKind::Life(d, p) = o.kind {
            self.actor.finish(&d, success)?;
            if p.checked() && matches!(&d.effect,Lifecycle::Requested(_)) && self.actor.active_request(&p.request) {
                let root=p.request.branch.path.last().ok_or(STALE)?;
                let revision=self.actor.doc.source_revision(root).ok_or(STALE)?;
                let rows=self.actor.doc.checked_rows(root)?;
                if let Some(p)=self.providers.get_mut(&p.request.id){
                    p.source_revision=revision;p.selection_revision=self.actor.doc.model.revision;p.rows=rows;
                }
            }
            if !success
                && matches!(&d.effect, Lifecycle::Opened { .. })
                && self.branch_contains(&p.request)
            {
                if let Some(b) = self.actor.current().cloned() {
                    self.actor.dismiss_owner(&b, CloseReason::Rejected)?;
                }
            }
        }else if let OfferedKind::Action(a)=o.kind {
            if a.provider.checked(){
                let candidate=self.selection_reply.take();
                if success && self.action_ack_current(&a) && candidate.is_some(){
                    let candidate=candidate.unwrap();
                    let root=a.provider.request.branch.path.last().ok_or(STALE)?;
                    let source=candidate.source_revision(root).ok_or(STALE)?;
                    let rows=candidate.checked_rows(root)?;
                    if let Some(p)=self.providers.get_mut(&a.provider.request.id){p.source_uncertain=true;}
                    self.actor.publish_checked_source(candidate)?;
                    if let Some(p)=self.providers.get_mut(&a.provider.request.id){
                        if p.close_revision==a.branch.model_revision && p.drawn.is_some(){
                            p.close_revision=self.actor.doc.model.revision;
                        }
                        p.source_revision=source;p.selection_revision=self.actor.doc.model.revision;
                        p.rows=rows;p.dirty=true;p.source_uncertain=false;
                    }
                }else{
                    // Source may have mutated before a failed ack/exception.
                    // Never replay, or commit an uncertain checked snapshot.
                    if let Some(p)=self.providers.get_mut(&a.provider.request.id){p.source_uncertain=true;}
                    if self.actor.current()==Some(&a.branch){
                        self.actor.dismiss_owner(&a.branch,CloseReason::Rejected)?;
                    }
                }
            }
        }
        self.selection_attempted=false;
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
                p.close_revision=branch.model_revision;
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
                            && !p.source_uncertain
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
        let claim=if provider.as_ref().is_some_and(ProviderReceipt::checked){
            self.actor.claim_persistent_checked(proof,input,row)?
        }else{self.actor.claim_leaf(proof,input,row)?};
        if let Some(provider) = provider {
            self.action = Some(ActionReceipt {
                owner: proof.branch.owner.clone(),
                activation: proof.activation,
                viewport: proof.viewport,
                branch: proof.branch.clone(),
                row: claim,
                provider,
                created: Instant::now(),
                closed_cause:None, outside_focus_epoch:None,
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
    pub(super) fn owner_menu_sync(&mut self) { self.owner_menu_sync_at(Instant::now()); }
    fn owner_menu_sync_at(&mut self, at:Instant) {
        if let Some(mut m) = self.owner_menu.take() {
            let on = self.owner_menu_eligible(&m.target);
            if m.sync_at(on,at).is_err() {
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
        at:Instant,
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
                    m.revoke_retired_business();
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
        self.owner_menu_sync_at(at);
        Ok(changed && self.owner_menu.is_some())
    }
    pub(super) fn owner_menu_view(&self) -> Option<OwnerMenuView> {
        self.owner_menu.as_ref()?.view()
    }
    /// One common successfully applied ACK transaction may consume a fresh
    /// contracted root proposal. Never infer source authority from a UI-only
    /// snapshot, and never cancel an alien/older serial.
    pub(super) fn owner_menu_switch_apply(&mut self,plan:SwitchAppliedPlan,ack:super::RibbonSourceApplied,source_idle:bool)->bool{
        let Some(m)=self.owner_menu.as_mut().filter(|m|m.registered)else{return false};
        let (owner,serial,frame,native)=match &plan{
            SwitchAppliedPlan::Resume{owner,serial,frame,native,..}|SwitchAppliedPlan::Cancel{owner,serial,frame,native}
                =>(owner,*serial,*frame,*native)};
        let Some(sw)=m.actor.root_switch_view().filter(|sw|sw.serial==serial)else{return false};
        if m.actor.owner().ok()!=Some(owner)||sw.ready_after_frame.is_none_or(|f|frame<=f)||
            native.session!=ack.fence.session||native.binding!=ack.fence.binding||native.viewport!=ack.fence.viewport||
            native.frame!=ack.fence.frame||native.popup!=0||ack.fence.popup!=0||
            native.session!=sw.native.session||native.binding!=sw.native.binding||native.viewport!=sw.native.viewport||
            native.frame<=sw.native.frame{return false}
        let before=(m.actor.current().cloned(),m.actor.root_switch_state());
        match plan{
            SwitchAppliedPlan::Resume{row,rect,base,point,..} if source_idle&&base==ack.strip=>{
                let _=m.resume_root_switch(serial,row,rect,base,point,frame,native,Instant::now());
            }
            _=>{m.actor.cancel_root_switch_serial(serial);}
        }
        before!=(m.actor.current().cloned(),m.actor.root_switch_state())
    }
    /// Actual shared source native observation independently cancels a stale
    /// pending destination on a newer meaningful arrival or structural loss;
    /// no reliance on an asynchronously retained GUI view. Passive pose/Up
    /// leaves arrival unchanged. The old durable source cleanup is separate.
    pub(super) fn owner_menu_switch_native_arrival(&mut self,prior:Option<super::RibbonSourceNative>,next:Option<super::RibbonSourceNative>)->bool{
        let Some(m)=self.owner_menu.as_mut()else{return false};
        let Some(sw)=m.actor.root_switch_view()else{return false};
        let exact=|n:super::RibbonSourceNative| n.session==sw.native.session&&n.binding==u64::from(sw.native.binding)&&n.viewport==sw.native.viewport;
        if prior.is_some_and(exact){
            let newer=next.is_some_and(|n|exact(n)&&n.arrival>sw.serial);
            let structural=next.is_none_or(|n|!exact(n)||prior.is_some_and(|p|p.receiver!=n.receiver||p.activation!=n.activation));
            if newer||structural{return m.actor.cancel_root_switch_serial(sw.serial)}
        }
        false
    }
    /// Authoritative common revoke, or exact old installed ACK on a pending
    /// switch after its own logical close. Never changes old source/cleanup.
    pub(super) fn owner_menu_switch_revoke_ack(&mut self,ack:super::RibbonSourceApplied,common_revoked:bool)->bool{
        let Some(m)=self.owner_menu.as_mut()else{return false};
        let Some(sw)=m.actor.root_switch_view()else{return false};
        let f=ack.fence;let old=sw.native;
        let same_scope=f.session==old.session&&f.binding==old.binding&&f.viewport==old.viewport;
        let exact_old=same_scope&&f.frame==old.frame&&f.popup==old.popup&&ack.strip==sw.base;
        if (common_revoked&&same_scope)||exact_old{m.actor.cancel_root_switch_serial(sw.serial)}else{false}
    }
    pub(super) fn owner_menu_legacy_allowed(&self, target: &str, id: &str) -> Result<(), Code> {
        if self.owner_menu.as_ref().is_some_and(|m| {
            m.registered
                && m.target == target
                && (m.actor.doc.is_transient(id) || m.actor.doc.provider(id).is_some() ||m.actor.root_switch_legacy_blocked(id))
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
            m.publish_external(candidate)?;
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
    pub(super) fn owner_menu_next(&mut self, thread: ThreadId, now:Instant) -> Result<Option<Value>, Code> {
        let id = self.owner_menu_thread(thread)?;
        self.owner_menu
            .as_mut()
            .ok_or(UNKNOWN_CONTROL)?
            .next(id, now)
    }
    pub(super) fn owner_menu_claim(
        &mut self,
        thread: ThreadId,
        ticket: u64,
        accept: bool,
        now:Instant,
    ) -> Result<bool, Code> {
        self.owner_menu_thread(thread)?;
        if accept&&self.headers_held(){return Err(crate::BUSY)}
        let m = self.owner_menu.as_mut().ok_or(UNKNOWN_CONTROL)?;
        if accept&&self.cell_windows.read_busy()&&m.offer.as_ref().is_some_and(|o|o.ticket==ticket){
            // Only a durable already owed Closed terminal may settle while
            // an older read has exact cleanup debt. It may commit source
            // data, so revoke the read's publication before accepting it.
            // New menu work is parked nonconsuming; decline/Finish remain.
            if !m.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Life(d,_) if matches!(&d.effect,Lifecycle::Closed{..}))){return Err(crate::BUSY)}
        }
        let claimed = m.claim(ticket, accept, now)?;
        if claimed {
            // Same FIFO, before any external source invocation. Retire old
            // passive offers even when no executing read exists; allow exact
            // durable Closed to settle without stranding old read cleanup.
            self.cell_windows.retire_source_effect();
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
        let m=self.owner_menu.as_mut().ok_or(UNKNOWN_CONTROL)?;
        let old=m.actor.doc.model.clone();
        let result=m.reply(ticket,xml,nested);
        let current=m.actor.doc.model.clone();
        if result.is_ok()&&m.registered&&!Arc::ptr_eq(&old,&current){
            let target=m.target.clone();
            self.node(&target,false)?.ribbon=Some(current);
        }
        result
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
        let result=m.finish(ticket,success);
        if m.turn.is_none(){m.turn_thread=None;}
        result?;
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
    #[cfg(test)]
    pub(crate) fn owner_menu_native_scope(
        &self,
        id: u64,
        native: Option<bool>,
        viewport: Option<u64>,
    ) -> Result<(), Code> {
        self.owner_menu_native_scope_at(id,native,viewport,Instant::now())
    }
    pub(crate) fn owner_menu_native_scope_at(
        &self,id:u64,native:Option<bool>,viewport:Option<u64>,at:Instant
    )->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(move|s|s.mutate_if(false,|s|Ok(((),s.owner_menu_scope_change(id,native,viewport,at)?))))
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
    pub(crate) fn owner_menu_reserve_root_switch(&self,proof:Proof,input:Trigger,native:SwitchFence,row:Arc<RibbonControl>,rect:[u32;4],base:[u32;4],point:SwitchPoint,
        source:super::RibbonSourceNative,portals:Vec<[u32;4]>,arrived:Instant)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=proof.branch.owner.mount.clone();
        let (result,changed)=e.queue.run(move|s|s.mutate_if(false,|s|{
            let ack=super::RibbonSourceApplied{fence:NativeMenuFence{session:native.session,binding:native.binding,viewport:native.viewport,frame:native.frame,popup:native.popup},strip:base};
            let exact=s.ribbon_source.menu_switch_mask(source,ack,&portals);
            let idle=!s.ribbon_source.pending();
            let spent=s.ribbon_source.menu_switch_input(source,input.serial);
            let m=s.owner_menu.as_mut().filter(|m|m.registered).ok_or(STALE)?;
            let before=(m.actor.current().cloned(),m.actor.root_switch_state());
            let result=if exact&&idle&&spent{
                m.reserve_root_switch(&proof,input,native,row,rect,base,point,arrived,Instant::now())
            }else{m.actor.reject_root_switch_input(&proof.branch.owner,input);Err(STALE)};
            let changed=before!=(m.actor.current().cloned(),m.actor.root_switch_state());
            Ok(((result,changed),changed))
        }))?;
        if changed{let _=e.events.emit(&target,"ribbon_menu_wake","{}");}
        result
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
                    let changed=m.actor.dismiss_ui(&branch,i)?;
                    if changed{m.ordinary_closed(&branch,CloseReason::Dismissed);}
                    changed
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
    pub(crate) fn owner_menu_revoke_retired_business(&self)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(move |s|s.mutate_if(false,|s|{
            let changed=s.owner_menu.as_mut().is_some_and(|m|{
                let mut changed=m.retired_focus.take().is_some();
                if m.action.as_ref().is_some_and(|a|a.closed_cause==Some(CloseReason::OutsideObserved)){
                    m.action=None;changed=true;
                }
                if m.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(a) if
                    a.closed_cause==Some(CloseReason::OutsideObserved))){
                    m.offer=None;changed=true;
                }
                changed
            });
            Ok(((),changed))
        }))
    }
    pub(crate) fn owner_menu_cancel_outside(&self,branch:Branch,fence:NativeMenuFence)->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let target=branch.owner.mount.clone();
        let changed=e.queue.run(move |s|s.mutate_if(false,|s|{
            let m=s.owner_menu.as_mut().ok_or(STALE)?;
            let matches=|a:&ActionReceipt|a.branch==branch&&a.provider.checked()&&
                a.closed_cause==Some(CloseReason::OutsideObserved)&&a.provider.drawn.and_then(|d|d.native).is_some_and(|n|
                    n.session==fence.session&&n.binding==fence.binding&&n.viewport==fence.viewport&&
                    n.popup==fence.popup&&fence.frame<=n.frame);
            let mut changed=false;
            if m.action.as_ref().is_some_and(|a|matches(a)){m.action=None;changed=true;}
            if m.offer.as_ref().is_some_and(|o|matches!(&o.kind,OfferedKind::Action(a) if matches(a))){
                m.offer=None;changed=true;
            }
            Ok((changed,changed))
        }))?;
        if changed{let _=e.events.emit(&target,"ribbon_menu_wake","{}");}
        Ok(changed)
    }
    pub(crate) fn owner_menu_attest_retired_deactivation(
        &self,branch:Branch,fence:NativeMenuFence,activation:u64,viewport:u64
    )->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let target=branch.owner.mount.clone();
        let changed=e.queue.run(move |s|s.mutate_if(false,|s|{
            let m=s.owner_menu.as_mut().ok_or(STALE)?;
            let changed=m.attest_retired_deactivation(&branch,fence,activation,viewport,Instant::now())?;
            Ok((changed,changed))
        }))?;
        if changed{let _=e.events.emit(&target,"ribbon_menu_wake","{}");}
        Ok(changed)
    }
    // Actual validated, once-consumed native V2 Escape, persistent checked
    // only. Unlike row activation this may close the same drawn popup after
    // an accepted selection-only revision, before its next paint.
    pub(crate) fn owner_menu_checked_escape(
        &self,branch:Branch,fence:NativeMenuFence,activation:u64,viewport:u64,serial:u64
    )->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let target=branch.owner.mount.clone();
        let changed=e.queue.run(move |s|s.mutate_if(false,|s|{
            let m=s.owner_menu.as_mut().filter(|m|m.registered).ok_or(STALE)?;
            if m.actor.current()!=Some(&branch){return Err(STALE)}
            if !m.providers.values().any(|p|p.checked()&&p.presented&&!p.source_uncertain&&
                p.close_revision==branch.model_revision&&m.actor.active_request(&p.request)&&
                p.request.branch.owner==branch.owner&&p.request.branch.gesture==branch.gesture&&
                branch.path==p.request.branch.path&&p.drawn.and_then(|d|d.native).is_some_and(|n|n==fence)){
                return Err(STALE)
            }
            let changed=m.actor.dismiss_checked_escape(&branch,activation,viewport,serial)?;
            if changed{m.ordinary_closed(&branch,CloseReason::Dismissed);}
            Ok((changed,changed))
        }))?;
        if changed{let _=e.events.emit(&target,"ribbon_menu_wake","{}");}
        Ok(changed)
    }
    pub(crate) fn owner_menu_native_dismiss(
        &self,branch:Branch,fence:NativeMenuFence,reason:CloseReason
    )->Result<bool,Code>{
        if !matches!(reason,CloseReason::OutsideObserved|CloseReason::OwnerDeactivated){return Err(crate::BAD_ARGUMENT)}
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let target=branch.owner.mount.clone();
        let changed=e.queue.run(move |s|s.mutate_if(false,|s|{
            let m=s.owner_menu.as_mut().filter(|m|m.registered).ok_or(STALE)?;
            if m.actor.current()!=Some(&branch){return Err(STALE)}
            let changed=m.native_close(&branch,fence,reason)?;
            Ok((changed,changed))
        }))?;
        if changed{let _=e.events.emit(&target,"ribbon_menu_wake","{}");}
        Ok(changed)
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
        self.menu_next_at(Instant::now())
    }
    pub(crate) fn menu_next_at(&self,now:Instant) -> Result<Option<Value>, Code> {
        let thread = std::thread::current().id();
        self.queue.run(move |s| {
            s.mutate_if(false, |s| {
                let before=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
                let value=s.owner_menu_next(thread,now);
                let after=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
                Ok((value,before!=after))
            })
        })?
    }
    pub(crate) fn menu_claim(&self, ticket: u64, accept: bool) -> Result<bool, Code> {
        self.menu_claim_at(ticket,accept,Instant::now())
    }
    pub(crate) fn menu_claim_at(&self,ticket:u64,accept:bool,now:Instant)->Result<bool,Code>{
        let thread=std::thread::current().id();
        self.queue.run(move |s|s.mutate_if(false,|s|{
            let before=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
            let value=s.owner_menu_claim(thread,ticket,accept,now);
            let after=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
            Ok((value,before!=after))
        }))?
    }
    pub(crate) fn menu_reply(
        &self,
        ticket: u64,
        xml: String,
        nested: Vec<Declaration>,
    ) -> Result<(), Code> {
        let thread = std::thread::current().id();
        self.queue.run(move|s|s.mutate_if(false,|s|{
            let before=s.owner_menu.as_ref().map(|m|(m.actor.doc.model.revision,m.actor.root_switch_state()));
            let result=s.owner_menu_reply(thread,ticket,&xml,nested);
            let after=s.owner_menu.as_ref().map(|m|(m.actor.doc.model.revision,m.actor.root_switch_state()));
            Ok((result,before!=after))
        }))?
    }
    pub(crate) fn menu_finish(&self, ticket: u64, success: bool) -> Result<(), Code> {
        let thread = std::thread::current().id();
        self.queue.run(move |s|s.mutate_if(false,|s|{
            let before=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
            let value=s.owner_menu_finish(thread,ticket,success);
            let after=s.owner_menu.as_ref().map(|m|(m.actor.current().cloned(),m.checked_pending(),m.actor.root_switch_state()));
            let changed=value.as_ref().is_ok_and(|x|*x)||before!=after;
            Ok((value.map(|_|()),changed))
        }))?
    }
    pub(crate) fn menu_busy(&self) -> bool {
        self.run(|s| Ok(s.owner_menu_busy())).unwrap_or(false)
    }
}

#[cfg(test)]
#[path = "ribbon_menu_host_tests.rs"]
mod tests;
