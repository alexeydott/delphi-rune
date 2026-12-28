// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Source-owned read-only cell interaction. The host actor owns authority; the
//! UI thread supplies actual drawn hit/gesture observations. Never infer source
//! identity from cell ordinals, display text, or application database state.
use crate::{Code, BAD_ARGUMENT, BUSY, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL, WRONG_THREAD, UNSUPPORTED};
use crate::data_nav::owner::Version;
use serde::{Deserialize, Serialize};
use std::{collections::{HashMap,HashSet},sync::atomic::{AtomicU64,Ordering},thread::ThreadId,time::{Duration,Instant}};

const MAX_ROWS:usize=4096;
const MAX_COLUMNS:usize=64;
const MAX_KEY:usize=256;
const MAX_TABLES:usize=64;
// A void C callback cannot acknowledge delivery. An unclaimed offer has a
// bounded lifetime; an actively claimed command NEVER times out or retries.
const OFFER_LIFETIME:Duration=Duration::from_secs(2);
static RECEIPTS:AtomicU64=AtomicU64::new(1);
static CLAIMS:AtomicU64=AtomicU64::new(1);
fn next(source:&AtomicU64)->Result<u64,Code>{source.try_update(Ordering::Relaxed,Ordering::Relaxed,|n|n.checked_add(1)).map_err(|_|OUT_OF_RANGE)}
pub(crate) fn valid_key(s:&str)->bool{!s.trim().is_empty()&&s.len()<=MAX_KEY&&!s.chars().any(char::is_control)}

#[derive(Clone,Debug,PartialEq,Eq,Hash,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Cell { pub row:String, pub column:String }
impl Cell { pub(crate) fn valid(&self)->bool{valid_key(&self.row)&&valid_key(&self.column)} }
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Capabilities { pub press:bool,pub double:bool,pub enter:bool,pub copy:bool }
impl Capabilities { fn validate(self)->Result<Self,Code>{if self.double&&!self.press{Err(INVALID_SCHEMA)}else{Ok(self)}} }
/// Page identity is bounded and independent of source display strings. The
/// worker resolves indices only inside the current, exact data incarnation.
#[derive(Clone,Debug)]
pub(crate) struct Page { rows:HashMap<String,u32>,columns:HashMap<String,u32>,icon_actions:HashSet<(u32,u32)>,region_actions:HashSet<(u32,u32)>,header_filters:HashSet<u32> }
impl Page {
    pub(crate) fn new<'a>(rows:impl ExactSizeIterator<Item=&'a str>,columns:impl ExactSizeIterator<Item=&'a str>)->Result<Self,Code>{
        fn keys<'a>(iter:impl ExactSizeIterator<Item=&'a str>,max:usize)->Result<HashMap<String,u32>,Code>{
            if iter.len()>max{return Err(OUT_OF_RANGE)}let mut map=HashMap::with_capacity(iter.len());
            for (i,key) in iter.enumerate(){if !valid_key(key)||map.insert(key.to_owned(),i as u32).is_some(){return Err(INVALID_SCHEMA)}}Ok(map)
        }
        Ok(Self{rows:keys(rows,MAX_ROWS)?,columns:keys(columns,MAX_COLUMNS)?,icon_actions:HashSet::new(),region_actions:HashSet::new(),header_filters:HashSet::new()})
    }
    /// Complete stable icon-action membership is prevalidated with the immutable page.
    pub(crate) fn with_icon_actions(mut self,icons:impl Iterator<Item=Cell>)->Result<Self,Code>{
        for cell in icons{let index=self.index(&cell).ok_or(INVALID_SCHEMA)?;if self.region_actions.contains(&index)||!self.icon_actions.insert(index){return Err(INVALID_SCHEMA)}}
        Ok(self)
    }
    /// Distinct, complete source-authored leading-band membership. A cell
    /// cannot use both the existing icon action and a separate band.
    pub(crate) fn with_region_actions(mut self,regions:impl Iterator<Item=Cell>)->Result<Self,Code>{
        for cell in regions{let index=self.index(&cell).ok_or(INVALID_SCHEMA)?;if self.icon_actions.contains(&index)||!self.region_actions.insert(index){return Err(INVALID_SCHEMA)}}
        Ok(self)
    }
    pub(crate) fn with_header_filters(mut self,columns:impl Iterator<Item=String>)->Result<Self,Code>{
        for column in columns{let index=*self.columns.get(&column).ok_or(INVALID_SCHEMA)?;if !self.header_filters.insert(index){return Err(INVALID_SCHEMA)}}
        Ok(self)
    }
    fn index(&self,cell:&Cell)->Option<(u32,u32)>{Some((*self.rows.get(&cell.row)?,*self.columns.get(&cell.column)?))}
    fn selection(&self,active:&Option<Cell>)->Result<(),Code>{if active.as_ref().is_some_and(|c|self.index(c).is_none()){Err(INVALID_SCHEMA)}else{Ok(())}}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Stamp {
    pub generation:u64,pub revision:u64,pub data_epoch:u64,pub scope_epoch:u64,
    pub geometry_epoch:u64,pub attachment:u64,pub focus_epoch:u64,pub source_epoch:u64,
}
impl Stamp {
    pub(crate) fn version(self)->Version{Version{generation:self.generation,revision:self.revision}}
    fn same_incarnation(self,other:Self)->bool{Self{revision:other.revision,..self}==other}
}
/// Trusted internal native scope; never accepted through the public JSON API.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct NativeLease {
    pub session:u64,pub attachment:u64,pub scope_epoch:u64,pub geometry_epoch:u64,pub focus_epoch:u64,
    pub thread:ThreadId,pub interactive:bool,
}
impl NativeLease { fn valid(self)->bool{self.session!=0&&self.attachment!=0&&self.scope_epoch!=0&&self.geometry_epoch!=0&&self.focus_epoch!=0} }
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct View {
    pub stamp:Stamp,pub active:Option<Cell>,pub capabilities:Capabilities,
    pub interactive:bool,pub presented:bool,pub accepted_first:Option<u64>,pub pending:Option<u64>,pub busy:bool,
    /// Current actual header glyph Drawn membership, stable column order.
    /// Empty is omitted for legacy/no-glyph pages; never inferred from metadata.
    #[serde(skip_serializing_if="Vec::is_empty")] pub header_filter_presented:Vec<String>,
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Action { SelectCell,Press,ActivateDouble,ActivateEnter,Copy,PressIcon,PressRegion,OpenHeaderFilter }
impl Action { pub(crate) fn code(self)->u32{match self{Self::SelectCell=>1,Self::Press=>2,Self::ActivateDouble=>3,Self::ActivateEnter=>4,Self::Copy=>5,Self::PressIcon=>6,Self::PressRegion=>7,Self::OpenHeaderFilter=>8}} }
/// The GUI classifier identifies only actual native physical gesture classes.
/// The actor independently checks the accepted first pair before a double.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum Gesture { Select,Press{arm:bool},Double{first:u64},Enter,Copy,PressIcon,PressRegion }
impl Gesture {fn action(self)->Action{match self{Self::Select=>Action::SelectCell,Self::Press{..}=>Action::Press,Self::Double{..}=>Action::ActivateDouble,Self::Enter=>Action::ActivateEnter,Self::Copy=>Action::Copy,Self::PressIcon=>Action::PressIcon,Self::PressRegion=>Action::PressRegion}}}
/// Exact target type. Header view requests cannot name or select a source row.
#[derive(Clone,Debug,PartialEq,Eq)]
enum Target{Cell(Cell),Header(String)}
impl Target{
    fn cell(&self)->Option<&Cell>{match self{Self::Cell(c)=>Some(c),Self::Header(_)=>None}}
    fn column(&self)->&str{match self{Self::Cell(c)=>&c.column,Self::Header(c)=>c}}
    fn row(&self)->Option<&str>{self.cell().map(|c|c.row.as_str())}
}
#[derive(Clone,Debug)]
struct Receipt { serial:u64,stamp:Stamp,lease:NativeLease,target:Target,action:Action,arm:bool,offered_at:Instant }
#[derive(Serialize)]
struct ReceiptWire {serial:u64,#[serde(flatten)]stamp:Stamp}
#[derive(Serialize)]
struct ActionWire<'a>{op:Action,#[serde(skip_serializing_if="Option::is_none")]row:Option<&'a str>,column:&'a str}
#[derive(Serialize)]
struct OfferWire<'a>{receipt:ReceiptWire,action:ActionWire<'a>}
impl Receipt {
    fn expired(&self,now:Instant)->bool{now.checked_duration_since(self.offered_at).is_none_or(|age|age>=OFFER_LIFETIME)}
    fn json(&self)->Result<String,Code>{serde_json::to_string(&OfferWire{receipt:ReceiptWire{serial:self.serial,stamp:self.stamp},action:ActionWire{op:self.action,row:self.target.row(),column:self.target.column()}}).map_err(|_|INVALID_SCHEMA)}
}
#[derive(Clone,Debug)]
struct First { serial:u64,stamp:Stamp,lease:NativeLease,cell:Cell }
/// One actual second physical release, reserved before the first owner turn
/// completed. No callback exists for it until the exact first is accepted and
/// a fresh actual Drawn witnesses that same cell at the accepted revision.
struct Continuation { first:u64,stamp:Stamp,lease:NativeLease,cell:Cell,arrived:Instant }
#[derive(Default)]
struct Presented { stamp:Option<Stamp>,visible:HashSet<(u32,u32)>,icons:HashSet<(u32,u32)>,regions:HashSet<(u32,u32)>,header_filters:HashSet<u32> }
struct State {
    stamp:Stamp,page:Page,caps:Capabilities,active:Option<Cell>,lease:Option<NativeLease>,
    lease_floor:Option<NativeLease>,blocked_geometry:bool,source_uncertain:bool,header_only:bool,presented:Presented,pending:Option<Receipt>,busy:Option<u64>,first:Option<First>,continuation:Option<Continuation>,
}
impl State {
    fn view(&self)->View{
        let interactive=!self.header_only&&!self.blocked_geometry&&!self.source_uncertain&&self.lease.is_some_and(|l|l.interactive);
        let presented=!self.header_only&&self.presented.stamp==Some(self.stamp);
        let mut headers=Vec::new();
        if interactive&&presented&&!self.presented.header_filters.is_empty(){
            headers=self.page.columns.iter().filter(|(_,i)|self.presented.header_filters.contains(*i)).map(|(k,i)|(*i,k.as_str().to_owned())).collect::<Vec<_>>();
            headers.sort_by_key(|(i,_)|*i);
        }
        View{stamp:self.stamp,active:self.active.clone(),capabilities:self.caps,interactive,presented,
            accepted_first:self.first.as_ref().map(|f|f.serial),pending:self.pending.as_ref().map(|r|r.serial),busy:self.busy.is_some(),
            header_filter_presented:headers.into_iter().map(|(_,k)|k).collect()}
    }
    fn check_version(&self,expected:Version)->Result<(),Code>{if expected==self.stamp.version(){Ok(())}else{Err(STALE)}}
    fn retire(&mut self){self.presented=Presented::default();self.first=None;self.pending=None;self.continuation=None;}
    fn current(&self,r:&Receipt)->bool{
        if self.header_only||self.blocked_geometry||self.source_uncertain||self.stamp!=r.stamp||self.lease!=Some(r.lease)||!r.lease.interactive||self.presented.stamp!=Some(r.stamp){return false}
        match &r.target{
            Target::Header(c)=>r.action==Action::OpenHeaderFilter&&self.page.columns.get(c).is_some_and(|i|self.page.header_filters.contains(i)&&self.presented.header_filters.contains(i)),
            Target::Cell(c)=>r.action!=Action::OpenHeaderFilter&&self.page.index(c).is_some_and(|i|self.presented.visible.contains(&i)&&match r.action{Action::PressIcon=>self.page.icon_actions.contains(&i)&&self.presented.icons.contains(&i),Action::PressRegion=>self.page.region_actions.contains(&i)&&self.presented.regions.contains(&i),_=>true})
        }
    }
    fn render_stamp(&mut self,lease:NativeLease){self.stamp.scope_epoch=lease.scope_epoch;self.stamp.geometry_epoch=lease.geometry_epoch;self.stamp.attachment=lease.attachment;self.stamp.focus_epoch=lease.focus_epoch;}
    fn bump_revision(&mut self)->Result<(),Code>{self.stamp.revision=self.stamp.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;Ok(())}
}
struct Claim { table:String,receipt:Receipt,committed:bool,header_invalidated:bool }
/// A detached read-only page publication preflight. Borrowing the exact live
/// State prevents any claim/source mutation until the shared worker commits
/// the already prepared lane and Spec. Existing ReplaceData is unchanged.
pub(crate) struct PreparedBookWindow<'a>{state:&'a mut State,page:Page,active:Option<Cell>,view:View}
impl PreparedBookWindow<'_>{
    pub(crate) fn view(&self)->&View{&self.view}
    pub(crate) fn commit(self){
        self.state.stamp=self.view.stamp;self.state.page=self.page;self.state.active=self.active;
        self.state.retire();self.state.blocked_geometry=false;
    }
}

