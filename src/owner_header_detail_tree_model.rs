// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! C2 logical branch family used by the passive worker. Not itself a
//! native input or source-mutation authority. Actual Book/raw/node current
//! pair, lease, Drawn and prepared serialized budgets are worker proofs.
//! Real renderer admission is host-owned; no child writer. C1 unchanged.
use super::{Scope,Instance,PairStamp,Occurrence,valid_key,detail::Relation};
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use std::collections::HashSet;
use std::sync::Arc;
use serde::{Serialize,Deserialize,Deserializer};

fn branch_path<'de,D:Deserializer<'de>>(d:D)->Result<Vec<Occurrence>,D::Error>{super::bounded_named::<D,Occurrence,MAX_DEPTH>(d)}
fn nullable_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{
    Option::<super::Object<T>>::deserialize(d).map(|v|v.map(|o|o.0))
}

const MAX_DEPTH:usize=2;
const MAX_MOUNTS:usize=4;
const MAX_RELATIONS:usize=4096;
const MAX_ROWS:usize=4096;
const MAX_CHILD_READ:usize=16*1024*1024;
// Aggregate serialized child read/catalogue/control charge only. The root
// catalogue has its own separate MAX_RELATIONS/MAX_ROWS/key bounds.
const MAX_CHILD_TOTAL:usize=32*1024*1024;
// Conservative logical control envelope only. Exact future wire reservation
// must count escaped scope/token/receipt/publication and response bytes itself.
const CONTROL_CHARGE:usize=16*1024;
#[cfg(test)]
pub(crate) static C2_CONTROL_TEST_TRACE:std::sync::atomic::AtomicBool=std::sync::atomic::AtomicBool::new(false);
#[cfg(test)]
pub(crate) fn c2_control_trace(args:std::fmt::Arguments<'_>){
    if C2_CONTROL_TEST_TRACE.load(std::sync::atomic::Ordering::SeqCst){
        use std::io::Write;let _=writeln!(std::io::stdout().lock(),"C2_CONTROL {args}");
    }
}

#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BranchScope{#[serde(deserialize_with="super::named")]pub(crate) root:Scope,pub(crate) registry:u64,
    #[serde(deserialize_with="branch_path")]pub(crate) path:Vec<Occurrence>,pub(crate) lease:u64,pub(crate) source_incarnation:u64}
