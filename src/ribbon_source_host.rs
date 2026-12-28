// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Shared authoritative worker lane for opt-in Ribbon source-owned commands.
//! All mutation is in the host FIFO. Neither callback delivery nor terminal
//! presentation proves source business acceptance. No worker locks cross ABI.
use super::*;
use crate::{OUT_OF_RANGE,STALE,BUSY,WRONG_THREAD};
use serde::Serialize;
use std::{collections::HashMap,thread::ThreadId,time::{Duration,Instant}};
const MAX_EXPOSURES:usize=32768; // <= 4096 authored mounts + bounded actual anchors
pub(crate) const MAX_SOURCE_EXPOSURE_BYTES:usize=8*1024*1024; // aggregate UTF-8 metadata, before map/key cloning
const TTL:Duration=Duration::from_secs(5);
#[repr(u32)]
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum RibbonSourceKind{Date=1,SearchSubmit=2,MultiSelectClose=3,MultiSelectToggle=4,EditorDraft=5}
impl RibbonSourceKind{
    pub(crate) fn from_wire(n:u32)->Option<Self>{Some(match n{1=>Self::Date,2=>Self::SearchSubmit,3=>Self::MultiSelectClose,4=>Self::MultiSelectToggle,5=>Self::EditorDraft,_=>return None})}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct RibbonSourceReceipt{pub receiver:u64,pub serial:u64,pub kind:RibbonSourceKind}
impl RibbonSourceReceipt{pub(crate) fn is_date(&self)->bool{self.kind==RibbonSourceKind::Date}}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceNative{
    pub receiver:u64,pub session:u64,pub binding:u64,pub viewport:u64,
    pub activation:u64,pub arrival:u64,
}
impl RibbonSourceNative{
    fn valid(self)->bool{[self.receiver,self.session,self.binding,self.viewport,self.activation].iter().all(|&x|x!=0)}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum RibbonSourcePanelRole{Menu,Dialog}
/// Exact native mask geometry from one actual Drawn. Closed is explicit
/// (popup zero, no parts); None means unavailable/invalid, never 'closed'.
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourcePanel{
    pub key:String,pub marker:String,pub role:RibbonSourcePanelRole,pub rect:[u32;4],
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceGeometry{
    pub fence:NativeMenuFence,pub pixels:[u32;2],pub scale_bits:u32,pub parts:Vec<RibbonSourcePanel>,
}
/// The common owner-thread attestation of the actual installed physical
/// native mask. A zero popup is the contracted strip, NOT a logical close.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceApplied{
    pub fence:NativeMenuFence,pub strip:[u32;4],
}
impl RibbonSourceApplied{
    pub(super) fn same_mask(&self,other:&Self)->bool{
        self.fence.session==other.fence.session&&self.fence.binding==other.fence.binding&&
        self.fence.viewport==other.fence.viewport&&self.fence.popup==other.fence.popup&&self.strip==other.strip
    }
}
/// Internal result separates actual common ACK mutation from stale alien
/// failure. Native owner local caches may only follow this authoritative result.
pub(crate) struct RibbonSourceAppliedOutcome{
    pub(crate) result:Result<(),Code>,pub(crate) current:Option<RibbonSourceApplied>,
    pub(crate) root_changed:bool,
}
impl RibbonSourceGeometry{
    fn same_root(&self,other:&Self)->bool{
        self.fence.session==other.fence.session&&self.fence.binding==other.fence.binding&&
        self.fence.viewport==other.fence.viewport&&self.fence.popup==other.fence.popup&&
        self.pixels==other.pixels&&self.scale_bits==other.scale_bits
    }
    fn compatible(&self,other:&Self)->bool{self.same_root(other)&&self.parts==other.parts}
    fn valid(&self,native:RibbonSourceNative)->bool{
        let scale=f32::from_bits(self.scale_bits);
        self.fence.session==native.session&&u64::from(self.fence.binding)==native.binding&&
        self.fence.viewport==native.viewport&&self.fence.frame!=0&&self.pixels.iter().all(|&v|v!=0)&&
        scale.is_finite()&&scale>0.&&self.parts.len()<=33&&
        ((self.fence.popup==0&&self.parts.is_empty())||(self.fence.popup!=0&&!self.parts.is_empty()))&&
        self.parts.iter().enumerate().all(|(i,p)|!p.key.is_empty()&&p.key.len()<=4096&&!p.marker.is_empty()&&p.marker.len()<=8192&&
            p.rect[0]<p.rect[2]&&p.rect[1]<p.rect[3]&&p.rect[2]<=self.pixels[0]&&p.rect[3]<=self.pixels[1]&&
            self.parts[..i].iter().all(|q|q.key!=p.key&&q.marker!=p.marker))
    }
    fn physical(&self,rect:[u32;4])->Option<[u32;4]>{
        let [x,y,w,h]=rect.map(|b|f64::from(f32::from_bits(b)));
        let scale=f64::from(f32::from_bits(self.scale_bits));
        if ![x,y,w,h,scale].iter().all(|v|v.is_finite())||w<=0.||h<=0.||scale<=0.{return None;}
        let cx=|v:f64|v.clamp(0.,f64::from(self.pixels[0])) as u32;
        let cy=|v:f64|v.clamp(0.,f64::from(self.pixels[1])) as u32;
        let r=[cx((x*scale).floor()),cy((y*scale).floor()),cx(((x+w)*scale).ceil()),cy(((y+h)*scale).ceil())];
        (r[0]<r[2]&&r[1]<r[3]).then_some(r)
    }
    fn mask_valid(&self,applied:RibbonSourceApplied)->bool{
        let [l,t,r,b]=applied.strip;
        applied.fence.session==self.fence.session&&applied.fence.binding==self.fence.binding&&
            applied.fence.viewport==self.fence.viewport&&applied.fence.popup==self.fence.popup&&
            l<r&&t<b&&r<=self.pixels[0]&&b<=self.pixels[1]&&r<=i32::MAX as u32&&b<=i32::MAX as u32
    }
    fn contains_strip_anchor(&self,applied:RibbonSourceApplied,anchor:&RibbonSourceExposure)->bool{
        if !self.mask_valid(applied){return false;}
        self.physical(anchor.rect).is_some_and(|[x,y,r,b]|{
            let [l,t,rr,bb]=applied.strip;
            x>=l&&y>=t&&r<=rr&&b<=bb
        })
    }
    fn contains_panel(&self,e:&RibbonSourceExposure)->bool{
        self.fence.popup==e.popup_root&&e.action==RibbonSourceAnchor::Portal&&
        self.parts.iter().any(|p|p.key==e.anchor&&p.marker==e.detail&&Some(p.role)==e.panel_role&&
            self.physical(e.rect)==Some(p.rect))
    }
    fn contains_anchor(&self,panel:&RibbonSourceExposure,anchor:&RibbonSourceExposure)->bool{
        if !self.contains_panel(panel)||!panel.contains_owned(anchor)||panel.portal!=anchor.portal||
            panel.popup_root!=anchor.popup_root{return false;}
        let [x,y,w,h]=anchor.rect.map(|b|f64::from(f32::from_bits(b)));
        let [px,py,pw,ph]=panel.rect.map(|b|f64::from(f32::from_bits(b)));
        // Both logical actual visible rect and exactly rounded physical rect
        // must be wholly within the corresponding marked panel. A different
        // visible key/portal cannot borrow its native mask authority.
        if x<px||y<py||x+w>px+pw||y+h>py+ph{return false;}
        let Some(a)=self.physical(anchor.rect)else{return false;};
        self.parts.iter().any(|p|p.key==panel.anchor&&p.marker==panel.detail&&Some(p.role)==panel.panel_role&&
            a[0]>=p.rect[0]&&a[1]>=p.rect[1]&&a[2]<=p.rect[2]&&a[3]<=p.rect[3])
    }
    fn after_owned_close(&self,next:&Self,portal:&RibbonSourceExposure)->bool{
        if !self.contains_panel(portal)||self.fence.session!=next.fence.session||
            self.fence.binding!=next.fence.binding||self.fence.viewport!=next.fence.viewport||
            self.pixels!=next.pixels||self.scale_bits!=next.scale_bits{return false;}
        let remaining:Vec<_>=self.parts.iter().filter(|p|p.key!=portal.anchor).cloned().collect();
        if remaining.is_empty(){next.fence.popup==0&&next.parts.is_empty()}
        else{self.fence.popup==next.fence.popup&&remaining==next.parts}
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum RibbonSourceAnchor{Base,Portal,DateEnter,DateDay,DateToday,SearchEnter,SearchGlyph,MultiToggle,MultiClose,EditorText}
impl RibbonSourceAnchor{
    fn kind(self)->Option<RibbonSourceKind>{Some(match self{
        Self::Base|Self::Portal=>return None,Self::DateEnter|Self::DateDay|Self::DateToday=>RibbonSourceKind::Date,
        Self::SearchEnter|Self::SearchGlyph=>RibbonSourceKind::SearchSubmit,
        Self::MultiToggle=>RibbonSourceKind::MultiSelectToggle,Self::MultiClose=>RibbonSourceKind::MultiSelectClose,
        Self::EditorText=>RibbonSourceKind::EditorDraft,
    })}
    fn terminal_portal(self)->bool{matches!(self,Self::DateDay|Self::DateToday|Self::MultiClose)}
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceExposure{
    pub target:String,pub id:String,pub generation:u64,pub revision:u64,
    pub occurrence:u64,pub frame:u64,pub portal:u64,pub interactive:bool,
    pub anchor:String,pub path:String,pub action:RibbonSourceAnchor,pub detail:String,pub rect:[u32;4],
    pub popup_root:u64,pub panel_role:Option<RibbonSourcePanelRole>,
}
impl RibbonSourceExposure{
    fn same_base(&self,other:&Self)->bool{
        self.target==other.target&&self.id==other.id&&self.generation==other.generation&&self.revision==other.revision&&self.occurrence==other.occurrence
    }
    // Exact anchor geometry/action/portal; frame can advance only after every
    // intervening actual Drawn retains this compatible target.
    pub(crate) fn same_anchor(&self,other:&Self)->bool{
        self.same_base(other)&&self.portal==other.portal&&self.anchor==other.anchor&&self.action==other.action&&
        self.path==other.path&&self.detail==other.detail&&self.rect==other.rect&&self.popup_root==other.popup_root&&self.panel_role==other.panel_role
    }
    fn metadata_bytes(&self)->Option<usize>{
        [self.target.len(),self.id.len(),self.anchor.len(),self.path.len(),self.detail.len()]
            .into_iter().try_fold(0usize,usize::checked_add)
    }
    fn contains_owned(&self,anchor:&Self)->bool{
        if !self.same_base(anchor)||!anchor.path.strip_prefix(&self.path).is_some_and(|tail|tail.starts_with('/')&&tail.len()>1){return false;}
        let [x,y,w,h]=anchor.rect.map(|b|f64::from(f32::from_bits(b)));
        let [px,py,pw,ph]=self.rect.map(|b|f64::from(f32::from_bits(b)));
        [x,y,w,h,px,py,pw,ph].iter().all(|v|v.is_finite())&&
            x>=px&&y>=py&&x+w<=px+pw&&y+h<=py+ph
    }
    fn valid(&self)->bool{
        let rect=self.rect.map(f32::from_bits);
        !self.target.is_empty()&&self.target.len()<=256&&!self.id.is_empty()&&self.id.len()<=256&&
        self.generation!=0&&self.revision!=0&&self.occurrence!=0&&self.frame!=0&&
        !self.anchor.is_empty()&&self.anchor.len()<=4096&&!self.path.is_empty()&&self.path.len()<=8192&&
        self.detail.len()<=(if self.action==RibbonSourceAnchor::Portal{8192}else{256})&&
        rect.iter().all(|v|v.is_finite())&&rect[2]>0.&&rect[3]>0.&&
        match self.action{
            RibbonSourceAnchor::Base=>!self.interactive&&self.portal==0&&self.detail.is_empty()&&self.popup_root==0&&self.panel_role.is_none(),
            RibbonSourceAnchor::Portal=>!self.interactive&&self.portal!=0&&self.popup_root!=0&&!self.detail.is_empty()&&self.panel_role.is_some(),
            RibbonSourceAnchor::DateDay|RibbonSourceAnchor::DateToday=>self.portal!=0&&self.popup_root!=0&&self.panel_role.is_none(),
            _=>(self.portal==0)==(self.popup_root==0)&&self.panel_role.is_none(),
        }
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum SourceContinuationMode{PendingMasked,TerminalPortalClosed}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceContinuation{
    pub receipt:RibbonSourceReceipt,pub mode:SourceContinuationMode,pub original_portal:u64,
}
/// Internal only, created by actual V2 input capture from the presented hit or
/// focused field and consumed at native gesture callback. Not a public claim.
#[derive(Clone,Debug)]
pub(crate) struct RibbonSourceInputProof{
    pub native:RibbonSourceNative,pub exposure:RibbonSourceExposure,pub input_tag:u64,pub kind:RibbonSourceKind,
    pub applied:Option<RibbonSourceApplied>,
    pub base:RibbonSourceExposure,pub panel:Option<RibbonSourceExposure>,
}
#[derive(Clone,Debug)]
struct Scope{
    stamp:ViewStamp,native:RibbonSourceNative,exposure:RibbonSourceExposure,base:RibbonSourceExposure,portal:Option<RibbonSourceExposure>,thread:ThreadId,
    geometry:Option<RibbonSourceGeometry>,applied:Option<RibbonSourceApplied>,applied_latest:u64,exposures:Arc<ExposureMap>,
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Phase{Offered,Reserved,Posted,Executing}
#[derive(Clone,Debug)]
struct Active{receipt:RibbonSourceReceipt,scope:Scope,deadline:Instant,phase:Phase,portal_closed:bool,editor_reply_attempted:bool}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum SourceTerminalReason{Unclaimed,Declined,Expired,Retired,DispatchError,Finished}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct RibbonSourceTerminal{
    pub receipt:RibbonSourceReceipt,pub occurrence:u64,pub reason:SourceTerminalReason,
}
type ExposureMap=HashMap<(String,String,u64,u64,String),RibbonSourceExposure>;
#[derive(Default)]
pub(super) struct RibbonSourceBook{
    receiver:Option<u64>,
    native:Option<RibbonSourceNative>,native_floor:Option<RibbonSourceNative>,
    last_tag:u64,last_consumed_tag:u64,
    exposures:Arc<ExposureMap>,
    geometry:Option<RibbonSourceGeometry>,applied_floor:u64,applied_latest:u64,revoked_frame:u64,applied:Option<RibbonSourceApplied>,
    continuation:Option<RibbonSourceContinuation>,
    frame:u64,
    active:Option<Active>,delivering:Option<RibbonSourceReceipt>,
    terminal:Option<RibbonSourceTerminal>,
}
static SOURCE_SERIALS:AtomicU64=AtomicU64::new(0);
fn serial()->Result<u64,Code>{reserve_generation(&SOURCE_SERIALS)}
fn exp_key(e:&RibbonSourceExposure)->(String,String,u64,u64,String){(e.target.clone(),e.id.clone(),e.occurrence,e.portal,e.anchor.clone())}
fn compatible_exposures(old:&ExposureMap,next:&ExposureMap)->bool{
    old.len()==next.len()&&old.iter().all(|(key,p)|next.get(key).is_some_and(|v|p.same_anchor(v)&&p.interactive==v.interactive))
}
fn own_continuation_exposures(scope:&Scope,next:&ExposureMap,closed:bool)->bool{
    let mut count=0;
    for(key,old)in scope.exposures.iter(){
        if closed&&old.same_base(&scope.exposure)&&old.portal==scope.exposure.portal{continue;}
        let Some(now)=next.get(key)else{return false;};
        count+=1;
        if !old.same_anchor(now)||!(old.interactive==now.interactive||
            old.same_base(&scope.exposure)&&old.interactive&&!now.interactive){return false;}
    }
    next.len()==count
}
impl RibbonSourceBook{
    fn retire(&mut self,reason:SourceTerminalReason)->bool{
        let Some(a)=self.active.as_ref()else{return false};
        if a.phase==Phase::Executing{return false}
        let a=self.active.take().unwrap();
        debug_assert!(self.terminal.is_none());
        self.terminal=Some(RibbonSourceTerminal{receipt:a.receipt,occurrence:a.scope.exposure.occurrence,reason});
        true
    }
    pub(super) fn terminal(&self)->Option<RibbonSourceTerminal>{self.terminal.clone()}
    pub(super) fn pending(&self)->bool{self.active.is_some()||self.delivering.is_some()||self.terminal.is_some()}
    pub(super) fn attach(&mut self,receiver:u64)->Result<(),Code>{
        if receiver==0||self.receiver.is_some(){return Err(BUSY)}
        self.receiver=Some(receiver);self.native=None;self.native_floor=None;self.geometry=None;self.applied=None;self.applied_floor=0;self.applied_latest=0;self.revoked_frame=0;self.frame=0;
        // Process-global actual input tags never roll back after detach/rebind.
        Ok(())
    }
    fn native(&mut self,next:Option<RibbonSourceNative>,last_tag:u64,owner:u64,expected:Option<RibbonSourceNative>)->Result<bool,Code>{
        if self.receiver!=Some(owner)||self.native!=expected||last_tag<self.last_tag{return Err(STALE)}
        if let Some(n)=next{
            if !n.valid()||n.receiver!=owner||n.arrival>last_tag{return Err(BAD_ARGUMENT)}
            if let Some(prior)=self.native_floor{
                let same_geometry=n.binding==prior.binding&&n.viewport==prior.viewport&&n.activation==prior.activation;
                if prior.receiver!=n.receiver||prior.session!=n.session||n.binding<prior.binding||
                    n.arrival<prior.arrival&&(n.arrival!=0||same_geometry)||
                    n.binding==prior.binding&&(n.viewport<prior.viewport||n.activation<prior.activation){return Err(STALE)}
                if n.arrival!=0&&n.arrival!=prior.arrival&&n.arrival<=self.last_tag{return Err(STALE)}
                // Reactivation after actual focus/hide retirement must create a
                // newer native incarnation; a stale same numeric snapshot cannot revive.
                if self.native.is_none()&&n.binding==prior.binding&&n.viewport==prior.viewport&&n.activation==prior.activation{return Err(STALE)}
            }
            if self.native_floor.is_none()&&n.arrival!=0&&n.arrival<=self.last_tag{return Err(STALE)}
            self.native_floor=Some(n);
        }
        let structural=self.native.map(|n|(n.receiver,n.session,n.binding,n.viewport,n.activation))
            !=next.map(|n|(n.receiver,n.session,n.binding,n.viewport,n.activation));
        let changed=self.native!=next;
        // Same scope passive pose or matching Up changes last_tag only; no
        // cancellation. Every meaningful discrete edge changes arrival.
        let retired=if changed{self.retire(SourceTerminalReason::Retired)}else{false};
        self.native=next;self.last_tag=last_tag;
        if structural{self.exposures=Arc::default();self.geometry=None;self.applied=None;self.applied_floor=0;self.applied_latest=0;self.revoked_frame=0;self.continuation=None;self.frame=0;}
        Ok(retired)
    }
    fn retire_native_exact(&mut self,owner:u64,expected:RibbonSourceNative,last_tag:u64)->Result<bool,Code>{
        if self.receiver!=Some(owner)||expected.receiver!=owner{return Err(STALE);}
        match self.native{
            None=>Ok(false), // already no native authority; never create one
            Some(current) if current==expected=>self.native(None,last_tag.max(self.last_tag),owner,Some(expected)),
            _=>Err(STALE), // alien/newer scope remains untouched
        }
    }
    fn presented(&mut self,native:RibbonSourceNative,frame:u64,exposures:Vec<RibbonSourceExposure>,geometry:Option<RibbonSourceGeometry>,continuation:Option<RibbonSourceContinuation>)->Result<bool,Code>{
        if self.native!=Some(native)||frame==0||frame<=self.frame{return Err(STALE)}
        if exposures.len()>MAX_EXPOSURES||exposures.iter().try_fold(0usize,|n,e|n.checked_add(e.metadata_bytes()?))
            .is_none_or(|n|n>MAX_SOURCE_EXPOSURE_BYTES){return Err(OUT_OF_RANGE)}
        if geometry.as_ref().is_some_and(|g|!g.valid(native)){return Err(BAD_ARGUMENT);}
        let mut next=HashMap::with_capacity(exposures.len());
        for e in exposures{
            if !e.valid()||e.frame!=frame||next.insert(exp_key(&e),e).is_some(){return Err(BAD_ARGUMENT)}
        }
        let mut bases=HashMap::new();
        for e in next.values().filter(|e|e.action==RibbonSourceAnchor::Base){
            if bases.insert((&e.target,&e.id,e.occurrence),e).is_some(){return Err(BAD_ARGUMENT);}
        }
        let mut panels=HashMap::new();
        for e in next.values().filter(|e|e.action==RibbonSourceAnchor::Portal){
            if !geometry.as_ref().is_some_and(|g|g.contains_panel(e))||panels.insert((&e.target,&e.id,e.occurrence,e.portal),e).is_some(){return Err(BAD_ARGUMENT);}
        }
        for e in next.values().filter(|e|e.portal!=0&&e.action!=RibbonSourceAnchor::Portal){
            let Some(panel)=panels.get(&(&e.target,&e.id,e.occurrence,e.portal))else{return Err(BAD_ARGUMENT)};
            if !geometry.as_ref().is_some_and(|g|g.contains_anchor(panel,e)){return Err(BAD_ARGUMENT);}
            // Inline fields mounted inside an enclosing menu belong to BOTH
            // their exact marked base and the actual parent panel. A sibling
            // field in that menu cannot borrow this occurrence's authority.
            if matches!(e.action,RibbonSourceAnchor::DateEnter|RibbonSourceAnchor::SearchEnter|RibbonSourceAnchor::SearchGlyph)&&
                !bases.get(&(&e.target,&e.id,e.occurrence)).is_some_and(|base|base.contains_owned(e)){
                    return Err(BAD_ARGUMENT);
                }
            if matches!(e.action,RibbonSourceAnchor::DateDay|RibbonSourceAnchor::DateToday)&&
                panel.panel_role!=Some(RibbonSourcePanelRole::Dialog){return Err(BAD_ARGUMENT);}
        }
        for e in next.values().filter(|e|e.portal==0&&e.action!=RibbonSourceAnchor::Base){
            if !bases.get(&(&e.target,&e.id,e.occurrence)).is_some_and(|base|base.contains_owned(e)){return Err(BAD_ARGUMENT);}
        }
        for e in panels.values(){
            if !bases.get(&(&e.target,&e.id,e.occurrence)).is_some_and(|base|base.same_base(e)&&base.path!=e.path){return Err(BAD_ARGUMENT);}
        }
        // Reject alien/non-active continuation records before replacing the
        // latest presentation. A current actual invalid presentation is retired
        // explicitly by the native caller, not silently treated as old Drawn.
        let continuation=match continuation{
            Some(c) if self.active.as_ref().is_some_and(|a|a.receipt==c.receipt)=>Some(c),
            Some(c) if self.terminal.as_ref().is_some_and(|t|t.receipt==c.receipt)=>None,
            Some(_)=>return Err(STALE),None=>None,
        };
        let consecutive=self.frame.checked_add(1)==Some(frame)&&match (&self.geometry,&geometry){
            (Some(old),Some(new))=>old.fence.frame.checked_add(1)==Some(new.fence.frame),
            (None,None)=>true,_=>false,
        };
        let compatible=consecutive&&self.geometry.as_ref().zip(geometry.as_ref()).is_some_and(|(old,new)|
            old.compatible(new))&&compatible_exposures(&self.exposures,&next);
        if !compatible{
            self.applied=None;self.applied_latest=0;
            self.applied_floor=0;
        }
        if self.applied_floor==0{
            self.applied_floor=geometry.as_ref().filter(|g|g.fence.frame>self.revoked_frame).map_or(0,|g|g.fence.frame);
        }
        self.frame=frame;self.exposures=Arc::new(next);self.geometry=geometry;self.continuation=continuation;
        let missing=self.active.as_ref().is_some_and(|a|!consecutive||!self.current_native(&a.scope,a.receipt));
        if missing{return Ok(self.retire(SourceTerminalReason::Retired));}
        if let Some(a)=self.active.as_mut(){
            if continuation.is_some_and(|c|c.receipt==a.receipt&&c.mode==SourceContinuationMode::TerminalPortalClosed){
                a.portal_closed=true;
            }
        }
        Ok(false)
    }
    fn retire_presentation(&mut self,expected:RibbonSourceNative,prior_frame:u64)->Result<bool,Code>{
        if self.native!=Some(expected)||self.frame!=prior_frame{return Err(STALE)}
        self.revoked_frame=self.revoked_frame.max(self.geometry.as_ref().map_or(0,|g|g.fence.frame));
        self.exposures=Arc::default();self.geometry=None;self.applied=None;self.applied_floor=0;self.applied_latest=0;self.continuation=None;
        Ok(self.retire(SourceTerminalReason::Retired))
    }
    fn revoke_applied_current(&mut self)->bool{
        // Do not revoke a business operation already executing; owed durable
        // terminal-close bookkeeping is a separate lane, never an ordinary
        // Posted action that this revocation could grant or replay.
        self.revoked_frame=self.revoked_frame.max(self.geometry.as_ref().map_or(0,|g|g.fence.frame));
        self.exposures=Arc::default();self.applied=None;self.applied_floor=0;self.applied_latest=0;self.continuation=None;
        self.retire(SourceTerminalReason::Retired)
    }
    fn applied_ack(&mut self,owner:u64,ack:RibbonSourceApplied)->Result<(),Code>{
        let native=self.native.ok_or(STALE)?;
        if self.receiver!=Some(owner)||native.receiver!=owner{return Err(STALE);}
        let current=self.geometry.as_ref().ok_or(STALE)?;
        let frame=ack.fence.frame;
        if !current.mask_valid(ack)||self.applied_floor==0||frame<self.applied_floor||
            frame<=self.revoked_frame||frame>current.fence.frame{return Err(STALE);}
        // A zero popup is accepted only from an actual Drawn carrying exact
        // closed geometry and this owner-thread installed strip attestation.
        // Source fields need not exist for the common mask (ordinary sibling
        // root-switch uses the same proof); a source offer still needs every
        // exact owning rendered anchor independently.
        // The current ACK may have been cleared by our own pending masked
        // render or exact portal close while the original command remains
        // eligible. A new actual strip with different native coverage is NOT
        // a compatible continuation even when its logical geometry is equal.
        if let Some(a)=self.active.as_ref().filter(|a|a.phase!=Phase::Executing&&
            a.scope.applied.is_some_and(|old|old.strip!=ack.strip)&&self.current_native(&a.scope,a.receipt)){
            // A delayed conflicting assertion from before the currently
            // acknowledged native mask cannot cancel its live pending command.
            // In the own pending-masked/closed continuation the captured
            // acknowledgement floor survives a cleared current applied value.
            if frame<self.applied_latest.max(a.scope.applied_latest){return Err(STALE);}
            self.revoke_applied_current();return Err(STALE);
        }
        if let Some(first)=self.applied{
            if !first.same_mask(&ack){
                // A conflicting new or same-frame native assertion retires
                // authority, never silently rewrites a held physical mask.
                // An older alien assertion cannot clear a newer installed one.
                if frame>=self.applied_latest{self.revoke_applied_current();}
                return Err(STALE);
            }
        }else{self.applied=Some(ack);}
        self.applied_latest=self.applied_latest.max(frame);
        Ok(())
    }
    fn applied_revoke(&mut self,owner:u64,ack:RibbonSourceApplied)->Result<bool,Code>{
        let native=self.native.ok_or(STALE)?;
        if self.receiver!=Some(owner)||native.receiver!=owner{return Err(STALE);}
        let current=self.geometry.as_ref().ok_or(STALE)?;
        let frame=ack.fence.frame;
        // Revoke only the exact current installed compatible lineage. A
        // delayed revocation for a replaced/rearmed mask cannot retire it.
        let matched=if let Some(first)=self.applied{
            first.same_mask(&ack)&&current.mask_valid(ack)&&frame==self.applied_latest&&
                frame>=self.applied_floor&&frame<=current.fence.frame&&frame>self.revoked_frame
        }else{
            // The own pending-mask/portal-retraction render may already
            // have retired current ACK. An external disable can still retire
            // the exact old physically applied receipt, not a new mask.
            self.active.as_ref().is_some_and(|active|{
                let scope=&active.scope;
                scope.native==native&&scope.applied.is_some_and(|old|old.same_mask(&ack))&&
                    scope.geometry.as_ref().is_some_and(|g|g.mask_valid(ack)&&
                        frame==scope.applied_latest&&frame<=g.fence.frame)&&
                    frame>self.revoked_frame&&self.current_native(scope,active.receipt)
            })
        };
        if !matched{return Err(STALE);}
        Ok(self.revoke_applied_current())
    }
    fn applied_for_input(&self,native:RibbonSourceNative)->Option<RibbonSourceApplied>{
        (self.native==Some(native)).then_some(self.applied).flatten()
    }
    fn applied_latest_receipt(&self)->Option<RibbonSourceApplied>{
        self.applied.map(|mut a|{a.fence.frame=self.applied_latest;a})
    }
    /// Exact current common actual mask and ordered menu panel rectangles.
    /// The presenter cannot supply a merely drawn frame as an applied frame.
    pub(super) fn menu_switch_mask(&self,native:RibbonSourceNative,ack:RibbonSourceApplied,
        portals:&[[u32;4]])->bool{
        self.native==Some(native)&&self.geometry.as_ref().is_some_and(|g|
            g.mask_valid(ack)&&g.parts.len()==portals.len()&&
            g.parts.iter().zip(portals).all(|(part,rect)|part.role==RibbonSourcePanelRole::Menu&&part.rect==*rect)&&
            self.applied.is_some_and(|applied|applied.same_mask(&ack))&&
            self.applied_floor!=0&&ack.fence.frame>=self.applied_floor&&ack.fence.frame<=self.applied_latest&&
            ack.fence.frame<=g.fence.frame&&ack.fence.frame>self.revoked_frame)
    }
    /// One actual physical original Up cannot issue a competing source offer.
    /// The common pending work itself is not consumed or converted by this.
    pub(super) fn menu_switch_input(&mut self,native:RibbonSourceNative,tag:u64)->bool{
        if self.native!=Some(native)||native.arrival==0||tag!=self.last_tag||
            tag<native.arrival||tag<=self.last_consumed_tag{return false}
        self.last_consumed_tag=tag;true
    }
    fn panel(&self,e:&RibbonSourceExposure)->Result<Option<RibbonSourceExposure>,Code>{
        if e.portal==0{return Ok(None);}
        let mut panels=self.exposures.values().filter(|p|p.action==RibbonSourceAnchor::Portal&&p.same_base(e)&&p.portal==e.portal);
        let panel=panels.next().cloned().ok_or(STALE)?;
        if panels.next().is_some(){return Err(STALE)}
        Ok(Some(panel))
    }
    fn offer(&mut self,stamp:ViewStamp,proof:RibbonSourceInputProof,kind:RibbonSourceKind,thread:ThreadId,now:Instant)->Result<RibbonSourceReceipt,Code>{
        if self.active.is_some()||self.delivering.is_some()||self.terminal.is_some(){return Err(BUSY)}
        let p=&proof.exposure;
        if kind==RibbonSourceKind::EditorDraft&&(proof.input_tag!=proof.native.arrival||
            self.geometry.is_some()||proof.applied.is_some()||proof.panel.is_some()||p.portal!=0){return Err(STALE);}
        if self.native!=Some(proof.native)||proof.native.arrival==0||proof.input_tag<proof.native.arrival||
            proof.input_tag>self.last_tag||proof.input_tag<=self.last_consumed_tag||
            !p.interactive||p.action.kind()!=Some(kind)||self.exposures.get(&exp_key(p))!=Some(p){return Err(STALE)}
        let mut bases=self.exposures.values().filter(|e|e.action==RibbonSourceAnchor::Base&&e.same_base(p));
        let base=bases.next().cloned().ok_or(STALE)?;
        if bases.next().is_some(){return Err(STALE)}
        let portal=self.panel(p)?;
        // Capture carries exact original current-frame owning Base and Panel;
        // a callback cannot rebase a held anchor merely to current placement.
        let mask_matches=match self.geometry.as_ref(){
            Some(g)=>proof.applied.is_some_and(|ack|Some(ack)==self.applied&&
                (portal.is_some()||g.contains_strip_anchor(ack,p))),
            None=>proof.applied.is_none()&&portal.is_none(),
        };
        if proof.base!=base||proof.panel!=portal||!mask_matches{return Err(STALE);}
        let serial=serial()?;
        let receipt=RibbonSourceReceipt{receiver:proof.native.receiver,serial,kind};
        let deadline=now.checked_add(TTL).ok_or(OUT_OF_RANGE)?;
        self.last_consumed_tag=proof.input_tag;
        self.active=Some(Active{receipt,scope:Scope{stamp,native:proof.native,exposure:proof.exposure,base,portal,thread,geometry:self.geometry.clone(),applied:proof.applied,applied_latest:self.applied_latest,exposures:Arc::clone(&self.exposures)},deadline,phase:Phase::Offered,portal_closed:false,editor_reply_attempted:false});
        self.delivering=Some(receipt);
        Ok(receipt)
    }
    fn discard_editor_attempt(&mut self,p:&RibbonSourceInputProof)->bool{
        // Exact already-observed own native ingress only. Alien/stale proof
        // cannot spend a newer tag, or retire another source's receipt.
        if p.kind!=RibbonSourceKind::EditorDraft||p.exposure.action!=RibbonSourceAnchor::EditorText||
            self.native!=Some(p.native)||p.native.arrival==0||p.input_tag!=p.native.arrival||
            p.input_tag>self.last_tag||p.input_tag<=self.last_consumed_tag||
            self.geometry.is_some()||p.applied.is_some()||p.panel.is_some()||
            self.exposures.get(&exp_key(&p.exposure))!=Some(&p.exposure)||
            self.exposures.get(&exp_key(&p.base))!=Some(&p.base)||p.base.action!=RibbonSourceAnchor::Base||!p.exposure.interactive||!p.exposure.same_base(&p.base){return false;}
        self.last_consumed_tag=p.input_tag;true
    }
    fn scope(&self,receipt:RibbonSourceReceipt,thread:ThreadId)->Result<Scope,Code>{
        let a=self.active.as_ref().ok_or(STALE)?;
        if a.receipt!=receipt{return Err(STALE)}
        if a.scope.thread!=thread{return Err(WRONG_THREAD)}
        Ok(a.scope.clone())
    }
    fn current_native(&self,scope:&Scope,receipt:RibbonSourceReceipt)->bool{
        if self.native!=Some(scope.native)||!self.exposures.values().any(|e|e.same_anchor(&scope.base)){return false;}
        let anchor=self.exposures.get(&exp_key(&scope.exposure)).filter(|e|e.same_anchor(&scope.exposure));
        let exact_panel=scope.portal.as_ref().is_none_or(|p|self.exposures.get(&exp_key(p)).is_some_and(|current|current.same_anchor(p)));
        let was_closed=self.active.as_ref().is_some_and(|a|a.receipt==receipt&&a.portal_closed);
        let c=self.continuation.filter(|c|c.receipt==receipt&&c.original_portal==scope.exposure.portal);
        match c.map(|c|c.mode){
            None=>!was_closed&&exact_panel&&anchor.is_some_and(|e|e.interactive)&&
                (scope.geometry.is_none()||scope.applied.is_some()&&scope.applied==self.applied),
            Some(SourceContinuationMode::PendingMasked)=>!was_closed&&exact_panel&&anchor.is_some_and(|e|!e.interactive)&&
                own_continuation_exposures(scope,&self.exposures,false)&&
                (scope.geometry.is_none()||scope.applied.is_some()&&scope.geometry.as_ref().zip(self.geometry.as_ref()).is_some_and(|(a,b)|a.compatible(b))),
            Some(SourceContinuationMode::TerminalPortalClosed)=>{
                scope.exposure.action.terminal_portal()&&scope.applied.is_some()&&
                scope.portal.as_ref().zip(scope.geometry.as_ref()).zip(self.geometry.as_ref()).is_some_and(|((portal,old),now)|old.after_owned_close(now,portal))&&
                !self.exposures.values().any(|e|e.same_base(&scope.exposure)&&e.portal==scope.exposure.portal)&&
                own_continuation_exposures(scope,&self.exposures,true)
            }
        }
    }
    fn matched(&self,receipt:RibbonSourceReceipt,thread:ThreadId)->Result<&Active,Code>{
        let a=self.active.as_ref().ok_or(STALE)?;
        if a.receipt!=receipt{return Err(STALE)}
        if thread!=a.scope.thread{return Err(WRONG_THREAD)}
        Ok(a)
    }
    fn expired_or_stale(&mut self,receipt:RibbonSourceReceipt,thread:ThreadId,live:bool,now:Instant)->Result<bool,Code>{
        let a=self.matched(receipt,thread)?;
        if a.phase==Phase::Executing{return Ok(false)}
        if now>=a.deadline{return Ok(self.retire(SourceTerminalReason::Expired))}
        if !live||!self.current_native(&a.scope,a.receipt){return Ok(self.retire(SourceTerminalReason::Retired))}
        Ok(false)
    }
    fn reserve_or_post(&mut self,r:RibbonSourceReceipt,thread:ThreadId,posted:bool,live:bool,now:Instant)->Result<(),Code>{
        let phase=self.matched(r,thread)?.phase;
        if self.delivering!=Some(r)||phase!=if posted{Phase::Reserved}else{Phase::Offered}{return Err(BUSY)}
        if self.expired_or_stale(r,thread,live,now)?{return Err(STALE)}
        self.active.as_mut().unwrap().phase=if posted{Phase::Posted}else{Phase::Reserved};
        Ok(())
    }
    fn delivery_finished(&mut self,r:RibbonSourceReceipt,success:bool)->bool{
        if self.delivering!=Some(r){return false}
        self.delivering=None;
        if self.active.as_ref().is_some_and(|a|a.receipt==r&&(!success||a.phase!=Phase::Posted)){
            return self.retire(if success{SourceTerminalReason::Unclaimed}else{SourceTerminalReason::DispatchError});
        }
        false
    }
    fn consume(&mut self,r:RibbonSourceReceipt,thread:ThreadId,permission:bool,live:bool,now:Instant)->Result<(),Code>{
        let phase=self.matched(r,thread)?.phase;
        if self.delivering.is_some()||phase!=Phase::Posted{return Err(BUSY)}
        if self.expired_or_stale(r,thread,live,now)?{return Err(STALE)}
        if !permission{self.retire(SourceTerminalReason::Declined);return Err(STALE)}
        // This is the one source-action linearization point. Caller performs
        // exact weak owner preflight before it and no-pump source call after.
        self.active.as_mut().unwrap().phase=Phase::Executing;Ok(())
    }
    fn cancel(&mut self,r:RibbonSourceReceipt,thread:ThreadId)->Result<(),Code>{
        if self.matched(r,thread)?.phase==Phase::Executing{return Err(BUSY)}
        self.retire(SourceTerminalReason::Declined);Ok(())
    }
    fn finish(&mut self,r:RibbonSourceReceipt,thread:ThreadId)->Result<(),Code>{
        if self.matched(r,thread)?.phase!=Phase::Executing{return Err(BUSY)}
        let a=self.active.take().unwrap();
        // Native GUI may have retired during the business call. Never roll it
        // back; dispose terminal only if that exact receiver no longer exists.
        if self.receiver==Some(r.receiver){
            self.terminal=Some(RibbonSourceTerminal{receipt:r,occurrence:a.scope.exposure.occurrence,reason:SourceTerminalReason::Finished});
        }
        Ok(())
    }
    fn ack(&mut self,r:RibbonSourceReceipt)->bool{
        if self.terminal.as_ref().is_some_and(|t|t.receipt==r){self.terminal=None;true}else{false}
    }
    pub(super) fn detach(&mut self,receiver:u64){
        if self.receiver!=Some(receiver){return;}
        self.retire(SourceTerminalReason::Retired);
        self.receiver=None;self.native=None;self.native_floor=None;self.exposures=Arc::default();self.geometry=None;self.applied=None;self.applied_floor=0;self.applied_latest=0;self.revoked_frame=0;self.continuation=None;self.frame=0;
        if self.terminal.as_ref().is_some_and(|t|t.receipt.receiver==receiver){self.terminal=None;}
    }
    fn poll(&mut self,now:Instant)->bool{
        if self.active.as_ref().is_some_and(|a|a.phase!=Phase::Executing&&now>=a.deadline){return self.retire(SourceTerminalReason::Expired)}
        false
    }
}
// The host helper runs in the same FIFO as the immutable model. It does not
// trust any scope numbers supplied by the foreign claim caller.
impl State{
    fn source_scope_live(&mut self,scope:&Scope)->bool{
        let e=&scope.exposure;
        if self.stamp.epoch!=scope.stamp.epoch||self.stamp.control_scope!=scope.stamp.control_scope||
            self.stamp.geometry_revision!=scope.stamp.geometry_revision||self.check_origin(scope.stamp,&e.target).is_err(){return false}
        if self.owner_menu_legacy_allowed(&e.target,&e.id).is_err(){return false}
        if self.overlays.popup.as_ref().and_then(|p|self.tree.as_ref().and_then(|t|crate::overlay_model::target(t,&p.name)))
            .is_some_and(|spec|matches!(spec.kind,crate::overlay_model::Kind::Modal|crate::overlay_model::Kind::ContextMenu|crate::overlay_model::Kind::Popover)){return false}
        if self.tree.as_ref().and_then(UiNode::foremost_ribbon_file).is_some(){return false}
        if e.action==RibbonSourceAnchor::EditorText{
            // Full-host ordinary editor is not a synthetic Ribbon item or an
            // applied-mask anchor. Exact model-side field and source revision.
            if scope.geometry.is_some()||scope.applied.is_some()||e.portal!=0||e.target!=e.id{return false;}
            return self.node(&e.target,true).is_ok_and(|n|!n.read_only&&n.owner_editor.as_ref().is_some_and(|l|
                !l.retired&&l.field().editable&&n.accepts_owner_editor(l.field())&&l.matches(e.generation,e.revision,e.occurrence)));
        }
        self.ribbon_model(&e.target,true).is_ok_and(|m|m.generation==e.generation&&m.revision==e.revision&&m.can_activate(&e.id))
    }
    pub(super) fn ribbon_source_reconcile(&mut self){
        if let Some(scope)=self.ribbon_source.active.as_ref().map(|a|a.scope.clone()){
            if !self.source_scope_live(&scope){self.ribbon_source.retire(SourceTerminalReason::Retired);}
        }
    }
}

// Exact delivery context is local to the actual foreign callback. A nested
// ordinary callback increments generic callback depth and therefore cannot
// borrow the parent's source receipt, even on the same queue and thread.
#[derive(Clone,Copy,PartialEq,Eq)]
struct DeliveryContext {queue:usize,receipt:RibbonSourceReceipt,depth:u32}
thread_local!{
    static SOURCE_DELIVERY:Cell<Option<DeliveryContext>>=const{Cell::new(None)};
}
struct DeliveryGuard(Option<DeliveryContext>);
impl DeliveryGuard{
    fn enter(queue:usize,receipt:RibbonSourceReceipt)->Result<Self,Code>{
        let depth=callback_depth();
        if depth==0||depth>16{return Err(BUSY)}
        let current=DeliveryContext{queue,receipt,depth};
        Ok(Self(SOURCE_DELIVERY.with(|slot|slot.replace(Some(current)))))
    }
}
impl Drop for DeliveryGuard{fn drop(&mut self){SOURCE_DELIVERY.with(|slot|slot.set(self.0))}}
fn delivery_matches(queue:usize,receipt:RibbonSourceReceipt)->bool{
    SOURCE_DELIVERY.with(|slot|slot.get()==Some(DeliveryContext{queue,receipt,depth:callback_depth()}))
}
impl EventTarget{
    fn emit_source(self,queue:usize,target:&str,receipt:RibbonSourceReceipt,payload:&str)->Result<(),Code>{
        let cb=self.callback.ok_or(NO_CALLBACK)?;
        let name=CString::new(target).map_err(|_|BAD_ARGUMENT)?;
        let kind=CString::new("ribbon_source_offer").unwrap();
        let payload=CString::new(payload).map_err(|_|BAD_ARGUMENT)?;
        with_callback(||{
            let _guard=DeliveryGuard::enter(queue,receipt)?;
            cb(self.user_addr as *mut c_void,name.as_ptr(),kind.as_ptr(),payload.as_ptr());
            Ok(())
        })
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum RibbonSourceOp{Reserve,Posted,Consume,Cancel,Finish}
impl RibbonSourceOp{
    pub(crate) fn from_wire(n:u32)->Option<Self>{Some(match n{1=>Self::Reserve,2=>Self::Posted,3=>Self::Consume,4=>Self::Cancel,5=>Self::Finish,_=>return None})}
}
impl RuneHost{
    pub(crate) fn owner_editor_owner(&self)->Result<(),Code>{
        if in_callback(){return Err(BUSY);}
        if self.owner_source_thread!=std::thread::current().id(){return Err(WRONG_THREAD);}
        Ok(())
    }
    /// Detached model readback, not actual presented/selection evidence.
    pub(crate) fn owner_editor_get(&self,target:String,expected:Option<u64>)->Result<crate::owner_editor_wire::Snapshot,Code>{
        self.owner_editor_owner()?;
        self.run(move|s|{
            let epoch=s.stamp.epoch;
            if epoch==0||expected.is_some_and(|e|e!=epoch){return Err(STALE);}
            let node=s.node(&target,false)?;
            if !node.accepts_unissued_owner_editor(){return Err(crate::INVALID_SCHEMA);}
            let link=node.owner_editor.as_ref();
            if link.is_some_and(|l|!l.field().editable||!crate::owner_editor_wire::first_group(&target,&l.group)){return Err(crate::INVALID_SCHEMA);}
            Ok(crate::owner_editor_wire::Snapshot{document_epoch:epoch,retired:link.is_some_and(|l|l.retired),
                group:link.map(|l|l.group.as_ref().clone()),presented:None})
        })
    }
    /// Exact owner-thread initial install (before child attach is legal).
    pub(crate) fn owner_editor_install_at(&self,target:String,expected_epoch:u64,group:crate::owner_editor::Group)->Result<(),Code>{
        self.owner_editor_owner()?;
        if !crate::owner_editor_wire::first_group(&target,&group)||!group.unissued(){return Err(crate::INVALID_SCHEMA);}
        self.run(move|s|s.mutate(true,|s|{
            if expected_epoch==0||s.stamp.epoch!=expected_epoch{return Err(STALE);}
            if s.ribbon_source.pending(){return Err(BUSY);}
            s.install_owner_editors(group)
        }))
    }
    /// Resolve only the exact original worker-issued posted editor receipt.
    /// No caller-supplied session/binding can choose a Session.
    #[cfg(any(windows,target_os="linux"))]
    pub(crate) fn owner_editor_posted_native(&self,r:RibbonSourceReceipt)->Result<RibbonSourceNative,Code>{
        self.owner_editor_owner()?;
        let thread=std::thread::current().id();
        self.run(move|s|{
            let a=s.ribbon_source.matched(r,thread)?;
            if r.kind!=RibbonSourceKind::EditorDraft||a.phase!=Phase::Posted{return Err(STALE);}
            let scope=s.menu_gui_scope.as_ref().ok_or(STALE)?;
            if !scope.embedded||scope.id!=r.receiver||scope.thread!=thread||
                a.scope.geometry.is_some()||a.scope.applied.is_some()||a.scope.native.receiver!=r.receiver{return Err(STALE);}
            Ok(a.scope.native)
        })
    }
    /// Explicit internal worker install. Future portable typed API may call
    /// this only on an approved owner thread and exact live document.
    pub(crate) fn install_owner_editor_group(&self,expected_epoch:u64,group:crate::owner_editor::Group)->Result<(),Code>{
        if in_callback(){return Err(BUSY);}
        self.run(move|s|s.mutate(true,|s|{
            if expected_epoch==0||s.stamp.epoch!=expected_epoch{return Err(STALE);}
            s.install_owner_editors(group)
        }))
    }

    /// Internal typed source readback publication. Only the already consumed
    /// exact common EditorDraft receipt can publish its authoritative cohort.
    /// No raw export until the matched typed owner scheduler/contract is reviewed.
    pub(crate) fn owner_editor_readback(&self,r:RibbonSourceReceipt,next:crate::owner_editor::Group)->Result<(),Code>{
        if in_callback(){return Err(BUSY);}
        let thread=std::thread::current().id();
        self.run(move|s|s.mutate_if(false,|s|{
            let a=s.ribbon_source.matched(r,thread)?;
            if r.kind!=RibbonSourceKind::EditorDraft||a.phase!=Phase::Executing||a.editor_reply_attempted{
                return Err(STALE);
            }
            let scope=a.scope.clone();
            s.ribbon_source.active.as_mut().unwrap().editor_reply_attempted=true;
            // A malformed/rejected exact publication attempt is spent; owner
            // effect is not thereby rolled back, no next source business/retry.
            let result=(||{
                if !s.source_scope_live(&scope)||!s.ribbon_source.current_native(&scope,r){return Err(STALE);}
                let old=s.node(&scope.exposure.target,true)?.owner_editor.as_ref().ok_or(STALE)?.group.clone();
                let next=s.prepare_owner_editors_readback(&old,next)?;
                s.attach_owner_editor_group(next);Ok(())
            })();
            if result.is_err(){let e=&scope.exposure;s.retire_exact_owner_editors(&e.target,e.generation,e.revision,e.occurrence);}
            Ok((result,true))
        }))?
    }

    /// Exact source effect outcome when no authoritative new cohort can be
    /// published. Known-no-effect requires a trusted typed owner attestation
    /// of no irreversible/local source effect AND exact whole prior owner
    /// readback. Equality alone is not an ABA or domain-effect proof. Absence
    /// means indeterminate and retires only this exact source.
    pub(crate) fn owner_editor_no_publication(&self,r:RibbonSourceReceipt,known:Option<crate::owner_editor::Group>)->Result<bool,Code>{
        if in_callback(){return Err(BUSY);}
        let thread=std::thread::current().id();
        self.run(move|s|s.mutate_if(false,|s|{
            let a=s.ribbon_source.matched(r,thread)?;
            if r.kind!=RibbonSourceKind::EditorDraft||a.phase!=Phase::Executing||a.editor_reply_attempted{return Err(STALE);}
            let scope=a.scope.clone();let e=&scope.exposure;
            s.ribbon_source.active.as_mut().unwrap().editor_reply_attempted=true;
            let exact=known.as_ref().is_some_and(|g|s.node(&e.target,false).ok().and_then(|n|n.owner_editor.as_ref())
                .is_some_and(|l|!l.retired&&l.matches(e.generation,e.revision,e.occurrence)&&l.group.as_ref()==g));
            if !exact{s.retire_exact_owner_editors(&e.target,e.generation,e.revision,e.occurrence);}
            Ok((exact,true))
        }))
    }

    /// Owning embedded Session is resolved before calling this internal FIFO.
    /// A synthetic pure worker test can use the same method without fake raw
    /// session IDs. Native ACK and exact root-switch transition publish in one turn.
    pub(crate) fn ribbon_source_applied_ack(&self,ack:RibbonSourceApplied,revoke:bool,
        plan:Option<crate::ribbon::owner_menu::actor::SwitchAppliedPlan>)->Result<RibbonSourceAppliedOutcome,Code>{
        if in_callback(){return Err(BUSY);}
        let thread=std::thread::current().id();
        self.run(move|s|{
          let (result,root_changed)=s.mutate_if(false,|s|{
            let scope=s.menu_gui_scope.as_ref().ok_or(STALE)?;
            if !scope.embedded{return Err(crate::UNSUPPORTED);}
            if scope.thread!=thread{return Err(WRONG_THREAD);}
            let id=scope.id;
            let before=s.ribbon_source.terminal();let pending=s.ribbon_source.pending();
            let old_applied=s.ribbon_source.applied_latest_receipt();
            let mut result=if revoke{s.ribbon_source.applied_revoke(id,ack).map(|_|())}else{s.ribbon_source.applied_ack(id,ack)};
            let current=s.ribbon_source.applied_latest_receipt();
            let mut root_changed=false;
            if revoke{
                // Own logical contraction may have cleared common current ACK
                // while actual old HRGN remains. Exact old pending root-switch
                // receipt can retire only its destination (not old source/debt).
                if result.is_ok()||result==Err(STALE)&&current.is_none(){
                    root_changed=s.owner_menu_switch_revoke_ack(ack,result.is_ok());
                    if root_changed&&result==Err(STALE){result=Ok(());}
                }
            }else if result.is_ok(){
                if let Some(plan)=plan{
                    let exact=s.ribbon_source.native.is_some_and(|native|
                        ack.fence.popup==0&&s.ribbon_source.menu_switch_mask(native,ack,&[]));
                    if exact{
                        let source_idle=!s.ribbon_source.pending();
                        root_changed=s.owner_menu_switch_apply(plan,ack,source_idle);
                    }
                }
            }else if old_applied.is_some()&&current.is_none(){
                // Authority was actually retired by a conflicting current ACK,
                // not a stale alien assertion; cancel only same native scope.
                root_changed=s.owner_menu_switch_revoke_ack(old_applied.unwrap(),true);
            }
            let changed=root_changed||s.ribbon_source.terminal()!=before||s.ribbon_source.pending()!=pending;
            Ok(((result,root_changed),changed))
          })?;
          Ok(RibbonSourceAppliedOutcome{result,current:s.ribbon_source.applied_latest_receipt(),root_changed})
        })
    }
    pub(crate) fn ribbon_source_claim_event(&self,r:RibbonSourceReceipt,op:RibbonSourceOp,permission:bool)->Result<(),Code>{
        // Allow exact decline/cleanup, but genuine source business Consume
        // for ordinary editors must go via the actual Session witness below.
        if r.kind==RibbonSourceKind::EditorDraft&&op==RibbonSourceOp::Consume&&permission{return Err(STALE);}
        let queue=Arc::as_ptr(&self.queue) as usize;
        match op{
            RibbonSourceOp::Reserve|RibbonSourceOp::Posted if !delivery_matches(queue,r)=>return Err(STALE),
            RibbonSourceOp::Cancel if in_callback()&&!delivery_matches(queue,r)=>return Err(STALE),
            RibbonSourceOp::Consume|RibbonSourceOp::Finish if in_callback()=>return Err(BUSY),
            _=>{}
        }
        let thread=std::thread::current().id();
        // Publish exact terminal even when a matched claim reports STALE.
        // Returning its error through mutate_if would suppress that wake.
        self.run(move|s|s.mutate_if(false,|s|{
            let before=s.ribbon_source.terminal();
            let was_pending=s.ribbon_source.pending();
            let live=match op{
                RibbonSourceOp::Reserve|RibbonSourceOp::Posted|RibbonSourceOp::Consume=>{
                    match s.ribbon_source.scope(r,thread){Ok(scope)=>s.source_scope_live(&scope),Err(e)=>return Ok((Err(e),false))}
                }
                _=>true,
            };
            // Exact accepted new source work cannot enter while a live or
            // retired window read owes cleanup. Reserve/Post and exact deny,
            // Cancel/Finish remain independently settleable.
            if op==RibbonSourceOp::Consume&&permission&&(s.cell_windows.read_busy()||s.headers_held()){return Ok((Err(BUSY),false))}
            let now=Instant::now();
            let result=match op{
                RibbonSourceOp::Reserve=>s.ribbon_source.reserve_or_post(r,thread,false,live,now),
                RibbonSourceOp::Posted=>s.ribbon_source.reserve_or_post(r,thread,true,live,now),
                RibbonSourceOp::Consume=>s.ribbon_source.consume(r,thread,permission,live,now),
                RibbonSourceOp::Cancel=>s.ribbon_source.cancel(r,thread),
                RibbonSourceOp::Finish=>{
                    // Unknown consumed editor outcome may not re-enable the
                    // old source display or reinterpret committed effect as
                    // no-op. An exact source reply/retirement is required.
                    if r.kind==RibbonSourceKind::EditorDraft{
                        let unresolved=s.ribbon_source.matched(r,thread).ok().filter(|a|
                            a.phase==Phase::Executing&&!a.editor_reply_attempted).map(|a|a.scope.exposure.clone());
                        if let Some(e)=unresolved{s.retire_exact_owner_editors(&e.target,e.generation,e.revision,e.occurrence);}
                    }
                    s.ribbon_source.finish(r,thread)
                },
            };
            if result.is_ok()&&op==RibbonSourceOp::Consume&&permission{s.cell_windows.retire_source_effect();}
            Ok((result,s.ribbon_source.terminal()!=before||s.ribbon_source.pending()!=was_pending))
        }))?
    }
}
const MAX_SOURCE_EVENT_BYTES:usize=256*1024;
#[cfg(any(windows,target_os="linux"))]
impl GuiClient{
    pub(crate) fn ribbon_source_native(&self,next:Option<RibbonSourceNative>,last_tag:u64,expected:Option<RibbonSourceNative>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let receiver=e.menu_gui_scope;
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let before=s.ribbon_source.native;
            let changed=s.ribbon_source.native(next,last_tag,receiver,expected)?;
            let root_changed=s.owner_menu_switch_native_arrival(before,next);
            Ok(((),changed||root_changed))
        }))
    }
    pub(crate) fn ribbon_source_retire_native_exact(&self,expected:RibbonSourceNative,last_tag:u64)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;let receiver=e.menu_gui_scope;
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let before=s.ribbon_source.native;
            let changed=s.ribbon_source.retire_native_exact(receiver,expected,last_tag)?;
            let after=s.ribbon_source.native;
            let root_changed=s.owner_menu_switch_native_arrival(before,after);
            Ok(((),changed||root_changed))
        }))
    }
    pub(crate) fn ribbon_source_presented(&self,native:RibbonSourceNative,frame:u64,list:Vec<RibbonSourceExposure>,geometry:Option<RibbonSourceGeometry>,continuation:Option<RibbonSourceContinuation>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if native.receiver!=e.menu_gui_scope{return Err(STALE)}
        e.queue.run(move|s|s.mutate_if(false,|s|{
            Ok(((),s.ribbon_source.presented(native,frame,list,geometry,continuation)?))
        }))
    }
    pub(crate) fn ribbon_source_applied_for_input(&self,native:RibbonSourceNative)->Result<Option<RibbonSourceApplied>,Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if native.receiver!=e.menu_gui_scope{return Err(STALE);}
        e.queue.run(move|s|Ok(s.ribbon_source.applied_for_input(native)))
    }
    pub(crate) fn ribbon_source_retire_presentation(&self,native:RibbonSourceNative,prior_frame:u64)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if native.receiver!=e.menu_gui_scope{return Err(STALE)}
        e.queue.run(move|s|s.mutate_if(false,|s|Ok(((),s.ribbon_source.retire_presentation(native,prior_frame)?))))
    }
    /// Generic typed validated per-kind offer. The closure is internal model
    /// logic, never caller JSON; future Date/Search/MultiSelect adapters each
    /// validate their own immutable candidate, source-owned profile, and intent.
    pub(crate) fn ribbon_source_offer<F>(&self,stamp:ViewStamp,target:&str,id:&str,generation:u64,revision:u64,occurrence:u64,
        kind:RibbonSourceKind,proof:RibbonSourceInputProof,model_offer:F)->Result<RibbonSourceReceipt,Code>
    where F:FnOnce(&crate::ribbon::RibbonModel)->Result<Option<serde_json::Value>,Code>+Send+'static{
        if kind==RibbonSourceKind::EditorDraft{return Err(BAD_ARGUMENT);}
        self.source_offer_for(stamp,target,id,generation,revision,occurrence,kind,proof,
            move|s,t|{let m=s.ribbon_model(t,true)?;model_offer(&m)})
    }
    pub(crate) fn owner_editor_consume(&self,witness:crate::gui::EditorConsumeWitness)->Result<(),Code>{
        if in_callback(){return Err(BUSY);}
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        let (r,native,exposure,base)=witness.into_parts();let thread=std::thread::current().id();
        if r.receiver!=e.menu_gui_scope||r.kind!=RibbonSourceKind::EditorDraft||exposure.action!=RibbonSourceAnchor::EditorText{return Err(STALE);}
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let scope=s.ribbon_source.scope(r,thread)?;
            // Exact new editor business cannot overlap a retained read
            // cleanup. Neither an alien token nor a refusal spends it.
            if s.cell_windows.read_busy()||s.headers_held(){return Ok((Err(BUSY),false))}
            let live=s.source_scope_live(&scope)&&scope.native==native&&s.ribbon_source.current_native(&scope,r)&&
                scope.exposure.same_anchor(&exposure)&&scope.base.same_anchor(&base)&&
                s.ribbon_source.exposures.get(&exp_key(&exposure))==Some(&exposure)&&
                s.ribbon_source.exposures.get(&exp_key(&base))==Some(&base);
            let before=s.ribbon_source.terminal();let pending=s.ribbon_source.pending();
            let result=s.ribbon_source.consume(r,thread,true,live,Instant::now());
            if result.is_ok(){s.cell_windows.retire_source_effect();}
            Ok((result,s.ribbon_source.terminal()!=before||s.ribbon_source.pending()!=pending))
        }))?
    }

    pub(crate) fn owner_editor_offer(&self,stamp:ViewStamp,proof:RibbonSourceInputProof,
        actual_text:String,proposal:crate::owner_editor::Proposal)->Result<RibbonSourceReceipt,Code>{
        let field=proof.exposure.target.clone();let rejected=proof.clone();
        let result=self.source_offer_for(stamp,&field,&field,proposal.generation,proposal.revision,proposal.occurrence,
            RibbonSourceKind::EditorDraft,proof,move|s,target|{
                let n=s.node(target,true)?;let l=n.owner_editor.as_ref().ok_or(STALE)?;
                if !l.validates(&actual_text,&proposal){return Err(STALE);}
                Ok(Some(serde_json::to_value(proposal).map_err(|_|HOST_ERROR)?))
            });
        if result.is_err(){self.discard_owner_editor_attempt(rejected);}
        result
    }
    pub(crate) fn discard_owner_editor_attempt(&self,proof:RibbonSourceInputProof){
        if let Some(e)=self.0.upgrade(){
            let _=e.queue.run(move|s|s.mutate_if(false,|s|{
                let changed=s.ribbon_source.discard_editor_attempt(&proof);Ok(((),changed))
            }));
        }
    }
    fn source_offer_for<F>(&self,stamp:ViewStamp,target:&str,id:&str,generation:u64,revision:u64,occurrence:u64,
        kind:RibbonSourceKind,proof:RibbonSourceInputProof,model_offer:F)->Result<RibbonSourceReceipt,Code>
    where F:FnOnce(&mut State,&str)->Result<Option<serde_json::Value>,Code>+Send+'static{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if e.events.callback.is_none(){return Err(NO_CALLBACK)}
        if proof.native.receiver!=e.menu_gui_scope||proof.kind!=kind||
            proof.exposure.target!=target||proof.exposure.id!=id||proof.exposure.generation!=generation||
            proof.exposure.revision!=revision||proof.exposure.occurrence!=occurrence{return Err(STALE)}
        let target=target.to_owned();let owner_target=target.clone();let thread=std::thread::current().id();
        let (receipt,payload)=e.queue.run(move|s|s.mutate_if(false,|s|{
            // Same actor turn as model validation and source receipt minting.
            let base=s.ribbon_source.exposures.values().find(|e|e.action==RibbonSourceAnchor::Base&&e.same_base(&proof.exposure)).cloned().ok_or(STALE)?;
            let portal=s.ribbon_source.panel(&proof.exposure)?;
            let scope=Scope{stamp,native:proof.native,exposure:proof.exposure.clone(),base,portal,thread,
                geometry:s.ribbon_source.geometry.clone(),applied:proof.applied,applied_latest:s.ribbon_source.applied_latest,exposures:Arc::clone(&s.ribbon_source.exposures)};
            if !s.source_scope_live(&scope){return Err(STALE)}
            let Some(mut value)=model_offer(s,&owner_target)? else{return Err(STALE)};
            let payload=value.as_object().ok_or(BAD_ARGUMENT)?;
            if payload.contains_key("source_receipt"){return Err(BAD_ARGUMENT)}
            // Bounded typed event, no silent truncation. Validate before issuing.
            if serde_json::to_vec(payload).map_err(|_|HOST_ERROR)?.len()>MAX_SOURCE_EVENT_BYTES-256{return Err(OUT_OF_RANGE)}
            let r=s.ribbon_source.offer(stamp,proof,kind,thread,Instant::now())?;
            // Once offered, every failure must terminally resolve this receipt.
            let result=(||{
                value.as_object_mut().ok_or(BAD_ARGUMENT)?.insert("source_receipt".into(),serde_json::to_value(r).map_err(|_|HOST_ERROR)?);
                let text=serde_json::to_string(&value).map_err(|_|HOST_ERROR)?;
                if text.len()>MAX_SOURCE_EVENT_BYTES{return Err(OUT_OF_RANGE)}
                Ok((r,text))
            })();
            if result.is_err(){s.ribbon_source.delivery_finished(r,false);}
            Ok((result,true))
        }))??;
        let delivery=e.events.emit_source(Arc::as_ptr(&e.queue) as usize,&target,receipt,&payload);
        e.queue.run(move|s|s.mutate_if(false,|s|{
            let before=s.ribbon_source.pending();
            let terminal=s.ribbon_source.delivery_finished(receipt,delivery.is_ok());
            Ok(((),terminal||before!=s.ribbon_source.pending()))
        }))?;
        delivery?;
        // Receipt means admission, not source success. If callback did not
        // reserve/post, exact terminal already exists and will reset the view.
        Ok(receipt)
    }
    pub(crate) fn ribbon_source_terminal_ack(&self,r:RibbonSourceReceipt)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        if r.receiver!=e.menu_gui_scope{return Err(STALE)}
        e.queue.run(move|s|s.mutate_if(false,|s|if s.ribbon_source.ack(r){Ok(((),true))}else{Err(STALE)}))
    }
    pub(crate) fn ribbon_source_poll(&self)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        e.queue.run(|s|s.mutate_if(false,|s|Ok(((),s.ribbon_source.poll(Instant::now())))))
    }
}

#[cfg(all(test,any(windows,target_os="linux")))]
#[path="ribbon_source_host_tests.rs"]
mod tests;
#[cfg(test)]
#[path="owner_editor_source_tests.rs"]
mod owner_editor_source_tests;
