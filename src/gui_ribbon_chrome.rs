// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Window-local presenters for the Quick Access Toolbar, contextual tab headers,
//! and File/Backstage. The host owns their order, selection and open state.
//! This module never opens an authored path or manufactures document history.
use super::*;
use crate::ribbon::{ChromeAction, QatPosition};
use std::rc::Rc;

#[derive(Default)]
pub(super) struct ChromeLocal {
    customize: Option<(Owner, Rc<()>)>,
}
impl ChromeLocal {
    pub(super) fn is_customizing(&self)->bool {self.customize.is_some()}
    pub(super) fn prune(&mut self, root: &UiNode) {
        let keep = self.customize.as_ref().is_some_and(|(o, _)| {
            find_active(root, &o.mount)
                .and_then(|n| n.ribbon.as_ref())
                .is_some_and(|m| {
                    m.generation == o.generation
                        && m.qat.as_ref().is_some_and(|q| q.visible)
                        && !m.backstage.as_ref().is_some_and(|v| v.open)
                })
        });
        if !keep {
            self.customize = None
        }
    }
    pub(super) fn retire(&mut self, o: &Owner) {
        if self
            .customize
            .as_ref()
            .is_some_and(|(owner, _)| owner.same(o))
        {
            self.customize = None;
        }
    }
    fn current(&self, o: &Owner, ticket: &Rc<()>) -> bool {
        self.customize
            .as_ref()
            .is_some_and(|(owner, t)| o.same(owner) && Rc::ptr_eq(ticket, t))
    }
}
const QAT_H: f32 = 28.;
pub(super) const BAND_H: f32 = 17.;

