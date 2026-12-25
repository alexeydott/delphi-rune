// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal root-switch continuation model on the actual managed-menu actor.
//! Geometry and native-input observations are trusted presenter/host inputs;
//! no code in this module manufactures a pointer or a foreign source callback.
use super::*;
use std::time::{Duration, Instant};

const SWITCH_TIMEOUT: Duration = Duration::from_secs(5);

/// Presenter-side actual native geometry fence. A destination resume needs a
/// fresh contracted Drawn, not the prior open mask or a current layout guess.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct SwitchFence {
    pub(crate) session: u64,
    pub(crate) binding: u32,
    pub(crate) viewport: u64,
    pub(crate) frame: u64,
    pub(crate) popup: u64,
}
impl SwitchFence {
    fn opened(self) -> bool {
        self.session != 0 && self.binding != 0 && self.viewport != 0
            && self.frame != 0 && self.popup != 0
    }
    fn contracted_from(self, old: Self) -> bool {
        self.session == old.session && self.binding == old.binding
            && self.viewport == old.viewport && self.frame > old.frame && self.popup == 0
    }
}

/// Original physically observed release point. The native V2 presenter
/// derives pixel from the exact logical point and actual viewport scale.
/// Retain both so a fresh Drawn cannot re-pick some other part of the root.
#[derive(Clone,Copy,Debug,PartialEq)]
pub(crate) struct SwitchPoint {
    pub(crate) logical:[f32;2],
    pub(crate) pixel:[u32;2],
}
impl SwitchPoint{
    fn inside(self,r:[u32;4])->bool{
        self.logical.iter().all(|v|v.is_finite()&&*v>=0.)&&
        self.pixel[0]>=r[0]&&self.pixel[0]<r[2]&&self.pixel[1]>=r[1]&&self.pixel[1]<r[3]
    }
}

/// Exact destination authored control, not a key/ordinal to resolve later.
/// The caller's actual marked root rect is physical half-open (left/top/right/bottom).
#[derive(Clone)]
pub(crate) struct SwitchTarget {
    row: Arc<RibbonControl>,
    path: PathIdentity,
    ancestors: Vec<Arc<RibbonControl>>,
    rect: [u32; 4],
    base: [u32; 4],
    point: SwitchPoint,
}
impl SwitchTarget {
    pub(crate) fn capture(doc: &ManagedDoc, row: Arc<RibbonControl>, rect: [u32; 4],base:[u32;4],point:SwitchPoint) -> Result<Self,Code> {
        checked(rect[0] < rect[2] && rect[1] < rect[3] && point.inside(rect)
            && base[0]<=rect[0]&&base[1]<=rect[1]&&base[2]>=rect[2]&&base[3]>=rect[3]
            && row.kind == RibbonKind::Menu && !doc.is_transient(&row.id)
            && doc.model.controls.get(&row.id).is_some_and(|r|Arc::ptr_eq(r,&row)), STALE)?;
        let path = doc.path_identity(&[row.id.clone()])?;
        let ancestors:Vec<_> = path.anchor.iter().map(|id|doc.model.controls.get(id).cloned().ok_or(STALE)).collect::<Result<_,_>>()?;
        // Only direct authored Tab -> Group -> Menu. No split primary,
        // collapsed-group proxies, utility, QAT, nested or transient root.
        checked(ancestors.len() == 3 && ancestors[0].kind == RibbonKind::Tab
            && ancestors[1].kind == RibbonKind::Group && Arc::ptr_eq(&ancestors[2],&row)
            && doc.model.active_tab.as_ref()==Some(&ancestors[0].id),STALE)?;
        Ok(Self{row,path,ancestors,rect,base,point})
    }
    fn exact(&self, doc:&ManagedDoc) -> bool {
        Self::capture(doc,self.row.clone(),self.rect,self.base,self.point).is_ok_and(|fresh| self.same(&fresh))
    }
    fn same(&self, fresh:&Self)->bool {
        self.rect==fresh.rect && self.base==fresh.base && self.point==fresh.point && self.path==fresh.path && Arc::ptr_eq(&self.row,&fresh.row)
            && self.ancestors.len()==fresh.ancestors.len()
            && self.ancestors.iter().zip(&fresh.ancestors).all(|(a,b)|Arc::ptr_eq(a,b))
    }
}

