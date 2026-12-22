//! A Ribbon is a leaf of the authored tree. The host owns the immutable, versioned
//! document. Only transient keyboard/menu state lives on the window thread.
use super::{geometry::Placed, view::node_key, ViewStamp, WindowState};
use crate::ribbon::{RibbonControl as Control, RibbonKind as Kind, RibbonModel as Model};
use crate::UiNode;
use rune::{el, icon, text, Color, Cursor, El, Icon, Key, KeyEvent, Tx};
use std::fmt::Write as _;
use std::sync::Arc;

#[path = "gui_ribbon_keys.rs"]
mod keys;
use keys::*;
#[path = "gui_ribbon_menu.rs"]
mod menu;
#[cfg(test)]
#[path = "gui_ribbon_tests.rs"]
mod tests;

#[derive(Clone)]
struct Owner {
    mount: Arc<str>,
    stamp: ViewStamp,
    generation: u64,
    revision: u64,
}
impl Owner {
    fn new(mount: &str, stamp: ViewStamp, doc: &Model) -> Self {
        Self {
            mount: mount.into(),
            stamp,
            generation: doc.generation,
            revision: doc.revision,
        }
    }
    // Never use user-provided identifiers verbatim in a Rune key path (slashes,
    // ASCII punctuation, Unicode). Epoch + import generation deliberately remount
    // a replaced document; patching its caption must NOT re-key its controls.
    fn key(&self, part: &str, id: &str) -> String {
        let mut out = format!(
            "{}-rib-{}-{part}-",
            node_key(self.stamp, &self.mount),
            self.generation
        );
        for b in id.bytes() {
            let _ = write!(out, "{b:02x}");
        }
        out
    }
    fn same(&self, other: &Owner) -> bool {
        self.stamp.epoch == other.stamp.epoch
            && self.mount == other.mount
            && self.generation == other.generation
    }
    fn doc<'a>(&self, s: &'a WindowState) -> Option<&'a Model> {
        (s.snapshot.stamp.epoch == self.stamp.epoch).then_some(())?;
        let m = find_active(&s.snapshot.tree, &self.mount)?
            .ribbon
            .as_deref()?;
        (self.generation == m.generation).then_some(m)
    }
}
pub(super) fn blocked_by_app_overlay(s: &crate::host::ViewSnapshot) -> bool {
    use crate::overlay_model::{target, Kind};
    s.overlays
        .popup
        .as_ref()
        .and_then(|open| target(&s.tree, &open.name))
        .is_some_and(|p| matches!(p.kind, Kind::ContextMenu | Kind::Popover | Kind::Modal))
}
fn find_active<'a>(n: &'a UiNode, id: &str) -> Option<&'a UiNode> {
    if !n.enabled || !n.visible {
        return None;
    }
    if n.name == id {
        return Some(n);
    }
    n.interactive_range()
        .find_map(|i| find_active(&n.children[i], id))
}
#[derive(Clone)]
struct Popup {
    owner: Owner,
    id: String,
    path: Vec<String>,
    keytips: bool,
    prefix: String,
}
#[derive(Clone, Copy, PartialEq, Eq)]
enum Scope {
    Tabs,
    Commands,
}
#[derive(Clone)]
struct Tips {
    owner: Owner,
    scope: Scope,
    prefix: String,
    return_to: Option<String>,
}
#[derive(Default)]
pub(super) struct Local {
    popup: Option<Popup>,
    tips: Option<Tips>,
}
impl Local {
    pub(super) fn prune(&mut self, root: &UiNode, reset: bool) {
        if reset {
            *self = Self::default();
            return;
        }
        let doc = |o: &Owner| {
            find_active(root, &o.mount)
                .and_then(|n| n.ribbon.as_deref())
                .filter(|m| m.generation == o.generation)
        };
        if self.tips.as_ref().is_some_and(|t| doc(&t.owner).is_none()) {
            self.tips = None;
        }
        if let Some(p) = &mut self.popup {
            if let Some(m) = doc(&p.owner).filter(|m| m.can_activate(&p.id)) {
                p.path
                    .truncate(p.path.iter().take_while(|id| m.can_activate(id)).count());
            } else {
                self.popup = None;
            }
        }
    }
}
fn activate(s: &mut WindowState, o: &Owner, id: &str, item: Option<usize>) -> bool {
    s.flush_edits();
    if s.shutdown.get().is_some() {
        return false;
    }
    let code = s
        .client
        .ribbon_activate(o.stamp, &o.mount, o.generation, o.revision, id, item);
    s.refresh();
    matches!(code, Ok(()) | Err(crate::NO_CALLBACK))
}
fn toggle_menu(s: &mut WindowState, o: &Owner, id: &str) {
    if !o
        .doc(s)
        .is_some_and(|m| o.revision == m.revision && m.can_activate(id))
    {
        return;
    }
    let same = s
        .ribbon_ui
        .popup
        .as_ref()
        .is_some_and(|p| p.owner.same(o) && p.id == id);
    s.ribbon_ui.popup = (!same).then(|| Popup {
        owner: o.clone(),
        id: id.to_owned(),
        path: Vec::new(),
        keytips: false,
        prefix: String::new(),
    });
    s.ribbon_ui.tips = None;
}

