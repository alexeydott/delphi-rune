// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual host FIFO + C callback/claim transport. Synthetic native input
//! exposures here are explicitly not physical presentation evidence.
use super::*;
use crate::{OK,rune_bridge_load_tree,rune_bridge_ribbon_load_v1,rune_bridge_ribbon_claim_event_v1,RuneRibbonSourceClaimV1};
use std::{cell::{Cell,RefCell},ffi::{c_char,CStr}};
const TREE:&CStr=c"{\"kind\":\"form\",\"name\":\"Root\",\"w\":320,\"h\":180,\"children\":[{\"kind\":\"ribbon\",\"name\":\"Main\",\"w\":320,\"h\":140}]}";
const XML:&CStr=c"<customUI><ribbon><tabs><tab id=\"home\" label=\"Home\"><group id=\"g\" label=\"Tools\"><button id=\"action\" label=\"Action\"/></group></tab></tabs></ribbon></customUI>";
fn claim(h:*mut RuneHost,r:RibbonSourceReceipt,op:u32,permission:u32)->Code{
    let q=RuneRibbonSourceClaimV1{struct_size:96,operation:op,kind:r.kind as u32,permission,receiver:r.receiver,serial:r.serial,reserved:0,
        native_session:0,native_binding:0,native_viewport:0,native_frame:0,native_popup:0,strip_left:0,strip_top:0,strip_right:0,strip_bottom:0};
    unsafe{rune_bridge_ribbon_claim_event_v1(h,&q)}
}
fn ack(h:*mut RuneHost,f:NativeMenuFence,strip:[u32;4],op:u32)->Code{
    // Explicit synthetic worker fixture: session77 is NOT a live LayerHost.
    // Raw ACK no longer accepts caller-asserted synthetic session identity.
    let h=unsafe{&*h};
    h.ribbon_source_applied_ack(RibbonSourceApplied{fence:f,strip},op==7,None)
        .and_then(|outcome|outcome.result).map_or_else(|e|e,|_|OK)
}
#[test]
fn raw_applied_mask_without_exact_live_session_never_grants_ack(){
    let sink=Sink::default();let mut h=setup(&sink);
    let q=RuneRibbonSourceClaimV1{struct_size:96,operation:6,kind:0,permission:0,receiver:0,serial:0,reserved:0,
        native_session:u64::MAX,native_binding:1,native_viewport:1,native_frame:1,native_popup:0,
        strip_left:0,strip_top:0,strip_right:100,strip_bottom:50};
    assert_eq!(unsafe{rune_bridge_ribbon_claim_event_v1(&mut*h,&q)},STALE);
}
const STRIP:[u32;4]=[0,0,640,80];
fn applied(h:*mut RuneHost,f:NativeMenuFence)->Code{ack(h,f,STRIP,6)}
fn revoked(h:*mut RuneHost,f:NativeMenuFence)->Code{ack(h,f,STRIP,7)}
fn applied_value(f:NativeMenuFence)->RibbonSourceApplied{RibbonSourceApplied{fence:f,strip:STRIP}}
#[derive(Default)]
struct Sink{
    host:Cell<*mut RuneHost>,receipt:Cell<Option<RibbonSourceReceipt>>,
    post:Cell<bool>,nested:Cell<bool>,codes:RefCell<Vec<Code>>,calls:Cell<u32>,
}
extern "C" fn callback(u:*mut c_void,_:*const c_char,kind:*const c_char,payload:*const c_char){
    // Never unwind across this foreign callback; record all results for assertions outside.
    let sink=unsafe{&*u.cast::<Sink>()};
    let k=unsafe{CStr::from_ptr(kind)}.to_string_lossy();
    if k=="nested-test"{
        if let Some(r)=sink.receipt.get(){sink.codes.borrow_mut().push(claim(sink.host.get(),r,1,0));}
        return;
    }
    if k!="ribbon_source_offer"{return}
    let Ok(v)=serde_json::from_slice::<serde_json::Value>(unsafe{CStr::from_ptr(payload)}.to_bytes())else{return};
    let r=&v["source_receipt"];
    let (Some(receiver),Some(serial))=(r["receiver"].as_u64(),r["serial"].as_u64())else{return};
    let kind=match r["kind"].as_str(){Some("date")=>RibbonSourceKind::Date,Some("search_submit")=>RibbonSourceKind::SearchSubmit,_=>return};
    let receipt=RibbonSourceReceipt{receiver,serial,kind};
    sink.receipt.set(Some(receipt));sink.calls.set(sink.calls.get()+1);
    if sink.nested.get(){
        // Other synchronous callback on the exact same host & thread must
        // not borrow the source receipt TLS merely because it is nested.
        let h=unsafe{&*sink.host.get()};let _=h.emit("Main","nested-test","{}");
    }
    sink.codes.borrow_mut().push(claim(sink.host.get(),receipt,1,0));
    sink.codes.borrow_mut().push(claim(sink.host.get(),receipt,3,1));
    if sink.post.get(){sink.codes.borrow_mut().push(claim(sink.host.get(),receipt,2,0));}
}
fn setup(sink:&Sink)->Box<RuneHost>{
    let mut h=Box::new(RuneHost::start(Some(callback),(sink as *const Sink as *mut Sink).cast()).unwrap());
    let p=&mut*h as *mut RuneHost;sink.host.set(p);
    assert_eq!(unsafe{rune_bridge_load_tree(p,TREE.as_ptr())},OK);
    assert_eq!(unsafe{rune_bridge_ribbon_load_v1(p,c"Main".as_ptr(),XML.as_ptr())},OK);h
}
fn state(h:&RuneHost,client:&GuiClient,arrival:u64,frame:u64)->(ViewStamp,RibbonSourceNative,RibbonSourceExposure){
    let snap=client.snapshot(None).unwrap().unwrap();
    let (generation,revision)=h.run(|s|{let m=s.ribbon_model("Main",true)?;Ok((m.generation,m.revision))}).unwrap();
    let native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:77,binding:1,viewport:1,activation:1,arrival};
    let exposure=RibbonSourceExposure{target:"Main".into(),id:"action".into(),generation,revision,occurrence:12,frame,portal:0,interactive:true,anchor:"action-input".into(),path:"root/source-base/action".into(),action:RibbonSourceAnchor::DateEnter,detail:String::new(),rect:[0.,0.,100.,30.].map(f32::to_bits),popup_root:0,panel_role:None};
    (snap.stamp,native,exposure)
}
fn base(e:&RibbonSourceExposure)->RibbonSourceExposure{let mut b=e.clone();b.anchor="action-base".into();b.path="root/source-base".into();b.action=RibbonSourceAnchor::Base;b.interactive=false;b.portal=0;b.popup_root=0;b.panel_role=None;b.detail.clear();b.rect=[0.,0.,300.,60.].map(f32::to_bits);b}
fn panel(e:&RibbonSourceExposure)->RibbonSourceExposure{
    let mut p=e.clone();p.action=RibbonSourceAnchor::Portal;p.interactive=false;
    p.anchor=format!("panel-{}",e.portal);p.path=format!("root/portal-{}",e.portal);p.detail=format!("marked-panel-{}",e.portal);p.panel_role=Some(RibbonSourcePanelRole::Dialog);p.rect=[0.,0.,300.,200.].map(f32::to_bits);p
}
fn exposures(e:&RibbonSourceExposure)->Vec<RibbonSourceExposure>{
    let mut v=vec![base(e),e.clone()];if e.portal!=0{v.push(panel(e));}v
}
fn fence(native:RibbonSourceNative,frame:u64,popup:u64)->NativeMenuFence{
    NativeMenuFence{session:native.session,binding:u32::try_from(native.binding).unwrap(),viewport:native.viewport,frame,popup}
}
fn geometry(native:RibbonSourceNative,frame:u64,list:&[RibbonSourceExposure])->RibbonSourceGeometry{
    let parts:Vec<_>=list.iter().filter(|p|p.action==RibbonSourceAnchor::Portal).map(|p|RibbonSourcePanel{
        key:p.anchor.clone(),marker:p.detail.clone(),role:p.panel_role.unwrap(),rect:[0,0,300,200]}).collect();
    RibbonSourceGeometry{fence:fence(native,frame,if parts.is_empty(){0}else{100}),pixels:[640,480],scale_bits:1f32.to_bits(),parts}
}
fn presented(c:&GuiClient,n:RibbonSourceNative,frame:u64,list:Vec<RibbonSourceExposure>,cont:Option<RibbonSourceContinuation>)->Result<(),Code>{
    let g=geometry(n,frame,&list);
    // Legacy fixture with no popup and no closing continuation represents a
    // full surface, not an overlay mask. Dedicated tests below prove base mask.
    let geometry=(g.fence.popup!=0||cont.is_some_and(|x|x.mode==SourceContinuationMode::TerminalPortalClosed)).then_some(g);
    c.ribbon_source_presented(n,frame,list,geometry,cont)
}
fn offer(c:&GuiClient,stamp:ViewStamp,native:RibbonSourceNative,e:RibbonSourceExposure)->Result<RibbonSourceReceipt,Code>{
    let ack=c.ribbon_source_applied_for_input(native)?;
    let proof=RibbonSourceInputProof{native,exposure:e.clone(),input_tag:native.arrival,kind:RibbonSourceKind::Date,
        applied:ack,base:base(&e),panel:(e.portal!=0).then(||panel(&e))};
    c.ribbon_source_offer(stamp,&e.target,&e.id,e.generation,e.revision,e.occurrence,RibbonSourceKind::Date,proof,
        |_|Ok(Some(serde_json::json!({"id":"action","fixture":"synthetic model proposal only"}))))
}
#[test]
fn actual_fifo_delivery_exact_nested_callback_and_later_claim_then_durable_terminal_same_model(){
    let sink=Sink::default();sink.post.set(true);sink.nested.set(true);
    let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let (stamp,native,e)=state(&h,&c,1,1);
    c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e.clone()).unwrap();
    assert_eq!(*sink.codes.borrow(),vec![STALE,OK,BUSY,OK]);
    assert_eq!(sink.receipt.get(),Some(r));assert_eq!(sink.calls.get(),1);
    let p=sink.host.get();
    assert_eq!(claim(p,r,3,1),OK);assert_eq!(claim(p,r,3,1),BUSY);
    assert_eq!(claim(p,r,4,0),BUSY);
    assert_eq!(claim(p,r,5,0),OK);assert_eq!(claim(p,r,5,0),STALE);
    let first=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();
    let again=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();
    assert_eq!(first,again);assert_eq!(first.receipt,r);assert_eq!(first.reason,SourceTerminalReason::Finished);
    assert_eq!(state(&h,&c,1,2).2.revision,e.revision);
    assert_eq!(c.ribbon_source_terminal_ack(RibbonSourceReceipt{serial:r.serial+1,..r}),Err(STALE));
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal,Some(first));
    c.ribbon_source_terminal_ack(r).unwrap();assert!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.is_none());
}
#[test]
fn actual_missing_post_ack_terminal_even_without_model_patch_and_no_source_claim(){
    let sink=Sink::default();let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();
    presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e).unwrap();assert_eq!(*sink.codes.borrow(),vec![OK,BUSY]);
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
    let t=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();assert_eq!(t.reason,SourceTerminalReason::Unclaimed);
    assert_eq!(t.receipt,r);c.ribbon_source_terminal_ack(r).unwrap();
}
#[test]
fn actual_meaningful_arrival_retires_old_posted_and_passive_tag_preserves_valid_ticket(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e.clone()).unwrap();
    c.ribbon_source_native(Some(native),2,Some(native)).unwrap(); // passive exact scope
    let newer=RibbonSourceNative{arrival:3,..native};
    c.ribbon_source_native(Some(newer),3,Some(native)).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
    let t=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();assert_eq!(t.receipt,r);
    assert_eq!(offer(&c,stamp,newer,e.clone()),Err(BUSY));
    c.ribbon_source_terminal_ack(r).unwrap();
    let fresh=offer(&c,stamp,newer,e).unwrap();
    c.ribbon_source_native(Some(newer),4,Some(newer)).unwrap(); // matching release/passive
    assert_eq!(claim(sink.host.get(),fresh,3,1),OK);
    assert_eq!(claim(sink.host.get(),fresh,5,0),OK);
}
#[test]
fn actual_native_hide_while_executing_does_not_abort_and_terminal_still_wakes_attached_owner(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),OK);
    c.ribbon_source_native(None,1,Some(native)).unwrap();
    assert_eq!(claim(sink.host.get(),r,4,0),BUSY);
    assert_eq!(claim(sink.host.get(),r,5,0),OK);
    let t=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();assert_eq!(t.receipt,r);
    assert_eq!(t.reason,SourceTerminalReason::Finished);
    assert_eq!(c.ribbon_source_native(Some(native),2,None),Err(STALE));
    c.ribbon_source_terminal_ack(r).unwrap();
    let fresh=RibbonSourceNative{activation:2,arrival:3,..native};c.ribbon_source_native(Some(fresh),3,None).unwrap();
}
#[test]
fn actual_wrong_host_and_foreign_thread_do_not_consume_current_receipt(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e).unwrap();
    let other=RuneHost::start(None,std::ptr::null_mut()).unwrap();assert_eq!(other.ribbon_source_claim_event(r,RibbonSourceOp::Consume,true),Err(STALE));
    // Worker method receives foreign caller's actual ThreadId, not a supplied
    // owner flag. Borrow is scoped to host lifetime and no GUI lifecycle race.
    let result=std::thread::scope(|scope|scope.spawn(||h.ribbon_source_claim_event(r,RibbonSourceOp::Consume,true)).join().unwrap());
    assert_eq!(result,Err(WRONG_THREAD));assert_eq!(claim(sink.host.get(),r,3,1),OK);assert_eq!(claim(sink.host.get(),r,5,0),OK);
}

