// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native GUI toolkits own the child surface, the event loop and focus. Rune owns
//! only its GPU surface/runtime. All entry points except the post-only wake
//! callback run on the thread that opened the opaque, nonreused session.
use super::{poll, setup, view, AppSpec, WindowState};
use crate::{host::WindowScope, Code, RuneHost, BAD_ARGUMENT, BUSY, OUT_OF_RANGE,
            STALE, UNKNOWN_CONTROL, UNSUPPORTED, WRONG_THREAD};
use rune::embed::LayerHost;
use rune::raw_window_handle::{RawDisplayHandle, RawWindowHandle};
use std::{cell::RefCell, collections::HashMap, ffi::{c_char,c_void},
          rc::Rc, sync::{Arc, LazyLock, Mutex, MutexGuard, atomic::{AtomicU64,Ordering}}, thread::{self,ThreadId}};
#[path="gui_embedded_input.rs"] mod input;
// Bounded opt-in menu presenter; ordinary embedded sessions keep it disabled.
#[path="gui_embedded_popup.rs"] mod popup;
#[cfg(test)] #[path="gui_embedded_tests.rs"] mod tests;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct RuneEmbedSurfaceV1 {
    pub size:u32,pub kind:u32,pub display:usize,pub window:usize,
    pub width_px:u32,pub height_px:u32,pub scale:f32,pub reserved:u32,
}
#[repr(C)]
#[derive(Clone, Copy)]
pub struct RuneEmbedInputV1 {
    pub size:u32,pub kind:u32,pub modifiers:u32,pub code:u32,
    pub x:f32,pub y:f32,pub dx:f32,pub dy:f32,pub text:*const c_char,
    pub text_len:u32,pub reserved:u32,
}
/// Toolkit-origin input with attachment-specific monotone observation metadata.
/// The V1 prefix is byte-identical, but its size field names this V2 record.
/// The caller must not promote synthetic or retried legacy input into V2.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct RuneEmbedInputV2 {
    pub input: RuneEmbedInputV1,
    pub attachment_generation: u32,
    pub origin: u32,
    pub native_sequence: u64,
    pub native_time_ms: u64,
    pub pointer_id: u64,
    pub button: u32,
    pub flags: u32,
}
pub type EmbedWakeCallback=extern "C" fn(*mut c_void,u64,u32);

// Only the Pascal-owned, post-only wake bridge is shared with workers. No native
// handle, Rune state, Rust Rc or Pascal GUI object is shared through the registry.
struct Binding { callback: EmbedWakeCallback, ctx:usize, generation:u32, active:bool, pending:bool }
struct WakeGate { id:u64, state:Mutex<Option<Binding>> }
fn lock<T>(v:&Mutex<T>)->MutexGuard<'_,T>{v.lock().unwrap_or_else(|e| e.into_inner())}
impl WakeGate {
    fn new(id:u64)->Self {Self{id,state:Mutex::new(None)}}
    fn install(&self, cb:EmbedWakeCallback,ctx:*mut c_void,generation:u32){
        *lock(&self.state)=Some(Binding{callback:cb,ctx:ctx as usize,generation,active:true,pending:false})
    }
    fn clear(&self){*lock(&self.state)=None;}
    fn enable(&self, active:bool){if let Some(b)=lock(&self.state).as_mut(){b.active=active;b.pending=false;}}
    fn acknowledge(&self){if let Some(b)=lock(&self.state).as_mut(){b.pending=false;}}
    fn notify(&self){
        let mut g=lock(&self.state);
        let Some(b)=g.as_mut() else{return}; if !b.active||b.pending{return}
        b.pending=true;
        // The OS post must not block or call into the bridge: holding this mutex
        // guarantees unbind/close are barriers before the caller frees wake ctx.
        crate::host::with_callback(|| (b.callback)(b.ctx as *mut c_void,self.id,b.generation));
    }
}
fn may_enter()->Result<(),Code>{
    if crate::host::in_callback(){Err(BUSY)}else{Ok(())}
}
static OWNERS:LazyLock<Mutex<HashMap<u64,ThreadId>>>=LazyLock::new(Default::default);
static NEXT:AtomicU64=AtomicU64::new(1);
thread_local!{static SESSIONS:RefCell<HashMap<u64,Rc<Slot>>>=RefCell::new(HashMap::new());}
struct Slot{id:u64,value:RefCell<Option<Session>>}
impl Drop for Slot{fn drop(&mut self){lock(&OWNERS).remove(&self.id);}}
struct Session {
    gate:Arc<WakeGate>, ui: LayerHost<WindowState>, _scope:WindowScope,
    generation:u32, bound:bool, requested_visible:bool, nonzero:bool,
    native_input: input::NativeInputState,
    source_v2:bool,source_activation:u64,source_last_tag:u64,source_arrival:u64,
    cell_strict:bool,cell_sent:bool,cell_geometry:u64,cell_focus:u64,cell_focused:bool,cell_pixels:Option<(u32,u32,f32)>,
    #[cfg(windows)]cell_window_activation:u64,
    #[cfg(windows)]cell_window_frame:u64,
    #[cfg(windows)]cell_window_input:u64,
    // A failed visibility revocation never authorizes new local read offers.
    // Public source callback adoption must also check this exact live fence.
    #[cfg(windows)]cell_window_quarantined:bool,
    menu_viewport:u64,menu_geometry:Option<(u32,u32,f32)>,menu_focused:bool,
    popup_overlay: popup::PopupOverlay,
}
impl Drop for Session { fn drop(&mut self){let _=self.source_retire();let _=self.cell_detach();self.gate.clear();} }
impl Session{
    fn live(&self)->bool{self.bound&&self.nonzero&&self.requested_visible}
    fn source_retire(&mut self)->Result<(),Code>{
        self.source_arrival=0;
        self.source_last_tag=self.source_last_tag.max(input::native_tag_floor());
        let floor=self.source_last_tag;let client=self.ui.runtime().state.client.clone();
        // Revoke local input authority before any worker call, including
        // worker errors. Retrying uses only known exact attempted identities.
        self.ui.runtime_mut().state.ribbon_source_input.revoke_native(|old|
            client.ribbon_source_retire_native_exact(old,floor))
    }
    /// True only on creation of a fresh physical V2 source scope.
    fn source_sync(&mut self,reauth:bool)->Result<bool,Code>{
        let want=self.source_v2&&self.live()&&self.menu_focused&&(self.popup_overlay.is_enabled()||self.ui.runtime().state.ribbon_source_input.has_mounts());
        let old=self.ui.runtime().state.ribbon_source_input.current();
        if !want{if old.is_some(){self.source_retire()?;}return Ok(false);}
        // No repeated failed retirement on paint; retry only on a later actual
        // meaningful/lifecycle event or explicit structural retirement.
        if !self.ui.runtime().state.ribbon_source_input.may_sync(reauth){return Ok(false);}
        if self.source_activation==u64::MAX{
            self.ui.runtime_mut().state.ribbon_source_input.quarantine_local();
            return Ok(false); // checked exhaustion is terminal for this Session
        }
        let client=self.ui.runtime().state.client.clone();
        let receiver=client.owner_menu_gui_id().ok_or(STALE)?;
        let viewport=self.popup_overlay.source_viewport().ok_or(OUT_OF_RANGE)?;
        if old.is_some_and(|n|n.receiver==receiver&&n.session==self.gate.id&&n.binding==u64::from(self.generation)&&n.viewport==viewport){return Ok(false);}
        if old.is_some(){self.source_retire()?;}
        self.source_activation=self.source_activation.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.source_last_tag=self.source_last_tag.max(input::native_tag_floor());self.source_arrival=0;
        let next=crate::host::RibbonSourceNative{receiver,session:self.gate.id,binding:u64::from(self.generation),
            viewport,activation:self.source_activation,arrival:0};
        if let Err(code)=client.ribbon_source_native(Some(next),self.source_last_tag,None){
            self.ui.runtime_mut().state.ribbon_source_input.note_attempt(next);
            let _=self.source_retire();return Err(code);
        }
        self.ui.runtime_mut().state.ribbon_source_input.native(Some(next));
        self.ui.runtime_mut().invalidate();self.gate.notify();Ok(true)
    }
    // Internal full-host editor Consume route. The raw kind5 transport
    // resolves this exact actual Session on its owner thread AFTER native
    // callback unwind; never authorize a kind5 claim from receipt numbers.
    fn consume_owner_editor(&mut self,h:&RuneHost,r:crate::host::RibbonSourceReceipt,n:crate::host::RibbonSourceNative)->Result<(),Code>{
        if !self._scope.matches_host(h)||n.session!=self.gate.id||n.binding!=u64::from(self.generation)||
            self.ui.runtime().state.ribbon_source_input.current()!=Some(n){return Err(STALE);}
        if !self.source_v2||!self.live()||!self.menu_focused||self.popup_overlay.is_enabled(){return Err(STALE);}
        let rt=self.ui.runtime();
        let witness=super::source_input::owner_editor_consume_witness(rt,r).ok_or(STALE)?;
        rt.state.client.owner_editor_consume(witness)
    }

