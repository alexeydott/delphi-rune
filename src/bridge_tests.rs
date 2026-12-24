// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use serde_json::{json, Value};
use std::cell::{Cell, RefCell};
use std::fs;
use std::ptr::{null, null_mut};
use std::thread;

const TREE: &str = r#"{"name":"form","kind":"form","w":160,"h":96,"children":[
    {"name":"Edit","kind":"edit","w":150,"h":26,"text":"Привет"},
    {"name":"save","kind":"button","w":60,"h":25,"y":30,"text":"Save"},
    {"name":"orders","kind":"list","y":60,"w":150,"h":32,"items":[{"key":"1","text":"first"},{"key":"2","text":"два","enabled":false}]},
    {"name":"hidden","kind":"layout","visible":false,"children":[{"name":"child","kind":"button"}]},
    {"name":"locked","kind":"layout","enabled":false,"children":[{"name":"lockedEdit","kind":"edit","text":"locked"}]}]}"#;

fn c(s: &str) -> CString {
    CString::new(s).unwrap()
}
struct Host(*mut RuneHost);
impl Host {
    fn new() -> Self {
        let h = rune_host_create(None, null_mut());
        assert!(!h.is_null());
        Self(h)
    }
    fn load(&self, tree: &str) -> Code {
        unsafe { rune_bridge_load_tree(self.0, c(tree).as_ptr()) }
    }
    fn patch(&self, name: &str, payload: &Value) -> Code {
        unsafe {
            rune_bridge_patch_edit(self.0, c(name).as_ptr(), c(&payload.to_string()).as_ptr())
        }
    }
    fn read(&self, name: &str) -> Value {
        let name = c(name);
        let mut size = 0;
        unsafe {
            assert_eq!(
                rune_bridge_get_edit(self.0, name.as_ptr(), null_mut(), 0, &mut size),
                OK
            );
            let mut out = vec![0i8; size as usize];
            assert_eq!(
                rune_bridge_get_edit(self.0, name.as_ptr(), out.as_mut_ptr(), size, &mut size),
                OK
            );
            serde_json::from_slice(CStr::from_ptr(out.as_ptr()).to_bytes()).unwrap()
        }
    }
}
impl Drop for Host {
    fn drop(&mut self) {
        assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
    }
}

