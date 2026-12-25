// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn order()->Order{
    Order{stamp:OrderStamp{source_epoch:1,order_epoch:1,content_revision:1,extent_epoch:1},total:1000,extents:extent::Extents::Uniform(20),capacity:24,
        columns:vec![Column{key:"one".into(),label:"One".into(),width:480.,editable:false}],sort:None}
}
fn rows(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![format!("value {i}")]}).collect()}
fn range(start:u64,count:u32)->Range{Range{start,count}}
fn version()->PageVersion{PageVersion{version:Version{generation:1,revision:1},data_epoch:1}}
fn binding()->Binding{Binding{session:7,attachment:1,thread:std::thread::current().id()}}
fn draw(b:Binding,epoch:u64,frame:u64,y:f64)->Drawn{
    Drawn{binding:b,activation:1,viewport_epoch:epoch,input_epoch:epoch,focus_epoch:1,frame,viewport:[0.,0.,180.,128.],
        body_clip:[0.,28.,180.,100.],offset:[0.,y],max:[300.,19900.],visible:true,focused:true}
}
fn setup()->(WindowLane,Binding,PageVersion,Instant){
    let v=version();let b=binding();let page=range(0,12);let mut lane=WindowLane::new(order(),v,page,&rows(page),None,None).unwrap();lane.bind(b).unwrap();(lane,b,v,Instant::now())
}
#[test]fn strict_extent_keys_uniform_height_and_bounds(){
    let mut o=order();assert_eq!(o.extent(),Ok(20028.));assert_eq!(spacers(&o,range(500,12)),Ok((10000.,9760.)));
    o.total=(crate::model::MAX_GEOMETRY as u64-28)/20;assert!(o.extent().is_ok());
    o.total+=1;assert_eq!(o.extent(),Err(OUT_OF_RANGE));o.total=u64::MAX;assert_eq!(o.extent(),Err(OUT_OF_RANGE));
    o=order();o.extents=extent::Extents::Uniform(1);assert!(o.validate().is_err());o=order();o.columns[0].editable=true;assert_eq!(o.validate(),Err(INVALID_SCHEMA));
    o=order();o.columns.push(o.columns[0].clone());assert_eq!(o.validate(),Err(INVALID_SCHEMA));
    o=order();let mut r=rows(range(0,2));r[1].key=r[0].key.clone();assert_eq!(validate_rows(&o,range(0,2),&r,None),Err(INVALID_SCHEMA));
    assert!(range(u64::MAX,1).validate(&o).is_err());assert!(range(1000,1).validate(&o).is_err());
    let empty=Order{total:0,..o.clone()};assert_eq!(spacers(&empty,Range::default()),Ok((0.,0.)));
    assert_eq!(spacers(&o,Range::default()),Ok((0.,20000.)));
}
#[test]fn exact_body_clip_offset_and_bounded_overscan(){
    let o=order();let b=binding();
    assert_eq!(draw(b,1,1,0.).needed(&o),Ok(range(0,5)));
    assert_eq!(draw(b,1,1,9999.5).needed(&o),Ok(range(499,6)));
    assert_eq!(draw(b,1,1,19900.).needed(&o),Ok(range(995,5)));
    assert_eq!(requested(&o,range(500,5)),Ok(range(495,15)));
    assert_eq!(requested(&o,range(995,5)),Ok(range(990,10)));
    let mut d=draw(b,1,1,10000.);d.body_clip=[0.,48.,180.,40.];assert_eq!(d.needed(&o),Ok(range(501,2)));
    d.max[1]-=1.;assert_eq!(d.needed(&o),Err(STALE));
    let mut d=draw(b,1,1,10000.);d.body_clip[1]=-1.;assert_eq!(d.needed(&o),Err(STALE));
    let mut o=o;o.capacity=2;assert_eq!(draw(b,1,1,10000.).needed(&o),Err(OUT_OF_RANGE));
}
#[test]fn off_window_source_anchor_never_invents_visible_selection(){
    let mut o=order();let a=Anchor{cell:Cell{row:"row.500".into(),column:"one".into()},index:500,order_epoch:1};
    let page=range(0,12);let v=version();let mut lane=WindowLane::new(o.clone(),v,page,&rows(page),None,Some(a.clone())).unwrap();
    assert_eq!(lane.anchor(),Some(&a));assert_eq!(lane.rendered_active(),None);
    let mut r=rows(range(500,12));r[0].key="wrong".into();assert_eq!(validate_rows(&o,range(500,12),&r,Some(&a)),Err(STALE));
    let mut r=rows(page);r[0].key=a.cell.row.clone();assert_eq!(validate_rows(&o,page,&r,Some(&a)),Err(STALE));
    let b=binding();lane.bind(b).unwrap();let now=Instant::now();
    let d=draw(b,2,2,10000.);let req=lane.observe(v,d,now).unwrap().unwrap();
    let id=lane.claim(&req,b.thread,now,true).unwrap();let p=lane.prepare(id,&req,b.thread,&rows(page),None,rows(req.range),None).unwrap();
    let v2=p.next();assert_eq!(v2.data_epoch,2);assert_eq!(v2.version.revision,2);lane.commit(p).unwrap();
    assert_eq!(lane.rendered_active(),Some(a.cell.clone()));
    // Exact old Drawn is not authority merely because the active key loaded.
    assert_eq!(lane.observe(v2,d,now),Err(STALE));
    assert_eq!(lane.observe(v2,Drawn{frame:3,..d},now),Ok(None));
    o.stamp.content_revision+=1;let p=range(0,12);let v3=lane.replace_order(v2,o,p,&rows(req.range),None,&rows(p),None,None).unwrap();
    assert_eq!(v3.data_epoch,3);assert_eq!(lane.anchor(),None);
}
#[test]fn common_key_and_value_must_match_absolute_position_even_disjoint(){
    let old=range(0,12);let new=range(100,12);let prior=rows(old);let mut next=rows(new);
    assert_eq!(validate_overlap(old,&prior,new,&next),Ok(()));
    next[4].key=prior[4].key.clone();assert_eq!(validate_overlap(old,&prior,new,&next),Err(STALE));
    let new=range(8,12);let mut next=rows(new);assert_eq!(validate_overlap(old,&prior,new,&next),Ok(()));
    next[0].cells[0]="new value same revision".into();assert_eq!(validate_overlap(old,&prior,new,&next),Err(STALE));
    next=rows(new);next[0].key="other".into();assert_eq!(validate_overlap(old,&prior,new,&next),Err(STALE));
}
#[test]fn source_order_and_content_revisions_are_independent_explicit(){
    let (mut lane,_,v,_)=setup();let page=lane.range();let old=rows(page);let mut n=order();
    n.columns[0].label="Other".into();n.stamp.content_revision=2;
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&old,None,None),Err(STALE));
    n.stamp.order_epoch=2;n.stamp.extent_epoch=2;let new=lane.replace_order(v,n.clone(),page,&old,None,&old,None,None).unwrap();
    assert_eq!(lane.replace_order(new,n.clone(),page,&old,None,&old,None,None),Err(STALE));
    n.stamp.content_revision=3;n.stamp.source_epoch=2;
    assert_eq!(lane.replace_order(new,n.clone(),page,&old,None,&old,None,None),Err(STALE));
    n.stamp.order_epoch=3;n.stamp.extent_epoch=3;assert!(lane.replace_order(new,n,page,&old,None,&old,None,None).is_ok());
}
#[test]fn same_context_does_not_renew_deadline_or_repeat_declined_request(){
    let (mut lane,b,v,now)=setup();let d=draw(b,2,2,10000.);
    let r=lane.observe(v,d,now).unwrap().unwrap();
    assert_eq!(lane.observe(v,Drawn{frame:3,..d},now+Duration::from_secs(1)),Ok(None));
    assert_eq!(lane.claim(&r,b.thread,now+REQUEST_LIFETIME,true),Err(STALE));
    assert_eq!(lane.observe(v,Drawn{frame:4,..d},now+Duration::from_secs(4)),Ok(None));
    lane.refresh(b,v).unwrap();assert_eq!(lane.observe(v,Drawn{frame:4,..d},now),Err(STALE));
    let next=lane.observe(v,Drawn{frame:5,..d},now+Duration::from_secs(5)).unwrap().unwrap();assert!(next.serial>r.serial);
    let c=lane.claim(&next,b.thread,now+Duration::from_secs(5),true).unwrap();
    lane.finish_without_publish(c,&next,b.thread).unwrap();
    assert_eq!(lane.observe(v,Drawn{frame:6,..d},now+Duration::from_secs(6)),Ok(None));
}
#[test]fn newer_viewport_retirement_claim_tombstone_and_alien_nonconsume(){
    let (mut lane,b,v,now)=setup();let d=draw(b,2,2,10000.);
    let a=lane.observe(v,d,now).unwrap().unwrap();
    let foreign=std::thread::spawn(||std::thread::current().id()).join().unwrap();
    assert_eq!(lane.claim(&a,foreign,now,true),Err(WRONG_THREAD));
    let mut alien=a.clone();alien.serial+=999;assert_eq!(lane.claim(&alien,b.thread,now,true),Err(STALE));
    assert_eq!(lane.claim(&a,b.thread,now,false),Err(BUSY));
    let ca=lane.claim(&a,b.thread,now,true).unwrap();assert!(lane.read_executing());
    let next=lane.observe(v,draw(b,3,3,14000.),now).unwrap().unwrap();
    assert_eq!(lane.claim(&next,b.thread,now,true),Err(BUSY));
    assert_eq!(lane.prepare(ca,&a,b.thread,&rows(range(0,12)),None,rows(a.range),None).err(),Some(STALE));
    assert_eq!(lane.finish_without_publish(ca,&alien,b.thread),Err(STALE));assert!(lane.read_executing());
    lane.finish_without_publish(ca,&a,b.thread).unwrap();assert!(!lane.read_executing());
    let cb=lane.claim(&next,b.thread,now,true).unwrap();assert_ne!(ca,cb);
    lane.detach(b).unwrap();assert_eq!(lane.bind(b),Err(STALE));let b2=Binding{attachment:2,..b};lane.bind(b2).unwrap();
    assert_eq!(lane.prepare(cb,&next,b.thread,&rows(range(0,12)),None,rows(next.range),None).err(),Some(STALE));
    // Old detached exact terminal clears only its own executing debt, never newer pending.
    let fresh=lane.observe(v,draw(b2,1,1,5000.),now).unwrap().unwrap();
    lane.finish_without_publish(cb,&next,b.thread).unwrap();assert!(lane.claim(&fresh,b.thread,now,true).is_ok());
}
#[test]fn invalid_geometry_fences_attempted_epoch_and_no_aba(){
    let (mut lane,b,v,now)=setup();let d=draw(b,2,2,10000.);let r=lane.observe(v,d,now).unwrap().unwrap();
    let mut wrong=draw(b,3,3,15000.);wrong.max[1]+=50.;
    assert_eq!(lane.observe(v,wrong,now),Err(STALE));assert_eq!(lane.claim(&r,b.thread,now,true),Err(STALE));
    assert_eq!(lane.observe(v,draw(b,3,4,15000.),now),Err(STALE));
    let next=lane.observe(v,draw(b,4,5,15000.),now).unwrap().unwrap();
    lane.retire_view(b).unwrap();assert_eq!(lane.claim(&next,b.thread,now,true),Err(STALE));
    assert_eq!(lane.observe(v,draw(b,4,6,15000.),now),Err(STALE));
    assert!(lane.observe(v,draw(b,5,7,15000.),now).unwrap().is_some());
}
#[test]fn exact_new_content_and_selection_retire_queued_read(){
    let (mut lane,b,v,now)=setup();let r=lane.observe(v,draw(b,2,2,10000.),now).unwrap().unwrap();
    let p=lane.range();let a=Anchor{cell:Cell{row:"row.1".into(),column:"one".into()},index:1,order_epoch:1};
    let next=lane.publish_anchor(v,&rows(p),Some(a.clone())).unwrap();assert_eq!(next.data_epoch,v.data_epoch);
    assert_eq!(lane.claim(&r,b.thread,now,true),Err(STALE));assert_eq!(lane.anchor(),Some(&a));
    assert_eq!(lane.publish_anchor(v,&rows(p),Some(a.clone())),Err(STALE));
    assert_eq!(lane.publish_anchor(next,&rows(p),Some(a)),Ok(next));
}
#[test]fn uniform_presentation_rejects_local_height_and_conflicting_overlap(){
    use crate::owner_cell_presentation::{Input,Presentation};use crate::owner_cell_wire::Object;
    let o=order();let page=range(0,12);let rows0=rows(page);
    let parse=|s:&str|serde_json::from_str::<Object<Input>>(s).unwrap().0;
    let blank=parse(r#"{"assets":[],"row_heights":[],"cells":[]}"#);
    let p=Presentation::prepare_uniform(blank,&rows0,&o.columns,true,None,20).unwrap();
    assert_eq!(validate_presentation(&o,page,Some(&p)),Ok(()));
    let explicit=parse(r#"{"assets":[],"row_heights":[{"row":"row.0","height_dip":20}],"cells":[]}"#);
    assert_eq!(Presentation::prepare_uniform(explicit,&rows0,&o.columns,true,None,20).err(),Some(crate::UNSUPPORTED));
    let altered=parse(r#"{"assets":[],"row_heights":[],"cells":[{"row":"row.8","column":"one","mode":"blank","accessible_name":"Blank"}]}"#);
    let next=range(8,12);let p2=Presentation::prepare_uniform(altered,&rows(next),&o.columns,true,None,20).unwrap();
    assert_eq!(validate_overlap_presentation(page,Some(&p),next,Some(&p2),1),Err(STALE));
}

#[test]fn navigation_exact_single_xy_reveal_and_readback_never_ordinal_action(){
    use navigation::{Arrow,Navigation,Revealed};
    let mut o=order();o.columns=(0..5).map(|i|Column{key:format!("c{i}"),label:format!("C{i}"),width:96.,editable:false}).collect();
    let page=range(0,12);let make=|r:Range|{let mut out=rows(r);for row in &mut out{row.cells=vec![row.key.clone();5]}out};
    let a=Anchor{cell:Cell{row:"row.500".into(),column:"c4".into()},index:500,order_epoch:1};let v=version();let b=binding();let now=Instant::now();
    let mut lane=WindowLane::new(o.clone(),v,page,&make(page),None,Some(a.clone())).unwrap();lane.bind(b).unwrap();
    let initial=draw(b,1,1,0.);lane.observe(v,initial,now).unwrap();
    let plan=Navigation::begin(&o,v,initial,&a,Arrow::Down,2).unwrap();
    assert_eq!(plan.offset(),[300.,9940.]); // row501 bottom10068 minus body end128
    let revealed=Drawn{offset:plan.offset(),..draw(b,2,2,0.)};
    let r=lane.observe(v,revealed,now).unwrap().unwrap();
    let Revealed::Fetch(fetch)=plan.reveal(&o,v,Some(&a),revealed,page,Some(r.clone())).unwrap() else{panic!("unloaded source must fetch")};
    assert_eq!(fetch.request(),&r);
    let c=lane.claim(&r,b.thread,now,true).unwrap();let p=lane.prepare(c,&r,b.thread,&make(page),None,make(r.range),None).unwrap();
    let next=p.next();let (loaded,_)=lane.commit(p).unwrap();
    let actual=Drawn{frame:3,..revealed};lane.observe(next,actual,now).unwrap();
    let ready=fetch.published(&r,next,&o,Some(&a),actual,r.range).unwrap();
    let target=Cell{row:"row.501".into(),column:"c4".into()};
    let rect=[84.,108.,96.,20.]; // fully visible actual settled cell witness
    assert_eq!(ready.finish(&o,next,Some(&a),actual,r.range,&loaded,&target,rect),Ok(target));
    // No source business or selection has happened by this read completion.
    assert_eq!(lane.anchor(),Some(&a));assert_eq!(lane.rendered_active(),Some(a.cell));
}

#[test]fn navigation_wrong_geometry_epoch_source_or_cell_rejects(){
    use navigation::{Navigation,Arrow,Revealed};
    let mut o=order();o.columns[0].width=96.;let p=range(0,12);let v=version();let b=binding();
    let a=Anchor{cell:Cell{row:"row.1".into(),column:"one".into()},index:1,order_epoch:1};
    let old=Drawn{max:[0.,19900.],..draw(b,1,1,0.)};
    let next=Drawn{input_epoch:2,frame:2,..old};
    let plan=||Navigation::begin(&o,v,old,&a,Arrow::Down,2).unwrap();
    assert_eq!(plan().reveal(&o,v,Some(&a),Drawn{input_epoch:3,..next},p,None).err(),Some(STALE));
    assert_eq!(plan().reveal(&o,v,Some(&a),Drawn{viewport_epoch:2,..next},p,None).err(),Some(STALE));
    assert_eq!(plan().reveal(&o,v,Some(&a),Drawn{offset:[0.,20.],..next},p,None).err(),Some(STALE));
    assert_eq!(plan().reveal(&o,v,Some(&a),Drawn{focus_epoch:2,..next},p,None).err(),Some(STALE));
    let altered=Anchor{index:2,..a.clone()};assert_eq!(plan().reveal(&o,v,Some(&altered),next,p,None).err(),Some(STALE));
    let Revealed::Ready(ready)=plan().reveal(&o,v,Some(&a),next,p,None).unwrap() else{panic!()};
    let wrong=Cell{row:"row.3".into(),column:"one".into()};
    assert_eq!(ready.finish(&o,v,Some(&a),next,p,&rows(p),&wrong,[0.,68.,96.,20.]),Err(STALE));
    let Revealed::Ready(ready)=plan().reveal(&o,v,Some(&a),next,p,None).unwrap() else{panic!()};
    let correct=Cell{row:"row.2".into(),column:"one".into()};
    assert_eq!(ready.finish(&o,v,Some(&a),next,p,&rows(p),&correct,[0.,68.,96.,20.]),Ok(correct));
}

