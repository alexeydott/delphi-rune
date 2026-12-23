// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Cross-check the external theme contract through the bridge ABI, actual CPU PNG
//! export and live Rune event loop. No OS theme settings or process-wide
//! environment variables are modified; two independent hosts run in one process.
use super::{poll, view, WindowState};
use crate::*;
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr, CString};
use std::ptr::null_mut;

const SYSTEM: u32 = 0;
const LIGHT: u32 = 1;
const DARK: u32 = 2;
const XML: &CStr = c"<customUI><ribbon><tabs><tab id=\"home\" label=\"Home\"><group id=\"group\" label=\"Tools\"><toggleButton id=\"bold\" label=\"Bold\" onAction=\"ToggleBold\"/></group></tab></tabs></ribbon></customUI>";

type Events = RefCell<Vec<(String, String, Value)>>;

extern "C" fn record(
    user: *mut c_void,
    id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // All pointers are supplied by this synchronous host, whose Events outlive it.
    unsafe {
        let events = &*user.cast::<Events>();
        if let (Ok(id), Ok(kind), Ok(value)) = (
            CStr::from_ptr(id).to_str(),
            CStr::from_ptr(kind).to_str(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()),
        ) {
            events
                .borrow_mut()
                .push((id.to_owned(), kind.to_owned(), value));
        }
    }
}

struct Host(*mut RuneHost);
impl Host {
    fn new(events: Option<&mut Events>) -> Self {
        let (callback, user) = events.map_or((None, null_mut()), |e| {
            (Some(record as EventCallback), (e as *mut Events).cast())
        });
        let raw = rune_host_create(callback, user);
        assert!(!raw.is_null());
        Self(raw)
    }
    fn state(&self) -> [u32; 3] {
        let (mut requested, mut effective, mut source) = (u32::MAX, u32::MAX, u32::MAX);
        assert_eq!(
            unsafe {
                rune_bridge_get_theme_v1(self.0, &mut requested, &mut effective, &mut source)
            },
            OK
        );
        [requested, effective, source]
    }
    fn set(&self, theme: u32) -> Code {
        unsafe { rune_bridge_set_theme_v1(self.0, theme) }
    }
    fn load(&self, tree: Value) {
        let data = CString::new(tree.to_string()).unwrap();
        assert_eq!(unsafe { rune_bridge_load_tree(self.0, data.as_ptr()) }, OK);
    }
    fn observed_edit(&self, id: &CStr) -> Value {
        let mut size = 0;
        assert_eq!(
            unsafe { rune_bridge_get_edit(self.0, id.as_ptr(), null_mut(), 0, &mut size) },
            OK
        );
        let mut data = vec![0u8; size as usize];
        assert_eq!(
            unsafe {
                rune_bridge_get_edit(
                    self.0,
                    id.as_ptr(),
                    data.as_mut_ptr().cast(),
                    size,
                    &mut size,
                )
            },
            OK
        );
        serde_json::from_slice(&data[..size as usize - 1]).unwrap()
    }
    fn load_ribbon(&self, id: &CStr) {
        assert_eq!(
            unsafe { rune_bridge_ribbon_load_v1(self.0, id.as_ptr(), XML.as_ptr()) },
            OK
        );
    }
    fn read_ribbon(&self, id: &CStr) -> Value {
        let mut size = 0;
        assert_eq!(
            unsafe { rune_bridge_ribbon_get_v1(self.0, id.as_ptr(), null_mut(), 0, &mut size) },
            OK
        );
        let mut data = vec![0u8; size as usize];
        assert_eq!(
            unsafe {
                rune_bridge_ribbon_get_v1(
                    self.0,
                    id.as_ptr(),
                    data.as_mut_ptr().cast(),
                    size,
                    &mut size,
                )
            },
            OK
        );
        serde_json::from_slice(&data[..size as usize - 1]).unwrap()
    }
    fn frame(&self, w: u32, h: u32) -> Frame {
        // Keep scratch under this checkout so DLL test runs do not accumulate on C:.
        let scratch = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("target")
            .join("theme-contract-tests");
        std::fs::create_dir_all(&scratch).unwrap();
        let temp = tempfile::Builder::new()
            .prefix("png-")
            .tempdir_in(scratch)
            .unwrap();
        let file = temp.path().join("frame.png");
        let path = CString::new(file.to_str().unwrap()).unwrap();
        assert_eq!(
            unsafe { rune_bridge_render_headless_png(self.0, w, h, path.as_ptr()) },
            OK
        );
        let mut reader = png::Decoder::new(std::fs::File::open(&file).unwrap())
            .read_info()
            .unwrap();
        let mut data = vec![0; reader.output_buffer_size()];
        let info = reader.next_frame(&mut data).unwrap();
        assert_eq!(
            (info.width, info.height, info.color_type, info.bit_depth),
            (w, h, png::ColorType::Rgba, png::BitDepth::Eight)
        );
        data.truncate(info.buffer_size());
        Frame {
            w: w as usize,
            h: h as usize,
            data,
        }
    }
}
impl Drop for Host {
    fn drop(&mut self) {
        assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
    }
}

