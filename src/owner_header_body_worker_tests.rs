// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// D1 actual synchronous root worker, real GuiClient/foreign callback and
// detached neutral owner simulation. No OS click or Pascal/provider claim.
use super::*;
use super::super::body_worker::{BodyWorkerRequest as Q,BodyWorkerReply as R};
use crate::owner_header::{body::{BodyAction,BodyAnchor,BodyCommand,BodyCommandKind,BodyGesture,BodyProfileKind,BodyProjection,BodyReceipt,BodySelection,BodyTarget,CompleteBodyCurrent,BodyCurrentOp,BodyCurrentEffect,SelectionEffect,SelectionMode,BodyBinding},body_actor::{BodyTransaction,BodyViewResult}};
use crate::owner_header_worker::D1PairRequest;
use std::{ffi::{CStr,c_void,c_char},sync::{Mutex,atomic::{AtomicBool,AtomicPtr,AtomicU32}}};
fn row()->BodyTarget{BodyTarget::Row{row:"row".into()}}
fn select()->BodyAction{BodyAction::Select{target:row()}}
fn open()->BodyAction{BodyAction::Invoke{command:"open".into(),target:BodyTarget::Cell{row:"row".into(),column:"i:1".into()},gesture:BodyGesture::Double,anchor:BodyAnchor::Cell,pressed_cell:None}}
fn profile(selected:bool)->BodyProjection{BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:if selected{2}else{1},selection_mode:SelectionMode::Row,copy_source:None,
    selection:selected.then(||BodySelection{target:row(),presented:true}),commands:vec![BodyCommand{key:"open".into(),kind:BodyCommandKind::Activate,gesture:BodyGesture::Double,selection_effect:SelectionEffect::Preserve}],
    bindings:vec![BodyBinding{command:"open".into(),target:BodyTarget::Cell{row:"row".into(),column:"i:1".into()},anchor:BodyAnchor::Cell}]}}
struct Capture{calls:AtomicU32,nested_denied:AtomicBool,host:AtomicPtr<RuneHost>,last:Mutex<Option<BodyReceipt>>}
impl Capture{fn new()->Self{Self{calls:AtomicU32::new(0),nested_denied:AtomicBool::new(false),host:AtomicPtr::new(std::ptr::null_mut()),last:Mutex::new(None)}}
    fn received(&self)->BodyReceipt{self.last.lock().unwrap().clone().unwrap()}}