pub(super) fn chrome_action(s: &mut WindowState, o: &Owner, focus_id: &str, action: ChromeAction) -> bool {
    let available = |s: &WindowState| {
        if (matches!(&action,ChromeAction::BackstageOpen(true))&&owner_menu::popup_open_blocked(s))||
            s.shutdown.get().is_some() || blocked_by_app_overlay(&s.snapshot) || (s.ribbon_ui.utilities.modal() && !matches!(&action,ChromeAction::UtilityInvoke{..})) {
            return false;
        }
        if s.ribbon_ui.file_mount.as_deref().is_some_and(|name| name != o.mount.as_ref()) {
            return false;
        }
        let Some(m) = o.doc(s) else {
            return false;
        };
        let file = m.backstage.as_ref();
        match &action {
            ChromeAction::UtilityInvoke{item_id,in_file} => m.utility_target(item_id,*in_file).is_some(),
            ChromeAction::QatInvoke { item_id } => m.can_qat_invoke(item_id),
            ChromeAction::QatPin { .. }
            | ChromeAction::QatMove { .. }
            | ChromeAction::QatPosition { .. } => {
                !file.is_some_and(|b| b.open) && m.qat.as_ref().is_some_and(|q| q.visible)
            }
            ChromeAction::BackstageOpen(_) => {
                file.is_some_and(|b| m.effectively_visible(&b.id) && m.effectively_enabled(&b.id))
            }
            ChromeAction::BackstagePage { id } => {
                file.is_some_and(|b| b.open)
                    && m.effectively_visible(id)
                    && m.effectively_enabled(id)
            }
            ChromeAction::BackstageRecent { page_id, .. } => {
                file.is_some_and(|b| b.open && b.active_page.as_ref() == Some(page_id))
                    && m.effectively_visible(page_id)
                    && m.effectively_enabled(page_id)
            }
        }
    };
    if !available(s) {
        return false;
    }
    let Some(rev) = edit_widgets::action_revision(s, o, focus_id) else {
        return false;
    };
    let current = |s: &WindowState| available(s) && o.doc(s).is_some_and(|m| m.revision == rev);
    if !current(s) {
        return false;
    }
    // Keyboard navigation can leave the pointer over an inline gallery. End its
    // preview BEFORE the old view goes away; do not act on a document replaced
    // by a reentrant Cancel or an unrelated FMX edit callback.
    collections::cancel_current(s);
    if !current(s) {
        return false;
    }
    s.flush_edits();
    if !current(s) {
        return false;
    }
    let receipt = s
        .client
        .ribbon_chrome(o.stamp, &o.mount, o.generation, rev, action);
    s.refresh();
    // A reentrant owner may have selected a different page or reimported the
    // document. Do not steal focus or seed a transient into the replacement.
    receipt.is_ok_and(|after| o.doc(s).is_some_and(|m| m.revision == after))
}
pub(super) fn txt(s: &str, size: f32, weight: f32, ink: u32) -> El {
    text(s)
        .font(rune::TextStyle::new(size, weight))
        .color(Color::srgb(ink))
        .align_y(rune::Align::Center)
        .truncate()
}
pub(super) fn measured(s: &str) -> f32 {
    s.chars()
        .take(35)
        .map(|c| if u32::from(c) >= 0x2e80 { 13. } else { 7. })
        .sum::<f32>()
}
pub(super) fn button(
    p: &Paint<'_>,
    key: String,
    label: &str,
    caption: &str,
    w: f32,
    h: f32,
    en: bool,
    selected: bool,
    role: &'static str,
) -> El {
    let t = p.palette;
    let enabled = p.enabled && en && w >= 1. && h >= 1.;
    let mut b = el()
        .key(key)
        .size(w.max(0.), h.max(0.))
        .role(role)
        .label(label)
        .radius(3.)
        .clip_rounded(3.)
        .focusable(enabled)
        .disabled(!enabled)
        .focus_ring(2., 0., Color::srgb(t.focus))
        .fill(Color::srgb(if selected { t.selected } else { t.panel }))
        .help_when_descendant_truncated("caption", label, None);
    if !caption.is_empty() {
        b = b.child(
            txt(
                caption,
                12.,
                if selected { 600. } else { 400. },
                if !enabled {
                    t.muted
                } else if selected {
                    t.selected_ink
                } else {
                    t.ink
                },
            )
            .key("caption")
            .absolute(5., 0.)
            .size((w - 10.).max(0.), h),
        );
    }
    if enabled {
        b.cursor(Cursor::Pointer)
            .press_on_return()
            .hover_fill(Color::srgb(t.hover))
            .press_fill(Color::srgb(t.press))
    } else {
        b.inert()
    }
}
fn action_button(
    p: &Paint<'_>,
    part: &str,
    id: &str,
    label: &str,
    caption: &str,
    w: f32,
    h: f32,
    en: bool,
    selected: bool,
    role: &'static str,
    action: ChromeAction,
) -> El {
    let b = button(
        p,
        p.o.key(part, id),
        label,
        caption,
        w,
        h,
        en,
        selected,
        role,
    );
    bind_action(b, p, id, en, action)
}
fn bind_action(b: El, p: &Paint<'_>, id: &str, en: bool, action: ChromeAction) -> El {
    if !p.enabled || !en {
        return b;
    }
    let owner = p.o.clone();
    let id = id.to_owned();
    b.on_press(move |s: &mut WindowState, _: &mut Tx| {
        s.ribbon_ui.tips = None;
        chrome_action(s, &owner, &id, action.clone());
    })
}
pub(super) fn file(m: &Model) -> Option<&Control> {
    let id = &m.backstage.as_ref()?.id;
    m.controls.get(id).filter(|c| c.visible).map(AsRef::as_ref)
}
pub(super) fn file_width(m: &Model) -> f32 {
    file(m).map_or(0., |c| (measured(title(c)) + 20.).clamp(48., 150.) + 2.)
}
pub(super) fn qat_height(m: &Model, w: f32, h: f32) -> f32 {
    if w < 38. || !m.qat.as_ref().is_some_and(|q| q.visible) {
        return 0.;
    }
    // A standalone QAT may occupy an ordinary 24-28 DIP toolbar. With tabs
    // or File, never cover their only usable hit row.
    let header = file(m).is_some() || m.tabs.iter().any(|id| m.effectively_visible(id)) || utilities::plan(m,w,0.).width>0.;
    if header && h < QAT_H + TABS || h < 22. {
        0.
    } else {
        h.min(QAT_H)
    }
}
pub(super) fn is_above(m: &Model) -> bool {
    m.qat
        .as_ref()
        .is_some_and(|q| q.position == QatPosition::Above)
}
pub(super) fn band(m: &Model, available: f32) -> f32 {
    if available >= TABS + BAND_H + 6.
        && m.context_groups.iter().any(|id| {
            m.effectively_visible(id)
                && m.controls
                    .get(id)
                    .is_some_and(|g| g.children.iter().any(|s| m.effectively_visible(s)))
        })
    {
        BAND_H
    } else {
        0.
    }
}
pub(super) fn group_for<'a>(m: &'a Model, tab: &Control) -> Option<&'a Control> {
    tab.parent
        .as_ref()
        .and_then(|k| m.controls.get(k))
        .filter(|n| n.kind == Kind::ContextGroup)
        .map(AsRef::as_ref)
}
pub(super) fn group_band(p: &Paint<'_>, g: &Control, x: f32, w: f32, h: f32) -> El {
    let t = p.palette;
    el().key(p.o.key("context", &g.id))
        .absolute(x, 0.)
        .size(w, h)
        .clip_rounded(0.)
        .role("group")
        .label(title(g))
        .fill(Color::srgb(t.panel))
        .child(
            txt(&g.label, 11., 600., t.ink)
                .absolute(5., 1.)
                .size((w - 10.).max(0.), (h - 2.).max(0.)),
        )
        .child(
            el().absolute(0., 0.)
                .size(w, 2.)
                .fill(t.authored(g.accent.as_deref(), Color::srgb(t.focus))),
        )
}
pub(super) fn add_hints(m: &Model, qat_shown: bool, tips: &mut Vec<Hint>) {
    if let Some(b) = file(m).filter(|b| m.effectively_enabled(&b.id)) {
        tips.push(hint(b, Route::Chrome));
    }
    if qat_shown {
        if let Some(q) = m.qat.as_ref().filter(|q| q.visible) {
            for (i, pin) in q
                .items
                .iter()
                .filter(|i| i.pinned && m.effectively_visible(&i.command_id))
                .take(9)
                .enumerate()
            {
                if m.target_available(&pin.command_id) {
                    tips.push(Hint {
                        id: pin.id.clone(),
                        tip: (i + 1).to_string(),
                        route: Route::Chrome,
                    });
                }
            }
        }
    }
}
pub(super) fn tip_action(s: &mut WindowState, o: &Owner, id: &str, tx: &mut Tx) {
    if utilities::tip(s,o,id,tx){return;}
    let Some(m) = o.doc(s) else { return };
    let (a, part) = if m.backstage.as_ref().is_some_and(|b| b.id == id && !b.open) {
        (ChromeAction::BackstageOpen(true), "open")
    } else if m.can_qat_invoke(id) {
        (
            ChromeAction::QatInvoke {
                item_id: id.to_owned(),
            },
            "command",
        )
    } else {
        return;
    };
    let k = o.key(part, id);
    tx.scroll_into_view(k);
    chrome_action(s, o, id, a);
}
pub(super) fn with_tip(mut b: El, p: &Paint<'_>, id: &str, w: f32) -> El {
    if p.tips.is_some_and(|q| q.scope == Scope::Tabs) {
        if let Some(tip) = p.badges.get(id) {
            b = b.child(tip_badge(tip, w, p.palette).inert().a11y_hidden());
        }
    }
    b
}
pub(super) fn file_button(p: &Paint<'_>, c: &Control, w: f32, h: f32) -> El {
    let b = action_button(
        p,
        "open",
        &c.id,
        title(c),
        title(c),
        w,
        h,
        c.enabled,
        false,
        "button",
        ChromeAction::BackstageOpen(true),
    );
    with_tip(b, p, &c.id, w)
}
pub(super) fn qat(p: &Paint<'_>, w: f32, y: f32, h: f32) -> El {
    let q = p.m.qat.as_ref().expect("visible qat");
    let t = p.palette;
    let mut bar = el()
        .key(p.o.key("qat", &q.id))
        .absolute(0., y)
        .size(w, h)
        .clip_rounded(0.)
        .role("toolbar")
        .label(if q.label.is_empty() {
            "Quick Access Toolbar"
        } else {
            q.label.as_str()
        })
        .fill(Color::srgb(t.panel));
    let end = 29.;
    let usable = (w - end - 3.).max(0.);
    let plans: Vec<_> = q
        .items
        .iter()
        .filter(|it| it.pinned && p.m.effectively_visible(&it.command_id))
        .filter_map(|pin| {
            let c = p.m.controls.get(&pin.command_id)?;
            let en = p.m.target_available(&pin.command_id);
            let sym = command_symbol(c, 15., Color::srgb(if en { t.icon } else { t.muted }));
            let bw = if checkbox::is_checkbox(c) {
                (measured(title(c)) + checkbox::LABEL_EXTRA).clamp(43., 122.)
            } else if sym.is_some() {
                28.
            } else {
                (measured(title(c)) + 12.).clamp(43., 122.)
            };
            Some((pin, c, en, sym, bw))
        })
        .collect();
    let span = 1. + plans.iter().map(|plan| plan.4 + 3.).sum::<f32>();
    let overflow = span > usable;
    // Keep an operable 22-DIP hit box. In a short QAT, the scroll viewport
    // remains keyboard + wheel accessible; its persistent Customize button also
    // reaches every candidate independently of horizontal clipping.
    let mut row = el();
    let mut x = 1.;
    for (pin, c, en, sym, bw) in plans {
        let action = ChromeAction::QatInvoke { item_id: pin.id.clone() };
        let mut b = if checkbox::is_checkbox(c) {
            bind_action(
                checkbox::face(p, c, p.o.key("command", &pin.id), bw, h-4., en),
                p, &pin.id, en, action,
            )
        } else {
            action_button(
                p,
                "command",
                &pin.id,
                title(c),
                if sym.is_some() { "" } else { title(c) },
                bw,
                h - 4.,
                en,
                c.pressed,
                "button",
                action,
            )
        };
        if let Some(pic) = sym {
            b = b
                .child(pic.absolute((bw - 15.) / 2., (h - 4. - 15.) / 2.))
                .help(title(c));
        }
        if c.kind == Kind::ToggleButton && !checkbox::is_checkbox(c) {
            b = b.checked(c.pressed);
        }
        row = row.child(with_tip(b, p, &pin.id, bw).absolute(x, 2.));
        x += bw + 3.;
    }
    let viewport = el()
        .key(p.o.key("qat-scroll", &q.id))
        .absolute(0., 0.)
        .size(usable, h)
        .clip_rounded(0.)
        .scroll_x()
        .scroll_x_wheel(true)
        .child(row.size(span.max(usable), h).min_w(span.max(usable)));
    let viewport = if overflow {
        viewport.help("Scroll to more Quick Access commands")
    } else {
        viewport
    };
    bar = bar.child(viewport);
    let en = p.enabled && q.visible;
    let mut customize = button(
        p,
        p.o.key("open", &q.id),
        "Customize Quick Access Toolbar",
        "",
        end - 2.,
        h - 4.,
        en,
        false,
        "button",
    )
    .help("Customize Quick Access Toolbar")
    .child(
        icon(&rune_kit_core::glyphs::CHEVRON_DOWN, 14.)
            .color(Color::srgb(t.icon))
            .absolute(6., (h - 18.) / 2.),
    );
    if en {
        let o = p.o.clone();
        let id = q.id.clone();
        customize = customize.on_press(move |s: &mut WindowState, _: &mut Tx| {
            if owner_menu::popup_open_blocked(s)||!o.doc(s).is_some_and(|m| {
                m.qat.as_ref().is_some_and(|q| q.id == id && q.visible)
                    && !m.backstage.as_ref().is_some_and(|b| b.open)
            }) || blocked_by_app_overlay(&s.snapshot)
            {
                return;
            }
            let Some(rev) = edit_widgets::action_revision(s, &o, &id) else {
                return;
            };
            if !o.doc(s).is_some_and(|m| m.revision == rev) {
                return;
            }
            collections::cancel_current(s);
            if owner_menu::popup_open_blocked(s)||s.shutdown.get().is_some()
                || blocked_by_app_overlay(&s.snapshot)
                || !o.doc(s).is_some_and(|m| m.revision == rev)
            {
                return;
            }
            s.ribbon_ui.tips = None;
            s.ribbon_ui.popup = None;
            s.ribbon_ui.chrome.customize = Some((o.clone(), Rc::new(())));
        });
    }
    let leaving = p.o.clone();
    bar.child(customize.absolute(w - end, 2.))
        .child(
            el().absolute(0., h - 1.)
                .size(w, 1.)
                .fill(Color::srgb(t.edge)),
        )
        .on_unmount(move |s: &mut WindowState, _: &mut Tx| s.ribbon_ui.chrome.retire(&leaving))
}

