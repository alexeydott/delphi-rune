// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native Rune Kit portals. No FMX window or test-only widget is used for these surfaces.
use super::{view::node_key, ViewStamp, WindowState};
use crate::overlay_model::{target, Kind, Open};
use crate::UiNode;
use rune::{row, Cx, El, Tx};
use rune_kit_core::{
    Button, Dialog, Menu, MenuItem, Popover, Toast, ToastRegion, Tooltip, TooltipAppearance,
};
use std::time::{Duration, Instant};

#[derive(Default)]
pub(super) struct Hints {
    hover: Option<String>,
    focus: Option<String>,
}
impl Hints {
    pub(super) fn prune(&mut self, root: &UiNode) {
        for owner in [&mut self.hover, &mut self.focus] {
            if owner
                .as_deref()
                .is_some_and(|id| target(root, id).is_none())
            {
                *owner = None;
            }
        }
    }
}
fn start(s: &mut WindowState, stamp: ViewStamp, name: &str, point: Option<[f32; 2]>) {
    s.flush_edits();
    let _ = s.client.show_user_overlay(stamp, name, point);
    s.refresh();
}
fn finish(
    s: &mut WindowState,
    stamp: ViewStamp,
    open: &Open,
    action: Option<&str>,
    reason: &'static str,
) {
    let _ = s
        .client
        .finish_overlay(stamp, &open.name, open.serial, action, reason);
    s.refresh();
}
fn hint(s: &mut WindowState, stamp: ViewStamp, name: &str, on: bool, hover: bool) {
    if stamp.epoch != s.snapshot.stamp.epoch || s.ribbon_ui.file_mount.is_some() {
        return;
    }
    let before = s.overlay_input.hover.as_deref() == Some(name)
        || s.overlay_input.focus.as_deref() == Some(name);
    let slot = if hover {
        &mut s.overlay_input.hover
    } else {
        &mut s.overlay_input.focus
    };
    if on && slot.as_deref() != Some(name) {
        *slot = Some(name.to_string());
    } else if !on && slot.as_deref() == Some(name) {
        *slot = None;
    } else {
        return;
    }
    if let Some(open) = s.snapshot.overlays.popup.clone() {
        let active = Some(open.name.as_str());
        // Retain a focused OR hovered hint; never let passive input steal an interactive popup.
        if target(&s.snapshot.tree, &open.name).is_none_or(|o| o.kind != Kind::Tooltip)
            || s.overlay_input.focus.as_deref() == active
            || s.overlay_input.hover.as_deref() == active
        {
            return;
        }
        finish(s, stamp, &open, None, "leave");
        // Delphi can change the page or open another popup during the close callback.
        if stamp.epoch != s.snapshot.stamp.epoch || s.snapshot.overlays.popup.is_some() {
            return;
        }
    } else if !on || before {
        // An explicitly dismissed hint does not reopen on duplicate focus/hover notifications.
        return;
    }
    let next = if on {
        Some(name.to_owned())
    } else {
        s.overlay_input
            .focus
            .clone()
            .or_else(|| s.overlay_input.hover.clone())
    };
    if let Some(next) =
        next.filter(|id| target(&s.snapshot.tree, id).is_some_and(|o| o.kind == Kind::Tooltip))
    {
        start(s, stamp, &next, None);
    }
}
pub(super) fn bind(element: El, node: &UiNode, stamp: ViewStamp, enabled: bool) -> El {
    let Some(spec) = node.overlay.as_ref().filter(|_| enabled) else {
        return element;
    };
    let name = node.name.clone();
    match spec.kind {
        Kind::ContextMenu => element
            .has_popup(rune::HasPopup::Menu)
            .chain_on_secondary_press_local_handler(rune::PointerHandler::new(
                move |s: &mut WindowState, p, tx| {
                    tx.focus(node_key(stamp, &name), true);
                    start(s, stamp, &name, Some([p.window_x, p.window_y]));
                },
            )),
        Kind::Tooltip => {
            let second = name.clone();
            element
                .description(spec.body.clone())
                .chain_on_hover_change_handler(rune::BoolHandler::new(
                    move |s: &mut WindowState, on, _tx| hint(s, stamp, &name, on, true),
                ))
                .chain_on_focus_change(move |s: &mut WindowState, on, _tx| {
                    hint(s, stamp, &second, on, false)
                })
        }
        kind => {
            let element = if matches!(kind, Kind::Modal | Kind::Popover) {
                element.has_popup(rune::HasPopup::Dialog)
            } else {
                element
            };
            // Run after the ordinary Delphi press/drag binding; a reentrant page or blueprint
            // change is checked by the host before an overlay is shown.
            element.chain_on_press(move |s: &mut WindowState| {
                start(s, stamp, &name, None);
            })
        }
    }
}
pub(super) fn tick(s: &mut WindowState, tx: &mut Tx) -> bool {
    let Some(open) = s.snapshot.overlays.toast.clone() else {
        return false;
    };
    let Some(spec) = target(&s.snapshot.tree, &open.name) else {
        return false;
    };
    if spec.duration_ms == 0 {
        return false;
    }
    let duration = Duration::from_millis(u64::from(spec.duration_ms));
    let age = Instant::now().saturating_duration_since(open.at);
    if age >= duration {
        finish(s, s.snapshot.stamp, &open, None, "timeout");
        true
    } else {
        tx.wake_after(duration - age);
        false
    }
}
/// Used once after the ordinary control tree has been built. Nothing is mounted for hidden
/// or disabled ancestors. Toasts are non-modal and sit below any dismiss shield.
pub(super) fn append_layers(s: &WindowState, cx: &mut Cx<WindowState>, layer: &mut Vec<El>) {
    let slots = &s.snapshot.overlays;
    if slots.popup.is_none() && slots.toast.is_none() {
        return;
    }
    let k = s.theme.kit();
    let stamp = s.snapshot.stamp;
    let (w, _) = cx.window_size();
    for open in [slots.toast.as_ref(), slots.popup.as_ref()]
        .into_iter()
        .flatten()
    {
        let Some(spec) = target(&s.snapshot.tree, &open.name) else {
            continue;
        };
        let anchor = node_key(stamp, &open.name);
        let id = format!("popup-{}-{}", anchor, open.serial);
        let a = open.clone();
        let close = move |s: &mut WindowState| finish(s, stamp, &a, None, "dismiss");
        let body_width = (w - 32.).clamp(128., 350.);
        match spec.kind {
            Kind::Tooltip => Tooltip::new(&id)
                .open(true)
                .appearance(TooltipAppearance::Standard)
                .anchor_key(anchor)
                .label(&spec.body)
                .on_escape(move |s: &mut WindowState, _| close(s))
                .build_overlay(k, layer),
            Kind::ContextMenu => {
                let mut m = Menu::new(&id)
                    .open(true)
                    .focus_return(anchor.clone())
                    .on_close(close)
                    .modal(true)
                    .min_width(176.)
                    .max_width(body_width);
                // Real secondary events (including Shift+F10) have a window-point anchor. For a
                // programmatic open use the live trigger's bottom edge, never obsolete FMX x/y.
                if let Some([x, y]) = open.point {
                    m = m.at(x, y);
                } else if let Some(rect) = cx.window_layout_with(&anchor, |r| r) {
                    m = m.at(rect[0], rect[1] + rect[3]);
                }
                for action in &spec.actions {
                    let data = open.clone();
                    let choice = action.id.clone();
                    let action_key = format!("{id}:action:{}", action.id);
                    m = m.item(MenuItem::new(&action.label).key(action_key).on_select(
                        move |s: &mut WindowState| finish(s, stamp, &data, Some(&choice), "action"),
                    ));
                }
                m.build_overlay(k, layer);
            }
            Kind::Popover => {
                let mut p = Popover::new(&id)
                    .anchor_key(anchor.clone())
                    .focus_return_key(anchor)
                    .open(true)
                    .width(body_width)
                    .title(&spec.title)
                    .description(&spec.body)
                    .on_close(close);
                for action in &spec.actions {
                    let data = open.clone();
                    let choice = action.id.clone();
                    p = p.child(
                        Button::new(&action.label)
                            .on_press(move |s: &mut WindowState, _tx: &mut Tx| {
                                finish(s, stamp, &data, Some(&choice), "action")
                            })
                            .build(k)
                            .press_on_return()
                            .key(format!("{id}:action:{}", action.id)),
                    );
                }
                p.build_overlay(k, layer);
            }
            Kind::Modal => {
                let mut d = Dialog::new(&id, &spec.title)
                    .open(true)
                    .width(body_width)
                    .description(&spec.body)
                    .fit()
                    .body_scrollable(true)
                    .click_outside(false)
                    .focus_return(anchor)
                    .on_close(close);
                if !spec.dismiss_label.is_empty() {
                    d = d.close_label(spec.dismiss_label.clone());
                }
                if !spec.actions.is_empty() {
                    let mut bar = row().gap(8.).wrap();
                    for action in &spec.actions {
                        let data = open.clone();
                        let choice = action.id.clone();
                        bar = bar.child(
                            Button::new(&action.label)
                                .on_press(move |s: &mut WindowState, _tx: &mut Tx| {
                                    finish(s, stamp, &data, Some(&choice), "action")
                                })
                                .build(k)
                                .press_on_return()
                                .key(format!("{id}:action:{}", action.id)),
                        );
                    }
                    d = d.footer(bar);
                }
                d.build(k, layer);
            }
            Kind::Toast => {
                let mut t = Toast::new(&id, &spec.title)
                    .description(&spec.body)
                    .width(body_width)
                    .on_close(close);
                if let Some(action) = spec.actions.first() {
                    let data = open.clone();
                    let choice = action.id.clone();
                    t = t.action(
                        k,
                        &action.label,
                        true,
                        move |s: &mut WindowState, _tx: &mut Tx| {
                            finish(s, stamp, &data, Some(&choice), "action")
                        },
                    );
                }
                layer.push(
                    ToastRegion::new()
                        .pin(None, None, Some(12.), Some(12.))
                        .toast(t.build(k))
                        .build(k),
                );
            }
        }
    }
}

