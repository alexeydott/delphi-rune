// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A Ribbon is a leaf of the authored tree. The host owns the immutable, versioned
//! document. Only transient keyboard/menu state lives on the window thread.
use super::{geometry::Placed, view::node_key, ViewStamp, WindowState};
use crate::ribbon::{RibbonControl as Control, RibbonKind as Kind, RibbonModel as Model};
use crate::{theme::Palette, UiNode};
use rune::{el, icon, text, Color, Cursor, El, Icon, Key, KeyEvent, Tx};
use std::fmt::Write as _;
use std::sync::Arc;

#[path = "gui_ribbon_collections.rs"]
mod collections;
#[path = "gui_ribbon_utilities.rs"]
mod utilities;
#[cfg(test)]
#[path = "gui_ribbon_utility_tests.rs"]
mod utility_tests;
#[path = "gui_ribbon_chrome.rs"]
mod chrome;
#[cfg(test)]
#[path = "gui_ribbon_chrome_tests.rs"]
mod chrome_tests;
#[path = "gui_ribbon_layout.rs"]
mod layout;
use layout::*;
#[path = "gui_ribbon_wrap.rs"]
mod wrap;
#[path = "gui_ribbon_checkbox.rs"]
mod checkbox;
#[path = "gui_ribbon_keys.rs"]
mod keys;
use keys::*;
#[path = "gui_ribbon_menu.rs"]
pub(super) mod menu;
#[path="gui_ribbon_owner.rs"]
pub(super) mod owner_menu;
#[cfg(test)]
#[path = "gui_ribbon_tests.rs"]
mod tests;
#[cfg(test)]
#[path = "gui_ribbon_theme_tests.rs"]
mod theme_tests;
#[cfg(test)]
#[path = "gui_ribbon_widget_tests.rs"]
mod widget_tests;
#[path = "gui_ribbon_widgets.rs"]
mod widgets;
#[path = "gui_ribbon_edit_widgets.rs"]
mod edit_widgets;
#[path="gui_ribbon_date.rs"]
pub(super) mod dates;
#[path="gui_ribbon_search.rs"]
pub(super) mod searches;
#[cfg(test)]
#[path = "gui_ribbon_edit_widget_tests.rs"]
mod edit_widget_tests;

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
    n.interactive_indices()
        .find_map(|i| find_active(&n.children[i], id))
}
#[derive(Clone)]
struct Popup {
    pub(super) session: std::rc::Rc<()>,
    // Also distinguish reopening a subcollection under a still-open parent menu.
    level_session: std::rc::Rc<()>,
    // Numeric presentation identity exists only for the embedded geometry opt-in.
    overlay_token: u64,
    overlay_mark: u64,
    owner: Owner,
    id: String,
    path: Vec<String>,
    keytips: bool,
    prefix: String,
    managed:Option<crate::ribbon::owner_menu::actor::Branch>,
}
impl Popup {
    fn renew_overlay_mark(&mut self) {
        if self.overlay_token != 0 {
            self.overlay_mark = menu::next_overlay_mark();
        }
    }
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
    prefix_map: Option<PrefixMap>,
    return_to: Option<String>,
}
impl Tips {
    fn clear_prefix(&mut self) {
        self.prefix.clear();
        self.prefix_map = None;
    }
}
#[derive(Default)]
pub(super) struct Local {
    pub(super) file_mount: Option<String>,
    chrome: chrome::ChromeLocal,
    utilities: utilities::Local,
    editors: edit_widgets::Editors,
    dates: dates::Local,
    searches: searches::Local,
    wrap_cache: std::cell::RefCell<wrap::Cache>,
    collections: collections::Local,
    draft: Option<widgets::Draft>,
    popup: Option<Popup>,
    // Preserved across tree replacement; ordinary hosts leave this false.
    popup_geometry: bool,
    tips: Option<Tips>,
}
impl Local {
    fn retire_surface(&mut self, owner: &Owner, keep_tabs: bool) {
        if !keep_tabs { self.chrome.retire(owner); }
        self.editors.retire(owner);
        self.dates.retire(owner);
        self.searches.retire(owner);
        self.collections.retire(owner);
        if self
            .tips
            .as_ref()
            .is_some_and(|t| t.owner.same(owner) && (!keep_tabs || t.scope == Scope::Commands))
        {
            self.tips = None;
        }
        if self.draft.as_ref().is_some_and(|d| d.owner.same(owner)) {
            self.draft = None;
        }
        if self.popup.as_ref().is_some_and(|p| p.owner.same(owner)) {
            self.popup = None;
        }
    }
    pub(super) fn prune(&mut self, root: &UiNode, reset: bool) {
        if reset {
            let geometry = self.popup_geometry;
            *self = Self::default();
            self.popup_geometry = geometry;
            return;
        }
        self.editors.prune(root);
        self.chrome.prune(root);
        self.utilities.prune(root);
        self.collections.prune(root);
        let doc = |o: &Owner| {
            find_active(root, &o.mount)
                .and_then(|n| n.ribbon.as_deref())
                .filter(|m| m.generation == o.generation)
        };
        if self.draft.as_ref().is_some_and(|d| {
            !doc(&d.owner).is_some_and(|m| m.revision == d.owner.revision && m.can_activate(&d.id))
        }) {
            self.draft = None;
        }
        if self.tips.as_ref().is_some_and(|t| doc(&t.owner).is_none()) {
            self.tips = None;
        }
        if let Some(p) = &mut self.popup {
            if p.managed.is_some(){return;}
            if let Some(m) = doc(&p.owner).filter(|m| {
                m.can_activate(&p.id)
                    && m.controls
                        .get(&p.id)
                        .is_some_and(|c| menu::has_entries(m, c))
            }) {
                let depth = p.path.len();
                p.path.truncate(
                    p.path
                        .iter()
                        .take_while(|id| {
                            m.can_activate(id)
                                && m.controls.get(*id).is_some_and(|c| menu::has_entries(m, c))
                        })
                        .count(),
                );
                if p.path.len() != depth { p.renew_overlay_mark(); }
            } else {
                self.popup = None;
            }
        }
    }
}
fn activate(s: &mut WindowState, o: &Owner, id: &str, item: Option<usize>) -> bool {
    if s.ribbon_ui.utilities.modal(){return false;}
    s.flush_edits();
    if s.shutdown.get().is_some() {
        return false;
    }
    let Some(revision) = edit_widgets::action_revision(s, o, id) else { return false; };
    activate_at(s, o, id, item, revision)
}
fn activate_at(s: &mut WindowState, o: &Owner, id: &str, item: Option<usize>, revision: u64) -> bool {
    if s.ribbon_ui.utilities.modal(){return false;}
    if !o.doc(s).is_some_and(|m|m.revision==revision && m.can_activate(id)) { return false; }
    // A keyboard-selected tab or sibling command may leave an inline preview
    // without any mouse-leave. The original host revision still fences this
    // gesture if the cancellation callback synchronously changed the document.
    collections::cancel_current(s);
    let code = s
        .client
        .ribbon_activate(o.stamp, &o.mount, o.generation, revision, id, item);
    s.refresh();
    matches!(code, Ok(()) | Err(crate::NO_CALLBACK))
}
fn toggle_menu(s: &mut WindowState, o: &Owner, id: &str) {
    if s.ribbon_ui.utilities.modal(){return;}
    // Global managed old-settlement barrier in this mount: competing ordinary
    // menu, split dropdown, collection or collapsed group cannot open. A
    // direct primary command goes through its separate action path.
    if owner_menu::popup_open_blocked(s){return;}
    if owner_menu::toggle(s,o,id){return;}
    if !o.doc(s).is_some_and(|m| {
        o.revision == m.revision
            && m.can_activate(id)
            && m.controls.get(id).is_some_and(|c| menu::has_entries(m, c))
    }) {
        return;
    }
    let same = s
        .ribbon_ui
        .popup
        .as_ref()
        .is_some_and(|p| p.owner.same(o) && p.id == id);
    collections::cancel_current(s);
    // A user handler may load different markup while ending the old preview.
    if !o.doc(s).is_some_and(|m| m.revision == o.revision && m.can_activate(id)) { return; }
    let mark = if s.ribbon_ui.popup_geometry && !same { menu::next_overlay_mark() } else { 0 };
    s.ribbon_ui.popup = (!same).then(|| Popup {
        session: std::rc::Rc::new(()),
        level_session: std::rc::Rc::new(()),
        overlay_token: mark,
        overlay_mark: mark,
        owner: o.clone(),
        id: id.to_owned(),
        path: Vec::new(),
        keytips: false,
        prefix: String::new(),
        managed:None,
    });
    s.ribbon_ui.tips = None;
    dates::sync(s);
    searches::sync(s);
}

