// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Actual retained CPU presentation, real worker, actual validated synthetic
// native ingress on the owner thread. No external OS input or provider claim.
use super::*;
use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK,BodyWorkerRequest as Q,BodyWorkerReply as R},
    data_nav::{Column,Row,owner::{self,Selection}},owner_cell::Capabilities,
    owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot,Object},
    owner_cell_presentation::Input,
    owner_header::{Header,HeaderColumn,Effect,Receipt,HeaderReleasePermit,
        body::{BodyAction,BodyAnchor,BodyBinding,BodyCommand,BodyCommandKind,BodyGesture,BodyProfileKind,BodyProjection,BodyReceipt,BodySelection,BodyTarget,CompleteBodyCurrent,BodyCurrentOp,BodyCurrentEffect,SelectionEffect,SelectionMode},
        body_actor::{BodyTransaction,BodyViewResult}},
    owner_header_worker::D1PairRequest,owner_header_wire::{Request,ResultWire}};
use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
#[derive(Default)]struct Events(Mutex<Vec<BodyReceipt>>);
extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{if CStr::from_ptr(node).to_bytes()==b"Grid"&&CStr::from_ptr(kind).to_bytes()==b"table_header_offer"{
        if let Ok(r)=serde_json::from_slice::<BodyReceipt>(CStr::from_ptr(payload).to_bytes()){
            if r.valid(){(&*(ctx as *const Events)).0.lock().unwrap().push(r);}
        }
    }}
}
fn row_target(key:&str)->BodyTarget{BodyTarget::Row{row:key.into()}}
fn icon_action()->BodyAction{BodyAction::Invoke{command:"map".into(),target:BodyTarget::Cell{row:"i:1".into(),column:"u:1".into()},gesture:BodyGesture::Primary,anchor:BodyAnchor::Icon,pressed_cell:None}}
fn profile(second:bool)->BodyProjection{BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:if second{2}else{1},selection_mode:SelectionMode::Row,copy_source:None,
    selection:Some(BodySelection{target:row_target(if second{"i:2"}else{"i:1"}),presented:true}),
    commands:vec![BodyCommand{key:"map".into(),kind:BodyCommandKind::OwnerCommand,gesture:BodyGesture::Primary,selection_effect:SelectionEffect::Preserve}],
    bindings:vec![BodyBinding{command:"map".into(),target:BodyTarget::Cell{row:"i:1".into(),column:"u:1".into()},anchor:BodyAnchor::Icon}]}}
fn columns()->Vec<Column>{vec![Column{key:"u:1".into(),label:"Item".into(),width:180.,editable:false}]}
fn rows()->Vec<Row>{vec![Row{key:"i:1".into(),cells:vec!["First".into()]},Row{key:"i:2".into(),cells:vec!["Second".into()]}]}
fn header()->Header{Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},columns:vec![HeaderColumn{key:"u:1".into(),caption:"Item".into(),
    visible:true,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:180.,resize:None,inline_filter:None}],
    visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:2,allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral results".into(),inline_filter_profile:None}}
fn body(stamp:BodyStamp)->CellPatch{let Object(p)=serde_json::from_value::<Object<Input>>(serde_json::json!({
    "assets":[{"key":"mark","icon":{"kind":"svg","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect width='24' height='24' fill='#00ff00'/></svg>"}}],
    "row_heights":[],"cells":[{"row":"i:1","column":"u:1","mode":"icon_only","icon":"mark","accessible_name":"Map"}]})).unwrap();
    CellPatch::ReplaceData{expected:stamp.version,source_epoch:stamp.source_epoch,snapshot:CellSnapshot{columns:columns(),rows:rows(),sort:None,active:None,presentation:Some(p)},caps:Some(Capabilities::default())}}
