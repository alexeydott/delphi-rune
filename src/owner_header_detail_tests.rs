// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::owner_header::detail::{Registry,Relation};
fn rel(row:&str,slot:&str,revision:u64)->Relation{Relation{occurrence:row.into(),slot:slot.into(),revision}}
fn parent()->Fixture{
    let mut f=Fixture::new(2);f.owner.all[0].0="i:1".into();f.owner.all[1].0="u:1".into();b1_enable(&mut f.owner.h);f.ready();f
}
fn registry(f:&mut Fixture)->Registry{let scope=f.scope.clone();let pair=f.actual();Registry::new(&mut f.h,scope,pair,vec![rel("i:1","rel",1),rel("u:1","rel",2)]).unwrap()}
fn detached_child(f:&Fixture,scope:&Scope)->Pair{
    // Neutral child content comes from a real separately prepared root pair;
    // only the detached render identity is retargeted. This is not an actual
    // nested raw Book/UiNode publication or native hit proof.
    let actual=f.actual();let mut spec=f.node.data_nav.as_ref().unwrap().0.clone();
    Arc::make_mut(&mut spec).owner_header=Some(Arc::new(HeaderRender::new(scope.clone(),actual,f.owner.h.clone())));
    Pair{header:f.owner.h.clone(),body:actual.body,spec}
}
#[test]
fn c1_relation_exact_occurrence_and_one_read_token(){
    let mut f=parent();let mut r=registry(&mut f);let old=f.actual();
    assert!(r.can_parent_change());assert_eq!(r.request(&f.h,"1","rel"),Err(UNSUPPORTED));
    let a=r.request(&f.h,"i:1","rel").unwrap();assert_eq!(a.instance().path[0].master_occurrence,"i:1");
    assert_eq!(a.instance().validate(),Err(UNSUPPORTED)); // old root-only wire still denies children
    assert!(!r.can_parent_change());assert_eq!(r.request(&f.h,"u:1","rel"),Err(BUSY));r.cancel(&a).unwrap();
    let b=r.request(&f.h,"u:1","rel").unwrap();assert_ne!(a,b);assert_eq!(b.instance().path[0].master_occurrence,"u:1");
    assert_eq!(r.cancel(&a),Err(STALE));r.cancel(&b).unwrap();assert!(r.can_parent_change());assert_eq!(f.actual(),old);
}
#[test]
fn c1_relation_rejects_unknown_duplicate_and_stale_parent_pair(){
    let mut f=parent();let p=f.actual();let scope=f.scope.clone();
    assert!(Registry::new(&mut f.h,scope.clone(),p,vec![rel("missing","rel",1)]).is_err());
    assert!(Registry::new(&mut f.h,scope.clone(),p,vec![rel("i:1","rel",1),rel("i:1","rel",2)]).is_err());
    assert!(Registry::new(&mut f.h,scope,p,vec![rel("i:1","rel",0)]).is_err());
    let mut r=registry(&mut f);let a=r.request(&f.h,"i:1","rel").unwrap();
    assert!(!r.can_parent_change());
    // A deliberately bypassed parent mutation cannot admit a late load.
    // The eventual host must call the pure gate BEFORE starting any effect.
    let action=Action::SetSort{sort:vec![SortTerm{key:"u:1".into(),descending:true}]};
    let receipt=f.begin(action.clone());f.owner.apply(&action);f.h.mark_effect(&receipt,Effect::Committed).unwrap();
    f.publish(&receipt).unwrap();f.complete(&receipt);
    let c=Fixture::new(1);let body=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);
    assert_eq!(r.mount(&mut f.h,&a,body,c.lease),Err(STALE));r.cancel(&a).unwrap();
    assert_eq!(r.request(&f.h,"i:1","rel"),Err(STALE));
    // First Finish records terminal; exact second Finish acknowledges it.
    // Rebind must not silently consume parent receipt debt.
    assert_eq!(r.rebind_parent(&f.h,f.actual(),vec![rel("i:1","rel",3)]),Err(BUSY));
    f.h.finish(&receipt,Effect::Committed,ViewResult::Published).unwrap();
    r.rebind_parent(&f.h,f.actual(),vec![rel("i:1","rel",3)]).unwrap();
    let b=r.request(&f.h,"i:1","rel").unwrap();assert_ne!(a,b);assert_eq!(r.cancel(&a),Err(STALE));r.cancel(&b).unwrap();
}
#[test]
fn c1_detached_child_pair_and_exact_retirement_independent(){
    let mut f=parent();let p=f.actual();let mut r=registry(&mut f);let t=r.request(&f.h,"i:1","rel").unwrap();
    let mut c=Fixture::new(0);b1_enable(&mut c.owner.h);
    b1_set(&mut c.owner.h,b1_criterion("i:1","child-only"));c.owner.h.sort=vec![SortTerm{key:"u:1".into(),descending:true}];
    let before=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);c.ready();
    let mut wrong_lease=c.lease;wrong_lease.attachment+=1;assert_eq!(r.mount(&mut f.h,&t,before,wrong_lease),Err(STALE));
    let mut stale_scope=c.lease;stale_scope.scope_epoch+=1;assert_eq!(r.mount(&mut f.h,&t,before,stale_scope),Err(STALE));
    let scope=r.mount(&mut f.h,&t,before,c.lease).unwrap();assert_eq!(scope.instance,t.instance().clone());
    assert_eq!(r.mount(&mut f.h,&t,before,c.lease),Err(STALE));
    let pair=detached_child(&c,&scope);let stamp=pair.stamp();
    assert!(r.install(&f.h,&t,&f.scope,pair.clone()).is_err());
    let id=r.install(&f.h,&t,&scope,pair).unwrap();assert!(!r.can_parent_change());
    assert_eq!(r.collapse(&t,&scope,stamp),Err(BUSY)); // pending actual adoption, no fake close
    r.adopt(&f.h,&t,&id).unwrap();assert_eq!(r.child_pair(&scope).unwrap().header.source_total,0);
    let child=r.child_pair(&scope).unwrap();assert_eq!(child.spec.columns.len(),2);
    assert!(child.header.columns[0].filter_active&&child.header.sort[0].descending);assert!(f.owner.h.sort.is_empty()&&!f.owner.h.columns[0].filter_active);
    assert_eq!(f.actual(),p);assert!(r.child_pair(&f.scope).is_err());
    // Equal numeric stamps in different instances confer no cross-scope authority.
    assert_eq!(r.collapse(&t,&f.scope,stamp),Err(STALE));
    let mut wrong=stamp;wrong.body.version.revision+=1;assert_eq!(r.collapse(&t,&scope,wrong),Err(STALE));
    r.collapse(&t,&scope,stamp).unwrap();assert!(r.can_parent_change());assert!(r.child_pair(&scope).is_err());
    assert_eq!(f.actual(),p);
    let next=r.request(&f.h,"i:1","rel").unwrap();assert_ne!(t,next);
    assert_eq!(r.mount(&mut f.h,&next,before,c.lease),Err(STALE)); // same old incarnation forbidden
    r.cancel(&next).unwrap();
}
#[test]
fn c1_provisional_mount_abort_and_late_load_fail_closed(){
    let mut f=parent();let mut r=registry(&mut f);let a=r.request(&f.h,"i:1","rel").unwrap();r.cancel(&a).unwrap();
    let b=r.request(&f.h,"i:1","rel").unwrap();let c=Fixture::new(1);let body=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);
    assert_eq!(r.mount(&mut f.h,&a,body,c.lease),Err(STALE));let s=r.mount(&mut f.h,&b,body,c.lease).unwrap();
    assert!(!r.can_parent_change());assert_eq!(r.abort_mount(&a,&s),Err(STALE));r.abort_mount(&b,&s).unwrap();assert!(r.can_parent_change());
    assert_eq!(r.mount(&mut f.h,&b,body,c.lease),Err(STALE));
}

