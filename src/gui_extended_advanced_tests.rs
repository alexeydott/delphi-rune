// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::super::{poll, view};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use rune::{Key, KeyEvent};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};
type Events = RefCell<Vec<(String, String, Value)>>;
extern "C" fn record(
    user: *mut c_void,
    id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    unsafe {
        (&*user.cast::<Events>()).borrow_mut().push((
            CStr::from_ptr(id).to_string_lossy().into_owned(),
            CStr::from_ptr(kind).to_string_lossy().into_owned(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()).unwrap_or_default(),
        ));
    }
}
fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..5 {
        rt.frame(0.032);
    }
}
fn rect(rt: &rune::Runtime<WindowState>, key: &str) -> Option<[f32; 4]> {
    rt.elements()
        .iter()
        .find(|r| !r.exiting && r.key.as_deref() == Some(key))
        .map(|r| r.rect)
}
fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let [x, y, w, h] = rect(rt, key).unwrap_or_else(|| {
        panic!(
            "missing {key}: {:?}",
            rt.elements()
                .iter()
                .flat_map(|x| x.key.as_deref())
                .take(72)
                .collect::<Vec<_>>()
        )
    });
    let (x, y) = (x + w / 2., y + h / 2.);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn key(rt: &mut rune::Runtime<WindowState>, k: Key) {
    rt.key(KeyEvent {
        key: k,
        mods: Default::default(),
    });
    frames(rt);
}
fn run(children: Value, test: impl FnOnce(&mut rune::Runtime<WindowState>, &Events)) {
    run_owner(children, |rt, events, _| test(rt, events));
}
fn run_owner(
    children: Value,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &Events, &RuneHost),
) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let events = Events::default();
    let host = RuneHost::start(Some(record), (&raw const events).cast_mut().cast()).unwrap();
    let mut scene: UiNode = serde_json::from_value(
        json!({"name":"F","kind":"form","w":720,"h":540,"children":children}),
    )
    .unwrap();
    scene.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(scene);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let state = WindowState::from_snapshot(
        client.clone(),
        client.snapshot(None).unwrap().unwrap(),
        None,
    );
    let mut app = rune::AppSpec::without_init("Advanced controls", (720., 540.), view::view);
    app.poll = Some(poll);
    let mut rt = app
        .with_state(state)
        .headless_runtime((720., 540.), rune::Env::new(false, 1.));
    frames(&mut rt);
    test(&mut rt, &events, &host);
}
#[test]
fn calendar_only_publishes_the_second_valid_pick_and_normalizes_reverse() {
    run(
        json!([{"name":"Period","kind":"widget","w":340,"h":365,"widget":{"type":"date_range","label":"Stay","start":"2024-02-02","end":"2024-02-08","min":"2024-02-01","max":"2024-02-29"}}]),
        |rt, events| {
            let k = format!(
                "{}-temporal-day-2024-02-",
                node_key(rt.state.snapshot.stamp, "Period")
            );
            click(rt, &format!("{k}27"));
            key(rt, Key::Escape);
            assert!(
                events.borrow().is_empty(),
                "cancel must not publish the anchor"
            );
            click(rt, &format!("{k}29"));
            assert!(events.borrow().is_empty());
            click(rt, &format!("{k}19"));
            let e = events.borrow();
            assert_eq!(e.len(), 1);
            assert_eq!((&e[0].0[..], &e[0].1[..]), ("Period", "control_change"));
            assert_eq!(e[0].2["start"], "2024-02-19");
            assert_eq!(e[0].2["end"], "2024-02-29");
        },
    );
}
fn owner_value(rt: &rune::Runtime<WindowState>, name: &str) -> Value {
    let snap = rt.state.client.snapshot(None).unwrap().unwrap();
    let w = active(&snap.tree, name).unwrap().widget.as_ref().unwrap();
    serde_json::to_value(w.spec.as_ref()).unwrap()["value"].clone()
}
fn displayed_segment(rt: &rune::Runtime<WindowState>, key: &str, expected: &str) -> bool {
    let fields = rt.elements();
    let Some(segment) = fields
        .iter()
        .find(|r| !r.exiting && r.key.as_deref() == Some(key))
    else {
        return false;
    };
    fields.iter().any(|r| {
        !r.exiting
            && (r.path == segment.path || r.path.starts_with(&format!("{}/", segment.path)))
            && r.text.as_deref() == Some(expected)
    })
}
#[test]
fn segmented_time_escape_restores_and_enter_commits_civil_seconds() {
    run(
        json!([{"name":"Clock","kind":"widget","w":240,"h":42,"widget":{"type":"time","label":"Alarm","value":"08:45:13"}},
        {"name":"Moment","kind":"widget","y":80,"w":416,"h":42,"widget":{"type":"date_time","label":"Meeting","value":"2024-02-29T22:13:59"}},
        {"name":"Off","kind":"widget","enabled":false,"y":150,"w":240,"h":42,"widget":{"type":"time","label":"Off clock","value":"12:30:01"}}]),
        |rt, events| {
            for (name, expected) in [("Clock", "09:45:13"), ("Moment", "2024-02-29T23:13:59")] {
                let prefix = node_key(rt.state.snapshot.stamp, name);
                let hour = format!("{prefix}-temporal-hour");
                click(rt, &hour);
                key(rt, Key::Up);
                assert!(events.borrow().is_empty(), "Up must remain a draft");
                key(rt, Key::Escape);
                assert!(events.borrow().is_empty());
                let (original, origin_hour) = if name == "Clock" {
                    ("08:45:13", "08")
                } else {
                    ("2024-02-29T22:13:59", "22")
                };
                assert_eq!(owner_value(rt, name), original);
                assert!(
                    displayed_segment(rt, &hour, origin_hour),
                    "Esc failed to restore displayed hour"
                );
                click(rt, &hour);
                key(rt, Key::Up);
                key(rt, Key::Enter);
                assert_eq!(events.borrow().len(), 1);
                assert_eq!(events.borrow().last().unwrap().2["value"], expected);
                events.borrow_mut().clear();
                click(rt, &hour);
                key(rt, Key::Delete);
                key(rt, Key::Enter);
                assert!(
                    events.borrow().is_empty(),
                    "missing one segment must not clear owner"
                );
                let fields = rt.elements();
                let segment = fields
                    .iter()
                    .find(|r| !r.exiting && r.key.as_deref() == Some(&hour))
                    .unwrap();
                let expected_hour = if name == "Clock" { "09" } else { "23" };
                assert!(
                    fields.iter().any(|r| !r.exiting
                        && (r.path == segment.path
                            || r.path.starts_with(&format!("{}/", segment.path)))
                        && r.text.as_deref() == Some(expected_hour)),
                    "restored segment did not show {expected_hour}: {:?}",
                    fields
                        .iter()
                        .filter(|r| r.path.starts_with(&segment.path))
                        .map(|r| (&r.role, &r.text))
                        .collect::<Vec<_>>()
                );
            }
            let hour = format!("{}-temporal-hour", node_key(rt.state.snapshot.stamp, "Off"));
            click(rt, &hour);
            key(rt, Key::Up);
            key(rt, Key::Enter);
            assert!(events.borrow().is_empty());
        },
    );
}
#[test]
fn real_drawer_and_sheet_mount_one_actual_child_and_restore_after_escape() {
    for typ in ["drawer", "sheet"] {
        run(
            json!([{"name":"Panel","kind":"widget","w":170,"h":40,"widget":{"type":typ,"label":"Open inspector","title":"Inspector","body":"Details"},
            "children":[{"name":"Inside","kind":"button","w":137,"h":33,"x":4,"y":4,"text":"Apply"}]},
            {"name":"Outside","kind":"button","x":430,"y":260,"w":120,"h":40,"text":"Outside"}]),
            |rt, ev| {
                let base = node_key(rt.state.snapshot.stamp, "Panel");
                let open = format!("{base}-trigger");
                let inside = node_key(rt.state.snapshot.stamp, "Inside");
                assert!(rect(rt, &inside).is_none());
                click(rt, &open);
                assert_eq!(ev.borrow()[0].2["action"], "open");
                assert!(rect(rt, &inside).is_some());
                click(rt, &inside);
                assert!(ev
                    .borrow()
                    .iter()
                    .any(|e| e.0 == "Inside" && e.1 == "press"));
                key(rt, Key::Escape);
                assert_eq!(ev.borrow().last().unwrap().2["action"], "close");
                assert!(rect(rt, &inside).is_none());
                assert!(
                    rt.presented_focus_key()
                        .is_some_and(|k| k == open || k.ends_with(&format!("/{open}"))),
                    "focus {:?} != {open}",
                    rt.presented_focus_key()
                );
            },
        )
    }
}
#[test]
fn hover_card_waits_then_stays_during_transit_and_closes_without_click() {
    use std::{thread, time::Duration};
    run(
        json!([{"name":"Hover","kind":"widget","w":140,"h":40,"widget":{"type":"hover_card","label":"Details","title":"File info","body":"Local metadata"}}]),
        |rt, ev| {
            let k = format!("{}-trigger", node_key(rt.state.snapshot.stamp, "Hover"));
            let [x, y, w, h] = rect(rt, &k).unwrap();
            rt.pointer_move(x + w / 2., y + h / 2.);
            frames(rt);
            assert!(ev.borrow().is_empty());
            thread::sleep(Duration::from_millis(410));
            frames(rt);
            assert!(ev
                .borrow()
                .iter()
                .any(|e| e.2["action"] == "open" && e.2["reason"] == "hover"));
            assert!(rt
                .elements()
                .iter()
                .any(|e| !e.exiting && e.text.as_deref() == Some("Local metadata")));
            rt.pointer_move(650., 500.);
            frames(rt);
            assert_eq!(ev.borrow().len(), 1);
            thread::sleep(Duration::from_millis(210));
            frames(rt);
            assert_eq!(ev.borrow().last().unwrap().2["action"], "close");
        },
    );
}

