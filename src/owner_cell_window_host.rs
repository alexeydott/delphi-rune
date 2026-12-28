// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact internal read-only window publication on the existing host actor.
//! No public wire/activation, no provider invocation or business gesture
//! route in this first integration packet. A later actual GUI proof must
//! activate the sparse/ordinal renderer and source callback scheduler together.
use super::{State,ViewStamp,NativeCellScope};
use crate::{Code,BUSY,STALE,INVALID_SCHEMA,OUT_OF_RANGE,UNKNOWN_CONTROL,WRONG_THREAD,UNSUPPORTED};
use crate::data_nav::{Spec,Row,owner::{self,Selection,Sort}};
use crate::owner_cell::{Page,View};
use crate::owner_cell_presentation::{Input,Presentation};
use crate::owner_cell_window::{Anchor,Binding,Drawn,Order,PageVersion,Range,Request,RequestEvidence,RetiredRead,WindowLane,ordinal::{OrdinalDrawn,OrdinalMove}};
use std::{collections::HashMap,sync::Arc,thread::ThreadId,time::Instant};

/// One shared immutable order/extent metadata Arc, no duplicate rows or
/// source values in the window registry. The existing Spec remains canonical.
#[derive(Clone,Debug,serde::Serialize)]
pub(crate) struct WindowView{pub order:Arc<Order>,pub version:PageVersion,pub range:Range,pub anchor:Option<Anchor>}
impl WindowView{
    fn from_lane(l:&WindowLane)->Self{Self{order:l.order_arc(),version:l.version(),range:l.range(),anchor:l.anchor().cloned()}}
    fn exact(&self,l:&WindowLane)->bool{Arc::ptr_eq(&self.order,&l.order_arc())&&self.version==l.version()&&self.range==l.range()&&self.anchor.as_ref()==l.anchor()}
    pub(crate) fn worst_readback(&self)->Self{
        let mut v=self.clone();let n=u64::MAX;
        v.version=PageVersion{version:owner::Version{generation:n,revision:n},data_epoch:n};
        v.range=Range{start:n,count:u32::MAX};
        v.anchor=Some(Anchor{cell:crate::owner_cell::Cell{row:"\\".repeat(256),column:"\\".repeat(256)},index:n,order_epoch:n});v
    }
}
#[derive(Clone,Debug,PartialEq)]
pub(crate) struct WindowReceipt{request:Request,origin:ViewStamp,owner_scope:u64,external:bool}
impl WindowReceipt{
    pub(crate) fn range(&self)->Range{self.request.range}
    pub(crate) fn serial(&self)->u64{self.request.serial}
    pub(crate) fn descriptor(&self)->crate::owner_window_wire::Receipt{
        use crate::owner_window_wire::{Receipt,Mode};let r=&self.request;
        let (mode,b,activation,viewport_epoch,input_epoch,focus_epoch,frame)=match &r.evidence{
            RequestEvidence::Pixel(d)=>(Mode::Pixel,d.binding,d.activation,d.viewport_epoch,d.input_epoch,d.focus_epoch,d.frame),
            RequestEvidence::IntrinsicOrdinal(d)=>(Mode::IntrinsicOrdinal,d.binding,d.activation,d.viewport_epoch,d.input_epoch,d.focus_epoch,d.frame),
        };
        Receipt{serial:r.serial,mode,source_epoch:r.order.source_epoch,order_epoch:r.order.order_epoch,content_revision:r.order.content_revision,extent_epoch:r.order.extent_epoch,
            generation:r.view.version.generation,revision:r.view.version.revision,data_epoch:r.view.data_epoch,start:r.range.start,count:r.range.count,
            session:b.session,attachment:b.attachment,activation,viewport_epoch,input_epoch,focus_epoch,frame}
    }
}
/// Current exact actor pending status; a steady Drawn never re-emits an
/// already-taken proposal, and skipped/expired/faulted slots cannot appear
/// locally live just because no fresh proposal was returned.
#[cfg(windows)]
pub(crate) struct WindowObservation{pub offer:Option<WindowReceipt>,pub pending:Option<u64>}
// Exact transport-origin extension to the one existing lane receipt. The
// lane still owns request/current/expiry; these two bounded slots only bind
// the actual ViewStamp/scope that accompanied that exact request.
struct LiveWindow{lane:WindowLane,offered:Option<WindowReceipt>,executing:Option<(u64,WindowReceipt)>,external:bool,external_retired:bool}
impl std::ops::Deref for LiveWindow{type Target=WindowLane;fn deref(&self)->&WindowLane{&self.lane}}
impl std::ops::DerefMut for LiveWindow{fn deref_mut(&mut self)->&mut WindowLane{&mut self.lane}}
#[derive(Default)]
pub(super) struct WindowHost{live:HashMap<String,LiveWindow>,retired:Option<(String,RetiredRead,WindowReceipt)>}
impl WindowHost{
    pub(super) fn has(&self,name:&str)->bool{self.live.contains_key(name)}
    pub(super) fn read_busy(&self)->bool{self.retired.is_some()||self.live.values().any(|l|l.read_executing())}
    /// At most one executing read per host, including exact retired debt.
    /// Moving the owned name/receipt requires no allocation during tree retire.
    pub(super) fn retire_all(&mut self){
        for (name,mut lane) in std::mem::take(&mut self.live){
            if let Some(read)=lane.take_retired_read(){
                let (_,receipt)=lane.executing.take().expect("exact executing transport origin");
                assert!(self.retired.is_none(),"host-wide executing window read invariant");self.retired=Some((name,read,receipt));
            }
        }
    }
    pub(super) fn native_scope(&mut self,native:NativeCellScope)->Result<(),Code>{
        let b=Binding{session:native.session,attachment:native.attachment,thread:native.thread};
        // Validate every binding transition before touching any lane.
        for lane in self.live.values(){lane.preflight_rebind(b)?;}
        for lane in self.live.values_mut(){
            lane.offered=None;
            if lane.binding()==Some(b){lane.retire_view(b)?;}else{
                if let Some(old)=lane.binding(){lane.detach(old)?;}
                lane.bind(b)?;
            }
        }Ok(())
    }
    pub(super) fn native_detach(&mut self,session:u64,attachment:u64)->Result<(),Code>{
        for lane in self.live.values(){if lane.binding().is_some_and(|b|b.session!=session||b.attachment!=attachment){return Err(STALE)}}
        for lane in self.live.values_mut(){lane.offered=None;if let Some(b)=lane.binding(){lane.detach(b)?;}}Ok(())
    }
    pub(super) fn native_boundary(&mut self,session:u64,attachment:u64,thread:ThreadId){
        for lane in self.live.values_mut(){if lane.binding()==Some(Binding{session,attachment,thread}){lane.offered=None;lane.retire_boundary();}}
    }
    pub(super) fn retire_source_effect(&mut self){for lane in self.live.values_mut(){lane.offered=None;lane.retire_source_effect();}}
    fn retire_visibility(&mut self,b:Binding)->Result<(),Code>{
        for lane in self.live.values(){if lane.binding()!=Some(b){return Err(STALE)}}
        for lane in self.live.values_mut(){lane.offered=None;lane.retire_view(b)?;}Ok(())
    }
    fn finish(&mut self,name:&str,id:u64,r:&WindowReceipt,thread:ThreadId)->Result<(),Code>{
        if let Some((n,debt,owned))=&self.retired{
            if n==name&&owned==r{debt.matches(id,&r.request,thread)?;self.retired=None;return Ok(())}
        }
        let live=self.live.get_mut(name).ok_or(STALE)?;
        if live.executing.as_ref().is_none_or(|(claim,owned)|*claim!=id||owned!=r){return Err(STALE)}
        live.lane.finish_without_publish(id,&r.request,thread)?;live.executing=None;Ok(())
    }
}
fn page_version(v:&View)->PageVersion{PageVersion{version:v.stamp.version(),data_epoch:v.stamp.data_epoch}}
fn exact_columns(spec:&Spec,order:&Order)->bool{
    spec.columns.len()==order.columns.len()&&spec.columns.iter().zip(&order.columns).all(|(a,b)|a.key==b.key&&a.label==b.label&&a.width.to_bits()==b.width.to_bits()&&a.editable==b.editable)&&
    order.sort.as_ref().is_none_or(|(k,d)|spec.sort==*k&&spec.descending==*d)&&(!spec.sort.is_empty()==order.sort.is_some())
}
fn book_page(spec:&Spec)->Result<Page,Code>{
    let mut page=Page::new(spec.rows.iter().map(|r|r.key.as_str()),spec.columns.iter().map(|c|c.key.as_str()))?;
    if let Some(p)=&spec.owner_cell_presentation{page=page.with_icon_actions(p.icon_actions())?.with_region_actions(p.region_actions())?;}
    Ok(page)
}
impl State{
    /// Internal exact opt-in before native bind; not exposed by the old ABI.
    /// A complete ordinary owner-cell Book already exists. This first packet
    /// only enables bounded read-cache tests; the public activation will be a
    /// separate transaction with the actual renderer and business route.
    pub(crate) fn window_stage_install(&mut self,name:&str,order:Order,range:Range,anchor:Option<Anchor>)->Result<(),Code>{
        self.check_header_ordinary(name)?;
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        if self.cell_native.is_some()||self.cell_windows.has(name)||self.owner_cells.has_active_claims(){return Err(BUSY)}
        let prior=self.cell_spec(name)?;let view=self.owner_cells.view(name)?;
        if prior.owner_cell_presentation.as_ref().is_some_and(|p|p.has_header_filters()){return Err(UNSUPPORTED)}
        if prior.owner_cell_window.is_some()||prior.owner_cell.as_deref()!=Some(&view)||!self.owner_cells.window_source_certain(name)||
            order.stamp.source_epoch!=view.stamp.source_epoch||!exact_columns(&prior,&order)||view.presented||view.pending.is_some()||view.busy{return Err(STALE)}
        let lane=WindowLane::new(order,page_version(&view),range,&prior.rows,prior.owner_cell_presentation.as_deref(),anchor)?;
        if lane.rendered_active()!=view.active{return Err(STALE)}
        let header=Arc::new(WindowView::from_lane(&lane));
        crate::owner_cell_wire::check_window_readback_capacity(&prior,prior.owner_cell_presentation.as_deref(),Some(&header))?;
        let mut next=(*prior).clone();next.owner_cell_window=Some(header);let next=Arc::new(next);let id=name.to_owned();
        self.cell_windows.live.try_reserve(1).map_err(|_|OUT_OF_RANGE)?;
        let n=self.tree.as_mut().and_then(|tree|tree.find(name,false)).ok_or(UNKNOWN_CONTROL)?;
        let nav=n.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;
        self.cell_windows.live.insert(id,LiveWindow{lane,offered:None,executing:None,external:false,external_retired:false});nav.0=next;Ok(())
    }
    /// Explicit public provider opt-in only while the existing finite Book is
    /// staged pre-bind and the exact detached version still matches. No
    /// partial page can acquire input authority before this succeeds.
    pub(crate) fn window_install_external(&mut self,name:&str,expected:PageVersion,order:Order,range:Range,anchor:Option<Anchor>)->Result<(),Code>{
        self.check_header_ordinary(name)?;
        let view=self.owner_cells.view(name)?;
        if page_version(&view)!=expected||view.capabilities!=crate::owner_cell::Capabilities::default(){return Err(STALE)}
        if self.cell_spec(name)?.owner_cell_presentation.is_some(){return Err(UNSUPPORTED)}
        self.window_stage_install(name,order,range,anchor)?;
        // Same local worker turn; this entry was just inserted exactly.
        self.cell_windows.live.get_mut(name).expect("installed window").external=true;Ok(())
    }
    pub(crate) fn window_external_read(&mut self,name:&str)->Result<(Arc<Spec>,View,Arc<WindowView>),Code>{
        if !self.cell_windows.live.get(name).is_some_and(|l|l.external&&!l.external_retired){return Err(STALE)}self.window_exact(name)
    }
    /// Explicit owner's source mutation fence. The old view must be removed
    /// by the owning controller; no legacy read/business fallback and no
    /// rebind to the stale cache. Exact already executing cleanup survives.
    pub(crate) fn window_external_retire(&mut self,name:&str,expected:PageVersion)->Result<(),Code>{
        let live=self.cell_windows.live.get_mut(name).filter(|l|l.external).ok_or(STALE)?;
        if live.version()!=expected{return Err(STALE)}
        live.external_retired=true;live.offered=None;live.retire_source_effect();Ok(())
    }
    fn external_offer(&self,name:&str,d:&crate::owner_window_wire::Receipt)->Result<WindowReceipt,Code>{
        self.cell_windows.live.get(name).and_then(|l|l.offered.as_ref()).filter(|r|r.external&&r.descriptor()==*d).cloned().ok_or(STALE)
    }
    fn external_executing(&self,name:&str,d:&crate::owner_window_wire::Receipt)->Result<(u64,WindowReceipt),Code>{
        let live=self.cell_windows.live.get(name).and_then(|l|l.executing.as_ref()).filter(|(_,r)|r.external&&r.descriptor()==*d).cloned();
        if let Some(v)=live{return Ok(v)}
        self.cell_windows.retired.as_ref().filter(|(n,_,r)|n==name&&r.external&&r.descriptor()==*d)
            .map(|(_,debt,r)|(debt.id(),r.clone())).ok_or(STALE)
    }
    #[cfg(windows)]
    pub(crate) fn window_external_claim(&mut self,name:&str,d:&crate::owner_window_wire::Receipt,thread:ThreadId)->Result<(),Code>{
        self.check_header_ordinary(name)?;
        let r=self.external_offer(name,d)?;self.window_claim(name,&r,thread,Instant::now()).map(|_|())
    }
    pub(crate) fn window_external_decline(&mut self,name:&str,d:&crate::owner_window_wire::Receipt,thread:ThreadId)->Result<(),Code>{
        let r=self.external_offer(name,d)?;self.window_decline(name,&r,thread)
    }
    #[cfg(windows)]
    pub(crate) fn window_external_publish(&mut self,name:&str,d:&crate::owner_window_wire::Receipt,thread:ThreadId,rows:Vec<Row>,art:Option<Input>)->Result<(),Code>{
        let (id,r)=self.external_executing(name,d)?;
        // First external source profile is plain text (pixel or intrinsic).
        // Even unsupported art in an exact submitted result spends the exact
        // read publication attempt; the independently owed Finish survives.
        if art.is_some(){let live=self.cell_windows.live.get_mut(name).ok_or(STALE)?;live.lane.spend_publish(id,&r.request,thread)?;return Err(UNSUPPORTED)}
        self.window_publish(name,id,&r,thread,rows,None).map(|_|())
    }
    pub(crate) fn window_external_finish(&mut self,name:&str,d:&crate::owner_window_wire::Receipt,thread:ThreadId)->Result<(),Code>{
        let (id,r)=self.external_executing(name,d)?;self.window_finish(name,id,&r,thread)
    }
    fn window_exact(&mut self,name:&str)->Result<(Arc<Spec>,View,Arc<WindowView>),Code>{
        let prior=self.cell_spec(name)?;let view=self.owner_cells.view(name)?;
        let header=prior.owner_cell_window.as_ref().cloned().ok_or(STALE)?;
        let lane=self.cell_windows.live.get(name).ok_or(STALE)?;
        if lane.external_retired{return Err(STALE)}
        if prior.owner_cell.as_deref()!=Some(&view)||!header.exact(lane)||header.version!=page_version(&view)||
            header.order.stamp.source_epoch!=view.stamp.source_epoch||!exact_columns(&prior,&header.order)||
            lane.rendered_active()!=view.active||!self.owner_cells.window_source_certain(name){return Err(STALE)}
        Ok((prior,view,header))
    }
    #[cfg(windows)]
    fn window_scope(&self,name:&str,origin:ViewStamp,binding:Binding,viewport_epoch:u64,focus_epoch:u64,focused:bool)->Result<u64,Code>{
        self.check_origin(origin,name)?;
        if origin.geometry_revision!=self.stamp.geometry_revision{return Err(STALE)}
        let (allowed,scope)=self.owner_table_scope(name)?;
        let native=self.cell_native.ok_or(STALE)?;
        if !allowed||binding!= (Binding{session:native.session,attachment:native.attachment,thread:native.thread})||
            viewport_epoch!=native.geometry_epoch||focus_epoch!=native.focus_epoch||focused!=native.interactive{return Err(STALE)}
        Ok(scope)
    }
    /// Internal exact actual Drawn path only. Future Session must obtain this
    /// proof from its successful frame and true clipped viewport/scroll offset.
    #[cfg(windows)]
    pub(crate) fn window_observe(&mut self,name:&str,origin:ViewStamp,drawn:Drawn,now:Instant)->Result<Option<WindowReceipt>,Code>{
        self.check_header_ordinary(name)?;
        let scope=self.window_scope(name,origin,drawn.binding,drawn.viewport_epoch,drawn.focus_epoch,drawn.focused)?;let (_,view,_)=self.window_exact(name)?;
        // Exact origin is retained with the request, not interpreted from
        // whichever later tree happens to reuse a name.
        let idle=!self.owner_cells.has_active_claims()&&!self.owner_menu_busy()&&!self.ribbon_source.pending();
        let lane=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        if !idle{lane.offered=None;lane.retire_source_effect();}
        let r=lane.observe_source(page_version(&view),drawn,now,idle)?.map(|request|WindowReceipt{request,origin,owner_scope:scope,external:lane.external});
        if r.is_some(){lane.offered=r.clone();}Ok(r)
    }
    #[cfg(windows)]
    pub(crate) fn window_observe_ordinal(&mut self,name:&str,origin:ViewStamp,drawn:Arc<OrdinalDrawn>,now:Instant)->Result<(),Code>{
        self.check_header_ordinary(name)?;
        self.window_scope(name,origin,drawn.binding,drawn.viewport_epoch,drawn.focus_epoch,drawn.focused)?;
        let (spec,view,_)=self.window_exact(name)?;
        let idle=!self.owner_cells.has_active_claims()&&!self.owner_menu_busy()&&!self.ribbon_source.pending();
        let lane=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        if !idle{lane.offered=None;lane.retire_source_effect();}
        lane.observe_ordinal(page_version(&view),drawn,&spec.rows,now,idle)
    }
    #[cfg(windows)]
    pub(crate) fn window_request_ordinal(&mut self,name:&str,origin:ViewStamp,drawn:&OrdinalDrawn,action:OrdinalMove,tag:u64,arrival:Instant,now:Instant)->Result<Option<WindowReceipt>,Code>{
        self.check_header_ordinary(name)?;
        let scope=self.window_scope(name,origin,drawn.binding,drawn.viewport_epoch,drawn.focus_epoch,drawn.focused)?;
        let (_,view,_)=self.window_exact(name)?;
        let idle=!self.owner_cells.has_active_claims()&&!self.owner_menu_busy()&&!self.ribbon_source.pending()&&!self.cell_windows.read_busy();
        let lane=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        let r=lane.ordinal_request(page_version(&view),drawn,action,tag,arrival,now,idle)?.map(|request|WindowReceipt{request,origin,owner_scope:scope,external:lane.external});
        if r.is_some(){lane.offered=r.clone();}Ok(r)
    }
    #[cfg(windows)]
    fn window_recheck(&mut self,name:&str,r:&WindowReceipt,thread:ThreadId)->Result<(Arc<Spec>,View,Arc<WindowView>),Code>{
        if thread!=r.request.binding().thread{return Err(WRONG_THREAD)}
        let (b,viewport,focus,focused)=match &r.request.evidence{
            RequestEvidence::Pixel(d)=>(d.binding,d.viewport_epoch,d.focus_epoch,d.focused),
            RequestEvidence::IntrinsicOrdinal(d)=>(d.binding,d.viewport_epoch,d.focus_epoch,d.focused)
        };
        if self.window_scope(name,r.origin,b,viewport,focus,focused)?!=r.owner_scope{return Err(STALE)}
        let (spec,view,header)=self.window_exact(name)?;
        if r.request.view!=header.version||r.request.order!=header.order.stamp{return Err(STALE)}
        Ok((spec,view,header))
    }
    #[cfg(windows)]
    pub(crate) fn window_claim(&mut self,name:&str,r:&WindowReceipt,thread:ThreadId,now:Instant)->Result<u64,Code>{
        self.check_header_ordinary(name)?;
        if self.cell_windows.live.get(name).and_then(|l|l.offered.as_ref())!=Some(r){return Err(STALE)}
        let _=self.window_recheck(name,r,thread)?;
        // Existing one source turn, excluding still-owed retired read debt.
        // Future high-level shared source scheduler additionally guards actual
        // provider invocation (not through this worker).
        if self.cell_windows.read_busy()||self.owner_cells.has_active_claims()||self.owner_menu_busy()||self.ribbon_source.pending(){return Err(BUSY)}
        let live=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        let id=live.lane.claim(&r.request,thread,now,true)?;live.executing=Some((id,r.clone()));live.offered=None;Ok(id)
    }
    /// Validate and publish an exact detached cache read; all fallible work
    /// occurs before the three disjoint borrowed commit guards. Source owner
    /// callbacks never run inside State. Failed/stale publish requires exact
    /// finish_without_publish, never an implicit retry or source mutation.
    #[cfg(windows)]
    pub(crate) fn window_publish(&mut self,name:&str,id:u64,r:&WindowReceipt,thread:ThreadId,rows:Vec<Row>,art:Option<Input>)->Result<PageVersion,Code>{
        // Alien id/request cannot spend. Once an exact owner submits its
        // detached result, even invalid data/source geometry is terminally
        // spent; cleanup may still finish the exact debt without publication.
        let live=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        if live.executing.as_ref().is_none_or(|(claim,owned)|*claim!=id||owned!=r){return Err(STALE)}
        live.lane.spend_publish(id,&r.request,thread)?;
        if self.owner_menu_busy(){return Err(BUSY)}
        let (prior,view,header)=self.window_recheck(name,r,thread)?;
        let lane=self.cell_windows.live.get(name).ok_or(STALE)?;
        let presentation=art.map(|p|match &header.order.extents{
            crate::owner_cell_window::extent::Extents::Uniform(h)=>Presentation::prepare_uniform(p,&rows,&prior.columns,view.capabilities.press,prior.owner_cell_presentation.as_deref(),*h),
            crate::owner_cell_window::extent::Extents::Measured(_)=>{
                let heights=(0..r.request.range.count).map(|i|header.order.row_extent(r.request.range.start+u64::from(i)).map(|(_,h)|h as f32).ok_or(STALE)).collect::<Result<Vec<_>,Code>>()?;
                Presentation::prepare_measured(p,&rows,&prior.columns,view.capabilities.press,prior.owner_cell_presentation.as_deref(),&heights)
            }
            crate::owner_cell_window::extent::Extents::IntrinsicOrdinal(_)=>Err(UNSUPPORTED),
        }).transpose()?;
        let prepared=lane.prepare(id,&r.request,thread,&prior.rows,prior.owner_cell_presentation.as_deref(),rows,presentation)?;
        let next=prepared.next();let range=prepared.range();let active=header.anchor.as_ref().and_then(|a|a.visible_cell(range));
        let (token,rows,presentation)=prepared.into_parts();
        let sort=header.order.sort.as_ref().map(|(k,d)|Sort{key:k.clone(),descending:*d});
        let row_selection=active.as_ref().map_or(Selection::Clear,|c|Selection::Key(c.row.clone()));
        let node=self.tree.as_mut().and_then(|tree|tree.find(name,false)).ok_or(UNKNOWN_CONTROL)?;
        let mut candidate=node.clone();
        let v=owner::Snapshot{columns:header.order.columns.clone(),rows,selection:row_selection,sort}.replace(&mut candidate,header.version.version)?;
        if v!=next.version{return Err(STALE)}
        let nav=candidate.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;
        let spec=Arc::make_mut(&mut nav.0);spec.owner_cell_presentation=presentation.map(Arc::new);
        let new_header=Arc::new(WindowView{order:header.order.clone(),version:next,range,anchor:header.anchor.clone()});
        crate::owner_cell_wire::check_window_readback_capacity(spec,spec.owner_cell_presentation.as_deref(),Some(&new_header))?;
        let page=book_page(spec)?;
        // Borrow all three exact live targets before the first mutation.
        let book=self.owner_cells.prepare_window_page(name,view.stamp,page,active)?;
        if page_version(book.view())!=next{return Err(STALE)}
        spec.owner_cell=Some(Arc::new(book.view().clone()));spec.owner_cell_window=Some(new_header);
        let entry=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        let lane=entry.lane.prepare_commit(token)?;
        let executing=&mut entry.executing;let offered=&mut entry.offered;
        let new_nav=candidate.data_nav.take().ok_or(UNKNOWN_CONTROL)?;
        // No allocation, lookup, validation, callback, source access or
        // recoverable failure after the first mutation in this actor turn.
        book.commit();lane.commit();*executing=None;*offered=None;node.data_nav=Some(new_nav);
        // Preserve the actual scroll root and scroll identity across a page
        // swap. The new Book Presented set is empty: fresh actual Drawn is
        // mandatory before any future source action.
        self.invalidate_geometry();Ok(next)
    }
    pub(crate) fn window_decline(&mut self,name:&str,r:&WindowReceipt,thread:ThreadId)->Result<(),Code>{
        let live=self.cell_windows.live.get_mut(name).ok_or(STALE)?;
        if live.offered.as_ref()!=Some(r){return Err(STALE)}
        live.lane.decline(&r.request,thread)?;live.offered=None;Ok(())
    }
    pub(crate) fn window_finish(&mut self,name:&str,id:u64,r:&WindowReceipt,thread:ThreadId)->Result<(),Code>{
        self.cell_windows.finish(name,id,r,thread)
    }
}
#[cfg(windows)]
impl super::GuiClient{
    /// Inert detached request only; an opted-in external offer may notify
    /// the owner callback to copy/post. No provider executes during Frame.
    pub(crate) fn owner_window_drawn(&self,name:String,origin:ViewStamp,drawn:Drawn)->Result<WindowObservation,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        if drawn.binding.thread!=std::thread::current().id(){return Err(WRONG_THREAD)}
        let target=name.clone();let observation=e.queue.run(move |s|{
            let offer=s.window_observe(&name,origin,drawn,Instant::now())?;
            let live=s.cell_windows.live.get_mut(&name).ok_or(STALE)?;
            let pending=live.lane.pending_serial();
            if live.offered.as_ref().map(WindowReceipt::serial)!=pending{live.offered=None;}
            Ok(WindowObservation{offer,pending})
        })?;
        if let Some(r)=observation.offer.as_ref().filter(|r|r.external){Self::emit_window_offer(&e,target,r)?;}
        Ok(observation)
    }
    pub(crate) fn owner_window_ordinal_drawn(&self,name:String,origin:ViewStamp,drawn:Arc<OrdinalDrawn>)->Result<WindowObservation,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        if drawn.binding.thread!=std::thread::current().id(){return Err(WRONG_THREAD)}
        e.queue.run(move |s|{
            s.window_observe_ordinal(&name,origin,drawn,Instant::now())?;
            let live=s.cell_windows.live.get_mut(&name).ok_or(STALE)?;let pending=live.lane.pending_serial();
            if live.offered.as_ref().map(WindowReceipt::serial)!=pending{live.offered=None;}
            Ok(WindowObservation{offer:None,pending})
        })
    }
    /// Internal exact real ordinal control intent. Public/typed provider
    /// dispatch and physical V2 proof are intentionally not exposed here.
    pub(crate) fn owner_window_ordinal_request(&self,name:String,origin:ViewStamp,drawn:Arc<OrdinalDrawn>,action:OrdinalMove,tag:u64,arrival:Instant)->Result<Option<WindowReceipt>,Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        if drawn.binding.thread!=std::thread::current().id(){return Err(WRONG_THREAD)}
        let target=name.clone();let r=e.queue.run(move |s|s.window_request_ordinal(&name,origin,&drawn,action,tag,arrival,Instant::now()))?;
        if let Some(r)=r.as_ref().filter(|r|r.external){Self::emit_window_offer(&e,target,r)?;}
        Ok(r)
    }
    fn emit_window_offer(e:&super::GuiEndpoint,name:String,r:&WindowReceipt)->Result<(),Code>{
        // The callback only copies an immutable source-read notification and
        // posts the existing owner loop. A claim inside callback is BUSY.
        // No callback or invalid delivery retires only this exact unclaimed
        // actor token; no local source call or event-as-action fallback.
        let payload=serde_json::to_string(&r.descriptor()).map_err(|_|crate::HOST_ERROR);
        if let Err(code)=payload.and_then(|p|e.events.emit(&name,"table_window_offer",&p)){
            let owned=r.clone();let thread=std::thread::current().id();
            let _=e.queue.run(move |s|s.window_decline(&name,&owned,thread));return Err(code)
        }Ok(())
    }
    pub(crate) fn owner_window_decline(&self,name:String,r:WindowReceipt)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;let thread=std::thread::current().id();
        e.queue.run(move |s|s.window_decline(&name,&r,thread))
    }
    pub(crate) fn owner_window_visibility_retire(&self,b:Binding)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(crate::HOST_ERROR)?;
        if b.thread!=std::thread::current().id(){return Err(WRONG_THREAD)}
        e.queue.run(move |s|{
            if !s.cell_native.is_some_and(|n|n.session==b.session&&n.attachment==b.attachment&&n.thread==b.thread){return Err(STALE)}
            s.cell_windows.retire_visibility(b)
        })
    }
}

#[cfg(all(test,windows))]
#[path="owner_cell_window_host_tests.rs"]
pub(super) mod tests;