#[test]fn content_only_update_cannot_reorder_replace_or_move_stable_membership(){
    let (mut lane,_,v,_)=setup();let page=lane.range();let old=rows(page);let mut n=order();n.stamp.content_revision+=1;
    let mut altered=old.clone();altered.swap(0,1);
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&altered,None,None),Err(STALE));
    altered=old.clone();altered[1].key="replacement".into();
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&altered,None,None),Err(STALE));
    let disjoint=range(500,12);altered=rows(disjoint);altered[1].key=old[1].key.clone();
    assert_eq!(lane.replace_order(v,n.clone(),disjoint,&old,None,&altered,None,None),Err(STALE));
    altered=old.clone();altered[1].cells[0]="changed value".into();
    let next=lane.replace_order(v,n.clone(),page,&old,None,&altered,None,None).unwrap();
    n.stamp.content_revision+=1;n.stamp.order_epoch+=1;n.stamp.extent_epoch+=1;let mut reordered=altered.clone();reordered.swap(0,1);
    assert!(lane.replace_order(next,n,page,&altered,None,&reordered,None,None).is_ok());
}
#[test]fn passive_unfocused_read_and_exact_focus_epoch_aba(){
    use navigation::{Navigation,Arrow};
    let (mut lane,b,v,now)=setup();let old=draw(b,2,2,10000.);
    let a=lane.observe(v,old,now).unwrap().unwrap();
    // Focus change without a new trusted focus epoch cannot authorize a new draw.
    assert_eq!(lane.observe(v,Drawn{focused:false,frame:3,..old},now),Err(STALE));
    assert_eq!(lane.claim(&a,b.thread,now,true),Err(STALE));
    assert_eq!(lane.observe(v,Drawn{frame:4,..old},now),Err(STALE));
    let passive=Drawn{focus_epoch:2,focused:false,frame:5,..old};
    let read=lane.observe(v,passive,now).unwrap().unwrap();
    assert_eq!(Navigation::begin(lane.order(),v,passive,&Anchor{cell:Cell{row:"row.500".into(),column:"one".into()},index:500,order_epoch:1},Arrow::Down,3).err(),Some(STALE));
    // A passive visible owner is allowed to acquire a read-only window.
    let id=lane.claim(&read,b.thread,now,true).unwrap();
    let restored=Drawn{focus_epoch:3,focused:true,frame:6,..old};
    let fresh=lane.observe(v,restored,now).unwrap().unwrap();
    assert_eq!(lane.prepare(id,&read,b.thread,&rows(lane.range()),None,rows(read.range),None).err(),Some(STALE));
    lane.finish_without_publish(id,&read,b.thread).unwrap();
    assert!(lane.claim(&fresh,b.thread,now,true).is_ok());
}