fn system_state(got: [u32; 3]) {
    assert_eq!(got[0], SYSTEM);
    assert!(
        matches!(got[1], LIGHT | DARK),
        "effective is never System: {got:?}"
    );
    assert!(
        matches!(got[2], 1 | 2),
        "System must distinguish OS from fallback: {got:?}"
    );
    if got[2] == 2 {
        assert_eq!(
            got[1], DARK,
            "unavailable system preference falls back to Dark"
        );
    }
}

#[test]
fn theme_ffi_is_per_host_available_before_load_and_rejects_bad_writes_atomically() {
    let a = Host::new(None);
    let b = Host::new(None);
    system_state(a.state());
    system_state(b.state());
    assert_eq!(a.set(LIGHT), OK);
    assert_eq!(b.set(DARK), OK);
    assert_eq!(a.state(), [LIGHT, LIGHT, 0]);
    assert_eq!(b.state(), [DARK, DARK, 0]);
    // Merely returning per-host metadata is not enough: interleave the real
    // renderer with the opposite host without changing either preference.
    let bare = json!({"name":"F","kind":"form","w":12,"h":12});
    a.load(bare.clone());
    b.load(bare);
    let first = a.frame(12, 12);
    let second = b.frame(12, 12);
    assert!(lightness(first.rgb(6, 6)) > lightness(second.rgb(6, 6)) + 6000);
    assert_eq!(
        a.frame(12, 12).data,
        first.data,
        "rendering a dark host leaked into a light one"
    );
    for invalid in [3, 0x80000000, u32::MAX] {
        assert_eq!(a.set(invalid), OUT_OF_RANGE);
        assert_eq!(a.state(), [LIGHT, LIGHT, 0]);
    }
    assert_eq!(
        unsafe { rune_bridge_set_theme_v1(null_mut(), LIGHT) },
        BAD_ARGUMENT
    );

    let sentinels = [17u32, 33, 65];
    for drop_index in 0..3 {
        let mut outputs = sentinels;
        let p = outputs.as_mut_ptr();
        // Non-null outputs still belong to separate, valid writable slots.
        let mut args = [p, unsafe { p.add(1) }, unsafe { p.add(2) }];
        args[drop_index] = null_mut();
        assert_eq!(
            unsafe { rune_bridge_get_theme_v1(a.0, args[0], args[1], args[2]) },
            BAD_ARGUMENT
        );
        assert_eq!(
            outputs, sentinels,
            "a nil out pointer must not zero other results"
        );
    }
    for [i, j, k] in [[0, 0, 2], [0, 1, 1], [0, 1, 0], [0, 0, 0]] {
        let mut outputs = sentinels;
        let p = outputs.as_mut_ptr();
        assert_eq!(
            unsafe { rune_bridge_get_theme_v1(a.0, p.add(i), p.add(j), p.add(k)) },
            BAD_ARGUMENT
        );
        assert_eq!(
            outputs, sentinels,
            "alias ({i},{j},{k}) partially wrote results"
        );
    }
    let mut outputs = sentinels;
    let p = outputs.as_mut_ptr();
    assert_eq!(
        unsafe { rune_bridge_get_theme_v1(null_mut(), p, p.add(1), p.add(2)) },
        BAD_ARGUMENT
    );
    assert_eq!(outputs, sentinels);
    assert_eq!(a.set(SYSTEM), OK);
    system_state(a.state());
    assert_eq!(b.state(), [DARK, DARK, 0]);
    assert_eq!(b.set(SYSTEM), OK);
    system_state(b.state());
}

