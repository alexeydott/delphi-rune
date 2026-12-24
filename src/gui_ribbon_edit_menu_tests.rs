// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual retained Rune routing, including nested native text controls and
//! their list portals. No pseudo-dispatch to Delphi stands in for typing,
//! pointer focus, selection, submit, or native composition in these tests.
use super::super::tests::{click, frames, key, test_app};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use std::cell::{Cell, RefCell};
use std::ffi::{c_char, c_void, CStr};

const DOCUMENT: &str = r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Fields" keytip="G">
<button id="save" label="Save" keytip="S" onAction="Save"/>
<editBox id="e" label="Name" text="" width="140" keytip="E" onChange="Edited"/>
<editBox id="one" label="One scalar" text="" maxLength="1" keytip="U" onChange="Unicode"/>
<comboBox id="c" label="Choice" editable="true" keytip="C" onChange="Changed">
<item id="first" label="duplicate"/><item id="second" label="duplicate"/>
</comboBox>
<spinBox id="n" label="Count" min="-10" max="10" keytip="N"/>
</group></tab></tabs></ribbon></customUI>"#;

fn put(rt: &mut rune::Runtime<WindowState>, host: &RuneHost) -> Owner {
    put_xml(rt, host, DOCUMENT)
}
fn put_xml(rt: &mut rune::Runtime<WindowState>, host: &RuneHost, xml: &str) -> Owner {
    let model = Model::parse(xml).unwrap();
    host.change(move |st| st.install_ribbon("MainRibbon", model))
        .unwrap();
    frames(rt);
    let doc = find_active(&rt.state.snapshot.tree, "MainRibbon")
        .unwrap()
        .ribbon
        .as_ref()
        .unwrap();
    Owner::new("MainRibbon", rt.state.snapshot.stamp, doc)
}

