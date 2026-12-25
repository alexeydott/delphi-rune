// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use rune::{Cx, El, Env, Key, KeyEvent, Mods, Runtime, Tx, col, el};
use rune::runtime::AppDriver;
use rune_kit_core::{DateField, DateFieldState, DatePicker, DatePickerState, DateValue, Kit};

struct Probe {
    epoch: u64,
    date: DateFieldState,
    picker: DatePickerState,
    stable_key: bool,
    read_only: bool,
    disabled: bool,
    show_calendar: bool,
    show_future: bool,
    retire_on_change: bool,
    stale_accesses: usize,
    key_hooks: usize,
    focus_hooks: usize,
    changes: Vec<Option<DateValue>>,
    commits: Vec<Option<DateValue>>,
    owner_value: Option<DateValue>,
    owner_commits: Vec<Option<DateValue>>,
    selections: Vec<DateValue>,
    escapes: usize,
}
fn value(y:i32,m:u8,d:u8)->DateValue {DateValue::new(y,m,d).unwrap()}
fn view(s:&Probe,_:&mut Cx<Probe>)->El {
    let k=Kit::neutral(true);
    let epoch=s.epoch;
    let mut layers=vec![];
    let field=DateField::new(&s.date)
        .key(if s.stable_key {"date-stable".to_owned()} else {format!("date-{epoch}")})
        .label("Civil date")
        // Explicitly request built-in picker: the standalone guarded field must
        // still not mount it. A separately guarded owner calendar appears below.
        .show_picker(true)
        .read_only(s.read_only).disabled(s.disabled)
        .min(value(2024,1,1)).max(value(2027,12,31))
        .on_edit_opt(move|s:&mut Probe|{
            if s.epoch==epoch && !s.disabled {
                Some(&mut s.date)
            } else {
                s.stale_accesses+=1;
                None
            }
        })
        .on_key(|s:&mut Probe,_:&KeyEvent,_:&mut Tx|{s.key_hooks+=1;false})
        .on_focus_change(|s:&mut Probe,_,_|s.focus_hooks+=1)
        .on_change_tx(|s:&mut Probe,v,tx|{
            s.changes.push(v);
            if s.retire_on_change {
                s.epoch+=1;
                s.date=DateFieldState::new(Some(value(2027,5,16)));
                tx.focus_when_shown("future",true);
            }
        })
        .on_commit(|s:&mut Probe,v|{
            s.commits.push(v);
            // The proposed Ribbon owner accepts complete civil values only from the segmented
            // field. A partial field (including a null native commit) cannot clear the owner.
            if let Some(v)=v {
                if !s.date.is_invalid() && s.date.year()==Some(v.year())
                    && s.date.month()==Some(v.month()) && s.date.day()==Some(v.day())
                    && s.owner_value!=Some(v) {
                    s.owner_value=Some(v);
                    s.owner_commits.push(Some(v));
                }
            }
        })
        .build(&k,&mut layers);
    let mut body=col().size(520.,620.).padding(8.).gap(6.)
        .child(field)
        .child(el().key("other").role("button").label("Other task").size(120.,30.).focusable(true).on_press(|_:&mut Probe|{}));
    body=body.child(el().key("clear").role("button").label("Clear date").size(120.,30.)
        .focusable(!s.disabled&&!s.read_only).disabled(s.disabled||s.read_only)
        .on_press(move|s:&mut Probe|{
            if s.epoch==epoch && !s.disabled && !s.read_only && s.owner_value.is_some() {
                s.date.set_value(None);
                s.owner_value=None;
                s.owner_commits.push(None);
            }
        }));
    if s.show_future {
        body=body.child(el().key("future").role("button").label("Future task").size(120.,30.).focusable(true).on_press(|_:&mut Probe|{}));
    }
    if s.show_calendar {
        body=body.child(DatePicker::new(&s.picker).key(format!("cal-{epoch}"))
            .min(value(2026,4,1)).max(value(2026,5,31))
            .on_edit_opt(move |s:&mut Probe|{
                if s.epoch==epoch && s.show_calendar {
                    Some(&mut s.picker)
                } else {
                    s.stale_accesses+=1;
                    None
                }
            })
            .on_select(|s:&mut Probe,v|s.selections.push(v))
            .on_escape(|s:&mut Probe,_|s.escapes+=1)
            .build(&k));
    }
    rune_kit_core::root(body,layers)
}
fn mount(stable_key:bool,show_calendar:bool)->Runtime<Probe>{
    let mut rt=Runtime::new(Probe{
        epoch:1,date:DateFieldState::new(Some(value(2026,4,15))),
        picker:DatePickerState::new(Some(value(2026,4,15))),
        stable_key,read_only:false,disabled:false,show_calendar,show_future:false,
        retire_on_change:false,stale_accesses:0,key_hooks:0,focus_hooks:0,
        changes:vec![],commits:vec![],owner_value:Some(value(2026,4,15)),owner_commits:vec![],selections:vec![],escapes:0
    },view,(520.,620.),Env::new(true,1.));
    frames(&mut rt);
    rt
}
fn frames(rt:&mut Runtime<Probe>){for _ in 0..4{rt.frame(0.016);}}
fn click(rt:&mut Runtime<Probe>,key:&str){
    let r=rt.elements().into_iter().find(|e|e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing {key}")).rect;
    rt.pointer_down(r[0]+r[2]*0.5,r[1]+r[3]*0.5);
    rt.pointer_up(r[0]+r[2]*0.5,r[1]+r[3]*0.5);
    frames(rt);
}
fn event(key:Key)->KeyEvent{KeyEvent{key,mods:Mods::default()}}
fn send_key(rt:&mut Runtime<Probe>,key:Key){rt.key(event(key));frames(rt);}
fn replace(rt:&mut Runtime<Probe>){
    rt.update(|s,tx|{s.epoch=2;s.date=DateFieldState::new(Some(value(2027,5,16)));tx.focus("other",true);});
    frames(rt);
    assert_eq!(rt.presented_focus_key(),Some("other"));
}
fn pending_future(rt:&mut Runtime<Probe>){
    rt.update(|_,tx|tx.focus_when_shown("future",true));
    frames(rt);
}
fn show_future(rt:&mut Runtime<Probe>){
    rt.update(|s,_|s.show_future=true);
    frames(rt);
    assert_eq!(rt.presented_focus_key(),Some("future"),"retired handler cancelled a legitimate unrelated future focus");
}
#[test]
fn retired_raw_field_press_step_key_focus_and_a11y_are_noops(){
    let mut rt=mount(false,false);
    let (press,focus,key,step,set,limit)={
        let tree=&rt.core().tree;
        let elements=rt.elements();
        let root=elements.iter().find(|e|e.role=="group"&&e.key.as_deref()==Some("date-1")).unwrap();
        let day=elements.iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap();
        let r=tree.node_by_id(tree.id_of_path(&root.path).unwrap()).unwrap();
        let d=tree.node_by_id(tree.id_of_path(&day.path).unwrap()).unwrap();
        (r.handlers.on_press.clone().unwrap(),r.handlers.on_focus_within_change.clone().unwrap(),
         d.focus.key.clone().unwrap(),d.focus.step.clone().unwrap(),d.focus.set_value.clone().unwrap(),
         d.focus.step_limit.clone().unwrap())
    };
    replace(&mut rt);
    pending_future(&mut rt);
    let before=(rt.state.key_hooks,rt.state.focus_hooks,rt.state.changes.len(),rt.state.commits.len());
    let accesses=rt.state.stale_accesses;
    let mut tx=Tx::default();
    {
        let (core,mut app)=rt.split_mut();
        press(app.states(),&mut tx);
        focus(app.states(),false,&mut tx);
        focus(app.states(),true,&mut tx);
        step(app.states(),1,&mut tx);
        set(app.states(),19.,&mut tx);
        limit(app.states(),true,&mut tx);
        for k in [Key::Enter,Key::Left,Key::Right,Key::Backspace,Key::Up,Key::Text("2".into()),Key::Command('v')] {
            assert!(!key(app.states(),&event(k),&mut tx));
        }
        core.latch_focus(&mut tx);
    }
    frames(&mut rt);
    assert!(rt.state.stale_accesses>=accesses+13,"raw old native handlers actually ran");
    assert_eq!((rt.state.key_hooks,rt.state.focus_hooks,rt.state.changes.len(),rt.state.commits.len()),before);
    assert_eq!(rt.state.date.value(),Some(value(2027,5,16)));
    assert_eq!(rt.presented_focus_key(),Some("other"));
    assert!(rt.take_clipboard_read_requests().is_empty(),"stale field must not request clipboard data");
    show_future(&mut rt);
}
#[test]
fn current_field_keyboard_a11y_readonly_disabled_and_no_builtin_picker(){
    let mut rt=mount(false,false);
    assert!(!rt.elements().iter().any(|e|e.key.as_deref()==Some("date-1-picker")));
    click(&mut rt,"date-1-day");
    send_key(&mut rt,Key::Up);
    assert_eq!(rt.state.date.value(),Some(value(2026,4,16)));
    assert_eq!(rt.state.commits,vec![Some(value(2026,4,16))]);
    // The canonical Linux bridge deliberately does not enable Rune a11y-tree.
    // Its keyed semantic API is therefore an explicit false/no-op. Still test
    // the *actual current presented spinbutton* SetValue handler, which is the
    // same native handler the tree-enabled semantic dispatcher resolves.
    let current_set = {
        let tree=&rt.core().tree;
        let elements=rt.elements();
        let day=elements.iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap();
        assert_eq!(day.role,"spinbutton");
        assert!(day.focusable && day.rect[2]>0. && day.rect[3]>0.);
        assert_eq!(rt.presented_focus_key(),Some("date-1-day"));
        tree.node_by_id(tree.id_of_path(&day.path).unwrap()).unwrap().focus.set_value.clone().expect("currently presented writable spinbutton SetValue")
    };
    #[cfg(all(target_os="linux",not(feature="date-test-a11y")))]
    {
        assert!(!rt.accessibility_action("date-1-day",rune::a11y::Action::SetValue,Some(rune::a11y::ActionData::NumericValue(21.))));
        assert_eq!(rt.state.date.value(),Some(value(2026,4,16)));
        let mut tx=Tx::default();
        let (core,mut app)=rt.split_mut();
        current_set(app.states(),21.,&mut tx);
        core.latch_focus(&mut tx);
    }
    #[cfg(not(all(target_os="linux",not(feature="date-test-a11y"))))]
    {
        drop(current_set);
        assert!(rt.accessibility_action("date-1-day",rune::a11y::Action::SetValue,Some(rune::a11y::ActionData::NumericValue(21.))));
    }
    frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(value(2026,4,21)));
    rt.update(|s,_|s.read_only=true);
    frames(&mut rt);
    {
        let tree=&rt.core().tree;
        let elements=rt.elements();
        let day=elements.iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap();
        assert_eq!(day.role,"spinbutton");
        assert!(day.focusable);
        assert!(tree.node_by_id(tree.id_of_path(&day.path).unwrap()).unwrap().focus.set_value.is_none(),"read-only presented node exposes no SetValue");
    }
    click(&mut rt,"date-1-day");
    send_key(&mut rt,Key::Up);
    assert_eq!(rt.state.date.value(),Some(value(2026,4,21)));
    rt.update(|s,_|{s.read_only=false;s.disabled=true;});
    frames(&mut rt);
    assert!(!rt.elements().iter().find(|e|e.key.as_deref()==Some("date-1-day")).unwrap().focusable);
}
#[test]
fn reentrant_change_retires_chained_commit_and_auto_advance(){
    let mut rt=mount(false,false);
    click(&mut rt,"date-1-day");
    rt.update(|s,_|s.retire_on_change=true);frames(&mut rt);
    send_key(&mut rt,Key::Up);
    assert_eq!(rt.state.changes,vec![Some(value(2026,4,16))]);
    assert!(rt.state.commits.is_empty(),"no chained commit after OnChange retired the field");
    assert_eq!(rt.state.date.value(),Some(value(2027,5,16)));
    show_future(&mut rt);
    let mut rt=mount(false,false);
    click(&mut rt,"date-1-month");
    rt.update(|s,_|s.retire_on_change=true);frames(&mut rt);
    send_key(&mut rt,Key::Text("8".into()));
    assert_eq!(rt.state.changes,vec![Some(value(2026,8,15))]);
    assert_eq!(rt.state.date.value(),Some(value(2027,5,16)));
    show_future(&mut rt);
}
#[test]
fn delayed_paste_cannot_cross_same_key_and_state_id_occurrence_change(){
    let mut rt=mount(true,false);
    click(&mut rt,"date-stable-day");
    send_key(&mut rt,Key::Command('v'));
    let req=rt.take_clipboard_read_requests();
    assert_eq!(req.len(),1);
    rt.update(|s,_|s.epoch+=1); // exact same DateFieldState and prefix, new logical occurrence
    frames(&mut rt);
    assert_eq!(rt.presented_focus_key(),Some("date-stable-day"));
    let old=rt.state.stale_accesses;
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-09-09")));
    frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(value(2026,4,15)));
    assert!(rt.state.commits.is_empty()&&rt.state.changes.is_empty());
    assert!(rt.state.stale_accesses>old,"same slot/prefix was still mounted, original optional lens guard actually ran");
    send_key(&mut rt,Key::Command('v'));
    let req=rt.take_clipboard_read_requests();
    assert_eq!(req.len(),1);
    assert!(rt.complete_clipboard_read(req[0].id,rune::ClipboardContent::new("2026-09-09")));
    frames(&mut rt);
    assert_eq!(rt.state.date.value(),Some(value(2026,9,9)));
    assert_eq!(rt.state.commits,vec![Some(value(2026,9,9))]);
}
#[test]
fn calendar_actual_navigation_and_retired_day_handlers(){
    let mut rt=mount(false,true);
    click(&mut rt,"cal-1-day-2026-04-15");
    assert_eq!(rt.state.selections,vec![value(2026,4,15)]);
    send_key(&mut rt,Key::Right);
    assert_eq!(rt.presented_focus_key(),Some("cal-1-day-2026-04-16"));
    send_key(&mut rt,Key::Enter);
    assert_eq!(rt.state.selections,vec![value(2026,4,15),value(2026,4,16)]);
    send_key(&mut rt,Key::Escape);
    assert_eq!(rt.state.escapes,1);
    let (key,press)={
        let tree=&rt.core().tree;
        let day=rt.elements().into_iter().find(|e|e.key.as_deref()==Some("cal-1-day-2026-04-16")).unwrap();
        let d=tree.node_by_id(tree.id_of_path(&day.path).unwrap()).unwrap();
        (d.focus.key.clone().unwrap(),d.handlers.on_press.clone().unwrap())
    };
    rt.update(|s,tx|{s.show_calendar=false;tx.focus("other",true);});
    frames(&mut rt);
    pending_future(&mut rt);
    let old=rt.state.stale_accesses;
    let mut tx=Tx::default();
    {
        let (core,mut app)=rt.split_mut();
        for k in [Key::Right,Key::Enter,Key::Escape] {assert!(!key(app.states(),&event(k),&mut tx));}
        press(app.states(),&mut tx);
        core.latch_focus(&mut tx);
    }
    frames(&mut rt);
    assert!(rt.state.stale_accesses>=old+4);
    assert_eq!(rt.state.selections.len(),2);
    assert_eq!(rt.state.escapes,1);
    show_future(&mut rt);
}

