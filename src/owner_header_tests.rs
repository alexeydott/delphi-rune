// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Neutral worker tests. Local owner callbacks and synthetic Drawn witnesses
//! exercise actual parser/Book/UiNode CAS helpers, not a real native click.
use crate::{BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use crate::data_nav::{Column,Row,owner::{self,Selection,Sort,Version}};
use crate::model::UiNode;
use crate::owner_cell::{Book as Cells,Capabilities,Cell,Gesture,NativeLease,Page};
use crate::owner_cell_wire::{Patch,Snapshot};
use crate::owner_header::*;
use crate::owner_header_wire::{self as wire,PairRequest,ResultWire};
use crate::owner_header_worker;
use serde_json::{json,Value};
use std::{sync::Arc,time::{Instant,Duration}};

struct Owner{h:Header,all:Vec<(String,Vec<String>)>,calls:u32}
impl Owner{
    fn new(rows:usize)->Self{
        let column=|key:&str,visible|HeaderColumn{key:key.into(),caption:"Длинное общее имя".into(),visible,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:128.,resize:None,inline_filter:None};
        Self{h:Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},columns:vec![column("i:1",true),column("u:1",true),column("opaque-c",false)],
            visible_order:vec!["i:1".into(),"u:1".into()],sort:vec![],presets:vec![Preset{key:"preset:layout".into(),caption:"По умолчанию".into(),enabled:true},Preset{key:"preset:disabled".into(),caption:"По умолчанию".into(),enabled:false}],
            source_total:rows as u64,allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:None},
            all:(0..rows).map(|i|(format!("row:{i}"),vec![format!("C{i:03}"),format!("B{i:03}"),format!("A{i:03}")])).collect(),calls:0}
    }
    fn data(&self)->(Vec<Column>,Vec<Row>,Option<Sort>){
        let columns=self.h.visible_order.iter().map(|k|{let c=self.h.column(k).unwrap();Column{key:k.clone(),label:c.caption.clone(),width:c.width_dip,editable:false}}).collect::<Vec<_>>();
        let mut raw=self.all.iter().collect::<Vec<_>>();
        if let Some(t)=self.h.sort.first(){
            let i=self.h.columns.iter().position(|c|c.key==t.key).unwrap();
            raw.sort_by(|a,b|{let o=a.1[i].cmp(&b.1[i]);if t.descending{o.reverse()}else{o}});
        }
        let rows=if columns.is_empty(){vec![]}else{raw.into_iter().map(|r|Row{key:r.0.clone(),cells:self.h.visible_order.iter().map(|k|r.1[self.h.columns.iter().position(|c|&c.key==k).unwrap()].clone()).collect()}).collect()};
        let sort=self.h.sort.first().filter(|t|self.h.visible_order.contains(&t.key)).map(|t|Sort{key:t.key.clone(),descending:t.descending});
        (columns,rows,sort)
    }
    fn patch(&self,expected:BodyStamp)->Patch{
        let (columns,rows,sort)=self.data();
        Patch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,snapshot:Snapshot{columns,rows,sort,active:None,presentation:None},caps:Some(Capabilities::default())}
    }
    fn apply(&mut self,a:&Action){
        a.validate(&self.h).unwrap();self.calls+=1;
        match a{
            Action::SetColumnVisible{column,visible}=>{self.h.columns.iter_mut().find(|c|c.key==*column).unwrap().visible=*visible;self.h.stamp.columns+=1;}
            Action::SetEligibleVisibility{visible}=>{for c in &mut self.h.columns{if c.eligible&&c.visibility&&!c.mandatory{c.visible=*visible}}self.h.stamp.columns+=1;}
            Action::ApplyPreset{preset}=>{assert_eq!(preset,"preset:layout");for c in &mut self.h.columns{c.visible=c.key!="opaque-c"}self.h.stamp.columns+=1;}
            Action::SetSort{sort}=>{self.h.sort=sort.clone();self.h.stamp.order+=1;}
            Action::SetColumnWidth{column,width_dip}=>{self.h.columns.iter_mut().find(|c|c.key==*column).unwrap().width_dip=width_dip.get();self.h.stamp.columns+=1;}
            Action::ApplyFilter{..}|Action::ClearFilter{..}=>panic!("chooser-only synthetic owner; B1 fixture must provide authoritative filter result"),
        }
        self.h.visible_order=self.h.columns.iter().filter(|c|c.visible).map(|c|c.key.clone()).collect();
    }
}
struct Fixture{owner:Owner,cells:Cells,h:Book,node:UiNode,scope:Scope,lease:NativeLease,frame:u64}
impl Fixture{
    fn new(count:usize)->Self{
        let owner=Owner::new(count);
        let mut root:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":300,"h":180,"children":[{"kind":"table","name":"Grid","w":280,"h":150,"data_nav":{"empty_view":true}}]}"#).unwrap();
        root.prepare(&mut Default::default()).unwrap();
        let mut node=root.find("Grid",false).unwrap().clone();
        let (columns,rows,sort)=owner.data();
        let initial=owner::Snapshot{columns,rows,selection:Selection::Clear,sort}.install(&mut node,1).unwrap();
        let old=node.data_nav.as_ref().unwrap().0.clone();
        let page=Page::new(old.rows.iter().map(|r|r.key.as_str()),old.columns.iter().map(|c|c.key.as_str())).unwrap();
        let lease=NativeLease{session:1,attachment:2,scope_epoch:3,geometry_epoch:4,focus_epoch:5,thread:std::thread::current().id(),interactive:true};
        let mut cells=Cells::default();
        let view=cells.install_with_lease("Grid",Version{generation:initial.generation,revision:initial.revision+1},7,page,Capabilities::default(),None,Some(lease)).unwrap();
        let spec=Arc::make_mut(&mut node.data_nav.as_mut().unwrap().0);
        spec.owner_version=Some(view.stamp.version());spec.owner_cell=Some(Arc::new(view.clone()));
        let mut h=Book::default();let scope=h.attach(Instance{root:"Grid".into(),path:vec![]},BodyStamp::from(view.stamp),lease,1,false).unwrap();
        Self{owner,cells,h,node,scope,lease,frame:0}
    }
    fn read(&self)->Value{serde_json::to_value(self.h.read(&self.scope.instance).unwrap()).unwrap()}
    fn actual(&self)->PairStamp{serde_json::from_value(self.read()["actual"].clone()).unwrap()}
    fn publication(&self)->PublicationId{serde_json::from_value(self.read()["publication"]["identity"].clone()).unwrap()}
    fn install(&mut self)->PublicationId{
        let expected=BodyStamp::from(self.cells.view("Grid").unwrap().stamp);
        owner_header_worker::commit(&mut self.cells,&mut self.h,&mut self.node,1,PairRequest::Install{scope:self.scope.clone(),expected,header:self.owner.h.clone(),body:self.owner.patch(expected)}).unwrap();
        self.publication()
    }
    fn draw(&mut self)->Drawn{
        self.frame+=1;let w=Drawn{lease:self.lease,frame:self.frame,pair:self.actual()};
        self.h.drawn(&self.scope,w).unwrap();w
    }
    fn ready(&mut self){let p=self.install();self.h.adopt_at(&p).unwrap();self.draw();}
    fn begin(&mut self,a:Action)->Receipt{
        let w=self.draw();let at=Instant::now();
        let r=self.h.offer(&self.scope,w,a,at).unwrap();self.h.claim(&r,self.lease.thread,at).unwrap();
        assert_eq!(self.h.begin(&r,self.lease.thread,at,true),Err(BUSY));
        self.h.begin(&r,self.lease.thread,at,false).unwrap();assert_eq!(self.h.begin(&r,self.lease.thread,at,false),Err(STALE));r
    }
    fn publish(&mut self,r:&Receipt)->Result<Version,crate::Code>{
        owner_header_worker::commit(&mut self.cells,&mut self.h,&mut self.node,1,PairRequest::Publish{receipt:r.clone(),header:self.owner.h.clone(),body:self.owner.patch(r.expected.body)})
    }
    fn complete(&mut self,r:&Receipt){
        let actual=self.actual();assert_eq!(self.h.transaction(r).unwrap().actual,Some(actual));
        self.h.adopted(r,actual).unwrap();self.h.finish(r,Effect::Committed,ViewResult::Published).unwrap();
        assert_eq!(self.read()["enabled"],false);self.draw();
    }
    fn action(&mut self,a:Action){
        let r=self.begin(a.clone());assert!(self.h.held());
        self.owner.apply(&a);self.h.mark_effect(&r,Effect::Committed).unwrap();
        self.publish(&r).unwrap();self.complete(&r);
    }
}
#[test]
fn exact_publication_lost_status_and_ordinary_selection_denied(){
    let mut f=Fixture::new(3);let p=f.install();assert!(f.h.held());assert_eq!(f.read()["publication"]["phase"],"pending_adoption");
    let mut foreign=p.clone();foreign.serial+=1;
    assert_eq!(f.h.adopt_at(&foreign),Err(STALE));assert_eq!(f.h.retire_publication(&foreign),Err(STALE));
    f.h.adopt_at(&p).unwrap();assert_eq!(f.h.adopt_at(&p),Err(STALE));
    assert_eq!(f.h.publication(&p).unwrap().phase,PublicationPhase::Adopted);assert_eq!(f.read()["presented"],false);
    f.draw();let v=f.cells.view("Grid").unwrap();assert!(!v.busy&&!v.interactive&&!v.presented);
    let cell=Cell{row:"row:1".into(),column:"i:1".into()};
    assert_eq!(f.cells.select("Grid",v.stamp.version(),Some(cell.clone())).err(),Some(UNSUPPORTED));
    assert_eq!(f.cells.offer("Grid",v.stamp,f.lease,cell,Gesture::Select).err(),Some(STALE));
    assert_eq!(f.cells.view("Grid").unwrap(),v);
    f.action(Action::SetColumnVisible{column:"u:1".into(),visible:false});
    assert_eq!(f.owner.calls,1);assert_eq!(f.owner.h.visible_order,vec!["i:1"]);
}
#[test]
fn bulk_zero_visible_zero_rows_and_owner_recovery(){
    for rows in [0,3]{
        let mut f=Fixture::new(rows);f.ready();
        f.action(Action::SetEligibleVisibility{visible:false});
        assert_eq!(f.read()["header"]["source_total"],rows);
        assert_eq!(f.read()["body_value"]["snapshot"]["columns"],json!([]));
        assert_eq!(f.read()["body_value"]["snapshot"]["rows"],json!([]));
        f.action(Action::SetEligibleVisibility{visible:true});
        assert_eq!(f.read()["body_value"]["snapshot"]["rows"].as_array().unwrap().len(),rows);
        assert_eq!(f.owner.calls,2);assert_eq!(f.owner.h.visible_order.len(),3);
        assert_eq!(f.read()["body_value"]["snapshot"]["active"],Value::Null);
        assert_eq!(f.read()["body_value"]["capabilities"],json!({"press":false,"double":false,"enter":false,"copy":false}));
    }
}
#[test]
fn exact_preset_and_owner_sort_not_caption(){
    let mut f=Fixture::new(3);f.ready();
    f.action(Action::SetEligibleVisibility{visible:true});
    let w=f.draw();assert_eq!(f.h.offer(&f.scope,w,Action::ApplyPreset{preset:"preset:disabled".into()},Instant::now()).err(),Some(INVALID_SCHEMA));
    f.action(Action::ApplyPreset{preset:"preset:layout".into()});
    f.action(Action::SetSort{sort:vec![SortTerm{key:"u:1".into(),descending:true}]});
    assert_eq!(f.read()["body_value"]["snapshot"]["rows"][0]["key"],"row:2");
    assert_eq!(f.owner.calls,3);
}
#[test]
fn lost_cas_reply_and_known_effect_failure_no_replay(){
    let mut f=Fixture::new(3);f.ready();let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};
    let r=f.begin(a.clone());f.owner.apply(&a);f.h.mark_effect(&r,Effect::Committed).unwrap();
    f.publish(&r).unwrap();let actual=f.h.transaction(&r).unwrap().actual.unwrap();
    assert_eq!(f.h.transaction(&r).unwrap().phase,Phase::Published);
    assert_eq!(f.publish(&r),Err(STALE));assert_eq!(f.owner.calls,1);
    f.h.adopted(&r,actual).unwrap();assert_eq!(f.h.adopted(&r,actual),Err(STALE));f.h.finish(&r,Effect::Committed,ViewResult::Published).unwrap();
    let a=Action::SetColumnVisible{column:"u:1".into(),visible:true};let r=f.begin(a.clone());f.owner.apply(&a);f.h.mark_effect(&r,Effect::Committed).unwrap();
    let before=f.read();let raw=f.cells.view("Grid").unwrap();let spec=f.node.data_nav.as_ref().unwrap().0.clone();
    let mut wrong=f.owner.h.clone();wrong.visible_order.reverse();
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Publish{receipt:r.clone(),header:wrong,body:f.owner.patch(r.expected.body)}),Err(INVALID_SCHEMA));
    assert_eq!(f.read(),before);assert_eq!(f.cells.view("Grid").unwrap(),raw);assert!(Arc::ptr_eq(&spec,&f.node.data_nav.as_ref().unwrap().0));
    f.h.retire_transaction(&r).unwrap();
    assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Committed));
    assert_eq!(f.h.transaction(&r).unwrap().view,Some(ViewResult::Retired));
    assert_eq!(f.owner.calls,2);assert_eq!(f.h.begin(&r,f.lease.thread,Instant::now(),false),Err(STALE));
}
#[test]
fn refresh_publication_adoption_distinct_from_drawn_and_duplicate_denied(){
    let mut f=Fixture::new(2);f.ready();let old=f.actual();
    f.owner.all[0].1[0]="new".into();f.owner.h.stamp.filters+=1;
    owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{scope:f.scope.clone(),expected:old,header:f.owner.h.clone(),body:f.owner.patch(old.body)}).unwrap();
    let p=f.publication();assert_eq!(p.kind,PublicationKind::Refresh);
    assert_eq!(p.prior.header,Some(old.header));assert_eq!(p.prior.body,old.body);
    assert!(f.h.held());assert_eq!(f.h.retire_at(&f.scope,p.actual),Err(STALE));
    let mut wrong=p.clone();wrong.prior.header=None;assert!(!wrong.valid());
    assert_eq!(f.h.adopt_at(&wrong),Err(STALE));f.h.adopt_at(&p).unwrap();assert_eq!(f.h.adopt_at(&p),Err(STALE));
    assert_eq!(f.read()["publication"]["phase"],"adopted");assert_eq!(f.read()["enabled"],false);
    f.draw();assert_eq!(f.read()["enabled"],true);assert_eq!(f.owner.calls,0);
    // Publication has exactly three actual states. Retire an exact pending
    // install without adoption or owner Apply; wrong identity and duplicate
    // retirement remain stale. A lost successful reply is read as Retired.
    let mut g=Fixture::new(2);let pending=g.install();
    assert_eq!(g.read()["publication"]["phase"],"pending_adoption");
    let mut foreign=pending.clone();foreign.serial+=1;
    assert_eq!(g.h.retire_publication(&foreign),Err(STALE));assert!(g.h.held());
    g.h.retire_publication(&pending).unwrap();
    assert_eq!(g.h.publication(&pending).unwrap().phase,PublicationPhase::Retired);
    assert_eq!(g.read()["publication"]["phase"],"retired");
    assert_eq!(g.h.retire_publication(&pending),Err(STALE));
    assert!(g.h.can_close()&&g.h.can_detach());assert_eq!(g.owner.calls,0);
    assert_eq!(serde_json::to_value([PublicationPhase::PendingAdoption,PublicationPhase::Adopted,PublicationPhase::Retired]).unwrap(),json!(["pending_adoption","adopted","retired"]));
}
#[test]
fn exact_native_floor_and_unclaimed_expiry_claimed_not_timed_out(){
    let mut f=Fixture::new(1);f.ready();let w=f.draw();
    f.h.invalidate_native(&f.scope).unwrap();assert_eq!(f.h.drawn(&f.scope,w),Err(STALE));
    let w=f.draw();let now=Instant::now();let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};
    let r=f.h.offer(&f.scope,w,a.clone(),now).unwrap();
    let late=now+Duration::from_secs(3);
    assert_eq!(f.h.claim(&r,f.lease.thread,late),Err(STALE));
    assert!(f.h.expire_offer(&f.scope,late).unwrap());
    let r2=f.h.offer(&f.scope,w,a,late).unwrap();f.h.claim(&r2,f.lease.thread,late).unwrap();
    assert!(!f.h.expire_offer(&f.scope,late+Duration::from_secs(5)).unwrap());
    f.h.begin(&r2,f.lease.thread,late+Duration::from_secs(5),false).unwrap();
    f.h.retire_transaction(&r2).unwrap();assert_eq!(f.h.transaction(&r2).unwrap().effect,Some(Effect::Indeterminate));
    assert_eq!(f.read()["source_uncertain"],true);assert_eq!(f.h.detach_retired(&f.scope),Err(BUSY));assert_eq!(f.owner.calls,0);
}
#[test]
fn old_raw_abandon_source_uncertain_prevents_header_install(){
    let mut f=Fixture::new(1);let before=f.cells.view("Grid").unwrap();let cell=Cell{row:"row:0".into(),column:"i:1".into()};
    f.cells.presented("Grid",before.stamp,f.lease,&[cell.clone()]).unwrap();
    let (serial,_)=f.cells.offer("Grid",before.stamp,f.lease,cell,Gesture::Select).unwrap();
    let claim=f.cells.claim("Grid",serial,before.stamp.version(),before.stamp.source_epoch,f.lease.thread).unwrap();
    f.cells.reply("Grid",claim.claim_id,crate::owner_cell::Reply::Abandon,f.lease.thread).unwrap();
    assert!(!f.cells.window_source_certain("Grid"));
    let e=BodyStamp::from(f.cells.view("Grid").unwrap().stamp);
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected:e,header:f.owner.h.clone(),body:f.owner.patch(e)}),Err(STALE));
    assert!(!f.cells.header_only("Grid"));assert_eq!(f.owner.calls,0);
}
#[test]
fn mandatory_only_bulk_and_cap_and_protected_sort(){
    let mut h=Owner::new(1).h;
    for c in &mut h.columns{c.mandatory=true;c.visible=true}
    h.visible_order=h.columns.iter().map(|c|c.key.clone()).collect();h.validate().unwrap();
    for visible in [false,true]{assert_eq!(Action::SetEligibleVisibility{visible}.validate(&h),Err(INVALID_SCHEMA));}
    h.columns[1].sort=false;h.sort=vec![SortTerm{key:"u:1".into(),descending:false}];h.allow_multi_sort=true;
    assert_eq!(Action::SetSort{sort:vec![SortTerm{key:"i:1".into(),descending:false}]}.validate(&h),Err(INVALID_SCHEMA));
    assert!(Action::SetSort{sort:vec![h.sort[0].clone(),SortTerm{key:"i:1".into(),descending:true}]}.validate(&h).is_ok());
    let mut h=Owner::new(0).h;let proto=h.columns[2].clone();
    for i in 0..64{let mut c=proto.clone();c.key=format!("hidden:{i}");h.columns.push(c);}
    assert_eq!(Action::SetEligibleVisibility{visible:true}.validate(&h),Err(INVALID_SCHEMA));
}
#[test]
fn full_read_budget_fails_before_any_swap_even_if_raw_page_fits(){
    let mut f=Fixture::new(0);
    f.owner.h.columns[1].visible=false;f.owner.h.visible_order=vec!["i:1".into()];
    f.owner.h.source_total=4096;
    f.owner.all=(0..4096).map(|i|(format!("row:{i}"),vec!["x".repeat(4050),String::new(),String::new()])).collect();
    let old=f.cells.view("Grid").unwrap();let e=BodyStamp::from(old.stamp);let (columns,rows,sort)=f.owner.data();
    let mut candidate=f.node.clone();
    owner::Snapshot{columns,rows,selection:Selection::Clear,sort}.replace(&mut candidate,e.version).unwrap();
    assert!(crate::owner_cell_wire::check_readback_capacity(&candidate.data_nav.as_ref().unwrap().0).is_ok());
    drop(candidate);
    let prior=f.node.data_nav.as_ref().unwrap().0.clone();
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected:e,header:f.owner.h.clone(),body:f.owner.patch(e)}),Err(crate::OUT_OF_RANGE));
    assert_eq!(f.cells.view("Grid").unwrap(),old);assert!(Arc::ptr_eq(&prior,&f.node.data_nav.as_ref().unwrap().0));
    assert_eq!(f.read()["publication"],Value::Null);
}
#[test]
fn strict_wire_named_records_status_and_publication_identity(){
    let mut f=Fixture::new(1);let p=f.install();
    let bytes=serde_json::to_vec(&json!({"op":"adopt_at","publication":p})).unwrap();
    let r=wire::parse(&bytes).unwrap();assert!(!r.read_only());
    assert!(matches!(wire::dispatch(&mut f.h,r,f.lease.thread,Instant::now(),false).unwrap(),ResultWire::Status));
    let get=serde_json::to_vec(&json!({"op":"get_publication","publication":p})).unwrap();
    let r=wire::parse(&get).unwrap();assert!(r.read_only());
    let ResultWire::Read(b)=wire::dispatch(&mut f.h,r,f.lease.thread,Instant::now(),false).unwrap() else{panic!("read expected")};
    assert_eq!(serde_json::from_slice::<Value>(&b).unwrap()["publication"]["phase"],"adopted");
    let mut invented=json!({"op":"get_publication","publication":p});
    invented["publication"]["phase"]=json!("cleanup_pending");
    assert!(wire::parse(&serde_json::to_vec(&invented).unwrap()).is_err());
    for s in [
        r#"["get",{"root":"Grid","path":[]}]"#,
        r#"{"op":"get","op":"get","instance":{"root":"Grid","path":[]}}"#,
        r#"{"op":"get","instance":["Grid",[]]}"#,
        r#"{"op":"get","instance":{"root":"Grid","path":[]},"scope":null}"#,
        r#"{"op":"offer","instance":{"root":"Grid","path":[]}}"#,
    ]{assert!(wire::parse(s.as_bytes()).is_err(),"{s}")}
    let w=f.draw();let r=f.h.offer(&f.scope,w,Action::SetColumnVisible{column:"u:1".into(),visible:false},Instant::now()).unwrap();
    let mut req=json!({"op":"claim","receipt":r});req["receipt"]["action"]=json!({"kind":"move_column","moved":"i:1","order":["u:1","i:1"]});
    assert!(wire::parse(&serde_json::to_vec(&req).unwrap()).is_err());
}
fn sync_raw_view(f:&mut Fixture){
    let v=f.cells.view("Grid").unwrap();let spec=Arc::make_mut(&mut f.node.data_nav.as_mut().unwrap().0);
    spec.owner_version=Some(v.stamp.version());spec.owner_cell=Some(Arc::new(v));
}
#[test]
fn actual_raw_detach_remount_scope_and_document_epoch_deny_same_body_triple(){
    // Even a valid current node/readback after raw detach has the old body
    // version/data/source triple, but no live native lease.
    let mut f=Fixture::new(1);let expected=BodyStamp::from(f.cells.view("Grid").unwrap().stamp);
    f.cells.detach_native("Grid",f.lease.session,f.lease.attachment).unwrap();sync_raw_view(&mut f);
    assert_eq!(BodyStamp::from(f.cells.view("Grid").unwrap().stamp),expected);
    let spec=f.node.data_nav.as_ref().unwrap().0.clone();
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected,header:f.owner.h.clone(),body:f.owner.patch(expected)}),Err(STALE));
    assert!(Arc::ptr_eq(&spec,&f.node.data_nav.as_ref().unwrap().0));
    // Actual new native attachment in the raw Book still has the same body
    // triple; the originally issued header scope cannot authorize it.
    let next=NativeLease{session:f.lease.session+1,attachment:f.lease.attachment+1,..f.lease};
    f.cells.native_scope("Grid",next).unwrap();sync_raw_view(&mut f);
    assert_eq!(BodyStamp::from(f.cells.view("Grid").unwrap().stamp),expected);
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected,header:f.owner.h.clone(),body:f.owner.patch(expected)}),Err(STALE));
    let mut f=Fixture::new(1);let expected=BodyStamp::from(f.cells.view("Grid").unwrap().stamp);
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,2,PairRequest::Install{scope:f.scope.clone(),expected,header:f.owner.h.clone(),body:f.owner.patch(expected)}),Err(STALE));
    let changed=NativeLease{scope_epoch:f.lease.scope_epoch+1,..f.lease};
    f.cells.native_scope("Grid",changed).unwrap();sync_raw_view(&mut f);
    assert_eq!(BodyStamp::from(f.cells.view("Grid").unwrap().stamp),expected);
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected,header:f.owner.h.clone(),body:f.owner.patch(expected)}),Err(STALE));
    assert_eq!(f.read()["publication"],Value::Null);
}
#[test]
fn committed_owner_then_native_detach_keeps_known_effect_no_pair_swap(){
    let mut f=Fixture::new(1);f.ready();
    let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};let r=f.begin(a.clone());
    f.owner.apply(&a);f.h.mark_effect(&r,Effect::Committed).unwrap();
    f.cells.detach_native("Grid",f.lease.session,f.lease.attachment).unwrap();sync_raw_view(&mut f);
    assert_eq!(BodyStamp::from(f.cells.view("Grid").unwrap().stamp),r.expected.body);
    let before=f.read();let spec=f.node.data_nav.as_ref().unwrap().0.clone();
    assert_eq!(f.publish(&r),Err(STALE));assert_eq!(f.read(),before);
    assert!(Arc::ptr_eq(&spec,&f.node.data_nav.as_ref().unwrap().0));
    f.h.retire_transaction(&r).unwrap();assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Committed));
    assert_eq!(f.h.transaction(&r).unwrap().view,Some(ViewResult::Retired));assert_eq!(f.owner.calls,1);
}
#[test]
fn exact_changed_facet_epochs_and_no_choice_only_commit(){
    for (action,which) in [
        (Action::SetColumnVisible{column:"u:1".into(),visible:false},0),
        (Action::SetSort{sort:vec![SortTerm{key:"i:1".into(),descending:true}]},1),
        (Action::ApplyPreset{preset:"preset:layout".into()},2),
        (Action::SetColumnVisible{column:"u:1".into(),visible:false},3),
    ]{
        let mut f=Fixture::new(2);f.ready();let r=f.begin(action.clone());
        let old=f.owner.h.stamp;f.owner.apply(&action);f.h.mark_effect(&r,Effect::Committed).unwrap();
        match which{
            0=>{f.owner.h.stamp.columns=old.columns;f.owner.h.stamp.choices+=1;}
            1=>{f.owner.h.stamp.order=old.order;f.owner.h.stamp.filters+=1;}
            2=>{f.owner.h.stamp.columns=old.columns;f.owner.h.stamp.choices+=1;}
            _=>{f.owner.h.owner_summary="other applied filter".into();}
        }
        let before=f.read();let v=f.cells.view("Grid").unwrap();let s=f.node.data_nav.as_ref().unwrap().0.clone();
        assert_eq!(f.publish(&r),Err(STALE));assert_eq!(f.read(),before);
        assert_eq!(f.cells.view("Grid").unwrap(),v);assert!(Arc::ptr_eq(&s,&f.node.data_nav.as_ref().unwrap().0));
        f.h.retire_transaction(&r).unwrap();assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Committed));assert_eq!(f.owner.calls,1);
    }
}
#[test]
fn exact_unchanged_reply_vs_unapplied_direct_visibility(){
    let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};
    let mut f=Fixture::new(2);f.ready();let r=f.begin(a.clone());
    // Owner explicitly reports unchanged; same committed full pair. Transport
    // version can advance, no changed visibility or false committed source.
    f.owner.calls+=1;f.h.mark_effect(&r,Effect::Unchanged).unwrap();
    f.publish(&r).unwrap();let actual=f.actual();f.h.adopted(&r,actual).unwrap();
    f.h.finish(&r,Effect::Unchanged,ViewResult::Published).unwrap();
    assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Unchanged));
    f.draw();let r=f.begin(a);f.owner.calls+=1;
    // Actual owner changed another column but left requested u:1 visible.
    f.owner.h.columns[0].visible=false;f.owner.h.visible_order=vec!["u:1".into()];f.owner.h.stamp.columns+=1;
    f.h.mark_effect(&r,Effect::Committed).unwrap();let before=f.read();
    assert_eq!(f.publish(&r),Err(STALE));assert_eq!(f.read(),before);
    f.h.retire_transaction(&r).unwrap();assert_eq!(f.owner.calls,2);
}
#[test]
fn meaningful_new_edge_preserves_unack_terminal_and_idempotent_ack_until_new_claim(){
    let mut f=Fixture::new(1);f.ready();let w=f.draw();let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};
    let at=Instant::now();let old=f.h.offer(&f.scope,w,a.clone(),at).unwrap();
    assert!(!f.h.retire_native_pending(f.lease.session+1,f.lease.attachment,f.lease.thread));
    assert_eq!(f.h.transaction(&old).unwrap().phase,Phase::Offered);
    assert!(f.h.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
    assert_eq!(f.h.claim(&old,f.lease.thread,at),Err(STALE));
    assert_eq!(f.h.finish(&old,Effect::Committed,ViewResult::Current),Err(STALE));
    f.h.finish(&old,Effect::Rejected,ViewResult::Current).unwrap();
    let newer=f.h.offer(&f.scope,w,a.clone(),at+Duration::from_millis(1)).unwrap();
    assert_eq!(f.h.transaction(&old).unwrap().phase,Phase::Terminal);
    f.h.finish(&old,Effect::Rejected,ViewResult::Current).unwrap(); // lost ack: exact duplicate, no effect
    assert!(f.h.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
    assert_eq!(f.h.transaction(&newer).unwrap().effect,Some(Effect::Rejected));
    let latest=f.h.offer(&f.scope,w,a,at+Duration::from_millis(2)).unwrap();
    assert_eq!(f.h.transaction(&old).unwrap().view,Some(ViewResult::Current));
    assert_eq!(f.h.transaction(&newer).unwrap().view,Some(ViewResult::Current));
    f.h.claim(&latest,f.lease.thread,at+Duration::from_millis(2)).unwrap();
    assert!(f.h.transaction(&old).is_none());
    assert_eq!(f.h.transaction(&newer).unwrap().phase,Phase::Terminal);
    assert_eq!(f.h.finish(&old,Effect::Rejected,ViewResult::Current),Err(STALE));
    let mut foreign=newer.clone();foreign.serial+=100;
    assert_eq!(f.h.finish(&foreign,Effect::Rejected,ViewResult::Current),Err(STALE));
    f.h.finish(&newer,Effect::Rejected,ViewResult::Current).unwrap();
    f.h.finish(&newer,Effect::Rejected,ViewResult::Current).unwrap();
    f.h.begin(&latest,f.lease.thread,at+Duration::from_millis(2),false).unwrap();
    assert!(!f.h.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
    assert_eq!(f.h.transaction(&latest).unwrap().phase,Phase::Executing);
    assert_eq!(f.owner.calls,0)
}
#[test]
fn ignored_offer_terminal_bound_recovers_only_exact_no_effect_ack(){
    let mut f=Fixture::new(1);f.ready();let w=f.draw();let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};
    let at=Instant::now();let before=f.actual();let mut ignored=Vec::new();
    // Real Book offer/retirement/decline model, no renderer or physical input.
    for i in 0..16{
        let r=f.h.offer(&f.scope,w,a.clone(),at+Duration::from_millis(i)).unwrap();
        assert!(f.h.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
        ignored.push(r)
    }
    assert_eq!(f.read()["enabled"],false);
    assert_eq!(f.h.offer(&f.scope,w,a.clone(),at+Duration::from_millis(17)),Err(BUSY));
    for r in &ignored{assert_eq!(f.h.transaction(r).unwrap().effect,Some(Effect::Rejected));}
    for r in &ignored{
        assert_eq!(f.h.finish(r,Effect::Indeterminate,ViewResult::Current),Err(STALE));
        f.h.finish(r,Effect::Rejected,ViewResult::Current).unwrap();
        f.h.finish(r,Effect::Rejected,ViewResult::Current).unwrap(); // same exact receipt only
    }
    assert_eq!(f.actual(),before);assert_eq!(f.owner.calls,0);assert_eq!(f.read()["enabled"],false);
    let w=f.draw();assert_eq!(f.read()["enabled"],true);
    let r=f.h.offer(&f.scope,w,a,at+Duration::from_millis(18)).unwrap();
    f.h.decline(&r).unwrap();
    f.h.retire_at(&f.scope,before).unwrap();
    assert!(!f.h.can_close()&&!f.h.can_detach());
    f.h.finish(&r,Effect::Rejected,ViewResult::Current).unwrap();
    assert!(f.h.can_close()&&f.h.can_detach());
    assert_eq!(f.actual(),before);assert_eq!(f.owner.calls,0)
}
#[test]
fn cleanup_pending_and_indeterminate_never_acknowledge_as_definite(){
    let mut f=Fixture::new(1);f.ready();let r=f.begin(Action::SetColumnVisible{column:"u:1".into(),visible:false});
    f.h.mark_effect(&r,Effect::Indeterminate).unwrap();
    f.h.finish(&r,Effect::Indeterminate,ViewResult::CleanupPending).unwrap();
    assert_eq!(f.h.transaction(&r).unwrap().phase,Phase::CleanupPending);
    assert_eq!(f.read()["transaction"]["phase"],"cleanup_pending");
    assert_eq!(f.read()["transaction"]["view"],"cleanup_pending");
    assert_eq!(f.h.finish(&r,Effect::Rejected,ViewResult::Current),Err(STALE));
    f.h.retire_transaction(&r).unwrap();
    assert_eq!(f.h.finish(&r,Effect::Indeterminate,ViewResult::Retired),Err(STALE));
    assert!(!f.h.can_close()&&!f.h.can_detach());
    assert_eq!(f.owner.calls,0)
}

#[test]
fn undelivered_current_or_archived_cleanup_never_replaces_explicit_ack_tombstone(){
    let mut f=Fixture::new(1);f.ready();let w=f.draw();
    let a=Action::SetColumnVisible{column:"u:1".into(),visible:false};let at=Instant::now();
    let old=f.h.offer(&f.scope,w,a.clone(),at).unwrap();
    f.h.decline(&old).unwrap();f.h.finish(&old,Effect::Rejected,ViewResult::Current).unwrap();
    let failed=f.h.offer(&f.scope,w,a.clone(),at+Duration::from_millis(1)).unwrap();
    assert_eq!(f.h.reject_undelivered(&failed),Ok(false));
    assert_eq!(f.h.transaction(&old).unwrap().phase,Phase::Terminal);
    f.h.finish(&old,Effect::Rejected,ViewResult::Current).unwrap();
    let archived=f.h.offer(&f.scope,w,a.clone(),at+Duration::from_millis(2)).unwrap();
    assert!(f.h.retire_native_pending(f.lease.session,f.lease.attachment,f.lease.thread));
    let next=f.h.offer(&f.scope,w,a,at+Duration::from_millis(3)).unwrap();
    assert_eq!(f.h.reject_undelivered(&archived),Ok(false));
    assert!(f.h.transaction(&archived).is_none());
    assert_eq!(f.h.transaction(&old).unwrap().effect,Some(Effect::Rejected));
    f.h.finish(&old,Effect::Rejected,ViewResult::Current).unwrap();
    assert_eq!(f.h.transaction(&next).unwrap().phase,Phase::Offered);
    f.h.claim(&next,f.lease.thread,at+Duration::from_millis(3)).unwrap();
    assert_eq!(f.h.reject_undelivered(&next),Err(STALE));
    assert!(f.h.transaction(&old).is_none()); // only actual Claim retires explicit tombstone
    assert_eq!(f.owner.calls,0)
}

fn b1_policy()->FilterPolicy{
    FilterPolicy{editor:FilterEditor::Text,operators:vec![FilterOperator::Equal,FilterOperator::NotEqual,FilterOperator::Contains,FilterOperator::Blanks,FilterOperator::NonBlanks],
        value_kinds:vec![FilterValueKind::Null,FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,delay_ms:200,empty_policy:FilterEmpty::Literal}
}
fn b1_enable(h:&mut Header){
    h.inline_filter_profile=Some(FilterProfile::B1);
    for c in &mut h.columns{
        c.inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Absent,policy:Some(b1_policy())});
    }
    h.validate().unwrap();
}
fn b1_criterion(k:&str,value:&str)->FilterCriterion{
    FilterCriterion{paged_selection:None,selection:None,column:k.into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:value.into()}]}
}
fn b1_apply(k:&str,value:&str)->Action{Action::ApplyFilter{column:k.into(),criterion:b1_criterion(k,value)}}
fn b1_set(h:&mut Header,criterion:FilterCriterion){
    let c=h.columns.iter_mut().find(|c|c.key==criterion.column).unwrap();
    c.filter_active=true;c.filter_summary="Typed owner criterion".into();
    c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
}
fn b1_clear(h:&mut Header,key:&str){
    let c=h.columns.iter_mut().find(|c|c.key==key).unwrap();c.filter_active=false;c.filter_summary.clear();
    c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Absent;
}
#[test]
fn b1_strict_typed_scalar_action_and_projection_wire(){
    use crate::owner_cell_wire::Object;
    let vals=[
        json!({"kind":"text","value":"я🚀"}),json!({"kind":"text","value":""}),
        json!({"kind":"boolean","value":true}),json!({"kind":"boolean","value":false}),json!({"kind":"null"}),
        json!({"kind":"signed","value":"-9223372036854775808"}),json!({"kind":"signed","value":"9223372036854775807"}),
        json!({"kind":"unsigned","value":"18446744073709551615"}),json!({"kind":"unsigned","value":"0"}),
        json!({"kind":"decimal","value":"-0.000"}),json!({"kind":"decimal","value":"123.456789012345678901234567890"}),
        json!({"kind":"date","value":"2000-02-29"}),json!({"kind":"date","value":"0001-01-01"})];
    for value in vals{
        let a=json!({"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[value]}});
        let actual:Action=serde_json::from_value(a.clone()).unwrap();assert_eq!(serde_json::to_value(&actual).unwrap(),a);
    }
    for value in [
        json!({"kind":"signed","value":"9223372036854775808"}),json!({"kind":"signed","value":"-9223372036854775809"}),
        json!({"kind":"unsigned","value":"18446744073709551616"}),json!({"kind":"unsigned","value":"-1"}),
        json!({"kind":"signed","value":1}),json!({"kind":"signed","value":"+1"}),json!({"kind":"signed","value":"01"}),
        json!({"kind":"signed","value":"-0"}),json!({"kind":"unsigned","value":"00"}),
        json!({"kind":"decimal","value":"01.2"}),json!({"kind":"decimal","value":"1."}),json!({"kind":"decimal","value":"1e2"}),
        json!({"kind":"decimal","value":"9".repeat(129)}),json!({"kind":"date","value":"1900-02-29"}),
        json!({"kind":"date","value":"2024-02-30"}),json!({"kind":"date","value":"0000-01-01"}),
        json!({"kind":"boolean","value":"true"}),json!({"kind":"null","value":null}),json!({"kind":"text","value":null}),
        json!({"kind":"binary64","value":"1"}),json!({"kind":"owner_token","value":"x"}),json!({"kind":"text","value":"🚀".repeat(2049)}),
        json!({"kind":"null","extra":true}),
    ]{
        let a=json!({"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[value]}});
        assert!(serde_json::from_value::<Action>(a).is_err(),"{value}");
    }
    for s in [
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"u:1","operator":"equal","values":[{"kind":"text","value":"x"}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"between","values":[{"kind":"text","value":"x"}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[{"kind":"null"},{"kind":"null"}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"contains","values":[{"kind":"null"}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"greater","values":[{"kind":"boolean","value":false}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[{"kind":"text","kind":"text","value":"x"}]}}"#,
        r#"{"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"equal","values":[{"kind":"text","value":"x","value":"y"}]}}"#,
        r#"{"kind":"clear_filter","column":"i:1","criterion":null}"#,
        r#"{"kind":"clear_filter","column":"i:1","visible":false}"#,
    ]{assert!(serde_json::from_str::<Action>(s).is_err(),"{s}")}
    let blank=json!({"kind":"apply_filter","column":"i:1","criterion":{"column":"i:1","operator":"blanks","values":[]}});
    assert!(serde_json::from_value::<Action>(blank).is_ok());
    let old=Owner::new(1).h;let old_wire=serde_json::to_value(&old).unwrap();
    assert!(old_wire.get("inline_filter_profile").is_none()&&old_wire["columns"][0].get("inline_filter").is_none());
    let Object(back)=serde_json::from_value::<Object<Header>>(old_wire.clone()).unwrap();assert_eq!(back,old);
    let mut h=old.clone();b1_enable(&mut h);let b1=serde_json::to_value(&h).unwrap();
    let Object(back)=serde_json::from_value::<Object<Header>>(b1.clone()).unwrap();back.validate().unwrap();assert_eq!(back,h);
    for which in 0..7{
        let mut bad=b1.clone();
        match which{
            0=>{bad["inline_filter_profile"]=Value::Null;}
            1=>{bad["columns"][0].as_object_mut().unwrap().remove("inline_filter");}
            2=>{bad.as_object_mut().unwrap().remove("inline_filter_profile");}
            3=>{bad["columns"][0]["inline_filter"]["policy"]=Value::Null;}
            4=>{bad["columns"][0]["filter_active"]=json!(true);}
            5=>{bad["columns"][0]["inline_filter"]["committed"]=json!({"kind":"opaque"});bad["columns"][0]["filter_active"]=json!(true);}
            _=>{bad["columns"][0]["inline_filter"]["committed"]=json!({"kind":"exact","criterion":b1_criterion("u:1","x")});bad["columns"][0]["filter_active"]=json!(true);}
        }
        assert!(serde_json::from_value::<Object<Header>>(bad).map_or(true,|x|x.0.validate().is_err()));
    }
}
#[test]
fn b1_policy_and_exact_visible_action_authority(){
    let legacy=Owner::new(1).h;let apply=b1_apply("i:1","");let clear=Action::ClearFilter{column:"i:1".into()};
    assert_eq!(apply.validate(&legacy),Err(UNSUPPORTED));assert_eq!(clear.validate(&legacy),Err(UNSUPPORTED));
    let mut h=legacy;b1_enable(&mut h);assert!(apply.validate(&h).is_ok());assert!(clear.validate(&h).is_err());
    assert!(b1_apply("opaque-c","x").validate(&h).is_err()); // actual hidden key
    assert!(Action::ClearFilter{column:"opaque-c".into()}.validate(&h).is_err());
    let c=&mut h.columns[0];let p=c.inline_filter.as_mut().unwrap();let orig=p.policy.clone().unwrap();
    for bad in [
        FilterPolicy{delay_ms:0,..orig.clone()},FilterPolicy{entry_mode:FilterEntry::Immediate,..orig.clone()},
        FilterPolicy{operators:vec![FilterOperator::Equal,FilterOperator::Equal],..orig.clone()},
        FilterPolicy{operators:vec![FilterOperator::Contains,FilterOperator::Equal],..orig.clone()},
        FilterPolicy{editor:FilterEditor::Signed,..orig.clone()},
        FilterPolicy{value_kinds:vec![FilterValueKind::Text,FilterValueKind::Signed],..orig.clone()},
    ]{assert!(bad.validate(true).is_err())}
    let raw=FilterPolicy{editor:FilterEditor::OwnerRaw,operators:vec![FilterOperator::OwnerRaw],value_kinds:vec![FilterValueKind::Text],
        entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Literal};
    assert!(raw.validate(false).is_ok());assert!(FilterPolicy{value_kinds:vec![FilterValueKind::Null,FilterValueKind::Text],..raw.clone()}.validate(false).is_err());
    let numeric=FilterPolicy{editor:FilterEditor::Unsigned,operators:vec![FilterOperator::Equal,FilterOperator::GreaterEqual],
        value_kinds:vec![FilterValueKind::Unsigned],entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Clear};
    assert!(numeric.validate(true).is_ok());assert!(numeric.validate(false).is_err());
    p.policy=Some(FilterPolicy{empty_policy:FilterEmpty::Clear,..orig.clone()});
    assert!(apply.validate(&h).is_err());assert!(b1_apply("i:1","x").validate(&h).is_ok());
    let c=&mut h.columns[0];c.filter_active=true;c.filter_summary="Owner expression".into();
    let p=c.inline_filter.as_mut().unwrap();p.committed=FilterCommitted::Opaque;
    h.validate().unwrap();assert!(b1_apply("i:1","x").validate(&h).is_err());assert!(clear.validate(&h).is_ok());
    h.columns[0].inline_filter.as_mut().unwrap().policy=None;h.validate().unwrap();assert!(clear.validate(&h).is_ok());
    h.columns[0].inline_filter.as_mut().unwrap().clear_allowed=false;assert!(clear.validate(&h).is_err());
}
#[test]
fn b1_exact_filter_commit_empty_body_unchanged_and_clear_atomic(){
    let mut f=Fixture::new(3);b1_enable(&mut f.owner.h);f.ready();let old=f.actual();
    let original=f.owner.all.clone();let apply=b1_apply("i:1","missing");let r=f.begin(apply.clone());
    f.owner.calls+=1;b1_set(&mut f.owner.h,b1_criterion("i:1","missing"));
    f.owner.h.stamp.filters+=1;f.owner.h.stamp.choices+=1;f.owner.h.owner_summary="Filtered".into();
    f.owner.all.clear();f.owner.h.source_total=0;
    f.h.mark_effect(&r,Effect::Committed).unwrap();f.publish(&r).unwrap();f.complete(&r);
    let empty=f.actual();assert!(empty.body.successor(old.body));assert_eq!(empty.header.source,old.header.source);
    assert_eq!((empty.header.columns,empty.header.order),(old.header.columns,old.header.order));
    assert_eq!(empty.header.filters,old.header.filters+1);assert_eq!(f.read()["header"]["source_total"],0);
    assert_eq!(f.read()["body_value"]["snapshot"]["rows"],json!([]));
    assert_eq!(f.read()["body_value"]["snapshot"]["columns"].as_array().unwrap().len(),2);
    assert_eq!(f.read()["header"]["columns"][0]["inline_filter"]["committed"],json!({"kind":"exact","criterion":b1_criterion("i:1","missing")}));
    assert_eq!(f.owner.calls,1);
    // Same value can be deliberately submitted; actual owner Unchanged and
    // exact old content, not a second committed filter or guessed epoch.
    let r=f.begin(apply);f.owner.calls+=1;f.h.mark_effect(&r,Effect::Unchanged).unwrap();f.publish(&r).unwrap();
    let same=f.actual();assert_eq!(same.header,empty.header);assert!(same.body.successor(empty.body));
    f.h.adopted(&r,same).unwrap();f.h.finish(&r,Effect::Unchanged,ViewResult::Published).unwrap();f.draw();
    let clear=Action::ClearFilter{column:"i:1".into()};let r=f.begin(clear.clone());f.owner.calls+=1;
    b1_clear(&mut f.owner.h,"i:1");f.owner.h.stamp.filters+=1;f.owner.h.owner_summary.clear();
    f.owner.all=original;f.owner.h.source_total=3;f.h.mark_effect(&r,Effect::Committed).unwrap();f.publish(&r).unwrap();f.complete(&r);
    let restored=f.actual();assert!(restored.body.successor(same.body));assert_eq!(restored.header.filters,empty.header.filters+1);
    assert_eq!(f.read()["body_value"]["snapshot"]["rows"].as_array().unwrap().len(),3);
    assert_eq!(f.read()["header"]["columns"][0]["inline_filter"]["committed"],json!({"kind":"absent"}));
    assert!(clear.validate(&f.owner.h).is_err());assert_eq!(f.owner.calls,3);
}
#[test]
fn b1_committed_filter_mismatch_preserves_pair_and_known_effect(){
    for which in 0..8{
        let mut f=Fixture::new(2);b1_enable(&mut f.owner.h);f.ready();let r=f.begin(b1_apply("i:1","x"));
        f.owner.calls+=1;b1_set(&mut f.owner.h,b1_criterion("i:1","x"));f.owner.h.stamp.filters+=1;
        match which{
            0=>b1_set(&mut f.owner.h,b1_criterion("i:1","wrong")),
            1=>b1_clear(&mut f.owner.h,"i:1"),
            2=>f.owner.h.stamp.filters-=1,
            3=>b1_set(&mut f.owner.h,b1_criterion("u:1","other")),
            4=>f.owner.h.stamp.columns+=1,
            5=>f.owner.h.stamp.order+=1,
            6=>{f.owner.h.columns[0].inline_filter.as_mut().unwrap().clear_allowed=false;f.owner.h.stamp.columns+=1;},
            _=>f.owner.h.source_total=1, // visible complete actual body still has 2
        }
        f.h.mark_effect(&r,Effect::Committed).unwrap();let before=f.read();let raw=f.cells.view("Grid").unwrap();
        let spec=f.node.data_nav.as_ref().unwrap().0.clone();
        assert_eq!(f.publish(&r),Err(if which==7{INVALID_SCHEMA}else{STALE}));
        assert_eq!(f.read(),before);assert_eq!(f.cells.view("Grid").unwrap(),raw);assert!(Arc::ptr_eq(&spec,&f.node.data_nav.as_ref().unwrap().0));
        f.h.retire_transaction(&r).unwrap();assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Committed));assert_eq!(f.owner.calls,1);
    }
}
#[test]
fn b1_count_only_refresh_and_profile_switch_are_independent(){
    let mut f=Fixture::new(3);b1_enable(&mut f.owner.h);f.ready();let old=f.actual();
    f.owner.all.pop();f.owner.h.source_total=2; // real data refresh; no filter/policy change
    owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{scope:f.scope.clone(),expected:old,header:f.owner.h.clone(),body:f.owner.patch(old.body)}).unwrap();
    let p=f.publication();f.h.adopt_at(&p).unwrap();f.draw();let next=f.actual();
    assert_eq!(next.header,old.header);assert!(next.body.successor(old.body));assert_eq!(f.read()["header"]["source_total"],2);
    let mut wrong=f.owner.h.clone();wrong.inline_filter_profile=None;for c in &mut wrong.columns{c.inline_filter=None}wrong.stamp.columns+=1;
    let before=f.read();assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{scope:f.scope.clone(),expected:next,header:wrong,body:f.owner.patch(next.body)}),Err(STALE));
    assert_eq!(f.read(),before);
    // A policy-only refresh without its independent columns epoch is stale.
    let mut wrong=f.owner.h.clone();wrong.columns[0].inline_filter.as_mut().unwrap().policy.as_mut().unwrap().delay_ms=300;
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{scope:f.scope.clone(),expected:next,header:wrong,body:f.owner.patch(next.body)}),Err(STALE));
    assert_eq!(f.read(),before);
}
#[test]
fn b1_complete_typed_header_and_full_pair_budget_preflight(){
    let mut h=Owner::new(0).h;b1_enable(&mut h);
    let proto=h.columns[2].clone();
    while h.columns.len()<256{let mut c=proto.clone();c.key=format!("hidden:{}",h.columns.len());h.columns.push(c)}
    for c in &mut h.columns{c.filter_active=true;c.filter_summary="x".into();c.inline_filter.as_mut().unwrap().committed=
        FilterCommitted::Exact{criterion:b1_criterion(&c.key,&"x".repeat(4096))};}
    assert_eq!(h.validate(),Err(crate::OUT_OF_RANGE)); // full typed operand text counts, not just captions
    let mut f=Fixture::new(0);b1_enable(&mut f.owner.h);
    f.owner.h.columns[1].visible=false;f.owner.h.visible_order=vec!["i:1".into()];
    b1_set(&mut f.owner.h,b1_criterion("i:1",&"".repeat(4096)));
    f.owner.h.source_total=4096;
    f.owner.all=(0..4096).map(|i|(format!("row:{i}"),vec!["x".repeat(4050),String::new(),String::new()])).collect();
    let raw=f.cells.view("Grid").unwrap();let expected=BodyStamp::from(raw.stamp);let (columns,rows,sort)=f.owner.data();
    let mut candidate=f.node.clone();owner::Snapshot{columns,rows,selection:Selection::Clear,sort}.replace(&mut candidate,expected.version).unwrap();
    assert!(crate::owner_cell_wire::check_readback_capacity(&candidate.data_nav.as_ref().unwrap().0).is_ok());drop(candidate);
    let prior=f.node.data_nav.as_ref().unwrap().0.clone();
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Install{scope:f.scope.clone(),expected,header:f.owner.h.clone(),body:f.owner.patch(expected)}),Err(crate::OUT_OF_RANGE));
    assert_eq!(f.cells.view("Grid").unwrap(),raw);assert!(Arc::ptr_eq(&prior,&f.node.data_nav.as_ref().unwrap().0));
    assert_eq!(f.read()["publication"],Value::Null);
}

