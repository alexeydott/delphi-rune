// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Worker integration, separate from native V2 event classification. All
//! source authority is in the actor; no user callback runs while it is held.
use super::{State,RuneHost,ViewStamp};
use crate::{Code,INVALID_SCHEMA,STALE,OUT_OF_RANGE,UNKNOWN_CONTROL,HOST_ERROR};
use crate::data_nav::{Spec,owner::{self,Version,Selection}};
use crate::owner_cell::{Cell,Gesture,NativeLease,Page,Reply,Stamp,View,RuneTableCellClaimV1,RuneTableCellReplyV1};
use crate::owner_cell_wire::Patch;
use std::{sync::Arc,thread::ThreadId};

/// Actual embedded native observation owner, not a public declaration.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct NativeCellScope {
    pub session:u64,pub attachment:u64,pub geometry_epoch:u64,pub focus_epoch:u64,
    pub thread:ThreadId,pub interactive:bool,
}
impl NativeCellScope {
    fn lease(self,scope_epoch:u64,allowed:bool)->NativeLease{NativeLease{session:self.session,attachment:self.attachment,geometry_epoch:self.geometry_epoch,focus_epoch:self.focus_epoch,thread:self.thread,scope_epoch,interactive:self.interactive&&allowed}}
    fn valid(self)->bool{self.session!=0&&self.attachment!=0&&self.geometry_epoch!=0&&self.focus_epoch!=0}
}
impl State {
    fn cell_spec(&mut self,name:&str)->Result<Arc<Spec>,Code>{
        let n=self.node(name,false)?;if n.kind!="table"{return Err(UNKNOWN_CONTROL)}
        n.data_nav.as_ref().map(|nav|nav.0.clone()).ok_or(UNKNOWN_CONTROL)
    }
    fn desired_cell_lease(&self,name:&str)->Result<Option<NativeLease>,Code>{
        let (allowed,scope)=self.owner_table_scope(name)?;
        Ok(self.cell_native.map(|n|n.lease(scope,allowed)))
    }
    fn publish_cell_view(&mut self,name:&str,view:View)->Result<bool,Code>{
        let n=self.node(name,false)?;
        let nav=n.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;
        if nav.0.owner_cell.as_deref()==Some(&view){return Ok(false)}
        let spec=Arc::make_mut(&mut nav.0);spec.owner_version=Some(view.stamp.version());
        spec.active=view.active.as_ref().map_or_else(String::new,|c|c.row.clone());
        spec.owner_cell=Some(Arc::new(view));Ok(true)
    }
    /// Worker eligibility is checked immediately before claim/reply/offer, not
    /// only after the GUI eventually presents a replacement tree.
    fn reconcile_cell_scope(&mut self,name:&str)->Result<bool,Code>{
        let lease=self.desired_cell_lease(name)?;
        let current=self.owner_cells.lease(name);
        let mut changed=false;
        if current!=lease {
            let view=match(lease,current){
                (Some(l),_)=>self.owner_cells.native_scope(name,l)?.0,
                (None,Some(old))=>self.owner_cells.detach_native(name,old.session,old.attachment)?.0,
                (None,None)=>return Ok(false),
            };changed|=self.publish_cell_view(name,view)?;
        }
        Ok(changed)
    }
    pub(crate) fn clear_owner_cells(&mut self){self.owner_cells.retire_all();}
    fn owner_cell_read(&mut self,name:&str)->Result<((View,Arc<Spec>),bool),Code>{
        let mut changed=self.reconcile_cell_scope(name)?;
        if self.owner_cells.expire_pending(name,std::time::Instant::now())?{
            let view=self.owner_cells.view(name)?;changed|=self.publish_cell_view(name,view)?;
        }
        let view=self.owner_cells.view(name)?;Ok(((view,self.cell_spec(name)?),changed))
    }
    fn owner_cell_patch(&mut self,name:&str,patch:Patch)->Result<(Version,bool),Code>{
        match patch {
            Patch::Enable{expected,source_epoch,caps,active}=>{
                if !cfg!(all(windows,target_pointer_width="64")){return Err(crate::UNSUPPORTED)}
                let prior=self.cell_spec(name)?;
                if prior.owner_version!=Some(expected)||prior.owner_cell.is_some(){return Err(STALE)}
                if prior.columns.iter().any(|c|c.editable){return Err(INVALID_SCHEMA)}
                crate::owner_cell_wire::check_readback_capacity(&prior)?;
                let page=Page::new(prior.rows.iter().map(|r|r.key.as_str()),prior.columns.iter().map(|c|c.key.as_str()))?;
                let next=Version{generation:expected.generation,revision:expected.revision.checked_add(1).ok_or(OUT_OF_RANGE)?};
                let lease=self.desired_cell_lease(name)?;
                let view=self.owner_cells.install_with_lease(name,next,source_epoch,page,caps,active,lease)?;
                self.publish_cell_view(name,view)?;Ok((next,true))
            }
            Patch::ReplaceData{expected,source_epoch,snapshot}=>{
                let prior=self.cell_spec(name)?;
                if prior.owner_version!=Some(expected)||prior.owner_cell.is_none(){return Err(STALE)}
                let page=Page::new(snapshot.rows.iter().map(|r|r.key.as_str()),snapshot.columns.iter().map(|c|c.key.as_str()))?;
                if snapshot.columns.iter().any(|c|c.editable){return Err(INVALID_SCHEMA)}
                let active=snapshot.active;
                let row_selection=active.as_ref().map_or(Selection::Clear,|c|Selection::Key(c.row.clone()));
                // Validate the complete existing strict data representation in a
                // detached candidate before changing the authoritative cell book.
                let mut candidate=self.node(name,false)?.clone();
                let next=owner::Snapshot{columns:snapshot.columns,rows:snapshot.rows,selection:row_selection,sort:snapshot.sort}.replace(&mut candidate,expected)?;
                let candidate_spec=candidate.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?;
                crate::owner_cell_wire::check_readback_capacity(&candidate_spec.0)?;
                let view=self.owner_cells.replace_data(name,expected,source_epoch,page,active)?;
                debug_assert_eq!(next,view.stamp.version());
                self.node(name,false)?.data_nav=candidate.data_nav;
                self.publish_cell_view(name,view)?;self.invalidate_geometry();Ok((next,true))
            }
            Patch::Select{expected,active}=>{
                let prior=self.cell_spec(name)?;if prior.owner_version!=Some(expected)||prior.owner_cell.is_none(){return Err(STALE)}
                let (view,changed)=self.owner_cells.select(name,expected,active)?;let version=view.stamp.version();
                if changed{self.publish_cell_view(name,view)?;}Ok((version,changed))
            }
        }
    }
    fn owner_cell_claim(&mut self,name:&str,serial:u64,expected:Version,source:u64,thread:ThreadId)->Result<(Result<RuneTableCellClaimV1,Code>,bool),Code>{
        self.owner_cells.check_claim_owner(name,serial,thread)?;
        let mut changed=false;
        if let Ok(c)=self.reconcile_cell_scope(name){changed|=c}else if let Some(view)=self.owner_cells.invalidate_live(name){if let Ok(c)=self.publish_cell_view(name,view){changed|=c}}
        let before=self.owner_cells.view(name)?;
        let result=self.owner_cells.claim(name,serial,expected,source,thread);
        let after=self.owner_cells.view(name)?;
        if before!=after{changed|=self.publish_cell_view(name,after)?;}
        // Exact stale consumption still publishes the retired pending token.
        Ok((result,changed))
    }
    fn owner_cell_reply(&mut self,name:&str,claim_id:u64,reply:Reply,thread:ThreadId)->Result<(Result<RuneTableCellReplyV1,Code>,bool),Code>{
        self.owner_cells.check_reply_owner(name,claim_id,thread)?;
        let mut changed=false;
        if self.owner_cells.contains(name){
            match self.reconcile_cell_scope(name){
                Ok(c)=>changed|=c,
                Err(_)=>{
                    // The exact terminal receipt remains valid even when the
                    // source view is no longer eligible. Revoke geometry rather
                    // than strand a claim after source code may have committed.
                    if let Some(view)=self.owner_cells.invalidate_live(name){
                        if let Ok(c)=self.publish_cell_view(name,view){changed|=c}
                    }
                }
            }
        }
        let result=self.owner_cells.reply(name,claim_id,reply,thread);
        match result{
            Ok((mut out,view))=>{
                if let Some(v)=view{
                    match self.publish_cell_view(name,v){
                        Ok(c)=>changed|=c,
                        Err(_)=>{out.view_status=2;self.owner_cells.invalidate_live(name);}
                    }
                }
                Ok((Ok(out),changed))
            }
            Err(code)=>Ok((Err(code),changed)),
        }
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_scope_update(&mut self,native:NativeCellScope)->Result<bool,Code>{
        if !native.valid(){return Err(crate::BAD_ARGUMENT)}
        if self.cell_native==Some(native){return Ok(false)}
        if let Some(old)=self.cell_native_floor{
            if self.cell_native.is_none()&&native.session==old.session&&native.attachment==old.attachment{return Err(STALE)}
            if native.session<old.session||(native.session==old.session&&(native.attachment<old.attachment||
                (native.attachment==old.attachment&&(native.thread!=old.thread||native.geometry_epoch<old.geometry_epoch||native.focus_epoch<old.focus_epoch||
                 (native.geometry_epoch==old.geometry_epoch&&native.focus_epoch==old.focus_epoch))))){return Err(STALE)}
        }
        // Validate every live table and all monotonic lease floors before
        // advancing the common scope. An alien/stale native observation must
        // not partially change unrelated managed tables.
        let names=self.owner_cells.names();
        for name in &names{
            let (allowed,scope)=self.owner_table_scope(name)?;
            self.owner_cells.preflight_native_scope(name,native.lease(scope,allowed))?;
            let _=self.cell_spec(name)?;
        }
        self.cell_native=Some(native);self.cell_native_floor=Some(native);
        let mut changed=false;for name in names{changed|=self.reconcile_cell_scope(&name)?;}Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_scope_detach(&mut self,session:u64,attachment:u64)->Result<bool,Code>{
        if !self.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment){return Err(STALE)}
        self.cell_native=None;let mut changed=false;for name in self.owner_cells.names(){changed|=self.reconcile_cell_scope(&name)?;}Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_native_boundary(&mut self,session:u64,attachment:u64,thread:ThreadId,keep:Option<(String,u64)>)->Result<bool,Code>{
        if !self.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment&&n.thread==thread){return Err(STALE)}
        let mut changed=false;
        for (name,view) in self.owner_cells.retire_native_pending(session,attachment,thread,keep.as_ref().map(|(n,id)|(n.as_str(),*id))){
            changed|=self.publish_cell_view(&name,view)?;
        }
        Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_presented(&mut self,name:&str,origin:ViewStamp,stamp:Stamp,lease:NativeLease,visible:Vec<Cell>)->Result<(Result<Option<(u64,String)>,Code>,bool),Code>{
        self.check_origin(origin,name)?;let mut changed=self.reconcile_cell_scope(name)?;
        let before=self.owner_cells.view(name)?;let result=self.owner_cells.presented(name,stamp,lease,&visible);
        let after=self.owner_cells.view(name)?;if before!=after{changed|=self.publish_cell_view(name,after)?;}Ok((result,changed))
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_offer(&mut self,name:&str,origin:ViewStamp,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture,arrival:Option<std::time::Instant>)->Result<(Result<(u64,Option<String>),Code>,bool),Code>{
        self.check_origin(origin,name)?;let mut changed=self.reconcile_cell_scope(name)?;
        let before=self.owner_cells.view(name)?;
        let result=match arrival{
            Some(t) if gesture==Gesture::Select=>self.owner_cells.offer_after_reveal(name,stamp,lease,cell,t),
            Some(_)=>Err(INVALID_SCHEMA),
            None=>self.owner_cells.offer(name,stamp,lease,cell,gesture),
        };
        let after=self.owner_cells.view(name)?;if before!=after{changed|=self.publish_cell_view(name,after)?;}Ok((result,changed))
    }
}
impl RuneHost {
    pub(crate) fn owner_cell_read(&self,name:String)->Result<(View,Arc<Spec>),Code>{self.run(move |s|s.mutate_if(false,|s|s.owner_cell_read(&name)))}
    pub(crate) fn owner_cell_mode(&self)->Result<bool,Code>{self.run(|s|Ok(s.owner_cells.has_mode()))}
    pub(crate) fn owner_cell_patch(&self,name:String,patch:Patch)->Result<Version,Code>{
        #[cfg(any(windows,target_os="linux"))]let queue=self.queue.clone();
        self.run(move |s|{
            // Actor-side guard: never switch a live ordinary window into an
            // untrusted owner-cell renderer.
            #[cfg(any(windows,target_os="linux"))]
            if matches!(&patch,Patch::Enable{..})&&queue.window_active.load(std::sync::atomic::Ordering::Acquire){return Err(crate::BUSY)}
            s.mutate_if(false,|s|s.owner_cell_patch(&name,patch))
        })
    }
    pub(crate) fn owner_cell_claim(&self,name:String,serial:u64,expected:Version,source:u64,thread:ThreadId)->Result<RuneTableCellClaimV1,Code>{self.run(move |s|s.mutate_if(false,|s|s.owner_cell_claim(&name,serial,expected,source,thread)))?}
    pub(crate) fn owner_cell_reply(&self,name:String,claim_id:u64,reply:Reply,thread:ThreadId)->Result<RuneTableCellReplyV1,Code>{self.run(move |s|s.mutate_if(false,|s|s.owner_cell_reply(&name,claim_id,reply,thread)))?}
    pub(crate) fn cell_busy(&self)->bool{self.run(|s|Ok(s.owner_cells.has_active_claims())).unwrap_or(false)}
}
#[cfg(any(windows,target_os="linux"))]
impl super::GuiClient {
    pub(crate) fn owner_cell_mode(&self)->Result<bool,Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(|s|Ok(s.owner_cells.has_mode()))}
    pub(crate) fn owner_cell_native_scope(&self,scope:NativeCellScope)->Result<(),Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move |s|s.mutate_if(false,|s|s.cell_scope_update(scope).map(|changed|((),changed))))}
    pub(crate) fn owner_cell_native_boundary(&self,session:u64,attachment:u64,keep:Option<(String,u64)>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let thread=std::thread::current().id();
        e.queue.run(move |s|s.mutate_if(false,|s|s.cell_native_boundary(session,attachment,thread,keep).map(|changed|((),changed))))
    }
    pub(crate) fn owner_cell_native_detach(&self,session:u64,attachment:u64)->Result<(),Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move |s|s.mutate_if(false,|s|s.cell_scope_detach(session,attachment).map(|changed|((),changed))))}
    pub(crate) fn owner_cell_presented(&self,name:String,origin:ViewStamp,stamp:Stamp,lease:NativeLease,visible:Vec<Cell>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=name.clone();
        let promoted=e.queue.run(move |s|s.mutate_if(false,|s|s.cell_presented(&target,origin,stamp,lease,visible)))??;
        if let Some((serial,json))=promoted{Self::emit_cell_offer(&e,name,serial,json)?;}
        Ok(())
    }
    pub(crate) fn owner_cell_offer(&self,name:String,origin:ViewStamp,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture,arrival:Option<std::time::Instant>)->Result<Option<u64>,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=name.clone();
        let (serial,json)=e.queue.run(move |s|s.mutate_if(false,|s|s.cell_offer(&target,origin,stamp,lease,cell,gesture,arrival)))??;
        if let Some(json)=json{Self::emit_cell_offer(&e,name,serial,json)?;Ok(Some(serial))}else{Ok(None)}
    }
    fn emit_cell_offer(e:&super::GuiEndpoint,name:String,serial:u64,json:String)->Result<(),Code>{
        if let Err(code)=e.events.emit(&name,"table_cell_proposal",&json){
            // No receiving callback: discard only the exact offered token and
            // publish the cleared pending state; never reinterpret the gesture.
            let _=e.queue.run(move |s|s.mutate_if(false,|s|{
                let before=s.owner_cells.view(&name)?;s.owner_cells.discard_offer(&name,serial);let after=s.owner_cells.view(&name)?;
                let changed=before!=after&&s.publish_cell_view(&name,after)?;Ok(((),changed))
            }));return Err(code)
        }
        Ok(())
    }
}
