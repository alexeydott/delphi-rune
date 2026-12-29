// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Actual worker/private Book+RawBook+UiNode and real EventTarget callback;
// trusted synthetic root Drawn only. No OS GUI, child renderer, source writes
// or portable provider claimed by this held test.
use super::*;
use crate::host::owner_header_detail_host::DetailRequest;
use crate::owner_header::{ColumnResize,WidthDip,detail::Relation,detail_tree_model::{Parent,Token,Publication,Terminal,actor::Reply}};
use crate::INVALID_SCHEMA;
use serde_json::json;
use std::{ffi::{c_char,c_void,CStr,CString},sync::{Mutex,atomic::{AtomicPtr,AtomicI32}}};
struct C2Capture{messages:Mutex<Vec<(String,String,String)>>,host:AtomicPtr<RuneHost>,reentrant:AtomicI32}
impl C2Capture{fn new()->Self{Self{messages:Mutex::new(vec![]),host:AtomicPtr::new(std::ptr::null_mut()),reentrant:AtomicI32::new(0)}}}
fn envelope(v:Value)->Vec<u8>{let mut v=v;v["version"]=json!(1);serde_json::to_vec(&json!({"op":"detail_tree","detail_tree":v})).unwrap()}
extern "C" fn c2_capture(user:*mut c_void,control:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{
        let c=&*(user as *const C2Capture);let read=|p:*const c_char|CStr::from_ptr(p).to_string_lossy().into_owned();
        let k=read(kind);let p=read(payload);if let Ok(mut m)=c.messages.lock(){m.push((read(control),k.clone(),p.clone()));}
        let host=c.host.load(Ordering::Acquire);
        if k=="table_detail_tree_load"&&!host.is_null(){
            if let Ok(token)=serde_json::from_str::<Token>(&p){
                let code=(&*host).c2_exchange_bytes(&envelope(json!({"kind":"begin_read","token":token}))).err().unwrap_or(crate::OK);
                c.reentrant.store(code,Ordering::Release);
            }
        }
    }
}
fn message(c:&C2Capture,i:usize)->Token{
    let m=c.messages.lock().unwrap();assert_eq!(m[i].0,"Grid");assert_eq!(m[i].1,"table_detail_tree_load");serde_json::from_str(&m[i].2).unwrap()
}
fn stat(h:&RuneHost,v:Value){assert!(matches!(h.c2_exchange_bytes(&envelope(v)),Ok(Reply::Status)))}
fn read_c2(h:&RuneHost,v:Value)->Value{
    let Reply::Read(b)=h.c2_exchange_bytes(&envelope(v)).unwrap()else{panic!("C2 read")};serde_json::from_slice(&b).unwrap()
}
fn state(h:&RuneHost,scope:&Scope)->Value{read_c2(h,json!({"kind":"state","scope":scope}))}
fn ack_c2(h:&RuneHost,scope:&Scope)->Terminal{
    let s=state(h,scope);let t:Terminal=serde_json::from_value(s["terminal"].clone()).unwrap();
    stat(h,json!({"kind":"ack","terminal":t}));assert_eq!(state(h,scope)["last_ack"],json!(t));t
}
fn rel(row:&str)->Relation{Relation{occurrence:row.into(),slot:"detail".into(),revision:1}}
fn draw_c2(h:&RuneHost,scope:&Scope,stamp:PairStamp,frame:u64)->(Drawn,ViewStamp){
    let s=scope.clone();h.run(move|st|{let w=Drawn{lease:st.owner_cells.lease("Grid").unwrap(),frame,pair:stamp};let origin=st.stamp;st.header_drawn(&s,origin,w)?;Ok((w,origin))}).unwrap()
}
fn pair_two(h:&RuneHost)->(Scope,PairStamp){
    // C2-specific actual root geometry before registration. The prior
    // shared C1 fixture is deliberately left unchanged.
    let thread=std::thread::current().id();
    let e=h.run(move|s|{
        *s=setup_for(thread);
        s.mutate(false,|s|{
            let root=s.tree.as_mut().ok_or(STALE)?;root.w=640.;root.h=480.;
            let grid=root.find("Grid",false).ok_or(STALE)?;grid.w=640.;grid.h=480.;
            root.find("Other",false).ok_or(STALE)?.visible=false;
            s.invalidate_geometry();
            Ok(BodyStamp::from(s.owner_cells.view("Grid")?.stamp))
        })
    }).unwrap();
    h.owner_header_exchange(Request::Register(Instance{root:"Grid".into(),path:vec![]},e)).unwrap();
    let scope:Scope=serde_json::from_value(host_read(h)["scope"].clone()).unwrap();
    let mut head=header(false);head.source_total=2;
    let w=|x|WidthDip::new(x).unwrap();head.columns[0].resize=Some(ColumnResize{min_width_dip:w(60.),max_width_dip:w(260.),pixel_ppi:None});
    let mut payload=body(e,false);if let Patch::ReplaceData{snapshot,..}=&mut payload{
        snapshot.rows[0].key="a".into();let mut b=snapshot.rows[0].clone();b.key="b".into();snapshot.rows.push(b);
    }else{panic!("root fixture body")}
    h.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected:e,header:head,body:payload})).unwrap();
    let s=host_read(h);let actual:PairStamp=serde_json::from_value(s["actual"].clone()).unwrap();
    h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(s["publication"]["identity"].clone()).unwrap())).unwrap();
    (scope,actual)
}
fn observe_actual_renderer(h:&RuneHost){
    let native=h.run(|s|s.cell_native.ok_or(STALE)).unwrap();
    let (_endpoint,c)=client(h);
    assert!(crate::gui::c2_test_retained_capability(c,native),"actual root visual capability");
}
fn child_payload(second:bool,rows:&[&str],relations:Vec<Relation>,token:&Token)->Value{
    let mut head=header(second);for col in &mut head.columns{col.eligible=false;col.visibility=false;col.movable=false;col.sort=false;col.resize=None;}
    head.source_total=rows.len() as u64;let (columns,body_rows)=data(second);
    let values=body_rows[0].cells.clone();
    let body_rows:Vec<_>=rows.iter().map(|r|Row{key:r.to_string(),cells:values.clone()}).collect();
    json!({"kind":"resolve","token":token,"header":head,"snapshot":{"columns":columns,"rows":body_rows,"sort":null,"active":null},"relations":relations})
}
fn mount_c2(h:&RuneHost,root:&Scope,token:&Token,second:bool,rows:&[&str],relations:Vec<Relation>)->Publication{
    stat(h,json!({"kind":"begin_read","token":token}));stat(h,json!({"kind":"returned","token":token}));
    stat(h,child_payload(second,rows,relations,token));
    let child=read_c2(h,json!({"kind":"child","token":token}));
    assert_eq!(child["adopted"],false);assert_eq!(child["snapshot"]["rows"].as_array().unwrap().len(),rows.len());
    let i:Publication=serde_json::from_value(child["publication"].clone()).unwrap();assert_eq!(i.token,*token);
    stat(h,json!({"kind":"adopt","publication":i}));assert_eq!(read_c2(h,json!({"kind":"child","token":token}))["adopted"],true);
    ack_c2(h,root);i
}
#[test]
fn c2_actual_passive_worker_two_siblings_grandchild_private_pairs_and_root_width_gate(){
    let capture=C2Capture::new();let h=RuneHost::start(Some(c2_capture),&capture as *const _ as *mut c_void).unwrap();
    capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,pair)=pair_two(&h);observe_actual_renderer(&h);let root_before=host_read(&h);let (_endpoint,c)=client(&h);
    let disabled=state(&h,&scope);assert_eq!(disabled["enabled"],false);
    // Deliberately inject a same-stamp, same HeaderRender COW root body drift
    // only inside the owned worker test, then restore the exact old node Arc.
    // Actual Enable must refuse to build catalogue from unpaired row content.
    let req=crate::owner_header::detail_tree_model::wire::parse_request(&envelope(json!({"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a"),rel("b")]}))).unwrap();
    let thread=std::thread::current().id();
    let denied=h.run(move|s|{
        let old=s.node("Grid",false)?.data_nav.clone().ok_or(STALE)?;
        let mut drift=old.clone();std::sync::Arc::make_mut(&mut drift.0).rows[0].cells[0]="unpaired drift".into();
        s.node("Grid",false)?.data_nav=Some(drift);
        let result=s.c2_dispatch(req,thread,false);
        s.node("Grid",false)?.data_nav=Some(old);
        Ok(result.err())
    }).unwrap();
    assert_eq!(denied,Some(STALE));assert_eq!(host_read(&h)["body_value"],root_before["body_value"]);assert_eq!(state(&h,&scope)["enabled"],false);
    stat(&h,json!({"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a"),rel("b")]}));
    let registry=state(&h,&scope)["registry"].as_u64().unwrap();
    let width=Action::SetColumnWidth{column:"i:1".into(),width_dip:WidthDip::new(140.).unwrap()};
    assert_eq!(h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,width.clone())).err(),Some(BUSY));
    assert_eq!(h.detail_internal_exchange(DetailRequest::Enable{scope:scope.clone(),expected:pair,relations:vec![]}).err(),Some(BUSY));
    assert_eq!(h.owner_header_exchange(Request::RetireAt(scope.clone(),pair)).err(),Some(BUSY));
    assert!(h.owner_header_close_pending());assert!(c.owner_header_detach_allowed().is_err());
    let (w,o)=draw_c2(&h,&scope,pair,1);
    c.c2_offer_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into()).unwrap();
    let a=message(&capture,0);assert_eq!(capture.reentrant.load(Ordering::Acquire),BUSY);
    let pa=mount_c2(&h,&scope,&a,false,&["same"],vec![rel("same")]);
    let (w,o)=draw_c2(&h,&scope,pair,2);
    c.c2_offer_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"b".into(),"detail".into()).unwrap();
    let b=message(&capture,1);let pb=mount_c2(&h,&scope,&b,true,&["same"],vec![]);
    let b_before=read_c2(&h,json!({"kind":"child","token":b}));
    let (w,o)=draw_c2(&h,&scope,pair,3);
    c.c2_offer_internal(scope.clone(),o,w,Parent::Branch(pa.scope.clone()),pa.pair,"same".into(),"detail".into()).unwrap();
    let g=message(&capture,2);let pg=mount_c2(&h,&scope,&g,false,&[],vec![]);
    assert_eq!(pg.scope.path.len(),2);assert_eq!(pg.scope.path[0],pa.scope.path[0]);assert_ne!(pa.scope.path,pb.scope.path);
    assert!(pa.serial<pb.token.nonce&&pb.serial<pg.token.nonce);
    let s=state(&h,&scope);assert_eq!(s["mounted"].as_array().unwrap().len(),3);
    assert_eq!(capture.messages.lock().unwrap().len(),3);
    assert_eq!(host_read(&h)["actual"],root_before["actual"]);assert_eq!(host_read(&h)["body_value"],root_before["body_value"]);
    let names=h.run(|st|Ok(st.owner_detail_tree.as_ref().unwrap().private_names_for_test())).unwrap();assert_eq!(names.len(),3);
    for name in names{
        assert!(!s.to_string().contains(&name));assert!(!b_before.to_string().contains(&name));
        assert!(h.owner_header_exchange(Request::Get(Instance{root:name.clone(),path:vec![]})).is_err());
        let n=name.clone();assert!(h.run(move|st|Ok(st.node(&n,false).is_err())).unwrap());
    }
    assert_eq!(h.c2_exchange_bytes(&envelope(json!({"kind":"collapse","branch":pa.scope,"expected":pa.pair,"publication":pa}))).err(),Some(BUSY));
    stat(&h,json!({"kind":"collapse","branch":pg.scope,"expected":pg.pair,"publication":pg}));
    assert_eq!(h.c2_exchange_bytes(&envelope(json!({"kind":"collapse","branch":pa.scope,"expected":pa.pair,"publication":pa}))).err(),Some(BUSY));
    let ga=ack_c2(&h,&scope);
    stat(&h,json!({"kind":"collapse","branch":pa.scope,"expected":pa.pair,"publication":pa}));
    stat(&h,json!({"kind":"ack","terminal":ga}));assert!(!state(&h,&scope)["terminal"].is_null());ack_c2(&h,&scope);
    assert_eq!(read_c2(&h,json!({"kind":"child","token":b})),b_before);
    assert_eq!(h.c2_exchange_bytes(&envelope(json!({"kind":"child","token":g}))).err(),Some(STALE));
    stat(&h,json!({"kind":"collapse","branch":pb.scope,"expected":pb.pair,"publication":pb}));ack_c2(&h,&scope);
    stat(&h,json!({"kind":"disable","scope":scope,"registry":registry}));assert_eq!(state(&h,&scope)["enabled"],false);
    assert!(matches!(h.owner_header_exchange(Request::ProgrammaticWidthAt(scope.clone(),pair,width.clone())),Ok(ResultWire::Status)));
    let receipt:crate::owner_header::Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
    assert_eq!(receipt.action,width);
    c.owner_cell_native_boundary(1,2,None).unwrap();h.owner_header_exchange(Request::Finish(receipt,Effect::Rejected,ViewResult::Current)).unwrap();
    // Actual legacy C1 enable/disable unchanged after held C2 exact disable.
    h.detail_internal_exchange(DetailRequest::Enable{scope:scope.clone(),expected:pair,relations:vec![Relation{occurrence:"a".into(),slot:"detail".into(),revision:1}]}).unwrap();
    h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}).unwrap();
    assert_eq!(host_read(&h)["actual"],root_before["actual"]);
    h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();assert!(!h.owner_header_close_pending());assert_eq!(capture.messages.lock().unwrap().len(),3);
}
#[test]
fn c2_actual_worker_pending_cancel_return_rejected_prepare_and_exact_ack(){
    let capture=C2Capture::new();let raw=crate::rune_host_create(Some(c2_capture),&capture as *const _ as *mut c_void);
    assert!(!raw.is_null());
    unsafe{
        let h=&*raw;capture.host.store(raw,Ordering::Release);
        let (scope,pair)=pair_two(h);observe_actual_renderer(h);let (_endpoint,c)=client(h);
        stat(h,json!({"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a"),rel("b")]}));
        let registry=state(h,&scope)["registry"].as_u64().unwrap();
        let (w,o)=draw_c2(h,&scope,pair,1);
        assert_eq!(c.c2_deliver_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into(),|_|Err(INVALID_SCHEMA)),Err(INVALID_SCHEMA));
        assert!(state(h,&scope)["pending"].is_null()&&capture.messages.lock().unwrap().is_empty());
        let (w,o)=draw_c2(h,&scope,pair,2);
        // Actual native geometry/focus epoch update AFTER mint, during
        // encoder, before prepared event fire. Known-undelivered no callback,
        // no terminal, and the exact old root Drawn is not reused.
        let moved=c.c2_deliver_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into(),|t|{
            c.owner_cell_native_scope(crate::host::NativeCellScope{session:1,attachment:2,geometry_epoch:2,focus_epoch:2,thread:std::thread::current().id(),interactive:true})?;
            serde_json::to_string(t).map_err(|_|INVALID_SCHEMA)
        });
        assert_eq!(moved,Err(STALE));assert!(state(h,&scope)["pending"].is_null()&&state(h,&scope)["terminal"].is_null()&&capture.messages.lock().unwrap().is_empty());
        let (w,o)=draw_c2(h,&scope,pair,3);
        assert_eq!(c.c2_deliver_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into(),|_|Ok("{}".into())),Err(INVALID_SCHEMA));
        assert!(state(h,&scope)["pending"].is_null()&&capture.messages.lock().unwrap().is_empty());
        let (w,o)=draw_c2(h,&scope,pair,4);c.c2_offer_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into()).unwrap();
        let a=message(&capture,0);
        let mut foreign=a.clone();foreign.nonce+=1;
        assert_eq!(h.c2_exchange_bytes(&envelope(json!({"kind":"begin_read","token":foreign}))).err(),Some(STALE));
        let stale_thread=std::thread::spawn(||std::thread::current().id()).join().unwrap();
        let req=crate::owner_header::detail_tree_model::wire::parse_request(&envelope(json!({"kind":"begin_read","token":a}))).unwrap();
        assert_eq!(h.run(move|s|s.c2_dispatch(req,stale_thread,false)).err(),Some(STALE));
        assert_eq!(capture.reentrant.load(Ordering::Acquire),BUSY);
        stat(h,json!({"kind":"begin_read","token":a}));stat(h,json!({"kind":"cancel","token":a}));
        let s=state(h,&scope);assert_eq!(s["pending"]["phase"],"borrowed");assert_eq!(s["pending"]["cancel"],true);assert!(s["terminal"].is_null());
        assert_eq!(crate::rune_host_destroy(raw),BUSY);
        assert_eq!(h.c2_exchange_bytes(&envelope(json!({"kind":"disable","scope":scope,"registry":registry}))).err(),Some(BUSY));
        stat(h,json!({"kind":"returned","token":a}));assert_eq!(state(h,&scope)["terminal"]["kind"],"cancelled");let old=ack_c2(h,&scope);
        let (w,o)=draw_c2(h,&scope,pair,5);c.c2_offer_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into()).unwrap();
        let b=message(&capture,1);assert!(b.nonce>a.nonce);stat(h,json!({"kind":"begin_read","token":b}));stat(h,json!({"kind":"returned","token":b}));
        // Typed shape and catalogue pass, but actual Pair presentation prepare
        // rejects foreign row height; exact private provisional abort first.
        let mut bad=child_payload(false,&["same"],vec![],&b);
        bad["snapshot"]["presentation"]=json!({"assets":[],"row_heights":[{"row":"missing","height_dip":30.0}],"cells":[]});
        assert!(h.c2_exchange_bytes(&envelope(bad)).is_err());
        let s=state(h,&scope);assert!(s["pending"].is_null());assert_eq!(s["terminal"]["kind"],"rejected");assert_eq!(s["mounted"].as_array().unwrap().len(),0);
        assert!(h.run(|s|Ok(s.owner_detail_tree.as_ref().unwrap().private_names_for_test().is_empty())).unwrap());
        stat(h,json!({"kind":"ack","terminal":old}));assert_eq!(state(h,&scope)["terminal"]["kind"],"rejected");ack_c2(h,&scope);
        let name=CString::new("Grid").unwrap();let kind=CString::new("table_detail_tree_load").unwrap();let data=CString::new("{}").unwrap();
        assert_eq!(crate::rune_bridge_emit_test_event(raw,name.as_ptr(),kind.as_ptr(),data.as_ptr()),STALE);
        assert_eq!(capture.messages.lock().unwrap().len(),2);
        stat(h,json!({"kind":"disable","scope":scope,"registry":registry}));
        // Reconstruct same root registry only after a fresh actual renderer
        // frame; exact latest Ack retained, old visual admission not reused.
        observe_actual_renderer(h);
        stat(h,json!({"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a")]}));
        let next=state(h,&scope)["registry"].as_u64().unwrap();assert!(next>registry);
        assert!(h.c2_exchange_bytes(&envelope(json!({"kind":"returned","token":b}))).is_err());
        stat(h,json!({"kind":"disable","scope":scope,"registry":next}));
        h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();capture.host.store(std::ptr::null_mut(),Ordering::Release);
        assert_eq!(crate::rune_host_destroy(raw),crate::OK);
    }
}

