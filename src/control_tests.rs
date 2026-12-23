// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exercise the public C entry points plus the real FIFO called by native Kit handlers.
use crate::controls::{Gesture, OpenReason};
use crate::*;
use serde_json::{json, Value};
use std::ffi::{CStr, CString};
use std::ptr;
use std::sync::{
    atomic::{AtomicPtr, Ordering},
    Mutex,
};
fn c(s: impl AsRef<str>) -> CString {
    CString::new(s.as_ref()).unwrap()
}
fn widget(id: &str, s: Value) -> Value {
    json!({"kind":"widget","name":id,"widget":s})
}
fn form(children: Vec<Value>) -> Value {
    json!({"kind":"form","name":"Root","w":660,"h":400,"children":children})
}
struct Host(*mut RuneHost);
impl Host {
    fn new() -> Self {
        Self(rune_host_create(None, ptr::null_mut()))
    }
    fn load(&self, tree: &Value) -> Code {
        unsafe { rune_bridge_load_tree(self.0, c(tree.to_string()).as_ptr()) }
    }
    fn state(&self, id: &str) -> Value {
        read(self.0, id)
    }
    fn patch(&self, id: &str, v: Value) -> Code {
        let state = self.state(id);
        send(
            self.0,
            id,
            json!({"generation":state["generation"],"revision":state["revision"],"set":v}),
        )
    }
}
impl Drop for Host {
    fn drop(&mut self) {
        assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
    }
}
fn read(root: *mut RuneHost, id: &str) -> Value {
    let id = c(id);
    let mut n = 0;
    assert_eq!(
        unsafe { rune_bridge_control_get_v1(root, id.as_ptr(), ptr::null_mut(), 0, &mut n) },
        OK
    );
    let mut b = vec![0u8; n as usize];
    assert_eq!(
        unsafe { rune_bridge_control_get_v1(root, id.as_ptr(), b.as_mut_ptr().cast(), n, &mut n) },
        OK
    );
    assert_eq!(b.pop(), Some(0));
    serde_json::from_slice(&b).unwrap()
}
fn send(root: *mut RuneHost, id: &str, patch: Value) -> Code {
    unsafe { rune_bridge_control_patch_v1(root, c(id).as_ptr(), c(patch.to_string()).as_ptr()) }
}

