// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Fixed, right-aligned command occurrences in the Ribbon or in the File modal.
//! Overflow is a native Kit menu, not a second registry of mutable commands.
use super::*;
use crate::ribbon::ChromeAction;
use rune_kit_core::{Menu, MenuItem};
use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Clone, Copy)]
pub(super) struct Strip {
    pub width: f32,
    pub compact: bool,
}
impl Strip {
    pub(super) fn none() -> Self {
        Self {
            width: 0.,
            compact: false,
        }
    }
}
fn item_width(c: &Control) -> f32 {
    if checkbox::is_checkbox(c) {
        return (chrome::measured(title(c)) + checkbox::LABEL_EXTRA).clamp(43.,190.);
    }
    (chrome::measured(title(c))
        + 17.
        + if c.icon.is_some() || glyph(c).is_some() {
            19.
        } else {
            0.
        })
    .clamp(34., 190.)
}
fn label_width(s: &str) -> f32 {
    (chrome::measured(s) + 10.).clamp(26., 135.)
}
pub(super) fn plan(m: &Model, w: f32, left: f32) -> Strip {
    let Some(u) = m.utilities.as_ref().filter(|u| u.visible) else {
        return Strip::none();
    };
    let mut n = 0;
    let mut full = label_width(&u.label) + 8.;
    for i in u
        .items
        .iter()
        .filter(|i| m.effectively_visible(&i.command_id))
    {
        n += 1;
        full += item_width(&m.controls[&i.command_id]) + 2.;
    }
    if n == 0 || w < 24. {
        return Strip::none();
    }
    if left + full <= w {
        return Strip {
            width: full,
            compact: false,
        };
    }
    // Keep File and a usable scrollable part of the tab row, even when the
    // translator's labels are long. Never overlay horizontal scroll chrome.
    let room = if left > 4. {
        (w - (left.min(w * 0.55)).clamp(24., 85.)).max(0.)
    } else {
        w
    };
    if room < 24. {
        return Strip::none();
    }
    Strip {
        width: (label_width(&u.label) + 24.).clamp(48., 156.).min(room),
        compact: true,
    }
}