#[test]
fn c1_child_executing_and_terminal_ack_debt_block_parent(){
    let mut f=parent();let old=f.actual();let mut registry=registry(&mut f);let t=registry.request(&f.h,"i:1","rel").unwrap();
    let mut c=Fixture::new(1);b1_enable(&mut c.owner.h);let before=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);c.ready();
    let scope=registry.mount(&mut f.h,&t,before,c.lease).unwrap();let pair=detached_child(&c,&scope);let actual=pair.stamp();
    let id=registry.install(&f.h,&t,&scope,pair).unwrap();registry.adopt(&f.h,&t,&id).unwrap();
    // Existing Book's neutral synthetic Drawn witness only; no actual input,
    // callback, native renderer, or receipt wire activation is implied.
    let w=Drawn{lease:c.lease,frame:1,pair:actual};let now=Instant::now();
    let sort=Action::SetSort{sort:vec![SortTerm{key:"u:1".into(),descending:true}]};
    sort.validate(&c.owner.h).unwrap();
    let facet_criterion:FilterCriterion=serde_json::from_value(json!({"column":"i:1","operator":"facet_set","values":[],"selection":{
        "mode":"match_none","grouping_id":"s:Z3JvdXA","rules":[]}})).unwrap();
    let facet_action=Action::ApplyFilter{column:"i:1".into(),criterion:facet_criterion};
    // A structurally valid foreign root facet witness is never child authority.
    let foreign_witness:crate::owner_header::facet::FacetWitness=serde_json::from_value(json!({
        "publication":{"token":{"scope":f.scope.clone(),"pair":old,"column":"i:1","grouping_id":"s:Z3JvdXA",
            "catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"nonce":1},"serial":2},
        "draft_revision":1,"intent":"clear","touched_keys":[]})).unwrap();
    assert!(foreign_witness.valid());
    let receipt={let child=registry.child_book_for_test(&scope).unwrap();child.drawn(&scope,w).unwrap();
        let mut wrong=scope.clone();wrong.instance.path[0].relation="other".into();
        assert_eq!(child.offer(&wrong,w,b1_apply("i:1","new"),now),Err(STALE));
        assert_eq!(child.offer_pointer(&scope,w,sort.clone(),now),Err(INVALID_SCHEMA));
        assert_eq!(child.offer_facet(&scope,w,sort,foreign_witness,now),Err(INVALID_SCHEMA));
        assert_eq!(child.offer(&scope,w,facet_action,now),Err(UNSUPPORTED));
        let receipt=child.offer(&scope,w,b1_apply("i:1","new"),now).unwrap();
        assert_eq!(receipt.scope,scope);assert_eq!(receipt.expected,actual);assert!(receipt.facet_witness.is_none());
        // Internal child transaction exists, but its shape remains rejected by
        // the public root receipt validator AND actual tagged request parser.
        assert!(!receipt.valid());
        let tagged=serde_json::to_vec(&json!({"op":"claim","receipt":receipt.clone()})).unwrap();
        assert!(matches!(wire::parse(&tagged),Err(INVALID_SCHEMA)));
        child.claim(&receipt,c.lease.thread,now).unwrap();child.begin(&receipt,c.lease.thread,now,false).unwrap();receipt};
    assert_eq!(registry.collapse(&t,&scope,actual),Err(BUSY));assert!(!registry.can_parent_change());
    {let child=registry.child_book_for_test(&scope).unwrap();child.mark_effect(&receipt,Effect::Rejected).unwrap();child.retire_transaction(&receipt).unwrap();}
    assert_eq!(registry.collapse(&t,&scope,actual),Err(BUSY));assert!(!registry.can_parent_change());
    {let child=registry.child_book_for_test(&scope).unwrap();child.finish(&receipt,Effect::Rejected,ViewResult::Retired).unwrap();}
    registry.collapse(&t,&scope,actual).unwrap();assert!(registry.can_parent_change());assert_eq!(f.actual(),old);
}

#[test]
fn c1_registry_recreation_never_reuses_token_or_child_scope(){
    let mut f=parent();let p=f.actual();let parent_scope=f.scope.clone();let mut first=registry(&mut f);
    let stale=first.request(&f.h,"i:1","rel").unwrap();
    // A second registry cannot replace a pending or potentially indebted one.
    assert!(matches!(Registry::new(&mut f.h,parent_scope.clone(),p,vec![rel("i:1","rel",1)]),Err(BUSY)));
    assert_eq!(first.release(&mut f.h),Err(BUSY));first.cancel(&stale).unwrap();first.release(&mut f.h).unwrap();
    let mut second=registry(&mut f);let live=second.request(&f.h,"i:1","rel").unwrap();assert_ne!(stale,live);
    assert_eq!(first.request(&f.h,"i:1","rel"),Err(STALE));
    let c=Fixture::new(1);let before=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);
    assert_eq!(second.mount(&mut f.h,&stale,before,c.lease),Err(STALE));
    let old_scope=second.mount(&mut f.h,&live,before,c.lease).unwrap();
    assert_eq!(second.release(&mut f.h),Err(BUSY));second.abort_mount(&live,&old_scope).unwrap();second.release(&mut f.h).unwrap();
    let mut third=registry(&mut f);let newest=third.request(&f.h,"i:1","rel").unwrap();
    assert_ne!(live,newest);assert_eq!(third.mount(&mut f.h,&newest,before,c.lease),Err(STALE));
    let mut fresh=before;fresh.source_epoch+=1;let scope=third.mount(&mut f.h,&newest,fresh,c.lease).unwrap();
    assert_eq!(scope.instance,old_scope.instance);assert!(scope.lease>old_scope.lease&&scope.owner_incarnation>old_scope.owner_incarnation);
    assert_eq!(third.abort_mount(&newest,&old_scope),Err(STALE));third.abort_mount(&newest,&scope).unwrap();third.release(&mut f.h).unwrap();
    assert_eq!(f.actual(),p);
}

