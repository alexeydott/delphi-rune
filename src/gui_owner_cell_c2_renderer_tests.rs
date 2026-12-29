// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Actual worker + actual retained CPU paint and native packet validator.
// No HWND/FFI GUI claim; actual retained renderer readiness gate.
use super::*;
use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
    data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch,Snapshot},
    owner_header::{BodyStamp,Header,Instance,PairStamp,Scope,detail_tree_model::{Parent,Token,Publication,Terminal}},
    owner_header_wire::{Request,ResultWire,PairRequest}};
use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
use serde_json::{Value,json};
use std::{ffi::{c_char,c_void,CStr},sync::{Arc,Mutex},mem::size_of};
#[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
extern "C" fn event(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
        e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
}
fn envelope(mut v:Value)->Vec<u8>{v["version"]=json!(1);serde_json::to_vec(&json!({"op":"detail_tree","detail_tree":v})).unwrap()}
fn status(h:&RuneHost,v:Value){assert!(matches!(h.owner_header_exchange(crate::owner_header_wire::parse(&envelope(v)).unwrap()),Ok(ResultWire::Status)));}
fn state(h:&RuneHost,scope:&Scope)->Value{
    let ResultWire::Read(b)=h.owner_header_exchange(crate::owner_header_wire::parse(&envelope(json!({"kind":"state","scope":scope}))).unwrap()).unwrap()else{panic!("state")};
    serde_json::from_slice(&b).unwrap()
}
fn root_read(h:&RuneHost)->Value{
    let ResultWire::Read(b)=h.owner_header_exchange(Request::Get(Instance{root:"Grid".into(),path:vec![]})).unwrap()else{panic!("root read")};
    serde_json::from_slice(&b).unwrap()
}
fn rows(prefix:&str,keys:&[String])->Vec<Row>{keys.iter().map(|k|Row{key:k.clone(),cells:vec![format!("{prefix} {k}")]}).collect()}
fn column(label:&str)->Column{Column{key:"i:1".into(),label:label.into(),width:640.,editable:false}}
fn header(label:&str,count:usize,passive:bool)->Header{serde_json::from_value(json!({
    "stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},
    "columns":[{"key":"i:1","caption":label,"visible":true,"mandatory":false,"eligible":!passive,"visibility":!passive,"move":false,"sort":!passive,"filter_active":false,"filter_summary":"","width_dip":640}],
    "visible_order":["i:1"],"sort":[],"presets":[],"source_total":count,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":""
})).unwrap()}
fn relation(row:&str)->Value{json!({"occurrence":row,"slot":"detail","revision":1})}
fn packet(kind:u32,seq:u64,p:[f32;2],flags:u32)->crate::RuneEmbedInputV2{
    crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code:0,x:p[0],y:p[1],dx:0.,dy:0.,text:std::ptr::null(),text_len:0,reserved:0},
        attachment_generation:2,origin:1,native_sequence:seq,native_time_ms:seq,pointer_id:1,button:1,flags}
}
fn paint(rt:&mut Runtime<WindowState>,frame:&mut u64){
    rt.frame(1./60.);let scale=rt.core().env.scale;
    let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
    let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();*frame+=1;
}
fn observe(rt:&mut Runtime<WindowState>,frame:&mut u64){
    for _ in 0..3{
        paint(rt,frame);if !crate::gui::data_nav::owner_cell::after_drawn(rt){after_drawn(rt,*frame)}
    }
}
// Test-only actual retained-frame diagnosis; do not change any capability
// admission predicate or write positive state through an alternate path.
fn readiness_diagnostic(rt:&Runtime<WindowState>,frame:u64,phase:&str,changed:bool,ready:bool){
    let elements=rt.elements();let positions=band_paint_positions(rt);
    let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
    let cover=crate::gui::view::node_key(rt.state.snapshot.stamp,"OpaqueTopCover");
    let keys=[format!("{root}-column-chooser"),format!("{root}-viewport"),format!("{root}-filter-status"),format!("{root}-chrome-stack")];
    let lane=&rt.state.owner_cell_ui.chooser_native;
    let local=c2_current_header(&rt.state,"Grid");
    let actual=rt.state.client.snapshot(None).unwrap().unwrap();
    let worker=actual.tree.children.iter().find(|n|n.name=="Grid").and_then(|n|n.data_nav.as_ref()).and_then(|v|v.0.owner_header.as_ref());
    println!("C2 readiness phase={phase} frame={frame} scale={} geometry_changed={changed} actual_observer={ready} current_view={} current_header_arc={} local={} worker={} competing={} held={} suppressed={} resize={} resize_tail={} draft={} calendar={} facet={} paged={} menu={}",
        rt.core().env.scale,actual.stamp==rt.state.snapshot.stamp,local.zip(worker).is_some_and(|(a,b)|Arc::ptr_eq(a,b)),
        local.is_some(),worker.is_some(),competing(rt),lane.held.is_some(),lane.suppressed,lane.resize.is_some(),lane.resize_tail.is_some(),
        lane.draft.is_some(),lane.calendar().is_some(),lane.facet().is_some(),lane.paged().is_some(),rt.state.owner_cell_ui.chrome_open.is_some());
    let raw=rt.state.nav.tables.get("Grid").and_then(|v|v.source.owner_cell.as_ref());
    println!("C2 native={:?} raw_stamp={:?} lease={:?}",rt.state.owner_cell_ui.native_scope(),raw.map(|v|v.stamp),raw.and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true)));
    for key in &keys{
        let presented=rt.presented(key);let own=elements.iter().filter(|e|e.key.as_deref()==Some(key.as_str())).collect::<Vec<_>>();
        println!("C2 key={key} presented={presented:?} nodes={} whole={}",own.len(),c2_whole(rt,&elements,&positions,key).is_some());
        for e in &own{
            let idx=rt.core().node_index(&e.path);
            let pos=idx.and_then(|i|positions.get(&i).copied());
            let edges=[e.visible[0],e.visible[1],e.visible[0]+e.visible[2],e.visible[1]+e.visible[3]];
            let above=idx.map(|i|rt.core().drawn_above_node(i,edges).len());
            println!("  path={} rect={:?} visible={:?} opacity={}/{} exiting={} full={} strict_rect={} strict_visible={} pos={pos:?} above={above:?} test_id={:?}",
                e.path,e.rect,e.visible,e.opacity,e.layer_opacity,e.exiting,same_aperture(e.visible,e.rect),
                strict_band_uncovered(rt,e,e.rect,&elements,&positions),strict_band_uncovered(rt,e,e.visible,&elements,&positions),e.test_id);
            // Bounded neutral fixture only: report exact foreign overlap and
            // actual paint ordering, including exiting/transparent elements.
            let mut count=0;
            for other in &elements{
                let b=other.visible;let a=e.visible;
                if in_subtree(&e.path,&other.path)||in_subtree(&other.path,&e.path)||b[2]<=0.||b[3]<=0.||
                    a[0]>=b[0]+b[2]||b[0]>=a[0]+a[2]||a[1]>=b[1]+b[3]||b[1]>=a[1]+a[3]{continue}
                let p=rt.core().node_index(&other.path).and_then(|i|positions.get(&i).copied());
                if p.zip(pos).is_some_and(|(q,r)|q<=r){continue}
                count+=1;if count<=16{println!("  foreign path={} key={:?} visible={b:?} opacity={}/{} exiting={} pos={p:?}",other.path,other.key,other.opacity,other.layer_opacity,other.exiting)}
            }
            println!("  foreign_count={count}");
            if key==&keys[0]{
                let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
                let top=stack.first();let marker=top.and_then(|r|r.data::<C2CapabilityMarker>());
                println!("  top={:?} in_corner={} marker={} marker_arc={}",top.map(|r|r.path()),top.is_some_and(|r|in_subtree(&e.path,r.path())),
                    marker.is_some(),marker.zip(local).is_some_and(|(m,h)|Arc::ptr_eq(&m.header,h)));
            }
        }
    }
    if let Some(vp)=c2_whole(rt,&elements,&positions,&keys[1]){
        let legacy=rt.core().node_index(&vp.path).map(|i|rt.core().screen_clip_of_parent(Some(i)));
        let content=c2_viewport_content(rt,&elements,vp);
        let clip=content.and_then(|c|rt.core().node_index(&c.path).map(|i|rt.core().presented_node_clip_px(i,c.rect[1])));
        let aperture=clip.and_then(|p|c2_physical_aperture(vp.rect,rt.core().env.scale,p));
        println!("C2 viewport legacy clip={legacy:?} immediate content={:?} actual spatial child clip_px={clip:?} actual aperture={aperture:?} clips={} scroll_axes={:?} scale={} flying={} header_band={}",
            content.map(|c|(&c.path,c.rect)),vp.clips,vp.scroll_axes,vp.scale,vp.flying,c2_header_band(rt,&elements,&positions,&keys[3],vp));
    }
    println!("C2 actual cover elements {}",elements.iter().filter(|e|e.key.as_deref()==Some(cover.as_str())).count());
}
fn require_ready(rt:&mut Runtime<WindowState>,frame:&mut u64,phase:&str,allow_exiting_cover:bool){
    let cover=crate::gui::view::node_key(rt.state.snapshot.stamp,"OpaqueTopCover");
    // Only a measured exiting cover justifies further actual frames, never
    // an arbitrary policy/lease denial. Each attempt follows real CPU paint.
    for index in 0..30{
        paint(rt,frame);
        let changed=crate::gui::data_nav::owner_cell::after_drawn(rt);
        let ready=!changed&&c2_capability_after_drawn(rt,*frame);
        readiness_diagnostic(rt,*frame,phase,changed,ready);
        if ready{
            // The real independent spatial child clip is essential, not a
            // legacy NO_CLIP fallback or some other root element.
            let elements=rt.elements();let positions=band_paint_positions(rt);
            let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
            let vp=c2_whole(rt,&elements,&positions,&format!("{root}-viewport")).unwrap();
            let content=c2_viewport_content(rt,&elements,vp).unwrap();
            let ci=rt.core().node_index(&content.path).unwrap();
            assert!(c2_physical_aperture(vp.rect,rt.core().env.scale,rt.core().presented_node_clip_px(ci,content.rect[1])).is_some());
            let legacy=rt.core().screen_clip_of_parent(rt.core().node_index(&vp.path));
            if legacy==[-1e6,-1e6,1e6,1e6]{assert!(c2_physical_aperture(vp.rect,rt.core().env.scale,legacy).is_none())}
            assert!(!c2_header_band(rt,&elements,&positions,&format!("{root}-filter-status"),vp),"foreign header path");
            return
        }
        let exiting=rt.elements().iter().any(|e|e.exiting&&e.key.as_deref()==Some(cover.as_str())&&e.visible[2]>0.&&e.visible[3]>0.);
        assert!(allow_exiting_cover&&exiting&&index<29,"actual readiness absent phase={phase}, measured exiting cover={exiting}");
    }
    unreachable!()
}
fn event_at(events:&Events,index:usize)->Token{
    let e=events.0.lock().unwrap();assert_eq!(e.len(),index+1);assert_eq!((&e[index].0[..],&e[index].1[..]),("Grid","table_detail_tree_load"));
    serde_json::from_str(&e[index].2).unwrap()
}
fn mount(h:&RuneHost,root:&Scope,t:&Token,label:&str,keys:Vec<String>,nested:bool)->Publication{
    status(h,json!({"kind":"begin_read","token":t}));status(h,json!({"kind":"returned","token":t}));
    let body=json!({"columns":[column(label)],"rows":rows(label,&keys),"sort":null,"active":null});
    status(h,json!({"kind":"resolve","token":t,"header":header(label,keys.len(),true),"snapshot":body,"relations":if nested{vec![relation("same")]}else{vec![]}}));
    let ResultWire::Read(b)=h.owner_header_exchange(crate::owner_header_wire::parse(&envelope(json!({"kind":"child","token":t}))).unwrap()).unwrap()else{panic!("staged")};
    let v:Value=serde_json::from_slice(&b).unwrap();assert_eq!(v["adopted"],false);
    let p:Publication=serde_json::from_value(v["publication"].clone()).unwrap();
    status(h,json!({"kind":"adopt","publication":p}));ack(h,root);p
}
fn ack(h:&RuneHost,root:&Scope){let t:Terminal=serde_json::from_value(state(h,root)["terminal"].clone()).unwrap();status(h,json!({"kind":"ack","terminal":t}));}
fn key(root:&str,row:&str)->String{let suffix=row.as_bytes().iter().map(|b|format!("{b:02x}")).collect::<String>();format!("{root}-c2-chevron-{suffix}-target")}
fn branch_key(rt:&Runtime<WindowState>,p:&Publication)->String{
    let n=rt.state.snapshot.tree.children.iter().find(|n|n.name=="Grid").unwrap();let v=n.owner_detail_tree_view.as_ref().unwrap();let b=v.branches().iter().find(|b|b.publication()==p).unwrap();
    super::super::super::super::detail_tree::branch_key(rt.state.snapshot.stamp,b)
}
#[test]
fn c2_actual_retained_sibling_grandchild_extents_and_scoped_marker(){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    // Exact canonical physical viewport scissor on each scale, an actual
    // unit-pixel crop or expansion on ANY edge must still be rejected.
    for (scale,rect,clip) in [
        (1.,[28.,26.,435.,517.],[28.,26.,463.,543.]),
        (1.5,[28.,26.,595.,517.],[42.,39.,935.,815.]),
        (2.,[28.,26.,675.,517.],[56.,52.,1406.,1086.])
    ]{
        let aperture=c2_physical_aperture(rect,scale,clip).expect("independent canonical physical scissor");
        assert_eq!(aperture,clip.map(|p|p/scale));
        for edge in 0..4{
            let mut crop=clip;crop[edge]+=if edge<2{1.}else{-1.};
            let mut expand=clip;expand[edge]+=if edge<2{-1.}else{1.};
            assert!(c2_physical_aperture(rect,scale,crop).is_none(),"one physical pixel true crop");
            assert!(c2_physical_aperture(rect,scale,expand).is_none(),"one physical pixel arbitrary expansion");
        }
        assert!(c2_physical_aperture(rect,0.,clip).is_none());
        assert!(c2_physical_aperture(rect,scale,[-1e6,-1e6,1e6,1e6]).is_none(),"legacy open scissor is not actual spatial clip");
        let mut partial=clip;partial[2]=1e6;
        assert!(c2_physical_aperture(rect,scale,partial).is_none(),"partially open scissor is not actual spatial clip");
    }
    assert!(c2_physical_aperture([0.,0.,1e6,100.],1.,[0.,0.,1e6,100.]).is_none(),"matching open right edge");
    assert!(c2_physical_aperture([-9e5,0.,9e5,100.],1.,[-9e5,0.,0.,100.]).is_none(),"matching open left threshold");
    for (width,scale) in [(480.,1.),(640.,1.5),(720.,2.)]{
        let events=Events::default();let host=RuneHost::start(Some(event),(&events as *const Events).cast_mut().cast()).unwrap();
        let size=(width,560.);let mut tree:crate::UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":width,"h":size.1,"fmx_layout":true,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":width,"h":size.1,"data_nav":{"empty_view":true}},
                {"kind":"rect","name":"OpaqueTopCover","x":0,"y":0,"w":width,"h":83.,"fill":"#884422","visible":false}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let keys:Vec<_>=["a","b"].into_iter().map(str::to_owned).chain((2..12).map(|i|format!("r{i}"))).collect();
        let snapshot=owner::Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),selection:Selection::Clear,sort:None};
        let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot})).unwrap();
        host.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
        let gui=host.open_embedded_gui().unwrap();let client=gui.client();
        let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
        client.owner_cell_native_scope(native).unwrap();
        let expected=BodyStamp::from(host.owner_cell_read("Grid".into()).unwrap().0.stamp);
        host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
        let scope:Scope=serde_json::from_value(root_read(&host)["scope"].clone()).unwrap();
        host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header("Master",keys.len(),false),body:Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
            snapshot:Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
        let installed=root_read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
        host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
        let enable=json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a"),relation("b")]});
        let attempt=||host.owner_header_exchange(crate::owner_header_wire::parse(&envelope(enable.clone())).unwrap());
        assert!(matches!(attempt(),Err(crate::UNSUPPORTED)));
        let snap=client.snapshot(None).unwrap().unwrap();
        let root_node=snap.tree.children.iter().find(|n|n.name=="Grid").unwrap();let root_spec=root_node.data_nav.as_ref().unwrap().0.clone();
        let mut state_ui=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(false),false);
        state_ui.owner_cell_ui.native(Some(native));
        let mut app=rune::AppSpec::without_init("Neutral C2 passive",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
        let mut rt=app.with_state(state_ui).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);
        require_ready(&mut rt,&mut frame,"initial clean",false);
        // Actual opaque sibling covers corner+header, cannot inherit a
        // previous frame's root capability (source Pair unchanged).
        host.change(|s|{s.node("OpaqueTopCover",false)?.visible=true;Ok(())}).unwrap();observe(&mut rt,&mut frame);
        assert!(matches!(attempt(),Err(crate::UNSUPPORTED)));
        assert_eq!(state(&host,&scope)["enabled"],false);
        host.change(|s|{s.node("OpaqueTopCover",false)?.visible=false;Ok(())}).unwrap();observe(&mut rt,&mut frame);
        require_ready(&mut rt,&mut frame,"cover removed",true);
        // Exact real native input boundary invalidates visual admission before
        // another frame. Replaying the old observation is a negative only.
        client.owner_cell_header_boundary(1,2).unwrap();
        assert!(!c2_capability_after_drawn(&rt,frame));
        assert!(matches!(attempt(),Err(crate::UNSUPPORTED)));
        observe(&mut rt,&mut frame);
        // Deliberately reconstruct the same-pair HeaderRender allocation in
        // the *local retained* snapshot/cache only (worker Book unchanged).
        // First a split snapshot/cache must not yield a visual proof. Then
        // even when the local pair agrees and is painted, the actual worker
        // rejects the noncanonical HeaderRender Arc before Enable.
        let view_stamp=rt.state.snapshot.stamp;
        let grid=rt.state.snapshot.tree.children.iter().position(|n|n.name=="Grid").unwrap();
        let original=rt.state.snapshot.tree.children[grid].data_nav.as_ref().unwrap().0.clone();
        let original_nav=rt.state.nav.tables.get("Grid").unwrap().source.clone();
        let header=original.owner_header.as_ref().unwrap();
        assert!(Arc::ptr_eq(header,original_nav.owner_header.as_ref().unwrap()));
        let mut stale=original.clone();
        Arc::make_mut(&mut stale).owner_header=Some(Arc::new(header.as_ref().clone()));
        assert!(!Arc::ptr_eq(header,stale.owner_header.as_ref().unwrap()));
        assert_eq!(stale.owner_header.as_ref().unwrap().pair,pair);
        rt.state.snapshot.tree.children[grid].data_nav.as_mut().unwrap().0=stale.clone();
        rt.invalidate();paint(&mut rt,&mut frame);
        assert_eq!(rt.state.snapshot.stamp,view_stamp);
        assert!(!c2_capability_after_drawn(&rt,frame));
        assert!(matches!(attempt(),Err(crate::UNSUPPORTED)));
        rt.state.nav.tables.get_mut("Grid").unwrap().source=stale;
        rt.invalidate();paint(&mut rt,&mut frame);
        assert_eq!(rt.state.snapshot.stamp,view_stamp);
        assert!(rt.elements().iter().any(|e|!e.exiting&&e.test_id.as_deref().is_some_and(|k|k.starts_with(C2_READY_MARK))));
        assert!(!c2_capability_after_drawn(&rt,frame));
        assert!(matches!(attempt(),Err(crate::UNSUPPORTED)));
        rt.state.snapshot.tree.children[grid].data_nav.as_mut().unwrap().0=original;
        rt.state.nav.tables.get_mut("Grid").unwrap().source=original_nav;
        rt.invalidate();observe(&mut rt,&mut frame);
        require_ready(&mut rt,&mut frame,"canonical Arc restored",false);
        // A fresh actual capability for this root cannot authorize an old
        // or differently stamped expected source pair.
        let mut wrong_pair=pair;wrong_pair.header.columns+=1;
        let mut wrong=enable.clone();wrong["expected"]=json!(wrong_pair);
        let wrong_result=host.owner_header_exchange(crate::owner_header_wire::parse(&envelope(wrong)).unwrap());
        assert_eq!(wrong_result.err(),Some(crate::STALE),"actual wrong-pair worker result");
        assert_eq!(state(&host,&scope)["enabled"],false);
        status(&host,enable.clone());observe(&mut rt,&mut frame);
        assert_eq!(state(&host,&scope)["enabled"],true);
        let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
        let source_click=|rt:&mut Runtime<WindowState>,marker:&str,seq:&mut u64|{
            let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(marker)).unwrap_or_else(||panic!("missing {marker}"));
            assert!(same_aperture(e.rect,e.visible),"cropped {marker} {:?} {:?}",e.rect,e.visible);
            assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(marker),"no actual painted marker {marker}");
            let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];*seq+=1;
            let down=packet(2,*seq,p,0);let (tag,_)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
            *seq+=1;let up=packet(3,*seq,p,1);let (tag,_)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
        };
        let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
        let av=key(&root,"a");let bv=key(&root,"b");let root_vp=format!("{root}-viewport");
        // Real current retained marker, exact minted serial but known failed
        // encoder before delivery. No callback/debt; fresh immutable actor
        // projection and Drawn are required, old origin cannot be replayed.
        let hit=rt.state.owner_cell_ui.chooser_native.hits.get(&av).unwrap().clone();
        let point=[hit.rect[0]+hit.rect[2]*0.5,hit.rect[1]+hit.rect[3]*0.5];
        let (_,old_drawn,_)=current(&rt,&hit.marker,point).unwrap();
        let Target::DetailTree(old_intent)=hit.marker.target else{panic!("root marker")};
        let old_origin=rt.state.snapshot.stamp;
        assert_eq!(client.c2_deliver_retained_test_marker(scope.clone(),old_origin,old_drawn,old_intent.clone(),|_|Err(crate::INVALID_SCHEMA)),Err(crate::INVALID_SCHEMA));
        let no_debt=state(&host,&scope);assert!(no_debt["pending"].is_null()&&no_debt["terminal"].is_null());
        assert!(events.0.lock().unwrap().is_empty());
        assert_eq!(client.c2_toggle(scope.clone(),old_origin,old_drawn,old_intent),Err(crate::STALE));
        observe(&mut rt,&mut frame);assert_ne!(rt.state.snapshot.stamp,old_origin);
        source_click(&mut rt,&av,&mut seq);
        let a=event_at(&events,0);assert_eq!(a.parent,Parent::Root(scope.clone()));
        let ck:Vec<_>=std::iter::once("same".to_owned()).chain((1..10).map(|i|format!("c{i}"))).collect();
        let pa=mount(&host,&scope,&a,"Child A",ck.clone(),true);observe(&mut rt,&mut frame);
        let ka=branch_key(&rt,&pa);let a_vp=format!("{ka}-viewport");
        source_click(&mut rt,&bv,&mut seq);
        let b=event_at(&events,1);let pb=mount(&host,&scope,&b,"Child B",ck.clone(),false);observe(&mut rt,&mut frame);
        let kb=branch_key(&rt,&pb);assert_ne!(ka,kb);let b_vp=format!("{kb}-viewport");
        let root_before=rt.scroll_max_f64(&root_vp).unwrap();let a_before=rt.scroll_max_f64(&a_vp).unwrap();
        let grand=key(&ka,"same");
        // All actual source marker hits use one root Drawn; no private root
        // action, and a foreign sibling cannot spend A's measured intent.
        assert!(rt.state.owner_cell_ui.chooser_native.hits.values().all(|h|h.marker.scope==scope&&h.marker.pair==pair&&matches!(&h.marker.target,Target::DetailTree(_))));
        let hit=rt.state.owner_cell_ui.chooser_native.hits.get(&grand).unwrap().clone();
        let point=[hit.rect[0]+hit.rect[2]*0.5,hit.rect[1]+hit.rect[3]*0.5];
        let (_,drawn,_)=current(&rt,&hit.marker,point).unwrap();
        let Target::DetailTree(mut foreign)=hit.marker.target else{panic!("branch marker")};
        foreign.parent=Parent::Branch(pb.scope.clone());
        assert_eq!(client.c2_toggle(scope.clone(),rt.state.snapshot.stamp,drawn,foreign),Err(crate::STALE));
        assert_eq!(events.0.lock().unwrap().len(),2);
        source_click(&mut rt,&grand,&mut seq);
        let g=event_at(&events,2);assert_eq!(g.parent,Parent::Branch(pa.scope.clone()));assert_eq!(g.parent_pair,pa.pair);
        let pg=mount(&host,&scope,&g,"Grandchild",vec!["x".into(),"y".into()],false);observe(&mut rt,&mut frame);
        let kg=branch_key(&rt,&pg);assert_ne!(kg,ka);assert_ne!(kg,kb);
        assert!((rt.scroll_max_f64(&root_vp).unwrap().1-root_before.1).abs()<1.,"grandchild incorrectly charged to root");
        assert!(rt.scroll_max_f64(&a_vp).unwrap().1>a_before.1+190.,"grandchild missing from immediate parent");
        let root_offset=rt.scroll_offset_f64(&root_vp).unwrap();
        let b_offset=rt.scroll_offset_f64(&b_vp).unwrap();let a_max=rt.scroll_max_f64(&a_vp).unwrap();
        let ap=a_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(ap,a_max.0.min(40.),56.);});observe(&mut rt,&mut frame);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),root_offset);assert_eq!(rt.scroll_offset_f64(&b_vp).unwrap(),b_offset);
        assert!(rt.scroll_offset_f64(&a_vp).unwrap().1>40.);
        let ap=a_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(ap,0.,0.);});observe(&mut rt,&mut frame);
        let panel=format!("{ka}-detail-panel");let before=rt.presented(&panel).unwrap().0;
        let rx=rt.scroll_max_f64(&root_vp).unwrap().0;let rp=root_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(rp,rx,0.);});observe(&mut rt,&mut frame);
        let after=rt.presented(&panel).unwrap().0;assert!((after[0]-before[0]).abs()<1.&& (after[2]-before[2]).abs()<1.);
        if rx>24.{assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&bv));}
        let rp=root_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(rp,0.,0.);});observe(&mut rt,&mut frame);
        // Collapse the actual leaf marker; ancestor remains disabled until
        // exact descendant ACK. Sibling remains same publication.
        source_click(&mut rt,&grand,&mut seq);ack(&host,&scope);observe(&mut rt,&mut frame);
        assert_eq!(state(&host,&scope)["mounted"].as_array().unwrap().len(),2);
        assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&kg))));
        let n=rt.state.snapshot.tree.children.iter().find(|n|n.name=="Grid").unwrap();
        assert!(Arc::ptr_eq(&n.data_nav.as_ref().unwrap().0,&root_spec)||n.data_nav.as_ref().unwrap().0.owner_header.as_ref().zip(root_spec.owner_header.as_ref()).is_some_and(|(a,b)|Arc::ptr_eq(a,b)));
        assert_eq!(root_read(&host)["body_value"],installed["body_value"]);
        source_click(&mut rt,&av,&mut seq);ack(&host,&scope);observe(&mut rt,&mut frame);
        let mounted=state(&host,&scope);assert_eq!(mounted["mounted"][0]["publication"],json!(pb));
        source_click(&mut rt,&bv,&mut seq);ack(&host,&scope);
        let registry=state(&host,&scope)["registry"].as_u64().unwrap();status(&host,json!({"kind":"disable","scope":scope,"registry":registry}));
        observe(&mut rt,&mut frame);assert_eq!(events.0.lock().unwrap().len(),3);
        assert_eq!(root_read(&host)["actual"],json!(pair));host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
        client.owner_cell_native_detach(1,2).unwrap();
    }
}

