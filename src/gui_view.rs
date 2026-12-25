// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Generic FMX-to-Rune view. Control IDs are bindings, never special cases.
use super::{
    geometry::{Placed, Rect},
    ViewStamp, WindowState,
};
use crate::{ListItemNode, UiNode};
use rune::{
    edit_access_opt, el, text, text_input, Align, Color, Cursor, Cx, El, Key, KeyEvent, ScrollSpec,
    TextStyle, Tx,
};
use rune_kit_core::{Kit, ScrollBar, ScrollBarStyle};
use std::fmt::Write as _;
use std::rc::Rc;


fn encode_key(target: &mut String, s: &str) {
    // Rune's explicit focus/scroll API also treats slash as a key-path separator.
    // Delphi fallback paths (and author-chosen item keys) can contain slash.
    for b in s.bytes() {
        let _ = write!(target, "{b:02x}");
    }
}

pub(super) fn node_key(stamp: ViewStamp, name: &str) -> String {
    let mut key = format!("node-{}-", stamp.epoch);
    encode_key(&mut key, name);
    key
}

fn item_key(stamp: ViewStamp, list: &str, item: &str) -> String {
    let mut key = format!("item-{}-", stamp.epoch);
    encode_key(&mut key, list);
    key.push('-');
    encode_key(&mut key, item);
    key
}

fn caption(s: &str, font_size: f32, ink: Color, width: f32) -> El {
    text(s.to_owned())
        .font(TextStyle::new(font_size, 400.0))
        .color(ink)
        .w(width.max(0.0))
        .truncate()
}

fn axis_scroll(el: El, axis: Option<&str>) -> El {
    match axis {
        Some("x") => el.scroll_x().scroll_x_wheel(true),
        Some("xy" | "both") => el.scroll_xy(),
        _ => el.scroll(ScrollSpec::default()),
    }
}

// The raw Rune scroll viewport provides scrolling, but not visible chrome.
// Mount a real Kit thumb/track only for an overflowing axis. Inside placement
// preserves FMX-authored viewport bounds, scroll keys and offset observers.
pub(super) fn scroll_chrome(viewport: El, axis: Option<&str>, kit: &Kit, enabled: bool) -> El {
    let style = ScrollBarStyle::windows(kit).inside().always_visible();
    let composite = match axis {
        Some("x") => viewport.scroll_bar_styled(style.horizontal()),
        Some("xy" | "both") => viewport.scroll_bars_xy_styled(style, style.horizontal()),
        _ => viewport.scroll_bar_styled(style),
    };
    // The Kit thumb and track live outside the viewport. Inert the complete
    // visual tree; accessibility-only disabled() does not block wheel nor drag.
    if enabled { composite } else { composite.disabled(true).inert() }
}

fn track_scroll(element: El, stamp: ViewStamp, name: String) -> El {
    element.on_scroll_offset_state(move |state: &mut WindowState, at, tx| {
        state.observe_scroll(stamp.epoch, &name, at.offset);
        // Remembering an offset must not rebuild the control tree during smooth scrolling.
        tx.live_only();
    })
}

fn base_rect(
    state: &WindowState,
    node: &UiNode,
    rect: Rect,
    key: String,
    inherited: bool,
) -> (El, f32, Color) {
    let (w, h) = rect.size();
    let t = state.theme.palette();
    let kind = node.kind.as_str();
    let radius = node
        .radius
        .unwrap_or(if matches!(kind, "button" | "edit" | "list") {
            6.0
        } else {
            0.0
        })
        .clamp(0.0, w.min(h) * 0.5);
    let fill = t.frame_fill(kind, node.fill.as_deref());
    let ink = t.authored(node.text_color.as_deref(), Color::srgb(if kind == "button" && node.fill.is_none() { t.button_ink } else { t.ink }));
    // The disabled ancestor dims this entire subtree once.
    let opacity = node.opacity.unwrap_or(1.0)
        * if inherited && !node.enabled {
            0.55
        } else {
            1.0
        };
    let frame = el()
        .key(key)
        .absolute(rect.x, rect.y)
        .size(w, h)
        .fill(fill)
        .radius(radius)
        .opacity(
            opacity * crate::animation::opacity_factor(node, crate::animation::baseline(node)),
        );
    let frame = if let Some(binding) = state.animations.get(&node.name) {
        binding.bind(frame)
    } else if node
        .event_graphics
        .as_ref()
        .is_some_and(|o| o.motion.is_some())
    {
        let [dx, dy] = crate::event_graphics::destination(node, 0., 0.);
        frame
            .offset(dx, dy)
            .offset_motion(rune::tok::motion::SNAPPY)
    } else {
        frame
    };
    (frame, radius, ink)
}

