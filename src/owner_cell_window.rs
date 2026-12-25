// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Isolated owner-cell window request protocol. One bounded read-only lane
//! per exact live table. No action authority, provider calls, cursor, raw ABI,
//! hidden fetch or source mutation. The existing owner-cell Book remains the
//! sole business command authority. The host must publish a prepared window
//! and its existing Book/Spec together in one FIFO transaction.
use crate::{Code,BAD_ARGUMENT,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,WRONG_THREAD};
use crate::data_nav::{Column,Row,owner::Version};
use crate::owner_cell::{Cell,valid_key};
use crate::owner_cell_presentation::Presentation;
use extent::Extents;
use std::{collections::{HashMap,HashSet},io::{self,Write},sync::{Arc,atomic::{AtomicU64,Ordering}},thread::ThreadId,time::{Duration,Instant}};

pub(crate) const HEADER_DIP:u32=28;
const MAX_PAGE:usize=4096;
const MAX_COLUMNS:usize=64;
const REQUEST_LIFETIME:Duration=Duration::from_secs(2);
static REQUEST_SERIAL:AtomicU64=AtomicU64::new(1);
static READ_CLAIM:AtomicU64=AtomicU64::new(1);
fn next(counter:&AtomicU64)->Result<u64,Code>{counter.try_update(Ordering::Relaxed,Ordering::Relaxed,|v|v.checked_add(1)).map_err(|_|OUT_OF_RANGE)}
fn label(s:&str)->bool{s.len()<=4096&&!s.contains('\0')}