#[test]
fn actual_intermediate_portal_or_geometry_change_retires_and_away_back_never_revives(){
    for portal_move in [true,false]{
        let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
        let (stamp,native,mut e)=state(&h,&c,10,1);
        e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;e.detail="2026-04-15".into();
        c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
        assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);
        let r=offer(&c,stamp,native,e.clone()).unwrap();
        let mut intermediate=e.clone();intermediate.frame=2;
        if portal_move{intermediate.portal=101;intermediate.path="root/portal-101/action".into();}else{intermediate.rect[0]=15f32.to_bits();}
        presented(&c,native,2,exposures(&intermediate),None).unwrap();
        let mut back=e.clone();back.frame=3;
        presented(&c,native,3,exposures(&back),None).unwrap();
        assert_eq!(claim(sink.host.get(),r,3,1),STALE);
        assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().receipt,r);
    }
}
#[test]
fn actual_pending_mask_requires_exact_receipt_and_same_anchor_geometry(){
    for own_mask in [false,true]{
        let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
        let (stamp,native,e)=state(&h,&c,10,1);
        c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
        let r=offer(&c,stamp,native,e.clone()).unwrap();let mut masked=e;masked.frame=2;masked.interactive=false;
        let continuation=own_mask.then_some(RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::PendingMasked,original_portal:0});
        presented(&c,native,2,exposures(&masked),continuation).unwrap();
        assert_eq!(claim(sink.host.get(),r,3,1),if own_mask{OK}else{STALE});
        if own_mask{assert_eq!(claim(sink.host.get(),r,5,0),OK);}
    }
}
#[test]
fn actual_terminal_portal_continuation_only_expected_exact_own_close_and_no_other_portal(){
    for other_portal in [false,true]{
        let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
        let (stamp,native,mut e)=state(&h,&c,10,1);
        e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;e.detail="2026-04-15".into();
        c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
        assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();let mut b=base(&e);b.frame=2;let mut list=vec![b];
        if other_portal{let mut other=e;other.frame=2;other.portal=101;other.path="root/portal-101/action".into();list.push(panel(&other));list.push(other)}
        let cont=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::TerminalPortalClosed,original_portal:100};
        presented(&c,native,2,list,Some(cont)).unwrap();
        assert_eq!(claim(sink.host.get(),r,3,1),if other_portal{STALE}else{OK});
        if !other_portal{assert_eq!(claim(sink.host.get(),r,5,0),OK)}
    }
}
#[test]
fn actual_invalid_drawn_explicit_retirement_is_exact_and_not_alien(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,e)=state(&h,&c,10,1);
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e).unwrap();
    assert_eq!(c.ribbon_source_retire_presentation(RibbonSourceNative{viewport:99,..native},1),Err(STALE));
    assert!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.is_none());
    assert_eq!(c.ribbon_source_retire_presentation(native,0),Err(STALE));
    c.ribbon_source_retire_presentation(native,1).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().receipt,r);
}
#[test]
fn actual_detach_reattach_old_executing_finish_wakes_new_receiver_without_terminal_tombstone(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,e)=state(&h,&c,10,1);
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let old=offer(&c,stamp,native,e).unwrap();
    assert_eq!(claim(sink.host.get(),old,3,1),OK);
    drop(window);let newer=h.open_embedded_gui().unwrap();let client=newer.client();
    let before=client.snapshot(None).unwrap().unwrap();assert!(before.ribbon_source_pending);
    assert_eq!(claim(sink.host.get(),old,5,0),OK);
    let after=client.snapshot(Some(before.stamp)).unwrap().expect("pending-only completion wakes current receiver");
    assert!(!after.ribbon_source_pending);assert!(after.ribbon_source_terminal.is_none());
    let(stamp,native,e)=state(&h,&client,11,1);
    client.ribbon_source_native(Some(native),11,None).unwrap();
    presented(&client,native,1,exposures(&e),None).unwrap();
    let fresh=offer(&client,stamp,native,e).unwrap();assert_ne!(old.receiver,fresh.receiver);
    assert_eq!(claim(sink.host.get(),fresh,3,1),OK);assert_eq!(claim(sink.host.get(),fresh,5,0),OK);
}

