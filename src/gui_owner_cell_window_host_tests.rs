// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual existing bridge renderer + actor queue, headless only. The internal
//! trusted native scope is a neutral fixture, not physical OS input or a
//! public/Delphi source provider. Real Rune layout/scroll/markers are required.
use super::*;
use crate::{RuneHost,gui::{poll,view as gui_view},data_nav::{owner,Column,Row},owner_cell::{Capabilities,Cell},owner_cell_window::{Anchor,Order,OrderStamp,Range,extent::Extents},owner_cell_wire::Patch};
fn source_order()->Order{Order{stamp:OrderStamp{source_epoch:1,order_epoch:1,content_revision:1,extent_epoch:1},total:1000,capacity:24,extents:Extents::Uniform(20),
    columns:vec![Column{key:"one".into(),label:"Owner data".into(),width:480.,editable:false}],sort:None}}
fn rows(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![format!("same display {}",i%2)]}).collect()}
fn settle(rt:&mut Runtime<WindowState>){for _ in 0..120{rt.frame(1./60.);}}
fn native(epoch:u64)->NativeCellScope{NativeCellScope{session:1,attachment:1,geometry_epoch:epoch,focus_epoch:1,thread:std::thread::current().id(),interactive:false}}
fn sync_scope(rt:&mut Runtime<WindowState>,epoch:u64){let n=native(epoch);rt.state.client.owner_cell_native_scope(n).unwrap();rt.state.owner_cell_ui.native(Some(n));settle(rt);}
fn drawn(rt:&mut Runtime<WindowState>,epoch:u64){
    assert!(!after_drawn(rt),"fixture supplies exact new native geometry epoch after actual layout");
    window_after_drawn(rt,WindowDrawnEpoch{activation:1,input:epoch,frame:epoch});
}
#[test]
fn actual_bridge_sparse_drawn_far_spacer_one_read_atomic_publish_same_scroll_and_stable_absolute_keys(){
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let host=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":240,"h":180,"children":[{"kind":"table","name":"Grid","x":12,"y":12,"w":180,"h":128,"data_nav":{"empty_view":true,"title":"Neutral source"}}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();let order=source_order();let range=Range{start:0,count:12};let columns=order.columns.clone();
    let version=host.change(move |s|{s.replace_tree(tree);s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns,rows:rows(range),selection:owner::Selection::Clear,sort:None}})}).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:version,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    host.change_content(move |s|s.window_stage_install("Grid",order,range,Some(Anchor{cell:Cell{row:"row.500".into(),column:"one".into()},index:500,order_epoch:1}))).unwrap();
    // Source-owned cell mode must still reject standalone access. This
    // fixture uses the existing exact embedded GUI actor endpoint with
    // headless Rune runtime and neutral trusted native scope, never HWND.
    assert!(matches!(host.open_gui(),Err(crate::UNSUPPORTED)));
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();let n=native(1);client.owner_cell_native_scope(n).unwrap();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    let mut spec=rune::AppSpec::without_init("actual bridge source window",(240.,180.),gui_view::view);spec.poll=Some(poll);
    let mut rt=spec.with_state(state).headless_runtime((240.,180.),rune::Env::new(false,1.));
    rt.state.owner_cell_ui.native(Some(n));settle(&mut rt);drawn(&mut rt,1);
    let root=root_key(rt.state.snapshot.stamp,"Grid");let vp=format!("{root}-viewport");
    let near=rt.state.owner_cell_ui.window_geometry["Grid"];
    assert_eq!(near.scroll.max,[300.,19900.]);
    assert!(near.body[1]>=near.scroll.viewport[1]+ROW_H&&near.body[2]<near.scroll.viewport[2]&&near.body[3]<near.scroll.viewport[3]-ROW_H,"actual inside track clip");
    assert!(rt.presented(&table_row_key(&root,"row.0")).is_some());assert!(rt.presented(&table_row_key(&root,"row.500")).is_none());assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
    rt.update(|_,tx|tx.scroll_to_instant_f64(&vp,150.,10000.));settle(&mut rt);sync_scope(&mut rt,2);drawn(&mut rt,2);
    let far=rt.state.owner_cell_ui.window_geometry["Grid"];assert_eq!(far.scroll.offset,[150.,10000.]);assert_eq!(far.scroll.max,near.scroll.max);
    let point=[far.body[0]+far.body[2]*0.5,far.body[1]+far.body[3]*0.5];
    assert!(rt.elements_at_with(point[0],point[1],Pick::new().transparent(true)).iter().all(|e|e.data::<Marker>().is_none()));
    assert!(rt.state.owner_cell_ui.frames.get("Grid").is_none());
    let receipt=rt.state.owner_cell_ui.take_window_receipt("Grid").unwrap();
    assert!(rt.state.owner_cell_ui.take_window_receipt("Grid").is_none());
    window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:2,frame:2});
    assert!(rt.state.owner_cell_ui.window_receipts.is_empty(),"same actor pending status never requeues consumed local slot");
    let range=receipt.range();assert!(range.contains(500)&&range.count<=24);
    let old=rt.state.nav.tables["Grid"].source.owner_cell.as_ref().unwrap().stamp;
    // One exact actor-owned read result, no provider, DB, source cursor or
    // actual business command. Source's off-window anchor stays authoritative.
    let thread=std::thread::current().id();let r=receipt.clone();let id=host.run(move |s|s.window_claim("Grid",&r,thread,Instant::now())).unwrap();
    let r=receipt.clone();let page=host.change_content(move |s|s.window_publish("Grid",id,&r,thread,rows(range),None)).unwrap();
    settle(&mut rt);sync_scope(&mut rt,3);drawn(&mut rt,3);
    let actual=rt.state.owner_cell_ui.window_geometry["Grid"];assert_eq!(actual.scroll.offset,far.scroll.offset);assert_eq!(actual.scroll.max,near.scroll.max);
    let source=&rt.state.nav.tables["Grid"].source;assert_eq!(source.rows.len(),range.count as usize);assert!(source.owner_cell_window.as_ref().is_some_and(|w|w.range==range&&w.version==page));
    let view=source.owner_cell.as_ref().unwrap();assert_eq!(view.stamp.data_epoch,old.data_epoch+1);assert_eq!(view.active,Some(Cell{row:"row.500".into(),column:"one".into()}));
    assert!(rt.presented(&table_cell_key(&root,CellCoord::new(500,0))).is_some());assert!(rt.presented(&table_row_key(&root,"row.0")).is_none());
    let absolute=((far.scroll.offset[1]+f64::from(point[1])-f64::from(far.scroll.viewport[1])-f64::from(ROW_H))/20.).floor() as u64;
    let expected=Cell{row:format!("row.{absolute}"),column:"one".into()};
    assert!(range.contains(absolute));assert!(rt.elements_at_with(point[0],point[1],Pick::new().transparent(true)).iter().any(|e|e.data::<Marker>().is_some_and(|m|m.cell==expected&&m.stamp==view.stamp)));
    assert!(rt.state.owner_cell_ui.window_receipts.is_empty());assert!(rt.state.owner_cell_ui.frames.get("Grid").is_none());
    let r=receipt.clone();assert_eq!(host.run(move |s|s.window_finish("Grid",id,&r,thread)),Err(crate::STALE));
}