#[derive(Clone,Copy,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct OrderStamp{pub source_epoch:u64,pub order_epoch:u64,pub content_revision:u64,pub extent_epoch:u64}
impl OrderStamp{fn valid(self)->bool{self.source_epoch!=0&&self.order_epoch!=0&&self.content_revision!=0&&self.extent_epoch!=0}}
#[derive(Clone,Debug,serde::Serialize)]
pub(crate) struct Order{
    pub stamp:OrderStamp,pub total:u64,pub extents:Extents,pub capacity:u32,
    pub columns:Vec<Column>,pub sort:Option<(String,bool)>,
}
impl Order{
    pub(crate) fn extent(&self)->Result<f64,Code>{
        Ok(self.extents.validate(self.stamp,self.total)?+f64::from(HEADER_DIP))
    }
    pub(crate) fn row_extent(&self,index:u64)->Option<(f64,f64)>{self.extents.row(self.total,index)}
    pub(crate) fn prefix(&self,index:u64)->Option<f64>{self.extents.prefix(self.total,index)}
    pub(crate) fn width(&self)->f64{self.columns.iter().map(|c|f64::from(c.width)).sum()}
    pub(crate) fn validate(&self)->Result<(),Code>{
        if let Some(p)=self.extents.intrinsic(){p.validate(self.total,self.columns.len())?;}else{self.extent()?;}
        if !self.stamp.valid()||self.capacity==0||self.capacity as usize>MAX_PAGE||self.columns.len()>MAX_COLUMNS||
            (self.total>0&&self.columns.is_empty()){return Err(INVALID_SCHEMA)}
        let mut keys=HashSet::new();
        for c in &self.columns{
            if !valid_key(&c.key)||!label(&c.label)||!c.width.is_finite()||!(28. ..=4096.).contains(&c.width)||c.editable||!keys.insert(c.key.as_str()){return Err(INVALID_SCHEMA)}
        }
        if self.sort.as_ref().is_some_and(|(k,_)|!keys.contains(k.as_str())){return Err(INVALID_SCHEMA)}
        if self.width()>f64::from(crate::model::MAX_GEOMETRY){return Err(OUT_OF_RANGE)}
        Ok(())
    }
    fn same_schema(&self,other:&Self)->bool{
        self.columns.len()==other.columns.len()&&self.sort==other.sort&&
        self.columns.iter().zip(&other.columns).all(|(a,b)|a.key==b.key&&a.label==b.label&&a.editable==b.editable)
    }
    fn same_widths(&self,other:&Self)->bool{
        self.columns.len()==other.columns.len()&&self.columns.iter().zip(&other.columns).all(|(a,b)|a.width.to_bits()==b.width.to_bits())
    }
    fn successor(&self,new:&Self)->Result<(),Code>{
        new.validate()?;
        if self.extents.intrinsic().is_some()!=new.extents.intrinsic().is_some(){return Err(crate::UNSUPPORTED)}
        let a=self.stamp;let b=new.stamp;
        if b.source_epoch<a.source_epoch||b.order_epoch<a.order_epoch||b.content_revision<a.content_revision||
            b.extent_epoch<a.extent_epoch||b==a{return Err(STALE)}
        // Source/schema/order changes retire every old measured extent and
        // membership authority. Values-only and layout-only refresh separate.
        if (b.source_epoch!=a.source_epoch||new.total!=self.total||new.capacity!=self.capacity||!new.same_schema(self))
            &&b.order_epoch<=a.order_epoch{return Err(STALE)}
        if (b.source_epoch!=a.source_epoch||b.order_epoch!=a.order_epoch)&&
            (b.extent_epoch<=a.extent_epoch||b.content_revision<=a.content_revision){return Err(STALE)}
        let width_changed=!self.same_widths(new);
        let geometry_changed=!self.extents.same_geometry(&new.extents);
        if (width_changed||geometry_changed)&&b.extent_epoch<=a.extent_epoch{return Err(STALE)}
        // Layout-only resize is not source order or content mutation. For
        // measured mode it requires a fresh measured layout attestation even
        // when every numeric height happen to stay identical.
        let quantum_changed=self.extents.quantum()!=new.extents.quantum();
        let same_content_order=b.source_epoch==a.source_epoch&&b.order_epoch==a.order_epoch&&b.content_revision==a.content_revision;
        if b.source_epoch==a.source_epoch&&self.extents.layout_epoch().zip(new.extents.layout_epoch()).is_some_and(|(old,next)|
            (width_changed||quantum_changed||(same_content_order&&geometry_changed))&&next<=old){return Err(STALE)}
        if b.source_epoch==a.source_epoch&&self.extents.layout_epoch().zip(new.extents.layout_epoch()).is_some_and(|(a,b)|b<a){return Err(STALE)}
        Ok(())
    }
}
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq,serde::Serialize)]
pub(crate) struct Range{pub start:u64,pub count:u32}
impl Range{
    pub(crate) fn end(self)->Option<u64>{self.start.checked_add(u64::from(self.count))}
    pub(crate) fn contains(self,index:u64)->bool{index>=self.start&&self.end().is_some_and(|end|index<end)}
    pub(crate) fn covers(self,other:Self)->bool{other.count==0||self.start<=other.start&&self.end().zip(other.end()).is_some_and(|(a,b)|a>=b)}
    pub(crate) fn validate(self,order:&Order)->Result<(),Code>{
        if self.count>order.capacity||self.end().is_none_or(|end|end>order.total)||
            (self.count==0&&self.start!=0){return Err(OUT_OF_RANGE)}
        if order.extents.intrinsic().is_some()&&(extent::OrdinalPosition{top:self.start,total:order.total,capacity:order.capacity}).requested()?!=self{return Err(INVALID_SCHEMA)}
        Ok(())
    }
}
#[derive(Clone,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct Anchor{pub cell:Cell,pub index:u64,pub order_epoch:u64}
impl Anchor{
    fn validate(&self,order:&Order)->Result<(),Code>{
        if !self.cell.valid()||self.index>=order.total||self.order_epoch!=order.stamp.order_epoch||
            !order.columns.iter().any(|c|c.key==self.cell.column){return Err(INVALID_SCHEMA)}Ok(())
    }
    pub(crate) fn visible_cell(&self,page:Range)->Option<Cell>{page.contains(self.index).then(||self.cell.clone())}
}
/// Exact page identity/value admission; existing owner Snapshot + presentation
/// validators remain mandatory at the host publication boundary.
pub(crate) fn validate_rows(order:&Order,range:Range,rows:&[Row],anchor:Option<&Anchor>)->Result<(),Code>{
    range.validate(order)?;
    if rows.len()!=range.count as usize{return Err(INVALID_SCHEMA)}
    let mut keys=HashSet::with_capacity(rows.len());
    for (i,r) in rows.iter().enumerate(){
        if !valid_key(&r.key)||!keys.insert(r.key.as_str())||r.cells.len()!=order.columns.len()||!r.cells.iter().all(|s|label(s)){return Err(INVALID_SCHEMA)}
        if anchor.is_some_and(|a|a.cell.row==r.key&&range.start+i as u64!=a.index){return Err(STALE)}
    }
    if let Some(a)=anchor{
        a.validate(order)?;
        if range.contains(a.index)&&rows[(a.index-range.start) as usize].key!=a.cell.row{return Err(STALE)}
    }
    // Reuse the owner envelope budget for actual escaped row values; no
    // allocation of another unbounded encoded snapshot.
    struct Budget(usize);
    impl Write for Budget{
        fn write(&mut self,b:&[u8])->io::Result<usize>{
            self.0=self.0.checked_add(b.len()).filter(|v|*v<=crate::data_nav::owner::MAX_SNAPSHOT_BYTES).ok_or_else(||io::Error::other("owner window row budget"))?;Ok(b.len())
        }
        fn flush(&mut self)->io::Result<()>{Ok(())}
    }
    serde_json::to_writer(Budget(0),rows).map_err(|_|OUT_OF_RANGE)
}
/// Same-order source content cannot move a key or change an overlapping
/// value while advertising the same content_revision. O(old+new window).
/// Host checks equivalent sparse presentation/asset identities at common
/// positions before preparing its full candidate; no unbounded history.
pub(crate) fn validate_overlap(old:Range,previous:&[Row],new:Range,rows:&[Row])->Result<(),Code>{
    validate_overlap_membership(old,previous,new,rows)?;
    // Membership is now exact at every overlap; only the authoritative
    // content revision may change values.
    let end=old.end().zip(new.end()).map(|(a,b)|a.min(b)).ok_or(OUT_OF_RANGE)?;
    for i in old.start.max(new.start)..end{
        if previous[(i-old.start) as usize].cells!=rows[(i-new.start) as usize].cells{return Err(STALE)}
    }
    Ok(())
}
/// A content-only source publication still cannot change same-order
/// membership. The host supplies the existing exact canonical prior page,
/// not a caller-supplied history or guessed row identifier.
pub(crate) fn validate_overlap_membership(old:Range,previous:&[Row],new:Range,rows:&[Row])->Result<(),Code>{
    if previous.len()!=old.count as usize||rows.len()!=new.count as usize||old.end().is_none()||new.end().is_none(){return Err(INVALID_SCHEMA)}
    let map:HashMap<_,_>=previous.iter().enumerate().map(|(i,r)|(r.key.as_str(),old.start+i as u64)).collect();
    for (i,r) in rows.iter().enumerate(){
        let pos=new.start+i as u64;
        if map.get(r.key.as_str()).is_some_and(|prior|*prior!=pos){return Err(STALE)}
        if old.contains(pos)&&previous[(pos-old.start) as usize].key!=r.key{return Err(STALE)}
    }
    Ok(())
}

