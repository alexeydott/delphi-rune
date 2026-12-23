// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Window-local Rune Kit state for civil temporal fields and transient panels.
//! The SDK's FIFO-backed control specification is the sole committed value.
use super::{
    geometry::{self, Placed},
    view::node_key,
    ViewStamp, WindowState,
};
use crate::{
    controls::{Gesture, Spec},
    host::ViewSnapshot,
    UiNode,
};
use rune::{Cx, El, Tx};
use std::collections::{BTreeMap, BTreeSet};

#[path = "gui_extended_panels.rs"]
mod panels;
#[path = "gui_extended_temporal.rs"]
mod temporal;
#[cfg(test)]
#[path = "gui_extended_advanced_tests.rs"]
mod tests;

pub(super) fn supports(spec: &Spec) -> bool {
    matches!(
        spec,
        Spec::DateRange { .. }
            | Spec::Time { .. }
            | Spec::DateTime { .. }
            | Spec::HoverCard { .. }
            | Spec::Drawer { .. }
            | Spec::Sheet { .. }
    )
}
fn walk<'a>(n: &'a UiNode, f: &mut impl FnMut(&'a UiNode)) {
    if !n.visible || !n.enabled {
        return;
    }
    f(n);
    for ix in n.interactive_indices() {
        walk(&n.children[ix], f);
    }
}
fn active<'a>(n: &'a UiNode, name: &str) -> Option<&'a UiNode> {
    if !n.visible || !n.enabled {
        return None;
    }
    if n.name == name {
        return Some(n);
    }
    n.interactive_indices()
        .find_map(|i| active(&n.children[i], name))
}
pub(super) fn permits(s: &WindowState, name: &str) -> bool {
    s.advanced
        .front
        .as_deref()
        .is_none_or(|m| active(&s.snapshot.tree, m).is_some_and(|n| active(n, name).is_some()))
}
/// An informational subtree has no actionable children by schema. Its live
/// feedback is still visible, unless the authored indicator/ancestor is disabled.
pub(super) fn passive_feedback_enabled(s: &WindowState, id: &str) -> bool {
    s.advanced.hover_open.iter().any(|name| {
        permits(s, name)
            && active(&s.snapshot.tree, name)
                .and_then(|owner| active(owner, id))
                .and_then(|leaf| leaf.widget.as_ref())
                .is_some_and(|widget| {
                    matches!(
                        widget.spec.as_ref(),
                        Spec::Spinner { running: true, .. }
                            | Spec::Loader { running: true, .. }
                            | Spec::Skeleton { running: true, .. }
                    )
                })
    })
}
pub(super) fn current(s: &WindowState, stamp: ViewStamp, name: &str, revision: u64) -> bool {
    s.shutdown.get().is_none()
        && s.snapshot.stamp.epoch == stamp.epoch
        && s.ribbon_ui.file_mount.is_none()
        && !super::ribbon::blocked_by_app_overlay(&s.snapshot)
        && permits(s, name)
        && active(&s.snapshot.tree, name)
            .and_then(|n| n.widget.as_ref())
            .is_some_and(|w| {
                w.reachable && w.revision == revision && w.scope <= stamp.control_scope
            })
}
#[derive(Clone)]
struct Target {
    name: String,
    stamp: ViewStamp,
    rev: u64,
}
impl Target {
    fn new(s: &WindowState, n: &UiNode) -> Self {
        Self {
            name: n.name.clone(),
            stamp: s.snapshot.stamp,
            rev: n.widget.as_ref().unwrap().revision,
        }
    }
    fn key(&self) -> String {
        node_key(self.stamp, &self.name)
    }
    fn valid(&self, s: &WindowState) -> bool {
        current(s, self.stamp, &self.name, self.rev)
    }
    fn send(&self, s: &mut WindowState, g: Gesture) -> bool {
        if !self.valid(s) {
            return false;
        }
        s.flush_edits();
        if !self.valid(s) {
            return false;
        }
        let accepted = s
            .client
            .control_gesture(self.stamp, &self.name, self.rev, g)
            .is_ok();
        s.refresh();
        accepted
    }
}
#[derive(Default)]
pub(super) struct Local {
    times: BTreeMap<String, temporal::Entry>,
    scratch: temporal::Scratch,
    panels: BTreeMap<String, panels::Entry>,
    front: Option<String>,
    hover_open: Vec<String>,
    has_advanced: bool,
    scope: Option<u64>,
    scopes: BTreeMap<String, u64>,
    next_hover: Option<std::time::Instant>,
    panel_scratch: panels::Entry,
    range_popup: Option<String>,
}
pub(super) fn sync(local: &mut Local, snapshot: &ViewSnapshot, reset: bool) {
    if reset || local.scope.is_none() {
        *local = Local::default();
        fn any(n: &UiNode) -> bool {
            n.widget.as_ref().is_some_and(|w| supports(&w.spec)) || n.children.iter().any(any)
        }
        local.has_advanced = any(&snapshot.tree);
    }
    let previous = local.scope.replace(snapshot.stamp.control_scope);
    if !local.has_advanced {
        return;
    }
    let mut seen = BTreeSet::new();
    local.front = None;
    local.hover_open.clear();
    walk(&snapshot.tree, &mut |n| {
        let Some(w) = &n.widget else { return };
        if !supports(w.spec.as_ref()) {
            return;
        }
        seen.insert(n.name.clone());
        // A hide/reopen can occur between polls with the exact same final
        // value, revision and name. Conversely, an unrelated neighbour can
        // toggle visibility without invalidating this widget's live editor.
        let crossed = previous != local.scope
            && local
                .scopes
                .get(&n.name)
                .is_some_and(|scope| *scope != w.scope);
        if crossed {
            local.times.remove(&n.name);
            local.panels.remove(&n.name);
            if local.range_popup.as_deref() == Some(&n.name) {
                local.range_popup = None;
            }
        }
        if local.scopes.get(&n.name) != Some(&w.scope) {
            local.scopes.insert(n.name.clone(), w.scope);
        }
        if let Some(state) =
            temporal::Entry::seed_if_needed(w.spec.as_ref(), w.revision, local.times.get(&n.name))
        {
            local.times.insert(n.name.clone(), state);
            if local.range_popup.as_deref() == Some(&n.name) {
                local.range_popup = None;
            }
        }
        if panels::is_panel(w.spec.as_ref()) {
            let surface = local.panels.entry(n.name.clone()).or_default();
            surface.sync(w.spec.as_ref(), w.revision);
            if matches!(w.spec.as_ref(), Spec::HoverCard { open: true, .. }) {
                local.hover_open.push(n.name.clone());
            }
            if matches!(
                w.spec.as_ref(),
                Spec::Drawer { open: true, .. } | Spec::Sheet { open: true, .. }
            ) {
                local.front = Some(n.name.clone());
            }
        }
    });
    local.scopes.retain(|name, _| seen.contains(name));
    local.times.retain(|name, _| seen.contains(name));
    local.panels.retain(|name, _| seen.contains(name));
    if local
        .range_popup
        .as_ref()
        .is_some_and(|n| !local.times.contains_key(n))
    {
        local.range_popup = None;
    }
}
pub(super) fn control(
    s: &WindowState,
    p: Placed<'_>,
    frame: El,
    en: bool,
    layers: &mut Vec<El>,
) -> El {
    let n = p.model;
    let Some(w) = &n.widget else {
        return frame;
    };
    let t = Target::new(s, n);
    if panels::is_panel(&w.spec) {
        panels::trigger(s, &w.spec, t, frame, en, layers)
    } else {
        temporal::field(s, &w.spec, t, frame, p.rect.size(), en, layers)
    }
}
pub(super) fn append_layers(s: &WindowState, cx: &mut Cx<WindowState>, layers: &mut Vec<El>) {
    panels::layers(s, cx, layers)
}
pub(super) fn tick(s: &mut WindowState, tx: &mut Tx) -> bool {
    panels::tick(s, tx)
}