#[test]
fn actual_clipped_trailing_blank_padding_never_requests_rows_then_real_partial_column_does(){
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let host=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":240,"h":180,"children":[{"kind":"table","name":"Grid","x":-100,"y":12,"w":180,"h":128,"data_nav":{"empty_view":true}}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();let mut order=source_order();order.columns[0].width=80.;let range=Range{start:0,count:12};let columns=order.columns.clone();
    let version=host.change(move |s|{s.replace_tree(tree);s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns,rows:rows(range),selection:owner::Selection::Clear,sort:None}})}).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:version,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    host.change_content(move |s|s.window_stage_install("Grid",order,range,None)).unwrap();
    // Source-owned cell mode must still reject standalone access. This
    // fixture uses the existing exact embedded GUI actor endpoint with
    // headless Rune runtime and neutral trusted native scope, never HWND.
    assert!(matches!(host.open_gui(),Err(crate::UNSUPPORTED)));
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();let n=native(1);client.owner_cell_native_scope(n).unwrap();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    let mut spec=rune::AppSpec::without_init("actual clipped neutral source",(240.,180.),gui_view::view);spec.poll=Some(poll);
    let mut rt=spec.with_state(state).headless_runtime((240.,180.),rune::Env::new(false,1.));rt.state.owner_cell_ui.native(Some(n));settle(&mut rt);drawn(&mut rt,1);
    let root=root_key(rt.state.snapshot.stamp,"Grid");let vp=format!("{root}-viewport");
    rt.update(|_,tx|tx.scroll_to_instant_f64(&vp,0.,10000.));settle(&mut rt);sync_scope(&mut rt,2);drawn(&mut rt,2);
    let blank=rt.state.owner_cell_ui.window_geometry["Grid"];
    assert!(blank.body[2]>0.&&blank.scroll.offset[1]==10000.&&blank.scroll.max[0]==0.);
    assert!(blank.scroll.offset[0]+f64::from(blank.body[0])-f64::from(blank.scroll.viewport[0])>=80.,"actual clip entirely trailing source padding");
    assert!(rt.state.owner_cell_ui.window_receipts.is_empty(),"no read from visible padding only");
    host.change(|s|{s.node("Grid",false)?.x=-40.;Ok(())}).unwrap();settle(&mut rt);
    rt.update(|_,tx|tx.scroll_to_instant_f64(&vp,0.,10000.));settle(&mut rt);sync_scope(&mut rt,3);drawn(&mut rt,3);
    let visible=rt.state.owner_cell_ui.window_geometry["Grid"];
    let x=visible.scroll.offset[0]+f64::from(visible.body[0])-f64::from(visible.scroll.viewport[0]);
    assert!(x>0.&&x<80.&&x+f64::from(visible.body[2])>80.,"actual partial source column and trailing padding");
    let receipt=rt.state.owner_cell_ui.take_window_receipt("Grid").unwrap();assert!(receipt.range().contains(500),"real partial source column requests exact far rows");
    // Actual FIFO rejects a stale geometry sync, followed by the same exact
    // attachment revoke used by Session quarantine. This tests the worker
    // effect and local denial, not a fabricated OS/Session failure.
    assert_eq!(client.owner_cell_native_scope(native(2)),Err(crate::STALE));
    let n=native(3);client.owner_window_visibility_retire(crate::owner_cell_window::Binding{session:n.session,attachment:n.attachment,thread:n.thread}).unwrap();
    rt.state.owner_cell_ui.retire();let r=receipt.clone();let thread=n.thread;
    assert_eq!(host.run(move |s|s.window_claim("Grid",&r,thread,Instant::now())),Err(crate::STALE));
    window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:3,frame:3});
    assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
}


