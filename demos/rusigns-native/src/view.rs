//! Pure Rune controls and listeners. No scene descriptors or retained bridge model.
use crate::{
    catalog::{Catalog, FAMILY},
    meter::Meter,
};
use rune::{
    edit_access, el, text, text_input, Align, Color, Cursor, Cx, El, Family, InputBudget, TextEdit,
    TextStyle, Tx,
};
use rune_kit_core::{Kit, ScrollBar, ScrollBarStyle};
use std::rc::Rc;

pub const INK: u32 = 0x17202f;
const MUTED: u32 = 0x425370;
const BACK: u32 = 0xf2f4f8;
pub struct Ui {
    pub catalog: Catalog,
    pub input: TextEdit,
    pub filter: TextEdit,
    pt: i32,
    kit: Kit,
    pub meter: Rc<Meter>,
}
impl Ui {
    pub fn new(catalog: Catalog, meter: Rc<Meter>) -> Self {
        Self {
            catalog,
            input: TextEdit::new("1.1"),
            filter: TextEdit::new(""),
            pt: 64,
            kit: Kit::neutral(true),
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
    el().key(k.into())
        .absolute(x, y)
        .size(w, h)
        .clip_rounded(0.)
        .center_y()
        .child(caption(v, w, size, ink, sign))
}
fn input(s: &Ui, name: &'static str, filter: bool, r: [f32; 4]) -> El {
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
        .color(Color::srgb(INK))
        .caret(Color::srgb(INK), Color::srgb(0x356aa3))
        .label(if filter {
            "Фильтр по коду"
        } else {
            "Коды знаков"
        })
        .border(1., Color::srgb(0x42526d))
        .focus_ring(2., 0., Color::srgb(0x8cbeff))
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
        .fill(Color::srgb(0xe9eef7))
        .clip_rounded(6.)
        .child(field)
}
fn button(k: &'static str, v: &'static str, x: f32, inc: i32) -> El {
    el().key(k)
        .absolute(x, 96.)
        .size(44., 34.)
        .radius(6.)
        .fill(Color::srgb(0x315eab))
        .clip_rounded(6.)
        .center()
        .role("button")
        .label(v)
        .focusable(true)
        .cursor(Cursor::Pointer)
        .press_on_return()
        .focus_ring(2., 0., Color::srgb(0x8cbeff))
        .hover_brightness(1.1)
        .press_brightness(0.9)
        .on_press(move |s: &mut Ui| s.pt = (s.pt + inc).clamp(16, 256))
        .child(caption(v, 28., 15., 0xffffff, None).align(Align::Center))
}
fn strip(
    s: &Ui,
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
        .fill(Color::srgb(BACK))
        .scroll_x()
        .scroll_x_wheel(true)
        .clip_rounded(0.)
        .child(body)
        .scroll_bar_styled(
            ScrollBarStyle::windows(&s.kit)
                .inside()
                .always_visible()
                .horizontal(),
        )
}
pub fn view(s: &Ui, cx: &mut Cx<Ui>) -> El {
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
        .fill(Color::srgb(BACK))
        .clip_rounded(0.);
    for item in [
        label(
            "Title",
            "Дорожные знаки · RuSignsFont",
            [20., 8., 680., 38.],
            26.,
            INK,
            None,
        ),
        label(
            "FamilyLabel",
            "RuSignsFont Hybrid · 332 знака · локальный TrueType, без установки",
            [20., 45., 970., 24.],
            14.,
            MUTED,
            None,
        ),
        label(
            "CodeTitle",
            "Коды знаков (через пробел)",
            [20., 74., 340., 20.],
            13.,
            MUTED,
            None,
        ),
        label(
            "FilterTitle",
            "Фильтр по коду",
            [680. + delta, 74., 162., 20.],
            13.,
            MUTED,
            None,
        ),
        input(
            s,
            "CodeEdit",
            false,
            [20., 96., (644. + delta).max(1.), 34.],
        ),
        input(s, "FilterEdit", true, [680. + delta, 96., 155., 34.]),
        button("SizeDown", "−", 850. + delta, -8),
        button("SizeUp", "+", 903. + delta, 8),
        label(
            "SizeLabel",
            format!("{} px", s.pt),
            [958. + delta, 96., 70., 34.],
            16.,
            INK,
            None,
        ),
        label(
            "CountLabel",
            format!("Показано {} из 332", ids.len()),
            [848. + delta, 72., 187., 24.],
            14.,
            MUTED,
            None,
        ),
        label(
            "RawTitle",
            "GSUB",
            [20. * scale, 136., 54. * scale, 22.],
            12.,
            MUTED,
            None,
        ),
        label(
            "PuaTitle",
            "PUA",
            [510. * scale, 136., 44. * scale, 22.],
            12.,
            MUTED,
            None,
        ),
        strip(
            s,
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
            0xad2d43,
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
            .fill(Color::srgb(0xffffff))
            .role("button")
            .label(format!("Знак {raw}"))
            .focusable(true)
            .press_on_return()
            .cursor(Cursor::Pointer)
            .focus_ring(2., 0., Color::srgb(0x315eab))
            .on_press(move |ui: &mut Ui, tx: &mut Tx| ui.choose(&selected, tx))
            .child(label(
                "code",
                &raw,
                [8., 2., half - 8., 20.],
                13.,
                INK,
                None,
            ))
            .child(label(
                "number",
                format!("U+{:04X}", e.pua),
                [half, 2., half - 4., 20.],
                11.,
                MUTED,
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
                MUTED,
                None,
            ))
            .child(label(
                "legend2",
                "PUA",
                [half, ch - 20., half - 4., 16.],
                10.,
                MUTED,
                None,
            ));
        doc = doc.child(tile);
    }
    let sb = ScrollBarStyle::windows(&s.kit).inside().always_visible();
    root.child(
        el().key("SignGrid")
            .absolute(16., top)
            .size(vw, vh)
            .fill(Color::srgb(0xe2e7ee))
            .scroll_xy()
            .clip_rounded(0.)
            .child(doc)
            .scroll_bars_xy_styled(sb, sb.horizontal()),
    )
}
