// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Actual State/worker, real EventTarget delivery, synthetic trusted Drawn
// observations only. No native OS GUI, external provider, or DB.
use super::*;
use crate::host::owner_header_detail_host::{DetailRequest,DetailReply,DetailReadState,DetailTerminalKind};
use crate::owner_header::detail::{LoadToken,Relation};
use crate::owner_header::PublicationId;
use crate::INVALID_SCHEMA;
use std::{ffi::{c_char,c_void,CStr},sync::Mutex};
fn enable(h:&RuneHost,scope:&Scope,pair:PairStamp){
    h.detail_internal_exchange(DetailRequest::Enable{scope:scope.clone(),expected:pair,relations:vec![Relation{occurrence:"row".into(),slot:"rel".into(),revision:1}]}).unwrap();
}
fn read_detail(h:&RuneHost,scope:&Scope)->DetailReadState{
    let DetailReply::Read(r)=h.detail_internal_exchange(DetailRequest::Read{scope:scope.clone()}).unwrap()else{panic!("detail read")};r
}
fn ack(h:&RuneHost,scope:&Scope,k:DetailTerminalKind){
    let t=read_detail(h,scope).terminal.expect("exact terminal debt");assert_eq!(t.identity.kind,k);assert!(!t.acknowledged);
    h.detail_internal_exchange(DetailRequest::AckTerminal{identity:t.identity.clone()}).unwrap();
    let a=read_detail(h,scope).terminal.unwrap();assert_eq!(a.identity,t.identity);assert!(a.acknowledged);
}
fn fresh(h:&RuneHost,scope:&Scope,pair:PairStamp,frame:u64)->(Drawn,ViewStamp){
    let scope=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};let origin=s.stamp;s.header_drawn(&scope,origin,w)?;Ok((w,origin))}).unwrap()
}
fn native_view(c:&crate::host::GuiClient,geometry:u64,focus:u64){
    c.owner_cell_native_scope(crate::host::NativeCellScope{session:1,attachment:2,geometry_epoch:geometry,focus_epoch:focus,thread:std::thread::current().id(),interactive:true}).unwrap();
}
fn child_header(second:bool)->Header{let mut h=header(second);for c in &mut h.columns{c.eligible=false;c.visibility=false;c.movable=false;c.sort=false;}h}
fn child_snapshot(second:bool)->Snapshot{let (columns,rows)=data(second);Snapshot{columns,rows,sort:None,active:None,presentation:None}}
#[derive(Default)]struct Capture(Mutex<Vec<(String,String,String)>>);
extern "C" fn capture(user:*mut c_void,control:*const c_char,kind:*const c_char,payload:*const c_char){
    unsafe{let c=&*(user as *const Capture);let read=|p:*const c_char|CStr::from_ptr(p).to_string_lossy().into_owned();
        if let Ok(mut messages)=c.0.lock(){messages.push((read(control),read(kind),read(payload)));}}
}
fn message(c:&Capture,index:usize)->LoadToken{let m=c.0.lock().unwrap();assert_eq!(m[index].0,"Grid");assert_eq!(m[index].1,"table_detail_load");serde_json::from_str(&m[index].2).unwrap()}
fn actual_child(r:&DetailReadState)->Value{serde_json::from_slice(r.child.as_ref().expect("current exact child")).unwrap()}
#[test]
fn c1_actual_host_callback_preflight_and_child_worker_three_target_adopt(){
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,pair,_,_)=host_pair(&h);enable(&h,&scope,pair);
    let (_endpoint,c)=client(&h);let (w,origin)=fresh(&h,&scope,pair,2);
    assert_eq!(c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()),Err(crate::NO_CALLBACK));
    assert!(read_detail(&h,&scope).pending.is_none());h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
    let calls=Capture::default();let h=RuneHost::start(Some(capture),&calls as *const _ as *mut c_void).unwrap();
    let (scope,pair,_,_)=host_pair(&h);let root_before=host_read(&h);enable(&h,&scope,pair);let (_endpoint,c)=client(&h);
    let (w,origin)=fresh(&h,&scope,pair,2);
    assert_eq!(c.deliver_detail_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now(),|_|Err(INVALID_SCHEMA)),Err(INVALID_SCHEMA));
    assert!(calls.0.lock().unwrap().is_empty()&&read_detail(&h,&scope).pending.is_none());
    let (w,origin)=fresh(&h,&scope,pair,3);
    c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()).unwrap();let token=message(&calls,0);
    assert_eq!(calls.0.lock().unwrap().len(),1);assert_eq!(read_detail(&h,&scope).pending.as_ref(),Some(&token));
    assert_eq!(c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()),Err(BUSY));
    assert_eq!(c.owner_header_offer(scope.clone(),origin,w,Action::SetColumnVisible{column:"u:1".into(),visible:true},Instant::now()),Err(BUSY));
    assert!(matches!(h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:pair,header:header(false),body:body(pair.body,false)})),Err(BUSY)));
    h.detail_internal_exchange(DetailRequest::Resolve{token:token.clone(),header:child_header(true),snapshot:child_snapshot(true)}).unwrap();
    let out=actual_child(&read_detail(&h,&scope));let child_scope:Scope=serde_json::from_value(out["scope"].clone()).unwrap();let child_stamp:PairStamp=serde_json::from_value(out["actual"].clone()).unwrap();let id:PublicationId=serde_json::from_value(out["publication"]["identity"].clone()).unwrap();
    assert_eq!(child_scope.instance.path[0].master_occurrence,"row");assert_eq!(out["publication"]["phase"],"pending_adoption");assert_eq!(out["body_value"]["snapshot"]["rows"][0]["cells"],serde_json::json!(["A","B"]));
    assert_eq!(host_read(&h)["actual"],root_before["actual"]);assert_eq!(host_read(&h)["body_value"],root_before["body_value"]);
    assert!(h.run(|s|Ok(s.node("Grid",false)?.owner_detail_view.is_none())).unwrap());
    // Real worker raw-native publication clones the parent Spec while
    // preserving its immutable HeaderRender and authoritative BodyStamp.
    let before_parent=h.run(|s|s.cell_spec("Grid")).unwrap();native_view(&c,2,2);
    let resized_parent=h.run(|s|s.cell_spec("Grid")).unwrap();
    assert!(!std::sync::Arc::ptr_eq(&before_parent,&resized_parent));
    assert!(std::sync::Arc::ptr_eq(before_parent.owner_header.as_ref().unwrap(),resized_parent.owner_header.as_ref().unwrap()));
    assert_eq!(BodyStamp::from(resized_parent.owner_cell.as_ref().unwrap().stamp),pair.body);
    h.detail_internal_exchange(DetailRequest::Adopt{token:token.clone(),publication:id.clone()}).unwrap();
    let mut snap=c.snapshot(None).unwrap().unwrap();let parent=snap.tree.find("Grid",false).unwrap();let view=parent.owner_detail_view.as_ref().unwrap();
    assert!(view.matches_parent(&parent.data_nav.as_ref().unwrap().0));assert_eq!(view.scope(),&child_scope);
    let child=view.node();assert_eq!(child.data_nav.as_ref().unwrap().0.owner_header.as_ref().unwrap().pair,child_stamp);
    assert_eq!(child.data_nav.as_ref().unwrap().0.rows[0].cells,vec!["A","B"]);
    native_view(&c,3,3);let latest=h.run(|s|s.cell_spec("Grid")).unwrap();
    assert!(!std::sync::Arc::ptr_eq(&resized_parent,&latest));
    assert!(std::sync::Arc::ptr_eq(latest.owner_header.as_ref().unwrap(),resized_parent.owner_header.as_ref().unwrap()));
    assert_eq!(BodyStamp::from(latest.owner_cell.as_ref().unwrap().stamp),pair.body);
    let mut latest_snapshot=c.snapshot(None).unwrap().unwrap();let latest_node=latest_snapshot.tree.find("Grid",false).unwrap();
    assert!(latest_node.owner_detail_view.as_ref().unwrap().matches_parent(&latest_node.data_nav.as_ref().unwrap().0));
    assert!(view.matches_parent(&latest));
    assert!(h.owner_header_close_pending());assert_eq!(c.owner_header_detach_allowed(),Err(BUSY));
    assert!(matches!(h.owner_header_exchange(Request::RetireAt(scope.clone(),pair)),Err(BUSY)));
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}),Err(BUSY)));
    h.detail_internal_exchange(DetailRequest::Collapse{token:token.clone(),scope:child_scope,expected:child_stamp}).unwrap();
    assert!(!view.matches_parent(&parent.data_nav.as_ref().unwrap().0));assert!(read_detail(&h,&scope).child.is_none());assert!(matches!(h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}),Err(BUSY)));ack(&h,&scope,DetailTerminalKind::Collapsed);
    // A true source refresh is permitted only after exact child retirement
    // and publishes a new HeaderRender even when the column layout matches.
    let mut changed=body(pair.body,false);if let Patch::ReplaceData{snapshot,..}=&mut changed{snapshot.rows[0].cells[0]="Master changed".into();}else{unreachable!()}
    h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:pair,header:header(false),body:changed})).unwrap();
    let refresh=host_read(&h);let actual:PairStamp=serde_json::from_value(refresh["actual"].clone()).unwrap();
    let publication:PublicationId=serde_json::from_value(refresh["publication"]["identity"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(publication)).unwrap();
    let replacement=h.run(|s|s.cell_spec("Grid")).unwrap();assert!(!std::sync::Arc::ptr_eq(latest.owner_header.as_ref().unwrap(),replacement.owner_header.as_ref().unwrap()));
    assert!(actual.body.successor(pair.body));assert_eq!(replacement.rows[0].cells[0],"Master changed");assert!(!view.matches_parent(&replacement));
    h.detail_internal_exchange(DetailRequest::Rebind{scope:scope.clone(),expected:actual,relations:vec![Relation{occurrence:"row".into(),slot:"rel".into(),revision:2}]}).unwrap();
    h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert!(!h.owner_header_close_pending());
}
#[test]
fn c1_actual_host_malformed_pair_spends_only_token_and_never_swaps_master(){
    let calls=Capture::default();let h=RuneHost::start(Some(capture),&calls as *const _ as *mut c_void).unwrap();
    let (scope,pair,_,_)=host_pair(&h);let root_before=host_read(&h);enable(&h,&scope,pair);let (_endpoint,c)=client(&h);
    let (w,origin)=fresh(&h,&scope,pair,2);c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()).unwrap();let stale=message(&calls,0);
    // Valid records, but authoritative header has two columns and actual body
    // has one: existing worker Pair check rejects before no-fail swap.
    assert!(h.detail_internal_exchange(DetailRequest::Resolve{token:stale.clone(),header:child_header(true),snapshot:child_snapshot(false)}).is_err());
    let r=read_detail(&h,&scope);assert!(r.pending.is_none()&&r.mounted.is_none()&&r.child.is_none());assert_eq!(r.terminal.as_ref().unwrap().identity.token,stale);ack(&h,&scope,DetailTerminalKind::Rejected);
    assert_eq!(host_read(&h)["body_value"],root_before["body_value"]);assert_eq!(host_read(&h)["actual"],root_before["actual"]);
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Resolve{token:stale.clone(),header:child_header(true),snapshot:child_snapshot(true)}),Err(STALE)));
    let (w,origin)=fresh(&h,&scope,pair,3);c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()).unwrap();let live=message(&calls,1);assert_ne!(stale,live);
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Cancel{token:stale}),Err(STALE)));
    h.detail_internal_exchange(DetailRequest::Cancel{token:live}).unwrap();assert!(read_detail(&h,&scope).pending.is_none());ack(&h,&scope,DetailTerminalKind::Cancelled);
    // The posted read token is bounded; an expired late response is canceled
    // without a second callback, child publication, or parent change.
    let (w,origin)=fresh(&h,&scope,pair,4);
    let old=Instant::now().checked_sub(std::time::Duration::from_secs(31)).unwrap();
    c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),old).unwrap();let expired=message(&calls,2);
    // A pending no-reply token remains a real Busy debt until explicit
    // Cancel or owner Resolve rejects by age. No automatic timer in C1w.
    assert_eq!(read_detail(&h,&scope).pending.as_ref(),Some(&expired));assert!(matches!(h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}),Err(BUSY)));
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Resolve{token:expired,header:child_header(false),snapshot:child_snapshot(false)}),Err(STALE)));
    assert_eq!(calls.0.lock().unwrap().len(),3);assert!(read_detail(&h,&scope).pending.is_none());assert!(read_detail(&h,&scope).child.is_none());ack(&h,&scope,DetailTerminalKind::Rejected);
    assert_eq!(host_read(&h)["actual"],root_before["actual"]);
    h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
}
#[test]
fn c1_actual_host_pending_child_explicit_discard_no_visual_or_root_bypass(){
    let calls=Capture::default();let h=RuneHost::start(Some(capture),&calls as *const _ as *mut c_void).unwrap();let (scope,pair,_,_)=host_pair(&h);enable(&h,&scope,pair);let (_endpoint,c)=client(&h);
    let (w,origin)=fresh(&h,&scope,pair,2);c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()).unwrap();let t=message(&calls,0);
    h.detail_internal_exchange(DetailRequest::Resolve{token:t.clone(),header:child_header(false),snapshot:child_snapshot(false)}).unwrap();
    let r=actual_child(&read_detail(&h,&scope));let id:PublicationId=serde_json::from_value(r["publication"]["identity"].clone()).unwrap();
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Collapse{token:t.clone(),scope:id.scope.clone(),expected:id.actual}),Err(BUSY)));
    assert!(matches!(h.owner_header_exchange(Request::RetireAt(scope.clone(),pair)),Err(BUSY)));
    let mut wrong=id.clone();wrong.serial+=1;assert!(matches!(h.detail_internal_exchange(DetailRequest::DiscardPending{token:t.clone(),publication:wrong}),Err(STALE)));
    h.detail_internal_exchange(DetailRequest::DiscardPending{token:t.clone(),publication:id.clone()}).unwrap();ack(&h,&scope,DetailTerminalKind::Discarded);
    assert!(matches!(h.detail_internal_exchange(DetailRequest::Adopt{token:t,publication:id}),Err(STALE)));
    assert!(h.run(|s|Ok(s.node("Grid",false)?.owner_detail_view.is_none())).unwrap());
    h.detail_internal_exchange(DetailRequest::Rebind{scope:scope.clone(),expected:pair,relations:vec![Relation{occurrence:"row".into(),slot:"rel".into(),revision:2}]}).unwrap();
    h.detail_internal_exchange(DetailRequest::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
}

