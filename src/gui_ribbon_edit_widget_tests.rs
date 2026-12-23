// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exercise the real Rune editor, keyboard, clipboard-free text path, and retained owner events.
use super::tests::{click, frames, key, test_app};
use super::*;
use crate::{host::RuneHost, ribbon::RibbonEdit};
const XML: &str = r#"<customUI><ribbon><tabs><tab id="t" label="Home" keytip="H"><group id="g" label="Editors">
<editBox id="e" label="Name" text="" width="76" onChange="Change" keytip="N"/>
<spinBox id="n" label="Count" min="-11" max="0" step="4" value="-11" width="72" onChange="CountChanged" keytip="Q"/>
<comboBox id="c" label="Choice" width="72" onChange="Choice"><item id="a" label="A"/><item id="b" label="B"/></comboBox>
<comboBox id="ro" editable="false" label="Read only" width="95" onChange="Picked"><item id="id1" label="First"/><item id="id2" label="Second"/></comboBox>
<button id="save" label="Save" onAction="Save" keytip="S"/>
</group></tab></tabs></ribbon></customUI>"#;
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
fn replace(rt: &mut rune::Runtime<WindowState>, s: &str) {
    rt.key(KeyEvent {
        key: Key::Text("a".into()),
        mods: rune::Mods {
            cmd: true,
            ctrl: true,
            ..Default::default()
        },
    });
    key(rt, Key::Text(s.to_owned()));
}
#[test]
fn edit_inline_commits_once_before_adjacent_save_and_never_commits_escape() {
    test_app(800., |rt, host, _, ev| {
        let o = install(rt, host);
        click(rt, &o.key("command", "e"));
        ev.borrow_mut().clear();
        key(rt, Key::Text("draft".into()));
        assert_eq!(
            edit_widgets::draft_state(&rt.state, &o.key("command", "e")).map(|d| d.0),
            Some("draft"),
            "after first typing, focus={:?}",
            rt.presented_focus_key()
        );
        assert!(ev.borrow().is_empty());
        key(rt, Key::Escape);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("")
        );
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("command", "e").as_str()),
            "after Escape"
        );
        key(rt, Key::Text("changed".into()));
        assert_eq!(
            edit_widgets::draft_state(&rt.state, &o.key("command", "e")).map(|d| d.0),
            Some("changed"),
            "after second typing, focus={:?}",
            rt.presented_focus_key()
        );
        click(rt, &o.key("command", "save"));
        let events = ev.borrow();
        assert_eq!(
            events.iter().map(|(k, _)| k.as_str()).collect::<Vec<_>>(),
            ["ribbon_change", "ribbon_action"]
        );
        assert_eq!(events[0].1["id"], "e");
        assert_eq!(events[1].1["id"], "save");
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["e"].text.as_deref(),
            Some("changed")
        );
    });
}
#[test]
fn spin_inline_validates_keeps_error_on_return_restores_on_blur_and_steps_terminal_max() {
    test_app(800., |rt, host, _, ev| {
        let o = install(rt, host);
        click(rt, &o.key("command", "n"));
        ev.borrow_mut().clear();
        replace(rt, "-");
        key(rt, Key::Enter);
        assert_eq!(o.doc(&rt.state).unwrap().controls["n"].value, Some(-11));
        assert!(ev.borrow().is_empty());
        assert!(
            edit_widgets::draft_state(&rt.state, &o.key("command", "n"))
                .unwrap()
                .1
        );
        key(rt, Key::Tab);
        assert!(ev.borrow().is_empty());
        click(rt, &o.key("command", "n"));
        key(rt, Key::Up);
        assert_eq!(o.doc(&rt.state).unwrap().controls["n"].value, Some(-7));
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("command", "n").as_str()),
            "after Up"
        );
        key(rt, Key::PageUp);
        assert_eq!(o.doc(&rt.state).unwrap().controls["n"].value, Some(0));
        click(rt, &o.key("down", "n"));
        assert_eq!(o.doc(&rt.state).unwrap().controls["n"].value, Some(-3));
        assert_eq!(ev.borrow().len(), 3);
    });
}
#[test]
fn inline_choice_distinguishes_free_text_and_stable_list_identity() {
    test_app(800., |rt, host, _, ev| {
        let o = install(rt, host);
        click(rt, &o.key("command", "ro"));
        ev.borrow_mut().clear();
        click(rt, &format!("{}-option-id2", o.key("combo", "ro")));
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["ro"].selected_index,
            Some(1)
        );
        click(rt, &o.key("command", "c"));
        key(rt, Key::Text("A".into()));
        key(rt, Key::Enter);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["c"].text.as_deref(),
            Some("A")
        );
        assert_eq!(o.doc(&rt.state).unwrap().controls["c"].selected_index, None);
        click(rt, &o.key("command", "c"));
        key(rt, Key::Down);
        click(rt, &format!("{}-option-a", o.key("combo", "c")));
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["c"].selected_index,
            Some(0)
        );
        assert_eq!(ev.borrow().len(), 3);
    });
}
#[test]
fn old_revision_cannot_commit_new_draft_or_dispatch_a_different_command() {
    test_app(800., |rt, host, _, ev| {
        let old = install(rt, host);
        click(rt, &old.key("command", "e"));
        key(rt, Key::Text("old text".into()));
        host.change(|s| {
            s.patch_ribbon("MainRibbon", r#"{"controls":[{"id":"e","text":"owner"}]}"#)
                .map(|_| ())
        })
        .unwrap();
        frames(rt);
        ev.borrow_mut().clear();
        let m = old.doc(&rt.state).unwrap();
        let now = Owner::new("MainRibbon", rt.state.snapshot.stamp, m);
        key(rt, Key::Text(" fresh".into()));
        let before = edit_widgets::draft_state(&rt.state, &now.key("command", "e"))
            .unwrap()
            .0
            .to_owned();
        assert_eq!(
            edit_widgets::action_revision(&mut rt.state, &old, "save"),
            None
        );
        assert!(ev.borrow().is_empty());
        assert_eq!(
            edit_widgets::draft_state(&rt.state, &now.key("command", "e"))
                .unwrap()
                .0,
            before
        );
        assert!(now
            .doc(&rt.state)
            .unwrap()
            .validate_edit("e", &RibbonEdit::Text("anything".into()))
            .is_ok());
    });
}

#[test]
fn unavailable_font_has_a_name_value_and_explanation_and_selects_only_legal_families() {
    test_app(800., |rt, host, _, events| {
        const DOC: &str = r#"<customUI><ribbon><tabs><tab id="home"><group id="fonts" label="Fonts">
        <fontComboBox id="font" label="" tooltip="Document font" text="Missing123" width="160" maxLength="12" onChange="Font"/>
        <fontComboBox id="restricted" label="One character" width="105" maxLength="1"/>
        </group></tab></tabs></ribbon></customUI>"#;
        let mut m = Model::parse(DOC).unwrap();
        // Keep this deterministic on CI without a desktop font collection. Actual public
        // Win64/UIA + Linux/X11 tests exercise the separately resolved native catalogue.
        m.fonts = crate::ribbon::FontCatalog::from_names([
            ("UI Sans".into(), false),
            ("Private Test".into(), true),
            ("Very Long Unusable Name".into(), false),
        ])
        .unwrap();
        host.change(move |s| s.install_ribbon("MainRibbon", m))
            .unwrap();
        frames(rt);
        let ss = &rt.state.snapshot;
        let o = Owner::new(
            "MainRibbon",
            ss.stamp,
            find_active(&ss.tree, "MainRibbon")
                .unwrap()
                .ribbon
                .as_ref()
                .unwrap(),
        );
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["font"].font_available,
            Some(false)
        );
        let restriction = rt
            .elements()
            .into_iter()
            .find(|e| e.key.as_deref() == Some(o.key("open", "restricted").as_str()))
            .unwrap();
        assert!(restriction.disabled && !restriction.focusable);
        let field = rt
            .elements()
            .into_iter()
            .find(|e| e.key.as_deref() == Some(o.key("command", "font").as_str()))
            .unwrap();
        assert_eq!(field.role, "textbox");
        assert_eq!(field.label.as_deref(), Some("Document font"));
        #[cfg(windows)]
        {
            let at = rt.accessibility_tree();
            assert!(at.nodes.iter().any(|(_, n)| n.value() == Some("Missing123")
                && n.description() == Some("Font family is not available on this host")
                && n.invalid().is_some()));
        }
        click(rt, &o.key("command", "font"));
        events.borrow_mut().clear();
        key(rt, Key::Down);
        let option = |name: &str| format!("{}-option-{name}", o.key("combo", "font"));
        assert!(rt.elements().iter().any(|e| e.key.as_deref()
            == Some(option("Very Long Unusable Name").as_str())
            && e.disabled));
        let old_font = retain_native_option(rt, &option("Private Test"));
        key(rt, Key::Escape);
        click(rt, &o.key("command", "font"));
        key(rt, Key::Down);
        old_font(rt);
        assert!(
            events.borrow().is_empty(),
            "previous Font Combo open cannot select into its successor"
        );
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["font"].text.as_deref(),
            Some("Missing123")
        );
        assert!(rt.elements().iter().any(|e| !e.exiting
            && !e.inert
            && e.key.as_deref() == Some(option("Private Test").as_str())));
        click(rt, &option("Private Test"));
        let c = &o.doc(&rt.state).unwrap().controls["font"];
        assert_eq!(c.text.as_deref(), Some("Private Test"));
        assert_eq!(c.font_source, Some("private"));
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(events.borrow()[0].0, "ribbon_change");
    });
}
#[test]
fn adjacent_spin_click_and_readonly_combo_preserve_both_actions_in_order() {
    test_app(800., |rt, host, _, events| {
        let o = install(rt, host);
        click(rt, &o.key("command", "e"));
        key(rt, Key::Text("A".into()));
        events.borrow_mut().clear();
        click(rt, &o.key("up", "n"));
        assert_eq!(
            events
                .borrow()
                .iter()
                .map(|(_, j)| j["id"].as_str().unwrap())
                .collect::<Vec<_>>(),
            ["e", "n"]
        );
        click(rt, &o.key("command", "e"));
        key(rt, Key::Text("B".into()));
        events.borrow_mut().clear();
        click(rt, &o.key("command", "ro"));
        click(rt, &format!("{}-option-id2", o.key("combo", "ro")));
        assert_eq!(
            events
                .borrow()
                .iter()
                .map(|(_, j)| j["id"].as_str().unwrap())
                .collect::<Vec<_>>(),
            ["e", "ro"]
        );
    });
}