fn edit_ui(state: &WindowState, node: &UiNode, enabled: bool, radius: f32, ink: Color) -> El {
    let t = state.theme.palette();
    let Some(field) = state.fields.get(&node.name) else {
        return el();
    };
    let error = node.owner_editor.as_ref().and_then(|o|o.field().error.as_deref()).or_else(||node.edit_state().and_then(|x| x.error.as_deref()));
    let name = node.name.clone();
    let placeholder = node.placeholder.as_deref().unwrap_or("");
    let accessible_name = if placeholder.is_empty() {
        node.name.clone()
    } else {
        placeholder.to_owned()
    };
    let mut input = text_input(
        &field.editor,
        crate::fonts::style(node,node.font_size.unwrap_or(15.0)),
    )
    .key(if field.owner.is_some(){format!("{}-owned-editor",node_key(state.snapshot.stamp,&name))}else{"field".to_owned()})
    .single_line()
    .w_full()
    .h_full()
    .px(10.0)
    .align_y(Align::Center)
    .radius(radius)
    .fill(Color::srgba(0))
    .color(ink)
    .caret(Color::srgb(t.ink), Color::srgb(t.selected))
    .placeholder(placeholder.to_owned(), Color::srgb(t.muted))
    .label(accessible_name)
    .border(
        1.0,
        Color::srgb(if error.is_some() { t.error } else { t.edge }),
    )
    .focus_ring(2.0, 0.0, Color::srgb(t.focus))
    .invalid(error.is_some())
    .disabled(!enabled||field.owner.as_ref().is_some_and(|o|o.retired))
    .read_only(!enabled || node.read_only||field.owner_pending.is_some()||field.owner.as_ref().is_some_and(|o|o.retired))
    .focusable(enabled&&!field.owner.as_ref().is_some_and(|o|o.retired));
    if node.max_length > 0 {
        input = input.input_budget(rune::InputBudget::utf16_user(node.max_length as usize));
    }
    if let Some(error) = error {
        input = input.description(error.to_owned()).help(error.to_owned());
    }
    if let Some(owner)=field.owner.clone(){
        let model_id=field.editor.model_id();
        // Source-owned draft is handled only by actual V2 text ingress.
        // No mutable Rune edit lens exposed to legacy routing, A11y text,
        // IME, drag/drop, Undo or generated actions in this first profile.
        // Runtime still owns actual semantic focus and paints actual input
        // text/selection. The focus observer only mirrors genuine focus state
        // and monotonically retires the exact prior source presentation.
        if owner.retired{input=input.description("Owner source view retired; reload from source".to_owned());}
        else if field.owner_pending.is_some(){input=input.description("Waiting for owner source".to_owned());}
        input=input.drag_selection(false).accepts_text_drop(false)
            .on_focus_change(move |s:&mut WindowState,focused,_|{
                super::source_input::owner_editor_focus(s,&name,&owner,model_id,focused);
            });
    }else if enabled{
        input = input.on_edit_opt(edit_access_opt(move |s: &mut WindowState| {
            s.fields.get_mut(&name).filter(|f|f.owner.is_none()).map(|field| &mut field.editor)
        }));
    }
    input
}

#[derive(Clone)]
struct TargetRow {
    index: usize,
    key: String,
    rune_key: String,
}

struct ListNavigation {
    stamp: ViewStamp,
    name: String,
    horizontal: bool,
    rows: Vec<TargetRow>,
}

impl ListNavigation {
    fn move_focus(
        &self,
        state: &mut WindowState,
        at: usize,
        event: &KeyEvent,
        tx: &mut Tx,
    ) -> bool {
        if event.mods.cmd || event.mods.alt || event.mods.shift {
            return false;
        }
        let target = match (self.horizontal, &event.key) {
            (false, Key::Up) | (true, Key::Left) => {
                at.checked_sub(1).and_then(|i| self.rows.get(i))
            }
            (false, Key::Down) | (true, Key::Right) => self.rows.get(at + 1),
            (_, Key::Home) => self.rows.first(),
            (_, Key::End) => self.rows.last(),
            _ => return false,
        };
        if let Some(target) = target {
            if state.select(self.stamp, &self.name, target.index, &target.key) {
                tx.focus(target.rune_key.clone(), true);
                tx.scroll_into_view(target.rune_key.clone());
            }
        }
        true
    }
}

