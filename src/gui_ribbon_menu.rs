//! Root-level Rune Kit portals: actual clipping, placement, mouse aim, menu
//! navigation and focus return are handled by the same pinned widgets as the
//! bridge context menu. No XML reparsing, absolute screen offsets, or busy timer.
use super::*;
use rune_kit_core::{Menu, MenuEntry, MenuItem};

use std::rc::Rc;

#[cfg(test)]
#[path = "gui_ribbon_menu_guard_tests.rs"]
mod guard_tests;

/// A menu can open to explanatory disabled rows, but never to separators or an
/// empty list. A selection-only list becomes interactive after the owner sets items.
pub(super) fn has_entries(m: &Model, c: &Control) -> bool {
    if c.kind == Kind::DropDown {
        c.items.iter().any(|i| i.visible)
    } else {
        visible(m, &c.children).any(|n| !separator(n))
    }
}
fn is_menu(c: &Control) -> bool {
    matches!(
        c.kind,
        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton
    )
}

/// One open gesture, one token, even when the same model/anchor is closed and
/// reopened without a document revision. Level callbacks also require their full
/// parent path to remain open; a sibling menu at the same depth is not equivalent.
#[derive(Clone)]
pub(super) struct Gate {
    session: Rc<()>,
    root: Rc<str>,
    parents: Rc<[String]>,
}
impl Gate {
    fn new(pop: &Popup) -> Self {
        Self {
            session: pop.session.clone(),
            root: pop.id.as_str().into(),
            parents: Rc::from([]),
        }
    }
    pub(super) fn current(&self, local: &Local) -> bool {
        local.popup.as_ref().is_some_and(|p| self.at(p))
    }
    fn child(&self, id: &str) -> Self {
        let mut path = self.parents.to_vec();
        path.push(id.to_owned());
        Self {
            session: self.session.clone(),
            root: self.root.clone(),
            parents: path.into(),
        }
    }
    fn at(&self, pop: &Popup) -> bool {
        Rc::ptr_eq(&self.session, &pop.session)
            && pop.id == self.root.as_ref()
            && pop.path.starts_with(&self.parents)
    }
    fn change_path(&self, pop: &mut Popup, id: &str, open: bool) -> bool {
        if !self.at(pop) {
            return false;
        }
        let depth = self.parents.len();
        if (pop.path.get(depth).map(String::as_str) == Some(id)) == open {
            return false;
        }
        pop.path.truncate(depth);
        if open {
            pop.path.push(id.to_owned());
        }
        pop.prefix.clear();
        true
    }
    fn dismiss(&self, local: &mut Local) -> bool {
        if !local.popup.as_ref().is_some_and(|p| self.at(p)) {
            return false;
        }
        local.popup = None;
        true
    }
    fn select(&self, s: &mut WindowState, o: &Owner, id: &str, item: Option<usize>) -> bool {
        let parent = self
            .parents
            .last()
            .map(String::as_str)
            .unwrap_or(&self.root);
        // Keep the new popup and the new model untouched on stale callbacks.
        if !o.doc(s).is_some_and(|m| {
            m.revision == o.revision
                && m.can_activate(id)
                && m.controls.get(id).is_some_and(|c| match item {
                    Some(i) => {
                        c.id == parent
                            && c.kind == Kind::DropDown
                            && c.items.get(i).is_some_and(|v| v.visible && v.enabled)
                    }
                    None => {
                        c.parent.as_deref() == Some(parent)
                            && matches!(
                                c.kind,
                                Kind::Button | Kind::ToggleButton | Kind::Hyperlink | Kind::Tab
                            )
                    }
                })
        }) || !self.dismiss(&mut s.ribbon_ui)
        {
            return false;
        }
        activate(s, o, id, item)
    }
}
fn same_session(before: Option<&Rc<()>>, now: Option<&Popup>) -> bool {
    match (before, now) {
        (None, None) => true,
        (Some(a), Some(b)) => Rc::ptr_eq(a, &b.session),
        _ => false,
    }
}
fn item(p: &Paint<'_>, c: &Control, gate: &Gate, code: &str) -> MenuEntry {
    let owner = &p.o;
    let key = owner.key("entry", &c.id);
    let doc = p.m;
    let en = doc.effectively_enabled(&c.id) && (!is_menu(c) || has_entries(doc, c));
    let mut entry = MenuItem::new(title(c)).key(key).aria_disabled(!en);
    if c.kind == Kind::DropDown {
        if let Some(item) = c.selected_index.and_then(|i| c.items.get(i)) {
            entry = entry
                .description(&item.label)
                .help(format!("{}: {}", title(c), item.label))
                .a11y_description(&item.label);
        }
    }
    if let Some(tip) = c.tooltip.as_deref() {
        entry = entry.help(tip);
    }
    let icon_source = super::symbol_source(doc, c);
    if icon_source.icon.is_some() {
        if let Some(lead) = super::command_symbol(icon_source, 16., Color::srgb(p.palette.icon)) {
            entry = entry.lead(lead);
        }
    } else if let Some(i) = glyph(icon_source) {
        entry = entry.icon(i);
    }
    if !code.is_empty() {
        if p.s
            .ribbon_ui
            .popup
            .as_ref()
            .is_some_and(|v| v.keytips && v.owner.same(owner))
        {
            entry = entry.badge(code);
        }
        let mut chars = code.chars();
        if let Some(ch) = chars.next().filter(|_| chars.next().is_none()) {
            entry = entry.access_key(ch);
        }
    }
    if c.kind == Kind::ToggleButton {
        entry = entry.checked(c.pressed);
    }
    match c.kind {
        Kind::Label | Kind::Slider | Kind::Progress => {
            // Let the whole +/- and track fit even when the group collapsed on
            // an unusually small mount; the portal supplies its own margins.
            let w = (p.surface_width - 20.).clamp(36., 200.);
            let mut row = widgets::element(p, c, w, 26., Some(gate.clone()));
            if c.kind == Kind::Slider
                && !code.is_empty()
                && p.s
                    .ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|pop| gate.at(pop) && pop.keytips)
            {
                row = row.child(tip_badge(code, w, p.palette));
            }
            MenuEntry::Custom(row)
        }
        Kind::Separator | Kind::MenuSeparator => MenuEntry::Separator,
        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton => {
            let id = c.id.clone();
            let depth = gate.parents.len();
            let open =
                p.s.ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|pop| gate.at(pop) && pop.path.get(depth) == Some(&id));
            // Build rows on the open path, not through every sibling subtree.
            let kids = if open {
                entries(p, c, &gate.child(&id))
            } else {
                Vec::new()
            };
            let owner = owner.clone();
            let guard = gate.clone();
            MenuEntry::item(entry.submenu(kids, open).on_submenu(
                move |s: &mut WindowState, visible| {
                    let parent = guard
                        .parents
                        .last()
                        .map(String::as_str)
                        .unwrap_or(&guard.root);
                    if !owner.doc(s).is_some_and(|doc| {
                        doc.revision == owner.revision
                            && doc.can_activate(&id)
                            && doc.controls.get(&id).is_some_and(|c| {
                                c.parent.as_deref() == Some(parent) && has_entries(doc, c)
                            })
                    }) {
                        return;
                    }
                    if let Some(pop) = &mut s.ribbon_ui.popup {
                        guard.change_path(pop, &id, visible);
                    }
                },
            ))
        }
        Kind::Button | Kind::ToggleButton | Kind::Tab | Kind::Hyperlink => {
            let owner = owner.clone();
            let id = c.id.clone();
            let guard = gate.clone();
            // The Kit otherwise dismisses the root *before* on_select. Validate
            // the originating session/level first, then dismiss exactly once.
            MenuEntry::item(entry.close_on_select(false).on_select_tx(
                move |s: &mut WindowState, tx| {
                    if guard.select(s, &owner, &id, None) {
                        tx.set_keyboard_cues(false);
                    }
                },
            ))
        }
    }
}
fn entries(p: &Paint<'_>, c: &Control, gate: &Gate) -> Vec<MenuEntry> {
    let hints = level_hints(p.m, c);
    if c.kind != Kind::DropDown {
        let codes: std::collections::BTreeMap<_, _> = hints
            .iter()
            .map(|h| (h.id.as_str(), h.tip.as_str()))
            .collect();
        return visible(p.m, &c.children)
            .map(|child| {
                item(
                    p,
                    child,
                    gate,
                    codes.get(child.id.as_str()).copied().unwrap_or(""),
                )
            })
            .collect();
    }
    c.items
        .iter()
        .enumerate()
        .filter(|(_, i)| i.visible)
        .map(|(index, it)| {
            let id = c.id.clone();
            let owner = p.o.clone();
            let guard = gate.clone();
            let key = owner.key("choice", &format!("{}:{id}{}", id.len(), it.id));
            let mut choice = MenuItem::new(&it.label).key(key);
            if p.s
                .ribbon_ui
                .popup
                .as_ref()
                .is_some_and(|v| v.keytips && v.owner.same(&owner))
            {
                choice = choice.badge((index + 1).to_string());
            }
            MenuEntry::item(
                choice
                    .aria_disabled(!it.enabled)
                    .radio(c.selected_index == Some(index))
                    .close_on_select(false)
                    .on_select_tx(move |s: &mut WindowState, tx| {
                        if guard.select(s, &owner, &id, Some(index)) {
                            tx.set_keyboard_cues(false);
                        }
                    }),
            )
        })
        .collect()
}
pub(super) fn trigger(
    p: &Paint<'_>,
    c: &Control,
    button: El,
    w: f32,
    h: f32,
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    if !enabled {
        return button;
    }
    if !has_entries(p.m, c) {
        return button.disabled(true).focusable(false).inert().opacity(0.52);
    }
    let id = c.id.clone();
    let owner = p.o.clone();
    let before = p.s.ribbon_ui.popup.as_ref();
    let was = before.map(|pop| pop.session.clone());
    let gate = before
        .filter(|pop| pop.owner.same(&owner) && pop.id == id)
        .map(Gate::new);
    let menu_key = owner.key("popup", &id);
    let on_toggle = owner.clone();
    let on_close = gate.clone();
    let mut menu = Menu::new(&menu_key)
        .trigger(button)
        .open(gate.is_some())
        .standard()
        .focus_return(owner.key("command", &id))
        .min_width(125.)
        .max_width(310.)
        .on_toggle(move |s: &mut WindowState| {
            if same_session(was.as_ref(), s.ribbon_ui.popup.as_ref()) {
                toggle_menu(s, &on_toggle, &id);
            }
        })
        .on_close(move |s: &mut WindowState| {
            if let Some(g) = &on_close {
                g.dismiss(&mut s.ribbon_ui);
            }
        });
    if let Some(g) = &gate {
        for entry in entries(p, c, g) {
            menu = match entry {
                MenuEntry::Item(row) => menu.item(*row),
                MenuEntry::Separator => menu.separator(),
                MenuEntry::Label(t) => menu.group_label(t),
                MenuEntry::Custom(el) => menu.custom(el),
            };
        }
    }
    let at = layers.len();
    let trigger = menu.build(p.s.theme.kit(), layers).size(w, h);
    if let Some(g) = gate.as_ref().filter(|_| before.is_some_and(|p| p.keytips)) {
        for surface in &mut layers[at..] {
            let o = owner.clone();
            let g = g.clone();
            *surface = std::mem::replace(surface, el()).chain_on_key_preview(
                move |s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx| menu_tip(s, &o, &g, ev, tx),
            );
        }
    }
    trigger.on_unmount(move |s: &mut WindowState, tx: &mut Tx| {
        if gate.as_ref().is_some_and(|g| g.dismiss(&mut s.ribbon_ui)) {
            if let Some(tab) = owner.doc(s).and_then(|m| m.active_tab.clone()) {
                focus_tab(tx, &owner, &tab);
            }
        }
    })
}