// Real retained bridge footer + common worker. Native V2 records are neutral
// internal fixtures; no OS, ABI, actual source provider or source business.
#[test]
fn actual_bridge_intrinsic_ordinal_footer_uses_full_rows_and_one_exact_owner_read(){
    use crate::owner_cell_window::ordinal::{IntrinsicFamily,IntrinsicStyle,IntrinsicLayout,OrdinalMove};
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    fn data(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![
        if i<2{"duplicate".into()}else{format!("row {i}")},
        if i<2{"same source text".into()}else if i==2{"alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau".into()}else{format!("value {i}")},
    ]}).collect()}
    let host=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":280,"h":240,"children":[{"kind":"table","name":"Grid","x":12,"y":12,"w":240,"h":204,"data_nav":{"empty_view":true,"title":"Neutral source"}}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let mut order=source_order();order.total=513;order.capacity=16;
    order.columns=vec![Column{key:"name".into(),label:"Name".into(),width:80.,editable:false},Column{key:"detail".into(),label:"Detail".into(),width:160.,editable:false}];
    let style=|wrap|IntrinsicStyle{size:13.,bold:false,italic:false,wrap,family:IntrinsicFamily::RuneSans};
    order.extents=Extents::IntrinsicOrdinal(Arc::new(IntrinsicLayout{layout_epoch:1,columns:vec![style(false),style(true)]}));
    assert_eq!(order.extent(),Err(crate::UNSUPPORTED));assert_eq!(order.prefix(500),None);
    let range=Range{start:0,count:16};let columns=order.columns.clone();
    let anchor=Anchor{cell:Cell{row:"row.500".into(),column:"detail".into()},index:500,order_epoch:1};let expected_anchor=anchor.clone();
    let version=host.change(move|s|{s.replace_tree(tree);s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns,rows:data(range),selection:owner::Selection::Clear,sort:None}})}).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:version,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    host.change_content(move|s|s.window_stage_install("Grid",order,range,Some(anchor))).unwrap();
    assert!(matches!(host.open_gui(),Err(crate::UNSUPPORTED)));
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();let n=NativeCellScope{interactive:true,..native(1)};client.owner_cell_native_scope(n).unwrap();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    static FOOTER_COVER:std::sync::Mutex<Option<[f32;4]>>=std::sync::Mutex::new(None);
    fn scene(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
        let scene=gui_view::view(s,cx);
        if let Some(r)=*FOOTER_COVER.lock().unwrap(){scene.child(el().key("neutral-footer-only-cover").absolute(r[0],r[1]).size(r[2],r[3]).fill(Color::srgb(0xaabbcc)))}else{scene}
    }
    let mut spec=rune::AppSpec::without_init("actual intrinsic owner window",(280.,240.),scene);spec.poll=Some(poll);
    let mut rt=spec.with_state(state).headless_runtime((280.,240.),rune::Env::new(false,1.));
    rune::render::cpu_boot::attach_text(&mut rt.text.atlas);rt.state.owner_cell_ui.native(Some(n));settle(&mut rt);
    assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:1,frame:1}));
    let root=root_key(rt.state.snapshot.stamp,"Grid");
    assert!(rt.state.owner_cell_ui.ordinal_geometry.contains_key("Grid"),"actual local row proof under real header and footer");
    assert!(rt.state.owner_cell_ui.window_geometry.is_empty());assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
    let first=rt.state.owner_cell_ui.ordinal_geometry["Grid"].clone();assert_eq!(first.position.top,0);assert!(first.fully>0&&first.partial==1,"actual partial last row and complete preceding rows");
    assert_eq!(first.rows[0].key,"row.0");assert_eq!(rt.state.nav.tables["Grid"].source.rows[0].cells,rt.state.nav.tables["Grid"].source.rows[1].cells);
    assert!(rt.presented(&format!("{root}-viewport")).is_none(),"no global pixel viewport in ordinal mode");
    let mut epoch=1u64;let mut frame=1u64;let mut seq=1u64;
    for (action,reject_footer_cover) in [(OrdinalMove::NextPage,true),(OrdinalMove::NextPage,false),(OrdinalMove::PreviousRecord,false),(OrdinalMove::NextRecord,false),(OrdinalMove::PreviousPage,false)]{
        let prior=rt.state.owner_cell_ui.ordinal_geometry["Grid"].clone();let dest=action.destination(&prior).unwrap();
        assert_ne!(dest.top,prior.position.top);let requested=dest.requested().unwrap();
        let key=ordinal_control_key(&root,action);let r=rt.presented(&key).unwrap().0;let point=[r[0]+r[2]*0.5,r[1]+r[3]*0.5];
        assert_eq!(ordinal_control_at(&rt,point).unwrap().marker.action,action);
        seq+=1;let down_tag=seq;let event=|kind,tag,flags|crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:std::mem::size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code:0,x:point[0],y:point[1],dx:0.,dy:0.,text:std::ptr::null(),text_len:0,reserved:0},attachment_generation:1,origin:1,native_sequence:tag,native_time_ms:tag,pointer_id:1,button:1,flags};
        // Exactly the existing worker discrete-boundary call before a local
        // synthetic native record. No fabricated provider, HWND or stock click.
        client.owner_cell_native_boundary(1,1,None).unwrap();rt.state.owner_cell_ui.clear_window_receipts();
        assert!(matches!(input(&mut rt,&event(2,down_tag,0),"",1.,down_tag),Route::Handled));assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
        seq+=1;assert!(matches!(input(&mut rt,&event(3,seq,1),"",1.,seq),Route::Handled));assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
        if reject_footer_cover{
            // A later genuine retained foreign paint overlaps only the
            // exact released footer control; body geometry is unchanged.
            *FOOTER_COVER.lock().unwrap()=Some(r);rt.invalidate();settle(&mut rt);
            assert!(rt.presented("neutral-footer-only-cover").is_some());
            assert!(rt.elements_at_with(point[0],point[1],Pick::new().transparent(true)).first().is_some_and(|e|e.key()==Some("neutral-footer-only-cover")));
            frame+=1;assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));
            assert!(rt.state.owner_cell_ui.ordinal_geometry["Grid"].same_geometry(&prior));
            assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
            *FOOTER_COVER.lock().unwrap()=None;rt.invalidate();settle(&mut rt);frame+=1;
            assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));
            assert!(rt.state.owner_cell_ui.window_receipts.is_empty(),"old release never becomes live after cover vanishes");
            continue
        }
        settle(&mut rt);frame+=1;assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));
        let receipt=rt.state.owner_cell_ui.take_window_receipt("Grid").unwrap();assert_eq!(receipt.range(),requested);
        assert!(rt.state.owner_cell_ui.take_window_receipt("Grid").is_none());
        assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));assert!(rt.state.owner_cell_ui.window_receipts.is_empty());
        let thread=n.thread;let r=receipt.clone();let id=host.run(move|s|s.window_claim("Grid",&r,thread,Instant::now())).unwrap();
        let r=receipt.clone();let page=host.change_content(move|s|s.window_publish("Grid",id,&r,thread,data(requested),None)).unwrap();
        settle(&mut rt);epoch+=1;let native=NativeCellScope{geometry_epoch:epoch,..n};client.owner_cell_native_scope(native).unwrap();rt.state.owner_cell_ui.native(Some(native));settle(&mut rt);
        frame+=1;assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));
        let current=rt.state.owner_cell_ui.ordinal_geometry["Grid"].clone();assert_eq!(current.position,dest);assert_eq!(current.rows[0].key,format!("row.{}",dest.top));
        let source=&rt.state.nav.tables["Grid"].source;let window=source.owner_cell_window.as_ref().unwrap();assert_eq!(window.range,requested);assert_eq!(window.version,page);assert_eq!(window.anchor.as_ref(),Some(&expected_anchor));
        assert_eq!(source.owner_cell.as_ref().unwrap().active,None);assert!(rt.state.owner_cell_ui.window_receipts.is_empty());assert!(rt.state.owner_cell_ui.frames.get("Grid").is_none());
        let r=receipt.clone();assert_eq!(host.run(move|s|s.window_finish("Grid",id,&r,thread)),Err(crate::STALE));
    }
    assert!(rt.state.owner_cell_ui.ordinal_geometry["Grid"].position.top<first.fully as u64,"previous page changes top by current fully visible count, not the old page size");
}