#[test]fn exact_measured_fractional_prefix_and_strict_source_runs(){
    use extent::{ExtentIndex,ExtentRun,Quantum};
    let stamp=order().stamp;let q=Quantum::pixels(144).unwrap();assert_eq!(q,Quantum{numerator:2,denominator:3});
    let runs=[ExtentRun{count:2,height_units:31},ExtentRun{count:1,height_units:45},ExtentRun{count:2,height_units:61}];
    let i=ExtentIndex::prepare(stamp,1,q,5,&runs).unwrap();
    assert_eq!(i.total(),5);assert_eq!(i.prefix(2),Some(124./3.));assert_eq!(i.extent(2),Some((124./3.,30.)));
    assert_eq!(i.body_dip(),458./3.);
    assert_eq!(i.visible(124./3.,214./3.),Ok((2,3)));
    assert_eq!(i.visible(0.,124./3.),Ok((0,2)));assert_eq!(i.visible(140.,999.),Ok((4,5)));
    assert_eq!(i.visible(f64::NAN,100.),Err(STALE));assert_eq!(i.prefix(6),None);
    assert_eq!(ExtentIndex::prepare(stamp,1,q,4,&runs).err(),Some(OUT_OF_RANGE));
    assert_eq!(ExtentIndex::prepare(stamp,1,q,6,&runs).err(),Some(INVALID_SCHEMA));
    assert_eq!(ExtentIndex::prepare(stamp,1,Quantum{numerator:2,denominator:2},5,&runs).err(),Some(INVALID_SCHEMA));
    assert_eq!(ExtentIndex::prepare(stamp,1,q,2,&[ExtentRun{count:1,height_units:31},ExtentRun{count:1,height_units:31}]).err(),Some(INVALID_SCHEMA));
    assert_eq!(ExtentIndex::prepare(stamp,1,q,1,&[ExtentRun{count:1,height_units:0}]).err(),Some(INVALID_SCHEMA));
    assert_eq!(ExtentIndex::prepare(stamp,1,Quantum::pixels(96).unwrap(),u64::MAX,&runs).err(),Some(OUT_OF_RANGE));
    let max=(crate::model::MAX_GEOMETRY as u64-28)/12;
    let full=ExtentIndex::prepare(stamp,1,Quantum::pixels(96).unwrap(),max,&[ExtentRun{count:max as u32,height_units:12}]).unwrap();
    assert_eq!(full.body_dip(),max as f64*12.);
    let varying=(0..max as usize/2).map(|n|ExtentRun{count:1,height_units:12+(n%2) as u32}).collect::<Vec<_>>();
    assert!(ExtentIndex::prepare(stamp,1,Quantum::pixels(96).unwrap(),varying.len() as u64,&varying).is_ok());
}
#[test]fn extent_only_publication_fences_old_requests_without_value_or_anchor_change(){
    use extent::{ExtentIndex,ExtentRun,Extents,Quantum};
    use std::sync::Arc;
    let mut o=order();let q=Quantum::pixels(96).unwrap();
    let runs=[ExtentRun{count:500,height_units:20},ExtentRun{count:500,height_units:24}];
    o.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(o.stamp,1,q,o.total,&runs).unwrap()));
    let p=range(0,12);let prior=rows(p);let v=version();let b=binding();let now=Instant::now();
    let mut lane=WindowLane::new(o.clone(),v,p,&prior,None,None).unwrap();lane.bind(b).unwrap();
    let drawn=Drawn{max:[300.,21900.],offset:[0.,2000.],..draw(b,2,2,0.)};
    let req=lane.observe(v,drawn,now).unwrap().unwrap();let id=lane.claim(&req,b.thread,now,true).unwrap();
    let mut n=o.clone();n.stamp.extent_epoch+=1;
    let n_runs=[ExtentRun{count:500,height_units:24},ExtentRun{count:500,height_units:20}];
    n.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(n.stamp,2,q,n.total,&n_runs).unwrap()));
    let mut bad=prior.clone();bad[0].cells[0]="unauthorized content change".into();
    assert_eq!(lane.replace_order(v,n.clone(),p,&prior,None,&bad,None,None),Err(STALE));
    let next=lane.replace_order(v,n.clone(),p,&prior,None,&prior,None,None).unwrap();
    assert_eq!(next.data_epoch,2);assert_eq!(next.version.revision,2);
    assert_eq!(lane.prepare(id,&req,b.thread,&prior,None,rows(req.range),None).err(),Some(STALE));
    lane.finish_without_publish(id,&req,b.thread).unwrap();
    let mut old_layout=n.clone();old_layout.stamp.extent_epoch+=1;
    old_layout.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(old_layout.stamp,1,q,old_layout.total,&runs).unwrap()));
    assert_eq!(lane.replace_order(next,old_layout,p,&prior,None,&prior,None,None),Err(STALE));
}
#[test]fn measured_loaded_height_decoration_uses_authoritative_local_extents(){
    use crate::owner_cell_presentation::{Input,Presentation};use crate::owner_cell_wire::Object;
    use extent::{ExtentIndex,ExtentRun,Extents,Quantum};use std::sync::Arc;
    let mut o=order();o.total=3;let q=Quantum::pixels(144).unwrap();
    o.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(o.stamp,1,q,3,&[
        ExtentRun{count:1,height_units:31},ExtentRun{count:1,height_units:45},ExtentRun{count:1,height_units:61}]).unwrap()));
    let page=range(0,3);let rows0=rows(page);
    let hs=(0..3).map(|i|o.row_extent(i).unwrap().1 as f32).collect::<Vec<_>>();
    let parse=|s:&str|serde_json::from_str::<Object<Input>>(s).unwrap().0;
    let actual=Presentation::prepare_measured(parse(r#"{"assets":[],"row_heights":[],"cells":[]}"#),&rows0,&o.columns,true,None,&hs).unwrap();
    assert_eq!(validate_presentation(&o,page,Some(&actual)),Ok(()));
    let mut almost=hs.clone();almost[0]+=0.125;
    let altered=Presentation::prepare_measured(parse(r#"{"assets":[],"row_heights":[],"cells":[]}"#),&rows0,&o.columns,true,None,&almost).unwrap();
    assert_eq!(validate_presentation(&o,page,Some(&altered)),Err(INVALID_SCHEMA));
    let wrong=Presentation::prepare_uniform(parse(r#"{"assets":[],"row_heights":[],"cells":[]}"#),&rows0,&o.columns,true,None,20).unwrap();
    assert_eq!(validate_presentation(&o,page,Some(&wrong)),Err(INVALID_SCHEMA));
    assert_eq!(Presentation::prepare_measured(parse(r#"{"assets":[],"row_heights":[{"row":"row.0","height_dip":20}],"cells":[]}"#),&rows0,&o.columns,true,None,&hs).err(),Some(crate::UNSUPPORTED));
}

#[test]fn measured_width_only_source_refresh_requires_extent_and_layout_not_order_content(){
    use extent::{ExtentIndex,ExtentRun,Extents,Quantum};
    use std::sync::Arc;
    let mut o=order();let q=Quantum::pixels(96).unwrap();let runs=[ExtentRun{count:1000,height_units:20}];
    o.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(o.stamp,7,q,o.total,&runs).unwrap()));
    let page=range(0,12);let old=rows(page);let v=version();
    let mut lane=WindowLane::new(o.clone(),v,page,&old,None,None).unwrap();
    let mut n=o.clone();n.columns[0].width=320.;
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&old,None,None),Err(STALE));
    n.stamp.extent_epoch+=1;
    n.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(n.stamp,7,q,n.total,&runs).unwrap()));
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&old,None,None),Err(STALE));
    n.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(n.stamp,8,q,n.total,&runs).unwrap()));
    let mut wrong=old.clone();wrong[0].cells[0]="new source value not a resize".into();
    assert_eq!(lane.replace_order(v,n.clone(),page,&old,None,&wrong,None,None),Err(STALE));
    let next=lane.replace_order(v,n.clone(),page,&old,None,&old,None,None).unwrap();
    assert_eq!(lane.order().stamp.order_epoch,o.stamp.order_epoch);
    assert_eq!(lane.order().stamp.content_revision,o.stamp.content_revision);
    assert_eq!(lane.order().stamp.extent_epoch,o.stamp.extent_epoch+1);
    assert_eq!(next.data_epoch,v.data_epoch+1);
    // DPI quantum changed but physical heights are still exactly 20 DIP.
    let mut dpi=n.clone();dpi.stamp.extent_epoch+=1;let q2=Quantum::pixels(144).unwrap();
    let r2=[ExtentRun{count:1000,height_units:30}];
    dpi.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(dpi.stamp,8,q2,dpi.total,&r2).unwrap()));
    assert_eq!(lane.replace_order(next,dpi.clone(),page,&old,None,&old,None,None),Err(STALE));
    dpi.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(dpi.stamp,9,q2,dpi.total,&r2).unwrap()));
    assert!(lane.replace_order(next,dpi,page,&old,None,&old,None,None).is_ok());
}