/// Header-only paired page preflight. Unlike raw ReplaceData this borrows the
/// exact live state until a no-fail actor-turn swap with the prepared header
/// projection and Spec. No ordinary cell busy or selection rights are minted.
pub(crate) struct PreparedBookHeader<'a>{state:&'a mut State,page:Page,view:View}
impl PreparedBookHeader<'_>{
    pub(crate) fn view(&self)->&View{&self.view}
    pub(crate) fn commit(self){
        self.state.stamp=self.view.stamp;self.state.page=self.page;self.state.active=None;
        self.state.caps=Capabilities::default();self.state.header_only=true;
        self.state.retire();self.state.blocked_geometry=true;
    }
}

/// Exact fixed, byte-counted UTF-8 command. No pointers or source values.
#[repr(C)]
#[derive(Clone,Copy)]
pub struct RuneTableCellClaimV1 {
    pub size:u32,pub action:u32,pub row_len:u32,pub column_len:u32,
    pub claim_id:u64,pub serial:u64,pub generation:u64,pub revision:u64,pub data_epoch:u64,
    pub scope_epoch:u64,pub geometry_epoch:u64,pub attachment:u64,pub focus_epoch:u64,pub source_epoch:u64,
    pub row:[u8;256],pub column:[u8;256],
}
impl Default for RuneTableCellClaimV1 {fn default()->Self{Self{size:0,action:0,row_len:0,column_len:0,claim_id:0,serial:0,generation:0,revision:0,data_epoch:0,scope_epoch:0,geometry_epoch:0,attachment:0,focus_epoch:0,source_epoch:0,row:[0;256],column:[0;256]}}}
impl RuneTableCellClaimV1 {
    fn from_claim(claim_id:u64,r:&Receipt)->Self{
        let row=r.target.row().unwrap_or("");let column=r.target.column();
        let mut out=Self{size:std::mem::size_of::<Self>() as u32,action:r.action.code(),row_len:row.len() as u32,column_len:column.len() as u32,
            claim_id,serial:r.serial,generation:r.stamp.generation,revision:r.stamp.revision,data_epoch:r.stamp.data_epoch,scope_epoch:r.stamp.scope_epoch,
            geometry_epoch:r.stamp.geometry_epoch,attachment:r.stamp.attachment,focus_epoch:r.stamp.focus_epoch,source_epoch:r.stamp.source_epoch,..Self::default()};
        out.row[..row.len()].copy_from_slice(row.as_bytes());out.column[..column.len()].copy_from_slice(column.as_bytes());out
    }
}
/// Transport status and source/presentation outcome are independent. A terminal
/// committed-but-stale result cannot authorize repeating the business action.
#[repr(C)]
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq)]
pub struct RuneTableCellReplyV1 {
    pub size:u32,pub terminal:u32,pub source_status:u32,pub view_status:u32,
    pub generation:u64,pub revision:u64,pub claim_id:u64,
}
impl RuneTableCellReplyV1 {fn result(claim_id:u64,terminal:bool,source_status:u32,view_status:u32,version:Version)->Self{Self{size:std::mem::size_of::<Self>() as u32,terminal:u32::from(terminal),source_status,view_status,generation:version.generation,revision:version.revision,claim_id}}}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) enum Reply { MarkCommitted, Selection{expected:Version,active:Cell}, Command, HeaderView, Reject, Abandon }