extern "C" fn body_event(user:*mut c_void,name:*const c_char,kind:*const c_char,payload:*const c_char){
    // Actual synchronous callback only captures receipt; prove Begin inside
    // native callback is denied. Never execute a source effect in callback.
    let capture=unsafe{&*(user as *const Capture)};
    if unsafe{CStr::from_ptr(name)}.to_bytes()!=b"Grid"||unsafe{CStr::from_ptr(kind)}.to_bytes()!=b"table_header_offer"{return}
    if let Ok(r)=serde_json::from_slice::<BodyReceipt>(unsafe{CStr::from_ptr(payload)}.to_bytes()){
        if !r.valid(){return}capture.calls.fetch_add(1,Ordering::Relaxed);
        if let Ok(mut slot)=capture.last.lock(){*slot=Some(r.clone());}
        let h=capture.host.load(Ordering::Acquire);
        if !h.is_null(){let blocked=unsafe{(&*h).d1_exchange_for_test(Q::Begin(r))}.err()==Some(BUSY);capture.nested_denied.store(blocked,Ordering::Release);}
    }
}
fn host_with_capture(c:&Capture)->RuneHost{RuneHost::start(Some(body_event),c as *const _ as *mut c_void).unwrap()}
fn d1_pair(h:&RuneHost)->(Scope,PairStamp,Drawn,ViewStamp){
    let (scope,e)=host_register(h);
    assert!(matches!(h.d1_exchange_for_test(Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected:e,header:header(false),profile:profile(false),body:body(e,false)})).unwrap(),R::Status));
    let get=host_read(h);assert_eq!(get["body_action_profile"],serde_json::to_value(profile(false)).unwrap());let pub_id=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();
    let actual:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(pub_id)).unwrap();let (w,origin)=draw(h,&scope,actual,1);(scope,actual,w,origin)
}
fn draw(h:&RuneHost,scope:&Scope,pair:PairStamp,frame:u64)->(Drawn,ViewStamp){let scope=scope.clone();h.run(move|s|{let w=Drawn{lease:s.owner_cells.lease("Grid").unwrap(),frame,pair};let origin=s.stamp;s.header_drawn(&scope,origin,w)?;Ok((w,origin))}).unwrap()}
fn tx(h:&RuneHost,r:&BodyReceipt)->BodyTransaction{let R::Transaction(Some(t))=h.d1_exchange_for_test(Q::Get(r.clone())).unwrap()else{panic!("exact body transaction")};t}
fn status(h:&RuneHost,r:Q){assert!(matches!(h.d1_exchange_for_test(r).unwrap(),R::Status))}
fn complete(r:&BodyReceipt,p:BodyProjection)->CompleteBodyCurrent{CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:r.clone(),effect:BodyCurrentEffect::Committed,header:header(false),body_action_profile:p,body:body(r.expected.body,false)}}
fn actual_spec(h:&RuneHost)->(usize,usize,crate::owner_cell::View,ViewStamp){h.run(|s|{let spec=s.cell_spec("Grid")?;Ok((std::sync::Arc::as_ptr(&spec)as usize,std::sync::Arc::as_ptr(spec.owner_header.as_ref().ok_or(STALE)?)as usize,s.owner_cells.view("Grid")?,s.stamp))}).unwrap()}
fn one_offer(c:&super::super::super::GuiClient,scope:Scope,w:Drawn,origin:ViewStamp,a:BodyAction)->BodyReceipt{c.deliver_body_offer_for_test(scope,origin,w,a,Instant::now(),|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA)).unwrap()}
#[test]fn d1w_actual_root_callback_posted_owner_current_effect_no_raw_revision_or_replay(){
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);let before=actual_spec(&h);
    let r=one_offer(&c,scope.clone(),w,origin,open());assert_eq!(capture.calls.load(Ordering::Relaxed),1);assert_eq!(capture.received(),r);assert!(capture.nested_denied.load(Ordering::Acquire));
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));assert_eq!(h.d1_exchange_for_test(Q::Begin(r.clone())).err(),Some(STALE));
    let mut owner_effects=0;owner_effects+=1;status(&h,Q::Mark(r.clone(),Effect::Committed));
    let R::Current(done)=h.d1_exchange_for_test(Q::Complete(complete(&r,profile(false)))).unwrap()else{panic!("same current effect")};assert!(done.valid_shape());assert_eq!(done.actual,actual);assert_eq!(actual_spec(&h),before);assert_eq!(owner_effects,1);
    let terminal=tx(&h,&r);assert_eq!(terminal.view,Some(BodyViewResult::CompletedCurrent));assert_eq!(host_read(&h)["enabled"],false);assert_eq!(h.d1_exchange_for_test(Q::Complete(complete(&r,profile(false)))).err(),Some(STALE));
    status(&h,Q::Ack(terminal.clone()));status(&h,Q::Ack(terminal));assert_eq!(capture.calls.load(Ordering::Relaxed),1);assert_eq!(owner_effects,1);assert_eq!(host_read(&h)["actual"],serde_json::to_value(actual).unwrap());
    h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert!(!h.owner_header_close_pending());
}
#[test]fn d1w_actual_selection_three_way_pair_and_old_header_branch_stay_single_writer(){
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);let r=one_offer(&c,scope.clone(),w,origin,select());
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));let before=actual_spec(&h);
    // A changed row is not a selection effect; all three actual targets unchanged.
    let mut bad=body(actual.body,false);if let Patch::ReplaceData{snapshot,..}=&mut bad{snapshot.rows[0].cells[0]="other".into()}
    assert_eq!(h.d1_exchange_for_test(Q::Pair(D1PairRequest::PublishBody{receipt:r.clone(),header:header(false),profile:profile(true),body:bad})).err(),Some(STALE));assert_eq!(actual_spec(&h),before);
    status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:r.clone(),header:header(false),profile:profile(true),body:body(actual.body,false)}));
    let post:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(post.body.successor(actual.body));assert_eq!(post.header,actual.header);assert_eq!(host_read(&h)["body_action_profile"]["selection"]["target"]["row"],"row");
    let scope2=scope.clone();h.run(move|s|{let view=s.owner_cells.view("Grid")?;assert!(view.active.is_none()&&view.capabilities==Capabilities::default()&&!view.busy);let spec=s.cell_spec("Grid")?;s.owner_headers.check_body_current_spec(&scope2,post,&spec,&view)?;assert_eq!(BodyStamp::from(view.stamp),post.body);Ok(())}).unwrap();
    status(&h,Q::Adopt(r.clone(),post));status(&h,Q::Finish(r.clone()));status(&h,Q::Ack(tx(&h,&r)));
    // Old typed header branch stays same slot, but D1 full profile must be
    // carried by the matched D1 pair publication (no profile-drop default).
    let (w2,o2)=draw(&h,&scope,post,2);c.owner_header_offer(scope.clone(),o2,w2,Action::SetColumnVisible{column:"u:1".into(),visible:true},Instant::now()).unwrap();
    let head:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();h.owner_header_exchange(Request::Claim(head.clone())).unwrap();h.owner_header_exchange(Request::Begin(head.clone())).unwrap();h.owner_header_exchange(Request::Mark(head.clone(),Effect::Committed)).unwrap();
    status(&h,Q::Pair(D1PairRequest::PublishHeader{receipt:head.clone(),header:header(true),profile:profile(true),body:body(post.body,true)}));let p2:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(p2.body.successor(post.body));assert_eq!(host_read(&h)["body_action_profile"],serde_json::to_value(profile(true)).unwrap());
    h.owner_header_exchange(Request::Adopted(head.clone(),p2)).unwrap();h.owner_header_exchange(Request::Finish(head.clone(),Effect::Committed,ViewResult::Published)).unwrap();h.owner_header_exchange(Request::Finish(head,Effect::Committed,ViewResult::Published)).unwrap();h.owner_header_exchange(Request::RetireAt(scope,p2)).unwrap();
}
#[test]fn d1w_actual_callback_preflight_undelivered_and_delivered_decline_ack(){
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);
    assert_eq!(c.deliver_body_offer_for_test(scope.clone(),origin,w,open(),Instant::now(),|_|Err(crate::INVALID_SCHEMA)),Err(crate::NO_CALLBACK));assert_eq!(host_read(&h)["transaction"],Value::Null);h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);
    assert_eq!(c.deliver_body_offer_for_test(scope.clone(),origin,w,open(),Instant::now(),|_|Err(crate::INVALID_SCHEMA)),Err(crate::INVALID_SCHEMA));assert_eq!(capture.calls.load(Ordering::Relaxed),0);assert_eq!(host_read(&h)["transaction"]["phase"],"terminal");
    let (w2,o2)=draw(&h,&scope,actual,2);
    // Actual worker negative edge between encode and final note: no callback
    // delivered and exact never-delivered cleanup, not forged owner ACK.
    assert_eq!(c.deliver_body_offer_for_test(scope.clone(),o2,w2,open(),Instant::now(),|r|{c.owner_header_invalidate(scope.clone())?;serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA)}),Err(STALE));
    assert_eq!(capture.calls.load(Ordering::Relaxed),0);assert_eq!(host_read(&h)["transaction"]["phase"],"terminal");
    let (w3,o3)=draw(&h,&scope,actual,3);
    // Expired during/pre-existing to encoding: no positive delivery note,
    // no callback; exact never-delivered cleanup. No wall-clock sleep.
    let aged=Instant::now()-std::time::Duration::from_secs(3);
    assert_eq!(c.deliver_body_offer_for_test(scope.clone(),o3,w3,open(),aged,|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA)),Err(STALE));assert_eq!(capture.calls.load(Ordering::Relaxed),0);
    let (w4,o4)=draw(&h,&scope,actual,4);let r=one_offer(&c,scope.clone(),w4,o4,open());status(&h,Q::Decline(r.clone()));assert_eq!(tx(&h,&r).view,Some(BodyViewResult::Current));status(&h,Q::Ack(tx(&h,&r)));assert_eq!(capture.calls.load(Ordering::Relaxed),1);h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();
}
#[test]fn d1w_actual_owner_known_effect_wrong_readback_sticky_cleanup_and_exact_retire(){
    let capture=Capture::new();let h=host_with_capture(&capture);let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);
    let r=one_offer(&c,scope,w,origin,open());status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    let before=actual_spec(&h);let mut bad=complete(&r,profile(false));if let Patch::ReplaceData{snapshot,..}=&mut bad.body{snapshot.rows[0].cells[0]="BAD".into()}
    assert_eq!(h.d1_exchange_for_test(Q::Complete(bad)).err(),Some(STALE));assert_eq!(actual_spec(&h),before);status(&h,Q::HoldCleanup(r.clone()));assert_eq!(tx(&h,&r).phase,crate::owner_header::Phase::CleanupPending);
    assert_eq!(h.d1_exchange_for_test(Q::Complete(complete(&r,profile(false)))).err(),Some(STALE));assert!(h.owner_header_close_pending());status(&h,Q::Retire(r.clone()));let t=tx(&h,&r);assert_eq!(t.actual,Some(actual));assert_eq!(t.effect,Some(Effect::Committed));assert_eq!(t.view,Some(BodyViewResult::Retired));assert!(h.owner_header_close_pending());status(&h,Q::Ack(t));assert!(!h.owner_header_close_pending());assert_eq!(capture.calls.load(Ordering::Relaxed),1);
}
#[test]fn d1w_actual_root_d1_refresh_requires_exact_profile_epoch_and_never_drops_opt_in(){
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,actual,_,_)=d1_pair(&h);let before=actual_spec(&h);
    assert_eq!(h.owner_header_exchange(Request::Pair(PairRequest::Refresh{scope:scope.clone(),expected:actual,header:header(false),body:body(actual.body,false)})).err(),Some(STALE));assert_eq!(actual_spec(&h),before);
    let mut bad=profile(true);bad.selection_epoch=1;assert_eq!(h.d1_exchange_for_test(Q::Pair(D1PairRequest::Refresh{scope:scope.clone(),expected:actual,header:header(false),profile:bad,body:body(actual.body,false)})).err(),Some(STALE));assert_eq!(actual_spec(&h),before);
    status(&h,Q::Pair(D1PairRequest::Refresh{scope:scope.clone(),expected:actual,header:header(false),profile:profile(true),body:body(actual.body,false)}));let get=host_read(&h);let post:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();assert!(post.body.successor(actual.body));assert_eq!(get["body_action_profile"],serde_json::to_value(profile(true)).unwrap());let pub_id=serde_json::from_value(get["publication"]["identity"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(pub_id)).unwrap();h.owner_header_exchange(Request::RetireAt(scope,post)).unwrap();
}

