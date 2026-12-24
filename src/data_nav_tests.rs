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

// These are intentionally synthetic owner snapshots; exercise the internal
// model directly until a public owner transport is introduced.
fn owner_snapshot(
    cols: &[&str],
    rows: &[(&str, &[&str])],
    selection: owner::Selection,
) -> owner::Snapshot {
    owner::Snapshot {
        columns: cols
            .iter()
            .map(|id| Column {
                key: (*id).into(),
                label: (*id).into(),
                width: 100.0,
                editable: true,
            })
            .collect(),
        rows: rows
            .iter()
            .map(|(id, cells)| Row {
                key: (*id).into(),
                cells: cells.iter().map(|s| (*s).into()).collect(),
            })
            .collect(),
        selection,
        sort: None,
    }
}

fn owned_table() -> (UiNode, owner::Version) {
    let mut n = table();
    let version = owner_snapshot(
        &["left", "right"],
        &[("a", &["10", "same"]), ("b", &["2", "same"])],
        owner::Selection::Keep,
    )
    .install(&mut n, 19)
    .unwrap();
    (n, version)
}

fn spec(n: &UiNode) -> &Arc<Spec> {
    &n.data_nav.as_ref().unwrap().0
}

#[test]
fn owner_snapshot_install_and_cas_preserve_only_stable_selection() {
    let (mut n, v1) = owned_table();
    assert_eq!(
        v1,
        owner::Version {
            generation: 19,
            revision: 1
        }
    );
    assert_eq!(spec(&n).active, "a");
    let old = spec(&n).clone();
    let mut next = owner_snapshot(
        &["right", "left"],
        &[("b", &["same", "2"]), ("a", &["same", "10"])],
        owner::Selection::Keep,
    );
    // The owner supplies ordering (not Rune natural string collation).
    next.sort = Some(owner::Sort {
        key: "left".into(),
        descending: true,
    });
    let v2 = next.replace(&mut n, v1).unwrap();
    assert_eq!(v2.revision, 2);
    assert_eq!(spec(&n).rows[0].key, "b");
    assert_eq!(spec(&n).active, "a");
    assert_eq!(spec(&n).columns[0].key, "right");
    assert_eq!(old.columns[0].key, "left");
    assert_eq!(old.rows[0].key, "a");
    assert_eq!(n.name, "under-test");
    let v3 = owner_snapshot(
        &["right", "left"],
        &[("b", &["same", "2"])],
        owner::Selection::Keep,
    )
    .replace(&mut n, v2)
    .unwrap();
    assert!(
        spec(&n).active.is_empty(),
        "removed key must clear selection"
    );
    assert!(spec(&n).sort.is_empty());
    let v4 = owner_snapshot(
        &["right", "left"],
        &[("b", &["same", "2"])],
        owner::Selection::Key("b".into()),
    )
    .replace(&mut n, v3)
    .unwrap();
    assert_eq!(spec(&n).active, "b");
    owner_snapshot(
        &["right", "left"],
        &[("b", &["same", "2"])],
        owner::Selection::Clear,
    )
    .replace(&mut n, v4)
    .unwrap();
    assert!(spec(&n).active.is_empty());
}

#[test]
fn owner_proposals_are_inert_and_legacy_calls_cannot_bypass_revision() {
    let (mut n, version) = owned_table();
    let before = spec(&n).clone();
    for action in [
        Action::Select { key: "b".into() },
        Action::Sort {
            key: "left".into(),
            descending: false,
        },
        Action::EditCells {
            edits: vec![edit("a", "left", "10", "9")],
        },
        Action::Columns {
            widths: vec![("right".into(), 150.0)],
        },
    ] {
        let p = owner::Proposal::from_action(&n, version, 0, action.clone()).unwrap();
        assert_eq!(p.version, version);
        assert_eq!(p.action.event(), action.event());
        assert_eq!(action.apply(&mut n), Err(INVALID_SCHEMA));
        assert!(Arc::ptr_eq(spec(&n), &before));
    }
    assert_eq!(
        Action::EditCells {
            edits: vec![edit("a", "left", "10", "9")]
        }
        .check_proposal(&n),
        Err(INVALID_SCHEMA)
    );
    for action in [
        Action::Select {
            key: "missing".into(),
        },
        Action::Sort {
            key: "missing".into(),
            descending: true,
        },
        Action::EditCells {
            edits: vec![edit("a", "left", "stale", "9")],
        },
        Action::EditCells {
            edits: vec![edit("a", "left", "10", "9"), edit("b", "left", "2", "3")],
        },
        Action::Columns {
            widths: vec![("right".into(), 150.0), ("right".into(), 200.0)],
        },
        Action::Columns {
            widths: vec![("left".into(), f32::INFINITY)],
        },
        Action::Expand {
            key: "a".into(),
            open: true,
        },
    ] {
        assert!(owner::Proposal::from_action(&n, version, 0, action).is_err());
        assert!(Arc::ptr_eq(spec(&n), &before));
    }
    let stale = owner::Version {
        revision: version.revision - 1,
        ..version
    };
    assert_eq!(
        owner::Proposal::from_action(&n, stale, 0, Action::Select { key: "a".into() }).unwrap_err(),
        crate::STALE
    );
}

