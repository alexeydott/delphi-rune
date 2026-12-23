// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::tests::{click, frames, key, rect, test_app};
use super::*;
use crate::RuneHost;

const WIDGETS: &str = r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
<tab id="home" label="Other" keytip="H"><group id="numbers" label="Measurements" keytip="G">
<label id="label" label="Read only"/><slider id="range" label="Exposure" min="-11" max="0" step="4" value="-11" onPreview="Preview" onAction="Set" keytip="S" zoomButtons="true"/>
<progress id="done" label="Done" min="-4" max="81" value="29"/><progress id="busy" label="Processing" indeterminate="true"/>
<hyperlink id="link" label="Open in owner" href="notepad" onAction="Open" keytip="K"/>
</group></tab><tab id="other" label="Idle" keytip="I"><group id="actions" label="Actions"><button id="b" label="Idle"/></group></tab></tabs></ribbon></customUI>"#;
fn install(rt: &mut rune::Runtime<WindowState>, host: &RuneHost) -> Owner {
    let model = Model::parse(WIDGETS).unwrap();
    host.change(move |s| s.install_ribbon("MainRibbon", model))
        .unwrap();
    frames(rt);
    let snap = &rt.state.snapshot;
    Owner::new(
        "MainRibbon",
        snap.stamp,
        find_active(&snap.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap(),
    )
}
fn patch(rt: &mut rune::Runtime<WindowState>, host: &RuneHost, p: &str) {
    let p = p.to_owned();
    host.change(move |s| s.patch_ribbon("MainRibbon", &p).map(|_| ()))
        .unwrap();
    frames(rt);
}
fn value(rt: &rune::Runtime<WindowState>, o: &Owner) -> i32 {
    o.doc(&rt.state).unwrap().controls["range"].value.unwrap()
}
fn idle(rt: &mut rune::Runtime<WindowState>) {
    rt.pointer_move(655., 340.);
    for _ in 0..12 {
        rt.frame(0.1);
    }
}

#[test]
fn continuous_slider_quantizes_once_including_signed_ties_and_true_endpoints() {
    fn check(lo: i32, hi: i32, step: i32, probes: &[(f64, i32)]) {
        let s=format!("<customUI><ribbon><tabs><tab id='t'><group id='g'><slider id='s' min='{lo}' max='{hi}' step='{step}'/></group></tab></tabs></ribbon></customUI>");
        let m = Model::parse(&s).unwrap();
        for &(v, n) in probes {
            assert_eq!(
                widgets::nearest(&m.controls["s"], v),
                n,
                "raw {v} in {lo}..={hi} / {step}"
            );
        }
    }
    check(
        -11,
        0,
        4,
        &[
            (-11., -11),
            (-9.2, -11),
            (-9.00001, -11),
            (-9., -7),
            (-8.99999, -7),
            (-1.50001, -3),
            (-1.5, 0),
            (-1.49999, 0),
            (0., 0),
        ],
    );
    check(-10, 1, 1, &[(-9.50001, -10), (-9.5, -9), (-9.49999, -9)]);
    check(
        i32::MIN,
        i32::MAX,
        i32::MAX,
        &[
            (-2147483648., i32::MIN),
            (-1073741824.50001, i32::MIN),
            (-1073741824.5, -1),
            (2147483646.4999, 2147483646),
            (2147483646.5, i32::MAX),
        ],
    );
}

#[test]
fn passive_controls_do_not_activate_and_hyperlink_is_just_an_owner_event() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        events.borrow_mut().clear();
        let k = o.key("command", "label");
        let label = rt
            .elements()
            .into_iter()
            .find(|e| e.key.as_deref() == Some(k.as_str()) && !e.exiting)
            .unwrap();
        assert_eq!(label.label.as_deref(), Some("Read only"));
        assert!(!label.focusable, "a readable label must remain passive");
        #[cfg(windows)]
        {
            // The production Linux build omits Rune accessibility-tree; its
            // physical text and passive behavior are still exercised above.
            let semantic = rt.find_by_role("label", "Read only").unwrap();
            assert_eq!(semantic.accessible_name.as_deref(), Some("Read only"));
            let tree = rt.accessibility_tree();
            let labels = tree
                .nodes
                .iter()
                .filter(|(_, n)| {
                    n.role() == rune::a11y::Role::Label && n.value() == Some("Read only")
                })
                .count();
            assert_eq!(
                labels, 1,
                "UIA Text.Name needs exactly one Label accessible value"
            );
        }
        click(rt, &o.key("command", "label"));
        click(rt, &o.key("command", "done"));
        assert!(events.borrow().is_empty());
        click(rt, &o.key("command", "link"));
        let events = events.borrow();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0].0, "ribbon_action");
        assert_eq!(events[0].1["href"], "notepad");
    });
}