#[test]
fn b1_unchanged_different_apply_or_active_clear_is_not_success(){
    for action in [b1_apply("i:1","new"),Action::ClearFilter{column:"i:1".into()}]{
        let mut f=Fixture::new(2);b1_enable(&mut f.owner.h);
        b1_set(&mut f.owner.h,b1_criterion("i:1","prior"));f.ready();
        let r=f.begin(action);f.owner.calls+=1;f.h.mark_effect(&r,Effect::Unchanged).unwrap();
        let before=f.read();let raw=f.cells.view("Grid").unwrap();let spec=f.node.data_nav.as_ref().unwrap().0.clone();
        assert_eq!(f.publish(&r),Err(STALE));
        assert_eq!(f.read(),before);assert_eq!(f.cells.view("Grid").unwrap(),raw);assert!(Arc::ptr_eq(&spec,&f.node.data_nav.as_ref().unwrap().0));
        f.h.retire_transaction(&r).unwrap();assert_eq!(f.h.transaction(&r).unwrap().effect,Some(Effect::Unchanged));assert_eq!(f.owner.calls,1);
    }
}

#[test]
fn b1_opaque_clear_only_exact_owner_transition_without_editor(){
    let mut f=Fixture::new(1);b1_enable(&mut f.owner.h);
    let c=&mut f.owner.h.columns[0];c.filter_active=true;c.filter_summary="Owner expression".into();
    c.inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Opaque,policy:None});
    f.ready();let old=f.actual();
    assert!(b1_apply("i:1","text").validate(&f.owner.h).is_err());
    let r=f.begin(Action::ClearFilter{column:"i:1".into()});f.owner.calls+=1;
    b1_clear(&mut f.owner.h,"i:1");f.owner.h.stamp.filters+=1;
    f.h.mark_effect(&r,Effect::Committed).unwrap();f.publish(&r).unwrap();f.complete(&r);
    let next=f.actual();assert!(next.body.successor(old.body));assert_eq!(next.header.filters,old.header.filters+1);
    assert_eq!(f.read()["header"]["columns"][0]["inline_filter"],json!({"clear_allowed":true,"committed":{"kind":"absent"}}));
    assert_eq!(f.owner.calls,1);
}

