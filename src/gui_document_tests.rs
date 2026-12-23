// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exercise the actual Kit surfaces and input routing through the normal host FIFO.
use super::super::basic_tests::{at, form, frames, key, model, node, patch, points, with, Rt};
use super::*;
use rune::{Ime, Key, KeyEvent, Mods};
use serde_json::{json, Value};

fn chart(kind: &str, horizontal: bool) -> Value {
    let mut series =
        vec![json!({"key":"count","label":"Count","values":[-12,0,8],"color":"#D55342"})];
    if kind == "line" {
        series.push(json!({"key":"limit","label":"Limit","values":[5,8,2]}))
    }
    node(
        "Chart",
        480.,
        210.,
        json!({"type":"chart","label":"Observed values","chart_kind":kind,"horizontal":horizontal,
        "categories":[{"key":"a/x","label":"West"},{"key":"b","label":"West"},{"key":"c","label":"East"}],"series":series}),
    )
}
fn ctrl(rt: &mut Rt, k: Key) {
    rt.key(KeyEvent {
        key: k,
        mods: Mods {
            ctrl: true,
            ..Default::default()
        },
    });
    frames(rt)
}
fn hit(rt: &mut Rt, p: [f32; 4], move_first: bool) {
    let (x, y) = (p[0] + p[2] / 2., p[1] + p[3] / 2.);
    if move_first {
        rt.pointer_move(x, y);
    }
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn kr(rt: &Rt, k: &str) -> [f32; 4] {
    rt.elements()
        .iter()
        .find(|e| !e.exiting && e.key.as_deref() == Some(k))
        .unwrap_or_else(|| panic!("missing {k}"))
        .rect
}
fn option(rt: &Rt, id: &str) -> String {
    let s = rt.state.snapshot.stamp;
    format!("{}-category-{}", node_key(s, "Chart"), node_key(s, id))
}
fn ed(text: &str) -> Value {
    node(
        "Source",
        470.,
        155.,
        json!({"type":"code_editor","label":"Source code","text":text,"language":"rust"}),
    )
}
fn button() -> Value {
    json!({"kind":"button","name":"Save","text":"Save","x":20,"y":213,"w":110,"h":36})
}
fn address(rt: &Rt, n: &str) -> Address {
    let w = model(&rt.state.snapshot.tree, n)
        .unwrap()
        .widget
        .as_ref()
        .unwrap();
    Address {
        stamp: rt.state.snapshot.stamp,
        name: Arc::from(n),
        rev: w.revision,
        scope: w.scope,
        spec: w.spec.clone(),
    }
}
fn owner(rt: &Rt, n: &str) -> Value {
    serde_json::to_value(address(rt, n).spec.as_ref()).unwrap()
}

#[test]
fn actual_chart_axes_series_duplicate_labels_pointer_and_keyboard_use_stable_category() {
    for (kind, horizontal) in [("line", false), ("bar", false), ("bar", true)] {
        with(form(vec![chart(kind, horizontal)]), |rt, host, ev| {
            let el = rt.elements();
            assert!(el
                .iter()
                .any(|e| !e.exiting && e.key.as_deref() == Some("bands") && e.role == "listbox"));
            assert_eq!(
                el.iter()
                    .filter(|e| !e.exiting && e.role == "option")
                    .count(),
                3
            );
            if !horizontal {
                for k in ["x-axis", "y-axis", "grid", "marks"] {
                    assert!(
                        el.iter().any(|e| e.key.as_deref() == Some(k)),
                        "missing native {k}"
                    )
                }
            }
            let baseline = super::super::theme_contract_tests::live_frame(rt, 500, 320);
            let a = kr(rt, &option(rt, "a/x"));
            let b = kr(rt, &option(rt, "b"));
            rt.pointer_move(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5);
            frames(rt);
            assert!(points(ev, "Chart").is_empty(), "hover is local");
            let drawn = rt.elements();
            if horizontal {
                // In the Kit's horizontal layout the values live at the end of
                // each bar rather than in a separate readout/axis strip.
                let band = drawn
                    .iter()
                    .find(|e| e.key.as_deref() == Some(option(rt, "a/x").as_str()))
                    .unwrap();
                assert!(drawn
                    .iter()
                    .any(|e| e.path.starts_with(&band.path) && e.text.as_deref() == Some("-12")));
            } else {
                let head = drawn
                    .iter()
                    .find(|e| e.key.as_deref() == Some("readout"))
                    .unwrap();
                let wanted = if kind == "line" { "Count -12" } else { "-12" };
                assert!(
                    drawn.iter().any(
                        |e| e.path.starts_with(&head.path) && e.text.as_deref() == Some(wanted)
                    ),
                    "{kind} hover did not expose actual native value: {:?}",
                    drawn
                        .iter()
                        .filter_map(|e| e.text.as_ref())
                        .collect::<Vec<_>>()
                );
            }
            let pointed = super::super::theme_contract_tests::live_frame(rt, 500, 320);
            assert!(
                baseline.diff(&pointed, [1, 1, 478, 208]) > 12,
                "native data/marks didn't respond to hover: {kind}, horizontal={horizontal}"
            );
            hit(rt, b, false);
            assert_eq!(
                points(ev, "Chart")
                    .iter()
                    .map(|e| e["key"].clone())
                    .collect::<Vec<_>>(),
                [json!("b")]
            );
            key(rt, Key::End);
            assert_eq!(points(ev, "Chart").len(), 1, "roving focus is local");
            key(rt, Key::Enter);
            assert_eq!(points(ev, "Chart")[1]["key"], "c");
            #[cfg(windows)]
            {
                let tree = rt.accessibility_tree();
                let selected: Vec<_> = tree
                    .nodes
                    .iter()
                    .filter(|(_, n)| n.is_selected() == Some(true))
                    .filter_map(|(_, n)| n.label())
                    .collect();
                assert_eq!(selected.len(), 1, "{selected:?}");
                assert!(selected[0].contains("East"), "{selected:?}");
            }
            key(rt, Key::Enter);
            assert_eq!(points(ev, "Chart").len(), 2, "already selected");
            let old = address(rt, "Chart");
            patch(rt, host, "Chart", json!({"selected_key":"a/x"}));
            assert_eq!(
                old.submit(&mut rt.state, Input::ChartSelect { key: "c".into() }),
                None
            );
            assert_eq!(owner(rt, "Chart")["selected_key"], "a/x");
            assert_eq!(points(ev, "Chart").len(), 2);
        })
    }
}
#[test]
fn editor_ime_unicode_multiline_explicit_commit_then_quiet_escape_and_blur() {
    with(form(vec![ed("first"), button()]), |rt, _, ev| {
        key(rt, Key::Tab);
        assert!(rt
            .elements()
            .iter()
            .any(|e| e.focused && e.label.as_deref() == Some("Source code")));
        key(rt, Key::End);
        key(rt, Key::Enter);
        rt.ime(Ime::Preedit("仮".into(), Some((0, 3)), vec![]));
        frames(rt);
        assert!(points(ev, "Source").is_empty());
        assert_eq!(owner(rt, "Source")["text"], "first");
        rt.ime(Ime::Commit("😀Ж".into()));
        frames(rt);
        ctrl(rt, Key::Enter);
        let change = points(ev, "Source");
        assert_eq!(change.len(), 1);
        assert_eq!(change[0]["text"], "first\n😀Ж");
        assert_eq!(change[0]["selection"], json!({"anchor":9,"focus":9}));
        ctrl(rt, Key::Enter);
        key(rt, Key::Text("noise".into()));
        key(rt, Key::Escape);
        let save = kr(rt, &node_key(rt.state.snapshot.stamp, "Save"));
        hit(rt, save, true);
        assert_eq!(points(ev, "Source").len(), 1);
        assert!(ev.borrow().iter().any(|(id, _, _)| id == "Save"));
        assert_eq!(owner(rt, "Source")["text"], "first\n😀Ж");
    })
}
#[test]
fn editor_reversed_utf16_selection_and_owner_supersession_never_publish_stale_draft() {
    let mut e = ed("A😀Ж");
    e["widget"]["selection"] = json!({"anchor":4,"focus":1});
    with(form(vec![e, button()]), |rt, host, ev| {
        key(rt, Key::Tab);
        rt.ime(Ime::Commit("β".into()));
        frames(rt);
        let save = kr(rt, &node_key(rt.state.snapshot.stamp, "Save"));
        hit(rt, save, true);
        let events = ev.borrow();
        let change = events
            .iter()
            .position(|(id, k, _)| id == "Source" && k == "control_change")
            .unwrap();
        let click = events.iter().position(|(id, _, _)| id == "Save").unwrap();
        assert!(change < click);
        assert_eq!(events[change].2["text"], "Aβ");
        assert_eq!(events[change].2["selection"], json!({"anchor":2,"focus":2}));
        drop(events);
        key(rt, Key::Tab); // The next focus traversal may wrap; choose via the actual editor if needed.
        let field = rt
            .elements()
            .iter()
            .find(|e| e.focusable && e.label.as_deref() == Some("Source code"))
            .unwrap()
            .rect;
        hit(rt, field, true);
        key(rt, Key::End);
        key(rt, Key::Text("discard".into()));
        let stale = address(rt, "Source");
        patch(
            rt,
            host,
            "Source",
            json!({"text":"owner 😀","selection":{"anchor":8,"focus":6}}),
        );
        assert!(stale
            .submit(
                &mut rt.state,
                Input::EditorCommit {
                    text: "stale".into(),
                    selection: crate::rich_controls::Selection::default()
                }
            )
            .is_none());
        let save = kr(rt, &node_key(rt.state.snapshot.stamp, "Save"));
        hit(rt, save, true);
        assert_eq!(points(ev, "Source").len(), 1);
        assert_eq!(
            owner(rt, "Source")["selection"],
            json!({"anchor":8,"focus":6})
        );
    })
}
fn md_point(rt: &Rt, name: &str) -> (f32, f32) {
    let el = rt.elements();
    let r = el
        .iter()
        .find(|e| e.text.as_deref() == Some(name))
        .unwrap_or_else(|| panic!("missing rendered {name}"))
        .rect;
    (r[0] + 5.0, r[1] + r[3] * 0.5)
}
#[test]
fn markdown_renders_semantics_inert_resources_and_only_owner_links_without_platform_link_menu() {
    let source="# Methods\n\n[Station](app:station/north)\n\n[Website](https://example.invalid/guide)\n\n[Restricted](file:///unopened.txt)\n\n![Image description](https://example.invalid/never-fetch.png)\n\n`let x = 1;`";
    with(
        form(vec![node(
            "Guide",
            470.,
            300.,
            json!({"type":"markdown","label":"Field notes","source":source}),
        )]),
        |rt, _, ev| {
            #[cfg(windows)]
            {
                use rune::a11y::Role;
                let tree = rt.accessibility_tree();
                assert!(
                    tree.nodes.iter().any(|(_, n)| n.role() == Role::Heading),
                    "native heading missing"
                );
                let links: Vec<_> = tree
                    .nodes
                    .iter()
                    .filter(|(_, n)| n.role() == Role::Link)
                    .filter_map(|(_, n)| n.label())
                    .collect();
                assert!(
                    links.contains(&"Station")
                        && links.contains(&"Website")
                        && !links.contains(&"Restricted"),
                    "unexpected active links {links:?}"
                );
            }
            assert!(rt.elements().iter().any(|e| e
                .text
                .as_deref()
                .is_some_and(|s| s.contains("Image description"))));
            let (x, y) = md_point(rt, "Restricted");
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
            frames(rt);
            assert!(points(ev, "Guide").is_empty());
            let (x, y) = md_point(rt, "Station");
            rt.pointer_move(x, y);
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
            frames(rt);
            assert_eq!(points(ev, "Guide").len(), 1);
            assert_eq!(points(ev, "Guide")[0]["href"], "app:station/north");
            let (x, y) = md_point(rt, "Website");
            rt.secondary_down(x, y);
            rt.secondary_up(x, y);
            frames(rt);
            let popup = format!("{:?}", rt.popup_menu());
            assert!(
                !popup.contains("Open Link") && !popup.contains("Copy Link"),
                "unexpected native destination menu: {popup}"
            );
            key(rt, Key::Escape);
            let website_focused = |rt: &Rt| {
                rt.elements()
                    .iter()
                    .any(|e| e.focused && e.key.as_deref() == Some("https://example.invalid/guide"))
            };
            for _ in 0..5 {
                if website_focused(rt) {
                    break;
                }
                key(rt, Key::Tab);
            }
            assert!(
                website_focused(rt),
                "context key must target the actual HTTPS link"
            );
            key(rt, Key::ContextMenu);
            let popup = format!("{:?}", rt.popup_menu());
            assert!(
                !popup.contains("Open Link") && !popup.contains("Copy Link"),
                "unexpected native destination menu: {popup}"
            );
            assert_eq!(
                points(ev, "Guide").len(),
                1,
                "a context gesture must never invoke owner"
            );
            key(rt, Key::Escape);
            if !website_focused(rt) {
                for _ in 0..5 {
                    key(rt, Key::Tab);
                    if website_focused(rt) {
                        break;
                    }
                }
            }
            assert!(website_focused(rt));
            key(rt, Key::Enter);
            assert_eq!(points(ev, "Guide").len(), 2);
            assert_eq!(
                points(ev, "Guide")[1]["href"],
                "https://example.invalid/guide"
            );
        },
    )
}
#[test]
fn disabled_long_native_editor_exposes_source_but_arms_no_syntax_ticks_or_caret() {
    let line = "fn f(i: i32) -> i32 { i + 1 }\n";
    let mut e = ed(&line.repeat(6000));
    e["enabled"] = false.into();
    let mut hidden = ed("not presented");
    hidden["name"] = "Hidden".into();
    hidden["visible"] = false.into();
    with(form(vec![e, hidden]), |rt, _, ev| {
        for _ in 0..4 {
            let el = rt.elements();
            assert!(el.iter().any(|e| e.key.as_deref() == Some("code-pane")));
            assert!(!el.iter().any(|e| e
                .key
                .as_deref()
                .is_some_and(|s| s.starts_with("syntax-tick-"))));
            assert!(!rt.animating() && rt.next_wake().is_none_or(|d| d.as_millis() > 40));
            rt.frame(0.05);
        }
        assert!(!rt.state.documents.editors.borrow().contains_key("Hidden"));
        key(rt, Key::Tab);
        key(rt, Key::Text("not inserted".into()));
        ctrl(rt, Key::Enter);
        assert!(points(ev, "Source").is_empty());
    })
}
#[test]
fn enabled_readonly_native_editor_is_selectable_but_never_changes_owner() {
    let mut e = ed("fn main() { /* 🧪 */ }");
    e["widget"]["read_only"] = true.into();
    with(
        form(vec![
            e,
            at(
                node(
                    "Caption",
                    100.,
                    32.,
                    json!({"type":"badge","label":"Readonly"}),
                ),
                10.,
                190.,
            ),
        ]),
        |rt, _, ev| {
            key(rt, Key::Tab);
            assert!(rt
                .elements()
                .iter()
                .any(|e| e.focused && e.label.as_deref() == Some("Source code")));
            key(rt, Key::End);
            key(rt, Key::Text("discard".into()));
            ctrl(rt, Key::Enter);
            key(rt, Key::Tab);
            assert!(points(ev, "Source").is_empty());
            assert_eq!(owner(rt, "Source")["text"], "fn main() { /* 🧪 */ }");
        },
    )
}

/// Compare the real highlighted glyphs against the identical text, geometry,
/// gutter and palette with highlighting disabled. Not a "language" label check.
#[test]
fn syntax_colors_are_real_for_enabled_readonly_in_both_host_themes() {
    use super::super::theme_contract_tests::live_frame;
    let mut e =
        ed("pub fn count(x: u32) -> u32 {\n    // observed count\n    let y = 42; x + y\n}");
    e["widget"]["read_only"] = true.into();
    with(form(vec![e]), |rt, host, ev| {
        for mode in [crate::theme::Mode::Dark, crate::theme::Mode::Light] {
            host.set_theme(mode);
            frames(rt);
            patch(rt, host, "Source", json!({"language":"rust"}));
            let colored = live_frame(rt, 500, 320);
            patch(rt, host, "Source", json!({"language":"plain"}));
            let mono = live_frame(rt, 500, 320);
            assert!(
                colored.diff(&mono, [35, 4, 410, 95]) > 45,
                "syntax tokens produced no meaningful pixel difference"
            );
            assert!(points(ev, "Source").is_empty());
        }
    })
}

#[test]
fn hiding_window_suspends_editor_work_and_preserves_input_transaction_on_restore() {
    with(form(vec![ed("fn f() {}")]), |rt, _, ev| {
        key(rt, Key::Tab);
        key(rt, Key::End);
        key(rt, Key::Text("x".into()));
        rt.set_live_visible(false);
        frames(rt);
        assert!(!rt.state.documents.visible);
        assert!(!rt.elements().iter().any(|e| e
            .key
            .as_deref()
            .is_some_and(|s| s.starts_with("syntax-tick-"))));
        assert!(rt.next_wake().is_none_or(|dt| dt.as_millis() > 40));
        assert!(points(ev, "Source").is_empty());
        rt.set_live_visible(true);
        frames(rt);
        assert!(rt.state.documents.visible);
        ctrl(rt, Key::Enter);
        assert_eq!(
            points(ev, "Source")
                .iter()
                .map(|v| v["text"].clone())
                .collect::<Vec<_>>(),
            [json!("fn f() {}x")]
        );
    })
}