#[test]
fn theme_live_fifo_preserves_epoch_geometry_selected_row_ribbon_draft_and_callback_order() {
    let _lock = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let h = Host::new(Some(&mut events));
    assert_eq!(h.set(DARK), OK);
    h.load(json!({"name":"F","kind":"form","w":470,"h":300,"children":[
        {"name":"Edit","kind":"edit","w":170,"h":36},{"name":"Rows","kind":"list","y":45,"w":150,"h":60,
         "items":[{"key":"a","text":"First"},{"key":"b","text":"Second"}]},
        {"name":"Run","kind":"button","x":190,"w":100,"h":30,"text":"Run"},
        {"name":"Commands","kind":"ribbon","y":120,"w":450,"h":140}]}));
    h.load_ribbon(c"Commands");
    assert_eq!(
        unsafe {
            rune_bridge_edit_input(h.0, c"Edit".as_ptr(), c"\u{0436}\u{1f642} text".as_ptr(), 2)
        },
        OK
    );
    assert_eq!(
        unsafe { rune_bridge_select_item(h.0, c"Rows".as_ptr(), 1) },
        OK
    );
    assert_eq!(
        unsafe {
            rune_bridge_ribbon_patch_v1(
                h.0,
                c"Commands".as_ptr(),
                c"{\"controls\":[{\"id\":\"bold\",\"pressed\":true}]}".as_ptr(),
            )
        },
        OK
    );
    let initial_edit = h.observed_edit(c"Edit");
    let initial_ribbon = h.read_ribbon(c"Commands");
    assert_eq!(initial_edit["caret"], 2);
    assert_eq!(initial_ribbon["controls"]["bold"]["pressed"], true);
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    use std::sync::{
        atomic::{AtomicUsize, Ordering},
        Arc,
    };
    let wakes = Arc::new(AtomicUsize::new(0));
    let observed = wakes.clone();
    gui.set_waker(Arc::new(move || {
        observed.fetch_add(1, Ordering::SeqCst);
    }))
    .unwrap();
    let before = gui.snapshot(None).unwrap().unwrap();
    let before_wakes = wakes.load(Ordering::SeqCst);
    let events_before = events.borrow().clone();
    assert_eq!(events_before.len(), 2);
    assert_eq!(h.set(LIGHT), OK);
    // A native repaint is required, not a gratuitous full tree publication.
    let after = gui.snapshot(None).unwrap().unwrap();
    let painted_wakes = wakes.load(Ordering::SeqCst);
    assert!(
        painted_wakes > before_wakes,
        "new effective palette did not wake the window"
    );
    assert_eq!(after.stamp.epoch, before.stamp.epoch);
    assert_eq!(
        after.stamp.geometry_revision,
        before.stamp.geometry_revision
    );
    assert_eq!(after.tree.children[1].selected_index, Some(1));
    assert_eq!(h.observed_edit(c"Edit"), initial_edit);
    assert_eq!(h.read_ribbon(c"Commands"), initial_ribbon);
    assert_eq!(
        *events.borrow(),
        events_before,
        "programmatic theming is not a user event"
    );
    assert_eq!(h.set(LIGHT), OK);
    assert_eq!(h.set(98), OUT_OF_RANGE);
    assert_eq!(
        wakes.load(Ordering::SeqCst),
        painted_wakes,
        "duplicate/invalid theme woke the native renderer"
    );
    assert!(
        gui.snapshot(Some(after.stamp)).unwrap().is_none(),
        "repeated or invalid themes must not invalidate"
    );
    assert_eq!(
        gui.press(before.stamp, "Run"),
        Ok(()),
        "the same live element must still accept its gesture"
    );
    assert_eq!(
        events
            .borrow()
            .last()
            .map(|(id, k, _)| (id.as_str(), k.as_str())),
        Some(("Run", "press"))
    );
    assert_eq!(events.borrow().len(), 3);
}

pub(super) type Roi = [usize; 4];
pub(super) struct Frame {
    w: usize,
    h: usize,
    data: Vec<u8>,
}
impl Frame {
    pub(super) fn rgb(&self, x: usize, y: usize) -> [u8; 3] {
        assert!(x < self.w && y < self.h);
        let i = (x + y * self.w) * 4;
        self.data[i..i + 3].try_into().unwrap()
    }
    pub(super) fn diff(&self, other: &Self, r: Roi) -> usize {
        assert_eq!((self.w, self.h), (other.w, other.h));
        let [x, y, w, h] = r;
        assert!(x + w <= self.w && y + h <= self.h);
        (y..y + h)
            .map(|row| {
                let from = (row * self.w + x) * 4;
                let to = from + w * 4;
                self.data[from..to]
                    .chunks_exact(4)
                    .zip(other.data[from..to].chunks_exact(4))
                    .filter(|(a, b)| a != b)
                    .count()
            })
            .sum()
    }
    pub(super) fn contains(&self, color: [u8; 3], tolerance: u8, r: Roi) -> bool {
        let [x, y, w, h] = r;
        (y..y + h).any(|dy| {
            (x..x + w).any(|dx| {
                self.rgb(dx, dy)
                    .into_iter()
                    .zip(color)
                    .all(|(a, b)| a.abs_diff(b) <= tolerance)
            })
        })
    }
}
fn lightness(c: [u8; 3]) -> u32 {
    u32::from(c[0]) * 21 + u32::from(c[1]) * 72 + u32::from(c[2]) * 7
}

// All ROI on the same authored matte, unless the form's own exposed backdrop is the subject.
fn placed(name: &str, kind: &str, r: Roi, mut extra: Value) -> Value {
    let [x, y, w, h] = r;
    for (key, value) in [
        ("name", json!(name)),
        ("kind", json!(kind)),
        ("x", json!(x)),
        ("y", json!(y)),
        ("w", json!(w)),
        ("h", json!(h)),
    ] {
        extra[key] = value;
    }
    extra
}