fn list_row(
    t: &'static crate::theme::Palette,
    node: &UiNode,
    item: &ListItemNode,
    i: usize,
    stamp: ViewStamp,
    size: (f32, f32),
) -> El {
    let (w, h) = size;
    let selected =
        item.selected || node.selected_index.and_then(|ix| usize::try_from(ix).ok()) == Some(i);
    let fill = if selected {
        t.selected_row
    } else if i.is_multiple_of(2) {
        t.row
    } else {
        t.row_alt
    };
    let ink = t.authored(node.text_color.as_deref(), Color::srgb(if selected {t.selected_ink}else{t.ink}));
    let font = node.font_size.unwrap_or(15.0);
    let mut row = el()
        .key(item_key(stamp, &node.name, &item.key))
        .size(w, h)
        .min_w(w)
        .min_h(h)
        .fill(Color::srgb(fill))
        .clip_rounded(0.0)
        .opacity(if item.enabled { 1.0 } else { 0.48 })
        .role("option")
        .label(item.text.clone())
        .checked(selected);
    let has_detail = !item.detail.is_empty() && h >= (font + 14.0);
    let primary = caption(&item.text, font, ink, w - 20.0);
    if has_detail {
        row = row
            .child(primary.absolute(10.0, (h - font - 17.0).max(0.0) * 0.45))
            .child(
                caption(&item.detail, 11.0, Color::srgb(if selected && item.enabled { t.selected_detail } else { t.muted }), w - 20.0)
                    .absolute(10.0, (h * 0.52).min(h - 11.0)),
            )
            .description(item.detail.clone());
    } else {
        row = row.child(primary.absolute(10.0, ((h - font * 1.15) * 0.5).max(0.0)));
    }
    row
}

fn list_ui(
    t: &'static crate::theme::Palette,
    frame: El,
    node: &UiNode,
    stamp: ViewStamp,
    enabled: bool,
    radius: f32,
    size: (f32, f32),
) -> El {
    let horizontal = node.axis.as_deref() == Some("x");
    let step = node
        .item_height
        .filter(|v| *v > 0.0)
        .unwrap_or(if horizontal { 132.0 } else { 36.0 });
    let row_size = if horizontal {
        (step, size.1)
    } else {
        (size.0, step)
    };
    // The scroll surface measures its immediate child. A shrinkable row/column
    // of fixed-size items can otherwise report only the viewport and hide the
    // remaining rows from both wheel input and keyboard scroll_into_view.
    let extent = step * node.items.len() as f32;
    let mut contents = if horizontal {
        rune::row().w(extent).min_w(extent)
    } else {
        rune::col().h(extent).min_h(extent)
    };
    let targets: Vec<_> = if enabled {
        node.items
            .iter()
            .enumerate()
            .filter(|(_, r)| r.enabled)
            .map(|(index, row)| TargetRow {
                index,
                key: row.key.clone(),
                rune_key: item_key(stamp, &node.name, &row.key),
            })
            .collect()
    } else {
        Vec::new()
    };
    let navigation = Rc::new(ListNavigation {
        stamp,
        name: node.name.clone(),
        horizontal,
        rows: targets,
    });
    let mut focus_ix = 0usize;
    for (i, item) in node.items.iter().enumerate() {
        let mut row = list_row(t, node, item, i, stamp, row_size);
        let active = enabled && item.enabled;
        row = row.disabled(!active).focusable(active);
        if active {
            let key = item.key.clone();
            let id = node.name.clone();
            let navig = navigation.clone();
            let at = focus_ix;
            focus_ix += 1;
            row = row
                .cursor(Cursor::Pointer)
                .focus_ring(2.0, 0.0, Color::srgb(t.focus))
                .hover_fill(Color::srgb(t.hover))
                .press_fill(Color::srgb(t.press))
                .on_press(move |s: &mut WindowState| {
                    s.select(stamp, &id, i, &key);
                })
                .on_key(move |s: &mut WindowState, event: &KeyEvent, tx: &mut Tx| {
                    navig.move_focus(s, at, event, tx)
                });
        }
        contents = contents.child(row);
    }
    track_scroll(
        axis_scroll(frame, node.axis.as_deref()),
        stamp,
        node.name.clone(),
    )
    .role("listbox")
    .label(node.name.clone())
    .disabled(!enabled)
    .clip_rounded(radius)
    .child(contents)
}

