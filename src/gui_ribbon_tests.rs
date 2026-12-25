// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::super::{poll, view, WindowState};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

const XML: &str = r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
<tab id="home" label="Home" keytip="H"><group id="format" label="Format" keytip="G">
<button id="save" label="Save" size="large" imageMso="FileSave" keytip="S" onAction="Save"/>
<toggleButton id="bold" label="Bold" keytip="B" onAction="Toggle"/>
<dropDown id="color" label="Color" keytip="C" onAction="Choose"><item id="red" label="Red"/><item id="green" label="Green"/></dropDown>
<splitButton id="split" keytip="M"><button id="paste" label="Paste" onAction="Paste"/><menu id="pasteAs" label="Paste as"><menu id="nested" label="Nested" keytip="NX"><button id="plain" label="Plain text" keytip="TX" onAction="PastePlain"/></menu></menu></splitButton>
</group></tab><tab id="view" label="View" keytip="V"><group id="other" label="View"><button id="zoom" label="Zoom"/><splitButton id="largeSplit" keytip="E" size="large"><button id="bigPrint" label="Print preview" imageMso="FilePrintPreview"/><menu id="bigOptions" label="Print options"><button id="selectedPrint" label="Selection only"/></menu></splitButton></group></tab>
</tabs></ribbon></customUI>"#;
pub(super) type Events = RefCell<Vec<(String, Value)>>;
extern "C" fn record(
    user: *mut c_void,
    _id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    unsafe {
        let events = &*user.cast::<Events>();
        events.borrow_mut().push((
            CStr::from_ptr(kind).to_string_lossy().into_owned(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()).unwrap_or(Value::Null),
        ));
    }
}
pub(super) fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..4 {
        rt.frame(0.016);
    }
}
pub(super) fn rect(rt: &mut rune::Runtime<WindowState>, key: &str) -> [f32; 4] {
    rt.elements()
        .into_iter()
        .find(|e| !e.exiting && e.key.as_deref() == Some(key))
        .unwrap_or_else(|| {
            panic!(
                "missing {key}; rendered keys: {:?}",
                rt.elements()
                    .iter()
                    .filter_map(|e| e.key.as_deref())
                    .take(72)
                    .collect::<Vec<_>>()
            )
        })
        .rect
}
pub(super) fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let [x, y, w, h] = rect(rt, key);
    assert!(w > 0. && h > 0., "zero bounds {key} {x} {y} {w} {h}");
    let (x, y) = (x + w / 2., y + h / 2.);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
pub(super) fn key(rt: &mut rune::Runtime<WindowState>, key: Key) {
    rt.key(KeyEvent {
        key,
        mods: Default::default(),
    });
    frames(rt);
}
pub(super) fn test_app(
    w: f32,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Owner, &Events),
) {
    test_app_xml(w, 132., XML, test);
}
pub(super) fn test_app_xml(
    w: f32,
    h: f32,
    xml: &str,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Owner, &Events),
) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":700,"h":400,"fmx_layout":true,"children":[
        {"name":"Area","kind":"layout","x":11,"y":14,"w":w,"h":140,"anchors":{"right":true,"bottom":true},"children":[{"name":"MainRibbon","kind":"ribbon","x":3,"y":4,"w":w-4.,"h":h,"anchors":{"right":true,"bottom":true}}]},
        {"name":"Body","kind":"edit","x":11,"y":179,"w":190,"h":38,"text":"Existing page"}
    ]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let m = Model::parse(xml).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        s.install_ribbon("MainRibbon", m)
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let m = find_active(&snap.tree, "MainRibbon")
        .unwrap()
        .ribbon
        .as_ref()
        .unwrap();
    let owner = Owner::new("MainRibbon", snap.stamp, m);
    let st = WindowState::from_snapshot(client, snap, None);
    let mut app = rune::AppSpec::without_init("Ribbon acceptance", (700., 400.), view::view);
    app.poll = Some(poll);
    let mut rt = app
        .with_state(st)
        .headless_runtime((700., 400.), rune::Env::new(true, 1.));
    frames(&mut rt);
    test(&mut rt, &host, &owner, &events);
}
const GROUP_CAPTIONS: &str = r#"<customUI><ribbon><tabs>
<tab id="home" label="Home"><group id="blank_group_internal_key" label="" keytip="G">
<button id="go" label="Go" onAction="Go"/></group>
<group id="missing_group_internal_key"><button id="other" label="Go" onAction="Other"/></group></tab>
<contextGroup id="blank_context_internal_key" label="" visible="true"><tab id="tools" label="Tools">
<group id="tools_group" label="Tools"><button id="tool" label="Tool" onAction="Tool"/></group>
</tab></contextGroup></tabs><backstage id="file" label="File"><page id="info" label="Info">
<group id="blank_page_internal_key" label=""><button id="about" label="About" onAction="About"/></group>
</page></backstage></ribbon></customUI>"#;

fn shown_text(rt: &mut rune::Runtime<WindowState>, k: &str) -> String {
    rt.elements().iter().find(|e| !e.exiting && e.key.as_deref() == Some(k))
        .unwrap_or_else(|| panic!("missing text element {k}")).text.clone().unwrap_or_default()
}
fn no_shown_text(rt: &mut rune::Runtime<WindowState>, text: &str) -> bool {
    !rt.elements().iter().any(|e| !e.exiting && e.text.as_deref() == Some(text))
}

