// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Non-command and numeric Ribbon faces. The model is authoritative; only an
//! in-flight pointer sample belongs to the window. A retained input capture must
//! never commit into a document that the Delphi owner has replaced or patched.
use super::*;
use rune::{Drag, Phase};
use rune_kit_core::{headless::Slider, Progress};

#[derive(Clone)]
pub(super) struct Draft {
    pub(super) owner: Owner,
    pub(super) id: String,
    value: i32,
    start: i32,
    grabbed: bool,
}

impl Draft {
    fn matches(&self, o: &Owner, id: &str) -> bool {
        self.owner.same(o) && self.owner.revision == o.revision && self.id == id
    }
}

fn fraction(value: i32, lo: i32, hi: i32) -> f32 {
    ((f64::from(value) - f64::from(lo)) / (f64::from(hi) - f64::from(lo)).max(1.)).clamp(0., 1.)
        as f32
}

/// Quantize the physical/UIA f64 coordinate exactly once. Every i32 is
/// exactly representable here, including the final short interval and signed ties.
pub(super) fn nearest(c: &Control, raw: f64) -> i32 {
    let lo = c.min.unwrap_or(0) as i64;
    let hi = c.max.unwrap_or(100) as i64;
    let step = i64::from(c.step.unwrap_or(1)).max(1);
    let at = raw.clamp(lo as f64, hi as f64);
    let lower = lo + (((at - lo as f64) / step as f64).floor() as i64) * step;
    let upper = (lower + step).min(hi);
    if at - (lower as f64) < (upper as f64) - at {
        lower as i32
    } else {
        upper as i32
    }
}

#[derive(Clone)]
struct Target {
    o: Owner,
    id: String,
    gate: Option<menu::Gate>,
}
impl Target {
    fn control<'a>(&self, s: &'a WindowState) -> Option<&'a Control> {
        if blocked_by_app_overlay(&s.snapshot)
            || self.gate.as_ref().is_some_and(|g| !g.current(&s.ribbon_ui))
        {
            return None;
        }
        let m = self.o.doc(s)?;
        if m.revision != self.o.revision || !m.can_activate(&self.id) {
            return None;
        }
        m.controls
            .get(&self.id)
            .map(|v| v.as_ref())
            .filter(|c| c.kind == Kind::Slider)
    }
    fn clear(&self, s: &mut WindowState) -> bool {
        let matches = s
            .ribbon_ui
            .draft
            .as_ref()
            .is_some_and(|d| d.matches(&self.o, &self.id));
        if matches {
            s.ribbon_ui.draft = None;
        }
        matches
    }
    fn publish(&self, s: &mut WindowState, value: i32, commit: bool) {
        let Some(c) = self.control(s) else {
            self.clear(s);
            return;
        };
        if (commit && Some(value) == c.value) || (!commit && c.on_preview.is_none()) {
            return;
        }
        if commit {
            s.flush_edits();
        }
        if s.shutdown.get().is_some() {
            return;
        }
        let _ = s.client.ribbon_slider(
            self.o.stamp,
            &self.o.mount,
            self.o.generation,
            self.o.revision,
            &self.id,
            value,
            commit,
        );
        // An observer is allowed to patch/reimport synchronously, including during preview.
        s.refresh();
    }
    fn step(&self, s: &mut WindowState, direction: i32) {
        let Some(c) = self.control(s) else {
            return;
        };
        let value = c.step_slider(c.value.unwrap_or_default(), direction);
        self.clear(s);
        self.publish(s, value, true);
    }
    fn drag(&self, s: &mut WindowState, d: &mut Drag, tx: &mut Tx, knob: f32) {
        let Some(c) = self.control(s) else {
            self.clear(s);
            return;
        };
        let (lo, hi, base) = (
            c.min.unwrap_or(0),
            c.max.unwrap_or(100),
            c.value.unwrap_or_default(),
        );
        let range = f64::from(hi) - f64::from(lo);
        let travel = f64::from((d.w - knob).max(0.));
        if travel <= 0. || !d.x.is_finite() || !d.start_x.is_finite() {
            self.clear(s);
            return;
        }
        let logical = |x: f32| {
            if d.direction() == rune::Direction::Rtl {
                d.w - x
            } else {
                x
            }
        };
        let x = logical(d.x);
        let start = logical(d.start_x);
        let (previous, origin, grabbed) = if d.phase == Phase::Down {
            let center = knob * 0.5 + fraction(base, lo, hi) * travel as f32;
            (base, base, (start - center).abs() <= knob * 0.5 + 2.)
        } else {
            let Some(draft) = s
                .ribbon_ui
                .draft
                .as_ref()
                .filter(|drag| drag.matches(&self.o, &self.id))
            else {
                return;
            };
            (draft.value, draft.start, draft.grabbed)
        };
        let raw = if grabbed {
            f64::from(origin) + f64::from(x - start) * range / travel
        } else {
            f64::from(lo) + (f64::from(x - knob * 0.5) / travel).clamp(0., 1.) * range
        };
        let value = nearest(c, raw);
        match d.phase {
            Phase::Down | Phase::Move => {
                if d.phase == Phase::Down {
                    s.ribbon_ui.draft = Some(Draft {
                        owner: self.o.clone(),
                        id: self.id.clone(),
                        value,
                        start: origin,
                        grabbed,
                    });
                } else if let Some(draft) = s.ribbon_ui.draft.as_mut() {
                    draft.value = value;
                }
                if value != previous {
                    tx.instant();
                    self.publish(s, value, false);
                }
            }
            Phase::Up => {
                self.clear(s);
                if !d.cancelled() {
                    self.publish(s, value, true);
                }
            }
        }
    }
}