#[test]
fn actual_external_ordinal_drawn_event_raw_claim_publish_and_exact_retired_finish(){
    use crate::owner_cell_window::ordinal::{IntrinsicFamily,IntrinsicStyle,IntrinsicLayout,OrdinalMove};
    use std::sync::{Mutex,atomic::{AtomicPtr,AtomicI32,Ordering}};
    use std::ffi::{CStr,c_char,c_void};
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    fn data(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![
        if i<2{"duplicate".into()}else{format!("row {i}")},
        if i<2{"same source text".into()}else if i==2{"alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau".into()}else{format!("value {i}")},
    ]}).collect()}
    struct Transport{host:AtomicPtr<RuneHost>,offers:Mutex<Vec<String>>,inside:AtomicI32}
    extern "C" fn capture(ctx:*mut c_void,name:*const c_char,kind:*const c_char,payload:*const c_char){
        // The real synchronous event callback copies the exact received
        // descriptor only. An attempted immediate raw claim must be BUSY.
        let t=unsafe{&*ctx.cast::<Transport>()};let kind=unsafe{CStr::from_ptr(kind)}.to_bytes();if kind!=b"table_window_offer"{return}
        let name=unsafe{CStr::from_ptr(name)}.to_str().unwrap();let payload=unsafe{CStr::from_ptr(payload)}.to_str().unwrap();
        let exact:serde_json::Value=serde_json::from_str(payload).unwrap();
        let claim=serde_json::json!({"op":"claim","name":name,"receipt":exact}).to_string();
        let result=unsafe{crate::owner_window_wire::exchange(t.host.load(Ordering::Acquire),claim.as_ptr(),claim.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())};
        t.inside.store(result,Ordering::Release);t.offers.lock().unwrap().push(payload.to_owned());
    }
    let transport=Box::new(Transport{host:AtomicPtr::new(std::ptr::null_mut()),offers:Mutex::new(Vec::new()),inside:AtomicI32::new(999)});
    let mut host=Box::new(RuneHost::start(Some(capture),(&*transport as *const Transport).cast_mut().cast()).unwrap());
    let raw=&mut *host as *mut RuneHost;transport.host.store(raw,Ordering::Release);
    let invoke=|request:serde_json::Value|{
        let bytes=request.to_string();unsafe{crate::owner_window_wire::exchange(raw,bytes.as_ptr(),bytes.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())}
    };
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":280,"h":240,"children":[{"kind":"table","name":"Grid","x":12,"y":12,"w":240,"h":204,"data_nav":{"empty_view":true,"title":"Neutral source"}}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();let mut order=source_order();order.total=513;order.capacity=16;
    order.columns=vec![Column{key:"name".into(),label:"Name".into(),width:80.,editable:false},Column{key:"detail".into(),label:"Detail".into(),width:160.,editable:false}];
    let style=|wrap|IntrinsicStyle{size:13.,bold:false,italic:false,wrap,family:IntrinsicFamily::RuneSans};
    order.extents=Extents::IntrinsicOrdinal(Arc::new(IntrinsicLayout{layout_epoch:1,columns:vec![style(false),style(true)]}));
    let range=Range{start:0,count:16};let columns=order.columns.clone();let anchor=Anchor{cell:Cell{row:"row.500".into(),column:"detail".into()},index:500,order_epoch:1};let expected_anchor=anchor.clone();
    let version=host.change(move|s|{s.replace_tree(tree);s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns,rows:data(range),selection:owner::Selection::Clear,sort:None}})}).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:version,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let (view,_)=host.owner_cell_read("Grid".into()).unwrap();
    let expected=crate::owner_cell_window::PageVersion{version:view.stamp.version(),data_epoch:view.stamp.data_epoch};
    // Same raw Install operation is independently tested through exchange.
    host.change_content(move|s|s.window_install_external("Grid",expected,order,range,Some(anchor))).unwrap();
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();let n=NativeCellScope{interactive:true,..native(1)};client.owner_cell_native_scope(n).unwrap();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    let mut spec=rune::AppSpec::without_init("actual external owner ordinal",(280.,240.),gui_view::view);spec.poll=Some(poll);
    let mut rt=spec.with_state(state).headless_runtime((280.,240.),rune::Env::new(false,1.));rune::render::cpu_boot::attach_text(&mut rt.text.atlas);rt.state.owner_cell_ui.native(Some(n));settle(&mut rt);
    assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:1,frame:1}));
    let root=root_key(rt.state.snapshot.stamp,"Grid");assert!(rt.state.owner_cell_ui.ordinal_geometry.contains_key("Grid"));assert!(transport.offers.lock().unwrap().is_empty());
    let gesture=|rt:&mut Runtime<WindowState>,action:OrdinalMove,down_tag:u64,frame:u64|{
        let prior=rt.state.owner_cell_ui.ordinal_geometry["Grid"].clone();let range=action.destination(&prior).unwrap().requested().unwrap();
        let key=ordinal_control_key(&root,action);let r=rt.presented(&key).unwrap().0;let point=[r[0]+r[2]*0.5,r[1]+r[3]*0.5];
        assert_eq!(ordinal_control_at(rt,point).unwrap().marker.action,action);
        let event=|kind,tag,flags|crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:std::mem::size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code:0,x:point[0],y:point[1],dx:0.,dy:0.,text:std::ptr::null(),text_len:0,reserved:0},attachment_generation:1,origin:1,native_sequence:tag,native_time_ms:tag,pointer_id:1,button:1,flags};
        client.owner_cell_native_boundary(1,1,None).unwrap();rt.state.owner_cell_ui.clear_window_receipts();
        assert!(matches!(input(rt,&event(2,down_tag,0),"",1.,down_tag),Route::Handled));
        assert!(matches!(input(rt,&event(3,down_tag+1,1),"",1.,down_tag+1),Route::Handled));
        assert!(transport.offers.lock().unwrap().is_empty(),"no event before a new actual Drawn");
        settle(rt);assert!(!after_drawn(rt));assert!(!window_after_drawn(rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));
        assert_eq!(transport.inside.load(Ordering::Acquire),crate::BUSY,"the existing exact callback guard prevents inline provider claim");
        let mut offers=transport.offers.lock().unwrap();assert_eq!(offers.len(),1);let text=offers.pop().unwrap();drop(offers);
        let descriptor:crate::owner_window_wire::Receipt=serde_json::from_str(&text).unwrap();
        assert_eq!((descriptor.start,descriptor.count),(range.start,range.count));
        let local=rt.state.owner_cell_ui.take_window_receipt("Grid").unwrap();assert_eq!(descriptor,local.descriptor());
        assert!(!window_after_drawn(rt,WindowDrawnEpoch{activation:1,input:down_tag,frame}));assert!(transport.offers.lock().unwrap().is_empty(),"same current actual frame never re-emits");
        (serde_json::from_str::<serde_json::Value>(&text).unwrap(),range)
    };
    let (received,r)=gesture(&mut rt,OrdinalMove::NextPage,2,2);
    let claim=serde_json::json!({"op":"claim","name":"Grid","receipt":received});assert_eq!(invoke(claim.clone()),crate::OK);assert_ne!(invoke(claim),crate::OK);
    let publish=serde_json::json!({"op":"publish","name":"Grid","receipt":received,"rows":data(r)});assert_eq!(invoke(publish.clone()),crate::OK);assert_eq!(invoke(publish),crate::STALE);
    assert_eq!(invoke(serde_json::json!({"op":"finish_without_publish","name":"Grid","receipt":received})),crate::STALE,"accepted publication settles exact read");
    settle(&mut rt);let n2=NativeCellScope{geometry_epoch:2,..n};client.owner_cell_native_scope(n2).unwrap();rt.state.owner_cell_ui.native(Some(n2));settle(&mut rt);
    assert!(!after_drawn(&mut rt));assert!(!window_after_drawn(&mut rt,WindowDrawnEpoch{activation:1,input:2,frame:3}));
    let header=rt.state.nav.tables["Grid"].source.owner_cell_window.as_ref().unwrap();assert_eq!(header.range,r);assert_eq!(header.anchor.as_ref(),Some(&expected_anchor));let page=header.version;
    let (received2,r2)=gesture(&mut rt,OrdinalMove::NextRecord,4,4);
    assert_eq!(invoke(serde_json::json!({"op":"claim","name":"Grid","receipt":received2})),crate::OK);
    // Unsupported external art is a spent exact submission, not a retry
    // of the same read with corrected fields. No source business involved.
    assert_eq!(invoke(serde_json::json!({"op":"publish","name":"Grid","receipt":received2,"rows":data(r2),"presentation":{"assets":[],"row_heights":[],"cells":[]}})),crate::UNSUPPORTED);
    assert_eq!(invoke(serde_json::json!({"op":"publish","name":"Grid","receipt":received2,"rows":data(r2)})),crate::STALE);
    assert_eq!(invoke(serde_json::json!({"op":"finish_without_publish","name":"Grid","receipt":received2})),crate::OK);
    let (received3,r3)=gesture(&mut rt,OrdinalMove::NextRecord,6,5);
    assert_eq!(invoke(serde_json::json!({"op":"claim","name":"Grid","receipt":received3})),crate::OK);
    let retire=serde_json::json!({"op":"retire_at","name":"Grid","expected":{"generation":page.version.generation,"revision":page.version.revision,"data_epoch":page.data_epoch}});assert_eq!(invoke(retire),crate::OK);
    assert_eq!(invoke(serde_json::json!({"op":"publish","name":"Grid","receipt":received3,"rows":data(r3)})),crate::STALE);
    assert_eq!(invoke(serde_json::json!({"op":"finish_without_publish","name":"Grid","receipt":received3})),crate::OK);
    assert_eq!(invoke(serde_json::json!({"op":"finish_without_publish","name":"Grid","receipt":received3})),crate::STALE);
    assert!(!host.cell_busy());assert!(transport.offers.lock().unwrap().is_empty());
}
