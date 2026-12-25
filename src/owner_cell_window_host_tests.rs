// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact host State/Book/Spec reducer tests. Trusted Drawn test inputs only;
//! native Session/renderer/provider integration is not claimed by this fixture.
use super::*;
use crate::{UiNode,owner_cell::{Capabilities,Cell},owner_cell_wire::Patch,owner_cell_window::{OrderStamp,extent::Extents}};
fn tree()->UiNode{
    let mut t:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":220,"h":180,"children":[{"kind":"table","name":"Grid","w":180,"h":128,"data_nav":{"empty_view":true}},{"kind":"ribbon","name":"Ribbon"}]}"#).unwrap();
    t.prepare(&mut Default::default()).unwrap();t
}
fn order()->Order{Order{stamp:OrderStamp{source_epoch:1,order_epoch:1,content_revision:1,extent_epoch:1},total:1000,extents:Extents::Uniform(20),capacity:24,
    columns:vec![crate::data_nav::Column{key:"one".into(),label:"One".into(),width:480.,editable:false}],sort:None}}
fn rows(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![format!("value {i}")]}).collect()}
pub(in crate::host) fn source(s:&mut State){
    let order=order();let range=Range{start:0,count:12};let version=s.mutate(false,|s|s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns:order.columns.clone(),rows:rows(range),selection:Selection::Clear,sort:None}})).unwrap();
    s.mutate_if(false,|s|s.owner_cell_patch("Grid",Patch::Enable{expected:version,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None})).unwrap();
    let anchor=Anchor{cell:Cell{row:"row.500".into(),column:"one".into()},index:500,order_epoch:1};
    s.mutate(false,|s|s.window_stage_install("Grid",order,range,Some(anchor))).unwrap();
}
pub(in crate::host) fn setup()->State{let mut s=State::default();s.mutate(false,|s|s.try_replace_tree(tree())).unwrap();source(&mut s);s}
pub(in crate::host) fn scope(s:&mut State,attachment:u64,epoch:u64)->Drawn{
    let b=Binding{session:1,attachment,thread:std::thread::current().id()};
    s.mutate_if(false,|s|s.cell_scope_update(NativeCellScope{session:b.session,attachment:b.attachment,geometry_epoch:epoch,focus_epoch:1,thread:b.thread,interactive:false}).map(|c|((),c))).unwrap();
    Drawn{binding:b,activation:1,viewport_epoch:epoch,input_epoch:epoch,focus_epoch:1,frame:epoch,viewport:[0.,0.,180.,128.],body_clip:[0.,28.,180.,100.],offset:[150.,10000.],max:[300.,19900.],visible:true,focused:false}
}
pub(in crate::host) fn offer(s:&mut State,d:Drawn)->WindowReceipt{s.window_observe("Grid",s.stamp,d,Instant::now()).unwrap().unwrap()}
pub(in crate::host) fn claim(s:&mut State,r:&WindowReceipt)->u64{s.window_claim("Grid",r,r.request.binding().thread,Instant::now()).unwrap()}
#[test]
fn exact_window_cache_publish_is_one_atomic_book_spec_and_lane_turn(){
    let mut s=setup();let d=scope(&mut s,1,1);let r=offer(&mut s,d);
    let mut alien=r.clone();alien.owner_scope^=1;
    assert_eq!(s.window_claim("Grid",&alien,d.binding.thread,Instant::now()),Err(STALE));
    let id=claim(&mut s,&r);
    assert_eq!(s.window_publish("Grid",id,&alien,d.binding.thread,rows(r.request.range),None),Err(STALE));
    assert_eq!(s.window_finish("Grid",id,&alien,d.binding.thread),Err(STALE));
    let (old,v,header)=s.window_exact("Grid").unwrap();assert_eq!(v.active,None);assert_eq!(header.anchor.as_ref().unwrap().index,500);
    assert!(r.request.range.contains(500));let old_stamp=s.stamp;
    assert_eq!(s.window_publish("Grid",id+1,&r,d.binding.thread,rows(r.request.range),None),Err(STALE));
    assert!(s.cell_windows.read_busy());assert!(Arc::ptr_eq(&old,&s.cell_spec("Grid").unwrap()));assert_eq!(s.stamp,old_stamp);
    let next=s.mutate(false,|s|s.window_publish("Grid",id,&r,d.binding.thread,rows(r.request.range),None)).unwrap();
    let (now,book,h)=s.window_exact("Grid").unwrap();assert_ne!(Arc::as_ptr(&now),Arc::as_ptr(&old));
    assert_eq!(next,h.version);assert_eq!(h.range,r.request.range);assert_eq!(book.active,h.anchor.as_ref().map(|a|a.cell.clone()));
    assert_eq!(book.stamp.data_epoch,v.stamp.data_epoch+1);assert_eq!(book.stamp.revision,v.stamp.revision+1);
    assert!(!book.presented&&!book.interactive&&!s.cell_windows.read_busy());
    assert_eq!(s.window_finish("Grid",id,&r,d.binding.thread),Err(STALE));
    assert_eq!(s.window_publish("Grid",id,&r,d.binding.thread,rows(r.request.range),None),Err(STALE));
}
#[test]
fn invalid_exact_payload_spends_result_without_any_publication_and_cleanup_once(){
    let mut s=setup();let d=scope(&mut s,1,1);let r=offer(&mut s,d);let id=claim(&mut s,&r);
    let (old,book,header)=s.window_exact("Grid").unwrap();let old_stamp=s.stamp;
    let mut bad=rows(r.request.range);bad[0].key.clear();
    assert_eq!(s.window_publish("Grid",id,&r,d.binding.thread,bad,None),Err(INVALID_SCHEMA));
    assert_eq!(s.window_publish("Grid",id,&r,d.binding.thread,rows(r.request.range),None),Err(STALE));
    let (now,v,h)=s.window_exact("Grid").unwrap();assert!(Arc::ptr_eq(&old,&now)&&Arc::ptr_eq(&header,&h));assert_eq!(v,book);assert_eq!(s.stamp,old_stamp);
    assert!(s.cell_windows.read_busy());assert_eq!(s.window_finish("Grid",id+1,&r,d.binding.thread),Err(STALE));
    assert_eq!(s.window_finish("Grid",id,&r,d.binding.thread),Ok(()));assert_eq!(s.window_finish("Grid",id,&r,d.binding.thread),Err(STALE));
    assert!(!s.cell_windows.read_busy());assert_eq!(s.window_observe("Grid",s.stamp,d,Instant::now()).unwrap(),None);
}
#[test]
fn same_name_new_tree_keeps_exact_old_read_debt_without_old_result_on_new_page(){
    let mut s=setup();let d=scope(&mut s,1,1);let old=offer(&mut s,d);let id=claim(&mut s,&old);
    s.mutate_if(false,|s|s.cell_scope_detach(1,1).map(|c|((),c))).unwrap();
    s.mutate(false,|s|s.try_replace_tree(tree())).unwrap();source(&mut s);
    let d2=scope(&mut s,2,2);let current=offer(&mut s,d2);let (before,v,h)=s.window_exact("Grid").unwrap();
    assert!(s.cell_windows.read_busy());assert_eq!(s.window_claim("Grid",&current,d2.binding.thread,Instant::now()),Err(BUSY));
    assert_eq!(s.window_publish("Grid",id,&old,d.binding.thread,rows(old.request.range),None),Err(STALE));
    assert_eq!(s.window_finish("Grid",id,&current,d2.binding.thread),Err(STALE));assert!(s.cell_windows.read_busy());
    assert_eq!(s.window_finish("Grid",id,&old,d.binding.thread),Ok(()));let (after,v2,h2)=s.window_exact("Grid").unwrap();
    assert!(Arc::ptr_eq(&before,&after)&&Arc::ptr_eq(&h,&h2));assert_eq!(v,v2);
    let fresh=claim(&mut s,&current);assert_ne!(fresh,id);assert_eq!(s.window_finish("Grid",id,&old,d.binding.thread),Err(STALE));
    assert_eq!(s.window_finish("Grid",fresh,&current,d2.binding.thread),Ok(()));
}


