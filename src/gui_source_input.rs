// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Shared exact native input proof for source-owned Ribbon controls. Feature
//! renderers describe real mounted keys and typed actions; this module captures
//! actual drawn hits/focus and never derives a source action from a raw ID.
use super::WindowState;
use crate::host::{RibbonSourceAnchor,RibbonSourceContinuation,RibbonSourceExposure,RibbonSourceInputProof,RibbonSourceKind,RibbonSourceNative,SourceContinuationMode,RibbonSourceGeometry,RibbonSourcePanelRole,RibbonSourceApplied,MAX_SOURCE_EXPOSURE_BYTES};
use std::{collections::{BTreeMap,VecDeque},sync::Arc};
use rune_kit_core::DateValue;
const MAX_CAPTURED:usize=64;
const MAX_ANCHORS:usize=32768;
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Action {
    DateEnter,
    DateDay(DateValue),
    DateToday,
    SearchEnter{shift:bool},
    SearchGlyph,
    // The shared popup close profile supplies actual cause and exact portal.
    // Per-kind sticky dirty/multiSelect semantics remain in its own renderer.
    MultiClose{cause:u32},
    MultiToggle{key:String,shift:bool},
}
impl Action{
    fn kind(&self)->RibbonSourceKind{match self{
        Self::DateEnter|Self::DateDay(_)|Self::DateToday=>RibbonSourceKind::Date,
        Self::SearchEnter{..}|Self::SearchGlyph=>RibbonSourceKind::SearchSubmit,
        Self::MultiClose{..}=>RibbonSourceKind::MultiSelectClose,
        Self::MultiToggle{..}=>RibbonSourceKind::MultiSelectToggle,
    }}
    fn anchor_kind(&self)->RibbonSourceAnchor{match self{
        Self::DateEnter=>RibbonSourceAnchor::DateEnter,Self::DateDay(_)=>RibbonSourceAnchor::DateDay,
        Self::DateToday=>RibbonSourceAnchor::DateToday,Self::SearchEnter{..}=>RibbonSourceAnchor::SearchEnter,
        Self::SearchGlyph=>RibbonSourceAnchor::SearchGlyph,Self::MultiClose{..}=>RibbonSourceAnchor::MultiClose,
        Self::MultiToggle{..}=>RibbonSourceAnchor::MultiToggle,
    }}
    fn detail(&self)->String{match self{
        Self::DateDay(v)=>v.to_string(),Self::SearchEnter{shift}=>shift.to_string(),
        Self::MultiClose{cause}=>cause.to_string(),Self::MultiToggle{key,..}=>key.clone(),
        _=>String::new(),
    }}
    // For a declaration the bool is permission for Shift; for a captured
    // action it is the actual modifier of the authorized physical gesture.
    fn pointer_action(&self,mods:u32)->Option<Self>{
        if mods&0b11110!=0{return None;}
        let shifted=mods&1!=0;
        match self{
            Self::MultiToggle{key,shift:allow} if !shifted||*allow=>Some(Self::MultiToggle{key:key.clone(),shift:shifted}),
            Self::DateDay(_)|Self::DateToday|Self::SearchGlyph if !shifted=>Some(self.clone()),_=>None
        }
    }
}
#[derive(Clone,Debug)]
pub(super) struct Anchor {
    pub key:String,pub role:&'static str,pub action:Action,
    pub portal:Option<Portal>,
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) struct Portal{pub token:u64,pub key:String,pub marker:String,pub role:&'static str,pub geometry_token:Option<u64> }
#[derive(Clone,Debug)]
pub(super) struct Mount{
    pub base_key:String,pub marker:String,pub target:String,pub id:String,
    pub generation:u64,pub revision:u64,pub occurrence:u64,pub anchors:Vec<Anchor>,
    pub continuation:Option<RibbonSourceContinuation>,
    // Explicitly declare actual mounted panels even if all their controls are
    // inert/disabled or they have no actionable anchor.
    pub portals:Vec<Portal>,
    pub retiring_portal:Option<Portal>,
}
impl Mount{
    fn metadata_bytes(&self)->Option<usize>{
        let mut n=[self.base_key.len(),self.marker.len(),self.target.len(),self.id.len()].into_iter().try_fold(0usize,usize::checked_add)?;
        let portal_cost=|p:&Portal|p.key.len().checked_add(p.marker.len())?.checked_add(p.role.len());
        for p in self.portals.iter().chain(self.retiring_portal.iter()){n=n.checked_add(portal_cost(p)?)?;}
        for a in &self.anchors{
            n=n.checked_add(a.key.len())?.checked_add(a.role.len())?;
            if let Action::MultiToggle{key,..}=&a.action{n=n.checked_add(key.len())?;}
            if let Some(p)=&a.portal{n=n.checked_add(portal_cost(p)?)?;}
        }
        Some(n)
    }
    fn exposure(&self,frame:u64,portal:u64,interactive:bool,anchor:String,path:String,action:RibbonSourceAnchor,detail:String,rect:[f32;4],popup_root:u64,panel_role:Option<RibbonSourcePanelRole>)->RibbonSourceExposure{
        RibbonSourceExposure{target:self.target.clone(),id:self.id.clone(),generation:self.generation,
            revision:self.revision,occurrence:self.occurrence,frame,portal,interactive,anchor,path,action,detail,
            rect:rect.map(|v|if v==0.{0f32.to_bits()}else{v.to_bits()}),popup_root,panel_role}
    }
}
pub(super) fn marker(occurrence:u64)->String{format!("rune-source-mount-{occurrence}")}
#[derive(Clone)]
struct Hit{key:String,action:Action,rect:[f32;4],exposure:RibbonSourceExposure,base:RibbonSourceExposure,panel:Option<RibbonSourceExposure>}
#[derive(Clone)]
struct Drawn {
    native:RibbonSourceNative,frame:u64,hits:Arc<BTreeMap<String,Hit>>,mask_required:bool,
}
#[derive(Clone)]
struct Held{native:RibbonSourceNative,hit:Hit,point:[f32;2],mods:u32,applied:Option<RibbonSourceApplied>}
#[derive(Clone)]
struct Captured{proof:RibbonSourceInputProof,action:Action,key:String}
#[derive(Default)]
pub(super) struct Ui{
    native:Option<RibbonSourceNative>,
    frame:u64,
    drawn:Option<Drawn>,
    held:Option<Held>,
    captured:VecDeque<Captured>,
    declarations:[Vec<Mount>;3],
    retiring:[Option<RibbonSourceNative>;2],
    faulted:bool,
}
impl Ui{
    pub(super) fn retire(&mut self){self.drawn=None;self.held=None;self.captured.clear();}
    pub(super) fn native(&mut self,native:Option<RibbonSourceNative>){
        let old=self.native;self.native=native;
        if native.is_some()&&!self.retirement_pending(){self.faulted=false;}
        // A different meaningful arrival retires possible captures but can
        // retain exact Drawn geometry until the next real frame. Focus/binding/
        // viewport incarnation changes retire actual presentation completely.
        let structural=old.map(|n|(n.receiver,n.session,n.binding,n.viewport,n.activation))!=native.map(|n|(n.receiver,n.session,n.binding,n.viewport,n.activation));
        if structural{self.retire();self.frame=0}
        else if old!=native{self.held=None;self.captured.clear();}
    }
    pub(super) fn note_attempt(&mut self,native:RibbonSourceNative){
        if self.retiring.iter().any(|n|*n==Some(native)){return;}
        if let Some(slot)=self.retiring.iter_mut().find(|n|n.is_none()){*slot=Some(native);}
        else{self.faulted=true;} // fail closed; never evict an older known scope
    }
    pub(super) fn retirement_pending(&self)->bool{self.retiring.iter().any(Option::is_some)}
    pub(super) fn faulted(&self)->bool{self.faulted}
    // A paint/passive event must not repeatedly retry source quarantine.
    // Only trusted meaningful input/lifecycle may reauthorize, and never
    // while exact retirement identities are still owed.
    pub(super) fn may_sync(&self,reauth:bool)->bool{
        !self.retirement_pending()&&(!self.faulted||reauth)
    }
    pub(super) fn quarantine_local(&mut self){self.retire();self.faulted=true;}
    /// Clear local held/captured/native authority FIRST. Retry at most the two
    /// exact identities actually attempted, never a newly queried/rebased scope.
    pub(super) fn revoke_native(&mut self,mut retire:impl FnMut(RibbonSourceNative)->Result<(),crate::Code>)->Result<(),crate::Code>{
        if let Some(old)=self.native{self.note_attempt(old);}
        self.retire();self.native(None);
        if !self.retirement_pending(){self.faulted=false;return Ok(());}
        let mut last=crate::STALE;
        for known in self.retiring.into_iter().flatten(){
            match retire(known){
                Ok(())=>{self.retiring=[None;2];self.faulted=false;return Ok(());}
                Err(e)=>last=e,
            }
        }
        self.faulted=true;Err(last)
    }
    pub(super) fn current(&self)->Option<RibbonSourceNative>{self.native}
    // Feature adapters update their exact prepared/mounted declaration set
    // outside the immutable view. Close and toggle share one MultiSelect
    // occurrence (do not publish duplicate base markers).
    pub(super) fn set_mounts(&mut self,kind:RibbonSourceKind,mounts:Vec<Mount>){
        let feature=match kind{RibbonSourceKind::Date=>0,RibbonSourceKind::SearchSubmit=>1,
            RibbonSourceKind::MultiSelectClose|RibbonSourceKind::MultiSelectToggle=>2};
        self.declarations[feature]=mounts;
    }
    pub(super) fn has_mounts(&self)->bool{self.declarations.iter().any(|v|!v.is_empty())}
    fn declarations(&self)->Vec<Mount>{self.declarations.iter().flatten().cloned().collect()}
    fn push(&mut self,c:Captured){
        if self.captured.len()==MAX_CAPTURED{self.captured.pop_front();}
        self.captured.push_back(c)
    }
}
fn finite_rect(r:[f32;4])->bool{r.iter().all(|v|v.is_finite())&&r[2]>0.&&r[3]>0.}
/// Compare the actual represented clip EDGES, not the reconstructed
/// visible xywh width (f32 right-left may differ from authored width by
/// one ULP even when the entire drawn panel is visible). No epsilon.
fn exact_full_edges(rect:[f32;4],edges:[f32;4])->bool{
    let [x,y,w,h]=rect;
    let full=[x,y,x+w,y+h];
    finite_rect(rect)&&full.iter().all(|v|v.is_finite())&&
        full[2]>full[0]&&full[3]>full[1]&&edges==full
}
/// Only marked dialog panels use this exact pinned RuntimeCore clip witness.
/// ElementInfo was read from the current actual Drawn. Resolve its canonical
/// live path to the same node, exclude flight/reveal/exit, and independently
/// require its reported visible xywh to match the actual clipped edges.
/// An actually clipped distinct edge is rejected, however small.
pub(super) fn exact_full_dialog<S:'static>(rt:&rune::Runtime<S>,e:&rune::ElementInfo)->bool{
    use rune::runtime::motion::launches::VisibleRect;
    if e.role!="dialog"||e.exiting||e.flying||e.revealing||!finite_rect(e.rect){return false;}
    let Some(node)=rt.core().node(&e.path) else{return false;};
    if node.path.as_str()!=e.path{return false;}
    let VisibleRect::Rect(edges)=rt.core().visible_node_rect(node.id) else{return false;};
    exact_full_edges(e.rect,edges)&&e.visible==[edges[0],edges[1],edges[2]-edges[0],edges[3]-edges[1]]
}
fn contains(r:[f32;4],p:[f32;2])->bool{
    finite_rect(r)&&p.iter().all(|v|v.is_finite())&&p[0]>=r[0]&&p[1]>=r[1]&&p[0]<r[0]+r[2]&&p[1]<r[1]+r[3]
}
fn same_native_geometry(a:RibbonSourceNative,b:RibbonSourceNative)->bool{
    a.receiver==b.receiver&&a.session==b.session&&a.binding==b.binding&&a.viewport==b.viewport&&a.activation==b.activation
}
struct Elements<'a>{by_key:BTreeMap<&'a str,Option<&'a rune::ElementInfo>>}
impl<'a> Elements<'a>{
    fn new(elements:&'a[rune::ElementInfo])->Self{
        let mut by_key=BTreeMap::new();
        for e in elements.iter().filter(|e|!e.exiting){
            let Some(key)=e.key.as_deref()else{continue;};
            by_key.entry(key).and_modify(|v|*v=None).or_insert(Some(e));
        }
        Self{by_key}
    }
    fn contains_key(&self,key:&str)->bool{self.by_key.contains_key(key)}
    fn resolve(&self,rt:&rune::Runtime<WindowState>,key:&str,role:Option<&str>,mark:Option<&str>,interactive:bool,full:bool)->Option<&'a rune::ElementInfo>{
        let e=self.by_key.get(key).copied().flatten()?;
        if !role.map_or(true,|r|e.role==r)||!mark.map_or(true,|m|e.test_id.as_deref()==Some(m))||
            interactive&&(e.inert||e.disabled)||!finite_rect(e.visible){return None;}
        if full&&(if role==Some("dialog"){!exact_full_dialog(rt,e)}else{e.visible!=e.rect}){return None;}
        let (rect,opacity)=rt.presented(key)?;
        (rect==e.rect&&opacity>0.&&e.layer_opacity>0.).then_some(e)
    }
}
fn charge_metadata(total:&mut usize,mount:&Mount,key:&str,path:&str,detail:&str)->bool{
    let next=[mount.target.len(),mount.id.len(),key.len(),path.len(),detail.len()]
        .into_iter().try_fold(*total,usize::checked_add);
    let Some(next)=next.filter(|&n|n<=MAX_SOURCE_EXPOSURE_BYTES)else{return false;};
    *total=next;true
}

