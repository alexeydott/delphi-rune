// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Production Rune presenters, polled host FIFO and public owner patch API; no OS actions.
use super::{poll, theme_contract_tests::live_frame, view, WindowState};
use crate::host::WINDOW_TEST_LOCK;
use crate::*;
use rune::{Key, KeyEvent, Runtime};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr, CString};
pub(super) type Events = RefCell<Vec<(String, String, Value)>>;
pub(super) type Rt = Runtime<WindowState>;
extern "C" fn record(
    user: *mut c_void,
    id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // All four arguments live until this synchronous callback returns.
    unsafe {
        let events = &*user.cast::<Events>();
        events.borrow_mut().push((
            CStr::from_ptr(id).to_string_lossy().into(),
            CStr::from_ptr(kind).to_string_lossy().into(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()).unwrap_or_default(),
        ));
    }
}
pub(super) fn node(name: &str, w: f32, h: f32, spec: Value) -> Value {
    json!({"kind":"widget","name":name,"w":w,"h":h,"widget":spec})
}
pub(super) fn at(mut n: Value, x: f32, y: f32) -> Value {
    n["x"] = x.into();
    n["y"] = y.into();
    n
}
pub(super) fn form(children: Vec<Value>) -> Value {
    json!({"kind":"form","name":"Root","w":500,"h":320,"children":children})
}
pub(super) fn with(tree: Value, f: impl FnOnce(&mut Rt, &RuneHost, &Events)) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut ev = Events::default();
    let host = RuneHost::start(Some(record), (&mut ev as *mut Events).cast()).unwrap();
    let mut n: UiNode = serde_json::from_value(tree).unwrap();
    n.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(n);
        Ok(())
    })
    .unwrap();
    host.set_theme(crate::theme::Mode::Dark);
    let sc = host.open_gui().unwrap();
    let c = sc.client();
    let snap = c.snapshot(None).unwrap().unwrap();
    let mut app = rune::AppSpec::without_init("Widget contract", (500., 320.), view::view);
    app.poll = Some(poll);
    let mut rt = app
        .with_state(WindowState::from_snapshot(c, snap, None))
        .headless_runtime((500., 320.), rune::Env::new(true, 1.));
    frames(&mut rt);
    f(&mut rt, &host, &ev);
}
pub(super) fn frames(rt: &mut Rt) {
    for _ in 0..5 {
        rt.frame(0.055);
    }
}
pub(super) fn key(rt: &mut Rt, k: Key) {
    rt.key(KeyEvent {
        key: k,
        mods: Default::default(),
    });
    frames(rt);
}
fn rect(rt: &Rt, role: &str, label: &str) -> Option<[f32; 4]> {
    rt.elements()
        .into_iter()
        .find(|e| !e.exiting && e.role == role && e.label.as_deref() == Some(label))
        .map(|e| e.rect)
}
fn click(rt: &mut Rt, role: &str, label: &str) {
    let [x, y, w, h] = rect(rt, role, label).unwrap_or_else(|| {
        panic!(
            "missing {role} {label:?}: {:?}",
            rt.elements()
                .iter()
                .filter(|e| e.label.is_some())
                .map(|e| (e.role, &e.label))
                .collect::<Vec<_>>()
        )
    });
    let (x, y) = (x + w / 2., y + h / 2.);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
pub(super) fn model<'a>(tree: &'a UiNode, name: &str) -> Option<&'a UiNode> {
    if tree.name == name {
        Some(tree)
    } else {
        tree.children.iter().find_map(|n| model(n, name))
    }
}
pub(super) fn patch(rt: &mut Rt, host: &RuneHost, name: &str, set: Value) {
    let revision = model(&rt.state.snapshot.tree, name)
        .unwrap()
        .widget
        .as_ref()
        .unwrap()
        .revision;
    let patch = CString::new(
        json!({"generation":rt.state.snapshot.stamp.epoch,"revision":revision,"set":set})
            .to_string(),
    )
    .unwrap();
    assert_eq!(
        unsafe {
            rune_bridge_control_patch_v1(
                host as *const _ as *mut _,
                CString::new(name).unwrap().as_ptr(),
                patch.as_ptr(),
            )
        },
        OK
    );
    frames(rt);
}
pub(super) fn points(ev: &Events, id: &str) -> Vec<Value> {
    ev.borrow()
        .iter()
        .filter(|(who, k, _)| who == id && matches!(&**k, "control_action" | "control_change"))
        .map(|x| x.2.clone())
        .collect()
}

