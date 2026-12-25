// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use rune::{Cx,El,Env,Key,KeyEvent,Mods,Runtime,Tx,col,el};
use rune::runtime::AppDriver;
use rune_kit_core::{DateField,DateFieldEdit,DateFieldGesture,DateFieldState,DateOrder,DateValue,Kit};

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Proposal{Typed(DateValue),Clear}
struct State{
    epoch:u64, date:DateFieldState, owner:Option<DateValue>,
    dirty:bool, explicit_clear:bool, read_only:bool, disabled:bool,
    default_calls:u32,
    retire_after_clear:bool, replace_after_clear:bool, retire_on_whole_gesture:bool, replace_on_key:bool, replace_on_commit:bool, blur_hooks:u32, stable_key:bool, future:bool, signals:Vec<DateFieldGesture>,
    proposals:Vec<Proposal>,
}
fn d(y:i32,m:u8,day:u8)->DateValue{DateValue::new(y,m,day).unwrap()}
fn restore(s:&mut State){
    s.date.set_value(s.owner);s.dirty=false;s.explicit_clear=false;
}
fn action(s:&mut State,signal:DateFieldGesture,tx:&mut Tx){
    s.signals.push(signal);
    if s.retire_on_whole_gesture && matches!(signal,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace,..}) {
        s.epoch+=1;restore(s);tx.focus_when_shown("future",true);return;
    }
    match signal{
        DateFieldGesture::Edited{edit,changed}=>{
            match edit{
                DateFieldEdit::WholeClear=>{s.dirty=true;s.explicit_clear=true;}
                DateFieldEdit::WholeReplace | DateFieldEdit::Digit | DateFieldEdit::SegmentClear | DateFieldEdit::Paste=>{
                    s.dirty=true;s.explicit_clear=false;
                }
                DateFieldEdit::Step | DateFieldEdit::Limit | DateFieldEdit::Accessibility=>{
                    if changed {s.dirty=true;s.explicit_clear=false;}
                }
            }
        }
        DateFieldGesture::Enter{complete_before,invalid_before,shift,repeat}=>{
            if shift||repeat||!s.dirty{return}
            if s.explicit_clear && !s.date.has_draft() && s.date.value().is_none(){
                s.proposals.push(Proposal::Clear);s.owner=None;restore(s);return;
            }
            if complete_before && !invalid_before {
                if let Some(v)=s.date.value(){
                    s.proposals.push(Proposal::Typed(v));s.owner=Some(v);restore(s);
                    return
                }
            }
            // Incomplete/invalid draft cannot be silently promoted by native commit normalization.
            restore(s);
        }
        DateFieldGesture::Blur=>restore(s),
    }
}
fn view(s:&State,_:&mut Cx<State>)->El{
    let k=Kit::neutral(true);let ep=s.epoch;let mut layers=Vec::new();
    let field=DateField::new(&s.date).key(if s.stable_key {"date-stable".into()} else {format!("date-{ep}")}).label("Civil date")
        .date_order(DateOrder::Dmy).show_picker(false).whole_selection(true)
        .min(d(2025,1,1)).max(d(2027,12,31)).read_only(s.read_only).disabled(s.disabled)
        .on_edit_opt(move|s:&mut State|if s.epoch==ep&&!s.disabled{Some(&mut s.date)}else{None})
        .on_change_tx(|s:&mut State,v,tx|if v.is_none() {
            if s.retire_after_clear {
                // Same native key and same DateFieldState identity may be reused;
                // the captured exact owner occurrence still retires by epoch.
                s.epoch+=1;s.date.set_value(s.owner);tx.focus_when_shown("future",true);
            } else if s.replace_after_clear {
                // Even a caller retaining the same logical owner while replacing
                // the DateFieldState must not receive the old draft's next digit.
                s.date=DateFieldState::new(s.owner);tx.focus_when_shown("future",true);
            }
        })
        .on_key(|s:&mut State,e,tx|{
            if s.replace_on_key && matches!(e.key,Key::Text(_)){
                s.replace_on_key=false;s.date=DateFieldState::new(s.owner);tx.focus_when_shown("future",true);
                return false;
            }
            if e.key==Key::Escape{restore(s);true}else{false}
        })
        .on_commit_tx(|s:&mut State,_,tx|if s.replace_on_commit{
            s.replace_on_commit=false;s.date=DateFieldState::new(s.owner);tx.focus_when_shown("future",true);
        })
        .on_gesture(action)
        .on_focus_change(|s:&mut State,within,_|if !within{s.blur_hooks+=1;restore(s)})
        .build(&k,&mut layers);
    let mut body=col().size(420.,300.).padding(8.).gap(8.).child(field)
        .child(el().key("other").role("button").label("Other").size(120.,30.).focusable(true).on_press(|_:&mut State|{}))
        .child(el().key("default").role("button").label("Default").size(120.,30.).focusable(true).default_button().on_press(|s:&mut State|s.default_calls+=1));
    if s.future{
        body=body.child(el().key("future").role("button").label("Future").size(120.,30.).focusable(true).on_press(|_:&mut State|{}));
    }
    rune_kit_core::root(body,layers)
}
fn frames(rt:&mut Runtime<State>){for _ in 0..4{rt.frame(0.016);}}
fn mount()->Runtime<State>{
    let owner=Some(d(2026,4,15));
    let mut rt=Runtime::new(State{epoch:1,date:DateFieldState::new(owner),owner,
        dirty:false,explicit_clear:false,read_only:false,disabled:false,default_calls:0,retire_after_clear:false,replace_after_clear:false,retire_on_whole_gesture:false,replace_on_key:false,replace_on_commit:false,blur_hooks:0,stable_key:false,
        future:false,signals:vec![],proposals:vec![]
    },view,(420.,300.),Env::new(true,1.));
    frames(&mut rt);rt
}
fn click(rt:&mut Runtime<State>,key:&str){
    let r=rt.elements().into_iter().find(|e|e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing {key}")).rect;
    rt.pointer_down(r[0]+r[2]*0.5,r[1]+r[3]*0.5);rt.pointer_up(r[0]+r[2]*0.5,r[1]+r[3]*0.5);frames(rt);
}
fn ev(key:Key)->KeyEvent{KeyEvent{key,mods:Mods::default()}}
fn send(rt:&mut Runtime<State>,key:Key){rt.key(ev(key));frames(rt);}
fn text(rt:&mut Runtime<State>,s:&str){for ch in s.chars(){send(rt,Key::Text(ch.to_string()));}}
fn all(rt:&mut Runtime<State>){
    send(rt,Key::Command('a'));assert!(rt.state.date.whole_selected(),"real whole selection not just a key log");
}
#[test]fn same_complete_date_retype_from_later_segment_first_native_digit_preserved(){
    let mut rt=mount();click(&mut rt,"date-1-year");
    send(&mut rt,Key::Enter);
    assert!(rt.state.proposals.is_empty(),"untouched Enter never submits");
    all(&mut rt);
    text(&mut rt,"1");assert_eq!(rt.presented_focus_key(),Some("date-1-day"));
    text(&mut rt,"5");
    assert_eq!(rt.state.date.day(),Some(15),"first digit not lost on focus reroute");
    assert_eq!(rt.presented_focus_key(),Some("date-1-month"));
    text(&mut rt,"04");assert_eq!(rt.presented_focus_key(),Some("date-1-year"));
    text(&mut rt,"2026");
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert!(rt.state.proposals.is_empty());
    send(&mut rt,Key::Enter);
    assert_eq!(rt.state.proposals,vec![Proposal::Typed(d(2026,4,15))],"deliberate identical civil day offered once");
    send(&mut rt,Key::Enter);rt.repeat_key(ev(Key::Enter));frames(&mut rt);
    assert_eq!(rt.state.proposals.len(),1);
    assert!(rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace,..})));
}
#[test]fn incomplete_segment_and_whole_keyboard_clear_are_distinct(){
    let mut rt=mount();click(&mut rt,"date-1-day");send(&mut rt,Key::Backspace);
    assert!(rt.state.date.has_draft());assert_eq!(rt.state.date.value(),None);
    send(&mut rt,Key::Enter);assert!(rt.state.proposals.is_empty());
    assert_eq!(rt.state.owner,Some(d(2026,4,15)));
    all(&mut rt);send(&mut rt,Key::Delete);
    assert!(!rt.state.date.has_draft());assert!(rt.state.explicit_clear);
    assert!(rt.state.proposals.is_empty());
    rt.repeat_key(ev(Key::Enter));frames(&mut rt);assert!(rt.state.proposals.is_empty());
    send(&mut rt,Key::Enter);assert_eq!(rt.state.proposals,vec![Proposal::Clear]);
    send(&mut rt,Key::Enter);assert_eq!(rt.state.proposals.len(),1);
}
#[test]fn exact_real_blur_and_escape_cancel_dirty_date(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    text(&mut rt,"16");assert!(rt.state.dirty);assert_eq!(rt.state.date.value(),Some(d(2026,4,16)));
    click(&mut rt,"other");assert_eq!(rt.presented_focus_key(),Some("other"));
    assert!(rt.state.proposals.is_empty());assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert!(rt.state.signals.contains(&DateFieldGesture::Blur));
    click(&mut rt,"date-1-year");all(&mut rt);send(&mut rt,Key::Backspace);
    send(&mut rt,Key::Escape);assert!(!rt.state.dirty&&!rt.state.date.whole_selected());
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));send(&mut rt,Key::Enter);
    assert!(rt.state.proposals.is_empty());
}
#[test]fn successful_paste_is_dirty_even_same_value_but_no_implicit_commit(){
    let mut rt=mount();click(&mut rt,"date-1-month");all(&mut rt);
    send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-15")));frames(&mut rt);
    assert!(!rt.state.date.whole_selected());assert!(rt.state.dirty);
    assert!(rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::Paste,..})));
    assert!(rt.state.proposals.is_empty());
    send(&mut rt,Key::Enter);assert_eq!(rt.state.proposals,vec![Proposal::Typed(d(2026,4,15))]);
}
#[test]fn native_invalid_before_normalization_observed_and_owner_safe(){
    let mut rt=mount();click(&mut rt,"date-1-year");text(&mut rt,"2028");
    assert!(rt.state.date.is_invalid());
    send(&mut rt,Key::Enter);
    assert!(rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Enter{invalid_before:true,..})));
    assert!(rt.state.proposals.is_empty());assert_eq!(rt.state.owner,Some(d(2026,4,15)));
}
#[test]fn guarded_reentry_cannot_signal_or_redirect_after_retiring_source(){
    let mut rt=mount();click(&mut rt,"date-1-year");all(&mut rt);
    rt.update(|s,_|s.retire_after_clear=true);frames(&mut rt);
    text(&mut rt,"1");
    assert_eq!(rt.state.epoch,2);
    assert!(!rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace|DateFieldEdit::Digit,..})));
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
    assert!(rt.state.proposals.is_empty());
}
#[test]fn retired_raw_selection_key_does_not_cancel_future_focus_or_offer_source(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    let held={
        let t=&rt.core().tree;
        let e=rt.elements().into_iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap();
        t.node_by_id(t.id_of_path(&e.path).unwrap()).unwrap().focus.key.clone().unwrap()
    };
    rt.update(|s,tx|{s.epoch+=1;s.date=DateFieldState::new(s.owner);tx.focus("other",true);});
    frames(&mut rt);
    rt.update(|_,tx|tx.focus_when_shown("future",true));frames(&mut rt);
    let n=rt.state.signals.len();
    let mut tx=Tx::default();
    {
        let (core,mut app)=rt.split_mut();
        for k in [Key::Command('a'),Key::Backspace,Key::Enter,Key::Text("1".into())]{
            assert!(!held(app.states(),&ev(k),&mut tx));
        }
        core.latch_focus(&mut tx);
    }
    frames(&mut rt);assert_eq!(rt.state.signals.len(),n);
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));assert!(rt.state.proposals.is_empty());
}
#[test]fn readonly_and_disabled_whole_selection_and_owner_action_are_inert(){
    let mut rt=mount();rt.update(|s,_|s.read_only=true);frames(&mut rt);click(&mut rt,"date-1-day");
    send(&mut rt,Key::Command('a'));send(&mut rt,Key::Backspace);send(&mut rt,Key::Enter);
    assert!(!rt.state.date.whole_selected());assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert!(rt.state.proposals.is_empty());
    rt.update(|s,_|{s.read_only=false;s.disabled=true;});frames(&mut rt);
    assert!(!rt.elements().iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap().focusable);
}

