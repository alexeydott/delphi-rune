// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Retained B1 exact owned scalar focus continuation; worker and CPU Drawn, synthetic owner.
use super::*;
thread_local!{static FOCUS_COVER:std::cell::Cell<Option<[f32;4]>>=const{std::cell::Cell::new(None)};}
fn covered_view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    let v=crate::gui::view::view(s,cx);
    if let Some([x,y,w,h])=FOCUS_COVER.with(|c|c.get()){
        v.child(el().key("foreign-scalar-filter-cover").absolute(x,y).size(w,h).raise().fill(Color::srgb(0xAA5522)).inert().a11y_hidden())
    }else{v}
}
#[test]
fn b1_scalar_focus_continuation_actual_owner_commit_ack(){run_scalar_focus_continuation(false)}
#[cfg(target_pointer_width="64")]
#[test]
fn c2_readiness_waits_for_actual_scalar_ack_continuation_and_fresh_drawn(){run_scalar_focus_continuation(true)}
fn run_scalar_focus_continuation(check_c2:bool){
    use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
        data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
        owner_header::{BodyStamp,Header,HeaderColumn,HeaderStamp,Instance,PairStamp,Scope,FilterProfile,FilterProjection,FilterCommitted,
            FilterPolicy,FilterOperator,FilterEditor,FilterValueKind,FilterEntry,FilterEmpty,FilterCriterion,FilterScalar,Receipt,Effect,ViewResult},
        owner_header_wire::{Request,ResultWire,PairRequest}};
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
    // Same actor boundary and validated native observation fields as
    // dispatch_v2. This retained CPU test does not claim the OS/FFI.
    fn boundary(rt:&mut Runtime<WindowState>,kind:u32){
        let ui=&mut rt.state.owner_cell_ui;
        ui.cancel_header_on_discrete(kind);
        if matches!(kind,2|5|7|9){ui.clear_window_receipts();ui.cancel_navigation();}
        let client=rt.state.client.clone();
        if matches!(kind,2|5|7|9){client.owner_cell_native_boundary(1,2,None).unwrap();}
        if matches!(kind,3|8){client.owner_cell_header_boundary(1,2).unwrap();}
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
    fn observe(rt:&mut Runtime<WindowState>,f:u64)->bool{
        // Preserve the unmodified native body geometry fence. This exact
        // integrated preview has no raw body markers; if it nevertheless
        // changes that epoch, the positive oracle must fail conservatively.
        if crate::gui::data_nav::owner_cell::after_drawn(rt){
            let mut next=rt.state.owner_cell_ui.native_scope().expect("actual native fixture scope");
            next.geometry_epoch=next.geometry_epoch.checked_add(1).unwrap();
            rt.state.owner_cell_ui.retire();rt.state.client.owner_cell_native_scope(next).unwrap();rt.state.owner_cell_ui.native(Some(next));
            rt.invalidate();true
        }else{after_drawn(rt,f);false}
    }
    #[cfg(target_pointer_width="64")]
    fn detail_request(host:&RuneHost,mut v:serde_json::Value)->Result<ResultWire,crate::Code>{
        v["version"]=serde_json::json!(1);
        let b=serde_json::to_vec(&serde_json::json!({"op":"detail_tree","detail_tree":v})).unwrap();
        host.owner_header_exchange(crate::owner_header_wire::parse(&b)?)
    }
    fn probe(rt:&Runtime<WindowState>)->String{
        let l=&rt.state.owner_cell_ui.chooser_native;
        let Some(d)=l.draft.as_ref()else{return "no draft".into()};
        let i=rt.core().focused_input();let actual=focus_identity(rt,&d.id.scope,d.id.pair,&d.id.column,&d.id.key);
        format!("presented={:?} wanted={} model={} actual_model={:?} text={:?} actual_text={:?} anchor/focus={:?} actual_marks={:?} expected_rect={:?} actual_identity={:?} drawn={:?}",
            rt.presented_focus_key(),d.id.key,d.edit.model_id(),i.as_ref().map(|i|i.edit.model_id()),d.edit.text,
            i.as_ref().map(|i|i.edit.text.as_str()),(d.edit.anchor,d.edit.focus),i.as_ref().map(|i|(i.edit.anchor,i.edit.focus)),
            d.id.rect,actual,l.drawn)
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    // Same native scope retained, mixed paged choices and a true
    // native focus-loss/negative terminal control at both DPI.
    for (scale,mixed,mode) in [(1.5,false,0),(1.5,true,0),(1.5,false,1),(1.5,false,2),(1.5,false,3),(1.5,true,4),(1.5,false,5),(1.5,false,6),(1.5,true,7),
                                (2.,false,0),(2.,true,0),(2.,false,1),(2.,false,2),(2.,false,3),(2.,true,4),(2.,false,5),(2.,false,6),(2.,true,7)]{
        if check_c2&&(mixed||mode!=0){continue}
        FOCUS_COVER.with(|c|c.set(None));
        let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
        let size=(720.,480.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
            "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let columns=move||{let mut c=vec![Column{key:"u:1".into(),label:"Reference".into(),width:128.,editable:false}];if mixed{c.push(Column{key:"u:2".into(),label:"Group".into(),width:144.,editable:false});}c};
        let rows=move|visible:bool|{if !visible{return Vec::new()}let mut cells=vec!["Alpha x".into()];if mixed{cells.push("A".into())}vec![Row{key:"i:1".into(),cells}]};
        let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
            snapshot:owner::Snapshot{columns:columns(),rows:rows(true),selection:Selection::Clear,sort:None}})).unwrap();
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
                filter_active:true,filter_summary:"contains Alpha".into(),width_dip:128.,resize:None,inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,
                    clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:FilterOperator::Contains,
                        values:vec![FilterScalar::Text{value:"Alpha".into()}]}},policy:Some(FilterPolicy{editor:FilterEditor::Text,
                        operators:vec![FilterOperator::Equal,FilterOperator::Contains],value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,
                        delay_ms:500,empty_policy:FilterEmpty::Clear})})}],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:1,
            allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral current result".into(),inline_filter_profile:Some(FilterProfile::B1)};
        if mixed{
            let c:HeaderColumn=serde_json::from_value(serde_json::json!({"key":"u:2","caption":"Group","visible":true,"mandatory":false,"eligible":true,"visibility":true,"move":false,"sort":false,"filter_active":false,"filter_summary":"","width_dip":144,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},"policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                "paged_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"paged_flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["text"]}}})).unwrap();
            header.columns.push(c);header.visible_order.push("u:2".into());
        }
        host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header.clone(),
            body:CellPatch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
                snapshot:CellSnapshot{columns:columns(),rows:rows(true),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
        let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
        host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
        let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::from_snapshot(client.clone(),snap,None);
        state.owner_cell_ui.native(Some(native));
        let mut app=rune::AppSpec::without_init("Neutral actual B1 field",size,covered_view);app.poll=Some(crate::gui::poll);
        let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        // Account for local scheduling separately from worker stamp wakes.
        // The existing window registration itself sends one initial wake.
        let owner_thread=std::thread::current().id();
        let binding_posts=std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let posted=binding_posts.clone();
        crate::gui::setup(&mut rt.state,std::sync::Arc::new(move||{
            if std::thread::current().id()==owner_thread{posted.fetch_add(1,std::sync::atomic::Ordering::SeqCst);}
        }));
        let take_posts=||binding_posts.swap(0,std::sync::atomic::Ordering::SeqCst);
        assert_eq!(take_posts(),1);
        raster(&mut rt);observe(&mut rt,1);raster(&mut rt);observe(&mut rt,2);
        #[cfg(target_pointer_width="64")]
        if check_c2{assert_eq!(client.c2_test_readiness(scope.clone(),2).unwrap(),(Some(true),true),
            "clean actual initial root must really be C2 ready (not a vacuous negative)");}
        let suffix="-b1-filter-753a31";
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))).expect("real visible B1 target");
        let key=e.key.unwrap();assert_eq!(e.rect,e.visible);let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
        let l=&rt.state.owner_cell_ui.chooser_native;assert!(l.hits.contains_key(&key)&&l.drawn.is_some(),"actual field marker not admitted: {} hits, Drawn {:?}, picked {:?}",l.hits.len(),l.drawn,picked(&rt,p));
        assert_eq!(read()["enabled"],true);assert!(l.draft.is_none());
        boundary(&mut rt,2);
        assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&packet(2,1,1,p,0,0,""),"",scale,1),Route::Handled));
        assert!(rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|!h.cancelled),"Down not reserved for exact marker");
        boundary(&mut rt,3);
        let up=crate::gui::data_nav::owner_cell::input(&mut rt,&packet(3,1,2,p,1,0,""),"",scale,2);
        assert!(matches!(up,Route::FilterFocusFrame),"only genuine focus/operator Up requests the synchronous focused frame");
        let d=rt.state.owner_cell_ui.chooser_native.draft().expect("actual Up failed to create draft from physical pair");
        let expected_op=FilterOperator::Contains;assert_eq!(d.operator,expected_op);
        let packed_x=0x8002_2d58; // represented VK_X, scan 0x2d, Text family
        // Same synchronous one-frame contract that dispatch_v2 now
        // uses for FilterFocusFrame, with actual CPU Drawn (not a
        // fake Session/GPU/Win32). No intervening posted frame.
        let mut frame=3;
        raster(&mut rt);let before=probe(&rt);observe(&mut rt,frame);
        assert!(rt.state.owner_cell_ui.chooser_native.draft().is_some(),"draft failed fresh actual Drawn: {before}");
        assert!(focused(&rt,rt.state.owner_cell_ui.chooser_native.draft().unwrap(),true),"actual focused input mismatch: {}",probe(&rt));
        assert!(events.0.lock().unwrap().is_empty());
        boundary(&mut rt,7);let r=filter_input(&mut rt,&packet(7,3,4,[0.,0.],0,packed_x,"x"),"x",4).unwrap();assert!(r.admitted&&!r.handled);
        boundary(&mut rt,9);let r=filter_input(&mut rt,&packet(9,4,5,[0.,0.],0,0,"x"),"x",5).unwrap();assert!(r.admitted&&r.handled);
        boundary(&mut rt,8);let r=filter_input(&mut rt,&packet(8,3,6,[0.,0.],0,packed_x,"x"),"x",6).unwrap();assert!(r.admitted&&r.handled);
        frame+=1;raster(&mut rt);let before=probe(&rt);observe(&mut rt,frame);
        let d=rt.state.owner_cell_ui.chooser_native.draft().unwrap_or_else(||panic!("typed draft failed Drawn: {before}"));
        assert_eq!(d.edit.text,"x");assert!(focused(&rt,d,true));assert!(events.0.lock().unwrap().is_empty());
        // Let the actual owner-delayed editing timer settle naturally,
        // not explicit Enter. A new actual Drawn issues one offer.
        std::thread::sleep(std::time::Duration::from_millis(525));
        frame+=1;raster(&mut rt);observe(&mut rt,frame);
        let receipt:Receipt={let e=events.0.lock().unwrap();assert_eq!(e.len(),1);assert_eq!((&e[0].0[..],&e[0].1[..]),("Grid","table_header_offer"));serde_json::from_str(&e[0].2).unwrap()};
        assert_eq!(receipt.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:expected_op,values:vec![FilterScalar::Text{value:"x".into()}]}});
        assert_eq!(receipt.expected,pair);assert_eq!(receipt.scope,scope);assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
        let original_focus=rt.core().focus_gen();let mut pair_now=pair;let mut seq=7u64;
        let mut offered=receipt;let mut completed=0u64;let mut previous:Option<Receipt>=None;let (mut zero_epochs,mut restore_epochs)=(0u64,0u64);
        for (step,text,visible) in [(0,"x",true),(1,"xy",false),(2,"x",true),(3,"",true)]{
            if step>0{
                let d=rt.state.owner_cell_ui.chooser_native.draft().expect("post-ACK fresh local draft without reclick");assert!(focused(&rt,d,true));assert_eq!(rt.core().focus_gen(),original_focus);
                if step==1{
                    assert_eq!(d.edit.text,"x");assert_eq!((d.edit.anchor,d.edit.focus),(1,1));
                    let packed_y=0x8002_1559;
                    boundary(&mut rt,7);assert!(filter_input(&mut rt,&packet(7,3,seq,[0.,0.],0,packed_y,"y"),"y",seq).unwrap().admitted);seq+=1;
                    boundary(&mut rt,9);assert!(filter_input(&mut rt,&packet(9,4,seq,[0.,0.],0,0,"y"),"y",seq).unwrap().admitted);seq+=1;
                    boundary(&mut rt,8);assert!(filter_input(&mut rt,&packet(8,3,seq,[0.,0.],0,packed_y,"y"),"y",seq).unwrap().admitted);seq+=1;
                }else{
                    boundary(&mut rt,7);assert!(filter_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"Backspace"),"Backspace",seq).unwrap().admitted);seq+=1;
                    boundary(&mut rt,8);assert!(filter_input(&mut rt,&packet(8,3,seq,[0.,0.],0,0,"Backspace"),"Backspace",seq).unwrap().admitted);seq+=1;
                }
                frame+=1;raster(&mut rt);observe(&mut rt,frame);assert_eq!(rt.state.owner_cell_ui.chooser_native.draft().unwrap().edit.text,text);
                std::thread::sleep(std::time::Duration::from_millis(525));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                offered={let e=events.0.lock().unwrap();assert_eq!(e.len(),(step+1) as usize);serde_json::from_str(&e[step as usize].2).unwrap()};
            }
            assert_eq!(offered.expected,pair_now);
            if mixed&&mode==0{
                let mut wrong=offered.clone();wrong.action=Action::ClearFilter{column:"u:2".into()};
                assert_eq!(client.owner_scalar_focus_progress(wrong.clone(),None).unwrap(),crate::owner_header::ScalarFocusProgress::Denied);
                let stamp=client.snapshot(None).unwrap().unwrap().stamp;
                assert!(host.owner_header_exchange(Request::Finish(wrong,Effect::Committed,ViewResult::Published)).is_err());
                assert!(client.snapshot(Some(stamp)).unwrap().is_none());
                if let Some(old)=previous.as_ref(){assert_eq!(client.owner_scalar_focus_progress(old.clone(),None).unwrap(),crate::owner_header::ScalarFocusProgress::Denied);}
                assert!(matches!(client.owner_scalar_focus_progress(offered.clone(),None).unwrap(),crate::owner_header::ScalarFocusProgress::Pending(p) if p==pair_now));
            }
            if text.is_empty(){assert_eq!(offered.action,Action::ClearFilter{column:"u:1".into()});}
            else{assert_eq!(offered.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:FilterOperator::Contains,values:vec![FilterScalar::Text{value:text.into()}]}});}
            if mode==2{
                // Known no-effect terminal rejection is cleanup only.
                host.owner_header_exchange(Request::Decline(offered.clone())).unwrap();let rejected_stamp=client.snapshot(None).unwrap().unwrap().stamp;
                host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
                let rejected_ack=client.snapshot(None).unwrap().unwrap().stamp;assert_ne!(rejected_ack,rejected_stamp,"first marked rejected ACK wakes cleanup");
                host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Rejected,ViewResult::Current)).unwrap();assert!(client.snapshot(Some(rejected_ack)).unwrap().is_none());
                let mut actual_draw=false;for _ in 0..4{if paint(&mut rt,false){frame+=1;observe(&mut rt,frame);actual_draw=true;}}
                assert_eq!(take_posts(),0,"a rejected terminal cannot schedule a binding");
                assert!(actual_draw,"actual unforced rejected ACK cleanup Drawn");
                assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none()&&rt.state.owner_cell_ui.chooser_native.scalar_focus.is_none());assert_eq!(events.0.lock().unwrap().len(),1);break
            }
            if mode==0{
                // One actual delayed passive field Drawn before Claim must
                // preserve the exact Offered owner receipt, without granting
                // new local draft/write authority or replaying the event.
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                assert_eq!(read()["transaction"]["phase"],"offered");assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
                assert!(rt.state.owner_cell_ui.chooser_native.scalar_focus.is_some()&&rt.presented_focus_key()==Some(key.as_str())&&rt.core().focus_gen()==original_focus);
                assert_eq!(events.0.lock().unwrap().len(),(step+1) as usize);
            }
            let epoch_before=rt.state.owner_cell_ui.native_scope().unwrap().geometry_epoch;
            host.owner_header_exchange(Request::Claim(offered.clone())).unwrap();host.owner_header_exchange(Request::Begin(offered.clone())).unwrap();
            let projection=header.columns[0].inline_filter.as_mut().unwrap();projection.committed=match &offered.action{
                Action::ApplyFilter{criterion,..}=>FilterCommitted::Exact{criterion:criterion.clone()},Action::ClearFilter{..}=>FilterCommitted::Absent,_=>panic!("scalar")};
            header.columns[0].filter_active=!text.is_empty();header.columns[0].filter_summary=if text.is_empty(){String::new()}else{format!("contains {text}")};
            header.stamp.filters+=1;header.source_total=u64::from(visible);
            if mixed{
                let paged=header.columns[1].inline_filter.as_mut().unwrap().paged_values.as_mut().unwrap();
                let mut raw=serde_json::to_value(&*paged).unwrap();raw["catalog_revision"]=serde_json::json!(step+2);
                raw["catalog_fingerprint"]=serde_json::json!(format!("{:064x}",step+2));*paged=serde_json::from_value(raw).unwrap();header.stamp.choices+=1;
            }
            host.owner_header_exchange(Request::Mark(offered.clone(),Effect::Committed)).unwrap();
            host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:offered.clone(),header:header.clone(),
                body:CellPatch::ReplaceData{expected:pair_now.body.version,source_epoch:pair_now.body.source_epoch,
                    snapshot:CellSnapshot{columns:columns(),rows:rows(visible),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
            let post:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();assert!(post.body.successor(pair_now.body));
            host.owner_header_exchange(Request::Adopted(offered.clone(),post)).unwrap();
            host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            let mut body_changes=0u64;for _ in 0..3{frame+=1;raster(&mut rt);body_changes+=u64::from(observe(&mut rt,frame));}
            let epoch_after=rt.state.owner_cell_ui.native_scope().unwrap().geometry_epoch;
            assert_eq!(epoch_after,epoch_before+body_changes,"exact actual body geometry epoch fence, not synthetic authority");
            if mode==0{
                // Genuine zero-row publication must retain the same native
                // geometry epoch in this actual header-only marker path.
                // No speculative carry across an observed geometry fence.
                if step==1{zero_epochs=body_changes;}else if step==2{restore_epochs=body_changes;}
                assert_eq!(body_changes,0,"actual integrated preview has no native body geometry change; investigate any real fence separately");
            }
            assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none(),"no draft/authority before exact terminal ACK");
            assert_eq!(rt.presented_focus_key(),Some(key.as_str()),"same passive focus before ACK without forcing it");assert_eq!(rt.core().focus_gen(),original_focus);
            assert!(matches!(client.owner_scalar_focus_progress(offered.clone(),None).unwrap(),crate::owner_header::ScalarFocusProgress::Pending(p) if p==post));
            if let Some(w)=rt.state.owner_cell_ui.chooser_native.drawn{assert_eq!(client.owner_scalar_focus_progress(offered.clone(),Some(w)).unwrap(),crate::owner_header::ScalarFocusProgress::Denied);}
            if mode==1{
                // Genuine actual native focus loss, not a fabricated
                // focus gen or body-geometry continuation.
                let mut inactive=rt.state.owner_cell_ui.native_scope().unwrap();inactive.focus_epoch+=1;inactive.interactive=false;
                client.owner_cell_native_scope(inactive).unwrap();rt.state.owner_cell_ui.native(Some(inactive));rt.window_focus(false);
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
            }else if mode==4{
                // Actual local focus moves to another real focusable field
                // and returns within the same native window/lease. The two
                // genuine renderer frames are intentionally not submitted as
                // new owner Drawn proofs: final after_drawn must detect the
                // changed local focus generation even though the key matches.
                let other=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with("-b1-filter-753a32"))).unwrap().key.unwrap();
                rt.update(|_,tx|tx.focus(other.clone(),true));raster(&mut rt);assert_eq!(rt.presented_focus_key(),Some(other.as_str()));assert_ne!(rt.core().focus_gen(),original_focus);
                rt.update(|_,tx|tx.focus(key.clone(),true));raster(&mut rt);assert_eq!(rt.presented_focus_key(),Some(key.as_str()));assert_ne!(rt.core().focus_gen(),original_focus);
                frame+=1;observe(&mut rt,frame);
            }else if mode==7{
                // Actual other field focus before owner after_drawn. The
                // old scalar placeholder may not consume the new field's
                // native key just because its own cancellation is pending.
                let other=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with("-b1-filter-753a32"))).unwrap().key.unwrap();
                rt.update(|_,tx|tx.focus(other.clone(),true));raster(&mut rt);assert_eq!(rt.presented_focus_key(),Some(other.as_str()));assert_ne!(rt.core().focus_gen(),original_focus);
                boundary(&mut rt,7);let r=filter_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"a"),"a",seq);seq+=1;
                assert!(r.is_none_or(|r|!r.handled&&!r.admitted),"foreign actual focus input must retain prior fallback");
                assert!(rt.state.owner_cell_ui.chooser_native.scalar_focus.is_none());
                frame+=1;observe(&mut rt,frame);
            }else if mode==5{
                // Genuine external native geometry change (not owner body
                // frame) must not preserve the detached local continuation.
                let mut n=rt.state.owner_cell_ui.native_scope().unwrap();n.geometry_epoch+=1;client.owner_cell_native_scope(n).unwrap();rt.state.owner_cell_ui.native(Some(n));
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
            }else if mode==6{
                // Real above-painted foreign cover, not an inferred marker
                // or a test-only rejection. It must deny new draft after ACK.
                let field=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).unwrap();
                FOCUS_COVER.with(|c|c.set(Some(field.rect)));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                let es=rt.elements();let target=es.iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).unwrap();
                let cover=es.iter().find(|e|!e.exiting&&e.key.as_deref()==Some("foreign-scalar-filter-cover")).unwrap();
                let [x,y,w,h]=target.rect;let idx=rt.core().node_index(&target.path).unwrap();
                assert!(same_aperture(cover.visible,cover.rect)&&cover.rect==target.rect&&cover.opacity>0.&&
                    !rt.core().drawn_above_node(idx,[x,y,x+w,y+h]).is_empty()&&!strict_band_uncovered(&rt,target,target.rect,&es,&band_paint_positions(&rt))&&
                    rt.elements_at_with(x+w*0.5,y+h*0.5,Pick::new().transparent(true)).first().is_some_and(|e|e.path()==cover.path));
                assert!(rt.state.owner_cell_ui.chooser_native.scalar_focus.is_none(),"interim actual obstruction irrevocably cancels local continuation");
                FOCUS_COVER.with(|c|c.set(None));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                let es=rt.elements();let target=es.iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).unwrap();
                assert!(strict_band_uncovered(&rt,target,target.rect,&es,&band_paint_positions(&rt)),"actual field clear again before ACK");
            }else if mode==3{
                // Genuine Tab must release the pending local placeholder
                // to ordinary navigation, not consume the key as an edit.
                boundary(&mut rt,7);let tab=filter_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"Tab"),"Tab",seq).unwrap();seq+=1;
                assert!(!tab.handled&&!tab.admitted);frame+=1;raster(&mut rt);observe(&mut rt,frame);
            }
            let before_ack=if mode==0{
                assert_eq!(read()["presented"],true);let w=rt.state.owner_cell_ui.chooser_native.drawn.expect("real successor Drawn before ACK");
                assert_eq!(w.pair,post);assert_eq!(client.owner_scalar_focus_progress(offered.clone(),Some(w)).unwrap(),crate::owner_header::ScalarFocusProgress::Denied);Some(w)
            }else{None};
            let stamp=client.snapshot(None).unwrap().unwrap().stamp;
            host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            let acked=client.snapshot(None).unwrap().unwrap();if let Some(w)=before_ack{
                assert_ne!(acked.stamp,stamp,"exact first marked terminal ACK wakes real snapshot");
                assert_eq!(read()["presented"],false);assert_eq!(read()["enabled"],false);
                assert_eq!(client.owner_scalar_focus_progress(offered.clone(),Some(w)).unwrap(),crate::owner_header::ScalarFocusProgress::Denied,"pre-ACK Drawn is stale immediately after ACK");
            }
            host.owner_header_exchange(Request::Finish(offered.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            assert!(client.snapshot(Some(acked.stamp)).unwrap().is_none(),"duplicate ACK no new wake");
            #[cfg(target_pointer_width="64")]
            if check_c2{
                assert!(rt.state.owner_cell_ui.chooser_native.scalar_focus.is_some());
                // Independent actual worker gate: ordinary ACK is already
                // exact, but its continuation is still retained on this scope.
                assert!(!client.c2_test_readiness(scope.clone(),frame).unwrap().1,
                    "ACK alone cannot clear exact ordinary worker continuation");
            }
            let mut unforced_drawn=false;
            assert_eq!(take_posts(),0,"no binding wake before the actual ACK paint");
            for _ in 0..4{if paint(&mut rt,false){
                frame+=1;let _changed=observe(&mut rt,frame);
                #[cfg(target_pointer_width="64")]
                if check_c2{
                    assert!(!_changed,"same actual native geometry in this fixture");
                    // Inspect this precise actual painted observation, after
                    // ordinary after_drawn runs, not a later frame or denial status.
                    assert_eq!(client.c2_test_readiness(scope.clone(),frame).unwrap().0,Some(false),
                        "first ACK Drawn/reopened ordinary draft cannot mint C2 readiness");
                }
                unforced_drawn=true;
            }}
            assert_eq!(take_posts(),usize::from(mode==0),"one local binding wake per accepted continuation only");
            if mode==0{assert!(unforced_drawn&&read()["presented"]==true&&read()["enabled"]==true,"actual fresh Drawn due to ACK wake, no simulated input/invalidation");}
            previous=Some(offered.clone());pair_now=post;completed+=1;assert_eq!(read()["header"]["source_total"],u64::from(visible));
            if mode!=0{assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none()&&rt.state.owner_cell_ui.chooser_native.scalar_focus.is_none());assert_eq!(events.0.lock().unwrap().len(),1);break}
            let d=rt.state.owner_cell_ui.chooser_native.draft().expect("positively acknowledged same field must create fresh model");
            assert!(focused(&rt,d,true));assert_eq!(d.id.pair,pair_now);assert_eq!(d.edit.text,text);assert_eq!(rt.core().focus_gen(),original_focus);
            assert_eq!((d.edit.anchor,d.edit.focus),(text.len(),text.len()));assert_eq!(read()["enabled"],true);assert!(rt.state.owner_cell_ui.chooser_native.scalar_focus.is_none());
            assert_eq!(events.0.lock().unwrap().len(),(step+1) as usize);
            #[cfg(target_pointer_width="64")]
            if check_c2{
                let enable=serde_json::json!({"kind":"enable","scope":scope,"expected":pair_now,
                    "relations":[{"occurrence":"i:1","slot":"detail","revision":1}]});
                assert_eq!(detail_request(&host,enable.clone()).err(),Some(crate::UNSUPPORTED),
                    "real C2 Enable denied while exact ordinary draft/continuation is current");
                // Real ordinary Escape Down/Up; never cancel ordinary state
                // just to admit C2 from inside the observer. Let actual poll
                // settle the queued focus cancellation and exact input tail.
                boundary(&mut rt,7);
                let escape=filter_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"Escape"),"Escape",seq).unwrap();seq+=1;
                assert!(escape.handled);
                boundary(&mut rt,8);let _=filter_input(&mut rt,&packet(8,3,seq,[0.,0.],0,0,"Escape"),"Escape",seq);
                assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
                let mut fresh_ready=false;
                for _ in 0..4{
                    frame+=1;raster(&mut rt);assert!(!observe(&mut rt,frame));
                    let l=&rt.state.owner_cell_ui.chooser_native;
                    if l.scalar_focus.is_none()&&l.scalar_focus_cancelled.is_none()&&l.draft.is_none()&&!l.retired_tail.blocked()&&
                        client.c2_test_readiness(scope.clone(),frame).unwrap()==(Some(true),true){
                        fresh_ready=true;break
                    }
                }
                assert!(fresh_ready,"actual fresh readiness only after ordinary cancellation/return");
                assert!(matches!(detail_request(&host,enable),Ok(ResultWire::Status)));
                let ResultWire::Read(raw)=detail_request(&host,serde_json::json!({"kind":"state","scope":scope})).unwrap()else{panic!("actual C2 state")};
                let state:serde_json::Value=serde_json::from_slice(&raw).unwrap();assert_eq!(state["enabled"],true);
                let registry=state["registry"].as_u64().unwrap();
                assert!(matches!(detail_request(&host,serde_json::json!({"kind":"disable","scope":scope,"registry":registry})),Ok(ResultWire::Status)));
                assert_eq!(events.0.lock().unwrap().len(),1,"no owner event replay or extra source effect");
                break
            }
        }
        if mode==0{
            let expected=if check_c2{1}else{4};assert_eq!(completed,expected);assert_eq!(events.0.lock().unwrap().len(),expected as usize);assert_eq!(read()["header"]["source_total"],1);
        }
        eprintln!("B1_FOCUS_CONTINUATION scale={} mixed={} mode={} actual_commits={} owner_events={} zero_body_epochs={} restore_body_epochs={}",scale,mixed,mode,completed,events.0.lock().unwrap().len(),zero_epochs,restore_epochs);
        FOCUS_COVER.with(|c|c.set(None));host.owner_header_exchange(Request::RetireAt(scope,pair_now)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
    }
}
