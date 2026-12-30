// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in integrated owner authority. No owner callbacks in this worker model.
//! Pair holds the identical immutable Spec Arc prepared by the owner-cell path.
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNKNOWN_CONTROL,UNSUPPORTED};
use crate::data_nav::{Column as BodyColumn,Row,Spec,owner::{Sort as BodySort,Version}};
use crate::owner_cell::{Capabilities,NativeLease,Stamp,valid_key};
use crate::owner_cell_presentation::{Presentation,GridChromePreview,ChromeColumn};
use crate::owner_cell_wire::Object;
use serde::{Deserialize,Deserializer,Serialize,de::{self,DeserializeSeed,SeqAccess,Visitor}};
use std::{collections::{HashSet,VecDeque},fmt,io::{self,Write},marker::PhantomData,sync::Arc,thread::ThreadId,time::{Duration,Instant}};
const MAX_CATALOG:usize=256;
const MAX_VISIBLE:usize=64;
const MAX_PRESETS:usize=128;
const MAX_TEXT:usize=4096;
const MAX_TEXT_TOTAL:usize=1_048_576;
const OFFER_AGE:Duration=Duration::from_secs(2);
const MAX_UNACK_TERMINALS:usize=16;
#[path="owner_header_filter.rs"]
mod filter;
pub(crate) use filter::{FilterProfile,FilterCriterion,FilterProjection,FilterCommitted,FilterOperator,FilterScalar};
#[cfg(any(windows,test))]
pub(crate) use filter::{DatePicker,FilterEditor,FilterEntry,FilterEmpty,DistinctValues,FacetMode,FacetRule,FacetSelection,FacetSelector};
#[cfg(all(windows,target_pointer_width="64",not(test)))]
use filter::{FilterPolicy,FilterValueKind};
#[cfg(test)]
pub(crate) use filter::{FilterPolicy,FilterValueKind};
#[path="owner_header_facet.rs"]
pub(crate) mod facet;
#[path = "owner_header_facet_paged_model.rs"]
pub(crate) mod facet_paged_model;
use facet_paged_model::wire as paged;
#[path="owner_header_detail.rs"]
pub(crate) mod detail;
#[path="owner_header_body.rs"]
pub(crate) mod body;
#[path="owner_header_body_actor.rs"]
pub(crate) mod body_actor;
pub(crate) fn named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<T,D::Error>{Object::<T>::deserialize(d).map(|x|x.0)}
struct Extra;
impl<'de> DeserializeSeed<'de> for Extra{
    type Value=();
    fn deserialize<D:Deserializer<'de>>(self,_:D)->Result<(),D::Error>{Err(de::Error::custom("owner header sequence limit"))}
}
fn bounded<'de,D,T,const N:usize>(d:D)->Result<Vec<T>,D::Error> where D:Deserializer<'de>,T:Deserialize<'de>{
    struct B<T,const N:usize>(PhantomData<T>);
    impl<'de,T:Deserialize<'de>,const N:usize> Visitor<'de> for B<T,N>{
        type Value=Vec<T>;
        fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{write!(f,"bounded sequence of at most {N} items")}
        fn visit_seq<A:SeqAccess<'de>>(self,mut a:A)->Result<Vec<T>,A::Error>{
            let mut out=Vec::with_capacity(a.size_hint().unwrap_or(0).min(N));
            while out.len()<N{match a.next_element()?{Some(v)=>out.push(v),None=>return Ok(out)}}
            let _=a.next_element_seed(Extra)?;Ok(out)
        }
    }
    d.deserialize_seq(B::<T,N>(PhantomData))
}
fn bounded_named<'de,D,T,const N:usize>(d:D)->Result<Vec<T>,D::Error> where D:Deserializer<'de>,T:Deserialize<'de>{bounded::<D,Object<T>,N>(d).map(|v|v.into_iter().map(|x|x.0).collect())}
fn key_order<'de,D:Deserializer<'de>>(d:D)->Result<Vec<String>,D::Error>{bounded::<D,String,MAX_VISIBLE>(d)}
fn columns<'de,D:Deserializer<'de>>(d:D)->Result<Vec<HeaderColumn>,D::Error>{bounded_named::<D,HeaderColumn,MAX_CATALOG>(d)}
fn presets<'de,D:Deserializer<'de>>(d:D)->Result<Vec<Preset>,D::Error>{bounded_named::<D,Preset,MAX_PRESETS>(d)}
fn sorts<'de,D:Deserializer<'de>>(d:D)->Result<Vec<SortTerm>,D::Error>{bounded_named::<D,SortTerm,MAX_CATALOG>(d)}
fn path<'de,D:Deserializer<'de>>(d:D)->Result<Vec<Occurrence>,D::Error>{bounded_named::<D,Occurrence,1>(d)}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Occurrence{pub master_occurrence:String,pub relation:String}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Instance{pub root:String,#[serde(deserialize_with="path")]pub path:Vec<Occurrence>}
impl Instance{pub fn validate(&self)->Result<(),Code>{if !valid_key(&self.root){return Err(INVALID_SCHEMA)}if !self.path.is_empty(){return Err(UNSUPPORTED)}Ok(())}}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Scope{#[serde(deserialize_with="named")]pub instance:Instance,pub lease:u64,pub owner_incarnation:u64,pub attachment:u64,pub document_generation:u64}
impl Scope{pub fn valid(&self)->bool{self.instance.validate().is_ok()&&[self.lease,self.owner_incarnation,self.attachment,self.document_generation].iter().all(|&n|n!=0)}}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeaderStamp{pub source:u64,pub columns:u64,pub filters:u64,pub order:u64,pub choices:u64}
impl HeaderStamp{
    fn valid(self)->bool{[self.source,self.columns,self.filters,self.order,self.choices].iter().all(|&n|n!=0)}
    fn same_or_newer(self,old:Self)->bool{self.source==old.source&&self.columns>=old.columns&&self.filters>=old.filters&&self.order>=old.order&&self.choices>=old.choices}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyStamp{#[serde(deserialize_with="named")]pub version:Version,pub data_epoch:u64,pub source_epoch:u64}
impl From<Stamp> for BodyStamp{fn from(s:Stamp)->Self{Self{version:s.version(),data_epoch:s.data_epoch,source_epoch:s.source_epoch}}}
impl BodyStamp{
    pub fn valid(self)->bool{[self.version.generation,self.version.revision,self.data_epoch,self.source_epoch].iter().all(|&n|n!=0)}
    pub fn successor(self,old:Self)->bool{self.version.generation==old.version.generation&&self.source_epoch==old.source_epoch&&old.version.revision.checked_add(1)==Some(self.version.revision)&&old.data_epoch.checked_add(1)==Some(self.data_epoch)}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PairStamp{#[serde(deserialize_with="named")]pub header:HeaderStamp,#[serde(deserialize_with="named")]pub body:BodyStamp}
impl PairStamp{pub fn valid(self)->bool{self.header.valid()&&self.body.valid()}}
/// Canonical finite owner DIP, not a raw floating-point equality token.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct WidthDip(u32);
impl WidthDip{
    pub(crate) fn new(value:f64)->Result<Self,Code>{
        if !value.is_finite()||!(28.0..=4096.0).contains(&value){return Err(OUT_OF_RANGE)}
        Ok(Self((value as f32).to_bits()))
    }
    pub(crate) fn get(self)->f32{f32::from_bits(self.0)}
}
impl Serialize for WidthDip{fn serialize<S:serde::Serializer>(&self,s:S)->Result<S::Ok,S::Error>{s.serialize_f32(self.get())}}
impl<'de> Deserialize<'de> for WidthDip{fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
    Self::new(f64::deserialize(d)?).map_err(|_|de::Error::custom("invalid column width DIP"))
}}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ColumnResize{pub min_width_dip:WidthDip,pub max_width_dip:WidthDip,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub pixel_ppi:Option<u32>}
impl ColumnResize{
    fn canonical_pixel(pixel:u32,ppi:u32)->f32{(f64::from(pixel)*96.0/f64::from(ppi)) as f32}
    fn pixel_bounds(self)->Option<(u32,u32)>{
        let ppi=self.pixel_ppi.filter(|p|(48..=768).contains(p))?;
        // Compare stored canonical f32 endpoints, not naive ceil/floor of
        // min/max*ppi/96: a Single boundary can round above/below its own
        // exact rational while still denoting precisely that allowed pixel.
        let limit=(4096*ppi+95)/96+2;
        let first=|width:f32,strict:bool|{
            let(mut lo,mut hi)=(1,limit);
            while lo<hi{
                let mid=lo+(hi-lo)/2;let actual=Self::canonical_pixel(mid,ppi);
                if actual>width||!strict&&actual==width{hi=mid}else{lo=mid+1}
            }lo
        };
        let low=first(self.min_width_dip.get(),false);let end=first(self.max_width_dip.get(),true);
        (low<end).then_some((low,end-1))
    }
    /// Native drag supplies raw DIP delta and clamps at the owner limits.
    /// External callers validate raw in-range first, then use this same
    /// canonical half-up lattice before constructing/reserving the action.
    pub(crate) fn normalize(self,raw:f64)->Result<WidthDip,Code>{
        if !raw.is_finite()||self.min_width_dip.get()>self.max_width_dip.get(){return Err(INVALID_SCHEMA)}
        let raw=raw.clamp(f64::from(self.min_width_dip.get()),f64::from(self.max_width_dip.get()));
        let Some(ppi)=self.pixel_ppi else{return WidthDip::new(raw)};
        let (low,high)=self.pixel_bounds().ok_or(INVALID_SCHEMA)?;
        let pixel=(raw*f64::from(ppi)/96.0+0.5).floor() as u32;
        WidthDip::new(f64::from(Self::canonical_pixel(pixel.clamp(low,high),ppi)))
    }
    pub(crate) fn contains(self,width:f32)->bool{
        width.is_finite()&&width>=self.min_width_dip.get()&&width<=self.max_width_dip.get()&&
            self.normalize(f64::from(width)).is_ok_and(|w|w.get().to_bits()==width.to_bits())
    }
    pub(crate) fn can_change(self)->bool{
        self.min_width_dip.get()<self.max_width_dip.get()&&self.pixel_ppi.map_or(true,|_|self.pixel_bounds().is_some_and(|(a,b)|a<b))
    }
}
#[derive(Clone,Debug,PartialEq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeaderColumn{pub key:String,pub caption:String,pub visible:bool,pub mandatory:bool,pub eligible:bool,pub visibility:bool,#[serde(rename="move")]pub movable:bool,pub sort:bool,pub filter_active:bool,pub filter_summary:String,#[serde(deserialize_with="header_width")]pub width_dip:f32,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub resize:Option<ColumnResize>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub inline_filter:Option<FilterProjection>}
fn header_width<'de,D:Deserializer<'de>>(d:D)->Result<f32,D::Error>{WidthDip::deserialize(d).map(WidthDip::get)}
impl HeaderColumn{fn mutable_visibility(&self)->bool{self.eligible&&self.visibility&&!self.mandatory}}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SortTerm{pub key:String,pub descending:bool}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Preset{pub key:String,pub caption:String,pub enabled:bool}
#[derive(Clone,Debug,PartialEq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Header{
    #[serde(deserialize_with="named")]pub stamp:HeaderStamp,
    #[serde(deserialize_with="columns")]pub columns:Vec<HeaderColumn>,
    #[serde(deserialize_with="key_order")]pub visible_order:Vec<String>,
    #[serde(deserialize_with="sorts")]pub sort:Vec<SortTerm>,
    #[serde(deserialize_with="presets")]pub presets:Vec<Preset>,
    pub source_total:u64,pub allow_zero_visible:bool,pub allow_multi_sort:bool,pub owner_summary:String,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub inline_filter_profile:Option<FilterProfile>,
}
fn text(s:&str,total:&mut usize)->Result<(),Code>{
    let n=s.encode_utf16().count();if n>MAX_TEXT{return Err(OUT_OF_RANGE)}
    *total=total.checked_add(n).filter(|n|*n<=MAX_TEXT_TOTAL).ok_or(OUT_OF_RANGE)?;Ok(())
}
impl Header{
    pub fn column(&self,key:&str)->Option<&HeaderColumn>{self.columns.iter().find(|c|c.key==key)}
    pub(crate) fn has_paged_values(&self)->bool{self.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|p.paged_values.is_some()))}
    pub fn validate(&self)->Result<(),Code>{
        if !self.stamp.valid(){return Err(INVALID_SCHEMA)}
        if self.columns.len()>MAX_CATALOG||self.visible_order.len()>MAX_VISIBLE||self.sort.len()>MAX_CATALOG||self.presets.len()>MAX_PRESETS||self.source_total>4096{return Err(OUT_OF_RANGE)}
        if self.visible_order.is_empty()&&!self.allow_zero_visible||self.sort.len()>1&&!self.allow_multi_sort{return Err(INVALID_SCHEMA)}
        let mut text_total=0;text(&self.owner_summary,&mut text_total)?;
        let mut keys=HashSet::new();let mut visible=HashSet::new();
        for c in &self.columns{
            if !valid_key(&c.key)||!keys.insert(c.key.as_str())||c.mandatory&&!c.visible||c.movable||!c.width_dip.is_finite()||!(28.0..=4096.0).contains(&c.width_dip){return Err(INVALID_SCHEMA)}
            if c.resize.is_some_and(|r|!r.contains(c.width_dip)){return Err(INVALID_SCHEMA)}
            text(&c.caption,&mut text_total)?;text(&c.filter_summary,&mut text_total)?;
            match(self.inline_filter_profile,&c.inline_filter){
                (None,None)=>{},
                (Some(FilterProfile::B1),Some(p))=>p.validate(&c.key,c.filter_active,&c.filter_summary,&mut text_total)?,
                _=>return Err(INVALID_SCHEMA),
            }
            if c.visible{visible.insert(c.key.as_str());}
        }
        if self.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some()||p.paged_values.is_some())){
            let operands:usize=self.columns.iter().filter_map(|c|c.inline_filter.as_ref()).map(FilterProjection::operand_count).sum();
            if operands>4096{return Err(OUT_OF_RANGE)}
            if self.source_total!=0&&self.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(FilterProjection::matches_none)){return Err(INVALID_SCHEMA)}
        }
        let mut order=HashSet::new();
        for k in &self.visible_order{if !visible.contains(k.as_str())||!order.insert(k.as_str()){return Err(INVALID_SCHEMA)}}
        if order!=visible{return Err(INVALID_SCHEMA)}
        let mut sort_keys=HashSet::new();
        for t in &self.sort{if !keys.contains(t.key.as_str())||!sort_keys.insert(t.key.as_str()){return Err(INVALID_SCHEMA)}}
        let mut preset_keys=HashSet::new();
        for p in &self.presets{if !valid_key(&p.key)||!preset_keys.insert(&p.key){return Err(INVALID_SCHEMA)}text(&p.caption,&mut text_total)?;}
        Ok(())
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
pub(crate) enum Action{SetColumnVisible{column:String,visible:bool},SetEligibleVisibility{visible:bool},ApplyPreset{preset:String},SetSort{sort:Vec<SortTerm>},SetColumnWidth{column:String,width_dip:WidthDip},
    ApplyFilter{column:String,criterion:FilterCriterion},ClearFilter{column:String}}
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
fn present_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{named(d).map(Some)}
fn present_sorts<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<SortTerm>>,D::Error>{sorts(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ActionWire{kind:String,#[serde(default,deserialize_with="present")]column:Option<String>,
    #[serde(default,deserialize_with="present")]visible:Option<bool>,#[serde(default,deserialize_with="present")]preset:Option<String>,
    #[serde(default,deserialize_with="present_sorts")]sort:Option<Vec<SortTerm>>,
    #[serde(default,deserialize_with="present_named")]criterion:Option<FilterCriterion>,
    #[serde(default,deserialize_with="present")]width_dip:Option<WidthDip>}
impl<'de> Deserialize<'de> for Action{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(w)=Object::<ActionWire>::deserialize(d)?;
        match(w.kind.as_str(),w.column,w.visible,w.preset,w.sort,w.criterion,w.width_dip){
            ("set_column_visible",Some(column),Some(visible),None,None,None,None)=>Ok(Self::SetColumnVisible{column,visible}),
            ("set_eligible_visibility",None,Some(visible),None,None,None,None)=>Ok(Self::SetEligibleVisibility{visible}),
            ("apply_preset",None,None,Some(preset),None,None,None)=>Ok(Self::ApplyPreset{preset}),
            ("set_sort",None,None,None,Some(sort),None,None)=>Ok(Self::SetSort{sort}),
            ("apply_filter",Some(column),None,None,None,Some(criterion),None) if valid_key(&column)&&criterion.column==column=>{
                criterion.validate_basic().map_err(|_|de::Error::custom("invalid typed filter criterion"))?;Ok(Self::ApplyFilter{column,criterion})
            },
            ("set_column_width",Some(column),None,None,None,None,Some(width_dip)) if valid_key(&column)=>Ok(Self::SetColumnWidth{column,width_dip}),
            ("clear_filter",Some(column),None,None,None,None,None) if valid_key(&column)=>Ok(Self::ClearFilter{column}),
            _=>Err(de::Error::custom("invalid owner header action")),
        }
    }
}
impl Action{
    pub fn validate(&self,h:&Header)->Result<(),Code>{
        match self{
            Self::SetColumnVisible{column,visible}=>{
                let c=h.column(column).ok_or(INVALID_SCHEMA)?;
                if !c.mutable_visibility()||c.visible==*visible{return Err(INVALID_SCHEMA)}
                let n=if *visible{h.visible_order.len()+1}else{h.visible_order.len()-1};
                if n>MAX_VISIBLE||n==0&&!h.allow_zero_visible{return Err(INVALID_SCHEMA)}
            }
            Self::SetEligibleVisibility{visible}=>{
                let n=h.columns.iter().filter(|c|if c.mutable_visibility(){*visible}else{c.visible}).count();
                if !h.columns.iter().any(|c|c.mutable_visibility()&&c.visible!=*visible)||n>MAX_VISIBLE||n==0&&!h.allow_zero_visible{return Err(INVALID_SCHEMA)}
            }
            Self::ApplyPreset{preset}=>if !h.presets.iter().any(|p|p.enabled&&p.key==*preset){return Err(INVALID_SCHEMA)},
            Self::SetSort{sort}=>{
                if sort==&h.sort||sort.len()>MAX_CATALOG||sort.len()>1&&!h.allow_multi_sort{return Err(INVALID_SCHEMA)}
                let mut seen=HashSet::new();
                for (i,t) in sort.iter().enumerate(){let c=h.column(&t.key).ok_or(INVALID_SCHEMA)?;if !seen.insert(&t.key)||!c.sort&&h.sort.get(i)!=Some(t){return Err(INVALID_SCHEMA)}}
                for (i,t) in h.sort.iter().enumerate(){if !h.column(&t.key).is_some_and(|c|c.sort)&&sort.get(i)!=Some(t){return Err(INVALID_SCHEMA)}}
            }
            Self::SetColumnWidth{column,width_dip}=>{
                let c=h.column(column).ok_or(INVALID_SCHEMA)?;
                if c.resize.is_none_or(|r|!r.contains(width_dip.get()))||c.width_dip.to_bits()==width_dip.0{return Err(INVALID_SCHEMA)}
            }
            Self::ApplyFilter{column,criterion}=>{
                if h.inline_filter_profile!=Some(FilterProfile::B1){return Err(UNSUPPORTED)}
                let c=h.column(column).filter(|c|c.visible).ok_or(INVALID_SCHEMA)?;
                c.inline_filter.as_ref().ok_or(INVALID_SCHEMA)?.validate_apply(column,criterion)?;
            }
            Self::ClearFilter{column}=>{
                if h.inline_filter_profile!=Some(FilterProfile::B1){return Err(UNSUPPORTED)}
                let c=h.column(column).filter(|c|c.visible&&c.filter_active).ok_or(INVALID_SCHEMA)?;
                if !c.inline_filter.as_ref().is_some_and(FilterProjection::can_clear){return Err(INVALID_SCHEMA)}
            }
        }Ok(())
    }
}

#[derive(Clone,Copy)]
struct HeaderChanges{columns:bool,filters:bool,order:bool,choices:bool}
impl HeaderChanges{
    fn any(self)->bool{self.columns||self.filters||self.order}
}
impl Header{
    /// A same-source refresh describes every changed exposed facet.
    /// B1 logical body count is separate from committed filter state; the
    /// default chooser keeps its prior metadata/count revision contract.
    fn changes_from(&self,old:&Self)->Result<HeaderChanges,Code>{
        // The explicit opt-in profile is fixed for a registered source.
        // A new mode requires exact retirement/re-registration, not refresh.
        if !self.stamp.same_or_newer(old.stamp)||self.inline_filter_profile!=old.inline_filter_profile{return Err(STALE)}
        let structural=self.columns.len()!=old.columns.len()||!self.columns.iter().zip(&old.columns).all(|(a,b)|
            a.key==b.key&&a.caption==b.caption&&a.visible==b.visible&&a.mandatory==b.mandatory&&a.eligible==b.eligible&&
            a.visibility==b.visibility&&a.movable==b.movable&&a.sort==b.sort&&a.width_dip.to_bits()==b.width_dip.to_bits()&&a.resize==b.resize&&
            match(&a.inline_filter,&b.inline_filter){(Some(a),Some(b))=>a.stable_policy_matches(b),(None,None)=>true,_=>false});
        // Compare filter metadata by stable key, not display/reordered ordinal.
        let filters=self.owner_summary!=old.owner_summary||
            (self.inline_filter_profile.is_none()&&self.source_total!=old.source_total)||
            self.columns.iter().any(|a|old.column(&a.key).map_or(a.filter_active||!a.filter_summary.is_empty(),|b|
                a.filter_active!=b.filter_active||a.filter_summary!=b.filter_summary||
                a.inline_filter.as_ref().map(|f|&f.committed)!=b.inline_filter.as_ref().map(|f|&f.committed)))||
            old.columns.iter().any(|b|self.column(&b.key).is_none()&&(b.filter_active||!b.filter_summary.is_empty()));
        // Revisions are monotonic within the same owner grouping identity.
        // Addition/removal or changed identity needs both Columns and Choices.
        let mut choices=false;
        for a in &self.columns{
            let b=old.column(&a.key).and_then(|c|c.inline_filter.as_ref());
            match (a.inline_filter.as_ref(),b){
                (Some(a),Some(b))=>choices|=a.choices_changed(b)?,
                (a,b)=>choices|=a.is_some_and(|f|f.distinct_values.is_some()||f.paged_values.is_some())||b.is_some_and(|f|f.distinct_values.is_some()||f.paged_values.is_some()),
            }
        }
        choices|=old.columns.iter().any(|b|self.column(&b.key).is_none()&&b.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some()||p.paged_values.is_some()));
        let c=HeaderChanges{columns:structural||self.visible_order!=old.visible_order||self.presets!=old.presets||
            self.allow_zero_visible!=old.allow_zero_visible||self.allow_multi_sort!=old.allow_multi_sort,filters,order:self.sort!=old.sort,choices};
        if c.columns&&self.stamp.columns==old.stamp.columns||c.filters&&self.stamp.filters==old.stamp.filters||
           c.order&&self.stamp.order==old.stamp.order||c.choices&&self.stamp.choices==old.stamp.choices{return Err(STALE)}
        Ok(c)
    }
}
impl Action{
    fn matches_committed(&self,old:&Header,new:&Header,changed:HeaderChanges)->bool{
        match self{
            Self::SetColumnVisible{column,visible}=>changed.columns&&new.column(column).is_some_and(|c|c.visible==*visible)&&
                old.columns.iter().filter(|c|&c.key!=column).all(|c|new.column(&c.key).is_some_and(|n|n.visible==c.visible)),
            Self::SetEligibleVisibility{visible}=>changed.columns&&old.columns.iter().all(|c|new.column(&c.key).is_some_and(|n|n.visible==if c.mutable_visibility(){*visible}else{c.visible})),
            // Preset definition is owner-private, but a chooser commit must
            // actually change an exposed authoritative facet. Hidden-only
            // change cannot be qualified here; retain known effect and retire.
            Self::ApplyPreset{..}=>changed.any(),
            Self::SetSort{sort}=>changed.order&&new.sort==*sort,
            Self::SetColumnWidth{column,width_dip}=>{
                if !changed.columns||changed.filters||changed.order||changed.choices||new.stamp.columns<=old.stamp.columns{return false}
                let mut exact=old.clone();exact.stamp.columns=new.stamp.columns;
                let Some(c)=exact.columns.iter_mut().find(|c|&c.key==column)else{return false};
                c.width_dip=width_dip.get();exact==*new
            },
            Self::ApplyFilter{column,criterion}=>Self::filter_commit(old,new,changed,column,&FilterCommitted::Exact{criterion:criterion.clone()}),
            Self::ClearFilter{column}=>Self::filter_commit(old,new,changed,column,&FilterCommitted::Absent),
        }
    }
    fn unchanged_matches(&self,old:&Header)->bool{
        match self{
            Self::ApplyFilter{column,criterion}=>old.column(column).and_then(|c|c.inline_filter.as_ref())
                .is_some_and(|f|matches!(&f.committed,FilterCommitted::Exact{criterion:current} if current==criterion)),
            // Clear is only offered for an active criterion. Unchanged cannot
            // establish exact removal; keep the known effect and retire.
            Self::ClearFilter{..}=>false,
            // A changed admitted width cannot be truthfully Unchanged.
            Self::SetColumnWidth{column,width_dip}=>old.column(column).is_some_and(|c|c.width_dip.to_bits()==width_dip.0),
            _=>true, // original chooser no-effect behavior unchanged
        }
    }
    fn filter_commit(old:&Header,new:&Header,changed:HeaderChanges,column:&str,expected:&FilterCommitted)->bool{
        if !changed.filters||changed.columns||changed.order||old.inline_filter_profile!=Some(FilterProfile::B1)||
            new.stamp.filters<=old.stamp.filters||new.stamp.columns!=old.stamp.columns||new.stamp.order!=old.stamp.order{return false}
        let Some(before)=old.column(column).and_then(|c|c.inline_filter.as_ref())else{return false};
        let Some(after)=new.column(column).and_then(|c|c.inline_filter.as_ref())else{return false};
        // An exact unchanged edit may return Unchanged (checked against the
        // full old pair); Committed requires a real exact target transition.
        before.committed!=after.committed&& &after.committed==expected&&
            old.columns.iter().filter(|c|c.key!=column).all(|a|new.column(&a.key).is_some_and(|b|
                a.filter_active==b.filter_active&&a.filter_summary==b.filter_summary&&
                match (&a.inline_filter,&b.inline_filter){(Some(a),Some(b))=>a.stable_policy_matches(b)&&a.committed==b.committed,(None,None)=>true,_=>false}))
    }
}
/// Immutable integrated projection stored in the actual source Spec. Preview
/// geometry is reused, but no preview writer or author JSON can set this.
#[derive(Clone,Debug)]
pub(crate) struct HeaderRender{pub scope:Scope,pub pair:PairStamp,pub header:Header,pub chrome:GridChromePreview,pub(crate) body_action_profile:Option<Arc<body::BodyProjection>>}
impl HeaderRender{
    pub fn new(scope:Scope,pair:PairStamp,header:Header)->Self{
        let chrome=GridChromePreview{instance:scope.instance.root.clone(),columns:header.columns.iter().map(|c|ChromeColumn{
            key:c.key.clone(),caption:c.caption.clone(),visible:c.visible,filter_text:c.filter_active.then(||c.filter_summary.clone())
        }).collect(),summary:header.owner_summary.clone()};
        Self{scope,pair,header,chrome,body_action_profile:None}
    }
}
// Pair is populated only from the detached strict owner-cell worker candidate.
#[derive(Clone)]
pub(crate) struct Pair{pub header:Header,pub body:BodyStamp,pub spec:Arc<Spec>}
impl Pair{
    pub fn stamp(&self)->PairStamp{PairStamp{header:self.header.stamp,body:self.body}}
    fn body_profile(&self)->Option<&body::BodyProjection>{self.spec.owner_header.as_ref()?.body_action_profile.as_deref()}
    fn has_finite(&self)->bool{
        paged::header_has_finite(&self.header)||self.spec.owner_header.as_ref().is_some_and(|r|paged::header_has_finite(&r.header))
    }
    // Pair.header and the Spec Arc's HeaderRender.header are two actual
    // owners. Across old/new pairs only a proven identical HeaderRender
    // Arc is shared; never infer allocation identity from equal bytes.
    fn finite_pair_memory(&self,already:Option<&Pair>)->Result<usize,Code>{
        let mut n=paged::finite_header_memory(&self.header)?;
        if let Some(render)=&self.spec.owner_header{
            if !already.and_then(|old|old.spec.owner_header.as_ref()).is_some_and(|old|Arc::ptr_eq(render,old)){
                n=n.checked_add(paged::finite_header_memory(&render.header)?).ok_or(OUT_OF_RANGE)?;
            }
        }
        Ok(n)
    }
    fn profile_transition(&self,old:&Self)->Result<(),Code>{match(self.body_profile(),old.body_profile()){(Some(a),Some(b))=>a.validate_transition(b),(None,None)=>Ok(()),_=>Err(STALE)}}
    fn validate(&self)->Result<(),Code>{
        self.header.validate()?;
        let s=&self.spec;let v=s.owner_cell.as_deref().ok_or(INVALID_SCHEMA)?;
        if !self.body.valid()||s.owner_version!=Some(self.body.version)||BodyStamp::from(v.stamp)!=self.body||
            v.capabilities!=Capabilities::default()||v.active.is_some()||v.busy||v.pending.is_some()||v.accepted_first.is_some()||!s.active.is_empty()||
            s.owner_cell_window.is_some()||!s.owner_header.as_ref().is_some_and(|r|r.pair==self.stamp()&&r.header==self.header)||s.columns.len()!=self.header.visible_order.len()||s.rows.len()>4096{return Err(INVALID_SCHEMA)}
        if self.has_finite(){paged::finite_budget(self.finite_pair_memory(None)?)?;}
        if s.columns.is_empty(){if !s.rows.is_empty(){return Err(INVALID_SCHEMA)}}
        else if self.header.source_total!=s.rows.len() as u64{return Err(INVALID_SCHEMA)}
        for (c,k) in s.columns.iter().zip(&self.header.visible_order){
            let h=self.header.column(k).ok_or(INVALID_SCHEMA)?;
            if c.editable||&c.key!=k||c.label!=h.caption||c.width.to_bits()!=h.width_dip.to_bits(){return Err(INVALID_SCHEMA)}
        }
        let mut rows=HashSet::new();
        for r in &s.rows{if !valid_key(&r.key)||!rows.insert(&r.key)||r.cells.len()!=s.columns.len()||r.cells.iter().any(|c|c.len()>4096){return Err(INVALID_SCHEMA)}}
        let first=self.header.sort.first().filter(|t|self.header.visible_order.contains(&t.key));
        match first{Some(t) if s.sort==t.key&&s.descending==t.descending=>{},None if s.sort.is_empty()=>{},_=>return Err(INVALID_SCHEMA)}
        if let Some(p)=s.owner_cell_presentation.as_deref(){
            if p.has_header_filters()||p.grid_chrome_preview().is_some()||p.icon_actions().next().is_some()||p.region_actions().next().is_some(){return Err(INVALID_SCHEMA)}
        }
        if let Some(profile)=self.body_profile(){let render=s.owner_header.as_ref().ok_or(INVALID_SCHEMA)?;profile.validate_for(&render.scope,&self.header,&s.columns,&s.rows,s.owner_cell_presentation.as_deref())?;}
        Ok(())
    }
    fn same_content(&self,old:&Self)->Result<bool,Code>{Ok(self.body_profile()==old.body_profile()&&self.same_body_content(old)?)}
    fn same_width_body(&self,old:&Self,column:&str,width:WidthDip)->Result<bool,Code>{
        let a=&self.spec;let b=&old.spec;
        if self.body_profile()!=old.body_profile()||a.sort!=b.sort||a.descending!=b.descending||a.columns.len()!=b.columns.len()||a.rows.len()!=b.rows.len(){return Ok(false)}
        if !a.columns.iter().zip(&b.columns).all(|(x,y)|x.key==y.key&&x.label==y.label&&x.editable==y.editable&&x.width.to_bits()==if x.key==column{width.0}else{y.width.to_bits()})||
            !a.rows.iter().zip(&b.rows).all(|(x,y)|x.key==y.key&&x.cells==y.cells){return Ok(false)}
        Ok(match (&a.owner_cell_presentation,&b.owner_cell_presentation){
            (None,None)=>true,(Some(x),Some(y))=>Arc::ptr_eq(x,y)||serde_json::to_vec(x.as_ref()).map_err(|_|INVALID_SCHEMA)?==serde_json::to_vec(y.as_ref()).map_err(|_|INVALID_SCHEMA)?,_=>false})
    }
    fn same_body_content(&self,old:&Self)->Result<bool,Code>{
        let a=&self.spec;let b=&old.spec;
        if self.header!=old.header||a.sort!=b.sort||a.descending!=b.descending||a.columns.len()!=b.columns.len()||a.rows.len()!=b.rows.len(){return Ok(false)}
        if !a.columns.iter().zip(&b.columns).all(|(x,y)|x.key==y.key&&x.label==y.label&&x.width.to_bits()==y.width.to_bits()&&x.editable==y.editable)||
            !a.rows.iter().zip(&b.rows).all(|(x,y)|x.key==y.key&&x.cells==y.cells){return Ok(false)}
        Ok(match (&a.owner_cell_presentation,&b.owner_cell_presentation){
            (None,None)=>true,(Some(x),Some(y))=>Arc::ptr_eq(x,y)||serde_json::to_vec(x.as_ref()).map_err(|_|INVALID_SCHEMA)?==serde_json::to_vec(y.as_ref()).map_err(|_|INVALID_SCHEMA)?,
            _=>false})
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum ReceiptOrigin{ProgrammaticWidth}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Receipt{pub serial:u64,#[serde(deserialize_with="named")]pub scope:Scope,#[serde(deserialize_with="named")]pub expected:PairStamp,pub action:Action,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub facet_witness:Option<facet::FacetWitness>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub paged_facet_witness:Option<paged::WitnessWire>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub origin:Option<ReceiptOrigin>}
impl Receipt{
    // Tagged owner receipt admission remains strictly root-only.
    pub fn valid(&self)->bool{self.scope.valid()&&self.valid_fields()}
    // An already registered C1 child Book has a distinct, prevalidated
    // depth-one logical scope. Its neutral/internal lifecycle receipt is
    // not a tagged root receipt, a facet witness or a pointer continuation.
    fn valid_for_book(&self,registered:&Scope,pointer_release:bool)->bool{
        if &self.scope!=registered{return false}
        if self.scope.instance.path.is_empty(){return self.valid()}
        !pointer_release&&self.origin.is_none()&&!matches!(&self.action,Action::SetColumnWidth{..})&&self.facet_witness.is_none()&&self.paged_facet_witness.is_none()&&detail::child_scope_valid(&self.scope)&&self.valid_fields()
    }
    fn valid_fields(&self)->bool{
    if self.origin.is_some()&&(!matches!(&self.action,Action::SetColumnWidth{..})||self.facet_witness.is_some()||self.paged_facet_witness.is_some()){return false}
    if self.serial==0||!self.expected.valid()||self.expected.body.source_epoch!=self.scope.owner_incarnation{return false}
    if (self.facet_witness.is_some()||self.paged_facet_witness.is_some())&&
        (if paged::receipt_finite(self){paged::receipt_wire_bytes(self).is_err()}else{serde_json::to_vec(self).map_or(true,|b|b.len()>filter::MAX_FACET_JSON)}){return false}
    if let Some(w)=&self.paged_facet_witness{
        return self.facet_witness.is_none()&&w.valid_for_receipt(&self.scope,self.expected,&self.action)
    }
    match(&self.action,&self.facet_witness){
        (Action::ApplyFilter{column,criterion},Some(w)) if criterion.operator==FilterOperator::FacetSet&&criterion.paged_selection.is_none()=>
            w.valid()&&w.publication.token.scope==self.scope&&w.publication.token.pair==self.expected&&w.publication.token.column==*column&&
            criterion.selection.as_ref().is_some_and(|s|s.grouping_id==w.publication.token.grouping_id&&
                match(w.intent,s.mode){(facet::FacetIntent::MatchNone,filter::FacetMode::MatchNone)=>true,(facet::FacetIntent::Selection,filter::FacetMode::Include|filter::FacetMode::Exclude)=>true,_=>false}),
        (Action::ApplyFilter{criterion,..},None)=>criterion.operator!=FilterOperator::FacetSet,
        (Action::ClearFilter{column},Some(w))=>w.intent==facet::FacetIntent::Clear&&w.valid()&&w.publication.token.scope==self.scope&&w.publication.token.pair==self.expected&&w.publication.token.column==*column,
        (_,None)=>true,_=>false,
    }
}}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Effect{Indeterminate,Rejected,Unchanged,Committed}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum ViewResult{Current,Published,Retired,CleanupPending}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Phase{Offered,Claimed,Executing,Published,Adopted,Terminal,CleanupPending}
#[derive(Clone,Debug,Serialize)]
pub(crate) struct Transaction{pub receipt:Receipt,pub phase:Phase,pub effect:Option<Effect>,pub view:Option<ViewResult>,pub actual:Option<PairStamp>}
// One current root receipt slot. The old header transaction remains the same
// named wire and only the new explicit body discriminator uses BodyTransaction.
#[derive(Clone,Debug,Serialize)]
#[serde(untagged)]
enum RootTransaction{Header(Transaction),Body(body_actor::BodyTransaction)}
impl RootTransaction{
    fn phase(&self)->Phase{match self{Self::Header(t)=>t.phase,Self::Body(t)=>t.phase}}
    fn header(&self)->Option<&Transaction>{match self{Self::Header(t)=>Some(t),Self::Body(_)=>None}}
    fn header_mut(&mut self)->Option<&mut Transaction>{match self{Self::Header(t)=>Some(t),Self::Body(_)=>None}}
    fn body(&self)->Option<&body_actor::BodyTransaction>{match self{Self::Body(t)=>Some(t),Self::Header(_)=>None}}
    fn body_mut(&mut self)->Option<&mut body_actor::BodyTransaction>{match self{Self::Body(t)=>Some(t),Self::Header(_)=>None}}
    fn retire_pre_effect(&mut self){match self{
        Self::Header(t)=>{t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current)},
        Self::Body(t)=>t.reject_pre_effect(),
    }}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum PublicationKind{Install,Refresh}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Prior{#[serde(deserialize_with="named")]pub body:BodyStamp,#[serde(deserialize_with="nullable_header")]pub header:Option<HeaderStamp>}
fn nullable_header<'de,D:Deserializer<'de>>(d:D)->Result<Option<HeaderStamp>,D::Error>{Option::<Object<HeaderStamp>>::deserialize(d).map(|x|x.map(|v|v.0))}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PublicationId{pub serial:u64,pub kind:PublicationKind,#[serde(deserialize_with="named")]pub scope:Scope,#[serde(deserialize_with="named")]pub prior:Prior,#[serde(deserialize_with="named")]pub actual:PairStamp}
impl PublicationId{pub fn valid(&self)->bool{self.serial!=0&&self.scope.valid()&&self.prior.body.valid()&&self.actual.valid()&&self.actual.body.source_epoch==self.scope.owner_incarnation&&self.actual.body.successor(self.prior.body)&&match(self.kind,self.prior.header){(PublicationKind::Install,None)=>true,(PublicationKind::Refresh,Some(h))=>self.actual.header.same_or_newer(h),_=>false}}}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum PublicationPhase{PendingAdoption,Adopted,Retired}
#[derive(Clone,Debug,Serialize)]
pub(crate) struct Publication{pub identity:PublicationId,pub phase:PublicationPhase}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct Drawn{pub lease:NativeLease,pub frame:u64,pub pair:PairStamp}
/// Internal result of an actually delivered local pointer root receipt.
/// Not serialized and never decoded from a foreign caller.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum ReleaseKind{Header,Body}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct HeaderReleasePermit{kind:ReleaseKind,scope:Scope,expected:PairStamp,serial:u64,drawn:Drawn}
impl HeaderReleasePermit{
    #[cfg(any(windows,test))]
    pub(crate) fn delivered(r:&Receipt,w:Drawn)->Self{Self{kind:ReleaseKind::Header,scope:r.scope.clone(),expected:r.expected,serial:r.serial,drawn:w}}
    #[cfg(any(test,all(windows,target_pointer_width="64")))]pub(crate) fn delivered_body(r:&body::BodyReceipt,w:Drawn)->Self{Self{kind:ReleaseKind::Body,scope:r.scope.clone(),expected:r.expected,serial:r.serial,drawn:w}}
    pub(crate) fn scope(&self)->&Scope{&self.scope}
    #[cfg(any(windows,test))]
    pub(crate) fn drawn(&self)->Drawn{self.drawn}
}
#[cfg(windows)]
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct PagedSubmitPermit{scope:Scope,serial:u64,drawn:Drawn}
#[cfg(windows)]
impl PagedSubmitPermit{
    pub(crate) fn delivered(r:&Receipt,w:Drawn)->Self{Self{scope:r.scope.clone(),serial:r.serial,drawn:w}}
    pub(crate) fn scope(&self)->&Scope{&self.scope}
    pub(crate) fn drawn(&self)->Drawn{self.drawn}
    pub(crate) fn matches_release(&self,r:&HeaderReleasePermit)->bool{
        r.kind==ReleaseKind::Header&&r.scope==self.scope&&r.serial==self.serial&&r.expected==self.drawn.pair&&r.drawn==self.drawn
    }
}
struct NativeOffer{drawn:Drawn,at:Instant,release_available:bool}
// Local focus continuation is not source authority and never part of wire.
// It is scoped to one actually delivered regular scalar root transaction.
struct ScalarFocusIntent{receipt:Receipt,lease:NativeLease,column:String,policy:filter::FilterPolicy,clear_allowed:bool}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum ScalarFocusProgress{Pending(PairStamp),Acknowledged(PairStamp),Denied}
struct ProgrammaticWidthPermit{lease:NativeLease,at:Instant}
/// Internal actual grip reservation, no serialized receipt or owner effect.
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct ResizeCapture{scope:Scope,pair:PairStamp,lease:NativeLease,column:String,id:u64}

#[derive(Default)]
pub(crate) struct Book{serial:u64,root:Option<Entry>,
    // Opt-in C1 registry authority; default root has no detail lane.
    detail_registry:Option<u64>,
    detail_child_incarnation:u64,
}
struct Entry{
    scope:Scope,session:u64,thread:ThreadId,native_scope_epoch:u64,body:BodyStamp,pair:Option<Pair>,publication:Option<Publication>,transaction:Option<RootTransaction>,archived:VecDeque<Transaction>,current_ack:bool,acknowledged:Option<Transaction>,body_acknowledged:Option<body_actor::BodyTransaction>,
    native:Option<Drawn>,last_drawn:Option<Drawn>,offer:Option<NativeOffer>,programmatic_width:Option<ProgrammaticWidthPermit>,resize_capture:Option<ResizeCapture>,source_uncertain:bool,retired:bool,facet:facet::FacetBook,paged:paged::PagedLane,scalar_focus_intent:Option<ScalarFocusIntent>,
}
impl Entry{
    fn held(&self)->bool{self.publication.as_ref().is_some_and(|p|p.phase==PublicationPhase::PendingAdoption)||
        self.transaction.as_ref().is_some_and(|t|t.phase()!=Phase::Terminal||!self.current_ack&&(matches!(t,RootTransaction::Body(_))||t.header().is_some_and(|h|matches!(&h.receipt.action,Action::SetColumnWidth{..}))))}
    fn unacknowledged(&self)->usize{self.archived.len()+if self.transaction.as_ref().is_some_and(|t|t.phase()==Phase::Terminal)&&!self.current_ack{1}else{0}}
    fn ready(&self)->bool{!self.held()&&!self.source_uncertain&&!self.retired&&self.unacknowledged()<MAX_UNACK_TERMINALS&&self.pair.as_ref().is_some_and(|p|self.native.is_some_and(|d|d.pair==p.stamp()&&d.lease.interactive))}
    fn finite_context(&self)->bool{
        self.pair.as_ref().is_some_and(Pair::has_finite)||self.paged.has_finite_retained()||
            self.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|paged::receipt_finite(&t.receipt))||
            self.acknowledged.as_ref().is_some_and(|t|paged::receipt_finite(&t.receipt))||
            self.archived.iter().any(|t|paged::receipt_finite(&t.receipt))
    }
    // Scoped finite heap proof only: actual distinct owned pair headers and
    // current/historical receipt allocations. Paged model/proof itself is
    // charged separately by the caller; existing raw read/ledger limits stay.
    fn finite_outside(&self,force:bool)->Result<usize,Code>{
        if !force&&!self.finite_context(){return Ok(0)}
        let mut n=self.pair.as_ref().map_or(Ok(0),|p|p.finite_pair_memory(None))?;
        if let Some(t)=&self.transaction{
            n=n.saturating_add(std::mem::size_of::<RootTransaction>()).saturating_add(match t{
                RootTransaction::Header(t)=>paged::receipt_heap(&t.receipt),
                RootTransaction::Body(t)=>paged::body_receipt_heap(&t.receipt)});
            if self.facet.mutation_held(){
                // Flat hold is an exact clone of the current witness, with
                // no independently granted field. The source allocation is
                // an upper bound on the held clone; it remains charged.
                let w=t.header().and_then(|t|t.receipt.facet_witness.as_ref()).ok_or(STALE)?;
                n=n.saturating_add(std::mem::size_of::<facet::FacetWitness>()).saturating_add(paged::flat_witness_heap(w));
            }
        }
        if let Some(t)=&self.acknowledged{
            n=n.saturating_add(std::mem::size_of::<Transaction>()).saturating_add(paged::receipt_heap(&t.receipt));
        }
        if let Some(t)=&self.body_acknowledged{
            n=n.saturating_add(std::mem::size_of::<body_actor::BodyTransaction>()).saturating_add(paged::body_receipt_heap(&t.receipt));
        }
        n=n.saturating_add(self.archived.capacity().saturating_mul(std::mem::size_of::<Transaction>()));
        for t in &self.archived{n=n.saturating_add(paged::receipt_heap(&t.receipt));}
        if let Some(i)=&self.scalar_focus_intent{
            n=n.saturating_add(std::mem::size_of::<ScalarFocusIntent>()).saturating_add(paged::receipt_heap(&i.receipt))
                .saturating_add(i.column.capacity()).saturating_add(i.policy.operators.capacity().saturating_mul(std::mem::size_of::<FilterOperator>()))
                .saturating_add(i.policy.value_kinds.capacity().saturating_mul(std::mem::size_of::<filter::FilterValueKind>()));
        }
        paged::finite_budget(n)?;Ok(n)
    }
    fn finite_view_outside(&self,view:&HeaderRender)->Result<usize,Code>{
        if !self.finite_context(){return Ok(0)}
        let n=self.finite_outside(true)?.saturating_add(paged::finite_header_memory(&view.header)?);
        paged::finite_budget(n.saturating_add(self.paged.retained_memory()))?;Ok(n)
    }
    fn finite_pair_transition(&self,pair:&Pair,incoming:usize,new_tx:usize)->Result<(),Code>{
        if !self.finite_context()&&!pair.has_finite(){return Ok(())}
        let base=self.finite_outside(true)?.saturating_add(self.paged.retained_memory())
            .saturating_add(pair.finite_pair_memory(self.pair.as_ref())?);
        // Next actual view is a deep clone of Pair.header (not either stored
        // copy). Charge its source capacity bound before publication, so
        // mixed-profile actor admission can never ignore the third copy.
        let view=paged::finite_header_memory(&pair.header)?;
        // Actual incoming receipt and actual prebuilt next transaction
        // overlap the prior pair/transaction/proof. Retain separate future
        // acknowledged clone liability; terminal cleanup never rechecks cap.
        paged::finite_budget(base.saturating_add(incoming).saturating_add(new_tx).saturating_add(new_tx))?;
        paged::finite_budget(base.saturating_add(view).saturating_add(new_tx))
    }
    fn finite_offer_root(&self,r:&Receipt,tx:&Receipt,prepared:Option<&paged::PreparedPagedAction>,flat:Option<&facet::FacetWitness>,view:Option<&HeaderRender>)->Result<(),Code>{
        let outside=if let Some(p)=prepared{p.outside_charge()}else if let Some(v)=view{self.finite_view_outside(v)?}else{self.finite_outside(true)?};
        let mut base=outside.saturating_add(self.paged.retained_memory());
        if !self.current_ack&&self.transaction.as_ref().and_then(RootTransaction::header).is_some(){
            // Existing bounded history may need one new VecDeque buffer
            // while moving the old terminal. Reserve full maximum slots;
            // the actual existing buffer remains charged above.
            base=base.saturating_add(MAX_UNACK_TERMINALS.saturating_mul(std::mem::size_of::<Transaction>()));
        }
        let current=paged::receipt_memory(r);let next=std::mem::size_of::<RootTransaction>().saturating_add(paged::receipt_heap(tx));
        let flat=flat.map_or(0,|w|std::mem::size_of::<facet::FacetWitness>().saturating_add(paged::flat_witness_heap(w)));
        // Current phase: real prepared proof/wire, offered receipt and
        // prebuilt future root tx; optional actual flat witness clone.
        let offer=base.saturating_add(prepared.map_or(0,paged::PreparedPagedAction::actual_memory)).saturating_add(current)
            .saturating_add(next).saturating_add(flat).saturating_add(paged::receipt_transport_bound(r)?);
        paged::finite_budget(offer)?;
        // Future ACK/ordinary scalar-focus clone liability. Exact prior
        // root receipts stay charged until their natural retirement.
        let focus=match &r.action{
            Action::ApplyFilter{column,criterion} if criterion.paged_selection.is_none()&&criterion.selection.is_none()&&criterion.operator!=FilterOperator::FacetSet=>Some(column),
            Action::ClearFilter{column} if r.paged_facet_witness.is_none()&&r.facet_witness.is_none()=>Some(column),
            _=>None
        }.and_then(|column|self.pair.as_ref().and_then(|p|p.header.column(column)).and_then(|c|c.inline_filter.as_ref()).and_then(|f|f.policy.as_ref()).map(|p|(column,p))).map(|(column,p)|
            std::mem::size_of::<ScalarFocusIntent>().saturating_add(current).saturating_add(column.capacity())
                .saturating_add(p.operators.capacity().saturating_mul(std::mem::size_of::<FilterOperator>()))
                .saturating_add(p.value_kinds.capacity().saturating_mul(std::mem::size_of::<filter::FilterValueKind>()))).unwrap_or(0);
        // Width's exact old-header clone and same-content successor may
        // coexist with both new stored headers. All other actions may change
        // Choices/U within the fixed held finite profile ceiling; reserve
        // all three new copies even before the owner effect.
        let successor_one=self.pair.as_ref().map_or(Ok::<usize,Code>(0),|p|{
            let one=if matches!(&r.action,Action::SetColumnWidth{..}){
                paged::finite_header_same_bound(&p.header)?
            }else{paged::finite_header_successor_bound(&p.header)?};
            Ok(one.saturating_add(paged::receipt_finite_successor_extra(r)))
        })?;
        // Current slot plus independent held receipt/proof survive into
        // prepare_pair. Prepared full action/witness/proof is an upper
        // bound on the retained proof. Match the two actual pair phases
        // separately, including their additional transaction/ACK copies.
        let retained=base.saturating_add(next).saturating_add(focus).saturating_add(flat)
            .saturating_add(prepared.map_or(0,|p|p.actual_memory().saturating_add(current)));
        paged::finite_budget(retained.saturating_add(successor_one.saturating_mul(2))
            .saturating_add(paged::receipt_ack_input_bound(r)?).saturating_add(next).saturating_add(next))?;
        paged::finite_budget(retained.saturating_add(successor_one.saturating_mul(3)).saturating_add(next))
    }
}
#[derive(Serialize)]
struct BodyValue<'a>{snapshot:SnapshotView<'a>,capabilities:Capabilities}
#[derive(Serialize)]
struct SnapshotView<'a>{columns:&'a[BodyColumn],rows:&'a[Row],sort:Option<BodySort>,active:Option<()>,#[serde(skip_serializing_if="Option::is_none")]presentation:Option<&'a Presentation>}
fn body_value(p:&Pair)->BodyValue<'_>{BodyValue{snapshot:SnapshotView{columns:&p.spec.columns,rows:&p.spec.rows,
    sort:(!p.spec.sort.is_empty()).then(||BodySort{key:p.spec.sort.clone(),descending:p.spec.descending}),active:None,presentation:p.spec.owner_cell_presentation.as_deref()},capabilities:Capabilities::default()}}
#[derive(Serialize)]
pub(crate) struct Read<'a>{scope:&'a Scope,actual:Option<PairStamp>,body:BodyStamp,body_value:Option<BodyValue<'a>>,header:Option<&'a Header>,
    transaction:Option<&'a RootTransaction>,publication:Option<&'a Publication>,#[serde(skip_serializing_if="Option::is_none")]body_action_profile:Option<&'a body::BodyProjection>,source_uncertain:bool,retired:bool,presented:bool,enabled:bool}
// Reserve maximum full read, including both retained records and escaped keys.
fn reserve_read(pair:&Pair,retained_facet:bool)->Result<(),Code>{
    // Root path is exactly the existing reservation. Internal C1 child uses
    // the same full response reservation with one worst escaped occurrence.
    match pair.spec.owner_header.as_ref().map_or(0,|r|r.scope.instance.path.len()){
        0=>reserve_read_scoped(pair,false,retained_facet),1=>reserve_read_scoped(pair,true,retained_facet),_=>Err(UNSUPPORTED),
    }
}
fn reserve_read_scoped(pair:&Pair,nested:bool,retained_facet:bool)->Result<(),Code>{
    struct Count(usize);
    impl Write for Count{fn write(&mut self,b:&[u8])->io::Result<usize>{self.0=self.0.checked_add(b.len()).filter(|&n|n<=crate::MAX_INPUT_BYTES).ok_or_else(||io::Error::other("owner header read limit"))?;Ok(b.len())}fn flush(&mut self)->io::Result<()>{Ok(())}}
    let n=u64::MAX;let key=char::from(92).to_string().repeat(256);
    let path=if nested{vec![Occurrence{master_occurrence:key.clone(),relation:key.clone()}]}else{vec![]};
    let scope=Scope{instance:Instance{root:key.clone(),path},lease:n,owner_incarnation:n,attachment:n,document_generation:n};
    let stamp=PairStamp{header:HeaderStamp{source:n,columns:n,filters:n,order:n,choices:n},body:BodyStamp{version:Version{generation:n,revision:n},data_epoch:n,source_epoch:n}};
    let sort=Action::SetSort{sort:(0..MAX_CATALOG).map(|_|SortTerm{key:key.clone(),descending:false}).collect()};
    // B1 values allow 4096 UTF-16 units: six-byte JSON escape per unit is
    // worst-case. Reserve the larger complete action, not a guessed delta.
    let action=if pair.header.inline_filter_profile==Some(FilterProfile::B1){
        let filter=Action::ApplyFilter{column:key.clone(),criterion:FilterCriterion{paged_selection:None,selection:None,column:key.clone(),
            operator:FilterOperator::GreaterEqual,values:vec![FilterScalar::Text{value:"\u{0001}".repeat(MAX_TEXT)}]}};
        let mut a=Count(0);let mut b=Count(0);
        serde_json::to_writer(&mut a,&sort).map_err(|_|OUT_OF_RANGE)?;
        serde_json::to_writer(&mut b,&filter).map_err(|_|OUT_OF_RANGE)?;
        if b.0>a.0{filter}else{sort}
    }else{sort};
    let tx=RootTransaction::Header(Transaction{receipt:Receipt{serial:n,scope:scope.clone(),expected:stamp,action,facet_witness:None,paged_facet_witness:None,origin:None},phase:Phase::CleanupPending,effect:Some(Effect::Indeterminate),view:Some(ViewResult::CleanupPending),actual:Some(stamp)});
    let publication=Publication{identity:PublicationId{serial:n,kind:PublicationKind::Refresh,scope:scope.clone(),prior:Prior{body:stamp.body,header:Some(stamp.header)},actual:stamp},phase:PublicationPhase::PendingAdoption};
    let read=Read{scope:&scope,actual:Some(stamp),body:stamp.body,body_value:Some(body_value(pair)),header:Some(&pair.header),transaction:Some(&tx),publication:Some(&publication),body_action_profile:pair.body_profile(),source_uncertain:false,retired:false,presented:false,enabled:false};
    let mut count=Count(0);
    serde_json::to_writer(&mut count,&read).map_err(|_|OUT_OF_RANGE)?;
    if pair.header.columns.iter().any(|c|c.resize.is_some()){count.write_all(br#","origin":"programmatic_width""#).map_err(|_|OUT_OF_RANGE)?;}
    if pair.body_profile().is_some(){
        // Full read reserves the entire optional projection plus a worst
        // bounded body receipt, conservatively in addition to the old header
        // receipt. No actual publication or effect before all bounds pass.
        let tx=RootTransaction::Body(body_actor::worst_body_transaction(&scope,stamp,key));
        serde_json::to_writer(&mut count,&tx).map_err(|_|OUT_OF_RANGE)?;
    }
    // Current or retained facet receipts can occupy the entire separately
    // bounded 4MiB. Reserve conservatively on top of the old worst receipt;
    // unchanged default profiles retain the original exact bound.
    if (retained_facet||pair.header.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some()||p.paged_values.is_some())))&&
        count.0.checked_add(filter::MAX_FACET_JSON).is_none_or(|n|n>crate::MAX_INPUT_BYTES){return Err(OUT_OF_RANGE)}
    Ok(())
}
enum CommitRecord{Publication(Publication),Transaction(Transaction),Body(body_actor::BodyTransaction)}
/// Borrow exact Book through no-fail actor commit; ordinary cell book/Spec are
/// prepared with same Arc/version before this and committed in the same turn.
pub(crate) struct Prepared<'a>{entry:&'a mut Entry,serial:&'a mut u64,next_serial:u64,pair:Pair,record:CommitRecord}
impl Prepared<'_>{
    pub(crate) fn detail_publication_identity(&self)->Option<PublicationId>{
        match &self.record{CommitRecord::Publication(p)=>Some(p.identity.clone()),CommitRecord::Transaction(_)|CommitRecord::Body(_)=>None}
    }
    pub(crate) fn commit(self){
        let Self{entry,serial,next_serial,pair,record}=self;
        entry.facet.invalidate();entry.paged.invalidate();entry.body=pair.body;entry.pair=Some(pair);entry.native=None;entry.offer=None;entry.programmatic_width=None;entry.resize_capture=None;*serial=next_serial;
        match record{
            CommitRecord::Publication(p)=>{entry.scalar_focus_intent=None;entry.publication=Some(p)},
            CommitRecord::Transaction(t)=>entry.transaction=Some(RootTransaction::Header(t)),
            CommitRecord::Body(t)=>{entry.scalar_focus_intent=None;entry.transaction=Some(RootTransaction::Body(t))}
        }
    }
}