#[test]fn d1w_actual_owner_thread_precheck_foreign_offer_and_every_mutation_no_effect(){
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,actual,w,origin)=d1_pair(&h);let (_endpoint,c)=client(&h);let before=actual_spec(&h);
    // Real foreign outer thread, same exact registered root/Drawn/lease and
    // callback target. New non-Send GuiClient is created on that thread;
    // no foreign callback invocation and no mint.
    let queue=h.queue.clone();let events=h.events;let foreign_scope=scope.clone();
    let foreign=std::thread::spawn(move||{
        let id=std::thread::current().id();let endpoint=std::rc::Rc::new(super::super::super::GuiEndpoint{queue,events,menu_gui_scope:0});let c=super::super::super::GuiClient(std::rc::Rc::downgrade(&endpoint));
        let result=c.deliver_body_offer_for_test(foreign_scope,origin,w,open(),Instant::now(),|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA));(id,result)
    }).join().unwrap();let (wrong,result)=foreign;assert_ne!(wrong,w.lease.thread);assert_eq!(result,Err(STALE));assert_eq!(host_read(&h)["transaction"],Value::Null);assert_eq!(capture.calls.load(Ordering::Relaxed),0);assert_eq!(actual_spec(&h),before);
    let scope2=scope.clone();let failure=h.run(move|s|Ok(s.d1_worker_request(Q::Pair(D1PairRequest::Refresh{scope:scope2,expected:actual,header:header(false),profile:profile(false),body:body(actual.body,false)}),wrong,false,Instant::now()).err())).unwrap();assert_eq!(failure,Some(STALE));assert_eq!(actual_spec(&h),before);
    let r=one_offer(&c,scope.clone(),w,origin,open());status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));let executing=tx(&h,&r);
    let q=r.clone();let failure=h.run(move|s|Ok(s.d1_worker_request(Q::Mark(q,Effect::Committed),wrong,false,Instant::now()).err())).unwrap();assert_eq!(failure,Some(STALE));assert_eq!(tx(&h,&r),executing);
    // Query-only read remains available from a different caller thread.
    let q=r.clone();let queried=h.run(move|s|Ok(matches!(s.d1_worker_request(Q::Get(q),wrong,false,Instant::now()),Ok((R::Transaction(Some(_)),false))))).unwrap();assert!(queried);
    status(&h,Q::Mark(r.clone(),Effect::Committed));assert!(matches!(h.d1_exchange_for_test(Q::Complete(complete(&r,profile(false)))).unwrap(),R::Current(_)));let t=tx(&h,&r);let q=t.clone();
    let failure=h.run(move|s|Ok(s.d1_worker_request(Q::Ack(q),wrong,false,Instant::now()).err())).unwrap();assert_eq!(failure,Some(STALE));assert_eq!(tx(&h,&r),t);assert_eq!(host_read(&h)["enabled"],false);
    status(&h,Q::Ack(t));h.owner_header_exchange(Request::RetireAt(scope,actual)).unwrap();assert_eq!(capture.calls.load(Ordering::Relaxed),1);
}