fn title(c: &Control) -> &str {
    if c.label.is_empty() {
        &c.id
    } else {
        &c.label
    }
}
#[path = "gui_ribbon_icons.rs"]
mod icons;
use icons::{command_symbol, glyph, has_icon, identifiable, symbol_source};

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
        .filter(|c| {
            c.visible
                && (c.kind != Kind::SplitButton
                    || c.children
                        .iter()
                        .any(|id| m.controls.get(id).is_some_and(|part| part.visible)))
        })
}
fn separator(c: &Control) -> bool {
    matches!(c.kind, Kind::Separator | Kind::MenuSeparator)
}
fn tip_badge(id: &str, w: f32, t: &Palette) -> El {
    el().absolute(1., 1.)
        .size((id.chars().count() as f32 * 8. + 6.).min(w.max(1.)), 14.)
        .radius(3.)
        .fill(Color::srgb(t.keytip))
        .center()
        .child(
            text(id)
                .font(rune::TextStyle::new(10., 600.))
                .color(Color::srgb(t.keytip_ink)),
        )
}
struct Paint<'a> {
    palette: &'static Palette,
    normal_ink: Color,
    surface_width: f32,
    window_width: f32,
    window_height: f32,
    s: &'a WindowState,
    m: &'a Model,
    large_metrics: &'a wrap::Metrics,
    o: Owner,
    enabled: bool,
    tips: Option<&'a Tips>,
    badges: std::collections::HashMap<&'a str, &'a str>,
}
impl Paint<'_> {
    fn button(
        &self,
        c: &Control,
        key: &str,
        w: f32,
        h: f32,
        face: Face,
        scope: Scope,
        enabled: bool,
    ) -> El {
        use rune_kit_core::glyphs as gl;
        if checkbox::is_checkbox(c) {
            let mut b = checkbox::face(self, c, key.to_owned(), w, h, enabled);
            if self.tips.is_some_and(|mode| mode.scope == scope) {
                if let Some(code) = self.badges.get(c.id.as_str()) {
                    b = b.child(tip_badge(code, w, self.palette));
                }
            }
            return b;
        }
        // Pack and paint share the actual primary height; if an independently
        // clipped caller supplies insufficient space, remain a usable normal
        // button rather than drawing a clipped two-line large face.
        let face = if face == Face::Large && self.large_metrics.get(&c.id).is_some()
            && wrap::geometry(h).is_none()
        { Face::Normal } else { face };
        let t = self.palette;
        let checked = c.kind == Kind::ToggleButton && c.pressed;
        let active = c.kind == Kind::Tab && self.m.active_tab.as_deref() == Some(c.id.as_str());
        let open = self
            .s
            .ribbon_ui
            .popup
            .as_ref()
            .is_some_and(|p| p.owner.same(&self.o) && p.id == c.id);
        let list_field = c.kind == Kind::DropDown && face == Face::Normal;
        let menu = matches!(c.kind, Kind::DropDown | Kind::Menu | Kind::Group);
        let value_label;
        let caption = if c.kind == Kind::DropDown && current_label(c) != title(c) {
            value_label = format!("{}: {}", title(c), current_label(c));
            value_label.as_str()
        } else {
            current_label(c)
        };
        let mut b = el()
            .key(key)
            .size(w, h)
            .clip_rounded(2.)
            .radius(2.)
            .fill(if checked || open {
                Color::srgb(t.selected)
            } else if list_field {
                Color::srgb(t.field)
            } else {
                Color::TRANSPARENT
            })
            .role(if c.kind == Kind::Tab { "tab" } else { "button" })
            .label(title(c))
            .focusable(enabled)
            .disabled(!enabled)
            .focus_ring(2., 0., Color::srgb(t.focus));
        // Only reveal a tool tip when it adds information. Rune uses the real
        // shaped label (not a character-width estimate) to decide truncation.
        b = if let Some(tip) = c.tooltip.as_deref() {
            b.help(tip)
        } else if matches!(face, Face::Arrow | Face::Icon)
            || (list_field && current_label(c) != title(c))
        {
            b.help(caption)
        } else {
            b.help_when_descendant_truncated("caption", caption, None)
        };
        // The title is the control name. Its selected value is authored separately,
        // not folded into the name or lost when the visible text is shortened.
        if c.kind == Kind::DropDown {
            if let Some(item) = c.selected_index.and_then(|i| c.items.get(i)) {
                b = b.a11y_value(&item.label);
            }
        }
        if list_field {
            b = b.border(1., Color::srgb(t.edge));
        }
        if c.kind == Kind::Tab {
            b = b.a11y_selected(active).focus_selected(active);
        }
        if c.kind == Kind::ToggleButton {
            b = b.checked(c.pressed);
        }
        if !self.enabled {
            b = b.inert()
        } else if !enabled {
            b = b.inert().opacity(0.52)
        } else {
            b = b
                .cursor(Cursor::Pointer)
                .press_on_return()
                .hover_fill(Color::srgb(t.hover))
                .press_fill(Color::srgb(t.press));
        }
        let fg = if (checked || open) && enabled {
            Color::srgb(t.selected_ink)
        } else {
            self.normal_ink
        };
        let text_box = |msg: &str,
                        x: f32,
                        y: f32,
                        ww: f32,
                        hh: f32,
                        align: rune::Align,
                        size: f32,
                        wt: f32,
                        color: Color| {
            text(msg)
                .key("caption")
                .font(rune::TextStyle::new(size, wt))
                .color(color)
                .truncate()
                .align(align)
                .align_y(rune::Align::Center)
                .absolute(x.max(0.), y.max(0.))
                .size(ww.max(0.), hh.max(0.))
        };
        let center = rune::Align::Center;
        let icon_box = |g: &'static Icon, sz: f32, cx: f32, cy: f32, color: Color| {
            icon(g, sz)
                .color(color)
                .absolute((cx - sz / 2.).max(0.), (cy - sz / 2.).max(0.))
        };
        let arrow =
            |cx: f32, cy: f32| icon_box(&gl::CHEVRON_DOWN, 12., cx, cy, Color::srgb(t.icon));
        let display = if face == Face::Tab { title(c) } else { caption };
        match face {
            Face::Tab => {
                b = b.child(text_box(
                    display,
                    2.,
                    0.,
                    w - 4.,
                    h - 2.,
                    center,
                    13.,
                    if active { 600. } else { 400. },
                    fg,
                ));
                if active {
                    b = b.child(
                        el().absolute(7., (h - 2.).max(0.))
                            .size((w - 14.).max(1.), 2.)
                            .fill(Color::srgb(t.focus)),
                    );
                }
            }
            Face::Arrow => {
                b = b.child(arrow(w / 2., h / 2.));
            }
            Face::Large | Face::Collapsed => {
                // Only opted deck commands have a plan. A collapsed group,
                // legacy large command or non-deck surface is unchanged.
                let wrapped = if face == Face::Large {
                    self.large_metrics.get(&c.id).zip(wrap::geometry(h))
                } else {
                    None
                };
                let roomy = wrapped.is_some() || h >= 43.;
                let label_h = if wrapped.is_some() { wrap::CAPTION_HEIGHT } else { 19. };
                let icon_area = wrapped.map_or((h - label_h).max(0.), |(_,g)|g.icon_area);
                // The split arrow already has its own bounds. Size from the real
                // space above this label, not a threshold for the entire button.
                let free_icon_space = icon_area.min(w - 6.);
                let sz = wrapped.map_or_else(|| if free_icon_space >= 32. {
                    32.
                } else if free_icon_space >= 24. {
                    24.
                } else {
                    16.
                }, |(_,g)|g.symbol);
                if roomy {
                    let source = symbol_source(self.m, c);
                    let symbol =
                        command_symbol(source, sz, Color::srgb(t.icon)).unwrap_or_else(|| {
                            let fallback = match c.kind {
                                Kind::Group => &gl::FOLDER,
                                Kind::Menu | Kind::DropDown => &gl::FOLDER_OPEN,
                                Kind::ToggleButton if checked => &gl::CHECK,
                                _ => &gl::FILE,
                            };
                            icon(fallback, sz).color(Color::srgb(t.icon))
                        });
                    b = b.child(
                        symbol
                            .absolute((w - sz).max(0.) / 2., (icon_area - sz).max(0.) / 2.)
                            .key(self.o.key("large-symbol", &c.id)),
                    );
                    let ar = if menu { 13. } else { 0. };
                    let label = if let Some((plan, geometry)) = wrapped {
                        let mut label = text(display)
                            .key("caption")
                            .font(wrap::CAPTION_STYLE)
                            .color(fg)
                            .max_lines(2)
                            .align(center)
                            .align_y(rune::Align::Start)
                            .absolute(3., geometry.caption_y)
                            .size(wrap::caption_width(w, menu), wrap::CAPTION_HEIGHT);
                        if plan.anywhere {
                            label = label.wrap_anywhere();
                        }
                        label
                    } else {
                        text_box(display, 3., h - label_h, w - 6. - ar,
                            label_h, center, 12., 400., fg)
                    };
                    b = b.child(label);
                    if menu {
                        b = b.child(arrow(w - 8., h - label_h / 2.));
                    }
                } else {
                    let ar = if menu { 13. } else { 0. };
                    if c.kind == Kind::Group && display.is_empty() {
                        // Keep an unnamed collapsed group visibly operable
                        // on a short deck without leaking its machine ID.
                        let sz = (h - 4.).min(w - ar - 6.).clamp(0., 16.);
                        if sz >= 8. {
                            let symbol = command_symbol(symbol_source(self.m, c), sz, Color::srgb(t.icon))
                                .unwrap_or_else(|| icon(&gl::FOLDER, sz).color(Color::srgb(t.icon)));
                            b = b.child(symbol.absolute((w - ar - sz).max(0.) / 2., (h - sz).max(0.) / 2.));
                        }
                    } else {
                        b = b.child(text_box(
                            display,
                            3.,
                            0.,
                            w - 6. - ar,
                            h,
                            center,
                            12.,
                            400.,
                            fg,
                        ));
                    }
                    if menu {
                        b = b.child(arrow(w - 8., h / 2.));
                    }
                }
            }
            Face::Icon => {
                let src = symbol_source(self.m, c);
                if let Some(pic) = command_symbol(src, 16., Color::srgb(t.icon)) {
                    let iw = if menu { w - 14. } else { w };
                    b = b.child(
                        pic.absolute((iw - 16.).max(0.) / 2., (h - 16.).max(0.) / 2.)
                            .key(self.o.key("small-symbol", &c.id)),
                    );
                }
                if menu {
                    b = b.child(arrow(w - 7., h / 2.));
                }
            }
            Face::Normal => {
                let mut x = 6.;
                if let Some(pic) =
                    command_symbol(symbol_source(self.m, c), 16., Color::srgb(t.icon))
                {
                    b = b.child(
                        pic.absolute(x, (h - 16.).max(0.) / 2.)
                            .key(self.o.key("normal-symbol", &c.id)),
                    );
                    x += 21.;
                } else if c.kind == Kind::ToggleButton {
                    let mark = if checked {
                        Color::srgb(t.focus)
                    } else {
                        Color::srgb(t.edge)
                    };
                    let mut box_el = el()
                        .absolute(x, (h - 13.).max(0.) / 2.)
                        .size(13., 13.)
                        .radius(2.)
                        .border(1., mark);
                    if checked {
                        box_el = box_el
                            .fill(Color::srgb(t.button))
                            .child(icon(&gl::CHECK_SMALL, 12.).color(Color::srgb(t.button_ink)));
                    }
                    b = b.child(box_el);
                    x += 18.;
                }
                let ar = if menu { 15. } else { 0. };
                b = b.child(text_box(
                    display,
                    x,
                    0.,
                    w - x - ar - 4.,
                    h,
                    rune::Align::Start,
                    12.,
                    400.,
                    fg,
                ));
                if menu {
                    b = b.child(arrow(w - 9., h / 2.));
                }
            }
        }
        if self.tips.is_some_and(|mode| mode.scope == scope) {
            if let Some(code) = self.badges.get(c.id.as_str()) {
                b = b.child(tip_badge(code, w, t));
            }
        }
        b
    }
    fn cmd(&self, c: &Control, w: f32, h: f32, face: Face, layers: &mut Vec<El>) -> El {
        let t = self.palette;
        let en = self.enabled && self.m.effectively_enabled(&c.id);
        if collections::is_kind(c.kind) {
            return collections::trigger(self, c, w, h, face, en, layers);
        }
        if c.kind==Kind::DateField { return dates::element(self,c,w,h,None,layers); }
        if c.kind==Kind::SearchBox {
            let mut field=searches::element(self,c,w,h,None);
            if let Some(code)=self.badges.get(c.id.as_str()){field=field.child(tip_badge(code,w,t).inert().a11y_hidden());}
            return field;
        }
        if c.kind.is_editor() {
            return edit_widgets::element(self, c, w, h, None, layers);
        }
        if matches!(
            c.kind,
            Kind::Label | Kind::Hyperlink | Kind::Slider | Kind::Progress
        ) {
            return widgets::element(self, c, w, h, None);
        }
        if separator(c) {
            return el().size(w, h).child(
                el().absolute((w / 2.).floor(), 2.)
                    .size(1., (h - 4.).max(0.))
                    .fill(Color::srgb(t.edge)),
            );
        }
        if c.kind == Kind::SplitButton {
            let mut out = el()
                .key(self.o.key("split", &c.id))
                .size(w, h)
                .role("group")
                .label(title(c));
            let primary = visible(self.m, &c.children)
                .find(|k| matches!(k.kind, Kind::Button | Kind::ToggleButton));
            let drop = visible(self.m, &c.children).find(|k| k.kind == Kind::Menu);
            // Owner visibility can remove either half. A lone menu is a real
            // named drop button, not a large anonymous arrow; a lone primary is
            // a regular command. Preserve the surviving control's key/focus.
            match (primary, drop) {
                (None, Some(menu)) => {
                    return self.cmd(
                        menu,
                        w,
                        h,
                        if face == Face::Icon {
                            Face::Normal
                        } else {
                            face
                        },
                        layers,
                    )
                }
                (Some(p), None) => return self.cmd(p, w, h, face, layers),
                (None, None) => return el().size(0., 0.),
                _ => {}
            }
            let vertical = face == Face::Large && h >= 64.;
            let (mut pw, mut ph, mut ax, mut ay, mut aw, mut ah) = (w, h, 0., 0., w, h);
            if primary.is_some() && drop.is_some() {
                if vertical {
                    ah = h.min(wrap::SPLIT_DROP_HEIGHT);
                    ph = h - ah;
                    ay = ph;
                } else {
                    aw = w.min(24.);
                    pw = w - aw;
                    ax = pw;
                }
            }
            if let Some(primary) = primary {
                out = out.child(self.cmd(primary, pw, ph, face, layers).absolute(0., 0.));
            }
            if let Some(m) = drop {
                let en = en && m.enabled;
                let btn = self.button(
                    m,
                    &self.o.key("command", &m.id),
                    aw,
                    ah,
                    Face::Arrow,
                    Scope::Commands,
                    en,
                );
                let btn = if primary.is_none() {
                    btn
                } else if vertical {
                    btn.child(
                        el().absolute(4., 0.)
                            .size((aw - 8.).max(0.), 1.)
                            .fill(Color::srgb(t.edge)),
                    )
                } else {
                    btn.child(
                        el().absolute(0., 3.)
                            .size(1., (ah - 6.).max(0.))
                            .fill(Color::srgb(t.edge)),
                    )
                };
                out = out.child(menu::trigger(self, m, btn, aw, ah, en, layers).absolute(ax, ay));
            }
            return out;
        }
        let b = self.button(
            c,
            &self.o.key("command", &c.id),
            w,
            h,
            face,
            Scope::Commands,
            en,
        );
        if matches!(c.kind, Kind::Menu | Kind::DropDown | Kind::Group) {
            return menu::trigger(self, c, b, w, h, en, layers);
        }
        if !en {
            return b;
        }
        let owner = self.o.clone();
        let id = c.id.clone();
        b.on_press(move |s: &mut WindowState, _: &mut Tx| {
            s.ribbon_ui.tips = None;
            activate(s, &owner, &id, None);
        })
    }
}

