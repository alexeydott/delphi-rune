// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#[path = "animation_index.rs"]
mod animation_index;
#[path = "control_host.rs"]
mod control_host;
#[path = "owner_tree_host.rs"]
mod owner_tree_host;
pub(crate) use owner_tree_host::BufferedTreePublication;
#[path="owner_cell_host.rs"]
mod owner_cell_host;
#[path="owner_header_host.rs"]
mod owner_header_host;
#[cfg(all(windows,target_pointer_width="64"))]
pub(crate) use owner_header_host::body_worker::{BodyWorkerRequest,BodyWorkerReply};
#[path="owner_header_facet_host.rs"]
pub(crate) mod owner_header_facet_host;
#[path="owner_header_paged_host.rs"]
pub(crate) mod owner_header_paged_host;
#[path="owner_header_facet_wire.rs"]
pub(crate) mod owner_header_facet_wire;
#[path="owner_header_detail_host.rs"]
pub(crate) mod owner_header_detail_host;
#[cfg(all(windows,target_pointer_width="64"))]
#[path="owner_header_detail_tree_host.rs"]
pub(crate) mod owner_header_detail_tree_host;
#[path="owner_header_detail_wire.rs"]
pub(crate) mod owner_header_detail_wire;
pub(crate) use owner_cell_host::NativeCellScope;
#[path="owner_cell_window_host.rs"]
mod owner_cell_window_host;
pub(crate) use owner_cell_window_host::{WindowView,WindowReceipt};
#[cfg(windows)]pub(crate) use owner_cell_window_host::WindowObservation;
#[path="ribbon_menu_host.rs"]
mod ribbon_menu_host;
pub(crate) use ribbon_menu_host::{OwnerMenuView,MenuGuiScope,NativeMenuFence};
#[path="ribbon_source_host.rs"]
mod ribbon_source_host;
pub(crate) use ribbon_source_host::{RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp,RibbonSourceNative,
    RibbonSourceExposure,RibbonSourceInputProof,RibbonSourceTerminal,RibbonSourceAnchor,RibbonSourceContinuation,SourceContinuationMode,RibbonSourceGeometry,RibbonSourcePanel,RibbonSourcePanelRole,RibbonSourceApplied,MAX_SOURCE_EXPOSURE_BYTES};
#[cfg(test)]
#[path = "receipt_generation_tests.rs"]
mod receipt_generation_tests;

use std::cell::Cell;
use std::collections::VecDeque;
use std::ffi::{c_void, CString};
use std::sync::{atomic::{AtomicBool, AtomicU64, Ordering}, mpsc::sync_channel, Arc, Condvar, Mutex};
use std::thread::{Builder, JoinHandle};
#[cfg(any(windows, target_os = "linux"))]
use std::rc::{Rc, Weak};

use crate::{Code, EventCallback, UiNode, BAD_ARGUMENT, HOST_ERROR, NO_CALLBACK, UNKNOWN_CONTROL};
#[cfg(any(windows, target_os = "linux"))]
use crate::{OUT_OF_RANGE, STALE};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct ViewStamp {
    generation: u64,
    pub(crate) epoch: u64,
    pub(crate) geometry_revision: u64,
    pub(crate) control_scope: u64,
}
impl ViewStamp {
    pub(crate) fn generation(self)->u64{self.generation}
}

#[derive(Default)]
pub(crate) struct State {
    pub(crate) tree: Option<UiNode>,
    animation_index: Option<animation_index::AnimationIndex>,
    image_area: u64,
    pub(crate) overlays: crate::overlay_model::Sessions,
    stamp: ViewStamp,
    widget_scopes: control_host::Scopes,
    owner_trees: std::collections::HashMap<String, crate::data_nav::owner_tree::Model>,
    owner_cells:crate::owner_cell::Book,
    owner_headers:crate::owner_header::Book,
    owner_detail:Option<owner_header_detail_host::DetailHost>,
    #[cfg(all(windows,target_pointer_width="64"))]owner_detail_tree:Option<crate::owner_header::detail_tree_model::actor::Actor>,
    // Visual observation only; never a business/native source receipt.
    // Bound to the exact actual frame/native lease and current root pair.
    #[cfg(all(windows,target_pointer_width="64"))]owner_detail_tree_renderer:Option<owner_header_detail_tree_host::RendererFrame>,
    cell_windows:owner_cell_window_host::WindowHost,
    cell_native:Option<NativeCellScope>,
    cell_native_floor:Option<NativeCellScope>,
    owner_menu:Option<ribbon_menu_host::OwnerMenuHost>,
    menu_gui_scope:Option<MenuGuiScope>,
    ribbon_source:ribbon_source_host::RibbonSourceBook,
}

// These IDs are opaque for the lifetime of the loaded library, including across
// host destruction/recreation. Revisions still belong to each widget or Ribbon.
// The atomic supplies uniqueness only; publication is serialized by each host FIFO.
static DOCUMENT_GENERATIONS: AtomicU64 = AtomicU64::new(0);

fn reserve_generation(source: &AtomicU64) -> Result<u64, Code> {
    source.try_update(Ordering::Relaxed, Ordering::Relaxed, |last| last.checked_add(1))
        .map(|last| last + 1)
        .map_err(|_| crate::OUT_OF_RANGE)
}

impl State {
    fn detail_lane_active(&self)->bool{
        let c1=self.owner_detail.is_some();
        #[cfg(all(windows,target_pointer_width="64"))]{return c1||self.owner_detail_tree.as_ref().is_some_and(|d|d.active())}
        #[cfg(not(all(windows,target_pointer_width="64")))]c1
    }
    fn detail_lane_busy(&self)->bool{
        let c1=self.owner_detail.as_ref().is_some_and(|d|!d.can_parent_change());
        // C2 exclusive positive root fence until exact idle disable.
        // Existing C1 idle permit behavior remains unchanged.
        #[cfg(all(windows,target_pointer_width="64"))]{return c1||self.owner_detail_tree.as_ref().is_some_and(|d|d.active())}
        #[cfg(not(all(windows,target_pointer_width="64")))]c1
    }
    fn headers_can_close(&self)->bool{self.owner_headers.can_close()&&!self.detail_lane_active()}
    fn headers_can_detach(&self)->bool{self.owner_headers.can_detach()&&!self.detail_lane_active()}
    fn headers_held(&self)->bool{self.owner_headers.held()||self.detail_lane_busy()}
    pub(crate) fn node(&mut self, name: &str, interactive: bool) -> Result<&mut UiNode, Code> {
        let root = self.tree.as_mut().ok_or(UNKNOWN_CONTROL)?;
        if interactive {
            if let Some(id) = self.widget_scopes.modal.as_deref() {
                return root.find(id, true).and_then(|scope| scope.find(name, true)).ok_or(UNKNOWN_CONTROL);
            }
        }
        root.find(name, interactive).ok_or(UNKNOWN_CONTROL)
    }