/// Native scrolling owns pointer, wheel and keyboard movement. The document's
/// only mounted paint is a viewport-sized canvas and its visible row captions.
#[cfg(feature = "render-stress")]
fn stress_scroll(
    state: &WindowState,
    stress: &super::stress::Stress,
    out: El,
    rect: Rect,
    radius: f32,
    scale: f32,
    enabled: bool,
) -> El {
    use crate::stress_fixture::{COLORS, ROW_HEIGHT, SCROLL};
    let epoch = state.snapshot.stamp.epoch;
    let offset = state
        .viewport_offsets
        .get(SCROLL)
        .copied()
        .unwrap_or_default()[1];
    let grid = stress.grid();
    // Reserve the same 17-DIP gutter as the FMX benchmark while leaving
    // the native viewport/hit target and actual scrollbar behavior intact.
    let paint_w = (rect.w - 17.0).max(0.0);
    let v = grid.viewport(offset, paint_w, rect.h, scale);
    stress.trace_viewport(v);
    stress.trace_geometry(paint_w, rect.h, scale, v.stripes);
    let margin = 6.0;
    let pitch = (paint_w - 2.0 * margin).max(0.0) / v.stripes as f32;
    let pixel = 1.0 / scale.max(1.0);
    let gap = if v.stripes as usize == grid.cols() {
        (pitch - pixel).max(0.0).min(1.8)
    } else {
        0.0
    };
    let palette = COLORS.map(|(_, rgb)| Color::srgb(rgb));
    let phase = stress.phase();
    let mut shape = rune::Shape::new();
    let mut labels = el().size(paint_w, rect.h);
    for row in v.first..v.end {
        let y = v.local_origin + (row - v.first) as f32 * ROW_HEIGHT as f32;
        for slot in 0..v.stripes {
            let color = palette[((u64::from(row)
                + grid.rendered_col(slot, v.stripes) as u64
                + phase as u64)
                % palette.len() as u64) as usize];
            let width = pitch - gap;
            shape = shape.rounded_rect(
                [margin + slot as f32 * pitch, y, width, 15.0],
                (width * 0.5).min(3.0),
                color,
            );
        }
        labels = labels.child(
            caption(
                &format!("Row {row:03} / Rune retained surface"),
                15.0,
                Color::srgb(state.theme.palette().ink),
                paint_w - 18.0,
            )
            .absolute(12.0, y),
        );
    }
    let viewport = el()
        .absolute(0.0, v.physical_offset)
        .size(rect.w, rect.h)
        .child(rune::canvas(shape).absolute(0.0, 0.0).size(rect.w, rect.h))
        .child(labels.absolute(0.0, 0.0));
    let body = el()
        .size(rect.w, v.extent)
        .min_w(rect.w)
        .min_h(v.extent)
        .child(viewport);
    let viewport = out.scroll(ScrollSpec::default())
        .clip_rounded(radius)
        .on_scroll_offset_state(move |state: &mut WindowState, at, tx| {
            let old = state
                .viewport_offsets
                .get(SCROLL)
                .copied()
                .unwrap_or_default();
            state.observe_scroll(epoch, SCROLL, at.offset);
            if old == at.offset {
                tx.live_only();
            }
        })
        .child(body);
    scroll_chrome(viewport, Some("y"), state.theme.kit(), enabled)
}