// C1t exact test-held nested wire. No public root parser or ABI route exists.
use crate::host::owner_header_detail_wire::{self as detail_wire,WireReply};
fn envelope(kind:&str,mut kv:Value)->Vec<u8>{kv.as_object_mut().unwrap().insert("kind".into(),Value::String(kind.into()));serde_json::to_vec(&serde_json::json!({"op":"detail","detail":kv})).unwrap()}
fn wire_status(h:&RuneHost,k:&str,kv:Value){assert!(matches!(h.detail_wire_exchange(&envelope(k,kv)).unwrap(),WireReply::Status));}
fn wire_read(h:&RuneHost,k:&str,kv:Value)->Value{
    let WireReply::Read(b)=h.detail_wire_exchange(&envelope(k,kv)).unwrap()else{panic!("detail read wire")};serde_json::from_slice(&b).unwrap()
}
fn detached_snapshot()->Value{serde_json::json!({"columns":[{"key":"i:1","label":"same","width":120.0,"editable":false}],"rows":[{"key":"row","cells":["Child"]}],"sort":null,"active":null})}
#[test]
fn c1t_detail_wire_exact_named_shape_and_bounded_single_relation(){
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,pair,_,_)=host_pair(&h);
    let args=serde_json::json!({"scope":scope});let good=envelope("state",args.clone());assert!(detail_wire::parse(&good).is_ok());
    let s=String::from_utf8(good).unwrap();
    for bad in [s.replace("\"op\":\"detail\"","\"op\":\"detail\",\"op\":\"detail\""),
        s.replace("\"kind\":\"state\"","\"kind\":\"state\",\"kind\":\"state\""),
        s.replace("\"kind\":\"state\"","\"kind\":\"state\",\"token\":null"),
        s.replace("\"kind\":\"state\"","\"kind\":\"state\",\"bogus\":1"),
        s.replace("\"detail\":{","\"extra\":0,\"detail\":{")]{assert_ne!(bad,s);assert_eq!(detail_wire::parse(bad.as_bytes()).err(),Some(INVALID_SCHEMA));}
    for bad in [r#"{"op":"detail","detail":[]}"#,r#"{"op":"detail","detail":null}"#,r#"{"op":"detail","detail":{"kind":"state","scope":[]}}"#,r#"{"op":"get","detail":{"kind":"state"}}"#]{assert_eq!(detail_wire::parse(bad.as_bytes()).err(),Some(INVALID_SCHEMA));}
    let rel=serde_json::json!({"occurrence":"row","slot":"rel","revision":1});
    let one=serde_json::json!({"scope":scope,"expected":pair,"relations":[rel]});assert!(detail_wire::parse(&envelope("enable",one.clone())).is_ok());
    let mut duplicate=one.clone();duplicate["relations"]=serde_json::json!([{"occurrence":"row","slot":"rel","revision":1},{"occurrence":"row","slot":"other","revision":2}]);assert_eq!(detail_wire::parse(&envelope("enable",duplicate)).err(),Some(INVALID_SCHEMA));
    let mut too_many=one.clone();too_many["relations"]=Value::Array(vec![rel;4097]);assert_eq!(detail_wire::parse(&envelope("enable",too_many)).err(),Some(crate::OUT_OF_RANGE));
    let mut foreign=scope.clone();foreign.instance.path.push(crate::owner_header::Occurrence{master_occurrence:"row".into(),relation:"rel".into()});
    assert_eq!(detail_wire::parse(&envelope("state",serde_json::json!({"scope":foreign}))).err(),Some(INVALID_SCHEMA));
    // Original ordinary root parser still does not admit depth1.
    let ordinary=serde_json::to_vec(&serde_json::json!({"op":"get","instance":foreign.instance})).unwrap();assert_eq!(crate::owner_header_wire::parse(&ordinary).err(),Some(crate::UNSUPPORTED));
    h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
}
#[test]
fn c1t_actual_worker_wire_separate_state_and_child_read_exact_posted_turn(){
    let calls=Capture::default();let h=RuneHost::start(Some(capture),&calls as *const _ as *mut c_void).unwrap();let (scope,pair,_,_)=host_pair(&h);let root_before=host_read(&h);
    let statearg=serde_json::json!({"scope":scope});let inactive=wire_read(&h,"state",statearg.clone());assert_eq!(inactive["scope"],statearg["scope"]);assert_eq!(inactive["enabled"],false);
    for k in ["parent_pair","registry_incarnation","pending","mounted","terminal"]{assert!(inactive[k].is_null());}
    let mut wrong=scope.clone();wrong.lease+=1;assert!(matches!(h.detail_wire_exchange(&envelope("state",serde_json::json!({"scope":wrong}))),Err(STALE)));
    wire_status(&h,"enable",serde_json::json!({"scope":scope,"expected":pair,"relations":[{"occurrence":"row","slot":"rel","revision":1}]}));
    let active=wire_read(&h,"state",statearg.clone());assert_eq!(active["enabled"],true);assert_eq!(active["parent_pair"],serde_json::to_value(pair).unwrap());assert!(active["registry_incarnation"].as_u64().is_some_and(|v|v!=0));assert!(active["pending"].is_null()&&active["mounted"].is_null());
    let (_ep,c)=client(&h);let (w,origin)=fresh(&h,&scope,pair,2);c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()).unwrap();let token=message(&calls,0);assert_eq!(calls.0.lock().unwrap().len(),1);
    let pending=wire_read(&h,"state",statearg.clone());assert_eq!(pending["pending"],serde_json::to_value(&token).unwrap());assert!(pending["mounted"].is_null());assert!(pending.get("child").is_none());
    let childarg=serde_json::json!({"token":token});assert!(matches!(h.detail_wire_exchange(&envelope("child",childarg.clone())),Err(STALE)));
    let mut resolve=serde_json::json!({"token":token,"header":child_header(false),"snapshot":detached_snapshot()});let mut bad=resolve.clone();bad["token"]["nonce"]=0.into();assert!(matches!(h.detail_wire_exchange(&envelope("resolve",bad)),Err(INVALID_SCHEMA)));
    let mut bad=resolve.clone();bad["snapshot"]["columns"][0]["editable"]=true.into();assert!(matches!(h.detail_wire_exchange(&envelope("resolve",bad)),Err(INVALID_SCHEMA)));
    let mut bad=resolve.clone();bad["header"]=serde_json::to_value(header(false)).unwrap();assert!(matches!(h.detail_wire_exchange(&envelope("resolve",bad)),Err(INVALID_SCHEMA)));
    // Rejected malformed wire neither consumes a token nor touches parent.
    assert_eq!(wire_read(&h,"state",statearg.clone()),pending);assert_eq!(host_read(&h)["actual"],root_before["actual"]);
    let good=String::from_utf8(envelope("resolve",resolve.clone())).unwrap();let duplicate=good.replace("\"nonce\":","\"nonce\":1,\"nonce\":");assert_ne!(duplicate,good);assert!(matches!(h.detail_wire_exchange(duplicate.as_bytes()),Err(INVALID_SCHEMA)));
    // No callback reentry/effect. Real owning posted thread calls once.
    wire_status(&h,"resolve",std::mem::take(&mut resolve));let mounted=wire_read(&h,"state",statearg.clone());assert!(mounted["pending"].is_null());assert_eq!(mounted["mounted"],serde_json::to_value(&token).unwrap());assert!(mounted.get("body_value").is_none());
    let child=wire_read(&h,"child",childarg.clone());assert_eq!(child["scope"]["instance"]["path"][0]["master_occurrence"],"row");assert_eq!(child["body_value"]["snapshot"]["rows"][0]["cells"],serde_json::json!(["Child"]));assert_eq!(child["publication"]["phase"],"pending_adoption");
    let id=child["publication"]["identity"].clone();let mut bad=id.clone();bad["kind"]="refresh".into();assert!(matches!(h.detail_wire_exchange(&envelope("adopt",serde_json::json!({"token":token,"publication":bad}))),Err(INVALID_SCHEMA)));
    wire_status(&h,"adopt",serde_json::json!({"token":token,"publication":id}));assert_eq!(wire_read(&h,"child",childarg.clone())["publication"]["phase"],"adopted");
    assert_eq!(host_read(&h)["body_value"],root_before["body_value"]);assert!(h.owner_header_close_pending());
    wire_status(&h,"collapse",serde_json::json!({"token":token,"scope":child["scope"],"expected":child["actual"]}));
    assert!(matches!(h.detail_wire_exchange(&envelope("child",childarg)),Err(STALE)));let empty=wire_read(&h,"state",statearg.clone());assert!(empty["pending"].is_null()&&empty["mounted"].is_null());
    // Exact terminal evidence, not absence inference. Unacknowledged collapse
    // vetoes root retire, Disable, rebind and another real offer. Wrong ACK
    // is inert even if structurally valid; exact ACK repeated is readback.
    let terminal=empty["terminal"].clone();assert_eq!(terminal["identity"]["token"],serde_json::to_value(&token).unwrap());assert_eq!(terminal["identity"]["kind"],"collapsed");assert_eq!(terminal["identity"]["publication"],child["publication"]["identity"]);assert_eq!(terminal["acknowledged"],false);
    assert!(matches!(h.detail_wire_exchange(&envelope("disable",statearg.clone())),Err(BUSY)));assert!(matches!(h.owner_header_exchange(Request::RetireAt(scope.clone(),pair)),Err(BUSY)));
    let (w,origin)=fresh(&h,&scope,pair,3);assert_eq!(c.detail_offer_internal(scope.clone(),origin,w,"row".into(),"rel".into(),Instant::now()),Err(BUSY));
    let mut bad=terminal["identity"].clone();bad["kind"]="discarded".into();assert!(matches!(h.detail_wire_exchange(&envelope("ack",serde_json::json!({"terminal":bad}))),Err(STALE)));
    let exact=serde_json::json!({"terminal":terminal["identity"]});wire_status(&h,"ack",exact.clone());wire_status(&h,"ack",exact);
    let acknowledged=wire_read(&h,"state",statearg.clone());assert_eq!(acknowledged["terminal"]["identity"],terminal["identity"]);assert_eq!(acknowledged["terminal"]["acknowledged"],true);
    wire_status(&h,"disable",statearg.clone());assert_eq!(wire_read(&h,"state",statearg)["enabled"],false);h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();assert!(!h.owner_header_close_pending());
}