/// Backstage covers the client window, not the rectangle of its source Ribbon.
/// Append it after all document controls but before application modal overlays.
/// The foremost active occurrence is resolved only on a changed host snapshot.
pub(super) fn append_file_layer(s: &WindowState, window: (f32,f32), layers: &mut Vec<El>) {
    let Some(mount) = s.ribbon_ui.file_mount.as_deref() else { return };
    let Some(n) = find_active(&s.snapshot.tree, mount) else { return };
    let Some(m) = n.ribbon.as_deref() else { return };
    let o = Owner::new(mount, s.snapshot.stamp, m);
    let t = s.theme.palette();
    let tips = s.ribbon_ui.tips.as_ref().filter(|v| v.owner.same(&o) && v.scope==Scope::Tabs);
    let strip = chrome::file_strip(m,window.0);
    let mut hints = utilities::hints(m,strip);
    disambiguate(&mut hints);
    let badges = tips.map_or_else(Default::default, |v| hints.iter()
        .filter(|h|h.tip.starts_with(&v.prefix)).map(|h|(h.id.as_str(),h.tip.as_str())).collect());
    let metrics = wrap::Metrics::default();
    let p=Paint {palette:t, normal_ink:t.authored(n.text_color.as_deref(),Color::srgb(t.ink)),
        surface_width:window.0,window_width:window.0,window_height:window.1,s,m,large_metrics:&metrics,o,enabled:true,tips,badges};
    chrome::backstage(&p,strip,&hints,layers);
}

