// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Isolated extension of the retained D2 boundary. Same worker, clocks and CPU scene.
// No HWND or DB. No synthetic binding, forced focus or admitted input after rejection.
use super::*;
thread_local!{static D3_LAYER:std::cell::Cell<Option<([f32;4],bool)>>=const{std::cell::Cell::new(None)};}
fn band_view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    let v=crate::gui::view::view(s,cx);
    if let Some(([x,y,w,h],painted))=D3_LAYER.with(|c|c.get()){
        let layer=el().key("neutral-scalar-neighbour").absolute(x,y).size(w,h).raise();
        v.child(if painted{layer.fill(Color::srgb(0xAA5522)).role("button")
            .on_press(|_:&mut WindowState|panic!("foreign layer may not be invoked"))}
            else{layer.inert().a11y_hidden()})
    }else{v}
}
#[test]
fn scalar_ack_hover_clear_edge_and_same_key(){
    band_cases(&[(1.5f32,7u8),(1.5,6),(1.5,4),(1.5,0),
                         (2.,7),(2.,6),(2.,4),(2.,0),
                         (1.5,1),(1.5,2),(1.5,3),(1.25,7),(1.25,6),(1.25,4),(1.25,0),
                         (1.75,7),(1.75,6),(1.75,4),(1.75,0),(1.25,5),(1.5,5),(1.75,5)]);
}

#[test]
fn scalar_ack_fractional_clear_partition(){
    // 14 and 15 measure two initial rejections without injecting any input.
    // 8 and 16 compare unchanged and right-only layouts at the Clear seam.
    // 9 and 17 use the two-sided layout on the same respective pixel grids.
    // 10 real one-ULP paint, 11 painted 3x5, 12 inert 3x5, 13 actual scroll.
    // 18, 19 and 20 are owner widths 72, 71 and 28 with full Clear policy.
    band_cases(&[(1.5,14),(1.5,15),(1.5,9),(1.5,8),(1.5,16),(1.5,17),
                 (1.5,10),(1.5,11),(1.5,12),(1.5,13),(1.25,9),(1.75,9),
                 (1.5,18),(1.5,19),(1.5,20)]);
}

