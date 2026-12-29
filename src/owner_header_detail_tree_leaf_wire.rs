// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Version-specific C2 typed transport. Historical test-shaped envelopes remain
//! isolated; the held live route requires explicit provider and borrow evidence.
//! Parsing only establishes shape, never actual provider/native authority.
use super::*;
use h::{FilterCriterion,FilterOperator,FilterEditor,body::BodyTarget};

const V2:u16=2;
// String-only closed discriminants. The actual fields below are streamed
// independently of member order; no generic JSON, tagged-content buffer.
macro_rules! tags{
    ($name:ident{$($v:ident=>$wire:literal),+$(,)?})=>{
        #[derive(Clone,Copy,Debug,PartialEq,Eq)]
        pub(in crate::owner_header::detail_tree_model) enum $name{$($v),+}
        impl serde::Serialize for $name {
            fn serialize<S:serde::Serializer>(&self,s:S)->Result<S::Ok,S::Error>{s.serialize_str(match self{$(Self::$v=>$wire,)+})}
        }
        impl<'de> Deserialize<'de> for $name{
            fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
                match String::deserialize(d)?.as_str(){
                    $($wire=>Ok(Self::$v),)+
                    _=>Err(serde::de::Error::custom("unknown v2 detail tree discriminator")),
                }
            }
        }
    }
}
tags!(ActionKind{ApplyFilter=>"apply_filter",ClearFilter=>"clear_filter",Select=>"select",ClearSelection=>"clear_selection"});
tags!(PolicyKind{Passive=>"passive",Interactive=>"interactive"});
tags!(ScalarKind{Null=>"null",Text=>"text",Boolean=>"boolean",Signed=>"signed",Unsigned=>"unsigned",Decimal=>"decimal",Date=>"date"});
enum Atom{Text(String),Bool(bool)}
impl<'de> Deserialize<'de> for Atom{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> serde::de::Visitor<'de> for V{
            type Value=Atom;
            fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("typed bounded scalar text or Boolean")}
            fn visit_bool<E:serde::de::Error>(self,b:bool)->Result<Atom,E>{Ok(Atom::Bool(b))}
            fn visit_str<E:serde::de::Error>(self,s:&str)->Result<Atom,E>{
                if s.encode_utf16().count()>4096{Err(E::custom("sequence limit: v2 scalar text"))}else{Ok(Atom::Text(s.to_owned()))}
            }
            fn visit_string<E:serde::de::Error>(self,s:String)->Result<Atom,E>{
                if s.encode_utf16().count()>4096{Err(E::custom("sequence limit: v2 scalar text"))}else{Ok(Atom::Text(s))}
            }
        }
        // No untagged Content buffering of an arbitrary object/sequence.
        d.deserialize_any(V)
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ScalarFields{kind:ScalarKind,#[serde(default,deserialize_with="present")]value:Option<Atom>}
struct ScalarV2(h::FilterScalar);
impl<'de> Deserialize<'de> for ScalarV2{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(v)=Object::<ScalarFields>::deserialize(d)?;
        use h::FilterScalar as F;use ScalarKind as K;
        let value=match(v.kind,v.value){
            (K::Null,None)=>F::Null,(K::Text,Some(Atom::Text(value)))=>F::Text{value},
            (K::Boolean,Some(Atom::Bool(value)))=>F::Boolean{value},
            (K::Signed,Some(Atom::Text(raw)))=>F::Signed{value:raw.parse::<i64>().ok().filter(|n|n.to_string()==raw)
                .ok_or_else(||serde::de::Error::custom("canonical signed64"))?},
            (K::Unsigned,Some(Atom::Text(raw)))=>F::Unsigned{value:raw.parse::<u64>().ok().filter(|n|n.to_string()==raw)
                .ok_or_else(||serde::de::Error::custom("canonical unsigned64"))?},
            (K::Decimal,Some(Atom::Text(value)))=>F::Decimal{value},(K::Date,Some(Atom::Text(value)))=>F::Date{value},
            _=>return Err(serde::de::Error::custom("invalid v2 typed scalar")),
        };
        value.validate().map_err(|_|serde::de::Error::custom("invalid v2 scalar bounds"))?;Ok(Self(value))
    }
}
fn scalar_values<'de,D:Deserializer<'de>>(d:D)->Result<Vec<h::FilterScalar>,D::Error>{
    h::bounded::<D,ScalarV2,1>(d).map(|v|v.into_iter().map(|a|a.0).collect())
}
fn scalar_operator<'de,D:Deserializer<'de>>(d:D)->Result<FilterOperator,D::Error>{
    use FilterOperator::*;
    match String::deserialize(d)?.as_str(){
        "equal"=>Ok(Equal),"not_equal"=>Ok(NotEqual),"less"=>Ok(Less),"less_equal"=>Ok(LessEqual),
        "greater"=>Ok(Greater),"greater_equal"=>Ok(GreaterEqual),"starts"=>Ok(Starts),"contains"=>Ok(Contains),
        "like"=>Ok(Like),"blanks"=>Ok(Blanks),"non_blanks"=>Ok(NonBlanks),
        _=>Err(serde::de::Error::custom("v2 scalar operator required")),
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ScalarCriterionFields{column:String,#[serde(deserialize_with="scalar_operator")]operator:FilterOperator,
    #[serde(deserialize_with="scalar_values")]values:Vec<h::FilterScalar>}
fn scalar_criterion<'de,D:Deserializer<'de>>(d:D)->Result<Option<FilterCriterion>,D::Error>{
    let Object(v)=Object::<ScalarCriterionFields>::deserialize(d)?;
    let c=FilterCriterion{column:v.column,operator:v.operator,values:v.values,selection:None,paged_selection:None};
    c.validate_basic().map_err(|_|serde::de::Error::custom("invalid v2 scalar criterion"))?;Ok(Some(c))
}

tags!(ModeV2{None=>"none",Row=>"row",Cell=>"cell"});
tags!(Effect{NotApplied=>"not_applied",Rejected=>"rejected",Committed=>"committed",Unknown=>"unknown"});
tags!(Outcome{Committed=>"committed",Rejected=>"rejected",Cancelled=>"cancelled"});
tags!(UnionKind{Read=>"read",Leaf=>"leaf"});
tags!(LeafPhase{Issued=>"issued",Delivered=>"delivered",Borrowed=>"borrowed",Returned=>"returned",Staged=>"staged",Uncertain=>"uncertain"});
tags!(ViewRole{Stable=>"stable",PreviousPassive=>"previous_passive",Staged=>"staged",AdoptedAwaitAck=>"adopted_await_ack"});
tags!(ChildRole{LoadStaged=>"load_staged",Stable=>"stable",PreviousPassive=>"previous_passive",Staged=>"staged",AdoptedAwaitAck=>"adopted_await_ack"});
tags!(RequestKind{
    Enable=>"enable",Rebind=>"rebind",State=>"state",Child=>"child",ChildCurrent=>"child_current",
    BeginRead=>"begin_read",Returned=>"returned",Resolve=>"resolve",Reject=>"reject",Cancel=>"cancel",
    Adopt=>"adopt",Discard=>"discard",Collapse=>"collapse",Disable=>"disable",Ack=>"ack",
    LeafBegin=>"leaf_begin",LeafPreEffectDecline=>"leaf_pre_effect_decline",LeafEffect=>"leaf_effect",
    LeafReturned=>"leaf_returned",LeafResolve=>"leaf_resolve",LeafAdopt=>"leaf_adopt",
    LeafState=>"leaf_state",LeafChild=>"leaf_child"
});
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
// Same-incarnation progress from the original immutable mount; not a live
// adoption proof. The only mutable Header stamp in this slice is filters.
pub(in crate::owner_header::detail_tree_model) fn pair_progress_from(old:PairStamp,p:PairStamp)->bool{
    let h=old.header;let n=p.header;
    let dr=p.body.version.revision.checked_sub(old.body.version.revision);
    let de=p.body.data_epoch.checked_sub(old.body.data_epoch);
    old.valid()&&p.valid()&&p.body.version.generation==old.body.version.generation&&p.body.source_epoch==old.body.source_epoch&&
        dr.is_some()&&dr==de&&n.source==h.source&&n.columns==h.columns&&n.order==h.order&&n.choices==h.choices&&
        n.filters>=h.filters&&(dr!=Some(0)||n==h)
}
fn progression(m:&Publication,p:PairStamp)->bool{
    publication_valid(m)&&pair_source(p,m.scope.source_incarnation)&&pair_progress_from(m.pair,p)
}
fn action_header_stamps(a:ActionKind,old:h::HeaderStamp,new:h::HeaderStamp,committed:bool)->bool{
    if !committed{return new==old}
    match a{
        ActionKind::Select|ActionKind::ClearSelection=>new==old,
        ActionKind::ApplyFilter|ActionKind::ClearFilter=>new.source==old.source&&new.columns==old.columns&&
            new.order==old.order&&new.choices==old.choices&&new.filters>old.filters,
    }
}
fn scalar_editor<'de,D:Deserializer<'de>>(d:D)->Result<FilterEditor,D::Error>{
    use FilterEditor::*;
    match String::deserialize(d)?.as_str(){"text"=>Ok(Text),"signed"=>Ok(Signed),"unsigned"=>Ok(Unsigned),
        "decimal"=>Ok(Decimal),"date"=>Ok(Date),"boolean"=>Ok(Boolean),_=>Err(serde::de::Error::custom("v2 scalar editor required"))}
}
fn scalar_kind<'de,D:Deserializer<'de>>(d:D)->Result<h::FilterValueKind,D::Error>{
    use h::FilterValueKind::*;
    match String::deserialize(d)?.as_str(){"null"=>Ok(Null),"text"=>Ok(Text),"signed"=>Ok(Signed),"unsigned"=>Ok(Unsigned),
        "decimal"=>Ok(Decimal),"date"=>Ok(Date),"boolean"=>Ok(Boolean),_=>Err(serde::de::Error::custom("v2 scalar kind required"))}
}
struct OpAtom(FilterOperator);
impl<'de> Deserialize<'de> for OpAtom{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{scalar_operator(d).map(Self)}
}
struct KindAtom(h::FilterValueKind);
impl<'de> Deserialize<'de> for KindAtom{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{scalar_kind(d).map(Self)}
}
fn scalar_ops<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FilterOperator>,D::Error>{
    h::bounded::<D,OpAtom,12>(d).map(|v|v.into_iter().map(|x|x.0).collect())
}
fn scalar_kinds<'de,D:Deserializer<'de>>(d:D)->Result<Vec<h::FilterValueKind>,D::Error>{
    h::bounded::<D,KindAtom,7>(d).map(|v|v.into_iter().map(|x|x.0).collect())
}
fn scalar_entry<'de,D:Deserializer<'de>>(d:D)->Result<h::FilterEntry,D::Error>{
    use h::FilterEntry::*;
    match String::deserialize(d)?.as_str(){"explicit"=>Ok(Explicit),"owner_delayed"=>Ok(OwnerDelayed),"immediate"=>Ok(Immediate),
        _=>Err(serde::de::Error::custom("v2 scalar entry required"))}
}
fn scalar_empty<'de,D:Deserializer<'de>>(d:D)->Result<h::FilterEmpty,D::Error>{
    use h::FilterEmpty::*;
    match String::deserialize(d)?.as_str(){"literal"=>Ok(Literal),"clear"=>Ok(Clear),"reject"=>Ok(Reject),
        _=>Err(serde::de::Error::custom("v2 scalar empty policy required"))}
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ScalarPolicyFields{
    #[serde(deserialize_with="scalar_editor")]editor:FilterEditor,
    #[serde(deserialize_with="scalar_ops")]operators:Vec<FilterOperator>,
    #[serde(deserialize_with="scalar_kinds")]value_kinds:Vec<h::FilterValueKind>,
    #[serde(deserialize_with="scalar_entry")]entry_mode:h::FilterEntry,delay_ms:u32,
    #[serde(deserialize_with="scalar_empty")]empty_policy:h::FilterEmpty,
}
fn scalar_policy<'de,D:Deserializer<'de>>(d:D)->Result<Option<h::FilterPolicy>,D::Error>{
    let Object(v)=Object::<ScalarPolicyFields>::deserialize(d)?;
    Ok(Some(h::FilterPolicy{editor:v.editor,operators:v.operators,value_kinds:v.value_kinds,
        entry_mode:v.entry_mode,delay_ms:v.delay_ms,empty_policy:v.empty_policy}))
}
tags!(CommittedKindV2{Absent=>"absent",Opaque=>"opaque",Exact=>"exact"});
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CommittedFieldsV2{kind:CommittedKindV2,#[serde(default,deserialize_with="scalar_criterion")]criterion:Option<FilterCriterion>}
fn scalar_committed<'de,D:Deserializer<'de>>(d:D)->Result<h::FilterCommitted,D::Error>{
    let Object(v)=Object::<CommittedFieldsV2>::deserialize(d)?;
    match (v.kind,v.criterion){
        (CommittedKindV2::Absent,None)=>Ok(h::FilterCommitted::Absent),
        (CommittedKindV2::Opaque,None)=>Ok(h::FilterCommitted::Opaque),
        (CommittedKindV2::Exact,Some(criterion))=>Ok(h::FilterCommitted::Exact{criterion}),
        _=>Err(serde::de::Error::custom("v2 committed scalar shape")),
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ProjectionFieldsV2{
    clear_allowed:bool,#[serde(deserialize_with="scalar_committed")]committed:h::FilterCommitted,
    #[serde(default,deserialize_with="scalar_policy")]policy:Option<h::FilterPolicy>,
    #[serde(default,deserialize_with="h::present_named")]date_picker:Option<h::DatePicker>,
}
fn scalar_projection<'de,D:Deserializer<'de>>(d:D)->Result<Option<h::FilterProjection>,D::Error>{
    let Object(v)=Object::<ProjectionFieldsV2>::deserialize(d)?;
    Ok(Some(h::FilterProjection{clear_allowed:v.clear_allowed,committed:v.committed,policy:v.policy,date_picker:v.date_picker,
        distinct_values:None,paged_values:None}))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ColumnFieldsV2{
    key:String,caption:String,visible:bool,mandatory:bool,eligible:bool,visibility:bool,
    #[serde(rename="move")]movable:bool,sort:bool,filter_active:bool,filter_summary:String,
    #[serde(deserialize_with="h::header_width")]width_dip:f32,
    #[serde(default,deserialize_with="scalar_projection")]inline_filter:Option<h::FilterProjection>,
}
fn column_v2<'de,D:Deserializer<'de>>(d:D)->Result<Vec<h::HeaderColumn>,D::Error>{
    h::bounded_named::<D,ColumnFieldsV2,{h::MAX_CATALOG}>(d).map(|v|v.into_iter().map(|c|h::HeaderColumn{
        key:c.key,caption:c.caption,visible:c.visible,mandatory:c.mandatory,eligible:c.eligible,visibility:c.visibility,
        movable:c.movable,sort:c.sort,filter_active:c.filter_active,filter_summary:c.filter_summary,width_dip:c.width_dip,
        resize:None,inline_filter:c.inline_filter
    }).collect())
}
fn header_profile_v2<'de,D:Deserializer<'de>>(d:D)->Result<Option<h::FilterProfile>,D::Error>{
    if String::deserialize(d)?=="b1"{Ok(Some(h::FilterProfile::B1))}else{Err(serde::de::Error::custom("v2 scalar header profile required"))}
}
fn no_presets<'de,D:Deserializer<'de>>(d:D)->Result<Vec<h::Preset>,D::Error>{h::bounded_named::<D,h::Preset,0>(d)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct HeaderFieldsV2{
    #[serde(deserialize_with="h::named")]stamp:h::HeaderStamp,
    #[serde(deserialize_with="column_v2")]columns:Vec<h::HeaderColumn>,
    #[serde(deserialize_with="h::key_order")]visible_order:Vec<String>,
    #[serde(deserialize_with="h::sorts")]sort:Vec<h::SortTerm>,
    #[serde(deserialize_with="no_presets")]presets:Vec<h::Preset>,
    source_total:u64,allow_zero_visible:bool,allow_multi_sort:bool,owner_summary:String,
    #[serde(default,deserialize_with="header_profile_v2")]inline_filter_profile:Option<h::FilterProfile>,
}
fn header_v2<'de,D:Deserializer<'de>>(d:D)->Result<Header,D::Error>{
    // Closed subset of the existing Header wire. Build actual typed model,
    // then run the existing Header validator, not independent domain rules.
    // Unavailable resize/facet/paged/preset fields reject before their value
    // content is deserialized; canonical scalar strings only.
    let Object(v)=Object::<HeaderFieldsV2>::deserialize(d)?;
    let h=Header{stamp:v.stamp,columns:v.columns,visible_order:v.visible_order,sort:v.sort,presets:v.presets,
        source_total:v.source_total,allow_zero_visible:v.allow_zero_visible,allow_multi_sort:v.allow_multi_sort,
        owner_summary:v.owner_summary,inline_filter_profile:v.inline_filter_profile};
    h.validate().map_err(|code|if code==OUT_OF_RANGE{serde::de::Error::custom("sequence limit: v2 existing header model")}else{serde::de::Error::custom("invalid existing header model")})?;Ok(h)
}
fn header_v2_present<'de,D:Deserializer<'de>>(d:D)->Result<Option<Header>,D::Error>{header_v2(d).map(Some)}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct ActionV2{
    pub(in crate::owner_header::detail_tree_model) kind:ActionKind,
    #[serde(default,deserialize_with="present")]#[serde(skip_serializing_if="Option::is_none")]pub(in crate::owner_header::detail_tree_model) column:Option<String>,
    #[serde(default,deserialize_with="scalar_criterion")]#[serde(skip_serializing_if="Option::is_none")]pub(in crate::owner_header::detail_tree_model) criterion:Option<FilterCriterion>,
    #[serde(default,deserialize_with="h::present_named")]#[serde(skip_serializing_if="Option::is_none")]pub(in crate::owner_header::detail_tree_model) target:Option<BodyTarget>,
}
impl ActionV2{
    pub(in crate::owner_header::detail_tree_model) fn valid(&self)->bool{match(self.kind,&self.column,&self.criterion,&self.target){
        (ActionKind::ApplyFilter,Some(column),Some(c),None)=>h::valid_key(column)&&c.column==*column&&c.validate_basic().is_ok()&&
            !matches!(c.operator,FilterOperator::FacetSet|FilterOperator::OwnerRaw)&&c.selection.is_none()&&c.paged_selection.is_none(),
        (ActionKind::ClearFilter,Some(column),None,None)=>h::valid_key(column),
        (ActionKind::Select,None,None,Some(t))=>t.valid(),
        (ActionKind::ClearSelection,None,None,None)=>true,
        _=>false,
    }}
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct SelectionV2{pub(in crate::owner_header::detail_tree_model) epoch:u64,#[serde(deserialize_with="super::super::nullable_named")]pub(in crate::owner_header::detail_tree_model) target:Option<BodyTarget>}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct LeafViewV2{
    pub(in crate::owner_header::detail_tree_model) kind:PolicyKind,
    #[serde(default,deserialize_with="present")]pub(in crate::owner_header::detail_tree_model) selection_mode:Option<ModeV2>,
    #[serde(default,deserialize_with="present")]pub(in crate::owner_header::detail_tree_model) clear_selection:Option<bool>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) selection:Option<SelectionV2>,
}
impl LeafViewV2{
    fn valid(&self,header:&Header,snapshot:&Snapshot)->bool{
        match(self.kind,self.selection_mode,self.clear_selection,&self.selection){
            (PolicyKind::Passive,None,None,None)=>passive_header(header),
            (PolicyKind::Interactive,Some(mode),Some(clear),Some(s))=>{
                if s.epoch==0||mode==ModeV2::None&&clear{return false}
                s.target.as_ref().is_none_or(|t|{
                    let shape=matches!((mode,t),(ModeV2::Row,BodyTarget::Row{..})|(ModeV2::Cell,BodyTarget::Cell{..}));
                    shape&&t.valid()&&snapshot.rows.iter().any(|r|r.key==t.row())&&
                        t.column().is_none_or(|key|header.visible_order.iter().any(|c|c==key))
                })
            },
            _=>false,
        }
    }
}
fn detached_v2(token:&Token,header:&Header,snapshot:&Snapshot,relations:&[Relation],leaf:&LeafViewV2)->Result<(),Code>{
    header.validate()?;
    if !leaf.valid(header,snapshot){return Err(INVALID_SCHEMA)}
    if leaf.kind==PolicyKind::Passive{return detached(token,header,snapshot,relations)}
    if header.columns.iter().any(|c|c.eligible||c.visibility||c.movable||c.sort||c.resize.is_some()||
        c.inline_filter.as_ref().is_some_and(|p|p.distinct_values.is_some()||p.paged_values.is_some()||
            p.policy.as_ref().is_some_and(|p|matches!(p.editor,FilterEditor::Facet|FilterEditor::OwnerRaw))))||
        !header.presets.is_empty()||header.allow_multi_sort!=(header.sort.len()>1){return Err(INVALID_SCHEMA)}
    // Reuse the actual v1 paired detached projection check on a temporary
    // passive chrome clone; original Header already validated independently
    // and is not replaced or published. Only the independently validated
    // interactive metadata is masked for this common projection comparison.
    let mut passive=header.clone();passive.inline_filter_profile=None;
    for c in &mut passive.columns{c.inline_filter=None}
    detached(token,&passive,snapshot,relations)?;
    // Exact typed catalogue charge is structural, not a wire-provided size.
    let rows:Vec<_>=snapshot.rows.iter().map(|r|r.key.clone()).collect();
    let cat=Catalogue::new(&rows,relations.to_vec())?;
    if cat.charge>2*1024*1024{return Err(OUT_OF_RANGE)}
    Ok(())
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct LeafReceiptV2{
    pub(in crate::owner_header::detail_tree_model) serial:u64,#[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) root:Scope,pub(in crate::owner_header::detail_tree_model) registry:u64,
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) branch:BranchScope,
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) mount:Publication,
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) expected:PairStamp,
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) action:ActionV2,
}
impl LeafReceiptV2{
    pub(in crate::owner_header::detail_tree_model) fn valid(&self)->bool{
        self.serial>self.mount.serial&&self.serial>self.registry&&self.root==self.branch.root&&self.registry==self.branch.registry&&
        self.branch==self.mount.scope&&progression(&self.mount,self.expected)&&self.action.valid()
    }
    pub(in crate::owner_header::detail_tree_model) fn committed_pair(&self,p:PairStamp)->bool{
        self.valid()&&progression(&self.mount,p)&&p.body.successor(self.expected.body)&&
            action_header_stamps(self.action.kind,self.expected.header,p.header,true)
    }
}
fn detached_action_result(r:&LeafReceiptV2,header:&Header,leaf:&LeafViewV2)->bool{
    // Necessary requested target/result shape; not an action-only comparator
    // against the full owner before, which later worker must independently do.
    let projection=||r.action.column.as_ref().and_then(|k|header.column(k)).filter(|c|c.visible)
        .and_then(|c|c.inline_filter.as_ref());
    match r.action.kind{
        ActionKind::ApplyFilter=>projection().is_some_and(|p|
            matches!(&p.committed,h::FilterCommitted::Exact{criterion} if Some(criterion)==r.action.criterion.as_ref())),
        ActionKind::ClearFilter=>projection().is_some_and(|p|matches!(&p.committed,h::FilterCommitted::Absent)),
        ActionKind::Select=>leaf.selection.as_ref().is_some_and(|s|s.target==r.action.target),
        ActionKind::ClearSelection=>leaf.selection.as_ref().is_some_and(|s|s.target.is_none()),
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct LeafTerminalV2{
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) receipt:LeafReceiptV2,pub(in crate::owner_header::detail_tree_model) outcome:Outcome,
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) actual:PairStamp,
}
impl LeafTerminalV2{
    pub(in crate::owner_header::detail_tree_model) fn valid(&self)->bool{
        self.receipt.valid()&&match self.outcome{Outcome::Committed=>self.receipt.committed_pair(self.actual),
            Outcome::Rejected|Outcome::Cancelled=>self.actual==self.receipt.expected}
    }
}
fn read_terminal_valid(t:&Terminal)->bool{
    if t.kind!=TerminalKind::Collapsed{return terminal_valid(t)}
    let(Some(m),Some(p))=(&t.publication,t.actual)else{return false};
    // Exact old terminal_valid Collapsed predicate with original mount
    // actual=m.pair, plus the V2 progression of the real current pair.
    // Borrow the actual fields: raw family + parsed state may coexist.
    token_valid(&t.token)&&publication_valid(m)&&m.token==t.token&&t.serial>m.serial&&progression(m,p)
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct TerminalV2{
    pub(in crate::owner_header::detail_tree_model) kind:UnionKind,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) read:Option<Terminal>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) leaf:Option<LeafTerminalV2>,
}
impl TerminalV2{
    fn valid(&self)->bool{match(self.kind,&self.read,&self.leaf){
        (UnionKind::Read,Some(t),None)=>read_terminal_valid(t),
        (UnionKind::Leaf,None,Some(t))=>t.valid(),_=>false,
    }}
    fn identity(&self)->Option<(&Scope,u64,u64,u64)>{
        if !self.valid(){return None}
        match (&self.read,&self.leaf){
            (Some(t),None)=>Some((&t.token.root,t.token.registry,t.serial,terminal_floor(t))),
            (None,Some(t))=>Some((&t.receipt.root,t.receipt.registry,t.receipt.serial,t.receipt.serial)),
            _=>None,
        }
    }
}
/// Owner-issued, nonreused instance/lifetime/revision observation. A valid
/// number is not a source proof; the posted owner and actual worker must
/// independently enforce exact prior, natural return and successor custody.
#[derive(Clone,Copy,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct ProviderWitness{
    pub(in crate::owner_header::detail_tree_model) instance:u64,
    pub(in crate::owner_header::detail_tree_model) lifetime:u64,
    pub(in crate::owner_header::detail_tree_model) revision:u64,
}
impl ProviderWitness{
    pub(in crate::owner_header::detail_tree_model) fn valid(self)->bool{self.instance!=0&&self.lifetime!=0&&self.revision!=0}
}
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FieldsV2{
    pub(in crate::owner_header::detail_tree_model) version:u16,pub(in crate::owner_header::detail_tree_model) kind:RequestKind,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) scope:Option<Scope>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) expected:Option<PairStamp>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) actual:Option<PairStamp>,
    #[serde(default,deserialize_with="present")]pub(in crate::owner_header::detail_tree_model) registry:Option<u64>,
    #[serde(default,deserialize_with="read_relations")]pub(in crate::owner_header::detail_tree_model) relations:Option<Vec<Relation>>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) token:Option<Token>,
    #[serde(default,deserialize_with="header_v2_present")]pub(in crate::owner_header::detail_tree_model) header:Option<Header>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) snapshot:Option<Snapshot>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) publication:Option<Publication>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) branch:Option<BranchScope>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) terminal:Option<TerminalV2>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) leaf_view:Option<LeafViewV2>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) receipt:Option<LeafReceiptV2>,
    #[serde(default,deserialize_with="present")]pub(in crate::owner_header::detail_tree_model) effect:Option<Effect>,
    #[serde(default,deserialize_with="h::present_named")]pub(in crate::owner_header::detail_tree_model) witness:Option<ProviderWitness>,
    #[serde(default,deserialize_with="present")]pub(in crate::owner_header::detail_tree_model) borrow:Option<u64>,
}
const SCOPE:u16=1<<0;const EXPECTED:u16=1<<1;const ACTUAL:u16=1<<2;const REGISTRY:u16=1<<3;
const RELATIONS:u16=1<<4;const TOKEN:u16=1<<5;const HEADER:u16=1<<6;const SNAPSHOT:u16=1<<7;
const PUBLICATION:u16=1<<8;const BRANCH:u16=1<<9;const TERMINAL:u16=1<<10;
const LEAF_VIEW:u16=1<<11;const RECEIPT:u16=1<<12;const EFFECT:u16=1<<13;
const DETACHED:u16=HEADER|SNAPSHOT|RELATIONS|LEAF_VIEW;
const WITNESS:u16=1<<14;const BORROW:u16=1<<15;
impl FieldsV2{
    fn present_mask(&self)->u16{
        let fields=[self.scope.is_some(),self.expected.is_some(),self.actual.is_some(),self.registry.is_some(),
            self.relations.is_some(),self.token.is_some(),self.header.is_some(),self.snapshot.is_some(),
            self.publication.is_some(),self.branch.is_some(),self.terminal.is_some(),self.leaf_view.is_some(),self.receipt.is_some(),self.effect.is_some(),self.witness.is_some(),self.borrow.is_some()];
        fields.into_iter().enumerate().fold(0,|m,(i,p)|if p{m|(1<<i)}else{m})
    }
    fn required_mask(&self)->u16{use RequestKind::*;match self.kind{
        Enable=>SCOPE|EXPECTED|RELATIONS,Rebind=>SCOPE|REGISTRY|EXPECTED|ACTUAL|RELATIONS,State=>SCOPE,
        Child|BeginRead|Returned|Reject|Cancel=>TOKEN,ChildCurrent|Collapse=>BRANCH|PUBLICATION|EXPECTED,
        Resolve=>TOKEN|DETACHED,Adopt|Discard=>PUBLICATION,Disable=>SCOPE|REGISTRY,Ack=>TERMINAL,
        LeafBegin|LeafReturned|LeafState|LeafChild=>RECEIPT,
        LeafPreEffectDecline=>RECEIPT|DETACHED,LeafEffect=>RECEIPT|EFFECT,
        LeafResolve=>RECEIPT|EFFECT|DETACHED,LeafAdopt=>RECEIPT|ACTUAL,
    }}
    /// Historical pure/held envelope retains its original exact field masks.
    fn valid(&self)->Result<(),Code>{
        if self.present_mask()!=self.required_mask(){return Err(INVALID_SCHEMA)}
        self.validate_content(false)
    }
    /// Live selection-only envelope has a disjoint op/member and strict roles.
    /// No filter writer is exposed by this first selection slice.
    fn valid_live(&self)->Result<(),Code>{
        use RequestKind::*;
        let extra=match self.kind{
            Resolve|Adopt=>WITNESS, // independently observed actual provider generation at mount stage/adopt
            LeafBegin=>DETACHED|WITNESS|BORROW, // retained authenticated prior, not a new source Read
            LeafPreEffectDecline=>WITNESS, // verified no-call unchanged current
            LeafEffect=>BORROW, // effect is recorded once while local borrow is live
            LeafReturned|LeafResolve|LeafAdopt=>WITNESS|BORROW,
            Ack=>match self.terminal.as_ref().and_then(|t|t.leaf.as_ref()){
                Some(t) if t.outcome==Outcome::Cancelled=>WITNESS,
                Some(_)=>WITNESS|BORROW,
                None if self.terminal.as_ref().and_then(|t|t.read.as_ref()).is_some_and(|t|t.kind==TerminalKind::Mounted)=>WITNESS,
                None=>0,
            },
            _=>0,
        };
        if self.version!=V2||self.present_mask()!=(self.required_mask()|extra)||
            self.witness.is_some_and(|w|!w.valid())||self.borrow==Some(0){return Err(INVALID_SCHEMA)}
        // All externally proposed leaf operations and ACKs in this slice
        // are scoped selection only; detached scalar filter policies remain
        // a later separately matched renderer/provider activation.
        let action=self.receipt.as_ref().or_else(||self.terminal.as_ref().and_then(|t|t.leaf.as_ref()).map(|t|&t.receipt));
        if action.is_some_and(|r|!matches!(r.action.kind,ActionKind::Select|ActionKind::ClearSelection)){
            return Err(crate::UNSUPPORTED)
        }
        if self.header.as_ref().is_some_and(|h|!passive_header(h)){return Err(crate::UNSUPPORTED)}
        self.validate_content(true)
    }
    fn validate_content(&self,live:bool)->Result<(),Code>{
        use RequestKind::*;
        if self.version!=V2{return Err(INVALID_SCHEMA)}
        let ok=match self.kind{
            Enable=>root_pair(self.scope.as_ref().unwrap(),self.expected.unwrap())&&valid_relations(self.relations.as_ref().unwrap()),
            Rebind=>{let scope=self.scope.as_ref().unwrap();let expected=self.expected.unwrap();
                self.registry.unwrap()>scope.lease&&root_pair(scope,expected)&&successor(expected,self.actual.unwrap())&&valid_relations(self.relations.as_ref().unwrap())},
            State=>self.scope.as_ref().unwrap().valid(),
            Disable=>{let scope=self.scope.as_ref().unwrap();scope.valid()&&self.registry.unwrap()>scope.lease},
            Child|BeginRead|Returned|Reject|Cancel=>token_valid(self.token.as_ref().unwrap()),
            Adopt|Discard=>publication_valid(self.publication.as_ref().unwrap()),
            ChildCurrent|Collapse=>{let p=self.publication.as_ref().unwrap();self.branch.as_ref()==Some(&p.scope)&&progression(p,self.expected.unwrap())},
            Ack=>self.terminal.as_ref().unwrap().valid(),
            Resolve=>{detached_v2(self.token.as_ref().unwrap(),self.header.as_ref().unwrap(),self.snapshot.as_ref().unwrap(),
                self.relations.as_ref().unwrap(),self.leaf_view.as_ref().unwrap())?;true},
            LeafBegin if live=>self.valid_prior_detachment()?,
            LeafBegin|LeafReturned|LeafState|LeafChild|LeafEffect=>self.receipt.as_ref().unwrap().valid(),
            LeafAdopt=>self.receipt.as_ref().unwrap().committed_pair(self.actual.unwrap()),
            LeafPreEffectDecline|LeafResolve=>{
                let r=self.receipt.as_ref().unwrap();let header=self.header.as_ref().unwrap();let leaf=self.leaf_view.as_ref().unwrap();
                if !r.valid()||leaf.kind!=PolicyKind::Interactive{return Err(INVALID_SCHEMA)}
                let committed=if self.kind==LeafResolve{
                    match self.effect.unwrap(){Effect::Committed=>true,Effect::NotApplied|Effect::Rejected=>false,Effect::Unknown=>return Err(INVALID_SCHEMA)}
                }else{false};
                if !action_header_stamps(r.action.kind,r.expected.header,header.stamp,committed)||
                    committed&&!detached_action_result(r,header,leaf){return Err(INVALID_SCHEMA)}
                detached_v2(&r.mount.token,header,self.snapshot.as_ref().unwrap(),self.relations.as_ref().unwrap(),leaf)?;
                true
            },
        };
        if ok{Ok(())}else{Err(INVALID_SCHEMA)}
    }
    fn valid_prior_detachment(&self)->Result<bool,Code>{
        let r=self.receipt.as_ref().ok_or(INVALID_SCHEMA)?;
        let h=self.header.as_ref().ok_or(INVALID_SCHEMA)?;
        let leaf=self.leaf_view.as_ref().ok_or(INVALID_SCHEMA)?;
        if !r.valid()||leaf.kind!=PolicyKind::Interactive||h.stamp!=r.expected.header{return Err(INVALID_SCHEMA)}
        detached_v2(&r.mount.token,h,self.snapshot.as_ref().ok_or(INVALID_SCHEMA)?,
            self.relations.as_ref().ok_or(INVALID_SCHEMA)?,leaf)?;
        Ok(true)
    }
}
/// Validated, not yet admitted. Only the exact worker route may consume it.
pub(crate) struct LiveRequest(FieldsV2);
impl LiveRequest{
    pub(crate) fn read_only(&self)->bool{
        matches!(self.0.kind,RequestKind::State|RequestKind::Child|RequestKind::ChildCurrent|RequestKind::LeafState|RequestKind::LeafChild)
    }
    pub(crate) fn is_enable(&self)->bool{self.0.kind==RequestKind::Enable}
    pub(crate) fn is_state(&self)->bool{self.0.kind==RequestKind::State}
    pub(crate) fn root_scope(&self)->&Scope{
        use RequestKind::*;
        let f=&self.0;
        match f.kind{
            Enable|Rebind|State|Disable=>f.scope.as_ref().expect("validated root scope"),
            Child|BeginRead|Returned|Resolve|Reject|Cancel=>&f.token.as_ref().expect("validated token").root,
            ChildCurrent|Adopt|Discard|Collapse=>&f.publication.as_ref().expect("validated publication").token.root,
            Ack=>{let t=f.terminal.as_ref().expect("validated terminal");if let Some(r)=&t.read{&r.token.root}else{&t.leaf.as_ref().expect("validated disjoint terminal").receipt.root}},
            _=>&f.receipt.as_ref().expect("validated leaf receipt").root,
        }
    }
    pub(crate) fn enable_parts(self)->Result<(Scope,PairStamp,Vec<Relation>),Code>{
        if !self.is_enable(){return Err(INVALID_SCHEMA)}
        Ok((self.0.scope.ok_or(INVALID_SCHEMA)?,self.0.expected.ok_or(INVALID_SCHEMA)?,self.0.relations.ok_or(INVALID_SCHEMA)?))
    }
    pub(in crate::owner_header::detail_tree_model) fn into_fields(self)->FieldsV2{self.0}
}
pub(crate) fn parse_live_fields(w:FieldsV2)->Result<LiveRequest,Code>{w.valid_live()?;Ok(LiveRequest(w))}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EnvelopeV2{op:String,#[serde(deserialize_with="h::named")]detail_tree:FieldsV2}
fn parse_request_v2(b:&[u8])->Result<FieldsV2,Code>{
    let e:EnvelopeV2=decode(b)?;
    if e.op!="detail_tree"{return Err(INVALID_SCHEMA)}
    e.detail_tree.valid()?;Ok(e.detail_tree)
}

#[derive(Clone,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct LeafDebtV2{
    #[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) receipt:LeafReceiptV2,pub(in crate::owner_header::detail_tree_model) phase:LeafPhase,
    #[serde(deserialize_with="nullable_effect")]pub(in crate::owner_header::detail_tree_model) effect:Option<Effect>,pub(in crate::owner_header::detail_tree_model) returned:bool,
}
fn nullable_effect<'de,D:Deserializer<'de>>(d:D)->Result<Option<Effect>,D::Error>{Option::<Effect>::deserialize(d)}
impl LeafDebtV2{
    pub(in crate::owner_header::detail_tree_model) fn valid(&self)->bool{
        self.receipt.valid()&&match self.phase{
            LeafPhase::Issued|LeafPhase::Delivered=>self.effect.is_none()&&!self.returned,
            LeafPhase::Borrowed=>!self.returned&&self.effect!=Some(Effect::Unknown),
            LeafPhase::Returned=>self.returned&&matches!(self.effect,Some(Effect::Committed|Effect::NotApplied|Effect::Rejected)),
            LeafPhase::Staged=>self.returned&&self.effect==Some(Effect::Committed),
            // Explicit receipt-specific unknown debt may be read; never
            // positive full State or a fabricated terminal/current pair.
            LeafPhase::Uncertain=>true,
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
struct DebtV2{
    kind:UnionKind,
    #[serde(default,deserialize_with="h::present_named")]read:Option<PendingState>,
    #[serde(default,deserialize_with="h::present_named")]leaf:Option<LeafDebtV2>,
}
impl DebtV2{
    fn valid(&self)->bool{match(self.kind,&self.read,&self.leaf){
        (UnionKind::Read,Some(v),None)=>v.valid(),(UnionKind::Leaf,None,Some(v))=>v.valid(),_=>false,
    }}
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
struct ViewV2{
    role:ViewRole,
    #[serde(default,deserialize_with="h::present_named")]actual:Option<PairStamp>,
    #[serde(default,deserialize_with="h::present_named")]previous:Option<PairStamp>,
    #[serde(default,deserialize_with="h::present_named")]candidate:Option<PairStamp>,
}
impl ViewV2{
    fn valid(&self,m:&Publication)->bool{
        match(self.role,self.actual,self.previous,self.candidate){
            (ViewRole::Stable,Some(p),None,None)=>progression(m,p),
            (ViewRole::PreviousPassive,None,Some(p),None)=>progression(m,p),
            (ViewRole::Staged,None,Some(p),Some(n))=>progression(m,p)&&progression(m,n)&&n.body.successor(p.body)&&
                n.header.filters>=p.header.filters,
            (ViewRole::AdoptedAwaitAck,Some(p),None,None)=>progression(m,p)&&p.body!=m.pair.body,
            _=>false,
        }
    }
    fn stable(&self)->Option<PairStamp>{if self.role==ViewRole::Stable{self.actual}else{None}}
}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
struct MountV2{
    #[serde(deserialize_with="h::named")]publication:Publication,
    #[serde(deserialize_with="h::named")]view:ViewV2,
}
fn mounts_v2<'de,D:Deserializer<'de>>(d:D)->Result<Vec<MountV2>,D::Error>{h::bounded_named::<D,MountV2,MAX_MOUNTS>(d)}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize)]
#[serde(deny_unknown_fields)]
struct StateV2{
    version:u16,#[serde(deserialize_with="h::named")]scope:Scope,
    #[serde(deserialize_with="h::named")]actual:PairStamp,enabled:bool,
    #[serde(deserialize_with="nullable_u64")]registry:Option<u64>,
    #[serde(deserialize_with="super::super::nullable_named")]debt:Option<DebtV2>,
    #[serde(deserialize_with="mounts_v2")]mounted:Vec<MountV2>,
    #[serde(deserialize_with="super::super::nullable_named")]terminal:Option<TerminalV2>,
    #[serde(deserialize_with="super::super::nullable_named")]last_ack:Option<TerminalV2>,
}
impl StateV2{
    fn current_token(&self,t:&Token,parents:&[MountV2])->bool{
        token_valid(t)&&t.root==self.scope&&self.registry==Some(t.registry)&&match &t.parent{
            Parent::Root(s)=>*s==self.scope&&t.parent_pair==self.actual,
            Parent::Branch(s)=>parents.iter().any(|m|m.publication.scope==*s&&m.view.stable()==Some(t.parent_pair)),
        }
    }
    fn mount(&self,r:&LeafReceiptV2)->Option<&MountV2>{
        if !r.valid()||r.root!=self.scope||Some(r.registry)!=self.registry||
            self.mounted.iter().any(|m|m.publication.serial>=r.serial||m.publication.scope.under(&r.branch)){return None}
        self.mounted.iter().find(|m|m.publication==r.mount&&m.publication.scope==r.branch)
    }
    fn old_floor(&self,n:u64)->bool{self.last_ack.as_ref().is_none_or(|a|a.identity().is_some_and(|(_,_,_,floor)|floor<n))}
    fn acknowledged_pair_floor(&self,m:&Publication,p:PairStamp)->bool{
        self.last_ack.as_ref().and_then(|a|a.leaf.as_ref()).filter(|a|a.receipt.mount==*m)
            .is_none_or(|ack|pair_progress_from(ack.actual,p))
    }
    fn all_stable_other(&self,except:Option<&BranchScope>)->bool{
        self.mounted.iter().all(|m|except==Some(&m.publication.scope)||m.view.stable().is_some())
    }
    fn path_mounted(&self,t:&Token)->bool{self.mounted.iter().any(|m|m.publication.scope.path==t.path)}
    fn valid(&self)->bool{
        if self.version!=V2||!root_pair(&self.scope,self.actual)||self.enabled!=self.registry.is_some()||
            self.debt.is_some()&&self.terminal.is_some()||self.mounted.len()>MAX_MOUNTS{return false}
        if self.last_ack.as_ref().is_some_and(|a|a.identity().is_none_or(|(root,reg,_,floor)|
            *root!=self.scope||self.registry.is_some_and(|r|reg>r||reg<r&&floor>=r))){return false}
        let Some(registry)=self.registry else{return self.debt.is_none()&&self.terminal.is_none()&&self.mounted.is_empty()};
        if registry<=self.scope.lease{return false}
        for(i,m)in self.mounted.iter().enumerate(){
            let p=&m.publication;
            if !publication_valid(p)||!m.view.valid(p)||!self.current_token(&p.token,&self.mounted[..i])||
                self.mounted[..i].iter().any(|x|x.publication.scope.lease==p.scope.lease||x.publication.scope.source_incarnation==p.scope.source_incarnation||x.publication.scope.path==p.scope.path){return false}
            // A still-mounted exact original publication cannot regress
            // below its own latest positively acknowledged leaf actual.
            // The previous display pair is subject to the same floor; an
            // unrelated sibling or new lease never inherits this floor.
            if m.view.actual.or(m.view.previous).is_none_or(|q|!self.acknowledged_pair_floor(p,q)){return false}
            if i>0{let prev=&self.mounted[i-1].publication;
                if prev.serial>=p.token.nonce||prev.scope.source_incarnation>=p.scope.source_incarnation{return false}
            }
        }
        // All already settled mounted branches had a positive external
        // ACK; the current newly Mounted terminal alone may be unacked.
        // Latest typed ACK is root-owned global chronology, not a new
        // action permit. A colliding historical identity is not valid.
        let unacked_mount=self.terminal.as_ref().and_then(|t|t.read.as_ref())
            .filter(|t|t.kind==TerminalKind::Mounted).and_then(|t|t.publication.as_ref());
        let mut required_floor=self.mounted.iter().filter(|m|unacked_mount!=Some(&m.publication))
            .map(|m|m.publication.serial).max();
        if let Some(p)=self.terminal.as_ref().and_then(|t|t.read.as_ref())
            .filter(|t|t.kind==TerminalKind::Collapsed).and_then(|t|t.publication.as_ref()){
            required_floor=Some(required_floor.map_or(p.serial,|n|n.max(p.serial)));
        }
        if required_floor.is_some_and(|need|self.last_ack.as_ref().is_none_or(|a|
            a.identity().is_none_or(|(_,reg,_,floor)|reg!=registry||floor<need))){return false}
        if let Some(a)=&self.last_ack{
            let Some((_,reg,serial,floor))=a.identity()else{return false};
            if reg==registry&&self.mounted.iter().any(|m|{
                let p=&m.publication;let collision=[p.token.nonce,p.serial].iter().any(|n|*n==serial||*n==floor);
                collision&&!a.read.as_ref().is_some_and(|t|t.kind==TerminalKind::Mounted&&t.publication.as_ref()==Some(p))
            }){return false}
        }
        if let Some(d)=&self.debt{
            if !d.valid(){return false}
            if let Some(p)=&d.read{
                return self.all_stable_other(None)&&self.current_token(&p.token,&self.mounted)&&
                    !self.path_mounted(&p.token)&&self.mounted.len()<MAX_MOUNTS&&
                    self.mounted.iter().all(|m|m.publication.serial<p.token.nonce)&&self.old_floor(p.token.nonce)&&
                    p.publication.as_ref().is_none_or(|c|self.mounted.iter().all(|m|m.publication.scope.lease!=c.scope.lease&&m.publication.scope.source_incarnation<c.scope.source_incarnation))
            }
            let Some(l)=&d.leaf else{return false};let r=&l.receipt;
            let Some(m)=self.mount(r)else{return false};
            if !self.old_floor(r.serial)||!self.all_stable_other(Some(&r.branch)){return false}
            return match l.phase{
                LeafPhase::Issued|LeafPhase::Delivered|LeafPhase::Borrowed|LeafPhase::Returned=>
                    m.view.role==ViewRole::PreviousPassive&&m.view.previous==Some(r.expected),
                LeafPhase::Staged=>m.view.role==ViewRole::Staged&&m.view.previous==Some(r.expected)&&
                    m.view.candidate.is_some_and(|p|r.committed_pair(p)),
                LeafPhase::Uncertain=>false,
            }
        }
        if let Some(t)=&self.terminal{
            if !t.valid(){return false}
            let Some((root,reg,serial,_))=t.identity()else{return false};
            if *root!=self.scope||reg!=registry||!self.old_floor(serial){return false}
            if let Some(leaf)=&t.leaf{
                let r=&leaf.receipt;let Some(m)=self.mount(r)else{return false};
                if !self.all_stable_other(Some(&r.branch)){return false}
                return match leaf.outcome{
                    Outcome::Committed=>m.view.role==ViewRole::AdoptedAwaitAck&&m.view.actual==Some(leaf.actual),
                    Outcome::Rejected|Outcome::Cancelled=>m.view.stable()==Some(r.expected),
                }
            }
            let Some(read)=&t.read else{return false};
            if !self.all_stable_other(None)||!self.current_token(&read.token,&self.mounted){return false}
            // Current collapse reports final actual of this exact now-
            // removed publication, not a new or unrelated historical scope.
            if read.kind==TerminalKind::Collapsed&&read.publication.as_ref().zip(read.actual)
                .is_none_or(|(p,actual)|!self.acknowledged_pair_floor(p,actual)){return false}
            return match read.kind{
                TerminalKind::Mounted=>{
                    let Some(p)=&read.publication else{return false};
                    self.mounted.iter().any(|m|m.publication==*p&&m.view.stable()==Some(p.pair))&&
                    self.mounted.iter().filter(|m|m.publication!=*p).all(|m|m.publication.serial<read.serial&&
                        m.publication.scope.source_incarnation<p.scope.source_incarnation)
                },
                _=>!self.path_mounted(&read.token)&&self.mounted.iter().all(|m|m.publication.serial<read.serial)&&
                    (read.kind!=TerminalKind::Discarded||read.publication.as_ref().is_some_and(|p|
                        self.mounted.iter().all(|m|m.publication.scope.source_incarnation<p.scope.source_incarnation))),
            }
        }
        self.all_stable_other(None)
    }
}
fn parse_state_v2(b:&[u8])->Result<StateV2,Code>{let s:StateV2=decode(b)?;if !s.valid(){return Err(INVALID_SCHEMA)}Ok(s)}
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct ChildV2{
    version:u16,#[serde(deserialize_with="h::named")]token:Token,
    #[serde(deserialize_with="h::named")]publication:Publication,role:ChildRole,
    #[serde(deserialize_with="h::named")]pair:PairStamp,#[serde(deserialize_with="header_v2")]header:Header,
    #[serde(deserialize_with="h::named")]snapshot:Snapshot,
    #[serde(deserialize_with="decode_relations")]relations:Vec<Relation>,
    #[serde(deserialize_with="h::named")]leaf_view:LeafViewV2,
}
impl ChildV2{
    fn valid(&self)->Result<(),Code>{
        if self.version!=V2||self.token!=self.publication.token||!progression(&self.publication,self.pair)||
            self.header.stamp!=self.pair.header{return Err(INVALID_SCHEMA)}
        match self.role{
            ChildRole::LoadStaged if self.pair!=self.publication.pair=>return Err(INVALID_SCHEMA),
            ChildRole::Staged|ChildRole::AdoptedAwaitAck if self.pair==self.publication.pair||self.leaf_view.kind!=PolicyKind::Interactive=>return Err(INVALID_SCHEMA),
            ChildRole::PreviousPassive if self.leaf_view.kind!=PolicyKind::Interactive=>return Err(INVALID_SCHEMA),
            _=>{}
        }
        // Passive v2 branches never mutate, so they keep initial current pair.
        if self.leaf_view.kind==PolicyKind::Passive&&self.pair!=self.publication.pair{return Err(INVALID_SCHEMA)}
        detached_v2(&self.token,&self.header,&self.snapshot,&self.relations,&self.leaf_view)
    }
}
fn parse_child_v2(b:&[u8])->Result<ChildV2,Code>{let v:ChildV2=decode(b)?;v.valid()?;Ok(v)}

#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct LeafChildV2{
    version:u16,#[serde(deserialize_with="h::named")]receipt:LeafReceiptV2,role:ChildRole,
    #[serde(deserialize_with="h::named")]pair:PairStamp,
    #[serde(deserialize_with="header_v2")]header:Header,#[serde(deserialize_with="h::named")]snapshot:Snapshot,
    #[serde(deserialize_with="decode_relations")]relations:Vec<Relation>,
    #[serde(deserialize_with="h::named")]leaf_view:LeafViewV2,
}
impl LeafChildV2{
    fn valid(&self)->Result<(),Code>{
        if self.version!=V2||!self.receipt.valid()||self.header.stamp!=self.pair.header||self.leaf_view.kind!=PolicyKind::Interactive{
            return Err(INVALID_SCHEMA)
        }
        let role=match self.role{
            ChildRole::PreviousPassive=>self.pair==self.receipt.expected,
            ChildRole::Staged|ChildRole::AdoptedAwaitAck=>self.receipt.committed_pair(self.pair),
            // Stable after external ACK is child_current, not leaf_child.
            _=>false,
        };
        if !role||matches!(self.role,ChildRole::Staged|ChildRole::AdoptedAwaitAck)&&
            !detached_action_result(&self.receipt,&self.header,&self.leaf_view){return Err(INVALID_SCHEMA)}
        detached_v2(&self.receipt.mount.token,&self.header,&self.snapshot,&self.relations,&self.leaf_view)
    }
}
fn parse_leaf_child_v2(b:&[u8])->Result<LeafChildV2,Code>{let v:LeafChildV2=decode(b)?;v.valid()?;Ok(v)}
#[derive(Clone,Debug,PartialEq,Eq,Deserialize,serde::Serialize)]
#[serde(deny_unknown_fields)]
pub(in crate::owner_header::detail_tree_model) struct LeafStateV2{
    pub(in crate::owner_header::detail_tree_model) version:u16,#[serde(deserialize_with="h::named")]pub(in crate::owner_header::detail_tree_model) receipt:LeafReceiptV2,
    #[serde(deserialize_with="super::super::nullable_named")]pub(in crate::owner_header::detail_tree_model) debt:Option<LeafDebtV2>,
    #[serde(deserialize_with="super::super::nullable_named")]pub(in crate::owner_header::detail_tree_model) terminal:Option<LeafTerminalV2>,
    #[serde(deserialize_with="super::super::nullable_named")]pub(in crate::owner_header::detail_tree_model) last_ack:Option<LeafTerminalV2>,
}
impl LeafStateV2{
    pub(in crate::owner_header::detail_tree_model) fn valid(&self)->bool{
        if self.version!=V2||!self.receipt.valid(){return false}
        match (&self.debt,&self.terminal,&self.last_ack){
            (Some(d),None,None)=>d.valid()&&d.receipt==self.receipt,
            (None,Some(t),None)|(None,None,Some(t))=>t.valid()&&t.receipt==self.receipt,
            _=>false,
        }
    }
}
fn parse_leaf_state_v2(b:&[u8])->Result<LeafStateV2,Code>{let v:LeafStateV2=decode(b)?;if !v.valid(){return Err(INVALID_SCHEMA)}Ok(v)}
/// Actual live readback echoes only captured owner-side witness/borrow
/// values. It is NOT independent source observation or Apply authorization.
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct LiveChildV2{
    version:u16,#[serde(deserialize_with="h::named")]token:Token,
    #[serde(deserialize_with="h::named")]publication:Publication,role:ChildRole,
    #[serde(deserialize_with="h::named")]pair:PairStamp,#[serde(deserialize_with="header_v2")]header:Header,
    #[serde(deserialize_with="h::named")]snapshot:Snapshot,
    #[serde(deserialize_with="decode_relations")]relations:Vec<Relation>,
    #[serde(deserialize_with="h::named")]leaf_view:LeafViewV2,
    #[serde(deserialize_with="h::named")]witness:ProviderWitness,
}
impl LiveChildV2{
    fn validate(self)->Result<(ChildV2,ProviderWitness),Code>{
        let Self{version,token,publication,role,pair,header,snapshot,relations,leaf_view,witness}=self;
        if !witness.valid()||!passive_header(&header)||!matches!(role,ChildRole::LoadStaged|ChildRole::Stable){return Err(INVALID_SCHEMA)}
        let child=ChildV2{version,token,publication,role,pair,header,snapshot,relations,leaf_view};
        child.valid()?;Ok((child,witness))
    }
}
fn parse_live_child(b:&[u8])->Result<(ChildV2,ProviderWitness),Code>{decode::<LiveChildV2>(b)?.validate()}

#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct LiveMountV2{
    #[serde(deserialize_with="h::named")]publication:Publication,
    #[serde(deserialize_with="h::named")]view:ViewV2,
    #[serde(deserialize_with="h::named")]witness:ProviderWitness,
}
fn mounts_live<'de,D:Deserializer<'de>>(d:D)->Result<Vec<LiveMountV2>,D::Error>{
    // Exact bounded allocation, directly named streaming into one Vec. No
    // temporary Vec<Object<LiveMountV2>> or hidden growth/reboxing. Empty
    // family makes no mount allocation. First excess rejects without reading
    // or allocating the excess named value, just as existing bounded_named.
    struct V;struct Excess;
    impl<'de> serde::de::DeserializeSeed<'de> for Excess{
        type Value=();
        fn deserialize<D:Deserializer<'de>>(self,_:D)->Result<(),D::Error>{Err(serde::de::Error::custom("sequence limit"))}
    }
    impl<'de> serde::de::Visitor<'de> for V{
        type Value=Vec<LiveMountV2>;
        fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("bounded named live mounts")}
        fn visit_seq<A:serde::de::SeqAccess<'de>>(self,mut a:A)->Result<Self::Value,A::Error>{
            let mut v=Vec::new();
            while v.len()<MAX_MOUNTS{
                let Some(Object(m))=a.next_element::<Object<LiveMountV2>>()?else{return Ok(v)};
                if v.is_empty(){
                    v.try_reserve_exact(MAX_MOUNTS).map_err(|_|serde::de::Error::custom("sequence limit: live mount capacity"))?;
                    if v.capacity()!=MAX_MOUNTS{return Err(serde::de::Error::custom("sequence limit: live mount capacity"))}
                }
                v.push(m)
            }
            let _=a.next_element_seed(Excess)?;Ok(v)
        }
    }
    d.deserialize_seq(V)
}
// Old decoded input capacity is retained while the exact-size converted
// output and witness Vecs are filled; moves do not duplicate the owned
// publication strings. Conservatively charge the whole input allocation
// per nonempty mount independent of sibling count, plus one output entry.
pub(in crate::owner_header::detail_tree_model) fn live_mount_decode_capacity()->usize{
    MAX_MOUNTS*std::mem::size_of::<LiveMountV2>()+std::mem::size_of::<MountV2>()+std::mem::size_of::<ProviderWitness>()
}
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct LiveStateV2{
    version:u16,#[serde(deserialize_with="h::named")]scope:Scope,
    #[serde(deserialize_with="h::named")]actual:PairStamp,enabled:bool,
    #[serde(deserialize_with="nullable_u64")]registry:Option<u64>,
    #[serde(deserialize_with="super::super::nullable_named")]debt:Option<DebtV2>,
    #[serde(deserialize_with="mounts_live")]mounted:Vec<LiveMountV2>,
    #[serde(deserialize_with="super::super::nullable_named")]terminal:Option<TerminalV2>,
    #[serde(deserialize_with="super::super::nullable_named")]last_ack:Option<TerminalV2>,
}
impl LiveStateV2{
    fn validate(self)->Result<(StateV2,Vec<ProviderWitness>),Code>{
        let Self{version,scope,actual,enabled,registry,debt,mounted,terminal,last_ack}=self;
        if mounted.iter().any(|m|!m.witness.valid())||
            debt.as_ref().and_then(|d|d.leaf.as_ref()).is_some_and(|d|!matches!(d.receipt.action.kind,ActionKind::Select|ActionKind::ClearSelection))||
            [&terminal,&last_ack].into_iter().flatten().filter_map(|t|t.leaf.as_ref()).any(|t|!matches!(t.receipt.action.kind,ActionKind::Select|ActionKind::ClearSelection)){
            return Err(INVALID_SCHEMA)
        }
        let n=mounted.len();let mut witnesses=Vec::new();let mut exact=Vec::new();
        if mounted.capacity()!=(if n==0{0}else{MAX_MOUNTS}){return Err(OUT_OF_RANGE)}
        witnesses.try_reserve_exact(n).map_err(|_|OUT_OF_RANGE)?;exact.try_reserve_exact(n).map_err(|_|OUT_OF_RANGE)?;
        if witnesses.capacity()!=n||exact.capacity()!=n{return Err(OUT_OF_RANGE)}
        for m in mounted{witnesses.push(m.witness);exact.push(MountV2{publication:m.publication,view:m.view});}
        let mounted=exact;
        let state=StateV2{version,scope,actual,enabled,registry,debt,mounted,terminal,last_ack};
        if !state.valid(){return Err(INVALID_SCHEMA)}Ok((state,witnesses))
    }
}
fn parse_live_state(b:&[u8])->Result<(StateV2,Vec<ProviderWitness>),Code>{decode::<LiveStateV2>(b)?.validate()}

