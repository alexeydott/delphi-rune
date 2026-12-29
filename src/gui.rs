// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Rune owns the native window and transient editing/focus state. Delphi owns the model and
//! all application decisions. The FIFO bridge remains the authoritative source of every view.
use crate::host::{GuiClient, ViewSnapshot, ViewStamp};
use crate::{Code, EditState, UiNode, HOST_ERROR, NO_CALLBACK, UNKNOWN_CONTROL};
use rune::{AppSpec, CpuFirst, TextEdit, Tx, Waker};
use std::cell::Cell;
use std::collections::{BTreeMap, HashSet};
use std::rc::Rc;

#[path = "gui_animation.rs"]
mod animation;
#[path = "gui_data_nav.rs"]
mod data_nav;
#[cfg(all(test,windows,target_pointer_width="64"))]
pub(crate) fn c2_test_retained_capability(client:crate::host::GuiClient,native:crate::host::NativeCellScope)->bool{
    data_nav::owner_cell::c2_test_retained_capability(client,native)
}
#[path = "gui_event_graphics.rs"]
mod event_graphics;
#[path = "gui_geometry.rs"]
mod geometry;
#[path = "gui_extended_basic.rs"]
mod basic;
#[cfg(test)]
#[path = "gui_extended_basic_tests.rs"]
mod basic_tests;
#[path = "gui_extended_advanced.rs"]
mod advanced;
#[path = "gui_documents.rs"]
mod documents;
#[path = "gui_studio.rs"]
mod studio;
#[path = "gui_inputs.rs"]
mod inputs;
#[path = "gui_overlays.rs"]
mod overlays;

#[path = "gui_ribbon.rs"]
mod ribbon;
#[path = "gui_source_input.rs"]
mod source_input;
#[cfg(any(windows,target_os="linux"))]
pub(crate) use source_input::EditorConsumeWitness;
#[path = "gui_pointer.rs"]
mod pointer;
#[path = "gui_view.rs"]
mod view;

#[cfg(feature = "live-render-switch")]
#[path = "gui_live_render.rs"]
mod live_render;


struct EditWidget {
    editor: TextEdit,
    applied_text: String,
    applied_caret: usize,
    token: u64,
    history_token: u64,
    owner:Option<crate::owner_editor::Link>,
    owner_focus_epoch:u64,
    owner_pending:Option<crate::host::RibbonSourceReceipt>,
}

fn scalar_to_byte(s: &str, chars: usize) -> usize {
    s.char_indices().nth(chars).map_or(s.len(), |(i, _)| i)
}

fn byte_to_scalar(s: &str, at: usize) -> usize {
    // Rune's offset is a byte boundary. Counting starting offsets also handles clamped input
    // without slicing inside a Unicode character.
    s.char_indices().take_while(|(i, _)| *i < at).count()
}

impl EditWidget {
    fn new(model: &EditState, token: u64, history_token: u64) -> Self {
        let mut editor = TextEdit::new(&model.text);
        editor.set_caret(scalar_to_byte(&model.text, model.caret_chars));
        Self {
            editor,
            applied_text: model.text.clone(),
            applied_caret: model.caret_chars,
            token,
            history_token,
            owner:None,owner_focus_epoch:0,owner_pending:None,
        }
    }