fn tooltip(el: El, c: &Control) -> El {
    if let Some(t) = c.tooltip.as_deref() {
        el.help(t)
    } else {
        el
    }
}

fn slider(p: &Paint<'_>, c: &Control, w: f32, h: f32, gate: Option<menu::Gate>) -> El {
    let (lo, hi, base) = (
        c.min.unwrap_or(0),
        c.max.unwrap_or(100),
        c.value.unwrap_or_default(),
    );
    let en = p.enabled && p.m.effectively_enabled(&c.id);
    let value =
        p.s.ribbon_ui
            .draft
            .as_ref()
            .filter(|d| d.matches(&p.o, &c.id))
            .map_or(base, |d| d.value);
    let t = p.palette;
    let zoom = if c.zoom_buttons {
        (h.min(22.)).min(w / 4.)
    } else {
        0.
    };
    let width = (w - 2. * zoom).max(1.);
    let knob = 12.0_f32.min(h).min(width);
    let mid = h * 0.5;
    let active = Color::srgb(t.focus);
    let x = (width - knob) * fraction(value, lo, hi);
    let v = el()
        .size(width, h)
        .focus_ring(2., 0., active)
        .child(
            el().absolute(knob * 0.5, mid - 1.5)
                .size((width - knob).max(0.), 3.)
                .radius(1.5)
                .fill(Color::srgb(t.track))
                .a11y_hidden(),
        )
        .child(
            el().absolute(knob * 0.5, mid - 1.5)
                .size(x, 3.)
                .radius(1.5)
                .fill(active)
                .a11y_hidden(),
        )
        .child(
            el().absolute(x, mid - knob * 0.5)
                .size(knob, knob)
                .radius(knob * 0.5)
                .border(1., active)
                .fill(Color::srgb(t.field))
                .a11y_hidden(),
        );
    let target = Target {
        o: p.o.clone(),
        id: c.id.clone(),
        gate,
    };
    let setter = target.clone();
    let mut track = Slider::new_f64(p.o.key("command", &c.id), value as f64)
        .range_f64(lo as f64..=hi as f64)
        .keyboard_step_f64(c.step.unwrap_or(1) as f64)
        .knob_size(knob)
        .label(title(c))
        .value_text(value.to_string())
        .disabled(!en)
        .content(v)
        .on_change_f64(move |s: &mut WindowState, v, done| {
            if done && v.is_finite() {
                if let Some(c) = setter.control(s) {
                    let v = nearest(c, v);
                    setter.clear(s);
                    setter.publish(s, v, true)
                }
            }
        })
        .build();
    if en {
        let drag = target.clone();
        let keyboard = target.clone();
        let cancel = target.clone();
        let k = p.o.key("command", &c.id);
        track = track
            .on_drag(move |s: &mut WindowState, d: &mut Drag, tx: &mut Tx| {
                if d.phase == Phase::Down {
                    tx.focus(k.clone(), false);
                }
                drag.drag(s, d, tx, knob)
            })
            .on_step(move |s: &mut WindowState, dir: i32, _: &mut Tx| keyboard.step(s, dir))
            .on_key_preview(move |s: &mut WindowState, ev: &KeyEvent, _: &mut Tx| {
                matches!(ev.key, Key::Escape) && cancel.clear(s)
            });
    } else {
        track = track.inert();
    }
    let unmount = target.clone();
    track = tooltip(track, c).on_unmount(move |s: &mut WindowState, _: &mut Tx| {
        unmount.clear(s);
    });
    if !en && p.enabled {
        track = track.opacity(0.55);
    }
    let mut row = el().size(w, h).child(track.absolute(zoom, 0.));
    if c.zoom_buttons {
        for (dir, caption, x) in [(-1, "−", 0.), (1, "+", w - zoom)] {
            let blocked = !en || (dir < 0 && value == lo) || (dir > 0 && value == hi);
            let name = format!(
                "{} {}",
                if dir < 0 { "Decrease" } else { "Increase" },
                title(c)
            );
            let mut b = el()
                .key(p.o.key(if dir < 0 { "decrease" } else { "increase" }, &c.id))
                .absolute(x, 0.)
                .size(zoom, h)
                .role("button")
                .label(&name)
                .focusable(!blocked)
                .disabled(blocked)
                .focus_ring(2., 0., active)
                .child(
                    text(caption)
                        .size(zoom, h)
                        .align(rune::Align::Center)
                        .align_y(rune::Align::Center)
                        .color(p.normal_ink)
                        .a11y_hidden(),
                );
            if !blocked {
                let t = target.clone();
                b = b
                    .cursor(Cursor::Pointer)
                    .press_on_return()
                    .hover_fill(Color::srgb(p.palette.hover))
                    .press_fill(Color::srgb(p.palette.press))
                    .on_press(move |s: &mut WindowState, _: &mut Tx| t.step(s, dir));
            } else {
                b = b.inert();
                // Use the exact same compositing layer for a clamped endpoint
                // and a disabled slider. An authored disabled ancestor owns
                // the dim for its subtree and must not be dimmed a second time.
                if p.enabled {
                    b = b.opacity(0.55);
                }
            }
            row = row.child(b);
        }
    }
    row
}