    fn record_source_input(&mut self,tag:u64,e:&RuneEmbedInputV2,text:&str)->Result<(),Code>{
        self.source_v2=true;self.source_last_tag=self.source_last_tag.max(tag);
        // Source-only lane never suppresses generic native dispatch. See
        // dispatch_v2's deliberate local error handling below.
        if (e.input.kind==12||e.input.kind==13)&&e.input.code==0{return self.source_retire();}
        let meaningful=super::source_input::meaningful(e.input.kind,text);
        if meaningful{
            self.ui.runtime_mut().update(|s,tx|{
                super::ribbon::dates::remember_native_focus(s,tx);
                tx.live_only();
            });
        }
        if self.ui.runtime().state.ribbon_source_input.retirement_pending()&&(meaningful||matches!(e.input.kind,12|13)){
            self.source_retire()?;
        }
        if self.source_sync(meaningful||matches!(e.input.kind,12|13))?{return Ok(());}
        let Some(old)=self.ui.runtime().state.ribbon_source_input.current()else{return Ok(());};
        if meaningful{self.source_arrival=tag;}
        let next=crate::host::RibbonSourceNative{arrival:self.source_arrival,..old};
        if let Err(code)=self.ui.runtime().state.client.ribbon_source_native(Some(next),self.source_last_tag,Some(old)){
            // Either the old identity or the exact attempted update may have
            // reached the FIFO. No unrelated actor scope is ever adopted.
            self.ui.runtime_mut().state.ribbon_source_input.note_attempt(next);
            let _=self.source_retire();return Err(code);
        }
        let rt=self.ui.runtime_mut();rt.state.ribbon_source_input.native(Some(next));
        super::source_input::input(rt,tag,e.input.kind,[e.input.x,e.input.y],e.origin,e.button,e.flags&1!=0,e.input.modifiers,text);
        Ok(())
    }
    fn draw_frame(&mut self)->rune::embed::EmbedFrame{
        if self.source_sync(false).is_err(){
            if self.ui.runtime().state.ribbon_source_input.current().is_some(){let _=self.source_retire();}
            self.ui.runtime_mut().state.ribbon_source_input.quarantine_local();
        }
        let f=self.ui.frame();
        if f.drew{
            let live=self.live();
            let snap=self.popup_overlay.after_drawn_and_managed(self.ui.runtime_mut(),live);
            // The geometry/managed read is local to the just completed Drawn.
            // Source collection below still independently reads current state.
            if let Some(source)=self.ui.runtime().state.ribbon_source_input.current(){
                let geometry=self.popup_overlay.source_geometry(self.ui.runtime(),self.live());
                let mask_required=self.popup_overlay.is_enabled();
                super::source_input::after_drawn(self.ui.runtime_mut(),source,geometry,mask_required);
            }else if self.source_v2&&self.live()&&self.menu_focused&&(self.popup_overlay.is_enabled()||self.ui.runtime().state.ribbon_source_input.has_mounts()){
                // Source declarations appeared during this actual frame;
                // admit new scope and request a fresh actual frame.
                if self.source_sync(false).is_err(){
            if self.ui.runtime().state.ribbon_source_input.current().is_some(){let _=self.source_retire();}
            self.ui.runtime_mut().state.ribbon_source_input.quarantine_local();
        }
            }

            let switch_frame=(self.popup_overlay.is_enabled()&&self.live()&&self.ui.runtime().state.ribbon_source_input.current().is_some()&&!self.ui.runtime().state.ribbon_source_input.faulted()&&matches!(snap.status,popup::Status::Closed|popup::Status::Presented)).then_some(
                crate::ribbon::owner_menu::actor::SwitchFence{session:snap.fence.session,binding:snap.fence.binding,viewport:snap.fence.viewport,frame:snap.fence.frame,popup:snap.fence.popup});
            super::ribbon::owner_menu::switches::native_drawn(self.ui.runtime_mut(),switch_frame);
            if self.cell_sent&&!super::data_nav::owner_cell::has_mode(&self.ui.runtime().state){let _=self.cell_detach();}
            if self.cell_enabled()&&self.cell_sync().is_ok(){
                if super::data_nav::owner_cell::after_drawn(self.ui.runtime_mut()){
                    let _=self.cell_geometry_changed();
                }else{
                    #[cfg(windows)]if self.live()&&!self.cell_window_quarantined&&(super::data_nav::owner_cell::has_windows(&self.ui.runtime().state)||super::data_nav::owner_cell::has_owner_chrome(&self.ui.runtime().state)){
                        if let Some(frame)=self.cell_window_frame.checked_add(1){
                            self.cell_window_frame=frame;
                            let epoch=super::data_nav::owner_cell::WindowDrawnEpoch{activation:self.cell_window_activation,input:self.cell_window_input,frame};
                            if super::data_nav::owner_cell::has_owner_chrome(&self.ui.runtime().state){super::data_nav::owner_cell::owner_chrome_after_drawn(self.ui.runtime_mut(),frame);}
                            if super::data_nav::owner_cell::has_windows(&self.ui.runtime().state)&&super::data_nav::owner_cell::window_after_drawn(self.ui.runtime_mut(),epoch){let _=self.cell_geometry_changed();}
                        }else{self.quarantine_window_scope(None);}
                    }
                }
            }
        }
        f
    }
    // Prepare current actual native common ACK and exact root switch proposal,
    // then publish both in one owner FIFO (no raw callback/domain/pump).
    fn source_applied(&mut self,h:&RuneHost,ack:crate::host::RibbonSourceApplied,revoke:bool)->Result<(),Code>{
        use super::ribbon::owner_menu::switches::AppliedSwitchMask;
        use crate::ribbon::owner_menu::actor::SwitchFence;
        let fence=ack.fence;
        if !self._scope.matches_host(h)||self.gate.id!=fence.session||self.generation!=fence.binding{return Err(STALE)}
        let (mask,plan)=if revoke{(None,None)}else{
            if !self.popup_overlay.is_enabled()||!self.live(){return Err(STALE)}
            let ui=&self.ui.runtime().state.ribbon_source_input;
            if ui.faulted()||ui.retirement_pending()||ui.current().is_none(){return Err(STALE)}
            let snap=self.popup_overlay.snapshot(self.ui.runtime(),true);
            if !matches!(snap.status,popup::Status::Closed|popup::Status::Presented)||
                snap.fence.session!=fence.session||snap.fence.binding!=fence.binding||snap.fence.viewport!=fence.viewport||
                snap.fence.frame!=fence.frame||snap.fence.popup!=fence.popup{return Err(STALE)}
            let mask=AppliedSwitchMask{fence:SwitchFence{session:fence.session,binding:fence.binding,viewport:fence.viewport,frame:fence.frame,popup:fence.popup},
                base:ack.strip,portals:snap.rects.iter().map(|r|[r.left,r.top,r.right,r.bottom]).collect()};
            let plan=super::ribbon::owner_menu::switches::prepare_applied(self.ui.runtime_mut(),&mask);
            (Some(mask),plan)
        };
        let outcome=h.ribbon_source_applied_ack(ack,revoke,plan)?;
        let accepted=outcome.result.is_ok();
        super::ribbon::owner_menu::switches::accept_applied(self.ui.runtime_mut(),if accepted{mask}else{None},
            outcome.current,outcome.root_changed);
        outcome.result
    }
    fn cell_enabled(&self)->bool{self.cell_strict&&(self.cell_sent||super::data_nav::owner_cell::has_mode(&self.ui.runtime().state))}
    #[cfg(windows)]
    fn quarantine_window_scope(&mut self,attempt:Option<crate::host::NativeCellScope>){
        if !super::data_nav::owner_cell::has_windows(&self.ui.runtime().state){return}
        self.cell_window_quarantined=true;
        let old=self.ui.runtime().state.owner_cell_ui.native_scope().or(attempt);
        self.ui.runtime_mut().state.owner_cell_ui.clear_window_receipts();
        if let Some(n)=old{
            let b=crate::owner_cell_window::Binding{session:n.session,attachment:n.attachment,thread:n.thread};
            // Same exact attachment only. If FIFO revocation itself fails,
            // future typed dispatch must keep this quarantined source disabled
            // until fresh verified rebind; never infer a new live read lease.
            let _=self.ui.runtime().state.client.owner_window_visibility_retire(b);
        }
    }
    fn cell_sync(&mut self)->Result<(),Code>{
        if !self.cell_enabled()||!self.bound{return Ok(())}
        let scope=crate::host::NativeCellScope{session:self.gate.id,attachment:u64::from(self.generation),geometry_epoch:self.cell_geometry,focus_epoch:self.cell_focus,thread:std::thread::current().id(),interactive:self.live()&&self.cell_focused};
        if self.ui.runtime().state.owner_cell_ui.native_scope()==Some(scope){return Ok(())}
        if let Err(code)=self.ui.runtime().state.client.owner_cell_native_scope(scope){
            #[cfg(windows)]self.quarantine_window_scope(Some(scope));
            return Err(code)
        }
        self.ui.runtime_mut().state.owner_cell_ui.native(Some(scope));self.cell_sent=true;
        self.ui.runtime_mut().invalidate();if self.live(){self.gate.notify()}Ok(())
    }
    fn cell_geometry_changed(&mut self)->Result<(),Code>{
        let Some(next)=self.cell_geometry.checked_add(1)else{
            #[cfg(windows)]self.quarantine_window_scope(None);
            return Err(OUT_OF_RANGE)
        };self.cell_geometry=next;
        self.ui.runtime_mut().state.owner_cell_ui.retire();self.cell_sync()
    }
    fn cell_focus_changed(&mut self,focused:bool)->Result<bool,Code>{
        if self.cell_focused==focused{return Ok(false)}
        let Some(next)=self.cell_focus.checked_add(1)else{
            #[cfg(windows)]self.quarantine_window_scope(None);
            return Err(OUT_OF_RANGE)
        };self.cell_focus=next;self.cell_focused=focused;
        self.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();self.ui.runtime_mut().state.owner_cell_ui.retire();self.cell_sync()?;Ok(focused&&self.cell_enabled())
    }
    fn cell_detach(&mut self)->Result<(),Code>{
        if self.cell_sent{
            match self.ui.runtime().state.client.owner_cell_native_detach(self.gate.id,u64::from(self.generation)){
                Ok(())|Err(STALE)=>{},Err(c)=>{
                    #[cfg(windows)]self.quarantine_window_scope(None);
                    return Err(c)
                },
            }
        }
        self.ui.runtime_mut().state.owner_cell_ui.native(None);self.cell_sent=false;self.cell_focused=false;Ok(())
    }
    fn owner_menu_scope(&mut self,native:Option<bool>,viewport:Option<u64>)->Result<(),Code>{
        self.owner_menu_scope_at(native,viewport,std::time::Instant::now())
    }
    fn owner_menu_scope_at(&mut self,native:Option<bool>,viewport:Option<u64>,at:std::time::Instant)->Result<(),Code>{
        if native==Some(false)||viewport.is_some(){self.ui.runtime_mut().state.owner_menu_ui.retire();}
        let client=self.ui.runtime().state.client.clone();
        if let Some(id)=client.owner_menu_gui_id(){client.owner_menu_native_scope_at(id,native,viewport,at)?;}
        Ok(())
    }
    fn owner_menu_focus(&mut self,focused:bool,observed_at:Option<std::time::Instant>)->Result<(),Code>{
        if !focused{self.native_input.clear_keys();}
        if !focused && self.menu_focused && self.live(){
            self.ui.runtime_mut().update(|s,_|{s.refresh();});
            if let Some(at)=observed_at{self.popup_overlay.capture_focus_retirement(self.ui.runtime(),true,at);}
            else{self.popup_overlay.clear_focus_retirement();}
        }else if focused{
            self.popup_overlay.clear_focus_retirement();
        }
        self.menu_focused=focused;
        self.owner_menu_scope_at(Some(focused&&self.live()),None,observed_at.unwrap_or_else(std::time::Instant::now))?;
        if focused&&self.live(){self.ui.runtime_mut().invalidate();}
        Ok(())
    }
    fn owner_menu_resize(&mut self,geometry:(u32,u32,f32),rebind:bool)->Result<(),Code>{
        if rebind||self.menu_geometry!=Some(geometry){
            let _=self.source_retire();if rebind{self.source_v2=false;}
            self.menu_viewport=self.menu_viewport.checked_add(1).ok_or(OUT_OF_RANGE)?;
            self.menu_geometry=Some(geometry);
            self.owner_menu_scope(None,Some(self.menu_viewport))?;
        }Ok(())
    }
    fn record_owner_menu_input(&mut self,tag:u64,e:&RuneEmbedInputV2)->Result<(),Code>{
        if self.live(){let rt=self.ui.runtime_mut();super::ribbon::owner_menu::input(rt,tag,e.input.kind,[e.input.x,e.input.y],e.origin,e.button,e.flags&1!=0,e.input.modifiers&16!=0);}
        Ok(())
    }
    fn transition(&mut self, before:bool){
        let now=self.live();if before==now{return}
        self.gate.enable(now);
        #[cfg(windows)]if self.cell_enabled()&&super::data_nav::owner_cell::has_windows(&self.ui.runtime().state){
            // A passive already-unfocused window still has a read scope;
            // hiding or showing must revoke it even if cell_focus is unchanged.
            self.ui.runtime_mut().state.owner_cell_ui.retire();
            if let Some(n)=self.ui.runtime().state.owner_cell_ui.native_scope(){
                let b=crate::owner_cell_window::Binding{session:n.session,attachment:n.attachment,thread:n.thread};
                if self.ui.runtime().state.client.owner_window_visibility_retire(b).is_err(){self.cell_window_quarantined=true;}
            }
            if let Some(next)=self.cell_window_activation.checked_add(1){self.cell_window_activation=next;}
            else{self.cell_window_quarantined=true;}
        }
        let _=self.source_retire();
        self.popup_overlay.visibility_changed();
        if !now{let _=self.cell_focus_changed(false);}else{let _=self.cell_sync();}
        if !now{
            self.native_input.clear_keys();
            self.menu_focused=false;
            if self.ui.runtime().state.snapshot.owner_menu.is_some(){
                let _=self.ui.runtime().state.client.owner_menu_revoke_retired_business();
            }
        }
        let _=self.owner_menu_scope(Some(now&&self.menu_focused),None);
        let rt=self.ui.runtime_mut();
        if !now { self.popup_overlay.focus_lost(rt); }
        rt.set_live_visible(now);
        if now{rt.invalidate();self.gate.notify()}else{rt.cancel_pointer();rt.window_focus(false)}
    }
}
fn next_id()->Result<u64,Code>{
    NEXT.try_update(Ordering::AcqRel,Ordering::Acquire,|n|n.checked_add(1)).map_err(|_|OUT_OF_RANGE)
}
fn owner(id:u64)->Result<(),Code>{
    may_enter()?;
    match lock(&OWNERS).get(&id){
        None=>Err(STALE),Some(t) if *t!=thread::current().id()=>Err(WRONG_THREAD),_=>Ok(())
    }
}
fn slot(id:u64)->Result<Rc<Slot>,Code>{
    owner(id)?;SESSIONS.with(|s|s.borrow().get(&id).cloned().ok_or(STALE))
}
// No RefCell borrow or registry lock outlives a call into Rune/foreign code.
// A nested invocation observes an empty slot and returns BUSY, including close.
struct InUse {slot:Rc<Slot>, value:Option<Session>}
impl InUse{
    fn acquire(id:u64)->Result<Self,Code>{let slot=slot(id)?;let value=slot.value.borrow_mut().take().ok_or(BUSY)?;Ok(Self{slot,value:Some(value)})}
}
impl Drop for InUse{fn drop(&mut self){if let Some(v)=self.value.take(){*self.slot.value.borrow_mut()=Some(v);}}}
fn with_session<T>(id:u64,f:impl FnOnce(&mut Session)->Result<T,Code>)->Result<T,Code>{
    let mut v=InUse::acquire(id)?;f(v.value.as_mut().expect("live session guard"))
}
pub(crate) fn owner_editor_presented(h:&RuneHost,target:&str,g:&crate::owner_editor::Group)->Option<crate::owner_editor::Presented>{
    // Look up the actual own thread-local Session by exact host, never a raw
    // caller number. A borrowed slot or competing session gives no proof.
    may_enter().ok()?;
    let id=SESSIONS.with(|sessions|{
        let m=sessions.borrow();let mut exact=m.iter().filter_map(|(id,slot)|{
            let v=slot.value.try_borrow().ok()?;let s=v.as_ref()?;
            s._scope.matches_host(h).then_some(*id)
        });
        let first=exact.next()?;if exact.next().is_some(){None}else{Some(first)}
    })?;
    with_session(id,|s|{
        if !s._scope.matches_host(h)||!s.source_v2||!s.live()||!s.menu_focused||s.popup_overlay.is_enabled(){return Ok(None);}
        Ok(super::source_input::owner_editor_presented(s.ui.runtime(),target,g))
    }).ok().flatten()
}
pub(crate) fn owner_editor_consume(h:&RuneHost,r:crate::host::RibbonSourceReceipt)->Result<(),Code>{
    may_enter()?;
    let n=h.owner_editor_posted_native(r)?;
    let result=with_session(n.session,|v|v.consume_owner_editor(h,r,n));
    // A genuine matching stale receipt cannot acquire new authority from a
    // later focus or binding. BUSY is non-consuming, cleanup stays owed.
    if result==Err(STALE){let _=h.ribbon_source_claim_event(r,crate::host::RibbonSourceOp::Cancel,false);}
    result
}
pub(crate) fn ribbon_source_applied(h:&RuneHost,ack:crate::host::RibbonSourceApplied,revoke:bool)->Result<(),Code>{
    may_enter()?;with_session(ack.fence.session,|v|v.source_applied(h,ack,revoke))
}

