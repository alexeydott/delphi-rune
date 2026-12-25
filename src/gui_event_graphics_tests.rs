// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::super::{pointer::InputState, view, WindowState};
use crate::{host::WINDOW_TEST_LOCK, RuneHost, UiNode};
use rune::{Key, KeyEvent, Mods, PhysicalInput, PhysicalKeyCode};
use serde_json::{json, Value};
use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::ffi::{c_char, c_void, CStr};
use std::path::PathBuf;
use std::rc::Rc;

type Captured = RefCell<Vec<(String, String, Value)>>;
extern "C" fn record(
    user: *mut c_void,
    id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // All four arguments are borrowed from the synchronous bridge dispatch. The test owns the sink.
    unsafe {
        let captured = &*user.cast::<Captured>();
        if let (Ok(id), Ok(kind), Ok(value)) = (
            CStr::from_ptr(id).to_str(),
            CStr::from_ptr(kind).to_str(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()),
        ) {
            captured
                .borrow_mut()
                .push((id.to_owned(), kind.to_owned(), value));
        }
    }
}
#[test]
fn rune_routes_visible_drops_shortcuts_and_filters_typing_and_key_repeat() {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut captured = Captured::new(Vec::new());
    let host = RuneHost::start(Some(record), (&mut captured as *mut Captured).cast()).unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"name":"F","kind":"form","w":360,"h":240,"children":[
        {"name":"scope","kind":"layout","w":330,"h":210,"children":[
          {"name":"drop","kind":"rect","x":10,"y":12,"w":175,"h":65,"event_graphics":{"file_drop":true},"children":[
             {"name":"instruction","kind":"label","text":"Drop here","w":160,"h":45}]},
          {"name":"action","kind":"button","x":15,"y":91,"w":99,"h":32,"event_graphics":{"shortcuts":["ctrl+shift+j","F7"]}},
          {"name":"marker","kind":"rect","x":10,"y":198,"w":12,"h":10,"event_graphics":{"motion":[150,0]}},
          {"name":"field","kind":"edit","x":15,"y":146,"w":170,"h":38}]},
        {"name":"zero_area","kind":"button","w":0,"h":10,"event_graphics":{"shortcuts":["F7"]}},
        {"name":"hidden","kind":"layout","visible":false,"children":[{"name":"hidden_action","kind":"button","event_graphics":{"shortcuts":["F7"]}}]}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let marker_key = view::node_key(snapshot.stamp, "marker");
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
        close_query: None,
        client,
        snapshot,
        fields: BTreeMap::new(),
        has_owner_editor: false,
        viewport_offsets: BTreeMap::new(),

        shutdown: Rc::new(Cell::new(None)),
        pointer: InputState::default(),
        nav: Default::default(),
        inputs: Default::default(),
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
    let mut spec = rune::AppSpec::without_init("events", (360., 240.), view::view);
    spec.poll = Some(super::super::poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((360., 240.), rune::Env::new(true, 1.));
    let frame = |rt: &mut rune::Runtime<WindowState>| {
        rt.frame(1. / 60.);
        rt.frame(1. / 60.);
    };
    frame(&mut rt);
    let initial = rt.find(&marker_key).unwrap().0;
    host.change(|s| {
        s.node("marker", false)?.value = 1.;
        Ok(())
    })
    .unwrap();
    let mut samples = Vec::new();
    for _ in 0..50 {
        rt.frame(1. / 60.);
        samples.push(rt.find(&marker_key).unwrap().0);
    }
    assert!(
        samples
            .iter()
            .any(|&v| v > initial + 2. && v < initial + 148.),
        "no intermediate spring frame: {samples:?}"
    );
    assert!(
        (samples.last().unwrap() - initial - 150.).abs() < 1.,
        "spring missed destination: {samples:?}"
    );
    let files = vec![
        PathBuf::from("C:/offline/пример.txt"),
        PathBuf::from("C:/offline/图片.svg"),
    ];
    rt.drag_files(files.clone(), Some((40., 32.)));
    frame(&mut rt);
    assert!(
        rt.drop_hovered().is_some(),
        "descendant label blocked parent file target"
    );
    rt.drop_files(files.clone(), Some((40., 32.)));
    frame(&mut rt);
    let drops = || {
        captured
            .borrow()
            .iter()
            .filter(|e| e.1 == "file_drop")
            .cloned()
            .collect::<Vec<_>>()
    };
    assert_eq!(
        drops(),
        vec![(
            String::from("drop"),
            String::from("file_drop"),
            json!({"paths":["C:/offline/пример.txt","C:/offline/图片.svg"]})
        )]
    );
    rt.drag_files(files.clone(), Some((340., 225.)));
    frame(&mut rt);
    rt.drop_files(files.clone(), Some((340., 225.)));
    frame(&mut rt);
    assert_eq!(drops().len(), 1);
    // This consumer only receives paths. It must not advertise move/link to an OLE source.
    let at = Some((40., 32.));
    for allowed in [rune::DragOperations::MOVE, rune::DragOperations::LINK] {
        rt.drag_files_with(files.clone(), at, Mods::NONE, allowed);
        frame(&mut rt);
        assert_eq!(
            rt.drop_feedback().and_then(|f| f.operation()),
            None,
            "path-only target advertised source-only operation {allowed:?}"
        );
        rt.drop_files_with(files.clone(), at, Mods::NONE, allowed, None);
        frame(&mut rt);
        assert_eq!(drops().len(), 1, "refused operation reached Delphi");
    }
    let shift = Mods {
        shift: true,
        ..Mods::NONE
    };
    let allowed = rune::DragOperations::COPY | rune::DragOperations::MOVE;
    rt.drag_files_with(files.clone(), at, shift, allowed);
    frame(&mut rt);
    assert_eq!(
        rt.drop_feedback().and_then(|f| f.operation()),
        Some(rune::DragOperation::Copy)
    );
    rt.drag_files_leave();
    frame(&mut rt);

    // A platform can also report an already-negotiated operation on direct delivery.
    rt.drop_files_with(
        files.clone(),
        at,
        shift,
        allowed,
        Some(rune::DragOperation::Move),
    );
    frame(&mut rt);
    assert_eq!(drops().len(), 1, "a committed non-Copy drop reached Delphi");

    let shortcuts = || {
        captured
            .borrow()
            .iter()
            .filter(|e| e.1 == "shortcut")
            .cloned()
            .collect::<Vec<_>>()
    };
    let f7 = KeyEvent {
        key: Key::Function(7),
        mods: Mods::NONE,
    };
    rt.key(f7.clone());
    frame(&mut rt);
    assert_eq!(
        shortcuts(),
        vec![("action".into(), "shortcut".into(), json!({"chord":"F7"}))]
    );
    let ctrl = Mods {
        cmd: true,
        ctrl: true,
        shift: true,
        ..Mods::NONE
    };
    let ev = KeyEvent {
        key: Key::Command('j'),
        mods: ctrl,
    };
    rt.key_with(ev.clone(), PhysicalKeyCode::KeyJ, Some('j'));
    frame(&mut rt);
    assert_eq!(shortcuts()[1].2, json!({"chord":"ctrl+shift+j"}));
    rt.physical_key_input(
        PhysicalInput::Key {
            key: PhysicalKeyCode::KeyJ,
            mods: ctrl,
            pressed: true,
            repeat: true,
            text: None,
            consumed_mods: Default::default(),
        },
        ev,
        Some('j'),
    );
    frame(&mut rt);
    assert_eq!(shortcuts().len(), 2, "key repeat delivered twice");
    rt.pointer_down(45., 164.);
    rt.pointer_up(45., 164.);
    frame(&mut rt);
    rt.key(f7.clone());
    frame(&mut rt);
    assert_eq!(shortcuts().len(), 2, "typing focus leaked a shortcut");
    host.change(|s| {
        s.node("scope", false)?.visible = false;
        Ok(())
    })
    .unwrap();
    frame(&mut rt);
    rt.key(f7);
    rt.drop_files(files, Some((40., 32.)));
    frame(&mut rt);
    assert_eq!(shortcuts().len(), 2);
    assert_eq!(drops().len(), 1);
}
