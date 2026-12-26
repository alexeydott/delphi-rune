// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native, occurrence-scoped Ribbon editors; the Delphi owner only sees committed values.
use super::*;
use crate::ribbon::RibbonEdit;
use rune::{edit_access_opt, text_input, Align, TextEdit, TextStyle};
use rune_kit_core::{Combobox, ComboboxOption, ComboboxState};
use std::collections::HashMap;
use std::rc::Rc;
#[derive(Clone)]
struct Address {
    o: Owner,
    id: String,
    key: String,
    combo_key: String,
    gate: Option<menu::Gate>,
}
impl Address {
    fn new(p: &Paint<'_>, c: &Control, gate: Option<menu::Gate>) -> Self {
        Self {
            o: p.o.clone(),
            id: c.id.clone(),
            key: p.o.key("command", &c.id),
            combo_key: p.o.key("combo", &c.id),
            gate,
        }
    }
    fn model<'a>(&self, s: &'a WindowState) -> Option<&'a Model> {
        if blocked_by_app_overlay(&s.snapshot)
            || self.gate.as_ref().is_some_and(|g| !g.current(&s.ribbon_ui))
        {
            return None;
        }
        self.o
            .doc(s)
            .filter(|m| m.revision == self.o.revision && m.can_activate(&self.id))
    }
    fn get<'a>(&self, s: &'a WindowState) -> Option<&'a Slot> {
        s.ribbon_ui.editors.slots.get(&self.key).filter(|d| {
            d.a.o.same(&self.o)
                && d.a.o.revision == self.o.revision
                && match (&self.gate, &d.a.gate) {
                    (None, None) => true,
                    (Some(x), Some(y)) => x.same_scope(y),
                    _ => false,
                }
        })
    }
    fn ensure<'a>(&self, s: &'a mut WindowState) -> Option<&'a mut Slot> {
        let c = self.model(s)?.controls.get(&self.id)?.clone();
        if self.get(s).is_none() {
            s.ribbon_ui
                .editors
                .slots
                .insert(self.key.clone(), Slot::new(self.clone(), &c));
        }
        s.ribbon_ui.editors.slots.get_mut(&self.key)
    }
    fn owns_focus(&self, key: &str) -> bool {
        key.split('/').any(|p| {
            p == self.key
                || p == self.combo_key
                || p.strip_prefix(&self.combo_key)
                    .is_some_and(|x| x.starts_with('-'))
        })
    }
    fn cancel(&self, s: &mut WindowState) {
        if self.get(s).is_some() {
            s.ribbon_ui.editors.slots.remove(&self.key);
        }
    }
    fn invalid(&self, s: &mut WindowState, blur: bool) {
        if blur {
            self.cancel(s)
        } else if let Some(slot) = self.ensure(s) {
            slot.error = true
        }
    }
    fn publish(&self, s: &mut WindowState, change: RibbonEdit, blur: bool) -> bool {
        let Some(m) = self.model(s) else {
            self.cancel(s);
            return false;
        };
        if m.validate_edit(&self.id, &change).is_err() {
            self.invalid(s, blur);
            return false;
        }
        s.flush_edits();
        if s.shutdown.get().is_some() {
            return false;
        }
        let receipt = s.client.ribbon_edit(
            self.o.stamp,
            &self.o.mount,
            self.o.generation,
            self.o.revision,
            &self.id,
            change,
        );
        // A Rune TextEdit has a stable model identity used for native focus and IME. Preserve
        // it across an acknowledged commit to the same control and no other owner mutation.
        // Never adopt the editor into a fresh import, a newer owner revision, or a stale popup.
        let previous = if self.get(s).is_some() {
            s.ribbon_ui.editors.slots.remove(&self.key)
        } else {
            None
        };
        s.refresh();
        if let (Ok(rv), Some(mut slot)) = (receipt, previous) {
            let mut addr = self.clone();
            addr.o.revision = rv;
            if let Some(c) = addr.model(s).and_then(|m| m.controls.get(&addr.id)) {
                let base = value(c);
                if base != slot.edit.text {
                    slot.edit.replace_text(base.clone())
                } else {
                    slot.edit.clear_history()
                }
                slot.base = base;
                slot.error = false;
                slot.a = addr;
                slot.combo = Default::default();
                slot.selected = c.kind == Kind::ComboBox && c.selected_index.is_some();
                s.ribbon_ui.editors.slots.insert(self.key.clone(), slot);
            }
        }
        // Never replace this precise pre-callback revision with a reentrantly patched snapshot.
        if blur {
            s.ribbon_ui.editors.receipt = Some(Receipt {
                o: self.o.clone(),
                revision: receipt.ok(),
                focus_key: None,
            });
        }
        receipt.is_ok()
    }
    fn finish(&self, s: &mut WindowState, blur: bool) -> bool {
        let Some(d) = self.get(s) else { return true };
        if d.edit.is_composing() {
            if blur {
                self.cancel(s)
            }
            return false;
        }
        if !d.dirty() {
            return true;
        }
        let raw = d.edit.text.clone();
        let Some(c) = self.model(s).and_then(|m| m.controls.get(&self.id)) else {
            self.cancel(s);
            return false;
        };
        let change = if c.kind == Kind::SpinBox {
            match c.parse_spin_text(&raw) {
                Ok(v) => RibbonEdit::Number(v),
                Err(_) => {
                    self.invalid(s, blur);
                    return false;
                }
            }
        } else {
            RibbonEdit::Text(raw)
        };
        self.publish(s, change, blur)
    }
    // A neighbouring pointer gesture may have blurred another field on the same down.
    // Accept only its precise pre-Delphi receipt, never the owner's arbitrary latest state.
    fn sibling_gesture(&self, s: &mut WindowState) -> Option<Address> {
        if self.gate.as_ref().is_some_and(|g| !g.current(&s.ribbon_ui)) {
            return None;
        }
        let rev = action_revision(s, &self.o, &self.id)?;
        let mut to = self.clone();
        to.o.revision = rev;
        to.model(s)?;
        Some(to)
    }
    // Menu generations fence outer containers, but opening the same inner Kit picker
    // twice does not change the document revision or its retained search TextEdit.
    fn picker_is_current(&self, s: &WindowState, session: &Rc<()>) -> bool {
        self.model(s).is_some()
            && self.get(s).is_some_and(|slot| {
                slot.combo.is_open() && Rc::ptr_eq(&slot.picker_session, session)
            })
    }
    fn step(&self, s: &mut WindowState, n: i32) {
        let Some(active) = self.sibling_gesture(s) else {
            return;
        };
        active.step_at(s, n);
    }
    fn step_at(&self, s: &mut WindowState, n: i32) {
        let Some(c) = self.model(s).and_then(|m| m.controls.get(&self.id)) else {
            return;
        };
        if self.get(s).is_some_and(|d| d.edit.is_composing()) {
            return;
        }
        let base = if let Some(d) = self.get(s).filter(|d| d.dirty()) {
            match c.parse_spin_text(&d.edit.text) {
                Ok(v) => v,
                Err(_) => {
                    self.invalid(s, false);
                    return;
                }
            }
        } else {
            c.value.unwrap_or_default()
        };
        self.publish(s, RibbonEdit::Number(c.step_slider(base, n)), false);
    }
    fn key_event(&self, s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx) -> bool {
        if ev.mods.ctrl || ev.mods.cmd || ev.mods.logo {
            return false;
        }
        let Some(c) = self
            .model(s)
            .and_then(|m| m.controls.get(&self.id))
            .cloned()
        else {
            return false;
        };
        let Some(slot) = self.ensure(s) else {
            return false;
        };
        if slot.edit.is_composing() {
            return match ev.key {
                Key::Escape => {
                    slot.edit.cancel_composition();
                    true
                }
                Key::Enter => true,
                _ => false,
            };
        }
        match ev.key {
            Key::Enter if !ev.mods.alt => {
                self.finish(s, false);
                true
            }
            Key::Escape if !ev.mods.alt => {
                let consumed = slot.dirty() || slot.error;
                if consumed {
                    slot.edit.replace_text(slot.base.clone());
                    slot.error = false;
                }
                consumed
            }
            Key::Tab => {
                self.finish(s, true);
                // Tab is a complete keyboard gesture, not the down part of a sibling click.
                s.ribbon_ui.editors.receipt = None;
                false
            }
            Key::Up | Key::Down | Key::PageUp | Key::PageDown
                if c.kind == Kind::SpinBox && !ev.mods.alt =>
            {
                self.step(
                    s,
                    match ev.key {
                        Key::Up => 1,
                        Key::Down => -1,
                        Key::PageUp => 10,
                        _ => -10,
                    },
                );
                true
            }
            Key::Down if matches!(c.kind, Kind::ComboBox | Kind::FontComboBox) => {
                let available = options_available(&c, self.model(s).unwrap());
                if !available {
                    return false;
                }
                if let Some(d) = self.ensure(s) {
                    if !d.combo.is_open() {
                        d.begin_picker_session();
                        d.combo.step(rune_kit_core::ComboboxEvent::Toggle {
                            current: current_id(&c),
                        });
                    }
                    tx.focus_when_shown("search", true);
                }
                true
            }
            _ => false,
        }
    }
}
fn value(c: &Control) -> String {
    if c.kind == Kind::SpinBox {
        c.value.unwrap_or_default().to_string()
    } else {
        c.text.clone().unwrap_or_default()
    }
}
fn current_id(c: &Control) -> Option<&str> {
    if c.kind == Kind::FontComboBox {
        c.text.as_deref().filter(|_| c.font_available == Some(true))
    } else {
        c.selected_index
            .and_then(|i| c.items.get(i))
            .map(|i| i.id.as_str())
    }
}
struct Slot {
    a: Address,
    base: String,
    edit: TextEdit,
    combo: ComboboxState,
    picker_session: Rc<()>,
    error: bool,
    selected: bool,
}
impl Slot {
    fn new(a: Address, c: &Control) -> Self {
        let base = value(c);
        Self {
            a,
            edit: TextEdit::new(&base),
            base,
            combo: Default::default(),
            picker_session: Rc::new(()),
            error: false,
            selected: c.kind == Kind::ComboBox && c.selected_index.is_some(),
        }
    }
    fn begin_picker_session(&mut self) {
        self.picker_session = Rc::new(());
    }
    fn dirty(&self) -> bool {
        self.base != self.edit.text || self.selected && self.edit.history_len().0 > 0
    }
}
struct Receipt {
    o: Owner,
    revision: Option<u64>,
    focus_key: Option<String>,
}
impl Receipt {
    fn for_control(&self, o: &Owner, id: &str) -> bool {
        self.o.mount == o.mount
            && self.focus_key.as_ref().is_none_or(|key| {
                ["command", "collection-apply", "entry", "tab", "up", "down", "open", "combo", "utility", "utility-entry", "utility-open"]
                    .iter()
                    .any(|part| {
                        let k = self.o.key(part, id);
                        key.split('/').any(|p| {
                            p == k || p.strip_prefix(k.as_str()).is_some_and(|x| x == "-trigger")
                        })
                    })
                    || {
                        // A drop-down choice key encodes "<owner-byte-length>:<owner-id><stable-option-id>".
                        let owner = format!("{}:{id}", id.len());
                        ["choice", "inline-choice"].iter().any(|part| {
                            let prefix = self.o.key(part, &owner);
                            key.split('/').any(|p| p.len() > prefix.len() && p.starts_with(&prefix))
                        }) || ["automatic", "no-color", "other", "inline-automatic", "inline-no-color", "inline-other"]
                            .iter().any(|part| key.split('/').any(|p| p == self.o.key(part, &owner)))
                    }
            })
    }
}
#[derive(Default)]
pub(super) struct Editors {
    slots: HashMap<String, Slot>,
    discard: ComboboxState,
    receipt: Option<Receipt>,
}
impl Editors {
    pub(super) fn retire(&mut self, o: &Owner) {
        self.slots.retain(|_, d| !d.a.o.same(o))
    }
    pub(super) fn prune(&mut self, root: &UiNode) {
        self.slots.retain(|_, d| {
            find_active(root, &d.a.o.mount)
                .and_then(|n| n.ribbon.as_deref())
                .is_some_and(|m| {
                    m.generation == d.a.o.generation
                        && m.revision == d.a.o.revision
                        && m.can_activate(&d.a.id)
                })
        })
    }
}
pub(super) fn has_composition(s: &WindowState) -> bool {
    super::searches::has_composition(s)||s.ribbon_ui.editors.slots.values().any(|d| {
        d.a.model(s).is_some()
            && (d.edit.is_composing() || d.combo.is_open() && d.combo.search().is_composing())
    })
}
pub(super) fn is_editor_focus(s: &WindowState, tx: &Tx) -> bool {
    tx.focused().is_some_and(|k| {
        super::dates::owns_focus(s,k)||super::searches::owns_focus(s,k)||s.ribbon_ui.editors.slots.values().any(|d| {
            d.a.model(s).is_some()
                && (d.a.owns_focus(k) || d.combo.is_open() && k.split('/').any(|p| p == "search"))
        })
    })
}
/// Keep impossible owner values visible but not actionable in genuine native pickers.
fn legal_choice(c: &Control, name: &str) -> bool {
    let n = c.max_length.unwrap_or(256);
    name.len() <= n * 4
        && name.chars().count() <= n
        && !name
            .chars()
            .any(|x| x.is_control() || matches!(x, '\u{2028}' | '\u{2029}'))
}
fn options_available(c: &Control, m: &Model) -> bool {
    if c.kind == Kind::FontComboBox {
        m.font_families.iter().any(|f| legal_choice(c, f))
    } else {
        c.items
            .iter()
            .any(|i| i.visible && i.enabled && legal_choice(c, &i.label))
    }
}
pub(super) fn focusable(c: &Control) -> bool {
    if c.kind==Kind::DateField{return true;}
    c.editable != Some(false)
        || c.items
            .iter()
            .any(|i| i.visible && i.enabled && legal_choice(c, &i.label))
}
pub(super) fn action_revision(s: &mut WindowState, o: &Owner, id: &str) -> Option<u64> {
    let live = o.doc(s)?.revision;
    if live != o.revision
        && !s.ribbon_ui.editors.receipt.as_ref().is_some_and(|r| {
            r.for_control(o, id)
                && r.o.same(o)
                && r.o.revision == o.revision
                && r.revision == Some(live)
        })
    {
        return None;
    }
    let active = s
        .ribbon_ui
        .editors
        .slots
        .values()
        .find(|d| {
            d.a.id != id
                && d.a.o.same(o)
                && d.a.model(s).is_some()
                && (d.dirty() || d.edit.is_composing())
        })
        .map(|d| d.a.clone());
    if let Some(a) = active {
        a.finish(s, true);
    }
    if let Some(r) = s
        .ribbon_ui
        .editors
        .receipt
        .take()
        .filter(|r| r.for_control(o, id))
    {
        if !r.o.same(o) {
            return None;
        }
        let after = r.revision?;
        return (o.doc(s)?.revision == after
            && (o.revision == r.o.revision || o.revision == after))
            .then_some(after);
    }
    Some(o.revision)
}

