// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Per-column opt-in B1 owner filter wire foundation only. No editor, SQL,
//! filter evaluation, timer, native input or second source writer.
use super::{bounded,named,text,MAX_TEXT};
use super::facet_paged_model::wire::{ProfileWire as PagedProfile,PredicateWire as PagedSelection};
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,owner_cell::valid_key,owner_cell_wire::Object};
use serde::{Deserialize,Deserializer,Serialize,Serializer,de};

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) enum FilterProfile{#[serde(rename="b1")]B1}
#[derive(Clone,Copy,Debug,PartialEq,Eq,PartialOrd,Ord,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FilterOperator{Equal,NotEqual,Less,LessEqual,Greater,GreaterEqual,Starts,Contains,Like,Blanks,NonBlanks,OwnerRaw,FacetSet}
#[derive(Clone,Copy,Debug,PartialEq,Eq,PartialOrd,Ord,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FilterValueKind{Null,Text,Boolean,Signed,Unsigned,Decimal,Date}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FilterEditor{Text,OwnerRaw,Signed,Unsigned,Decimal,Date,Boolean,Facet}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FilterEntry{Explicit,OwnerDelayed,Immediate}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FilterEmpty{Literal,Clear,Reject}
impl FilterEditor{
    fn value_kind(self)->FilterValueKind{
        match self{Self::Text|Self::OwnerRaw=>FilterValueKind::Text,Self::Boolean=>FilterValueKind::Boolean,
            Self::Signed=>FilterValueKind::Signed,Self::Unsigned=>FilterValueKind::Unsigned,
            Self::Decimal=>FilterValueKind::Decimal,Self::Date=>FilterValueKind::Date,Self::Facet=>unreachable!("facet policy has typed catalogue kinds")}
    }
    fn permits(self,op:FilterOperator)->bool{
        use FilterOperator::*;
        match self{
            Self::OwnerRaw=>op==OwnerRaw,
            Self::Text=>!matches!(op,OwnerRaw|FacetSet),
            Self::Facet=>op==FacetSet,
            Self::Boolean=>matches!(op,Equal|NotEqual|Blanks|NonBlanks),
            _=>matches!(op,Equal|NotEqual|Less|LessEqual|Greater|GreaterEqual|Blanks|NonBlanks),
        }
    }
}
fn ops<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FilterOperator>,D::Error>{bounded::<D,FilterOperator,12>(d)}
fn kinds<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FilterValueKind>,D::Error>{bounded::<D,FilterValueKind,7>(d)}
fn values<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FilterScalar>,D::Error>{bounded::<D,FilterScalar,1>(d)}
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
fn present_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{named(d).map(Some)}

#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FilterPolicy{
    pub editor:FilterEditor,
    #[serde(deserialize_with="ops")]pub operators:Vec<FilterOperator>,
    #[serde(deserialize_with="kinds")]pub value_kinds:Vec<FilterValueKind>,
    pub entry_mode:FilterEntry,pub delay_ms:u32,pub empty_policy:FilterEmpty,
}
impl FilterPolicy{
    pub fn validate(&self,clear_allowed:bool)->Result<(),Code>{
        if self.operators.is_empty()||self.operators.len()>12||self.operators.windows(2).any(|a|a[0]>=a[1])||
            self.operators.iter().any(|&o|!self.editor.permits(o)){return Err(INVALID_SCHEMA)}
        if self.editor==FilterEditor::Facet{
            let kinds=match self.value_kinds.as_slice(){[k]|[FilterValueKind::Null,k]=>*k!=FilterValueKind::Null,_=>false};
            return if self.operators==[FilterOperator::FacetSet]&&kinds&&self.entry_mode==FilterEntry::Explicit&&self.delay_ms==0&&self.empty_policy==FilterEmpty::Reject{Ok(())}else{Err(INVALID_SCHEMA)}
        }
        let value=self.editor.value_kind();
        let nullable=matches!(self.value_kinds.as_slice(),[FilterValueKind::Null,k] if *k==value);
        let single=matches!(self.value_kinds.as_slice(),[k] if *k==value);
        if !single&&!nullable{return Err(INVALID_SCHEMA)}
        if nullable&&(self.editor==FilterEditor::OwnerRaw||!self.operators.iter().any(|o|matches!(o,FilterOperator::Equal|FilterOperator::NotEqual))){return Err(INVALID_SCHEMA)}
        if match self.entry_mode{FilterEntry::OwnerDelayed=>!(1..=10000).contains(&self.delay_ms),_=>self.delay_ms!=0}{return Err(INVALID_SCHEMA)}
        if self.empty_policy==FilterEmpty::Literal&&!matches!(self.editor,FilterEditor::Text|FilterEditor::OwnerRaw)||
            self.empty_policy==FilterEmpty::Clear&&!clear_allowed{return Err(INVALID_SCHEMA)}
        Ok(())
    }
}
fn signed_string<S:Serializer>(v:&i64,s:S)->Result<S::Ok,S::Error>{s.serialize_str(&v.to_string())}
fn unsigned_string<S:Serializer>(v:&u64,s:S)->Result<S::Ok,S::Error>{s.serialize_str(&v.to_string())}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
pub(crate) enum FilterScalar{
    Null,Text{value:String},Boolean{value:bool},
    Signed{#[serde(serialize_with="signed_string")]value:i64},
    Unsigned{#[serde(serialize_with="unsigned_string")]value:u64},
    Decimal{value:String},Date{value:String},
}
#[derive(Deserialize)]
#[serde(untagged)]
enum ScalarPayload{Text(String),Bool(bool)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ScalarWire{kind:FilterValueKind,#[serde(default,deserialize_with="present")]value:Option<ScalarPayload>}
impl<'de> Deserialize<'de> for FilterScalar{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(w)=Object::<ScalarWire>::deserialize(d)?;
        use FilterValueKind as K;use ScalarPayload as V;
        let v=match(w.kind,w.value){
            (K::Null,None)=>Self::Null,(K::Text,Some(V::Text(value)))=>Self::Text{value},
            (K::Boolean,Some(V::Bool(value)))=>Self::Boolean{value},
            (K::Signed,Some(V::Text(raw)))=>{let value=raw.parse::<i64>().ok().filter(|v|v.to_string()==raw).ok_or_else(||de::Error::custom("canonical signed64"))?;Self::Signed{value}},
            (K::Unsigned,Some(V::Text(raw)))=>{let value=raw.parse::<u64>().ok().filter(|v|v.to_string()==raw).ok_or_else(||de::Error::custom("canonical unsigned64"))?;Self::Unsigned{value}},
            (K::Decimal,Some(V::Text(value)))=>Self::Decimal{value},(K::Date,Some(V::Text(value)))=>Self::Date{value},
            _=>return Err(de::Error::custom("invalid typed filter scalar")),
        };
        v.validate().map_err(|_|de::Error::custom("invalid bounded filter scalar"))?;Ok(v)
    }
}
fn valid_decimal(v:&str)->bool{
    if v.is_empty()||v.len()>130{return false}
    let s=v.strip_prefix('-').unwrap_or(v);
    let (left,right)=s.split_once('.').map_or((s,None),|(a,b)|(a,Some(b)));
    !left.is_empty()&&left.bytes().all(|b|b.is_ascii_digit())&&!(left.len()>1&&left.starts_with('0'))&&
        right.is_none_or(|r|!r.is_empty()&&r.bytes().all(|b|b.is_ascii_digit()))&&
        left.len()+right.map_or(0,str::len)<=128
}
fn valid_date(v:&str)->bool{
    let b=v.as_bytes();if b.len()!=10||b[4]!=b'-'||b[7]!=b'-'||b.iter().enumerate().any(|(i,x)|i!=4&&i!=7&&!x.is_ascii_digit()){return false}
    let y=v[..4].parse::<u32>().unwrap();let m=v[5..7].parse::<u32>().unwrap();let d=v[8..].parse::<u32>().unwrap();
    if y==0||!(1..=12).contains(&m){return false}
    let days=match m{2=>if y%4==0&&(y%100!=0||y%400==0){29}else{28},4|6|9|11=>30,_=>31};
    (1..=days).contains(&d)
}
impl FilterScalar{
    fn kind(&self)->FilterValueKind{
        match self{Self::Null=>FilterValueKind::Null,Self::Text{..}=>FilterValueKind::Text,Self::Boolean{..}=>FilterValueKind::Boolean,
            Self::Signed{..}=>FilterValueKind::Signed,Self::Unsigned{..}=>FilterValueKind::Unsigned,
            Self::Decimal{..}=>FilterValueKind::Decimal,Self::Date{..}=>FilterValueKind::Date}
    }
    pub fn validate(&self)->Result<(),Code>{
        match self{
            Self::Text{value} if value.encode_utf16().count()>MAX_TEXT=>Err(OUT_OF_RANGE),
            Self::Decimal{value} if !valid_decimal(value)=>Err(INVALID_SCHEMA),
            Self::Date{value} if !valid_date(value)=>Err(INVALID_SCHEMA),
            _=>Ok(()),
        }
    }
    fn count_text(&self,total:&mut usize)->Result<(),Code>{
        match self{Self::Text{value}|Self::Decimal{value}|Self::Date{value}=>text(value,total),_=>Ok(())}
    }
}
/// Complete finite flat facet, distinct owner grouping and catalogue identity.
pub(crate) const MAX_FACET_RULES:usize=512;
pub(crate) const MAX_FACET_TEXT:usize=262_144;
pub(crate) const MAX_FACET_JSON:usize=4*1024*1024;
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetGrouping{Flat}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetMode{Include,Exclude,MatchNone}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetSelectorKind{Value}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetSelector{pub kind:FacetSelectorKind,pub value:FilterScalar}
impl FacetSelector{
    pub(crate) fn validate(&self)->Result<(),Code>{
        self.value.validate()?;
        if matches!(&self.value,FilterScalar::Text{value} if value.contains('\0')){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn payload(&self)->std::borrow::Cow<'_,str>{
        use std::borrow::Cow;
        match &self.value{
            FilterScalar::Null=>Cow::Borrowed(""),
            FilterScalar::Boolean{value}=>Cow::Borrowed(if *value{"1"}else{"0"}),
            FilterScalar::Signed{value}=>Cow::Owned(value.to_string()),
            FilterScalar::Unsigned{value}=>Cow::Owned(value.to_string()),
            FilterScalar::Text{value}|FilterScalar::Decimal{value}|FilterScalar::Date{value}=>Cow::Borrowed(value),
        }
    }
    pub(crate) fn canonical_cmp(&self,other:&Self)->std::cmp::Ordering{
        self.value.kind().cmp(&other.value.kind()).then_with(||self.payload().as_bytes().cmp(other.payload().as_bytes()))
    }
    pub(crate) fn count_text(&self,total:&mut usize)->Result<(),Code>{text(self.payload().as_ref(),total)}
    pub(crate) fn permitted(&self,p:&FilterPolicy)->bool{p.value_kinds.contains(&self.value.kind())}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetRule{#[serde(deserialize_with="named")]pub selector:FacetSelector,pub include:bool}
fn facet_rules<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FacetRule>,D::Error>{
    super::bounded_named::<D,FacetRule,MAX_FACET_RULES>(d)
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetSelection{
    pub mode:FacetMode,pub grouping_id:String,
    #[serde(deserialize_with="facet_rules")]pub rules:Vec<FacetRule>,
}
impl FacetSelection{
    pub(crate) fn validate(&self)->Result<(),Code>{
        if !valid_key(&self.grouping_id){return Err(INVALID_SCHEMA)}
        if self.rules.len()>MAX_FACET_RULES{return Err(OUT_OF_RANGE)}
        if match self.mode{
            FacetMode::MatchNone=>!self.rules.is_empty(),
            FacetMode::Include=>self.rules.is_empty()||self.rules.iter().any(|r|!r.include),
            FacetMode::Exclude=>self.rules.is_empty()||self.rules.iter().any(|r|r.include),
        }{return Err(INVALID_SCHEMA)}
        let mut total=0;text(&self.grouping_id,&mut total)?;
        for r in &self.rules{r.selector.validate()?;r.selector.count_text(&mut total)?}
        if total>MAX_FACET_TEXT||serde_json::to_vec(self).map_err(|_|INVALID_SCHEMA)?.len()>MAX_FACET_JSON{return Err(OUT_OF_RANGE)}
        if self.rules.windows(2).any(|w|w[0].selector.canonical_cmp(&w[1].selector)!=std::cmp::Ordering::Less){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn count_text(&self,total:&mut usize)->Result<(),Code>{
        text(&self.grouping_id,total)?;for r in &self.rules{r.selector.count_text(total)?}Ok(())
    }
    #[cfg(test)]
    pub(crate) fn member(&self,selector:&FacetSelector)->bool{
        self.rules.binary_search_by(|r|r.selector.canonical_cmp(selector)).ok().map_or(self.mode==FacetMode::Exclude,|i|self.rules[i].include)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct DistinctValues{
    pub grouping_id:String,pub catalog_revision:u64,pub catalog_fingerprint:String,pub grouping:FacetGrouping,
    pub allow_include:bool,pub allow_exclude:bool,pub allow_match_none:bool,pub max_rules:u32,
}
pub(crate) fn valid_fingerprint(v:&str)->bool{v.len()==64&&v.bytes().all(|b|b.is_ascii_digit()||(b'a'..=b'f').contains(&b))}
impl DistinctValues{
    fn validate(&self,policy:&FilterPolicy,total:&mut usize)->Result<(),Code>{
        if policy.editor!=FilterEditor::Facet||!valid_key(&self.grouping_id)||self.catalog_revision==0||
            !valid_fingerprint(&self.catalog_fingerprint)||!(self.allow_include||self.allow_exclude||self.allow_match_none){return Err(INVALID_SCHEMA)}
        if self.max_rules==0||self.max_rules as usize>MAX_FACET_RULES{return Err(OUT_OF_RANGE)}
        text(&self.grouping_id,total)?;text(&self.catalog_fingerprint,total)
    }
    fn accepts(&self,s:&FacetSelection,p:&FilterPolicy)->bool{
        s.grouping_id==self.grouping_id&&s.rules.len()<=self.max_rules as usize&&s.rules.iter().all(|r|r.selector.permitted(p))&&
        match s.mode{FacetMode::Include=>self.allow_include,FacetMode::Exclude=>self.allow_exclude,FacetMode::MatchNone=>self.allow_match_none}
    }
    fn stable(&self)->(&str,FacetGrouping,bool,bool,bool,u32){
        (&self.grouping_id,self.grouping,self.allow_include,self.allow_exclude,self.allow_match_none,self.max_rules)
    }
    fn catalogue(&self)->(&str,u64,&str){(&self.grouping_id,self.catalog_revision,&self.catalog_fingerprint)}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FilterCriterion{
    pub column:String,pub operator:FilterOperator,#[serde(deserialize_with="values")]pub values:Vec<FilterScalar>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub selection:Option<FacetSelection>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub paged_selection:Option<PagedSelection>,
}
impl FilterCriterion{
    pub fn validate_basic(&self)->Result<(),Code>{
        use FilterOperator::*;
        if !valid_key(&self.column){return Err(INVALID_SCHEMA)}
        if self.operator==FacetSet{
            if !self.values.is_empty(){return Err(INVALID_SCHEMA)}
            return match (&self.selection,&self.paged_selection){
                (Some(s),None)=>s.validate(),(None,Some(p))=>p.validate_unscoped(),_=>Err(INVALID_SCHEMA)
            }
        }
        if self.selection.is_some()||self.paged_selection.is_some(){return Err(INVALID_SCHEMA)}
        if matches!(self.operator,Blanks|NonBlanks){return if self.values.is_empty(){Ok(())}else{Err(INVALID_SCHEMA)}}
        if self.values.len()!=1{return Err(INVALID_SCHEMA)}
        let v=&self.values[0];v.validate()?;
        let k=v.kind();
        if matches!(self.operator,Starts|Contains|Like|OwnerRaw)&&k!=FilterValueKind::Text||
            k==FilterValueKind::Null&&!matches!(self.operator,Equal|NotEqual)||
            k==FilterValueKind::Boolean&&!matches!(self.operator,Equal|NotEqual){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    pub fn validate_for(&self,column:&str,policy:&FilterPolicy,apply:bool)->Result<(),Code>{
        self.validate_basic()?;
        if self.column!=column||!policy.operators.contains(&self.operator)||self.values.iter().any(|v|!policy.value_kinds.contains(&v.kind())){return Err(INVALID_SCHEMA)}
        if self.selection.as_ref().is_some_and(|s|s.rules.iter().any(|r|!r.selector.permitted(policy))){return Err(INVALID_SCHEMA)}
        if apply&&policy.empty_policy!=FilterEmpty::Literal&&self.values.iter().any(|v|matches!(v,FilterScalar::Text{value}if value.is_empty())){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn count_text(&self,total:&mut usize)->Result<(),Code>{
        for v in &self.values{v.count_text(total)?}if let Some(s)=&self.selection{s.count_text(total)?}
        if let Some(p)=&self.paged_selection{p.count_text(total)?}Ok(())
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
pub(crate) enum FilterCommitted{Absent,Exact{criterion:FilterCriterion},Opaque}
#[derive(Deserialize)]
#[serde(rename_all="snake_case")]
enum CommittedKind{Absent,Exact,Opaque}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CommittedWire{kind:CommittedKind,#[serde(default,deserialize_with="present_named")]criterion:Option<FilterCriterion>}
impl<'de> Deserialize<'de> for FilterCommitted{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(w)=Object::<CommittedWire>::deserialize(d)?;
        match(w.kind,w.criterion){
            (CommittedKind::Absent,None)=>Ok(Self::Absent),(CommittedKind::Opaque,None)=>Ok(Self::Opaque),
            (CommittedKind::Exact,Some(criterion))=>{criterion.validate_basic().map_err(|_|de::Error::custom("invalid committed criterion"))?;Ok(Self::Exact{criterion})},
            _=>Err(de::Error::custom("invalid committed filter discriminant")),
        }
    }
}
/// Explicit opt-in metadata for the existing Date scalar owner route.
/// A calendar selection is a single explicit typed criterion, not a second
/// writer and not a delayed scalar draft. Omitted metadata retains B1.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct DatePicker{
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub locale:Option<String>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub min:Option<String>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub max:Option<String>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub today:Option<String>,
    pub show_today:bool,
}
fn date_comparison(op:FilterOperator)->bool{
    use FilterOperator::*;
    matches!(op,Equal|NotEqual|Less|LessEqual|Greater|GreaterEqual)
}
impl DatePicker{
    fn validate(&self,policy:&FilterPolicy,total:&mut usize)->Result<(),Code>{
        if policy.editor!=FilterEditor::Date||!policy.operators.iter().copied().any(date_comparison)||
            self.locale.as_deref().is_some_and(|v|!crate::ribbon::date_locale_ok(v))||
            [&self.min,&self.max,&self.today].into_iter().flatten().any(|v|!valid_date(v)){return Err(INVALID_SCHEMA)}
        if self.min.as_ref().zip(self.max.as_ref()).is_some_and(|(a,b)|a>b){return Err(OUT_OF_RANGE)}
        for v in [&self.locale,&self.min,&self.max,&self.today].into_iter().flatten(){text(v,total)?;}
        Ok(())
    }
    pub fn permits(&self,day:&str)->bool{
        valid_date(day)&&self.min.as_deref().is_none_or(|v|v<=day)&&self.max.as_deref().is_none_or(|v|day<=v)
    }
    #[cfg(any(windows,test))]
    pub fn today_allowed(&self)->Option<&str>{
        self.show_today.then_some(self.today.as_deref()).flatten().filter(|day|self.permits(day))
    }
    pub fn can_open(&self,current:&FilterCommitted)->bool{
        // An existing authoritative date may be outside refreshed bounds;
        // it remains exact readback, and the user can pick a new valid day.
        // Null, blank, nonblank and opaque are clear-only in picker mode.
        match current{
            FilterCommitted::Absent=>true,
            FilterCommitted::Exact{criterion}=>date_comparison(criterion.operator)&&
                matches!(criterion.values.as_slice(),[FilterScalar::Date{value}] if valid_date(value)),
            FilterCommitted::Opaque=>false,
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FilterProjection{
    pub clear_allowed:bool,
    #[serde(deserialize_with="named")]pub committed:FilterCommitted,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub policy:Option<FilterPolicy>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub date_picker:Option<DatePicker>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub distinct_values:Option<DistinctValues>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present_named")]pub paged_values:Option<PagedProfile>,
}
impl FilterProjection{
    pub fn validate(&self,column:&str,active:bool,summary:&str,total:&mut usize)->Result<(),Code>{
        if let Some(p)=&self.policy{p.validate(self.clear_allowed)?}
        let facet=self.distinct_values.is_some()||self.paged_values.is_some();
        if self.policy.as_ref().is_some_and(|p|p.editor==FilterEditor::Facet)!=facet||
            self.distinct_values.is_some()&&self.paged_values.is_some()||self.date_picker.is_some()&&facet{return Err(INVALID_SCHEMA)}
        if let Some(d)=&self.distinct_values{d.validate(self.policy.as_ref().ok_or(INVALID_SCHEMA)?,total)?}
        if let Some(p)=&self.paged_values{p.validate_projection(self.policy.as_ref().ok_or(INVALID_SCHEMA)?,self.clear_allowed,total)?}
        if let Some(picker)=&self.date_picker{picker.validate(self.policy.as_ref().ok_or(INVALID_SCHEMA)?,total)?;}
        match &self.committed{
            FilterCommitted::Absent if !active&&summary.is_empty()=>Ok(()),
            FilterCommitted::Opaque if active&&!summary.is_empty()=>Ok(()),
            FilterCommitted::Exact{criterion} if active=>{
                criterion.validate_for(column,self.policy.as_ref().ok_or(INVALID_SCHEMA)?,false)?;
                if let Some(d)=&self.distinct_values{
                    if !criterion.selection.as_ref().is_some_and(|s|d.accepts(s,self.policy.as_ref().unwrap()))||criterion.paged_selection.is_some(){return Err(INVALID_SCHEMA)}
                }else if let Some(p)=&self.paged_values{
                    if criterion.selection.is_some(){return Err(INVALID_SCHEMA)}
                    // Exact same-group persisted predicates remain readable
                    // even with later policy-ineligible mode/kinds/cap.
                    p.readback(criterion.paged_selection.as_ref().ok_or(INVALID_SCHEMA)?)?;
                }else if criterion.paged_selection.is_some(){return Err(INVALID_SCHEMA)}
                criterion.count_text(total)
            },
            _=>Err(INVALID_SCHEMA),
        }
    }
    pub fn validate_apply(&self,column:&str,criterion:&FilterCriterion)->Result<(),Code>{
        if matches!(&self.committed,FilterCommitted::Opaque){return Err(INVALID_SCHEMA)}
        let policy=self.policy.as_ref().ok_or(INVALID_SCHEMA)?;
        policy.validate(self.clear_allowed)?;
        criterion.validate_for(column,policy,true)?;
        if let Some(p)=&self.paged_values{
            if self.distinct_values.is_some()||self.date_picker.is_some()||policy.editor!=FilterEditor::Facet||criterion.selection.is_some(){return Err(INVALID_SCHEMA)}
            let selection=criterion.paged_selection.as_ref().ok_or(INVALID_SCHEMA)?;
            p.applicable(selection,policy,self.clear_allowed)?;
            let prior=match &self.committed{
                FilterCommitted::Absent=>if p.is_finite(){FacetMode::Include}else{FacetMode::Exclude},
                FilterCommitted::Exact{criterion}=>{
                    let old=criterion.paged_selection.as_ref().ok_or(INVALID_SCHEMA)?;
                    // Never silently change policy-ineligible persisted rules.
                    p.applicable(old,policy,self.clear_allowed)?;
                    if old.matches_none(){FacetMode::Include}else{old.mode()}
                },
                FilterCommitted::Opaque=>return Err(INVALID_SCHEMA),
            };
            if !selection.matches_none()&&selection.mode()!=prior{return Err(INVALID_SCHEMA)}
        }else if policy.editor==FilterEditor::Facet{
            let d=self.distinct_values.as_ref().ok_or(INVALID_SCHEMA)?;
            let mut total=0;d.validate(policy,&mut total)?;
            let s=criterion.selection.as_ref().ok_or(INVALID_SCHEMA)?;
            if self.date_picker.is_some()||!d.accepts(s,policy){return Err(INVALID_SCHEMA)}
            let prior=match &self.committed{
                FilterCommitted::Absent=>FacetMode::Exclude,
                FilterCommitted::Exact{criterion}=>{
                    let previous=criterion.selection.as_ref().filter(|s|d.accepts(s,policy)).ok_or(INVALID_SCHEMA)?;
                    if previous.mode==FacetMode::MatchNone{FacetMode::Include}else{previous.mode}
                }
                FilterCommitted::Opaque=>return Err(INVALID_SCHEMA),
            };
            if s.mode!=FacetMode::MatchNone&&s.mode!=prior{return Err(INVALID_SCHEMA)}
        }else if self.distinct_values.is_some()||criterion.paged_selection.is_some(){return Err(INVALID_SCHEMA)}
        if let Some(picker)=&self.date_picker{
            let mut metadata_text=0;picker.validate(policy,&mut metadata_text)?;
            if !picker.can_open(&self.committed)||!date_comparison(criterion.operator){return Err(INVALID_SCHEMA)}
            let [FilterScalar::Date{value}]=criterion.values.as_slice()else{return Err(INVALID_SCHEMA)};
            if !picker.permits(value){return Err(OUT_OF_RANGE)}
        }
        Ok(())
    }
    pub(crate) fn stable_policy_matches(&self,other:&Self)->bool{
        self.policy==other.policy&&self.date_picker==other.date_picker&&self.clear_allowed==other.clear_allowed&&
        self.distinct_values.as_ref().map(DistinctValues::stable)==other.distinct_values.as_ref().map(DistinctValues::stable)&&
        match (&self.paged_values,&other.paged_values){(Some(a),Some(b))=>a.stable_matches(b),(None,None)=>true,_=>false}
    }
    pub(crate) fn choices_changed(&self,old:&Self)->Result<bool,Code>{
        let changed=match(&self.distinct_values,&old.distinct_values){
            (Some(a),Some(b)) if a.grouping_id==b.grouping_id=>{
                if a.catalog_revision<b.catalog_revision||a.catalog_revision==b.catalog_revision&&a.catalog_fingerprint!=b.catalog_fingerprint{return Err(crate::STALE)}
                a.catalogue()!=b.catalogue()
            }
            (a,b)=>a.as_ref().map(DistinctValues::catalogue)!=b.as_ref().map(DistinctValues::catalogue),
        };
        let paged=match(&self.paged_values,&old.paged_values){
            (Some(a),Some(b))=>{
                let x=a.catalogue_identity();let y=b.catalogue_identity();
                let finite_changed=!a.finite_universe_matches(b);
                if x.1==y.1&&(x.0!=y.0||x.2<y.2||x.2==y.2&&(x.3!=y.3||finite_changed)||
                    finite_changed&&x.3==y.3){return Err(crate::STALE)}x!=y||finite_changed
            },
            (a,b)=>a.is_some()!=b.is_some(),
        };
        Ok(changed||paged)
    }
    pub(crate) fn operand_count(&self)->usize{
        match &self.committed{FilterCommitted::Exact{criterion}=>criterion.values.len()+criterion.selection.as_ref().map_or(0,|s|s.rules.len())+criterion.paged_selection.as_ref().map_or(0,|s|s.rule_count()),_=>0}
    }
    pub(crate) fn matches_none(&self)->bool{
        matches!(&self.committed,FilterCommitted::Exact{criterion} if criterion.selection.as_ref().is_some_and(|s|s.mode==FacetMode::MatchNone)||criterion.paged_selection.as_ref().is_some_and(PagedSelection::matches_none))
    }
    pub fn can_clear(&self)->bool{self.clear_allowed&&!matches!(&self.committed,FilterCommitted::Absent)}
}

#[cfg(test)]
mod flat_facet_tests{
    use super::*;
    use serde_json::json;
    fn selector(value:FilterScalar)->FacetSelector{FacetSelector{kind:FacetSelectorKind::Value,value}}
    fn rule(value:FilterScalar,include:bool)->FacetRule{FacetRule{selector:selector(value),include}}
    fn choice(value:&str)->FilterScalar{FilterScalar::Text{value:value.into()}}
    fn selection(mode:FacetMode,rules:Vec<FacetRule>)->FacetSelection{FacetSelection{mode,grouping_id:"s:Z3JvdXA".into(),rules}}
    fn criterion(s:FacetSelection)->FilterCriterion{FilterCriterion{paged_selection:None,column:"i:1".into(),operator:FilterOperator::FacetSet,values:vec![],selection:Some(s)}}
    fn profile()->FilterProjection{serde_json::from_value(json!({
        "clear_allowed":true,"committed":{"kind":"absent"},
        "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
        "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":7,"catalog_fingerprint":"a".repeat(64),"grouping":"flat",
            "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}
    })).unwrap()}
    #[test]
    fn exact_facet_wire_and_old_scalar_bytes(){
        let c=criterion(selection(FacetMode::Exclude,vec![rule(FilterScalar::Null,false),rule(choice(""),false)]));
        c.validate_basic().unwrap();
        let wire=serde_json::to_value(&c).unwrap();
        assert_eq!(wire,json!({"column":"i:1","operator":"facet_set","values":[],"selection":{"grouping_id":"s:Z3JvdXA","mode":"exclude",
            "rules":[{"selector":{"kind":"value","value":{"kind":"null"}},"include":false},{"selector":{"kind":"value","value":{"kind":"text","value":""}},"include":false}]}}));
        let decoded:FilterCriterion=serde_json::from_value(wire.clone()).unwrap();assert_eq!(decoded,c);
        for bad in [json!(null), json!({"mode":"exclude","grouping_id":"s:Z3JvdXA","rules":[]})]{
            let mut v=wire.clone();v["selection"]=bad;
            match serde_json::from_value::<FilterCriterion>(v){Ok(x)=>assert!(x.validate_basic().is_err()),Err(_)=>{}}
        }
        let mut v=wire.clone();v["operator"]=json!("blanks");assert!(serde_json::from_value::<FilterCriterion>(v).unwrap().validate_basic().is_err());
        let mut v=wire;v.as_object_mut().unwrap().remove("selection");assert!(serde_json::from_value::<FilterCriterion>(v).unwrap().validate_basic().is_err());
        let old=json!({"column":"i:1","operator":"equal","values":[{"kind":"signed","value":"-9223372036854775808"}]});
        let parsed:FilterCriterion=serde_json::from_value(old.clone()).unwrap();parsed.validate_basic().unwrap();assert_eq!(serde_json::to_value(parsed).unwrap(),old);
    }
    #[test]
    fn canonical_flat_rules_distinguish_null_empty_and_modes(){
        let a=selector(FilterScalar::Null);let b=selector(choice(""));let c=selector(choice("x"));
        let include=selection(FacetMode::Include,vec![rule(FilterScalar::Null,true),rule(choice(""),true)]);
        let exclude=selection(FacetMode::Exclude,vec![rule(FilterScalar::Null,false),rule(choice(""),false)]);
        let none=selection(FacetMode::MatchNone,vec![]);
        for s in [&include,&exclude,&none]{s.validate().unwrap()}
        assert!(include.member(&a)&&include.member(&b)&&!include.member(&c));
        assert!(!exclude.member(&a)&&!exclude.member(&b)&&exclude.member(&c));
        assert!(!none.member(&a)&&!none.member(&b)&&!none.member(&c));
        for bad in [
            selection(FacetMode::Include,vec![]),selection(FacetMode::Exclude,vec![]),selection(FacetMode::MatchNone,vec![rule(choice("x"),true)]),
            selection(FacetMode::Exclude,vec![rule(choice("x"),true)]),
            selection(FacetMode::Include,vec![rule(choice("x"),true),rule(choice("x"),true)]),
            selection(FacetMode::Include,vec![rule(choice("x"),true),rule(choice(""),true)]),
            selection(FacetMode::Include,vec![rule(choice("x\0"),true)])]{assert!(bad.validate().is_err())}
        // Exact lexical order, no numeric comparison, locale or JSON escaping.
        assert_eq!(selector(FilterScalar::Signed{value:10}).canonical_cmp(&selector(FilterScalar::Signed{value:2})),std::cmp::Ordering::Less);
        assert_eq!(selector(choice("\u{e000}")).canonical_cmp(&selector(choice("\u{10000}"))),std::cmp::Ordering::Less);
    }
    #[test]
    fn facet_policy_symmetry_metadata_and_current_mode(){
        let p=profile();let mut n=0;p.validate("i:1",false,"",&mut n).unwrap();assert_eq!(n,"s:Z3JvdXA".len()+64);
        let exclude=criterion(selection(FacetMode::Exclude,vec![rule(choice("a"),false)]));
        let include=criterion(selection(FacetMode::Include,vec![rule(choice("a"),true)]));
        let none=criterion(selection(FacetMode::MatchNone,vec![]));
        assert!(p.validate_apply("i:1",&exclude).is_ok()&&p.validate_apply("i:1",&none).is_ok());
        assert!(p.validate_apply("i:1",&include).is_err());
        let mut q=p.clone();q.committed=FilterCommitted::Exact{criterion:none.clone()};n=0;q.validate("i:1",true,"none",&mut n).unwrap();
        assert!(q.validate_apply("i:1",&include).is_ok()&&q.validate_apply("i:1",&exclude).is_err());
        q.committed=FilterCommitted::Exact{criterion:include.clone()};n=0;q.validate("i:1",true,"included",&mut n).unwrap();
        assert!(q.validate_apply("i:1",&include).is_ok()&&q.validate_apply("i:1",&exclude).is_err());
        q.distinct_values.as_mut().unwrap().allow_include=false;n=0;assert!(q.validate("i:1",true,"included",&mut n).is_err());
        q.committed=FilterCommitted::Opaque;n=0;q.validate("i:1",true,"opaque",&mut n).unwrap();
        assert!(q.can_clear()&&q.validate_apply("i:1",&none).is_err());
        let mut v=serde_json::to_value(p).unwrap();
        for invalid in [json!(null),json!({"grouping_id":"x"})]{
            let mut w=v.clone();w["distinct_values"]=invalid;assert!(serde_json::from_value::<FilterProjection>(w).is_err());
        }
        v.as_object_mut().unwrap().remove("distinct_values");let decoded:FilterProjection=serde_json::from_value(v).unwrap();n=0;
        assert!(decoded.validate("i:1",false,"",&mut n).is_err());
    }
    #[test]
    fn facet_rules_caps_and_choices_identity(){
        let mut p=profile();let mut q=p.clone();
        q.distinct_values.as_mut().unwrap().catalog_fingerprint="b".repeat(64);
        assert_eq!(q.choices_changed(&p),Err(crate::STALE));
        q.distinct_values.as_mut().unwrap().catalog_revision+=1;
        assert_eq!(q.choices_changed(&p),Ok(true));assert!(q.stable_policy_matches(&p));
        p.distinct_values.as_mut().unwrap().catalog_revision=9;assert_eq!(q.choices_changed(&p),Err(crate::STALE));
        let mut s=selection(FacetMode::Include,(0..512).map(|i|rule(choice(&format!("{i:04}")),true)).collect());s.validate().unwrap();
        s.rules.push(rule(choice("9999"),true));assert_eq!(s.validate(),Err(OUT_OF_RANGE));
        let s=selection(FacetMode::Include,(0..65).map(|i|rule(choice(&format!("{i:04}{}","x".repeat(4092))),true)).collect());
        assert_eq!(s.validate(),Err(OUT_OF_RANGE));
        let c=criterion(selection(FacetMode::Exclude,vec![rule(FilterScalar::Signed{value:i64::MIN},false)]));
        assert!(q.validate_apply("i:1",&c).is_err());
    }
}

#[cfg(test)]
mod paged_live_projection_tests{
    use super::*;
    use serde_json::{json,Value};
    fn profile()->Value{json!({"clear_allowed":true,"committed":{"kind":"absent"},
        "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
        "paged_values":{"grouping":"civil_date_ymd","grouping_id":"s:Z3JvdXA","catalog_revision":37,"catalog_fingerprint":"a".repeat(64),
            "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["null","date"]}})}
    fn selection(mode:&str,rules:Value)->Value{json!({"column":"i:1","operator":"facet_set","values":[],
        "paged_selection":{"grouping_id":"s:Z3JvdXA","mode":mode,"rules":rules}})}
    #[test]
    fn paged_live_exact_projection_readback_clear_only_and_future_held(){
        let v=profile();let p:FilterProjection=serde_json::from_value(v.clone()).unwrap();
        p.validate("i:1",false,"",&mut 0).unwrap();
        let c=selection("exclude",json!([{"selector":{"kind":"year","year":2026},"include":false}]));
        let criterion:FilterCriterion=serde_json::from_value(c.clone()).unwrap();criterion.validate_basic().unwrap();p.validate_apply("i:1",&criterion).unwrap();
        let mut historical=v.clone();historical["committed"]=json!({"kind":"exact","criterion":c});historical["paged_values"]["allow_exclude"]=json!(false);
        let held:FilterProjection=serde_json::from_value(historical.clone()).unwrap();held.validate("i:1",true,"historical",&mut 0).unwrap();assert!(held.can_clear());
        let none:FilterCriterion=serde_json::from_value(selection("match_none",json!([]))).unwrap();
        assert!(held.validate_apply("i:1",&none).is_err()&&held.validate_apply("i:1",&criterion).is_err());
        let mut changed=historical.clone();changed["paged_values"]["grouping"]="paged_flat".into();
        let different:FilterProjection=serde_json::from_value(changed).unwrap();assert!(different.validate("i:1",true,"historical",&mut 0).is_err());
        let mut revision=v.clone();revision["paged_values"]["catalog_revision"]=json!(38);revision["paged_values"]["catalog_fingerprint"]=json!("b".repeat(64));
        let next:FilterProjection=serde_json::from_value(revision).unwrap();assert!(next.stable_policy_matches(&p)&&next.choices_changed(&p).unwrap());
        assert_eq!(p.choices_changed(&next),Err(crate::STALE));
        assert!(!held.stable_policy_matches(&p));
        let mut alias=criterion.clone();alias.paged_selection=serde_json::from_value(selection("exclude",json!([{"selector":{"kind":"value","value":{"kind":"date","value":"2026-01-01"}},"include":false}]))["paged_selection"].clone()).unwrap();
        alias.validate_basic().unwrap();assert!(p.validate_apply("i:1",&alias).is_err());
        let mut both=serde_json::to_value(&criterion).unwrap();both["selection"]=json!({"grouping_id":"s:Z3JvdXA","mode":"exclude","rules":[{"selector":{"kind":"value","value":{"kind":"date","value":"2026-01-01"}},"include":false}]});
        let both:FilterCriterion=serde_json::from_value(both).unwrap();assert!(both.validate_basic().is_err());
        let old=json!({"column":"i:1","operator":"equal","values":[{"kind":"text","value":"x"}]});
        let old_t:FilterCriterion=serde_json::from_value(old.clone()).unwrap();assert_eq!(serde_json::to_value(old_t).unwrap(),old);
    }
    #[test]
    fn finite_civil_choice_successor_and_contextual_leaf_only(){
        let mut v=profile();v["paged_values"]["grouping"]="civil_date_ymd_finite".into();
        v["paged_values"]["allow_exclude"]=false.into();
        let day=json!({"kind":"day","year":2024,"month":2,"day":29});
        v["paged_values"]["finite_universe"]=json!([day.clone()]);
        let p:FilterProjection=serde_json::from_value(v.clone()).unwrap();p.validate("i:1",false,"",&mut 0).unwrap();
        let c:FilterCriterion=serde_json::from_value(selection("include",json!([{"selector":day,"include":true}]))).unwrap();
        p.validate_apply("i:1",&c).unwrap();
        let bad:FilterCriterion=serde_json::from_value(selection("include",json!([{"selector":{"kind":"year","year":2024},"include":true}]))).unwrap();
        assert!(p.validate_apply("i:1",&bad).is_err());
        let mut next=v.clone();next["paged_values"]["finite_universe"]=json!([{"kind":"day","year":2024,"month":3,"day":1}]);
        let same:FilterProjection=serde_json::from_value(next.clone()).unwrap();assert_eq!(same.choices_changed(&p),Err(crate::STALE));
        next["paged_values"]["catalog_revision"]=38.into();
        let unchanged_fp:FilterProjection=serde_json::from_value(next.clone()).unwrap();assert_eq!(unchanged_fp.choices_changed(&p),Err(crate::STALE));
        next["paged_values"]["catalog_fingerprint"]="b".repeat(64).into();
        let new:FilterProjection=serde_json::from_value(next.clone()).unwrap();assert!(new.stable_policy_matches(&p)&&new.choices_changed(&p).unwrap());
        next["committed"]=json!({"kind":"exact","criterion":c});
        let historical:FilterProjection=serde_json::from_value(next).unwrap();
        historical.validate("i:1",true,"old exact",&mut 0).unwrap();
        assert!(historical.can_clear());
        let wanted:FilterCriterion=serde_json::from_value(selection("include",json!([{"selector":{"kind":"day","year":2024,"month":3,"day":1},"include":true}]))).unwrap();
        assert!(historical.validate_apply("i:1",&wanted).is_err());
    }

}
