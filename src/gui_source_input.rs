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
    EditorText{model_id:u64,focus_epoch:u64},
}
impl Action{
    fn kind(&self)->RibbonSourceKind{match self{
        Self::DateEnter|Self::DateDay(_)|Self::DateToday=>RibbonSourceKind::Date,
        Self::SearchEnter{..}|Self::SearchGlyph=>RibbonSourceKind::SearchSubmit,
        Self::MultiClose{..}=>RibbonSourceKind::MultiSelectClose,
        Self::MultiToggle{..}=>RibbonSourceKind::MultiSelectToggle,
        Self::EditorText{..}=>RibbonSourceKind::EditorDraft,
    }}
    fn anchor_kind(&self)->RibbonSourceAnchor{match self{
        Self::DateEnter=>RibbonSourceAnchor::DateEnter,Self::DateDay(_)=>RibbonSourceAnchor::DateDay,
        Self::DateToday=>RibbonSourceAnchor::DateToday,Self::SearchEnter{..}=>RibbonSourceAnchor::SearchEnter,
        Self::SearchGlyph=>RibbonSourceAnchor::SearchGlyph,Self::MultiClose{..}=>RibbonSourceAnchor::MultiClose,
        Self::MultiToggle{..}=>RibbonSourceAnchor::MultiToggle,
        Self::EditorText{..}=>RibbonSourceAnchor::EditorText,
    }}
    fn detail(&self)->String{match self{
        Self::DateDay(v)=>v.to_string(),Self::SearchEnter{shift}=>shift.to_string(),
        Self::MultiClose{cause}=>cause.to_string(),Self::MultiToggle{key,..}=>key.clone(),
        Self::EditorText{model_id,focus_epoch}=>format!("{model_id}:{focus_epoch}"),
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
            if matches!(a.action,Action::EditorText{..}){n=n.checked_add(41)?;}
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
fn owner_editor_key(s:&WindowState,name:&str)->String{
    format!("{}-owned-editor",super::view::node_key(s.snapshot.stamp,name))
}
pub(super) fn settle_owner_editor_terminal(s:&mut WindowState){
    if let Some(t)=s.snapshot.ribbon_source_terminal.as_ref().filter(|t|t.receipt.kind==RibbonSourceKind::EditorDraft){
        for f in s.fields.values_mut(){
            if f.owner_pending==Some(t.receipt){f.owner_pending=None;}
        }
        let _=s.client.ribbon_source_terminal_ack(t.receipt);
    }
}
pub(super) fn sync_owner_editor_mounts(s:&mut WindowState){
    if !s.has_owner_editor{s.ribbon_source_input.set_mounts(RibbonSourceKind::EditorDraft,Vec::new());return;}
    let mounts=s.fields.iter().filter_map(|(name,field)|{
        let link=field.owner.as_ref()?;
        if link.retired||!link.field().editable||field.owner_focus_epoch==0{return None;}
        Some(Mount{base_key:super::view::node_key(s.snapshot.stamp,name),marker:marker(link.field().occurrence),
            target:name.clone(),id:name.clone(),generation:link.group.generation,revision:link.group.revision,
            occurrence:link.field().occurrence,anchors:vec![Anchor{key:owner_editor_key(s,name),role:"textbox",
                action:Action::EditorText{model_id:field.editor.model_id(),focus_epoch:field.owner_focus_epoch},portal:None}],
            continuation:None,portals:Vec::new(),retiring_portal:None})
    }).collect();
    s.ribbon_source_input.set_mounts(RibbonSourceKind::EditorDraft,mounts);
}
pub(super) fn owner_editor_focus(s:&mut WindowState,name:&str,expected:&crate::owner_editor::Link,model_id:u64,focused:bool){
    let Some(f)=s.fields.get_mut(name)else{return;};
    if f.editor.model_id()!=model_id||!f.owner.as_ref().is_some_and(|l|l.same_source(expected))||f.editor.focused==focused{return;}
    f.editor.focused=focused;
    if f.owner_focus_epoch!=0{f.owner_focus_epoch=f.owner_focus_epoch.checked_add(1).unwrap_or(0);}
    // Actual Rune focus transition (including same-host away/back) revokes
    // prior business proof immediately, not merely after a future paint.
    let client=s.client.clone();
    retire_editor_focus_scope(&mut s.ribbon_source_input,|native,frame|client.ribbon_source_retire_presentation(native,frame));
    sync_owner_editor_mounts(s);
}

// Clear local proof BEFORE attempting exactly-known actor retirement. An
// unavailable/stale transport never leaves a consumable local witness;
// quarantine the exact old native incarnation for bounded existing retry.
fn retire_editor_focus_scope(u:&mut Ui,mut retire:impl FnMut(RibbonSourceNative,u64)->Result<(),crate::Code>){
    let old=u.current().map(|n|(n,u.frame));u.retire();
    if let Some((native,frame))=old{
        if retire(native,frame).is_err(){u.note_attempt(native);u.native(None);u.quarantine_local();}
    }
}

/// One-use private actual GUI proof for the later exact source Consume,
/// never manufactured by a raw receipt/owner-supplied number. Non-Clone.
#[cfg(any(windows,target_os="linux"))]
pub(crate) struct EditorConsumeWitness{
    receipt:crate::host::RibbonSourceReceipt,native:RibbonSourceNative,exposure:RibbonSourceExposure,base:RibbonSourceExposure,
}
#[cfg(any(windows,target_os="linux"))]
impl EditorConsumeWitness{
    pub(crate) fn into_parts(self)->(crate::host::RibbonSourceReceipt,RibbonSourceNative,RibbonSourceExposure,RibbonSourceExposure){
        (self.receipt,self.native,self.exposure,self.base)
    }
}
#[cfg(any(windows,target_os="linux"))]
pub(super) fn owner_editor_consume_witness(rt:&rune::Runtime<WindowState>,receipt:crate::host::RibbonSourceReceipt)->Option<EditorConsumeWitness>{
    if receipt.kind!=RibbonSourceKind::EditorDraft{return None;}
    let u=&rt.state.ribbon_source_input;
    if u.faulted()||u.retirement_pending(){return None;}
    let drawn=u.drawn.as_ref()?;
    let native=u.current()?;
    if drawn.mask_required||!same_native_geometry(drawn.native,native){return None;}
    let key=rt.presented_focus_key()?;
    let hit=drawn.hits.get(key)?;
    if !matches!(hit.action,Action::EditorText{..})||hit.exposure.portal!=0||hit.exposure.frame!=drawn.frame{return None;}
    let f=rt.state.fields.get(&hit.exposure.target)?;
    let l=f.owner.as_ref()?;
    if l.retired||!l.field().editable||!f.editor.focused||f.owner_focus_epoch==0||f.owner_pending!=Some(receipt)||
        !l.matches(hit.exposure.generation,hit.exposure.revision,hit.exposure.occurrence)||
        hit.action!=(Action::EditorText{model_id:f.editor.model_id(),focus_epoch:f.owner_focus_epoch}){return None;}
    // Pending may be actual read-only or the last exact live painted
    // editable field before its queued repaint. Its authoritative text and
    // both retained native-model selection offsets must still agree.
    let i=rt.core().focused_input()?;
    if i.edit.model_id()!=f.editor.model_id()||i.edit.text!=f.editor.text||
        i.edit.anchor!=f.editor.anchor||i.edit.focus!=f.editor.focus||i.edit.is_composing(){return None;}
    Some(EditorConsumeWitness{receipt,native,exposure:hit.exposure.clone(),base:hit.base.clone()})
}

/// Actual retained focus and rendered model readback for the neutral source
/// comparator. No pending receipt or source authority, no new capture.
pub(super) fn owner_editor_presented(rt:&rune::Runtime<WindowState>,name:&str,g:&crate::owner_editor::Group)->Option<crate::owner_editor::Presented>{
    let u=&rt.state.ribbon_source_input;
    if u.faulted()||u.retirement_pending(){return None;}
    let drawn=u.drawn.as_ref()?;let native=u.current()?;
    if drawn.mask_required||!same_native_geometry(drawn.native,native){return None;}
    let key=rt.presented_focus_key()?;let hit=drawn.hits.get(key)?;
    if hit.exposure.target!=name||hit.exposure.portal!=0||hit.exposure.frame!=drawn.frame||!hit.exposure.interactive{return None;}
    let f=rt.state.fields.get(name)?;let l=f.owner.as_ref()?;
    if l.retired||!l.field().editable||l.group.as_ref()!=g||f.owner_pending.is_some()||
       !f.editor.focused||f.owner_focus_epoch==0||!l.matches(hit.exposure.generation,hit.exposure.revision,hit.exposure.occurrence)||
       hit.action!=(Action::EditorText{model_id:f.editor.model_id(),focus_epoch:f.owner_focus_epoch}){return None;}
    let i=rt.core().focused_input()?;
    if i.edit.model_id()!=f.editor.model_id()||i.edit.text!=f.editor.text||
       i.edit.anchor!=f.editor.anchor||i.edit.focus!=f.editor.focus||i.edit.is_composing(){return None;}
    let selection=crate::owner_editor::actual_selection(&i.edit)?;
    if i.edit.text!=l.field().display||Some(selection)!=l.field().selection{return None;}
    let ime=rt.ime_text()?;
    if ime.start!=0||ime.text!=i.edit.text||ime.selection!=(i.edit.anchor..i.edit.focus){return None;}
    Some(crate::owner_editor::Presented{session:native.session,binding:native.binding,viewport:native.viewport,frame:drawn.frame,
        generation:g.generation,revision:g.revision,occurrence:l.field().occurrence,focus_epoch:f.owner_focus_epoch,
        text:i.edit.text.clone(),selection})
}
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
    declarations:[Vec<Mount>;4],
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
            RibbonSourceKind::MultiSelectClose|RibbonSourceKind::MultiSelectToggle=>2,RibbonSourceKind::EditorDraft=>3};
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
    if !sync_drawn_mounts(rt,native,geometry.is_some(),mask_required){return;}
    collect_synced_drawn(rt,native,geometry,mask_required);
}
fn sync_drawn_mounts(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative,geometry_present:bool,mask_required:bool)->bool{
    if rt.state.ribbon_source_input.current()!=Some(native){return false;}
    // A geometry-enabled native child is NEVER a full-surface fallback when
    // the actual popup/mask geometry is pending, invalid, or unavailable.
    if mask_required!=geometry_present{invalidate_drawn(rt,native);return false;}
    super::ribbon::dates::sync_mounts(&mut rt.state);
    super::ribbon::searches::sync_mounts(&mut rt.state);
    if mask_required{rt.state.ribbon_source_input.set_mounts(RibbonSourceKind::EditorDraft,Vec::new());}
    else{sync_owner_editor_mounts(&mut rt.state);}
    true
}
// Production enters here only after its exact mounted-feature sync above.
fn collect_synced_drawn(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative,geometry:Option<RibbonSourceGeometry>,mask_required:bool){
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
    #[cfg(test)]
    let search_test=rt.state.ribbon_source_input.declarations.iter().flatten().any(|m|m.anchors.iter().any(|a|a.action.kind()==RibbonSourceKind::SearchSubmit));
    #[cfg(test)]
    if search_test {eprintln!("SEARCH-DIAG Drawn frame={} hits={:?} exposure_count={} mask={}",frame,hits.values().filter(|h|h.action.kind()==RibbonSourceKind::SearchSubmit).map(|h|(&h.key,&h.action,h.rect)).collect::<Vec<_>>(),exposures.len(),mask_required);}
    let presented=rt.state.client.ribbon_source_presented(native,frame,exposures.into_values().collect(),geometry,continuation);
    #[cfg(test)]
    if search_test {eprintln!("SEARCH-DIAG worker presented status={:?}",presented.as_ref().map(|_|()));}
    if presented.is_err(){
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
/// Truthful sibling visual exposures remain stable while an exact receipt
/// is pending. They cannot mint a new captured action until settlement.
/// The actual native arrival update runs first and still retires an older
/// unconsumed receipt on every newer meaningful edge.
fn deny_pending_capture(s:&mut WindowState)->bool{
    if !s.snapshot.ribbon_source_pending&&s.snapshot.ribbon_source_terminal.is_none(){return false;}
    s.ribbon_source_input.held=None;
    s.ribbon_source_input.captured.clear();
    true
}
/// Called by actual V2 dispatch after worker's trusted native arrival update,
/// immediately before handing the native event to the runtime.
pub(super) fn input(rt:&mut rune::Runtime<WindowState>,tag:u64,kind:u32,p:[f32;2],origin:u32,button:u32,captured:bool,mods:u32,text:&str){
    if rt.state.ribbon_source_input.faulted()||deny_pending_capture(&mut rt.state){return;}
    let Some(d)=rt.state.ribbon_source_input.drawn.clone()else{return};
    let Some(native)=rt.state.ribbon_source_input.current()else{return};
    if !same_native_geometry(d.native,native){return}
    let hit=if matches!(kind,1|2|3){hit_at(rt,&d,p)}else{None};
    let focused=if kind==7||kind==9&&origin==4{rt.presented_focus_key().and_then(|key|d.hits.get(key)).cloned()}else{None};
    let needs_mask=match kind{2|3=>hit.is_some(),7=>focused.is_some(),_=>false}&&d.mask_required;
    #[cfg(test)]
    let search_edge=kind==7&&text=="Enter"&&rt.state.ribbon_source_input.declarations.iter().flatten().any(|m|m.anchors.iter().any(|a|a.action.kind()==RibbonSourceKind::SearchSubmit));
    #[cfg(test)]
    if search_edge {eprintln!("SEARCH-DIAG native input tag={} mods={} origin={} focus={:?} hit={:?} mask={} drawn={} arrival={}",tag,mods,origin,rt.presented_focus_key(),focused.as_ref().map(|h|(&h.key,&h.action)),needs_mask,d.frame,native.arrival);}
    let applied=if needs_mask{
        let ack=rt.state.client.ribbon_source_applied_for_input(native);
        #[cfg(test)]
        if search_edge {eprintln!("SEARCH-DIAG mask ack status={:?}",ack.as_ref().map(|v|v.is_some()));}
        let Ok(Some(ack))=ack else{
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
        9 if origin==4&&!d.mask_required=>{
            if let Some(hit)=focused.filter(|h|matches!(h.action,Action::EditorText{..})){
                if native.arrival==tag&&tag!=0{
                    u.push(Captured{proof:RibbonSourceInputProof{native,exposure:hit.exposure,input_tag:tag,
                        kind:RibbonSourceKind::EditorDraft,applied:None,base:hit.base,panel:hit.panel},action:hit.action,key:hit.key});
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
    if deny_pending_capture(s){return None;}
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
/// Actual native V2 dispatcher calls here only after the common owner-tag
/// ingress and other native action boundaries. No caller-supplied tag.
/// true = an owned editor input was handled or deliberately denied, so never
/// send the same edge through legacy Kit/ordinary flush.
pub(super) fn owner_editor_input(rt:&mut rune::Runtime<WindowState>,kind:u32,origin:u32,text:&str)->bool{
    if !rt.state.has_owner_editor||!matches!(kind,7..=11){return false;}
    let key=rt.presented_focus_key().map(str::to_owned);
    let Some((name,key))=rt.state.fields.iter().find_map(|(name,f)|{
        f.owner.as_ref()?;
        let k=owner_editor_key(&rt.state,name);
        (key.as_deref()==Some(k.as_str())).then_some((name.clone(),k))
    })else{
        // Missing current actual focus is never permission to fall through
        // from a still-marked owned field into stock text/key handling.
        return key.is_none()&&rt.state.fields.values().any(|f|f.owner.is_some()&&f.editor.focused);
    };
    if kind==7||kind==8{
        // Tab traversal and bare modifier/lock state remain actual generic
        // focus/input lifecycle. All mutation/commit/history commands denied
        // in this intentionally limited first profile. Raw printable keys
        // are not text authority; actual kind9 native text event is separate.
        return !matches!(text,"Tab"|"Shift"|"Control"|"Alt"|"Meta"|"CapsLock"|"NumLock"|"ScrollLock");
    }
    if kind!=9||origin!=4{return true;}
    let Some(field)=rt.state.fields.get(&name)else{return true;};
    let Some(link)=field.owner.clone()else{return true;};
    let model_id=field.editor.model_id();let focus_epoch=field.owner_focus_epoch;
    let occurrence=link.field().occurrence;
    let action=Action::EditorText{model_id,focus_epoch};
    // The retained actual editable InputSpec and platform text/selection
    // must still agree with the current source-owned editor state. A short
    // IME window, unpresented focus, or unrelated input model is denial.
    let actual_matches=!link.retired&&field.owner_pending.is_none()&&field.editor.focused&&focus_epoch!=0&&rt.core().focused_input().is_some_and(|i|
        i.edit.model_id()==model_id&&i.edit.text==field.editor.text&&
        i.edit.anchor==field.editor.anchor&&i.edit.focus==field.editor.focus&&
        i.edit.input_budget()==field.editor.input_budget())&&
        rt.ime_text().is_some_and(|i|i.start==0&&i.text==field.editor.text&&
            i.selection==(field.editor.anchor.min(field.editor.focus)..field.editor.anchor.max(field.editor.focus)));
    let proposal=if actual_matches{link.candidate(&field.editor,model_id,text).ok().flatten()}else{None};
    let Some(proof)=take(&mut rt.state,occurrence,action,|actual|actual==key)else{return true;};
    let client=rt.state.client.clone();
    if let Some(proposal)=proposal{
        if let Ok(r)=client.owner_editor_offer(rt.state.snapshot.stamp,proof,text.to_owned(),proposal){
            if let Some(f)=rt.state.fields.get_mut(&name).filter(|f|f.editor.model_id()==model_id&&
                f.owner.as_ref().is_some_and(|l|l.same_source(&link))){f.owner_pending=Some(r);}
            rt.invalidate();
        }
    }else{client.discard_owner_editor_attempt(proof);}
    true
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
#[cfg(test)]
pub(super) fn test_no_capture(s:&WindowState)->bool{
    s.ribbon_source_input.held.is_none()&&s.ribbon_source_input.captured.is_empty()
}
#[cfg(test)]
pub(super) fn search_test_drawn_floor(s:&WindowState)->u64{s.ribbon_source_input.frame}
#[cfg(test)]
pub(super) fn search_test_masked_frame(s:&WindowState)->Option<u64>{
    let u=&s.ribbon_source_input;let d=u.drawn.as_ref()?;let n=u.current()?;
    (d.frame==u.frame&&same_native_geometry(d.native,n)&&d.mask_required&&
        d.hits.values().all(|h|h.action.kind()!=RibbonSourceKind::SearchSubmit)&&
        u.captured.iter().all(|c|c.action.kind()!=RibbonSourceKind::SearchSubmit)).then_some(d.frame)
}
#[cfg(test)]
pub(super) fn search_test_current_hit(rt:&rune::Runtime<WindowState>,key:&str,glyph:bool,floor:u64)->Option<u64>{
    let s=&rt.state;let u=&s.ribbon_source_input;
    if s.snapshot.ribbon_source_pending||s.snapshot.ribbon_source_terminal.is_some()||u.faulted()||
       rt.presented_focus_key()!=Some(key){return None;}
    let native=u.current()?;let d=u.drawn.as_ref().filter(|d|d.frame>floor&&same_native_geometry(d.native,native))?;
    let h=d.hits.get(key)?;
    let compatible=if glyph{h.action==Action::SearchGlyph}else{matches!(h.action,Action::SearchEnter{..})};
    (compatible&&h.exposure.frame==d.frame&&h.exposure.interactive&&h.key==key).then_some(d.frame)
}
#[cfg(test)]
pub(super) fn search_test_diagnostic(rt:&rune::Runtime<WindowState>,stage:&str){
    let u=&rt.state.ribbon_source_input;
    eprintln!("SEARCH-DIAG {} focus={:?} native={:?} local_frame={} faulted={} current_drawn={:?} captured={:?} declarations={}",stage,rt.presented_focus_key(),u.current().map(|n|(n.session,n.binding,n.viewport,n.activation,n.arrival)),u.frame,u.faulted(),u.drawn.as_ref().map(|d|(d.frame,d.hits.values().filter(|h|h.action.kind()==RibbonSourceKind::SearchSubmit).map(|h|(&h.key,&h.action,h.rect)).collect::<Vec<_>>())),u.captured.iter().map(|c|(&c.key,&c.action,c.proof.input_tag,c.proof.exposure.occurrence,c.proof.exposure.frame)).collect::<Vec<_>>(),u.declarations.iter().flatten().filter(|m|m.anchors.iter().any(|a|a.action.kind()==RibbonSourceKind::SearchSubmit)).count());
}
pub(super) fn take_search(s:&mut WindowState,key:&str,occurrence:u64,glyph:bool,shift:bool)->Option<RibbonSourceInputProof>{
    #[cfg(test)]
    {
        let u=&s.ribbon_source_input;
        eprintln!("SEARCH-DIAG take key={:?} occurrence={} glyph={} shift={} owner_tag={:?} drawn_frame={:?} captured={:?}",key,occurrence,glyph,shift,rune_host::input::time::owner_tag(),u.drawn.as_ref().map(|d|d.frame),u.captured.iter().map(|c|(&c.key,&c.action,c.proof.input_tag,c.proof.exposure.occurrence,c.proof.exposure.frame)).collect::<Vec<_>>());
    }
    take(s,occurrence,if glyph{Action::SearchGlyph}else{Action::SearchEnter{shift}},|actual|actual==key)
}

pub(super) fn take_multi_toggle(s:&mut WindowState,anchor:&str,occurrence:u64,item:&str,portal:u64,shift:bool)->Option<RibbonSourceInputProof>{
    let proof=take(s,occurrence,Action::MultiToggle{key:item.to_owned(),shift},|actual|actual==anchor)?;
    (proof.exposure.portal==portal).then_some(proof)
}

#[cfg(test)]
#[path="gui_source_input_tests.rs"]
mod tests;

#[cfg(test)]
mod editor_focus_fault_tests{
    use super::*;
    #[test]
    fn actual_focus_boundary_failure_revokes_local_witness_and_quarantines_exact_scope(){
        let n=RibbonSourceNative{receiver:1,session:2,binding:3,viewport:4,activation:5,arrival:6};
        let mut u=Ui::default();u.native(Some(n));u.frame=7;
        u.drawn=Some(Drawn{native:n,frame:7,hits:Arc::new(BTreeMap::new()),mask_required:false});
        let mut attempts=0;
        retire_editor_focus_scope(&mut u,|given,frame|{attempts+=1;assert_eq!(given,n);assert_eq!(frame,7);Err(crate::STALE)});
        assert_eq!(attempts,1);assert!(u.drawn.is_none()&&u.current().is_none()&&u.faulted()&&u.retirement_pending());
        assert!(!u.may_sync(false)&&!u.may_sync(true));
        u.revoke_native(|given|{assert_eq!(given,n);Ok(())}).unwrap();
        assert!(!u.retirement_pending()&&u.current().is_none()&&u.drawn.is_none());
    }
}