#[test]
fn exact_public_schema_defaults_constraints_and_buffer_contract() {
    const BADGE_LABEL: &str = "\u{0413}\u{043e}\u{0442}\u{043e}\u{0432}\u{043e}";
    let h = Host::new();
    let specs = vec![
        json!({"type":"link","label":"A","href":"app:help"}),
        json!({"type":"badge","label":BADGE_LABEL}),
        json!({"type":"divider"}),
        json!({"type":"card","title":"A"}),
        json!({"type":"accordion","label":"A","sections":[]}),
        json!({"type":"segmented","label":"A","options":[]}),
        json!({"type":"spinner","label":"A"}),
        json!({"type":"loader","label":"A"}),
        json!({"type":"skeleton"}),
        json!({"type":"progress_circle","label":"A","value":0.0}),
        json!({"type":"date_range","label":"A","start":"2000-02-29","end":"2000-02-29"}),
        json!({"type":"time","label":"A","value":"00:00:00"}),
        json!({"type":"date_time","label":"A","value":"9999-12-31T23:59:59"}),
        json!({"type":"hover_card","label":"A","title":"B"}),
        json!({"type":"drawer","label":"A","title":"B"}),
        json!({"type":"sheet","label":"A","title":"B"}),
    ];
    assert_eq!(
        h.load(&form(
            specs
                .iter()
                .map(|s| widget(s["type"].as_str().unwrap(), s.clone()))
                .collect()
        )),
        OK
    );
    for s in &specs {
        let id = s["type"].as_str().unwrap();
        let m = h.state(id);
        assert_eq!(m["id"], id);
        assert_eq!(m["version"], 1);
        assert_eq!(m["revision"], 1);
        assert_eq!(m["widget"]["type"], id);
        assert_eq!(h.patch(id, json!({})), OK);
        assert_eq!(h.state(id), m);
    }
    assert_eq!(h.state("badge")["widget"]["label"], BADGE_LABEL);
    assert_eq!(h.state("badge")["widget"]["tone"], "neutral");
    assert_eq!(h.state("drawer")["widget"]["edge"], "left");
    assert_eq!(h.state("time")["widget"]["min"], Value::Null);
    let mut required = 999;
    let mut tiny = [0x55u8; 4];
    assert_eq!(
        unsafe {
            rune_bridge_control_get_v1(
                h.0,
                c"badge".as_ptr(),
                tiny.as_mut_ptr().cast(),
                4,
                &mut required,
            )
        },
        BUFFER_SHORT
    );
    assert_eq!(tiny, [0x55; 4]);
    assert!(required > 4);
    assert_eq!(
        unsafe {
            rune_bridge_control_get_v1(h.0, c"Root".as_ptr(), ptr::null_mut(), 0, &mut required)
        },
        UNKNOWN_CONTROL
    );
    assert_eq!(required, 0);
    for (id, p) in [
        ("date_range", json!({"start":"1900-02-29"})),
        ("date_range", json!({"start":null})),
        ("date_range", json!({"end":"2000-02-28"})),
        ("date_range", json!({"min":"2001-01-01"})),
        ("time", json!({"value":"24:00:00"})),
        ("time", json!({"value":"1:00"})),
        ("date_time", json!({"value":"2024-01-01T10:10:10Z"})),
        ("date_time", json!({"value":"2024-01-01T10:10:60"})),
        ("progress_circle", json!({"value":1.00000000001f64})),
        ("skeleton", json!({"circle":true,"lines":2})),
        ("badge", json!({"label":"should roll back","tone":"blue"})),
        ("badge", json!({"type":"link"})),
        ("badge", json!({"unknown":true})),
    ] {
        let old = h.state(id);
        assert_eq!(h.patch(id, p), INVALID_SCHEMA, "{id}");
        assert_eq!(h.state(id), old);
    }
    assert_eq!(
        send(h.0, "badge", json!({"set":{"label":"A"}})),
        INVALID_SCHEMA
    );
    for raw in [
        r#"{"generation":1,"revision":1,"set":{"label":"A","label":"B"}}"#,
        r#"{"generation":1,"revision":1,"set":{"options":[{"label":"A","key":"1","key":"2"}]}}"#,
    ] {
        assert_eq!(
            unsafe { rune_bridge_control_patch_v1(h.0, c"badge".as_ptr(), c(raw).as_ptr()) },
            INVALID_SCHEMA
        );
    }
    let old = h.state("badge");
    assert_eq!(h.patch("badge", json!({"label":"B"})), OK);
    assert_eq!(
        send(
            h.0,
            "badge",
            json!({"generation":old["generation"],"revision":old["revision"],"set":{"label":"A"}})
        ),
        STALE
    );
    let hover = |child| {
        let mut n = widget(
            "popup",
            json!({"type":"hover_card","label":"A","title":"Info"}),
        );
        n["children"] = json!([child]);
        n
    };
    for wrong in [
        json!({"name":"bad","kind":"layout","widget":null}),
        json!({"name":"bad","kind":"widget"}),
        json!({"name":"bad","kind":"button","widget":{"type":"divider"}}),
        widget("bad", json!({"type":"badge","label":"ok","typo":1})),
        hover(json!({"kind":"layout","name":"wrap","children":[{"kind":"button","name":"bad"}]})),
        hover(json!({"kind":"label","name":"bad","track_pointer":true})),
    ] {
        assert_eq!(h.load(&form(vec![wrong])), INVALID_SCHEMA);
        assert_eq!(h.state("badge")["widget"]["label"], "B");
    }
}
#[cfg(any(windows, target_os = "linux"))]
#[test]
fn fifo_modal_sessions_reentrant_hide_and_actual_accordion_branches() {
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    let mut accordion = widget(
        "sections",
        json!({"type":"accordion","label":"Parts","multiple":true,"sections":[{"key":"a","label":"Same","child":"aBody","expanded":true},{"key":"b","label":"Same","child":"bBody"},{"key":"c","label":"Still drawn","child":"cBody","expanded":true,"enabled":false}]}),
    );
    let link = |id: &str| widget(id, json!({"type":"link","label":"Open","href":"app:help"}));
    accordion["children"] = json!([link("aBody"), link("bBody"), link("cBody")]);
    let mut panel = widget(
        "panel",
        json!({"type":"drawer","label":"Open","title":"Data"}),
    );
    panel["children"] = json!([link("inside")]);
    let second = widget(
        "second",
        json!({"type":"sheet","label":"Open","title":"Other"}),
    );
    let dialog =
        json!({"name":"dlg","kind":"button","overlay":{"kind":"modal","title":"Confirmation"}});
    assert_eq!(h.load(&form(vec![accordion, panel, second, dialog])), OK);
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let stamp = || gui.snapshot(None).unwrap().unwrap().stamp;
    let s0 = stamp();
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.0, c"dlg".as_ptr(), 0) },
        OK
    );
    assert_eq!(gui.control_gesture(s0, "aBody", 1, Gesture::Press), Ok(1)); // unrelated changes must not cancel a real draft
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.0, c"dlg".as_ptr(), 1) },
        OK
    );
    assert_eq!(gui.control_gesture(s0, "aBody", 1, Gesture::Press), Ok(1));
    for id in ["bBody", "cBody", "inside"] {
        assert_eq!(gui.control_gesture(s0, id, 1, Gesture::Press), Err(STALE));
    }
    let s = gui.snapshot(None).unwrap().unwrap();
    let a = &s.tree.children[0];
    assert_eq!(a.presented_indices().collect::<Vec<_>>(), [0, 2]);
    assert_eq!(a.interactive_indices().collect::<Vec<_>>(), [0]);
    assert_eq!(
        gui.control_gesture(
            s0,
            "sections",
            1,
            Gesture::Toggle {
                key: "b".into(),
                expanded: true
            }
        ),
        Ok(2)
    );
    assert_eq!(
        gui.control_gesture(stamp(), "bBody", 1, Gesture::Press),
        Ok(1)
    );
    assert_eq!(
        gui.control_gesture(
            stamp(),
            "panel",
            1,
            Gesture::Open {
                open: true,
                reason: OpenReason::Trigger
            }
        ),
        Ok(2)
    );
    let open = stamp();
    assert_eq!(
        gui.control_gesture(open, "inside", 1, Gesture::Press),
        Ok(1)
    );
    assert_eq!(
        gui.control_gesture(open, "aBody", 1, Gesture::Press),
        Err(STALE)
    );
    assert_eq!(h.patch("second", json!({"open":true})), STALE);
    assert_eq!(h.state("second")["revision"], 1);
    assert_eq!(
        gui.control_gesture(
            open,
            "panel",
            2,
            Gesture::Open {
                open: false,
                reason: OpenReason::Close
            }
        ),
        Ok(3)
    );
    assert_eq!(h.patch("panel", json!({"open":true})), OK);
    assert_eq!(
        gui.control_gesture(open, "inside", 1, Gesture::Press),
        Err(STALE)
    );
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.0, c"panel".as_ptr(), 0) },
        OK
    );
    assert_eq!(h.state("panel")["widget"]["open"], false);
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.0, c"panel".as_ptr(), 1) },
        OK
    );
    assert_eq!(h.state("panel")["widget"]["open"], false);
    assert_eq!(h.patch("panel", json!({"open":true})), OK);
    assert_eq!(
        unsafe { rune_bridge_set_overlay_open(h.0, c"dlg".as_ptr(), 1) },
        OK
    );
    assert_eq!(h.state("panel")["widget"]["open"], false);
    assert_eq!(h.patch("second", json!({"open":true})), STALE);
    assert_eq!(
        unsafe { rune_bridge_set_overlay_open(h.0, c"dlg".as_ptr(), 0) },
        OK
    );
    assert_eq!(h.patch("second", json!({"open":true})), OK);
}
#[cfg(any(windows, target_os = "linux"))]
#[test]
fn actual_callback_reads_committed_revision_and_reentrant_owner_patch_is_quiet() {
    #[derive(Default)]
    struct Sink {
        host: AtomicPtr<RuneHost>,
        seen: Mutex<Vec<Value>>,
    }
    extern "C" fn callback(
        p: *mut c_void,
        name: *const c_char,
        kind: *const c_char,
        raw: *const c_char,
    ) {
        let s = unsafe { &*p.cast::<Sink>() };
        let id = unsafe { CStr::from_ptr(name) }.to_str().unwrap();
        let kind = unsafe { CStr::from_ptr(kind) }.to_str().unwrap();
        let data: Value =
            serde_json::from_slice(unsafe { CStr::from_ptr(raw) }.to_bytes()).unwrap();
        let host = s.host.load(Ordering::SeqCst);
        let snap = read(host, id);
        let code = send(
            host,
            id,
            json!({"generation":snap["generation"],"revision":snap["revision"],"set":{"label":"Reentrant"}}),
        );
        s.seen
            .lock()
            .unwrap()
            .push(json!({"kind":kind,"payload":data,"committed":snap,"writer":code}));
    }
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let sink = Sink::default();
    let h = Host(rune_host_create(
        Some(callback),
        (&sink as *const Sink).cast_mut().cast(),
    ));
    sink.host.store(h.0, Ordering::SeqCst);
    assert_eq!(
        h.load(&form(vec![widget(
            "R",
            json!({"type":"date_range","label":"Dates"})
        )])),
        OK
    );
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let stamp = gui.snapshot(None).unwrap().unwrap().stamp;
    let range = || Gesture::Range {
        start: Some("2024-03-01".into()),
        end: Some("2024-02-29".into()),
    };
    assert_eq!(gui.control_gesture(stamp, "R", 1, range()), Ok(2));
    let seen = sink.seen.lock().unwrap().clone();
    assert_eq!(seen.len(), 1);
    let ev = &seen[0];
    assert_eq!(ev["kind"], "control_change");
    assert_eq!(ev["payload"]["start"], "2024-02-29");
    assert_eq!(ev["payload"]["end"], "2024-03-01");
    assert_eq!(ev["payload"]["revision"], ev["committed"]["revision"]);
    assert_eq!(ev["writer"], OK);
    assert_eq!(h.state("R")["revision"], 3);
    assert_eq!(gui.control_gesture(stamp, "R", 2, range()), Err(STALE));
    assert_eq!(gui.control_gesture(stamp, "R", 3, range()), Ok(3));
    assert_eq!(sink.seen.lock().unwrap().len(), 1);
    assert_eq!(h.patch("R", json!({"start":null,"end":null})), OK);
    assert_eq!(sink.seen.lock().unwrap().len(), 1);
    let other = form(vec![widget("R", json!({"type":"time","label":"Time"}))]);
    assert_eq!(h.load(&other), OK);
    assert_eq!(gui.control_gesture(stamp, "R", 1, range()), Err(STALE));
    assert_eq!(h.state("R")["revision"], 1);
}