fn live_envelope(mut v:Value)->Vec<u8>{
    v["version"]=json!(2);serde_json::to_vec(&json!({"op":"detail_tree_v2","detail_tree_v2":v})).unwrap()
}
fn live_exchange(h:&RuneHost,v:Value)->Result<ResultWire,crate::Code>{
    h.owner_header_exchange(crate::owner_header_wire::parse(&live_envelope(v))?)
}
fn live_status(h:&RuneHost,v:Value){assert!(matches!(live_exchange(h,v.clone()),Ok(ResultWire::Status)),"live status {v:?}");}
fn live_read(h:&RuneHost,v:Value)->Value{
    let ResultWire::Read(b)=live_exchange(h,v.clone()).unwrap_or_else(|e|panic!("live read {v:?}: {e}"))else{panic!("no read {v:?}")};
    serde_json::from_slice(&b).unwrap()
}
fn live_family(h:&RuneHost,scope:&Scope)->Value{live_read(h,json!({"kind":"state","scope":scope}))}
fn live_observation(instance:u64,revision:u64)->Value{json!({"instance":instance,"lifetime":instance+100,"revision":revision})}
fn live_detached(label:&str,relations:Vec<Value>,target:Value,epoch:u64)->Value{
    let mut hdr=header(label,2,true);hdr.columns[0].width_dip=120.;
    let mut col=column(label);col.width=120.;
    json!({"header":hdr,"snapshot":{"columns":[col],"rows":rows(label,&["same".into(),"other".into()]),"sort":null,"active":null},
        "relations":relations,"leaf_view":{"kind":"interactive","selection_mode":"cell","clear_selection":true,"selection":{"epoch":epoch,"target":target}}})
}
struct LiveFixtureOwner{data:Value,instance:u64,revision:u64,borrowed:bool,applies:usize}
struct LiveFixtureBorrow<'a>{owner:&'a mut LiveFixtureOwner,id:u64,called:bool}
impl LiveFixtureOwner{
    fn new(data:Value,instance:u64)->Self{Self{data,instance,revision:1,borrowed:false,applies:0}}
    fn observe(&self)->Value{assert!(!self.borrowed);live_observation(self.instance,self.revision)}
    fn begin(&mut self,id:u64)->LiveFixtureBorrow<'_>{
        assert!(!self.borrowed&&id!=0);self.borrowed=true;LiveFixtureBorrow{owner:self,id,called:false}
    }
    fn current(&self)->&Value{assert!(!self.borrowed);&self.data}
}
impl LiveFixtureBorrow<'_>{
    fn read(&self)->Value{assert!(self.owner.borrowed&&self.id!=0);self.owner.data.clone()}
    fn apply(&mut self,receipt:&Value){
        assert!(self.owner.borrowed&&!self.called);self.called=true;
        let action=&receipt["action"];let target=match action["kind"].as_str().unwrap(){
            "select"=>{
                let t=action["target"].clone();assert_eq!(t["kind"],"cell");
                assert!(self.owner.data["snapshot"]["rows"].as_array().unwrap().iter().any(|r|r["key"]==t["row"]));
                assert!(self.owner.data["snapshot"]["columns"].as_array().unwrap().iter().any(|c|c["key"]==t["column"]));t
            },
            "clear_selection"=>Value::Null,
            _=>panic!("nonselection owner action"),
        };
        let sel=&mut self.owner.data["leaf_view"]["selection"];
        assert_ne!(sel["target"],target);
        sel["target"]=target;sel["epoch"]=json!(sel["epoch"].as_u64().unwrap().checked_add(1).unwrap());
        self.owner.revision=self.owner.revision.checked_add(1).unwrap();self.owner.applies+=1;
    }
}
impl Drop for LiveFixtureBorrow<'_>{fn drop(&mut self){assert!(self.owner.borrowed);self.owner.borrowed=false}}
fn with_detached(mut v:Value,detached:&Value)->Value{
    for (k,x) in detached.as_object().unwrap(){v[k]=x.clone()}v
}
fn live_load(events:&Events,index:usize)->Token{
    let e=events.0.lock().unwrap();assert_eq!(e.len(),index+1);
    assert_eq!((&e[index].0[..],&e[index].1[..]),("Grid","table_detail_tree_v2_load"));
    let v:Value=serde_json::from_str(&e[index].2).unwrap();assert_eq!(v["version"],2);
    assert_eq!(v.as_object().unwrap().len(),2);serde_json::from_value(v["token"].clone()).unwrap()
}
fn live_leaf_event(events:&Events,index:usize)->Value{
    let e=events.0.lock().unwrap();assert_eq!(e.len(),index+1);
    assert_eq!((&e[index].0[..],&e[index].1[..]),("Grid","table_detail_tree_leaf_offer"));
    let v:Value=serde_json::from_str(&e[index].2).unwrap();assert_eq!(v["version"],2);
    assert_eq!(v.as_object().unwrap().len(),2);v["receipt"].clone()
}
fn live_ack_read(h:&RuneHost,scope:&Scope,witness:Option<&Value>){
    let t=live_family(h,scope)["terminal"].clone();assert_eq!(t["kind"],"read");
    let mut v=json!({"kind":"ack","terminal":t});if let Some(w)=witness{v["witness"]=w.clone()}
    live_status(h,v)
}
fn live_mount(h:&RuneHost,scope:&Scope,k:&Token,detached:&Value,w:&Value)->Publication{
    live_status(h,json!({"kind":"begin_read","token":k}));
    live_status(h,json!({"kind":"returned","token":k}));
    live_status(h,with_detached(json!({"kind":"resolve","token":k,"witness":w}),detached));
    let staged=live_read(h,json!({"kind":"child","token":k}));assert_eq!(staged["role"],"load_staged");assert_eq!(&staged["witness"],w);
    let p:Publication=serde_json::from_value(staged["publication"].clone()).unwrap();
    live_status(h,json!({"kind":"adopt","publication":p,"witness":w}));
    let current=live_read(h,json!({"kind":"child_current","branch":p.scope,"publication":p,"expected":p.pair}));
    assert_eq!(current["role"],"stable");assert_eq!(&current["witness"],w);
    live_ack_read(h,scope,Some(w));p
}
fn live_leaf_key(rt:&Runtime<WindowState>,p:&Publication,clear:bool)->String{
    rt.state.owner_cell_ui.chooser_native.hits.iter().find_map(|(key,hit)|{
        let Target::DetailTreeLeaf(i)=&hit.marker.target else{return None};
        if &i.publication!=p{return None}
        let yes=match &i.action{
            crate::owner_header::detail_tree_model::LeafAction::ClearSelection=>clear,
            crate::owner_header::detail_tree_model::LeafAction::Select{target}=>!clear&&target.row()=="same",
            _=>false,
        };yes.then(||key.clone())
    }).unwrap_or_else(||panic!("actual current scoped retained leaf marker {:?} clear={clear}",p.scope.path))
}
#[test]
fn c2_live_v2_actual_retained_lazy_owner_selection_clear_nested_sibling_and_ack(){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    // Numeric trace from the actual existing worker/control path only.
    struct ControlTrace;
    impl Drop for ControlTrace{fn drop(&mut self){crate::owner_header::detail_tree_model::C2_CONTROL_TEST_TRACE.store(false,std::sync::atomic::Ordering::SeqCst);}}
    assert!(!crate::owner_header::detail_tree_model::C2_CONTROL_TEST_TRACE.swap(true,std::sync::atomic::Ordering::SeqCst));
    let _trace=ControlTrace;
    // Real retained worker ABI, EventTarget callback, CPU Drawn and native
    // pointer ingress. The source owner data is synthetic; it performs one
    // explicit Apply outside callback. No private synthetic ingress.
    let events=Events::default();let host=RuneHost::start(Some(event),(&events as *const Events).cast_mut().cast()).unwrap();
    let size=(720.,760.);let scale=1.5;
    let mut tree:crate::UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let keys:Vec<_>=["a","b","c"].into_iter().map(str::to_owned).collect();
    let snapshot=owner::Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),selection:Selection::Clear,sort:None};
    let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot})).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();
    let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    client.owner_cell_native_scope(native).unwrap();
    let expected=BodyStamp::from(host.owner_cell_read("Grid".into()).unwrap().0.stamp);
    host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
    let scope:Scope=serde_json::from_value(root_read(&host)["scope"].clone()).unwrap();
    host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header("Master",keys.len(),false),body:Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
        snapshot:Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
    let installed=root_read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
    host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
    let enable=json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a"),relation("b"),relation("c")]});
    assert!(matches!(live_exchange(&host,enable.clone()),Err(crate::UNSUPPORTED)));
    let snap=client.snapshot(None).unwrap().unwrap();
    let mut ui=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(false),false);
    ui.owner_cell_ui.native(Some(native));
    let mut app=rune::AppSpec::without_init("Neutral C2 live selection",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(ui).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);require_ready(&mut rt,&mut frame,"live v2 root actual",false);
    live_status(&host,enable);observe(&mut rt,&mut frame);
    assert!(host.owner_header_exchange(crate::owner_header_wire::parse(&envelope(json!({"kind":"state","scope":scope}))).unwrap()).is_err());
    let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
    let click=|rt:&mut Runtime<WindowState>,marker:&str,seq:&mut u64|{
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(marker)).unwrap_or_else(||panic!("missing {marker}"));
        assert!(same_aperture(e.rect,e.visible),"cropped {marker} {:?} {:?}",e.rect,e.visible);
        assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(marker),"no actual Drawn {marker}");
        let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];*seq+=1;
        let down=packet(2,*seq,p,0);let (tag,_)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
        *seq+=1;let up=packet(3,*seq,p,1);let (tag,_)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
        *seq+=1;let mut release=packet(5,*seq,[0.,0.],0);release.origin=2;release.button=0;
        let (tag,_)=ingress.borrow_mut().packet(rt,&release).unwrap();
        let _=crate::gui::data_nav::owner_cell::input(rt,&release,"",scale,tag);
    };
    let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
    let blank=Value::Null;let target=json!({"kind":"cell","row":"same","column":"i:1"});
    let a0=live_detached("Child A",vec![relation("same")],blank.clone(),1);
    let b0=live_detached("Child B",vec![],blank.clone(),1);
    let g0=live_detached("Grandchild",vec![],blank.clone(),1);
    let mut oa=LiveFixtureOwner::new(a0.clone(),11);let mut ob=LiveFixtureOwner::new(b0.clone(),12);let mut og=LiveFixtureOwner::new(g0.clone(),13);
    let wa=oa.observe();let wb=ob.observe();let wg=og.observe();
    click(&mut rt,&key(&root,"a"),&mut seq);let a=live_load(&events,0);
    let pa=live_mount(&host,&scope,&a,&a0,&wa);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"b"),&mut seq);let b=live_load(&events,1);
    let pb=live_mount(&host,&scope,&b,&b0,&wb);observe(&mut rt,&mut frame);
    assert_ne!(pa.scope,pb.scope);
    // A mismatched same-witness mount adoption cannot be corrected/replayed;
    // exact staged private read-only discard remains possible.
    click(&mut rt,&key(&root,"c"),&mut seq);let c=live_load(&events,2);
    live_status(&host,json!({"kind":"begin_read","token":c}));live_status(&host,json!({"kind":"returned","token":c}));
    let wc=live_observation(14,1);live_status(&host,with_detached(json!({"kind":"resolve","token":c,"witness":wc}),&b0));
    let pc=live_read(&host,json!({"kind":"child","token":c}))["publication"].clone();
    assert!(live_exchange(&host,json!({"kind":"adopt","publication":pc,"witness":live_observation(14,2)})).is_err());
    assert!(live_exchange(&host,json!({"kind":"adopt","publication":pc,"witness":wc})).is_err());
    live_status(&host,json!({"kind":"discard","publication":pc}));live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    let commit=|rt:&mut Runtime<WindowState>,frame:&mut u64,r:&Value,source:&mut LiveFixtureOwner,expected_after:&Value,id:u64|{
        let prior_w=source.observe();let mut owner_borrow=source.begin(id);let before=owner_borrow.read();
        let st=||live_read(&host,json!({"kind":"leaf_state","receipt":r}));
        let delivered=st();assert_eq!(delivered["debt"]["phase"],"delivered");assert_eq!(delivered["witness"],prior_w);assert!(delivered["borrow"].is_null());
        live_status(&host,with_detached(json!({"kind":"leaf_begin","receipt":r,"witness":prior_w,"borrow":id}),&before));
        let borrowed=st();assert_eq!(borrowed["debt"]["phase"],"borrowed");assert_eq!(borrowed["borrow"],id);assert_eq!(borrowed["witness"],prior_w);
        owner_borrow.apply(r); // exactly one actual local synthetic owner mutation
        live_status(&host,json!({"kind":"leaf_effect","receipt":r,"effect":"committed","borrow":id}));
        let after=owner_borrow.read();assert_eq!(&after,expected_after);
        drop(owner_borrow);let post_w=source.observe(); // natural return, independent observational witness
        live_status(&host,json!({"kind":"leaf_returned","receipt":r,"witness":post_w,"borrow":id}));
        live_status(&host,with_detached(json!({"kind":"leaf_resolve","receipt":r,"effect":"committed","witness":post_w,"borrow":id}),&after));
        let staged=live_read(&host,json!({"kind":"leaf_child","receipt":r}));assert_eq!(staged["role"],"staged");assert_eq!(staged["leaf_view"],after["leaf_view"]);
        let staged_state=st();assert_eq!(staged_state["debt"]["phase"],"staged");assert_eq!(staged_state["witness"],post_w);
        observe(rt,frame);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(_))));
        let origin=rt.state.snapshot.stamp;
        live_status(&host,json!({"kind":"leaf_adopt","receipt":r,"actual":staged["pair"],"witness":post_w,"borrow":id}));
        let adopted=live_read(&host,json!({"kind":"leaf_child","receipt":r}));
        assert_eq!(adopted["role"],"adopted_await_ack");assert_eq!(adopted["pair"],staged["pair"]);
        observe(rt,frame);
        // Selection-only content and placement were independently compared;
        // the real retained geometry revision must not self-retire the receipt.
        assert_eq!(rt.state.snapshot.stamp.geometry_revision,origin.geometry_revision);
        let terminal=st()["terminal"].clone();assert_eq!(terminal["outcome"],"committed");
        let ack=json!({"kind":"ack","terminal":{"kind":"leaf","leaf":terminal},"witness":post_w,"borrow":id});
        live_status(&host,ack.clone());live_status(&host,ack.clone());
        let settled=st();assert_eq!(settled["last_ack"]["outcome"],"committed");assert_eq!(settled["borrow"],id);
        observe(rt,frame);
        (serde_json::from_value::<PairStamp>(terminal["actual"].clone()).unwrap(),ack)
    };
    let ka=live_leaf_key(&rt,&pa,false);let hit=rt.state.owner_cell_ui.chooser_native.hits.get(&ka).unwrap().clone();
    let pt=[hit.rect[0]+hit.rect[2]*0.5,hit.rect[1]+hit.rect[3]*0.5];let(_,old_drawn,_)=current(&rt,&hit.marker,pt).unwrap();
    let Target::DetailTreeLeaf(old)=hit.marker.target else{panic!("leaf marker")};
    let old_origin=rt.state.snapshot.stamp;let mut foreign=old.clone();foreign.publication=pb.clone();
    assert_eq!(client.c2_leaf_select(scope.clone(),old_origin,old_drawn,foreign,1,1,1),Err(crate::STALE));
    click(&mut rt,&ka,&mut seq);let ar=live_leaf_event(&events,3);
    let a1=live_detached("Child A",vec![relation("same")],target.clone(),2);let (a_pair,a_ack)=commit(&mut rt,&mut frame,&ar,&mut oa,&a1,1);
    assert_eq!(client.c2_leaf_select(scope.clone(),old_origin,old_drawn,old,1,1,1),Err(crate::STALE));
    let untouched=live_read(&host,json!({"kind":"child_current","branch":pb.scope,"publication":pb,"expected":pb.pair}));
    assert!(untouched["leaf_view"]["selection"]["target"].is_null());
    let b_key=live_leaf_key(&rt,&pb,false);click(&mut rt,&b_key,&mut seq);let br=live_leaf_event(&events,4);
    // Exact historical ACK cannot release this newer delivered sibling debt.
    live_status(&host,a_ack);assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":br}))["debt"]["phase"],"delivered");
    let b1=live_detached("Child B",vec![],target.clone(),2);let (b_pair,b_ack)=commit(&mut rt,&mut frame,&br,&mut ob,&b1,2);
    let akey=branch_key(&rt,&pa);
    click(&mut rt,&key(&akey,"same"),&mut seq);let g=live_load(&events,5);
    assert_eq!(g.parent,Parent::Branch(pa.scope.clone()));assert_eq!(g.parent_pair,a_pair);
    // Prior exact leaf history remains readable during a NEW actual read
    // debt (no active leaf Tx); historical ACK must leave that read pending.
    assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":br}))["last_ack"]["outcome"],"committed");
    live_status(&host,b_ack.clone());
    let read_pending=live_family(&host,&scope);
    assert_eq!(read_pending["debt"]["kind"],"read");assert_eq!(read_pending["debt"]["read"]["token"],json!(g));
    let pg=live_mount(&host,&scope,&g,&g0,&wg);observe(&mut rt,&mut frame);
    // New read ACK is now visible family chronology, but last leaf
    // history survives separately under its prospectively reserved bound.
    assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":br}))["last_ack"]["outcome"],"committed");
    live_status(&host,b_ack.clone());
    // While a child has a descendant, its selection writer is not active.
    assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(i)if i.publication==pa)));
    let gkey=live_leaf_key(&rt,&pg,false);click(&mut rt,&gkey,&mut seq);let gr=live_leaf_event(&events,6);
    live_status(&host,b_ack);assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":gr}))["debt"]["phase"],"delivered");
    let g1=live_detached("Grandchild",vec![],target.clone(),2);let (g_pair,g_ack)=commit(&mut rt,&mut frame,&gr,&mut og,&g1,3);
    let g_read=live_read(&host,json!({"kind":"child_current","branch":pg.scope,"publication":pg,"expected":g_pair}));
    assert_eq!(g_read["leaf_view"]["selection"]["target"],target);
    click(&mut rt,&key(&akey,"same"),&mut seq);
    let collapsed=live_family(&host,&scope)["terminal"].clone();assert_eq!(collapsed["read"]["actual"],json!(g_pair));live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    // The mount is retired and a newer actual collapse ACK is visible, but
    // the exact old leaf readback/ACK is still observational, never remount.
    assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":gr}))["last_ack"]["outcome"],"committed");
    live_status(&host,g_ack.clone());
    let clear=live_leaf_key(&rt,&pb,true);click(&mut rt,&clear,&mut seq);let cr=live_leaf_event(&events,7);
    live_status(&host,g_ack);assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":cr}))["debt"]["phase"],"delivered");
    assert_eq!(cr["action"]["kind"],"clear_selection");
    let b2=live_detached("Child B",vec![],blank.clone(),3);let (clear_pair,_)=commit(&mut rt,&mut frame,&cr,&mut ob,&b2,4);let wb3=ob.observe();
    assert_ne!(b_pair,clear_pair);
    let selected_a=live_read(&host,json!({"kind":"child_current","branch":pa.scope,"publication":pa,"expected":a_pair}));
    assert_eq!(selected_a["leaf_view"]["selection"]["target"],target);
    // A real posted known-no-call decline for a current B selection makes
    // no source Apply and leaves the private current pair unchanged.
    let key_b=live_leaf_key(&rt,&pb,false);click(&mut rt,&key_b,&mut seq);let dr=live_leaf_event(&events,8);
    // Meaningful foreign Down after the actual canonical release, with
    // same native root lease. No positive claim may be spent from this receipt.
    // A transient local projection loss is not a worker release. Reconcile
    // the actual local tree without its projection, retaining worker custody.
    let projection=rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="Grid").unwrap().owner_detail_tree_view.take().unwrap();
    super::super::super::super::detail_tree::reconcile(&mut rt.state,false);
    assert!(rt.state.snapshot.tree.children.iter().find(|n|n.name=="Grid").unwrap().owner_detail_tree_view.is_none());
    assert!(super::super::super::super::c2_live_edge_needed(&rt));
    assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":dr}))["debt"]["phase"],"delivered");
    seq+=1;let foreign_down=packet(2,seq,[2.,2.],0);let (tag,_)=ingress.borrow_mut().packet(&mut rt,&foreign_down).unwrap();
    let _=crate::gui::data_nav::owner_cell::input(&mut rt,&foreign_down,"",scale,tag);
    seq+=1;let foreign_up=packet(3,seq,[2.,2.],1);let (tag,_)=ingress.borrow_mut().packet(&mut rt,&foreign_up).unwrap();
    let _=crate::gui::data_nav::owner_cell::input(&mut rt,&foreign_up,"",scale,tag);
    // Restore only local presentation. Native worker receipt/lease and
    // actual owner source are unchanged, but positive admission is retired.
    rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="Grid").unwrap().owner_detail_tree_view=Some(projection);
    super::super::super::super::detail_tree::reconcile(&mut rt.state,false);
    let local=ob.begin(5);let prior=local.read();
    assert!(matches!(live_exchange(&host,with_detached(json!({"kind":"leaf_begin","receipt":dr,"witness":wb3,"borrow":5}),&prior)),Err(crate::STALE)));
    let still_delivered=live_read(&host,json!({"kind":"leaf_state","receipt":dr}));
    assert_eq!(still_delivered["debt"]["phase"],"delivered");assert!(still_delivered["terminal"].is_null()&&still_delivered["borrow"].is_null());assert_eq!(still_delivered["witness"],wb3);
    drop(local);assert_eq!(ob.observe(),wb3);assert_eq!(ob.current(),&b2);
    live_status(&host,with_detached(json!({"kind":"leaf_pre_effect_decline","receipt":dr,"witness":ob.observe()}),ob.current()));
    let cancelled=live_read(&host,json!({"kind":"leaf_state","receipt":dr}));assert_eq!(cancelled["terminal"]["outcome"],"cancelled");
    assert!(cancelled["borrow"].is_null());
    live_status(&host,json!({"kind":"ack","terminal":{"kind":"leaf","leaf":cancelled["terminal"]},"witness":wb3}));
    assert_eq!(oa.applies+ob.applies+og.applies,4);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"b"),&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"a"),&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    let state=live_family(&host,&scope);assert!(state["mounted"].as_array().unwrap().is_empty());
    live_status(&host,json!({"kind":"disable","scope":scope,"registry":state["registry"]}));
    assert_eq!(live_family(&host,&scope)["enabled"],false);
    assert_eq!(root_read(&host)["actual"],json!(pair));assert_eq!(events.0.lock().unwrap().len(),9);
    // A new actual renderer frame and fresh registry/occurrence are required
    // even when the root pair remains unchanged. Test real geometry change
    // before a marker and after a committed owner effect while borrowed.
    observe(&mut rt,&mut frame);require_ready(&mut rt,&mut frame,"live v2 new registry actual",false);
    live_status(&host,json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a")]}));observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"a"),&mut seq);let anew=live_load(&events,9);
    let new0=live_detached("Fresh child",vec![],Value::Null,1);let mut fresh=LiveFixtureOwner::new(new0.clone(),21);let new_capture=fresh.observe();
    let newp=live_mount(&host,&scope,&anew,&new0,&new_capture);observe(&mut rt,&mut frame);
    assert_ne!(pa.scope,newp.scope);
    let mark=live_leaf_key(&rt,&newp,false);let hit=rt.state.owner_cell_ui.chooser_native.hits.get(&mark).unwrap().clone();
    let pt=[hit.rect[0]+hit.rect[2]*0.5,hit.rect[1]+hit.rect[3]*0.5];let(_,drawn,_)=current(&rt,&hit.marker,pt).unwrap();
    let Target::DetailTreeLeaf(intent)=hit.marker.target else{panic!("new actual leaf marker")};
    let old_origin=rt.state.snapshot.stamp;let mut foreign_drawn=drawn;foreign_drawn.lease.session+=1;
    assert_eq!(client.c2_leaf_select(scope.clone(),old_origin,foreign_drawn,intent.clone(),1,1,1),Err(crate::STALE));
    let mut new_native=rt.state.owner_cell_ui.native_scope().unwrap();new_native.geometry_epoch+=1;
    client.owner_cell_native_scope(new_native).unwrap();rt.state.owner_cell_ui.native(Some(new_native));
    assert_eq!(client.c2_leaf_select(scope.clone(),old_origin,drawn,intent,1,1,1),Err(crate::STALE));
    assert_eq!(events.0.lock().unwrap().len(),10);
    observe(&mut rt,&mut frame);let mark=live_leaf_key(&rt,&newp,false);
    click(&mut rt,&mark,&mut seq);let rr=live_leaf_event(&events,10);
    let mut custody=fresh.begin(6);let before=custody.read();
    live_status(&host,with_detached(json!({"kind":"leaf_begin","receipt":rr,"witness":new_capture,"borrow":6}),&before));
    custody.apply(&rr);
    live_status(&host,json!({"kind":"leaf_effect","receipt":rr,"effect":"committed","borrow":6}));
    let after=custody.read();assert_eq!(after["leaf_view"]["selection"]["target"],target);
    // Actual native scope geometry changes while the exact borrowed source
    // effect is known. Neither returned/adopt nor retry may invent success.
    let mut changed_native=rt.state.owner_cell_ui.native_scope().unwrap();changed_native.geometry_epoch+=1;
    client.owner_cell_native_scope(changed_native).unwrap();rt.state.owner_cell_ui.native(Some(changed_native));
    drop(custody);let next_w=fresh.observe();
    assert!(live_exchange(&host,json!({"kind":"leaf_returned","receipt":rr,"witness":next_w,"borrow":6})).is_err());
    let held=live_read(&host,json!({"kind":"leaf_state","receipt":rr}));
    assert_eq!(held["debt"]["phase"],"uncertain");assert!(held["terminal"].is_null()&&held["last_ack"].is_null());
    assert!(live_exchange(&host,with_detached(json!({"kind":"leaf_begin","receipt":rr,"witness":new_capture,"borrow":7}),&new0)).is_err());
    assert_eq!(oa.applies+ob.applies+og.applies+fresh.applies,5);assert_eq!(events.0.lock().unwrap().len(),11);
    // This final fixture branch intentionally retains unknown custody and
    // must not be described as a successfully released owner transaction.
}