/// Bounded original gesture. A successfully closed old source obligation does
/// not itself grant a new pointer; resume is a different internal one-shot gate.
#[derive(Clone)]
pub(crate) struct RootSwitchView {
    pub(crate) serial:u64,
    pub(crate) row:Arc<RibbonControl>,
    pub(crate) rect:[u32;4],
    pub(crate) base:[u32;4],
    pub(crate) point:SwitchPoint,
    pub(crate) revision:u64,
    pub(crate) ready_after_frame:Option<u64>,
    pub(crate) native:SwitchFence,
}
/// Actual current renderer proposal on a raw common applied-base ACK.
pub(crate) enum SwitchAppliedPlan {
    Resume{owner:Owner,serial:u64,row:Arc<RibbonControl>,rect:[u32;4],base:[u32;4],
        point:SwitchPoint,frame:u64,native:SwitchFence},
    Cancel{owner:Owner,serial:u64,frame:u64,native:SwitchFence},
}
pub(super) struct SwitchExecution {
    delivery: Delivery,
    begun: bool,
    patch_spent: bool,
}
pub(super) struct RootSwitch {
    old: Proof,
    input: Trigger,
    native: SwitchFence,
    target: SwitchTarget,
    revision: u64,
    arrived: Instant,
    ready_after_frame: Option<u64>,
}
impl RootSwitch {
    fn expired(&self, now:Instant)->bool {now.saturating_duration_since(self.arrived)>=SWITCH_TIMEOUT}
}

