// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual EventTarget callback and owner-posted local borrow on real host
//! worker. Synthetic child ingress and trusted synthetic root business Drawn
//! ONLY: actual retained root renderer readiness, no live marker/Pascal/GUI.
use super::*;
use super::super::tests as fx;
use crate::host::{RuneHost,GuiClient,owner_header_detail_tree_host::HeldLeafEventFault,in_callback,callback_depth};
use std::{ffi::{c_void,c_char,CStr},sync::{Mutex,atomic::{AtomicPtr,AtomicU64,Ordering,AtomicBool}}};
use serde_json::Value;

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum HostLeafScenario{Success,Independent,MissingCallback,Unfired,StaleBeforeFire,Ignored,PreeffectDenied,DeclineDrift,LostCapture,LostBegin,Rejected,Unknown,PostFailure,DriftAfterReturn,CloseBeforeEffect,CloseAfterEffect}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum CaptureMode{Post,Ignore,Lose}
// Opaque non-Clone authority created ONLY by the real callback and
// consumed on the exact owner turn. The parent Core can inspect via methods
// but cannot manufacture these private fields from an outward receipt.
pub(super) struct Posted{receipt:HostLeafReceipt,owner:ThreadId,ignored:bool}
impl Posted{
    pub(super) fn matches(&self,r:&LeafReceiptV2,owner:ThreadId)->bool{self.receipt.0.as_ref()==r&&self.owner==owner}
    pub(super) fn ignored(&self)->bool{self.ignored}
}
struct ReceiverState{mode:CaptureMode,posted:Option<Posted>,calls:usize,captures:usize,reentrant:Option<Code>,failed:bool}
pub(crate) struct HostLeafReceiver{
    owner:ThreadId,host:AtomicPtr<RuneHost>,state:Mutex<ReceiverState>,panic:AtomicBool,
}
impl HostLeafReceiver{
    pub(crate) fn new()->Self{Self{owner:std::thread::current().id(),host:AtomicPtr::new(std::ptr::null_mut()),
        state:Mutex::new(ReceiverState{mode:CaptureMode::Post,posted:None,calls:0,captures:0,reentrant:None,failed:false}),panic:AtomicBool::new(false)}}
    pub(crate) fn bind(&self,h:&RuneHost){
        assert_eq!(self.owner,h.owner_source_thread);
        assert!(self.host.compare_exchange(std::ptr::null_mut(),h as *const _ as *mut _,Ordering::AcqRel,Ordering::Acquire).is_ok());
    }
    fn mode(&self,m:CaptureMode){assert!(!in_callback());self.state.lock().unwrap().mode=m}
    fn take(&self,receipt:&HostLeafReceipt)->Result<Posted,Code>{
        if in_callback()||self.owner!=std::thread::current().id(){return Err(BUSY)}
        let mut s=self.state.lock().map_err(|_|HOST_ERROR)?;
        if s.failed||self.panic.load(Ordering::Acquire){return Err(BUSY)}
        if s.posted.as_ref().is_none_or(|p|p.receipt.0!=receipt.0||p.owner!=self.owner){return Err(STALE)}
        s.posted.take().ok_or(STALE)
    }
    fn counts(&self)->(usize,usize,Option<Code>){let s=self.state.lock().unwrap();(s.calls,s.captures,s.reentrant)}
    // This is the exact actual EventTarget C callback, not a helper invoked by
    // the posted owner. No panic crosses the foreign ABI, no source/native
    // mutation or pump inside the callback, a single bounded receiver slot.
    pub(crate) extern "C" fn callback(user:*mut c_void,control:*const c_char,kind:*const c_char,payload:*const c_char){
        if user.is_null(){return}
        let f=unsafe{&*(user as *const Self)};
        let result=std::panic::catch_unwind(std::panic::AssertUnwindSafe(||{
            let mut s=f.state.lock().map_err(|_|HOST_ERROR)?;
            s.calls=s.calls.checked_add(1).ok_or(RANGE)?;
            if control.is_null()||kind.is_null()||payload.is_null()||!in_callback()||callback_depth()!=1||std::thread::current().id()!=f.owner{
                s.failed=true;return Err(STALE)
            }
            let (n,k,b)=unsafe{(CStr::from_ptr(control).to_bytes(),CStr::from_ptr(kind).to_bytes(),CStr::from_ptr(payload).to_bytes())};
            if k!=b"table_detail_tree_leaf_offer"||b.len()>CONTROL{s.failed=true;return Err(INVALID_SCHEMA)}
            let r=leaf_wire::parse_core_event(b)?;
            if n!=r.root.instance.root.as_bytes()||b.len().checked_add(measured(&r)?).ok_or(RANGE)?>CONTROL{s.failed=true;return Err(STALE)}
            let h=f.host.load(Ordering::Acquire);
            if h.is_null(){s.failed=true;return Err(STALE)}
            // Actual attempt at a reentrant owner-worker transition: outer
            // callback guard must refuse before this closure is even run.
            let code=unsafe{&*h}.leaf_core_test_worker(r.root.clone(),|_,_,_,_|->Result<(),Code>{panic!("reentrant worker entered")}).err();
            s.reentrant=code;
            if code!=Some(BUSY){s.failed=true;return Err(BUSY)}
            if s.mode==CaptureMode::Lose{s.failed=true;return Ok(())}
            if s.posted.is_some(){s.failed=true;return Err(BUSY)}
            let ignored=s.mode==CaptureMode::Ignore;
            s.posted=Some(Posted{receipt:HostLeafReceipt(Arc::new(r),0),owner:f.owner,ignored});
            s.captures=s.captures.checked_add(1).ok_or(RANGE)?;
            Ok(())
        }));
        if !matches!(result,Ok(Ok(()))){f.panic.store(true,Ordering::Release);}
    }
}