fn owner(host: &RuneHost, name: &'static str, properties: Value) {
    host.change_if(false, move |s| {
        let generation = serde_json::to_value(s.control_snapshot(name.to_owned())?).unwrap()
            ["generation"]
            .as_u64()
            .unwrap();
        let revision = s.node(name, false)?.widget.as_ref().unwrap().revision;
        s.control_patch(
            name,
            crate::control_ffi::Patch {
                generation,
                revision,
                set: properties.as_object().unwrap().clone(),
            },
        )
    })
    .unwrap();
}
#[test]
fn collapsed_scope_discards_partial_range_even_if_reopened_before_poll() {
    fn sections(expanded: bool) -> Value {
        json!([{"key":"scheduled", "label":"Schedule","child":"Page","expanded":expanded}])
    }
    run_owner(
        json!([{"name":"Groups","kind":"widget","w":580,"h":500,
        "widget":{"type":"accordion","label":"Groups","sections":sections(true)},
        "children":[{"name":"Page","kind":"layout","w":510,"h":405,"children":[
          {"name":"Booking","kind":"widget","x":4,"y":4,"w":360,"h":352,
           "widget":{"type":"date_range","label":"Booking","min":"2028-02-01","max":"2028-02-29"}}
        ]}]}]),
        |rt, events, host| {
            let key = format!(
                "{}-temporal-day-2028-02-",
                node_key(rt.state.snapshot.stamp, "Booking")
            );
            click(rt, &format!("{key}12"));
            assert!(events.borrow().is_empty());
            owner(host, "Groups", json!({"sections":sections(false)}));
            owner(host, "Groups", json!({"sections":sections(true)}));
            frames(rt);
            click(rt, &format!("{key}20"));
            assert!(
                events.borrow().is_empty(),
                "stale first pick survived closed scope"
            );
            click(rt, &format!("{key}29"));
            assert_eq!(events.borrow().len(), 1);
            assert_eq!(events.borrow()[0].2["start"], "2028-02-20");
            assert_eq!(events.borrow()[0].2["end"], "2028-02-29");
            let clear = format!(
                "{}-temporal-clear",
                node_key(rt.state.snapshot.stamp, "Booking")
            );
            click(rt, &clear);
            assert_eq!(events.borrow().len(), 2);
            assert_eq!(events.borrow()[1].2["start"], Value::Null);
            assert_eq!(events.borrow()[1].2["end"], Value::Null);
        },
    );
}
#[test]
fn owner_panel_open_close_is_quiet_and_outside_click_dismisses_only_once() {
    for typ in ["drawer", "sheet"] {
        run_owner(
            json!([{"name":"Surface","kind":"widget","w":165,"h":40,
       "widget":{"type":typ,"label":"Open","title":"Inspector","body":"Summary"},
       "children":[{"name":"Actual","kind":"button","w":118,"h":33,"x":4,"y":4,"text":"Send"}]},
       {"name":"Backdrop","kind":"button","w":100,"h":36,"x":570,"y":85,"text":"Behind"}]),
            |rt, events, host| {
                let child = node_key(rt.state.snapshot.stamp, "Actual");
                owner(host, "Surface", json!({"open":true}));
                frames(rt);
                assert!(rect(rt, &child).is_some());
                owner(host, "Surface", json!({"open":false}));
                frames(rt);
                assert!(rect(rt, &child).is_none());
                assert!(
                    events.borrow().is_empty(),
                    "model sync echoed a synthetic close"
                );
                owner(host, "Surface", json!({"open":true}));
                frames(rt);
                let x = 620.;
                let y = 102.;
                rt.pointer_move(x, y);
                rt.pointer_down(x, y);
                rt.pointer_up(x, y);
                frames(rt);
                assert_eq!(events.borrow().len(), 1, "scrim must eat underlying press");
                assert_eq!(events.borrow()[0].0, "Surface");
                assert_eq!(events.borrow()[0].2["reason"], "close");
                assert!(rect(rt, &child).is_none());
            },
        );
    }
}