#[test]fn extended_native_modifier_states_do_not_edit_or_offer_and_unsupported_shortcuts_preserve_selection(){
    let mut rt=mount();click(&mut rt,"date-1-year");all(&mut rt);
    let before=rt.state.signals.len();
    for mods in [
        rune::KeyModifierState::default().with_alt_graph(true),
        rune::KeyModifierState::default().with_hyper(true),
        rune::KeyModifierState::default().with_xkb_meta(true),
    ] {
        rt.set_key_modifier_state(mods);
        for key in [Key::Command('a'),Key::Backspace,Key::Delete,Key::Text("1".into()),
            Key::Home,Key::End,Key::Enter,Key::Up,Key::Down,Key::PageUp,Key::PageDown,
            Key::Left,Key::Right,Key::Escape] {
            send(&mut rt,key.clone());
            assert!(rt.state.date.whole_selected(),"unsupported {mods:?}/{key:?} lost exact whole selection");
            assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
            assert_eq!(rt.state.signals.len(),before);
            assert!(rt.state.proposals.is_empty());
            assert_eq!(rt.state.default_calls,0);
        }
    }
    // Lock states are not extended command modifiers.
    rt.set_key_modifier_state(rune::KeyModifierState::default().with_num_lock(true));
    for key in [Key::Backspace,Key::Delete] {
        rt.key(KeyEvent{key,mods:Mods::SHIFT});frames(&mut rt);
        assert!(rt.state.date.whole_selected());
        assert_eq!(rt.state.signals.len(),before);
    }
    send(&mut rt,Key::Command('c'));
    send(&mut rt,Key::Text("q".into()));
    assert!(rt.state.date.whole_selected());assert_eq!(rt.state.signals.len(),before);
    send(&mut rt,Key::Delete);assert!(rt.state.explicit_clear);
    send(&mut rt,Key::Enter);assert_eq!(rt.state.proposals,vec![Proposal::Clear]);
}
#[test]fn same_native_key_and_state_id_but_new_owner_cannot_receive_old_whole_replacement_digit(){
    let mut rt=mount();rt.update(|s,_|s.stable_key=true);frames(&mut rt);
    click(&mut rt,"date-stable-year");all(&mut rt);
    rt.update(|s,_|s.retire_after_clear=true);frames(&mut rt);
    text(&mut rt,"1");assert_eq!(rt.state.epoch,2);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert!(!rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace|DateFieldEdit::Digit,..})));
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
}
#[test]fn state_replacement_during_whole_edit_change_cannot_receive_observer_or_next_digit(){
    let mut rt=mount();click(&mut rt,"date-1-year");all(&mut rt);
    rt.update(|s,_|s.replace_after_clear=true);frames(&mut rt);
    text(&mut rt,"1");assert_eq!(rt.state.epoch,1);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert!(!rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace|DateFieldEdit::Digit,..})));
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
}