/// Actual existing worker-backed root + adopted detail Book pair, with only
/// detached child scope retargeting (the raw child transport remains held).
pub(crate) struct RasterFixture{
    pub(crate) parent:UiNode,pub(crate) view:crate::owner_header::detail::DetailView,
    root:Fixture,registry:Registry,token:crate::owner_header::detail::LoadToken,scope:Scope,stamp:PairStamp,publication:PublicationId,
}
impl RasterFixture{
    pub(crate) fn catalogue(&self)->crate::owner_header::detail::DetailCatalogue{self.registry.catalogue(Some(&self.publication),false)}
    pub(crate) fn collapse(&mut self){let old=self.root.actual();self.registry.collapse(&self.token,&self.scope,self.stamp).unwrap();
        assert!(self.registry.can_parent_change());assert_eq!(self.root.actual(),old);}
}
pub(crate) fn raster_fixture(child_rows:usize,child_visible:bool)->RasterFixture{raster_fixture_width(child_rows,child_visible,210.)}
/// Exact detached raster fixture with actual master horizontal scroll at all
/// supported widths, independent of the later nested child scroll position.
pub(crate) fn raster_fixture_wide(child_rows:usize,child_visible:bool)->RasterFixture{raster_fixture_width(child_rows,child_visible,500.)}
fn raster_fixture_width(child_rows:usize,child_visible:bool,master_width:f32)->RasterFixture{
    let mut f=Fixture::new(24);f.owner.all[0].0="i:1".into();f.owner.all[1].0="u:1".into();
    for (i,row) in f.owner.all.iter_mut().enumerate(){row.1[0]=format!("Master row {}",i+1);}
    f.owner.h.columns[0].caption="Master name".into();f.owner.h.columns[1].caption="Master status".into();
    f.owner.h.columns[0].width_dip=master_width;f.owner.h.columns[1].width_dip=master_width;b1_enable(&mut f.owner.h);f.ready();
    let mut registry=registry(&mut f);let token=registry.request(&f.h,"i:1","rel").unwrap();
    let mut c=Fixture::new(child_rows);for (i,row) in c.owner.all.iter_mut().enumerate(){row.1[0]=format!("Detail row {}",i+1);}
    c.owner.h.columns[0].caption="Detail name".into();c.owner.h.columns[1].caption="Detail status".into();
    c.owner.h.columns[0].width_dip=260.;c.owner.h.columns[1].width_dip=260.;b1_enable(&mut c.owner.h);
    b1_set(&mut c.owner.h,b1_criterion("i:1","Child filter"));c.owner.h.owner_summary="Child filter".into();
    if !child_visible{for col in &mut c.owner.h.columns{col.visible=false;}c.owner.h.visible_order.clear();}
    let before=BodyStamp::from(c.cells.view("Grid").unwrap().stamp);c.ready();
    let scope=registry.mount(&mut f.h,&token,before,c.lease).unwrap();let pair=detached_child(&c,&scope);let stamp=pair.stamp();
    let mut node=c.node.clone();node.name="NeutralDetailInternal".into();node.data_nav=Some(crate::data_nav::Nav(pair.spec.clone()));
    let id=registry.install(&f.h,&token,&scope,pair).unwrap();assert!(registry.render_view(&f.h,&scope,&node).is_err());
    registry.adopt(&f.h,&token,&id).unwrap();
    let mut hidden=node.clone();hidden.visible=false;assert!(registry.render_view(&f.h,&scope,&hidden).is_err());
    let view=registry.render_view(&f.h,&scope,&node).unwrap();
    let parent=f.node.clone();RasterFixture{parent,view,root:f,registry,token,scope,stamp,publication:id}
}
