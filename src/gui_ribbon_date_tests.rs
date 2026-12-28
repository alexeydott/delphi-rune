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

// Captions are per-field and are not part of the Today action identity.
fn assert_today_footer(rt:&mut rune::Runtime<WindowState>,panel:&str,caption:&str,disabled:bool){
    let key=format!("{panel}-picker-today");
    let list=rt.elements();
    let button=list.iter().find(|n|!n.exiting&&n.key.as_deref()==Some(key.as_str())).expect("actual Today button");
    assert_eq!(button.role,"button");
    assert_eq!(button.disabled,disabled);
    let prefix=format!("{}/",button.path);
    assert!(list.iter().any(|n|!n.exiting&&(n.path==button.path||n.path.starts_with(&prefix))
        &&n.text.as_deref()==Some(caption)&&!n.text_cut),"actual Today caption {caption}");
}

#[test]
fn actual_today_footer_uses_field_locale_and_preserves_single_today_commit(){
    for (locale,caption) in [(Some("ru-RU"),"сегодня"),(Some("en-GB"),"Today"),
        (Some("zz-ZZ"),"Today"),(None,"Today")]{
        let attr=locale.map(|tag|format!(" dateLocale=\"{tag}\"")).unwrap_or_default();
        let xml=XML.replace(" dateLocale=\"en-GB\"",&attr);
        test_app_xml(675.,132.,&xml,|rt,_host,o,e|{
            let a=current(rt,"day");
            let r=revision(rt,o);
            let panel=open(rt,&a);
            assert_today_footer(rt,&panel,caption,false);
            click(rt,&format!("{panel}-picker-today"));
            assert!(rt.state.ribbon_ui.dates.calendar.is_none());
            assert_eq!(value(rt,o,"day").as_deref(),Some("2024-06-15"));
            let ev=events(e);
            assert_eq!(ev.len(),1,"one explicit Today gesture");
            assert_eq!(ev[0]["date_intent"],"today");
            assert_eq!(ev[0]["date_changed"],true);
            assert_eq!(revision(rt,o),r+1);
        });
    }
}

