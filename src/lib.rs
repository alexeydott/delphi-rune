// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A synchronous, FIFO Windows and Linux C interface to an FMX control tree and Rune renderer.
//! Inputs are NUL-terminated UTF-8. Callback strings are borrowed for the call.
//! The caller owns the host lifetime and must serialize destruction against all calls.

mod sdk_contract;
pub use sdk_contract::rune_bridge_sdk_contract_v1;
mod animation;
pub use animation::AnimationInfo;
mod data_nav;
mod controls;
mod rich_controls;
#[cfg(test)]
mod rich_control_tests;
mod control_ffi;
#[cfg(test)]
mod control_tests;
pub use control_ffi::{rune_bridge_control_get_v1,rune_bridge_control_patch_v1};
mod event_graphics;
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
mod svg_float;
mod extended_inputs;
mod fill_patch;
pub use fill_patch::rune_bridge_patch_fill;
#[cfg(any(windows, target_os = "linux"))]
mod gui;
#[cfg(any(windows,target_os="linux"))]
pub use gui::embedded::*;
mod owner_cell;
mod owner_editor;
mod owner_editor_wire;
pub use owner_editor_wire::rune_bridge_owner_editor_v1;
mod owner_cell_wire;
mod owner_header;
mod owner_header_wire;
pub use owner_header_wire::rune_bridge_owner_table_header_v1;
mod owner_header_worker;
#[cfg(test)] mod owner_header_tests;
mod owner_tree_wire;
pub use owner_tree_wire::{rune_bridge_owner_tree_get_v1,rune_bridge_owner_tree_patch_v1};
mod owner_cell_presentation;
mod owner_cell_window;
mod owner_window_wire;
pub use owner_window_wire::rune_bridge_owner_window_v1;
pub use owner_cell::{RuneTableCellClaimV1,RuneTableCellReplyV1};
pub use owner_cell_wire::*;
mod fonts;
mod theme;
mod theme_ffi;
pub use theme_ffi::{rune_bridge_get_theme_v1,rune_bridge_set_theme_v1};
mod host;
mod image;
mod layout;
mod layout_patch;
pub use layout_patch::rune_bridge_patch_layout_v1;
mod model;
mod button_face;
mod icon_paint;
pub use button_face::rune_bridge_patch_button_faces_v1;
mod overlay_model;
mod ribbon;
mod ribbon_ffi;
pub use ribbon_ffi::{rune_bridge_ribbon_get_v1, rune_bridge_ribbon_load_v1, rune_bridge_ribbon_patch_v1};
mod ribbon_menu_ffi;
pub use ribbon_menu_ffi::{rune_bridge_ribbon_menu_register_v1,rune_bridge_ribbon_menu_next_v1,rune_bridge_ribbon_menu_claim_v1,rune_bridge_ribbon_menu_reply_v1,rune_bridge_ribbon_menu_finish_v1};
mod ribbon_source_wire;
pub use ribbon_source_wire::{RuneRibbonSourceClaimV1,rune_bridge_ribbon_claim_event_v1};
mod rune_renderer;
#[cfg(feature = "render-stress")]
mod stress_fixture;
#[cfg(all(feature = "live-render-switch", any(windows, target_os = "linux")))]
mod stress_ffi;
#[cfg(feature = "render-stress")]
pub use stress_fixture::{stress_blueprint, StressGrid, StressOptions};
#[cfg(feature = "render-stress")]
pub const STRESS_WINDOW_TITLE: &str = stress_fixture::TITLE;

pub use host::RuneHost;
pub use layout::{Anchors, Insets};
pub use model::{EditChangePayload, EditPatchPayload, EditState, ListItemNode, UiNode};

use serde::de::DeserializeOwned;
use std::collections::{HashMap, HashSet};
#[cfg(test)]
use std::ffi::CString;
use std::ffi::{c_char, c_void, CStr};
use std::io;
use std::panic::{catch_unwind, AssertUnwindSafe};

