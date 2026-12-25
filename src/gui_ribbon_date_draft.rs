// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Window-local date draft policy for exact mounted DateField occurrence.
//! This does not attest native input, authorize a source, deliver a callback,
//! or publish a model. The mounted address and transport enforce those gates.
use crate::ribbon::DateCommitIntent;
use rune_kit_core::{DateFieldEdit, DateFieldGesture, DateFieldState, DateValue};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Dirty { Clean, Edited, ExplicitClear, Pending }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Outcome {
    None,
    Restore,
    /// The exact pending receipt may be canceled if not already executing.
    /// Source action already authorized by the transport is never aborted.
    CancelAndRestore,
    Offer { value: Option<DateValue>, intent: DateCommitIntent },
}

pub(super) struct Draft {
    base: Option<DateValue>,
    phase: Dirty,
    // Candidate at the most recent actual meaningful edit. A subsequent
    // native blur normalization cannot manufacture a newly valid draft.
    last_complete:Option<DateValue>,
}
impl Draft {
    pub(super) fn new(base: Option<DateValue>) -> Self { Self { base, phase: Dirty::Clean, last_complete:None } }
    pub(super) fn base(&self) -> Option<DateValue> { self.base }
    pub(super) fn pending(&self) -> bool { self.phase == Dirty::Pending }
    pub(super) fn dirty(&self)->bool{self.phase==Dirty::Edited||self.phase==Dirty::ExplicitClear}
    /// Only authoritative accepted model/readback or deliberate cancellation
    /// resets the interaction. No queued action is synthesized on readback.
    pub(super) fn rehydrate(&mut self, base: Option<DateValue>) {
        self.base = base;
        self.phase = Dirty::Clean;
        self.last_complete=None;
    }
    pub(super) fn escape(&mut self) -> Outcome {
        let pending = self.pending();
        self.phase = Dirty::Clean;
        self.last_complete=None;
        if pending { Outcome::CancelAndRestore } else { Outcome::Restore }
    }
    fn offer(&mut self, value: Option<DateValue>, intent: DateCommitIntent) -> Outcome {
        self.phase = Dirty::Pending;
        Outcome::Offer { value, intent }
    }
    fn complete(field: &DateFieldState) -> Option<DateValue> {
        let date = field.value()?;
        (!field.is_invalid() &&
            field.year() == Some(date.year()) && field.month() == Some(date.month()) &&
            field.day() == Some(date.day())).then_some(date)
    }
    /// Calendar opening is presentation navigation only. A complete genuine
    /// dirty draft can seed the selected/focused day without changing the base.
    /// Partial/invalid edits never become a day just because blur clamped.
    pub(super) fn calendar_seed(&self,field:&DateFieldState)->Option<DateValue>{
        match self.phase{
            Dirty::Edited=>self.last_complete.filter(|&v|Self::complete(field)==Some(v)).or(self.base),
            Dirty::ExplicitClear=>None,
            Dirty::Clean|Dirty::Pending=>self.base,
        }
    }
    /// Intra-editor focus move (field to anchor or its calendar) is not an
    /// owner blur. Keep the exact dirty candidate or invalid fence.
    pub(super) fn composite_blur(&mut self,field:&DateFieldState){
        if self.phase==Dirty::Edited&&self.last_complete!=Self::complete(field){
            self.last_complete=None;
        }
    }
    pub(super) fn observe(
        &mut self, signal: DateFieldGesture, field: &DateFieldState,
        allow_empty: bool, allow_shift_enter: bool,
    ) -> Outcome {
        match signal {
            DateFieldGesture::Blur => return self.escape(),
            _ if self.pending() => return Outcome::None,
            DateFieldGesture::Edited { edit, changed } => {
                match edit {
                    DateFieldEdit::WholeClear=>{self.phase=Dirty::ExplicitClear;self.last_complete=None;}
                    DateFieldEdit::Digit|DateFieldEdit::SegmentClear|DateFieldEdit::WholeReplace|DateFieldEdit::Paste=>{
                        self.phase=Dirty::Edited;self.last_complete=Self::complete(field);
                    }
                    DateFieldEdit::Step|DateFieldEdit::Limit|DateFieldEdit::Accessibility=>{
                        // An actual no-op on a still invalid/partial draft is
                        // not a fresh valid edit or a permission to clear.
                        if changed||self.phase==Dirty::ExplicitClear{
                            self.phase=Dirty::Edited;self.last_complete=Self::complete(field);
                        }
                    }
                }
                Outcome::None
            }
            DateFieldGesture::Enter { complete_before, invalid_before, shift, repeat } => {
                if self.phase == Dirty::Clean { return Outcome::None; }
                let candidate = if self.phase == Dirty::ExplicitClear &&
                    allow_empty && field.value().is_none() && !field.has_draft()
                {
                    Some((None, DateCommitIntent::Clear))
                } else if self.phase == Dirty::Edited && complete_before && !invalid_before {
                    Self::complete(field).filter(|&v|self.last_complete==Some(v)).map(|v| (Some(v), DateCommitIntent::Typed))
                } else { None };
                // A native repeated Enter may already normalize invalid/partial
                // segments. Restore invalid drafts even when no commit is authorized;
                // otherwise a later fresh Enter could publish the silently clamped day.
                let Some((value, intent)) = candidate else { return self.escape(); };
                if repeat || (shift && !allow_shift_enter) { return Outcome::None; }
                if intent == DateCommitIntent::Clear && self.base.is_none() {
                    return self.escape();
                }
                self.offer(value, intent)
            }
        }
    }
    /// Caller consumes exact live presented calendar session and validates the
    /// actual selected day against current immutable model bounds before here.
    pub(super) fn calendar(&mut self, value: DateValue, today: bool) -> Outcome {
        if self.pending() { return Outcome::None; }
        self.offer(Some(value), if today { DateCommitIntent::Today } else { DateCommitIntent::Calendar })
    }
}

#[cfg(test)]
#[path="gui_ribbon_date_draft_tests.rs"]
mod tests;