#[test]
fn disabling_an_unrelated_control_preserves_an_active_range_transaction() {
    run_owner(
        json!([{"name":"Period","kind":"widget","w":355,"h":365,
        "widget":{"type":"date_range","label":"Visit","min":"2028-02-01","max":"2028-02-29"}},
        {"name":"Neighbour","kind":"button","w":112,"h":36,"x":390,"text":"Unrelated"}]),
        |rt, ev, host| {
            let k = format!(
                "{}-temporal-day-2028-02-",
                node_key(rt.state.snapshot.stamp, "Period")
            );
            click(rt, &format!("{k}12"));
            assert!(ev.borrow().is_empty());
            let rc = unsafe {
                crate::rune_bridge_set_enabled(
                    (host as *const RuneHost).cast_mut(),
                    c"Neighbour".as_ptr(),
                    0,
                )
            };
            assert_eq!(rc, crate::OK);
            frames(rt);
            click(rt, &format!("{k}21"));
            assert_eq!(ev.borrow().len(), 1);
            assert_eq!(ev.borrow()[0].2["start"], "2028-02-12");
            assert_eq!(ev.borrow()[0].2["end"], "2028-02-21");
        },
    );
}

#[test]
fn nested_hover_card_belongs_to_the_actual_drawer_and_never_resurrects_a_background_card() {
    run_owner(
        json!([
          {"name":"Inspect","kind":"widget","w":140,"h":40,"widget":{"type":"drawer","label":"Open inspector","title":"Inspector","body":"Info"},
            "children":[{"name":"DeepHint","kind":"widget","w":160,"h":37,"x":4,"y":3,
              "widget":{"type":"hover_card","label":"Hint","title":"Inside","body":"Nested inspection hint"}}]},
          {"name":"BackHint","kind":"widget","w":120,"h":40,"x":490,"y":270,
           "widget":{"type":"hover_card","label":"Other hint","title":"Outside","body":"Background hint"}}
        ]),
        |rt, events, host| {
            let shown = |rt: &rune::Runtime<WindowState>, text: &str| {
                rt.elements()
                    .iter()
                    .any(|e| !e.exiting && e.text.as_deref() == Some(text))
            };
            owner(host, "BackHint", json!({"open":true}));
            frames(rt);
            assert!(shown(rt, "Background hint"));
            owner(host, "Inspect", json!({"open":true}));
            frames(rt);
            assert!(!shown(rt, "Background hint"));
            let deep = format!("{}-trigger", node_key(rt.state.snapshot.stamp, "DeepHint"));
            let [x, y, w, h] = rect(rt, &deep).unwrap();
            rt.pointer_move(x + w / 2., y + h / 2.);
            frames(rt);
            std::thread::sleep(std::time::Duration::from_millis(410));
            frames(rt);
            assert!(events
                .borrow()
                .iter()
                .any(|e| e.0 == "DeepHint" && e.2["action"] == "open"));
            assert!(shown(rt, "Nested inspection hint"));
            assert!(!shown(rt, "Background hint"));
            owner(host, "Inspect", json!({"open":false}));
            frames(rt);
            assert!(!shown(rt, "Nested inspection hint") && !shown(rt, "Background hint"));
            assert_eq!(
                events
                    .borrow()
                    .iter()
                    .filter(|e| e.2["action"] == "open")
                    .count(),
                1
            );
        },
    );
}