    fn new_owner(link:crate::owner_editor::Link)->Result<Self,Code>{
        let editor=link.field().editor()?;
        Ok(Self{applied_text:editor.text.clone(),applied_caret:byte_to_scalar(&editor.text,editor.focus),
            editor,token:0,history_token:0,owner:Some(link),owner_focus_epoch:1,owner_pending:None})
    }
    fn sync_owner(&mut self,link:crate::owner_editor::Link)->Result<(),Code>{
        if self.owner.as_ref().is_some_and(|o|o.same_source(&link)){return Ok(());}
        let mut next=Self::new_owner(link)?;
        next.editor.focused=self.editor.focused;
        if self.owner.as_ref().zip(next.owner.as_ref()).is_some_and(|(old,n)|old.field().occurrence==n.field().occurrence){next.owner_pending=self.owner_pending;}
        next.owner_focus_epoch=if self.owner_focus_epoch==0{0}else{self.owner_focus_epoch.checked_add(1).unwrap_or(0)};
        *self=next;Ok(())
    }
    fn synchronize(&mut self, model: &EditState, token: u64, history_token: u64) {
        if self.owner.is_some(){*self=Self::new(model,token,history_token);return;}
        if self.token == token && self.history_token == history_token {
            return;
        }
        if self.history_token != history_token || self.editor.text != model.text {
            // An explicit draft switch can stay byte-identical. Don't
            // preserve Undo when Delphi switches contexts or replaces the text.
            // Undo could otherwise replay text belonging to the former draft.
            let focused = self.editor.focused;
            *self = Self::new(model, token, history_token);
            self.editor.focused = focused;
            return;
        }
        if self.applied_caret != model.caret_chars || self.applied_text != model.text {
            let at = scalar_to_byte(&model.text, model.caret_chars);
            if self.editor.focus != at {
                self.editor.set_caret(at);
            }
        }
        // A normal local edit/Delphi echo reaches this path without recreating the TextEdit
        // or touching its selection, composition, or undo stack.
        self.applied_text.clone_from(&model.text);
        self.applied_caret = model.caret_chars;
        self.token = token;
    }

    fn restore(&mut self) {
        let mut editor = TextEdit::new(&self.applied_text);
        editor.set_caret(scalar_to_byte(&self.applied_text, self.applied_caret));
        editor.focused = self.editor.focused;
        self.editor = editor;
    }
}

fn collect_edits<'a>(
    node: &'a UiNode,
    fields: &mut BTreeMap<String, EditWidget>,
    seen: &mut HashSet<&'a str>,
    has_file: &mut bool,
    has_owner_editor:&mut bool,
) {
    *has_file |= node.ribbon.as_deref().is_some_and(|m| m.backstage.as_ref().is_some_and(|b| b.open));
    if let Some(link)=&node.owner_editor{
        *has_owner_editor=true;
        let name=node.name.as_str();seen.insert(name);
        // A malformed internal owner view must never leave an old legacy
        // editor or an earlier same-name source lens available.
        let result=if let Some(old)=fields.get_mut(name){old.sync_owner(link.clone())}
            else{EditWidget::new_owner(link.clone()).map(|w|{fields.insert(name.to_owned(),w);})};
        if result.is_err(){fields.remove(name);}
    }else if let Some(model) = node.edit_state() {
        let name = node.name.as_str();
        seen.insert(name);
        let token = node.edit_token();
        let history_token = node.edit_history_token();
        if let Some(old) = fields.get_mut(name) {
            old.synchronize(model, token, history_token);
        } else {
            fields.insert(
                name.to_owned(),
                EditWidget::new(model, token, history_token),
            );
        }
    }
    for child in &node.children {
        collect_edits(child, fields, seen, has_file,has_owner_editor);
    }
}

type ScrollOffsets = BTreeMap<String, [f32; 2]>;

type CloseQuery = (
    extern "C" fn(*mut std::ffi::c_void) -> i32,
    *mut std::ffi::c_void,
);
#[cfg(all(feature = "bench-telemetry", windows))]
use rune_frame_meter as compare_live;
#[cfg(feature = "bench-telemetry")]
#[path = "gui_bench_backend.rs"]
mod bench_backend;
#[cfg(feature = "bench-telemetry")]
#[path = "gui_animation_bench.rs"]
mod animation_bench;

#[cfg(test)]
#[path="theme_contract_tests.rs"]
mod theme_contract_tests;

#[path = "gui_embedded.rs"]
pub(crate) mod embedded;