fn level_hints(m: &Model, c: &Control) -> Vec<Hint> {
    let mut hints: Vec<Hint> = if c.kind == Kind::DropDown {
        c.items
            .iter()
            .enumerate()
            .filter(|(_, i)| i.visible && i.enabled)
            .map(|(i, x)| Hint {
                id: x.id.clone(),
                tip: (i + 1).to_string(),
                route: Route::Command,
            })
            .collect()
    } else {
        visible(m, &c.children)
            .filter(|child| {
                !separator(child)
                    && !matches!(child.kind, Kind::Label | Kind::Progress)
                    && child.enabled
                    && (!is_menu(child) || has_entries(m, child))
            })
            .map(|child| {
                hint(
                    child,
                    if matches!(
                        child.kind,
                        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton
                    ) {
                        Route::Menu
                    } else if child.kind == Kind::Slider {
                        Route::Focus
                    } else {
                        Route::Command
                    },
                )
            })
            .collect()
    };
    disambiguate(&mut hints);
    hints
}
fn menu_tip(s: &mut WindowState, o: &Owner, gate: &Gate, ev: &KeyEvent, tx: &mut Tx) -> bool {
    let Some(pop) = s
        .ribbon_ui
        .popup
        .as_ref()
        .filter(|p| gate.at(p) && p.keytips)
    else {
        return false;
    };
    let container = pop.path.last().unwrap_or(&pop.id);
    let Some(doc) = o.doc(s).filter(|m| m.revision == o.revision) else {
        return false;
    };
    let Some(c) = doc.controls.get(container) else {
        return false;
    };
    let h = level_hints(doc, c);
    if ev.key == Key::Backspace && !pop.prefix.is_empty() {
        s.ribbon_ui.popup.as_mut().unwrap().prefix.pop();
        return true;
    }
    match resolve(&h, &pop.prefix, ev) {
        Hit::Found(i) => {
            let chosen = &h[i];
            let id = chosen.id.clone();
            if chosen.route == Route::Focus {
                if let Some(p) = s.ribbon_ui.popup.as_mut() {
                    p.keytips = false;
                    p.prefix.clear();
                }
                let key = o.key("command", &id);
                tx.focus(key.clone(), true);
                tx.scroll_into_view(key);
            } else if chosen.route == Route::Menu {
                if let Some(p) = s.ribbon_ui.popup.as_mut() {
                    p.prefix.clear();
                    p.path.push(id);
                }
            } else {
                let target = if c.kind == Kind::DropDown {
                    (c.id.clone(), c.items.iter().position(|v| v.id == id))
                } else {
                    (id, None)
                };
                // The key listener is on the root portal; bind a leaf action to its actual level.
                let mut leaf = gate.clone();
                leaf.parents = pop.path.clone().into();
                leaf.select(s, o, &target.0, target.1);
            }
            true
        }
        Hit::Prefix(p) => {
            if let Some(pop) = s.ribbon_ui.popup.as_mut() {
                pop.prefix = p
            }
            true
        }
        Hit::No => {
            if matches!(ev.key, Key::Text(_)) && !ev.mods.ctrl && !ev.mods.cmd && !ev.mods.logo {
                if let Some(p) = s.ribbon_ui.popup.as_mut() {
                    p.prefix.clear();
                }
            }
            false
        }
    }
}