#[test]
fn complete_blur_commits_once_but_partial_does_not_clear_and_ctrl_delete_explicitly_clears() {
    run(
        json!([{"name":"Time","kind":"widget","w":220,"h":42,"widget":{"type":"time","label":"Visit","value":"08:15:30"}},
      {"name":"Away","kind":"button","w":95,"h":33,"x":290,"text":"Next"}]),
        |rt, events| {
            let hour = format!(
                "{}-temporal-hour",
                node_key(rt.state.snapshot.stamp, "Time")
            );
            let away = node_key(rt.state.snapshot.stamp, "Away");
            let values = || {
                events
                    .borrow()
                    .iter()
                    .filter(|x| x.0 == "Time" && x.1 == "control_change")
                    .map(|x| x.2["value"].clone())
                    .collect::<Vec<_>>()
            };
            click(rt, &hour);
            key(rt, Key::Up);
            assert!(values().is_empty());
            click(rt, &away);
            assert_eq!(values(), vec![json!("09:15:30")]);
            assert_eq!(owner_value(rt, "Time"), "09:15:30");
            click(rt, &hour);
            key(rt, Key::Delete);
            click(rt, &away);
            assert_eq!(values().len(), 1);
            assert_eq!(owner_value(rt, "Time"), "09:15:30");
            click(rt, &hour);
            let mut mods = rune::Mods::default();
            mods.ctrl = true;
            rt.key(KeyEvent {
                key: Key::Delete,
                mods,
            });
            frames(rt);
            assert_eq!(values(), vec![json!("09:15:30"), Value::Null]);
            assert_eq!(owner_value(rt, "Time"), Value::Null);
        },
    );
}

