// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! The Menu supplies only placement, clipping and dismissal. Its content is a
//! visible-only grid of swatches/thumbnails or an Undo list, not menu-row proxies.
use super::*;
use rune::{Align, ScrollSpec, TextStyle};
use std::borrow::Cow;

fn caption(t: &str, size: f32, color: u32, w: f32, h: f32) -> El {
    text(t)
        .font(TextStyle::new(size, 400.))
        .color(Color::srgb(color))
        .align_y(Align::Center)
        .size(w.max(1.), h.max(1.))
        .inert()
        .a11y_hidden()
}
fn rgb(s: &str) -> Option<Color> {
    let s = s.strip_prefix('#')?;
    if s.len() != 6 {
        return None;
    }
    u32::from_str_radix(s, 16).ok().map(Color::srgb)
}
fn entry_art(e: &CollectionEntry, size: f32, t: &Palette) -> Option<El> {
    if let Some(icon) = e.icon.as_ref() {
        return icons::custom_symbol(icon, size, Color::srgb(t.icon));
    }
    if let Some(s) = e.image_mso.as_deref().and_then(icons::recognized_glyph) {
        return Some(icon(s, size).color(Color::srgb(t.icon)));
    }
    None
}
fn missing(s: &str) -> String {
    format!("Missing resource: {s}")
}
fn swatch(value: Option<&str>, w: f32, h: f32, t: &Palette) -> El {
    let mut tile = el()
        .size(w.max(1.), h.max(1.))
        .radius(2.)
        .border(1., Color::srgb(t.edge));
    if let Some(color) = value.and_then(rgb) {
        tile = tile.fill(color);
    }
    tile
}
static NO_PAINT: Icon = Icon {
    name: "ribbon-no-paint",
    view: 24.,
    body: r#"<path d="M3 21 21 3" fill="none" stroke="currentColor" stroke-width="2"/>"#,
};
fn no_swatch(w: f32, h: f32, t: &Palette) -> El {
    let n = w.min(h);
    swatch(None, w, h, t).child(
        icon(&NO_PAINT, n)
            .color(Color::srgb(t.error))
            .size(w, h)
            .center()
            .inert()
            .a11y_hidden(),
    )
}
fn current<'a>(c: &'a Control) -> Option<&'a CollectionEntry> {
    let v = c.collection.as_ref()?;
    v.selected_id
        .as_ref()
        .and_then(|id| v.entries.iter().find(|i| i.visible && &i.id == id))
}
fn active(a: &Address, s: &WindowState, ch: &Choice) -> bool {
    s.ribbon_ui
        .collections
        .trace
        .as_ref()
        .is_some_and(|t| t.addr.eq(a) && &t.choice == ch)
}
pub(super) fn row_key(a: &Address, n: usize) -> String {
    a.o.key("collection-row", &format!("{}:{}:{n}", a.id.len(), a.id))
}
#[allow(clippy::too_many_arguments)]
fn tile(
    s: &WindowState,
    c: &Control,
    a: &Address,
    ch: Choice,
    label: &str,
    ei: Option<usize>,
    w: f32,
    h: f32,
    allowed: bool,
    marked: bool,
    inline: bool,
) -> El {
    let t = s.theme.palette();
    let v = c.collection.as_ref().expect("collection invariant");
    let e = ei.and_then(|i| v.entries.get(i));
    let special = e.is_none();
    let selected = match &ch {
        Choice::Item(id) => v.selected_id.as_ref() == Some(id),
        Choice::Automatic => v.automatic,
        Choice::NoColor => v.no_color,
        _ => false,
    };
    let hot = active(a, s, &ch);
    let art_missing = e.and_then(|x| {
        x.resource_ref.as_deref().filter(|_| {
            x.icon.is_none()
                && x.image_mso
                    .as_deref()
                    .and_then(icons::recognized_glyph)
                    .is_none()
        })
    });
    let name = if label.is_empty() {
        e.map(|e| e.id.as_str()).unwrap_or("Choice")
    } else {
        label
    };
    let selected_bg = selected || marked;
    let mut out = el()
        .key(a.key(&ch))
        .size(w.max(1.), h.max(1.))
        .radius(3.)
        .role(if c.kind == Kind::UndoList {
            "option"
        } else {
            "gridcell"
        })
        .label(name)
        .focusable(allowed)
        .disabled(!allowed)
        .a11y_selected(if c.kind == Kind::UndoList {
            marked
        } else {
            selected
        })
        .focus_ring(2., 0., Color::srgb(t.focus))
        .fill(Color::srgb(if selected_bg {
            t.selected
        } else if hot {
            t.hover
        } else {
            t.panel
        }));
    let ink = if selected_bg { t.selected_ink } else { t.ink };
    let hue = e.and_then(|e| e.color.as_deref()).or_else(|| {
        if matches!(ch, Choice::Automatic) {
            v.automatic_color.as_deref()
        } else {
            None
        }
    });
    let authored_help = match &ch {
        Choice::Automatic => v.automatic_tooltip.as_deref(),
        Choice::NoColor => v.none_tooltip.as_deref(),
        Choice::Other => v.other_tooltip.as_deref(),
        _ => None,
    };
    // RGB describes the actual paint independently of the author's instruction
    // on hover. Only synthesize a Help string if the author provided none.
    let detail = hue
        .map(|color| format!("{name}: {color}"))
        .or_else(|| art_missing.map(missing));
    if let Some(description) = detail.as_deref() {
        out = out.description(description);
    }
    if let Some(help) = authored_help.or(detail.as_deref()) {
        out = out.help(help);
    }
    if c.kind == Kind::UndoList || special {
        let first = if hue.is_some() || matches!(ch, Choice::NoColor) {
            20.
        } else {
            0.
        };
        if matches!(ch, Choice::NoColor) {
            out = out.child(
                no_swatch(14., 14., t)
                    .absolute(5., (h - 14.) * 0.5)
                    .inert()
                    .a11y_hidden(),
            );
        }
        if let Some(hue) = hue {
            out = out.child(
                swatch(Some(hue), 14., 14., t)
                    .absolute(5., (h - 14.) * 0.5)
                    .inert()
                    .a11y_hidden(),
            );
        }
        out = out.child(caption(name, 12., ink, w - first - 12., h).absolute(5. + first, 0.));
    } else if c.kind == Kind::ColorPalette {
        out = out.child(
            swatch(hue, (w - 8.).max(1.), (h - 8.).max(1.), t)
                .absolute(4., 4.)
                .inert()
                .a11y_hidden(),
        );
    } else if let Some(e) = e {
        let has_caption = !inline && h >= 32.;
        let pic = (w - 8.)
            .min(h - if has_caption { 18. } else { 6. })
            .clamp(1., 64.);
        if let Some(art) = entry_art(e, pic, t) {
            out = out.child(art.absolute((w - pic) * 0.5, 2.).inert().a11y_hidden());
            if has_caption {
                out = out.child(
                    caption(name, 10.5, ink, w - 4., 15.)
                        .align(Align::Center)
                        .absolute(2., h - 16.),
                );
            } else {
                out = out.help(name);
            }
        } else if let Some(src) = art_missing {
            // A missing image is not interchangeable with a generic picture glyph.
            out = out.child(
                caption(&missing(src), 10., t.muted, w - 4., h)
                    .align(Align::Center)
                    .absolute(2., 0.),
            );
        } else {
            // An authored text-only gallery entry is real content, not a missing asset.
            out = out.child(
                caption(name, 11.5, ink, w - 4., h)
                    .align(Align::Center)
                    .absolute(2., 0.),
            );
        }
    }
    if matches!(ch, Choice::Automatic) && v.automatic_border {
        out = out.border(1., Color::srgb(t.edge));
    }
    if !allowed {
        return out.opacity(0.55);
    }
    let for_move = a.clone();
    let move_ch = ch.clone();
    let for_click = a.clone();
    out.cursor(Cursor::Pointer)
        .on_pointer_move_local(move |s: &mut WindowState, p, tx| {
            for_move.pointer_preview(s, &move_ch, (p.window_x, p.window_y), tx);
        })
        .on_press(move |s: &mut WindowState, tx: &mut Tx| {
            for_click.commit(s, &ch, tx);
        })
}
pub(in crate::gui::ribbon) fn panel(p: &Paint<'_>, c: &Control, g: &menu::Gate) -> El {
    let pop =
        p.s.ribbon_ui
            .popup
            .as_ref()
            .expect("panel only exists on open path");
    let a = Address {
        o: p.o.clone(),
        id: c.id.clone(),
        site: Site::Panel(g.clone(), pop.level_session.clone()),
    };
    // A pointer-open submenu may retain focus on its parent MenuItem. Its own
    // surface must still own the first Escape; Rune's modal fallback otherwise
    // closes the enclosing menu. Never register this on the wide/root chooser.
    let with_back = |el: El| {
        if pop.path.last() == Some(&c.id) {
            let addr = a.clone();
            el.on_escape(move |s: &mut WindowState, tx: &mut Tx| {
                addr.nested_escape(s, tx);
            })
        } else {
            el
        }
    };
    let window = (p.window_width, p.window_height);
    let requested =
        p.s.ribbon_ui
            .collections
            .requested
            .as_ref()
            .filter(|(b, _)| b.eq(&a))
            .map(|(_, v)| *v);
    let plan = {
        let mut cache = p.s.ribbon_ui.collections.sheet.borrow_mut();
        if let Some(sheet) = cache.as_ref().filter(|b| {
            b.addr.eq(&a) && b.width == window.0 && b.height == window.1 && b.requested == requested
        }) {
            sheet.plan.clone()
        } else {
            let plan = Rc::new(Plan::new(c, window, requested));
            *cache = Some(Sheet {
                addr: a.clone(),
                plan: plan.clone(),
                width: window.0,
                height: window.1,
                requested,
            });
            plan
        }
    };
    let t = p.palette;
    let v = c.collection.as_ref().expect("collection invariant");
    if plan.rows.is_empty() {
        let detail = v
            .resource_ref
            .as_deref()
            .map(missing)
            .unwrap_or_else(|| "No items".into());
        return with_back(
            text(&detail)
                .key(a.o.key("collection-status", &a.id))
                .font(TextStyle::new(12., 400.))
                .role("label")
                .a11y_value(&detail)
                .color(Color::srgb(t.muted))
                .size(plan.width, 27.),
        );
    }
    let h = if requested.is_some() {
        plan.viewport
    } else {
        plan.viewport.min(plan.content_height())
    };
    let overflow = plan.content_height() > h + 0.1;
    let extra = if overflow {
        rune_kit_core::ScrollBarStyle::windows(p.s.theme.kit()).strip()
    } else {
        0.
    };
    let view_w = (plan.width - extra).max(1.);
    let rk = a.clone();
    let build = a.clone();
    let rows = plan.clone();
    let ctl = p.m.controls[&c.id].clone();
    // Name the virtual row, not just its not-yet-mounted tile. Rune resolves the
    // selected logical key to an offset before realizing the destination window.
    let key_row =
        p.s.ribbon_ui
            .collections
            .trace
            .as_ref()
            .filter(|v| v.keyboard && v.addr.eq(&a))
            .and_then(|v| plan.cells.iter().find(|c| c.choice == v.choice))
            .map(|c| c.row);
    let selected_row = key_row.map(|n| row_key(&a, n));
    // The cutoff is common to the visible Undo rows. Do not rescan the entire
    // history from every row's render callback.
    let hot_index = if ctl.kind == Kind::UndoList {
        p.s.ribbon_ui
            .collections
            .trace
            .as_ref()
            .filter(|v| v.addr.eq(&a))
            .and_then(|tr| {
                plan.cells
                    .iter()
                    .find(|cell| cell.choice == tr.choice)
                    .and_then(|cell| cell.index)
            })
    } else {
        None
    };
    let children = rune::col()
        .key(a.o.key("collection-rows", &a.id))
        .w(view_w)
        .growth(rune::GrowthSpec::default())
        .reveal_selected(true)
        .virtual_selected_row(selected_row.as_deref())
        .virtual_overscan(0.8, 0.3)
        .virtual_rows(
            plan.rows.len(),
            plan.height,
            move |_: &WindowState, i| Cow::Owned(row_key(&rk, i)),
            move |s: &WindowState, i| {
                let slot = &rows.rows[i];
                let y = if slot.heading.is_some() { 17. } else { 0. };
                let t = s.theme.palette();
                let mut r = el()
                    .key(row_key(&build, i))
                    .role("row")
                    .focus_selected(key_row == Some(i))
                    .size(view_w, rows.height + y);
                if let Some(label) = &slot.heading {
                    r = r.child(
                        text(label.as_str())
                            .absolute(3., 0.)
                            .size(view_w - 4., 17.)
                            .font(TextStyle::new(11., 600.))
                            .color(Color::srgb(t.muted))
                            .inert(),
                    );
                }
                for &j in &slot.cells {
                    let b = &rows.cells[j];
                    let w = if b.index.is_none() {
                        view_w
                    } else {
                        view_w / rows.columns as f32
                    };
                    let marked = b.index.zip(hot_index).is_some_and(|(x, b)| x <= b);
                    r = r.child(
                        tile(
                            s,
                            &ctl,
                            &build,
                            b.choice.clone(),
                            &b.label,
                            b.index,
                            w,
                            rows.height,
                            b.enabled,
                            marked,
                            false,
                        )
                        .absolute(w * b.col as f32, y),
                    );
                }
                r
            },
        );
    let rk = a.o.key("collection-view", &a.id);
    let mut viewport = rune::col()
        .key(&rk)
        .size(plan.width, h)
        .role(if c.kind == Kind::UndoList {
            "listbox"
        } else {
            "grid"
        })
        .label(title(c))
        .focusable(true)
        .focus_ring(1., 0., Color::srgb(t.focus))
        .scroll(ScrollSpec {
            stick_bottom: false,
        })
        .child(children);
    let keyboard_gate = g.clone();
    viewport = viewport.chain_on_key_preview(move |s: &mut WindowState, ev, tx| {
        navigation(s, &keyboard_gate, ev, tx)
    });
    let leave = a.clone();
    viewport = viewport.on_hover_change(move |s: &mut WindowState, on, _| {
        if !on {
            release_pointer(s, &leave);
        }
    });
    if overflow {
        viewport = super::super::super::view::scroll_chrome(viewport, None, p.s.theme.kit(), true);
    }
    let mut out = rune::col().w(plan.width).child(viewport);
    if c.kind == Kind::UndoList {
        let count =
            p.s.ribbon_ui
                .collections
                .trace
                .as_ref()
                .filter(|v| v.addr.eq(&a))
                .and_then(|tr| match &tr.choice {
                    Choice::Item(id) => v.entries.iter().position(|x| &x.id == id).map(|i| i + 1),
                    _ => None,
                })
                .unwrap_or(0);
        let info = match count {
            0 => "Select actions to undo".to_string(),
            1 => "Undo 1 action".into(),
            n => format!("Undo {n} actions"),
        };
        out = out.child(
            text(&info)
                .key(a.o.key("undo-summary", &a.id))
                .role("label")
                .a11y_value(&info)
                .size(plan.width, 20.)
                .font(TextStyle::new(11., 500.))
                .color(Color::srgb(t.muted)),
        );
    }
    if v.menu_resize != "none" {
        let both = v.menu_resize == "both";
        let target = a.clone();
        let size = (plan.width, h);
        let grip = el()
            .key(a.o.key("collection-resize", &a.id))
            .size(plan.width, 16.)
            .role("separator")
            .label(if both {
                "Resize palette width and height"
            } else {
                "Resize palette height"
            })
            .focusable(true)
            .focus_ring(1., 0., Color::srgb(t.focus))
            .cursor(if both {
                Cursor::ResizeNwse
            } else {
                Cursor::ResizeNs
            })
            .child(
                el().absolute((plan.width - 30.).max(0.) * 0.5, 7.)
                    .size(30f32.min(plan.width), 2.)
                    .fill(Color::srgb(t.edge))
                    .inert()
                    .a11y_hidden(),
            )
            .on_drag(move |s: &mut WindowState, d: &mut rune::Drag, _| {
                if d.phase == rune::Phase::Down {
                    d.data_xy = [size.0, size.1];
                } else {
                    set_size(s, &target, (d.data_xy[0] + d.dx, d.data_xy[1] + d.dy));
                }
            });
        out = out.child(grip);
    }
    with_back(out)
}