#[derive(Clone,Debug,PartialEq)]
struct OwnerProjection{header:Header,rows:Vec<String>,meta:LeafMeta}
impl OwnerProjection{
    fn new(source:u64)->Self{
        Self{header:fx::hdr(source,3,None),rows:vec!["same".into(),"other".into(),"extra".into()],meta:fx::meta(None)}
    }
    fn detached(&self)->PostRead{
        let rows=self.rows.iter().map(String::as_str).collect::<Vec<_>>();
        PostRead{header:self.header.clone(),snapshot:fx::snapshot(&rows,None),relations:fx::relations(&rows),meta:self.meta.clone()}
    }
}
static OWNER_IDS:AtomicU64=AtomicU64::new(1);
fn new_owner_witness()->Witness{
    let n=OWNER_IDS.try_update(Ordering::Relaxed,Ordering::Relaxed,|n|n.checked_add(1)).unwrap();
    Witness{instance:n,lifetime:n,revision:1}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum ApplyMode{Commit,Reject,UnknownAfterEffect,FailPostread,Skip}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum CloseAt{BeforeEffect,AfterEffect}
struct Owner{
    scope:BranchScope,thread:ThreadId,witness:Witness,next_borrow:u64,active:Option<u64>,returned:Option<u64>,
    source:OwnerProjection,retained:OwnerProjection,pending:Option<OwnerProjection>,allow_apply:bool,
    enters:usize,source_before:usize,apply_calls:usize,source_post:usize,natural:usize,effects:usize,
}
impl Owner{
    fn new(scope:BranchScope,source:u64,witness:Witness)->Self{
        let p=OwnerProjection::new(source);
        Self{scope,thread:std::thread::current().id(),witness,next_borrow:0,active:None,returned:None,
            source:p.clone(),retained:p,pending:None,allow_apply:true,enters:0,source_before:0,apply_calls:0,source_post:0,natural:0,effects:0}
    }
    fn observe(&self)->Result<Witness,Code>{
        if self.thread!=std::thread::current().id()||in_callback()||!self.witness.valid(){return Err(STALE)}Ok(self.witness)
    }
    // Read-only provider permission from independently current identity and
    // retained authenticated prior projection; not another source payload read.
    fn can_apply(&self,r:&LeafReceiptV2)->Result<bool,Code>{
        self.observe()?;
        Ok(self.allow_apply&&self.scope==r.branch&&r.valid())
    }
    fn retained_prior(&self)->PostRead{self.retained.detached()} // cached complete detached owner proof, not source read
    // The fixture owns both actual local source and retained detachment. This
    // is observational equality of its independent in-memory source state,
    // not a provider Read/Apply/borrow or a fabricated private Pair match.
    fn observe_prior_no_call(&self)->Result<Witness,Code>{
        let w=self.observe()?;
        if self.active.is_some()||self.pending.is_some()||self.source!=self.retained{return Err(STALE)}
        Ok(w)
    }
    fn allocate_borrow(&mut self)->Result<u64,Code>{
        if self.active.is_some()||self.pending.is_some(){return Err(BUSY)}
        self.next_borrow=self.next_borrow.checked_add(1).ok_or(RANGE)?;Ok(self.next_borrow)
    }
    fn enter(&mut self,borrow:u64,before:Witness)->Result<LocalBorrow<'_>,Code>{
        if self.observe()?!=before||self.active.is_some()||self.next_borrow!=borrow||borrow==0{return Err(STALE)}
        self.active=Some(borrow);self.enters+=1;Ok(LocalBorrow{owner:self,id:borrow})
    }
    fn observed_return(&self,id:u64)->Result<ReturnedWitness,Code>{
        if self.active.is_some()||self.returned!=Some(id){return Err(BUSY)}
        Ok(ReturnedWitness{source:self.observe()?,borrow:id})
    }
    fn settle_local(&mut self,term:&LeafTerminalV2){
        if term.outcome==Outcome::Committed{self.retained=self.pending.take().expect("actual owner retained postread")}
        else{assert!(self.pending.take().is_none_or(|p|p==self.retained));}
    }
}
struct LocalBorrow<'a>{owner:&'a mut Owner,id:u64}
impl LocalBorrow<'_>{
    fn before(&mut self,r:&LeafReceiptV2)->Result<bool,Code>{
        let o=&mut self.owner;
        if o.active!=Some(self.id)||o.scope!=r.branch||o.thread!=std::thread::current().id()||in_callback(){return Err(STALE)}
        o.source_before+=1;Ok(o.source==o.retained)
    }
    fn apply(&mut self,r:&LeafReceiptV2,mode:ApplyMode)->Result<Effect,Code>{
        let o=&mut self.owner;
        if !o.allow_apply||o.active!=Some(self.id)||o.scope!=r.branch||mode==ApplyMode::Skip{return Err(STALE)}
        o.apply_calls+=1;
        if mode==ApplyMode::Reject{return Ok(Effect::Rejected)}
        let mut next=o.source.clone();
        match r.action.kind{
            ActionKind::Select=>{
                let t=r.action.target.clone().ok_or(STALE)?;
                if !next.rows.iter().any(|x|x==t.row())||t.column()!=Some("child"){return Ok(Effect::Rejected)}
                next.meta.selection.target=Some(t);next.meta.selection.epoch=next.meta.selection.epoch.checked_add(1).ok_or(RANGE)?;
            },
            ActionKind::ClearSelection=>{
                if next.meta.selection.target.take().is_none(){return Ok(Effect::NotApplied)}
                next.meta.selection.epoch=next.meta.selection.epoch.checked_add(1).ok_or(RANGE)?;
            },
            ActionKind::ApplyFilter|ActionKind::ClearFilter=>{
                let filter=if r.action.kind==ActionKind::ApplyFilter{Some(r.action.criterion.clone().ok_or(STALE)?)}else{None};
                let base=["same","other","extra"];
                next.rows=if let Some(c)=filter.as_ref(){
                    let [h::FilterScalar::Text{value}]=c.values.as_slice()else{return Ok(Effect::Rejected)};
                    if c.column!="child"||!matches!(c.operator,FilterOperator::Equal|FilterOperator::NotEqual){return Ok(Effect::Rejected)}
                    base.iter().filter(|n|(**n==value.as_str())==(c.operator==FilterOperator::Equal)).map(|n|(*n).to_string()).collect()
                }else{base.iter().map(|n|(*n).into()).collect()};
                next.header.stamp.filters=next.header.stamp.filters.checked_add(1).ok_or(RANGE)?;
                next.header.source_total=next.rows.len()as u64;
                let c=&mut next.header.columns[0];
                c.filter_active=filter.is_some();c.filter_summary=filter.as_ref().and_then(|c|c.values.first()).and_then(|x|match x{h::FilterScalar::Text{value}=>Some(value.clone()),_=>None}).unwrap_or_default();
                c.inline_filter.as_mut().expect("actual owner filter").committed=filter.map_or(FilterCommitted::Absent,|criterion|FilterCommitted::Exact{criterion});
                if next.meta.selection.target.as_ref().is_some_and(|t|!next.rows.iter().any(|row|row==t.row())){
                    next.meta.selection.target=None;next.meta.selection.epoch=next.meta.selection.epoch.checked_add(1).ok_or(RANGE)?;
                }
            }
        }
        let revision=o.witness.revision.checked_add(1).ok_or(RANGE)?;
        o.source=next;o.witness.revision=revision;o.effects+=1;
        Ok(if mode==ApplyMode::UnknownAfterEffect{Effect::Unknown}else{Effect::Committed})
    }
    fn capture(&mut self,mode:ApplyMode)->Result<PostRead,Code>{
        let o=&mut self.owner;
        if o.active!=Some(self.id){return Err(BUSY)}
        o.source_post+=1;
        if mode==ApplyMode::FailPostread{return Err(HOST_ERROR)}
        let p=o.source.clone();let detached=p.detached();
        o.pending=Some(p);Ok(detached)
    }
}
impl Drop for LocalBorrow<'_>{
    fn drop(&mut self){
        assert_eq!(self.owner.active,Some(self.id));
        self.owner.active=None;self.owner.returned=Some(self.id);self.owner.natural+=1;
    }
}

