// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual Actor/root Book and private Pair receipt/ACK. Live owner source
//! admission is separate from the historical in-process synthetic fixture.
//! Full retained marker, delivered EventTarget, exact owner thread and
//! independent provider witness/borrow lifecycle.
use super::*;
use super::super::super::{BranchScope,Delivery};
use wire::leaf_wire::{self,ActionKind,ActionV2,Effect,LeafPhase,LeafTerminalV2,Outcome};
use serde::Serialize;
use crate::host::ViewStamp;
use std::thread::ThreadId;
use crate::owner_header::Drawn;

const CONTROL:usize=super::super::super::CONTROL_CHARGE;

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
struct Witness{instance:u64,lifetime:u64,revision:u64}
impl Witness{
    fn wire(self)->ProviderWitness{ProviderWitness{instance:self.instance,lifetime:self.lifetime,revision:self.revision}}
    fn from_wire(w:ProviderWitness)->Self{Self{instance:w.instance,lifetime:w.lifetime,revision:w.revision}}

    fn valid(self)->bool{self.instance>0&&self.lifetime>0&&self.revision>0}
    fn successor(self,n:Self)->bool{self.instance==n.instance&&self.lifetime==n.lifetime&&self.revision.checked_add(1)==Some(n.revision)}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
struct ReturnedWitness{source:Witness,borrow:u64}
#[derive(Clone)]
struct Origin{pair:PairStamp,lease:NativeLease,header:Arc<h::HeaderRender>}
impl Origin{
    fn from_view(v:&RootView)->Result<Self,Code>{Ok(Self{pair:v.pair,lease:v.lease,header:v.spec.owner_header.clone().ok_or(STALE)?})}
    fn current(&self,v:&RootView)->bool{
        self.pair==v.pair&&self.lease==v.lease&&
        v.spec.owner_header.as_ref().is_some_and(|x|Arc::ptr_eq(x,&self.header))
    }
}
struct Slot{child:HeldPrivate,witness:Witness,borrow_floor:u64,layout:Option<Arc<()>>}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct HostLeafProof{pub(crate) origin:ViewStamp,pub(crate) drawn:Drawn,pub(crate) owner:ThreadId}
#[derive(Clone,Copy)]
struct HostTransport{proof:HostLeafProof,armed:bool,fired:bool,claimed:bool,tail:Option<LiveNativeTail>}
#[derive(Clone,Copy)]
pub(crate) struct NativeLeafUp{pub(crate) tag:u64,pub(crate) sequence:u64,pub(crate) time:u64,pub(crate) arrived:std::time::Instant}
#[derive(Clone,Copy)]
struct LiveNativeTail{up:NativeLeafUp,release_seen:bool,retired:bool}
#[derive(Clone,Copy)]
pub(crate) struct NativeLeafEdge{
    pub(crate) tag:u64,pub(crate) sequence:u64,pub(crate) time:u64,pub(crate) kind:u32,
    pub(crate) origin:u32,pub(crate) button:u32,pub(crate) flags:u32,pub(crate) pointer:u64,
    pub(crate) modifiers:u32,pub(crate) code:u32,pub(crate) geometry:[f32;4],pub(crate) text_len:u32,
}
impl NativeLeafEdge{
    fn matching_release(&self,up:NativeLeafUp)->bool{
        self.kind==5&&self.origin==2&&self.button==0&&self.flags==0&&self.pointer==1&&self.modifiers==0&&
            self.code==0&&self.geometry==[0.;4]&&self.text_len==0&&up.sequence.checked_add(1)==Some(self.sequence)&&
            self.time>=up.time&&self.tag>up.tag&&std::time::Instant::now().checked_duration_since(up.arrived).is_some_and(|d|d<std::time::Duration::from_secs(1))
    }
}

#[cfg(test)]pub(crate) struct HostLeafIntent{branch:BranchScope,action:LeafAction,witness:Witness}
#[derive(Clone,Copy)] pub(crate) struct HostLeafObservation(Witness);
#[derive(Clone)]
pub(crate) struct HostLeafReceipt(Arc<LeafReceiptV2>,usize);
impl HostLeafReceipt{
    pub(crate) fn root(&self)->&Scope{&self.0.root}
    pub(crate) fn canonical(&self)->Result<String,Code>{
        let shape=EventShape{version:2,receipt:&self.0};
        let n=measured(&shape)?;
        if wire_peak(&shape,2,CONTROL)?.checked_add(host_event_context(&self.0)?).ok_or(RANGE)?>self.1{return Err(RANGE)}
        let mut b=Vec::new();b.try_reserve_exact(n).map_err(|_|RANGE)?;
        if b.capacity()!=n{return Err(RANGE)}
        serde_json::to_writer(&mut b,&shape).map_err(|_|INVALID_SCHEMA)?;
        if b.len()!=n||b.capacity()!=n||leaf_wire::parse_core_event(&b)?!=*self.0{return Err(INVALID_SCHEMA)}
        String::from_utf8(b).map_err(|_|INVALID_SCHEMA)
    }
    // Bridge-owned canonical string and actual prepared C strings coexist.
    // Parser temporary and the one typed outward receipt are sized before mint.
    pub(crate) fn prepared_bytes(&self,canonical:usize,prepared:usize)->Result<(),Code>{
        let n=measured(&EventShape{version:2,receipt:&self.0})?;
        let limit=n.checked_add(n).and_then(|x|x.checked_add(self.root().instance.root.len()))
            .and_then(|x|x.checked_add("table_detail_tree_leaf_offer".len()+3)).ok_or(RANGE)?;
        let occupied=limit.checked_add(host_event_context(&self.0)?).and_then(|n|n.checked_add(crate::host::owner_header_detail_tree_host::c2_prepared_event_control_bytes())).ok_or(RANGE)?;
        if canonical!=n||canonical.checked_add(prepared).ok_or(RANGE)?!=limit||occupied>self.1{return Err(RANGE)}
        Ok(())
    }
}
struct Tx{
    receipt:Arc<LeafReceiptV2>,origin:Origin,prior:Witness,prior_borrow_floor:u64,prior_root_borrow_floor:u64,borrow:Option<u64>,
    post:Option<ReturnedWitness>,phase:LeafPhase,effect:Option<Effect>,returned:bool,
    terminal:Option<CoreTerminal>,prepared_terminal:Option<CoreTerminal>,control:ControlBudget,host:Option<HostTransport>,
}
pub(in crate::owner_header::detail_tree_model::actor) struct Core{
    slots:Vec<Slot>,tx:Option<Tx>,latest:Option<CoreTerminal>,
    uncertain:bool,closing:bool,orphan:Option<PrivateChild>,live:Option<live::LiveMode>,root_borrow_floor:u64,
}
#[derive(Clone)]
struct CoreTerminal{receipt:Arc<LeafReceiptV2>,outcome:Outcome,actual:PairStamp,capture:Witness,borrow:Option<u64>}
impl CoreTerminal{
    fn matches(&self,t:&LeafTerminalV2)->bool{self.receipt.as_ref()==&t.receipt&&self.outcome==t.outcome&&self.actual==t.actual}
    fn valid(&self)->bool{
        // No temporary owned wire receipt: action/stamp validation is shared.
        self.receipt.valid()&&self.capture.valid()&&self.borrow!=Some(0)&&((self.outcome==Outcome::Cancelled)==self.borrow.is_none())&&match self.outcome{Outcome::Committed=>self.receipt.committed_pair(self.actual),Outcome::Rejected|Outcome::Cancelled=>self.actual==self.receipt.expected}
    }
    fn view(&self)->TerminalRef<'_>{TerminalRef{receipt:&self.receipt,outcome:self.outcome,actual:self.actual}}
    // External caller/test-owned typed value, never retained as an extra
    // actor-owned receipt allocation.
    #[cfg(test)]fn wire(&self)->LeafTerminalV2{LeafTerminalV2{receipt:(*self.receipt).clone(),outcome:self.outcome,actual:self.actual}}
}
#[derive(Clone,Copy,Serialize)]
struct TerminalRef<'a>{receipt:&'a LeafReceiptV2,outcome:Outcome,actual:PairStamp}
#[derive(Clone,Copy,Serialize)]
struct DebtRef<'a>{receipt:&'a LeafReceiptV2,phase:LeafPhase,effect:Option<Effect>,returned:bool}
#[derive(Serialize)]
struct StateRef<'a>{version:u16,receipt:&'a LeafReceiptV2,debt:Option<DebtRef<'a>>,terminal:Option<TerminalRef<'a>>,last_ack:Option<TerminalRef<'a>>}
#[derive(Serialize)]
struct LiveStateRef<'a>{version:u16,receipt:&'a LeafReceiptV2,debt:Option<DebtRef<'a>>,terminal:Option<TerminalRef<'a>>,last_ack:Option<TerminalRef<'a>>,witness:ProviderWitness,borrow:Option<u64>}
// Raw tape + largest single strictly decoded typed member + decoder
// scratch/key. Actual live exact visitor drops each receipt-containing
// member before decoding another; do not discount the raw duplicate.
fn live_state_peak(v:&LiveStateRef<'_>)->Result<usize,Code>{
    let m=wire_meter(v,CONTROL)?;
    let mut field=measured(v.receipt)?.max(measured(&v.witness)?).max(measured(&v.borrow)?);
    if let Some(d)=v.debt.as_ref(){field=field.max(measured(d)?);}
    if let Some(t)=v.terminal.as_ref(){field=field.max(measured(t)?);}
    if let Some(t)=v.last_ack.as_ref(){field=field.max(measured(t)?);}
    let scratch=m.largest.max(32).checked_next_power_of_two().and_then(|n|n.checked_mul(2)).ok_or(RANGE)?;
    m.n.checked_add(field).and_then(|n|n.checked_add(scratch+16)).ok_or(RANGE)
}
/// One actual native delivered event and exact owner-thread posted claim.
/// The real receiver captures/queues on the owner thread; callers cannot
/// mint this authority from an outward receipt or an ordinary root request.
enum PostedClaim{
    #[cfg(test)]Fixture(actual_owner::Posted),
    Live{owner:ThreadId,serial:u64},
}
impl PostedClaim{
    fn matches(&self,r:&LeafReceiptV2,owner:ThreadId)->bool{match self{
        #[cfg(test)]Self::Fixture(p)=>p.matches(r,owner),
        Self::Live{owner:o,serial}=>*o==owner&&*serial==r.serial,
    }}
    fn ignored(&self)->bool{match self{
        #[cfg(test)]Self::Fixture(p)=>p.ignored(),
        Self::Live{..}=>false,
    }}
}