pub(super) fn element(p: &Paint<'_>, c: &Control, w: f32, h: f32, gate: Option<menu::Gate>) -> El {
    let t = p.palette;
    let en = p.enabled && p.m.effectively_enabled(&c.id);
    let key = p.o.key("command", &c.id);
    let mut e = match c.kind {
        Kind::Slider => slider(p, c, w, h, gate),
        Kind::Progress => {
            let (lo, hi) = (c.min.unwrap_or(0), c.max.unwrap_or(100));
            let actual = c.value.unwrap_or(lo);
            let bh = 7_f32.min(h);
            let mut bar = if c.indeterminate && !en {
                // Inactive status remains indeterminate to AT, but owns no loop.
                let band = (w - 8.).max(0.);
                el().size(band, bh)
                    .role("progressbar")
                    .busy(true)
                    .radius(bh / 2.)
                    .fill(Color::srgb(t.track))
                    .child(
                        el().absolute(band * 0.375, 0.)
                            .size(band * 0.25, bh)
                            .radius(bh / 2.)
                            .fill(Color::srgb(t.focus))
                            .a11y_hidden(),
                    )
            } else {
                Progress::new((!c.indeterminate).then(|| fraction(actual, lo, hi)))
                    .height(bh)
                    .color(Color::srgb(t.focus))
                    .track_color(Color::srgb(t.track))
                    .build(p.s.theme.kit())
            };
            bar = bar
                .key(key)
                .size((w - 8.).max(0.), bh)
                .label(title(c))
                .disabled(!en);
            if c.indeterminate {
                bar = bar.busy(true);
            } else {
                bar = bar
                    .range_value(actual as f64, lo as f64, hi as f64)
                    .a11y_value(actual.to_string());
            }
            if !en && p.enabled {
                bar = bar.opacity(0.55);
            }
            el().size(w, h)
                .child(tooltip(bar, c).absolute(4., (h - bh) * 0.5))
        }
        Kind::Label | Kind::Hyperlink => {
            let is_link = c.kind == Kind::Hyperlink;
            let name = title(c);
            let fg = if is_link {
                Color::srgb(t.focus)
            } else {
                p.normal_ink
            };
            let mut title_el = text(name)
                .key("caption")
                .font(rune::TextStyle::new(12., 400.))
                .truncate()
                .align_y(rune::Align::Center)
                .size((w - 8.).max(0.), h)
                .absolute(4., 0.)
                .color(fg)
                .a11y_hidden();
            if is_link {
                title_el = title_el.text_decoration(rune::TextDecoration::underline(0..name.len()));
            }
            let mut el = el()
                .key(key)
                .size(w, h)
                .role(if is_link { "link" } else { "label" })
                .label(name)
                .child(title_el)
                .disabled(!en);
            // Windows UI Automation computes Text.Name for an AccessKit Label
            // from its Value. Supply both strings on the one passive node;
            // the truncated painted child remains hidden from the accessibility tree.
            if !is_link {
                el = el.a11y_value(name);
            }
            if c.tooltip.is_some() {
                el = tooltip(el, c);
            } else {
                el = el.help_when_descendant_truncated("caption", name, None);
            }
            if !en {
                if p.enabled {
                    el = el.opacity(0.55);
                }
                el.inert()
            } else if is_link {
                let owner = p.o.clone();
                let id = c.id.clone();
                el.focusable(true)
                    .focus_ring(2., 0., Color::srgb(t.focus))
                    .cursor(Cursor::Pointer)
                    .press_on_return()
                    .hover_fill(Color::srgb(t.hover))
                    .press_fill(Color::srgb(t.press))
                    .on_press(move |s: &mut WindowState, _: &mut Tx| {
                        s.ribbon_ui.tips = None;
                        activate(s, &owner, &id, None);
                    })
            } else {
                el
            }
        }
        _ => unreachable!("not a Ribbon widget"),
    };
    if en
        && matches!(c.kind, Kind::Slider | Kind::Hyperlink)
        && p.tips.is_some_and(|mode| mode.scope == Scope::Commands)
    {
        if let Some(code) = p.badges.get(c.id.as_str()) {
            e = e.child(tip_badge(code, w, t));
        }
    }
    e
}