#[test]
fn collapsed_real_editor_keeps_sibling_mnemonic_letters_for_click_and_keytip_focus() {
    for keyboard in [false, true] {
        test_app(86., |rt, host, _, events| {
            let o = put(rt, host);
            if keyboard {
                key(rt, Key::Function(10));
                for letter in ["h", "g", "e"] {
                    key(rt, Key::Text(letter.into()));
                }
            } else {
                click(rt, &o.key("command", "g"));
                click(rt, &o.key("command", "e"));
            }
            assert_eq!(
                rt.presented_focus_key(),
                Some(o.key("command", "e").as_str())
            );
            events.borrow_mut().clear();
            key(rt, Key::Text("s".into()));
            assert!(
                events.borrow().is_empty(),
                "typing the Save mnemonic must neither save nor commit"
            );
            assert_eq!(
                o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
                Some("")
            );
            key(rt, Key::Enter);
            assert_eq!(
                o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
                Some("s")
            );
            assert_eq!(events.borrow().len(), 1);
            assert_eq!(events.borrow()[0].0, "ribbon_change");
            assert_eq!(events.borrow()[0].1["id"], "e");
        });
    }
}
#[test]
fn explicitly_opened_pure_command_menu_preserves_native_label_typeahead() {
    let xml = r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H">
      <group id="g" label="Actions"><menu id="file" label="File" keytip="F">
      <button id="open" label="Open document" keytip="A" onAction="Open"/>
      <button id="quit" label="Quit" keytip="Z" onAction="Quit"/>
      </menu></group></tab></tabs></ribbon></customUI>"#;
    test_app(675., |rt, host, _, events| {
        let o = put_xml(rt, host, xml);
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("f".into()));
        let pop = rt.state.ribbon_ui.popup.as_ref().unwrap();
        assert_eq!(pop.id, "file");
        assert!(pop.keytips);
        events.borrow_mut().clear();
        // Q is deliberately NOT a KeyTip. The Kit's native typeahead should
        // move focus to "Quit" without firing its action or closing the menu.
        key(rt, Key::Text("q".into()));
        assert!(events.borrow().is_empty());
        assert!(rt.state.ribbon_ui.popup.is_some());
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("entry", "quit").as_str())
        );
        key(rt, Key::Enter);
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(events.borrow()[0].0, "ribbon_action");
        assert_eq!(events.borrow()[0].1["id"], "quit");
    });
}
#[test]
fn first_editor_does_not_swallow_armed_popup_keytips_or_lose_normal_typing() {
    // When the real Menu mounts, its first focusable row is auto-focused.
    // KeyTip input must still work even when that row is itself a TextEdit.
    let xml = DOCUMENT.replace(
        r#"<button id="save" label="Save" keytip="S" onAction="Save"/>"#,
        "",
    );
    for (letter, id) in [("e", "e"), ("u", "one")] {
        test_app(86., |rt, host, _, events| {
            let o = put_xml(rt, host, &xml);
            key(rt, Key::Function(10));
            key(rt, Key::Text("h".into()));
            key(rt, Key::Text("g".into()));
            assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
            events.borrow_mut().clear();
            key(rt, Key::Text("z".into())); // no such tip: never leak into the first field
            assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
            key(rt, Key::Text(letter.into()));
            assert_eq!(
                rt.presented_focus_key(),
                Some(o.key("command", id).as_str())
            );
            assert!(!rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
            assert!(events.borrow().is_empty());
            // After adopting the field the very same key is ordinary text,
            // not a second invocation and not a character from the earlier tip.
            key(rt, Key::Text("e".into()));
            key(rt, Key::Enter);
            assert_eq!(events.borrow().len(), 1);
            let d = o.doc(&rt.state).unwrap();
            assert_eq!(events.borrow()[0].1["id"], id);
            assert_eq!(d.controls[id].text.as_deref(), Some("e"));
            if id != "e" {
                assert_eq!(d.controls["e"].text.as_deref(), Some(""));
            }
        });
    }
}
#[test]
fn first_editor_pointer_or_tab_adopts_plain_typing_in_armed_group() {
    let xml = DOCUMENT.replace(
        r#"<button id="save" label="Save" keytip="S" onAction="Save"/>"#,
        "",
    );
    for pointer in [true, false] {
        test_app(86., |rt, host, _, events| {
            let o = put_xml(rt, host, &xml);
            key(rt, Key::Function(10));
            key(rt, Key::Text("h".into()));
            key(rt, Key::Text("g".into()));
            events.borrow_mut().clear();
            let id = if pointer {
                // In particular a click on the already auto-focused control
                // is a handoff without any FocusChanged event.
                click(rt, &o.key("command", "e"));
                "e"
            } else {
                key(rt, Key::Tab);
                "one"
            };
            assert_eq!(
                rt.presented_focus_key(),
                Some(o.key("command", id).as_str())
            );
            assert!(!rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
            key(rt, Key::Text("n".into())); // would otherwise focus the SpinBox
            assert!(events.borrow().is_empty());
            key(rt, Key::Enter);
            assert_eq!(events.borrow().len(), 1);
            assert_eq!(events.borrow()[0].1["id"], id);
            assert_eq!(
                o.doc(&rt.state).unwrap().controls[id].text.as_deref(),
                Some("n")
            );
        });
    }
}
#[test]
fn armed_empty_keytip_prefix_does_not_erase_first_editor_but_adopted_backspace_works() {
    let xml = DOCUMENT
        .replace(
            r#"<button id="save" label="Save" keytip="S" onAction="Save"/>"#,
            "",
        )
        .replace(
            r#"id="e" label="Name" text="""#,
            r#"id="e" label="Name" text="keep""#,
        );
    test_app(86., |rt, host, _, events| {
        let o = put_xml(rt, host, &xml);
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("g".into()));
        assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        events.borrow_mut().clear();
        // Cover both possible positions of the initial caret/selection.
        key(rt, Key::Backspace);
        key(rt, Key::Delete);
        assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        key(rt, Key::Text("e".into()));
        assert!(!rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        key(rt, Key::End);
        key(rt, Key::Backspace);
        key(rt, Key::Enter);
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("kee")
        );
    });
}
#[test]
fn first_editor_direct_ime_commit_adopts_the_field_without_a_keydown() {
    let xml = DOCUMENT.replace(
        r#"<button id="save" label="Save" keytip="S" onAction="Save"/>"#,
        "",
    );
    test_app(86., |rt, host, _, events| {
        let o = put_xml(rt, host, &xml);
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("g".into()));
        assert!(rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        events.borrow_mut().clear();
        // OS text services can commit directly, with no preceding KeyEvent.
        rt.ime(rune::Ime::Commit("\u{1f4a1}".into()));
        frames(rt);
        assert!(!rt.state.ribbon_ui.popup.as_ref().unwrap().keytips);
        key(rt, Key::Text("n".into()));
        assert!(events.borrow().is_empty());
        key(rt, Key::Enter);
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(events.borrow()[0].1["id"], "e");
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("\u{1f4a1}n")
        );
    });
}
#[test]
fn collapsed_ime_composition_owns_return_and_escape_and_enforces_one_unicode_scalar() {
    test_app(86., |rt, host, _, events| {
        let o = put(rt, host);
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "one"));
        events.borrow_mut().clear();
        // Runtime key events during preedit must not close the group or submit
        // old text. The input method itself subsequently ends its composition.
        for keycode in [Key::Enter, Key::Escape] {
            rt.ime(rune::Ime::Preedit("\u{306b}".into(), None, vec![]));
            frames(rt);
            assert!(rt.focused_preedit().is_some());
            key(rt, keycode);
            assert!(events.borrow().is_empty());
            assert!(rt.state.ribbon_ui.popup.is_some());
            assert_eq!(
                rt.presented_focus_key(),
                Some(o.key("command", "one").as_str())
            );
            rt.ime(rune::Ime::Preedit(String::new(), None, vec![]));
            frames(rt);
        }
        rt.ime(rune::Ime::Commit("\u{1f4a1}".into()));
        frames(rt);
        key(rt, Key::Text("x".into()));
        assert!(events.borrow().is_empty());
        key(rt, Key::Enter);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["one"].text.as_deref(),
            Some("\u{1f4a1}")
        );
        assert_eq!(events.borrow().len(), 1);
    });
}
#[test]
fn collapsed_combo_nested_portal_clicks_stable_duplicate_without_intermediate_draft_commit() {
    test_app(86., |rt, host, _, events| {
        let o = put(rt, host);
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "c"));
        events.borrow_mut().clear();
        // Use text shared by both suggestions so filtering does not exclude either.
        key(rt, Key::Text("dup".into()));
        let anchor = o.key("combo", "c");
        let row = format!("{anchor}-option-second");
        if !rt
            .elements()
            .iter()
            .any(|e| !e.exiting && e.key.as_deref() == Some(&row))
        {
            click(rt, &format!("{anchor}-trigger"));
        }
        click(rt, &row);
        let doc = o.doc(&rt.state).unwrap();
        assert_eq!(doc.controls["c"].text.as_deref(), Some("duplicate"));
        assert_eq!(
            doc.controls["c"].selected_index,
            Some(1),
            "row identity is not its duplicate caption"
        );
        let e = events.borrow();
        assert_eq!(
            e.len(),
            1,
            "arrow/list focus must not commit the provisional free text: {e:?}"
        );
        assert_eq!(e[0].0, "ribbon_change");
        assert_eq!(e[0].1["item_id"], "second");
    });
}