struct WindowState {
    theme:crate::theme::WindowTheme,
    #[cfg(all(feature = "bench-telemetry", windows))]
    trace: Option<Rc<bench::Trace>>,
    #[cfg(all(feature = "bench-telemetry", windows))]
    compare_live: Option<Rc<compare_live::Live>>,
    animations: animation::Bindings,
    nav: data_nav::Cache,
    close_query: Option<CloseQuery>,
    client: GuiClient,
    snapshot: ViewSnapshot,
    geometry: geometry::Cache,
    fields: BTreeMap<String, EditWidget>,
    has_owner_editor:bool,
    viewport_offsets: ScrollOffsets,
    shutdown: Rc<Cell<Option<Code>>>,
    inputs: inputs::Inputs,
    advanced: advanced::Local,
    documents: documents::Local,
    studio: studio::Local,
    pointer: pointer::InputState,
    overlay_input: overlays::Hints,
    ribbon_ui: ribbon::Local,
    owner_menu_ui:ribbon::owner_menu::Ui,
    owner_cell_ui:data_nav::owner_cell::Local,
    ribbon_source_input:source_input::Ui,
    #[cfg(feature = "render-stress")]
    stress: Option<Rc<stress::Stress>>,
    #[cfg(feature = "render-stress")]
    stress_scale: Cell<f32>,
    #[cfg(feature = "live-render-switch")]
    live: Option<Rc<live_render::Live>>,
}

impl WindowState {
    fn update_fields(&mut self, reset: bool) {
        self.animations
            .sync(&self.snapshot.tree, reset, std::time::Instant::now());
        self.nav
            .sync(&self.snapshot.tree, self.snapshot.stamp, reset);
        data_nav::owner_cell::reconcile_chrome(self,reset);
        if reset {
            self.fields.clear();
            self.inputs = inputs::Inputs::default();
        }
        self.inputs.sync(&self.snapshot.tree, true);
        advanced::sync(&mut self.advanced, &self.snapshot, reset);
        let mut seen = HashSet::new();
        // Reuse the edit synchronization pass. Ordinary scenes never scan a
        // second time or rebuild a global modal index on pointer/frame events.
        let mut has_file = false;
        self.has_owner_editor=false;
        collect_edits(&self.snapshot.tree, &mut self.fields, &mut seen, &mut has_file,&mut self.has_owner_editor);
        self.ribbon_ui.file_mount = if has_file {
            self.snapshot.tree.foremost_ribbon_file().map(str::to_owned)
        } else { None };
        self.fields.retain(|name, _| seen.contains(name.as_str()));
        source_input::settle_owner_editor_terminal(self);
        source_input::sync_owner_editor_mounts(self);
        documents::sync(self, reset);
        studio::sync(self, reset);
        ribbon::dates::sync(self);
        ribbon::searches::sync(self);
    }

    fn refresh(&mut self) -> bool {
        self.refresh_with(|_, _| {})
    }

    fn refresh_with(&mut self, changed: impl FnOnce(&UiNode, &UiNode)) -> bool {
        match self.client.snapshot(Some(self.snapshot.stamp)) {
            Ok(Some(snapshot)) => {
                let reopen = snapshot.stamp.epoch != self.snapshot.stamp.epoch;
                if reopen {
                    self.viewport_offsets.clear();
                    self.pointer.forget_moves();
                    self.overlay_input = Default::default();
                } else {
                    changed(&self.snapshot.tree, &snapshot.tree);
                }
                self.overlay_input.prune(&snapshot.tree);
                self.ribbon_ui.prune(&snapshot.tree, reopen || ribbon::blocked_by_app_overlay(&snapshot));
                self.snapshot = snapshot;
                ribbon::owner_menu::sync(self);
                self.update_fields(reopen);
                true
            }
            Ok(None) => false,
            Err(code) => {
                self.shutdown.set(Some(code));
                false
            }
        }
    }