impl Actor {
    /// A switched gesture's old exact source settlement is independent from
    /// the inert destination lifetime. New root activation must not move
    /// ahead of these actual durable terminal dispositions, even if the
    /// original continuation is already canceled/expired.
    pub(crate) fn root_switch_settlement_pending(&self)->bool { !self.root_switch_debt.is_empty() }
    pub(crate) fn root_switch_debt_matches(&self,e:&Lifecycle)->bool{self.root_switch_debt.front()==Some(e)}
    pub(crate) fn root_switch_view(&self)->Option<RootSwitchView>{
        self.root_switch.as_ref().map(|s|RootSwitchView{serial:s.input.serial,row:s.target.row.clone(),rect:s.target.rect,base:s.target.base,point:s.target.point,
            revision:s.revision,ready_after_frame:s.ready_after_frame,native:s.native})
    }
    pub(crate) fn root_switch_state(&self)->(Option<(u64,u64,Option<u64>)>,usize){
        (self.root_switch.as_ref().map(|s|(s.input.serial,s.revision,s.ready_after_frame)),self.root_switch_debt.len())
    }
    /// A temporarily actor-owned static destination must not be reachable by
    /// direct legacy routes while reserved or while its real branch is open.
    /// Production worker legacy gate must also consult this method.
    pub(crate) fn root_switch_legacy_blocked(&self,id:&str)->bool {
        let root=self.root_switch.as_ref().map(|s|s.target.row.id.as_str()).or_else(||
            self.current().filter(|b|self.switched_gesture==Some(b.gesture))
                .and_then(|b|b.path.first().map(String::as_str)));
        let settling=self.root_switch_settlement_pending();
        if root.is_none()&&!settling{return false}
        let mut at=Some(id);
        for _ in 0..32 {
            let Some(id)=at else{return false};
            if root==Some(id){return true}
            let Some(c)=self.doc.model.controls.get(id)else{return false};
            // No competing ordinary menu root/descendant action through the
            // legacy gate while old replacement CloseUp is unsettled, even if
            // the inert original target has already retired. Direct unrelated
            // Group commands remain outside this narrow barrier.
            if settling&&c.kind==RibbonKind::Menu{return true}
            at=c.parent.as_deref();
        }
        true // malformed excessive parent chain never grants direct activation
    }
    /// Must receive only a complete physical same-root Down/Up with old branch
    /// actual applied proof. Host validates each old provider's real presented,
    /// checked lineage, native compatible frame and source incarnation, then
    /// supplies the exact reverse list of all old owed provider Requests.
    /// The actor independently compares against its actual bounded ledger.
    pub(crate) fn reserve_root_switch(&mut self, old:&Proof, input:Trigger,
        native:SwitchFence,target:SwitchTarget,attested:&[Request],arrived:Instant,now:Instant)->Result<(),Code>{
        self.input(&old.branch.owner,input)?; // spend original trusted Up even on stale target
        checked(self.root_switch.is_none() && !self.root_switch_settlement_pending() && self.live(&old.branch)
            && self.proof.as_ref()==Some(old) && old.activation==input.activation
            && old.viewport==input.viewport && old.frame==input.frame
            && self.turn.is_none() && self.offer.is_none() && !self.fx.has_pending()
            && native.opened() && target.exact(&self.doc)
            && old.branch.path.first()!=Some(&target.row.id)
            && now.saturating_duration_since(arrived)<SWITCH_TIMEOUT, STALE)?;
        let mut l=self.ledger.clone();
        let effects=l.dismiss(&old.branch.owner,old.branch.gesture,CloseReason::Replaced);
        checked(effects.len()==attested.len() && effects.iter().zip(attested).all(|(e,r)|
            matches!(e,Lifecycle::Closed{request,was_opened:true,reason:CloseReason::Replaced} if request==r)), STALE)?;
        self.install(l,effects.clone(),None)?;
        let ready=effects.is_empty().then_some(self.last_frame);
        self.root_switch_debt=effects.into();
        self.root_switch=Some(RootSwitch{old:old.clone(), input,native,target,
            revision:self.doc.model.revision,arrived,ready_after_frame:ready});
        Ok(())
    }
    /// Real subsequent meaningful native input. Never retire on passive motion
    /// or the matching original Up; a caller uses the same globally spent tag.
    pub(crate) fn root_switch_boundary(&mut self,owner:&Owner,activation:u64,viewport:u64,serial:u64)->bool{
        let retire=self.root_switch.as_ref().is_some_and(|s|&s.old.branch.owner==owner
            && s.input.activation==activation&&s.input.viewport==viewport&&serial>s.input.serial);
        if retire{self.root_switch=None;}
        retire
    }
    /// Host separately revokes source authority (provider uncertainty/retire,
    /// failed exact native application, receiver loss). Matching original old
    /// branch only; never drop the actor's durable cleanup effects.
    pub(crate) fn revoke_root_switch(&mut self,old:&Branch)->bool {
        if self.root_switch.as_ref().is_some_and(|s|s.old.branch==*old){
            self.root_switch=None;return true
        }
        false
    }
    pub(crate) fn revoke_root_switch_request(&mut self,request:&Request)->bool {
        let matches=self.root_switch_debt.iter().any(|e|matches!(e,Lifecycle::Closed{request:r,..}if r==request));
        if matches&&self.root_switch.is_some(){self.root_switch=None;return true}
        false
    }
    pub(crate) fn reject_root_switch_input(&mut self,owner:&Owner,input:Trigger){let _=self.input(owner,input);}
    pub(crate) fn cancel_root_switch_serial(&mut self,serial:u64)->bool{
        if self.root_switch.as_ref().is_some_and(|s|s.input.serial==serial){self.root_switch=None;return true}false
    }
    pub(crate) fn root_switch_bad_source_patch(&mut self,d:&Delivery)->Result<(),Code>{
        checked(self.turn.as_ref().is_some_and(|t|t.delivery==*d)&&self.root_switch_debt.front()==Some(&d.effect),STALE)?;
        self.root_switch=None;
        let code=if let Some(e)=self.root_switch_execution.as_mut().filter(|e|e.delivery==*d){
            let code=if e.patch_spent{STALE}else{INVALID_SCHEMA};
            e.patch_spent=true;code
        }else{
            // The first exact malformed/out-of-order attempt spends protocol
            // authority too; a later valid Begin cannot revive a destination.
            self.root_switch_execution=Some(SwitchExecution{delivery:d.clone(),begun:false,patch_spent:true});
            INVALID_SCHEMA
        };
        Err(code)
    }
    pub(crate) fn root_switch_expire(&mut self,now:Instant)->bool {
        if self.root_switch.as_ref().is_some_and(|s|s.expired(now)){
            self.root_switch=None;return true
        }
        false
    }
    /// Matching declined cleanup cannot grant a new open. Old durable Closed
    /// is deliberately unaffected by retirement/expiry of this continuation.
    pub(super) fn root_switch_claim(&mut self,e:&Lifecycle,accepted:bool){
        if !accepted&&self.root_switch_debt.front()==Some(e){
            self.root_switch=None;
            self.root_switch_debt.pop_front(); // explicitly declined terminal; no callback
            self.root_switch_execution=None;
        }
    }
    /// Distinguish an outstanding claimed offer from actual trusted wrapper
    /// source execution. Future linked host/typed adapter must prove this
    /// exact one-shot source turn immediately before the existing callback;
    /// otherwise mutation during mere claim is an external invalidation.
    pub(crate) fn begin_root_switch_source_execution(&mut self,d:&Delivery)->Result<(),Code>{
        checked(self.turn.as_ref().is_some_and(|t|t.delivery==*d)
            && self.root_switch_debt.front()==Some(&d.effect),STALE)?;
        if self.root_switch_execution.is_some(){
            self.root_switch=None;
            if let Some(e)=self.root_switch_execution.as_mut(){e.patch_spent=true;}
            return Err(STALE)
        }
        self.root_switch_execution=Some(SwitchExecution{delivery:d.clone(),begun:true,patch_spent:false});Ok(())
    }
    /// Exactly one bounded explicit source publication during this exact old
    /// executing Closed transaction. An ordinary Patch (including reentered
    /// code during the callback) is never granted source-lineage authority.
    /// The current acknowledged source patch may still be published if the
    /// inert destination was canceled; never infer new destination eligibility.
    pub(crate) fn root_switch_source_patch(&mut self,d:&Delivery,wire:&str)->Result<(),Code>{
        checked(self.turn.as_ref().is_some_and(|t|t.delivery==*d)
            && self.root_switch_debt.front()==Some(&d.effect),STALE)?;
        if !self.root_switch_execution.as_ref().is_some_and(|e|e.delivery==*d&&e.begun){
            let _=self.root_switch_bad_source_patch(d);return Err(STALE)
        }
        let e=self.root_switch_execution.as_mut().unwrap();
        if e.patch_spent{self.root_switch=None;return Err(STALE)}
        e.patch_spent=true;
        let result=(||{
            // The explicit source callback is not permission to rebase a
            // captured stale owner delta. Require exact current model CAS.
            let value:serde_json::Value=serde_json::from_str(wire).map_err(|_|INVALID_SCHEMA)?;
            let obj=value.as_object().ok_or(INVALID_SCHEMA)?;
            checked(obj.get("generation").and_then(|v|v.as_u64())==Some(self.doc.model.generation)&&
                obj.get("revision").and_then(|v|v.as_u64())==Some(self.doc.model.revision),STALE)?;
            let next=self.doc.patch(wire)?;
            self.doc.preserve_checked(&next)?;
            self.publish_checked_source_inner(next,true)
        })();
        if result.is_err(){self.root_switch=None;}
        result
    }
    pub(super) fn root_switch_finish_closed(&mut self,d:&Delivery,success:bool){
        if self.root_switch_debt.front()!=Some(&d.effect){return}
        let executed=self.root_switch_execution.as_ref().is_some_and(|e|e.delivery==*d&&e.begun);
        self.root_switch_debt.pop_front();
        self.root_switch_execution=None;
        // The exact terminal debt is settled by Finish even on failure. A
        // success bit alone, without the explicit source execution attestation,
        // is never evidence to open the next root.
        if !success||!executed{self.root_switch=None;return}
        if self.root_switch_debt.is_empty(){
            if let Some(s)=self.root_switch.as_mut(){s.ready_after_frame=Some(self.last_frame);}
        }
    }
    /// Track every actual published mutation while old exact claimed source
    /// Closed runs. Ordinary unrelated external mutation retires. Inside that
    /// particular callback, permit unrelated revision advance only if every
    /// pinned destination/ancestor Arc and eligibility remain unchanged; each
    /// publication is checked, so replacement then restoration cannot revive.
    pub(super) fn root_switch_publication(&mut self,next:&ManagedDoc,source_lineage:bool){
        let Some(s)=self.root_switch.as_mut()else{return};
        if next.model.revision==s.revision&&Arc::ptr_eq(&self.doc.model,&next.model)
            && next.declarations==self.doc.declarations&&next.profiles==self.doc.profiles
            && next.transient==self.doc.transient&&next.source_revisions==self.doc.source_revisions
            && s.target.exact(next){return}
        let authorized=source_lineage&&self.turn.as_ref().is_some_and(|t|
            self.root_switch_execution.as_ref().is_some_and(|e|e.delivery==t.delivery&&e.begun&&e.patch_spent)
            && self.root_switch_debt.front()==Some(&t.delivery.effect));
        if authorized&&next.model.revision>s.revision&&next.model.generation==s.old.branch.owner.generation
            && next.declarations==self.doc.declarations&&next.profiles==self.doc.profiles
            && next.transient==self.doc.transient&&next.source_revisions==self.doc.source_revisions
            && s.target.exact(next){s.revision=next.model.revision;}
        else{self.root_switch=None;}
    }
    /// New actual actor root proof AFTER every exact prior successful Closed
    /// Finish, and independent actual contracted native Drawn. Only this
    /// internal permit starts the root; original Up serial is not spent twice.
    pub(crate) fn resume_root_switch(&mut self,serial:u64,actual:&SwitchTarget,frame:u64,
        native:SwitchFence,now:Instant)->Result<Branch,Code>{
        self.root_switch_expire(now);
        let s=self.root_switch.as_ref().filter(|s|s.input.serial==serial).ok_or(STALE)?;
        // Early polling never grants or consumes a still-unsettled continuation.
        let floor=s.ready_after_frame.ok_or(STALE)?;
        let s=self.root_switch.take().unwrap(); // exact ready attempt is one-use, including rejection
        checked(self.owner().is_ok_and(|o|o==&s.old.branch.owner)&&self.current().is_none()
            && self.lease.as_ref().is_some_and(|l|l.viewport==s.input.viewport)
            && self.activation==s.input.activation&&self.last_trigger==s.input.serial
            && self.doc.model.revision==s.revision&&self.anchor_frame==Some((frame,s.revision))
            && frame>floor&&self.turn.is_none()&&self.offer.is_none()&&!self.fx.has_pending()
            && !self.root_switch_settlement_pending()&&s.target.exact(&self.doc)&&s.target.same(actual)
            && native.contracted_from(s.native),STALE)?;
        let identity=s.target.path.clone();
        let id=s.target.row.id.clone();
        let mut l=self.ledger.clone();
        let (b,e)=l.begin(s.old.branch.owner,Placement::Control,id.clone(),
            self.doc.provider(&id).is_some(),self.doc.model.revision).map_err(code)?;
        self.install(l,e.clone(),Some(Self::active_from(b.clone(),identity,&e)))?;
        self.switched_gesture=Some(b.gesture);
        Ok(b)
    }
}