#[test]fn genuine_shift_digit_text_can_replace_whole_draft_for_keyboard_layouts_needing_shift(){
    let mut rt=mount();click(&mut rt,"date-1-year");all(&mut rt);
    rt.key(KeyEvent{key:Key::Text("1".into()),mods:Mods::SHIFT});frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("date-1-day"));
    send(&mut rt,Key::Text("5".into()));assert_eq!(rt.state.date.day(),Some(15));
    assert!(rt.state.proposals.is_empty());
}
#[test]fn occurrence_retired_during_whole_gesture_cannot_rebase_following_digit_or_focus(){
    let mut rt=mount();rt.update(|s,_|{s.stable_key=true;s.retire_on_whole_gesture=true;});frames(&mut rt);
    click(&mut rt,"date-stable-year");all(&mut rt);text(&mut rt,"1");
    assert_eq!(rt.state.epoch,2);
    assert!(rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::WholeReplace,..})));
    assert!(!rt.state.signals.iter().any(|g|matches!(g,DateFieldGesture::Edited{edit:DateFieldEdit::Digit,..})));
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
}


#[test]fn actual_key_hook_that_replaces_same_occurrence_state_cannot_forward_old_digit(){
    let mut rt=mount();click(&mut rt,"date-1-year");all(&mut rt);
    rt.update(|s,_|s.replace_on_key=true);frames(&mut rt);
    let signals=rt.state.signals.len();
    text(&mut rt,"1");
    assert_eq!(rt.state.epoch,1);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    assert_eq!(rt.state.signals.len(),signals);
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
}
#[test]fn blur_commit_replacing_same_occurrence_state_suppresses_old_focus_observer(){
    let mut rt=mount();click(&mut rt,"date-1-day");text(&mut rt,"1");
    rt.update(|s,_|s.replace_on_commit=true);frames(&mut rt);
    let hooks=rt.state.blur_hooks;let signals=rt.state.signals.len();
    click(&mut rt,"other");
    assert!(!rt.state.replace_on_commit,"actual blur commit must run original callback");
    assert_eq!(rt.state.epoch,1);assert_eq!(rt.state.blur_hooks,hooks);
    assert_eq!(rt.state.signals.len(),signals,"retired state receives no old blur gesture");
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));
    rt.update(|s,_|s.future=true);frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("future"));
}

