// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! D1 Book-only tests. Use real detached raw Page/Book + UiNode preparation
//! for initial pairs, test-only native witness. No OS input, owner callback,
//! live worker or claimed business/three-target runtime acceptance here.
use super::*;
use super::super::body::{self,BodyProfileKind,BodyProjection,BodySelection,SelectionMode,BodyCommand,BodyBinding,BodyCommandKind,SelectionEffect};
use crate::data_nav::{Column,owner::{self,Selection}};
use crate::owner_cell::{Book as Cells,Page};
use crate::model::UiNode;
use serde_json::json;
fn row(k:&str)->BodyTarget{BodyTarget::Row{row:k.into()}}
fn cell(k:&str)->BodyTarget{BodyTarget::Cell{row:k.into(),column:"i:1".into()}}
fn select(k:&str)->BodyAction{BodyAction::Select{target:row(k)}}
fn open()->BodyAction{BodyAction::Invoke{command:"open".into(),target:cell("row:1"),gesture:BodyGesture::Double,anchor:BodyAnchor::Cell,pressed_cell:None}}
fn header_action()->Action{Action::SetColumnVisible{column:"i:1".into(),visible:false}}
fn profile()->BodyProjection{BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:1,selection_mode:SelectionMode::Row,copy_source:None,
    selection:Some(BodySelection{target:row("row:1"),presented:true}),commands:vec![BodyCommand{key:"open".into(),kind:BodyCommandKind::Activate,gesture:BodyGesture::Double,selection_effect:SelectionEffect::Preserve}],
    bindings:vec![BodyBinding{command:"open".into(),target:cell("row:1"),anchor:BodyAnchor::Cell}]}}
fn header()->Header{Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},columns:vec![HeaderColumn{key:"i:1".into(),caption:"Column".into(),visible:true,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:128.,resize:None,inline_filter:None}],
    visible_order:vec!["i:1".into()],sort:vec![],presets:vec![],source_total:2,allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:None}}