#[test]
fn partial_or_invalid_commit_cannot_clear_civil_owner_explicit_clear_once(){
    let mut rt=mount(false,false);
    click(&mut rt,"date-1-day");
    send_key(&mut rt,Key::Backspace);
    assert_eq!(rt.state.date.value(),None);
    assert!(rt.state.date.has_draft(),"remaining year and month are partial, not an explicit clear");
    // A leading zero on the incomplete day is still an unresolved digit buffer.
    send_key(&mut rt,Key::Text("0".into()));
    assert!(rt.state.date.has_draft()&&rt.state.date.value().is_none());
    send_key(&mut rt,Key::Enter);
    assert_eq!(rt.state.owner_value,Some(value(2026,4,15)));
    assert!(rt.state.owner_commits.is_empty());
    click(&mut rt,"other");
    assert_eq!(rt.state.owner_value,Some(value(2026,4,15)));
    assert!(rt.state.owner_commits.is_empty(),"partial Enter and blur must not publish null");
    assert!(rt.state.commits.contains(&None),"native partial commit really occurred, owner refused it");
    click(&mut rt,"clear");
    assert_eq!(rt.state.owner_value,None);
    assert!(!rt.state.date.has_draft());
    assert_eq!(rt.state.owner_commits,vec![None]);
    click(&mut rt,"clear");
    assert_eq!(rt.state.owner_commits,vec![None],"duplicate explicit clear is inert");
}

