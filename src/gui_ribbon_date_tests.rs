// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual rendered Ribbon DateField, retained segments, ownership and calendar.
//! Source-owned physical claims are deliberately a separate V2/native test.
use super::*;
use super::super::tests::{click, frames, key, rect, test_app_xml, Events};
use serde_json::Value;

const XML:&str=r#"<customUI><ribbon><tabs><tab id="home" label="Home">
<group id="period" label="Period">
<dateField id="day" label="Start" width="188" dateValue="2024-03-10"
 dateMin="2024-01-01" dateMax="2024-12-31" dateToday="2024-06-15"
 dateLocale="en-GB" showToday="true" onChange="Changed"/>
<dateField id="readonly" label="Read only" width="172" readOnly="true"
 dateValue="2024-04-12" onChange="Never"/>
</group><group id="other" label="Commands"><button id="ordinary" label="Apply" onAction="Ordinary"/></group>
</tab></tabs></ribbon></customUI>"#;

fn current(rt:&rune::Runtime<WindowState>,id:&str)->Address {
    let d=rt.state.ribbon_ui.dates.slots.values().find(|d|d.a.id==id&&d.mounted)
        .unwrap_or_else(||panic!("actual mounted DateField {id}"));
    d.a.clone()
}
fn value(rt:&rune::Runtime<WindowState>,o:&Owner,id:&str)->Option<String>{
    o.doc(&rt.state).unwrap().controls[id].date.as_ref().unwrap().value.clone()
}
fn revision(rt:&rune::Runtime<WindowState>,o:&Owner)->u64{o.doc(&rt.state).unwrap().revision}
fn events(e:&Events)->Vec<Value>{
    e.borrow().iter().filter(|(kind,v)|kind=="ribbon_change"&&v["id"]=="day")
        .map(|(_,v)|v.clone()).collect()
}
fn day_key(a:&Address)->String{format!("{}-day",a.key())}
fn draft(rt:&rune::Runtime<WindowState>,a:&Address)->Option<DateValue>{
    a.get(&rt.state).expect("same actual mounted occurrence").field.value()
}
fn panel_key(rt:&rune::Runtime<WindowState>)->String{
    rt.state.ribbon_ui.dates.calendar.as_ref().expect("actual calendar").a.key.clone()
}
fn open(rt:&mut rune::Runtime<WindowState>,a:&Address)->String{
    click(rt,&a.trigger());
    let k=panel_key(rt);
    let elements=rt.elements();
    let panel=elements.iter().find(|n|!n.exiting&&n.key.as_deref()==Some(k.as_str())).expect("actual rendered calendar panel");
    assert_eq!(panel.role,"dialog");
    assert!(panel.rect[2]>100.&&panel.rect[3]>100.);
    k
}

#[test]
fn actual_ribbon_date_dirty_explicit_enter_same_day_and_dismissal_are_distinct(){
    test_app_xml(675.,132.,XML,|rt,_host,o,e|{
        let a=current(rt,"day");
        let d=day_key(&a);
        assert!(rt.elements().iter().any(|n|!n.exiting&&n.key.as_deref()==Some(d.as_str())&&n.role=="spinbutton"&&n.focusable));
        let r=revision(rt,o);
        click(rt,&d);key(rt,Key::Enter);
        assert!(events(e).is_empty(),"untouched Enter is not source commit");
        // Genuine segment steps dirty the field; returning to the same civil
        // day still represents a deliberate explicit edit.
        click(rt,&d);key(rt,Key::Up);key(rt,Key::Down);
        assert!(a.get(&rt.state).unwrap().draft.dirty());
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,10));
        key(rt,Key::Enter);
        let ev=events(e);
        assert_eq!(ev.len(),1);
        assert_eq!(ev[0]["date_intent"],"typed");
        assert_eq!(ev[0]["date_value"],"2024-03-10");
        assert_eq!(ev[0]["date_changed"],false);
        assert_eq!(revision(rt,o),r,"same civil date does not fake model revision");
        key(rt,Key::Enter);
        assert_eq!(events(e).len(),1,"another Enter without an edit cannot replay");

        let a=current(rt,"day");
        click(rt,&day_key(&a));key(rt,Key::Up);
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,11));
        let _=open(rt,&a);
        assert_eq!(rt.state.ribbon_ui.dates.calendar.as_ref().unwrap().state.selected(),DateValue::new(2024,3,11),"dirty draft seeds real calendar");
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-03-10"));
        assert_eq!(events(e).len(),1,"opening calendar does not commit");
        click(rt,&a.trigger());
        assert!(rt.state.ribbon_ui.dates.calendar.is_none(),"actual anchor toggle closes");
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,11),"same anchor retains draft");
        assert!(a.get(&rt.state).unwrap().draft.dirty());
        // The remembered live field segment receives focus after same-anchor
        // close, not a generic future-focus latch.
        assert_eq!(rt.presented_focus_key(),Some(day_key(&a).as_str()));
        let _=open(rt,&a);
        key(rt,Key::Escape);
        assert!(rt.state.ribbon_ui.dates.calendar.is_none());
        assert!(!a.get(&rt.state).unwrap().draft.dirty());
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,10),"Escape cancels dirty calendar draft");
        assert_eq!(events(e).len(),1);

        // A genuine press outside the opened calendar likewise discards the
        // draft. Check that the target was actually outside the panel, not
        // merely an unrelated logical control beneath the popup.
        click(rt,&day_key(&a));key(rt,Key::Up);
        let panel=open(rt,&a);
        let pr=rect(rt,&panel);
        let body=node_key(o.stamp,"Body");
        let br=rect(rt,&body);let x=br[0]+br[2]*0.5;let y=br[1]+br[3]*0.5;
        assert!(x<pr[0]||x>=pr[0]+pr[2]||y<pr[1]||y>=pr[1]+pr[3],
            "choose a real target outside the popup");
        click(rt,&body);
        assert!(rt.state.ribbon_ui.dates.calendar.is_none());
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,10));
        assert_eq!(events(e).len(),1);

        // Dirty draft with no calendar: actual sibling focus loss also
        // cancels (rather than inheriting generic editBox blur-commit).
        click(rt,&day_key(&a));key(rt,Key::Up);
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,11));
        click(rt,&o.key("command","ordinary"));
        assert_eq!(draft(rt,&a),DateValue::new(2024,3,10));
        assert_eq!(events(e).len(),1);
    });
}

