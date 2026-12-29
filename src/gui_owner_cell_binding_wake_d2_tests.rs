// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Retained D1 worker, real setup/embedded WakeGate and CPU painting.
// The negative branch holds delivery through the next character. Neither
// branch fabricates a Drawn, a source receipt or a second field click.
use super::*;
#[test]
fn b1_after_ack_only_the_scheduled_binding_paint_can_admit_the_next_character(){
    use crate::{owner_header::body::{BodyProfileKind,BodyProjection,SelectionMode},
        owner_header_worker::D1PairRequest,host::BodyWorkerRequest as Q};
    use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
        data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
        owner_header::{BodyStamp,Header,HeaderColumn,HeaderStamp,Instance,PairStamp,Scope,FilterProfile,FilterProjection,FilterCommitted,
            FilterPolicy,FilterOperator,FilterEditor,FilterValueKind,FilterEntry,FilterEmpty,FilterCriterion,FilterScalar,Receipt,Effect,ViewResult},
        owner_header_wire::{Request,ResultWire}};
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
    use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
    #[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
    extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
        unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
            e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
    }
    fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,code:u32,text:&str)->crate::RuneEmbedInputV2{
        crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code,
            x:p[0],y:p[1],dx:0.,dy:0.,text:if text.is_empty(){std::ptr::null()}else{text.as_ptr().cast()},text_len:text.len() as u32,reserved:0},attachment_generation:2,origin,
            native_sequence:seq,native_time_ms:seq,pointer_id:if origin==1||kind==5{1}else{0},button:if matches!(kind,2|3){1}else{0},flags}
    }
    fn paint(rt:&mut Runtime<WindowState>,force:bool)->bool{
        // Every observed frame must actually paint and advance the
        // runtime generation/instances digest. An explicit redraw is
        // fine; never mint a synthetic Drawn from an idle frame.
        let before=rt.core().semantic_view().drawn_gen();let instances=rt.core().instances_digest_key();
        if force{rt.invalidate();}rt.frame(1./60.);
        if !(rt.core().last_frame_paint_passes()>0&&rt.core().semantic_view().drawn_gen()>before&&rt.core().instances_digest_key().1>instances.1){return false}
        let scale=rt.core().env.scale;
        let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
        let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
        let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();true
    }
    fn raster(rt:&mut Runtime<WindowState>){assert!(paint(rt,true),"positive actual retained paint");}
    fn observe(rt:&mut Runtime<WindowState>,frame:u64){
        assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"unexpected body geometry fence");
        crate::gui::data_nav::owner_cell::owner_chrome_after_drawn(rt,frame)
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for (scale,interim,bind) in [(1.5,false,true),(1.5,false,false),(1.5,true,true),(1.5,true,false),
                                  (2.,false,true),(2.,false,false),(2.,true,true),(2.,true,false)]{
        eprintln!("D2_CASE scale={} interim={} deliver={}",scale,interim,bind);
        let mixed=true;
        let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
        let size=(720.,480.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
            "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":false,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let columns=move||{let mut c=vec![Column{key:"u:1".into(),label:"Reference".into(),width:128.,editable:false}];if mixed{c.push(Column{key:"u:2".into(),label:"Group".into(),width:144.,editable:false});}c};
        let rows=|n:usize|(1..=n).map(|j|Row{key:format!("i:{j}"),
            cells:vec![if j<=4{"\u{0444}".into()}else{"sample".into()},"A".into()]}).collect::<Vec<_>>();
        let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
            snapshot:owner::Snapshot{columns:columns(),rows:rows(155),selection:Selection::Clear,sort:None}})).unwrap();
        host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
        let gui=host.open_embedded_gui().unwrap();let client=gui.client();
        let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
        client.owner_cell_native_scope(native).unwrap();let (raw,_)=host.owner_cell_read("Grid".into()).unwrap();
        assert!(raw.interactive&&raw.active.is_none()&&!raw.busy);
        let expected=BodyStamp::from(raw.stamp);let instance=Instance{root:"Grid".into(),path:vec![]};
        host.owner_header_exchange(Request::Register(instance.clone(),expected)).unwrap();
        let read=||{let ResultWire::Read(b)=host.owner_header_exchange(Request::Get(instance.clone())).unwrap()else{panic!("paired read")};
            serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
        let scope:Scope=serde_json::from_value(read()["scope"].clone()).unwrap();
        let mut header=Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
            columns:vec![HeaderColumn{key:"u:1".into(),caption:"Reference".into(),visible:true,mandatory:false,eligible:true,visibility:true,movable:false,sort:false,
                filter_active:false,filter_summary:String::new(),width_dip:128.,resize:None,inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,
                    clear_allowed:true,committed:FilterCommitted::Absent,policy:Some(FilterPolicy{editor:FilterEditor::Text,
                        operators:vec![FilterOperator::Equal,FilterOperator::Contains],value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,
                        delay_ms:200,empty_policy:FilterEmpty::Reject})})}],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:155,
            allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral current result".into(),inline_filter_profile:Some(FilterProfile::B1)};
        if mixed{
            let c:HeaderColumn=serde_json::from_value(serde_json::json!({"key":"u:2","caption":"Group","visible":true,"mandatory":false,"eligible":true,"visibility":true,"move":false,"sort":false,"filter_active":false,"filter_summary":"","width_dip":144,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},"policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                "paged_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"paged_flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["text"]}}})).unwrap();
            header.columns.push(c);header.visible_order.push("u:2".into());
        }
        let profile=||BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:1,
            selection_mode:SelectionMode::Row,copy_source:None,selection:None,commands:vec![],bindings:vec![]};
        let body=|prior:BodyStamp,n:usize|CellPatch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,
            snapshot:CellSnapshot{columns:columns(),rows:rows(n),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
        host.owner_header_exchange(Request::D1(Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,
            header:header.clone(),profile:profile(),body:body(expected,155)}))).unwrap();
        let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
        host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
        let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::from_snapshot(client.clone(),snap,None);
        state.owner_cell_ui.native(Some(native));
        let mut app=rune::AppSpec::without_init("Neutral actual B1 field",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
        let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let wake=crate::gui::embedded::binding_wake_probe::Probe::install(&mut rt.state);
        raster(&mut rt);observe(&mut rt,1);raster(&mut rt);observe(&mut rt,2);
        let suffix="-b1-filter-753a31-operator";
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))).expect("real visible B1 target");
        let button=e.key.unwrap();let key=button.strip_suffix("-operator").unwrap().to_owned();assert_eq!(e.rect,e.visible);let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
        let l=&rt.state.owner_cell_ui.chooser_native;assert!(l.hits.contains_key(&button)&&l.drawn.is_some(),"actual field marker not admitted: {} hits, Drawn {:?}, picked {:?}",l.hits.len(),l.drawn,picked(&rt,p));
        assert_eq!(read()["enabled"],true);assert!(l.draft.is_none());
        // The real V2 validator, monotonic native ledger and both worker
        // boundaries run on the same attachment, including the text packet.
        let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);
        let down=packet(2,1,1,p,0,0,"");
        let (tag,kept)=ingress.packet(&mut rt,&down).unwrap();assert!(!kept);
        assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&down,"",scale,tag),Route::Handled));
        assert!(rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|!h.cancelled),"Down not reserved for exact marker");
        let release=packet(3,1,2,p,1,0,"");
        let (tag,kept)=ingress.packet(&mut rt,&release).unwrap();assert!(!kept);
        let up=crate::gui::data_nav::owner_cell::input(&mut rt,&release,"",scale,tag);
        assert!(matches!(up,Route::FilterFocusFrame),"only genuine focus/operator Up requests the synchronous focused frame");
        let d=rt.state.owner_cell_ui.chooser_native.draft().expect("actual Up failed to create draft from physical pair");
        let expected_op=FilterOperator::Contains;assert_eq!(d.operator,expected_op);
        let mut frame=3u64;let mut seq=3u64;
        raster(&mut rt);observe(&mut rt,frame);
        let d=rt.state.owner_cell_ui.chooser_native.draft().unwrap();
        assert!(d.edit.text.is_empty()&&focused(&rt,d,true));
        assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
        let mut pair_now=pair;let original_focus=rt.core().focus_gen();let mut serial=0;
        let glyph="\u{0444}";
        let mut actual_bound=false;
        let mut actual_second=false;
        let mut sent=0usize;
        let mut observed=[(false,false,false);3];
        for (step,count) in [(0usize,4usize),(1,0)]{
            let text=glyph.repeat(step+1);
            // Physical VK_A, scan=0x1e, Russian layout. No repeated-click rescue.
            let mut received=[(false,false,false);3];
            for (index,(kind,origin,code)) in [(7,3,0x8002_1e41),(9,4,0),(8,3,0x8002_1e41)].into_iter().enumerate(){
                let packet=packet(kind,origin,seq,[0.,0.],if kind==9{4}else{0},code,glyph);
                let (tag,kept)=ingress.packet(&mut rt,&packet).unwrap();assert!(!kept);
                if let Some(r)=filter_input(&mut rt,&packet,glyph,tag){
                    received[index]=(true,r.handled,r.admitted);
                }
                seq+=1;
            }
            if step==1{
                observed=received;
                actual_second=received[1].2;
                if !actual_second{
                    assert!(!bind,"a delivered binding paint must admit the next scalar");
                    // Observe denial first. Late delivery cannot replay the withheld input.
                    wake.deliver_local();
                    std::thread::sleep(std::time::Duration::from_millis(235));
                    if paint(&mut rt,false){frame+=1;observe(&mut rt,frame);}
                    assert_eq!(events.0.lock().unwrap().len(),1);
                    assert_eq!(read()["header"]["source_total"],4);
                    break
                }
            }
            assert_eq!(received,[(true,false,true),(true,true,true),(true,true,true)]);
            frame+=1;raster(&mut rt);observe(&mut rt,frame);
            let d=rt.state.owner_cell_ui.chooser_native.draft().unwrap();
            assert!(focused(&rt,d,true));assert_eq!(d.edit.text,text);
            assert_eq!(events.0.lock().unwrap().len(),step);
            std::thread::sleep(std::time::Duration::from_millis(235));
            frame+=1;raster(&mut rt);observe(&mut rt,frame);
            let offered:Receipt={
                let e=events.0.lock().unwrap();assert_eq!(e.len(),step+1);
                assert_eq!((&e[step].0[..],&e[step].1[..]),("Grid","table_header_offer"));
                serde_json::from_str(&e[step].2).unwrap()
            };
            assert!(offered.serial>serial);serial=offered.serial;
            assert_eq!(offered.expected,pair_now);assert_eq!(offered.scope,scope);
            assert_eq!(offered.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{
                paged_selection:None,selection:None,column:"u:1".into(),operator:expected_op,
                values:vec![FilterScalar::Text{value:text.clone()}]}});
            if interim{frame+=1;raster(&mut rt);observe(&mut rt,frame);}
            host.owner_header_exchange(Request::Claim(offered.clone())).unwrap();host.owner_header_exchange(Request::Begin(offered.clone())).unwrap();
            let projection=header.columns[0].inline_filter.as_mut().unwrap();projection.committed=match &offered.action{
                Action::ApplyFilter{criterion,..}=>FilterCommitted::Exact{criterion:criterion.clone()},Action::ClearFilter{..}=>FilterCommitted::Absent,_=>panic!("scalar")};
            header.columns[0].filter_active=!text.is_empty();header.columns[0].filter_summary=if text.is_empty(){String::new()}else{format!("contains {text}")};
            header.stamp.filters+=1;header.source_total=count as u64;
            if mixed{
                let paged=header.columns[1].inline_filter.as_mut().unwrap().paged_values.as_mut().unwrap();
                let mut raw=serde_json::to_value(&*paged).unwrap();raw["catalog_revision"]=serde_json::json!(step+2);
                raw["catalog_fingerprint"]=serde_json::json!(format!("{:064x}",step+2));*paged=serde_json::from_value(raw).unwrap();header.stamp.choices+=1;
            }
            host.owner_header_exchange(Request::Mark(offered.clone(),Effect::Committed)).unwrap();
            host.owner_header_exchange(Request::D1(Q::Pair(D1PairRequest::PublishHeader{
                receipt:offered.clone(),header:header.clone(),profile:profile(),body:body(pair_now.body,count)}))).unwrap();
            let post:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();assert!(post.body.successor(pair_now.body));
            host.owner_header_exchange(Request::Adopted(offered.clone(),post)).unwrap();
            host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            if interim{frame+=1;raster(&mut rt);observe(&mut rt,frame);}
            let before=client.snapshot(None).unwrap().unwrap().stamp;
            wake.before_ack();
            host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            assert_ne!(client.snapshot(None).unwrap().unwrap().stamp,before);
            assert_eq!(read()["enabled"],false);assert_eq!(read()["presented"],false);
            sent+=1;
            // The worker stamp wake must be pending at this barrier. Treat it
            // exactly as the initial frame callback, separate from the local one.
            wake.take_worker();
            assert!(paint(&mut rt,false),"ACK did not yield a real retained paint");
            frame+=1;observe(&mut rt,frame);
            pair_now=post;assert_eq!(read()["header"]["source_total"],count as u64);
            assert_eq!(events.0.lock().unwrap().len(),step+1);
            wake.local_pending();
            assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
            assert_eq!(rt.core().focus_gen(),original_focus);
            if step==0{
                let state=|rt:&Runtime<WindowState>|{
                    let draft=rt.state.owner_cell_ui.chooser_native.draft();
                    let bound=draft.is_some_and(|d|rt.core().focused_input().is_some_and(|i|i.edit.model_id()==d.edit.model_id()));
                    (draft.is_some(),bound,rt.presented_focus_key()==Some(key.as_str()),rt.core().focus_gen()==original_focus)
                };
                let (draft,first,key_ok,gen_ok)=state(&rt);
                assert_eq!((draft,first,key_ok,gen_ok),(true,false,true,true));
                eprintln!("D2_AFTER_ACK worker=1 local=1 draft=1 model=0 key=1 generation=1");
                if bind{
                    wake.deliver_local();
                    assert!(paint(&mut rt,false),"missing real binding Drawn after the sole local wake");
                    frame+=1;observe(&mut rt,frame);
                }
                actual_bound=state(&rt).1;
                assert_eq!(actual_bound,bind);
                if bind{wake.no_local();}else{wake.local_pending();}
                if bind{
                    let d=rt.state.owner_cell_ui.chooser_native.draft().expect("positive binding control lost the draft");
                    assert!(focused(&rt,d,true));assert_eq!(d.id.pair,pair_now);assert_eq!(d.edit.text,text);
                    assert_eq!((d.edit.anchor,d.edit.focus),(text.len(),text.len()));
                    assert_eq!(rt.core().focus_gen(),original_focus);
                }
            }else{
                // The second committed edit must also schedule exactly one wake.
                wake.deliver_local();assert!(paint(&mut rt,false));frame+=1;observe(&mut rt,frame);
                wake.no_local();
                assert!(focused(&rt,rt.state.owner_cell_ui.chooser_native.draft().unwrap(),true));
            }
        }
        eprintln!("D2_RESULT scale={} interim={} deliver={} model={} down={} handled={} admitted={} up={} count={}",
            scale,interim,bind,actual_bound,observed[0].2,observed[1].1,actual_second,observed[2].2,sent);
        // Handling a message alone is not admission. An earlier denied scalar
        // cannot be replayed when the held wake is finally consumed.
        assert_eq!((observed[0].2,observed[1].1,actual_second,observed[2].2),(bind,true,bind,bind));
        assert_eq!(read()["header"]["source_total"],if bind{0}else{4});
        assert_eq!(sent,if bind{2}else{1});
        wake.no_local();
        assert_eq!(sent,if actual_second{2}else{1});
        assert_eq!(events.0.lock().unwrap().len(),sent);
        if bind{assert!(actual_bound&&actual_second);}
        host.owner_header_exchange(Request::RetireAt(scope,pair_now)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
    }
}
