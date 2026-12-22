use super::super::{poll, view, WindowState};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

const XML: &str = r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
<tab id="home" label="Home" keytip="H"><group id="format" label="Format" keytip="G">
<button id="save" label="Save" imageMso="FileSave" keytip="S" onAction="Save"/>
<toggleButton id="bold" label="Bold" keytip="B" onAction="Toggle"/>
<dropDown id="color" label="Color" keytip="C" onAction="Choose"><item id="red" label="Red"/><item id="green" label="Green"/></dropDown>
<splitButton id="split" keytip="M"><button id="paste" label="Paste" onAction="Paste"/><menu id="pasteAs" label="Paste as"><menu id="nested" label="Nested" keytip="NX"><button id="plain" label="Plain text" keytip="TX" onAction="PastePlain"/></menu></menu></splitButton>
</group></tab><tab id="view" label="View" keytip="V"><group id="other" label="View"><button id="zoom" label="Zoom"/></group></tab>
</tabs></ribbon></customUI>"#;
type Events = RefCell<Vec<(String, Value)>>;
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
fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..4 {
        rt.frame(0.016);
    }
}
fn rect(rt: &mut rune::Runtime<WindowState>, key: &str) -> [f32; 4] {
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
fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let [x, y, w, h] = rect(rt, key);
    assert!(w > 0. && h > 0., "zero bounds {key} {x} {y} {w} {h}");
    let (x, y) = (x + w / 2., y + h / 2.);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn key(rt: &mut rune::Runtime<WindowState>, key: Key) {
    rt.key(KeyEvent {
        key,
        mods: Default::default(),
    });
    frames(rt);
}
fn test_app(
    w: f32,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Owner, &Events),
) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":700,"h":400,"fmx_layout":true,"children":[
        {"name":"Area","kind":"layout","x":11,"y":14,"w":w,"h":104,"anchors":{"right":true},"children":[{"name":"MainRibbon","kind":"ribbon","x":3,"y":4,"w":w-4.,"h":100,"anchors":{"right":true}}]},
        {"name":"Body","kind":"edit","x":11,"y":145,"w":190,"h":38,"text":"Existing page"}
    ]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let m = Model::parse(XML).unwrap();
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
            p[1] + p[3] > 118.,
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
            if py >= 135. {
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