pub(crate) fn validate_presentation(order:&Order,range:Range,p:Option<&Presentation>)->Result<(),Code>{
    if let Some(p)=p{
        // First actual intrinsic profile is plain text; do not silently
        // drop authored icon/style/hint/height policy or guess holder fit.
        if order.extents.intrinsic().is_some(){return Err(crate::UNSUPPORTED)}
        // Canonical local presentation is calculated from the single known
        // source height -> f32 conversion and the same accumulated f64
        // prefix as Presentation. Tolerance applies only to actual drawn
        // geometry, never to conflicting authored metadata.
        let mut prefix=0f64;
        for i in 0..range.count as usize{
            let (_,height)=order.row_extent(range.start+i as u64).ok_or(STALE)?;
            let local=height as f32;
            if p.row_extent(i).is_none_or(|(p_top,p_h)|p_top!=prefix||p_h!=local){return Err(INVALID_SCHEMA)}
            prefix+=f64::from(local);
        }
        if p.row_extent(range.count as usize).is_some(){return Err(INVALID_SCHEMA)}
    }
    Ok(())
}
/// Same-content overlapping source decorations and their canonical artwork
/// cannot silently change under a page request. Only the complete explicit
/// content revision may author different values or presentation.
pub(crate) fn validate_overlap_presentation(old:Range,prior:Option<&Presentation>,new:Range,next:Option<&Presentation>,columns:usize)->Result<(),Code>{
    let start=old.start.max(new.start);
    let end=old.end().zip(new.end()).map(|(a,b)|a.min(b)).ok_or(OUT_OF_RANGE)?;
    for i in start..end{
        for c in 0..columns{
            let a=prior.and_then(|p|p.cell((i-old.start) as usize,c));
            let b=next.and_then(|p|p.cell((i-new.start) as usize,c));
            if a!=b{return Err(STALE)}
            if let Some(key)=a.and_then(|d|d.icon.as_deref()){
                if prior.and_then(|p|p.asset(key))!=next.and_then(|p|p.asset(key)){return Err(STALE)}
            }
        }
    }
    Ok(())
}