#[test]
fn picture_and_value_patches_are_transactional_and_do_not_reload_drafts() {
    let h = Host::new();
    let tree = r#"{"name":"F","kind":"form","children":[{"name":"I","kind":"image"},{"name":"C","kind":"checkbox"},{"name":"P","kind":"progress"},{"name":"E","kind":"edit","text":"draft"}]}"#;
    assert_eq!(h.load(tree), OK);
    let png = include_bytes!("../examples/pascal/RuneGuiDemo/assets/alpine.png");
    let (i, p, b) = (c("I"), c("P"), c("C"));
    unsafe {
        assert_eq!(
            rune_bridge_set_image_png(h.0, i.as_ptr(), png.as_ptr(), png.len()),
            OK
        );
        let area = || {
            host_ref(h.0)
                .unwrap()
                .run(|s| Ok(s.tree.as_ref().unwrap().image_area()))
                .unwrap()
        };
        assert_eq!(area(), 480 * 250);
        assert_eq!(
            rune_bridge_set_image_png(h.0, i.as_ptr(), png.as_ptr(), 12),
            INVALID_SCHEMA
        );
        assert_eq!(
            rune_bridge_set_image_png(h.0, p.as_ptr(), png.as_ptr(), png.len()),
            UNKNOWN_CONTROL
        );
        assert_eq!(area(), 480 * 250);
        assert_eq!(rune_bridge_set_value(h.0, b.as_ptr(), 0.25), OUT_OF_RANGE);
        assert_eq!(rune_bridge_set_value(h.0, p.as_ptr(), 0.25), OK);
        assert_eq!(
            rune_bridge_set_value(h.0, p.as_ptr(), f32::NAN),
            OUT_OF_RANGE
        );
        assert_eq!(
            host_ref(h.0)
                .unwrap()
                .run(|s| Ok(s.node("P", false)?.value))
                .unwrap(),
            0.25
        );
        assert_eq!(h.read("E")["text"], "draft");
        assert_eq!(
            rune_bridge_set_image_png(h.0, i.as_ptr(), std::ptr::null(), 0),
            OK
        );
        assert_eq!(area(), 0);
    }
}
#[test]
fn atlas_snapshot_enforces_a_shared_decoded_pixel_budget() {
    let mut bytes = Vec::new();
    {
        let mut e = png::Encoder::new(&mut bytes, 2048, 1024);
        e.set_depth(png::BitDepth::One);
        e.set_color(png::ColorType::Grayscale);
        e.write_header()
            .unwrap()
            .write_image_data(&vec![0; 2048 * 1024 / 8])
            .unwrap();
    }
    let hex = bytes.iter().map(|b| format!("{b:02x}")).collect::<String>();
    let h = Host::new();
    let nodes = |n: usize| {
        (0..n)
            .map(|k| json!({"kind":"image","name":format!("i{k}"),"image_png_hex":hex}))
            .collect::<Vec<_>>()
    };
    let snapshot = |n| json!({"name":"F","kind":"form","children":nodes(n)}).to_string();
    assert_eq!(h.load(&snapshot(4)), OK);
    assert_eq!(h.load(&snapshot(5)), OUT_OF_RANGE);
    unsafe {
        let host = host_ref(h.0).unwrap();
        assert_eq!(
            host.run(|s| Ok(s.tree.as_ref().unwrap().image_area()))
                .unwrap(),
            crate::image::MAX_TREE_PIXELS
        );
        assert_eq!(
            rune_bridge_set_image_png(h.0, c("i0").as_ptr(), bytes.as_ptr(), bytes.len()),
            OK
        );
    }
}
#[test]
fn edit_roundtrip_revision_unicode_caret_and_error_and_noop_corrections() {
    let h = Host::new();
    assert_eq!(h.load(TREE), OK);
    assert_eq!(
        h.read("Edit"),
        json!({"rev":0,"text":"Привет","caret":6,"error":null})
    );
    unsafe {
        // No callback does not roll back a local operation.
        assert_eq!(
            rune_bridge_edit_input(h.0, c("Edit").as_ptr(), c("А🌍Б").as_ptr(), 88),
            NO_CALLBACK
        );
    }
    assert_eq!(
        h.read("Edit"),
        json!({"rev":1,"text":"А🌍Б","caret":3,"error":null})
    );
    assert_eq!(
        h.patch("Edit", &json!({"rev":0,"text":"stale","error":"ignored"})),
        STALE
    );
    assert_eq!(
        h.patch(
            "Edit",
            &json!({"rev":17,"text":"А🌍Б","caret":1,"error":"note"})
        ),
        OK
    );
    assert_eq!(
        h.read("Edit"),
        json!({"rev":17,"text":"А🌍Б","caret":1,"error":"note"})
    );
    assert_eq!(h.patch("Edit", &json!({"rev":16,"text":"old"})), STALE);
    assert_eq!(
        h.patch("Edit", &json!({"rev":1,"force":true,"text":"Я"})),
        OK
    );
    assert_eq!(
        h.read("Edit"),
        json!({"rev":18,"text":"Я","caret":1,"error":null})
    );
    assert_eq!(
        h.patch("Edit", &json!({"rev":u64::MAX,"text":"overflow"})),
        OUT_OF_RANGE
    );
    unsafe {
        assert_eq!(
            rune_bridge_push_text(h.0, c("Edit").as_ptr(), c("ok").as_ptr()),
            OK
        );
    }
    assert_eq!(h.read("Edit")["rev"], 19);
    assert_eq!(h.load(TREE), OK);
    assert_eq!(h.read("Edit")["rev"], 0);
    assert_eq!(h.read("Edit")["text"], "Привет");
}