#[derive(Clone)]
struct Occur {
    owner: Owner,
    in_file: bool,
    compact: bool,
    lease: Rc<()>,
    focused: Rc<Cell<bool>>,
}
#[derive(Clone)]
struct Open {
    at: Occur,
    ticket: Rc<()>,
    return_to: Option<String>,
}
#[derive(Default)]
pub(super) struct Local {
    mounted: RefCell<HashMap<String, Occur>>,
    open: Option<Open>,
    cycle: Rc<()>,
}
impl Local {
    fn present(&self, o: &Owner, in_file: bool, compact: bool) -> Occur {
        let mut map = self.mounted.borrow_mut();
        if let Some(at) = map
            .get(o.mount.as_ref())
            .filter(|a| a.owner.same(o) && a.in_file == in_file && a.compact == compact)
        {
            return Occur {
                owner: o.clone(),
                ..at.clone()
            };
        }
        let at = Occur {
            owner: o.clone(),
            in_file,
            compact,
            lease: Rc::new(()),
            focused: Rc::new(Cell::new(false)),
        };
        map.insert(o.mount.to_string(), at.clone());
        at
    }
    pub(super) fn prune(&mut self, root: &UiNode) {
        self.mounted.get_mut().retain(|_, a| {
            find_active(root, &a.owner.mount)
                .and_then(|n| n.ribbon.as_deref())
                .is_some_and(|m| {
                    m.generation == a.owner.generation
                        && m.backstage.as_ref().is_some_and(|b| b.open) == a.in_file
                        && m.utilities.as_ref().is_some_and(|u| {
                            u.visible
                                && u.items.iter().any(|i| m.effectively_visible(&i.command_id))
                        })
                })
        });
        // Keep the expired ticket until Rune unmounts its portal, for conditional focus return.
        if self.open.as_ref().is_some_and(|p| {
            !find_active(root, &p.at.owner.mount)
                .and_then(|n| n.ribbon.as_ref())
                .is_some_and(|m| m.generation == p.at.owner.generation)
        }) {
            self.close();
        }
    }
    pub(super) fn modal(&self) -> bool {
        self.open.as_ref().is_some_and(|p| self.current(&p.at))
    }
    fn current(&self, a: &Occur) -> bool {
        self.mounted
            .borrow()
            .get(a.owner.mount.as_ref())
            .is_some_and(|b| Rc::ptr_eq(&a.lease, &b.lease))
    }
    fn is_open(&self, a: &Occur, t: &Rc<()>) -> bool {
        self.current(a)
            && self
                .open
                .as_ref()
                .is_some_and(|p| Rc::ptr_eq(&a.lease, &p.at.lease) && Rc::ptr_eq(&p.ticket, t))
    }
    fn close(&mut self) {
        self.open = None;
        self.cycle = Rc::new(());
    }
}
fn eligible(a: &Occur, s: &WindowState) -> bool {
    a.owner.doc(s).is_some_and(|m| {
        m.backstage.as_ref().is_some_and(|b| b.open) == a.in_file
            && m.utilities.as_ref().is_some_and(|u| u.visible)
    }) && s
        .ribbon_ui
        .file_mount
        .as_deref()
        .is_none_or(|name| name == a.owner.mount.as_ref())
        && !blocked_by_app_overlay(&s.snapshot)
        && !s.shutdown.get().is_some()
        && s.ribbon_ui.utilities.current(a)
        && s.ribbon_ui.popup.is_none()
        && !s.ribbon_ui.chrome.is_customizing()
}
fn toggle(s: &mut WindowState, a: &Occur, cycle: &Rc<()>, return_to: Option<String>) {
    let local = &s.ribbon_ui.utilities;
    if !a.compact || !eligible(a, s) || !Rc::ptr_eq(cycle, &local.cycle) {
        return;
    }
    if local
        .open
        .as_ref()
        .is_some_and(|v| Rc::ptr_eq(&v.at.lease, &a.lease))
    {
        s.ribbon_ui.utilities.close();
        return;
    }
    if owner_menu::popup_open_blocked(s){return}
    // A cold editor's owner may reimport while the popover is opening.
    let Some(id) = a
        .owner
        .doc(s)
        .and_then(|m| m.utilities.as_ref().map(|u| u.id.clone()))
    else {
        return;
    };
    let Some(rev) = edit_widgets::action_revision(s, &a.owner, &id) else {
        return;
    };
    collections::cancel_current(s);
    if owner_menu::popup_open_blocked(s)||!eligible(a, s) || !a.owner.doc(s).is_some_and(|m| m.revision == rev) {
        return;
    }
    s.ribbon_ui.tips = None;
    let ticket = Rc::new(());
    let l = &mut s.ribbon_ui.utilities;
    l.cycle = ticket.clone();
    l.open = Some(Open {
        at: a.clone(),
        ticket,
        return_to,
    });
}
fn first(m: &Model) -> Option<&str> {
    let u = m.utilities.as_ref()?;
    let en = || u.items.iter().filter(|i| m.target_available(&i.command_id));
    en().find(|i| m.controls[&i.command_id].pressed)
        .or_else(|| en().next())
        .map(|i| i.id.as_str())
}
pub(super) fn initial_key(s: &WindowState, o: &Owner, id: &str) -> Option<String> {
    let at = s
        .ribbon_ui
        .utilities
        .mounted
        .borrow()
        .get(o.mount.as_ref())
        .cloned()?;
    let m = o.doc(s)?;
    let u = m.utilities.as_ref()?;
    if id == u.id {
        if at.compact {
            first(m).map(|_| o.key("utility-open", id))
        } else {
            first(m).map(|id| o.key("utility", id))
        }
    } else {
        u.items
            .iter()
            .any(|i| i.id == id)
            .then(|| o.key("utility", id))
    }
}
pub(super) fn hints(m: &Model, strip: Strip) -> Vec<Hint> {
    let Some(u) = m
        .utilities
        .as_ref()
        .filter(|u| u.visible && strip.width >= 24.)
    else {
        return vec![];
    };
    let mut h = Vec::new();
    if first(m).is_some() && !u.keytip.is_empty() {
        h.push(Hint {
            id: u.id.clone(),
            tip: u.keytip.clone(),
            route: Route::Chrome,
        });
    }
    if !strip.compact {
        h.extend(
            u.items
                .iter()
                .filter(|i| m.target_available(&i.command_id))
                .filter_map(|i| {
                    let c = &m.controls[&i.command_id];
                    (!c.keytip.is_empty()).then(|| Hint {
                        id: i.id.clone(),
                        tip: c.keytip.clone(),
                        route: Route::Chrome,
                    })
                }),
        );
    }
    h
}
pub(super) fn tip(s: &mut WindowState, o: &Owner, id: &str, tx: &mut Tx) -> bool {
    let Some(at) = s
        .ribbon_ui
        .utilities
        .mounted
        .borrow()
        .get(o.mount.as_ref())
        .cloned()
    else {
        return false;
    };
    if !at.owner.same(o) || !eligible(&at, s) {
        return false;
    }
    let Some(m) = o.doc(s).filter(|m| m.revision == o.revision) else {
        return false;
    };
    let Some(u) = m.utilities.as_ref() else {
        return false;
    };
    if id == u.id {
        if at.compact {
            let cycle = s.ribbon_ui.utilities.cycle.clone();
            toggle(
                s,
                &Occur {
                    owner: o.clone(),
                    ..at
                },
                &cycle,
                tx.focused().map(str::to_owned),
            );
        } else if let Some(k) = first(m) {
            tx.focus(o.key("utility", k), true);
        }
        true
    } else if !at.compact && u.items.iter().any(|i| i.id == id) {
        chrome::chrome_action(
            s,
            o,
            id,
            ChromeAction::UtilityInvoke {
                item_id: id.into(),
                in_file: at.in_file,
            },
        );
        true
    } else {
        false
    }
}
fn invoke(s: &mut WindowState, a: &Occur, id: &str, session: Option<&Rc<()>>, tx: &mut Tx) {
    if !eligible(a, s)
        || match session {
            Some(t) => !s.ribbon_ui.utilities.is_open(a, t),
            None => s.ribbon_ui.utilities.open.is_some(),
        }
    {
        return;
    }
    let Some(m) = a.owner.doc(s) else {
        return;
    };
    if m.utility_target(id, a.in_file).is_none() {
        return;
    }
    s.ribbon_ui.tips = None;
    chrome::chrome_action(
        s,
        &a.owner,
        id,
        ChromeAction::UtilityInvoke {
            item_id: id.into(),
            in_file: a.in_file,
        },
    );
    if let Some(t) = session {
        close(s, a, t, tx);
    }
}
fn close(s: &mut WindowState, a: &Occur, t: &Rc<()>, tx: &mut Tx) {
    let l = &mut s.ribbon_ui.utilities;
    if l.is_open(a, t) {
        let home = l.open.as_ref().and_then(|o| o.return_to.clone());
        l.close();
        if let Some(k) = home {
            tx.focus(k, true);
        }
    }
}
fn unmount(s: &mut WindowState, a: &Occur, tx: &mut Tx) {
    let l = &mut s.ribbon_ui.utilities;
    if l.current(a) {
        l.mounted.get_mut().remove(a.owner.mount.as_ref());
    }
    let open = l
        .open
        .as_ref()
        .filter(|p| Rc::ptr_eq(&p.at.lease, &a.lease));
    let prev = open.and_then(|p| p.return_to.clone());
    let owned_popup = open.is_some();
    if owned_popup {
        l.close();
    }
    if owned_popup || a.focused.replace(false) {
        if blocked_by_app_overlay(&s.snapshot) {
            return;
        }
        if let Some(m) = a
            .owner
            .doc(s)
            .filter(|m| m.backstage.as_ref().is_some_and(|b| b.open) == a.in_file)
        {
            let next = later_key(s, &a.owner, m);
            let fallback = if a.in_file {
                m.backstage
                    .as_ref()
                    .map(|b| a.owner.key("backstage-close", &b.id))
            } else {
                m.active_tab
                    .as_deref()
                    .map(|id| a.owner.key("tab", id))
                    .or_else(|| m.backstage.as_ref().map(|b| a.owner.key("open", &b.id)))
            };
            if let Some(key) = prev
                .filter(|k| !k.contains("-utility-open-") && !k.contains("-utility-entry-"))
                .or(next)
                .or(fallback)
            {
                tx.focus(key, true);
            }
        }
    }
}
fn later_key(s: &WindowState, o: &Owner, m: &Model) -> Option<String> {
    let u = m.utilities.as_ref()?;
    initial_key(s, o, &u.id)
}
fn wide_keys(row: El, o: &Owner, ids: Vec<String>) -> El {
    let keys = ids
        .into_iter()
        .map(|id| o.key("utility", &id))
        .collect::<Vec<_>>();
    row.on_key_preview(move |_: &mut WindowState, e: &KeyEvent, tx: &mut Tx| {
        if e.mods != Default::default() {
            return false;
        }
        let Some(i) = tx
            .focused()
            .and_then(|k| keys.iter().position(|v| k.rsplit('/').next() == Some(v)))
        else {
            return false;
        };
        let j = match e.key {
            Key::Left => (i + keys.len() - 1) % keys.len(),
            Key::Right => (i + 1) % keys.len(),
            Key::Home => 0,
            Key::End => keys.len() - 1,
            _ => return false,
        };
        tx.focus(keys[j].clone(), true);
        true
    })
}
pub(super) fn render(
    p: &Paint<'_>,
    strip: Strip,
    h: f32,
    in_file: bool,
    layers: &mut Vec<El>,
) -> El {
    let u = p.m.utilities.as_ref().unwrap();
    let w = strip.width;
    let t = p.palette;
    let at =
        p.s.ribbon_ui
            .utilities
            .present(&p.o, in_file, strip.compact);
    let retired = at.clone();
    let focus_at = at.clone();
    let mut row = el()
        .key(p.o.key(
            match (in_file, strip.compact) {
                (true, true) => "file-utilities-menu",
                (true, false) => "file-utilities",
                (false, true) => "utilities-menu",
                (false, false) => "utilities",
            },
            &u.id,
        ))
        .role("toolbar")
        .label(&u.label)
        .size(w, h)
        .clip_rounded(0.)
        .fill(Color::srgb(t.tab))
        .on_focus_within_change(move |s: &mut WindowState, focused, tx: &mut Tx| {
            if s.ribbon_ui.utilities.current(&focus_at) {
                focus_at.focused.set(focused);
            }
            tx.live_only();
        })
        .on_unmount(move |s: &mut WindowState, tx: &mut Tx| unmount(s, &retired, tx))
        .child(
            el().absolute(0., 3.)
                .size(1., (h - 6.).max(0.))
                .fill(Color::srgb(t.edge)),
        );
    let hh = (h - 4.).max(0.);
    if !strip.compact {
        let lw = label_width(&u.label);
        let mut group_caption = chrome::txt(&u.label, 11., 600., t.muted).size(lw, hh);
        group_caption = chrome::with_tip(group_caption, p, &u.id, lw);
        row = row.child(group_caption.absolute(5., 2.));
        let mut x = lw + 6.;
        let mut keys = Vec::new();
        for i in u
            .items
            .iter()
            .filter(|i| p.m.effectively_visible(&i.command_id))
        {
            let c = &p.m.controls[&i.command_id];
            let bw = item_width(c);
            let en = p.m.target_available(&i.command_id) && p.enabled;
            let name = title(c);
            let mut b = if checkbox::is_checkbox(c) {
                checkbox::face(p, c, p.o.key("utility", &i.id), bw, hh, en).keeps_text_selection()
            } else {
                let mut b = chrome::button(
                    p,
                    p.o.key("utility", &i.id),
                    name,
                    "",
                    bw,
                    hh,
                    en,
                    c.pressed,
                    "button",
                )
                .keeps_text_selection()
                .help_when_descendant_truncated("caption", name, None);
                if c.kind == Kind::ToggleButton {
                    b = b.checked(c.pressed);
                }
                let mut dx = 6.;
                if let Some(pic) =
                    command_symbol(c, 15., Color::srgb(if en { t.icon } else { t.muted }))
                {
                    b = b.child(pic.absolute(dx, (hh - 15.) / 2.).inert().a11y_hidden());
                    dx += 18.;
                }
                b = b.child(
                    chrome::txt(
                        name,
                        12.,
                        if c.pressed { 600. } else { 400. },
                        if !en {
                            t.muted
                        } else if c.pressed {
                            t.selected_ink
                        } else {
                            t.ink
                        },
                    )
                    .key("caption")
                    .absolute(dx, 0.)
                    .size((bw - dx - 5.).max(1.), hh)
                    .inert()
                    .a11y_hidden(),
                );
                b
            };
            if let Some(help) = &c.tooltip {
                b = b.help(help);
            }
            if en {
                let a = at.clone();
                let id = i.id.clone();
                keys.push(id.clone());
                b = b
                    .on_press(move |s: &mut WindowState, tx: &mut Tx| invoke(s, &a, &id, None, tx));
            }
            row = row.child(chrome::with_tip(b, p, &i.id, bw).absolute(x, 2.));
            x += bw + 2.;
        }
        return wide_keys(row, &p.o, keys);
    }
    let any_enabled = first(p.m).is_some();
    let open =
        p.s.ribbon_ui
            .utilities
            .open
            .as_ref()
            .filter(|v| any_enabled && Rc::ptr_eq(&v.at.lease, &at.lease));
    let name = &u.label;
    let bkey = p.o.key("utility-open", &u.id);
    let mut b = chrome::button(
        p,
        bkey.clone(),
        name,
        "",
        w - 3.,
        hh,
        p.enabled,
        false,
        "button",
    )
    .keeps_text_selection()
    .child(
        chrome::txt(name, 12., 500., t.ink)
            .key("caption")
            .absolute(6., 0.)
            .size((w - 26.).max(0.), hh)
            .inert()
            .a11y_hidden(),
    )
    .child(
        icon(&rune_kit_core::glyphs::CHEVRON_DOWN, 12.)
            .absolute((w - 20.).max(1.), (hh - 12.) / 2.)
            .color(Color::srgb(t.icon))
            .inert()
            .a11y_hidden(),
    );
    b = chrome::with_tip(b, p, &u.id, w - 3.);
    if !p.enabled || !any_enabled {
        return row.child(b.disabled(true).focusable(false).inert().absolute(2., 2.));
    }
    let ao = at.clone();
    let cycle = p.s.ribbon_ui.utilities.cycle.clone();
    let ac = at.clone();
    let close_ticket = open.map(|o| o.ticket.clone());
    let key = p.o.key("utility-popup", &u.id);
    let back = open
        .and_then(|v| v.return_to.clone())
        .unwrap_or_else(|| bkey.clone());
    let mut menu = Menu::new(&key)
        .label(name)
        .trigger(b)
        .open(open.is_some())
        .standard()
        .focus_return(back)
        .min_width(126.0_f32.min((p.window_width - 8.).max(1.)))
        .max_width(350.0_f32.min((p.window_width - 8.).max(1.)))
        .on_toggle_tx(move |s: &mut WindowState, tx: &mut Tx| {
            toggle(s, &ao, &cycle, tx.focused().map(str::to_owned))
        })
        .on_close_tx(move |s: &mut WindowState, tx: &mut Tx| {
            if let Some(t) = &close_ticket {
                close(s, &ac, t, tx);
            }
        });
    if let Some(gate) = open {
        let mut hints: Vec<_> = u
            .items
            .iter()
            .filter(|i| p.m.target_available(&i.command_id))
            .map(|i| Hint {
                id: i.id.clone(),
                tip: p.m.controls[&i.command_id].keytip.clone(),
                route: Route::Chrome,
            })
            .collect();
        disambiguate(&mut hints);
        let access_keys: HashMap<_, _> = hints
            .iter()
            .filter(|h| h.tip.chars().count() == 1)
            .map(|h| (h.id.as_str(), h.tip.chars().next().unwrap()))
            .collect();
        for i in u
            .items
            .iter()
            .filter(|i| p.m.effectively_visible(&i.command_id))
        {
            let c = &p.m.controls[&i.command_id];
            let en = p.m.target_available(&i.command_id);
            let mut item = MenuItem::new(title(c))
                .key(p.o.key("utility-entry", &i.id))
                .aria_disabled(!en)
                .close_on_select(false);
            if c.kind == Kind::ToggleButton {
                item = item.checked(c.pressed);
            }
            if let Some(help) = &c.tooltip {
                item = item.help(help);
            }
            if c.icon.is_some() {
                if let Some(pic) = command_symbol(c, 16., Color::srgb(t.icon)) {
                    item = item.lead(pic);
                }
            } else if let Some(g) = glyph(c) {
                item = item.icon(g);
            }
            // The Kit also handles unassigned-character typeahead, arrows,
            // Home/End, Escape and selection activation using its real menu.
            if let Some(&k) = access_keys.get(i.id.as_str()) {
                item = item.access_key(k);
            }
            if en {
                let am = at.clone();
                let t = gate.ticket.clone();
                let id = i.id.clone();
                item = item.on_select_tx(move |s: &mut WindowState, tx: &mut Tx| {
                    invoke(s, &am, &id, Some(&t), tx)
                });
            }
            menu = menu.item(item);
        }
    }
    let offset = layers.len();
    let trigger = menu
        .build(p.s.theme.kit(), layers)
        .size(w - 3., hh)
        .absolute(2., 2.);
    if let Some(gate) = open {
        if let Some(layer) = layers[offset..].last_mut() {
            let ac = at.clone();
            let ticket = gate.ticket.clone();
            layer.push_child(
                el().absolute(0., 0.)
                    .size(0., 0.)
                    .inert()
                    .a11y_hidden()
                    .on_unmount(move |s: &mut WindowState, tx: &mut Tx| {
                        let same = s.ribbon_ui.utilities.open.as_ref().is_some_and(|p| {
                            Rc::ptr_eq(&p.ticket, &ticket) && Rc::ptr_eq(&p.at.lease, &ac.lease)
                        });
                        if same {
                            unmount(s, &ac, tx);
                        }
                    }),
            );
        }
    }
    row.child(trigger)
}