/// Called after actual successful native Drawn, never preview/layout-only. The
/// declarations are generated from exact live mounted feature slots, not
/// inferred from authored keys, captions or mutable current menu indexes.
fn invalidate_drawn(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative) {
    // Exact native only: an old failed frame cannot clear a replacement.
    let prior=rt.state.ribbon_source_input.frame;
    let _=rt.state.client.ribbon_source_retire_presentation(native,prior);
    rt.state.ribbon_source_input.retire();
}
pub(super) fn after_drawn(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative,geometry:Option<RibbonSourceGeometry>,mask_required:bool){
    if rt.state.ribbon_source_input.current()!=Some(native){return;}
    // A geometry-enabled native child is NEVER a full-surface fallback when
    // the actual popup/mask geometry is pending, invalid, or unavailable.
    if mask_required!=geometry.is_some(){invalidate_drawn(rt,native);return;}
    super::ribbon::dates::sync_mounts(&mut rt.state);
    let Some(frame)=rt.state.ribbon_source_input.frame.checked_add(1)else{invalidate_drawn(rt,native);return};
    // Include base exposures in the aggregate bound before cloning the
    // declarations into this frame's immutable source-proof scan.
    if rt.state.ribbon_source_input.declarations.iter().flatten()
        .try_fold(0usize,|n,d|n.checked_add(1)?.checked_add(d.portals.len())?.checked_add(d.anchors.len()))
        .is_none_or(|n|n>MAX_ANCHORS)||rt.state.ribbon_source_input.declarations.iter().flatten()
        .try_fold(0usize,|n,d|n.checked_add(d.metadata_bytes()?))
        .is_none_or(|n|n>MAX_SOURCE_EXPOSURE_BYTES){invalidate_drawn(rt,native);return;}
    let declarations=rt.state.ribbon_source_input.declarations();
    let elems=rt.elements();let index=Elements::new(&elems);let mut hits=BTreeMap::new();let mut exposures=BTreeMap::new();
    let mut metadata=0usize;
    let mut continuation=None;
    for mount in declarations{
        let Some(base_el)=index.resolve(rt,&mount.base_key,None,Some(&mount.marker),false,false)else{continue};
        if !charge_metadata(&mut metadata,&mount,&mount.base_key,&base_el.path,""){invalidate_drawn(rt,native);return;}
        let base=mount.exposure(frame,0,false,mount.base_key.clone(),base_el.path.clone(),RibbonSourceAnchor::Base,String::new(),base_el.visible,0,None);
        let base_key=(base.target.clone(),base.id.clone(),base.occurrence,base.portal,base.anchor.clone());
        if exposures.insert(base_key,base.clone()).is_some(){invalidate_drawn(rt,native);return;}
        if let Some(c)=mount.continuation{
            // The worker independently checks that exactly its current receipt
            // owns this explicit masking/retraction continuation.
            if continuation.replace(c).is_some(){invalidate_drawn(rt,native);return;}
        }
        let closed=mount.continuation.filter(|c|c.mode==SourceContinuationMode::TerminalPortalClosed);
        if let Some(c)=closed{
            let Some(old)=mount.retiring_portal.as_ref().filter(|old|old.token==c.original_portal)else{invalidate_drawn(rt,native);return;};
            // Never infer a close from zero enabled rows. Inspect the exact
            // retired marked panel and the complete current native geometry.
            if index.contains_key(&old.key)||
                geometry.as_ref().is_none_or(|g|g.parts.iter().any(|part|part.key==old.key||part.marker==old.marker)){
                invalidate_drawn(rt,native);return;
            }
        }else if mount.retiring_portal.is_some(){invalidate_drawn(rt,native);return;}
        let mut panels=BTreeMap::new();
        for panel in &mount.portals{
            let Some(root)=panel.geometry_token else{invalidate_drawn(rt,native);return;};
            let role=match panel.role{"menu"=>RibbonSourcePanelRole::Menu,"dialog"=>RibbonSourcePanelRole::Dialog,_=>{invalidate_drawn(rt,native);return;}};
            let Some(g)=geometry.as_ref().filter(|g|g.fence.session==native.session&&u64::from(g.fence.binding)==native.binding&&
                g.fence.viewport==native.viewport&&g.fence.popup==root&&g.fence.frame!=0&&
                g.parts.iter().any(|part|part.key==panel.key&&part.marker==panel.marker&&part.role==role))else{
                invalidate_drawn(rt,native);return;
            };
            let _=g;
            let Some(e)=index.resolve(rt,&panel.key,Some(panel.role),Some(&panel.marker),false,true)else{
                invalidate_drawn(rt,native);return;
            };
            if !charge_metadata(&mut metadata,&mount,&panel.key,&e.path,&panel.marker){invalidate_drawn(rt,native);return;}
            let exposure=mount.exposure(frame,panel.token,false,panel.key.clone(),e.path.clone(),RibbonSourceAnchor::Portal,panel.marker.clone(),if role==RibbonSourcePanelRole::Dialog{e.rect}else{e.visible},root,Some(role));
            let key=(exposure.target.clone(),exposure.id.clone(),exposure.occurrence,exposure.portal,exposure.anchor.clone());
            if panels.insert(panel.token,(panel,exposure.clone())).is_some()||exposures.insert(key,exposure).is_some(){
                invalidate_drawn(rt,native);return;
            }
        }
        for a in &mount.anchors {
            let (portal,root,owned_panel)=if let Some(p)=&a.portal{
                let Some((installed,proof))=panels.get(&p.token).filter(|(installed,_)|*installed==p)else{
                    invalidate_drawn(rt,native);return;
                };
                let _=installed;
                (p.token,p.geometry_token.unwrap(),Some(proof.clone()))
            }else{(0,0,None)};
            if let Some(e)=index.resolve(rt,&a.key,Some(a.role),None,false,false){
                // Do not synthesize inertness from a renderer's requested
                // pending mode. Only actual rendered disabled/inert bits
                // attest the exact pending mask to the authoritative worker.
                let interactive=!e.inert&&!e.disabled;
                let detail=a.action.detail();
                if !charge_metadata(&mut metadata,&mount,&a.key,&e.path,&detail){invalidate_drawn(rt,native);return;}
                let exposure=mount.exposure(frame,portal,interactive,a.key.clone(),e.path.clone(),a.action.anchor_kind(),detail,e.visible,root,None);
                let key=(exposure.target.clone(),exposure.id.clone(),exposure.occurrence,portal,exposure.anchor.clone());
                if exposures.insert(key,exposure.clone()).is_some()||hits.contains_key(&a.key) {
                    invalidate_drawn(rt,native);return;
                }
                if interactive{
                    hits.insert(a.key.clone(),Hit{key:a.key.clone(),action:a.action.clone(),rect:e.visible,exposure,base:base.clone(),panel:owned_panel});
                }
            }
        }
    }
    if rt.state.client.ribbon_source_presented(native,frame,exposures.into_values().collect(),geometry,continuation).is_err(){
        invalidate_drawn(rt,native);return;
    }
    let u=&mut rt.state.ribbon_source_input;
    // An actual incompatible intermediate Drawn is irreversible even if its
    // geometry/portal returns by the later Up. Never carry captures through a
    // new actual frame: callbacks consume them before that frame is presented.
    if u.held.as_ref().is_some_and(|held|held.native!=native||
        !hits.get(&held.hit.key).is_some_and(|next|same_hit(&held.hit,next))){
        u.held=None;
    }
    u.captured.clear();
    u.frame=frame;u.drawn=Some(Drawn{native,frame,hits:Arc::new(hits),mask_required});
}
fn hit_at(rt:&rune::Runtime<WindowState>,d:&Drawn,p:[f32;2])->Option<Hit>{
    let picked=rt.element_at_with(p[0],p[1],rune::Pick::new().interactive(true))?;
    let hit=d.hits.get(picked.key.as_deref()?)?;
    contains(hit.rect,p).then_some(hit.clone())
}
fn same_hit(a:&Hit,b:&Hit)->bool{
    a.key==b.key&&a.action==b.action&&a.rect==b.rect&&a.exposure.same_anchor(&b.exposure)&&
    a.base.same_anchor(&b.base)&&match (&a.panel,&b.panel){
        (None,None)=>true,(Some(a),Some(b))=>a.same_anchor(b),_=>false,
    }
}
/// Native meaningful boundary includes actual action/denied newer action.
/// Modifier-only, lock-only, passive pose/leave and matching physical release
/// do not advance the receipt arrival. IME commitment/preedit are boundaries;
/// Search's explicitly validated draft continuation uses its distinct receipt.
pub(super) fn meaningful(kind:u32,text:&str)->bool{
    matches!(kind,2|5|6|9|10|11)||kind==7&&!matches!(text,"Shift"|"Control"|"Alt"|"Meta"|"CapsLock"|"NumLock"|"ScrollLock")
}
/// Called by actual V2 dispatch after worker's trusted native arrival update,
/// immediately before handing the native event to the runtime.
pub(super) fn input(rt:&mut rune::Runtime<WindowState>,tag:u64,kind:u32,p:[f32;2],origin:u32,button:u32,captured:bool,mods:u32,text:&str){
    if rt.state.ribbon_source_input.faulted(){return;}
    let Some(d)=rt.state.ribbon_source_input.drawn.clone()else{return};
    let Some(native)=rt.state.ribbon_source_input.current()else{return};
    if !same_native_geometry(d.native,native){return}
    let hit=if matches!(kind,1|2|3){hit_at(rt,&d,p)}else{None};
    let focused=if kind==7{rt.presented_focus_key().and_then(|key|d.hits.get(key)).cloned()}else{None};
    let needs_mask=match kind{2|3=>hit.is_some(),7=>focused.is_some(),_=>false}&&d.mask_required;
    let applied=if needs_mask{
        let Ok(Some(ack))=rt.state.client.ribbon_source_applied_for_input(native)else{
            rt.state.ribbon_source_input.held=None;return;
        };
        Some(ack)
    }else{None};
    let u=&mut rt.state.ribbon_source_input;
    match kind{
        1=>{if let Some(h)=&u.held{if !captured||(p[0]-h.point[0]).abs()>4.||(p[1]-h.point[1]).abs()>4.||h.mods!=mods{u.held=None}}}
        4|5=>{u.held=None;}
        2 if origin==1&&button==1=>{
            u.held=hit.filter(|h|h.action.pointer_action(mods).is_some()).map(|hit|Held{native,hit,point:p,mods,applied});
        }
        3 if origin==1&&button==1=>{
            let held=u.held.take();
            if let(Some(old),Some(hit))=(held,hit){
                if captured&&old.native==native&&same_hit(&old.hit,&hit)&&
                    (p[0]-old.point[0]).abs()<=4.&&(p[1]-old.point[1]).abs()<=4.&&old.mods==mods&&old.applied==applied{
                    let Some(action)=hit.action.pointer_action(mods)else{return};
                    let proof=RibbonSourceInputProof{native,exposure:hit.exposure,input_tag:tag,kind:action.kind(),applied,base:hit.base,panel:hit.panel};
                    u.push(Captured{proof,action,key:hit.key});
                }
            }
        }
        7 if origin==3&&mods&16==0=>{
            if let Some(hit)=focused{
                let shift=mods&1!=0;
                if mods&0b1110!=0{return}
                let action=match hit.action{
                    Action::DateEnter if text=="Enter"&&!shift=>Action::DateEnter,
                    Action::DateDay(v) if matches!(text,"Enter"|"Space")&&!shift=>Action::DateDay(v),
                    Action::DateToday if matches!(text,"Enter"|"Space")&&!shift=>Action::DateToday,
                    Action::SearchEnter{shift:allow} if text=="Enter"&&(!shift||allow)=>Action::SearchEnter{shift},
                    Action::SearchGlyph if matches!(text,"Enter"|"Space")&&!shift=>Action::SearchGlyph,
                    Action::MultiToggle{key,shift:allow} if text=="Space"&&(!shift||allow)=>Action::MultiToggle{key,shift},
                    _=>return,
                };
                u.push(Captured{proof:RibbonSourceInputProof{native,exposure:hit.exposure,input_tag:tag,kind:action.kind(),applied,base:hit.base,panel:hit.panel},action,key:hit.key});
            }
        }
        _=>{}
    }
}
fn take(s:&mut WindowState,occurrence:u64,action:Action,key_matches:impl FnOnce(&str)->bool)->Option<RibbonSourceInputProof>{
    let tag=rune_host::input::time::owner_tag()?;
    let u=&mut s.ribbon_source_input;
    let i=u.captured.iter().position(|c|c.proof.input_tag==tag)?;
    let c=u.captured.get(i)?;
    if c.proof.exposure.occurrence!=occurrence||c.action!=action||!key_matches(&c.key){return None;}
    let c=u.captured.remove(i)?;
    let d=u.drawn.as_ref()?;
    if u.native!=Some(c.proof.native)||!same_native_geometry(d.native,c.proof.native)||d.frame!=c.proof.exposure.frame{return None;}
    Some(c.proof)
}
pub(super) fn take_date_field(s:&mut WindowState,key:&str,occurrence:u64,tx:&rune::Tx)->Option<RibbonSourceInputProof>{
    let focused=tx.focused()?.to_owned();
    take(s,occurrence,Action::DateEnter,|actual|actual.starts_with(&format!("{key}-"))&&focused.split('/').any(|part|part==actual))
}
pub(super) fn take_date_calendar(s:&mut WindowState,key:&str,portal:u64,occurrence:u64,value:DateValue,today:bool,_tx:&rune::Tx)->Option<RibbonSourceInputProof>{
    let expected=if today{format!("{key}-today")}else{format!("{key}-day-{value}")};
    let proof=take(s,occurrence,if today{Action::DateToday}else{Action::DateDay(value)},|actual|actual==expected)?;
    (proof.exposure.portal==portal).then_some(proof)
}
pub(super) fn take_search(s:&mut WindowState,key:&str,occurrence:u64,glyph:bool,shift:bool)->Option<RibbonSourceInputProof>{
    take(s,occurrence,if glyph{Action::SearchGlyph}else{Action::SearchEnter{shift}},|actual|actual==key)
}

pub(super) fn take_multi_toggle(s:&mut WindowState,anchor:&str,occurrence:u64,item:&str,portal:u64,shift:bool)->Option<RibbonSourceInputProof>{
    let proof=take(s,occurrence,Action::MultiToggle{key:item.to_owned(),shift},|actual|actual==anchor)?;
    (proof.exposure.portal==portal).then_some(proof)
}

#[cfg(test)]
#[path="gui_source_input_tests.rs"]
mod tests;
