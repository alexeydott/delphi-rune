// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in chooser-only authority. No owner callbacks in this worker model.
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
#[cfg(test)]
pub(crate) use filter::{FilterPolicy,FilterValueKind};
#[path="owner_header_facet.rs"]
pub(crate) mod facet;
#[path="owner_header_detail.rs"]
pub(crate) mod detail;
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
#[derive(Clone,Debug,PartialEq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeaderColumn{pub key:String,pub caption:String,pub visible:bool,pub mandatory:bool,pub eligible:bool,pub visibility:bool,#[serde(rename="move")]pub movable:bool,pub sort:bool,pub filter_active:bool,pub filter_summary:String,pub width_dip:f32,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub inline_filter:Option<FilterProjection>}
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
    pub fn validate(&self)->Result<(),Code>{
        if !self.stamp.valid(){return Err(INVALID_SCHEMA)}
        if self.columns.len()>MAX_CATALOG||self.visible_order.len()>MAX_VISIBLE||self.sort.len()>MAX_CATALOG||self.presets.len()>MAX_PRESETS||self.source_total>4096{return Err(OUT_OF_RANGE)}
        if self.visible_order.is_empty()&&!self.allow_zero_visible||self.sort.len()>1&&!self.allow_multi_sort{return Err(INVALID_SCHEMA)}
        let mut text_total=0;text(&self.owner_summary,&mut text_total)?;
        let mut keys=HashSet::new();let mut visible=HashSet::new();
        for c in &self.columns{
            if !valid_key(&c.key)||!keys.insert(c.key.as_str())||c.mandatory&&!c.visible||c.movable||!c.width_dip.is_finite()||!(28.0..=4096.0).contains(&c.width_dip){return Err(INVALID_SCHEMA)}
            text(&c.caption,&mut text_total)?;text(&c.filter_summary,&mut text_total)?;
            match(self.inline_filter_profile,&c.inline_filter){
                (None,None)=>{},
                (Some(FilterProfile::B1),Some(p))=>p.validate(&c.key,c.filter_active,&c.filter_summary,&mut text_total)?,
                _=>return Err(INVALID_SCHEMA),
            }
            if c.visible{visible.insert(c.key.as_str());}
        }
        if self.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some())){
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
pub(crate) enum Action{SetColumnVisible{column:String,visible:bool},SetEligibleVisibility{visible:bool},ApplyPreset{preset:String},SetSort{sort:Vec<SortTerm>},
    ApplyFilter{column:String,criterion:FilterCriterion},ClearFilter{column:String}}
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
fn present_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{named(d).map(Some)}
fn present_sorts<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<SortTerm>>,D::Error>{sorts(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ActionWire{kind:String,#[serde(default,deserialize_with="present")]column:Option<String>,
    #[serde(default,deserialize_with="present")]visible:Option<bool>,#[serde(default,deserialize_with="present")]preset:Option<String>,
    #[serde(default,deserialize_with="present_sorts")]sort:Option<Vec<SortTerm>>,
    #[serde(default,deserialize_with="present_named")]criterion:Option<FilterCriterion>}
impl<'de> Deserialize<'de> for Action{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(w)=Object::<ActionWire>::deserialize(d)?;
        match(w.kind.as_str(),w.column,w.visible,w.preset,w.sort,w.criterion){
            ("set_column_visible",Some(column),Some(visible),None,None,None)=>Ok(Self::SetColumnVisible{column,visible}),
            ("set_eligible_visibility",None,Some(visible),None,None,None)=>Ok(Self::SetEligibleVisibility{visible}),
            ("apply_preset",None,None,Some(preset),None,None)=>Ok(Self::ApplyPreset{preset}),
            ("set_sort",None,None,None,Some(sort),None)=>Ok(Self::SetSort{sort}),
            ("apply_filter",Some(column),None,None,None,Some(criterion)) if valid_key(&column)&&criterion.column==column=>{
                criterion.validate_basic().map_err(|_|de::Error::custom("invalid typed filter criterion"))?;Ok(Self::ApplyFilter{column,criterion})
            },
            ("clear_filter",Some(column),None,None,None,None) if valid_key(&column)=>Ok(Self::ClearFilter{column}),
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
            a.visibility==b.visibility&&a.movable==b.movable&&a.sort==b.sort&&a.width_dip.to_bits()==b.width_dip.to_bits()&&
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
                (a,b)=>choices|=a.and_then(|f|f.distinct_values.as_ref()).is_some()||b.and_then(|f|f.distinct_values.as_ref()).is_some(),
            }
        }
        choices|=old.columns.iter().any(|b|self.column(&b.key).is_none()&&b.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some()));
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
pub(crate) struct HeaderRender{pub scope:Scope,pub pair:PairStamp,pub header:Header,pub chrome:GridChromePreview}
impl HeaderRender{
    pub fn new(scope:Scope,pair:PairStamp,header:Header)->Self{
        let chrome=GridChromePreview{instance:scope.instance.root.clone(),columns:header.columns.iter().map(|c|ChromeColumn{
            key:c.key.clone(),caption:c.caption.clone(),visible:c.visible,filter_text:c.filter_active.then(||c.filter_summary.clone())
        }).collect(),summary:header.owner_summary.clone()};
        Self{scope,pair,header,chrome}
    }
}
// Pair is populated only from the detached strict owner-cell worker candidate.
#[derive(Clone)]
pub(crate) struct Pair{pub header:Header,pub body:BodyStamp,pub spec:Arc<Spec>}
impl Pair{
    pub fn stamp(&self)->PairStamp{PairStamp{header:self.header.stamp,body:self.body}}
    fn validate(&self)->Result<(),Code>{
        self.header.validate()?;
        let s=&self.spec;let v=s.owner_cell.as_deref().ok_or(INVALID_SCHEMA)?;
        if !self.body.valid()||s.owner_version!=Some(self.body.version)||BodyStamp::from(v.stamp)!=self.body||
            v.capabilities!=Capabilities::default()||v.active.is_some()||v.busy||v.pending.is_some()||v.accepted_first.is_some()||!s.active.is_empty()||
            s.owner_cell_window.is_some()||!s.owner_header.as_ref().is_some_and(|r|r.pair==self.stamp()&&r.header==self.header)||s.columns.len()!=self.header.visible_order.len()||s.rows.len()>4096{return Err(INVALID_SCHEMA)}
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
        Ok(())
    }
    fn same_content(&self,old:&Self)->Result<bool,Code>{
        let a=&self.spec;let b=&old.spec;
        if self.header!=old.header||a.sort!=b.sort||a.descending!=b.descending||a.columns.len()!=b.columns.len()||a.rows.len()!=b.rows.len(){return Ok(false)}
        if !a.columns.iter().zip(&b.columns).all(|(x,y)|x.key==y.key&&x.label==y.label&&x.width.to_bits()==y.width.to_bits()&&x.editable==y.editable)||
            !a.rows.iter().zip(&b.rows).all(|(x,y)|x.key==y.key&&x.cells==y.cells){return Ok(false)}
        Ok(match (&a.owner_cell_presentation,&b.owner_cell_presentation){
            (None,None)=>true,(Some(x),Some(y))=>Arc::ptr_eq(x,y)||serde_json::to_vec(x.as_ref()).map_err(|_|INVALID_SCHEMA)?==serde_json::to_vec(y.as_ref()).map_err(|_|INVALID_SCHEMA)?,
            _=>false})
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Receipt{pub serial:u64,#[serde(deserialize_with="named")]pub scope:Scope,#[serde(deserialize_with="named")]pub expected:PairStamp,pub action:Action,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub facet_witness:Option<facet::FacetWitness>}
impl Receipt{
    // Tagged owner receipt admission remains strictly root-only.
    pub fn valid(&self)->bool{self.scope.valid()&&self.valid_fields()}
    // An already registered C1 child Book has a distinct, prevalidated
    // depth-one logical scope. Its neutral/internal lifecycle receipt is
    // not a tagged root receipt, a facet witness or a pointer continuation.
    fn valid_for_book(&self,registered:&Scope,pointer_release:bool)->bool{
        if &self.scope!=registered{return false}
        if self.scope.instance.path.is_empty(){return self.valid()}
        !pointer_release&&self.facet_witness.is_none()&&detail::child_scope_valid(&self.scope)&&self.valid_fields()
    }
    fn valid_fields(&self)->bool{
    if self.serial==0||!self.expected.valid()||self.expected.body.source_epoch!=self.scope.owner_incarnation{return false}
    if self.facet_witness.is_some()&&serde_json::to_vec(self).map_or(true,|b|b.len()>filter::MAX_FACET_JSON){return false}
    match(&self.action,&self.facet_witness){
        (Action::ApplyFilter{column,criterion},Some(w)) if criterion.operator==FilterOperator::FacetSet=>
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
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct HeaderReleasePermit{scope:Scope,expected:PairStamp,serial:u64,drawn:Drawn}
impl HeaderReleasePermit{
    #[cfg(any(windows,test))]
    pub(crate) fn delivered(r:&Receipt,w:Drawn)->Self{Self{scope:r.scope.clone(),expected:r.expected,serial:r.serial,drawn:w}}
    pub(crate) fn scope(&self)->&Scope{&self.scope}
    #[cfg(any(windows,test))]
    pub(crate) fn drawn(&self)->Drawn{self.drawn}
}
struct NativeOffer{drawn:Drawn,at:Instant,release_available:bool}
#[derive(Default)]
pub(crate) struct Book{serial:u64,root:Option<Entry>,
    // Opt-in C1 registry authority; default root has no detail lane.
    detail_registry:Option<u64>,
    detail_child_incarnation:u64,
}
struct Entry{
    scope:Scope,session:u64,thread:ThreadId,native_scope_epoch:u64,body:BodyStamp,pair:Option<Pair>,publication:Option<Publication>,transaction:Option<Transaction>,archived:VecDeque<Transaction>,current_ack:bool,acknowledged:Option<Transaction>,
    native:Option<Drawn>,last_drawn:Option<Drawn>,offer:Option<NativeOffer>,source_uncertain:bool,retired:bool,facet:facet::FacetBook,
}
impl Entry{
    fn held(&self)->bool{self.publication.as_ref().is_some_and(|p|p.phase==PublicationPhase::PendingAdoption)||
        self.transaction.as_ref().is_some_and(|t|t.phase!=Phase::Terminal)}
    fn unacknowledged(&self)->usize{self.archived.len()+if self.transaction.as_ref().is_some_and(|t|t.phase==Phase::Terminal)&&!self.current_ack{1}else{0}}
    fn ready(&self)->bool{!self.held()&&!self.source_uncertain&&!self.retired&&self.unacknowledged()<MAX_UNACK_TERMINALS&&self.pair.as_ref().is_some_and(|p|self.native.is_some_and(|d|d.pair==p.stamp()&&d.lease.interactive))}
}
#[derive(Serialize)]
struct BodyValue<'a>{snapshot:SnapshotView<'a>,capabilities:Capabilities}
#[derive(Serialize)]
struct SnapshotView<'a>{columns:&'a[BodyColumn],rows:&'a[Row],sort:Option<BodySort>,active:Option<()>,#[serde(skip_serializing_if="Option::is_none")]presentation:Option<&'a Presentation>}
fn body_value(p:&Pair)->BodyValue<'_>{BodyValue{snapshot:SnapshotView{columns:&p.spec.columns,rows:&p.spec.rows,
    sort:(!p.spec.sort.is_empty()).then(||BodySort{key:p.spec.sort.clone(),descending:p.spec.descending}),active:None,presentation:p.spec.owner_cell_presentation.as_deref()},capabilities:Capabilities::default()}}
#[derive(Serialize)]
pub(crate) struct Read<'a>{scope:&'a Scope,actual:Option<PairStamp>,body:BodyStamp,body_value:Option<BodyValue<'a>>,header:Option<&'a Header>,
    transaction:Option<&'a Transaction>,publication:Option<&'a Publication>,source_uncertain:bool,retired:bool,presented:bool,enabled:bool}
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
        let filter=Action::ApplyFilter{column:key.clone(),criterion:FilterCriterion{selection:None,column:key.clone(),
            operator:FilterOperator::GreaterEqual,values:vec![FilterScalar::Text{value:"\u{0001}".repeat(MAX_TEXT)}]}};
        let mut a=Count(0);let mut b=Count(0);
        serde_json::to_writer(&mut a,&sort).map_err(|_|OUT_OF_RANGE)?;
        serde_json::to_writer(&mut b,&filter).map_err(|_|OUT_OF_RANGE)?;
        if b.0>a.0{filter}else{sort}
    }else{sort};
    let tx=Transaction{receipt:Receipt{serial:n,scope:scope.clone(),expected:stamp,action,facet_witness:None},phase:Phase::CleanupPending,effect:Some(Effect::Indeterminate),view:Some(ViewResult::CleanupPending),actual:Some(stamp)};
    let publication=Publication{identity:PublicationId{serial:n,kind:PublicationKind::Refresh,scope:scope.clone(),prior:Prior{body:stamp.body,header:Some(stamp.header)},actual:stamp},phase:PublicationPhase::PendingAdoption};
    let read=Read{scope:&scope,actual:Some(stamp),body:stamp.body,body_value:Some(body_value(pair)),header:Some(&pair.header),transaction:Some(&tx),publication:Some(&publication),source_uncertain:false,retired:false,presented:false,enabled:false};
    let mut count=Count(0);
    serde_json::to_writer(&mut count,&read).map_err(|_|OUT_OF_RANGE)?;
    // Current or retained facet receipts can occupy the entire separately
    // bounded 4MiB. Reserve conservatively on top of the old worst receipt;
    // unchanged default profiles retain the original exact bound.
    if (retained_facet||pair.header.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some())))&&
        count.0.checked_add(filter::MAX_FACET_JSON).is_none_or(|n|n>crate::MAX_INPUT_BYTES){return Err(OUT_OF_RANGE)}
    Ok(())
}
enum CommitRecord{Publication(Publication),Transaction(Transaction)}
/// Borrow exact Book through no-fail actor commit; ordinary cell book/Spec are
/// prepared with same Arc/version before this and committed in the same turn.
pub(crate) struct Prepared<'a>{entry:&'a mut Entry,serial:&'a mut u64,next_serial:u64,pair:Pair,record:CommitRecord}
impl Prepared<'_>{
    pub(crate) fn detail_publication_identity(&self)->Option<PublicationId>{
        match &self.record{CommitRecord::Publication(p)=>Some(p.identity.clone()),CommitRecord::Transaction(_)=>None}
    }
    pub(crate) fn commit(self){
        let Self{entry,serial,next_serial,pair,record}=self;
        entry.facet.invalidate();entry.body=pair.body;entry.pair=Some(pair);entry.native=None;entry.offer=None;*serial=next_serial;
        match record{
            CommitRecord::Publication(p)=>entry.publication=Some(p),
            CommitRecord::Transaction(t)=>entry.transaction=Some(t)
        }
    }
}