#[test]
fn link_and_stable_segments_route_genuine_keyboard_pointer_and_no_owner_echo() {
    let link = node(
        "Link",
        195.,
        30.,
        json!({"type":"link","label":"Open owner","href":"owner:only"}),
    );
    let opts = json!([{"key":"a/x","label":"First"},{"key":"skip","label":"Disabled","enabled":false},{"key":"h","label":"Hidden","visible":false},{"key":"b/y","label":"Second"}]);
    let seg = node(
        "Mode",
        360.,
        42.,
        json!({"type":"segmented","label":"View mode","selected":"a/x","options":opts}),
    );
    with(
        form(vec![
            at(link, 8., 8.),
            at(seg, 8., 55.),
            json!({"kind":"edit","name":"Draft","text":"clean","x":10,"y":110,"w":150,"h":36}),
        ]),
        |rt, host, ev| {
            assert!(rect(rt, "radiogroup", "View mode").is_some());
            assert!(rect(rt, "radio", "Hidden").is_none());
            click(rt, "link", "Open owner");
            key(rt, Key::Enter);
            let events = points(ev, "Link");
            assert_eq!(events.len(), 2);
            assert!(events.iter().all(|v| v["href"] == "owner:only"
                && v["action"] == "activate"
                && v["phase"] == "commit"));
            click(rt, "radio", "First");
            assert!(
                points(ev, "Mode").is_empty(),
                "clicking the current option is not a change"
            );
            key(rt, Key::Right);
            let v = points(ev, "Mode");
            assert_eq!(v.len(), 1);
            assert_eq!(v[0]["key"], "b/y");
            click(rt, "radio", "Disabled");
            assert_eq!(points(ev, "Mode").len(), 1);
            let addr = super::basic::Address::for_test(rt, "Mode");
            patch(
                rt,
                host,
                "Mode",
                json!({"options":[{"key":"b/y","label":"Second"},{"key":"a/x","label":"First"}]}),
            );
            assert_eq!(points(ev, "Mode").len(), 1);
            // A retained callback from the previous options may neither pick an
            // item nor prematurely publish another control's unpolled draft.
            rt.update(|s, _| {
                s.fields.get_mut("Draft").unwrap().editor.insert("pending");
                addr.send(s, crate::controls::Gesture::Select { key: "a/x".into() });
                assert!(!ev.borrow().iter().any(|(id, _, _)| id == "Draft"));
                s.fields.get_mut("Draft").unwrap().restore();
            });
            assert_eq!(
                points(ev, "Mode").len(),
                1,
                "a late pre-reorder row may not overwrite its owner"
            );
            click(rt, "radio", "First");
            assert_eq!(points(ev, "Mode")[1]["key"], "a/x");
            assert_eq!(
                model(&rt.state.snapshot.tree, "Mode")
                    .unwrap()
                    .widget
                    .as_ref()
                    .unwrap()
                    .revision,
                4
            );
        },
    )
}

#[test]
fn card_and_accordion_mount_actual_content_with_single_or_multiple_owner_selection() {
    let mut card = node(
        "Card",
        260.,
        120.,
        json!({"type":"card","title":"Status card","description":"Pending work","accent":"#d55738"}),
    );
    card["children"] = json!([{"name":"CardAction","kind":"button","text":"Card child","x":14,"y":66,"w":110,"h":32}]);
    let mut acc = node(
        "Details",
        245.,
        270.,
        json!({"type":"accordion","label":"Details","sections":[{"key":"one/x","label":"First section","child":"One","expanded":true},{"key":"two","label":"Other section","child":"Two"},{"key":"hidden","label":"Absent","child":"Three","visible":false}]}),
    );
    let body =
        |name: &str, label: &str| json!({"name":name,"kind":"button","text":label,"w":175,"h":34});
    acc["children"] = json!([
        body("One", "Child one"),
        body("Two", "Child two"),
        body("Three", "Child hidden")
    ]);
    with(
        form(vec![at(card, 4., 8.), at(acc, 250., 8.)]),
        |rt, host, ev| {
            let [x, y, _, _] = rect(rt, "button", "Card child").unwrap();
            assert!((x - 18.).abs() < 1. && (y - 74.).abs() < 1.);
            click(rt, "button", "Card child");
            assert!(ev
                .borrow()
                .iter()
                .any(|(id, k, _)| id == "CardAction" && k == "press"));
            assert!(
                rect(rt, "button", "Child one").is_some()
                    && rect(rt, "button", "Child two").is_none()
            );
            assert!(rect(rt, "button", "Absent").is_none());
            click(rt, "button", "Other section");
            let v = points(ev, "Details");
            assert_eq!(v.len(), 1);
            assert_eq!(v[0]["key"], "two");
            assert_eq!(v[0]["expanded"], true);
            assert!(
                rect(rt, "button", "Child one").is_none()
                    && rect(rt, "button", "Child two").is_some()
            );
            key(rt, Key::Home);
            key(rt, Key::Enter);
            assert_eq!(points(ev, "Details")[1]["key"], "one/x");
            patch(rt, host, "Details", json!({"multiple":true}));
            click(rt, "button", "Other section");
            assert!(
                rect(rt, "button", "Child one").is_some()
                    && rect(rt, "button", "Child two").is_some()
            );
            assert_eq!(points(ev, "Details").len(), 3);
        },
    )
}