/// One book per host actor. Claims retain their immutable old identity across
/// tree replacement; a live table does not inherit a retired busy token.
#[derive(Default)]
pub(crate) struct Book { live:HashMap<String,State>,claims:HashMap<u64,Claim> }
impl Book {
    pub(crate) fn has_active_claims(&self)->bool{!self.claims.is_empty()}
    pub(crate) fn has_pending(&self)->bool{self.live.values().any(|s|s.pending.is_some())}
    pub(crate) fn has_mode(&self)->bool{!self.live.is_empty()}
    pub(crate) fn names(&self)->Vec<String>{self.live.keys().cloned().collect()}
    pub(crate) fn lease(&self,name:&str)->Option<NativeLease>{self.live.get(name).and_then(|s|s.lease)}
    pub(crate) fn retire_all(&mut self){self.live.clear();}
    pub(crate) fn view(&self,name:&str)->Result<View,Code>{self.live.get(name).map(State::view).ok_or(UNKNOWN_CONTROL)}
    #[cfg(test)]
    pub(crate) fn install(&mut self,name:&str,version:Version,source_epoch:u64,page:Page,caps:Capabilities,active:Option<Cell>)->Result<View,Code>{
        self.install_with_lease(name,version,source_epoch,page,caps,active,None)
    }
    pub(crate) fn install_with_lease(&mut self,name:&str,version:Version,source_epoch:u64,page:Page,caps:Capabilities,active:Option<Cell>,lease:Option<NativeLease>)->Result<View,Code>{
        if name.is_empty()||version.generation==0||version.revision==0||source_epoch==0||lease.is_some_and(|l|!l.valid()){return Err(INVALID_SCHEMA)}
        if self.live.contains_key(name){return Err(BUSY)}
        if self.live.len()>=MAX_TABLES{return Err(OUT_OF_RANGE)}
        page.selection(&active)?;let caps=caps.validate()?;if !caps.press&&(!page.icon_actions.is_empty()||!page.region_actions.is_empty()){return Err(INVALID_SCHEMA)}
        let mut state=State{stamp:Stamp{generation:version.generation,revision:version.revision,data_epoch:1,source_epoch,scope_epoch:0,geometry_epoch:0,attachment:0,focus_epoch:0},page,caps,active,lease,lease_floor:lease,blocked_geometry:false,source_uncertain:false,header_only:false,presented:Presented::default(),pending:None,busy:None,first:None,continuation:None};
        if let Some(l)=lease{state.render_stamp(l)}
        let view=state.view();self.live.insert(name.to_owned(),state);Ok(view)
    }
    pub(crate) fn replace_data(&mut self,name:&str,expected:Version,source_epoch:u64,page:Page,active:Option<Cell>)->Result<View,Code>{
        self.replace_data_with_caps(name,expected,source_epoch,page,active,None)
    }
    /// Optional complete row-capability mask shares the exact snapshot CAS.
    /// No separate mutable policy or second source/version mutation.
    pub(crate) fn replace_data_with_caps(&mut self,name:&str,expected:Version,source_epoch:u64,page:Page,active:Option<Cell>,caps:Option<Capabilities>)->Result<View,Code>{
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;state.check_version(expected)?;
        if state.header_only{return Err(UNSUPPORTED)}
        if source_epoch<state.stamp.source_epoch||(state.source_uncertain&&source_epoch==state.stamp.source_epoch){return Err(STALE)}
        let caps=caps.unwrap_or(state.caps).validate()?;page.selection(&active)?;
        if !caps.press&&(!page.icon_actions.is_empty()||!page.region_actions.is_empty()){return Err(INVALID_SCHEMA)}
        let data=state.stamp.data_epoch.checked_add(1).ok_or(OUT_OF_RANGE)?;let revision=state.stamp.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        state.stamp.data_epoch=data;state.stamp.revision=revision;state.stamp.source_epoch=source_epoch;state.page=page;state.active=active;state.caps=caps;state.retire();state.blocked_geometry=false;state.source_uncertain=false;Ok(state.view())
    }
    /// Same source incarnation read-only cache replacement. Never heal an
    /// indeterminate source or overwrite a still owed source business turn.
    pub(crate) fn prepare_window_page(&mut self,name:&str,expected:Stamp,page:Page,active:Option<Cell>)->Result<PreparedBookWindow<'_>,Code>{
        if self.has_active_claims(){return Err(BUSY)}
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        if state.stamp!=expected||state.source_uncertain{return Err(STALE)}
        if state.header_only{return Err(UNSUPPORTED)}
        if state.busy.is_some(){return Err(BUSY)}
        page.selection(&active)?;
        if !state.caps.press&&(!page.icon_actions.is_empty()||!page.region_actions.is_empty()){return Err(INVALID_SCHEMA)}
        let mut view=state.view();
        view.stamp.data_epoch=view.stamp.data_epoch.checked_add(1).ok_or(OUT_OF_RANGE)?;
        view.stamp.revision=view.stamp.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        view.active=active.clone();view.interactive=state.lease.is_some_and(|l|l.interactive);
        view.presented=false;view.accepted_first=None;view.pending=None;view.busy=false;view.header_filter_presented.clear();
        Ok(PreparedBookWindow{state,page,active,view})
    }
    /// Internal paired change; host must also prepare the exact header and
    /// detached node/Spec before either commit. Initial legacy page must have no
    /// source claim, pending ordinary receipt/selection or actionable content.
    pub(crate) fn prepare_header_page(&mut self,name:&str,expected:Stamp,page:Page)->Result<PreparedBookHeader<'_>,Code>{
        if self.has_active_claims(){return Err(BUSY)}
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        if state.stamp!=expected||state.source_uncertain{return Err(STALE)}
        if state.busy.is_some()||state.pending.is_some()||state.first.is_some()||state.continuation.is_some(){return Err(BUSY)}
        if state.active.is_some()||state.caps!=Capabilities::default()||!state.page.icon_actions.is_empty()||!state.page.region_actions.is_empty()||!state.page.header_filters.is_empty()||
            !page.icon_actions.is_empty()||!page.region_actions.is_empty()||!page.header_filters.is_empty(){return Err(UNSUPPORTED)}
        let mut view=state.view();
        view.stamp.data_epoch=view.stamp.data_epoch.checked_add(1).ok_or(OUT_OF_RANGE)?;
        view.stamp.revision=view.stamp.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        view.active=None;view.capabilities=Capabilities::default();view.interactive=false;
        view.presented=false;view.accepted_first=None;view.pending=None;view.busy=false;view.header_filter_presented.clear();
        Ok(PreparedBookHeader{state,page,view})
    }
    pub(crate) fn header_only(&self,name:&str)->bool{self.live.get(name).is_some_and(|s|s.header_only)}
    pub(crate) fn window_source_certain(&self,name:&str)->bool{self.live.get(name).is_some_and(|s|!s.source_uncertain)}
    pub(crate) fn select(&mut self,name:&str,expected:Version,active:Option<Cell>)->Result<(View,bool),Code>{
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;state.check_version(expected)?;if state.header_only{return Err(UNSUPPORTED)}if state.source_uncertain{return Err(STALE)}state.page.selection(&active)?;
        if state.active==active{return Ok((state.view(),false))}
        state.bump_revision()?;state.active=active;state.retire();Ok((state.view(),true))
    }
    /// Called only by the actual embedded owner/native lifecycle, never a
    /// public owner assertion. Ordinary no-op observation preserves a pair.
    pub(crate) fn preflight_native_scope(&self,name:&str,lease:NativeLease)->Result<(),Code>{
        let state=self.live.get(name).ok_or(UNKNOWN_CONTROL)?;
        if !lease.valid(){return Err(BAD_ARGUMENT)}
        if state.lease==Some(lease){return Ok(())}
        if let Some(old)=state.lease_floor {
            if state.lease.is_none()&&lease.session==old.session&&lease.attachment==old.attachment{return Err(STALE)}
            if lease.session<old.session||(lease.session==old.session&&(lease.attachment<old.attachment||
                (lease.attachment==old.attachment&&(lease.thread!=old.thread||lease.scope_epoch<old.scope_epoch||
                 lease.geometry_epoch<old.geometry_epoch||lease.focus_epoch<old.focus_epoch||
                 (lease.scope_epoch==old.scope_epoch&&lease.geometry_epoch==old.geometry_epoch&&lease.focus_epoch==old.focus_epoch))))) {return Err(STALE)}
        }
        Ok(())
    }
    pub(crate) fn native_scope(&mut self,name:&str,lease:NativeLease)->Result<(View,bool),Code>{
        self.preflight_native_scope(name,lease)?;
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        if state.lease==Some(lease){return Ok((state.view(),false))}
        state.retire();state.lease=Some(lease);state.lease_floor=Some(lease);state.blocked_geometry=false;state.render_stamp(lease);
        Ok((state.view(),true))
    }
    /// Actor reconciliation failure must not strand an in-flight claim.
    /// Revoke only interaction witnesses; preserve exact terminal ledger.
    pub(crate) fn invalidate_live(&mut self,name:&str)->Option<View>{
        let state=self.live.get_mut(name)?;
        state.retire();state.blocked_geometry=true;Some(state.view())
    }
    pub(crate) fn detach_native(&mut self,name:&str,session:u64,attachment:u64)->Result<(View,bool),Code>{
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        let lease=state.lease.filter(|l|l.session==session&&l.attachment==attachment).ok_or(STALE)?;
        state.retire();state.lease=None;state.lease_floor=Some(lease);state.stamp.attachment=0;state.stamp.focus_epoch=0;state.stamp.geometry_epoch=0;state.stamp.scope_epoch=0;
        Ok((state.view(),true))
    }
    /// Only actual Drawn may install an exact per-cell hit witness. Empty or
    /// partially clipped cells are excluded by the renderer, not guessed here.
    #[cfg(test)]
    pub(crate) fn presented(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell])->Result<Option<(u64,String)>,Code>{
        self.presented_at(name,stamp,lease,visible,Instant::now())
    }
    #[cfg(test)]
    fn presented_at(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell],now:Instant)->Result<Option<(u64,String)>,Code>{
        self.presented_regions_at(name,stamp,lease,visible,&[],&[],&[],now)
    }
    #[cfg(test)]
    pub(crate) fn presented_parts(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell],icons:&[Cell])->Result<Option<(u64,String)>,Code>{
        self.presented_regions(name,stamp,lease,visible,icons,&[])
    }
    pub(crate) fn presented_regions(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell],icons:&[Cell],regions:&[Cell])->Result<Option<(u64,String)>,Code>{
        self.presented_regions_at(name,stamp,lease,visible,icons,regions,&[],Instant::now())
    }
    /// Separate actual header Drawn membership; a body row is never a surrogate.
    pub(crate) fn presented_with_headers(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell],icons:&[Cell],regions:&[Cell],headers:&[String])->Result<Option<(u64,String)>,Code>{
        self.presented_regions_at(name,stamp,lease,visible,icons,regions,headers,Instant::now())
    }
    fn presented_regions_at(&mut self,name:&str,stamp:Stamp,lease:NativeLease,visible:&[Cell],icons:&[Cell],regions:&[Cell],headers:&[String],now:Instant)->Result<Option<(u64,String)>,Code>{
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        if state.header_only||!lease.interactive||state.lease!=Some(lease)||state.stamp!=stamp||state.blocked_geometry||state.source_uncertain{return Err(STALE)}
        if visible.len()>MAX_ROWS*MAX_COLUMNS||icons.len().saturating_add(regions.len())>visible.len()||headers.len()>MAX_COLUMNS{state.retire();state.blocked_geometry=true;return Err(OUT_OF_RANGE)}
        let mut indices=HashSet::with_capacity(visible.len());
        for cell in visible {if !state.page.index(cell).is_some_and(|index|indices.insert(index)){state.retire();state.blocked_geometry=true;return Err(INVALID_SCHEMA)}}
        // Only exact, fully drawn opted-in icon regions are authorized. A
        // decorative, unknown, duplicate or clipped icon is not an input target.
        let mut visible_icons=HashSet::with_capacity(icons.len());
        for cell in icons{if !state.page.index(cell).is_some_and(|i|indices.contains(&i)&&state.page.icon_actions.contains(&i)&&visible_icons.insert(i)){state.retire();state.blocked_geometry=true;return Err(INVALID_SCHEMA)}}
        // Full, actually drawn leading bands are independently authorized;
        // neither existing icon membership nor an ordinary body is a substitute.
        let mut visible_regions=HashSet::with_capacity(regions.len());
        for cell in regions{if !state.page.index(cell).is_some_and(|i|indices.contains(&i)&&state.page.region_actions.contains(&i)&&!visible_icons.contains(&i)&&visible_regions.insert(i)){state.retire();state.blocked_geometry=true;return Err(INVALID_SCHEMA)}}
        let mut visible_headers=HashSet::with_capacity(headers.len());
        for c in headers{if !state.page.columns.get(c).is_some_and(|i|state.page.header_filters.contains(i)&&visible_headers.insert(*i)){state.retire();state.blocked_geometry=true;return Err(INVALID_SCHEMA)}}
        // A changed visible set with the same geometry incarnation is an
        // internal contract violation, not permission to preserve a pair.
        if state.presented.stamp.is_some_and(|p|p.same_incarnation(stamp))&&(state.presented.visible!=indices||state.presented.icons!=visible_icons||state.presented.regions!=visible_regions||state.presented.header_filters!=visible_headers){
            state.retire();state.blocked_geometry=true;return Err(STALE)
        }
        state.presented=Presented{stamp:Some(stamp),visible:indices,icons:visible_icons,regions:visible_regions,header_filters:visible_headers};
        let Some(c)=state.continuation.as_ref() else{return Ok(None)};
        if now.checked_duration_since(c.arrived).is_none_or(|age|age>=OFFER_LIFETIME){
            state.continuation=None;state.first=None;return Ok(None)
        }
        // Pending or claimed first has no second callback yet.
        if state.first.is_none(){return Ok(None)}
        let c=state.continuation.take().expect("exact continuation");
        let f=state.first.take().expect("exact accepted first");
        let mut r=Receipt{serial:0,stamp,lease,target:Target::Cell(c.cell),action:Action::ActivateDouble,arm:false,offered_at:c.arrived};
        if c.first!=f.serial||c.lease!=lease||f.lease!=lease||!c.stamp.same_incarnation(stamp)||f.stamp!=stamp||
            r.target.cell()!=Some(&f.cell)||state.active.as_ref()!=r.target.cell()||state.pending.is_some()||state.busy.is_some()||
            !state.caps.double||!state.current(&r){return Ok(None)}
        r.serial=next(&RECEIPTS)?;let json=r.json()?;let serial=r.serial;state.pending=Some(r);
        Ok(Some((serial,json)))
    }
    pub(crate) fn expire_pending(&mut self,name:&str,now:Instant)->Result<bool,Code>{
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        if state.pending.as_ref().is_some_and(|p|p.expired(now)){state.pending=None;state.first=None;state.continuation=None;return Ok(true)}
        Ok(false)
    }
    fn invalidate_claimed_headers(&mut self,session:u64,attachment:u64,thread:ThreadId){
        for c in self.claims.values_mut(){
            let r=&c.receipt;
            if r.action==Action::OpenHeaderFilter&&r.lease.session==session&&r.lease.attachment==attachment&&r.lease.thread==thread{
                c.header_invalidated=true;
            }
        }
    }
    /// Extra header-only native negative boundary; never alters body-cell
    /// receipts, selection, continuation, or old exact terminal cleanup.
    pub(crate) fn retire_native_headers(&mut self,session:u64,attachment:u64,thread:ThreadId)->Vec<(String,View)>{
        self.invalidate_claimed_headers(session,attachment,thread);
        let mut views=Vec::new();
        for (name,state) in &mut self.live{
            if !state.lease.is_some_and(|l|l.session==session&&l.attachment==attachment&&l.thread==thread){continue}
            if state.pending.as_ref().is_some_and(|p|p.action==Action::OpenHeaderFilter){
                state.pending=None;views.push((name.clone(),state.view()));
            }
        }
        views
    }
    /// A newer trusted command-bearing native edge retires unclaimed offers
    /// in the exact same attachment; never cancel a claimed source command.
    pub(crate) fn retire_native_pending(&mut self,session:u64,attachment:u64,thread:ThreadId,keep:Option<(&str,u64)>)->Vec<(String,View)>{
        self.invalidate_claimed_headers(session,attachment,thread);
        let mut views=Vec::new();let now=Instant::now();
        for (name,state) in &mut self.live{
            if !state.lease.is_some_and(|l|l.session==session&&l.attachment==attachment&&l.thread==thread){continue}
            let before=state.view();let keep=keep.filter(|(n,_)|*n==name.as_str()).map(|(_,serial)|serial);
            // Only the exact previous first physical receipt on a candidate
            // second Down may survive; every newer edge retires old queued
            // second gestures, even while a claimed source action executes.
            state.continuation=None;
            if state.pending.as_ref().is_some_and(|p|Some(p.serial)!=keep||p.action!=Action::Press||!p.arm||p.expired(now)){
                state.pending=None;
            }
            if state.first.as_ref().is_some_and(|f|Some(f.serial)!=keep){state.first=None;}
            let after=state.view();if before!=after{views.push((name.clone(),after));}
        }
        views
    }
    pub(crate) fn offer(&mut self,name:&str,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture)->Result<(u64,Option<String>),Code>{
        self.offer_at(name,stamp,lease,cell,gesture,Instant::now())
    }
    /// A trusted keyboard reveal already has a native arrival timestamp.
    /// Presenting the row cannot renew its unclaimed lifetime.
    pub(crate) fn offer_after_reveal(&mut self,name:&str,stamp:Stamp,lease:NativeLease,cell:Cell,arrived:Instant)->Result<(u64,Option<String>),Code>{
        let now=Instant::now();
        if now.checked_duration_since(arrived).is_none_or(|age|age>=OFFER_LIFETIME){return Err(STALE)}
        let result=self.offer_at(name,stamp,lease,cell,Gesture::Select,now)?;
        if let Some(p)=self.live.get_mut(name).and_then(|s|s.pending.as_mut()).filter(|p|p.serial==result.0){p.offered_at=arrived;}
        Ok(result)
    }
    fn offer_at(&mut self,name:&str,stamp:Stamp,lease:NativeLease,cell:Cell,gesture:Gesture,now:Instant)->Result<(u64,Option<String>),Code>{
        // A source action may legitimately pump. Preserve its exact tombstone
        // and allow only a same-cell second physical release reservation.
        let claimed=self.claims.values().find(|c|c.table==name).map(|c|c.receipt.clone());
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        let mut r=Receipt{serial:0,stamp,lease,target:Target::Cell(cell.clone()),action:gesture.action(),arm:matches!(gesture,Gesture::Press{arm:true}),offered_at:now};
        // Alien or stale observations cannot expire another receipt.
        if !state.current(&r){return Err(STALE)}
        if state.pending.as_ref().is_some_and(|p|p.expired(now)){state.pending=None;state.first=None;state.continuation=None}
        if state.busy.is_some()||state.pending.is_some()||claimed.is_some(){
            if let Gesture::Double{first}=gesture{
                if state.caps.double&&state.continuation.is_none()&&
                    state.pending.as_ref().or(claimed.as_ref()).is_some_and(|p|
                        p.serial==first&&p.action==Action::Press&&p.arm&&p.stamp==stamp&&p.lease==lease&&p.target==r.target){
                    state.continuation=Some(Continuation{first,stamp,lease,cell:cell.clone(),arrived:now});
                    return Ok((0,None))
                }
            }
            return Err(BUSY)
        }
        match gesture {
            Gesture::Press{..}|Gesture::PressIcon|Gesture::PressRegion if !state.caps.press=>{state.first=None;return Err(STALE)},
            Gesture::Double{first}=>{
                let prior=state.first.take().ok_or(STALE)?;
                if !state.caps.double||first!=prior.serial||prior.cell!=cell||prior.lease!=lease||!prior.stamp.same_incarnation(stamp)||state.active.as_ref()!=Some(&cell){return Err(STALE)}
            }
            Gesture::Enter if !state.caps.enter||state.active.as_ref()!=Some(&cell)=>{state.first=None;return Err(STALE)},
            Gesture::Copy if !state.caps.copy||state.active.as_ref()!=Some(&cell)=>{state.first=None;return Err(STALE)},
            _=>{state.first=None;}
        }
        r.serial=next(&RECEIPTS)?;let json=r.json()?;let serial=r.serial;state.pending=Some(r);Ok((serial,Some(json)))
    }
    /// Same existing pending/claim ledger, exact column-only local view proposal.
    /// The original native Down arrival is retained; Up cannot renew its TTL.
    pub(crate) fn offer_header_filter(&mut self,name:&str,stamp:Stamp,lease:NativeLease,column:String,arrived:Instant)->Result<(u64,Option<String>),Code>{
        let now=Instant::now();
        if now.checked_duration_since(arrived).is_none_or(|age|age>=OFFER_LIFETIME){return Err(STALE)}
        let claimed=!self.claims.is_empty();
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        let mut r=Receipt{serial:0,stamp,lease,target:Target::Header(column),action:Action::OpenHeaderFilter,arm:false,offered_at:arrived};
        if !state.current(&r){return Err(STALE)}
        if state.pending.as_ref().is_some_and(|p|p.expired(now)){state.pending=None;state.first=None;state.continuation=None}
        if state.pending.is_some()||state.busy.is_some()||claimed{return Err(BUSY)}
        state.first=None;state.continuation=None;
        r.serial=next(&RECEIPTS)?;let json=r.json()?;let serial=r.serial;state.pending=Some(r);Ok((serial,Some(json)))
    }
    /// Callback delivery can fail independently of the actor. Retire the exact
    /// offered serial without promoting it to another event.
    pub(crate) fn discard_offer(&mut self,name:&str,serial:u64){if let Some(s)=self.live.get_mut(name){if s.pending.as_ref().is_some_and(|r|r.serial==serial){s.pending=None;s.first=None;s.continuation=None;}}}
    pub(crate) fn check_claim_owner(&self,name:&str,serial:u64,thread:ThreadId)->Result<(),Code>{
        let state=self.live.get(name).ok_or(UNKNOWN_CONTROL)?;
        if state.header_only{return Err(UNSUPPORTED)}
        let r=state.pending.as_ref().filter(|r|r.serial==serial).ok_or(STALE)?;
        if r.lease.thread!=thread{return Err(WRONG_THREAD)}Ok(())
    }
    pub(crate) fn claim(&mut self,name:&str,serial:u64,expected:Version,source_epoch:u64,thread:ThreadId)->Result<RuneTableCellClaimV1,Code>{
        self.claim_at(name,serial,expected,source_epoch,thread,Instant::now())
    }
    fn claim_at(&mut self,name:&str,serial:u64,expected:Version,source_epoch:u64,thread:ThreadId,now:Instant)->Result<RuneTableCellClaimV1,Code>{
        self.check_claim_owner(name,serial,thread)?;
        // One local header settings claim excludes conflicting body claims,
        // including other owner tables. Legacy-only claim behavior is unchanged.
        // Keep an existing exact pending sibling intact; BUSY earns no effect.
        if self.claims.values().any(|c|c.receipt.action==Action::OpenHeaderFilter){return Err(BUSY)}
        let other_claim=!self.claims.is_empty();
        let state=self.live.get_mut(name).ok_or(UNKNOWN_CONTROL)?;
        // Exact stale attempt consumes its own pending serial; alien table or
        // serial cannot consume another receipt.
        let r=state.pending.take().expect("exact pending");
        if r.expired(now)||r.stamp.version()!=expected||r.stamp.source_epoch!=source_epoch||!state.current(&r)||state.busy.is_some()||(r.action==Action::OpenHeaderFilter&&other_claim){state.first=None;state.continuation=None;return Err(STALE)}
        if self.claims.len()>=MAX_TABLES{state.first=None;state.continuation=None;return Err(OUT_OF_RANGE)}
        let claim_id=next(&CLAIMS)?;let out=RuneTableCellClaimV1::from_claim(claim_id,&r);
        state.busy=Some(claim_id);self.claims.insert(claim_id,Claim{table:name.to_owned(),receipt:r,committed:false,header_invalidated:false});Ok(out)
    }
    /// Only this immutable source page may be reconciled/invalidated by
    /// its claim. A terminal old tombstone may still clear a matching busy
    /// flag after replacement, but never revoke a different page's authority.
    pub(crate) fn claim_targets_live_page(&self,name:&str,claim_id:u64)->bool{
        let Some(claim)=self.claims.get(&claim_id).filter(|c|c.table==name) else{return false};
        self.live.get(name).is_some_and(|state|state.busy==Some(claim_id)&&
            state.stamp.generation==claim.receipt.stamp.generation&&state.stamp.data_epoch==claim.receipt.stamp.data_epoch&&
            state.stamp.source_epoch==claim.receipt.stamp.source_epoch)
    }
    pub(crate) fn check_reply_owner(&self,name:&str,claim_id:u64,thread:ThreadId)->Result<(),Code>{
        let claim=self.claims.get(&claim_id).filter(|c|c.table==name).ok_or(STALE)?;
        if claim.receipt.lease.thread!=thread{return Err(WRONG_THREAD)}Ok(())
    }
    pub(crate) fn reply(&mut self,name:&str,claim_id:u64,reply:Reply,thread:ThreadId)->Result<(RuneTableCellReplyV1,Option<View>),Code>{
        self.check_reply_owner(name,claim_id,thread)?;
        let claim=self.claims.get_mut(&claim_id).ok_or(STALE)?;
        if reply==Reply::MarkCommitted {if claim.receipt.action==Action::OpenHeaderFilter{return Err(INVALID_SCHEMA)}claim.committed=true;return Ok((RuneTableCellReplyV1::result(claim_id,false,1,3,claim.receipt.stamp.version()),None))}
        let claim=self.claims.remove(&claim_id).expect("exact claim");let r=claim.receipt;
        // Local header acknowledgement can never commit/abandon business data.
        let reply=if r.action==Action::OpenHeaderFilter&&reply!=Reply::HeaderView{Reply::Reject}else if r.action!=Action::OpenHeaderFilter&&reply==Reply::HeaderView{Reply::Reject}else{reply};
        let mut outcome=RuneTableCellReplyV1::result(claim_id,true,if claim.committed{1}else if reply==Reply::Abandon{2}else{0},if claim.committed||reply==Reply::Abandon{2}else{0},r.stamp.version());
        let Some(state)=self.live.get_mut(name).filter(|s|s.busy==Some(claim_id)) else{outcome.view_status=2;return Ok((outcome,None))};
        state.busy=None;
        if claim.header_invalidated&&r.action==Action::OpenHeaderFilter{
            outcome.view_status=2;return Ok((outcome,Some(state.view())))
        }
        // An attempted source effect with unknown outcome cannot certify the
        // old displayed data, even if native focus/geometry has since changed.
        // Never retire an independently replaced source page or generation.
        if reply==Reply::Abandon&&state.stamp.generation==r.stamp.generation&&
            state.stamp.data_epoch==r.stamp.data_epoch&&state.stamp.source_epoch==r.stamp.source_epoch{
            state.source_uncertain=true;state.retire();
            return Ok((outcome,Some(state.view())))
        }
        if !state.current(&r){state.first=None;state.continuation=None;outcome.view_status=2;return Ok((outcome,Some(state.view())))}
        let mut accepted=false;
        match reply {
            Reply::Selection{expected,active} if matches!(r.action,Action::SelectCell|Action::Press|Action::PressIcon|Action::PressRegion)&&expected==r.stamp.version()&&r.target.cell()==Some(&active)=>{
                if state.active.as_ref()!=Some(&active){if state.bump_revision().is_err(){state.first=None;state.continuation=None;outcome.view_status=2;return Ok((outcome,Some(state.view())))}state.active=Some(active);state.presented=Presented::default();}
                accepted=true;outcome.view_status=1;outcome.generation=state.stamp.generation;outcome.revision=state.stamp.revision;
            }
            Reply::Command=>{accepted=true;outcome.view_status=0;}
            Reply::HeaderView if r.action==Action::OpenHeaderFilter=>{accepted=true;outcome.view_status=1;}
            Reply::Selection{..}=>{outcome.view_status=2;}
            _=>{}
        }
        if accepted&&r.arm&&r.action==Action::Press&&state.caps.double&&state.active.as_ref()==r.target.cell(){
            let Target::Cell(cell)=r.target else{unreachable!("body press is a cell")};
            state.first=Some(First{serial:r.serial,stamp:state.stamp,lease:r.lease,cell});
        }else{state.first=None;state.continuation=None;}
        Ok((outcome,Some(state.view())))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn cell(row:&str,column:&str)->Cell{Cell{row:row.to_owned(),column:column.to_owned()}}
    fn a()->Cell{cell("i:9007199254740993","one")}
    fn b()->Cell{cell("i:9007199254740993","two")}
    fn page()->Page{Page::new(["i:9007199254740993","u:18446744073709551615"].into_iter(),["one","two"].into_iter()).unwrap()}
    fn caps()->Capabilities{Capabilities{press:true,double:true,enter:true,copy:true}}
    fn lease()->NativeLease{NativeLease{session:10,attachment:1,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true}}
    fn ver(g:u64,r:u64)->Version{Version{generation:g,revision:r}}
    fn fixture()->(Book,NativeLease){let mut b=Book::default();b.install("Table",ver(101,1),1,page(),caps(),None).unwrap();let l=lease();b.native_scope("Table",l).unwrap();draw(&mut b,l);(b,l)}
    fn draw(book:&mut Book,l:NativeLease){let stamp=book.view("Table").unwrap().stamp;book.presented("Table",stamp,l,&[a(),b()]).unwrap();}
    fn offer(book:&mut Book,l:NativeLease,c:Cell,g:Gesture)->u64{let s=book.view("Table").unwrap().stamp;book.offer("Table",s,l,c,g).unwrap().0}
    fn claim(book:&mut Book,l:NativeLease,serial:u64)->RuneTableCellClaimV1{let s=book.view("Table").unwrap().stamp;book.claim("Table",serial,s.version(),s.source_epoch,l.thread).unwrap()}
    #[test] fn header_filter_column_only_exact_claim_and_current_no_effect_terminal(){
        let mut book=Book::default();let l=lease();
        let page=Page::new(std::iter::empty::<&str>(),["one","two"].into_iter()).unwrap()
            .with_header_filters(["one".to_string()].into_iter()).unwrap();
        book.install("Table",ver(101,1),1,page,Capabilities::default(),None).unwrap();book.native_scope("Table",l).unwrap();
        let stamp=book.view("Table").unwrap().stamp;
        assert_eq!(book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).err(),Some(STALE));
        book.presented_with_headers("Table",stamp,l,&[],&[],&[],&["one".into()]).unwrap();
        assert_eq!(book.offer_header_filter("Table",stamp,l,"two".into(),Instant::now()).err(),Some(STALE));
        let (serial,json)=book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).unwrap();
        let wire:serde_json::Value=serde_json::from_str(&json.unwrap()).unwrap();
        assert_eq!(wire["action"],serde_json::json!({"op":"open_header_filter","column":"one"}));
        assert_eq!(book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).err(),Some(BUSY));
        let raw=claim(&mut book,l,serial);
        assert_eq!((raw.size,raw.action,raw.row_len,raw.column_len),(608,8,0,3));
        assert!(raw.row.iter().all(|b|*b==0));assert_eq!(&raw.column[..3],b"one");assert!(raw.column[3..].iter().all(|b|*b==0));
        assert_eq!(book.reply("Table",raw.claim_id,Reply::MarkCommitted,l.thread).err(),Some(INVALID_SCHEMA));
        assert!(book.has_active_claims());
        let(out,view)=book.reply("Table",raw.claim_id,Reply::HeaderView,l.thread).unwrap();
        assert_eq!((out.terminal,out.source_status,out.view_status),(1,0,1));
        let v=view.unwrap();assert_eq!(v.stamp,stamp);assert!(v.active.is_none());assert!(!v.busy);
        assert_eq!(book.reply("Table",raw.claim_id,Reply::HeaderView,l.thread).err(),Some(STALE));
    }
    #[test] fn header_filter_denies_wrong_reply_lost_geometry_and_old_arrival(){
        let mut book=Book::default();let l=lease();
        book.install("Table",ver(101,1),1,page().with_header_filters(["one".into()].into_iter()).unwrap(),caps(),Some(a())).unwrap();
        book.native_scope("Table",l).unwrap();let stamp=book.view("Table").unwrap().stamp;
        book.presented_with_headers("Table",stamp,l,&[a(),b()],&[],&[],&["one".into()]).unwrap();
        assert_eq!(book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()-OFFER_LIFETIME).err(),Some(STALE));
        let serial=book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).unwrap().0;
        let c=claim(&mut book,l,serial);let(o,v)=book.reply("Table",c.claim_id,Reply::Selection{expected:stamp.version(),active:b()},l.thread).unwrap();
        assert_eq!((o.source_status,o.view_status),(0,0));assert_eq!(v.unwrap().active,Some(a()));
        let serial=book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).unwrap().0;let c=claim(&mut book,l,serial);
        let next=NativeLease{geometry_epoch:l.geometry_epoch+1,..l};book.native_scope("Table",next).unwrap();
        let(o,_)=book.reply("Table",c.claim_id,Reply::HeaderView,l.thread).unwrap();assert_eq!((o.source_status,o.view_status),(0,2));
        assert_eq!(book.offer_header_filter("Table",stamp,l,"one".into(),Instant::now()).err(),Some(STALE));
        let (mut body,l)=fixture();let serial=offer(&mut body,l,a(),Gesture::Press{arm:false});let c=claim(&mut body,l,serial);
        let(o,_)=body.reply("Table",c.claim_id,Reply::HeaderView,l.thread).unwrap();assert_eq!((o.source_status,o.view_status),(0,0));
    }
    #[test] fn header_filter_and_other_table_body_claim_are_mutually_exclusive(){
        let mut book=Book::default();let l=lease();
        book.install("Table",ver(101,1),1,page().with_header_filters(["one".into()].into_iter()).unwrap(),caps(),None).unwrap();
        book.native_scope("Table",l).unwrap();let hs=book.view("Table").unwrap().stamp;
        book.presented_with_headers("Table",hs,l,&[a(),b()],&[],&[],&["one".into()]).unwrap();
        book.install("Other",ver(102,1),1,page(),caps(),None).unwrap();book.native_scope("Other",l).unwrap();
        let bs=book.view("Other").unwrap().stamp;book.presented("Other",bs,l,&[a(),b()]).unwrap();
        let body=book.offer("Other",bs,l,a(),Gesture::Press{arm:false}).unwrap().0;
        let header=book.offer_header_filter("Table",hs,l,"one".into(),Instant::now()).unwrap().0;
        let h=claim(&mut book,l,header);
        assert_eq!(book.claim("Other",body,bs.version(),bs.source_epoch,l.thread).err(),Some(BUSY));
        assert!(book.check_claim_owner("Other",body,l.thread).is_ok());
        let(o,_)=book.reply("Table",h.claim_id,Reply::HeaderView,l.thread).unwrap();assert_eq!((o.source_status,o.view_status),(0,1));
        let b=book.claim("Other",body,bs.version(),bs.source_epoch,l.thread).unwrap();
        assert_eq!(book.offer_header_filter("Table",hs,l,"one".into(),Instant::now()).err(),Some(BUSY));
        book.reply("Other",b.claim_id,Reply::Reject,l.thread).unwrap();
        assert!(!book.has_active_claims());
    }
    #[test] fn header_only_discrete_boundary_retires_pending_and_sticky_claim_not_other_body(){
        let mut book=Book::default();let l=lease();
        book.install("Table",ver(101,1),1,page().with_header_filters(["one".into()].into_iter()).unwrap(),caps(),None).unwrap();
        book.native_scope("Table",l).unwrap();let hs=book.view("Table").unwrap().stamp;
        book.presented_with_headers("Table",hs,l,&[a(),b()],&[],&[],&["one".into()]).unwrap();
        book.install("Other",ver(102,1),1,page(),caps(),None).unwrap();book.native_scope("Other",l).unwrap();
        let bs=book.view("Other").unwrap().stamp;book.presented("Other",bs,l,&[a(),b()]).unwrap();
        let b=book.offer("Other",bs,l,a(),Gesture::Press{arm:false}).unwrap().0;
        let h=book.offer_header_filter("Table",hs,l,"one".into(),Instant::now()).unwrap().0;
        assert!(book.retire_native_headers(l.session,l.attachment+1,l.thread).is_empty());
        assert!(book.check_claim_owner("Table",h,l.thread).is_ok());
        assert_eq!(book.retire_native_headers(l.session,l.attachment,l.thread).len(),1);
        assert_eq!(book.check_claim_owner("Table",h,l.thread).err(),Some(STALE));
        assert!(book.check_claim_owner("Other",b,l.thread).is_ok());
        let h=book.offer_header_filter("Table",hs,l,"one".into(),Instant::now()).unwrap().0;
        let hc=claim(&mut book,l,h);book.retire_native_headers(l.session,l.attachment,l.thread);
        let(o,_)=book.reply("Table",hc.claim_id,Reply::HeaderView,l.thread).unwrap();
        assert_eq!((o.terminal,o.source_status,o.view_status),(1,0,2));
        assert!(book.check_claim_owner("Other",b,l.thread).is_ok());
    }
    #[test] fn replace_capabilities_and_drawn_header_only_clear_restore_atomic(){
        let (mut book,l)=fixture();let start=book.view("Table").unwrap();
        let blank=||Page::new(std::iter::empty::<&str>(),["one","two"].into_iter()).unwrap()
            .with_header_filters(["two".into(),"one".into()].into_iter()).unwrap();
        let invalid=Capabilities{double:true,..Capabilities::default()};
        assert_eq!(book.replace_data_with_caps("Table",start.stamp.version(),2,blank(),None,Some(invalid)).err(),Some(INVALID_SCHEMA));
        assert_eq!(book.view("Table").unwrap(),start);
        let pending=offer(&mut book,l,a(),Gesture::Press{arm:false});
        let retired=book.replace_data_with_caps("Table",start.stamp.version(),2,blank(),None,Some(Capabilities::default())).unwrap();
        assert_eq!(retired.capabilities,Capabilities::default());assert!(!retired.presented&&retired.header_filter_presented.is_empty()&&retired.pending.is_none());
        assert_eq!(retired.stamp.revision,start.stamp.revision+1);assert_eq!(retired.stamp.data_epoch,start.stamp.data_epoch+1);
        assert_eq!(book.check_claim_owner("Table",pending,l.thread).err(),Some(STALE));
        assert_eq!(book.replace_data_with_caps("Table",start.stamp.version(),2,page(),None,Some(caps())).err(),Some(STALE));
        // A real frame with no fully drawn header must not claim membership.
        book.presented_with_headers("Table",retired.stamp,l,&[],&[],&[],&[]).unwrap();
        assert!(book.view("Table").unwrap().header_filter_presented.is_empty());
        let l2=NativeLease{geometry_epoch:l.geometry_epoch+1,..l};
        book.native_scope("Table",l2).unwrap();let empty=book.view("Table").unwrap();
        book.presented_with_headers("Table",empty.stamp,l2,&[],&[],&[],&["two".into(),"one".into()]).unwrap();
        let drawn=book.view("Table").unwrap();
        assert_eq!(drawn.header_filter_presented,vec!["one".to_string(),"two".to_string()]);
        assert_eq!(book.offer("Table",drawn.stamp,l2,a(),Gesture::Select).err(),Some(STALE));
        let h=book.offer_header_filter("Table",drawn.stamp,l2,"two".into(),Instant::now()).unwrap().0;
        let c=claim(&mut book,l2,h);let(o,_)=book.reply("Table",c.claim_id,Reply::HeaderView,l2.thread).unwrap();
        assert_eq!((o.source_status,o.view_status),(0,1));
        let restored=book.replace_data_with_caps("Table",drawn.stamp.version(),3,page(),Some(a()),Some(caps())).unwrap();
        assert_eq!(restored.capabilities,caps());assert!(restored.header_filter_presented.is_empty()&&!restored.presented);
        let later=book.replace_data("Table",restored.stamp.version(),4,page(),None).unwrap();assert_eq!(later.capabilities,caps());
    }
    #[test] fn fixed_abi_claim_reply_and_exact_utf8(){
        use std::mem::{align_of,offset_of,size_of};
        assert_eq!((size_of::<RuneTableCellClaimV1>(),align_of::<RuneTableCellClaimV1>()),(608,8));
        assert_eq!([offset_of!(RuneTableCellClaimV1,size),offset_of!(RuneTableCellClaimV1,action),offset_of!(RuneTableCellClaimV1,row_len),offset_of!(RuneTableCellClaimV1,column_len),offset_of!(RuneTableCellClaimV1,claim_id),offset_of!(RuneTableCellClaimV1,serial),offset_of!(RuneTableCellClaimV1,generation),offset_of!(RuneTableCellClaimV1,revision),offset_of!(RuneTableCellClaimV1,data_epoch),offset_of!(RuneTableCellClaimV1,scope_epoch),offset_of!(RuneTableCellClaimV1,geometry_epoch),offset_of!(RuneTableCellClaimV1,attachment),offset_of!(RuneTableCellClaimV1,focus_epoch),offset_of!(RuneTableCellClaimV1,source_epoch),offset_of!(RuneTableCellClaimV1,row),offset_of!(RuneTableCellClaimV1,column)],[0,4,8,12,16,24,32,40,48,56,64,72,80,88,96,352]);
        assert_eq!((size_of::<RuneTableCellReplyV1>(),align_of::<RuneTableCellReplyV1>()),(40,8));
        assert_eq!([offset_of!(RuneTableCellReplyV1,size),offset_of!(RuneTableCellReplyV1,terminal),offset_of!(RuneTableCellReplyV1,source_status),offset_of!(RuneTableCellReplyV1,view_status),offset_of!(RuneTableCellReplyV1,generation),offset_of!(RuneTableCellReplyV1,revision),offset_of!(RuneTableCellReplyV1,claim_id)],[0,4,8,12,16,24,32]);
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
        assert_eq!(&c.row[..c.row_len as usize],b"i:9007199254740993");assert_eq!(&c.column[..c.column_len as usize],b"one");assert!(c.row[c.row_len as usize..].iter().all(|v|*v==0));
        assert_eq!(c.action,2);assert_ne!(c.claim_id,0);
        let long="é".repeat(128);assert_eq!(long.len(),256);assert!(Page::new([long.as_str()].into_iter(),["列"].into_iter()).is_ok());
        assert_eq!(Page::new([format!("{long}x").as_str()].into_iter(),["列"].into_iter()).err(),Some(INVALID_SCHEMA));
        assert_eq!(Page::new(["bad\0key"].into_iter(),["one"].into_iter()).err(),Some(INVALID_SCHEMA));
    }
    #[test] fn delayed_first_accepted_then_one_actual_double_drawn_promotion(){
        let (mut book,l)=fixture();let t=Instant::now();let stamp=book.view("Table").unwrap().stamp;
        let first=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:true},t).unwrap().0;
        assert!(book.retire_native_pending(l.session,l.attachment,l.thread,Some(("Table",first))).is_empty());
        let reserve=book.offer_at("Table",stamp,l,a(),Gesture::Double{first},t+Duration::from_millis(100)).unwrap();
        assert_eq!(reserve,(0,None));assert_eq!(book.view("Table").unwrap().pending,Some(first));
        assert!(book.presented_at("Table",stamp,l,&[a(),b()],t+Duration::from_millis(120)).unwrap().is_none());
        let c=book.claim_at("Table",first,stamp.version(),stamp.source_epoch,l.thread,t+Duration::from_millis(130)).unwrap();
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        let (o,_)=book.reply("Table",c.claim_id,Reply::Selection{expected:stamp.version(),active:a()},l.thread).unwrap();
        assert_eq!((o.source_status,o.view_status,o.revision),(1,1,stamp.revision+1));
        let accepted=book.view("Table").unwrap().stamp;assert_eq!(book.view("Table").unwrap().pending,None);
        assert!(book.presented_at("Table",stamp,l,&[a(),b()],t+Duration::from_millis(160)).is_err());
        let second=book.presented_at("Table",accepted,l,&[a(),b()],t+Duration::from_millis(170)).unwrap().unwrap();
        assert!(second.0>first);assert!(second.1.contains("activate_double"));
        assert!(book.presented_at("Table",accepted,l,&[a(),b()],t+Duration::from_millis(171)).unwrap().is_none());
        let c=book.claim_at("Table",second.0,accepted.version(),accepted.source_epoch,l.thread,t+Duration::from_millis(190)).unwrap();
        assert_eq!(c.action,3);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();
        let third=book.offer_at("Table",accepted,l,a(),Gesture::Press{arm:true},t+Duration::from_millis(220)).unwrap();
        assert!(third.1.unwrap().contains(r#""op":"press""#));
    }
    #[test] fn delayed_double_reject_expiry_third_or_data_change_never_promotes(){
        for cancel in 0..4{
            let (mut book,l)=fixture();let t=Instant::now();let stamp=book.view("Table").unwrap().stamp;
            let first=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:true},t).unwrap().0;
            let c=book.claim_at("Table",first,stamp.version(),stamp.source_epoch,l.thread,t).unwrap();
            assert_eq!(book.offer_at("Table",stamp,l,a(),Gesture::Double{first},t+Duration::from_millis(40)).unwrap(),(0,None));
            if cancel==1{book.retire_native_pending(l.session,l.attachment,l.thread,None);}
            if cancel==2{book.replace_data("Table",stamp.version(),stamp.source_epoch+1,page(),Some(a())).unwrap();}
            if cancel==0{book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();}
            else{
                book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
                book.reply("Table",c.claim_id,Reply::Selection{expected:stamp.version(),active:a()},l.thread).unwrap();
            }
            let current=book.view("Table").unwrap().stamp;
            let now=if cancel==3{t+OFFER_LIFETIME+Duration::from_millis(41)}else{t+Duration::from_millis(90)};
            assert!(book.presented_at("Table",current,l,&[a(),b()],now).unwrap().is_none());
            assert_eq!(book.view("Table").unwrap().pending,None);assert!(!book.has_active_claims());
        }
    }
    #[test] fn ignored_expired_and_new_native_edge_never_strand_pending_or_claimed(){
        let (mut book,l)=fixture();let stamp=book.view("Table").unwrap().stamp;let t=Instant::now();
        let first=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:true},t).unwrap().0;
        assert_eq!(book.retire_native_pending(l.session,l.attachment+1,l.thread,None).len(),0);
        let wrong=std::thread::spawn(||std::thread::current().id()).join().unwrap();
        assert_eq!(book.retire_native_pending(l.session,l.attachment,wrong,None).len(),0);
        assert_eq!(book.claim_at("Table",first+1,stamp.version(),stamp.source_epoch,l.thread,t+OFFER_LIFETIME).err(),Some(STALE));
        assert_eq!(book.view("Table").unwrap().pending,Some(first));
        assert_eq!(book.claim_at("Table",first,stamp.version(),stamp.source_epoch,l.thread,t+OFFER_LIFETIME).err(),Some(STALE));
        assert_eq!(book.view("Table").unwrap().pending,None);
        let second=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:true},t+OFFER_LIFETIME).unwrap().0;
        assert!(second>first);assert_eq!(book.retire_native_pending(l.session,l.attachment,l.thread,None).len(),1);
        assert_eq!(book.claim_at("Table",second,stamp.version(),stamp.source_epoch,l.thread,t+OFFER_LIFETIME).err(),Some(STALE));
        let third=book.offer_at("Table",stamp,l,b(),Gesture::Press{arm:false},t+OFFER_LIFETIME).unwrap().0;
        let c=book.claim_at("Table",third,stamp.version(),stamp.source_epoch,l.thread,t+OFFER_LIFETIME).unwrap();
        assert!(!book.expire_pending("Table",t+OFFER_LIFETIME*5).unwrap());
        assert_eq!(book.retire_native_pending(l.session,l.attachment,l.thread,None).len(),0);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        assert!(book.has_active_claims());
        let (o,_)=book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();
        assert_eq!((o.terminal,o.source_status),(1,1));assert!(!book.has_active_claims());
        let fourth=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:false},t+OFFER_LIFETIME*5).unwrap().0;
        let fifth=book.offer_at("Table",stamp,l,a(),Gesture::Press{arm:false},t+OFFER_LIFETIME*6).unwrap().0;
        assert!(fifth>fourth);assert_eq!(book.view("Table").unwrap().pending,Some(fifth));
    }
    #[test] fn exact_retired_claim_terminal_and_native_lease_floor(){
        let (mut book,l)=fixture();
        let serial=offer(&mut book,l,a(),Gesture::Press{arm:true});let id=claim(&mut book,l,serial).claim_id;
        assert_eq!(book.check_reply_owner("Alien",id,l.thread),Err(STALE));
        assert_eq!(book.check_reply_owner("Table",id+1,l.thread),Err(STALE));
        let (mark,_)=book.reply("Table",id,Reply::MarkCommitted,l.thread).unwrap();assert_eq!(mark.terminal,0);
        let view=book.invalidate_live("Table").unwrap();assert!(!view.interactive);assert!(view.busy);
        let (done,_)=book.reply("Table",id,Reply::Command,l.thread).unwrap();assert_eq!((done.terminal,done.source_status,done.view_status),(1,1,2));assert!(!book.has_active_claims());
        let next=NativeLease{geometry_epoch:l.geometry_epoch+1,..l};book.preflight_native_scope("Table",next).unwrap();book.native_scope("Table",next).unwrap();draw(&mut book,next);
        book.detach_native("Table",l.session,l.attachment).unwrap();
        assert_eq!(book.preflight_native_scope("Table",NativeLease{geometry_epoch:next.geometry_epoch+1,..next}),Err(STALE));
        let fresh=NativeLease{attachment:next.attachment+1,geometry_epoch:1,focus_epoch:1,..next};book.native_scope("Table",fresh).unwrap();draw(&mut book,fresh);
        assert!(book.view("Table").unwrap().presented);
    }
    #[test] fn claim_one_use_alien_and_exact_stale(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});
        assert_eq!(book.claim("Alien",s,ver(101,1),1,l.thread).err(),Some(UNKNOWN_CONTROL));
        assert_eq!(book.claim("Table",s+1,ver(101,1),1,l.thread).err(),Some(STALE));
        let wrong=std::thread::spawn(||std::thread::current().id()).join().unwrap();
        assert_eq!(book.claim("Table",s,ver(101,1),1,wrong).err(),Some(WRONG_THREAD));
        assert_eq!(book.view("Table").unwrap().pending,Some(s));
        assert_eq!(book.claim("Table",s,ver(101,2),1,l.thread).err(),Some(STALE));
        assert_eq!(book.view("Table").unwrap().pending,None);
        assert_eq!(book.claim("Table",s,ver(101,1),1,l.thread).err(),Some(STALE));
        let t=offer(&mut book,l,a(),Gesture::Press{arm:true});assert_ne!(s,t);let c=claim(&mut book,l,t);
        assert!(book.has_active_claims());assert_eq!(book.claim("Table",t,ver(101,1),1,l.thread).err(),Some(STALE));
        assert_eq!(book.reply("Alien",c.claim_id,Reply::Reject,l.thread).err(),Some(STALE));assert!(book.has_active_claims());
        let (r,_)=book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();assert_eq!((r.terminal,r.source_status,r.view_status),(1,0,0));assert!(!book.has_active_claims());
        assert_eq!(book.reply("Table",c.claim_id,Reply::Command,l.thread).err(),Some(STALE));
    }
    #[test] fn first_accepted_selection_then_exact_double_and_third_press(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
        let (mark,_)=book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();assert_eq!((mark.terminal,mark.source_status,mark.view_status),(0,1,3));
        let (done,v)=book.reply("Table",c.claim_id,Reply::Selection{expected:ver(101,1),active:a()},l.thread).unwrap();
        assert_eq!((done.terminal,done.source_status,done.view_status,done.revision),(1,1,1,2));let v=v.unwrap();assert_eq!(v.active,Some(a()));assert_eq!(v.accepted_first,Some(s));assert!(!v.presented);
        // A pending/undrawn geometry is never authoritative. Exact first pair
        // remains armed only after the subsequent actual present.
        draw(&mut book,l);let d=offer(&mut book,l,a(),Gesture::Double{first:s});let c=claim(&mut book,l,d);assert_eq!(c.action,3);
        book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();assert_eq!(book.view("Table").unwrap().accepted_first,None);
        let t=offer(&mut book,l,a(),Gesture::Press{arm:true});assert_eq!(claim(&mut book,l,t).action,2);
    }
    #[test] fn wrong_double_and_unrelated_selection_retire_pair(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
        book.reply("Table",c.claim_id,Reply::Selection{expected:ver(101,1),active:a()},l.thread).unwrap();draw(&mut book,l);
        let stamp=book.view("Table").unwrap().stamp;
        assert_eq!(book.offer("Table",stamp,l,b(),Gesture::Double{first:s}).err(),Some(STALE));
        assert_eq!(book.view("Table").unwrap().accepted_first,None);
        let t=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,t);book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();
        let (_,changed)=book.select("Table",ver(101,2),Some(a())).unwrap();assert!(!changed);assert_eq!(book.view("Table").unwrap().accepted_first,Some(t));
        book.select("Table",ver(101,2),Some(b())).unwrap();assert_eq!(book.view("Table").unwrap().accepted_first,None);assert!(!book.view("Table").unwrap().presented);
    }
    #[test] fn actual_per_cell_visibility_and_broken_geometry_fail_closed(){
        let (mut book,l)=fixture();let stamp=book.view("Table").unwrap().stamp;
        assert_eq!(book.offer("Table",stamp,l,cell("u:18446744073709551615","one"),Gesture::Press{arm:true}).err(),Some(STALE));
        assert_eq!(book.presented("Table",stamp,l,&[a()]),Err(STALE));
        assert_eq!(book.presented("Table",stamp,l,&[a(),b()]),Err(STALE));
        let new=NativeLease{geometry_epoch:2,..l};book.native_scope("Table",new).unwrap();draw(&mut book,new);
        assert_eq!(book.native_scope("Table",l).err(),Some(STALE));assert_eq!(book.detach_native("Table",9,1).err(),Some(STALE));
        assert!(book.view("Table").unwrap().presented);
        book.detach_native("Table",10,1).unwrap();assert_eq!(book.native_scope("Table",new).err(),Some(STALE));
        let rebound=NativeLease{attachment:2,geometry_epoch:1,..new};book.native_scope("Table",rebound).unwrap();draw(&mut book,rebound);
        assert_eq!(book.presented("Table",stamp,l,&[a()]),Err(STALE));assert!(book.view("Table").unwrap().presented);
    }
    #[test] fn committed_command_survives_native_scope_and_tree_replacement_without_replay(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        let hidden=NativeLease{focus_epoch:2,interactive:false,..l};book.native_scope("Table",hidden).unwrap();
        assert!(book.has_active_claims());book.retire_all();assert!(book.has_active_claims());
        book.install("Table",ver(102,1),2,page(),caps(),None).unwrap();let newer=NativeLease{session:11,..l};book.native_scope("Table",newer).unwrap();draw(&mut book,newer);
        let stamp=book.view("Table").unwrap().stamp;
        assert_eq!(book.offer("Table",stamp,newer,a(),Gesture::Press{arm:true}).err(),Some(BUSY));
        let (done,view)=book.reply("Table",c.claim_id,Reply::Selection{expected:ver(101,1),active:a()},l.thread).unwrap();
        assert_eq!((done.terminal,done.source_status,done.view_status),(1,1,2));assert!(view.is_none());assert!(!book.has_active_claims());assert_eq!(book.view("Table").unwrap().active,None);
        assert_ne!(offer(&mut book,newer,a(),Gesture::Press{arm:true}),s);
    }
    #[test] fn source_revision_data_epoch_and_abandonment(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Select);let c=claim(&mut book,l,s);
        let v=book.replace_data("Table",ver(101,1),2,page(),None).unwrap();assert_eq!((v.stamp.revision,v.stamp.data_epoch,v.stamp.source_epoch),(2,2,2));
        assert_eq!(book.replace_data("Table",ver(101,2),1,page(),None).err(),Some(STALE));
        let (done,_)=book.reply("Table",c.claim_id,Reply::Abandon,l.thread).unwrap();assert_eq!((done.source_status,done.view_status),(2,2));assert!(!book.has_active_claims());
        draw(&mut book,l);let s=offer(&mut book,l,b(),Gesture::Press{arm:false});let c=claim(&mut book,l,s);book.reply("Table",c.claim_id,Reply::Selection{expected:ver(101,2),active:b()},l.thread).unwrap();
        assert_eq!(book.view("Table").unwrap().accepted_first,None);draw(&mut book,l);
        assert_eq!(book.offer("Table",book.view("Table").unwrap().stamp,l,a(),Gesture::Copy).err(),Some(STALE));
        let copy=offer(&mut book,l,b(),Gesture::Copy);let c=claim(&mut book,l,copy);assert_eq!(c.action,5);
        book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();let en=offer(&mut book,l,b(),Gesture::Enter);assert_eq!(claim(&mut book,l,en).action,4);
    }

    #[test] fn explicit_abandon_retired_current_source_requires_verified_full_replace(){
        let (mut book,l)=fixture();let first=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,first);
        let stamp=book.view("Table").unwrap().stamp;
        assert!(book.claim_targets_live_page("Table",c.claim_id));
        assert!(!book.claim_targets_live_page("other",c.claim_id));
        assert_eq!(book.offer("Table",stamp,l,a(),Gesture::Double{first}),Ok((0,None)));
        let (out,v)=book.reply("Table",c.claim_id,Reply::Abandon,l.thread).unwrap();let v=v.unwrap();
        assert_eq!((out.terminal,out.source_status,out.view_status),(1,2,2));
        assert!(!v.interactive&&!v.presented&&!v.busy);assert_eq!((v.pending,v.accepted_first),(None,None));
        assert_eq!(book.reply("Table",c.claim_id,Reply::Abandon,l.thread).err(),Some(STALE));
        assert_eq!(book.presented("Table",stamp,l,&[a(),b()]).err(),Some(STALE));
        assert_eq!(book.offer("Table",stamp,l,a(),Gesture::Press{arm:true}).err(),Some(STALE));
        assert_eq!(book.select("Table",stamp.version(),None).err(),Some(STALE));
        assert_eq!(book.replace_data("Table",stamp.version(),stamp.source_epoch,page(),None).err(),Some(STALE));
        let new=NativeLease{geometry_epoch:2,focus_epoch:2,..l};let (v,_)=book.native_scope("Table",new).unwrap();
        assert!(!v.interactive&&!v.presented);assert_eq!(book.presented("Table",v.stamp,new,&[a(),b()]).err(),Some(STALE));
        let v=book.replace_data("Table",v.stamp.version(),stamp.source_epoch+1,page(),Some(a())).unwrap();
        assert!(v.interactive&&!v.presented);assert_eq!(book.offer("Table",v.stamp,new,a(),Gesture::Press{arm:true}).err(),Some(STALE));
        draw(&mut book,new);let next=offer(&mut book,new,a(),Gesture::Press{arm:true});assert_ne!(next,first);
    }
    #[test] fn abandon_after_known_partial_commit_preserves_source_truth_and_retires_same_page(){
        let (mut book,l)=fixture();let serial=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,serial);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        // A legitimate owner loop may change selection/native scope before the
        // uncertain remainder is known. It is still the same source data page.
        book.select("Table",ver(101,1),Some(b())).unwrap();
        let n=NativeLease{focus_epoch:2,..l};book.native_scope("Table",n).unwrap();draw(&mut book,n);
        let (out,v)=book.reply("Table",c.claim_id,Reply::Abandon,l.thread).unwrap();let v=v.unwrap();
        assert_eq!((out.terminal,out.source_status,out.view_status),(1,1,2));assert!(!v.interactive&&!v.presented&&!v.busy);
        assert_eq!(v.active,Some(b()));assert!(!book.has_active_claims());
        assert_eq!(book.presented("Table",v.stamp,n,&[a(),b()]).err(),Some(STALE));
    }
    #[test] fn abandon_of_old_claim_does_not_poison_new_page_or_new_tree(){
        for new_tree in [false,true]{
            let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
            let new=if new_tree{
                book.retire_all();book.install("Table",ver(102,1),2,page(),caps(),None).unwrap();
                let n=NativeLease{session:11,..l};book.native_scope("Table",n).unwrap();n
            }else{book.replace_data("Table",ver(101,1),2,page(),None).unwrap();l};
            assert!(!book.claim_targets_live_page("Table",c.claim_id));
            let (out,_)=book.reply("Table",c.claim_id,Reply::Abandon,l.thread).unwrap();
            assert_eq!((out.source_status,out.view_status),(2,2));assert!(book.view("Table").unwrap().interactive);draw(&mut book,new);
            let next=offer(&mut book,new,b(),Gesture::Press{arm:false});assert_ne!(next,s);
        }
    }
    #[test] fn verified_no_effect_reject_and_known_command_ack_do_not_fence_page(){
        let (mut book,l)=fixture();let s=offer(&mut book,l,a(),Gesture::Press{arm:true});let c=claim(&mut book,l,s);
        let (out,v)=book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();let v=v.unwrap();
        assert_eq!((out.source_status,out.view_status),(0,0));assert!(v.interactive&&v.presented);
        let s=offer(&mut book,l,b(),Gesture::Press{arm:false});let c=claim(&mut book,l,s);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();let (out,v)=book.reply("Table",c.claim_id,Reply::Command,l.thread).unwrap();
        assert_eq!((out.source_status,out.view_status),(1,0));assert!(v.unwrap().interactive);
    }

    fn icon_fixture(drawn:bool)->(Book,NativeLease){
        let mut book=Book::default();let l=lease();
        book.install("Table",ver(101,1),1,page().with_icon_actions([a()].into_iter()).unwrap(),caps(),None).unwrap();
        let (v,_)=book.native_scope("Table",l).unwrap();let icons=if drawn{vec![a()]}else{vec![]};
        book.presented_parts("Table",v.stamp,l,&[a(),b()],&icons).unwrap();(book,l)
    }
    #[test] fn icon_only_exact_presented_authority_and_distinct_claim(){
        let (mut book,l)=icon_fixture(true);let v=book.view("Table").unwrap();
        assert_eq!(book.offer("Table",v.stamp,l,b(),Gesture::PressIcon).err(),Some(STALE));
        let (serial,json)=book.offer("Table",v.stamp,l,a(),Gesture::PressIcon).unwrap();
        assert!(json.unwrap().contains(r#""op":"press_icon""#));
        let raw=claim(&mut book,l,serial);assert_eq!(raw.action,6);
        assert_eq!(book.claim("Table",serial,v.stamp.version(),v.stamp.source_epoch,l.thread).err(),Some(STALE));
        // An icon release never arms or reserves a double, even when ordinary
        // body double activation is explicitly enabled on the same cell.
        assert_eq!(book.offer("Table",v.stamp,l,a(),Gesture::Double{first:serial}).err(),Some(BUSY));
        book.reply("Table",raw.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        let (o,state)=book.reply("Table",raw.claim_id,Reply::Selection{expected:v.stamp.version(),active:a()},l.thread).unwrap();
        let state=state.unwrap();assert_eq!((o.source_status,o.view_status),(1,1));assert_eq!(state.active,Some(a()));assert!(state.accepted_first.is_none());
        book.presented_parts("Table",state.stamp,l,&[a(),b()],&[a()]).unwrap();
        assert_eq!(book.offer("Table",state.stamp,l,a(),Gesture::Double{first:serial}).err(),Some(STALE));
        let ordinary=offer(&mut book,l,a(),Gesture::Press{arm:true});let ordinary=claim(&mut book,l,ordinary);assert_eq!(ordinary.action,2);
    }
    #[test] fn declared_but_clipped_or_absent_drawn_icon_has_no_claim(){
        let (mut book,l)=icon_fixture(false);let v=book.view("Table").unwrap();
        assert_eq!(book.offer("Table",v.stamp,l,a(),Gesture::PressIcon).err(),Some(STALE));
        // This is a different explicit body gesture, not fallback from the icon.
        let id=offer(&mut book,l,a(),Gesture::Press{arm:false});let c=claim(&mut book,l,id);assert_eq!(c.action,2);
        book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();
        let mut book=Book::default();let no_press=Capabilities{press:false,double:false,..caps()};
        assert_eq!(book.install("Table",ver(101,1),1,page().with_icon_actions([a()].into_iter()).unwrap(),no_press,None).err(),Some(INVALID_SCHEMA));
    }
    #[test] fn icon_geometry_aba_or_forged_visible_subset_blocks_old_receipt(){
        let (mut book,l)=icon_fixture(true);let v=book.view("Table").unwrap();let id=offer(&mut book,l,a(),Gesture::PressIcon);
        // No source command may survive an actual changed icon region without
        // a newer exact native geometry incarnation.
        assert_eq!(book.presented_parts("Table",v.stamp,l,&[a(),b()],&[]).err(),Some(STALE));
        assert_eq!(book.claim("Table",id,v.stamp.version(),v.stamp.source_epoch,l.thread).err(),Some(STALE));
        assert!(!book.view("Table").unwrap().interactive);
        let n=NativeLease{geometry_epoch:l.geometry_epoch+1,..l};let (v,_)=book.native_scope("Table",n).unwrap();
        book.presented_parts("Table",v.stamp,n,&[a(),b()],&[a()]).unwrap();let next=offer(&mut book,n,a(),Gesture::PressIcon);assert_ne!(next,id);
        let (mut bad,l)=icon_fixture(true);let s=bad.view("Table").unwrap().stamp;
        assert_eq!(bad.presented_parts("Table",s,l,&[a(),b()],&[b()]).err(),Some(INVALID_SCHEMA));
        assert!(!bad.view("Table").unwrap().interactive);
    }
    #[test] fn old_icon_claim_never_retires_replaced_plain_source_page(){
        let (mut book,l)=icon_fixture(true);let v=book.view("Table").unwrap();let id=offer(&mut book,l,a(),Gesture::PressIcon);let c=claim(&mut book,l,id);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        let new=book.replace_data("Table",v.stamp.version(),v.stamp.source_epoch+1,page(),None).unwrap();assert!(!new.presented);
        assert!(!book.claim_targets_live_page("Table",c.claim_id));
        let (out,_)=book.reply("Table",c.claim_id,Reply::Abandon,l.thread).unwrap();assert_eq!((out.source_status,out.view_status),(1,2));
        draw(&mut book,l);let current=book.view("Table").unwrap();assert!(current.interactive);
        assert_eq!(book.offer("Table",current.stamp,l,a(),Gesture::PressIcon).err(),Some(STALE));
        assert_ne!(offer(&mut book,l,a(),Gesture::Press{arm:false}),id);
    }

    fn region_fixture(drawn:bool)->(Book,NativeLease){
        let mut book=Book::default();let l=lease();
        let p=page().with_icon_actions([b()].into_iter()).unwrap().with_region_actions([a()].into_iter()).unwrap();
        book.install("Table",ver(101,1),1,p,caps(),None).unwrap();
        let (v,_)=book.native_scope("Table",l).unwrap();let regions=if drawn{vec![a()]}else{vec![]};
        book.presented_regions("Table",v.stamp,l,&[a(),b()],&[b()],&regions).unwrap();(book,l)
    }
    #[test] fn region_is_distinct_exact_one_use_command_and_never_arms_double(){
        let (mut book,l)=region_fixture(true);let v=book.view("Table").unwrap();
        assert_eq!(book.offer("Table",v.stamp,l,b(),Gesture::PressRegion).err(),Some(STALE));
        assert_eq!(book.offer("Table",v.stamp,l,a(),Gesture::PressIcon).err(),Some(STALE));
        let (serial,json)=book.offer("Table",v.stamp,l,a(),Gesture::PressRegion).unwrap();
        assert!(json.unwrap().contains(r#""op":"press_region""#));
        let raw=claim(&mut book,l,serial);assert_eq!(raw.action,7);
        assert_eq!(book.claim("Table",serial,v.stamp.version(),v.stamp.source_epoch,l.thread).err(),Some(STALE));
        assert_eq!(book.offer("Table",v.stamp,l,a(),Gesture::Double{first:serial}).err(),Some(BUSY));
        book.reply("Table",raw.claim_id,Reply::MarkCommitted,l.thread).unwrap();
        let (o,state)=book.reply("Table",raw.claim_id,Reply::Selection{expected:v.stamp.version(),active:a()},l.thread).unwrap();
        let state=state.unwrap();assert_eq!((o.source_status,o.view_status),(1,1));assert_eq!(state.active,Some(a()));assert!(state.accepted_first.is_none());
        book.presented_regions("Table",state.stamp,l,&[a(),b()],&[b()],&[a()]).unwrap();
        assert_eq!(book.offer("Table",state.stamp,l,a(),Gesture::Double{first:serial}).err(),Some(STALE));
        let body=offer(&mut book,l,a(),Gesture::Press{arm:false});let c=claim(&mut book,l,body);assert_eq!(c.action,2);
        book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();
        let icon=offer(&mut book,l,b(),Gesture::PressIcon);assert_eq!(claim(&mut book,l,icon).action,6);
    }
    #[test] fn region_visibility_membership_and_capabilities_are_independent(){
        assert!(page().with_region_actions([a(),a()].into_iter()).is_err());
        assert!(page().with_icon_actions([a()].into_iter()).unwrap().with_region_actions([a()].into_iter()).is_err());
        assert!(page().with_region_actions([a()].into_iter()).unwrap().with_icon_actions([a()].into_iter()).is_err());
        let mut blank=Book::default();let no_press=Capabilities{press:false,double:false,..caps()};
        assert_eq!(blank.install("Table",ver(101,1),1,page().with_region_actions([a()].into_iter()).unwrap(),no_press,None).err(),Some(INVALID_SCHEMA));
        let (mut book,l)=region_fixture(false);let v=book.view("Table").unwrap();
        assert_eq!(book.offer("Table",v.stamp,l,a(),Gesture::PressRegion).err(),Some(STALE));
        // A deliberately independent body press is allowed, never a region fallback.
        let body=offer(&mut book,l,a(),Gesture::Press{arm:false});let c=claim(&mut book,l,body);assert_eq!(c.action,2);
        book.reply("Table",c.claim_id,Reply::Reject,l.thread).unwrap();
        let (mut bad,l)=region_fixture(true);let v=bad.view("Table").unwrap();
        assert_eq!(bad.presented_regions("Table",v.stamp,l,&[a(),b()],&[b()],&[b()]).err(),Some(INVALID_SCHEMA));
        assert!(!bad.view("Table").unwrap().interactive);
    }
    #[test] fn region_clip_geometry_change_retires_unclaimed_and_old_claim_not_new_page(){
        let (mut book,l)=region_fixture(true);let v=book.view("Table").unwrap();let id=offer(&mut book,l,a(),Gesture::PressRegion);
        assert_eq!(book.presented_regions("Table",v.stamp,l,&[a(),b()],&[b()],&[]).err(),Some(STALE));
        assert_eq!(book.claim("Table",id,v.stamp.version(),v.stamp.source_epoch,l.thread).err(),Some(STALE));
        let n=NativeLease{geometry_epoch:l.geometry_epoch+1,..l};let (v,_)=book.native_scope("Table",n).unwrap();
        book.presented_regions("Table",v.stamp,n,&[a(),b()],&[b()],&[a()]).unwrap();
        let next=offer(&mut book,n,a(),Gesture::PressRegion);assert_ne!(next,id);let c=claim(&mut book,n,next);
        book.reply("Table",c.claim_id,Reply::MarkCommitted,n.thread).unwrap();
        let newer=book.replace_data("Table",v.stamp.version(),v.stamp.source_epoch+1,page(),None).unwrap();assert!(!newer.presented);
        assert!(!book.claim_targets_live_page("Table",c.claim_id));
        let (out,_)=book.reply("Table",c.claim_id,Reply::Abandon,n.thread).unwrap();assert_eq!((out.source_status,out.view_status),(1,2));
        draw(&mut book,n);let current=book.view("Table").unwrap();assert!(current.interactive);
        assert_eq!(book.offer("Table",current.stamp,n,a(),Gesture::PressRegion).err(),Some(STALE));
    }
}