#[test]
fn current_window_offer_exact_decline_and_expiry_cannot_replay(){
    let mut s=setup();let d=scope(&mut s,1,1);let first=offer(&mut s,d);
    let mut alien=first.clone();alien.owner_scope^=1;
    assert_eq!(s.window_decline("Grid",&alien,d.binding.thread),Err(STALE));
    assert_eq!(s.window_decline("Grid",&first,d.binding.thread),Ok(()));
    assert_eq!(s.window_decline("Grid",&first,d.binding.thread),Err(STALE));
    assert_eq!(s.window_claim("Grid",&first,d.binding.thread,Instant::now()),Err(STALE));
    assert!(s.window_observe("Grid",s.stamp,d,Instant::now()).unwrap().is_none());
    let next=scope(&mut s,1,2);let t=Instant::now();let r=s.window_observe("Grid",s.stamp,next,t).unwrap().unwrap();
    assert!(s.window_observe("Grid",s.stamp,next,t+std::time::Duration::from_secs(3)).unwrap().is_none());
    assert_eq!(s.cell_windows.live.get("Grid").unwrap().lane.pending_serial(),None);
    assert_eq!(s.window_claim("Grid",&r,d.binding.thread,t+std::time::Duration::from_secs(3)),Err(STALE));
    assert!(!s.cell_windows.read_busy());
}
