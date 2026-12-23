// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Attach stable owner selection to the exact accessible bands produced by the
//! pinned Kit charts. Axes, data geometry, negative/zero scales, readouts and
//! label fitting are still rendered by LineChart/BarChart, not a surrogate.
use super::{Address, Seen, WindowState};
use crate::rich_controls::{ChartKind, ChartSpec, Input};
use rune::{el, Color, El, FocusGroupAxis, Key, KeyEvent, Tx};
use rune_kit_core::{BarChart, LineChart};

#[derive(Default)]
pub(super) struct Cursor {
    focus: Option<usize>,
    pointer: Option<usize>,
    prefer_keyboard: bool,
    position: Option<(f32, f32)>,
}
impl Cursor {
    fn active(&self) -> Option<usize> {
        if self.prefer_keyboard {
            self.focus.or(self.pointer)
        } else {
            self.pointer.or(self.focus)
        }
    }
}

fn cursor<'s>(a: &Address, s: &'s mut WindowState) -> Option<&'s mut Cursor> {
    if !a.current(s) {
        return None;
    }
    let slot = s
        .documents
        .charts
        .entry(a.name.to_string())
        .or_insert_with(|| Seen {
            scope: a.scope,
            rev: a.rev,
            seen: true,
            data: Cursor::default(),
        });
    if a.matches(slot) {
        Some(&mut slot.data)
    } else {
        None
    }
}

fn bind_bands(root: &mut El, a: &Address, c: &ChartSpec, en: bool, focus_ink: Color) {
    if root.key_ref() != Some("bands") {
        for child in &mut root.children {
            bind_bands(child, a, c, en, focus_ink)
        }
        return;
    }
    let mut group = std::mem::replace(root, el())
        .role("listbox")
        .label(&c.label);
    let focus_key = |i: usize| {
        format!(
            "{}-category-{}",
            a.key(),
            super::node_key(a.stamp, &c.categories[i].key)
        )
    };
    if en {
        group = group
            .focus_group()
            .focus_group_axis(FocusGroupAxis::Both)
            .focus_group_wrap(false);
        if let Some(i) = c
            .selected_key
            .as_deref()
            .and_then(|k| c.categories.iter().position(|v| v.key == k))
        {
            group = group.focus_group_active(focus_key(i));
        }
    }
    // 'bands' is the Kit's own hit layer, also for horizontal bars. Bounds
    // are not reconstructed from a guessed fixed axis/legend width.
    for (i, (band, cat)) in group
        .children
        .iter_mut()
        .zip(c.categories.iter())
        .enumerate()
    {
        let chosen = c.selected_key.as_deref() == Some(cat.key.as_str());
        let mut item = std::mem::replace(band, el())
            .key(focus_key(i))
            .role("option")
            .a11y_selected(chosen);
        if en {
            let install = a.clone();
            let att = a.clone();
            let mov = a.clone();
            let kbd = a.clone();
            let id = cat.key.clone();
            let key_id = id.clone();
            item = item
                .focusable(true)
                .focus_ring(2., 0., focus_ink)
                .cursor(rune::Cursor::Pointer)
                .on_focus_change(move |s: &mut WindowState, on, tx| {
                    let Some(c) = cursor(&att, s) else { return };
                    let old = c.active();
                    if on {
                        c.focus = Some(i);
                        c.prefer_keyboard = true
                    } else if c.focus == Some(i) {
                        c.focus = None
                    }
                    if old == c.active() {
                        tx.live_only()
                    }
                })
                .on_pointer_move_local(move |s: &mut WindowState, p, tx| {
                    let Some(c) = cursor(&mov, s) else { return };
                    let pt = (p.window_x, p.window_y);
                    if c.position == Some(pt) {
                        tx.live_only();
                        return;
                    }
                    let old = c.active();
                    c.position = Some(pt);
                    c.pointer = Some(i);
                    c.prefer_keyboard = false;
                    if old == c.active() {
                        tx.live_only()
                    }
                })
                .on_press(move |s: &mut WindowState, _: &mut Tx| {
                    install.submit(s, Input::ChartSelect { key: id.clone() });
                })
                .on_key_preview(move |s: &mut WindowState, ev: &KeyEvent, _: &mut Tx| {
                    if !ev.mods.ctrl
                        && !ev.mods.cmd
                        && !ev.mods.alt
                        && !ev.mods.logo
                        && (ev.key == Key::Enter || matches!(&ev.key,Key::Text(x) if x==" "))
                    {
                        kbd.submit(
                            s,
                            Input::ChartSelect {
                                key: key_id.clone(),
                            },
                        );
                        true
                    } else {
                        false
                    }
                });
        }
        *band = item;
    }
    *root = group;
}