#[test]
fn owner_snapshot_rejection_is_atomic_over_all_data_and_versions() {
    let (mut n, version) = owned_table();
    let before = spec(&n).clone();
    let mut wrong_column_width = owner_snapshot(&["bad"], &[], owner::Selection::Clear);
    wrong_column_width.columns[0].width = f32::NAN;
    let mut unknown_sort = owner_snapshot(&["col"], &[], owner::Selection::Clear);
    unknown_sort.sort = Some(owner::Sort {
        key: "unknown".into(),
        descending: true,
    });
    for bad in [
        owner_snapshot(&["same", "same"], &[], owner::Selection::Clear),
        owner_snapshot(&["bad\0"], &[], owner::Selection::Clear),
        owner_snapshot(
            &["col"],
            &[("x", &["1"]), ("x", &["2"])],
            owner::Selection::Clear,
        ),
        owner_snapshot(&["col"], &[("x", &[])], owner::Selection::Clear),
        owner_snapshot(&["col"], &[("x", &["value\0"])], owner::Selection::Clear),
        owner_snapshot(&["col"], &[], owner::Selection::Key(String::new())),
        owner_snapshot(&["col"], &[], owner::Selection::Key("absent".into())),
        owner_snapshot(&[], &[("r", &[])], owner::Selection::Clear),
        wrong_column_width,
        unknown_sort,
    ] {
        assert!(bad.replace(&mut n, version).is_err());
        assert!(Arc::ptr_eq(&before, spec(&n)));
        assert_eq!(spec(&n).owner_version, Some(version));
    }
    let stale = owner::Version {
        generation: 3,
        revision: version.revision,
    };
    assert_eq!(
        owner_snapshot(&["col"], &[], owner::Selection::Clear).replace(&mut n, stale),
        Err(crate::STALE)
    );
    assert_eq!(
        owner_snapshot(&["col"], &[], owner::Selection::Clear).install(&mut n, 20),
        Err(crate::STALE),
        "no overwrite via install"
    );
    assert!(Arc::ptr_eq(&before, spec(&n)));
    let empty = owner_snapshot(&[], &[], owner::Selection::Clear)
        .replace(&mut n, version)
        .unwrap();
    assert!(spec(&n).empty_view);
    assert!(spec(&n).rows.is_empty());
    assert!(
        owner::Proposal::from_action(&n, empty, 0, Action::Select { key: "a".into() }).is_err()
    );
}

#[test]
fn owner_snapshot_bounds_include_encoded_bytes_and_duplicate_limits() {
    let (mut n, version) = owned_table();
    let before = spec(&n).clone();
    let mut too_many = owner_snapshot(&["col"], &[], owner::Selection::Clear);
    for i in 0..4097 {
        too_many.rows.push(Row {
            key: format!("r{i}"),
            cells: vec![String::new()],
        });
    }
    assert_eq!(too_many.replace(&mut n, version), Err(OUT_OF_RANGE));
    let mut too_wide = owner_snapshot(&[], &[], owner::Selection::Clear);
    for i in 0..65 {
        too_wide.columns.push(Column {
            key: format!("c{i}"),
            label: String::new(),
            width: 100.,
            editable: false,
        });
    }
    assert_eq!(too_wide.replace(&mut n, version), Err(OUT_OF_RANGE));
    let mut too_bytes = owner_snapshot(&["col"], &[], owner::Selection::Clear);
    // 6-byte JSON escapes make the encoded cost exceed the input limit
    // before the raw UTF-8 text reaches even 3 MiB.
    let escaped = "\u{1}".repeat(4096);
    for i in 0..700 {
        too_bytes.rows.push(Row {
            key: format!("r{i}"),
            cells: vec![escaped.clone()],
        });
    }
    assert_eq!(too_bytes.replace(&mut n, version), Err(OUT_OF_RANGE));
    assert!(Arc::ptr_eq(&before, spec(&n)));
    let mut exact = owner_snapshot(&["col"], &[], owner::Selection::Clear);
    for i in 0..4096 {
        exact.rows.push(Row {
            key: format!("r{i}"),
            cells: vec![String::new()],
        });
    }
    exact.replace(&mut n, version).unwrap();
    assert_eq!(spec(&n).rows.len(), 4096);
}