#[derive(Clone,Copy,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct PageVersion{pub version:Version,pub data_epoch:u64}
impl PageVersion{
    fn valid(self)->bool{self.version.generation!=0&&self.version.revision!=0&&self.data_epoch!=0}
    fn next_data(self)->Result<Self,Code>{Ok(Self{version:Version{generation:self.version.generation,revision:self.version.revision.checked_add(1).ok_or(OUT_OF_RANGE)?},data_epoch:self.data_epoch.checked_add(1).ok_or(OUT_OF_RANGE)?})}
    fn next_selection(self)->Result<Self,Code>{Ok(Self{version:Version{generation:self.version.generation,revision:self.version.revision.checked_add(1).ok_or(OUT_OF_RANGE)?},..self})}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct Binding{pub session:u64,pub attachment:u64,pub thread:ThreadId}
impl Binding{fn valid(self)->bool{self.session!=0&&self.attachment!=0}}
/// Exact trusted native presentation geometry/activation, independent of
/// interactive focus. A passive visible Drawn may request data, never action.
#[derive(Clone,Copy,Debug,PartialEq)]
pub(crate) struct Drawn{
    pub binding:Binding,pub activation:u64,pub viewport_epoch:u64,pub input_epoch:u64,pub focus_epoch:u64,pub frame:u64,
    pub viewport:[f64;4],pub body_clip:[f64;4],pub offset:[f64;2],pub max:[f64;2],pub visible:bool,pub focused:bool,
}
fn finite_rect(r:[f64;4])->bool{r.iter().all(|v|v.is_finite())&&r[2]>=0.&&r[3]>=0.}
fn contained(outer:[f64;4],r:[f64;4])->bool{finite_rect(outer)&&finite_rect(r)&&r[0]>=outer[0]&&r[1]>=outer[1]&&r[0]+r[2]<=outer[0]+outer[2]&&r[1]+r[3]<=outer[1]+outer[3]}
fn near(a:f64,b:f64)->bool{a.is_finite()&&b.is_finite()&&(a-b).abs()<=0.25}
impl Drawn{
    fn same_context(self,other:Self)->bool{Self{frame:other.frame,..self}==other}
    fn same_geometry(self,other:Self)->bool{
        self.viewport==other.viewport&&self.body_clip==other.body_clip&&self.offset==other.offset&&self.max==other.max&&self.visible==other.visible
    }
    fn validate(self,order:&Order)->Result<(),Code>{
        if !self.binding.valid()||self.activation==0||self.viewport_epoch==0||self.focus_epoch==0||self.frame==0||!self.visible||
            !finite_rect(self.viewport)||self.viewport[2]<=0.||self.viewport[3]<=0.||!contained(self.viewport,self.body_clip){return Err(STALE)}
        if self.body_clip[3]>0.&&self.body_clip[1]<self.viewport[1]+f64::from(HEADER_DIP).min(self.viewport[3]){return Err(STALE)}
        let max=[(order.width()-self.viewport[2]).max(0.),(order.extent()?-self.viewport[3]).max(0.)];
        for i in 0..2{
            if !near(max[i],self.max[i])||self.max[i]<0.||self.offset[i]<0.||self.offset[i]>self.max[i]+0.25||!self.offset[i].is_finite(){return Err(STALE)}
        }
        Ok(())
    }
    /// Actual clipped body intersection in absolute row indices; offset is
    /// presented, never the target of an in-flight scroll animation.
    pub(crate) fn needed(self,order:&Order)->Result<Range,Code>{
        self.validate(order)?;
        if order.total==0||self.body_clip[2]==0.||self.body_clip[3]==0.{return Ok(Range::default())}
        // Root/view width may exceed the actual source columns. A clipped
        // trailing blank fill is not source row visibility. Real partial
        // column intersection is sufficient for a read-only page request.
        let left=self.offset[0]+self.body_clip[0]-self.viewport[0];
        if left>=order.width()||left+self.body_clip[2]<=0.{return Ok(Range::default())}
        let top=self.offset[1]+self.body_clip[1]-self.viewport[1]-f64::from(HEADER_DIP);
        let (start,end)=order.extents.visible(order.total,top,top+self.body_clip[3])?;
        let count=end.checked_sub(start).ok_or(STALE)?;
        if count>u64::from(order.capacity){return Err(OUT_OF_RANGE)}
        if count==0{return Ok(Range::default())}
        Ok(Range{start,count:count as u32})
    }
}
pub(crate) fn requested(order:&Order,needed:Range)->Result<Range,Code>{
    needed.validate(order)?;
    if needed.count==0{return Ok(needed)}
    let end=needed.end().ok_or(OUT_OF_RANGE)?;
    let extra=u64::from(order.capacity-needed.count);
    let before=u64::from(needed.count).min(extra/2).min(needed.start);
    let after=u64::from(needed.count).min(extra-before).min(order.total-end);
    let range=Range{start:needed.start-before,count:(u64::from(needed.count)+before+after) as u32};
    range.validate(order)?;Ok(range)
}
/// Real spacer extents in DIPs, not rows, fake keys or guessed heights.
pub(crate) fn spacers(order:&Order,range:Range)->Result<(f32,f32),Code>{
    range.validate(order)?;order.extent()?;
    let before=order.prefix(range.start).ok_or(OUT_OF_RANGE)?;
    let after=order.prefix(order.total).ok_or(OUT_OF_RANGE)?-order.prefix(range.end().ok_or(OUT_OF_RANGE)?).ok_or(OUT_OF_RANGE)?;
    Ok((before as f32,after as f32))
}

#[derive(Clone,Debug,PartialEq)]
pub(crate) enum RequestEvidence{Pixel(Drawn),IntrinsicOrdinal(Arc<ordinal::OrdinalDrawn>)}
#[derive(Clone,Debug,PartialEq)]
pub(crate) struct Request{pub serial:u64,pub order:OrderStamp,pub view:PageVersion,pub evidence:RequestEvidence,pub range:Range}
impl Request{
    pub(crate) fn binding(&self)->Binding{match &self.evidence{RequestEvidence::Pixel(d)=>d.binding,RequestEvidence::IntrinsicOrdinal(d)=>d.binding}}
    pub(crate) fn pixel_drawn(&self)->Option<Drawn>{match &self.evidence{RequestEvidence::Pixel(d)=>Some(*d),_=>None}}
}
struct Offered{request:Request,at:Instant}
struct Executing{id:u64,request:Request,revoked:bool,publish_spent:bool}
/// Exact old read cleanup, no model or business authority retained.
pub(crate) struct RetiredRead{id:u64,request:Request}
impl RetiredRead{
    pub(crate) fn id(&self)->u64{self.id}
    pub(crate) fn matches(&self,id:u64,r:&Request,thread:ThreadId)->Result<(),Code>{
        if self.id!=id||self.request!=*r{return Err(STALE)}
        if thread!=self.request.binding().thread{return Err(WRONG_THREAD)}Ok(())
    }
}

/// Exact request result, no callback or source effect. Host consumes it in
/// the same FIFO after existing Book and Spec candidate validation.
pub(crate) struct PreparedWindow{claim_id:u64,request:Request,next:PageVersion,rows:Vec<Row>,presentation:Option<Presentation>}
pub(crate) struct WindowCommitToken{claim_id:u64,request:Request,next:PageVersion}
pub(crate) struct PreparedWindowCommit<'a>{lane:&'a mut WindowLane,token:WindowCommitToken}
impl PreparedWindowCommit<'_>{
    pub(crate) fn commit(self){
        self.lane.view=self.token.next;self.lane.range=self.token.request.range;
        self.lane.executing=None;self.lane.pending=None;self.lane.drawn=None;self.lane.ordinal_drawn=None;self.lane.last_offer=None;
    }
}