unsafe fn size_checked<T:Copy>(p:*const T)->Result<T,Code>{
    if p.is_null(){return Err(BAD_ARGUMENT)}
    // Caller owns at least the header. Inspect it before reading the remaining record.
    if unsafe{p.cast::<u32>().read_unaligned()} as usize!=std::mem::size_of::<T>(){return Err(BAD_ARGUMENT)}
    Ok(unsafe{p.read_unaligned()})
}
fn geometry(w:u32,h:u32,scale:f32,zero_ok:bool)->Result<(f32,f32),Code>{
    if !scale.is_finite()||scale<1.0||(!zero_ok&&(w==0||h==0)){return Err(BAD_ARGUMENT)}
    // wgpu rejects a surface beyond the adapter limit. This is a geometry sanity
    // check, not permission to exceed the actual native drawable's dimensions.
    if w>32768||h>32768{return Err(OUT_OF_RANGE)}
    let vp=(w as f32/scale,h as f32/scale); if !vp.0.is_finite()||!vp.1.is_finite(){return Err(OUT_OF_RANGE)} Ok(vp)
}
struct Surface {display:RawDisplayHandle,window:RawWindowHandle,viewport:(f32,f32),scale:f32,pixels:(u32,u32),strict_owner_cell:bool}
fn surface(s:RuneEmbedSurfaceV1)->Result<Surface,Code>{
    if s.reserved!=0{return Err(BAD_ARGUMENT)}
    let viewport=geometry(s.width_px,s.height_px,s.scale,false)?;
    let strict_owner_cell=s.kind==4;
    if strict_owner_cell&&!cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
    let kind=if strict_owner_cell{1}else{s.kind};
    let (display,window)=platform_handles(kind,s.display,s.window)?;
    #[cfg(windows)]
    if strict_owner_cell{
        #[link(name="user32")]unsafe extern "system"{fn GetClassLongPtrW(window:isize,index:i32)->usize;}
        // Actual CS_DBLCLKS native window-class contract (GCL_STYLE).
        if unsafe{GetClassLongPtrW(s.window as isize,-26)}&8==0{return Err(UNSUPPORTED)}
    }
    Ok(Surface{display,window,viewport,scale:s.scale,pixels:(s.width_px,s.height_px),strict_owner_cell})
}
#[cfg(windows)]
fn platform_handles(kind:u32,display:usize,window:usize)->Result<(RawDisplayHandle,RawWindowHandle),Code>{
    use rune::raw_window_handle::{WindowsDisplayHandle,Win32WindowHandle};
    use std::num::NonZeroIsize;
    #[link(name="user32")] unsafe extern "system"{fn GetWindowThreadProcessId(window:isize,pid:*mut u32)->u32;fn GetWindowLongPtrW(window:isize,index:i32)->isize;}
    #[link(name="kernel32")] unsafe extern "system"{fn GetCurrentThreadId()->u32;fn GetCurrentProcessId()->u32;}
    if kind!=1{return Err(UNSUPPORTED)}
    let hwnd=NonZeroIsize::new(window as isize).ok_or(BAD_ARGUMENT)?;
    if display!=0{return Err(BAD_ARGUMENT)}
    let mut pid=0; let tid=unsafe{GetWindowThreadProcessId(hwnd.get(),&mut pid)};
    if tid==0||pid!=unsafe{GetCurrentProcessId()} {return Err(BAD_ARGUMENT)}
    if tid!=unsafe{GetCurrentThreadId()}{return Err(WRONG_THREAD)}
    if unsafe{GetWindowLongPtrW(hwnd.get(),-16)}&0x4000_0000==0{return Err(BAD_ARGUMENT)}
    Ok((RawDisplayHandle::Windows(WindowsDisplayHandle::new()),RawWindowHandle::Win32(Win32WindowHandle::new(hwnd))))
}
#[cfg(target_os="linux")]
fn platform_handles(kind:u32,display:usize,window:usize)->Result<(RawDisplayHandle,RawWindowHandle),Code>{
    use rune::raw_window_handle::{XlibDisplayHandle,XlibWindowHandle};
    use std::ptr::NonNull;
    #[repr(C)] struct Cookie {sequence:u32}
    #[repr(C)] struct TreeReply {response_type:u8,pad:u8,sequence:u16,length:u32,root:u32,parent:u32}
    #[link(name="X11")] unsafe extern "C"{
        fn XFlush(display:*mut c_void)->i32;
        fn XScreenCount(display:*mut c_void)->i32;
        fn XRootWindow(display:*mut c_void,screen:i32)->std::ffi::c_ulong;
    }
    // The stable SONAME is also present on systems without the Xlib/XCB
    // development symlink. Never change event-queue ownership on GTK's display.
    #[link(name="libX11-xcb.so.1",kind="dylib",modifiers="+verbatim")]
    unsafe extern "C"{fn XGetXCBConnection(display:*mut c_void)->*mut c_void;}
    #[link(name="xcb")] unsafe extern "C"{
        fn xcb_query_tree(c:*mut c_void,id:u32)->Cookie;
        fn xcb_query_tree_reply(c:*mut c_void,cookie:Cookie,error:*mut *mut c_void)->*mut TreeReply;
    }
    unsafe extern "C"{fn free(p:*mut c_void);}
    if kind!=2{return Err(UNSUPPORTED)}
    let d=NonNull::new(display as *mut c_void).ok_or(BAD_ARGUMENT)?;
    if window==0 || window>u32::MAX as usize{return Err(BAD_ARGUMENT)}
    // Xlib display is borrowed for this attachment; the XID must belong to that
    // display and the calling GUI thread. Never open a second X server connection.
    let screen=unsafe{
        // A checked XCB request returns BadWindow here, without installing a
        // process-wide Xlib error handler or aborting the caller on stale XIDs.
        XFlush(d.as_ptr());let c=XGetXCBConnection(d.as_ptr());if c.is_null(){return Err(BAD_ARGUMENT)}
        let mut error=std::ptr::null_mut();let reply=xcb_query_tree_reply(c,xcb_query_tree(c,window as u32),&mut error);
        if !error.is_null()||reply.is_null(){free(error);free(reply.cast());return Err(BAD_ARGUMENT)}
        let root=(*reply).root;let parent=(*reply).parent;free(reply.cast());if parent==0||parent==root{return Err(BAD_ARGUMENT)}
        (0..XScreenCount(d.as_ptr())).find(|&n|XRootWindow(d.as_ptr(),n)==std::ffi::c_ulong::from(root)).ok_or(BAD_ARGUMENT)?
    };
    Ok((RawDisplayHandle::Xlib(XlibDisplayHandle::new(Some(d),screen)),RawWindowHandle::Xlib(XlibWindowHandle::new(window as _))))
}