#[test]fn same_source_layout_content_measured_runs_immutable_until_exact_new_epoch(){
    use extent::{ExtentIndex,ExtentRun,Extents,Quantum};use std::sync::Arc;
    let mut o=order();let q=Quantum::pixels(96).unwrap();let runs=[ExtentRun{count:1000,height_units:20}];
    o.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(o.stamp,5,q,o.total,&runs).unwrap()));
    let p=range(0,12);let old=rows(p);let v=version();
    let mut lane=WindowLane::new(o.clone(),v,p,&old,None,None).unwrap();
    let mut n=o.clone();n.stamp.extent_epoch+=1;
    let modified=[ExtentRun{count:500,height_units:24},ExtentRun{count:500,height_units:20}];
    n.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(n.stamp,5,q,n.total,&modified).unwrap()));
    assert_eq!(lane.replace_order(v,n.clone(),p,&old,None,&old,None,None),Err(STALE));
    // Actual source content update can change height at same layout policy.
    n.stamp.content_revision+=1;n.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(n.stamp,5,q,n.total,&modified).unwrap()));
    let mut changed=old.clone();changed[0].cells[0]="explicit new content".into();
    let next=lane.replace_order(v,n.clone(),p,&old,None,&changed,None,None).unwrap();
    let mut layout=n.clone();layout.stamp.extent_epoch+=1;
    layout.extents=Extents::Measured(Arc::new(ExtentIndex::prepare(layout.stamp,6,q,layout.total,&runs).unwrap()));
    assert!(lane.replace_order(next,layout,p,&changed,None,&changed,None,None).is_ok());
}