#[cfg(test)]
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
struct LiveLeafStateV2{
    version:u16,#[serde(deserialize_with="h::named")]receipt:LeafReceiptV2,
    #[serde(deserialize_with="super::super::nullable_named")]debt:Option<LeafDebtV2>,
    #[serde(deserialize_with="super::super::nullable_named")]terminal:Option<LeafTerminalV2>,
    #[serde(deserialize_with="super::super::nullable_named")]last_ack:Option<LeafTerminalV2>,
    #[serde(deserialize_with="h::named")]witness:ProviderWitness,
    // Required field, JSON null means positively no accepted borrow; Unknown
    // may have retained last-known value but never proves a disposition.
    #[serde(deserialize_with="nullable_u64")]borrow:Option<u64>,
}
#[cfg(test)]
impl LiveLeafStateV2{
    fn validate(self)->Result<(LeafStateV2,ProviderWitness,Option<u64>),Code>{
        let Self{version,receipt,debt,terminal,last_ack,witness,borrow}=self;
        if !witness.valid()||borrow==Some(0)||!matches!(receipt.action.kind,ActionKind::Select|ActionKind::ClearSelection){return Err(INVALID_SCHEMA)}
        let state=LeafStateV2{version,receipt,debt,terminal,last_ack};
        if !state.valid(){return Err(INVALID_SCHEMA)}
        let role=if let Some(d)=state.debt.as_ref(){match d.phase{
            LeafPhase::Issued|LeafPhase::Delivered=>borrow.is_none(),
            LeafPhase::Borrowed|LeafPhase::Returned|LeafPhase::Staged=>borrow.is_some(),
            LeafPhase::Uncertain=>borrow.is_some()||(!d.returned&&d.effect.is_none()),
        }}else if let Some(t)=state.terminal.as_ref().or(state.last_ack.as_ref()){
            (t.outcome==Outcome::Cancelled)==borrow.is_none()
        }else{false};
        if !role{return Err(INVALID_SCHEMA)}Ok((state,witness,borrow))
    }
}
#[cfg(test)]
fn parse_live_leaf_state(b:&[u8])->Result<(LeafStateV2,ProviderWitness,Option<u64>),Code>{decode::<LiveLeafStateV2>(b)?.validate()}
/// Actor must compare every readback field against its actual retained
/// custody. Readback alone must never authorize a second owner source effect.
#[cfg(test)]
pub(in crate::owner_header::detail_tree_model) fn verify_live_leaf_state(b:&[u8],r:&LeafReceiptV2,
    debt:Option<(LeafPhase,Option<Effect>,bool)>,terminal:Option<(Outcome,PairStamp)>,last_ack:Option<(Outcome,PairStamp)>,
    expected_witness:ProviderWitness,expected_borrow:Option<u64>)->Result<(),Code>{
    let(v,w,borrow)=parse_live_leaf_state(b)?;
    if w!=expected_witness||borrow!=expected_borrow||v.receipt!=*r||
        v.debt.as_ref().map(|d|(d.phase,d.effect,d.returned))!=debt||
        v.terminal.as_ref().map(|t|(t.outcome,t.actual))!=terminal||
        v.last_ack.as_ref().map(|t|(t.outcome,t.actual))!=last_ack{return Err(crate::STALE)}
    Ok(())
}
// Internal response-only exact verifier. The raw tape is already bounded
// and emitted from actual captured custody. Each strict named typed field is
// checked against the SAME immutable retained receipt and dropped before
// reading the next field. Thus no second decoded full receipt allocation
// coexists. Existing full parser is retained as independent parity oracle;
// external request parser and portable consumer are untouched.
pub(in crate::owner_header::detail_tree_model) fn verify_live_leaf_state_exact(b:&[u8],r:&LeafReceiptV2,
    debt:Option<(LeafPhase,Option<Effect>,bool)>,terminal:Option<(Outcome,PairStamp)>,last_ack:Option<(Outcome,PairStamp)>,
    witness:ProviderWitness,borrow:Option<u64>)->Result<(),Code>{
    if b.is_empty()||b.len()>crate::MAX_INPUT_BYTES||b.len()>super::super::CONTROL_CHARGE{return Err(OUT_OF_RANGE)}
    if !r.valid()||!witness.valid()||borrow==Some(0)||!matches!(r.action.kind,ActionKind::Select|ActionKind::ClearSelection){return Err(INVALID_SCHEMA)}
    let role=match (debt,terminal,last_ack){
        (Some((phase,effect,returned)),None,None)=>match phase{
            LeafPhase::Issued|LeafPhase::Delivered=>borrow.is_none(),
            LeafPhase::Borrowed|LeafPhase::Returned|LeafPhase::Staged=>borrow.is_some(),
            LeafPhase::Uncertain=>borrow.is_some()||(!returned&&effect.is_none()),
        },
        (None,Some((outcome,_)),None)|(None,None,Some((outcome,_)))=>(outcome==Outcome::Cancelled)==borrow.is_none(),
        _=>false,
    };
    if !role{return Err(INVALID_SCHEMA)}
    struct V<'a>{r:&'a LeafReceiptV2,debt:Option<(LeafPhase,Option<Effect>,bool)>,
        terminal:Option<(Outcome,PairStamp)>,last_ack:Option<(Outcome,PairStamp)>,
        witness:ProviderWitness,borrow:Option<u64>}
    impl<'de> serde::de::Visitor<'de> for V<'_>{
        type Value=bool;
        fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("exact named live leaf state")}
        fn visit_map<A:serde::de::MapAccess<'de>>(self,mut a:A)->Result<bool,A::Error>{
            let mut seen=0u8;let mut exact=true;
            while let Some(key)=a.next_key::<String>()?{
                let bit=match key.as_str(){"version"=>1,"receipt"=>2,"debt"=>4,"terminal"=>8,"last_ack"=>16,"witness"=>32,"borrow"=>64,
                    _=>return Err(serde::de::Error::custom("unknown live leaf field"))};
                if seen&bit!=0{return Err(serde::de::Error::custom("duplicate live leaf field"))}
                seen|=bit;
                // Scoped match arms ensure each owned deserialization ends
                // before requesting any later member. Equality to retained r
                // establishes the original top/nested full receipt equality.
                let matches=match bit{
                    1=>a.next_value::<u16>()?==V2,
                    2=>{
                        let Object(x)=a.next_value::<Object<LeafReceiptV2>>()?;
                        if !x.valid(){return Err(serde::de::Error::custom("invalid live leaf receipt"))}
                        &x==self.r
                    },
                    4=>match a.next_value::<Option<Object<LeafDebtV2>>>()?{
                        None=>self.debt.is_none(),
                        Some(Object(x))=>{
                            if !x.valid(){return Err(serde::de::Error::custom("invalid live leaf debt"))}
                            &x.receipt==self.r&&Some((x.phase,x.effect,x.returned))==self.debt
                        }
                    },
                    8|16=>{
                        let expect=if bit==8{self.terminal}else{self.last_ack};
                        match a.next_value::<Option<Object<LeafTerminalV2>>>()?{
                            None=>expect.is_none(),
                            Some(Object(x))=>{
                                if !x.valid(){return Err(serde::de::Error::custom("invalid live leaf terminal"))}
                                &x.receipt==self.r&&Some((x.outcome,x.actual))==expect
                            }
                        }
                    },
                    32=>{
                        let Object(x)=a.next_value::<Object<ProviderWitness>>()?;
                        if !x.valid(){return Err(serde::de::Error::custom("invalid live leaf witness"))}
                        x==self.witness
                    },
                    64=>{
                        let x=a.next_value::<Option<u64>>()?;
                        if x==Some(0){return Err(serde::de::Error::custom("invalid live leaf borrow"))}
                        x==self.borrow
                    },
                    _=>return Err(serde::de::Error::custom("invalid live leaf member")),
                };
                exact &= matches;
            }
            if seen!=127{return Err(serde::de::Error::custom("missing live leaf field"))}
            Ok(exact)
        }
    }
    let mut d=serde_json::Deserializer::from_slice(b);
    let exact=Deserializer::deserialize_map(&mut d,V{r,debt,terminal,last_ack,witness,borrow}).map_err(error)?;
    d.end().map_err(error)?;
    if !exact{return Err(crate::STALE)}Ok(())
}
pub(in crate::owner_header::detail_tree_model) fn verify_live_child(b:&[u8],m:&Publication,p:PairStamp,role:&str,expected_witness:ProviderWitness)->Result<(),Code>{
    let(v,w)=parse_live_child(b)?;
    let ok=matches!((role,v.role),("load_staged",ChildRole::LoadStaged)|("stable",ChildRole::Stable));
    if !ok||w!=expected_witness||v.publication!=*m||v.token!=m.token||v.pair!=p{return Err(crate::STALE)}
    Ok(())
}
#[derive(Clone,Copy)]
pub(in crate::owner_header::detail_tree_model) enum FamilyDebtProof<'a>{
    Read(&'a Token,&'a str,bool,Option<&'a Publication>),
    Leaf(&'a LeafReceiptV2,LeafPhase,Option<Effect>,bool),
}
#[derive(Clone,Copy)]
pub(in crate::owner_header::detail_tree_model) enum FamilyTermProof<'a>{
    Read(&'a Terminal),Leaf(&'a LeafReceiptV2,Outcome,PairStamp),
}
fn debt_matches(v:Option<&DebtV2>,p:Option<FamilyDebtProof<'_>>)->bool{match(v,p){
    (None,None)=>true,
    (Some(v),Some(FamilyDebtProof::Read(token,phase,cancel,publication)))=>v.read.as_ref().is_some_and(|r|{
        let name=match r.phase{Phase::Issued=>"issued",Phase::Delivered=>"delivered",Phase::Borrowed=>"borrowed",Phase::Returned=>"returned",Phase::Staged=>"staged"};
        &r.token==token&&name==phase&&r.cancel==cancel&&r.publication.as_ref()==publication
    })&&v.leaf.is_none(),
    (Some(v),Some(FamilyDebtProof::Leaf(receipt,phase,effect,returned)))=>v.leaf.as_ref().is_some_and(|r|&r.receipt==receipt&&r.phase==phase&&r.effect==effect&&r.returned==returned)&&v.read.is_none(),
    _=>false,
}}
fn terminal_matches(v:Option<&TerminalV2>,p:Option<FamilyTermProof<'_>>)->bool{match(v,p){
    (None,None)=>true,
    (Some(v),Some(FamilyTermProof::Read(t)))=>v.read.as_ref()==Some(t)&&v.leaf.is_none(),
    (Some(v),Some(FamilyTermProof::Leaf(r,o,p)))=>v.leaf.as_ref().is_some_and(|t|&t.receipt==r&&t.outcome==o&&t.actual==p)&&v.read.is_none(),
    _=>false,
}}
pub(in crate::owner_header::detail_tree_model) fn verify_live_family_state(b:&[u8],scope:&Scope,actual:PairStamp,registry:Option<u64>,
    expected:&[(&Publication,&str,Option<PairStamp>,Option<PairStamp>,Option<PairStamp>,ProviderWitness)],
    debt:Option<FamilyDebtProof<'_>>,terminal:Option<FamilyTermProof<'_>>,last_ack:Option<FamilyTermProof<'_>>)->Result<(),Code>{
    let(s,witnesses)=parse_live_state(b)?;
    if s.scope!=*scope||s.actual!=actual||s.registry!=registry||s.mounted.len()!=expected.len()||witnesses.len()!=expected.len()||
        !debt_matches(s.debt.as_ref(),debt)||!terminal_matches(s.terminal.as_ref(),terminal)||!terminal_matches(s.last_ack.as_ref(),last_ack){return Err(crate::STALE)}
    for((m,w),(publication,role,a,p,n,capture))in s.mounted.iter().zip(witnesses).zip(expected){
        let exact_role=matches!((*role,m.view.role),("stable",ViewRole::Stable)|("previous_passive",ViewRole::PreviousPassive)|
            ("staged",ViewRole::Staged)|("adopted_await_ack",ViewRole::AdoptedAwaitAck));
        if !exact_role||&m.publication!=*publication||m.view.actual!=*a||m.view.previous!=*p||m.view.candidate!=*n||w!=*capture{return Err(crate::STALE)}
    }
    Ok(())
}


