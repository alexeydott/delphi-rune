// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual common worker FIFO and internal editor model publication. Explicit
//! synthetic exposure fixture, not native V2 or public ABI acceptance.
use super::*;
use crate::owner_editor::{Group,Field,Selection};
use std::{cell::{Cell,RefCell},ffi::{c_char,CStr}};
const TREE:&CStr=c"{\"kind\":\"form\",\"name\":\"Root\",\"w\":320,\"h\":180,\"children\":[{\"kind\":\"edit\",\"name\":\"Plain\",\"text\":\"seed\",\"max_length\":64,\"w\":150,\"h\":32},{\"kind\":\"edit\",\"name\":\"Derived\",\"text\":\"SEED\",\"max_length\":64,\"read_only\":true,\"w\":150,\"h\":32},{\"kind\":\"edit\",\"name\":\"Legacy\",\"text\":\"ordinary\",\"w\":100,\"h\":30}]}";
#[derive(Default)]
struct Sink{h:Cell<*mut RuneHost>,receipt:Cell<Option<RibbonSourceReceipt>>,codes:RefCell<Vec<Result<(),Code>>>}
extern "C" fn offer(u:*mut c_void,_:*const c_char,kind:*const c_char,payload:*const c_char){
    let sink=unsafe{&*u.cast::<Sink>()};
    if unsafe{CStr::from_ptr(kind)}.to_bytes()!=b"ribbon_source_offer"{return;}
    let Ok(v)=serde_json::from_slice::<serde_json::Value>(unsafe{CStr::from_ptr(payload)}.to_bytes())else{return;};
    let r=&v["source_receipt"];
    if r["kind"]!="editor_draft"{return;}
    let (Some(receiver),Some(serial))=(r["receiver"].as_u64(),r["serial"].as_u64())else{return;};
    let r=RibbonSourceReceipt{receiver,serial,kind:RibbonSourceKind::EditorDraft};
    sink.receipt.set(Some(r));let h=unsafe{&*sink.h.get()};
    for op in [RibbonSourceOp::Reserve,RibbonSourceOp::Posted]{
        sink.codes.borrow_mut().push(h.ribbon_source_claim_event(r,op,false));
    }
}
fn group()->Group{
    let make=|name:&str,value:&str,editable:bool|Field{name:name.into(),occurrence:0,editable,max_units:64,
        draft:value.into(),raw:value.into(),committed:value.into(),display:value.into(),
        selection:editable.then_some(Selection{anchor:0,focus:4}),error:None};
    Group{generation:0,revision:1,dirty:false,fields:vec![make("Plain","seed",true),make("Derived","SEED",false)]}
}
fn setup(sink:&Sink)->Box<RuneHost>{
    let mut h=Box::new(RuneHost::start(Some(offer),(sink as*const Sink as*mut Sink).cast()).unwrap());
    sink.h.set(&mut*h);assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut*h,TREE.as_ptr())},crate::OK);
    let epoch=h.run(|s|Ok(s.stamp.epoch)).unwrap();
    h.install_owner_editor_group(epoch,group()).unwrap();h
}
fn current(h:&RuneHost)->Arc<Group>{
    h.run(|s|Ok(s.node("Plain",false)?.owner_editor.as_ref().unwrap().group.clone())).unwrap()
}
fn proof(c:&GuiClient,g:&Group,arrival:u64)->(ViewStamp,RibbonSourceInputProof){
    let stamp=c.snapshot(None).unwrap().unwrap().stamp;
    let native=RibbonSourceNative{receiver:c.owner_menu_gui_id().unwrap(),session:77,binding:1,viewport:1,activation:1,arrival};
    let e=RibbonSourceExposure{target:"Plain".into(),id:"Plain".into(),generation:g.generation,revision:g.revision,
        occurrence:g.fields[0].occurrence,frame:1,portal:0,interactive:true,anchor:"plain-field".into(),
        path:"root/plain/editor".into(),action:RibbonSourceAnchor::EditorText,detail:"10:1".into(),
        rect:[5.,5.,100.,30.].map(f32::to_bits),popup_root:0,panel_role:None};
    let mut b=e.clone();b.anchor="plain-base".into();b.path="root/plain".into();b.action=RibbonSourceAnchor::Base;
    b.detail.clear();b.interactive=false;b.rect=[0.,0.,160.,40.].map(f32::to_bits);
    c.ribbon_source_native(Some(native),arrival,None).unwrap();
    c.ribbon_source_presented(native,1,vec![b.clone(),e.clone()],None,None).unwrap();
    (stamp,RibbonSourceInputProof{native,exposure:e,input_tag:arrival,kind:RibbonSourceKind::EditorDraft,applied:None,base:b,panel:None})
}
fn synthetic_worker_consume(h:&RuneHost,r:RibbonSourceReceipt){
    // Explicit synthetic exposure fixture: public/generic editor Consume
    // is denied without actual GUI witness. Only this pure worker test
    // exercises final actor phase directly, never actual/production authority.
    assert_eq!(h.ribbon_source_claim_event(r,RibbonSourceOp::Consume,true),Err(STALE));
    let thread=std::thread::current().id();
    h.run(move|s|{let scope=s.ribbon_source.scope(r,thread)?;
        let live=s.source_scope_live(&scope);
        s.ribbon_source.consume(r,thread,true,live,Instant::now())
    }).unwrap();
}
fn admit(h:&RuneHost,c:&GuiClient,g:&Arc<Group>)->RibbonSourceReceipt{
    let (stamp,proof)=proof(c,g,1);let l=crate::owner_editor::Link{group:g.clone(),index:0,retired:false};
    let e=l.field().editor().unwrap();let p=l.candidate(&e,e.model_id(),"a").unwrap().unwrap();
    let r=c.owner_editor_offer(stamp,proof,"a".into(),p).unwrap();
    synthetic_worker_consume(h,r);r
}
fn next(g:&Group)->Group{
    let mut n=g.clone();n.revision+=1;n.dirty=true;
    let f=&mut n.fields[0];f.draft="a".into();f.raw="a".into();f.display="a".into();
    f.selection=Some(Selection{anchor:1,focus:1});
    let d=&mut n.fields[1];d.draft="A".into();d.raw="A".into();d.committed="A".into();d.display="A".into();n
}
#[test]
fn exact_worker_cohort_source_reply_only_after_claim_and_legacy_writer_rejected(){
    let sink=Sink::default();let h=setup(&sink);let window=h.open_embedded_gui().unwrap();let c=window.client();let g=current(&h);
    h.run(|s|{
        let plain=s.node("Plain",false)?;
        assert!(plain.edit_state().is_none());assert_eq!(plain.display_text(),"seed");
        assert_eq!(plain.local_edit("x".into(),1),Err(crate::UNSUPPORTED));
        assert!(plain.set_text("x".into()).is_err());
        assert!(s.node("Legacy",false)?.local_edit("ordinary!".into(),9).is_ok());Ok(())
    }).unwrap();
    let (stamp,p)=proof(&c,&g,1);let l=crate::owner_editor::Link{group:g.clone(),index:0,retired:false};
    let e=l.field().editor().unwrap();let proposal=l.candidate(&e,e.model_id(),"a").unwrap().unwrap();
    let r=c.owner_editor_offer(stamp,p,"a".into(),proposal).unwrap();
    assert_eq!(&*sink.codes.borrow(),&[Ok(()),Ok(())]);
    assert_eq!(h.owner_editor_readback(r,next(&g)),Err(STALE));
    assert_eq!(current(&h).as_ref(),g.as_ref()); // no optimistic update
    synthetic_worker_consume(&h,r);
    h.owner_editor_readback(r,next(&g)).unwrap();
    h.run(move|s|{
        let p=s.node("Plain",false)?.owner_editor.as_ref().unwrap().group.clone();
        let d=s.node("Derived",false)?.owner_editor.as_ref().unwrap();
        assert!(Arc::ptr_eq(&p,&d.group));assert_eq!(p.fields[0].committed,"seed");assert_eq!(p.fields[1].committed,"A");Ok(())
    }).unwrap();
    assert_eq!(h.owner_editor_readback(r,next(&g)),Err(STALE));
    h.ribbon_source_claim_event(r,RibbonSourceOp::Finish,false).unwrap();
    c.ribbon_source_terminal_ack(r).unwrap();
}
#[test]
fn failed_cohort_or_missing_consumed_outcome_retires_exact_prior_never_replays(){
    for missing in [false,true]{
        let sink=Sink::default();let h=setup(&sink);let w=h.open_embedded_gui().unwrap();let c=w.client();let g=current(&h);let r=admit(&h,&c,&g);
        if !missing{
            let mut invalid=next(&g);invalid.fields[1].occurrence+=1;
            assert_eq!(h.owner_editor_readback(r,invalid),Err(STALE));
            assert_eq!(h.owner_editor_readback(r,next(&g)),Err(STALE));
        }
        h.ribbon_source_claim_event(r,RibbonSourceOp::Finish,false).unwrap();
        h.run(|s|{
            assert!(s.node("Plain",false)?.owner_editor.as_ref().unwrap().retired);
            assert!(s.node("Derived",false)?.owner_editor.as_ref().unwrap().retired);Ok(())
        }).unwrap();
        assert_eq!(current(&h).as_ref(),g.as_ref());
        c.ribbon_source_terminal_ack(r).unwrap();
    }
}