#[test]
fn exact_own_portal_close_does_not_authorize_reopened_old_anchor_even_same_token(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;e.detail="2026-04-15".into();
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();let mut b=base(&e);b.frame=2;
    let cont=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::TerminalPortalClosed,original_portal:100};
    presented(&c,native,2,vec![b],Some(cont)).unwrap();
    e.frame=3;presented(&c,native,3,exposures(&e),None).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().receipt,r);
}

#[test]
fn actual_open_portal_without_any_action_anchor_is_not_a_terminal_close_witness(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;e.detail="2026-04-15".into();
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();e.frame=2;
    let cont=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::TerminalPortalClosed,original_portal:100};
    presented(&c,native,2,vec![base(&e),panel(&e)],Some(cont)).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
}
#[test]
fn exact_prior_frame_invalidating_old_drawn_does_not_clear_newer_actual_presentation(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);c.ribbon_source_native(Some(native),10,None).unwrap();
    presented(&c,native,1,exposures(&e),None).unwrap();
    e.frame=2;presented(&c,native,2,exposures(&e),None).unwrap();
    assert_eq!(c.ribbon_source_retire_presentation(native,1),Err(STALE));
    let r=offer(&c,stamp,native,e).unwrap();assert_eq!(claim(sink.host.get(),r,3,1),OK);assert_eq!(claim(sink.host.get(),r,5,0),OK);
}
#[test]
fn actual_native_none_keeps_global_arrival_floor_and_zero_is_not_source_authority(){
    let sink=Sink::default();let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,e)=state(&h,&c,10,1);c.ribbon_source_native(Some(native),10,None).unwrap();
    c.ribbon_source_native(None,20,Some(native)).unwrap();
    let empty=RibbonSourceNative{activation:2,arrival:0,..native};
    assert_eq!(c.ribbon_source_native(Some(empty),19,None),Err(STALE));
    c.ribbon_source_native(Some(empty),20,None).unwrap();presented(&c,empty,1,exposures(&e),None).unwrap();
    assert_eq!(offer(&c,stamp,empty,e.clone()),Err(STALE));
    let old=RibbonSourceNative{arrival:10,..empty};assert_eq!(c.ribbon_source_native(Some(old),20,Some(empty)),Err(STALE));
    let fresh=RibbonSourceNative{arrival:21,..empty};c.ribbon_source_native(Some(fresh),21,Some(empty)).unwrap();
    assert!(offer(&c,stamp,fresh,e).is_ok());
}