/// # Safety
/// The host outlives the session, the native child/display outlive the binding,
/// and both outputs must be writable. Wake callbacks must be nonblocking posts.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_open_v1(host:*mut RuneHost,s:*const RuneEmbedSurfaceV1,wake:Option<EmbedWakeCallback>,ctx:*mut c_void,session:*mut u64,generation:*mut u32)->Code{
    crate::call(||{
        if session.is_null()||generation.is_null(){return Err(BAD_ARGUMENT)}
        unsafe{session.write(0);generation.write(0);}
        may_enter()?;let wake=wake.ok_or(BAD_ARGUMENT)?;
        let h=unsafe{crate::host_ref(host)?};let s=surface(unsafe{size_checked(s)?})?;
        let scope=h.open_embedded_gui()?;
        if h.owner_cell_mode()?&&!s.strict_owner_cell{return Err(UNSUPPORTED)}
        let client=scope.client();let snapshot=client.snapshot(None)?.ok_or(UNKNOWN_CONTROL)?;
        let id=next_id()?;let gate=Arc::new(WakeGate::new(id));let weak=Arc::downgrade(&gate);
        crate::fonts::seal();let mut state=WindowState::from_snapshot(client,snapshot,None);
        state.studio.set_renderer_policy(rune::CpuFirst::Off);
        let mut spec=AppSpec::without_init("Embedded Rune",s.viewport,view::view);spec.setup=Some(setup);spec.poll=Some(poll);
        let scheme=state.theme.mode().scheme();
        let app=spec.with_state(state).color_scheme(scheme).tab_visits_controls(true)
            .on_visibility(|s,shown,tx| {s.documents.visibility(shown);super::studio::visibility(s,shown,tx);})
            .modifier_keys().preserve_host_focus(true);
        let mut ui=unsafe{LayerHost::from_window_handle_app(s.display,s.window,app,s.viewport,s.scale,h.theme_info().dark,
                  Arc::new(move||{if let Some(g)=weak.upgrade(){g.notify()}}))}
                  .map_err(|e|{eprintln!("Rune embedded GPU surface: {e}");UNSUPPORTED})?.with_system_clipboard();
        // Desktop LayerHost does not apply the App focus handoff flag.
        ui.runtime_mut().core_mut().set_preserve_host_focus(true);
        let v=Session{gate:gate.clone(),ui,_scope:scope,generation:1,bound:true,requested_visible:true,nonzero:true,
            native_input:input::NativeInputState::default(),
            source_v2:false,source_activation:1,source_last_tag:input::native_tag_floor(),source_arrival:0,
            cell_strict:s.strict_owner_cell,cell_sent:false,cell_geometry:1,cell_focus:1,cell_focused:false,cell_pixels:Some((s.pixels.0,s.pixels.1,s.scale)),
             #[cfg(windows)]cell_window_activation:1,#[cfg(windows)]cell_window_frame:0,#[cfg(windows)]cell_window_input:0,#[cfg(windows)]cell_window_quarantined:false,
             menu_viewport:1,menu_geometry:None,menu_focused:false,
            popup_overlay:popup::PopupOverlay::new(id,1,s.pixels,s.scale)};
        SESSIONS.with(|m|{m.borrow_mut().insert(id,Rc::new(Slot{id,value:RefCell::new(Some(v))}));});
        lock(&OWNERS).insert(id,thread::current().id());unsafe{session.write(id);generation.write(1)}
        gate.install(wake,ctx,1);gate.notify();Ok(())
    })
}
/// # Safety
/// As for open; caller has already unbound the prior surface and the new surface
/// must remain valid until unbind/close. Binding does not rebuild the UI runtime.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_bind_v1(id:u64,s:*const RuneEmbedSurfaceV1,wake:Option<EmbedWakeCallback>,ctx:*mut c_void,generation:*mut u32)->Code{
    crate::call(||{
        if generation.is_null(){return Err(BAD_ARGUMENT)}unsafe{generation.write(0)}
        with_session(id,|v|{
            if v.bound{return Err(BUSY)}
            let cb=wake.ok_or(BAD_ARGUMENT)?;let s=surface(unsafe{size_checked(s)?})?;
            if s.strict_owner_cell!=v.cell_strict||(v.ui.runtime().state.client.owner_cell_mode()?&&!s.strict_owner_cell){return Err(UNSUPPORTED)}
            let gen=v.generation.checked_add(1).ok_or(OUT_OF_RANGE)?;
            unsafe{v.ui.attach_window_handle(s.display,s.window,s.viewport,s.scale)}.map_err(|e|{eprintln!("Rune embedded bind: {e}");UNSUPPORTED})?;
            v.native_input.clear_keys();
            v.bound=true;v.nonzero=true;v.generation=gen;v.popup_overlay.rebind(gen,s.pixels,s.scale);v.gate.install(cb,ctx,gen);
            v.cell_geometry=1;v.cell_focus=1;v.cell_focused=false;v.cell_pixels=Some((s.pixels.0,s.pixels.1,s.scale));
             #[cfg(windows)]{v.cell_window_activation=1;v.cell_window_frame=0;v.cell_window_input=0;v.cell_window_quarantined=false;}
            v.owner_menu_resize((s.pixels.0,s.pixels.1,s.scale),true)?;
            unsafe{generation.write(gen)}
            if v.requested_visible {v.transition(false)} else {v.gate.enable(false)}
            Ok(())
        })
    })
}
#[no_mangle]
pub extern "C" fn rune_bridge_embed_unbind_v1(id:u64)->Code{
    crate::call(||with_session(id,|v|{
        if !v.bound{return Err(STALE)}
        v.ui.runtime().state.client.owner_header_detach_allowed()?;
        v.native_input.clear_keys();let _=v.source_retire();v.cell_detach()?;let live=v.live();v.bound=false;v.transition(live);v.gate.clear();v.ui.detach_surface();Ok(())
    }))
}
#[no_mangle]
pub extern "C" fn rune_bridge_embed_close_v1(id:u64)->Code{
    crate::call(||{let mut lease=InUse::acquire(id)?;lease.value.as_ref().expect("live session").ui.runtime().state.client.owner_header_detach_allowed()?;let _=lease.value.as_mut().expect("live session").source_retire();lease.value.as_mut().expect("live session").cell_detach()?;let v=lease.value.take().expect("live session");v.gate.clear();
        SESSIONS.with(|m|{m.borrow_mut().remove(&id);});lock(&OWNERS).remove(&id);
        drop(v);Ok(())})
}
#[no_mangle]
pub extern "C" fn rune_bridge_embed_resize_v1(id:u64,w:u32,h:u32,scale:f32)->Code{
    crate::call(||with_session(id,|v|{
        if !v.bound{return Err(STALE)}
        let vp=geometry(w,h,scale,true)?;let before=v.live();v.nonzero=w>0&&h>0;
        v.popup_overlay.resize((w,h),scale);
        if v.cell_pixels!=Some((w,h,scale)){v.cell_pixels=Some((w,h,scale));v.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();v.cell_geometry_changed()?;}
        v.owner_menu_resize((w,h,scale),false)?;
        if v.nonzero{v.ui.resize(vp,scale);}
        v.transition(before);if v.live(){v.gate.notify()} Ok(())
    }))
}
/// Bounded client-relative physical popup rectangle, half-open right/bottom.
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct RuneEmbedPopupRectV1 {
    pub left:u32,pub top:u32,pub right:u32,pub bottom:u32,
}

