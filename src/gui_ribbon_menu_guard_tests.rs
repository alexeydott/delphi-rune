// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::host::ViewStamp;

fn make_popup(root: &str) -> Popup {
    Popup {
        owner: Owner {
            mount: "Tools".into(),
            stamp: ViewStamp::default(),
            generation: 1,
            revision: 1,
        },
        session: Rc::new(()),
        level_session: Rc::new(()),
        overlay_token: 0,
        overlay_mark: 0,
        id: root.into(),
        path: Vec::new(),
        keytips: true,
        prefix: String::new(),
        managed:None,
    }
}

#[test]
fn old_root_close_and_delayed_submenu_cannot_touch_a_new_session_or_another_parent() {
    let a = make_popup("A");
    let g = Gate::new(&a);
    let mut loc = Local {
        popup: Some(a),
        ..Default::default()
    };
    assert!(g.change_path(loc.popup.as_mut().unwrap(), "a1", true));
    let branch = g.child("a1");
    assert!(branch.change_path(loc.popup.as_mut().unwrap(), "a11", true));
    // Dismiss a1, open a sibling. A late a11 action/expand cannot enter b1.
    assert!(g.change_path(loc.popup.as_mut().unwrap(), "b1", true));
    assert!(!branch.change_path(loc.popup.as_mut().unwrap(), "a11", true));
    assert!(!branch.dismiss(&mut loc));
    assert_eq!(loc.popup.as_ref().unwrap().path, ["b1"]);
    assert!(!g.change_path(loc.popup.as_mut().unwrap(), "a1", false));
    for root in ["B", "A"] {
        loc.popup = Some(make_popup(root));
        assert!(!g.at(loc.popup.as_ref().unwrap()));
        assert!(!g.change_path(loc.popup.as_mut().unwrap(), "a1", true));
        assert!(!g.dismiss(&mut loc));
        assert!(!same_session(Some(&g.session), loc.popup.as_ref()));
        assert_eq!(loc.popup.as_ref().unwrap().id, root);
        assert!(loc.popup.as_ref().unwrap().path.is_empty());
    }
}

#[test]
fn empty_separators_and_hidden_choices_have_no_mnemonics_but_static_disabled_rows_remain_visible() {
    let xml = r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
    <tab id="t"><group id="empty"><separator id="s"/></group>
    <group id="g"><dropDown id="d"><item id="x" label="Hidden" visible="false"/></dropDown>
    <menu id="m"><menuSeparator id="ms"/></menu>
    <menu id="info"><button id="why" label="Not installed" enabled="false"/></menu></group></tab>
    </tabs></ribbon></customUI>"#;
    let m = Model::parse(xml).unwrap();
    let hints = |m: &Model, group: &str, tier: Tier| {
        let mut h = Vec::new();
        group_hints(&mut h, m, &m.controls[group], tier);
        h.into_iter().map(|x| x.id).collect::<Vec<_>>()
    };
    assert!(hints(&m, "empty", Tier::Collapsed).is_empty());
    assert_eq!(hints(&m, "g", Tier::Full), ["info"]);
    let m = m
        .patched(r#"{"controls":[{"id":"d","items":[{"id":"x","label":"Ready"}]}]}"#)
        .unwrap();
    assert_eq!(hints(&m, "g", Tier::Full), ["d", "info"]);
}

#[test]
fn explicit_menu_tip_survives_split_parent_inference_and_explicit_alias() {
    let xml = r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
    <tab id="t"><group id="g"><splitButton id="s" label="Paste" keytip="M"><button id="p"/>
    <menu id="menu" label="Options" keytip="Z"><button id="opt"/></menu></splitButton></group></tab>
    </tabs></ribbon></customUI>"#;
    for (xml, wanted) in [
        (xml.to_owned(), "Z"),
        (xml.replace(" keytip=\"M\"", ""), "Z"),
        (xml.replace(" keytip=\"Z\"", ""), "M"),
        (
            xml.replace(" keytip=\"M\"", "")
                .replace(" keytip=\"Z\"", ""),
            "O",
        ),
    ] {
        let m = Model::parse(&xml).unwrap();
        let mut h = Vec::new();
        group_hints(&mut h, &m, &m.controls["g"], Tier::Full);
        assert_eq!(h.iter().find(|x| x.id == "menu").unwrap().tip, wanted);
    }
}

#[test]
fn actual_patched_child_key_and_stale_choice_are_routed_only_from_current_popup() {
    use super::super::tests::{frames, key, test_app};
    test_app(675., |rt, host, o, events| {
        rt.update(|s, _| {
            toggle_menu(s, o, "color");
            let old = Gate::new(s.ribbon_ui.popup.as_ref().unwrap());
            toggle_menu(s, o, "pasteAs");
            assert!(!old.select(s, o, "color", Some(1)));
            assert_eq!(s.ribbon_ui.popup.as_ref().unwrap().id, "pasteAs");
            toggle_menu(s, o, "color");
            assert!(!old.select(s, o, "color", Some(1)));
            let active = Gate::new(s.ribbon_ui.popup.as_ref().unwrap());
            assert!(active.select(s, o, "color", Some(1)));
            assert!(s.ribbon_ui.popup.is_none());
        });
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(k, _)| k == "ribbon_action")
                .count(),
            1
        );
        // Patch just the menu half, not the split's existing explicit M shortcut.
        host.change(|state| {
            state
                .patch_ribbon(
                    "MainRibbon",
                    r#"{"controls":[{"id":"pasteAs","keytip":"Z"},{"id":"color","items":[]}]}"#,
                )
                .map(|_| ())
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        let empty_key = o.key("command", "color");
        assert!(rt
            .elements()
            .iter()
            .any(|e| !e.exiting && e.key.as_deref() == Some(&empty_key) && e.disabled));
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("c".into()));
        assert!(
            rt.state.ribbon_ui.popup.is_none(),
            "empty list must not open"
        );
        key(rt, Key::Text("z".into()));
        assert_eq!(
            rt.state.ribbon_ui.popup.as_ref().map(|p| p.id.as_str()),
            Some("pasteAs")
        );
        for c in ["n", "x", "t", "x"] {
            key(rt, Key::Text(c.into()));
        }
        assert_eq!(events.borrow().last().unwrap().1["id"], "plain");
        assert!(rt.state.ribbon_ui.popup.is_none());
    });
}
