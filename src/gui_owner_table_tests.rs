// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual Rune Table/EditableGrid gestures against owner-controlled snapshots.
use super::*;
use crate::{
    data_nav::{owner, Column, Row},
    gui::{poll, view, WindowState},
    host::WINDOW_TEST_LOCK,
    RuneHost,
};
use rune::{Key, KeyEvent};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

type Events = RefCell<Vec<(String, Value)>>;
extern "C" fn record(
    ctx: *mut c_void,
    _id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    let events = unsafe { &*ctx.cast::<Events>() };
    events.borrow_mut().push((
        unsafe { CStr::from_ptr(kind) }.to_str().unwrap().into(),
        serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes()).unwrap(),
    ));
}
fn snapshot(editable: bool, selection: owner::Selection) -> owner::Snapshot {
    owner::Snapshot {
        columns: ["left", "right"]
            .into_iter()
            .map(|id| Column {
                key: id.into(),
                label: "Same header".into(),
                width: 120.0,
                editable,
            })
            .collect(),
        rows: ["i:9007199254740993", "s:東京😀"]
            .into_iter()
            .map(|id| Row {
                key: id.into(),
                cells: vec!["same".into(), "same".into()],
            })
            .collect(),
        selection,
        sort: None,
    }
}
fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..4 {
        rt.frame(0.016);
    }
}
fn area(rt: &rune::Runtime<WindowState>, key: &str) -> [f32; 4] {
    rt.elements()
        .into_iter()
        .filter(|e| {
            !e.exiting && e.key.as_deref() == Some(key) && e.rect[2] > 0.0 && e.rect[3] > 0.0
        })
        .min_by(|a, b| {
            a.rect[1]
                .total_cmp(&b.rect[1])
                .then(a.rect[0].total_cmp(&b.rect[0]))
        })
        .unwrap_or_else(|| {
            panic!(
                "missing {key}, keys {:?}",
                rt.elements()
                    .iter()
                    .filter_map(|e| e.key.as_deref())
                    .collect::<Vec<_>>()
            )
        })
        .rect
}
fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let [x, y, w, h] = area(rt, key);
    let (x, y) = (x + w * 0.5, y + h * 0.5);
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
fn run(
    editable: bool,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Events, Version),
) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":420,"h":270,"children":[
        {"kind":"table","name":"Grid","x":12,"y":12,"w":360,"h":210,"data_nav":{"empty_view":true,"title":"Owner table"}},
        {"kind":"edit","name":"Other","x":12,"y":230,"w":190,"h":30,"text":"unrelated"}
    ]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let version = host
        .change(move |s| {
            s.replace_tree(tree);
            s.owner_table_patch(
                "Grid",
                owner::Patch::Install {
                    snapshot: snapshot(
                        editable,
                        owner::Selection::Key("i:9007199254740993".into()),
                    ),
                },
            )
        })
        .unwrap();
    let gui = host.open_gui().unwrap();
    let client = gui.client();
    let state = WindowState::from_snapshot(
        client.clone(),
        client.snapshot(None).unwrap().unwrap(),
        None,
    );
    let mut spec = rune::AppSpec::without_init("Owner table probe", (420., 270.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((420., 270.), rune::Env::new(true, 1.0));
    frames(&mut rt);
    test(&mut rt, &host, &events, version)
}
fn proposal(events: &Events, op: &str) -> Value {
    events
        .borrow()
        .iter()
        .rev()
        .find(|(kind, p)| kind == "table_proposal" && p["action"]["op"] == op)
        .unwrap_or_else(|| panic!("missing proposal {op}; events {:?}", events.borrow()))
        .1
        .clone()
}

#[test]
fn rejected_native_table_selection_sort_and_resize_reconcile_without_echo() {
    run(false, |rt, host, events, version| {
        click(rt, "s:東京😀");
        assert_eq!(proposal(events, "select")["action"]["key"], "s:東京😀");
        assert!(rt.state.nav.tables["Grid"]
            .model
            .is_selected("i:9007199254740993"));
        assert!(!rt.state.nav.tables["Grid"].model.is_selected("s:東京😀"));
        click(rt, "left");
        assert_eq!(proposal(events, "sort")["action"]["key"], "left");
        assert!(rt.state.nav.tables["Grid"].model.sort().is_none());
        let [x, y, w, h] = area(rt, "resize");
        let (x, y) = (x + w * 0.5, y + h * 0.5);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_move(x + 24., y);
        frames(rt);
        rt.pointer_up(x + 24., y);
        frames(rt);
        let resize = proposal(events, "columns");
        assert!(!resize["action"]["widths"].as_array().unwrap().is_empty());
        assert_eq!(
            rt.state.nav.tables["Grid"].model.column_width("left"),
            Some(120.)
        );
        assert_eq!(
            rt.state.nav.tables["Grid"].source.owner_version,
            Some(version)
        );
        let count = events.borrow().len();
        let mut accepted = snapshot(false, owner::Selection::Key("s:東京😀".into()));
        accepted.rows.reverse();
        accepted.columns[0].width = 156.;
        accepted.sort = Some(owner::Sort {
            key: "left".into(),
            descending: true,
        });
        host.change_content(move |s| {
            s.owner_table_patch(
                "Grid",
                owner::Patch::Replace {
                    expected: version,
                    snapshot: accepted,
                },
            )
        })
        .unwrap();
        frames(rt);
        assert!(rt.state.nav.tables["Grid"].model.is_selected("s:東京😀"));
        assert_eq!(
            rt.state.nav.tables["Grid"].model.sort(),
            Some(("left", SortDir::Descending))
        );
        assert_eq!(
            rt.state.nav.tables["Grid"].model.column_width("left"),
            Some(156.)
        );
        assert_eq!(rt.state.nav.tables["Grid"].source.rows[0].key, "s:東京😀");
        assert_eq!(
            events.borrow().len(),
            count,
            "source publication must not echo events"
        );
    })
}

#[test]
fn editable_owner_veto_and_replacement_do_not_retarget_inline_draft() {
    run(true, |rt, host, events, version| {
        let cell = |rt: &rune::Runtime<WindowState>, r, c| {
            rt.state.nav.tables["Grid"]
                .editor
                .cell_key(rune_kit_core::CellCoord::new(r, c))
        };
        let second = cell(rt, 1, 0);
        click(rt, &second);
        assert_eq!(proposal(events, "select")["action"]["key"], "s:東京😀");
        assert_eq!(
            rt.state.nav.tables["Grid"]
                .editor
                .active_cell()
                .unwrap()
                .row,
            0
        );
        let first = cell(rt, 0, 0);
        click(rt, &first);
        key(rt, Key::Function(2));
        assert!(rt.state.nav.tables["Grid"].editor.is_editing());
        key(rt, Key::Text("draft".into()));
        key(rt, Key::Enter);
        let receipt = proposal(events, "edit_cells");
        let edit = &receipt["action"]["edits"][0];
        assert_eq!(edit["row"], "i:9007199254740993");
        assert_eq!(edit["column"], "left");
        assert_eq!(edit["previous"], "same");
        assert_ne!(edit["value"], "same");
        assert_eq!(rt.state.nav.tables["Grid"].source.rows[0].cells[0], "same");
        click(rt, &first);
        key(rt, Key::Function(2));
        assert!(rt.state.nav.tables["Grid"].editor.is_editing());
        key(rt, Key::Text("stale".into()));
        let mut reordered = snapshot(true, owner::Selection::Keep);
        reordered.columns.swap(0, 1); // the texts are deliberately identical
        host.change_content(move |s| {
            s.owner_table_patch(
                "Grid",
                owner::Patch::Replace {
                    expected: version,
                    snapshot: reordered,
                },
            )
        })
        .unwrap();
        frames(rt);
        assert!(!rt.state.nav.tables["Grid"].editor.is_editing());
        assert_eq!(
            rt.state.nav.tables["Grid"]
                .editor
                .active_cell()
                .unwrap()
                .col,
            1
        );
        let count = events
            .borrow()
            .iter()
            .filter(|(_, p)| p["action"]["op"] == "edit_cells")
            .count();
        key(rt, Key::Enter);
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(_, p)| p["action"]["op"] == "edit_cells")
                .count(),
            count
        );
    })
}