#[test]
fn historical_max_only_opens_on_an_allowed_day_without_selecting_it() {
    run(
        json!([{"name":"Past","kind":"widget","w":355,"h":368,"widget":{"type":"date_range","label":"Archive","max":"1924-02-29"}}]),
        |rt, events| {
            let base = format!("{}-temporal", node_key(rt.state.snapshot.stamp, "Past"));
            let last = format!("{base}-day-1924-02-29");
            assert!(
                rect(rt, &last).is_some(),
                "must not open on the out-of-range default month"
            );
            let mut focused = false;
            for _ in 0..15 {
                key(rt, Key::Tab);
                if rt
                    .presented_focus_key()
                    .is_some_and(|k| k == last || k.ends_with(&format!("/{last}")))
                {
                    focused = true;
                    break;
                }
            }
            assert!(focused, "keyboard did not land on the legal boundary");
            assert!(events.borrow().is_empty(), "focus is not a selection");
            let snap = rt.state.client.snapshot(None).unwrap().unwrap();
            let data = serde_json::to_value(
                active(&snap.tree, "Past")
                    .unwrap()
                    .widget
                    .as_ref()
                    .unwrap()
                    .spec
                    .as_ref(),
            )
            .unwrap();
            assert_eq!(
                (data["start"].clone(), data["end"].clone()),
                (Value::Null, Value::Null)
            );
            click(rt, &last);
            click(rt, &format!("{base}-clear"));
            assert!(
                events.borrow().is_empty(),
                "clearing an uncommitted anchor must remain silent"
            );
            click(rt, &last);
            click(rt, &format!("{base}-day-1924-02-26"));
            assert_eq!(events.borrow().len(), 1);
            assert_eq!(events.borrow()[0].2["start"], "1924-02-26");
        },
    );
}