fn scoped_qat_button(
    p: &Paint<'_>,
    ticket: &Rc<()>,
    part: &str,
    id: &str,
    label: &str,
    caption: &str,
    w: f32,
    h: f32,
    en: bool,
    action: ChromeAction,
) -> El {
    let b = button(
        p,
        p.o.key(part, id),
        label,
        caption,
        w,
        h,
        en,
        false,
        "button",
    )
    .help(label);
    if !en || !p.enabled {
        return b;
    }
    let owner = p.o.clone();
    let guard = ticket.clone();
    let focus_id = id.to_owned();
    b.on_press(move |s: &mut WindowState, _: &mut Tx| {
        if s.ribbon_ui.chrome.current(&owner, &guard) {
            chrome_action(s, &owner, &focus_id, action.clone());
        }
    })
}
fn close_custom(s: &mut WindowState, o: &Owner, ticket: &Rc<()>, tx: &mut Tx) {
    if s.ribbon_ui.chrome.current(o, ticket) {
        s.ribbon_ui.chrome.customize = None;
        if let Some(q) = o.doc(s).and_then(|m| m.qat.as_ref()) {
            tx.focus(o.key("open", &q.id), true);
        }
    }
}
pub(super) fn customization(p: &Paint<'_>, layers: &mut Vec<El>) {
    let Some((owner, ticket)) =
        p.s.ribbon_ui
            .chrome
            .customize
            .as_ref()
            .filter(|(o, _)| o.same(&p.o))
    else {
        return;
    };
    let Some(q) = p.m.qat.as_ref() else { return };
    if !p.enabled
        || !q.visible
        || p.window_width < 65.
        || p.window_height < 65.
        || blocked_by_app_overlay(&p.s.snapshot)
    {
        return;
    }
    let w = (p.window_width - 8.).clamp(60., 460.);
    let h = (p.window_height - 8.).clamp(60., 420.);
    let t = p.palette;
    let o = owner.clone();
    let gate = ticket.clone();
    let mut surface = el()
        .key(p.o.key("qat-dialog", &q.id))
        .role("dialog")
        .label("Customize Quick Access Toolbar")
        .absolute((p.window_width - w) / 2., (p.window_height - h) / 2.)
        .size(w, h)
        .clip_rounded(6.)
        .radius(6.)
        .fill(Color::srgb(t.panel))
        .border(1., Color::srgb(t.edge))
        .focus_return(p.o.key("open", &q.id))
        .modal_tx(true, move |s: &mut WindowState, tx: &mut Tx| {
            close_custom(s, &o, &gate, tx)
        });
    let close_w = (w * 0.25).clamp(32., 70.);
    let close = button(
        p,
        p.o.key("qat-done", &q.id),
        "Done",
        "Done",
        close_w,
        24.,
        true,
        false,
        "button",
    );
    let o = p.o.clone();
    let gate = ticket.clone();
    let close =
        close.on_press(move |s: &mut WindowState, tx: &mut Tx| close_custom(s, &o, &gate, tx));
    surface = surface
        .child(
            txt("Customize Quick Access Toolbar", 14., 600., t.ink)
                .absolute(9., 3.)
                .size((w - close_w - 15.).max(0.), 26.),
        )
        .child(close.absolute(w - close_w - 4., 4.));
    let entries: Vec<_> = q
        .items
        .iter()
        .filter(|it| p.m.effectively_visible(&it.command_id))
        .collect();
    let strip = rune_kit_core::ScrollBarStyle::windows(p.s.theme.kit()).strip();
    let row_h = 31.;
    let vp_h = (h - 66.).max(0.);
    let span = entries.len() as f32 * row_h;
    let scrollbar = span > vp_h;
    let available = w - 12. - if scrollbar { strip } else { 0. };
    let small = (available / 5.).clamp(12., 32.);
    let text_w = (available - small * 2. - 6.).max(1.);
    let mut list = el().size((w - 8.).max(0.), span.max(vp_h));
    for (i, pin) in entries.iter().enumerate() {
        let c = &p.m.controls[&pin.command_id];
        let ttl = title(c);
        let yy = i as f32 * row_h;
        let label = format!("{} {}", if pin.pinned { "Unpin" } else { "Pin" }, ttl);
        let pin_b = scoped_qat_button(
            p,
            ticket,
            "qat-pin",
            &pin.id,
            &label,
            &format!("{} {}", if pin.pinned { "✓" } else { "+" }, ttl),
            text_w,
            27.,
            true,
            ChromeAction::QatPin {
                item_id: pin.id.clone(),
                pinned: !pin.pinned,
            },
        )
        .checked(pin.pinned);
        let up = scoped_qat_button(
            p,
            ticket,
            "qat-earlier",
            &pin.id,
            &format!("Move {ttl} earlier"),
            "↑",
            small,
            27.,
            i > 0,
            ChromeAction::QatMove {
                item_id: pin.id.clone(),
                before_id: i.checked_sub(1).map(|k| entries[k].id.clone()),
            },
        );
        let down = scoped_qat_button(
            p,
            ticket,
            "qat-later",
            &pin.id,
            &format!("Move {ttl} later"),
            "↓",
            small,
            27.,
            i + 1 < entries.len(),
            ChromeAction::QatMove {
                item_id: pin.id.clone(),
                before_id: entries.get(i + 2).map(|n| n.id.clone()),
            },
        );
        list = list
            .child(pin_b.absolute(2., yy + 2.))
            .child(up.absolute(text_w + 4., yy + 2.))
            .child(down.absolute(text_w + small + 6., yy + 2.));
    }
    if vp_h >= 20. {
        let v = el()
            .key(p.o.key("qat-candidates", &q.id))
            .absolute(4., 33.)
            .size(w - 8., vp_h)
            .scroll(rune::ScrollSpec::default())
            .clip_rounded(0.)
            .child(list);
        surface = surface.child(if scrollbar {
            super::super::view::scroll_chrome(v, None, p.s.theme.kit(), true)
        } else {
            v
        });
    }
    if h >= 64. {
        let (position, label) = if q.position == QatPosition::Above {
            (QatPosition::Below, "Show Quick Access Toolbar below Ribbon")
        } else {
            (QatPosition::Above, "Show Quick Access Toolbar above Ribbon")
        };
        surface = surface.child(
            scoped_qat_button(
                p,
                ticket,
                "qat-position",
                &q.id,
                label,
                label,
                w - 8.,
                25.,
                true,
                ChromeAction::QatPosition { position },
            )
            .absolute(4., h - 29.),
        );
    }
    layers.push(surface);
}

