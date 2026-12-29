// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual worker route behind the existing tagged owner-header
//! exchange. Enable requires actual retained root visual capability from
//! the real painted renderer; no test latch or fabricated business Drawn.
use super::{State,RuneHost,NativeCellScope,reserve_generation,DOCUMENT_GENERATIONS};
use super::ViewStamp;
use crate::{Code,STALE,BUSY,UNSUPPORTED,HOST_ERROR,INVALID_SCHEMA};
use crate::owner_header::{Scope,detail_tree_model::{actor::{self,Actor,RootView,Reply,HostLeafReceipt,HostLeafProof,NativeLeafUp,NativeLeafEdge},wire::{Request,leaf_wire::LiveRequest}}};
use crate::owner_header::{PairStamp,Drawn,detail_tree_model::{Parent,Token,visual::{Intent,IntentKind,LeafIntent}}};
use crate::owner_header_wire::ResultWire;
use std::{thread::ThreadId,sync::atomic::Ordering};
// Actual fixed descriptor of owned callback and its three exact C strings.
// Payload/name/kind byte capacities are counted separately by the C2 core.
pub(crate) fn c2_prepared_event_control_bytes()->usize{std::mem::size_of::<super::PreparedEvent>()}
/// Internal renderer observation, not part of the public root wire.
/// This Drawn shape does NOT enter the ordinary business marker ledger.
#[derive(Clone,Debug)]
pub(crate) struct RendererReady{pub(crate) scope:Scope,pub(crate) drawn:Drawn,pub(crate) header:std::sync::Arc<crate::owner_header::HeaderRender>}
#[derive(Clone,Debug)]
pub(super) struct RendererFrame{origin:ViewStamp,native:NativeCellScope,frame:u64,ready:Option<RendererReady>}
impl State{
    fn c2_projection(&mut self,scope:&Scope,thread:ThreadId,exclusive:bool)->Result<RootView,Code>{
        let name=&scope.instance.root;let lease=self.header_live_lease(name)?;
        self.owner_headers.check_bound_native(scope,Some(lease),self.stamp.epoch)?;
        if lease.thread!=thread||!self.owner_cells.header_only(name)||!self.owner_cells.window_source_certain(name){return Err(STALE)}
        let spec=self.cell_spec(name)?;let raw=self.owner_cells.view(name)?;
        if exclusive{actor::root_view(&self.owner_headers,scope,lease,spec,&raw)}else{actor::root_projection(&self.owner_headers,scope,lease,spec,&raw)}
    }
    fn c2_current(&mut self,scope:&Scope,thread:ThreadId)->Result<RootView,Code>{self.c2_projection(scope,thread,true)}
    // No release/native path may pretend a registered passive actor already
    // has visible branch placement, marker hit or child interaction.
    // Real actor status transition only, never on a Get. Exact topology
    // change invalidates placement geometry once, not per mounted child.
    fn c2_publish(&mut self,scope:&Scope,thread:ThreadId)->bool{
        let active=self.owner_detail_tree.as_ref().is_some_and(|a|a.scope()==scope&&a.active());
        let next=if active{
            self.c2_current(scope,thread).ok().and_then(|v|self.owner_detail_tree.as_ref()?.projection(&self.owner_headers,&v).ok().flatten())
        }else{None};
        let Some(n)=self.tree.as_mut().and_then(|t|t.find(&scope.instance.root,false))else{return false};
        if n.data_nav.as_ref().and_then(|x|x.0.owner_header.as_ref()).is_none_or(|h|h.scope!=*scope){return false}
        let prior=n.owner_detail_tree_view.as_ref();
        if n.owner_detail_tree_blocked==active&&(prior.zip(next.as_ref()).is_some_and(|(a,b)|a.same(b))||prior.is_none()&&next.is_none()){return false}
        let layout=prior.zip(next.as_ref()).is_none_or(|(a,b)|!a.same_layout(b));
        n.owner_detail_tree_blocked=active;
        n.owner_detail_tree_view=next.map(std::sync::Arc::new);
        if layout{self.invalidate_geometry();}
        true
    }
    // Same actual borrowed native identity and worker view as the renderer.
    // Out-of-order frames cannot restore or erase a newer valid observation.
    fn c2_observe_renderer(&mut self,origin:ViewStamp,native:NativeCellScope,frame:u64,proposal:Option<RendererReady>,thread:ThreadId)->Result<bool,Code>{
        if self.stamp!=origin||self.cell_native!=Some(native)||native.thread!=thread||frame==0{return Err(STALE)}
        if self.owner_detail_tree_renderer.as_ref().is_some_and(|p|p.native.session==native.session&&p.native.attachment==native.attachment&&p.frame>=frame){return Err(STALE)}
        let ready=if let Some(r)=proposal.filter(|r|native.interactive&&r.drawn.frame==frame&&r.drawn.lease.interactive&&r.drawn.lease.thread==thread&&
            self.owner_detail_tree.as_ref().is_none_or(|a|!a.active())){
            self.c2_current(&r.scope,thread).ok().filter(|v|v.pair==r.drawn.pair&&v.lease==r.drawn.lease&&
                v.spec.owner_header.as_ref().is_some_and(|h|std::sync::Arc::ptr_eq(h,&r.header))).map(|_|r)
        }else{None};
        let positive=ready.is_some();
        // Definitive actual negative frame also replaces an old readiness;
        // never let a covered/inactive frame inherit an earlier successful one.
        self.owner_detail_tree_renderer=Some(RendererFrame{origin,native,frame,ready});
        Ok(positive)
    }
    pub(super) fn c2_retire_renderer_observation(&mut self){
        if let Some(p)=self.owner_detail_tree_renderer.as_mut(){p.ready=None}
    }
    fn c2_renderer_ready(&self,scope:&Scope)->Option<RendererReady>{
        let p=self.owner_detail_tree_renderer.as_ref()?;
        let r=p.ready.as_ref()?;
        (p.origin==self.stamp&&Some(p.native)==self.cell_native&&p.native.interactive&&
            r.scope==*scope&&r.drawn.frame==p.frame).then(||r.clone())
    }
    pub(super) fn c2_dispatch(&mut self,r:Request,thread:ThreadId,callback:bool)->Result<Reply,Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        if callback{return Err(BUSY)}
        let scope=r.root_scope().clone();self.owner_headers.check_thread(&scope,thread)?;
        r.validate()?;
        let enable=matches!(&r,Request::Enable{..});
        if enable{
            if self.owner_detail_tree.as_ref().is_some_and(|a|a.active()){return Err(BUSY)}
            let Request::Enable{expected,relations,..}=r else{unreachable!()};
            let ready=self.c2_renderer_ready(&scope).ok_or(UNSUPPORTED)?;
            if ready.drawn.pair!=expected{return Err(STALE)}
            self.header_other_idle()?;
            if self.owner_detail.is_some(){return Err(BUSY)}
            let view=self.c2_current(&scope,thread)?;
            if !view.lease.interactive||view.pair!=expected||ready.drawn.lease!=view.lease||
                view.spec.owner_header.as_ref().is_none_or(|h|!std::sync::Arc::ptr_eq(h,&ready.header)){return Err(STALE)}
            if self.owner_detail_tree.as_ref().is_some_and(|a|a.scope()==&scope){
                self.owner_detail_tree.as_mut().unwrap().enable(&mut self.owner_headers,&view,relations)?;
            }else{
                self.owner_detail_tree=Some(Actor::new(&mut self.owner_headers,&view,relations)?);
            }
            // One observed frame is a registry admission, not reusable after
            // disable or another root/view/native boundary.
            if let Some(p)=self.owner_detail_tree_renderer.as_mut(){p.ready=None}
            return Ok(Reply::Status)
        }
        if self.owner_detail_tree.as_ref().is_none_or(|a|a.scope()!=&scope){
            return if matches!(&r,Request::State{..}){actor::disabled_state(scope.clone(),self.c2_projection(&scope,thread,false)?.pair)}else{Err(STALE)}
        }
        // Positive read stages reattest actual live root/raw/node. Negative
        // cleanup and readback keep their exact retained owner identity even
        // while focus/geometry or source changed. Resolve failure is sent to
        // actor, which spends only the exact returned-response terminal.
        let current=if matches!(&r,Request::State{..})&&self.owner_detail_tree.as_ref().is_some_and(|a|!a.active()){
            self.c2_projection(&scope,thread,false)
        }else if matches!(&r,Request::State{..}|Request::Rebind{..}|Request::BeginRead{..}|Request::Resolve{..}|Request::Adopt{..}){
            self.c2_current(&scope,thread)
        }else{Err(STALE)};
        let mut tree=self.tree.as_mut();
        let allocate=move|floor:u64|{
            let generation=reserve_generation(&DOCUMENT_GENERATIONS)?;
            // Native/root owner source incarnation may exceed the current
            // document allocator. Reserve actual monotonically above both.
            let source=DOCUMENT_GENERATIONS.try_update(Ordering::Relaxed,Ordering::Relaxed,|last|last.max(floor).checked_add(1))
                .map(|last|last.max(floor)+1).map_err(|_|crate::OUT_OF_RANGE)?;
            let name=format!("__rune_c2_private_{generation}");
            if tree.as_deref_mut().and_then(|t|t.find(&name,false)).is_some(){return Err(INVALID_SCHEMA)}
            Ok((generation,source,name))
        };
        self.owner_detail_tree.as_mut().unwrap().request(&mut self.owner_headers,r,current,allocate)
    }
    pub(super) fn c2_dispatch_v2(&mut self,r:LiveRequest,thread:ThreadId,callback:bool)->Result<Reply,Code>{
        if callback{return Err(BUSY)}
        let scope=r.root_scope().clone();self.owner_headers.check_thread(&scope,thread)?;
        if r.is_enable(){
            if self.owner_detail_tree.as_ref().is_some_and(|a|a.active()||a.scope()==&scope&&!a.live_v2()){return Err(BUSY)}
            let(_,expected,relations)=r.enable_parts()?;
            let ready=self.c2_renderer_ready(&scope).ok_or(UNSUPPORTED)?;
            if ready.drawn.pair!=expected{return Err(STALE)}
            self.header_other_idle()?;if self.owner_detail.is_some(){return Err(BUSY)}
            let view=self.c2_current(&scope,thread)?;
            if !view.lease.interactive||view.pair!=expected||ready.drawn.lease!=view.lease||
                view.spec.owner_header.as_ref().is_none_or(|h|!std::sync::Arc::ptr_eq(h,&ready.header)){return Err(STALE)}
            if let Some(a)=self.owner_detail_tree.as_mut().filter(|a|a.scope()==&scope){
                a.enable_live_v2(&mut self.owner_headers,&view,relations,thread)?;
            }else{self.owner_detail_tree=Some(Actor::new_live_v2(&mut self.owner_headers,&view,relations,thread)?);}
            if let Some(p)=self.owner_detail_tree_renderer.as_mut(){p.ready=None}
            return Ok(Reply::Status)
        }
        if self.owner_detail_tree.as_ref().is_none_or(|a|a.scope()!=&scope){
            return if r.is_state(){Actor::live_disabled_state(&scope,self.c2_projection(&scope,thread,false)?.pair)}else{Err(STALE)}
        }
        if self.owner_detail_tree.as_ref().is_none_or(|a|!a.live_v2()){return Err(STALE)}
        let current=if r.is_state()&&self.owner_detail_tree.as_ref().is_some_and(|a|!a.active()){
            self.c2_projection(&scope,thread,false)
        }else{self.c2_current(&scope,thread)};
        let mut tree=self.tree.as_mut();
        let allocate=move|floor:u64|{
            let generation=reserve_generation(&DOCUMENT_GENERATIONS)?;
            let source=DOCUMENT_GENERATIONS.try_update(Ordering::Relaxed,Ordering::Relaxed,|last|last.max(floor).checked_add(1))
                .map(|last|last.max(floor)+1).map_err(|_|crate::OUT_OF_RANGE)?;
            let name=format!("__rune_c2_private_{generation}");
            if tree.as_deref_mut().and_then(|t|t.find(&name,false)).is_some(){return Err(INVALID_SCHEMA)}
            Ok((generation,source,name))
        };
        self.owner_detail_tree.as_mut().unwrap().request_live(&mut self.owner_headers,r,current,thread,allocate)
    }
    fn c2_leaf_marker_current(&mut self,root:&Scope,origin:ViewStamp,w:Drawn,intent:&LeafIntent)->Result<RootView,Code>{
        if self.stamp!=origin||!w.lease.interactive{return Err(STALE)}
        let v=self.c2_current(root,w.lease.thread)?;
        if v.pair!=w.pair||v.lease!=w.lease{return Err(STALE)}
        self.owner_headers.detail_drawn_matches(root,w)?;
        let a=self.owner_detail_tree.as_ref().filter(|a|a.scope()==root&&a.live_v2()).ok_or(STALE)?;
        let p=a.projection(&self.owner_headers,&v)?.ok_or(STALE)?;
        let n=self.tree.as_mut().and_then(|t|t.find(&root.instance.root,false)).ok_or(STALE)?;
        if !n.owner_detail_tree_view.as_ref().is_some_and(|live|live.same(&p)&&live.current_leaf(intent)){return Err(STALE)}
        Ok(v)
    }
    // Exact retained native marker and current root Drawn admission.
    // Child private Pair/occurrence is exact in the actor. No fake child
    // Drawn and no raw positive load operation.
    fn c2_marker_current(&mut self,root:&Scope,origin:ViewStamp,w:Drawn,intent:&Intent)->Result<(),Code>{
        if self.stamp!=origin{return Err(STALE)}
        let v=self.c2_current(root,w.lease.thread)?;
        if v.pair!=w.pair||v.lease!=w.lease||!w.lease.interactive{return Err(STALE)}
        self.owner_headers.detail_drawn_matches(root,w)?;
        let actor=self.owner_detail_tree.as_ref().filter(|a|a.scope()==root).ok_or(STALE)?;
        let p=actor.projection(&self.owner_headers,&v)?.ok_or(STALE)?;
        let n=self.tree.as_mut().and_then(|t|t.find(&root.instance.root,false)).ok_or(STALE)?;
        if !n.owner_detail_tree_view.as_ref().is_some_and(|live|live.same(&p)&&live.current(intent)){return Err(STALE)}
        Ok(())
    }
    fn c2_mint(&mut self,root:&Scope,origin:ViewStamp,w:Drawn,parent:Parent,expected:PairStamp,row:&str,slot:&str,intent:Option<&Intent>)->Result<Token,Code>{
        if let Some(i)=intent{
            if i.kind!=IntentKind::Expand||i.parent!=parent||i.expected!=expected||i.relation.occurrence!=row||i.relation.slot!=slot{return Err(STALE)}
            self.c2_marker_current(root,origin,w,i)?;
        }else if !cfg!(test){return Err(UNSUPPORTED)}
        if self.stamp!=origin{return Err(STALE)}
        let view=self.c2_current(root,w.lease.thread)?;
        if view.pair!=w.pair||view.lease!=w.lease||!view.lease.interactive{return Err(STALE)}
        self.owner_headers.detail_drawn_matches(root,w)?;
        let actor=self.owner_detail_tree.as_mut().filter(|a|a.scope()==root).ok_or(STALE)?;
        if actor.live_v2(){
            if intent.is_none_or(|i|i.version!=2){return Err(STALE)}
            actor.live_mint_read(&mut self.owner_headers,&view,parent,expected,row,slot)
        }else{actor.mint(&mut self.owner_headers,&view,parent,expected,row,slot)}
    }
    fn c2_issued_current(&mut self,token:&Token,origin:ViewStamp,w:Drawn)->Result<(),Code>{
        if self.stamp!=origin{return Err(STALE)}
        let view=self.c2_current(&token.root,w.lease.thread)?;
        if view.pair!=w.pair||view.lease!=w.lease||!view.lease.interactive{return Err(STALE)}
        self.owner_headers.detail_drawn_matches(&token.root,w)?;
        let actor=self.owner_detail_tree.as_mut().filter(|d|d.scope()==&token.root).ok_or(STALE)?;
        if actor.live_v2(){actor.live_issued_read(&mut self.owner_headers,&view,token)}
        else{actor.issued_current(&mut self.owner_headers,&view,token)}
    }
}
impl RuneHost{
    // Test helpers use the actual same root parser/dispatch rather than the
    // earlier detached envelope. No test-export or alternative writer.
    #[cfg(test)]
    pub(crate) fn c2_exchange_bytes(&self,bytes:&[u8])->Result<Reply,Code>{
        match self.owner_header_exchange(crate::owner_header_wire::parse(bytes)?)?{
            ResultWire::Read(b)=>Ok(Reply::Read(b)),ResultWire::Status=>Ok(Reply::Status),_=>Err(HOST_ERROR)
        }
    }
    pub(crate) fn detail_tree_wire_request(&self,r:Request)->Result<ResultWire,Code>{
        let read=r.read_only();
        match self.c2_exchange(r)?{
            Reply::Status if !read=>Ok(ResultWire::Status),
            Reply::Read(b) if read=>Ok(ResultWire::Read(b)),
            _=>Err(HOST_ERROR),
        }
    }
    pub(crate) fn detail_tree_v2_wire_request(&self,r:LiveRequest)->Result<ResultWire,Code>{
        let thread=std::thread::current().id();let callback=super::in_callback();
        if callback||self.owner_source_thread!=thread{return Err(BUSY)}
        let read=r.read_only();let queue=self.queue.clone();
        let reply=self.run(move|s|{
            if r.is_enable(){queue.owner_header_possible.store(true,Ordering::Release)}
            let scope=r.root_scope().clone();
            let write=!read&&s.owner_headers.check_thread(&scope,thread).is_ok();
            let result=s.mutate_if(false,|s|{
                let reply=s.c2_dispatch_v2(r,thread,false);
                let changed=write&&s.c2_publish(&scope,thread);Ok((reply,changed))
            });
            queue.owner_header_possible.store(!s.headers_can_detach(),Ordering::Release);result?
        })?;
        match reply{Reply::Status if !read=>Ok(ResultWire::Status),Reply::Read(b)if read=>Ok(ResultWire::Read(b)),_=>Err(HOST_ERROR)}
    }
    fn c2_exchange(&self,r:Request)->Result<Reply,Code>{
        let thread=std::thread::current().id();let callback=super::in_callback();let queue=self.queue.clone();
        self.run(move|s|{
            // Publish real immutable passive branch projection only on an exact
            // actor change; no fabricated Drawn.
            if matches!(&r,Request::Enable{..}){queue.owner_header_possible.store(true,Ordering::Release)}
            let scope=r.root_scope().clone();let write=!r.read_only()&&!callback&&s.owner_headers.check_thread(&scope,thread).is_ok();
            let result=s.mutate_if(false,|s|{
                let reply=s.c2_dispatch(r,thread,callback);
                let changed=write&&s.c2_publish(&scope,thread);
                Ok((reply,changed))
            });
            queue.owner_header_possible.store(!s.headers_can_detach(),Ordering::Release);result?
        })
    }
}
#[derive(serde::Serialize)]
struct LiveLoad<'a>{version:u16,token:&'a Token}
fn encode_load(t:&Token,version:u16)->Result<String,Code>{
    match version{1=>serde_json::to_string(t),2=>serde_json::to_string(&LiveLoad{version:2,token:t}),_=>return Err(INVALID_SCHEMA)}.map_err(|_|INVALID_SCHEMA)
}
impl super::GuiClient{
    /// Call only after real retained Drawn; never from raw/status parsing.
    pub(crate) fn c2_renderer_observe(&self,origin:ViewStamp,native:NativeCellScope,frame:u64,ready:Option<RendererReady>)->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let thread=std::thread::current().id();
        if super::in_callback()||native.thread!=thread{return Err(STALE)}
        e.queue.run(move|s|s.c2_observe_renderer(origin,native,frame,ready,thread))
    }
    #[cfg(test)]
    pub(crate) fn c2_offer_internal(&self,root:Scope,origin:ViewStamp,w:Drawn,parent:Parent,expected:PairStamp,row:String,slot:String)->Result<(),Code>{
        self.c2_deliver_internal(root,origin,w,parent,expected,row,slot,|t|serde_json::to_string(t).map_err(|_|INVALID_SCHEMA))
    }
    #[cfg(test)]
    pub(crate) fn c2_deliver_internal(&self,root:Scope,origin:ViewStamp,w:Drawn,parent:Parent,expected:PairStamp,row:String,slot:String,
        encode:impl FnOnce(&Token)->Result<String,Code>)->Result<(),Code>{
        self.c2_deliver(root,origin,w,parent,expected,row,slot,None,encode)
    }
    pub(crate) fn c2_toggle(&self,root:Scope,origin:ViewStamp,w:Drawn,intent:Intent)->Result<(),Code>{
        if super::in_callback()||w.lease.thread!=std::thread::current().id(){return Err(STALE)}
        match intent.kind.clone(){
            IntentKind::Expand=>{let version=intent.version;self.c2_deliver(root,origin,w,intent.parent.clone(),intent.expected,intent.relation.occurrence.clone(),intent.relation.slot.clone(),Some(intent),|t|encode_load(t,version))},
            kind=>{
                let e=self.0.upgrade().ok_or(HOST_ERROR)?;
                let thread=std::thread::current().id();
                let result=e.queue.run(move|s|s.mutate_if(false,|s|{
                    s.c2_marker_current(&root,origin,w,&intent)?;
                    let reply=if intent.version==2{
                        let v=s.c2_current(&root,thread)?;
                        let d=s.owner_detail_tree.as_mut().filter(|d|d.scope()==&root&&d.live_v2()).ok_or(STALE)?;
                        d.live_toggle(&mut s.owner_headers,&v,&intent)
                    }else{
                        let r=match kind{
                            IntentKind::Cancel(token)=>Request::Cancel{version:1,token},
                            IntentKind::Collapse(publication,current)=>Request::Collapse{version:1,branch:publication.scope.clone(),expected:current,publication},
                            IntentKind::Expand=>unreachable!(),
                        };
                        s.c2_dispatch(r,thread,false)
                    };
                    let changed=s.c2_publish(&root,thread);
                    Ok((reply,changed))
                }))??;
                if matches!(result,Reply::Status){Ok(())}else{Err(HOST_ERROR)}
            }
        }
    }
    pub(crate) fn c2_live_native_edge(&self,session:u64,attachment:u64,tag:u64,e:&crate::RuneEmbedInputV2)->Result<(),Code>{
        // Caller is the same validated strict native packet ingress used by
        // actual embedded dispatch and retained CPU worker tests. Copy only
        // scalar evidence, no pointer/text contents are retained.
        if !matches!(e.input.kind,2|3|4|5|6|7|8|9|10|11|12|13|14|15){return Ok(())}
        let owner=std::thread::current().id();let ep=self.0.upgrade().ok_or(HOST_ERROR)?;
        let edge=NativeLeafEdge{tag,sequence:e.native_sequence,time:e.native_time_ms,kind:e.input.kind,
            origin:e.origin,button:e.button,flags:e.flags,pointer:e.pointer_id,modifiers:e.input.modifiers,code:e.input.code,
            geometry:[e.input.x,e.input.y,e.input.dx,e.input.dy],text_len:e.input.text_len};
        ep.queue.run(move|s|s.mutate_if(false,|s|{
            let Some(scope)=s.owner_detail_tree.as_ref().filter(|a|a.live_v2()&&a.active()).map(|a|a.scope().clone())else{return Ok(((),false))};
            if !s.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment&&n.thread==owner){return Err(STALE)}
            let current=s.c2_current(&scope,owner).ok().map(|v|v.lease);
            let a=s.owner_detail_tree.as_mut().expect("exact live v2");
            let changed=a.live_leaf_native_edge(session,attachment,owner,current,edge);
            // No ordinary HeaderReleasePermit path or synthetic terminal.
            Ok(((),changed))
        }))
    }
    pub(crate) fn c2_leaf_select(&self,root:Scope,origin:ViewStamp,w:Drawn,intent:LeafIntent,tag:u64,sequence:u64,time:u64)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let owner=std::thread::current().id();
        if super::in_callback()||w.lease.thread!=owner{return Err(STALE)}
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let p=HostLeafProof{origin,drawn:w,owner};let up=NativeLeafUp{tag,sequence,time,arrived:std::time::Instant::now()};let scope=root.clone();let exact=intent;
        let Some(r)=e.queue.run(move|s|{
            let v=s.c2_leaf_marker_current(&scope,origin,w,&exact)?;
            let a=s.owner_detail_tree.as_mut().filter(|a|a.scope()==&scope&&a.live_v2()).ok_or(STALE)?;
            a.live_leaf_offer(&mut s.owner_headers,&v,p,exact,up)
        })?else{return Ok(())};
        let cleanup=|r:HostLeafReceipt|e.queue.run(move|s|s.mutate_if(false,|s|{
            let scope=r.root().clone();let current=s.c2_current(&scope,owner);
            let a=s.owner_detail_tree.as_mut().filter(|a|a.scope()==&scope&&a.live_v2()).ok_or(STALE)?;
            let result=match current{Ok(v)=>a.host_leaf_abort_unfired(&mut s.owner_headers,&v,owner,&r),Err(_)=>a.host_leaf_lost(&r)};
            let changed=s.c2_publish(&scope,owner);Ok((result,changed))
        }))?;
        let event=(||{
            let canonical=r.canonical()?;
            let prepared=e.events.prepare(&root.instance.root,"table_detail_tree_leaf_offer",&canonical)?;
            let size=prepared.name.as_bytes_with_nul().len().checked_add(prepared.kind.as_bytes_with_nul().len())
                .and_then(|n|n.checked_add(prepared.payload.as_bytes_with_nul().len())).ok_or(crate::OUT_OF_RANGE)?;
            r.prepared_bytes(canonical.capacity(),size)?;Ok(prepared)
        })();
        let event=match event{Ok(v)=>v,Err(code)=>{cleanup(r)?;return Err(code)}};
        let check=r.clone();
        let arm=e.queue.run(move|s|{
            // After mint the authoritative actor serial/hold advanced, so
            // old projection may not mint a second action. Reattest original
            // actual root and exact current receipt before the one arm.
            if s.stamp!=origin{return Err(STALE)}
            let v=s.c2_current(check.root(),owner)?;
            if v.pair!=w.pair||v.lease!=w.lease||!w.lease.interactive{return Err(STALE)}
            s.owner_headers.detail_drawn_matches(check.root(),w)?;
            let a=s.owner_detail_tree.as_mut().filter(|a|a.scope()==check.root()&&a.live_v2()).ok_or(STALE)?;
            a.live_leaf_arm(&mut s.owner_headers,&v,p,&check)
        });
        if let Err(code)=arm{
            // No fire occurred. Retire the actual prepared C strings before
            // entering unfired cleanup's independent root proof. Existing
            // ambiguous arm custody still stays held by that same cleanup.
            drop(event);cleanup(r)?;return Err(code)
        }
        event.fire();
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let scope=r.root().clone();let v=s.c2_current(&scope,owner);
            let a=s.owner_detail_tree.as_mut().filter(|a|a.scope()==&scope&&a.live_v2()).ok_or(STALE)?;
            let result=match v{Ok(v)=>a.host_leaf_fired(&mut s.owner_headers,&v,owner,&r),Err(_)=>a.host_leaf_lost(&r)};
            let changed=s.c2_publish(&scope,owner);Ok((result,changed))
        }))?
    }
    #[cfg(test)]
    pub(crate) fn c2_deliver_retained_test_marker(&self,root:Scope,origin:ViewStamp,w:Drawn,intent:Intent,
        encode:impl FnOnce(&Token)->Result<String,Code>)->Result<(),Code>{
        self.c2_deliver(root,origin,w,intent.parent.clone(),intent.expected,intent.relation.occurrence.clone(),intent.relation.slot.clone(),Some(intent),encode)
    }
    fn c2_known_undelivered(e:&super::GuiEndpoint,token:Token,thread:ThreadId)->Result<(),Code>{
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let d=s.owner_detail_tree.as_mut().filter(|x|x.scope()==&token.root).ok_or(STALE)?;
            let result=if d.live_v2(){d.live_delivered_read(&mut s.owner_headers,&token,false)}else{d.delivered(&mut s.owner_headers,&token,false)};
            let changed=s.c2_publish(&token.root,thread);
            Ok((result,changed))
        }))?
    }
    fn c2_deliver(&self,root:Scope,origin:ViewStamp,w:Drawn,parent:Parent,expected:PairStamp,row:String,slot:String,
        intent:Option<Intent>,encode:impl FnOnce(&Token)->Result<String,Code>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if super::in_callback()||w.lease.thread!=std::thread::current().id(){return Err(STALE)}
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=root.instance.root.clone();let version=intent.as_ref().map_or(1,|i|i.version);
        let token=e.queue.run(move|s|s.c2_mint(&root,origin,w,parent,expected,&row,&slot,intent.as_ref()))?;
        // prepare/encode is a positive known-pre-delivery boundary. Once fire
        // runs, no guessed undelivered/cancel; exact token remains owed.
        let canonical=encode_load(&token,version);
        let event=canonical.and_then(|canonical|{
            let x=encode(&token)?;
            if x!=canonical{return Err(INVALID_SCHEMA)}
            e.events.prepare(&name,if version==2{"table_detail_tree_v2_load"}else{"table_detail_tree_load"},&canonical)
        });
        let event=match event{
            Ok(ev)=>ev,
            Err(code)=>{
                Self::c2_known_undelivered(&e,token,std::thread::current().id())?;
                return Err(code)
            }
        };
        // The encoder/preparation may have run a real intervening native
        // retirement. Reattest the original earned proof AND exact Issued
        // token immediately before this prepared, infallible callback fire.
        let check=token.clone();
        if let Err(code)=e.queue.run(move|s|s.c2_issued_current(&check,origin,w)){
            Self::c2_known_undelivered(&e,token,std::thread::current().id())?;
            return Err(code)
        }
        event.fire();
        let thread=std::thread::current().id();
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let d=s.owner_detail_tree.as_mut().filter(|x|x.scope()==&token.root).ok_or(STALE)?;
            let result=if d.live_v2(){d.live_delivered_read(&mut s.owner_headers,&token,true)}else{d.delivered(&mut s.owner_headers,&token,true)};
            let changed=s.c2_publish(&token.root,thread);
            Ok((result,changed))
        }))?
    }
}