struct HostFlow<'a>{h:&'a RuneHost,client:&'a GuiClient,root:Scope,pair:PairStamp,
    draw:fn(&RuneHost,&Scope,PairStamp,u64)->(Drawn,ViewStamp),frame:u64}
impl HostFlow<'_>{
    fn op<R:Send+'static>(&self,r:Option<&HostLeafReceipt>,f:impl FnOnce(&mut Tree<'_>,&mut Core,&RootView)->Result<R,Code>+Send+'static)->Result<R,Code>{
        let r=r.cloned();
        self.h.leaf_core_test_worker(self.root.clone(),move|a,b,v,owner|{
            assert_ne!(std::thread::current().id(),owner,"state worker not owner");
            let v=match v{Ok(v)=>v,Err(code)=>{if let Some(r)=r.as_ref(){a.host_leaf_lost(r)?;}return Err(code)}};
            a.call_leaf_core_on(b,&v,r.as_ref().map(|r|r.0.as_ref()),owner,|t,c|f(t,c,&v))
        })
    }
    fn mount(&self,row:&'static str)->Owner{
        let witness=new_owner_witness();
        let (scope,source)=self.op(None,move|t,c,v|{
            if c.tx.is_some()||c.latest.is_some(){return Err(BUSY)}
            c.slots.try_reserve(1).map_err(|_|RANGE)?;
            let source=t.clock.source_floor.checked_add(1).ok_or(RANGE)?;
            let k=t.load(Parent::Root(v.scope.clone()),v.pair,row,"detail")?;
            t.delivery(&k,Delivery::Delivered)?;t.begin_read(&k)?;t.end_read(&k)?;
            let rows=["same","other","extra"];
            let child=match HeldPrivate::prepare(k.clone(),fx::hdr(source,rows.len(),None),fx::snapshot(&rows,None),
                v.lease,v.scope.document_generation,source,source,format!("held_host_private_{source}"),0){
                Ok(x)=>x,Err((code,x))=>{c.orphan=x;c.uncertain=true;return Err(code)}
            };
            let child=match HeldPrivate::attach_for_test(t,&k,child,fx::meta(None),fx::relations(&rows)){
                Ok(x)=>x,Err((code,x))=>{c.orphan=Some(x);c.uncertain=true;return Err(code)}
            };
            let scope=child.mount().scope.clone();c.slots.push(Slot{child,witness,borrow_floor:0,layout:None});Ok((scope,source))
        }).unwrap();
        Owner::new(scope,source,witness)
    }
    fn offer(&mut self,o:&Owner,a:LeafAction,fault:HeldLeafEventFault,before:impl FnOnce()->Result<(),Code>)->Result<Option<HostLeafReceipt>,Code>{
        self.frame+=1;let (w,origin)=(self.draw)(self.h,&self.root,self.pair,self.frame);
        self.client.leaf_core_test_deliver(self.root.clone(),origin,w,HostLeafIntent{branch:o.scope.clone(),action:a,witness:o.observe()?},fault,||{before()?;Ok(HostLeafObservation(o.observe()?))})
    }
    fn state(&self,r:&HostLeafReceipt)->Value{
        let r2=r.clone();serde_json::from_slice(&self.op(Some(r),move|t,c,v|c.state(t,v,&r2.0)).unwrap()).unwrap()
    }
    fn child(&self,r:&HostLeafReceipt)->Value{
        let r2=r.clone();serde_json::from_slice(&self.op(Some(r),move|t,c,v|c.child_read(t,v,&r2.0)).unwrap()).unwrap()
    }
    fn stable(&self,o:&Owner)->Value{
        let scope=o.scope.clone();
        let p=self.op(None,move|t,_,_|Ok(t.branch(&scope)?.pair)).unwrap();let scope=o.scope.clone();
        serde_json::from_slice(&self.op(None,move|t,c,v|c.stable_read(t,v,&scope,p)).unwrap()).unwrap()
    }
    fn decline(&self,o:&mut Owner,r:&HostLeafReceipt,posted:Posted)->Result<LeafTerminalV2,Code>{
        if posted.owner!=o.thread||posted.receipt.0!=r.0||(!posted.ignored&&o.can_apply(&r.0)?){return Err(STALE)}
        let w=match o.observe_prior_no_call(){Ok(w)=>w,Err(_)=>{
            let r2=r.clone();self.op(Some(r),move|_,c,_|{c.exact_id(&r2.0)?;c.poison();Err::<(),_>(BUSY)})?;unreachable!()
        }};
        let before=o.retained_prior();let r2=r.clone();
        self.op(Some(r),move|t,c,v|c.decline_mode(t,v,&r2.0,w,before,Some(PostedClaim::Fixture(posted))))?;
        let terminal=self.terminal(r)?;
        let t=terminal.clone();assert!(self.op(Some(r),move|tree,c,v|c.ack(tree,v,&t,w,None))?);
        Ok(terminal)
    }
    fn terminal(&self,r:&HostLeafReceipt)->Result<LeafTerminalV2,Code>{
        let r2=r.clone();self.op(Some(r),move|_,c,_|Ok(c.exact_id(&r2.0)?.terminal.as_ref().ok_or(BUSY)?.wire()))
    }
    fn posted(&self,o:&mut Owner,r:&HostLeafReceipt,posted:Posted,mode:ApplyMode,close:Option<CloseAt>,lost_begin:bool,drift:bool)->Result<LeafTerminalV2,Code>{
        if posted.ignored||posted.owner!=o.thread||posted.receipt.0!=r.0{return Err(STALE)}
        if !o.can_apply(&r.0)?{return self.decline(o,r,posted)}
        let w=o.observe()?;let borrow=o.allocate_borrow()?;let prior=o.retained_prior();let r2=r.clone();
        // Actual callback-owned queue receipt is consumed here once. Caller
        // must not be in callback and cannot provide an arbitrary Posted.
        let begin_status=self.op(Some(r),move|t,c,v|c.begin_mode(t,v,&r2.0,w,borrow,prior,Some(PostedClaim::Fixture(posted))));
        // Fault fixture discards the real status only in this case; the
        // independent actual Borrowed readback is mandatory, no Begin retry.
        if !lost_begin{begin_status?}else{let _=begin_status;}
        if self.state(r)["debt"]["phase"]!="borrowed"{return Err(BUSY)}
        let actual_mode=if lost_begin||close==Some(CloseAt::BeforeEffect){ApplyMode::Skip}else{mode};
        let (effect,post)={
            let mut local=match o.enter(borrow,w){Ok(local)=>local,Err(_)=>{
                let r2=r.clone();self.op(Some(r),move|_,c,_|{c.exact_id(&r2.0)?;c.poison();Err::<(),_>(BUSY)})?;unreachable!()
            }};
            if close==Some(CloseAt::BeforeEffect){
                // Local held close latch after actual Borrowed, before a
                // source effect. No Apply allowed even though Begin succeeded.
                self.op(Some(r),|_,c,_|{c.closing=true;Ok(())})?;
                assert!(self.h.owner_header_close_pending(),"actual host family close veto, distinct from local latch");
            }
            let effect=match local.before(&r.0){
                Ok(true)if actual_mode==ApplyMode::Skip=>Effect::NotApplied,
                Ok(true)=>local.apply(&r.0,actual_mode).unwrap_or(Effect::Unknown),
                _=>Effect::Unknown,
            };
            let r2=r.clone();
            // Effect is recorded before fallible postread, while true local
            // borrow still exists. Unknown effect remains held.
            self.op(Some(r),move|t,c,v|c.effect_synthetic(t,v,&r2.0,effect))?;
            if close==Some(CloseAt::AfterEffect){
                assert_eq!(effect,Effect::Committed);
                // The known effect already occurred and was recorded while
                // real local borrow is alive. Now local close cannot cancel it.
                self.op(Some(r),|_,c,_|{c.closing=true;Ok(())})?;
                assert!(self.h.owner_header_close_pending(),"actual host family close veto, distinct from local latch");
            }
            let post=local.capture(actual_mode);
            (effect,post)
        }; // actual independent local natural return (Drop)
        let w=o.observed_return(borrow)?;
        let r2=r.clone();self.op(Some(r),move|t,c,v|c.returned_synthetic(t,v,&r2.0,w))?;
        let post=match post{Ok(v)=>v,Err(_)=>{
            let r2=r.clone();self.op(Some(r),move|_,c,_|{c.exact_id(&r2.0)?;c.poison();Err::<(),_>(BUSY)})?;unreachable!()
        }};
        if drift{o.witness.revision=o.witness.revision.checked_add(1).ok_or(RANGE)?}
        let observed=o.observed_return(borrow)?;let r2=r.clone();
        self.op(Some(r),move|t,c,v|c.resolve_synthetic(t,v,&r2.0,effect,observed,post))?;
        if effect==Effect::Committed{
            let stage=self.child(r);assert_eq!(stage["role"],"staged");
            let p:PairStamp=serde_json::from_value(stage["pair"].clone()).unwrap();
            let observed=o.observed_return(borrow)?;let r2=r.clone();
            self.op(Some(r),move|t,c,v|c.adopt(t,v,&r2.0,observed,p))?;
            let adopted=self.child(r);assert_eq!(adopted["role"],"adopted_await_ack");assert_eq!(adopted["pair"],stage["pair"]);
        }
        let term=self.terminal(r)?;
        // Receiver independently reads exact terminal, then actual ACK using
        // independent returned observation, not the intended provider effect.
        let state=self.state(r);assert_eq!(state["terminal"],serde_json::to_value(&term).unwrap());
        let observed=o.observed_return(borrow)?;let exact=term.clone();
        assert!(self.op(Some(r),move|t,c,v|c.ack(t,v,&exact,observed.source,Some(observed)))?);
        o.settle_local(&term);
        assert_eq!(self.state(r)["last_ack"],serde_json::to_value(&term).unwrap());
        Ok(term)
    }
}
fn not_equal(value:&str)->LeafAction{
    let LeafAction::ApplyFilter{column,mut criterion}=fx::filter(value)else{unreachable!()};
    criterion.operator=FilterOperator::NotEqual;LeafAction::ApplyFilter{column,criterion}
}
pub(crate) fn run_actual_host_scenario(h:&RuneHost,client:&GuiClient,root:Scope,pair:PairStamp,receiver:&HostLeafReceiver,
    draw:fn(&RuneHost,&Scope,PairStamp,u64)->(Drawn,ViewStamp),scenario:HostLeafScenario){
    h.leaf_core_test_install(root.clone(),pair,fx::relations(&["a","b"])).unwrap();
    let mut f=HostFlow{h,client,root,pair,draw,frame:0};
    let mut a=f.mount("a");let mut b=f.mount("b");
    let stable_a=f.stable(&a);let stable_b=f.stable(&b);
    match scenario{
        HostLeafScenario::MissingCallback=>{
            let serial=f.op(None,|t,_,_|Ok(t.clock.serial)).unwrap();
            assert!(matches!(f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())),Err(crate::NO_CALLBACK)));
            assert_eq!(f.op(None,|t,_,_|Ok(t.clock.serial)).unwrap(),serial);
            assert_eq!(f.stable(&a),stable_a);assert_eq!(receiver.counts(),(0,0,None));assert_eq!(a.apply_calls,0);
        },
        HostLeafScenario::Unfired=>{
            assert!(matches!(f.offer(&a,fx::select("same"),HeldLeafEventFault::Encode,||Ok(())),Err(INVALID_SCHEMA)));
            assert!(matches!(f.offer(&a,fx::select("same"),HeldLeafEventFault::Prepare,||Ok(())),Err(crate::BAD_ARGUMENT)));
            assert_eq!(receiver.counts(),(0,0,None));assert_eq!(f.stable(&a),stable_a);
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            assert_eq!(receiver.counts(),(1,1,Some(BUSY)));
            let posted=receiver.take(&r).unwrap();f.posted(&mut a,&r,posted,ApplyMode::Commit,None,false,false).unwrap();
            assert!(receiver.take(&r).is_err());
        },
        HostLeafScenario::StaleBeforeFire=>{
            // Actual root view mutation hook after real prepare, before arm.
            // Header Drawn invalidation only, known no fire allows exact prior
            // cleanup if actual full Pair+lease remained unaltered.
            let old=f.root.clone();
            assert!(f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||{
                client.owner_header_invalidate(old)
            }).is_err());
            assert_eq!(receiver.counts(),(0,0,None));assert_eq!(a.apply_calls,0);
            assert_eq!(f.stable(&a),stable_a);
        },
        HostLeafScenario::Ignored=>{
            receiver.mode(CaptureMode::Ignore);
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            // Even the exact outward receipt and authenticated cached prior
            // cannot substitute for the consumed actual callback claim.
            let r2=r.clone();let w=a.observe().unwrap();let before=a.retained_prior();
            assert_eq!(f.op(Some(&r),move|t,c,v|c.decline_synthetic(t,v,&r2.0,w,before)),Err(BUSY));
            let term=f.decline(&mut a,&r,receiver.take(&r).unwrap()).unwrap();
            assert_eq!(term.outcome,Outcome::Cancelled);assert_eq!((a.enters,a.apply_calls,a.natural),(0,0,0));
            assert_eq!(f.stable(&a),stable_a);
        },
        HostLeafScenario::PreeffectDenied=>{
            a.allow_apply=false;
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            let term=f.posted(&mut a,&r,receiver.take(&r).unwrap(),ApplyMode::Commit,None,false,false).unwrap();
            assert_eq!(term.outcome,Outcome::Cancelled);assert_eq!((a.source_before,a.enters,a.apply_calls,a.source_post,a.natural),(0,0,0,0,0));
            assert_eq!(f.stable(&a),stable_a);
        },
        HostLeafScenario::DeclineDrift=>{
            receiver.mode(CaptureMode::Ignore);
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            let old=a.source.clone();let w=a.observe().unwrap();
            a.source.rows.swap(0,1);assert_eq!(a.observe().unwrap(),w);
            assert!(matches!(f.decline(&mut a,&r,receiver.take(&r).unwrap()),Err(BUSY)));
            a.source=old;
            assert_eq!(f.state(&r)["debt"]["phase"],"uncertain");
            assert!(f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).is_err());
            assert_eq!((a.enters,a.apply_calls,a.source_before,a.source_post,a.natural),(0,0,0,0,0));
        },
        HostLeafScenario::LostCapture=>{
            receiver.mode(CaptureMode::Lose);
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            assert_eq!(receiver.counts(),(1,0,Some(BUSY)));assert!(receiver.take(&r).is_err());
            assert_eq!(f.state(&r)["debt"]["phase"],"delivered");
            // This actual exact receiver reported failure after possible fire;
            // retain debt sticky, never guess undelivered or re-fire.
            let r2=r.clone();f.op(Some(&r),move|_,c,_|{c.exact_id(&r2.0)?;c.poison();Ok(())}).unwrap();
            assert_eq!(f.state(&r)["debt"]["phase"],"uncertain");
            assert!(f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).is_err());
            assert!(h.owner_header_close_pending());assert_eq!(a.apply_calls,0);
        },
        HostLeafScenario::Independent=>{
            for (owner,action) in [(&mut a,fx::select("same")),(&mut b,fx::select("other"))]{
                let r=f.offer(owner,action,HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
                f.posted(owner,&r,receiver.take(&r).unwrap(),ApplyMode::Commit,None,false,false).unwrap();
            }
            let sibling=f.stable(&b);
            for action in [not_equal("other"),not_equal("extra"),fx::filter("missing"),LeafAction::ClearFilter{column:"child".into()}]{
                let r=f.offer(&a,action,HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
                f.posted(&mut a,&r,receiver.take(&r).unwrap(),ApplyMode::Commit,None,false,false).unwrap();
                assert_eq!(f.stable(&b),sibling);
            }
            assert_eq!(a.source.rows,vec!["same".to_string(),"other".to_string(),"extra".to_string()]);assert!(a.source.meta.selection.target.is_none());
            assert!(b.source.meta.selection.target.is_some());assert_eq!(a.apply_calls,5);assert_eq!(b.apply_calls,1);
            assert_eq!(f.offer(&a,LeafAction::ClearSelection,HeldLeafEventFault::None,||Ok(())).unwrap().is_none(),true);
            let r=f.offer(&b,LeafAction::ClearSelection,HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            f.posted(&mut b,&r,receiver.take(&r).unwrap(),ApplyMode::Commit,None,false,false).unwrap();
            assert!(b.source.meta.selection.target.is_none());
        },
        _=>{
            // Real wrong owner thread, despite exact root scope supplied:
            // no worker closure or Core mutation may run.
            let scope=f.root.clone();
            std::thread::scope(|s|assert_eq!(s.spawn(move||h.leaf_core_test_worker(scope,|_,_,_,_|->Result<(),Code>{panic!("foreign owner worker entered")})).join().unwrap(),Err(BUSY)));
            let r=f.offer(&a,fx::select("same"),HeldLeafEventFault::None,||Ok(())).unwrap().unwrap();
            assert_eq!(f.state(&r)["debt"]["phase"],"delivered");assert_eq!(f.child(&r)["role"],"previous_passive");
            let r2=r.clone();let w=a.observe().unwrap();let prior=a.retained_prior();
            assert_eq!(f.op(Some(&r),move|t,c,v|c.begin_synthetic(t,v,&r2.0,w,1,prior)),Err(BUSY));
            assert_eq!(f.state(&r)["debt"]["phase"],"delivered");
            let mut foreign=r.clone();Arc::make_mut(&mut foreign.0).serial+=1;
            assert!(receiver.take(&foreign).is_err());
            let posted=receiver.take(&r).unwrap();assert!(receiver.take(&r).is_err());
            assert_eq!(receiver.counts(),(1,1,Some(BUSY)));
            let mode=match scenario{HostLeafScenario::Rejected=>ApplyMode::Reject,HostLeafScenario::Unknown=>ApplyMode::UnknownAfterEffect,
                HostLeafScenario::PostFailure=>ApplyMode::FailPostread,_=>ApplyMode::Commit};
            let close=match scenario{HostLeafScenario::CloseBeforeEffect=>Some(CloseAt::BeforeEffect),HostLeafScenario::CloseAfterEffect=>Some(CloseAt::AfterEffect),_=>None};
            let result=f.posted(&mut a,&r,posted,mode,close,scenario==HostLeafScenario::LostBegin,scenario==HostLeafScenario::DriftAfterReturn);
            if matches!(scenario,HostLeafScenario::Unknown|HostLeafScenario::PostFailure|HostLeafScenario::DriftAfterReturn){
                assert!(result.is_err());assert_eq!(a.active,None);assert_eq!(a.natural,1);
                assert_eq!(a.apply_calls,1);assert_eq!(a.effects,1);
                assert_eq!(f.state(&r)["debt"]["phase"],"uncertain");assert!(h.owner_header_close_pending());
            }else{
                let term=result.unwrap();assert_eq!(a.natural,1);
                if matches!(scenario,HostLeafScenario::Rejected|HostLeafScenario::LostBegin|HostLeafScenario::CloseBeforeEffect){
                    assert_eq!(term.outcome,Outcome::Rejected);assert_eq!(a.effects,0);assert_eq!(f.stable(&a),stable_a);
                    assert_eq!(a.apply_calls,usize::from(scenario==HostLeafScenario::Rejected));
                    if scenario==HostLeafScenario::CloseBeforeEffect{
                        assert_eq!((a.enters,a.source_before,a.source_post,a.natural,a.effects),(1,1,1,1,0));
                        assert!(h.owner_header_close_pending(),"actual host family close veto");
                    }
                }else{assert_eq!(term.outcome,Outcome::Committed);assert_eq!(a.apply_calls,1);assert_eq!(a.effects,1);
                    if scenario==HostLeafScenario::CloseAfterEffect{
                        assert_eq!((a.enters,a.source_before,a.source_post,a.natural),(1,1,1,1));
                        assert!(h.owner_header_close_pending(),"actual host family close veto");
                    }
                }
                assert_eq!(f.stable(&b),stable_b);
            }
        }
    }
    // Root remains exclusive, actual v2 family teardown is a later feature.
    assert!(h.owner_header_close_pending());assert_eq!(client.owner_header_detach_allowed(),Err(BUSY));
    assert_eq!(a.active,None);assert_eq!(b.active,None);
}