pub type EventCallback = extern "C" fn(*mut c_void, *const c_char, *const c_char, *const c_char);
pub type Code = i32;
pub const OK: Code = 0;
pub const NO_CALLBACK: Code = 1;
pub const STALE: Code = 2;
pub const BAD_ARGUMENT: Code = -1;
pub const BAD_UTF8: Code = -2;
pub const INVALID_SCHEMA: Code = -3;
pub const IO_ERROR: Code = -4;
pub const UNKNOWN_CONTROL: Code = -5;
pub const OUT_OF_RANGE: Code = -6;
pub const HOST_ERROR: Code = -7;
pub const BUFFER_SHORT: Code = -8;
pub const BUSY: Code = -9;
pub const WRONG_THREAD: Code = -10;
pub const UNSUPPORTED: Code = -11;

const MAX_INPUT_BYTES: usize = 16 * 1024 * 1024;
pub(crate) fn valid_size(w: u32, h: u32) -> bool {
    (1..=8192).contains(&w) && (1..=8192).contains(&h) && u64::from(w) * u64::from(h) <= 16_777_216
}
pub fn render_tree_to_png_file(
    tree: Option<&UiNode>,
    width: u32,
    height: u32,
    path: &str,
) -> io::Result<()> {
    if tree.is_none() || !valid_size(width, height) || path.is_empty() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "expected tree, nonempty output path and bounded nonzero dimensions",
        ));
    }
    rune_renderer::render_tree_to_png_file(tree, width, height, path)
}
fn call(f: impl FnOnce() -> Result<(), Code>) -> Code {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(())) => OK,
        Ok(Err(code)) => code,
        Err(_) => HOST_ERROR,
    }
}
unsafe fn string(p: *const c_char) -> Result<String, Code> {
    if p.is_null() {
        return Err(BAD_ARGUMENT);
    }
    let bytes = unsafe { CStr::from_ptr(p) }.to_bytes();
    if bytes.len() > MAX_INPUT_BYTES {
        return Err(OUT_OF_RANGE);
    }
    std::str::from_utf8(bytes)
        .map(str::to_owned)
        .map_err(|_| BAD_UTF8)
}
unsafe fn json<T: DeserializeOwned>(p: *const c_char) -> Result<T, Code> {
    serde_json::from_str(&unsafe { string(p)? }).map_err(|_| INVALID_SCHEMA)
}
unsafe fn host_ref<'a>(host: *mut RuneHost) -> Result<&'a RuneHost, Code> {
    unsafe { host.as_ref() }.ok_or(BAD_ARGUMENT)
}
#[no_mangle]
pub extern "C" fn rune_host_create(
    callback: Option<EventCallback>,
    user_data: *mut c_void,
) -> *mut RuneHost {
    catch_unwind(AssertUnwindSafe(|| {
        RuneHost::start(callback, user_data)
            .map_or(std::ptr::null_mut(), |h| Box::into_raw(Box::new(h)))
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Register one bounded, private single-face OpenType SFNT before opening a window. The
/// family must be the face's real family, not a CSS alias. Byte-identical calls are idempotent;
/// conflicting data for a registered family is rejected and leaves the original intact.
/// # Safety
/// `data` must point to `len` valid readable bytes. `family` is a NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_register_font_v1(data:*const u8,len:usize,family:*const c_char)->Code{
    call(|| unsafe{fonts::register(data,len,&string(family)?)})
}

/// Replace the entire tree and edit history, atomically, on successful validation.
/// # Safety
/// A live host and readable NUL-terminated input string are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_load_tree(
    host: *mut RuneHost,
    json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let mut tree: UiNode = unsafe { json(json_utf8)? };
        tree.prepare(&mut HashSet::new())?;
        h.change(move |s| s.try_replace_tree(tree))
    })
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct VisibilityPatch {
    name: String,
    visible: bool,
}

/// Set up to 32,768 unique visibility flags together via JSON [{"name":"Page","visible":true}].
/// No callback or view-epoch reset occurs. Hidden descendants cannot accept user input.
/// # Safety
/// A live host and readable NUL-terminated UTF-8 JSON string are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_visibility(
    host: *mut RuneHost,
    patch_json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let patch: Vec<VisibilityPatch> = unsafe { json(patch_json_utf8)? };
        if patch.len() > 32_768 {
            return Err(OUT_OF_RANGE);
        }
        let mut plan = HashMap::with_capacity(patch.len());
        for entry in patch {
            if entry.name.is_empty() || entry.name.contains('\0') || plan.insert(entry.name, entry.visible).is_some() {
                return Err(INVALID_SCHEMA);
            }
        }
        h.change_if(true, move |s| {
            if plan.is_empty() {
                return Ok(false);
            }
            fn check(n: &UiNode, plan: &HashMap<String, bool>, found: &mut usize, changed: &mut bool) {
                if let Some(&v) = plan.get(&n.name) {
                    *found += 1;
                    *changed |= n.visible != v;
                }
                for child in &n.children {
                    if *found == plan.len() { break; }
                    check(child, plan, found, changed);
                }
            }
            fn apply(n: &mut UiNode, plan: &mut HashMap<String, bool>) {
                if let Some(v) = plan.remove(&n.name) { n.visible = v; }
                for child in &mut n.children {
                    if plan.is_empty() { break; }
                    apply(child, plan);
                }
            }
            // All targets are checked in one owner-thread walk; no mutation on an
            // invalid late name, no repeated root search for each dense projection.
            let root = s.tree.as_mut().ok_or(UNKNOWN_CONTROL)?;
            let mut found = 0;
            let mut changed = false;
            check(root, &plan, &mut found, &mut changed);
            if found != plan.len() {
                return Err(UNKNOWN_CONTROL);
            }
            if changed {
                apply(root, &mut plan);
                s.invalidate_control_scope();
            }
            Ok(changed)
        })
    })
}

