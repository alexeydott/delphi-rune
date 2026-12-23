// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Bind only managed visual properties. No FFI, snapshot mutation or rebuild on a playback tick.
use crate::{
    animation::{Track, PLAYING},
    UiNode,
};
use rune::{El, Live, Tx};
use std::collections::HashMap;
use std::time::{Duration, Instant};

pub(super) struct Sources {
    offset: Option<Live<[f32; 2]>>,
    opacity: Option<Live<f32>>,
}
impl Sources {
    pub(super) fn bind(&self, mut el: El) -> El {
        if let Some(v) = &self.offset {
            el = el.live_offset(v)
        }
        if let Some(v) = &self.opacity {
            el = el.live_opacity(v)
        }
        el
    }
}
struct Playing {
    control: Track,
    offset: Option<([f32; 2], Live<[f32; 2]>)>,
    opacity: Option<([f32; 2], Live<f32>)>,
}
impl Playing {
    fn tick(&self, now: Instant) -> bool {
        let at = self.control.info(now);
        if let Some(([x, y], v)) = &self.offset {
            v.snap([*x * at.position, *y * at.position]);
        }
        if let Some(([lo, hi], v)) = &self.opacity {
            v.snap((hi - lo).mul_add(at.position, *lo));
        }
        at.phase == PLAYING
    }
}
#[derive(Default)]
pub(super) struct Bindings {
    sources: HashMap<String, Sources>,
    active: Vec<Playing>,
}
impl Bindings {
    pub(super) fn get(&self, key: &str) -> Option<&Sources> {
        self.sources.get(key)
    }
    pub(super) fn sync(&mut self, root: &UiNode, reset: bool, now: Instant) {
        self.active.clear();
        // An ordinary snapshot has no extra traversal or allocation for this feature.
        if root.controlled_animation_count == 0 {
            self.sources.clear();
            return;
        }
        let mut old = std::mem::take(&mut self.sources);
        if reset {
            old.clear()
        }
        self.visit(root, true, &mut old, now);
    }
    fn visit(
        &mut self,
        n: &UiNode,
        inherited: bool,
        old: &mut HashMap<String, Sources>,
        now: Instant,
    ) {
        if !n.visible {
            return;
        }
        if let Some(g) = n.event_graphics.as_ref() {
            if let Some(control) = g.transport {
                let base =
                    n.opacity.unwrap_or(1.) * if inherited && !n.enabled { 0.55 } else { 1. };
                let sources = old.remove(&n.name).unwrap_or_else(|| Sources {
                    offset: g.motion.map(|_| Live::new([0., 0.])),
                    opacity: g.opacity_motion.map(|_| Live::new(base)),
                });
                let play = Playing {
                    control,
                    offset: g.motion.zip(sources.offset.clone()),
                    opacity: g
                        .opacity_motion
                        .map(|v| [v[0] * base, v[1] * base])
                        .zip(sources.opacity.clone()),
                };
                if play.tick(now) {
                    self.active.push(play)
                }
                self.sources.insert(n.name.clone(), sources);
            }
        }
        // A disabled selected tab still paints the page but does not enable its children.
        let enabled =
            inherited && n.enabled && (n.kind != "tabs" || !n.interactive_range().is_empty());
        for i in n.presented_indices() {
            self.visit(&n.children[i], enabled && n.permits_child(i,true), old, now)
        }
    }
    pub(super) fn tick(&mut self, now: Instant, tx: &mut Tx) {
        // Rune still polls a covered/minimized window to deliver other events. Do not
        // publish invisible samples or re-arm an immediate wake. The host polls again
        // on reveal, when these unchanged monotonic tracks catch up in one sample.
        if !tx.window_visible() {
            return;
        }
        self.active.retain(|p| p.tick(now));
        if !self.active.is_empty() {
            tx.wake_after(Duration::ZERO)
        }
    }
}

#[cfg(test)]
#[path = "gui_animation_tests.rs"]
mod tests;
