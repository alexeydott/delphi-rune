// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual pinned Rune headless layout/input queue and real owner-menu worker.
//! No OS/native region is fabricated here; Win64 owner fixtures are separate.
use super::super::super::{poll, view};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use serde_json::{json, Value};
use std::{
    cell::RefCell,
    ffi::{c_char, c_void},
    time::Instant,
};
const XML: &str = r#"<customUI><ribbon><tabs><tab id="home" label="Home"><group id="menuGroup"><menu id="load" label="Load" keytip="L"/><button id="plain" label="Plain"/><menu id="other" label="Other"/></group></tab></tabs></ribbon></customUI>"#;
extern "C" fn event(
    user: *mut c_void,
    _id: *const c_char,
    kind: *const c_char,
    _payload: *const c_char,
) {
    unsafe {
        (&*user.cast::<RefCell<Vec<String>>>()).borrow_mut().push(
            std::ffi::CStr::from_ptr(kind)
                .to_string_lossy()
                .into_owned(),
        );
    }
}
fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..5 {
        rt.frame(0.016);
        // Runtime::frame reports continued animation, not whether it painted.
        if rt.core().last_frame_paint_passes() > 0 {
            after_drawn(rt, None);
        }
    }
}
fn model(rt: &rune::Runtime<WindowState>) -> Owner {
    let v = rt.state.snapshot.owner_menu.as_ref().unwrap();
    Owner::new(&v.target, rt.state.snapshot.stamp, &v.model)
}
fn center(rt: &rune::Runtime<WindowState>, key: &str) -> [f32; 2] {
    let e = rt
        .elements()
        .into_iter()
        .find(|e| !e.exiting && e.key.as_deref() == Some(key))
        .unwrap_or_else(|| panic!("missing {key}"));
    [
        e.visible[0] + e.visible[2] / 2.,
        e.visible[1] + e.visible[3] / 2.,
    ]
}
fn click(rt: &mut rune::Runtime<WindowState>, key: &str, tag: &mut u64) {
    let p = center(rt, key);
    let at = Instant::now();
    *tag += 1;
    input(rt, *tag, 2, p, 1, 1, false, false);
    {
        let _t = rune_host::input::time::scope(Some(at));
        let _o = rune_host::input::time::owner_scope(Some(*tag));
        rt.window_pointer_down(p[0], p[1]);
    }
    *tag += 1;
    input(rt, *tag, 3, p, 1, 1, true, false);
    {
        let _t = rune_host::input::time::scope(Some(at));
        let _o = rune_host::input::time::owner_scope(Some(*tag));
        rt.window_pointer_up(p[0], p[1]);
    }
    frames(rt);
}
fn offer(h: &RuneHost, kind: &str) -> Value {
    let o = h.menu_next().unwrap().expect("missing actual owner offer");
    assert_eq!(o["kind"], kind, "{o}");
    o
}
fn ticket(o: &Value) -> u64 {
    o["ticket"].as_u64().unwrap()
}
fn accept(h: &RuneHost, o: &Value) {
    assert!(h.menu_claim(ticket(o), true).unwrap());
}
fn finish(h: &RuneHost, o: &Value) {
    h.menu_finish(ticket(o), true).unwrap();
}
fn with_fixture(f: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &RefCell<Vec<String>>)) {
    with_fixture_profile(crate::ribbon::owner_menu::Profile::Regular,f)
}
fn with_fixture_profile(profile:crate::ribbon::owner_menu::Profile,f: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &RefCell<Vec<String>>)) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = RefCell::new(Vec::<String>::new());
    let host = RuneHost::start(
        Some(event),
        (&mut events as *mut RefCell<Vec<String>>).cast(),
    )
    .unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":700,"h":400,"fmx_layout":true,"children":[{"name":"Ribbon","kind":"ribbon","x":0,"y":0,"w":700,"h":132}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        s.install_ribbon("Ribbon", Model::parse(XML)?)
    })
    .unwrap();
    let m = host.run(|s| s.ribbon_model("Ribbon", false)).unwrap();
    host.menu_register(
        "Ribbon".into(),
        m.generation,
        m.revision,
        vec![
            crate::ribbon::owner_menu::Declaration {
                id: "load".into(),
                provider: 1,
            profile,
            },
            crate::ribbon::owner_menu::Declaration {
                id: "other".into(),
                provider: 2,
            profile: crate::ribbon::owner_menu::Profile::Regular,
            },
        ],
    )
    .unwrap();
    let scope = host.open_embedded_gui().unwrap();
    let client = scope.client();
    let id = client.owner_menu_gui_id().unwrap();
    client
        .owner_menu_native_scope(id, Some(true), None)
        .unwrap();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let state = WindowState::from_snapshot(client, snapshot, None);
    let mut spec =
        rune::AppSpec::without_init("Managed ordinary menu fixture", (700., 400.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((700., 400.), rune::Env::new(true, 1.));
    frames(&mut rt);
    f(&mut rt, &host, &events);
    drop(rt);
    drop(scope);
}
#[test]
fn managed_gui_actual_pointer_open_nested_action_and_exact_closed_order() {
    with_fixture(|rt, h, events| {
        let mut tag = 0;
        let o = model(rt);
        let root = o.key("command", "load");
        assert!(rt
            .state
            .owner_menu_ui
            .drawn
            .as_ref()
            .unwrap()
            .hits
            .values()
            .any(|x| x.id == "load" && x.root));
        click(rt, &root, &mut tag);
        let req = offer(h, "requested");
        assert_eq!(req["provider"], 1);
        assert!(!req["presented"].as_bool().unwrap());
        assert!(rt.state.ribbon_ui.popup.is_none());
        assert_eq!(h.menu_next().unwrap().unwrap(), req);
        accept(h, &req);
        h.menu_reply(ticket(&req),r#"<menuContents><menu id="nested" label="Nested"/><button id="do" label="Execute"/></menuContents>"#.into(),vec![crate::ribbon::owner_menu::Declaration{id:"nested".into(),provider:3,
            profile: crate::ribbon::owner_menu::Profile::Regular,}]).unwrap();
        finish(h, &req);
        frames(rt);
        let opened = offer(h, "opened");
        assert_eq!(opened["request"], req["request"]);
        assert!(opened["drawn_frame"].is_number());
        assert!(opened["native_session"].is_null());
        assert_eq!(opened["presented"], false);
        accept(h, &opened);
        finish(h, &opened);
        let o = model(rt);
        click(rt, &o.key("entry", "nested"), &mut tag);
        let nr = offer(h, "requested");
        assert_eq!(nr["provider"], 3);
        assert_eq!(nr["path"], json!(["load", "nested"]));
        accept(h, &nr);
        h.menu_reply(
            ticket(&nr),
            r#"<menuContents><button id="leaf" label="Leaf"/></menuContents>"#.into(),
            vec![],
        )
        .unwrap();
        finish(h, &nr);
        frames(rt);
        let no = offer(h, "opened");
        accept(h, &no);
        finish(h, &no);
        let o = model(rt);
        click(rt, &o.key("entry", "leaf"), &mut tag);
        let close_child = offer(h, "closed");
        assert_eq!(close_child["provider"], 3);
        assert_eq!(close_child["presented"], true);
        accept(h, &close_child);
        finish(h, &close_child);
        let close_parent = offer(h, "closed");
        assert_eq!(close_parent["provider"], 1);
        accept(h, &close_parent);
        finish(h, &close_parent);
        let action = offer(h, "action");
        assert_eq!(action["leaf"], "leaf");
        assert_eq!(action["provider"], 3);
        accept(h, &action);
        finish(h, &action);
        assert!(h.menu_next().unwrap().is_none());
        assert!(events.borrow().iter().all(|e| e == "ribbon_menu_wake"));
        assert!(rt.state.ribbon_ui.popup.is_none());
    });
}
#[test]
fn managed_gui_actual_empty_or_unacknowledged_does_not_send_native_shown_close() {
    with_fixture(|rt, h, _| {
        let mut tag = 0;
        let o = model(rt);
        let root = o.key("command", "load");
        click(rt, &root, &mut tag);
        let req = offer(h, "requested");
        accept(h, &req);
        h.menu_reply(ticket(&req), "<menuContents/>".into(), vec![])
            .unwrap();
        finish(h, &req);
        frames(rt);
        let c = offer(h, "closed");
        assert_eq!(c["presented"], false);
        assert_eq!(c["reason"], "rejected");
        accept(h, &c);
        finish(h, &c);
        assert!(h.menu_next().unwrap().is_none());
        click(rt, &root, &mut tag);
        let req = offer(h, "requested");
        accept(h, &req);
        h.menu_reply(
            ticket(&req),
            r#"<menuContents><button id="leaf"/></menuContents>"#.into(),
            vec![],
        )
        .unwrap();
        finish(h, &req);
        frames(rt);
        let opened = offer(h, "opened");
        assert_eq!(opened["presented"], false);
        let id = rt.state.client.owner_menu_gui_id().unwrap();
        rt.state
            .client
            .owner_menu_native_scope(id, Some(false), None)
            .unwrap();
        frames(rt);
        assert_eq!(h.menu_claim(ticket(&opened), true), Ok(false));
        let c = offer(h, "closed");
        assert_eq!(c["presented"], false);
        accept(h, &c);
        finish(h, &c);
        assert!(h.menu_next().unwrap().is_none());
    });
}
#[test]
fn pinned_native_tag_keeps_distinct_same_timestamp_queued_actions() {
    let mut rt = rune::Runtime::new(
        Vec::<Option<u64>>::new(),
        |_: &Vec<Option<u64>>, _| {
            el().size(80., 40.)
                .key("hit")
                .on_press(|s: &mut Vec<Option<u64>>, _: &mut Tx| {
                    s.push(rune_host::input::time::owner_tag())
                })
        },
        (100., 70.),
        rune::Env::new(true, 1.),
    );
    rt.frame(0.);
    let at = Instant::now();
    for tag in [Some(101), Some(102), None] {
        let _t = rune_host::input::time::scope(Some(at));
        let _o = rune_host::input::time::owner_scope(tag);
        rt.window_pointer_down(20., 20.);
        rt.window_pointer_up(20., 20.);
    }
    rt.frame(0.016);
    assert_eq!(rt.state, vec![Some(101), Some(102), None]);
    assert_eq!(rune_host::input::time::owner_tag(), None);
}