/// Update a label, button or checkbox caption, or replace an edit buffer. No user event is emitted.
/// A checkbox caption update never changes its checked state.
/// # Safety
/// A live host and readable NUL-terminated input strings are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_push_text(
    host: *mut RuneHost,
    control_name: *const c_char,
    text_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, text) = unsafe { (string(control_name)?, string(text_utf8)?) };
        h.change_if(false, move |s| {
            let node = s.node(&name, false)?;
            if node.has_mutable_caption()
                && node.text.as_deref() == Some(text.as_str())
            {
                return Ok(false);
            }
            // Edit assignments deliberately retain their revision/token behavior.
            node.set_text(text)?;
            Ok(true)
        })
    })
}

/// Decode a bounded static PNG before updating an image control. Null/0 clears the image.
/// # Safety
/// Live host, readable UTF-8 name and `length` readable bytes are required; bytes are borrowed for this call.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_set_image_png(
    host: *mut RuneHost,
    name: *const c_char,
    data: *const u8,
    length: usize,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(name)? };
        let raster = if data.is_null() && length == 0 {
            None
        } else {
            if length > image::MAX_BYTES {
                return Err(OUT_OF_RANGE);
            }
            if data.is_null() || length == 0 {
                return Err(BAD_ARGUMENT);
            }
            Some(image::decode(unsafe {
                std::slice::from_raw_parts(data, length)
            })?)
        };
        h.change_content(move |s| s.set_image(&name, raster))
    })
}
/// Patch one typed input quietly. A complete combo options+selected snapshot is atomic and idempotent.
/// # Safety
/// Live host and two readable NUL-terminated UTF-8 strings are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_input(
    host: *mut RuneHost,
    name: *const c_char,
    patch: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(name)? };
        let raw_patch = unsafe { string(patch)? };
        let patch: serde_json::Value = serde_json::from_str(&raw_patch).map_err(|_| INVALID_SCHEMA)?;
        if patch.get("options").is_some() {
            serde_json::from_str::<extended_inputs::ComboOwnerSnapshot>(&raw_patch)
                .map_err(|_| INVALID_SCHEMA)?;
        }
        h.change_if(false, move |s| {
            let node = s.node(&name, false)?;
            let before = node.input_token;
            node.patch_input(&patch, false)?;
            Ok(before != node.input_token)
        })
    })
}
/// Set checkbox (0 or 1) or progress (0..1) without emitting a user event.
/// # Safety
/// A live host and readable UTF-8 name are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_set_value(
    host: *mut RuneHost,
    name: *const c_char,
    value: f32,
) -> Code {
    call(|| {
        let host = unsafe { host_ref(host)? };
        let name = unsafe { string(name)? };
        host.change_if(false, move |s| {
            let n = s.node(&name, false)?;
            if !matches!(n.kind.as_str(), "checkbox" | "progress") && !animation::configured(n) {
                return Err(UNKNOWN_CONTROL);
            }
            if !(0.0..=1.0).contains(&value)
                || (n.kind == "checkbox" && value != 0.0 && value != 1.0)
            {
                return Err(OUT_OF_RANGE);
            }
            // Legacy motion explicitly takes ownership back from controlled playback.
            let controlled = n
                .event_graphics
                .as_mut()
                .is_some_and(|o| o.transport.take().is_some());
            let changed = controlled || n.value != value;
            if changed {
                n.value = value;
            }
            if controlled {
                // A stored transport is counted exactly once on its owner tree.
                if let Some(root) = s.tree.as_mut() {
                    root.controlled_animation_count -= 1;
                }
            }
            Ok(changed)
        })
    })
}
/// Control a named authored animation (v1). Query=0, PlayTo=1, Pause=2, Resume=3, Seek=4, Stop=5.
/// # Safety
/// Caller owns a live host and a readable NUL-terminated UTF-8 name; for query only,
/// output must point to an aligned, writable AnimationInfo. Other operations require a null output.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_animation_v1(
    host: *mut RuneHost,
    name: *const c_char,
    op: u32,
    value: f32,
    duration_ms: u32,
    output: *mut AnimationInfo,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(name)? };
        if op == animation::QUERY {
            if output.is_null() || value != 0. || duration_ms != 0 {
                return Err(BAD_ARGUMENT);
            }
            let info = h.run(move |s| {
                animation::sample(s.animation_node(&name)?, std::time::Instant::now())
            })?;
            unsafe { output.write(info) };
            Ok(())
        } else {
            if !output.is_null() {
                return Err(BAD_ARGUMENT);
            }
            h.change_if(false, move |s| {
                let n = s.animation_node(&name)?;
                let was = n
                    .event_graphics
                    .as_ref()
                    .is_some_and(|o| o.transport.is_some());
                let changed =
                    animation::apply(n, std::time::Instant::now(), op, value, duration_ms)?;
                if changed && !was {
                    if let Some(root) = s.tree.as_mut() {
                        root.controlled_animation_count += 1;
                    }
                }
                Ok(changed)
            })
        }
    })
}
/// Atomically replace one vector canvas scene. Source points use authored view-box coordinates.
/// # Safety
/// Caller supplies live host and readable, NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_canvas(
    host: *mut RuneHost,
    name: *const c_char,
    scene_json: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, scene) = unsafe {
            (
                string(name)?,
                json::<event_graphics::ArcCanvas>(scene_json)?,
            )
        };
        scene.validate()?;
        h.change_content(move |s| {
            let n = s.node(&name, false)?;
            if n.kind != "canvas" {
                return Err(UNKNOWN_CONTROL);
            }
            n.event_graphics.as_mut().ok_or(INVALID_SCHEMA)?.canvas = Some(scene);
            Ok(())
        })
    })
}
/// Validate the same static PNG contract used for image controls, without mutating any control.
/// # Safety
/// The caller supplies exactly `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_validate_png(data: *const u8, length: usize) -> Code {
    call(|| {
        if length > image::MAX_BYTES {
            return Err(OUT_OF_RANGE);
        }
        if data.is_null() || length == 0 {
            return Err(BAD_ARGUMENT);
        }
        image::decode(unsafe { std::slice::from_raw_parts(data, length) }).map(|_| ())
    })
}
/// Replace the full list and derive the primary selection from the first selected item.
/// # Safety
/// A live host and readable NUL-terminated input strings are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_list_items(
    host: *mut RuneHost,
    list_name: *const c_char,
    items_json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, items) = unsafe { (string(list_name)?, json(items_json_utf8)?) };
        h.change_content(move |s| s.node(&name, false)?.set_items(items))
    })
}