impl BranchScope{
    fn valid(&self)->bool{
        self.root.valid()&&self.registry!=0&&self.lease!=0&&self.source_incarnation!=0&&
            (1..=MAX_DEPTH).contains(&self.path.len())&&self.path.iter().all(|p|valid_key(&p.master_occurrence)&&valid_key(&p.relation))
    }
    fn under(&self,parent:&Self)->bool{
        self.root==parent.root&&self.registry==parent.registry&&self.path.len()>parent.path.len()&&self.path.starts_with(&parent.path)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
#[serde(tag="kind",content="scope",rename_all="snake_case")]
pub(crate) enum Parent{Root(Scope),Branch(BranchScope)}
// Adjacent named shape without internally-tagged Content buffering: direct
// typed optional fields allow bounded paths to reject while streaming JSON,
// regardless of whether kind comes before or after scope. No null optional.
fn present_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{super::named(d).map(Some)}
fn present_u64<'de,D:Deserializer<'de>>(d:D)->Result<Option<u64>,D::Error>{u64::deserialize(d).map(Some)}
fn present_path<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<Occurrence>>,D::Error>{branch_path(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ParentScopeWire{
    lease:u64,
    #[serde(default,deserialize_with="present_named")]instance:Option<Instance>,
    #[serde(default,deserialize_with="present_u64")]owner_incarnation:Option<u64>,
    #[serde(default,deserialize_with="present_u64")]attachment:Option<u64>,
    #[serde(default,deserialize_with="present_u64")]document_generation:Option<u64>,
    #[serde(default,deserialize_with="present_named")]root:Option<Scope>,
    #[serde(default,deserialize_with="present_u64")]registry:Option<u64>,
    #[serde(default,deserialize_with="present_path")]path:Option<Vec<Occurrence>>,
    #[serde(default,deserialize_with="present_u64")]source_incarnation:Option<u64>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ParentWire{kind:String,#[serde(deserialize_with="super::named")]scope:ParentScopeWire}
impl<'de> Deserialize<'de> for Parent{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let super::Object(w)=super::Object::<ParentWire>::deserialize(d)?;
        let ParentScopeWire{lease,instance,owner_incarnation,attachment,document_generation,root,registry,path,source_incarnation}=w.scope;
        match(w.kind.as_str(),instance,owner_incarnation,attachment,document_generation,root,registry,path,source_incarnation){
            ("root",Some(instance),Some(owner_incarnation),Some(attachment),Some(document_generation),None,None,None,None)=>
                Ok(Self::Root(Scope{instance,lease,owner_incarnation,attachment,document_generation})),
            ("branch",None,None,None,None,Some(root),Some(registry),Some(path),Some(source_incarnation))=>
                Ok(Self::Branch(BranchScope{root,registry,path,lease,source_incarnation})),
            _=>Err(serde::de::Error::custom("invalid detail tree parent scope shape")),
        }
    }
}
impl Parent{
    fn path(&self)->&[Occurrence]{match self{Self::Root(_)=>&[],Self::Branch(b)=>&b.path}}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Catalogue{relations:Vec<Relation>,charge:usize}
impl Catalogue{
    // rows are actual displayed *occurrences* supplied by eventual worker,
    // not a business-ID list or metadata from a second data source.
    fn new(rows:&[String],relations:Vec<Relation>)->Result<Self,Code>{
        if rows.len()>MAX_ROWS||relations.len()>MAX_RELATIONS{return Err(OUT_OF_RANGE)}
        let mut members=HashSet::new();
        if rows.iter().any(|r|!valid_key(r)||!members.insert(r.as_str())){return Err(INVALID_SCHEMA)}
        let mut seen=HashSet::new();
        if relations.iter().any(|r|!valid_key(&r.occurrence)||!valid_key(&r.slot)||r.revision==0||
            !members.contains(r.occurrence.as_str())||!seen.insert(r.occurrence.as_str())){return Err(INVALID_SCHEMA)}
        let charge=serde_json::to_vec(&relations).map_err(|_|INVALID_SCHEMA)?.len();
        Ok(Self{relations,charge})
    }
    fn find(&self,row:&str,slot:&str)->Option<&Relation>{self.relations.iter().find(|r|r.occurrence==row&&r.slot==slot)}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Token{#[serde(deserialize_with="super::named")]pub(crate) root:Scope,pub(crate) registry:u64,pub(crate) nonce:u64,
    #[serde(deserialize_with="super::named")]pub(crate) parent:Parent,#[serde(deserialize_with="super::named")]pub(crate) parent_pair:PairStamp,
    #[serde(deserialize_with="branch_path")]pub(crate) path:Vec<Occurrence>,pub(crate) relation_revision:u64}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Publication{pub(crate) serial:u64,#[serde(deserialize_with="super::named")]pub(crate) token:Token,
    #[serde(deserialize_with="super::named")]pub(crate) scope:BranchScope,#[serde(deserialize_with="super::named")]pub(crate) pair:PairStamp}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Mounted{load:Token,publication:Publication,pair:PairStamp,catalogue:Catalogue,charge:usize}
impl Mounted{fn scope(&self)->&BranchScope{&self.publication.scope}}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Candidate{publication:Publication,catalogue:Catalogue,charge:usize}
#[derive(Clone,Debug,PartialEq,Eq)]
enum ReadPhase{Issued,Delivered,Borrowed,Returned,Staged(Candidate)}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Pending{token:Token,phase:ReadPhase,cancel:bool}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Delivery{Delivered,DefinitelyNotDelivered}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum TerminalKind{Cancelled,Rejected,Discarded,Mounted,Collapsed}
impl<'de> Deserialize<'de> for TerminalKind{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        // A JSON unit-enum map such as {"mounted":null} is not the
        // canonical wire string. Keep the shared logical enum unchanged.
        match String::deserialize(d)?.as_str(){
            "cancelled"=>Ok(Self::Cancelled),"rejected"=>Ok(Self::Rejected),
            "discarded"=>Ok(Self::Discarded),"mounted"=>Ok(Self::Mounted),"collapsed"=>Ok(Self::Collapsed),
            _=>Err(serde::de::Error::custom("unknown detail tree terminal kind")),
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Terminal{pub(crate) serial:u64,#[serde(deserialize_with="super::named")]pub(crate) token:Token,pub(crate) kind:TerminalKind,
    #[serde(deserialize_with="nullable_named")]pub(crate) publication:Option<Publication>,
    #[serde(deserialize_with="nullable_named")]pub(crate) actual:Option<PairStamp>}

// Pure family conflict fence, NOT a native receipt or authority to call Apply.
// Its settlement receives a logically proven disposition only; actual proof
// would come from the existing child Book and exact owner ACK, not a caller bool.
#[derive(Clone,Debug,PartialEq,Eq)]
struct LeafHold{serial:u64,scope:BranchScope,expected:PairStamp,replacement_ceiling:usize}
enum LeafSettlement{NoEffect,Adopted{pair:PairStamp,catalogue:Catalogue,prepared_read_bytes:usize}}

// The worker binds its persistent allocator to the root Book and exact live
// Scope, never construct one from an external token. A Tree borrows it
// exclusively across registry recreation and all loads/mounts. Dropping an
// uncleared Tree leaves the lifetime held, not falsely safe for reconstruction.
struct RootLifetime{
    root:Scope,pair:PairStamp,serial:u64,source_floor:u64,active:bool,last_ack:Option<Terminal>,
}
impl RootLifetime{
    fn new(root:Scope,pair:PairStamp,serial_floor:u64,source_floor:u64)->Result<Self,Code>{
        if !root.valid()||!pair_source(pair,root.owner_incarnation)||
            serial_floor<root.lease||source_floor<root.owner_incarnation{return Err(INVALID_SCHEMA)}
        Ok(Self{root,pair,serial:serial_floor,source_floor,active:false,last_ack:None})
    }
    // Exact owner proof if the disabled/released family root changed elsewhere.
    // The existing root Book keeps the actual authority; this is a logical
    // floor/pair observation, not a source Apply or wire-supplied counter.
    #[cfg(test)]
    fn observe_released_root(&mut self,expected:PairStamp,actual:PairStamp,serial_floor:u64,source_floor:u64)->Result<(),Code>{
        if self.active{return Err(BUSY)}
        if expected!=self.pair||!(expected==actual||successor(expected,actual))||
            serial_floor<self.serial||source_floor<self.source_floor{return Err(STALE)}
        self.pair=actual;self.serial=serial_floor;self.source_floor=source_floor;Ok(())
    }
}
// Owned family continuation for an actual FIFO worker. The root clock remains
// separate and authoritative; temporary Tree borrowing never self-references
// a State field, and an abandoned/uncertain continuation is not a release.
struct FamilyState{
    released:bool,root:Scope,root_pair:PairStamp,registry:Option<u64>,root_catalogue:Option<Catalogue>,
    mounted:Vec<Mounted>,pending:Option<Pending>,terminal:Option<Terminal>,leaf_hold:Option<Arc<LeafHold>>,
}
struct Tree<'a>{
    clock:&'a mut RootLifetime,released:bool,
    root:Scope,root_pair:PairStamp,registry:Option<u64>,root_catalogue:Option<Catalogue>,
    mounted:Vec<Mounted>,pending:Option<Pending>,terminal:Option<Terminal>,leaf_hold:Option<Arc<LeafHold>>,
}
fn charged(prepared_read_bytes:usize,catalogue:&Catalogue)->Result<usize,Code>{
    // Size input is the actual prepared/serialized Read and
    // worst-case reservation, never an unverified size supplied by a wire peer.
    if prepared_read_bytes==0||prepared_read_bytes>MAX_CHILD_READ{return Err(OUT_OF_RANGE)}
    prepared_read_bytes.checked_add(catalogue.charge).and_then(|n|n.checked_add(CONTROL_CHARGE)).filter(|n|*n<=MAX_CHILD_TOTAL).ok_or(OUT_OF_RANGE)
}
fn pair_source(pair:PairStamp,source:u64)->bool{pair.valid()&&pair.body.source_epoch==source}
fn successor(old:PairStamp,new:PairStamp)->bool{
    pair_source(new,old.body.source_epoch)&&new.body.successor(old.body)&&new.header.same_or_newer(old.header)
}
impl<'a> Tree<'a>{
    fn new(clock:&'a mut RootLifetime)->Result<Self,Code>{
        if clock.active{return Err(BUSY)}
        let root=clock.root.clone();let root_pair=clock.pair;
        clock.active=true;
        Ok(Self{clock,released:false,root,root_pair,registry:None,root_catalogue:None,mounted:vec![],pending:None,terminal:None,leaf_hold:None})
    }
    fn pause(self)->FamilyState{
        FamilyState{released:self.released,root:self.root,root_pair:self.root_pair,registry:self.registry,root_catalogue:self.root_catalogue,
            mounted:self.mounted,pending:self.pending,terminal:self.terminal,leaf_hold:self.leaf_hold}
    }
    fn resume(clock:&'a mut RootLifetime,state:FamilyState)->Result<Self,(Code,FamilyState)>{
        if state.root!=clock.root||state.root_pair!=clock.pair||clock.active==state.released{return Err((STALE,state))}
        let FamilyState{released,root,root_pair,registry,root_catalogue,mounted,pending,terminal,leaf_hold}=state;
        Ok(Self{clock,released,root,root_pair,registry,root_catalogue,mounted,pending,terminal,leaf_hold})
    }
    fn release(&mut self)->Result<(),Code>{
        if self.registry.is_some()||!self.parent_change_allowed(){return Err(BUSY)}
        self.released=true;self.clock.active=false;Ok(())
    }
    fn next(&self)->Result<u64,Code>{self.clock.serial.checked_add(1).ok_or(OUT_OF_RANGE)}
    // Never earn an additional positive identity if it could consume the
    // serial slots required for exact terminal collapse of all live branches.
    fn headroom(&self,additional:usize)->Result<(),Code>{
        self.clock.serial.checked_add(additional as u64).ok_or(OUT_OF_RANGE).map(|_|())
    }
    fn lane_idle(&self)->bool{!self.released&&self.clock.active&&self.pending.is_none()&&self.terminal.is_none()&&self.leaf_hold.is_none()}
    fn parent_change_allowed(&self)->bool{self.lane_idle()&&self.mounted.is_empty()}
    fn enable(&mut self,catalogue:Catalogue)->Result<u64,Code>{
        if self.registry.is_some()||!self.parent_change_allowed(){return Err(BUSY)}
        let id=self.next()?;self.clock.serial=id;self.registry=Some(id);self.root_catalogue=Some(catalogue);Ok(id)
    }
    fn disable(&mut self,id:u64)->Result<(),Code>{
        if self.registry!=Some(id){return Err(STALE)}
        if !self.parent_change_allowed(){return Err(BUSY)}
        self.registry=None;self.root_catalogue=None;Ok(())
    }
    fn rebind_root(&mut self,id:u64,expected:PairStamp,actual:PairStamp,catalogue:Catalogue)->Result<(),Code>{
        if self.registry!=Some(id)||self.root_pair!=expected||!successor(expected,actual){return Err(STALE)}
        if !self.parent_change_allowed(){return Err(BUSY)}
        self.root_pair=actual;self.clock.pair=actual;self.root_catalogue=Some(catalogue);Ok(())
    }
    fn branch(&self,scope:&BranchScope)->Result<&Mounted,Code>{
        if !scope.valid()||scope.root!=self.root||self.registry!=Some(scope.registry){return Err(STALE)}
        self.mounted.iter().find(|m|m.scope()==scope).ok_or(STALE)
    }
    fn current_parent(&self,p:&Parent,expected:PairStamp)->Result<&Catalogue,Code>{
        let id=self.registry.ok_or(STALE)?;
        match p{
            Parent::Root(s) if *s==self.root&&expected==self.root_pair=>self.root_catalogue.as_ref().ok_or(STALE),
            Parent::Branch(s) if s.registry==id=>{let m=self.branch(s)?;if m.pair!=expected{return Err(STALE)}Ok(&m.catalogue)},
            _=>Err(STALE),
        }
    }
    fn token_current(&self,t:&Token)->Result<(),Code>{
        if t.root!=self.root||self.registry!=Some(t.registry)||t.nonce==0||t.path.len()!=t.parent.path().len()+1||
            t.path.len()>MAX_DEPTH||!t.path.starts_with(t.parent.path()){return Err(STALE)}
        let last=t.path.last().ok_or(STALE)?;
        let r=self.current_parent(&t.parent,t.parent_pair)?.find(&last.master_occurrence,&last.relation).ok_or(STALE)?;
        if r.revision!=t.relation_revision{return Err(STALE)}
        Ok(())
    }
    fn plan_load(&self,parent:Parent,expected:PairStamp,row:&str,slot:&str)->Result<Token,Code>{
        if !self.lane_idle(){return Err(BUSY)}
        if parent.path().len()>=MAX_DEPTH||self.mounted.len()>=MAX_MOUNTS{return Err(OUT_OF_RANGE)}
        let r=self.current_parent(&parent,expected)?.find(row,slot).ok_or(UNSUPPORTED)?;
        let mut path=parent.path().to_vec();path.push(Occurrence{master_occurrence:r.occurrence.clone(),relation:r.slot.clone()});
        if self.mounted.iter().any(|m|m.scope().path==path){return Err(BUSY)}
        // Refuse even the minimum new branch envelope before lazy loading.
        self.reserve_charge(CONTROL_CHARGE+1)?;
        self.headroom(2+self.mounted.len()+1)?; // load nonce + publication + all collapse terminals
        let nonce=self.next()?;
        let token=Token{root:self.root.clone(),registry:self.registry.ok_or(STALE)?,nonce,parent,parent_pair:expected,path,relation_revision:r.revision};
        Ok(token)
    }
    fn load(&mut self,parent:Parent,expected:PairStamp,row:&str,slot:&str)->Result<Token,Code>{
        let token=self.plan_load(parent,expected,row,slot)?;
        let pending=Pending{token:token.clone(),phase:ReadPhase::Issued,cancel:false};
        self.clock.serial=token.nonce;self.pending=Some(pending);Ok(token)
    }
    fn pending_exact(&self,t:&Token)->Result<&Pending,Code>{
        self.pending.as_ref().filter(|p|p.token==*t).ok_or(STALE)
    }
    fn negative(&mut self,t:&Token,kind:TerminalKind,publication:Option<Publication>){
        self.pending=None;
        self.terminal=Some(Terminal{serial:t.nonce,token:t.clone(),kind,publication,actual:None});
    }
    // Unknown transport never calls delivery(); issued remains visibly owed.
    // DefinitelyNotDelivered requires positive worker ingress proof in future.
    fn delivery(&mut self,t:&Token,result:Delivery)->Result<(),Code>{
        let p=self.pending_exact(t)?;
        if p.phase!=ReadPhase::Issued{return Err(STALE)}
        match result{
            Delivery::DefinitelyNotDelivered=>{self.pending=None;}
            Delivery::Delivered if p.cancel=>self.negative(t,TerminalKind::Cancelled,None),
            Delivery::Delivered=>self.pending.as_mut().unwrap().phase=ReadPhase::Delivered,
        }
        Ok(())
    }
    fn begin_read(&mut self,t:&Token)->Result<(),Code>{
        let p=self.pending_exact(t)?;
        if p.phase!=ReadPhase::Delivered||p.cancel{return Err(STALE)}
        self.token_current(t)?;self.pending.as_mut().unwrap().phase=ReadPhase::Borrowed;Ok(())
    }
    fn end_read(&mut self,t:&Token)->Result<(),Code>{
        let p=self.pending_exact(t)?;
        if p.phase!=ReadPhase::Borrowed{return Err(STALE)}
        if p.cancel{self.negative(t,TerminalKind::Cancelled,None)}else{self.pending.as_mut().unwrap().phase=ReadPhase::Returned}
        Ok(())
    }
    fn cancel(&mut self,t:&Token)->Result<(),Code>{
        let p=self.pending_exact(t)?;
        match &p.phase{
            ReadPhase::Staged(_)=>Err(BUSY), // exact publication discard instead
            ReadPhase::Issued|ReadPhase::Borrowed=>{self.pending.as_mut().unwrap().cancel=true;Ok(())}
            ReadPhase::Delivered|ReadPhase::Returned=>{self.negative(t,TerminalKind::Cancelled,None);Ok(())}
        }
    }
    fn reject_returned(&mut self,t:&Token)->Result<(),Code>{
        if self.pending_exact(t)?.phase!=ReadPhase::Returned{return Err(STALE)}
        self.negative(t,TerminalKind::Rejected,None);Ok(())
    }
    fn retained_charge(&self)->usize{self.mounted.iter().map(|m|m.charge).sum()}
    fn reserve_charge(&self,additional:usize)->Result<(),Code>{
        if self.retained_charge().checked_add(additional).is_none_or(|n|n>MAX_CHILD_TOTAL){Err(OUT_OF_RANGE)}else{Ok(())}
    }
    fn plan_stage(&self,t:&Token,actual:PairStamp,catalogue:&Catalogue,prepared_read_bytes:usize)->Result<(Publication,usize),Code>{
        let p=self.pending_exact(t)?;
        if p.phase!=ReadPhase::Returned||p.cancel{return Err(STALE)}
        self.token_current(t)?;
        if !actual.valid()||actual.body.source_epoch<=self.clock.source_floor{return Err(STALE)}
        if self.mounted.len()>=MAX_MOUNTS{return Err(OUT_OF_RANGE)}
        let charge=charged(prepared_read_bytes,catalogue)?;self.reserve_charge(charge)?;
        self.headroom(1+self.mounted.len()+1)?; // publication + all collapse terminals
        let serial=self.next()?;
        let scope=BranchScope{root:self.root.clone(),registry:t.registry,path:t.path.clone(),lease:serial,source_incarnation:actual.body.source_epoch};
        if !scope.valid(){return Err(INVALID_SCHEMA)}
        Ok((Publication{serial,token:t.clone(),scope,pair:actual},charge))
    }
    fn stage(&mut self,t:&Token,actual:PairStamp,catalogue:Catalogue,prepared_read_bytes:usize)->Result<Publication,Code>{
        let p=self.pending_exact(t)?;
        if p.phase!=ReadPhase::Returned||p.cancel{return Err(STALE)}
        // Exact returned response spent once, but actual private worker can
        // preflight serialization and positively retire provisional resources
        // before recording a rejection terminal.
        let (publication,charge)=match self.plan_stage(t,actual,&catalogue,prepared_read_bytes){
            Ok(v)=>v,Err(code)=>{self.negative(t,TerminalKind::Rejected,None);return Err(code)}
        };
        self.clock.serial=publication.serial;self.clock.source_floor=actual.body.source_epoch;
        self.pending.as_mut().unwrap().phase=ReadPhase::Staged(Candidate{publication:publication.clone(),catalogue,charge});
        Ok(publication)
    }
    fn staged(&self,p:&Publication)->Result<&Candidate,Code>{
        match &self.pending_exact(&p.token)?.phase{
            ReadPhase::Staged(c) if c.publication==*p=>Ok(c),_=>Err(STALE),
        }
    }
    fn adopt(&mut self,id:&Publication)->Result<(),Code>{
        let c=self.staged(id)?.clone();self.token_current(&id.token)?;
        if self.pending_exact(&id.token)?.cancel{return Err(STALE)}
        self.mounted.push(Mounted{load:id.token.clone(),publication:id.clone(),pair:id.pair,catalogue:c.catalogue,charge:c.charge});
        self.pending=None;
        self.terminal=Some(Terminal{serial:id.token.nonce,token:id.token.clone(),kind:TerminalKind::Mounted,publication:Some(id.clone()),actual:Some(id.pair)});
        Ok(())
    }
    fn discard(&mut self,id:&Publication)->Result<(),Code>{
        self.staged(id)?;self.negative(&id.token,TerminalKind::Discarded,Some(id.clone()));Ok(())
    }
    #[cfg(test)]
    fn collapse_order(&self,scope:&BranchScope)->Result<Vec<BranchScope>,Code>{
        self.branch(scope)?;
        let mut v:Vec<_>=self.mounted.iter().filter(|m|m.scope()==scope||m.scope().under(scope)).map(|m|m.scope().clone()).collect();
        v.sort_by_key(|s|std::cmp::Reverse(s.path.len()));Ok(v)
    }
    fn collapse_leaf(&mut self,scope:&BranchScope,expected:PairStamp)->Result<(),Code>{
        if !self.lane_idle(){return Err(BUSY)}
        if self.branch(scope)?.pair!=expected{return Err(STALE)}
        if self.mounted.iter().any(|m|m.scope().under(scope)){return Err(BUSY)}
        let idx=self.mounted.iter().position(|m|m.scope()==scope).ok_or(STALE)?;
        let serial=self.next()?;let m=self.mounted.remove(idx);self.clock.serial=serial;
        self.terminal=Some(Terminal{serial,token:m.load,kind:TerminalKind::Collapsed,publication:Some(m.publication),actual:Some(expected)});
        Ok(())
    }
    // Exact ACK readback is idempotent, including old last-ACK while a newer
    // current debt exists; it never clears another terminal or replays a read.
    fn ack(&mut self,id:&Terminal)->Result<(),Code>{
        if self.released||!self.clock.active{return Err(STALE)}
        if self.clock.last_ack.as_ref()==Some(id){return Ok(())}
        if self.terminal.as_ref()!=Some(id){return Err(STALE)}
        self.clock.last_ack=self.terminal.take();Ok(())
    }
    fn reserve_leaf(&mut self,scope:&BranchScope,expected:PairStamp,replacement_ceiling:usize)->Result<Arc<LeafHold>,Code>{
        if !self.lane_idle(){return Err(BUSY)}
        if self.branch(scope)?.pair!=expected{return Err(STALE)}
        if self.mounted.iter().any(|m|m.scope().under(scope)){return Err(BUSY)}
        // Old read plus worst staged replacement must both fit before effect.
        if replacement_ceiling==0||replacement_ceiling>MAX_CHILD_TOTAL{return Err(OUT_OF_RANGE)}
        self.reserve_charge(replacement_ceiling)?;
        self.headroom(1+self.mounted.len())?;
        let serial=self.next()?;let h=Arc::new(LeafHold{serial,scope:scope.clone(),expected,replacement_ceiling});
        self.clock.serial=serial;self.leaf_hold=Some(h.clone());Ok(h)
    }
    // This is the *logical* post-terminal cleanup boundary only. An uncertain
    // or lost owner effect leaves the fence held; no release method for it.
    fn settle_leaf(&mut self,h:&Arc<LeafHold>,settled:LeafSettlement)->Result<(),Code>{
        if self.leaf_hold.as_ref().is_none_or(|x|!Arc::ptr_eq(x,h)||x.as_ref()!=h.as_ref())||self.branch(&h.scope)?.pair!=h.expected{return Err(STALE)}
        match settled{
            LeafSettlement::NoEffect=>{},
            LeafSettlement::Adopted{pair,catalogue,prepared_read_bytes}=>{
                if !successor(h.expected,pair){return Err(STALE)}
                let charge=charged(prepared_read_bytes,&catalogue)?;
                if charge>h.replacement_ceiling{return Err(OUT_OF_RANGE)}
                self.reserve_charge(charge)?;
                let m=self.mounted.iter_mut().find(|m|m.scope()==&h.scope).ok_or(STALE)?;
                m.pair=pair;m.catalogue=catalogue;m.charge=charge;
            }
        }
        self.leaf_hold=None;Ok(())
    }
}

#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) enum LeafAction{ApplyFilter{column:String,criterion:super::FilterCriterion},ClearFilter{column:String},
    Select{target:super::body::BodyTarget},ClearSelection}
impl LeafAction{
    pub(super) fn header_action(&self)->Option<super::Action>{match self{
        Self::ApplyFilter{column,criterion}=>Some(super::Action::ApplyFilter{column:column.clone(),criterion:criterion.clone()}),
        Self::ClearFilter{column}=>Some(super::Action::ClearFilter{column:column.clone()}),_=>None}}
}

// Typed transport shares exact logical identity types above. The
// root dispatch is separate from readiness/positive native ingress.
#[path="owner_header_detail_tree_wire.rs"]
pub(crate) mod wire;
#[path="owner_header_detail_tree_actor.rs"]
pub(crate) mod actor;
#[path="owner_header_detail_tree_visual.rs"]
pub(crate) mod visual;

#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::{Instance,HeaderStamp,BodyStamp};
    use crate::data_nav::owner::Version;
    fn root()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn pair(source:u64,revision:u64)->PairStamp{
        PairStamp{header:HeaderStamp{source,columns:revision,filters:revision,order:revision,choices:revision},
            body:BodyStamp{version:Version{generation:source,revision},data_epoch:revision,source_epoch:source}}
    }
    fn rel(row:&str,slot:&str,revision:u64)->Relation{Relation{occurrence:row.into(),slot:slot.into(),revision}}
    fn cat(rows:&[&str])->Catalogue{
        Catalogue::new(&rows.iter().map(|r|r.to_string()).collect::<Vec<_>>(),rows.iter().map(|r|rel(r,"detail",1)).collect()).unwrap()
    }
    fn clock()->RootLifetime{RootLifetime::new(root(),pair(10,1),10,10).unwrap()}
    fn tree(clock:&mut RootLifetime)->Tree<'_>{let mut t=Tree::new(clock).unwrap();t.enable(cat(&["a","b","c","d","e"])).unwrap();t}
    fn root_parent()->Parent{Parent::Root(root())}
    fn read(t:&mut Tree<'_>,p:Parent,expected:PairStamp,row:&str)->Token{
        let k=t.load(p,expected,row,"detail").unwrap();t.delivery(&k,Delivery::Delivered).unwrap();
        t.begin_read(&k).unwrap();t.end_read(&k).unwrap();k
    }
    fn ack(t:&mut Tree<'_>)->Terminal{let x=t.terminal.clone().unwrap();t.ack(&x).unwrap();x}
    fn mount(t:&mut Tree<'_>,p:Parent,expected:PairStamp,row:&str,source:u64,children:&[&str])->BranchScope{
        let k=read(t,p,expected,row);
        let id=t.stage(&k,pair(source,1),cat(children),256).unwrap();
        t.adopt(&id).unwrap();ack(t);id.scope
    }
    #[test]
    fn c2_siblings_grandchildren_use_full_path_not_local_key_or_equal_pair(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);
        let a=mount(&mut t,root_parent(),p,"a",11,&["same"]);
        let b=mount(&mut t,root_parent(),p,"b",12,&["same"]);
        let x=mount(&mut t,Parent::Branch(a.clone()),pair(11,1),"same",13,&["same"]);
        let y=mount(&mut t,Parent::Branch(b.clone()),pair(12,1),"same",14,&["same"]);
        assert_eq!(x.path.last(),y.path.last());assert_ne!(x.path,y.path);assert_ne!(x.lease,y.lease);
        assert_eq!(t.branch(&a).unwrap().pair,pair(11,1));assert_eq!(t.branch(&b).unwrap().pair,pair(12,1));
        assert_eq!(t.branch(&x).unwrap().pair,pair(13,1));assert_eq!(t.branch(&y).unwrap().pair,pair(14,1));assert_eq!(t.root_pair,p);
        assert_eq!(t.load(Parent::Branch(a.clone()),pair(12,1),"same","detail"),Err(OUT_OF_RANGE)); // cap, no request
        assert!(!t.parent_change_allowed());assert_eq!(t.mounted.len(),4);
        let mut wrong=x.clone();wrong.path=y.path.clone();assert!(matches!(t.branch(&wrong),Err(STALE)));
    }
    #[test]
    fn c2_membership_depth_and_count_fail_before_load(){
        assert_eq!(Catalogue::new(&["a".into(),"a".into()],vec![]),Err(INVALID_SCHEMA));
        assert_eq!(Catalogue::new(&["a".into()],vec![rel("b","detail",1)]),Err(INVALID_SCHEMA));
        assert_eq!(Catalogue::new(&["a".into()],vec![rel("a","detail",1),rel("a","other",1)]),Err(INVALID_SCHEMA));
        assert_eq!(Catalogue::new(&["a".into()],vec![rel("a","detail",0)]),Err(INVALID_SCHEMA));
        assert_eq!(Catalogue::new(&vec!["a".into();MAX_ROWS+1],vec![]),Err(OUT_OF_RANGE));
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);
        assert_eq!(t.load(root_parent(),p,"unknown","detail"),Err(UNSUPPORTED));
        assert_eq!(t.load(root_parent(),p,"a","other"),Err(UNSUPPORTED));
        assert_eq!(t.load(root_parent(),pair(10,2),"a","detail"),Err(STALE));
        assert!(t.pending.is_none());
        let a=mount(&mut t,root_parent(),p,"a",11,&["same"]);
        assert_eq!(t.load(root_parent(),p,"a","detail"),Err(BUSY));
        assert_eq!(t.load(Parent::Branch(a.clone()),pair(12,1),"same","detail"),Err(STALE));
        let q=mount(&mut t,Parent::Branch(a),pair(11,1),"same",12,&["next"]);
        assert_eq!(t.load(Parent::Branch(q),pair(12,1),"next","detail"),Err(OUT_OF_RANGE));
        mount(&mut t,root_parent(),p,"b",13,&[]);mount(&mut t,root_parent(),p,"c",14,&[]);
        assert_eq!(t.load(root_parent(),p,"d","detail"),Err(OUT_OF_RANGE));assert!(t.pending.is_none());
    }
    #[test]
    fn c2_delivery_unknown_cancel_and_natural_return_never_erase_debt(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);let id=t.registry.unwrap();
        let a=t.load(root_parent(),p,"a","detail").unwrap();t.cancel(&a).unwrap();
        assert!(t.pending.is_some());assert!(!t.parent_change_allowed());assert_eq!(t.disable(id),Err(BUSY));
        assert_eq!(t.load(root_parent(),p,"b","detail"),Err(BUSY));
        t.delivery(&a,Delivery::Delivered).unwrap();assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Cancelled);
        assert_eq!(t.begin_read(&a),Err(STALE));let old=ack(&mut t);
        let b=t.load(root_parent(),p,"b","detail").unwrap();t.delivery(&b,Delivery::Delivered).unwrap();t.begin_read(&b).unwrap();
        t.cancel(&b).unwrap();t.ack(&old).unwrap();assert!(t.terminal.is_none()&&t.pending.is_some());
        assert_eq!(t.stage(&b,pair(11,1),cat(&[]),1),Err(STALE));
        assert_eq!(t.reject_returned(&b),Err(STALE));t.end_read(&b).unwrap();
        let late=t.terminal.clone().unwrap();assert_eq!(late.kind,TerminalKind::Cancelled);
        t.ack(&old).unwrap();assert_eq!(t.terminal.as_ref(),Some(&late));ack(&mut t);
        let c=t.load(root_parent(),p,"c","detail").unwrap();t.cancel(&c).unwrap();
        t.delivery(&c,Delivery::DefinitelyNotDelivered).unwrap();assert!(t.terminal.is_none()&&t.parent_change_allowed());
        assert_eq!(t.delivery(&c,Delivery::Delivered),Err(STALE));
    }
    #[test]
    fn c2_exact_stage_adopt_discard_and_monotonic_scope_across_enable(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);let registry=t.registry.unwrap();
        let a=read(&mut t,root_parent(),p,"a");
        let mut foreign=a.clone();foreign.path[0].master_occurrence="b".into();
        assert_eq!(t.stage(&foreign,pair(11,1),cat(&[]),32),Err(STALE));
        let staged=t.stage(&a,pair(11,1),cat(&["r"]),32).unwrap();
        assert!(t.branch(&staged.scope).is_err());assert_eq!(t.cancel(&a),Err(BUSY));
        let mut wrong=staged.clone();wrong.scope.lease+=1;
        assert_eq!(t.adopt(&wrong),Err(STALE));assert_eq!(t.discard(&wrong),Err(STALE));
        t.discard(&staged).unwrap();assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Discarded);
        assert_eq!(t.adopt(&staged),Err(STALE));let old=ack(&mut t);
        t.disable(registry).unwrap();let new=t.enable(cat(&["a"])).unwrap();assert!(new>registry);
        let b=read(&mut t,root_parent(),p,"a");assert_ne!(a,b);
        assert_eq!(t.stage(&b,pair(11,1),cat(&[]),32),Err(STALE));
        assert_eq!(t.stage(&b,pair(12,1),cat(&[]),32),Err(STALE)); // exact spent response
        assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Rejected);let rejected=ack(&mut t);
        let b=read(&mut t,root_parent(),p,"a");
        let next=t.stage(&b,pair(12,1),cat(&[]),32).unwrap();assert!(next.scope.lease>staged.scope.lease);
        t.adopt(&next).unwrap();assert_eq!(t.ack(&old),Err(STALE));t.ack(&rejected).unwrap();assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Mounted);
        ack(&mut t);assert!(t.branch(&staged.scope).is_err());assert!(t.branch(&next.scope).is_ok());
    }
    #[test]
    fn c2_postorder_collapse_exact_child_ack_and_sibling_preservation(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);
        let a=mount(&mut t,root_parent(),p,"a",11,&["same"]);
        let b=mount(&mut t,root_parent(),p,"b",12,&["same"]);
        let g=mount(&mut t,Parent::Branch(a.clone()),pair(11,1),"same",13,&[]);
        let old_b=t.branch(&b).unwrap().clone();assert_eq!(t.collapse_order(&a).unwrap(),vec![g.clone(),a.clone()]);
        assert_eq!(t.collapse_leaf(&a,pair(11,1)),Err(BUSY));assert_eq!(t.collapse_leaf(&g,pair(13,2)),Err(STALE));
        t.collapse_leaf(&g,pair(13,1)).unwrap();assert_eq!(t.collapse_leaf(&a,pair(11,1)),Err(BUSY));
        let first=ack(&mut t);t.collapse_leaf(&a,pair(11,1)).unwrap();t.ack(&first).unwrap();assert!(t.terminal.is_some());ack(&mut t);
        assert!(t.branch(&a).is_err()&&t.branch(&g).is_err());assert_eq!(t.branch(&b).unwrap(),&old_b);assert_eq!(t.root_pair,p);
        assert!(!t.parent_change_allowed());t.collapse_leaf(&b,pair(12,1)).unwrap();assert!(!t.parent_change_allowed());ack(&mut t);assert!(t.parent_change_allowed());
        let new=mount(&mut t,root_parent(),p,"a",14,&[]);assert_ne!(a,new);assert!(t.branch(&a).is_err());
    }
    #[test]
    fn c2_read_budget_and_pre_effect_replacement_budget_are_atomic(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);
        let a=read(&mut t,root_parent(),p,"a");let id=t.stage(&a,pair(11,1),cat(&[]),MAX_CHILD_READ).unwrap();
        t.adopt(&id).unwrap();ack(&mut t);
        let b=read(&mut t,root_parent(),p,"b");let serial=t.clock.serial;let floor=t.clock.source_floor;
        assert_eq!(t.stage(&b,pair(12,1),cat(&[]),MAX_CHILD_READ+1),Err(OUT_OF_RANGE));
        assert_eq!(t.stage(&b,pair(12,1),cat(&[]),1),Err(STALE)); // same response cannot be retried
        assert_eq!(t.clock.serial,serial);assert_eq!(t.clock.source_floor,floor);assert!(t.pending.is_none());
        assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Rejected);ack(&mut t);
        let b=read(&mut t,root_parent(),p,"b");let serial=t.clock.serial;
        assert_eq!(t.stage(&b,pair(12,1),cat(&[]),MAX_CHILD_READ),Err(OUT_OF_RANGE)); // old + new control envelope exceeds aggregate
        assert_eq!(t.clock.serial,serial);assert_eq!(t.clock.source_floor,floor);assert!(t.pending.is_none());
        assert_eq!(t.terminal.as_ref().unwrap().kind,TerminalKind::Rejected);ack(&mut t);
        assert_eq!(t.reserve_leaf(&id.scope,id.pair,MAX_CHILD_READ),Err(OUT_OF_RANGE));assert!(t.leaf_hold.is_none());
        assert_eq!(t.branch(&id.scope).unwrap().pair,id.pair);
    }
    #[test]
    fn c2_leaf_conflict_fence_only_exact_adopted_pair_changes_one_sibling(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);
        let a=mount(&mut t,root_parent(),p,"a",11,&["same"]);
        let b=mount(&mut t,root_parent(),p,"b",12,&["same"]);let old=t.branch(&b).unwrap().clone();
        let hold=t.reserve_leaf(&a,pair(11,1),CONTROL_CHARGE+2048).unwrap();
        assert_eq!(t.load(Parent::Branch(b.clone()),pair(12,1),"same","detail"),Err(BUSY));
        assert_eq!(t.reserve_leaf(&b,pair(12,1),CONTROL_CHARGE+2048),Err(BUSY));
        assert_eq!(t.collapse_leaf(&b,pair(12,1)),Err(BUSY));assert!(!t.parent_change_allowed());
        let mut foreign=hold.as_ref().clone();foreign.scope=b.clone();let foreign=Arc::new(foreign);
        assert_eq!(t.settle_leaf(&foreign,LeafSettlement::NoEffect),Err(STALE));
        let equal_not_shared=Arc::new(hold.as_ref().clone());
        assert_eq!(t.settle_leaf(&equal_not_shared,LeafSettlement::NoEffect),Err(STALE));
        assert_eq!(t.settle_leaf(&hold,LeafSettlement::Adopted{pair:pair(11,3),catalogue:cat(&[]),prepared_read_bytes:64}),Err(STALE));
        assert_eq!(t.settle_leaf(&hold,LeafSettlement::Adopted{pair:pair(11,2),catalogue:cat(&[]),prepared_read_bytes:4096}),Err(OUT_OF_RANGE));
        assert_eq!(t.leaf_hold.as_ref(),Some(&hold));
        t.settle_leaf(&hold,LeafSettlement::Adopted{pair:pair(11,2),catalogue:cat(&[]),prepared_read_bytes:64}).unwrap();
        assert_eq!(t.branch(&a).unwrap().pair,pair(11,2));assert_eq!(t.branch(&b).unwrap(),&old);assert_eq!(t.root_pair,p);
        assert_eq!(t.load(Parent::Branch(a.clone()),pair(11,1),"same","detail"),Err(STALE));
        assert_eq!(t.load(Parent::Branch(a),pair(11,2),"same","detail"),Err(UNSUPPORTED));
        let k=t.reserve_leaf(&b,pair(12,1),CONTROL_CHARGE+2048).unwrap();t.settle_leaf(&k,LeafSettlement::NoEffect).unwrap();assert_eq!(t.branch(&b).unwrap(),&old);
    }
    #[test]
    fn c2_root_rebind_and_foreign_root_are_exact(){
        let mut owner_clock=clock();let mut t=tree(&mut owner_clock);let p=pair(10,1);let id=t.registry.unwrap();
        let a=mount(&mut t,root_parent(),p,"a",11,&[]);
        assert_eq!(t.rebind_root(id,p,pair(10,2),cat(&["a"])),Err(BUSY));assert_eq!(t.disable(id),Err(BUSY));
        t.collapse_leaf(&a,pair(11,1)).unwrap();ack(&mut t);
        assert_eq!(t.rebind_root(id,p,pair(10,3),cat(&[])),Err(STALE));
        t.rebind_root(id,p,pair(10,2),cat(&["new"])).unwrap();
        assert_eq!(t.load(root_parent(),p,"new","detail"),Err(STALE));
        assert_eq!(t.load(root_parent(),pair(10,2),"a","detail"),Err(UNSUPPORTED));
        let mut foreign=root();foreign.attachment+=1;
        assert_eq!(t.load(Parent::Root(foreign),pair(10,2),"new","detail"),Err(STALE));
        let k=read(&mut t,root_parent(),pair(10,2),"new");t.reject_returned(&k).unwrap();ack(&mut t);
        assert!(t.parent_change_allowed());
    }
    #[test]
    fn c2_same_root_tree_reconstruction_keeps_owner_clock_and_exact_last_ack(){
        let mut owner_clock=clock();let p=pair(10,1);
        let old_token;let old_scope;let old_ack;let old_serial;let old_source;
        {
            let mut t=tree(&mut owner_clock);let registry=t.registry.unwrap();
            let a=read(&mut t,root_parent(),p,"a");old_token=a.clone();
            let old=t.stage(&a,pair(11,1),cat(&[]),32).unwrap();old_scope=old.scope.clone();
            t.adopt(&old).unwrap();ack(&mut t);
            assert_eq!(t.release(),Err(BUSY));t.collapse_leaf(&old_scope,pair(11,1)).unwrap();
            assert_eq!(t.disable(registry),Err(BUSY));old_ack=ack(&mut t);
            t.disable(registry).unwrap();old_serial=t.clock.serial;old_source=t.clock.source_floor;
            t.release().unwrap();assert_eq!(t.enable(cat(&["a"])),Err(BUSY));
            assert_eq!(t.ack(&old_ack),Err(STALE));
        }
        assert!(owner_clock.observe_released_root(p,p,old_serial-1,old_source).is_err());
        owner_clock.observe_released_root(p,pair(10,2),old_serial+5,old_source+5).unwrap();
        {
            let mut t=tree(&mut owner_clock);
            t.ack(&old_ack).unwrap();assert!(t.branch(&old_scope).is_err());
            assert_eq!(t.load(root_parent(),p,"a","detail"),Err(STALE));
            let fresh=read(&mut t,root_parent(),pair(10,2),"a");
            assert!(fresh.registry>old_token.registry&&fresh.nonce>old_token.nonce);
            assert_eq!(t.stage(&old_token,pair(17,1),cat(&[]),32),Err(STALE));
            let new=t.stage(&fresh,pair(17,1),cat(&[]),32).unwrap();
            assert!(new.scope.lease>old_scope.lease&&new.scope.source_incarnation>old_scope.source_incarnation);
            t.adopt(&new).unwrap();t.ack(&old_ack).unwrap();assert!(t.terminal.is_some());
            ack(&mut t);assert!(t.branch(&new.scope).is_ok());assert!(t.branch(&old_scope).is_err());
            // Dropping a family with a real mount does not release the clock.
        }
        assert!(matches!(Tree::new(&mut owner_clock),Err(BUSY)));
        assert_eq!(owner_clock.observe_released_root(pair(10,2),pair(10,3),100,100),Err(BUSY));
    }
    #[test]
    fn c2_serial_headroom_keeps_all_exact_collapse_terminals_before_positive_mint(){
        let mut owner_clock=RootLifetime::new(root(),pair(10,1),u64::MAX-4,10).unwrap();
        let mut t=tree(&mut owner_clock);
        let a=read(&mut t,root_parent(),pair(10,1),"a");
        let p=t.stage(&a,pair(11,1),cat(&[]),32).unwrap();assert_eq!(p.serial,u64::MAX-1);
        t.adopt(&p).unwrap();ack(&mut t);
        assert_eq!(t.load(root_parent(),pair(10,1),"b","detail"),Err(OUT_OF_RANGE));
        assert_eq!(t.reserve_leaf(&p.scope,p.pair,CONTROL_CHARGE+256),Err(OUT_OF_RANGE));
        assert!(t.pending.is_none()&&t.terminal.is_none()&&t.leaf_hold.is_none());
        assert_eq!(t.next(),Ok(u64::MAX));t.collapse_leaf(&p.scope,p.pair).unwrap();
        assert_eq!(t.terminal.as_ref().unwrap().serial,u64::MAX);ack(&mut t);
        t.disable(t.registry.unwrap()).unwrap();t.release().unwrap();
    }
}

#[cfg(test)]
#[path="owner_header_detail_tree_leaf_model.rs"]
mod leaf_model;