#[test]
fn passive_hover_card_arms_visible_running_child_without_enabling_it_as_an_input() {
    fn motion(rt: &rune::Runtime<WindowState>) -> bool {
        rt.animating()
            || rt
                .next_wake()
                .is_some_and(|d| d.as_secs_f64() <= 1.0 / 25.0)
    }
    fn settle(rt: &mut rune::Runtime<WindowState>) {
        for _ in 0..24 {
            rt.frame(0.1);
        }
    }
    run_owner(
        json!([{"name":"Info","kind":"widget","w":130,"h":40,"widget":{"type":"hover_card","label":"Network","title":"Status","body":"Transfer"},
       "children":[{"name":"Drawing","kind":"layout","w":140,"h":46,
          "children":[{"name":"Busy","kind":"widget","w":34,"h":34,"x":4,"y":4,"widget":{"type":"spinner","label":"Loading","running":true}}]}]}]),
        |rt, events, host| {
            rt.pointer_move(695., 512.);
            settle(rt);
            assert!(!motion(rt), "closed card must have no animation clock");
            owner(host, "Info", json!({"open":true}));
            settle(rt);
            let busy = node_key(rt.state.snapshot.stamp, "Busy");
            assert!(rect(rt, &busy).is_some());
            assert!(motion(rt), "visible passive status must move");
            let addr = (host as *const RuneHost).cast_mut();
            assert_eq!(
                unsafe { crate::rune_bridge_set_enabled(addr, c"Drawing".as_ptr(), 0) },
                crate::OK
            );
            settle(rt);
            assert!(!motion(rt), "disabled passive section must not animate");
            assert_eq!(
                unsafe { crate::rune_bridge_set_enabled(addr, c"Drawing".as_ptr(), 1) },
                crate::OK
            );
            settle(rt);
            assert!(motion(rt));
            owner(host, "Info", json!({"open":false}));
            settle(rt);
            assert!(rect(rt, &busy).is_none());
            assert!(!motion(rt));
            assert!(events.borrow().is_empty(), "painting is not a user action");
        },
    );
}