#[test]
fn trailing_blank_padding_is_not_visible_source_but_partial_column_is(){
    let b=binding();let v=version();let mut o=order();o.columns[0].width=80.;
    // New separate model order; actual bridge renderer test verifies its
    // corresponding true clipped viewport/inside tracks independently.
    let page=range(0,12);let mut lane=WindowLane::new(o.clone(),v,page,&rows(page),None,None).unwrap();lane.bind(b).unwrap();
    let mut d=draw(b,2,2,10000.);
    d.viewport=[-100.,0.,180.,128.];d.body_clip=[0.,28.,65.,88.];d.max=[0.,19900.];d.offset=[0.,10000.];
    assert_eq!(d.needed(&o).unwrap(),Range::default());assert!(lane.observe(v,d,Instant::now()).unwrap().is_none());
    let mut real=d;real.frame=3;real.viewport_epoch=3;real.input_epoch=3;real.viewport[0]=-40.;real.body_clip[2]=100.;
    assert!(real.needed(&o).unwrap().contains(500));assert!(lane.observe(v,real,Instant::now()).unwrap().is_some());
}


#[test]
fn ordinal_one_current_drawn_control_uses_visible_full_count_and_shared_read_debt(){
    use ordinal::{IntrinsicFamily,IntrinsicStyle,IntrinsicLayout,OrdinalDrawn,OrdinalRowDrawn,OrdinalMove};
    let mut o=order();o.total=513;o.capacity=24;
    o.extents=extent::Extents::IntrinsicOrdinal(Arc::new(IntrinsicLayout{layout_epoch:11,columns:vec![IntrinsicStyle{size:13.,bold:false,italic:false,wrap:true,family:IntrinsicFamily::RuneSans}]}));
    assert_eq!(o.extent(),Err(crate::UNSUPPORTED));assert!(o.prefix(1).is_none());
    let v=version();let b=binding();let page=range(0,24);let anchor=Anchor{cell:Cell{row:"row.500".into(),column:"one".into()},index:500,order_epoch:1};
    let mut lane=WindowLane::new(o,v,page,&rows(page),None,Some(anchor.clone())).unwrap();lane.bind(b).unwrap();let now=Instant::now();
    let d=Arc::new(OrdinalDrawn{binding:b,activation:1,viewport_epoch:1,input_epoch:1,focus_epoch:1,frame:1,focused:true,view:v,layout_epoch:11,
        position:extent::OrdinalPosition{top:0,total:513,capacity:24},body:[0.,28.,100.,45.],font_epoch:1,metrics:(1,1),fully:1,partial:1,
        rows:vec![OrdinalRowDrawn{key:"row.0".into(),index:0,rect:[0.,28.,480.,30.],visible:[0.,28.,100.,30.]},OrdinalRowDrawn{key:"row.1".into(),index:1,rect:[0.,58.,480.,40.],visible:[0.,58.,100.,15.]}]});
    lane.observe_ordinal(v,d.clone(),&rows(page),now,true).unwrap();assert_eq!(lane.pending_serial(),None);
    assert_eq!(OrdinalMove::NextPage.destination(&d).unwrap().top,1);
    lane.retire_boundary();assert!(lane.ordinal_request(v,&d,OrdinalMove::NextPage,1,now,now,true).is_err());
    let d2=Arc::new(OrdinalDrawn{input_epoch:2,frame:2,..(*d).clone()});lane.observe_ordinal(v,d2.clone(),&rows(page),now,true).unwrap();
    assert_eq!(lane.ordinal_request(v,&d2,OrdinalMove::NextPage,2,now,now,true).unwrap().unwrap().range,range(1,24));
    let req=lane.pending.as_ref().unwrap().request.clone();assert!(lane.ordinal_request(v,&d2,OrdinalMove::NextPage,2,now,now,true).is_err());assert_eq!(lane.pending_serial(),Some(req.serial));
    let id=lane.claim(&req,b.thread,now,true).unwrap();lane.retire_source_effect();assert_eq!(lane.spend_publish(id,&req,b.thread),Err(STALE));
    assert!(lane.read_executing());lane.finish_without_publish(id,&req,b.thread).unwrap();assert!(!lane.read_executing());
    assert_eq!(lane.anchor(),Some(&anchor));assert_eq!(lane.range(),page);assert_eq!(lane.rendered_active(),None);
    assert!(lane.observe_ordinal(v,d2.clone(),&rows(page),now,true).is_err());
    let d3=Arc::new(OrdinalDrawn{input_epoch:3,frame:3,..(*d2).clone()});lane.observe_ordinal(v,d3.clone(),&rows(page),now,true).unwrap();
    let req=lane.ordinal_request(v,&d3,OrdinalMove::NextRecord,3,now,now,true).unwrap().unwrap();let id=lane.claim(&req,b.thread,now,true).unwrap();
    let prepared=lane.prepare(id,&req,b.thread,&rows(page),None,rows(req.range),None).unwrap();lane.commit(prepared).unwrap();
    assert_eq!(lane.range(),range(1,24));assert_eq!(lane.anchor(),Some(&anchor));assert_eq!(lane.rendered_active(),None);
}
