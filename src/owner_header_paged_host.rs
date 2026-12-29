// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Held actual worker and posted owner read route. No public tagged activation
//! or second source writer. Owner callback receives the exact reserved token;
//! actual provider work/return is performed by the portable posted controller.
use super::{RuneHost,State};
use crate::{Code,BUSY,STALE,UNSUPPORTED,INVALID_SCHEMA};
use crate::owner_header::{Scope,Drawn,facet_paged_model::wire as paged};
use std::thread::ThreadId;
impl State{
    pub(super) fn paged_owner_request(&mut self,r:paged::Request,thread:ThreadId,callback:bool)->Result<(Option<Vec<u8>>,bool),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        // Paired owner protocol uses exact owner thread outside callback for
        // all reads/writes. State/Page may read retired cleanup without a
        // current live native lease; actual positive mutations cannot.
        if callback{return Err(BUSY)}
        let scope=r.scope().clone();self.owner_headers.check_thread(&scope,thread)?;
        if !r.read_only(){
            if r.requires_current(){
                self.header_other_idle()?;let lease=self.header_live_lease(&scope.instance.root)?;
                if lease.thread!=thread||!lease.interactive{return Err(STALE)}
                self.owner_headers.check_bound_native(&scope,Some(lease),self.stamp.epoch)?;
            }
        }
        #[cfg(all(windows,target_pointer_width="64"))]
        let permit=if r.requires_current(){
            let pair=self.owner_headers.paged_parent_pair(&scope)?;
            self.detail_body_preflight(&scope,pair)?;
            match self.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&self.owner_headers,&scope,pair)?),None=>None}
        }else{None};
        #[cfg(not(all(windows,target_pointer_width="64")))]let permit=None;
        self.owner_headers.paged_request(r,permit)
    }
}
impl RuneHost{
    pub(super) fn paged_wire_request(&self,request:paged::Request)->Result<crate::owner_header_wire::ResultWire,Code>{
        let thread=std::thread::current().id();let callback=super::in_callback();
        self.run(move|s|s.mutate_if(false,|s|s.paged_owner_request(request,thread,callback))).map(|r|
            match r{Some(bytes)=>crate::owner_header_wire::ResultWire::Read(bytes),None=>crate::owner_header_wire::ResultWire::Status})
    }

}
#[cfg(windows)]
impl super::GuiClient{
    fn deliver_paged_token(&self,scope:Scope,token:paged::TokenWire)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        let payload=serde_json::to_string(&token).map_err(|_|INVALID_SCHEMA);
        let delivery=payload.and_then(|payload|e.events.emit(&scope.instance.root,"table_paged_filter_choices_load",&payload));
        if let Err(code)=delivery{
            // EventTarget encode/emit errors occur before foreign callback;
            // unlike a timeout or uncertain owner return, safely discard.
            e.queue.run(move|s|s.mutate(false,|s|s.owner_headers.paged_known_undelivered(&scope,&token)))?;return Err(code)
        }
        // Actual returned EventTarget synchronous callback is only delivery.
        // Provider work occurs separately in owner posted Pump. Begin inside
        // callback is BUSY. Failure to mark delivery never pretends undelivered.
        e.queue.run(move|s|s.mutate(false,|s|s.owner_headers.paged_mark_delivered(&scope,&token)))
    }
    #[cfg(test)]pub(crate) fn owner_paged_open(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,column:String)->Result<(),Code>{
        self.owner_paged_open_ui(scope,origin,w,column)?.1
    }
    /// Exact session returned once the actual worker minted it, even if
    /// foreign delivery status is adverse. UI may retire only this id.
    pub(crate) fn owner_paged_open_ui(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,column:String)->Result<(u64,Result<(),Code>),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let sc=scope.clone();let token=e.queue.run(move|s|s.mutate(false,|s|{
            s.header_native_offer_proof(&sc,origin,w)?;
            #[cfg(target_pointer_width="64")]s.detail_body_preflight(&sc,w.pair)?;
            #[cfg(target_pointer_width="64")]let permit=match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&sc,w.pair)?),None=>None};
            #[cfg(not(target_pointer_width="64"))]let permit=None;
            s.owner_headers.paged_open(&sc,w,&column,permit)
        }))?;
        let session=token.session();Ok((session,self.deliver_paged_token(scope,token)))
    }
    pub(crate) fn owner_paged_query(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,session:u64,revision:u64,q:paged::PagedQuery)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let sc=scope.clone();let token=e.queue.run(move|s|s.mutate(false,|s|{
            s.header_native_offer_proof(&sc,origin,w)?;
            #[cfg(target_pointer_width="64")]s.detail_body_preflight(&sc,w.pair)?;
            #[cfg(target_pointer_width="64")]let permit=match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&sc,w.pair)?),None=>None};
            #[cfg(not(target_pointer_width="64"))]let permit=None;
            s.owner_headers.paged_query(&sc,w,session,revision,q,permit)
        }))?;
        if let Some(t)=token{self.deliver_paged_token(scope,t)?}Ok(())
    }
    pub(crate) fn owner_paged_toggle(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,session:u64,g:paged::PagedGesture)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        e.queue.run(move|s|s.mutate(false,|s|{s.header_native_offer_proof(&scope,origin,w)?;
            #[cfg(target_pointer_width="64")]s.detail_body_preflight(&scope,w.pair)?;
            #[cfg(target_pointer_width="64")]let permit=match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&scope,w.pair)?),None=>None};
            #[cfg(not(target_pointer_width="64"))]let permit=None;
            s.owner_headers.paged_toggle(&scope,w,session,g,permit)}))
    }
    #[cfg(test)]
    pub(crate) fn owner_paged_action(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,session:u64,revision:u64,intent:paged::WitnessIntent,at:std::time::Instant,pointer:bool)->Result<Option<crate::owner_header::HeaderReleasePermit>,Code>{
        self.owner_paged_submit(scope,origin,w,session,revision,intent,at,pointer).map(|(_,release)|release)
    }
    pub(crate) fn owner_paged_submit(&self,scope:Scope,origin:super::ViewStamp,w:Drawn,session:u64,revision:u64,intent:paged::WitnessIntent,at:std::time::Instant,pointer:bool)
        ->Result<(crate::owner_header::PagedSubmitPermit,Option<crate::owner_header::HeaderReleasePermit>),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();
        let r=e.queue.run(move|s|{
            s.header_native_offer_proof(&scope,origin,w)?;
            #[cfg(target_pointer_width="64")]s.detail_body_preflight(&scope,w.pair)?;
            #[cfg(target_pointer_width="64")]let permit=match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&scope,w.pair)?),None=>None};
            #[cfg(not(target_pointer_width="64"))]let permit=None;
            s.owner_headers.offer_paged_action(&scope,w,session,revision,intent,at,pointer,permit)
        })?;
        let delivery=serde_json::to_string(&r).map_err(|_|INVALID_SCHEMA).and_then(|payload|e.events.emit(&name,"table_header_offer",&payload));
        if let Err(code)=delivery{
            e.queue.run(move|s|s.mutate_if(false,|s|s.owner_headers.reject_undelivered(&r).map(|changed|((),changed))))?;
            return Err(code)
        }
        Ok((crate::owner_header::PagedSubmitPermit::delivered(&r,w),pointer.then(||crate::owner_header::HeaderReleasePermit::delivered(&r,w))))
    }
    pub(crate) fn owner_paged_submit_current(&self,p:crate::owner_header::PagedSubmitPermit,origin:super::ViewStamp)->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;e.queue.run(move|s|{
            if !s.owner_headers.paged_submit_current(&p,std::time::Instant::now()){return Ok(false)}
            s.header_native_offer_proof(p.scope(),origin,p.drawn())?;Ok(true)
        })
    }
    pub(crate) fn owner_paged_submit_cancel(&self,p:crate::owner_header::PagedSubmitPermit)->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;e.queue.run(move|s|s.owner_headers.cancel_paged_submit(&p))
    }
    pub(crate) fn owner_paged_visual(&self,scope:Scope)->Result<paged::PagedVisual,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;e.queue.run(move|s|s.owner_headers.paged_visual(&scope))
    }
    pub(crate) fn owner_paged_close(&self,scope:Scope,session:u64)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;e.queue.run(move|s|s.mutate(false,|s|s.owner_headers.paged_close_local(&scope,session)))
    }
}
