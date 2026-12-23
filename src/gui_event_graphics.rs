// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Window-local shortcuts and external OS files. Neither acts as a global hook.
use super::{geometry::Placed, WindowState};
use crate::{
    event_graphics::{acceptable_paths, path_payload},
    host::{PointerEventKind, ViewStamp},
    UiNode,
};
use rune::El;

pub(super) fn bind_drop(out: El, n: &UiNode, stamp: ViewStamp, enabled: bool) -> El {
    if !enabled || !n.event_graphics.as_ref().is_some_and(|e| e.file_drop) {
        return out;
    }
    let id = n.name.clone();
    out.accepts_drag(|_: &WindowState, paths| acceptable_paths(paths))
        // This consumer imports a list of paths; it cannot finalize a Move, Link or Ask.
        // Pinned Rune constrains explicit feedback to the source offer on each backend.
        .drop_feedback(|_: &WindowState, _| rune::DropFeedback::copy())
        .on_drop_files(move |s: &mut WindowState, paths, tx| {
            if tx.drop_operation() != Some(rune::DragOperation::Copy) {
                return;
            }
            if let Some(payload) = path_payload(paths) {
                s.flush_edits();
                let _ = s
                    .client
                    .pointer_event(stamp, &id, PointerEventKind::FilesDrop, &payload);
                s.refresh();
            }
        })
}
struct Binding {
    id: String,
    spec: String,
    chord: rune::Chord,
}
fn collect(placed: Placed<'_>, active: &mut Vec<Binding>) {
    let n = placed.model;
    if !n.visible || !n.enabled || placed.rect.w <= 0. || placed.rect.h <= 0. {
        return;
    }
    // Traverse the computed layout in front-to-back order. A zero-sized ancestor has no Rune element.
    for i in n.interactive_indices().rev() {
        collect(placed.child(i), active);
    }
    if let Some(e) = &n.event_graphics {
        for (spec, chord) in e.shortcuts.iter().zip(&e.chords) {
            active.push(Binding {
                id: n.name.clone(),
                spec: spec.clone(),
                chord: *chord,
            });
        }
    }
}
pub(super) fn bind_keys(out: El, n: Placed<'_>, stamp: ViewStamp) -> El {
    let mut active = Vec::new();
    collect(n, &mut active);
    if active.is_empty() {
        return out;
    }
    // Rune's fallback is suppressed during IME/repeat, behind modal boundaries and after a handled key.
    out.on_menu_shortcut_fallback(move |s: &mut WindowState, ev, tx| {
        if tx.text_focused() {
            return false;
        }
        let Some(binding) = active.iter().find(|b| b.chord.matches_tx(ev, tx)) else {
            return false;
        };
        let payload = serde_json::json!({"chord":binding.spec}).to_string();
        let handled = s
            .client
            .pointer_event(stamp, &binding.id, PointerEventKind::Shortcut, &payload)
            .is_ok();
        if handled {
            s.refresh();
        }
        handled
    })
}
#[cfg(test)]
#[path = "gui_event_graphics_tests.rs"]
mod tests;