// Actual existing C ABI for status/read-only length+buffer contract. Unlike
// the internal held tests, exercise the raw parser, pointer mode and result
// dispatch. Test-only readiness is explicitly granted AFTER the unready
// public Enable denial and C1 fallback; still no HWND or child placement.
fn raw_status(raw:*mut RuneHost,v:Value)->Code{
    let b=serde_json::to_vec(&v).unwrap();
    unsafe{crate::owner_header_wire::rune_bridge_owner_table_header_v1(raw,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,std::ptr::null_mut())}
}
fn raw_c2_stat(raw:*mut RuneHost,mut v:Value)->Code{
    v["version"]=json!(1);raw_status(raw,json!({"op":"detail_tree","detail_tree":v}))
}
fn raw_c2_read(raw:*mut RuneHost,v:Value)->Value{
    let b=envelope(v);let mut required=0;
    let exchange=crate::owner_header_wire::rune_bridge_owner_table_header_v1;
    unsafe{
        assert_eq!(exchange(raw,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,std::ptr::null_mut()),crate::BAD_ARGUMENT);
        assert_eq!(exchange(raw,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,&mut required),crate::OK);
        assert!(required>1&&(required as usize)<=crate::MAX_INPUT_BYTES);
        let mut short=vec![0xa5;required as usize-1];let prev=required;
        assert_eq!(exchange(raw,b.as_ptr(),b.len()as u32,short.as_mut_ptr(),short.len()as u32,&mut required),crate::BUFFER_SHORT);
        assert_eq!(required,prev);assert!(short.iter().all(|x|*x==0xa5));
        let mut buf=vec![0;required as usize];
        assert_eq!(exchange(raw,b.as_ptr(),b.len()as u32,buf.as_mut_ptr(),buf.len()as u32,&mut required),crate::OK);
        assert_eq!(required as usize,buf.len());serde_json::from_slice(&buf).unwrap()
    }
}
#[test]
fn c2_raw69_disjoint_opt_in_readback_actual_passive_worker_and_c1_fallback(){
    let capture=C2Capture::new();let raw=crate::rune_host_create(Some(c2_capture),&capture as *const _ as *mut c_void);
    assert!(!raw.is_null());
    unsafe{
        let h=&*raw;capture.host.store(raw,Ordering::Release);
        let (scope,pair)=pair_two(h);let (_endpoint,c)=client(h);let original=host_read(h);
        let enable=json!({"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a")]});
        let disabled=raw_c2_read(raw,json!({"kind":"state","scope":scope}));
        assert_eq!(disabled["enabled"],false);assert_eq!(disabled["actual"],json!(pair));
        assert!(disabled["registry"].is_null()&&disabled["pending"].is_null()&&disabled["terminal"].is_null());
        assert_eq!(raw_c2_stat(raw,enable.clone()),UNSUPPORTED);
        let mut e=enable.clone();e["version"]=json!(1);
        for (key,extra) in [("scope",json!(scope)),("detail",json!({"kind":"state","scope":scope})),("facet",json!({"kind":"state","scope":scope})),("paged_facet",json!({"kind":"state","scope":scope})),("d1",Value::Null),("action",json!({"kind":"set_column_width","column":"i:1","width_dip":140})),("receipt",Value::Null)]{
            let mut mixed=json!({"op":"detail_tree","detail_tree":e});mixed[key]=extra;
            assert_eq!(raw_status(raw,mixed),INVALID_SCHEMA);
        }
        assert_eq!(raw_status(raw,json!({"op":"detail_tree","detail_tree":null})),INVALID_SCHEMA);
        assert_eq!(raw_status(raw,json!({"op":"detail","detail_tree":e})),INVALID_SCHEMA);
        let stale=Scope{owner_incarnation:scope.owner_incarnation+1,..scope.clone()};
        let invalid=envelope(json!({"kind":"state","scope":stale}));let mut required=0;
        assert_eq!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(raw,invalid.as_ptr(),invalid.len()as u32,std::ptr::null_mut(),0,&mut required),STALE);
        assert_eq!(required,0);assert_eq!(raw_c2_read(raw,json!({"kind":"state","scope":scope})),disabled);
        // The exact existing C1 public branch remains available in the same
        // real host while C2 is unready, no hidden registration/callback.
        assert_eq!(raw_status(raw,json!({"op":"detail","detail":{"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a")]}})),crate::OK);
        assert_eq!(raw_c2_read(raw,json!({"kind":"state","scope":scope})),disabled);
        assert_eq!(raw_c2_stat(raw,enable.clone()),UNSUPPORTED);
        assert_eq!(raw_status(raw,json!({"op":"detail","detail":{"kind":"disable","scope":scope}})),crate::OK);
        assert_eq!(host_read(h)["actual"],original["actual"]);assert!(capture.messages.lock().unwrap().is_empty());
        // Actual retained root paint and existing native lease, not a raw
        // caller-supplied readiness flag or synthetic worker latch.
        observe_actual_renderer(h);
        let b=envelope(enable.clone());let mut required=0;
        assert_eq!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(raw,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,&mut required),crate::BAD_ARGUMENT);
        assert_eq!(raw_c2_read(raw,json!({"kind":"state","scope":scope})),disabled);
        assert_eq!(raw_c2_stat(raw,enable.clone()),crate::OK);
        let active=raw_c2_read(raw,json!({"kind":"state","scope":scope}));
        let registry=active["registry"].as_u64().unwrap();assert_eq!(active["enabled"],true);
        assert_eq!(raw_status(raw,json!({"op":"detail","detail":{"kind":"enable","scope":scope,"expected":pair,"relations":[rel("a")]}})),BUSY);
        // Actual reserved synthetic event cannot mint any token.
        let c_name=CString::new("Grid").unwrap();let c_kind=CString::new("table_detail_tree_load").unwrap();let bare=CString::new("{}").unwrap();
        assert_eq!(crate::rune_bridge_emit_test_event(raw,c_name.as_ptr(),c_kind.as_ptr(),bare.as_ptr()),STALE);
        let (w,o)=draw_c2(h,&scope,pair,1);
        c.c2_offer_internal(scope.clone(),o,w,Parent::Root(scope.clone()),pair,"a".into(),"detail".into()).unwrap();
        let a=message(&capture,0);assert_eq!(capture.reentrant.load(Ordering::Acquire),BUSY);
        assert_eq!(raw_c2_read(raw,json!({"kind":"state","scope":scope}))["pending"]["token"],json!(a));
        assert_eq!(raw_c2_stat(raw,json!({"kind":"begin_read","token":a})),crate::OK);
        assert_eq!(raw_c2_stat(raw,json!({"kind":"returned","token":a})),crate::OK);
        assert_eq!(raw_c2_stat(raw,child_payload(false,&["same"],vec![],&a)),crate::OK);
        let staged=raw_c2_read(raw,json!({"kind":"child","token":a}));
        let p:Publication=serde_json::from_value(staged["publication"].clone()).unwrap();assert_eq!(staged["adopted"],false);
        assert_eq!(raw_c2_stat(raw,json!({"kind":"adopt","publication":p})),crate::OK);
        assert_eq!(raw_c2_read(raw,json!({"kind":"child","token":a}))["adopted"],true);
        let t:Terminal=serde_json::from_value(raw_c2_read(raw,json!({"kind":"state","scope":scope}))["terminal"].clone()).unwrap();
        assert_eq!(raw_c2_stat(raw,json!({"kind":"ack","terminal":t})),crate::OK);
        let private_names=h.run(|s|Ok(s.owner_detail_tree.as_ref().unwrap().private_names_for_test())).unwrap();
        assert_eq!(private_names.len(),1);assert!(!staged.to_string().contains(&private_names[0]));
        let private_get=serde_json::to_vec(&json!({"op":"get","instance":{"root":private_names[0],"path":[]}})).unwrap();
        let mut required=0;
        assert_ne!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(raw,private_get.as_ptr(),private_get.len()as u32,std::ptr::null_mut(),0,&mut required),crate::OK);
        let ordinary_child=serde_json::to_vec(&json!({"op":"get","instance":{"root":"Grid","path":p.scope.path}})).unwrap();
        assert_eq!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(raw,ordinary_child.as_ptr(),ordinary_child.len()as u32,std::ptr::null_mut(),0,&mut required),UNSUPPORTED);
        assert_eq!(raw_c2_stat(raw,json!({"kind":"collapse","branch":p.scope,"expected":p.pair,"publication":p})),crate::OK);
        let done:Terminal=serde_json::from_value(raw_c2_read(raw,json!({"kind":"state","scope":scope}))["terminal"].clone()).unwrap();
        assert_eq!(raw_c2_stat(raw,json!({"kind":"ack","terminal":done})),crate::OK);
        assert_eq!(raw_c2_stat(raw,json!({"kind":"disable","scope":scope,"registry":registry})),crate::OK);
        let after=raw_c2_read(raw,json!({"kind":"state","scope":scope}));assert_eq!(after["enabled"],false);assert_eq!(after["last_ack"],json!(done));
        // Even the dormant family retaining last ACK cannot claim exact
        // disabled current Pair while the actual raw node has same-stamp drift.
        let request=crate::owner_header_wire::parse(&envelope(json!({"kind":"state","scope":scope}))).unwrap();
        let Request::DetailTree(request)=request else{panic!("actual root tagged request")};
        let thread=std::thread::current().id();
        let denied=h.run(move|s|{
            let old=s.node("Grid",false)?.data_nav.clone().ok_or(STALE)?;
            let mut drift=old.clone();std::sync::Arc::make_mut(&mut drift.0).rows[0].cells[0]="dormant unpaired drift".into();
            s.node("Grid",false)?.data_nav=Some(drift);
            let result=s.c2_dispatch(request,thread,false);
            s.node("Grid",false)?.data_nav=Some(old);
            Ok(result.err())
        }).unwrap();
        assert_eq!(denied,Some(STALE));
        assert_eq!(raw_c2_read(raw,json!({"kind":"state","scope":scope})),after);
        assert_eq!(host_read(h)["body_value"],original["body_value"]);assert_eq!(capture.messages.lock().unwrap().len(),1);
        h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();capture.host.store(std::ptr::null_mut(),Ordering::Release);
        assert_eq!(crate::rune_host_destroy(raw),crate::OK);
    }
}

