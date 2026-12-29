// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! D1 Win64 State/worker/callback seam. Actual native routes require measured
//! Drawn, exact owner scope and one callback. Synthetic witness and custom
//! encoding helpers are confined to tests.
use super::*;
use crate::owner_header::{PairStamp,Effect,body::{BodyAction,BodyReceipt,CompleteBodyCurrent,CompletedBodyCurrent},body_actor::{BodyTransaction,BodyTerminalIdentity}};
use crate::owner_header_worker::{self,D1PairRequest};

pub(crate) enum BodyWorkerRequest{
    Get(BodyReceipt),Pair(D1PairRequest),Claim(BodyReceipt),Begin(BodyReceipt),Decline(BodyReceipt),Mark(BodyReceipt,Effect),
    Complete(CompleteBodyCurrent),Adopt(BodyReceipt,PairStamp),Finish(BodyReceipt),HoldCleanup(BodyReceipt),Retire(BodyReceipt),#[cfg(test)]Ack(BodyTransaction),AckIdentity(BodyTerminalIdentity),
}
pub(crate) enum BodyWorkerReply{Status,Transaction(Option<BodyTransaction>),Current(CompletedBodyCurrent)}
impl BodyWorkerRequest{
    pub(crate) fn read_only(&self)->bool{matches!(self,Self::Get(_))}
    fn scope(&self)->&Scope{match self{
        Self::Get(r)|Self::Claim(r)|Self::Begin(r)|Self::Decline(r)|Self::Mark(r,_)|Self::Adopt(r,_)|Self::Finish(r)|Self::HoldCleanup(r)|Self::Retire(r)=>&r.scope,
        Self::Pair(r)=>r.scope(),Self::Complete(r)=>&r.receipt.scope,#[cfg(test)]Self::Ack(t)=>&t.receipt.scope,Self::AckIdentity(t)=>&t.receipt.scope,
    }}
}
impl State{
    fn d1_live_pair(&mut self,scope:&Scope,expected:PairStamp)->Result<NativeLease,Code>{
        let name=&scope.instance.root;let live=self.header_live_lease(name)?;
        self.owner_headers.check_bound_native(scope,Some(live),self.stamp.epoch)?;
        let view=self.owner_cells.view(name)?;if !self.owner_cells.header_only(name)||!self.owner_cells.window_source_certain(name){return Err(STALE)}
        let spec=self.cell_spec(name)?;self.owner_headers.check_body_current_spec(scope,expected,&spec,&view)?;Ok(live)
    }
    fn d1_offer(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,action:BodyAction,arrival:Instant,pointer_release:bool)->Result<BodyReceipt,Code>{
        self.header_native_offer_proof(scope,origin,w)?;
        if self.d1_live_pair(scope,w.pair)?!=w.lease{return Err(STALE)}
        self.detail_body_preflight(scope,w.pair)?;
        let permit=match self.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&self.owner_headers,scope,w.pair)?),None=>None};
        self.owner_headers.offer_body_native(scope,w,action,arrival,pointer_release,permit)
    }
    fn d1_note_delivery(&mut self,r:&BodyReceipt,origin:ViewStamp,w:Drawn)->Result<(),Code>{
        // Final actual source/native proof immediately before invoking the
        // already prepared callback; an intervening meaningful edge denies.
        self.header_native_offer_proof(&r.scope,origin,w)?;
        let live=self.d1_live_pair(&r.scope,r.expected)?;
        if live!=w.lease||w.pair!=r.expected{return Err(STALE)}
        self.owner_headers.check_body_offer_native(r,live,self.stamp.epoch)?;
        self.owner_headers.note_body_delivery(r,Instant::now())
    }
    pub(super) fn d1_worker_request(&mut self,r:BodyWorkerRequest,thread:ThreadId,callback:bool,now:Instant)->Result<(BodyWorkerReply,bool),Code>{
        use BodyWorkerRequest as Q;use BodyWorkerReply as R;
        // Same owner-thread policy as existing integrated root wire. Actual
        // query-only Get is read-only; every possible mutation, including
        // terminal ACK and post-modal mark, requires the registered thread.
        if !matches!(&r,Q::Get(_)){
            if callback||self.detail_lane_busy(){return Err(BUSY)}
            self.owner_headers.check_thread(r.scope(),thread)?;
        }
        match r{
            Q::Get(receipt)=>{if !receipt.valid(){return Err(crate::INVALID_SCHEMA)}Ok((R::Transaction(self.owner_headers.body_transaction(&receipt).cloned()),false))},
            Q::Pair(request)=>{
                self.header_other_idle()?;
                if let owner_header_worker::D1PairRequest::Refresh{scope,expected,header,..}=&request{self.width_refresh_preflight(scope,*expected,header,thread)?;}
                let name=request.scope().instance.root.clone();
                self.header_live_lease(&name)?;
                let node=self.tree.as_mut().and_then(|t|t.find(&name,false)).ok_or(UNKNOWN_CONTROL)?;
                owner_header_worker::commit_d1(&mut self.owner_cells,&mut self.owner_headers,node,self.stamp.epoch,request)?;
                self.invalidate_geometry();Ok((R::Status,true))
            }
            Q::Claim(receipt)=>{
                self.header_other_idle()?;let live=self.d1_live_pair(&receipt.scope,receipt.expected)?;
                self.owner_headers.check_body_offer_native(&receipt,live,self.stamp.epoch)?;
                self.owner_headers.claim_body(&receipt,thread,now)?;Ok((R::Status,false))
            }
            Q::Begin(receipt)=>{
                self.header_other_idle()?;let live=self.d1_live_pair(&receipt.scope,receipt.expected)?;
                self.owner_headers.check_body_offer_native(&receipt,live,self.stamp.epoch)?;
                self.owner_headers.begin_body(&receipt,thread,now,callback)?;Ok((R::Status,false))
            }
            Q::Decline(receipt)=>{self.owner_headers.decline_body(&receipt)?;Ok((R::Status,false))},
            Q::Mark(receipt,effect)=>{self.owner_headers.mark_body_effect(&receipt,effect)?;Ok((R::Status,false))},
            Q::Complete(request)=>{
                self.header_other_idle()?;let name=request.receipt.scope.instance.root.clone();self.header_live_lease(&name)?;
                let node=self.tree.as_mut().and_then(|t|t.find(&name,false)).ok_or(UNKNOWN_CONTROL)?;
                let actual=owner_header_worker::complete_d1_current(&self.owner_cells,&mut self.owner_headers,node,self.stamp.epoch,request)?;
                Ok((R::Current(actual),false))
            }
            Q::Adopt(receipt,actual)=>{let live=self.d1_live_pair(&receipt.scope,actual)?;self.owner_headers.adopt_body(&receipt,actual,Some(live),self.stamp.epoch)?;Ok((R::Status,false))},
            Q::Finish(receipt)=>{
                let actual=self.owner_headers.body_transaction(&receipt).and_then(|t|t.actual).ok_or(STALE)?;
                let live=self.d1_live_pair(&receipt.scope,actual)?;self.owner_headers.finish_body_published(&receipt,Some(live),self.stamp.epoch)?;Ok((R::Status,false))
            }
            Q::HoldCleanup(receipt)=>{self.owner_headers.hold_body_cleanup(&receipt)?;Ok((R::Status,false))},
            Q::Retire(receipt)=>{
                let scope=receipt.scope.clone();
                let node=self.tree.as_mut().and_then(|t|t.find(&scope.instance.root,false));
                let next=if let Some(nav)=node.as_ref().and_then(|n|n.data_nav.as_ref()){
                    if self.owner_headers.check_body_retire_projection(&receipt,&nav.0)?{
                        let mut next=nav.clone();std::sync::Arc::make_mut(&mut next.0).owner_header=None;Some(next)
                    }else{None}
                }else{None};
                self.owner_headers.retire_body(&receipt)?;
                if let (Some(node),Some(next))=(node,next){node.data_nav=Some(next);self.invalidate_geometry();Ok((R::Status,true))}else{Ok((R::Status,false))}
            }
            #[cfg(test)]Q::Ack(terminal)=>{
                let before=self.owner_headers.held();self.owner_headers.ack_body(&terminal)?;
                Ok((R::Status,before&&!self.owner_headers.held())) // fresh actual Drawn necessary after exact positive ACK
            }
            Q::AckIdentity(terminal)=>{
                let before=self.owner_headers.held();self.owner_headers.ack_body_identity(&terminal)?;
                Ok((R::Status,before&&!self.owner_headers.held()))
            }
        }
    }
}
#[cfg(test)]impl RuneHost{
    // Test oracle only: ordinary raw public read remains denied on a managed root.
    pub(crate) fn d1_raw_view_for_test(&self)->Result<crate::owner_cell::View,Code>{self.run(|s|s.owner_cells.view("Grid"))}
    pub(crate) fn d1_exchange_for_test(&self,r:BodyWorkerRequest)->Result<BodyWorkerReply,Code>{
        let thread=std::thread::current().id();let callback=super::super::in_callback();let now=Instant::now();let queue=self.queue.clone();
        self.run(move|s|{let result=s.mutate_if(false,|s|s.d1_worker_request(r,thread,callback,now));
            queue.owner_header_possible.store(!s.headers_can_detach(),Ordering::Release);result})
    }
}
impl super::super::GuiClient{
    /// Same already-reserved root event kind, distinct typed body receipt
    /// discriminator. Existing Pascal/public root parser not activated;
    /// test callback only. D1p supplies real exact hit/focus/ink witness.
    #[cfg(test)]pub(crate) fn deliver_body_offer_for_test(&self,scope:Scope,origin:ViewStamp,w:Drawn,action:BodyAction,arrival:Instant,
        encode:impl FnOnce(&BodyReceipt)->Result<String,Code>)->Result<BodyReceipt,Code>{
        self.deliver_body_offer(scope,origin,w,action,arrival,false,encode)
    }
    pub(crate) fn deliver_body_pointer(&self,scope:Scope,origin:ViewStamp,w:Drawn,action:BodyAction,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let r=self.deliver_body_offer(scope,origin,w,action,arrival,true,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))?;
        Ok(crate::owner_header::HeaderReleasePermit::delivered_body(&r,w))
    }
    /// Deferred first-selection and focused keyboard copy: no pointer
    /// continuation. Exact native gesture was spent by shared local route.
    pub(crate) fn deliver_body_action(&self,scope:Scope,origin:ViewStamp,w:Drawn,action:BodyAction,arrival:Instant)->Result<BodyReceipt,Code>{
        self.deliver_body_offer(scope,origin,w,action,arrival,false,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))
    }
    fn deliver_body_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,action:BodyAction,arrival:Instant,pointer_release:bool,
        encode:impl FnOnce(&BodyReceipt)->Result<String,Code>)->Result<BodyReceipt,Code>{
        // Actual outer caller must own the native lease. The worker alone
        // cannot tell on which thread this Rc endpoint was constructed.
        if std::thread::current().id()!=w.lease.thread{return Err(STALE)}
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();let r=e.queue.run(move|s|s.d1_offer(&scope,origin,w,action,arrival,pointer_release))?;
        // All transport errors before actual callback delivery are positive:
        // prepare exactly the CStrings/callback first, not a false ACK after
        // a genuinely delivered/claimed canceled root receipt.
        let prepared=match encode(&r).and_then(|payload|e.events.prepare(&name,"table_header_offer",&payload)){
            Ok(v)=>v,Err(code)=>{let rr=r.clone();e.queue.run(move|s|s.mutate_if(false,|s|s.owner_headers.reject_body_undelivered(&rr).map(|_|((),true))))?;return Err(code)}
        };
        let offered=r.clone();
        if let Err(code)=e.queue.run(move|s|s.d1_note_delivery(&offered,origin,w)){
            let rr=r.clone();e.queue.run(move|s|s.mutate_if(false,|s|s.owner_headers.reject_body_undelivered(&rr).map(|_|((),true))))?;return Err(code)
        }
        // No fallible encoding or callback lookup after positive delivery
        // marking; actual callback in the correct outer owner thread.
        prepared.fire();Ok(r)
    }
}