fn appearance(p: &Paint<'_>, c: &Control, w: f32, h: f32, large: bool, arrow: f32) -> El {
    let t = p.palette;
    let v = c.collection.as_ref().unwrap();
    let pts = if large { 30. } else { 15. };
    let value = current(c);
    let art = match c.kind {
        Kind::ColorPalette if v.no_color => Some(no_swatch(pts, pts, t)),
        Kind::ColorPalette => Some(swatch(
            if v.automatic {
                v.automatic_color.as_deref()
            } else {
                v.color
                    .as_deref()
                    .or_else(|| value.and_then(|e| e.color.as_deref()))
            },
            pts,
            pts,
            t,
        )),
        Kind::UndoList => {
            icons::recognized_glyph("Undo").map(|g| icon(g, pts).color(Color::srgb(t.icon)))
        }
        _ => value.and_then(|e| entry_art(e, pts, t)),
    };
    let has = art.is_some();
    let mut b = el().size(w, h).inert().a11y_hidden();
    if let Some(art) = art {
        b = b.child(
            art.absolute(
                if large { (w - pts) * 0.5 } else { 3. },
                if large { 2. } else { (h - pts) * 0.5 },
            )
            .inert()
            .a11y_hidden(),
        );
    }
    let x = if !large && has { pts + 6. } else { 4. };
    let (y, hh) = if large && has {
        (pts + 3., h - pts - 3.)
    } else {
        (0., h)
    };
    b.child(caption(title(c), 12., t.ink, (w - x - arrow - 3.).max(1.), hh).absolute(x, y))
}
fn face_button(key: String, name: &str, w: f32, h: f32, can: bool, t: &Palette) -> El {
    el().key(key)
        .size(w, h)
        .radius(2.)
        .focusable(can)
        .disabled(!can)
        .role("button")
        .label(name)
        .focus_ring(2., 0., Color::srgb(t.focus))
        .hover_fill(Color::srgb(t.hover))
        .cursor(if can {
            Cursor::Pointer
        } else {
            Cursor::Default
        })
}
pub(in crate::gui::ribbon) fn trigger(
    p: &Paint<'_>,
    c: &Control,
    w: f32,
    h: f32,
    face: Face,
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    let t = p.palette;
    let v = c.collection.as_ref().expect("collection invariant");
    let can = enabled && presentable(p.m, c);
    let inline =
        matches!(c.kind, Kind::ColorPalette | Kind::Gallery) && v.inline && w >= 112. && h >= 32.;
    let split = v.default_command;
    let large = face == Face::Large && h >= 42.;
    let tw = if inline || split { w.min(22.) } else { w };
    let pw = if !split {
        0.
    } else if inline {
        (w * 0.32).clamp(34., 68.).min(w - tw)
    } else {
        (w - tw).max(0.)
    };
    let value = current(c);
    let arrow_name = if split {
        format!("Options for {}", title(c))
    } else {
        title(c).to_string()
    };
    let mut button = face_button(p.o.key("command", &c.id), &arrow_name, tw, h, can, t);
    if !can {
        button = button.inert().opacity(0.55);
    }
    if c.kind == Kind::ColorPalette && !v.simple_look {
        button = button.border(1., Color::srgb(t.edge));
    }
    if let Some(tip) = c.tooltip.as_ref() {
        button = button.help(tip);
    } else if let Some(s) = v.resource_ref.as_deref().filter(|_| v.entries.is_empty()) {
        button = button.help(missing(s));
    }
    if let Some(cur) = value {
        button = button.description(&cur.label);
    }
    if !split && !inline {
        button = button.child(appearance(p, c, w, h, large, 16.));
    }
    button = button.child(
        icon(&rune_kit_core::glyphs::CHEVRON_DOWN, 12.)
            .color(Color::srgb(t.icon))
            .size(12., 12.)
            .absolute((tw - 16.).max(0.), (h - 12.) * 0.5)
            .inert()
            .a11y_hidden(),
    );
    if let Some(code) = p
        .badges
        .get(c.id.as_str())
        .filter(|_| p.tips.is_some_and(|s| s.scope == Scope::Commands))
    {
        button = button.child(tip_badge(code, tw, t).inert().a11y_hidden());
    }
    let trigger = menu::trigger(p, c, button, tw, h, enabled, layers);
    if !inline && !split {
        return trigger;
    }
    let id = p.o.key("inline", &c.id);
    let token =
        p.s.ribbon_ui
            .collections
            .inline
            .borrow_mut()
            .entry(id.clone())
            .or_insert_with(|| (p.o.clone(), Rc::new(())))
            .1
            .clone();
    let a = Address {
        o: p.o.clone(),
        id: c.id.clone(),
        site: Site::Inline(token.clone()),
    };
    let mut root = el()
        .key(&id)
        .size(w, h)
        .role("group")
        .label(title(c))
        .child(trigger.absolute(w - tw, 0.));
    if split {
        let ok = enabled && p.m.can_choose(&c.id, &Choice::ApplyCurrent);
        let label = if c.kind == Kind::UndoList {
            format!("Undo latest: {}", title(c))
        } else {
            format!("Apply current: {}", title(c))
        };
        let mut b = face_button(p.o.key("collection-apply", &c.id), &label, pw, h, ok, t)
            .child(appearance(p, c, pw, h, large, 0.))
            .border_sides([0., 1., 0., 0.], Color::srgb(t.edge));
        if ok {
            let ap = a.clone();
            let open = a.clone();
            b = b
                .on_press(move |s: &mut WindowState, tx: &mut Tx| {
                    ap.commit(s, &Choice::ApplyCurrent, tx);
                })
                .on_key_preview(move |s: &mut WindowState, e: &KeyEvent, tx: &mut Tx| {
                    if e.mods.ctrl || e.mods.cmd || e.mods.logo || !open.scoped(s) {
                        return false;
                    }
                    if e.key == Key::Down {
                        toggle_menu(s, &open.o, &open.id);
                        true
                    } else if e.key == Key::Right {
                        tx.focus(open.o.key("command", &open.id), true);
                        true
                    } else {
                        false
                    }
                });
        } else {
            b = b.opacity(0.55);
        }
        root = root.child(b.absolute(0., 0.));
    }
    if inline {
        let area = (w - tw - pw - 2.).max(1.);
        let shown = (area
            / if c.kind == Kind::ColorPalette {
                24.
            } else {
                38.
            })
        .floor()
        .clamp(1., 5.) as usize;
        let mut items: Vec<_> = v
            .entries
            .iter()
            .enumerate()
            .filter(|(_, e)| e.visible)
            .take(shown)
            .map(|(i, e)| {
                (
                    Choice::Item(e.id.clone()),
                    e.label.clone(),
                    Some(i),
                    e.enabled,
                )
            })
            .collect();
        if let Some(n) = v.automatic_label.as_ref().filter(|_| items.len() < shown) {
            let q = (Choice::Automatic, n.clone(), None, true);
            if v.automatic_top {
                items.insert(0, q)
            } else {
                items.push(q)
            }
        }
        if let Some(n) = v.none_label.as_ref().filter(|_| items.len() < shown) {
            items.push((Choice::NoColor, n.clone(), None, true));
        }
        if items.is_empty() {
            let msg = v
                .resource_ref
                .as_deref()
                .map(missing)
                .unwrap_or_else(|| "No items".into());
            root = root.child(
                text(&msg)
                    .key(p.o.key("inline-status", &c.id))
                    .role("label")
                    .a11y_value(&msg)
                    .absolute(pw, 0.)
                    .size(area, h)
                    .font(TextStyle::new(11., 400.))
                    .align_y(Align::Center)
                    .color(Color::srgb(t.muted)),
            );
        } else {
            let cw = area / items.len() as f32;
            let mut line = el().size(area, h).role("row");
            for (pos, (choice, label, i, en)) in items.into_iter().enumerate() {
                line = line.child(
                    tile(
                        p.s,
                        c,
                        &a,
                        choice,
                        &label,
                        i,
                        cw,
                        h - 2.,
                        enabled && en,
                        false,
                        true,
                    )
                    .absolute(pos as f32 * cw, 1.),
                );
            }
            root = root.child(
                el().absolute(pw, 0.)
                    .size(area, h)
                    .role("grid")
                    .label(title(c))
                    .child(line),
            );
        }
    }
    let on_exit = a.clone();
    root.on_hover_change(move |s: &mut WindowState, on, _| {
        if !on {
            release_pointer(s, &on_exit);
        }
    })
    .on_unmount(move |s: &mut WindowState, _| {
        release_pointer(s, &a);
        let mut active = s.ribbon_ui.collections.inline.borrow_mut();
        if active.get(&id).is_some_and(|(_, v)| Rc::ptr_eq(v, &token)) {
            active.remove(&id);
        }
    })
}