pub(super) fn control(
    state: &WindowState,
    placed: Placed<'_>,
    inherited: bool,
    layers: &mut Vec<El>,
) -> Option<El> {
    let t = state.theme.palette();
    let node = placed.model;
    let rect = placed.rect;
    if !node.visible || rect.w <= 0.0 || rect.h <= 0.0 {
        return None;
    }
    let kind = node.kind.as_str();
    let stamp = state.snapshot.stamp;
    let enabled = inherited && node.enabled;
    let (mut out, radius, ink) =
        base_rect(state, node, rect, node_key(stamp, &node.name), inherited);
    if matches!(kind, "scroll" | "list") {
        // Restore on a real Rune mount, never on a routine rebuild or by guessing
        // mount state from authored FMX bounds. Parent bounds, tabs, visibility,
        // alignment and the physical window can all unmount a projected viewport.
        let [x, y] = state.viewport_offsets.get(&node.name)
            .copied().unwrap_or([node.scroll_x, node.scroll_y]);
        // Register even for zero: adding the first mount hook to a node already
        // on screen is itself a first hook mount in Rune, not a viewport remount.
        let key = node_key(stamp, &node.name);
        out = out.on_mount_any(move |tx| {
            if x != 0.0 || y != 0.0 {
                tx.scroll_to_instant(key.clone(), x, y);
            }
            tx.live_only();
        });
    }
    let font = node.font_size.unwrap_or(15.0);
    if let Some(widget) = &node.widget {
        // These presenters own their nested content and portals. Do not mount
        // their children a second time in the ordinary FMX containment loop.
        let frame = if super::documents::supports(&widget.spec) {
            super::documents::control(state, placed, out, enabled)
        } else if super::studio::supports(&widget.spec) {
            super::studio::control(state, placed, out, enabled, layers)
        } else if super::advanced::supports(&widget.spec) {
            super::advanced::control(state, placed, out, enabled, layers)
        } else {
            super::basic::control(state, placed, out, enabled, layers, control)
        };
        let frame = super::pointer::bind(frame, node, stamp, enabled);
        return Some(super::overlays::bind(frame, node, stamp, enabled));
    }
    if kind == "ribbon" {
        let frame = super::ribbon::control(state, placed, out, enabled, layers);
        let frame = super::pointer::bind(frame, node, stamp, enabled);
        return Some(super::overlays::bind(frame, node, stamp, enabled));
    }
    if crate::data_nav::is_kind(kind) {
        let out = super::data_nav::control(state, placed, out, enabled, layers, control);
        return Some(super::pointer::bind(out, node, stamp, enabled));
    }
    match kind {
        "button" => {
            let text = node.display_text();
            #[cfg(all(feature = "bench-telemetry", windows))]
            let text = state.compare_live.as_ref()
                .filter(|_| node.name=="BenchLoad")
                .map_or(text, |live| live.caption());
            #[cfg(feature = "render-stress")]
            let stress_button = state
                .stress
                .as_ref()
                .is_some_and(|stress| stress.has_control(&node.name));
            #[cfg(feature = "render-stress")]
            let text = state
                .stress
                .as_ref()
                .filter(|_| node.name == crate::stress_fixture::LOAD)
                .map_or(text, |stress| stress.load_caption());
            out = out
                .clip_rounded(radius)
                .center()
                .role("button")
                .label(node.button_face.as_ref().map_or(text, |face| face.label(text)).to_owned())
                .disabled(!enabled)
                .focusable(enabled);
            out = if let Some(face) = &node.button_face {
                crate::button_face::paint(out, node, face, text, rect.w, rect.h, font, ink, enabled)
            } else {
                out.child(caption(text, font, ink, rect.w - 16.0).font(crate::fonts::style(node,font)).align(Align::Center))
            };
            #[cfg(feature = "render-stress")]
            {
                let preserve_focus = stress_button;
                #[cfg(feature = "live-render-switch")]
                let preserve_focus = preserve_focus
                    || state.live.is_some() && super::live_render::mode_for(&node.name).is_some();
                if preserve_focus {
                    out = out.preserve_focus_on_press(true);
                }
            }
            if enabled {
                let name = node.name.clone();
                out = out
                    .cursor(Cursor::Pointer)
                    .focus_ring(2.0, 0.0, Color::srgb(t.focus))
                    .press_on_return()
                    .on_press(move |s: &mut WindowState, tx: &mut rune::Tx| {
                        s.press(stamp, &name, tx)
                    });
                // A gallery can keep click, pointer cursor and keyboard focus
                // without scheduling a brightness animation on every crossed card.
                if node.button_feedback.unwrap_or(true) {
                    out = if node.fill.is_some() { out.hover_brightness(1.1).press_brightness(0.9) }
                        else { out.hover_fill(Color::srgb(t.button_hover)).press_fill(Color::srgb(t.button_press)) };
                }
            }
        }
        "input" => {
            out = out.child(super::inputs::build(
                state,
                node,
                rect.size(),
                enabled,
                layers,
            ));
        }
        "edit" if node.multiline => {
            out = out.child(super::inputs::memo(state, node, rect.size(), enabled));
        }
        "edit" => {
            if let Some(owner)=&node.owner_editor{
                out=out.test_id(super::source_input::marker(owner.field().occurrence));
            }
            out = out
                .clip_rounded(radius)
                .child(edit_ui(state, node, enabled, radius, ink))
        }
        "label" => {
            out = out.clip_rounded(radius).center_y().child(caption(
                node.display_text(),
                font,
                ink,
                rect.w,
            ).font(crate::fonts::style(node,font)));
        }
        "canvas" | "svg" => out = crate::event_graphics::paint(node, out, rect.w, rect.h),
        "image" => {
            out = crate::image::paint(
                out,
                node.raster.as_ref(),
                node.image_mode.as_deref(),
                rect.w,
                rect.h,
            )
        }
        "checkbox" => {
            let checked = node.value == 1.0;
            let name = node.name.clone();
            out = out
                .role("checkbox")
                .label(node.display_text().to_owned())
                .checked(checked)
                .focusable(enabled)
                .disabled(!enabled)
                .child(crate::rune_renderer::check_mark(checked, rect.h,t))
                .child(
                    caption(node.display_text(), font, ink, rect.w - 29.0)
                        .absolute(29.0, (rect.h - font * 1.25).max(0.0) * 0.5),
                );
            if enabled {
                out = out
                    .focus_ring(2.0, 0.0, Color::srgb(t.focus))
                    .press_on_return()
                    .cursor(Cursor::Pointer)
                    .on_press(move |s: &mut WindowState| {
                        s.flush_edits();
                        let _ = s.client.toggle(stamp, &name);
                        s.refresh();
                    });
            }
        }
        "progress" => out = crate::rune_renderer::progress(out, rect.w, rect.h, node.value,t),
        "list" => out = list_ui(t,out, node, stamp, enabled, radius, rect.size()),
        "scroll" => {
            #[cfg(feature = "render-stress")]
            if node.name == crate::stress_fixture::SCROLL {
                if let Some(stress) = &state.stress {
                    return Some(stress_scroll(
                        state,
                        stress,
                        out,
                        rect,
                        radius,
                        state.stress_scale.get(),
                        enabled,
                    ));
                }
            }
            let (w, h) = placed
                .children()
                .filter(|n| n.model.visible)
                .fold(rect.size(), |(w, h), n| {
                    (w.max(n.rect.x + n.rect.w), h.max(n.rect.y + n.rect.h))
                });
            let body = placed
                .children()
                .filter_map(|n| control(state, n, enabled, layers))
                .fold(el().size(w, h).min_w(w).min_h(h), El::child);
            let out = track_scroll(
                axis_scroll(out, node.axis.as_deref()),
                stamp,
                node.name.clone(),
            )
            .clip_rounded(radius)
            .child(body);
            let viewport = super::pointer::bind(out, node, stamp, enabled);
            return Some(scroll_chrome(viewport, node.axis.as_deref(), state.theme.kit(), enabled));
        }
        "form" => out = out.clip_rounded(radius),
        _ => {}
    }
    // Preserve FMX containment and z-order. Size and position came from the snapshot; resizing
    // uses generic FMX align/anchor deltas, no app-level view or control names live here.
    for child in placed.children() {
        if let Some(view) = control(state, child, enabled, layers) {
            out = out.child(view);
        }
    }
    let out = super::pointer::bind(out, node, stamp, enabled);
    let out = super::overlays::bind(out, node, stamp, enabled);
    Some(if kind == "list" { scroll_chrome(out, node.axis.as_deref(), state.theme.kit(), enabled) } else { out })
}