/// # Safety
/// A live host and readable NUL-terminated input strings are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_edit(
    host: *mut RuneHost,
    control_name: *const c_char,
    patch_json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, patch) = unsafe { (string(control_name)?, json(patch_json_utf8)?) };
        h.change_content(move |s| s.node(&name, false)?.patch_edit(patch))
    })
}

/// Accept a local edit, clamp the Unicode-scalar caret, then notify on this thread.
/// # Safety
/// A live host and readable NUL-terminated input strings are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_edit_input(
    host: *mut RuneHost,
    control_name: *const c_char,
    text_utf8: *const c_char,
    caret: u32,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, text) = unsafe { (string(control_name)?, string(text_utf8)?) };
        let (name, payload) = h.change_content(move |s| {
            let payload = s.node(&name, true)?.local_edit(text, caret as usize)?;
            Ok((name, payload))
        })?;
        h.emit(&name, "change", &payload)
    })
}

/// Read edit state as UTF-8 JSON. required includes the NUL; null buffer/0 queries the size.
/// A short buffer is untouched, with the current required length returned.
/// # Safety
/// A live host, readable name, valid writable aligned required pointer, and a writable
/// buffer of capacity bytes (unless null/0) are required. The output ranges must not overlap.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_get_edit(
    host: *mut RuneHost,
    control_name: *const c_char,
    buffer: *mut c_char,
    capacity: u32,
    required: *mut u32,
) -> Code {
    call(|| {
        if required.is_null() || (buffer.is_null() && capacity != 0) {
            return Err(BAD_ARGUMENT);
        }
        unsafe {
            *required = 0;
        }
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(control_name)? };
        let state = h.run(move |s| {
            let edit = s.node(&name, false)?.edit_state().ok_or(UNKNOWN_CONTROL)?;
            serde_json::to_string(edit).map_err(|_| HOST_ERROR)
        })?;
        let needed = u32::try_from(state.len() + 1).map_err(|_| OUT_OF_RANGE)?;
        unsafe {
            *required = needed;
        }
        if buffer.is_null() {
            return Ok(());
        }
        if capacity < needed {
            return Err(BUFFER_SHORT);
        }
        unsafe {
            std::ptr::copy_nonoverlapping(state.as_ptr(), buffer.cast::<u8>(), state.len());
            *buffer.add(state.len()) = 0;
        }
        Ok(())
    })
}