/// Reproduces the retail Field Atlas: publish the owner's status from inside the
/// actual native callback, then leave the scene idle. An input-triggered full
/// view refresh is required; forcing an unrelated second gesture hides the bug.
#[test]
fn focused_hover_escape_recomposes_the_card_and_reentrant_owner_status_on_idle() {
    use std::cell::Cell;
    use std::time::Duration;
    struct Owner {
        host: Cell<*mut RuneHost>,
        log: RefCell<Vec<(String, u64, i32)>>,
    }
    extern "C" fn owner_reply(
        p: *mut c_void,
        id: *const c_char,
        kind: *const c_char,
        json: *const c_char,
    ) {
        // All three NUL-terminated inputs are owned by this synchronous test
        // callback. The host and Owner outlive the GUI, including callbacks.
        let (owner, id, kind, payload) = unsafe {
            (
                &*p.cast::<Owner>(),
                CStr::from_ptr(id),
                CStr::from_ptr(kind),
                CStr::from_ptr(json),
            )
        };
        if id.to_bytes() != b"Hint" || kind.to_bytes() != b"control_change" {
            return;
        }
        let Ok(payload) = serde_json::from_slice::<Value>(payload.to_bytes()) else {
            return;
        };
        let action = payload["action"].as_str().unwrap_or("");
        let text = match action {
            "open" => c"Owner: open",
            "close" => c"Owner: closed",
            _ => return,
        };
        let rc = unsafe {
            crate::rune_bridge_push_text(owner.host.get(), c"Status".as_ptr(), text.as_ptr())
        };
        owner.log.borrow_mut().push((
            action.to_owned(),
            payload["revision"].as_u64().unwrap_or(0),
            rc,
        ));
    }
    fn shows(rt: &rune::Runtime<WindowState>, text: &str) -> bool {
        rt.elements()
            .iter()
            .any(|e| !e.exiting && e.text.as_deref() == Some(text))
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let owner = Owner {
        host: Cell::new(std::ptr::null_mut()),
        log: RefCell::new(Vec::new()),
    };
    let mut host =
        RuneHost::start(Some(owner_reply), (&raw const owner).cast_mut().cast()).unwrap();
    owner.host.set(&raw mut host);
    let mut tree:UiNode=serde_json::from_value(json!({"name":"F","kind":"form","w":720,"h":540,"children":[
        {"name":"First","kind":"button","w":120,"h":35,"x":10,"y":12,"text":"First"},
        {"name":"Hint","kind":"widget","w":160,"h":40,"x":200,"y":80,"widget":{"type":"hover_card","label":"Hover details","title":"What to pack","body":"Card body"}},
        {"name":"After","kind":"button","w":100,"h":36,"x":400,"y":160,"text":"Next"},
        {"name":"Status","kind":"label","w":290,"h":34,"x":12,"y":335,"text":"Owner: idle"}
    ]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let state = WindowState::from_snapshot(
        client.clone(),
        client.snapshot(None).unwrap().unwrap(),
        None,
    );
    let mut spec = rune::AppSpec::without_init("Keyboard hover receipt", (720., 540.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((720., 540.), rune::Env::new(false, 1.));
    rt.core_mut().check_live_only(false); // test retail behavior also in a debug harness
    frames(&mut rt);
    let first = node_key(rt.state.snapshot.stamp, "First");
    let trigger = format!("{}-trigger", node_key(rt.state.snapshot.stamp, "Hint"));
    click(&mut rt, &first);
    for _ in 0..5 {
        key(&mut rt, Key::Tab);
        if shows(&rt, "Card body") {
            break;
        }
    }
    assert!(
        shows(&rt, "Card body") && shows(&rt, "Owner: open"),
        "keyboard focus must actually show the card"
    );
    assert_eq!(&*owner.log.borrow(), &[("open".into(), 2, crate::OK)]);
    assert!(rt
        .presented_focus_key()
        .is_some_and(|key| key == trigger || key.ends_with(&format!("/{trigger}"))));
    key(&mut rt, Key::Escape);
    let snapshot = rt.state.client.snapshot(None).unwrap().unwrap();
    assert!(matches!(
        active(&snapshot.tree, "Hint")
            .unwrap()
            .widget
            .as_ref()
            .unwrap()
            .spec
            .as_ref(),
        Spec::HoverCard { open: false, .. }
    ));
    assert_eq!(
        active(&snapshot.tree, "Status").unwrap().display_text(),
        "Owner: closed"
    );
    assert_eq!(
        &*owner.log.borrow(),
        &[
            ("open".into(), 2, crate::OK),
            ("close".into(), 3, crate::OK)
        ]
    );
    // No resize, focus move, forced redraw or extra owner mutation here.
    for _ in 0..20 {
        rt.frame(0.1);
    }
    let stale = (
        shows(&rt, "Card body"),
        shows(&rt, "Owner: open"),
        shows(&rt, "Owner: closed"),
    );
    assert_eq!(
        stale,
        (false, false, true),
        "FIFO closed but old portal/status remained in the presented scene"
    );
    assert_eq!(owner.log.borrow().len(), 2, "stable focus must not reopen");
    // A real subsequent leave and pointer re-entry, unlike idling, must rearm.
    key(&mut rt, Key::Tab);
    let [x, y, w, h] = rect(&rt, &trigger).unwrap();
    rt.pointer_move(x + w / 2., y + h / 2.);
    frames(&mut rt);
    std::thread::sleep(Duration::from_millis(410));
    frames(&mut rt);
    assert_eq!(
        owner.log.borrow().last().unwrap(),
        &("open".into(), 4, crate::OK)
    );
    assert!(shows(&rt, "Card body") && shows(&rt, "Owner: open"));
}