#[test]
fn real_slider_keyboard_zoom_buttons_last_short_interval_and_disable() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("s".into()));
        assert_eq!(
            rt.presented_focus_key().map(str::to_owned),
            Some(o.key("command", "range"))
        );
        events.borrow_mut().clear();
        key(rt, Key::Right);
        assert_eq!(value(rt, &o), -7);
        click(rt, &o.key("increase", "range"));
        assert_eq!(value(rt, &o), -3);
        click(rt, &o.key("increase", "range"));
        assert_eq!(value(rt, &o), 0);
        click(rt, &o.key("increase", "range"));
        assert_eq!(events.borrow().len(), 3);
        click(rt, &o.key("decrease", "range"));
        assert_eq!(value(rt, &o), -3);
        patch(rt, host, r#"{"controls":[{"id":"range","enabled":false}]}"#);
        click(rt, &o.key("increase", "range"));
        click(rt, &o.key("command", "range"));
        assert_eq!(value(rt, &o), -3);
        assert!(events.borrow().iter().all(|(k, _)| k == "ribbon_change"));
    });
}

#[test]
fn zoom_at_an_endpoint_and_on_a_disabled_slider_share_one_dim_and_never_dispatch() {
    use super::super::theme_contract_tests::{advance, live_frame};
    use crate::theme::Mode;

    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        // Keep this test about retained disabled rendering, not hover/press transitions.
        let settle = |rt: &mut rune::Runtime<WindowState>| {
            rt.pointer_move(695., 380.);
            advance(rt);
            live_frame(rt, 700, 400)
        };
        for mode in [Mode::Light, Mode::Dark] {
            host.set_theme(mode);
            frames(rt);
            for (endpoint, key_kind) in [(-11, "decrease"), (0, "increase")] {
                let key = o.key(key_kind, "range");
                patch(
                    rt,
                    host,
                    r#"{"controls":[{"id":"range","value":-7,"enabled":true}]}"#,
                );
                let [x, y, w, h] = rect(rt, &key);
                let roi = [
                    x.ceil() as usize,
                    y.ceil() as usize,
                    (x + w).floor() as usize - x.ceil() as usize,
                    (y + h).floor() as usize - y.ceil() as usize,
                ];
                let available = settle(rt);
                let patch_value =
                    format!(r#"{{"controls":[{{"id":"range","value":{endpoint}}}]}}"#);
                patch(rt, host, &patch_value);
                let at_limit = settle(rt);
                assert!(
                    available.diff(&at_limit, roi) >= 3,
                    "the endpoint is not visibly disabled: {mode:?}, {key_kind}"
                );
                let count = events.borrow().len();
                click(rt, &key);
                assert_eq!(
                    events.borrow().len(),
                    count,
                    "clamped zoom emitted a callback"
                );
                patch(
                    rt,
                    host,
                    r#"{"controls":[{"id":"range","value":-7,"enabled":false}]}"#,
                );
                let all_off = settle(rt);
                let different = at_limit.diff(&all_off, roi);
                if different != 0 {
                    let [x, y, w, h] = roi;
                    let samples: Vec<_> = (y..y + h)
                        .flat_map(|py| (x..x + w).map(move |px| (px, py)))
                        .filter_map(|(px, py)| {
                            let a = at_limit.rgb(px, py);
                            let b = all_off.rgb(px, py);
                            (a != b).then_some((px, py, a, b))
                        })
                        .take(8)
                        .collect();
                    panic!("the same disabled glyph must be dimmed once, not twice: {mode:?}, {key_kind}, {different} different pixels in {roi:?}, {samples:?}");
                }
                click(rt, &key);
                assert_eq!(value(rt, &o), -7);
                assert_eq!(
                    events.borrow().len(),
                    count,
                    "disabled zoom emitted a callback"
                );
            }
        }
    });
}