#[test]
fn portal_offer_requires_prior_exact_applied_ack_and_compatible_actual_frame_lineage(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    assert_eq!(offer(&c,stamp,native,e.clone()),Err(STALE));
    let old=fence(native,1,100);
    assert_eq!(applied(sink.host.get(),NativeMenuFence{popup:101,..old}),STALE);
    assert_eq!(applied(sink.host.get(),NativeMenuFence{frame:2,..old}),STALE);
    assert_eq!(applied(sink.host.get(),NativeMenuFence{viewport:2,..old}),STALE);
    e.frame=2;presented(&c,native,2,exposures(&e),None).unwrap();
    assert_eq!(applied(sink.host.get(),old),OK); // genuinely compatible actual intervening frame
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),Some(applied_value(old)));
    e.frame=3;presented(&c,native,3,exposures(&e),None).unwrap();
    let r=offer(&c,stamp,native,e.clone()).unwrap();assert_eq!(claim(sink.host.get(),r,3,1),OK);assert_eq!(claim(sink.host.get(),r,5,0),OK);
}
#[test]
fn portal_ack_does_not_survive_missing_frame_geometry_or_disabled_away_back(){
    for disabled in [false,true] {
        let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
        let(stamp,native,mut e)=state(&h,&c,10,1);e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
        c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
        let old=fence(native,1,100);assert_eq!(applied(sink.host.get(),old),OK);
        let mut next=e.clone();next.frame=2;
        if disabled{next.interactive=false;presented(&c,native,2,exposures(&next),None).unwrap();}
        else {
            let mut g=geometry(native,2,&exposures(&next));g.fence.frame=3; // skipped actual native frame
            c.ribbon_source_presented(native,2,exposures(&next),Some(g),None).unwrap();
        }
        e.frame=4;presented(&c,native,4,exposures(&e),None).unwrap();
        assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),None);
        assert_eq!(applied(sink.host.get(),old),STALE);
        assert_eq!(offer(&c,stamp,native,e.clone()),Err(STALE));
        assert_eq!(applied(sink.host.get(),fence(native,4,100)),OK);
        assert!(offer(&c,stamp,native,e).is_ok());
    }
}
#[test]
fn empty_but_presented_exact_marked_portal_can_be_acked_but_cannot_offer_action(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();
    presented(&c,native,1,vec![base(&e),panel(&e)],None).unwrap();
    assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);
    assert_eq!(offer(&c,stamp,native,e),Err(STALE));
}

#[test]
fn skipped_actual_native_frame_cannot_authorize_even_expected_own_terminal_close(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    assert_eq!(applied(sink.host.get(),fence(native,1,100)),OK);let r=offer(&c,stamp,native,e.clone()).unwrap();
    e.frame=2;let list=vec![base(&e)];let mut g=geometry(native,2,&list);g.fence.frame=3;
    let cont=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::TerminalPortalClosed,original_portal:100};
    c.ribbon_source_presented(native,2,list,Some(g),Some(cont)).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),STALE);
}

#[test]
fn foreign_portal_anchor_outside_exact_independent_panel_is_not_an_applied_source_action(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(_,native,mut e)=state(&h,&c,10,1);e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();
    for rect in [[299.,10.,30.,20.],[-0.1,10.,20.,20.],[10.,199.,20.,30.],[301.,0.,20.,20.]]{
        let mut bad=e.clone();bad.rect=rect.map(f32::to_bits);
        assert_eq!(presented(&c,native,1,exposures(&bad),None),Err(BAD_ARGUMENT),"outside exact marked panel {rect:?}");
    }
    // A different root token cannot borrow an actual current panel mask.
    let mut bad=e.clone();bad.popup_root=101;
    assert_eq!(presented(&c,native,1,exposures(&bad),None),Err(BAD_ARGUMENT));
    presented(&c,native,1,exposures(&e),None).unwrap();
}
#[test]
fn old_captured_base_geometry_cannot_be_rebased_to_current_same_anchor(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let mut old=base(&e);e.frame=2;old.frame=2;let mut changed=old.clone();changed.rect[2]=320f32.to_bits();
    presented(&c,native,2,vec![changed,e.clone()],None).unwrap();
    let proof=RibbonSourceInputProof{native,exposure:e.clone(),input_tag:native.arrival,kind:RibbonSourceKind::Date,
        applied:None,base:old,panel:None};
    assert_eq!(c.ribbon_source_offer(stamp,&e.target,&e.id,e.generation,e.revision,e.occurrence,RibbonSourceKind::Date,proof,
        |_|Ok(Some(serde_json::json!({"fixture":"old base"})))),Err(STALE));
}