#[test]
fn actual_calendar_same_day_today_and_explicit_null_publish_only_exact_commits(){
    test_app_xml(675.,132.,XML,|rt,_host,o,e|{
        let a=current(rt,"day");
        let r=revision(rt,o);
        let panel=open(rt,&a);
        click(rt,&format!("{panel}-picker-day-2024-03-10"));
        assert!(rt.state.ribbon_ui.dates.calendar.is_none());
        let ev=events(e);
        assert_eq!(ev.len(),1);
        assert_eq!(ev[0]["date_intent"],"calendar");
        assert_eq!(ev[0]["date_changed"],false);
        assert_eq!(revision(rt,o),r);

        let a=current(rt,"day");
        let panel=open(rt,&a);
        click(rt,&format!("{panel}-picker-today"));
        assert!(rt.state.ribbon_ui.dates.calendar.is_none());
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-06-15"));
        let ev=events(e);
        assert_eq!(ev.len(),2);
        assert_eq!(ev[1]["date_intent"],"today");
        assert_eq!(ev[1]["date_changed"],true);
        assert_eq!(revision(rt,o),r+1);

        let a=current(rt,"day");
        click(rt,&day_key(&a));key(rt,Key::Backspace); // segment clear, not whole-field clear
        assert!(a.get(&rt.state).unwrap().field.has_draft());
        key(rt,Key::Enter);
        assert_eq!(events(e).len(),2,"incomplete segment never commits null");
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-06-15"));
        click(rt,&day_key(&a));key(rt,Key::Command('a'));
        assert!(a.get(&rt.state).unwrap().field.whole_selected(),"actual whole-field selection");
        key(rt,Key::Delete);
        assert_eq!(events(e).len(),2,"explicit clear remains draft until Enter");
        key(rt,Key::Enter);
        let ev=events(e);
        assert_eq!(ev.len(),3);
        assert_eq!(ev[2]["date_intent"],"clear");
        assert!(ev[2]["date_value"].is_null());
        assert_eq!(ev[2]["date_changed"],true);
        assert_eq!(value(rt,o,"day"),None);
        assert_eq!(revision(rt,o),r+2);

        let ro=current(rt,"readonly");
        click(rt,&day_key(&ro));key(rt,Key::Up);key(rt,Key::Enter);
        assert_eq!(value(rt,o,"readonly").as_deref(),Some("2024-04-12"));
        assert!(!e.borrow().iter().any(|(kind,v)|kind=="ribbon_change"&&v["id"]=="readonly"));
    });
}