/// One atomic bounded popup geometry witness. Closed/pending/unsupported
/// records have no rectangles. The fixed array avoids two-read races and
/// contains at most the root plus the schema's maximum nested menu depth.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct RuneEmbedPopupSnapshotV1 {
    pub size:u32,pub status:u32,pub generation:u32,pub rect_count:u32,
    pub session:u64,pub viewport:u64,pub frame:u64,pub popup:u64,
    pub width_px:u32,pub height_px:u32,pub scale:f32,pub reserved:u32,
    pub rects:[RuneEmbedPopupRectV1;33],
}
impl Default for RuneEmbedPopupSnapshotV1 {
    fn default()->Self {
        Self{size:0,status:0,generation:0,rect_count:0,session:0,viewport:0,frame:0,popup:0,
            width_px:0,height_px:0,scale:0.,reserved:0,rects:[RuneEmbedPopupRectV1::default();33]}
    }
}
const _: () = {
    assert!(std::mem::size_of::<RuneEmbedPopupRectV1>()==16);
    assert!(std::mem::size_of::<RuneEmbedPopupSnapshotV1>()==592);
    assert!(std::mem::offset_of!(RuneEmbedPopupSnapshotV1, session)==16);
    assert!(std::mem::offset_of!(RuneEmbedPopupSnapshotV1, width_px)==48);
    assert!(std::mem::offset_of!(RuneEmbedPopupSnapshotV1, rects)==64);
};