#[test]
fn errors_are_synchronous_and_bad_replacement_preserves_tree() {
    let h = Host::new();
    assert_eq!(
        h.patch("Edit", &json!({"rev":1,"text":"x"})),
        UNKNOWN_CONTROL
    );
    assert_eq!(h.load(TREE), OK);
    assert_eq!(
        h.patch("orders", &json!({"rev":1,"text":"x"})),
        UNKNOWN_CONTROL
    );
    for tree in [
        r#"{"name":"a","kind":"layout","children":[{"name":"A","kind":"label"}]}"#,
        r#"{"name":"a","kind":"list","items":[{"key":"dup","text":"a"},{"key":"dup","text":"b"}]}"#,
        r#"{"name":"a","kind":"list","selected_index":0,"items":[]}"#,
        r#"{"name":"a","kind":"edit","w":-9}"#,
        r#"{"name":"a","kind":"edit","x":1e300}"#,
        r#"{"name":"a","kind":"edit","x":1e30}"#,
        r#"{"name":"a","kind":"edit","font_size":0}"#,
        r#"{"name":"a","kind":"edit","font_size":257}"#,
        r#"{"name":"a","kind":"unknown"}"#,
        r#"{"name":"\u0000","kind":"edit"}"#,
        "not json",
    ] {
        assert_eq!(h.load(tree), INVALID_SCHEMA, "{tree}");
    }
    assert_eq!(h.read("Edit")["text"], "Привет");
    unsafe {
        let invalid = [255u8, 0];
        assert_eq!(
            rune_bridge_load_tree(h.0, invalid.as_ptr().cast()),
            BAD_UTF8
        );
        assert_eq!(rune_bridge_load_tree(h.0, null()), BAD_ARGUMENT);
        assert_eq!(
            rune_bridge_load_tree(null_mut(), c(TREE).as_ptr()),
            BAD_ARGUMENT
        );
        assert_eq!(rune_bridge_press(h.0, c("child").as_ptr()), UNKNOWN_CONTROL);
        assert_eq!(
            rune_bridge_edit_input(h.0, c("lockedEdit").as_ptr(), c("no").as_ptr(), 0),
            UNKNOWN_CONTROL
        );
        assert_eq!(
            rune_bridge_patch_list_items(
                h.0,
                c("orders").as_ptr(),
                c(r#"[{"key":"","text":"bad"}]"#).as_ptr()
            ),
            INVALID_SCHEMA
        );
        assert_eq!(
            rune_bridge_select_item(h.0, c("orders").as_ptr(), 0),
            NO_CALLBACK
        );
        assert_eq!(
            rune_bridge_select_item(h.0, c("orders").as_ptr(), 1),
            UNKNOWN_CONTROL
        );
        assert_eq!(
            rune_bridge_select_item(h.0, c("orders").as_ptr(), 2),
            OUT_OF_RANGE
        );
        assert_eq!(
            rune_bridge_patch_list_items(h.0, c("orders").as_ptr(), c("[]").as_ptr()),
            OK
        );
        assert_eq!(
            rune_bridge_select_item(h.0, c("orders").as_ptr(), 0),
            OUT_OF_RANGE
        );
    }
}

#[test]
fn edit_output_query_does_not_overrun_short_buffer() {
    let h = Host::new();
    assert_eq!(h.load(TREE), OK);
    let mut size = 0;
    let mut storage = [0x3c_i8; 3];
    unsafe {
        assert_eq!(
            rune_bridge_get_edit(h.0, c("Edit").as_ptr(), storage.as_mut_ptr(), 3, &mut size),
            BUFFER_SHORT
        );
        assert!(size > 3);
        assert_eq!(storage, [0x3c; 3]);
        assert_eq!(
            rune_bridge_get_edit(h.0, c("Edit").as_ptr(), null_mut(), 3, &mut size),
            BAD_ARGUMENT
        );
        assert_eq!(
            rune_bridge_get_edit(h.0, c("Edit").as_ptr(), null_mut(), 0, null_mut()),
            BAD_ARGUMENT
        );
        assert_eq!(
            rune_bridge_get_edit(h.0, c("missing").as_ptr(), null_mut(), 0, &mut size),
            UNKNOWN_CONTROL
        );
        assert_eq!(size, 0);
    }
}

struct CallbackContext {
    host: Cell<*mut RuneHost>,
    events: RefCell<Vec<(String, String, Value, thread::ThreadId)>>,
    reply_code: Cell<Option<Code>>,
}
extern "C" fn callback(
    data: *mut c_void,
    name: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // All pointers are supplied by the bridge and only retained as owned copies.
    let ctx = unsafe { &*(data as *const CallbackContext) };
    let name = unsafe { CStr::from_ptr(name) }
        .to_string_lossy()
        .into_owned();
    let kind = unsafe { CStr::from_ptr(kind) }
        .to_string_lossy()
        .into_owned();
    let body = serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes())
        .unwrap_or(Value::Null);
    if kind == "change" {
        let patch = json!({"rev":body["rev"],"text":"reply","caret":2});
        ctx.reply_code.set(Some(unsafe {
            rune_bridge_patch_edit(
                ctx.host.get(),
                c(&name).as_ptr(),
                c(&patch.to_string()).as_ptr(),
            )
        }));
    }
    ctx.events
        .borrow_mut()
        .push((name, kind, body, thread::current().id()));
}