#[test]
fn collapsed_tab_blur_commits_once_escape_cancels_and_one_click_preserves_order() {
    test_app(86., |rt, host, _, events| {
        let o = put(rt, host);
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "e"));
        events.borrow_mut().clear();
        key(rt, Key::Text("a".into()));
        key(rt, Key::Tab);
        assert!(
            rt.state.ribbon_ui.popup.is_some(),
            "Tab should advance between real controls"
        );
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("command", "one").as_str()),
            "Tab reaches the next real editable field inside the collapsed group",
        );
        rt.key(KeyEvent {
            key: Key::Tab,
            mods: rune::Mods {
                shift: true,
                ..Default::default()
            },
        });
        frames(rt);
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("command", "e").as_str()),
            "Shift+Tab reverses the same live order"
        );
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("a")
        );
        assert_eq!(
            events.borrow().len(),
            1,
            "Enter/blur must not echo the same commit"
        );
        click(rt, &o.key("command", "one"));
        key(rt, Key::Text("q".into()));
        key(rt, Key::Escape);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["one"].text.as_deref(),
            Some("")
        );
        assert_eq!(events.borrow().len(), 1);
        assert!(
            rt.state.ribbon_ui.popup.is_some(),
            "cancel the active edit before closing the menu"
        );
        key(rt, Key::Escape);
        assert!(
            rt.state.ribbon_ui.popup.is_none(),
            "a second Escape dismisses the group once the edit is pristine"
        );
        assert_eq!(events.borrow().len(), 1);
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "e"));
        key(rt, Key::Text("b".into()));
        events.borrow_mut().clear();
        // One genuinely captured click, not a second click on a freshly built row.
        click(rt, &o.key("entry", "save"));
        let events = events.borrow();
        assert_eq!(
            events.iter().map(|(k, _)| k.as_str()).collect::<Vec<_>>(),
            ["ribbon_change", "ribbon_action"]
        );
        assert_eq!(events[0].1["id"], "e");
        assert_eq!(events[1].1["id"], "save");
        assert!(!o.doc(&rt.state).unwrap().controls["e"]
            .text
            .as_deref()
            .unwrap()
            .is_empty());
    });
}