/// Explicit, owner-thread-only opt-in for a bounded Windows client presenter.
#[no_mangle]
pub extern "C" fn rune_bridge_embed_popup_mode_v1(id:u64,generation:u32,enabled:u32)->Code {
    crate::call(|| {
        if enabled>1{return Err(BAD_ARGUMENT)}
        with_session(id,|v| {
            if !v.bound||v.generation!=generation{return Err(STALE)}
            if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
            if v.popup_overlay.is_enabled()!=(enabled!=0){
                let _=v.source_retire();
                v.popup_overlay.set_enabled(v.ui.runtime_mut(),enabled!=0);
                if v.live(){v.gate.notify()}
            }
            Ok(())
        })
    })
}

/// # Safety
/// The caller provides a writable record of exactly out_size bytes. A wrong
/// size or null pointer performs no write. Otherwise all fields are zeroed
/// before session validation; reserved and unused rectangles remain zero.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_popup_snapshot_v1(id:u64,generation:u32,out:*mut RuneEmbedPopupSnapshotV1,out_size:u32)->Code {
    crate::call(|| {
        if out.is_null()||out_size as usize!=std::mem::size_of::<RuneEmbedPopupSnapshotV1>(){return Err(BAD_ARGUMENT)}
        unsafe { out.write_unaligned(RuneEmbedPopupSnapshotV1::default()); }
        with_session(id,|v| {
            if !v.bound||v.generation!=generation{return Err(STALE)}
            if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
            let snapshot=v.popup_overlay.snapshot(v.ui.runtime(),v.live());
            let (pixels,scale)=v.popup_overlay.geometry();
            let mut result=RuneEmbedPopupSnapshotV1{
                size:std::mem::size_of::<RuneEmbedPopupSnapshotV1>() as u32,
                status:match snapshot.status {popup::Status::Closed=>0,popup::Status::Pending=>1,
                    popup::Status::Presented=>2,popup::Status::Unsupported=>3},
                generation:snapshot.fence.binding,session:snapshot.fence.session,
                viewport:snapshot.fence.viewport,frame:snapshot.fence.frame,popup:snapshot.fence.popup,
                width_px:pixels.0,height_px:pixels.1,scale,..Default::default()
            };
            if snapshot.rects.len()>result.rects.len(){return Err(OUT_OF_RANGE)}
            result.rect_count=snapshot.rects.len() as u32;
            for (dst,src) in result.rects.iter_mut().zip(snapshot.rects){
                *dst=RuneEmbedPopupRectV1{left:src.left,top:src.top,right:src.right,bottom:src.bottom};
            }
            unsafe { out.write_unaligned(result); }
            Ok(())
        })
    })
}

