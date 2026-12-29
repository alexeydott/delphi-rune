// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Native-retained exact submitted-receipt continuation regression. Real worker and CPU Drawn, synthetic owner.
use super::*;
use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
    data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
    owner_header::{BodyStamp,Header,Instance,PairStamp,Scope,FilterCommitted,Receipt,Effect,ViewResult},
    owner_header_wire::{Request,ResultWire,PairRequest}};
use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
use serde_json::{json,Value};

#[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{let e=&*(ctx as *const Events);let txt=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
        e.0.lock().unwrap().push((txt(node),txt(kind),txt(payload)));}
}
fn event(e:&Events,n:usize,kind:&str)->Value{
    let q=e.0.lock().unwrap();assert_eq!(q.len(),n+1);assert_eq!((q[n].0.as_str(),q[n].1.as_str()),("Grid",kind));
    serde_json::from_str(&q[n].2).unwrap()
}
fn columns()->Vec<Column>{
    (1..=6).map(|i|Column{key:format!("u:{i}"),label:format!("Column {i}"),
        width:[150.,184.,135.,120.,155.,145.][i-1],editable:false}).collect()
}
fn rows(filtered:bool)->Vec<Row>{
    ((if filtered{3}else{1})..=155).map(|r|Row{key:format!("i:{r}"),cells:(1..=6).map(|c|
        if c==2{(if r<=2{"Alpha"}else if r<=102{"Beta"}else{"Gamma"}).to_owned()}else{format!("R{r}-{c}")}).collect()}).collect()
}
fn header()->Header{
    let cols=columns();
    let columns=cols.iter().map(|c|{
        let mut p=json!({"clear_allowed":false,"committed":{"kind":"absent"}});
        if c.key=="u:2"{
            p=json!({"clear_allowed":true,"committed":{"kind":"absent"},
                "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                "paged_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":37,"catalog_fingerprint":"a".repeat(64),
                    "grouping":"paged_flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["text"]}});
        }
        json!({"key":c.key,"caption":c.label,"visible":true,"mandatory":false,"eligible":true,"visibility":true,
            "move":false,"sort":true,"filter_active":false,"filter_summary":"","width_dip":c.width,"inline_filter":p})
    }).collect::<Vec<_>>();
    let h:Header=serde_json::from_value(json!({"stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},
        "columns":columns,"visible_order":cols.iter().map(|c|c.key.clone()).collect::<Vec<_>>(),"sort":[],"presets":[],
        "source_total":155,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":"Neutral",
        "inline_filter_profile":"b1"})).unwrap();h.validate().unwrap();h
}
fn read(h:&RuneHost)->Value{
    let ResultWire::Read(b)=h.owner_header_exchange(Request::Get(Instance{root:"Grid".into(),path:vec![]})).unwrap()else{panic!("root read")};
    serde_json::from_slice(&b).unwrap()
}
fn paged(h:&RuneHost,kind:&str,body:Value)->ResultWire{
    let mut f=body.as_object().unwrap().clone();f.insert("kind".into(),json!(kind));
    h.owner_header_exchange(crate::owner_header_wire::parse(&serde_json::to_vec(&json!({"op":"paged_facet","paged_facet":f})).unwrap()).unwrap()).unwrap()
}
fn paged_state(h:&RuneHost,s:&Scope)->Value{
    let ResultWire::Read(b)=paged(h,"state",json!({"scope":s}))else{panic!("paged state")};serde_json::from_slice(&b).unwrap()
}
fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,txt:&str)->crate::RuneEmbedInputV2{
    crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>()as u32,
        kind,modifiers:0,code:0,x:p[0],y:p[1],dx:0.,dy:0.,text:if txt.is_empty(){std::ptr::null()}else{txt.as_ptr().cast()},
        text_len:txt.len()as u32,reserved:0},attachment_generation:2,origin,native_sequence:seq,native_time_ms:seq,
        pointer_id:if origin==1||kind==5{1}else{0},button:if matches!(kind,2|3){1}else{0},flags}
}
fn click(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64,key:&str)->[f32;4]{
    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("actual marker {key}"));
    assert!(same_aperture(e.visible,e.rect)&&rt.state.owner_cell_ui.chooser_native.hits.contains_key(key));
    let pt=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];let scale=rt.core().env.scale;
    for kind in [2,3]{
        *seq+=1;let p=packet(kind,1,*seq,pt,if kind==3{1}else{0},"");let(tag,kept)=ing.packet(rt,&p).unwrap();assert!(!kept);
        let route=crate::gui::data_nav::owner_cell::input(rt,&p,"",scale,tag);
        if kind==2{assert!(matches!(route,Route::Handled));}
        else if key.ends_with("-apply"){assert!(matches!(route,Route::Handled));}
        else{assert!(matches!(route,Route::FilterFocusFrame));}
    }
    e.rect
}
fn release(rt:&mut Runtime<WindowState>,ing:&mut crate::gui::embedded::RetainedOwnerCellIngress,seq:&mut u64)->bool{
    *seq+=1;let p=packet(5,2,*seq,[0.,0.],0,"");let(tag,kept)=ing.packet(rt,&p).unwrap();
    if !kept{let scale=rt.core().env.scale;let _=crate::gui::data_nav::owner_cell::input(rt,&p,"",scale,tag);}
    kept
}
thread_local!{static COVER:std::cell::Cell<Option<[f32;4]>>=const{std::cell::Cell::new(None)};}
fn view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    let v=crate::gui::view::view(s,cx);
    if let Some([x,y,w,h])=COVER.with(|c|c.get()){
        v.child(el().key("foreign-paged-apply-cover").absolute(x,y).size(w,h).raise().fill(Color::srgb(0xAA5522)).inert().a11y_hidden())
    }else{v}
}
fn draw(rt:&mut Runtime<WindowState>,f:&mut u64,force:bool)->bool{
    if force{rt.invalidate();}
    let before=rt.core().semantic_view().drawn_gen();let digest=rt.core().instances_digest_key();
    rt.frame(1./60.);
    if !(rt.core().last_frame_paint_passes()>0&&rt.core().semantic_view().drawn_gen()>before&&rt.core().instances_digest_key().1>digest.1){return false}
    let s=rt.core().env.scale;let w=(rt.state.snapshot.tree.w*s).round()as u32;let h=(rt.state.snapshot.tree.h*s).round()as u32;
    let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();*f+=1;
    assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"unexpected actual body geometry");
    after_drawn(rt,*f);true
}
fn leaf(key:&str,value:&str,n:u64)->Value{json!({"key":key,"selector":{"kind":"value","value":{"kind":"text","value":value}},
    "caption":value,"enabled":true,"whole_subtree":false,"row_count":n})}