    pub(crate) fn try_replace_tree(&mut self, tree: UiNode) -> Result<(), Code> {
        self.replace_tree_from(tree, &DOCUMENT_GENERATIONS)
    }

    fn replace_tree_from(&mut self, tree: UiNode, source: &AtomicU64) -> Result<(), Code> {
        if !self.headers_can_close(){return Err(crate::BUSY)}
        // A rejected candidate can leave a gap; it must not change any live receipt.
        let epoch = reserve_generation(source)?;
        Self::validate_tree_receipts(&tree, epoch)?;
        self.owner_menu_retire();
        self.image_area = tree.image_area();
        self.overlays = Default::default();
        self.widget_scopes = control_host::Scopes::new(&tree);
        self.owner_trees.clear();
        self.owner_headers.reset_closed();
        // Exact document replacement already proved no active C2 or debt.
        // Old dormant scope/tombstone cannot become a new root family.
        #[cfg(all(windows,target_pointer_width="64"))]{self.owner_detail_tree=None;}
        #[cfg(all(windows,target_pointer_width="64"))]{self.owner_detail_tree_renderer=None;}
        self.clear_owner_cells();
        self.tree = Some(tree);
        self.animation_index = None;
        self.stamp.epoch = epoch;
        if self.widget_scopes.any { self.reconcile_control_scopes(); }
        Ok(())
    }

    // Existing internal UI fixtures install known-good trees directly.
    #[cfg(test)]
    pub(crate) fn replace_tree(&mut self, tree: UiNode) {
        self.try_replace_tree(tree).expect("fixture tree must have a valid receipt");
    }

    /// Internal model-side source group install; no public wire operation yet.
    /// Reserve nonreused identities in the actual worker, never from authored JSON.
    fn install_owner_editors(&mut self,mut group:crate::owner_editor::Group)->Result<(),Code>{
        if !group.unissued(){return Err(crate::INVALID_SCHEMA);}
        // Initial scope is one bounded owner group per document. No
        // unbounded aggregate cohort or replacement of former authority.
        fn any(n:&UiNode)->bool{n.owner_editor.is_some()||n.children.iter().any(any)}
        if self.tree.as_ref().is_some_and(any){return Err(crate::BUSY);}
        group.generation=reserve_generation(&DOCUMENT_GENERATIONS)?;
        for f in &mut group.fields{f.occurrence=reserve_generation(&DOCUMENT_GENERATIONS)?;}
        let group=group.prepare()?;
        for f in &group.fields{let n=self.node(&f.name,false)?;
            if n.owner_editor.is_some()||!n.accepts_owner_editor(f){return Err(crate::INVALID_SCHEMA);}
        }
        self.attach_owner_editor_group(group);Ok(())
    }
    // The exact complete target cohort was preflighted; no fallible publication
    // after the first node link. Arc holds the same immutable source group.
    fn attach_owner_editor_group(&mut self,group:std::sync::Arc<crate::owner_editor::Group>){
        fn walk(n:&mut UiNode,g:&std::sync::Arc<crate::owner_editor::Group>){
            if let Some(index)=g.fields.iter().position(|f|f.name==n.name){
                n.owner_editor=Some(crate::owner_editor::Link{group:g.clone(),index,retired:false});
            }
            for c in &mut n.children{walk(c,g);}
        }
        if let Some(tree)=&mut self.tree{walk(tree,&group);}
    }
    fn retire_exact_owner_editors(&mut self,name:&str,generation:u64,revision:u64,occurrence:u64){
        let Some(old)=self.node(name,false).ok().and_then(|n|n.owner_editor.as_ref())
            .filter(|l|l.matches(generation,revision,occurrence)).map(|l|l.group.clone())else{return;};
        fn walk(n:&mut UiNode,g:&std::sync::Arc<crate::owner_editor::Group>){
            if let Some(l)=&mut n.owner_editor{
                if std::sync::Arc::ptr_eq(&l.group,g){l.retired=true;}
            }
            for c in &mut n.children{walk(c,g);}
        }
        if let Some(tree)=&mut self.tree{walk(tree,&old);}
    }
    fn prepare_owner_editors_readback(&mut self,old:&std::sync::Arc<crate::owner_editor::Group>,
        next:crate::owner_editor::Group)->Result<std::sync::Arc<crate::owner_editor::Group>,Code>{
        let next=next.prepare()?;
        if !old.successor(&next){return Err(crate::STALE);}
        for (i,f) in next.fields.iter().enumerate(){let n=self.node(&f.name,false)?;
            if !n.accepts_owner_editor(f)||!n.owner_editor.as_ref().is_some_and(|l|!l.retired&&l.index==i&&std::sync::Arc::ptr_eq(&l.group,old)){
                return Err(crate::STALE);}
        }
        Ok(next)
    }

    pub(crate) fn install_ribbon(
        &mut self, name: &str, model: crate::ribbon::RibbonModel,
    ) -> Result<(), Code> {
        self.install_ribbon_from(name, model, &DOCUMENT_GENERATIONS)
    }

    fn install_ribbon_from(
        &mut self, name: &str, mut model: crate::ribbon::RibbonModel, source: &AtomicU64,
    ) -> Result<(), Code> {
        if self.node(name,false)?.kind!="ribbon"{return Err(UNKNOWN_CONTROL);}
        model.generation = reserve_generation(source)?;
        self.owner_menu_retire_target(name);
        let node=self.node(name,false)?;
        let changes_scope = node.ribbon.as_deref().is_some_and(control_host::open_file)
            || control_host::open_file(&model);
        node.ribbon = Some(Arc::new(model));
        if changes_scope { self.invalidate_control_scope(); }
        Ok(())
    }

    pub(crate) fn ribbon_model(
        &mut self, name: &str, interactive: bool,
    ) -> Result<Arc<crate::ribbon::RibbonModel>, Code> {
        let node = self.node(name, interactive)?;
        if node.kind != "ribbon" { return Err(UNKNOWN_CONTROL); }
        node.ribbon.clone().ok_or(UNKNOWN_CONTROL)
    }