/// Retain the mounted Rune Kit option handler, including its original inner and outer
/// popup scopes, then replay it through the real type-erased runtime driver.
fn retain_native_option(
    rt: &mut rune::Runtime<WindowState>,
    option: &str,
) -> impl Fn(&mut rune::Runtime<WindowState>) + use<> {
    let path = rt
        .elements()
        .into_iter()
        .find(|e| !e.exiting && !e.inert && e.key.as_deref() == Some(option))
        .expect("visible interactive Kit choice")
        .path;
    let tree = &rt.core().tree;
    let old = tree
        .node_by_id(tree.id_of_path(&path).unwrap())
        .unwrap()
        .handlers
        .on_press
        .clone()
        .expect("native option must dispatch");
    move |rt| {
        use rune::runtime::AppDriver;
        let mut tx = Tx::default();
        let (_, mut app) = rt.split_mut();
        old(app.states(), &mut tx);
        frames(rt);
    }
}
#[test]
fn retained_native_option_cannot_choose_or_dismiss_a_closed_or_reopened_picker() {
    // Capture the actual handler mounted by Rune Kit. A reference to a control or
    // a synthetic call to ribbon_edit would not exercise the Kit close-before-select path.
    for reopen in [true, false] {
        test_app(800., |rt, host, _, events| {
            let o = install(rt, host);
            let trigger = o.key("command", "ro");
            let option = format!("{}-option-id2", o.key("combo", "ro"));
            click(rt, &trigger);
            let deliver_old = retain_native_option(rt, &option);
            key(rt, Key::Escape);
            // The retained tree may still contain outgoing, animating rows. Inspect
            // the active picker and its live (not exiting) row, not raw key presence.
            let shown = |rt: &mut rune::Runtime<WindowState>| {
                rt.elements()
                    .iter()
                    .any(|e| !e.exiting && !e.inert && e.key.as_deref() == Some(option.as_str()))
            };
            assert!(!shown(rt), "Escape left an interactive option");
            if reopen {
                click(rt, &trigger);
            }
            assert_eq!(shown(rt), reopen);
            events.borrow_mut().clear();
            let before = o.doc(&rt.state).unwrap().revision;
            deliver_old(rt);
            assert!(
                events.borrow().is_empty(),
                "old inner popup delivered action (reopen={reopen})"
            );
            assert_eq!(o.doc(&rt.state).unwrap().revision, before);
            assert_eq!(
                o.doc(&rt.state).unwrap().controls["ro"].selected_index,
                None
            );
            assert_eq!(shown(rt), reopen, "old option changed current popup");
            if !reopen {
                click(rt, &trigger);
            }
            click(rt, &option);
            assert_eq!(
                o.doc(&rt.state).unwrap().controls["ro"].selected_index,
                Some(1)
            );
            assert_eq!(events.borrow().len(), 1);
        });
    }
}