#[derive(Serialize)]
struct ControlOrigin{
    root_pair:PairStamp,session:u64,attachment:u64,scope_epoch:u64,geometry_epoch:u64,focus_epoch:u64,
    thread:String,interactive:bool,header_identity:u64,
}
impl Origin{
    fn control(&self)->ControlOrigin{ControlOrigin{
        root_pair:self.pair,session:self.lease.session,attachment:self.lease.attachment,scope_epoch:self.lease.scope_epoch,
        geometry_epoch:self.lease.geometry_epoch,focus_epoch:self.lease.focus_epoch,thread:format!("{:?}",self.lease.thread),
        interactive:self.lease.interactive,header_identity:Arc::as_ptr(&self.header) as usize as u64,
    }}
}
#[derive(Serialize)]
struct EventShape<'a>{version:u16,receipt:&'a LeafReceiptV2}
#[derive(Serialize)]
struct AckEnvelope<'a>{op:&'static str,detail_tree:AckFields<'a>}
#[derive(Serialize)]
struct AckFields<'a>{version:u16,kind:&'static str,terminal:AckUnion<'a>}
#[derive(Serialize)]
struct AckUnion<'a>{kind:&'static str,leaf:TerminalRef<'a>}
fn ack_ref(t:TerminalRef<'_>)->AckEnvelope<'_>{
    AckEnvelope{op:"detail_tree",detail_tree:AckFields{version:2,kind:"ack",terminal:AckUnion{kind:"leaf",leaf:t}}}
}
fn ack_shape(t:&LeafTerminalV2)->AckEnvelope<'_>{
    ack_ref(TerminalRef{receipt:&t.receipt,outcome:t.outcome,actual:t.actual})
}
#[derive(Clone,Copy,Serialize)]
struct SelectionControl<'a>{epoch:u64,target:Option<&'a BodyTarget>}
#[derive(Clone,Copy,Serialize)]
struct MetaControl<'a>{kind:&'static str,selection_mode:SelectionMode,clear_selection:bool,selection:SelectionControl<'a>}
#[derive(Serialize)]
struct NextPublicationControl<'a>{serial:u64,kind:h::PublicationKind,scope:&'a Scope,prior:h::Prior,actual:PairStamp}
#[derive(Serialize)]
struct PermitControl<'a>{
    private_scope:&'a Scope,old_publication:&'a PublicationId,next_publication:NextPublicationControl<'a>,
    private_serial:u64,hold_serial:u64,expected:PairStamp,replacement_ceiling:usize,old_read_bytes:usize,
    old_meta:&'a LeafMeta,next_meta:MetaControl<'a>,source:Witness,returned:ReturnedWitness,
    origin:ControlOrigin,
}
// Count conservative canonical control sizes without an unbounded Vec.
// Includes held owned copies and one prospective read/callback encoding.
// This is serialized control accounting, not a process RSS assertion.
struct ControlCount{n:usize,overflow:bool}
impl std::io::Write for ControlCount{
    fn write(&mut self,b:&[u8])->std::io::Result<usize>{
        if let Some(n)=self.n.checked_add(b.len()).filter(|n|*n<=CONTROL){self.n=n;Ok(b.len())}
        else{self.overflow=true;Err(std::io::Error::other("held aggregate leaf control"))}
    }
    fn flush(&mut self)->std::io::Result<()>{Ok(())}
}
impl ControlCount{
    fn charge<T:Serialize>(&mut self,v:&T)->Result<(),Code>{
        serde_json::to_writer(&mut *self,v).map_err(|_|if self.overflow{RANGE}else{INVALID_SCHEMA})
    }
    fn add(&mut self,n:usize)->Result<(),Code>{self.n=self.n.checked_add(n).filter(|n|*n<=CONTROL).ok_or(RANGE)?;Ok(())}
}
fn measured<T:Serialize>(v:&T)->Result<usize,Code>{let mut c=ControlCount{n:0,overflow:false};c.charge(v)?;Ok(c.n)}
struct ActiveIdentityMeter;
impl leaf_wire::IdentityMeasure for ActiveIdentityMeter{
    fn measure<T:Serialize>(&mut self,v:&T)->Result<usize,Code>{measured(v)}
}
// A streaming count of the actual canonical bytes and largest quoted
// lexical token. The strict named decoder may keep a scratch buffer while
// decoded owned typed fields and the raw tape coexist. Charge conservative
// round-up (not process RSS); no unbounded Value or copied sizing tape.
struct WireMeter{n:usize,limit:usize,token:usize,largest:usize,quoted:bool,escaped:bool,overflow:bool}
impl std::io::Write for WireMeter{
    fn write(&mut self,b:&[u8])->std::io::Result<usize>{
        let Some(n)=self.n.checked_add(b.len()).filter(|n|*n<=self.limit)else{
            self.overflow=true;return Err(std::io::Error::other("detail control wire bound"))
        };
        self.n=n;
        for &c in b{
            if self.quoted{
                self.token+=1;
                if self.escaped{self.escaped=false}
                else if c==b'\\'{self.escaped=true}
                else if c==b'"'{self.largest=self.largest.max(self.token);self.quoted=false;self.token=0}
            }else if c==b'"'{self.quoted=true;self.token=1}
        }
        Ok(b.len())
    }
    fn flush(&mut self)->std::io::Result<()>{Ok(())}
}
fn wire_meter<T:Serialize>(v:&T,limit:usize)->Result<WireMeter,Code>{
    let mut m=WireMeter{n:0,limit,token:0,largest:0,quoted:false,escaped:false,overflow:false};
    serde_json::to_writer(&mut m,v).map_err(|_|if m.overflow{RANGE}else{INVALID_SCHEMA})?;
    if m.quoted||m.escaped{return Err(INVALID_SCHEMA)}Ok(m)
}
fn wire_peak<T:Serialize>(v:&T,copies:usize,limit:usize)->Result<usize,Code>{
    let m=wire_meter(v,limit)?;
    // A complete owned parsed shape is no larger than canonical-measured
    // fields under this accounting convention. Decoder scratch is charged
    // separately using twice next power-of-two of quoted token bytes.
    let scratch=m.largest.max(32).checked_next_power_of_two().and_then(|n|n.checked_mul(2)).ok_or(RANGE)?;
    m.n.checked_mul(copies).and_then(|n|n.checked_add(scratch)).ok_or(RANGE)
}
fn bound_bytes<T:Serialize>(v:&T,limit:usize)->Result<Vec<u8>,Code>{
    let n=wire_meter(v,limit)?.n;let mut b=Vec::new();
    b.try_reserve_exact(n).map_err(|_|RANGE)?;
    if b.capacity()!=n{return Err(RANGE)}
    serde_json::to_writer(&mut b,v).map_err(|_|INVALID_SCHEMA)?;
    if b.len()!=n||b.capacity()!=n{return Err(RANGE)}Ok(b)
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
struct ControlBudget{base:usize,state:usize,event:usize,ack:usize,family:usize,ingress:usize,receipt:usize,total:usize}
fn control_sum(base:usize,peak:usize)->Result<usize,Code>{
    base.checked_add(peak).filter(|n|*n<=CONTROL).ok_or(RANGE)
}
impl ControlBudget{
    fn checked(base:usize,state:usize,event:usize,ack:usize,family:usize,ingress:usize,receipt:usize)->Result<Self,Code>{
        let peak=state.max(event).max(ack).max(family).max(ingress).max(receipt);
        let total=control_sum(base,peak)?;
        Ok(Self{base,state,event,ack,family,ingress,receipt,total})
    }
    fn valid(self)->bool{Self::checked(self.base,self.state,self.event,self.ack,self.family,self.ingress,self.receipt)==Ok(self)}
}
fn largest_next(r:&LeafReceiptV2)->Result<PairStamp,Code>{
    let mut p=r.expected;
    p.body.version.revision=p.body.version.revision.checked_add(1).ok_or(RANGE)?;
    p.body.data_epoch=p.body.data_epoch.checked_add(1).ok_or(RANGE)?;
    if matches!(r.action.kind,ActionKind::ApplyFilter|ActionKind::ClearFilter){p.header.filters=u64::MAX}
    Ok(p)
}
#[derive(Serialize)]
struct IngressControl{version:u16,kind:&'static str,witness:Option<ProviderWitness>,borrow:Option<u64>,effect:Option<Effect>,actual:Option<PairStamp>}
#[derive(Serialize)]
struct HoldControl<'a>{scope:&'a BranchScope,serial:u64,expected:PairStamp,replacement_ceiling:usize}
#[derive(Serialize)]
struct TerminalControl{receipt_identity:u64,outcome:Outcome,actual:PairStamp}
fn prospective_receipt(t:&Tree<'_>,branch:&BranchScope,mount:&Publication,expected:PairStamp,a:&LeafAction)->Result<LeafReceiptV2,Code>{
    Ok(LeafReceiptV2{serial:t.next()?,root:t.root.clone(),registry:t.registry.ok_or(STALE)?,branch:branch.clone(),
        mount:mount.clone(),expected,action:action_wire(a)})
}
fn action_wire(a:&LeafAction)->ActionV2{
    match a{
        LeafAction::ApplyFilter{column,criterion}=>ActionV2{kind:ActionKind::ApplyFilter,column:Some(column.clone()),criterion:Some(criterion.clone()),target:None},
        LeafAction::ClearFilter{column}=>ActionV2{kind:ActionKind::ClearFilter,column:Some(column.clone()),criterion:None,target:None},
        LeafAction::Select{target}=>ActionV2{kind:ActionKind::Select,column:None,criterion:None,target:Some(target.clone())},
        LeafAction::ClearSelection=>ActionV2{kind:ActionKind::ClearSelection,column:None,criterion:None,target:None},
    }
}
// RootView owns a distinct Scope (root_projection clones it), a pair,
// native lease and Arc<Spec> descriptor. Spec/root body is shared existing
// root data, not another owned leaf receipt or new mount. Account each
// actual detached scope canonical bytes plus fixed owned proof descriptor.
fn owned_scope_control(scope:&Scope)->Result<usize,Code>{
    measured(scope)?.checked_add(std::mem::size_of::<Scope>()).ok_or(RANGE)
}
fn root_view_control(scope:&Scope,views:usize)->Result<usize,Code>{
    measured(scope)?.checked_add(std::mem::size_of::<RootView>())
        .and_then(|n|n.checked_mul(views)).ok_or(RANGE)
}
fn owner_root_context(scope:&Scope,live:bool,views:usize)->Result<usize,Code>{
    // Live detail_tree_v2_wire_request owns its cloned root Scope, and
    // c2_dispatch_v2 owns the second clone through request_live. The caller's
    // typed request is separate. call_leaf_core_on_match's temporary actual
    // RootView drops at proof closure return BEFORE f; the supplied v stays.
    let detached=if live{owned_scope_control(scope)?.checked_mul(2).ok_or(RANGE)?}else{0};
    detached.checked_add(root_view_control(scope,views)?).ok_or(RANGE)
}
fn owner_phase(scope:&Scope,live:bool,work:usize)->Result<usize,Code>{
    work.checked_add(owner_root_context(scope,live,1)?).ok_or(RANGE)
}
fn owner_proof_phase(scope:&Scope,live:bool,input:usize)->Result<usize,Code>{
    input.checked_add(owner_root_context(scope,live,2)?).ok_or(RANGE)
}
fn host_event_context(r:&LeafReceiptV2)->Result<usize,Code>{
    // Host still owns exact root Scope, copied proof/Drawn/origin during
    // canonical/prepare/arm. The current worker HostTransport is in base.
    owned_scope_control(&r.root)?.checked_add(2*std::mem::size_of::<HostLeafProof>()+
        std::mem::size_of::<ViewStamp>()+std::mem::size_of::<Drawn>()+std::mem::size_of::<String>()).ok_or(RANGE)
}
fn host_offer_context(r:&LeafReceiptV2)->Result<usize,Code>{
    // Actual LeafIntent.publication remains owned in live_leaf_offer while
    // i.action moves into permit, and host + queue each retain root Scope.
    let scope=owned_scope_control(&r.root)?;let marker=measured(&r.mount)?;let scalars=measured(&(r.registry,r.serial,r.expected,u64::MAX))?;
    host_event_context(r)?.checked_add(scope).and_then(|n|n.checked_add(marker))
        .and_then(|n|n.checked_add(scalars))
        .and_then(|n|n.checked_add(std::mem::size_of::<NativeLeafUp>())).ok_or(RANGE)
}
fn receipt_phase_peak(r:&LeafReceiptV2,host:bool)->Result<usize,Code>{
    // Offer proof receives v and independent actual while both detached
    // host/queue scopes and marker publication are owned. The second view
    // is dropped before f/actual receipt encoding; only first view remains.
    let context=if host{host_offer_context(r)?}else{0};
    let one=root_view_control(&r.root,1)?;let two=root_view_control(&r.root,2)?;
    let proof=context.checked_add(two).ok_or(RANGE)?;
    let encode=wire_peak(r,2,CONTROL)?.checked_add(context)
        .and_then(|n|n.checked_add(one)).ok_or(RANGE)?;
    Ok(proof.max(encode))
}
fn host_event_peak(r:&LeafReceiptV2)->Result<usize,Code>{
    let shape=EventShape{version:2,receipt:r};let event=measured(&shape)?;
    let fixed=host_event_context(r)?;
    // canonical parser drops parsed owned response before C strings; raw
    // canonical String drops when prepared construction returns.
    let parse=wire_peak(&shape,2,CONTROL)?.checked_add(fixed).ok_or(RANGE)?;
    let cstrings=event.checked_add(r.root.instance.root.len()).and_then(|n|n.checked_add("table_detail_tree_leaf_offer".len()+3))
        .and_then(|n|n.checked_add(crate::host::owner_header_detail_tree_host::c2_prepared_event_control_bytes())).ok_or(RANGE)?;
    let build=cstrings.checked_add(event).and_then(|n|n.checked_add(fixed)).ok_or(RANGE)?;
    // During real arm PreparedEvent still lives, canonical String no longer
    // does. Host root is retained and both independent root proof views
    // coexist momentarily. Later fired/cleanup clones one worker root Scope,
    // but no PreparedEvent remains after fire / failed known preparation.
    let views=root_view_control(&r.root,2)?;
    let arm=cstrings.checked_add(fixed).and_then(|n|n.checked_add(views)).ok_or(RANGE)?;
    let settle=fixed.checked_add(owned_scope_control(&r.root)?).and_then(|n|n.checked_add(views)).ok_or(RANGE)?;
    Ok(parse.max(build).max(arm).max(settle))
}
fn control_bound(r:&LeafReceiptV2,slot:&Slot,o:&Origin,latest:Option<&CoreTerminal>,host:bool,live:bool,t:&Tree<'_>)->Result<ControlBudget,Code>{
    let c=&slot.child;
    let (scope,id,serial,read,meta)=match c.active.as_ref(){
        Some(x)=>(&x.internal_scope,&x.internal_publication,x.private_serial,x.old_read_bytes,&x.meta),
        None=>(&c.child.internal_scope,c.child.internal_publication.as_ref().ok_or(STALE)?,c.child.headers.serial,c.read_bytes,&c.meta),
    };
    let max=largest_next(r)?;
    let next=NextPublicationControl{serial:serial.checked_add(1).ok_or(RANGE)?,kind:h::PublicationKind::Refresh,scope:&id.scope,
        prior:h::Prior{header:Some(r.expected.header),body:r.expected.body},actual:max};
    let mut next_meta=MetaControl{kind:meta.kind,selection_mode:meta.selection_mode,clear_selection:meta.clear_selection,
        selection:SelectionControl{epoch:u64::MAX,target:meta.selection.target.as_ref()}};
    if let Some(a)=r.action.target.as_ref(){
        let candidate=MetaControl{selection:SelectionControl{epoch:u64::MAX,target:Some(a)},..next_meta};
        if measured(&candidate)?>measured(&next_meta)?{next_meta=candidate}
    }
    // The exact same provider instance/lifetime and checked successor revision
    // cannot grow into arbitrary u64 values. Borrow remains unknown until Begin.
    let source=Witness{revision:slot.witness.revision.checked_add(1).ok_or(RANGE)?,..slot.witness};
    let pc=PermitControl{private_scope:scope,old_publication:id,next_publication:next,
        private_serial:serial,hold_serial:r.serial,expected:r.expected,replacement_ceiling:CEILING,old_read_bytes:read,
        old_meta:meta,next_meta,source,returned:ReturnedWitness{source,borrow:u64::MAX},origin:o.control()};
    let future_terminal=TerminalRef{receipt:r,outcome:Outcome::Committed,actual:max};
    let future_debt=DebtRef{receipt:r,phase:LeafPhase::Uncertain,effect:Some(Effect::NotApplied),returned:false};
    let hold=HoldControl{scope:&r.branch,serial:r.serial,expected:r.expected,replacement_ceiling:CEILING};
    let mut q=ControlCount{n:0,overflow:false};
    // Root Tx/permit/host share the ONE full immutable receipt, including its
    // mount. Tree and permit share the ONE exact immutable LeafHold. Actual
    // separate action/private identity/staged metadata ownership is charged.
    q.charge(r)?;q.charge(&hold)?;q.charge(&r.action)?;q.charge(&pc)?;
    q.add(5*std::mem::size_of::<Arc<LeafReceiptV2>>()+3*std::mem::size_of::<Arc<super::super::super::LeafHold>>())?;
    q.charge(&TerminalControl{receipt_identity:u64::MAX,outcome:Outcome::Committed,actual:max})?;
    q.charge(&(LeafPhase::Uncertain,Some(Effect::NotApplied),false,false,u64::MAX,u64::MAX,u64::MAX,u64::MAX,u64::MAX,u64::MAX))?;
    // Exact old read AND latest leaf remain owned, even when only newer
    // emitted. Extra raw/parsed copies are accounted in relevant phase only.
    let last_read=if live{t.clock.last_ack.as_ref()}else{None};
    if let Some(old)=last_read{q.charge(old)?;}
    if let Some(old)=latest{
        q.charge(&old.view())?;
        if live{q.charge(&(old.capture.wire(),old.borrow))?;}
    }
    if host{q.add(std::mem::size_of::<HostTransport>())?;}
    if live{
        // Current prospective terminal capture/borrow, root captured mode
        // and latest read witness/serial, retained separately from permit.
        q.charge(&(source.wire(),Some(u64::MAX)))?;
        q.add(std::mem::size_of::<PostedClaim>())?;
        // LiveMode.last_read stores numeric witness/serial; reserve exact
        // actual fixed struct width even when absent.
        q.add(std::mem::size_of::<Option<(u64,Option<Witness>)>>())?;
    }
    let state_peak=if live{
        let a=LiveStateRef{version:2,receipt:r,debt:None,terminal:Some(future_terminal),last_ack:None,witness:source.wire(),borrow:Some(u64::MAX)};
        let b=LiveStateRef{version:2,receipt:r,debt:Some(future_debt),terminal:None,last_ack:None,witness:source.wire(),borrow:Some(u64::MAX)};
        let mut n=live_state_peak(&a)?.max(live_state_peak(&b)?);
        if let Some(old)=latest{
            let h=LiveStateRef{version:2,receipt:&old.receipt,debt:None,terminal:None,last_ack:Some(old.view()),witness:old.capture.wire(),borrow:old.borrow};
            n=n.max(live_state_peak(&h)?);
        }
        n
    }else{
        let a=StateRef{version:2,receipt:r,debt:None,terminal:Some(future_terminal),last_ack:None};
        let b=StateRef{version:2,receipt:r,debt:Some(future_debt),terminal:None,last_ack:None};
        let mut n=wire_peak(&a,2,CONTROL)?.max(wire_peak(&b,2,CONTROL)?);
        if let Some(old)=latest{
            n=n.max(wire_peak(&StateRef{version:2,receipt:&old.receipt,debt:None,terminal:None,last_ack:Some(old.view())},2,CONTROL)?);
        }
        n
    };
    let state_peak=owner_phase(&r.root,live,state_peak)?;
    let event_peak=if host{host_event_peak(r)?}else{wire_peak(&EventShape{version:2,receipt:r},2,CONTROL)?};
    // ACK retains incoming typed term and canonical raw; live strictly
    // compares one nested typed leaf at a time. Nonlive keeps all three full
    // forms. Live input capture/borrow fields are additional because the
    // internal exact ACK proof shape omits them.
    let input_witness=ProviderWitness{instance:u64::MAX,lifetime:u64::MAX,revision:u64::MAX};
    let ack_extra=if live{measured(&(input_witness,Some(u64::MAX)))?}else{0};
    let mut ack_peak=if live{active_ack_peak(future_terminal,ack_extra,"prospective_current")?}else{
        let future_ack=ack_ref(future_terminal);
        owner_phase(&r.root,live,wire_peak(&future_ack,3,CONTROL)?.checked_add(ack_extra).ok_or(RANGE)?)?
            .max(owner_proof_phase(&r.root,live,measured(&future_ack)?.checked_add(ack_extra).ok_or(RANGE)?)?)
    };
    if let Some(old)=latest{
        let extra=ack_extra;
        ack_peak=ack_peak.max(if live{active_ack_peak(old.view(),extra,"prospective_history")?}else{
            let old_ack=ack_ref(old.view());
            owner_phase(&r.root,live,wire_peak(&old_ack,3,CONTROL)?.checked_add(extra).ok_or(RANGE)?)?
                .max(owner_proof_phase(&r.root,live,measured(&old_ack)?.checked_add(extra).ok_or(RANGE)?)?)
        });
    }
    // Historical read ACK is an input-only exact readback, never serializes
    // a new leaf proof and never releases the active tx.
    if let Some(old)=last_read{
        let read_ack_peak=owner_proof_phase(&r.root,live,measured(old)?.checked_add(ack_extra).ok_or(RANGE)?)?;
        #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("ack_read peak={read_ack_peak} cap={CONTROL}"));
        ack_peak=ack_peak.max(read_ack_peak);
    }
    let family_peak=if live{live::leaf_family_peak(t,future_debt,future_terminal,latest)?}else{0};
    // Begin/effect/Returned/Resolve/Adopt/Child ingress owns a typed receipt
    // and scalar controls. Detached payload roles have their independently
    // reserved read buffers. LeafState drops exact matched input receipt
    // before response; stale inputs never gain the shared retained receipt.
    let stage_input=IngressControl{version:2,kind:"leaf_pre_effect_decline",witness:Some(input_witness),borrow:Some(u64::MAX),
        effect:Some(Effect::NotApplied),actual:Some(live::widest_pair(max))};
    let input=measured(r)?.max(if let Some(old)=latest{measured(old.receipt.as_ref())?}else{0})
        .checked_add(measured(&stage_input)?).ok_or(RANGE)?;
    let ingress=owner_proof_phase(&r.root,live,input)?;
    let receipt=receipt_phase_peak(r,host)?;
    #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("base={} state={state_peak} event={event_peak} ack={ack_peak} family={family_peak} ingress={ingress} receipt={receipt} cap={CONTROL}",q.n));
    ControlBudget::checked(q.n,state_peak,event_peak,ack_peak,family_peak,ingress,receipt)
}
// Active live ACK keeps the caller's typed term, canonical internal raw
// and witness/borrow charge. Only the second full decoded proof is replaced
// by the same recursive expected identity comparator as active family.
fn active_ack_peak(t:TerminalRef<'_>,extra:usize,_role:&'static str)->Result<usize,Code>{
    // The measured/encoded AckEnvelope (which includes its TerminalRef)
    // is a separate phase from nested decode, not an uncharged live alias.
    let m={let shape=ack_ref(t);wire_meter(&shape,CONTROL)?};
    let peak=leaf_wire::active_ack_nested_peak(&mut ActiveIdentityMeter,leaf_wire::FamilyTermProof::Leaf(t.receipt,t.outcome,t.actual))?;
    let serialize_descriptor=std::mem::size_of::<AckEnvelope<'_>>()+std::mem::size_of::<TerminalRef<'_>>()+
        std::mem::size_of::<&AckEnvelope<'_>>()+std::mem::size_of::<WireMeter>()+
        std::mem::size_of::<serde_json::Serializer<&mut WireMeter>>().max(std::mem::size_of::<serde_json::Serializer<&mut Vec<u8>>>());
    // Raw Vec survives the decode; conservatively charge its descriptor and
    // the larger of disjoint serializer and recursive verifier descriptors.
    // Largest typed decoded leaf/scratch are still fully charged even when
    // the serializer wins this max. Same helper for admission and actual ACK.
    let raw_descriptor=std::mem::size_of::<Vec<u8>>();
    let descriptor=peak.descriptor.max(serialize_descriptor).checked_add(raw_descriptor).ok_or(RANGE)?;
    let scratch=m.largest.max(32).checked_next_power_of_two().and_then(|n|n.checked_mul(2)).ok_or(RANGE)?;
    let work=m.n.checked_mul(2).and_then(|n|n.checked_add(peak.member)).and_then(|n|n.checked_add(scratch))
        .and_then(|n|n.checked_add(descriptor)).and_then(|n|n.checked_add(extra)).ok_or(RANGE)?;
    let encoded=owner_phase(&t.receipt.root,true,work)?;
    let proof=owner_proof_phase(&t.receipt.root,true,m.n.checked_add(extra).ok_or(RANGE)?)?;
    let total=encoded.max(proof);
    #[cfg(test)]{
        let old=owner_phase(&t.receipt.root,true,m.n.checked_mul(3).and_then(|n|n.checked_add(scratch)).and_then(|n|n.checked_add(extra)).ok_or(RANGE)?)?.max(proof);
        crate::owner_header::detail_tree_model::c2_control_trace(format_args!("ack_stream role={_role} raw={} incoming={} member={} largest={} scratch={scratch} nested_descriptor={} serialize_descriptor={serialize_descriptor} raw_descriptor={raw_descriptor} descriptor={descriptor} extra={extra} encoded={encoded} proof={proof} old={old} new={total} cap={CONTROL}",m.n,m.n,peak.member,m.largest,peak.descriptor));
    }
    Ok(total)
}
fn receipt_check(r:&LeafReceiptV2)->Result<(),Code>{
    if !r.valid(){return Err(INVALID_SCHEMA)}
    let b=bound_bytes(r,CONTROL)?;
    if b.len()>CONTROL{return Err(RANGE)}
    leaf_wire::verify_core_receipt(&b,r)
}
impl Core{
    fn new()->Self{Self{slots:vec![],tx:None,latest:None,uncertain:false,closing:false,orphan:None,live:None,root_borrow_floor:0}}
    fn slot_index(&self,b:&BranchScope)->Result<usize,Code>{
        self.slots.iter().position(|x|&x.child.mount().scope==b).ok_or(STALE)
    }
    fn stable_slot(t:&Tree<'_>,s:&Slot)->Result<(),Code>{
        let a=&s.child;
        if a.active.is_some()||a.staged.is_some()||a.negative||a.adopted_pending||a.unknown{return Err(BUSY)}
        let p=HeldPrivate::checked_child(&a.child,PublicationPhase::Adopted)?;
        let m=t.branch(&a.mount().scope)?;
        if m.publication!=*a.mount()||m.pair!=p.stamp()||m.catalogue!=a.catalogue||
            super::super::super::charged(a.read_bytes,&a.catalogue)?!=m.charge{return Err(STALE)}
        a.meta.validate(p)?;Ok(())
    }
    fn mapping(&self,t:&Tree<'_>,except:Option<usize>)->Result<(),Code>{
        if self.uncertain||self.orphan.is_some()||self.slots.len()!=t.mounted.len(){return Err(BUSY)}
        if let Some(l)=self.live.as_ref(){l.check_pending(t)?;}
        for (i,a) in self.slots.iter().enumerate(){
            if self.slots[..i].iter().any(|b|b.child.mount().scope==a.child.mount().scope||b.child.child.node.name==a.child.child.node.name||b.child.child.internal_scope==a.child.child.internal_scope){return Err(STALE)}
            if Some(i)!=except{Self::stable_slot(t,a)?;}
        }Ok(())
    }
    fn poison(&mut self){
        self.uncertain=true;
        if let Some(x)=self.tx.as_mut(){x.phase=LeafPhase::Uncertain;}
    }
    fn exact_id(&self,r:&LeafReceiptV2)->Result<&Tx,Code>{
        self.tx.as_ref().filter(|x|x.receipt.as_ref()==r).ok_or(STALE)
    }
    fn check(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<usize,Code>{
        self.exact_id(r)?;
        if self.uncertain||self.orphan.is_some()||self.tx.as_ref().is_none_or(|x|x.phase==LeafPhase::Uncertain){return Err(BUSY)}
        let result=(||{
            let tx=self.tx.as_ref().ok_or(STALE)?;
            if !tx.origin.current(v)||r.root!=v.scope||r.root!=t.root||r.registry!=t.registry.ok_or(STALE)?{return Err(STALE)}
            if self.latest.as_ref().is_some_and(|a|!self.history_exact(t,a)||a.receipt.serial>=r.serial){return Err(STALE)}
            let i=self.slot_index(&r.branch)?;
            self.mapping(t,Some(i))?;
            let s=&mut self.slots[i];s.child.exact(t,r.serial)?;let x=s.child.active.as_ref().ok_or(STALE)?;
            if x.receipt.as_ref().is_none_or(|id|!Arc::ptr_eq(id,&tx.receipt)||id.as_ref()!=r)||x.hold.expected!=r.expected||x.mount()?!=&r.mount||s.witness!=tx.prior{return Err(STALE)}
            // Verify actual private canonical phase at every exact positive step,
            // including synthetic effect and return; a prior/staged mismatch
            // never permits a corrected retry.
            if let Some(staged)=s.child.staged.as_ref(){
                let phase=if s.child.adopted_pending{PublicationPhase::Adopted}else{PublicationPhase::PendingAdoption};
                let p=HeldPrivate::checked_child(&s.child.child,phase)?;
                if s.child.child.internal_publication.as_ref()!=Some(&staged.id)||!Arc::ptr_eq(&p.spec,&staged.pair.spec)||!p.same_content(&staged.pair)?||
                    self.live.is_some()&&staged.next_capture!=tx.post.map(|o|o.source.wire()){return Err(STALE)}
            }else{
                x.check_private(&s.child.child.headers,&s.child.child.raw,&s.child.child.node,s.child.child.internal_scope.document_generation)?;
            }
            // Actual leaf custody, not merely structurally valid wire terminal.
            // Every exact current phase binds the synthetic observed borrow,
            // effect/return and actual paired private phase/readback identity.
            let tx=self.tx.as_ref().ok_or(STALE)?;
            let slot=&self.slots[i];let c=&slot.child;
            if slot.borrow_floor!=tx.borrow.unwrap_or(tx.prior_borrow_floor)||self.live.is_some()&&self.root_borrow_floor!=tx.borrow.unwrap_or(tx.prior_root_borrow_floor)||tx.prepared_terminal.is_some(){return Err(STALE)}
            if let Some(p)=tx.host{
                if p.proof.drawn.pair!=v.pair||p.proof.drawn.lease!=v.lease||p.proof.owner!=v.lease.thread||
                    p.fired&&!p.armed||tx.phase!=LeafPhase::Issued&&!p.fired||p.claimed&&!p.fired||
                    self.live.is_some()!=p.tail.is_some()||p.tail.is_some_and(|t|t.retired&&p.claimed)||
                    matches!(tx.phase,LeafPhase::Borrowed|LeafPhase::Returned|LeafPhase::Staged)&&!p.claimed{return Err(STALE)}
            }
            let phase_ok=match tx.phase{
                LeafPhase::Issued|LeafPhase::Delivered=>tx.borrow.is_none()&&tx.post.is_none()&&tx.effect.is_none()&&!tx.returned,
                LeafPhase::Borrowed=>tx.borrow.is_some_and(|n|n>tx.prior_borrow_floor)&&tx.post.is_none()&&!tx.returned&&tx.effect!=Some(Effect::Unknown),
                LeafPhase::Returned|LeafPhase::Staged=>tx.returned&&tx.borrow.is_some_and(|n|n>tx.prior_borrow_floor)&&tx.post.is_some_and(|w|tx.borrow==Some(w.borrow)&&match tx.effect{
                    Some(Effect::Committed)=>tx.prior.successor(w.source),
                    Some(Effect::NotApplied|Effect::Rejected)=>tx.prior==w.source,
                    _=>false,
                }),
                LeafPhase::Uncertain=>false,
            };
            if !phase_ok||tx.phase==LeafPhase::Staged&&tx.effect!=Some(Effect::Committed)||c.staged.is_some()!=(tx.phase==LeafPhase::Staged)||c.adopted_pending&&tx.terminal.is_none()||c.negative&&tx.terminal.is_none(){return Err(STALE)}
            if let Some(terminal)=tx.terminal.as_ref(){
                if !Arc::ptr_eq(&terminal.receipt,&tx.receipt)||!terminal.valid()||terminal.capture!=tx.post.map_or(tx.prior,|w|w.source)||terminal.borrow!=tx.borrow{return Err(STALE)}
                let exact=match terminal.outcome{
                    Outcome::Committed=>tx.phase==LeafPhase::Staged&&tx.effect==Some(Effect::Committed)&&c.adopted_pending&&!c.negative&&
                        c.staged.as_ref().is_some_and(|s|s.pair.stamp()==terminal.actual),
                    Outcome::Cancelled=>tx.phase==LeafPhase::Delivered&&c.negative&&!c.adopted_pending&&c.staged.is_none()&&terminal.actual==r.expected,
                    Outcome::Rejected=>tx.phase==LeafPhase::Returned&&matches!(tx.effect,Some(Effect::NotApplied|Effect::Rejected))&&c.negative&&!c.adopted_pending&&
                        c.staged.is_none()&&terminal.actual==r.expected,
                };
                if !exact{return Err(STALE)}
            }
            if !tx.control.valid()||control_bound(r,slot,&tx.origin,self.latest.as_ref(),tx.host.is_some(),self.live.is_some(),t)?!=tx.control{return Err(RANGE)}
            if self.live.is_some(){
                live::leaf_mount_controls(t,&self.slots)?;
                live::read_close_headroom(t,Some(TerminalRef{receipt:r,outcome:Outcome::Committed,actual:largest_next(r)?}),None)?;
            }
            Ok(i)
        })();
        match result{Ok(i)=>Ok(i),Err(_)=>{self.poison();Err(BUSY)}}
    }
    fn observed(&mut self,r:&LeafReceiptV2,w:ReturnedWitness)->Result<(),Code>{
        let x=self.exact_id(r)?;
        if x.post!=Some(w)||!x.returned{self.poison();return Err(BUSY)}Ok(())
    }
    #[cfg(test)]fn offer(&mut self,t:&mut Tree<'_>,v:&RootView,b:&BranchScope,a:LeafAction,w:Witness)->Result<Option<LeafReceiptV2>,Code>{
        self.offer_mode(t,v,b,a,w,None,None).map(|r|r.map(|(r,_)|r.as_ref().clone()))
    }
    fn offer_mode(&mut self,t:&mut Tree<'_>,v:&RootView,b:&BranchScope,a:LeafAction,w:Witness,host:Option<HostLeafProof>,up:Option<NativeLeafUp>)->Result<Option<(Arc<LeafReceiptV2>,usize)>,Code>{
        if self.closing||self.tx.is_some()||self.uncertain||!v.lease.interactive{return Err(BUSY)}
        if self.live.is_some()!=up.is_some()||up.is_some_and(|u|u.tag==0||u.sequence==0){return Err(STALE)}
        self.mapping(t,None)?;
        let i=self.slot_index(b)?;let s=&self.slots[i];
        if s.witness!=w||!w.valid(){return Err(STALE)}
        let c=&s.child;let p=HeldPrivate::checked_child(&c.child,PublicationPhase::Adopted)?;
        let lease=c.child.raw.lease(&c.child.node.name).ok_or(STALE)?;
        if self.live.is_some(){
            // A detached private Pair has a bound attachment/session/scope,
            // not a second physical viewport. The actual retained marker
            // proves the full CURRENT root geometry and exact Drawn first.
            if lease.session!=v.lease.session||lease.attachment!=v.lease.attachment||lease.thread!=v.lease.thread||lease.scope_epoch!=v.lease.scope_epoch{return Err(STALE)}
        }else if lease!=v.lease{return Err(STALE)}
        if !admits(&c.meta,p,&a)?{return Ok(None)}
        if w.revision==u64::MAX||s.borrow_floor==u64::MAX||self.live.is_some()&&self.root_borrow_floor==u64::MAX{return Err(RANGE)}
        let r=prospective_receipt(t,b,c.mount(),p.stamp(),&a)?;
        if self.latest.as_ref().is_some_and(|a|!self.history_exact(t,a)||a.receipt.serial>=r.serial){return Err(STALE)}
        let origin=Origin::from_view(v)?;
        let control=control_bound(&r,s,&origin,self.latest.as_ref(),host.is_some(),self.live.is_some(),t)?;
        let receipt_peak=receipt_phase_peak(&r,host.is_some())?;
        if !control.valid()||receipt_peak>control.receipt{return Err(RANGE)}
        if self.live.is_some(){
            live::leaf_mount_controls(t,&self.slots)?;
            live::read_close_headroom(t,Some(TerminalRef{receipt:&r,outcome:Outcome::Committed,actual:largest_next(&r)?}),None)?;
        }
        receipt_check(&r)?;
        #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("offer bound={} cap={CONTROL} read_history={} leaf_history={}",control.total,t.clock.last_ack.is_some(),self.latest.is_some()));
        // One immutable receipt allocation shares actual Tx, permit and
        // outward host event. Prepare all strong refs before logical mint.
        let shared=Arc::new(r);let out=shared.clone();let permit_receipt=shared.clone();
        let tx=Tx{receipt:shared,origin,prior:w,prior_borrow_floor:self.slots[i].borrow_floor,prior_root_borrow_floor:self.root_borrow_floor,borrow:None,post:None,phase:LeafPhase::Issued,
            effect:None,returned:false,terminal:None,prepared_terminal:None,control,host:host.map(|proof|HostTransport{proof,armed:false,fired:false,claimed:false,tail:up.map(|up|LiveNativeTail{up,release_seen:false,retired:false})})};
        match self.slots[i].child.reserve_with_receipt(t,a,Some(permit_receipt))?{
            Some(id)if id==out.serial=>{
                // reserve() just positively installed this exact WorkerPermit;
                // only infallible moves, no fallible external work after mint.
                self.tx=Some(tx);Ok(Some((out,control.event)))
            },
            _=>{self.tx=Some(tx);self.poison();Err(HOST_ERROR)}
        }
    }
    fn arm_host(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,p:HostLeafProof,w:HostLeafObservation)->Result<(),Code>{
        self.check(t,v,r)?;
        if self.tx.as_ref().is_none_or(|x|x.prior!=w.0){self.poison();return Err(BUSY)}
        let x=self.tx.as_mut().ok_or(STALE)?;
        let a=x.host.as_mut().ok_or(STALE)?;
        if a.proof!=p||a.armed||a.fired||x.phase!=LeafPhase::Issued||self.closing||a.tail.is_some_and(|t|t.retired){return Err(BUSY)}
        a.armed=true;Ok(())
    }
    fn fired_host(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<(),Code>{
        self.check(t,v,r)?;
        let x=self.tx.as_mut().ok_or(STALE)?;
        let a=x.host.as_mut().ok_or(STALE)?;
        if !a.armed||a.fired||x.phase!=LeafPhase::Issued{self.poison();return Err(BUSY)}
        // Actual completed fire is not recipient acceptance. Close never
        // recasts this as known undelivery.
        a.fired=true;x.phase=LeafPhase::Delivered;Ok(())
    }
    fn abort_unfired_host(&mut self,t:&mut Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<(),Code>{
        let i=self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        let host=x.host.ok_or(STALE)?;
        // A failed/uncertain arm response may have actually installed arm.
        // Exact observed arm/fired custody is sticky unknown here, never
        // a second arm, fire, or known-no-fire release.
        if x.phase!=LeafPhase::Issued||host.armed||host.fired{self.poison();return Err(BUSY)}
        if self.slots[i].child.root_abort_unfired(t,r.serial).is_err(){self.poison();return Err(BUSY)}
        self.tx=None;Ok(())
    }
    #[cfg(test)]fn delivered_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<(),Code>{
        self.check(t,v,r)?;
        let x=self.tx.as_mut().ok_or(STALE)?;
        if x.phase!=LeafPhase::Issued||self.closing||x.host.is_some(){return Err(BUSY)}
        x.phase=LeafPhase::Delivered;Ok(())
    }
    #[cfg(test)]fn begin_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:Witness,borrow:u64,before:PostRead)->Result<(),Code>{
        self.begin_mode(t,v,r,w,borrow,before,None)
    }
    fn begin_mode(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:Witness,borrow:u64,before:PostRead,claim:Option<PostedClaim>)->Result<(),Code>{
        let i=self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if self.closing||x.phase!=LeafPhase::Delivered||x.terminal.is_some()||x.host.is_some()!=claim.is_some()||
            x.host.is_some_and(|p|!p.fired||p.claimed){return Err(BUSY)}
        if let Some(claim)=claim{
            let p=x.host.ok_or(STALE)?;
            if !claim.matches(r,p.proof.owner)||claim.ignored(){return Err(STALE)}
            // Receiver-owned non-Clone Posted is consumed once, not a bool
            // or arbitrary outward receipt reconstituted by a caller.
        }
        if w!=x.prior||borrow==0||borrow<=self.slots[i].borrow_floor||self.live.is_some()&&borrow<=self.root_borrow_floor{self.poison();return Err(BUSY)}
        if self.slots[i].child.same_current_post(r.serial,before).is_err(){self.poison();return Err(BUSY)}
        // This is typed synthetic authorization only; no actual owner borrow.
        self.slots[i].borrow_floor=borrow;if self.live.is_some(){self.root_borrow_floor=borrow;}
        let x=self.tx.as_mut().expect("checked actual held tx");x.borrow=Some(borrow);x.phase=LeafPhase::Borrowed;
        if let Some(p)=x.host.as_mut(){p.claimed=true}Ok(())
    }
    fn effect_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,e:Effect)->Result<(),Code>{
        self.check(t,v,r)?;
        let x=self.tx.as_mut().ok_or(STALE)?;
        if x.phase!=LeafPhase::Borrowed||x.effect.is_some(){return Err(BUSY)}
        x.effect=Some(e);
        if e==Effect::Unknown{self.poison();return Err(BUSY)}Ok(())
    }
    fn returned_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:ReturnedWitness)->Result<(),Code>{
        self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if x.phase!=LeafPhase::Borrowed||x.returned{return Err(BUSY)}
        let valid=x.borrow==Some(w.borrow)&&match x.effect{
            Some(Effect::Committed)=>x.prior.successor(w.source),
            Some(Effect::NotApplied|Effect::Rejected)=>x.prior==w.source,
            _=>false,
        };
        if !valid{self.poison();return Err(BUSY)}
        let x=self.tx.as_mut().expect("checked actual held tx");
        x.post=Some(w);x.returned=true;x.phase=LeafPhase::Returned;Ok(())
    }
    #[cfg(test)]fn decline_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:Witness,before:PostRead)->Result<(),Code>{
        self.decline_mode(t,v,r,w,before,None)
    }
    fn decline_mode(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:Witness,before:PostRead,claim:Option<PostedClaim>)->Result<(),Code>{
        let i=self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if x.phase!=LeafPhase::Delivered||x.borrow.is_some()||x.terminal.is_some()||x.host.is_some()!=claim.is_some()||
            x.host.is_some_and(|p|!p.fired||p.claimed){return Err(BUSY)}
        if let Some(claim)=claim{
            let p=x.host.ok_or(STALE)?;
            if !claim.matches(r,p.proof.owner){return Err(STALE)}
            // Actual captured/ignored receipt consumed, no provider Begin.
        }
        if w!=x.prior{self.poison();return Err(BUSY)}
        let terminal=CoreTerminal{receipt:x.receipt.clone(),outcome:Outcome::Cancelled,actual:r.expected,capture:w,borrow:None};
        if !terminal.valid(){self.poison();return Err(BUSY)}
        if self.slots[i].child.record_no_effect(t,r.serial,before).is_err(){self.poison();return Err(BUSY)}
        self.tx.as_mut().expect("checked actual held tx").terminal=Some(terminal);Ok(())
    }
    fn resolve_synthetic(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,e:Effect,w:ReturnedWitness,post:PostRead)->Result<(),Code>{
        let i=self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if x.phase!=LeafPhase::Returned||x.terminal.is_some(){return Err(BUSY)}
        if x.effect!=Some(e){self.poison();return Err(BUSY)}
        self.observed(r,w)?;
        if e==Effect::Committed{
            if self.slots[i].child.record_committed_with_capture(t,r.serial,post,self.live.as_ref().map(|_|w.source.wire())).is_err(){self.poison();return Err(BUSY)}
            self.tx.as_mut().expect("checked actual held tx").phase=LeafPhase::Staged;Ok(())
        }else{
            let terminal=CoreTerminal{receipt:self.tx.as_ref().ok_or(STALE)?.receipt.clone(),outcome:Outcome::Rejected,actual:r.expected,capture:w.source,borrow:Some(w.borrow)};
            if !terminal.valid()||self.slots[i].child.record_no_effect(t,r.serial,post).is_err(){self.poison();return Err(BUSY)}
            self.tx.as_mut().expect("checked actual held tx").terminal=Some(terminal);Ok(())
        }
    }
    fn adopt(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,w:ReturnedWitness,p:PairStamp)->Result<(),Code>{
        let i=self.check(t,v,r)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if x.phase!=LeafPhase::Staged||x.terminal.is_some()||x.prepared_terminal.is_some(){return Err(BUSY)}
        if self.slots[i].child.adopted_pending{return Err(BUSY)}
        self.observed(r,w)?;
        if self.slots[i].child.staged.as_ref().is_none_or(|s|s.pair.stamp()!=p){return Err(STALE)}
        // Preprepare terminal before actual Adopt; only expose after actual
        // full paired readback, no attempted repeat on uncertain completion.
        let terminal=CoreTerminal{receipt:self.tx.as_ref().ok_or(STALE)?.receipt.clone(),outcome:Outcome::Committed,actual:p,capture:w.source,borrow:Some(w.borrow)};
        if !terminal.valid(){self.poison();return Err(BUSY)}
        self.tx.as_mut().expect("checked actual held tx").prepared_terminal=Some(terminal);
        if self.slots[i].child.adopt(t,r.serial,p).is_err(){self.poison();return Err(BUSY)}
        if self.slots[i].child.adopted_read(t,r.serial).is_err(){self.poison();return Err(BUSY)}
        let tx=self.tx.as_mut().expect("checked actual held tx");tx.terminal=tx.prepared_terminal.take();Ok(())
    }
    fn history_exact(&self,t:&Tree<'_>,x:&CoreTerminal)->bool{
        x.valid()&&x.receipt.root==t.root&&Some(x.receipt.registry)==t.registry&&x.receipt.serial<=t.clock.serial&&
        self.tx.as_ref().is_none_or(|a|x.receipt.serial<a.receipt.serial)&&
        t.mounted.iter().find(|m|m.publication==x.receipt.mount).is_none_or(|m|leaf_wire::pair_progress_from(x.actual,m.pair))
    }
    fn state_receipt(&self,r:&LeafReceiptV2)->Result<Arc<LeafReceiptV2>,Code>{
        if let Some(x)=self.tx.as_ref().filter(|x|x.receipt.as_ref()==r){Ok(x.receipt.clone())}
        else if let Some(x)=self.latest.as_ref().filter(|x|x.receipt.as_ref()==r){Ok(x.receipt.clone())}
        else{Err(STALE)}
    }
    fn state(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<Vec<u8>,Code>{
        if self.exact_id(r).is_ok()&&!self.uncertain{let _=self.check(t,v,r);}
        let state=if let Some(x)=self.tx.as_ref().filter(|x|x.receipt.as_ref()==r){
            let terminal=x.terminal.as_ref().filter(|_|!self.uncertain).map(CoreTerminal::view);
            let debt=if terminal.is_some(){None}else{Some(DebtRef{receipt:r,
                phase:if self.uncertain{LeafPhase::Uncertain}else{x.phase},effect:x.effect,returned:x.returned})};
            StateRef{version:2,receipt:r,debt,terminal,last_ack:None}
        }else if let Some(x)=self.latest.as_ref().filter(|x|x.receipt.as_ref()==r){
            if !self.history_exact(t,x){return Err(STALE)}
            StateRef{version:2,receipt:r,debt:None,terminal:None,last_ack:Some(x.view())}
        }else{return Err(STALE)};
        if self.live.is_some(){
            let (w,b)=if let Some(x)=self.tx.as_ref().filter(|x|x.receipt.as_ref()==r){
                (x.post.map_or(x.prior,|w|w.source),x.borrow)
            }else if let Some(x)=self.latest.as_ref().filter(|x|x.receipt.as_ref()==r){(x.capture,x.borrow)}else{return Err(STALE)};
            let live=LiveStateRef{version:2,receipt:r,debt:state.debt,terminal:state.terminal,last_ack:state.last_ack,witness:w.wire(),borrow:b};
            if measured(&live)?>CONTROL{return Err(RANGE)}
            let result=(||{
                let peak=owner_phase(&r.root,true,live_state_peak(&live)?)?;
                if let Some(x)=self.tx.as_ref(){if peak>x.control.state{return Err(RANGE)}}
                else{
                    let old=self.latest.as_ref().ok_or(STALE)?;
                    let (state,_)=live::passive_history_exact(t,old)?;
                    if peak>state{return Err(RANGE)}
                }
                let bytes=bound_bytes(&live,CONTROL)?;
                leaf_wire::verify_live_leaf_state_exact(&bytes,r,state.debt.map(|d|(d.phase,d.effect,d.returned)),
                    state.terminal.map(|x|(x.outcome,x.actual)),state.last_ack.map(|x|(x.outcome,x.actual)),w.wire(),b)?;
                Ok(bytes)
            })();
            if result.is_err()&&self.exact_id(r).is_ok(){self.poison();return Err(BUSY)}
            return result
        }
        if measured(&state)?>CONTROL{return Err(RANGE)}
        let peak=owner_phase(&r.root,false,wire_peak(&state,2,CONTROL)?)?;
        if self.tx.as_ref().is_some_and(|x|peak>x.control.state){return Err(RANGE)}
        let b=bound_bytes(&state,CONTROL)?;
        leaf_wire::verify_core_state(&b,r,state.debt.map(|d|(d.phase,d.effect,d.returned)),
            state.terminal.map(|x|(x.outcome,x.actual)),state.last_ack.map(|x|(x.outcome,x.actual)))?;
        Ok(b)
    }
    fn child_read(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2)->Result<Vec<u8>,Code>{
        let i=self.check(t,v,r)?;
        let c=&mut self.slots[i].child;
        let result=(||{if c.adopted_pending{c.adopted_read(t,r.serial)}
        else if c.staged.is_some(){c.staged_read(t,r.serial)}
        else{
            let x=c.active.as_ref().ok_or(STALE)?;
            let b=projected_role(x.mount()?,&x.old,&x.catalogue,&x.meta,"previous_passive",Some(r))?;
            t.reserve_charge(b.capacity())?;Ok(b)
        }})();
        match result{Ok(b)=>Ok(b),Err(_)=>{self.poison();Err(BUSY)}}
    }
    fn stable_read(&mut self,t:&Tree<'_>,v:&RootView,b:&BranchScope,p:PairStamp)->Result<Vec<u8>,Code>{
        let i=self.slot_index(b)?;
        if self.uncertain{return Err(BUSY)}
        let held=if let Some(r)=self.tx.as_ref().map(|x|x.receipt.clone()){
            let index=self.check(t,v,&r)?;if index==i{return Err(BUSY)}Some(index)
        }else{None};
        self.mapping(t,held)?;
        let c=&self.slots[i].child;let actual=HeldPrivate::checked_child(&c.child,PublicationPhase::Adopted)?;
        if actual.stamp()!=p{return Err(STALE)}
        let bytes=if self.live.is_some(){projected_live(c.mount(),actual,&c.catalogue,&c.meta,"stable",self.slots[i].witness.wire())?}else{projected(c.mount(),actual,&c.catalogue,&c.meta,"stable")?};
        if let Some(index)=held{
            let held_child=&self.slots[index].child;
            if let Some(staged)=held_child.staged.as_ref(){
                t.reserve_charge(buffers_charge(&staged.next_read,&staged.adopted_read,bytes.capacity(),&staged.next_cat)?)?;
            }else{t.reserve_charge(bytes.capacity())?;}
        }else if self.live.is_some(){t.reserve_charge(bytes.capacity())?;}
        // The initial load-staged role has different byte length from stable;
        // after a successful leaf ACK the exact new stable size is stored.
        if c.child.internal_publication.as_ref().is_some_and(|id|id.kind==h::PublicationKind::Refresh)&&bytes.len()!=c.read_bytes{return Err(STALE)}
        Ok(bytes)
    }
    fn ack(&mut self,t:&mut Tree<'_>,v:&RootView,terminal:&LeafTerminalV2,w:Witness,returned:Option<ReturnedWitness>)->Result<bool,Code>{
        if !terminal.valid(){return Err(STALE)}
        let hist=self.latest.as_ref().is_some_and(|x|x.matches(terminal));
        let current=if hist{
            if self.latest.as_ref().is_none_or(|x|!self.history_exact(t,x)||self.live.is_some()&&(x.capture!=w||x.borrow!=returned.map(|o|o.borrow)||returned.is_some_and(|o|o.source!=w))){return Err(STALE)}
            None
        }else{
            self.exact_id(&terminal.receipt)?;
            // Exact live receipt first reattests actual retained custody.
            // A mismatched caller terminal alone does not poison a current
            // valid transaction; a drifted actual terminal cannot be retried.
            let i=self.check(t,v,&terminal.receipt)?;
            if self.tx.as_ref().and_then(|x|x.terminal.as_ref()).is_none_or(|x|!x.matches(terminal)){return Err(STALE)}
            Some(i)
        };
        let proof=(||{
            let extra=if self.live.is_some(){measured(&(w.wire(),returned.map(|o|o.borrow)))?}else{0};
            let active_live=self.live.is_some()&&self.tx.is_some();
            if active_live{
                let peak=active_ack_peak(TerminalRef{receipt:&terminal.receipt,outcome:terminal.outcome,actual:terminal.actual},extra,if hist{"actual_history"}else{"actual_current"})?;
                let reserved=self.tx.as_ref().ok_or(STALE)?.control.ack;
                #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("ack_actual peak={peak} reserved={reserved} history={hist} cap={CONTROL}"));
                if peak>reserved{return Err(RANGE)}
                // Serialize once, end the borrowed envelope/TerminalRef
                // before the independent nested decode. Incoming terminal,
                // witness and borrow remain retained; the exact raw stays.
                let bytes={let shape=ack_shape(terminal);bound_bytes(&shape,CONTROL)?};
                leaf_wire::verify_core_ack_active(&bytes,terminal)
            }else{
                let shape=ack_shape(terminal);
                let peak=owner_phase(&terminal.receipt.root,self.live.is_some(),wire_peak(&shape,3,CONTROL)?.checked_add(extra).ok_or(RANGE)?)?;
                if let Some(x)=self.tx.as_ref(){
                    if peak>x.control.ack{return Err(RANGE)}
                }
                else if self.live.is_some()&&hist{
                    let old=self.latest.as_ref().ok_or(STALE)?;
                    let (_,ack)=live::passive_history_exact(t,old)?;
                    if peak>ack{return Err(RANGE)}
                }
                let bytes=bound_bytes(&shape,CONTROL)?;
                leaf_wire::verify_core_ack(&bytes,terminal)
            }
        })();
        if let Err(code)=proof{if current.is_some(){self.poison();return Err(BUSY)}return Err(code)}

        // Exact historical ACK is observation only, never releases a new tx.
        if hist{return Ok(false)}
        let r=&terminal.receipt;let i=current.ok_or(STALE)?;
        let x=self.tx.as_ref().ok_or(STALE)?;
        if x.terminal.as_ref().is_none_or(|term|!term.matches(terminal)){return Err(STALE)}
        let positive=terminal.outcome==Outcome::Committed;
        let actual_w=match terminal.outcome{
            Outcome::Cancelled=>{if returned.is_some()||w!=x.prior{self.poison();return Err(BUSY)}w},
            Outcome::Committed|Outcome::Rejected=>{
                let Some(o)=returned else{self.poison();return Err(BUSY)};
                if o.source!=w||x.post!=Some(o)||!x.returned{self.poison();return Err(BUSY)}w
            },
        };
        let latest=x.terminal.as_ref().ok_or(STALE)?.clone(); // Arc only, exact before mutation
        if self.slots[i].child.root_ack(t,r.serial,positive).is_err(){self.poison();return Err(BUSY)}
        // First actual Tree mutation already succeeded. Only predetermined
        // infallible moves, no source call, lookup or second effect.
        self.slots[i].witness=actual_w;self.latest=Some(latest);self.tx=None;Ok(true)
    }
}
impl Actor{
    // Explicit held core mode, never via any public/v1 root Enable or raw path.
    #[cfg(test)]fn new_leaf_core(book:&mut Book,v:&RootView,r:Vec<h::detail::Relation>)->Result<Self,Code>{
        Self::new_leaf_core_on(book,v,r,std::thread::current().id())
    }
    #[cfg(test)]pub(crate) fn new_leaf_core_on(book:&mut Book,v:&RootView,r:Vec<h::detail::Relation>,owner:ThreadId)->Result<Self,Code>{
        if v.lease.thread!=owner||!v.lease.interactive{return Err(STALE)}
        book.check_bound_native(&v.scope,Some(v.lease),v.scope.document_generation)?;
        super::super::root_view(book,&v.scope,v.lease,v.spec.clone(),v.spec.owner_cell.as_ref().ok_or(STALE)?)?;
        let mut a=Self::new(book,v,r)?;a.leaf_core=Some(Core::new());Ok(a)
    }
    // Same actual actor clock/family and root Book. This separately scoped
    // test-only continuation uses the same equality/fail-closed discipline as
    // v1 call(). No v1 children and no second Book/Tree.
    #[cfg(test)]fn call_leaf_core<R>(&mut self,book:&mut Book,v:&RootView,receipt:Option<&LeafReceiptV2>,
        f:impl FnOnce(&mut Tree<'_>,&mut Core)->Result<R,Code>)->Result<R,Code>{
        self.call_leaf_core_on(book,v,receipt,std::thread::current().id(),f)
    }
    fn call_leaf_core_on<R>(&mut self,book:&mut Book,v:&RootView,receipt:Option<&LeafReceiptV2>,owner:ThreadId,
        f:impl FnOnce(&mut Tree<'_>,&mut Core)->Result<R,Code>)->Result<R,Code>{
        let exact=receipt.is_some_and(|r|self.leaf_core.as_ref().is_some_and(|c|c.exact_id(r).is_ok()));
        self.call_leaf_core_on_match(book,v,exact,owner,f)
    }
    fn call_leaf_core_on_match<R>(&mut self,book:&mut Book,v:&RootView,exact:bool,owner:ThreadId,
        f:impl FnOnce(&mut Tree<'_>,&mut Core)->Result<R,Code>)->Result<R,Code>{
        let lane=self.leaf_core.as_mut().ok_or(UNSUPPORTED)?;
        if !self.children.is_empty()||self.orphan.is_some()||self.uncertain{return Err(BUSY)}
        let Some(state)=self.family.take()else{lane.poison();return Err(BUSY)};
        let mut t=match Tree::resume(&mut self.clock,state){Ok(t)=>t,Err((code,state))=>{self.family=Some(state);lane.poison();return Err(code)}};
        if !t.clock.active||book.serial!=t.clock.serial||book.detail_child_incarnation!=t.clock.source_floor{
            self.family=Some(t.pause());self.uncertain=true;lane.poison();return Err(STALE)
        }
        let root=(||{
            if v.scope!=t.root||v.pair!=t.root_pair||v.lease.thread!=owner{return Err(STALE)}
            book.check_bound_native(&v.scope,Some(v.lease),v.scope.document_generation)?;
            let raw=v.spec.owner_cell.as_ref().ok_or(STALE)?;
            let actual=super::super::root_view(book,&v.scope,v.lease,v.spec.clone(),raw)?;
            if actual.pair!=v.pair{return Err(STALE)}Ok(())
        })();
        if let Err(code)=root{
            if exact{lane.poison()}
            self.family=Some(t.pause());return Err(code)
        }
        let result=f(&mut t,lane);
        book.serial=t.clock.serial;book.detail_child_incarnation=t.clock.source_floor;
        self.family=Some(t.pause());result
    }
}

impl Actor{
    pub(crate) fn live_leaf_native_edge(&mut self,session:u64,attachment:u64,owner:ThreadId,current:Option<NativeLease>,edge:NativeLeafEdge)->bool{
        let Some(c)=self.leaf_core.as_mut().filter(|c|c.live.is_some())else{return false};
        let Some(x)=c.tx.as_mut().filter(|x|x.terminal.is_none()&&matches!(x.phase,LeafPhase::Issued|LeafPhase::Delivered))else{return false};
        let Some(p)=x.host.as_mut()else{return false};
        if p.claimed||p.proof.owner!=owner||p.proof.drawn.lease.session!=session||p.proof.drawn.lease.attachment!=attachment{return false}
        let Some(tail)=p.tail.as_mut()else{return false};
        if tail.retired{return false}
        if x.phase==LeafPhase::Delivered&&p.armed&&p.fired&&!tail.release_seen&&current==Some(p.proof.drawn.lease)&&edge.matching_release(tail.up){
            tail.release_seen=true;return false
        }
        // A later accepted foreign native edge never fabricates cancellation
        // or no delivery. Keeps exact delivered debt; owner may only prove
        // unchanged no-call Decline, not begin a new source effect.
        tail.retired=true;true
    }
    pub(crate) fn host_leaf_lost(&mut self,r:&HostLeafReceipt)->Result<(),Code>{
        let c=self.leaf_core.as_mut().ok_or(UNSUPPORTED)?;
        c.exact_id(&r.0)?;c.poison();Err(BUSY)
    }
    #[cfg(test)]pub(crate) fn host_leaf_offer(&mut self,b:&mut Book,v:&RootView,p:HostLeafProof,a:HostLeafIntent)->Result<Option<HostLeafReceipt>,Code>{
        self.call_leaf_core_on(b,v,None,p.owner,|t,c|c.offer_mode(t,v,&a.branch,a.action,a.witness,Some(p),None)
            .map(|r|r.map(|(r,event)|HostLeafReceipt(r,event))))
    }
    #[cfg(test)]pub(crate) fn host_leaf_arm(&mut self,b:&mut Book,v:&RootView,p:HostLeafProof,r:&HostLeafReceipt,w:HostLeafObservation)->Result<(),Code>{
        self.call_leaf_core_on(b,v,Some(&r.0),p.owner,|t,c|c.arm_host(t,v,&r.0,p,w))
    }
    pub(crate) fn host_leaf_fired(&mut self,b:&mut Book,v:&RootView,owner:ThreadId,r:&HostLeafReceipt)->Result<(),Code>{
        self.call_leaf_core_on(b,v,Some(&r.0),owner,|t,c|c.fired_host(t,v,&r.0))
    }
    pub(crate) fn host_leaf_abort_unfired(&mut self,b:&mut Book,v:&RootView,owner:ThreadId,r:&HostLeafReceipt)->Result<(),Code>{
        self.call_leaf_core_on(b,v,Some(&r.0),owner,|t,c|c.abort_unfired_host(t,v,&r.0))
    }
}