#[test]
fn foreign_key_in_other_actual_hierarchy_cannot_borrow_portal_or_base_authority(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(_,native,mut e)=state(&h,&c,10,1);c.ribbon_source_native(Some(native),10,None).unwrap();
    let mut sibling=e.clone();sibling.path="root/other/action".into();
    assert_eq!(presented(&c,native,1,exposures(&sibling),None),Err(BAD_ARGUMENT));
    sibling.path="root/source-base-other/action".into();
    assert_eq!(presented(&c,native,1,exposures(&sibling),None),Err(BAD_ARGUMENT));
    sibling.path=e.path.clone();sibling.rect=[290.,0.,50.,20.].map(f32::to_bits);
    assert_eq!(presented(&c,native,1,exposures(&sibling),None),Err(BAD_ARGUMENT));
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    let mut sibling=e.clone();sibling.path="root/portal-100-other/action".into();
    assert_eq!(presented(&c,native,1,exposures(&sibling),None),Err(BAD_ARGUMENT));
    presented(&c,native,1,exposures(&e),None).unwrap();
}

#[test]
fn exact_native_retire_is_idempotent_and_cannot_retire_newer_scope(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(_,native,_)=state(&h,&c,10,1);
    c.ribbon_source_native(Some(native),10,None).unwrap();
    assert_eq!(c.ribbon_source_retire_native_exact(RibbonSourceNative{activation:99,..native},10),Err(STALE));
    c.ribbon_source_retire_native_exact(native,10).unwrap();
    c.ribbon_source_retire_native_exact(native,10).unwrap();
    let fresh=RibbonSourceNative{activation:2,arrival:0,..native};c.ribbon_source_native(Some(fresh),11,None).unwrap();
    assert_eq!(c.ribbon_source_retire_native_exact(native,11),Err(STALE));
    c.ribbon_source_retire_native_exact(fresh,11).unwrap();
}
#[test]
fn aggregate_utf8_metadata_limit_precedes_exposure_map_construction(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(_,native,e)=state(&h,&c,10,1);c.ribbon_source_native(Some(native),10,None).unwrap();
    let mut list=vec![base(&e)];
    // Each individually bounded anchor, count under 32768, but aggregate
    // UTF-8 metadata exceeds the actual source frame budget.
    for i in 0..1100{
        let mut a=e.clone();a.anchor=format!("a-{i}-{}","x".repeat(4000));a.path=format!("root/source-base/{i}-{}","y".repeat(7900));
        list.push(a);
    }
    assert_eq!(presented(&c,native,1,list,None),Err(OUT_OF_RANGE));
    presented(&c,native,1,exposures(&e),None).unwrap();
}

#[test]
fn actual_base_mask_requires_applied_strip_and_rejects_same_frame_conflict_until_new_draw(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    c.ribbon_source_native(Some(native),10,None).unwrap();
    let list=exposures(&e);let old=fence(native,1,0);
    c.ribbon_source_presented(native,1,list.clone(),Some(geometry(native,1,&list)),None).unwrap();
    assert_eq!(offer(&c,stamp,native,e.clone()),Err(STALE));
    assert_eq!(applied(p,NativeMenuFence{popup:100,..old}),STALE);
    assert_eq!(ack(p,old,[0,0,640,481],6),STALE); // outside physical viewport
    assert_eq!(ack(p,old,[0,0,90,80],6),OK); // actual strip may be narrower than its logical hit
    assert_eq!(offer(&c,stamp,native,e.clone()),Err(STALE)); // visible action not wholly installed
    assert_eq!(applied(p,old),STALE); // conflicting same-frame strip must retire, not rewrite
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),None);
    assert_eq!(applied(p,old),STALE); // no stale ACK revival
    e.frame=2;let list=exposures(&e);let fresh=fence(native,2,0);
    c.ribbon_source_presented(native,2,list.clone(),Some(geometry(native,2,&list)),None).unwrap();
    assert_eq!(applied(p,old),STALE);assert_eq!(applied(p,fresh),OK);
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),Some(applied_value(fresh)));
    assert!(offer(&c,stamp,native,e).is_ok());
}
#[test]
fn actual_base_and_popup_ack_are_shared_without_source_mounts_but_grant_no_source_command(){
    let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    c.ribbon_source_native(Some(native),10,None).unwrap();
    // Worker receives complete actual native geometry independently of the
    // number of source-owned actionable fields. A static sibling may use it.
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    let g=geometry(native,1,&exposures(&e));
    c.ribbon_source_presented(native,1,vec![],Some(g),None).unwrap();
    assert_eq!(applied(p,fence(native,1,100)),OK);
    assert_eq!(offer(&c,stamp,native,e.clone()),Err(STALE));
    let closed=geometry(native,2,&[]);
    c.ribbon_source_presented(native,2,vec![],Some(closed),None).unwrap();
    assert_eq!(applied(p,fence(native,1,100)),STALE);
    assert_eq!(applied(p,fence(native,2,0)),OK);
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),Some(applied_value(fence(native,2,0))));
}
#[test]
fn exact_external_disarm_retires_posted_only_and_newer_applied_frame_is_not_revoked_by_old_mask(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    c.ribbon_source_native(Some(native),10,None).unwrap();
    let list=exposures(&e);
    c.ribbon_source_presented(native,1,list.clone(),Some(geometry(native,1,&list)),None).unwrap();
    let old=fence(native,1,0);assert_eq!(applied(p,old),OK);
    e.frame=2;let list=exposures(&e);let current=fence(native,2,0);
    c.ribbon_source_presented(native,2,list.clone(),Some(geometry(native,2,&list)),None).unwrap();
    assert_eq!(applied(p,current),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();
    // A compatible older frame with a different asserted strip is alien to
    // the latest installed acknowledgement and must not retire the new offer.
    assert_eq!(ack(p,old,[0,0,640,79],6),STALE);
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),Some(applied_value(old)));
    assert!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.is_none());
    assert_eq!(revoked(p,old),STALE); // latest actual native Apply was frame 2
    assert_eq!(ack(p,current,[0,0,640,79],7),STALE); // alien strip must not consume
    assert_eq!(revoked(p,current),OK);
    assert_eq!(claim(p,r,3,1),STALE);
    let t=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();
    assert_eq!(t.receipt,r);assert_eq!(t.reason,SourceTerminalReason::Retired);
    c.ribbon_source_terminal_ack(r).unwrap();
    assert_eq!(applied(p,current),STALE);
    e.frame=3;let newer=RibbonSourceNative{arrival:11,..native};
    c.ribbon_source_native(Some(newer),11,Some(native)).unwrap();
    let list=exposures(&e);let fresh=fence(native,3,0);
    c.ribbon_source_presented(newer,3,list.clone(),Some(geometry(newer,3,&list)),None).unwrap();
    assert_eq!(applied(p,fresh),OK);assert_eq!(revoked(p,current),STALE);
    let r=offer(&c,stamp,newer,e).unwrap();assert_eq!(claim(p,r,3,1),OK);
    assert_eq!(revoked(p,fresh),OK); // cannot cancel already executing source
    assert_eq!(claim(p,r,5,0),OK);
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().reason,SourceTerminalReason::Finished);
}
#[test]
fn external_disarm_matches_old_applied_mask_during_own_pending_render(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    let old=fence(native,1,100);assert_eq!(applied(p,old),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();
    e.frame=2;e.interactive=false;
    let continuation=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::PendingMasked,original_portal:100};
    presented(&c,native,2,exposures(&e),Some(continuation)).unwrap();
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),None);
    assert_eq!(ack(p,old,[0,0,640,79],7),STALE);
    assert_eq!(revoked(p,old),OK);
    assert_eq!(claim(p,r,3,1),STALE);
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().reason,SourceTerminalReason::Retired);
}

