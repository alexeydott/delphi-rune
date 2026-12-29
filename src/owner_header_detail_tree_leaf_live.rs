// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Live V2 selection-only family. Uses the same actual Actor clock and private
//! Pair/Tree/RawBook/Nav, one root hold, exact posted callback custody. No
//! public raw child address or second source effect.
use super::*;
use super::super::super::super::{Terminal,TerminalKind};
use wire::leaf_wire::{FieldsV2,LiveRequest,RequestKind,UnionKind,FamilyDebtProof,FamilyTermProof};
use std::sync::Arc;

struct MountPending{
    child:PrivateChild,meta:LeafMeta,cat:Catalogue,capture:Witness,
    publication:Publication,read_bytes:usize,layout:Arc<()>,source_drifted:bool,
}
pub(super) struct LiveMode{
    pending:Option<MountPending>,
    last_read:Option<(u64,Option<Witness>)>,
}
impl LiveMode{
    pub(super) fn new()->Self{Self{pending:None,last_read:None}}
    pub(super) fn check_pending(&self,t:&Tree<'_>)->Result<(),Code>{
        let staged=t.pending.as_ref().and_then(|p|match &p.phase{ReadPhase::Staged(c)=>Some(c),_=>None});
        match (&self.pending,staged){
            (None,None)=>Ok(()),
            (Some(p),Some(c))=>{
                let actual=HeldPrivate::checked_child(&p.child,PublicationPhase::PendingAdoption)?;
                if p.publication!=c.publication||p.child.external.as_ref()!=Some(&p.publication)||p.cat!=c.catalogue||
                    super::super::super::super::charged(p.read_bytes,&p.cat)?!=c.charge||actual.stamp()!=p.publication.pair||
                    !p.capture.valid(){return Err(STALE)}
                p.meta.validate(actual)
            },
            _=>Err(STALE),
        }
    }
}
#[derive(Clone,Copy,Serialize)]
struct ReadDebtRef<'a>{token:&'a Token,phase:&'static str,cancel:bool,publication:Option<&'a Publication>}
#[derive(Clone,Copy,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
enum FamilyDebt<'a>{Read{read:ReadDebtRef<'a>},Leaf{leaf:DebtRef<'a>}}
#[derive(Clone,Copy,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
enum FamilyTerminal<'a>{Read{read:&'a Terminal},Leaf{leaf:TerminalRef<'a>}}
#[derive(Clone,Copy,Serialize)]
struct MountViewRef{
    role:&'static str,
    #[serde(skip_serializing_if="Option::is_none")]actual:Option<PairStamp>,
    #[serde(skip_serializing_if="Option::is_none")]previous:Option<PairStamp>,
    #[serde(skip_serializing_if="Option::is_none")]candidate:Option<PairStamp>,
}
impl MountViewRef{
    fn stable(pair:PairStamp)->Self{Self{role:"stable",actual:Some(pair),previous:None,candidate:None}}
}
#[derive(Serialize)]
struct MountRef<'a>{publication:&'a Publication,view:MountViewRef,witness:ProviderWitness}
#[derive(Serialize)]
struct FamilyRef<'a>{
    version:u16,scope:&'a Scope,actual:PairStamp,enabled:bool,registry:Option<u64>,
    mounted:Vec<MountRef<'a>>,debt:Option<FamilyDebt<'a>>,terminal:Option<FamilyTerminal<'a>>,last_ack:Option<FamilyTerminal<'a>>,
}
// Existing independent passive read-family envelope: four mounted
// controls plus two root read debt/terminal/ACK controls. The *additional
// active leaf* root controls remain exactly CONTROL, with both histories
// charged in its retained base. No leaf root bytes are moved into mounts.
const READ_ROOT_CONTROL:usize=CONTROL*2;
pub(super) fn read_root_total(retained:usize,phase:usize)->Result<usize,Code>{
    retained.checked_add(phase).filter(|n|*n<=READ_ROOT_CONTROL).ok_or(RANGE)
}
type MountExpected<'a>=(&'a Publication,&'a str,Option<PairStamp>,Option<PairStamp>,Option<PairStamp>,ProviderWitness);
fn family_root_peak(v:&FamilyRef<'_>,active:bool)->Result<usize,Code>{
    let root=FamilyRef{version:v.version,scope:v.scope,actual:v.actual,enabled:v.enabled,registry:v.registry,
        mounted:vec![],debt:v.debt,terminal:v.terminal,last_ack:v.last_ack};
    // Exact root raw plus strict typed parse, root State input scope and at
    // most existing mount-array separators. Actual mount shapes are separately
    // charged under their already retained mount reservation.
    let input=owned_scope_control(v.scope)?;
    let fixed=super::super::super::super::MAX_MOUNTS+5*std::mem::size_of::<Vec<()>>();
    if !active{
        let encode=wire_peak(&root,2,READ_ROOT_CONTROL)?.checked_add(input).and_then(|n|n.checked_add(fixed)).ok_or(RANGE)?;
        return Ok(owner_phase(v.scope,true,encode)?.max(owner_proof_phase(v.scope,true,input)?))
    }
    // Actual active decoder consumes/drops one complete strict typed nested
    // leaf at a time. Raw remains live; no reduction to retained history,
    // root owner/RootViews or any existing per-mount full decoder/scratch
    // reservation (the latter also covers persistent serde scratch).
    let m=wire_meter(&root,READ_ROOT_CONTROL)?;
    let debt=root.debt.as_ref().map(|d|match d{
        FamilyDebt::Read{read}=>FamilyDebtProof::Read(read.token,read.phase,read.cancel,read.publication),
        FamilyDebt::Leaf{leaf}=>FamilyDebtProof::Leaf(leaf.receipt,leaf.phase,leaf.effect,leaf.returned),
    });
    fn term<'a>(t:&FamilyTerminal<'a>)->FamilyTermProof<'a>{match t{
        FamilyTerminal::Read{read}=>FamilyTermProof::Read(*read),
        FamilyTerminal::Leaf{leaf}=>FamilyTermProof::Leaf(leaf.receipt,leaf.outcome,leaf.actual),
    }}
    let nested=leaf_wire::active_family_nested_peak(&mut ActiveIdentityMeter,root.scope,root.actual,root.registry,debt,root.terminal.as_ref().map(term),root.last_ack.as_ref().map(term))?;
    let member=nested.member;
    let scratch=m.largest.max(32).checked_next_power_of_two().and_then(|n|n.checked_mul(2)).ok_or(RANGE)?;
    let base_descriptor=leaf_wire::active_family_decoder_control_bytes();
    let descriptor=base_descriptor.checked_add(nested.descriptor).ok_or(RANGE)?;
    let encode=m.n.checked_add(member).and_then(|n|n.checked_add(scratch)).and_then(|n|n.checked_add(descriptor))
        .and_then(|n|n.checked_add(input)).and_then(|n|n.checked_add(fixed)).ok_or(RANGE)?;
    let proof=owner_proof_phase(v.scope,true,input)?;
    let encoded=owner_phase(v.scope,true,encode)?;
    let peak=encoded.max(proof);
    #[cfg(test)]{
        // Counter-only old envelope oracle; no extra raw or owned parse.
        let old_encode=m.n.checked_mul(2).and_then(|n|n.checked_add(scratch)).and_then(|n|n.checked_add(input)).and_then(|n|n.checked_add(fixed)).ok_or(RANGE)?;
        let old=owner_phase(v.scope,true,old_encode)?.max(proof);
        let whole=measured(&root.version)?.max(measured(root.scope)?).max(measured(&root.actual)?)
            .max(measured(&root.enabled)?).max(measured(&root.registry)?).max(measured(&root.mounted)?)
            .max(measured(&root.debt)?).max(measured(&root.terminal)?).max(measured(&root.last_ack)?);
        let prior_encode=m.n.checked_add(whole).and_then(|n|n.checked_add(scratch)).and_then(|n|n.checked_add(base_descriptor)).and_then(|n|n.checked_add(input)).and_then(|n|n.checked_add(fixed)).ok_or(RANGE)?;
        let prior=owner_phase(v.scope,true,prior_encode)?.max(proof);
        crate::owner_header::detail_tree_model::c2_control_trace(format_args!("family_stream raw={} whole={whole} member={member} largest={} scratch={scratch} base_descriptor={base_descriptor} nested_descriptor={} descriptor={descriptor} input={input} fixed={fixed} encoded={encoded} proof={proof} old={old} prior={prior} new={peak} cap={CONTROL}",m.n,m.largest,nested.descriptor));
    }
    Ok(peak)
}
pub(super) fn leaf_family_peak(t:&Tree<'_>,debt:DebtRef<'_>,terminal:TerminalRef<'_>,old:Option<&CoreTerminal>)->Result<usize,Code>{
    if t.pending.is_some()||t.terminal.is_some(){return Err(BUSY)}
    let a=FamilyRef{version:2,scope:&t.root,actual:t.root_pair,enabled:true,registry:t.registry,mounted:vec![],
        debt:Some(FamilyDebt::Leaf{leaf:debt}),terminal:None,last_ack:latest(t.clock.last_ack.as_ref(),old)};
    // Measure both with the latest exact historically emitted role.
    let first=family_root_peak(&a,true)?;
    let b=FamilyRef{debt:None,terminal:Some(FamilyTerminal::Leaf{leaf:terminal}),..a};
    Ok(first.max(family_root_peak(&b,true)?))
}
pub(super) fn widest_pair(mut p:PairStamp)->PairStamp{
    p.header.source=u64::MAX;p.header.columns=u64::MAX;p.header.filters=u64::MAX;
    p.header.order=u64::MAX;p.header.choices=u64::MAX;
    p.body.version.generation=u64::MAX;p.body.version.revision=u64::MAX;p.body.data_epoch=u64::MAX;p.body.source_epoch=u64::MAX;p
}
fn widest_witness(w:Witness)->ProviderWitness{ProviderWitness{instance:w.instance,lifetime:w.lifetime,revision:u64::MAX}}
fn mount_control(publication:&Publication,scope:&Scope,internal:&PublicationId,w:Witness)->Result<(),Code>{
    // Existing actual mount owner stores logical token, Tree publication and
    // private external publication, private Scope/PublicationId, stamp,
    // provider observation and layout pointer. Body/meta/catalogue and leaf
    // additional permit/control are independently charged elsewhere.
    let mut q=ControlCount{n:0,overflow:false};
    q.charge(&publication.token)?;q.charge(publication)?;q.charge(publication)?;
    q.charge(scope)?;
    let p=widest_pair(internal.actual);
    let max=NextPublicationControl{serial:u64::MAX,kind:h::PublicationKind::Refresh,scope:&internal.scope,
        prior:h::Prior{header:Some(p.header),body:p.body},actual:p};q.charge(&max)?;
    let p=widest_pair(publication.pair);let capture=widest_witness(w);
    q.charge(&(p,capture,u64::MAX))?;q.add(std::mem::size_of::<Arc<()>>())?;
    let worst=MountRef{publication,view:MountViewRef{role:"staged",actual:None,previous:Some(p),candidate:Some(p)},witness:capture};
    let adopted=MountRef{publication,view:MountViewRef{role:"adopted_await_ack",actual:Some(p),previous:None,candidate:None},witness:capture};
    let previous=MountRef{publication,view:MountViewRef{role:"previous_passive",actual:None,previous:Some(p),candidate:None},witness:capture};
    let stable=MountRef{publication,view:MountViewRef::stable(p),witness:capture};
    // Actual FamilyRef.mounted Vec entry + expected Vec entry + canonical raw
    // mount segment and strict decoded mount/witness copy + decoder scratch.
    let transient=wire_peak(&worst,2,CONTROL)?.max(wire_peak(&adopted,2,CONTROL)?).max(wire_peak(&previous,2,CONTROL)?).max(wire_peak(&stable,2,CONTROL)?).checked_add(std::mem::size_of::<MountRef<'_>>())
        .and_then(|n|n.checked_add(std::mem::size_of::<MountExpected<'_>>()+leaf_wire::live_mount_decode_capacity()+1)).ok_or(RANGE)?;
    #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("mount retained={} role_peak={transient} cap={CONTROL}",q.n));
    q.add(transient)
}
pub(super) fn leaf_mount_controls(t:&Tree<'_>,slots:&[Slot])->Result<(),Code>{
    for m in &t.mounted{
        let s=slots.iter().find(|s|s.child.mount().scope==m.publication.scope).ok_or(STALE)?;
        let private=&s.child.child;
        mount_control(&m.publication,&private.internal_scope,private.internal_publication.as_ref().ok_or(STALE)?,s.witness)?;
    }
    Ok(())
}
fn reply_family(v:&FamilyRef<'_>,leaf_bound:Option<usize>)->Result<Reply,Code>{
    let max_mounts=super::super::super::super::MAX_MOUNTS;
    if v.mounted.len()>max_mounts||v.mounted.capacity()!=v.mounted.len(){return Err(RANGE)}
    let root_peak=family_root_peak(v,leaf_bound.is_some())?;let root_limit=leaf_bound.unwrap_or(READ_ROOT_CONTROL);
    #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("family root_peak={root_peak} reserved={root_limit} mounts={}",v.mounted.len()));
    if root_peak>root_limit{return Err(RANGE)}
    // Existing per-mount admission has already charged retained actual mount
    // controls and this exact-role raw/parse/Vec contribution; also reject
    // a malformed unexpectedly oversized actual envelope before allocation.
    for m in &v.mounted{
        let n=wire_peak(m,2,CONTROL)?.checked_add(std::mem::size_of::<MountRef<'_>>())
            .and_then(|n|n.checked_add(std::mem::size_of::<MountExpected<'_>>()+leaf_wire::live_mount_decode_capacity()+1)).ok_or(RANGE)?;
        if n>CONTROL{return Err(RANGE)}
    }
    let limit=CONTROL.checked_mul(max_mounts+2).ok_or(RANGE)?;
    let bytes=bound_bytes(v,limit)?;
    #[cfg(test)]crate::owner_header::detail_tree_model::c2_control_trace(format_args!("family raw_capacity={} bytes={} exact={}",bytes.capacity(),bytes.len(),bytes.capacity()==bytes.len()));
    let mut expected:Vec<MountExpected<'_>>=Vec::new();
    expected.try_reserve_exact(v.mounted.len()).map_err(|_|RANGE)?;
    if expected.capacity()!=v.mounted.len(){return Err(RANGE)}
    for m in &v.mounted{expected.push((m.publication,m.view.role,m.view.actual,m.view.previous,m.view.candidate,m.witness));}
    let debt=v.debt.as_ref().map(|d|match d{
        FamilyDebt::Read{read}=>FamilyDebtProof::Read(read.token,read.phase,read.cancel,read.publication),
        FamilyDebt::Leaf{leaf}=>FamilyDebtProof::Leaf(leaf.receipt,leaf.phase,leaf.effect,leaf.returned),
    });
    fn term<'a>(t:&FamilyTerminal<'a>)->FamilyTermProof<'a>{match t{
        FamilyTerminal::Read{read}=>FamilyTermProof::Read(*read),
        FamilyTerminal::Leaf{leaf}=>FamilyTermProof::Leaf(leaf.receipt,leaf.outcome,leaf.actual),
    }}
    if leaf_bound.is_some(){
        leaf_wire::verify_live_family_state_active(&bytes,v.scope,v.actual,v.registry,&expected,debt,v.terminal.as_ref().map(term),v.last_ack.as_ref().map(term))?;
    }else{
        leaf_wire::verify_live_family_state(&bytes,v.scope,v.actual,v.registry,&expected,debt,v.terminal.as_ref().map(term),v.last_ack.as_ref().map(term))?;
    }
    Ok(Reply::Read(bytes))
}
// Worst-sized read terminal for the exact existing/prospective publication;
// all future numeric stamps/serials can grow but immutable path/token/root
// cannot. Never treated as authoritative publication/terminal.
#[derive(Serialize)]
struct CloseShape<'a>{serial:u64,token:&'a Token,kind:TerminalKind,publication:Option<&'a Publication>,actual:Option<PairStamp>}
fn close_shape(p:&Publication)->CloseShape<'_>{
    // Sizing may run while active leaf root input / event/CStrings coexist.
    // No owned hypothetical Token, Publication or Terminal is made.
    CloseShape{serial:u64::MAX,token:&p.token,kind:TerminalKind::Collapsed,publication:Some(p),actual:Some(widest_pair(p.pair))}
}
#[cfg(test)]
pub(super) fn test_close_shape_bytes(p:&Publication)->bool{
    // Only a standalone test oracle before any offered leaf; production
    // close sizing never makes this clone.
    let owned=Terminal{serial:u64::MAX,token:p.token.clone(),kind:TerminalKind::Collapsed,
        publication:Some(p.clone()),actual:Some(widest_pair(p.pair))};
    serde_json::to_vec(&close_shape(p)).unwrap()==serde_json::to_vec(&owned).unwrap()
}
// Even with no current leaf tx the exact latest leaf remains readable and
// old ACK idempotent after additional read/collapse. Charge a conservative
// single CONTROL for BOTH retained read controls (latest and any current
// mutually-exclusive read debt/terminal), retained latest leaf, and largest
// true historical State or ACK phase. This is not extra active leaf allowance.
fn passive_history_room(read:usize,leaf:TerminalRef<'_>)->Result<(usize,usize),Code>{
    let cap=ProviderWitness{instance:u64::MAX,lifetime:u64::MAX,revision:u64::MAX};
    let root=&leaf.receipt.root;
    let state=owner_phase(root,true,live_state_peak(&LiveStateRef{version:2,receipt:leaf.receipt,debt:None,terminal:None,last_ack:Some(leaf),witness:cap,borrow:Some(u64::MAX)})?)?;
    let ack_extra=measured(&(cap,Some(u64::MAX)))?;
    let shape=ack_ref(leaf);
    let ack=owner_phase(root,true,wire_peak(&shape,3,CONTROL)?.checked_add(ack_extra).ok_or(RANGE)?)?;
    let proof=owner_proof_phase(root,true,measured(&shape)?.checked_add(ack_extra).ok_or(RANGE)?)?
        .max(owner_proof_phase(root,true,measured(leaf.receipt)?)?);
    let numeric=measured(&(cap,Some(u64::MAX),cap,Some(u64::MAX)))?;
    let historical=measured(&leaf)?;let base=read.checked_mul(2).and_then(|n|n.checked_add(historical))
        .and_then(|n|n.checked_add(numeric+3*std::mem::size_of::<Arc<LeafReceiptV2>>())).ok_or(RANGE)?;
    control_sum(base,state.max(ack).max(proof))?;
    Ok((state,ack))
}
pub(super) fn passive_history_exact(t:&Tree<'_>,leaf:&CoreTerminal)->Result<(usize,usize),Code>{
    // Existing exact read lane is disjoint: pending OR terminal. Measure the
    // actual retained current and last read without creating any copy.
    if t.pending.is_some()&&t.terminal.is_some(){return Err(STALE)}
    let mut read=t.clock.last_ack.as_ref().map(measured).transpose()?.unwrap_or(0);
    if let Some(term)=t.terminal.as_ref(){read=read.max(measured(term)?);}
    if let Some(p)=t.pending.as_ref(){
        let (phase,publication)=match &p.phase{ReadPhase::Issued=>("issued",None),ReadPhase::Delivered=>("delivered",None),
            ReadPhase::Borrowed=>("borrowed",None),ReadPhase::Returned=>("returned",None),ReadPhase::Staged(c)=>("staged",Some(&c.publication))};
        read=read.max(measured(&ReadDebtRef{token:&p.token,phase,cancel:p.cancel,publication})?);
    }
    passive_history_room(read,leaf.view())
}
pub(super) fn read_close_headroom(t:&Tree<'_>,leaf:Option<TerminalRef<'_>>,candidate:Option<&Publication>)->Result<(),Code>{
    // This is the separate read-family root admission outside any active leaf
    // effect. Retain both histories after leaf ACK; bound successive close
    // terminals before mint/admission, not after actual owner retirement.
    let mut read=0;let mut scalar=32;
    if let Some(old)=t.clock.last_ack.as_ref(){let m=wire_meter(old,CONTROL)?;read=m.n;scalar=scalar.max(m.largest);}
    for p in t.mounted.iter().map(|m|&m.publication).chain(candidate){
        let term=close_shape(p);let m=wire_meter(&term,CONTROL)?;
        read=read.max(m.n);scalar=scalar.max(m.largest);
    }
    // Any later read/close can enlarge the retained read controls, so
    // prospectively reserve old historical leaf State/ACK at the SAME single
    // leaf CONTROL cap before read mint/stage/retire or a leaf source effect.
    // No first failure after effect, no consumption of independent read cap.
    if let Some(leaf)=leaf{passive_history_room(read,leaf)?;}
    let leaf=if let Some(leaf)=leaf.as_ref(){let m=wire_meter(leaf,CONTROL)?;scalar=scalar.max(m.largest);m.n}else{0};
    let empty=FamilyRef{version:2,scope:&t.root,actual:t.root_pair,enabled:true,registry:t.registry,mounted:vec![],debt:None,terminal:None,last_ack:None};
    // Retained old read, new current/read-prepared terminal, incoming read
    // terminal, and pending token are bounded by four read shapes. Leaf
    // historical capture and borrow remain; include it separately. Family
    // root raw+strict parse sees current term and greatest prior visible term
    // (either older read or exact leaf). Decoder scratch <= whole largest
    // term canonical length rounded up conservatively by 2. The bound may
    // deny a long new read *before* mint, protecting future close.
    let max=read.max(leaf);
    let empty_meter=wire_meter(&empty,READ_ROOT_CONTROL)?;
    let scratch=scalar.max(empty_meter.largest).checked_next_power_of_two().and_then(|v|v.checked_mul(2)).ok_or(RANGE)?;
    let cap=ProviderWitness{instance:u64::MAX,lifetime:u64::MAX,revision:u64::MAX};
    let numeric=measured(&(cap,Some(u64::MAX),cap,Some(u64::MAX)))?;
    let retained=read.checked_mul(4).and_then(|v|v.checked_add(leaf)).and_then(|v|v.checked_add(numeric)).ok_or(RANGE)?;
    let scope=owned_scope_control(&t.root)?;
    let root=empty_meter.n.checked_add(read).and_then(|v|v.checked_add(max)).and_then(|v|v.checked_add(96))
        .and_then(|v|v.checked_mul(2)).and_then(|v|v.checked_add(scratch))
        .and_then(|v|v.checked_add(scope)).and_then(|v|v.checked_add(super::super::super::super::MAX_MOUNTS+5*std::mem::size_of::<Vec<()>>())).ok_or(RANGE)?;
    // The actual read request/outer dispatch copies and current view
    // coexist with family raw/parse. Independent actual proof view ends
    // before encoding; bound proof plus typed read input separately.
    let phase=owner_phase(&t.root,true,root)?;
    let proof=owner_proof_phase(&t.root,true,read.checked_add(numeric).ok_or(RANGE)?)?;
    read_root_total(retained,phase.max(proof)).map(|_|())
}
fn prospective_load(t:&Tree<'_>,k:&Token)->Result<Publication,Code>{
    let serial=k.nonce.checked_add(1).ok_or(RANGE)?;
    let scope=BranchScope{root:t.root.clone(),registry:k.registry,path:k.path.clone(),lease:serial,source_incarnation:u64::MAX};
    Ok(Publication{serial,token:k.clone(),scope,pair:widest_pair(k.parent_pair)})
}
fn floor(t:&Terminal)->u64{t.serial.max(t.publication.as_ref().map_or(0,|p|p.serial))}
fn latest<'a>(read:Option<&'a Terminal>,leaf:Option<&'a CoreTerminal>)->Option<FamilyTerminal<'a>>{
    match(read,leaf){
        (Some(r),Some(l))if floor(r)>=l.receipt.serial=>Some(FamilyTerminal::Read{read:r}),
        (_,Some(l))=>Some(FamilyTerminal::Leaf{leaf:l.view()}),
        (Some(r),None)=>Some(FamilyTerminal::Read{read:r}),_=>None,
    }
}
fn post(f:&mut FieldsV2)->Result<PostRead,Code>{
    Ok(PostRead{header:f.header.take().ok_or(INVALID_SCHEMA)?,snapshot:f.snapshot.take().ok_or(INVALID_SCHEMA)?,
        relations:f.relations.take().ok_or(INVALID_SCHEMA)?,meta:LeafMeta::from_wire(f.leaf_view.take().ok_or(INVALID_SCHEMA)?)?})
}
fn witness(f:&FieldsV2)->Result<Witness,Code>{let w=Witness::from_wire(f.witness.ok_or(INVALID_SCHEMA)?);if !w.valid(){return Err(INVALID_SCHEMA)}Ok(w)}
fn returned(f:&FieldsV2)->Result<ReturnedWitness,Code>{let borrow=f.borrow.filter(|n|*n!=0).ok_or(INVALID_SCHEMA)?;Ok(ReturnedWitness{source:witness(f)?,borrow})}

impl Core{
    fn live_new()->Self{let mut c=Self::new();c.live=Some(LiveMode::new());c}
    fn live_parent(&self,t:&Tree<'_>,p:&Parent,expected:PairStamp,v:&RootView)->Result<(),Code>{
        if v.scope!=t.root||v.pair!=t.root_pair{return Err(STALE)}
        t.current_parent(p,expected)?;
        if let Parent::Branch(b)=p{let i=self.slot_index(b)?;Self::stable_slot(t,&self.slots[i])?;}
        Ok(())
    }
    fn live_mint(&mut self,t:&mut Tree<'_>,v:&RootView,p:Parent,expected:PairStamp,row:&str,slot:&str)->Result<Token,Code>{
        if self.tx.is_some()||self.closing{return Err(BUSY)}
        self.mapping(t,None)?;self.live_parent(t,&p,expected,v)?;
        let planned=t.plan_load(p.clone(),expected,row,slot)?;
        let id=prospective_load(t,&planned)?;
        read_close_headroom(t,self.latest.as_ref().map(CoreTerminal::view),Some(&id))?;drop(id);drop(planned);
        t.load(p,expected,row,slot)
    }
    fn live_issued(&mut self,t:&Tree<'_>,v:&RootView,k:&Token)->Result<(),Code>{
        self.mapping(t,None)?;
        let p=t.pending_exact(k)?;if p.phase!=ReadPhase::Issued||p.cancel{return Err(STALE)}
        self.live_parent(t,&k.parent,k.parent_pair,v)
    }
    fn live_reject_mount(&mut self,t:&mut Tree<'_>,k:&Token,mut child:PrivateChild,code:Code)->Result<Reply,Code>{
        if child.retire(PublicationPhase::PendingAdoption).is_err(){self.orphan=Some(child);self.poison();return Err(HOST_ERROR)}
        t.reject_returned(k)?;Err(code)
    }
    fn live_resolve_mount(&mut self,t:&mut Tree<'_>,v:&RootView,k:Token,p:PostRead,capture:Witness,
        allocate:impl FnOnce(u64)->Result<(u64,u64,String),Code>)->Result<Reply,Code>{
        if t.pending_exact(&k)?.phase!=ReadPhase::Returned{return Err(STALE)}
        let prepared=(||{
            self.mapping(t,None)?;self.live_parent(t,&k.parent,k.parent_pair,v)?;
            let(generation,source,name)=allocate(t.clock.source_floor)?;
            if source<=t.clock.source_floor||!capture.valid(){return Err(STALE)}
            Ok((generation,source,name))
        })();
        let(generation,source,name)=match prepared{Ok(v)=>v,Err(code)=>{t.reject_returned(&k)?;return Err(code)}};
        let mut child=match HeldPrivate::prepare(k.clone(),p.header,p.snapshot,v.lease,v.scope.document_generation,generation,source,name,0){
            Ok(c)=>c,Err((code,Some(c)))=>{self.orphan=Some(c);self.poison();return Err(code)},
            Err((code,None))=>{t.reject_returned(&k)?;return Err(code)},
        };
        let prepared=(||{
            let actual=HeldPrivate::checked_child(&child,PublicationPhase::PendingAdoption)?;
            p.meta.validate(actual)?;
            if !h::detail::passive_header(&actual.header){return Err(UNSUPPORTED)}
            let cat=actual_catalogue(actual,p.relations)?;
            let(id,_)=t.plan_stage(&k,actual.stamp(),&cat,1)?;
            mount_control(&id,&child.internal_scope,child.internal_publication.as_ref().ok_or(STALE)?,capture)?;
            read_close_headroom(t,self.latest.as_ref().map(CoreTerminal::view),Some(&id))?;
            let bytes=projected_live(&id,actual,&cat,&p.meta,"load_staged",capture.wire())?;
            let stable=projected_live(&id,actual,&cat,&p.meta,"stable",capture.wire())?;
            // One departing exact read at a time; temporary role buffers must
            // fit together before external stage. Actual retained charge is
            // max canonical role size including witness.
            t.reserve_charge(bytes.capacity().checked_add(stable.capacity()).ok_or(RANGE)?)?;
            let n=bytes.len().max(stable.len());let(exact,charge)=t.plan_stage(&k,actual.stamp(),&cat,n)?;
            if exact!=id||charge!=super::super::super::super::charged(n,&cat)?{return Err(STALE)}
            t.reserve_charge(charge.checked_add(bytes.capacity()).and_then(|q|q.checked_add(stable.capacity())).ok_or(RANGE)?)?; Ok((id,cat,n,Arc::new(())))
        })();
        let(id,cat,n,layout)=match prepared{Ok(x)=>x,Err(code)=>return self.live_reject_mount(t,&k,child,code)};
        let live=self.live.as_mut().ok_or(UNSUPPORTED)?;
        if live.pending.is_some(){self.orphan=Some(child);self.poison();return Err(BUSY)}
        // These owned copies and slot capacity are all prepared before the
        // irreversible staged private owner publication is exposed.
        let mirror_cat=cat.clone();let p_id=id.clone();
        if t.stage(&k,id.pair,mirror_cat,n)!=Ok(id.clone()){
            self.orphan=Some(child);self.poison();return Err(HOST_ERROR)
        }
        child.external=Some(p_id.clone());
        live.pending=Some(MountPending{child,meta:p.meta,cat,capture,publication:p_id,read_bytes:n,layout,source_drifted:false});
        Ok(Reply::Status)
    }
    fn live_adopt_mount(&mut self,t:&mut Tree<'_>,v:&RootView,id:&Publication,w:Witness)->Result<Reply,Code>{
        self.mapping(t,None)?;self.live_parent(t,&id.token.parent,id.token.parent_pair,v)?;
        let c=t.staged(id)?;
        let p=self.live.as_ref().and_then(|l|l.pending.as_ref()).filter(|p|&p.publication==id).ok_or(STALE)?;
        if p.source_drifted||t.pending_exact(&id.token)?.cancel{return Err(STALE)}
        if p.capture!=w{
            // A same exact staged-publication observation with changed
            // provider revision invalidates this mount forever. Read-only
            // staged candidate can still be exactly discarded; no corrected
            // witness may resurrect it.
            self.live.as_mut().expect("live").pending.as_mut().expect("exact staged").source_drifted=true;
            return Err(STALE)
        }
        mount_control(id,&p.child.internal_scope,p.child.internal_publication.as_ref().ok_or(STALE)?,p.capture)?;
        read_close_headroom(t,self.latest.as_ref().map(CoreTerminal::view),Some(id))?;
        // Complete all allocations and validation before private Adopt.
        let mounted=super::super::super::super::Mounted{load:id.token.clone(),publication:id.clone(),pair:id.pair,catalogue:c.catalogue.clone(),charge:c.charge};
        let terminal=Terminal{serial:id.token.nonce,token:id.token.clone(),kind:TerminalKind::Mounted,publication:Some(id.clone()),actual:Some(id.pair)};
        self.slots.try_reserve(1).map_err(|_|RANGE)?;t.mounted.try_reserve(1).map_err(|_|RANGE)?;
        let p=self.live.as_mut().and_then(|l|l.pending.as_mut()).expect("exact prepared live mount");
        if p.child.headers.adopt_at(p.child.internal_publication.as_ref().ok_or(STALE)?).is_err(){
            self.poison();return Err(BUSY)
        }
        // Actual adopted private Pair must be independently observable; any
        // uncertain post-call state keeps pending custody and no terminal.
        if HeldPrivate::checked_child(&p.child,PublicationPhase::Adopted).is_err(){self.poison();return Err(BUSY)}
        let p=self.live.as_mut().expect("live").pending.take().expect("exact adopted pending");
        let c=HeldPrivate{child:p.child,meta:p.meta,catalogue:p.cat,read_bytes:p.read_bytes,active:None,staged:None,
            adopted_pending:false,negative:false,unknown:false};
        self.slots.push(Slot{child:c,witness:p.capture,borrow_floor:0,layout:Some(p.layout)});
        t.mounted.push(mounted);t.pending=None;t.terminal=Some(terminal);Ok(Reply::Status)
    }
    fn live_discard_mount(&mut self,t:&mut Tree<'_>,id:&Publication)->Result<Reply,Code>{
        self.mapping(t,None)?;t.staged(id)?;
        let p=self.live.as_mut().and_then(|l|l.pending.as_mut()).filter(|p|&p.publication==id).ok_or(STALE)?;
        // Read-only detached owner response: no source Apply has taken place.
        // Exact actual private retirement must succeed before release.
        read_close_headroom(t,self.latest.as_ref().map(CoreTerminal::view),Some(id))?;
        let term=Terminal{serial:id.token.nonce,token:id.token.clone(),kind:TerminalKind::Discarded,publication:Some(id.clone()),actual:None};
        if p.child.retire(PublicationPhase::PendingAdoption).is_err(){self.poison();return Err(BUSY)}
        self.live.as_mut().expect("live").pending=None;t.pending=None;t.terminal=Some(term);Ok(Reply::Status)
    }
    pub(super) fn live_collapse(&mut self,t:&mut Tree<'_>,id:&Publication,expected:PairStamp)->Result<Reply,Code>{
        if !t.lane_idle()||self.tx.is_some()||t.mounted.iter().any(|m|m.scope().under(&id.scope)){return Err(BUSY)}
        self.mapping(t,None)?;let i=self.slot_index(&id.scope)?;let m=t.branch(&id.scope)?;
        if m.publication!=*id||m.pair!=expected{return Err(STALE)}
        let idx=t.mounted.iter().position(|m|m.scope()==&id.scope).ok_or(STALE)?;
        let serial=t.next()?;
        read_close_headroom(t,self.latest.as_ref().map(CoreTerminal::view),Some(id))?;
        let term=Terminal{serial,token:m.load.clone(),kind:TerminalKind::Collapsed,publication:Some(m.publication.clone()),actual:Some(expected)};
        if self.slots[i].child.child.retire(PublicationPhase::Adopted).is_err(){self.poison();return Err(BUSY)}
        self.slots.remove(i);t.mounted.remove(idx);t.clock.serial=serial;t.terminal=Some(term);Ok(Reply::Status)
    }
    pub(super) fn live_read_ack(&mut self,t:&mut Tree<'_>,terminal:&Terminal,observed:Option<Witness>)->Result<Reply,Code>{
        let live=self.live.as_ref().ok_or(UNSUPPORTED)?;
        if let Some((old,w))=live.last_read.as_ref().filter(|(id,_)|*id==terminal.serial&&t.clock.last_ack.as_ref()==Some(terminal)){
            if *old!=terminal.serial||*w!=observed{return Err(STALE)}
            return Ok(Reply::Status) // historical ACK cannot settle newer debt
        }
        if t.terminal.as_ref()!=Some(terminal)||self.tx.is_some(){return Err(STALE)}
        self.mapping(t,None)?;
        if terminal.kind==TerminalKind::Mounted{
            let p=terminal.publication.as_ref().ok_or(STALE)?;
            let i=self.slot_index(&p.scope)?;
            if self.slots[i].child.mount()!=p||observed!=Some(self.slots[i].witness){self.poison();return Err(BUSY)}
        }else if observed.is_some(){return Err(STALE)}
        let keep=terminal.serial;t.ack(terminal)?;
        self.live.as_mut().expect("live").last_read=Some((keep,observed));Ok(Reply::Status)
    }
    fn live_child(&mut self,t:&Tree<'_>,v:&RootView,k:&Token)->Result<Reply,Code>{
        if let Some(p)=self.live.as_ref().and_then(|l|l.pending.as_ref()).filter(|p|&p.publication.token==k){
            self.mapping(t,None)?;
            let pair=HeldPrivate::checked_child(&p.child,PublicationPhase::PendingAdoption)?;
            let bytes=projected_live(&p.publication,pair,&p.cat,&p.meta,"load_staged",p.capture.wire())?;
            let retained=super::super::super::super::charged(p.read_bytes,&p.cat)?;t.reserve_charge(retained.checked_add(bytes.capacity()).ok_or(RANGE)?)?;return Ok(Reply::Read(bytes))
        }
        let m=t.mounted.iter().find(|m|&m.load==k).ok_or(STALE)?;
        self.stable_read(t,v,m.scope(),m.pair).map(Reply::Read)
    }
    fn live_family_state(&mut self,t:&Tree<'_>,v:&RootView)->Result<Reply,Code>{
        // Underlying exact read/current terminal must be absent, not merely
        // hidden by the serialized active leaf precedence. Never invent a
        // positive family read for mixed root custody.
        if self.tx.is_some()&&(t.pending.is_some()||t.terminal.is_some()){self.poison();return Err(BUSY)}
        let except=if let Some(r)=self.tx.as_ref().map(|x|x.receipt.clone()){Some(self.check(t,v,&r)?)}else{None};
        self.mapping(t,except)?;
        leaf_mount_controls(t,&self.slots)?;
        let leaf_bound=self.tx.as_ref().map(|x|x.control.family);
        let mut mounted=Vec::new();mounted.try_reserve_exact(t.mounted.len()).map_err(|_|RANGE)?;
        if mounted.capacity()!=t.mounted.len(){return Err(RANGE)}
        for m in &t.mounted{
            let i=self.slot_index(m.scope())?;let s=&self.slots[i];
            let (view,witness)=if Some(i)==except{
                let x=self.tx.as_ref().ok_or(STALE)?;
                if let Some(term)=&x.terminal{
                    if term.outcome==Outcome::Committed{(MountViewRef{role:"adopted_await_ack",actual:Some(term.actual),previous:None,candidate:None},term.capture)}
                    else{(MountViewRef::stable(m.pair),s.witness)}
                }else if let Some(candidate)=s.child.staged.as_ref(){
                    (MountViewRef{role:"staged",actual:None,previous:Some(m.pair),candidate:Some(candidate.pair.stamp())},s.witness)
                }else{(MountViewRef{role:"previous_passive",actual:None,previous:Some(m.pair),candidate:None},s.witness)}
            }else{(MountViewRef::stable(m.pair),s.witness)};
            mounted.push(MountRef{publication:&m.publication,view,witness:witness.wire()})
        }
        let leaf=self.tx.as_ref();
        let terminal=if let Some(x)=leaf.and_then(|x|x.terminal.as_ref()){Some(FamilyTerminal::Leaf{leaf:x.view()})}
            else{t.terminal.as_ref().map(|read|FamilyTerminal::Read{read})};
        let debt=if terminal.is_some(){None}
        else if let Some(x)=leaf{Some(FamilyDebt::Leaf{leaf:DebtRef{receipt:&x.receipt,phase:x.phase,effect:x.effect,returned:x.returned}})}
        else{t.pending.as_ref().map(|p|{
            let(phase,publication)=match &p.phase{ReadPhase::Issued=>("issued",None),ReadPhase::Delivered=>("delivered",None),
                ReadPhase::Borrowed=>("borrowed",None),ReadPhase::Returned=>("returned",None),ReadPhase::Staged(c)=>("staged",Some(&c.publication))};
            FamilyDebt::Read{read:ReadDebtRef{token:&p.token,phase,cancel:p.cancel,publication}}
        })};
        let last_ack=latest(t.clock.last_ack.as_ref(),self.latest.as_ref());
        let reply=reply_family(&FamilyRef{version:2,scope:&t.root,actual:t.root_pair,enabled:t.registry.is_some(),registry:t.registry,mounted,debt,terminal,last_ack},leaf_bound);
        if leaf_bound.is_some()&&reply.is_err(){self.poison();return Err(BUSY)}reply
    }
    fn live_claim(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,owner:ThreadId,decline:bool)->Result<PostedClaim,Code>{
        self.check(t,v,r)?;
        let x=self.exact_id(r)?;let p=x.host.ok_or(STALE)?;
        if self.live.is_none()||p.proof.owner!=owner||!p.armed||!p.fired||p.claimed||x.phase!=LeafPhase::Delivered||x.terminal.is_some(){return Err(BUSY)}
        if !decline&&p.tail.is_some_and(|t|t.retired){return Err(STALE)}
        Ok(PostedClaim::Live{owner,serial:r.serial})
    }
    fn live_effect(&mut self,t:&Tree<'_>,v:&RootView,r:&LeafReceiptV2,e:Effect,borrow:u64)->Result<(),Code>{
        self.check(t,v,r)?;
        if self.exact_id(r)?.borrow!=Some(borrow){self.poison();return Err(BUSY)}
        self.effect_synthetic(t,v,r,e)
    }
    fn live_request(&mut self,t:&mut Tree<'_>,v:&RootView,owner:ThreadId,mut f:FieldsV2,
        allocate:impl FnOnce(u64)->Result<(u64,u64,String),Code>)->Result<Reply,Code>{
        use RequestKind::*;
        if self.live.is_none(){return Err(UNSUPPORTED)}
        // Exact current typed ingress already has the outer parser proof.
        // Charge any actually coexisting owned receipt + scalar shape; a
        // foreign request never acquires root controlled receipt ownership.
        if let (Some(x),Some(input))=(self.tx.as_ref(),f.receipt.as_ref()){
            if x.receipt.as_ref()==input{
                let shape=IngressControl{version:2,kind:"leaf_pre_effect_decline",witness:f.witness,borrow:f.borrow,effect:f.effect,actual:f.actual};
                let n=owner_proof_phase(&input.root,true,measured(input)?.checked_add(measured(&shape)?).ok_or(RANGE)?)?;
                if n>x.control.ingress{self.poison();return Err(BUSY)}
            }
        }
        let status=|r:Result<(),Code>|r.map(|_|Reply::Status);
        match f.kind{
            State=>self.live_family_state(t,v),
            Enable|Rebind=>Err(STALE), // handled before continuing family
            Child=>self.live_child(t,v,f.token.as_ref().ok_or(INVALID_SCHEMA)?),
            ChildCurrent=>{
                let p=f.publication.as_ref().ok_or(INVALID_SCHEMA)?;
                if t.branch(&p.scope)?.publication!=*p{return Err(STALE)}
                self.stable_read(t,v,&p.scope,f.expected.ok_or(INVALID_SCHEMA)?).map(Reply::Read)
            },
            BeginRead=>{let k=f.token.as_ref().ok_or(INVALID_SCHEMA)?;self.mapping(t,None)?;self.live_parent(t,&k.parent,k.parent_pair,v)?;status(t.begin_read(k))},
            Returned=>status(t.end_read(f.token.as_ref().ok_or(INVALID_SCHEMA)?)),
            Resolve=>{let k=f.token.take().ok_or(INVALID_SCHEMA)?;let w=witness(&f)?;let p=post(&mut f)?;self.live_resolve_mount(t,v,k,p,w,allocate)},
            Reject=>status(t.reject_returned(f.token.as_ref().ok_or(INVALID_SCHEMA)?)),
            Cancel=>status(t.cancel(f.token.as_ref().ok_or(INVALID_SCHEMA)?)),
            Adopt=>self.live_adopt_mount(t,v,f.publication.as_ref().ok_or(INVALID_SCHEMA)?,witness(&f)?),
            Discard=>self.live_discard_mount(t,f.publication.as_ref().ok_or(INVALID_SCHEMA)?),
            Collapse=>self.live_collapse(t,f.publication.as_ref().ok_or(INVALID_SCHEMA)?,f.expected.ok_or(INVALID_SCHEMA)?),
            Disable=>{if self.tx.is_some()||!self.slots.is_empty()||self.live.as_ref().is_none_or(|l|l.pending.is_some()){return Err(BUSY)}
                self.mapping(t,None)?;t.disable(f.registry.ok_or(INVALID_SCHEMA)?)?;status(t.release())},
            Ack=>{
                let terminal=f.terminal.take().ok_or(INVALID_SCHEMA)?;
                match terminal.kind{
                    UnionKind::Read=>self.live_read_ack(t,terminal.read.as_ref().ok_or(INVALID_SCHEMA)?,f.witness.map(Witness::from_wire)),
                    UnionKind::Leaf=>{
                        let term=terminal.leaf.as_ref().ok_or(INVALID_SCHEMA)?;let w=witness(&f)?;
                        let o=f.borrow.map(|borrow|ReturnedWitness{source:w,borrow});
                        self.ack(t,v,term,w,o).map(|_|Reply::Status)
                    },
                }
            },
            LeafBegin=>{
                let r=f.receipt.take().ok_or(INVALID_SCHEMA)?;let o=returned(&f)?;let before=post(&mut f)?;
                let claim=self.live_claim(t,v,&r,owner,false)?;
                status(self.begin_mode(t,v,&r,o.source,o.borrow,before,Some(claim)))
            },
            LeafPreEffectDecline=>{
                let r=f.receipt.take().ok_or(INVALID_SCHEMA)?;let w=witness(&f)?;let before=post(&mut f)?;
                let claim=self.live_claim(t,v,&r,owner,true)?;
                status(self.decline_mode(t,v,&r,w,before,Some(claim)))
            },
            LeafEffect=>status(self.live_effect(t,v,f.receipt.as_ref().ok_or(INVALID_SCHEMA)?,
                f.effect.ok_or(INVALID_SCHEMA)?,f.borrow.ok_or(INVALID_SCHEMA)?)),
            LeafReturned=>status(self.returned_synthetic(t,v,f.receipt.as_ref().ok_or(INVALID_SCHEMA)?,returned(&f)?)),
            LeafResolve=>{
                let r=f.receipt.take().ok_or(INVALID_SCHEMA)?;let o=returned(&f)?;let e=f.effect.ok_or(INVALID_SCHEMA)?;let p=post(&mut f)?;
                status(self.resolve_synthetic(t,v,&r,e,o,p))
            },
            LeafAdopt=>status(self.adopt(t,v,f.receipt.as_ref().ok_or(INVALID_SCHEMA)?,returned(&f)?,f.actual.ok_or(INVALID_SCHEMA)?)),
            LeafState=>{
                let input=f.receipt.take().ok_or(INVALID_SCHEMA)?;
                let r=self.state_receipt(&input)?;drop(input);
                self.state(t,v,&r).map(Reply::Read)
            },
            LeafChild=>self.child_read(t,v,f.receipt.as_ref().ok_or(INVALID_SCHEMA)?).map(Reply::Read),
        }
    }
}
impl Actor{
    pub(crate) fn live_v2(&self)->bool{self.leaf_core.as_ref().is_some_and(|c|c.live.is_some())}
    pub(crate) fn new_live_v2(book:&mut Book,v:&RootView,r:Vec<h::detail::Relation>,owner:ThreadId)->Result<Self,Code>{
        if v.lease.thread!=owner||!v.lease.interactive{return Err(STALE)}
        book.check_bound_native(&v.scope,Some(v.lease),v.scope.document_generation)?;
        super::super::super::root_view(book,&v.scope,v.lease,v.spec.clone(),v.spec.owner_cell.as_ref().ok_or(STALE)?)?;
        let mut a=Self::new(book,v,r)?;a.leaf_core=Some(Core::live_new());Ok(a)
    }
    pub(crate) fn enable_live_v2(&mut self,book:&mut Book,v:&RootView,r:Vec<h::detail::Relation>,owner:ThreadId)->Result<(),Code>{
        if !self.live_v2()||self.active()||v.scope!=*self.scope()||v.lease.thread!=owner{return Err(BUSY)}
        let old=self.leaf_core.take().ok_or(STALE)?;
        if old.uncertain||old.orphan.is_some()||old.tx.is_some()||!old.slots.is_empty()||old.live.as_ref().is_none_or(|l|l.pending.is_some()){
            self.leaf_core=Some(old);return Err(BUSY)
        }
        match self.enable(book,v,r){
            Ok(())=>{
                let mut c=Core::live_new();c.root_borrow_floor=old.root_borrow_floor;
                // The actual disabled Tree keeps its most recent read ACK.
                // A prior leaf ACK never authorizes a new registry request.
                c.live.as_mut().expect("live").last_read=old.live.and_then(|l|l.last_read);
                self.leaf_core=Some(c);Ok(())
            },
            Err(e)=>{self.leaf_core=Some(old);Err(e)},
        }
    }
    pub(crate) fn live_disabled_state(scope:&Scope,actual:PairStamp)->Result<Reply,Code>{
        reply_family(&FamilyRef{version:2,scope,actual,enabled:false,registry:None,mounted:vec![],debt:None,terminal:None,last_ack:None},None)
    }
    pub(crate) fn request_live(&mut self,book:&mut Book,r:LiveRequest,current:Result<RootView,Code>,owner:ThreadId,
        allocate:impl FnOnce(u64)->Result<(u64,u64,String),Code>)->Result<Reply,Code>{
        if !self.live_v2()||r.root_scope()!=self.scope(){return Err(STALE)}
        let f=r.into_fields();
        if !self.active(){
            let c=self.leaf_core.as_ref().ok_or(UNSUPPORTED)?;
            if f.kind==RequestKind::State{return reply_family(&FamilyRef{version:2,scope:self.scope(),actual:current?.pair,enabled:false,registry:None,
                mounted:vec![],debt:None,terminal:None,last_ack:latest(self.clock.last_ack.as_ref(),c.latest.as_ref())},None)}
            if f.kind==RequestKind::Ack&&f.terminal.as_ref().and_then(|t|t.read.as_ref()).is_some_and(|t|
                self.clock.last_ack.as_ref()==Some(t)&&c.live.as_ref().and_then(|l|l.last_read.as_ref()).is_some_and(|(id,w)|*id==t.serial&&*w==f.witness.map(Witness::from_wire))){
                return Ok(Reply::Status)
            }
            return Err(STALE)
        }
        let v=match current{
            Ok(v)=>v,Err(e)=>{
                let c=self.leaf_core.as_mut().ok_or(UNSUPPORTED)?;
                if f.receipt.as_ref().or_else(||f.terminal.as_ref().and_then(|t|t.leaf.as_ref()).map(|x|&x.receipt)).is_some_and(|r|c.exact_id(r).is_ok()){c.poison()}
                return Err(e)
            },
        };
        if f.kind==RequestKind::Rebind{
            let c=self.leaf_core.as_ref().ok_or(UNSUPPORTED)?;
            if c.uncertain||c.tx.is_some()||!c.slots.is_empty()||c.live.as_ref().is_none_or(|l|l.pending.is_some()){return Err(BUSY)}
            let expected=f.expected.ok_or(INVALID_SCHEMA)?;let actual=f.actual.ok_or(INVALID_SCHEMA)?;
            if v.pair!=actual{return Err(STALE)}
            let cat=super::super::super::catalogue(&v,f.relations.ok_or(INVALID_SCHEMA)?)?;
            self.call(book,|t,children,orphan,uncertain|{
                if *uncertain||orphan.is_some()||!children.is_empty(){return Err(BUSY)}
                t.rebind_root(f.registry.ok_or(INVALID_SCHEMA)?,expected,actual,cat)?;Ok(Reply::Status)
            })
        }else{
            let exact=f.receipt.as_ref().or_else(||f.terminal.as_ref().and_then(|t|t.leaf.as_ref()).map(|x|&x.receipt))
                .is_some_and(|r|self.leaf_core.as_ref().is_some_and(|c|c.exact_id(r).is_ok()));
            self.call_leaf_core_on_match(book,&v,exact,owner,|t,c|c.live_request(t,&v,owner,f,allocate))
        }
    }
    pub(crate) fn live_mint_read(&mut self,b:&mut Book,v:&RootView,parent:Parent,expected:PairStamp,row:&str,slot:&str)->Result<Token,Code>{
        if !self.live_v2(){return Err(UNSUPPORTED)}
        self.call_leaf_core_on(b,v,None,v.lease.thread,|t,c|c.live_mint(t,v,parent,expected,row,slot))
    }
    pub(crate) fn live_issued_read(&mut self,b:&mut Book,v:&RootView,k:&Token)->Result<(),Code>{
        self.call_leaf_core_on(b,v,None,v.lease.thread,|t,c|c.live_issued(t,v,k))
    }
    pub(crate) fn live_delivered_read(&mut self,b:&mut Book,k:&Token,delivered:bool)->Result<(),Code>{
        if !self.live_v2()||self.leaf_core.as_ref().is_none_or(|c|c.uncertain||c.orphan.is_some()){return Err(BUSY)}
        self.call(b,|t,_,_,_|t.delivery(k,if delivered{Delivery::Delivered}else{Delivery::DefinitelyNotDelivered}))
    }
}

fn selection_view(meta:&LeafMeta)->Option<visual::SelectionView>{
    (meta.kind=="interactive").then(||visual::SelectionView{mode:meta.selection_mode,clear:meta.clear_selection,epoch:meta.selection.epoch,target:meta.selection.target.clone()})
}
impl Actor{
    pub(crate) fn live_projection(&self,book:&Book,v:&RootView)->Result<Option<visual::Projection>,Code>{
        if !self.active(){return Ok(None)}
        let c=self.leaf_core.as_ref().filter(|x|x.live.is_some()).ok_or(STALE)?;
        if self.uncertain||self.orphan.is_some()||c.uncertain||c.orphan.is_some()||book.serial!=self.clock.serial||book.detail_child_incarnation!=self.clock.source_floor{return Err(BUSY)}
        let f=self.family.as_ref().ok_or(BUSY)?;
        if f.root!=v.scope||f.root_pair!=v.pair||f.released||!self.clock.active||c.slots.len()!=f.mounted.len()||c.tx.is_some()!=f.leaf_hold.is_some(){return Err(STALE)}
        let registry=f.registry.ok_or(STALE)?;
        let pending=f.pending.as_ref().map(|p|visual::Pending{token:p.token.clone(),cancelable:!p.cancel&&!matches!(&p.phase,ReadPhase::Staged(_))});
        // Verify actual staged lazy mount while retaining parent display; it
        // is never rendered as a mounted child until actual Adopt.
        let actual_pending=c.live.as_ref().and_then(|l|l.pending.as_ref());
        let staged=f.pending.as_ref().and_then(|p|match &p.phase{ReadPhase::Staged(s)=>Some(s),_=>None});
        match(actual_pending,staged){
            (None,None)=>{},
            (Some(p),Some(s))if p.publication==s.publication&&p.cat==s.catalogue&&p.child.external.as_ref()==Some(&p.publication)&&
                HeldPrivate::checked_child(&p.child,PublicationPhase::PendingAdoption)?.stamp()==p.publication.pair=>{},
            _=>return Err(STALE),
        }
        let mut branches=Vec::with_capacity(f.mounted.len());
        for m in &f.mounted{
            let slot=&c.slots[c.slot_index(m.scope())?];let child=&slot.child;
            if child.mount()!=&m.publication||child.catalogue!=m.catalogue||super::super::super::super::charged(child.read_bytes,&child.catalogue)?!=m.charge||!slot.witness.valid(){return Err(STALE)}
            let layout=slot.layout.as_ref().ok_or(STALE)?.clone();let mut node=child.child.node.clone();
            let (pair,meta)=if let Some(x)=c.tx.as_ref().filter(|x|x.receipt.branch==*m.scope()){
                let p=child.active.as_ref().ok_or(STALE)?;
                if f.leaf_hold.as_ref().is_none_or(|h|!Arc::ptr_eq(h,&p.hold)||h.as_ref()!=p.hold.as_ref())||self.clock.serial!=p.hold.serial||p.mount()?!=&m.publication||
                    p.old.stamp()!=m.pair||p.catalogue!=m.catalogue||p.meta!=child.meta||p.receipt.as_ref().is_none_or(|r|!Arc::ptr_eq(r,&x.receipt)){return Err(STALE)}
                if let Some(next)=child.staged.as_ref(){
                    let phase=if child.adopted_pending{PublicationPhase::Adopted}else{PublicationPhase::PendingAdoption};
                    let actual=HeldPrivate::checked_child(&child.child,phase)?;
                    if child.child.internal_publication.as_ref()!=Some(&next.id)||!Arc::ptr_eq(&actual.spec,&next.pair.spec)||!actual.same_content(&next.pair)?||
                        next.next_cat!=m.catalogue||!matches!(&p.action,LeafAction::Select{..}|LeafAction::ClearSelection){return Err(STALE)}
                    if child.adopted_pending{
                        if x.terminal.as_ref().is_none_or(|t|t.outcome!=Outcome::Committed||t.actual!=actual.stamp()){return Err(STALE)}
                        (actual,&next.next_meta)
                    }else{
                        // The new private Pair is staged, not displayed or
                        // actionable. Render only the exact immutable previous.
                        node.data_nav=Some(crate::data_nav::Nav(next.old_pair.spec.clone()));
                        (&next.old_pair,&next.old_meta)
                    }
                }else{
                    let actual=HeldPrivate::checked_child(&child.child,PublicationPhase::Adopted)?;
                    if actual.stamp()!=m.pair||!Arc::ptr_eq(&actual.spec,&p.old.spec){return Err(STALE)}
                    (actual,&child.meta)
                }
            }else{
                if child.active.is_some()||child.staged.is_some()||child.adopted_pending||child.negative||child.unknown{return Err(BUSY)}
                let actual=HeldPrivate::checked_child(&child.child,PublicationPhase::Adopted)?;
                if actual.stamp()!=m.pair{return Err(STALE)}(actual,&child.meta)
            };
            meta.validate(pair)?;
            if node.data_nav.as_ref().is_none_or(|n|!Arc::ptr_eq(&n.0,&pair.spec)){return Err(STALE)}
            branches.push(visual::Branch{publication:m.publication.clone(),node:Arc::new(node),relations:m.catalogue.relations.clone(),
                current:pair.stamp(),selection:selection_view(meta),layout:Some(layout)});
        }
        Ok(Some(visual::Projection{root:v.scope.clone(),pair:v.pair,registry,serial:self.clock.serial,header:v.spec.owner_header.clone().ok_or(STALE)?,
            relations:f.root_catalogue.as_ref().ok_or(STALE)?.relations.clone(),branches,pending,
            blocked:f.terminal.is_some()||f.leaf_hold.is_some()||c.tx.is_some(),live_v2:true}))
    }
    pub(crate) fn live_leaf_offer(&mut self,b:&mut Book,v:&RootView,p:HostLeafProof,i:visual::LeafIntent,up:NativeLeafUp)->Result<Option<HostLeafReceipt>,Code>{
        if !self.live_v2(){return Err(UNSUPPORTED)}
        // Exact current projection/Drawn was proved by the host. Reattest
        // actual private scope/pair/current selection here before reserve.
        self.call_leaf_core_on(b,v,None,p.owner,|t,c|{
            if t.registry!=Some(i.registry)||t.clock.serial!=i.serial||!matches!(&i.action,LeafAction::Select{..}|LeafAction::ClearSelection){return Err(STALE)}
            let slot=&c.slots[c.slot_index(&i.publication.scope)?];
            if slot.child.mount()!=&i.publication||t.branch(&i.publication.scope)?.pair!=i.expected||slot.child.meta.selection.epoch!=i.selection_epoch{return Err(STALE)}
            let w=slot.witness;
            c.offer_mode(t,v,&i.publication.scope,i.action,w,Some(p),Some(up)).map(|r|r.map(|(r,event)|HostLeafReceipt(r,event)))
        })
    }
    pub(crate) fn live_leaf_arm(&mut self,b:&mut Book,v:&RootView,p:HostLeafProof,r:&HostLeafReceipt)->Result<(),Code>{
        if !self.live_v2(){return Err(UNSUPPORTED)}
        self.call_leaf_core_on(b,v,Some(&r.0),p.owner,|t,c|{
            let retained=c.exact_id(&r.0)?.prior;
            // Worker compares retained native/marker authority; externally
            // observed source witness is independently checked at owner Begin.
            c.arm_host(t,v,&r.0,p,HostLeafObservation(retained))
        })
    }
    pub(crate) fn live_toggle(&mut self,b:&mut Book,v:&RootView,i:&visual::Intent)->Result<Reply,Code>{
        if !self.live_v2()||i.version!=2{return Err(UNSUPPORTED)}
        self.call_leaf_core_on(b,v,None,v.lease.thread,|t,c|match &i.kind{
            visual::IntentKind::Cancel(k)=>t.cancel(k).map(|_|Reply::Status),
            visual::IntentKind::Collapse(p,current)=>c.live_collapse(t,p,*current),
            _=>Err(STALE),
        })
    }
}