/// Dispatch a press on a visible and enabled target (including all its ancestors).
/// # Safety
/// A live host and readable NUL-terminated name are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_press(
    host: *mut RuneHost,
    control_name: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(control_name)? };
        let name = h.run(move |s| {
            s.node(&name, true)?;
            Ok(name)
        })?;
        h.emit(&name, "press", "{}")
    })
}

/// Select an enabled row in the current wire `items` array; emit its key,
/// zero-based array index, and text. The index is not the pre-filter FMX index.
/// # Safety
/// A live host and readable NUL-terminated name are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_select_item(
    host: *mut RuneHost,
    list_name: *const c_char,
    index: u32,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(list_name)? };
        let (name, payload) = h.change_content(move |s| {
            let payload = s.node(&name, true)?.select(index as usize)?;
            Ok((name, payload))
        })?;
        h.emit(&name, "select", &payload)
    })
}

/// Update availability without replacing the tree, draft or selection. Does not emit an event.
/// # Safety
/// A live host and readable NUL-terminated name are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_set_enabled(
    host: *mut RuneHost,
    control_name: *const c_char,
    enabled: u32,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(control_name)? };
        if enabled > 1 {
            return Err(BAD_ARGUMENT);
        }
        h.change_if(false, move |s| {
            let node = s.node(&name, false)?;
            let enabled = enabled == 1;
            let changed = node.enabled != enabled;
            if changed {
                node.enabled = enabled;
                s.invalidate_control_scope();
            }
            Ok(changed)
        })
    })
}

