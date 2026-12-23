// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native Rune Kit graph and video-review controls. A graph's mutable drag/camera and
//! a media decoder belong to one window, not the serializable application model.
use super::{advanced, geometry::Placed, view::node_key, WindowState};
use crate::{
    controls::{Gesture, Spec},
    host::ViewStamp,
    rich_controls::Input,
    UiNode,
};
use rune::{El, Tx};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;

#[path = "gui_studio_graph.rs"]
mod graph;
#[path = "gui_studio_media.rs"]
mod media;
#[cfg(test)]
#[path = "gui_studio_tests.rs"]
mod tests;

pub(super) fn supports(spec: &Spec) -> bool {
    matches!(spec, Spec::NodeGraph(_) | Spec::Media(_))
}

struct Origin {
    name: String,
    stamp: ViewStamp,
    revision: u64,
}
impl Origin {
    fn new(s: &WindowState, name: &str, revision: u64) -> Self {
        Self {
            name: name.into(),
            stamp: s.snapshot.stamp,
            revision,
        }
    }
    fn valid(&self, s: &WindowState) -> bool {
        advanced::current(s, self.stamp, &self.name, self.revision)
    }
    fn dispatch(&self, s: &mut WindowState, input: Input, flush: bool) -> Option<u64> {
        if !self.valid(s) {
            return None;
        }
        if flush {
            s.flush_edits();
            if !self.valid(s) {
                return None;
            }
        }
        s.client
            .control_gesture(self.stamp, &self.name, self.revision, Gesture::Rich(input))
            .ok()
    }
    fn key(&self) -> String {
        node_key(self.stamp, &self.name)
    }
}

#[derive(Copy, Clone, PartialEq, Eq)]
enum VideoMode {
    Gpu,
    Negotiate,
    Cpu,
}
pub(super) struct Local {
    policy: rune::CpuFirst,
    tier: std::cell::Cell<Option<rune::RenderTier>>,
    graphs: BTreeMap<String, graph::Entry>,
    media: BTreeMap<String, media::Entry>,
    graph_scratch: rune_kit_core::node_graph::NodeGraphState,
    media_scratch: rune_kit_core::media_viewer::MediaViewerState,
    shown: bool,
    graph_work: bool,
    preview: bool,
    has_studio: bool,
}
impl Default for Local {
    fn default() -> Self {
        Self {
            policy: rune::CpuFirst::Only.effective(),
            tier: Default::default(),
            graphs: BTreeMap::new(),
            media: BTreeMap::new(),
            graph_scratch: Default::default(),
            media_scratch: Default::default(),
            shown: true,
            graph_work: false,
            preview: false,
            has_studio: false,
        }
    }
}

impl Local {
    pub(super) fn set_renderer_policy(&mut self, policy: rune::CpuFirst) {
        self.policy = policy;
    }
    pub(super) fn note_render_tier(&self, tier: Option<rune::RenderTier>) {
        self.tier.set(tier);
    }
    fn video_mode(&self) -> VideoMode {
        if matches!(
            self.tier.get(),
            Some(rune::RenderTier::HardwareGpu | rune::RenderTier::SoftwareGpu)
        ) {
            VideoMode::Gpu
        } else if matches!(self.policy, rune::CpuFirst::Only) {
            VideoMode::Cpu
        } else {
            VideoMode::Negotiate
        }
    }
    /// A snapshot export is a renderer, never an owner of a playback session.
    pub(super) fn disable_playback_for_preview(&mut self) {
        self.preview = true;
        self.shown = false;
    }
}

fn any(n: &UiNode) -> bool {
    n.widget.as_ref().is_some_and(|w| supports(&w.spec)) || n.children.iter().any(any)
}
// Keep disabled but visible controls present: Kit paints their geometry/read-only state.
// A hidden tab/accordion branch is not visited and cannot retain its decoder or a drag.
fn visit<'a>(n: &'a UiNode, f: &mut impl FnMut(&'a UiNode)) {
    if !n.visible {
        return;
    }
    if n.widget.as_ref().is_some_and(|w| supports(&w.spec)) {
        f(n);
    }
    for i in n.presented_indices() {
        visit(&n.children[i], f);
    }
}
pub(super) fn sync(s: &mut WindowState, reset: bool) {
    if reset {
        let l = &mut s.studio;
        l.graphs.clear();
        l.media.clear();
        l.has_studio = any(&s.snapshot.tree);
    }
    if !s.studio.has_studio {
        return;
    }
    let mut list = Vec::new();
    visit(&s.snapshot.tree, &mut |n| {
        let w = n.widget.as_ref().unwrap();
        list.push((
            n.name.clone(),
            w.scope,
            w.revision,
            Arc::clone(&w.spec),
            w.reachable
                && s.ribbon_ui.file_mount.is_none()
                && !super::ribbon::blocked_by_app_overlay(&s.snapshot)
                && advanced::permits(s, &n.name),
        ));
    });
    let mut keep = BTreeSet::new();
    for (name, scope, rev, spec, eligible) in list {
        keep.insert(name.clone());
        match spec.as_ref() {
            Spec::NodeGraph(m) => {
                let e = s
                    .studio
                    .graphs
                    .entry(name)
                    .or_insert_with(|| graph::Entry::new(m, scope, rev));
                e.sync(m, scope, rev);
            }
            Spec::Media(m) => {
                let mode = s.studio.video_mode();
                let e = s.studio.media.entry(name).or_default();
                e.sync(
                    m,
                    scope,
                    rev,
                    !s.studio.preview && s.studio.shown && eligible,
                    mode,
                );
            }
            _ => {}
        }
    }
    s.studio.graphs.retain(|name, _| keep.contains(name));
    s.studio.media.retain(|name, _| keep.contains(name));
}
pub(super) fn control(
    s: &WindowState,
    p: Placed<'_>,
    frame: El,
    en: bool,
    _layers: &mut Vec<El>,
) -> El {
    let n = p.model;
    let Some(w) = &n.widget else {
        return frame;
    };
    let t = Origin::new(s, &n.name, w.revision);
    let sz = p.rect.size();
    match w.spec.as_ref() {
        Spec::NodeGraph(m) => graph::control(s, m, t, frame, sz, en),
        Spec::Media(m) => media::control(s, m, t, frame, sz, en),
        _ => frame,
    }
}
pub(super) fn visibility(s: &mut WindowState, shown: bool, tx: &mut Tx) {
    if s.studio.preview || s.studio.shown == shown {
        return;
    }
    s.studio.shown = shown;
    if !shown {
        media::suspend(s);
    }
    if s.studio.has_studio {
        tx.wake_after(std::time::Duration::ZERO);
    }
}
pub(super) fn tick(s: &mut WindowState, tx: &mut Tx) -> bool {
    if s.studio.preview || !s.studio.has_studio {
        return false;
    }
    if s.studio.shown != tx.window_visible() {
        visibility(s, tx.window_visible(), tx);
    }
    if !s.studio.shown {
        return false;
    }
    let changed = graph::tick(s, tx);
    media::tick(s, tx) || changed
}