#[test]
fn pending_own_mask_cannot_rebase_source_command_to_a_different_actual_strip(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    e.portal=100;e.popup_root=100;e.path="root/portal-100/action".into();e.action=RibbonSourceAnchor::DateDay;
    c.ribbon_source_native(Some(native),10,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();
    assert_eq!(applied(p,fence(native,1,100)),OK);
    let r=offer(&c,stamp,native,e.clone()).unwrap();
    e.frame=2;e.interactive=false;
    let continuation=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::PendingMasked,original_portal:100};
    presented(&c,native,2,exposures(&e),Some(continuation)).unwrap();
    assert_eq!(c.ribbon_source_applied_for_input(native).unwrap(),None);
    let new=fence(native,2,100);
    assert_eq!(ack(p,new,[0,0,640,79],6),STALE);
    assert_eq!(claim(p,r,3,1),STALE);
    assert_eq!(applied(p,new),STALE);
}

#[test]
fn actual_same_latest_frame_conflicting_strip_retires_only_current_posted_authority(){
    let sink=Sink::default();sink.post.set(true);let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();
    let(stamp,native,mut e)=state(&h,&c,10,1);let p=sink.host.get();
    c.ribbon_source_native(Some(native),10,None).unwrap();
    let list=exposures(&e);
    c.ribbon_source_presented(native,1,list.clone(),Some(geometry(native,1,&list)),None).unwrap();
    let old=fence(native,1,0);assert_eq!(applied(p,old),OK);
    e.frame=2;let list=exposures(&e);let current=fence(native,2,0);
    c.ribbon_source_presented(native,2,list.clone(),Some(geometry(native,2,&list)),None).unwrap();
    assert_eq!(applied(p,current),OK);let r=offer(&c,stamp,native,e).unwrap();
    assert_eq!(ack(p,old,[0,0,640,79],6),STALE);
    assert!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.is_none());
    assert_eq!(ack(p,current,[0,0,640,79],6),STALE);
    assert_eq!(claim(p,r,3,1),STALE);
    assert_eq!(c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap().receipt,r);
    assert_eq!(applied(p,current),STALE);
}

#[test]
fn common_menu_switch_mask_is_applied_not_merely_drawn_and_exact_up_spent_once(){
    let mut b=RibbonSourceBook::default();b.attach(1).unwrap();
    let n=RibbonSourceNative{receiver:1,session:7,binding:2,viewport:8,activation:1,arrival:10};
    b.native(Some(n),10,1,None).unwrap();
    let rect=[18,70,100,200];let g=RibbonSourceGeometry{fence:fence(n,3,99),pixels:[640,480],scale_bits:1f32.to_bits(),
        parts:vec![RibbonSourcePanel{key:"menu".into(),marker:"exact-marker".into(),role:RibbonSourcePanelRole::Menu,rect}]};
    b.presented(n,3,vec![],Some(g.clone()),None).unwrap();
    let old=RibbonSourceApplied{fence:g.fence,strip:STRIP};
    assert!(!b.menu_switch_mask(n,old,&[rect]));b.applied_ack(1,old).unwrap();
    assert!(b.menu_switch_mask(n,old,&[rect]));
    let mut newer=g.clone();newer.fence.frame=4;
    b.presented(n,4,vec![],Some(newer.clone()),None).unwrap();
    let fresh=RibbonSourceApplied{fence:newer.fence,strip:STRIP};
    assert!(b.menu_switch_mask(n,old,&[rect]));assert!(!b.menu_switch_mask(n,fresh,&[rect]));
    b.applied_ack(1,fresh).unwrap();assert!(b.menu_switch_mask(n,fresh,&[rect]));
    assert!(!b.menu_switch_mask(n,fresh,&[[19,70,100,200]]));
    assert!(!b.menu_switch_mask(n,RibbonSourceApplied{strip:[0,0,640,81],..fresh},&[rect]));
    b.native(Some(n),11,1,Some(n)).unwrap(); // real matching Up, same meaningful arrival
    assert!(!b.menu_switch_input(n,10));assert!(b.menu_switch_input(n,11));assert!(!b.menu_switch_input(n,11));
    assert!(!b.menu_switch_input(n,12));assert!(!b.menu_switch_input(RibbonSourceNative{viewport:9,..n},11));
    b.applied_revoke(1,fresh).unwrap();assert!(!b.menu_switch_mask(n,fresh,&[rect]));
}

#[path="gui_ribbon_date_geometry.rs"] mod geometry_probe;

