// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Posted read lane; provider never invoked by Rust worker. Exact native
//! marker proofs are supplied only by actual integrated GUI coordination.
use super::{State,RuneHost};
use super::owner_header_facet_wire::FacetRequest;
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use crate::owner_header::{facet::{FacetState,FacetPage,FacetPublicationId},Scope};
use crate::owner_header_wire::ResultWire;
use std::thread::ThreadId;
fn encode<T:serde::Serialize>(v:&T,max:usize)->Result<ResultWire,Code>{
    let out=serde_json::to_vec(v).map_err(|_|INVALID_SCHEMA)?;
    if out.len()>max{return Err(OUT_OF_RANGE)}Ok(ResultWire::Read(out))
}
impl State{
    fn facet_request(&mut self,r:FacetRequest,thread:ThreadId,callback:bool)->Result<(ResultWire,bool),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        use FacetRequest::*;
        if r.read_only(){
            return match r{State(s)=>encode(&self.owner_headers.facet_state(&s)?,64*1024).map(|r|(r,false)),
                Page(p)=>encode(&self.owner_headers.facet_page(&p)?,4*1024*1024).map(|r|(r,false)),_=>unreachable!()}
        }
        if callback{return Err(BUSY)}
        let scope=r.scope().clone();self.owner_headers.check_thread(&scope,thread)?;
        if matches!(&r,Begin(_)|Resolve(..)|Adopt(_)){
            self.header_other_idle()?;
            let lease=self.header_live_lease(&scope.instance.root)?;
            if lease.thread!=thread||!lease.interactive{return Err(STALE)}
            self.owner_headers.check_bound_native(&scope,Some(lease),self.stamp.epoch)?;
        }
        let changed=match r{
            Begin(t)=>{self.owner_headers.facet_begin(&t)?;true},
            Resolve(t,p)=>{self.owner_headers.facet_resolve(&t,p)?;true},
            Adopt(p)=>{self.owner_headers.facet_adopt(&p)?;true},
            Cancel(t)=>{self.owner_headers.facet_cancel(&t)?;true},
            Reject(t)=>{self.owner_headers.facet_reject(&t)?;true},
            Ack(t)=>self.owner_headers.facet_ack(&t)?,
            _=>unreachable!(),
        };
        Ok((ResultWire::Status,changed))
    }
}
impl RuneHost{
    pub(super) fn facet_wire_request(&self,r:FacetRequest)->Result<ResultWire,Code>{
        let thread=std::thread::current().id();let callback=super::in_callback();
        self.run(move|s|s.mutate_if(false,|s|s.facet_request(r,thread,callback)))
    }
}
/// Read-only immutable GUI projection. Actual adopted page shown only after
/// exact owner read terminal acknowledgement; no synchronous provider I/O.
#[derive(Clone)]
pub(crate) struct FacetVisual{pub state:FacetState,pub adopted:Option<(FacetPublicationId,FacetPage)>}
#[cfg(windows)]
impl super::GuiClient{
    pub(crate) fn owner_facet_visual(&self,scope:Scope)->Result<FacetVisual,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        e.queue.run(move|s|Ok(FacetVisual{state:s.owner_headers.facet_state(&scope)?,adopted:s.owner_headers.facet_display(&scope)?}))
    }
    pub(crate) fn owner_facet_offer(&self,scope:Scope,origin:super::ViewStamp,w:crate::owner_header::Drawn,column:String)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();
        let token=e.queue.run(move|s|s.mutate(false,|s|{
            s.header_native_offer_proof(&scope,origin,w)?;
            s.owner_headers.facet_offer(&scope,w,&column)
        }))?;
        let delivered=serde_json::to_string(&token).map_err(|_|INVALID_SCHEMA).and_then(|payload|e.events.emit(&name,"table_filter_choices_load",&payload));
        if let Err(code)=delivered{
            e.queue.run(move|s|s.mutate(false,|s|s.owner_headers.facet_undelivered(&token)))?;
            return Err(code)
        }Ok(())
    }
    pub(crate) fn owner_facet_cancel(&self,token:crate::owner_header::facet::FacetToken)->Result<(),Code>{
        // Negative only, exact old token. Used on local outside/Escape native
        // cancellation when no fresh positive Drawn is available.
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        e.queue.run(move|s|s.mutate(false,|s|s.owner_headers.facet_cancel_local(&token)))
    }
}