    fn observe_scroll(&mut self, epoch: u64, name: &str, offset: [f32; 2]) {
        if self.snapshot.stamp.epoch != epoch || !offset.iter().all(|v| v.is_finite()) {
            return;
        }
        let offset = offset.map(|v| v.max(0.0));
        if let Some(old) = self.viewport_offsets.get_mut(name) {
            *old = offset;
        } else {
            self.viewport_offsets.insert(name.to_owned(), offset);
        }
    }

    fn flush_edits(&mut self) -> bool {
        let mut refreshed = false;
        // A change can call back into Delphi, which may patch this or another field. Capture
        // IDs first, but re-read each widget's token/content after the previous callback.
        let dirty: Vec<String> = self
            .fields
            .iter()
            .filter(|(_, field)| {
                field.owner.is_none()&&field.applied_text != field.editor.text && !field.editor.is_composing()
            })
            .map(|(name, _)| name.clone())
            .collect();
        for name in dirty {
            let Some(field) = self.fields.get(&name) else {
                continue;
            };
            if field.owner.is_some()||field.applied_text == field.editor.text || field.editor.is_composing() {
                continue;
            }
            let fresh = field.editor.text.clone();
            let caret = byte_to_scalar(&fresh, field.editor.focus);
            let result =
                self.client
                    .edit_input(self.snapshot.stamp, &name, field.token, fresh, caret);
            refreshed |= self.refresh();
            // The input can go stale between the view and a patch on another thread. Never
            // echo it indefinitely or rebase a stale native edit onto the new application value.
            if !matches!(result, Ok(()) | Err(NO_CALLBACK)) {
                if let Some(field) = self.fields.get_mut(&name) {
                    if field.editor.text != field.applied_text {
                        field.restore();
                    }
                }
                refreshed = true;
            }
            if self.shutdown.get().is_some() {
                break;
            }
        }
        refreshed
    }

    fn press(&mut self, stamp: ViewStamp, name: &str, _tx: &mut Tx) {
        #[cfg(all(feature = "bench-telemetry", windows))]
        if name == "BenchLoad" && self.snapshot.stamp.epoch == stamp.epoch {
            if let Some(live) = &self.compare_live {
                live.toggle(_tx);
                return;
            }
        }
        #[cfg(feature = "live-render-switch")]
        if self.snapshot.stamp.epoch == stamp.epoch && self.request_stress_policy(name) {
            return;
        }
        #[cfg(feature = "render-stress")]
        if self.snapshot.stamp.epoch == stamp.epoch && name == crate::stress_fixture::APPLY {
            if let Some(stress) = &self.stress {
                let value = |id| {
                    self.fields
                        .get(id)
                        .map_or("", |field| field.editor.text.as_str())
                };
                stress.apply_input(
                    stamp,
                    value(crate::stress_fixture::ROWS_VALUE),
                    value(crate::stress_fixture::COLS_VALUE),
                    _tx,
                );
                return;
            }
        }
        #[cfg(feature = "render-stress")]
        if self.snapshot.stamp.epoch == stamp.epoch
            && self
                .stress
                .as_ref()
                .is_some_and(|stress| stress.press(stamp, name, _tx))
        {
            return;
        }
        self.flush_edits();
        // An edit callback may have just opened File on this or another mount.
        // This is a captured *document* button, not a child of the new dialog.
        if self.shutdown.get().is_none() && self.ribbon_ui.file_mount.is_none() {
            let _ = self.client.press(stamp, name);
            self.refresh();
        }
    }

    #[cfg(feature = "live-render-switch")]
    fn request_stress_policy(&self, name: &str) -> bool {
        if let (Some(live), Some(mode)) = (&self.live, live_render::mode_for(name)) {
            live.request(mode);
            true
        } else {
            false
        }
    }

    fn select(&mut self, stamp: ViewStamp, name: &str, i: usize, key: &str) -> bool {
        self.flush_edits();
        if self.shutdown.get().is_some() || self.ribbon_ui.file_mount.is_some() {
            return false;
        }
        let result = self.client.select(stamp, name, i, key);
        self.refresh();
        matches!(result, Ok(()) | Err(NO_CALLBACK)) && self.snapshot.stamp.epoch == stamp.epoch
    }
}