fn band_cases(cases:&[(f32,u8)]){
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
    fn paint(rt:&mut Runtime<WindowState>,force:bool)->bool{paint_dt(rt,force,1./60.)}
    fn paint_dt(rt:&mut Runtime<WindowState>,force:bool,dt:f64)->bool{
        // Every observed frame must actually paint and advance the
        // runtime generation/instances digest. An explicit redraw is
        // fine; never mint a synthetic Drawn from an idle frame.
        let before=rt.core().semantic_view().drawn_gen();let instances=rt.core().instances_digest_key();
        if force{rt.invalidate();}rt.frame(dt);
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
    // Re-read real retained siblings. This helper has no mutable runtime
    // access. A chosen centre never substitutes for a full-band check.
    fn operator_edge(rt:&Runtime<WindowState>,button:&str,key:&str,mode:u8,first:bool)->(u32,u32){
        let all=rt.elements();let order=band_paint_positions(rt);
        let unique=|name:&str|{
            let mut it=all.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(name));
            let e=it.next().unwrap();assert!(it.next().is_none());e
        };
        let op=unique(button);let field=unique(key);
        let r=op.rect;let q=field.rect;
        assert_eq!((r[2],r[3]),(28.,18.));assert_eq!((q[1],q[3]),(r[1],r[3]));
        for e in [op,field]{
            assert!(same_aperture(e.rect,e.visible)&&e.layer_opacity>0.);
            assert!(e.test_id.as_deref().is_some_and(|m|m.starts_with(OWNER_CHROME_MARK)));
        }
        let i=rt.core().node_index(&op.path).unwrap();let j=rt.core().node_index(&field.path).unwrap();
        assert_eq!(rt.core().tree.node(i).parent().unwrap(),rt.core().tree.node(j).parent().unwrap());
        assert!(order[&j]>order[&i]);
        let right=r[0]+r[2];let left=q[0];
        let overlap=(right-left).max(0.).to_bits();let gap=(left-right).max(0.).to_bits();
        let clear=strict_band_uncovered(rt,op,r,&all,&order);
        if first{
            let hits=&rt.state.owner_cell_ui.chooser_native.hits;
            let p=[r[0]+r[2]*0.5,r[1]+r[3]*0.5];
            let m=picked(rt,p).unwrap();assert_eq!(m.key,button);
            assert!(!op.disabled&&!op.inert&&rt.presented(button).is_some_and(|(b,o)|b==r&&o>0.));
            let h=Hit{marker:m,path:op.path.clone(),rect:r,body_action:None,body_double:None};
            assert!(visual(rt,&h,p,None));
            let band=scalar_band_report(rt,op,&all,&order);
            eprintln!("BAND_LEFT mode={mode} admitted={} reason={} flags={} overlap={overlap} gap={gap} width={}",
                hits.contains_key(button)as u8,band.0,band.1,r[2].to_bits());
            assert_eq!(hits.contains_key(button),clear);assert_eq!(band.0==0,clear);
            if matches!(mode,14|15){
                assert!(!clear);assert_eq!(right.to_bits(),left.to_bits()+1);
                assert_eq!((overlap,gap),(0x3800_0000,0));
                assert_eq!(band,(3,0xc003_0200,(u64::from(18f32.to_bits())<<32)|0x3800_0000));
                let painted=rt.core().drawn_above_node(i,[r[0],r[1],right,r[1]+r[3]]);
                assert!(painted.len()==1&&same_aperture(painted[0].rect,field.visible));
                return (overlap,gap)
            }
            assert_eq!(band,(0,0,0));
        }
        assert!(clear);
        if matches!(mode,8|16){assert_eq!(right,left);}else{assert!(right<left);}
        (overlap,gap)
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    // Same pointer packets and clock in all four primary cases. The operator
    // help toggle is test-only. Clear follows the real stable owner policy.
    // 7 neither, 6 help only, 4 Clear only, 0 both. 1 below, 2 interactive
    // overlapping edge, 3 inert transparent edge, 5 fractional lead and field.
    for &(scale,mode) in cases{
        D3_LAYER.with(|c|c.set(None));
        let original=mode==8;
        let old=match mode{8|14=>Some((0.,0.)),15|16=>Some((0.,1.)),_=>None};
        super::super::super::D5_OLD_MARGINS.with(|s|s.set(old));
        let deny=matches!(mode,2|3|8|10|11|12);
        let hover=!matches!(mode,4|7);
        let allow_clear=!matches!(mode,6|7);
        super::super::super::OMIT_SCALAR_HELP.with(|s|s.set(!hover));
        let interim=false;
        let bind=true;
        let dpi=(scale*96.)as u32;
        // The device-space left and width return to DIP separately. Use
        // distinct, fixed pixel lattices for left and right seam controls.
        let (lead,col_width)=if matches!(mode,18|19|20){
            (if mode==18{292./scale}else{120.},match mode{18=>72.,19=>71.,_=>28.})
        }else if matches!(mode,8|10|16|17){
            assert_eq!(dpi,144);
            (292./scale,165./scale)
        }else if mode>=8{
            let (a,b)=match dpi{144=>(298.,164.),120=>(249.,159.),168=>(346.,159.),_=>unreachable!()};
            (a/scale,b/scale)
        }else if mode==5{(101./scale,164./scale)}else{(92.,159./scale)};
        eprintln!("BAND_CASE dpi={dpi} mode={mode}");
        let mixed=true;
        let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
        let size=(if mode==13{550.}else{720.},480.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
            "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":false,
            "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
        tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
        let columns=move||vec![
            Column{key:"u:3".into(),label:"Lead".into(),width:lead,editable:false},
            Column{key:"u:1".into(),label:"Reference".into(),width:col_width,editable:false},
            Column{key:"u:2".into(),label:"Group".into(),width:144.,editable:false},
            Column{key:"u:4".into(),label:"Label".into(),width:96.,editable:false},
            Column{key:"u:5".into(),label:"Note".into(),width:88.,editable:false}];
        let rows=|n:usize|(1..=n).map(|j|Row{key:format!("i:{j}"),
            cells:vec!["L".into(),if j<=4{"\u{0444}".into()}else{"sample".into()},"A".into(),"B".into(),"C".into()]}).collect::<Vec<_>>();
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
                filter_active:false,filter_summary:String::new(),width_dip:col_width,resize:None,inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,
                    clear_allowed:allow_clear,committed:FilterCommitted::Absent,policy:Some(FilterPolicy{editor:FilterEditor::Text,
                        operators:vec![FilterOperator::Equal,FilterOperator::NotEqual,FilterOperator::Starts,FilterOperator::Contains],value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,
                        delay_ms:200,empty_policy:FilterEmpty::Reject})})}],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:155,
            allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral current result".into(),inline_filter_profile:Some(FilterProfile::B1)};
        if mixed{
            let c:HeaderColumn=serde_json::from_value(serde_json::json!({"key":"u:2","caption":"Group","visible":true,"mandatory":false,"eligible":true,"visibility":true,"move":false,"sort":false,"filter_active":false,"filter_summary":"","width_dip":144,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},"policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                "paged_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"paged_flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["text"]}}})).unwrap();
            header.columns.push(c);header.visible_order.push("u:2".into());
        }
        for (k,name,w) in [("u:3","Lead",lead),("u:4","Label",96.),("u:5","Note",88.)]{
            let mut col=header.columns[0].clone();col.key=k.into();col.caption=name.into();col.width_dip=w;
            header.columns.push(col);
        }
        header.visible_order=columns().into_iter().map(|c|c.key).collect();
        if matches!(mode,19|20){
            // An owner-supplied committed criterion. All synthetic rows
            // satisfy it. Width comes from the same header and body columns.
            let c=&mut header.columns[0];
            c.filter_active=true;c.filter_summary="Not equal to excluded".into();
            c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion:FilterCriterion{
                paged_selection:None,selection:None,column:c.key.clone(),operator:FilterOperator::NotEqual,
                values:vec![FilterScalar::Text{value:"excluded".into()}]}};
        }
        header.validate().unwrap();
        if mode==20{
            let mut outside=header.clone();outside.columns[0].width_dip=27.;
            assert!(outside.validate().is_err());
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
        let mut app=rune::AppSpec::without_init("Neutral actual B1 field",size,band_view);app.poll=Some(crate::gui::poll);
        let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let wake=crate::gui::embedded::binding_wake_probe::Probe::install(&mut rt.state);
        let suffix="-b1-filter-753a31-operator";
        let scrolled=if mode==13{
            // Establish scroll *before* the first owner observation. Use the
            // real viewport and prove the operator itself moved fractionally.
            raster(&mut rt);
            let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))).unwrap();
            let viewport=format!("{}-viewport",e.key.as_deref().unwrap().strip_suffix(suffix).unwrap());
            let x=e.rect[0];
            assert_eq!(rt.scroll_offset_f64(&viewport),Some((0.,0.)));
            rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(viewport.clone(),5.5,0.);});
            Some((viewport,x))
        }else{None};
        raster(&mut rt);observe(&mut rt,1);raster(&mut rt);observe(&mut rt,2);
        if matches!(mode,19|20){
            let es=rt.elements();let local=&rt.state.owner_cell_ui.chooser_native;
            assert!(local.drawn.is_some_and(|w|w.frame==2&&w.pair==pair));
            assert!(local.draft().is_none()&&events.0.lock().unwrap().is_empty());
            let mut filters=es.iter().filter(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with("-b1-filter-753a31")));
            let summary=filters.next().unwrap();assert!(filters.next().is_none());
            let key=summary.key.as_ref().unwrap();let clear=key.replace("-b1-filter-","-b1-clear-");
            assert_eq!(summary.role,"group");assert!(same_aperture(summary.rect,summary.visible));
            assert_eq!(summary.rect[2],if mode==19{47.}else{22.});
            assert!(!local.hits.contains_key(key)&&!local.hits.contains_key(&format!("{key}-operator")));
            assert!(!es.iter().any(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))));
            let mut controls=es.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(clear.as_str()));
            let button=controls.next();assert!(controls.next().is_none());
            assert_eq!(button.is_some(),mode==19);assert_eq!(local.hits.contains_key(&clear),mode==19);
            if let Some(control)=button{
                let r=control.rect;assert_eq!(r[2],18.);assert!(same_aperture(r,control.visible));
                assert_eq!(picked(&rt,[r[0]+9.,r[1]+r[3]*0.5]).unwrap().target,Target::Action(Action::ClearFilter{column:"u:1".into()}));
            }
            eprintln!("BAND_WIDTH mode={mode} column={} editor=0 clear={}",col_width.to_bits(),button.is_some()as u8);
            super::super::super::D5_OLD_MARGINS.with(|s|s.set(None));
            super::super::super::OMIT_SCALAR_HELP.with(|s|s.set(false));
            host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
            eprintln!("BAND_END dpi={dpi} mode={mode} offers=0 second=0");
            continue
        }
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))).expect("real visible B1 target");
        let held_scroll=scrolled.map(|(viewport,x)|{
            let offset=rt.scroll_offset_f64(&viewport).unwrap();
            assert!(offset.0>0.&&offset.0.fract()!=0.&&offset.1==0.);
            let shift=x-e.rect[0];assert!(shift>0.&&shift.fract()!=0.);
            (viewport,offset)
        });
        let button=e.key.unwrap();let key=button.strip_suffix("-operator").unwrap().to_owned();assert!(same_aperture(e.rect,e.visible));let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
        let l=&rt.state.owner_cell_ui.chooser_native;
        let left_edge=if mode>=8{Some(operator_edge(&rt,&button,&key,mode,true))}else{None};
        if matches!(mode,14|15){
            assert!(l.drawn.is_some_and(|w|w.frame==2&&w.pair==pair));
            assert!(!l.hits.contains_key(&button)&&l.draft().is_none());
            assert_eq!(read()["enabled"],true);assert!(events.0.lock().unwrap().is_empty());
            super::super::super::D5_OLD_MARGINS.with(|s|s.set(None));
            super::super::super::OMIT_SCALAR_HELP.with(|s|s.set(false));
            host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
            eprintln!("BAND_END dpi={dpi} mode={mode} offers=0 second=0");
            continue
        }
        assert!(l.hits.contains_key(&button)&&l.drawn.is_some(),"actual field marker not admitted: {} hits, Drawn {:?}, picked {:?}",l.hits.len(),l.drawn,picked(&rt,p));
        assert_eq!(read()["enabled"],true);assert!(l.draft.is_none());
        // The real V2 validator, monotonic native ledger and both worker
        // boundaries run on the same attachment, including the text packet.
        let mut ingress=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);
        let mut seq=1u64;
        let mut frame=2u64;
        let motion=|rt:&mut Runtime<WindowState>,ingress:&mut crate::gui::embedded::RetainedOwnerCellIngress,
                    seq:&mut u64,dx:f32|{
            let q=[p[0]+dx,p[1]];
            let mv=packet(1,1,*seq,q,0,0,"");
            *seq+=1;
            let (tag,kept)=ingress.packet(rt,&mv).unwrap();assert!(!kept);
            assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&mv,"",scale,tag),Route::Legacy));
            let _=rt.observe_pointer(q[0],q[1]);
        };
        let report=|rt:&Runtime<WindowState>|{
            let es=rt.elements();let order=band_paint_positions(rt);
            let mut live=es.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));
            let field=live.next().expect("same exact edit field");assert!(live.next().is_none());
            let reason=scalar_band_report(rt,field,&es,&order);
            assert_eq!(reason.0==0,strict_band_uncovered(rt,field,field.rect,&es,&order));
            (reason,field.rect)
        };
        motion(&mut rt,&mut ingress,&mut seq,0.);
        for op in [FilterOperator::NotEqual,FilterOperator::Starts,FilterOperator::Contains]{
            let down=packet(2,1,seq,p,0,0,"");seq+=1;
            let (tag,kept)=ingress.packet(&mut rt,&down).unwrap();assert!(!kept);
            assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&down,"",scale,tag),Route::Handled));
            assert!(rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|!h.cancelled));
            let release=packet(3,1,seq,p,1,0,"");seq+=1;
            let (tag,kept)=ingress.packet(&mut rt,&release).unwrap();assert!(!kept);
            assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&release,"",scale,tag),Route::FilterFocusFrame));
            frame+=1;raster(&mut rt);observe(&mut rt,frame);
            let d=rt.state.owner_cell_ui.chooser_native.draft().expect("actual operator draft");
            assert_eq!(d.operator,op);assert!(d.edit.text.is_empty()&&focused(&rt,d,true));
            assert_eq!(rt.presented_focus_key(),Some(key.as_str()));assert!(events.0.lock().unwrap().is_empty());
        }
        let expected_op=FilterOperator::Contains;
        {
            // Exercise stock help through normal pointer observation and elapsed
            // runtime frames. No synthetic help rectangle or timer override.
            // A headless frame can split at a timer deadline. The pass count
            // belongs to the last step only. Visit each real deadline inside
            // the same five 320 ms windows and never submit Drawn for idle.
            let start=rt.state.owner_cell_ui.chooser_native.draft().unwrap().id.clone();
            let focus=rt.core().focus_gen();
            let mut painted_help=false;
            for _ in 0..5{
                let end=rt.clock()+0.32;
                for tick in 0..=64{
                    let now=rt.clock();
                    let next=rt.core().timer_step(end).unwrap_or(end);
                    assert!(tick<64&&now<next&&next<=end,"unbounded hover timer");
                    let before=rt.core().semantic_view().drawn_gen();
                    let paint_count=rt.core().instances_digest_key().1;
                    let witness=rt.state.owner_cell_ui.chooser_native.drawn.unwrap();
                    assert_eq!((witness.frame,witness.pair,witness.lease),(frame,pair,start.lease));
                    let painted=paint_dt(&mut rt,tick==0,next-now);
                    assert!(rt.clock()>now);
                    if painted{
                        frame+=1;observe(&mut rt,frame);
                    }else{
                        // A partial transition is not a quiet retained scene.
                        assert_eq!((rt.core().last_frame_paint_passes(),rt.core().semantic_view().drawn_gen(),
                            rt.core().instances_digest_key().1),(0,before,paint_count),"ambiguous hover paint");
                        assert_eq!(rt.state.owner_cell_ui.chooser_native.drawn,Some(witness));
                    }
                    let local=&rt.state.owner_cell_ui.chooser_native;
                    let d=local.draft().expect("draft lost during hover");
                    assert!(local.drawn.is_some_and(|w|w.frame==frame&&w.pair==pair&&w.lease==start.lease));
                    assert!(d.same(&start)&&d.operator==expected_op&&d.edit.text.is_empty()&&focused(&rt,d,true));
                    assert_eq!(rt.core().focus_gen(),focus);
                    assert!(events.0.lock().unwrap().is_empty());
                    let (band,rect)=report(&rt);
                    assert_eq!((band.0,band.2,rect),(0,0,start.rect));
                    let visible=band.1==16387&&rt.core().pointer.help_occluders().iter().flatten().any(|o|o.alpha>0.);
                    assert!(band.1==0||hover&&visible,"unexpected hover surface: {band:?}");
                    if painted{painted_help=visible;}else{assert_eq!(visible,painted_help);}
                    if next==end{break}
                }
            }
            assert_eq!(painted_help,hover,"need actual operator help on the retained painted frame");
            let (obs,_)=report(&rt);
            eprintln!("BAND_HOVER reason={} flags={}",obs.0,obs.1);
            assert_eq!(obs.1&3,if hover{3}else{0},"exact painted operator help control");
            assert_eq!(obs.1&8192,0,"no initial Clear");
            assert_eq!(obs.0,0,"field must still be clear before the first input");
        }
        let (_,initial)=report(&rt);
        if mode>=8{assert_ne!(initial[0].fract(),0.);}
        if mode==18{assert_eq!((col_width,initial[2]),(72.,37.));}
        let mut pair_now=pair;let original_focus=rt.core().focus_gen();let mut serial=0;
        let glyph="\u{0444}";
        let mut actual_bound=false;
        let mut actual_second=false;
        let mut sent=0usize;
        let mut observed=[(false,false,false);3];
        for (step,count) in [(0usize,4usize),(1,0)]{
            let text=glyph.repeat(step+1);
            motion(&mut rt,&mut ingress,&mut seq,0.5);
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
            motion(&mut rt,&mut ingress,&mut seq,0.);
            if step==1{
                observed=received;
                actual_second=received[1].2;
                assert!(actual_second,"scalar lost after actual ACK");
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
            if step==0&&matches!(mode,1|2|3|10|11|12){
                let y=if mode==1{initial[1]+initial[3]+3.}else{initial[1]+3.};
                let edge=initial[0]+(initial[2]-18.);
                let x=if mode==10{f32::from_bits(edge.to_bits()-1)}else{initial[0]+3.};
                D3_LAYER.with(|c|c.set(Some(([x,y,3.,5.],!matches!(mode,3|12)))));
            }
            motion(&mut rt,&mut ingress,&mut seq,-0.5);
            assert!(paint(&mut rt,false),"ACK must yield a real retained paint");
            let (obs,now)=report(&rt);
            eprintln!("BAND_ACK step={step} reason={} flags={} dx={} dy={}",obs.0,obs.1,obs.2&0xffff_ffff,obs.2>>32);
            assert_eq!(obs.1&3,if hover{3}else{0},"stock operator help at this ACK");
            assert_eq!(obs.1&8192!=0,allow_clear,"actual Clear sibling");
            let mut expected=initial;if allow_clear{expected[2]-=18.;}assert!(same_aperture(now,expected));
            if mode>=8{
                assert_eq!(Some(operator_edge(&rt,&button,&key,mode,false)),left_edge);
                assert_eq!(initial[0]+initial[2],now[0]+now[2]+18.);
                if let Some((viewport,offset))=&held_scroll{
                    assert_eq!(rt.scroll_offset_f64(viewport),Some(*offset));
                }
                let clear_key=key.replace("-b1-filter-","-b1-clear-");
                let all=rt.elements();
                let get=|k:&str|{
                    let mut m=all.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(k));
                    let e=m.next().unwrap();assert!(m.next().is_none());e
                };
                let clear=get(&clear_key);let field=get(&key);
                assert_eq!(clear.role,"button");assert!(same_aperture(clear.rect,clear.visible));
                let parent=|e:&rune::ElementInfo|rt.core().tree.node(rt.core().node_index(&e.path).unwrap()).parent().unwrap();
                assert_eq!(parent(clear),parent(field));
                let left=clear.visible[0];let right=now[0]+now[2];
                assert_eq!(clear.rect[2],18.);
                if mode==18{
                    assert_eq!(now[2],19.);
                    eprintln!("BAND_WIDTH mode={mode} column={} editor={} clear=1",col_width.to_bits(),now[2].to_bits());
                }
                if !deny{
                    let positions=band_paint_positions(&rt);
                    assert!(strict_band_uncovered(&rt,clear,clear.rect,&all,&positions));
                }
                assert_eq!((clear.rect[1],clear.rect[3]),(now[1],now[3]));
                eprintln!("BAND_EDGE step={step} overlap={} gap={} width={} scroll={}",(right-left).max(0.).to_bits(),
                    (left-right).max(0.).to_bits(),clear.rect[2].to_bits(),held_scroll.is_some()as u8);
                if original{
                    // Neither rounded equality nor an ElementInfo match alone
                    // suffices. Require a real blocking paint and sibling.
                    assert_eq!(right.to_bits(),left.to_bits()+1);
                    assert_eq!((right-left).to_bits(),0x3800_0000);
                    assert_eq!(obs,(3,0xd801_6473,(u64::from(18f32.to_bits())<<32)|0x3800_0000));
                }else{
                    assert!(left>right,"the real Clear edge must be separate");
                    assert_eq!(obs.1&(4|8|16|32|64|1024),0);
                }
            }
            if matches!(mode,1|2|3|10|11|12){
                let layer=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some("neutral-scalar-neighbour")).unwrap();
                let q=layer.rect;
                assert_eq!(super::super::super::super::overlapping(now,layer.visible),deny);
                if mode==10{
                    let right=now[0]+now[2];
                    assert_eq!(right.to_bits(),layer.visible[0].to_bits()+1);
                    assert_eq!(obs.2,(u64::from(5f32.to_bits())<<32)|0x3800_0000);
                }
                if matches!(mode,11|12){
                    assert_eq!(obs.2,(u64::from(5f32.to_bits())<<32)|u64::from(3f32.to_bits()));
                }
                if !matches!(mode,3|12){
                    let top=rt.element_at_with(q[0]+q[2]*0.5,q[1]+q[3]*0.5,Pick::new().interactive(true)).unwrap();
                    assert_eq!(top.path(),layer.path.as_str());
                }
            }
            let center=[now[0]+now[2]*0.5,now[1]+now[3]*0.5];
            let marker=picked(&rt,center).expect("field centre still picked");assert_eq!(marker.key,key);
            assert_eq!(marker.pair,post);assert_eq!(marker.scope,scope);
            assert_eq!(marker.target,Target::Focus{column:"u:1".into(),field:key.clone()});
            frame+=1;observe(&mut rt,frame);
            pair_now=post;assert_eq!(read()["header"]["source_total"],count as u64);
            assert_eq!(events.0.lock().unwrap().len(),step+1);
            if deny{
                assert_eq!(step,0);
                assert_eq!(obs.0,if matches!(mode,3|12){4}else{3});
                assert_eq!(obs.1&512!=0,!original);
                let active=&rt.state.owner_cell_ui.chooser_native;
                assert!(active.scalar_focus.is_none()&&active.draft().is_none());
                wake.no_local();
                if !original{
                    D3_LAYER.with(|c|c.set(None));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(report(&rt).0.0,0,"negative control uncovered again");
                    assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
                }
                // Removing the cover is not a new focus grant. Exercise the whole
                // second key anyway, never replay it or mint another offer.
                for (kind,origin,code) in [(7,3,0x8002_1e41),(9,4,0),(8,3,0x8002_1e41)]{
                    let e=packet(kind,origin,seq,[0.,0.],if kind==9{4}else{0},code,glyph);seq+=1;
                    let (tag,kept)=ingress.packet(&mut rt,&e).unwrap();assert!(!kept);
                    assert!(filter_input(&mut rt,&e,glyph,tag).is_none_or(|r|!r.admitted));
                }
                std::thread::sleep(std::time::Duration::from_millis(235));
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                assert_eq!(events.0.lock().unwrap().len(),1);assert_eq!(read()["header"]["source_total"],4);
                break
            }
            assert_eq!(obs.0,0,"unexpected post-ACK coverage failure");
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
                let d=rt.state.owner_cell_ui.chooser_native.draft().unwrap();
                assert_eq!(d.edit.text,text);assert_eq!(d.operator,expected_op);
                assert_eq!((d.edit.anchor,d.edit.focus),(text.len(),text.len()));
                assert_eq!(d.id.scope,scope);assert_eq!(d.id.pair,pair_now);
                assert_eq!(rt.core().focus_gen(),original_focus);
            }
        }
        assert_eq!(sent,if deny{1}else{2});assert_eq!(events.0.lock().unwrap().len(),sent);
        assert_eq!(read()["header"]["source_total"],if deny{4}else{0});
        assert_eq!(actual_bound,!deny);assert_eq!(actual_second,!deny);
        if !deny{assert_eq!(observed,[(true,false,true),(true,true,true),(true,true,true)]);}
        wake.no_local();
        // A real, separate Clear pair is allowed only after the two completed
        // typed receipts. It cannot rescue a dropped scalar or stand in for it.
        if allow_clear&&!deny{
            let clear_key=key.replace("-b1-filter-","-b1-clear-");
            let clear=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(clear_key.as_str())).unwrap();
            if mode>=8{
                assert_eq!(Some(operator_edge(&rt,&button,&key,mode,false)),left_edge);
                let (last,active)=report(&rt);
                assert_eq!(last.0,0);
                assert!(active[0]+active[2]<clear.rect[0]&&clear.rect[2]==18.);
                assert_eq!(initial[0]+initial[2],active[0]+active[2]+18.);
            }
            let r=clear.rect;assert!(same_aperture(r,clear.visible));
            let point=[r[0]+r[2]*0.5,r[1]+r[3]*0.5];
            assert_eq!(picked(&rt,point).unwrap().target,Target::Action(Action::ClearFilter{column:"u:1".into()}));
            for (k,f) in [(2,0),(3,1)]{
                let msg=packet(k,1,seq,point,f,0,"");seq+=1;
                let (tag,kept)=ingress.packet(&mut rt,&msg).unwrap();assert!(!kept);
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&msg,"",scale,tag),Route::Handled));
            }
            let r:Receipt={
                let e=events.0.lock().unwrap();assert_eq!(e.len(),3);
                assert_eq!((&e[2].0[..],&e[2].1[..]),("Grid","table_header_offer"));
                serde_json::from_str(&e[2].2).unwrap()
            };
            assert_eq!(r.scope,scope);assert_eq!(r.expected,pair_now);assert!(r.serial>serial);
            assert_eq!(r.action,Action::ClearFilter{column:"u:1".into()});
            host.owner_header_exchange(Request::Claim(r.clone())).unwrap();
            host.owner_header_exchange(Request::Begin(r.clone())).unwrap();
            header.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Absent;
            header.columns[0].filter_active=false;header.columns[0].filter_summary.clear();
            header.source_total=155;header.stamp.filters+=1;
            let pg=header.columns[1].inline_filter.as_mut().unwrap().paged_values.as_mut().unwrap();
            let mut raw=serde_json::to_value(&*pg).unwrap();raw["catalog_revision"]=serde_json::json!(4);
            raw["catalog_fingerprint"]=serde_json::json!(format!("{:064x}",4));
            *pg=serde_json::from_value(raw).unwrap();header.stamp.choices+=1;
            host.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
            host.owner_header_exchange(Request::D1(Q::Pair(D1PairRequest::PublishHeader{
                receipt:r.clone(),header:header.clone(),profile:profile(),body:body(pair_now.body,155)}))).unwrap();
            let restored:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
            assert!(restored.body.successor(pair_now.body));
            host.owner_header_exchange(Request::Adopted(r.clone(),restored)).unwrap();
            host.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
            host.owner_header_exchange(Request::Finish(r,Effect::Committed,ViewResult::Published)).unwrap();
            frame+=1;raster(&mut rt);observe(&mut rt,frame);
            assert_eq!(read()["header"]["source_total"],155);assert_eq!(rt.state.nav.tables["Grid"].source.rows.len(),155);
            assert_eq!(events.0.lock().unwrap().len(),3);
            assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
            assert!(!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(clear_key.as_str())));
            if mode>=8{
                assert_eq!(Some(operator_edge(&rt,&button,&key,mode,false)),left_edge);
                let (again,empty)=report(&rt);
                assert!(again.0==0&&same_aperture(empty,initial));
            }
            pair_now=restored;
            eprintln!("BAND_CLEAR dpi={dpi} mode={mode} restored=1");
        }
        super::super::super::D5_OLD_MARGINS.with(|s|s.set(None));
        super::super::super::OMIT_SCALAR_HELP.with(|s|s.set(false));
        eprintln!("BAND_END dpi={dpi} mode={mode} offers={sent} second={}",actual_second as u8);
        D3_LAYER.with(|c|c.set(None));
        host.owner_header_exchange(Request::RetireAt(scope,pair_now)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
    }
}
