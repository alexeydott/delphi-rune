// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native multiline Rune CodeEditor. Its TextEdit owns caret, IME, history,
//! native selection and a draft; Delphi sees one atomic explicit/blur commit.
use super::{Address, Seen, WindowState};
use crate::controls::{Gesture, Spec};
use crate::rich_controls::{EditorSpec, Input, Selection};
use rune::{El, Key, TextEdit};
use rune_kit_core::CodeEditor;

pub(super) struct Slot {
    edit: TextEdit,
    invalid: bool,
}

fn utf16_byte(text: &str, units: u32) -> usize {
    crate::rich_controls::utf16_to_byte(text, units).expect("validated owner UTF-16 boundary")
}
fn selection(edit: &TextEdit) -> Selection {
    let unit = |b| {
        crate::rich_controls::byte_to_utf16(&edit.text, b).expect("native TextEdit scalar boundary")
    };
    Selection {
        anchor: unit(edit.anchor),
        focus: unit(edit.focus),
    }
}
fn new_slot(spec: &EditorSpec) -> Slot {
    let mut edit = TextEdit::new(spec.text.as_ref())
        .with_return_inserts_newline(true)
        .with_input_budget(
            rune::InputBudget::chars(crate::rich_controls::TEXT_BYTES).user_input_only(),
        );
    edit.set_selection(
        utf16_byte(&spec.text, spec.selection.anchor),
        utf16_byte(&spec.text, spec.selection.focus),
    );
    Slot {
        edit,
        invalid: false,
    }
}
fn reset(slot: &mut Slot, spec: &EditorSpec) {
    slot.edit.cancel_composition();
    // Keep the native field identity/focus. Previously rejected or explicitly
    // cancelled text must not be reachable through the old undo stack.
    if slot.edit.text.as_str() != spec.text.as_ref() {
        slot.edit.replace_text(spec.text.as_ref())
    }
    slot.edit.clear_history();
    slot.edit.set_selection(
        utf16_byte(&spec.text, spec.selection.anchor),
        utf16_byte(&spec.text, spec.selection.focus),
    );
    slot.invalid = false;
}
fn same(slot: &Slot, spec: &EditorSpec) -> bool {
    slot.edit.text.as_str() == spec.text.as_ref() && selection(&slot.edit) == spec.selection
}

impl Address {
    fn with_edit<'a>(&self, s: &'a mut WindowState) -> Option<&'a mut Slot> {
        if !self.current(s) {
            return None;
        }
        s.documents
            .editors
            .get_mut()
            .get_mut(self.name.as_ref())
            .filter(|slot| self.matches(slot))
            .map(|v| &mut v.data)
    }
    fn finish_edit(&self, s: &mut WindowState, blur: bool) {
        let Spec::CodeEditor(base) = self.spec.as_ref() else {
            return;
        };
        if base.read_only {
            return;
        }
        let Some(slot) = self.with_edit(s) else {
            return;
        };
        if slot.edit.is_composing() {
            // Dismissing a field must not publish IME preedit. A completed
            // composition comes through the real native committed buffer.
            if blur {
                reset(slot, base)
            }
            return;
        }
        if same(slot, base) {
            return;
        }
        let input = Input::EditorCommit {
            text: slot.edit.text.clone(),
            selection: selection(&slot.edit),
        };
        s.flush_edits();
        if !self.current(s) {
            return;
        }
        let Some(mut slot) = s.documents.editors.get_mut().remove(self.name.as_ref()) else {
            return;
        };
        let result =
            s.client
                .control_gesture(self.stamp, &self.name, self.rev, Gesture::Rich(input));
        s.refresh();
        if let Ok(rev) = result {
            // The FIFO returns the receipt BEFORE foreign code runs. Preserve
            // native undo and selection only for this exact acknowledged state,
            // not a reentrant replacement, reimport or visibility lease.
            let mut receipt = self.clone();
            receipt.rev = rev;
            if receipt.current(s) {
                slot.rev = rev;
                slot.data.invalid = false;
                s.documents
                    .editors
                    .get_mut()
                    .insert(self.name.to_string(), slot);
            }
        } else if self.current(s) {
            if blur {
                reset(&mut slot.data, base)
            } else {
                slot.data.invalid = true
            }
            s.documents
                .editors
                .get_mut()
                .insert(self.name.to_string(), slot);
        }
    }
}

pub(super) fn build(
    s: &WindowState,
    a: &Address,
    base: &EditorSpec,
    (w, h): (f32, f32),
    en: bool,
) -> El {
    // Lazy on actual presentation: a hidden editor neither creates the native
    // buffer nor parses syntax. The underlying edit model stays the same across
    // ordinary re-layouts and unrelated owner callbacks.
    let mut all = s.documents.editors.borrow_mut();
    let slot = all.entry(a.name.to_string()).or_insert_with(|| Seen {
        rev: a.rev,
        scope: a.scope,
        seen: true,
        data: new_slot(base),
    });
    if !a.matches(slot) {
        *slot = Seen {
            rev: a.rev,
            scope: a.scope,
            seen: true,
            data: new_slot(base),
        }
    }
    let active = en
        && s.documents.visible
        && s.ribbon_ui.file_mount.is_none()
        && !super::super::ribbon::blocked_by_app_overlay(&s.snapshot)
        && super::advanced::permits(s, &a.name);
    let mut editor = CodeEditor::new(&slot.data.edit)
        .key(format!("{}-editor", a.key()))
        .label(&base.label)
        .width(Some(w))
        .height(h)
        .line_numbers(true)
        .wrap(base.wrap)
        .read_only(base.read_only || !en)
        .invalid(slot.data.invalid)
        .caret_blink(active);
    // Disabled/hidden native documents don't run a background lexer. A disabled
    // code surface still exposes the complete source and real gutter, in a
    // consistent static monochrome treatment. Enabled read-only code is highlighted.
    if active && !base.language.is_empty() && base.language != "plain" {
        editor = editor.language(&base.language);
    }
    drop(all);
    if en {
        let lens = a.clone();
        let sub = a.clone();
        let blur = a.clone();
        let keys = a.clone();
        let change = a.clone();
        editor = editor
            .on_edit_opt(move |s: &mut WindowState| lens.with_edit(s).map(|d| &mut d.edit))
            .on_change(move |s: &mut WindowState, _| {
                if let Some(d) = change.with_edit(s) {
                    d.invalid = false
                }
            })
            .on_submit(move |s: &mut WindowState, _| sub.finish_edit(s, false))
            .on_blur(move |s: &mut WindowState, _| blur.finish_edit(s, true))
            .on_key(move |s: &mut WindowState, ev, _| {
                let Spec::CodeEditor(base) = keys.spec.as_ref() else {
                    return false;
                };
                if base.read_only {
                    return false;
                }
                if ev.key == Key::Escape {
                    let Some(slot) = keys.with_edit(s) else {
                        return false;
                    };
                    if slot.edit.is_composing() {
                        slot.edit.cancel_composition();
                        return true;
                    }
                    if !same(slot, base) || slot.invalid {
                        reset(slot, base);
                        return true;
                    }
                }
                if ev.key == Key::Enter
                    && (ev.mods.ctrl || ev.mods.cmd)
                    && !ev.mods.alt
                    && !ev.mods.shift
                {
                    keys.finish_edit(s, false);
                    return true;
                }
                false
            });
    }
    editor.build(s.theme.kit())
}