#[cfg(test)]
#[path="owner_header_detail_tree_leaf_actual_owner.rs"]
mod actual_owner;
#[cfg(test)]pub(crate) use actual_owner::{HostLeafReceiver,HostLeafScenario,run_actual_host_scenario};
#[path="owner_header_detail_tree_leaf_live.rs"]
mod live;

#[cfg(test)]
mod tests{
    use super::*;
    use super::super::tests as fx;
    use serde_json::Value;
    struct Fixture{root:PrivateChild,actor:Actor,a:BranchScope,b:BranchScope}
    impl Fixture{
        fn empty()->Self{Self::empty_rows(&["a","b","c"])}
        fn empty_rows(rows:&[&str])->Self{
            // Actual root Book/Raw/nav/UiNode under existing held private install.
            // Dummy load token here only initializes this root fixture, never
            // supplies the root's actual receipt/clock/authority.
            let mut dummy=fx::root_clock();let mut t=fx::root_tree(&mut dummy);
            let k=t.load(Parent::Root(fx::root()),fx::root_pair(),"a","detail").unwrap();
            let mut root=match HeldPrivate::prepare(k,fx::hdr(10,3,None),fx::snapshot(rows,None),fx::lease(),3,10,10,"grid".into(),0){
                Ok(v)=>v,Err((code,_))=>panic!("actual root fixture {code}"),
            };
            root.headers.adopt_at(root.internal_publication.as_ref().unwrap()).unwrap();
            let view=Self::view_of(&root);
            let actor=Actor::new_leaf_core(&mut root.headers,&view,fx::relations(rows)).unwrap();
            Self{root,actor,a:fx_scope_placeholder(),b:fx_scope_placeholder()}
        }
        fn new()->Self{let mut f=Self::empty();f.a=f.mount("a");f.b=f.mount("b");f
        }
        fn view_of(root:&PrivateChild)->RootView{
            let lease=root.raw.lease(&root.node.name).unwrap();let raw=root.raw.view(&root.node.name).unwrap();
            super::super::super::root_view(&root.headers,&root.internal_scope,lease,root.node.data_nav.as_ref().unwrap().0.clone(),&raw).unwrap()
        }
        fn op<R>(&mut self,r:Option<&LeafReceiptV2>,f:impl FnOnce(&mut Tree<'_>,&mut Core,&RootView)->Result<R,Code>)->Result<R,Code>{
            let v=Self::view_of(&self.root);
            self.actor.call_leaf_core(&mut self.root.headers,&v,r,|t,c|f(t,c,&v))
        }
        fn mount(&mut self,row:&str)->BranchScope{self.mount_with_passive(row,false)}
        fn mount_with_passive(&mut self,row:&str,passive:bool)->BranchScope{
            self.op(None,|t,c,v|{
                if c.tx.is_some()||c.latest.is_some(){return Err(BUSY)}
                c.slots.try_reserve(1).map_err(|_|RANGE)?;
                let source=t.clock.source_floor.checked_add(1).ok_or(RANGE)?;
                let k=t.load(Parent::Root(v.scope.clone()),v.pair,row,"detail")?;
                t.delivery(&k,Delivery::Delivered)?;t.begin_read(&k)?;t.end_read(&k)?;
                let mut header=fx::hdr(source,2,None);if passive{header.inline_filter_profile=None;for col in &mut header.columns{col.inline_filter=None;}}
                let child=match HeldPrivate::prepare(k.clone(),header,fx::snapshot(&["same","other"],None),
                    v.lease,v.scope.document_generation,source,source,format!("held_root_private_{source}"),0){
                    Ok(x)=>x,Err((code,x))=>{c.orphan=x;c.uncertain=true;return Err(code)}
                };
                let child=match HeldPrivate::attach_for_test(t,&k,child,fx::meta(None),fx::relations(&["same","other"])){
                    Ok(x)=>x,Err((code,x))=>{c.orphan=Some(x);c.uncertain=true;return Err(code)}
                };
                let b=child.mount().scope.clone();
                c.slots.push(Slot{child,witness:Witness{instance:source,lifetime:source,revision:1},borrow_floor:0,layout:None});
                Ok(b)
            }).unwrap()
        }
        fn lane(&self)->&Core{self.actor.leaf_core.as_ref().unwrap()}
        fn slot(&self,b:&BranchScope)->&Slot{&self.lane().slots[self.lane().slot_index(b).unwrap()]}
        fn pair(&self,b:&BranchScope)->Pair{HeldPrivate::checked_child(&self.slot(b).child.child,PublicationPhase::Adopted).unwrap().clone()}
        fn prior(&self,b:&BranchScope,rows:&[&str])->PostRead{
            let p=self.pair(b);let c=&self.slot(b).child;
            PostRead{header:p.header,snapshot:fx::snapshot(rows,None),relations:fx::relations(rows),meta:c.meta.clone()}
        }
        fn offer(&mut self,b:&BranchScope,a:LeafAction)->LeafReceiptV2{
            let w=self.slot(b).witness;
            self.op(None,|t,c,v|c.offer(t,v,b,a,w)).unwrap().unwrap()
        }
        fn deliver(&mut self,r:&LeafReceiptV2){self.op(Some(r),|t,c,v|c.delivered_synthetic(t,v,r)).unwrap()}
        fn begin(&mut self,r:&LeafReceiptV2,rows:&[&str])->ReturnedWitness{
            let w=self.slot(&r.branch).witness;
            let b=self.slot(&r.branch).borrow_floor+1;
            let p=self.prior(&r.branch,rows);
            self.op(Some(r),|t,c,v|c.begin_synthetic(t,v,r,w,b,p)).unwrap();
            ReturnedWitness{source:w,borrow:b}
        }
        fn returned(&mut self,r:&LeafReceiptV2,e:Effect,mut w:ReturnedWitness)->ReturnedWitness{
            self.op(Some(r),|t,c,v|c.effect_synthetic(t,v,r,e)).unwrap();
            if e==Effect::Committed{w.source.revision+=1}
            self.op(Some(r),|t,c,v|c.returned_synthetic(t,v,r,w)).unwrap();w
        }
        fn commit(&mut self,r:&LeafReceiptV2,w:ReturnedWitness,post:PostRead)->LeafTerminalV2{
            self.op(Some(r),|t,c,v|c.resolve_synthetic(t,v,r,Effect::Committed,w,post)).unwrap();
            let p=self.slot(&r.branch).child.staged.as_ref().unwrap().pair.stamp();
            let b=self.read_child(r);assert_eq!(b["role"],"staged");assert_eq!(b["pair"],serde_json::to_value(p).unwrap());
            self.op(Some(r),|t,c,v|c.adopt(t,v,r,w,p)).unwrap();
            let b=self.read_child(r);assert_eq!(b["role"],"adopted_await_ack");assert_eq!(b["pair"],serde_json::to_value(p).unwrap());
            self.lane().tx.as_ref().unwrap().terminal.as_ref().unwrap().wire()
        }
        fn ack(&mut self,t:&LeafTerminalV2,w:ReturnedWitness)->Result<bool,Code>{
            self.op(Some(&t.receipt),|tree,c,v|c.ack(tree,v,t,w.source,Some(w)))
        }
        fn read_state(&mut self,r:&LeafReceiptV2)->Value{
            serde_json::from_slice(&self.op(Some(r),|t,c,v|c.state(t,v,r)).unwrap()).unwrap()
        }
        fn read_child(&mut self,r:&LeafReceiptV2)->Value{
            serde_json::from_slice(&self.op(Some(r),|t,c,v|c.child_read(t,v,r)).unwrap()).unwrap()
        }
        fn stable(&mut self,b:&BranchScope,p:PairStamp)->Value{
            serde_json::from_slice(&self.op(None,|t,c,v|c.stable_read(t,v,b,p)).unwrap()).unwrap()
        }
    }
    // Placeholder struct only to initialize the owned Rust fixture before
    // actual a/b mounts overwrite both. Never passed to actor/Tree or wire.
    fn fx_scope_placeholder()->BranchScope{
        BranchScope{root:fx::root(),registry:1,path:vec![],lease:1,source_incarnation:1}
    }
    #[test]
    fn c2_live_v2_actual_core_root_global_borrow_floor_sibling_reopened_and_fresh(){
        // Actual Actor/Tree/Pair lifecycle with controlled synthetic host
        // delivery (no renderer/OS claim in this narrow floor oracle).
        // Real retained live marker/callback positives are a separate case.
        for (reopen,reuse) in [(false,true),(false,false),(true,true),(true,false)]{
            let mut f=Fixture::empty();f.a=f.mount_with_passive("a",true);f.b=f.mount_with_passive("b",true);
            f.op(None,|_,c,_|{c.live=Some(live::LiveMode::new());Ok(())}).unwrap();
            let a=f.a.clone();let b=f.b.clone();
            let issue=|f:&mut Fixture,branch:&BranchScope|{
                f.op(None,|t,c,v|{
                    let w=c.slots[c.slot_index(branch)?].witness;
                    let p=HostLeafProof{origin:ViewStamp::default(),drawn:Drawn{lease:v.lease,frame:1,pair:v.pair},owner:v.lease.thread};
                    let up=NativeLeafUp{tag:1,sequence:1,time:1,arrived:std::time::Instant::now()};
                    let(r,_)=c.offer_mode(t,v,branch,LeafAction::Select{target:fx::target("same")},w,Some(p),Some(up))?.ok_or(STALE)?;
                    c.arm_host(t,v,&r,p,HostLeafObservation(w))?;c.fired_host(t,v,&r)?;Ok(r)
                }).unwrap()
            };
            let begin=|f:&mut Fixture,r:&LeafReceiptV2,id:u64|{
                let before=f.prior(&r.branch,&["same","other"]);let w=f.slot(&r.branch).witness;
                f.op(Some(r),|t,c,v|c.begin_mode(t,v,r,w,id,before,Some(PostedClaim::Live{owner:v.lease.thread,serial:r.serial})))
            };
            let settle=|f:&mut Fixture,r:&LeafReceiptV2,id:u64|{
                let before=f.prior(&r.branch,&["same","other"]);let w=f.slot(&r.branch).witness;
                let o=ReturnedWitness{source:w,borrow:id};
                f.op(Some(r),|t,c,v|{
                    c.effect_synthetic(t,v,r,Effect::NotApplied)?;
                    c.returned_synthetic(t,v,r,o)?;
                    c.resolve_synthetic(t,v,r,Effect::NotApplied,o,before)?;
                    let term=c.tx.as_ref().and_then(|x|x.terminal.as_ref()).ok_or(STALE)?.wire();
                    c.ack(t,v,&term,w,Some(o)).map(|_|())
                }).unwrap();
            };
            let first=issue(&mut f,&a);begin(&mut f,&first,9).unwrap();settle(&mut f,&first,9);
            assert_eq!(f.lane().root_borrow_floor,9);
            let second=if reopen{
                f.op(None,|t,c,_|{
                    for scope in [&b,&a]{
                        let p=t.branch(scope)?.publication.clone();let expected=t.branch(scope)?.pair;
                        c.live_collapse(t,&p,expected)?;
                        let terminal=t.terminal.clone().ok_or(STALE)?;c.live_read_ack(t,&terminal,None)?;
                    }
                    let registry=t.registry.ok_or(STALE)?;t.disable(registry)?;t.release()
                }).unwrap();
                let v=Fixture::view_of(&f.root);
                f.actor.enable_live_v2(&mut f.root.headers,&v,fx::relations(&["a","b","c"]),v.lease.thread).unwrap();
                assert_eq!(f.lane().root_borrow_floor,9);let a2=f.mount_with_passive("a",true);assert_ne!(a,a2);a2
            }else{b.clone()};
            let r=issue(&mut f,&second);
            if reuse{
                assert_eq!(begin(&mut f,&r,9),Err(BUSY));assert!(f.lane().uncertain);
                assert_eq!(f.lane().root_borrow_floor,9);assert_eq!(begin(&mut f,&r,10),Err(BUSY));
            }else{
                begin(&mut f,&r,10).unwrap();settle(&mut f,&r,10);assert_eq!(f.lane().root_borrow_floor,10);
            }
        }
    }
    #[test]
    fn c2_leaf_root_core_actual_actor_selection_staged_adopt_ack_and_sibling(){
        let mut f=Fixture::new();let(a,b)=(f.a.clone(),f.b.clone());
        let root=Fixture::view_of(&f.root).pair;let old=f.pair(&a);let sibling=f.pair(&b);
        let sibling_read=f.stable(&b,sibling.stamp());
        let r=f.offer(&a,fx::select("same"));
        assert_eq!(f.root.headers.serial,r.serial);assert_eq!(f.read_state(&r)["debt"]["phase"],"issued");
        assert_eq!(f.read_child(&r)["role"],"previous_passive");
        let p=f.prior(&a,&["same","other"]);let w=f.slot(&a).witness;
        assert_eq!(f.op(Some(&r),|t,c,v|c.begin_synthetic(t,v,&r,w,1,p)),Err(BUSY));
        f.deliver(&r);let w=f.begin(&r,&["same","other"]);
        let again=f.prior(&a,&["same","other"]);
        assert_eq!(f.op(Some(&r),|t,c,v|c.begin_synthetic(t,v,&r,w.source,w.borrow,again)),Err(BUSY));
        let w=f.returned(&r,Effect::Committed,w);
        assert_eq!(f.op(Some(&r),|t,c,v|c.effect_synthetic(t,v,&r,Effect::Committed)),Err(BUSY));
        assert_eq!(f.op(Some(&r),|t,c,v|c.returned_synthetic(t,v,&r,w)),Err(BUSY));
        let post=fx::post_select(&old,&["same","other"],None,&f.slot(&a).child.meta,Some(fx::target("same")));
        let term=f.commit(&r,w,post);
        assert_eq!(f.op(Some(&r),|t,c,v|c.adopt(t,v,&r,w,term.actual)),Err(BUSY));
        assert_eq!(term.outcome,Outcome::Committed);assert_eq!(f.read_state(&r)["terminal"]["outcome"],"committed");
        assert_eq!(f.stable(&b,sibling.stamp()),sibling_read);
        assert!(matches!(f.op(None,|t,c,v|c.stable_read(t,v,&a,term.actual)),Err(BUSY)));
        let mut wrong=term.clone();wrong.outcome=Outcome::Rejected;assert_eq!(f.ack(&wrong,w),Err(STALE));
        assert!(f.ack(&term,w).unwrap());
        let p=f.pair(&a);assert!(p.same_content(&old).unwrap()&&p.body.successor(old.body));
        assert_eq!(f.stable(&a,p.stamp())["leaf_view"]["selection"]["target"]["row"],"same");
        assert_eq!(f.stable(&b,sibling.stamp()),sibling_read);assert_eq!(Fixture::view_of(&f.root).pair,root);
        assert_eq!(f.read_state(&r)["last_ack"]["outcome"],"committed");
        assert_eq!(f.ack(&term,w),Ok(false));
        assert!(f.op(None,|t,c,_|Ok(t.leaf_hold.is_none()&&c.slots[0].child.active.is_none())).unwrap());
        // New exact current pair in same immutable original mount; old ACK
        // returns observation only and cannot release the new hold.
        let serial=f.root.headers.serial;let current=f.slot(&a).witness;let long="x".repeat(4096);
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,fx::filter(&long),current)),Err(RANGE));
        assert_eq!(f.root.headers.serial,serial);
        let r2=f.offer(&a,fx::select("other"));assert_eq!(r2.mount,r.mount);assert_eq!(r2.expected,p.stamp());assert!(r2.serial>r.serial);
        assert_eq!(f.ack(&term,w),Ok(false));assert_eq!(f.read_state(&r2)["debt"]["phase"],"issued");
    }
    #[test]
    fn c2_leaf_root_core_actual_filter_mixed_zero_clear_has_exact_owner_pair_and_acks(){
        let mut f=Fixture::new();let(a,b)=(f.a.clone(),f.b.clone());let sibling=f.pair(&b);let b_read=f.stable(&b,sibling.stamp());
        let mut rows=vec!["same","other"];
        for (action,new_rows,value) in [
            (fx::filter("mixed"),vec!["same","new"],Some("mixed")),
            (fx::filter("empty"),vec![],Some("empty")),
            (LeafAction::ClearFilter{column:"child".into()},vec!["same","other"],None),
        ]{
            let old=f.pair(&a);let r=f.offer(&a,action);f.deliver(&r);
            let w=f.begin(&r,&rows);let w=f.returned(&r,Effect::Committed,w);
            let post=fx::post_filter(&old,&new_rows,None,&f.slot(&a).child.meta,value,None);
            let terminal=f.commit(&r,w,post);assert!(f.ack(&terminal,w).unwrap());
            let stable=f.stable(&a,terminal.actual);assert_eq!(stable["snapshot"]["rows"].as_array().unwrap().len(),new_rows.len());
            assert_eq!(f.stable(&b,sibling.stamp()),b_read);rows=new_rows;
        }
    }
    #[test]
    fn c2_leaf_root_core_cancelled_rejected_full_no_effect_and_exact_negative_ack(){
        let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);
        f.op(None,|_,c,_|{c.closing=true;Ok(())}).unwrap();
        let p=f.prior(&a,&["same","other"]);let w=f.slot(&a).witness;
        f.op(Some(&r),|t,c,v|c.decline_synthetic(t,v,&r,w,p)).unwrap();
        let terminal=f.lane().tx.as_ref().unwrap().terminal.as_ref().unwrap().wire();
        assert_eq!(terminal.outcome,Outcome::Cancelled);assert_eq!(terminal.actual,old.stamp());
        assert_eq!(f.op(Some(&r),|t,c,v|c.ack(t,v,&terminal,w,None)),Ok(true));
        assert_eq!(f.pair(&a).stamp(),old.stamp());
        // Explicit fresh held test latch reset after definite cleanup (not a
        // product close/reopen claim).
        f.op(None,|_,c,_|{c.closing=false;Ok(())}).unwrap();
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);
        let w=f.begin(&r,&["same","other"]);let w=f.returned(&r,Effect::NotApplied,w);
        let p=f.prior(&a,&["same","other"]);
        f.op(Some(&r),|t,c,v|c.resolve_synthetic(t,v,&r,Effect::NotApplied,w,p)).unwrap();
        let term=f.lane().tx.as_ref().unwrap().terminal.as_ref().unwrap().wire();assert_eq!(term.outcome,Outcome::Rejected);
        assert_eq!(term.actual,old.stamp());assert!(f.ack(&term,w).unwrap());
        assert_eq!(f.pair(&a).stamp(),old.stamp());assert_eq!(f.read_state(&r)["last_ack"]["outcome"],"rejected");
    }
    #[test]
    fn c2_leaf_root_core_returned_source_aba_and_unknown_effect_never_settle(){
        for fault in 0..3{
            let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
            let r=f.offer(&a,fx::select("same"));f.deliver(&r);let w=f.begin(&r,&["same","other"]);
            if fault==0{
                assert_eq!(f.op(Some(&r),|t,c,v|c.effect_synthetic(t,v,&r,Effect::Unknown)),Err(BUSY));
            }else{
                let w=f.returned(&r,Effect::Committed,w);
                let mut drift=w;
                if fault==1{drift.source.revision+=1}else{drift.borrow+=1}
                let post=fx::post_select(&old,&["same","other"],None,&f.slot(&a).child.meta,Some(fx::target("same")));
                assert_eq!(f.op(Some(&r),|t,c,v|c.resolve_synthetic(t,v,&r,Effect::Committed,drift,post)),Err(BUSY));
                let post=fx::post_select(&old,&["same","other"],None,&f.slot(&a).child.meta,Some(fx::target("same")));
                assert_eq!(f.op(Some(&r),|t,c,v|c.resolve_synthetic(t,v,&r,Effect::Committed,w,post)),Err(BUSY));
            }
            assert_eq!(f.read_state(&r)["debt"]["phase"],"uncertain");
            assert!(f.read_state(&r)["terminal"].is_null());assert_eq!(f.pair(&a).stamp(),old.stamp());
            assert!(f.actor.active());assert!(f.op(None,|t,_,_|Ok(t.leaf_hold.is_some())).unwrap());
        }
    }
    #[test]
    fn c2_leaf_root_core_ack_witness_drift_after_actual_adopt_is_sticky(){
        let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);let w=f.begin(&r,&["same","other"]);
        let w=f.returned(&r,Effect::Committed,w);
        let post=fx::post_select(&old,&["same","other"],None,&f.slot(&a).child.meta,Some(fx::target("same")));
        let term=f.commit(&r,w,post);let n=f.pair(&a);assert_eq!(n.stamp(),term.actual);
        let mut bad=w;bad.source.lifetime+=1;
        assert_eq!(f.ack(&term,bad),Err(BUSY));assert_eq!(f.ack(&term,w),Err(BUSY));
        assert_eq!(f.pair(&a).stamp(),term.actual);assert_eq!(f.read_state(&r)["debt"]["phase"],"uncertain");
        assert!(f.lane().tx.as_ref().unwrap().terminal.is_some(),"exact actual terminal retained as custody but not positive readback");
        assert!(f.op(None,|t,_,_|Ok(t.leaf_hold.is_some())).unwrap());
    }
    #[test]
    fn c2_leaf_root_core_aggregate_control_before_mint_and_source_revision_overflow(){
        let mut f=Fixture::new();let a=f.a.clone();let w=f.slot(&a).witness;
        let floor=f.root.headers.serial;
        let mut exact=ControlCount{n:0,overflow:false};exact.charge(&"x".repeat(CONTROL-2)).unwrap();
        assert_eq!(exact.n,CONTROL);assert_eq!(exact.charge(&true),Err(RANGE));
        assert_eq!(control_sum(CONTROL-1,1),Ok(CONTROL));assert_eq!(control_sum(CONTROL,1),Err(RANGE));
        assert_eq!(control_sum(usize::MAX,1),Err(RANGE));
        // The separate established read-family two-root envelope stays
        // independent: passing it never grants one extra leaf control byte.
        assert_eq!(live::read_root_total(CONTROL,CONTROL),Ok(2*CONTROL));
        assert_eq!(live::read_root_total(CONTROL,CONTROL+1),Err(RANGE));
        assert_eq!(live::read_root_total(usize::MAX,1),Err(RANGE));
        let scope=Fixture::view_of(&f.root).scope;
        let fixed=measured(&scope).unwrap()+std::mem::size_of::<RootView>();
        let detached=measured(&scope).unwrap()+std::mem::size_of::<Scope>();
        assert_eq!(root_view_control(&scope,2),Ok(2*fixed));
        assert_eq!(owner_root_context(&scope,true,1),Ok(2*detached+fixed));
        assert_eq!(owner_root_context(&scope,true,2),Ok(2*detached+2*fixed));
        assert_eq!(owner_phase(&scope,true,17),Ok(2*detached+fixed+17));
        assert_eq!(owner_proof_phase(&scope,true,17),Ok(2*detached+2*fixed+17));
        let large="x".repeat(4096);
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,fx::filter(&large),w)),Err(RANGE));
        assert_eq!(f.root.headers.serial,floor);assert!(f.lane().tx.is_none());
        f.op(None,|_,c,_|{c.slots[0].witness.revision=u64::MAX;Ok(())}).unwrap();
        let max=f.slot(&a).witness;
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,fx::select("same"),max)),Err(RANGE));
        assert_eq!(f.root.headers.serial,floor);
        f.op(None,|_,c,_|{c.slots[0].witness=w;Ok(())}).unwrap();
        let r=f.offer(&a,fx::select("same"));assert!(f.lane().tx.as_ref().unwrap().control.total<=CONTROL);
        assert_eq!(r.serial,floor+1);
    }
    #[test]
    fn c2_live_v2_actual_core_long_control_no_mint_and_shorter_positive(){
        // Real maximally escaped occurrence in actual Book/Raw/Nav and
        // private Pair, not a fabricated oversized receipt. No source call.
        let long="\\".repeat(256);
        let mut f=Fixture::empty_rows(&[&long,"short","c"]);
        let a=f.mount_with_passive(&long,true);
        f.op(None,|_,c,_|{c.live=Some(live::LiveMode::new());Ok(())}).unwrap();
        let floor=f.root.headers.serial;
        assert!(live::test_close_shape_bytes(f.slot(&a).child.mount()));
        let try_offer=|f:&mut Fixture,b:&BranchScope|{
            f.op(None,|t,c,v|{
                let w=c.slots[c.slot_index(b)?].witness;
                let p=HostLeafProof{origin:ViewStamp::default(),drawn:Drawn{lease:v.lease,frame:1,pair:v.pair},owner:v.lease.thread};
                let up=NativeLeafUp{tag:1,sequence:1,time:1,arrived:std::time::Instant::now()};
                c.offer_mode(t,v,b,LeafAction::Select{target:fx::target("same")},w,Some(p),Some(up))
            })
        };
        // Prove the root aggregate itself rejects this exact real prospective
        // receipt, rather than attributing an unrelated mount/close gate.
        assert!(f.op(None,|t,c,v|{
            let slot=&c.slots[c.slot_index(&a)?];let p=HeldPrivate::checked_child(&slot.child.child,PublicationPhase::Adopted)?;
            let r=prospective_receipt(t,&a,slot.child.mount(),p.stamp(),&LeafAction::Select{target:fx::target("same")})?;
            Ok(matches!(control_bound(&r,slot,&Origin::from_view(v)?,c.latest.as_ref(),true,true,t),Err(RANGE)))
        }).unwrap());
        assert!(matches!(try_offer(&mut f,&a),Err(RANGE)));
        assert_eq!(f.root.headers.serial,floor);assert!(f.lane().tx.is_none());
        assert!(f.op(None,|t,c,_|Ok(t.leaf_hold.is_none()&&c.slots[0].child.active.is_none())).unwrap());
        // Separate shorter actual scope, no inferred capacity from rejection.
        let mut short=Fixture::empty_rows(&["short","b","c"]);let b=short.mount_with_passive("short",true);
        short.op(None,|_,c,_|{c.live=Some(live::LiveMode::new());Ok(())}).unwrap();
        let floor=short.root.headers.serial;
        let (r,event)=try_offer(&mut short,&b).unwrap().unwrap();
        assert_eq!(r.serial,floor+1);assert!(short.lane().tx.as_ref().unwrap().control.total<=CONTROL);
        assert!(Arc::ptr_eq(&r,&short.lane().tx.as_ref().unwrap().receipt));assert_eq!(event,short.lane().tx.as_ref().unwrap().control.event);
        assert!(Arc::ptr_eq(&r,short.slot(&b).child.active.as_ref().unwrap().receipt.as_ref().unwrap()));
        short.op(Some(&r),|t,c,v|c.abort_unfired_host(t,v,&r)).unwrap();
        assert!(short.lane().tx.is_none());assert!(short.slot(&b).child.active.is_none());
    }
    #[test]
    fn c2_leaf_root_core_foreign_receipt_no_poison_actual_mapping_drift_sticky_and_v1_deny(){
        let mut f=Fixture::new();let a=f.a.clone();
        let r=f.offer(&a,fx::select("same"));
        let mut foreign=r.clone();foreign.serial+=1;
        assert_eq!(f.op(Some(&foreign),|t,c,v|c.delivered_synthetic(t,v,&foreign)),Err(STALE));
        assert_eq!(f.read_state(&r)["debt"]["phase"],"issued");
        let v=Fixture::view_of(&f.root);assert!(matches!(f.actor.state(&mut f.root.headers,Some(v.pair)),Err(BUSY)));
        assert!(matches!(f.actor.projection(&f.root.headers,&v),Err(BUSY)));
        let saved=f.slot(&a).child.meta.clone();
        f.op(None,|_,c,_|{c.slots[0].child.meta.selection.epoch+=1;Ok(())}).unwrap();
        assert_eq!(f.op(Some(&r),|t,c,v|c.delivered_synthetic(t,v,&r)),Err(BUSY));
        f.op(None,|_,c,_|{c.slots[0].child.meta=saved;Ok(())}).unwrap();
        assert_eq!(f.op(Some(&r),|t,c,v|c.delivered_synthetic(t,v,&r)),Err(BUSY));
        assert_eq!(f.read_state(&r)["debt"]["phase"],"uncertain");
    }
    #[test]
    fn c2_leaf_root_core_close_during_synthetic_borrow_committed_cannot_cancel(){
        let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);let w=f.begin(&r,&["same","other"]);
        f.op(None,|_,c,_|{c.closing=true;Ok(())}).unwrap();
        let p=f.prior(&a,&["same","other"]);
        assert_eq!(f.op(Some(&r),|t,c,v|c.decline_synthetic(t,v,&r,w.source,p)),Err(BUSY));
        let w=f.returned(&r,Effect::Committed,w);
        let post=fx::post_select(&old,&["same","other"],None,&f.slot(&a).child.meta,Some(fx::target("same")));
        let term=f.commit(&r,w,post);assert!(f.ack(&term,w).unwrap());
        let w=f.slot(&a).witness;
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,fx::select("other"),w)),Err(BUSY));
        // General v2 collapse/disable/destroy explicitly deferred.
        assert!(f.actor.active());
    }
    #[test]
    fn c2_leaf_root_core_typed_ack_union_and_noop_no_new_serial(){
        let mut f=Fixture::new();let a=f.a.clone();let w=f.slot(&a).witness;let floor=f.root.headers.serial;
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,LeafAction::ClearSelection,w)),Ok(None));
        assert_eq!(f.op(None,|t,c,v|c.offer(t,v,&a,LeafAction::ClearFilter{column:"child".into()},w)),Ok(None));
        assert_eq!(f.root.headers.serial,floor);assert!(f.lane().tx.is_none());
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);let p=f.prior(&a,&["same","other"]);
        f.op(Some(&r),|t,c,v|c.decline_synthetic(t,v,&r,w,p)).unwrap();
        let term=f.lane().tx.as_ref().unwrap().terminal.as_ref().unwrap().wire();
        let bytes=serde_json::to_vec(&ack_shape(&term)).unwrap();leaf_wire::verify_core_ack(&bytes,&term).unwrap();
        let mut v:Value=serde_json::from_slice(&bytes).unwrap();v["detail_tree"]["version"]=serde_json::json!(1);
        assert!(leaf_wire::verify_core_ack(&serde_json::to_vec(&v).unwrap(),&term).is_err());
        // Same live receipt, valid but wrong caller outcome: actual custody
        // remains current, so deny without poisoning the exact later ACK.
        let mut wrong=term.clone();wrong.outcome=Outcome::Rejected;assert!(wrong.valid());
        assert_eq!(f.op(Some(&r),|t,c,v|c.ack(t,v,&wrong,w,None)),Err(STALE));
        assert!(!f.lane().uncertain);
        assert_eq!(f.op(Some(&r),|t,c,v|c.ack(t,v,&term,w,None)),Ok(true));
    }
    #[test]
    fn c2_leaf_root_core_negative_malformed_actual_full_proof_is_not_terminal(){
        let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
        let r=f.offer(&a,fx::select("same"));f.deliver(&r);
        let w=f.begin(&r,&["same","other"]);let w=f.returned(&r,Effect::Rejected,w);
        let wrong=f.prior(&a,&["same"]);
        assert_eq!(f.op(Some(&r),|t,c,v|c.resolve_synthetic(t,v,&r,Effect::Rejected,w,wrong)),Err(BUSY));
        let now=f.prior(&a,&["same","other"]);
        assert_eq!(f.op(Some(&r),|t,c,v|c.resolve_synthetic(t,v,&r,Effect::Rejected,w,now)),Err(BUSY));
        assert_eq!(f.read_state(&r)["debt"]["phase"],"uncertain");
        assert!(f.read_state(&r)["terminal"].is_null());assert_eq!(f.pair(&a).stamp(),old.stamp());assert!(f.actor.active());
    }
    #[test]
    fn c2_leaf_root_core_v2_matching_begin_observation_mismatch_sticky_history_exact(){
        for which in 0..2{
            let mut f=Fixture::new();let a=f.a.clone();let r=f.offer(&a,fx::select("same"));f.deliver(&r);
            let w=f.slot(&a).witness;let mut drift=w;let mut lease=1;
            if which==0{drift.revision+=1}else{lease=0}
            let before=f.prior(&a,&["same","other"]);
            assert_eq!(f.op(Some(&r),|t,c,v|c.begin_synthetic(t,v,&r,drift,lease,before)),Err(BUSY));
            let before=f.prior(&a,&["same","other"]);
            assert_eq!(f.op(Some(&r),|t,c,v|c.begin_synthetic(t,v,&r,w,1,before)),Err(BUSY));
            assert_eq!(f.read_state(&r)["debt"]["phase"],"uncertain");
        }
        let mut f=Fixture::new();let a=f.a.clone();let old=f.offer(&a,fx::select("same"));f.deliver(&old);
        let w=f.slot(&a).witness;let before=f.prior(&a,&["same","other"]);
        f.op(Some(&old),|t,c,v|c.decline_synthetic(t,v,&old,w,before)).unwrap();
        let term=f.lane().tx.as_ref().unwrap().terminal.as_ref().unwrap().wire();
        assert_eq!(f.op(Some(&old),|t,c,v|c.ack(t,v,&term,w,None)),Ok(true));
        let new=f.offer(&a,fx::select("other"));
        assert_eq!(f.read_state(&old)["last_ack"]["outcome"],"cancelled");
        let invalid={let mut r=old.clone();r.serial=new.serial+1;r};
        f.op(None,|_,c,_|{c.latest=Some(CoreTerminal{receipt:Arc::new(invalid.clone()),outcome:Outcome::Cancelled,actual:invalid.expected,capture:Witness{instance:1,lifetime:1,revision:1},borrow:None});Ok(())}).unwrap();
        assert!(matches!(f.op(Some(&invalid),|t,c,v|c.state(t,v,&invalid)),Err(STALE)));
        let bad=LeafTerminalV2{receipt:invalid.clone(),outcome:Outcome::Cancelled,actual:invalid.expected};
        assert_eq!(f.op(Some(&invalid),|t,c,v|c.ack(t,v,&bad,w,None)),Err(STALE));
        assert!(f.op(None,|t,_,_|Ok(t.leaf_hold.as_ref().is_some_and(|h|h.serial==new.serial))).unwrap());
    }

    #[test]
    fn c2_leaf_root_core_v2_terminal_same_structural_stamp_actual_drift_sticky(){
        for direct_ack in [false,true]{
            let mut f=Fixture::new();let a=f.a.clone();let old=f.pair(&a);
            let r=f.offer(&a,fx::filter("mixed"));f.deliver(&r);
            let w=f.begin(&r,&["same","other"]);let w=f.returned(&r,Effect::Committed,w);
            let post=fx::post_filter(&old,&["same","new"],None,&f.slot(&a).child.meta,Some("mixed"),None);
            let known=f.commit(&r,w,post);let actual=f.pair(&a).stamp();
            f.op(None,|_,c,_|{
                let t=c.tx.as_mut().unwrap().terminal.as_mut().unwrap();
                t.actual.header.filters+=1;assert!(t.valid(),"structurally valid but not actual private Pair");Ok(())
            }).unwrap();
            if direct_ack{assert_eq!(f.ack(&known,w),Err(BUSY));}
            let state=f.read_state(&r);assert!(state["terminal"].is_null());assert_eq!(state["debt"]["phase"],"uncertain");
            f.op(None,|_,c,_|{c.tx.as_mut().unwrap().terminal.as_mut().unwrap().actual=actual;Ok(())}).unwrap();
            assert_eq!(f.ack(&known,w),Err(BUSY));assert_eq!(f.pair(&a).stamp(),actual);
            assert!(f.op(None,|t,_,_|Ok(t.leaf_hold.is_some())).unwrap());
        }
    }
}