#[test]
fn decorative_and_feedback_roles_paint_with_kit_and_follow_live_palette() {
    let badge = node(
        "Badge",
        150.,
        28.,
        json!({"type":"badge","label":"Verified","tone":"success"}),
    );
    let rule = node("Rule", 140., 8., json!({"type":"divider"}));
    let progress = node(
        "Ring",
        70.,
        70.,
        json!({"type":"progress_circle","label":"Ready","value":0.65}),
    );
    with(
        form(vec![
            at(badge, 16., 8.),
            at(rule, 16., 45.),
            at(progress, 20., 75.),
        ]),
        |rt, host, ev| {
            assert!(rect(rt, "status", "Verified").is_some());
            let bar = rt
                .elements()
                .into_iter()
                .find(|e| e.role == "separator")
                .unwrap();
            assert!(bar.rect[2] > 100. && bar.rect[3] > 0. && bar.rect[3] < 4.);
            assert!(rect(rt, "progressbar", "Ready").is_some());
            assert!(rt
                .elements()
                .iter()
                .filter(|e| matches!(e.role, "progressbar" | "status" | "separator"))
                .all(|e| !e.focusable));
            let dark = live_frame(rt, 500, 320);
            host.set_theme(crate::theme::Mode::Light);
            frames(rt);
            let light = live_frame(rt, 500, 320);
            assert!(dark.diff(&light, [16, 8, 90, 25]) > 120);
            assert!(dark.diff(&light, [20, 75, 70, 70]) > 120);
            let tree = rt.state.snapshot.tree.clone();
            let real = super::preview_widgets_themed(&tree, 500, 320, false)
                .expect("same Kit presenter in PNG");
            // The common preview is the uncompressed RGBA source of the public
            // PNG. Compare the actual circular arc (not just the container's matte).
            assert_eq!(real.len(), 500 * 320 * 4);
            let mut ink_pixels = 0usize;
            let matte = light.rgb(10, 70);
            for y in 75..145 {
                for x in 20..90 {
                    let i = (500 * y + x) * 4;
                    let pixel = light.rgb(x, y);
                    ink_pixels += usize::from(pixel != matte);
                    assert_eq!(
                        &real[i..i + 3],
                        pixel.as_slice(),
                        "live/PNG ring at {x},{y}"
                    );
                }
            }
            assert!(ink_pixels > 100, "the ring must actually have ink");
            patch(rt, host, "Ring", json!({"value":0.92}));
            let changed = live_frame(rt, 500, 320);
            assert!(changed.diff(&light, [20, 75, 70, 70]) >= 12);
            assert!(
                ev.borrow().is_empty(),
                "render, theme and owner feedback are silent"
            );
        },
    )
}

fn motion_deadline(rt: &Rt) -> bool {
    rt.animating()
        || rt
            .next_wake()
            .is_some_and(|dt| dt.as_secs_f64() <= 1.0 / 25.0)
}
fn idle(rt: &mut Rt) {
    rt.pointer_move(470., 305.);
    for _ in 0..20 {
        rt.frame(0.1);
    }
}

#[test]
fn each_native_feedback_loop_wakes_only_when_mounted_running_and_motion_allowed() {
    for kind in ["spinner", "loader", "skeleton"] {
        let spec = if kind == "skeleton" {
            json!({"type":kind,"lines":3})
        } else {
            json!({"type":kind,"label":"Loading"})
        };
        let child = node("Indicator", 72., 56., spec);
        let mut sec = node(
            "Section",
            240.,
            170.,
            json!({"type":"accordion","label":"Task","sections":[{"key":"busy","label":"Watch","child":"Indicator","expanded":true}]}),
        );
        sec["children"] = json!([child]);
        with(form(vec![sec]), |rt, host, ev| {
            idle(rt);
            assert!(motion_deadline(rt), "{kind} visible and running");
            // This is the runtime visibility switch the platform host supplies,
            // not an assumption that unchanged pixels imply an idle scheduler.
            rt.set_live_visible(false);
            idle(rt);
            assert!(
                !motion_deadline(rt),
                "{kind} non-presented window must idle"
            );
            rt.set_live_visible(true);
            // Rune's native host follows its OS uncover with settle_reveal:
            // a window that stopped drawing needs one real recomposition.
            rt.core_mut().settle_reveal();
            idle(rt);
            assert!(motion_deadline(rt), "{kind} resumes when visible");
            rt.set_system_reduced_motion(true);
            idle(rt);
            assert!(!motion_deadline(rt), "{kind} reduced motion must disarm");
            rt.set_system_reduced_motion(false);
            idle(rt);
            assert!(motion_deadline(rt));
            patch(rt, host, "Indicator", json!({"running":false}));
            idle(rt);
            assert!(!motion_deadline(rt), "{kind} paused must disarm");
            patch(rt, host, "Indicator", json!({"running":true}));
            idle(rt);
            assert!(motion_deadline(rt));
            let addr = host as *const RuneHost as *mut RuneHost;
            assert_eq!(
                unsafe { rune_bridge_set_enabled(addr, c"Section".as_ptr(), 0) },
                OK
            );
            idle(rt);
            assert!(!motion_deadline(rt), "{kind} inactive ancestor");
            assert_eq!(
                unsafe { rune_bridge_set_enabled(addr, c"Section".as_ptr(), 1) },
                OK
            );
            idle(rt);
            assert!(motion_deadline(rt));
            host.change(|s| {
                s.node("Indicator", false)?.visible = false;
                Ok(())
            })
            .unwrap();
            idle(rt);
            assert!(!motion_deadline(rt), "{kind} hidden widget");
            host.change(|s| {
                s.node("Indicator", false)?.visible = true;
                Ok(())
            })
            .unwrap();
            idle(rt);
            assert!(motion_deadline(rt));
            click(rt, "button", "Watch");
            idle(rt);
            assert!(!motion_deadline(rt), "{kind} behind folded body");
            click(rt, "button", "Watch");
            idle(rt);
            assert!(motion_deadline(rt));
            assert_eq!(points(ev, "Section").len(), 2);
            assert!(points(ev, "Indicator").is_empty());
        })
    }
}

