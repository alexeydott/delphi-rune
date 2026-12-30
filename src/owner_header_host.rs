// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual worker/GUI bridge for the opt-in integrated header. One registered
//! owner per host in the bounded root-only slice.
use super::{State,RuneHost,ViewStamp};
use crate::{Code,BUSY,HOST_ERROR,STALE,UNKNOWN_CONTROL,UNSUPPORTED};
use crate::owner_cell::{Capabilities,NativeLease};
use crate::owner_header::{Action,BodyStamp,Drawn,Instance,Receipt,ReceiptOrigin,Scope,PairStamp};
use crate::owner_header_wire::{self as wire,Request,ResultWire};
use std::{sync::atomic::Ordering,thread::ThreadId,time::Instant};

impl State{
    pub(super) fn owner_header_detach_allowed(&self)->Result<(),Code>{
        if self.headers_can_detach(){Ok(())}else{Err(BUSY)}
    }
    pub(super) fn check_header_ordinary(&self,name:&str)->Result<(),Code>{
        if self.headers_held(){return Err(BUSY)}
        if self.owner_headers.manages(name){return Err(UNSUPPORTED)}Ok(())
    }
    pub(super) fn header_other_idle(&self)->Result<(),Code>{
        if self.detail_lane_busy(){return Err(BUSY)}
        if self.owner_cells.has_active_claims()||self.owner_cells.has_pending()||self.cell_windows.read_busy()||self.owner_menu_busy()||self.ribbon_source.pending(){return Err(BUSY)}Ok(())
    }
    pub(super) fn header_live_lease(&self,name:&str)->Result<NativeLease,Code>{
        let n=self.cell_native.ok_or(STALE)?;let lease=self.owner_cells.lease(name).ok_or(STALE)?;
        let (allowed,scope)=self.owner_table_scope(name)?;
        if lease.session!=n.session||lease.attachment!=n.attachment||lease.geometry_epoch!=n.geometry_epoch||lease.focus_epoch!=n.focus_epoch||
            lease.thread!=n.thread||lease.scope_epoch!=scope||lease.interactive!=(n.interactive&&allowed){return Err(STALE)}
        Ok(lease)
    }
    fn header_register(&mut self,instance:Instance,expected:BodyStamp,thread:ThreadId)->Result<(),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        self.header_other_idle()?;instance.validate()?;
        let name=&instance.root;
        if self.owner_headers.has_mode()||self.cell_windows.has(name)||self.owner_cells.header_only(name){return Err(BUSY)}
        let lease=self.header_live_lease(name)?;
        if lease.thread!=thread||!lease.interactive||!self.owner_cells.window_source_certain(name){return Err(STALE)}
        let v=self.owner_cells.view(name)?;
        if BodyStamp::from(v.stamp)!=expected||v.capabilities!=Capabilities::default()||v.active.is_some()||v.busy||v.pending.is_some()||v.accepted_first.is_some(){return Err(STALE)}
        let spec=self.cell_spec(name)?;
        if spec.owner_cell.as_deref()!=Some(&v)||spec.owner_header.is_some()||spec.owner_cell_window.is_some()||spec.owner_cell_presentation.as_ref().is_some_and(|p|p.has_header_filters()||p.grid_chrome_preview().is_some()||p.icon_actions().next().is_some()||p.region_actions().next().is_some()){return Err(UNSUPPORTED)}
        self.owner_headers.attach(instance,expected,lease,self.stamp.epoch,false).map(|_|())
    }
    pub(super) fn width_refresh_preflight(&mut self,scope:&Scope,pair:PairStamp,header:&crate::owner_header::Header,thread:ThreadId)->Result<(),Code>{
        if !self.owner_headers.width_refresh_opted(scope,header)?{return Ok(())}
        self.width_live_current(scope,pair,thread)?;
        #[cfg(all(windows,target_pointer_width="64"))]let idle={self.detail_body_preflight(scope,pair)?;match self.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&self.owner_headers,scope,pair)?),None=>None}};
        #[cfg(not(all(windows,target_pointer_width="64")))]let idle=None;
        self.owner_headers.width_refresh_preflight(scope,pair,idle)
    }
    fn width_live_current(&mut self,scope:&Scope,pair:PairStamp,thread:ThreadId)->Result<NativeLease,Code>{
        let name=&scope.instance.root;let lease=self.header_live_lease(name)?;
        self.owner_headers.check_bound_native(scope,Some(lease),self.stamp.epoch)?;
        if lease.thread!=thread||!self.owner_cells.header_only(name)||!self.owner_cells.window_source_certain(name){return Err(STALE)}
        let spec=self.cell_spec(name)?;let raw=self.owner_cells.view(name)?;
        if spec.owner_header.as_ref().is_none_or(|p|p.scope!=*scope||p.pair!=pair)||spec.owner_cell.as_deref()!=Some(&raw)||BodyStamp::from(raw.stamp)!=pair.body{return Err(STALE)}
        Ok(lease)
    }
    fn header_request(&mut self,r:Request,thread:ThreadId,callback:bool,now:Instant)->Result<(ResultWire,bool),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        if !r.read_only()&&(callback||self.detail_lane_busy()){return Err(BUSY)}
        #[cfg(all(windows,target_pointer_width="64"))]
        let r=match r{
            Request::D1(q)=>{
                let read=q.read_only();let (reply,changed)=self.d1_worker_request(q,thread,callback,now)?;
                return wire::wire_reply(reply,read).map(|w|(w,changed))
            },
            r=>r,
        };
        let r=match r{
            Request::ProgrammaticWidthAt(scope,pair,a)=>{
                self.header_other_idle()?;
                let lease=self.width_live_current(&scope,pair,thread)?;
                #[cfg(all(windows,target_pointer_width="64"))]let idle={
                    self.detail_body_preflight(&scope,pair)?;
                    match self.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&self.owner_headers,&scope,pair)?),None=>None}
                };
                #[cfg(not(all(windows,target_pointer_width="64")))]let idle=None;
                self.owner_headers.reserve_programmatic_width(&scope,pair,a,lease,thread,now,idle)?;
                return Ok((ResultWire::Status,false))
            },r=>r,
        };
        // Root retirement requires explicit child/catalogue disable even when
        // collapsed; query-only operations never retire the detail branch.
        if self.detail_lane_active()&&matches!(&r,Request::RetireAt(..)|Request::RetirePublication(..)|Request::AbortRegistration(..)){return Err(BUSY)}
        match &r{
            Request::Claim(receipt)|Request::Begin(receipt)=>{
                self.header_other_idle()?;
                let l=if receipt.origin==Some(ReceiptOrigin::ProgrammaticWidth){self.width_live_current(&receipt.scope,receipt.expected,thread)?}else{self.header_live_lease(&receipt.scope.instance.root)?};
                self.owner_headers.check_offer_native(receipt,l,self.stamp.epoch)?;
            }
            _=>{}
        }
        // A positive adoption/finish must wake an otherwise idle surface.
        // The epoch changes only after status succeeded; no Drawn predicted.
        let cap_before=self.owner_headers.terminal_capacity_exhausted();
        let wake_ready=match &r{
            Request::AdoptAt(_)=>true,
            Request::Finish(receipt,_,_) if self.owner_headers.width_ack_pending(receipt)=>true,
            Request::Finish(receipt,_,_) if self.owner_headers.paged_ack_pending(receipt)=>true,
            Request::Finish(receipt,_,_) if self.owner_headers.scalar_focus_ack_pending(receipt)=>true,
            Request::Finish(receipt,_,crate::owner_header::ViewResult::Published)=>self.owner_headers.transaction(receipt).is_some_and(|t|t.phase==crate::owner_header::Phase::Adopted),
            _=>false,
        };
        let retired=match &r{
            Request::RetireTransaction(v)=>Some(v.scope.clone()),Request::RetirePublication(v)=>Some(v.scope.clone()),Request::RetireAt(s,_)=>Some(s.clone()),_=>None,
        };
        // Prepare retirement of only the exact rendered projection before
        // changing authority. A newer independent node/scope is never touched.
        if let Some(scope)=retired{
            let node=self.tree.as_mut().and_then(|t|t.find(&scope.instance.root,false));
            let next=node.as_ref().and_then(|n|n.data_nav.as_ref()).filter(|nav|nav.0.owner_header.as_ref().is_some_and(|p|p.scope==scope)).map(|nav|{
                let mut next=nav.clone();std::sync::Arc::make_mut(&mut next.0).owner_header=None;next
            });
            let result=wire::dispatch(&mut self.owner_headers,r,thread,now,callback)?;
            if let (Some(node),Some(next))=(node,next){node.data_nav=Some(next);self.invalidate_geometry();return Ok((result,true))}
            return Ok((result,false))
        }
        let result=wire::dispatch(&mut self.owner_headers,r,thread,now,callback)?;
        match result{
            ResultWire::Register(i,e)=>{self.header_register(i,e,thread)?;Ok((ResultWire::Status,false))}
            ResultWire::Pair(request)=>{
                self.header_other_idle()?;
                if let wire::PairRequest::Refresh{scope,expected,header,..}=&request{self.width_refresh_preflight(scope,*expected,header,thread)?;}
                let name=request.scope().instance.root.clone();
                self.header_live_lease(&name)?;
                let node=self.tree.as_mut().and_then(|t|t.find(&name,false)).ok_or(UNKNOWN_CONTROL)?;
                crate::owner_header_worker::commit(&mut self.owner_cells,&mut self.owner_headers,node,self.stamp.epoch,request)?;
                self.invalidate_geometry();Ok((ResultWire::Status,true))
            }
            ResultWire::Status=>Ok((ResultWire::Status,wake_ready||(cap_before&&!self.owner_headers.terminal_capacity_exhausted()))),
            r=>Ok((r,false)),
        }
    }
    #[cfg(windows)]
    fn header_drawn(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn)->Result<(),Code>{
        if self.stamp!=origin{return Err(STALE)}
        let l=self.header_live_lease(&scope.instance.root)?;
        if !l.interactive||l!=w.lease{return Err(STALE)}
        self.owner_headers.check_bound_native(scope,Some(l),self.stamp.epoch)?;
        let _=self.owner_headers.expire_offer(scope,Instant::now())?;
        let spec=self.cell_spec(&scope.instance.root)?;
        if spec.owner_header.as_ref().is_none_or(|p|p.scope!=*scope||p.pair!=w.pair){return Err(STALE)}
        if BodyStamp::from(self.owner_cells.view(&scope.instance.root)?.stamp)!=w.pair.body{return Err(STALE)}
        self.owner_headers.drawn(scope,w)
    }
    #[cfg(windows)]
    pub(super) fn header_native_offer_proof(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn)->Result<(),Code>{
        self.header_other_idle()?;
        if self.stamp!=origin{return Err(STALE)}
        let l=self.header_live_lease(&scope.instance.root)?;
        if l!=w.lease||!l.interactive{return Err(STALE)}
        self.owner_headers.check_bound_native(scope,Some(l),self.stamp.epoch)?;
        let spec=self.cell_spec(&scope.instance.root)?;
        if spec.owner_header.as_ref().is_none_or(|p|p.scope!=*scope||p.pair!=w.pair){return Err(STALE)}
        Ok(())
    }
    #[cfg(windows)]
    fn header_offer(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<Receipt,Code>{
        self.header_native_offer_proof(scope,origin,w)?;self.owner_headers.offer(scope,w,a,arrival)
    }
    #[cfg(windows)]
    fn header_facet_offer(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,a:Action,witness:crate::owner_header::facet::FacetWitness,arrival:Instant)->Result<Receipt,Code>{
        self.header_native_offer_proof(scope,origin,w)?;self.owner_headers.offer_facet(scope,w,a,witness,arrival)
    }
}
impl RuneHost{
    pub(crate) fn owner_header_exchange(&self,r:Request)->Result<ResultWire,Code>{
        #[cfg(all(windows,target_pointer_width="64"))]
        let r=match r{Request::DetailTree(t)=>return self.detail_tree_wire_request(t),Request::DetailTreeV2(t)=>return self.detail_tree_v2_wire_request(t),r=>r};
        let r=match r{Request::Detail(d)=>return self.detail_wire_request(d),Request::Facet(f)=>return self.facet_wire_request(f),Request::PagedFacet(p)=>return self.paged_wire_request(p),r=>r};
        let thread=std::thread::current().id();let callback=super::in_callback();let now=Instant::now();
        let queue=self.queue.clone();
        self.run(move|s|{
            // Set *before* any possible registration mutation so a worker
            // failure cannot erase uncertainty. Publish actual state before
            // the synchronous result returns, then the worker loop mirrors
            // all other exact state transitions as well.
            if matches!(&r,Request::Register(..)){queue.owner_header_possible.store(true,Ordering::Release)}
            let result=s.mutate_if(false,|s|s.header_request(r,thread,callback,now));
            queue.owner_header_possible.store(!s.headers_can_detach(),Ordering::Release);
            result
        })
    }
}
#[cfg(any(windows,target_os="linux"))]
impl super::GuiClient{
    pub(crate) fn owner_header_detach_allowed(&self)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if !e.queue.owner_header_possible.load(Ordering::Acquire){return Ok(())}
        e.queue.run(|s|s.owner_header_detach_allowed())
    }
}
#[cfg(windows)]
impl super::GuiClient{
    pub(crate) fn owner_header_invalidate(&self,scope:Scope)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move|s|s.owner_headers.invalidate_native(&scope))
    }
    pub(crate) fn owner_header_drawn(&self,scope:Scope,origin:ViewStamp,w:Drawn)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(move|s|s.header_drawn(&scope,origin,w))
    }
    pub(crate) fn owner_scalar_filter_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<Receipt,Code>{
        self.deliver_header_offer_with_facet(scope,origin,w,a,None,arrival,false,true,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))
    }
    pub(crate) fn owner_scalar_focus_progress(&self,r:Receipt,drawn:Option<Drawn>)->Result<crate::owner_header::ScalarFocusProgress,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move|s|Ok(s.owner_headers.scalar_focus_progress(&r,drawn)))
    }
    // The host has already consumed the ACK wake. Invalidating a local
    // editor does not change the worker stamp. Use the current window's
    // post-only waker without a worker turn, a new receipt or a focus edit.
    pub(crate) fn request_scalar_binding_frame(&self){
        if let Some(e)=self.0.upgrade(){e.queue.wake_ui();}
    }
    pub(crate) fn owner_scalar_focus_cancel(&self,r:Receipt)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move|s|{s.owner_headers.cancel_scalar_focus_intent(&r);Ok(())})
    }
    pub(crate) fn owner_header_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<(),Code>{
        self.deliver_header_offer(scope,origin,w,a,arrival,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))
    }
    pub(crate) fn owner_facet_offer_action(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:crate::owner_header::facet::FacetWitness,arrival:Instant)->Result<(),Code>{
        self.deliver_header_offer_with_facet(scope,origin,w,a,Some(witness),arrival,false,false,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA)).map(|_|())
    }
    fn deliver_header_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant,encode:impl FnOnce(&Receipt)->Result<String,Code>)->Result<(),Code>{
        self.deliver_header_offer_with_facet(scope,origin,w,a,None,arrival,false,false,encode).map(|_|())
    }
    pub(crate) fn owner_header_begin_resize(&self,scope:Scope,origin:ViewStamp,w:Drawn,column:String)->Result<crate::owner_header::ResizeCapture,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        e.queue.run(move|s|{
            s.header_native_offer_proof(&scope,origin,w)?;
            #[cfg(target_pointer_width="64")]let idle={s.detail_body_preflight(&scope,w.pair)?;match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&scope,w.pair)?),None=>None}};
            #[cfg(not(target_pointer_width="64"))]let idle=None;
            s.owner_headers.begin_resize_capture(&scope,w,&column,idle)
        })
    }
    pub(crate) fn owner_header_cancel_resize(&self,scope:Scope,hold:crate::owner_header::ResizeCapture)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move|s|s.owner_headers.cancel_resize_capture(&scope,&hold))
    }
    pub(crate) fn owner_header_finish_resize(&self,scope:Scope,origin:ViewStamp,w:Drawn,hold:crate::owner_header::ResizeCapture,width:crate::owner_header::WidthDip,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}let name=scope.instance.root.clone();
        let r=e.queue.run(move|s|{
            s.header_native_offer_proof(&scope,origin,w)?;
            #[cfg(target_pointer_width="64")]let idle={s.detail_body_preflight(&scope,w.pair)?;match s.owner_detail.as_ref(){Some(d)=>Some(d.idle_body_permit(&s.owner_headers,&scope,w.pair)?),None=>None}};
            #[cfg(not(target_pointer_width="64"))]let idle=None;
            s.owner_headers.offer_resize_capture(&scope,w,&hold,width,arrival,idle)
        })?;
        let delivery=serde_json::to_string(&r).map_err(|_|crate::INVALID_SCHEMA).and_then(|payload|e.events.emit(&name,"table_header_offer",&payload));
        if let Err(code)=delivery{e.queue.run(move|s|s.mutate_if(false,|s|s.owner_headers.reject_undelivered(&r).map(|changed|((),changed))))?;return Err(code)}
        Ok(crate::owner_header::HeaderReleasePermit::delivered(&r,w))
    }
    pub(crate) fn owner_header_pointer_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let r=self.deliver_header_offer_with_facet(scope,origin,w,a,None,arrival,true,false,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))?;
        Ok(crate::owner_header::HeaderReleasePermit::delivered(&r,w))
    }
    pub(crate) fn owner_facet_pointer_offer_action(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:crate::owner_header::facet::FacetWitness,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let r=self.deliver_header_offer_with_facet(scope,origin,w,a,Some(witness),arrival,true,false,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))?;
        Ok(crate::owner_header::HeaderReleasePermit::delivered(&r,w))
    }
    fn deliver_header_offer_with_facet(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:Option<crate::owner_header::facet::FacetWitness>,arrival:Instant,pointer_release:bool,scalar_focus:bool,encode:impl FnOnce(&Receipt)->Result<String,Code>)->Result<Receipt,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        // NO_CALLBACK is known before mint; all emit failures happen before
        // calling foreign code (EventTarget creates its CStrings first).
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();
        let r=e.queue.run(move|s|{
            let r=if pointer_release{
                s.header_native_offer_proof(&scope,origin,w)?;
                match witness{Some(witness)=>s.owner_headers.offer_facet_pointer(&scope,w,a,witness,arrival),None=>s.owner_headers.offer_pointer(&scope,w,a,arrival)}
            }else{match witness{Some(witness)=>s.header_facet_offer(&scope,origin,w,a,witness,arrival),None=>s.header_offer(&scope,origin,w,a,arrival)}}?;
            if scalar_focus{s.owner_headers.mark_scalar_focus_intent(&r,w);}
            Ok(r)
        })?;
        let delivery=encode(&r).and_then(|payload|e.events.emit(&name,"table_header_offer",&payload));
        if let Err(code)=delivery{
            e.queue.run(move|s|{s.owner_headers.cancel_scalar_focus_intent(&r);s.mutate_if(false,|s|s.owner_headers.reject_undelivered(&r).map(|changed|((),changed)))})?;
            return Err(code)
        }
        Ok(r)
    }
}
#[cfg(all(windows,target_pointer_width="64"))]
#[path="owner_header_body_worker.rs"]
pub(crate) mod body_worker;
#[cfg(all(test,windows,target_pointer_width="64"))]
mod tests{
    mod detail_tests { include!("owner_header_detail_host_tests.rs"); }
    mod detail_tree_tests { include!("owner_header_detail_tree_host_tests.rs"); }
    mod body_worker_tests { include!("owner_header_body_worker_tests.rs"); }
    use super::*;
    use crate::{UiNode,owner_cell_wire::Patch,owner_header::{Header,HeaderColumn,HeaderStamp,PairStamp,Effect,ViewResult},
        owner_header_wire::PairRequest,data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::Snapshot};
    use serde_json::Value;
    fn tree()->UiNode{
        let mut t:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":320,"h":200,"children":[{"kind":"table","name":"Grid","w":250,"h":150,"data_nav":{"empty_view":true}},{"kind":"table","name":"Other","w":60,"h":100,"data_nav":{"empty_view":true}}]}"#).unwrap();
        t.prepare(&mut Default::default()).unwrap();t
    }
    fn data(second:bool)->(Vec<Column>,Vec<Row>){
        let mut columns=vec![Column{key:"i:1".into(),label:"same".into(),width:120.,editable:false}];
        let mut cells=vec!["A".into()];
        if second{columns.push(Column{key:"u:1".into(),label:"same".into(),width:120.,editable:false});cells.push("B".into())}
        (columns,vec![Row{key:"row".into(),cells}])
    }
    fn source(second:bool)->owner::Snapshot{
        let (columns,rows)=data(second);owner::Snapshot{columns,rows,selection:Selection::Clear,sort:None}
    }
    fn header(second:bool)->Header{
        let c=|key:&str,vis|HeaderColumn{key:key.into(),caption:"same".into(),visible:vis,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:120.,resize:None,inline_filter:None};
        Header{stamp:HeaderStamp{source:1,columns:if second{2}else{1},filters:1,order:1,choices:1},columns:vec![c("i:1",true),c("u:1",second)],
            visible_order:if second{vec!["i:1".into(),"u:1".into()]}else{vec!["i:1".into()]},sort:vec![],presets:vec![],
            source_total:1,allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:None}
    }
    fn body(e:BodyStamp,second:bool)->Patch{
        let (columns,rows)=data(second);
        Patch::ReplaceData{expected:e.version,source_epoch:e.source_epoch,snapshot:Snapshot{columns,rows,sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}
    }
    fn setup()->State{setup_for(std::thread::current().id())}
    fn setup_for(thread:ThreadId)->State{
        let mut s=State::default();s.replace_tree(tree());
        // Match the real worker admission turns (data_nav owner-table FFI
        // change_content; owner-cell enable/native-scope mutate_if). A bare
        // State Install only dirties control scopes; the completed mutation
        // reconciles the actual continuously eligible interval.
        let v=s.mutate(false,|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:source(false)})).unwrap();
        let (allowed,scope)=s.owner_table_scope("Grid").unwrap();assert!(allowed&&scope!=0);
        s.mutate_if(false,|s|s.owner_cell_patch("Grid",Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None})).unwrap();
        let n=super::super::NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread,interactive:true};
        s.mutate_if(false,|s|s.cell_scope_update(n).map(|changed|((),changed))).unwrap();
        let (allowed,scope)=s.owner_table_scope("Grid").unwrap();
        let lease=s.owner_cells.lease("Grid").unwrap();
        assert!(allowed&&scope!=0&&lease.interactive&&lease.scope_epoch==scope&&lease.thread==thread&&lease.session==1&&lease.attachment==2);
        s
    }
    fn req(s:&mut State,r:Request)->Result<ResultWire,Code>{s.mutate_if(false,|s|s.header_request(r,std::thread::current().id(),false,Instant::now()))}
    fn read(s:&mut State)->Value{
        let ResultWire::Read(x)=req(s,Request::Get(Instance{root:"Grid".into(),path:vec![]})).unwrap()else{panic!("read")};
        serde_json::from_slice(&x).unwrap()
    }
    fn register(s:&mut State)->(Scope,BodyStamp){
        let e=BodyStamp::from(s.owner_cells.view("Grid").unwrap().stamp);
        assert!(matches!(req(s,Request::Register(Instance{root:"Grid".into(),path:vec![]},e)).unwrap(),ResultWire::Status));
        (serde_json::from_value(read(s)["scope"].clone()).unwrap(),e)
    }
    #[test]
    fn register_aborts_without_lock_or_default_path_regression(){
        let mut s=setup();let old=s.owner_cells.view("Grid").unwrap();
        assert!(!s.owner_headers.has_mode());
        let (scope,e)=register(&mut s);
        assert_eq!(s.owner_cell_patch("Grid",body(e,false)).err(),Some(UNSUPPORTED));
        assert!(!s.owner_cells.header_only("Grid"));assert_eq!(s.owner_cells.view("Grid").unwrap(),old);
        assert!(matches!(req(&mut s,Request::AbortRegistration(scope)).unwrap(),ResultWire::Status));
        assert!(!s.owner_headers.has_mode());assert!(!s.owner_cells.header_only("Grid"));
        assert!(s.owner_cell_patch("Grid",body(e,false)).is_ok());
    }
    #[test]
    fn actual_shared_state_gate_and_single_paired_owner_turn(){
        let mut s=setup();let (scope,e)=register(&mut s);
        assert!(matches!(req(&mut s,Request::Pair(PairRequest::Install{scope:scope.clone(),expected:e,header:header(false),body:body(e,false)})).unwrap(),ResultWire::Status));
        let r=read(&mut s);let pub_id=serde_json::from_value(r["publication"]["identity"].clone()).unwrap();
        let pending:PairStamp=serde_json::from_value(r["actual"].clone()).unwrap();let pending_frame=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:1,pair:pending};
        assert_eq!(s.header_drawn(&scope,s.stamp,pending_frame),Err(STALE));let before_adoption=s.stamp;
        req(&mut s,Request::AdoptAt(pub_id)).unwrap();assert_ne!(s.stamp,before_adoption);assert_eq!(read(&mut s)["enabled"],false);
        let actual:PairStamp=serde_json::from_value(read(&mut s)["actual"].clone()).unwrap();
        assert_eq!(s.header_drawn(&scope,s.stamp,pending_frame),Err(STALE));
        let lease=s.owner_cells.lease("Grid").unwrap();let w=Drawn{lease,frame:2,pair:actual};
        let a=Action::SetColumnVisible{column:"u:1".into(),visible:true};
        assert_eq!(s.header_offer(&scope,s.stamp,w,a.clone(),Instant::now()).err(),Some(STALE));
        // Synthetic trusted test observation only, not actual native input.
        s.header_drawn(&scope,s.stamp,w).unwrap();
        let receipt=s.header_offer(&scope,s.stamp,w,a,Instant::now()).unwrap();
        assert!(s.owner_headers.held());assert!(!s.owner_cells.view("Grid").unwrap().busy);
        assert_eq!(s.owner_table_patch("Other",owner::Patch::Install{snapshot:source(false)}),Err(BUSY));
        assert_eq!(s.try_replace_tree(tree()),Err(BUSY));
        req(&mut s,Request::Claim(receipt.clone())).unwrap();req(&mut s,Request::Begin(receipt.clone())).unwrap();
        let effects=1;req(&mut s,Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
        req(&mut s,Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:header(true),body:body(actual.body,true)})).unwrap();
        let readback=read(&mut s);let next=serde_json::from_value(readback["actual"].clone()).unwrap();
        assert_eq!(readback["body_value"]["snapshot"]["rows"][0]["cells"],serde_json::json!(["A","B"]));
        assert!(!s.owner_cells.view("Grid").unwrap().busy);assert!(s.owner_headers.held());
        req(&mut s,Request::Adopted(receipt.clone(),next)).unwrap();
        let before_finish=s.stamp;req(&mut s,Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();assert_ne!(s.stamp,before_finish);
        assert_eq!(effects,1);assert!(!s.owner_headers.held());assert_eq!(read(&mut s)["enabled"],false);
        let fresh=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:3,pair:next};
        s.header_drawn(&scope,s.stamp,fresh).unwrap();assert_eq!(read(&mut s)["enabled"],true);
    }
    fn host_read(h:&RuneHost)->Value{
        let ResultWire::Read(x)=h.owner_header_exchange(Request::Get(Instance{root:"Grid".into(),path:vec![]})).unwrap()else{panic!("get")};
        serde_json::from_slice(&x).unwrap()
    }
    fn host_register(h:&RuneHost)->(Scope,BodyStamp){
        let thread=std::thread::current().id();
        let expected=h.run(move|s|{*s=setup_for(thread);Ok(BodyStamp::from(s.owner_cells.view("Grid")?.stamp))}).unwrap();
        h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
        (serde_json::from_value(host_read(h)["scope"].clone()).unwrap(),expected)
    }
    fn host_pair(h:&RuneHost)->(Scope,PairStamp,Drawn,ViewStamp){
        let (scope,e)=host_register(h);
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected:e,header:header(false),body:body(e,false)})).unwrap();
        let get=host_read(h);let publication=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
        let actual=serde_json::from_value(get["actual"].clone()).unwrap();
        h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
        let scope2=scope.clone();
        let (w,origin)=h.run(move|s|{
            let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:1,pair:actual};
            let origin=s.stamp;s.header_drawn(&scope2,origin,w)?;Ok((w,origin))
        }).unwrap();
        (scope,actual,w,origin)
    }
    fn client(h:&RuneHost)->(std::rc::Rc<super::super::GuiEndpoint>,super::super::GuiClient){
        let e=std::rc::Rc::new(super::super::GuiEndpoint{queue:h.queue.clone(),events:h.events,menu_gui_scope:0});
        let c=super::super::GuiClient(std::rc::Rc::downgrade(&e));(e,c)
    }
    #[test]
    fn explicit_wrong_order_and_raw_host_destroy_idle_unretired_are_busy(){
        let mut s=setup();let (scope,_)=register(&mut s);
        assert_eq!(s.owner_header_detach_allowed(),Err(BUSY));
        req(&mut s,Request::AbortRegistration(scope)).unwrap();
        assert_eq!(s.owner_header_detach_allowed(),Ok(()));
        // Actual raw host destroy guard and opt-in witness through the real
        // synchronous worker endpoint, with synthetic frame only.
        let raw=crate::rune_host_create(None,std::ptr::null_mut());assert!(!raw.is_null());
        unsafe{
            let h=&*raw;let (scope,actual,_,_)=host_pair(h);
            assert!(h.queue.owner_header_possible.load(Ordering::Acquire));
            assert!(!h.run(|s|Ok(s.owner_cells.view("Grid")?.busy)).unwrap());
            assert_eq!(crate::rune_host_destroy(raw),BUSY);
            h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
            assert_eq!(host_read(h)["retired"],true);
            assert!(!h.queue.owner_header_possible.load(Ordering::Acquire));
            assert_eq!(crate::rune_host_destroy(raw),crate::OK);
        }
    }
    #[test]
    fn provisional_install_reject_exact_empty_abort_and_absence_not_published_or_foreign(){
        let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,e)=host_register(&h);
        // Valid transport shape, impossible paired projection, no publication.
        assert!(h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected:e,header:header(true),body:body(e,false)})).is_err());
        let empty=host_read(&h);
        assert_eq!(empty["scope"],serde_json::to_value(&scope).unwrap());
        for k in ["actual","header","body_value","publication","transaction"]{assert_eq!(empty[k],Value::Null)}
        for k in ["retired","source_uncertain","presented","enabled"]{assert_eq!(empty[k],false)}
        let mut foreign=scope.clone();foreign.lease+=1;
        assert_eq!(h.owner_header_exchange(Request::AbortRegistration(foreign)).err(),Some(STALE));
        // The abort status need not be trusted: exact subsequent absent read
        // is the proof after previously observed same-scope empty state.
        h.owner_header_exchange(Request::AbortRegistration(scope)).unwrap();
        assert_eq!(h.owner_header_exchange(Request::Get(Instance{root:"Grid".into(),path:vec![]})).err(),Some(UNKNOWN_CONTROL));
        assert!(!h.owner_header_close_pending());
        let (scope,actual,_,_)=host_pair(&h);
        assert_eq!(h.owner_header_exchange(Request::AbortRegistration(scope.clone())).err(),Some(BUSY));
        assert_eq!(host_read(&h)["actual"],serde_json::to_value(actual).unwrap());
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
    }
    #[test]
    fn default_off_worker_terminal_cleanup_unchanged_opted_in_uncertain_fails_closed(){
        let raw=crate::rune_host_create(None,std::ptr::null_mut());assert!(!raw.is_null());
        unsafe{
            let h=&*raw;let (_endpoint,c)=client(h);
            h.queue.close(true); // deterministic normal worker shutdown, not native process kill
            assert!(matches!(h.run(|_|Ok(())),Err(HOST_ERROR)));
            assert_eq!(c.owner_header_detach_allowed(),Ok(()));
            assert!(!h.owner_header_close_pending());
            assert_eq!(crate::rune_host_destroy(raw),crate::OK);
        }
        let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (_scope,_)=host_register(&h);
        let (_endpoint,c)=client(&h);h.queue.close(true);
        assert!(h.owner_header_close_pending());assert!(c.owner_header_detach_allowed().is_err());
        // The direct Rust test drops its own closed worker after proving the
        // public FFI guard; no public host destruction while debt unknown.
    }
    extern "C" fn count_event(user:*mut std::ffi::c_void,_:*const std::ffi::c_char,_:*const std::ffi::c_char,_:*const std::ffi::c_char){
        unsafe{(*(user as *const std::sync::atomic::AtomicU32)).fetch_add(1,Ordering::Relaxed);}
    }
    #[test]
    fn callback_preflight_and_pre_delivery_encoding_failure_no_stranded_receipt(){
        let a=Action::SetColumnVisible{column:"u:1".into(),visible:true};
        let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();
        let (scope,actual,w,origin)=host_pair(&h);let (_endpoint,c)=client(&h);
        assert_eq!(c.owner_header_offer(scope.clone(),origin,w,a.clone(),Instant::now()),Err(crate::NO_CALLBACK));
        assert_eq!(host_read(&h)["transaction"],Value::Null);
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
        let calls=std::sync::atomic::AtomicU32::new(0);let h=RuneHost::start(Some(count_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,actual,w,origin)=host_pair(&h);let (_endpoint,c)=client(&h);
        for _ in 0..17{
            assert_eq!(c.deliver_header_offer(scope.clone(),origin,w,a.clone(),Instant::now(),|_|Err(crate::INVALID_SCHEMA)),Err(crate::INVALID_SCHEMA));
            let get=host_read(&h);assert_eq!(get["transaction"]["phase"],"terminal");assert_eq!(get["enabled"],true);
        }
        assert_eq!(calls.load(Ordering::Relaxed),0);
        assert_eq!(c.deliver_header_offer(scope.clone(),origin,w,a.clone(),Instant::now(),|_|Ok("bad\0payload".into())),Err(crate::BAD_ARGUMENT));
        assert_eq!(calls.load(Ordering::Relaxed),0);
        // Success is genuinely delivered and must NOT be autoacknowledged.
        c.owner_header_offer(scope.clone(),origin,w,a.clone(),Instant::now()).unwrap();assert_eq!(calls.load(Ordering::Relaxed),1);
        let get=host_read(&h);assert_eq!(get["transaction"]["phase"],"offered");
        let r:Receipt=serde_json::from_value(get["transaction"]["receipt"].clone()).unwrap();
        h.owner_header_exchange(Request::Decline(r.clone())).unwrap();
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
        // Simulate a lost explicit ACK reply followed by a newer never-
        // delivered offer. No Claim occurred; old exact read/retry must work.
        assert_eq!(c.deliver_header_offer(scope.clone(),origin,w,a,Instant::now(),|_|Err(crate::INVALID_SCHEMA)),Err(crate::INVALID_SCHEMA));
        assert_eq!(calls.load(Ordering::Relaxed),1);
        let ResultWire::Read(bytes)=h.owner_header_exchange(Request::GetTransaction(r.clone())).unwrap()else{panic!("get transaction")};
        let old:Value=serde_json::from_slice(&bytes).unwrap();
        assert_eq!(old["transaction"]["receipt"],serde_json::to_value(&r).unwrap());
        assert_eq!(old["transaction"]["phase"],"terminal");
        h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
        assert!(!h.owner_header_close_pending());
    }
    #[test]
    fn cap_readiness_false_and_exact_ack_status_wakes_actor(){
        let mut s=setup();let (scope,e)=register(&mut s);
        req(&mut s,Request::Pair(PairRequest::Install{scope:scope.clone(),expected:e,header:header(false),body:body(e,false)})).unwrap();
        let get=read(&mut s);let p=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
        let actual=serde_json::from_value(get["actual"].clone()).unwrap();
        req(&mut s,Request::AdoptAt(p)).unwrap();
        let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:1,pair:actual};s.header_drawn(&scope,s.stamp,w).unwrap();
        let a=Action::SetColumnVisible{column:"u:1".into(),visible:true};let mut old=None;
        for _ in 0..16{
            let r=s.header_offer(&scope,s.stamp,w,a.clone(),Instant::now()).unwrap();
            if old.is_none(){old=Some(r.clone())}
            req(&mut s,Request::Decline(r)).unwrap();
        }
        assert_eq!(read(&mut s)["enabled"],false);assert_eq!(s.header_offer(&scope,s.stamp,w,a,Instant::now()).err(),Some(BUSY));
        let before=s.stamp;req(&mut s,Request::Finish(old.unwrap(),Effect::Rejected,ViewResult::Current)).unwrap();
        assert_ne!(s.stamp,before);assert_eq!(read(&mut s)["enabled"],false);
        assert_eq!(s.header_drawn(&scope,s.stamp,w),Err(STALE));
        let fresh=Drawn{frame:2,..w};s.header_drawn(&scope,s.stamp,fresh).unwrap();assert_eq!(read(&mut s)["enabled"],true);
    }

    #[test]
    fn flat_facet_actual_worker_wire_callback_ack_and_one_paired_owner_effect(){
        use crate::owner_header::facet::{FacetWitness,FacetIntent,FacetToken,FacetPublicationId,FacetTerminalIdentity};
        use serde_json::json;
        let calls=std::sync::atomic::AtomicU32::new(0);
        let h=RuneHost::start(Some(count_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);
        let mut owner=header(false);owner.inline_filter_profile=Some(crate::owner_header::FilterProfile::B1);
        for c in &mut owner.columns{c.inline_filter=Some(serde_json::from_value(json!({"clear_allowed":true,"committed":{"kind":"absent"}})).unwrap())}
        owner.columns[0].inline_filter=Some(serde_json::from_value(json!({
            "clear_allowed":true,"committed":{"kind":"absent"},"policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
            "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}})).unwrap());
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
        let publication=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let actual:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
        let draw=|h:&RuneHost,frame:u64,actual:PairStamp|{
            let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair:actual};
                let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()
        };
        let (w,origin)=draw(&h,1,actual);let (_endpoint,client)=client(&h);
        let ask=|v:Value|h.owner_header_exchange(wire::parse(&serde_json::to_vec(&json!({"op":"facet","facet":v})).unwrap()).unwrap());
        let state=||{let ResultWire::Read(b)=ask(json!({"kind":"state","scope":scope})).unwrap()else{panic!("state read")};serde_json::from_slice::<Value>(&b).unwrap()};
        client.owner_facet_offer(scope.clone(),origin,w,"i:1".into()).unwrap();assert_eq!(calls.load(Ordering::Relaxed),1);
        let token:FacetToken=serde_json::from_value(state()["pending"]["token"].clone()).unwrap();
        assert_eq!(token.pair,actual);ask(json!({"kind":"begin","token":token})).unwrap();
        let page=json!({"complete":true,"catalog_fingerprint":"a".repeat(64),"total":1,"nodes":[{"key":"s:QQ","selector":{"kind":"value","value":{"kind":"text","value":"A"}},"caption":"A","enabled":true,"row_count":1}]});
        ask(json!({"kind":"resolve","token":token,"page":page})).unwrap();
        let id:FacetPublicationId=serde_json::from_value(state()["publication"]["identity"].clone()).unwrap();
        let ResultWire::Read(read)=ask(json!({"kind":"page","publication":id})).unwrap()else{panic!("page read")};
        assert_eq!(serde_json::from_slice::<Value>(&read).unwrap()["page"],page);
        ask(json!({"kind":"adopt","publication":id})).unwrap();
        assert!(client.owner_facet_visual(scope.clone()).unwrap().adopted.is_none());
        let term:FacetTerminalIdentity=serde_json::from_value(state()["terminal"].clone()).unwrap();
        assert!(h.owner_header_exchange(Request::RetireAt(scope.clone(),actual)).is_err());
        ask(json!({"kind":"ack","terminal":term})).unwrap();assert!(client.owner_facet_visual(scope.clone()).unwrap().adopted.is_some());
        let action:Action=serde_json::from_value(json!({"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"facet_set","values":[],
            "selection":{"mode":"exclude","grouping_id":"s:Z3JvdXA","rules":[{"selector":{"kind":"value","value":{"kind":"text","value":"A"}},"include":false}]}}})).unwrap();
        let witness=FacetWitness{publication:id.clone(),draft_revision:1,intent:FacetIntent::Selection,touched_keys:vec!["s:QQ".into()]};
        // Fresh real retained Drawn marker authority must be reacquired after
        // owner ACK; this headless worker test supplies only its neutral proof.
        assert!(client.owner_facet_offer_action(scope.clone(),origin,w,action.clone(),witness.clone(),Instant::now()).is_err());
        let (w,origin)=draw(&h,2,actual);
        let release=client.owner_facet_pointer_offer_action(scope.clone(),origin,w,action.clone(),witness.clone(),Instant::now()).unwrap();
        assert_eq!(calls.load(Ordering::Relaxed),2);
        let r:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();assert_eq!(r.facet_witness,Some(witness));
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(release)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        // One neutral simulated owner Apply, exact new predicate and actual
        // full finite zero-row paired result, no SQL or UI action.
        let Action::ApplyFilter{criterion,..}=action else{panic!("facet action")};
        owner.columns[0].filter_active=true;owner.columns[0].filter_summary="Exclude A".into();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};
        owner.source_total=0;owner.stamp.filters+=1;
        let mut result=body(actual.body,false);let Patch::ReplaceData{snapshot,..}=&mut result else{panic!("body")};snapshot.rows.clear();
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner.clone(),body:result})).unwrap();
        let post:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert!(post.body.successor(actual.body));assert_eq!(post.header.filters,actual.header.filters+1);
        h.owner_header_exchange(Request::Adopted(r.clone(),post)).unwrap();
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(ask(json!({"kind":"page","publication":id})).is_ok()); // held through exact root terminal ACK
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(ask(json!({"kind":"page","publication":id})).is_err());
        h.owner_header_exchange(Request::Finish(r,Effect::Committed,ViewResult::Published)).unwrap(); // lost ACK retry
        assert_eq!(calls.load(Ordering::Relaxed),2);
        // Same-column direct Clear cannot supersede outstanding facet read
        // or its unacknowledged cancellation. An unrelated root action can.
        let (w,origin)=draw(&h,3,post);
        client.owner_facet_offer(scope.clone(),origin,w,"i:1".into()).unwrap();assert_eq!(calls.load(Ordering::Relaxed),3);
        let token:FacetToken=serde_json::from_value(state()["pending"]["token"].clone()).unwrap();
        let clear=Action::ClearFilter{column:"i:1".into()};
        let (w,origin)=draw(&h,4,post);
        assert_eq!(client.owner_header_offer(scope.clone(),origin,w,clear.clone(),Instant::now()),Err(BUSY));
        assert_eq!(calls.load(Ordering::Relaxed),3);
        ask(json!({"kind":"cancel","token":token})).unwrap();
        let term:FacetTerminalIdentity=serde_json::from_value(state()["terminal"].clone()).unwrap();
        let (w,origin)=draw(&h,5,post);
        assert_eq!(client.owner_header_offer(scope.clone(),origin,w,clear.clone(),Instant::now()),Err(BUSY));
        assert_eq!(calls.load(Ordering::Relaxed),3);
        ask(json!({"kind":"ack","terminal":term})).unwrap();
        let (w,origin)=draw(&h,6,post);
        client.owner_header_offer(scope.clone(),origin,w,clear,Instant::now()).unwrap();
        let clear_r:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();assert!(clear_r.facet_witness.is_none());
        h.owner_header_exchange(Request::Claim(clear_r.clone())).unwrap();h.owner_header_exchange(Request::Begin(clear_r.clone())).unwrap();
        owner.columns[0].filter_active=false;owner.columns[0].filter_summary.clear();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Absent;
        owner.source_total=1;owner.stamp.filters+=1;
        h.owner_header_exchange(Request::Mark(clear_r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:clear_r.clone(),header:owner.clone(),body:body(post.body,false)})).unwrap();
        let restored:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert!(restored.body.successor(post.body));assert_eq!(restored.header.filters,post.header.filters+1);
        h.owner_header_exchange(Request::Adopted(clear_r.clone(),restored)).unwrap();
        h.owner_header_exchange(Request::Finish(clear_r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(clear_r,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.load(Ordering::Relaxed),4);
        // Independent root sort while a new read is pending invalidates that
        // read (no owner call). ACK of its exact old cancellation must not
        // erase the new genuine root Offer's original native Drawn witness.
        let (w,origin)=draw(&h,7,restored);
        client.owner_facet_offer(scope.clone(),origin,w,"i:1".into()).unwrap();
        let old_token:FacetToken=serde_json::from_value(state()["pending"]["token"].clone()).unwrap();
        let (w,origin)=draw(&h,8,restored);
        let sort=Action::SetSort{sort:vec![crate::owner_header::SortTerm{key:"i:1".into(),descending:true}]};
        client.owner_header_offer(scope.clone(),origin,w,sort.clone(),Instant::now()).unwrap();
        let sort_r:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
        let cancel:FacetTerminalIdentity=serde_json::from_value(state()["terminal"].clone()).unwrap();
        assert_eq!(cancel.token,old_token);assert_eq!(cancel.kind,crate::owner_header::facet::FacetTerminalKind::Cancelled);
        ask(json!({"kind":"ack","terminal":cancel})).unwrap();
        assert_eq!(host_read(&h)["transaction"]["phase"],"offered");
        h.owner_header_exchange(Request::Claim(sort_r.clone())).unwrap();h.owner_header_exchange(Request::Begin(sort_r.clone())).unwrap();
        let Action::SetSort{sort}=sort else{panic!("sort")};owner.sort=sort;owner.stamp.order+=1;
        let mut body=body(restored.body,false);let Patch::ReplaceData{snapshot,..}=&mut body else{panic!("body")};
        snapshot.sort=Some(crate::data_nav::owner::Sort{key:"i:1".into(),descending:true});
        h.owner_header_exchange(Request::Mark(sort_r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:sort_r.clone(),header:owner,body})).unwrap();
        let sorted:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert!(sorted.body.successor(restored.body));assert_eq!(sorted.header.order,restored.header.order+1);
        h.owner_header_exchange(Request::Adopted(sort_r.clone(),sorted)).unwrap();
        h.owner_header_exchange(Request::Finish(sort_r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(sort_r,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.load(Ordering::Relaxed),6);
        // Geometry/focus loss may leave no fresh positive Drawn for a normal
        // close. The internal exact negative route discards only the
        // acknowledged adopted page and allows a fresh subsequent offer.
        let (w,origin)=draw(&h,9,sorted);
        client.owner_facet_offer(scope.clone(),origin,w,"i:1".into()).unwrap();
        let local_t:FacetToken=serde_json::from_value(state()["pending"]["token"].clone()).unwrap();
        ask(json!({"kind":"begin","token":local_t})).unwrap();
        ask(json!({"kind":"resolve","token":local_t,"page":page})).unwrap();
        let local_id:FacetPublicationId=serde_json::from_value(state()["publication"]["identity"].clone()).unwrap();
        ask(json!({"kind":"adopt","publication":local_id})).unwrap();
        let local_end:FacetTerminalIdentity=serde_json::from_value(state()["terminal"].clone()).unwrap();
        assert_eq!(client.owner_facet_cancel(local_t.clone()),Err(STALE));
        ask(json!({"kind":"ack","terminal":local_end})).unwrap();assert!(client.owner_facet_visual(scope.clone()).unwrap().adopted.is_some());
        let mut wrong=local_t.clone();wrong.nonce+=1;assert_eq!(client.owner_facet_cancel(wrong),Err(STALE));
        client.owner_facet_cancel(local_t.clone()).unwrap();
        assert!(client.owner_facet_visual(scope.clone()).unwrap().adopted.is_none());
        assert_eq!(state()["last_ack"],serde_json::to_value(&local_end).unwrap());
        assert!(state()["terminal"].is_null());assert_eq!(calls.load(Ordering::Relaxed),7);
        let (w,origin)=draw(&h,10,sorted);
        client.owner_facet_offer(scope.clone(),origin,w,"i:1".into()).unwrap();
        let next_t:FacetToken=serde_json::from_value(state()["pending"]["token"].clone()).unwrap();
        assert_ne!(next_t,local_t);assert_eq!(client.owner_facet_cancel(local_t),Err(STALE));
        client.owner_facet_cancel(next_t).unwrap();
        let next_end:FacetTerminalIdentity=serde_json::from_value(state()["terminal"].clone()).unwrap();
        ask(json!({"kind":"ack","terminal":next_end})).unwrap();assert_eq!(calls.load(Ordering::Relaxed),8);
        h.owner_header_exchange(Request::RetireAt(scope,sorted)).unwrap();assert!(!h.owner_header_close_pending());
    }
    #[test]
    fn pointer_header_release_exact_one_shot_and_unrelated_retirement(){
        use serde_json::json;
        let calls=std::sync::atomic::AtomicU32::new(0);
        let h=RuneHost::start(Some(count_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);
        let mut owner=header(false);owner.inline_filter_profile=Some(crate::owner_header::FilterProfile::B1);
        for c in &mut owner.columns{c.inline_filter=Some(serde_json::from_value(json!({"clear_allowed":true,"committed":{"kind":"absent"}})).unwrap())}
        owner.columns[0].inline_filter=Some(serde_json::from_value(json!({
            "clear_allowed":true,"committed":{"kind":"absent"},
            "policy":{"editor":"date","operators":["equal"],"value_kinds":["date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
            "date_picker":{"show_today":false}})).unwrap());
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
        let publication=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let actual:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
        let draw=|frame:u64|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair:actual};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let (_endpoint,client)=client(&h);
        let action:Action=serde_json::from_value(json!({"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[{"kind":"date","value":"2026-04-15"}]}})).unwrap();
        let receipt=||serde_json::from_value::<Receipt>(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
        let phase=||host_read(&h)["transaction"]["phase"].clone();
        let (w,origin)=draw(1);
        let first=client.owner_header_pointer_offer(scope.clone(),origin,w,action.clone(),Instant::now()).unwrap();
        assert_eq!(first.scope(),&scope);assert_eq!(first.drawn(),w);
        let r=receipt();
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(first.clone())).unwrap());
        assert_eq!(phase(),"offered");h.owner_header_exchange(Request::Claim(r.clone())).unwrap();
        // A duplicate (even byte-identical) permit is spent; no second keep.
        assert!(!client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(first.clone())).unwrap());
        assert_eq!(phase(),"terminal");h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        let (w,origin)=draw(2);
        let second=client.owner_header_pointer_offer(scope.clone(),origin,w,action.clone(),Instant::now()).unwrap();let r=receipt();
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(second)).unwrap());
        assert_eq!(phase(),"claimed");h.owner_header_exchange(Request::Decline(r.clone())).unwrap();
        h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        let (w,origin)=draw(3);
        let _third=client.owner_header_pointer_offer(scope.clone(),origin,w,action.clone(),Instant::now()).unwrap();let r=receipt();
        assert!(!client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(first)).unwrap());
        assert_eq!(phase(),"terminal");h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        let (w,origin)=draw(4);
        let _fourth=client.owner_header_pointer_offer(scope.clone(),origin,w,action.clone(),Instant::now()).unwrap();let r=receipt();
        client.owner_cell_native_boundary(w.lease.session,w.lease.attachment,None).unwrap();
        assert_eq!(phase(),"terminal");h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        let (w,origin)=draw(5);
        client.owner_header_offer(scope.clone(),origin,w,action.clone(),Instant::now()).unwrap();let r=receipt();
        // Even hypothetical internally forged exact compact token has no
        // keep authority when ordinary (nonpointer) offer armed no permit.
        let unarmed=crate::owner_header::HeaderReleasePermit::delivered(&r,w);
        assert!(!client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(unarmed)).unwrap());
        assert_eq!(phase(),"terminal");h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        let (w,origin)=draw(6);
        let stale=client.owner_header_pointer_offer(scope.clone(),origin,w,action,Instant::now()).unwrap();let r=receipt();
        client.owner_cell_native_scope(super::super::NativeCellScope{session:w.lease.session,attachment:w.lease.attachment,geometry_epoch:w.lease.geometry_epoch+1,focus_epoch:w.lease.focus_epoch+1,thread:w.lease.thread,interactive:true}).unwrap();
        assert!(!client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(stale)).unwrap());
        assert_eq!(phase(),"terminal");h.owner_header_exchange(Request::Finish(r,Effect::Rejected,ViewResult::Current)).unwrap();
        // Existing integrated chooser pointer receipt uses the same exact
        // continuation, one current Claim/Begin then a fresh real paired commit.
        let (w,origin)=draw(7);
        let chooser=Action::SetColumnVisible{column:"u:1".into(),visible:true};
        let permit=client.owner_header_pointer_offer(scope.clone(),origin,w,chooser,Instant::now()).unwrap();let r=receipt();
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        owner.columns[1].visible=true;owner.visible_order.push("u:1".into());owner.stamp.columns+=1;
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner,body:body(actual.body,true)})).unwrap();
        let post:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(post.body.successor(actual.body));assert_eq!(post.header.columns,actual.header.columns+1);
        h.owner_header_exchange(Request::Adopted(r.clone(),post)).unwrap();
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(r,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.load(Ordering::Relaxed),7);
        h.owner_header_exchange(Request::RetireAt(scope,post)).unwrap();assert!(!h.owner_header_close_pending());
    }


    extern "C" fn paged_event(user:*mut std::ffi::c_void,name:*const std::ffi::c_char,kind:*const std::ffi::c_char,payload:*const std::ffi::c_char){
        if user.is_null()||name.is_null()||kind.is_null()||payload.is_null(){return}
        unsafe{
            let entries=&*(user as *const std::sync::Mutex<Vec<(String,String,String)>>);
            let read=|p|std::ffi::CStr::from_ptr(p).to_string_lossy().into_owned();
            entries.lock().unwrap_or_else(|e|e.into_inner()).push((read(name),read(kind),read(payload)));
        }
    }
    fn paged_profile()->Header{
        use serde_json::json;
        let mut owner=header(false);owner.inline_filter_profile=Some(crate::owner_header::FilterProfile::B1);
        for c in &mut owner.columns{c.inline_filter=Some(serde_json::from_value(json!({"clear_allowed":true,"committed":{"kind":"absent"}})).unwrap())}
        owner.columns[0].inline_filter=Some(serde_json::from_value(json!({
            "clear_allowed":true,"committed":{"kind":"absent"},
            "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
            "paged_values":{"grouping":"civil_date_ymd","grouping_id":"s:Z3JvdXA","catalog_revision":37,"catalog_fingerprint":"a".repeat(64),
                "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["null","date"]}})).unwrap());
        // Same typed paged opt-in also exists on a currently hidden column.
        // A root Drawn on another visible column cannot authorize that read.
        owner.columns[1].inline_filter=owner.columns[0].inline_filter.clone();
        owner.validate().unwrap();owner
    }
    fn paged_exchange(h:&RuneHost,kind:&str,fields:Value)->Result<Option<Value>,Code>{
        let mut f=fields.as_object().unwrap().clone();f.insert("kind".into(),serde_json::json!(kind));
        let bytes=serde_json::to_vec(&serde_json::json!({"op":"paged_facet","paged_facet":f})).unwrap();
        let request=crate::owner_header_wire::parse(&bytes)?;
        assert!(matches!(&request,Request::PagedFacet(_)));
        match h.owner_header_exchange(request)?{ResultWire::Read(b)=>Ok(Some(serde_json::from_slice(&b).unwrap())),
            ResultWire::Status=>Ok(None),_=>Err(crate::HOST_ERROR)}
    }
    #[test]
    fn paged_live_actual_worker_posted_read_ack_and_local_rule(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{PagedQuery,PagedGesture};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        // Public synthetic-event compatibility export cannot manufacture a
        // reserved owner provider callback, even before registration.
        let raw=crate::rune_host_create(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void);assert!(!raw.is_null());
        let name=std::ffi::CString::new("Grid").unwrap();let kind=std::ffi::CString::new("table_paged_filter_choices_load").unwrap();
        assert_eq!(unsafe{crate::rune_bridge_emit_test_event(raw,name.as_ptr(),kind.as_ptr(),std::ptr::null())},STALE);
        assert!(calls.lock().unwrap().is_empty());assert_eq!(unsafe{crate::rune_host_destroy(raw)},crate::OK);
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let owner=paged_profile();
        let (columns,rows)=data(false);
        let body_wire=json!({"op":"replace_data","expected":expected.version,"source_epoch":expected.source_epoch,
            "snapshot":{"columns":columns,"rows":rows,"sort":null,"active":null},"capabilities":Capabilities::default()});
        let mut raw=json!({"op":"install_at","scope":scope,"expected_body":expected,"header":header(false),"body":body_wire});
        assert!(crate::owner_header_wire::parse(&serde_json::to_vec(&raw).unwrap()).is_ok());
        raw["header"]=serde_json::to_value(&owner).unwrap();
        // Matched additive typed public parser and same actual worker route.
        let paired=crate::owner_header_wire::parse(&serde_json::to_vec(&raw).unwrap()).unwrap();
        assert!(matches!(&paired,Request::Pair(PairRequest::Install{..})));
        h.owner_header_exchange(paired).unwrap();
        let p=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let actual:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame:u64|{
            let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair:actual};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()
        };
        let token=|i:usize|{
            let t=calls.lock().unwrap();let (name,kind,payload)=&t[i];assert_eq!(name,"Grid");assert_eq!(kind,"table_paged_filter_choices_load");
            serde_json::from_str::<Value>(payload).unwrap()
        };
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let sc=scope.clone();let owner_thread=std::thread::current().id();
        h.run(move|s|{
            use crate::owner_header::facet_paged_model::wire as paged;
            let bytes=serde_json::to_vec(&json!({"op":"paged_facet","paged_facet":{"kind":"state","scope":sc}})).unwrap();
            assert_eq!(s.paged_owner_request(paged::parse(&bytes).unwrap(),owner_thread,true),Err(BUSY));
            assert_eq!(s.paged_owner_request(paged::parse(&bytes).unwrap(),std::thread::current().id(),false),Err(STALE));
            Ok(())
        }).unwrap();
        let (_endpoint,client)=client(&h);let(w,origin)=draw(1);
        assert_eq!(client.owner_paged_open(scope.clone(),origin,w,"u:1".into()),Err(crate::UNSUPPORTED));
        assert!(calls.lock().unwrap().is_empty()&&state()["pending"].is_null());
        let(w,origin)=draw(2);
        // Existing root receiver actually receives a terminal no-effect
        // offer, which cannot be overtaken by the new provider callback.
        client.owner_header_offer(scope.clone(),origin,w,Action::SetColumnVisible{column:"u:1".into(),visible:true},Instant::now()).unwrap();
        let root_receipt:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
        h.owner_header_exchange(Request::Decline(root_receipt.clone())).unwrap();
        let(w,origin)=draw(3);assert_eq!(client.owner_paged_open(scope.clone(),origin,w,"i:1".into()),Err(BUSY));
        {let tape=calls.lock().unwrap();assert_eq!(tape.len(),1);assert_eq!(tape[0].1,"table_header_offer");}
        h.owner_header_exchange(Request::Finish(root_receipt,Effect::Rejected,ViewResult::Current)).unwrap();
        calls.lock().unwrap().clear(); // separate neutral read-only callback tape
        let(w,origin)=draw(4);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();assert_eq!(calls.lock().unwrap().len(),1);
        let t=token(0);assert_eq!(state()["pending"]["token"],t);assert_eq!(state()["pending"]["phase"],"issued");assert_eq!(t["catalogue"]["pair"],json!(actual));
        let session=t["catalogue"]["session"].as_u64().unwrap();
        let mut wrong=t.clone();wrong["nonce"]=json!(2);assert!(paged_exchange(&h,"begin",json!({"token":wrong})).is_err());
        paged_exchange(&h,"begin",json!({"token":t})).unwrap();
        let data=json!({"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,"whole_subtree":true,"row_count":1},
            {"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":0}],
            "total":2,"next_cursor":null,"complete":true});
        paged_exchange(&h,"resolve",json!({"token":t,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().page.is_none());
        let read=paged_exchange(&h,"page",json!({"publication":p})).unwrap().unwrap();assert_eq!(read["page"],data);
        paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let end=state()["terminal"].clone();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().page.is_none());paged_exchange(&h,"ack",json!({"terminal":end})).unwrap();
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert!(v.page.is_some()&&v.editable);assert_eq!(v.draft_revision,0);
        assert_eq!(serde_json::to_value(v.state).unwrap()["last_ack"],end);
        let(w,origin)=draw(5);
        let publication=serde_json::from_value(p.clone()).unwrap();
        let g=PagedGesture{page:publication,key:"year:2026".into(),desired:false,revision:v.revision};
        client.owner_paged_toggle(scope.clone(),origin,w,session,g.clone()).unwrap();
        let v2=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v2.draft_revision,1);
        assert_eq!(v2.states.iter().find(|x|x.0=="year:2026").unwrap().1,crate::owner_header::facet_paged_model::RuleState::Excluded);
        assert_eq!(calls.lock().unwrap().len(),1);let(w,origin)=draw(6);
        assert!(client.owner_paged_toggle(scope.clone(),origin,w,session,g).is_err()); // stale view revision
        client.owner_paged_query(scope.clone(),origin,w,session,v2.revision,PagedQuery::Expand{page:serde_json::from_value(p).unwrap(),key:"year:2026".into()}).unwrap();
        assert_eq!(calls.lock().unwrap().len(),2);let child=token(1);assert_eq!(child["query"]["parent"],json!({"kind":"year","year":2026}));
        client.owner_paged_close(scope.clone(),session).unwrap();
        assert_eq!(state()["pending"]["phase"],"retiring");assert!(h.owner_header_exchange(Request::RetireAt(scope.clone(),actual)).is_err());
        // Exact delivered but never begun read is cancelled by owner outside
        // callback; negative terminal retained through separately exact ACK.
        paged_exchange(&h,"cancel",json!({"token":child})).unwrap();let cancelled=state()["terminal"].clone();
        assert_eq!(cancelled["kind"],"cancelled");assert!(h.owner_header_exchange(Request::RetireAt(scope.clone(),actual)).is_err());
        paged_exchange(&h,"ack",json!({"terminal":cancelled})).unwrap();assert_eq!(state()["last_ack"],cancelled);
        let(w,origin)=draw(7);let (new_session,delivery)=client.owner_paged_open_ui(scope.clone(),origin,w,"i:1".into()).unwrap();
        delivery.unwrap();let newer=token(2);assert_ne!(newer["catalogue"]["session"],t["catalogue"]["session"]);
        assert_eq!(newer["catalogue"]["session"],json!(new_session)); // identity returned before any UI construction
        // Last old exact ACK status may be read back idempotently across the
        // new popup session. It cannot consume a new pending token.
        paged_exchange(&h,"ack",json!({"terminal":cancelled})).unwrap();assert_eq!(state()["pending"]["token"],newer);
        assert!(client.owner_paged_close(scope.clone(),session).is_err());assert_eq!(state()["pending"]["token"],newer);
        // A failed local popup construction can retire the exact minted
        // read without knowing a visual snapshot or inventing terminal ACK.
        client.owner_paged_close(scope.clone(),new_session).unwrap();assert_eq!(state()["pending"]["phase"],"retiring");
        paged_exchange(&h,"cancel",json!({"token":newer})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();
        assert_eq!(host_read(&h)["actual"],json!(actual));assert_eq!(host_read(&h)["transaction"]["phase"],"terminal");assert_eq!(host_read(&h)["transaction"]["effect"],"rejected");assert_eq!(calls.lock().unwrap().len(),3);
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert!(!h.owner_header_close_pending());
    }

    #[test]
    fn paged_live_worker_paging_cache_search_and_known_undelivered(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::PagedQuery;
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:paged_profile(),body:body(expected,false)})).unwrap();
        let p=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let actual:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame:u64|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair:actual};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let token=|i:usize|{let t=calls.lock().unwrap();serde_json::from_str::<Value>(&t[i].2).unwrap()};
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let owner_reply=|t:&Value,year:u64,cursor:Option<&str>|{
            paged_exchange(&h,"begin",json!({"token":t})).unwrap();
            let page=json!({"nodes":[{"key":format!("year:{year}"),"selector":{"kind":"year","year":year},"caption":year.to_string(),"enabled":true,"whole_subtree":true,"row_count":1}],
                "total":2,"next_cursor":cursor,"complete":cursor.is_none()});
            paged_exchange(&h,"resolve",json!({"token":t,"page":page})).unwrap();
            let p=state()["publication"]["identity"].clone();paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();
            let end=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":end})).unwrap();
        };
        let (_endpoint,client)=client(&h);let(w,origin)=draw(1);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let t=token(0);let session=t["catalogue"]["session"].as_u64().unwrap();owner_reply(&t,2026,Some("opaque-second"));
        let query=|frame,q|{let (w,origin)=draw(frame);let v=client.owner_paged_visual(scope.clone()).unwrap();client.owner_paged_query(scope.clone(),origin,w,session,v.revision,q)};
        assert!(query(2,PagedQuery::Back).is_err());query(3,PagedQuery::Next).unwrap();let second=token(1);
        assert_eq!(second["cursor"],"opaque-second");owner_reply(&second,2025,None);
        query(4,PagedQuery::Previous).unwrap();assert_eq!(calls.lock().unwrap().len(),2);
        let first=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(first.states[0].0,"year:2026");
        query(5,PagedQuery::Next).unwrap();assert_eq!(calls.lock().unwrap().len(),2);
        let next=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(next.states[0].0,"year:2025");
        query(6,PagedQuery::Search("2026".into())).unwrap();let search=token(2);
        assert_eq!(search["query"]["search"],"2026");assert!(search["cursor"].is_null());
        client.owner_paged_close(scope.clone(),session).unwrap();paged_exchange(&h,"cancel",json!({"token":search})).unwrap();
        let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();
        // Positive known-undelivered seam: actual worker reserved token but
        // EventTarget not called. Owner cannot begin it, and explicit discard
        // keeps no invented terminal or provider lifetime.
        let(w,origin)=draw(7);let sc=scope.clone();
        let undelivered=h.run(move|s|s.mutate(false,|s|{s.header_native_offer_proof(&sc,origin,w)?;s.owner_headers.paged_open(&sc,w,"i:1",None)})).unwrap();
        let u=serde_json::to_value(&undelivered).unwrap();assert_eq!(calls.lock().unwrap().len(),3);
        assert!(paged_exchange(&h,"begin",json!({"token":u})).is_err());
        let sc=scope.clone();h.run(move|s|s.mutate(false,|s|s.owner_headers.paged_known_undelivered(&sc,&undelivered))).unwrap();
        assert!(state()["pending"].is_null()&&state()["terminal"].is_null());
        client.owner_paged_close(scope.clone(),u["catalogue"]["session"].as_u64().unwrap()).unwrap();
        // Held typed model permits persisted paged readback and pure can_clear,
        // but there must be no ordinary root Clear mint before matched paged
        // witness/controller activation, even at zero provider/read debt.
        let mut committed=paged_profile();committed.columns[1].visible=true;committed.visible_order.push("u:1".into());
        committed.stamp.columns+=1;committed.stamp.filters+=1;committed.stamp.choices+=1;
        committed.columns[0].filter_active=true;committed.columns[0].filter_summary="Owner paged prior".into();
        committed.columns[0].inline_filter.as_mut().unwrap().committed=serde_json::from_value(json!({"kind":"exact","criterion":{
            "column":"i:1","operator":"facet_set","values":[],"paged_selection":{"grouping_id":"s:Z3JvdXA","mode":"include",
                "rules":[{"selector":{"kind":"year","year":2026},"include":true}]}}})).unwrap();
        committed.columns[1].filter_active=true;committed.columns[1].filter_summary="Owner scalar prior".into();
        committed.columns[1].inline_filter=Some(serde_json::from_value(json!({"clear_allowed":true,
            "committed":{"kind":"exact","criterion":{"column":"u:1","operator":"equal","values":[{"kind":"text","value":"B"}]}},
            "policy":{"editor":"text","operators":["equal"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"}})).unwrap());
        assert!(committed.columns[0].inline_filter.as_ref().unwrap().can_clear());committed.validate().unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:actual,header:committed,body:body(actual.body,true)})).unwrap();
        let read=host_read(&h);let post:PairStamp=serde_json::from_value(read["actual"].clone()).unwrap();
        let publication=serde_json::from_value(read["publication"]["identity"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
        let sc=scope.clone();let(w,origin)=h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:8,pair:post};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap();
        assert_eq!(client.owner_header_offer(scope.clone(),origin,w,Action::ClearFilter{column:"i:1".into()},Instant::now()),Err(crate::UNSUPPORTED));
        assert_eq!(calls.lock().unwrap().len(),3);assert_eq!(host_read(&h)["transaction"],Value::Null);
        client.owner_header_offer(scope.clone(),origin,w,Action::ClearFilter{column:"u:1".into()},Instant::now()).unwrap();
        assert_eq!(calls.lock().unwrap().len(),4);let receipt:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
        h.owner_header_exchange(Request::Decline(receipt.clone())).unwrap();h.owner_header_exchange(Request::Finish(receipt,Effect::Rejected,ViewResult::Current)).unwrap();
        assert_eq!(host_read(&h)["actual"],json!(post));h.owner_header_exchange(Request::RetireAt(scope,post)).unwrap();assert!(!h.owner_header_close_pending());
    }

    #[test]
    fn paged_live_actual_worker_one_paired_owner_apply_zero_and_clear(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{PagedGesture,WitnessIntent};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let mut owner=paged_profile();
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
        let p=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let first:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame:u64,pair:PairStamp|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let event=|i:usize,kind:&str|{
            let tape=calls.lock().unwrap();assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);serde_json::from_str::<Value>(&tape[i].2).unwrap()
        };
        let owner_page=|token:&Value|{
            paged_exchange(&h,"begin",json!({"token":token})).unwrap();
            let data=json!({"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,"whole_subtree":true,"row_count":1},
                {"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":0}],
                "total":2,"next_cursor":null,"complete":true});
            paged_exchange(&h,"resolve",json!({"token":token,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
            paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();p
        };
        let (_endpoint,client)=client(&h);let(w,origin)=draw(1,first);
        client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();let token=event(0,"table_paged_filter_choices_load");
        let session=token["catalogue"]["session"].as_u64().unwrap();let pubid=owner_page(&token);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert!(v.page.is_some()&&!v.action_held);
        let(w,origin)=draw(2,first);client.owner_paged_toggle(scope.clone(),origin,w,session,PagedGesture{page:serde_json::from_value(pubid).unwrap(),
            key:"year:2026".into(),desired:false,revision:v.revision}).unwrap();
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,1);
        let(w,origin)=draw(3,first);
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Selection,Instant::now(),true).unwrap().unwrap();
        let event_receipt=event(1,"table_header_offer");let r:Receipt=serde_json::from_value(event_receipt.clone()).unwrap();assert!(r.valid()&&r.paged_facet_witness.is_some()&&r.facet_witness.is_none());
        assert_eq!(event_receipt["paged_facet_witness"]["gestures"].as_array().unwrap().len(),1);
        assert_eq!(host_read(&h)["transaction"]["receipt"],event_receipt);
        let mut wrong=r.clone();wrong.serial+=1;assert!(h.owner_header_exchange(Request::Claim(wrong)).is_err());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        let criterion=match &r.action{Action::ApplyFilter{criterion,..}=>criterion.clone(),_=>panic!("one typed Apply")};
        owner.columns[0].filter_active=true;owner.columns[0].filter_summary="Owner applied paged rule".into();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};
        owner.stamp.filters+=1;owner.source_total=0;
        let (columns,_)=data(false);let empty=Patch::ReplaceData{expected:first.body.version,source_epoch:first.body.source_epoch,
            snapshot:Snapshot{columns,rows:vec![],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner.clone(),body:empty})).unwrap();
        let zero:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(zero.body.successor(first.body));assert_eq!(zero.header.filters,first.header.filters+1);
        assert_eq!(host_read(&h)["header"]["source_total"],0);assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::Adopted(r.clone(),zero)).unwrap();h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held&&h.owner_header_close_pending());
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        // Genuine zero-result retained header remains a source entry point.
        // Explicit Clear uses a new exact read/session and no selection gestures.
        let(w,origin)=draw(4,zero);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token=event(2,"table_paged_filter_choices_load");let session=token["catalogue"]["session"].as_u64().unwrap();owner_page(&token);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,0);
        let(w,origin)=draw(5,zero);
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Clear,Instant::now(),true).unwrap().unwrap();
        let payload=event(3,"table_header_offer");let clear:Receipt=serde_json::from_value(payload.clone()).unwrap();assert!(clear.valid());
        assert!(matches!(&clear.action,Action::ClearFilter{column}if column=="i:1"));
        assert_eq!(payload["paged_facet_witness"]["intent"],"clear");assert!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(clear.clone())).unwrap();h.owner_header_exchange(Request::Begin(clear.clone())).unwrap();
        owner.columns[0].filter_active=false;owner.columns[0].filter_summary.clear();owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Absent;
        owner.stamp.filters+=1;owner.source_total=1;
        h.owner_header_exchange(Request::Mark(clear.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:clear.clone(),header:owner,body:body(zero.body,false)})).unwrap();
        let restored:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert_eq!(restored.header.filters,zero.header.filters+1);assert_eq!(host_read(&h)["header"]["source_total"],1);
        h.owner_header_exchange(Request::Adopted(clear.clone(),restored)).unwrap();h.owner_header_exchange(Request::Finish(clear.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(clear,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.lock().unwrap().len(),4);assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::RetireAt(scope,restored)).unwrap();assert!(!h.owner_header_close_pending());
    }

    fn finite_pressure_header(copies:usize,above:bool)->Header{
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{finite_header_memory,finite_budget};
        let mut h=paged_profile();
        let mut fp=serde_json::to_value(h.columns[1].inline_filter.as_ref().unwrap()).unwrap();
        fp["paged_values"]["grouping"]="civil_date_ymd_finite".into();
        fp["paged_values"]["allow_exclude"]=false.into();fp["paged_values"]["max_rules"]=256.into();
        let leaves=|n:usize|(1..=n).map(|year|json!({"kind":"day","year":year,"month":1,"day":1})).collect::<Vec<_>>();
        fp["paged_values"]["finite_universe"]=json!(leaves(256));
        h.columns[1].inline_filter=Some(serde_json::from_value(fp.clone()).unwrap());
        let template=h.columns[1].clone();let mut found=false;
        for n in 3..=256{
            let mut c=template.clone();c.key=format!("i:{n}");
            h.columns.push(c);
            let normalized=h.clone();let bytes=finite_header_memory(&normalized).unwrap();
            if finite_budget(bytes.saturating_mul(copies)).is_err(){
                found=true;
                if above{h=normalized;break}
                h.columns.pop();
                // Tune only last typed finite vector to the actual capacity
                // lattice, not an assumed x64 sizeof. Clone normalizes the
                // same exact Vec copy boundary used by real Pair/Spec.
                let mut best=None;
                for k in 1..=256{
                    fp["paged_values"]["finite_universe"]=json!(leaves(k));
                    let mut c=template.clone();c.key=format!("i:{n}");
                    c.inline_filter=Some(serde_json::from_value(fp.clone()).unwrap());
                    let mut candidate=h.clone();candidate.columns.push(c);let candidate=candidate.clone();
                    let bytes=finite_header_memory(&candidate).unwrap();
                    if finite_budget(bytes.saturating_mul(copies)).is_ok(){best=Some(candidate)}else{break}
                }
                if let Some(x)=best{h=x}
                break
            }
        }
        assert!(found);h.validate().unwrap();h
    }
    #[test]
    fn finite_root_width_reserves_third_successor_before_offer(){
        use crate::owner_header::{ColumnResize,WidthDip};
        use crate::owner_header::facet_paged_model::wire::{finite_header_memory,finite_budget};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let mut owner=finite_pressure_header(5,true);
        let charge=finite_header_memory(&owner).unwrap();
        // Real source-derived pressure: old+new two stored copies fit with
        // headroom, but the third successor/view cannot possibly fit.
        assert!(finite_budget(charge.saturating_mul(4).saturating_add(65536)).is_ok());
        assert_eq!(finite_budget(charge.saturating_mul(5)),Err(crate::OUT_OF_RANGE));
        owner.columns[0].resize=Some(ColumnResize{min_width_dip:WidthDip::new(48.).unwrap(),max_width_dip:WidthDip::new(480.).unwrap(),pixel_ppi:None});
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner,body:body(expected,false)})).unwrap();
        let get=host_read(&h);
        let p=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();let actual:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();
        h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let before=host_read(&h);
        let sc=scope.clone();let id=h.run(move|s|s.owner_headers.finite_test_read_identity(&sc)).unwrap();
        let sc=scope.clone();
        let result=h.run(move|s|{let lease=s.owner_cells.lease("Grid").ok_or(STALE)?;
            s.owner_headers.reserve_programmatic_width(&sc,actual,Action::SetColumnWidth{column:"i:1".into(),width_dip:WidthDip::new(140.)?},lease,lease.thread,Instant::now(),None)});
        assert_eq!(result.err(),Some(crate::OUT_OF_RANGE));assert_eq!(host_read(&h),before);
        let sc=scope.clone();assert_eq!(h.run(move|s|s.owner_headers.finite_test_read_identity(&sc)).unwrap(),id);
        assert!(calls.lock().unwrap().is_empty());assert!(before["transaction"].is_null());
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert!(!h.owner_header_close_pending());
    }
    #[test]
    fn finite_root_read_near_cap_denies_before_token_and_callback(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{finite_header_memory,finite_budget};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let owner=finite_pressure_header(3,false);
        let charge=finite_header_memory(&owner).unwrap();
        assert!(finite_budget(charge.saturating_mul(3)).is_ok());
        assert_eq!(finite_budget(charge.saturating_mul(3).saturating_add(4096)),Err(crate::OUT_OF_RANGE));
        let mut small=owner.clone();small.columns.truncate(2);
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner,body:body(expected,false)})).unwrap();
        let get=host_read(&h);let p=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
        let actual:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame,pair|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};
            let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let(w,origin)=draw(1,actual);let (_endpoint,client)=client(&h);
        let sc=scope.clone();let before=h.run(move|s|s.owner_headers.finite_test_read_identity(&sc)).unwrap();
        assert_eq!(before.1,(0,None));
        assert_eq!(client.owner_paged_open(scope.clone(),origin,w,"i:1".into()),Err(crate::OUT_OF_RANGE));
        let sc=scope.clone();assert_eq!(h.run(move|s|s.owner_headers.finite_test_read_identity(&sc)).unwrap(),before);
        assert!(calls.lock().unwrap().is_empty());
        assert!(paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap()["pending"].is_null());
        // Genuine fresh authoritative smaller pair; the failed read did
        // not consume either session or nonce, so the next actual first
        // provider callback is exactly session1,nonce1.
        small.stamp.columns+=1;small.stamp.choices+=1;
        h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:actual,header:small,body:body(actual.body,false)})).unwrap();
        let get=host_read(&h);let p=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
        let next:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let(w,origin)=draw(2,next);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token:Value={let tape=calls.lock().unwrap();assert_eq!(tape.len(),1);serde_json::from_str(&tape[0].2).unwrap()};
        assert_eq!(token["catalogue"]["session"],1);assert_eq!(token["nonce"],1);
        let sc=scope.clone();let id=h.run(move|s|s.owner_headers.finite_test_read_identity(&sc)).unwrap();assert_eq!(id.1,(1,Some((1,1,true))));
        client.owner_paged_close(scope.clone(),1).unwrap();paged_exchange(&h,"cancel",json!({"token":token})).unwrap();
        let terminal=paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap()["terminal"].clone();
        paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();
        h.owner_header_exchange(Request::RetireAt(scope,next)).unwrap();assert!(!h.owner_header_close_pending());
    }
    #[test]
    fn finite_root_aggregate_admission_and_mixed_wildcard_actual_worker(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{finite_header_memory,finite_budget};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);
        let mut small=paged_profile(); // visible wildcard; hidden finite date profile
        let mut fp=serde_json::to_value(small.columns[1].inline_filter.as_ref().unwrap()).unwrap();
        fp["paged_values"]["grouping"]="civil_date_ymd_finite".into();
        fp["paged_values"]["allow_exclude"]=false.into();fp["paged_values"]["max_rules"]=256.into();
        fp["paged_values"]["finite_universe"]=json!((1..=256).map(|year|json!({"kind":"day","year":year,"month":1,"day":1})).collect::<Vec<_>>());
        small.columns[1].inline_filter=Some(serde_json::from_value(fp).unwrap());small.validate().unwrap();
        // Construct actual Header vectors with two independently owned stored
        // copies and a future render clone. Find a real typed allocation
        // crossing the common bound, not an ABI/architecture guessed count.
        let mut large=small.clone();let mut found=false;
        for n in 3..=256 {
            let mut c=small.columns[1].clone();c.key=format!("i:{n}");large.columns.push(c);
            let charge=finite_header_memory(&large).unwrap();
            if finite_budget(charge.saturating_mul(2)).is_ok()&&finite_budget(charge.saturating_mul(3)).is_err(){found=true;break}
        }
        assert!(found);large.validate().unwrap();
        let before=host_read(&h);
        assert_eq!(h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,
            header:large,body:body(expected,false)})).err(),Some(crate::OUT_OF_RANGE));
        assert_eq!(host_read(&h),before);assert!(calls.lock().unwrap().is_empty());
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,
            header:small.clone(),body:body(expected,false)})).unwrap();
        let get=host_read(&h);
        let actual:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();
        let publication=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
        h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
        let sc=scope.clone();let (w,origin)=h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame:1,pair:actual};
            let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap();
        let (_endpoint,client)=client(&h);
        client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token:Value={let tape=calls.lock().unwrap();assert_eq!(tape.len(),1);assert_eq!(tape[0].1,"table_paged_filter_choices_load");serde_json::from_str(&tape[0].2).unwrap()};
        assert_eq!(token["catalogue"]["grouping"],"civil_date_ymd");assert_eq!(token["catalogue"]["column"],"i:1");
        let session=token["catalogue"]["session"].as_u64().unwrap();
        client.owner_paged_close(scope.clone(),session).unwrap();
        paged_exchange(&h,"cancel",json!({"token":token})).unwrap();
        let terminal=paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap()["terminal"].clone();
        paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();
        assert_eq!(calls.lock().unwrap().len(),1);
        assert_eq!(host_read(&h)["header"]["columns"][1]["inline_filter"]["paged_values"]["finite_universe"].as_array().unwrap().len(),256);
        h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert!(!h.owner_header_close_pending());
    }
    #[test]
    fn finite_civil_live_worker_draft_all_current_exact_paired_owner_and_clear(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{PagedGesture,WitnessIntent};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let mut owner=paged_profile();
        let mut fp=serde_json::to_value(owner.columns[0].inline_filter.as_ref().unwrap()).unwrap();
        fp["paged_values"]["grouping"]="civil_date_ymd_finite".into();fp["paged_values"]["allow_exclude"]=false.into();
        fp["paged_values"]["finite_universe"]=json!([{"kind":"value","value":{"kind":"null"}},{"kind":"day","year":2026,"month":12,"day":28}]);
        owner.columns[0].inline_filter=Some(serde_json::from_value(fp).unwrap());owner.validate().unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
        let p=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let first:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame:u64,pair:PairStamp|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let event=|i:usize,kind:&str|{
            let tape=calls.lock().unwrap();assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);serde_json::from_str::<Value>(&tape[i].2).unwrap()
        };
        let owner_page=|token:&Value|{
            paged_exchange(&h,"begin",json!({"token":token})).unwrap();
            let data=json!({"nodes":[{"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":0},
                {"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,"whole_subtree":true,"row_count":1}],
                "total":2,"next_cursor":null,"complete":true});
            paged_exchange(&h,"resolve",json!({"token":token,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
            paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();p
        };
        let (_endpoint,client)=client(&h);let(w,origin)=draw(1,first);
        client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();let token=event(0,"table_paged_filter_choices_load");
        let session=token["catalogue"]["session"].as_u64().unwrap();let pubid=owner_page(&token);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert!(v.page.is_some()&&!v.action_held&&v.panel.as_ref().unwrap().all_current);
        let(w,origin)=draw(2,first);client.owner_paged_toggle(scope.clone(),origin,w,session,PagedGesture{page:serde_json::from_value(pubid).unwrap(),
            key:"year:2026".into(),desired:false,revision:v.revision}).unwrap();
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,1);
        assert!(v.panel.as_ref().unwrap().all_current);
        assert_eq!(calls.lock().unwrap().len(),1); // real branch was local draft only
        let(w,origin)=draw(3,first);
        assert!(client.owner_paged_action(scope.clone(),origin,w,session,v.revision-1,WitnessIntent::AllCurrent,Instant::now(),true).is_err());
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::AllCurrent,Instant::now(),true).unwrap().unwrap();
        let event_receipt=event(1,"table_header_offer");let r:Receipt=serde_json::from_value(event_receipt.clone()).unwrap();assert!(r.valid()&&r.paged_facet_witness.is_some()&&r.facet_witness.is_none());
        assert_eq!(event_receipt["paged_facet_witness"]["intent"],"all_current");
        assert_eq!(event_receipt["paged_facet_witness"]["draft_revision"],1);
        assert!(event_receipt["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
        assert_eq!(event_receipt["action"]["criterion"]["paged_selection"]["mode"],"include");
        assert_eq!(event_receipt["action"]["criterion"]["paged_selection"]["rules"],json!([
            {"selector":{"kind":"value","value":{"kind":"null"}},"include":true},
            {"selector":{"kind":"day","year":2026,"month":12,"day":28},"include":true}]));
        assert_eq!(host_read(&h)["transaction"]["receipt"],event_receipt);
        let mut wrong=r.clone();wrong.serial+=1;assert!(h.owner_header_exchange(Request::Claim(wrong)).is_err());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        let criterion=match &r.action{Action::ApplyFilter{criterion,..}=>criterion.clone(),_=>panic!("one typed Apply")};
        owner.columns[0].filter_active=true;owner.columns[0].filter_summary="Owner applied finite all current".into();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};
        owner.stamp.filters+=1;owner.source_total=1;
        let same_rows=body(first.body,false);
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner.clone(),body:same_rows})).unwrap();
        let zero:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(zero.body.successor(first.body));assert_eq!(zero.header.filters,first.header.filters+1);
        assert_eq!(host_read(&h)["header"]["source_total"],1);assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::Adopted(r.clone(),zero)).unwrap();h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held&&h.owner_header_close_pending());
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        // Finite All current differs durably from the absent predicate
        // despite unchanged row membership. Fresh exact Clear removes it.
        let(w,origin)=draw(4,zero);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token=event(2,"table_paged_filter_choices_load");let session=token["catalogue"]["session"].as_u64().unwrap();owner_page(&token);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,0);
        assert!(!v.panel.as_ref().unwrap().all_current); // exact finite prior no-op
        let(w,origin)=draw(5,zero);
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Clear,Instant::now(),true).unwrap().unwrap();
        let payload=event(3,"table_header_offer");let clear:Receipt=serde_json::from_value(payload.clone()).unwrap();assert!(clear.valid());
        assert!(matches!(&clear.action,Action::ClearFilter{column}if column=="i:1"));
        assert_eq!(payload["paged_facet_witness"]["intent"],"clear");assert!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        let _=h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published));
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held); // history cannot release new Clear
        h.owner_header_exchange(Request::Claim(clear.clone())).unwrap();h.owner_header_exchange(Request::Begin(clear.clone())).unwrap();
        owner.columns[0].filter_active=false;owner.columns[0].filter_summary.clear();owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Absent;
        owner.stamp.filters+=1;owner.source_total=1;
        h.owner_header_exchange(Request::Mark(clear.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:clear.clone(),header:owner,body:body(zero.body,false)})).unwrap();
        let restored:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert_eq!(restored.header.filters,zero.header.filters+1);assert_eq!(host_read(&h)["header"]["source_total"],1);
        h.owner_header_exchange(Request::Adopted(clear.clone(),restored)).unwrap();h.owner_header_exchange(Request::Finish(clear.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(clear,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.lock().unwrap().len(),4);assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::RetireAt(scope,restored)).unwrap();assert!(!h.owner_header_close_pending());
    }


    #[test]
    fn finite_root_long_live_receipt_successor_and_old_ack_actual_worker(){
        use serde_json::json;
        use crate::owner_header::facet_paged_model::wire::{PagedGesture,PagedQuery,WitnessIntent};
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let mut owner=paged_profile();
        let mut fp=serde_json::to_value(owner.columns[0].inline_filter.as_ref().unwrap()).unwrap();
        fp["paged_values"]["grouping"]="civil_date_ymd_finite".into();fp["paged_values"]["allow_exclude"]=false.into();
        fp["paged_values"]["finite_universe"]=json!([{"kind":"value","value":{"kind":"null"}},{"kind":"day","year":2026,"month":12,"day":28}]);
        owner.columns[0].inline_filter=Some(serde_json::from_value(fp).unwrap());owner.validate().unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
        let p=serde_json::from_value(host_read(&h)["publication"]["identity"].clone()).unwrap();
        let first:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(p)).unwrap();
        let draw=|frame:u64,pair:PairStamp|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let event=|i:usize,kind:&str|{
            let tape=calls.lock().unwrap();assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);serde_json::from_str::<Value>(&tape[i].2).unwrap()
        };
        let key="k".repeat(64);let search="\u{6c49}".repeat(100);
        let owner_page=|token:&Value,search_only:bool|{
            paged_exchange(&h,"begin",json!({"token":token})).unwrap();
            let year=json!({"key":key,"selector":{"kind":"year","year":2026},"caption":search,"enabled":true,"whole_subtree":true,"row_count":0});
            let nodes=if search_only{vec![year]}else{vec![json!({"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":1}),year]};
            let data=json!({"total":nodes.len(),"nodes":nodes,"next_cursor":null,"complete":true});
            paged_exchange(&h,"resolve",json!({"token":token,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
            paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();p
        };
        let (_endpoint,client)=client(&h);let(w,origin)=draw(1,first);
        client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();let token=event(0,"table_paged_filter_choices_load");
        let session=token["catalogue"]["session"].as_u64().unwrap();owner_page(&token,false);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert!(v.page.is_some()&&!v.action_held&&v.panel.as_ref().unwrap().all_current);
        let(w,origin)=draw(2,first);client.owner_paged_query(scope.clone(),origin,w,session,v.revision,PagedQuery::Search(search.clone())).unwrap();
        let searched=event(1,"table_paged_filter_choices_load");assert_eq!(searched["query"]["search"],search);
        let pubid=owner_page(&searched,true);
        let v=client.owner_paged_visual(scope.clone()).unwrap();let(w,origin)=draw(3,first);
        client.owner_paged_toggle(scope.clone(),origin,w,session,PagedGesture{page:serde_json::from_value(pubid).unwrap(),
            key:key.clone(),desired:false,revision:v.revision}).unwrap();
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,1);
        assert!(v.panel.as_ref().unwrap().all_current);
        assert_eq!(calls.lock().unwrap().len(),2); // real branch was local draft only
        let(w,origin)=draw(4,first);
        assert!(client.owner_paged_action(scope.clone(),origin,w,session,v.revision-1,WitnessIntent::Selection,Instant::now(),true).is_err());
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Selection,Instant::now(),true).unwrap().unwrap();
        let event_receipt=event(2,"table_header_offer");let r:Receipt=serde_json::from_value(event_receipt.clone()).unwrap();assert!(r.valid()&&r.paged_facet_witness.is_some()&&r.facet_witness.is_none());
        assert_eq!(event_receipt["paged_facet_witness"]["intent"],"selection");
        assert_eq!(event_receipt["paged_facet_witness"]["draft_revision"],1);
        let gestures=event_receipt["paged_facet_witness"]["gestures"].as_array().unwrap();assert_eq!(gestures.len(),1);
        assert_eq!(gestures[0]["key"],key);assert_eq!(gestures[0]["publication"]["token"]["query"]["search"],search);
        assert_eq!(event_receipt["action"]["criterion"]["paged_selection"]["mode"],"include");
        assert_eq!(event_receipt["action"]["criterion"]["paged_selection"]["rules"],json!([
            {"selector":{"kind":"value","value":{"kind":"null"}},"include":true}]));
        assert_eq!(host_read(&h)["transaction"]["receipt"],event_receipt);
        let mut wrong=r.clone();wrong.serial+=1;assert!(h.owner_header_exchange(Request::Claim(wrong)).is_err());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        let criterion=match &r.action{Action::ApplyFilter{criterion,..}=>criterion.clone(),_=>panic!("one typed Apply")};
        owner.columns[0].filter_active=true;owner.columns[0].filter_summary="Owner applied finite blank".into();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};
        // Same stable finite profile, legitimately grown U under a new
        // Choices revision/fingerprint while the old exact held proof lives.
        // Both 2026 Days share the existing year marker. Only the blank
        // was selected by the old exact owner receipt.
        let mut next_profile=serde_json::to_value(owner.columns[0].inline_filter.as_ref().unwrap()).unwrap();
        next_profile["paged_values"]["finite_universe"].as_array_mut().unwrap().push(json!({"kind":"day","year":2026,"month":12,"day":29}));
        next_profile["paged_values"]["catalog_revision"]=38.into();next_profile["paged_values"]["catalog_fingerprint"]="b".repeat(64).into();
        owner.columns[0].inline_filter=Some(serde_json::from_value(next_profile).unwrap());
        owner.stamp.filters+=1;owner.stamp.choices+=1;owner.source_total=1;
        let same_rows=body(first.body,false);
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner.clone(),body:same_rows})).unwrap();
        let zero:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(zero.body.successor(first.body));assert_eq!(zero.header.filters,first.header.filters+1);
        assert_eq!(host_read(&h)["header"]["source_total"],1);assert_eq!(zero.header.choices,first.header.choices+1);
        assert_eq!(host_read(&h)["header"]["columns"][0]["inline_filter"]["paged_values"]["finite_universe"].as_array().unwrap().len(),3);
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::Adopted(r.clone(),zero)).unwrap();h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held&&h.owner_header_close_pending());
        h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        // The new pair was published while retaining the actual long proof.
        // Its old terminal cannot release a distinct fresh Clear receipt.
        let(w,origin)=draw(5,zero);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token=event(3,"table_paged_filter_choices_load");let session=token["catalogue"]["session"].as_u64().unwrap();owner_page(&token,false);
        let v=client.owner_paged_visual(scope.clone()).unwrap();assert_eq!(v.draft_revision,0);
        assert!(v.panel.as_ref().unwrap().all_current); // blank-only prior differs from finite all
        let(w,origin)=draw(6,zero);
        let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Clear,Instant::now(),true).unwrap().unwrap();
        let payload=event(4,"table_header_offer");let clear:Receipt=serde_json::from_value(payload.clone()).unwrap();assert!(clear.valid());
        assert!(matches!(&clear.action,Action::ClearFilter{column}if column=="i:1"));
        assert_eq!(payload["paged_facet_witness"]["intent"],"clear");assert!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        let _=h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published));
        assert!(client.owner_paged_visual(scope.clone()).unwrap().action_held); // history cannot release new Clear
        let sc=scope.clone();let (pair_heap,current_heap,old_heap,held_heap)=h.run(move|s|s.owner_headers.finite_test_retained(&sc)).unwrap();
        assert!(pair_heap>0&&old_heap>current_heap&&held_heap>0);
        h.owner_header_exchange(Request::Claim(clear.clone())).unwrap();h.owner_header_exchange(Request::Begin(clear.clone())).unwrap();
        owner.columns[0].filter_active=false;owner.columns[0].filter_summary.clear();owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Absent;
        owner.stamp.filters+=1;owner.source_total=1;
        h.owner_header_exchange(Request::Mark(clear.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:clear.clone(),header:owner,body:body(zero.body,false)})).unwrap();
        let restored:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert_eq!(restored.header.filters,zero.header.filters+1);assert_eq!(host_read(&h)["header"]["source_total"],1);
        h.owner_header_exchange(Request::Adopted(clear.clone(),restored)).unwrap();h.owner_header_exchange(Request::Finish(clear.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(clear,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(calls.lock().unwrap().len(),5);assert!(!client.owner_paged_visual(scope.clone()).unwrap().action_held);
        h.owner_header_exchange(Request::RetireAt(scope,restored)).unwrap();assert!(!h.owner_header_close_pending());
    }

    // Test-only synthetic owner. Its independent typed row domain models the
    // external owner; popup leaves come from the complete protected catalogue,
    // not the target-filtered output rows or currently visible page.
    #[test]
    fn finite_civil_month_refresh_duplicate_and_new_sibling_actual_worker(){
        use serde_json::json;
        use crate::owner_header::FilterCommitted;
        use crate::owner_header::facet_paged_model::{RuleState,wire::{PagedGesture,PagedQuery,WitnessIntent}};
        type SourceRow=(&'static str,u8,u8,&'static str);
        let mut rows:Vec<SourceRow>=vec![("p1",2,28,"Keep"),("p2",2,29,"Keep"),
            ("p3",3,1,"Keep"),("foreign",2,28,"Other")];
        let date=|month:u8,day:u8|json!({"kind":"day","year":2024,"month":month,"day":day});
        let year=json!({"kind":"year","year":2024});
        let month=|m:u8|json!({"kind":"month","year":2024,"month":m});
        let universe=|source:&[SourceRow]|{
            let mut keys:Vec<(u8,u8)>=source.iter().filter(|r|r.3=="Keep").map(|r|(r.1,r.2)).collect();
            keys.sort_unstable();keys.dedup();keys.into_iter().map(|(m,d)|date(m,d)).collect::<Vec<_>>()
        };
        // Explicit independent owner membership: only typed, positive, exact
        // Day keys from the admitted receipt; no production replay helper.
        let visible=|source:&[SourceRow],selected:Option<&[(u8,u8)]>|source.iter()
            .filter(|r|r.3=="Keep"&&selected.is_none_or(|days|days.contains(&(r.1,r.2)))).copied().collect::<Vec<_>>();
        let make_body=|stamp:BodyStamp,selected:&[SourceRow]|{
            let (columns,_)=data(true);
            let rows=selected.iter().map(|r|Row{key:r.0.into(),cells:vec![format!("2024-{:02}-{:02}",r.1,r.2),r.3.into()]}).collect();
            Patch::ReplaceData{expected:stamp.version,source_epoch:stamp.source_epoch,
                snapshot:Snapshot{columns,rows,sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}
        };
        let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
        let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
        let (scope,expected)=host_register(&h);let mut owner=header(true);
        owner.inline_filter_profile=Some(crate::owner_header::FilterProfile::B1);
        owner.columns[0].inline_filter=Some(serde_json::from_value(json!({
            "clear_allowed":true,"committed":{"kind":"absent"},
            "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
            "paged_values":{"grouping":"civil_date_ymd_finite","grouping_id":"s:Z3JvdXA","catalog_revision":37,"catalog_fingerprint":"a".repeat(64),
            "allow_include":true,"allow_exclude":false,"allow_match_none":true,"max_rules":64,"value_kinds":["null","date"],"finite_universe":universe(&rows)}})).unwrap());
        owner.columns[1].filter_active=true;owner.columns[1].filter_summary="Keep".into();
        owner.columns[1].inline_filter=Some(serde_json::from_value(json!({"clear_allowed":true,
            "committed":{"kind":"exact","criterion":{"column":"u:1","operator":"equal","values":[{"kind":"text","value":"Keep"}]}},
            "policy":{"editor":"text","operators":["equal"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"}})).unwrap());
        let protected=serde_json::to_value(&owner.columns[1]).unwrap();
        let check_rows=|ids:&[&str]|{
            // Read the actual current worker-owned immutable body, not the
            // caller's list used to construct the proposed owner's snapshot.
            let actual=h.run(move|s|{let node=s.tree.as_mut().and_then(|t|t.find("Grid",false)).ok_or(crate::UNKNOWN_CONTROL)?;
                let nav=node.data_nav.as_ref().ok_or(crate::UNKNOWN_CONTROL)?;
                Ok(nav.0.rows.iter().map(|r|r.key.clone()).collect::<Vec<_>>())}).unwrap();
            assert_eq!(actual,ids.iter().map(|x|x.to_string()).collect::<Vec<_>>());
            let root=host_read(&h);assert_eq!(root["header"]["source_total"],json!(ids.len()));
            assert_eq!(root["header"]["columns"][1],protected);
            assert_eq!(root["body_value"]["snapshot"]["rows"].as_array().unwrap().iter().map(|r|r["key"].as_str().unwrap()).collect::<Vec<_>>(),ids.to_vec());
        };
        let initial=visible(&rows,None);owner.source_total=initial.len() as u64;owner.validate().unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:make_body(expected,&initial)})).unwrap();
        let adopt=||{let root=host_read(&h);let pair:PairStamp=serde_json::from_value(root["actual"].clone()).unwrap();
            h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(root["publication"]["identity"].clone()).unwrap())).unwrap();pair};
        let first=adopt();check_rows(&["p1","p2","p3"]);assert!(host_read(&h)["transaction"].is_null());
        let draw=|frame:u64,pair:PairStamp|{let sc=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};
            let origin=s.stamp;s.header_drawn(&sc,origin,w)?;Ok((w,origin))}).unwrap()};
        let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
        let event=|i:usize,kind:&str|{let tape=calls.lock().unwrap();assert_eq!(tape.len(),i+1);assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);
            serde_json::from_str::<Value>(&tape[i].2).unwrap()};
        let make_node=|key:&str,selector:Value,count:usize,branch:bool|json!({"key":key,"selector":selector,
            "caption":key,"enabled":true,"whole_subtree":branch,"row_count":count});
        let owner_page=|token:&Value,parent:&Value,source:&[SourceRow]|{
            assert_eq!(&token["query"]["parent"],parent);assert_eq!(token["query"]["search"],"");assert!(token["cursor"].is_null());
            let count=|m:Option<u8>,d:Option<u8>|source.iter().filter(|r|r.3=="Keep"&&m.is_none_or(|m|r.1==m)&&d.is_none_or(|d|r.2==d)).count();
            let nodes=if parent.is_null(){vec![make_node("year:2024",year.clone(),count(None,None),true)]}
                else if parent==&year{vec![make_node("feb",month(2),count(Some(2),None),true),make_node("mar",month(3),count(Some(3),None),true)]}
                else{assert_eq!(*parent,month(2));[27u8,28,29].into_iter().filter_map(|day|{let n=count(Some(2),Some(day));
                    (n>0).then(||make_node(&format!("day:{day}"),date(2,day),n,false))}).collect()};
            paged_exchange(&h,"begin",json!({"token":token})).unwrap();
            let total=nodes.len();paged_exchange(&h,"resolve",json!({"token":token,"page":{"nodes":nodes,"total":total,"next_cursor":null,"complete":true}})).unwrap();
            let p=state()["publication"]["identity"].clone();paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();
            let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();
            assert!(state()["pending"].is_null()&&state()["terminal"].is_null());p
        };
        let (_endpoint,client)=client(&h);
        let visual=||client.owner_paged_visual(scope.clone()).unwrap();
        let(w,origin)=draw(1,first);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token=event(0,"table_paged_filter_choices_load");assert_eq!(token["catalogue"]["catalog_revision"],37);
        let session=token["catalogue"]["session"].as_u64().unwrap();let p=owner_page(&token,&Value::Null,&rows);
        let v=visual();assert_eq!(v.states,vec![("year:2024".to_owned(),RuleState::Included)]);
        let(w,origin)=draw(2,first);client.owner_paged_toggle(scope.clone(),origin,w,session,PagedGesture{page:serde_json::from_value(p.clone()).unwrap(),
            key:"year:2024".into(),desired:false,revision:v.revision}).unwrap();
        let v=visual();assert_eq!(v.states,vec![("year:2024".to_owned(),RuleState::Excluded)]);
        let(w,origin)=draw(3,first);client.owner_paged_query(scope.clone(),origin,w,session,v.revision,PagedQuery::Expand{page:serde_json::from_value(p).unwrap(),key:"year:2024".into()}).unwrap();
        let p=owner_page(&event(1,"table_paged_filter_choices_load"),&year,&rows);
        let v=visual();assert_eq!(v.states,vec![("feb".to_owned(),RuleState::Excluded),("mar".to_owned(),RuleState::Excluded)]);
        let(w,origin)=draw(4,first);client.owner_paged_toggle(scope.clone(),origin,w,session,PagedGesture{page:serde_json::from_value(p).unwrap(),
            key:"feb".into(),desired:true,revision:v.revision}).unwrap();
        let v=visual();assert_eq!(v.states,vec![("feb".to_owned(),RuleState::Included),("mar".to_owned(),RuleState::Excluded)]);
        assert_eq!(v.draft_revision,2);assert_eq!(calls.lock().unwrap().len(),2);check_rows(&["p1","p2","p3"]);assert!(host_read(&h)["transaction"].is_null());
        let(w,origin)=draw(5,first);let permit=client.owner_paged_action(scope.clone(),origin,w,session,v.revision,WitnessIntent::Selection,Instant::now(),true).unwrap().unwrap();
        let payload=event(2,"table_header_offer");let r:Receipt=serde_json::from_value(payload.clone()).unwrap();assert!(r.valid());
        assert_eq!(payload["paged_facet_witness"]["intent"],"selection");
        assert_eq!(payload["paged_facet_witness"]["draft_revision"],2);
        let g=payload["paged_facet_witness"]["gestures"].as_array().unwrap();assert_eq!(g.len(),2);
        assert_eq!(g[0]["key"],"year:2024");assert_eq!(g[0]["desired"],false);assert_eq!(g[1]["key"],"feb");assert_eq!(g[1]["desired"],true);
        let predicate=&payload["action"]["criterion"]["paged_selection"];
        assert_eq!(predicate["mode"],"include");
        assert_eq!(predicate["rules"],json!([{"selector":date(2,28),"include":true},{"selector":date(2,29),"include":true}]));
        let selected=predicate["rules"].as_array().unwrap().iter().map(|rule|{
            let s=&rule["selector"];assert_eq!(s["kind"],"day");assert_eq!(s["year"],2024);assert_eq!(rule["include"],true);
            (u8::try_from(s["month"].as_u64().unwrap()).unwrap(),u8::try_from(s["day"].as_u64().unwrap()).unwrap())
        }).collect::<Vec<_>>();
        assert_eq!(host_read(&h)["transaction"]["receipt"],payload);
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(r.clone())).unwrap();h.owner_header_exchange(Request::Begin(r.clone())).unwrap();
        let criterion=match &r.action{Action::ApplyFilter{column,criterion}=>{assert_eq!(column,"i:1");criterion.clone()},_=>panic!("month Apply")};
        owner.columns[0].filter_active=true;owner.columns[0].filter_summary="February exact".into();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
        let committed=serde_json::to_value(&owner.columns[0].inline_filter.as_ref().unwrap().committed).unwrap();
        owner.stamp.filters+=1;let eligible=visible(&rows,Some(&selected));owner.source_total=eligible.len() as u64;
        h.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:owner.clone(),body:make_body(first.body,&eligible)})).unwrap();
        let applied:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        h.owner_header_exchange(Request::Adopted(r.clone(),applied)).unwrap();h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(visual().action_held);h.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        assert!(!visual().action_held);check_rows(&["p1","p2"]);
        let retained=host_read(&h)["transaction"].clone();assert_eq!(retained["phase"],"terminal");assert_eq!(retained["receipt"],payload);
        assert_eq!(calls.lock().unwrap().len(),3);
        // Independent later owner data refresh (not an Apply side effect):
        // same selected day p4 survives; new distinct neighbor p5 does not.
        rows.extend([("p4",2,28,"Keep"),("p5",2,27,"Keep")]);
        let mut profile=serde_json::to_value(owner.columns[0].inline_filter.as_ref().unwrap()).unwrap();
        assert_eq!(profile["committed"],committed);
        profile["paged_values"]["finite_universe"]=json!(universe(&rows));
        profile["paged_values"]["catalog_revision"]=38.into();profile["paged_values"]["catalog_fingerprint"]="b".repeat(64).into();
        owner.columns[0].inline_filter=Some(serde_json::from_value(profile).unwrap());
        owner.stamp.choices+=1;let eligible=visible(&rows,Some(&selected));owner.source_total=eligible.len() as u64;
        h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:applied,header:owner.clone(),body:make_body(applied.body,&eligible)})).unwrap();
        let fresh=adopt();assert_eq!(fresh.header.filters,applied.header.filters);assert_eq!(fresh.header.choices,applied.header.choices+1);
        assert!(fresh.body.successor(applied.body));assert_eq!(fresh.header.source,applied.header.source);assert_eq!(fresh.header.columns,applied.header.columns);assert_eq!(fresh.header.order,applied.header.order);assert_eq!(host_read(&h)["header"]["columns"][0]["inline_filter"]["committed"],committed);
        assert_eq!(host_read(&h)["header"]["columns"][0]["inline_filter"]["paged_values"]["finite_universe"],json!([date(2,27),date(2,28),date(2,29),date(3,1)]));
        check_rows(&["p1","p2","p4"]);assert_eq!(calls.lock().unwrap().len(),3);assert_eq!(host_read(&h)["transaction"],retained);
        let(w,origin)=draw(6,fresh);client.owner_paged_open(scope.clone(),origin,w,"i:1".into()).unwrap();
        let token=event(3,"table_paged_filter_choices_load");assert_eq!(token["catalogue"]["catalog_revision"],38);
        assert_eq!(token["catalogue"]["catalog_fingerprint"],"b".repeat(64));let next=token["catalogue"]["session"].as_u64().unwrap();assert_ne!(next,session);
        let p=owner_page(&token,&Value::Null,&rows);let v=visual();
        assert_eq!(v.draft_revision,0);assert_eq!(v.states,vec![("year:2024".to_owned(),RuleState::Mixed)]);
        let(w,origin)=draw(7,fresh);client.owner_paged_query(scope.clone(),origin,w,next,v.revision,PagedQuery::Expand{page:serde_json::from_value(p).unwrap(),key:"year:2024".into()}).unwrap();
        let p=owner_page(&event(4,"table_paged_filter_choices_load"),&year,&rows);let v=visual();
        assert_eq!(v.states,vec![("feb".to_owned(),RuleState::Mixed),("mar".to_owned(),RuleState::Excluded)]);
        let(w,origin)=draw(8,fresh);client.owner_paged_query(scope.clone(),origin,w,next,v.revision,PagedQuery::Expand{page:serde_json::from_value(p).unwrap(),key:"feb".into()}).unwrap();
        owner_page(&event(5,"table_paged_filter_choices_load"),&month(2),&rows);let v=visual();
        assert_eq!(v.states,vec![("day:27".to_owned(),RuleState::Excluded),("day:28".to_owned(),RuleState::Included),("day:29".to_owned(),RuleState::Included)]);
        let panel=v.panel.as_ref().unwrap();assert!(panel.clear&&v.draft_revision==0);
        assert_eq!(panel.nodes.iter().map(|n|(n.key.as_str(),n.count)).collect::<Vec<_>>(),vec![("day:27",Some(1)),("day:28",Some(2)),("day:29",Some(1))]);
        check_rows(&["p1","p2","p4"]);assert_eq!(calls.lock().unwrap().len(),6);assert_eq!(host_read(&h)["transaction"],retained);
        let(w,origin)=draw(9,fresh);let permit=client.owner_paged_action(scope.clone(),origin,w,next,v.revision,WitnessIntent::Clear,Instant::now(),true).unwrap().unwrap();
        let payload=event(6,"table_header_offer");let clear:Receipt=serde_json::from_value(payload.clone()).unwrap();
        assert!(clear.valid()&&matches!(&clear.action,Action::ClearFilter{column}if column=="i:1"));
        assert_eq!(payload["paged_facet_witness"]["intent"],"clear");assert!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
        assert!(client.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
        h.owner_header_exchange(Request::Claim(clear.clone())).unwrap();h.owner_header_exchange(Request::Begin(clear.clone())).unwrap();
        owner.columns[0].filter_active=false;owner.columns[0].filter_summary.clear();
        owner.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Absent;
        owner.stamp.filters+=1;let restored_rows=visible(&rows,None);owner.source_total=restored_rows.len() as u64;
        h.owner_header_exchange(Request::Mark(clear.clone(),Effect::Committed)).unwrap();
        h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:clear.clone(),header:owner,body:make_body(fresh.body,&restored_rows)})).unwrap();
        let restored:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();
        assert_eq!(restored.header.filters,fresh.header.filters+1);assert_eq!(restored.header.choices,fresh.header.choices);assert!(restored.body.successor(fresh.body));
        h.owner_header_exchange(Request::Adopted(clear.clone(),restored)).unwrap();h.owner_header_exchange(Request::Finish(clear.clone(),Effect::Committed,ViewResult::Published)).unwrap();
        h.owner_header_exchange(Request::Finish(clear,Effect::Committed,ViewResult::Published)).unwrap();
        assert_eq!(host_read(&h)["header"]["columns"][0]["inline_filter"]["committed"],json!({"kind":"absent"}));
        check_rows(&["p1","p2","p3","p4","p5"]);assert_eq!(calls.lock().unwrap().len(),7);
        let terminal=host_read(&h)["transaction"].clone();assert_eq!(terminal["phase"],"terminal");assert_eq!(terminal["receipt"],payload);
        assert!(!visual().action_held);let _=draw(10,restored);assert_eq!(host_read(&h)["actual"],json!(restored));
        h.owner_header_exchange(Request::RetireAt(scope,restored)).unwrap();assert!(!h.owner_header_close_pending());
    }

}