    pub(crate) fn patch_ribbon(&mut self, name: &str, json: &str) -> Result<bool, Code> {
        let old = self.ribbon_model(name, false)?;
        let new = old.patched(json)?;
        if old.revision == new.revision { return Ok(false); }
        if control_host::open_file(&old) != control_host::open_file(&new) { self.invalidate_control_scope(); }
        self.publish_ribbon_candidate(name,new)?;
        Ok(true)
    }

    pub(crate) fn set_image(
        &mut self,
        name: &str,
        raster: Option<crate::image::Raster>,
    ) -> Result<(), Code> {
        let prior_area = self.image_area;
        let node = self.node(name, false)?;
        if node.kind != "image" {
            return Err(UNKNOWN_CONTROL);
        }
        let area = prior_area - node.raster.as_ref().map_or(0, crate::image::Raster::area)
            + raster.as_ref().map_or(0, crate::image::Raster::area);
        if area > crate::image::MAX_TREE_PIXELS {
            return Err(crate::OUT_OF_RANGE);
        }
        node.raster = raster;
        self.image_area = area;
        Ok(())
    }

    #[cfg(any(windows, target_os = "linux"))]
    fn check_epoch(&self, stamp: ViewStamp) -> Result<(), Code> {
        if stamp.epoch != self.stamp.epoch {
            return Err(STALE);
        }
        Ok(())
    }

    /// Mark a validated layout mutation; this deliberately keeps node identity and edit/scroll history.
    pub(crate) fn invalidate_geometry(&mut self) {
        self.stamp.geometry_revision = self.stamp.geometry_revision.wrapping_add(1);
    }

    pub(crate) fn apply_nav(
        &mut self,
        name: &str,
        interactive: bool,
        action: &crate::data_nav::Action,
    ) -> Result<(), Code> {
        if self.detail_lane_busy(){return Err(crate::BUSY)}
        let n = self.node(name, interactive)?;
        let changes_geometry = action.changes_geometry(n);
        let changes_scope = changes_geometry && matches!(n.kind.as_str(), "tabs" | "disclosure");
        action.apply(n)?;
        if changes_scope { self.invalidate_control_scope(); }
        if changes_geometry {
            self.invalidate_geometry();
        }
        Ok(())
    }

    pub(crate) fn owner_table_state(
        &mut self, name: &str,
    ) -> Result<(Arc<crate::data_nav::Spec>, bool, u64), Code> {
        let n = self.node(name, false)?;
        if n.kind != "table" {
            return Err(UNKNOWN_CONTROL);
        }
        let spec = &n.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0;
        if spec.owner_cell_window.is_some(){return Err(crate::UNSUPPORTED)}
        if spec.owner_version.is_none() {
            return Err(UNKNOWN_CONTROL);
        }
        let spec = spec.clone();
        let (interactive, scope) = self.owner_table_scope(name)?;
        debug_assert_eq!(spec.owner_scope, Some(crate::data_nav::owner::Scope { interactive, token: scope }));
        Ok((spec, interactive, scope))
    }

    pub(crate) fn owner_table_patch(
        &mut self, name: &str, patch: crate::data_nav::owner::Patch,
    ) -> Result<crate::data_nav::owner::Version, Code> {
        use crate::data_nav::owner::Patch;
        self.check_header_ordinary(name)?;
        let n = self.node(name, false)?;
        if n.data_nav.as_ref().is_some_and(|n|n.0.owner_cell.is_some()){return Err(crate::STALE)}
        match patch {
            Patch::Install { snapshot } => {
                let version = snapshot.install(n, reserve_generation(&DOCUMENT_GENERATIONS)?)?;
                self.activate_owner_table_scope();
                Ok(version)
            }
            Patch::Replace { expected, snapshot } => snapshot.replace(n, expected),
        }
    }

    fn mutate<T>(
        &mut self,
        geometry_may_change: bool,
        f: impl FnOnce(&mut Self) -> Result<T, Code>,
    ) -> Result<T, Code> {
        self.mutate_if(geometry_may_change, |s| f(s).map(|value| (value, true)))
    }

    fn mutate_if<T>(
        &mut self,
        geometry_may_change: bool,
        f: impl FnOnce(&mut Self) -> Result<(T, bool), Code>,
    ) -> Result<T, Code> {
        if geometry_may_change&&self.detail_lane_busy(){return Err(crate::BUSY)}
        let prior_popup = self.widget_scopes.any.then(|| self.overlays.popup.as_ref().map(|p| p.serial));
        let (value, changed) = f(self)?;
        if changed {
            if geometry_may_change {
                self.invalidate_geometry();
            }
            self.overlays.prune(self.tree.as_ref());
            if prior_popup.is_some_and(|p| p != self.overlays.popup.as_ref().map(|p| p.serial)) {
                self.invalidate_control_scope();
            }
            if self.widget_scopes.dirty { self.reconcile_control_scopes(); }
            self.owner_menu_sync();
            self.ribbon_source_reconcile();
            self.stamp.generation = self.stamp.generation.wrapping_add(1);
        }
        Ok(value)
    }
}

type Job = Box<dyn FnOnce(&mut State) + Send>;

#[derive(Default)]
struct Pending {
    jobs: VecDeque<Job>,
    closed: bool,
}

#[cfg(any(windows, target_os = "linux"))]
type WindowWaker = Arc<dyn Fn() + Send + Sync>;

#[derive(Default)]
struct Queue {
    theme: Arc<crate::theme::ThemeState>,
    // Independent prospective registration/debt witness survives worker
    // failure. Default-off hosts do not acquire a new shutdown dependency.
    owner_header_possible: AtomicBool,
    pending: Mutex<Pending>,
    ready: Condvar,
    #[cfg(any(windows, target_os = "linux"))]
    wake_window: Mutex<Option<WindowWaker>>,
    #[cfg(any(windows, target_os = "linux"))]
    window_active: AtomicBool,
}

impl Queue {
    fn push(&self, job: Job) -> Result<(), Code> {
        let mut pending = self.pending.lock().map_err(|_| HOST_ERROR)?;
        if pending.closed {
            return Err(HOST_ERROR);
        }
        pending.jobs.push_back(job);
        self.ready.notify_one();
        Ok(())
    }

    fn next(&self) -> Option<Job> {
        let pending = self.pending.lock().ok()?;
        let mut pending = self
            .ready
            .wait_while(pending, |p| !p.closed && p.jobs.is_empty())
            .ok()?;
        pending.jobs.pop_front()
    }

    fn close(&self, cancel: bool) {
        let mut pending = self.pending.lock().unwrap_or_else(|e| e.into_inner());
        pending.closed = true;
        if cancel {
            pending.jobs.clear();
        }
        self.ready.notify_all();
    }