#[test]
fn owner_scope_retirement_cancels_held_resize_without_an_intermediate_hidden_frame() {
    run(false, |rt, host, events, version| {
        let key_before = rt.state.nav.tables["Grid"]
            .source
            .owner_scope
            .unwrap()
            .token;
        let [x, y, w, h] = area(rt, "resize");
        let (x, y) = (x + w * 0.5, y + h * 0.5);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_move(x + 35., y);
        frames(rt);
        assert!(
            rt.state.nav.tables["Grid"]
                .model
                .column_width("left")
                .is_some_and(|w| w > 120.),
            "the genuine drag reached its provisional width"
        );
        let count = events.borrow().len();
        for visible in [false, true] {
            host.change_content(move |s| {
                s.node("Grid", false)?.visible = visible;
                s.invalidate_control_scope();
                Ok(())
            })
            .unwrap();
        }
        // Only the final visible state is rendered, not the hidden one.
        frames(rt);
        let grid = &rt.state.nav.tables["Grid"];
        assert_ne!(grid.source.owner_scope.unwrap().token, key_before);
        assert_eq!(grid.source.owner_version, Some(version));
        assert_eq!(grid.model.column_width("left"), Some(120.));
        rt.pointer_up(x + 35., y);
        frames(rt);
        assert_eq!(
            events.borrow().len(),
            count,
            "late release cannot create a new owner proposal"
        );
        assert_eq!(
            rt.state.nav.tables["Grid"].model.column_width("left"),
            Some(120.)
        );
    })
}