pub(super) fn build(
    s: &WindowState,
    a: &Address,
    c: &ChartSpec,
    (w, h): (f32, f32),
    en: bool,
) -> El {
    let kit = s.theme.kit();
    let selected = c
        .selected_key
        .as_deref()
        .and_then(|key| c.categories.iter().position(|v| v.key == key));
    let active = s
        .documents
        .charts
        .get(a.name.as_ref())
        .filter(|slot| a.matches(slot))
        .and_then(|s| s.data.active())
        .or(selected);
    // Rebuilding an unrelated button must not clone every data series or remeasure its axes.
    // Rune scopes the memo to this host and mixes in the current environment.
    let memo_key = format!("{}-chart-content", a.key());
    rune::memo(
        memo_key,
        (
            a.scope,
            a.rev,
            a.stamp.control_scope,
            active,
            w.to_bits(),
            h.to_bits(),
            en,
            s.theme.palette().window,
        ),
        || {
            let key = format!("{}-chart", a.key());
            let for_exit = a.clone();
            let hover = move |s: &mut WindowState, i: Option<usize>| {
                if i.is_none() {
                    if let Some(c) = cursor(&for_exit, s) {
                        c.pointer = None;
                    }
                }
            };
            let plot_h = (h - kit.text_size(16.) * 2. - 12.).max(1.);
            let mut chart = match c.chart_kind {
                ChartKind::Line => {
                    let mut cc = LineChart::new(key)
                        .label(&c.label)
                        .labels(c.categories.iter().map(|c| c.label.as_str()))
                        .height(plot_h)
                        .hovered(active);
                    for s in c.series.iter() {
                        cc = if let Some(hex) = &s.color {
                            // The model accepts exactly #RRGGBB here.
                            cc.series_colored(&s.label, s.values.clone(), Color::srgb(rgb(hex)))
                        } else {
                            cc.series(&s.label, s.values.clone())
                        };
                    }
                    if en {
                        cc = cc.on_hover(hover)
                    }
                    cc.build(kit)
                }
                ChartKind::Bar => {
                    let mut cc = BarChart::new(key)
                        .label(&c.label)
                        .height(plot_h)
                        .hovered(active);
                    if let Some(series) = c.series.first() {
                        cc = cc.bars(
                            c.categories
                                .iter()
                                .zip(&series.values)
                                .map(|(c, &v)| (c.label.as_str(), v)),
                        );
                        if let Some(hex) = &series.color {
                            cc = cc.color(Color::srgb(rgb(hex)))
                        }
                    }
                    if c.horizontal {
                        cc = cc.horizontal()
                    }
                    if en {
                        cc = cc.on_hover(hover)
                    }
                    cc.build(kit)
                }
            };
            bind_bands(&mut chart, a, c, en, Color::srgb(s.theme.palette().focus));
            if c.horizontal {
                let body = el()
                    .key(format!("{}-bar-scroll", a.key()))
                    .size(w, h)
                    .scroll(rune::ScrollSpec::default())
                    .child(chart);
                super::super::view::scroll_chrome(body, Some("y"), kit, en)
            } else {
                chart.w(w)
            }
        },
    )
}

fn rgb(hex: &str) -> u32 {
    u32::from_str_radix(hex.trim_start_matches('#'), 16).unwrap_or_default()
}