mod legacy_differential {
    use super::*;
    use rune_kit_core::{DateTimeField, DateTimeFieldState, DateTimeValue, TimeField, TimeFieldState, TimeValue};
    struct Fields {
        date: DateFieldState,
        time: TimeFieldState,
        datetime: DateTimeFieldState,
        reads: [usize;3],
        changes: [usize;3],
        commits: [usize;3],
    }
    fn view(s:&Fields,_:&mut Cx<Fields>)->El{
        let k=Kit::neutral(true);
        let mut layers=Vec::new();
        let date=DateField::new(&s.date).key("legacy-date")
            .on_edit(|s:&mut Fields|{s.reads[0]+=1;&mut s.date})
            .on_change(|s:&mut Fields,_|s.changes[0]+=1)
            .on_commit(|s:&mut Fields,_|s.commits[0]+=1)
            .build(&k,&mut layers);
        let time=TimeField::new(&s.time).key("legacy-time")
            .on_edit(|s:&mut Fields|{s.reads[1]+=1;&mut s.time})
            .on_change(|s:&mut Fields,_|s.changes[1]+=1)
            .on_commit(|s:&mut Fields,_|s.commits[1]+=1)
            .build(&k);
        let dt=DateTimeField::new(&s.datetime).key("legacy-datetime")
            .on_edit(|s:&mut Fields|{s.reads[2]+=1;&mut s.datetime})
            .on_change(|s:&mut Fields,_|s.changes[2]+=1)
            .on_commit(|s:&mut Fields,_|s.commits[2]+=1)
            .build_with_picker(&k,&mut layers);
        rune_kit_core::root(col().size(520.,620.).padding(8.).gap(8.).children([date,time,dt]),layers)
    }
    fn render(rt:&mut Runtime<Fields>){for _ in 0..4{rt.frame(0.016);}}
    fn click(rt:&mut Runtime<Fields>,key:&str){
        let r=rt.elements().into_iter().find(|e|e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing {key}")).rect;
        rt.pointer_down(r[0]+r[2]*0.5,r[1]+r[3]*0.5);
        rt.pointer_up(r[0]+r[2]*0.5,r[1]+r[3]*0.5);
        render(rt);
    }
    #[test]
    fn infallible_date_time_datetime_keep_one_lookup_per_raw_step_and_live_attached_picker(){
        let mut rt=Runtime::new(Fields{
            date:DateFieldState::new(Some(value(2026,4,15))),
            time:TimeFieldState::new(TimeValue::new(9,30,0)),
            datetime:DateTimeFieldState::new(Some(DateTimeValue::new(value(2026,4,15),TimeValue::new(9,30,0).unwrap()))),
            reads:[0;3],changes:[0;3],commits:[0;3]
        },view,(520.,620.),Env::new(true,1.));
        render(&mut rt);
        let handlers={
            let tree=&rt.core().tree;
            let elements=rt.elements();
            ["legacy-date-day","legacy-time-hour","legacy-datetime-day"].map(|key|{
                let e=elements.iter().find(|e|e.key.as_deref()==Some(key)).unwrap();
                tree.node_by_id(tree.id_of_path(&e.path).unwrap()).unwrap().focus.step.clone().unwrap()
            })
        };
        let old=rt.state.reads;
        let mut tx=Tx::default();
        {
            let (_,mut app)=rt.split_mut();
            for h in handlers {h(app.states(),1,&mut tx);}
        }
        assert_eq!(rt.state.reads,[old[0]+1,old[1]+1,old[2]+1],"legacy owner lookup count must be unchanged");
        assert_eq!(rt.state.changes,[1;3]);
        assert_eq!(rt.state.commits,[1;3]);
        assert_eq!(rt.state.date.value(),Some(value(2026,4,16)));
        assert_eq!(rt.state.time.value(),TimeValue::new(10,30,0));
        assert_eq!(rt.state.datetime.value(),Some(DateTimeValue::new(value(2026,4,16),TimeValue::new(9,30,0).unwrap())));
        // Raw handler calls above checked access/notifications. Now use genuine rendered
        // legacy attached picker interactions, not the revocable standalone field path.
        rt.update(|_,_|{});render(&mut rt);
        click(&mut rt,"legacy-date-picker");
        assert!(rt.state.date.is_picker_open());
        click(&mut rt,"legacy-date-calendar-day-2026-04-19");
        assert_eq!(rt.state.date.value(),Some(value(2026,4,19)));
        assert!(!rt.state.date.is_picker_open());
        click(&mut rt,"legacy-datetime-picker");
        assert!(rt.state.datetime.is_picker_open());
        click(&mut rt,"legacy-datetime-calendar-day-2026-04-20");
        assert_eq!(rt.state.datetime.value(),Some(DateTimeValue::new(value(2026,4,20),TimeValue::new(9,30,0).unwrap())));
        assert!(!rt.state.datetime.is_picker_open());
    }
}
