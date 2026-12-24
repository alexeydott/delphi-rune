// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in two-line captions for large Ribbon commands. Measure the same
//! logical text style used for paint; keep the legacy size policy untouched.

use super::{layout::{current_label, main_control}, visible, Control, Kind, Model};
use crate::ribbon::LargeLabelLayout;
use rune::TextStyle;
use std::{
    collections::{BTreeMap, HashMap, VecDeque},
    hash::{DefaultHasher, Hash, Hasher},
    sync::{Arc, Weak},
};

const MAX_CACHE: usize = 512;
const WIDTHS: [f32; 7] = [56., 64., 72., 80., 92., 104., 116.];
const CAPTION_PADDING: f32 = 6.;
const MENU_ARROW: f32 = 13.;
const GAP: f32 = 1.;
const EPS: f32 = 0.05;
pub(super) const CAPTION_HEIGHT: f32 = 28.;
pub(super) const SPLIT_DROP_HEIGHT: f32 = 22.;
pub(super) const CAPTION_STYLE: TextStyle = TextStyle {
    line_height: CAPTION_HEIGHT / 2.,
    ..TextStyle::new(12., 400.)
};

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct WidthPlan {
    pub(super) width: f32,
    pub(super) anywhere: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Geometry {
    pub(super) symbol: f32,
    pub(super) icon_area: f32,
    pub(super) caption_y: f32,
}

/// A wrapped large command is only offered while the visual can retain a
/// genuine >=24-point icon and a stable two-line caption band. Shorter decks
/// use the existing normal/icon tier instead of clipping the source.
pub(super) fn geometry(height: f32) -> Option<Geometry> {
    if !height.is_finite() {
        return None;
    }
    let icon_area = height - CAPTION_HEIGHT - GAP;
    let symbol = if icon_area >= 32. {
        32.
    } else if icon_area >= 24. {
        24.
    } else {
        return None;
    };
    Some(Geometry { symbol, icon_area, caption_y: height - CAPTION_HEIGHT })
}

pub(super) fn caption_width(width: f32, menu: bool) -> f32 {
    (width - CAPTION_PADDING - if menu { MENU_ARROW } else { 0. }).max(0.)
}

fn preferred_width(
    menu: bool,
    mut measure: impl FnMut(f32) -> (f32, f32),
) -> WidthPlan {
    for width in WIDTHS {
        let content = caption_width(width, menu);
        // Measure unlimited wrapped lines, not a clamped two-line result.
        let (w, h) = measure(content);
        if w.is_finite() && h.is_finite()
            && w >= 0. && h >= 0.
            && w <= content + EPS && h <= CAPTION_HEIGHT + EPS
        {
            return WidthPlan { width, anywhere: false };
        }
    }
    let width = *WIDTHS.last().expect("bounded candidates");
    // Zero-width measurement is Rune's min-content / widest unbreakable run.
    // Only fall back to grapheme wrapping for a token that cannot fit at all;
    // ordinary words retain natural line breaking plus the final ellipsis.
    let (min_content, _) = measure(0.);
    let anywhere = !min_content.is_finite() || min_content > caption_width(width, menu) + EPS;
    WidthPlan { width, anywhere }
}

#[derive(Default)]
pub(super) struct Metrics(HashMap<String, WidthPlan>);

impl Metrics {
    pub(super) fn get(&self, id: &str) -> Option<WidthPlan> {
        self.0.get(id).copied()
    }
}


// Font epoch includes scoped family identity. The stronger metric stamp also
// covers fallback resolution, lazy PUA, shaping configuration and provider
// changes; None means the shaper cannot yet supply cacheable measurements.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct FontKey {
    epoch: u64,
    metrics: (u64, u64),
}
fn font_key() -> Option<FontKey> {
    let epoch = rune::text::font_epoch();
    rune::text::metrics_stamp().map(|metrics| FontKey { epoch, metrics })
}

struct Entry {
    label: String,
    menu: bool,
    scale: u32,
    style: TextStyle,
    font: FontKey,
    plan: WidthPlan,
}

struct LastPlan {
    controls: Weak<BTreeMap<String, Arc<Control>>>,
    tab: String,
    scale: u32,
    font: Option<FontKey>,
    metrics: Arc<Metrics>,
}
impl LastPlan {
    fn matches(&self, m: &Model, tab: &Control, scale: u32) -> bool {
        self.tab == tab.id && self.scale == scale
            && self.controls.upgrade().is_some_and(|old| Arc::ptr_eq(&old, &m.controls))
    }
}

/// A bounded per-window measurement cache. Hash collisions are exact-checked.
/// The last plan retains only primitive geometry and IDs, not Ribbon models
/// or their raster resources. Replacing the control map (even same ID and
/// label revision), scale or font measurement environment invalidates the plan.
#[derive(Default)]
pub(super) struct Cache {
    entries: HashMap<u64, Entry>,
    order: VecDeque<u64>,
    last: Option<LastPlan>,
    #[cfg(test)]
    measurements: usize,
}