fn columns()->Vec<Column>{vec![Column{key:"i:1".into(),label:"Column".into(),width:128.,editable:false}]}
fn rows()->Vec<Row>{vec![Row{key:"row:1".into(),cells:vec!["A".into()]},Row{key:"row:2".into(),cells:vec!["B".into()]}]}
struct Fixture{book:Book,cells:Cells,node:UiNode,scope:Scope,lease:NativeLease,frame:u64}
fn prepared_pair(node:&mut UiNode,scope:&Scope,header:Header,body:BodyStamp,view:crate::owner_cell::View,p:Option<BodyProjection>)->Pair{
    let spec=Arc::make_mut(&mut node.data_nav.as_mut().unwrap().0);spec.owner_cell=Some(Arc::new(view));spec.owner_cell_window=None;
    let mut render=HeaderRender::new(scope.clone(),PairStamp{header:header.stamp,body},header.clone());render.body_action_profile=p.map(Arc::new);spec.owner_header=Some(Arc::new(render));
    Pair{header,body,spec:node.data_nav.as_ref().unwrap().0.clone()}
}
impl Fixture{
    fn new(p:Option<BodyProjection>)->Self{
        let lease=NativeLease{session:1,attachment:2,scope_epoch:3,geometry_epoch:4,focus_epoch:5,thread:std::thread::current().id(),interactive:true};
        let mut root:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":300,"h":180,"children":[{"kind":"table","name":"Grid","w":280,"h":150,"data_nav":{"empty_view":true}}]}"#).unwrap();
        root.prepare(&mut Default::default()).unwrap();let mut node=root.find("Grid",false).unwrap().clone();
        let initial=owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}.install(&mut node,1).unwrap();
        let page=Page::new(rows().iter().map(|r|r.key.as_str()),columns().iter().map(|c|c.key.as_str())).unwrap();let mut cells=Cells::default();
        let v=cells.install_with_lease("Grid",Version{generation:initial.generation,revision:initial.revision+1},7,page,Capabilities::default(),None,Some(lease)).unwrap();
        {let spec=Arc::make_mut(&mut node.data_nav.as_mut().unwrap().0);spec.owner_version=Some(v.stamp.version());spec.owner_cell=Some(Arc::new(v.clone()));}
        let mut book=Book::default();let scope=book.attach(Instance{root:"Grid".into(),path:vec![]},BodyStamp::from(v.stamp),lease,1,false).unwrap();
        let expected=BodyStamp::from(v.stamp);let next=owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}.replace(&mut node,expected.version).unwrap();
        let page=Page::new(rows().iter().map(|r|r.key.as_str()),columns().iter().map(|c|c.key.as_str())).unwrap();let raw=cells.prepare_header_page("Grid",v.stamp,page).unwrap();assert_eq!(raw.view().stamp.version(),next);
        let actual=BodyStamp::from(raw.view().stamp);let pair=prepared_pair(&mut node,&scope,header(),actual,raw.view().clone(),p);
        let prep=book.prepare_install(&scope,expected,pair).unwrap();let id=prep.detail_publication_identity().unwrap();raw.commit();prep.commit();book.adopt_at(&id).unwrap();
        let mut f=Self{book,cells,node,scope,lease,frame:0};f.draw();f
    }
    fn actual(&self)->PairStamp{self.pair().stamp()}
    fn pair(&self)->Pair{self.book.entry(&self.scope).unwrap().pair.as_ref().unwrap().clone()}
    fn draw(&mut self)->Drawn{self.frame+=1;let w=Drawn{lease:self.lease,frame:self.frame,pair:self.actual()};self.book.drawn(&self.scope,w).unwrap();w}
    fn offer(&mut self,a:BodyAction)->BodyReceipt{let w=self.draw();self.book.offer_body(&self.scope,w,a,Instant::now()).unwrap()}
    fn begin(&mut self,a:BodyAction)->BodyReceipt{let r=self.offer(a);let now=Instant::now();self.book.note_body_delivery(&r,Instant::now()).unwrap();self.book.claim_body(&r,self.lease.thread,now).unwrap();assert_eq!(self.book.begin_body(&r,self.lease.thread,now,true),Err(BUSY));self.book.begin_body(&r,self.lease.thread,now,false).unwrap();assert_eq!(self.book.begin_body(&r,self.lease.thread,now,false),Err(STALE));r}
    fn ack(&mut self,r:&BodyReceipt)->BodyTransaction{let t=self.book.body_transaction(r).unwrap().clone();self.book.ack_body(&t).unwrap();t}
    fn read(&self)->serde_json::Value{serde_json::to_value(self.book.read(&self.scope.instance).unwrap()).unwrap()}
    // Detached candidate from actual raw Book and Spec; do NOT commit raw in
    // these Book-only tests, no claim of live raw/root/UiNode three-way swap.
    fn successor(&mut self,p:BodyProjection)->Pair{
        let old=self.pair();let v=self.cells.view("Grid").unwrap();let mut node=self.node.clone();let next=owner::Snapshot{columns:columns(),rows:rows(),selection:Selection::Clear,sort:None}.replace(&mut node,old.body.version).unwrap();
        let page=Page::new(rows().iter().map(|r|r.key.as_str()),columns().iter().map(|c|c.key.as_str())).unwrap();let raw=self.cells.prepare_header_page("Grid",v.stamp,page).unwrap();assert_eq!(raw.view().stamp.version(),next);
        prepared_pair(&mut node,&self.scope,old.header,BodyStamp::from(raw.view().stamp),raw.view().clone(),Some(p))
    }
}
#[test]fn d1_absent_default_old_header_wire_and_no_body_authority(){
    let mut f=Fixture::new(None);let initial=f.read();assert!(initial.get("body_action_profile").is_none());assert_eq!(initial["transaction"],json!(null));let w=f.draw();assert_eq!(f.book.offer_body(&f.scope,w,open(),Instant::now()),Err(UNSUPPORTED));
    let h=f.book.offer(&f.scope,w,header_action(),Instant::now()).unwrap();assert_eq!(f.read()["transaction"]["receipt"],serde_json::to_value(&h).unwrap());assert!(f.read().get("body_action_profile").is_none());
    assert!(serde_json::from_value::<Receipt>(serde_json::to_value(BodyReceipt{serial:1,scope:f.scope.clone(),expected:f.actual(),action:open()}).unwrap()).is_err());
}
#[test]fn d1_one_receipt_slot_current_effect_exact_mark_readback_and_ack(){
    let mut f=Fixture::new(Some(profile()));let old=f.pair();let r=f.begin(open());assert!(f.book.held());assert_eq!(f.read()["transaction"]["receipt"],serde_json::to_value(&r).unwrap());
    let w=Drawn{lease:f.lease,frame:f.frame,pair:f.actual()};assert_eq!(f.book.offer(&f.scope,w,header_action(),Instant::now()),Err(STALE));
    assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));
    f.book.mark_body_effect(&r,Effect::Committed).unwrap();assert_eq!(f.book.mark_body_effect(&r,Effect::Rejected),Err(STALE));
    let mut wrong=old.clone();Arc::make_mut(&mut wrong.spec).rows[0].cells[0]="wrong".into();assert_eq!(f.book.complete_body_current(&r,&wrong,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));
    let done=f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1).unwrap();assert!(done.valid_shape());assert_eq!(f.actual(),r.expected);assert!(f.book.held());assert!(!f.book.can_close());
    assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));let mut t=f.book.body_transaction(&r).unwrap().clone();t.view=Some(BodyViewResult::Current);assert_eq!(f.book.ack_body(&t),Err(STALE));
    let ack=f.ack(&r);f.book.ack_body(&ack).unwrap();assert!(!f.book.held());assert_eq!(f.read()["presented"],false);f.draw();assert_eq!(f.read()["enabled"],true);
}
#[test]fn d1_selection_commit_requires_actual_successor_policy_and_terminal_ack(){
    let mut f=Fixture::new(Some(profile()));let old=f.pair();let r=f.begin(select("row:2"));f.book.mark_body_effect(&r,Effect::Committed).unwrap();assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));
    let mut p=profile();p.selection=Some(BodySelection{target:row("row:2"),presented:true});p.selection_epoch=2;let candidate=f.successor(p.clone());let actual=candidate.stamp();
    let mut wrong=candidate.clone();Arc::make_mut(&mut wrong.spec).rows[0].cells[0]="wrong".into();assert!(matches!(f.book.prepare_body_pair(&r,wrong,Some(f.lease),1),Err(STALE)));
    let mut policy=p.clone();policy.policy_epoch=2;policy.commands.clear();policy.bindings.clear();let wrong=f.successor(policy);assert!(matches!(f.book.prepare_body_pair(&r,wrong,Some(f.lease),1),Err(STALE)));
    f.book.prepare_body_pair(&r,candidate,Some(f.lease),1).unwrap().commit();assert_eq!(f.actual(),actual);assert!(actual.body.successor(r.expected.body));assert_eq!(f.read()["body_action_profile"]["selection"]["target"]["row"],"row:2");
    assert_eq!(f.book.finish_body_published(&r,Some(f.lease),1),Err(STALE));let mut foreign=f.lease;foreign.attachment+=1;assert_eq!(f.book.adopt_body(&r,actual,Some(foreign),1),Err(STALE));f.book.adopt_body(&r,actual,Some(f.lease),1).unwrap();f.book.finish_body_published(&r,Some(f.lease),1).unwrap();assert!(f.book.held());f.ack(&r);assert!(!f.book.held());
    let raw=f.cells.view("Grid").unwrap();assert_eq!(raw.capabilities,Capabilities::default());assert!(raw.active.is_none()); // no stock selection authority
}
#[test]fn d1_modal_focus_loss_keeps_executing_mark_but_wrong_attachment_denies(){
    let mut f=Fixture::new(Some(profile()));let old=f.pair();let r=f.begin(open());f.book.invalidate_native(&f.scope).unwrap();assert_eq!(f.book.body_transaction(&r).unwrap().phase,Phase::Executing);f.book.mark_body_effect(&r,Effect::Committed).unwrap();
    let mut stale=f.lease;stale.attachment+=1;assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(stale),1),Err(STALE));assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),2),Err(STALE));
    let mut modal=f.lease;modal.interactive=false;modal.focus_epoch+=1;f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(modal),1).unwrap();f.ack(&r);
}
#[test]fn d1_pre_effect_native_retire_expiry_and_exact_cancelled_ack(){
    let mut f=Fixture::new(Some(profile()));let r=f.offer(open());let n=Instant::now();assert_eq!(f.book.claim_body(&r,f.lease.thread,n),Err(STALE));f.book.note_body_delivery(&r,Instant::now()).unwrap();assert_eq!(f.book.note_body_delivery(&r,Instant::now()),Err(STALE));f.book.claim_body(&r,f.lease.thread,n).unwrap();assert!(f.book.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));assert_eq!(f.book.begin_body(&r,f.lease.thread,n,false),Err(STALE));assert_eq!(f.book.body_transaction(&r).unwrap().effect,Some(Effect::Rejected));f.ack(&r);assert!(!f.book.held());
    let w=f.draw();let now=Instant::now();let q=f.book.offer_body(&f.scope,w,open(),now).unwrap();assert!(f.book.expire_offer(&f.scope,now+OFFER_AGE+Duration::from_millis(1)).unwrap());let t=f.book.body_transaction(&q).unwrap().clone();assert_eq!(t.view,Some(BodyViewResult::Current));assert_eq!(f.book.ack_body(&t),Err(STALE));f.book.reject_body_undelivered(&q).unwrap();
}
#[test]fn d1_ack_tombstone_survives_unclaimed_undelivered_and_later_header_offer(){
    let mut f=Fixture::new(Some(profile()));let old=f.pair();let r=f.begin(open());f.book.mark_body_effect(&r,Effect::Committed).unwrap();f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1).unwrap();let ack=f.ack(&r);
    let q=f.offer(open());f.book.reject_body_undelivered(&q).unwrap();f.book.ack_body(&ack).unwrap();assert_eq!(f.book.body_transaction(&r),Some(&ack));
    let w=f.draw();let n=Instant::now();let h=f.book.offer(&f.scope,w,header_action(),n).unwrap();f.book.ack_body(&ack).unwrap();f.book.claim(&h,f.lease.thread,n).unwrap();assert_eq!(f.book.ack_body(&ack),Err(STALE));
}
#[test]fn d1_uncertain_execution_retirement_never_ack_or_close_as_known(){
    let mut f=Fixture::new(Some(profile()));let r=f.begin(open());f.book.retire_body(&r).unwrap();let t=f.book.body_transaction(&r).unwrap().clone();assert_eq!(t.effect,Some(Effect::Indeterminate));assert_eq!(f.book.ack_body(&t),Err(STALE));assert!(!f.book.can_close());assert_eq!(f.read()["source_uncertain"],true);
}