pub(super) fn view(state: &WindowState, cx: &mut Cx<WindowState>) -> El {
    state.studio.note_render_tier(cx.render_tier());
    state.theme.begin(cx.env().system_dark);
    let t = state.theme.palette();
    #[cfg(all(feature = "bench-telemetry", windows))]
    if let Some(trace) = &state.trace { trace.note_view(state); }
    #[cfg(feature = "render-stress")]
    let projection = if state.stress.is_some() {
        state.stress_scale.set(cx.env().scale);
        state.geometry.project_stress(
            state.snapshot.stamp,
            &state.snapshot.tree,
            cx.window_size(),
            cx.env().scale,
        )
    } else {
        state.geometry.project(
            state.snapshot.stamp,
            &state.snapshot.tree,
            cx.window_size(),
            cx.env().scale,
        )
    };
    #[cfg(not(feature = "render-stress"))]
    let projection = state.geometry.project(
        state.snapshot.stamp,
        &state.snapshot.tree,
        cx.window_size(),
        cx.env().scale,
    );
    let computed = Placed::resolved(&state.snapshot.tree, &projection);
    let shell = el()
        .w_full()
        .h_full()
        .fill(Color::srgb(t.window))
        .clip_rounded(0.0);
    let mut layers = Vec::new();
    let body = match control(state, computed, true, &mut layers) {
        Some(root) => super::event_graphics::bind_keys(
            shell.child(root),
            computed.window(),
            state.snapshot.stamp,
        ),
        None => shell,
    };
    #[cfg(feature = "live-render-switch")]
    let body = if let Some(live) = &state.live {
        let backend = live.caption();
        let details = if state.stress.as_ref().is_some_and(|s| s.input_error()) {
            "Enter positive whole rows and columns".to_owned()
        } else {
            live.details()
        };
        body.child(
            el().absolute(14., crate::stress_fixture::status_y(cx.window_size().0))
                .size((cx.window_size().0 - 28.).max(0.), 20.)
                .child(caption(
                    &format!("{backend}  |  {details}"),
                    14.,
                    Color::srgb(t.ink),
                    (cx.window_size().0 - 28.).max(0.),
                )),
        )
    } else {
        body
    };
    super::ribbon::append_file_layer(state, cx.window_size(), &mut layers);
    super::advanced::append_layers(state, cx, &mut layers);
    super::overlays::append_layers(state, cx, &mut layers);
    rune_kit_core::root(body, layers)
}