fn a11y_name(c: &Control) -> &str {
    if !c.label.is_empty() {
        &c.label
    } else {
        c.tooltip
            .as_deref()
            .filter(|v| !v.is_empty())
            .unwrap_or(&c.id)
    }
}
fn text_field(p: &Paint<'_>, c: &Control, a: &Address, w: f32, h: f32, en: bool) -> El {
    let t = p.palette;
    let initial;
    let slot = a.get(p.s);
    let unavailable = c.kind == Kind::FontComboBox
        && c.font_available == Some(false)
        && c.text.as_deref().is_some_and(|x| !x.is_empty())
        && slot.is_none_or(|d| !d.dirty());
    let invalid = unavailable || slot.is_some_and(|d| d.error);
    let input = match slot {
        Some(d) => &d.edit,
        None => {
            initial = TextEdit::new(&value(c));
            &initial
        }
    };
    let mut field = text_input(input, TextStyle::new(13., 400.))
        .key(a.key.clone())
        .size(w, h)
        .single_line()
        .px(5.)
        .align_y(Align::Center)
        .radius(3.)
        .fill(Color::srgb(t.field))
        .color(p.normal_ink)
        .caret(Color::srgb(t.ink), Color::srgb(t.selected))
        .label(a11y_name(c))
        .border(1., Color::srgb(if invalid { t.error } else { t.edge }))
        .focus_ring(2., 0., Color::srgb(t.focus))
        .disabled(!en)
        .read_only(!en)
        .focusable(en)
        .focus_group_item(a.gate.is_none())
        .tab_always(en)
        .invalid(invalid)
        .input_budget(
            rune::InputBudget::chars(c.max_length.unwrap_or(if c.kind == Kind::SpinBox {
                16
            } else {
                256
            }))
            .user_input_only(),
        );
    if c.kind == Kind::SpinBox {
        field = field
            .role("spinbutton")
            .range_value(
                f64::from(c.value.unwrap_or_default()),
                f64::from(c.min.unwrap_or(i32::MIN)),
                f64::from(c.max.unwrap_or(i32::MAX)),
            )
            .range_step(f64::from(c.step.unwrap_or(1)));
        if en {
            let step = a.clone();
            let number = a.clone();
            field = field
                .on_step(move |s: &mut WindowState, n, _| step.step(s, n))
                .on_set_value(move |s: &mut WindowState, v, _| {
                    if v.is_finite()
                        && v.fract() == 0.
                        && v >= f64::from(i32::MIN)
                        && v <= f64::from(i32::MAX)
                    {
                        if let Some(live) = number.sibling_gesture(s) {
                            live.publish(s, RibbonEdit::Number(v as i32), false);
                        }
                    }
                });
        }
    }
    if let Some(tip) = c.tooltip.as_deref().filter(|s| !s.is_empty()) {
        field = field.help(tip.to_owned());
    }
    if unavailable {
        field = field.description("Font family is not available on this host");
    }
    if en {
        let ea = a.clone();
        let ka = a.clone();
        if let Some(gate) = a.gate.clone() {
            let changed = a.clone();
            field = field.on_input_change(move |s: &mut WindowState, _: &mut Tx| {
                // A direct platform IME commit can arrive without a key event.
                // Merely auto-focusing this field must never disarm the menu.
                if changed.model(s).is_some() {
                    gate.disarm_keytips(&mut s.ribbon_ui);
                }
            });
        }
        field = field
            .on_edit_opt(edit_access_opt(move |s: &mut WindowState| {
                ea.ensure(s).map(|d| &mut d.edit)
            }))
            .on_key_preview(move |s: &mut WindowState, k: &KeyEvent, tx: &mut Tx| {
                ka.key_event(s, k, tx)
            })
    }
    field
}
fn spin_buttons(p: &Paint<'_>, a: &Address, c: &Control, w: f32, h: f32, en: bool) -> El {
    let t = p.palette;
    let mut result = el()
        .size(w, h)
        .role("group")
        .label(format!("{} steps", a11y_name(c)));
    let val = a
        .get(p.s)
        .and_then(|d| c.parse_spin_text(&d.edit.text).ok())
        .or(c.value)
        .unwrap_or_default();
    for (i, (dir, part, caption)) in [(1, "up", "\u{25b4}"), (-1, "down", "\u{25be}")]
        .into_iter()
        .enumerate()
    {
        let enable = en && c.step_slider(val, dir) != val;
        let b = el()
            .key(a.o.key(part, &c.id))
            .size(w, h / 2.)
            .role("button")
            .label(format!(
                "{} {}",
                if dir > 0 { "Increase" } else { "Decrease" },
                a11y_name(c)
            ))
            .center()
            .radius(2.)
            .focusable(enable)
            .tab_always(false)
            .disabled(!enable)
            .preserve_focus_on_press(true)
            .fill(Color::srgb(t.field))
            .hover_fill(Color::srgb(t.hover))
            .child(
                text(caption)
                    .font(TextStyle::new((h / 2.).min(12.), 600.))
                    .color(Color::srgb(t.ink))
                    .a11y_hidden(),
            );
        let b = if enable {
            let a = a.clone();
            b.on_press(move |s: &mut WindowState, _: &mut Tx| a.step(s, dir))
        } else if en {
            b.opacity(0.55)
        } else {
            b
        };
        result = result.child(b.absolute(0., (i as f32) * h / 2.));
    }
    result
}
fn combo(
    p: &Paint<'_>,
    c: &Control,
    a: &Address,
    w: f32,
    h: f32,
    en: bool,
    readonly: bool,
    layers: &mut Vec<El>,
) -> El {
    let t = p.palette;
    let slot = a.get(p.s);
    let state = slot.map(|d| d.combo.clone()).unwrap_or_default();
    let session = slot
        .filter(|d| d.combo.is_open())
        .map(|d| d.picker_session.clone());
    let access_session = session.clone();
    let font = c.kind == Kind::FontComboBox;
    // A closed picker need not walk/clone the entire installed font catalog every frame.
    // The custom trigger paints the authoritative value, not a lookup in an option list.
    let opts: Vec<ComboboxOption> = if !state.is_open() {
        Vec::new()
    } else if font {
        p.m.font_families
            .iter()
            .map(|f| ComboboxOption::new(f.clone(), f.clone()).disabled(!legal_choice(c, f)))
            .collect()
    } else {
        c.items
            .iter()
            .filter(|i| i.visible)
            .map(|i| {
                ComboboxOption::new(&i.id, &i.label)
                    .disabled(!i.enabled || !legal_choice(c, &i.label))
            })
            .collect()
    };
    let has_options = options_available(c, p.m);
    let allowed = en && has_options;
    let name = a11y_name(c).to_owned();
    let aa = a.clone();
    let ca = a.clone();
    let mut trigger = el()
        .key(if readonly {
            a.key.clone()
        } else {
            a.o.key("open", &c.id)
        })
        .size(w, h)
        .role("combobox")
        .label(&name)
        .a11y_value(value(c))
        .expanded(state.is_open())
        .focusable(allowed)
        .focus_group_item(a.gate.is_none())
        .tab_always(readonly)
        .preserve_focus_on_press(!readonly)
        .radius(3.)
        .fill(Color::srgb(t.field))
        .border(1., Color::srgb(t.edge))
        .hover_fill(Color::srgb(t.hover))
        .focus_ring(2., 0., Color::srgb(t.focus))
        .child(
            el().absolute((w - 17.).max(0.), 0.)
                .size(w.min(17.), h)
                .center()
                .a11y_hidden()
                .child(
                    text("\u{25be}")
                        .font(TextStyle::new(12., 500.))
                        .color(Color::srgb(t.ink)),
                ),
        );
    if readonly {
        trigger = trigger.child(
            el().absolute(4., 0.)
                .size((w - 23.).max(0.), h)
                .align_y(Align::Center)
                .a11y_hidden()
                .child(
                    text(value(c))
                        .font(TextStyle::new(13., 400.))
                        .color(p.normal_ink)
                        .truncate(),
                ),
        );
    }
    if let Some(tip) = &c.tooltip {
        trigger = trigger.help(tip.to_owned());
    }
    // The native Kit getter is total; detached callbacks receive only an unreachable
    // scratch machine. The writer still checks revision, mounted occurrence and menu gate.
    let b = Combobox::new(
        a.combo_key.clone(),
        &state,
        &opts,
        move |s: &mut WindowState| {
            let live = match &access_session {
                Some(origin) if aa.picker_is_current(s, origin) => Some(aa.clone()),
                Some(_) => None,
                // A retained, previously closed trigger cannot toggle an open successor.
                None if aa.get(s).is_some_and(|d| d.combo.is_open()) => None,
                None => aa.sibling_gesture(s),
            };
            let Some(live) = live else {
                return &mut s.ribbon_ui.editors.discard;
            };
            let slot = live.ensure(s).expect("checked active Ribbon editor");
            if access_session.is_none() {
                // Kit obtains mutable access before it toggles a closed trigger.
                // Calling a non-opening operation on a closed machine is harmless:
                // there is no mounted option session to invalidate.
                slot.begin_picker_session();
            }
            &mut slot.combo
        },
    )
    .label(&name)
    .current(current_id(c))
    .trigger(trigger)
    .disabled(!allowed)
    .width(w)
    .menu_width(p.window_width.clamp(24., 300.))
    // Guard before dismissal: the Kit default closes the machine first, even for
    // an old row retained across Escape/reopen. An accepted owner commit closes
    // exactly this picker in Address::publish.
    .close_on_choose(false)
    .on_choose(move |s, id, tx| {
        if !session
            .as_ref()
            .is_some_and(|origin| ca.picker_is_current(s, origin))
        {
            return;
        }
        let change = if font {
            RibbonEdit::Text(id.to_owned())
        } else {
            RibbonEdit::SelectItem(id.to_owned())
        };
        if ca.publish(s, change, false) {
            tx.focus_when_shown(ca.key.clone(), true);
        }
    });
    b.build(p.s.theme.kit(), layers)
}
pub(super) fn element(
    p: &Paint<'_>,
    c: &Control,
    w: f32,
    h: f32,
    gate: Option<menu::Gate>,
    layers: &mut Vec<El>,
) -> El {
    let a = Address::new(p, c, gate);
    let en = p.enabled && p.m.effectively_enabled(&c.id);
    let picker = matches!(c.kind, Kind::ComboBox | Kind::FontComboBox);
    let readonly = c.kind == Kind::ComboBox && c.editable == Some(false);
    let label_w = if c.label.is_empty() {
        0.
    } else {
        (c.label.chars().count() as f32 * 7. + 7.)
            .min(102.)
            .min((w - 45.).max(0.) * 0.52)
    };
    let field_w = (w - label_w).max(0.);
    let mut row = el()
        .size(w, h)
        .key(a.o.key("editor", &c.id))
        .role("group")
        .label(a11y_name(c));
    if label_w > 0. {
        row = row.child(
            el().absolute(1., 0.)
                .size((label_w - 3.).max(0.), h)
                .align_y(Align::Center)
                .a11y_hidden()
                .child(
                    text(&c.label)
                        .font(TextStyle::new(12., 400.))
                        .color(p.normal_ink)
                        .truncate(),
                ),
        );
    }
    if readonly {
        row = row.child(combo(p, c, &a, field_w, h, en, true, layers).absolute(label_w, 0.));
    } else {
        let aw = if picker || c.kind == Kind::SpinBox {
            field_w.min(22.)
        } else {
            0.
        };
        row = row.child(text_field(p, c, &a, (field_w - aw).max(0.), h, en).absolute(label_w, 0.));
        if picker {
            row = row.child(combo(p, c, &a, aw, h, en, false, layers).absolute(w - aw, 0.));
        } else if c.kind == Kind::SpinBox {
            row = row.child(spin_buttons(p, &a, c, aw, h, en).absolute(w - aw, 0.));
        }
    }
    if let Some(tip) = p.badges.get(c.id.as_str()) {
        row = row.child(tip_badge(tip, w, p.palette));
    }
    if en {
        row = row.on_focus_within_change(move |s: &mut WindowState, within, tx: &mut Tx| {
            if within {
                a.ensure(s);
                return;
            }
            if a.get(s).is_some_and(|d| d.combo.is_open())
                || tx.focused().is_some_and(|k| a.owns_focus(k))
            {
                return;
            }
            let destination = tx.focused().map(str::to_owned);
            a.finish(s, true);
            if let Some(r) = s.ribbon_ui.editors.receipt.as_mut() {
                if r.o.same(&a.o) && r.o.revision == a.o.revision {
                    if destination.is_some() {
                        r.focus_key = destination;
                    } else {
                        s.ribbon_ui.editors.receipt = None;
                    }
                }
            }
        });
    } else {
        row = row.disabled(true).opacity(0.55).inert();
    }
    row
}

#[cfg(test)]
pub(super) fn draft_state<'a>(s: &'a WindowState, key: &str) -> Option<(&'a str, bool)> {
    s.ribbon_ui
        .editors
        .slots
        .get(key)
        .map(|d| (d.edit.text.as_str(), d.error))
}
