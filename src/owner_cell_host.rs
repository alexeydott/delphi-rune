// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Worker integration, separate from native V2 event classification. All
//! source authority is in the actor; no user callback runs while it is held.
use super::{State,RuneHost,ViewStamp};
use crate::{Code,INVALID_SCHEMA,STALE,OUT_OF_RANGE,UNKNOWN_CONTROL,HOST_ERROR};
use crate::data_nav::{Spec,owner::{self,Version,Selection}};
use crate::owner_cell::{Cell,Gesture,NativeLease,Page,Reply,Stamp,View,RuneTableCellClaimV1,RuneTableCellReplyV1};
use crate::owner_cell_wire::Patch;
use crate::owner_cell_presentation::Presentation;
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
    pub(super) fn cell_spec(&mut self,name:&str)->Result<Arc<Spec>,Code>{
        let n=self.node(name,false)?;if n.kind!="table"{return Err(UNKNOWN_CONTROL)}
        n.data_nav.as_ref().map(|nav|nav.0.clone()).ok_or(UNKNOWN_CONTROL)
    }
    fn desired_cell_lease(&self,name:&str)->Result<Option<NativeLease>,Code>{
        let (allowed,scope)=self.owner_table_scope(name)?;
        Ok(self.cell_native.map(|n|n.lease(scope,allowed)))
    }
    pub(super) fn publish_cell_view(&mut self,name:&str,view:View)->Result<bool,Code>{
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
    pub(crate) fn clear_owner_cells(&mut self){self.cell_windows.retire_all();self.owner_cells.retire_all();}
    fn owner_cell_read(&mut self,name:&str)->Result<((View,Arc<Spec>),bool),Code>{
        if self.owner_headers.manages(name){return Err(crate::UNSUPPORTED)}
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        let mut changed=self.reconcile_cell_scope(name)?;
        if self.owner_cells.expire_pending(name,std::time::Instant::now())?{
            let view=self.owner_cells.view(name)?;changed|=self.publish_cell_view(name,view)?;
        }
        let view=self.owner_cells.view(name)?;Ok(((view,self.cell_spec(name)?),changed))
    }
    pub(super) fn owner_cell_patch(&mut self,name:&str,patch:Patch)->Result<(Version,bool),Code>{
        self.check_header_ordinary(name)?;
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        match patch {
            Patch::Enable{expected,source_epoch,caps,active,presentation}=>{
                if !cfg!(all(windows,target_pointer_width="64")){return Err(crate::UNSUPPORTED)}
                let prior=self.cell_spec(name)?;
                if prior.owner_version!=Some(expected)||prior.owner_cell.is_some(){return Err(STALE)}
                if prior.columns.iter().any(|c|c.editable){return Err(INVALID_SCHEMA)}
                let presentation=presentation.map(|p|Presentation::prepare(p,&prior.rows,&prior.columns,caps.press,None)).transpose()?.map(Arc::new);
                crate::owner_cell_wire::check_readback_capacity_with(&prior,presentation.as_deref())?;
                let mut page=Page::new(prior.rows.iter().map(|r|r.key.as_str()),prior.columns.iter().map(|c|c.key.as_str()))?;
                if let Some(p)=&presentation{page=page.with_icon_actions(p.icon_actions())?.with_region_actions(p.region_actions())?.with_header_filters(p.header_filter_actions())?;}
                let next=Version{generation:expected.generation,revision:expected.revision.checked_add(1).ok_or(OUT_OF_RANGE)?};
                let lease=self.desired_cell_lease(name)?;
                let view=self.owner_cells.install_with_lease(name,next,source_epoch,page,caps,active,lease)?;
                if presentation.is_some(){Arc::make_mut(&mut self.node(name,false)?.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?.0).owner_cell_presentation=presentation;}
                self.publish_cell_view(name,view)?;Ok((next,true))
            }
            Patch::ReplaceData{expected,source_epoch,snapshot,caps}=>{
                let prior=self.cell_spec(name)?;
                if prior.owner_version!=Some(expected)||prior.owner_cell.is_none(){return Err(STALE)}
                if snapshot.columns.iter().any(|c|c.editable){return Err(INVALID_SCHEMA)}
                let active=snapshot.active;let presentation=snapshot.presentation;
                let row_selection=active.as_ref().map_or(Selection::Clear,|c|Selection::Key(c.row.clone()));
                // Validate the complete existing strict data representation in a
                // detached candidate before changing the authoritative cell book.
                let mut candidate=self.node(name,false)?.clone();
                let next=owner::Snapshot{columns:snapshot.columns,rows:snapshot.rows,selection:row_selection,sort:snapshot.sort}.replace(&mut candidate,expected)?;
                let candidate_spec=Arc::make_mut(&mut candidate.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?.0);
                // Full replacement: omission clears prior presentation; all art and
                // exact source key/viewport-independent row extents validate before
                // moving either book or model to a new source page.
                let press=caps.unwrap_or(prior.owner_cell.as_ref().ok_or(STALE)?.capabilities).press;
                candidate_spec.owner_cell_presentation=presentation.map(|p|Presentation::prepare(p,&candidate_spec.rows,&candidate_spec.columns,press,prior.owner_cell_presentation.as_deref())).transpose()?.map(Arc::new);
                crate::owner_cell_wire::check_readback_capacity(candidate_spec)?;
                let mut page=Page::new(candidate_spec.rows.iter().map(|r|r.key.as_str()),candidate_spec.columns.iter().map(|c|c.key.as_str()))?;
                if let Some(p)=&candidate_spec.owner_cell_presentation{page=page.with_icon_actions(p.icon_actions())?.with_region_actions(p.region_actions())?.with_header_filters(p.header_filter_actions())?;}
                let view=self.owner_cells.replace_data_with_caps(name,expected,source_epoch,page,active,caps)?;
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
        self.check_header_ordinary(name)?;
        self.owner_cells.check_claim_owner(name,serial,thread)?;
        if self.cell_windows.read_busy(){return Err(crate::BUSY)}
        // First worker integration is read-cache only; existing native cell
        // gesture route remains ordinary until the actual window renderer
        // and shared owner callback authority are wired. No fallback.
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        let mut changed=false;
        if let Ok(c)=self.reconcile_cell_scope(name){changed|=c}else if let Some(view)=self.owner_cells.invalidate_live(name){if let Ok(c)=self.publish_cell_view(name,view){changed|=c}}
        let before=self.owner_cells.view(name)?;
        let result=self.owner_cells.claim(name,serial,expected,source,thread);
        if result.as_ref().is_ok_and(|c|c.action!=crate::owner_cell::Action::OpenHeaderFilter.code()){self.cell_windows.retire_source_effect();}
        let after=self.owner_cells.view(name)?;
        if before!=after{changed|=self.publish_cell_view(name,after)?;}
        // Exact stale consumption still publishes the retired pending token.
        Ok((result,changed))
    }
    fn owner_cell_reply(&mut self,name:&str,claim_id:u64,reply:Reply,thread:ThreadId)->Result<(Result<RuneTableCellReplyV1,Code>,bool),Code>{
        self.owner_cells.check_reply_owner(name,claim_id,thread)?;
        let mut changed=false;
        let exact_page=self.owner_cells.claim_targets_live_page(name,claim_id);
        if exact_page{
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
                        Err(_)=>{out.view_status=2;if exact_page{self.owner_cells.invalidate_live(name);}}
                    }
                }
                Ok((Ok(out),changed))
            }
            Err(code)=>Ok((Err(code),changed)),
        }
    }
    #[cfg(any(windows,target_os="linux"))]
    pub(super) fn cell_scope_update(&mut self,native:NativeCellScope)->Result<bool,Code>{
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
        self.cell_windows.native_scope(native)?;
        self.owner_headers.invalidate_bound_native();
        #[cfg(all(windows,target_pointer_width="64"))]self.c2_retire_renderer_observation();
        self.cell_native=Some(native);self.cell_native_floor=Some(native);
        let mut changed=false;for name in names{changed|=self.reconcile_cell_scope(&name)?;}Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    pub(super) fn cell_scope_detach(&mut self,session:u64,attachment:u64)->Result<bool,Code>{
        if !self.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment){return Err(STALE)}
        self.cell_windows.native_detach(session,attachment)?;
        self.owner_headers.invalidate_bound_native();
        #[cfg(all(windows,target_pointer_width="64"))]self.c2_retire_renderer_observation();
        self.cell_native=None;let mut changed=false;for name in self.owner_cells.names(){changed|=self.reconcile_cell_scope(&name)?;}Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_native_boundary(&mut self,session:u64,attachment:u64,thread:ThreadId,keep:Option<(String,u64)>)->Result<bool,Code>{
        self.cell_native_boundary_with_header_release(session,attachment,thread,keep,None).map(|(changed,_)|changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_native_boundary_with_header_release(&mut self,session:u64,attachment:u64,thread:ThreadId,keep:Option<(String,u64)>,release:Option<crate::owner_header::HeaderReleasePermit>)->Result<(bool,bool),Code>{
        if !self.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment&&n.thread==thread){return Err(STALE)}
        #[cfg(all(windows,target_pointer_width="64"))]self.c2_retire_renderer_observation();
        self.cell_windows.native_boundary(session,attachment,thread);
        // Current native lease and registered document proof are required;
        // mismatches retire normally. Always retire ordinary cell/window
        // pending work under its original unrelated continuation rules.
        let current=release.as_ref().and_then(|p|self.header_live_lease(&p.scope().instance.root).ok()
            .filter(|l|self.owner_headers.check_bound_native(p.scope(),Some(*l),self.stamp.epoch).is_ok()));
        let (_,header_kept)=self.owner_headers.retire_native_pending_with_release(session,attachment,thread,release.as_ref(),current);
        let mut changed=false;
        for (name,view) in self.owner_cells.retire_native_pending(session,attachment,thread,keep.as_ref().map(|(n,id)|(n.as_str(),*id))){
            changed|=self.publish_cell_view(&name,view)?;
        }
        Ok((changed,header_kept))
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_header_boundary(&mut self,session:u64,attachment:u64,thread:ThreadId)->Result<bool,Code>{
        if !self.cell_native.is_some_and(|n|n.session==session&&n.attachment==attachment&&n.thread==thread){return Err(STALE)}
        #[cfg(all(windows,target_pointer_width="64"))]self.c2_retire_renderer_observation();
        let mut changed=false;
        self.owner_headers.retire_native_pending(session,attachment,thread);
        for (name,view) in self.owner_cells.retire_native_headers(session,attachment,thread){changed|=self.publish_cell_view(&name,view)?;}
        Ok(changed)
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_presented(&mut self,name:&str,origin:ViewStamp,stamp:Stamp,lease:NativeLease,visible:Vec<Cell>,icons:Vec<Cell>,regions:Vec<Cell>,headers:Vec<String>)->Result<(Result<Option<(u64,String)>,Code>,bool),Code>{
        self.check_header_ordinary(name)?;
        self.check_origin(origin,name)?;
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        let mut changed=self.reconcile_cell_scope(name)?;
        let before=self.owner_cells.view(name)?;let result=self.owner_cells.presented_with_headers(name,stamp,lease,&visible,&icons,&regions,&headers);
        let after=self.owner_cells.view(name)?;if before!=after{changed|=self.publish_cell_view(name,after)?;}Ok((result,changed))
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_offer(&mut self,name:&str,origin:ViewStamp,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture,arrival:Option<std::time::Instant>)->Result<(Result<(u64,Option<String>),Code>,bool),Code>{
        self.check_header_ordinary(name)?;
        self.check_origin(origin,name)?;
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        if self.cell_windows.read_busy(){return Err(crate::BUSY)}
        let mut changed=self.reconcile_cell_scope(name)?;
        let before=self.owner_cells.view(name)?;
        let result=match arrival{
            Some(t) if gesture==Gesture::Select=>self.owner_cells.offer_after_reveal(name,stamp,lease,cell,t),
            Some(_)=>Err(INVALID_SCHEMA),
            None=>self.owner_cells.offer(name,stamp,lease,cell,gesture),
        };
        let after=self.owner_cells.view(name)?;if before!=after{changed|=self.publish_cell_view(name,after)?;}Ok((result,changed))
    }
    #[cfg(any(windows,target_os="linux"))]
    fn cell_offer_header_filter(&mut self,name:&str,origin:ViewStamp,stamp:Stamp,lease:NativeLease,column:String,arrived:std::time::Instant)->Result<(Result<(u64,Option<String>),Code>,bool),Code>{
        self.check_header_ordinary(name)?;
        self.check_origin(origin,name)?;
        if self.cell_windows.has(name){return Err(crate::UNSUPPORTED)}
        if self.cell_windows.read_busy(){return Err(crate::BUSY)}
        let mut changed=self.reconcile_cell_scope(name)?;
        let before=self.owner_cells.view(name)?;
        let result=self.owner_cells.offer_header_filter(name,stamp,lease,column,arrived);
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
    pub(crate) fn cell_busy(&self)->bool{self.run(|s|Ok(s.owner_cells.has_active_claims()||s.cell_windows.read_busy()||s.headers_held())).unwrap_or(false)}
}
#[cfg(any(windows,target_os="linux"))]
impl super::GuiClient {
    pub(crate) fn owner_cell_mode(&self)->Result<bool,Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(|s|Ok(s.owner_cells.has_mode()))}
    pub(crate) fn owner_cell_native_scope(&self,scope:NativeCellScope)->Result<(),Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move |s|s.mutate_if(false,|s|s.cell_scope_update(scope).map(|changed|((),changed))))}
    pub(crate) fn owner_cell_native_boundary(&self,session:u64,attachment:u64,keep:Option<(String,u64)>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let thread=std::thread::current().id();
        e.queue.run(move |s|s.mutate_if(false,|s|s.cell_native_boundary(session,attachment,thread,keep).map(|changed|((),changed))))
    }
    #[cfg(windows)]
    pub(crate) fn owner_cell_native_boundary_with_header_release(&self,session:u64,attachment:u64,keep:Option<(String,u64)>,release:Option<crate::owner_header::HeaderReleasePermit>)->Result<bool,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let thread=std::thread::current().id();
        e.queue.run(move |s|s.mutate_if(false,|s|s.cell_native_boundary_with_header_release(session,attachment,thread,keep,release).map(|(changed,header_kept)|(header_kept,changed))))
    }
    pub(crate) fn owner_cell_header_boundary(&self,session:u64,attachment:u64)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let thread=std::thread::current().id();
        e.queue.run(move |s|s.mutate_if(false,|s|s.cell_header_boundary(session,attachment,thread).map(|changed|((),changed))))
    }
    pub(crate) fn owner_cell_native_detach(&self,session:u64,attachment:u64)->Result<(),Code>{let e=self.0.upgrade().ok_or(HOST_ERROR)?;e.queue.run(move |s|s.mutate_if(false,|s|s.cell_scope_detach(session,attachment).map(|changed|((),changed))))}
    pub(crate) fn owner_cell_presented(&self,name:String,origin:ViewStamp,stamp:Stamp,lease:NativeLease,visible:Vec<Cell>,icons:Vec<Cell>,regions:Vec<Cell>,headers:Vec<String>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=name.clone();
        let promoted=e.queue.run(move |s|s.mutate_if(false,|s|s.cell_presented(&target,origin,stamp,lease,visible,icons,regions,headers)))??;
        if let Some((serial,json))=promoted{Self::emit_cell_offer(&e,name,serial,json)?;}
        Ok(())
    }
    pub(crate) fn owner_cell_offer(&self,name:String,origin:ViewStamp,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture,arrival:Option<std::time::Instant>)->Result<Option<u64>,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=name.clone();
        let (serial,json)=e.queue.run(move |s|s.mutate_if(false,|s|s.cell_offer(&target,origin,stamp,lease,cell,gesture,arrival)))??;
        if let Some(json)=json{Self::emit_cell_offer(&e,name,serial,json)?;Ok(Some(serial))}else{Ok(None)}
    }
    pub(crate) fn owner_cell_offer_header_filter(&self,name:String,origin:ViewStamp,stamp:Stamp,lease:NativeLease,column:String,arrived:std::time::Instant)->Result<Option<u64>,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let target=name.clone();
        let (serial,json)=e.queue.run(move |s|s.mutate_if(false,|s|s.cell_offer_header_filter(&target,origin,stamp,lease,column,arrived)))??;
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