// Real C2 V2 retained child frame regression. Synthetic owner rows only;
// actual native lazy load, typed read/adopt/ACK, actual measured retained
// frames and strict marker ledger. No actual HWND or business-data claim.
fn layout_detached(label:&str,widths:&[f32],keys:&[&str],relations:Vec<Value>)->Value{
    let mut d=live_detached(label,relations,Value::Null,1);
    let mut headers=Vec::new();let mut columns=Vec::new();let mut order=Vec::new();
    for (i,w) in widths.iter().enumerate(){
        let key=format!("i:{}",i+1);let caption=format!("{label} {}",i+1);
        let mut h=d["header"]["columns"][0].clone();h["key"]=json!(key);h["caption"]=json!(caption);h["width_dip"]=json!(w);headers.push(h);
        let mut c=d["snapshot"]["columns"][0].clone();c["key"]=json!(key);c["label"]=json!(caption);c["width"]=json!(w);columns.push(c);order.push(key);
    }
    d["header"]["columns"]=json!(headers);d["header"]["visible_order"]=json!(order);d["header"]["source_total"]=json!(keys.len());
    d["snapshot"]["columns"]=json!(columns);
    d["snapshot"]["rows"]=json!(keys.iter().map(|k|json!({"key":k,"cells":vec![label;widths.len()]})).collect::<Vec<_>>());d
}
fn actual_element(rt:&Runtime<WindowState>,key:&str)->rune::ElementInfo{
    let mut it=rt.elements().into_iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
    let e=it.next().unwrap_or_else(||panic!("actual live child element {key}"));assert!(it.next().is_none());e
}
fn physical_edges(r:[f32;4],scale:f32)->[f32;4]{
    [r[0],r[1],r[0]+r[2],r[1]+r[3]].map(|x|(x*scale+0.5).floor())
}
fn child_cell_key(branch:&str,row:usize,column:usize)->String{
    rune_kit_core::headless::table::table_cell_key(branch,rune_kit_core::headless::table::CellCoord::new(row,column))
}
// Actual physical scissor, converted exactly as RuntimeCore.elements does.
// Keep finite, positive, closed edges; never substitute a rounded box,
// tolerance or an open sentinel for the independently observed aperture.
fn actual_clip_points(rt:&Runtime<WindowState>,e:&rune::ElementInfo,scale:f32)->[f32;4]{
    assert!(scale.is_finite()&&scale>0.);
    let idx=rt.core().node_index(&e.path).unwrap();
    let px=rt.core().presented_node_clip_px(idx,e.rect[1]);
    assert!(px.iter().all(|x|x.is_finite()&&x.abs()<9e5)&&px[0]<px[2]&&px[1]<px[3]);
    px.map(|x|x/scale)
}
fn exact_edges(r:[f32;4])->[f32;4]{[r[0],r[1],r[0]+r[2],r[1]+r[3]]}
fn intersect_edges(a:[f32;4],b:[f32;4])->[f32;4]{[a[0].max(b[0]),a[1].max(b[1]),a[2].min(b[2]),a[3].min(b[3])]}
fn assert_exact_clip_covers(rt:&Runtime<WindowState>,e:&rune::ElementInfo,scale:f32){
    let clip=actual_clip_points(rt,e,scale);let r=exact_edges(e.rect);
    assert!(r.iter().all(|v|v.is_finite())&&r[0]<r[2]&&r[1]<r[3]);
    assert_eq!(intersect_edges(r,clip),r,"actual exact child scissor rect={:?} clip={clip:?}",e.rect);
}
fn assert_v2_inner_frame(rt:&Runtime<WindowState>,publication:&Publication,scale:f32)->String{
    let key=branch_key(rt,publication);let panel=actual_element(rt,&format!("{key}-detail-panel"));let inner=actual_element(rt,&key);
    let outer=physical_edges(panel.rect,scale);let inside=physical_edges(inner.rect,scale);
    // Integer edge conversion is solely a structural layout-report
    // comparison, not the actual fractional scissor or marker oracle.
    // Fixed authored OUTER panel height, exact real measured layout edges.
    assert_eq!(outer[3]-outer[1],(184.*scale+0.5).floor());
    // The actual OUTER edges have already snapped; don't re-round an
    // authored offset from a rounded parent's point. At 144 DPI a real
    // 1 DIP edge can occupy exactly one or two pixels, at 192 exactly two.
    // This measures layout band width only; full hit proof remains exact.
    let edge=[inside[0]-outer[0],inside[1]-outer[1],outer[2]-inside[2],outer[3]-inside[3]];
    assert!(edge.iter().all(|v|*v==scale.floor()||*v==scale.ceil()),"actual structural edge {key} scale={scale} panel={:?} inner={:?}",panel.rect,inner.rect);
    assert!(inside[0]>outer[0]&&inside[1]>outer[1]&&inside[2]<outer[2]&&inside[3]<outer[3]);
    assert!(in_subtree(&panel.path,&inner.path));
    let viewport=actual_element(rt,&format!("{key}-viewport"));let header=actual_element(rt,&format!("{key}-header"));
    let ve=exact_edges(viewport.rect);let ie=exact_edges(inner.rect);let he=exact_edges(header.rect);
    assert_eq!(ve[0],ie[0]);assert!(ve[2]<=ie[2]&&ve[3]<=ie[3]);assert_eq!(he[0],ve[0]);
    let content=actual_element(rt,&format!("{key}-content"));let c=rt.core();
    let ri=c.node_index(&inner.path).unwrap();let vi=c.node_index(&viewport.path).unwrap();let ci=c.node_index(&content.path).unwrap();
    assert!(inner.clips&&viewport.clips&&!content.clips&&in_subtree(&inner.path,&viewport.path)&&c.tree.node(ci).parent()==Some(vi));
    assert!(c.tree.node(ri).vis_flags.no_pixel_snap()&&c.paint.inh_scratch[ri].snap_off());
    assert!(!c.tree.node(vi).vis_flags.no_pixel_snap()&&c.paint.inh_scratch[vi].snap_off()&&c.paint.inh_scratch[ci].snap_off());
    // The real root and viewport each clips its immediate content, as a
    // true intersection with its own already materialized parent clip.
    // A nested panel can be genuinely cut by its parent's viewport.
    let root_in=actual_clip_points(rt,&inner,scale);
    let vp_in=actual_clip_points(rt,&viewport,scale);let content_in=actual_clip_points(rt,&content,scale);
    assert_eq!(vp_in,intersect_edges(root_in,ie),"actual exact child root clip parent={root_in:?} inner={ie:?}");
    assert_eq!(content_in,intersect_edges(vp_in,ve),"actual exact child viewport clip parent={vp_in:?} viewport={ve:?}");
    key
}
fn assert_actual_leaf_marker(rt:&Runtime<WindowState>,key:&str,publication:&Publication,scale:f32){
    let e=actual_element(rt,key);assert!(same_aperture(e.rect,e.visible),"actual full leaf {key} {:?} {:?}",e.rect,e.visible);
    assert_exact_clip_covers(rt,&e,scale);
    let idx=rt.core().node_index(&e.path).unwrap();assert!(rt.core().paint.inh_scratch[idx].snap_off());
    let h=rt.state.owner_cell_ui.chooser_native.hits.get(key).unwrap_or_else(||panic!("actual current leaf {key}"));
    assert!(matches!(&h.marker.target,Target::DetailTreeLeaf(i)if i.publication==*publication));
    let point=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];assert!(current(rt,&h.marker,point).is_some());
}
// Pure exact physical proof oracle: no raw fractional/one-pixel crop or
// expansion accepted just because logical rounding could conceal it.
fn assert_root120_canonical_top_oracle(){
    let scale=1.25;let viewport=[28.,26.,675.,717.];let rect=[28.,26.,675.,52.];
    let clip=[35.,33.,879.,929.];let band=c2_clip_intersection(rect,c2_physical_aperture(viewport,scale,clip).unwrap());
    let snap=Some(([32.5,97.5],[33.,98.]));
    assert!(c2_canonical_header_top(rect,viewport,scale,clip,clip,band,snap));
    for side in 0..4{for delta in [-1.,-0.25,0.25,1.]{
        let mut wrong=clip;wrong[side]+=delta;
        assert!(!c2_canonical_header_top(rect,viewport,scale,wrong,clip,band,snap));
        assert!(!c2_canonical_header_top(rect,viewport,scale,clip,wrong,band,snap));
    }}
    assert!(!c2_canonical_header_top(rect,viewport,scale,clip,clip,band,None));
    for y in [32.75,33.25,34.]{assert!(!c2_canonical_header_top(rect,viewport,scale,clip,clip,band,Some(([32.5,97.5],[y,98.]))));}
    assert!(!c2_canonical_header_top(rect,viewport,scale,clip,clip,band,Some(([32.5,97.], [33.,98.]))));
    let mut wrong=band;wrong[3]-=0.25;assert!(!c2_canonical_header_top(rect,viewport,scale,clip,clip,wrong,snap));
    let mut wrong=rect;wrong[1]-=0.25;assert!(!c2_canonical_header_top(wrong,viewport,scale,clip,clip,band,snap));
    let mut wrong=rect;wrong[3]-=1.;assert!(!c2_canonical_header_top(wrong,viewport,scale,clip,clip,band,snap));
}