/// Show or dismiss a declared overlay on a named trigger without firing callbacks.
/// The owning native view mounts it above scrolling content. Replacing the tree or hiding
/// its owner discards it. A popup and a non-modal toast can coexist.
/// # Safety
/// A live host and readable NUL-terminated UTF-8 name are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_set_overlay_open(
    host: *mut RuneHost,
    name: *const c_char,
    open: u32,
) -> Code {
    call(|| {
        if open > 1 {
            return Err(BAD_ARGUMENT);
        }
        let h = unsafe { host_ref(host)? };
        let name = unsafe { string(name)? };
        h.change_content(move |s| s.show_overlay(&name, open == 1, None).map(|_| ()))
    })
}

/// Run one native Rune window on the current thread until it closes. It uses a
/// previously loaded snapshot and calls caller callbacks on this thread. This is
/// an owning-thread/blocking entry point, not an FMX message-loop adapter.
/// # Safety
/// A live host and readable NUL-terminated title are required. The caller must
/// not concurrently destroy the host or call this function from a callback.
#[cfg(any(windows, target_os = "linux"))]
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_run_window(
    host: *mut RuneHost,
    title_utf8: *const c_char,
    width: u32,
    height: u32,
) -> Code {
    unsafe { run_native_window(host, title_utf8, width, height, None) }
}

/// Run the independent stand with a local renderer policy, workload and FPS meter.
///
/// # Safety
/// Same ownership and thread requirements as [rune_bridge_run_window].
#[cfg(all(feature = "render-stress", any(windows, target_os = "linux")))]
pub unsafe fn run_stress_window(
    host: *mut RuneHost,
    title: &str,
    width: u32,
    height: u32,
    options: StressOptions,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        if title.trim().is_empty() {
            return Err(BAD_ARGUMENT);
        }
        if title.len() > 4096 || !valid_size(width, height) {
            return Err(OUT_OF_RANGE);
        }
        let window = h.open_gui()?;
        gui::run_window_with_options(
            window.client(),
            title.to_owned(),
            width,
            height,
            None,
            gui::NativeWindowOptions {
                stress: Some(options),
            },
        )
    })
}

/// Run a window with an optional caller close-veto. 1 permits closing; other values keep it open.
/// # Safety
/// As for rune_bridge_run_window. The callback and context must outlive the entire call and must not unwind.
#[cfg(any(windows, target_os = "linux"))]
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_run_window_checked(
    host: *mut RuneHost,
    title: *const c_char,
    width: u32,
    height: u32,
    query: Option<extern "C" fn(*mut c_void) -> i32>,
    ctx: *mut c_void,
) -> Code {
    unsafe { run_native_window(host, title, width, height, query.map(|f| (f, ctx))) }
}