#[test]
fn disabling_a_link_locally_and_through_an_ancestor_dims_it_once_and_blocks_activation() {
    // All three states are composited onto the same neutral authored parent.
    let link = node(
        "Website",
        210.,
        34.,
        json!({"type":"link","label":"A visible link","href":"owner:open"}),
    );
    let tree = form(vec![
        json!({"name":"Group","kind":"layout","w":218,"h":42,"x":10,"y":12,"children":[link]}),
    ]);
    with(tree, |rt, host, events| {
        idle(rt);
        let on = live_frame(rt, 500, 320);
        let id = host as *const RuneHost as *mut RuneHost;
        let enable = |name: &CStr, on| {
            assert_eq!(
                unsafe { rune_bridge_set_enabled(id, name.as_ptr(), u32::from(on)) },
                OK
            )
        };
        enable(c"Website", false);
        idle(rt);
        let local = live_frame(rt, 500, 320);
        enable(c"Group", false);
        idle(rt);
        let both = live_frame(rt, 500, 320);
        assert!(
            on.diff(&local, [10, 12, 211, 34]) > 10,
            "disabled foreground remains distinguishable"
        );
        assert_eq!(
            local.diff(&both, [10, 12, 211, 34]),
            0,
            "nested disabled link must not dim twice"
        );
        enable(c"Website", true);
        idle(rt);
        let inherited = live_frame(rt, 500, 320);
        assert_eq!(local.diff(&inherited, [10, 12, 211, 34]), 0);
        rt.pointer_move(30., 25.);
        rt.pointer_down(30., 25.);
        rt.pointer_up(30., 25.);
        key(rt, Key::Enter);
        assert!(points(events, "Website").is_empty());
    })
}

#[test]
fn narrow_segments_keep_native_keyboard_navigation_and_selection_on_resize() {
    let labels = [
        "Short",
        "A longer descriptive second choice",
        "Another alternative",
        "Last available choice",
    ];
    let opts = labels
        .iter()
        .enumerate()
        .map(|(i, l)| json!({"key":format!("option/{i}"),"label":l}))
        .collect::<Vec<_>>();
    let seg = node(
        "Compact",
        146.,
        32.,
        json!({"type":"segmented","label":"Compact mode","options":opts,"selected":"option/0"}),
    );
    with(form(vec![at(seg, 8., 8.)]), |rt, _, events| {
        key(rt, Key::Tab);
        let first = rt
            .elements()
            .into_iter()
            .find(|e| e.focused && e.role == "radio")
            .expect("real Tab stop for native group");
        assert_eq!(first.label.as_deref(), Some("Short"));
        key(rt, Key::End);
        let active = rt
            .elements()
            .into_iter()
            .find(|e| e.focused && e.role == "radio")
            .expect("End must focus a native option");
        assert_eq!(active.label.as_deref(), Some("Last available choice"));
        assert_eq!(points(events, "Compact").len(), 1);
        assert_eq!(points(events, "Compact")[0]["key"], "option/3");
        rt.set_viewport((370., 250.), 1.);
        idle(rt);
        assert!(rt
            .elements()
            .into_iter()
            .any(|e| e.focused && e.label.as_deref() == Some("Last available choice")));
        assert_eq!(points(events, "Compact").len(), 1);
    })
}