// Held actual callback plumbing. No production dispatch/event/renderer route.
#[cfg(test)]
use crate::owner_header::{Book,detail_tree_model::actor::{HostLeafIntent,HostLeafObservation}};
#[cfg(test)]
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum HeldLeafEventFault{None,Encode,Prepare}
#[cfg(test)]
impl RuneHost{
    pub(crate) fn leaf_core_test_install(&self,scope:Scope,expected:PairStamp,relations:Vec<crate::owner_header::detail::Relation>)->Result<(),Code>{
        let owner=std::thread::current().id();
        if super::in_callback()||self.owner_source_thread!=owner{return Err(BUSY)}
        self.run(move|s|s.mutate_if(false,|s|{
            if s.owner_detail.is_some()||s.owner_detail_tree.is_some(){return Err(BUSY)}
            let ready=s.c2_renderer_ready(&scope).ok_or(UNSUPPORTED)?;
            s.header_other_idle()?;
            let v=s.c2_current(&scope,owner)?;
            if ready.drawn.pair!=expected||v.pair!=expected||v.lease!=ready.drawn.lease||!v.lease.interactive||
                v.spec.owner_header.as_ref().is_none_or(|h|!std::sync::Arc::ptr_eq(h,&ready.header)){return Err(STALE)}
            s.owner_detail_tree=Some(Actor::new_leaf_core_on(&mut s.owner_headers,&v,relations,owner)?);
            if let Some(x)=s.owner_detail_tree_renderer.as_mut(){x.ready=None}
            // A held core has no visual child projection. No c2_publish or
            // ordinary actionable child marker is synthesized here.
            Ok(((),true))
        }))
    }
    // Private actual owner-turn worker seam for the held typed test fixture.
    // Closure can access only the exact retained actor + root Book/current proof,
    // not arbitrary State or a second authority. Outer callback/wrong thread deny.
    pub(crate) fn leaf_core_test_worker<R:Send+'static>(&self,scope:Scope,
        f:impl FnOnce(&mut Actor,&mut Book,Result<RootView,Code>,ThreadId)->Result<R,Code>+Send+'static)->Result<R,Code>{
        let owner=std::thread::current().id();
        if super::in_callback()||self.owner_source_thread!=owner{return Err(BUSY)}
        self.run(move|s|{
            let current=s.c2_current(&scope,owner);
            let d=s.owner_detail_tree.as_mut().filter(|d|d.scope()==&scope).ok_or(STALE)?;
            f(d,&mut s.owner_headers,current,owner)
        })
    }
}
#[cfg(test)]
impl State{
    fn leaf_core_prefire_root(&mut self,scope:&Scope,p:HostLeafProof)->Result<RootView,Code>{
        if self.stamp!=p.origin||p.owner!=p.drawn.lease.thread{return Err(STALE)}
        let v=self.c2_current(scope,p.owner)?;
        if v.pair!=p.drawn.pair||v.lease!=p.drawn.lease||!p.drawn.lease.interactive{return Err(STALE)}
        self.owner_headers.detail_drawn_matches(scope,p.drawn)?;
        Ok(v)
    }
    fn leaf_core_unfired(&mut self,r:&HostLeafReceipt,owner:ThreadId)->Result<(),Code>{
        let v=self.c2_current(r.root(),owner);
        let d=self.owner_detail_tree.as_mut().filter(|d|d.scope()==r.root()).ok_or(STALE)?;
        match v{Ok(v)=>d.host_leaf_abort_unfired(&mut self.owner_headers,&v,owner,r),Err(_)=>d.host_leaf_lost(r)}
    }
}
#[cfg(test)]
impl super::GuiClient{
    // Actual EventTarget.prepare/fire with exact typed core receipt. Trusted
    // synthetic child ingress only, actual root lease and Drawn verified.
    pub(crate) fn leaf_core_test_deliver(&self,scope:Scope,origin:ViewStamp,w:Drawn,a:HostLeafIntent,
        fault:HeldLeafEventFault,before_arm:impl FnOnce()->Result<HostLeafObservation,Code>)->Result<Option<HostLeafReceipt>,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let owner=std::thread::current().id();
        if super::in_callback()||w.lease.thread!=owner{return Err(STALE)}
        if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let p=HostLeafProof{origin,drawn:w,owner};
        let root=scope.clone();
        let Some(r)=e.queue.run(move|s|{
            let v=s.leaf_core_prefire_root(&scope,p)?;
            let d=s.owner_detail_tree.as_mut().filter(|d|d.scope()==&scope).ok_or(STALE)?;
            d.host_leaf_offer(&mut s.owner_headers,&v,p,a)
        })?else{return Ok(None)};
        let cleanup=|r:HostLeafReceipt|e.queue.run(move|s|s.mutate_if(false,|s|{
            let v=s.leaf_core_unfired(&r,owner);
            // The exact serial was consumed; a successfully retired held offer
            // must get a new actual view, never manufacture Drawn.
            let changed=v.is_ok();Ok((v,changed))
        }))?;
        let event=(||{
            if fault==HeldLeafEventFault::Encode{return Err(INVALID_SCHEMA)}
            let canonical=r.canonical()?;
            // Deliberately exercise the actual fallible CString prepare path,
            // not a simulated callback success.
            let payload=if fault==HeldLeafEventFault::Prepare{"\0"}else{&canonical};
            let prepared=e.events.prepare(&root.instance.root,"table_detail_tree_leaf_offer",payload)?;
            let size=prepared.name.as_bytes_with_nul().len().checked_add(prepared.kind.as_bytes_with_nul().len())
                .and_then(|n|n.checked_add(prepared.payload.as_bytes_with_nul().len())).ok_or(crate::OUT_OF_RANGE)?;
            r.prepared_bytes(canonical.capacity(),size)?;
            Ok(prepared)
        })();
        let event=match event{Ok(v)=>v,Err(code)=>{cleanup(r)?;return Err(code)}};
        let observed=match before_arm(){Ok(w)=>w,Err(code)=>{drop(event);cleanup(r)?;return Err(code)}};
        let check=r.clone();
        let arm=e.queue.run(move|s|{
            let v=s.leaf_core_prefire_root(check.root(),p)?;
            let d=s.owner_detail_tree.as_mut().filter(|d|d.scope()==check.root()).ok_or(STALE)?;
            d.host_leaf_arm(&mut s.owner_headers,&v,p,&check,observed)
        });
        if let Err(code)=arm{
            // If worker returned a definite rejection before arm, exact
            // unfired cleanup may proceed. If arm actually happened or
            // transport is uncertain this path retains the receipt/debt.
            drop(event);cleanup(r)?;return Err(code)
        }
        event.fire();
        let fired=r.clone();
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let v=s.c2_current(fired.root(),owner);
            let d=s.owner_detail_tree.as_mut().filter(|d|d.scope()==fired.root()).ok_or(STALE)?;
            let result=match v{Ok(v)=>d.host_leaf_fired(&mut s.owner_headers,&v,owner,&fired),Err(_)=>d.host_leaf_lost(&fired)};
            // No v1 visual projection. Only actual mutation requests a fresh
            // view; receiver capture/posted claim remains independently owed.
            Ok((result,true))
        }))??;
        Ok(Some(r))
    }
}

// Held cross-lane regression observation only. No mutation, no synthesized
// readiness/Drawn or admission; independently inspect the exact observer
// frame and the actual worker exclusive-root gate.
#[cfg(test)]
impl super::GuiClient{
    pub(crate) fn c2_test_readiness(&self,scope:Scope,frame:u64)->Result<(Option<bool>,bool),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let thread=std::thread::current().id();
        if super::in_callback(){return Err(BUSY)}
        e.queue.run(move|s|{
            let observed=s.owner_detail_tree_renderer.as_ref().filter(|p|p.frame==frame)
                .map(|p|p.ready.as_ref().is_some_and(|r|r.scope==scope));
            let idle=s.c2_current(&scope,thread).is_ok();
            Ok((observed,idle))
        })
    }
}
