// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Pure Rune controls and listeners. No scene descriptors or retained bridge model.
use crate::{
    appearance::{self, Palette, GLYPH_PAPER},
    catalog::{Catalog, FAMILY},
    meter::Meter,
};
use rune::{
    edit_access, el, text, text_input, Align, Color, ColorScheme, Cursor, Cx, El, Family,
    InputBudget, TextEdit, TextStyle, Tx,
};
use rune_kit_core::{Kit, ScrollBar, ScrollBarStyle};
use std::rc::Rc;

pub const INK: u32 = appearance::GLYPH_INK;
pub struct Ui {
    pub catalog: Catalog,
    pub input: TextEdit,
    pub filter: TextEdit,
    pt: i32,
    scheme: ColorScheme,
    light_kit: Kit,
    dark_kit: Kit,
    pub meter: Rc<Meter>,
}
impl Ui {
    pub fn new(catalog: Catalog, meter: Rc<Meter>) -> Self {
        Self {
            catalog,
            input: TextEdit::new("1.1"),
            filter: TextEdit::new(""),
            pt: 64,
            scheme: ColorScheme::System,
            light_kit: Kit::neutral(false),
            dark_kit: Kit::neutral(true),
            meter,
        }
    }
    fn choose(&mut self, code: &str, tx: &mut Tx) {
        self.input = TextEdit::new(code);
        self.input.set_caret(code.len());
        tx.scroll_to_x("RawScroll", 0.0);
        tx.scroll_to_x("DirectScroll", 0.0);
    }
}
pub fn style(sz: f32, sign: Option<bool>) -> TextStyle {
    let base = TextStyle::new(sz, 400.)
        .family(Family::try_intern(if sign.is_some() { FAMILY } else { "Inter" }).unwrap());
    match sign {
        Some(true) => base.features("'liga' 1"),
        Some(false) => base.features("'liga' 0"),
        None => base,
    }
}
fn caption(value: impl Into<String>, w: f32, sz: f32, ink: u32, sign: Option<bool>) -> El {
    text(value.into())
        .font(style(sz, sign))
        .color(Color::srgb(ink))
        .w(w.max(0.))
        .truncate()
}
pub fn label(
    k: impl Into<String>,
    v: impl Into<String>,
    r: [f32; 4],
    size: f32,
    ink: u32,
    sign: Option<bool>,
) -> El {
    let [x, y, w, h] = r;
    let mut surface = el().key(k.into());
    // COLR glyphs carry authored colors and monochrome outlines need contrast.
    // Paint only the glyph label's bounds (never the whole strip or card).
    if sign.is_some() {
        surface = surface.fill(Color::srgb(GLYPH_PAPER));
    }
    surface
        .absolute(x, y)
        .size(w, h)
        .clip_rounded(0.)
        .center_y()
        .child(caption(v, w, size, ink, sign))
}
fn input(s: &Ui, p: Palette, name: &'static str, filter: bool, r: [f32; 4]) -> El {
    let [x, y, w, h] = r;
    let field = text_input(if filter { &s.filter } else { &s.input }, style(16., None))
        .key("field")
        .single_line()
        .w_full()
        .h_full()
        .px(10.)
        .align_y(Align::Center)
        .radius(6.)
        .fill(Color::srgba(0))
        .color(Color::srgb(p.ink))
        .caret(Color::srgb(p.ink), Color::srgb(p.selection))
        .label(if filter {
            "Фильтр по коду"
        } else {
            "Коды знаков"
        })
        .border(1., Color::srgb(p.edge))
        .focus_ring(2., 0., Color::srgb(p.focus))
        .focusable(true)
        .input_budget(InputBudget::utf16_user(512))
        .on_edit(edit_access(move |s: &mut Ui| {
            if filter {
                &mut s.filter
            } else {
                &mut s.input
            }
        }));
    el().key(name)
        .absolute(x, y)
        .size(w, h)
        .fill(Color::srgb(p.field))
        .clip_rounded(6.)
        .child(field)
}
fn button_surface(k: &'static str, v: &'static str, r: [f32; 4], p: Palette, enabled: bool) -> El {
    let [x, y, w, h] = r;
    let base = el()
        .key(k)
        .absolute(x, y)
        .size(w, h)
        .radius(6.)
        .fill(Color::srgb(p.button))
        .clip_rounded(6.)
        .center()
        .role("button")
        .label(v)
        .focusable(enabled)
        .disabled(!enabled)
        .opacity(if enabled { 1. } else { 0.55 })
        .child(caption(v, w - 8., 15., p.button_ink, None).align(Align::Center));
    if enabled {
        base.cursor(Cursor::Pointer)
            .press_on_return()
            .focus_ring(2., 0., Color::srgb(p.focus))
            .hover_fill(Color::srgb(p.hover))
            .press_fill(Color::srgb(p.press))
    } else {
        base
    }
}

