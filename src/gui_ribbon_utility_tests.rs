// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::tests::{click, frames, key, rect, test_app};
use super::*;
use crate::{host::RuneHost, ribbon::ChromeAction};
use serde_json::json;

const XML: &str = r#"<customUI><ribbon>
<utilities id="u" label="Appearance" keytip="T"><item id="us" ref="system"/><item id="ul" ref="light"/><item id="ud" ref="dark"/><item id="uh" ref="hidden"/></utilities>
<commands><toggleButton id="system" label="System" keytip="S" pressed="true" tag="owner:system" onAction="Choose"/><toggleButton id="light" label="Light" keytip="L" onAction="Choose"/><toggleButton id="dark" label="Dark" keytip="D" enabled="false" onAction="Choose"/><button id="hidden" label="Hidden" visible="false"/></commands>
<qat id="q"><item id="qs" ref="system"/></qat>
<backstage id="file" label="File" keytip="F"><page id="filePage" label="Document"><button id="save" label="Save"/></page></backstage>
<tabs><tab id="home" label="Home and workspace" keytip="T"><group id="g" label="Edit"><button id="edit" label="Edit"/></group></tab>
<tab id="settings" label="Preferences" keytip="P"/></tabs></ribbon></customUI>"#;
fn install(rt: &mut rune::Runtime<WindowState>, host: &RuneHost) -> Owner {
    let m = Model::parse(XML).unwrap();
    host.change(move |s| s.install_ribbon("MainRibbon", m))
        .unwrap();
    frames(rt);
    let snap = &rt.state.snapshot;
    Owner::new(
        "MainRibbon",
        snap.stamp,
        find_active(&snap.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap(),
    )
}
fn exists(rt: &rune::Runtime<WindowState>, k: &str) -> bool {
    rt.elements()
        .iter()
        .any(|e| !e.exiting && e.key.as_deref() == Some(k))
}
fn is_focus(rt: &rune::Runtime<WindowState>, k: &str) -> bool {
    rt.presented_focus_key()
        .is_some_and(|s| s == k || s.split('/').any(|p| p == k))
}
fn patch(rt: &mut rune::Runtime<WindowState>, host: &RuneHost, v: &'static str) {
    host.change(move |h| h.patch_ribbon("MainRibbon", v).map(|_| ()))
        .unwrap();
    rt.update_if(|s, _| s.refresh());
    frames(rt);
}
#[test]
fn utility_graph_is_fixed_and_owner_patches_are_atomic_silent_and_validated() {
    let m = Model::parse(XML).unwrap();
    let j = serde_json::to_value(&m).unwrap();
    assert_eq!(
        j["utilities"]["items"][0],
        json!({"id":"us","command_id":"system"})
    );
    assert_eq!(j["utilities"]["label"], "Appearance");
    assert_eq!(
        m.patched(r#"{"utilities":{"visible":true}}"#)
            .unwrap()
            .revision,
        m.revision
    );
    for xml in [
        XML.replace(r#"ref="light""#, r#"ref="nobody""#),
        XML.replace(r#"ref="light""#, r#"ref="home""#),
        XML.replace(r#"ref="light""#, r#"ref="system""#),
        XML.replace(r#"id="ul""#, r#"id="qs""#),
        XML.replace(r#"id="u" label"#, r#"id="edit" label"#),
        XML.replace(r#"id="us" ref"#, r#"pinned="true" id="us" ref"#),
        XML.replace(r#"label="Appearance""#, r#"label=" ""#),
        XML.replace(r#"keytip="T"><item"#, r#"keytip="TOOLONG"><item"#),
    ] {
        assert!(Model::parse(&xml).is_err(), "{xml}");
    }
    for p in [
        r#"{"utilities":null}"#,
        r#"{"utilities":{"label":""}}"#,
        r#"{"utilities":{"items":[]}}"#,
        r#"{"utilities":{"visible":null}}"#,
        r#"{"utilities":{"keytip":"!"}}"#,
        r#"{"controls":[{"id":"system","pressed":false}],"utilities":{"keytip":null}}"#,
    ] {
        assert!(m.patched(p).is_err(), "{p}");
        assert!(m.controls["system"].pressed);
    }
    let inferred =
        Model::parse(&XML.replace(r#"label="Appearance" keytip="T""#, r#"label="Appearance""#))
            .unwrap();
    let renamed = inferred
        .patched(r#"{"utilities":{"label":"Тема"}}"#)
        .unwrap();
    assert_eq!(renamed.utilities.as_ref().unwrap().keytip, "Т");
    let pinned = renamed
        .patched(r#"{"utilities":{"keytip":""}}"#)
        .unwrap()
        .patched(r#"{"utilities":{"label":"Theme"}}"#)
        .unwrap();
    assert_eq!(pinned.utilities.unwrap().keytip, "");
    let (_, kind, e) = m
        .chrome_input(ChromeAction::UtilityInvoke {
            item_id: "us".into(),
            in_file: false,
        })
        .unwrap()
        .unwrap();
    assert_eq!(kind, "ribbon_action");
    assert_eq!(
        (
            e["source"].as_str(),
            e["source_id"].as_str(),
            e["id"].as_str(),
            e["pressed"].as_bool()
        ),
        (Some("utilities"), Some("us"), Some("system"), Some(false))
    );
    assert!(m
        .chrome_input(ChromeAction::UtilityInvoke {
            item_id: "ud".into(),
            in_file: false
        })
        .is_err());
    let file = m.patched(r#"{"backstage":{"open":true}}"#).unwrap();
    assert!(file
        .chrome_input(ChromeAction::UtilityInvoke {
            item_id: "ul".into(),
            in_file: false
        })
        .is_err());
    assert!(file
        .chrome_input(ChromeAction::UtilityInvoke {
            item_id: "ul".into(),
            in_file: true
        })
        .is_ok());
}
#[test]
fn wide_header_uses_canonical_target_and_keeps_document_focus() {
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host);
        let key_u = o.key("utility", "ul");
        let group = o.key("utilities", "u");
        assert!(exists(rt, &group));
        assert!(!exists(rt, &o.key("utility", "uh")));
        assert!(!exists(rt, &o.key("utility-open", "u")));
        let last = rect(rt, &o.key("tab", "settings"));
        let bar = rect(rt, &group);
        assert!(last[0] + last[2] <= bar[0] + 0.5);
        assert!(rt
            .elements()
            .iter()
            .any(|e| e.key.as_deref() == Some(&o.key("utility", "ud")) && e.inert));
        let body = super::super::view::node_key(o.stamp, "Body");
        click(rt, &body);
        let before = rt.presented_focus_key().unwrap().to_string();
        click(rt, &key_u);
        assert_eq!(rt.presented_focus_key(), Some(before.as_str()));
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, _)| k == "ribbon_action")
                .count(),
            1
        );
        let event = ev.borrow().last().unwrap().1.clone();
        assert_eq!(event["source"], "utilities");
        assert_eq!(event["source_id"], "ul");
        assert_eq!(event["id"], "light");
        assert_eq!(event["pressed"], true);
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("home")
        );
        patch(rt, host, r#"{"utilities":{"visible":false}}"#);
        assert!(!exists(rt, &group));
        assert!(exists(rt, &o.key("qat", "q")));
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, _)| k == "ribbon_action")
                .count(),
            1
        );
    });
}
#[test]
fn compact_menu_has_real_key_navigation_and_backstage_uses_its_own_badges() {
    test_app(305., |rt, host, _, ev| {
        let o = install(rt, host);
        assert!(exists(rt, &o.key("utility-open", "u")));
        assert!(!exists(rt, &o.key("utility", "us")));
        key(rt, Key::Function(10));
        key(rt, Key::Text("T".into()));
        key(rt, Key::Text("2".into()));
        assert!(
            exists(rt, &o.key("utility-entry", "us")),
            "disambiguated group KeyTip must open real menu"
        );
        key(rt, Key::Home);
        key(rt, Key::Down);
        key(rt, Key::Enter);
        assert_eq!(ev.borrow().last().unwrap().1["id"], "light");
        assert!(!exists(rt, &o.key("utility-entry", "us")));
        click(rt, &o.key("open", "file"));
        ev.borrow_mut().clear();
        let f = o.key("file-utilities", "u");
        assert!(exists(rt, &f));
        assert!(!exists(rt, &o.key("utility-open", "u")));
        key(rt, Key::Function(10));
        let badges = rt
            .elements()
            .iter()
            .filter(|e| !e.exiting && e.path.contains(&f))
            .filter_map(|e| e.text.clone())
            .collect::<Vec<_>>();
        assert!(
            badges.iter().any(|x| x == "T"),
            "File group tip must be exactly T: {badges:?}"
        );
        assert!(!badges.iter().any(|x| x == "T2"));
        key(rt, Key::Text("T".into()));
        assert!(is_focus(rt, &o.key("utility", "us")));
        key(rt, Key::Right);
        key(rt, Key::Enter);
        assert_eq!(ev.borrow().len(), 1);
        assert_eq!(ev.borrow()[0].1["id"], "light");
        assert_eq!(ev.borrow()[0].1["source"], "utilities");
        assert!(o.doc(&rt.state).unwrap().backstage.as_ref().unwrap().open);
        key(rt, Key::Escape);
        assert!(!o.doc(&rt.state).unwrap().backstage.as_ref().unwrap().open);
    });
}
#[test]
fn stale_open_rows_cannot_invoke_or_dismiss_a_new_session() {
    test_app(303., |rt, host, _, ev| {
        let o = install(rt, host);
        let open = o.key("utility-open", "u");
        let ul = o.key("utility-entry", "ul");
        click(rt, &open);
        let old = super::chrome_tests::held(rt, &ul);
        key(rt, Key::Escape);
        click(rt, &open);
        old(rt);
        assert!(ev.borrow().is_empty());
        assert!(exists(rt, &ul));
        patch(rt, host, r#"{"controls":[{"id":"light","enabled":false}]}"#);
        old(rt);
        assert!(ev.borrow().is_empty());
        patch(rt, host, r#"{"utilities":{"visible":false}}"#);
        assert!(!exists(rt, &ul));
        assert!(!exists(rt, &open));
        assert!(
            is_focus(rt, &o.key("tab", "home")),
            "hidden anchor needs a live fallback, got {:?}",
            rt.presented_focus_key()
        );
        patch(rt, host, r#"{"utilities":{"visible":true}}"#);
        assert!(!exists(rt, &ul));
        click(rt, &open);
        key(rt, Key::Escape);
        assert!(ev.borrow().is_empty());
    });
}

#[test]
fn resize_preserves_keyboard_ownership_without_stealing_document_focus() {
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host);
        // F10 enters the authored header, not a local test-only focus setter.
        key(rt, Key::Function(10));
        key(rt, Key::Text("T".into()));
        key(rt, Key::Text("2".into()));
        assert!(is_focus(rt, &o.key("utility", "us")));
        rt.set_viewport((340., 400.), 1.);
        frames(rt);
        assert!(
            is_focus(rt, &o.key("utility-open", "u")),
            "wide > compact: {:?}",
            rt.presented_focus_key()
        );
        key(rt, Key::Enter);
        assert!(exists(rt, &o.key("utility-entry", "ul")));
        rt.set_viewport((700., 400.), 1.);
        frames(rt);
        assert!(!exists(rt, &o.key("utility-entry", "ul")));
        assert!(
            is_focus(rt, &o.key("utility", "us")),
            "compact popup > wide: {:?}",
            rt.presented_focus_key()
        );
        assert!(ev.borrow().is_empty());
        let body = super::super::view::node_key(o.stamp, "Body");
        click(rt, &body);
        let before = rt.presented_focus_key().unwrap().to_string();
        rt.set_viewport((340., 400.), 1.);
        frames(rt);
        assert_eq!(rt.presented_focus_key(), Some(before.as_str()));
        rt.set_viewport((700., 400.), 1.);
        frames(rt);
        assert_eq!(rt.presented_focus_key(), Some(before.as_str()));
    });
}
#[test]
fn normal_and_file_occurrences_do_not_survive_scope_changes() {
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host);
        let k = o.key("utility", "ul");
        let ordinary = super::chrome_tests::held(rt, &k);
        click(rt, &o.key("open", "file"));
        ev.borrow_mut().clear();
        let in_file = super::chrome_tests::held(rt, &k);
        ordinary(rt);
        assert!(ev.borrow().is_empty());
        assert!(o.doc(&rt.state).unwrap().backstage.as_ref().unwrap().open);
        key(rt, Key::Escape);
        ev.borrow_mut().clear();
        in_file(rt);
        ordinary(rt);
        assert!(ev.borrow().is_empty());
        click(rt, &k);
        assert_eq!(ev.borrow().len(), 1);
        assert_eq!(ev.borrow()[0].1["source"], "utilities");
    });
}

#[test]
fn reentrant_edit_opening_another_mounts_file_fences_utility_at_the_window_boundary() {
    use crate::host::WINDOW_TEST_LOCK;
    use std::{
        cell::{Cell, RefCell},
        ffi::{c_char, c_void, CStr},
    };
    #[derive(Default)]
    struct Sink {
        host: Cell<*mut RuneHost>,
        result: Cell<Option<crate::Code>>,
        seen: RefCell<Vec<(String, String)>>,
    }
    extern "C" fn callback(
        user: *mut c_void,
        id: *const c_char,
        kind: *const c_char,
        _: *const c_char,
    ) {
        let sink = unsafe { &*(user.cast::<Sink>()) };
        let id = unsafe { CStr::from_ptr(id) }.to_string_lossy();
        let kind = unsafe { CStr::from_ptr(kind) }.to_string_lossy();
        sink.seen
            .borrow_mut()
            .push((id.to_string(), kind.to_string()));
        if id == "Body" && kind == "change" && sink.result.get().is_none() {
            let code = unsafe {
                crate::ribbon_ffi::rune_bridge_ribbon_patch_v1(
                    sink.host.get(),
                    c"A".as_ptr(),
                    c"{\"backstage\":{\"open\":true}}".as_ptr(),
                )
            };
            sink.result.set(Some(code));
        }
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut sink = Sink::default();
    let mut host = RuneHost::start(Some(callback), (&mut sink as *mut Sink).cast()).unwrap();
    sink.host.set(&mut host);
    let mut tree: UiNode = serde_json::from_value(
        json!({"name":"Root","kind":"form","w":700,"h":400,"children":[
            {"name":"B","kind":"ribbon","x":0,"y":0,"w":675,"h":132},
            {"name":"A","kind":"ribbon","x":0,"y":138,"w":0,"h":0},
            {"name":"Body","kind":"edit","x":10,"y":332,"w":220,"h":35,"text":"typed"},
            {"name":"Apply","kind":"button","x":247,"y":331,"w":70,"h":34,"text":"Apply"},
            {"name":"Studies","kind":"list","x":335,"y":188,"w":156,"h":162,"items":[{"key":"a","text":"First"},{"key":"b","text":"Second"}]}

        ]}),
    )
    .unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let model = Model::parse(XML).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        s.install_ribbon("A", model.clone())?;
        s.install_ribbon("B", model)
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let own = |id: &str| {
        Owner::new(
            id,
            snap.stamp,
            find_active(&snap.tree, id)
                .unwrap()
                .ribbon
                .as_ref()
                .unwrap(),
        )
    };
    let a = own("A");
    let b = own("B");
    let mut app =
        rune::AppSpec::without_init("Modal ownership", (700., 400.), super::super::view::view);
    app.poll = Some(super::super::poll);
    let mut rt = app
        .with_state(WindowState::from_snapshot(client.clone(), snap, None))
        .headless_runtime((700., 400.), rune::Env::new(true, 1.));
    frames(&mut rt);
    let old = super::chrome_tests::held(&mut rt, &b.key("utility", "ul"));
    rt.state
        .fields
        .get_mut("Body")
        .unwrap()
        .editor
        .text
        .push('!');
    old(&mut rt);
    // Retained test closures bypass Rune's input driver; present the state that
    // the real pointer-up event would invalidate.
    rt.update(|_, _| {});
    frames(&mut rt);
    assert_eq!(sink.result.get(), Some(crate::OK));
    assert_eq!(&*sink.seen.borrow(), &[("Body".into(), "change".into())]);
    assert_eq!(
        b.doc(&rt.state).unwrap().revision,
        b.revision,
        "B's revision alone cannot fence this reentrant cross-mount case"
    );
    assert_eq!(
        client.ribbon_chrome(
            b.stamp,
            "B",
            b.generation,
            b.revision,
            ChromeAction::UtilityInvoke {
                item_id: "ul".into(),
                in_file: false
            }
        ),
        Err(crate::STALE)
    );
    assert_eq!(rt.state.ribbon_ui.file_mount.as_deref(), Some("A"));
    assert!(
        exists(&rt, &a.key("file-utilities", "u")),
        "zero-size ribbon must still open a real window-level modal"
    );
    for _ in 0..15 {
        rt.frame(0.016);
    }
    click(&mut rt, &a.key("utility", "ul"));
    assert_eq!(
        sink.seen.borrow().last().unwrap(),
        &("A".into(), "ribbon_action".into())
    );
    // If an owner explicitly opens both Files, only the front mount exposes its modal children.
    host.change(|s| {
        s.patch_ribbon("B", r#"{"backstage":{"open":true}}"#)
            .map(|_| ())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    frames(&mut rt);
    assert!(!exists(&rt, &b.key("file-utilities", "u")));
    assert!(exists(&rt, &a.key("file-utilities", "u")));
    let rev = b.doc(&rt.state).unwrap().revision;
    assert_eq!(
        client.ribbon_chrome(
            b.stamp,
            "B",
            b.generation,
            rev,
            ChromeAction::UtilityInvoke {
                item_id: "ul".into(),
                in_file: true
            }
        ),
        Err(crate::STALE)
    );
    host.change(|s| {
        s.patch_ribbon("A", r#"{"backstage":{"open":false}}"#)
            .map(|_| ())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    frames(&mut rt);
    assert!(exists(&rt, &b.key("file-utilities", "u")));
    click(&mut rt, &b.key("utility", "ul"));
    assert_eq!(
        sink.seen.borrow().last().unwrap(),
        &("B".into(), "ribbon_action".into())
    );
    host.change(|s| {
        s.patch_ribbon("B", r#"{"backstage":{"open":false}}"#)
            .map(|_| ())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    frames(&mut rt);
    let doc_button =
        super::chrome_tests::held(&mut rt, &super::super::view::node_key(b.stamp, "Apply"));
    for is_select in [false, true] {
        sink.seen.borrow_mut().clear();
        sink.result.set(None);
        rt.state
            .fields
            .get_mut("Body")
            .unwrap()
            .editor
            .text
            .push('!');
        if is_select {
            assert!(
                !rt.state.select(b.stamp, "Studies", 1, "b"),
                "a delayed document List selection crossed the newly opened File"
            );
        } else {
            doc_button(&mut rt);
        }
        assert_eq!(
            &*sink.seen.borrow(),
            &[("Body".into(), "change".into())],
            "the ordinary document must not act through File"
        );
        host.change(|s| {
            s.patch_ribbon("A", r#"{"backstage":{"open":false}}"#)
                .map(|_| ())
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(&mut rt);
    }
    doc_button(&mut rt);
    assert_eq!(
        sink.seen.borrow().last().unwrap(),
        &("Apply".into(), "press".into())
    );
    assert!(rt.state.select(b.stamp, "Studies", 1, "b"));
    assert_eq!(
        sink.seen.borrow().last().unwrap(),
        &("Studies".into(), "select".into())
    );
}

#[test]
fn active_file_retires_only_the_document_tooltip_without_reviving_it_on_close() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        host.change(|s| {
            s.node("Body", false)?.overlay = Some(
                serde_json::from_value(
                    json!({"kind":"tooltip","body":"Document-only hovering hint"}),
                )
                .unwrap(),
            );
            s.show_overlay("Body", true, None)?;
            Ok(())
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        let shown = |rt: &rune::Runtime<WindowState>| {
            rt.elements()
                .iter()
                .any(|e| !e.exiting && e.text.as_deref() == Some("Document-only hovering hint"))
        };
        assert!(
            shown(rt),
            "the ordinary anchored tooltip was never actually presented"
        );
        patch(rt, host, r#"{"backstage":{"open":true}}"#);
        assert!(exists(rt, &o.key("backstage", "file")));
        assert!(
            !shown(rt),
            "a document tooltip was presented over the File dialog"
        );
        assert!(
            rt.state.snapshot.overlays.popup.is_none(),
            "the old tooltip session outlived its document pointer scope"
        );
        patch(rt, host, r#"{"backstage":{"open":false}}"#);
        assert!(!shown(rt));
        assert!(
            events.borrow().is_empty(),
            "silent owner operations emitted events"
        );
        // Fresh owner request works once File no longer covers the document.
        host.change_if(false, |s| s.show_overlay("Body", true, None))
            .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        assert!(shown(rt));
    });
}