#[test]
fn source_owned_ribbon_date_has_no_standalone_native_local_fallback(){
    let xml=XML.replace("id=\"day\"","id=\"day\" sourceOwned=\"true\"");
    test_app_xml(675.,132.,&xml,|rt,_host,o,e|{
        let a=current(rt,"day");
        let r=revision(rt,o);
        // Standalone headless Runtime lacks actual embedded V2 applied-mask
        // authority. A genuine local gesture may edit the draft, but no
        // source proposal/ordinary native-local commit can be authorized.
        click(rt,&day_key(&a));key(rt,Key::Up);key(rt,Key::Enter);frames(rt);
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-03-10"));
        assert_eq!(revision(rt,o),r);
        assert!(events(e).is_empty());
        assert!(!e.borrow().iter().any(|(kind,_)|kind=="ribbon_source_offer"));
        click(rt,&a.trigger());
        assert!(rt.state.ribbon_ui.dates.calendar.is_none(),"unsupported standalone source portal fails closed");
    });
}

// Actual source-owned Ribbon field uses measured fixed segment geometry from
// its first mounted Drawn. No embedded/raw authority is created in this test.
#[test]
fn source_owned_date_actual_segment_geometry_is_stable_and_text_fits() {
    for locale in ["en-GB","ru-RU","ja-JP"]{
        let xml=XML.replace("id=\"day\"","id=\"day\" sourceOwned=\"true\"").replace("en-GB",locale);
        test_app_xml(675.,132.,&xml,|rt,_host,o,e|{
            fn shown(rt:&mut rune::Runtime<WindowState>,a:&Address,disabled:bool)->Vec<[u32;4]> {
                let list=rt.elements();let mut rects=Vec::new();
                for key in a.segment_keys(){
                    let seg=list.iter().find(|n|!n.exiting&&n.key.as_deref()==Some(key.as_str())).expect("actual segment");
                    assert_eq!(seg.role,"spinbutton");assert_eq!(seg.disabled,disabled);if !disabled{assert!(!seg.inert)}
                    assert!(seg.rect[2]>0.&&seg.rect[3]>0.);
                    let [x,y,w,h]=seg.rect;
                    let mut texts=0;
                    for child in list.iter().filter(|n|!n.exiting&&n.path.starts_with(&format!("{}/",seg.path))&&n.text.is_some()){
                        let [cx,cy,cw,ch]=child.rect;
                        assert!(cx>=x&&cy>=y&&cx+cw<=x+w+0.01&&cy+ch<=y+h+0.01,"actual child text must fit segment");
                        texts+=1;
                    }
                    assert!(texts>0,"actual visible segment text");
                    rects.push(seg.rect.map(f32::to_bits));
                }
                rects
            }
            let a=current(rt,"day");let base=revision(rt,o);
            click(rt,&day_key(&a));
            let filled=shown(rt,&a,false);
            key(rt,Key::Command('a'));assert!(a.get(&rt.state).unwrap().field.whole_selected());
            key(rt,Key::Delete);assert_eq!(draft(rt,&a),None);
            for _ in 0..5{
                rt.frame(0.016);
                assert_eq!(shown(rt,&a,false),filled,"actual fixed source geometry at each empty-draft Drawn ({locale})");
            }
            // Presentation-only pending fixture: explicitly no real worker
            // receipt/native mask authority. Real worker lifetime is tested
            // separately against the actual source geometry.
            rt.update(|s,_|{
                let d=s.ribbon_ui.dates.slots.get_mut(&a.slot).unwrap();
                let receipt=crate::host::RibbonSourceReceipt{receiver:1,serial:1,kind:crate::host::RibbonSourceKind::Date};
                d.pending=Some(PendingDate{receipt,continuation:crate::host::RibbonSourceContinuation{
                    receipt,mode:crate::host::SourceContinuationMode::PendingMasked,original_portal:0},retiring_portal:None});
            });
            for _ in 0..5{
                rt.frame(0.016);
                assert_eq!(shown(rt,&a,true),filled,"actual disabled pending candidate geometry ({locale})");
            }
            rt.update(|s,_|{
                let d=s.ribbon_ui.dates.slots.get_mut(&a.slot).unwrap();
                let base=d.draft.base();d.field.set_value(base);d.draft.rehydrate(base);d.pending=None;
            });
            frames(rt);
            assert_eq!(shown(rt,&a,false),filled);
            click(rt,&day_key(&a));key(rt,Key::Command('a'));key(rt,Key::Delete);
            // No actual native mask/receipt in this fixture; no source action.
            key(rt,Key::Enter);frames(rt);
            assert_eq!(shown(rt,&a,false),filled);
            assert_eq!(value(rt,o,"day").as_deref(),Some("2024-03-10"));
            assert_eq!(revision(rt,o),base);
            assert!(events(e).is_empty());
        });
    }
}