fn owner_key(rt: &mut rune::Runtime<WindowState>, key: Key, tag: &mut u64) {
    *tag += 1;
    input(rt, *tag, 7, [0., 0.], 3, 0, false, false);
    {
        let _g = rune_host::input::time::owner_scope(Some(*tag));
        rt.key(KeyEvent {
            key,
            mods: Default::default(),
        });
    }
    frames(rt);
}
#[test]
fn managed_gui_empty_root_keytip_and_nested_keyboard_use_real_deferred_provider() {
    with_fixture(|rt, h, _| {
        let mut tag = 0;
        owner_key(rt, Key::Function(10), &mut tag);
        owner_key(rt, Key::Text("h".into()), &mut tag);
        owner_key(rt, Key::Text("l".into()), &mut tag);
        let q = offer(h, "requested");
        accept(h, &q);
        h.menu_reply(
            ticket(&q),
            r#"<menuContents><menu id="nested" label="Nested" keytip="N"/></menuContents>"#.into(),
            vec![crate::ribbon::owner_menu::Declaration {
                id: "nested".into(),
                provider: 3,
            profile: crate::ribbon::owner_menu::Profile::Regular,
            }],
        )
        .unwrap();
        finish(h, &q);
        frames(rt);
        let o = offer(h, "opened");
        accept(h, &o);
        finish(h, &o);
        assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        owner_key(rt, Key::Text("n".into()), &mut tag);
        let q = offer(h, "requested");
        assert_eq!(q["provider"], 3);
        accept(h, &q);
        h.menu_reply(
            ticket(&q),
            r#"<menuContents><button id="leaf" label="Leaf" keytip="K"/></menuContents>"#.into(),
            vec![],
        )
        .unwrap();
        finish(h, &q);
        frames(rt);
        let o = offer(h, "opened");
        accept(h, &o);
        finish(h, &o);
        owner_key(rt, Key::Text("k".into()), &mut tag);
        for provider in [3, 1] {
            let c = offer(h, "closed");
            assert_eq!(c["provider"], provider);
            accept(h, &c);
            finish(h, &c);
        }
        let a = offer(h, "action");
        assert_eq!(a["leaf"], "leaf");
        accept(h, &a);
        finish(h, &a);
        assert!(h.menu_next().unwrap().is_none());
    });
}
#[test]
fn managed_gui_consumed_leaf_survives_unchanged_viewport_not_actual_resize() {
    for resize in [false, true] {
        with_fixture(|rt, h, _| {
            let mut tag = 0;
            let o = model(rt);
            click(rt, &o.key("command", "load"), &mut tag);
            let q = offer(h, "requested");
            accept(h, &q);
            h.menu_reply(
                ticket(&q),
                r#"<menuContents><button id="leaf" label="Leaf"/></menuContents>"#.into(),
                vec![],
            )
            .unwrap();
            finish(h, &q);
            frames(rt);
            let o = offer(h, "opened");
            accept(h, &o);
            finish(h, &o);
            let o = model(rt);
            click(rt, &o.key("entry", "leaf"), &mut tag);
            // A VCL popup retracts only the native region at the same full
            // client extent. A real surface resize is distinct and revokes.
            if resize {
                let id = rt.state.client.owner_menu_gui_id().unwrap();
                rt.state
                    .client
                    .owner_menu_native_scope(id, None, Some(2))
                    .unwrap();
                frames(rt);
            }
            let c = offer(h, "closed");
            accept(h, &c);
            finish(h, &c);
            if !resize {
                let a = offer(h, "action");
                accept(h, &a);
                finish(h, &a);
            }
            assert!(h.menu_next().unwrap().is_none());
        });
    }
}
#[test]
fn managed_gui_reimport_after_shown_preserves_exact_closed_for_live_receiver() {
    with_fixture(|rt, h, _| {
        let mut tag = 0;
        let o = model(rt);
        click(rt, &o.key("command", "load"), &mut tag);
        let q = offer(h, "requested");
        accept(h, &q);
        h.menu_reply(
            ticket(&q),
            r#"<menuContents><button id="leaf" label="Leaf"/></menuContents>"#.into(),
            vec![],
        )
        .unwrap();
        finish(h, &q);
        frames(rt);
        let o = offer(h, "opened");
        accept(h, &o);
        finish(h, &o);
        h.change(|s| s.install_ribbon("Ribbon", Model::parse(XML)?))
            .unwrap();
        frames(rt);
        let c = offer(h, "closed");
        assert_eq!(c["presented"], true);
        assert_eq!(c["request"], q["request"]);
        accept(h, &c);
        finish(h, &c);
        assert!(h.menu_next().unwrap().is_none());
        assert!(rt.state.ribbon_ui.popup.is_none());
    });
}