// Actual retained kit geometry paired with the existing *test-only* trusted
// actor ingress. The synthetic mask is not Win32/HRGN or raw input authority.
#[test]
fn actual_date_pending_segment_geometry_retires_reflow_but_accepts_stable_clear_and_typed() {
    use rune::{Cx,El,Env,Key,KeyEvent,Mods,Runtime,el};
    use rune_kit_core::{DateField,DateFieldGesture,DateFieldEdit,DateFieldState,DateLabels,DateValue,Kit};
    use crate::ribbon::DateCommitIntent;
    use rune_i18n::LocaleFormats;
    struct View { field:DateFieldState, fixed:bool, pending:bool, shift:f32, signals:Vec<DateFieldGesture>, cache:geometry_probe::Cache }
    fn paint(s:&View,_:&mut Cx<View>)->El {
        let kit=Kit::neutral(true);let mut layers=vec![];
        let labels=DateLabels::from_locale(&LocaleFormats::new("en-GB"));
        let plan=if s.fixed{s.cache.get(&kit,&labels,Some("en-GB"))}else{None};
        let base=DateField::new(&s.field).key("actual-date").width(Some(162.)).height(28.)
            .locale("en-GB").labels(labels)
            .show_picker(false).leading_icon(false).whole_selection(true)
            .disabled(s.pending||(s.fixed&&plan.is_none())).read_only(s.pending).allow_empty(true)
            .on_edit_opt(|s:&mut View|if s.pending{None}else{Some(&mut s.field)})
            .on_gesture(|s:&mut View,g,_|s.signals.push(g));
        let field=if let Some(plan)=plan{assert!(plan.required<=162.);base.fixed_segment_widths(plan.widths)}else{base};
        rune_kit_core::root(el().key("actual-base").size(188.,28.)
            .child(field.build(&kit,&mut layers).absolute(s.shift,0.)),layers)
    }
    fn render(rt:&mut Runtime<View>){rt.frame(0.016);}
    fn actual(rt:&mut Runtime<View>,template:&RibbonSourceExposure,frame:u64)->Vec<RibbonSourceExposure>{
        let entries=rt.elements();let mut result=vec![base(template)];
        result[0].frame=frame;
        let actual_base=entries.iter().find(|v|!v.exiting&&v.key.as_deref()==Some("actual-base")).expect("real date composite");
        result[0].rect=actual_base.rect.map(f32::to_bits);
        for name in ["day","month","year"]{
            let key=format!("actual-date-{name}");
            let v=entries.iter().find(|v|!v.exiting&&v.key.as_deref()==Some(key.as_str())).expect("real keyed date segment");
            assert_eq!(v.role,"spinbutton");assert!(v.rect[2]>0.&&v.rect[3]>0.);
            let mut e=template.clone();e.frame=frame;e.anchor=key;e.path=format!("root/source-base/{name}");
            e.interactive=!v.disabled&&!v.inert;e.rect=v.rect.map(f32::to_bits);
            result.push(e);
        }
        result
    }
    fn send(rt:&mut Runtime<View>,key:Key,mods:Mods){
        rt.key(KeyEvent{key,mods});for _ in 0..4{render(rt)}
    }
    let initial=DateValue::new(2024,3,13).unwrap();
    for (fixed,clear,foreign_move) in [(false,true,false),(true,true,false),(true,false,false),(true,true,true)] {
        let sink=Sink::default();sink.post.set(true);let mut h=setup(&sink);
        let owned=c"<customUI><ribbon><tabs><tab id='home'><group id='g'><dateField id='action' dateValue='2024-03-13' allowEmpty='true' sourceOwned='true' onChange='SetDate'/></group></tab></tabs></ribbon></customUI>";
        assert_eq!(unsafe{rune_bridge_ribbon_load_v1(&mut*h,c"Main".as_ptr(),owned.as_ptr())},OK);
        let window=h.open_embedded_gui().unwrap();let c=window.client();let p=sink.host.get();
        let(stamp,native,template)=state(&h,&c,11,1);
        let mut rt=Runtime::new(View{field:DateFieldState::new(Some(initial)),fixed,pending:false,shift:0.,signals:vec![],cache:geometry_probe::Cache::default()},
            paint,(188.,28.),Env::new(true,1.5));
        for _ in 0..4{render(&mut rt)}
        let r=rt.elements().into_iter().find(|v|v.key.as_deref()==Some("actual-date-day")).unwrap().rect;
        rt.pointer_down(r[0]+r[2]/2.,r[1]+r[3]/2.);rt.pointer_up(r[0]+r[2]/2.,r[1]+r[3]/2.);render(&mut rt);
        if clear{
            send(&mut rt,Key::Command('a'),Mods{ctrl:true,cmd:true,..Default::default()});
            assert!(rt.state.field.whole_selected());
            send(&mut rt,Key::Delete,Mods::default());
            assert_eq!(rt.state.field.value(),None);
            assert!(matches!(rt.state.signals.last(),Some(DateFieldGesture::Edited{edit:DateFieldEdit::WholeClear,..})));
        }else{send(&mut rt,Key::Up,Mods::default());assert_eq!(rt.state.field.value(),DateValue::new(2024,3,14));}
        let candidate=rt.state.field.value().map(|v|v.to_string());
        let intent=if clear{DateCommitIntent::Clear}else{DateCommitIntent::Typed};
        let before=actual(&mut rt,&template,1);
        let mut g=geometry(native,1,&before);g.scale_bits=1.5f32.to_bits();
        c.ribbon_source_native(Some(native),11,None).unwrap();
        c.ribbon_source_presented(native,1,before.clone(),Some(g),None).unwrap();
        assert_eq!(ack(p,fence(native,1,0),[0,0,640,120],6),OK);
        let active=before[1].clone();
        let proof=RibbonSourceInputProof{native,exposure:active.clone(),input_tag:native.arrival,kind:RibbonSourceKind::Date,
            applied:c.ribbon_source_applied_for_input(native).unwrap(),base:before[0].clone(),panel:None};
        let proposed=candidate.clone();
        let r=c.ribbon_source_offer(stamp,&active.target,&active.id,active.generation,active.revision,active.occurrence,
            RibbonSourceKind::Date,proof,move|m|m.date_offer("action",proposed,intent)).unwrap();
        assert_eq!(*sink.codes.borrow(),vec![OK,BUSY,OK]);
        assert_eq!(sink.calls.get(),1);
        assert_eq!(h.run(|s|Ok(s.ribbon_model("Main",true)?.controls["action"].date.as_ref().unwrap().value.clone())).unwrap().as_deref(),Some("2024-03-13"));
        let continuation=RibbonSourceContinuation{receipt:r,mode:SourceContinuationMode::PendingMasked,original_portal:0};
        rt.update(|s,_|{
            s.pending=true;
            // Old renderer restores the base while pending. New renderer keeps
            // the actual candidate and fixed segment widths, not accepted model.
            if !fixed{s.field.set_value(Some(initial));}
            if foreign_move{s.shift=2.;}
        });
        let should_accept=fixed&&!foreign_move;
        for frame in 2..=7 {
            render(&mut rt);
            let now=actual(&mut rt,&template,frame);
            assert!(now.iter().skip(1).all(|e|!e.interactive),"actual disabled slots");
            let same=before.iter().zip(&now).all(|(a,b)|a.same_anchor(b));
            eprintln!("fixed={fixed} clear={clear} foreign_move={foreign_move} frame={frame} same={same}");
            if should_accept{assert!(same,"every actual intervening fixed frame must match");}
            let mut g=geometry(native,frame,&now);g.scale_bits=1.5f32.to_bits();
            c.ribbon_source_presented(native,frame,now,Some(g),Some(continuation)).unwrap();
            if let Some(t)=c.snapshot(None).unwrap().and_then(|snap|snap.ribbon_source_terminal.clone()){
                assert!(!should_accept);assert_eq!(t.reason,SourceTerminalReason::Retired);assert_eq!(t.receipt,r);
                break;
            }
        }
        assert_eq!(claim(p,r,3,1),if should_accept{OK}else{STALE});
        if should_accept{
            // One synthetic neutral authoritative owner readback, after consume.
            let patch=std::ffi::CString::new(serde_json::json!({"generation":active.generation,"revision":active.revision,"controls":[{"id":"action","date":{"value":candidate}}]}).to_string()).unwrap();
            assert_eq!(unsafe{crate::rune_bridge_ribbon_patch_v1(p,c"Main".as_ptr(),patch.as_ptr())},OK);
            assert_eq!(claim(p,r,5,0),OK);
            assert_eq!(state(&h,&c,11,8).2.revision,active.revision+1);
        }else{
            assert_eq!(state(&h,&c,11,8).2.revision,active.revision);
        }
        let t=c.snapshot(None).unwrap().unwrap().ribbon_source_terminal.unwrap();
        assert_eq!(t.receipt,r);
        assert_eq!(t.reason,if should_accept{SourceTerminalReason::Finished}else{SourceTerminalReason::Retired});
        c.ribbon_source_terminal_ack(r).unwrap();
    }
}