fn b2a_picker()->DatePicker{
    DatePicker{locale:Some("ru-RU".into()),min:Some("2024-02-01".into()),max:Some("2024-03-31".into()),
        today:Some("2024-02-29".into()),show_today:true}
}
fn b2a_policy()->FilterPolicy{
    FilterPolicy{editor:FilterEditor::Date,operators:vec![FilterOperator::Equal,FilterOperator::NotEqual,
        FilterOperator::Less,FilterOperator::GreaterEqual,FilterOperator::Blanks,FilterOperator::NonBlanks],
        value_kinds:vec![FilterValueKind::Null,FilterValueKind::Date],entry_mode:FilterEntry::OwnerDelayed,
        delay_ms:200,empty_policy:FilterEmpty::Clear}
}
fn b2a_enable(h:&mut Header){
    b1_enable(h);
    let p=h.columns.iter_mut().find(|c|c.key=="i:1").unwrap().inline_filter.as_mut().unwrap();
    p.policy=Some(b2a_policy());p.date_picker=Some(b2a_picker());h.validate().unwrap();
}
fn b2a_date(day:&str)->FilterCriterion{
    FilterCriterion{paged_selection:None,selection:None,column:"i:1".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Date{value:day.into()}]}
}
#[test]
fn b2a_date_picker_strict_metadata_locale_and_legacy_omission(){
    use crate::owner_cell_wire::Object;
    let mut f=Fixture::new(1);b2a_enable(&mut f.owner.h);
    let p=f.owner.h.column("i:1").unwrap().inline_filter.as_ref().unwrap();
    let wire=serde_json::to_value(p).unwrap();let Object(decoded)=serde_json::from_value::<Object<FilterProjection>>(wire.clone()).unwrap();
    assert_eq!(decoded,*p);let mut n=0;decoded.validate("i:1",false,"",&mut n).unwrap();assert_eq!(n,35);
    assert_eq!(decoded.date_picker.as_ref().unwrap().today_allowed(),Some("2024-02-29"));
    let admitted=|v:Value|serde_json::from_value::<Object<FilterProjection>>(v).ok().is_some_and(|Object(p)|{
        let mut total=0;p.validate("i:1",false,"",&mut total).is_ok()
    });
    for field in ["date_picker","locale","min","max","today","show_today"]{
        let mut bad=wire.clone();
        if field=="date_picker"{bad[field]=Value::Null;}else{bad["date_picker"][field]=Value::Null;}
        assert!(!admitted(bad),"present null {field} must deny");
    }
    for (field,value) in [("locale",json!("ru_RU")),("locale",json!("e")),("locale",json!("en--US")),
        ("min",json!("2024-02-30")),("max",json!("2024-01-01")),("today",json!("1900-02-29")),
        ("bogus",json!(true)),("show_today",json!(1))]{
        let mut bad=wire.clone();bad["date_picker"][field]=value;assert!(!admitted(bad),"invalid {field}");
    }
    let mut missing=wire.clone();missing["date_picker"].as_object_mut().unwrap().remove("show_today");assert!(!admitted(missing));
    let mut none=wire.clone();none.as_object_mut().unwrap().remove("policy");assert!(!admitted(none));
    let mut wrong=wire.clone();wrong["policy"]=serde_json::to_value(b1_policy()).unwrap();assert!(!admitted(wrong));
    let mut blank=wire.clone();blank["policy"]["operators"]=json!(["blanks","non_blanks"]);blank["policy"]["value_kinds"]=json!(["date"]);
    assert!(!admitted(blank));
    let raw=serde_json::to_string(&wire).unwrap().replace(r#""show_today":true"#,r#""show_today":true,"show_today":false"#);
    assert!(serde_json::from_str::<Object<FilterProjection>>(&raw).is_err());
    for mode in [FilterEntry::Explicit,FilterEntry::Immediate,FilterEntry::OwnerDelayed]{
        let mut q=decoded.clone();let policy=q.policy.as_mut().unwrap();policy.entry_mode=mode;
        policy.delay_ms=if mode==FilterEntry::OwnerDelayed{200}else{0};let mut total=0;q.validate("i:1",false,"",&mut total).unwrap();
    }
    let mut legacy=wire;legacy.as_object_mut().unwrap().remove("date_picker");
    let Object(old)=serde_json::from_value::<Object<FilterProjection>>(legacy.clone()).unwrap();
    assert!(old.date_picker.is_none());assert_eq!(serde_json::to_value(old).unwrap(),legacy);
}
#[test]
fn b2a_picker_only_date_bounds_owner_today_and_clear_only_states(){
    let mut f=Fixture::new(2);b2a_enable(&mut f.owner.h);
    let picker=b2a_picker();
    assert!(picker.permits("2024-02-01")&&picker.permits("2024-03-31")&&!picker.permits("2024-04-01")&&!picker.permits("2024-02-30"));
    for day in [None,Some("2024-04-01"),Some("2024-01-31")]{
        let mut q=picker.clone();q.today=day.map(str::to_owned);assert!(q.today_allowed().is_none());
    }
    let mut q=picker.clone();q.show_today=false;assert!(q.today_allowed().is_none());
    let date_action=|day|Action::ApplyFilter{column:"i:1".into(),criterion:b2a_date(day)};
    assert!(date_action("2024-02-01").validate(&f.owner.h).is_ok());
    assert_eq!(date_action("2024-04-01").validate(&f.owner.h),Err(OUT_OF_RANGE));
    let null=FilterCriterion{paged_selection:None,selection:None,column:"i:1".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Null]};
    let blank=FilterCriterion{paged_selection:None,selection:None,column:"i:1".into(),operator:FilterOperator::Blanks,values:vec![]};
    for criterion in [&null,&blank]{
        assert!(Action::ApplyFilter{column:"i:1".into(),criterion:criterion.clone()}.validate(&f.owner.h).is_err());
    }
    // Existing out-of-range date is authoritative: readback exact and can
    // pick a new in-range date, but cannot re-apply the old invalid day.
    b1_set(&mut f.owner.h,b2a_date("2000-01-01"));f.owner.h.validate().unwrap();
    let p=f.owner.h.column("i:1").unwrap().inline_filter.as_ref().unwrap();assert!(picker.can_open(&p.committed));
    assert!(date_action("2024-02-29").validate(&f.owner.h).is_ok());
    assert_eq!(date_action("2000-01-01").validate(&f.owner.h),Err(OUT_OF_RANGE));
    for criterion in [null,blank]{
        b1_set(&mut f.owner.h,criterion);f.owner.h.validate().unwrap();
        let p=f.owner.h.column("i:1").unwrap().inline_filter.as_ref().unwrap();assert!(!picker.can_open(&p.committed));
        assert!(date_action("2024-02-29").validate(&f.owner.h).is_err());
        assert!(Action::ClearFilter{column:"i:1".into()}.validate(&f.owner.h).is_ok());
    }
    let c=f.owner.h.columns.iter_mut().find(|c|c.key=="i:1").unwrap();
    c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Opaque;c.filter_summary="Opaque owner".into();
    f.owner.h.validate().unwrap();assert!(date_action("2024-02-29").validate(&f.owner.h).is_err());
    assert!(Action::ClearFilter{column:"i:1".into()}.validate(&f.owner.h).is_ok());
    // Non-picker legacy Date still accepts the exact prior B1 null/blank.
    let c=f.owner.h.columns.iter_mut().find(|c|c.key=="i:1").unwrap();
    c.inline_filter.as_mut().unwrap().date_picker=None;c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Absent;
    c.filter_active=false;c.filter_summary.clear();f.owner.h.validate().unwrap();
    assert!(date_action("2000-01-01").validate(&f.owner.h).is_ok());
    assert!(Action::ApplyFilter{column:"i:1".into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:"i:1".into(),operator:FilterOperator::Blanks,values:vec![]}}.validate(&f.owner.h).is_ok());
}
#[test]
fn b2a_date_metadata_columns_epoch_and_one_exact_date_owner_commit(){
    let mut f=Fixture::new(2);b2a_enable(&mut f.owner.h);
    f.ready();let old=f.actual();let before=f.read();let mut newer=f.owner.h.clone();
    newer.columns.iter_mut().find(|c|c.key=="i:1").unwrap().inline_filter.as_mut().unwrap().date_picker.as_mut().unwrap().max=Some("2024-03-01".into());
    assert!(newer.validate().is_ok());
    // Real worker pair Refresh must reject date metadata without its columns epoch.
    assert_eq!(owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{
        scope:f.scope.clone(),expected:old,header:newer.clone(),body:f.owner.patch(old.body)}),Err(STALE));
    assert_eq!(f.read(),before);assert_eq!(BodyStamp::from(f.cells.view("Grid").unwrap().stamp),old.body);
    // The independent columns facet advances while filters/order/choices stay exact.
    newer.stamp.columns+=1;f.owner.h=newer;
    owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{
        scope:f.scope.clone(),expected:old,header:f.owner.h.clone(),body:f.owner.patch(old.body)}).unwrap();
    let pubid=f.publication();assert_eq!(pubid.kind,PublicationKind::Refresh);f.h.adopt_at(&pubid).unwrap();f.draw();
    let previous=f.actual();assert!(previous.body.successor(old.body));assert_eq!(previous.header.columns,old.header.columns+1);
    assert_eq!(previous.header.filters,old.header.filters);assert_eq!(previous.header.order,old.header.order);
    assert_eq!(previous.header.choices,old.header.choices);assert_eq!(f.owner.calls,0);
    let criterion=b2a_date("2024-02-29");
    let r=f.begin(Action::ApplyFilter{column:"i:1".into(),criterion:criterion.clone()});f.owner.calls+=1;
    b1_set(&mut f.owner.h,criterion);f.owner.h.stamp.filters+=1;
    f.h.mark_effect(&r,Effect::Committed).unwrap();f.publish(&r).unwrap();f.complete(&r);
    let next=f.actual();assert!(next.body.successor(previous.body));assert_eq!(next.header.filters,previous.header.filters+1);
    assert_eq!(next.header.columns,previous.header.columns);assert_eq!(next.header.order,previous.header.order);assert_eq!(f.owner.calls,1);
    assert_eq!(f.read()["header"]["columns"][0]["inline_filter"]["committed"]["criterion"]["values"],json!([{"kind":"date","value":"2024-02-29"}]));
}