    fn run<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut State) -> Result<T, Code> + Send + 'static,
    ) -> Result<T, Code> {
        let (tx, rx) = sync_channel(1);
        self.push(Box::new(move |s| {
            let _ = tx.send(f(s));
        }))?;
        rx.recv().map_err(|_| HOST_ERROR)?
    }

    #[cfg(any(windows, target_os = "linux"))]
    fn wake_ui(&self) {
        let waker = self.wake_window.lock().ok().and_then(|slot| slot.clone());
        if let Some(wake) = waker {
            // No state or request lock on the GUI wake path. A stale/panicking platform
            // waker must not kill the state worker.
            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| wake()));
        }
    }

    #[cfg(any(windows, target_os = "linux"))]
    fn swap_waker(&self, waker: Option<WindowWaker>) -> Result<(), Code> {
        // Drop the replaced platform handle outside the lock.
        let old = std::mem::replace(
            &mut *self.wake_window.lock().map_err(|_| HOST_ERROR)?,
            waker,
        );
        drop(old);
        Ok(())
    }
}

thread_local! {
    static CALLBACK_ACTIVE: Cell<bool> = const { Cell::new(false) };
    static CALLBACK_DEPTH: Cell<u32> = const { Cell::new(0) };
}

pub(crate) fn in_callback() -> bool {
    CALLBACK_ACTIVE.with(Cell::get)
}

pub(crate) fn callback_depth()->u32{CALLBACK_DEPTH.with(Cell::get)}

struct CallbackGuard(bool,u32);

impl CallbackGuard {
    fn enter() -> Self {
        Self(CALLBACK_ACTIVE.with(|flag| flag.replace(true)),CALLBACK_DEPTH.with(|d|{let n=d.get();d.set(n.saturating_add(1));n}))
    }
}

impl Drop for CallbackGuard {
    fn drop(&mut self) {
        CALLBACK_ACTIVE.with(|flag| flag.set(self.0));
        CALLBACK_DEPTH.with(|d|d.set(self.1));
    }
}

/// Mark every synchronous foreign callback consistently, including close queries.
/// Callers still must not unwind across the C ABI.
pub(crate) fn with_callback<T>(f: impl FnOnce() -> T) -> T {
    let _callback = CallbackGuard::enter();
    f()
}

#[derive(Clone, Copy)]
struct EventTarget {
    callback: Option<EventCallback>,
    user_addr: usize,
}

struct PreparedEvent{callback:EventCallback,user_addr:usize,name:CString,kind:CString,payload:CString}
impl PreparedEvent{
    fn fire(self){
        // No lookup, allocation or fallible transport after the caller's
        // actual delivery boundary. Foreign callback runs outside worker lock.
        with_callback(||{(self.callback)(self.user_addr as *mut c_void,self.name.as_ptr(),self.kind.as_ptr(),self.payload.as_ptr());});
    }
}
impl EventTarget {
    fn prepare(self,name:&str,kind:&str,payload:&str)->Result<PreparedEvent,Code>{
        let callback=self.callback.ok_or(NO_CALLBACK)?;
        let name=CString::new(name).map_err(|_|BAD_ARGUMENT)?;
        let kind=CString::new(kind).map_err(|_|BAD_ARGUMENT)?;
        let payload=CString::new(payload).map_err(|_|BAD_ARGUMENT)?;
        Ok(PreparedEvent{callback,user_addr:self.user_addr,name,kind,payload})
    }
    fn emit(self,name:&str,kind:&str,payload:&str)->Result<(),Code>{self.prepare(name,kind,payload)?.fire();Ok(())}
}

/// Opaque to the C ABI. Destroy only when no call, callback or window is in flight.
pub struct RuneHost {
    pub(crate) owner_source_thread: std::thread::ThreadId,
    queue: Arc<Queue>,
    worker: Option<JoinHandle<()>>,
    events: EventTarget,
}

impl RuneHost {
    pub(crate) fn owner_source_callback_available(&self)->bool{self.events.callback.is_some()}
    pub(crate) fn set_theme(&self,mode:crate::theme::Mode) {
        if self.queue.theme.set(mode) {
            #[cfg(any(windows,target_os="linux"))]
            self.queue.wake_ui();
        }
    }
    pub(crate) fn theme_info(&self)->crate::theme::Info {
        self.queue.theme.query()
    }

    pub(crate) fn start(
        callback: Option<EventCallback>,
        user_data: *mut c_void,
    ) -> std::io::Result<Self> {
        let queue = Arc::new(Queue::default());
        let worker_queue = queue.clone();
        let worker = Builder::new()
            .name("rune-fmx-state".into())
            .spawn(move || {
                // If a renderer ever panics, drop pending senders so no FFI caller can hang.
                let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                    let mut state = State::default();
                    while let Some(job) = worker_queue.next() {
                        #[cfg(any(windows, target_os = "linux"))]
                        let before = state.stamp;
                        job(&mut state);
                        worker_queue.owner_header_possible.store(!state.headers_can_detach(),Ordering::Release);
                        #[cfg(any(windows, target_os = "linux"))]
                        if state.stamp != before {
                            worker_queue.wake_ui();
                        }
                    }
                }));
                worker_queue.close(true);
                // After a terminal worker error, an idle GUI must observe the
                // closed queue too. Wake only after pending senders are dropped
                // and all queue locks have been released.
                #[cfg(any(windows, target_os = "linux"))]
                worker_queue.wake_ui();
            })?;
        Ok(Self {
            owner_source_thread: std::thread::current().id(),
            queue,
            worker: Some(worker),
            events: EventTarget {
                callback,
                user_addr: user_data as usize,
            },
        })
    }

    pub(crate) fn emit(&self, name: &str, kind: &str, payload: &str) -> Result<(), Code> {
        self.events.emit(name, kind, payload)
    }

    pub(crate) fn run<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut State) -> Result<T, Code> + Send + 'static,
    ) -> Result<T, Code> {
        self.queue.run(f)
    }

    pub(crate) fn change<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut State) -> Result<T, Code> + Send + 'static,
    ) -> Result<T, Code> {
        // Unclassified internal changes are conservative: they can edit any UiNode field.
        self.queue.run(move |s| s.mutate(true, f))
    }

    /// The caller changes only content/interaction, not topology, visibility, or FMX layout.
    /// Typed data navigation may invalidate geometry itself after applying a valid action.
    pub(crate) fn change_content<T: Send + 'static>(
        &self,
        f: impl FnOnce(&mut State) -> Result<T, Code> + Send + 'static,
    ) -> Result<T, Code> {
        self.queue.run(move |s| s.mutate(false, f))
    }

    /// The caller validates and reports whether an assignment actually changed
    /// the model. Idempotent operations do not invalidate or wake the window.
    pub(crate) fn change_if(
        &self,
        geometry_may_change: bool,
        f: impl FnOnce(&mut State) -> Result<bool, Code> + Send + 'static,
    ) -> Result<(), Code> {
        self.queue.run(move |s| {
            s.mutate_if(geometry_may_change, |s| f(s).map(|changed| ((), changed)))
        })
    }

    pub(crate) fn owner_header_close_pending(&self)->bool{
        if !self.queue.owner_header_possible.load(Ordering::Acquire){return false}
        self.run(|s|Ok(!s.headers_can_close())).unwrap_or(true)
    }

    pub(crate) fn window_active(&self) -> bool {
        #[cfg(any(windows, target_os = "linux"))]
        {
            self.queue.window_active.load(Ordering::Acquire)
        }
        #[cfg(not(any(windows, target_os = "linux")))]
        {
            false
        }
    }
}