fn read(h:&RuneHost)->serde_json::Value{let ResultWire::Read(b)=h.owner_header_exchange(Request::Get(Instance{root:"Grid".into(),path:vec![]})).unwrap()else{panic!("root")};serde_json::from_slice(&b).unwrap()}
fn tx(h:&RuneHost,r:&BodyReceipt)->BodyTransaction{let R::Transaction(Some(t))=h.d1_exchange_for_test(Q::Get(r.clone())).unwrap()else{panic!("typed body transaction")};t}
fn status(h:&RuneHost,q:Q){assert!(matches!(h.d1_exchange_for_test(q).unwrap(),R::Status))}
fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32)->crate::RuneEmbedInputV2{
    crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>()as u32,kind,modifiers:0,code:0,x:p[0],y:p[1],dx:0.,dy:0.,text:std::ptr::null(),text_len:0,reserved:0},
        attachment_generation:2,origin,native_sequence:seq,native_time_ms:seq,pointer_id:1,button:if matches!(kind,2|3){1}else{0},flags}
}
fn raster(rt:&mut Runtime<WindowState>,f:u64)->Vec<u8>{
    rt.frame(1./60.);let scale=rt.core().env.scale;let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
    let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();
    assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt));after_drawn(rt,f);pixels
}
fn center(r:[f32;4])->[f32;2]{[r[0]+r[2]*0.5,r[1]+r[3]*0.5]}
fn hit(rt:&Runtime<WindowState>,row:&str)->Hit{
    let l=&rt.state.owner_cell_ui.chooser_native;let mut m=l.hits.values().filter(|h|matches!(&h.marker.target,Target::Body(b) if b.cell().row==row));let hit=m.next().unwrap_or_else(||panic!("no body Drawn {row}"));assert!(m.next().is_none());hit.clone()
}
fn pixel(pixels:&[u8],rt:&Runtime<WindowState>,p:[f32;2])->[u8;4]{
    let s=rt.core().env.scale;let w=(rt.state.snapshot.tree.w*s).round()as usize;let i=((p[1]*s).round()as usize*w+(p[0]*s).round()as usize)*4;
    pixels[i..i+4].try_into().unwrap()
}
fn arm(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,kind:u32,p:[f32;2]){arm_flags(rt,ing,seq,kind,p,if kind==3{1}else{0})}
fn arm_flags(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,kind:u32,p:[f32;2],flags:u32){
    *seq+=1;let e=packet(kind,1,*seq,p,flags);let (tag,kept)=ing.packet(rt,&e).unwrap();assert!(!kept);
    let scale=rt.core().env.scale;assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&e,"",scale,tag),Route::Handled))
}
fn release(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64)->bool{
    *seq+=1;let e=packet(5,2,*seq,[0.,0.],0);let (tag,kept)=ing.packet(rt,&e).unwrap();
    if !kept{let scale=rt.core().env.scale;let _=crate::gui::data_nav::owner_cell::input(rt,&e,"",scale,tag);}kept
}
fn raw_passive(h:&RuneHost,pair:PairStamp){assert_eq!(h.owner_cell_read("Grid".into()).err(),Some(crate::UNSUPPORTED));let raw=h.d1_raw_view_for_test().unwrap();assert!(raw.active.is_none()&&raw.capabilities==Capabilities::default());assert_eq!(BodyStamp::from(raw.stamp),pair.body);}
fn run_primary(negative:bool){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut ev=Events::default();let h=RuneHost::start(Some(callback),(&mut ev as *mut Events).cast()).unwrap();
    let size=(480.,320.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}})).unwrap();
    h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=h.open_embedded_gui().unwrap();let c=gui.client();let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:header(),profile:profile(false),body:body(expected)}));
    let installed=read(&h);let pair=serde_json::from_value::<PairStamp>(installed["actual"].clone()).unwrap();
    h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
    let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(negative),false);
    state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral D1 Primary",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(negative,if negative{1.5}else{1.}));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    raster(&mut rt,1);let initial=raster(&mut rt,2);let a=hit(&rt,"i:1");let b=hit(&rt,"i:2");
    raw_passive(&h,pair);let Target::Body(m)=&a.marker.target else{panic!("D1 mark")};let art=m.art_key().unwrap();
    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(art)).unwrap();
    let p=center(e.rect);let rgb=pixel(&initial,&rt,p);assert!(rgb[1]>rgb[0].saturating_add(40)&&rgb[1]>rgb[2].saturating_add(40),"real raster art {rgb:?}");
    assert_eq!(current(&rt,&a.marker,p).and_then(|v|v.0.body_action),Some(icon_action()));
    let sel=BodyAction::Select{target:row_target("i:2")};let q=[b.rect[0]+b.rect[2]-8.,b.rect[1]+b.rect[3]*0.5];
    assert_eq!(current(&rt,&b.marker,q).and_then(|v|v.0.body_action),Some(sel.clone()));
    let sample=|r:[f32;4]|[r[0]+r[2]-10.,r[1]+r[3]-4.];let old1=pixel(&initial,&rt,sample(a.rect));let old2=pixel(&initial,&rt,sample(b.rect));
    let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;
    if negative{
        let holder=rt.elements().into_iter().find(|x|!x.exiting&&x.key.as_deref()==Some(art.strip_suffix("-d1-art").unwrap())).unwrap();
        let p1=[holder.rect[0]+holder.rect[2]-0.5,p[1]];let p2=[p1[0]+1.5,p1[1]];
        assert_eq!(current(&rt,&a.marker,p1).and_then(|v|v.0.body_action),Some(icon_action()));
        assert_ne!(current(&rt,&a.marker,p2).and_then(|v|v.0.body_action),Some(icon_action()));
        arm(&mut rt,&mut ingress,&mut seq,2,p1);arm(&mut rt,&mut ingress,&mut seq,3,p2);assert!(!release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        raster(&mut rt,3);raster(&mut rt,4);
        arm(&mut rt,&mut ingress,&mut seq,2,p);arm(&mut rt,&mut ingress,&mut seq,3,p);
        let rec=ev.0.lock().unwrap()[0].clone();assert_eq!(rec.action,icon_action());
        let w=rt.state.owner_cell_ui.chooser_native.drawn.unwrap();
        // Exact serial/scope/pair/Drawn but wrong receipt discriminator cannot
        // retain the body. Delivered owner debt survives until exact ACK.
        let wrong=HeaderReleasePermit::delivered(&Receipt{serial:rec.serial,scope:rec.scope.clone(),expected:rec.expected,action:Action::SetColumnVisible{column:"u:1".into(),visible:false},facet_witness:None,paged_facet_witness:None,origin:None},w);
        assert!(!c.owner_cell_native_boundary_with_header_release(1,2,None,Some(wrong)).unwrap());let t=tx(&h,&rec);assert_eq!(t.view,Some(BodyViewResult::Current));assert_eq!(t.effect,Some(Effect::Rejected));assert!(h.owner_header_close_pending());status(&h,Q::Ack(t));
        assert_eq!(ev.0.lock().unwrap().len(),1);raw_passive(&h,pair);h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();c.owner_cell_native_detach(1,2).unwrap();return;
    }
    arm(&mut rt,&mut ingress,&mut seq,2,p);arm(&mut rt,&mut ingress,&mut seq,3,p);assert!(release(&mut rt,&mut ingress,&mut seq));
    let rec=ev.0.lock().unwrap()[0].clone();assert_eq!(rec.action,icon_action());assert_eq!(rec.expected,pair);
    status(&h,Q::Claim(rec.clone()));status(&h,Q::Begin(rec.clone()));let mut effects=1;status(&h,Q::Mark(rec.clone(),Effect::Committed));
    let R::Current(done)=h.d1_exchange_for_test(Q::Complete(CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:rec.clone(),effect:BodyCurrentEffect::Committed,header:header(),body_action_profile:profile(false),body:body(pair.body)})).unwrap()else{panic!("side effect current")};
    assert_eq!(done.actual,pair);status(&h,Q::Ack(tx(&h,&rec)));assert_eq!(effects,1);raw_passive(&h,pair);
    raster(&mut rt,3);raster(&mut rt,4);
    arm(&mut rt,&mut ingress,&mut seq,2,q);arm(&mut rt,&mut ingress,&mut seq,3,q);assert!(release(&mut rt,&mut ingress,&mut seq));
    let rec=ev.0.lock().unwrap()[1].clone();assert_eq!(rec.action,sel);status(&h,Q::Claim(rec.clone()));status(&h,Q::Begin(rec.clone()));effects+=1;status(&h,Q::Mark(rec.clone(),Effect::Committed));
    status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:rec.clone(),header:header(),profile:profile(true),body:body(pair.body)}));
    let after:PairStamp=serde_json::from_value(read(&h)["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));assert_eq!(after.header,pair.header);
    status(&h,Q::Adopt(rec.clone(),after));status(&h,Q::Finish(rec.clone()));status(&h,Q::Ack(tx(&h,&rec)));
    raster(&mut rt,5);let changed=raster(&mut rt,6);assert_eq!(effects,2);assert_eq!(ev.0.lock().unwrap().len(),2);
    raw_passive(&h,after);assert_eq!(read(&h)["body_action_profile"],serde_json::to_value(profile(true)).unwrap());
    let na=hit(&rt,"i:1");let nb=hit(&rt,"i:2");assert_ne!(old1,pixel(&changed,&rt,sample(na.rect)));assert_ne!(old2,pixel(&changed,&rt,sample(nb.rect)));
    h.owner_header_exchange(Request::RetireAt(scope,after)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
}
#[test]fn d1p_actual_primary_icon_and_owner_selection_raster_pointer_release(){run_primary(false)}
#[test]fn d1p_denied_icon_cross_region_and_wrong_typed_release_no_retarget(){run_primary(true)}
fn double_profile(second:bool)->BodyProjection{
    let mut p=profile(second);
    p.commands.insert(0,BodyCommand{key:"card".into(),kind:BodyCommandKind::Activate,gesture:BodyGesture::Double,selection_effect:SelectionEffect::TargetRow});
    p.bindings.insert(0,BodyBinding{command:"card".into(),target:BodyTarget::Cell{row:"i:2".into(),column:"u:1".into()},anchor:BodyAnchor::Cell});p
}
fn double_action()->BodyAction{BodyAction::Invoke{command:"card".into(),target:BodyTarget::Cell{row:"i:2".into(),column:"u:1".into()},gesture:BodyGesture::Double,anchor:BodyAnchor::Cell,pressed_cell:None}}
fn run_double(single:bool){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());let mut ev=Events::default();
    let h=RuneHost::start(Some(callback),(&mut ev as *mut Events).cast()).unwrap();let size=(480.,320.);
    let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}})).unwrap();
    h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=h.open_embedded_gui().unwrap();let c=gui.client();let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:header(),profile:double_profile(false),body:body(expected)}));
    let get=read(&h);let pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();
    h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
    let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(single),false);
    state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral D1 Double",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(single,if single{1.5}else{1.}));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    raster(&mut rt,1);raster(&mut rt,2);let b=hit(&rt,"i:2");let q=[b.rect[0]+b.rect[2]-8.,b.rect[1]+b.rect[3]*0.5];
    let a=hit(&rt,"i:1");let p=center(a.rect);let proof=current(&rt,&b.marker,q).unwrap();assert_eq!(proof.0.body_double,Some(double_action()));assert_eq!(proof.0.body_action,Some(BodyAction::Select{target:row_target("i:2")}));
    let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;let mut frame=2;
    if !single{
        // Orphan double flag cannot mint either Select or card.
        arm_flags(&mut rt,&mut ingress,&mut seq,2,q,2);arm(&mut rt,&mut ingress,&mut seq,3,q);assert!(!release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        frame+=1;raster(&mut rt,frame);frame+=1;raster(&mut rt,frame);
        // A real first pair on row2 followed by second Down on row1 never
        // retargets to the primary map icon, nor completes card.
        arm(&mut rt,&mut ingress,&mut seq,2,q);arm(&mut rt,&mut ingress,&mut seq,3,q);assert!(!release(&mut rt,&mut ingress,&mut seq));assert!(rt.state.owner_cell_ui.chooser_native.body_first.is_some());
        arm_flags(&mut rt,&mut ingress,&mut seq,2,p,2);arm(&mut rt,&mut ingress,&mut seq,3,p);assert!(!release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        frame+=1;raster(&mut rt,frame);frame+=1;raster(&mut rt,frame);
    }
    arm(&mut rt,&mut ingress,&mut seq,2,q);arm(&mut rt,&mut ingress,&mut seq,3,q);assert!(!release(&mut rt,&mut ingress,&mut seq));
    assert!(ev.0.lock().unwrap().is_empty());assert_eq!(read(&h)["actual"],get["actual"]);assert!(rt.state.owner_cell_ui.chooser_native.body_first.as_ref().is_some_and(|f|f.capture));
    if single{
        let wait=rt.state.owner_cell_ui.chooser_native.body_first.as_ref().unwrap().due.saturating_duration_since(Instant::now())+Duration::from_millis(10);
        std::thread::sleep(wait);frame+=1;raster(&mut rt,frame);
    }else{
        arm_flags(&mut rt,&mut ingress,&mut seq,2,q,2);arm(&mut rt,&mut ingress,&mut seq,3,q);assert!(release(&mut rt,&mut ingress,&mut seq));
    }
    let list=ev.0.lock().unwrap().clone();assert_eq!(list.len(),1);let rec=list[0].clone();
    assert_eq!(rec.action,if single{BodyAction::Select{target:row_target("i:2")}}else{double_action()});assert_eq!(rec.expected,pair);
    status(&h,Q::Claim(rec.clone()));status(&h,Q::Begin(rec.clone()));status(&h,Q::Mark(rec.clone(),Effect::Committed));
    status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:rec.clone(),header:header(),profile:double_profile(true),body:body(pair.body)}));
    let after:PairStamp=serde_json::from_value(read(&h)["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));status(&h,Q::Adopt(rec.clone(),after));status(&h,Q::Finish(rec.clone()));status(&h,Q::Ack(tx(&h,&rec)));raw_passive(&h,after);
    frame+=1;raster(&mut rt,frame);assert!(rt.state.owner_cell_ui.chooser_native.body_first.is_none());assert_eq!(ev.0.lock().unwrap().len(),1);
    h.owner_header_exchange(Request::RetireAt(scope,after)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
}
#[test]fn d1d_actual_double_pair_reject_orphan_and_cross_target_then_one_card(){run_double(false)}
#[test]fn d1d_declared_overlap_single_select_only_after_real_interval_and_drawn(){run_double(true)}

fn copy_profile()->BodyProjection{
    let mut p=profile(false);
    p.copy_source=Some(crate::owner_header::body::BodyCopySource{target:BodyTarget::Cell{row:"i:1".into(),column:"u:1".into()},epoch:1});
    p.commands.insert(0,BodyCommand{key:"copy".into(),kind:BodyCommandKind::Copy,gesture:BodyGesture::CopyChord,selection_effect:SelectionEffect::Preserve});
    for (i,key) in ["i:1","i:2"].into_iter().enumerate(){p.bindings.insert(i,BodyBinding{command:"copy".into(),target:BodyTarget::Cell{row:key.into(),column:"u:1".into()},anchor:BodyAnchor::FocusedCell});}
    p
}
fn copy_action()->BodyAction{BodyAction::Invoke{command:"copy".into(),target:BodyTarget::Cell{row:"i:1".into(),column:"u:1".into()},gesture:BodyGesture::CopyChord,anchor:BodyAnchor::FocusedCell,pressed_cell:None}}
fn copy_packet(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,kind:u32,code:u32,mods:u32,text:&str)->Option<bool>{
    *seq+=1;let e=crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>()as u32,kind,modifiers:mods,code,x:0.,y:0.,dx:0.,dy:0.,text:text.as_ptr().cast(),text_len:text.len()as u32,reserved:0},
        attachment_generation:2,origin:if kind==9{4}else{3},native_sequence:*seq,native_time_ms:*seq,pointer_id:0,button:0,flags:0};
    let (tag,kept)=ing.packet(rt,&e).unwrap();assert!(!kept);
    crate::gui::data_nav::owner_cell::body_copy_input(rt,&e,text,tag)
}
fn run_copy(packed:bool){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());let mut ev=Events::default();
    let h=RuneHost::start(Some(callback),(&mut ev as *mut Events).cast()).unwrap();let size=(480.,320.);
    let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"edit","name":"Ordinary","align":"top","x":0,"y":0,"w":size.0,"h":30.,"text":"Neutral edit"},{"kind":"table","name":"Grid","align":"client","x":0,"y":30,"w":size.0,"h":size.1-30.,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}})).unwrap();
    h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=h.open_embedded_gui().unwrap();let c=gui.client();let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:header(),profile:copy_profile(),body:body(expected)}));
    let get=read(&h);let pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
    let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(packed),false);
    state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral D1 Copy",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(packed,if packed{1.5}else{1.}));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    raster(&mut rt,1);raster(&mut rt,2);let a=hit(&rt,"i:1");let p=[a.rect[0]+a.rect[2]-8.,a.rect[1]+a.rect[3]*0.5];let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;let mut frame=2;
    // Real selected body click outside artwork refreshes the actual owner
    // pressed witness even when authoritative row selection is unchanged.
    arm(&mut rt,&mut ingress,&mut seq,2,p);arm(&mut rt,&mut ingress,&mut seq,3,p);assert!(release(&mut rt,&mut ingress,&mut seq));
    let press=ev.0.lock().unwrap()[0].clone();assert_eq!(press.action,BodyAction::Press{target:row_target("i:1"),cell:BodyTarget::Cell{row:"i:1".into(),column:"u:1".into()}});
    status(&h,Q::Claim(press.clone()));status(&h,Q::Begin(press.clone()));status(&h,Q::Mark(press.clone(),Effect::Committed));let mut post_profile=copy_profile();post_profile.copy_source.as_mut().unwrap().epoch=2;
    status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:press.clone(),header:header(),profile:post_profile.clone(),body:body(pair.body)}));let after:PairStamp=serde_json::from_value(read(&h)["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));assert_eq!(read(&h)["body_action_profile"],serde_json::to_value(&post_profile).unwrap());
    status(&h,Q::Adopt(press.clone(),after));status(&h,Q::Finish(press.clone()));status(&h,Q::Ack(tx(&h,&press)));let pair=after;assert_eq!(ev.0.lock().unwrap().len(),1);ev.0.lock().unwrap().clear();
    frame+=1;raster(&mut rt,frame);frame+=1;raster(&mut rt,frame);
    let key=hit(&rt,"i:1").marker.key.clone();let other=hit(&rt,"i:2").marker.key.clone();let ordinary=crate::gui::view::node_key(rt.state.snapshot.stamp,"Ordinary");
    assert_eq!(rt.presented_focus_key(),Some(key.as_str()));assert!(copy_focus(&rt).is_some());assert!(ev.0.lock().unwrap().is_empty());
    let code=if packed{0x8000_0000|0x43|(0x2e<<8)|(2<<17)}else{0};
    let ck=|rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,k,c,m|{
        assert_eq!(copy_packet(rt,ing,seq,k,c,m,"c"),Some(false));
    };
    // Orphan Up cannot mint.
    ck(&mut rt,&mut ingress,&mut seq,8,code,2);assert!(ev.0.lock().unwrap().is_empty());
    if packed{
        // Same logical C but different physical scan in actual Up cannot
        // borrow preceding Down; mixed packed/unpaired denied likewise.
        ck(&mut rt,&mut ingress,&mut seq,7,code,2);ck(&mut rt,&mut ingress,&mut seq,8,code^(1<<8),2);
        ck(&mut rt,&mut ingress,&mut seq,7,code,2);ck(&mut rt,&mut ingress,&mut seq,8,0,2);
        assert!(ev.0.lock().unwrap().is_empty());
    }
    // Exact Down then real focus transfer to unselected different row;
    // current owner selection cannot be inferred from focus or ordinal.
    ck(&mut rt,&mut ingress,&mut seq,7,code,2);
    rt.update(|_,tx|tx.focus(other.clone(),true));frame+=1;raster(&mut rt,frame);
    assert_eq!(rt.presented_focus_key(),Some(other.as_str()));assert!(copy_focus(&rt).is_none());
    ck(&mut rt,&mut ingress,&mut seq,8,code,2);
    ck(&mut rt,&mut ingress,&mut seq,7,code,2);ck(&mut rt,&mut ingress,&mut seq,8,code,2);
    assert!(ev.0.lock().unwrap().is_empty());raw_passive(&h,pair);
    rt.update(|_,tx|tx.focus(key.clone(),true));frame+=1;raster(&mut rt,frame);
    assert_eq!(rt.presented_focus_key(),Some(key.as_str()));assert!(copy_focus(&rt).is_some());
    // Same attachment exact native lifecycle or malformed input retires only
    // positive proof. Its owned negative Up cannot fall into ordinary edit.
    ck(&mut rt,&mut ingress,&mut seq,7,code,2);
    if packed{
        seq+=1;
        let cancel=crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>()as u32,kind:12,modifiers:0,code:0,x:0.,y:0.,dx:0.,dy:0.,text:std::ptr::null(),text_len:0,reserved:0},
            attachment_generation:2,origin:6,native_sequence:seq,native_time_ms:seq,pointer_id:0,button:0,flags:0};
        assert!(!ingress.packet(&mut rt,&cancel).unwrap().1);
    }else{
        let invalid=crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>()as u32,kind:8,modifiers:2,code:0,x:0.,y:0.,dx:0.,dy:0.,text:b"c".as_ptr().cast(),text_len:1,reserved:0},
            attachment_generation:2,origin:4,native_sequence:seq+1,native_time_ms:seq+1,pointer_id:0,button:0,flags:0};
        assert_eq!(ingress.packet(&mut rt,&invalid).err(),Some(crate::BAD_ARGUMENT));
    }
    assert!(rt.state.owner_cell_ui.chooser_native.body_keys.iter().any(|k|k.proof.is_none()));
    rt.update(|_,tx|tx.focus(ordinary.clone(),true));frame+=1;raster(&mut rt,frame);
    assert_eq!(rt.presented_focus_key(),Some("field"));assert!(filter_ordinary_focus(&rt).is_some());assert!(!copy_focus_lane(&rt));assert!(copy_focus(&rt).is_none());
    ck(&mut rt,&mut ingress,&mut seq,8,code,2);assert!(ev.0.lock().unwrap().is_empty());
    assert!(rt.state.owner_cell_ui.chooser_native.body_keys.is_empty());
    rt.update(|_,tx|tx.focus(key.clone(),true));frame+=1;raster(&mut rt,frame);
    assert_eq!(rt.presented_focus_key(),Some(key.as_str()));assert!(copy_focus(&rt).is_some());
    ck(&mut rt,&mut ingress,&mut seq,7,code,2);assert!(ev.0.lock().unwrap().is_empty());
    ck(&mut rt,&mut ingress,&mut seq,7,code,18);assert!(ev.0.lock().unwrap().is_empty());
    ck(&mut rt,&mut ingress,&mut seq,8,code,2);
    let list=ev.0.lock().unwrap().clone();assert_eq!(list.len(),1);let r=list[0].clone();assert_eq!(r.action,copy_action());assert_eq!(r.expected,pair);
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    let R::Current(done)=h.d1_exchange_for_test(Q::Complete(CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:r.clone(),effect:BodyCurrentEffect::Committed,header:header(),body_action_profile:post_profile,body:body(pair.body)})).unwrap()else{panic!("exact owner copy current completion")};
    assert_eq!(done.actual,pair);status(&h,Q::Ack(tx(&h,&r)));raw_passive(&h,pair);
    frame+=1;raster(&mut rt,frame);ck(&mut rt,&mut ingress,&mut seq,8,code,2);assert_eq!(ev.0.lock().unwrap().len(),1);
    h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
}
#[test]fn d1k_actual_packed_copy_exact_focus_selection_and_no_retarget(){run_copy(true)}
#[test]fn d1k_actual_unpaired_copy_exact_focus_selection_and_no_retarget(){run_copy(false)}