#[test]
fn managed_static_leaf_cannot_rebase_consumed_receipt_after_raw_wake_patch() {
    use std::sync::{
        atomic::{AtomicBool, AtomicI32, AtomicPtr, Ordering},
        Mutex,
    };
    struct Probe {
        host: AtomicPtr<RuneHost>,
        patch: AtomicBool,
        result: AtomicI32,
        actions: Mutex<Vec<String>>,
    }
    extern "C" fn probe(
        user: *mut c_void,
        _id: *const c_char,
        kind: *const c_char,
        payload: *const c_char,
    ) {
        let p = unsafe { &*user.cast::<Probe>() };
        let k = unsafe { std::ffi::CStr::from_ptr(kind) }.to_bytes();
        if k == b"ribbon_menu_wake" && p.patch.swap(false, Ordering::AcqRel) {
            let code = unsafe {
                crate::rune_bridge_ribbon_patch_v1(
                    p.host.load(Ordering::Acquire),
                    c"Ribbon".as_ptr(),
                    cr#"{"controls":[{"id":"staticLeaf","pressed":true}]}"#.as_ptr(),
                )
            };
            p.result.store(code, Ordering::Release);
        } else if k == b"ribbon_action" {
            p.actions.lock().unwrap_or_else(|e| e.into_inner()).push(
                unsafe { std::ffi::CStr::from_ptr(payload) }
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut p = Probe {
        host: AtomicPtr::new(std::ptr::null_mut()),
        patch: AtomicBool::new(false),
        result: AtomicI32::new(i32::MIN),
        actions: Mutex::new(vec![]),
    };
    let h = Box::new(RuneHost::start(Some(probe), (&mut p as *mut Probe).cast()).unwrap());
    p.host
        .store((&*h as *const RuneHost).cast_mut(), Ordering::Release);
    let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":700,"h":400,"fmx_layout":true,"children":[{"name":"Ribbon","kind":"ribbon","x":0,"y":0,"w":700,"h":132}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    h.change(move|s|{s.replace_tree(tree);s.install_ribbon("Ribbon",Model::parse(r#"<customUI><ribbon><tabs><tab id="tab"><group id="g"><menu id="staticRoot" label="Static"><toggleButton id="staticLeaf" label="Leaf" onAction="Toggle"/><menu id="provider" label="Provider"/></menu></group></tab></tabs></ribbon></customUI>"#)?)}).unwrap();
    let m = h.run(|s| s.ribbon_model("Ribbon", false)).unwrap();
    h.menu_register(
        "Ribbon".into(),
        m.generation,
        m.revision,
        vec![crate::ribbon::owner_menu::Declaration {
            id: "provider".into(),
            provider: 9,
            profile: crate::ribbon::owner_menu::Profile::Regular,
        }],
    )
    .unwrap();
    let scope = h.open_embedded_gui().unwrap();
    let client = scope.client();
    let id = client.owner_menu_gui_id().unwrap();
    client
        .owner_menu_native_scope(id, Some(true), None)
        .unwrap();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let state = WindowState::from_snapshot(client, snapshot, None);
    let mut spec = rune::AppSpec::without_init(
        "Managed static exact receipt fixture",
        (700., 400.),
        view::view,
    );
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((700., 400.), rune::Env::new(true, 1.));
    frames(&mut rt);
    let mut tag = 0;
    let o = model(&rt);
    click(&mut rt, &o.key("command", "staticRoot"), &mut tag);
    assert!(rt
        .state
        .owner_menu_ui
        .drawn
        .as_ref()
        .unwrap()
        .proof
        .is_some());
    assert!(h.menu_next().unwrap().is_none());
    p.patch.store(true, Ordering::Release);
    let o = model(&rt);
    click(&mut rt, &o.key("entry", "staticLeaf"), &mut tag);
    assert_eq!(
        p.result.load(Ordering::Acquire),
        crate::OK,
        "raw wake patch was actually committed"
    );
    assert!(h
        .run(|s| Ok(s.ribbon_model("Ribbon", false)?.controls["staticLeaf"].pressed))
        .unwrap());
    assert!(
        p.actions.lock().unwrap().is_empty(),
        "old static hit must not activate newly patched same ID"
    );
    // A fresh real gesture after the patch may activate the now-current row.
    let o = model(&rt);
    click(&mut rt, &o.key("command", "staticRoot"), &mut tag);
    let o = model(&rt);
    click(&mut rt, &o.key("entry", "staticLeaf"), &mut tag);
    assert!(!h
        .run(|s| Ok(s.ribbon_model("Ribbon", false)?.controls["staticLeaf"].pressed))
        .unwrap());
    assert_eq!(p.actions.lock().unwrap().len(), 1);
    drop(rt);
    drop(scope);
    drop(h);
}

#[test]
fn actual_persistent_checked_native_tag_and_owner_ack_do_not_close_or_replay(){
    with_fixture_profile(crate::ribbon::owner_menu::Profile::PersistentChecked,|rt,h,events|{
        let mut tag=0;let o=model(rt);
        click(rt,&o.key("command","load"),&mut tag);
        let req=offer(h,"requested");accept(h,&req);
        h.menu_reply(ticket(&req),r#"<menuContents sourceRevision="1"><toggleButton id="one" label="One" pressed="true"/><toggleButton id="two" label="Two"/></menuContents>"#.into(),vec![]).unwrap();
        finish(h,&req);frames(rt);
        let opened=offer(h,"opened");accept(h,&opened);finish(h,&opened);frames(rt);
        let o=model(rt);
        click(rt,&o.key("entry","one"),&mut tag);
        let act=offer(h,"action");assert_eq!(act["pressed"],false);assert_eq!(act["source_revision"],1);
        assert!(rt.state.ribbon_ui.popup.is_some());assert!(rt.state.snapshot.owner_menu.as_ref().unwrap().checked_pending);
        assert!(rt.state.snapshot.owner_menu.as_ref().unwrap().model.controls["one"].pressed);
        accept(h,&act);
        h.menu_reply(ticket(&act),r#"<checkedState sourceRevision="2"><item id="one" pressed="false"/><item id="two" pressed="true"/></checkedState>"#.into(),vec![]).unwrap();
        finish(h,&act);frames(rt);
        assert!(rt.state.ribbon_ui.popup.is_some());assert!(!rt.state.snapshot.owner_menu.as_ref().unwrap().checked_pending);
        assert!(!rt.state.snapshot.owner_menu.as_ref().unwrap().model.controls["one"].pressed);
        assert!(rt.state.snapshot.owner_menu.as_ref().unwrap().model.controls["two"].pressed);
        assert!(h.menu_next().unwrap().is_none());
        assert!(!events.borrow().iter().any(|x|x=="ribbon_action"));
    });
}
#[test]
fn actual_persistent_pending_decline_and_consumer_expiry_publish_visible_rows(){
    for outcome in 0..3{
        with_fixture_profile(crate::ribbon::owner_menu::Profile::PersistentChecked,|rt,h,events|{
            let mut tag=0;let o=model(rt);click(rt,&o.key("command","load"),&mut tag);
            let req=offer(h,"requested");accept(h,&req);
            h.menu_reply(ticket(&req),r#"<menuContents sourceRevision="1"><toggleButton id="one" label="One"/><toggleButton id="two" label="Two"/></menuContents>"#.into(),vec![]).unwrap();
            finish(h,&req);frames(rt);let opened=offer(h,"opened");accept(h,&opened);finish(h,&opened);frames(rt);
            let o=model(rt);let key=o.key("entry","one");click(rt,&key,&mut tag);
            let action=offer(h,"action");
            assert!(rt.state.snapshot.owner_menu.as_ref().unwrap().checked_pending);
            let branch=rt.state.snapshot.owner_menu.as_ref().unwrap().branch.clone();
            assert!(rt.elements().iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).unwrap().disabled);
            let later=Instant::now()+std::time::Duration::from_secs(6);
            match outcome{
                0=>assert!(!h.menu_claim(ticket(&action),false).unwrap()),
                1=>assert_eq!(h.menu_claim_at(ticket(&action),true,later),Err(crate::STALE)),
                2=>assert!(h.menu_next_at(later).unwrap().is_none()),
                _=>unreachable!()
            }
            // No unrelated model mutation and no fresh owner callback needed.
            // Consumer cleared pending; its wrapper must publish the changed stamp.
            let published=rt.state.client.snapshot(Some(rt.state.snapshot.stamp)).unwrap().expect("consumer did not publish");
            assert!(!published.owner_menu.as_ref().unwrap().checked_pending);
            assert_eq!(published.owner_menu.as_ref().unwrap().branch,branch);
            // The GUI's regular poll must observe that stamp and invalidate
            // the real layout/paint. Do not consume it by mutating WindowState
            // out-of-band inside this test before the normal poll.
            frames(rt);
            assert!(!rt.state.snapshot.owner_menu.as_ref().unwrap().checked_pending);
            assert_eq!(rt.state.snapshot.owner_menu.as_ref().unwrap().branch,branch);
            assert!(!rt.elements().iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).unwrap().disabled);
            click(rt,&key,&mut tag);let fresh=offer(h,"action");assert_ne!(ticket(&fresh),ticket(&action));
            assert_eq!(fresh["leaf"],"one");
            assert!(!h.menu_claim(ticket(&fresh),false).unwrap());
            assert!(h.menu_next().unwrap().is_none());
            assert!(!events.borrow().iter().any(|x|x=="ribbon_action"));
        });
    }
}