impl Cache {
    fn width(&mut self, label: &str, menu: bool, scale: u32, font: Option<FontKey>) -> WidthPlan {
        let style = CAPTION_STYLE;
        let key = font.map(|font| {
            let mut key = DefaultHasher::new();
            label.hash(&mut key);
            menu.hash(&mut key);
            scale.hash(&mut key);
            style.hash(&mut key);
            font.hash(&mut key);
            key.finish()
        });
        if let (Some(key), Some(font)) = (key, font) {
            if let Some(entry) = self.entries.get(&key) {
                if entry.label == label && entry.menu == menu && entry.scale == scale
                    && entry.style == style && entry.font == font
                {
                    return entry.plan;
                }
            }
        }
        #[cfg(test)]
        { self.measurements += 1; }
        let plan = preferred_width(menu, |width| rune::text::measure(label, &[], style, Some(width)));
        if let (Some(key), Some(font)) = (key, font) {
            if !self.entries.contains_key(&key) {
                if self.entries.len() >= MAX_CACHE {
                    if let Some(old) = self.order.pop_front() {
                        self.entries.remove(&old);
                    }
                }
                self.order.push_back(key);
            }
            self.entries.insert(key, Entry {
                label: label.to_owned(), menu, scale, style, font, plan,
            });
        }
        plan
    }

    fn invalidate_font(&mut self, font: FontKey) {
        // A sampled environment changed during shaping. Never publish entries
        // produced during that pass under its old key, even if that key could
        // later be re-entered through a scoped font context.
        self.entries.retain(|_, entry| entry.font != font);
        self.order.retain(|key| self.entries.contains_key(key));
    }

    pub(super) fn prepare(&mut self, m: &Model, tab: &Control, scale: f32) -> Arc<Metrics> {
        self.prepare_with_font(m, tab, scale, font_key)
    }

    fn prepare_with_font(
        &mut self, m: &Model, tab: &Control, scale: f32,
        mut current_font: impl FnMut() -> Option<FontKey>,
    ) -> Arc<Metrics> {
        let scale = (if scale.is_finite() && scale > 0. { scale } else { 1. }).to_bits();
        let mut sampled = None;
        if let Some(last) = self.last.as_ref().filter(|last| last.matches(m, tab, scale)) {
            // Entirely legacy documents never query or initialize the text
            // measurement system just to plan their unchanged captions.
            if last.metrics.0.is_empty() {
                return last.metrics.clone();
            }
            let font = current_font();
            if font.is_some() && font == last.font {
                return last.metrics.clone();
            }
            sampled = Some(font);
        }
        let mut candidates = Vec::new();
        for group in visible(m, &tab.children) {
            for command in visible(m, &group.children) {
                let main = main_control(m, command);
                // The split parent may opt in; the visible primary/lone menu
                // can also opt in. The same plan is shared with that actual
                // painted child. A hidden primary never lends its icon/title.
                if (command.large_label_layout == LargeLabelLayout::Wrap
                    || main.large_label_layout == LargeLabelLayout::Wrap)
                    && (command.size == "large" || main.size == "large")
                {
                    candidates.push((command, main));
                }
            }
        }
        if candidates.is_empty() {
            let metrics = Arc::new(Metrics::default());
            self.last = Some(LastPlan {
                controls: Arc::downgrade(&m.controls), tab: tab.id.clone(), scale,
                font: None, metrics: metrics.clone(),
            });
            return metrics;
        }
        let mut font = sampled.unwrap_or_else(&mut current_font);
        // One retry if font materialization changed during the first pass.
        // Unresolved or continuously changing fonts use transient geometry:
        // no cached plan or poisoned entry survives the pass.
        for attempt in 0..2 {
            let mut metrics = Metrics::default();
            for (command, main) in &candidates {
                let menu = main.kind == Kind::Menu;
                let plan = self.width(current_label(main), menu, scale, font);
                metrics.0.insert(command.id.clone(), plan);
                if command.id != main.id {
                    metrics.0.insert(main.id.clone(), plan);
                }
            }
            let metrics = Arc::new(metrics);
            let after = current_font();
            if font.is_some() && font == after {
                self.last = Some(LastPlan {
                    controls: Arc::downgrade(&m.controls), tab: tab.id.clone(), scale,
                    font, metrics: metrics.clone(),
                });
                return metrics;
            }
            if let Some(font) = font {
                self.invalidate_font(font);
            }
            self.last = None;
            if attempt == 1 || (font.is_none() && after.is_none()) {
                return metrics;
            }
            font = after;
        }
        unreachable!("two bounded attempts return a plan")
    }
}

#[cfg(test)]
#[path = "gui_ribbon_wrap_tests.rs"]
mod tests;