#[test]
fn real_callbacks_use_caller_thread_can_reenter_and_never_echo_remote_patch() {
    let mut ctx = CallbackContext {
        host: Cell::new(null_mut()),
        events: Default::default(),
        reply_code: Cell::new(None),
    };
    let h = Host(rune_host_create(
        Some(callback),
        (&mut ctx as *mut CallbackContext).cast(),
    ));
    ctx.host.set(h.0);
    assert_eq!(h.load(TREE), OK);
    unsafe {
        assert_eq!(rune_bridge_press(h.0, c("save").as_ptr()), OK);
        assert_eq!(
            rune_bridge_edit_input(h.0, c("Edit").as_ptr(), c("A🌍Б").as_ptr(), 2),
            OK
        );
        assert_eq!(
            rune_bridge_patch_list_items(
                h.0,
                c("orders").as_ptr(),
                c(r#"[{"key":"☀","text":"新"},{"key":"2","text":"x","selected":true}]"#).as_ptr()
            ),
            OK
        );
        assert_eq!(rune_bridge_select_item(h.0, c("orders").as_ptr(), 0), OK);
    }
    assert_eq!(ctx.reply_code.get(), Some(OK));
    assert_eq!(
        h.read("Edit"),
        json!({"rev":1,"text":"reply","caret":2,"error":null})
    );
    let e = ctx.events.borrow();
    assert_eq!(e.len(), 3);
    assert!(e.iter().all(|i| i.3 == thread::current().id()));
    assert_eq!(
        (&e[0].0, &e[0].1, &e[0].2),
        (&"save".to_string(), &"press".to_string(), &json!({}))
    );
    assert_eq!(e[1].2, json!({"rev":1,"text":"A🌍Б","caret":2}));
    assert_eq!(e[2].2, json!({"index":0,"key":"☀","text":"新"}));
}

#[test]
fn concurrent_callers_apply_every_update_and_close_after_join() {
    let h = Host::new();
    let children = (0..4)
        .map(|i| json!({"kind":"edit","name":format!("field{i}")}))
        .collect::<Vec<_>>();
    assert_eq!(
        h.load(&json!({"kind":"form","name":"root","children":children}).to_string()),
        OK
    );
    let addr = h.0 as usize;
    thread::scope(|scope| {
        for i in 0..4 {
            scope.spawn(move || {
                let name = c(&format!("field{i}"));
                for j in 0..32 {
                    let data = c(&format!("{i}:{j}"));
                    assert_eq!(
                        unsafe {
                            rune_bridge_edit_input(
                                addr as *mut RuneHost,
                                name.as_ptr(),
                                data.as_ptr(),
                                3,
                            )
                        },
                        NO_CALLBACK
                    );
                }
            });
        }
    });
    for i in 0..4 {
        let edit = h.read(&format!("field{i}"));
        assert_eq!(edit["rev"], 32);
        assert_eq!(edit["text"], format!("{i}:31"));
    }
}

#[test]
fn immediate_render_uses_new_tree_and_patches_and_rejects_bad_dimensions() {
    let h = Host::new();
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("проверка.png");
    let path_c = c(path.to_str().unwrap());
    let render = |w, hg| unsafe { rune_bridge_render_headless_png(h.0, w, hg, path_c.as_ptr()) };
    assert_eq!(render(200, 100), UNKNOWN_CONTROL);
    assert_eq!(h.load(TREE), OK);
    for (w, hg) in [(0, 1), (u32::MAX, u32::MAX), (8192, 8192)] {
        assert_eq!(render(w, hg), OUT_OF_RANGE);
    }
    assert_eq!(render(160, 96), OK);
    let a = fs::read(&path).unwrap();
    assert_eq!(&a[..8], b"\x89PNG\r\n\x1a\n");
    assert_eq!(u32::from_be_bytes(a[16..20].try_into().unwrap()), 160);
    assert_eq!(h.patch("Edit", &json!({"rev":1,"text":"NEW TEXT"})), OK);
    assert_eq!(render(160, 96), OK);
    let b = fs::read(&path).unwrap();
    assert_ne!(a, b);
    unsafe {
        assert_eq!(
            rune_bridge_patch_list_items(h.0, c("orders").as_ptr(), c("[]").as_ptr()),
            OK
        );
    }
    assert_eq!(render(160, 96), OK);
    let d = fs::read(&path).unwrap();
    assert_ne!(b, d);
    let invalid = path.join("missing.png");
    assert_eq!(
        unsafe {
            rune_bridge_render_headless_png(h.0, 32, 32, c(invalid.to_str().unwrap()).as_ptr())
        },
        IO_ERROR
    );
}

#[test]
fn enabled_patch_does_not_reload_edit_history_and_controls_effective_availability() {
    let h = Host::new();
    assert_eq!(h.load(TREE), OK);
    assert_eq!(
        h.patch("Edit", &json!({"rev":17,"text":"working draft"})),
        OK
    );
    let form = c("form");
    let edit = c("Edit");
    unsafe {
        assert_eq!(rune_bridge_set_enabled(h.0, form.as_ptr(), 2), BAD_ARGUMENT);
        assert_eq!(
            rune_bridge_set_enabled(h.0, c("missing").as_ptr(), 0),
            UNKNOWN_CONTROL
        );
        assert_eq!(rune_bridge_set_enabled(h.0, form.as_ptr(), 0), OK);
        assert_eq!(
            rune_bridge_edit_input(h.0, edit.as_ptr(), c("discard").as_ptr(), 0),
            UNKNOWN_CONTROL
        );
        assert_eq!(rune_bridge_press(h.0, c("save").as_ptr()), UNKNOWN_CONTROL);
        assert_eq!(rune_bridge_set_enabled(h.0, form.as_ptr(), 1), OK);
        assert_eq!(
            rune_bridge_edit_input(h.0, edit.as_ptr(), c("accepted").as_ptr(), 3),
            NO_CALLBACK
        );
    }
    assert_eq!(
        h.read("Edit"),
        json!({"rev":18,"text":"accepted","caret":3,"error":null})
    );
}

#[test]
fn visibility_dense_batch_remains_atomic_and_bounded() {
    let h = Host::new();
    let names: Vec<_> = (0..512).map(|i| format!("B{i}")).collect();
    let children: Vec<_> = names.iter().map(|name| json!({"kind":"button","name":name})).collect();
    assert_eq!(h.load(&json!({"name":"Root","kind":"form","children":children}).to_string()), OK);
    let press = |name| unsafe { rune_bridge_press(h.0, c(name).as_ptr()) };
    let patch = |payload: &[serde_json::Value]| unsafe {
        rune_bridge_patch_visibility(h.0, c(&serde_json::to_string(payload).unwrap()).as_ptr())
    };
    let mut batch: Vec<_> = names.iter().map(|name| json!({"name":name,"visible":false})).collect();
    batch.push(json!({"name":"Missing","visible":false}));
    assert_eq!(patch(&batch), UNKNOWN_CONTROL);
    assert_eq!(press("B0"), NO_CALLBACK);
    assert_eq!(press("B511"), NO_CALLBACK);
    batch.pop();
    batch.push(json!({"name":"B0","visible":true}));
    assert_eq!(patch(&batch), INVALID_SCHEMA);
    batch.pop();
    assert_eq!(patch(&batch), OK);
    assert_eq!(press("B0"), UNKNOWN_CONTROL);
    assert_eq!(press("B511"), UNKNOWN_CONTROL);
    assert_eq!(patch(&batch), OK);
    let at_limit: Vec<_> = (0..32_768).map(|i| json!({"name":format!("N{i}"),"visible":true})).collect();
    assert_eq!(patch(&at_limit), UNKNOWN_CONTROL); // parsed and checked, not refused by the old limit
    let mut over = at_limit;
    over.push(json!({"name":"OneTooMany","visible":true}));
    assert_eq!(patch(&over), OUT_OF_RANGE);
    assert_eq!(press("B0"), UNKNOWN_CONTROL);
}

#[test]
fn visibility_exact_capacity_updates_every_target_including_ancestor() {
    let h = Host::new();
    let names: Vec<_> = (0..32_767).map(|i| format!("B{i}")).collect();
    let children: Vec<_> = names.iter().map(|name| json!({"kind":"button","name":name})).collect();
    assert_eq!(h.load(&json!({"name":"Root","kind":"form","children":children}).to_string()), OK);
    let mut batch: Vec<_> = names.iter().rev().map(|name| json!({"name":name,"visible":false})).collect();
    batch.push(json!({"name":"Root","visible":false}));
    let patch = |payload: &[serde_json::Value]| unsafe {
        rune_bridge_patch_visibility(h.0, c(&serde_json::to_string(payload).unwrap()).as_ptr())
    };
    assert_eq!(patch(&batch), OK);
    let press = |name| unsafe { rune_bridge_press(h.0, c(name).as_ptr()) };
    // Show only the root; each child's own visibility was independently patched.
    assert_eq!(patch(&[json!({"name":"Root","visible":true})]), OK);
    assert_eq!(press("B0"), UNKNOWN_CONTROL);
    assert_eq!(press("B32766"), UNKNOWN_CONTROL);
    assert_eq!(patch(&[json!({"name":"B32766","visible":true})]), OK);
    assert_eq!(press("B32766"), NO_CALLBACK);
}

#[test]
fn visibility_patch_switches_pages_without_resetting_edits() {
    let h = Host::new();
    let tree = json!({"kind":"form","name":"Root","w":80,"h":60,"children":[
        {"kind":"layout","name":"Atlas","w":80,"h":60,"children":[
            {"kind":"button","name":"Save","w":20,"h":10},
            {"kind":"edit","name":"Title","y":20,"w":70,"h":16}
        ]},
        {"kind":"layout","name":"Gallery","visible":false,"w":80,"h":60,"children":[
            {"kind":"button","name":"Sample","w":20,"h":10},
            {"kind":"edit","name":"Scratch","y":20,"w":70,"h":16}
        ]},
    ]});
    assert_eq!(h.load(&tree.to_string()), OK);
    assert_eq!(
        h.patch("Title", &json!({"rev":5,"text":"working draft","caret":7})),
        OK
    );
    let press = |name| unsafe { rune_bridge_press(h.0, c(name).as_ptr()) };
    let patch = |payload: serde_json::Value| unsafe {
        rune_bridge_patch_visibility(h.0, c(&payload.to_string()).as_ptr())
    };
    assert_eq!(press("Save"), NO_CALLBACK);
    assert_eq!(press("Sample"), UNKNOWN_CONTROL);
    // The first valid target must not change when a later target isn't found.
    assert_eq!(
        patch(json!([{"name":"Atlas","visible":false},{"name":"missing","visible":true}])),
        UNKNOWN_CONTROL
    );
    assert_eq!(press("Save"), NO_CALLBACK);
    assert_eq!(
        patch(json!([{"name":"Atlas","visible":false},{"name":"Atlas","visible":true}])),
        INVALID_SCHEMA
    );
    assert_eq!(press("Save"), NO_CALLBACK);
    assert_eq!(
        patch(json!([{"name":"Atlas","visible":false},{"name":"Gallery","visible":true}])),
        OK
    );
    assert_eq!(press("Save"), UNKNOWN_CONTROL);
    assert_eq!(press("Sample"), NO_CALLBACK);
    assert_eq!(
        h.read("Title"),
        json!({"rev":5,"text":"working draft","caret":7,"error":null})
    );
    assert_eq!(
        h.patch("Scratch", &json!({"rev":2,"text":"independent"})),
        OK
    );
    assert_eq!(
        patch(json!([{"name":"Gallery","visible":false},{"name":"Atlas","visible":true}])),
        OK
    );
    assert_eq!(press("Save"), NO_CALLBACK);
    assert_eq!(press("Sample"), UNKNOWN_CONTROL);
    assert_eq!(h.read("Scratch")["text"], "independent");
    assert_eq!(h.read("Title")["text"], "working draft");
    assert_eq!(
        patch(json!([{"name":"Atlas","visible":"true"}])),
        INVALID_SCHEMA
    );
    assert_eq!(
        patch(json!(vec![json!({"name":"Atlas","visible":true}); 257])),
        INVALID_SCHEMA
    );
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn window_preflight_rejects_bad_inputs_without_starting_native_loop() {
    let h = Host::new();
    let title = c("Rune Window");
    let invalid = [255u8, 0];
    unsafe {
        assert_eq!(
            rune_bridge_run_window(h.0, title.as_ptr(), 900, 600),
            UNKNOWN_CONTROL
        );
        assert_eq!(
            rune_bridge_run_window(h.0, invalid.as_ptr().cast(), 900, 600),
            BAD_UTF8
        );
        assert_eq!(
            rune_bridge_run_window(h.0, c("  ").as_ptr(), 900, 600),
            BAD_ARGUMENT
        );
        assert_eq!(
            rune_bridge_run_window(h.0, title.as_ptr(), 0, 600),
            OUT_OF_RANGE
        );
        assert_eq!(
            rune_bridge_run_window(h.0, title.as_ptr(), 8192, 8192),
            OUT_OF_RANGE
        );
        assert_eq!(
            rune_bridge_run_window(h.0, c(&"a".repeat(4097)).as_ptr(), 900, 600),
            OUT_OF_RANGE
        );
    }
}

#[cfg(any(windows, target_os = "linux"))]
extern "C" fn ui_test_callback(
    data: *mut c_void,
    name: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // A native handler may call back into the bridge. Accidentally starting a second
    // window or destroying its host must not deadlock or free the active host.
    let ctx = unsafe { &*(data as *const CallbackContext) };
    let title = c("Must not open");
    let reentered = unsafe { rune_bridge_run_window(ctx.host.get(), title.as_ptr(), 640, 420) };
    if reentered != HOST_ERROR {
        ctx.reply_code.set(Some(reentered));
        return;
    }
    let status = unsafe { rune_host_destroy(ctx.host.get()) };
    if status != BUSY {
        ctx.reply_code.set(Some(status));
        return;
    }
    callback(data, name, kind, payload);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn gui_endpoint_guards_stale_drafts_and_rows_and_expires_at_close() {
    use std::sync::{mpsc, Arc};
    use std::time::Duration;
    let _window_test = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());

    let mut ctx = CallbackContext {
        host: Cell::new(null_mut()),
        events: Default::default(),
        reply_code: Cell::new(None),
    };
    let h = Host(rune_host_create(
        Some(ui_test_callback),
        (&mut ctx as *mut CallbackContext).cast(),
    ));
    ctx.host.set(h.0);
    assert_eq!(h.load(TREE), OK);
    let host = unsafe { &*h.0 };
    let scope = host.open_gui().unwrap();
    // Exactly one native session owns the callback and waker.
    assert!(matches!(host.open_gui(), Err(HOST_ERROR)));
    let client = scope.client();
    let first = client.snapshot(None).unwrap().unwrap();
    let token = first.tree.children[0].edit_token();
    assert!(client.snapshot(Some(first.stamp)).unwrap().is_none());

    let (wake_send, wake_recv) = mpsc::channel();
    client
        .set_waker(Arc::new(move || {
            let _ = wake_send.send(());
        }))
        .unwrap();
    wake_recv.recv_timeout(Duration::from_secs(2)).unwrap();

    // A correction can retain the public edit revision; a stale frame still may
    // not overwrite it. No notification is sent for the rejected GUI event.
    assert_eq!(
        h.patch("Edit", &json!({"rev":0,"text":"remote winner","caret":3})),
        OK
    );
    wake_recv.recv_timeout(Duration::from_secs(2)).unwrap();
    assert_eq!(
        client.edit_input(first.stamp, "Edit", token, "stale".into(), 2),
        Err(STALE)
    );
    assert!(ctx.events.borrow().is_empty());
    let corrected = client.snapshot(Some(first.stamp)).unwrap().unwrap();
    assert_eq!(corrected.tree.children[0].display_text(), "remote winner");
    assert_eq!(corrected.tree.children[0].edit_state().unwrap().rev, 0);

    // Label/button captions may be updated without making the draft token stale.
    assert_eq!(
        unsafe { rune_bridge_push_text(h.0, c("save").as_ptr(), c("Renamed").as_ptr()) },
        OK
    );
    assert_eq!(
        client.edit_input(
            corrected.stamp,
            "Edit",
            corrected.tree.children[0].edit_token(),
            "A🌍Б".into(),
            2
        ),
        Ok(())
    );
    assert_eq!(ctx.reply_code.get(), Some(OK)); // callback re-entered same-rev patch
    assert_eq!(h.read("Edit")["text"], "reply");
    assert_eq!(client.press(first.stamp, "save"), Ok(()));
    assert_eq!(client.press(first.stamp, "hidden"), Err(UNKNOWN_CONTROL));

    assert_eq!(
        unsafe {
            rune_bridge_patch_list_items(
                h.0,
                c("orders").as_ptr(),
                c(r#"[{"key":"2","text":"second"},{"key":"1","text":"first"}]"#).as_ptr(),
            )
        },
        OK
    );
    assert_eq!(client.select(first.stamp, "orders", 0, "1"), Err(STALE));
    assert_eq!(client.select(first.stamp, "orders", 1, "1"), Ok(()));

    // Reloading the same IDs and revision values still creates a different epoch.
    assert_eq!(h.load(TREE), OK);
    assert_eq!(client.press(first.stamp, "save"), Err(STALE));
    let reloaded = client.snapshot(Some(first.stamp)).unwrap().unwrap();
    assert_ne!(first.stamp.epoch, reloaded.stamp.epoch);
    assert_eq!(client.press(reloaded.stamp, "save"), Ok(()));

    {
        let events = ctx.events.borrow();
        assert_eq!(
            events.iter().map(|e| e.1.as_str()).collect::<Vec<_>>(),
            ["change", "press", "select", "press"]
        );
        assert!(events.iter().all(|e| e.3 == thread::current().id()));
        assert_eq!(events[0].2, json!({"rev":1,"text":"A🌍Б","caret":2}));
        assert_eq!(events[2].2["key"], "1");
    }
    // Returning from the window retires all renderer references, including ones
    // that still remember an old tree. It doesn't destroy the original host.
    drop(scope);
    assert!(matches!(client.snapshot(None), Err(HOST_ERROR)));
    assert_eq!(h.read("Edit")["text"], "Привет");
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn edit_patch_context_reset_is_opt_in_and_revision_checked() {
    let h = Host::new();
    assert_eq!(h.load(TREE), OK);
    let host = unsafe { &*h.0 };
    let token = || {
        host.run(|s| Ok(s.node("Edit", false)?.edit_history_token()))
            .unwrap()
    };
    let initial = token();
    assert_eq!(h.patch("Edit", &json!({"rev":1,"text":"Привет"})), OK);
    assert_eq!(token(), initial);
    assert_eq!(
        h.patch("Edit", &json!({"rev":0,"text":"Привет","reset_undo":true})),
        STALE
    );
    assert_eq!(token(), initial);
    assert_eq!(
        h.patch("Edit", &json!({"rev":1,"text":"Привет","reset_undo":true})),
        OK
    );
    assert_ne!(token(), initial);
    assert_eq!(
        h.read("Edit"),
        json!({"rev":1,"text":"Привет","caret":6,"error":null})
    );
}

include!("input_contract_tests.rs");


#[cfg(any(windows, target_os = "linux"))]
#[test]
fn checkbox_caption_patch_preserves_value_and_ignores_duplicate_assignment() {
    use std::sync::atomic::{AtomicUsize, Ordering};
    extern "C" fn counted(ctx: *mut c_void, _: *const c_char, _: *const c_char, _: *const c_char) {
        unsafe { &*ctx.cast::<AtomicUsize>() }.fetch_add(1, Ordering::Relaxed);
    }
    let _serial = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let events = AtomicUsize::new(0);
    let h = Host(rune_host_create(Some(counted), (&events as *const AtomicUsize).cast_mut().cast()));
    assert!(!h.0.is_null());
    assert_eq!(h.load(r#"{"name":"F","kind":"form","children":[{"name":"C","kind":"checkbox","text":"Before","value":1},{"name":"P","kind":"progress","value":0.5}]}"#), OK);
    let scope = unsafe { host_ref(h.0).unwrap().open_gui().unwrap() };
    let client = scope.client();
    let before = client.snapshot(None).unwrap().unwrap().stamp;
    let label = c("Checked \u{2713}");
    let push = |name: &CStr| unsafe { rune_bridge_push_text(h.0, name.as_ptr(), label.as_ptr()) };
    assert_eq!(push(c"C"), OK);
    let updated = client.snapshot(Some(before)).unwrap().unwrap();
    assert_eq!(updated.tree.children[0].display_text(), "Checked \u{2713}");
    assert_eq!(updated.tree.children[0].value, 1.0);
    assert_eq!(updated.stamp.geometry_revision, before.geometry_revision);
    assert_eq!(push(c"C"), OK);
    assert_eq!(push(c"P"), UNKNOWN_CONTROL);
    assert!(client.snapshot(Some(updated.stamp)).unwrap().is_none());
    assert_eq!(events.load(Ordering::Relaxed), 0);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn idempotent_property_patches_do_not_dirty_the_native_snapshot() {
    let _serial = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    assert_eq!(
        h.load(r#"{"name":"F","kind":"form","children":[{"name":"B","kind":"button","text":"Apply"},{"name":"P","kind":"progress","value":0.5}]}"#),
        OK
    );
    let scope = unsafe { host_ref(h.0).unwrap().open_gui().unwrap() };
    let client = scope.client();
    let before = client.snapshot(None).unwrap().unwrap().stamp;
    unsafe {
        assert_eq!(rune_bridge_set_enabled(h.0, c"B".as_ptr(), 1), OK);
        assert_eq!(rune_bridge_set_value(h.0, c"P".as_ptr(), 0.5), OK);
        assert_eq!(rune_bridge_push_text(h.0, c"B".as_ptr(), c"Apply".as_ptr()), OK);
        let same = c(r#"[{"name":"B","visible":true}]"#);
        assert_eq!(rune_bridge_patch_visibility(h.0, same.as_ptr()), OK);
        // A no-op target does not bypass complete validation of the batch.
        let invalid = c(r#"[{"name":"B","visible":true},{"name":"missing","visible":false}]"#);
        assert_eq!(rune_bridge_patch_visibility(h.0, invalid.as_ptr()), UNKNOWN_CONTROL);
    }
    assert!(client.snapshot(Some(before)).unwrap().is_none());
    unsafe {
        assert_eq!(rune_bridge_set_enabled(h.0, c"B".as_ptr(), 0), OK);
        assert_eq!(rune_bridge_set_value(h.0, c"P".as_ptr(), 0.6), OK);
        let change = c(r#"[{"name":"B","visible":false}]"#);
        assert_eq!(rune_bridge_patch_visibility(h.0, change.as_ptr()), OK);
    }
    let snapshot = client.snapshot(Some(before)).unwrap().unwrap();
    assert_ne!(snapshot.stamp.geometry_revision, before.geometry_revision);
    assert!(!snapshot.tree.children[0].visible);
    assert!(!snapshot.tree.children[0].enabled);
    assert_eq!(snapshot.tree.children[1].value, 0.6);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn terminal_worker_panic_wakes_idle_window_after_queue_closes() {
    use std::sync::{mpsc, Arc};
    use std::time::Duration;
    let _serial = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    assert_eq!(h.load(TREE), OK);
    let host = unsafe { host_ref(h.0).unwrap() };
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let (wake_send, wake_recv) = mpsc::channel();
    client.set_waker(Arc::new(move || { let _ = wake_send.send(()); })).unwrap();
    // Discard the normal initial wake; this failure does not change a stamp.
    wake_recv.recv_timeout(Duration::from_secs(2)).unwrap();
    assert_eq!(host.run::<()>(|_| panic!("test-only host job failed")), Err(HOST_ERROR));
    wake_recv.recv_timeout(Duration::from_secs(2)).unwrap();
    assert!(matches!(client.snapshot(None), Err(HOST_ERROR)));
    unsafe {
        // Even a well-formed no-op can no longer be accepted by this host.
        assert_eq!(rune_bridge_patch_visibility(h.0, c"[]".as_ptr()), HOST_ERROR);
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn checked_and_unchecked_window_launch_share_argument_and_state_errors() {
    let h = Host::new(); // No tree: each test terminates before native window creation.
    extern "C" fn keep_open(_: *mut c_void) -> i32 { 0 }
    for (title, width, height, expected) in [
        (null(), 640, 420, BAD_ARGUMENT),
        (c"   ".as_ptr(), 640, 420, BAD_ARGUMENT),
        (c"Window".as_ptr(), 0, 420, OUT_OF_RANGE),
        (c"Window".as_ptr(), 640, 420, UNKNOWN_CONTROL),
    ] {
        unsafe {
            assert_eq!(rune_bridge_run_window(h.0, title, width, height), expected);
            assert_eq!(
                rune_bridge_run_window_checked(h.0, title, width, height, Some(keep_open), null_mut()),
                expected,
            );
        }
    }
}

#[test]
fn callback_context_guard_remains_active_during_nested_dispatch() {
    assert!(!crate::host::in_callback());
    crate::host::with_callback(|| {
        assert!(crate::host::in_callback());
        crate::host::with_callback(|| assert!(crate::host::in_callback()));
        assert!(crate::host::in_callback());
    });
    assert!(!crate::host::in_callback());
}

#[path = "fill_tests.rs"]
mod rectangle_fill;

#[path = "layout_patch_tests.rs"]
mod stable_layout_batch;