// A fresh real owner root before any C2 mount at a measured 120-DPI
// quarter-pixel header phase. If another unchanged root whole guard
// observes a genuine crop, require rejection rather than bypass it.
fn actual_root120_phase(offset:f32,expected_phase:f32){
    let scale=1.25;let size=(720.,760.);let events=Events::default();
    let host=RuneHost::start(Some(event),(&events as *const Events).cast_mut().cast()).unwrap();
    let mut tree:crate::UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"none","x":0.,"y":offset,"w":size.0,"h":758.,"data_nav":{"empty_view":true}},
            {"kind":"rect","name":"PhaseCover","x":0.,"y":0.,"w":720.,"h":160.,"fill":"#884422","visible":false}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();host.change(move |s|{s.replace_tree(tree);Ok(())}).unwrap();
    let keys=vec!["a".to_owned()];
    let snap=owner::Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),selection:Selection::Clear,sort:None};
    let v=host.change_content(move |s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:snap})).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();
    let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    client.owner_cell_native_scope(native).unwrap();
    let expected=BodyStamp::from(host.owner_cell_read("Grid".into()).unwrap().0.stamp);
    host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
    let scope:Scope=serde_json::from_value(root_read(&host)["scope"].clone()).unwrap();
    host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header("Master",keys.len(),false),body:Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
        snapshot:Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
    let installed=root_read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
    host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
    let snap=client.snapshot(None).unwrap().unwrap();let mut ui=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(false),false);ui.owner_cell_ui.native(Some(native));
    let mut app=rune::AppSpec::without_init("C2 root exact quarter phase",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(ui).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);
    // observe already issued the earlier actual frames. New paint and
    // exactly one C2 observation from this frame, never replay readiness.
    paint(&mut rt,&mut frame);let changed=crate::gui::data_nav::owner_cell::after_drawn(&mut rt);
    let readiness=!changed&&c2_capability_after_drawn(&rt,frame);
    let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");let root_vp=format!("{root}-viewport");let stack=format!("{root}-chrome-stack");
    let h=actual_element(&rt,&stack);let vp=actual_element(&rt,&root_vp);
    let y=h.rect[1]*scale;assert_eq!(y.fract(),expected_phase,"actual physical root header phase at intended root offset={offset}");
    assert_eq!(h.rect[1],vp.rect[1]);assert_eq!(h.rect[3],ROW_H+FILTER_H);
    let elements=rt.elements();let pos=band_paint_positions(&rt);
    let corner=format!("{root}-column-chooser");let status=format!("{root}-filter-status");
    let old_whole=[&corner,&status,&root_vp].into_iter().all(|k|c2_whole(&rt,&elements,&pos,k).is_some());
    let band_ok=c2_header_band(&rt,&elements,&pos,&stack,&vp);
    let enable=json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a")]});
    if old_whole{
        assert!(band_ok&&readiness,"actual whole root canonical header readiness phase {expected_phase}");
    }else{
        assert!(expected_phase<0.5,"inward root ancestor top only at complementary phases");
        assert!([&corner,&status,&root_vp].into_iter().any(|key|{let e=actual_element(&rt,key);!same_aperture(e.rect,e.visible)}),"actual other root full-aperture crop required");
        assert!(!readiness);assert!(matches!(live_exchange(&host,enable.clone()),Err(crate::UNSUPPORTED)));
        assert!(events.0.lock().unwrap().is_empty());assert_eq!(live_family(&host,&scope)["enabled"],false);
    }
    if readiness{
        // Genuine pre-Enable opaque root cover via the ordinary host
        // presentation. A fresh actual rooted observation must deny, and
        // the exact disabled root can neither Enable nor invoke an owner.
        host.change(|s|{s.node("PhaseCover",false)?.visible=true;Ok(())}).unwrap();observe(&mut rt,&mut frame);
        paint(&mut rt,&mut frame);let changed=crate::gui::data_nav::owner_cell::after_drawn(&mut rt);
        let covered_ready=!changed&&c2_capability_after_drawn(&rt,frame);
        let cover=actual_element(&rt,&crate::gui::view::node_key(rt.state.snapshot.stamp,"PhaseCover"));
        let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
        let c=actual_element(&rt,&format!("{root}-column-chooser"));let p=[c.rect[0]+c.rect[2]*0.5,c.rect[1]+c.rect[3]*0.5];
        assert!(cover.visible[2]>0.&&cover.visible[3]>0.&&rt.elements_at_with(p[0],p[1],Pick::new().transparent(true)).first().is_some_and(|top|in_subtree(&cover.path,top.path())));
        assert!(!covered_ready&&c2_whole(&rt,&rt.elements(),&band_paint_positions(&rt),&format!("{root}-column-chooser")).is_none());
        assert!(matches!(live_exchange(&host,enable.clone()),Err(crate::UNSUPPORTED)));assert!(events.0.lock().unwrap().is_empty());
        host.change(|s|{s.node("PhaseCover",false)?.visible=false;Ok(())}).unwrap();observe(&mut rt,&mut frame);
        // Further actual frames only while a specifically measured exiting
        // cover remains, exactly like require_ready; no unseen retry.
        let mut reopened=false;
        for attempt in 0..30{
            paint(&mut rt,&mut frame);let changed=crate::gui::data_nav::owner_cell::after_drawn(&mut rt);
            if !changed&&c2_capability_after_drawn(&rt,frame){reopened=true;break}
            let ck=crate::gui::view::node_key(rt.state.snapshot.stamp,"PhaseCover");
            assert!(attempt<29&&rt.elements().iter().any(|e|e.exiting&&e.key.as_deref()==Some(ck.as_str())&&e.visible[2]>0.&&e.visible[3]>0.),"actual cover removed but fresh root readiness absent");
        }
        assert!(reopened);
        let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");let vp=actual_element(&rt,&format!("{root}-viewport"));
        let h=actual_element(&rt,&format!("{root}-chrome-stack"));assert_eq!((h.rect[1]*scale).fract(),expected_phase);
        assert_eq!(h.rect[1],vp.rect[1]);
        live_status(&host,enable);observe(&mut rt,&mut frame);
        let marker=key(&root,"a");let e=actual_element(&rt,&marker);
        let point=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
        let hit=rt.state.owner_cell_ui.chooser_native.hits.get(&marker).unwrap().clone();
        assert!(current(&rt,&hit.marker,point).is_some()&&same_aperture(e.rect,e.visible));
        // Actual C2 target is fully visible and current. Real opaque cover
        // and an outside-viewport point must never invoke its owner event.
        let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
        let drive=|rt:&mut Runtime<WindowState>,p:[f32;2],seq:&mut u64|{
            *seq+=1;let d=packet(2,*seq,p,0);let (tag,_)=ingress.borrow_mut().packet(rt,&d).unwrap();let _=crate::gui::data_nav::owner_cell::input(rt,&d,"",scale,tag);
            *seq+=1;let u=packet(3,*seq,p,1);let (tag,_)=ingress.borrow_mut().packet(rt,&u).unwrap();let _=crate::gui::data_nav::owner_cell::input(rt,&u,"",scale,tag);
            *seq+=1;let mut r=packet(5,*seq,[0.,0.],0);r.origin=2;r.button=0;let (tag,_)=ingress.borrow_mut().packet(rt,&r).unwrap();let _=crate::gui::data_nav::owner_cell::input(rt,&r,"",scale,tag);
        };
        let outside=[vp.rect[0]-1.,point[1]];assert!(current(&rt,&hit.marker,outside).is_none());
        drive(&mut rt,outside,&mut seq);assert!(events.0.lock().unwrap().is_empty());
        rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="PhaseCover").unwrap().visible=true;rt.invalidate();observe(&mut rt,&mut frame);
        let cover=actual_element(&rt,&crate::gui::view::node_key(rt.state.snapshot.stamp,"PhaseCover"));
        assert!(rt.elements_at_with(point[0],point[1],Pick::new().transparent(true)).first().is_some_and(|top|in_subtree(&cover.path,top.path())));
        assert!(current(&rt,&hit.marker,point).is_none()&&!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&marker));
        drive(&mut rt,point,&mut seq);assert!(events.0.lock().unwrap().is_empty());
        rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="PhaseCover").unwrap().visible=false;rt.invalidate();observe(&mut rt,&mut frame);
        let actual=actual_element(&rt,&marker);let point=[actual.rect[0]+actual.rect[2]*0.5,actual.rect[1]+actual.rect[3]*0.5];
        let h=rt.state.owner_cell_ui.chooser_native.hits.get(&marker).unwrap();assert!(current(&rt,&h.marker,point).is_some());
        drive(&mut rt,point,&mut seq);let token=live_load(&events,0);let child=LiveFixtureOwner::new(live_detached("P",vec![],Value::Null,1),91);
        let _=live_mount(&host,&scope,&token,child.current(),&child.observe());observe(&mut rt,&mut frame);
        let actual=actual_element(&rt,&marker);let p=[actual.rect[0]+actual.rect[2]*0.5,actual.rect[1]+actual.rect[3]*0.5];
        drive(&mut rt,p,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        let family=live_family(&host,&scope);assert!(family["mounted"].as_array().unwrap().is_empty());live_status(&host,json!({"kind":"disable","scope":scope,"registry":family["registry"]}));
        assert_eq!(events.0.lock().unwrap().len(),1);assert_eq!(child.applies,0);
    }
    assert_eq!(root_read(&host)["actual"],json!(pair));host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
}