fn setup(state: &mut WindowState, waker: Waker) {
    if let Err(code) = state.client.set_waker(waker) {
        state.shutdown.set(Some(code));
    }
}

fn poll(state: &mut WindowState, _: f64, tx: &mut Tx) -> bool {
    let theme_changed = state.theme.poll(tx);
    if state.snapshot.ribbon_source_pending{
        let _=state.client.ribbon_source_poll();
        tx.wake_after(std::time::Duration::from_secs(5));
    }
    if state.snapshot.owner_menu.as_ref().is_some_and(|v|v.pending_effects){let _=state.client.owner_menu_poll();tx.wake_after(std::time::Duration::from_secs(5));}
    let changed = state.flush_edits() || theme_changed;
    #[cfg(feature = "render-stress")]
    if let Some(stress) = &state.stress {
        stress.apply_grid(&state.client, state.snapshot.stamp, tx);
    }
    state.pointer.flush_moves(&state.client, tx);
    let changed = state.refresh_with(|old, new| {
        // Application-driven patches have no input transaction and would otherwise snap.
        // Do not animate typing, ordinary tree updates, or initial window construction.
        if crate::event_graphics::retargeted(old, new) {
            tx.animated();
        }
    }) || changed;
    state.animations.tick(std::time::Instant::now(), tx);
    ribbon::dates::sync(state);
    ribbon::searches::sync(state);
    #[cfg(windows)]
    let changed = data_nav::owner_cell::poll_filter(state,tx)||changed;
    let changed = advanced::tick(state, tx) || changed;
    let changed = state.documents.visibility(tx.window_visible()) || changed;
    let changed = studio::tick(state, tx) || changed;
    let changed = overlays::tick(state, tx) || changed;
    #[cfg(all(feature = "bench-telemetry", windows))]
    let changed = if state.compare_live.as_ref().is_some_and(|m| m.tick(tx))
        && state.shutdown.get().is_none() {
        state.press(state.snapshot.stamp, "BenchStep", tx);
        true
    } else { changed };
    #[cfg(feature = "render-stress")]
    let changed = state.stress.as_ref().is_some_and(|stress| stress.tick(tx)) || changed;
    #[cfg(feature = "live-render-switch")]
    let changed = state.live.as_ref().is_some_and(|live| live.poll()) || changed;
    if state.shutdown.get().is_some() {
        tx.close_window();
    }
    changed
}

impl WindowState {
    fn from_snapshot(
        client: GuiClient,
        snapshot: ViewSnapshot,
        close_query: Option<CloseQuery>,
    ) -> Self {
        let theme = crate::theme::WindowTheme::new(client.theme_state());
        Self::with_theme(client, snapshot, close_query, theme, false)
    }

    fn with_theme(
        client: GuiClient,
        snapshot: ViewSnapshot,
        close_query: Option<CloseQuery>,
        theme: crate::theme::WindowTheme,
        render_only: bool,
    ) -> Self {
        let mut state = WindowState {
            theme,
            #[cfg(all(feature = "bench-telemetry", windows))]
            trace: None,
            #[cfg(all(feature = "bench-telemetry", windows))]
            compare_live: None,
            animations: Default::default(),
            nav: data_nav::Cache::default(),
            close_query,
            client,
            snapshot,
            geometry: Default::default(),
            fields: BTreeMap::new(),
            has_owner_editor:false,
            viewport_offsets: ScrollOffsets::new(),
            shutdown: Rc::new(Cell::new(None)),
            inputs: inputs::Inputs::default(),
            pointer: pointer::InputState::default(),
            overlay_input: Default::default(),
            advanced: Default::default(),
            documents: Default::default(),
            studio: Default::default(),
            ribbon_ui: Default::default(),
            owner_menu_ui:Default::default(),
            owner_cell_ui:Default::default(),
            ribbon_source_input:Default::default(),
            #[cfg(feature = "render-stress")]
            stress: None,
            #[cfg(feature = "render-stress")]
            stress_scale: Cell::new(1.0),
            #[cfg(feature = "live-render-switch")]
            live: None,
        };
        if render_only {
            // Export paints the authored control but must never start A/V decoding or audio.
            state.studio.disable_playback_for_preview();
        }
        state.update_fields(true);
        state
    }
}