#[test]fn newer_real_digit_in_same_focused_field_supersedes_pending_clipboard(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
    // Same document, same state identity, same focused segment. No mount ABA.
    text(&mut rt,"1");let value=rt.state.date.value();let day=rt.state.date.day();
    let before=rt.state.signals.len();
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-22")));frames(&mut rt);
    assert_eq!(rt.state.date.value(),value);assert_eq!(rt.state.date.day(),day);
    assert_eq!(rt.state.signals.len(),before);
    assert!(rt.state.proposals.is_empty());
    send(&mut rt,Key::Command('v'));let fresh=rt.take_clipboard_read_requests();assert_eq!(fresh.len(),1);
    assert!(rt.complete_clipboard_read(fresh[0].id,rune::ClipboardContent::new("2026-04-24")));frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,24)));
}
#[test]fn real_focus_away_back_same_occurrence_invalidates_pending_clipboard(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
    click(&mut rt,"other");assert_eq!(rt.presented_focus_key(),Some("other"));
    click(&mut rt,"date-1-day");assert_eq!(rt.presented_focus_key(),Some("date-1-day"));
    let before=rt.state.signals.len();
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-22")));frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));assert_eq!(rt.state.signals.len(),before);
}
#[test]fn same_state_programmatic_restore_supersedes_pending_clipboard(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
    rt.update(|s,_|s.date.set_value(Some(d(2026,4,18))));frames(&mut rt);
    let before=rt.state.signals.len();
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-22")));frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,18)));assert_eq!(rt.state.signals.len(),before);
}