// Actual EventTarget leaf callback + posted synthetic owner fixture. Root
// retained CPU renderer readiness is actual; business Drawn and child
// action ingress are explicitly trusted synthetic plumbing only.
fn held_leaf_owner_scenario(scenario:crate::owner_header::detail_tree_model::actor::HostLeafScenario){
    use crate::owner_header::detail_tree_model::actor::{HostLeafReceiver,HostLeafScenario,run_actual_host_scenario};
    let capture=HostLeafReceiver::new();
    let callback=if scenario==HostLeafScenario::MissingCallback{None}else{Some(HostLeafReceiver::callback as crate::EventCallback)};
    let h=RuneHost::start(callback,&capture as *const _ as *mut c_void).unwrap();
    capture.bind(&h);
    let (scope,pair)=pair_two(&h);observe_actual_renderer(&h);
    let (_endpoint,client)=client(&h);
    run_actual_host_scenario(&h,&client,scope,pair,&capture,draw_c2,scenario);
}
#[test]
fn c2_leaf_host_actual_callback_posted_owner_apply_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Success);}
#[test]
fn c2_leaf_host_actual_posted_sibling_selection_filter_zero_clear(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Independent);}
#[test]
fn c2_leaf_host_missing_callback_no_mint(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::MissingCallback);}
#[test]
fn c2_leaf_host_known_unfired_encode_prepare_exact_cleanup(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Unfired);}
#[test]
fn c2_leaf_host_actual_prefire_drawn_retirement_no_fire(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::StaleBeforeFire);}
#[test]
fn c2_leaf_host_actual_ignored_no_call_negative_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Ignored);}
#[test]
fn c2_leaf_host_actual_callback_capture_unknown_sticky(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::LostCapture);}
#[test]
fn c2_leaf_host_actual_borrowed_lost_begin_cleanup_no_apply(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::LostBegin);}
#[test]
fn c2_leaf_host_actual_borrowed_rejected_return_negative_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Rejected);}
#[test]
fn c2_leaf_host_actual_effect_unknown_natural_return_no_repeat(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::Unknown);}
#[test]
fn c2_leaf_host_actual_postread_failure_after_effect_sticky(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::PostFailure);}
#[test]
fn c2_leaf_host_actual_provider_postreturn_drift_sticky(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::DriftAfterReturn);}
#[test]
fn c2_leaf_host_actual_local_close_after_effect_borrow_committed_exact_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::CloseAfterEffect);}
#[test]
fn c2_leaf_host_actual_preeffect_owner_denied_no_borrow_or_apply(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::PreeffectDenied);}
#[test]
fn c2_leaf_host_actual_local_close_before_effect_borrow_no_apply_exact_negative_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::CloseBeforeEffect);}
#[test]
fn c2_leaf_host_actual_ignored_same_witness_source_drift_sticky_no_ack(){held_leaf_owner_scenario(crate::owner_header::detail_tree_model::actor::HostLeafScenario::DeclineDrift);}
