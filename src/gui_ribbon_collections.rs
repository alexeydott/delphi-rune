// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Color palette, grouped gallery and newest-first Undo collections.
//! Only a user gesture can call Delphi. Painting reads immutable cached assets.
//! Preview/cancel are transient; a commit pays the same owner revision fence as editors.
use super::*;
use crate::ribbon::{CollectionEntry, CompoundChoice as Choice, CompoundPhase as Phase};
use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::{Rc, Weak};
#[path = "gui_ribbon_collection_plan.rs"]
mod plan;
use plan::Plan;
#[path = "gui_ribbon_collection_view.rs"]
mod visual;
pub(super) use visual::{panel, trigger};
#[cfg(test)]
#[path = "gui_ribbon_collection_tests.rs"]
mod tests;

pub(super) fn is_kind(k: Kind) -> bool {
    matches!(k, Kind::ColorPalette | Kind::Gallery | Kind::UndoList)
}
pub(super) fn presentable(m: &Model, c: &Control) -> bool {
    c.collection.as_ref().is_some_and(|v| {
        v.default_command
            || v.entries.iter().any(|i| i.visible)
            || v.automatic_label.is_some()
            || v.none_label.is_some()
            || v.other_label.is_some()
            || v.resource_ref.is_some()
    }) || visible(m, &c.children).any(|s| !separator(s))
}
#[derive(Clone)]
enum Site {
    Inline(Rc<()>),
    Group(menu::Gate, Rc<()>),
    Panel(menu::Gate, Rc<()>),
}
#[derive(Clone)]
struct Address {
    o: Owner,
    id: String,
    site: Site,
}
impl Address {
    fn eq(&self, b: &Self) -> bool {
        self.o.same(&b.o)
            && self.o.revision == b.o.revision
            && self.id == b.id
            && match (&self.site, &b.site) {
                (Site::Inline(a), Site::Inline(b)) => Rc::ptr_eq(a, b),
                (Site::Panel(ga, a), Site::Panel(gb, b))
                | (Site::Group(ga, a), Site::Group(gb, b)) => ga.same_scope(gb) && Rc::ptr_eq(a, b),
                _ => false,
            }
    }
    fn scoped(&self, s: &WindowState) -> bool {
        if blocked_by_app_overlay(&s.snapshot) {
            return false;
        }
        match &self.site {
            Site::Group(g, t) => {
                g.current(&s.ribbon_ui)
                    && self
                        .o
                        .doc(s)
                        .and_then(|m| m.controls.get(&self.id))
                        .is_some_and(|c| {
                            s.ribbon_ui.popup.as_ref().is_some_and(|p| {
                                Rc::ptr_eq(&p.level_session, t)
                                    && c.parent.as_ref() == Some(p.path.last().unwrap_or(&p.id))
                            })
                        })
            }
            Site::Panel(g, t) => {
                g.current(&s.ribbon_ui)
                    && s.ribbon_ui.popup.as_ref().is_some_and(|p| {
                        Rc::ptr_eq(&p.level_session, t)
                            && p.path.last().unwrap_or(&p.id) == &self.id
                    })
            }
            Site::Inline(t) => {
                s.ribbon_ui.popup.is_none()
                    && s.ribbon_ui
                        .collections
                        .inline
                        .borrow()
                        .get(&self.o.key("inline", &self.id))
                        .is_some_and(|(_, token)| Rc::ptr_eq(token, t))
            }
        }
    }
    fn doc<'a>(&self, s: &'a WindowState) -> Option<&'a Model> {
        self.scoped(s).then_some(())?;
        self.o
            .doc(s)
            .filter(|m| m.revision == self.o.revision && m.can_activate(&self.id))
    }
    fn compound(
        &self,
        s: &mut WindowState,
        rev: u64,
        ch: Choice,
        phase: Phase,
    ) -> Result<u64, crate::Code> {
        let res = s.client.ribbon_compound(
            self.o.stamp,
            &self.o.mount,
            self.o.generation,
            rev,
            &self.id,
            ch,
            phase,
        );
        s.refresh();
        res
    }
    fn preview(&self, s: &mut WindowState, choice: &Choice, keyboard: bool) {
        // "More..." is an owner request, never a color that can be previewed.
        if matches!(choice, Choice::Other) {
            cancel_current(s);
            return;
        }
        let Some(m) = self.doc(s) else { return };
        if !m.can_choose(&self.id, choice) {
            return;
        }
        if let Some(t) = s
            .ribbon_ui
            .collections
            .trace
            .as_mut()
            .filter(|t| t.addr.eq(self) && &t.choice == choice)
        {
            t.keyboard = keyboard;
            return;
        }
        let different = s
            .ribbon_ui
            .collections
            .trace
            .as_ref()
            .is_some_and(|t| !t.addr.eq(self));
        if different {
            cancel_current(s);
        }
        let Some(m) = self.doc(s) else { return };
        let notify = m.controls[&self.id].on_preview.is_some();
        s.ribbon_ui.collections.trace = Some(Trace {
            addr: self.clone(),
            choice: choice.clone(),
            keyboard,
        });
        if notify
            && self
                .compound(s, self.o.revision, choice.clone(), Phase::Preview)
                .is_err()
        {
            self.retire_preview(s);
        }
    }
    /// Only actual window-coordinate movement may replace a keyboard preview. Rune
    /// re-hits CSS hover when rows are virtualized or a popup finishes placement.
    fn pointer_preview(&self, s: &mut WindowState, ch: &Choice, pos: (f32, f32), tx: &mut Tx) {
        if self.doc(s).is_none() {
            tx.live_only();
            return;
        }
        let local = &mut s.ribbon_ui.collections;
        let same_point = local.last_pointer.replace(pos) == Some(pos);
        // A keyboard destination need not have an owner preview ("More colors"
        // is just a request). The mount's existing focus tracks that destination.
        if same_point
            && matches!(&self.site,
            Site::Panel(_, level) if local.keyboard_level.ptr_eq(&Rc::downgrade(level)))
        {
            tx.live_only();
            return;
        }
        local.keyboard_level = Weak::new();
        if let Some(t) = local.trace.as_mut().filter(|t| t.addr.eq(self)) {
            if &t.choice == ch {
                // Even a small movement inside a cell returns it to pointer
                // control. Its preview and painting have not otherwise changed.
                t.keyboard = false;
                tx.live_only();
                return;
            }
        }
        if matches!(ch, Choice::Other) && local.trace.is_none() {
            tx.live_only();
            return;
        }
        self.preview(s, ch, false);
    }
    /// Back out of this chooser, not its parent collapsed group. A pointer
    /// opens a submenu without necessarily transferring keyboard focus into it.
    fn nested_escape(&self, s: &mut WindowState, tx: &mut Tx) -> bool {
        let Site::Panel(gate, _) = &self.site else {
            return false;
        };
        if self.doc(s).is_none()
            || !s
                .ribbon_ui
                .popup
                .as_ref()
                .is_some_and(|p| p.path.last() == Some(&self.id))
        {
            return false;
        }
        // Notify while the original level is mounted. The owner may synchronously
        // change the document, open a modal, or invalidate this occurrence.
        cancel_level(s, gate);
        // Ending this local level is not another owner command. Accept e.g.
        // an OnCancel caption patch, but never a replacement document, closed
        // or reopened level, newly disabled control, or covering app modal.
        if self.scoped(s) && self.o.doc(s).is_some_and(|doc| doc.can_activate(&self.id)) {
            if let Some(p) = s.ribbon_ui.popup.as_mut() {
                p.path.pop();
                p.level_session = Rc::new(());
                p.renew_overlay_mark();
                p.prefix.clear();
            }
            tx.focus(self.o.key("entry", &self.id), true);
        }
        true
    }
    fn retire_preview(&self, s: &mut WindowState) {
        if s.ribbon_ui
            .collections
            .trace
            .as_ref()
            .is_some_and(|t| t.addr.eq(self))
        {
            s.ribbon_ui.collections.trace = None;
        }
    }
    fn commit(&self, s: &mut WindowState, ch: &Choice, tx: &mut Tx) -> bool {
        if !self.scoped(s) || !self.o.doc(s).is_some_and(|m| m.can_choose(&self.id, ch)) {
            return false;
        }
        s.flush_edits();
        if s.shutdown.get().is_some() {
            return false;
        }
        let Some(rv) = edit_widgets::action_revision(s, &self.o, &self.id) else {
            return false;
        };
        if !self.scoped(s)
            || !self
                .o
                .doc(s)
                .is_some_and(|m| m.revision == rv && m.can_choose(&self.id, ch))
        {
            return false;
        }
        // Mark terminal before publishing; the owner may synchronously reload the doc.
        self.retire_preview(s);
        let accepted = matches!(
            self.compound(s, rv, ch.clone(), Phase::Commit),
            Ok(_) | Err(crate::NO_CALLBACK)
        );
        let gate = match &self.site {
            Site::Panel(g, _) | Site::Group(g, _) => Some(g),
            Site::Inline(_) => None,
        };
        if let Some(g) = gate.filter(|g| accepted && g.dismiss(&mut s.ribbon_ui)) {
            if self.o.doc(s).is_some_and(|m| m.can_activate(&self.id)) {
                // Collapsed group returns focus to its outer, actually mounted trigger.
                tx.focus(self.o.key("command", g.root_id()), true);
            }
        }
        accepted
    }
    fn key(&self, choice: &Choice) -> String {
        let part = match choice {
            Choice::Item(_) => "choice",
            Choice::Automatic => "automatic",
            Choice::NoColor => "no-color",
            Choice::Other => "other",
            _ => "value",
        };
        let item = match choice {
            Choice::Item(x) | Choice::Color(x) => x.as_str(),
            _ => "",
        };
        let part = if matches!(self.site, Site::Inline(_)) {
            format!("inline-{part}")
        } else {
            part.into()
        };
        self.o
            .key(&part, &format!("{}:{}{}", self.id.len(), self.id, item))
    }
}
#[derive(Clone)]
struct Trace {
    addr: Address,
    choice: Choice,
    keyboard: bool,
}
#[derive(Clone)]
struct Sheet {
    addr: Address,
    plan: Rc<Plan>,
    width: f32,
    height: f32,
    requested: Option<(f32, f32)>,
}
#[derive(Default)]
pub(super) struct Local {
    inline: RefCell<HashMap<String, (Owner, Rc<()>)>>,
    sheet: RefCell<Option<Sheet>>,
    trace: Option<Trace>,
    // Window DIP, not row-local position. Independent of recycled tile identity.
    last_pointer: Option<(f32, f32)>,
    // Survives an owner caption change, but cannot keep a closed/replaced
    // chooser alive or protect an unrelated occurrence that reuses its IDs.
    keyboard_level: Weak<()>,
    requested: Option<(Address, (f32, f32))>,
}
impl Local {
    pub fn retire(&mut self, o: &Owner) {
        self.inline.get_mut().retain(|_, (own, _)| !own.same(o));
        if self.requested.as_ref().is_some_and(|(a, _)| a.o.same(o)) {
            self.requested = None;
        }
        if self
            .sheet
            .get_mut()
            .as_ref()
            .is_some_and(|p| p.addr.o.same(o))
        {
            *self.sheet.get_mut() = None;
        }
        if self.trace.as_ref().is_some_and(|p| p.addr.o.same(o)) {
            self.trace = None;
        }
    }
    pub fn prune(&mut self, root: &UiNode) {
        let keep = |o: &Owner| {
            find_active(root, &o.mount)
                .and_then(|n| n.ribbon.as_ref())
                .is_some_and(|m| m.generation == o.generation && m.revision == o.revision)
        };
        // Keep the occurrence across an ordinary same-document edit commit; its
        // callbacks still require the original revision or exact blur receipt.
        self.inline.get_mut().retain(|_, (o, _)| {
            find_active(root, &o.mount)
                .and_then(|n| n.ribbon.as_ref())
                .is_some_and(|m| m.generation == o.generation)
        });
        if self.requested.as_ref().is_some_and(|(a, _)| !keep(&a.o)) {
            self.requested = None;
        }
        if self
            .sheet
            .get_mut()
            .as_ref()
            .is_some_and(|p| !keep(&p.addr.o))
        {
            *self.sheet.get_mut() = None;
        }
        if self.trace.as_ref().is_some_and(|t| !keep(&t.addr.o)) {
            self.trace = None;
        }
    }
}
pub(super) fn cancel_current(s: &mut WindowState) {
    let Some(t) = s.ribbon_ui.collections.trace.take() else {
        return;
    };
    if t.addr
        .doc(s)
        .is_some_and(|m| m.controls[&t.addr.id].on_preview.is_some())
    {
        let _ = t
            .addr
            .compound(s, t.addr.o.revision, Choice::Clear, Phase::Cancel);
    }
}
pub(super) fn cancel_level(s: &mut WindowState, g: &menu::Gate) {
    if s.ribbon_ui.collections.trace.as_ref().is_some_and(|t|matches!(&t.addr.site,Site::Panel(pr,_)if g.current(&s.ribbon_ui)&&pr.current(&s.ribbon_ui))){
        cancel_current(s);
    }
}
fn release_pointer(s: &mut WindowState, a: &Address) {
    if s.ribbon_ui
        .collections
        .trace
        .as_ref()
        .is_some_and(|t| !t.keyboard && t.addr.eq(a))
    {
        cancel_current(s);
    }
}
pub(super) fn navigation(s: &mut WindowState, g: &menu::Gate, ev: &KeyEvent, tx: &mut Tx) -> bool {
    if !g.current(&s.ribbon_ui) || ev.mods.ctrl || ev.mods.alt || ev.mods.logo || ev.mods.cmd {
        return false;
    }
    let current = s.ribbon_ui.collections.sheet.borrow().as_ref().cloned();
    let Some(Sheet {
        addr: a, plan: p, ..
    }) = current
    else {
        return false;
    };
    let Some(m) = a.doc(s) else {
        return false;
    };
    if ev.key == Key::Escape && ev.mods == Default::default() {
        if a.nested_escape(s, tx) {
            return true;
        }
        cancel_level(s, g);
        return false; // A standalone chooser uses the Kit's own dismissal and focus return.
    }
    let c = &m.controls[&a.id];
    let focused = tx
        .focused()
        .and_then(|id| id.rsplit('/').next())
        .unwrap_or("");
    if focused == a.o.key("collection-resize", &a.id) {
        let size = s
            .ribbon_ui
            .collections
            .requested
            .as_ref()
            .filter(|(b, _)| b.eq(&a))
            .map_or((p.width, p.content_height().min(p.viewport)), |(_, v)| *v);
        let horizontal = c
            .collection
            .as_ref()
            .is_some_and(|v| v.menu_resize == "both");
        let delta = match ev.key {
            Key::Up => (0., -12.),
            Key::Down => (0., 12.),
            Key::Left if horizontal => (-12., 0.),
            Key::Right if horizontal => (12., 0.),
            _ => return false,
        };
        return set_size(s, &a, (size.0 + delta.0, size.1 + delta.1));
    }
    let secondary = visible(m, &c.children)
        .find(|v| a.o.key("entry", &v.id) == focused)
        .map(|v| v.id.clone());
    if ev.key == Key::Tab {
        if let Some(v) = visible(m, &c.children)
            .find(|v| v.enabled && !separator(v))
            .filter(|v| {
                !ev.mods.shift && secondary.is_none()
                    || ev.mods.shift && secondary.as_ref() == Some(&v.id)
            })
        {
            let dest = if ev.mods.shift {
                a.o.key("collection-view", &a.id)
            } else {
                a.o.key("entry", &v.id)
            };
            tx.focus(dest, true);
            return true;
        }
        return false;
    }
    if secondary.is_some() {
        return false;
    }
    let pos = s
        .ribbon_ui
        .collections
        .trace
        .as_ref()
        .filter(|t| t.addr.eq(&a))
        .and_then(|t| p.cells.iter().position(|v| v.choice == t.choice))
        .or_else(|| p.cells.iter().position(|v| a.key(&v.choice) == focused))
        .or_else(|| p.initial(c));
    let Some(at) = pos else {
        return false;
    };
    if ev.key == Key::Enter || ev.key == Key::Text(" ".into()) {
        return a.commit(s, &p.cells[at].choice, tx);
    }
    if !matches!(
        ev.key,
        Key::Home
            | Key::End
            | Key::Left
            | Key::Right
            | Key::Up
            | Key::Down
            | Key::PageUp
            | Key::PageDown
    ) {
        return false;
    }
    if let Some(j) = p.travel(at, &ev.key) {
        let cell = &p.cells[j];
        if let Site::Panel(_, level) = &a.site {
            s.ribbon_ui.collections.keyboard_level = Rc::downgrade(level);
        }
        a.preview(s, &cell.choice, true);
        if a.doc(s).is_some() {
            let viewport = a.o.key("collection-view", &a.id);
            let row = visual::row_key(&a, cell.row);
            // The nearest scroll host of a nested portal is not guaranteed to be
            // the grid. Resolve endpoints directly against this named viewport.
            match ev.key {
                Key::Home => tx.scroll_to_instant(&viewport, 0., 0.),
                Key::End => tx.scroll_to_bottom_instant(&viewport),
                _ => tx.scroll_into_view_in(&viewport, row),
            }
            tx.focus_when_shown(a.key(&cell.choice), true);
        }
    }
    true
}
fn set_size(s: &mut WindowState, a: &Address, wh: (f32, f32)) -> bool {
    let Some(c) = a
        .doc(s)
        .and_then(|m| m.controls.get(&a.id))
        .and_then(|c| c.collection.as_ref())
    else {
        return false;
    };
    if c.menu_resize == "none" {
        return false;
    }
    let Some(sheet) = s
        .ribbon_ui
        .collections
        .sheet
        .borrow()
        .clone()
        .filter(|sh| sh.addr.eq(a))
    else {
        return false;
    };
    let max_w = (sheet.width - 38.).max(1.);
    let max_h = (sheet.height - 88.).max(1.);
    let w = if c.menu_resize == "both" {
        wh.0.clamp(80f32.min(max_w), max_w)
    } else {
        sheet.plan.width
    };
    let h = wh.1.clamp(28f32.min(max_h), max_h);
    s.ribbon_ui.collections.requested = Some((a.clone(), (w, h)));
    true
}

/// In a collapsed group the two halves become separately navigable native menu rows.
pub(super) fn group_apply(p: &Paint<'_>, c: &Control, g: &menu::Gate) -> rune_kit_core::MenuEntry {
    let pop =
        p.s.ribbon_ui
            .popup
            .as_ref()
            .expect("visible collapsed level");
    let a = Address {
        o: p.o.clone(),
        id: c.id.clone(),
        site: Site::Group(g.clone(), pop.level_session.clone()),
    };
    let en = p.m.can_choose(&c.id, &Choice::ApplyCurrent);
    let label = if c.kind == Kind::UndoList {
        format!("Undo latest: {}", title(c))
    } else {
        format!("Apply current: {}", title(c))
    };
    let row = rune_kit_core::MenuItem::new(label)
        .key(p.o.key("collection-apply", &c.id))
        .aria_disabled(!en)
        .close_on_select(false)
        .on_select_tx(move |s: &mut WindowState, tx: &mut Tx| {
            a.commit(s, &Choice::ApplyCurrent, tx);
        });
    rune_kit_core::MenuEntry::item(row)
}