#[test]
fn materialized_segment_navigation_reuses_the_validated_option_catalog() {
    use crate::controls::{Control, Spec};
    let options = (0..4096)
        .map(|i| json!({"key":i.to_string(),"label":"Same caption"}))
        .collect::<Vec<_>>();
    let old: Control =
        serde_json::from_value(json!({"type":"segmented","label":"Choices","options":options}))
            .unwrap();
    old.validate(&[]).unwrap();
    let (Some(next), _, event) = old
        .gesture(Gesture::Select { key: "4095".into() }, &[])
        .unwrap()
        .unwrap()
    else {
        panic!("expected a changed state")
    };
    let (
        Spec::Segmented { options: a, .. },
        Spec::Segmented {
            options: b,
            selected,
            ..
        },
    ) = (old.spec.as_ref(), next.spec.as_ref())
    else {
        unreachable!()
    };
    assert!(std::sync::Arc::ptr_eq(a, b));
    assert_eq!(selected.as_deref(), Some("4095"));
    assert_eq!(event["key"], "4095");
    assert!(next
        .gesture(Gesture::Select { key: "4095".into() }, &[])
        .unwrap()
        .is_none());
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn legacy_press_after_edit_reentry_accepts_only_continuously_eligible_origin() {
    struct Sink {
        host: AtomicPtr<RuneHost>,
        events: Mutex<Vec<(String, String)>>,
        errors: Mutex<Vec<Code>>,
    }
    extern "C" fn callback(
        p: *mut c_void,
        id: *const c_char,
        kind: *const c_char,
        payload: *const c_char,
    ) {
        let s = unsafe { &*p.cast::<Sink>() };
        let id = unsafe { CStr::from_ptr(id) }.to_string_lossy().into_owned();
        let kind = unsafe { CStr::from_ptr(kind) }
            .to_string_lossy()
            .into_owned();
        s.events.lock().unwrap().push((id, kind.clone()));
        if kind == "change" {
            let raw = unsafe { CStr::from_ptr(payload) }.to_bytes();
            let text = serde_json::from_slice::<Value>(raw)
                .ok()
                .and_then(|v| v.get("text").and_then(Value::as_str).map(str::to_owned));
            let id = if text.as_deref() == Some("retire original button") {
                c"Save"
            } else {
                c"Neighbour"
            };
            for enabled in [0, 1] {
                let code = unsafe {
                    rune_bridge_set_enabled(s.host.load(Ordering::SeqCst), id.as_ptr(), enabled)
                };
                if code != OK {
                    s.errors.lock().unwrap().push(code);
                }
            }
        }
    }
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let sink = Sink {
        host: AtomicPtr::default(),
        events: Mutex::default(),
        errors: Mutex::default(),
    };
    let h = Host(rune_host_create(
        Some(callback),
        (&sink as *const Sink).cast_mut().cast(),
    ));
    sink.host.store(h.0, Ordering::SeqCst);
    assert_eq!(
        h.load(&form(vec![
            widget("Status", json!({"type":"badge","label":"Ready"})),
            json!({"name":"Memo","kind":"edit"}),
            json!({"name":"Save","kind":"button"}),
            json!({"name":"Neighbour","kind":"button"})
        ])),
        OK
    );
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let before = gui.snapshot(None).unwrap().unwrap().stamp;
    // WindowState::press calls flush_edits() before forwarding the *captured*
    // stamp. Delphi may legitimately refresh unrelated state during that change.
    assert_eq!(
        gui.edit_input(before, "Memo", 0, "change another button".into(), 0),
        Ok(())
    );
    assert_eq!(
        gui.press(before, "Save"),
        Ok(()),
        "unrelated reentrant edit must not swallow Save"
    );
    let before = gui.snapshot(None).unwrap().unwrap().stamp;
    assert_eq!(
        gui.edit_input(before, "Memo", 1, "retire original button".into(), 0),
        Ok(())
    );
    assert_eq!(
        gui.press(before, "Save"),
        Err(STALE),
        "a re-enabled origin is a new interaction"
    );
    assert!(sink.errors.lock().unwrap().is_empty());
    assert_eq!(
        *sink.events.lock().unwrap(),
        [
            ("Memo".into(), "change".into()),
            ("Save".into(), "press".into()),
            ("Memo".into(), "change".into())
        ]
    );
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn legacy_background_tooltip_is_retired_by_a_typed_modal_without_hiding_nested_hints() {
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    let tip = |name: &str| json!({"kind":"button","name":name,"text":"Info","overlay":{"kind":"tooltip","body":"Authored hint"}});
    let mut panel = widget(
        "Panel",
        json!({"type":"drawer","label":"Open","title":"Items"}),
    );
    panel["children"] = json!([tip("Inside")]);
    assert_eq!(h.load(&form(vec![tip("Outside"), panel])), OK);
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let active = || {
        gui.snapshot(None)
            .unwrap()
            .unwrap()
            .overlays
            .popup
            .map(|p| p.name)
    };
    let show = |id: &str| unsafe { rune_bridge_set_overlay_open(h.0, c(id).as_ptr(), 1) };
    assert_eq!(show("Outside"), OK);
    assert_eq!(active().as_deref(), Some("Outside"));
    assert_eq!(h.patch("Panel", json!({"open":true})), OK);
    assert_eq!(
        active(),
        None,
        "background tooltip is still scheduled for painting above the typed modal"
    );
    assert_eq!(show("Outside"), OK);
    assert_eq!(
        active(),
        None,
        "a new passive request cannot cover a foreground drawer"
    );
    assert_eq!(show("Inside"), OK);
    assert_eq!(active().as_deref(), Some("Inside"));
    assert_eq!(h.patch("Panel", json!({"open":false})), OK);
    assert_eq!(active(), None);
}

#[test]
fn receipt_generations_survive_host_replacement_for_ordinary_and_rich_controls() {
    let scene = |doc: &str| form(vec![
        widget("Status", json!({"type":"badge","label":doc})),
        widget("Body", json!({"type":"code_editor","label":"Editor","text":doc})),
    ]);
    let receipts = |h: &Host| [h.state("Status"), h.state("Body")];
    let write = |h: &Host, versions: &[Value; 2], word: &str, expected: Code| {
        for (i, (name, field)) in [("Status", "label"), ("Body", "text")].into_iter().enumerate() {
            assert_eq!(send(h.0, name, json!({
                "generation":versions[i]["generation"], "revision":versions[i]["revision"],
                "set":{(field):word}
            })), expected, "{name}");
        }
    };
    let a = Host::new();
    let b = Host::new();
    assert_eq!(a.load(&scene("A")), OK);
    let saved = receipts(&a);
    assert_eq!(b.load(&scene("B")), OK);
    let b_before = receipts(&b);
    assert_eq!(saved[0]["revision"], b_before[0]["revision"]);
    assert_eq!(saved[1]["revision"], b_before[1]["revision"]);
    write(&b, &saved, "from A", STALE);
    assert_eq!(receipts(&b), b_before);
    drop(a); // Close: the next controller load creates a new native worker.
    let next = Host::new();
    assert_eq!(next.load(&scene("C")), OK);
    let fresh = receipts(&next);
    assert_eq!(fresh[0]["generation"], fresh[1]["generation"], "one generation for the tree");
    for i in 0..2 {
        assert!(fresh[i]["generation"].as_u64() > b_before[i]["generation"].as_u64());
        assert_eq!(fresh[i]["revision"], saved[i]["revision"]);
    }
    write(&next, &saved, "late A", STALE);
    assert_eq!(receipts(&next), fresh);
    // A rejected replacement must not retire an already returned current token.
    assert_eq!(next.load(&form(vec![widget("bad", json!({"type":"not_a_widget"}))])), INVALID_SCHEMA);
    assert_eq!(receipts(&next), fresh);
    write(&next, &fresh, "C saved", OK);
    assert_eq!(next.state("Status")["widget"]["label"], "C saved");
    assert_eq!(next.state("Body")["widget"]["text"], "C saved");
    assert_eq!(receipts(&b), b_before);
}