#[path="owner_header_detail_tests.rs"]
pub(crate) mod detail_tests;

fn b2b_projection()->FilterProjection{
    serde_json::from_value(json!({
        "clear_allowed":true,"committed":{"kind":"absent"},
        "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
        "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":7,"catalog_fingerprint":"a".repeat(64),"grouping":"flat",
            "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}
    })).unwrap()
}
#[test]
fn b2b_actual_choices_refresh_no_columns_or_filter_tick_and_plain_offer_denied(){
    let mut f=Fixture::new(2);b1_enable(&mut f.owner.h);
    f.owner.h.columns[0].inline_filter=Some(b2b_projection());f.ready();let old=f.actual();let before=f.read();
    let mut newer=f.owner.h.clone();
    newer.columns[0].inline_filter.as_mut().unwrap().distinct_values.as_mut().unwrap().catalog_fingerprint="b".repeat(64);
    newer.stamp.choices+=1;
    let refresh=|f:&mut Fixture,h:Header|owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{
        scope:f.scope.clone(),expected:old,header:h,body:f.owner.patch(old.body)});
    assert_eq!(refresh(&mut f,newer.clone()),Err(STALE));
    newer.columns[0].inline_filter.as_mut().unwrap().distinct_values.as_mut().unwrap().catalog_revision+=1;
    newer.stamp.choices-=1;assert_eq!(refresh(&mut f,newer.clone()),Err(STALE));
    assert_eq!(f.read(),before);newer.stamp.choices+=1;
    f.owner.h=newer.clone();refresh(&mut f,newer).unwrap();let p=f.publication();f.h.adopt_at(&p).unwrap();let drawn=f.draw();
    let actual=f.actual();assert!(actual.body.successor(old.body));assert_eq!(actual.header.choices,old.header.choices+1);
    assert_eq!(actual.header.filters,old.header.filters);assert_eq!(actual.header.columns,old.header.columns);
    let action:Action=serde_json::from_value(json!({"kind":"apply_filter","column":"i:1","criterion":{
        "column":"i:1","operator":"facet_set","values":[],"selection":{"mode":"exclude","grouping_id":"s:Z3JvdXA","rules":[{"selector":{"kind":"value","value":{"kind":"text","value":"x"}},"include":false}]}}})).unwrap();
    assert!(action.validate(&f.owner.h).is_ok());
    assert_eq!(f.h.offer(&f.scope,drawn,action,Instant::now()).err(),Some(UNSUPPORTED));assert_eq!(f.owner.calls,0);
}
#[test]
fn b2b_match_none_is_explicit_and_requires_actual_zero_total(){
    let mut f=Fixture::new(2);b1_enable(&mut f.owner.h);f.owner.h.columns[0].inline_filter=Some(b2b_projection());
    let c:FilterCriterion=serde_json::from_value(json!({"column":"i:1","operator":"facet_set","values":[],"selection":{
        "mode":"match_none","grouping_id":"s:Z3JvdXA","rules":[]}})).unwrap();
    b1_set(&mut f.owner.h,c);assert_eq!(f.owner.h.validate(),Err(INVALID_SCHEMA));
    f.owner.h.source_total=0;f.owner.all.clear();f.owner.h.validate().unwrap();
    // Full actual pair path preserves two visible columns while zero known rows.
    f.ready();assert_eq!(f.actual().header.filters,1);assert_eq!(f.read()["header"]["source_total"],0);
    assert_eq!(f.read()["header"]["columns"][0]["inline_filter"]["committed"]["criterion"]["selection"]["mode"],"match_none");
    assert!(Action::ClearFilter{column:"i:1".into()}.validate(&f.owner.h).is_ok());
}