#[test]
fn localized_today_outside_bounds_remains_disabled_and_does_not_commit(){
    let xml=XML.replace("en-GB","ru-RU").replace("2024-06-15","2025-01-01");
    test_app_xml(675.,132.,&xml,|rt,_host,o,e|{
        let a=current(rt,"day");
        let r=revision(rt,o);
        let panel=open(rt,&a);
        assert_today_footer(rt,&panel,"сегодня",true);
        click(rt,&format!("{panel}-picker-today"));
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-03-10"));
        assert!(events(e).is_empty(),"disabled Today cannot commit");
        assert_eq!(revision(rt,o),r);
    });
    // Escape is a separate fresh rendered interaction regardless of the
    // disabled-button hit policy; a skipped branch cannot pass this test.
    test_app_xml(675.,132.,&xml,|rt,_host,o,e|{
        let a=current(rt,"day");
        let r=revision(rt,o);
        let panel=open(rt,&a);
        assert_today_footer(rt,&panel,"сегодня",true);
        key(rt,Key::Escape);
        assert!(rt.state.ribbon_ui.dates.calendar.is_none(),"Escape closes fresh localized calendar");
        assert_eq!(value(rt,o,"day").as_deref(),Some("2024-03-10"));
        assert!(events(e).is_empty(),"Escape cannot commit");
        assert_eq!(revision(rt,o),r);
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
// The two ordinary labels are independent from their authored DateField width.
// Include a real responsive icon column so the date pair stays inline at Icons,
// rather than merely confirming the wide Full tier that already worked.
const CAPTION_XML:&str=r#"<customUI><ribbon><tabs><tab id="t" label="Tools">
<group id="period" label="Period">
<dateField id="start" label="Срок с" width="188" dateValue="2024-03-10" dateLocale="ru-RU" sourceOwned="true" onChange="Changed"/>
<dateField id="end" label="до" width="188" dateValue="2024-03-20" dateLocale="ru-RU" sourceOwned="true" onChange="Changed"/>
<button id="spare" label="Other" imageMso="FileSave"/>
<button id="long1" label="Long identifiable command for testing response" imageMso="FileSave"/>
<button id="long2" label="Long identifiable command for testing response" imageMso="FileOpen"/>
<button id="long3" label="Long identifiable command for testing response" imageMso="FileSave"/>
</group></tab></tabs></ribbon></customUI>"#;

#[test]
fn date_caption_width_is_separate_from_authored_field_in_every_inline_tier(){
    let m=Model::parse(CAPTION_XML).unwrap();
    let group=&m.controls["period"];
    let d=layout::Deck::from_body(104.);
    let metrics=wrap::Metrics::default();
    for tier in [Tier::Full,Tier::Compact,Tier::Icons]{
        let mut n=0;
        layout::pack(&m,group,tier,d,&metrics,|s|{
            if s.c.kind==Kind::DateField{
                let w=layout::date_widths(s.c);
                assert_eq!(w.field,188.);assert!(w.caption>=21.);
                assert_eq!(s.w,w.total());assert!(s.w>188.);
                n+=1;
            }
        });
        assert_eq!(n,2);
    }
    let a=layout::date_widths(&m.controls["start"]);
    let b=layout::date_widths(&m.controls["end"]);
    assert!(a.caption>b.caption);
}

fn assert_actual_date_caption(rt:&mut rune::Runtime<WindowState>,id:&str,label:&str,width:f32,stacked:bool)->[f32;4]{
    use rune::runtime::motion::launches::VisibleRect;
    let a=current(rt,id);
    let list=rt.elements();
    let by_key=|key:&str|list.iter().find(|n|!n.exiting&&n.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing actual date element {key}"));
    let root=by_key(&a.host_key());
    let caption=list.iter().find(|n|!n.exiting&&n.path.starts_with(&format!("{}/",root.path))&&n.text.as_deref()==Some(label))
        .expect("actual independent date caption");
    assert!(caption.inert&&!caption.text_cut,"rendered caption must not truncate: {label}");
    let detail=rt.element_details(&caption.path).expect("actual retained caption details");
    assert_eq!(detail.displayed_text().as_deref(),Some(label));
    let tw=caption.text_size.expect("actual caption text geometry");
    assert!(tw[0]>0.&&tw[0]<caption.rect[2]&&tw[1]>0.&&tw[1]<=caption.rect[3]);
    let full=|e:&rune::ElementInfo|{
        let [x,y,w,h]=e.rect;
        assert!(w>0.&&h>0.&&x>=0.&&y>=0.&&x+w<=rt.viewport().0&&y+h<=rt.viewport().1,
            "actual viewport bounds {:?}: {:?}",e.key,e.rect);
        let node=rt.core().node(&e.path).expect("canonical retained node");
        assert_eq!(rt.core().visible_node_rect(node.id),VisibleRect::Rect([x,y,x+w,y+h]),
            "actual full unclipped retained element {:?}: {:?}",e.key,e.rect);
    };
    full(caption);full(root);
    let field=by_key(&a.key());
    let trigger=by_key(&a.trigger());
    full(field);full(trigger);
    let close=|x:f32,y:f32|(x-y).abs()<0.05;
    assert!(close(field.rect[2],width-26.)&&close(trigger.rect[2],26.));
    assert!(close(trigger.rect[0],field.rect[0]+field.rect[2]));
    if stacked{
        assert!(caption.rect[1]+caption.rect[3]<=field.rect[1]+0.05);
        assert!(close(field.rect[0],root.rect[0])&&close(root.rect[2],width));
    }else{
        assert!(caption.rect[0]+caption.rect[2]<=field.rect[0]+0.05);
        assert!(close(root.rect[2],width+caption.rect[2]));
    }
    let check_point=|e:&rune::ElementInfo|{
        let [x,y,w,h]=e.rect;
        assert!(!e.disabled&&!e.inert);
        let picked=rt.element_at_with(x+w/2.,y+h/2.,rune::Pick::new().interactive(true)).expect("actual date input center");
        assert_eq!(picked.path(),e.path,"actual hit must be the date control; no other hit owner");
    };
    for key in a.segment_keys(){
        let e=by_key(&key);assert_eq!(e.role,"spinbutton");full(e);check_point(e);
    }
    assert_eq!(trigger.role,"button");check_point(trigger);
    caption.rect
}

// The actual current CPU scene must contain ink in each independent caption,
// in addition to the retained displayed-text oracle (which rejects ellipsis).
fn actual_caption_pixels(rt:&mut rune::Runtime<WindowState>,caps:&[[f32;4]]) {
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};
    let scale=rt.env().scale;
    let (w,h)=rt.viewport();
    let (w,h)=((w*scale).round() as u32,(h*scale).round() as u32);
    attach_text(&mut rt.text.atlas);
    let mut painter=CpuPainter::new(1);
    let mut pixels=vec![0u8;w as usize*h as usize*4];
    rt.invalidate();rt.frame(0.016);
    painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut Target::new(&mut pixels,w,h)).unwrap();
    for &[x,y,cw,ch] in caps{
        let x0=(x*scale).ceil() as usize;let y0=(y*scale).ceil() as usize;
        let x1=((x+cw)*scale).floor() as usize;let y1=((y+ch)*scale).floor() as usize;
        assert!(x1>x0+2&&y1>y0+2&&x1<=w as usize&&y1<=h as usize);
        // The reserved trailing pad supplies the actual current backdrop
        // comparison (same row). Require actual glyph pixels distinct from it.
        let mut ink=0;
        for py in y0+1..y1-1{
            let bg=(py*w as usize+x1-2)*4;
            for px in x0+1..x1-2{
                let at=(py*w as usize+px)*4;
                if pixels[at..at+3].iter().zip(&pixels[bg..bg+3]).any(|(a,b)|a.abs_diff(*b)>24){ink+=1;}
            }
        }
        assert!(ink>12,"actual independent CPU caption ink: {ink}");
    }
}

#[test]
fn actual_date_cyrillic_caption_and_full_authored_hit_at_144_dpi_full_icons_and_reflow(){
    test_app_xml(675.,132.,CAPTION_XML,|rt,host,o,e|{
        let old=revision(rt,o);
        for (w,mode,icons) in [(700.,crate::theme::Mode::Dark,false),(390.,crate::theme::Mode::Light,true),(700.,crate::theme::Mode::Light,false)]{
            host.set_theme(mode);
            rt.set_viewport((w,400.),1.5);
            rt.pointer_move(w-2.,390.);frames(rt);
            assert_eq!(rt.env().scale,1.5);
            let long=rect(rt,&o.key("command","long1"));
            assert_eq!(long[2]<=29.05,icons,"actual responsive icon branch");
            let a=assert_actual_date_caption(rt,"start","Срок с",188.,false);
            let b=assert_actual_date_caption(rt,"end","до",188.,false);
            actual_caption_pixels(rt,&[a,b]);
        }
        assert_eq!(revision(rt,o),old);
        assert!(!e.borrow().iter().any(|(k,_)|matches!(k.as_str(),"ribbon_change"|"ribbon_source_offer")));
    });
}

#[test]
fn actual_collapsed_date_caption_stacks_only_when_needed_and_refuses_too_narrow_field(){
    // Large enough window but a collapsed ribbon deck: both SOURCE-OWNED
    // visual occurrences exist as genuine Menu rows, not an inline fallback.
    test_app_xml(190.,132.,CAPTION_XML,|rt,host,o,e|{
        host.set_theme(crate::theme::Mode::Dark);rt.set_viewport((700.,400.),1.5);frames(rt);
        click(rt,&o.key("command","period"));
        assert!(current(rt,"start").gate.is_some()&&current(rt,"end").gate.is_some());
        let a=assert_actual_date_caption(rt,"start","Срок с",188.,false);
        let b=assert_actual_date_caption(rt,"end","до",188.,false);
        actual_caption_pixels(rt,&[a,b]);
        assert!(!e.borrow().iter().any(|(k,_)|matches!(k.as_str(),"ribbon_change"|"ribbon_source_offer")));
    });

    // The same generic ordinary date control, a larger authored field and
    // actual viewport reflow. Its caption stacks above a still-full editor;
    // real keyboard and calendar focus remain on this actual menu occurrence.
    let xml=CAPTION_XML.replace("sourceOwned=\"true\" ","").replacen("width=\"188\"","width=\"220\"",1);
    test_app_xml(675.,132.,&xml,|rt,host,o,e|{
        host.set_theme(crate::theme::Mode::Light);rt.set_viewport((280.,400.),1.5);frames(rt);
        click(rt,&o.key("command","period"));
        let a=assert_actual_date_caption(rt,"start","Срок с",220.,true);
        let b=assert_actual_date_caption(rt,"end","до",188.,false);
        actual_caption_pixels(rt,&[a,b]);
        let start=current(rt,"start");assert!(start.gate.is_some());
        click(rt,&day_key(&start));key(rt,Key::Up);
        assert_eq!(draft(rt,&start),DateValue::new(2024,3,11));
        let panel=open(rt,&start);
        let pr=rect(rt,&panel);
        assert!(pr[0]>=0.&&pr[1]>=0.&&pr[0]+pr[2]<=280.&&pr[1]+pr[3]<=400.);
        key(rt,Key::Escape);assert!(rt.state.ribbon_ui.dates.calendar.is_none());
        key(rt,Key::Escape);frames(rt);
        assert!(rt.state.ribbon_ui.popup.is_none());
        // Too narrow even for the smaller 188-DIP field: explicit passive
        // rows, no live date field marker, picker, or ordinary source fallback.
        rt.set_viewport((190.,400.),1.5);frames(rt);click(rt,&o.key("command","period"));
        assert!(rt.elements().iter().any(|n|!n.exiting&&n.text.as_deref().is_some_and(|s|s.contains("widen window"))&&n.inert));
        assert!(!rt.state.ribbon_ui.dates.slots.values().any(|s|s.mounted&&(s.a.id=="start"||s.a.id=="end")));
        assert!(!rt.elements().iter().any(|n|!n.exiting&&n.role=="spinbutton"));
        assert!(!e.borrow().iter().any(|(k,_)|matches!(k.as_str(),"ribbon_change"|"ribbon_source_offer")));
    });
}


// Independent synthetic tab; calculate the pressure band from the exact
// packer, rather than hard-code any application's labels or viewport.
fn date_rescue_fixture()->String{
    let mut xml=String::from(r#"<customUI><ribbon><tabs><tab id="t" label="Tools">
<group id="range" label="Dates">
<dateField id="start" label="Срок с" width="188" dateValue="2024-03-10" dateLocale="ru-RU" sourceOwned="true" onChange="Changed"/>
<dateField id="end" label="до" width="188" dateValue="2024-03-20" dateLocale="ru-RU" sourceOwned="true" onChange="Changed"/>
</group>"#);
    for i in 1..=8{
        xml.push_str(&format!(r#"<group id="g{i}" label="Panel {i}"><button id="b{i}" label="Action {i}" onAction="Run"/></group>"#));
    }
    xml.push_str("</tab></tabs></ribbon></customUI>");xml
}
fn date_rescue_widths(m:&Model)->(f32,f32){
    let d=layout::Deck::from_body(104.);
    assert_eq!(d.height,77.);
    let metrics=wrap::Metrics::default();
    let tab=&m.controls["t"];
    let mut groups=visible(m,&tab.children).map(|g|(g,Tier::Full,layout::pack(m,g,Tier::Full,d,&metrics,|_|{}))).collect::<Vec<_>>();
    let wide=layout::extent(&groups)+5.;
    let date=&m.controls["range"];
    let narrow=layout::pack_for_view(m,date,Tier::Compact,d,&metrics,true,|_|{});
    assert_eq!(narrow,199.);
    let actual=groups.iter_mut().find(|(g,_,_)|g.id=="range").unwrap();
    assert!(actual.2>narrow);
    actual.1=Tier::Compact;actual.2=narrow;
    // This pressure width lies strictly between the exact 1 and 2 DIP
    // gap extents, leaving a positive margin for physical rounding.
    let pressure=layout::extent_with_gap(&groups,1.)+4.;
    assert!(layout::extent_with_gap(&groups,1.)<pressure&&pressure<layout::extent_with_gap(&groups,2.));
    (wide,pressure)
}

#[test]
fn date_only_rescue_requires_actual_deck_and_full_neighbor_fit(){
    let m=Model::parse(&date_rescue_fixture()).unwrap();
    let tab=&m.controls["t"];let date=&m.controls["range"];
    let d=layout::Deck::from_body(104.);
    let metrics=wrap::Metrics::default();
    let (wide,w)=date_rescue_widths(&m);
    let (full,gap,rescue)=layout::layout_for_view(&m,tab,wide,d,&metrics);
    assert_eq!(gap,layout::GROUP_GAP);assert!(!rescue);
    assert!(full.iter().all(|(_,t,_)|*t==Tier::Full));
    let (groups,gap,rescue)=layout::layout_for_view(&m,tab,w,d,&metrics);
    assert!(rescue);assert_eq!(gap,1.);assert!(layout::extent_with_gap(&groups,gap)<=w);
    assert!(groups.iter().all(|(g,t,span)|if g.id=="range"{*t==Tier::Compact&&*span==199.}
        else{*t==Tier::Full&&*span==layout::pack(&m,g,Tier::Full,d,&metrics,|_|{})}));
    let mut seen=Vec::new();
    let width=layout::pack_for_view(&m,date,Tier::Compact,d,&metrics,true,|s|seen.push((s.compact_date,s.x,s.y,s.w,s.h)));
    assert_eq!(width,199.);assert_eq!(seen,vec![(true,layout::LEFT,layout::TOP,188.,38.),
        (true,layout::LEFT,layout::TOP+39.,188.,38.)]);
    // The original planner's Compact tier still has the full lateral
    // caption. A short deck or insufficient measured full-neighbor fit
    // never quietly authorizes the stacked layout.
    let old=layout::pack_for_view(&m,date,Tier::Compact,d,&metrics,false,|s|assert!(!s.compact_date));
    assert!(old>199.);
    let short=layout::Deck::from_body(100.);
    assert!(short.height<77.);
    for (width,deck) in [(w,short),(300.,d)]{
        let (fallback,gap,rescue)=layout::layout_for_view(&m,tab,width,deck,&metrics);
        assert!(!rescue);assert_eq!(gap,layout::GROUP_GAP);
        let plain=layout::layout(&m,tab,width,deck,&metrics);
        assert_eq!(fallback.iter().map(|(g,t,w)|(&g.id,*t,*w)).collect::<Vec<_>>(),
                   plain.iter().map(|(g,t,w)|(&g.id,*t,*w)).collect::<Vec<_>>());
    }
}

#[test]
fn actual_date_inline_rescue_retains_full_neighbor_labels_and_real_hits_at_144_dpi(){
    use rune::runtime::motion::launches::VisibleRect;
    let xml=date_rescue_fixture();
    let model=Model::parse(&xml).unwrap();let (wide,pressure)=date_rescue_widths(&model);
    test_app_xml(675.,132.,&xml,|rt,host,o,e|{
        for (w,compact,theme,gap) in [(wide,false,crate::theme::Mode::Dark,4.),
            (pressure,true,crate::theme::Mode::Light,1.),(pressure,true,crate::theme::Mode::Dark,1.),
            (wide,false,crate::theme::Mode::Light,4.)]{
            // Actual fixture's two nested right-anchored insets are 29 DIP.
            host.set_theme(theme);rt.set_viewport((w+29.,400.),1.5);
            rt.pointer_move(w+27.,390.);frames(rt);
            assert_eq!(rt.env().scale,1.5);
            let first=current(rt,"start");let second=current(rt,"end");
            assert!(first.gate.is_none()&&second.gate.is_none(),"actual inline fields, not a collapsed portal");
            let a=assert_actual_date_caption(rt,"start","Срок с",188.,compact);
            let b=assert_actual_date_caption(rt,"end","до",188.,compact);
            if compact{
                assert_eq!(a[3],16.);assert_eq!(b[3],16.);
                assert_eq!(rect(rt,&first.key())[3],22.);assert_eq!(rect(rt,&second.key())[3],22.);
                assert_eq!(rect(rt,&first.host_key())[3],38.);assert_eq!(rect(rt,&second.host_key())[3],38.);
            }
            let list=rt.elements();
            let find=|key:&str|list.iter().find(|n|!n.exiting&&n.key.as_deref()==Some(key)).unwrap_or_else(||panic!("actual group/neighbor {key}"));
            let exact=|n:&rune::ElementInfo|{
                let [x,y,w,h]=n.rect;assert!(w>0.&&h>0.);
                let node=rt.core().node(&n.path).unwrap();
                assert_eq!(rt.core().visible_node_rect(node.id),VisibleRect::Rect([x,y,x+w,y+h]));
            };
            let mut previous=find(&o.key("group","range")).rect;
            for i in 1..=8{
                let group=find(&o.key("group",&format!("g{i}")));exact(group);
                assert!((group.rect[0]-previous[0]-previous[2]-gap).abs()<0.1,"actual positive nonoverlapping measured group gap");
                previous=group.rect;
                let command=find(&o.key("command",&format!("b{i}")));exact(command);
                let label=format!("Action {i}");
                let text=list.iter().find(|n|!n.exiting&&n.path.starts_with(&format!("{}/",command.path))&&n.text.as_deref()==Some(label.as_str())).unwrap();
                assert!(!text.text_cut&&rt.element_details(&text.path).unwrap().displayed_text()==Some(label.as_str()),"actual full neighboring command label");
                let cap=find(&o.key("caption",&format!("g{i}")));
                let title=format!("Panel {i}");
                assert!(!cap.text_cut&&rt.element_details(&cap.path).unwrap().displayed_text()==Some(title.as_str()),"actual full neighboring group caption");
                let [x,y,w,h]=command.rect;
                let hit=rt.element_at_with(x+w/2.,y+h/2.,rune::Pick::new().interactive(true)).unwrap();
                assert_eq!(hit.path(),command.path);
            }
            actual_caption_pixels(rt,&[a,b]);
        }
        // The actual narrower tab has no full-neighbor rescue. Its first
        // group remains a real accessible collapsed menu; both actual
        // source-owned date occurrences mount only after opening that menu.
        rt.set_viewport((350.,400.),1.5);frames(rt);
        assert!(!rt.state.ribbon_ui.dates.slots.values().any(|d|d.mounted));
        click(rt,&o.key("command","range"));
        assert!(current(rt,"start").gate.is_some()&&current(rt,"end").gate.is_some());
        let a=assert_actual_date_caption(rt,"start","Срок с",188.,false);
        let b=assert_actual_date_caption(rt,"end","до",188.,false);
        actual_caption_pixels(rt,&[a,b]);
        assert!(!e.borrow().iter().any(|(k,_)|matches!(k.as_str(),"ribbon_change"|"ribbon_source_offer")));
    });
}