impl Drop for RuneHost {
    fn drop(&mut self) {
        self.queue.close(false);
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

#[cfg(any(windows, target_os = "linux"))]
static WINDOW_ACTIVE: AtomicBool = AtomicBool::new(false);
static MENU_GUI_SCOPES:AtomicU64=AtomicU64::new(0);
#[cfg(all(test, any(windows, target_os = "linux")))]
pub(crate) static WINDOW_TEST_LOCK: Mutex<()> = Mutex::new(());

#[cfg(any(windows, target_os = "linux"))]
struct GuiEndpoint {
    queue: Arc<Queue>,
    events: EventTarget,
    menu_gui_scope:u64,
}

/// An owned handle to the running GUI's state endpoint. It is intentionally not Send.
/// Rune may store it in its static view state; access expires when the host call returns.
#[cfg(any(windows, target_os = "linux"))]
#[derive(Clone)]
pub(crate) struct GuiClient(Weak<GuiEndpoint>);

#[cfg(any(windows, target_os = "linux"))]
pub(crate) struct WindowScope(Rc<GuiEndpoint>, bool);

#[cfg(any(windows, target_os = "linux"))]
impl RuneHost {
    pub(crate) fn open_gui(&self) -> Result<WindowScope, Code> {
        self.open_gui_scope(true)
    }
    pub(crate) fn open_embedded_gui(&self) -> Result<WindowScope, Code> {
        self.open_gui_scope(false)
    }
    fn open_gui_scope(&self, standalone: bool) -> Result<WindowScope, Code> {
        let busy = if standalone { HOST_ERROR } else { crate::BUSY };
        if in_callback() { return Err(busy); }
        self.run(|s| s.tree.as_ref().map(|_| ()).ok_or(UNKNOWN_CONTROL))?;
        if standalone {
            WINDOW_ACTIVE.compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire).map_err(|_| busy)?;
        }
        if self.queue.window_active.compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire).is_err() {
            if standalone { WINDOW_ACTIVE.store(false, Ordering::Release); }
            return Err(busy);
        }
        let scope=reserve_generation(&MENU_GUI_SCOPES).and_then(|id|{
            let scope=MenuGuiScope{id,thread:std::thread::current().id(),embedded:!standalone,native_eligible:false,viewport:1};
            self.run(move|s|{
                if standalone&&s.owner_cells.has_mode(){return Err(crate::UNSUPPORTED)}
                s.owner_menu_gui_attach(scope)?;
                if let Err(e)=s.ribbon_source.attach(id){s.owner_menu_gui_detach(id);return Err(e)}
                Ok(())
            })?;Ok(id)
        });
        let menu_gui_scope=match scope{Ok(id)=>id,Err(e)=>{self.queue.window_active.store(false,Ordering::Release);if standalone{WINDOW_ACTIVE.store(false,Ordering::Release);}return Err(e)}};
        Ok(WindowScope(Rc::new(GuiEndpoint { queue: self.queue.clone(), events: self.events,menu_gui_scope }), standalone))
    }
}

#[cfg(any(windows, target_os = "linux"))]
impl WindowScope {
    pub(crate) fn client(&self) -> GuiClient {
        GuiClient(Rc::downgrade(&self.0))
    }
    /// Internal same host/embedded GUI identity; no foreign pointer used as
    /// proof and no callback while checking the owner-thread Session.
    pub(crate) fn matches_host(&self,h:&RuneHost)->bool{Arc::ptr_eq(&self.0.queue,&h.queue)}
}

#[cfg(any(windows, target_os = "linux"))]
impl Drop for WindowScope {
    fn drop(&mut self) {
        let id=self.0.menu_gui_scope;let _=self.0.queue.run(move|s|{s.ribbon_source.detach(id);s.owner_menu_gui_detach(id);Ok(())});
        let _ = self.0.queue.swap_waker(None);
        self.0.queue.window_active.store(false, Ordering::Release);
        if self.1 { WINDOW_ACTIVE.store(false, Ordering::Release); }
    }
}

#[cfg(any(windows, target_os = "linux"))]
pub(crate) struct ViewSnapshot {
    pub(crate) stamp: ViewStamp,
    pub(crate) tree: UiNode,
    pub(crate) overlays: crate::overlay_model::Sessions,
    pub(crate) owner_menu:Option<OwnerMenuView>,
    pub(crate) ribbon_source_pending:bool,
    pub(crate) ribbon_source_terminal:Option<RibbonSourceTerminal>,
}

#[cfg(any(windows, target_os = "linux"))]
#[derive(Clone, Copy)]
pub(crate) enum PointerEventKind {
    Move,
    Enter,
    Leave,
    Down,
    End,
    FilesDrop,
    Shortcut,
    DragStart,
    DragEnd,
    DragEnter,
    DragLeave,
    Drop,
}