pub(super) fn control(
    s: &WindowState,
    n: Placed<'_>,
    frame: El,
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    let t = s.theme.palette();
    // The common frame is already a Ribbon surface, including when unbound or tiny.
    let Some(m) = n.model.ribbon.as_deref() else {
        return frame;
    };
    let (w, h) = n.rect.size();
    let o = Owner::new(&n.model.name, s.snapshot.stamp, m);
    let tab_iter = || visible(m, &m.tabs).filter(|c| m.effectively_visible(&c.id));
    let qat_h = chrome::qat_height(m, w, h);
    let qat_above = qat_h > 0. && chrome::is_above(m);
    let tabs_y = if qat_above {qat_h} else {0.};
    let band_h = chrome::band(m,h-qat_h);
    let file_w = chrome::file_width(m);
    let header_span = 4. + file_w + tab_iter().map(tab_width).sum::<f32>();
    let util=utilities::plan(m,w,header_span);
    let header_w=(w-util.width).max(0.);
    let has_header = file_w > 0. || tab_iter().next().is_some() || util.width>0.;
    // Use the identical Kit strip as scroll_chrome. At microscopic heights
    // prefer an operable tab row with wheel/arrow navigation to overlapping
    // a scrollbar on top of a button. No global Alt/F10 binding without tabs.
    let strip = rune_kit_core::ScrollBarStyle::windows(s.theme.kit())
        .horizontal()
        .strip();
    let available_h=(h-qat_h-band_h).max(0.);
    let header_scroll = has_header && header_w >= 1. && header_span > header_w && available_h >= 22. + strip;
    let header_hit = if has_header {(available_h - if header_scroll { strip } else { 0. }).clamp(0., TABS)} else {0.};
    if w < 24. || (header_hit < 22. && qat_h == 0.) {
        return frame.role("toolbar").label("Ribbon").inert();
    }
    let tabs_h = band_h + header_hit + if header_scroll { strip } else { 0. };
    let body_h = (h - tabs_h - qat_h).max(0.);
    let tab = m.active_tab.as_ref().and_then(|id| m.controls.get(id));
    let metrics = tab.map_or_else(
        || Arc::new(wrap::Metrics::default()),
        |tab| s.ribbon_ui.wrap_cache.borrow_mut().prepare(m, tab, s.geometry.viewport_scale().unwrap_or(1.)),
    );
    let mut deck = Deck::from_body(body_h);
    let (mut groups,mut group_gap,mut date_rescue)=tab.map_or_else(||(Vec::new(),GROUP_GAP,false),
        |t|layout_for_view(m,t,w,deck,&metrics));
    if extent_with_gap(&groups,group_gap)>w {
        deck = Deck::from_body((body_h - strip).max(0.));
        (groups,group_gap,date_rescue)=tab.map_or_else(||(Vec::new(),GROUP_GAP,false),
            |t|layout_for_view(m,t,w,deck,&metrics));
    }
    let body_span=extent_with_gap(&groups,group_gap);
    let body_hit = (body_h - if body_span > w { strip } else { 0. }).max(0.);
    let body_present = body_hit >= 26. && has_header;
    let mut tab_hints = tab_iter()
        .filter(|c| m.effectively_enabled(&c.id))
        .map(|c| hint(c, Route::Tab))
        .collect::<Vec<_>>();
    let mut command_hints = Vec::new();
    if body_present {
        for (g, t, _) in &groups {
            group_hints_for(&mut command_hints, m, g, *t, Some(s));
        }
    }
    chrome::add_hints(m,qat_h>0.,&mut tab_hints);
    tab_hints.extend(utilities::hints(m,util));
    disambiguate(&mut tab_hints);
    disambiguate(&mut command_hints);
    let ww=s.geometry.viewport_width().unwrap_or_else(||s.snapshot.tree.w.max(w)).max(0.);
    let tips = s.ribbon_ui.tips.as_ref().filter(|t| t.owner.same(&o));
    let shown = if tips.is_some_and(|t| t.scope == Scope::Tabs) {
        &tab_hints
    } else {
        &command_hints
    };
    let p = Paint {
        surface_width: w,
        window_width: ww,
        window_height: s.geometry.viewport_height().unwrap_or(s.snapshot.tree.h).max(0.),
        palette: t,
        normal_ink: t.authored(n.model.text_color.as_deref(), Color::srgb(t.ink)),
        s,
        m,
        large_metrics: &metrics,
        o: o.clone(),
        enabled,
        tips,
        badges: if let Some(tips) = tips {
            shown
                .iter()
                .filter(|h| h.tip.starts_with(&tips.prefix))
                .map(|h| (h.id.as_str(), h.tip.as_str()))
                .collect()
        } else {
            Default::default()
        },
    };
    let backstage_open = s.ribbon_ui.file_mount.is_some();
    let mut x = 2.;
    let mut headers = el()
        .role("tablist")
        .label("Ribbon tabs")
        .fill(Color::srgb(t.tab))
        .child(
            el().absolute(0., (header_hit + band_h - 1.).max(0.))
                .size(header_w.max(header_span), 1.)
                .fill(Color::srgb(t.edge)),
        );
    if let Some(file)=chrome::file(m) {
        headers=headers.child(chrome::file_button(&p,file,(file_w-2.).max(1.),header_hit).absolute(x,band_h));
        x+=file_w;
    }
    let mut context_run: Option<(&Control, f32)> = None;
    for tab in tab_iter() {
        let group = chrome::group_for(m, tab);
        if band_h > 0. && group.map(|g|g.id.as_str()) != context_run.map(|(g,_)|g.id.as_str()) {
            if let Some((g,start))=context_run.take(){headers=headers.child(chrome::group_band(&p,g,start,x-start,band_h));}
            context_run=group.map(|g|(g,x));
        }
        let tw = tab_width(tab);
        let k = o.key("tab", &tab.id);
        let owner = o.clone();
        let id = tab.id.clone();
        let en = enabled && m.effectively_enabled(&tab.id);
        let mut b = p.button(tab, &k, tw, header_hit, Face::Tab, Scope::Tabs, en);
        if en {
            b = b.on_press(move |s: &mut WindowState, _: &mut Tx| {
                s.ribbon_ui.tips = None;
                s.ribbon_ui.popup = None;
                activate(s, &owner, &id, None);
            });
        }
        if let Some(group)=group { b=b.description(format!("{} / {}",title(group),title(tab))); }
        headers = headers.child(b.absolute(x, band_h));
        x += tw;
    }
    if let Some((g,start))=context_run {headers=headers.child(chrome::group_band(&p,g,start,x-start,band_h));}
    let viewport = |key: String, body: El, span: f32, width: f32, hh: f32, yy: f32, show_chrome: bool| {
        let sc = el()
            .key(key)
            .absolute(0., yy)
            .size(width, hh)
            .scroll_x()
            .scroll_x_wheel(true)
            .clip_rounded(0.)
            .child(body.size(span.max(width), hh).min_w(span.max(width)));
        if show_chrome {
            super::view::scroll_chrome(sc, Some("x"), s.theme.kit(), enabled)
        } else {
            sc
        }
    };
    let head_owner = o.clone();
    let mut frame = frame
        .role("toolbar")
        .label("Ribbon")
        .clip_rounded(0.)
        .child(
            viewport(
                o.key("header", ""),
                headers,
                header_span,
                header_w,
                tabs_h,
                tabs_y,
                header_scroll,
            )
            .key(o.key("mounted-header", ""))
            .on_unmount(move |s: &mut WindowState, _: &mut Tx| {
                s.ribbon_ui.retire_surface(&head_owner, false);
            }),
        );
    if !backstage_open && util.width>=24. && header_hit>=22. {
        frame=frame.child(utilities::render(&p,util,header_hit,false,layers).absolute(header_w,tabs_y+band_h));
    }
    if qat_h>0. {
        frame=frame.child(chrome::qat(&p,w,if qat_above{0.}else{h-qat_h},qat_h));
        if !backstage_open {chrome::customization(&p,layers);}
    }
    if body_present && !backstage_open {
        let mut body = el();
        let mut gx = 0.;
        if groups.is_empty() && body_hit >= 20. {
            let empty = if tab.is_none() {
                "No available tabs"
            } else {
                "No command groups"
            };
            body = body.child(
                text(empty)
                    .role("note")
                    .font(rune::TextStyle::new(12., 400.))
                    .color(Color::srgb(t.muted))
                    .absolute(9., 3.)
                    .size((w - 18.).max(0.), 22.)
                    .align_y(rune::Align::Center)
                    .truncate(),
            );
        }
        for (g, tier, gw) in groups {
            let cap_y = TOP + deck.height + 1.;
            let max_group_h = if deck.rows == 0 {
                body_hit
            } else {
                cap_y + CAPTION
            };
            let gh = body_hit.min(max_group_h).max(0.);
            if tier == Tier::Collapsed {
                body = body.child(
                    p.cmd(
                        g,
                        (gw - 3.).max(1.),
                        (gh - 4.).max(1.),
                        Face::Collapsed,
                        layers,
                    )
                    .absolute(gx + 1., 2.),
                );
            } else {
                let mut group = el()
                    .key(o.key("group", &g.id))
                    .absolute(gx, 0.)
                    .size(gw, gh)
                    .clip_rounded(0.)
                    .role("group")
                    .label(title(g));
                // Consume exactly the measured plan, including separators and partially filled columns.
                pack_for_view(m,g,tier,deck,&metrics,date_rescue,|slot| {
                    let child=if slot.compact_date{
                        dates::element_compact(&p,slot.c,slot.w,slot.h,layers)
                    }else{p.cmd(slot.c,slot.w,slot.h,slot.face,layers)};
                    group.push_child(child.absolute(slot.x,slot.y));
                });
                let caption_h = (gh - cap_y).clamp(0., CAPTION);
                group = group.child(
                    text(g.label.as_str())
                        .key(o.key("caption", &g.id))
                        .font(rune::TextStyle::new(11., 400.))
                        .color(Color::srgb(t.muted))
                        .truncate()
                        .align(rune::Align::Center)
                        .align_y(rune::Align::Center)
                        .absolute(2., cap_y)
                        .size((gw - 4.).max(0.), caption_h),
                );
                body = body.child(group);
            }
            body = body.child(
                el().absolute((gx + gw - 1.).max(0.), TOP + 2.)
                    .size(1., (gh - TOP - 7.).max(0.))
                    .fill(Color::srgb(t.edge)),
            );
            gx += gw + group_gap;
        }
        let body_owner = o.clone();
        frame = frame.child(
            viewport(
                o.key("body", ""),
                body,
                body_span,
                w,
                body_h,
                tabs_y + tabs_h,
                body_span > w,
            )
            .key(o.key("mounted-body", ""))
            .on_unmount(move |s: &mut WindowState, _: &mut Tx| {
                s.ribbon_ui.retire_surface(&body_owner, true);
            }),
        );
    }
    if backstage_open {frame} else if enabled {
        bind_keys(
            frame,
            o,
            tab_hints,
            command_hints,
            m.active_tab.clone(),
            body_present,
        )
    } else {
        frame.inert().disabled(true)
    }
}