// Store no selected page or MRU shadow. After every input, the next view reads
// back the authoritative, versioned model; an owner may reimport in its callback.
fn backstage_close(p: &Paint<'_>, id: &str, w: f32) -> El {
    let owner = p.o.clone();
    let b_id = id.to_owned();
    button(
        p,
        p.o.key("backstage-close", id),
        "Back to document",
        "‹ Back",
        w,
        29.,
        true,
        false,
        "button",
    )
    .help("Back to document (Esc)")
    .on_press(move |s: &mut WindowState, tx: &mut Tx| {
        if chrome_action(s, &owner, &b_id, ChromeAction::BackstageOpen(false)) {
            tx.focus(owner.key("open", &b_id), true);
        }
    })
}
fn page_button(p: &Paint<'_>, pg: &Control, en: bool, selected: bool, w: f32) -> El {
    let o = p.o.clone();
    let id = pg.id.clone();
    let b = button(
        p,
        p.o.key("backstage-page", &id),
        title(pg),
        title(pg),
        w,
        30.,
        en,
        selected,
        "tab",
    )
    .a11y_selected(selected);
    if !en || !p.enabled {
        return b;
    }
    b.on_press(move |s: &mut WindowState, _: &mut Tx| {
        chrome_action(s, &o, &id, ChromeAction::BackstagePage { id: id.clone() });
    })
}
fn page_keys(view: El, p: &Paint<'_>, ids: Vec<String>, vertical: bool) -> El {
    let o = p.o.clone();
    let keys: Vec<_> = ids.iter().map(|id| o.key("backstage-page", id)).collect();
    view.on_key_preview(move |s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx| {
        if ev.mods != Default::default() || ids.is_empty() {
            return false;
        }
        let Some(i) = tx
            .focused()
            .and_then(|f| keys.iter().position(|k| f.split('/').any(|part| part == k)))
        else {
            return false;
        };
        let j = match ev.key {
            Key::Home => 0,
            Key::End => ids.len() - 1,
            Key::Up if vertical => (i + ids.len() - 1) % ids.len(),
            Key::Left if !vertical => (i + ids.len() - 1) % ids.len(),
            Key::Down if vertical => (i + 1) % ids.len(),
            Key::Right if !vertical => (i + 1) % ids.len(),
            _ => return false,
        };
        let id = &ids[j];
        if chrome_action(s, &o, id, ChromeAction::BackstagePage { id: id.clone() }) {
            tx.focus(keys[j].clone(), true);
            tx.scroll_into_view(keys[j].clone());
        }
        true
    })
}
fn content_lines<'a>(m: &'a Model, ids: &'a [String], out: &mut Vec<(&'a Control, bool)>) {
    for c in visible(m, ids) {
        if c.kind == Kind::Group {
            out.push((c, true));
            content_lines(m, &c.children, out);
        } else {
            out.push((c, false));
        }
    }
}
pub(super) fn file_strip(m:&Model,w:f32)->utilities::Strip{
    let Some(b)=m.backstage.as_ref().filter(|b|b.open)else{return utilities::Strip::none()};
    let left=m.controls.get(&b.id).map_or(w,|c|(w/3.).clamp(44.,94.)+16.+measured(title(c)).clamp(34.,130.));
    utilities::plan(m,w,left)
}
pub(super) fn backstage(p: &Paint<'_>,strip:utilities::Strip,file_hints:&[Hint], layers: &mut Vec<El>) -> bool {
    let Some(b) = p.m.backstage.as_ref().filter(|b| b.open) else {
        return false;
    };
    if !p.enabled
        || p.s.ribbon_ui.file_mount.as_deref() != Some(p.o.mount.as_ref())
        || blocked_by_app_overlay(&p.s.snapshot)
        || !p.m.effectively_visible(&b.id)
        || !p.m.effectively_enabled(&b.id)
    {
        return false;
    }
    let w = p.window_width;
    let h = p.window_height;
    if w < 48. || h < 36. {
        return false;
    }
    let t = p.palette;
    let root = &p.m.controls[&b.id];
    let owner = p.o.clone();
    let root_id = b.id.clone();
    let mut pane = el()
        .key(p.o.key("backstage", &b.id))
        .role("dialog")
        .label(title(root))
        .absolute(0., 0.)
        .size(w, h)
        .fill(Color::srgb(t.window))
        .clip_rounded(0.)
        .focus_return(p.o.key("open", &b.id))
        .modal_tx(false, move |s: &mut WindowState, tx: &mut Tx| {
            if chrome_action(s, &owner, &root_id, ChromeAction::BackstageOpen(false)) {
                tx.focus(owner.key("open", &root_id), true);
            }
        });
    let hdr = 34.;
    let back_w = (w / 3.).clamp(44., 94.);
    let mut utility_layers=Vec::new();
    pane = pane
        .child(el().absolute(0., 0.).size(w, hdr).fill(Color::srgb(t.tab)))
        .child(backstage_close(p, &b.id, back_w).absolute(3., 2.))
        .child(
            txt(title(root), 16., 650., t.ink)
                .absolute(back_w + 12., 0.)
                .size((w - strip.width - back_w - 16.).max(0.), hdr),
        );
    if strip.width>=24. {
        pane=pane.child(utilities::render(p,strip,hdr,true,&mut utility_layers).absolute(w-strip.width,0.));
        if !file_hints.is_empty(){pane=bind_keys(pane,p.o.clone(),file_hints.to_vec(),vec![],None,false);}
    }
    let vertical = w >= 430.;
    let nav_w = if vertical {
        (w * 0.23).clamp(136., 228.)
    } else {
        w
    };
    let nav_h = if vertical {
        (h - hdr).max(0.)
    } else {
        (h - hdr).clamp(0., 38.)
    };
    let mut inner = el();
    let mut offset = 2.;
    let mut enabled_pages = Vec::new();
    for pg in visible(p.m, &b.pages) {
        let en = p.m.effectively_enabled(&pg.id);
        let pw = if vertical {
            (nav_w - 18.).max(0.)
        } else {
            (measured(title(pg)) + 22.).clamp(65., 160.)
        };
        let pg_btn = page_button(p, pg, en, b.active_page.as_deref() == Some(&pg.id), pw);
        if en {
            enabled_pages.push(pg.id.clone());
        }
        inner = inner.child(if vertical {
            pg_btn.absolute(3., offset)
        } else {
            pg_btn.absolute(offset, 2.)
        });
        offset += if vertical { 33. } else { pw + 3. };
    }
    if nav_h >= 22. {
        let nav = el()
            .key(p.o.key("backstage-nav", &b.id))
            .role("tablist")
            .label("File pages")
            .absolute(0., hdr)
            .size(nav_w, nav_h)
            .clip_rounded(0.)
            .fill(Color::srgb(t.tab));
        let nav = if vertical {
            nav.scroll(rune::ScrollSpec::default())
                .child(inner.size(nav_w, offset.max(nav_h)))
        } else {
            nav.scroll_x()
                .scroll_x_wheel(true)
                .child(inner.size(offset.max(nav_w), nav_h))
        };
        let nav = if vertical && offset > nav_h {
            super::super::view::scroll_chrome(nav, None, p.s.theme.kit(), true)
        } else {
            nav
        };
        pane = pane.child(page_keys(nav, p, enabled_pages, vertical));
    }
    let cx = if vertical { nav_w } else { 0. };
    let cy = if vertical { hdr } else { hdr + nav_h };
    let cw = (w - cx).max(0.);
    let ch = (h - cy).max(0.);
    let mut inner_layers = Vec::new();
    if cw >= 28. && ch >= 22. {
        if let Some(pg) = b
            .active_page
            .as_ref()
            .and_then(|id| p.m.controls.get(id))
            .filter(|n| n.visible && n.enabled)
        {
            let mut rows = Vec::new();
            content_lines(p.m, &pg.children, &mut rows);
            let strip = rune_kit_core::ScrollBarStyle::windows(p.s.theme.kit()).strip();
            let lane = (cw - 18. - strip).max(1.);
            let mut contents = el()
                .role("tabpanel")
                .label(title(pg))
                .key(p.o.key("backstage-content", &pg.id));
            contents = contents.child(
                txt(title(pg), 18., 650., t.ink)
                    .absolute(7., 3.)
                    .size(lane, 30.),
            );
            let mut yy = 37.;
            for (c, is_group) in rows {
                if is_group || c.kind == Kind::Label {
                    contents = contents.child(
                        txt(if is_group { &c.label } else { title(c) }, 13., 600., t.muted)
                            .absolute(8., yy)
                            .size(lane, 23.),
                    );
                    yy += 24.;
                } else if separator(c) {
                    contents = contents.child(
                        el().absolute(8., yy + 4.)
                            .size(lane, 1.)
                            .fill(Color::srgb(t.edge)),
                    );
                    yy += 10.;
                } else {
                    contents = contents.child(
                        p.cmd(c, lane.min(390.), 30., Face::Normal, &mut inner_layers)
                            .absolute(8., yy),
                    );
                    yy += 34.;
                }
            }
            if pg.recent {
                let label = pg
                    .recent_label
                    .as_deref()
                    .filter(|z| !z.is_empty())
                    .unwrap_or("Recent");
                let rw = if pg.recent_width > 0 {
                    lane.min(f32::from(pg.recent_width))
                } else {
                    lane
                };
                contents = contents.child(
                    txt(label, 14., 600., t.ink)
                        .absolute(8., yy + 4.)
                        .size(lane, 23.),
                );
                yy += 30.;
                let mut count = 0;
                if let Some(list) = pg.collection.as_ref() {
                    for item in list.entries.iter().filter(|r| r.visible) {
                        count += 1;
                        let row = action_button(
                            p,
                            "backstage-recent",
                            &item.id,
                            &item.label,
                            &item.label,
                            rw,
                            29.,
                            item.enabled,
                            false,
                            "button",
                            ChromeAction::BackstageRecent {
                                page_id: pg.id.clone(),
                                item_id: item.id.clone(),
                            },
                        );
                        contents = contents.child(row.absolute(8., yy));
                        yy += 32.;
                    }
                }
                if count == 0 {
                    contents = contents.child(
                        txt("No recent items", 12., 400., t.muted)
                            .absolute(8., yy)
                            .size(lane, 24.),
                    );
                    yy += 26.;
                }
            }
            let v = el()
                .key(p.o.key("backstage-scroll", &pg.id))
                .absolute(cx, cy)
                .size(cw, ch)
                .clip_rounded(0.)
                .scroll(rune::ScrollSpec::default())
                .child(contents.size(cw, yy.max(ch)));
            pane = pane.child(if yy > ch {
                super::super::view::scroll_chrome(v, None, p.s.theme.kit(), true)
            } else {
                v
            });
        } else {
            pane = pane.child(
                txt("No available pages", 13., 400., t.muted)
                    .absolute(cx + 7., cy + 4.)
                    .size((cw - 10.).max(0.), 27.),
            );
        }
    }
    layers.push(pane);
    layers.extend(inner_layers);
    layers.extend(utility_layers);
    true
}