#[cfg(any(windows, target_os = "linux"))]
impl PointerEventKind {
    fn wire_name(self) -> &'static str {
        match self {
            Self::FilesDrop => "file_drop",
            Self::Shortcut => "shortcut",
            Self::Move => "pointer_move",
            Self::Enter => "pointer_enter",
            Self::Leave => "pointer_leave",
            Self::Down => "pointer_down",
            Self::End => "pointer_end",
            Self::DragStart => "drag_start",
            Self::DragEnd => "drag_end",
            Self::DragEnter => "drag_enter",
            Self::DragLeave => "drag_leave",
            Self::Drop => "drop",
        }
    }

    fn accepts(self, target: &UiNode) -> bool {
        match self {
            Self::FilesDrop => target.event_graphics.as_ref().is_some_and(|o| o.file_drop),
            Self::Shortcut => target
                .event_graphics
                .as_ref()
                .is_some_and(|o| !o.chords.is_empty()),
            Self::Move | Self::Enter | Self::Leave => target.track_pointer,
            Self::Down | Self::End => target.track_pointer || target.drag_group.is_some(),
            Self::DragStart | Self::DragEnd => target.drag_group.is_some(),
            Self::DragEnter | Self::DragLeave | Self::Drop => target.drop_group.is_some(),
        }
    }

    fn cleanup(self) -> bool {
        // A terminal message can follow a hide or disable in the same epoch.
        matches!(
            self,
            Self::Leave | Self::End | Self::DragEnd | Self::DragLeave
        )
    }
}

#[cfg(any(windows, target_os = "linux"))]
impl GuiClient {
    pub(crate) fn theme_state(&self)->Arc<crate::theme::ThemeState> {
        self.0.upgrade().map(|endpoint|endpoint.queue.theme.clone()).unwrap_or_default()
    }
    pub(crate) fn input_change(
        &self,
        stamp: ViewStamp,
        name: &str,
        token: u64,
        data: serde_json::Value,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let changed = endpoint.queue.run(move |s| {
            s.check_origin(stamp, &name)?;
            let n = s.node(&name, true)?;
            if token != n.input_token {
                return Err(STALE);
            }
            let prior = n.input.as_ref().ok_or(UNKNOWN_CONTROL)?.value();
            let next = n.patch_input(&data, true)?;
            // Rune emits a final slider/HSV sample on release. This is not a second
            // model change. Keep the generation, undo stack and Delphi callback quiet.
            if prior == next {
                Ok(None)
            } else {
                s.mutate(false, |_| Ok(Some((name, next.to_string()))))
            }
        })?;
        match changed {
            Some((name, payload)) => endpoint.events.emit(&name, "change", &payload),
            None => Ok(()),
        }
    }
    /// Render-only endpoint: no queue, event callback, operating-system window or timer.
    pub(crate) fn render_only() -> Self {
        Self(Weak::new())
    }

    /// Dispatch tab/command/dropdown gestures against the current published model.
    pub(crate) fn ribbon_activate(
        &self, stamp: ViewStamp, target: &str, generation: u64, revision: u64,
        id: &str, item_index: Option<usize>,
    ) -> Result<(), Code> {
        let id = id.to_owned();
        self.ribbon_gesture(stamp, target, generation, revision, Some(id.clone()), move |old| {
            let (new, event) = old.activate(&id, item_index)?;
            let name = if event.get("kind").and_then(serde_json::Value::as_str) == Some("tab") {
                "ribbon_select_tab"
            } else { "ribbon_action" };
            let published = (new.revision != old.revision).then_some(new);
            Ok(Some((published, name, event)))
        }).map(|_| ())
    }

    /// Preview is transient; commit publishes a changed value once, before notifying the owner.
    pub(crate) fn ribbon_slider(
        &self, stamp: ViewStamp, target: &str, generation: u64, revision: u64,
        id: &str, value: i32, commit: bool,
    ) -> Result<(), Code> {
        let id = id.to_owned();
        self.ribbon_gesture(stamp, target, generation, revision, Some(id.clone()), move |old| {
            let name = if commit { "ribbon_change" } else { "ribbon_preview" };
            Ok(old.slider_input(&id, value, commit)?.map(|(new, event)| (new, name, event)))
        }).map(|_| ())
    }

    /// Return the exact revision *published by this gesture*, never an unconstrained
    /// reread after a reentrant Delphi callback. An adjacent click can therefore use
    /// this single CAS advance, while a later owner change/reload remains fenced.
    pub(crate) fn ribbon_edit(
        &self, stamp: ViewStamp, target: &str, generation: u64, revision: u64,
        id: &str, edit: crate::ribbon::RibbonEdit,
    ) -> Result<u64, Code> {
        let id = id.to_owned();
        self.ribbon_gesture(stamp, target, generation, revision, Some(id.clone()), move |old| {
            Ok(old.editor_commit(&id, edit)?.map(|(new, event)| (Some(new), "ribbon_change", event)))
        })
    }

    // Presentation-only search draft/clear. Never emits a source offer or a
    // generic action/change. Exact actual retained occurrence validates the
    // completed draft transition before this current-revision FIFO turn.
    pub(crate) fn ribbon_search_local(&self,stamp:ViewStamp,target:&str,generation:u64,revision:u64,id:&str,
        occurrence:u64,sequence:u64,intent:crate::ribbon::SearchLocalIntent)->Result<u64,Code>{
        if occurrence==0||sequence==0{return Err(BAD_ARGUMENT);}
        let id=id.to_owned();let kind=match &intent{crate::ribbon::SearchLocalIntent::Draft(_)=>"ribbon_search_draft",
            crate::ribbon::SearchLocalIntent::Clear{..}=>"ribbon_search_clear"};
        self.ribbon_gesture(stamp,target,generation,revision,Some(id.clone()),move|old|
            Ok(old.search_local_offer(&id,intent)?.map(|mut event|{
                event["search_occurrence"]=serde_json::json!(occurrence);event["search_local_sequence"]=serde_json::json!(sequence);
                (None,kind,event)
            })))
    }

    // A genuine date gesture can be an explicit source commit without changing its
    // displayed civil value. Legacy text/spin editor duplicate behavior is untouched.
    pub(crate) fn ribbon_date(
        &self, stamp: ViewStamp, target: &str, generation: u64, revision: u64,
        id: &str, date: Option<String>, intent: crate::ribbon::DateCommitIntent,
    ) -> Result<u64, Code> {
        let id = id.to_owned();
        self.ribbon_gesture(stamp, target, generation, revision, Some(id.clone()), move |old| {
            Ok(old.date_commit(&id, date, intent)?.map(|(new, event)| (new, "ribbon_change", event)))
        })
    }

    pub(crate) fn ribbon_compound(&self, stamp:ViewStamp, target:&str, generation:u64, revision:u64,
        id:&str, choice:crate::ribbon::CompoundChoice, phase:crate::ribbon::CompoundPhase) -> Result<u64,Code> {
        let id=id.to_owned();
        self.ribbon_gesture(stamp,target,generation,revision,Some(id.clone()),move|m|m.compound_input(&id,choice,phase))
    }
    pub(crate) fn ribbon_chrome(&self, stamp:ViewStamp, target:&str, generation:u64, revision:u64,
        action:crate::ribbon::ChromeAction) -> Result<u64,Code> {
        self.ribbon_gesture(stamp,target,generation,revision,None,move|m|m.chrome_input(action))
    }