#[cfg(any(windows, target_os = "linux"))]
unsafe fn run_native_window(
    host: *mut RuneHost,
    title: *const c_char,
    width: u32,
    height: u32,
    close_query: Option<(extern "C" fn(*mut c_void) -> i32, *mut c_void)>,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let title = unsafe { string(title)? };
        if title.trim().is_empty() {
            return Err(BAD_ARGUMENT);
        }
        // Both public launch modes share this validation and owning-thread guard.
        if title.len() > 4096 || !valid_size(width, height) {
            return Err(OUT_OF_RANGE);
        }
        let window = h.open_gui()?;
        gui::run_window(window.client(), title, width, height, close_query)
    })
}
/// Render all updates submitted before this call; never writes a placeholder for a missing tree.
/// # Safety
/// A live host and readable NUL-terminated path are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_render_headless_png(
    host: *mut RuneHost,
    width: u32,
    height: u32,
    out_path_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let path = unsafe { string(out_path_utf8)? };
        if h.owner_cell_mode()?{return Err(UNSUPPORTED)}
        if !valid_size(width, height) {
            return Err(OUT_OF_RANGE);
        }
        if path.is_empty() {
            return Err(BAD_ARGUMENT);
        }
        let dark = h.theme_info().dark;
        h.run(move |s| {
            let tree = s.tree.as_ref().ok_or(UNKNOWN_CONTROL)?;
            rune_renderer::render_tree_to_png_themed(Some(tree), width, height, &path,dark).map_err(|_| IO_ERROR)
        })
    })
}

/// Synthetic event injection for compatibility/tests, not a local edit or press simulation.
/// # Safety
/// A live host, readable name/kind, and null or a readable NUL-terminated payload are required.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_emit_test_event(
    host: *mut RuneHost,
    control_name: *const c_char,
    event_kind: *const c_char,
    payload_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let (name, kind) = unsafe { (string(control_name)?, string(event_kind)?) };
        let payload = if payload_utf8.is_null() {
            String::new()
        } else {
            unsafe { string(payload_utf8)? }
        };
        if matches!(kind.as_str(),"table_cell_proposal"|"table_window_offer"|"table_header_offer"|"table_detail_load"|"table_filter_choices_load"|"table_paged_filter_choices_load"|"table_detail_tree_load"|"table_detail_tree_v2_load"|"table_detail_tree_leaf_offer"){return Err(STALE)}
        h.emit(&name, &kind, &payload)
    })
}

/// Destroy an idle host. OK consumes the handle; BUSY leaves it live and unchanged.
/// A null pointer is always a successful no-op, even during a callback.
/// # Safety
/// Pass null or a live pointer from rune_host_create, never a dangling or previously
/// consumed pointer. The caller must serialize destruction against every other host
/// operation and callback on other threads. A guarded attempt from an event, close
/// query, or wake callback on the current thread (on any host), or against a target
/// holding a standalone/embedded window lease, returns BUSY without consuming it.
#[must_use = "only OK consumes the host; keep the handle and callback context on BUSY"]
#[no_mangle]
pub unsafe extern "C" fn rune_host_destroy(host: *mut RuneHost) -> Code {
    if host.is_null() {
        return OK;
    }
    if host::in_callback() || unsafe { (*host).window_active() || (*host).menu_busy() || (*host).cell_busy() || (*host).owner_header_close_pending() } {
        return BUSY;
    }
    // Ownership moves here. In particular, the generic call() wrapper must NOT
    // return HOST_ERROR if cleanup unwinds: a retry would use an invalid pointer.
    // The ordinary host teardown drains/closes the queue and joins its worker;
    // success reports consumption, not the success of earlier worker jobs.
    consume_host(unsafe { Box::from_raw(host) })
}

fn consume_host<T>(owned: Box<T>) -> Code {
    // The default panic hook retains diagnostics. Never drop a possibly
    // panicking panic payload across the foreign boundary.
    if let Err(payload) = catch_unwind(AssertUnwindSafe(|| drop(owned))) {
        if let Err(nested) = catch_unwind(AssertUnwindSafe(|| drop(payload))) {
            std::mem::forget(nested);
        }
    }
    OK
}

#[cfg(test)]
mod destruction_tests;
#[cfg(test)]
mod bridge_properties;
#[cfg(test)]
mod bridge_tests;

#[cfg(test)]
mod ribbon_bridge_tests;

#[cfg(test)]
mod date_optional_lens_probe;

#[cfg(test)]
mod date_intent_probe;