/// Paint the real Rune widget tree without opening a native window, polling a host or emitting events.
#[cfg(test)]
pub(crate) fn preview_widgets(tree: &UiNode, w: u32, h: u32) -> std::io::Result<Vec<u8>> {
    preview_widgets_themed(tree,w,h,true)
}
pub(crate) fn preview_widgets_themed(tree: &UiNode, w: u32, h: u32,dark:bool) -> std::io::Result<Vec<u8>> {
    let snap = ViewSnapshot {
        stamp: Default::default(),
        tree: tree.clone(),
        owner_menu:None, ribbon_source_pending:false,ribbon_source_terminal:None, overlays: Default::default(),
    };
    // A snapshot already has its effective palette. Do not query the desktop or
    // construct two extra widget kits just to throw them away before this frame.
    let state = WindowState::with_theme(
        GuiClient::render_only(), snap, None, crate::theme::WindowTheme::preview(dark), true,
    );
    let rt = rune::Runtime::new(
        state,
        view::preview_view,
        (w as f32, h as f32),
        rune::Env::new(dark, 1.0),
    );
    crate::rune_renderer::paint_runtime(rt, w, h)
}

/// Runs a native Rune event loop on the caller's owning (Delphi UI) thread. No application
/// callback runs on the render/state worker; neither the app nor the view owns the FFI handle.
pub(crate) fn run_window(
    client: GuiClient,
    title: String,
    width: u32,
    height: u32,
    close_query: Option<CloseQuery>,
) -> Result<(), Code> {
    run_window_with_options(
        client,
        title,
        width,
        height,
        close_query,
        NativeWindowOptions::default(),
    )
}

#[derive(Default)]
pub(crate) struct NativeWindowOptions {
    #[cfg(feature = "render-stress")]
    pub(crate) stress: Option<crate::StressOptions>,
}