impl Book{
    #[cfg(test)]
    pub(crate) fn finite_test_read_identity(&self,scope:&Scope)->Result<(u64,(u64,Option<(u64,u64,bool)>)),Code>{
        Ok((self.serial,self.entry(scope)?.paged.finite_test_read_identity()))
    }
    #[cfg(test)]
    pub(crate) fn finite_test_retained(&self,scope:&Scope)->Result<(usize,usize,usize,usize),Code>{
        let e=self.entry(scope)?;
        let pair=e.pair.as_ref().ok_or(STALE)?.finite_pair_memory(None)?;
        let now=e.transaction.as_ref().and_then(RootTransaction::header).ok_or(STALE)?;
        let prior=e.acknowledged.as_ref().ok_or(STALE)?;
        Ok((pair,paged::receipt_heap(&now.receipt),paged::receipt_heap(&prior.receipt),e.paged.retained_memory()))
    }
    fn next(&self)->Result<u64,Code>{self.serial.checked_add(1).ok_or(OUT_OF_RANGE)}
    fn entry(&self,scope:&Scope)->Result<&Entry,Code>{self.root.as_ref().filter(|e|e.scope==*scope).ok_or(STALE)}
    fn entry_mut(&mut self,scope:&Scope)->Result<&mut Entry,Code>{self.root.as_mut().filter(|e|e.scope==*scope).ok_or(STALE)}
    pub fn manages(&self,name:&str)->bool{self.root.as_ref().is_some_and(|e|e.scope.instance.root==name)}
    pub fn held(&self)->bool{self.root.as_ref().is_some_and(|e|e.held()||e.resize_capture.is_some())}
    pub fn has_mode(&self)->bool{self.root.is_some()}
    pub fn terminal_capacity_exhausted(&self)->bool{self.root.as_ref().is_some_and(|e|e.unacknowledged()>=MAX_UNACK_TERMINALS)}
    pub fn scope(&self)->Option<Scope>{self.root.as_ref().map(|e|e.scope.clone())}
    pub fn can_close(&self)->bool{self.root.as_ref().is_none_or(|e|!e.held()&&e.resize_capture.is_none()&&e.unacknowledged()==0&&!e.facet.debt()&&!e.paged.debt()&&(e.retired||e.pair.is_none()))}
    // Unlike final host destruction, a live surface unbind would strand even
    // a provisional owner registration (its exact SDK transport needs that
    // attachment). Abort or retire before unbinding.
    pub fn can_detach(&self)->bool{self.root.as_ref().is_none_or(|e|!e.held()&&e.resize_capture.is_none()&&e.unacknowledged()==0&&!e.facet.debt()&&!e.paged.debt()&&e.retired)}
    pub fn reset_closed(&mut self){if self.can_close(){self.root=None}}
    pub fn invalidate_bound_native(&mut self){if let Some(s)=self.scope(){let _=self.invalidate_native(&s);if let Ok(e)=self.entry_mut(&s){e.facet.invalidate();e.paged.invalidate()}}}
    /// Existing BodyStamp excludes native session/attachment/scope. A detached
    /// or remounted raw actor may keep exactly the same body triple. Every
    /// worker publication must bind the actual current raw NativeLease and
    /// document tree epoch independently. No caller-provided scope can heal it.
    pub fn check_bound_native(&self,scope:&Scope,current:Option<NativeLease>,document_generation:u64)->Result<(),Code>{
        let e=self.entry(scope)?;
        let l=current.ok_or(STALE)?;
        if document_generation!=e.scope.document_generation||l.session!=e.session||l.thread!=e.thread||
            l.attachment!=e.scope.attachment||l.scope_epoch!=e.native_scope_epoch{return Err(STALE)}
        Ok(())
    }
    pub fn check_offer_native(&self,r:&Receipt,current:NativeLease,document_generation:u64)->Result<(),Code>{
        self.check_bound_native(&r.scope,Some(current),document_generation)?;
        let e=self.entry(&r.scope)?;
        if r.origin==Some(ReceiptOrigin::ProgrammaticWidth){return if e.programmatic_width.as_ref().is_some_and(|p|p.lease==current)&&self.transaction(r).is_some(){Ok(())}else{Err(STALE)}}
        let o=e.offer.as_ref().ok_or(STALE)?;
        if o.drawn.lease!=current||!current.interactive||self.transaction(r).is_none(){return Err(STALE)}
        Ok(())
    }
    pub fn check_thread(&self,scope:&Scope,thread:ThreadId)->Result<(),Code>{if self.entry(scope)?.thread==thread{Ok(())}else{Err(STALE)}}
    #[cfg(any(windows,test))]pub(crate) fn detail_drawn_matches(&self,scope:&Scope,w:Drawn)->Result<(),Code>{
        let e=self.entry(scope)?;
        if e.resize_capture.is_some()||!e.ready()||!w.lease.interactive||e.native!=Some(w)||e.unacknowledged()!=0||e.facet.debt()||e.facet.has_page()||e.paged.debt()||e.paged.active(){return Err(STALE)}
        Ok(())
    }
    /// Single root first slice. Only internal host supplies actual existing
    /// owner body, native lease and document generation. No public attach op.
    pub fn attach(&mut self,instance:Instance,body:BodyStamp,lease:NativeLease,document_generation:u64,source_uncertain:bool)->Result<Scope,Code>{
        instance.validate()?;if self.root.is_some(){return Err(BUSY)}
        if !body.valid()||lease.session==0||lease.attachment==0||lease.scope_epoch==0||document_generation==0||source_uncertain{return Err(STALE)}
        let n=self.next()?;let scope=Scope{instance,lease:n,owner_incarnation:body.source_epoch,attachment:lease.attachment,document_generation};
        if !scope.valid(){return Err(INVALID_SCHEMA)}
        self.attach_prevalidated(scope.clone(),body,lease);Ok(scope)
    }
    // Private no-fail insertion, after exact scope/lease checks by the caller.
    fn attach_prevalidated(&mut self,scope:Scope,body:BodyStamp,lease:NativeLease){
        let n=scope.lease;
        self.root=Some(Entry{scope,session:lease.session,thread:lease.thread,native_scope_epoch:lease.scope_epoch,body,pair:None,publication:None,transaction:None,archived:VecDeque::new(),current_ack:false,acknowledged:None,body_acknowledged:None,native:None,last_drawn:None,offer:None,programmatic_width:None,resize_capture:None,source_uncertain:false,retired:false,facet:Default::default(),paged:Default::default(),scalar_focus_intent:None});self.serial=n;
    }
    pub fn abort_attach(&mut self,scope:&Scope)->Result<(),Code>{let e=self.entry(scope)?;if e.pair.is_some()||e.transaction.is_some()||e.publication.is_some(){return Err(BUSY)}self.root=None;Ok(())}
    pub fn read(&self,instance:&Instance)->Result<Read<'_>,Code>{
        instance.validate()?;let e=self.root.as_ref().filter(|e|e.scope.instance==*instance).ok_or(UNKNOWN_CONTROL)?;
        Ok(Read{scope:&e.scope,actual:e.pair.as_ref().map(Pair::stamp),body:e.body,body_value:e.pair.as_ref().map(body_value),header:e.pair.as_ref().map(|p|&p.header),
            transaction:e.transaction.as_ref(),publication:e.publication.as_ref(),body_action_profile:e.pair.as_ref().and_then(Pair::body_profile),source_uncertain:e.source_uncertain,retired:e.retired,presented:e.native.is_some(),enabled:e.ready()})
    }
    #[cfg(windows)]
    fn paged_submit_transaction<'a>(&'a self,p:&PagedSubmitPermit)->Option<&'a Transaction>{
        let e=self.entry(&p.scope).ok()?;
        e.transaction.as_ref().and_then(RootTransaction::header).filter(|t|t.receipt.scope==p.scope&&
            t.receipt.serial==p.serial&&t.receipt.expected==p.drawn.pair&&t.receipt.paged_facet_witness.is_some()&&
            matches!(t.phase,Phase::Offered|Phase::Claimed)&&e.paged.held_receipt_matches(&t.receipt))
    }
    #[cfg(windows)]
    pub(crate) fn paged_submit_current(&self,p:&PagedSubmitPermit,now:Instant)->bool{
        self.paged_submit_transaction(p).is_some_and(|t|self.entry(&p.scope).is_ok_and(|e|
            e.native==Some(p.drawn)&&e.offer.as_ref().is_some_and(|o|o.drawn==p.drawn))&&
            self.admit(&t.receipt,p.drawn.lease.thread,now).is_ok())
    }
    #[cfg(windows)]
    pub(crate) fn cancel_paged_submit(&mut self,p:&PagedSubmitPermit)->Result<bool,Code>{
        if self.paged_submit_transaction(p).is_none(){return Ok(false)}
        self.invalidate_native(&p.scope)?;Ok(true)
    }
    pub(crate) fn paged_ack_pending(&self,r:&Receipt)->bool{
        r.paged_facet_witness.is_some()&&self.entry(&r.scope).is_ok_and(|e|!e.current_ack&&
            e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt==*r&&t.phase==Phase::Terminal)&&
            e.paged.held_receipt_matches(r))
    }
    #[cfg(windows)]
    pub(crate) fn mark_scalar_focus_intent(&mut self,r:&Receipt,w:Drawn){
        let Ok(e)=self.entry_mut(&r.scope)else{return};
        if e.retired||e.source_uncertain||r.facet_witness.is_some()||r.paged_facet_witness.is_some()||
            !e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt==*r&&t.phase==Phase::Offered)||
            !e.offer.as_ref().is_some_and(|o|o.drawn==w)||e.native!=Some(w)||w.pair!=r.expected{return}
        let column=match &r.action{
            Action::ApplyFilter{column,criterion} if criterion.paged_selection.is_none()&&criterion.selection.is_none()&&criterion.operator!=FilterOperator::FacetSet=>column,
            Action::ClearFilter{column}=>column,_=>return
        };
        let Some(p)=e.pair.as_ref().and_then(|p|p.header.column(column)).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref())else{return};
        let Some(policy)=p.policy.as_ref()else{return};
        if policy.editor==filter::FilterEditor::Facet||p.date_picker.is_some()||p.distinct_values.is_some()||p.paged_values.is_some()||matches!(&p.committed,FilterCommitted::Opaque){return}
        e.scalar_focus_intent=Some(ScalarFocusIntent{receipt:r.clone(),lease:w.lease,column:column.clone(),policy:policy.clone(),clear_allowed:p.clear_allowed});
    }
    #[cfg(windows)]
    pub(crate) fn cancel_scalar_focus_intent(&mut self,r:&Receipt){
        if let Ok(e)=self.entry_mut(&r.scope){if e.scalar_focus_intent.as_ref().is_some_and(|i|i.receipt==*r){e.scalar_focus_intent=None;}}
    }
    pub(crate) fn scalar_focus_ack_pending(&self,r:&Receipt)->bool{
        self.entry(&r.scope).is_ok_and(|e|!e.current_ack&&e.scalar_focus_intent.as_ref().is_some_and(|i|i.receipt==*r)&&
            e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt==*r&&t.effect.zip(t.view).is_some_and(|(effect,view)|Self::definite_terminal(t,effect,view))))
    }
    #[cfg(windows)]
    pub(crate) fn scalar_focus_progress(&self,r:&Receipt,drawn:Option<Drawn>)->ScalarFocusProgress{
        use ScalarFocusProgress::*;
        let Ok(e)=self.entry(&r.scope)else{return Denied};
        let Some(i)=e.scalar_focus_intent.as_ref().filter(|i|i.receipt==*r)else{return Denied};
        let Some(t)=e.transaction.as_ref().and_then(RootTransaction::header).filter(|t|t.receipt==*r)else{return Denied};
        let Some(p)=e.pair.as_ref()else{return Denied};let pair=p.stamp();
        if e.retired||e.source_uncertain||pair!=t.actual.unwrap_or(r.expected){return Denied}
        let Some(c)=p.header.column(&i.column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref())else{return Denied};
        if c.policy.as_ref()!=Some(&i.policy)||c.clear_allowed!=i.clear_allowed||c.date_picker.is_some()||c.distinct_values.is_some()||c.paged_values.is_some(){return Denied}
        if t.phase!=Phase::Terminal{return if drawn.is_none()&&matches!(t.phase,Phase::Offered|Phase::Claimed|Phase::Executing|Phase::Published|Phase::Adopted){Pending(pair)}else{Denied}}
        if t.effect!=Some(Effect::Committed)||t.view!=Some(ViewResult::Published)||t.actual!=Some(pair)||
            pair==r.expected{return Denied}
        let committed=match &r.action{
            Action::ApplyFilter{criterion,..}=>matches!(&c.committed,FilterCommitted::Exact{criterion:actual} if actual==criterion),
            Action::ClearFilter{..}=>matches!(&c.committed,FilterCommitted::Absent),_=>false
        };
        if !committed{return Denied}
        if !e.current_ack{return if drawn.is_none(){Pending(pair)}else{Denied}}
        if !e.acknowledged.as_ref().is_some_and(|a|a.receipt==*r&&a.phase==Phase::Terminal&&a.effect==t.effect&&a.view==t.view&&a.actual==t.actual){return Denied}
        if let Some(w)=drawn{
            if !e.ready()||e.native!=Some(w)||w.pair!=pair||!w.lease.interactive||w.lease.session!=i.lease.session||
                w.lease.attachment!=i.lease.attachment||w.lease.thread!=i.lease.thread||w.lease.scope_epoch!=i.lease.scope_epoch||
                w.lease.focus_epoch!=i.lease.focus_epoch||w.lease.geometry_epoch!=i.lease.geometry_epoch{return Denied}
        }
        Acknowledged(pair)
    }
    pub(crate) fn width_ack_pending(&self,r:&Receipt)->bool{matches!(&r.action,Action::SetColumnWidth{..})&&self.entry(&r.scope).is_ok_and(|e|!e.current_ack&&e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt==*r&&matches!(t.phase,Phase::Terminal|Phase::Adopted)))}
    pub fn transaction(&self,r:&Receipt)->Option<&Transaction>{
        let e=self.entry(&r.scope).ok()?;
        e.transaction.as_ref().and_then(RootTransaction::header).filter(|t|t.receipt==*r).or_else(||e.archived.iter().find(|t|t.receipt==*r)).or_else(||e.acknowledged.as_ref().filter(|t|t.receipt==*r))
    }
    pub fn publication(&self,p:&PublicationId)->Option<&Publication>{self.entry(&p.scope).ok()?.publication.as_ref().filter(|x|x.identity==*p)}
    pub fn prepare_install(&mut self,scope:&Scope,expected:BodyStamp,pair:Pair)->Result<Prepared<'_>,Code>{self.prepare_publication(scope,Prior{body:expected,header:None},pair)}
    pub fn prepare_refresh(&mut self,scope:&Scope,expected:PairStamp,pair:Pair)->Result<Prepared<'_>,Code>{self.prepare_publication(scope,Prior{body:expected.body,header:Some(expected.header)},pair)}
    fn prepare_publication(&mut self,scope:&Scope,prior:Prior,pair:Pair)->Result<Prepared<'_>,Code>{
        let e=self.entry(scope)?;
        if e.held()||e.resize_capture.is_some()||e.paged.mutation_held(){return Err(BUSY)}
        if e.retired||e.source_uncertain||e.body!=prior.body||e.pair.as_ref().map(|p|p.header.stamp)!=prior.header||!pair.body.successor(e.body){return Err(STALE)}
        if prior.header.is_some_and(|old|!pair.header.stamp.same_or_newer(old)){return Err(STALE)}
        // A changed owner projection cannot be published with the same header
        // stamp: refresh is authoritative, not a bypass around an old receipt.
        if let Some(old)=e.pair.as_ref(){pair.header.changes_from(&old.header)?;pair.profile_transition(old)?;}
        if pair.spec.owner_header.as_ref().is_none_or(|r|r.scope!=*scope){return Err(STALE)}
        pair.validate()?;reserve_read(&pair,e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt.facet_witness.is_some()||t.receipt.paged_facet_witness.is_some()))?;
        e.finite_pair_transition(&pair,0,0)?;
        let n=self.next()?;let p=Publication{identity:PublicationId{serial:n,kind:if prior.header.is_none(){PublicationKind::Install}else{PublicationKind::Refresh},scope:scope.clone(),prior,actual:pair.stamp()},phase:PublicationPhase::PendingAdoption};
        let e=self.root.as_mut().ok_or(STALE)?;Ok(Prepared{entry:e,serial:&mut self.serial,next_serial:n,pair,record:CommitRecord::Publication(p)})
    }
    pub fn adopt_at(&mut self,id:&PublicationId)->Result<(),Code>{
        let e=self.entry_mut(&id.scope)?;
        let p=e.publication.as_mut().filter(|p|p.identity==*id&&p.phase==PublicationPhase::PendingAdoption).ok_or(STALE)?;
        if e.pair.as_ref().map(Pair::stamp)!=Some(id.actual)||e.retired||e.source_uncertain{return Err(STALE)}
        p.phase=PublicationPhase::Adopted;e.native=None;Ok(())
    }
    pub fn retire_publication(&mut self,id:&PublicationId)->Result<(),Code>{
        let e=self.entry_mut(&id.scope)?;
        let p=e.publication.as_mut().filter(|p|p.identity==*id&&p.phase==PublicationPhase::PendingAdoption).ok_or(STALE)?;
        if e.pair.as_ref().map(Pair::stamp)!=Some(id.actual){return Err(STALE)}
        p.phase=PublicationPhase::Retired;e.scalar_focus_intent=None;e.retired=true;e.native=None;Ok(())
    }
    /// Internal actual Drawn observation, never caller JSON. Input authority
    /// additionally depends on the exact native hit route.
    pub fn drawn(&mut self,scope:&Scope,w:Drawn)->Result<(),Code>{
        let e=self.entry_mut(scope)?;
        if e.retired||e.source_uncertain||e.pair.as_ref().map(Pair::stamp)!=Some(w.pair)||w.frame==0||
            !w.lease.interactive||w.lease.attachment!=scope.attachment||w.lease.session!=e.session||w.lease.thread!=e.thread||w.lease.geometry_epoch==0||w.lease.focus_epoch==0||w.lease.scope_epoch!=e.native_scope_epoch{return Err(STALE)}
        if e.native==Some(w)&&!e.held(){return Ok(())}
        if e.last_drawn.is_some_and(|old|w.frame<=old.frame||w.lease.scope_epoch<old.lease.scope_epoch||w.lease.geometry_epoch<old.lease.geometry_epoch||w.lease.focus_epoch<old.lease.focus_epoch){return Err(STALE)}
        e.last_drawn=Some(w); // actual observed frame floor, not authority while held
        if e.held(){return Err(STALE)} // keep the original offered native proof until exact claim/retire
        e.native=Some(w);Ok(())
    }
    pub fn invalidate_native(&mut self,scope:&Scope)->Result<(),Code>{
        let e=self.entry_mut(scope)?;e.native=None;e.resize_capture=None;
        if let Some(t)=e.transaction.as_mut().filter(|t|matches!(t.phase(),Phase::Offered|Phase::Claimed)){t.retire_pre_effect();e.offer=None;e.programmatic_width=None;}
        Ok(())
    }
    pub(crate) fn width_refresh_opted(&self,scope:&Scope,header:&Header)->Result<bool,Code>{
        Ok(header.columns.iter().any(|c|c.resize.is_some())||self.entry(scope)?.pair.as_ref().is_some_and(|p|p.header.columns.iter().any(|c|c.resize.is_some())))
    }
    pub(crate) fn width_refresh_preflight(&self,scope:&Scope,pair:PairStamp,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<(),Code>{
        self.width_idle(scope,pair,idle_detail)?;if self.entry(scope)?.resize_capture.is_some(){return Err(BUSY)}Ok(())
    }
    fn width_idle(&self,scope:&Scope,pair:PairStamp,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<(),Code>{
        let e=self.entry(scope)?;
        if !scope.instance.path.is_empty()||e.held()||e.unacknowledged()!=0||e.retired||e.source_uncertain||e.facet.debt()||e.facet.has_page()||e.facet.mutation_held()||e.paged.active()||e.paged.debt()||e.paged.mutation_held(){return Err(BUSY)}
        if e.pair.as_ref().map(Pair::stamp)!=Some(pair)||!e.publication.as_ref().is_some_and(|p|p.phase==PublicationPhase::Adopted)||!self.paged_idle_detail_ok(scope,pair,idle_detail){return Err(STALE)}
        Ok(())
    }
    pub(crate) fn reserve_programmatic_width(&mut self,scope:&Scope,pair:PairStamp,a:Action,lease:NativeLease,thread:ThreadId,at:Instant,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<Receipt,Code>{
        self.width_idle(scope,pair,idle_detail)?;self.check_bound_native(scope,Some(lease),scope.document_generation)?;
        let e=self.entry(scope)?;
        if e.resize_capture.is_some(){return Err(BUSY)}
        if lease.thread!=thread||!matches!(&a,Action::SetColumnWidth{..}){return Err(STALE)}
        a.validate(&e.pair.as_ref().ok_or(STALE)?.header)?;
        let n=self.next()?;let r=Receipt{serial:n,scope:scope.clone(),expected:pair,action:a,facet_witness:None,paged_facet_witness:None,origin:Some(ReceiptOrigin::ProgrammaticWidth)};
        if !r.valid(){return Err(INVALID_SCHEMA)}
        let finite_tx=if e.finite_context(){
            let tx=r.clone();e.finite_offer_root(&r,&tx,None,None,None)?;Some(tx)
        }else{None};
        let e=self.entry_mut(scope)?;
        if let Some(t)=e.transaction.take(){debug_assert_eq!(t.phase(),Phase::Terminal);debug_assert!(e.current_ack)}
        e.scalar_focus_intent=None;e.current_ack=false;e.native=None;e.offer=None;e.programmatic_width=Some(ProgrammaticWidthPermit{lease,at});
        e.transaction=Some(RootTransaction::Header(Transaction{receipt:finite_tx.unwrap_or_else(||r.clone()),phase:Phase::Offered,effect:None,view:None,actual:None}));self.serial=n;Ok(r)
    }
    #[cfg(any(windows,test))]
    pub(crate) fn begin_resize_capture(&mut self,scope:&Scope,w:Drawn,column:&str,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<ResizeCapture,Code>{
        self.width_idle(scope,w.pair,idle_detail)?;let e=self.entry(scope)?;
        if e.resize_capture.is_some()||!e.ready()||e.native!=Some(w){return Err(BUSY)}
        if !e.pair.as_ref().and_then(|p|p.header.column(column)).is_some_and(|c|c.visible&&c.resize.is_some_and(ColumnResize::can_change)){return Err(UNSUPPORTED)}
        let id=self.next()?;let hold=ResizeCapture{scope:scope.clone(),pair:w.pair,lease:w.lease,column:column.into(),id};
        self.entry_mut(scope)?.resize_capture=Some(hold.clone());self.serial=id;Ok(hold)
    }
    #[cfg(any(windows,test))]
    pub(crate) fn cancel_resize_capture(&mut self,scope:&Scope,hold:&ResizeCapture)->Result<(),Code>{
        let e=self.entry_mut(scope)?;if e.resize_capture.as_ref()!=Some(hold){return Err(STALE)}e.resize_capture=None;Ok(())
    }
    #[cfg(any(windows,test))]
    pub(crate) fn offer_resize_capture(&mut self,scope:&Scope,w:Drawn,hold:&ResizeCapture,width:WidthDip,at:Instant,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<Receipt,Code>{
        self.width_idle(scope,w.pair,idle_detail)?;let e=self.entry(scope)?;
        if e.resize_capture.as_ref()!=Some(hold)||hold.scope!=*scope||hold.pair!=w.pair||hold.lease!=w.lease||e.native!=Some(w){return Err(STALE)}
        let a=Action::SetColumnWidth{column:hold.column.clone(),width_dip:width};
        self.entry_mut(scope)?.resize_capture=None;self.offer_with_all(scope,w,a,None,None,at,true,true)
    }
    pub fn offer(&mut self,scope:&Scope,w:Drawn,action:Action,at:Instant)->Result<Receipt,Code>{
        self.offer_checked(scope,w,action,None,at,false)
    }
    // Internal only: actual native marker route supplies exact touched
    // witnesses from adopted page; no tagged caller request can mint receipt.
    #[cfg(any(windows,test))]
    pub(crate) fn offer_facet(&mut self,scope:&Scope,w:Drawn,action:Action,witness:facet::FacetWitness,at:Instant)->Result<Receipt,Code>{
        self.offer_checked(scope,w,action,Some(witness),at,false)
    }
    #[cfg(any(windows,test))]
    pub(crate) fn offer_pointer(&mut self,scope:&Scope,w:Drawn,action:Action,at:Instant)->Result<Receipt,Code>{
        self.offer_checked(scope,w,action,None,at,true)
    }
    #[cfg(any(windows,test))]
    pub(crate) fn offer_facet_pointer(&mut self,scope:&Scope,w:Drawn,action:Action,witness:facet::FacetWitness,at:Instant)->Result<Receipt,Code>{
        self.offer_checked(scope,w,action,Some(witness),at,true)
    }
    fn offer_checked(&mut self,scope:&Scope,w:Drawn,action:Action,witness:Option<facet::FacetWitness>,at:Instant,pointer_release:bool)->Result<Receipt,Code>{
        self.offer_with_all(scope,w,action,witness,None,at,pointer_release,false)
    }
    pub(crate) fn offer_paged_action(&mut self,scope:&Scope,w:Drawn,session:u64,revision:u64,intent:paged::WitnessIntent,at:Instant,pointer_release:bool,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<Receipt,Code>{
        let (view,outside)=self.paged_view_current(scope,w,idle_detail)?;
        let prepared=self.entry_mut(scope)?.paged.prepare_action(&view,session,revision,intent,outside)?;
        self.offer_with_all(scope,w,prepared.action.clone(),None,Some(prepared),at,pointer_release,false)
    }
    fn offer_with_all(&mut self,scope:&Scope,w:Drawn,action:Action,witness:Option<facet::FacetWitness>,paged_proof:Option<paged::PreparedPagedAction>,at:Instant,pointer_release:bool,width_capture:bool)->Result<Receipt,Code>{
        let e=self.entry(scope)?;
        if e.resize_capture.is_some()||matches!(&action,Action::SetColumnWidth{..})!=width_capture{return Err(BUSY)}
        if e.unacknowledged()>=MAX_UNACK_TERMINALS||e.facet.mutation_held()||e.paged.mutation_held(){return Err(BUSY)}
        if !e.ready()||e.native!=Some(w){return Err(STALE)}
        // Only the internally prepared exact paged actor proof may mint
        // a paged Apply/Clear. Ordinary root and flat witness paths cannot
        // bypass it, including opaque or zero-current-read-debt history.
        if let Action::ApplyFilter{column,..}|Action::ClearFilter{column}= &action{
            let paged_column=e.pair.as_ref().and_then(|p|p.header.column(column)).and_then(|c|c.inline_filter.as_ref()).is_some_and(|p|p.paged_values.is_some());
            if paged_column!=paged_proof.is_some(){return Err(UNSUPPORTED)}
        }else if paged_proof.is_some(){return Err(UNSUPPORTED)}
        if witness.is_some()&&paged_proof.is_some(){return Err(INVALID_SCHEMA)}
        if witness.is_none()&&paged_proof.is_none()&&matches!(&action,Action::ApplyFilter{criterion,..} if criterion.operator==FilterOperator::FacetSet){return Err(UNSUPPORTED)}
        // A direct Clear of this same facet is not an unrelated root action.
        // Await exact read/terminal acknowledgement and a fresh real gesture.
        if witness.is_none()&&paged_proof.is_none()&&matches!(&action,Action::ClearFilter{column} if e.facet.blocks_column(column)||e.paged.blocks_column(column)){return Err(BUSY)}
        // Existing integrated chooser pointer actions and opt-in calendar/
        // facet source filters may earn the one-shot continuation. Scalar
        // text and ordinary/root nonpointer APIs never arm it.
        if pointer_release{
            if let Action::ApplyFilter{column,..}|Action::ClearFilter{column}= &action{
                let f=e.pair.as_ref().ok_or(STALE)?.header.column(column).and_then(|c|c.inline_filter.as_ref()).ok_or(UNSUPPORTED)?;
                if f.date_picker.is_none()&&f.distinct_values.is_none()&&paged_proof.is_none(){return Err(UNSUPPORTED)}
            }
        }
        action.validate(&e.pair.as_ref().ok_or(STALE)?.header)?;
        let n=self.next()?;let r=Receipt{serial:n,scope:scope.clone(),expected:w.pair,action,facet_witness:witness,paged_facet_witness:paged_proof.as_ref().map(|p|p.witness.clone()),origin:None};
        if !r.valid_for_book(&e.scope,pointer_release){return Err(INVALID_SCHEMA)}
        let flat_hold=r.facet_witness.clone();
        let mut finite_view=None;
        let finite_tx=if e.finite_context(){
            let tx=r.clone();
            if flat_hold.is_some(){let p=e.pair.as_ref().ok_or(STALE)?;finite_view=Some(HeaderRender::new(e.scope.clone(),p.stamp(),p.header.clone()));}
            e.finite_offer_root(&r,&tx,paged_proof.as_ref(),flat_hold.as_ref(),finite_view.as_ref())?;Some(tx)
        }else{None};
        let e=self.root.as_mut().ok_or(STALE)?;
        if let Some(witness)=flat_hold{
            if e.unacknowledged()!=0{return Err(BUSY)}
            let p=e.pair.as_ref().ok_or(STALE)?;
            let view=finite_view.unwrap_or_else(||HeaderRender::new(e.scope.clone(),p.stamp(),p.header.clone()));
            e.facet.reserve_receipt(&view,&r)?;
            e.facet.hold_action(&view,&r.action,witness)?;
        }else if let Some(proof)=paged_proof{
            if e.unacknowledged()!=0{return Err(BUSY)}
            e.paged.hold_action(&r,proof,finite_tx.as_ref())?;
            e.facet.invalidate();
        }else{e.facet.invalidate()}
        // Only unrelated root action retires old local read. A held exact
        // paged root receipt pins proof through source commit/terminal ACK.
        if r.paged_facet_witness.is_none(){e.paged.invalidate()}
        // A later Offer cannot erase any unacknowledged terminal, whether
        // claimed or canceled before Claim. Bounded backpressure, not eviction.
        if let Some(t)=e.transaction.take(){
            debug_assert_eq!(t.phase(),Phase::Terminal);
            match t{RootTransaction::Header(t)=>{if !e.current_ack{e.archived.push_back(t);}},RootTransaction::Body(_)=>debug_assert!(e.current_ack)}
        }
        e.scalar_focus_intent=None;e.current_ack=false;
        e.transaction=Some(RootTransaction::Header(Transaction{receipt:finite_tx.unwrap_or_else(||r.clone()),phase:Phase::Offered,effect:None,view:None,actual:None}));e.offer=Some(NativeOffer{drawn:w,at,release_available:pointer_release});self.serial=n;Ok(r)
    }
    // One root source writer. An enabled C1 catalogue may coexist only
    // under the borrowed exact idle registry, not a live child or owed ACK.
    // A paged session excludes detail mutation until normal close/ACK.
    pub(crate) fn paged_holds_detail(&self)->bool{
        self.root.as_ref().is_some_and(|e|e.paged.active()||e.paged.debt()||e.paged.mutation_held()||e.resize_capture.is_some()||e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|matches!(&t.receipt.action,Action::SetColumnWidth{..})&&(t.phase!=Phase::Terminal||!e.current_ack)))
    }
    #[cfg(all(windows,target_pointer_width="64"))]pub(crate) fn paged_parent_pair(&self,scope:&Scope)->Result<PairStamp,Code>{
        Ok(self.entry(scope)?.pair.as_ref().ok_or(STALE)?.stamp())
    }
    fn paged_idle_detail_ok(&self,scope:&Scope,pair:PairStamp,permit:Option<detail::IdleBodyPermit<'_>>)->bool{
        match(self.detail_registry,permit){(None,None)=>true,(Some(id),Some(p))=>p.matches(self,scope,pair,id),_=>false}
    }
    fn paged_view_current(&self,scope:&Scope,w:Drawn,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<(HeaderRender,usize),Code>{
        let e=self.entry(scope)?;
        if e.resize_capture.is_some()||!self.paged_idle_detail_ok(scope,w.pair,idle_detail)||e.unacknowledged()!=0||e.facet.debt()||e.facet.mutation_held()||e.paged.mutation_held()||!e.ready()||e.native!=Some(w){return Err(BUSY)}
        let p=e.pair.as_ref().ok_or(STALE)?;let view=HeaderRender::new(scope.clone(),p.stamp(),p.header.clone());
        if e.facet.display(&view).is_some(){return Err(BUSY)}
        let outside=e.finite_view_outside(&view)?;Ok((view,outside))
    }
    pub(crate) fn paged_open(&mut self,scope:&Scope,w:Drawn,column:&str,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<paged::TokenWire,Code>{
        let (view,outside)=self.paged_view_current(scope,w,idle_detail)?;
        self.entry_mut(scope)?.paged.open(&view,column,outside)
    }
    pub(crate) fn paged_query(&mut self,scope:&Scope,w:Drawn,session:u64,revision:u64,q:paged::PagedQuery,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<Option<paged::TokenWire>,Code>{
        let (view,outside)=self.paged_view_current(scope,w,idle_detail)?;
        self.entry_mut(scope)?.paged.query(&view,session,revision,q,outside)
    }
    pub(crate) fn paged_toggle(&mut self,scope:&Scope,w:Drawn,session:u64,g:paged::PagedGesture,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<(),Code>{
        let (view,outside)=self.paged_view_current(scope,w,idle_detail)?;
        self.entry_mut(scope)?.paged.toggle(&view,session,g,outside)
    }
    pub(crate) fn paged_close_local(&mut self,scope:&Scope,session:u64)->Result<(),Code>{self.entry_mut(scope)?.paged.close_local(session)}
    pub(crate) fn paged_mark_delivered(&mut self,scope:&Scope,t:&paged::TokenWire)->Result<(),Code>{self.entry_mut(scope)?.paged.mark_delivered(t)}
    pub(crate) fn paged_known_undelivered(&mut self,scope:&Scope,t:&paged::TokenWire)->Result<(),Code>{self.entry_mut(scope)?.paged.known_undelivered(t)}
    pub(crate) fn paged_visual(&self,scope:&Scope)->Result<paged::PagedVisual,Code>{self.entry(scope)?.paged.visual(scope)}
    pub(crate) fn paged_request(&mut self,r:paged::Request,idle_detail:Option<detail::IdleBodyPermit<'_>>)->Result<(Option<Vec<u8>>,bool),Code>{
        let scope=r.scope().clone();
        if r.requires_current(){
            let e=self.entry(&scope)?;let session=r.session().ok_or(STALE)?;
            if e.retired||e.held()||e.source_uncertain{return Err(BUSY)}
            let p=e.pair.as_ref().ok_or(STALE)?;
            if !self.paged_idle_detail_ok(&scope,p.stamp(),idle_detail){return Err(BUSY)}
            let view=HeaderRender::new(scope.clone(),p.stamp(),p.header.clone());
            let outside=e.finite_view_outside(&view)?;
            self.entry_mut(&scope)?.paged.current(&view,session,outside)?;
        }else if idle_detail.is_some(){return Err(INVALID_SCHEMA)}
        let e=self.entry_mut(&scope)?;let positive=r.positive_ack();let (response,changed)=e.paged.exchange(r)?;
        // Only a new positive exact current ACK wakes new Drawn. Old/lost and
        // negative ACK never erase unrelated current native proof.
        if positive&&changed{e.native=None}
        Ok((response,changed))
    }
    fn facet_view(&self,scope:&Scope,positive:bool)->Result<HeaderRender,Code>{
        let e=self.entry(scope)?;let p=e.pair.as_ref().ok_or(STALE)?;
        let view=HeaderRender::new(scope.clone(),p.stamp(),p.header.clone());
        if positive{e.finite_view_outside(&view)?;}Ok(view)
    }
    pub(crate) fn facet_state(&self,scope:&Scope)->Result<facet::FacetState,Code>{self.entry(scope)?.facet.state(&self.facet_view(scope,false)?)}
    pub(crate) fn facet_page(&self,id:&facet::FacetPublicationId)->Result<facet::FacetPageReply<'_>,Code>{self.entry(&id.token.scope)?.facet.page(id)}
    #[cfg(any(windows,test))]
    pub(crate) fn facet_display(&self,scope:&Scope)->Result<Option<(facet::FacetPublicationId,facet::FacetPage)>,Code>{
        Ok(self.entry(scope)?.facet.display(&self.facet_view(scope,false)?))
    }
    #[cfg(any(windows,test))]
    pub(crate) fn facet_offer(&mut self,scope:&Scope,w:Drawn,column:&str)->Result<facet::FacetToken,Code>{
        let e=self.entry(scope)?;if e.resize_capture.is_some()||e.paged.active()||e.paged.debt(){return Err(BUSY)}
        if !e.ready()||e.native!=Some(w)||e.unacknowledged()!=0{return Err(STALE)}
        let view=self.facet_view(scope,true)?;self.entry_mut(scope)?.facet.offer(&view,column)
    }
    fn facet_current(&self,scope:&Scope)->Result<HeaderRender,Code>{
        let e=self.entry(scope)?;if e.held()||e.retired||e.source_uncertain{return Err(BUSY)}self.facet_view(scope,true)
    }
    pub(crate) fn facet_begin(&mut self,t:&facet::FacetToken)->Result<(),Code>{let v=self.facet_current(&t.scope)?;self.entry_mut(&t.scope)?.facet.begin(t,&v)}
    pub(crate) fn facet_resolve(&mut self,t:&facet::FacetToken,p:facet::FacetPage)->Result<(),Code>{let v=self.facet_current(&t.scope)?;self.entry_mut(&t.scope)?.facet.resolve(t,p,&v).map(|_|())}
    pub(crate) fn facet_adopt(&mut self,id:&facet::FacetPublicationId)->Result<(),Code>{let v=self.facet_current(&id.token.scope)?;self.entry_mut(&id.token.scope)?.facet.adopt(id,&v)}
    pub(crate) fn facet_cancel(&mut self,t:&facet::FacetToken)->Result<(),Code>{self.entry_mut(&t.scope)?.facet.cancel(t)}
    #[cfg(any(windows,test))]
    pub(crate) fn facet_cancel_local(&mut self,t:&facet::FacetToken)->Result<(),Code>{self.entry_mut(&t.scope)?.facet.cancel_local(t)}
    pub(crate) fn facet_reject(&mut self,t:&facet::FacetToken)->Result<(),Code>{self.entry_mut(&t.scope)?.facet.reject(t)}
    #[cfg(any(windows,test))]
    pub(crate) fn facet_undelivered(&mut self,t:&facet::FacetToken)->Result<(),Code>{self.entry_mut(&t.scope)?.facet.reject_undelivered(t)}
    pub(crate) fn facet_ack(&mut self,t:&facet::FacetTerminalIdentity)->Result<bool,Code>{
        let e=self.entry_mut(&t.token.scope)?;let before=e.facet.debt();e.facet.ack(t)?;
        let fresh=before&&!e.facet.debt();
        // Only a newly acknowledged, still-adopted positive facet page
        // needs fresh Drawn. Cancel/reject/discard ACK of an old read must
        // not invalidate an unrelated exact root Offered/Claimed witness.
        if fresh&&e.facet.has_page()&&!e.held(){e.native=None}
        Ok(fresh)
    }
    fn exact_mut<'a>(e:&'a mut Entry,r:&Receipt)->Result<&'a mut Transaction,Code>{e.transaction.as_mut().and_then(RootTransaction::header_mut).filter(|t|t.receipt==*r).ok_or(STALE)}
    fn admit(&self,r:&Receipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        let e=self.entry(&r.scope)?;let t=self.transaction(r).ok_or(STALE)?;
        if r.origin==Some(ReceiptOrigin::ProgrammaticWidth){
            let p=e.programmatic_width.as_ref().ok_or(STALE)?;
            if !matches!(t.phase,Phase::Offered|Phase::Claimed)||e.retired||e.source_uncertain||p.lease.thread!=thread||e.pair.as_ref().map(Pair::stamp)!=Some(r.expected)||
                (t.phase==Phase::Offered&&now.checked_duration_since(p.at).is_none_or(|d|d>OFFER_AGE)){return Err(STALE)}
            return r.action.validate(&e.pair.as_ref().ok_or(STALE)?.header)
        }
        let o=e.offer.as_ref().ok_or(STALE)?;
        if !matches!(t.phase,Phase::Offered|Phase::Claimed)||e.retired||e.source_uncertain||e.native!=Some(o.drawn)||
            o.drawn.lease.thread!=thread||e.pair.as_ref().map(Pair::stamp)!=Some(r.expected)||
            (t.phase==Phase::Offered&&now.checked_duration_since(o.at).is_none_or(|d|d>OFFER_AGE)){return Err(STALE)}
        r.action.validate(&e.pair.as_ref().ok_or(STALE)?.header)
    }
    /// A later actual meaningful native edge can retire only an earlier
    /// unspent exact header offer/claim. Preserve current Drawn; matching
    /// Down/Up of the new gesture still must prove its own exact hit.
    pub fn retire_native_pending(&mut self,session:u64,attachment:u64,thread:ThreadId)->bool{
        self.retire_native_pending_with_release(session,attachment,thread,None,None).0
    }
    /// The real dispatcher spends an actually delivered pointer permit only
    /// on its immediately following redundant capture-release edge. Independently
    /// match exact current receipt, actual native Drawn, bound lease, age
    /// and one-shot availability here. Mismatch retires normally.
    pub(crate) fn retire_native_pending_with_release(&mut self,session:u64,attachment:u64,thread:ThreadId,permit:Option<&HeaderReleasePermit>,current:Option<NativeLease>)->(bool,bool){
        let Some(e)=self.root.as_mut().filter(|e|e.session==session&&e.scope.attachment==attachment&&e.thread==thread)else{return (false,false)};
        let Some(tx)=e.transaction.as_mut().filter(|t|matches!(t.phase(),Phase::Offered|Phase::Claimed))else{return (false,false)};
        let (kind,scope,serial,expected)=match &*tx{
            RootTransaction::Header(t)=>(ReleaseKind::Header,&t.receipt.scope,t.receipt.serial,t.receipt.expected),
            RootTransaction::Body(t)=>(ReleaseKind::Body,&t.receipt.scope,t.receipt.serial,t.receipt.expected),
        };
        if let (Some(p),Some(lease),Some(o))=(permit,current,e.offer.as_mut()){
            // Exact local pointer continuation is bound to the same root
            // receipt discriminator as well as the old serial/scope/Drawn.
            // Header permit can never spend body authority (or vice versa).
            if o.release_available&&!e.retired&&!e.source_uncertain&&lease.interactive&&
                p.kind==kind&&p.scope==e.scope&& &p.scope==scope&&p.serial==serial&&p.expected==expected&&
                e.pair.as_ref().map(Pair::stamp)==Some(p.expected)&&e.native==Some(p.drawn)&&p.drawn.pair==p.expected&&
                p.drawn==o.drawn&&o.drawn.lease==lease&&
                Instant::now().checked_duration_since(o.at).is_some_and(|d|d<=OFFER_AGE){
                o.release_available=false;return (false,true)
            }
        }
        tx.retire_pre_effect();e.offer=None;e.programmatic_width=None;(true,false)
    }
    pub fn expire_offer(&mut self,scope:&Scope,now:Instant)->Result<bool,Code>{
        let e=self.entry_mut(scope)?;
        if e.transaction.as_ref().is_some_and(|t|t.phase()==Phase::Offered)&&(e.offer.as_ref().is_some_and(|o|now.checked_duration_since(o.at).is_some_and(|d|d>OFFER_AGE))||e.programmatic_width.as_ref().is_some_and(|o|now.checked_duration_since(o.at).is_some_and(|d|d>OFFER_AGE))){
            if let Some(t)=e.transaction.as_mut(){t.retire_pre_effect();}e.offer=None;e.programmatic_width=None;return Ok(true)
        }Ok(false)
    }
    pub fn claim(&mut self,r:&Receipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        self.admit(r,thread,now)?;let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase!=Phase::Offered{return Err(STALE)}t.phase=Phase::Claimed;e.acknowledged=None;e.body_acknowledged=None;Ok(())
    }
    pub fn begin(&mut self,r:&Receipt,thread:ThreadId,now:Instant,native_callback_active:bool)->Result<(),Code>{
        if native_callback_active{return Err(BUSY)}
        self.admit(r,thread,now)?;let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase!=Phase::Claimed{return Err(STALE)}t.phase=Phase::Executing;e.offer=None;e.programmatic_width=None;e.native=None;Ok(())
    }
    pub fn decline(&mut self,r:&Receipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if !matches!(t.phase,Phase::Offered|Phase::Claimed){return Err(STALE)}
        t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current);e.offer=None;e.programmatic_width=None;Ok(())
    }
    // Transport has positively not called the foreign callback (pre-delivery
    // encoding or callback availability error). No receipt was delivered to
    // an owner: only the exact Offered or already canceled no-effect terminal
    // may be declined and acknowledged, never a claimed/executing effect.
    pub fn reject_undelivered(&mut self,r:&Receipt)->Result<bool,Code>{
        // Status-only owner reservation has no foreign callback delivery
        // provenance. Unknown transport remains exact owner readback debt.
        if r.origin.is_some(){return Err(UNSUPPORTED)}
        let had_native=self.entry(&r.scope)?.native.is_some();
        match self.transaction(r).map(|t|t.phase){
            Some(Phase::Offered)=>self.decline(r)?,
            Some(Phase::Terminal)=>{},
            _=>return Err(STALE)
        }
        // No foreign receiver ever received this receipt. Do not call the
        // public Finish acknowledgement: it would overwrite the last
        // *delivered* receipt's explicit ACK tombstone without an actual
        // subsequent Claim, stranding a receiver whose ACK reply was lost.
        let e=self.entry_mut(&r.scope)?;
        let was_full=e.unacknowledged()>=MAX_UNACK_TERMINALS;
        if let Some(i)=e.archived.iter().position(|t|t.receipt==*r){
            if !Self::definite_terminal(&e.archived[i],Effect::Rejected,ViewResult::Current){return Err(STALE)}
            let _=e.archived.remove(i);
            if was_full{e.native=None}
        }else if let Some(t)=e.transaction.as_ref().and_then(RootTransaction::header).filter(|t|t.receipt==*r){
            if !Self::definite_terminal(t,Effect::Rejected,ViewResult::Current){return Err(STALE)}
            if was_full&&!e.current_ack{e.native=None}
            if let Some(w)=&r.facet_witness{e.facet.release_action(w)?;}if r.paged_facet_witness.is_some(){e.paged.release_action(r)?;}
            e.current_ack=true;
        }else{return Err(STALE)}
        Ok(had_native&&e.native.is_none())
    }
    pub fn mark_effect(&mut self,r:&Receipt,effect:Effect)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase!=Phase::Executing{return Err(STALE)}
        if let Some(old)=t.effect{if old!=effect{return Err(STALE)}}else{t.effect=Some(effect)}Ok(())
    }
    pub fn prepare_pair(&mut self,r:&Receipt,pair:Pair)->Result<Prepared<'_>,Code>{
        let e=self.entry(&r.scope)?;let t=self.transaction(r).ok_or(STALE)?;let old=e.pair.as_ref().ok_or(STALE)?;
        if t.phase!=Phase::Executing||e.source_uncertain||e.retired||old.stamp()!=r.expected||!pair.body.successor(old.body){return Err(STALE)}
        if pair.spec.owner_header.as_ref().is_none_or(|x|x.scope!=r.scope){return Err(STALE)}
        pair.validate()?;pair.profile_transition(old)?;
        // Finite U may legitimately grow/shrink under a fresh Choices and
        // catalogue identity. But introducing/removing/swapping a finite
        // grouping while one action is held is an unreserved owner change.
        // Outside finite context the old action successor semantics stand.
        if (e.finite_context()||pair.has_finite())&&!paged::finite_successor_profiles_match(&old.header,&pair.header){return Err(STALE)}
        match t.effect{
            Some(Effect::Committed)=>{
                let changes=pair.header.changes_from(&old.header)?;
                if !r.action.matches_committed(&old.header,&pair.header,changes){return Err(STALE)}
                if let Action::SetColumnWidth{column,width_dip}=&r.action{if !pair.same_width_body(old,column,*width_dip)?{return Err(STALE)}}
            },
            Some(Effect::Rejected) if pair.same_content(old)?=>{},
            Some(Effect::Unchanged) if r.action.unchanged_matches(&old.header)&&pair.same_content(old)?=>{},
            _=>return Err(STALE)
        }
        reserve_read(&pair,e.transaction.as_ref().and_then(RootTransaction::header).is_some_and(|t|t.receipt.facet_witness.is_some()||t.receipt.paged_facet_witness.is_some()))?;
        let mut t=t.clone();t.phase=Phase::Published;t.actual=Some(pair.stamp());
        if e.finite_context()||pair.has_finite(){
            e.finite_pair_transition(&pair,paged::receipt_ack_input_bound(r)?,
                std::mem::size_of::<RootTransaction>().saturating_add(paged::receipt_heap(&t.receipt)))?;
        }
        let n=self.serial;let e=self.root.as_mut().ok_or(STALE)?;
        Ok(Prepared{entry:e,serial:&mut self.serial,next_serial:n,pair,record:CommitRecord::Transaction(t)})
    }
    pub fn adopted(&mut self,r:&Receipt,actual:PairStamp)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;
        if e.pair.as_ref().map(Pair::stamp)!=Some(actual){return Err(STALE)}
        let t=Self::exact_mut(e,r)?;if t.phase!=Phase::Published||t.actual!=Some(actual){return Err(STALE)}t.phase=Phase::Adopted;Ok(())
    }
    fn definite_terminal(t:&Transaction,effect:Effect,view:ViewResult)->bool{
        t.phase==Phase::Terminal&&t.effect==Some(effect)&&t.view==Some(view)&&effect!=Effect::Indeterminate&&
            (matches!(view,ViewResult::Published|ViewResult::Retired)||view==ViewResult::Current&&effect==Effect::Rejected)
    }
    pub fn finish(&mut self,r:&Receipt,effect:Effect,view:ViewResult)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;
        let was_full=e.unacknowledged()>=MAX_UNACK_TERMINALS;
        // Exact terminal acknowledgement is only cleanup. It never repeats
        // Apply, pair publication, or fresh input, and is idempotent if its
        // status reply was lost. Keep the last positive acknowledgement
        // until a later explicit Claim (one exact local receiver serial).
        if let Some(t)=e.acknowledged.as_ref().filter(|t|t.receipt==*r){
            return if Self::definite_terminal(t,effect,view){Ok(())}else{Err(STALE)}
        }
        if let Some(i)=e.archived.iter().position(|t|t.receipt==*r){
            if !Self::definite_terminal(&e.archived[i],effect,view){return Err(STALE)}
            e.acknowledged=e.archived.remove(i);if was_full{e.native=None}return Ok(())
        }
        if let Some(t)=e.transaction.as_ref().and_then(RootTransaction::header).filter(|t|t.receipt==*r&&t.phase==Phase::Terminal){
            if !Self::definite_terminal(t,effect,view){return Err(STALE)}
            if was_full&&!e.current_ack{e.native=None}
            if let Some(w)=&r.facet_witness{e.facet.release_action(w)?;}if r.paged_facet_witness.is_some(){e.paged.release_action(r)?;e.native=None;}
            // A marked positive scalar ACK is the authority boundary. A
            // successor frame observed before that ACK cannot resume editing.
            if !e.current_ack&&effect==Effect::Committed&&view==ViewResult::Published&&
                e.scalar_focus_intent.as_ref().is_some_and(|i|i.receipt==*r){e.native=None;}
            e.current_ack=true;e.acknowledged=Some(t.clone());return Ok(())
        }
        let t=Self::exact_mut(e,r)?;
        if t.effect!=Some(effect){return Err(STALE)}
        match view{
            ViewResult::Published if t.phase==Phase::Adopted=>{t.phase=Phase::Terminal;t.view=Some(view);e.native=None;Ok(())}
            ViewResult::CleanupPending if matches!(t.phase,Phase::Executing|Phase::Published|Phase::Adopted|Phase::CleanupPending)=>{t.phase=Phase::CleanupPending;t.view=Some(view);e.native=None;Ok(())}
            _=>Err(STALE)
        }
    }
    pub fn retire_transaction(&mut self,r:&Receipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase==Phase::Terminal{return Err(STALE)}
        // Unknown executing effect never labelled Reject merely on cleanup.
        if t.effect.is_none(){t.effect=Some(if matches!(t.phase,Phase::Offered|Phase::Claimed){Effect::Rejected}else{Effect::Indeterminate})}
        let uncertain=t.effect==Some(Effect::Indeterminate);
        t.phase=Phase::Terminal;t.view=Some(ViewResult::Retired);
        if uncertain{e.source_uncertain=true}
        e.native=None;e.offer=None;e.programmatic_width=None;e.paged.invalidate();e.scalar_focus_intent=None;e.retired=true;Ok(())
    }
    pub fn retire_at(&mut self,scope:&Scope,expected:PairStamp)->Result<(),Code>{
        let e=self.entry_mut(scope)?;
        if e.held()||e.resize_capture.is_some()||e.facet.debt()||e.paged.debt()||e.pair.as_ref().map(Pair::stamp)!=Some(expected)||e.retired{return Err(STALE)}
        e.facet.invalidate();e.paged.invalidate();e.scalar_focus_intent=None;e.retired=true;e.native=None;Ok(())
    }
    /// Host lifecycle, after exact retirement; not an arbitrary uncertainty reset.
    pub fn detach_retired(&mut self,scope:&Scope)->Result<(),Code>{
        let e=self.entry(scope)?;if e.held()||e.facet.debt()||e.paged.debt()||!e.retired||e.source_uncertain||e.unacknowledged()!=0{return Err(BUSY)}self.root=None;Ok(())
    }
}


#[cfg(all(windows,target_pointer_width="64"))]
#[path="owner_header_detail_tree_model.rs"]
pub(crate) mod detail_tree_model;