// Only the active, already-emitted exact family response uses this verifier.
// The old owned full parser remains the independent passive/read oracle.
pub(in crate::owner_header::detail_tree_model) type ExpectedMount<'a>=(&'a Publication,&'a str,Option<PairStamp>,Option<PairStamp>,Option<PairStamp>,ProviderWitness);
struct ActiveFamily<'a>{
    scope:&'a Scope,actual:&'a PairStamp,registry:Option<u64>,mounted:&'a [ExpectedMount<'a>],
    debt:&'a Option<FamilyDebtProof<'a>>,terminal:&'a Option<FamilyTermProof<'a>>,last_ack:&'a Option<FamilyTermProof<'a>>,
}
fn active_term_identity<'a>(p:&FamilyTermProof<'a>)->Option<(&'a Scope,u64,u64,u64)>{
    match p{
        FamilyTermProof::Read(t) if read_terminal_valid(t)=>{let t=*t;Some((&t.token.root,t.token.registry,t.serial,terminal_floor(t)))},
        FamilyTermProof::Leaf(r,o,a) if r.valid()&&matches!(r.action.kind,ActionKind::Select|ActionKind::ClearSelection)&&
            (match o{Outcome::Committed=>r.committed_pair(*a),Outcome::Rejected|Outcome::Cancelled=>*a==r.expected})=>{
            let r=*r;Some((&r.root,r.registry,r.serial,r.serial))},
        _=>None,
    }
}
impl ActiveFamily<'_>{
    // The visitor has checked all typed member validity and equality first.
    // This separately checks the original cross-field StateV2::valid rules
    // on borrowed exact values, without retaining another decoded member.
    // Current read debt/terminal are outside this active-only route.
    fn relational_valid(&self)->bool{
        let Some(reg)=self.registry else{return false};
        if !root_pair(self.scope,*self.actual)||reg<=self.scope.lease||self.mounted.len()>MAX_MOUNTS{return false}
        let (r,phase,term)=match(self.debt.as_ref(),self.terminal.as_ref()){
            (Some(FamilyDebtProof::Leaf(r,p,_,_)),None)=>(*r,Some(*p),None),
            (None,Some(FamilyTermProof::Leaf(r,o,a)))=>(*r,None,Some((*o,*a))),
            _=>return false,
        };
        if !r.valid()||!matches!(r.action.kind,ActionKind::Select|ActionKind::ClearSelection)||
            r.root!=*self.scope||r.registry!=reg{return false}
        let ack=self.last_ack.as_ref();
        let ack_id=match ack{
            Some(p)=>{let Some((root,ar,serial,floor))=active_term_identity(p)else{return false};
                if root!=self.scope||ar>reg||ar<reg&&floor>=reg{return false}Some((ar,serial,floor))},
            None=>None,
        };
        let stable=|m:&ExpectedMount<'_>|m.1=="stable"&&m.2.is_some();
        for (i,m) in self.mounted.iter().enumerate(){
            let p=m.0;let t=&p.token;
            if !publication_valid(p)||!token_valid(t)||t.root!=*self.scope||t.registry!=reg||!m.5.valid()||
                !match &t.parent{
                    Parent::Root(s)=>s==self.scope&&t.parent_pair==*self.actual,
                    Parent::Branch(s)=>self.mounted[..i].iter().any(|x|x.0.scope==*s&&stable(x)&&x.2==Some(t.parent_pair)),
                }||self.mounted[..i].iter().any(|x|x.0.scope.lease==p.scope.lease||x.0.scope.source_incarnation==p.scope.source_incarnation||x.0.scope.path==p.scope.path){return false}
            // Same-publication older positive leaf ACK actual floor.
            let Some(q)=m.2.or(m.3)else{return false};
            if let Some(FamilyTermProof::Leaf(old,_,a))=ack{if old.mount==*p&&!pair_progress_from(*a,q){return false}}
            if i>0{let prev=self.mounted[i-1].0;
                if prev.serial>=t.nonce||prev.scope.source_incarnation>=p.scope.source_incarnation{return false}}
        }
        // Active current is a leaf, never the unacked Mounted/Collapsed
        // exceptions: every mounted publication has a positive older ACK.
        if self.mounted.iter().map(|m|m.0.serial).max().is_some_and(|need|ack_id.is_none_or(|(ar,_,floor)|ar!=reg||floor<need)){return false}
        if let Some((ar,serial,floor))=ack_id{
            if ar==reg&&self.mounted.iter().any(|m|{
                let p=m.0;let collision=[p.token.nonce,p.serial].iter().any(|n|*n==serial||*n==floor);
                collision&&!matches!(ack,Some(FamilyTermProof::Read(t))if t.kind==TerminalKind::Mounted&&t.publication.as_ref()==Some(p))
            }){return false}
            if floor>=r.serial{return false}
        }
        if self.mounted.iter().any(|m|m.0.serial>=r.serial||m.0.scope.under(&r.branch))||
            self.mounted.iter().any(|m|m.0.scope!=r.branch&&!stable(m)){return false}
        let Some(m)=self.mounted.iter().find(|m|*m.0==r.mount&&m.0.scope==r.branch)else{return false};
        match (phase,term){
            (Some(LeafPhase::Issued|LeafPhase::Delivered|LeafPhase::Borrowed|LeafPhase::Returned),None)=>m.1=="previous_passive"&&m.3==Some(r.expected),
            (Some(LeafPhase::Staged),None)=>m.1=="staged"&&m.3==Some(r.expected)&&m.4.is_some_and(|p|r.committed_pair(p)),
            (None,Some((Outcome::Committed,a)))=>r.committed_pair(a)&&m.1=="adopted_await_ack"&&m.2==Some(a),
            (None,Some((Outcome::Rejected|Outcome::Cancelled,a)))=>a==r.expected&&stable(m)&&m.2==Some(r.expected),
            _=>false,
        }
    }
}
#[derive(Clone,Copy,Deserialize)]
#[serde(field_identifier,rename_all="snake_case")]
enum ActiveFamilyField{Version,Scope,Actual,Enabled,Registry,Mounted,Debt,Terminal,LastAck}
struct ExactMounts<'a>(&'a [ExpectedMount<'a>]);
struct MountExcess;
impl<'de> serde::de::DeserializeSeed<'de> for MountExcess{
    type Value=();
    fn deserialize<D:Deserializer<'de>>(self,_:D)->Result<(),D::Error>{Err(serde::de::Error::custom("sequence limit: exact live mounts"))}
}
impl<'de> serde::de::DeserializeSeed<'de> for ExactMounts<'_>{
    type Value=bool;
    fn deserialize<D:Deserializer<'de>>(self,d:D)->Result<bool,D::Error>{d.deserialize_seq(self)}
}
impl<'de> serde::de::Visitor<'de> for ExactMounts<'_>{
    type Value=bool;
    fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("exact named live mount array")}
    fn visit_seq<A:serde::de::SeqAccess<'de>>(self,mut a:A)->Result<bool,A::Error>{
        if self.0.len()>MAX_MOUNTS{return Err(serde::de::Error::custom("sequence limit: exact live mounts"))}
        let mut exact=true;
        for (publication,role,p,q,n,capture) in self.0{
            let Some(Object(m))=a.next_element::<Object<LiveMountV2>>()?else{return Ok(false)};
            if !m.witness.valid()||!m.view.valid(&m.publication){return Err(serde::de::Error::custom("invalid live mount"))}
            let exact_role=matches!((*role,m.view.role),("stable",ViewRole::Stable)|("previous_passive",ViewRole::PreviousPassive)|
                ("staged",ViewRole::Staged)|("adopted_await_ack",ViewRole::AdoptedAwaitAck));
            exact &= exact_role&&&m.publication==*publication&&m.view.actual==*p&&m.view.previous==*q&&m.view.candidate==*n&&m.witness==*capture;
            // m is dropped here before the next named mount. Existing mount
            // control/scratch reservation remains held through whole parse.
        }
        let _=a.next_element_seed(MountExcess)?;Ok(exact)
    }
}
// Active internal exact identity proof. The expected objects are already
// captured, immutable actor values. Each named field is independently
// decoded with the original typed leaf reader or the same nested seed;
// never deserialize a second whole Receipt, Token, Publication or term.
#[derive(Clone,Copy,Deserialize)]
#[serde(field_identifier,rename_all="snake_case")]
#[repr(u8)]
enum IdentityField{Root,Registry,Path,Lease,SourceIncarnation,Serial,Token,Scope,Pair,Nonce,Parent,ParentPair,RelationRevision,Kind,Branch,Mount,Expected,Action,Receipt,Phase,Effect,Returned,Outcome,Actual,Publication,Read,Leaf,Version,Op,DetailTree,Terminal}
impl IdentityField{fn mask(self)->u32{1u32<<(self as u8)}}
// All variants are references, not an owning typed receipt/terminal.
enum IdentitySeed<'a>{Branch(&'a BranchScope),Token(&'a Token),Parent(&'a Parent),Publication(&'a Publication),Receipt(&'a LeafReceiptV2),
    DebtUnion(&'a FamilyDebtProof<'a>),LeafDebt(&'a FamilyDebtProof<'a>),TermUnion(&'a FamilyTermProof<'a>),LeafTerm(&'a FamilyTermProof<'a>),ReadTerm(&'a Terminal),
    AckEnvelope(&'a FamilyTermProof<'a>),AckFields(&'a FamilyTermProof<'a>)}
