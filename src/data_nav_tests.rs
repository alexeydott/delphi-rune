// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use serde_json::json;
use std::collections::HashSet;
fn node(kind: &str, s: serde_json::Value) -> UiNode {
    serde_json::from_value(json!({"name":"under-test","kind":kind,"data_nav":s})).unwrap()
}
fn table() -> UiNode {
    node(
        "table",
        json!({"columns":[{"key":"col","label":"Size","width":120.0}],"rows":[{"key":"a","cells":["10"]},{"key":"b","cells":["2"]},{"key":"c","cells":["2"]}],"active":"a"}),
    )
}
#[test]
fn sorts_numerically_keeps_equal_rows_stable_and_selection_by_id() {
    let mut n = table();
    assert!(n.prepare(&mut HashSet::new()).is_ok());
    for (desc, expected) in [(false, ["b", "c", "a"]), (true, ["a", "b", "c"])] {
        Action::Sort {
            key: "col".into(),
            descending: desc,
        }
        .apply(&mut n)
        .unwrap();
        let s = &n.data_nav.as_ref().unwrap().0;
        assert_eq!(
            s.rows.iter().map(|r| r.key.as_str()).collect::<Vec<_>>(),
            expected
        );
        assert_eq!(&s.active, "a");
    }
}
#[test]
fn bad_resize_is_atomic_against_snapshot_and_rejects_nonfinite_values() {
    let mut n = table();
    let before = n.data_nav.as_ref().unwrap().0.clone();
    for widths in [
        vec![("col".into(), 170.0), ("missing".into(), 180.0)],
        vec![("col".into(), f32::NAN)],
        vec![],
        vec![("col".into(), 9.0)],
    ] {
        assert!(Action::Columns { widths }.apply(&mut n).is_err());
        assert!(Arc::ptr_eq(&before, &n.data_nav.as_ref().unwrap().0));
    }
    Action::Columns {
        widths: vec![("col".into(), 170.0)],
    }
    .apply(&mut n)
    .unwrap();
    assert_eq!(before.columns[0].width, 120.0);
    assert_eq!(n.data_nav.unwrap().0.columns[0].width, 170.0);
}
#[test]
fn invalid_or_out_of_order_hierarchies_never_reach_kit() {
    for s in [
        json!({"entries":[{"key":"x","parent":"gone","label":"X"}]}),
        json!({"entries":[{"key":"x","label":"1"},{"key":"x","label":"2"}]}),
        json!({"entries":[{"key":"x","label":"1"}],"active":"absent"}),
    ] {
        assert!(validate(&node("tree", s)).is_err())
    }
    let mut tree = node(
        "tree",
        json!({"entries":[{"key":"p","label":"Root"},{"key":"q","parent":"p","label":"Q"}]}),
    );
    assert!(validate(&tree).is_ok());
    assert!(Action::Expand {
        key: "q".into(),
        open: true
    }
    .apply(&mut tree)
    .is_err());
    Action::Expand {
        key: "p".into(),
        open: true,
    }
    .apply(&mut tree)
    .unwrap();
    assert!(tree.data_nav.unwrap().0.entries[0].expanded);
}
#[test]
fn cannot_operate_wrong_kind_and_disclosure_hides_only_interactive_descendants() {
    let mut n = node("disclosure", json!({"open":false}));
    n.children
        .push(serde_json::from_value(json!({"kind":"label","name":"detail"})).unwrap());
    n.prepare(&mut HashSet::new()).unwrap();
    assert!(n.find("detail", false).is_some());
    assert!(n.find("detail", true).is_none());
    assert!(Action::Select {
        key: "missing".into()
    }
    .apply(&mut n)
    .is_err());
    Action::Disclosure { open: true }.apply(&mut n).unwrap();
    assert!(n.find("detail", true).is_some());
}
#[test]
fn tabstrip_has_stable_keys_and_validates_tab_count() {
    assert!(validate(&node("tabs", json!({}))).is_err());
    let mut tabs = node(
        "tabs",
        json!({"entries":[{"key":"a","label":"Alpha"},{"key":"b","label":"Beta"}],"active":"a"}),
    );
    tabs.prepare(&mut HashSet::new()).unwrap();
    Action::Select { key: "b".into() }.apply(&mut tabs).unwrap();
    assert_eq!(tabs.data_nav.unwrap().0.active, "b");
}
#[test]
fn explicit_empty_views_are_inert_and_do_not_weaken_existing_schema_validation() {
    for k in ["table", "tabs"] {
        let mut n = node(k, json!({"empty_view":true}));
        n.prepare(&mut HashSet::new()).unwrap();
        assert!(Action::Select {
            key: "hidden".into()
        }
        .apply(&mut n)
        .is_err());
        assert!(Action::Sort {
            key: "hidden".into(),
            descending: false
        }
        .apply(&mut n)
        .is_err());
        for v in [
            json!({"empty_view":true, "active":"missing"}),
            json!({"empty_view":true, "rows":[{"key":"r","cells":[]}]}),
            json!({"empty_view":true, "entries":[{"key":"k","label":"A"}]}),
        ] {
            assert!(validate(&node(k, v)).is_err());
        }
    }
    assert!(validate(&node("tree", json!({"empty_view":true}))).is_err());
}
#[test]
fn split_requires_two_children_and_finite_ratio() {
    let mut n = node("split", json!({"ratio":0.4}));
    assert!(validate(&n).is_err());
    for key in ["a", "b"] {
        n.children
            .push(serde_json::from_value(json!({"kind":"layout","name":key})).unwrap())
    }
    assert!(validate(&n).is_ok());
    for bad in [-0.1, f32::NAN, 1.1] {
        assert!(Action::Split { ratio: bad }.apply(&mut n).is_err());
    }
    Action::Split { ratio: 0.72 }.apply(&mut n).unwrap();
    assert_eq!(n.data_nav.unwrap().0.ratio, 0.72);
}