#[test]
fn theme_png_plain_controls_and_authored_graphics_do_not_mask_each_other() {
    let h = Host::new(None);
    let controls = vec![
        placed("Label", "label", [4, 4, 91, 32], json!({"text":"Normal"})),
        placed(
            "Button",
            "button",
            [105, 4, 89, 32],
            json!({"text":"Default"}),
        ),
        placed(
            "Edit",
            "edit",
            [207, 4, 89, 32],
            json!({"placeholder":"Type"}),
        ),
        placed(
            "Disabled",
            "button",
            [310, 4, 112, 32],
            json!({"enabled":false,"text":"Disabled"}),
        ),
        placed(
            "Flag",
            "checkbox",
            [4, 45, 91, 32],
            json!({"text":"On","value":1}),
        ),
        placed(
            "Progress",
            "progress",
            [105, 48, 89, 20],
            json!({"value":0.55}),
        ),
        placed(
            "Rows",
            "list",
            [207, 45, 89, 52],
            json!({"item_height":26,"selected_index":1,"items":[
                {"key":"a","text":"One"},{"key":"b","text":"Two"}]}),
        ),
        placed("Scroll", "scroll", [310, 45, 112, 46], json!({})),
        placed(
            "Swatch",
            "rect",
            [4, 109, 91, 37],
            json!({"fill":"#c33491","radius":0}),
        ),
        placed(
            "Ink",
            "label",
            [105, 109, 89, 37],
            json!({"fill":"#283447","text":"MARK","text_color":"#edac20","font_size":21}),
        ),
        placed(
            "Vector",
            "canvas",
            [207, 109, 42, 37],
            json!({"event_graphics":{"canvas":{"size":[10,10],
             "paths":[{"points":[[0,0],[10,0],[10,10],[0,10]],"fill":"#29bcb3"}]}}}),
        ),
        placed(
            "Svg",
            "svg",
            [263, 109, 42, 37],
            json!({"event_graphics":{"svg":
            "<svg xmlns='http://www.w3.org/2000/svg' width='40' height='36' viewBox='0 0 40 36'><path fill='#9951be' d='M0 0h40v36H0z'/></svg>"}}),
        ),
        placed(
            "Bitmap",
            "image",
            [322, 109, 32, 32],
            json!({"image_mode":"stretch"}),
        ),
    ];
    h.load(json!({"name":"F","kind":"form","w":460,"h":158,"children":[
        {"name":"matte","kind":"layout","w":430,"h":152,"fill":"#687482","children":controls}]}));
    let mut image = Vec::new();
    {
        let mut e = png::Encoder::new(&mut image, 2, 2);
        e.set_depth(png::BitDepth::Eight);
        e.set_color(png::ColorType::Rgba);
        e.write_header()
            .unwrap()
            .write_image_data(&[77u8, 204, 44, 255].repeat(4))
            .unwrap();
    }
    assert_eq!(
        unsafe { rune_bridge_set_image_png(h.0, c"Bitmap".as_ptr(), image.as_ptr(), image.len()) },
        OK
    );
    assert_eq!(h.set(DARK), OK);
    let d = h.frame(460, 158);
    assert_eq!(h.set(LIGHT), OK);
    let l = h.frame(460, 158);
    assert!(
        lightness(l.rgb(445, 15)) > lightness(d.rgb(445, 15)) + 6000,
        "public Light PNG still has the Dark backdrop"
    );
    for (id, r) in [
        ("label", [4, 4, 91, 32]),
        ("button", [105, 4, 89, 32]),
        ("edit", [207, 4, 89, 32]),
        ("disabled", [310, 4, 112, 32]),
        ("checked", [4, 45, 91, 32]),
        ("progress", [105, 48, 89, 20]),
        ("normal row", [207, 46, 89, 24]),
        ("selected row", [207, 72, 89, 24]),
        ("viewport", [310, 45, 112, 46]),
    ] {
        assert!(d.diff(&l, r) > 12, "{id} did not respond on constant matte");
    }
    for (id, r, expected) in [
        ("matte", [390, 112, 28, 30], [104, 116, 130]),
        ("authored solid fill", [4, 109, 91, 37], [195, 52, 145]),
        ("authored text color", [105, 109, 89, 37], [237, 172, 32]),
        ("vector", [207, 109, 42, 37], [41, 188, 179]),
        ("svg", [263, 109, 42, 37], [153, 81, 190]),
        ("bitmap", [322, 109, 32, 32], [77, 204, 44]),
    ] {
        assert_eq!(d.diff(&l, r), 0, "authored {id} changed after theming");
        assert!(
            d.contains(expected, 7, r),
            "authored {id} was missing even in Dark PNG"
        );
    }
    assert_eq!(h.set(DARK), OK);
    assert_eq!(
        h.frame(460, 158).data,
        d.data,
        "returning Dark must restore the exact unchanged scene"
    );
}