// Test-held exact raw read/status path; actual same host and worker, no
// production manifest/SDK activation. Native Drawn is synthetic here;
// D1p/d/k separately proved actual retained native pointer/key ingress.
fn d1_raw_status(h:&RuneHost,value:&Value)->Code{
    let b=serde_json::to_vec(value).unwrap();
    unsafe{wire::exchange(h as *const _ as *mut RuneHost,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,std::ptr::null_mut())}
}
fn d1_raw_read(h:&RuneHost,value:&Value)->Value{
    let b=serde_json::to_vec(value).unwrap();let mut n=0u32;
    assert_eq!(unsafe{wire::exchange(h as *const _ as *mut RuneHost,b.as_ptr(),b.len()as u32,std::ptr::null_mut(),0,&mut n)},crate::OK);
    assert!(n>0);let mut out=vec![0;n as usize];let cap=n;
    assert_eq!(unsafe{wire::exchange(h as *const _ as *mut RuneHost,b.as_ptr(),b.len()as u32,out.as_mut_ptr(),cap,&mut n)},crate::OK);
    assert!(n<=cap);serde_json::from_slice(&out[..n as usize]).unwrap()
}
fn d1wire(v:Value)->Value{serde_json::json!({"op":"d1","d1":v})}
fn body_json(e:BodyStamp,second:bool)->Value{
    let (columns,rows)=data(second);
    serde_json::json!({"op":"replace_data","expected":e.version,"source_epoch":e.source_epoch,"capabilities":Capabilities::default(),
        "snapshot":{"columns":columns,"rows":rows,"sort":null,"active":null}})
}
fn pair_json(op:&str,r:&BodyReceipt,p:BodyProjection)->Value{
    d1wire(serde_json::json!({"op":op,"receipt":r,"header":header(false),"body_action_profile":p,"body":body_json(r.expected.body,false)}))
}
fn d1_req(op:&str,r:&BodyReceipt)->Value{d1wire(serde_json::json!({"op":op,"receipt":r}))}
fn d1_ok(h:&RuneHost,v:Value){assert_eq!(d1_raw_status(h,&v),crate::OK,"D1 held exact wire {}",v["d1"]["op"])}
#[test]fn d1x_actual_raw_envelope_and_one_owner_slot_exact_status_read_ack(){
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,e)=host_register(&h);
    d1_ok(&h,d1wire(serde_json::json!({"op":"install_at","scope":scope,"expected_body":e,"header":header(false),"body_action_profile":profile(false),"body":body_json(e,false)})));
    let get=host_read(&h);let pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();assert_eq!(get["body_action_profile"],serde_json::to_value(profile(false)).unwrap());
    // Existing exact publication adoption remains ordinary root operation.
    assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":"adopt_at","publication":get["publication"]["identity"]})),crate::OK);
    let (w,origin)=draw(&h,&scope,pair,1);let (_endpoint,c)=client(&h);let r=one_offer(&c,scope.clone(),w,origin,open());
    assert_eq!(capture.calls.load(Ordering::Relaxed),1);assert_eq!(capture.received(),r);assert!(capture.nested_denied.load(Ordering::Acquire));
    // A former Header-only action cannot claim the discriminated Body.
    assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":"claim","receipt":r})),crate::INVALID_SCHEMA);
    let mut mixed=d1_req("claim_body",&r);mixed["instance"]=serde_json::json!({"root":"Grid","path":[]});
    assert_eq!(d1_raw_status(&h,&mixed),crate::INVALID_SCHEMA);
    let mut wrong=d1_req("claim_body",&r);wrong["d1"]["extra"]=serde_json::json!(true);
    assert_eq!(d1_raw_status(&h,&wrong),crate::INVALID_SCHEMA);
    let q=d1_req("get_body_transaction",&r);
    assert_eq!(d1_raw_status(&h,&q),crate::BAD_ARGUMENT); // read requires exact output handshake
    assert_eq!(d1_raw_read(&h,&q)["transaction"]["phase"],"offered");
    d1_ok(&h,d1_req("claim_body",&r));d1_ok(&h,d1_req("begin_body",&r));
    assert_eq!(d1_raw_status(&h,&d1_req("begin_body",&r)),STALE);
    assert_eq!(d1_raw_status(&h,&d1wire(serde_json::json!({"op":"mark_body_effect","receipt":r,"effect":"unchanged"}))),crate::INVALID_SCHEMA);
    let mut owner_effects=1;d1_ok(&h,d1wire(serde_json::json!({"op":"mark_body_effect","receipt":r,"effect":"committed"})));
    let before=actual_spec(&h);
    let mut current=pair_json("complete_body_current",&r,profile(false));current["d1"]["effect"]=serde_json::json!("committed");
    d1_ok(&h,current.clone());assert_eq!(actual_spec(&h),before);
    let terminal=d1_raw_read(&h,&q)["transaction"].clone();assert_eq!(terminal["view"],"completed_current");assert_eq!(terminal["actual"],serde_json::to_value(pair).unwrap());
    assert_eq!(d1_raw_status(&h,&current),STALE);
    let mut forged=terminal.clone();forged["delivery"]=serde_json::json!("claimed");
    assert_eq!(d1_raw_status(&h,&d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":forged}))),crate::INVALID_SCHEMA);
    let mut foreign=terminal.clone();foreign["receipt"]["serial"]=serde_json::json!(r.serial+100);
    assert_eq!(d1_raw_status(&h,&d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":foreign}))),STALE);
    d1_ok(&h,d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":terminal})));
    d1_ok(&h,d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":terminal})));
    assert_eq!(owner_effects,1);assert_eq!(capture.calls.load(Ordering::Relaxed),1);
    // True change uses the exact same pair publication path, not a fake
    // current completion. A second typed selection then real header action
    // both share the one existing root owner slot and exact readback.
    let (w,o)=draw(&h,&scope,pair,2);let r=one_offer(&c,scope.clone(),w,o,select());
    d1_ok(&h,d1_req("claim_body",&r));d1_ok(&h,d1_req("begin_body",&r));owner_effects+=1;
    d1_ok(&h,d1wire(serde_json::json!({"op":"mark_body_effect","receipt":r,"effect":"committed"})));
    d1_ok(&h,pair_json("publish_body_pair",&r,profile(true)));
    let after:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));
    d1_ok(&h,d1wire(serde_json::json!({"op":"adopted_body","receipt":r,"actual":after})));
    d1_ok(&h,d1_req("finish_body",&r));let t=d1_raw_read(&h,&d1_req("get_body_transaction",&r))["transaction"].clone();assert_eq!(t["view"],"published");
    d1_ok(&h,d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":t})));
    let (w,o)=draw(&h,&scope,after,3);
    c.owner_header_offer(scope.clone(),o,w,Action::SetColumnVisible{column:"u:1".into(),visible:true},Instant::now()).unwrap();
    let head:Receipt=serde_json::from_value(host_read(&h)["transaction"]["receipt"].clone()).unwrap();
    for op in ["claim","begin"]{assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":op,"receipt":head})),crate::OK)}
    assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":"mark_effect","receipt":head,"effect":"committed"})),crate::OK);
    d1_ok(&h,d1wire(serde_json::json!({"op":"publish_header_pair","receipt":head,"header":header(true),"body_action_profile":profile(true),"body":body_json(after.body,true)})));
    let post:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(post.body.successor(after.body));assert_eq!(host_read(&h)["body_action_profile"],serde_json::to_value(profile(true)).unwrap());
    assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":"adopted","receipt":head,"actual":post})),crate::OK);
    let finish=serde_json::json!({"op":"finish","receipt":head,"effect":"committed","view":"published"});
    assert_eq!(d1_raw_status(&h,&finish),crate::OK);
    let old_terminal=host_read(&h)["transaction"].clone();assert_eq!(old_terminal["phase"],"terminal");assert_eq!(old_terminal["view"],"published");
    assert!(h.owner_header_close_pending());
    // Existing old Header finish publishes first, then the exact repeat
    // acknowledges that retained terminal without another owner effect.
    assert_eq!(d1_raw_status(&h,&finish),crate::OK);
    assert_eq!(owner_effects,2);assert_eq!(capture.calls.load(Ordering::Relaxed),2);
    assert_eq!(d1_raw_status(&h,&serde_json::json!({"op":"retire_at","scope":scope,"expected":post})),crate::OK);assert!(!h.owner_header_close_pending());
}
#[test]fn d1x_wire_named_exclusive_no_legacy_relaxation_and_terminal_shape(){
    let (h,scope,pair)= {let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();let (scope,pair,_,_)=d1_pair(&h);(h,scope,pair)};
    let r=BodyReceipt{serial:7,scope:scope.clone(),expected:pair,action:open()};
    let good=d1_req("claim_body",&r);let bytes=serde_json::to_vec(&good).unwrap();
    assert!(matches!(wire::parse(&bytes),Ok(Request::D1(Q::Claim(_)))));
    // A duplicate nested operation, extra outer legacy field, arrays or
    // null nested object all fail before any worker call.
    let s=String::from_utf8(bytes).unwrap().replace("\"op\":\"claim_body\"","\"op\":\"claim_body\",\"op\":\"claim_body\"");
    assert_eq!(wire::parse(s.as_bytes()).err(),Some(crate::INVALID_SCHEMA));
    for v in [serde_json::json!({"op":"d1","d1":null}),serde_json::json!({"op":"d1","d1":[]}),serde_json::json!({"op":"d1","d1":good["d1"],"header":header(false)})]{
        assert_eq!(wire::parse(&serde_json::to_vec(&v).unwrap()).err(),Some(crate::INVALID_SCHEMA));
    }
    let mut terminal=serde_json::json!({"receipt":r,"phase":"terminal","effect":"rejected","view":"current","actual":null});
    assert!(matches!(wire::parse(&serde_json::to_vec(&d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":terminal}))).unwrap()),Ok(Request::D1(Q::AckIdentity(_)))));
    terminal.as_object_mut().unwrap().remove("actual");assert_eq!(wire::parse(&serde_json::to_vec(&d1wire(serde_json::json!({"op":"ack_body_transaction","terminal":terminal}))).unwrap()).err(),Some(crate::INVALID_SCHEMA));
    h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
}

#[test]fn d1_public_idle_c1_worker_root_body_exact_lease_and_rebind_no_child_debt(){
    use crate::host::owner_header_detail_host::{DetailRequest as DQ,DetailReply as DR,DetailTerminalKind};
    use crate::owner_header::detail::Relation;
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,pair,_,_)=d1_pair(&h);let (_endpoint,c)=client(&h);
    let relations=||vec![Relation{occurrence:"row".into(),slot:"rel".into(),revision:1}];
    let detail_state=||{let DR::State(s)=h.detail_internal_exchange(DQ::State{scope:scope.clone()}).unwrap()else{panic!("detail state")};s};
    h.detail_internal_exchange(DQ::Enable{scope:scope.clone(),expected:pair,relations:relations()}).unwrap();
    let initial=detail_state();assert!(initial.enabled&&initial.pending.is_none()&&initial.mounted.is_none());
    let registry=initial.registry_incarnation.unwrap();
    let (w,o)=draw(&h,&scope,pair,2);
    c.detail_offer_internal(scope.clone(),o,w,"row".into(),"rel".into(),Instant::now()).unwrap();
    let token=detail_state().pending.expect("actual worker pending child token");
    let denied=|w,o|c.deliver_body_offer_for_test(scope.clone(),o,w,open(),Instant::now(),|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA));
    assert_eq!(denied(w,o),Err(BUSY));assert_eq!(detail_state().pending.as_ref(),Some(&token));
    let mut ch=header(true);for col in &mut ch.columns{col.eligible=false;col.visibility=false;col.movable=false;col.sort=false;}
    let (columns,rows)=data(true);let snap=crate::owner_cell_wire::Snapshot{columns,rows,sort:None,active:None,presentation:None};
    h.detail_internal_exchange(DQ::Resolve{token:token.clone(),header:ch,snapshot:snap}).unwrap();
    let DR::Read(detail)=h.detail_internal_exchange(DQ::Read{scope:scope.clone()}).unwrap()else{panic!("child read")};
    let child:Value=serde_json::from_slice(detail.child.as_deref().unwrap()).unwrap();
    let child_scope:Scope=serde_json::from_value(child["scope"].clone()).unwrap();let child_pair:PairStamp=serde_json::from_value(child["actual"].clone()).unwrap();
    let publication=serde_json::from_value(child["publication"]["identity"].clone()).unwrap();
    h.detail_internal_exchange(DQ::Adopt{token:token.clone(),publication}).unwrap();assert_eq!(denied(w,o),Err(BUSY));
    h.detail_internal_exchange(DQ::Collapse{token:token.clone(),scope:child_scope,expected:child_pair}).unwrap();
    let t=detail_state().terminal.unwrap();assert_eq!(t.identity.kind,DetailTerminalKind::Collapsed);assert!(!t.acknowledged);assert_eq!(denied(w,o),Err(BUSY));
    h.detail_internal_exchange(DQ::AckTerminal{identity:t.identity.clone()}).unwrap();
    let idle=detail_state();assert!(idle.enabled&&idle.terminal.unwrap().acknowledged&&idle.pending.is_none()&&idle.mounted.is_none());assert_eq!(idle.registry_incarnation,Some(registry));
    let (w,o)=draw(&h,&scope,pair,3);let r=one_offer(&c,scope.clone(),w,o,open());assert_eq!(capture.calls.load(Ordering::Relaxed),1);
    // Body receipt is the same root writer, so even idle catalogue disable,
    // rebind or child request is not allowed until exact body ACK.
    assert!(matches!(h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}),Err(BUSY)));
    assert!(matches!(h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:pair,relations:relations()}),Err(BUSY)));
    let held=tx(&h,&r);assert_eq!(held.phase,crate::owner_header::Phase::Offered);
    assert_eq!(c.detail_offer_internal(scope.clone(),o,w,"row".into(),"rel".into(),Instant::now()),Err(BUSY));
    assert_eq!(tx(&h,&r),held);assert!(detail_state().pending.is_none());
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    assert!(matches!(h.d1_exchange_for_test(Q::Complete(complete(&r,profile(false)))).unwrap(),R::Current(_)));
    assert!(matches!(h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}),Err(BUSY)));
    status(&h,Q::Ack(tx(&h,&r)));assert_eq!(detail_state().registry_incarnation,Some(registry));assert_eq!(detail_state().parent_pair,Some(pair));
    // Selection really changes pair, preserving the enabled catalogue.
    let (w,o)=draw(&h,&scope,pair,4);let r=one_offer(&c,scope.clone(),w,o,select());status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    status(&h,Q::Pair(D1PairRequest::PublishBody{receipt:r.clone(),header:header(false),profile:profile(true),body:body(pair.body,false)}));
    let after:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));
    status(&h,Q::Adopt(r.clone(),after));status(&h,Q::Finish(r.clone()));status(&h,Q::Ack(tx(&h,&r)));
    let stale=detail_state();assert!(stale.enabled);assert_eq!(stale.registry_incarnation,Some(registry));assert_eq!(stale.parent_pair,Some(pair));
    let (w,o)=draw(&h,&scope,after,5);assert_eq!(denied(w,o),Err(STALE));
    // Actual owner rebind, not disable/re-enable; old child occurrence and
    // registry identity preserved, new exact parent Pair becomes authority.
    h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:after,relations:relations()}).unwrap();
    let rebound=detail_state();assert!(rebound.enabled);assert_eq!(rebound.registry_incarnation,Some(registry));assert_eq!(rebound.parent_pair,Some(after));
    let (w,o)=draw(&h,&scope,after,6);let r=one_offer(&c,scope.clone(),w,o,open());status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));assert!(matches!(h.d1_exchange_for_test(Q::Complete(complete(&r,profile(true)))).unwrap(),R::Current(_)));status(&h,Q::Ack(tx(&h,&r)));
    assert_eq!(capture.calls.load(Ordering::Relaxed),3);assert_eq!(detail_state().registry_incarnation,Some(registry));assert!(h.owner_header_close_pending());
    h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,after)).unwrap();assert!(!h.owner_header_close_pending());
}

