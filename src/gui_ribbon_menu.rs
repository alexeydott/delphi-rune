//! Root-level Rune Kit portals: actual clipping, placement, mouse aim, menu
//! navigation and focus return are handled by the same pinned widgets as the
//! bridge context menu. No XML reparsing, absolute screen offsets, or busy timer.
use super::*;
use rune_kit_core::{Menu, MenuEntry, MenuItem};

fn dismiss(s: &mut WindowState, o: &Owner) {
    if s.ribbon_ui.popup.as_ref().is_some_and(|p| p.owner.same(o)) {
        s.ribbon_ui.popup = None;
    }
}
fn item(p: &Paint<'_>, c: &Control, depth: usize, code: &str) -> MenuEntry {
    let owner = &p.o;
    let key = owner.key("entry", &c.id);
    let doc = p.m;
    let en = doc.effectively_enabled(&c.id);
    let mut entry = MenuItem::new(title(c)).key(key).aria_disabled(!en);
    if let Some(i) = glyph(c) {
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
        Kind::Separator | Kind::MenuSeparator => MenuEntry::Separator,
        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton => {
            let id = c.id.clone();
            let open =
                p.s.ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|pop| pop.owner.same(owner) && pop.path.get(depth) == Some(&id));
            // A closed Kit submenu only needs its trigger and its expand handler.
            // Build rows on the open path, not through every sibling subtree.
            let kids = if open {
                entries(p, c, depth + 1)
            } else {
                Vec::new()
            };
            let owner = owner.clone();
            MenuEntry::item(entry.submenu(kids, open).on_submenu(
                move |s: &mut WindowState, visible| {
                    if !owner.doc(s).is_some_and(|doc| doc.can_activate(&id)) {
                        return;
                    }
                    let Some(pop) = s
                        .ribbon_ui
                        .popup
                        .as_mut()
                        .filter(|pop| pop.owner.same(&owner))
                    else {
                        return;
                    };
                    pop.prefix.clear();
                    if visible {
                        if pop.path.len() >= depth {
                            pop.path.truncate(depth);
                            pop.path.push(id.clone());
                        }
                    } else if pop.path.get(depth) == Some(&id) {
                        pop.path.truncate(depth);
                    }
                },
            ))
        }
        Kind::Button | Kind::ToggleButton | Kind::Tab => {
            let owner = owner.clone();
            let id = c.id.clone();
            MenuEntry::item(entry.on_select(move |s: &mut WindowState| {
                dismiss(s, &owner);
                activate(s, &owner, &id, None);
            }))
        }
    }
}
fn entries(p: &Paint<'_>, c: &Control, depth: usize) -> Vec<MenuEntry> {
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
                    depth,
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
                    .on_select(move |s: &mut WindowState| {
                        dismiss(s, &owner);
                        activate(s, &owner, &id, Some(index));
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
    let id = c.id.clone();
    let owner = p.o.clone();
    let open =
        p.s.ribbon_ui
            .popup
            .as_ref()
            .is_some_and(|pop| pop.owner.same(&owner) && pop.id == id);
    let menu_key = owner.key("popup", &id);
    let on_toggle = owner.clone();
    let on_close = owner.clone();
    let mut menu = Menu::new(&menu_key)
        .trigger(button)
        .open(open)
        .standard()
        .focus_return(owner.key("command", &id))
        .min_width(125.)
        .max_width(310.)
        .on_toggle(move |s: &mut WindowState| toggle_menu(s, &on_toggle, &id))
        .on_close(move |s: &mut WindowState| dismiss(s, &on_close));
    if open {
        for entry in entries(p, c, 0) {
            menu = match entry {
                MenuEntry::Item(row) => menu.item(*row),
                MenuEntry::Separator => menu.separator(),
                MenuEntry::Label(t) => menu.group_label(t),
                MenuEntry::Custom(el) => menu.custom(el),
            };
        }
    }
    let at = layers.len();
    let trigger = menu.build(&p.s.nav.kit, layers).size(w, h);
    if open && p.s.ribbon_ui.popup.as_ref().is_some_and(|p| p.keytips) {
        for surface in &mut layers[at..] {
            let o = owner.clone();
            *surface = std::mem::replace(surface, el()).chain_on_key_preview(
                move |s: &mut WindowState, ev: &KeyEvent, _: &mut Tx| menu_tip(s, &o, ev),
            );
        }
    }
    let from = owner.clone();
    let removed = c.id.clone();
    trigger.on_unmount(move |s: &mut WindowState, tx: &mut Tx| {
        if s.ribbon_ui
            .popup
            .as_ref()
            .is_some_and(|p| p.owner.same(&from) && p.id == removed)
        {
            let fallback = from.doc(s).and_then(|m| m.active_tab.clone());
            s.ribbon_ui.popup = None;
            if let Some(tab) = fallback {
                focus_tab(tx, &from, &tab);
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
            .filter(|child| !separator(child) && child.enabled)
            .map(|child| {
                hint(
                    child,
                    if matches!(
                        child.kind,
                        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton
                    ) {
                        Route::Menu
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
fn menu_tip(s: &mut WindowState, o: &Owner, ev: &KeyEvent) -> bool {
    let Some(pop) = s
        .ribbon_ui
        .popup
        .as_ref()
        .filter(|p| p.owner.same(o) && p.keytips)
    else {
        return false;
    };
    let container = pop.path.last().unwrap_or(&pop.id);
    let Some(doc) = o.doc(s) else { return false };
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
            if chosen.route == Route::Menu {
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
                dismiss(s, o);
                activate(s, o, &target.0, target.1);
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