fn title(c: &Control) -> &str {
    if c.label.is_empty() {
        &c.id
    } else {
        &c.label
    }
}
const FG: u32 = 0xf3f6fa;
const PANEL: u32 = 0x202936;
const BTN: u32 = 0x344459;
const SEL: u32 = 0x315eab;
fn ink() -> Color {
    Color::srgb(FG)
}
static PASTE: Icon = Icon {
    name: "ribbon-paste",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2"><path d="M8 5H5v16h14V5h-3"/><rect x="8" y="2" width="8" height="5" rx="1"/></g>"#,
};
static BOLD: Icon = Icon {
    name: "ribbon-bold",
    view: 24.,
    body: r#"<path fill="none" stroke="currentColor" stroke-width="2.8" d="M6 4h7a4 4 0 0 1 0 8H6z M6 12h8a4 4 0 0 1 0 8H6z"/>"#,
};
static SAVE: Icon = Icon {
    name: "ribbon-save",
    view: 24.,
    body: r#"<path fill="none" stroke="currentColor" stroke-width="2" d="M3 3h13l5 5v13H3z M7 3v6h9V3 M7 21v-8h10v8"/>"#,
};
static PICTURE: Icon = Icon {
    name: "ribbon-picture",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2"><rect x="2" y="3" width="20" height="18" rx="2"/><circle cx="8" cy="8" r="2"/><path d="m3 18 5-6 4 4 4-6 6 8"/></g>"#,
};
static GENERIC: Icon = Icon {
    name: "ribbon-command",
    view: 24.,
    body: r#"<rect x="4" y="4" width="16" height="16" rx="3" fill="none" stroke="currentColor" stroke-width="2"/>"#,
};
fn glyph(c: &Control) -> Option<&'static Icon> {
    c.image_mso.as_deref().map(|name| match name {
        "Paste" => &PASTE,
        "Copy" => &rune_kit_core::glyphs::COPY,
        "Bold" => &BOLD,
        "FileSave" => &SAVE,
        "PictureInsertFromFile" => &PICTURE,
        _ => &GENERIC,
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Tier {
    Full,
    Compact,
    Icons,
    Collapsed,
}
impl Tier {
    fn next(self) -> Self {
        match self {
            Self::Full => Self::Compact,
            Self::Compact => Self::Icons,
            _ => Self::Collapsed,
        }
    }
}
fn visible<'a>(m: &'a Model, ids: &'a [String]) -> impl Iterator<Item = &'a Control> + 'a {
    ids.iter()
        .filter_map(|id| m.controls.get(id))
        .map(AsRef::as_ref)
        .filter(|c| c.visible)
}
fn separator(c: &Control) -> bool {
    matches!(c.kind, Kind::Separator | Kind::MenuSeparator)
}
fn label_width(c: &Control) -> f32 {
    (title(c).chars().take(35).count() as f32 * 8. + 20.).clamp(48., 250.)
}
fn ctrl_width(c: &Control, t: Tier) -> f32 {
    if separator(c) {
        return 6.;
    }
    let arrow = match c.kind {
        Kind::SplitButton => 27.,
        Kind::DropDown | Kind::Menu => 17.,
        _ => 0.,
    };
    let label = label_width(c);
    (match t {
        Tier::Full => {
            label
                + if glyph(c).is_some() && c.size != "large" {
                    23.
                } else {
                    0.
                }
        }
        Tier::Compact => label.min(90.),
        Tier::Icons => 32.,
        Tier::Collapsed => label.clamp(45., 95.),
    }) + arrow
}
fn gw(m: &Model, c: &Control, t: Tier) -> f32 {
    if t == Tier::Collapsed {
        return label_width(c).clamp(56., 115.);
    }
    let body = visible(m, &c.children)
        .map(|child| ctrl_width(child, t) + 3.)
        .sum::<f32>()
        + 5.;
    body.max(label_width(c).min(100.))
}
// Select actual group-width breakpoints, not a window-wide average: a narrow
// group should not collapse just because its neighbour contains a dozen controls.
fn layout<'a>(m: &'a Model, tab: &'a Control, w: f32, h: f32) -> Vec<(&'a Control, Tier, f32)> {
    let source = if h < 35. { Tier::Collapsed } else { Tier::Full };
    let mut groups = visible(m, &tab.children)
        .map(|g| (g, source, gw(m, g, source)))
        .collect::<Vec<_>>();
    let mut needed = groups.iter().map(|g| g.2 + 4.).sum::<f32>();
    for _ in 0..3 {
        for (c, t, span) in groups.iter_mut().rev() {
            if needed <= w {
                break;
            }
            let mut next = t.next();
            let mut v = gw(m, c, next);
            while v > *span && next != Tier::Collapsed {
                next = next.next();
                v = gw(m, c, next);
            }
            if v <= *span {
                needed -= *span - v;
                *span = v;
                *t = next;
            }
        }
    }
    groups
}
fn label(t: &str, size: f32) -> El {
    text(t)
        .font(rune::TextStyle::new(size, 400.))
        .color(ink())
        .truncate()
}
fn tip_badge(id: &str, w: f32) -> El {
    el().absolute(1., 1.)
        .size((id.chars().count() as f32 * 8. + 6.).min(w.max(1.)), 14.)
        .radius(3.)
        .fill(Color::srgb(0xf9cb72))
        .center()
        .child(
            text(id)
                .font(rune::TextStyle::new(10., 600.))
                .color(Color::srgb(0x162030)),
        )
}
struct Paint<'a> {
    s: &'a WindowState,
    m: &'a Model,
    o: Owner,
    enabled: bool,
    tips: Option<&'a Tips>,
    hints: &'a [Hint],
}
impl Paint<'_> {
    fn button(
        &self,
        c: &Control,
        key: &str,
        w: f32,
        h: f32,
        t: Tier,
        scope: Scope,
        enabled: bool,
    ) -> El {
        let disp = if c.kind == Kind::DropDown {
            c.selected_index
                .and_then(|i| c.items.get(i))
                .map(|i| i.label.as_str())
                .unwrap_or_else(|| title(c))
        } else {
            title(c)
        };
        let checked = c.kind == Kind::ToggleButton && c.pressed;
        let active = c.kind == Kind::Tab && self.m.active_tab.as_deref() == Some(c.id.as_str());
        let mut b = el()
            .key(key)
            .size(w, h)
            .clip_rounded(4.)
            .radius(4.)
            .fill(Color::srgb(if active || checked { SEL } else { BTN }))
            .role(if c.kind == Kind::Tab { "tab" } else { "button" })
            .label(title(c))
            .focusable(enabled)
            .disabled(!enabled)
            .focus_ring(2., 0., Color::srgb(0x8cbeff));
        if t == Tier::Icons || t == Tier::Compact {
            b = b.help(title(c));
        }
        if c.kind == Kind::ToggleButton {
            b = b.checked(c.pressed);
        }
        if c.kind == Kind::Tab {
            b = b.a11y_selected(active).focus_selected(active);
        }
        if !self.enabled {
            b = b.inert()
        } else if !enabled {
            b = b.inert().opacity(0.52)
        }
        if enabled {
            b = b.cursor(Cursor::Pointer).press_on_return();
        }
        let is_menu = matches!(c.kind, Kind::DropDown | Kind::Menu | Kind::Group);
        let arrow = if is_menu { 13. } else { 0. };
        let available = (w - arrow).max(0.);
        let pic = glyph(c);
        if t == Tier::Icons {
            let pict = pic
                .map(|i| icon(i, 17.).color(ink()))
                .unwrap_or_else(|| label(&disp.chars().take(2).collect::<String>(), 13.));
            b = b.child(
                el().absolute(0., 0.)
                    .size(available, h)
                    .center()
                    .child(pict),
            );
        } else if let Some(i) = pic.filter(|_| t == Tier::Full) {
            let large = c.size == "large" && h >= 38.;
            let (ix, iy, sz, tx, ty, tw, th) = if large {
                (
                    (available - 22.) / 2.,
                    1.,
                    22.,
                    1.,
                    h / 2.,
                    available - 2.,
                    h / 2.,
                )
            } else {
                (4., (h - 17.) / 2., 17., 23., 0., available - 24., h)
            };
            b = b
                .child(icon(i, sz).color(ink()).absolute(ix.max(0.), iy.max(0.)))
                .child(
                    el().absolute(tx, ty)
                        .size(tw.max(0.), th)
                        .center()
                        .child(label(disp, 12.).w(tw.max(0.))),
                );
        } else {
            b = b.child(
                el().absolute(0., 0.)
                    .size(available, h)
                    .center()
                    .child(label(disp, 12.).w((available - 6.).max(0.))),
            );
        }
        if is_menu {
            b = b.child(
                icon(&rune_kit_core::glyphs::CHEVRON_DOWN, 12.)
                    .color(ink())
                    .absolute(available, (h - 12.).max(0.) / 2.),
            )
        }
        if let Some(mode) = self.tips.filter(|t| t.scope == scope) {
            if let Some(hint) = self
                .hints
                .iter()
                .find(|h| h.id == c.id && h.tip.starts_with(&mode.prefix))
            {
                b = b.child(tip_badge(&hint.tip, w));
            }
        }
        b
    }
    fn cmd(&self, c: &Control, w: f32, h: f32, t: Tier, layers: &mut Vec<El>) -> El {
        let en = self.enabled && self.m.effectively_enabled(&c.id);
        let key = self.o.key("command", &c.id);
        if separator(c) {
            return el().size(w, h).child(
                el().absolute(w / 2., 3.)
                    .size(1., (h - 6.).max(0.))
                    .fill(Color::srgb(0x657185)),
            );
        }
        if c.kind == Kind::SplitButton {
            let mut out = el().size(w, h).role("group").label(title(c));
            let kids = visible(self.m, &c.children).collect::<Vec<_>>();
            let primary = kids
                .iter()
                .find(|k| matches!(k.kind, Kind::Button | Kind::ToggleButton));
            let dropdown = kids.iter().find(|k| k.kind == Kind::Menu);
            let arrow = if dropdown.is_some() && primary.is_some() {
                w.min(25.)
            } else if dropdown.is_some() {
                w
            } else {
                0.
            };
            if let Some(p) = primary {
                out = out.child(self.cmd(p, (w - arrow).max(0.), h, t, layers));
            }
            if let Some(m) = dropdown {
                let btn = self.button(
                    m,
                    &self.o.key("command", &m.id),
                    arrow,
                    h,
                    Tier::Icons,
                    Scope::Commands,
                    en && m.enabled,
                );
                out = out.child(
                    menu::trigger(self, m, btn, arrow, h, en && m.enabled, layers)
                        .absolute(w - arrow, 0.),
                );
            }
            return out;
        }
        let b = self.button(c, &key, w, h, t, Scope::Commands, en);
        if matches!(c.kind, Kind::Menu | Kind::DropDown | Kind::Group) {
            return menu::trigger(self, c, b, w, h, en, layers);
        }
        if !en {
            return b;
        }
        let o = self.o.clone();
        let id = c.id.clone();
        b.on_press(move |s: &mut WindowState, _: &mut Tx| {
            s.ribbon_ui.tips = None;
            activate(s, &o, &id, None);
        })
    }
}