/// # Safety
/// out_changed is writable. Dismisses the whole current supported menu,
/// never a row or replayed pointer. Old root tokens are idempotent no-ops;
/// a binding/viewport mismatch or impossible future frame is STALE.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_popup_dismiss_v1(id:u64,generation:u32,viewport:u64,frame:u64,token:u64,out_changed:*mut u32)->Code {
    crate::call(|| {
        if out_changed.is_null(){return Err(BAD_ARGUMENT)}
        unsafe {out_changed.write_unaligned(0);}
        if token==0{return Err(BAD_ARGUMENT)}
        with_session(id,|v| {
            if !v.bound||v.generation!=generation{return Err(STALE)}
            if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
            let live=v.live();
            let current=v.popup_overlay.snapshot(v.ui.runtime(),live).fence;
            if current.viewport!=viewport||frame>current.frame{return Err(STALE)}
            let expected=popup::Fence{session:id,binding:generation,viewport,frame,popup:token};
            let changed=v.popup_overlay.dismiss(v.ui.runtime_mut(),live,expected);
            if changed&&live{v.gate.notify()}
            unsafe {out_changed.write_unaligned(u32::from(changed));}
            Ok(())
        })
    })
}

/// Explicit native-owner attestation of the actually applied bounded popup
/// cause: 0 invalidated, 1 observed outside down, 2 owner deactivated.
/// Invalidation retains v1 semantics. Other causes must be genuine host
/// observations, never invented to invoke an owner close business action.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_popup_dismiss_v2(
    id:u64,generation:u32,viewport:u64,frame:u64,token:u64,cause:u32,out_changed:*mut u32
)->Code{
    if cause==0{return unsafe{rune_bridge_embed_popup_dismiss_v1(id,generation,viewport,frame,token,out_changed)}}
    crate::call(||{
        use crate::ribbon::owner_menu::actor::CloseReason;
        if out_changed.is_null(){return Err(BAD_ARGUMENT)}
        unsafe{out_changed.write_unaligned(0);}
        let reason=match cause{1=>CloseReason::OutsideObserved,2=>CloseReason::OwnerDeactivated,_=>return Err(BAD_ARGUMENT)};
        if token==0||frame==0{return Err(BAD_ARGUMENT)}
        with_session(id,|v|{
            if !v.bound||v.generation!=generation{return Err(STALE)}
            if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
            let live=v.live();
            let current=v.popup_overlay.snapshot(v.ui.runtime(),live);
            if current.fence.viewport!=viewport||frame>current.fence.frame{return Err(STALE)}
            let expected=popup::Fence{session:id,binding:generation,viewport,frame,popup:token};
            let changed=v.popup_overlay.dismiss_observed(v.ui.runtime_mut(),live,expected,reason);
            if changed&&live{v.gate.notify()}
            unsafe{out_changed.write_unaligned(u32::from(changed));}Ok(())
        })
    })
}