#[test]
fn page_keys_commit_ten_actual_ticks_and_preserve_short_last_step_across_int32() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        patch(
            rt,
            host,
            r#"{"controls":[{"id":"range","min":-2147483648,"max":2147483647,"step":200000000,"value":-2147483648}]}"#,
        );
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("s".into()));
        events.borrow_mut().clear();
        for (k, v) in [
            (Key::PageUp, -147483648),
            (Key::PageUp, 1852516352),
            (Key::PageUp, i32::MAX),
            (Key::PageDown, 252516352),
            (Key::PageDown, -1747483648),
            (Key::PageDown, i32::MIN),
        ] {
            key(rt, k);
            assert_eq!(value(rt, &o), v);
        }
        key(rt, Key::PageDown); // clamped same value: must not send another owner event
        assert_eq!(events.borrow().len(), 6);
        assert!(events.borrow().iter().all(|(k, _)| k == "ribbon_change"));
    });
}

#[test]
fn slider_preview_is_coalesced_cancelled_and_never_commits_to_changed_owner() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        let [x, y, w, h] = rect(rt, &o.key("command", "range"));
        let y = y + h / 2.;
        let left = x + 6.;
        let right = x + w - 6.;
        let mid = (right + left) * 0.5;
        events.borrow_mut().clear();
        let initial = o.doc(&rt.state).unwrap().revision;
        rt.pointer_move(left, y);
        rt.pointer_down(left, y);
        rt.pointer_move(mid, y);
        frames(rt);
        let before = events.borrow().len();
        assert_eq!(before, 1, "{:#?}", events.borrow());
        assert_eq!(events.borrow()[0].0, "ribbon_preview");
        assert_eq!(value(rt, &o), -11);
        assert_eq!(o.doc(&rt.state).unwrap().revision, initial);
        for i in 1..4 {
            rt.pointer_move(mid + i as f32 * 0.1, y);
            frames(rt);
        }
        assert_eq!(events.borrow().len(), before);
        key(rt, Key::Escape);
        rt.pointer_move(right, y);
        rt.pointer_up(right, y);
        frames(rt);
        assert_eq!(value(rt, &o), -11);
        assert!(events.borrow().iter().all(|(k, _)| k != "ribbon_change"));
        rt.pointer_down(left, y);
        rt.pointer_move(mid, y);
        frames(rt);
        patch(rt, host, r#"{"controls":[{"id":"range","value":-7}]}"#);
        rt.pointer_move(right, y);
        rt.pointer_up(right, y);
        frames(rt);
        assert_eq!(value(rt, &o), -7, "old capture must not override owner");
        assert!(events.borrow().iter().all(|(k, _)| k != "ribbon_change"));
        rt.pointer_down(mid, y);
        rt.pointer_move(right, y);
        rt.pointer_up(right, y);
        frames(rt);
        assert_eq!(value(rt, &o), 0);
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(k, _)| k == "ribbon_change")
                .count(),
            1
        );
    });
}

