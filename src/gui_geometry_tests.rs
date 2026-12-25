// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::{data_nav::Action, host::WINDOW_TEST_LOCK, RuneHost, INVALID_SCHEMA, NO_CALLBACK, OK};
use serde_json::json;
use std::collections::HashSet;
use std::ffi::CString;

fn form(fmx: bool) -> UiNode {
    let mut node: UiNode = serde_json::from_str(r#"{
        "name":"Root","kind":"form","w":600,"h":400,
        "children":[
            {"name":"Edit","kind":"edit","w":130,"h":24,"text":"original","y":300},
            {"name":"Band","kind":"disclosure","align":"top","w":600,"h":90,
             "data_nav":{"open":true},"children":[
                 {"name":"Info","kind":"label","text":"old","x":10,"y":4,"w":300,"h":24}
             ]},
            {"name":"Dock","kind":"layout","visible":false,"align":"left","y":90,"w":72,"h":300},
            {"name":"Tabs","kind":"tabs","align":"client","w":600,"y":90,"h":310,
             "data_nav":{"tab_header":{"position":"top","height":32},"active":"a","entries":[
                 {"key":"a","label":"A","page":"First"},{"key":"b","label":"B","page":"Second"}
             ]},
             "children":[
                 {"name":"First","kind":"layout","align":"client","x":0,"y":32,"w":600,"h":278,
                  "children":[
                     {"name":"Split","kind":"split","align":"client","w":600,"h":278,"data_nav":{"ratio":0.4},
                      "children":[
                          {"name":"West","kind":"layout","x":0,"w":235,"h":278,"children":[
                            {"name":"Nav","kind":"list","x":5,"y":4,"w":185,"h":46,"axis":"x","anchors":{"right":true},
                             "items":[{"key":"d","text":"D"}]}
                          ]},
                          {"name":"East","kind":"layout","x":242,"w":358,"h":278,"children":[
                            {"name":"Vertical","kind":"split","align":"client","w":358,"h":278,
                             "data_nav":{"ratio":0.6,"vertical":true},"children":[
                              {"name":"North","kind":"layout","w":350,"h":168},
                              {"name":"South","kind":"layout","w":350,"h":100,"y":170,
                               "children":[{"name":"Pin","kind":"label","x":252,"y":70,"w":50,"h":18,
                                            "anchors":{"left":false,"right":true,"top":false,"bottom":true}}]}
                             ]}
                          ]}
                     ]}
                  ]},
                 {"name":"Second","kind":"layout","align":"client","w":600,"h":278,"y":32,"children":[
                     {"name":"Empty","kind":"layout","align":"client","w":600,"h":278}
                 ]}
             ]}
        ]
    }"#).unwrap();
    node.fmx_layout = fmx;
    node.prepare(&mut HashSet::new()).unwrap();
    node
}

fn assert_window(before: &UiNode, actual: Placed<'_>) {
    assert_eq!(Rect::from(before), actual.rect, "window {}", before.name);
    for (a, b) in before.children.iter().zip(actual.children()) {
        assert_window(a, b);
    }
}

// Exercise the deployed projection, whose split pane starts from the already
// projected child's bounds, then takes a new reference frame of its own.
fn assert_legacy_painted(before: &UiNode, actual: Placed<'_>, fmx: bool) {
    assert_eq!(Rect::from(before), actual.rect, "painted {}", before.name);
    if !before.visible || before.w <= 0.0 || before.h <= 0.0 {
        return;
    }
    if before.kind == "split" {
        let spec = &before.data_nav.as_ref().unwrap().0;
        let span = if spec.vertical { before.h } else { before.w };
        let total = (span - 8.0).max(0.0);
        let one = total * spec.ratio;
        let two = total - one;
        let panes = if spec.vertical {
            [(before.w, one), (before.w, two)]
        } else {
            [(one, before.h), (two, before.h)]
        };
        for (i, (w, h)) in panes.into_iter().enumerate() {
            let mut reference = before.children[i].clone();
            reference.fmx_layout = fmx;
            let mut part = reference.layout_for_viewport(w.max(0.01), h.max(0.01));
            part.x = 0.0;
            part.y = 0.0;
            assert_legacy_painted(&part, actual.child(i), fmx);
        }
    } else {
        for i in before.presented_range() {
            assert_legacy_painted(&before.children[i], actual.child(i), fmx);
        }
    }
}