/// Use the actual initialized Kit widget for this node only. A preview has no
/// focus, open menu or input events. Ordinary nodes (including scroll and list)
/// always go through the same design-size renderer used by a legacy-only tree.
fn preview_widget(
    state: &WindowState,
    authored: &UiNode,
    bounds: [f32; 4],
    inherited: bool,
) -> Option<El> {
    let data = crate::data_nav::is_kind(&authored.kind);
    if !data && authored.widget.is_none() && authored.kind != "ribbon" && authored.input.is_none() && !authored.multiline {
        return None;
    }
    let rect = Rect::from(bounds);
    let node = Placed::with_bounds(authored, rect);
    if let Some(widget) = &authored.widget {
        let key = node_key(state.snapshot.stamp, &authored.name);
        let (frame, _, _) = base_rect(state, authored, rect, key, inherited);
        let enabled = inherited && authored.enabled;
        Some(if super::documents::supports(&widget.spec) {
            super::documents::control(state, node, frame, enabled)
        } else if super::studio::supports(&widget.spec) {
            super::studio::control(state, node, frame, enabled, &mut Vec::new())
        } else if super::advanced::supports(&widget.spec) {
            super::advanced::control(state, node, frame, enabled, &mut Vec::new())
        } else {
            super::basic::control(state, node, frame, enabled, &mut Vec::new(), preview_child)
        })
    } else if data {
        let key = node_key(state.snapshot.stamp, &authored.name);
        let (frame, _, _) = base_rect(state, authored, rect, key, inherited);
        Some(super::data_nav::control(
            state,
            node,
            frame,
            inherited && authored.enabled,
            &mut Vec::new(),
            preview_child,
        ))
    } else {
        control(state, node, inherited, &mut Vec::new())
    }
    .map(|element| element.absolute(rect.x, rect.y))
}

fn preview_child(
    state: &WindowState,
    node: Placed<'_>,
    inherited: bool,
    _: &mut Vec<El>,
) -> Option<El> {
    let Rect { x, y, w, h } = node.rect;
    crate::rune_renderer::snapshot_control(
        node.model,
        [x, y, w, h],
        inherited,
        state.theme.kit(),
        &|n, b, enabled| preview_widget(state, n, b, enabled),
    )
}

pub(super) fn preview_view(state: &WindowState, cx: &mut Cx<WindowState>) -> El {
    let (w, h) = cx.window_size();
    let body = crate::rune_renderer::snapshot_body(
        &state.snapshot.tree,
        w,
        h,
        state.theme.kit(),
        &|n, b, enabled| preview_widget(state, n, b, enabled),
    );
    rune_kit_core::root(body, Vec::new())
}
