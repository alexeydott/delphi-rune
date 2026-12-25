// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn d(day:u8)->DateValue{DateValue::new(2026,4,day).unwrap()}
fn edited(edit:DateFieldEdit,changed:bool)->DateFieldGesture{DateFieldGesture::Edited{edit,changed}}
fn enter(complete_before:bool,invalid_before:bool,shift:bool,repeat:bool)->DateFieldGesture{
    DateFieldGesture::Enter{complete_before,invalid_before,shift,repeat}
}

#[test]
fn untouched_or_repeat_never_submits_and_explicit_identical_typed_only_once(){
    let mut draft=Draft::new(Some(d(15)));let field=DateFieldState::new(Some(d(15)));
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),Outcome::None);
    assert_eq!(draft.observe(edited(DateFieldEdit::Digit,false),&field,true,false),Outcome::None);
    assert_eq!(draft.observe(enter(true,false,false,true),&field,true,false),Outcome::None);
    assert_eq!(draft.observe(enter(true,false,true,false),&field,true,false),Outcome::None);
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),
        Outcome::Offer{value:Some(d(15)),intent:DateCommitIntent::Typed});
    assert!(draft.pending());
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),Outcome::None);
    assert_eq!(draft.calendar(d(16),false),Outcome::None);
    draft.rehydrate(Some(d(15)));assert_eq!(draft.base(),Some(d(15)));
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),Outcome::None);
}
#[test]
fn partial_or_invalid_clamp_cannot_be_promoted_by_later_enter(){
    let mut draft=Draft::new(Some(d(15)));
    let field=DateFieldState::new(None);
    draft.observe(edited(DateFieldEdit::SegmentClear,true),&field,true,false);
    assert_eq!(draft.observe(enter(false,false,false,false),&field,true,false),Outcome::Restore);
    let clamped=DateFieldState::new(Some(d(30)));
    draft.observe(edited(DateFieldEdit::Digit,true),&clamped,true,false);
    assert_eq!(draft.observe(enter(true,true,false,true),&clamped,true,false),Outcome::Restore);
    assert_eq!(draft.observe(enter(true,false,false,false),&clamped,true,false),Outcome::None);
    assert_eq!(draft.base(),Some(d(15)));
}
#[test]
fn explicit_clear_is_distinct_from_partial_undo_or_other_edit(){
    let field=DateFieldState::new(None);let mut draft=Draft::new(Some(d(15)));
    draft.observe(edited(DateFieldEdit::WholeClear,true),&field,true,false);
    draft.observe(edited(DateFieldEdit::Step,false),&field,true,false);
    assert_eq!(draft.observe(enter(false,false,false,false),&field,true,false),Outcome::Restore);
    draft.observe(edited(DateFieldEdit::WholeClear,true),&field,true,false);
    assert_eq!(draft.observe(enter(false,false,false,false),&field,false,false),Outcome::Restore);
    draft.observe(edited(DateFieldEdit::WholeClear,true),&field,true,false);
    assert_eq!(draft.observe(enter(false,false,false,false),&field,true,false),Outcome::Offer{value:None,intent:DateCommitIntent::Clear});
    draft.rehydrate(None);
    draft.observe(edited(DateFieldEdit::WholeClear,false),&field,true,false);
    assert_eq!(draft.observe(enter(false,false,false,false),&field,true,false),Outcome::Restore);
}
#[test]
fn calendar_same_day_and_today_non_replay_cancel_and_owner_readback(){
    let mut draft=Draft::new(Some(d(15)));
    assert_eq!(draft.calendar(d(15),false),Outcome::Offer{value:Some(d(15)),intent:DateCommitIntent::Calendar});
    assert_eq!(draft.escape(),Outcome::CancelAndRestore);
    assert_eq!(draft.base(),Some(d(15)));
    assert_eq!(draft.calendar(d(16),true),Outcome::Offer{value:Some(d(16)),intent:DateCommitIntent::Today});
    // Actual source may normalize differently. No optimistic base or replay.
    assert_eq!(draft.base(),Some(d(15)));draft.rehydrate(Some(d(18)));
    assert_eq!(draft.base(),Some(d(18)));assert!(!draft.pending());
    let field=DateFieldState::new(Some(d(18)));
    assert_eq!(draft.observe(DateFieldGesture::Blur,&field,true,false),Outcome::Restore);
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),Outcome::None);
}

#[test]
fn dirty_calendar_seed_anchor_toggle_preserve_away_and_escape_discard(){
    let mut draft=Draft::new(Some(d(10)));
    let field=DateFieldState::new(Some(d(15)));
    draft.observe(edited(DateFieldEdit::Digit,true),&field,true,false);
    assert!(draft.dirty());
    assert_eq!(draft.calendar_seed(&field),Some(d(15)));
    assert_eq!(draft.base(),Some(d(10)),"opening calendar does not change owner");
    draft.composite_blur(&field);
    assert_eq!(draft.calendar_seed(&field),Some(d(15)));
    assert_eq!(draft.observe(enter(true,false,false,false),&field,true,false),
        Outcome::Offer{value:Some(d(15)),intent:DateCommitIntent::Typed});
    draft.rehydrate(Some(d(10)));
    draft.observe(edited(DateFieldEdit::Digit,true),&field,true,false);
    assert_eq!(draft.observe(DateFieldGesture::Blur,&field,true,false),Outcome::Restore);
    assert_eq!(draft.calendar_seed(&field),Some(d(10)));
    assert!(!draft.dirty());
}
#[test]
fn invalid_intra_composite_blur_cannot_promote_normalized_day_or_null(){
    let mut draft=Draft::new(Some(d(10)));
    let incomplete=DateFieldState::new(None);
    let normalized=DateFieldState::new(Some(d(30)));
    draft.observe(edited(DateFieldEdit::Digit,true),&incomplete,true,false);
    draft.composite_blur(&normalized);
    assert_eq!(draft.calendar_seed(&normalized),Some(d(10)));
    assert_eq!(draft.observe(enter(true,false,false,false),&normalized,true,false),Outcome::Restore);
    draft.observe(edited(DateFieldEdit::WholeClear,true),&incomplete,true,false);
    draft.composite_blur(&incomplete);
    assert_eq!(draft.calendar_seed(&incomplete),None,"only view seed, not a source offer");
    assert_eq!(draft.base(),Some(d(10)));
    draft.escape();
    assert_eq!(draft.observe(enter(false,false,false,false),&incomplete,true,false),Outcome::None);
}