fn frame_policy(drew:bool,animating:bool,close:bool,wake:Option<f64>)->(u32,u32){
    let flags=u32::from(drew)|(u32::from(animating)<<1)|(u32::from(close)<<2);
    let ms=wake.filter(|x|x.is_finite()&&*x>=0.0).map(|x|(1000.*x).ceil().clamp(1.,(u32::MAX-1) as f64) as u32).unwrap_or(u32::MAX);
    (flags,if animating{ms.min(16)}else{ms})
}
/// # Safety
/// Both output pointers must be writable. Idle/hidden means no timer (u32::MAX).
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_frame_v1(id:u64,out_flags:*mut u32,out_next_ms:*mut u32)->Code{
    crate::call(||{if out_flags.is_null()||out_next_ms.is_null(){return Err(BAD_ARGUMENT)}
        unsafe{out_flags.write(0);out_next_ms.write(u32::MAX)}
        with_session(id,|v|{if !v.bound{return Err(STALE)}v.gate.acknowledge();
            if v.live(){let f=v.draw_frame();let (flags,next)=frame_policy(f.drew,f.animating,v.ui.runtime().state.shutdown.get().is_some(),f.wake_after_secs);
                unsafe{out_flags.write(flags);out_next_ms.write(next);}}
            Ok(())
        })
    })
}
/// # Safety
/// Input and optional byte-counted UTF-8 text are borrowed only for this call.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_input_v1(id:u64,e:*const RuneEmbedInputV1,out_handled:*mut u32)->Code{
    crate::call(||{if out_handled.is_null(){return Err(BAD_ARGUMENT)}unsafe{out_handled.write(0)}
        with_session(id,|v|{if !v.bound{return Err(STALE)}let e=unsafe{size_checked(e)?};
            let t=unsafe{input::validate(&e)?};
            let _scope=rune_host::input::time::owner_scope(None);
            if v.cell_enabled(){
                v.ui.runtime_mut().state.owner_cell_ui.cancel_header_on_discrete(e.kind);
                if v.cell_sent&&v.ui.runtime().state.owner_cell_ui.header_native_tracking()&&matches!(e.kind,3|4|8|11|13|14){
                    v.ui.runtime().state.client.owner_cell_header_boundary(v.gate.id,u64::from(v.generation))?;
                }
                if v.cell_sent&&matches!(e.kind,2|5|6|7|9|10|12){
                    v.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();
                    v.ui.runtime().state.client.owner_cell_native_boundary(v.gate.id,u64::from(v.generation),None)?;
                }
                if matches!(e.kind,5|12){v.cell_focus_changed(false)?;}
            }
            let h=if v.cell_enabled()&&super::data_nav::owner_cell::untrusted(v.ui.runtime_mut(),&e,t){true}else{input::dispatch(v,&e,t)?};
            unsafe{out_handled.write(u32::from(h))}Ok(())})
    })
}

/// # Safety
/// The input record and optional byte-counted UTF-8 text must remain readable
/// until return. The output is writable and disjoint from both input buffers.
/// This entry is for native toolkit observations only; V1 remains the manual
/// input path. A stale/duplicate observation never falls through to V1.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_embed_input_v2(id:u64,e:*const RuneEmbedInputV2,out_handled:*mut u32)->Code {
    crate::call(|| {
        if out_handled.is_null(){return Err(BAD_ARGUMENT)}
        unsafe{out_handled.write_unaligned(0)}
        with_session(id,|v| {
            if !v.bound{return Err(STALE)}
            let e=unsafe{size_checked(e)?};
            let t=match unsafe{input::validate_v2(&e)}{Ok(t)=>t,Err(code)=>{
                #[cfg(all(windows,target_pointer_width="64"))]v.ui.runtime_mut().state.owner_cell_ui.cancel_header_on_discrete(14);
                return Err(code)
            }};
            let result=input::dispatch_v2(v,&e,t)?;
            unsafe{out_handled.write_unaligned(result.encode(e.flags&input::REQUEST_B1_ADMISSION!=0))};
            Ok(())
        })
    })
}

/// Retained CPU tests have genuine raster Drawn and owner worker but no
/// native HWND/LayerHost. Run the exact production packet validator and
/// dispatcher owner-cell boundary stages, not a mock worker or fake Session.
#[cfg(all(test,windows))]
pub(in crate::gui) struct RetainedOwnerCellIngress { state:input::NativeInputState,session:u64,generation:u32 }
#[cfg(all(test,windows))]
impl RetainedOwnerCellIngress {
    pub(in crate::gui) fn new(session:u64,generation:u32)->Self{Self{state:Default::default(),session,generation}}
    pub(in crate::gui) fn packet(&mut self,rt:&mut rune::Runtime<WindowState>,e:&RuneEmbedInputV2)->Result<(u64,bool),Code>{
        if let Err(code)=unsafe{input::validate_v2(e)}{
            rt.state.owner_cell_ui.cancel_header_on_discrete(14);return Err(code)
        }
        if let Err(code)=self.state.accept(self.generation,e){
            rt.state.owner_cell_ui.cancel_header_on_discrete(14);
            super::data_nav::owner_cell::clear_header_source_release(rt);return Err(code)
        }
        let tag=input::next_native_tag()?;
        #[cfg(all(windows,target_pointer_width="64"))]if super::data_nav::owner_cell::c2_live_edge_needed(rt){rt.state.client.c2_live_native_edge(self.session,u64::from(self.generation),tag,e)?;}
        if e.input.kind!=5{super::data_nav::owner_cell::clear_header_source_release(rt)}
        input::cell_header_boundary_stage(rt,e,self.session,u64::from(self.generation),true)?;
        let retained=if matches!(e.input.kind,2|5|6|7|9|10){
            input::cell_native_boundary_stage(rt,e,tag,self.session,u64::from(self.generation),true)?
        }else{false};
        Ok((tag,retained))
    }
}

// Retained CPU fixture only. The installed session gate and callback route
// are the real ones. The sink records a post on the invoking thread and
// intentionally does not create an HWND or process Win32 input.
#[cfg(all(test,windows,target_pointer_width="64"))]
pub(in crate::gui) mod binding_wake_probe {
    use super::*;
    use std::cell::Cell;
    thread_local! {static LOCAL:Cell<(u32,u64,u32)>=const{Cell::new((0,0,0))};}
    extern "C" fn post(_: *mut c_void,id:u64,generation:u32){
        LOCAL.with(|v|v.set((v.get().0.saturating_add(1),id,generation)));
    }
    pub(in crate::gui) struct Probe(Arc<WakeGate>);
    impl Probe {
        pub(in crate::gui) fn install(state:&mut WindowState)->Self{
            let gate=Arc::new(WakeGate::new(1));let weak=Arc::downgrade(&gate);
            gate.install(post,std::ptr::null_mut(),2);
            super::super::setup(state,Arc::new(move||{if let Some(g)=weak.upgrade(){g.notify()}}));
            let probe=Self(gate);
            probe.deliver_local(); // the actual installation wake
            probe
        }
        fn pending(&self)->bool{
            lock(&self.0.state).as_ref().is_some_and(|b|b.active&&b.generation==2&&b.pending)
        }
        pub(in crate::gui) fn no_local(&self){
            assert_eq!(LOCAL.with(Cell::get),(0,0,0),"no local wake expected");
        }
        pub(in crate::gui) fn before_ack(&self){
            self.no_local();
            // The caller first fences the worker with a snapshot read.
            self.0.acknowledge();
        }
        pub(in crate::gui) fn take_worker(&self){
            self.no_local();
            assert!(self.pending(),"missing worker stamp wake");
            self.0.acknowledge();
        }
        pub(in crate::gui) fn local_pending(&self){
            assert!(self.pending());
            assert_eq!(LOCAL.with(Cell::get),(1,1,2),"one exact local post on the owner thread");
        }
        pub(in crate::gui) fn deliver_local(&self){
            self.local_pending();
            self.0.acknowledge();
            LOCAL.with(|v|v.set((0,0,0)));
        }
    }
    impl Drop for Probe {fn drop(&mut self){self.0.clear();}}
}