#[test]
fn c2_live_v2_actual_child_inner_frame_two_dpi_both_edges_nested_zero_and_coverage(){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [0.,1.,2.]{assert_eq!(super::super::super::super::detail_tree::v2_panel_inner(w).1,0.);}
    assert_root120_canonical_top_oracle();
    // Known fractional adverse first, then integer/high and quarter DPI.
    for scale in [1.5,2.,1.,1.25]{
        let events=Events::default();let host=RuneHost::start(Some(event),(&events as *const Events).cast_mut().cast()).unwrap();
        let size=(720.,760.);let mut tree:crate::UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}},
                {"kind":"rect","name":"ChildProbeCover","x":40.,"y":350.,"w":100.,"h":80.,"fill":"#884422","visible":false}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let keys:Vec<_>=["a","b","c"].into_iter().map(str::to_owned).collect();
        let snapshot=owner::Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),selection:Selection::Clear,sort:None};
        let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot})).unwrap();
        host.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
        let gui=host.open_embedded_gui().unwrap();let client=gui.client();
        let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
        client.owner_cell_native_scope(native).unwrap();
        let expected=BodyStamp::from(host.owner_cell_read("Grid".into()).unwrap().0.stamp);
        host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
        let scope:Scope=serde_json::from_value(root_read(&host)["scope"].clone()).unwrap();
        host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header("Master",keys.len(),false),body:Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
            snapshot:Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
        let installed=root_read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
        host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
        let snap=client.snapshot(None).unwrap().unwrap();let mut ui=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(false),false);ui.owner_cell_ui.native(Some(native));
        let mut app=rune::AppSpec::without_init("C2 child structural edge",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
        let mut rt=app.with_state(ui).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);require_ready(&mut rt,&mut frame,"live V2 inner frame",false);
        live_status(&host,json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a"),relation("b"),relation("c")]}));observe(&mut rt,&mut frame);
        let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
        let click=|rt:&mut Runtime<WindowState>,marker:&str,seq:&mut u64|{
            let e=actual_element(rt,marker);assert!(same_aperture(e.rect,e.visible)&&rt.state.owner_cell_ui.chooser_native.hits.contains_key(marker));
            let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];*seq+=1;
            let down=packet(2,*seq,p,0);let (tag,_)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
            *seq+=1;let up=packet(3,*seq,p,1);let (tag,_)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
            *seq+=1;let mut release=packet(5,*seq,[0.,0.],0);release.origin=2;release.button=0;
            let (tag,_)=ingress.borrow_mut().packet(rt,&release).unwrap();let _=crate::gui::data_nav::owner_cell::input(rt,&release,"",scale,tag);
        };
        let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");let root_vp=format!("{root}-viewport");
        let av=key(&root,"a");let bv=key(&root,"b");let cv=key(&root,"c");
        let oa=LiveFixtureOwner::new(layout_detached("A",&[120.25,120.],&["same","other"],vec![relation("same")]),31);
        let ob=LiveFixtureOwner::new(layout_detached("B",&[120.,480.,120.,32.],&["same","other"],vec![]),32);
        let og=LiveFixtureOwner::new(layout_detached("G",&[120.],&["same","other"],vec![]),33);
        let oz=LiveFixtureOwner::new(layout_detached("Zero",&[120.],&[],vec![]),34);
        click(&mut rt,&av,&mut seq);let a=live_load(&events,0);let pa=live_mount(&host,&scope,&a,oa.current(),&oa.observe());observe(&mut rt,&mut frame);
        click(&mut rt,&bv,&mut seq);let b=live_load(&events,1);let pb=live_mount(&host,&scope,&b,ob.current(),&ob.observe());observe(&mut rt,&mut frame);
        let ka=assert_v2_inner_frame(&rt,&pa,scale);let kb=assert_v2_inner_frame(&rt,&pb,scale);assert_ne!(ka,kb);
        let ca=child_cell_key(&ka,0,0);let ca2=child_cell_key(&ka,0,1);let left=child_cell_key(&kb,0,0);let right=child_cell_key(&kb,0,2);
        let a_view=actual_element(&rt,&format!("{ka}-viewport"));let b_view=actual_element(&rt,&format!("{kb}-viewport"));
        let first_a=actual_element(&rt,&ca);let second_a=actual_element(&rt,&ca2);let first_b=actual_element(&rt,&left);
        assert_eq!(first_a.rect[0],a_view.rect[0]+24.);assert_eq!(first_a.rect[2],120.25);
        assert_eq!(second_a.rect[0],first_a.rect[0]+first_a.rect[2]);assert_eq!(second_a.rect[2],120.);
        assert_eq!(first_b.rect[0],b_view.rect[0]);assert_eq!(first_b.rect[2],120.);
        // Actual fractional origin from an independently authored source
        // column, not a fake paint offset; same header/body alignment.
        let fractional=second_a.rect[0]*scale;assert!(fractional.fract()!=0.,"actual fractional cell origin scale={scale} rect={:?}",second_a.rect);
        let ah=actual_element(&rt,&format!("{ka}-header"));let elements=rt.elements();
        let mut columns=elements.iter().filter(|e|!e.exiting&&e.role=="columnheader"&&in_subtree(&ah.path,&e.path)&&e.rect[0]==second_a.rect[0]);
        let second_h=columns.next().expect("actual matching fractional header");assert!(columns.next().is_none());
        assert_eq!(second_h.rect[2],second_a.rect[2]);assert!(same_aperture(second_h.rect,second_h.visible));
        assert_actual_leaf_marker(&rt,&ca,&pa,scale);assert_actual_leaf_marker(&rt,&ca2,&pa,scale);assert_actual_leaf_marker(&rt,&left,&pb,scale);
        if scale==1.5{
            // Identical old B's no-gutter fractional screen location, not
            // merely a new positive somewhere else in the panel.
            assert_eq!(first_b.rect,[45.,365.,120.,28.]);
            let idx=rt.core().node_index(&first_b.path).unwrap();let p=rt.core().presented_node_clip_px(idx,first_b.rect[1]);
            assert_eq!(p[0],67.5);
        }
        if scale==1.25||scale==1.5{assert!((b_view.rect[0]*scale).fract()!=0.);}
        // The ordinary root and first-level outer panel remain snapped.
        for key in [&root,&root_vp,&format!("{kb}-detail-panel")]{
            let e=actual_element(&rt,key);let i=rt.core().node_index(&e.path).unwrap();
            assert!(!rt.core().tree.node(i).vis_flags.no_pixel_snap()&&!rt.core().paint.inh_scratch[i].snap_off());
        }
        // Real right crop at zero horizontal offset. The same current row
        // has its left marker admitted, so this isn't a global disable.
        let er=actual_element(&rt,&right);let er_clip=actual_clip_points(&rt,&er,scale);
        assert!(er.visible[2]>0.&&!same_aperture(er.rect,er.visible)&&er.rect[0]<er_clip[2]&&er.rect[0]+er.rect[2]>er_clip[2]);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&right));
        let a_vp=format!("{ka}-viewport");let b_vp=format!("{kb}-viewport");let root_before=rt.scroll_offset_f64(&root_vp).unwrap();let a_before=rt.scroll_offset_f64(&a_vp).unwrap();
        let max=rt.scroll_max_f64(&b_vp).unwrap().0;let shift=max.min(115.);assert!(shift>1.);
        let k=b_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(k,shift,0.);});observe(&mut rt,&mut frame);
        let actual_shift=rt.scroll_offset_f64(&b_vp).unwrap().0;assert!(actual_shift>1.&&actual_shift<120.);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),root_before);assert_eq!(rt.scroll_offset_f64(&a_vp).unwrap(),a_before);
        // Now actual left crop remains a negative. The same formerly
        // right-cropped probe is fully inside the true child viewport;
        // trailing real column reserves space away from any inside bar.
        let el=actual_element(&rt,&left);let el_clip=actual_clip_points(&rt,&el,scale);
        assert!(el.visible[2]>0.&&!same_aperture(el.rect,el.visible)&&el.rect[0]<el_clip[0]&&el.rect[0]+el.rect[2]>el_clip[0]);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&left));
        assert_actual_leaf_marker(&rt,&right,&pb,scale);
        // The actual rightmost boundary cell may meet a genuinely visible
        // inside scrollbar. Require exact full+uncovered admission or exact
        // denial for an observed crop/cover, never assume it is clickable.
        let last=child_cell_key(&kb,0,3);let tail=actual_element(&rt,&last);
        assert!(tail.visible[2]>0.);
        if same_aperture(tail.rect,tail.visible)&&strict_band_uncovered(&rt,&tail,tail.rect,&rt.elements(),&band_paint_positions(&rt)){
            assert_actual_leaf_marker(&rt,&last,&pb,scale);
        }else{assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&last));}
        let k=b_vp.clone();let fractional_shift=shift.min(113.25);rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(k,fractional_shift,0.);});observe(&mut rt,&mut frame);
        let measured_shift=rt.scroll_offset_f64(&b_vp).unwrap().0;assert!(measured_shift>1.&&measured_shift<120.);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),root_before);assert_eq!(rt.scroll_offset_f64(&a_vp).unwrap(),a_before);
        let measured=actual_element(&rt,&left);let measured_clip=actual_clip_points(&rt,&measured,scale);
        assert!(measured.visible[2]>0.&&measured.rect[0]<measured_clip[0]&&measured.rect[0]+measured.rect[2]>measured_clip[0]);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&left));assert_actual_leaf_marker(&rt,&right,&pb,scale);
        let k=b_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(k,0.,0.);});observe(&mut rt,&mut frame);assert_actual_leaf_marker(&rt,&left,&pb,scale);
        // Actual rendered opaque foreign sibling, local test presentation
        // only because active root family forbids host geometry mutation.
        // This can never confer a positive worker scope or source effect.
        rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="ChildProbeCover").unwrap().visible=true;
        rt.invalidate();observe(&mut rt,&mut frame);
        let actual_cover=actual_element(&rt,&crate::gui::view::node_key(rt.state.snapshot.stamp,"ChildProbeCover"));
        let covered=actual_element(&rt,&left);assert!(actual_cover.visible[2]>0.&&actual_cover.visible[3]>0.);
        assert!(actual_cover.visible[0]<covered.rect[0]+covered.rect[2]&&covered.rect[0]<actual_cover.visible[0]+actual_cover.visible[2]&&actual_cover.visible[1]<covered.rect[1]+covered.rect[3]&&covered.rect[1]<actual_cover.visible[1]+actual_cover.visible[3]);
        // Require this exact actual named foreign node to paint above B,
        // with a positive opaque occluder and top pick at the intersection.
        // The existing strict visual and hit denial still run unchanged.
        let positions=band_paint_positions(&rt);let target_idx=rt.core().node_index(&covered.path).unwrap();
        let cover_idx=rt.core().node_index(&actual_cover.path).unwrap();assert!(positions[&cover_idx]>positions[&target_idx]);
        assert!(!in_subtree(&covered.path,&actual_cover.path)&&!in_subtree(&actual_cover.path,&covered.path));
        let r=covered.rect;let edges=[r[0],r[1],r[0]+r[2],r[1]+r[3]];
        assert!(rt.core().drawn_above_node(target_idx,edges).iter().any(|o|o.alpha>0.&&same_aperture(o.rect,actual_cover.visible)));
        let c=actual_cover.visible;let x0=r[0].max(c[0]);let y0=r[1].max(c[1]);let x1=(r[0]+r[2]).min(c[0]+c[2]);let y1=(r[1]+r[3]).min(c[1]+c[3]);
        assert!(x1>x0&&y1>y0);let p=[(x0+x1)*0.5,(y0+y1)*0.5];
        assert!(rt.elements_at_with(p[0],p[1],Pick::new().transparent(true)).first().is_some_and(|top|in_subtree(&actual_cover.path,top.path())));
        assert!(!strict_band_uncovered(&rt,&covered,covered.rect,&rt.elements(),&positions));assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&left));
        rt.state.snapshot.tree.children.iter_mut().find(|n|n.name=="ChildProbeCover").unwrap().visible=false;
        rt.invalidate();observe(&mut rt,&mut frame);assert_actual_leaf_marker(&rt,&left,&pb,scale);
        let root_extent=rt.scroll_max_f64(&root_vp).unwrap();let a_extent=rt.scroll_max_f64(&a_vp).unwrap();
        let grand=key(&ka,"same");click(&mut rt,&grand,&mut seq);let g=live_load(&events,2);assert_eq!(g.parent,Parent::Branch(pa.scope.clone()));
        let pg=live_mount(&host,&scope,&g,og.current(),&og.observe());observe(&mut rt,&mut frame);
        let kg=assert_v2_inner_frame(&rt,&pg,scale);assert_ne!(kg,ka);assert_ne!(kg,kb);
        assert_eq!(rt.scroll_max_f64(&root_vp).unwrap(),root_extent);assert!(rt.scroll_max_f64(&a_vp).unwrap().1>a_extent.1);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(i)if i.publication==pa)));
        let gkey=child_cell_key(&kg,0,0);assert_actual_leaf_marker(&rt,&gkey,&pg,scale);
        let b_before=rt.scroll_offset_f64(&b_vp).unwrap();let k=a_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(k,0.,56.);});observe(&mut rt,&mut frame);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),root_before);assert_eq!(rt.scroll_offset_f64(&b_vp).unwrap(),b_before);assert!(rt.scroll_offset_f64(&a_vp).unwrap().1>40.);
        let k=a_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(k,0.,0.);});observe(&mut rt,&mut frame);
        click(&mut rt,&grand,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&kg))));
        click(&mut rt,&cv,&mut seq);let z=live_load(&events,3);let pz=live_mount(&host,&scope,&z,oz.current(),&oz.observe());observe(&mut rt,&mut frame);
        let kz=assert_v2_inner_frame(&rt,&pz,scale);assert!(actual_element(&rt,&format!("{kz}-header")).visible[3]>0.);
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(i)if i.publication==pz)));
        click(&mut rt,&cv,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        click(&mut rt,&bv,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        // Reopen B through independent real load/read/ACK with enough short
        // rows for a true top scissor crop; the original exact B2 source and
        // nested/zero probes above were unaffected. No provider Apply.
        assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&kb))));
        let ot=LiveFixtureOwner::new(layout_detached("Top",&[120.],&["r0","r1","r2","r3","r4","r5","r6","r7"],vec![]),35);
        click(&mut rt,&bv,&mut seq);let bt=live_load(&events,4);let pt=live_mount(&host,&scope,&bt,ot.current(),&ot.observe());observe(&mut rt,&mut frame);
        let kt=assert_v2_inner_frame(&rt,&pt,scale);assert_ne!(kt,kb);
        let tv=format!("{kt}-viewport");let row0=child_cell_key(&kt,0,0);let row1=child_cell_key(&kt,1,0);let row2=child_cell_key(&kt,2,0);
        assert_actual_leaf_marker(&rt,&row0,&pt,scale);
        let root_scroll=rt.scroll_offset_f64(&root_vp).unwrap();let a_scroll=rt.scroll_offset_f64(&a_vp).unwrap();
        let vertical=rt.scroll_max_f64(&tv).unwrap().1.min(36.);assert!(vertical>28.);
        let v=tv.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(v,0.,vertical);});observe(&mut rt,&mut frame);
        let realized=rt.scroll_offset_f64(&tv).unwrap().1;assert!(realized>28.&&realized<56.);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),root_scroll);assert_eq!(rt.scroll_offset_f64(&a_vp).unwrap(),a_scroll);
        let te=actual_element(&rt,&row0);let clip=actual_clip_points(&rt,&te,scale);
        assert!(te.visible[3]>0.&&te.rect[1]<clip[1]&&te.rect[1]+te.rect[3]>clip[1]&&!same_aperture(te.rect,te.visible));
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&row0));
        // A distinct fully in-scissor cell is physically covered by the
        // sticky column header: real foreign paint and strict denial.
        let under=actual_element(&rt,&row1);let sticky=actual_element(&rt,&format!("{kt}-header"));
        assert!(same_aperture(under.rect,under.visible));
        assert_exact_clip_covers(&rt,&under,scale);
        let er=exact_edges(under.rect);let sr=exact_edges(sticky.visible);
        assert!(er[0]<sr[2]&&er[2]>sr[0]&&er[1]<sr[3]&&er[3]>sr[1]);
        let ui_idx=rt.core().node_index(&under.path).unwrap();let sh_idx=rt.core().node_index(&sticky.path).unwrap();
        let positions=band_paint_positions(&rt);assert!(positions[&sh_idx]>positions[&ui_idx]);
        assert!(!strict_band_uncovered(&rt,&under,under.rect,&rt.elements(),&positions));
        assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&row1));
        assert_actual_leaf_marker(&rt,&row2,&pt,scale);
        let v=tv.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(v,0.,0.);});observe(&mut rt,&mut frame);
        assert_actual_leaf_marker(&rt,&row0,&pt,scale);assert_eq!(ot.applies,0);
        click(&mut rt,&bv,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        click(&mut rt,&av,&mut seq);live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
        let family=live_family(&host,&scope);assert!(family["mounted"].as_array().unwrap().is_empty());
        live_status(&host,json!({"kind":"disable","scope":scope,"registry":family["registry"]}));observe(&mut rt,&mut frame);
        assert_eq!(events.0.lock().unwrap().len(),5);assert_eq!(oa.applies+ob.applies+og.applies+oz.applies+ot.applies,0);
        assert_eq!(root_read(&host)["actual"],json!(pair));host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
    }
    // Actual FMX leaf root positions, measured as physical header top
    // phases. Complementary inward outer-root clipping must stay denied.
    for (offset,phase) in [(0.4,0.),(0.6,0.25),(0.,0.5),(0.2,0.75)]{actual_root120_phase(offset,phase);}
}