/// The secondary text is 11 DIP, so a selected row must retain normal-text
/// contrast. Check both the declared palette and the pixels of a real PNG.
#[test]
fn theme_selected_list_detail_preserves_small_text_contrast_in_both_modes() {
    fn luminance(c: u32) -> f64 {
        let gamma = |x: u32| {
            let v = f64::from(x & 255) / 255.0;
            if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
        };
        0.2126*gamma(c >> 16) + 0.7152*gamma(c >> 8) + 0.0722*gamma(c)
    }
    let h = Host::new(None);
    h.load(json!({"name":"F","kind":"form","w":236,"h":99,"children":[
        {"name":"List","kind":"list","x":0,"y":0,"w":230,"h":96,"item_height":44,
         "selected_index":0,"items":[{"key":"a","text":"Card","detail":"Print ready"},{"key":"b","text":"Other","detail":"Unselected detail"}]}]}));
    for (mode, t) in [(DARK, &crate::theme::DARK),(LIGHT, &crate::theme::LIGHT)] {
        assert_eq!(h.set(mode), OK);
        let fg=luminance(t.selected_detail);
        let bg=luminance(t.selected_row);
        assert!((fg.max(bg)+0.05)/(fg.min(bg)+0.05)>=4.5, "selected detail on row in theme {mode}");
        let rgb=|v:u32|[(v>>16)as u8,(v>>8)as u8,v as u8];
        let f=h.frame(236,99);
        assert!(f.contains(rgb(t.selected_detail),4,[5,23,99,15]), "selected detail foreground, theme {mode}");
        assert!(f.contains(rgb(t.selected_row),0,[120,4,50,12]), "selected background unexpectedly changed");
    }
}

#[test]
fn theme_png_retained_input_navigation_and_ribbon_use_the_effective_host_palette() {
    let h = Host::new(None);
    let choices = json!([{"key":"a","label":"A"},{"key":"b","label":"B"}]);
    let mut children = Vec::new();
    let mut regions = Vec::new();
    for (i, (id, input)) in [
        (
            "slider",
            json!({"type":"slider","value":3,"step":1,"min":0,"max":10}),
        ),
        (
            "range",
            json!({"type":"range","low":2,"high":7,"step":1,"min":0,"max":10}),
        ),
        ("switch", json!({"type":"switch","checked":true})),
        (
            "radio",
            json!({"type":"radio","options":choices,"selected":"a"}),
        ),
        (
            "combo",
            json!({"type":"combo","options":choices,"selected":"b"}),
        ),
        (
            "number",
            json!({"type":"number","value":3,"step":1,"min":0,"max":10}),
        ),
        ("date", json!({"type":"date","value":"2024-02-29"})),
        ("color", json!({"type":"color","value":"#1ac7f2"})),
    ]
    .into_iter()
    .enumerate()
    {
        let r = [(i % 4) * 156 + 4, (i / 4) * 108 + 5, 147, 98];
        children.push(placed(id, "input", r, json!({"input":input})));
        regions.push((id, r));
    }
    let nav = [
        ("tabs", json!({"entries":choices,"active":"a"})),
        (
            "tree",
            json!({"entries":[{"key":"a","label":"Tree item","expanded":true},{"key":"b","parent":"a","label":"Child"}],"active":"a"}),
        ),
        (
            "table",
            json!({"columns":[{"key":"col","label":"Title","width":60}],"rows":[{"key":"r","cells":["Row"]}],"active":"r"}),
        ),
        ("disclosure", json!({"title":"Details","open":true})),
        ("split", json!({"title":"Panes","ratio":0.5})),
    ];
    for (i, (id, spec)) in nav.into_iter().enumerate() {
        let r = if i < 4 {
            [i * 156 + 4, 221, 147, 82]
        } else {
            [4, 315, 147, 110]
        };
        let mut extra = json!({"data_nav":spec});
        if id == "split" {
            extra["children"] =
                json!([{"name":"paneA","kind":"layout"},{"name":"paneB","kind":"layout"}]);
        }
        children.push(placed(id, id, r, extra));
        regions.push((id, r));
    }
    let memo = [160, 315, 144, 82];
    children.push(placed(
        "memo",
        "edit",
        memo,
        json!({"multiline":true,"text":"First line\nSecond line"}),
    ));
    regions.push(("memo", memo));
    let ribbon = [316, 313, 302, 132];
    children.push(placed("ribbon", "ribbon", ribbon, json!({})));
    regions.push(("ribbon", ribbon));
    // The matte is identical in both frames: a themed parent cannot hide an unthemed child.
    h.load(
        json!({"name":"Form","kind":"form","w":625,"h":452,"fill":"#768393","children":children}),
    );
    h.load_ribbon(c"ribbon");
    assert_eq!(
        unsafe {
            rune_bridge_ribbon_patch_v1(
                h.0,
                c"ribbon".as_ptr(),
                c"{\"controls\":[{\"id\":\"bold\",\"pressed\":true}]}".as_ptr(),
            )
        },
        OK
    );
    assert_eq!(h.set(DARK), OK);
    let d = h.frame(625, 452);
    assert_eq!(h.set(LIGHT), OK);
    let l = h.frame(625, 452);
    assert_eq!(
        d.rgb(622, 448),
        l.rgb(622, 448),
        "authored frame not isolated"
    );
    let unchanged: Vec<_> = regions
        .iter()
        .filter(|(_, r)| d.diff(&l, *r) < 4)
        .map(|(id, _)| *id)
        .collect();
    assert!(
        unchanged.is_empty(),
        "controls with no independently visible color change: {unchanged:?}"
    );
    assert_eq!(
        h.read_ribbon(c"ribbon")["controls"]["bold"]["pressed"],
        true
    );
    assert_eq!(h.set(DARK), OK);
    assert_eq!(h.frame(625, 452).data, d.data);
}