#[test]
fn owner_snapshot_aba_replacement_and_generation_cannot_resurrect_old_draft_or_receipt() {
    let (mut n, v1) = owned_table();
    let old = spec(&n).clone();
    let v2 = owner_snapshot(
        &["left", "right"],
        &[("a", &["10", "same"]), ("b", &["2", "same"])],
        owner::Selection::Keep,
    )
    .replace(&mut n, v1)
    .unwrap();
    assert_ne!(v1, v2);
    assert!(!same_draft_cell(&old, spec(&n), 0, 0));
    assert_eq!(
        owner::Proposal::from_action(&n, v1, 0, Action::Select { key: "a".into() }).unwrap_err(),
        crate::STALE
    );
    let (mut other, _) = owned_table();
    Arc::make_mut(&mut other.data_nav.as_mut().unwrap().0).owner_version = None;
    let fresh = owner_snapshot(&["left"], &[("a", &["10"])], owner::Selection::Clear)
        .install(&mut other, 20)
        .unwrap();
    assert_eq!(fresh.revision, v1.revision);
    assert_eq!(
        owner::Proposal::from_action(&other, v1, 0, Action::Select { key: "a".into() })
            .unwrap_err(),
        crate::STALE
    );
    let at_limit = owner::Version {
        generation: 20,
        revision: u64::MAX,
    };
    Arc::make_mut(&mut other.data_nav.as_mut().unwrap().0).owner_version = Some(at_limit);
    let before = spec(&other).clone();
    assert_eq!(
        owner_snapshot(&[], &[], owner::Selection::Clear).replace(&mut other, at_limit),
        Err(OUT_OF_RANGE)
    );
    assert!(Arc::ptr_eq(&before, spec(&other)));
}

#[test]
fn edit_drafts_require_same_row_and_column_keys_not_just_equal_display_values() {
    // A legacy draft can survive a refresh with unchanged stable identity.
    let n = node(
        "table",
        json!({
            "columns":[{"key":"first","label":"A","width":100.0,"editable":true},{"key":"second","label":"B","width":100.0,"editable":true}],
            "rows":[{"key":"row","cells":["same","same"]}],"active":"row"
        }),
    );
    let old = spec(&n);
    let mut reordered = (**old).clone();
    assert!(same_draft_cell(old, &reordered, 0, 0));
    reordered.columns.swap(0, 1);
    assert!(!same_draft_cell(old, &reordered, 0, 0));
    reordered.columns.swap(0, 1);
    reordered.rows[0].key = "another".into();
    assert!(!same_draft_cell(old, &reordered, 0, 0));
    let mut read_only = (**old).clone();
    read_only.columns[0].editable = false;
    assert!(!same_draft_cell(old, &read_only, 0, 0));
}