impl PreparedWindow{
    pub(crate) fn next(&self)->PageVersion{self.next}
    pub(crate) fn range(&self)->Range{self.request.range}
    pub(crate) fn rows(&self)->&[Row]{&self.rows}
    pub(crate) fn presentation(&self)->Option<&Presentation>{self.presentation.as_ref()}
    pub(crate) fn into_parts(self)->(WindowCommitToken,Vec<Row>,Option<Presentation>){
        (WindowCommitToken{claim_id:self.claim_id,request:self.request,next:self.next},self.rows,self.presentation)
    }
}
pub(crate) struct WindowLane{
    order:Arc<Order>,view:PageVersion,range:Range,anchor:Option<Anchor>,binding:Option<Binding>,
    drawn:Option<Drawn>,floor:Option<Drawn>,
    ordinal_drawn:Option<Arc<ordinal::OrdinalDrawn>>,ordinal_floor:Option<Arc<ordinal::OrdinalDrawn>>,ordinal_last_intent:u64,
    binding_floor:Option<Binding>,needs_new_scope:bool,needs_new_input:bool,needs_new_frame:bool,pending:Option<Offered>,executing:Option<Executing>,last_offer:Option<(PageVersion,Drawn,Range)>,
}
impl WindowLane{
    pub(crate) fn new(order:Order,view:PageVersion,range:Range,rows:&[Row],presentation:Option<&Presentation>,anchor:Option<Anchor>)->Result<Self,Code>{
        order.validate()?;if !view.valid(){return Err(INVALID_SCHEMA)}
        validate_rows(&order,range,rows,anchor.as_ref())?;validate_presentation(&order,range,presentation)?;
        Ok(Self{order:Arc::new(order),view,range,anchor,binding:None,drawn:None,floor:None,ordinal_drawn:None,ordinal_floor:None,ordinal_last_intent:0,binding_floor:None,needs_new_scope:false,needs_new_input:false,needs_new_frame:false,pending:None,executing:None,last_offer:None})
    }
    pub(crate) fn order(&self)->&Order{&self.order}
    pub(crate) fn order_arc(&self)->Arc<Order>{self.order.clone()}
    pub(crate) fn version(&self)->PageVersion{self.view}
    pub(crate) fn binding(&self)->Option<Binding>{self.binding}
    pub(crate) fn take_retired_read(&mut self)->Option<RetiredRead>{
        self.executing.take().map(|c|RetiredRead{id:c.id,request:c.request})
    }
    pub(crate) fn retire_boundary(&mut self){self.retire_pending();self.drawn=None;self.ordinal_drawn=None;self.needs_new_input=true;self.last_offer=None;}
    /// An independently owed old source terminal may change application
    /// data. Retire publication authority before that source turn, never the
    /// read execution cleanup itself. No automatic rebase from its result.
    pub(crate) fn retire_source_effect(&mut self){self.retire_pending();self.drawn=None;self.ordinal_drawn=None;self.needs_new_frame=true;self.last_offer=None;
        if let Some(f)=&self.ordinal_floor{self.ordinal_last_intent=self.ordinal_last_intent.max(f.input_epoch);}
    }
    pub(crate) fn executing_matches(&self,id:u64,r:&Request)->bool{self.executing.as_ref().is_some_and(|c|c.id==id&&c.request==*r)}
    /// One submitted detached result per exact executing read. Even an
    /// invalid result cannot be corrected by retrying this spent delivery;
    /// the exact cleanup terminal remains independently owed.
    pub(crate) fn spend_publish(&mut self,id:u64,r:&Request,thread:ThreadId)->Result<(),Code>{
        if thread!=r.binding().thread{return Err(WRONG_THREAD)}
        let c=self.executing.as_mut().filter(|c|c.id==id&&c.request==*r).ok_or(STALE)?;
        if c.publish_spent{return Err(STALE)}c.publish_spent=true;
        if c.revoked{return Err(STALE)}Ok(())
    }
    // Host rechecks before any Book business claim/source callback.
    pub(crate) fn read_executing(&self)->bool{self.executing.is_some()}
    pub(crate) fn pending_serial(&self)->Option<u64>{self.pending.as_ref().map(|p|p.request.serial)}
    pub(crate) fn decline(&mut self,r:&Request,thread:ThreadId)->Result<(),Code>{
        if thread!=r.binding().thread{return Err(WRONG_THREAD)}
        if self.pending.as_ref().is_none_or(|p|p.request!=*r){return Err(STALE)}
        self.pending=None;Ok(())
    }
    pub(crate) fn range(&self)->Range{self.range}
    pub(crate) fn anchor(&self)->Option<&Anchor>{self.anchor.as_ref()}
    pub(crate) fn rendered_active(&self)->Option<Cell>{self.anchor.as_ref()?.visible_cell(self.range)}
    fn retire_pending(&mut self){
        self.pending=None;
        if let Some(c)=&mut self.executing{c.revoked=true}
    }
    pub(crate) fn preflight_rebind(&self,binding:Binding)->Result<(),Code>{
        if !binding.valid(){return Err(BAD_ARGUMENT)}
        if self.binding==Some(binding){return Ok(())}
        if self.binding_floor.is_some_and(|old|binding.session<old.session||
            (binding.session==old.session&&(binding.attachment<=old.attachment||binding.thread!=old.thread))){return Err(STALE)}
        Ok(())
    }
    pub(crate) fn bind(&mut self,binding:Binding)->Result<(),Code>{
        if !binding.valid(){return Err(BAD_ARGUMENT)}
        if self.binding==Some(binding){return Ok(())}
        if self.binding.is_some(){return Err(STALE)}
        if self.binding_floor.is_some_and(|old|binding.session<old.session||
            (binding.session==old.session&&(binding.attachment<=old.attachment||binding.thread!=old.thread))){return Err(STALE)}
        self.binding=Some(binding);self.binding_floor=Some(binding);
        self.drawn=None;self.floor=None;self.ordinal_drawn=None;self.ordinal_floor=None;self.ordinal_last_intent=0;self.needs_new_scope=false;self.needs_new_input=false;self.needs_new_frame=false;self.last_offer=None;Ok(())
    }
    pub(crate) fn detach(&mut self,binding:Binding)->Result<(),Code>{
        if self.binding!=Some(binding){return Err(STALE)}
        self.retire_pending();self.binding=None;self.drawn=None;self.ordinal_drawn=None;self.needs_new_scope=true;self.last_offer=None;Ok(())
    }
    /// Physical visibility/focus/modal lifecycle retirement from the actual
    /// owner boundary. No hidden callback and no clearing an executing debt.
    pub(crate) fn retire_view(&mut self,binding:Binding)->Result<(),Code>{
        if self.binding!=Some(binding){return Err(STALE)}
        self.retire_pending();self.drawn=None;self.ordinal_drawn=None;self.needs_new_scope=true;self.last_offer=None;Ok(())
    }
    /// Explicit authorized refresh can request again only from a subsequent
    /// actual Drawn. Old executing read cleanup remains independently owed.
    pub(crate) fn refresh(&mut self,binding:Binding,view:PageVersion)->Result<(),Code>{
        if self.binding!=Some(binding)||self.view!=view{return Err(STALE)}
        self.retire_pending();self.drawn=None;self.ordinal_drawn=None;self.last_offer=None;Ok(())
    }
    fn expire(&mut self,now:Instant){
        if self.pending.as_ref().is_some_and(|p|now.checked_duration_since(p.at).is_none_or(|age|age>=REQUEST_LIFETIME)){self.pending=None}
    }
    /// Only the embedding Session calls this after actual Drawn and trusted
    /// lifecycle observation. Steady redraws of the same geometry never
    /// renew a deadline or repeat a refused/expired fetch.
    pub(crate) fn observe(&mut self,view:PageVersion,drawn:Drawn,now:Instant)->Result<Option<Request>,Code>{
        self.observe_source(view,drawn,now,true)
    }
    /// When another actual source turn/debt is live, observe the real
    /// Drawn only to advance its bounded floor. No latent pre-domain request
    /// may become executable after that exact other source settles.
    pub(crate) fn observe_source(&mut self,view:PageVersion,drawn:Drawn,now:Instant,source_idle:bool)->Result<Option<Request>,Code>{
        if self.order.extents.intrinsic().is_some(){return Err(crate::UNSUPPORTED)}
        if self.binding!=Some(drawn.binding)||view!=self.view{return Err(STALE)}
        if drawn.activation==0||drawn.viewport_epoch==0||drawn.focus_epoch==0||drawn.frame==0{return Err(STALE)}
        if let Some(old)=self.floor{
            if drawn.frame<old.frame||drawn.activation<old.activation||drawn.viewport_epoch<old.viewport_epoch||drawn.input_epoch<old.input_epoch||drawn.focus_epoch<old.focus_epoch{return Err(STALE)}
            if drawn.frame==old.frame&&(self.drawn.is_none()||!drawn.same_context(old)){return Err(STALE)}
            if self.needs_new_scope&&drawn.activation==old.activation&&drawn.viewport_epoch==old.viewport_epoch&&drawn.focus_epoch==old.focus_epoch{return Err(STALE)}
            if self.needs_new_input&&drawn.input_epoch<=old.input_epoch{return Err(STALE)}
            if source_idle&&self.needs_new_frame&&drawn.frame<=old.frame{return Err(STALE)}
            if drawn.focus_epoch==old.focus_epoch&&drawn.focused!=old.focused{
                self.retire_pending();self.drawn=None;self.floor=Some(drawn);self.needs_new_scope=true;return Err(STALE)
            }
            if drawn.activation==old.activation&&drawn.viewport_epoch==old.viewport_epoch&&!drawn.same_geometry(old){
                self.retire_pending();self.drawn=None;self.floor=Some(drawn);self.needs_new_scope=true;return Err(STALE)
            }
            if !drawn.same_context(old){self.retire_pending()}
        }
        let needed=match drawn.needed(&self.order){Ok(r)=>r,Err(e)=>{self.retire_pending();self.drawn=None;self.floor=Some(drawn);self.needs_new_scope=true;return Err(e)}};
        self.expire(now);self.floor=Some(drawn);self.needs_new_scope=false;self.needs_new_input=false;
        if !source_idle{self.retire_source_effect();return Ok(None)}
        self.drawn=Some(drawn);self.needs_new_frame=false;
        if self.range.covers(needed){return Ok(None)}
        let range=requested(&self.order,needed)?;
        if self.last_offer.as_ref().is_some_and(|(v,old,r)|*v==view&&old.same_context(drawn)&&*r==range){return Ok(None)}
        // Never replace an executing source call by another invocation.
        // A new viewport may keep one latest pending read after old cleanup.
        let request=Request{serial:next(&REQUEST_SERIAL)?,order:self.order.stamp,view,evidence:RequestEvidence::Pixel(drawn),range};
        self.last_offer=Some((view,drawn,range));
        self.pending=Some(Offered{request:request.clone(),at:now});Ok(Some(request))
    }
    /// Passive actual intrinsic Drawn stores only current local visible
    /// evidence; never emits a page request merely from ordinal/paint state.
    pub(crate) fn observe_ordinal(&mut self,view:PageVersion,drawn:Arc<ordinal::OrdinalDrawn>,previous:&[Row],now:Instant,source_idle:bool)->Result<(),Code>{
        if self.order.extents.intrinsic().is_none(){return Err(crate::UNSUPPORTED)}
        if self.binding!=Some(drawn.binding)||view!=self.view||drawn.view!=view{return Err(STALE)}
        if let Some(old)=self.ordinal_floor.as_ref(){
            if drawn.frame<old.frame||drawn.activation<old.activation||drawn.viewport_epoch<old.viewport_epoch||drawn.input_epoch<old.input_epoch||drawn.focus_epoch<old.focus_epoch{return Err(STALE)}
            if drawn.frame==old.frame&&(self.ordinal_drawn.is_none()||!drawn.same_context(old)){return Err(STALE)}
            if self.needs_new_scope&&drawn.activation==old.activation&&drawn.viewport_epoch==old.viewport_epoch&&drawn.focus_epoch==old.focus_epoch{return Err(STALE)}
            if self.needs_new_input&&drawn.input_epoch<=old.input_epoch{return Err(STALE)}
            if source_idle&&self.needs_new_frame&&drawn.frame<=old.frame{return Err(STALE)}
            let incompatible=(drawn.focus_epoch==old.focus_epoch&&drawn.focused!=old.focused)||
                (drawn.activation==old.activation&&drawn.viewport_epoch==old.viewport_epoch&&!drawn.same_geometry(old));
            if incompatible{
                self.retire_pending();self.ordinal_drawn=None;self.ordinal_floor=Some(drawn);self.needs_new_scope=true;return Err(STALE)
            }
            if !drawn.same_context(old){self.retire_pending();}
        }
        if let Err(code)=drawn.validate(&self.order,self.range,previous){self.retire_pending();self.ordinal_drawn=None;self.ordinal_floor=Some(drawn);self.needs_new_scope=true;return Err(code)}
        self.expire(now);self.ordinal_floor=Some(drawn.clone());self.needs_new_scope=false;self.needs_new_input=false;
        if !source_idle{self.retire_source_effect();return Ok(())}
        self.ordinal_drawn=Some(drawn);self.needs_new_frame=false;Ok(())
    }
    /// One current actual focused ordinal control intent after its real
    /// native edge and fresh Drawn. Local marker/gesture provenance remains
    /// mandatory at the Session boundary; no public numeric raw trigger.
    pub(crate) fn ordinal_request(&mut self,view:PageVersion,drawn:&ordinal::OrdinalDrawn,action:ordinal::OrdinalMove,tag:u64,arrival:Instant,now:Instant,source_idle:bool)->Result<Option<Request>,Code>{
        if self.order.extents.intrinsic().is_none(){return Err(crate::UNSUPPORTED)}
        if view!=self.view||self.binding!=Some(drawn.binding)||!drawn.focused||tag==0||tag!=drawn.input_epoch||tag<=self.ordinal_last_intent||
            !self.ordinal_drawn.as_ref().is_some_and(|d|d.as_ref()==drawn){return Err(STALE)}
        // Exact blocked gesture is spent, never parked across another
        // owner's source turn. Alien/stale proof cannot spend a newer edge.
        if !source_idle{self.ordinal_last_intent=tag;self.retire_source_effect();return Err(BUSY)}
        if now.checked_duration_since(arrival).is_none_or(|age|age>=REQUEST_LIFETIME){self.ordinal_last_intent=tag;return Err(STALE)}
        self.expire(now);
        let destination=action.destination(drawn)?;let range=destination.requested()?;
        if destination==drawn.position{self.ordinal_last_intent=tag;return Ok(None)}
        let request=Request{serial:next(&REQUEST_SERIAL)?,order:self.order.stamp,view,evidence:RequestEvidence::IntrinsicOrdinal(Arc::new(drawn.clone())),range};
        self.ordinal_last_intent=tag;self.pending=Some(Offered{request:request.clone(),at:arrival});Ok(Some(request))
    }
    fn current(&self,r:&Request)->bool{
        if self.binding!=Some(r.binding())||self.order.stamp!=r.order||self.view!=r.view{return false}
        match &r.evidence{
            RequestEvidence::Pixel(d)=>self.drawn.is_some_and(|current|current.frame>=d.frame&&current.same_context(*d)),
            RequestEvidence::IntrinsicOrdinal(d)=>self.ordinal_drawn.as_ref().is_some_and(|current|current.frame>=d.frame&&current.same_context(d)),
        }
    }
    /// Owned exact callback receipt only. Alien data never consumes a newer
    /// pending serial; same owner stale/expired receipt cannot execute.
    pub(crate) fn claim(&mut self,r:&Request,thread:ThreadId,now:Instant,source_idle:bool)->Result<u64,Code>{
        // Exactly the host's existing Book/source-callback guard, never a
        // public caller assertion. A read lease and a business lease cannot
        // initiate concurrent/reentrant source work. Terminal owed cleanup is
        // still independent and may never be cancelled by this gate.
        if thread!=r.binding().thread{return Err(WRONG_THREAD)}
        let p=self.pending.as_ref().filter(|p|p.request==*r).ok_or(STALE)?;
        if now.checked_duration_since(p.at).is_none_or(|age|age>=REQUEST_LIFETIME)||!self.current(r){self.pending=None;return Err(STALE)}
        if self.executing.is_some()||!source_idle{return Err(BUSY)}
        let id=next(&READ_CLAIM)?;let p=self.pending.take().expect("exact pending");
        self.executing=Some(Executing{id,request:p.request,revoked:false,publish_spent:false});Ok(id)
    }
    pub(crate) fn prepare(&self,id:u64,r:&Request,thread:ThreadId,previous:&[Row],prior_presentation:Option<&Presentation>,rows:Vec<Row>,presentation:Option<Presentation>)->Result<PreparedWindow,Code>{
        if thread!=r.binding().thread{return Err(WRONG_THREAD)}
        let c=self.executing.as_ref().filter(|c|c.id==id&&c.request==*r).ok_or(STALE)?;
        if c.revoked||!self.current(r){return Err(STALE)}
        validate_rows(&self.order,self.range,previous,self.anchor.as_ref())?;
        validate_rows(&self.order,r.range,&rows,self.anchor.as_ref())?;
        validate_overlap(self.range,previous,r.range,&rows)?;
        validate_presentation(&self.order,self.range,prior_presentation)?;validate_presentation(&self.order,r.range,presentation.as_ref())?;
        validate_overlap_presentation(self.range,prior_presentation,r.range,presentation.as_ref(),self.order.columns.len())?;
        // Existing host must prepare complete canonical presentation,
        // shared owner table Spec, readback budget and Book replacement.
        Ok(PreparedWindow{claim_id:id,request:r.clone(),next:self.view.next_data()?,rows,presentation})
    }
    /// Called only in the same exact worker turn as infallible publication
    /// of the already validated existing owner-cell Book and render Spec.
    /// No external callback or provider can run between prepare and commit.
    pub(crate) fn commit(&mut self,p:PreparedWindow)->Result<(Vec<Row>,Option<Presentation>),Code>{
        let (t,rows,presentation)=p.into_parts();self.prepare_commit(t)?.commit();Ok((rows,presentation))
    }
    pub(crate) fn prepare_commit(&mut self,t:WindowCommitToken)->Result<PreparedWindowCommit<'_>,Code>{
        let c=self.executing.as_ref().filter(|c|c.id==t.claim_id&&c.request==t.request).ok_or(STALE)?;
        if c.revoked||!self.current(&t.request)||t.next!=self.view.next_data()?{return Err(STALE)}
        Ok(PreparedWindowCommit{lane:self,token:t})
    }
    /// Exact terminal cleanup on refusal, exception, retired source/viewport
    /// or failed prepare. Never timeout/retry an executing source callback.
    pub(crate) fn finish_without_publish(&mut self,id:u64,r:&Request,thread:ThreadId)->Result<(),Code>{
        if thread!=r.binding().thread{return Err(WRONG_THREAD)}
        if self.executing.as_ref().is_none_or(|c|c.id!=id||c.request!=*r){return Err(STALE)}
        self.executing=None;Ok(())
    }
    /// Explicit authoritative source content/order publication; window
    /// acquisition itself can never change owner order or active anchor.
    pub(crate) fn replace_order(&mut self,expected:PageVersion,new:Order,new_range:Range,previous:&[Row],prior_presentation:Option<&Presentation>,rows:&[Row],presentation:Option<&Presentation>,anchor:Option<Anchor>)->Result<PageVersion,Code>{
        if self.view!=expected{return Err(STALE)}self.order.successor(&new)?;
        validate_rows(&self.order,self.range,previous,self.anchor.as_ref())?;
        validate_rows(&new,new_range,rows,anchor.as_ref())?;
        if new.stamp.order_epoch==self.order.stamp.order_epoch{
            validate_overlap_membership(self.range,previous,new_range,rows)?;
            if new.stamp.content_revision==self.order.stamp.content_revision{
                if anchor!=self.anchor{return Err(STALE)}
                validate_overlap(self.range,previous,new_range,rows)?;
                validate_overlap_presentation(self.range,prior_presentation,new_range,presentation,self.order.columns.len())?;
            }
        }
        validate_presentation(&new,new_range,presentation)?;
        validate_presentation(&self.order,self.range,prior_presentation)?;
        let next=self.view.next_data()?;
        self.retire_pending();self.order=Arc::new(new);self.range=new_range;self.anchor=anchor;self.view=next;self.drawn=None;self.ordinal_drawn=None;self.last_offer=None;Ok(next)
    }
    /// Source-authoritative active anchor update (not an input, not a
    /// selection operation). Existing Book's exact active-cell CAS must
    /// occur atomically with this readback; off-window key is retained.
    pub(crate) fn publish_anchor(&mut self,expected:PageVersion,rows:&[Row],anchor:Option<Anchor>)->Result<PageVersion,Code>{
        if self.view!=expected{return Err(STALE)}
        validate_rows(&self.order,self.range,rows,anchor.as_ref())?;
        if self.anchor==anchor{return Ok(self.view)}
        let next=self.view.next_selection()?;self.retire_pending();
        self.anchor=anchor;self.view=next;self.drawn=None;self.ordinal_drawn=None;self.last_offer=None;Ok(next)
    }
}

#[cfg(test)]
#[path="owner_cell_window_tests.rs"]
mod tests;

#[path="owner_cell_window_navigation.rs"]
pub(crate) mod navigation;

#[path="owner_cell_extent.rs"]
pub(crate) mod extent;
#[path="owner_cell_ordinal_profile.rs"]
pub(crate) mod ordinal;