pub(super) fn advance(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..10 {
        rt.frame(0.025);
    }
}

/// Observe the output of the real interactive adapter in its current state,
/// rather than calling public PNG export (which intentionally has no focus or pointer).
pub(super) fn live_frame(rt: &mut rune::Runtime<WindowState>, w: u32, h: u32) -> Frame {
    use rune::render::cpu_boot::{CpuPainter, Scene, Target};
    let mut painter = CpuPainter::new(1);
    painter.fill_masks(&mut rt.text.atlas);
    let mut data = vec![0; w as usize * h as usize * 4];
    let scene = Scene::new(
        &rt.instances,
        &rt.text.atlas,
        &rt.images,
        (w, h),
        rt.clear_color(),
    )
    .spatial_nodes(rt.spatial_nodes());
    painter
        .paint(&scene, &mut Target::new(&mut data, w, h))
        .unwrap();
    for p in data.chunks_exact_mut(4) {
        p.swap(0, 2);
    }
    Frame {
        w: w as usize,
        h: h as usize,
        data,
    }
}

/// The empty part of a Kit control is not a request for a black rectangle.
/// Use an authored matte and real public PNG output to distinguish an omitted
/// brush from opaque black, transparent black, a translucent fill and a role.
#[test]
fn theme_container_frames_inherit_the_matte_and_preserve_explicit_fills() {
    const KINDS: [&str; 8] = [
        "tabs",
        "tree",
        "table",
        "split",
        "disclosure",
        "input",
        "layout",
        "rect",
    ];
    let host = Host::new(None);
    let mut children = Vec::new();
    for (row, kind) in KINDS.iter().copied().enumerate() {
        for (col, fill) in [
            None,
            Some("#000000"),
            Some("#00000000"),
            Some("#3070b080"),
            Some("@field"),
        ]
        .into_iter()
        .enumerate()
        {
            let id = format!("{kind}{col}");
            let page = format!("{id}Page");
            let mut n = json!({"name":id,"kind":kind,"x":col*155,"y":20+row*100,"w":150,"h":96});
            match kind {
                "tabs" => {
                    n["data_nav"] = json!({"active":"a","tab_header":{"position":"top","height":25},
                        "entries":[{"key":"a","label":"A","page":page}]});
                    n["children"] =
                        json!([{"name":page,"kind":"layout","x":0,"y":25,"w":150,"h":71}]);
                }
                "tree" => {
                    n["data_nav"] = json!({"entries":[{"key":"a","label":"Item"}],"active":"a"})
                }
                "table" => {
                    n["data_nav"] = json!({"columns":[{"key":"c","label":"Title","width":80}],
                    "rows":[{"key":"r","cells":["Value"]}]})
                }
                "split" => {
                    n["data_nav"] = json!({"ratio":0.5,"title":"Panes"});
                    n["children"] = json!([{"name":format!("{id}L"),"kind":"layout"},
                        {"name":format!("{id}R"),"kind":"layout"}]);
                }
                "disclosure" => n["data_nav"] = json!({"open":true,"title":"Details"}),
                "input" => {
                    n["input"] = json!({"type":"slider","value":3,"step":1,"min":0,"max":10})
                }
                _ => {}
            }
            if let Some(fill) = fill {
                n["fill"] = json!(fill);
            }
            children.push(n);
        }
    }
    host.load(
        json!({"name":"Matte","kind":"form","w":775,"h":825,"fill":"#ee63ad","children":children}),
    );
    let unpack = |rgb: u32| [(rgb >> 16) as u8, (rgb >> 8) as u8, rgb as u8];
    let matte = [0xee, 0x63, 0xad];
    for (mode, palette) in [(LIGHT, &crate::theme::LIGHT), (DARK, &crate::theme::DARK)] {
        assert_eq!(host.set(mode), OK);
        let f = host.frame(775, 825);
        let sample = |row: usize, col: usize| f.rgb(col * 155 + 46, 20 + row * 100 + 80);
        // Same painter, explicit authored fill on an ordinary layout: use this
        // as the alpha-compositing oracle rather than guessing a blending space.
        let alpha = sample(6, 3);
        assert!(alpha != matte && alpha != [0x30, 0x70, 0xb0] && alpha != [0, 0, 0]);
        for (row, kind) in KINDS.iter().enumerate() {
            let defaults = if *kind == "rect" {
                unpack(palette.panel)
            } else {
                matte
            };
            assert_eq!(
                sample(row, 0),
                defaults,
                "omitted fill: {kind}, theme {mode}"
            );
            assert_eq!(
                sample(row, 1),
                [0, 0, 0],
                "opaque black: {kind}, theme {mode}"
            );
            assert_eq!(
                sample(row, 2),
                matte,
                "transparent black: {kind}, theme {mode}"
            );
            assert_eq!(
                sample(row, 3),
                alpha,
                "translucent brush: {kind}, theme {mode}"
            );
            assert_eq!(
                sample(row, 4),
                unpack(palette.field),
                "authored semantic brush: {kind}, theme {mode}"
            );
        }
    }
}