#[test]
fn blank_group_caption_is_literal_in_import_and_patch_without_id_sized_band() {
    test_app_xml(675., 132., GROUP_CAPTIONS, |rt, host, o, events| {
        let blank = "blank_group_internal_key";
        let missing = "missing_group_internal_key";
        let model = o.doc(&rt.state).unwrap();
        assert_eq!(model.controls[blank].label, "");
        assert_eq!(model.controls[missing].label, missing);
        assert_eq!(shown_text(rt, &o.key("caption", blank)), "");
        assert_eq!(shown_text(rt, &o.key("caption", missing)), missing);
        let group_key = o.key("group", blank);
        let original = rect(rt, &group_key);
        let other = rect(rt, &o.key("group", missing));
        assert!(original[2] < other[2], "blank caption still reserves the ID width");
        let row = rt.elements().into_iter().find(|e| !e.exiting && e.key.as_deref() == Some(&group_key)).unwrap();
        assert_eq!(row.label.as_deref(), Some(blank));
        click(rt, &o.key("command", "go"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "go");

        host.change(|s| s.patch_ribbon("MainRibbon", r#"{"controls":[{"id":"blank_group_internal_key","label":"Owner caption"}]}"#).map(|_|())).unwrap();
        frames(rt);
        assert_eq!(shown_text(rt, &o.key("caption", blank)), "Owner caption");
        host.change(|s| s.patch_ribbon("MainRibbon", r#"{"controls":[{"id":"blank_group_internal_key","label":""}]}"#).map(|_|())).unwrap();
        frames(rt);
        assert_eq!(shown_text(rt, &o.key("caption", blank)), "");
        assert_eq!(rect(rt, &group_key), original);
        click(rt, &o.key("command", "go"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "go");
    });
}

#[test]
fn unnamed_collapsed_group_remains_reachable_at_full_and_short_deck_heights() {
    // The short fixture deliberately has no extra context band or File/QAT
    // header. That leaves a real 26+ DIP body instead of exercising the
    // intentional microscopic-height "no body" breakpoint.
    let compact = r#"<customUI><ribbon><tabs><tab id="home" label="Home"><group id="blank_group_internal_key" label=""><button id="go" label="Go" onAction="Go"/></group></tab></tabs></ribbon></customUI>"#;
    for (h, xml, short) in [(132., GROUP_CAPTIONS, false), (70., compact, true)] {
        test_app_xml(80., h, xml, |rt, _, o, events| {
            let id = "blank_group_internal_key";
            let key = o.key("command", id);
            let button = rt.elements().into_iter().find(|e| !e.exiting && e.key.as_deref() == Some(&key))
                .unwrap_or_else(|| panic!("no collapsed group at {h} DIP height"));
            assert!(button.focusable && !button.disabled && button.rect[2] > 20. && button.rect[3] > 4.);
            assert_eq!(button.rect[3] < 43., short, "must exercise both collapsed render branches: {:?}", button.rect);
            assert_eq!(button.label.as_deref(), Some(id));
            assert!(no_shown_text(rt, id));
            click(rt, &key);
            click(rt, &o.key("entry", "go"));
            assert_eq!(events.borrow().last().unwrap().1["id"], "go");
        });
    }
}

#[test]
fn context_and_backstage_groups_keep_explicit_empty_visual_headings() {
    test_app_xml(675., 132., GROUP_CAPTIONS, |rt, _, o, events| {
        let name = "blank_context_internal_key";
        let band_key = o.key("context", name);
        let band = rt.elements().into_iter().find(|e| !e.exiting && e.key.as_deref() == Some(&band_key)).unwrap();
        assert_eq!(band.label.as_deref(), Some(name));
        assert!(no_shown_text(rt, name));
        click(rt, &o.key("open", "file"));
        let pane = o.key("backstage", "file");
        assert!(rect(rt, &pane)[3] > 0.);
        assert!(no_shown_text(rt, "blank_page_internal_key"));
        click(rt, &o.key("command", "about"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "about");
    });
}

#[test]
fn actual_input_commits_toggle_dropdown_split_and_nested_action_and_preserves_page() {
    test_app(675., |rt, _host, o, events| {
        click(rt, &o.key("command", "bold"));
        assert_eq!(events.borrow().last().unwrap().0, "ribbon_action");
        rt.update(|s, _| assert!(o.doc(s).unwrap().controls["bold"].pressed));
        click(rt, &o.key("command", "color"));
        let choice = o.key("choice", "5:colorgreen");
        let p = rect(rt, &choice);
        assert!(
            p[1] + p[3] > 150.,
            "portal must escape mounted ribbon bounding box {p:?}"
        );
        click(rt, &choice);
        rt.update(|s, _| assert_eq!(o.doc(s).unwrap().controls["color"].selected_index, Some(1)));
        click(rt, &o.key("command", "paste"));
        click(rt, &o.key("command", "pasteAs"));
        click(rt, &o.key("entry", "nested"));
        click(rt, &o.key("entry", "plain"));
        click(rt, &o.key("tab", "view"));
        assert_eq!(events.borrow().last().unwrap().0, "ribbon_select_tab");
        rt.update(|s, _| {
            assert_eq!(
                o.doc(s).unwrap().active_tab.as_deref(),
                Some("view"),
                "tab event must be committed to current snapshot: {:?}",
                events.borrow()
            )
        });
        assert!(
            rt.elements()
                .iter()
                .filter(|e| !e.exiting)
                .all(|e| e.key.as_deref() != Some(&o.key("command", "bold"))),
            "active nodes: {:?}",
            rt.elements()
                .iter()
                .filter(|e| !e.exiting)
                .filter_map(|e| e.key.as_ref())
                .take(24)
                .collect::<Vec<_>>()
        );
        let _ = rect(rt, &o.key("command", "zoom"));
        let _ = rect(rt, &node_key(o.stamp, "Body"));
        let callbacks: Vec<_> = events.borrow().iter().map(|(k, _)| k.clone()).collect();
        assert_eq!(
            callbacks,
            [
                "ribbon_action",
                "ribbon_action",
                "ribbon_action",
                "ribbon_action",
                "ribbon_select_tab"
            ]
        );
    });
}
#[test]
fn narrow_collapsed_group_keeps_toggles_choices_and_split_commands_reachable() {
    test_app(89., |rt, host, o, _| {
        rt.set_system_scroll_bars(rune::ScrollBars::WhenScrolling);
        frames(rt);
        let thumb = rt
            .elements()
            .into_iter()
            .find(|e| e.key.as_deref() == Some("scroll-bar") && e.rect[2] > 0.);
        assert!(
            thumb.is_some(),
            "narrow tab header must show a real horizontal scrollbar"
        );
        click(rt, &o.key("command", "format"));
        click(rt, &o.key("entry", "bold"));
        rt.update(|s, _| assert!(o.doc(s).unwrap().controls["bold"].pressed));
        click(rt, &o.key("command", "format"));
        click(rt, &o.key("entry", "color"));
        click(rt, &o.key("choice", "5:colorgreen"));
        rt.update(|s, _| assert_eq!(o.doc(s).unwrap().controls["color"].selected_index, Some(1)));
        click(rt, &o.key("command", "format"));
        click(rt, &o.key("entry", "split"));
        click(rt, &o.key("entry", "pasteAs"));
        click(rt, &o.key("entry", "nested"));
        click(rt, &o.key("entry", "plain"));
        click(rt, &o.key("command", "format"));
        host.change(|s| {
            s.patch_ribbon(
                "MainRibbon",
                r#"{"controls":[{"id":"format","enabled":false}]}"#,
            )
            .map(|_| ())
        })
        .unwrap();
        frames(rt);
        assert!(rt
            .elements()
            .iter()
            .all(|e| e.key.as_deref() != Some(&o.key("entry", "bold"))));
        assert!(rt
            .elements()
            .iter()
            .any(|e| e.key.as_deref() == Some(&o.key("command", "format")) && e.disabled));
    });
}
#[test]
fn scoped_keytips_drive_real_keyboard_and_do_not_handle_unrelated_editor_input() {
    test_app(675., |rt, _, o, events| {
        click(rt, &node_key(o.stamp, "Body"));
        key(rt, Key::Text("b".into()));
        assert!(events.borrow().iter().all(|e| e.0 != "ribbon_action"));
        // A bare physical Alt tap uses Rune's modifier-aware menubar path.
        use rune::{Mods, PhysicalInput, PhysicalKeyCode};
        for pressed in [true, false] {
            let mods = Mods {
                alt: !pressed,
                ..Default::default()
            };
            rt.physical_input(PhysicalInput::Key {
                key: PhysicalKeyCode::AltLeft,
                mods,
                pressed,
                repeat: false,
                text: None,
                consumed_mods: Default::default(),
            });
            frames(rt);
        }
        assert!(
            rt.state.ribbon_ui.tips.is_some(),
            "bare Alt should reveal mnemonics"
        );
        click(rt, &node_key(o.stamp, "Body"));
        assert!(
            rt.state.ribbon_ui.tips.is_none(),
            "editing outside the Ribbon cannot leave its tips armed"
        );
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("b".into()));
        rt.update(|s, _| assert!(o.doc(s).unwrap().controls["bold"].pressed));
        assert_eq!(events.borrow().last().unwrap().0, "ribbon_action");
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("m".into()));
        key(rt, Key::Text("n".into()));
        key(rt, Key::Text("x".into()));
        key(rt, Key::Text("t".into()));
        key(rt, Key::Text("x".into()));
        assert_eq!(
            events.borrow().last().unwrap().1["id"],
            "plain",
            "{:?}",
            events.borrow()
        );
    });
}
#[test]
fn actual_retained_ribbon_cyrillic_keytips_use_logical_text() {
    // Win32 host supplies the actual localized plain scalar. This retained
    // GUI test covers the genuine existing logical route, not OS input.
    let xml = r#"<customUI><ribbon><tabs>
      <tab id="home" label="Home" keytip="А"><group id="first" label="Home"><button id="homeAction" label="Other" onAction="HomeAction"/></group></tab>
      <tab id="view" label="View" keytip="К"><group id="tools" label="Tools">
        <menu id="root" label="Actions" keytip="О"><button id="leaf" label="Open" keytip="Р" onAction="Open"/></menu>
        <button id="latin" label="Other" keytip="R" onAction="Other"/>
      </group></tab></tabs></ribbon></customUI>"#;
    test_app_xml(675., 132., xml, |rt, _, o, events| {
        key(rt, Key::Function(10));
        key(rt, Key::Text("к".into()));
        rt.update(|s, _| assert_eq!(o.doc(s).unwrap().active_tab.as_deref(), Some("view")));
        key(rt, Key::Text("о".into()));
        assert!(rt.state.ribbon_ui.popup.is_some());
        key(rt, Key::Text("р".into()));
        assert!(rt.state.ribbon_ui.popup.is_none());
        let actual = events.borrow();
        let actions: Vec<_> = actual.iter().filter(|e| e.0 == "ribbon_action").collect();
        assert_eq!(actions.len(), 1, "{actual:?}");
        assert_eq!(actions[0].1["id"], "leaf");
    });
}

#[test]
fn exact_keytip_conflicts_and_multi_key_prefixes_never_select_first_duplicate() {
    let mut hints = vec!["X", "X", "X1", "Z", "ZA"]
        .into_iter()
        .enumerate()
        .map(|(i, k)| Hint {
            id: i.to_string(),
            tip: k.into(),
            route: Route::Command,
        })
        .collect::<Vec<_>>();
    disambiguate(&mut hints);
    assert_eq!(
        hints.iter().map(|h| h.tip.as_str()).collect::<Vec<_>>(),
        ["X2", "X3", "X1", "Z", "ZA"]
    );
    assert!(
        matches!(resolve(&hints,"",&KeyEvent{key:Key::Text("z".into()),mods:Default::default()}),Hit::Prefix(p) if p=="Z")
    );
    assert!(matches!(
        resolve(
            &hints,
            "Z",
            &KeyEvent {
                key: Key::Enter,
                mods: Default::default()
            }
        ),
        Hit::Found(3)
    ));
}

#[test]
fn resize_unmount_dismisses_portal_without_reopening_on_restore() {
    test_app(675., |rt, _, o, _| {
        click(rt, &o.key("command", "color"));
        assert!(rt.state.ribbon_ui.popup.is_some());
        rt.set_viewport((110., 400.), 1.);
        frames(rt);
        let _ = rect(rt, &o.key("command", "format"));
        assert!(
            rt.state.ribbon_ui.popup.is_none(),
            "removing the actual anchor must close its popup"
        );
        rt.set_viewport((700., 400.), 1.);
        frames(rt);
        let _ = rect(rt, &o.key("command", "color"));
        assert!(
            rt.state.ribbon_ui.popup.is_none(),
            "a wider window must not revive the dismissed menu"
        );
        assert!(rt
            .elements()
            .iter()
            .filter(|e| !e.exiting)
            .all(|e| e.key.as_deref() != Some(&o.key("choice", "5:colorgreen"))));
        let tabs = rt
            .elements()
            .into_iter()
            .filter(|e| !e.exiting && e.role == "tab")
            .map(|e| (e.label, e.item_selected))
            .collect::<Vec<_>>();
        assert!(tabs.contains(&(Some("Home".to_owned()), true)), "{tabs:?}");
        assert!(tabs.contains(&(Some("View".to_owned()), false)), "{tabs:?}");
        click(rt, &o.key("command", "color"));
        assert!(
            rt.state.ribbon_ui.popup.is_some(),
            "fresh gestures still work after restoring the viewport"
        );
    });
}
#[test]
fn native_preview_paints_current_ribbon_and_leaves_existing_page_pixels_unchanged() {
    test_app(675., |rt, host, o, _| {
        let [x, y, w, h] = rect(rt, &o.key("command", "bold"));
        let shot = |tree: &UiNode| super::super::preview_widgets(tree, 700, 400).unwrap();
        let before = shot(&rt.state.snapshot.tree);
        host.change(|s| {
            s.patch_ribbon(
                "MainRibbon",
                r#"{"controls":[{"id":"bold","pressed":true}]}"#,
            )
            .map(|_| ())
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        let after = shot(&rt.state.snapshot.tree);
        let mut inside = 0;
        let mut outside = 0;
        for (i, (a, b)) in before
            .chunks_exact(4)
            .zip(after.chunks_exact(4))
            .enumerate()
        {
            if a == b {
                continue;
            }
            let (px, py) = ((i % 700) as f32, (i / 700) as f32);
            if px >= x - 1. && px <= x + w + 1. && py >= y - 1. && py <= y + h + 1. {
                inside += 1
            }
            if py >= 158. {
                outside += 1
            }
        }
        assert!(
            inside > 100,
            "button patch must change its actual rendered pixels, got {inside}"
        );
        assert_eq!(outside, 0, "preview changed outside the mounted ribbon");
    });
}

#[test]
fn actual_tree_stacks_normal_controls_keeps_flat_tabs_and_splits_distinct_hit_regions() {
    test_app(675., |rt, _, o, events| {
        let [_, _, _, th] = rect(rt, &o.key("tab", "home"));
        let [save_x, save_y, save_w, save_h] = rect(rt, &o.key("command", "save"));
        let [bold_x, bold_y, _, bold_h] = rect(rt, &o.key("command", "bold"));
        let [color_x, color_y, _, color_h] = rect(rt, &o.key("command", "color"));
        let [paste_x, paste_y, paste_w, paste_h] = rect(rt, &o.key("command", "paste"));
        let [arrow_x, arrow_y, arrow_w, arrow_h] = rect(rt, &o.key("command", "pasteAs"));
        let [_, cap_y, _, cap_h] = rect(rt, &o.key("caption", "format"));
        assert!((24. ..=29.).contains(&th), "tab is too tall: {th}");
        assert!((70. ..=80.).contains(&save_h) && (24. ..=26.).contains(&bold_h));
        assert!(save_x + save_w <= bold_x && save_y == bold_y);
        assert_eq!(bold_x, color_x);
        assert_eq!(color_x, paste_x);
        assert!(bold_y + bold_h <= color_y && color_y + color_h <= paste_y);
        assert!(
            paste_x + paste_w <= arrow_x
                && paste_y == arrow_y
                && arrow_w >= 22.
                && paste_h == arrow_h
        );
        assert!(cap_y >= paste_y + paste_h && cap_h >= 15.);
        click(rt, &o.key("tab", "view"));
        let before = events.borrow().len();
        let [px, py, pw, ph] = rect(rt, &o.key("command", "bigPrint"));
        let [ax, ay, aw, ah] = rect(rt, &o.key("command", "bigOptions"));
        assert_eq!((px, pw), (ax, aw));
        assert!(py + ph <= ay && ph >= 44. && ah >= 20.);
        click(rt, &o.key("command", "bigOptions"));
        assert_eq!(events.borrow().len(), before);
        click(rt, &o.key("entry", "selectedPrint"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "selectedPrint");
        click(rt, &o.key("command", "bigPrint"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "bigPrint");
    });
}

#[test]
fn dropdown_retains_accessible_name_and_help_with_full_selected_value() {
    test_app(675., |rt, host, o, _| {
        host.change(|s|s.patch_ribbon("MainRibbon",r#"{"controls":[{"id":"color","items":[{"id":"x","label":"A deliberately long selection beginning with persistent metadata"}],"selected_id":"x"}]}"#).map(|_|())).unwrap();
        frames(rt);
        let k = o.key("command", "color");
        let e = rt
            .elements()
            .into_iter()
            .find(|e| !e.exiting && e.key.as_deref() == Some(&k))
            .unwrap();
        assert_eq!(e.label.as_deref(), Some("Color"));
        assert_eq!(
            e.help.as_deref(),
            Some("Color: A deliberately long selection beginning with persistent metadata")
        );
    });
}

#[test]
fn hidden_split_primary_yields_a_named_menu_and_preserves_choice_callbacks() {
    test_app(675., |rt, host, o, events| {
        click(rt, &o.key("tab", "view"));
        let (_, _, w, h) = {
            let [x, y, w, h] = rect(rt, &o.key("large-symbol", "bigPrint"));
            (x, y, w, h)
        };
        assert_eq!(
            (w, h),
            (32., 32.),
            "a tall split primary has room for a standard 32-DIP symbol"
        );
        host.change(|s| {
            s.patch_ribbon(
                "MainRibbon",
                r#"{"controls":[{"id":"bigPrint","visible":false}]}"#,
            )
            .map(|_| ())
        })
        .unwrap();
        frames(rt);
        let k = o.key("command", "bigOptions");
        let [x, y, w, h] = rect(rt, &k);
        assert!(rt
            .elements()
            .iter()
            .all(|e| e.exiting || e.key.as_deref() != Some(&o.key("command", "bigPrint"))));
        assert!(
            rt.elements().iter().any(|e| !e.exiting
                && e.text.as_deref() == Some("Print options")
                && e.rect[0] >= x
                && e.rect[1] >= y
                && e.rect[0] + e.rect[2] <= x + w + 0.1
                && e.rect[1] + e.rect[3] <= y + h + 0.1),
            "a lone menu must visibly paint its own label"
        );
        click(rt, &k);
        click(rt, &o.key("entry", "selectedPrint"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "selectedPrint");
        host.change(|s| {
            s.patch_ribbon(
                "MainRibbon",
                r#"{"controls":[{"id":"bigOptions","visible":false}]}"#,
            )
            .map(|_| ())
        })
        .unwrap();
        frames(rt);
        assert!(
            rt.elements().iter().all(|e| e.exiting
                || (e.key.as_deref() != Some(&k)
                    && e.key.as_deref() != Some(&o.key("split", "largeSplit")))),
            "no ghost split when both halves are hidden"
        );
    });
}


#[test]
fn wrapped_large_commands_preserve_real_hit_targets_and_accessibility() {
    let xml = r#"<customUI><ribbon><tabs><tab id="tools" label="Tools"><group id="g" label="Selection">
      <button id="wrapped" size="large" largeLabelLayout="wrap" label="Prepare analysis packet for B" imageMso="FileSave" tooltip="Full command information" onAction="Prepare"/>
      <splitButton id="split" size="large" largeLabelLayout="wrap">
        <button id="primary" label="Apply selected collection" imageMso="FileOpen" onAction="Apply"/>
        <menu id="more" label="More available options"><button id="option" label="Detail" onAction="Detail"/></menu>
      </splitButton>
      </group></tab></tabs></ribbon></customUI>"#;
    test_app_xml(675., 132., xml, |rt, host, o, events| {
        let key = o.key("command", "wrapped");
        let [_,_,w,h] = rect(rt, &key);
        let [_,_,iw,ih] = rect(rt, &o.key("large-symbol", "wrapped"));
        assert!(w <= 116. && h >= 53.);
        assert!(iw >= 24. && ih == iw);
        let elem = rt.elements().into_iter().find(|e| !e.exiting && e.key.as_deref()==Some(key.as_str())).unwrap();
        assert_eq!(elem.label.as_deref(), Some("Prepare analysis packet for B"));
        assert_eq!(elem.help.as_deref(), Some("Full command information"));
        let [px,py,pw,ph] = rect(rt, &o.key("command", "primary"));
        let [mx,my,mw,mh] = rect(rt, &o.key("command", "more"));
        assert_eq!((px,pw,mh),(mx,mw,wrap::SPLIT_DROP_HEIGHT));
        assert!(ph >= 53. && (py+ph-my).abs() < 0.1);
        let [_,_,sw,sh] = rect(rt, &o.key("large-symbol", "primary"));
        assert!(sw >= 24. && sh == sw);
        click(rt, &key);
        assert_eq!(events.borrow().last().unwrap().1["id"], "wrapped");
        click(rt, &o.key("command", "primary"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "primary");
        click(rt, &o.key("command", "more"));
        click(rt, &o.key("entry", "option"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "option");
        host.change(|s| s.patch_ribbon("MainRibbon",r#"{"controls":[{"id":"primary","visible":false}]}"#).map(|_|())).unwrap();
        frames(rt);
        assert!(rt.elements().iter().all(|e| e.exiting || e.key.as_deref()!=Some(&o.key("large-symbol", "primary"))));
        let more = o.key("command", "more");
        let elem = rt.elements().into_iter().find(|e| !e.exiting && e.key.as_deref()==Some(more.as_str())).unwrap();
        assert_eq!(elem.label.as_deref(), Some("More available options"));
        let [_,_,sw,sh] = rect(rt, &o.key("large-symbol", "more"));
        assert!(sw >= 24. && sh == sw);
        click(rt, &more);
        click(rt, &o.key("entry", "option"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "option");
    });
    // A short deck must demote the opted-in command, never cover the caption
    // or one split action with the other. The same identities still accept clicks.
    test_app_xml(675., 106., xml, |rt, _, o, events| {
        assert!(rt.elements().iter().all(|e| e.exiting || e.key.as_deref()!=Some(&o.key("large-symbol", "wrapped"))));
        let [px,py,pw,ph] = rect(rt, &o.key("command", "primary"));
        let [mx,my,mw,mh] = rect(rt, &o.key("command", "more"));
        assert!(pw > 0. && mw > 0. && ph > 0. && mh > 0.);
        assert!(px+pw <= mx+0.1 && (py-my).abs() < 0.1);
        click(rt, &o.key("command", "wrapped"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "wrapped");
        click(rt, &o.key("command", "primary"));
        assert_eq!(events.borrow().last().unwrap().1["id"], "primary");
    });
}


#[test]
fn wrapped_long_unicode_captions_keep_help_and_scope_across_viewport_changes() {
    let word = "A\u{301}nalysis";
    let long = [
        word.repeat(36),
        "إعداد حزمة التحليل المختارة ".repeat(12).trim_end().to_owned(),
        "選択した資料をまとめる".repeat(12),
        "Собрать выбранные материалы ".repeat(10).trim_end().to_owned(),
    ];
    let controls = long.iter().enumerate().map(|(i, caption)| format!(
        r#"<button id="b{i}" size="large" largeLabelLayout="wrap" imageMso="FileSave" label="{caption}" onAction="Run" keytip="K{i}" enabled="{}"/>"#,
        i != 3
    )).collect::<String>();
    let xml = format!(r#"<customUI><ribbon><tabs><tab id="t" label="Tools" keytip="T"><group id="g" label="Selection" keytip="G">{controls}</group></tab></tabs></ribbon></customUI>"#);
    test_app_xml(675., 132., &xml, |rt, _, o, events| {
        for scale in [1., 1.5, 2.] {
            rt.set_viewport((700.,400.), scale);
            frames(rt);
            for (i, expected) in long.iter().enumerate() {
                let id = format!("b{i}");
                let key = o.key("command", &id);
                let elems = rt.elements();
                let e = elems.iter().find(|e| !e.exiting && e.key.as_deref()==Some(key.as_str())).unwrap();
                assert_eq!(e.label.as_deref(), Some(expected.as_str()));
                #[cfg(windows)]
                assert_eq!(e.accessible_name.as_deref(), Some(expected.as_str()));
                assert_eq!(e.help.as_deref(), Some(expected.as_str()), "clamped long caption must retain expansion help");
                assert_eq!(e.disabled, i==3);
                assert_eq!(e.focusable, i!=3);
                let cap = elems.iter().find(|c| !c.exiting && c.path == format!("{}/caption", e.path)).unwrap();
                assert!((cap.rect[3]-wrap::CAPTION_HEIGHT).abs()<0.1);
                assert!(cap.rect[0]>=e.rect[0] && cap.rect[0]+cap.rect[2]<=e.rect[0]+e.rect[2]+0.1);
                assert!(cap.rect[1]>=e.rect[1] && cap.rect[1]+cap.rect[3]<=e.rect[1]+e.rect[3]+0.1);
                let details = rt.element_details(&cap.path).unwrap();
                let shown = details.displayed_text().expect("real text after clamping");
                assert!(!shown.is_empty() && shown != expected && shown.len() < expected.len());
            }
        }
        let n = events.borrow().len();
        click(rt, &o.key("command", "b3"));
        assert_eq!(events.borrow().len(), n, "disabled wrapped command is inert");
        key(rt, Key::Function(10));
        key(rt, Key::Text("t".into()));
        key(rt, Key::Text("k".into()));
        key(rt, Key::Text("0".into()));
        assert_eq!(events.borrow().last().unwrap().1["id"], "b0", "wrapped keytip remains a single actual command");
        rt.set_viewport((106.,400.), 1.5);
        frames(rt);
        let _ = rect(rt, &o.key("command","g"));
        assert!(rt.elements().iter().all(|e| e.exiting || e.key.as_deref()!=Some(&o.key("large-symbol","b0"))));
        rt.set_viewport((700.,400.), 1.5);
        frames(rt);
        let key = o.key("command","b0");
        let elem = rt.elements().into_iter().find(|e|!e.exiting && e.key.as_deref()==Some(key.as_str())).unwrap();
        assert_eq!(elem.label.as_deref(), Some(long[0].as_str()));
        assert!(elem.rect[2]<=116. && elem.rect[3]>=53.);
        click(rt, &key);
        assert_eq!(events.borrow().last().unwrap().1["id"], "b0");
    });
}

#[test]
fn breakpoints_reclaim_available_space_and_unknown_symbols_never_hide_names() {
    let commands = (0..6)
        .map(|i| format!(r#"<button id="b{i}" label="Command {i}" imageMso="Unmapped{i}"/>"#))
        .collect::<String>();
    let doc=Model::parse(&format!(r#"<customUI><ribbon><tabs><tab id="t"><group id="g" label="Symbols">{commands}</group><group id="g2" label="Flags"><toggleButton id="b7" label="Show inspection readout"/><toggleButton id="b8" label="Lock chosen regions"/></group><group id="g3" label="Working area"><splitButton id="p" size="large"><button id="b9" label="Place sheet" imageMso="FileOpen"/><menu id="m"><button id="z"/></menu></splitButton></group></tab></tabs></ribbon></customUI>"#)).unwrap();
    let deck = Deck::from_body(104.);
    let tab = &doc.controls["t"];
    let metrics = wrap::Metrics::default();
    pack(&doc, &doc.controls["g"], Tier::Icons, deck, &metrics, |s| {
        assert_ne!(
            s.face,
            Face::Icon,
            "unrecognized symbol suppresses the distinguishing label"
        )
    });
    for w in [118., 240., 360., 420., 480., 520., 700.] {
        let a = layout(&doc, tab, w, deck, &metrics);
        let b = layout(&doc, tab, w, deck, &metrics);
        assert_eq!(
            a, b,
            "same width must yield identical tiers without UI history"
        );
        let sum = extent(&a);
        if sum > w {
            continue;
        }
        for (g, t, span) in a {
            for better in [Tier::Full, Tier::Compact, Tier::Icons] {
                if better == t {
                    break;
                }
                assert!(
                    sum + pack(&doc, g, better, deck, &metrics, |_| {}) - span > w - 0.01,
                    "{w} DIP leaves spare width for restoring {} to {better:?} from {t:?}",
                    g.id
                );
            }
        }
    }
}

#[test]
fn microscopic_hosts_have_no_ghost_focus_commands_or_late_menus() {
    test_app(675., |rt, _, o, events| {
        // Both the parent and its ribbon are anchored on all sides. Adjust the test
        // viewport to produce an exact physical mount size (or a zero-size ancestor).
        let resize = |rt: &mut rune::Runtime<WindowState>, w: f32, h: f32| {
            rt.set_viewport((w + 29., h + 268.), 1.);
            frames(rt);
        };
        for (w, h, has_tabs) in [
            (0., 0., false),
            (2., 3., false),
            (580., 28., true),
            (79., 30., true),
        ] {
            resize(rt, w, h);
            let tab_key = o.key("tab", "home");
            let group_key = o.key("command", "format");
            let nodes = rt.elements();
            assert_eq!(
                nodes
                    .iter()
                    .any(|e| !e.exiting && e.key.as_deref() == Some(&tab_key)),
                has_tabs,
                "{w}×{h}"
            );
            assert!(
                !nodes
                    .iter()
                    .any(|e| !e.exiting && e.key.as_deref() == Some(&group_key)),
                "ghost group at {w}×{h}"
            );
            let n = events.borrow().len();
            key(rt, Key::Function(10));
            if !has_tabs {
                assert!(rt.state.ribbon_ui.tips.is_none(), "zero area swallowed F10");
            } else {
                key(rt, Key::Text("h".into()));
                key(rt, Key::Text("g".into()));
                assert!(rt.state.ribbon_ui.popup.is_none());
                assert!(!rt
                    .state
                    .ribbon_ui
                    .tips
                    .as_ref()
                    .is_some_and(|t| t.scope == Scope::Commands));
                key(rt, Key::Escape);
            }
            assert!(events.borrow()[n..]
                .iter()
                .all(|(k, _)| k != "ribbon_action"));
            resize(rt, 671., 132.);
            assert!(
                rt.state.ribbon_ui.popup.is_none(),
                "no old popup after restore"
            );
            assert!(rt
                .elements()
                .iter()
                .all(|e| e.exiting || e.key.as_deref() != Some(&o.key("entry", "bold"))));
        }
        click(rt, &o.key("command", "color"));
        assert!(rt.state.ribbon_ui.popup.is_some());
        resize(rt, 90., 28.);
        assert!(
            rt.state.ribbon_ui.popup.is_none(),
            "active popup retired when body unmounted"
        );
        resize(rt, 671., 132.);
        assert!(rt.state.ribbon_ui.popup.is_none());
    });
}

#[test]
fn overflowing_header_reserves_the_whole_real_scrollbar_strip() {
    test_app(89., |rt, _, o, _| {
        let [_, y, _, h] = rect(rt, &o.key("tab", "home"));
        let tracks = rt
            .elements()
            .into_iter()
            .filter(|e| !e.exiting && e.key.as_deref() == Some("scroll-bar"))
            .collect::<Vec<_>>();
        let top = tracks
            .iter()
            .min_by(|a, b| a.rect[1].total_cmp(&b.rect[1]))
            .unwrap();
        assert!(
            y + h <= top.rect[1] + 0.01,
            "selected underline or usable tab overlaps the active scroll track: {y}+{h} vs {:?}",
            top.rect
        );
        assert!(top.rect[3] >= 16.);
        let tx = top.rect[0] + top.rect[2] * 0.55;
        let ty = top.rect[1] + top.rect[3] * 0.5;
        rt.pointer_move(tx, ty);
        rt.pointer_down(tx, ty);
        rt.pointer_up(tx, ty);
        frames(rt);
        assert!(rt.state.ribbon_ui.popup.is_none());
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("home")
        );
    });
}

// The production CPU painter must render the cached SVG at the actual small,
// normal and large sizes. Merely checking a source enum would miss a blank image.
#[test]
fn svg_buttons_paint_three_faces_and_owner_clear_restores_text() {
    test_app(675., |rt, host, o, _| {
        let svg = r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24" fill="#ff3366"/></svg>"##;
        let icon = json!({"kind":"svg","svg": svg});
        let patch = json!({"controls":[
            {"id":"bold","size":"small","icon":icon},
            {"id":"color","icon":icon},
            {"id":"save","size":"large","icon":icon}
        ]})
        .to_string();
        host.change(move |s| s.patch_ribbon("MainRibbon", &patch).map(|_| ()))
            .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        let pixels = super::super::preview_widgets(&rt.state.snapshot.tree, 700, 400).unwrap();
        for (face, id, expected) in [
            ("small-symbol", "bold", 16.),
            ("normal-symbol", "color", 16.),
            ("large-symbol", "save", 32.),
        ] {
            let [x, y, w, h] = rect(rt, &o.key(face, id));
            assert_eq!(
                (w, h),
                (expected, expected),
                "{face} {id} hit the wrong visual size"
            );
            let (cx, cy) = ((x + w / 2.).round() as usize, (y + h / 2.).round() as usize);
            let area =
                (cy - 2..cy + 2).flat_map(|py| (cx - 2..cx + 2).map(move |px| (py * 700 + px) * 4));
            assert!(
                area.into_iter().all(|i| pixels[i] > 245
                    && (45..60).contains(&pixels[i + 1])
                    && (95..110).contains(&pixels[i + 2])),
                "{face} {id} not painted from SVG at {cx},{cy}; center={:?}",
                &pixels[(cy * 700 + cx) * 4..(cy * 700 + cx) * 4 + 4]
            );
        }
        host.change(|s| {
            s.patch_ribbon("MainRibbon", r#"{"controls":[{"id":"bold","icon":null}]}"#)
                .map(|_| ())
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        let [x, y, w, h] = rect(rt, &o.key("command", "bold"));
        assert!(
            rt.elements().iter().any(|e| !e.exiting
                && e.text.as_deref() == Some("Bold")
                && e.rect[0] >= x
                && e.rect[0] + e.rect[2] <= x + w + 0.1
                && e.rect[1] >= y
                && e.rect[1] + e.rect[3] <= y + h + 0.1),
            "cleared small image must not leave an anonymous empty hitbox"
        );
    });
}


// Native-focused logical retained Rune regression. No OS key ingress, native
// owner-scoped authority or fixture command injection: use the same actual
// focused Ribbon key route and existing FIFO callback as ordinary tests.
const RESPONSIVE_DUPLICATE_KEYTIPS: &str = r#"<customUI><ribbon><tabs>
<tab id="home" label="Home" keytip="H"><group id="heavy" label="Heavy" keytip="G">
<button id="firstX" label="First target with a long caption" keytip="X" onAction="FirstX"/>
<button id="filler1" label="Long first neutral filler caption" keytip="Y1" onAction="Filler1"/>
<button id="filler2" label="Long second neutral filler caption" keytip="Y2" onAction="Filler2"/>
<button id="filler3" label="Long third neutral filler caption" keytip="Y3" onAction="Filler3"/>
<button id="filler4" label="Long fourth neutral filler caption" keytip="Y4" onAction="Filler4"/>
<button id="filler5" label="Long fifth neutral filler caption" keytip="Y5" onAction="Filler5"/>
</group><group id="tail" label="Tail" keytip="T">
<button id="secondX" label="Two" keytip="X" onAction="SecondX"/>
<button id="thirdX" label="Three" keytip="X" onAction="ThirdX"/>
</group></tab></tabs></ribbon></customUI>"#;

fn responsive_duplicate_badges(rt: &rune::Runtime<WindowState>, o: &Owner) -> Vec<(String,String)> {
    let elems = rt.elements();
    let mut actual=Vec::new();
    for id in ["firstX","secondX","thirdX","suffixOnly"] {
        let key=o.key("command",id);
        let mut owners=elems.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));
        let Some(owner)=owners.next() else {continue};
        assert!(owners.next().is_none(),"not a unique current command {id}");
        let children=elems.iter().filter(|e| !e.exiting && e.path.strip_prefix(owner.path.as_str()).is_some_and(|s|s.starts_with('/')));
        let mut badges=children.filter_map(|e| {
            let t=e.text.as_deref()?;
            // ElementInfo uses actual current retained XYWH. Require the
            // complete text layout rect, not merely a nonzero clipped sliver.
            // This is geometric visibility, not compositor pixel/OS proof.
            let full_rect=e.rect[2]>0.&&e.rect[3]>0.
                &&e.rect.iter().chain(e.visible.iter()).all(|v|v.is_finite())
                &&e.rect.iter().zip(e.visible.iter()).all(|(r,v)|(*r-*v).abs()<=0.01);
            (matches!(t,"X1"|"X2"|"X3"|"1")&&!e.text_cut&&full_rect).then_some(t)
        });
        if let Some(t)=badges.next() {
            assert!(badges.next().is_none(),"not a unique actual visible badge for {id}");
            actual.push((id.to_owned(),t.to_owned()));
        }
    }
    actual
}

fn responsive_duplicate_actions(events:&Events)->Vec<String>{
    events.borrow().iter().filter(|e|e.0=="ribbon_action").map(|e|e.1["id"].as_str().expect("actual owner action ID").to_owned()).collect()
}

fn responsive_duplicate_tab_focus(rt:&rune::Runtime<WindowState>,o:&Owner){
    assert_eq!(rt.core().focused_key(),Some(o.key("tab","home")),"actual focused Home tab prerequisite");
}

fn responsive_duplicate_arm(rt:&mut rune::Runtime<WindowState>,o:&Owner){
    assert!(rt.state.ribbon_ui.tips.is_none(),"fresh ordinary KeyTips arm");
    key(rt,Key::Function(10));
    key(rt,Key::Text("h".into()));
    assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix.is_empty()));
    responsive_duplicate_tab_focus(rt,o);
}

fn responsive_duplicate_narrow(rt:&mut rune::Runtime<WindowState>,o:&Owner){
    // Existing anchored test_app_xml projects 671 DIP Ribbon at 700 DIP
    // client width. A 180 DIP client should project 151 DIP Ribbon, enough
    // for one collapsed 53pt heavy group and two short commands in tail.
    // Actual visible stable keys, not this sizing estimate, prove the change.
    rt.set_viewport((180.,400.),1.);
    frames(rt);
    let elems=rt.elements();
    let present=|id:&str|elems.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(o.key("command",id).as_str()));
    assert!(present("heavy")&&!present("firstX")&&present("secondX")&&present("thirdX"),
        "responsive candidate did not remove first command while retaining both tail commands");
    assert!(elems.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(o.key("mounted-body","").as_str())),"body remained mounted");
}

#[test]
fn actual_focused_duplicate_keytips_fresh_and_unchanged_mapping_repaint(){
    test_app_xml(675.,132.,RESPONSIVE_DUPLICATE_KEYTIPS,|rt,_,o,events|{
        responsive_duplicate_arm(rt,o);
        let wide=responsive_duplicate_badges(rt,o);
        assert_eq!(wide,[("firstX".to_owned(),"X1".to_owned()),("secondX".to_owned(),"X2".to_owned()),("thirdX".to_owned(),"X3".to_owned())]);
        key(rt,Key::Text("x".into()));
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.prefix=="X"));
        assert!(responsive_duplicate_actions(events).is_empty());
        // Intentional true fresh retained painter build unchanged mapping,
        // rather than treating Runtime::frame's animation bool as Drawn.
        let count=rt.paint_count();
        rt.core_mut().invalidate_rendered_text();
        rt.frame(0.);
        assert!(rt.paint_count()>count&&rt.core().last_frame_paint_passes()>0);
        assert_eq!(responsive_duplicate_badges(rt,o),wide);
        responsive_duplicate_tab_focus(rt,o);
        // The view really resizes but all recognized codes/targets remain
        // identical. Geometry-only retirement would break this sequence.
        rt.set_viewport((720.,400.),1.);
        frames(rt);
        assert_eq!(rt.state.geometry.viewport_width(),Some(720.));
        assert_eq!(responsive_duplicate_badges(rt,o),wide);
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.prefix=="X"&&t.prefix_map.is_some()));
        key(rt,Key::Text("1".into()));
        assert_eq!(responsive_duplicate_actions(events),["firstX"]);
        assert!(rt.state.ribbon_ui.tips.is_none());
        responsive_duplicate_narrow(rt,o);
        responsive_duplicate_arm(rt,o);
        let narrow=responsive_duplicate_badges(rt,o);
        assert_eq!(narrow,[("secondX".to_owned(),"X1".to_owned()),("thirdX".to_owned(),"X2".to_owned())]);
        key(rt,Key::Text("x".into()));
        responsive_duplicate_tab_focus(rt,o);
        assert_eq!(responsive_duplicate_actions(events),["firstX"]);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix=="X"));
        key(rt,Key::Text("1".into()));
        assert_eq!(responsive_duplicate_actions(events),["firstX","secondX"]);
    });
}

#[test]
fn actual_focused_keytip_prefix_cannot_retarget_after_responsive_group_collapse(){
    test_app_xml(675.,132.,RESPONSIVE_DUPLICATE_KEYTIPS,|rt,_,o,events|{
        responsive_duplicate_arm(rt,o);
        let old=responsive_duplicate_badges(rt,o);
        assert_eq!(old,[("firstX".to_owned(),"X1".to_owned()),("secondX".to_owned(),"X2".to_owned()),("thirdX".to_owned(),"X3".to_owned())]);
        key(rt,Key::Text("x".into()));
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix=="X"));
        assert!(responsive_duplicate_actions(events).is_empty());
        responsive_duplicate_narrow(rt,o);
        let now=responsive_duplicate_badges(rt,o);
        let prefix=rt.state.ribbon_ui.tips.as_ref().map(|t|t.prefix.clone());
        let focus=rt.core().focused_key();
        eprintln!("actual responsive duplicate mnemonic old={old:?}, now={now:?}, prefix={prefix:?}, focus={focus:?}");
        // Reproduce the exact live reflow witness, not a mode/focus-loss
        // shortcut. The stale pending X has the old map until its continuation.
        assert_eq!(prefix.as_deref(),Some("X"));
        assert_eq!(now,[("secondX".to_owned(),"X1".to_owned()),("thirdX".to_owned(),"X2".to_owned())]);
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix_map.is_some()));
        key(rt,Key::Text("1".into()));
        let actual=responsive_duplicate_actions(events);
        eprintln!("actual actions from stale suffix: {actual:?}");
        assert!(actual.is_empty(),"stale X1 acquired new authority: old={old:?} now={now:?} prefix={prefix:?} actions={actual:?}");
        // Intentional prefix retirement, not a focus theft or whole-mode
        // dismissal. The complete fresh declaration is now available.
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix.is_empty()&&t.prefix_map.is_none()));
        responsive_duplicate_tab_focus(rt,o);
        assert_eq!(responsive_duplicate_badges(rt,o),now);
        key(rt,Key::Text("x".into()));
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.prefix=="X"&&t.prefix_map.is_some()));
        assert!(responsive_duplicate_actions(events).is_empty());
        key(rt,Key::Text("1".into()));
        assert_eq!(responsive_duplicate_actions(events),["secondX"]);
        assert!(rt.state.ribbon_ui.tips.is_none());
    });
}

// An authored single-key suffix is deliberately available in the new view.
// Rejecting a stale X1 must consume the 1 rather than clear-and-replay it.
#[test]
fn actual_focused_stale_prefix_consumes_a_valid_bare_suffix_after_owner_patch(){
    let xml=r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Commands">
        <button id="firstX" label="First" keytip="X1" onAction="First"/>
        <button id="secondX" label="Second" keytip="X2" onAction="Second"/>
        <button id="suffixOnly" label="One" keytip="1" onAction="One"/>
        </group></tab></tabs></ribbon></customUI>"#;
    test_app_xml(675.,132.,xml,|rt,host,o,events|{
        responsive_duplicate_arm(rt,o);
        assert_eq!(responsive_duplicate_badges(rt,o),[("firstX".to_owned(),"X1".to_owned()),("secondX".to_owned(),"X2".to_owned()),("suffixOnly".to_owned(),"1".to_owned())]);
        key(rt,Key::Text("x".into()));
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.prefix=="X"&&t.prefix_map.is_some()));
        host.change(|s|s.patch_ribbon("MainRibbon",r#"{"controls":[{"id":"firstX","keytip":"Y1"},{"id":"secondX","keytip":"X1"}]}"#).map(|_|())).unwrap();
        rt.update_if(|s,_|s.refresh());
        frames(rt);
        responsive_duplicate_tab_focus(rt,o);
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.prefix=="X"));
        assert_eq!(responsive_duplicate_badges(rt,o),[("secondX".to_owned(),"X1".to_owned())]);
        key(rt,Key::Text("1".into()));
        assert!(responsive_duplicate_actions(events).is_empty(),"stale suffix must neither retarget nor execute the valid fresh bare 1");
        assert!(rt.state.ribbon_ui.tips.as_ref().is_some_and(|t|t.scope==Scope::Commands&&t.prefix.is_empty()&&t.prefix_map.is_none()));
        responsive_duplicate_tab_focus(rt,o);
        assert_eq!(responsive_duplicate_badges(rt,o),[("secondX".to_owned(),"X1".to_owned()),("suffixOnly".to_owned(),"1".to_owned())]);
        key(rt,Key::Text("1".into()));
        assert_eq!(responsive_duplicate_actions(events),["suffixOnly"]);
    });
}

#[test]
fn focused_pending_keytip_map_exact_codes_stable_routes_and_scope(){
    let h=|id:&str,tip:&str,route|Hint{id:id.into(),tip:tip.into(),route};
    let a=h("a","X1",Route::Command);let b=h("b","X2",Route::Command);
    let map=PrefixMap::new(Scope::Commands,&[a.clone(),b.clone()]);
    assert!(map.matches(Scope::Commands,&[b.clone(),h("ignored","",Route::Focus),a.clone()]));
    assert!(!map.matches(Scope::Tabs,&[a.clone(),b.clone()]));
    assert!(!map.matches(Scope::Commands,&[h("b","X1",Route::Command),h("a","X2",Route::Command)]));
    assert!(!map.matches(Scope::Commands,&[h("a","X1",Route::Menu),b.clone()]));
    assert!(!map.matches(Scope::Commands,&[a.clone(),a.clone()]));
    assert!(!map.matches(Scope::Commands,&[a.clone()]));
    assert!(!map.matches(Scope::Commands,&[a,b,h("c","Y",Route::Focus)]));
}