#[test]fn d1_paged_single_root_worker_pending_active_body_terminal_and_fresh_drawn(){
    // Exact merged worker fixture: one live root owner, actual posted paged
    // read/adopt/ack and actual D1 callback, never simultaneous source offers.
    use serde_json::json;
    let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
    let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
    let (scope,expected)=host_register(&h);let current_header=paged_profile();
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected,header:current_header.clone(),profile:profile(false),body:body(expected,false)}));
    let read=host_read(&h);let pair:PairStamp=serde_json::from_value(read["actual"].clone()).unwrap();
    h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(read["publication"]["identity"].clone()).unwrap())).unwrap();
    let (_endpoint,c)=client(&h);let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
    let event=|i:usize,kind:&str|{let tape=calls.lock().unwrap();assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);serde_json::from_str::<Value>(&tape[i].2).unwrap()};
    let owner_page=|token:&Value|{
        paged_exchange(&h,"begin",json!({"token":token})).unwrap();
        let data=json!({"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,"whole_subtree":true,"row_count":1},
            {"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":0}],"total":2,"next_cursor":null,"complete":true});
        paged_exchange(&h,"resolve",json!({"token":token,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
        paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();p
    };
    let denied=|w,o|c.deliver_body_offer_for_test(scope.clone(),o,w,open(),Instant::now(),|r|serde_json::to_string(r).map_err(|_|crate::INVALID_SCHEMA));
    let (w,o)=draw(&h,&scope,pair,1);c.owner_paged_open(scope.clone(),o,w,"i:1".into()).unwrap();let token=event(0,"table_paged_filter_choices_load");
    let session=token["catalogue"]["session"].as_u64().unwrap();let pending=state();
    let (w,o)=draw(&h,&scope,pair,2);assert_eq!(denied(w,o),Err(BUSY));assert_eq!(state(),pending);assert!(host_read(&h)["transaction"].is_null());assert_eq!(calls.lock().unwrap().len(),1);
    owner_page(&token);let active=state();let visual=c.owner_paged_visual(scope.clone()).unwrap();assert!(visual.page.is_some()&&!visual.action_held);
    let (w,o)=draw(&h,&scope,pair,3);assert_eq!(denied(w,o),Err(BUSY));assert_eq!(state(),active);assert!(host_read(&h)["transaction"].is_null());assert_eq!(calls.lock().unwrap().len(),1);
    c.owner_paged_close(scope.clone(),session).unwrap();
    let (w,o)=draw(&h,&scope,pair,4);let receipt=one_offer(&c,scope.clone(),w,o,open());assert_eq!(serde_json::to_value(&receipt).unwrap(),event(1,"table_header_offer"));
    // No second owner receipt, no paged new source while body is offered.
    let held=tx(&h,&receipt);let closed=state();assert!(c.owner_paged_open(scope.clone(),o,w,"i:1".into()).is_err());assert_eq!(tx(&h,&receipt),held);assert_eq!(state(),closed);assert_eq!(calls.lock().unwrap().len(),2);
    status(&h,Q::Claim(receipt.clone()));status(&h,Q::Begin(receipt.clone()));status(&h,Q::Mark(receipt.clone(),Effect::Committed));
    let complete=CompleteBodyCurrent{op:BodyCurrentOp::CompleteBodyCurrent,receipt:receipt.clone(),effect:BodyCurrentEffect::Committed,header:current_header.clone(),body_action_profile:profile(false),body:body(pair.body,false)};
    assert!(matches!(h.d1_exchange_for_test(Q::Complete(complete)).unwrap(),R::Current(_)));
    let terminal=tx(&h,&receipt);assert_eq!(terminal.phase,crate::owner_header::Phase::Terminal);assert_eq!(terminal.view,Some(BodyViewResult::CompletedCurrent));
    assert!(c.owner_paged_open(scope.clone(),o,w,"i:1".into()).is_err());assert_eq!(tx(&h,&receipt),terminal);assert_eq!(state(),closed);assert_eq!(calls.lock().unwrap().len(),2);
    status(&h,Q::Ack(terminal));
    let (w,o)=draw(&h,&scope,pair,5);c.owner_paged_open(scope.clone(),o,w,"i:1".into()).unwrap();let token2=event(2,"table_paged_filter_choices_load");let session2=token2["catalogue"]["session"].as_u64().unwrap();assert_ne!(session2,session);let publication=serde_json::from_value(owner_page(&token2)).unwrap();
    let vis=c.owner_paged_visual(scope.clone()).unwrap();
    let (w,o)=draw(&h,&scope,pair,6);c.owner_paged_toggle(scope.clone(),o,w,session2,crate::owner_header::facet_paged_model::wire::PagedGesture{page:publication,key:"year:2026".into(),desired:false,revision:vis.revision}).unwrap();
    let vis=c.owner_paged_visual(scope.clone()).unwrap();let (w,o)=draw(&h,&scope,pair,7);let permit=c.owner_paged_action(scope.clone(),o,w,session2,vis.revision,crate::owner_header::facet_paged_model::wire::WitnessIntent::Selection,Instant::now(),true).unwrap().unwrap();
    let header_receipt:Receipt=serde_json::from_value(event(3,"table_header_offer")).unwrap();assert!(header_receipt.paged_facet_witness.is_some());assert!(c.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
    h.owner_header_exchange(Request::Claim(header_receipt.clone())).unwrap();h.owner_header_exchange(Request::Begin(header_receipt.clone())).unwrap();h.owner_header_exchange(Request::Mark(header_receipt.clone(),Effect::Committed)).unwrap();
    let criterion=match &header_receipt.action{Action::ApplyFilter{criterion,..}=>criterion.clone(),_=>panic!("exact actual paged header receipt")};let mut new_header=current_header;
    new_header.columns[0].filter_active=true;new_header.columns[0].filter_summary="Owner applied paged rule".into();new_header.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};new_header.stamp.filters+=1;new_header.source_total=0;
    let (columns,_)=data(false);let empty=Patch::ReplaceData{expected:pair.body.version,source_epoch:pair.body.source_epoch,snapshot:crate::owner_cell_wire::Snapshot{columns,rows:vec![],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
    let mut new_profile=profile(false);new_profile.commands.clear();new_profile.bindings.clear();new_profile.policy_epoch+=1;
    status(&h,Q::Pair(D1PairRequest::PublishHeader{receipt:header_receipt.clone(),header:new_header,profile:new_profile.clone(),body:empty}));
    let get=host_read(&h);let after:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();assert!(after.body.successor(pair.body));assert_eq!(get["body_action_profile"],serde_json::to_value(new_profile).unwrap());
    h.owner_header_exchange(Request::Adopted(header_receipt.clone(),after)).unwrap();h.owner_header_exchange(Request::Finish(header_receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();h.owner_header_exchange(Request::Finish(header_receipt,Effect::Committed,ViewResult::Published)).unwrap();
    h.owner_header_exchange(Request::RetireAt(scope,after)).unwrap();assert!(!h.owner_header_close_pending());
}

#[test]fn paged_idle_c1_actual_root_worker_pending_mounted_terminal_rebind(){
    use crate::host::owner_header_detail_host::{DetailRequest as DQ,DetailReply as DR,DetailTerminalKind};
    use crate::owner_header::detail::Relation;
    use crate::owner_header::facet_paged_model::wire::{PagedGesture,WitnessIntent};
    use serde_json::json;
    let calls=std::sync::Mutex::new(Vec::<(String,String,String)>::new());
    let h=RuneHost::start(Some(paged_event),&calls as *const _ as *mut std::ffi::c_void).unwrap();
    let (scope,expected)=host_register(&h);let mut owner=paged_profile();
    h.owner_header_exchange(Request::Pair(crate::owner_header_wire::PairRequest::Install{scope:scope.clone(),expected,header:owner.clone(),body:body(expected,false)})).unwrap();
    let read=host_read(&h);let first:PairStamp=serde_json::from_value(read["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(read["publication"]["identity"].clone()).unwrap())).unwrap();
    let relates=||vec![Relation{occurrence:"row".into(),slot:"rel".into(),revision:1}];
    h.detail_internal_exchange(DQ::Enable{scope:scope.clone(),expected:first,relations:relates()}).unwrap();
    let detail=||{let DR::State(s)=h.detail_internal_exchange(DQ::State{scope:scope.clone()}).unwrap()else{panic!("detail state")};s};
    let registry=detail().registry_incarnation.unwrap();let (_endpoint,c)=client(&h);
    let (w,o)=draw(&h,&scope,first,1);c.detail_offer_internal(scope.clone(),o,w,"row".into(),"rel".into(),Instant::now()).unwrap();let token=detail().pending.unwrap();
    let deny_paged=|w,o|c.owner_paged_open(scope.clone(),o,w,"i:1".into());
    assert_eq!(deny_paged(w,o),Err(BUSY));assert_eq!(detail().pending,Some(token.clone()));assert_eq!(calls.lock().unwrap().len(),1);
    let mut ch=header(true);for col in &mut ch.columns{col.eligible=false;col.visibility=false;col.movable=false;col.sort=false;}
    let (columns,rows)=data(true);let child=crate::owner_cell_wire::Snapshot{columns,rows,sort:None,active:None,presentation:None};h.detail_internal_exchange(DQ::Resolve{token:token.clone(),header:ch,snapshot:child}).unwrap();
    let DR::Read(s)=h.detail_internal_exchange(DQ::Read{scope:scope.clone()}).unwrap()else{panic!("actual child read")};let v:Value=serde_json::from_slice(s.child.as_deref().unwrap()).unwrap();
    let child_scope=serde_json::from_value(v["scope"].clone()).unwrap();let child_pair=serde_json::from_value(v["actual"].clone()).unwrap();
    h.detail_internal_exchange(DQ::Adopt{token:token.clone(),publication:serde_json::from_value(v["publication"]["identity"].clone()).unwrap()}).unwrap();
    assert_eq!(deny_paged(w,o),Err(BUSY));assert_eq!(detail().mounted,Some(token.clone()));
    h.detail_internal_exchange(DQ::Collapse{token:token.clone(),scope:child_scope,expected:child_pair}).unwrap();let terminal=detail().terminal.unwrap();assert_eq!(terminal.identity.kind,DetailTerminalKind::Collapsed);assert!(!terminal.acknowledged);assert_eq!(deny_paged(w,o),Err(BUSY));
    h.detail_internal_exchange(DQ::AckTerminal{identity:terminal.identity}).unwrap();assert_eq!(detail().registry_incarnation,Some(registry));
    let state=||paged_exchange(&h,"state",json!({"scope":scope})).unwrap().unwrap();
    let event=|i:usize,kind:&str|{let tape=calls.lock().unwrap();assert_eq!(tape[i].0,"Grid");assert_eq!(tape[i].1,kind);serde_json::from_str::<Value>(&tape[i].2).unwrap()};
    let owner_page=|token:&Value|{
        paged_exchange(&h,"begin",json!({"token":token})).unwrap();
        let data=json!({"nodes":[{"key":"year:2026","selector":{"kind":"year","year":2026},"caption":"2026","enabled":true,"whole_subtree":true,"row_count":1},
            {"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Empty","enabled":true,"whole_subtree":false,"row_count":0}],"total":2,"next_cursor":null,"complete":true});
        paged_exchange(&h,"resolve",json!({"token":token,"page":data})).unwrap();let p=state()["publication"]["identity"].clone();
        paged_exchange(&h,"adopt",json!({"publication":p})).unwrap();let terminal=state()["terminal"].clone();paged_exchange(&h,"ack",json!({"terminal":terminal})).unwrap();p
    };
    let (w,o)=draw(&h,&scope,first,2);c.owner_paged_open(scope.clone(),o,w,"i:1".into()).unwrap();let pt=event(1,"table_paged_filter_choices_load");let session=pt["catalogue"]["session"].as_u64().unwrap();
    assert_eq!(detail().registry_incarnation,Some(registry));assert!(matches!(h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}),Err(BUSY)));assert!(matches!(h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:first,relations:relates()}),Err(BUSY)));
    assert_eq!(c.detail_offer_internal(scope.clone(),o,w,"row".into(),"rel".into(),Instant::now()),Err(BUSY));assert!(detail().pending.is_none());
    let pubid=owner_page(&pt);let visual=c.owner_paged_visual(scope.clone()).unwrap();assert!(visual.page.is_some()&&!visual.action_held);
    let (w,o)=draw(&h,&scope,first,3);assert_eq!(c.detail_offer_internal(scope.clone(),o,w,"row".into(),"rel".into(),Instant::now()),Err(BUSY));
    c.owner_paged_toggle(scope.clone(),o,w,session,PagedGesture{page:serde_json::from_value(pubid).unwrap(),key:"year:2026".into(),desired:false,revision:visual.revision}).unwrap();
    let vis=c.owner_paged_visual(scope.clone()).unwrap();let (w,o)=draw(&h,&scope,first,4);let permit=c.owner_paged_action(scope.clone(),o,w,session,vis.revision,WitnessIntent::Selection,Instant::now(),true).unwrap().unwrap();
    let receipt:Receipt=serde_json::from_value(event(2,"table_header_offer")).unwrap();assert!(receipt.paged_facet_witness.is_some());
    assert!(c.owner_cell_native_boundary_with_header_release(w.lease.session,w.lease.attachment,None,Some(permit)).unwrap());
    h.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();h.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
    let criterion=match &receipt.action{Action::ApplyFilter{criterion,..}=>criterion.clone(),_=>panic!("one typed owner Apply")};
    owner.columns[0].filter_active=true;owner.columns[0].filter_summary="Owner applied paged rule".into();owner.columns[0].inline_filter.as_mut().unwrap().committed=crate::owner_header::FilterCommitted::Exact{criterion};owner.stamp.filters+=1;owner.source_total=0;
    let (columns,_)=data(false);let empty=Patch::ReplaceData{expected:first.body.version,source_epoch:first.body.source_epoch,snapshot:crate::owner_cell_wire::Snapshot{columns,rows:vec![],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
    h.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();h.owner_header_exchange(Request::Pair(crate::owner_header_wire::PairRequest::Publish{receipt:receipt.clone(),header:owner,body:empty})).unwrap();
    let zero:PairStamp=serde_json::from_value(host_read(&h)["actual"].clone()).unwrap();assert!(zero.body.successor(first.body));assert_eq!(detail().parent_pair,Some(first));
    assert!(matches!(h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:zero,relations:vec![]}),Err(BUSY)));
    h.owner_header_exchange(Request::Adopted(receipt.clone(),zero)).unwrap();h.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
    assert!(matches!(h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:zero,relations:vec![]}),Err(BUSY)));
    h.owner_header_exchange(Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();
    let stale=detail();assert!(stale.enabled);assert_eq!(stale.registry_incarnation,Some(registry));assert_eq!(stale.parent_pair,Some(first));
    let (w,o)=draw(&h,&scope,zero,5);assert_eq!(deny_paged(w,o),Err(STALE));assert_eq!(calls.lock().unwrap().len(),3);
    h.detail_internal_exchange(DQ::Rebind{scope:scope.clone(),expected:zero,relations:vec![]}).unwrap();let rebound=detail();assert!(rebound.enabled);assert_eq!(rebound.registry_incarnation,Some(registry));assert_eq!(rebound.parent_pair,Some(zero));
    let (w,o)=draw(&h,&scope,zero,6);c.owner_paged_open(scope.clone(),o,w,"i:1".into()).unwrap();let pt2=event(3,"table_paged_filter_choices_load");owner_page(&pt2);
    c.owner_paged_close(scope.clone(),pt2["catalogue"]["session"].as_u64().unwrap()).unwrap();h.detail_internal_exchange(DQ::Disable{scope:scope.clone()}).unwrap();h.owner_header_exchange(Request::RetireAt(scope,zero)).unwrap();assert!(!h.owner_header_close_pending());
}


#[test]fn width_programmatic_actual_worker_waits_exact_body_ack_and_keeps_root_receipt(){
    use crate::owner_header::{ColumnResize,WidthDip,ReceiptOrigin};
    let capture=Capture::new();let h=host_with_capture(&capture);capture.host.store(&h as *const _ as *mut RuneHost,Ordering::Release);
    let (scope,e)=host_register(&h);let w=|x|WidthDip::new(x).unwrap();let mut head=header(false);head.columns[0].resize=Some(ColumnResize{min_width_dip:w(80.),max_width_dip:w(260.),pixel_ppi:None});
    status(&h,Q::Pair(D1PairRequest::Install{scope:scope.clone(),expected:e,header:head.clone(),profile:profile(false),body:body(e,false)}));
    let get=host_read(&h);let pair:PairStamp=serde_json::from_value(get["actual"].clone()).unwrap();h.owner_header_exchange(Request::AdoptAt(serde_json::from_value(get["publication"]["identity"].clone()).unwrap())).unwrap();
    let (drawn,origin)=draw(&h,&scope,pair,1);let (_endpoint,c)=client(&h);let r=one_offer(&c,scope.clone(),drawn,origin,open());
    status(&h,Q::Claim(r.clone()));status(&h,Q::Begin(r.clone()));status(&h,Q::Mark(r.clone(),Effect::Committed));
    let mut done=complete(&r,profile(false));done.header=head.clone();assert!(matches!(h.d1_exchange_for_test(Q::Complete(done)).unwrap(),R::Current(_)));
    let terminal=tx(&h,&r);let old=host_read(&h)["transaction"].clone();let a=Action::SetColumnWidth{column:"i:1".into(),width_dip:w(140.)};
    let request=||serde_json::json!({"op":"programmatic_width_at","scope":scope,"expected":pair,"action":a});
    assert_eq!(d1_raw_status(&h,&request()),BUSY);assert_eq!(host_read(&h)["transaction"],old);
    assert!(h.d1_exchange_for_test(Q::Pair(D1PairRequest::Refresh{scope:scope.clone(),expected:pair,header:head.clone(),profile:profile(false),body:body(pair.body,false)})).is_err());
    status(&h,Q::Ack(terminal.clone()));let mut foreign=request();foreign["expected"]["header"]["columns"]=serde_json::json!(99);assert!(d1_raw_status(&h,&foreign)!=crate::OK);assert_eq!(host_read(&h)["transaction"],old);
    assert_eq!(d1_raw_status(&h,&request()),crate::OK);let get=host_read(&h);let width:Receipt=serde_json::from_value(get["transaction"]["receipt"].clone()).unwrap();
    assert_eq!(width.origin,Some(ReceiptOrigin::ProgrammaticWidth));assert_eq!(width.action,a);assert_eq!(width.expected,pair);assert_eq!(capture.calls.load(Ordering::Relaxed),1);
    assert!(serde_json::from_value::<BodyReceipt>(get["transaction"]["receipt"].clone()).is_err());
    // New native edge retires only this pre-effect reservation, not the old
    // already ACKed body receipt. Exact root Get cannot lose the new serial.
    c.owner_cell_native_boundary(1,2,None).unwrap();let t=host_read(&h)["transaction"].clone();assert_eq!(t["receipt"],serde_json::to_value(&width).unwrap());assert_eq!(t["phase"],"terminal");
    assert_eq!(d1_raw_status(&h,&request()),BUSY);assert_eq!(host_read(&h)["transaction"],t);
    h.owner_header_exchange(Request::Finish(width.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
    assert_eq!(capture.calls.load(Ordering::Relaxed),1);assert_eq!(host_read(&h)["actual"],serde_json::to_value(pair).unwrap());h.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();
}