#[test]
fn c1t_public_detail_exchange_reserved_synthetic_and_exact_cross_lane_terminal(){
    use std::ffi::CString;
    use crate::owner_header::detail::{DetailIntent,DetailIntentKind};
    let calls=Capture::default();let mut h=RuneHost::start(Some(capture),&calls as *const _ as *mut c_void).unwrap();let (scope,pair,_,_)=host_pair(&h);
    let statearg=serde_json::json!({"scope":scope});let get=envelope("state",statearg.clone());let mut n=0u32;
    let hp=&mut h as *mut RuneHost;
    unsafe{
        assert_eq!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(hp,get.as_ptr(),get.len() as u32,std::ptr::null_mut(),0,&mut n),crate::OK);
        assert!(n>0);let mut b=vec![0;n as usize];assert_eq!(crate::owner_header_wire::rune_bridge_owner_table_header_v1(hp,get.as_ptr(),get.len() as u32,b.as_mut_ptr(),n,&mut n),crate::OK);
        assert_eq!(serde_json::from_slice::<Value>(&b).unwrap()["enabled"],false);
    }
    wire_status(&h,"enable",serde_json::json!({"scope":scope,"expected":pair,"relations":[{"occurrence":"row","slot":"rel","revision":1}]}));
    let name=CString::new("Grid").unwrap();let bogus=CString::new("{} ").unwrap();for k in ["table_header_offer","table_detail_load"]{
        let kind=CString::new(k).unwrap();assert_eq!(unsafe{crate::rune_bridge_emit_test_event(hp,name.as_ptr(),kind.as_ptr(),bogus.as_ptr())},STALE);
    }
    assert!(calls.0.lock().unwrap().is_empty());assert!(wire_read(&h,"state",statearg.clone())["pending"].is_null());
    let intent=|h:&RuneHost|->DetailIntent{h.run(|s|Ok(s.node("Grid",false)?.owner_detail_catalogue.as_ref().unwrap().intent("row").unwrap())).unwrap()};
    let (_ep,c)=client(&h);let (w,origin)=fresh(&h,&scope,pair,2);let open=intent(&h);assert_eq!(open.kind,DetailIntentKind::Expand);
    let mut stale=open.clone();stale.relation.revision+=1;assert_eq!(c.detail_toggle(scope.clone(),origin,w,stale,Instant::now()),Err(STALE));assert!(calls.0.lock().unwrap().is_empty());
    c.detail_toggle(scope.clone(),origin,w,open,Instant::now()).unwrap();let first=message(&calls,0);
    let (w,origin)=fresh(&h,&scope,pair,3);let cancel=intent(&h);assert!(matches!(&cancel.kind,DetailIntentKind::Cancel(t)if t==&first));
    c.detail_toggle(scope.clone(),origin,w,cancel,Instant::now()).unwrap();let term=wire_read(&h,"state",statearg.clone())["terminal"]["identity"].clone();
    assert_eq!(term["kind"],"cancelled");assert_eq!(term["token"],serde_json::to_value(first).unwrap());
    let old_ack=serde_json::json!({"terminal":term});wire_status(&h,"ack",old_ack.clone());
    // New detail pending leaves acknowledged old identity available to a
    // local owner recovering a lost previous ACK. Canceling newer before
    // that read would replace the exact terminal, so owner orders readback.
    let (w,origin)=fresh(&h,&scope,pair,4);c.detail_toggle(scope.clone(),origin,w,intent(&h),Instant::now()).unwrap();let second=message(&calls,1);
    let state=wire_read(&h,"state",statearg.clone());assert_eq!(state["terminal"]["identity"],old_ack["terminal"]);assert_eq!(state["terminal"]["acknowledged"],true);wire_status(&h,"ack",old_ack.clone());
    wire_status(&h,"cancel",serde_json::json!({"token":second}));let t2=wire_read(&h,"state",statearg.clone())["terminal"]["identity"].clone();assert!(matches!(h.detail_wire_exchange(&envelope("ack",old_ack)),Err(STALE)));wire_status(&h,"ack",serde_json::json!({"terminal":t2}));
    // Conversely a root acknowledged receipt can be retained when a new
    // detail request arrives. An owner with a lost local root ACK settles
    // the never-read ignored detail first, then re-reads exact root Finish.
    let (w,origin)=fresh(&h,&scope,pair,5);c.owner_header_offer(scope.clone(),origin,w,Action::SetColumnVisible{column:"u:1".into(),visible:true},Instant::now()).unwrap();
    let root_receipt:Receipt={let captured=calls.0.lock().unwrap();assert_eq!(captured[2].1,"table_header_offer");serde_json::from_str(&captured[2].2).unwrap()};
    h.owner_header_exchange(Request::Decline(root_receipt.clone())).unwrap();h.owner_header_exchange(Request::Finish(root_receipt.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
    let (w,origin)=fresh(&h,&scope,pair,6);c.detail_toggle(scope.clone(),origin,w,intent(&h),Instant::now()).unwrap();let ignored=message(&calls,3);
    assert!(matches!(h.owner_header_exchange(Request::Finish(root_receipt.clone(),Effect::Rejected,ViewResult::Current)),Err(BUSY)));
    wire_status(&h,"cancel",serde_json::json!({"token":ignored}));let t3=wire_read(&h,"state",statearg.clone())["terminal"]["identity"].clone();wire_status(&h,"ack",serde_json::json!({"terminal":t3}));
    h.owner_header_exchange(Request::Finish(root_receipt,Effect::Rejected,ViewResult::Current)).unwrap();assert_eq!(calls.0.lock().unwrap().len(),4);
    // Real worker exact native collapse intent on an adopted passive child.
    let (w,origin)=fresh(&h,&scope,pair,7);c.detail_toggle(scope.clone(),origin,w,intent(&h),Instant::now()).unwrap();let fourth=message(&calls,4);
    wire_status(&h,"resolve",serde_json::json!({"token":fourth,"header":child_header(false),"snapshot":detached_snapshot()}));
    let child=wire_read(&h,"child",serde_json::json!({"token":fourth}));wire_status(&h,"adopt",serde_json::json!({"token":fourth,"publication":child["publication"]["identity"]}));
    let (w,origin)=fresh(&h,&scope,pair,8);let collapse=intent(&h);assert!(matches!(&collapse.kind,DetailIntentKind::Collapse{token,..}if token==&fourth));
    c.detail_toggle(scope.clone(),origin,w,collapse,Instant::now()).unwrap();assert_eq!(calls.0.lock().unwrap().len(),5);
    let t4=wire_read(&h,"state",statearg.clone())["terminal"]["identity"].clone();assert_eq!(t4["kind"],"collapsed");assert_eq!(t4["publication"],child["publication"]["identity"]);wire_status(&h,"ack",serde_json::json!({"terminal":t4}));
    wire_status(&h,"disable",statearg);h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();assert!(!h.owner_header_close_pending());
}
