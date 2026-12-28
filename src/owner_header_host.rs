// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual worker/GUI bridge for the opt-in integrated header. One registered
//! owner per host in the bounded root-only slice.
use super::{State,RuneHost,ViewStamp};
use crate::{Code,BUSY,HOST_ERROR,STALE,UNKNOWN_CONTROL,UNSUPPORTED};
use crate::owner_cell::{Capabilities,NativeLease};
use crate::owner_header::{Action,BodyStamp,Drawn,Instance,Receipt,Scope};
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
    fn header_request(&mut self,r:Request,thread:ThreadId,callback:bool,now:Instant)->Result<(ResultWire,bool),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        if !r.read_only()&&(callback||self.detail_lane_busy()){return Err(BUSY)}
        // Root retirement requires explicit child/catalogue disable even when
        // collapsed; query-only operations never retire the detail branch.
        if self.detail_lane_active()&&matches!(&r,Request::RetireAt(..)|Request::RetirePublication(..)|Request::AbortRegistration(..)){return Err(BUSY)}
        match &r{
            Request::Claim(receipt)|Request::Begin(receipt)=>{
                self.header_other_idle()?;
                let l=self.header_live_lease(&receipt.scope.instance.root)?;
                self.owner_headers.check_offer_native(receipt,l,self.stamp.epoch)?;
            }
            _=>{}
        }
        // A positive adoption/finish must wake an otherwise idle surface.
        // The epoch changes only after status succeeded; no Drawn predicted.
        let cap_before=self.owner_headers.terminal_capacity_exhausted();
        let wake_ready=match &r{
            Request::AdoptAt(_)=>true,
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
        let r=match r{Request::Detail(d)=>return self.detail_wire_request(d),Request::Facet(f)=>return self.facet_wire_request(f),r=>r};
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
    pub(crate) fn owner_header_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<(),Code>{
        self.deliver_header_offer(scope,origin,w,a,arrival,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))
    }
    pub(crate) fn owner_facet_offer_action(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:crate::owner_header::facet::FacetWitness,arrival:Instant)->Result<(),Code>{
        self.deliver_header_offer_with_facet(scope,origin,w,a,Some(witness),arrival,false,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA)).map(|_|())
    }
    fn deliver_header_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant,encode:impl FnOnce(&Receipt)->Result<String,Code>)->Result<(),Code>{
        self.deliver_header_offer_with_facet(scope,origin,w,a,None,arrival,false,encode).map(|_|())
    }
    pub(crate) fn owner_header_pointer_offer(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let r=self.deliver_header_offer_with_facet(scope,origin,w,a,None,arrival,true,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))?;
        Ok(crate::owner_header::HeaderReleasePermit::delivered(&r,w))
    }
    pub(crate) fn owner_facet_pointer_offer_action(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:crate::owner_header::facet::FacetWitness,arrival:Instant)->Result<crate::owner_header::HeaderReleasePermit,Code>{
        let r=self.deliver_header_offer_with_facet(scope,origin,w,a,Some(witness),arrival,true,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA))?;
        Ok(crate::owner_header::HeaderReleasePermit::delivered(&r,w))
    }
    fn deliver_header_offer_with_facet(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:Action,witness:Option<crate::owner_header::facet::FacetWitness>,arrival:Instant,pointer_release:bool,encode:impl FnOnce(&Receipt)->Result<String,Code>)->Result<Receipt,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        // NO_CALLBACK is known before mint; all emit failures happen before
        // calling foreign code (EventTarget creates its CStrings first).
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();
        let r=e.queue.run(move|s|if pointer_release{
            s.header_native_offer_proof(&scope,origin,w)?;
            match witness{Some(witness)=>s.owner_headers.offer_facet_pointer(&scope,w,a,witness,arrival),None=>s.owner_headers.offer_pointer(&scope,w,a,arrival)}
        }else{match witness{Some(witness)=>s.header_facet_offer(&scope,origin,w,a,witness,arrival),None=>s.header_offer(&scope,origin,w,a,arrival)}})?;
        let delivery=encode(&r).and_then(|payload|e.events.emit(&name,"table_header_offer",&payload));
        if let Err(code)=delivery{
            e.queue.run(move|s|s.mutate_if(false,|s|s.owner_headers.reject_undelivered(&r).map(|changed|((),changed))))?;
            return Err(code)
        }
        Ok(r)
    }
}
#[cfg(all(test,windows,target_pointer_width="64"))]
mod tests{
    mod detail_tests { include!("owner_header_detail_host_tests.rs"); }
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
        let c=|key:&str,vis|HeaderColumn{key:key.into(),caption:"same".into(),visible:vis,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:120.,inline_filter:None};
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

}