fn resize_button(k: &'static str, v: &'static str, x: f32, inc: i32, p: Palette) -> El {
    button_surface(k, v, [x, 96., 44., 34.], p, true)
        .on_press(move |s: &mut Ui| s.pt = (s.pt + inc).clamp(16, 256))
}

fn theme_button(
    s: &Ui,
    p: Palette,
    k: &'static str,
    v: &'static str,
    x: f32,
    w: f32,
    choice: ColorScheme,
) -> El {
    let enabled = s.scheme != choice;
    let b = button_surface(k, v, [x, 10., w, 30.], p, enabled);
    if !enabled {
        return b;
    }
    // Pointer-based appearance changes do not blur an editor. The existing TextEdit,
    // undo stack and all scroll/virtual row keys stay untouched, as does the OS.
    b.preserve_focus_on_press(true)
        .on_press(move |s: &mut Ui, tx: &mut Tx| {
            if s.scheme != choice {
                s.scheme = choice;
                tx.set_color_scheme(choice);
            }
        })
}
fn strip(
    s: &Ui,
    p: Palette,
    kit: &Kit,
    key: &'static str,
    x: f32,
    w: f32,
    h: f32,
    good: &[usize],
    pt: f32,
    raw: bool,
) -> El {
    let advance = pt + (pt / 2.).floor();
    let end = good
        .len()
        .checked_sub(1)
        .map_or(0., |i| i as f32 * advance + pt + 1.);
    let extent = w.max(end);
    let mut body = el().size(extent, h).min_w(extent).min_h(h);
    for (i, &id) in good.iter().enumerate() {
        let e = &s.catalog.signs[id];
        body = body.child(label(
            format!("token-{i}"),
            if raw {
                e.code.clone()
            } else {
                e.direct().to_string()
            },
            [i as f32 * advance, 0., pt + 1., h],
            pt,
            INK,
            Some(raw),
        ));
    }
    el().key(key)
        .absolute(x, 132.)
        .size(w, h)
        .fill(Color::srgb(p.window))
        .scroll_x()
        .scroll_x_wheel(true)
        .clip_rounded(0.)
        .child(body)
        .scroll_bar_styled(
            ScrollBarStyle::windows(kit)
                .inside()
                .always_visible()
                .horizontal(),
        )
}
pub fn view(s: &Ui, cx: &mut Cx<Ui>) -> El {
    let (p, dark) = appearance::colors(s.scheme, cx.env().system_dark);
    let kit = if dark { &s.dark_kit } else { &s.light_kit };
    let (width, height) = cx.window_size(); // logical client DIPs, font sizes use the same coordinate system.
    let delta = width - 1040.;
    let scale = width / 1040.;
    let pt = s.pt as f32;
    let prev = pt.min(80.);
    let gh = (pt * 1.6).ceil() + 8.;
    let ph = (prev * 1.6).ceil() + 8.;
    let top = 175. + ph;
    let cw = (2. * pt + 30.).max(140.);
    let ch = gh + 44.;
    let (vw, vh) = ((width - 32.).max(1.), (height - top - 14.).max(1.));
    let cols = (((vw - 16.) / (cw + 6.)).floor() as usize).max(1);
    let ids = s.catalog.filtered(&s.filter.text);
    let (good, bad) = s.catalog.parse(&s.input.text);
    let mut root = el()
        .w_full()
        .h_full()
        .fill(Color::srgb(p.window))
        .clip_rounded(0.);
    for item in [
        label(
            "Title",
            "Дорожные знаки · RuSignsFont",
            [20., 8., (width - 262.).max(1.), 38.],
            26.,
            p.ink,
            None,
        ),
        theme_button(
            s,
            p,
            "ThemeSystem",
            "System",
            width - 230.,
            72.,
            ColorScheme::System,
        ),
        theme_button(
            s,
            p,
            "ThemeLight",
            "Light",
            width - 152.,
            64.,
            ColorScheme::Light,
        ),
        theme_button(
            s,
            p,
            "ThemeDark",
            "Dark",
            width - 82.,
            62.,
            ColorScheme::Dark,
        ),
        label(
            "FamilyLabel",
            "RuSignsFont Hybrid · 332 знака · локальный TrueType, без установки",
            [20., 45., 970., 24.],
            14.,
            p.muted,
            None,
        ),
        label(
            "CodeTitle",
            "Коды знаков (через пробел)",
            [20., 74., 340., 20.],
            13.,
            p.muted,
            None,
        ),
        label(
            "FilterTitle",
            "Фильтр по коду",
            [680. + delta, 74., 162., 20.],
            13.,
            p.muted,
            None,
        ),
        input(
            s,
            p,
            "CodeEdit",
            false,
            [20., 96., (644. + delta).max(1.), 34.],
        ),
        input(s, p, "FilterEdit", true, [680. + delta, 96., 155., 34.]),
        resize_button("SizeDown", "−", 850. + delta, -8, p),
        resize_button("SizeUp", "+", 903. + delta, 8, p),
        label(
            "SizeLabel",
            format!("{} px", s.pt),
            [958. + delta, 96., 70., 34.],
            16.,
            p.ink,
            None,
        ),
        label(
            "CountLabel",
            format!("Показано {} из 332", ids.len()),
            [848. + delta, 72., 187., 24.],
            14.,
            p.muted,
            None,
        ),
        label(
            "RawTitle",
            "GSUB",
            [20. * scale, 136., 54. * scale, 22.],
            12.,
            p.muted,
            None,
        ),
        label(
            "PuaTitle",
            "PUA",
            [510. * scale, 136., 44. * scale, 22.],
            12.,
            p.muted,
            None,
        ),
        strip(
            s,
            p,
            kit,
            "RawScroll",
            76. * scale,
            410. * scale,
            ph,
            &good,
            prev,
            true,
        ),
        strip(
            s,
            p,
            kit,
            "DirectScroll",
            556. * scale,
            410. * scale,
            ph,
            &good,
            prev,
            false,
        ),
        label(
            "Validation",
            if bad.is_empty() {
                String::new()
            } else {
                format!(
                    "Неизвестный код: {}. Эти знаки не показаны.",
                    bad.join(", ")
                )
            },
            [20., 134. + ph, width - 40., 28.],
            14.,
            p.error,
            None,
        ),
    ] {
        root = root.child(item);
    }
    let n = ids.len();
    let hh = if n == 0 {
        vh
    } else {
        (6. + ((n - 1) / cols) as f32 * (ch + 6.) + ch).max(vh)
    };
    let ww = vw.max(8. + cw);
    let mut doc = el().size(ww, hh).min_w(ww).min_h(hh);
    for (pos, id) in ids.into_iter().enumerate() {
        let e = &s.catalog.signs[id];
        let raw = e.code.clone();
        let selected = raw.clone();
        let half = (cw / 2.).floor();
        let tile = el()
            .key(format!("Card-{raw}"))
            .absolute(
                8. + (pos % cols) as f32 * (cw + 6.),
                6. + (pos / cols) as f32 * (ch + 6.),
            )
            .size(cw, ch)
            .fill(Color::srgb(p.row))
            .role("button")
            .label(format!("Знак {raw}"))
            .focusable(true)
            .press_on_return()
            .cursor(Cursor::Pointer)
            .focus_ring(2., 0., Color::srgb(p.focus))
            .on_press(move |ui: &mut Ui, tx: &mut Tx| ui.choose(&selected, tx))
            .child(label(
                "code",
                &raw,
                [8., 2., half - 8., 20.],
                13.,
                p.ink,
                None,
            ))
            .child(label(
                "number",
                format!("U+{:04X}", e.pua),
                [half, 2., half - 4., 20.],
                11.,
                p.muted,
                None,
            ))
            .child(label(
                "ligature",
                &raw,
                [8., 23., half - 8., gh],
                pt,
                INK,
                Some(true),
            ))
            .child(label(
                "direct",
                e.direct().to_string(),
                [half, 23., half - 4., gh],
                pt,
                INK,
                Some(false),
            ))
            .child(label(
                "legend1",
                "лига",
                [8., ch - 20., half - 8., 16.],
                10.,
                p.muted,
                None,
            ))
            .child(label(
                "legend2",
                "PUA",
                [half, ch - 20., half - 4., 16.],
                10.,
                p.muted,
                None,
            ));
        doc = doc.child(tile);
    }
    let sb = ScrollBarStyle::windows(kit).inside().always_visible();
    root.child(
        el().key("SignGrid")
            .absolute(16., top)
            .size(vw, vh)
            .fill(Color::srgb(p.panel))
            .scroll_xy()
            .clip_rounded(0.)
            .child(doc)
            .scroll_bars_xy_styled(sb, sb.horizontal()),
    )
}