#[test]
fn width_dip_policy_exact_wire_and_paired_only_width_commit(){
    let w=|x|WidthDip::new(x).unwrap();
    for raw in ["27.99999999","4096.00000001","null","\"120\"","1e300"]{assert!(serde_json::from_str::<WidthDip>(raw).is_err(),"raw {raw}");}
    assert_eq!(serde_json::from_str::<WidthDip>("28").unwrap(),w(28.));
    let action=|column:&str,width:f64|Action::SetColumnWidth{column:column.into(),width_dip:w(width)};
    let mut f=Fixture::new(0);f.owner.h.columns[0].resize=Some(ColumnResize{min_width_dip:w(64.),max_width_dip:w(200.),pixel_ppi:None});
    f.owner.h.columns[2].resize=Some(ColumnResize{min_width_dip:w(28.),max_width_dip:w(4096.),pixel_ppi:None});
    let h=f.owner.h.clone();assert!(h.validate().is_ok());assert_eq!(action("i:1",128.).validate(&h),Err(INVALID_SCHEMA));
    assert_eq!(action("i:1",63.).validate(&h),Err(INVALID_SCHEMA));assert_eq!(action("u:1",150.).validate(&h),Err(INVALID_SCHEMA));
    assert!(action("opaque-c",4096.).validate(&h).is_ok());
    let mut invalid=h.clone();invalid.columns[0].resize=Some(ColumnResize{min_width_dip:w(200.),max_width_dip:w(64.),pixel_ppi:None});assert_eq!(invalid.validate(),Err(INVALID_SCHEMA));
    let json=serde_json::to_value(action("i:1",166.125)).unwrap();assert_eq!(json,json!({"kind":"set_column_width","column":"i:1","width_dip":166.125}));
    for extra in [json!({"kind":"set_column_width","column":"i:1","width_dip":166,"visible":true}),json!({"kind":"set_sort","sort":[],"width_dip":166}),json!({"kind":"set_column_width","column":"i:1","width_dip":null})]{assert!(serde_json::from_value::<Action>(extra).is_err());}
    let p=f.install();f.h.adopt_at(&p).unwrap();let pair=f.actual();let mut passive=f.lease;passive.interactive=false;
    let now=Instant::now();let a=action("opaque-c",170.);let req=json!({"op":"programmatic_width_at","scope":f.scope,"expected":pair,"action":a});
    assert!(matches!(wire::parse(&serde_json::to_vec(&req).unwrap()).unwrap(),wire::Request::ProgrammaticWidthAt(_,_,_)));
    let mut wrong=req.clone();wrong["action"]=json!({"kind":"set_column_visible","column":"opaque-c","visible":true});assert!(wire::parse(&serde_json::to_vec(&wrong).unwrap()).is_err());
    wrong=req.clone();wrong["receipt"]=json!({});assert!(wire::parse(&serde_json::to_vec(&wrong).unwrap()).is_err());
    let r=f.h.reserve_programmatic_width(&f.scope,pair,a.clone(),passive,passive.thread,now,None).unwrap();
    assert_eq!(r.origin,Some(ReceiptOrigin::ProgrammaticWidth));assert_eq!(f.read()["transaction"]["receipt"]["origin"],"programmatic_width");assert_eq!(f.h.reject_undelivered(&r),Err(UNSUPPORTED));
    assert_eq!(f.read()["enabled"],false);assert_eq!(f.h.check_offer_native(&r,passive,1),Ok(()));
    assert_eq!(f.h.check_offer_native(&r,f.lease,1),Err(STALE));
    f.h.claim(&r,passive.thread,now).unwrap();f.h.begin(&r,passive.thread,now,false).unwrap();
    f.owner.apply(&a);f.h.mark_effect(&r,Effect::Committed).unwrap();
    // Width action cannot smuggle other source facets, even with a fresh pair.
    f.owner.h.columns[0].width_dip=144.;assert_eq!(f.publish(&r),Err(STALE));f.owner.h.columns[0].width_dip=128.;
    f.publish(&r).unwrap();let post=f.actual();assert_eq!(post.header.columns,pair.header.columns+1);assert!(post.body.successor(pair.body));
    f.h.adopted(&r,post).unwrap();f.h.finish(&r,Effect::Committed,ViewResult::Published).unwrap();assert!(f.h.held());
    assert!(f.h.reserve_programmatic_width(&f.scope,post,action("i:1",150.),passive,passive.thread,now,None).is_err());
    f.h.finish(&r,Effect::Committed,ViewResult::Published).unwrap();assert!(!f.h.held());assert_eq!(f.owner.calls,1);
    assert_eq!(f.owner.h.columns[2].width_dip,170.);assert_eq!(f.read()["body_value"]["snapshot"]["columns"].as_array().unwrap().len(),2);
    // Later meaningful edge retires exact unspent external reservation, whose
    // root Get identity stays recoverable until actual ACK (no callback).
    let r2=f.h.reserve_programmatic_width(&f.scope,post,action("i:1",180.),passive,passive.thread,now,None).unwrap();
    assert!(f.h.retire_native_pending(passive.session,passive.attachment,passive.thread));assert_eq!(f.read()["transaction"]["receipt"],serde_json::to_value(&r2).unwrap());
    assert_eq!(f.read()["transaction"]["phase"],"terminal");assert!(f.h.held());
    assert!(f.h.reserve_programmatic_width(&f.scope,post,action("i:1",160.),passive,passive.thread,now,None).is_err());
    f.h.finish(&r2,Effect::Rejected,ViewResult::Current).unwrap();assert!(!f.h.held());assert_eq!(f.actual(),post);assert_eq!(f.owner.calls,1);
}