    /// Revalidate the active tree, modal state and owner revision inside the FIFO.
    /// No Delphi callback is invoked while the worker holds that state.
    fn ribbon_gesture<F>(&self, stamp: ViewStamp, target: &str, generation: u64, revision: u64, route:Option<String>, action: F) -> Result<u64, Code>
    where F: FnOnce(&crate::ribbon::RibbonModel) -> Result<Option<(Option<crate::ribbon::RibbonModel>, &'static str, serde_json::Value)>, Code> + Send + 'static {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let target = target.to_owned();
        let worker_target = target.clone();
        let (committed, dispatch) = endpoint.queue.run(move |s| {
            s.mutate_if(false, |s| {
                s.check_origin(stamp, &worker_target)?;
                // Flushing an edit can synchronously call Delphi, which can
                // open a modal or a blocking popup before this gesture arrives.
                // Recheck the authoritative overlay, not just the old frame.
                if s.overlays.popup.as_ref().and_then(|popup|
                    s.tree.as_ref().and_then(|tree| crate::overlay_model::target(tree, &popup.name))
                ).is_some_and(|spec| matches!(spec.kind,
                    crate::overlay_model::Kind::Modal | crate::overlay_model::Kind::ContextMenu | crate::overlay_model::Kind::Popover)) {
                    return Err(STALE);
                }
                // A reentrant edit/preview can open a different Ribbon's fullscreen
                // File without changing this document's revision. Resolve the same
                // topmost live mount as the renderer, still inside this FIFO turn.
                if s.tree.as_ref().and_then(UiNode::foremost_ribbon_file)
                    .is_some_and(|name| name != worker_target) {
                    return Err(STALE);
                }
                let old = s.ribbon_model(&worker_target, true)?;
                if old.generation != generation || old.revision != revision { return Err(STALE); }
                if let Some(id)=route.as_deref(){s.owner_menu_legacy_allowed(&worker_target,id)?;}
                let Some((new, kind, event)) = action(&old)? else { return Ok(((old.revision, None), false)); };
                if matches!(kind,"ribbon_search_draft"|"ribbon_search_clear")&&s.ribbon_source.pending(){return Err(crate::BUSY);}
                let payload = serde_json::to_string(&event).map_err(|_| HOST_ERROR)?;
                let changed = new.is_some();
                let committed = new.as_ref().map_or(old.revision, |v| v.revision);
                if let Some(new) = new {
                    if control_host::open_file(&old) != control_host::open_file(&new) {
                        s.invalidate_control_scope();
                    }
                    s.publish_ribbon_candidate(&worker_target,new)?;
                }
                Ok(((committed, Some((kind, payload))), changed))
            })
        })?;
        // A sink is optional. A committed native gesture still has a revision when
        // the application observes only snapshots. Do not mask actual sink failures.
        if endpoint.events.callback.is_some() {
            if let Some((kind,payload)) = dispatch { endpoint.events.emit(&target, kind, &payload)?; }
        }
        Ok(committed)
    }

    pub(crate) fn data_nav(
        &self,
        stamp: ViewStamp,
        name: &str,
        action: crate::data_nav::Action,
    ) -> Result<(), Code> {
        self.data_nav_at(stamp, name, None, action)
    }

    pub(crate) fn data_nav_at(
        &self,
        stamp: ViewStamp,
        name: &str,
        owner_version: Option<crate::data_nav::owner::Version>,
        action: crate::data_nav::Action,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let target = name.clone();
        let (kind, payload) = endpoint.queue.run(move |s| {
            s.check_origin(stamp, &target)?;
            if let Some(version) = owner_version {
                let (eligible, scope) = s.owner_table_scope(&target)?;
                if !eligible {
                    return Err(STALE);
                }
                let n = s.node(&target, true)?;
                let proposal = crate::data_nav::owner::Proposal::from_action(n, version, scope, action)?;
                let payload = serde_json::to_string(&proposal).map_err(|_| HOST_ERROR)?;
                return Ok(("table_proposal", payload));
            }
            let event = action.event();
            let payload = serde_json::to_string(&action).map_err(|_| HOST_ERROR)?;
            if matches!(action, crate::data_nav::Action::EditCells { .. }) {
                // A void C callback cannot report acceptance. Never publish optimistic data:
                // the application must explicitly acknowledge via rune_bridge_data_nav.
                action.check_proposal(s.node(&target, true)?)?;
            } else {
                s.mutate(false, |s| s.apply_nav(&target, true, &action))?;
            }
            Ok((event, payload))
        })?;
        // Never hold the worker while invoking external owner code. A receiver
        // must recheck the exact Version before acting: another source update
        // may occur between receipt creation and callback delivery.
        endpoint.events.emit(&name, kind, &payload)
    }
    pub(crate) fn show_user_overlay(
        &self,
        stamp: ViewStamp,
        name: &str,
        point: Option<[f32; 2]>,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let id = name.clone();
        let changed = endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_origin(stamp, &id)?;
                s.node(&id, true)?;
                s.show_overlay(&id, true, point)
            })
        })?;
        if changed {
            endpoint.events.emit(&name, "overlay_open", "{}")?;
        }
        Ok(())
    }
    pub(crate) fn finish_overlay(
        &self,
        stamp: ViewStamp,
        name: &str,
        serial: u64,
        action: Option<&str>,
        reason: &'static str,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let id = name.clone();
        let action = action.map(str::to_owned);
        let payload = endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_origin(stamp, &id)?;
                let spec = s.node(&id, true)?.overlay.as_ref().ok_or(UNKNOWN_CONTROL)?;
                let kind = spec.kind;
                if action
                    .as_ref()
                    .is_some_and(|a| !spec.actions.iter().any(|item| &item.id == a))
                {
                    return Err(UNKNOWN_CONTROL);
                }
                s.overlays.close(&id, kind, Some(serial))?;
                Ok(action.map_or_else(
                    || ("overlay_close", serde_json::json!({"reason":reason})),
                    |a| ("overlay_action", serde_json::json!({"id":a})),
                ))
            })
        })?;
        endpoint
            .events
            .emit(&name, payload.0, &payload.1.to_string())
    }

    pub(crate) fn pointer_event(
        &self,
        stamp: ViewStamp,
        name: &str,
        kind: PointerEventKind,
        payload: &str,
    ) -> Result<(), Code> {
        self.checked_pointer(stamp, name, kind, payload, None)
    }

    /// Check both ends of a live internal transfer on the authoritative host queue.
    /// The rendered snapshot can predate an owner disabling, hiding, or switching the source page.
    pub(crate) fn transfer_event(
        &self, stamp: ViewStamp, target: &str, kind: PointerEventKind, payload: &str,
        source: Arc<str>, group: Arc<str>,
    ) -> Result<(), Code> {
        self.checked_pointer(stamp, target, kind, payload, Some((source, group)))
    }

    fn checked_pointer(
        &self, stamp: ViewStamp, name: &str, kind: PointerEventKind, payload: &str,
        transfer: Option<(Arc<str>, Arc<str>)>,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let name = endpoint.queue.run(move |s| {
            // Retirement may still need a Leave/End to release owner capture;
            // it cannot activate a control. Tree replacement still invalidates it.
            if kind.cleanup() { s.check_epoch(stamp)?; } else { s.check_origin(stamp, &name)?; }
            if matches!(kind, PointerEventKind::DragEnter | PointerEventKind::Drop) {
                let (source, group) = transfer.as_ref().ok_or(UNKNOWN_CONTROL)?;
                s.check_origin(stamp, source)?;
                if s.node(source, true)?.drag_group.as_deref() != Some(group.as_ref())
                    || s.node(&name, true)?.drop_group.as_deref() != Some(group.as_ref()) {
                    return Err(UNKNOWN_CONTROL);
                }
            }
            let target = s.node(&name, !kind.cleanup())?;
            if !kind.accepts(target) {
                return Err(UNKNOWN_CONTROL);
            }
            Ok(name)
        })?;
        endpoint.events.emit(&name, kind.wire_name(), payload)
    }

    pub(crate) fn snapshot(&self, since: Option<ViewStamp>) -> Result<Option<ViewSnapshot>, Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        endpoint.queue.run(move |s| {
            if Some(s.stamp) == since {
                return Ok(None);
            }
            Ok(Some(ViewSnapshot {
                stamp: s.stamp,
                overlays: s.overlays.clone(),
                owner_menu:s.owner_menu_view(),
                ribbon_source_pending:s.ribbon_source.pending(),
                ribbon_source_terminal:s.ribbon_source.terminal(),
                tree: s.tree.as_ref().ok_or(UNKNOWN_CONTROL)?.clone(),
            }))
        })
    }

    #[cfg(feature = "render-stress")]
    pub(crate) fn set_stress_grid(
        &self,
        stamp: ViewStamp,
        grid: crate::StressGrid,
    ) -> Result<(), Code> {
        use crate::stress_fixture::{COLS_VALUE, FORM, GRID_INFO, ROWS_VALUE, SCROLL};
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_epoch(stamp)?;
                let root = s
                    .tree
                    .as_mut()
                    .filter(|n| n.name == FORM)
                    .ok_or(UNKNOWN_CONTROL)?;
                if !root
                    .children
                    .iter()
                    .any(|n| n.name == SCROLL && n.kind == "scroll" && n.children.is_empty())
                {
                    return Err(UNKNOWN_CONTROL);
                }
                let mut children = root.children.clone();
                for (id, text) in [
                    (ROWS_VALUE, grid.rows().to_string()),
                    (COLS_VALUE, grid.cols().to_string()),
                    (GRID_INFO, grid.label()),
                ] {
                    let control = children
                        .iter_mut()
                        .find(|n| n.name == id)
                        .ok_or(UNKNOWN_CONTROL)?;
                    if control.edit_state().map(|edit| edit.text.as_str()) != Some(text.as_str()) {
                        control.set_text(text)?;
                    }
                }
                root.children = children;
                s.animation_index = None;
                Ok(())
            })
        })
    }

    pub(crate) fn set_waker(&self, waker: WindowWaker) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        endpoint.queue.swap_waker(Some(waker))?;
        // A producer can mutate between the initial snapshot and installation.
        endpoint.queue.wake_ui();
        Ok(())
    }

    pub(crate) fn press(&self, stamp: ViewStamp, name: &str) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let name = endpoint.queue.run(move |s| {
            s.check_origin(stamp, &name)?;
            let target = s.node(&name, true)?;
            if target.kind != "button" {
                return Err(UNKNOWN_CONTROL);
            }
            Ok(name)
        })?;
        endpoint.events.emit(&name, "press", "{}")
    }

    pub(crate) fn toggle(&self, stamp: ViewStamp, name: &str) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let (name, checked) = endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_origin(stamp, &name)?;
                let n = s.node(&name, true)?;
                if n.kind != "checkbox" {
                    return Err(UNKNOWN_CONTROL);
                }
                let checked = n.value == 0.0;
                n.value = if checked { 1.0 } else { 0.0 };
                Ok((name, checked))
            })
        })?;
        endpoint.events.emit(
            &name,
            "change",
            if checked {
                r#"{"checked":true}"#
            } else {
                r#"{"checked":false}"#
            },
        )
    }
    pub(crate) fn select(
        &self,
        stamp: ViewStamp,
        name: &str,
        index: usize,
        key: &str,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = name.to_owned();
        let key = key.to_owned();
        let (name, payload) = endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_origin(stamp, &name)?;
                let node = s.node(&name, true)?;
                if node.kind != "list" {
                    return Err(UNKNOWN_CONTROL);
                }
                if node.items.get(index).is_none_or(|item| item.key != key) {
                    return Err(STALE);
                }
                let payload = node.select(index)?;
                Ok((name, payload))
            })
        })?;
        endpoint.events.emit(&name, "select", &payload)
    }

    pub(crate) fn edit_input(
        &self,
        stamp: ViewStamp,
        name: &str,
        expected_edit_token: u64,
        text: String,
        caret: usize,
    ) -> Result<(), Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        if text.len() > crate::MAX_INPUT_BYTES {
            return Err(OUT_OF_RANGE);
        }
        if text.contains('\0') {
            return Err(BAD_ARGUMENT);
        }
        let name = name.to_owned();
        let (name, payload) = endpoint.queue.run(move |s| {
            s.mutate(false, |s| {
                s.check_origin(stamp, &name)?;
                let node = s.node(&name, true)?;
                if node.edit_token() != expected_edit_token {
                    return Err(STALE);
                }
                let payload = node.local_edit(text, caret)?;
                Ok((name, payload))
            })
        })?;
        endpoint.events.emit(&name, "change", &payload)
    }
}