#[test]fn d1_public_idle_c1_cpu_root_marker_and_real_chevron_pending_debt(){
    use crate::host::owner_header_detail_host::{DetailRequest as DQ,DetailReply as DR};
    use crate::owner_header::detail::Relation;
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());let mut ev=Events::default();
    let h=RuneHost::start(Some(callback),(&mut ev as *mut Events).cast()).unwrap();let size=(480.,320.);
    let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}})).unwrap();
    h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=h.open_embedded_gui().unwrap();let c=gui.client();let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:header(),profile:profile(false),body:body(expected)}));
    let get=read(&h);let pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();
    h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
    h.detail_internal_exchange(DQ::Enable{scope:scope.clone(),expected:pair,relations:vec![Relation{occurrence:"i:1".into(),slot:"rel".into(),revision:1}]}).unwrap();
    let ds=||{let DR::State(s)=h.detail_internal_exchange(DQ::State{scope:scope.clone()}).unwrap()else{panic!("detail state")};s};
    let initial=ds();assert!(initial.enabled);let registry=initial.registry_incarnation;
    let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(false),false);
    state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral D1/C1",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,1.));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    raster(&mut rt,1);let pixels=raster(&mut rt,2);let a=hit(&rt,"i:1");let Target::Body(m)=&a.marker.target else{panic!("actual root body")};
    let art=m.art_key().unwrap();let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(art)).unwrap();let p=center(e.rect);
    let rgb=pixel(&pixels,&rt,p);assert!(rgb[1]>rgb[0].saturating_add(40)&&rgb[1]>rgb[2].saturating_add(40));
    assert_eq!(current(&rt,&a.marker,p).and_then(|v|v.0.body_action),Some(icon_action()));
    let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;
    arm(&mut rt,&mut ingress,&mut seq,2,p);arm(&mut rt,&mut ingress,&mut seq,3,p);assert!(release(&mut rt,&mut ingress,&mut seq));
    let r=ev.0.lock().unwrap()[0].clone();assert_eq!(r.action,icon_action());status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    assert!(matches!(h.d1_exchange_for_test(Q::Complete(CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:r.clone(),effect:BodyCurrentEffect::Committed,header:header(),body_action_profile:profile(false),body:body(pair.body)})).unwrap(),R::Current(_)));
    status(&h,Q::Ack(tx(&h,&r)));assert_eq!(ds().registry_incarnation,registry);
    raster(&mut rt,3);raster(&mut rt,4);
    let chevron=rt.state.owner_cell_ui.chooser_native.hits.values().find(|h|matches!(&h.marker.target,Target::Detail(_))).unwrap().clone();
    let expand=center(chevron.rect);arm(&mut rt,&mut ingress,&mut seq,2,expand);arm(&mut rt,&mut ingress,&mut seq,3,expand);let _=release(&mut rt,&mut ingress,&mut seq);
    let token=ds().pending.unwrap();raster(&mut rt,5);raster(&mut rt,6);
    assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::Body(_))));
    h.detail_internal_exchange(DQ::Cancel{token}).unwrap();let terminal=ds().terminal.unwrap();assert!(!terminal.acknowledged);
    raster(&mut rt,7);raster(&mut rt,8);
    assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::Body(_))));
    h.detail_internal_exchange(DQ::AckTerminal{identity:terminal.identity}).unwrap();raster(&mut rt,9);raster(&mut rt,10);
    let root=hit(&rt,"i:1");assert_eq!(current(&rt,&root.marker,p).and_then(|v|v.0.body_action),Some(icon_action()));assert_eq!(ds().registry_incarnation,registry);assert_eq!(ev.0.lock().unwrap().len(),1);
    h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
}

