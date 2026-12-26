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
// An eligible date-only compact column uses the same exact full authored
// segmented field, with a separately clipped caption row above it.
pub(super) const DATE_COMPACT_CAPTION_H:f32=16.;
pub(super) const DATE_COMPACT_FIELD_H:f32=22.;
pub(super) const DATE_COMPACT_ROW_H:f32=DATE_COMPACT_CAPTION_H+DATE_COMPACT_FIELD_H;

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
// A DateField's authored width includes its calendar button, never its
// caption. Responsive packing collapses the group instead of stealing
// either the caption budget or the segmented field's input room.
#[derive(Clone, Copy, Debug)]
pub(super) struct DateWidths {
    pub(super) caption: f32,
    pub(super) field: f32,
}
impl DateWidths {
    pub(super) fn total(self) -> f32 { self.caption + self.field }
}
pub(super) fn date_widths(c: &Control) -> DateWidths {
    DateWidths {
        caption: if c.label.is_empty() { 0. } else { (text_width(&c.label) + 7.).min(102.) },
        field: f32::from(c.width.unwrap_or(188)).max(160.),
    }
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
        return date_widths(c).total();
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
    pub(super) compact_date: bool,
}

// Do not alter mixed command columns or invent additional editor rows.
// A one/two-field date-only group can stack only if the *actual* measured
// deck has room for every caption, full field and the vertical gap.
fn compact_dates<'a>(m:&'a Model,g:&'a Control,d:Deck)->Option<(&'a Control,Option<&'a Control>)>{
    let mut visible=visible(m,&g.children);
    let first=visible.next()?;
    let eligible=|c:&Control|c.kind==Kind::DateField&&!c.label.is_empty();
    if !eligible(first){return None}
    let second=visible.next();
    if second.is_some_and(|c|!eligible(c))||visible.next().is_some(){return None}
    let n=if second.is_some(){2.}else{1.};
    (d.height>=n*DATE_COMPACT_ROW_H+(n-1.)*ROW_GAP).then_some((first,second))
}
fn pack_compact_dates<'a>(m:&'a Model,g:&'a Control,d:Deck,mut emit:impl FnMut(Slot<'a>))->Option<f32>{
    let (first,second)=compact_dates(m,g,d)?;
    let mut widest=0f32;
    for (row,c) in [Some(first),second].into_iter().flatten().enumerate(){
        let w=date_widths(c).field;
        widest=widest.max(w);
        emit(Slot{c,x:LEFT,y:TOP+row as f32*(DATE_COMPACT_ROW_H+ROW_GAP),
            w,h:DATE_COMPACT_ROW_H,face:Face::Normal,compact_date:true});
    }
    Some((widest+2.*LEFT+1.).max((text_width(&g.label)+12.).min(135.)))
}
// Compact dates are a dedicated full-neighbor rescue, never a side effect
// of the ordinary planner's existing Compact/Icons tiers.
pub(super) fn pack_for_view<'a>(
    m:&'a Model,g:&'a Control,t:Tier,d:Deck,metrics:&wrap::Metrics,
    compact_date_rescue:bool,emit:impl FnMut(Slot<'a>),
)->f32{
    if compact_date_rescue&&t==Tier::Compact{
        // The immutable model/deck already proved this exact packing in
        // layout_for_view. If unavailable, emit no clipped live field.
        return pack_compact_dates(m,g,d,emit).unwrap_or(0.);
    }
    pack(m,g,t,d,metrics,emit)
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
            compact_date:false,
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
    extent_with_gap(groups,GROUP_GAP)
}
pub(super) fn extent_with_gap(groups:&[(&Control,Tier,f32)],gap:f32)->f32{
    (groups.iter().map(|g|g.2+gap).sum::<f32>()-gap).max(0.)
}
// Before sacrificing a complete date group or compressing unrelated
// labels, try *only* compact stacked date-only columns, with all other
// groups still at Full tier and unchanged interior hit/clip gutters.
// A smaller positive inter-group gap is the last density lever here.
// If the measured full tab still cannot fit, use the ordinary planner.
pub(super) fn layout_for_view<'a>(
    m:&'a Model,tab:&'a Control,w:f32,d:Deck,metrics:&wrap::Metrics,
)->(Vec<(&'a Control,Tier,f32)>,f32,bool){
    if d.rows>0&&w>=96.&&visible(m,&tab.children).any(|g|compact_dates(m,g,d).is_some()){ 
        let mut groups=visible(m,&tab.children)
            .map(|g|(g,Tier::Full,pack(m,g,Tier::Full,d,metrics,|_|{}))).collect::<Vec<_>>();
        if extent(&groups)>w{
            let mut changed=false;
            for (g,t,span) in &mut groups{
                if let Some(compact)=pack_compact_dates(m,g,d,|_|{}){
                    if compact<*span{*span=compact;*t=Tier::Compact;changed=true;}
                }
            }
            if changed{
                for gap in [GROUP_GAP,3.,2.,1.]{
                    if extent_with_gap(&groups,gap)<=w{return (groups,gap,true)}
                }
            }
        }
    }
    (layout(m,tab,w,d,metrics),GROUP_GAP,false)
}