fn exact_named_leaf<'de,A,T>(a:&mut A,expected:&T)->Result<bool,A::Error>where A:serde::de::MapAccess<'de>,T:Deserialize<'de>+PartialEq{
    let Object(x)=a.next_value::<Object<T>>()?;Ok(&x==expected)
}
struct IdentityPathExcess;
impl<'de> serde::de::DeserializeSeed<'de> for IdentityPathExcess{
    type Value=();
    fn deserialize<D:Deserializer<'de>>(self,_:D)->Result<(),D::Error>{Err(serde::de::Error::custom("sequence limit: exact identity path"))}
}
struct IdentityPath<'a>(&'a [h::Occurrence]);
impl<'de> serde::de::DeserializeSeed<'de> for IdentityPath<'_>{
    type Value=bool;
    fn deserialize<D:Deserializer<'de>>(self,d:D)->Result<bool,D::Error>{d.deserialize_seq(self)}
}
impl<'de> serde::de::Visitor<'de> for IdentityPath<'_>{
    type Value=bool;
    fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("exact bounded detail path")}
    fn visit_seq<A:serde::de::SeqAccess<'de>>(self,mut a:A)->Result<bool,A::Error>{
        #[cfg(test)]assert_eq!(std::mem::size_of_val(&a),std::mem::size_of::<(&mut u8,bool)>());
        if self.0.len()>MAX_DEPTH{return Err(serde::de::Error::custom("sequence limit: exact identity path"))}
        let mut exact=true;
        for p in self.0{let Some(Object(x))=a.next_element::<Object<h::Occurrence>>()?else{return Ok(false)};exact &= &x==p;}
        let _=a.next_element_seed(IdentityPathExcess)?;Ok(exact)
    }
}
struct NullableIdentity<'a>(Option<IdentitySeed<'a>>);
impl<'de> serde::de::DeserializeSeed<'de> for NullableIdentity<'_>{
    type Value=bool;
    fn deserialize<D:Deserializer<'de>>(self,d:D)->Result<bool,D::Error>{d.deserialize_option(self)}
}
impl<'de> serde::de::Visitor<'de> for NullableIdentity<'_>{
    type Value=bool;
    fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("required nullable named identity")}
    fn visit_none<E:serde::de::Error>(self)->Result<bool,E>{Ok(self.0.is_none())}
    fn visit_unit<E:serde::de::Error>(self)->Result<bool,E>{Ok(self.0.is_none())}
    fn visit_some<D:Deserializer<'de>>(self,d:D)->Result<bool,D::Error>{
        #[cfg(test)]assert_eq!(std::mem::size_of_val(&d),std::mem::size_of::<usize>());
        let Some(s)=self.0 else{return Err(serde::de::Error::custom("unexpected non-null identity"))};
        serde::de::DeserializeSeed::deserialize(s,d)
    }
}
impl IdentitySeed<'_>{
    fn mask(&self)->u32{
        use IdentityField as F;
        let fields:&[F]=match self{
            Self::Branch(_)=>&[F::Root,F::Registry,F::Path,F::Lease,F::SourceIncarnation],
            Self::Token(_)=>&[F::Root,F::Registry,F::Nonce,F::Parent,F::ParentPair,F::Path,F::RelationRevision],
            Self::Parent(_)=>&[F::Kind,F::Scope],Self::Publication(_)=>&[F::Serial,F::Token,F::Scope,F::Pair],
            Self::Receipt(_)=>&[F::Serial,F::Root,F::Registry,F::Branch,F::Mount,F::Expected,F::Action],
            Self::DebtUnion(FamilyDebtProof::Leaf(..))=>&[F::Kind,F::Leaf],Self::DebtUnion(_)=>&[],
            Self::LeafDebt(FamilyDebtProof::Leaf(..))=>&[F::Receipt,F::Phase,F::Effect,F::Returned],Self::LeafDebt(_)=>&[],
            Self::TermUnion(FamilyTermProof::Leaf(..))=>&[F::Kind,F::Leaf],Self::TermUnion(FamilyTermProof::Read(_))=>&[F::Kind,F::Read],
            Self::LeafTerm(FamilyTermProof::Leaf(..))=>&[F::Receipt,F::Outcome,F::Actual],Self::LeafTerm(_)=>&[],
            Self::ReadTerm(_)=>&[F::Serial,F::Token,F::Kind,F::Publication,F::Actual],
            Self::AckEnvelope(FamilyTermProof::Leaf(..))=>&[F::Op,F::DetailTree],Self::AckEnvelope(_)=>&[],
            Self::AckFields(FamilyTermProof::Leaf(..))=>&[F::Version,F::Kind,F::Terminal],Self::AckFields(_)=>&[],
        };fields.iter().fold(0,|n,f|n|f.mask())
    }
    fn field<'de,A:serde::de::MapAccess<'de>>(&self,k:IdentityField,a:&mut A)->Result<bool,A::Error>{
        use IdentityField as F;
        match (self,k){
            (Self::Branch(p),F::Root)=>exact_named_leaf(a,&p.root),
            (Self::Branch(p),F::Registry)=>Ok(a.next_value::<u64>()?==p.registry),
            (Self::Branch(p),F::Path)=>a.next_value_seed(IdentityPath(&p.path)),
            (Self::Branch(p),F::Lease)=>Ok(a.next_value::<u64>()?==p.lease),
            (Self::Branch(p),F::SourceIncarnation)=>Ok(a.next_value::<u64>()?==p.source_incarnation),
            (Self::Token(p),F::Root)=>exact_named_leaf(a,&p.root),
            (Self::Token(p),F::Registry)=>Ok(a.next_value::<u64>()?==p.registry),
            (Self::Token(p),F::Nonce)=>Ok(a.next_value::<u64>()?==p.nonce),
            (Self::Token(p),F::Parent)=>a.next_value_seed(IdentitySeed::Parent(&p.parent)),
            (Self::Token(p),F::ParentPair)=>exact_named_leaf(a,&p.parent_pair),
            (Self::Token(p),F::Path)=>a.next_value_seed(IdentityPath(&p.path)),
            (Self::Token(p),F::RelationRevision)=>Ok(a.next_value::<u64>()?==p.relation_revision),
            (Self::Parent(Parent::Root(_)),F::Kind)=>Ok(a.next_value::<String>()?=="root"),
            (Self::Parent(Parent::Branch(_)),F::Kind)=>Ok(a.next_value::<String>()?=="branch"),
            (Self::Parent(Parent::Root(p)),F::Scope)=>exact_named_leaf(a,p),
            (Self::Parent(Parent::Branch(p)),F::Scope)=>a.next_value_seed(IdentitySeed::Branch(p)),
            (Self::Publication(p),F::Serial)=>Ok(a.next_value::<u64>()?==p.serial),
            (Self::Publication(p),F::Token)=>a.next_value_seed(IdentitySeed::Token(&p.token)),
            (Self::Publication(p),F::Scope)=>a.next_value_seed(IdentitySeed::Branch(&p.scope)),
            (Self::Publication(p),F::Pair)=>exact_named_leaf(a,&p.pair),
            (Self::Receipt(p),F::Serial)=>Ok(a.next_value::<u64>()?==p.serial),
            (Self::Receipt(p),F::Root)=>exact_named_leaf(a,&p.root),
            (Self::Receipt(p),F::Registry)=>Ok(a.next_value::<u64>()?==p.registry),
            (Self::Receipt(p),F::Branch)=>a.next_value_seed(IdentitySeed::Branch(&p.branch)),
            (Self::Receipt(p),F::Mount)=>a.next_value_seed(IdentitySeed::Publication(&p.mount)),
            (Self::Receipt(p),F::Expected)=>exact_named_leaf(a,&p.expected),
            (Self::Receipt(p),F::Action)=>exact_named_leaf(a,&p.action),
            (Self::DebtUnion(FamilyDebtProof::Leaf(..)),F::Kind)=>Ok(a.next_value::<UnionKind>()?==UnionKind::Leaf),
            (Self::DebtUnion(p@FamilyDebtProof::Leaf(..)),F::Leaf)=>a.next_value_seed(IdentitySeed::LeafDebt(p)),
            (Self::LeafDebt(FamilyDebtProof::Leaf(r,_,_,_)),F::Receipt)=>a.next_value_seed(IdentitySeed::Receipt(r)),
            (Self::LeafDebt(FamilyDebtProof::Leaf(_,p,_,_)),F::Phase)=>Ok(a.next_value::<LeafPhase>()?==*p),
            (Self::LeafDebt(FamilyDebtProof::Leaf(_,_,e,_)),F::Effect)=>Ok(a.next_value::<Option<Effect>>()?==*e),
            (Self::LeafDebt(FamilyDebtProof::Leaf(_,_,_,r)),F::Returned)=>Ok(a.next_value::<bool>()?==*r),
            (Self::TermUnion(FamilyTermProof::Leaf(..)),F::Kind)=>Ok(a.next_value::<UnionKind>()?==UnionKind::Leaf),
            (Self::TermUnion(FamilyTermProof::Read(_)),F::Kind)=>Ok(a.next_value::<UnionKind>()?==UnionKind::Read),
            (Self::TermUnion(p@FamilyTermProof::Leaf(..)),F::Leaf)=>a.next_value_seed(IdentitySeed::LeafTerm(p)),
            (Self::TermUnion(FamilyTermProof::Read(p)),F::Read)=>a.next_value_seed(IdentitySeed::ReadTerm(p)),
            (Self::LeafTerm(FamilyTermProof::Leaf(r,_,_)),F::Receipt)=>a.next_value_seed(IdentitySeed::Receipt(r)),
            (Self::LeafTerm(FamilyTermProof::Leaf(_,o,_)),F::Outcome)=>Ok(a.next_value::<Outcome>()?==*o),
            (Self::LeafTerm(FamilyTermProof::Leaf(_,_,p)),F::Actual)=>exact_named_leaf(a,p),
            (Self::ReadTerm(p),F::Serial)=>Ok(a.next_value::<u64>()?==p.serial),
            (Self::ReadTerm(p),F::Token)=>a.next_value_seed(IdentitySeed::Token(&p.token)),
            (Self::ReadTerm(p),F::Kind)=>Ok(a.next_value::<TerminalKind>()?==p.kind),
            (Self::ReadTerm(p),F::Publication)=>a.next_value_seed(NullableIdentity(p.publication.as_ref().map(IdentitySeed::Publication))),
            (Self::ReadTerm(p),F::Actual)=>Ok(a.next_value::<Option<Object<PairStamp>>>()?.map(|Object(x)|x)==p.actual),
            (Self::AckEnvelope(_),F::Op)=>Ok(a.next_value::<String>()?=="detail_tree"),
            (Self::AckEnvelope(p),F::DetailTree)=>a.next_value_seed(IdentitySeed::AckFields(p)),
            (Self::AckFields(_),F::Version)=>Ok(a.next_value::<u16>()?==V2),
            (Self::AckFields(_),F::Kind)=>Ok(a.next_value::<RequestKind>()?==RequestKind::Ack),
            (Self::AckFields(p),F::Terminal)=>a.next_value_seed(IdentitySeed::TermUnion(p)),
            _=>Err(serde::de::Error::custom("unexpected identity field")),
        }
    }
}
impl<'de> serde::de::DeserializeSeed<'de> for IdentitySeed<'_>{
    type Value=bool;
    fn deserialize<D:Deserializer<'de>>(self,d:D)->Result<bool,D::Error>{d.deserialize_map(self)}
}
impl<'de> serde::de::Visitor<'de> for IdentitySeed<'_>{
    type Value=bool;
    fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("exact named detail identity")}
    fn visit_map<A:serde::de::MapAccess<'de>>(self,mut a:A)->Result<bool,A::Error>{
        #[cfg(test)]assert_eq!(std::mem::size_of_val(&a),std::mem::size_of::<(&mut u8,bool)>());
        let mask=self.mask();if mask==0{return Err(serde::de::Error::custom("invalid expected identity arm"))}
        let mut seen=0u32;let mut exact=true;
        while let Some(k)=a.next_key::<IdentityField>()?{
            let bit=k.mask();if mask&bit==0||seen&bit!=0{return Err(serde::de::Error::custom("unexpected or duplicate identity field"))}seen|=bit;
            exact &= self.field(k,&mut a)?;
        }
        if seen!=mask{return Err(serde::de::Error::custom("missing identity field"))}Ok(exact)
    }
}
fn active_debt_valid(p:&FamilyDebtProof<'_>)->bool{match p{
    FamilyDebtProof::Leaf(r,p,e,returned)=>r.valid()&&matches!(r.action.kind,ActionKind::Select|ActionKind::ClearSelection)&&match p{
        LeafPhase::Issued|LeafPhase::Delivered=>e.is_none()&&!*returned,
        LeafPhase::Borrowed=>!*returned&&*e!=Some(Effect::Unknown),
        LeafPhase::Returned=>*returned&&matches!(e,Some(Effect::Committed|Effect::NotApplied|Effect::Rejected)),
        LeafPhase::Staged=>*returned&&*e==Some(Effect::Committed),
        LeafPhase::Uncertain=>true, // full family relational proof separately denies
    },_=>false,
}}
pub(in crate::owner_header::detail_tree_model) fn verify_core_ack_active(b:&[u8],t:&LeafTerminalV2)->Result<(),Code>{
    if b.is_empty()||b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    let expected=FamilyTermProof::Leaf(&t.receipt,t.outcome,t.actual);
    if active_term_identity(&expected).is_none(){return Err(INVALID_SCHEMA)}
    let mut d=serde_json::Deserializer::from_slice(b);
    let exact=serde::de::DeserializeSeed::deserialize(IdentitySeed::AckEnvelope(&expected),&mut d).map_err(error)?;
    d.end().map_err(error)?;if !exact{return Err(crate::STALE)}Ok(())
}
// Canonical logical control convention shared by all actual/forecast seeds.
// Meter invokes the root core's same bounded serialized counter, never a Vec.
pub(in crate::owner_header::detail_tree_model) trait IdentityMeasure{
    fn measure<T:serde::Serialize>(&mut self,value:&T)->Result<usize,Code>;
}
#[derive(Clone,Copy,Default)]
pub(in crate::owner_header::detail_tree_model) struct IdentityPeak{
    pub(in crate::owner_header::detail_tree_model) member:usize,
    pub(in crate::owner_header::detail_tree_model) descriptor:usize,
}
impl IdentityPeak{
    pub(in crate::owner_header::detail_tree_model) fn merge(self,other:Self)->Self{Self{member:self.member.max(other.member),descriptor:self.descriptor.max(other.descriptor)}}
    fn with_descriptor(self,bytes:usize)->Result<Self,Code>{Ok(Self{member:self.member,descriptor:self.descriptor.checked_add(bytes).ok_or(OUT_OF_RANGE)?})}
}
fn identity_leaf<M:IdentityMeasure,T:serde::Serialize>(m:&mut M,v:&T)->Result<IdentityPeak,Code>{
    // Whole actually decoded typed leaf, not just a nested string. Fixed
    // value/expected-reference descriptor additionally charged, same raw and
    // lexical scratch as original. A named Object wrapper has one T field.
    Ok(IdentityPeak{member:m.measure(v)?,descriptor:std::mem::size_of::<T>()+std::mem::size_of::<&T>()+std::mem::size_of::<usize>()})
}
fn identity_enum<M:IdentityMeasure,T:serde::Serialize>(m:&mut M,v:&T)->Result<IdentityPeak,Code>{
    // Original string-only enum deserializer may retain a transient String
    // before returning the scalar enum; same lexical scratch stays charged.
    identity_leaf(m,v)?.with_descriptor(std::mem::size_of::<String>())
}
fn identity_path_peak<M:IdentityMeasure>(m:&mut M,p:&[h::Occurrence])->Result<IdentityPeak,Code>{
    if p.len()>MAX_DEPTH{return Err(OUT_OF_RANGE)}
    let mut x=IdentityPeak::default(); // no owned typed element for an empty path
    for v in p{x=x.merge(identity_leaf(m,v)?);}
    // Current serde_json SeqAccess is one mutable deserializer reference +
    // first bool; exact source-pinned in the held dependency. Path seed and
    // visitor never own a Vec. Include seed transfer, loop item/ref/flag.
    x.with_descriptor(2*std::mem::size_of::<IdentityPath<'_>>()+std::mem::size_of::<(&mut u8,bool)>()+
        std::mem::size_of::<&h::Occurrence>()+std::mem::size_of::<usize>()+std::mem::size_of::<bool>())
}
fn identity_nullable_peak<M:IdentityMeasure>(m:&mut M,value:Option<IdentitySeed<'_>>)->Result<IdentityPeak,Code>{
    let null=identity_leaf(m,&Option::<u64>::None)?;
    let x=if let Some(s)=value{null.merge(s.peak(m)?)}else{null};
    x.with_descriptor(2*std::mem::size_of::<NullableIdentity<'_>>()+std::mem::size_of::<usize>())
}
fn identity_named_frame()->usize{
    // Each nested named map retains parent seed through child value. Count
    // seed/visitor transfer, serde_json MapAccess (de reference+first bool),
    // mask/seen/bit/field, exact flag and current borrowed field dispatch.
    2*std::mem::size_of::<IdentitySeed<'_>>()+std::mem::size_of::<(&mut u8,bool)>()+
    3*std::mem::size_of::<u32>()+std::mem::size_of::<IdentityField>()+2*std::mem::size_of::<bool>()+
    std::mem::size_of::<&IdentitySeed<'_>>()+std::mem::size_of::<usize>()
}
impl IdentitySeed<'_>{
    fn peak<M:IdentityMeasure>(&self,m:&mut M)->Result<IdentityPeak,Code>{
        let mut x=IdentityPeak::default();
        // Same expected seed graph as field dispatch. Both maxima are over
        // actual possible child paths. Parent descriptors remain charged
        // through each nested child; mutually exclusive paths take max.
        macro_rules! leaf{($($v:expr),+)=>{$(x=x.merge(identity_leaf(m,$v)?);)+}}
        macro_rules! en{($($v:expr),+)=>{$(x=x.merge(identity_enum(m,$v)?);)+}}
        macro_rules! child{($($v:expr),+)=>{$(x=x.merge(($v).peak(m)?);)+}}
        match self{
            Self::Branch(p)=>{leaf!(&p.root,&p.registry,&p.lease,&p.source_incarnation);x=x.merge(identity_path_peak(m,&p.path)?);},
            Self::Token(p)=>{leaf!(&p.root,&p.registry,&p.nonce,&p.parent_pair,&p.relation_revision);child!(IdentitySeed::Parent(&p.parent));x=x.merge(identity_path_peak(m,&p.path)?);},
            Self::Parent(Parent::Root(p))=>{en!(&"root");leaf!(p);},
            Self::Parent(Parent::Branch(p))=>{en!(&"branch");child!(IdentitySeed::Branch(p));},
            Self::Publication(p)=>{leaf!(&p.serial,&p.pair);child!(IdentitySeed::Token(&p.token),IdentitySeed::Branch(&p.scope));},
            Self::Receipt(p)=>{leaf!(&p.serial,&p.root,&p.registry,&p.expected,&p.action);child!(IdentitySeed::Branch(&p.branch),IdentitySeed::Publication(&p.mount));},
            Self::DebtUnion(p@FamilyDebtProof::Leaf(..))=>{en!(&UnionKind::Leaf);child!(IdentitySeed::LeafDebt(p));},
            Self::LeafDebt(FamilyDebtProof::Leaf(r,p,e,returned))=>{child!(IdentitySeed::Receipt(r));en!(p,e);leaf!(returned);},
            Self::TermUnion(p@FamilyTermProof::Leaf(..))=>{en!(&UnionKind::Leaf);child!(IdentitySeed::LeafTerm(p));},
            Self::TermUnion(FamilyTermProof::Read(p))=>{en!(&UnionKind::Read);child!(IdentitySeed::ReadTerm(p));},
            Self::LeafTerm(FamilyTermProof::Leaf(r,o,p))=>{child!(IdentitySeed::Receipt(r));en!(o);leaf!(p);},
            Self::ReadTerm(p)=>{leaf!(&p.serial,&p.actual);en!(&p.kind);child!(IdentitySeed::Token(&p.token));x=x.merge(identity_nullable_peak(m,p.publication.as_ref().map(IdentitySeed::Publication))?);},
            Self::AckEnvelope(p@FamilyTermProof::Leaf(..))=>{en!(&"detail_tree");child!(IdentitySeed::AckFields(p));},
            Self::AckFields(p@FamilyTermProof::Leaf(..))=>{leaf!(&V2);en!(&RequestKind::Ack);child!(IdentitySeed::TermUnion(p));},
            _=>return Err(INVALID_SCHEMA),
        }
        x.with_descriptor(identity_named_frame())
    }
}
pub(in crate::owner_header::detail_tree_model) fn active_family_nested_peak<M:IdentityMeasure>(m:&mut M,scope:&Scope,actual:PairStamp,registry:Option<u64>,
    debt:Option<FamilyDebtProof<'_>>,terminal:Option<FamilyTermProof<'_>>,last_ack:Option<FamilyTermProof<'_>>)->Result<IdentityPeak,Code>{
    let mut x=identity_leaf(m,scope)?.merge(identity_leaf(m,&actual)?).merge(identity_leaf(m,&registry)?).merge(identity_leaf(m,&V2)?).merge(identity_leaf(m,&true)?);
    x=x.merge(identity_nullable_peak(m,debt.as_ref().map(IdentitySeed::DebtUnion))?);
    x=x.merge(identity_nullable_peak(m,terminal.as_ref().map(IdentitySeed::TermUnion))?);
    x=x.merge(identity_nullable_peak(m,last_ack.as_ref().map(IdentitySeed::TermUnion))?);
    // Root proof and expected/mounted Vec descriptors already retained by
    // V12 fixed/active_family_decoder_control_bytes; only extra child graph
    // charged here. Mounted one full typed member and lexical scratch stay
    // independently reserved for whole parse.
    Ok(x)
}
pub(in crate::owner_header::detail_tree_model) fn active_ack_nested_peak<M:IdentityMeasure>(m:&mut M,term:FamilyTermProof<'_>)->Result<IdentityPeak,Code>{
    IdentitySeed::AckEnvelope(&term).peak(m)?.with_descriptor(std::mem::size_of::<FamilyTermProof<'_>>()+
        std::mem::size_of_val(&serde_json::Deserializer::from_slice(&[])))
}
struct ActiveFamilyVisitor<'a>(&'a ActiveFamily<'a>);
impl<'de> serde::de::Visitor<'de> for ActiveFamilyVisitor<'_>{
    type Value=bool;
    fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str("exact named active live family")}
    fn visit_map<A:serde::de::MapAccess<'de>>(self,mut a:A)->Result<bool,A::Error>{
        use ActiveFamilyField::*;
        let p=self.0;let mut seen=0u16;let mut exact=true;
        while let Some(field)=a.next_key::<ActiveFamilyField>()?{
            let bit=match field{Version=>1,Scope=>2,Actual=>4,Enabled=>8,Registry=>16,Mounted=>32,Debt=>64,Terminal=>128,LastAck=>256};
            if seen&bit!=0{return Err(serde::de::Error::custom("duplicate live family field"))}seen|=bit;
            let same=match field{
                Version=>a.next_value::<u16>()?==V2,
                Scope=>{let Object(s)=a.next_value::<Object<h::Scope>>()?;&s==p.scope},
                Actual=>{let Object(s)=a.next_value::<Object<PairStamp>>()?;s==*p.actual},
                Enabled=>a.next_value::<bool>()?,
                Registry=>a.next_value::<Option<u64>>()?==p.registry,
                Mounted=>a.next_value_seed(ExactMounts(p.mounted))?,
                Debt=>a.next_value_seed(NullableIdentity(p.debt.as_ref().map(IdentitySeed::DebtUnion)))?,
                Terminal|LastAck=>{
                    let term=if bit==128{p.terminal}else{p.last_ack};
                    a.next_value_seed(NullableIdentity(term.as_ref().map(IdentitySeed::TermUnion)))?
                },
            }; // no owned decoded root member survives this match arm
            exact &= same;
        }
        if seen!=511{return Err(serde::de::Error::custom("missing live family field"))}Ok(exact)
    }
}
pub(in crate::owner_header::detail_tree_model) fn active_family_decoder_control_bytes()->usize{
    // New borrowed proof/visitor/seed and bounded local scalar descriptors;
    // same raw + canonical whole-member ownership convention as old proof.
    // Existing expected/mounted vectors and retained mount encoder/decoder
    // capacity are separately reserved for the entire parse, including any
    // shared serde scratch left by a prior mount.
    std::mem::size_of::<ActiveFamily<'_>>()+std::mem::size_of::<ActiveFamilyVisitor<'_>>()+std::mem::size_of::<ExactMounts<'_>>()
        +std::mem::size_of::<MountExcess>()+std::mem::size_of::<ActiveFamilyField>()+std::mem::size_of::<Option<(&Scope,u64,u64,u64)>>()
        +std::mem::size_of::<Option<(Outcome,PairStamp)>>() + std::mem::size_of::<Option<FamilyDebtProof<'_>>>()
        +2*std::mem::size_of::<Option<FamilyTermProof<'_>>>()+4*std::mem::size_of::<usize>()
        +std::mem::size_of_val(&serde_json::Deserializer::from_slice(&[]))
}
pub(in crate::owner_header::detail_tree_model) fn verify_live_family_state_active(b:&[u8],scope:&Scope,actual:PairStamp,registry:Option<u64>,
    mounted:&[ExpectedMount<'_>],debt:Option<FamilyDebtProof<'_>>,terminal:Option<FamilyTermProof<'_>>,last_ack:Option<FamilyTermProof<'_>>)->Result<(),Code>{
    if b.is_empty()||b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    if debt.as_ref().is_some_and(|d|!active_debt_valid(d))||[terminal.as_ref(),last_ack.as_ref()].into_iter().flatten().any(|t|active_term_identity(t).is_none()){return Err(INVALID_SCHEMA)}
    let p=ActiveFamily{scope,actual:&actual,registry,mounted,debt:&debt,terminal:&terminal,last_ack:&last_ack};
    let mut d=serde_json::Deserializer::from_slice(b);
    let exact=Deserializer::deserialize_map(&mut d,ActiveFamilyVisitor(&p)).map_err(error)?;
    d.end().map_err(error)?;
    if !exact{return Err(crate::STALE)}
    if !p.relational_valid(){return Err(INVALID_SCHEMA)}Ok(())
}

#[cfg(test)]
mod tests{
    use super::*;
    use h::{Instance,HeaderStamp,BodyStamp};
    use crate::data_nav::owner::Version;
    use super::super::super::{RootLifetime,Tree,Delivery};
    use serde_json::{json,Value};
    fn root()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn pair(source:u64)->PairStamp{PairStamp{header:HeaderStamp{source,columns:1,filters:1,order:1,choices:1},
        body:BodyStamp{version:Version{generation:source,revision:1},data_epoch:1,source_epoch:source}}}
    fn next(mut p:PairStamp,filter:bool)->PairStamp{p.body.version.revision+=1;p.body.data_epoch+=1;if filter{p.header.filters+=1}p}
    fn rel(row:&str)->Relation{Relation{occurrence:row.into(),slot:"detail".into(),revision:1}}
    fn cat(rows:&[&str])->Catalogue{Catalogue::new(&rows.iter().map(|r|r.to_string()).collect::<Vec<_>>(),rows.iter().map(|r|rel(r)).collect()).unwrap()}
    fn mount(t:&mut Tree<'_>,parent:Parent,expected:PairStamp,row:&str,source:u64,children:&[&str])->Publication{
        let k=t.load(parent,expected,row,"detail").unwrap();t.delivery(&k,Delivery::Delivered).unwrap();t.begin_read(&k).unwrap();
        t.end_read(&k).unwrap();let a=t.stage(&k,pair(source),cat(children),128).unwrap();
        t.adopt(&a).unwrap();let x=t.terminal.clone().unwrap();t.ack(&x).unwrap();a
    }
    fn fixture(nested:bool)->Vec<Publication>{
        let mut c=RootLifetime::new(root(),pair(10),10,10).unwrap();let mut t=Tree::new(&mut c).unwrap();t.enable(cat(&["a","b","c"])).unwrap();
        let a=mount(&mut t,Parent::Root(root()),pair(10),"a",11,&["same"]);
        let b=mount(&mut t,Parent::Root(root()),pair(10),"b",12,&["same"]);
        let mut out=vec![a.clone(),b];
        if nested{out.push(mount(&mut t,Parent::Branch(a.scope.clone()),a.pair,"same",13,&[]))}
        out
    }
    fn header(p:PairStamp,rows:u64,interactive:bool,filtered:bool)->Value{
        let mut v=json!({"stamp":p.header,"columns":[{"key":"child","caption":"Child","visible":true,"mandatory":false,"eligible":false,
            "visibility":false,"move":false,"sort":false,"filter_active":false,"filter_summary":"","width_dip":120.0}],
            "visible_order":["child"],"sort":[],"presets":[],"source_total":rows,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":""});
        if interactive{
            v["inline_filter_profile"]=json!("b1");
            v["columns"][0]["inline_filter"]=json!({"clear_allowed":true,"committed":{"kind":"absent"},
                "policy":{"editor":"text","operators":["equal","not_equal"],"value_kinds":["null","text"],"entry_mode":"owner_delayed","delay_ms":200,"empty_policy":"literal"}});
            if filtered{
                v["columns"][0]["filter_active"]=json!(true);v["columns"][0]["filter_summary"]=json!("x");
                v["columns"][0]["inline_filter"]["committed"]=json!({"kind":"exact","criterion":criterion()});
            }
        }
        v
    }
    fn snap(rows:&[&str])->Value{
        json!({"columns":[{"key":"child","label":"Child","width":120.0,"editable":false}],
            "rows":rows.iter().map(|r|json!({"key":r,"cells":["x"]})).collect::<Vec<_>>(),"sort":null,"active":null})
    }
    fn policy(target:Value)->Value{json!({"kind":"interactive","selection_mode":"cell","clear_selection":true,"selection":{"epoch":1,"target":target}})}
    fn target()->Value{json!({"kind":"cell","row":"same","column":"child"})}
    fn criterion()->Value{json!({"column":"child","operator":"equal","values":[{"kind":"text","value":"x"}]})}
    fn filter()->Value{json!({"kind":"apply_filter","column":"child","criterion":criterion()})}
    fn select()->Value{json!({"kind":"select","target":target()})}
    fn receipt(m:&Publication,serial:u64,expected:PairStamp,a:Value)->Value{
        json!({"serial":serial,"root":m.scope.root,"registry":m.scope.registry,"branch":m.scope,"mount":m,"expected":expected,"action":a})
    }
    fn env(mut v:Value,version:u16)->Value{v["version"]=json!(version);json!({"op":"detail_tree","detail_tree":v})}
    fn bytes(v:&Value)->Vec<u8>{serde_json::to_vec(v).unwrap()}
    fn req(v:Value)->Result<FieldsV2,Code>{parse_request_v2(&bytes(&env(v,V2)))}
    fn live_env(mut v:Value)->Value{v["version"]=json!(2);json!({"op":"detail_tree_v2","detail_tree_v2":v})}
    fn live(v:Value)->Result<crate::owner_header_wire::Request,Code>{
        crate::owner_header_wire::parse(&bytes(&live_env(v)))
    }
    fn live_detachment(mut v:Value,p:PairStamp,selection:Value)->Value{
        v["header"]=header(p,1,false,false);v["snapshot"]=snap(&["same"]);v["relations"]=json!([rel("same")]);
        v["leaf_view"]=policy(selection);v
    }
    fn witness(revision:u64)->Value{json!({"instance":5,"lifetime":8,"revision":revision})}
    #[test]
    fn c2_live_v2_disjoint_root_op_and_closed_member_masks(){
        use crate::owner_header_wire::{parse,Request as Root};
        let state=json!({"kind":"state","scope":root()});
        assert!(matches!(live(state.clone()),Ok(Root::DetailTreeV2(r)) if r.read_only()));
        assert!(matches!(parse(&bytes(&env(state.clone(),1))),Ok(Root::DetailTree(_))));
        for bad in [
            env(state.clone(),2),
            json!({"op":"detail_tree","detail_tree_v2":{"version":2,"kind":"state","scope":root()}}),
            json!({"op":"detail_tree_v2","detail_tree":{"version":1,"kind":"state","scope":root()}}),
            json!({"op":"detail_tree_v2","detail_tree_v2":{"version":1,"kind":"state","scope":root()}}),
            json!({"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":"state","scope":root()},"detail_tree":{"version":1,"kind":"state","scope":root()}}),
            json!({"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":"state","scope":root()},"instance":{"root":"grid","path":[]}}),
            json!({"op":"detail_tree_v2","detail_tree_v2":null}),
        ]{assert!(parse(&bytes(&bad)).is_err(),"{bad:?}")}
        let mut bad=state.clone();bad["witness"]=witness(1);assert!(live(bad).is_err());
        let mut bad=state.clone();bad["borrow"]=json!(null);assert!(live(bad).is_err());
        let raw=serde_json::to_string(&live_env(state)).unwrap();
        let dup=raw.replacen(r#""version":2"#,r#""version":2,"version":2"#,1);
        assert_ne!(raw,dup);assert!(parse(dup.as_bytes()).is_err());
        // The exact root streaming map hits first excess path before malformed
        // third value even where nested kind/op/version are later or absent.
        let excess=r#"{"detail_tree_v2":{"token":{"path":[{"master_occurrence":"a","relation":"r"},{"master_occurrence":"b","relation":"r"},!"#;
        assert!(matches!(parse(excess.as_bytes()),Err(OUT_OF_RANGE)));
    }
    #[test]
    fn c2_live_v2_selection_mount_and_posted_begin_require_actual_witness_shape_and_prior(){
        use crate::owner_header_wire::Request as Root;
        let mounts=fixture(false);let a=&mounts[0];let r=receipt(a,100,a.pair,select());
        let mount=live_detachment(json!({"kind":"resolve","token":a.token,"witness":witness(1)}),a.pair,Value::Null);
        assert!(matches!(live(mount.clone()),Ok(Root::DetailTreeV2(x)) if !x.read_only()));
        let mut bad=mount.clone();bad.as_object_mut().unwrap().remove("witness");assert!(live(bad).is_err());
        let mut bad=mount.clone();bad["witness"]["revision"]=json!(0);assert!(live(bad).is_err());
        let mut bad=mount;bad["witness"]["revision"]=json!("1");assert!(live(bad).is_err());
        let begin=live_detachment(json!({"kind":"leaf_begin","receipt":r,"witness":witness(1),"borrow":9}),a.pair,Value::Null);
        assert!(live(begin.clone()).is_ok());
        for k in ["witness","borrow","header","snapshot","relations","leaf_view"]{
            let mut bad=begin.clone();bad.as_object_mut().unwrap().remove(k);assert!(live(bad).is_err(),"{k}");
        }
        let mut bad=begin.clone();bad["borrow"]=json!(0);assert!(live(bad).is_err());
        let mut bad=begin.clone();bad["witness"]["extra"]=json!(1);assert!(live(bad).is_err());
        let mut bad=begin;bad["header"]["stamp"]["choices"]=json!(2);assert!(live(bad).is_err());
        assert!(live(json!({"kind":"leaf_begin","receipt":r})).is_err()); // historical shape is not live
        assert!(req(json!({"kind":"leaf_begin","receipt":r})).is_ok()); // historical fixture unchanged
    }
    #[test]
    fn c2_live_v2_effect_return_resolve_adopt_and_ack_disjoint_borrow_fields(){
        let mounts=fixture(false);let a=&mounts[0];let r=receipt(a,100,a.pair,select());let n=next(a.pair,false);
        let effect=json!({"kind":"leaf_effect","receipt":r,"effect":"committed","borrow":9});
        assert!(live(effect.clone()).is_ok());let mut bad=effect.clone();bad["witness"]=witness(2);assert!(live(bad).is_err());
        let mut bad=effect;bad.as_object_mut().unwrap().remove("borrow");assert!(live(bad).is_err());
        let ret=json!({"kind":"leaf_returned","receipt":r,"witness":witness(2),"borrow":9});
        assert!(live(ret.clone()).is_ok());let mut bad=ret;bad["borrow"]=json!(0);assert!(live(bad).is_err());
        let resolve=live_detachment(json!({"kind":"leaf_resolve","receipt":r,"effect":"committed","witness":witness(2),"borrow":9}),n,target());
        assert!(live(resolve.clone()).is_ok());let mut bad=resolve;bad["leaf_view"]["selection"]["target"]=Value::Null;assert!(live(bad).is_err());
        let adopt=json!({"kind":"leaf_adopt","receipt":r,"actual":n,"witness":witness(2),"borrow":9});assert!(live(adopt.clone()).is_ok());
        let mut bad=adopt;bad["actual"]=json!(a.pair);assert!(live(bad).is_err());
        let positive=json!({"kind":"ack","terminal":wrapped_leaf(leaf_terminal(&r,"committed",n)),"witness":witness(2),"borrow":9});
        assert!(live(positive.clone()).is_ok());let mut bad=positive;bad.as_object_mut().unwrap().remove("borrow");assert!(live(bad).is_err());
        let negative=json!({"kind":"ack","terminal":wrapped_leaf(leaf_terminal(&r,"rejected",a.pair)),"witness":witness(1),"borrow":9});
        assert!(live(negative).is_ok());
        let cancel=json!({"kind":"ack","terminal":wrapped_leaf(leaf_terminal(&r,"cancelled",a.pair)),"witness":witness(1)});
        assert!(live(cancel.clone()).is_ok());let mut bad=cancel;bad["borrow"]=json!(9);assert!(live(bad).is_err());
        let decline=live_detachment(json!({"kind":"leaf_pre_effect_decline","receipt":r,"witness":witness(1)}),a.pair,Value::Null);
        assert!(live(decline.clone()).is_ok());let mut bad=decline;bad["borrow"]=json!(9);assert!(live(bad).is_err());
        let read_ack=json!({"kind":"ack","terminal":{"kind":"read","read":read_terminal(a,"mounted",a.token.nonce,Some(a.pair))},"witness":witness(1)});
        assert!(live(read_ack.clone()).is_ok());let mut bad=read_ack;bad.as_object_mut().unwrap().remove("witness");assert!(live(bad).is_err());
        let adopt_read=json!({"kind":"adopt","publication":a,"witness":witness(1)});
        assert!(live(adopt_read.clone()).is_ok());let mut bad=adopt_read;bad.as_object_mut().unwrap().remove("witness");assert!(live(bad).is_err());
        let collapse_ack=json!({"kind":"ack","terminal":{"kind":"read","read":read_terminal(a,"collapsed",100,Some(a.pair))}});
        assert!(live(collapse_ack.clone()).is_ok());let mut bad=collapse_ack;bad["witness"]=witness(1);assert!(live(bad).is_err());
    }
    #[test]
    fn c2_live_v2_scalar_policy_and_actions_not_exposed_by_selection_slice(){
        let mounts=fixture(false);let a=&mounts[0];let r=receipt(a,100,a.pair,filter());
        let query=json!({"kind":"leaf_state","receipt":r});
        assert!(matches!(live(query.clone()),Err(crate::UNSUPPORTED)));assert!(req(query).is_ok());
        let mount=detached_fields(json!({"kind":"resolve","token":a.token,"witness":witness(1)}),a.pair,false,Value::Null);
        assert!(matches!(live(mount),Err(crate::UNSUPPORTED)));
        // Targetless ClearSelection is supported by the typed lifecycle; actual
        // branch policy, target and owner witnesses still require worker proof.
        let clear=receipt(a,100,a.pair,json!({"kind":"clear_selection"}));
        let v=live_detachment(json!({"kind":"leaf_begin","receipt":clear,"witness":witness(1),"borrow":1}),a.pair,target());
        assert!(live(v).is_ok());
    }

    #[test]
    fn c2_live_v2_readback_exact_borrow_witness_and_unknown_no_terminal(){
        let mounts=fixture(false);let a=&mounts[0];let r=receipt(a,100,a.pair,select());let n=next(a.pair,false);
        let make=|debt:Value,terminal:Value,last_ack:Value,w:Value,b:Value|json!({"version":2,"receipt":r,
            "debt":debt,"terminal":terminal,"last_ack":last_ack,"witness":w,"borrow":b});
        for (phase,effect,returned,b) in [
            ("issued",Value::Null,false,Value::Null),("delivered",Value::Null,false,Value::Null),
            ("borrowed",Value::Null,false,json!(9)),("returned",json!("committed"),true,json!(9)),
            ("staged",json!("committed"),true,json!(9)),("uncertain",Value::Null,false,Value::Null),
            ("uncertain",json!("unknown"),false,json!(9))]{
            let v=make(pending_leaf(&r,phase,effect,returned),Value::Null,Value::Null,witness(1),b.clone());
            assert!(parse_live_leaf_state(&bytes(&v)).is_ok(),"{phase}");
            let mut bad=v.clone();bad["borrow"]=json!(0);assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
            let mut bad=v;bad.as_object_mut().unwrap().remove("witness");assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
        }
        let borrowed=make(pending_leaf(&r,"borrowed",Value::Null,false),Value::Null,Value::Null,witness(1),json!(9));
        let mut bad=borrowed.clone();bad["borrow"]=Value::Null;assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
        let mut bad=borrowed.clone();bad.as_object_mut().unwrap().remove("borrow");assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
        let receipt:LeafReceiptV2=serde_json::from_value(r.clone()).unwrap();
        let w=ProviderWitness{instance:5,lifetime:8,revision:1};
        assert!(verify_live_leaf_state(&bytes(&borrowed),&receipt,Some((LeafPhase::Borrowed,None,false)),None,None,w,Some(9)).is_ok());
        assert_eq!(verify_live_leaf_state(&bytes(&borrowed),&receipt,Some((LeafPhase::Borrowed,None,false)),None,None,w,Some(10)),Err(crate::STALE));
        assert_eq!(verify_live_leaf_state(&bytes(&borrowed),&receipt,Some((LeafPhase::Borrowed,None,false)),None,None,ProviderWitness{revision:2,..w},Some(9)),Err(crate::STALE));
        let commit=make(Value::Null,leaf_terminal(&r,"committed",n),Value::Null,witness(2),json!(9));
        assert!(parse_live_leaf_state(&bytes(&commit)).is_ok());let mut bad=commit;bad["borrow"]=Value::Null;assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
        let cancelled=make(Value::Null,Value::Null,leaf_terminal(&r,"cancelled",a.pair),witness(1),Value::Null);
        assert!(parse_live_leaf_state(&bytes(&cancelled)).is_ok());let mut bad=cancelled;bad["borrow"]=json!(9);assert!(parse_live_leaf_state(&bytes(&bad)).is_err());
    }
    #[test]
    fn c2_live_v2_streaming_exact_leaf_state_parity_full_parser(){
        let mounts=fixture(false);let a=&mounts[0];let r=receipt(a,100,a.pair,select());let n=next(a.pair,false);
        let typed:LeafReceiptV2=serde_json::from_value(r.clone()).unwrap();
        let w=ProviderWitness{instance:5,lifetime:8,revision:1};
        let make=|d:Value,t:Value,hist:Value,b:Value|json!({"version":2,"receipt":r,"debt":d,"terminal":t,"last_ack":hist,"witness":witness(1),"borrow":b});
        let compare=|raw:&[u8],d,t,hist,b,positive:bool|{
            let old=verify_live_leaf_state(raw,&typed,d,t,hist,w,b).is_ok();
            let new=verify_live_leaf_state_exact(raw,&typed,d,t,hist,w,b).is_ok();
            assert_eq!(old,positive);assert_eq!(new,old);
        };
        for (phase,wire,effect,effect_wire,returned,b) in [
            (LeafPhase::Issued,"issued",None,Value::Null,false,None),
            (LeafPhase::Delivered,"delivered",None,Value::Null,false,None),
            (LeafPhase::Borrowed,"borrowed",None,Value::Null,false,Some(9)),
            (LeafPhase::Returned,"returned",Some(Effect::Committed),json!("committed"),true,Some(9)),
            (LeafPhase::Staged,"staged",Some(Effect::Committed),json!("committed"),true,Some(9)),
            (LeafPhase::Uncertain,"uncertain",Some(Effect::Unknown),json!("unknown"),false,Some(9)),
            (LeafPhase::Uncertain,"uncertain",None,Value::Null,false,None),
        ]{
            let d=Some((phase,effect,returned));
            let valid=make(pending_leaf(&r,wire,effect_wire,returned),Value::Null,Value::Null,json!(b));
            compare(&bytes(&valid),d,None,None,b,true);
            for name in ["version","receipt","debt","terminal","last_ack","witness","borrow"]{
                let mut bad=valid.clone();bad.as_object_mut().unwrap().remove(name);
                compare(&bytes(&bad),d,None,None,b,false);
            }
            let raw=String::from_utf8(bytes(&valid)).unwrap();let duplicate=format!("{{\"version\":2,{}", &raw[1..]);
            compare(duplicate.as_bytes(),d,None,None,b,false);
            let mut bad=valid.clone();bad["extra"]=json!(1);compare(&bytes(&bad),d,None,None,b,false);
            for name in ["version","receipt","witness"]{
                let mut bad=valid.clone();bad[name]=Value::Null;compare(&bytes(&bad),d,None,None,b,false);
            }
            let mut bad=valid.clone();bad["borrow"]=json!("9");compare(&bytes(&bad),d,None,None,b,false);
            let mut bad=valid.clone();bad["debt"]["receipt"]["serial"]=json!(101);compare(&bytes(&bad),d,None,None,b,false);
            let mut bad=valid.clone();bad["receipt"]["serial"]=json!(101);compare(&bytes(&bad),d,None,None,b,false);
            let mut bad=valid.clone();bad["witness"]["revision"]=json!(2);compare(&bytes(&bad),d,None,None,b,false);
            let mut bad=valid.clone();bad["debt"]["phase"]=json!("foreign");compare(&bytes(&bad),d,None,None,b,false);
            compare(&bytes(&valid),d,None,None,if b.is_some(){None}else{Some(9)},false);
        }
        for (kind,outcome,p,b) in [("committed",Outcome::Committed,n,Some(9)),("rejected",Outcome::Rejected,a.pair,Some(9)),("cancelled",Outcome::Cancelled,a.pair,None)]{
            let term=Some((outcome,p));
            let raw=make(Value::Null,leaf_terminal(&r,kind,p),Value::Null,json!(b));
            compare(&bytes(&raw),None,term,None,b,true);
            let hist=make(Value::Null,Value::Null,leaf_terminal(&r,kind,p),json!(b));
            compare(&bytes(&hist),None,None,term,b,true);
            let mut bad=raw;bad["last_ack"]=leaf_terminal(&r,kind,p);compare(&bytes(&bad),None,term,None,b,false);
        }
    }
    #[test]
    fn c2_live_v2_mount_state_and_child_captured_witness_are_mandatory(){
        let mounts=fixture(false);let a=&mounts[0];let b=&mounts[1];let reg=Some(a.scope.registry);
        let mut v=state(vec![stable(a,a.pair),stable(b,b.pair)],reg,Value::Null,Value::Null,Value::Null);
        assert!(parse_live_state(&bytes(&v)).is_err());
        v["mounted"][0]["witness"]=witness(1);v["mounted"][1]["witness"]=witness(1);
        assert!(parse_live_state(&bytes(&v)).is_ok());assert!(parse_state_v2(&bytes(&v)).is_err());
        let mut bad=v;bad["mounted"][0]["witness"]["lifetime"]=json!(0);assert!(parse_live_state(&bytes(&bad)).is_err());
        let mut child=json!({"version":2,"token":a.token,"publication":a,"role":"load_staged","pair":a.pair,
            "header":header(a.pair,1,false,false),"snapshot":snap(&["same"]),"relations":[rel("same")],"leaf_view":policy(Value::Null)});
        assert!(parse_live_child(&bytes(&child)).is_err());
        child["witness"]=witness(1);assert!(parse_live_child(&bytes(&child)).is_ok());assert!(parse_child_v2(&bytes(&child)).is_err());
        let w=ProviderWitness{instance:5,lifetime:8,revision:1};
        assert!(verify_live_child(&bytes(&child),a,a.pair,"load_staged",w).is_ok());
        assert_eq!(verify_live_child(&bytes(&child),a,a.pair,"load_staged",ProviderWitness{revision:2,..w}),Err(crate::STALE));
        let mut bad=child.clone();bad["witness"]["revision"]=json!(0);assert!(parse_live_child(&bytes(&bad)).is_err());
        child["role"]=json!("previous_passive");assert!(parse_live_child(&bytes(&child)).is_err());
    }
    fn detached_fields(mut v:Value,p:PairStamp,filtered:bool,selection:Value)->Value{
        v["header"]=header(p,1,true,filtered);v["snapshot"]=snap(&["same"]);v["relations"]=json!([rel("same")]);v["leaf_view"]=policy(selection);v
    }
    fn stable(m:&Publication,p:PairStamp)->Value{json!({"publication":m,"view":{"role":"stable","actual":p}})}
    fn previous(m:&Publication,p:PairStamp)->Value{json!({"publication":m,"view":{"role":"previous_passive","previous":p}})}
    fn staged(m:&Publication,p:PairStamp,n:PairStamp)->Value{json!({"publication":m,"view":{"role":"staged","previous":p,"candidate":n}})}
    fn pending_leaf(r:&Value,phase:&str,effect:Value,returned:bool)->Value{json!({"receipt":r,"phase":phase,"effect":effect,"returned":returned})}
    fn leaf_terminal(r:&Value,outcome:&str,p:PairStamp)->Value{json!({"receipt":r,"outcome":outcome,"actual":p})}
    fn wrapped_leaf(t:Value)->Value{json!({"kind":"leaf","leaf":t})}
    fn read_terminal(m:&Publication,kind:&str,serial:u64,actual:Option<PairStamp>)->Value{
        json!({"token":m.token,"kind":kind,"serial":serial,"publication":m,"actual":actual})
    }
    fn state(mounted:Vec<Value>,reg:Option<u64>,debt:Value,terminal:Value,last_ack:Value)->Value{
        let last_ack=if last_ack.is_null(){mounted.last().map_or(Value::Null,|m|{
            let p:Publication=serde_json::from_value(m["publication"].clone()).unwrap();
            json!({"kind":"read","read":read_terminal(&p,"mounted",p.token.nonce,Some(p.pair))})
        })}else{last_ack};
        json!({"version":2,"scope":root(),"actual":pair(10),"enabled":reg.is_some(),"registry":reg,
            "mounted":mounted,"debt":debt,"terminal":terminal,"last_ack":last_ack})
    }
    fn state_ok(v:&Value)->bool{parse_state_v2(&bytes(v)).is_ok()}
    #[test]
    fn c2_leaf_wire_v2_all_exact_named_request_kinds_v1_separate(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,m[1].serial+1,a.pair,filter());let n=next(a.pair,true);
        let term=wrapped_leaf(leaf_terminal(&r,"committed",n));
        let entries=[
            (RequestKind::Enable,json!({"kind":"enable","scope":root(),"expected":pair(10),"relations":[rel("a")]})),
            (RequestKind::Rebind,json!({"kind":"rebind","scope":root(),"registry":a.scope.registry,"expected":pair(10),"actual":next(pair(10),true),"relations":[rel("a")]})),
            (RequestKind::State,json!({"kind":"state","scope":root()})),
            (RequestKind::Child,json!({"kind":"child","token":a.token})),
            (RequestKind::ChildCurrent,json!({"kind":"child_current","branch":a.scope,"publication":a,"expected":n})),
            (RequestKind::BeginRead,json!({"kind":"begin_read","token":a.token})),
            (RequestKind::Returned,json!({"kind":"returned","token":a.token})),
            (RequestKind::Resolve,detached_fields(json!({"kind":"resolve","token":a.token}),a.pair,false,Value::Null)),
            (RequestKind::Reject,json!({"kind":"reject","token":a.token})),
            (RequestKind::Cancel,json!({"kind":"cancel","token":a.token})),
            (RequestKind::Adopt,json!({"kind":"adopt","publication":a})),
            (RequestKind::Discard,json!({"kind":"discard","publication":a})),
            (RequestKind::Collapse,json!({"kind":"collapse","branch":a.scope,"publication":a,"expected":n})),
            (RequestKind::Disable,json!({"kind":"disable","scope":root(),"registry":a.scope.registry})),
            (RequestKind::Ack,json!({"kind":"ack","terminal":term})),
            (RequestKind::LeafBegin,json!({"kind":"leaf_begin","receipt":r})),
            (RequestKind::LeafPreEffectDecline,detached_fields(json!({"kind":"leaf_pre_effect_decline","receipt":r}),a.pair,false,Value::Null)),
            (RequestKind::LeafEffect,json!({"kind":"leaf_effect","receipt":r,"effect":"committed"})),
            (RequestKind::LeafReturned,json!({"kind":"leaf_returned","receipt":r})),
            (RequestKind::LeafResolve,detached_fields(json!({"kind":"leaf_resolve","receipt":r,"effect":"committed"}),n,true,Value::Null)),
            (RequestKind::LeafAdopt,json!({"kind":"leaf_adopt","receipt":r,"actual":n})),
            (RequestKind::LeafState,json!({"kind":"leaf_state","receipt":r})),
            (RequestKind::LeafChild,json!({"kind":"leaf_child","receipt":r})),
        ];
        for (kind,v) in entries{
            assert_eq!(req(v.clone()).unwrap().kind,kind);
            assert!(super::super::parse_request(&bytes(&env(v.clone(),2))).is_err());
            assert!(parse_request_v2(&bytes(&env(v.clone(),1))).is_err());
            let mut extra=v.clone();extra["unexpected"]=Value::Null;assert!(req(extra).is_err());
            let mut bad=v.clone();bad["kind"]=json!({"state":null});assert!(req(bad).is_err());
            let mut missing=v;let field=missing.as_object().unwrap().keys().find(|k|k.as_str()!="kind").unwrap().clone();
            missing.as_object_mut().unwrap().remove(&field);assert!(req(missing).is_err());
        }
        assert!(super::super::parse_request(&bytes(&env(json!({"kind":"collapse","branch":a.scope,"publication":a,"expected":a.pair}),1))).is_ok());
        assert!(super::super::parse_request(&bytes(&env(json!({"kind":"collapse","branch":a.scope,"publication":a,"expected":n}),1))).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_duplicate_null_extra_version_and_early_path_scalar_bounds(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,100,a.pair,filter());
        let plain=env(json!({"kind":"leaf_begin","receipt":r}),2);
        let original=String::from_utf8(bytes(&plain)).unwrap();
        let dup=original.replacen(r#""version":2"#,r#""version":2,"version":2"#,1);assert!(parse_request_v2(dup.as_bytes()).is_err());
        let dup=original.replacen(r#""serial":100"#,r#""serial":100,"serial":100"#,1);assert!(parse_request_v2(dup.as_bytes()).is_err());
        let mut bad=plain.clone();bad["detail_tree"]["actual"]=Value::Null;assert!(parse_request_v2(&bytes(&bad)).is_err());
        let mut bad=plain.clone();bad["detail_tree"]["version"]=json!("2");assert!(parse_request_v2(&bytes(&bad)).is_err());
        let mut bad=plain.clone();bad["detail_tree"]["receipt"]["branch"]["path"]=json!([{"master_occurrence":"a","relation":"x"},{"master_occurrence":"b","relation":"y"},{"master_occurrence":"c","relation":"z"}]);
        assert_eq!(parse_request_v2(&bytes(&bad)).unwrap_err(),OUT_OF_RANGE);
        let mut bad=plain.clone();bad["detail_tree"]["receipt"]["action"]["criterion"]["values"]=json!([{"kind":"text","value":"x"},{"kind":"text","value":"y"}]);
        assert_eq!(parse_request_v2(&bytes(&bad)).unwrap_err(),OUT_OF_RANGE);
        let malformed=original.replacen(r#""values":[{"kind":"text","value":"x"}]"#,r#""values":[{"kind":"text","value":"x"},{not-json"#,1);
        assert_ne!(malformed,original);assert_eq!(parse_request_v2(malformed.as_bytes()).unwrap_err(),OUT_OF_RANGE);
        let mut bad=plain.clone();bad["detail_tree"]["receipt"]["action"]["criterion"]["operator"]=json!({"equal":null});assert!(parse_request_v2(&bytes(&bad)).is_err());
        let mut bad=plain.clone();bad["detail_tree"]["receipt"]["action"]["criterion"]["values"][0]["kind"]=json!({"text":null});assert!(parse_request_v2(&bytes(&bad)).is_err());
        let mut bad=plain.clone();bad["detail_tree"]["receipt"]["action"]["criterion"]["values"][0]["value"]=json!({"foreign":[1,2]});assert!(parse_request_v2(&bytes(&bad)).is_err());
        let oversized=vec![b' ';crate::MAX_INPUT_BYTES+1];assert_eq!(parse_request_v2(&oversized).unwrap_err(),OUT_OF_RANGE);
    }
    #[test]
    fn c2_leaf_wire_v2_pair_progress_and_scope_exact(){
        let m=fixture(false);let a=&m[0];let n=next(a.pair,true);let n2=next(n,false);
        assert!(progression(a,n2));assert!(!progression(a,m[1].pair));
        let mut wrong=n;wrong.body.data_epoch+=1;assert!(!progression(a,wrong));
        let mut wrong=n;wrong.body.version.generation+=1;assert!(!progression(a,wrong));
        let mut wrong=n;wrong.header.columns+=1;assert!(!progression(a,wrong));
        let mut wrong=a.pair;wrong.header.filters+=1;assert!(!progression(a,wrong));
        let r=receipt(a,100,n,select());assert!(req(json!({"kind":"leaf_begin","receipt":r})).is_ok());
        for field in ["root","registry","branch","mount","expected","serial"]{
            let mut bad=r.clone();
            bad[field]=match field{"root"=>json!(Scope{attachment:3,..root()}),"registry"=>json!(a.scope.registry+1),
                "branch"=>json!(m[1].scope),"mount"=>json!(m[1]),"expected"=>json!(m[1].pair),_=>json!(a.serial)};
            assert!(req(json!({"kind":"leaf_begin","receipt":bad})).is_err(),"{field}")
        }
        assert!(req(json!({"kind":"leaf_adopt","receipt":r,"actual":n2})).is_ok());
        assert!(req(json!({"kind":"leaf_adopt","receipt":r,"actual":next(n,true)})).is_err());
        let r=receipt(a,100,n,filter());assert!(req(json!({"kind":"leaf_adopt","receipt":r,"actual":next(n,true)})).is_ok());
        assert!(req(json!({"kind":"leaf_adopt","receipt":r,"actual":n2})).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_scalar_actions_target_policy_and_explicit_clear(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,100,a.pair,filter());
        for action in [filter(),select(),json!({"kind":"clear_filter","column":"child"}),json!({"kind":"clear_selection"})]{
            let mut p=r.clone();p["action"]=action;assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_ok())
        }
        for action in [
            json!({"kind":"clear_selection","target":target()}),
            json!({"kind":"select","target":{"kind":"row","row":"same","column":"child"}}),
            json!({"kind":"apply_filter","column":"foreign","criterion":criterion()}),
            json!({"kind":"set_column_width","column":"child","width_dip":120}),
        ]{
            let mut p=r.clone();p["action"]=action;assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_err())
        }
        for op in ["facet_set","owner_raw"]{
            let mut p=r.clone();p["action"]["criterion"]["operator"]=json!(op);assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_err())
        }
        for extra in ["selection","paged_selection"]{
            let mut p=r.clone();p["action"]["criterion"][extra]=json!({"kind":"forever"});assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_err())
        }
        let mut p=r.clone();p["action"]["criterion"]["values"]=json!([{"kind":"unsigned","value":"18446744073709551615"}]);
        assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_ok());
        let mut p=r;p["action"]["criterion"]["values"]=json!([{"kind":"signed","value":"01"}]);assert!(req(json!({"kind":"leaf_begin","receipt":p})).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_passive_interactive_leaf_view_mode_and_projection(){
        let m=fixture(false);let a=&m[0];
        let mut v=detached_fields(json!({"kind":"resolve","token":a.token}),a.pair,false,Value::Null);
        assert!(req(v.clone()).is_ok());
        v["leaf_view"]["selection"]["target"]=target();assert!(req(v.clone()).is_ok());
        v["leaf_view"]["selection"]["target"]["row"]=json!("foreign");assert!(req(v.clone()).is_err());
        v["leaf_view"]["selection"]["target"]=target();v["leaf_view"]["selection_mode"]=json!("none");v["leaf_view"]["clear_selection"]=json!(false);assert!(req(v.clone()).is_err());
        v["leaf_view"]["selection"]["target"]=Value::Null;assert!(req(v.clone()).is_ok());
        v["leaf_view"]["clear_selection"]=json!(true);assert!(req(v.clone()).is_err());v["leaf_view"]["clear_selection"]=json!(false);
        v["leaf_view"]["selection"].as_object_mut().unwrap().remove("target");assert!(req(v.clone()).is_err());
        v["leaf_view"]["selection"]["target"]=Value::Null;v["leaf_view"]["selection"]["epoch"]=json!(0);assert!(req(v.clone()).is_err());
        v["leaf_view"]["selection"]["epoch"]=json!(1);v["snapshot"]["active"]=json!({"row":"same","column":"child"});assert!(req(v.clone()).is_err());
        v["snapshot"]["active"]=Value::Null;v["snapshot"]["columns"][0]["editable"]=json!(true);assert!(req(v.clone()).is_err());
        v["snapshot"]["columns"][0]["editable"]=json!(false);v["header"]["columns"][0]["sort"]=json!(true);assert!(req(v.clone()).is_err());
        v["header"]["columns"][0]["sort"]=json!(false);
        v["header"]["sort"]=json!([{"key":"child","descending":false}]);v["snapshot"]["sort"]=json!({"key":"child","descending":false});
        assert!(req(v.clone()).is_ok());
        v["leaf_view"]=json!({"kind":"passive"});assert!(req(v.clone()).is_err());
        v["header"]=header(a.pair,1,false,false);v["snapshot"]["sort"]=Value::Null;assert!(req(v.clone()).is_ok());
        v["leaf_view"]["selection"]=Value::Null;assert!(req(v.clone()).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_negative_current_full_proof_and_committed_result_shape(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,100,a.pair,filter());let n=next(a.pair,true);
        let decline=detached_fields(json!({"kind":"leaf_pre_effect_decline","receipt":r}),a.pair,false,Value::Null);
        assert!(req(decline.clone()).is_ok());
        let mut bad=decline.clone();bad.as_object_mut().unwrap().remove("snapshot");assert!(req(bad).is_err());
        let mut bad=decline.clone();bad["effect"]=json!("not_applied");assert!(req(bad).is_err());
        let mut bad=decline;bad["header"]["stamp"]=json!(n.header);assert!(req(bad).is_err());
        for effect in ["not_applied","rejected"]{
            let v=detached_fields(json!({"kind":"leaf_resolve","receipt":r,"effect":effect}),a.pair,false,Value::Null);
            assert!(req(v.clone()).is_ok());let mut bad=v;bad["header"]["stamp"]=json!(n.header);assert!(req(bad).is_err())
        }
        let changed=detached_fields(json!({"kind":"leaf_resolve","receipt":r,"effect":"committed"}),n,true,Value::Null);
        assert!(req(changed.clone()).is_ok());
        let mut bad=changed.clone();bad["effect"]=json!("unknown");assert!(req(bad).is_err());
        let mut bad=changed.clone();bad["header"]["stamp"]=json!(a.pair.header);assert!(req(bad).is_err());
        let mut bad=changed.clone();bad["header"]=header(n,1,true,false);assert!(req(bad).is_err());
        let mut bad=changed.clone();bad["effect"]=Value::Null;assert!(req(bad).is_err());
        let mut bad=changed;bad.as_object_mut().unwrap().remove("leaf_view");assert!(req(bad).is_err());
        let r=receipt(a,100,a.pair,select());let v=detached_fields(json!({"kind":"leaf_resolve","receipt":r,"effect":"committed"}),a.pair,false,target());
        assert!(req(v.clone()).is_ok());let mut bad=v;bad["leaf_view"]["selection"]["target"]=Value::Null;assert!(req(bad).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_disjoint_terminal_ack_and_last_actual_collapse(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,100,a.pair,filter());let n=next(a.pair,true);
        for (outcome,p) in [("committed",n),("rejected",a.pair),("cancelled",a.pair)]{
            let t=leaf_terminal(&r,outcome,p);assert!(req(json!({"kind":"ack","terminal":wrapped_leaf(t)})).is_ok())
        }
        let t=leaf_terminal(&r,"committed",a.pair);assert!(req(json!({"kind":"ack","terminal":wrapped_leaf(t)})).is_err());
        let t=leaf_terminal(&r,"rejected",n);assert!(req(json!({"kind":"ack","terminal":wrapped_leaf(t)})).is_err());
        let t=read_terminal(a,"collapsed",101,Some(n));let exact=json!({"kind":"ack","terminal":{"kind":"read","read":t}});
        assert!(req(exact.clone()).is_ok());
        assert!(super::super::parse_request(&bytes(&env(json!({"kind":"ack","terminal":t}),1))).is_err());
        let bad=json!({"kind":"ack","terminal":t});assert!(req(bad).is_err());
        let bad=json!({"kind":"ack","terminal":{"kind":"leaf","read":t}});assert!(req(bad).is_err());
        let mut bad=exact;bad["terminal"]["leaf"]=leaf_terminal(&r,"committed",n);assert!(req(bad).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_state_exact_leaf_debt_stage_adopt_and_negative_terminal(){
        let m=fixture(false);let a=&m[0];let b=&m[1];let r=receipt(a,100,a.pair,filter());let n=next(a.pair,true);let reg=Some(a.scope.registry);
        let sibling=stable(b,b.pair);
        let v=state(vec![stable(a,a.pair),sibling.clone()],reg,Value::Null,Value::Null,Value::Null);assert!(state_ok(&v)); let mut no_ack=v;no_ack["last_ack"]=Value::Null;assert!(!state_ok(&no_ack));
        let leaf=pending_leaf(&r,"delivered",Value::Null,false);
        let v=state(vec![previous(a,a.pair),sibling.clone()],reg,wrapped_leaf(leaf),Value::Null,Value::Null);assert!(state_ok(&v));
        let mut bad=v.clone();bad["mounted"][0]=stable(a,a.pair);assert!(!state_ok(&bad));
        let mut bad=v.clone();bad["terminal"]=wrapped_leaf(leaf_terminal(&r,"cancelled",a.pair));assert!(!state_ok(&bad));
        let mut bad=v;bad["debt"]["leaf"]["returned"]=json!(true);assert!(!state_ok(&bad));
        let leaf=pending_leaf(&r,"staged",json!("committed"),true);
        let v=state(vec![staged(a,a.pair,n),sibling.clone()],reg,wrapped_leaf(leaf),Value::Null,Value::Null);assert!(state_ok(&v));
        let mut bad=v.clone();bad["mounted"][0]["view"]["candidate"]=json!(next(a.pair,false));assert!(!state_ok(&bad));
        let mut bad=v;bad["debt"]["leaf"]["effect"]=json!("rejected");assert!(!state_ok(&bad));
        let adopted=json!({"publication":a,"view":{"role":"adopted_await_ack","actual":n}});
        let t=wrapped_leaf(leaf_terminal(&r,"committed",n));
        let v=state(vec![adopted.clone(),sibling.clone()],reg,Value::Null,t,Value::Null);assert!(state_ok(&v));
        let mut bad=v.clone();bad["terminal"]=Value::Null;assert!(!state_ok(&bad));
        let mut bad=v;bad["terminal"]=wrapped_leaf(leaf_terminal(&r,"rejected",a.pair));assert!(!state_ok(&bad));
        let v=state(vec![stable(a,a.pair),sibling.clone()],reg,Value::Null,wrapped_leaf(leaf_terminal(&r,"rejected",a.pair)),Value::Null);assert!(state_ok(&v));
        let mut bad=v;bad["mounted"][0]=adopted;assert!(!state_ok(&bad));
        let v=state(vec![stable(a,n),sibling],reg,Value::Null,Value::Null,wrapped_leaf(leaf_terminal(&r,"committed",n)));assert!(state_ok(&v));
    }
    #[test]
    fn c2_leaf_wire_v2_state_descendant_current_parent_chronology_and_read_debt(){
        let m=fixture(true);let a=&m[0];let b=&m[1];let child=&m[2];let reg=Some(a.scope.registry);
        let ordered=vec![stable(a,a.pair),stable(b,b.pair),stable(child,child.pair)];
        let v=state(ordered.clone(),reg,Value::Null,Value::Null,Value::Null);assert!(state_ok(&v));
        let mut bad=v.clone();bad["mounted"][0]=stable(a,next(a.pair,true));assert!(!state_ok(&bad));
        let mut bad=v.clone();bad["mounted"].as_array_mut().unwrap().reverse();assert!(!state_ok(&bad));
        let mut bad=v.clone();bad["mounted"][1]["publication"]["token"]["nonce"]=json!(a.token.nonce);assert!(!state_ok(&bad));
        let mut bad=v.clone();bad["mounted"][2]["publication"]["token"]["parent_pair"]=json!(b.pair);assert!(!state_ok(&bad));
        let r=receipt(a,100,a.pair,select());let v=state(vec![previous(a,a.pair),stable(b,b.pair),stable(child,child.pair)],reg,
            wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,Value::Null);assert!(!state_ok(&v));
        let r=receipt(child,100,child.pair,select());
        let v=state(vec![stable(a,a.pair),stable(b,b.pair),previous(child,child.pair)],reg,
            wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,Value::Null);assert!(state_ok(&v));
        let terminal=read_terminal(child,"collapsed",110,Some(next(child.pair,false)));
        let v=state(vec![stable(a,a.pair),stable(b,b.pair)],reg,Value::Null,json!({"kind":"read","read":terminal}),json!({"kind":"read","read":read_terminal(child,"mounted",child.token.nonce,Some(child.pair))}));assert!(state_ok(&v));
        let mut bad=v;bad["mounted"].as_array_mut().unwrap().push(stable(child,child.pair));assert!(!state_ok(&bad));
        let pending=json!({"token":child.token,"phase":"returned","cancel":false,"publication":null});
        let v=state(vec![stable(a,a.pair),stable(b,b.pair)],reg,json!({"kind":"read","read":pending}),Value::Null,Value::Null);assert!(state_ok(&v));
        let mut bad=v.clone();bad["mounted"][0]=stable(a,next(a.pair,false));assert!(!state_ok(&bad));
        let mut bad=v.clone();bad["debt"]["leaf"]=pending_leaf(&r,"delivered",Value::Null,false);assert!(!state_ok(&bad));
        let mut bad=v;bad["last_ack"]=wrapped_leaf(leaf_terminal(&r,"cancelled",child.pair));assert!(!state_ok(&bad));
    }
    #[test]
    fn c2_leaf_wire_v2_child_roles_original_mount_vs_exact_current(){
        let m=fixture(false);let a=&m[0];let n=next(a.pair,true);
        let mut base=json!({"version":2,"token":a.token,"publication":a,"role":"load_staged","pair":a.pair,"header":header(a.pair,1,false,false),
            "snapshot":snap(&["same"]),"relations":[rel("same")],"leaf_view":{"kind":"passive"}});
        assert!(parse_child_v2(&bytes(&base)).is_ok());
        base["pair"]=json!(n);base["header"]=header(n,1,false,false);assert!(parse_child_v2(&bytes(&base)).is_err());
        base["leaf_view"]=policy(Value::Null);base["header"]=header(n,1,true,true);assert!(parse_child_v2(&bytes(&base)).is_err());
        for role in ["stable","previous_passive","staged","adopted_await_ack"]{
            let mut v=base.clone();v["role"]=json!(role);assert!(parse_child_v2(&bytes(&v)).is_ok())
        }
        base["role"]=json!("stable");
        let mut bad=base.clone();bad["token"]=json!(m[1].token);assert!(parse_child_v2(&bytes(&bad)).is_err());
        let mut bad=base.clone();bad["version"]=json!(1);assert!(parse_child_v2(&bytes(&bad)).is_err());
        let mut bad=base.clone();bad["adopted"]=json!(true);assert!(parse_child_v2(&bytes(&bad)).is_err());
        let mut wrong=n;wrong.header.order+=1;let mut bad=base;bad["pair"]=json!(wrong);bad["header"]=header(wrong,1,true,true);
        assert!(parse_child_v2(&bytes(&bad)).is_err());
    }
    #[test]
    fn c2_leaf_wire_v2_receipt_child_readback_and_uncertain_state_never_terminal(){
        let m=fixture(false);let a=&m[0];let r=receipt(a,100,a.pair,filter());let n=next(a.pair,true);
        let mut base=json!({"version":2,"receipt":r,"role":"previous_passive","pair":a.pair,"header":header(a.pair,1,true,false),
            "snapshot":snap(&["same"]),"relations":[rel("same")],"leaf_view":policy(Value::Null)});
        assert!(parse_leaf_child_v2(&bytes(&base)).is_ok());
        base["role"]=json!("staged");assert!(parse_leaf_child_v2(&bytes(&base)).is_err());
        base["pair"]=json!(n);base["header"]=header(n,1,true,true);assert!(parse_leaf_child_v2(&bytes(&base)).is_ok());
        base["role"]=json!("adopted_await_ack");assert!(parse_leaf_child_v2(&bytes(&base)).is_ok());
        let mut bad=base.clone();bad["role"]=json!("stable");assert!(parse_leaf_child_v2(&bytes(&bad)).is_err());
        let mut bad=base;bad["header"]=header(n,1,true,false);assert!(parse_leaf_child_v2(&bytes(&bad)).is_err());
        let unknown=pending_leaf(&r,"uncertain",json!("unknown"),true);
        let v=json!({"version":2,"receipt":r,"debt":unknown,"terminal":null,"last_ack":null});assert!(parse_leaf_state_v2(&bytes(&v)).is_ok());
        let mut bad=v.clone();bad["terminal"]=leaf_terminal(&r,"cancelled",a.pair);assert!(parse_leaf_state_v2(&bytes(&bad)).is_err());
        let mut bad=v;bad["debt"]["receipt"]["branch"]=json!(m[1].scope);assert!(parse_leaf_state_v2(&bytes(&bad)).is_err());
        let terminal=leaf_terminal(&r,"committed",n);
        let v=json!({"version":2,"receipt":r,"debt":null,"terminal":terminal,"last_ack":null});assert!(parse_leaf_state_v2(&bytes(&v)).is_ok());
        let v=json!({"version":2,"receipt":r,"debt":null,"terminal":null,"last_ack":terminal});assert!(parse_leaf_state_v2(&bytes(&v)).is_ok());
        let reg=Some(a.scope.registry);
        let v=state(vec![previous(a,a.pair),stable(&m[1],m[1].pair)],reg,wrapped_leaf(unknown),Value::Null,Value::Null);
        assert!(!state_ok(&v));
    }
    #[test]
    fn c2_leaf_wire_v2_scalar_header_uses_closed_subset_and_strict_canonical_fields(){
        let m=fixture(false);let a=&m[0];let v=detached_fields(json!({"kind":"resolve","token":a.token}),a.pair,false,Value::Null);
        assert!(req(v.clone()).is_ok());
        for field in ["distinct_values","paged_values"]{
            let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"][field]=json!({"foreign":true});assert!(req(bad).is_err())
        }
        let mut bad=v.clone();bad["header"]["columns"][0]["resize"]=Value::Null;assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"]["policy"]["editor"]=json!({"text":null});assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"]["policy"]["operators"][0]=json!({"equal":null});assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"]["policy"]["value_kinds"][0]=json!({"null":null});assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"]["policy"]["entry_mode"]=json!({"owner_delayed":null});assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["columns"][0]["inline_filter"]["committed"]["kind"]=json!({"absent":null});assert!(req(bad).is_err());
        let mut bad=v.clone();bad["header"]["inline_filter_profile"]=json!({"b1":null});assert!(req(bad).is_err());
        let mut opaque=v.clone();opaque["header"]["columns"][0]["inline_filter"]["committed"]=json!({"kind":"opaque"});
        opaque["header"]["columns"][0]["inline_filter"].as_object_mut().unwrap().remove("policy");
        opaque["header"]["columns"][0]["filter_active"]=json!(true);opaque["header"]["columns"][0]["filter_summary"]=json!("historical");
        assert!(req(opaque.clone()).is_ok());
        let mut bad=opaque;bad["header"]["columns"][0]["inline_filter"]["committed"]=json!({"kind":"exact","criterion":{"column":"child","operator":"owner_raw","values":[{"kind":"text","value":"protected"}]}});
        assert!(req(bad).is_err()); // historical unsupported must use explicit opaque, retained by owner
        let mut bad=v.clone();bad["header"]["presets"]=json!([{"key":"p","caption":"P","enabled":true}]);assert_eq!(req(bad).unwrap_err(),OUT_OF_RANGE);
        let mut bad=v;bad["header"]["columns"][0]["inline_filter"]["policy"]["operators"]=json!(vec!["equal";13]);
        assert_eq!(req(bad).unwrap_err(),OUT_OF_RANGE);
    }
    #[test]
    fn c2_leaf_wire_v2_same_mount_ack_actual_pair_floor_not_cross_sibling(){
        let m=fixture(false);let a=&m[0];let b=&m[1];let n=next(a.pair,true);let n2=next(n,false);let reg=Some(a.scope.registry);
        let old=receipt(a,100,a.pair,filter());let ack=wrapped_leaf(leaf_terminal(&old,"committed",n));
        let sibling=stable(b,b.pair);
        let exact=state(vec![stable(a,n),sibling.clone()],reg,Value::Null,Value::Null,ack.clone());assert!(state_ok(&exact));
        let mut bad=exact;bad["mounted"][0]=stable(a,a.pair);assert!(!state_ok(&bad));
        // Later held receipt is exact current or genuinely later, never
        // regressed to mount initial; sibling's equal local key irrelevant.
        let r=receipt(a,101,a.pair,select());
        let bad=state(vec![previous(a,a.pair),sibling.clone()],reg,wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,ack.clone());
        assert!(!state_ok(&bad));
        let r=receipt(a,101,n,select());
        let v=state(vec![previous(a,n),sibling.clone()],reg,wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,ack.clone());
        assert!(state_ok(&v));
        let v=state(vec![staged(a,n,n2),sibling.clone()],reg,wrapped_leaf(pending_leaf(&r,"staged",json!("committed"),true)),Value::Null,ack.clone());assert!(state_ok(&v));
        let v=state(vec![stable(a,n2),sibling.clone()],reg,Value::Null,wrapped_leaf(leaf_terminal(&r,"rejected",n2)),ack.clone());
        assert!(!state_ok(&v)); // rejected exact expected, not fabricated successor
        let r=receipt(a,101,n2,select());
        let negative=wrapped_leaf(leaf_terminal(&r,"rejected",n2));
        let v=state(vec![stable(a,n2),sibling.clone()],reg,Value::Null,Value::Null,negative.clone());assert!(state_ok(&v));
        let v=state(vec![stable(a,n),sibling.clone()],reg,Value::Null,Value::Null,negative);assert!(!state_ok(&v));
        let collapsed=|p|json!({"kind":"read","read":read_terminal(a,"collapsed",101,Some(p))});
        // Old full cloned validation is *test oracle only*. Its exact
        // collapsed predicate and V2 progression must agree with the
        // borrowed production validator, including malformed identities.
        let old_predicate=|t:&Terminal|{
            let (Some(m),Some(p))=(&t.publication,t.actual)else{return false};
            if !progression(m,p){return false}
            let mut original=t.clone();original.actual=Some(m.pair);terminal_valid(&original)
        };
        let term:Terminal=serde_json::from_value(read_terminal(a,"collapsed",101,Some(n))).unwrap();
        assert!(read_terminal_valid(&term)&&old_predicate(&term));
        let mut wrong=term.clone();wrong.token.nonce+=1;
        assert_eq!(read_terminal_valid(&wrong),old_predicate(&wrong));assert!(!read_terminal_valid(&wrong));
        let mut wrong=term.clone();wrong.serial=a.serial;
        assert_eq!(read_terminal_valid(&wrong),old_predicate(&wrong));assert!(!read_terminal_valid(&wrong));
        let mut wrong=term.clone();let mut wrong_pair=n;wrong_pair.body.source_epoch+=1;wrong.actual=Some(wrong_pair);
        assert_eq!(read_terminal_valid(&wrong),old_predicate(&wrong));assert!(!read_terminal_valid(&wrong));

        let bad=state(vec![sibling.clone()],reg,Value::Null,collapsed(a.pair),ack.clone());assert!(!state_ok(&bad));
        let exact=state(vec![sibling.clone()],reg,Value::Null,collapsed(n),ack.clone());assert!(state_ok(&exact));
        let newer=state(vec![sibling.clone()],reg,Value::Null,collapsed(n2),ack.clone());assert!(state_ok(&newer));
        let younger=receipt(b,101,b.pair,select());let v=state(vec![stable(a,n),previous(b,b.pair)],reg,
            wrapped_leaf(pending_leaf(&younger,"delivered",Value::Null,false)),Value::Null,ack);assert!(state_ok(&v));
    }
    fn family_stream_witnesses(mut v:Value)->Value{
        for m in v["mounted"].as_array_mut().unwrap(){m["witness"]=witness(1)}v
    }
    fn proof_debt(d:&DebtV2)->FamilyDebtProof<'_>{
        if let Some(r)=d.read.as_ref(){
            let phase=match r.phase{Phase::Issued=>"issued",Phase::Delivered=>"delivered",Phase::Borrowed=>"borrowed",Phase::Returned=>"returned",Phase::Staged=>"staged"};
            FamilyDebtProof::Read(&r.token,phase,r.cancel,r.publication.as_ref())
        }else{let l=d.leaf.as_ref().unwrap();FamilyDebtProof::Leaf(&l.receipt,l.phase,l.effect,l.returned)}
    }
    fn proof_term(t:&TerminalV2)->FamilyTermProof<'_>{
        if let Some(r)=t.read.as_ref(){FamilyTermProof::Read(r)}else{
            let l=t.leaf.as_ref().unwrap();FamilyTermProof::Leaf(&l.receipt,l.outcome,l.actual)
        }
    }
    fn active_family_parity(raw:&[u8],expected:&Value,want:bool){
        // Independent fixture-owned typed expected record. Decode without
        // validate: exact-invalid actor expected data must still fail both.
        let e:LiveStateV2=decode(&bytes(expected)).unwrap();
        let expected_mounts=e.mounted.iter().map(|m|{
            let role=match m.view.role{ViewRole::Stable=>"stable",ViewRole::PreviousPassive=>"previous_passive",ViewRole::Staged=>"staged",ViewRole::AdoptedAwaitAck=>"adopted_await_ack"};
            (&m.publication,role,m.view.actual,m.view.previous,m.view.candidate,m.witness)
        }).collect::<Vec<_>>();
        let d=e.debt.as_ref().map(proof_debt);let t=e.terminal.as_ref().map(proof_term);let a=e.last_ack.as_ref().map(proof_term);
        let old=verify_live_family_state(raw,&e.scope,e.actual,e.registry,&expected_mounts,d,t,a).is_ok();
        let new=verify_live_family_state_active(raw,&e.scope,e.actual,e.registry,&expected_mounts,d,t,a).is_ok();
        assert_eq!(old,want,"old full parse mismatch");assert_eq!(new,old,"active exact stream parity");
    }
    #[test]
    fn c2_live_v2_active_family_single_member_exact_full_oracle(){
        let m=fixture(false);let a=&m[0];let b=&m[1];let reg=Some(a.scope.registry);let an=next(a.pair,false);let bn=next(b.pair,false);
        let old=receipt(a,100,a.pair,select());let prior=wrapped_leaf(leaf_terminal(&old,"committed",an));
        let r=receipt(b,101,b.pair,select());
        let family=|view:Value,debt:Value,term:Value,ack:Value|family_stream_witnesses(state(vec![stable(a,an),view],reg,debt,term,ack));
        // Each legal active role, current debt/terminal and prior distinct
        // sibling leaf coexist in raw. Full baseline and streaming exact
        // verifier are invoked separately, with same independent expected.
        for (phase,effect,returned) in [("issued",Value::Null,false),("delivered",Value::Null,false),("borrowed",Value::Null,false),
            ("borrowed",json!("committed"),false),("returned",json!("not_applied"),true),("returned",json!("committed"),true),("returned",json!("rejected"),true)]{
            let v=family(previous(b,b.pair),wrapped_leaf(pending_leaf(&r,phase,effect,returned)),Value::Null,prior.clone());active_family_parity(&bytes(&v),&v,true);
        }
        let v=family(staged(b,b.pair,bn),wrapped_leaf(pending_leaf(&r,"staged",json!("committed"),true)),Value::Null,prior.clone());active_family_parity(&bytes(&v),&v,true);
        let adopted=json!({"publication":b,"view":{"role":"adopted_await_ack","actual":bn}});
        let v=family(adopted,Value::Null,wrapped_leaf(leaf_terminal(&r,"committed",bn)),prior.clone());active_family_parity(&bytes(&v),&v,true);
        for outcome in ["rejected","cancelled"]{
            let v=family(stable(b,b.pair),Value::Null,wrapped_leaf(leaf_terminal(&r,outcome,b.pair)),prior.clone());active_family_parity(&bytes(&v),&v,true)
        }
        let base=family(previous(b,b.pair),wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,prior.clone());
        active_family_parity(&bytes(&base),&base,true);
        // Same semantic object, reversed actual top member ordering.
        let reversed=format!("{{{}}}",base.as_object().unwrap().iter().collect::<Vec<_>>().into_iter().rev().map(|(k,v)|format!("{}:{}",json!(k),v)).collect::<Vec<_>>().join(","));
        active_family_parity(reversed.as_bytes(),&base,true);
        // Prior current read ACK variant instead of old leaf, including a
        // removed exact descendant publication's newer Collapse ACK.
        let v=family(previous(b,b.pair),wrapped_leaf(pending_leaf(&r,"delivered",Value::Null,false)),Value::Null,
            json!({"kind":"read","read":read_terminal(b,"mounted",b.token.nonce,Some(b.pair))}));active_family_parity(&bytes(&v),&v,true);
        let nested=fixture(true);let na=&nested[0];let nb=&nested[1];let ng=&nested[2];
        let g=receipt(ng,101,ng.pair,select());let nested_v=family_stream_witnesses(state(vec![stable(na,na.pair),stable(nb,nb.pair),previous(ng,ng.pair)],Some(na.scope.registry),
            wrapped_leaf(pending_leaf(&g,"delivered",Value::Null,false)),Value::Null,Value::Null));
        active_family_parity(&bytes(&nested_v),&nested_v,true);
        let after_collapse=family_stream_witnesses(state(vec![stable(na,na.pair),previous(nb,nb.pair)],Some(na.scope.registry),
            wrapped_leaf(pending_leaf(&receipt(nb,101,nb.pair,select()),"delivered",Value::Null,false)),Value::Null,
            json!({"kind":"read","read":read_terminal(ng,"collapsed",100,Some(next(ng.pair,false)))})));
        active_family_parity(&bytes(&after_collapse),&after_collapse,true);
        let mut clock=RootLifetime::new(root(),pair(10),10,10).unwrap();let mut tree=Tree::new(&mut clock).unwrap();tree.enable(cat(&["a","b","c"])).unwrap();
        let aa=mount(&mut tree,Parent::Root(root()),pair(10),"a",11,&["same"]);
        let bb=mount(&mut tree,Parent::Root(root()),pair(10),"b",12,&[]);
        let cc=mount(&mut tree,Parent::Root(root()),pair(10),"c",13,&[]);
        let gg=mount(&mut tree,Parent::Branch(aa.scope.clone()),aa.pair,"same",14,&[]);
        let max=family_stream_witnesses(state(vec![stable(&aa,aa.pair),stable(&bb,bb.pair),stable(&cc,cc.pair),previous(&gg,gg.pair)],Some(aa.scope.registry),
            wrapped_leaf(pending_leaf(&receipt(&gg,101,gg.pair,select()),"delivered",Value::Null,false)),Value::Null,Value::Null));
        assert_eq!(max["mounted"].as_array().unwrap().len(),MAX_MOUNTS);active_family_parity(&bytes(&max),&max,true);
        let mut excess=max.clone();let duplicate_mount=excess["mounted"][0].clone();excess["mounted"].as_array_mut().unwrap().push(duplicate_mount);
        active_family_parity(&bytes(&excess),&max,false);
        // Independent typed-invalid expected proofs (not only mismatched raw).
        let mut semantic=vec![];
        let mut x=base.clone();x["mounted"][0]["view"]["actual"]=json!(a.pair);semantic.push(x); // prior same publication floor
        let mut x=base.clone();x["last_ack"]["leaf"]["receipt"]["serial"]=json!(101);semantic.push(x); // old floor collides with current
        let mut x=base.clone();x["last_ack"]["leaf"]["receipt"]["serial"]=json!(b.serial);semantic.push(x); // old leaf serial aliases younger mounted sibling
        let mut x=base.clone();x["last_ack"]=Value::Null;semantic.push(x); // mounted floor missing
        let mut x=base.clone();x["debt"]["leaf"]["phase"]=json!("uncertain");semantic.push(x);
        let mut x=base.clone();x["debt"]["leaf"]["effect"]=json!("committed");semantic.push(x); // impossible delivered phase
        let mut x=base.clone();x["debt"]["leaf"]["receipt"]["action"]=filter();semantic.push(x); // live selection-only
        let mut x=base.clone();x["last_ack"]["leaf"]["receipt"]["action"]=filter();semantic.push(x);
        let mut x=base.clone();x["mounted"][0]["view"]=json!({"role":"previous_passive","previous":an});semantic.push(x); // other must be stable
        let mut x=base.clone();x["mounted"][0]["witness"]["revision"]=json!(0);semantic.push(x);
        let mut x=base.clone();x["mounted"].as_array_mut().unwrap().swap(0,1);semantic.push(x); // chronology
        let mut x=base.clone();let duplicate_mount=x["mounted"][0].clone();x["mounted"][1]=duplicate_mount;semantic.push(x); // exact duplicate
        let mut x=base.clone();x["actual"]["body"]["source_epoch"]=json!(999);semantic.push(x);
        let mut x=base.clone();x["registry"]=json!(reg.unwrap()+1);semantic.push(x);
        let mut x=base.clone();x["debt"]["leaf"]["receipt"]["branch"]=json!(a.scope);semantic.push(x);
        let mut x=base.clone();x["last_ack"]["leaf"]["receipt"]["root"]["lease"]=json!(1);semantic.push(x);
        let mut x=base.clone();x["enabled"]=json!(false);semantic.push(x);
        let mut x=base.clone();x["version"]=json!(1);semantic.push(x);
        let mut x=base.clone();x["terminal"]=wrapped_leaf(leaf_terminal(&r,"cancelled",b.pair));semantic.push(x);
        let mut x=base.clone();x["debt"]["leaf"]["receipt"]["expected"]=json!(next(b.pair,false));semantic.push(x);
        let mut x=nested_v.clone();x["mounted"][0]["view"]["actual"]=json!(next(na.pair,false));semantic.push(x); // exact nested parent pair
        let mut x=nested_v.clone();x["debt"]=wrapped_leaf(pending_leaf(&receipt(na,101,na.pair,select()),"delivered",Value::Null,false));x["mounted"][0]["view"]=json!({"role":"previous_passive","previous":na.pair});x["mounted"][2]["view"]=json!({"role":"stable","actual":ng.pair});semantic.push(x); // real descendant
        for x in semantic{active_family_parity(&bytes(&x),&x,false)}
        // Typed-valid but wrong raw vs independently retained actor fields.
        let mut x=base.clone();x["mounted"][1]["witness"]=witness(2);active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["debt"]["leaf"]["receipt"]["serial"]=json!(102);active_family_parity(&bytes(&x),&base,false);
        // Malformed names/types/required null/mixed unions/trailing.
        for k in ["version","scope","actual","enabled","registry","mounted","debt","terminal","last_ack"]{
            let mut x=base.clone();x.as_object_mut().unwrap().remove(k);active_family_parity(&bytes(&x),&base,false);
            let mut duplicate=String::from_utf8(bytes(&base)).unwrap();duplicate.pop();duplicate.push_str(&format!(",{}:{}}}",json!(k),base[k]));
            active_family_parity(duplicate.as_bytes(),&base,false);
        }
        for k in ["scope","actual","enabled","mounted","version"]{let mut x=base.clone();x[k]=Value::Null;active_family_parity(&bytes(&x),&base,false)}
        let mut x=base.clone();x["unexpected"]=Value::Null;active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["debt"]["leaf"]["receipt"]["unexpected"]=json!(1);active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["mounted"][1]["view"]["candidate"]=Value::Null;active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["debt"]["read"]=json!({"token":a.token,"phase":"delivered","cancel":false,"publication":null});active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["terminal"]=json!({"kind":"leaf","leaf":null});active_family_parity(&bytes(&x),&base,false);
        let mut x=base.clone();x["debt"]["leaf"]["returned"]=json!("false");active_family_parity(&bytes(&x),&base,false);
        let duplicate=String::from_utf8(bytes(&base)).unwrap().replacen(r#""phase":"delivered""#,r#""phase":"delivered","phase":"delivered""#,1);
        active_family_parity(duplicate.as_bytes(),&base,false);
        let mut trailing=bytes(&base);trailing.extend_from_slice(b"null");active_family_parity(&trailing,&base,false);
        active_family_parity(b"[]",&base,false);active_family_parity(b"",&base,false);
    }
    fn identity_seed_exact(raw:&[u8],seed:IdentitySeed<'_>)->bool{
        let mut d=serde_json::Deserializer::from_slice(raw);
        serde::de::DeserializeSeed::deserialize(seed,&mut d).is_ok_and(|same|same)&&d.end().is_ok()
    }
    fn nested_seed_parity<T:serde::de::DeserializeOwned+PartialEq>(raw:&[u8],expected:&T,seed:IdentitySeed<'_>,want:bool){
        let old=decode::<T>(raw).is_ok_and(|x|&x==expected);let new=identity_seed_exact(raw,seed);
        assert_eq!(old,want,"full named leaf identity oracle");assert_eq!(new,old,"recursive named identity exact parity")
    }
    fn ack_stream_parity(raw:&[u8],expected:&LeafTerminalV2,want:bool){
        let old=verify_core_ack(raw,expected).is_ok();let new=verify_core_ack_active(raw,expected).is_ok();
        assert_eq!(old,want,"full internal ACK oracle");assert_eq!(new,old,"active nested ACK parity")
    }
    #[test]
    fn c2_live_v2_recursive_nested_identity_and_active_ack_full_oracle(){
        let m=fixture(true);let a=&m[0];let b=&m[1];let g=&m[2];let gn=next(g.pair,false);let bn=next(b.pair,false);
        let rv=receipt(g,101,g.pair,select());let r:LeafReceiptV2=decode(&bytes(&rv)).unwrap();
        assert!(r.valid()&&r.mount.token.path.len()==MAX_DEPTH&&matches!(&r.mount.token.parent,Parent::Branch(_)));
        nested_seed_parity(&bytes(&rv),&r,IdentitySeed::Receipt(&r),true);
        let branch=&r.branch;nested_seed_parity(&serde_json::to_vec(branch).unwrap(),branch,IdentitySeed::Branch(branch),true);
        let token=&r.mount.token;nested_seed_parity(&serde_json::to_vec(token).unwrap(),token,IdentitySeed::Token(token),true);
        let publication=&r.mount;nested_seed_parity(&serde_json::to_vec(publication).unwrap(),publication,IdentitySeed::Publication(publication),true);
        for parent in [&a.token.parent,&token.parent]{
            let p=json!(parent);let order=format!("{{\"scope\":{},\"kind\":{}}}",p["scope"],p["kind"]);
            nested_seed_parity(order.as_bytes(),parent,IdentitySeed::Parent(parent),true);
            let mut bad=p.clone();bad["kind"]=if p["kind"]=="root"{json!("branch")}else{json!("root")};nested_seed_parity(&bytes(&bad),parent,IdentitySeed::Parent(parent),false);
            let mut bad=p.clone();bad["scope"]["unexpected"]=Value::Null;nested_seed_parity(&bytes(&bad),parent,IdentitySeed::Parent(parent),false);
            let duplicate=format!("{{\"scope\":{},\"kind\":{},\"kind\":{}}}",p["scope"],p["kind"],p["kind"]);
            nested_seed_parity(duplicate.as_bytes(),parent,IdentitySeed::Parent(parent),false);
        }
        // Deepest paths, actual root/branch named arms and exact required masks.
        for k in ["serial","root","registry","branch","mount","expected","action"]{
            let mut v=rv.clone();v.as_object_mut().unwrap().remove(k);nested_seed_parity(&bytes(&v),&r,IdentitySeed::Receipt(&r),false);
            let mut v=rv.clone();v[k]=Value::Null;nested_seed_parity(&bytes(&v),&r,IdentitySeed::Receipt(&r),false);
        }
        let mut bad=rv.clone();bad["mount"]["token"]["parent"]["scope"]["instance"]=json!({"root":"grid","path":[]});nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let mut bad=rv.clone();bad["mount"]["token"]["parent"]["scope"]["lease"]=Value::Null;nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let mut bad=rv.clone();bad["mount"]["token"]["path"].as_array_mut().unwrap().push(json!({"master_occurrence":"third","relation":"detail"}));nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let mut bad=rv.clone();bad["mount"]["token"]["path"].as_array_mut().unwrap().swap(0,1);nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let mut bad=rv.clone();bad["mount"]["token"]["path"][0]["master_occurrence"]=json!("different");nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let mut bad=rv.clone();bad["mount"]["token"]["path"][0]["unexpected"]=json!(true);nested_seed_parity(&bytes(&bad),&r,IdentitySeed::Receipt(&r),false);
        let dup=String::from_utf8(bytes(&rv)).unwrap().replacen(r#""relation_revision":1"#,r#""relation_revision":1,"relation_revision":1"#,1);nested_seed_parity(dup.as_bytes(),&r,IdentitySeed::Receipt(&r),false);
        let mut trailing=bytes(&rv);trailing.extend_from_slice(b"null");nested_seed_parity(&trailing,&r,IdentitySeed::Receipt(&r),false);
        // Required nullable read terminal fields. Expected read grammar stays
        // exact independently of historical/current family chronology.
        let mut rejected=g.token.clone();rejected.nonce=100;
        let no_pub=Terminal{serial:100,token:rejected,kind:TerminalKind::Rejected,publication:None,actual:None};
        let read=Terminal{serial:100,token:g.token.clone(),kind:TerminalKind::Collapsed,publication:Some(g.clone()),actual:Some(gn)};
        assert!(read_terminal_valid(&no_pub)&&read_terminal_valid(&read));
        for x in [&no_pub,&read]{
            let v=json!(x);nested_seed_parity(&bytes(&v),x,IdentitySeed::ReadTerm(x),true);
            for k in ["publication","actual"]{let mut bad=v.clone();bad.as_object_mut().unwrap().remove(k);nested_seed_parity(&bytes(&bad),x,IdentitySeed::ReadTerm(x),false);}
        }
        // Active family prior leaf B vs newer exact read role, nested target
        // and ClearSelection policy. Existing full family validator is the
        // independent semantic oracle; invalid exact expected still denies.
        let old=wrapped_leaf(leaf_terminal(&receipt(b,100,b.pair,select()),"committed",bn));
        let clear=receipt(g,101,g.pair,json!({"kind":"clear_selection"}));
        let v=family_stream_witnesses(state(vec![stable(a,a.pair),stable(b,bn),previous(g,g.pair)],Some(g.scope.registry),wrapped_leaf(pending_leaf(&clear,"delivered",Value::Null,false)),Value::Null,old));
        active_family_parity(&bytes(&v),&v,true);
        let v=family_stream_witnesses(state(vec![stable(a,a.pair),stable(b,b.pair),previous(g,g.pair)],Some(g.scope.registry),wrapped_leaf(pending_leaf(&clear,"delivered",Value::Null,false)),Value::Null,Value::Null));
        active_family_parity(&bytes(&v),&v,true);
        let mut bad=v.clone();bad["last_ack"]["leaf"]=Value::Null;active_family_parity(&bytes(&bad),&v,false);
        let mut bad=v.clone();bad["debt"]["read"]=Value::Null;active_family_parity(&bytes(&bad),&v,false);
        let mut bad=v.clone();bad["debt"]["leaf"]["receipt"]["mount"]["token"]["parent"]["kind"]=json!("root");active_family_parity(&bytes(&bad),&v,false);
        // Internal live ACK current or historical exact leaf proof, while
        // actual worker continues checking witness/borrow/history separately.
        for (action,pair,outcome) in [(select(),gn,"committed"),(select(),g.pair,"rejected"),(select(),g.pair,"cancelled"),(json!({"kind":"clear_selection"}),gn,"committed")]{
            let rv=receipt(g,101,g.pair,action);let leaf=leaf_terminal(&rv,outcome,pair);let t:LeafTerminalV2=decode(&bytes(&leaf)).unwrap();
            let ack=env(json!({"kind":"ack","terminal":wrapped_leaf(leaf)}),2);ack_stream_parity(&bytes(&ack),&t,true);
            let reorder=format!("{{\"detail_tree\":{},\"op\":\"detail_tree\"}}",ack["detail_tree"]);ack_stream_parity(reorder.as_bytes(),&t,true);
            for k in ["op","detail_tree"]{let mut x=ack.clone();x.as_object_mut().unwrap().remove(k);ack_stream_parity(&bytes(&x),&t,false);}
            for k in ["version","kind","terminal"]{let mut x=ack.clone();x["detail_tree"].as_object_mut().unwrap().remove(k);ack_stream_parity(&bytes(&x),&t,false);}
            let mut x=ack.clone();x["detail_tree"]["terminal"]["read"]=Value::Null;ack_stream_parity(&bytes(&x),&t,false);
            let mut x=ack.clone();x["detail_tree"]["terminal"]["kind"]=json!("read");ack_stream_parity(&bytes(&x),&t,false);
            let mut x=ack.clone();x["detail_tree"]["witness"]=witness(1);ack_stream_parity(&bytes(&x),&t,false);
            let mut x=ack.clone();x["detail_tree"]["terminal"]["leaf"]["receipt"]["mount"]["token"]["parent"]["scope"]["unexpected"]=json!(1);ack_stream_parity(&bytes(&x),&t,false);
            let dup=String::from_utf8(bytes(&ack)).unwrap().replacen(r#""version":2"#,r#""version":2,"version":2"#,1);ack_stream_parity(dup.as_bytes(),&t,false);
            let mut tail=bytes(&ack);tail.extend_from_slice(b"null");ack_stream_parity(&tail,&t,false);
            // Exact but malformed actor expected data: neither parser yields
            // a valid typed proof, not an equality-only acceptance.
            let mut bad=t.clone();bad.receipt.branch.registry+=1;
            let raw=env(json!({"kind":"ack","terminal":wrapped_leaf(json!(bad))}),2);ack_stream_parity(&bytes(&raw),&bad,false);
        }
        // Old non-live filter proof remains valid only in its old scope.
        let f=receipt(g,101,g.pair,filter());let term=leaf_terminal(&f,"committed",next(g.pair,true));let t:LeafTerminalV2=decode(&bytes(&term)).unwrap();
        let raw=bytes(&env(json!({"kind":"ack","terminal":wrapped_leaf(term)}),2));assert!(verify_core_ack(&raw,&t).is_ok());assert!(verify_core_ack_active(&raw,&t).is_err());
        // Escaped/Unicode real key strings still typed and compared; a large
        // key is never accepted as a different expected target/path.
        let mut escaped=rv.clone();escaped["action"]["target"]["row"]=json!("Ю\\\"字");let er:LeafReceiptV2=decode(&bytes(&escaped)).unwrap();assert!(er.valid());nested_seed_parity(&bytes(&escaped),&er,IdentitySeed::Receipt(&er),true);nested_seed_parity(&bytes(&escaped),&r,IdentitySeed::Receipt(&r),false);
    }
    #[test]
    fn c2_live_v2_nested_identity_meter_whole_leaf_and_descriptor_graph(){
        struct Independent;
        impl IdentityMeasure for Independent{fn measure<T:serde::Serialize>(&mut self,v:&T)->Result<usize,Code>{Ok(serde_json::to_vec(v).map_err(|_|INVALID_SCHEMA)?.len())}}
        let m=fixture(true);let g=&m[2];let r:LeafReceiptV2=decode(&bytes(&receipt(g,101,g.pair,select()))).unwrap();let term=FamilyTermProof::Leaf(&r,Outcome::Committed,next(g.pair,false));
        let mut max=0usize;
        macro_rules! size{($($v:expr),+)=>{$(max=max.max(serde_json::to_vec($v).unwrap().len());)+}}
        size!(&r.root,&r.serial,&r.registry,&r.expected,&r.action,&r.branch.root,&r.branch.registry,&r.branch.lease,&r.branch.source_incarnation,
            &r.mount.serial,&r.mount.pair,&r.mount.token.root,&r.mount.token.registry,&r.mount.token.nonce,&r.mount.token.parent_pair,&r.mount.token.relation_revision,
            &r.mount.scope.root,&r.mount.scope.registry,&r.mount.scope.lease,&r.mount.scope.source_incarnation,&V2,&RequestKind::Ack,&UnionKind::Leaf,&Outcome::Committed,&next(g.pair,false),&"detail_tree",&"branch");
        for p in r.branch.path.iter().chain(r.mount.scope.path.iter()).chain(r.mount.token.path.iter()){size!(p);}
        let Parent::Branch(parent)=&r.mount.token.parent else{panic!("nested expected")};size!(&parent.root,&parent.registry,&parent.lease,&parent.source_incarnation);
        for p in &parent.path{size!(p);}
        let measured=active_ack_nested_peak(&mut Independent,term).unwrap();assert_eq!(measured.member,max);
        let rpeak=IdentitySeed::Receipt(&r).peak(&mut Independent).unwrap();assert!(measured.descriptor>rpeak.descriptor&&rpeak.descriptor>=identity_named_frame());
        let family=active_family_nested_peak(&mut Independent,&r.root,pair(10),Some(r.registry),None,Some(term),None).unwrap();assert!(family.member<=measured.member&&family.descriptor>=rpeak.descriptor);
        // No prospective fit claim. Long actual logical fields grow the
        // whole owned typed leaf; exact cap no-mint remains existing test.
        let mut long=r.clone();if let Some(BodyTarget::Cell{row,..})=long.action.target.as_mut(){*row="\\".repeat(256)}else{panic!("exact cell target")}
        let x=IdentitySeed::Receipt(&long).peak(&mut Independent).unwrap();assert!(x.member>=serde_json::to_vec(&long.action).unwrap().len()&&x.member>rpeak.member);
    }
}

// Actual private-worker held readback proof. Structural parser remains
// compile-excluded; no authority or public dispatch from this helper.
pub(in crate::owner_header::detail_tree_model) fn verify_private_read(b:&[u8],m:&Publication,p:PairStamp,role:&str)->Result<(),Code>{
    let v=parse_child_v2(b)?;
    let exact=match role{"load_staged"=>v.role==ChildRole::LoadStaged,"staged"=>v.role==ChildRole::Staged,
        "adopted_await_ack"=>v.role==ChildRole::AdoptedAwaitAck,"stable"=>v.role==ChildRole::Stable,_=>false};
    if !exact||v.publication!=*m||v.token!=m.token||v.pair!=p{return Err(crate::STALE)}
    Ok(())
}

// Held actual callback receipt envelope; closed and bounded, no live route.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CoreEventV2{version:u16,#[serde(deserialize_with="h::named")]receipt:LeafReceiptV2}
pub(in crate::owner_header::detail_tree_model) fn parse_core_event(b:&[u8])->Result<LeafReceiptV2,Code>{
    if b.len()>super::super::CONTROL_CHARGE{return Err(OUT_OF_RANGE)}
    let v:CoreEventV2=decode(b)?;
    if v.version!=2||!v.receipt.valid(){return Err(INVALID_SCHEMA)}Ok(v.receipt)
}
// Held root core canonical typed receipt/readback; no live route or mint.
pub(in crate::owner_header::detail_tree_model) fn verify_core_receipt(b:&[u8],r:&LeafReceiptV2)->Result<(),Code>{
    let v:LeafReceiptV2=decode(b)?;if !v.valid()||&v!=r{return Err(crate::STALE)}Ok(())
}
pub(in crate::owner_header::detail_tree_model) fn verify_core_state(b:&[u8],r:&LeafReceiptV2,
    debt:Option<(LeafPhase,Option<Effect>,bool)>,terminal:Option<(Outcome,PairStamp)>,last_ack:Option<(Outcome,PairStamp)>)->Result<(),Code>{
    let v=parse_leaf_state_v2(b)?;
    if v.receipt!=*r||v.debt.as_ref().map(|d|(d.phase,d.effect,d.returned))!=debt||
        v.terminal.as_ref().map(|t|(t.outcome,t.actual))!=terminal||v.last_ack.as_ref().map(|t|(t.outcome,t.actual))!=last_ack{return Err(crate::STALE)}
    // parse_leaf_state_v2 already independently compares every nested receipt
    // against the outer receipt and rejects invalid version/phase/shape.
    Ok(())
}
pub(in crate::owner_header::detail_tree_model) fn verify_core_child(b:&[u8],r:&LeafReceiptV2,p:PairStamp,role:&str)->Result<(),Code>{
    let x=parse_leaf_child_v2(b)?;
    let exact=match role{"previous_passive"=>x.role==ChildRole::PreviousPassive,"staged"=>x.role==ChildRole::Staged,
       "adopted_await_ack"=>x.role==ChildRole::AdoptedAwaitAck,_=>false};
    if !exact||x.receipt!=*r||x.pair!=p{return Err(crate::STALE)}Ok(())
}
pub(in crate::owner_header::detail_tree_model) fn verify_core_ack(b:&[u8],t:&LeafTerminalV2)->Result<(),Code>{
    let v=parse_request_v2(b)?;
    if v.kind!=RequestKind::Ack||v.terminal.as_ref().is_none_or(|x|x.kind!=UnionKind::Leaf||x.read.is_some()||x.leaf.as_ref()!=Some(t)){return Err(crate::STALE)}
    Ok(())
}