#[test]
fn closed_dock_returns_body_space_and_reopening_restores_layout() {
    let mut n: UiNode = serde_json::from_value(
        json!({"kind":"form","name":"Root","w":200,"h":150,"fmx_layout":true,"children":[
        {"kind":"disclosure","name":"d","align":"top","w":200,"h":68,"data_nav":{"open":true}},
        {"kind":"layout","name":"body","align":"client","w":200,"h":82,"y":68}
        ]}),
    )
    .unwrap();
    n.prepare(&mut HashSet::new()).unwrap();
    let original = n.layout_for_viewport(200., 150.);
    assert_eq!(original.children[1].y, 68.);
    Action::Disclosure { open: false }
        .apply(&mut n.children[0])
        .unwrap();
    let closed = n.layout_for_viewport(200., 150.);
    assert_eq!(closed.children[0].h, 32.);
    assert_eq!((closed.children[1].y, closed.children[1].h), (32., 118.));
    Action::Disclosure { open: true }
        .apply(&mut n.children[0])
        .unwrap();
    assert_eq!(n.layout_for_viewport(200., 150.).children[1].y, 68.);
}
#[cfg(any(windows, target_os = "linux"))]
#[test]
fn offline_data_png_uses_real_widgets_and_tracks_selection_without_callbacks() {
    let mut n = node(
        "tabs",
        json!({"entries":[{"key":"a","label":"First"},{"key":"b","label":"Second"}],"active":"a"}),
    );
    n.w = 400.;
    n.h = 40.;
    n.prepare(&mut HashSet::new()).unwrap();
    let dir = tempfile::tempdir().unwrap();
    let png = |n: &UiNode, file: &str| {
        let p = dir.path().join(file);
        crate::rune_renderer::render_tree_to_png_file(Some(n), 400, 40, p.to_str().unwrap())
            .unwrap();
        std::fs::read(p).unwrap()
    };
    let before = png(&n, "a.png");
    Action::Select { key: "b".into() }.apply(&mut n).unwrap();
    let after = png(&n, "b.png");
    assert_ne!(before, after);
    assert_eq!(after, png(&n, "repeat.png"));
}