#[test]fn d1_actual_pressed_copy_and_keyboard_navigation_preserve_owner_witness(){
    use crate::owner_header::body::{BodyCopySource,BodyDirection};
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());let mut ev=Events::default();let h=RuneHost::start(Some(callback),(&mut ev as *mut Events).cast()).unwrap();let size=(480.,320.);
    let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,"children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let mut cols=columns();let mut column=cols[0].clone();column.key="u:2".into();column.label="Other".into();cols.push(column);
    let mut rs=rows();for r in &mut rs{r.cells.push("Other".into());}let c0=cols.clone();let r0=rs.clone();
    let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:c0,rows:r0,selection:Selection::Clear,sort:None}})).unwrap();h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let mut head=header();let mut hc=head.columns[0].clone();hc.key="u:2".into();hc.caption="Other".into();head.columns.push(hc);head.visible_order.push("u:2".into());
    let body=|stamp:BodyStamp|CellPatch::ReplaceData{expected:stamp.version,source_epoch:stamp.source_epoch,snapshot:crate::owner_cell_wire::Snapshot{columns:cols.clone(),rows:rs.clone(),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
    let cell=|row:&str,column:&str|BodyTarget::Cell{row:row.into(),column:column.into()};let p=cell("i:1","u:1");let w=cell("i:2","u:2");
    let mut profile=BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:1,selection_mode:SelectionMode::Cell,selection:Some(BodySelection{target:p.clone(),presented:true}),copy_source:None,commands:vec![BodyCommand{key:"copy".into(),kind:BodyCommandKind::Copy,gesture:BodyGesture::CopyChord,selection_effect:SelectionEffect::Preserve}],bindings:vec![]};
    for row in ["i:1","i:2"]{for column in ["u:1","u:2"]{profile.bindings.push(BodyBinding{command:"copy".into(),target:cell(row,column),anchor:BodyAnchor::FocusedCell});}}
    let gui=h.open_embedded_gui().unwrap();let c=gui.client();let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:head.clone(),profile:profile.clone(),body:body(expected)}));let get=read(&h);let mut pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
    let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(false),false);state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral D1 exact P and W",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,1.));attach_text(&mut rt.text.atlas);rt.window_focus(true);let mut f=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
    let find=|rt:&Runtime<WindowState>,t:&BodyTarget|{let mut hits=rt.state.owner_cell_ui.chooser_native.hits.values().filter(|h|matches!(&h.marker.target,Target::Body(b)if b.cell().row==t.row()&&Some(b.cell().column.as_str())==t.column()));let h=hits.next().expect("exact drawn cell").clone();assert!(hits.next().is_none());h};
    let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;let pos=center(find(&rt,&p).rect);arm(&mut rt,&mut ingress,&mut seq,2,pos);arm(&mut rt,&mut ingress,&mut seq,3,pos);assert!(release(&mut rt,&mut ingress,&mut seq));
    let publish=|receipt:BodyReceipt,next:&BodyProjection,prior:PairStamp|{status(&h,Q::Claim(receipt.clone()));status(&h,Q::Begin(receipt.clone()));status(&h,Q::Mark(receipt.clone(),Effect::Committed));status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:receipt.clone(),header:head.clone(),profile:next.clone(),body:body(prior.body)}));let actual:PairStamp=serde_json::from_value(read(&h)["actual"].clone()).unwrap();assert!(actual.body.successor(prior.body));assert_eq!(read(&h)["body_action_profile"],serde_json::to_value(next).unwrap());status(&h,Q::Adopt(receipt.clone(),actual));status(&h,Q::Finish(receipt.clone()));status(&h,Q::Ack(tx(&h,&receipt)));actual};
    let event=|index:usize|ev.0.lock().unwrap()[index].clone();let press=event(0);assert_eq!(press.action,BodyAction::Press{target:p.clone(),cell:p.clone()});profile.copy_source=Some(BodyCopySource{target:p.clone(),epoch:1});pair=publish(press,&profile,pair);for _ in 0..3{f+=1;raster(&mut rt,f);}let p_key=find(&rt,&p).marker.key;assert_eq!(rt.presented_focus_key(),Some(p_key.as_str()));
    let mut expected=1;let mut selected=p.clone();
    // Orphan native Up, no owner receipt. Each complete named physical key
    // then spends exactly once; focus moves only after actual paired ACK.
    assert_eq!(copy_packet(&mut rt,&mut ingress,&mut seq,8,0,0,"ArrowRight"),Some(false));assert_eq!(ev.0.lock().unwrap().len(),expected);
    for (text,direction,next) in [("ArrowRight",BodyDirection::Right,cell("i:1","u:2")),("ArrowDown",BodyDirection::Down,w.clone()),("ArrowLeft",BodyDirection::Left,cell("i:2","u:1")),("ArrowUp",BodyDirection::Up,p.clone()),("ArrowRight",BodyDirection::Right,cell("i:1","u:2")),("ArrowDown",BodyDirection::Down,w.clone())]{
        assert_eq!(copy_packet(&mut rt,&mut ingress,&mut seq,7,0,0,text),Some(false));assert_eq!(ev.0.lock().unwrap().len(),expected);
        assert_eq!(copy_packet(&mut rt,&mut ingress,&mut seq,8,0,0,text),Some(false));let receipt=event(expected);expected+=1;assert_eq!(receipt.action,BodyAction::Navigate{from:selected.clone(),target:next.clone(),direction});
        profile.selection=Some(BodySelection{target:next.clone(),presented:true});profile.selection_epoch+=1;pair=publish(receipt,&profile,pair);for _ in 0..3{f+=1;raster(&mut rt,f);}let next_key=find(&rt,&next).marker.key;assert_eq!(rt.presented_focus_key(),Some(next_key.as_str()));assert_eq!(profile.copy_source.as_ref().unwrap().target,p);selected=next;
    }
    assert_eq!(selected,w);assert_ne!(selected,p);assert_eq!(copy_packet(&mut rt,&mut ingress,&mut seq,7,0,2,"c"),Some(false));assert_eq!(copy_packet(&mut rt,&mut ingress,&mut seq,8,0,2,"c"),Some(false));let r=event(expected);expected+=1;
    assert_eq!(r.action,BodyAction::Invoke{command:"copy".into(),target:w,gesture:BodyGesture::CopyChord,anchor:BodyAnchor::FocusedCell,pressed_cell:None});assert_eq!(read(&h)["body_action_profile"]["copy_source"]["target"],serde_json::to_value(&p).unwrap());
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));assert!(matches!(h.d1_exchange_for_test(Q::Complete(CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:r.clone(),effect:BodyCurrentEffect::Committed,header:head.clone(),body_action_profile:profile,body:body(pair.body)})).unwrap(),R::Current(_)));status(&h,Q::Ack(tx(&h,&r)));assert_eq!(ev.0.lock().unwrap().len(),expected);raw_passive(&h,pair);h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
}