#[test]
fn collapsed_group_keyboard_reaches_real_slider_without_invoking_passive_rows() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        rt.set_viewport((110., 400.), 1.);
        frames(rt);
        let _ = rect(rt, &o.key("command", "numbers"));
        key(rt, Key::Function(10));
        key(rt, Key::Text("h".into()));
        key(rt, Key::Text("g".into()));
        assert!(rt.state.ribbon_ui.popup.is_some());
        key(rt, Key::Text("s".into()));
        assert_eq!(
            rt.presented_focus_key().map(str::to_owned),
            Some(o.key("command", "range"))
        );
        events.borrow_mut().clear();
        key(rt, Key::End);
        assert_eq!(value(rt, &o), 0);
        key(rt, Key::Left);
        assert_eq!(value(rt, &o), -3);
        key(rt, Key::Home);
        assert_eq!(value(rt, &o), -11);
        assert_eq!(
            events
                .borrow()
                .iter()
                .filter(|(k, _)| k == "ribbon_change")
                .count(),
            3
        );
        key(rt, Key::Escape);
        assert!(rt.state.ribbon_ui.popup.is_none());
        // Pointer-opened groups must not require knowledge of an access key.
        click(rt, &o.key("command", "numbers"));
        let target = o.key("command", "range");
        let mut visited = Vec::new();
        for _ in 0..10 {
            key(rt, Key::Tab);
            visited.push(rt.presented_focus_key().unwrap_or("").to_owned());
            if visited.last() == Some(&target) {
                break;
            }
        }
        assert_eq!(visited.last(), Some(&target), "focus order: {visited:?}");
        key(rt, Key::Right);
        assert_eq!(value(rt, &o), -7);
        key(rt, Key::Escape);
        assert!(rt.state.ribbon_ui.popup.is_none());
    });
}

// Rune's nonessential bar is a 30 Hz timer wake, not continuous animation.
// Plain polls, system-theme watchdogs and screen captures are not frame evidence.
fn has_progress_deadline(rt: &rune::Runtime<WindowState>) -> bool {
    assert!(
        !rt.animating(),
        "a paced bar must not spin the continuous renderer"
    );
    rt.next_wake()
        .is_some_and(|dt| dt.as_secs_f64() <= 1.0 / 25.0)
}
#[test]
fn indeterminate_wakes_only_while_active_visible_enabled_and_motion_allowed() {
    test_app(675., |rt, host, _, _| {
        host.set_theme(crate::theme::Mode::Dark);
        let o = install(rt, host);
        idle(rt);
        assert!(
            has_progress_deadline(rt),
            "visible nonessential loop should be scheduled"
        );
        rt.set_system_reduced_motion(true);
        idle(rt);
        assert!(rt.reduced_motion());
        assert!(
            !has_progress_deadline(rt),
            "reduced-motion loop must not schedule frames"
        );
        rt.set_system_reduced_motion(false);
        idle(rt);
        assert!(has_progress_deadline(rt));
        click(rt, &o.key("tab", "other"));
        idle(rt);
        assert!(!has_progress_deadline(rt), "inactive tab may not animate");
        click(rt, &o.key("tab", "home"));
        idle(rt);
        assert!(has_progress_deadline(rt));
        patch(rt, host, r#"{"controls":[{"id":"busy","enabled":false}]}"#);
        idle(rt);
        assert!(
            !has_progress_deadline(rt),
            "disabled indefinite progress is static"
        );
        patch(
            rt,
            host,
            r#"{"controls":[{"id":"busy","enabled":true,"visible":false}]}"#,
        );
        idle(rt);
        assert!(!has_progress_deadline(rt));
        patch(rt, host, r#"{"controls":[{"id":"busy","visible":true}]}"#);
        idle(rt);
        assert!(has_progress_deadline(rt));
        rt.set_viewport((110., 400.), 1.);
        idle(rt);
        assert!(
            !has_progress_deadline(rt),
            "collapsed-but-closed does not build the progress loop"
        );
        click(rt, &o.key("command", "numbers"));
        idle(rt);
        assert!(
            has_progress_deadline(rt),
            "visible popup re-mounts the progress loop"
        );
        key(rt, Key::Escape);
        idle(rt);
        assert!(
            !has_progress_deadline(rt),
            "closed popup no longer animates"
        );
        rt.set_viewport((700., 400.), 1.);
        idle(rt);
        assert!(has_progress_deadline(rt));
    });
}
