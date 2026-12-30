// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! D1 root Book model. The current root slot is the same existing owner slot.
//! Win64 worker/native entry points require current Drawn and owner proof;
//! exact receipt authority and terminal ACK remain in this Book.
use super::*;
use super::body::{BodyAction,BodyAnchor,BodyGesture,BodyReceipt,BodyTarget};
use serde::Serialize;

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[cfg_attr(any(test,all(windows,target_pointer_width="64")),derive(serde::Deserialize))]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyViewResult{Current,CompletedCurrent,Published,Retired,CleanupPending}
// Internal monotonic delivery provenance is never encoded as owner authority.
// A canceled Terminal/Rejected/Current cannot distinguish a never-delivered
// offer from a genuinely received/claimed receipt from wire phase alone.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum BodyDelivery{Pending,Delivered,Claimed}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct BodyTransaction{
    pub receipt:BodyReceipt,pub phase:Phase,pub effect:Option<Effect>,pub view:Option<BodyViewResult>,pub actual:Option<PairStamp>,
    #[serde(skip)]delivery:BodyDelivery,
    #[serde(skip)]detail_registry:Option<u64>,
}
// Exact wire terminal identity deliberately excludes private delivery.
#[cfg(any(test,all(windows,target_pointer_width="64")))]
#[derive(Clone,Debug,PartialEq,Eq,Serialize,serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyTerminalIdentity{
    #[serde(deserialize_with="named")]pub receipt:BodyReceipt,
    pub phase:super::body::BodyCurrentPhase,pub effect:Effect,pub view:BodyViewResult,
    #[serde(deserialize_with="terminal_actual")]pub actual:Option<PairStamp>,
}
#[cfg(any(test,all(windows,target_pointer_width="64")))]
fn terminal_actual<'de,D:serde::Deserializer<'de>>(d:D)->Result<Option<PairStamp>,D::Error>{
    use serde::Deserialize;Option::<crate::owner_cell_wire::Object<PairStamp>>::deserialize(d).map(|x|x.map(|v|v.0))
}
#[cfg(any(test,all(windows,target_pointer_width="64")))]
impl BodyTerminalIdentity{
    pub(crate) fn definite(&self)->bool{
        self.receipt.valid()&&self.phase==super::body::BodyCurrentPhase::Terminal&&match(self.effect,self.view){
            (Effect::Rejected,BodyViewResult::Current)=>self.actual.is_none(),
            (Effect::Committed|Effect::Rejected,BodyViewResult::CompletedCurrent)=>self.actual==Some(self.receipt.expected)&&
                (self.effect!=Effect::Committed||matches!(&self.receipt.action,BodyAction::Invoke{pressed_cell:None,..})),
            (Effect::Committed,BodyViewResult::Published)=>self.actual.is_some_and(|p|p.valid()&&p.body.successor(self.receipt.expected.body)),
            (Effect::Committed|Effect::Rejected,BodyViewResult::Retired)=>self.actual.is_some_and(|p|p.valid()),
            _=>false,
        }
    }
}
impl BodyTransaction{
    pub(super) fn reject_pre_effect(&mut self){
        debug_assert!(matches!(self.phase,Phase::Offered|Phase::Claimed));
        self.phase=Phase::Terminal;self.effect=Some(Effect::Rejected);self.view=Some(BodyViewResult::Current);self.actual=None;
    }
    #[cfg(test)]
    fn terminal_identity(&self)->Option<BodyTerminalIdentity>{
        if self.phase!=Phase::Terminal{return None}
        Some(BodyTerminalIdentity{receipt:self.receipt.clone(),phase:super::body::BodyCurrentPhase::Terminal,effect:self.effect?,view:self.view?,actual:self.actual})
    }
    #[cfg(any(test,all(windows,target_pointer_width="64")))]
    fn same_terminal_identity(&self,other:&BodyTerminalIdentity)->bool{
        self.receipt==other.receipt&&self.phase==Phase::Terminal&&other.phase==super::body::BodyCurrentPhase::Terminal&&self.effect==Some(other.effect)&&self.view==Some(other.view)&&self.actual==other.actual
    }
    #[cfg(any(test,all(windows,target_pointer_width="64")))]
    fn definite(&self)->bool{
        self.phase==Phase::Terminal&&match(self.effect,self.view){
            (Some(Effect::Rejected),Some(BodyViewResult::Current))=>self.actual.is_none(),
            (Some(Effect::Committed|Effect::Rejected),Some(BodyViewResult::CompletedCurrent))=>self.actual==Some(self.receipt.expected)&&
                (self.effect!=Some(Effect::Committed)||matches!(&self.receipt.action,BodyAction::Invoke{pressed_cell:None,..})),
            (Some(Effect::Committed),Some(BodyViewResult::Published))=>self.actual.is_some_and(|p|p.body.successor(self.receipt.expected.body)),
            (Some(Effect::Committed|Effect::Rejected),Some(BodyViewResult::Retired))=>self.actual.is_some(),
            _=>false,
        }
    }
}
pub(super) fn worst_body_transaction(scope:&Scope,stamp:PairStamp,key:String)->BodyTransaction{
    BodyTransaction{receipt:BodyReceipt{serial:u64::MAX,scope:scope.clone(),expected:stamp,
        action:BodyAction::Invoke{command:key.clone(),target:BodyTarget::Cell{row:key.clone(),column:key.clone()},gesture:BodyGesture::Primary,anchor:BodyAnchor::Icon,pressed_cell:Some(BodyTarget::Cell{row:key.clone(),column:key})}},
        phase:Phase::CleanupPending,effect:Some(Effect::Indeterminate),view:Some(BodyViewResult::CleanupPending),actual:Some(stamp),delivery:BodyDelivery::Claimed,detail_registry:None}
}
#[cfg(any(test,all(windows,target_pointer_width="64")))]
impl Book{
    pub(crate) fn check_body_current_spec(&self,scope:&Scope,stamp:PairStamp,spec:&Arc<Spec>,view:&crate::owner_cell::View)->Result<(),Code>{
        let e=self.entry(scope)?;let retained=e.pair.as_ref().ok_or(STALE)?;
        let render=spec.owner_header.as_ref().ok_or(STALE)?;let prior=retained.spec.owner_header.as_ref().ok_or(STALE)?;
        // The full Spec Arc can COW for native geometry/focus. Only the
        // canonical HeaderRender Arc is stable for the same source pair.
        if e.retired||e.source_uncertain||retained.stamp()!=stamp||render.scope!=*scope||render.pair!=stamp||
            !Arc::ptr_eq(render,prior)||spec.owner_version!=Some(stamp.body.version)||BodyStamp::from(view.stamp)!=stamp.body||
            spec.owner_cell.as_deref()!=Some(view)||retained.body_profile().is_none(){return Err(STALE)}
        let observed=Pair{header:render.header.clone(),body:stamp.body,spec:spec.clone()};observed.validate()?;
        if !observed.same_content(retained)?{return Err(STALE)}Ok(())
    }
    pub(crate) fn check_body_retire_projection(&self,r:&BodyReceipt,spec:&Arc<Spec>)->Result<bool,Code>{
        let e=self.entry(&r.scope)?;let retained=e.pair.as_ref().ok_or(STALE)?;
        let t=e.transaction.as_ref().and_then(RootTransaction::body).filter(|t|t.receipt==*r).ok_or(STALE)?;
        let stamp=t.actual.unwrap_or(r.expected);if retained.stamp()!=stamp{return Err(STALE)}
        let Some(render)=spec.owner_header.as_ref()else{return Ok(false)};
        let prior=retained.spec.owner_header.as_ref().ok_or(STALE)?;
        if render.scope!=r.scope||render.pair!=stamp||!Arc::ptr_eq(render,prior){return Err(STALE)}Ok(true)
    }
    pub(crate) fn check_body_offer_native(&self,r:&BodyReceipt,current:NativeLease,doc:u64)->Result<(),Code>{
        self.check_bound_native(&r.scope,Some(current),doc)?;let e=self.entry(&r.scope)?;let o=e.offer.as_ref().ok_or(STALE)?;
        if !current.interactive||o.drawn.lease!=current||e.native!=Some(o.drawn)||e.transaction.as_ref().and_then(RootTransaction::body).is_none_or(|t|t.receipt!=*r||t.detail_registry!=self.detail_registry){return Err(STALE)}Ok(())
    }
    pub(crate) fn body_transaction(&self,r:&BodyReceipt)->Option<&BodyTransaction>{
        let e=self.entry(&r.scope).ok()?;
        e.transaction.as_ref().and_then(RootTransaction::body).filter(|t|t.receipt==*r).or_else(||e.body_acknowledged.as_ref().filter(|t|t.receipt==*r))
    }
    fn exact_body_mut<'a>(e:&'a mut Entry,r:&BodyReceipt)->Result<&'a mut BodyTransaction,Code>{e.transaction.as_mut().and_then(RootTransaction::body_mut).filter(|t|t.receipt==*r).ok_or(STALE)}
    #[cfg(test)]pub(crate) fn offer_body(&mut self,scope:&Scope,w:Drawn,action:BodyAction,at:Instant)->Result<BodyReceipt,Code>{
        self.offer_body_native(scope,w,action,at,false,None)
    }
    pub(crate) fn body_holds_detail(&self)->bool{
        self.root.as_ref().is_some_and(|e|e.transaction.as_ref().and_then(RootTransaction::body).is_some()&&e.held())
    }
    pub(crate) fn offer_body_native(&mut self,scope:&Scope,w:Drawn,action:BodyAction,at:Instant,pointer_release:bool,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<BodyReceipt,Code>{
        // Exact measured pointer Primary/Double; copy is keyboard-only.
        if pointer_release&&!matches!(&action,BodyAction::Select{..}|BodyAction::Press{..}|BodyAction::Invoke{gesture:BodyGesture::Primary|BodyGesture::Double,..}){return Err(UNSUPPORTED)}
        let registry=self.detail_registry;
        let idle_ok=match (registry,idle_detail){(None,None)=>true,(Some(id),Some(p))=>p.matches(self,scope,w.pair,id),_=>false};
        let e=self.entry(scope)?;
        if e.resize_capture.is_some()||!idle_ok||e.unacknowledged()!=0||e.held()||e.facet.debt()||e.facet.has_page()||e.facet.mutation_held()||
            e.paged.debt()||e.paged.active()||e.paged.mutation_held(){return Err(BUSY)}
        if !e.ready()||e.native!=Some(w)||!scope.instance.path.is_empty(){return Err(STALE)}
        let p=e.pair.as_ref().ok_or(STALE)?;p.body_profile().ok_or(UNSUPPORTED)?.validate_action(&action,&p.spec.columns,&p.spec.rows)?;
        let n=self.next()?;let r=BodyReceipt{serial:n,scope:scope.clone(),expected:w.pair,action};if !r.valid(){return Err(INVALID_SCHEMA)}
        let finite_tx=if e.finite_context(){
            let tx=r.clone();
            let root=e.finite_outside(true)?.saturating_add(e.paged.retained_memory());
            let next=std::mem::size_of::<RootTransaction>().saturating_add(paged::body_receipt_heap(&tx));
            // Actual current offered receipt, prebuilt transaction and later
            // terminal ACK clone. The prior acknowledged body stays charged.
            let successor=paged::finite_header_same_bound(&p.header)?;
            let retained=root.saturating_add(next);
            paged::finite_budget(retained.saturating_add(paged::body_receipt_memory(&r)).saturating_add(next))?;
            paged::finite_budget(retained.saturating_add(successor.saturating_mul(2)).saturating_add(paged::body_receipt_memory(&r))
                .saturating_add(next).saturating_add(next))?;
            paged::finite_budget(retained.saturating_add(successor.saturating_mul(3)).saturating_add(next))?;Some(tx)
        }else{None};
        let e=self.root.as_mut().ok_or(STALE)?;
        // Zero-unack admission means any previous current transaction is a
        // positively acknowledged terminal. Keep its separate tombstone
        // until the next genuine explicit Claim, including lost ACK reply.
        if let Some(t)=e.transaction.take(){debug_assert_eq!(t.phase(),Phase::Terminal);debug_assert!(e.current_ack)}
        e.scalar_focus_intent=None;e.current_ack=false;e.transaction=Some(RootTransaction::Body(BodyTransaction{receipt:finite_tx.unwrap_or_else(||r.clone()),phase:Phase::Offered,effect:None,view:None,actual:None,delivery:BodyDelivery::Pending,detail_registry:registry}));
        e.offer=Some(NativeOffer{drawn:w,at,release_available:pointer_release});self.serial=n;Ok(r)
    }
    fn admit_body(&self,r:&BodyReceipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        let e=self.entry(&r.scope)?;let t=e.transaction.as_ref().and_then(RootTransaction::body).filter(|t|t.receipt==*r).ok_or(STALE)?;
        let o=e.offer.as_ref().ok_or(STALE)?;let p=e.pair.as_ref().ok_or(STALE)?;
        if t.detail_registry!=self.detail_registry||!matches!(t.phase,Phase::Offered|Phase::Claimed)||e.retired||e.source_uncertain||e.native!=Some(o.drawn)||!o.drawn.lease.interactive||o.drawn.lease.thread!=thread||p.stamp()!=r.expected||
            (t.phase==Phase::Offered&&now.checked_duration_since(o.at).is_none_or(|d|d>OFFER_AGE)){return Err(STALE)}
        p.body_profile().ok_or(UNSUPPORTED)?.validate_action(&r.action,&p.spec.columns,&p.spec.rows)
    }
    /// Exact transport boundary: only the future actual callback dispatcher
    /// after positive availability/encoding and the final exact offer may
    /// arm Delivered immediately before invoking that callback. No synthetic
    /// caller/wire operation may assert delivery.
    pub(crate) fn note_body_delivery(&mut self,r:&BodyReceipt,now:Instant)->Result<(),Code>{
        let e=self.entry(&r.scope)?;let o=e.offer.as_ref().ok_or(STALE)?;
        if e.transaction.as_ref().and_then(RootTransaction::body).is_none_or(|t|t.detail_registry!=self.detail_registry)||e.retired||e.source_uncertain||e.native!=Some(o.drawn)||!o.drawn.lease.interactive||
            now.checked_duration_since(o.at).is_none_or(|age|age>OFFER_AGE){return Err(STALE)}
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.phase!=Phase::Offered||t.delivery!=BodyDelivery::Pending{return Err(STALE)}
        t.delivery=BodyDelivery::Delivered;Ok(())
    }
    pub(crate) fn claim_body(&mut self,r:&BodyReceipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        self.admit_body(r,thread,now)?;let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.phase!=Phase::Offered||t.delivery!=BodyDelivery::Delivered{return Err(STALE)}t.phase=Phase::Claimed;t.delivery=BodyDelivery::Claimed;e.body_acknowledged=None;e.acknowledged=None;Ok(())
    }
    pub(crate) fn begin_body(&mut self,r:&BodyReceipt,thread:ThreadId,now:Instant,native_callback_active:bool)->Result<(),Code>{
        if native_callback_active{return Err(BUSY)}self.admit_body(r,thread,now)?;
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.phase!=Phase::Claimed||t.delivery!=BodyDelivery::Claimed{return Err(STALE)}t.phase=Phase::Executing;e.offer=None;e.native=None;Ok(())
    }
    pub(crate) fn decline_body(&mut self,r:&BodyReceipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if !matches!(t.phase,Phase::Offered|Phase::Claimed){return Err(STALE)}t.reject_pre_effect();e.offer=None;Ok(())
    }
    /// Transport positively never delivered this exact Offered/canceled body
    /// receipt. Do not overwrite the prior delivered ACK tombstone and do
    /// not treat a claimed/executing/committed result as undelivered.
    pub(crate) fn reject_body_undelivered(&mut self,r:&BodyReceipt)->Result<(),Code>{
        let t=self.entry(&r.scope)?.transaction.as_ref().and_then(RootTransaction::body).filter(|t|t.receipt==*r).ok_or(STALE)?;
        // Positive pre-callback failure is only authority for a receipt whose
        // internal origin never reached the actual callback or Claim, even
        // if a native edge/expiry already made the wire terminal identical.
        if t.delivery!=BodyDelivery::Pending{return Err(STALE)}
        if t.phase==Phase::Offered{self.decline_body(r)?;}
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.delivery!=BodyDelivery::Pending||!t.definite()||t.effect!=Some(Effect::Rejected)||t.view!=Some(BodyViewResult::Current){return Err(STALE)}e.current_ack=true;e.native=None;Ok(())
    }
    /// Exact owner-mark seam. Full provider call and actual completion are
    /// future worker/portable proof, not inferred from unchanged rows here.
    pub(crate) fn mark_body_effect(&mut self,r:&BodyReceipt,effect:Effect)->Result<(),Code>{
        if effect==Effect::Unchanged{return Err(UNSUPPORTED)}
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.phase!=Phase::Executing{return Err(STALE)}
        if let Some(old)=t.effect{if old!=effect{return Err(STALE)}}else{t.effect=Some(effect)}Ok(())
    }
    fn exact_body_live(&self,r:&BodyReceipt,current:Option<NativeLease>,document_generation:u64)->Result<(&Entry,&Pair,&BodyTransaction),Code>{
        self.check_bound_native(&r.scope,current,document_generation)?;
        let e=self.entry(&r.scope)?;let p=e.pair.as_ref().ok_or(STALE)?;
        let t=e.transaction.as_ref().and_then(RootTransaction::body).filter(|t|t.receipt==*r).ok_or(STALE)?;
        if t.phase!=Phase::Executing||e.source_uncertain||e.retired||p.stamp()!=r.expected{return Err(STALE)}
        Ok((e,p,t))
    }
    /// Input is a fully detached candidate normalized by the exact existing
    /// pair machinery (future worker). An unchanged body never supplies an
    /// effect; marked exact current invocation is required, with full header,
    /// rows, presentation, selection/profile and same source/body stamps.
    pub(crate) fn complete_body_current(&mut self,r:&BodyReceipt,evidence:&Pair,effect:body::BodyCurrentEffect,current:Option<NativeLease>,doc:u64)->Result<body::CompletedBodyCurrent,Code>{
        let (_,p,t)=self.exact_body_live(r,current,doc)?;
        let marked=match effect{body::BodyCurrentEffect::Committed=>Effect::Committed,body::BodyCurrentEffect::Rejected=>Effect::Rejected};
        if t.effect!=Some(marked)||evidence.stamp()!=p.stamp()||evidence.spec.owner_header.as_ref().is_none_or(|v|v.scope!=r.scope){return Err(STALE)}
        evidence.validate()?;if !evidence.same_content(p)?{return Err(STALE)}
        p.body_profile().ok_or(UNSUPPORTED)?.permits_current(&r.action,effect,&p.spec.columns,&p.spec.rows)?;
        let completed=body::CompletedBodyCurrent{receipt:r.clone(),phase:body::BodyCurrentPhase::Terminal,effect,view:body::BodyCurrentView::CompletedCurrent,actual:p.stamp()};
        if !completed.valid_shape(){return Err(STALE)}
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;t.phase=Phase::Terminal;t.view=Some(BodyViewResult::CompletedCurrent);t.actual=Some(completed.actual);e.native=None;Ok(completed)
    }
    /// Only actual selection change may publish a successor in D1. Full
    /// unchanged content outside declared selection; no policy, row data,
    /// header filter/order mutation as a side effect of a body command.
    pub(crate) fn prepare_body_pair(&mut self,r:&BodyReceipt,pair:Pair,current:Option<NativeLease>,doc:u64)->Result<Prepared<'_>,Code>{
        let (e,old,t)=self.exact_body_live(r,current,doc)?;
        if t.effect!=Some(Effect::Committed)||!pair.body.successor(old.body)||pair.spec.owner_header.as_ref().is_none_or(|v|v.scope!=r.scope){return Err(STALE)}
        pair.validate()?;if !pair.same_body_content(old)?{return Err(STALE)}
        let a=old.body_profile().ok_or(UNSUPPORTED)?;let b=pair.body_profile().ok_or(STALE)?;
        if a.policy_epoch!=b.policy_epoch||a.commands!=b.commands||a.bindings!=b.bindings{return Err(STALE)}
        a.matches_selection_commit(&r.action,b,&old.spec.columns,&old.spec.rows)?;
        reserve_read(&pair,e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt.facet_witness.is_some()))?;
        let mut t=t.clone();t.phase=Phase::Published;t.actual=Some(pair.stamp());
        if e.finite_context()||pair.has_finite(){
            e.finite_pair_transition(&pair,paged::body_receipt_memory(r),
                std::mem::size_of::<RootTransaction>().saturating_add(paged::body_receipt_heap(&t.receipt)))?;
        }
        let n=self.serial;let e=self.root.as_mut().ok_or(STALE)?;
        Ok(Prepared{entry:e,serial:&mut self.serial,next_serial:n,pair,record:CommitRecord::Body(t)})
    }
    pub(crate) fn adopt_body(&mut self,r:&BodyReceipt,actual:PairStamp,current:Option<NativeLease>,doc:u64)->Result<(),Code>{
        self.check_bound_native(&r.scope,current,doc)?;let e=self.entry_mut(&r.scope)?;
        if e.pair.as_ref().map(Pair::stamp)!=Some(actual)||e.source_uncertain||e.retired{return Err(STALE)}
        let t=Self::exact_body_mut(e,r)?;if t.phase!=Phase::Published||t.actual!=Some(actual){return Err(STALE)}t.phase=Phase::Adopted;Ok(())
    }
    pub(crate) fn finish_body_published(&mut self,r:&BodyReceipt,current:Option<NativeLease>,doc:u64)->Result<(),Code>{
        self.check_bound_native(&r.scope,current,doc)?;let e=self.entry_mut(&r.scope)?;
        if e.retired||e.source_uncertain{return Err(STALE)}let actual=e.pair.as_ref().map(Pair::stamp);let t=Self::exact_body_mut(e,r)?;
        if t.phase!=Phase::Adopted||t.effect!=Some(Effect::Committed)||t.actual!=actual{return Err(STALE)}
        t.phase=Phase::Terminal;t.view=Some(BodyViewResult::Published);e.native=None;Ok(())
    }
    /// Exact known terminal observation/ACK. Old body tombstone survives an
    /// intervening unclaimed cancellation; a later explicit Claim retires it.
    #[cfg(test)]pub(crate) fn ack_body(&mut self,observed:&BodyTransaction)->Result<(),Code>{
        self.ack_body_identity(&observed.terminal_identity().ok_or(STALE)?)
    }
    pub(crate) fn ack_body_identity(&mut self,observed:&BodyTerminalIdentity)->Result<(),Code>{
        if !observed.definite(){return Err(STALE)}
        let e=self.entry_mut(&observed.receipt.scope)?;
        if e.body_acknowledged.as_ref().is_some_and(|t|t.same_terminal_identity(observed)&&t.definite()){return Ok(())}
        let t=Self::exact_body_mut(e,&observed.receipt)?;
        if t.delivery==BodyDelivery::Pending||!t.same_terminal_identity(observed)||!t.definite(){return Err(STALE)}
        let t=t.clone();e.current_ack=true;e.body_acknowledged=Some(t);e.native=None;Ok(())
    }
    /// Sticky readback/post-effect failure. A failed complete/publish attempt
    /// itself leaves the Book untouched; the actual owner coordinator must
    /// explicitly hold this exact receipt instead of retrying a source call.
    /// No late normal completion/publication/adoption or effect remapping
    /// after this transition; only exact retirement/known terminal ACK.
    pub(crate) fn hold_body_cleanup(&mut self,r:&BodyReceipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_body_mut(e,r)?;
        if t.phase==Phase::CleanupPending{return Ok(())}
        if !matches!(t.phase,Phase::Executing|Phase::Published|Phase::Adopted){return Err(STALE)}
        if t.effect.is_none(){t.effect=Some(Effect::Indeterminate)}
        t.phase=Phase::CleanupPending;t.view=Some(BodyViewResult::CleanupPending);e.native=None;e.offer=None;Ok(())
    }
    pub(crate) fn retire_body(&mut self,r:&BodyReceipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let actual=e.pair.as_ref().map(Pair::stamp);let t=Self::exact_body_mut(e,r)?;
        if t.phase==Phase::Terminal{return Err(STALE)}
        if t.effect.is_none(){t.effect=Some(if matches!(t.phase,Phase::Offered|Phase::Claimed){Effect::Rejected}else{Effect::Indeterminate})}
        let uncertain=t.effect==Some(Effect::Indeterminate);t.phase=Phase::Terminal;t.view=Some(BodyViewResult::Retired);t.actual=actual;
        if uncertain{e.source_uncertain=true}e.native=None;e.offer=None;e.scalar_focus_intent=None;e.retired=true;Ok(())
    }
}

#[cfg(test)]
#[path="owner_header_body_actor_tests.rs"]mod tests;
