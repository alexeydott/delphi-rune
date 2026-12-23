// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual retained scene + input checks: the export path has no live menu, hover, or drag.
use super::super::theme_contract_tests::{advance, live_frame};
use super::tests::{frames, key, test_app};
use super::*;
use crate::theme::{Mode, DARK, LIGHT};

const W: u32 = 700;
const H: u32 = 400;
fn roi(r: [f32; 4]) -> [usize; 4] {
    let [x, y, w, h] = r;
    let left = x.ceil().max(0.) as usize;
    let top = y.ceil().max(0.) as usize;
    let right = (x + w).floor().clamp(0., W as f32) as usize;
    let bottom = (y + h).floor().clamp(0., H as f32) as usize;
    assert!(left < right && top < bottom, "empty test region {r:?}");
    [left, top, right - left, bottom - top]
}
fn region(rt: &mut rune::Runtime<WindowState>, k: &str) -> [usize; 4] {
    roi(rt
        .elements()
        .into_iter()
        .find(|e| !e.exiting && e.key.as_deref() == Some(k))
        .unwrap_or_else(|| panic!("expected mounted {k}"))
        .rect)
}
fn click(rt: &mut rune::Runtime<WindowState>, k: &str) {
    let (x, y) = rt.find(k).expect("click target must be visible");
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn rgb(u: u32) -> [u8; 3] {
    [(u >> 16) as u8, (u >> 8) as u8, u as u8]
}

#[test]
fn theme_ribbon_live_keytips_checked_surface_and_open_menu_follow_without_remounting() {
    test_app(675., |rt, host, o, events| {
        use std::rc::Rc;
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        host.set_theme(Mode::Dark);
        frames(rt);
        let bold = o.key("command", "bold");
        let home = o.key("tab", "home");
        click(rt, &bold);
        rt.pointer_move(695., 380.);
        // Rune animates hover/press and key-tip appearance. Sample the settled
        // frame, not an interpolation between two correctly themed states.
        advance(rt);
        let selected = region(rt, &bold);
        let header = region(rt, &home);
        let rev = o.doc(&rt.state).unwrap().revision;
        let base_events = events.borrow().len();
        let dark_closed = live_frame(rt, W, H);
        assert!(
            o.doc(&rt.state).unwrap().controls["bold"].pressed,
            "pointer did not select Bold; events={:?}",
            events.borrow()
        );
        assert!(
            dark_closed.contains(rgb(DARK.selected), 3, selected),
            "Dark selected fill missing in {selected:?}"
        );

        key(rt, Key::Function(10));
        assert!(rt.state.ribbon_ui.tips.is_some());
        advance(rt);
        assert!(
            live_frame(rt, W, H).contains(rgb(DARK.keytip), 3, header),
            "Dark key tip not painted in {header:?}"
        );
        host.set_theme(Mode::Light);
        frames(rt);
        assert!(
            rt.state.ribbon_ui.tips.is_some(),
            "theme change dismissed key tips"
        );
        advance(rt);
        assert!(live_frame(rt, W, H).contains(rgb(LIGHT.keytip), 3, header));
        key(rt, Key::Escape);
        host.set_theme(Mode::Dark);
        frames(rt);

        click(rt, &o.key("command", "color"));
        rt.pointer_move(695., 380.);
        advance(rt);
        let session = rt.state.ribbon_ui.popup.as_ref().unwrap().session.clone();
        let last = o.key("choice", "5:colorgreen");
        let r = region(rt, &last);
        let dark_open = live_frame(rt, W, H);
        host.set_theme(Mode::Light);
        frames(rt);
        assert!(Rc::ptr_eq(
            &session,
            &rt.state.ribbon_ui.popup.as_ref().unwrap().session
        ));
        assert_eq!(region(rt, &last), r, "recolor must not move existing popup");
        let light_open = live_frame(rt, W, H);
        assert_eq!(events.borrow().len(), base_events);
        assert_eq!(o.doc(&rt.state).unwrap().revision, rev);

        key(rt, Key::Escape);
        assert!(rt.state.ribbon_ui.popup.is_none());
        advance(rt);
        let light_closed = live_frame(rt, W, H);
        assert!(
            light_closed.contains(rgb(LIGHT.selected), 3, selected),
            "Light selected fill missing in {selected:?}"
        );
        // Ignore the equally theme-sensitive page behind the portal. A valid
        // witness was painted by the open popup in both themes and changed tone.
        let [x, y, w, h] = r;
        let themed = (y..y + h)
            .flat_map(|py| (x..x + w).map(move |px| (px, py)))
            .filter(|&(px, py)| {
                let d = dark_open.rgb(px, py);
                let l = light_open.rgb(px, py);
                d != dark_closed.rgb(px, py)
                    && l != light_closed.rgb(px, py)
                    && d.into_iter().zip(l).any(|(a, b)| a.abs_diff(b) > 30)
            })
            .count();
        assert!(
            themed > 25,
            "open menu stayed in its previous Kit: {themed}/{w}x{h}"
        );
        assert_eq!(events.borrow().len(), base_events);
    });
}

#[test]
fn theme_pointer_preserves_active_drag_and_recolors_only_its_transient_pill() {
    test_app(675., |rt, host, _, events| {
        let mut tree: UiNode = serde_json::from_value(serde_json::json!({
            "name":"Root","kind":"form","w":700,"h":400,"fill":"#657789","children":[
                {"name":"Card","kind":"button","w":120,"h":40,"x":12,"y":12,"text":"Preview","drag_group":"note"},
                {"name":"Basket","kind":"rect","x":280,"y":90,"w":150,"h":90,
                 "drop_group":"note","fill":"#657789"}]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(move |s| {
            s.replace_tree(tree);
            Ok(())
        })
        .unwrap();
        host.set_theme(Mode::Dark);
        rt.update_if(|s, _| s.refresh());
        frames(rt);
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        let stamp = rt.state.snapshot.stamp;
        let (sx, sy) = rt.find(&node_key(stamp, "Card")).unwrap();
        let target = node_key(stamp, "Basket");
        let (px, py) = rt.find(&target).unwrap();
        rt.pointer_move(sx, sy);
        rt.pointer_down(sx, sy);
        rt.pointer_move(px, py);
        frames(rt);
        let r = roi(rt
            .app_drag_preview_rect()
            .expect("real pointer drag, not a mock"));
        assert_eq!(rt.app_drag_hovered().as_deref(), Some(target.as_str()));
        let dark = live_frame(rt, W, H);
        let event_count = events.borrow().len();
        host.set_theme(Mode::Light);
        frames(rt);
        assert_eq!(r, roi(rt.app_drag_preview_rect().expect("still dragging")));
        assert_eq!(rt.app_drag_hovered().as_deref(), Some(target.as_str()));
        let light = live_frame(rt, W, H);
        assert_eq!(
            dark.rgb(600, 280),
            light.rgb(600, 280),
            "authored background was recolored"
        );
        assert!(
            dark.diff(&light, r) > 30,
            "drag label was frozen at drag start"
        );
        assert_eq!(
            events.borrow().len(),
            event_count,
            "theme restarted the drag"
        );
        rt.pointer_up(px, py);
        frames(rt);
        assert!(rt.app_drag_preview_rect().is_none());
        for expected in ["drag_start", "drop", "drag_end"] {
            assert_eq!(
                events
                    .borrow()
                    .iter()
                    .filter(|(k, _)| k == expected)
                    .count(),
                1,
                "{expected}"
            );
        }
    });
}

#[test]
fn theme_still_paints_an_unbound_or_tiny_ribbon_and_keeps_authored_surface_colors() {
    test_app(675., |rt, host, _, _| {
        let mut tree: UiNode = serde_json::from_value(serde_json::json!({
            "name":"Root","kind":"form","w":700,"h":400,"fill":"#654321","children":[
                {"name":"Empty","kind":"ribbon","x":10,"y":10,"w":150,"h":50},
                {"name":"Tiny","kind":"ribbon","x":210,"y":10,"w":16,"h":12},
                {"name":"Custom","kind":"ribbon","x":10,"y":100,"w":300,"h":145,
                 "fill":"#a15e79","text_color":"#10995a"}]
        }))
        .unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        let xml = r#"<customUI><ribbon><tabs><tab id="t" label="Ribbon"><group id="g" label="Group"><button id="b" label="WWW"/></group></tab></tabs></ribbon></customUI>"#;
        let model_a = Model::parse(xml).unwrap();
        let model_b = Model::parse(xml).unwrap();
        host.change(move |s| {
            s.replace_tree(tree);
            s.install_ribbon("Tiny", model_a)?;
            s.install_ribbon("Custom", model_b)
        })
        .unwrap();
        rt.update_if(|s, _| s.refresh());
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        for (mode, palette) in [(Mode::Dark, &DARK), (Mode::Light, &LIGHT)] {
            host.set_theme(mode);
            frames(rt);
            let f = live_frame(rt, W, H);
            assert!(
                f.contains(rgb(palette.panel), 2, [15, 15, 130, 30]),
                "empty {mode:?}"
            );
            assert!(
                f.contains(rgb(palette.panel), 2, [211, 11, 13, 9]),
                "tiny {mode:?}"
            );
            // Explicit body color is not a theme token; headers still are.
            assert!(
                f.contains(rgb(0xa15e79), 2, [200, 160, 50, 40]),
                "authored surface {mode:?}"
            );
            assert!(
                f.contains(rgb(palette.tab), 2, [210, 102, 45, 20]),
                "themed header {mode:?}"
            );
        }
    });
}