#[test]fn d1_detail_registry_and_header_unacknowledged_block_new_body_claim(){
    let mut f=Fixture::new(Some(profile()));let pair=f.actual();let relations=vec![detail::Relation{occurrence:"row:1".into(),slot:"related".into(),revision:1}];
    let registry=detail::Registry::new(&mut f.book,f.scope.clone(),pair,relations.clone()).unwrap();let w=f.draw();assert_eq!(f.book.offer_body(&f.scope,w,open(),Instant::now()),Err(BUSY));registry.release(&mut f.book).unwrap();
    let w=f.draw();let at=Instant::now();let h=f.book.offer(&f.scope,w,header_action(),at).unwrap();f.book.decline(&h).unwrap();assert_eq!(f.book.offer_body(&f.scope,w,open(),at),Err(BUSY));f.book.finish(&h,Effect::Rejected,ViewResult::Current).unwrap();
    let b=f.offer(open());assert!(matches!(detail::Registry::new(&mut f.book,f.scope.clone(),pair,relations),Err(BUSY)));f.book.reject_body_undelivered(&b).unwrap();
    f.book.finish(&h,Effect::Rejected,ViewResult::Current).unwrap(); // last delivered header ACK not overwritten by undelivered body
}

#[test]fn d1_delivered_or_claimed_cancel_never_auto_ack_as_undelivered(){
    let mut f=Fixture::new(Some(profile()));let r=f.offer(open());f.book.note_body_delivery(&r,Instant::now()).unwrap();f.book.decline_body(&r).unwrap();
    assert_eq!(f.book.reject_body_undelivered(&r),Err(STALE));assert!(f.book.held());let ack=f.ack(&r);assert!(!f.book.held());
    let q=f.offer(open());f.book.note_body_delivery(&q,Instant::now()).unwrap();f.book.claim_body(&q,f.lease.thread,Instant::now()).unwrap();assert!(f.book.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
    let t=f.book.body_transaction(&q).unwrap().clone();assert_eq!(t.view,Some(BodyViewResult::Current));assert_eq!(f.book.reject_body_undelivered(&q),Err(STALE));assert!(f.book.held());assert_eq!(f.book.ack_body(&ack),Err(STALE));f.book.ack_body(&t).unwrap();assert!(!f.book.held());
    let z=f.offer(open());f.book.invalidate_native(&f.scope).unwrap();let terminal=f.book.body_transaction(&z).unwrap().clone();assert_eq!(f.book.ack_body(&terminal),Err(STALE));f.book.reject_body_undelivered(&z).unwrap();assert!(!f.book.held()); // genuinely never delivered only
}
#[test]fn d1_sticky_post_effect_cleanup_blocks_late_publication_completion_and_replay(){
    let mut f=Fixture::new(Some(profile()));let old=f.pair();let r=f.begin(open());f.book.mark_body_effect(&r,Effect::Committed).unwrap();
    let mut bad=old.clone();Arc::make_mut(&mut bad.spec).rows[0].cells[0]="bad".into();assert_eq!(f.book.complete_body_current(&r,&bad,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));
    f.book.hold_body_cleanup(&r).unwrap();f.book.hold_body_cleanup(&r).unwrap();let t=f.book.body_transaction(&r).unwrap().clone();assert_eq!(t.phase,Phase::CleanupPending);assert_eq!(t.effect,Some(Effect::Committed));assert_eq!(f.book.ack_body(&t),Err(STALE));assert!(f.book.held());
    assert_eq!(f.book.mark_body_effect(&r,Effect::Rejected),Err(STALE));assert_eq!(f.book.begin_body(&r,f.lease.thread,Instant::now(),false),Err(STALE));assert_eq!(f.book.complete_body_current(&r,&old,body::BodyCurrentEffect::Committed,Some(f.lease),1),Err(STALE));
    let mut next=profile();next.selection_epoch=2;next.selection=Some(BodySelection{target:row("row:2"),presented:true});let candidate=f.successor(next);assert!(matches!(f.book.prepare_body_pair(&r,candidate,Some(f.lease),1),Err(STALE)));
    f.book.retire_body(&r).unwrap();let terminal=f.ack(&r);assert_eq!(terminal.view,Some(BodyViewResult::Retired));assert_eq!(terminal.effect,Some(Effect::Committed));assert!(f.book.can_close());
    let mut u=Fixture::new(Some(profile()));let q=u.begin(open());u.book.hold_body_cleanup(&q).unwrap();assert_eq!(u.book.body_transaction(&q).unwrap().effect,Some(Effect::Indeterminate));assert_eq!(u.book.mark_body_effect(&q,Effect::Committed),Err(STALE));u.book.retire_body(&q).unwrap();let unknown=u.book.body_transaction(&q).unwrap().clone();assert_eq!(u.book.ack_body(&unknown),Err(STALE));assert!(!u.book.can_close());
}