#[test]
fn matches_window_and_pane_projection_after_visibility_docks_tab_split_and_resize() {
    for fmx in [true, false] {
        let mut root = form(fmx);
        for case in 0..4 {
            match case {
                1 => {
                    root.find("Dock", false).unwrap().visible = true;
                    Action::Disclosure { open: false }
                        .apply(root.find("Band", false).unwrap())
                        .unwrap();
                }
                2 => {
                    Action::Split { ratio: 0.0 }
                        .apply(root.find("Vertical", false).unwrap())
                        .unwrap();
                    Action::Split { ratio: 0.7 }
                        .apply(root.find("Split", false).unwrap())
                        .unwrap();
                }
                3 => {
                    Action::Select { key: "b".into() }
                        .apply(root.find("Tabs", false).unwrap())
                        .unwrap();
                }
                _ => {}
            }
            for (w, h) in [
                (984.0, 720.0),
                (100.0, 130.0),
                (600.0, 400.0),
                (600.0, 400.0),
            ] {
                let reference = root.layout_for_viewport(w, h);
                let projection = Projection::build(&root, w, h, false);
                let actual = Placed::resolved(&root, &projection);
                assert_window(&reference, actual.window());
                assert_legacy_painted(&reference, actual, fmx);
            }
        }
        assert_eq!(
            (root.w, root.h),
            (600.0, 400.0),
            "projection mutates reference form"
        );
    }
}

#[test]
fn content_is_borrowed_live_and_viewport_epoch_scale_have_independent_keys() {
    let cache = Cache::default();
    let mut root = form(true);
    let stamp = ViewStamp::default();
    let view = (800.0, 600.0);
    let key = |cache: &Cache| cache.0.borrow().as_ref().unwrap().0;
    let before = cache.project(stamp, &root, view, 1.0).painted;
    let key0 = key(&cache);
    root.find("Info", false).unwrap().text = Some("new".to_owned());
    let p = cache.project(stamp, &root, view, 1.0);
    assert_eq!(
        Placed::resolved(&root, &p)
            .child(1)
            .child(0)
            .model
            .display_text(),
        "new"
    );
    assert_eq!(p.painted, before);
    drop(p);
    assert_eq!(key(&cache), key0);
    drop(cache.project(stamp, &root, view, 1.5));
    assert_ne!(key(&cache), key0);
    assert_eq!(key(&cache).scale, 1.5_f32.to_bits());
    drop(cache.project(stamp, &root, (720.0, 450.0), 1.5));
    assert_eq!(
        key(&cache).viewport,
        [720.0_f32.to_bits(), 450.0_f32.to_bits()]
    );
    let mut next = stamp;
    next.epoch += 1;
    let other: UiNode =
        serde_json::from_value(json!({"name":"Other","kind":"form","w":400,"h":300})).unwrap();
    let q = cache.project(next, &other, view, 1.5);
    assert_eq!(
        q.children.len(),
        0,
        "root replacement must drop the old topology"
    );
}