#[cfg(test)]
mod uncertainty_replacement_tests {
    use super::*;
    use crate::owner_cell::Capabilities;
    #[test]
    fn old_terminal_reconciliation_failure_does_not_disable_replacement_page(){
        let mut s=State::default();let thread=std::thread::current().id();
        let l=NativeLease{session:1,attachment:1,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread,interactive:true};
        let key=Cell{row:"row".into(),column:"col".into()};
        let page=||Page::new(["row"].into_iter(),["col"].into_iter()).unwrap();
        let v=Version{generation:1,revision:1};
        s.owner_cells.install_with_lease("Table",v,1,page(),Capabilities{press:true,double:false,enter:false,copy:false},None,Some(l)).unwrap();
        let stamp=s.owner_cells.view("Table").unwrap().stamp;
        s.owner_cells.presented("Table",stamp,l,&[key.clone()]).unwrap();
        let serial=s.owner_cells.offer("Table",stamp,l,key.clone(),Gesture::Press{arm:false}).unwrap().0;
        let c=s.owner_cells.claim("Table",serial,v,1,thread).unwrap();
        let newer=s.owner_cells.replace_data("Table",v,2,page(),None).unwrap();
        // Deliberately missing native tree makes any name-only reconciliation
        // and publication fail. Only the matching old busy token may change.
        assert!(s.tree.is_none()&&!s.owner_cells.claim_targets_live_page("Table",c.claim_id));
        let (marked,_)=s.owner_cell_reply("Table",c.claim_id,Reply::MarkCommitted,thread).unwrap();
        assert!(!s.owner_cells.view("Table").unwrap().presented);
        assert_eq!(marked.unwrap().source_status,1);
        let (out,_)=s.owner_cell_reply("Table",c.claim_id,Reply::Abandon,thread).unwrap();
        let out=out.unwrap();assert_eq!((out.terminal,out.source_status,out.view_status),(1,1,2));
        let live=s.owner_cells.view("Table").unwrap();assert!(live.interactive&&!live.busy);assert_eq!(live.stamp,newer.stamp);
        assert!(!s.owner_cells.has_active_claims());
    }
}