pub(super) fn control(
    s: &WindowState,
    n: Placed<'_>,
    frame: El,
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    let Some(m) = n.model.ribbon.as_deref() else {
        return frame;
    };
    let (w, h) = n.rect.size();
    let o = Owner::new(&n.model.name, s.snapshot.stamp, m);
    let header_span = (visible(m, &m.tabs)
        .map(|t| label_width(t) + 3.)
        .sum::<f32>()
        - 3.)
        .max(0.);
    let header_over = header_span > w;
    let tabs_h = ((h * 0.32).clamp(22., 32.) + if header_over { 10. } else { 0. }).min(h);
    let header_hit = (tabs_h - if header_over { 10. } else { 0. }).max(1.);
    let body_h = (h - tabs_h).max(0.);
    let tab = m.active_tab.as_ref().and_then(|id| m.controls.get(id));
    let groups = tab.map_or_else(Vec::new, |t| layout(m, t, w, body_h));
    let body_span = (groups.iter().map(|g| g.2 + 4.).sum::<f32>() - 4.).max(0.);
    let body_hit = (body_h - if body_span > w { 10. } else { 0. }).max(0.);
    let mut tab_hints = visible(m, &m.tabs)
        .filter(|c| c.enabled)
        .map(|c| hint(c, Route::Tab))
        .collect::<Vec<_>>();
    let mut command_hints = Vec::new();
    for (g, t, _) in &groups {
        group_hints(&mut command_hints, m, g, *t);
    }
    disambiguate(&mut tab_hints);
    disambiguate(&mut command_hints);
    let tips = s.ribbon_ui.tips.as_ref().filter(|t| t.owner.same(&o));
    let shown = if tips.is_some_and(|t| t.scope == Scope::Tabs) {
        &tab_hints
    } else {
        &command_hints
    };
    let p = Paint {
        s,
        m,
        o: o.clone(),
        enabled,
        tips,
        hints: shown,
    };
    let mut x = 0.;
    let mut headers = el().role("tablist").label("Ribbon tabs");
    for tab in visible(m, &m.tabs) {
        let tw = label_width(tab);
        let k = o.key("tab", &tab.id);
        let owner = o.clone();
        let id = tab.id.clone();
        let en = enabled && tab.enabled;
        let mut b = p.button(tab, &k, tw, header_hit, Tier::Compact, Scope::Tabs, en);
        if en {
            b = b.on_press(move |s: &mut WindowState, _: &mut Tx| {
                s.ribbon_ui.tips = None;
                s.ribbon_ui.popup = None;
                activate(s, &owner, &id, None);
            });
        }
        headers = headers.child(b.absolute(x, 0.));
        x += tw + 3.;
    }
    let viewport = |key: String, body: El, extent: f32, hh: f32, yy: f32| {
        let sc = el()
            .key(key)
            .absolute(0., yy)
            .size(w, hh)
            .scroll_x()
            .scroll_x_wheel(true)
            .clip_rounded(0.)
            .child(body.size(extent.max(w), hh).min_w(extent.max(w)));
        if extent > w {
            super::view::scroll_chrome(sc, Some("x"), &s.nav.kit, enabled)
        } else {
            sc
        }
    };
    let mut frame = frame
        .role("toolbar")
        .label("Ribbon")
        .clip_rounded(0.)
        .fill(Color::srgb(PANEL))
        .child(viewport(
            o.key("header", ""),
            headers,
            header_span,
            tabs_h,
            0.,
        ));
    if body_h > 0. {
        let mut body = el();
        let mut gx = 0.;
        for (g, t, gw) in groups {
            if t == Tier::Collapsed {
                body = body.child(
                    p.cmd(g, gw, (body_hit - 3.).max(1.), t, layers)
                        .absolute(gx, 2.),
                );
            } else {
                let gh = (body_hit - 2.).max(1.);
                let cap = 15f32.min(gh * 0.36);
                let ch = (gh - cap - 3.).max(1.);
                let mut group = el()
                    .absolute(gx, 1.)
                    .size(gw, gh)
                    .clip_rounded(2.)
                    .role("group")
                    .label(title(g));
                let mut xx = 1.;
                for c in visible(m, &g.children) {
                    let cw = ctrl_width(c, t);
                    group = group.child(p.cmd(c, cw, ch, t, layers).absolute(xx, 1.));
                    xx += cw + 3.;
                }
                group = group.child(
                    el().absolute(0., gh - cap)
                        .size(gw, cap)
                        .center()
                        .child(label(title(g), 11.).w(gw)),
                );
                body = body.child(group);
            }
            gx += gw + 4.;
        }
        frame = frame.child(viewport(o.key("body", ""), body, body_span, body_h, tabs_h));
    }
    if enabled {
        bind_keys(frame, o, tab_hints, command_hints, m.active_tab.clone())
    } else {
        frame.inert().disabled(true)
    }
}