#[test]
fn old_menu_session_at_same_revision_cannot_flush_new_live_editor() {
    test_app(86., |rt, host, _, events| {
        let o = put(rt, host);
        click(rt, &o.key("command", "g"));
        let old = Gate::new(rt.state.ribbon_ui.popup.as_ref().unwrap());
        key(rt, Key::Escape);
        assert!(rt.state.ribbon_ui.popup.is_none());
        click(rt, &o.key("command", "g"));
        let new = Gate::new(rt.state.ribbon_ui.popup.as_ref().unwrap());
        assert!(!old.same_scope(&new));
        assert!(new.same_scope(&new.clone()));
        assert!(!new.child("a").same_scope(&new.child("b")));
        let rev = o.doc(&rt.state).unwrap().revision;
        click(rt, &o.key("command", "e"));
        events.borrow_mut().clear();
        key(rt, Key::Text("x".into()));
        assert!(
            !old.select(&mut rt.state, &o, "save", None),
            "a retained row from an old popup cannot flush the current draft or command"
        );
        assert_eq!(rev, o.doc(&rt.state).unwrap().revision);
        assert!(events.borrow().is_empty());
        assert!(new.current(&rt.state.ribbon_ui));
        key(rt, Key::Enter);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("x")
        );
        assert_eq!(events.borrow().len(), 1);
    });
}