#[test]fn rejected_meaningful_actual_key_still_retires_earlier_clipboard_request(){
    for extended in [false,true] {
        let mut rt=mount();click(&mut rt,"date-1-day");
        send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
        let before=rt.state.signals.len();
        if extended {
            rt.set_key_modifier_state(rune::KeyModifierState::default().with_alt_graph(true));
            text(&mut rt,"1");
            rt.set_key_modifier_state(rune::KeyModifierState::default());
        }else{
            rt.key(KeyEvent{key:Key::Delete,mods:Mods::SHIFT});frames(&mut rt);
        }
        assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));assert_eq!(rt.state.signals.len(),before);
        assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-22")));frames(&mut rt);
        assert_eq!(rt.state.date.value(),Some(d(2026,4,15)));assert_eq!(rt.state.signals.len(),before);
    }
}
#[test]fn modifier_only_and_lock_state_do_not_cancel_same_focused_clipboard_request(){
    let mut rt=mount();click(&mut rt,"date-1-day");
    send(&mut rt,Key::Command('v'));let req=rt.take_clipboard_read_requests();assert_eq!(req.len(),1);
    let before=rt.state.signals.len();
    send(&mut rt,Key::Modifier{modifier:rune::Modifier::ShiftLeft,pressed:true});
    send(&mut rt,Key::Modifier{modifier:rune::Modifier::ShiftLeft,pressed:false});
    rt.set_key_modifier_state(rune::KeyModifierState::default().with_num_lock(true));
    send(&mut rt,Key::NumLock);
    assert_eq!(rt.state.signals.len(),before);
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-04-22")));frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(d(2026,4,22)));
}