#[test]
fn unrelated_scope_change_preserves_edit_draft_but_owner_hide_show_retires_it() {
    run(true, |rt, host, events, version| {
        let cell = rt.state.nav.tables["Grid"]
            .editor
            .cell_key(rune_kit_core::CellCoord::new(0, 0));
        click(rt, &cell);
        key(rt, Key::Function(2));
        assert!(rt.state.nav.tables["Grid"].editor.is_editing());
        key(rt, Key::Text("draft".into()));
        let old = rt.state.nav.tables["Grid"].source.clone();
        let draft = rt.state.nav.tables["Grid"].editor.editor().text.clone();
        host.change_content(move |s| {
            s.node("Other", false)?.enabled = false;
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        frames(rt);
        let grid = &rt.state.nav.tables["Grid"];
        assert!(
            Arc::ptr_eq(&old, &grid.source),
            "continuously eligible owner does not replace its snapshot"
        );
        assert!(grid.editor.is_editing());
        assert_eq!(grid.editor.editor().text, draft);
        let count = events
            .borrow()
            .iter()
            .filter(|(_, p)| p["action"]["op"] == "edit_cells")
            .count();
        for enabled in [false, true] {
            host.change_content(move |s| {
                s.node("Grid", false)?.enabled = enabled;
                s.invalidate_control_scope();
                Ok(())
            })
            .unwrap();
        }
        // No intervening disabled frame. Exact token still retires the draft.
        frames(rt);
        let grid = &rt.state.nav.tables["Grid"];
        assert_ne!(grid.source.owner_scope, old.owner_scope);
        assert_eq!(grid.source.owner_version, Some(version));
        assert!(!grid.editor.is_editing());
        key(rt, Key::Enter);
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(_, p)| p["action"]["op"] == "edit_cells")
                .count(),
            count
        );
        assert_eq!(rt.state.nav.tables["Grid"].source.rows[0].cells[0], "same");
    })
}