#[test]
fn c2_live_v2_actual_active_family_nested_debt_terminal_history_readonly(){
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    // Numeric trace from the actual existing worker/control path only.
    struct ControlTrace;
    impl Drop for ControlTrace{fn drop(&mut self){crate::owner_header::detail_tree_model::C2_CONTROL_TEST_TRACE.store(false,std::sync::atomic::Ordering::SeqCst);}}
    assert!(!crate::owner_header::detail_tree_model::C2_CONTROL_TEST_TRACE.swap(true,std::sync::atomic::Ordering::SeqCst));
    let _trace=ControlTrace;
    // Real retained worker ABI, EventTarget callback, CPU Drawn and native
    // pointer ingress. The source owner data is synthetic; it performs one
    // explicit Apply outside callback. No private synthetic ingress.
    let events=Events::default();let host=RuneHost::start(Some(event),(&events as *const Events).cast_mut().cast()).unwrap();
    let size=(720.,760.);let scale=1.5;
    let mut tree:crate::UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let keys:Vec<_>=["a","b","c"].into_iter().map(str::to_owned).collect();
    let snapshot=owner::Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),selection:Selection::Clear,sort:None};
    let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot})).unwrap();
    host.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
    let gui=host.open_embedded_gui().unwrap();let client=gui.client();
    let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    client.owner_cell_native_scope(native).unwrap();
    let expected=BodyStamp::from(host.owner_cell_read("Grid".into()).unwrap().0.stamp);
    host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
    let scope:Scope=serde_json::from_value(root_read(&host)["scope"].clone()).unwrap();
    host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header("Master",keys.len(),false),body:Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
        snapshot:Snapshot{columns:vec![column("Master")],rows:rows("Master",&keys),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
    let installed=root_read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
    host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
    let enable=json!({"kind":"enable","scope":scope,"expected":pair,"relations":[relation("a"),relation("b"),relation("c")]});
    assert!(matches!(live_exchange(&host,enable.clone()),Err(crate::UNSUPPORTED)));
    let snap=client.snapshot(None).unwrap().unwrap();
    let mut ui=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(false),false);
    ui.owner_cell_ui.native(Some(native));
    let mut app=rune::AppSpec::without_init("Neutral C2 active family witness",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
    let mut rt=app.with_state(ui).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
    let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);require_ready(&mut rt,&mut frame,"live v2 active family witness root",false);
    live_status(&host,enable);observe(&mut rt,&mut frame);
    assert!(host.owner_header_exchange(crate::owner_header_wire::parse(&envelope(json!({"kind":"state","scope":scope}))).unwrap()).is_err());
    let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
    let click=|rt:&mut Runtime<WindowState>,marker:&str,seq:&mut u64|{
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(marker)).unwrap_or_else(||panic!("missing {marker}"));
        assert!(same_aperture(e.rect,e.visible),"cropped {marker} {:?} {:?}",e.rect,e.visible);
        assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(marker),"no actual Drawn {marker}");
        let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];*seq+=1;
        let down=packet(2,*seq,p,0);let (tag,_)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
        *seq+=1;let up=packet(3,*seq,p,1);let (tag,_)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
        *seq+=1;let mut release=packet(5,*seq,[0.,0.],0);release.origin=2;release.button=0;
        let (tag,_)=ingress.borrow_mut().packet(rt,&release).unwrap();
        let _=crate::gui::data_nav::owner_cell::input(rt,&release,"",scale,tag);
    };
    let root=super::super::super::super::root_key(rt.state.snapshot.stamp,"Grid");
    // Separate actual full-family actor route witness. The old six-offer
    // original remains byte-identical; here only B and nested G select.
    let target=json!({"kind":"cell","row":"same","column":"i:1"});
    let a0=live_detached("Child A",vec![relation("same")],Value::Null,1);
    let b0=live_detached("Child B",vec![],Value::Null,1);
    let g0=live_detached("Grandchild",vec![],Value::Null,1);
    let oa=LiveFixtureOwner::new(a0.clone(),11);let mut ob=LiveFixtureOwner::new(b0.clone(),12);let mut og=LiveFixtureOwner::new(g0.clone(),13);
    let wa=oa.observe();let wb=ob.observe();let wg=og.observe();
    click(&mut rt,&key(&root,"a"),&mut seq);let a=live_load(&events,0);
    let pa=live_mount(&host,&scope,&a,&a0,&wa);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"b"),&mut seq);let b=live_load(&events,1);
    let pb=live_mount(&host,&scope,&b,&b0,&wb);observe(&mut rt,&mut frame);
    assert_ne!(pa.scope,pb.scope);
    let akey=branch_key(&rt,&pa);click(&mut rt,&key(&akey,"same"),&mut seq);let g=live_load(&events,2);
    assert_eq!(g.parent,Parent::Branch(pa.scope.clone()));assert_eq!(g.parent_pair,pa.pair);
    let pg=live_mount(&host,&scope,&g,&g0,&wg);observe(&mut rt,&mut frame);
    assert_ne!(pa.scope,pg.scope);assert_ne!(pb.scope,pg.scope);assert_eq!(pg.scope.path.len(),2);
    assert_eq!(events.0.lock().unwrap().len(),3);assert_eq!(oa.current(),&a0);assert_eq!(oa.observe(),wa);
    let base_read=live_family(&host,&scope);let last_read=base_read["last_ack"].clone();
    assert_eq!(last_read["kind"],"read");assert_eq!(last_read["read"]["kind"],"mounted");
    assert_eq!(last_read["read"]["token"],json!(g));assert_eq!(last_read["read"]["publication"],json!(pg));
    assert_eq!(last_read["read"]["actual"],json!(pg.pair));
    let registry=base_read["registry"].as_u64().unwrap();assert!(registry>0);
    // Exact ordered actual mounts, current pairs/witnesses, root and read ACK.
    assert_eq!(base_read,json!({"version":2,"scope":scope,"actual":pair,"enabled":true,"registry":registry,
        "mounted":[{"publication":pa,"view":{"role":"stable","actual":pa.pair},"witness":wa},
                   {"publication":pb,"view":{"role":"stable","actual":pb.pair},"witness":wb},
                   {"publication":pg,"view":{"role":"stable","actual":pg.pair},"witness":wg}],
        "debt":null,"terminal":null,"last_ack":last_read}));
    let leaf_debt=|r:&Value,phase:&str,effect:Value,returned:bool|
        json!({"kind":"leaf","leaf":{"receipt":r,"phase":phase,"effect":effect,"returned":returned}});
    let family_expected=|base:&Value,index:usize,view:Value,witness:&Value,debt:Value,terminal:Value|{
        let mut expected=base.clone();expected["mounted"][index]["view"]=view;expected["mounted"][index]["witness"]=witness.clone();
        expected["debt"]=debt;expected["terminal"]=terminal;expected
    };
    // This observes the actual live actor State endpoint, not leaf_state
    // and not a local reconstruction. Check source owner and no callback
    // after the returned strict active family proof, then emit one fixed
    // test-only checkpoint scalar. No new provider effect.
    fn checkpoint(h:&RuneHost,s:&Scope,e:&Events,label:&str,expected:Value,attest:impl FnOnce())->Value{
        let before=e.0.lock().unwrap().len();
        let actual=live_family(h,s);assert_eq!(actual,expected);
        assert_eq!(actual["mounted"].as_array().unwrap().len(),3);
        assert_eq!(e.0.lock().unwrap().len(),before);attest();
        crate::owner_header::detail_tree_model::c2_control_trace(format_args!("witness checkpoint={label} mounts=3"));
        actual
    }
    let bkey=live_leaf_key(&rt,&pb,false);click(&mut rt,&bkey,&mut seq);let br=live_leaf_event(&events,3);
    assert_eq!(br["branch"],json!(pb.scope));assert_eq!(br["mount"],json!(pb));assert_eq!(br["expected"],json!(pb.pair));
    assert_eq!(br["action"]["target"],target);
    checkpoint(&host,&scope,&events,"B_delivered_read_history",
        family_expected(&base_read,1,json!({"role":"previous_passive","previous":pb.pair}),&wb,
            leaf_debt(&br,"delivered",Value::Null,false),Value::Null),
        ||{assert_eq!(ob.current(),&b0);assert_eq!(ob.observe(),wb);assert_eq!(ob.applies,0);});
    // B creates genuine previous leaf history without any extra Apply.
    let mut bb=ob.begin(1);let before=bb.read();assert_eq!(before,b0);
    live_status(&host,with_detached(json!({"kind":"leaf_begin","receipt":br,"witness":wb,"borrow":1}),&before));
    bb.apply(&br);live_status(&host,json!({"kind":"leaf_effect","receipt":br,"effect":"committed","borrow":1}));
    let b_after=bb.read();let b1=live_detached("Child B",vec![],target.clone(),2);assert_eq!(b_after,b1);
    drop(bb);let bw=ob.observe();assert_eq!(bw,live_observation(12,2));assert_eq!(ob.current(),&b1);assert_eq!(ob.applies,1);
    live_status(&host,json!({"kind":"leaf_returned","receipt":br,"witness":bw,"borrow":1}));
    live_status(&host,with_detached(json!({"kind":"leaf_resolve","receipt":br,"effect":"committed","witness":bw,"borrow":1}),&b_after));
    let bs=live_read(&host,json!({"kind":"leaf_child","receipt":br}));assert_eq!(bs["role"],"staged");assert_eq!(bs["leaf_view"],b_after["leaf_view"]);
    observe(&mut rt,&mut frame);assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(_))));
    live_status(&host,json!({"kind":"leaf_adopt","receipt":br,"actual":bs["pair"],"witness":bw,"borrow":1}));
    let bt=live_read(&host,json!({"kind":"leaf_state","receipt":br}))["terminal"].clone();
    assert_eq!(bt["receipt"],br);assert_eq!(bt["outcome"],"committed");assert_eq!(bt["actual"],bs["pair"]);
    let b_ack=json!({"kind":"ack","terminal":{"kind":"leaf","leaf":bt},"witness":bw,"borrow":1});live_status(&host,b_ack.clone());
    let bsettled=live_read(&host,json!({"kind":"leaf_state","receipt":br}));assert!(bsettled["debt"].is_null());assert_eq!(bsettled["last_ack"],bt);
    let mut base_leaf=family_expected(&base_read,1,json!({"role":"stable","actual":bt["actual"]}),&bw,Value::Null,Value::Null);
    base_leaf["last_ack"]=json!({"kind":"leaf","leaf":bt});assert_eq!(live_family(&host,&scope),base_leaf);
    let b_pair:PairStamp=serde_json::from_value(bt["actual"].clone()).unwrap();
    observe(&mut rt,&mut frame);
    // G is the real nested receipt, now with a different settled sibling
    // leaf history and the older read ACK still retained in the root.
    let gkey=live_leaf_key(&rt,&pg,false);click(&mut rt,&gkey,&mut seq);let gr=live_leaf_event(&events,4);
    assert_eq!(gr["branch"],json!(pg.scope));assert_eq!(gr["mount"],json!(pg));assert_eq!(gr["expected"],json!(pg.pair));
    assert_eq!(gr["action"]["target"],target);assert_ne!(gr["serial"],br["serial"]);
    let g_previous=json!({"role":"previous_passive","previous":pg.pair});
    let g_delivered=family_expected(&base_leaf,2,g_previous.clone(),&wg,leaf_debt(&gr,"delivered",Value::Null,false),Value::Null);
    let exact_before=checkpoint(&host,&scope,&events,"G_delivered_leaf_history",g_delivered.clone(),
        ||{assert_eq!(og.current(),&g0);assert_eq!(og.observe(),wg);assert_eq!(og.applies,0);assert_eq!(ob.current(),&b1);});
    live_status(&host,b_ack.clone());
    checkpoint(&host,&scope,&events,"G_after_history_ack_same_debt",exact_before,
        ||{assert_eq!(og.current(),&g0);assert_eq!(og.observe(),wg);assert_eq!(og.applies,0);assert_eq!(ob.observe(),bw);});
    assert_eq!(live_read(&host,json!({"kind":"leaf_state","receipt":gr}))["debt"]["phase"],"delivered");
    let mut gb=og.begin(2);let g_before=gb.read();assert_eq!(g_before,g0);
    live_status(&host,with_detached(json!({"kind":"leaf_begin","receipt":gr,"witness":wg,"borrow":2}),&g_before));
    checkpoint(&host,&scope,&events,"G_borrowed",
        family_expected(&base_leaf,2,g_previous.clone(),&wg,leaf_debt(&gr,"borrowed",Value::Null,false),Value::Null),
        ||{assert_eq!(gb.read(),g_before);});
    gb.apply(&gr);live_status(&host,json!({"kind":"leaf_effect","receipt":gr,"effect":"committed","borrow":2}));
    let g_after=gb.read();let g1=live_detached("Grandchild",vec![],target.clone(),2);assert_eq!(g_after,g1);
    drop(gb);let gw=og.observe();assert_eq!(gw,live_observation(13,2));assert_eq!(og.applies,1);
    live_status(&host,json!({"kind":"leaf_returned","receipt":gr,"witness":gw,"borrow":2}));
    checkpoint(&host,&scope,&events,"G_returned",
        family_expected(&base_leaf,2,g_previous,&wg,leaf_debt(&gr,"returned",json!("committed"),true),Value::Null),
        ||{assert_eq!(og.current(),&g1);assert_eq!(og.observe(),gw);assert_eq!(og.applies,1);});
    live_status(&host,with_detached(json!({"kind":"leaf_resolve","receipt":gr,"effect":"committed","witness":gw,"borrow":2}),&g_after));
    let gs=live_read(&host,json!({"kind":"leaf_child","receipt":gr}));assert_eq!(gs["role"],"staged");assert_eq!(gs["leaf_view"],g_after["leaf_view"]);
    checkpoint(&host,&scope,&events,"G_staged",
        family_expected(&base_leaf,2,json!({"role":"staged","previous":pg.pair,"candidate":gs["pair"]}),&wg,
            leaf_debt(&gr,"staged",json!("committed"),true),Value::Null),
        ||{assert_eq!(og.current(),&g1);assert_eq!(og.observe(),gw);assert_eq!(og.applies,1);});
    observe(&mut rt,&mut frame);assert!(!rt.state.owner_cell_ui.chooser_native.hits.values().any(|h|matches!(&h.marker.target,Target::DetailTreeLeaf(_))));
    live_status(&host,json!({"kind":"leaf_adopt","receipt":gr,"actual":gs["pair"],"witness":gw,"borrow":2}));
    let gt=live_read(&host,json!({"kind":"leaf_state","receipt":gr}))["terminal"].clone();
    assert_eq!(gt["receipt"],gr);assert_eq!(gt["outcome"],"committed");assert_eq!(gt["actual"],gs["pair"]);
    checkpoint(&host,&scope,&events,"G_terminal",
        family_expected(&base_leaf,2,json!({"role":"adopted_await_ack","actual":gt["actual"]}),&gw,Value::Null,json!({"kind":"leaf","leaf":gt})),
        ||{assert_eq!(og.current(),&g1);assert_eq!(og.observe(),gw);assert_eq!(og.applies,1);assert_eq!(ob.current(),&b1);});
    let g_ack=json!({"kind":"ack","terminal":{"kind":"leaf","leaf":gt},"witness":gw,"borrow":2});
    live_status(&host,g_ack.clone());live_status(&host,g_ack);
    let settled=live_read(&host,json!({"kind":"leaf_state","receipt":gr}));assert!(settled["debt"].is_null());assert_eq!(settled["last_ack"],gt);
    let g_pair:PairStamp=serde_json::from_value(gt["actual"].clone()).unwrap();
    let mut all_stable=family_expected(&base_leaf,2,json!({"role":"stable","actual":g_pair}),&gw,Value::Null,Value::Null);
    all_stable["last_ack"]=json!({"kind":"leaf","leaf":gt});assert_eq!(live_family(&host,&scope),all_stable);
    // Independently read actual stable child contents/witnesses: queries
    // never reapply either source or change the unaffected parent.
    for (p,actual,w,content) in [(&pa,pa.pair,&wa,&a0),(&pb,b_pair,&bw,&b1),(&pg,g_pair,&gw,&g1)]{
        let child=live_read(&host,json!({"kind":"child_current","branch":p.scope,"publication":p,"expected":actual}));
        assert_eq!(child["role"],"stable");assert_eq!(child["pair"],json!(actual));assert_eq!(&child["witness"],w);assert_eq!(child["leaf_view"],content["leaf_view"]);
    }
    assert_eq!(oa.applies,0);assert_eq!(ob.applies,1);assert_eq!(og.applies,1);
    assert_eq!(oa.observe(),wa);assert_eq!(ob.observe(),bw);assert_eq!(og.observe(),gw);assert_eq!(events.0.lock().unwrap().len(),5);
    observe(&mut rt,&mut frame);
    // Exact deepest-first ordinary release; never destroy uncertain debt.
    click(&mut rt,&key(&akey,"same"),&mut seq);let collapsed=live_family(&host,&scope)["terminal"].clone();
    assert_eq!(collapsed["read"]["actual"],json!(g_pair));live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"b"),&mut seq);let collapsed=live_family(&host,&scope)["terminal"].clone();
    assert_eq!(collapsed["read"]["actual"],json!(b_pair));live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    click(&mut rt,&key(&root,"a"),&mut seq);let collapsed=live_family(&host,&scope)["terminal"].clone();
    assert_eq!(collapsed["read"]["actual"],json!(pa.pair));live_ack_read(&host,&scope,None);observe(&mut rt,&mut frame);
    let family=live_family(&host,&scope);assert!(family["mounted"].as_array().unwrap().is_empty());
    assert!(family["debt"].is_null()&&family["terminal"].is_null());live_status(&host,json!({"kind":"disable","scope":scope,"registry":registry}));observe(&mut rt,&mut frame);
    let disabled=live_family(&host,&scope);assert_eq!(disabled["enabled"],false);assert!(disabled["mounted"].as_array().unwrap().is_empty());
    assert_eq!(root_read(&host)["actual"],json!(pair));assert_eq!(events.0.lock().unwrap().len(),5);
    assert_eq!(oa.applies+ob.applies+og.applies,2);
    host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
}