#[test]
fn authored_wire_has_no_owner_opt_in_before_host_integration() {
    let n = table();
    assert_eq!(spec(&n).owner_version, None);
    let malicious = serde_json::from_value::<Spec>(json!({
        "owner_version":{"generation":19, "revision":5}
    }));
    if let Ok(s) = malicious {
        assert_eq!(s.owner_version, None);
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn owner_table_endpoint_rejects_stale_scope_retirement_and_never_optimistically_publishes() {
    use crate::{host::WINDOW_TEST_LOCK, RuneHost};
    use std::{
        cell::RefCell,
        ffi::{c_char, c_void, CStr},
    };
    extern "C" fn record(
        ctx: *mut c_void,
        _: *const c_char,
        kind: *const c_char,
        payload: *const c_char,
    ) {
        let events = unsafe { &*ctx.cast::<RefCell<Vec<(String, serde_json::Value)>>>() };
        events.borrow_mut().push((
            unsafe { CStr::from_ptr(kind) }.to_str().unwrap().into(),
            serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes()).unwrap(),
        ));
    }
    fn tree() -> UiNode {
        let mut n: UiNode = serde_json::from_value(json!({
            "kind":"form","name":"root","children":[
                {"kind":"layout","name":"panel","children":[
                    {"kind":"table","name":"grid","w":300,"h":200,"data_nav":{"empty_view":true}}]},
                {"kind":"button","name":"unrelated","text":"Other"},
                {"kind":"ribbon","name":"tools","w":300,"h":120}]
        }))
        .unwrap();
        n.prepare(&mut HashSet::new()).unwrap();
        n
    }
    fn own() -> owner::Snapshot {
        owner_snapshot(
            &["col"],
            &[("i:9007199254740993", &["same"]), ("s:東京😀", &["same"])],
            owner::Selection::Key("i:9007199254740993".into()),
        )
    }
    let _lock = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = RefCell::<Vec<(String, serde_json::Value)>>::default();
    let host = RuneHost::start(Some(record), (&mut events as *mut RefCell<_>).cast()).unwrap();
    let mut version = host
        .change(move |s| {
            s.replace_tree(tree());
            s.owner_table_patch("grid", owner::Patch::Install { snapshot: own() })
        })
        .unwrap();
    let gui_scope = host.open_gui().unwrap();
    let gui = gui_scope.client();
    let shown = gui.snapshot(None).unwrap().unwrap();
    let (_, eligible, scope) = host.run(move |s| s.owner_table_state("grid")).unwrap();
    assert!(eligible);
    let select = || Action::Select {
        key: "s:東京😀".into(),
    };
    gui.data_nav_at(shown.stamp, "grid", Some(version), select())
        .unwrap();
    assert!(gui.snapshot(Some(shown.stamp)).unwrap().is_none());
    assert_eq!(
        events.borrow()[0],
        (
            "table_proposal".into(),
            json!({
                "version":version,"scope":scope,"action":{"op":"select","key":"s:東京😀"}
            })
        )
    );
    host.change_content(move |s| {
        s.node("unrelated", false)?.enabled = false;
        s.invalidate_control_scope();
        Ok(())
    })
    .unwrap();
    // Unrelated changes do not retire a continuously eligible owner.
    gui.data_nav_at(shown.stamp, "grid", Some(version), select())
        .unwrap();
    assert_eq!(events.borrow().len(), 2);
    for visibility in [true, false] {
        let old = gui.snapshot(None).unwrap().unwrap();
        host.change_content(move |s| {
            let p = s.node("panel", false)?;
            if visibility {
                p.visible = false;
            } else {
                p.enabled = false;
            }
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        let (_, eligible, newly_hidden) = host.run(move |s| s.owner_table_state("grid")).unwrap();
        assert!(!eligible);
        assert!(newly_hidden > scope);
        if visibility {
            // Source changes while presentation is hidden are still legal.
            // An older approval must fail without rewriting source revision.
            let prior = version;
            version = host
                .change_content(move |s| {
                    s.owner_table_patch(
                        "grid",
                        owner::Patch::Replace {
                            expected: prior,
                            snapshot: own(),
                        },
                    )
                })
                .unwrap();
            assert_eq!(version.revision, prior.revision + 1);
            let (hidden, interactive, token) =
                host.run(move |s| s.owner_table_state("grid")).unwrap();
            assert_eq!(hidden.owner_version, Some(version));
            assert!(!interactive);
            assert_eq!(token, newly_hidden);
            assert_eq!(
                host.change_content(move |s| s.owner_table_patch(
                    "grid",
                    owner::Patch::Replace {
                        expected: prior,
                        snapshot: own()
                    }
                )),
                Err(crate::STALE)
            );
        }
        let hidden = gui.snapshot(None).unwrap().unwrap();
        assert!(gui
            .data_nav_at(hidden.stamp, "grid", Some(version), select())
            .is_err());
        host.change_content(move |s| {
            let p = s.node("panel", false)?;
            if visibility {
                p.visible = true;
            } else {
                p.enabled = true;
            }
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        let (_, eligible, shown_again) = host.run(move |s| s.owner_table_state("grid")).unwrap();
        assert!(eligible);
        assert!(shown_again > newly_hidden);
        assert_eq!(
            gui.data_nav_at(old.stamp, "grid", Some(version), select()),
            Err(crate::STALE)
        );
    }
    assert_eq!(events.borrow().len(), 2);
    let ribbon = crate::ribbon::RibbonModel::parse(
        r#"<customUI><ribbon><tabs><tab id="home"><group id="g"><button id="b"/></group></tab></tabs><backstage id="file"><page id="info"><button id="inside"/></page></backstage></ribbon></customUI>"#
    ).unwrap();
    host.change_content(move |s| s.install_ribbon("tools", ribbon))
        .unwrap();
    let before_modal = gui.snapshot(None).unwrap().unwrap();
    host.change_if(false, move |s| {
        s.patch_ribbon("tools", r#"{"backstage":{"open":true}}"#)
    })
    .unwrap();
    let (_, eligible, _) = host.run(move |s| s.owner_table_state("grid")).unwrap();
    assert!(!eligible, "Backstage blocks the background owner table");
    let modal = gui.snapshot(None).unwrap().unwrap();
    assert!(gui
        .data_nav_at(modal.stamp, "grid", Some(version), select())
        .is_err());
    host.change_if(false, move |s| {
        s.patch_ribbon("tools", r#"{"backstage":{"open":false}}"#)
    })
    .unwrap();
    assert_eq!(
        gui.data_nav_at(before_modal.stamp, "grid", Some(version), select()),
        Err(crate::STALE)
    );
    assert_eq!(events.borrow().len(), 2);
    let before_replace = gui.snapshot(None).unwrap().unwrap();
    let mut next = own();
    next.selection = owner::Selection::Key("s:東京😀".into());
    let next_version = host
        .change_content(move |s| {
            s.owner_table_patch(
                "grid",
                owner::Patch::Replace {
                    expected: version,
                    snapshot: next,
                },
            )
        })
        .unwrap();
    assert_eq!(
        gui.data_nav_at(before_replace.stamp, "grid", Some(version), select()),
        Err(crate::STALE)
    );
    assert_eq!(events.borrow().len(), 2);
    let (source, _, _) = host.run(move |s| s.owner_table_state("grid")).unwrap();
    assert_eq!(source.active, "s:東京😀");
    let old_tree = gui.snapshot(None).unwrap().unwrap();
    let new_version = host
        .change(move |s| {
            s.replace_tree(tree());
            s.owner_table_patch("grid", owner::Patch::Install { snapshot: own() })
        })
        .unwrap();
    assert_ne!(new_version.generation, next_version.generation);
    assert_eq!(
        gui.data_nav_at(old_tree.stamp, "grid", Some(next_version), select()),
        Err(crate::STALE)
    );
    assert_eq!(events.borrow().len(), 2);
}

#[test]
fn owner_table_ffi_returns_committed_version_and_never_partially_copies_state() {
    use crate::{RuneHost, BUFFER_SHORT, OK};
    use std::ffi::{CStr, CString};
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let n = table();
    host.change(move |s| {
        s.replace_tree(n);
        Ok(())
    })
    .unwrap();
    let id = CString::new("under-test").unwrap();
    let mut generation = 999u64;
    let mut revision = 999u64;
    let mut required = 999u32;
    let snapshot = owner_snapshot(
        &["col"],
        &[("i:9007199254740993", &["equal"]), ("s:東京😀", &["equal"])],
        owner::Selection::Keep,
    );
    let install =
        CString::new(serde_json::to_vec(&json!({"op":"install","snapshot":snapshot})).unwrap())
            .unwrap();
    unsafe {
        assert_eq!(
            rune_bridge_table_get_v1(
                &mut host,
                id.as_ptr(),
                std::ptr::null_mut(),
                0,
                &mut required
            ),
            UNKNOWN_CONTROL
        );
        assert_eq!(required, 0);
        assert_eq!(
            rune_bridge_table_patch_v1(
                &mut host,
                id.as_ptr(),
                install.as_ptr(),
                &mut generation,
                &mut revision
            ),
            OK
        );
        assert!(generation > 0);
        assert_eq!(revision, 1);
        assert_eq!(
            rune_bridge_table_get_v1(
                &mut host,
                id.as_ptr(),
                std::ptr::null_mut(),
                0,
                &mut required
            ),
            OK
        );
        let mut buf = vec![0x5au8; required as usize];
        assert_eq!(
            rune_bridge_table_get_v1(
                &mut host,
                id.as_ptr(),
                buf.as_mut_ptr().cast(),
                required - 1,
                &mut required
            ),
            BUFFER_SHORT
        );
        assert!(buf.iter().all(|b| *b == 0x5a));
        assert_eq!(
            rune_bridge_table_get_v1(
                &mut host,
                id.as_ptr(),
                buf.as_mut_ptr().cast(),
                required,
                &mut required
            ),
            OK
        );
        let got: serde_json::Value =
            serde_json::from_slice(CStr::from_bytes_until_nul(&buf).unwrap().to_bytes()).unwrap();
        assert_eq!(got["version"]["generation"].as_u64(), Some(generation));
        assert_eq!(got["version"]["revision"].as_u64(), Some(1));
        assert_eq!(got["rows"][1]["key"], "s:東京😀");
        assert_eq!(got["selected"], serde_json::Value::Null);
        let bad = CString::new(
            serde_json::to_vec(&json!({
                "op":"replace","expected":{"generation":generation,"revision":0},"snapshot":snapshot
            }))
            .unwrap(),
        )
        .unwrap();
        let (g, r) = (generation, revision);
        assert_eq!(
            rune_bridge_table_patch_v1(
                &mut host,
                id.as_ptr(),
                bad.as_ptr(),
                &mut generation,
                &mut revision
            ),
            crate::STALE
        );
        assert_eq!((generation, revision), (0, 0));
        let duplicate=CString::new(format!(r#"{{"op":"replace","expected":{{"generation":{g},"revision":{r}}},"snapshot":{{"columns":[],"rows":[],"selection":"clear","selection":"keep","sort":null}}}}"#)).unwrap();
        assert_eq!(
            rune_bridge_table_patch_v1(
                &mut host,
                id.as_ptr(),
                duplicate.as_ptr(),
                &mut generation,
                &mut revision
            ),
            INVALID_SCHEMA
        );
        let good = CString::new(
            serde_json::to_vec(&json!({
                "op":"replace","expected":{"generation":g,"revision":r},"snapshot":snapshot
            }))
            .unwrap(),
        )
        .unwrap();
        assert_eq!(
            rune_bridge_table_patch_v1(
                &mut host,
                id.as_ptr(),
                good.as_ptr(),
                &mut generation,
                &mut revision
            ),
            OK
        );
        assert_eq!((generation, revision), (g, r + 1));
    }
}

#[test]
fn owner_table_decode_streams_bounded_arrays_before_the_extra_element() {
    use crate::{RuneHost, OK};
    use std::ffi::CString;

    // Exercise actual FFI, not just a deserialized object prepared by the
    // test. Put op last to demonstrate that an internally-tagged Content
    // buffer cannot hide the sequence bound from the streaming visitor.
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let mut n = table();
    n.prepare(&mut HashSet::new()).unwrap();
    host.change(move |s| {
        s.replace_tree(n);
        Ok(())
    })
    .unwrap();
    let id = CString::new("under-test").unwrap();
    let initial=CString::new(r#"{"snapshot":{"columns":[{"key":"x","label":"X","width":120.0,"editable":true}],"rows":[{"key":"r","cells":["old"]}],"selection":{"key":"r"},"sort":null},"op":"install"}"#).unwrap();
    let mut g = 9u64;
    let mut r = 9u64;
    unsafe {
        assert_eq!(
            rune_bridge_table_patch_v1(&mut host, id.as_ptr(), initial.as_ptr(), &mut g, &mut r),
            OK
        );
    }
    let expected = owner::Version {
        generation: g,
        revision: r,
    };
    let before = host
        .run(move |s| s.owner_table_state("under-test"))
        .unwrap()
        .0;

    let column = r#"{"key":"x","label":"X","width":120.0,"editable":true}"#;
    let row = r#"{"key":"r","cells":[]}"#;
    // The first 64/4096 elements decode normally; the next element starts a
    // malformed tail. We must report the cardinality limit at that point
    // rather than asking serde to decode the tail or allocating another row.
    let oversized_cols = format!(
        r#"{{"snapshot":{{"columns":[{},{{garbage"#,
        vec![column; 64].join(",")
    );
    let oversized_rows = format!(
        r#"{{"snapshot":{{"rows":[{},{{garbage"#,
        vec![row; 4096].join(",")
    );
    let oversized_cells = format!(
        r#"{{"snapshot":{{"rows":[{{"key":"r","cells":[{},{{garbage"#,
        vec!["\"\""; 64].join(",")
    );
    // Millions of empty cells fit comfortably inside 16 MiB of JSON but
    // would allocate many tens of MiB of String structs in an unbounded Vec.
    // The true input is valid JSON; only the cell cardinality is invalid.
    let mut many = String::from(
        r#"{"snapshot":{"columns":[{"key":"x","label":"","width":120.0}],"rows":[{"key":"r","cells":["""#,
    );
    many.push_str(&",\"\"".repeat(1_500_000));
    many.push_str(r#"]}],"selection":"clear","sort":null},"expected":{"generation":"#);
    many.push_str(&expected.generation.to_string());
    many.push_str(",\"revision\":");
    many.push_str(&expected.revision.to_string());
    many.push_str(r#"},"op":"replace"}"#);
    assert!(many.len() < crate::MAX_INPUT_BYTES);
    assert!(many.len() > 4_000_000);

    for (wire, status) in [
        (oversized_cols, OUT_OF_RANGE),
        (oversized_rows, OUT_OF_RANGE),
        (oversized_cells, INVALID_SCHEMA),
        (many, INVALID_SCHEMA),
        (" ".repeat(crate::MAX_INPUT_BYTES + 1), OUT_OF_RANGE),
    ] {
        let wire = CString::new(wire).unwrap();
        g = 9;
        r = 9;
        unsafe {
            assert_eq!(
                rune_bridge_table_patch_v1(&mut host, id.as_ptr(), wire.as_ptr(), &mut g, &mut r),
                status
            );
        }
        assert_eq!((g, r), (0, 0));
        let current = host
            .run(move |s| s.owner_table_state("under-test"))
            .unwrap()
            .0;
        assert!(Arc::ptr_eq(&before, &current));
        assert_eq!(current.owner_version, Some(expected));
        assert_eq!(current.rows[0].cells[0], "old");
    }

    // A valid maximum 4096 × 64 tree is not accidentally rejected by the
    // visitors. The outer input still fits the existing byte budget.
    let max = owner::Snapshot {
        columns: (0..64)
            .map(|i| Column {
                key: format!("c{i}"),
                label: String::new(),
                width: 32.0,
                editable: false,
            })
            .collect(),
        rows: (0..4096)
            .map(|i| Row {
                key: format!("r{i}"),
                cells: vec![String::new(); 64],
            })
            .collect(),
        selection: owner::Selection::Key("r4095".into()),
        sort: None,
    };
    let wire = CString::new(format!(
        r#"{{"snapshot":{},"expected":{{"generation":{},"revision":{}}},"op":"replace"}}"#,
        serde_json::to_string(&max).unwrap(),
        expected.generation,
        expected.revision
    ))
    .unwrap();
    assert!(wire.as_bytes().len() < crate::MAX_INPUT_BYTES);
    unsafe {
        assert_eq!(
            rune_bridge_table_patch_v1(&mut host, id.as_ptr(), wire.as_ptr(), &mut g, &mut r),
            OK
        );
    }
    assert_eq!((g, r), (expected.generation, expected.revision + 1));
    let current = host
        .run(move |s| s.owner_table_state("under-test"))
        .unwrap()
        .0;
    assert_eq!(current.rows.len(), 4096);
    assert_eq!(current.columns.len(), 64);
    assert_eq!(current.rows[4095].cells.len(), 64);
    assert_eq!(current.active, "r4095");
}

#[test]
fn owner_table_flat_streaming_patch_preserves_strict_opcode_and_field_schema() {
    let empty = r#"{"columns":[],"rows":[],"selection":"clear","sort":null}"#;
    for wire in [
        format!(r#"{{"op":"install","snapshot":{empty},"expected":null}}"#),
        format!(r#"{{"op":"install","snapshot":{empty},"expected":{{"generation":1,"revision":1}}}}"#),
        format!(r#"{{"op":"replace","snapshot":{empty}}}"#),
        format!(r#"{{"op":"replace","snapshot":{empty},"expected":null}}"#),
        format!(r#"{{"op":"replace","snapshot":{empty},"expected":{{"generation":1.0,"revision":1}}}}"#),
        format!(r#"{{"op":"install","op":"replace","snapshot":{empty}}}"#),
        format!(r#"{{"op":"install","snapshot":{empty},"unknown":true}}"#),
        r#"{"op":"install","snapshot":{"rows":[],"selection":"clear","sort":null}}"#.to_owned(),
        r#"{"op":"install","snapshot":{"columns":[],"rows":[{"key":"r","key":"duplicate","cells":[]}],"selection":"keep"}}"#.to_owned(),
    ] {
        assert_eq!(owner::parse_patch(&wire).unwrap_err(),INVALID_SCHEMA, "{wire}");
    }
    assert!(matches!(
        owner::parse_patch(&format!(r#"{{"snapshot":{empty},"op":"install"}}"#)).unwrap(),
        owner::Patch::Install { .. }
    ));
    assert!(
        matches!(owner::parse_patch(&format!(r#"{{"snapshot":{empty},"expected":{{"generation":18446744073709551615,"revision":9007199254740993}},"op":"replace"}}"#)).unwrap(),owner::Patch::Replace{expected,..} if expected.generation==u64::MAX && expected.revision==9007199254740993)
    );
    // Legacy parser remains unchanged (validation still rejects bad shape).
    let legacy = node(
        "table",
        json!({"columns":[{"key":"x","label":"","width":120.0}],"rows":[{"key":"r","cells":vec!["";65]}]}),
    );
    assert_eq!(validate(&legacy), Err(INVALID_SCHEMA));
}

#[test]
fn owner_table_ffi_requires_named_json_objects_and_canonical_tags_without_changing_state() {
    use crate::{RuneHost, OK, STALE};
    use std::ffi::CString;

    fn patch(host: &mut RuneHost, wire: &str) -> (Code, u64, u64) {
        let id = CString::new("under-test").unwrap();
        let wire = CString::new(wire).unwrap();
        let (mut generation, mut revision) = (777, 888);
        let status = unsafe {
            rune_bridge_table_patch_v1(
                host,
                id.as_ptr(),
                wire.as_ptr(),
                &mut generation,
                &mut revision,
            )
        };
        (status, generation, revision)
    }

    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let mut n = table();
    n.prepare(&mut HashSet::new()).unwrap();
    host.change(move |s| {
        s.replace_tree(n);
        Ok(())
    })
    .unwrap();

    let snapshot = json!({
        "columns":[{"key":"x","label":"X","width":60,"editable":true}],
        "rows":[{"key":"r","cells":["old"]}],
        "selection":{"key":"r"},
        "sort":{"key":"x","descending":false}
    });
    let (code, g, r) = patch(
        &mut host,
        &json!({"op":"install","snapshot":snapshot}).to_string(),
    );
    assert_eq!(code, OK);
    let before = host.run(|s| s.owner_table_state("under-test")).unwrap().0;
    let expected = json!({"generation":g,"revision":r});
    let mut next = snapshot.clone();
    next["rows"][0]["cells"][0] = json!("new");
    let replace = |s: &serde_json::Value| json!({"op":"replace","expected":expected,"snapshot":s});
    let mut invalid = vec![
        json!(["install", next]),
        json!(["replace", expected, next]), // old internally-tagged positional order
        json!(["replace", next, expected]), // new struct positional order is also invalid
        json!({"op":{"replace":null},"expected":expected,"snapshot":next}),
        json!({"op":{"install":null},"snapshot":next}),
        json!({"op":1,"snapshot":next}),
        json!({"op":"replace","expected":[g,r],"snapshot":next}),
        replace(&json!([
            next["columns"],
            next["rows"],
            next["selection"],
            next["sort"]
        ])),
    ];
    for (field, alternate) in [
        ("columns", json!([["x", "X", 60, true]])),
        ("rows", json!([["r", ["new"]]])),
        ("sort", json!(["x", false])),
        ("selection", json!({"keep":null})),
        ("selection", json!({"clear":null})),
        ("selection", json!(["key", "r"])),
        ("selection", json!({"key":"r","extra":true})),
        ("selection", json!({"key":null})),
        ("selection", json!(null)),
    ] {
        let mut invalid_snapshot = next.clone();
        invalid_snapshot[field] = alternate;
        invalid.push(replace(&invalid_snapshot));
    }
    let assert_unchanged = |host: &RuneHost| {
        let state = host.run(|s| s.owner_table_state("under-test")).unwrap().0;
        assert!(Arc::ptr_eq(&before, &state));
        assert_eq!(state.rows[0].cells[0], "old");
        assert_eq!(state.active, "r");
        assert_eq!(
            state.owner_version,
            Some(owner::Version {
                generation: g,
                revision: r
            })
        );
    };
    for bad in invalid {
        assert_eq!(
            patch(&mut host, &bad.to_string()),
            (INVALID_SCHEMA, 0, 0),
            "{bad}"
        );
        assert_unchanged(&host);
    }
    // Keep duplicate fields in the raw wire rather than letting Value deduplicate.
    let duplicate = replace(&next).to_string().replace(
        r#""selection":{"key":"r"}"#,
        r#""selection":{"key":"r","key":"r"}"#,
    );
    assert!(duplicate.contains(r#""key":"r","key":"r""#));
    assert_eq!(patch(&mut host, &duplicate), (INVALID_SCHEMA, 0, 0));
    assert_unchanged(&host);

    let stale = json!({"op":"replace","snapshot":next,"expected":{"generation":g,"revision":r+1}});
    assert_eq!(patch(&mut host, &stale.to_string()), (STALE, 0, 0));
    assert_unchanged(&host);
    assert_eq!(
        patch(&mut host, &replace(&next).to_string()),
        (OK, g, r + 1)
    );
    let state = host.run(|s| s.owner_table_state("under-test")).unwrap().0;
    assert_eq!(state.rows[0].cells[0], "new");

    // Do not change the older authored navigation decoder as a side effect.
    let legacy = node(
        "table",
        json!({"columns":[["x","X",60,true]],"rows":[["r",["legacy"]]]}),
    );
    assert_eq!(validate(&legacy), Ok(()));
}
