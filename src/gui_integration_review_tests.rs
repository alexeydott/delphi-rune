// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Cross-feature regressions exercised through the real Rune event graph, without a desktop.
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use serde_json::json;
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

type Events = RefCell<Vec<(String, String)>>;

extern "C" fn record(user: *mut c_void, id: *const c_char, kind: *const c_char, _: *const c_char) {
    // The test owns this sink until after the host and the headless runtime are dropped.
    unsafe {
        let events = &*user.cast::<Events>();
        events.borrow_mut().push((
            CStr::from_ptr(id).to_string_lossy().into_owned(),
            CStr::from_ptr(kind).to_string_lossy().into_owned(),
        ));
    }
}

fn section(s: &mut crate::host::State, open: bool) -> Result<(), Code> {
    crate::data_nav::Action::Disclosure { open }.apply(s.node("Section", false)?)
}

#[test]
fn collapsed_modal_and_shortcuts_and_pointer_tooltip_compose() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::new(Vec::new());
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree: UiNode = serde_json::from_value(json!({
    "name":"Root","kind":"form","w":360,"h":240,"children":[
        {"name":"Outside","kind":"button","w":110,"h":32,"x":12,"y":12,"text":"Outside",
         "track_pointer":true,"overlay":{"kind":"tooltip","body":"Hint"},
         "event_graphics":{"shortcuts":["F4"]}},
        {"name":"Section","kind":"disclosure","w":300,"h":160,"y":70,
         "data_nav":{"open":true,"title":"Section"},"children":[
             {"name":"Owner","kind":"button","text":"Owner","w":130,"h":32,
              "overlay":{"kind":"modal","title":"Dialog"},"event_graphics":{"shortcuts":["F4"]}}
         ]}
    ]}))
    .unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(|s| {
        s.replace_tree(tree);
        s.show_overlay("Owner", true, None).map(|_| ())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    assert_eq!(snapshot.overlays.popup.as_ref().unwrap().name, "Owner");
    let mut state = WindowState {
                theme: crate::theme::WindowTheme::preview(true),
        #[cfg(all(feature = "bench-telemetry", windows))]
        trace: None,
        #[cfg(all(feature = "bench-telemetry", windows))]
        compare_live: None,
        animations: Default::default(),
        #[cfg(feature = "render-stress")]
        stress: None,
        #[cfg(feature = "render-stress")]
        stress_scale: Cell::new(1.0),
        #[cfg(feature = "live-render-switch")]
        live: None,
        nav: Default::default(),
        close_query: None,
        client,
        snapshot,
        fields: Default::default(),
        has_owner_editor: false,
        viewport_offsets: Default::default(),

        shutdown: Rc::new(Cell::new(None)),
        inputs: Default::default(),
        pointer: Default::default(),
        geometry: Default::default(),
        overlay_input: Default::default(),
        advanced: Default::default(),
        documents: Default::default(),
        studio: Default::default(),
        ribbon_ui: Default::default(),
        owner_menu_ui: Default::default(),
        owner_cell_ui: Default::default(),
        ribbon_source_input: Default::default(),
    };
    state.update_fields(true);
    let mut spec = rune::AppSpec::without_init("review", (360., 240.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((360., 240.), rune::Env::new(true, 1.));
    rt.frame(0.);
    host.change(|s| section(s, false)).unwrap();
    assert!(scope
        .client()
        .snapshot(None)
        .unwrap()
        .unwrap()
        .overlays
        .popup
        .is_none());
    rt.frame(0.016);
    rt.frame(0.016);
    rt.key(rune::KeyEvent {
        key: rune::Key::Function(4),
        mods: Default::default(),
    });
    rt.frame(0.016);
    assert!(events
        .borrow()
        .iter()
        .any(|(id, k)| id == "Outside" && k == "shortcut"));
    assert!(!events
        .borrow()
        .iter()
        .any(|(id, k)| id == "Owner" && k == "shortcut"));

    rt.pointer_move(220., 205.);
    rt.frame(0.016);
    events.borrow_mut().clear();
    rt.pointer_move(24., 25.);
    rt.frame(0.016);
    rt.frame(0.016);
    let snap = scope.client().snapshot(None).unwrap().unwrap();
    let open = snap
        .overlays
        .popup
        .expect("tracked button opened its tooltip");
    assert_eq!(open.name, "Outside");
    let tooltip_key = format!(
        "popup-{}-{}-tooltip",
        view::node_key(snap.stamp, "Outside"),
        open.serial
    );
    assert!(
        rt.find(&tooltip_key).is_some(),
        "tooltip layer must be mounted, not only reported"
    );
    rt.pointer_move(235., 208.);
    for _ in 0..15 {
        rt.frame(0.016);
    }
    assert!(rt.find(&tooltip_key).is_none());
    for kind in [
        "pointer_enter",
        "pointer_leave",
        "overlay_open",
        "overlay_close",
    ] {
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(id, k)| id == "Outside" && k == kind)
                .count(),
            1,
            "each observer must run exactly once: {kind}, {:?}",
            events.borrow()
        );
    }
    host.change(|s| section(s, true)).unwrap();
    assert!(scope
        .client()
        .snapshot(None)
        .unwrap()
        .unwrap()
        .overlays
        .popup
        .is_none());
}

#[test]
fn single_line_readonly_accepts_focus_and_owner_patches_but_not_typing() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::new(Vec::new());
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree: UiNode = serde_json::from_value(json!({
        "name":"Root","kind":"form","w":200,"h":96,"children":[
          {"name":"Fixed","kind":"edit","w":160,"h":30,"text":"original","read_only":true},
          {"name":"Draft","kind":"edit","w":160,"h":30,"y":32,"text":""},
          {"name":"Off","kind":"edit","w":160,"h":30,"y":64,"enabled":false,"text":"disabled"}
        ]
    }))
    .unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(|s| {
        s.replace_tree(tree);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let stamp = snapshot.stamp;
    let state = WindowState::from_snapshot(client, snapshot, None);
    let mut spec = rune::AppSpec::without_init("read-only", (200., 96.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((200., 96.), rune::Env::new(true, 1.));
    rt.frame(0.);
    rt.window_focus(true);
    rt.pointer_down(40., 12.);
    rt.pointer_up(40., 12.);
    rt.frame(0.);
    assert!(
        rt.state.fields["Fixed"].editor.focused,
        "read-only is not disabled"
    );
    rt.ime(rune::Ime::Commit("x".into()));
    // Inspect the native widget before poll: server-side rejection alone would
    // cause a visible transient edit and reset the selection.
    assert_eq!(rt.state.fields["Fixed"].editor.text, "original");
    assert_eq!(
        scope
            .client()
            .edit_input(stamp, "Fixed", 0, "other".into(), 2),
        Err(UNKNOWN_CONTROL)
    );
    assert!(events.borrow().is_empty());
    host.change(|s| s.node("Fixed", false)?.set_text("owner value".into()))
        .unwrap();
    rt.frame(0.016);
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Fixed"].editor.text, "owner value");
    rt.pointer_down(40., 46.);
    rt.pointer_up(40., 46.);
    rt.frame(0.);
    rt.ime(rune::Ime::Commit("y".into()));
    rt.frame(0.016);
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Draft"].editor.text, "y");
    assert_eq!(
        &*events.borrow(),
        &[("Draft".to_owned(), "change".to_owned())]
    );
    rt.pointer_down(40., 78.);
    rt.pointer_up(40., 78.);
    rt.frame(0.);
    assert!(!rt.state.fields["Off"].editor.focused);
    assert_eq!(
        scope
            .client()
            .edit_input(stamp, "Off", 0, "other".into(), 0),
        Err(UNKNOWN_CONTROL)
    );
}

#[test]
fn edit_max_length_utf16_governs_real_typing_paste_and_ime_without_partial_graphemes() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::new(Vec::new());
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree: UiNode = serde_json::from_value(json!({
        "name":"Root","kind":"form","w":200,"h":60,"children":[
            {"name":"Edit","kind":"edit","w":180,"h":32,"max_length":3}
        ]
    }))
    .unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(|s| {
        s.replace_tree(tree);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let mut spec = rune::AppSpec::without_init("utf16 edit", (200., 60.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(WindowState::from_snapshot(client, snapshot, None))
        .headless_runtime((200., 60.), rune::Env::new(true, 1.));
    rt.frame(0.);
    rt.window_focus(true);
    rt.pointer_down(40., 12.);
    rt.pointer_up(40., 12.);
    rt.frame(0.);
    assert!(
        rt.state.fields["Edit"].editor.focused,
        "native edit must be focused"
    );
    rt.key(rune::KeyEvent {
        key: rune::Key::Text("x".into()),
        mods: Default::default(),
    });
    rt.frame(0.016);
    rt.frame(0.016);
    assert_eq!(
        rt.state.fields["Edit"].editor.text, "x",
        "ordinary keyboard text"
    );
    // Two UTF-16 units remain. Paste takes the whole non-BMP character, not "tail".
    rt.paste("\u{1f600}tail");
    rt.frame(0.016);
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Edit"].editor.text, "x\u{1f600}");
    rt.frame(0.016);
    rt.key(rune::KeyEvent {
        key: rune::Key::Text("z".into()),
        mods: Default::default(),
    });
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Edit"].editor.text, "x\u{1f600}");
    host.change(|s| s.node("Edit", false)?.set_text("ab".into()))
        .unwrap();
    rt.frame(0.016);
    rt.frame(0.016);
    rt.key(rune::KeyEvent {
        key: rune::Key::End,
        mods: Default::default(),
    });
    let count = events.borrow().len();
    // The IME may display a complete preedit, but neither a preedit nor a too-long
    // grapheme (e + combining accent) may be published as committed content.
    rt.ime(rune::Ime::Preedit("e\u{301}".into(), None, vec![]));
    rt.frame(0.016);
    assert_eq!(events.borrow().len(), count);
    rt.ime(rune::Ime::Commit("e\u{301}".into()));
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Edit"].editor.text, "ab");
    assert_eq!(events.borrow().len(), count);
    rt.ime(rune::Ime::Commit("\u{5b57}z".into()));
    rt.frame(0.016);
    rt.frame(0.016);
    assert_eq!(rt.state.fields["Edit"].editor.text, "ab\u{5b57}");
    assert_eq!(events.borrow().len(), count + 1);
}

#[test]
fn switching_authored_pages_prunes_portals_and_routes_only_the_new_shortcut() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::new(Vec::new());
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let page = |id, owner| {
        json!({"kind":"layout","name":id,"y":32,"w":300,"h":116,
        "children":[{"kind":"button","name":owner,"w":130,"h":30,"text":owner,
            "event_graphics":{"shortcuts":["F7"]},"overlay":{"kind":"modal","title":"Question"}}]})
    };
    let tabs = json!({"kind":"tabs","name":"chooser","w":300,"h":148,
        "data_nav":{"active":"left","tab_header":{"position":"top","height":32},"entries":[
            {"key":"left","label":"A","page":"p1"},{"key":"right","label":"B","page":"p2"}]},
        "children":[page("p1","ownerA"),page("p2","ownerB")]});
    let mut tree: UiNode = serde_json::from_value(tabs).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(|s| {
        s.replace_tree(tree);
        s.show_overlay("ownerA", true, None).map(|_| ())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let old_stamp = snap.stamp;
    let state = WindowState::from_snapshot(client, snap, None);
    let mut spec = rune::AppSpec::without_init("tab ownership", (300., 148.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((300., 148.), rune::Env::new(true, 1.));
    rt.frame(0.);
    assert_eq!(
        rt.state.snapshot.overlays.popup.as_ref().unwrap().name,
        "ownerA"
    );
    host.change(|s| {
        crate::data_nav::Action::Select {
            key: "right".into(),
        }
        .apply(s.node("chooser", false)?)
    })
    .unwrap();
    rt.frame(0.016);
    rt.frame(0.016);
    assert!(rt.state.snapshot.overlays.popup.is_none());
    assert!(scope.client().press(old_stamp, "ownerA").is_err());
    assert!(scope
        .client()
        .show_user_overlay(old_stamp, "ownerA", None)
        .is_err());
    rt.key(rune::KeyEvent {
        key: rune::Key::Function(7),
        mods: Default::default(),
    });
    rt.frame(0.016);
    assert_eq!(&*events.borrow(), &[("ownerB".into(), "shortcut".into())]);
}

#[test]
fn projected_scroll_chrome_tracks_overflow_and_drag_without_moving_viewport() {
    fn frames(rt: &mut rune::Runtime<WindowState>) {
        for _ in 0..3 { rt.frame(1.0 / 60.0); }
    }
    for (axis, w, h, kind) in [
        ("xy", 800, 600, "scroll"),
        ("x", 800, 80, "scroll"),
        ("y", 120, 600, "scroll"),
        ("xy", 120, 80, "scroll"),
        ("y", 120, 600, "list"),
        ("x", 800, 80, "list"),
    ] {
        let control = if kind == "list" {
            json!({"name":"Scroll","kind":kind,"axis":axis,"x":23,"y":29,
                   "w":200,"h":120,"item_height":40,
                   "items":(0..20).map(|i|json!({"key":i.to_string(),"text":"row"})).collect::<Vec<_>>()})
        } else {
            json!({"name":"Scroll","kind":kind,"axis":axis,"x":23,"y":29,
                   "w":200,"h":120,
                   "children":[{"name":"Canvas","kind":"rect","w":w,"h":h}]})
        };
        let mut tree: UiNode = serde_json::from_value(json!({
            "name":"Root","kind":"form","w":320,"h":200,"children":[control]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        let stamp = ViewStamp::default();
        let state = WindowState::from_snapshot(GuiClient::render_only(),
            ViewSnapshot { stamp, tree, owner_menu:None, ribbon_source_pending:false,ribbon_source_terminal:None, overlays: Default::default() }, None);
        let mut rt = rune::Runtime::new(state, view::view, (320.,200.), rune::Env::new(true,1.));
        rt.set_system_scroll_bars(rune::ScrollBars::WhenScrolling);
        frames(&mut rt);
        let vp = view::node_key(stamp, "Scroll");
        let find = |rt: &rune::Runtime<WindowState>, key: &str| {
            rt.elements().into_iter().find(|e| e.key.as_deref() == Some(key))
        };
        assert_eq!(find(&rt,&vp).unwrap().rect, [23.,29.,200.,120.]);
        for (vertical, key, overflow) in [
            (true, "scroll-bar", axis != "x" && h > 120),
            (false, if axis == "xy" {"scroll-bar-x"} else {"scroll-bar"}, axis != "y" && w > 200),
        ] {
            if (vertical && axis == "x") || (!vertical && axis == "y") { continue; }
            let track = find(&rt,key).expect("scroll track");
            let dim = if vertical {3} else {2};
            if !overflow {
                assert_eq!(track.rect[dim], 0.);
                continue;
            }
            assert!(track.rect[dim] > 0. && track.opacity > 0.9, "{axis} {kind} {key}");
            let suffix = format!("/{key}/thumb-slot/thumb");
            let thumb = rt.elements().into_iter().find(|e|e.path.ends_with(&suffix)).unwrap().rect;
            let (x,y) = (thumb[0]+thumb[2]/2., thumb[1]+thumb[3]/2.);
            let (end_x,end_y) = if vertical { (x,track.rect[1]+track.rect[3]+30.) }
                else { (track.rect[0]+track.rect[2]+30.,y) };
            rt.pointer_move(x,y); rt.pointer_down(x,y);
            rt.pointer_move(end_x,end_y); frames(&mut rt);
            rt.pointer_up(end_x,end_y); frames(&mut rt);
            let mut observed = [0.,0.];
            rt.update(|s,_| observed = s.viewport_offsets.get("Scroll").copied().unwrap_or_default());
            assert!(observed[if vertical {1} else {0}] > 100., "{axis} {kind} {observed:?}");
            if axis == "xy" && !vertical { assert!(observed[1] > 100.); }
        }
    }
}

#[test]
fn disabled_scroll_surface_preserves_owner_offset_but_rejects_wheel_and_thumb() {
    fn frames(rt: &mut rune::Runtime<WindowState>) {
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for (kind, axis, vertical) in [
        ("scroll", "x", false), ("scroll", "y", true), ("scroll", "xy", false),
        ("scroll", "xy", true), ("list", "x", false), ("list", "y", true),
    ] {
        for gate in ["Viewport", "Parent"] {
            let host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
            let mut viewport = json!({"name":"Viewport","kind":kind,"axis":axis,
                                       "x":23,"y":29,"w":200,"h":120});
            if kind == "list" {
                viewport["item_height"] = json!(40);
                viewport["items"] = json!((0..20).map(|i|json!({"key":i.to_string(),"text":"row"})).collect::<Vec<_>>());
            } else {
                viewport["children"] = json!([{"name":"Content","kind":"rect","w":800,"h":600}]);
            }
            let mut tree: UiNode = serde_json::from_value(json!({"name":"Root","kind":"form","w":320,"h":200,
                "children":[{"name":"Parent","kind":"layout","w":320,"h":200,"children":[viewport]}]})).unwrap();
            tree.prepare(&mut Default::default()).unwrap();
            host.change(|s| { s.replace_tree(tree); Ok(()) }).unwrap();
            let scope = host.open_gui().unwrap();
            let client = scope.client();
            let snapshot = client.snapshot(None).unwrap().unwrap();
            let key = view::node_key(snapshot.stamp,"Viewport");
            let mut spec = rune::AppSpec::without_init("disabled viewport", (320.,200.), view::view);
            spec.poll = Some(poll);
            let mut rt = spec.with_state(WindowState::from_snapshot(client,snapshot,None))
                .headless_runtime((320.,200.),rune::Env::new(true,1.));
            rt.set_system_scroll_bars(rune::ScrollBars::WhenScrolling);
            frames(&mut rt);
            let wheel = |rt: &mut rune::Runtime<WindowState>| {
                rt.pointer_move(90.,80.);
                if vertical { rt.wheel(90.,80.,-40.); } else { rt.wheel_xy(90.,80.,-40.,0.); }
                frames(rt);
            };
            let drag = |rt: &mut rune::Runtime<WindowState>| {
                let name = if axis == "xy" && !vertical {"scroll-bar-x"} else {"scroll-bar"};
                let suffix = format!("/{name}/thumb-slot/thumb");
                let el = rt.elements().into_iter().find(|e|e.path.ends_with(&suffix))
                    .expect("thumb remains laid out and visible while disabled");
                assert!(el.rect[2] > 0. && el.rect[3] > 0.);
                let (x,y) = (el.rect[0]+el.rect[2]/2.,el.rect[1]+el.rect[3]/2.);
                let (x2,y2) = if vertical { (x,y+37.) } else { (x+51.,y) };
                rt.pointer_move(x,y); rt.pointer_down(x,y); rt.pointer_move(x2,y2);
                frames(rt); rt.pointer_up(x2,y2); frames(rt);
            };
            let at = |rt: &rune::Runtime<WindowState>| {
                let (x,y) = rt.scroll_offset_f64(&key).expect("live native scroll offsets");
                if vertical {y} else {x}
            };
            // Positive control: up-to-date layout and pointer coordinates really do scroll.
            wheel(&mut rt);
            assert!(at(&rt)>1.,"positive wheel {kind}/{axis} {vertical}");
            host.change_content(move |s| {s.node(gate,false)?.enabled=false; Ok(())}).unwrap();
            frames(&mut rt);
            // Programmatic scrolling is not user input. Do not lose or reset the owner's position.
            let (x,y) = if vertical {(0.,78.)} else {(78.,0.)};
            rt.update(|_,tx|tx.scroll_to(key.clone(),x,y)); frames(&mut rt);
            let owner = at(&rt);
            assert!((owner-78.).abs()<0.1,"owner {kind}/{axis} {gate}: {owner}");
            wheel(&mut rt); assert!((at(&rt)-owner).abs()<0.1,"disabled wheel {kind}/{axis} {gate}: {}",at(&rt));
            drag(&mut rt); assert!((at(&rt)-owner).abs()<0.1,"disabled thumb {kind}/{axis} {gate}: {}",at(&rt));
            host.change_content(move |s| {s.node(gate,false)?.enabled=true; Ok(())}).unwrap();
            frames(&mut rt); assert!((at(&rt)-owner).abs()<0.1);
            drag(&mut rt); assert!(at(&rt)>owner+5.,"re-enabled thumb {kind}/{axis} {gate}: {}",at(&rt));
        }
    }
}


#[test]
fn disabled_composite_is_dimmed_once_like_its_siblings_and_remains_drawn() {
    for (parent_enabled, section_enabled) in [(true,true),(false,true),(true,false),(false,false)] {
        let mut tree:UiNode=serde_json::from_value(json!({
            "name":"Root","kind":"form","w":320,"h":200,"children":[{
                "name":"Parent","kind":"layout","w":320,"h":200,"enabled":parent_enabled,
                "children":[{"name":"Section","kind":"disclosure","w":300,"h":140,
                    "enabled":section_enabled,"data_nav":{"open":true,"title":"Available"},
                    "children":[{"name":"Paint","kind":"rect","x":10,"y":8,"w":48,"h":32,"opacity":0.8}]},
                    {"name":"Regular","kind":"rect","y":150,"w":48,"h":32,"enabled":section_enabled,"opacity":0.8}]
            }]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        let stamp=ViewStamp::default();
        let state=WindowState::from_snapshot(GuiClient::render_only(),
            ViewSnapshot {stamp,tree,owner_menu:None, ribbon_source_pending:false,ribbon_source_terminal:None, overlays:Default::default()},None);
        let mut rt=rune::Runtime::new(state,view::view,(320.,200.),rune::Env::new(true,1.));
        for _ in 0..4 {rt.frame(1./60.);}
        let nodes=rt.elements();
        let node=|id| { let key=view::node_key(stamp,id);nodes.iter().find(|e|e.key.as_deref()==Some(key.as_str())).expect("disabled content still paints") };
        let painted=node("Paint"); let regular=node("Regular");
        let expected=0.8*if parent_enabled && section_enabled { 1. } else {0.55};
        assert!((regular.opacity-expected).abs()<0.001);
        assert!((painted.opacity-regular.opacity).abs()<0.001,
            "parent={parent_enabled} section={section_enabled}: nested={}, sibling={}",painted.opacity,regular.opacity);
        assert_eq!(painted.inert,!(parent_enabled && section_enabled));
    }
}


#[test]
fn selected_disabled_tab_dims_its_page_once_not_its_other_header_or_live_sibling() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for parent_enabled in [true,false] {
        let mut events = Events::new(Vec::new());
        let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
        let mut tree:UiNode=serde_json::from_value(json!({
            "name":"Root","kind":"form","w":320,"h":200,"children":[{
                "name":"Parent","kind":"layout","w":320,"h":200,"enabled":parent_enabled,
                "children":[{"name":"Tabs","kind":"tabs","w":300,"h":160,
                    "data_nav":{"active":"first","tab_header":{"position":"top","height":32},
                                "entries":[{"key":"first","label":"A","page":"Page","enabled":false},
                                           {"key":"second","label":"B","page":"Other"}]},
                    "children":[{"name":"Page","kind":"layout","w":280,"h":120,
                                "children":[{"name":"Paint","kind":"rect","x":10,"y":8,"w":48,"h":32,"opacity":0.8}]},
                                {"name":"Other","kind":"layout","w":280,"h":120,
                                 "children":[{"name":"Offscreen","kind":"rect","w":10,"h":10}]}]},
                    {"name":"Live","kind":"button","text":"Live","y":165,"w":60,"h":25}]
            }]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(|s| { s.replace_tree(tree); Ok(()) }).unwrap();
        let scope = host.open_gui().unwrap();
        let client = scope.client();
        let snapshot = client.snapshot(None).unwrap().unwrap();
        let stamp = snapshot.stamp;
        let state = WindowState::from_snapshot(client, snapshot, None);
        let mut spec = rune::AppSpec::without_init("disabled-tab", (320.,200.), view::view);
        spec.poll = Some(poll);
        let mut rt = spec.with_state(state).headless_runtime((320.,200.), rune::Env::new(true,1.));
        for _ in 0..4 {rt.frame(1./60.);}
        let nodes=rt.elements();
        let by_name=|id| { let key=view::node_key(stamp,id);nodes.iter().find(|e|e.key.as_deref()==Some(key.as_str())) };
        let paint=by_name("Paint").expect("selected disabled tab still paints");
        assert!((paint.opacity-0.44).abs()<0.001,"parent={parent_enabled}: {}",paint.opacity);
        assert!(paint.inert && paint.disabled);
        assert!(by_name("Offscreen").is_none(),"unselected page must not be drawn");
        let live=by_name("Live").unwrap();
        assert_eq!(live.disabled,!parent_enabled);
        // Semantic accessibility names are enabled by the Windows feature set,
        // not by the Linux build. The real keyed tab and event path exist on both.
        let second = nodes.iter().find(|e| e.key.as_deref() == Some("t-second"))
            .expect("other tab header is present even when its parent is disabled");
        assert_eq!(second.disabled, !parent_enabled);
        #[cfg(windows)]
        assert_eq!(second.accessible_name.as_deref(), Some("B"));
        let r = second.rect;
        assert!(r[2] > 0. && r[3] > 0.);
        let (x, y) = (r[0] + r[2]/2., r[1] + r[3]/2.);
        rt.window_focus(true);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_up(x, y);
        for _ in 0..4 { rt.frame(1./60.); }
        let selected = rt.elements().iter().any(|e|
            e.key.as_deref() == Some(view::node_key(stamp, "Offscreen").as_str()));
        assert_eq!(selected, parent_enabled, "only the enabled TabControl switches its page");
        assert_eq!(events.borrow().iter().filter(|(id, kind)| id == "Tabs" && kind == "select").count(),
            usize::from(parent_enabled), "only the enabled header emits one selection");
    }
}

#[test]
fn stable_layout_patch_preserves_scroll_editor_and_rune_key_on_a_live_window() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let json = c"{\"name\":\"Root\",\"kind\":\"form\",\"w\":360,\"h\":200,\"children\":[{\"name\":\"Glyph\",\"kind\":\"label\",\"text\":\"1.1\",\"x\":8,\"y\":4,\"w\":64,\"h\":25},{\"name\":\"E\",\"kind\":\"edit\",\"x\":99,\"w\":140,\"h\":22,\"text\":\"draft\"},{\"name\":\"Viewport\",\"kind\":\"scroll\",\"y\":60,\"w\":260,\"h\":90,\"children\":[{\"name\":\"Tail\",\"kind\":\"rect\",\"y\":360,\"w\":30,\"h\":30}]}]}";
    assert_eq!(unsafe {crate::rune_bridge_load_tree(&mut host,json.as_ptr())}, crate::OK);
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let stamp = snapshot.stamp;
    let key = view::node_key(stamp,"Glyph");
    let scroll = view::node_key(stamp,"Viewport");
    let state = WindowState::from_snapshot(client,snapshot,None);
    let mut rt = rune::AppSpec::without_init("layout-patch", (360.,200.), view::view)
        .with_state(state).headless_runtime((360.,200.), rune::Env::new(true,1.));
    rt.frame(0.);
    let (x0,_) = rt.find(&key).unwrap();
    rt.update_if(|s,tx|{
        // Native editor holds a local not-yet-echoed buffer and focus/undo state.
        let field=&mut s.fields.get_mut("E").unwrap().editor;
        field.focused=true; field.insert("!");
        tx.scroll_to_instant(scroll.clone(),0.,72.);
        false
    });
    for _ in 0..3 { rt.frame(0.016); }
    let remembered = rt.state.viewport_offsets.get("Viewport").copied().expect("real scroll observer");
    assert!((remembered[1]-72.).abs()<1.,"scrolled {remembered:?}");
    let draft=rt.state.fields["E"].editor.text.clone();
    let history=rt.state.fields["E"].editor.history_len();
    let focused = rt.state.fields["E"].editor.focused;
    assert_ne!(draft,"draft");
    let patch=c"[{\"name\":\"Glyph\",\"x\":38,\"font_size\":28,\"text\":\"1.2\"},{\"name\":\"Tail\",\"y\":420}]";
    assert_eq!(unsafe{crate::rune_bridge_patch_layout_v1(&mut host,patch.as_ptr())},crate::OK);
    rt.update_if(|s,_|s.refresh());
    for _ in 0..3 { rt.frame(0.016); }
    assert_eq!(rt.state.snapshot.stamp.epoch,stamp.epoch);
    assert_eq!(rt.state.viewport_offsets.get("Viewport").copied(),Some(remembered));

    assert_eq!(rt.state.fields["E"].editor.text,draft);
    assert_eq!(rt.state.fields["E"].editor.history_len(),history);
    assert_eq!(rt.state.fields["E"].editor.focused,focused);
    let (x1,_) = rt.find(&key).expect("same retained Rune element key");
    assert!((x1-x0-30.).abs()<1.0, "projected label x: {x0} -> {x1}");
}

#[test]
fn layout_patch_remount_restores_real_native_scroll_after_zero_extent() {
    fn frames(rt: &mut rune::Runtime<WindowState>) {
        for _ in 0..24 { rt.frame(1./60.); }
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for kind in ["scroll", "list"] {
        let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
        let mut viewport = json!({"name":"Viewport","kind":kind,"w":260,"h":90,"scroll_y":30.0});
        if kind == "list" {
            viewport["items"] = json!((0..30).map(|i|json!({"key":i.to_string(),"text":"row"})).collect::<Vec<_>>());
        } else {
            viewport["children"] = json!([{"name":"Tail","kind":"rect","y":360,"w":60,"h":45}]);
        }
        let mut tree: UiNode = serde_json::from_value(json!({"name":"Root","kind":"form","w":360,"h":200,
            "children":[{"name":"Parent","kind":"layout","w":270,"h":110,"children":[viewport]}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(|s| {s.replace_tree(tree); Ok(())}).unwrap();
        let scope = host.open_gui().unwrap();
        let client = scope.client();
        let snap = client.snapshot(None).unwrap().unwrap();
        let key = view::node_key(snap.stamp,"Viewport");
        let mut spec = rune::AppSpec::without_init("viewport remount",(360.,200.),view::view);
        spec.poll = Some(poll);
        let mut rt = spec.with_state(WindowState::from_snapshot(client,snap,None))
            .headless_runtime((360.,200.),rune::Env::new(true,1.));
        frames(&mut rt);
        let actual = |r:&rune::Runtime<WindowState>|r.scroll_offset_f64(&key).expect("mounted viewport").1;
        assert!((actual(&rt)-30.).abs()<0.1,"initial authored {kind}: {}",actual(&rt));
        rt.update(|_,tx|tx.scroll_to_instant(key.clone(),0.,72.)); frames(&mut rt);
        assert!((actual(&rt)-72.).abs()<0.1,"initial owner scroll {kind}");
        for (target, dimension, positive) in [("Parent","w",270.),("Viewport","h",90.)] {
            for size in [0.,positive] {
                let cmd = std::ffi::CString::new(json!([{"name":target, (dimension):size}]).to_string()).unwrap();
                assert_eq!(unsafe{crate::rune_bridge_patch_layout_v1(&mut host,cmd.as_ptr())},crate::OK);
                frames(&mut rt);
                if size==0. {
                    assert!(rt.find(&key).is_none(),"real unmount {target}/{kind}");
                } else {
                    assert!((actual(&rt)-72.).abs()<0.1,"remount {target}/{kind}: {}",actual(&rt));
                }
            }
        }
        for visible in [false,true] {
            host.change_content(move |s| {s.node("Parent",false)?.visible=visible; Ok(())}).unwrap();
            frames(&mut rt);
            if visible {assert!((actual(&rt)-72.).abs()<0.1,"visibility remount {kind}");}
            else {assert!(rt.find(&key).is_none());}
        }
    }
}

#[test]
fn authored_button_feedback_controls_only_visual_tiles_not_activation() {
    use rune::render::cpu_boot::{attach_text, CpuPainter, Scene, Target};

    const W:u32=224; const H:u32=112;
    fn draw(rt:&mut rune::Runtime<WindowState>, p:&mut CpuPainter, bgra:&mut [u8]) -> usize {
        rt.frame(1./60.);
        p.fill_masks(&mut rt.text.atlas);
        let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(W,H),rt.clear_color())
            .spatial_nodes(rt.spatial_nodes());
        p.paint(&scene,&mut Target::new(bgra,W,H)).unwrap().dirty_tiles
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for authored in [None, Some(true), Some(false)] {
        let mut events=Events::new(Vec::new());
        let host=RuneHost::start(Some(record),(&mut events as *mut Events).cast()).unwrap();
        let card=|name: &str,x,enabled|{
            let mut c=json!({"name":name,"kind":"button","x":x,"y":12,"w":80,"h":50,
                              "text":name,"fill":"#657585","enabled":enabled});
            if let Some(b)=authored {c["button_feedback"]=json!(b);}
            c
        };
        let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":W,"h":H,
            "children":[card("Card",8,true),card("Card2",99,true),
                        {"name":"Off","kind":"button","x":12,"y":76,"w":80,"h":25,
                         "text":"off","enabled":false,"button_feedback":false}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let scope=host.open_gui().unwrap();let client=scope.client();
        let view=client.snapshot(None).unwrap().unwrap();let key=view::node_key(view.stamp,"Card");
        let mut rt=rune::AppSpec::without_init("button feedback",(W as f32,H as f32),view::view)
            .with_state(WindowState::from_snapshot(client,view,None))
            .headless_runtime((W as f32,H as f32),rune::Env::new(true,1.));
        attach_text(&mut rt.text.atlas);
        let mut painter=CpuPainter::new(1); let mut pixels=vec![0;W as usize*H as usize*4];
        rt.pointer_move(208.,97.);
        for _ in 0..36 {draw(&mut rt,&mut painter,&mut pixels);}
        let base=pixels.clone();
        let enabled=authored.unwrap_or(true);
        for (x,y) in [(25.,24.),(125.,24.),(25.,24.)] {
            rt.pointer_move(x,y);
            let tiles=(0..4).map(|_|draw(&mut rt,&mut painter,&mut pixels)).sum::<usize>();
            assert_eq!(tiles>0,enabled,"hover tiles at ({x},{y}), feedback {authored:?}: {tiles}");
            assert_eq!(pixels!=base,enabled,"actual hover pixels");
        }
        let hovered=pixels.clone(); rt.pointer_down(25.,24.);
        for _ in 0..4 {draw(&mut rt,&mut painter,&mut pixels);}
        assert_eq!(pixels!=hovered,enabled,"actual pressed pixels, feedback {authored:?}");
        rt.pointer_up(25.,24.);draw(&mut rt,&mut painter,&mut pixels);
        assert!(rt.elements().iter().any(|e|e.key.as_deref()==Some(key.as_str())&&e.focusable&&!e.disabled));
        rt.key(rune::KeyEvent{key:rune::Key::Enter,mods:Default::default()});
        for _ in 0..3 {draw(&mut rt,&mut painter,&mut pixels);}
        rt.pointer_move(30.,89.);rt.pointer_down(30.,89.);rt.pointer_up(30.,89.);
        draw(&mut rt,&mut painter,&mut pixels);
        let actual:Vec<_>=events.borrow().iter().filter(|(_,kind)|kind=="press").cloned().collect();
        assert_eq!(actual,[("Card".to_owned(),"press".to_owned()),("Card".to_owned(),"press".to_owned())],
                   "actual mouse and focused Return; disabled button cannot activate, {authored:?}");
    }
}

#[test]
fn button_feedback_requires_a_boolean_on_buttons_only() {
    for v in [json!(false),json!(true)] {
        let mut b:UiNode=serde_json::from_value(json!({"name":"B","kind":"button","button_feedback":v})).unwrap();
        assert!(b.prepare(&mut Default::default()).is_ok());
        let mut p:UiNode=serde_json::from_value(json!({"name":"P","kind":"layout","button_feedback":v})).unwrap();
        assert_eq!(p.prepare(&mut Default::default()),Err(crate::INVALID_SCHEMA));
    }
    for bad in [json!(null),json!("false"),json!(0),json!({})] {
        assert!(serde_json::from_value::<UiNode>(json!({"name":"B","kind":"button","button_feedback":bad})).is_err());
    }
}

#[test]
fn stock_button_face_real_icon_caption_focus_and_disabled_art() {
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};
    const W:u32=260; const H:u32=160;
    const PNG:&str="89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d240000001549444154789c6310f920f21f8819188044038801003a1405e043ecdda80000000049454e44ae426082";
    const DISABLED_PNG:&str="89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d240000001549444154789c63f82022f21f8819188044038801003d8405e06b544be30000000049454e44ae426082";
    const SVG:&str="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect x='1' y='1' width='22' height='22' fill='#22dd44'/></svg>";
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for dark in [false,true] {
      let mut events=Events::new(Vec::new());
      let mut host=RuneHost::start(Some(record),(&mut events as *mut Events).cast()).unwrap();
      let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":W,"h":H, "children":[
        {"name":"Action","kind":"button","text":"Store","x":12,"y":12,"w":150,"h":44,"button_feedback":false,
         "button_face":{"icon":{"kind":"png","png":PNG},"size":28,"gap":6}},
        {"name":"Disabled","kind":"button","text":"Inactive","x":12,"y":70,"w":150,"h":44,"enabled":false,
         "button_face":{"icon":{"kind":"png","png":PNG},"disabled_icon":{"kind":"png","png":DISABLED_PNG},"size":28}},
        {"name":"Only","kind":"button","text":"","x":180,"y":12,"w":58,"h":44,
         "button_face":{"icon":{"kind":"svg","svg":SVG},"caption_visible":false,"accessible_name":"Open details","size":28}}
      ]})).unwrap();
      tree.prepare(&mut Default::default()).unwrap();
      host.change(|s|{s.replace_tree(tree);Ok(())}).unwrap();
      let scope=host.open_gui().unwrap();let client=scope.client();
      let view=client.snapshot(None).unwrap().unwrap();let stamp=view.stamp;
      let key=view::node_key(stamp,"Action");
      let mut spec=rune::AppSpec::without_init("button-face",(W as f32,H as f32),view::view);
      spec.poll=Some(poll);
      let mut state=WindowState::from_snapshot(client,view,None);
      state.theme=crate::theme::WindowTheme::preview(dark);
      let mut rt=spec.with_state(state).headless_runtime((W as f32,H as f32),rune::Env::new(dark,1.));
      attach_text(&mut rt.text.atlas);
      let mut painter=CpuPainter::new(1);
      let mut pixels=vec![0;W as usize*H as usize*4];
      let mut draw=|rt:&mut rune::Runtime<WindowState>|{
        for _ in 0..4{rt.frame(1./60.);}
        painter.fill_masks(&mut rt.text.atlas);
        let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(W,H),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&scene,&mut Target::new(&mut pixels,W,H)).unwrap();
        pixels.clone()
      };
      let first=draw(&mut rt);
      let color_count=|image:&[u8],x0:u32,y0:u32,x1:u32,y1:u32,red:bool|->usize{
        let mut n=0;for y in y0..y1{for x in x0..x1{let i=((y*W+x)*4) as usize;
          let [b,g,r,_]:[u8;4]=image[i..i+4].try_into().unwrap();
          if if red {r>g.saturating_add(35)&&r>b.saturating_add(35)} else {g>r.saturating_add(35)&&g>b.saturating_add(35)}{n+=1;}
        }}n
      };
      assert!(color_count(&first,18,16,50,52,false)>20,"genuine green PNG rendered");
      assert!(color_count(&first,18,74,50,110,true)>20,"genuine disabled red PNG rendered");
      for (x,y) in [(25.,28.),(96.,32.)] { rt.pointer_move(x,y);rt.pointer_down(x,y);rt.pointer_up(x,y);draw(&mut rt); }
      assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
      let p=json!({"buttons":[{"id":"Action","face":{"icon":{"kind":"svg","svg":SVG},"position":"right","size":28},"text":"Store updated"}]}).to_string();
      assert_eq!(unsafe{crate::rune_bridge_patch_button_faces_v1(&mut host,p.as_ptr(),p.len())},crate::OK);
      rt.update_if(|s,_|s.refresh());let updated=draw(&mut rt);
      assert_eq!(rt.state.snapshot.stamp.epoch,stamp.epoch);
      assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
      assert!(color_count(&updated,125,16,157,52,false)>20,"right SVG pixels");
      rt.key(rune::KeyEvent{key:rune::Key::Enter,mods:Default::default()});draw(&mut rt);
      rt.pointer_move(25.,88.);rt.pointer_down(25.,88.);rt.pointer_up(25.,88.);draw(&mut rt);
      rt.pointer_move(204.,32.);rt.pointer_down(204.,32.);rt.pointer_up(204.,32.);draw(&mut rt);
      let actual:Vec<_>=events.borrow().iter().filter(|(_,kind)|kind=="press").cloned().collect();
      assert_eq!(actual,[("Action".to_owned(),"press".to_owned()),("Action".to_owned(),"press".to_owned()),
        ("Action".to_owned(),"press".to_owned()),("Only".to_owned(),"press".to_owned())]);
    }
}

#[test]
fn multiline_max_length_utf16_governs_retained_return_paste_selection_and_ime() {
    use super::basic_tests::{form, frames, key, with, Rt};
    fn focus(rt: &mut Rt, name: &str) {
        let mut found = rt.elements().into_iter().filter(|e|
            !e.exiting && e.role == "textbox" && e.label.as_deref() == Some(name));
        let [x, y, w, h] = found.next().expect("actual retained memo textbox").rect;
        assert!(found.next().is_none());
        assert!(w > 0. && h > 0.);
        rt.pointer_down(x + w / 2., y + h / 2.);
        rt.pointer_up(x + w / 2., y + h / 2.);
        frames(rt);
    }
    let field = |name: &str, y, limit, read_only, enabled, text: &str| json!({
        "name":name,"kind":"edit","multiline":true,"x":8,"y":y,"w":230,"h":72,
        "max_length":limit,"read_only":read_only,"enabled":enabled,"text":text
    });
    with(form(vec![
        field("Memo", 0, 5, false, true, ""),
        field("ReadOnly", 78, 5, true, true, "fixed"),
        field("Disabled", 156, 5, false, false, "fixed"),
        field("Unlimited", 234, 0, false, true, ""),
    ]), |rt, host, ev| {
        rt.window_focus(true);
        focus(rt, "Memo");
        assert!(rt.state.fields["Memo"].editor.focused);
        key(rt, rune::Key::Text("x".into()));
        key(rt, rune::Key::Enter); // actual multiline Return inserts LF, not a submit
        assert_eq!(rt.state.fields["Memo"].editor.text, "x\n");
        rt.paste("\u{1f600}e\u{301}");
        frames(rt);
        assert_eq!(rt.state.fields["Memo"].editor.text, "x\n\u{1f600}");
        key(rt, rune::Key::Enter);
        assert_eq!(rt.state.fields["Memo"].editor.text, "x\n\u{1f600}\n");
        let count = ev.borrow().len();
        rt.key(rune::KeyEvent { key: rune::Key::Enter, mods: Default::default() });
        // No transient out-of-budget edit even before polling the host.
        assert_eq!(rt.state.fields["Memo"].editor.text, "x\n\u{1f600}\n");
        key(rt, rune::Key::Text("z".into()));
        assert_eq!(rt.state.fields["Memo"].editor.text, "x\n\u{1f600}\n");
        assert_eq!(ev.borrow().len(), count);

        rt.key(rune::KeyEvent { key: rune::Key::Text("a".into()), mods: rune::Mods {
            ctrl: true, cmd: true, ..Default::default()
        }});
        rt.paste("ab\nc"); // a replacement is budgeted against the selected old text
        frames(rt);
        assert_eq!(rt.state.fields["Memo"].editor.text, "ab\nc");
        let count = ev.borrow().len();
        // The remaining unit cannot accept half a combining grapheme.
        rt.ime(rune::Ime::Preedit("e\u{301}".into(), None, vec![]));
        frames(rt);
        assert_eq!(ev.borrow().len(), count);
        rt.ime(rune::Ime::Commit("e\u{301}".into()));
        frames(rt);
        assert_eq!(rt.state.fields["Memo"].editor.text, "ab\nc");
        assert_eq!(ev.borrow().len(), count);
        rt.ime(rune::Ime::Commit("\u{5b57}z".into()));
        frames(rt);
        assert_eq!(rt.state.fields["Memo"].editor.text, "ab\nc\u{5b57}");
        assert_eq!(ev.borrow().len(), count + 1);
        let committed = host.run(|s| Ok(s.node("Memo", false)?.edit_state().unwrap().text.clone())).unwrap();
        assert_eq!(committed, "ab\nc\u{5b57}");
        assert!(ev.borrow().iter().all(|(id, kind, _)| id == "Memo" && kind == "change"));

        // Owner patch remains quiet; actual readonly/disabled controls reject user ingress.
        let count = ev.borrow().len();
        host.change(|s| s.node("ReadOnly", false)?.set_text("a\r\nb".into())).unwrap();
        frames(rt);
        focus(rt, "ReadOnly");
        rt.ime(rune::Ime::Commit("x".into()));
        key(rt, rune::Key::Enter);
        assert_eq!(rt.state.fields["ReadOnly"].editor.text, "a\r\nb");
        focus(rt, "Disabled");
        assert!(!rt.state.fields["Disabled"].editor.focused);
        assert_eq!(rt.state.fields["Disabled"].editor.text, "fixed");
        assert_eq!(ev.borrow().len(), count);
        focus(rt, "Unlimited");
        assert!(rt.state.fields["Unlimited"].editor.focused);
        rt.paste("long\n\u{1f600} text");
        frames(rt);
        assert_eq!(rt.state.fields["Unlimited"].editor.text, "long\n\u{1f600} text");
    });
}