#[cfg(test)]
mod hint_handoff_test {
    use super::*;
    use crate::{host::WINDOW_TEST_LOCK, RuneHost};
    use std::{
        ffi::{c_char, c_void},
        ptr,
    };
    extern "C" fn observe(_: *mut c_void, _: *const c_char, _: *const c_char, _: *const c_char) {}
    #[test]
    fn hovering_second_hint_survives_first_losing_keyboard_focus() {
        let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let host = RuneHost::start(Some(observe), ptr::null_mut()).unwrap();
        let mut tree: UiNode = serde_json::from_value(serde_json::json!({
            "name":"Root","kind":"form","w":320,"h":200,"children":[
                {"name":"A","kind":"button","w":60,"h":32,"overlay":{"kind":"tooltip","body":"First"}},
                {"name":"B","kind":"button","x":100,"w":60,"h":32,"overlay":{"kind":"tooltip","body":"Second"}}
            ]
        })).unwrap();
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
        let mut s = WindowState::from_snapshot(client, snapshot, None);
        hint(&mut s, stamp, "A", true, false); // keyboard focus
        assert_eq!(
            s.snapshot.overlays.popup.as_ref().map(|o| o.name.as_str()),
            Some("A")
        );
        hint(&mut s, stamp, "B", true, true); // B under stationary pointer
        hint(&mut s, stamp, "A", false, false); // A blurred; only B remains eligible
        assert_eq!(
            s.snapshot.overlays.popup.as_ref().map(|o| o.name.as_str()),
            Some("B")
        );
        hint(&mut s, stamp, "B", false, true);
        assert!(s.snapshot.overlays.popup.is_none());
        // Direct enter-before-leave (Windows pointer transfer ordering), followed by an old leave.
        hint(&mut s, stamp, "A", true, true);
        hint(&mut s, stamp, "B", true, true);
        hint(&mut s, stamp, "A", false, true);
        assert_eq!(
            s.snapshot.overlays.popup.as_ref().map(|o| o.name.as_str()),
            Some("B")
        );
        // Escape suppresses the same hint until a new ownership transition.
        let open = s.snapshot.overlays.popup.clone().unwrap();
        finish(&mut s, stamp, &open, None, "dismiss");
        hint(&mut s, stamp, "B", true, true);
        hint(&mut s, stamp, "B", true, false);
        assert!(s.snapshot.overlays.popup.is_none());
        hint(&mut s, stamp, "B", false, true);
        hint(&mut s, stamp, "B", false, false);
        hint(&mut s, stamp, "B", true, true);
        assert_eq!(
            s.snapshot.overlays.popup.as_ref().map(|o| o.name.as_str()),
            Some("B")
        );
    }
}