#[test]
fn paged_submitted_drawn_before_claim_exact_receipt_and_ack(){run_paged_submitted(false)}
#[cfg(target_pointer_width="64")]
#[test]
fn c2_readiness_waits_for_actual_submitted_paged_release_and_ack(){run_paged_submitted(true)}
fn run_paged_submitted(check_c2:bool){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for scale in [1.5,2.]{
        for mode in ["immediate","immediate_release","frame","release_frame","frame_release","foreign_cover","release_cover","late_key","geometry","focus"]{
            if check_c2&&mode!="release_frame"{continue}
            COVER.with(|c|c.set(None));
            let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
            let size=(790.,440.);let mut tree:crate::UiNode=serde_json::from_value(json!({
                "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
                "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
            tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
            let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
                snapshot:owner::Snapshot{columns:columns(),rows:rows(false),selection:Selection::Clear,sort:None}})).unwrap();
            host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
            let gui=host.open_embedded_gui().unwrap();let client=gui.client();
            let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
            client.owner_cell_native_scope(native).unwrap();let(raw,_)=host.owner_cell_read("Grid".into()).unwrap();let expected=BodyStamp::from(raw.stamp);
            host.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},expected)).unwrap();
            let scope:Scope=serde_json::from_value(read(&host)["scope"].clone()).unwrap();let mut header=header();
            let body=|prior:BodyStamp,filtered:bool|CellPatch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,
                snapshot:CellSnapshot{columns:columns(),rows:rows(filtered),sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
            host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header.clone(),body:body(expected,false)})).unwrap();
            let installed=read(&host);let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
            host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
            let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::from_snapshot(client.clone(),snap,None);
            state.owner_cell_ui.native(Some(native));let mut app=rune::AppSpec::without_init("Neutral actual paged flat",size,view);app.poll=Some(crate::gui::poll);
            let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
            let mut f=0;let mut seq=0;assert!(draw(&mut rt,&mut f,true));assert!(draw(&mut rt,&mut f,true));
            #[cfg(target_pointer_width="64")]
            if check_c2{assert_eq!(client.c2_test_readiness(scope.clone(),f).unwrap(),(Some(true),true));}
            let mut ing=crate::gui::embedded::RetainedOwnerCellIngress::new(1,2);
            let funnel=rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with("-facet-funnel-753a32"))).unwrap();
            click(&mut rt,&mut ing,&mut seq,&funnel);
            let token=event(&events,0,"table_paged_filter_choices_load");assert_eq!(token["catalogue"]["pair"],serde_json::to_value(pair).unwrap());
            paged(&host,"begin",json!({"token":token}));
            paged(&host,"resolve",json!({"token":token,"page":{"nodes":[leaf("v:a","Alpha",2),leaf("v:b","Beta",100),leaf("v:c","Gamma",53)],"next_cursor":null,"complete":true,"total":3}}));
            let pubid=paged_state(&host,&scope)["publication"]["identity"].clone();paged(&host,"adopt",json!({"publication":pubid}));
            let terminal=paged_state(&host,&scope)["terminal"].clone();paged(&host,"ack",json!({"terminal":terminal}));
            let acked=paged_state(&host,&scope);assert_eq!(acked["last_ack"],terminal);assert!(acked["terminal"].is_null());
            assert!(draw(&mut rt,&mut f,true));assert!(draw(&mut rt,&mut f,true));
            let pk=rt.state.owner_cell_ui.chooser_native.paged().unwrap().key();let toggle=format!("{pk}-toggle-{}",stable_suffix("v:a"));
            let actual_value=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(toggle.as_str())).unwrap();
            assert!(actual_value.label.as_deref().is_some_and(|s|s.contains("Alpha (2)")));
            click(&mut rt,&mut ing,&mut seq,&toggle);assert!(draw(&mut rt,&mut f,true));assert!(draw(&mut rt,&mut f,true));
            assert_eq!(events.0.lock().unwrap().len(),1);assert_eq!(read(&host)["actual"],installed["actual"]);
            let apply=format!("{pk}-apply");let marker=rt.state.owner_cell_ui.chooser_native.hits[&apply].clone();
            let old_drawn=rt.state.owner_cell_ui.chooser_native.drawn.unwrap();let old_hits=rt.state.owner_cell_ui.chooser_native.hits.len();
            let rect=click(&mut rt,&mut ing,&mut seq,&apply);
            let payload=event(&events,1,"table_header_offer");let receipt:Receipt=serde_json::from_value(payload.clone()).unwrap();
            assert_eq!(receipt.expected,pair);assert_eq!(receipt.scope,scope);assert!(receipt.valid()&&receipt.facet_witness.is_none()&&receipt.paged_facet_witness.is_some());
            let witness=&payload["paged_facet_witness"];assert_eq!(witness["gestures"].as_array().unwrap().len(),1);
            assert_eq!(witness["gestures"][0]["publication"],pubid);assert_eq!(witness["gestures"][0]["key"],"v:a");assert_eq!(witness["gestures"][0]["desired"],false);
            let Action::ApplyFilter{column,criterion}=receipt.action.clone()else{panic!("typed apply")};assert_eq!(column,"u:2");
            assert!(criterion.values.is_empty()&&criterion.selection.is_none()&&criterion.paged_selection.is_some());
            assert_eq!(payload["action"]["criterion"]["paged_selection"]["mode"],"exclude");
            assert_eq!(payload["action"]["criterion"]["paged_selection"]["rules"],json!([{"selector":{"kind":"value","value":{"kind":"text","value":"Alpha"}},"include":false}]));
            assert_eq!(read(&host)["transaction"]["phase"],"offered");
            assert!(rt.state.owner_cell_ui.chooser_native.paged().unwrap().submitted());
            let mut retained_release=false;let mut actual_fresh_draw=false;let mut actual_cover=false;let mut cover_above=false;let mut cover_top=false;
            if matches!(mode,"immediate_release"|"release_frame"|"release_cover"){retained_release=release(&mut rt,&mut ing,&mut seq);assert!(retained_release);assert_eq!(read(&host)["transaction"]["phase"],"offered");}
            if matches!(mode,"frame"|"frame_release"|"release_frame"|"foreign_cover"|"release_cover"){
                if matches!(mode,"foreign_cover"|"release_cover"){COVER.with(|c|c.set(Some(rect)));}
                actual_fresh_draw=draw(&mut rt,&mut f,true);assert!(actual_fresh_draw);
                if matches!(mode,"foreign_cover"|"release_cover"){
                    let cover=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some("foreign-paged-apply-cover")).unwrap();
                    let target=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(apply.as_str())).unwrap();
                    let [x,y,w,h]=target.rect;let idx=rt.core().node_index(&target.path).unwrap();
                    cover_above=!rt.core().drawn_above_node(idx,[x,y,x+w,y+h]).is_empty()&&
                        !strict_band_uncovered(&rt,&target,target.rect,&rt.elements(),&band_paint_positions(&rt));
                    cover_top=rt.elements_at_with(x+w*0.5,y+h*0.5,Pick::new().transparent(true)).first().is_some_and(|e|e.path()==cover.path);
                    actual_cover=same_aperture(cover.visible,cover.rect)&&cover.rect==rect&&cover.opacity>0.&&target.rect==rect&&cover_above&&cover_top;
                    assert!(actual_cover,"actual above-painted unskipped foreign obstruction: above={cover_above} top={cover_top}");
                }
                if mode=="frame_release"{retained_release=release(&mut rt,&mut ing,&mut seq);assert!(retained_release);}
            }
            // This case exercises the actual pre-routing native boundary, not a popup key handler.
            if mode=="late_key"{seq+=1;let p=packet(7,3,seq,[0.,0.],0,"Escape");assert!(!ing.packet(&mut rt,&p).unwrap().1);}
            if matches!(mode,"geometry"|"focus"){
                let mut next=native;
                if mode=="geometry"{next.geometry_epoch+=1;}else{next.focus_epoch+=1;next.interactive=false;rt.window_focus(false);}
                rt.state.owner_cell_ui.retire();client.owner_cell_native_scope(next).unwrap();rt.state.owner_cell_ui.native(Some(next));rt.invalidate();
            }
            let phase=read(&host)["transaction"]["phase"].clone();let new_hits=rt.state.owner_cell_ui.chooser_native.hits.len();
            let unchanged=root_pair_and_native_same(&rt,&scope,pair,old_drawn);
            let ack_stamp_changed;let mut popup_after_ack=false;let duplicate_ack_wake;let mut ack_actual_drawn=false;let mut ack_ready=false;let final_pair;
            if matches!(mode,"immediate"|"immediate_release"|"frame"|"release_frame"|"frame_release"){
                assert_eq!(phase,"offered");
                if !mode.starts_with("immediate"){
                    assert!(actual_fresh_draw&&unchanged&&new_hits==0&&new_hits<old_hits);
                    assert!(rt.state.owner_cell_ui.chooser_native.hits.is_empty()&&rt.state.owner_cell_ui.chooser_native.drawn.is_none());
                    assert!(rt.state.owner_cell_ui.chooser_native.paged_submission.as_ref().is_some_and(|p|!p.failed));
                    #[cfg(target_pointer_width="64")]
                    if check_c2{assert_eq!(client.c2_test_readiness(scope.clone(),f).unwrap(),(Some(false),false),
                        "C07 exact submitted receipt/release and actual Drawn remain ordinary authority");}
                }
                host.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();
                host.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
                header.columns[1].filter_active=true;header.columns[1].filter_summary="Exclude Alpha".into();
                header.columns[1].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
                header.stamp.filters+=1;header.source_total=153;
                host.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
                host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:header.clone(),body:body(pair.body,true)})).unwrap();
                final_pair=serde_json::from_value::<PairStamp>(read(&host)["actual"].clone()).unwrap();
                assert!(final_pair.body.successor(pair.body));
                host.owner_header_exchange(Request::Adopted(receipt.clone(),final_pair)).unwrap();
                host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                let before=client.snapshot(None).unwrap().unwrap().stamp;
                host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                let after=client.snapshot(None).unwrap().unwrap().stamp;ack_stamp_changed=after!=before;assert!(ack_stamp_changed);
                assert_eq!(read(&host)["presented"],false);
                host.owner_header_exchange(Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();
                duplicate_ack_wake=client.snapshot(None).unwrap().unwrap().stamp!=after;assert!(!duplicate_ack_wake);
                for _ in 0..4{ack_actual_drawn|=draw(&mut rt,&mut f,false);}
                let settled=read(&host);ack_ready=settled["presented"]==true&&settled["enabled"]==true;
                assert!(ack_actual_drawn&&ack_ready,"first exact published ACK gets actual fresh Drawn and ready root without input");
                assert!(rt.state.owner_cell_ui.chooser_native.paged().is_none());assert_eq!(read(&host)["header"]["source_total"],153);
                #[cfg(target_pointer_width="64")]
                if check_c2{
                    // Local submitted state must really settle; a subsequent
                    // actual fresh CPU Drawn (never a forced worker readiness)
                    // may now prove C2 eligibility.
                    let mut ready=false;
                    for _ in 0..4{
                        assert!(draw(&mut rt,&mut f,true));
                        if rt.state.owner_cell_ui.chooser_native.paged_submission.is_none()&&
                            client.c2_test_readiness(scope.clone(),f).unwrap()==(Some(true),true){ready=true;break}
                    }
                    assert!(ready,"actual fresh C2 readiness after exact paged release/ACK only");
                }
            }else{
                assert_eq!(phase,"terminal");let state=read(&host);
                assert_eq!(state["transaction"]["effect"],"rejected");assert_eq!(state["transaction"]["view"],"current");
                assert_eq!(state["actual"],installed["actual"]);assert_eq!(state["header"]["source_total"],155);
                assert!(host.owner_header_exchange(Request::Claim(receipt.clone())).is_err());
                if matches!(mode,"foreign_cover"|"release_cover"){assert!(actual_cover&&actual_fresh_draw&&unchanged);}
                // No source Apply. Exact first terminal ACK wakes actual presentation; duplicate is inert.
                let stamp=client.snapshot(None).unwrap().unwrap().stamp;
                host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
                let after=client.snapshot(None).unwrap().unwrap().stamp;ack_stamp_changed=after!=stamp;assert!(ack_stamp_changed);
                assert_eq!(read(&host)["presented"],false);
                host.owner_header_exchange(Request::Finish(receipt,Effect::Rejected,ViewResult::Current)).unwrap();
                duplicate_ack_wake=client.snapshot(None).unwrap().unwrap().stamp!=after;assert!(!duplicate_ack_wake);
                if !matches!(mode,"geometry"|"focus"){
                    for _ in 0..4{ack_actual_drawn|=draw(&mut rt,&mut f,false);}
                    let settled=read(&host);ack_ready=settled["presented"]==true&&settled["enabled"]==true;
                    assert!(ack_actual_drawn&&ack_ready,"first exact rejected ACK gets actual fresh Drawn and ready root without input");
                }
                popup_after_ack=rt.state.owner_cell_ui.chooser_native.paged().is_some();
                if !matches!(mode,"geometry"|"focus"){assert!(!popup_after_ack,"exact first ACK must settle submitted visual without another input");}
                final_pair=pair;
            }
            println!("PAGED-SUBMIT {}",json!({"dpi":scale*96.,"mode":mode,"phase":phase,"old_hits":old_hits,"new_hits":new_hits,
                "apply_marker_exact":marker.rect==rect,"actual_drawn":actual_fresh_draw,"cover":actual_cover,"cover_above":cover_above,"cover_top":cover_top,"retained_release":retained_release,
                "same_pair_and_native":unchanged,"ack_stamp_changed":ack_stamp_changed,"duplicate_ack_wake":duplicate_ack_wake,"ack_actual_drawn":ack_actual_drawn,"ack_ready":ack_ready,"popup_after_ack":popup_after_ack,
                "offers":events.0.lock().unwrap().len(),"source_total":read(&host)["header"]["source_total"]}));
            assert_eq!(events.0.lock().unwrap().len(),2);COVER.with(|c|c.set(None));
            host.owner_header_exchange(Request::RetireAt(scope,final_pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
        }
    }
}
fn root_pair_and_native_same(rt:&Runtime<WindowState>,scope:&Scope,pair:PairStamp,w:Drawn)->bool{
    let raw=rt.state.nav.tables.get(&scope.instance.root).and_then(|n|n.source.owner_cell.as_ref());
    render(&rt.state,scope,pair).is_some()&&raw.and_then(|r|rt.state.owner_cell_ui.lease(r.stamp,true))==Some(w.lease)
}