#[test]
fn width_pixel_lattice_exact_canonical_endpoints_and_stale_policy(){
    let w=|x|WidthDip::new(x).unwrap();let policy=|min:f64,max:f64,ppi|ColumnResize{min_width_dip:w(min),max_width_dip:w(max),pixel_ppi:ppi};
    let p=policy(28.,4096.,Some(144));
    let canonical=|px:u32,ppi:u32|(f64::from(px)*96.0/f64::from(ppi))as f32;
    // Positive half-up tie and round-trip equality of one stored Single.
    let offered=p.normalize(101.).unwrap();assert_eq!(offered.get().to_bits(),canonical(152,144).to_bits());assert!(!p.contains(101.));assert!(p.contains(offered.get()));
    // Canonical rounded-up lower/rounded-down upper boundaries retain their
    // real integer pixel, unlike naïve ceil(min*ppi/96)/floor(max*ppi/96).
    let lo=canonical(101,144);let hi=canonical(103,144);let tight=policy(f64::from(lo),f64::from(hi),Some(144));
    assert!((f64::from(lo)*144./96.).ceil()>101.);assert_eq!(tight.normalize(-100.).unwrap().get().to_bits(),lo.to_bits());
    assert!((f64::from(hi)*144./96.).floor()<103.);assert_eq!(tight.normalize(8000.).unwrap().get().to_bits(),hi.to_bits());
    let single=policy(f64::from(lo),f64::from(lo),Some(144));assert!(single.contains(lo));assert!(!single.can_change());
    assert!(policy(28.1,28.2,Some(48)).normalize(28.15).is_err());
    for ppi in [0,47,769,u32::MAX]{assert!(policy(28.,4096.,Some(ppi)).normalize(100.).is_err());}
    for ppi in [48,96,120,144,192,768]{let p=policy(28.,4096.,Some(ppi));let x=p.normalize(173.125).unwrap();let px=(f64::from(x.get())*f64::from(ppi)/96.+0.5).floor()as u32;
        assert_eq!(x.get().to_bits(),canonical(px,ppi).to_bits());assert!(p.contains(x.get()));assert_eq!(p.normalize(f64::from(x.get())).unwrap(),x);}
    let continuous=policy(28.,4096.,None);assert_eq!(continuous.normalize(101.).unwrap(),w(101.));assert!(continuous.contains(101.));
    let mut f=Fixture::new(1);f.owner.h.columns[0].resize=Some(p);f.ready();let pair=f.actual();
    let a=|width|Action::SetColumnWidth{column:"i:1".into(),width_dip:width};
    assert_eq!(a(w(101.)).validate(&f.owner.h),Err(INVALID_SCHEMA));assert_eq!(a(p.normalize(128.).unwrap()).validate(&f.owner.h),Err(INVALID_SCHEMA));
    let r=f.h.reserve_programmatic_width(&f.scope,pair,a(offered),f.lease,f.lease.thread,Instant::now(),None).unwrap();
    f.h.claim(&r,f.lease.thread,Instant::now()).unwrap();f.h.begin(&r,f.lease.thread,Instant::now(),false).unwrap();f.owner.apply(&a(offered));f.h.mark_effect(&r,Effect::Committed).unwrap();f.publish(&r).unwrap();
    let post=f.actual();f.h.adopted(&r,post).unwrap();f.h.finish(&r,Effect::Committed,ViewResult::Published).unwrap();f.h.finish(&r,Effect::Committed,ViewResult::Published).unwrap();
    assert_eq!(f.owner.h.columns[0].width_dip.to_bits(),offered.get().to_bits());assert_eq!(f.owner.calls,1);
    // Real owner PPI change is a structural Columns/source pair refresh. A
    // different lattice with new real owner width cannot reuse old stamp.
    f.owner.h.columns[0].resize=Some(policy(28.,4096.,Some(96)));f.owner.h.columns[0].width_dip=102.;
    let refresh=|f:&mut Fixture|owner_header_worker::commit(&mut f.cells,&mut f.h,&mut f.node,1,PairRequest::Refresh{scope:f.scope.clone(),expected:post,header:f.owner.h.clone(),body:f.owner.patch(post.body)});
    assert_eq!(refresh(&mut f),Err(STALE));f.owner.h.stamp.columns+=1;refresh(&mut f).unwrap();let pub_id=f.publication();f.h.adopt_at(&pub_id).unwrap();let actual=f.actual();
    assert!(actual.body.successor(post.body));assert!(f.h.reserve_programmatic_width(&f.scope,post,a(w(103.)),f.lease,f.lease.thread,Instant::now(),None).is_err());assert_eq!(f.owner.calls,1);
}