#[test]
fn theme_live_user_focus_hover_press_errors_undo_scroll_and_disabled_hit_tests() {
    let _lock = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let h = Host::new(Some(&mut events));
    assert_eq!(h.set(DARK), OK);
    let (w, hg) = (375, 205);
    h.load(json!({"name":"F","kind":"form","w":w,"h":hg,"children":[
        {"name":"Edit","kind":"edit","x":8,"y":8,"w":145,"h":38,"text":""},
        {"name":"Run","kind":"button","x":175,"y":8,"w":84,"h":38,"text":"Run"},
        {"name":"Off","kind":"button","x":275,"y":8,"w":90,"h":38,"text":"Disabled","enabled":false},
        {"name":"Viewport","kind":"scroll","x":8,"y":67,"w":145,"h":110,"children":[
          {"name":"Tail","kind":"rect","y":350,"w":25,"h":25}]},
        {"name":"Bad","kind":"edit","x":175,"y":66,"w":176,"h":40,"text":"same"},
        {"name":"Clean","kind":"edit","x":175,"y":127,"w":176,"h":40,"text":"same"}]}));
    assert_eq!(
        unsafe {
            rune_bridge_patch_edit(
                h.0,
                c"Bad".as_ptr(),
                c"{\"text\":\"same\",\"rev\":0,\"error\":\"Invalid input\"}".as_ptr(),
            )
        },
        OK
    );
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let client = scope.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let scrollkey = view::node_key(snap.stamp, "Viewport");
    let ws = WindowState::from_snapshot(client, snap, None);
    let mut spec =
        rune::AppSpec::without_init("Theme live contract", (w as f32, hg as f32), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(ws)
        .headless_runtime((w as f32, hg as f32), rune::Env::new(true, 1.));
    rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
    advance(&mut rt);
    rt.window_focus(true);
    rt.pointer_down(60., 27.);
    rt.pointer_up(60., 27.);
    advance(&mut rt);
    rt.ime(rune::Ime::Commit("abc".into()));
    advance(&mut rt);
    assert_eq!(h.observed_edit(c"Edit")["text"], "abc");
    assert!(rt.state.fields["Edit"].editor.focused);
    let history = rt.state.fields["Edit"].editor.history_len();
    assert!(history.0 > 0, "positive undo history required");
    rt.update_if(|_, tx| {
        tx.scroll_to_instant(scrollkey, 0., 72.);
        false
    });
    rt.pointer_move(365., 192.);
    advance(&mut rt);
    let offset = rt.state.viewport_offsets["Viewport"];
    assert!((offset[1] - 72.).abs() < 1.);
    let edited = h.observed_edit(c"Edit");
    let pending = events.borrow().len();
    let dark = live_frame(&mut rt, w, hg);
    let run = [177, 10, 80, 34];
    rt.pointer_move(220., 25.);
    advance(&mut rt);
    let dark_hover = live_frame(&mut rt, w, hg);
    assert!(
        dark.diff(&dark_hover, run) > 24,
        "enabled button hover must change actual pixels"
    );
    assert_eq!(h.set(LIGHT), OK);
    advance(&mut rt);
    let light_hover = live_frame(&mut rt, w, hg);
    assert!(
        dark_hover.diff(&light_hover, run) > 30,
        "live button kept Dark colors after switching"
    );
    assert!(
        rt.state.fields["Edit"].editor.focused,
        "changing theme dropped existing keyboard focus"
    );
    assert_eq!(rt.state.fields["Edit"].editor.history_len(), history);
    assert_eq!(rt.state.viewport_offsets.get("Viewport"), Some(&offset));
    assert_eq!(h.observed_edit(c"Edit"), edited);
    assert_eq!(h.observed_edit(c"Bad")["error"], "Invalid input");
    assert_eq!(
        events.borrow().len(),
        pending,
        "programmatic change echoed a user event"
    );
    // Error state remains visually distinct from an identical clean edit in each palette.
    for f in [&dark, &light_hover] {
        let differs = (178..348)
            .filter(|&x| f.rgb(x, 66) != f.rgb(x, 127))
            .count();
        assert!(
            differs > 20,
            "validated error border must remain visible, found {differs} pixels"
        );
    }
    // Genuine pointer down in the current theme: no fabricated hover/pressed JSON.
    rt.pointer_down(220., 25.);
    advance(&mut rt);
    let pressed = live_frame(&mut rt, w, hg);
    assert!(
        light_hover.diff(&pressed, run) > 24,
        "pressed feedback disappeared in Light"
    );
    rt.pointer_up(220., 25.);
    advance(&mut rt);
    assert_eq!(
        events
            .borrow()
            .iter()
            .filter(|(id, k, _)| id == "Run" && k == "press")
            .count(),
        1
    );
    let clicks = events.borrow().len();
    rt.pointer_move(320., 26.);
    rt.pointer_down(320., 26.);
    rt.pointer_up(320., 26.);
    advance(&mut rt);
    assert_eq!(
        events.borrow().len(),
        clicks,
        "disabled control dispatched after changing theme"
    );
}

#[test]
fn theme_live_portals_recolor_the_open_surface_without_closing_or_reopening_it() {
    let _lock = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut failures = Vec::new();
    for kind in ["tooltip", "context_menu", "popover", "modal", "toast"] {
        let mut events = Events::default();
        let host = Host::new(Some(&mut events));
        let mut overlay = json!({"kind":kind,"title":"Settings","body":"Helpful information"});
        if kind != "tooltip" {
            overlay["actions"] = json!([{"id":"done","label":"Done"}]);
        }
        if kind == "toast" {
            overlay["duration_ms"] = json!(0);
        }
        let (w, h) = (425, 275);
        host.load(json!({"name":"F","kind":"form","w":w,"h":h,"fill":"#7b8691","children":[
          {"name":"trigger","kind":"button","x":135,"y":110,"w":120,"h":35,"fill":"#5d6580","text_color":"#fdeab1","text":"Options","overlay":overlay}]}));
        assert_eq!(host.set(DARK), OK);
        let scope = unsafe { &*host.0 }.open_gui().unwrap();
        let client = scope.client();
        let snapshot = client.snapshot(None).unwrap().unwrap();
        let state = WindowState::from_snapshot(client, snapshot, None);
        let mut spec =
            rune::AppSpec::without_init("Theme portal contract", (w as f32, h as f32), view::view);
        spec.poll = Some(poll);
        let mut rt = spec
            .with_state(state)
            .headless_runtime((w as f32, h as f32), rune::Env::new(true, 1.));
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        advance(&mut rt);
        let dc = live_frame(&mut rt, w, h);
        let trigger = c"trigger".as_ptr();
        assert_eq!(
            unsafe { rune_bridge_set_overlay_open(host.0, trigger, 1) },
            OK
        );
        advance(&mut rt);
        let d = live_frame(&mut rt, w, h);
        let identity = |ws: &WindowState| {
            let slots = &ws.snapshot.overlays;
            (if kind == "toast" {
                slots.toast.as_ref()
            } else {
                slots.popup.as_ref()
            })
            .map(|o| (o.name.clone(), o.serial))
        };
        let open = identity(&rt.state).expect("portal must be open");
        let before = events.borrow().len();
        assert_eq!(host.set(LIGHT), OK);
        advance(&mut rt);
        let l = live_frame(&mut rt, w, h);
        assert_eq!(
            identity(&rt.state).as_ref(),
            Some(&open),
            "{kind} lost its session"
        );
        assert_eq!(
            events.borrow().len(),
            before,
            "{kind} sent a spurious open/close"
        );
        assert_eq!(
            unsafe { rune_bridge_set_overlay_open(host.0, trigger, 0) },
            OK
        );
        advance(&mut rt);
        let lc = live_frame(&mut rt, w, h);
        // Only pixels painted by the open portal in both modes count. The
        // trigger itself is excluded even if it acquires a focus ring.
        let mut seen = 0;
        let mut themed = 0;
        for y in 0..h as usize {
            for x in 0..w as usize {
                if (129..261).contains(&x) && (104..151).contains(&y) {
                    continue;
                }
                let a = d.rgb(x, y);
                let b = l.rgb(x, y);
                if a != dc.rgb(x, y) && b != lc.rgb(x, y) {
                    seen += 1;
                    if a.into_iter().zip(b).any(|(i, j)| i.abs_diff(j) > 10) {
                        themed += 1;
                    }
                }
            }
        }
        if seen <= 25 || themed <= 12 {
            failures.push((kind, seen, themed));
        }
    }
    assert!(
        failures.is_empty(),
        "portal (kind,painted,themed) failures: {failures:?}"
    );
}

#[test]
fn theme_system_observation_has_real_provenance_and_cannot_override_an_explicit_host() {
    // Exercise the same observation seam as a live Rune appearance update.
    // No OS preference is written and explicit hosts never share this state.
    use crate::theme::{Mode, ThemeState, WindowTheme};
    use std::sync::Arc;
    let shared = Arc::new(ThemeState::default());
    let view = WindowTheme::new(shared.clone());
    let check = |os: Option<bool>, requested: Mode, dark: bool, source: u32| {
        view.apply_native(os);
        let got = shared.info();
        assert_eq!(
            (got.requested, got.dark, got.source),
            (requested, dark, source)
        );
        assert_eq!(
            view.kit().dark,
            dark,
            "retained Kit did not follow effective appearance"
        );
    };
    check(None, Mode::System, true, 2);
    check(Some(false), Mode::System, false, 1);
    check(Some(true), Mode::System, true, 1);
    check(None, Mode::System, true, 2); // a lost preference must clear stale OS provenance
    shared.set(Mode::Light);
    check(Some(true), Mode::Light, false, 0);
    check(None, Mode::Light, false, 0);
    shared.set(Mode::Dark);
    check(Some(false), Mode::Dark, true, 0);
    shared.set(Mode::System);
    check(Some(false), Mode::System, false, 1);
}