#[test]
fn ffi_and_gui_publish_distinct_content_and_geometry_versions() {
    let _locked = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut h = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let pointer = &mut h as *mut RuneHost;
    h.change(|s| {
        s.replace_tree(form(true));
        Ok(())
    })
    .unwrap();
    let scope = h.open_gui().unwrap();
    let client = scope.client();
    let snap = || client.snapshot(None).unwrap().unwrap();
    let publish = |name: &str, data: &str| {
        let n = CString::new(name).unwrap();
        let data = CString::new(data).unwrap();
        // This synchronous ABI uses only the borrowed, in-scope host and strings.
        unsafe { crate::data_nav::rune_bridge_data_nav(pointer, n.as_ptr(), data.as_ptr()) }
    };
    let before = snap();
    let code =
        unsafe { crate::rune_bridge_push_text(pointer, c"Info".as_ptr(), c"updated".as_ptr()) };
    assert_eq!(code, OK);
    let updated = snap();
    assert_ne!(before.stamp, updated.stamp);
    assert_eq!(
        before.stamp.geometry_revision,
        updated.stamp.geometry_revision
    );
    assert_eq!(
        updated.tree.children[1].children[0].display_text(),
        "updated"
    );

    let edit_before = updated.tree.children[0].edit_token();
    let force = c"{\"rev\":0,\"text\":\"original\",\"force\":true,\"reset_undo\":true}";
    assert_eq!(
        unsafe { crate::rune_bridge_patch_edit(pointer, c"Edit".as_ptr(), force.as_ptr()) },
        OK
    );
    let edit = snap();
    assert_ne!(edit_before, edit.tree.children[0].edit_token());
    assert_eq!(
        edit.stamp.geometry_revision,
        updated.stamp.geometry_revision
    );

    let show = c"[{\"name\":\"Dock\",\"visible\":true}]";
    assert_eq!(
        unsafe { crate::rune_bridge_patch_visibility(pointer, show.as_ptr()) },
        OK
    );
    let shown = snap();
    assert!(shown.tree.children[2].visible);
    assert_ne!(shown.stamp.geometry_revision, edit.stamp.geometry_revision);
    assert_eq!(publish("Band", r#"{"op":"disclosure","open":false}"#), OK);
    let closed = snap();
    assert_ne!(
        closed.stamp.geometry_revision,
        shown.stamp.geometry_revision
    );

    assert_eq!(
        client.data_nav(closed.stamp, "Split", Action::Split { ratio: 0.75 }),
        Err(NO_CALLBACK)
    );
    let split = snap();
    assert_ne!(
        split.stamp.geometry_revision,
        closed.stamp.geometry_revision
    );
    assert_eq!(
        publish("Split", r#"{"op":"split","ratio":2}"#),
        INVALID_SCHEMA
    );
    assert_eq!(
        split.stamp,
        snap().stamp,
        "rejected geometry change was published"
    );

    assert_eq!(
        client.data_nav(split.stamp, "Tabs", Action::Select { key: "b".into() }),
        Err(NO_CALLBACK)
    );
    let second = snap();
    assert_ne!(
        second.stamp.geometry_revision,
        split.stamp.geometry_revision
    );
    assert_eq!(second.tree.children[3].presented_range(), 1..2);
}

#[test]
fn editable_grid_header_uses_projected_narrow_split_size() {
    use crate::gui::{view, WindowState};
    use crate::host::{GuiClient, ViewSnapshot};

    let mut tree: UiNode = serde_json::from_value(json!({
        "name":"Root","kind":"form","w":480,"h":156,"fmx_layout":true,
        "children":[{"name":"Split","kind":"split","align":"client","w":480,"h":156,
            "data_nav":{"ratio":0.25},"children":[
                {"name":"West","kind":"layout","w":295,"h":156,"children":[
                    {"name":"Grid","kind":"table","w":295,"h":156,"align":"client",
                     "data_nav":{"title":"Editable probe","columns":[
                         {"key":"A","label":"A","width":36,"editable":true}
                     ],"rows":[{"key":"r","cells":["editable"]}]}}
                ]},
                {"name":"East","kind":"layout","x":303,"w":177,"h":156}
            ]}
        ]
    }))
    .unwrap();
    tree.prepare(&mut HashSet::new()).unwrap();

    let header_rect = |size| {
        let snapshot = ViewSnapshot {
            stamp: ViewStamp::default(),
            tree: tree.clone(),
            owner_menu:None, ribbon_source_pending:false,ribbon_source_terminal:None, overlays: Default::default(),
        };
        let state = WindowState::from_snapshot(GuiClient::render_only(), snapshot, None);
        let mut rt = rune::AppSpec::without_init("grid width oracle", size, view::view)
            .with_state(state)
            .headless_runtime(size, rune::Env::new(true, 1.0));
        rt.frame(0.);
        rt.elements()
            .into_iter()
            .find(|e| e.label.as_deref() == Some("Editable probe: column headers"))
            .expect("real Rune Table header is mounted")
            .rect
    };
    let wide = header_rect((480., 156.));
    let narrow = header_rect((200., 18.));
    assert!((wide[2] - 118.).abs() < 0.1, "wide header {wide:?}");
    assert!(
        (narrow[2] - 48.).abs() < 0.1,
        "split must not reserve the authored 295-point grid: {narrow:?}"
    );
    assert!(
        narrow[3] <= 18.1,
        "short grid must clip and size its header to its actual viewport: {narrow:?}"
    );
}