#[test]
fn disabled_items_cannot_be_activated_by_patches_or_gui_callbacks() {
    for kind in ["tabs", "tree"] {
        let mut n = node(
            kind,
            json!({"entries":[{"key":"a","label":"A"},{"key":"b","label":"B","enabled":false}],"active":"a"}),
        );
        n.prepare(&mut HashSet::new()).unwrap();
        assert!(Action::Select { key: "b".into() }.apply(&mut n).is_err());
        assert_eq!(n.data_nav.unwrap().0.active, "a");
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn offline_closed_disclosure_never_paints_its_children() {
    let mut node:UiNode=serde_json::from_value(json!({"name":"section","kind":"disclosure","w":200,"h":90,
      "data_nav":{"open":true,"title":"Fold"},"children":[{"name":"swatch","kind":"rect","w":120,"h":28,"x":4,"y":0,"fill":"#fc0302"}]})).unwrap();
    node.prepare(&mut HashSet::new()).unwrap();
    let red = |n: &UiNode| {
        crate::gui::preview_widgets(n, 200, 90)
            .unwrap()
            .as_chunks::<4>()
            .0
            .iter()
            .filter(|p| p[0] >= 245 && p[1] < 12 && p[2] < 12 && p[3] > 200)
            .count()
    };
    assert!(red(&node) > 100, "open body must really paint");
    Action::Disclosure { open: false }.apply(&mut node).unwrap();
    assert_eq!(
        red(&node),
        0,
        "the hidden body must not leak into exported pixels"
    );
}

fn editable_table() -> UiNode {
    node(
        "table",
        json!({"columns":[{"key":"a","label":"A","width":120.0,"editable":true},
        {"key":"b","label":"B","width":100.0}],"rows":[{"key":"r0","cells":["10","guard"]},
        {"key":"r1","cells":["2","other"]}],"active":"r0"}),
    )
}
fn edit(row: &str, col: &str, old: &str, new: &str) -> CellWrite {
    CellWrite {
        row: row.into(),
        column: col.into(),
        previous: old.into(),
        value: new.into(),
    }
}
#[test]
fn edit_cells_is_keyed_atomic_and_compares_previous_while_sorting() {
    let mut n = editable_table();
    n.prepare(&mut Default::default()).unwrap();
    Action::Sort {
        key: "a".into(),
        descending: false,
    }
    .apply(&mut n)
    .unwrap();
    let before = n.data_nav.as_ref().unwrap().0.clone();
    for bad in [
        edit("r1", "b", "other", "readonly"),
        edit("r1", "missing", "", "hidden"),
        edit("bad", "a", "", "missing"),
        edit("r1", "a", "old", "stale"),
        edit("r1", "a", "2", "two\nlines"),
        edit("r1", "a", "2", &"x".repeat(4097)),
        edit("r0", "a", "10", "duplicate"),
    ] {
        assert!(Action::EditCells {
            edits: vec![edit("r0", "a", "10", "new"), bad]
        }
        .apply(&mut n)
        .is_err());
        assert!(Arc::ptr_eq(&before, &n.data_nav.as_ref().unwrap().0));
    }
    let a = Action::EditCells {
        edits: vec![edit("r0", "a", "10", "0"), edit("r1", "a", "2", "東京😀")],
    };
    a.check_proposal(&n).unwrap();
    assert!(Arc::ptr_eq(&before, &n.data_nav.as_ref().unwrap().0));
    a.apply(&mut n).unwrap();
    let next = &n.data_nav.as_ref().unwrap().0;
    assert_eq!(next.rows[0].key, "r0");
    assert_eq!(next.rows[1].cells, ["東京😀", "other"]);
    assert_eq!(next.active, "r0");
    assert_eq!(a.apply(&mut n), Err(crate::STALE));
    assert_ne!(before.rows[0].cells[0], "東京😀");
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn unhandled_and_vetoed_cell_proposals_never_change_snapshot() {
    use crate::{host::WINDOW_TEST_LOCK, RuneHost};
    use std::{
        cell::RefCell,
        ffi::{c_char, c_void, CStr},
    };
    extern "C" fn veto(
        ctx: *mut c_void,
        _id: *const c_char,
        kind: *const c_char,
        payload: *const c_char,
    ) {
        // No acknowledgement: represents ignored, vetoed, or failed Delphi validation.
        let log = unsafe { &*ctx.cast::<RefCell<Vec<(String, String)>>>() };
        log.borrow_mut().push((
            unsafe { CStr::from_ptr(kind) }.to_str().unwrap().into(),
            unsafe { CStr::from_ptr(payload) }.to_str().unwrap().into(),
        ));
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for with_cb in [false, true] {
        let mut events = RefCell::<Vec<(String, String)>>::default();
        let host = RuneHost::start(
            if with_cb { Some(veto) } else { None },
            (&mut events as *mut RefCell<_>).cast(),
        )
        .unwrap();
        let mut tree = editable_table();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(move |s| {
            s.replace_tree(tree);
            Ok(())
        })
        .unwrap();
        let scope = host.open_gui().unwrap();
        let gui = scope.client();
        let snap = gui.snapshot(None).unwrap().unwrap();
        let a = Action::EditCells {
            edits: vec![edit("r0", "a", "10", "No")],
        };
        let result = gui.data_nav(snap.stamp, "under-test", a);
        assert_eq!(
            result,
            if with_cb {
                Ok(())
            } else {
                Err(crate::NO_CALLBACK)
            }
        );
        assert!(
            gui.snapshot(Some(snap.stamp)).unwrap().is_none(),
            "no optimistic mutation"
        );
        assert_eq!(events.borrow().len(), usize::from(with_cb));
        if with_cb {
            assert_eq!(events.borrow()[0].0, "edit_cells");
        }
    }
}

#[test]
fn tab_page_keys_keep_model_without_exposing_inactive_subtrees() {
    let source = json!({"name":"tabs","kind":"tabs","w":200,"h":130,
        "data_nav":{"active":"first","tab_header":{"position":"top","height":32},
         "entries":[{"key":"first","label":"A","page":"pageA"},{"key":"second","label":"A","page":"pageB"},
            {"key":"bare","label":"A"}]},
        "children":[{"name":"pageB","kind":"layout","children":[{"name":"editB","kind":"edit","text":"old"}]},
                    {"name":"pageA","kind":"layout","children":[{"name":"pressA","kind":"button"}]}]});
    let mut tab: UiNode = serde_json::from_value(source.clone()).unwrap();
    tab.prepare(&mut HashSet::new()).unwrap();
    assert!(tab.find("editB", true).is_none());
    tab.find("editB", false)
        .unwrap()
        .set_text("kept".into())
        .unwrap();
    Action::Select {
        key: "second".into(),
    }
    .apply(&mut tab)
    .unwrap();
    assert!(tab.find("pressA", true).is_none());
    assert_eq!(tab.find("editB", true).unwrap().display_text(), "kept");
    Action::Select { key: "bare".into() }
        .apply(&mut tab)
        .unwrap();
    assert!(tab.presented_range().is_empty());
    assert!(tab.find("editB", true).is_none());
    let mut disabled = source.clone();
    disabled["data_nav"]["entries"][0]["enabled"] = json!(false);
    let mut tab: UiNode = serde_json::from_value(disabled).unwrap();
    tab.prepare(&mut HashSet::new()).unwrap();
    assert_eq!(tab.presented_range().len(), 1);
    // Even an owner explicitly enabling the wrapper cannot enable its disabled tab header.
    tab.find("pageA", false).unwrap().enabled = true;
    assert!(tab.find("pressA", true).is_none());
    assert!(tab.interactive_range().is_empty());
    for (pointer, value) in [
        ("/data_nav/entries/0/page", json!("not-in-tree")),
        ("/data_nav/entries/1/page", json!("pageA")),
        ("/data_nav/tab_header/height", json!(-1)),
        ("/children/1/kind", json!("button")),
    ] {
        let mut bad = source.clone();
        *bad.pointer_mut(pointer).unwrap() = value;
        let mut tab: UiNode = serde_json::from_value(bad).unwrap();
        assert_eq!(tab.prepare(&mut HashSet::new()), Err(INVALID_SCHEMA));
    }
}