#[derive(Default)]struct WidthEvents(Mutex<Vec<Receipt>>);
extern "C" fn width_callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{if CStr::from_ptr(node).to_bytes()==b"Grid"&&CStr::from_ptr(kind).to_bytes()==b"table_header_offer"{
        if let Ok(r)=serde_json::from_slice::<Receipt>(CStr::from_ptr(payload).to_bytes()){
            if r.valid(){(&*(ctx as *const WidthEvents)).0.lock().unwrap().push(r);}
        }
    }}
}
fn width_arm(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,kind:u32,p:[f32;2]){width_arm_flags(rt,ing,seq,kind,p,if kind==3{1}else{0})}
fn width_arm_flags(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,kind:u32,p:[f32;2],flags:u32){
    *seq+=1;let mut e=packet(kind,1,*seq,p,flags);e.attachment_generation=u32::try_from(rt.state.owner_cell_ui.native_scope().unwrap().attachment).unwrap();
    let (tag,kept)=ing.packet(rt,&e).unwrap();assert!(!kept);let scale=rt.core().env.scale;
    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&e,"",scale,tag),Route::Handled));
}
fn width_release(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64)->bool{
    *seq+=1;let mut e=packet(5,2,*seq,[0.,0.],0);e.attachment_generation=u32::try_from(rt.state.owner_cell_ui.native_scope().unwrap().attachment).unwrap();
    let (tag,kept)=ing.packet(rt,&e).unwrap();if !kept{let scale=rt.core().env.scale;let _=crate::gui::data_nav::owner_cell::input(rt,&e,"",scale,tag);}kept
}
thread_local!{static WIDTH_COVER:std::cell::Cell<Option<[f32;4]>>=const{std::cell::Cell::new(None)};}
fn width_cover(rect:Option<[f32;4]>){WIDTH_COVER.with(|c|c.set(rect));}
fn width_cover_view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    let view=crate::gui::view::view(s,cx);
    if let Some([x,y,w,h])=WIDTH_COVER.with(|c|c.get()){
        view.child(el().key("foreign-resize-cover").absolute(x,y).size(w,h).raise().fill(Color::srgb(0xAA5522)).inert().a11y_hidden())
    }else{view}
}
// Real retained Drawn witness; never report an idle/layout-only frame as
// actual owner presentation. The ordinary raster fixture checks guide pixels.
fn width_observed_frame(rt:&mut Runtime<WindowState>,frame:&mut u64)->bool{
    let before=rt.core().semantic_view().drawn_gen();let instances=rt.core().instances_digest_key();
    rt.frame(1./60.);
    let drew=rt.core().last_frame_paint_passes()>0&&rt.core().semantic_view().drawn_gen()>before&&rt.core().instances_digest_key().1>instances.1;
    if drew{*frame+=1;assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt));after_drawn(rt,*frame);}
    drew
}
#[test]fn integrated_width_real_retained_grip_and_owner_programmatic_no_drawn(){
    use crate::owner_header::{ColumnResize,WidthDip,ReceiptOrigin,ViewResult};
    use crate::owner_header_wire::PairRequest;
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for (scale,empty) in [(1.,true),(1.5,false),(2.,false)]{
        let mut ev=WidthEvents::default();let h=RuneHost::start(Some(width_callback),(&mut ev as *mut WidthEvents).cast()).unwrap();
        let size=(480.,320.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let width_columns=||{
            let mut c=columns();
            if !empty{for i in 2..=6{c.push(Column{key:format!("u:{i}"),label:format!("Column {i}"),width:120.,editable:false});}}
            c
        };
        let mut raw_rows=if empty{vec![]}else{rows()};
        if !empty{for r in &mut raw_rows{for i in 2..=6{r.cells.push(format!("Value {i}"));}}}
        let initial_rows=raw_rows.clone();let initial_columns=width_columns();
        let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:initial_columns,rows:initial_rows,selection:Selection::Clear,sort:None}})).unwrap();
        h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
        let mut gui=h.open_embedded_gui().unwrap();let mut c=gui.client();let mut native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
        c.owner_cell_native_scope(native).unwrap();let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
        h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();let mut scope:Scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
        let w=|x|WidthDip::new(x).unwrap();let mut head=header();head.columns[0].resize=Some(ColumnResize{min_width_dip:w(100.),max_width_dip:w(220.),pixel_ppi:(scale==1.5).then_some(144)});head.source_total=raw_rows.len()as u64;
        if !empty{for c in width_columns().into_iter().skip(1){
            let mut h=head.columns[0].clone();h.key=c.key.clone();h.caption=c.label;h.width_dip=c.width;
            head.visible_order.push(c.key);head.columns.push(h);
        }}
        let patch=|stamp:BodyStamp,width:f32|{
            if empty{CellPatch::ReplaceData{expected:stamp.version,source_epoch:stamp.source_epoch,snapshot:CellSnapshot{columns:vec![Column{key:"u:1".into(),label:"Item".into(),width,editable:false}],rows:vec![],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}}
            else{let mut p=body(stamp);if let CellPatch::ReplaceData{snapshot,..}=&mut p{
                snapshot.columns=width_columns();snapshot.columns[0].width=width;snapshot.rows=raw_rows.clone();
            }p}
        };
        if empty{h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:head.clone(),body:patch(expected,180.)})).unwrap();}
        else{status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:head.clone(),profile:profile(false),body:patch(expected,180.)}));}
        let pending=read(&h);let mut pair:PairStamp=serde_json::from_value(pending["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(pending["publication"]["identity"].clone()).unwrap())).unwrap();
        let a=|width|Action::SetColumnWidth{column:"u:1".into(),width_dip:w(width)};
        let publish=|receipt:&Receipt,head:&Header,width:f32|{
            h.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();h.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
            h.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
            if empty{h.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:head.clone(),body:patch(receipt.expected.body,width)})).unwrap();}
            else{status(&h,Q::Pair(D1PairRequest::PublishHeader{receipt:receipt.clone(),header:head.clone(),profile:profile(false),body:patch(receipt.expected.body,width)}));}
            let next:PairStamp=serde_json::from_value(read(&h)["actual"].clone()).unwrap();assert!(next.body.successor(receipt.expected.body));
            h.owner_header_exchange(Request::Adopted(receipt.clone(),next)).unwrap();h.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            h.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();next
        };
        // Actual owner-thread typed status-only route, before any Drawn and
        // with actual passive lease. No callback, exactly one paired write.
        native.interactive=false;native.focus_epoch+=1;c.owner_cell_native_scope(native).unwrap();
        assert_eq!(read(&h)["enabled"],false);assert!(h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,a(180.))).is_err());
        h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,a(160.))).unwrap();
        let ext:Receipt=serde_json::from_value(read(&h)["transaction"]["receipt"].clone()).unwrap();assert_eq!(ext.origin,Some(ReceiptOrigin::ProgrammaticWidth));assert!(ev.0.lock().unwrap().is_empty());
        head.columns[0].width_dip=160.;head.stamp.columns+=1;pair=publish(&ext,&head,160.);assert!(ev.0.lock().unwrap().is_empty());
        native.interactive=true;native.focus_epoch+=1;c.owner_cell_native_scope(native).unwrap();
        let mut state=WindowState::with_theme(c.clone(),c.snapshot(None).unwrap().unwrap(),None,crate::theme::WindowTheme::preview(scale!=1.),false);state.owner_cell_ui.native(Some(native));
        width_cover(None);
        let mut app=rune::AppSpec::without_init("Neutral column resize",size,width_cover_view);
        app.poll=Some(crate::gui::poll);let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(scale!=1.,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let mut f=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        let grip=|rt:&Runtime<WindowState>|rt.state.owner_cell_ui.chooser_native.hits.values().find(|e|matches!(&e.marker.target,Target::ResizeGrip{column} if column=="u:1")).unwrap().clone();
        let grip_hit=grip(&rt);let pos=center(grip_hit.rect);let sort=rt.state.owner_cell_ui.chooser_native.hits.values()
            .find(|e|matches!(&e.marker.target,Target::Action(Action::SetSort{sort}) if sort.iter().any(|s|s.key=="u:1"))).unwrap();
        assert!(sort.rect[0]+sort.rect[2]<=grip_hit.rect[0]);assert!(current(&rt,&grip_hit.marker,pos).is_some());
        let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);let mut seq=0;
        // Same width, capture gone mid-motion, and second Down: no receipt.
        width_arm(&mut rt,&mut ingress,&mut seq,2,pos);assert!(h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,a(170.))).is_err());
        width_arm(&mut rt,&mut ingress,&mut seq,3,pos);assert!(!width_release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        let pos=center(grip(&rt).rect);width_arm(&mut rt,&mut ingress,&mut seq,2,pos);width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]+30.,pos[1]],0);
        width_arm(&mut rt,&mut ingress,&mut seq,3,[pos[0]+30.,pos[1]]);assert!(!width_release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        let pos=center(grip(&rt).rect);width_arm(&mut rt,&mut ingress,&mut seq,2,pos);width_arm_flags(&mut rt,&mut ingress,&mut seq,2,pos,3);
        width_arm(&mut rt,&mut ingress,&mut seq,3,pos);assert!(!width_release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        // Legacy V1 is cancellation only. It cannot certify positive
        // capture release or authorize a replacement same-attachment Down.
        let pos=center(grip(&rt).rect);width_arm(&mut rt,&mut ingress,&mut seq,2,pos);
        let mut legacy=packet(5,2,0,[0.,0.],0).input;legacy.size=size_of::<crate::RuneEmbedInputV1>()as u32;
        assert!(crate::gui::data_nav::owner_cell::untrusted(&mut rt,&legacy,""));
        assert!(rt.state.owner_cell_ui.chooser_native.resize_tail.is_some_and(|t|!t.released));
        width_arm(&mut rt,&mut ingress,&mut seq,2,pos);assert!(rt.state.owner_cell_ui.chooser_native.resize.is_none());
        width_arm(&mut rt,&mut ingress,&mut seq,3,pos);assert!(!width_release(&mut rt,&mut ingress,&mut seq));assert!(ev.0.lock().unwrap().is_empty());
        f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        if empty{
            // An old captured drag loses focus/lease with no Up or cancel
            // packet. Real worker scope moves, then exact old root retires.
            let p=center(grip(&rt).rect);width_arm(&mut rt,&mut ingress,&mut seq,2,p);
            native.interactive=false;native.focus_epoch+=1;c.owner_cell_native_scope(native).unwrap();rt.state.owner_cell_ui.native(Some(native));
            cancel_stale_resize(&mut rt,false);assert!(rt.state.owner_cell_ui.chooser_native.resize_tail.is_some());
            assert!(ev.0.lock().unwrap().is_empty());h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();c.owner_cell_native_detach(1,2).unwrap();
            // Actual embedded endpoint is closed before a fresh raw Enable,
            // as the existing public window_active guard requires. Keep only
            // this headless Runtime local negative tail for the regression.
            drop(gui);
            let mut next:crate::UiNode=serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,"children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
            next.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.try_replace_tree(next)?;Ok(())}).unwrap();
            native.attachment=3;native.geometry_epoch=1;native.focus_epoch=1;native.interactive=true;
            let v=h.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:vec![Column{key:"u:1".into(),label:"Item".into(),width:160.,editable:false}],rows:vec![],selection:Selection::Clear,sort:None}})).unwrap();
            h.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:8,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
            gui=h.open_embedded_gui().unwrap();c=gui.client();c.owner_cell_native_scope(native).unwrap();rt.state.client=c.clone();
            let (raw,_)=h.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
            h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();scope=serde_json::from_value(read(&h)["scope"].clone()).unwrap();
            h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:head.clone(),body:patch(expected,160.)})).unwrap();let get=read(&h);pair=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
            rt.state.owner_cell_ui.native(Some(native));f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
            let t=rt.state.owner_cell_ui.chooser_native.resize_tail.unwrap();assert_eq!(t.attachment,2);assert_eq!(scope.attachment,3);
            ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,3);seq=0;
        }
        // An actual foreign cover on the held grip still cancels. Removing
        // it cannot revive the old capture or authorize the old Up.
        let blocked=grip(&rt);let p=center(blocked.rect);width_arm(&mut rt,&mut ingress,&mut seq,2,p);
        width_cover(Some(blocked.rect));rt.invalidate();f+=1;raster(&mut rt,f);
        assert!(rt.presented("foreign-resize-cover").is_some());assert!(rt.state.owner_cell_ui.chooser_native.resize.is_none());
        assert!(rt.state.owner_cell_ui.chooser_native.resize_tail.is_some());
        width_cover(None);rt.invalidate();f+=1;raster(&mut rt,f);
        width_arm(&mut rt,&mut ingress,&mut seq,3,[p[0]+30.,p[1]]);assert!(!width_release(&mut rt,&mut ingress,&mut seq));
        assert!(ev.0.lock().unwrap().is_empty());assert_eq!(read(&h)["header"]["columns"][0]["width_dip"],160.);
        f+=1;raster(&mut rt,f);f+=1;raster(&mut rt,f);
        // 144 DPI owner pixel lattice: a raw 201 DIP width is a half pixel.
        // Preview/receipt are 302px canonical DIP BEFORE the one source Apply.
        let delta=if scale==1.5{41.}else{90.};let target=if scale==1.5{(302_f64*96./144.)as f32}else{220.};
        let grip_before=grip(&rt);let pos=center(grip_before.rect);
        let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
        let guide_key=format!("{root}-resize-guide");let viewport_key=format!("{root}-viewport");
        let root_rect=rt.presented(&root).unwrap().0;let viewport=rt.presented(&viewport_key).unwrap().0;
        let status=rt.presented(&format!("{root}-filter-status")).unwrap().0;
        let offset=rt.scroll_offset_f64(&viewport_key);
        // Genuine retained hover starts before actual native Down. Captured
        // input bypasses stock press/move, hence its tooltip must not wake.
        rt.window_pointer_move(pos[0],pos[1]);f+=1;let before=raster(&mut rt,f);
        width_arm(&mut rt,&mut ingress,&mut seq,2,pos);
        // Shrinking moves the guide across the committed header and real D1
        // rows. A decorative line must not retire the original native grip.
        width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]-36.,pos[1]],1);
        f+=1;let live=raster(&mut rt,f);
        let drag=rt.state.owner_cell_ui.chooser_native.resize.as_ref().expect("guide preserves current capture");
        let guide=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(guide_key.as_str())).expect("actual viewport guide");
        let edge=grip_before.rect[0]+grip_before.rect[2]+2.+drag.width.get()-160.;
        assert!(guide.inert&&!guide.focusable&&guide.raised);
        assert!((center(guide.rect)[0]-edge).abs()<=1./scale,"guide follows measured grip and canonical target");
        assert_eq!(guide.rect[1],viewport[1]);assert_eq!(guide.rect[1],status[1]+status[3]);
        assert_eq!(guide.rect[3],viewport[3]);assert!(guide.rect[0]>=root_rect[0]&&guide.rect[2]>0.);
        let sample=center(guide.rect);assert_ne!(pixel(&before,&rt,sample),pixel(&live,&rt,sample),"guide must actually paint inside the viewport");
        assert_eq!(grip(&rt),grip_before);assert_eq!(rt.scroll_offset_f64(&viewport_key),offset);
        assert!(rt.element_at_with(sample[0],pos[1],Pick::new().interactive(true)).is_some_and(|e|e.key()!=Some(guide_key.as_str())));
        assert_eq!(read(&h)["header"]["columns"][0]["width_dip"],160.);assert!(ev.0.lock().unwrap().is_empty());
        if !empty{
            // The exact same canonical width and already drawn uncovered
            // guide need no next paint. All native sequences are still spent.
            for i in 0..4{
                let subpixel=if scale==1.5&&i%2==1{0.05}else{0.};
                width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]-36.+subpixel,pos[1]],1);
                assert!(!width_observed_frame(&mut rt,&mut f),"same exact drawn guide must not repaint");
                assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());assert_eq!(rt.presented(&guide_key).unwrap().0,guide.rect);
                assert!(rt.core().help_tooltip().is_none());assert!(ev.0.lock().unwrap().is_empty());
            }
            // A real foreign cover distal to the grip is not a valid
            // no-op visual proof. Force repaint, but do not retire the
            // independently current exclusive grip or mint an owner action.
            let gr=rt.presented(&guide_key).unwrap().0;
            width_cover(Some([gr[0]-3.,gr[1]+gr[3]*0.65,8.,10.]));rt.invalidate();f+=1;raster(&mut rt,f);
            {let elems=rt.elements();let guide=elems.iter().find(|e|!e.exiting&&e.key.as_deref()==Some(guide_key.as_str())).unwrap();
             assert!(!strict_band_uncovered(&rt,guide,guide.rect,&elems,&band_paint_positions(&rt)),"actual distal guide occlusion");}
            assert_eq!(grip(&rt),grip_before);assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());
            width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]-36.,pos[1]],1);
            assert!(width_observed_frame(&mut rt,&mut f),"covered same width must request another actual paint");
            assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());assert!(ev.0.lock().unwrap().is_empty());
            width_cover(None);rt.invalidate();f+=1;raster(&mut rt,f);
            width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]-36.,pos[1]],1);
            assert!(!width_observed_frame(&mut rt,&mut f),"restored exact uncovered guide must again avoid repaint");
            assert_eq!(grip(&rt),grip_before);assert_eq!(rt.scroll_offset_f64(&viewport_key),offset);
            assert!(ev.0.lock().unwrap().is_empty());assert_eq!(read(&h)["header"]["columns"][0]["width_dip"],160.);
        }
        // A real adjacent sort band disappears behind a foreign cover; the
        // original grip is still exact and the worker capture remains busy.
        let adjacent=rt.state.owner_cell_ui.chooser_native.hits.values()
            .find(|e|matches!(&e.marker.target,Target::Action(Action::SetSort{sort}) if sort.iter().any(|s|s.key=="u:1"))).unwrap().clone();
        let old_roster_epoch=rt.state.owner_cell_ui.chooser_native.geometry;
        width_cover(Some(adjacent.rect));rt.invalidate();f+=1;raster(&mut rt,f);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&adjacent.marker.key));
        assert!(rt.state.owner_cell_ui.chooser_native.geometry>old_roster_epoch);
        assert_eq!(grip(&rt),grip_before);assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());
        assert!(h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,a(170.))).is_err());
        width_cover(None);rt.invalidate();f+=1;raster(&mut rt,f);
        assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&adjacent.marker.key));
        // Several actual drawn frames extend beyond the help wake delay.
        // No stale hover tooltip or unrelated hit change steals the drag.
        for i in 1..=8{
            width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]+i as f32*delta/9.,pos[1]],1);
            rt.frame(0.2);f+=1;raster(&mut rt,f);
            assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());
            assert!(rt.core().help_tooltip().is_none(),"resize grip must not wake a stock tooltip during native capture");
            assert_eq!(rt.scroll_offset_f64(&viewport_key),offset);assert!(ev.0.lock().unwrap().is_empty());
        }
        width_arm_flags(&mut rt,&mut ingress,&mut seq,1,[pos[0]+delta,pos[1]],1);
        assert_eq!(rt.state.owner_cell_ui.chooser_native.resize.as_ref().unwrap().width.get().to_bits(),target.to_bits());
        assert_eq!(read(&h)["header"]["columns"][0]["width_dip"],160.);assert!(ev.0.lock().unwrap().is_empty());
        f+=1;raster(&mut rt,f);assert!(rt.state.owner_cell_ui.chooser_native.resize.is_some());
        // Captured Up is outside the old grip: exact original grip remains
        // selectable, actual capture survives, no retarget to adjacent body.
        width_arm(&mut rt,&mut ingress,&mut seq,3,[pos[0]+delta,pos[1]]);assert!(width_release(&mut rt,&mut ingress,&mut seq));
        let receipt={let e=ev.0.lock().unwrap();assert_eq!(e.len(),1);e[0].clone()};assert_eq!(receipt.action,a(f64::from(target)));assert_eq!(receipt.expected,pair);assert!(receipt.origin.is_none());
        head.columns[0].width_dip=target;head.stamp.columns+=1;let final_pair=publish(&receipt,&head,target);
        f+=1;raster(&mut rt,f);assert!(rt.presented(&guide_key).is_none(),"guide clears on committed release");
        let get=read(&h);assert_eq!(serde_json::from_value::<f32>(get["header"]["columns"][0]["width_dip"].clone()).unwrap().to_bits(),target.to_bits());assert_eq!(serde_json::from_value::<f32>(get["body_value"]["snapshot"]["columns"][0]["width"].clone()).unwrap().to_bits(),target.to_bits());
        assert_eq!(get["body_value"]["snapshot"]["rows"].as_array().unwrap().len(),raw_rows.len());assert_eq!(ev.0.lock().unwrap().len(),1);
        if !empty{assert_eq!(get["body_action_profile"],serde_json::to_value(profile(false)).unwrap());}
        h.owner_header_exchange(Request::RetireAt(scope,final_pair)).unwrap();c.owner_cell_native_detach(native.session,native.attachment).unwrap();
    }
}