#[cfg(windows)]
fn setup_window(sink:&Sink)->Box<RuneHost>{
    let mut h=setup(sink);let p=&mut*h as *mut RuneHost;
    let tree=c"{\"kind\":\"form\",\"name\":\"Root\",\"w\":640,\"h\":320,\"children\":[{\"kind\":\"ribbon\",\"name\":\"Main\",\"w\":320,\"h\":140},{\"kind\":\"table\",\"name\":\"Grid\",\"x\":12,\"y\":160,\"w\":180,\"h\":128,\"data_nav\":{\"empty_view\":true}}]}";
    assert_eq!(unsafe{rune_bridge_load_tree(p,tree.as_ptr())},OK);
    assert_eq!(unsafe{rune_bridge_ribbon_load_v1(p,c"Main".as_ptr(),XML.as_ptr())},OK);
    h.run(|s|{crate::host::owner_cell_window_host::tests::source(s);Ok(())}).unwrap();h
}
#[cfg(windows)]
fn window_read(c:&GuiClient)->crate::host::WindowReceipt{
    use crate::owner_cell_window::Binding;
    let b=Binding{session:77,attachment:1,thread:std::thread::current().id()};
    c.owner_cell_native_scope(crate::host::NativeCellScope{session:77,attachment:1,geometry_epoch:1,focus_epoch:1,thread:b.thread,interactive:false}).unwrap();
    draw_window(c,1).unwrap().unwrap()
}
#[cfg(windows)]
fn draw_window(c:&GuiClient,frame:u64)->Result<Option<crate::host::WindowReceipt>,Code>{
    use crate::owner_cell_window::{Binding,Drawn};
    let b=Binding{session:77,attachment:1,thread:std::thread::current().id()};let stamp=c.snapshot(None).unwrap().unwrap().stamp;
    let d=Drawn{binding:b,activation:1,viewport_epoch:1,input_epoch:1,focus_epoch:1,frame,viewport:[12.,160.,180.,128.],body_clip:[12.,188.,180.,100.],offset:[150.,10000.],max:[300.,19900.],visible:true,focused:false};
    c.owner_window_drawn("Grid".into(),stamp,d).map(|status|status.offer)
}
#[cfg(windows)]
#[test]
fn actual_raw_source_consume_and_window_read_exact_new_business_mutual_exclusion(){
    let sink=Sink::default();sink.post.set(true);let h=setup_window(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let w=window_read(&c);let thread=std::thread::current().id();let read=w.clone();let id=h.run(move |s|s.window_claim("Grid",&read,thread,Instant::now())).unwrap();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();let r=offer(&c,stamp,native,e).unwrap();
    assert_eq!(claim(sink.host.get(),RibbonSourceReceipt{serial:r.serial+1,..r},3,1),STALE);
    assert_eq!(claim(sink.host.get(),r,3,1),BUSY);assert_eq!(claim(sink.host.get(),r,3,1),BUSY);
    let read=w.clone();assert_eq!(h.run(move |s|s.window_finish("Grid",id,&read,thread)),Ok(()));
    assert_eq!(claim(sink.host.get(),r,3,1),OK);assert_eq!(claim(sink.host.get(),r,5,0),OK);c.ribbon_source_terminal_ack(r).unwrap();
    assert_eq!(claim(sink.host.get(),r,5,0),STALE);
}
#[cfg(windows)]
#[test]
fn actual_existing_source_turn_blocks_window_read_claim_until_exact_terminal_ack(){
    let sink=Sink::default();sink.post.set(true);let h=setup_window(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();
    let old=window_read(&c);let thread=std::thread::current().id();
    let (stamp,native,e)=state(&h,&c,1,1);c.ribbon_source_native(Some(native),1,None).unwrap();presented(&c,native,1,exposures(&e),None).unwrap();let r=offer(&c,stamp,native,e).unwrap();
    assert_eq!(claim(sink.host.get(),r,3,1),OK);
    let read=old.clone();assert_eq!(h.run(move |s|s.window_claim("Grid",&read,thread,Instant::now())),Err(STALE));
    assert!(draw_window(&c,2).unwrap().is_none(),"no latent read during another source turn");
    assert_eq!(claim(sink.host.get(),r,5,0),OK);c.ribbon_source_terminal_ack(r).unwrap();
    let read=old.clone();assert_eq!(h.run(move |s|s.window_claim("Grid",&read,thread,Instant::now())),Err(STALE));
    assert_eq!(draw_window(&c,2),Err(STALE));
    let w=draw_window(&c,3).unwrap().unwrap();let read=w.clone();let id=h.run(move |s|s.window_claim("Grid",&read,thread,Instant::now())).unwrap();
    assert_eq!(h.run(move |s|s.window_finish("Grid",id,&w,thread)),Ok(()));
}
