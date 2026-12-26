// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Ribbon layout in DIPs. Measure the same column packing that is painted, so
//! a breakpoint never hides a command solely because of an estimate of rows.
use super::{checkbox, collections, wrap};
use super::{
    has_icon, identifiable, separator, symbol_source, title, visible, Control, Kind, Model, Tier,
};

pub(super) const TABS: f32 = 28.;
pub(super) const CAPTION: f32 = 18.;
pub(super) const GROUP_GAP: f32 = 4.;
pub(super) const LEFT: f32 = 5.;
pub(super) const TOP: f32 = 4.;
const ROW_GAP: f32 = 1.;
const COL_GAP: f32 = 3.;

#[derive(Clone, Copy)]
pub(super) struct Deck {
    pub(super) rows: usize,
    pub(super) row: f32,
    pub(super) height: f32,
}
impl Deck {
    pub(super) fn from_body(body: f32) -> Self {
        let extra = (body - TOP - CAPTION - 4.).max(0.);
        let rows = if extra >= 72. {
            3
        } else if extra >= 47. {
            2
        } else if extra >= 22. {
            1
        } else {
            0
        };
        let row = if rows > 0 {
            ((extra - ROW_GAP * (rows - 1) as f32) / rows as f32)
                .floor()
                .clamp(22., 26.)
        } else {
            0.
        };
        Self {
            rows,
            row,
            height: row * rows as f32 + ROW_GAP * rows.saturating_sub(1) as f32,
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Face {
    Tab,
    Normal,
    Large,
    Icon,
    Collapsed,
    Arrow,
}
/// Locale-aware conservative sizing. Text is still shaped by Rune against the
/// actual font, clipped to its own hit target and available in accessibility.
fn text_width(s: &str) -> f32 {
    s.chars()
        .take(64)
        .map(|c| match c {
            'i' | 'j' | 'l' | 'I' | '.' | ',' | '!' | ' ' | ':' | ';' | '\'' => 4.8,
            'W' | 'M' | 'w' | 'm' | '@' => 10.8,
            c if c as u32 >= 0x2e80 => 12.5,
            c if c.is_uppercase() => 8.6,
            _ => 7.3,
        })
        .sum()
}
pub(super) fn tab_width(c: &Control) -> f32 {
    (text_width(title(c)) + 28.).clamp(48., 245.)
}
pub(super) fn current_label(c: &Control) -> &str {
    // A group may explicitly have no visible caption. Keep title() for
    // accessible names, not for measuring/painting the collapsed disclosure.
    if c.kind == Kind::Group {
        &c.label
    } else if c.kind == Kind::DropDown {
        c.selected_index
            .and_then(|i| c.items.get(i))
            .map_or(title(c), |v| &v.label)
    } else {
        title(c)
    }
}
pub(super) fn main_control<'a>(m: &'a Model, c: &'a Control) -> &'a Control {
    if c.kind == Kind::SplitButton {
        visible(m, &c.children).next().unwrap_or(c)
    } else {
        c
    }
}
fn face(m: &Model, c: &Control, t: Tier, d: Deck, metrics: &wrap::Metrics) -> Face {
    // Unlike an icon toggle, a checkbox must keep its indicator and caption.
    // When the deck cannot fit even this row, the existing group-collapse
    // planner exposes it through a native checkable menu item.
    if checkbox::is_checkbox(c) {
        return Face::Normal;
    }
    if collections::is_kind(c.kind) {
        return if (c.size == "large" || matches!(c.kind,Kind::ColorPalette|Kind::Gallery) && c.collection.as_ref().is_some_and(|v| v.inline)) && t == Tier::Full && d.rows >= 2 { Face::Large } else { Face::Normal };
    }
    if c.kind==Kind::SearchBox || c.kind.is_editor() || matches!(
        c.kind,
        Kind::Label | Kind::Slider | Kind::Progress | Kind::Hyperlink
    ) {
        return Face::Normal;
    }
    let main = main_control(m, c);
    let src = symbol_source(m, main);
    let lone_menu = c.kind == Kind::SplitButton && main.kind == Kind::Menu;
    if (c.size == "small" || main.size == "small") && identifiable(src) && !lone_menu {
        return Face::Icon;
    }
    let wrapped_fits = metrics.get(&c.id).is_none_or(|_| {
        let primary_height = d.height - if c.kind == Kind::SplitButton
            && visible(m, &c.children).count() == 2
        {
            wrap::SPLIT_DROP_HEIGHT
        } else {
            0.
        };
        wrap::geometry(primary_height).is_some()
    });
    if t == Tier::Full
        && d.rows >= if c.kind == Kind::SplitButton { 3 } else { 2 }
        && (c.size == "large" || main.size == "large")
        && wrapped_fits
    {
        Face::Large
    } else if t == Tier::Icons
        && identifiable(src)
        && !matches!(main.kind, Kind::DropDown | Kind::Menu)
    {
        Face::Icon
    } else {
        Face::Normal
    }
}
fn command_width(m: &Model, c: &Control, t: Tier, face: Face, metrics: &wrap::Metrics) -> f32 {
    let pick = |full: f32, compact: f32, small: f32| match t {
        Tier::Full => full,
        Tier::Compact => compact,
        _ => small,
    };
    if collections::is_kind(c.kind) {
        return if matches!(c.kind,Kind::ColorPalette|Kind::Gallery) && c.collection.as_ref().is_some_and(|v|v.inline) && face == Face::Large { 168. } else { (text_width(title(c)) + if c.kind == Kind::ColorPalette {46.} else {30.}).clamp(54., pick(166., 130., 88.)) };
    }
    if let Some(spec)=&c.search_box{
        let field=f32::from(spec.width);let glyphs=super::searches::glyph_width(spec);
        let label=if c.label.is_empty(){0.}else{(text_width(&c.label)+7.).min(102.)};
        return pick(field+label,field.min(126.).max(48.)+label.min(76.),field.min(88.).max(48.)+label.min(50.))+glyphs;
    }
    if c.kind==Kind::DateField {
        let field=f32::from(c.width.unwrap_or(188)).max(160.);
        let label=if c.label.is_empty(){0.}else{(text_width(&c.label)+7.).min(102.)};
        // Unlike text editors, do not shrink the actual segmented field below
        // its input minimum. Existing group planner collapses before clipping.
        return pick(field+label,field.min(188.).max(160.)+label.min(76.),160.+label.min(50.));
    }
    if c.kind.is_editor() {
        let field = f32::from(c.width.unwrap_or(120));
        let label = if c.label.is_empty() { 0. } else { (text_width(&c.label) + 7.).min(102.) };
        return pick(field + label, field.min(126.) + label.min(76.), field.min(88.) + label.min(50.));
    }
    match c.kind {
        Kind::Slider => return pick(126., 108., 86.) + if c.zoom_buttons { 44. } else { 0. },
        Kind::Progress => return pick(124., 108., 78.),
        Kind::Label | Kind::Hyperlink => {
            return (text_width(title(c)) + 13.).clamp(34., pick(205., 144., 95.))
        }
        _ => {}
    }
    if separator(c) {
        return 6.;
    }
    let main = main_control(m, c);
    let kind = if c.kind == Kind::SplitButton && visible(m, &c.children).count() == 1 {
        main.kind
    } else {
        c.kind
    };
    let label = text_width(current_label(main));
    let label = if c.kind == Kind::DropDown && current_label(c) != title(c) {
        label + text_width(title(c)) + 9.
    } else {
        label
    };
    match face {
        Face::Large => metrics.get(&c.id).map_or_else(|| (label
            + if matches!(kind, Kind::Menu | Kind::DropDown) {
                27.
            } else {
                14.
            })
        .clamp(62., 145.), |plan| plan.width),
        Face::Icon => {
            if kind == Kind::SplitButton {
                53.
            } else if kind == Kind::Menu {
                41.
            } else {
                29.
            }
        }
        _ => {
            // A compact text-only command stays readable; don't replace unrelated commands
            // with an indistinguishable blank square just to squeeze a group into the row.
            let arrow = match kind {
                Kind::Menu | Kind::DropDown => 16.,
                Kind::SplitButton => 24.,
                _ => 0.,
            };
            let lead = if has_icon(symbol_source(m, main)) || main.kind == Kind::ToggleButton {
                22.
            } else {
                0.
            };
            let room = if t == Tier::Full {
                195.
            } else if t == Tier::Compact {
                141.
            } else {
                100.
            };
            (label + lead + arrow + 15.)
                .clamp(if c.kind == Kind::DropDown { 70. } else { 40. }, room)
        }
    }
}
#[derive(Clone, Copy)]
pub(super) struct Slot<'a> {
    pub(super) c: &'a Control,
    pub(super) x: f32,
    pub(super) y: f32,
    pub(super) w: f32,
    pub(super) h: f32,
    pub(super) face: Face,
}
pub(super) fn pack<'a>(
    m: &'a Model,
    g: &'a Control,
    t: Tier,
    d: Deck,
    metrics: &wrap::Metrics,
    mut emit: impl FnMut(Slot<'a>),
) -> f32 {
    if t == Tier::Collapsed || d.rows == 0 {
        return (text_width(&g.label) + 22.).clamp(53., 126.);
    }
    let mut x = LEFT;
    let mut col = 0f32;
    let mut row = 0;
    for c in visible(m, &g.children) {
        let f = face(m, c, t, d, metrics);
        let cw = command_width(m, c, t, f, metrics);
        let whole = f == Face::Large || separator(c);
        // Large commands and separators interrupt a partially populated small column.
        if row == d.rows || (whole && row != 0) {
            x += col + COL_GAP;
            col = 0.;
            row = 0;
        }
        emit(Slot {
            c,
            x,
            y: TOP + (d.row + ROW_GAP) * row as f32,
            w: cw,
            h: if whole { d.height } else { d.row },
            face: f,
        });
        if whole {
            x += cw + COL_GAP;
        } else {
            col = col.max(cw);
            row += 1;
        }
    }
    let used = if row > 0 {
        x + col
    } else {
        (x - COL_GAP).max(LEFT)
    };
    (used + LEFT + 1.).max((text_width(&g.label) + 12.).min(135.))
}
pub(super) fn layout<'a>(
    m: &'a Model,
    tab: &'a Control,
    w: f32,
    d: Deck,
    metrics: &wrap::Metrics,
) -> Vec<(&'a Control, Tier, f32)> {
    let initial = if d.rows == 0 || w < 96. {
        Tier::Collapsed
    } else {
        Tier::Full
    };
    let mut groups = visible(m, &tab.children)
        .map(|g| (g, initial, pack(m, g, initial, d, metrics, |_| {})))
        .collect::<Vec<_>>();
    let mut total = extent(&groups);
    for _ in 0..3 {
        for (g, t, span) in groups.iter_mut().rev() {
            if total <= w {
                break;
            }
            if *t == Tier::Collapsed {
                continue;
            }
            let mut next = t.next();
            let mut v = pack(m, g, next, d, metrics, |_| {});
            while v >= *span && next != Tier::Collapsed {
                next = next.next();
                v = pack(m, g, next, d, metrics, |_| {});
            }
            if v < *span {
                total -= *span - v;
                *t = next;
                *span = v;
            }
        }
    }
    // Discrete demotions can leave enough space to restore a neighbouring
    // group's labels. Reclaim it in original priority order, measuring each
    // upgrade with the identical packer used for painting. This one bounded
    // pass is reversible at each resize and cannot overflow the viewport.
    if initial != Tier::Collapsed && total <= w {
        for (g, t, span) in &mut groups {
            for next in [Tier::Full, Tier::Compact, Tier::Icons] {
                if next == *t {
                    break;
                }
                let candidate = pack(m, g, next, d, metrics, |_| {});
                let after = total + candidate - *span;
                if after <= w {
                    total = after;
                    *span = candidate;
                    *t = next;
                    break;
                }
            }
        }
    }
    groups
}
pub(super) fn extent(groups: &[(&Control, Tier, f32)]) -> f32 {
    (groups.iter().map(|g| g.2 + GROUP_GAP).sum::<f32>() - GROUP_GAP).max(0.)
}