pub(crate) fn run_window_with_options(
    client: GuiClient,
    title: String,
    width: u32,
    height: u32,
    close_query: Option<CloseQuery>,
    options: NativeWindowOptions,
) -> Result<(), Code> {
    #[cfg(not(feature = "live-render-switch"))]
    let _ = options;
    let snapshot = client.snapshot(None)?.ok_or(UNKNOWN_CONTROL)?;
    #[cfg(feature = "render-stress")]
    if let Some(stress) = &options.stress {
        crate::stress_fixture::validate_blueprint(&snapshot.tree, stress.grid)?;
    }
    crate::fonts::seal();
    let mut state = WindowState::from_snapshot(client, snapshot, close_query);
    let start_policy = CpuFirst::Only;
    #[cfg(feature = "render-stress")]
    let start_policy = if options.stress.as_ref().is_some_and(|stress| stress.auto) {
        CpuFirst::Auto
    } else {
        start_policy
    };
    // Honor the process-local startup selection before initializing the
    // renderer-switch status. An explicit GPU launch uses CpuFirst::Off.
    let start_policy = start_policy.effective();
    state.studio.set_renderer_policy(start_policy);
    #[cfg(feature = "render-stress")]
    let meter = options.stress.as_ref().map(|options| {
        let stress = Rc::new(stress::Stress::new(
            title.clone(),
            options.grid,
            options.load,
        ));
        state.stress = Some(stress.clone());
        stress
    });
    #[cfg(feature = "render-stress")]
    let title = meter.as_ref().map_or(title, |stress| stress.title(0));
    #[cfg(feature = "live-render-switch")]
    let live = meter.as_ref().map(|_| {
        let controller = Rc::new(live_render::Live::new(start_policy));
        state.live = Some(controller.clone());
        controller
    });
    let shutdown = state.shutdown.clone();
    #[cfg(feature = "bench-telemetry")]
    let is_stress = { #[cfg(feature = "render-stress")] { state.stress.is_some() } #[cfg(not(feature = "render-stress"))] { false } };
    #[cfg(feature = "bench-telemetry")]
    let anim_session=if is_stress {None} else {animation_bench::Session::begin(&state.snapshot.tree.name)};
    #[cfg(all(feature = "bench-telemetry", windows))]
    let trace = if is_stress {
        None
    } else {
        bench::Trace::from_env(&state, anim_session.is_some()).map_err(|why| {
            eprintln!("Rune comparison setup: {why}");
            HOST_ERROR
        })?
    };
    #[cfg(all(feature = "bench-telemetry", windows))]
    { state.trace = trace.clone(); }
    #[cfg(all(feature = "bench-telemetry", windows))]
    let live_compare = if trace.is_none() && !is_stress && anim_session.is_none() {
        let compare_controls=state.snapshot.tree.children.iter().any(|n| n.name=="BenchStep")
            && state.snapshot.tree.children.iter().any(|n| n.name=="BenchLoad");
        match std::env::var("RUNE_COMPARE_INTERACTIVE").as_deref() {
            Ok("metrics") => Some(compare_live::Live::new_metrics(title.clone())),
            Ok("idle") if compare_controls => Some(compare_live::Live::new(title.clone(),false)),
            Ok("load") if compare_controls => Some(compare_live::Live::new(title.clone(),true)),
            _ => None,
        }
    } else { None };
    #[cfg(all(feature = "bench-telemetry", windows))]
    { state.compare_live=live_compare.clone(); }
    let mut app = AppSpec::without_init(title, (width as f32, height as f32), view::view);
    let min_size = (width.min(640) as f32, height.min(420) as f32);
    #[cfg(feature = "render-stress")]
    let min_size = if state.stress.is_some() {
        (width.min(320) as f32, height.min(240) as f32)
    } else {
        min_size
    };
    app.min_size = Some(min_size);
    app.setup = Some(setup);
    app.poll = Some(poll);
    // Rune's default fast quit calls process exit. The caller needs to regain
    // control after the native window closes. In CPU-only mode no GPU startup is required.
    rune::orderly_exit();
    let initial_mode = state.theme.mode();
    let mut application = app.with_state(state).on_visibility(|s, shown, tx| {
        s.documents.visibility(shown);
        studio::visibility(s, shown, tx);
    });
    if close_query.is_some() {
        application.on_close_request = Some(|s, _tx| {
            s.flush_edits();
            if s.shutdown.get().is_some()
                || s.close_query
                    .is_none_or(|(callback, ctx)| {
                        crate::host::with_callback(|| callback(ctx)) == 1
                    })
            {
                rune::CloseResponse::Close
            } else {
                rune::CloseResponse::Defer
            }
        });
    }
    #[cfg(feature = "render-stress")]
    let application = {
        let legacy_probe = meter.is_none() && std::env::var_os("RUNE_COMPARE_TRACE").is_none();
        let trace = options.stress.and_then(|options| options.trace).or_else(|| {
            if legacy_probe { std::env::var_os("RUNE_FMX_STRESS_TRACE").map(std::path::PathBuf::from) } else { None }
        });
        if let Some(path) = trace {
            stress::observe(
                application,
                &path,
                meter,
                #[cfg(feature = "live-render-switch")]
                live.clone(),
            )
            .map_err(|error| {
                eprintln!("Rune stress trace: {error}");
                crate::IO_ERROR
            })?
        } else {
            if let Some(meter) = meter {
                stress::observe_meter(
                    application,
                    meter,
                    #[cfg(feature = "live-render-switch")]
                    live.clone(),
                )
            } else {
                application
            }
        }
    };
    #[cfg(feature = "live-render-switch")]
    if let Some(live) = &live {
        live.bind(application.handle());
    }
    #[cfg(all(feature = "bench-telemetry", windows))]
    let (application, start_policy) = match &trace {
        Some(trace) => (trace.attach(application,anim_session.as_ref().map(|s|s.0.clone())), trace.mode),
        None => (match &anim_session {Some(s)=>s.0.observe(application),None=>application}, start_policy),
    };
    // Windows may share the meter with its QPC comparison trace. Linux
    // uses the same genuine Drawn/backend observer, without Win32 tracing.
    #[cfg(all(feature = "bench-telemetry", target_os = "linux"))]
    let application = match &anim_session {
        Some(session) => session.0.observe(application),
        None => application,
    };
    #[cfg(all(feature = "bench-telemetry", windows))]
    let application = if let Some(live)=live_compare { live.observe(application) } else { application };
    let result = application
        .args([])
        .color_scheme(initial_mode.scheme())
        .cpu_first(start_policy)
        .tab_visits_controls(true)
        .try_run()
        .map_err(|why| {
            eprintln!("Rune bridge: native window failed: {why}");
            HOST_ERROR
        });
    #[cfg(feature = "live-render-switch")]
    if let Some(live) = &live {
        live.unbind();
    }
    #[cfg(all(feature = "bench-telemetry", windows))]
    if let Some(trace) = trace {
        trace.finish().map_err(|why| {
            eprintln!("Rune comparison trace: {why}");
            HOST_ERROR
        })?;
    }
    result?;
    shutdown.get().map_or(Ok(()), Err)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn native_edit_offsets_round_trip_unicode_scalars() {
        let s = "AЁ🙂м";
        assert_eq!(
            (0..=4).map(|i| scalar_to_byte(s, i)).collect::<Vec<_>>(),
            [0, 1, 3, 7, 9]
        );
        assert_eq!(scalar_to_byte(s, usize::MAX), s.len());
        for carets in 0..=4 {
            assert_eq!(byte_to_scalar(s, scalar_to_byte(s, carets)), carets);
        }
    }

    #[test]
    fn accepted_edit_keeps_rune_selection_and_external_patch_resets_value() {
        let model = EditState {
            text: "Аня".into(),
            caret_chars: 3,
            ..EditState::default()
        };
        let mut field = EditWidget::new(&model, 1, 0);
        field.editor.set_selection(2, 6);
        field.synchronize(&model, 2, 0);
        assert_eq!(field.editor.selected(), "ня");

        let patch = EditState {
            text: "Юра".into(),
            caret_chars: 1,
            ..EditState::default()
        };
        field.synchronize(&patch, 3, 0);
        assert_eq!(field.editor.text, "Юра");
        assert_eq!(field.editor.range(), (2, 2));
    }

    #[test]
    fn author_echo_preserves_undo_but_new_draft_with_same_text_clears_it() {
        let start = EditState {
            text: "Alpha".into(),
            caret_chars: 5,
            ..EditState::default()
        };
        let mut field = EditWidget::new(&start, 1, 0);
        field.editor.focused = true;
        field.editor.insert("!");
        let accepted = EditState {
            text: "Alpha!".into(),
            caret_chars: 6,
            ..EditState::default()
        };
        field.synchronize(&accepted, 2, 0);
        field.editor.undo();
        assert_eq!(field.editor.text, "Alpha");
        field.editor.redo();
        assert_eq!(field.editor.text, "Alpha!");

        field.synchronize(&accepted, 3, 1);
        assert!(field.editor.focused);
        assert_eq!(field.editor.history_len(), (0, 0));
        field.editor.undo();
        assert_eq!(field.editor.text, "Alpha!");
    }
}

#[cfg(test)]
#[path = "gui_integration_review_tests.rs"]
mod integration_review_tests;

#[cfg(all(feature = "bench-telemetry", windows))]
#[path = "gui_bench.rs"]
mod bench;

#[cfg(feature = "render-stress")]
#[path = "gui_stress.rs"]
mod stress;