#[derive(Default)]
struct ReloadSink {
    host: Cell<*mut RuneHost>,
    callback_status: Cell<Option<crate::Code>>,
    kinds: RefCell<Vec<String>>,
}
extern "C" fn reload_on_commit(
    user: *mut c_void,
    _id: *const c_char,
    kind: *const c_char,
    _payload: *const c_char,
) {
    // All callback inputs are synchronous and owned by this test. Never unwind
    // through the production C callback when reporting failure.
    if user.is_null() || kind.is_null() {
        return;
    }
    let sink = unsafe { &*(user.cast::<ReloadSink>()) };
    let name = unsafe { CStr::from_ptr(kind) }.to_string_lossy();
    sink.kinds.borrow_mut().push(name.to_string());
    if name == "ribbon_change" && !sink.host.get().is_null() && sink.callback_status.get().is_none()
    {
        let new=c"<customUI><ribbon><tabs><tab id='home'><group id='g'><button id='save' onAction='NewSave'/><editBox id='e' text='New document'/></group></tab></tabs></ribbon></customUI>";
        let code = unsafe {
            crate::ribbon_ffi::rune_bridge_ribbon_load_v1(
                sink.host.get(),
                c"MainRibbon".as_ptr(),
                new.as_ptr(),
            )
        };
        sink.callback_status.set(Some(code));
    }
}
#[test]
fn reentrant_edit_callback_reimports_and_retires_old_collapsed_popup_and_gated_save() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut sink = ReloadSink::default();
    let mut host = RuneHost::start(
        Some(reload_on_commit),
        (&mut sink as *mut ReloadSink).cast(),
    )
    .unwrap();
    sink.host.set(&mut host);
    let mut tree:UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":700,"h":400,"children":[{"name":"MainRibbon","kind":"ribbon","x":10,"y":12,"w":86,"h":132}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let model = Model::parse(DOCUMENT).unwrap();
    host.change(move |st| {
        st.replace_tree(tree);
        st.install_ribbon("MainRibbon", model)
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let original = Owner::new(
        "MainRibbon",
        snap.stamp,
        find_active(&snap.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap(),
    );
    let mut app = rune::AppSpec::without_init(
        "Ribbon reentrant popup",
        (700., 400.),
        super::super::super::view::view,
    );
    app.poll = Some(super::super::super::poll);
    let state = WindowState::from_snapshot(client, snap, None);
    let mut rt = app
        .with_state(state)
        .headless_runtime((700., 400.), rune::Env::new(true, 1.));
    frames(&mut rt);
    click(&mut rt, &original.key("command", "g"));
    let old_gate = Gate::new(rt.state.ribbon_ui.popup.as_ref().unwrap());
    click(&mut rt, &original.key("command", "e"));
    key(&mut rt, Key::Text("s".into()));
    assert!(sink.kinds.borrow().is_empty());
    click(&mut rt, &original.key("entry", "save"));
    frames(&mut rt);
    assert_eq!(sink.callback_status.get(), Some(crate::OK));
    assert!(original.doc(&rt.state).is_none());
    assert!(rt.state.ribbon_ui.popup.is_none());
    assert!(
        !old_gate.select(&mut rt.state, &original, "save", None),
        "a late captured row cannot call a new command that reused the same XML ID"
    );
    assert_eq!(&*sink.kinds.borrow(), &["ribbon_change"]);
    let doc = find_active(&rt.state.snapshot.tree, "MainRibbon")
        .unwrap()
        .ribbon
        .as_ref()
        .unwrap();
    assert_eq!(doc.controls["e"].text.as_deref(), Some("New document"));
}

#[test]
fn collapsed_keytips_do_not_offer_an_empty_readonly_combobox() {
    let xml=DOCUMENT.replace("<spinBox", r#"<comboBox id="ro" editable="false" label="Read only" keytip="R"/><comboBox id="free" editable="true" label="Free" keytip="Z"/><spinBox"#);
    let doc = Model::parse(&xml).unwrap();
    let hints = level_hints(&doc, &doc.controls["g"], None);
    assert!(!hints.iter().any(|h| h.id == "ro"));
    assert!(hints.iter().any(|h| h.id == "free" && h.tip == "Z"));
}

#[test]
fn outside_press_closes_the_real_popup_and_commits_only_a_valid_draft() {
    test_app(86., |rt, host, _, events| {
        let o = put(rt, host);
        let outside = |rt: &mut rune::Runtime<WindowState>| {
            // Fixed headless client is 700x400; both coordinates are outside
            // the 86-DIP ribbon and its bounded, left-anchored menu.
            rt.pointer_move(650., 360.);
            rt.pointer_down(650., 360.);
            rt.pointer_up(650., 360.);
            frames(rt);
            assert!(rt.state.ribbon_ui.popup.is_none());
        };
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "e"));
        events.borrow_mut().clear();
        key(rt, Key::Text("outside".into()));
        outside(rt);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("outside")
        );
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(events.borrow()[0].0, "ribbon_change");
        assert_eq!(events.borrow()[0].1["id"], "e");
        click(rt, &o.key("command", "g"));
        click(rt, &o.key("command", "n"));
        let before = o.doc(&rt.state).unwrap().controls["n"].value;
        events.borrow_mut().clear();
        key(rt, Key::Text("x".into()));
        outside(rt);
        assert_eq!(o.doc(&rt.state).unwrap().controls["n"].value, before);
        assert!(
            events.borrow().is_empty(),
            "invalid blur must restore, never clamp or emit"
        );
    });
}