impl Book{
    fn next(&self)->Result<u64,Code>{self.serial.checked_add(1).ok_or(OUT_OF_RANGE)}
    fn entry(&self,scope:&Scope)->Result<&Entry,Code>{self.root.as_ref().filter(|e|e.scope==*scope).ok_or(STALE)}
    fn entry_mut(&mut self,scope:&Scope)->Result<&mut Entry,Code>{self.root.as_mut().filter(|e|e.scope==*scope).ok_or(STALE)}
    pub fn manages(&self,name:&str)->bool{self.root.as_ref().is_some_and(|e|e.scope.instance.root==name)}
    pub fn held(&self)->bool{self.root.as_ref().is_some_and(Entry::held)}
    pub fn has_mode(&self)->bool{self.root.is_some()}
    pub fn terminal_capacity_exhausted(&self)->bool{self.root.as_ref().is_some_and(|e|e.unacknowledged()>=MAX_UNACK_TERMINALS)}
    pub fn scope(&self)->Option<Scope>{self.root.as_ref().map(|e|e.scope.clone())}
    pub fn can_close(&self)->bool{self.root.as_ref().is_none_or(|e|!e.held()&&e.unacknowledged()==0&&!e.facet.debt()&&(e.retired||e.pair.is_none()))}
    // Unlike final host destruction, a live surface unbind would strand even
    // a provisional owner registration (its exact SDK transport needs that
    // attachment). Abort or retire before unbinding.
    pub fn can_detach(&self)->bool{self.root.as_ref().is_none_or(|e|!e.held()&&e.unacknowledged()==0&&!e.facet.debt()&&e.retired)}
    pub fn reset_closed(&mut self){if self.can_close(){self.root=None}}
    pub fn invalidate_bound_native(&mut self){if let Some(s)=self.scope(){let _=self.invalidate_native(&s);if let Ok(e)=self.entry_mut(&s){e.facet.invalidate()}}}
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
        let e=self.entry(&r.scope)?;let o=e.offer.as_ref().ok_or(STALE)?;
        if o.drawn.lease!=current||!current.interactive||self.transaction(r).is_none(){return Err(STALE)}
        Ok(())
    }
    pub fn check_thread(&self,scope:&Scope,thread:ThreadId)->Result<(),Code>{if self.entry(scope)?.thread==thread{Ok(())}else{Err(STALE)}}
    #[cfg(any(windows,test))]pub(crate) fn detail_drawn_matches(&self,scope:&Scope,w:Drawn)->Result<(),Code>{
        let e=self.entry(scope)?;
        if !e.ready()||!w.lease.interactive||e.native!=Some(w)||e.unacknowledged()!=0||e.facet.debt()||e.facet.has_page(){return Err(STALE)}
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
        self.root=Some(Entry{scope,session:lease.session,thread:lease.thread,native_scope_epoch:lease.scope_epoch,body,pair:None,publication:None,transaction:None,archived:VecDeque::new(),current_ack:false,acknowledged:None,native:None,last_drawn:None,offer:None,source_uncertain:false,retired:false,facet:Default::default()});self.serial=n;
    }
    pub fn abort_attach(&mut self,scope:&Scope)->Result<(),Code>{let e=self.entry(scope)?;if e.pair.is_some()||e.transaction.is_some()||e.publication.is_some(){return Err(BUSY)}self.root=None;Ok(())}
    pub fn read(&self,instance:&Instance)->Result<Read<'_>,Code>{
        instance.validate()?;let e=self.root.as_ref().filter(|e|e.scope.instance==*instance).ok_or(UNKNOWN_CONTROL)?;
        Ok(Read{scope:&e.scope,actual:e.pair.as_ref().map(Pair::stamp),body:e.body,body_value:e.pair.as_ref().map(body_value),header:e.pair.as_ref().map(|p|&p.header),
            transaction:e.transaction.as_ref(),publication:e.publication.as_ref(),source_uncertain:e.source_uncertain,retired:e.retired,presented:e.native.is_some(),enabled:e.ready()})
    }
    pub fn transaction(&self,r:&Receipt)->Option<&Transaction>{
        let e=self.entry(&r.scope).ok()?;
        e.transaction.as_ref().filter(|t|t.receipt==*r).or_else(||e.archived.iter().find(|t|t.receipt==*r)).or_else(||e.acknowledged.as_ref().filter(|t|t.receipt==*r))
    }
    pub fn publication(&self,p:&PublicationId)->Option<&Publication>{self.entry(&p.scope).ok()?.publication.as_ref().filter(|x|x.identity==*p)}
    pub fn prepare_install(&mut self,scope:&Scope,expected:BodyStamp,pair:Pair)->Result<Prepared<'_>,Code>{self.prepare_publication(scope,Prior{body:expected,header:None},pair)}
    pub fn prepare_refresh(&mut self,scope:&Scope,expected:PairStamp,pair:Pair)->Result<Prepared<'_>,Code>{self.prepare_publication(scope,Prior{body:expected.body,header:Some(expected.header)},pair)}
    fn prepare_publication(&mut self,scope:&Scope,prior:Prior,pair:Pair)->Result<Prepared<'_>,Code>{
        let e=self.entry(scope)?;
        if e.held(){return Err(BUSY)}
        if e.retired||e.source_uncertain||e.body!=prior.body||e.pair.as_ref().map(|p|p.header.stamp)!=prior.header||!pair.body.successor(e.body){return Err(STALE)}
        if prior.header.is_some_and(|old|!pair.header.stamp.same_or_newer(old)){return Err(STALE)}
        // A changed owner projection cannot be published with the same header
        // stamp: refresh is authoritative, not a bypass around an old receipt.
        if let Some(old)=e.pair.as_ref(){pair.header.changes_from(&old.header)?;}
        if pair.spec.owner_header.as_ref().is_none_or(|r|r.scope!=*scope){return Err(STALE)}
        pair.validate()?;reserve_read(&pair,e.transaction.as_ref().is_some_and(|t|t.receipt.facet_witness.is_some()))?;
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
        p.phase=PublicationPhase::Retired;e.retired=true;e.native=None;Ok(())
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
        let e=self.entry_mut(scope)?;e.native=None;
        if let Some(t)=e.transaction.as_mut().filter(|t|matches!(t.phase,Phase::Offered|Phase::Claimed)){t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current);e.offer=None;}
        Ok(())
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
        let e=self.entry(scope)?;
        if e.unacknowledged()>=MAX_UNACK_TERMINALS||e.facet.mutation_held(){return Err(BUSY)}
        if !e.ready()||e.native!=Some(w){return Err(STALE)}
        if witness.is_none()&&matches!(&action,Action::ApplyFilter{criterion,..} if criterion.operator==FilterOperator::FacetSet){return Err(UNSUPPORTED)}
        // A direct Clear of this same facet is not an unrelated root action.
        // Await exact read/terminal acknowledgement and a fresh real gesture.
        if witness.is_none()&&matches!(&action,Action::ClearFilter{column} if e.facet.blocks_column(column)){return Err(BUSY)}
        // Existing integrated chooser pointer actions and opt-in calendar/
        // facet source filters may earn the one-shot continuation. Scalar
        // text and ordinary/root nonpointer APIs never arm it.
        if pointer_release{
            if let Action::ApplyFilter{column,..}|Action::ClearFilter{column}= &action{
                let f=e.pair.as_ref().ok_or(STALE)?.header.column(column).and_then(|c|c.inline_filter.as_ref()).ok_or(UNSUPPORTED)?;
                if f.date_picker.is_none()&&f.distinct_values.is_none(){return Err(UNSUPPORTED)}
            }
        }
        action.validate(&e.pair.as_ref().ok_or(STALE)?.header)?;
        let n=self.next()?;let r=Receipt{serial:n,scope:scope.clone(),expected:w.pair,action,facet_witness:witness};
        if !r.valid_for_book(&e.scope,pointer_release){return Err(INVALID_SCHEMA)}
        let e=self.root.as_mut().ok_or(STALE)?;
        if let Some(witness)=r.facet_witness.clone(){
            if e.unacknowledged()!=0{return Err(BUSY)}
            let p=e.pair.as_ref().ok_or(STALE)?;
            let view=HeaderRender::new(e.scope.clone(),p.stamp(),p.header.clone());
            e.facet.reserve_receipt(&view,&r)?;
            e.facet.hold_action(&view,&r.action,witness)?;
        }else{e.facet.invalidate()}
        // A later Offer cannot erase any unacknowledged terminal, whether
        // claimed or canceled before Claim. Bounded backpressure, not eviction.
        if let Some(t)=e.transaction.take(){
            debug_assert_eq!(t.phase,Phase::Terminal);
            if !e.current_ack{e.archived.push_back(t);}
        }
        e.current_ack=false;
        e.transaction=Some(Transaction{receipt:r.clone(),phase:Phase::Offered,effect:None,view:None,actual:None});e.offer=Some(NativeOffer{drawn:w,at,release_available:pointer_release});self.serial=n;Ok(r)
    }
    fn facet_view(&self,scope:&Scope)->Result<HeaderRender,Code>{
        let e=self.entry(scope)?;let p=e.pair.as_ref().ok_or(STALE)?;
        Ok(HeaderRender::new(scope.clone(),p.stamp(),p.header.clone()))
    }
    pub(crate) fn facet_state(&self,scope:&Scope)->Result<facet::FacetState,Code>{self.entry(scope)?.facet.state(&self.facet_view(scope)?)}
    pub(crate) fn facet_page(&self,id:&facet::FacetPublicationId)->Result<facet::FacetPageReply<'_>,Code>{self.entry(&id.token.scope)?.facet.page(id)}
    #[cfg(any(windows,test))]
    pub(crate) fn facet_display(&self,scope:&Scope)->Result<Option<(facet::FacetPublicationId,facet::FacetPage)>,Code>{
        Ok(self.entry(scope)?.facet.display(&self.facet_view(scope)?))
    }
    #[cfg(any(windows,test))]
    pub(crate) fn facet_offer(&mut self,scope:&Scope,w:Drawn,column:&str)->Result<facet::FacetToken,Code>{
        let e=self.entry(scope)?;
        if !e.ready()||e.native!=Some(w)||e.unacknowledged()!=0{return Err(STALE)}
        let view=self.facet_view(scope)?;self.entry_mut(scope)?.facet.offer(&view,column)
    }
    fn facet_current(&self,scope:&Scope)->Result<HeaderRender,Code>{
        let e=self.entry(scope)?;if e.held()||e.retired||e.source_uncertain{return Err(BUSY)}self.facet_view(scope)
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
    fn exact_mut<'a>(e:&'a mut Entry,r:&Receipt)->Result<&'a mut Transaction,Code>{e.transaction.as_mut().filter(|t|t.receipt==*r).ok_or(STALE)}
    fn admit(&self,r:&Receipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        let e=self.entry(&r.scope)?;let t=self.transaction(r).ok_or(STALE)?;let o=e.offer.as_ref().ok_or(STALE)?;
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
        let Some(t)=e.transaction.as_mut().filter(|t|matches!(t.phase,Phase::Offered|Phase::Claimed))else{return (false,false)};
        if let (Some(p),Some(lease),Some(o))=(permit,current,e.offer.as_mut()){
            if o.release_available&&!e.retired&&!e.source_uncertain&&lease.interactive&&
                p.scope==e.scope&&p.scope==t.receipt.scope&&p.serial==t.receipt.serial&&p.expected==t.receipt.expected&&
                e.pair.as_ref().map(Pair::stamp)==Some(p.expected)&&e.native==Some(p.drawn)&&p.drawn.pair==p.expected&&
                p.drawn==o.drawn&&o.drawn.lease==lease&&
                Instant::now().checked_duration_since(o.at).is_some_and(|d|d<=OFFER_AGE){
                o.release_available=false;return (false,true)
            }
        }
        t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current);e.offer=None;(true,false)
    }
    pub fn expire_offer(&mut self,scope:&Scope,now:Instant)->Result<bool,Code>{
        let e=self.entry_mut(scope)?;
        if e.transaction.as_ref().is_some_and(|t|t.phase==Phase::Offered)&&e.offer.as_ref().is_some_and(|o|now.checked_duration_since(o.at).is_some_and(|d|d>OFFER_AGE)){
            if let Some(t)=e.transaction.as_mut(){t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current);}e.offer=None;return Ok(true)
        }Ok(false)
    }
    pub fn claim(&mut self,r:&Receipt,thread:ThreadId,now:Instant)->Result<(),Code>{
        self.admit(r,thread,now)?;let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase!=Phase::Offered{return Err(STALE)}t.phase=Phase::Claimed;e.acknowledged=None;Ok(())
    }
    pub fn begin(&mut self,r:&Receipt,thread:ThreadId,now:Instant,native_callback_active:bool)->Result<(),Code>{
        if native_callback_active{return Err(BUSY)}
        self.admit(r,thread,now)?;let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if t.phase!=Phase::Claimed{return Err(STALE)}t.phase=Phase::Executing;e.offer=None;e.native=None;Ok(())
    }
    pub fn decline(&mut self,r:&Receipt)->Result<(),Code>{
        let e=self.entry_mut(&r.scope)?;let t=Self::exact_mut(e,r)?;
        if !matches!(t.phase,Phase::Offered|Phase::Claimed){return Err(STALE)}
        t.phase=Phase::Terminal;t.effect=Some(Effect::Rejected);t.view=Some(ViewResult::Current);e.offer=None;Ok(())
    }
    // Transport has positively not called the foreign callback (pre-delivery
    // encoding or callback availability error). No receipt was delivered to
    // an owner: only the exact Offered or already canceled no-effect terminal
    // may be declined and acknowledged, never a claimed/executing effect.
    pub fn reject_undelivered(&mut self,r:&Receipt)->Result<bool,Code>{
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
        }else if let Some(t)=e.transaction.as_ref().filter(|t|t.receipt==*r){
            if !Self::definite_terminal(t,Effect::Rejected,ViewResult::Current){return Err(STALE)}
            if was_full&&!e.current_ack{e.native=None}
            if let Some(w)=&r.facet_witness{e.facet.release_action(w)?;}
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
        pair.validate()?;
        match t.effect{
            Some(Effect::Committed)=>{
                let changes=pair.header.changes_from(&old.header)?;
                if !r.action.matches_committed(&old.header,&pair.header,changes){return Err(STALE)}
            },
            Some(Effect::Rejected) if pair.same_content(old)?=>{},
            Some(Effect::Unchanged) if r.action.unchanged_matches(&old.header)&&pair.same_content(old)?=>{},
            _=>return Err(STALE)
        }
        reserve_read(&pair,e.transaction.as_ref().is_some_and(|t|t.receipt.facet_witness.is_some()))?;
        let mut t=t.clone();t.phase=Phase::Published;t.actual=Some(pair.stamp());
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
        if let Some(t)=e.transaction.as_ref().filter(|t|t.receipt==*r&&t.phase==Phase::Terminal){
            if !Self::definite_terminal(t,effect,view){return Err(STALE)}
            if was_full&&!e.current_ack{e.native=None}
            if let Some(w)=&r.facet_witness{e.facet.release_action(w)?;}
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
        e.native=None;e.offer=None;e.retired=true;Ok(())
    }
    pub fn retire_at(&mut self,scope:&Scope,expected:PairStamp)->Result<(),Code>{
        let e=self.entry_mut(scope)?;
        if e.held()||e.facet.debt()||e.pair.as_ref().map(Pair::stamp)!=Some(expected)||e.retired{return Err(STALE)}
        e.facet.invalidate();e.retired=true;e.native=None;Ok(())
    }
    /// Host lifecycle, after exact retirement; not an arbitrary uncertainty reset.
    pub fn detach_retired(&mut self,scope:&Scope)->Result<(),Code>{
        let e=self.entry(scope)?;if e.held()||e.facet.debt()||!e.retired||e.source_uncertain||e.unacknowledged()!=0{return Err(BUSY)}self.root=None;Ok(())
    }
}
