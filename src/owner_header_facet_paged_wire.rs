// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Held typed grouped/paged owner packet and actual pure model dispatch.
//! Paired candidate on existing owner_header_wire; matched generated semantic and renderer required before load.
use super::*;
use super::super::{named,bounded_named,Object};
use super::super::filter::{FilterPolicy,FilterEditor,FacetSelectorKind};
use serde::{Deserialize,Deserializer,Serialize};
const MAX_PACKET:usize=4*1024*1024;
const MAX_CONTROL:usize=64*1024;
fn nullable<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{Option::<T>::deserialize(d)}
fn nullable_named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{Option::<Object<T>>::deserialize(d).map(|x|x.map(|v|v.0))}
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{named(d).map(Some)}
fn bounded_nodes<'de,D:Deserializer<'de>>(d:D)->Result<Vec<NodeWire>,D::Error>{bounded_named::<D,NodeWire,PAGE_LIMIT>(d)}
fn bounded_rules<'de,D:Deserializer<'de>>(d:D)->Result<Vec<RuleWire>,D::Error>{bounded_named::<D,RuleWire,RULE_LIMIT>(d)}
fn finite_universe<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<SelectorWire>>,D::Error>{
    // Present field must be a bounded sequence; explicit null is not absent.
    bounded_named::<D,SelectorWire,FINITE_LIMIT>(d).map(Some)
}
fn bounded_gestures<'de,D:Deserializer<'de>>(d:D)->Result<Vec<GestureWire>,D::Error>{bounded_named::<D,GestureWire,GESTURE_LIMIT>(d)}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
enum GroupWire{PagedFlat,CivilDateYmd,CivilDateYmdFinite}
impl GroupWire{
    fn model(self)->Grouping{match self{Self::PagedFlat=>Grouping::FlatPaged,Self::CivilDateYmd=>Grouping::CivilDateYmd,Self::CivilDateYmdFinite=>Grouping::CivilDateYmdFinite}}
    fn of(g:Grouping)->Self{match g{Grouping::FlatPaged=>Self::PagedFlat,Grouping::CivilDateYmd=>Self::CivilDateYmd,Grouping::CivilDateYmdFinite=>Self::CivilDateYmdFinite}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ProfileWire{
    grouping:GroupWire,grouping_id:String,catalog_revision:u64,catalog_fingerprint:String,
    allow_include:bool,allow_exclude:bool,allow_match_none:bool,max_rules:u16,value_kinds:Vec<FilterValueKind>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="finite_universe")]finite_universe:Option<Vec<SelectorWire>>,
}
impl ProfileWire{
    pub(crate) fn is_finite(&self)->bool{self.grouping==GroupWire::CivilDateYmdFinite}
    pub(crate) fn finite_universe_matches(&self,b:&Self)->bool{self.finite_universe==b.finite_universe}
    // Exact raw enum Vec allocation (valid finite typed Day/Null has no
    // dynamic child) and canonical wire field. Called with validated policy.
    fn finite_raw_cost(&self)->Result<usize,Code>{
        let Some(u)=&self.finite_universe else{return Ok(0)};
        if u.capacity()>FINITE_LIMIT{return Err(OUT_OF_RANGE)}
        let mut bytes=std::mem::size_of::<Option<Vec<SelectorWire>>>().saturating_add(u.capacity().saturating_mul(std::mem::size_of::<SelectorWire>()))
            .saturating_add(r#""finite_universe":[],"#.len()).saturating_add(u.len().saturating_sub(1));
        for s in u{
            let n=match s{SelectorWire::Value{value:FilterScalar::Null}=>r#"{"kind":"value","value":{"kind":"null"}}"#.len(),
                SelectorWire::Day{year,month,day}=>Selector::Day(*year,*month,*day).finite_wire_len(),_=>return Err(INVALID_SCHEMA)};
            bytes=bytes.checked_add(n).ok_or(OUT_OF_RANGE)?;
        }
        if bytes>PROOF_BYTES{return Err(OUT_OF_RANGE)}Ok(bytes)
    }
    fn policy(&self,actual:&FilterPolicy,clear_allowed:bool)->Result<Policy,Code>{
        actual.validate(clear_allowed)?;
        if actual.editor!=FilterEditor::Facet||actual.value_kinds!=self.value_kinds{return Err(INVALID_SCHEMA)}
        if self.finite_universe.is_some()!=self.is_finite(){return Err(INVALID_SCHEMA)}
        let raw_cost=self.finite_raw_cost()?;
        // Construction has raw Vec + actual temporary typed Vec and boxed
        // conversion result (charge both before returning any policy).
        let mut conversion=0usize;
        let finite_universe=if let Some(u)=&self.finite_universe{
            if u.len()>FINITE_LIMIT||u.len()>self.max_rules as usize{return Err(INVALID_SCHEMA)}
            let v=u.iter().map(|s|{
                let leaf=s.model(Grouping::CivilDateYmdFinite)?;
                if !leaf.finite_leaf(){return Err(INVALID_SCHEMA)}Ok(leaf)
            }).collect::<Result<Vec<_>,Code>>()?;
            if v.capacity()>FINITE_LIMIT{return Err(OUT_OF_RANGE)}
            conversion=std::mem::size_of::<Vec<Selector>>().saturating_add(v.capacity().saturating_mul(std::mem::size_of::<Selector>()));
            Some(v.into_boxed_slice())
        }else{None};
        let p=Policy{clear:clear_allowed,match_none:self.allow_match_none,allow_include:self.allow_include,
            allow_exclude:self.allow_exclude,max_rules:self.max_rules,value_kinds:self.value_kinds.clone(),finite_universe};
        p.validate_for(self.grouping.model())?;
        if raw_cost.saturating_add(conversion).saturating_add(p.finite_cost())>PROOF_BYTES{return Err(OUT_OF_RANGE)}
        // First held portable Facet profile retains existing one non-null
        // kind plus optional Null. Profile value_kinds must match actual
        // Facet policy in future root actor.
        let nonnull:Vec<_>=p.value_kinds.iter().copied().filter(|k|*k!=FilterValueKind::Null).collect();
        if nonnull.len()!=1||matches!(self.grouping,GroupWire::CivilDateYmd|GroupWire::CivilDateYmdFinite)&&nonnull[0]!=FilterValueKind::Date||
            !valid_key(&self.grouping_id)||self.catalog_revision==0||self.catalog_fingerprint.len()!=64||
            !self.catalog_fingerprint.bytes().all(|b|b.is_ascii_digit()||(b'a'..=b'f').contains(&b)){return Err(INVALID_SCHEMA)}
        Ok(p)
    }
    pub(crate) fn validate_projection(&self,actual:&FilterPolicy,clear_allowed:bool,total:&mut usize)->Result<(),Code>{
        self.policy(actual,clear_allowed)?;
        // Finite numerical/Null selectors contribute zero payload text,
        // but the full serialized Header and raw vector are still reserved.
        super::super::text(&self.grouping_id,total)?;super::super::text(&self.catalog_fingerprint,total)
    }
    pub(crate) fn stable_matches(&self,other:&Self)->bool{
        self.grouping==other.grouping&&self.grouping_id==other.grouping_id&&self.allow_include==other.allow_include&&
            self.allow_exclude==other.allow_exclude&&self.allow_match_none==other.allow_match_none&&
            self.max_rules==other.max_rules&&self.value_kinds==other.value_kinds
    }
    pub(crate) fn catalogue_identity(&self)->(&str,&str,u64,&str){
        (match self.grouping{GroupWire::PagedFlat=>"paged_flat",GroupWire::CivilDateYmd=>"civil_date_ymd",GroupWire::CivilDateYmdFinite=>"civil_date_ymd_finite"},&self.grouping_id,self.catalog_revision,&self.catalog_fingerprint)
    }
    pub(crate) fn readback(&self,p:&PredicateWire)->Result<(),Code>{
        p.model_group(&self.grouping_id,self.grouping.model()).map(|_|())
    }
    pub(crate) fn applicable(&self,p:&PredicateWire,actual:&FilterPolicy,clear_allowed:bool)->Result<(),Code>{
        let policy=self.policy(actual,clear_allowed)?;
        let p=p.model_group(&self.grouping_id,self.grouping.model())?;
        if !policy.editable(p.mode,&p.rules){return Err(INVALID_SCHEMA)}Ok(())
    }
    fn catalogue(&self,scope:Scope,pair:PairStamp,column:String,session:u64)->Result<CatalogueId,Code>{
        let id=CatalogueId{scope,pair,column,grouping_id:self.grouping_id.clone(),grouping:self.grouping.model(),
            choices_revision:pair.header.choices,catalog_revision:self.catalog_revision,fingerprint:self.catalog_fingerprint.clone(),session};
        id.validate()?;Ok(id)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(tag="kind",rename_all="snake_case",deny_unknown_fields)]
enum SelectorWire{
    Value{value:FilterScalar},Year{year:u16},Month{year:u16,month:u8},Day{year:u16,month:u8,day:u8},
}
impl SelectorWire{
    fn model(&self,g:Grouping)->Result<Selector,Code>{
        let s=match self{
            Self::Value{value}=>Selector::Value(FacetSelector{kind:FacetSelectorKind::Value,value:value.clone()}),
            Self::Year{year}=>Selector::Year(*year),Self::Month{year,month}=>Selector::Month(*year,*month),
            Self::Day{year,month,day}=>Selector::Day(*year,*month,*day),
        };s.validate(g)?;Ok(s)
    }
    fn of(s:&Selector)->Self{match s{
        Selector::Value(x)=>Self::Value{value:x.value.clone()},Selector::Year(year)=>Self::Year{year:*year},
        Selector::Month(year,month)=>Self::Month{year:*year,month:*month},Selector::Day(year,month,day)=>Self::Day{year:*year,month:*month,day:*day},
    }}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct RuleWire{#[serde(deserialize_with="named")]selector:SelectorWire,include:bool}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PredicateWire{grouping_id:String,mode:FacetMode,#[serde(deserialize_with="bounded_rules")]rules:Vec<RuleWire>}
impl PredicateWire{
    fn model(&self,id:&CatalogueId)->Result<Predicate,Code>{
        let p=self.model_group(&id.grouping_id,id.grouping)?;p.validate(id)?;Ok(p)
    }
    fn model_group(&self,grouping_id:&str,grouping:Grouping)->Result<Predicate,Code>{
        let p=Predicate{grouping_id:self.grouping_id.clone(),mode:self.mode,
            rules:self.rules.iter().map(|r|Ok(Rule{selector:r.selector.model(grouping)?,include:r.include})).collect::<Result<_,Code>>()?};
        p.validate_group(grouping_id,grouping)?;Ok(p)
    }
    // Without authoritative profile the durable criterion is structurally
    // checked only. Null-only/empty MatchNone are grouping-independent;
    // non-null value selectors never alias a civil date period.
    pub(crate) fn validate_unscoped(&self)->Result<(),Code>{
        let grouping=if self.rules.iter().any(|r|!matches!(r.selector,SelectorWire::Value{..})){Grouping::CivilDateYmd}else{Grouping::FlatPaged};
        self.model_group(&self.grouping_id,grouping)?;
        if serde_json::to_vec(self).map_err(|_|INVALID_SCHEMA)?.len()>MAX_PACKET{return Err(OUT_OF_RANGE)}
        Ok(())
    }
    pub(crate) fn count_text(&self,total:&mut usize)->Result<(),Code>{
        super::super::text(&self.grouping_id,total)?;
        for r in &self.rules{
            if let SelectorWire::Value{value}=&r.selector{FacetSelector{kind:FacetSelectorKind::Value,value:value.clone()}.count_text(total)?}
        }Ok(())
    }
    pub(crate) fn mode(&self)->FacetMode{self.mode}
    pub(crate) fn rule_count(&self)->usize{self.rules.len()}
    pub(crate) fn matches_none(&self)->bool{self.mode==FacetMode::MatchNone}
    fn of(p:&Predicate)->Self{Self{grouping_id:p.grouping_id.clone(),mode:p.mode,
        rules:p.rules.iter().map(|r|RuleWire{selector:SelectorWire::of(&r.selector),include:r.include}).collect()}}
}
// Detached criterion packet for compatibility and local proof tests; production uses the shared FilterCriterion.
#[cfg(test)]
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct CriterionWire{column:String,operator:String,values:Vec<FilterScalar>,#[serde(deserialize_with="named")]paged_selection:PredicateWire}
#[cfg(test)]
impl CriterionWire{
    fn model(&self,id:&CatalogueId)->Result<Predicate,Code>{
        if self.column!=id.column||self.operator!="facet_set"||!self.values.is_empty(){return Err(INVALID_SCHEMA)}
        self.paged_selection.model(id)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct CatalogueWire{
    #[serde(deserialize_with="named")]scope:Scope,#[serde(deserialize_with="named")]pair:PairStamp,
    column:String,grouping_id:String,grouping:GroupWire,choices_revision:u64,catalog_revision:u64,catalog_fingerprint:String,session:u64,
}
impl CatalogueWire{
    fn model(&self)->Result<CatalogueId,Code>{
        let id=CatalogueId{scope:self.scope.clone(),pair:self.pair,column:self.column.clone(),grouping_id:self.grouping_id.clone(),
            grouping:self.grouping.model(),choices_revision:self.choices_revision,catalog_revision:self.catalog_revision,
            fingerprint:self.catalog_fingerprint.clone(),session:self.session};
        id.validate()?;Ok(id)
    }
    fn of(id:&CatalogueId)->Self{Self{scope:id.scope.clone(),pair:id.pair,column:id.column.clone(),grouping_id:id.grouping_id.clone(),
        grouping:GroupWire::of(id.grouping),choices_revision:id.choices_revision,catalog_revision:id.catalog_revision,catalog_fingerprint:id.fingerprint.clone(),session:id.session}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct QueryWire{#[serde(deserialize_with="nullable_named")]parent:Option<SelectorWire>,search:String}
impl QueryWire{
    fn model(&self,g:Grouping)->Result<Query,Code>{
        let q=Query{parent:self.parent.as_ref().map(|s|s.model(g)).transpose()?,search:self.search.clone()};
        if !q.valid()||q.parent.as_ref().is_some_and(|p|!p.branch()){return Err(INVALID_SCHEMA)}Ok(q)
    }
    fn of(q:&Query)->Self{Self{parent:q.parent.as_ref().map(SelectorWire::of),search:q.search.clone()}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct TokenWire{
    #[serde(deserialize_with="named")]catalogue:CatalogueWire,nonce:u64,#[serde(deserialize_with="named")]query:QueryWire,
    #[serde(deserialize_with="nullable")]cursor:Option<String>,limit:u16,
}
impl TokenWire{
    #[cfg(windows)]pub(crate) fn session(&self)->u64{self.catalogue.session} // exact worker-minted token identity
    fn model(&self)->Result<ReadToken,Code>{
        let id=self.catalogue.model()?;let query=self.query.model(id.grouping)?;
        if self.nonce==0||self.limit as usize!=PAGE_LIMIT||self.cursor.as_deref().is_some_and(|x|!good_cursor(x)){return Err(INVALID_SCHEMA)}
        Ok(ReadToken{id,nonce:self.nonce,query,cursor:self.cursor.clone(),limit:self.limit})
    }
    fn of(t:&ReadToken)->Self{Self{catalogue:CatalogueWire::of(&t.id),nonce:t.nonce,query:QueryWire::of(&t.query),cursor:t.cursor.clone(),limit:t.limit}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct NodeWire{
    key:String,#[serde(deserialize_with="named")]selector:SelectorWire,caption:String,enabled:bool,whole_subtree:bool,
    #[serde(deserialize_with="nullable")]row_count:Option<u64>,
}
impl NodeWire{
    fn model(&self,g:Grouping)->Result<Node,Code>{
        let n=Node{key:self.key.clone(),selector:self.selector.model(g)?,caption:self.caption.clone(),enabled:self.enabled,
            whole_subtree:self.whole_subtree,row_count:self.row_count};
        if !valid_key(&n.key)||n.caption.contains('\0')||n.caption.encode_utf16().count()>512||
            n.whole_subtree&&(!n.selector.branch()||!n.enabled){return Err(INVALID_SCHEMA)}Ok(n)
    }
    fn of(n:&Node)->Self{Self{key:n.key.clone(),selector:SelectorWire::of(&n.selector),caption:n.caption.clone(),enabled:n.enabled,whole_subtree:n.whole_subtree,row_count:n.row_count}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct PageWire{
    #[serde(deserialize_with="bounded_nodes")]nodes:Vec<NodeWire>,#[serde(deserialize_with="nullable")]total:Option<u64>,
    #[serde(deserialize_with="nullable")]next_cursor:Option<String>,complete:bool,
}
impl PageWire{
    fn model(&self,t:ReadToken)->Result<Page,Code>{
        if self.nodes.len()>PAGE_LIMIT||self.complete!=self.next_cursor.is_none()||self.next_cursor.as_deref().is_some_and(|v|!good_cursor(v)){return Err(INVALID_SCHEMA)}
        let nodes=self.nodes.iter().map(|n|n.model(t.id.grouping)).collect::<Result<Vec<_>,Code>>()?;
        if nodes.iter().any(|n|n.selector.parent()!=t.query.parent){return Err(INVALID_SCHEMA)}
        Ok(Page{token:t,nodes,total:self.total,next:self.next_cursor.clone(),complete:self.complete})
    }
    fn of(p:&Page)->Self{Self{nodes:p.nodes.iter().map(NodeWire::of).collect(),total:p.total,next_cursor:p.next.clone(),complete:p.complete}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PublicationWire{#[serde(deserialize_with="named")]token:TokenWire,serial:u64}
impl PublicationWire{
    fn model(&self)->Result<Publication,Code>{if self.serial==0{return Err(INVALID_SCHEMA)}Ok(Publication{token:self.token.model()?,serial:self.serial})}
    fn of(p:&Publication)->Self{Self{token:TokenWire::of(&p.token),serial:p.serial}}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
enum TerminalKind{Resolved,Rejected,Cancelled}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct TerminalWire{
    #[serde(deserialize_with="named")]token:TokenWire,kind:TerminalKind,
    #[serde(deserialize_with="nullable_named")]publication:Option<PublicationWire>,
}
impl TerminalWire{
    fn validate(&self)->Result<(),Code>{
        let t=self.token.model()?;
        match(self.kind,&self.publication){
            (TerminalKind::Resolved,Some(p)) if p.model()?.token==t=>Ok(()),
            (TerminalKind::Rejected|TerminalKind::Cancelled,None)=>Ok(()),_=>Err(INVALID_SCHEMA)
        }
    }
    fn positive(p:&Publication)->Self{Self{token:TokenWire::of(&p.token),kind:TerminalKind::Resolved,publication:Some(PublicationWire::of(p))}}
    fn negative(t:&ReadToken,kind:TerminalKind)->Self{Self{token:TokenWire::of(t),kind,publication:None}}
}

#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
enum ReadPhase{Issued,Begun,Retiring}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct PendingWire{#[serde(deserialize_with="named")]token:TokenWire,phase:ReadPhase}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
enum PublicationPhase{PendingAdoption,Adopted}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct PublishedWire{#[serde(deserialize_with="named")]identity:PublicationWire,phase:PublicationPhase}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct StateWire{
    #[serde(deserialize_with="named")]scope:Scope,
    #[serde(deserialize_with="nullable_named")]catalogue:Option<CatalogueWire>,
    #[serde(deserialize_with="nullable_named")]pending:Option<PendingWire>,
    #[serde(deserialize_with="nullable_named")]publication:Option<PublishedWire>,
    #[serde(deserialize_with="nullable_named")]terminal:Option<TerminalWire>,
    #[serde(deserialize_with="nullable_named")]last_ack:Option<TerminalWire>,
    retired:bool,
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PageResponseWire{#[serde(deserialize_with="named")]publication:PublicationWire,#[serde(deserialize_with="named")]page:PageWire}
impl StateWire{
    fn validate(&self)->Result<(),Code>{
        if !self.scope.valid(){return Err(INVALID_SCHEMA)}
        let Some(catalogue)=&self.catalogue else{
            return if !self.retired&&self.pending.is_none()&&self.publication.is_none()&&self.terminal.is_none()&&self.last_ack.is_none(){Ok(())}else{Err(INVALID_SCHEMA)}
        };
        let id=catalogue.model()?;
        if id.scope!=self.scope{return Err(INVALID_SCHEMA)}
        if let Some(p)=&self.pending{
            if p.token.model()?.id!=id||self.publication.is_some()||self.terminal.is_some()||
                (p.phase==ReadPhase::Retiring)!=self.retired{return Err(INVALID_SCHEMA)}
        }
        if let Some(p)=&self.publication{
            if self.retired||p.identity.model()?.token.id!=id{return Err(INVALID_SCHEMA)}
            match(p.phase.clone(),&self.terminal){
                (PublicationPhase::PendingAdoption,None)=>{},
                (PublicationPhase::Adopted,Some(t)) if t.kind==TerminalKind::Resolved&&t.publication.as_ref()==Some(&p.identity)=>{},
                _=>return Err(INVALID_SCHEMA),
            }
        }
        if let Some(t)=&self.terminal{
            t.validate()?;if t.token.model()?.id!=id{return Err(INVALID_SCHEMA)}
            if (t.kind==TerminalKind::Resolved)!=self.publication.is_some(){return Err(INVALID_SCHEMA)}
        }
        if let Some(t)=&self.last_ack{
            t.validate()?;if t.token.model()?.id!=id{return Err(INVALID_SCHEMA)}
            let current=self.pending.as_ref().map(|p|p.token.nonce).or_else(||self.publication.as_ref().map(|p|p.identity.token.nonce))
                .or_else(||self.terminal.as_ref().map(|p|p.token.nonce));
            if current.is_some_and(|n|t.token.nonce>=n){return Err(INVALID_SCHEMA)}
        }
        Ok(())
    }
}
impl PageResponseWire{fn validate(&self)->Result<(),Code>{self.page.model(self.publication.model()?.token).map(|_|())}}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Fields{
    kind:String,#[serde(default,deserialize_with="present")]scope:Option<Scope>,
    #[serde(default,deserialize_with="present")]token:Option<TokenWire>,
    #[serde(default,deserialize_with="present")]page:Option<PageWire>,
    #[serde(default,deserialize_with="present")]publication:Option<PublicationWire>,
    #[serde(default,deserialize_with="present")]terminal:Option<TerminalWire>,
}
#[cfg(test)]
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope{op:String,#[serde(deserialize_with="named")]paged_facet:Fields}
#[derive(Debug)]
pub(crate) enum Request{State(Scope),Begin(ReadToken),Resolve(Page),Page(Publication),Adopt(Publication),Reject(ReadToken),Cancel(ReadToken),Ack(TerminalWire)}
#[cfg(test)]
pub(crate) fn parse(b:&[u8])->Result<Request,Code>{
    if b.len()>MAX_PACKET{return Err(OUT_OF_RANGE)}
    let Object(w)=serde_json::from_slice::<Object<Envelope>>(b).map_err(|_|INVALID_SCHEMA)?;
    if w.op!="paged_facet"{return Err(INVALID_SCHEMA)}
    parse_fields(w.paged_facet,b.len())
}
pub(crate) fn parse_fields(fields:Fields,length:usize)->Result<Request,Code>{
    if length>MAX_PACKET{return Err(OUT_OF_RANGE)}
    let Fields{kind,scope,token,page,publication,terminal}=fields;
    use Request::*;
    let r=match(kind.as_str(),scope,token,page,publication,terminal){
        ("state",Some(s),None,None,None,None)if s.valid()=>State(s),
        ("begin",None,Some(t),None,None,None)=>Begin(t.model()?),
        ("resolve",None,Some(t),Some(p),None,None)=>Resolve(p.model(t.model()?)?),
        ("page",None,None,None,Some(p),None)=>Page(p.model()?),
        ("adopt",None,None,None,Some(p),None)=>Adopt(p.model()?),
        ("reject",None,Some(t),None,None,None)=>Reject(t.model()?),
        ("cancel",None,Some(t),None,None,None)=>Cancel(t.model()?),
        ("ack",None,None,None,None,Some(t))=>{t.validate()?;Ack(t)},
        _=>return Err(INVALID_SCHEMA),
    };
    if !matches!(r,Resolve(_))&&length>MAX_CONTROL{return Err(OUT_OF_RANGE)}Ok(r)
}
impl Request{
    pub(crate) fn read_only(&self)->bool{matches!(self,Self::State(_)|Self::Page(_))}
    pub(crate) fn requires_current(&self)->bool{matches!(self,Self::Begin(_)|Self::Resolve(_)|Self::Adopt(_))}
    pub(crate) fn scope(&self)->&Scope{
        match self{Self::State(s)=>s,Self::Begin(t)|Self::Reject(t)|Self::Cancel(t)=>&t.id.scope,
            Self::Resolve(p)=>&p.token.id.scope,Self::Page(p)|Self::Adopt(p)=>&p.token.id.scope,Self::Ack(t)=>&t.token.catalogue.scope}
    }
    pub(crate) fn session(&self)->Option<u64>{
        match self{Self::Begin(t)|Self::Reject(t)|Self::Cancel(t)=>Some(t.id.session),
            Self::Resolve(p)=>Some(p.token.id.session),Self::Page(p)|Self::Adopt(p)=>Some(p.token.id.session),
            Self::Ack(t)=>Some(t.token.catalogue.session),Self::State(_)=>None}
    }
    pub(crate) fn positive_ack(&self)->bool{matches!(self,Self::Ack(t)if t.kind==TerminalKind::Resolved)}
    fn return_token(&self)->Option<&ReadToken>{
        match self{Self::Resolve(p)=>Some(&p.token),Self::Reject(t)|Self::Cancel(t)=>Some(t),_=>None}
    }
}
fn read_response<T:Serialize>(v:&T)->Result<Option<Vec<u8>>,Code>{
    let b=serde_json::to_vec(v).map_err(|_|INVALID_SCHEMA)?;
    if b.len()>MAX_PACKET{return Err(OUT_OF_RANGE)}Ok(Some(b))
}
struct HeldActor{
    session:Session,negative:Option<TerminalWire>,last_ack:Option<TerminalWire>,
    root_outside:usize,read_reserve:usize,
}
impl HeldActor{
    fn new(profile:&ProfileWire,actual:&FilterPolicy,scope:Scope,pair:PairStamp,column:String,session:u64,clear_allowed:bool,prior:Option<&PredicateWire>)->Result<Self,Code>{
        let policy=profile.policy(actual,clear_allowed)?;
        let raw_cost=profile.finite_raw_cost()?;
        let id=profile.catalogue(scope,pair,column,session)?;
        let prior=prior.map(|p|p.model(&id)).transpose()?;
        let mut session=Session::new(id,policy,prior)?;
        session.finite_header_charge=raw_cost; // standalone actor; actual lane replaces with complete header charge.
        if session.finite_live_cost()>PROOF_BYTES{return Err(OUT_OF_RANGE)}
        Ok(Self{session,negative:None,last_ack:None,root_outside:raw_cost,read_reserve:0})
    }
    // Internal only: eventual native presented-marker route opens query and
    // posts this exact actor-minted token. No tagged caller can mint one.
    fn query(&mut self,q:&QueryWire)->Result<TokenWire,Code>{self.query_with_prior(q,0)}
    fn query_with_prior(&mut self,q:&QueryWire,prior_lane:usize)->Result<TokenWire,Code>{
        if !self.session.finite_context(){
            self.session.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;self.session.open_query(q.model(self.session.id.grouping)?)?;
            return Ok(TokenWire::of(&self.session.request()?))
        }
        let query=q.model(self.session.id.grouping)?;self.session.check_query(&query)?;
        let nonce=self.session.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let token=ReadToken{id:self.session.id.clone(),nonce,query:query.clone(),cursor:None,limit:PAGE_LIMIT as u16};
        let wire=TokenWire::of(&token);
        let reserve=self.read_admission(&token,&wire,prior_lane)?;
        // No nonce, chain, display or provider liability before the full
        // source-derived future positive-ACK reservation succeeded.
        self.session.open_query(query)?;
        self.session.nonce=nonce;self.session.pending=Some(Pending::Issued(token));
        self.read_reserve=reserve;Ok(wire)
    }
    fn next(&mut self)->Result<TokenWire,Code>{
        if !self.session.finite_context(){return Ok(TokenWire::of(&self.session.request()?))}
        self.session.idle()?;
        if self.session.chain.complete||self.session.chain.started&&self.session.chain.next.is_none(){return Err(STALE)}
        let nonce=self.session.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let token=ReadToken{id:self.session.id.clone(),nonce,query:self.session.chain.query.clone(),cursor:self.session.chain.next.clone(),limit:PAGE_LIMIT as u16};
        let wire=TokenWire::of(&token);let reserve=self.read_admission(&token,&wire,0)?;
        self.session.nonce=nonce;self.session.pending=Some(Pending::Issued(token));self.read_reserve=reserve;Ok(wire)
    }
    fn read_admission(&self,t:&ReadToken,w:&TokenWire,prior_lane:usize)->Result<usize,Code>{
        let m=std::mem::size_of::<ReadToken>().saturating_add(model_token_heap(t));
        let wt=std::mem::size_of::<TokenWire>().saturating_add(token_heap(w));
        let publication=std::mem::size_of::<Publication>().saturating_add(model_token_heap(t));
        let terminal=std::mem::size_of::<TerminalWire>().saturating_add(2usize.saturating_mul(token_heap(w)));
        // Maximum additional retained identities across delivery/resolve
        // and ACK: pending publication+page token, delivered token, model
        // ACK, displayed publication, actor wire ACK (two full tokens).
        // The old read histories and old chain remain in finite_live_cost.
        let retained=m.saturating_add(m).saturating_add(m).saturating_add(publication)
            .saturating_add(publication).saturating_add(terminal);
        // Per-phase temporary typed copies, source bounded independently
        // of existing page/cache/node allocations. Actual incoming raw
        // bytes remain under the existing parser ingress bound.
        let send=wt.saturating_add(transport_bound(w,&t.id.scope.instance.root,"table_paged_filter_choices_load")?);
        let begin=wt.saturating_add(m).saturating_add(m);
        let resolve=wt.saturating_add(m).saturating_add(m).saturating_add(publication).saturating_add(publication);
        let adopt=wt.saturating_add(publication).saturating_add(publication).saturating_add(m);
        // Incoming terminal, exact terminal() comparison wire, outer
        // Publication model, dispatch model, duplicate ACK comparison,
        // cloned page token, new cached publication, last_ack model.
        let ack=terminal.saturating_add(terminal).saturating_add(publication).saturating_add(publication)
            .saturating_add(publication).saturating_add(m).saturating_add(publication).saturating_add(publication);
        let transient=send.max(begin).max(resolve).max(adopt).max(ack);
        let chain=std::mem::size_of::<Query>().saturating_add(t.query.search.capacity())
            .saturating_add(t.query.parent.as_ref().map_or(0,selector_heap));
        let revalidation=policy_validation_memory(&self.session.policy,&self.session.id);
        finite_budget(self.session.finite_live_cost().saturating_add(prior_lane).saturating_add(chain)
            .saturating_add(retained).saturating_add(transient).saturating_add(revalidation))?;
        Ok(transient)
    }
    fn terminal(&self)->Option<TerminalWire>{
        match &self.session.pending{
            Some(Pending::Adopted(p,_))if !self.session.retired=>Some(TerminalWire::positive(p)),
            Some(Pending::Rejected(_))=>self.negative.clone(),_=>None,
        }
    }
    fn state(&self)->StateWire{
        let pending=match &self.session.pending{
            Some(p)if self.session.retired&&!matches!(p,Pending::Rejected(_))=>Some(PendingWire{token:TokenWire::of(p.token()),phase:ReadPhase::Retiring}),
            Some(Pending::Issued(t))=>Some(PendingWire{token:TokenWire::of(t),phase:ReadPhase::Issued}),
            Some(Pending::Begun(t))=>Some(PendingWire{token:TokenWire::of(t),phase:ReadPhase::Begun}),_=>None,
        };
        let publication=if self.session.retired{None}else{match &self.session.pending{
            Some(Pending::Resolved(p,_))=>Some(PublishedWire{identity:PublicationWire::of(p),phase:PublicationPhase::PendingAdoption}),
            Some(Pending::Adopted(p,_))=>Some(PublishedWire{identity:PublicationWire::of(p),phase:PublicationPhase::Adopted}),_=>None,
        }};
        StateWire{scope:self.session.id.scope.clone(),catalogue:Some(CatalogueWire::of(&self.session.id)),pending,publication,
            terminal:self.terminal(),last_ack:self.last_ack.clone(),retired:self.session.retired}
    }
    // Proof is supplied internally by the real owner dispatch/lifetime
    // coordinator, after exact provider returned or cancellation proved.
    // Never deserialized from caller packet. Tests use logical tokens only.
    #[cfg(test)]
    fn exchange(&mut self,bytes:&[u8],owner_return:Option<&ReadToken>)->Result<Option<Vec<u8>>,Code>{
        self.dispatch(parse(bytes)?,owner_return)
    }
    fn dispatch(&mut self,request:Request,owner_return:Option<&ReadToken>)->Result<Option<Vec<u8>>,Code>{
        use Request::*;
        match request{
            State(scope)=>{
                if scope!=self.session.id.scope{return Err(STALE)}
                let state=self.state();state.validate()?;read_response(&state)
            },
            Page(p)=>{
                if self.session.retired{return Err(STALE)}
                let page=match &self.session.pending{
                    Some(Pending::Resolved(x,page)|Pending::Adopted(x,page))if x==&p=>Some(page),
                    _=>self.session.cache.iter().find(|c|c.publication==p).map(|c|&c.page),
                }.ok_or(STALE)?;
                let response=PageResponseWire{publication:PublicationWire::of(&p),page:PageWire::of(page)};response.validate()?;read_response(&response)
            },
            Begin(t)=>{self.session.begin(&t)?;Ok(None)},
            Resolve(page)=>{
                if owner_return!=Some(&page.token){return Err(STALE)}
                self.session.resolve(page)?;Ok(None)
            },
            Adopt(p)=>{self.session.adopt(&p)?;Ok(None)},
            Reject(t)=>{self.negative_return(t,TerminalKind::Rejected,owner_return)?;Ok(None)},
            Cancel(t)=>{self.negative_return(t,TerminalKind::Cancelled,owner_return)?;Ok(None)},
            Ack(t)=>{
                if self.last_ack.as_ref()==Some(&t){return Ok(None)} // no effect on newer pending
                if self.terminal().as_ref()!=Some(&t){return Err(STALE)}
                if let Some(p)=&t.publication{self.session.ack(&p.model()?)?}
                else{self.session.ack_negative(&t.token.model()?)?;self.negative=None;}
                self.last_ack=Some(t);self.read_reserve=0;Ok(None)
            },
        }
    }
    fn negative_return(&mut self,t:ReadToken,kind:TerminalKind,owner_return:Option<&ReadToken>)->Result<(),Code>{
        if owner_return!=Some(&t){return Err(STALE)}
        if self.session.retired{self.session.settle_retired_after_owner_return(&t)?}
        else if kind==TerminalKind::Cancelled{self.session.cancel_after_owner_return(&t)?}
        else{self.session.reject_after_owner_return(&t)?}
        self.negative=Some(TerminalWire::negative(&t,kind));Ok(())
    }
    fn known_undelivered(&mut self,t:&TokenWire)->Result<(),Code>{
        self.session.discard_known_undelivered(&t.model()?)?;self.read_reserve=0;Ok(())
    }
}
// Actual worker-owned lane. No tagged public registration in this held
// source. The existing Book/GuiClient will supply exact Drawn and owner
// thread/lease, and keep provider callbacks outside the Rust worker.
#[derive(Default)]
pub(crate) struct PagedLane{
    next_session:u64,view_revision:u64,actor:Option<HeldActor>,display:Option<Publication>,
    delivered:Option<ReadToken>,previous_ack:Option<TerminalWire>,held:Option<HeldPagedAction>,
}
#[derive(Clone,Debug)]
pub(crate) enum PagedQuery{
    Next,Previous,Search(String),Back,
    Expand{page:PublicationWire,key:String},
}
#[derive(Clone,Debug)]
pub(crate) struct PagedGesture{
    pub page:PublicationWire,pub key:String,pub desired:bool,pub revision:u64,
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct PagedVisual{
    pub state:StateWire,pub page:Option<PageResponseWire>,pub revision:u64,pub draft_revision:u64,
    pub states:Vec<(String,RuleState)>,pub editable:bool,pub action_held:bool,
    pub panel:Option<PagedPanel>,
}
/// Read-only local renderer DTO. Every capability is computed by the actual
/// actor, never inferred from a visible page or supplied by an owner callback.
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct PagedPanel{
    pub session:u64,pub scope:Scope,pub pair:PairStamp,pub column:String,pub retired:bool,pub pending:bool,
    pub publication:Option<PublicationWire>,pub nodes:Vec<PagedPanelNode>,pub parent:Option<String>,pub search:String,
    pub previous:bool,pub next:bool,pub back:bool,pub can_search:bool,pub apply:bool,pub clear:bool,pub none:bool,pub finite:bool,pub all_current:bool,
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct PagedPanelNode{
    pub key:String,pub caption:String,pub count:Option<u64>,pub state:RuleState,pub expand:bool,pub toggle:bool,pub desired:bool,
}

pub(crate) fn header_has_finite(h:&super::super::Header)->bool{
    h.columns.iter().any(|c|c.inline_filter.as_ref().and_then(|f|f.paged_values.as_ref()).is_some_and(ProfileWire::is_finite))
}
// Within a held action the stable finite profile set cannot switch
// grouping/owner/policy. Choice revisions and a new exact U *can* change.
// Bound each permissible successor by max_rules canonical leaves and the
// existing absolute finite Vec capacity (256), not the old U length.
pub(crate) fn finite_successor_profiles_match(old:&super::super::Header,new:&super::super::Header)->bool{
    let finite=|c:&super::super::HeaderColumn|c.inline_filter.as_ref().and_then(|f|f.paged_values.as_ref()).is_some_and(ProfileWire::is_finite);
    old.columns.iter().filter(|c|finite(c)).all(|c|new.column(&c.key).filter(|n|finite(n)).is_some_and(|n|
        c.inline_filter.as_ref().zip(n.inline_filter.as_ref()).is_some_and(|(a,b)|a.stable_policy_matches(b))))&&
    new.columns.iter().filter(|c|finite(c)).all(|c|old.column(&c.key).is_some_and(|n|finite(n)))
}
pub(crate) fn finite_header_successor_bound(h:&super::super::Header)->Result<usize,Code>{
    let mut total=0usize;
    for c in &h.columns{
        if let Some(f)=&c.inline_filter{
            if let Some(p)=f.paged_values.as_ref().filter(|p|p.is_finite()){
                let k=usize::from(p.max_rules);
                if k==0||k>FINITE_LIMIT{return Err(INVALID_SCHEMA)}
                // Max concrete allowed Day, or Null if longer. Existing
                // parser capacity limit—not an assumed allocator footprint.
                let leaf=Selector::Day(9999,12,31).finite_wire_len().max(r#"{"kind":"value","value":{"kind":"null"}}"#.len());
                let u=std::mem::size_of::<Option<Vec<SelectorWire>>>().saturating_add(FINITE_LIMIT.saturating_mul(std::mem::size_of::<SelectorWire>()))
                    .saturating_add(r#""finite_universe":[],"#.len()).saturating_add(k.saturating_sub(1)).saturating_add(k.saturating_mul(leaf));
                // A preset/ordinary owner action can produce exact finite
                // committed criteria too. Stable grouping id, typed
                // numeric/null leaves and bounded RULE_LIMIT decoder
                // make the full prospective predicate storage bounded.
                let old=match &f.committed{super::super::FilterCommitted::Exact{criterion}=>criterion.paged_selection.as_ref().map_or(0,predicate_heap),_=>0};
                let committed=old.max(p.grouping_id.capacity().saturating_add(RULE_LIMIT.saturating_mul(std::mem::size_of::<RuleWire>())));
                total=total.checked_add(u).and_then(|n|n.checked_add(committed)).ok_or(OUT_OF_RANGE)?;
            }
        }
    }
    Ok(total)
}
pub(crate) fn finite_header_same_bound(h:&super::super::Header)->Result<usize,Code>{
    // Same typed header contents, but a fresh JSON-decoded owner vector
    // need not share the old capacity. Reserve the declared finite and
    // predicate parser capacities for each existing nonempty value.
    let mut total=finite_header_memory(h)?;
    for c in &h.columns{
        if let Some(f)=&c.inline_filter{
            if let Some(p)=f.paged_values.as_ref().filter(|p|p.is_finite()){
                if let Some(u)=p.finite_universe.as_ref().filter(|u|!u.is_empty()){
                    total=total.saturating_add(FINITE_LIMIT.saturating_sub(u.capacity()).saturating_mul(std::mem::size_of::<SelectorWire>()));
                }
                if let super::super::FilterCommitted::Exact{criterion}= &f.committed{
                    if let Some(s)=criterion.paged_selection.as_ref().filter(|s|!s.rules.is_empty()){
                        total=total.saturating_add(RULE_LIMIT.saturating_sub(s.rules.capacity()).saturating_mul(std::mem::size_of::<RuleWire>()));
                    }
                }
            }
        }
    }
    Ok(total)
}
pub(crate) fn finite_header_memory(h:&super::super::Header)->Result<usize,Code>{
    let mut total=0usize;
    for c in &h.columns{
        if let Some(f)=&c.inline_filter{
            if let Some(p)=f.paged_values.as_ref().filter(|p|p.is_finite()){
                let committed=match &f.committed{super::super::FilterCommitted::Exact{criterion}=>criterion.paged_selection.as_ref().map_or(0,predicate_heap),_=>0};
                total=total.checked_add(p.finite_raw_cost()?).and_then(|n|n.checked_add(committed)).ok_or(OUT_OF_RANGE)?;
            }
        }
    }
    Ok(total)
}
impl PagedLane{
    pub(crate) fn has_finite_retained(&self)->bool{
        self.actor.as_ref().is_some_and(|a|a.session.policy.finite_universe.is_some())||
            self.held.as_ref().is_some_and(|h|receipt_finite(&h.receipt))
    }
    pub(crate) fn retained_memory(&self)->usize{
        let session=self.actor.as_ref().map_or(0,|a|model_session_memory(&a.session));
        let reads=self.read_witness_memory();
        let held=self.held.as_ref().map_or(0,|h|model_proof_memory(&h.proof).saturating_add(receipt_memory(&h.receipt)));
        session.saturating_add(reads).saturating_add(held).saturating_add(self.actor.as_ref().map_or(0,|a|a.read_reserve))
    }
    // These independent history/token copies coexist with the mutation
    // proof. Existing page/cache/seen/observation reserves remain separate.
    fn read_witness_memory(&self)->usize{
        let actor=self.actor.as_ref().map_or(0,|a|a.last_ack.as_ref().map_or(0,terminal_heap)
            .saturating_add(a.negative.as_ref().map_or(0,terminal_heap)));
        actor.saturating_add(self.display.as_ref().map_or(0,|p|model_token_heap(&p.token)))
            .saturating_add(self.delivered.as_ref().map_or(0,model_token_heap))
            .saturating_add(self.previous_ack.as_ref().map_or(0,terminal_heap))
    }
    fn sync_finite_read_charge(&mut self){
        let reads=self.read_witness_memory();
        if let Some(a)=self.actor.as_mut(){
            a.session.finite_header_charge=if a.root_outside!=0||a.session.policy.finite_universe.is_some(){
                a.root_outside.saturating_add(reads).saturating_add(a.read_reserve)
            }else{0};
        }
    }
    #[cfg(test)]
    pub(crate) fn finite_test_read_identity(&self)->(u64,Option<(u64,u64,bool)>){
        (self.next_session,self.actor.as_ref().map(|a|(a.session.id.session,a.session.nonce,a.session.pending.is_some())))
    }
    pub(crate) fn debt(&self)->bool{self.held.is_some()||self.actor.as_ref().is_some_and(|a|a.session.pending.is_some())}
    pub(crate) fn mutation_held(&self)->bool{self.held.is_some()}
    pub(crate) fn active(&self)->bool{self.actor.as_ref().is_some_and(|a|!a.session.retired)}
    pub(crate) fn blocks_column(&self,column:&str)->bool{self.debt()&&self.actor.as_ref().is_some_and(|a|a.session.id.column==column)}
    pub(crate) fn invalidate(&mut self){
        // Exact root source receipt owns the original immutable proof until
        // terminal ACK (or proved undelivered). Pair commit/native loss must
        // not erase it before the existing one writer settles.
        if self.held.is_some(){return}
        if let Some(a)=self.actor.as_mut(){a.session.retire()}
        self.display=None;self.view_revision=self.view_revision.saturating_add(1); // delivered identity/terminal remains until exact ACK
    }
    pub(crate) fn open(&mut self,view:&super::super::HeaderRender,column:&str,outside:usize)->Result<TokenWire,Code>{
        if self.debt()||self.active(){return Err(BUSY)}
        let f=view.header.column(column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(UNSUPPORTED)?;
        let p=f.paged_values.as_ref().ok_or(UNSUPPORTED)?;
        let policy=f.policy.as_ref().ok_or(UNSUPPORTED)?;
        let prior=match &f.committed{
            super::super::FilterCommitted::Absent=>None,
            super::super::FilterCommitted::Exact{criterion}=>Some(criterion.paged_selection.as_ref().ok_or(UNSUPPORTED)?),
            super::super::FilterCommitted::Opaque=>return Err(UNSUPPORTED),
        };
        let session=self.next_session.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let mut a=HeldActor::new(p,policy,view.scope.clone(),view.pair,column.into(),session,f.clear_allowed,prior)?;
        let prior_lane=if outside!=0||p.is_finite(){
            a.root_outside=outside;a.session.finite_header_charge=outside;
            // A naturally retired predecessor and its exact old ACK clone
            // coexist with the prepared token and future read reserve.
            let old_ack=self.actor.as_ref().and_then(|old|old.last_ack.as_ref()).map_or(0,terminal_heap);
            self.retained_memory().saturating_add(old_ack)
        }else{0};
        let t=a.query_with_prior(&QueryWire{parent:None,search:String::new()},prior_lane)?;
        if let Some(old)=self.actor.as_ref().and_then(|a|a.last_ack.clone()){self.previous_ack=Some(old)}
        self.next_session=session;self.view_revision=1;self.actor=Some(a);self.display=None;self.delivered=None;self.sync_finite_read_charge();Ok(t)
    }
    pub(crate) fn current(&mut self,view:&super::super::HeaderRender,session:u64,outside:usize)->Result<(),Code>{
        if self.held.is_some(){return Err(BUSY)}
        let read_witnesses=self.read_witness_memory();
        let a=self.actor.as_mut().ok_or(STALE)?;
        if a.session.id.session!=session{return Err(STALE)}
        let mut capacity_only=false;
        let result=(||{
            let f=view.header.column(&a.session.id.column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(STALE)?;
            let p=f.paged_values.as_ref().ok_or(STALE)?;let policy=f.policy.as_ref().ok_or(STALE)?;
            let id=p.catalogue(view.scope.clone(),view.pair,a.session.id.column.clone(),session)?;
            let policy=p.policy(policy,f.clear_allowed)?;
            if outside!=0||p.is_finite(){
                // Existing typed actor and new policy validation coexist with
                // actual root/history and cloned view, not an estimated clone.
                let revalidation=policy_validation_memory(&policy,&id);
                if let Err(code)=finite_budget(outside.saturating_add(read_witnesses).saturating_add(model_session_memory(&a.session))
                    .saturating_add(a.read_reserve).saturating_add(revalidation)){capacity_only=true;return Err(code)}
            }
            a.session.revalidate(&id,&policy)?;
            a.root_outside=outside;
            a.session.finite_header_charge=if outside!=0||p.is_finite(){outside.saturating_add(read_witnesses).saturating_add(a.read_reserve)}else{0};Ok(())
        })();
        if result.is_err()&&!capacity_only{a.session.retire();self.display=None}result
    }
    pub(crate) fn query(&mut self,view:&super::super::HeaderRender,session:u64,revision:u64,command:PagedQuery,outside:usize)->Result<Option<TokenWire>,Code>{
        if revision!=self.view_revision{return Err(STALE)}
        let next_revision=revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.current(view,session,outside)?;let a=self.actor.as_mut().ok_or(STALE)?;a.session.idle()?;
        let mut query=a.session.chain.query.clone();
        let minted=match command{
            PagedQuery::Next=>{
                if let Some(i)=self.display.as_ref().and_then(|p|a.session.cache.iter().position(|c|&c.publication==p)){
                    if let Some(c)=a.session.cache.get(i+1){
                        if a.session.finite_context(){finite_budget(a.session.finite_live_cost().saturating_add(std::mem::size_of::<Publication>()).saturating_add(model_token_heap(&c.publication.token)))?;}
                        self.display=Some(c.publication.clone());self.view_revision=next_revision;self.sync_finite_read_charge();return Ok(None)
                    }
                }
                a.next()?
            },
            PagedQuery::Previous=>{
                let i=self.display.as_ref().and_then(|p|a.session.cache.iter().position(|c|&c.publication==p)).filter(|i|*i>0).ok_or(STALE)?;
                let c=&a.session.cache[i-1];
                if a.session.finite_context(){finite_budget(a.session.finite_live_cost().saturating_add(std::mem::size_of::<Publication>()).saturating_add(model_token_heap(&c.publication.token)))?;}
                self.display=Some(c.publication.clone());self.view_revision=next_revision;self.sync_finite_read_charge();return Ok(None)
            },
            PagedQuery::Search(search)=>{if search==query.search{return Err(STALE)}query.search=search;
                a.query(&QueryWire{parent:query.parent.as_ref().map(SelectorWire::of),search:query.search})?},
            PagedQuery::Back=>{query.parent=query.parent.as_ref().ok_or(STALE)?.parent();
                a.query(&QueryWire{parent:query.parent.as_ref().map(SelectorWire::of),search:query.search})?},
            PagedQuery::Expand{page,key}=>{
                let p=page.model()?;if self.display.as_ref()!=Some(&p){return Err(STALE)}
                let m=a.session.marker(&p,&key)?;if !m.selector.branch(){return Err(UNSUPPORTED)}
                a.query(&QueryWire{parent:Some(SelectorWire::of(&m.selector)),search:query.search})?
            },
        };
        self.display=None;self.delivered=None;self.view_revision=next_revision;self.sync_finite_read_charge();Ok(Some(minted))
    }
    pub(crate) fn toggle(&mut self,view:&super::super::HeaderRender,session:u64,g:PagedGesture,outside:usize)->Result<(),Code>{
        if g.revision!=self.view_revision{return Err(STALE)}
        let next_revision=g.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.current(view,session,outside)?;let a=self.actor.as_mut().ok_or(STALE)?;
        let p=g.page.model()?;if self.display.as_ref()!=Some(&p){return Err(STALE)}
        let m=a.session.marker(&p,&g.key)?;a.session.toggle(&m,g.desired)?;
        self.view_revision=next_revision;Ok(())
    }
    pub(crate) fn mark_delivered(&mut self,t:&TokenWire)->Result<(),Code>{
        let t=t.model()?;let a=self.actor.as_ref().ok_or(STALE)?;
        if self.delivered.is_some()||!matches!(a.session.pending.as_ref(),Some(Pending::Issued(current))if current==&t){return Err(STALE)}
        self.delivered=Some(t);self.sync_finite_read_charge();Ok(())
    }
    pub(crate) fn known_undelivered(&mut self,t:&TokenWire)->Result<(),Code>{
        if self.delivered.is_some(){return Err(STALE)}
        // EventTarget errors are proved pre-callback by caller. Never called
        // for a timeout or unknown foreign return.
        let revision=self.view_revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.actor.as_mut().ok_or(STALE)?.known_undelivered(t)?;self.view_revision=revision;self.sync_finite_read_charge();Ok(())
    }
    pub(crate) fn close_local(&mut self,session:u64)->Result<(),Code>{
        if self.held.is_some(){return Err(BUSY)}
        if !self.actor.as_ref().is_some_and(|a|a.session.id.session==session&&!a.session.retired){return Err(STALE)}
        self.invalidate();Ok(())
    }
    fn empty_state(scope:&Scope)->StateWire{StateWire{scope:scope.clone(),catalogue:None,pending:None,publication:None,terminal:None,last_ack:None,retired:false}}
    pub(crate) fn visual(&self,scope:&Scope)->Result<PagedVisual,Code>{
        let Some(a)=&self.actor else{return Ok(PagedVisual{state:Self::empty_state(scope),page:None,revision:0,draft_revision:0,states:vec![],editable:false,action_held:false,panel:None})};
        if &a.session.id.scope!=scope{return Err(STALE)}
        let state=a.state();state.validate()?;
        let page=if a.session.retired||self.held.is_some(){None}else{self.display.as_ref().and_then(|p|a.session.cache.iter().find(|c|&c.publication==p))
            .map(|c|PageResponseWire{publication:PublicationWire::of(&c.publication),page:PageWire::of(&c.page)})};
        let mut states=Vec::new();
        if let Some(p)=&page{p.validate()?;for n in &p.page.nodes{
            states.push((n.key.clone(),a.session.state(&n.selector.model(a.session.id.grouping)?)?));
        }}
        let s=&a.session;
        let idle=s.idle().is_ok()&&self.held.is_none();
        let index=self.display.as_ref().and_then(|p|s.cache.iter().position(|c|&c.publication==p));
        let mut nodes=Vec::new();
        if let Some(i)=index.filter(|_|!s.retired&&self.held.is_none()){
            let c=&s.cache[i];
            for n in &c.page.nodes{
                let state=s.state(&n.selector)?;
                let desired=state!=RuleState::Included;
                let toggle=idle&&s.editable&&s.gestures.len()<GESTURE_LIMIT&&
                    s.marker(&c.publication,&n.key).ok().is_some_and(|m|{
                    let Some(revision)=s.revision.checked_add(1)else{return false};
                    let Ok(rules)=changed_rules_for(&s.policy,&s.rules,s.mode,n,desired)else{return false};
                    if rules==s.rules{return false}
                    let bytes=s.gesture_bytes.saturating_add(Gesture{marker:m,node:n.clone(),desired,revision}.cost());
                    s.id.cost().saturating_add(s.prior.as_ref().map_or(0,Predicate::cost))
                       .saturating_add(escaped(&s.id.grouping_id)+rules_cost(&rules)+128)
                       .saturating_add(bytes).saturating_add(1024).saturating_add(s.finite_transition_cost(&rules))<=PROOF_BYTES
                });
                nodes.push(PagedPanelNode{key:n.key.clone(),caption:n.caption.clone(),count:n.row_count,
                    state,expand:idle&&n.selector.branch(),toggle,desired});
            }
        }
        let panel=PagedPanel{session:s.id.session,scope:s.id.scope.clone(),pair:s.id.pair,column:s.id.column.clone(),
            retired:s.retired,pending:s.pending.is_some(),publication:page.as_ref().map(|p|p.publication.clone()),nodes,
            parent:s.chain.query.parent.as_ref().and_then(|p|s.seen.iter().find(|n|&n.selector==p)).map(|n|n.caption.clone()),
            search:s.chain.query.search.clone(),previous:idle&&index.is_some_and(|i|i>0),
            next:idle&&index.is_some_and(|i|i+1<s.cache.len()||s.chain.next.is_some()),back:idle&&s.chain.query.parent.is_some(),
            can_search:idle,apply:idle&&index.is_some()&&s.apply_selection().is_ok(),
            clear:idle&&index.is_some()&&s.explicit_reset(Desired::Clear).is_ok(),
            none:idle&&index.is_some()&&s.explicit_reset(Desired::MatchNone).is_ok(),
            finite:s.policy.finite_universe.is_some(),all_current:idle&&index.is_some()&&s.all_current().is_ok()};
        Ok(PagedVisual{state,page,revision:self.view_revision,draft_revision:s.revision,states,
            editable:s.editable&&!s.retired&&self.held.is_none(),action_held:self.held.is_some(),panel:Some(panel)})
    }
    pub(crate) fn exchange(&mut self,request:Request)->Result<(Option<Vec<u8>>,bool),Code>{
        if let Request::Ack(t)=&request{
            if self.previous_ack.as_ref()==Some(t){return Ok((None,false))} // exact old lost ACK, no new actor effect
        }
        if let Request::State(scope)=&request{
            if self.actor.is_none(){return Ok((read_response(&Self::empty_state(scope))?,false))}
        }
        let a=self.actor.as_mut().ok_or(STALE)?;
        if request.scope()!=&a.session.id.scope{return Err(STALE)}
        if request.read_only(){return Ok((a.dispatch(request,None)?,false))}
        if let Request::Ack(t)=&request{
            if a.last_ack.as_ref()==Some(t){return Ok((None,false))}
            let publication=t.publication.as_ref().map(PublicationWire::model).transpose()?;
            let revision=self.view_revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
            let result=a.dispatch(request,None)?;
            self.display=publication;self.delivered=None;self.view_revision=revision;
            // A later owner ACK can supersede previous-session tombstone
            // only after that owner has admitted/settled its old local lease.
            self.previous_ack=None;self.sync_finite_read_charge();return Ok((result,true))
        }
        if let Request::Begin(t)=&request{if self.delivered.as_ref()!=Some(t){return Err(STALE)}}
        let proof=if let Some(t)=request.return_token(){
            if self.delivered.as_ref()!=Some(t){return Err(STALE)}Some(t.clone())
        }else{None};
        let result=a.dispatch(request,proof.as_ref())?;self.sync_finite_read_charge();Ok((result,true))
    }
}
struct FiniteWireCount(usize);
impl std::io::Write for FiniteWireCount{
    fn write(&mut self,b:&[u8])->std::io::Result<usize>{
        self.0=self.0.checked_add(b.len()).filter(|n|*n<=MAX_PACKET).ok_or_else(||std::io::Error::other("finite packet bound"))?;Ok(b.len())
    }
    fn flush(&mut self)->std::io::Result<()>{Ok(())}
}
// Pinned serde_json 1.0.157 ser::to_vec uses Vec::with_capacity(128);
// to_string consumes that Vec. Vec Write extends by each serializer chunk,
// RawVec amortized growth max(2*old,required). CString::new(&str) uses
// len+1 Vec and moves its terminated Box<[u8]>. This is a conservative
// requested-capacity/resize-overlap bound, not measured native allocator RSS.
struct TransportCount{len:usize,capacity:usize,resize_peak:usize}
impl std::io::Write for TransportCount{
    fn write(&mut self,b:&[u8])->std::io::Result<usize>{
        let required=self.len.checked_add(b.len()).filter(|n|*n<=MAX_PACKET).ok_or_else(||std::io::Error::other("finite transport bound"))?;
        if required>self.capacity{
            let next=self.capacity.saturating_mul(2).max(required);
            self.resize_peak=self.resize_peak.max(self.capacity.saturating_add(next));self.capacity=next;
        }
        self.len=required;Ok(b.len())
    }
    fn flush(&mut self)->std::io::Result<()>{Ok(())}
}
fn transport_bound<T:Serialize>(value:&T,root:&String,kind:&str)->Result<usize,Code>{
    let mut count=TransportCount{len:0,capacity:128,resize_peak:128};
    serde_json::to_writer(&mut count,value).map_err(|_|OUT_OF_RANGE)?;
    let payload=count.capacity.saturating_add(count.len.saturating_add(1));
    let names=root.capacity().saturating_add(root.len().saturating_add(1)).saturating_add(kind.len().saturating_add(1));
    let descriptors=2usize.saturating_mul(std::mem::size_of::<String>()).saturating_add(3usize.saturating_mul(std::mem::size_of::<std::ffi::CString>()));
    Ok(count.resize_peak.max(payload).saturating_add(names).saturating_add(descriptors))
}
pub(crate) fn receipt_transport_bound(r:&super::super::Receipt)->Result<usize,Code>{
    transport_bound(r,&r.scope.instance.root,"table_header_offer")
}
// Scoped actual allocations: descriptors in a Vec's allocated capacity,
// owned child string capacities, and fixed root descriptors. Existing
// serialized proof and separate page/observation limits remain unchanged.
fn vec_memory<T>(v:&Vec<T>, child:impl Fn(&T)->usize)->usize{
    v.iter().fold(v.capacity().saturating_mul(std::mem::size_of::<T>()),|n,x|n.saturating_add(child(x)))
}
fn scope_heap(s:&Scope)->usize{
    s.instance.root.capacity().saturating_add(vec_memory(&s.instance.path,|p|p.master_occurrence.capacity().saturating_add(p.relation.capacity())))
}
fn scalar_heap(v:&FilterScalar)->usize{
    match v{FilterScalar::Text{value}|FilterScalar::Decimal{value}|FilterScalar::Date{value}=>value.capacity(),_=>0}
}
fn selector_heap(s:&Selector)->usize{match s{Selector::Value(v)=>scalar_heap(&v.value),_=>0}}
fn selector_wire_heap(s:&SelectorWire)->usize{match s{SelectorWire::Value{value}=>scalar_heap(value),_=>0}}
fn model_id_heap(id:&CatalogueId)->usize{
    scope_heap(&id.scope).saturating_add(id.column.capacity()).saturating_add(id.grouping_id.capacity()).saturating_add(id.fingerprint.capacity())
}
fn model_token_heap(t:&ReadToken)->usize{
    model_id_heap(&t.id).saturating_add(t.query.search.capacity()).saturating_add(t.query.parent.as_ref().map_or(0,selector_heap))
        .saturating_add(t.cursor.as_ref().map_or(0,String::capacity))
}
pub(super) fn model_gesture_heap(g:&Gesture)->usize{
    model_token_heap(&g.marker.publication.token).saturating_add(g.marker.key.capacity()).saturating_add(selector_heap(&g.marker.selector))
        .saturating_add(g.node.key.capacity()).saturating_add(g.node.caption.capacity()).saturating_add(selector_heap(&g.node.selector))
}
fn policy_validation_memory(p:&Policy,id:&CatalogueId)->usize{
    let conversion=if p.finite_universe.is_some(){std::mem::size_of::<Vec<Selector>>().saturating_add(FINITE_LIMIT.saturating_mul(std::mem::size_of::<Selector>()))}else{0};
    std::mem::size_of::<Policy>().saturating_add(model_policy_memory(p)).saturating_add(conversion)
        .saturating_add(std::mem::size_of::<CatalogueId>()).saturating_add(model_id_heap(id))
}
fn model_policy_memory(p:&Policy)->usize{
    // finite_cost includes exact immutable boxed typed leaves and a separate
    // conservative canonical encoded-field charge; old policies have none.
    p.finite_cost().saturating_add(vec_memory(&p.value_kinds,|_|0))
}
pub(super) fn model_rules_memory(v:&Vec<Rule>)->usize{
    std::mem::size_of::<Vec<Rule>>().saturating_add(vec_memory(v,|r|selector_heap(&r.selector)))
}
fn model_predicate_heap(p:&Predicate)->usize{
    p.grouping_id.capacity().saturating_add(vec_memory(&p.rules,|r|selector_heap(&r.selector)))
}
pub(super) fn model_session_memory(s:&Session)->usize{
    std::mem::size_of::<Session>().saturating_add(model_id_heap(&s.id)).saturating_add(model_policy_memory(&s.policy))
        .saturating_add(s.prior.as_ref().map_or(0,model_predicate_heap)).saturating_add(vec_memory(&s.rules,|r|selector_heap(&r.selector)))
        .saturating_add(vec_memory(&s.gestures,model_gesture_heap))
        .saturating_add(s.last_ack.as_ref().map_or(0,|a|match a{LastAck::Positive(p)=>model_token_heap(&p.token),LastAck::Negative(t)=>model_token_heap(t)}))
        .saturating_add(s.pending.as_ref().map_or(0,|p|model_token_heap(p.token()).saturating_add(match p{
            Pending::Resolved(_,page)|Pending::Adopted(_,page)=>model_token_heap(&page.token),_=>0})))
        .saturating_add(s.chain.query.search.capacity()).saturating_add(s.chain.query.parent.as_ref().map_or(0,selector_heap))
}
pub(super) fn model_proof_memory(p:&ApplyProof)->usize{
    let desired=match &p.desired{Desired::Selection(s)|Desired::AllCurrent(s)=>model_predicate_heap(s),_=>0};
    std::mem::size_of::<ApplyProof>().saturating_add(model_id_heap(&p.id)).saturating_add(model_policy_memory(&p.policy))
        .saturating_add(p.prior.as_ref().map_or(0,model_predicate_heap)).saturating_add(desired)
        .saturating_add(vec_memory(&p.gestures,model_gesture_heap))
}
fn catalogue_heap(c:&CatalogueWire)->usize{
    scope_heap(&c.scope).saturating_add(c.column.capacity()).saturating_add(c.grouping_id.capacity()).saturating_add(c.catalog_fingerprint.capacity())
}
fn token_heap(t:&TokenWire)->usize{
    catalogue_heap(&t.catalogue).saturating_add(t.query.search.capacity()).saturating_add(t.query.parent.as_ref().map_or(0,selector_wire_heap))
        .saturating_add(t.cursor.as_ref().map_or(0,String::capacity))
}
fn terminal_heap(t:&TerminalWire)->usize{
    token_heap(&t.token).saturating_add(t.publication.as_ref().map_or(0,|p|token_heap(&p.token)))
}
fn witness_heap(w:&WitnessWire)->usize{
    catalogue_heap(&w.catalogue).saturating_add(vec_memory(&w.gestures,|g|
        token_heap(&g.publication.token).saturating_add(g.key.capacity()).saturating_add(selector_wire_heap(&g.selector))))
}
pub(crate) fn receipt_finite_successor_extra(r:&super::super::Receipt)->usize{
    match &r.action{super::super::Action::ApplyFilter{criterion,..}=>criterion.paged_selection.as_ref().map_or(0,predicate_heap),_=>0}
}
fn predicate_heap(p:&PredicateWire)->usize{
    p.grouping_id.capacity().saturating_add(vec_memory(&p.rules,|r|selector_wire_heap(&r.selector)))
}
fn action_heap(a:&super::super::Action)->usize{
    use super::super::Action::*;
    match a{
        SetColumnVisible{column,..}|SetColumnWidth{column,..}|ClearFilter{column}=>column.capacity(),
        SetEligibleVisibility{..}=>0,ApplyPreset{preset}=>preset.capacity(),
        SetSort{sort}=>vec_memory(sort,|t|t.key.capacity()),
        ApplyFilter{column,criterion:c}=>column.capacity().saturating_add(c.column.capacity())
            .saturating_add(vec_memory(&c.values,scalar_heap)).saturating_add(c.paged_selection.as_ref().map_or(0,predicate_heap))
            .saturating_add(c.selection.as_ref().map_or(0,|s|s.grouping_id.capacity().saturating_add(vec_memory(&s.rules,|r|scalar_heap(&r.selector.value))))),
    }
}
pub(crate) fn flat_witness_heap(w:&super::super::facet::FacetWitness)->usize{
    let t=&w.publication.token;
    scope_heap(&t.scope).saturating_add(t.column.capacity()).saturating_add(t.grouping_id.capacity()).saturating_add(t.catalog_fingerprint.capacity())
        .saturating_add(vec_memory(&w.touched_keys,String::capacity))
}
pub(crate) fn receipt_heap(r:&super::super::Receipt)->usize{
    scope_heap(&r.scope).saturating_add(action_heap(&r.action))
        .saturating_add(r.paged_facet_witness.as_ref().map_or(0,witness_heap))
        .saturating_add(r.facet_witness.as_ref().map_or(0,flat_witness_heap))
}
pub(crate) fn receipt_memory(r:&super::super::Receipt)->usize{std::mem::size_of::<super::super::Receipt>().saturating_add(receipt_heap(r))}
pub(crate) fn receipt_wire_bytes(r:&super::super::Receipt)->Result<usize,Code>{
    let mut count=FiniteWireCount(0);serde_json::to_writer(&mut count,r).map_err(|_|OUT_OF_RANGE)?;Ok(count.0)
}
// The later incoming JSON receipt has bounded sequence decoders; its
// storage may grow independently of an exact clone. Reserve each present
// vector's declared parser capacity (all power-of-two limits, minimum 8
// for a one-item Vec) in addition to the current actual heap and canonical
// serialization length. The actual ingress raw (whitespace/escape spelling
// may differ) is independently bounded by owner_header_wire::parse; this
// is NOT a measurement of that incoming buffer.
pub(crate) fn receipt_ack_input_bound(r:&super::super::Receipt)->Result<usize,Code>{
    fn sequence<T>(v:&Vec<T>,limit:usize)->usize{
        if v.is_empty(){0}else{limit.max(8).saturating_mul(std::mem::size_of::<T>())}
    }
    let mut n=receipt_memory(r).saturating_add(receipt_wire_bytes(r)?)
        .saturating_add(sequence(&r.scope.instance.path,1));
    if let Some(w)=&r.paged_facet_witness{n=n.saturating_add(sequence(&w.gestures,GESTURE_LIMIT));}
    if let Some(w)=&r.facet_witness{n=n.saturating_add(sequence(&w.touched_keys,super::super::filter::MAX_FACET_RULES));}
    match &r.action{
        super::super::Action::SetSort{sort}=>n=n.saturating_add(sequence(sort,super::super::MAX_CATALOG)),
        super::super::Action::ApplyFilter{criterion,..}=>{
            n=n.saturating_add(sequence(&criterion.values,1));
            if let Some(s)=&criterion.selection{n=n.saturating_add(sequence(&s.rules,super::super::filter::MAX_FACET_RULES));}
            if let Some(s)=&criterion.paged_selection{n=n.saturating_add(sequence(&s.rules,RULE_LIMIT));}
        },
        _=>{}
    }
    Ok(n)
}
pub(crate) fn receipt_finite(r:&super::super::Receipt)->bool{
    r.paged_facet_witness.as_ref().is_some_and(|w|w.catalogue.grouping==GroupWire::CivilDateYmdFinite)
}
fn body_target_heap(t:&super::super::body::BodyTarget)->usize{
    use super::super::body::BodyTarget::*;
    match t{Row{row}=>row.capacity(),Cell{row,column}=>row.capacity().saturating_add(column.capacity())}
}
pub(crate) fn body_receipt_heap(r:&super::super::body::BodyReceipt)->usize{
    use super::super::body::BodyAction::*;
    let action=match &r.action{
        Select{target}=>body_target_heap(target),Press{target,cell}=>body_target_heap(target).saturating_add(body_target_heap(cell)),
        Navigate{from,target,..}=>body_target_heap(from).saturating_add(body_target_heap(target)),
        Invoke{command,target,pressed_cell,..}=>command.capacity().saturating_add(body_target_heap(target)).saturating_add(pressed_cell.as_ref().map_or(0,body_target_heap)),
    };
    scope_heap(&r.scope).saturating_add(action)
}
pub(crate) fn body_receipt_memory(r:&super::super::body::BodyReceipt)->usize{std::mem::size_of::<super::super::body::BodyReceipt>().saturating_add(body_receipt_heap(r))}
pub(crate) fn finite_budget(bytes:usize)->Result<(),Code>{if bytes>PROOF_BYTES{Err(OUT_OF_RANGE)}else{Ok(())}}
pub(crate) struct PreparedPagedAction{
    pub action:super::super::Action,pub witness:WitnessWire,proof:ApplyProof,
    outside:usize,
}
impl PreparedPagedAction{
    pub(crate) fn outside_charge(&self)->usize{self.outside}
    pub(crate) fn actual_memory(&self)->usize{
        // Inline proof/action/witness descriptors are distinct. The model
        // proof charge includes its actual heap and existing encoded envelope.
        std::mem::size_of::<super::super::Action>().saturating_add(action_heap(&self.action))
            .saturating_add(std::mem::size_of::<WitnessWire>()).saturating_add(witness_heap(&self.witness))
            .saturating_add(self.proof.phase_cost(self.outside))
    }
}
struct HeldPagedAction{receipt:super::super::Receipt,proof:ApplyProof}
impl PagedLane{
    pub(crate) fn prepare_action(&mut self,view:&super::super::HeaderRender,session:u64,revision:u64,intent:WitnessIntent,outside:usize)->Result<PreparedPagedAction,Code>{
        if revision!=self.view_revision||self.display.is_none(){return Err(STALE)}
        self.current(view,session,outside)?;
        let a=self.actor.as_ref().ok_or(STALE)?;
        let proof=match intent{
            WitnessIntent::Selection=>a.session.apply_selection()?,
            WitnessIntent::MatchNone=>a.session.explicit_reset(Desired::MatchNone)?,
            WitnessIntent::Clear=>a.session.explicit_reset(Desired::Clear)?,
            WitnessIntent::AllCurrent=>a.session.all_current()?,
        };
        let witness=WitnessWire::of(&proof);witness.validate_shape()?;
        let action=match &proof.desired{
            Desired::Selection(p)|Desired::AllCurrent(p)=>super::super::Action::ApplyFilter{column:proof.id.column.clone(),criterion:super::super::FilterCriterion{
                column:proof.id.column.clone(),operator:super::super::FilterOperator::FacetSet,values:vec![],selection:None,paged_selection:Some(PredicateWire::of(p))}},
            Desired::MatchNone=>super::super::Action::ApplyFilter{column:proof.id.column.clone(),criterion:super::super::FilterCriterion{
                column:proof.id.column.clone(),operator:super::super::FilterOperator::FacetSet,values:vec![],selection:None,
                paged_selection:Some(PredicateWire{grouping_id:proof.id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]})}},
            Desired::Clear=>super::super::Action::ClearFilter{column:proof.id.column.clone()},
        };
        action.validate(&view.header)?;
        let prepared=PreparedPagedAction{action,witness,proof,outside};
        if outside!=0||prepared.proof.policy.finite_universe.is_some(){
            let mut count=FiniteWireCount(0);
            serde_json::to_writer(&mut count,&(&prepared.action,&prepared.witness)).map_err(|_|OUT_OF_RANGE)?;
            finite_budget(a.session.finite_live_cost().saturating_add(prepared.actual_memory()).saturating_add(count.0))?;
        }
        Ok(prepared)
    }
    // Only Book's one native root offer path can hold this prevalidated
    // proposal; no raw caller can supply proof or alter the source.
    pub(crate) fn hold_action(&mut self,r:&super::super::Receipt,p:PreparedPagedAction,future:Option<&super::super::Receipt>)->Result<(),Code>{
        if self.held.is_some()||r.paged_facet_witness.as_ref()!=Some(&p.witness)||r.action!=p.action||
            r.scope!=p.proof.id.scope||r.expected!=p.proof.id.pair||r.serial==0{return Err(STALE)}
        let a=self.actor.as_ref().ok_or(STALE)?;
        if a.session.id!=p.proof.id||a.session.policy!=p.proof.policy||a.session.revision!=p.proof.revision||a.session.pending.is_some()||a.session.retired{return Err(STALE)}
        if p.outside!=0||p.proof.policy.finite_universe.is_some(){
            let tx=future.filter(|tx|*tx==r).ok_or(STALE)?;
            let mut count=FiniteWireCount(0);
            serde_json::to_writer(&mut count,r).map_err(|_|OUT_OF_RANGE)?;
            // Phase 1: measured prepared action/witness + actual offered
            // receipt + actual prebuilt root transaction clone. No actual
            // HeldPagedAction receipt has been cloned yet.
            let base=p.outside.saturating_add(model_session_memory(&a.session)).saturating_add(self.read_witness_memory());
            finite_budget(base.saturating_add(p.actual_memory()).saturating_add(receipt_memory(r))
                .saturating_add(receipt_memory(tx)).saturating_add(count.0))?;
            // Phase 2: move only the immutable proof; end prepared action and
            // witness lifetimes BEFORE the actual held receipt clone. The
            // prebuilt root transaction is moved into Book, not cloned again.
            let PreparedPagedAction{action,witness,proof,outside}=p;
            drop(action);drop(witness);
            let held=r.clone();
            let peak=base.saturating_add(proof.phase_cost(outside)).saturating_add(receipt_memory(r))
                .saturating_add(receipt_memory(tx)).saturating_add(receipt_memory(&held)).saturating_add(receipt_transport_bound(r)?);
            // The later terminal ACK still owns its incoming receipt while
            // the old transaction, model and held receipt exist. Reserve the
            // distinct acknowledged terminal copy now, not during cleanup.
            let ack_peak=peak.saturating_add(receipt_memory(tx)).saturating_add(receipt_ack_input_bound(r)?);
            finite_budget(ack_peak)?;
            self.held=Some(HeldPagedAction{receipt:held,proof});return Ok(())
        }
        self.held=Some(HeldPagedAction{receipt:r.clone(),proof:p.proof});Ok(())
    }
    pub(crate) fn held_receipt_matches(&self,r:&super::super::Receipt)->bool{
        self.held.as_ref().is_some_and(|h|h.receipt==*r)
    }
    pub(crate) fn release_action(&mut self,r:&super::super::Receipt)->Result<(),Code>{
        let h=self.held.as_ref().ok_or(STALE)?;
        if h.receipt!=*r{return Err(STALE)}
        if h.proof.policy.finite_universe.is_some()||self.actor.as_ref().is_some_and(|a|a.session.finite_context()){
            if !r.paged_facet_witness.as_ref().is_some_and(|w|w.matches_proof(&h.proof)){return Err(STALE)}
        }else if r.paged_facet_witness.as_ref()!=Some(&WitnessWire::of(&h.proof)){return Err(STALE)}
        self.held=None;self.invalidate();Ok(())
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum WitnessIntent{Selection,MatchNone,Clear,AllCurrent}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct GestureWire{
    #[serde(deserialize_with="named")]publication:PublicationWire,key:String,
    #[serde(deserialize_with="named")]selector:SelectorWire,desired:bool,revision:u64,
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct WitnessWire{
    #[serde(deserialize_with="named")]catalogue:CatalogueWire,draft_revision:u64,intent:WitnessIntent,
    #[serde(deserialize_with="bounded_gestures")]gestures:Vec<GestureWire>,
}
impl WitnessWire{
    fn validate_shape(&self)->Result<(),Code>{
        let id=self.catalogue.model()?;
        if self.draft_revision>GESTURE_LIMIT as u64||self.gestures.len()>GESTURE_LIMIT{return Err(OUT_OF_RANGE)}
        if id.grouping==Grouping::CivilDateYmdFinite{
            let mut count=FiniteWireCount(0);serde_json::to_writer(&mut count,self).map_err(|_|OUT_OF_RANGE)?;
        }else if serde_json::to_vec(self).map_or(true,|b|b.len()>MAX_PACKET){return Err(OUT_OF_RANGE)}
        if self.intent==WitnessIntent::AllCurrent&&id.grouping!=Grouping::CivilDateYmdFinite{return Err(INVALID_SCHEMA)}
        if self.intent!=WitnessIntent::Selection{return if self.gestures.is_empty(){Ok(())}else{Err(INVALID_SCHEMA)}}
        if self.gestures.is_empty()||self.draft_revision!=self.gestures.len()as u64{return Err(INVALID_SCHEMA)}
        for (i,g) in self.gestures.iter().enumerate(){
            let p=g.publication.model()?;let s=g.selector.model(id.grouping)?;
            if p.token.id!=id||g.revision!=i as u64+1||!valid_key(&g.key)||s.parent()!=p.token.query.parent{return Err(INVALID_SCHEMA)}
        }
        // Future actor separately validates actual issued ACKed Drawn marker
        // witnesses, owner capabilities, prior criterion, and pure replay.
        Ok(())
    }
    pub(crate) fn valid_for_receipt(&self,scope:&Scope,pair:PairStamp,action:&super::super::Action)->bool{
        let Ok(id)=self.catalogue.model()else{return false};
        if self.validate_shape().is_err()||id.scope!=*scope||id.pair!=pair{return false}
        match(action,self.intent){
            (super::super::Action::ApplyFilter{column,criterion},WitnessIntent::Selection|WitnessIntent::MatchNone|WitnessIntent::AllCurrent)
                if column==&id.column&&criterion.column==id.column&&criterion.operator==super::super::FilterOperator::FacetSet&&criterion.selection.is_none()&&criterion.values.is_empty()=>
                criterion.paged_selection.as_ref().is_some_and(|p|p.model(&id).is_ok()&&
                    match(self.intent,p.mode()){(WitnessIntent::Selection,FacetMode::Include|FacetMode::Exclude)|(WitnessIntent::MatchNone,FacetMode::MatchNone)=>true,(WitnessIntent::AllCurrent,FacetMode::Include)=>id.grouping==Grouping::CivilDateYmdFinite,_=>false}),
            (super::super::Action::ClearFilter{column},WitnessIntent::Clear)=>column==&id.column,
            _=>false,
        }
    }
    fn matches_proof(&self,p:&ApplyProof)->bool{
        fn selector(w:&SelectorWire,s:&Selector)->bool{match(w,s){
            (SelectorWire::Value{value},Selector::Value(v))=>value==&v.value,
            (SelectorWire::Year{year},Selector::Year(y))=>year==y,
            (SelectorWire::Month{year,month},Selector::Month(y,m))=>year==y&&month==m,
            (SelectorWire::Day{year,month,day},Selector::Day(y,m,d))=>year==y&&month==m&&day==d,_=>false}}
        fn catalogue(w:&CatalogueWire,id:&CatalogueId)->bool{
            w.scope==id.scope&&w.pair==id.pair&&w.column==id.column&&w.grouping_id==id.grouping_id&&
                w.grouping.model()==id.grouping&&w.choices_revision==id.choices_revision&&w.catalog_revision==id.catalog_revision&&
                w.catalog_fingerprint==id.fingerprint&&w.session==id.session
        }
        fn token(w:&TokenWire,t:&ReadToken)->bool{
            catalogue(&w.catalogue,&t.id)&&w.nonce==t.nonce&&w.limit==t.limit&&w.cursor==t.cursor&&w.query.search==t.query.search&&
                match(&w.query.parent,&t.query.parent){(None,None)=>true,(Some(w),Some(t))=>selector(w,t),_=>false}
        }
        let intent=match p.desired{Desired::Selection(_)=>WitnessIntent::Selection,Desired::MatchNone=>WitnessIntent::MatchNone,
            Desired::Clear=>WitnessIntent::Clear,Desired::AllCurrent(_)=>WitnessIntent::AllCurrent};
        self.intent==intent&&catalogue(&self.catalogue,&p.id)&&self.draft_revision==p.revision&&self.gestures.len()==p.gestures.len()&&
            self.gestures.iter().zip(&p.gestures).all(|(w,g)|w.publication.serial==g.marker.publication.serial&&
                token(&w.publication.token,&g.marker.publication.token)&&w.key==g.marker.key&&selector(&w.selector,&g.marker.selector)&&
                w.desired==g.desired&&w.revision==g.revision)
    }
    fn of(p:&ApplyProof)->Self{
        let intent=match p.desired{Desired::Selection(_)=>WitnessIntent::Selection,Desired::MatchNone=>WitnessIntent::MatchNone,Desired::Clear=>WitnessIntent::Clear,Desired::AllCurrent(_)=>WitnessIntent::AllCurrent};
        Self{catalogue:CatalogueWire::of(&p.id),draft_revision:p.revision,intent,gestures:p.gestures.iter().map(|g|GestureWire{
            publication:PublicationWire::of(&g.marker.publication),key:g.marker.key.clone(),selector:SelectorWire::of(&g.marker.selector),desired:g.desired,revision:g.revision}).collect()}
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    use serde_json::{json,Value};
    use crate::data_nav::owner::Version;
    use crate::owner_header::{BodyStamp,HeaderStamp,Instance,FilterOperator,FilterEntry,FilterEmpty};
    fn scope()->Scope{Scope{instance:Instance{root:"Grid".into(),path:vec![]},lease:5,owner_incarnation:7,attachment:2,document_generation:1}}
    fn pair()->PairStamp{PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:4},body:BodyStamp{version:Version{generation:1,revision:2},data_epoch:2,source_epoch:7}}}
    fn profile()->ProfileWire{ProfileWire{grouping:GroupWire::CivilDateYmd,grouping_id:"s:Z3JvdXA".into(),catalog_revision:37,catalog_fingerprint:"a".repeat(64),
        allow_include:true,allow_exclude:true,allow_match_none:true,max_rules:64,value_kinds:vec![FilterValueKind::Null,FilterValueKind::Date],finite_universe:None}}
    fn root_req(kind:&str,args:Value)->Vec<u8>{let mut a=args.as_object().unwrap().clone();a.insert("kind".into(),json!(kind));serde_json::to_vec(&json!({"op":"paged_facet","paged_facet":a})).unwrap()}
    fn page()->PageWire{PageWire{nodes:vec![NodeWire{key:"year:2026".into(),selector:SelectorWire::Year{year:2026},caption:"2026".into(),enabled:true,whole_subtree:true,row_count:Some(120)},
        NodeWire{key:"null".into(),selector:SelectorWire::Value{value:FilterScalar::Null},caption:"(Empty)".into(),enabled:true,whole_subtree:false,row_count:None}],total:Some(2),next_cursor:None,complete:true}}
    fn actual_policy()->FilterPolicy{FilterPolicy{editor:FilterEditor::Facet,operators:vec![FilterOperator::FacetSet],
        value_kinds:vec![FilterValueKind::Null,FilterValueKind::Date],entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Reject}}
    fn actor()->HeldActor{HeldActor::new(&profile(),&actual_policy(),scope(),pair(),"i:1".into(),1,true,None).unwrap()}
    fn begin(a:&mut HeldActor,t:&TokenWire){assert!(a.exchange(&root_req("begin",json!({"token":t})),None).unwrap().is_none())}
    fn state(a:&mut HeldActor)->StateWire{
        let b=a.exchange(&root_req("state",json!({"scope":scope()})),None).unwrap().unwrap();serde_json::from_slice(&b).unwrap()
    }
    fn resolve_ack(a:&mut HeldActor,t:&TokenWire,data:PageWire)->PublicationWire{
        begin(a,t);let payload=root_req("resolve",json!({"token":t,"page":data}));
        assert_eq!(a.exchange(&payload,None),Err(STALE));
        let proof=t.model().unwrap();assert!(a.exchange(&payload,Some(&proof)).unwrap().is_none());
        let st=state(a);let pubw=st.publication.unwrap();assert_eq!(pubw.phase,PublicationPhase::PendingAdoption);
        let p=pubw.identity;let read=a.exchange(&root_req("page",json!({"publication":p})),None).unwrap().unwrap();
        let response:PageResponseWire=serde_json::from_slice(&read).unwrap();response.validate().unwrap();assert_eq!(response.publication,p);assert_eq!(response.page,data);
        assert!(a.session.marker(&p.model().unwrap(),&data.nodes[0].key).is_err());
        a.exchange(&root_req("adopt",json!({"publication":p})),None).unwrap();
        let end=state(a).terminal.unwrap();assert_eq!(end.kind,TerminalKind::Resolved);
        assert!(a.session.marker(&p.model().unwrap(),&data.nodes[0].key).is_err());
        a.exchange(&root_req("ack",json!({"terminal":end})),None).unwrap();
        assert!(a.session.marker(&p.model().unwrap(),&data.nodes[0].key).is_ok());p
    }
    #[test]
    fn paged_typed_packet_round_trip_strict_and_public_paired(){
        let mut a=actor();let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();
        let b=root_req("resolve",json!({"token":t,"page":page()}));assert!(matches!(parse(&b),Ok(Request::Resolve(_))));
        assert!(matches!(crate::owner_header_wire::parse(&b),Ok(crate::owner_header_wire::Request::PagedFacet(_))));
        let mut mixed:Value=serde_json::from_slice(&b).unwrap();mixed["facet"]=json!({"kind":"state","scope":scope()});
        assert!(crate::owner_header_wire::parse(&serde_json::to_vec(&mixed).unwrap()).is_err());
        let mut v:Value=serde_json::from_slice(&b).unwrap();v["paged_facet"]["token"].as_object_mut().unwrap().remove("cursor");
        assert!(parse(&serde_json::to_vec(&v).unwrap()).is_err());
        let mut v:Value=serde_json::from_slice(&b).unwrap();v["paged_facet"]["page"]["nodes"][0]["selector"]=json!({"kind":"day","year":2026,"month":2,"day":29});
        assert!(parse(&serde_json::to_vec(&v).unwrap()).is_err());
        let mut v:Value=serde_json::from_slice(&b).unwrap();v["paged_facet"]["token"]["catalogue"]["session"]=json!(1.0);
        assert!(parse(&serde_json::to_vec(&v).unwrap()).is_err());
        let mut v:Value=serde_json::from_slice(&b).unwrap();v["paged_facet"]["page"]["nodes"][1]["selector"]=json!({"kind":"value","value":{"kind":"date","value":"2026-01-01"}});
        assert!(parse(&serde_json::to_vec(&v).unwrap()).is_err());
        let duplicate=String::from_utf8(b).unwrap().replacen("\"complete\":true","\"complete\":true,\"complete\":true",1);
        assert!(parse(duplicate.as_bytes()).is_err());
        let mut invalid=profile();invalid.value_kinds.push(FilterValueKind::Text);assert!(invalid.policy(&actual_policy(),true).is_err());
        let empty=json!({"scope":scope(),"catalogue":null,"pending":null,"publication":null,"terminal":null,"last_ack":null,"retired":false});
        assert!(serde_json::from_value::<StateWire>(empty.clone()).unwrap().validate().is_ok());
        let mut missing=empty;missing.as_object_mut().unwrap().remove("terminal");assert!(serde_json::from_value::<StateWire>(missing).is_err());
    }
    #[test]
    fn paged_exchange_begin_resolve_read_adopt_ack_and_next_branch(){
        let mut a=actor();let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();
        assert_eq!(state(&mut a).pending.unwrap().phase,ReadPhase::Issued);
        let p=resolve_ack(&mut a,&t,page());let last=state(&mut a).last_ack.unwrap();
        let m=a.session.marker(&p.model().unwrap(),"year:2026").unwrap();a.session.toggle(&m,false).unwrap();
        let child=a.query(&QueryWire{parent:Some(SelectorWire::Year{year:2026}),search:"December".into()}).unwrap();
        // Lost previous ACK doesn't consume newer issued query.
        a.exchange(&root_req("ack",json!({"terminal":last})),None).unwrap();assert_eq!(state(&mut a).pending.unwrap().token,child);
        let data=PageWire{nodes:vec![NodeWire{key:"month:12".into(),selector:SelectorWire::Month{year:2026,month:12},caption:"December".into(),enabled:true,whole_subtree:true,row_count:Some(12)}],
            total:Some(2),next_cursor:Some("opaque-next".into()),complete:false};
        let p2=resolve_ack(&mut a,&child,data);
        let m2=a.session.marker(&p2.model().unwrap(),"month:12").unwrap();a.session.toggle(&m2,true).unwrap();
        let t2=a.next().unwrap();assert_eq!(t2.cursor.as_deref(),Some("opaque-next"));
        assert_eq!(a.session.apply_selection(),Err(BUSY));a.known_undelivered(&t2).unwrap();
        let proof=a.session.apply_selection().unwrap();proof.replay().unwrap();let w=WitnessWire::of(&proof);w.validate_shape().unwrap();
        let Desired::Selection(p)=proof.desired else{panic!("selection")};
        let c=CriterionWire{column:"i:1".into(),operator:"facet_set".into(),values:vec![],paged_selection:PredicateWire::of(&p)};
        assert_eq!(c.model(&a.session.id).unwrap(),p);
        let encoded=serde_json::to_vec(&w).unwrap();let decoded:WitnessWire=serde_json::from_slice(&encoded).unwrap();assert_eq!(decoded,w);
        let mut foreign=w;foreign.gestures[0].publication.token.catalogue.catalog_revision+=1;assert!(foreign.validate_shape().is_err());
        // The held worker stage now admits the detached typed criterion in
        // the real Header model. This is not public root mutation authority:
        // exact canonical bytes round-trip, but ordinary receipt and public
        // tagged claim still reject paged Apply without the matched witness.
        let value=serde_json::to_value(c).unwrap();
        let typed:crate::owner_header::FilterCriterion=serde_json::from_value(value.clone()).unwrap();
        typed.validate_basic().unwrap();assert_eq!(serde_json::to_value(&typed).unwrap(),value);
        let receipt=crate::owner_header::Receipt{serial:1,scope:scope(),expected:pair(),
            action:crate::owner_header::Action::ApplyFilter{column:"i:1".into(),criterion:typed},facet_witness:None,paged_facet_witness:None,origin:None};
        assert!(!receipt.valid());assert!(crate::owner_header_wire::parse(&serde_json::to_vec(&json!({"op":"claim","receipt":receipt})).unwrap()).is_err());
        let mut paired=receipt;paired.paged_facet_witness=Some(decoded);
        assert!(paired.valid());assert!(matches!(crate::owner_header_wire::parse(&serde_json::to_vec(&json!({"op":"claim","receipt":paired})).unwrap()),Ok(crate::owner_header_wire::Request::Claim(_))));
        let mut wrong_pair=paired.clone();wrong_pair.expected.header.filters+=1;assert!(!wrong_pair.valid());
        // Parser is shape-only; Book later requires an actual exact minted
        // root receipt and worker held action, never authorizes from bytes.
        let reset=WitnessWire::of(&a.session.explicit_reset(Desired::MatchNone).unwrap());assert!(reset.gestures.is_empty());reset.validate_shape().unwrap();
    }
    #[test]
    fn owner_return_negative_terminal_and_exact_ack_no_fabrication(){
        let mut a=actor();let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();begin(&mut a,&t);
        let reject=root_req("reject",json!({"token":t}));
        assert_eq!(a.exchange(&reject,None),Err(STALE));let rt=t.model().unwrap();
        a.exchange(&reject,Some(&rt)).unwrap();assert_eq!(a.next(),Err(BUSY));
        let rejected=state(&mut a).terminal.unwrap();assert_eq!(rejected.kind,TerminalKind::Rejected);
        let mut wrong=rejected.clone();wrong.kind=TerminalKind::Cancelled;
        assert_eq!(a.exchange(&root_req("ack",json!({"terminal":wrong})),None),Err(STALE));
        a.exchange(&root_req("ack",json!({"terminal":rejected})),None).unwrap();
        let newer=a.next().unwrap();
        let cancel=root_req("cancel",json!({"token":newer}));
        assert_eq!(a.exchange(&cancel,None),Err(STALE));let nt=newer.model().unwrap();
        a.exchange(&cancel,Some(&nt)).unwrap();let terminal=state(&mut a).terminal.unwrap();assert_eq!(terminal.kind,TerminalKind::Cancelled);
        a.exchange(&root_req("ack",json!({"terminal":rejected})),None).unwrap();assert_eq!(a.next(),Err(BUSY));
        a.exchange(&root_req("ack",json!({"terminal":terminal})),None).unwrap();assert!(state(&mut a).terminal.is_none());
        let retire=a.next().unwrap();let mut id=a.session.id.clone();id.catalog_revision+=1;
        let policy=a.session.policy.clone();assert_eq!(a.session.revalidate(&id,&policy),Err(STALE));
        let st=state(&mut a);assert!(st.retired);assert_eq!(st.pending.unwrap().phase,ReadPhase::Retiring);assert_eq!(a.next(),Err(STALE));
        let cancel=root_req("cancel",json!({"token":retire}));let proof=retire.model().unwrap();
        a.exchange(&cancel,Some(&proof)).unwrap();let end=state(&mut a).terminal.unwrap();
        a.exchange(&root_req("ack",json!({"terminal":end})),None).unwrap();assert!(state(&mut a).terminal.is_none());
        let mut foreign=scope();foreign.lease+=1;assert_eq!(a.exchange(&root_req("state",json!({"scope":foreign})),None),Err(STALE));
    }
    #[test]
    fn retired_adopted_page_never_revivable_positive_ack(){
        let mut a=actor();let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();begin(&mut a,&t);
        let proof=t.model().unwrap();a.exchange(&root_req("resolve",json!({"token":t,"page":page()})),Some(&proof)).unwrap();
        let p=state(&mut a).publication.unwrap().identity;
        a.exchange(&root_req("adopt",json!({"publication":p})),None).unwrap();let positive=state(&mut a).terminal.unwrap();
        a.session.retire();let s=state(&mut a);assert!(s.retired&&s.publication.is_none()&&s.terminal.is_none());
        assert_eq!(s.pending.unwrap().phase,ReadPhase::Retiring);
        assert_eq!(a.exchange(&root_req("ack",json!({"terminal":positive})),None),Err(STALE));
        assert_eq!(a.exchange(&root_req("page",json!({"publication":p})),None),Err(STALE));
        a.exchange(&root_req("cancel",json!({"token":t})),Some(&proof)).unwrap();
        let negative=state(&mut a).terminal.unwrap();assert_eq!(negative.kind,TerminalKind::Cancelled);
        a.exchange(&root_req("ack",json!({"terminal":negative})),None).unwrap();assert!(state(&mut a).pending.is_none());
    }
    #[test]
    fn finite_universe_profile_and_witness_strict_wire(){
        let mut old=serde_json::to_value(profile()).unwrap();assert!(old.get("finite_universe").is_none());
        old["finite_universe"]=json!([]);assert!(serde_json::from_value::<ProfileWire>(old.clone()).unwrap().policy(&actual_policy(),true).is_err());
        let mut v=old;v["grouping"]="civil_date_ymd_finite".into();v["allow_exclude"]=false.into();
        v["finite_universe"]=json!([{"kind":"value","value":{"kind":"null"}},{"kind":"day","year":2024,"month":2,"day":29}]);
        let p:ProfileWire=serde_json::from_value(v.clone()).unwrap();p.policy(&actual_policy(),true).unwrap();
        for raw in p.finite_universe.as_ref().unwrap(){
            let s=raw.model(Grouping::CivilDateYmdFinite).unwrap();
            assert_eq!(s.finite_wire_len(),serde_json::to_vec(raw).unwrap().len());
        }
        assert_eq!(serde_json::to_value(&p).unwrap(),v);
        let mut bad=v.clone();bad["finite_universe"]=Value::Null;assert!(serde_json::from_value::<ProfileWire>(bad).is_err());
        let mut bad=v.clone();bad.as_object_mut().unwrap().remove("finite_universe");
        assert!(serde_json::from_value::<ProfileWire>(bad).unwrap().policy(&actual_policy(),true).is_err());
        for bad_leaf in [json!({"kind":"year","year":2024}),json!({"kind":"day","year":2023,"month":2,"day":29}),
            json!({"kind":"value","value":{"kind":"date","value":"2024-02-29"}}),json!({"kind":"day","year":2024,"month":2,"day":29,"extra":true})]{
            let mut bad=v.clone();bad["finite_universe"]=json!([bad_leaf]);
            assert!(serde_json::from_value::<ProfileWire>(bad).ok().and_then(|p|p.policy(&actual_policy(),true).ok()).is_none());
        }
        let mut over=v.clone();over["finite_universe"]=json!(vec![json!({"kind":"value","value":{"kind":"null"}});257]);
        assert!(serde_json::from_value::<ProfileWire>(over).is_err());
        let mut dup=v.clone();dup["finite_universe"]=json!([v["finite_universe"][0].clone(),v["finite_universe"][0].clone()]);
        assert!(serde_json::from_value::<ProfileWire>(dup).unwrap().policy(&actual_policy(),true).is_err());
        let mut a=HeldActor::new(&p,&actual_policy(),scope(),pair(),"i:1".into(),1,true,None).unwrap();
        let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();
        let page:PageWire=serde_json::from_value(json!({"nodes":[
            {"key":"null","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Blank","enabled":true,"whole_subtree":false,"row_count":0},
            {"key":"year:2024","selector":{"kind":"year","year":2024},"caption":"2024","enabled":true,"whole_subtree":true,"row_count":1}],
            "total":2,"next_cursor":null,"complete":true})).unwrap();
        resolve_ack(&mut a,&t,page);
        let proof=a.session.all_current().unwrap();let w=WitnessWire::of(&proof);w.validate_shape().unwrap();
        assert_eq!(w.intent,WitnessIntent::AllCurrent);
        let mut bad=w.clone();bad.catalogue.grouping=GroupWire::CivilDateYmd;assert!(bad.validate_shape().is_err());
    }

    #[test]
    fn finite_read_reserves_all_token_paths_before_nonce_or_chain(){
        let mut p=profile();p.grouping=GroupWire::CivilDateYmdFinite;p.allow_exclude=false;
        p.finite_universe=Some(vec![SelectorWire::Day{year:2024,month:2,day:29},SelectorWire::Day{year:2025,month:1,day:1}]);
        let mut a=HeldActor::new(&p,&actual_policy(),scope(),pair(),"i:1".into(),1,true,None).unwrap();
        let t=a.query(&QueryWire{parent:None,search:String::new()}).unwrap();
        assert!(a.read_reserve>0);
        let data:PageWire=serde_json::from_value(json!({"nodes":[{"key":"year:2024","selector":{"kind":"year","year":2024},"caption":"2024","enabled":true,"whole_subtree":true,"row_count":1}],"total":2,"next_cursor":"next","complete":false})).unwrap();
        resolve_ack(&mut a,&t,data);assert_eq!(a.read_reserve,0);
        let before=(a.session.nonce,a.session.chain.query.clone(),a.session.chain.loaded,a.session.chain.next.clone(),a.session.last_ack.clone(),a.session.cache.len());
        let owned=model_session_memory(&a.session);let old=a.session.finite_header_charge;
        // The existing actual model fits, but no extra positive read
        // liability fits; no nonce or draft/query/cache can be spent.
        a.session.finite_header_charge=PROOF_BYTES-owned-1;
        assert!(finite_budget(a.session.finite_live_cost()).is_ok());
        assert!(matches!(a.next(),Err(OUT_OF_RANGE)));
        assert!(matches!(a.query(&QueryWire{parent:None,search:"\u{6c49}".repeat(100)}),Err(OUT_OF_RANGE)));
        assert!(matches!(a.query(&QueryWire{parent:Some(SelectorWire::Year{year:2024}),search:String::new()}),Err(OUT_OF_RANGE)));
        assert_eq!((a.session.nonce,a.session.chain.query.clone(),a.session.chain.loaded,a.session.chain.next.clone(),a.session.last_ack.clone(),a.session.cache.len()),before);
        assert!(a.session.pending.is_none());assert_eq!(a.read_reserve,0);
        a.session.finite_header_charge=old;
        let next=a.next().unwrap();assert_eq!(next.nonce,t.nonce+1);assert!(a.read_reserve>0);
        a.known_undelivered(&next).unwrap();assert_eq!(a.read_reserve,0);assert!(a.session.pending.is_none());
    }
    #[test]
    fn finite_canonical_transport_matches_actual_serializer_capacity(){
        let mut p=profile();p.grouping=GroupWire::CivilDateYmdFinite;p.allow_exclude=false;
        p.finite_universe=Some(vec![SelectorWire::Day{year:2024,month:2,day:29}]);
        let mut a=HeldActor::new(&p,&actual_policy(),scope(),pair(),"i:1".into(),1,true,None).unwrap();
        let t=a.query(&QueryWire{parent:None,search:"漢\"".repeat(100)}).unwrap();
        let actual=serde_json::to_string(&t).unwrap();
        let mut count=TransportCount{len:0,capacity:128,resize_peak:128};
        serde_json::to_writer(&mut count,&t).unwrap();assert_eq!(count.len,actual.len());assert_eq!(count.capacity,actual.capacity());
        let c=std::ffi::CString::new(actual.as_str()).unwrap();
        assert_eq!(c.as_bytes_with_nul().len(),actual.len()+1);
        assert!(transport_bound(&t,&t.catalogue.scope.instance.root,"table_paged_filter_choices_load").unwrap()>=actual.capacity()+c.as_bytes_with_nul().len());
        a.known_undelivered(&t).unwrap();
    }
    #[test]
    fn finite_actual_witness_heap_and_borrowed_terminal_identity(){
        // Build a genuine finite actor and a delivered, adopted, ACKed page
        // whose long Unicode query and key appear in the real gesture proof.
        let mut p=profile();p.grouping=GroupWire::CivilDateYmdFinite;p.allow_exclude=false;
        p.finite_universe=Some(vec![SelectorWire::Day{year:2024,month:2,day:29},SelectorWire::Day{year:2025,month:1,day:1}]);
        let mut a=HeldActor::new(&p,&actual_policy(),scope(),pair(),"i:1".into(),1,true,None).unwrap();
        let query="\u{6c49}".repeat(100);let key="k".repeat(64);
        let t=a.query(&QueryWire{parent:None,search:query.clone()}).unwrap();
        let data:PageWire=serde_json::from_value(json!({"nodes":[{"key":key,"selector":{"kind":"year","year":2024},"caption":query,"enabled":true,"whole_subtree":true,"row_count":1}],"total":1,"next_cursor":null,"complete":true})).unwrap();
        let pubw=resolve_ack(&mut a,&t,data);
        let marker=a.session.marker(&pubw.model().unwrap(),&key).unwrap();
        a.session.toggle(&marker,false).unwrap();
        let proof=a.session.apply_selection().unwrap();
        let w=WitnessWire::of(&proof);w.validate_shape().unwrap();assert!(w.matches_proof(&proof));
        let mut retained=w.clone();
        retained.gestures[0].publication.token.query.search.reserve(8192);
        retained.gestures[0].key.reserve(8192);
        assert_eq!(w,retained);assert_eq!(serde_json::to_vec(&w).unwrap(),serde_json::to_vec(&retained).unwrap());
        assert!(witness_heap(&retained)>witness_heap(&w));
        let offered=retained.clone();let future=offered.clone();
        let live=witness_heap(&retained)+witness_heap(&offered)+witness_heap(&future);
        assert!(live>witness_heap(&offered));assert!(finite_budget(PROOF_BYTES-live+live).is_ok());
        assert_eq!(finite_budget(PROOF_BYTES-live+live+1),Err(OUT_OF_RANGE));
        let mut wrong=w.clone();wrong.gestures[0].publication.token.query.search.push('x');
        assert!(!wrong.matches_proof(&proof));let mut wrong=w.clone();wrong.gestures[0].key.push('x');
        assert!(!wrong.matches_proof(&proof));let mut wrong=w.clone();wrong.gestures[0].revision+=1;
        assert!(!wrong.matches_proof(&proof));let mut wrong=w.clone();wrong.gestures[0].desired=!wrong.gestures[0].desired;
        assert!(!wrong.matches_proof(&proof));
    }
    #[test]
    fn finite_civil_multiple_profiles_retained_header_budget(){
        let u=(1..=256).map(|year|json!({"kind":"day","year":year,"month":1,"day":1})).collect::<Vec<_>>();
        let mut v=serde_json::to_value(profile()).unwrap();v["grouping"]="civil_date_ymd_finite".into();
        v["allow_exclude"]=false.into();v["max_rules"]=256.into();v["finite_universe"]=json!(u);
        let mut columns=vec![];
        for i in 1..=256{
            let key=format!("i:{i}");let mut p=v.clone();p["grouping_id"]=key.clone().into();
            columns.push(json!({"key":key,"caption":"Date","visible":i==1,"mandatory":false,"eligible":true,"visibility":true,
                "move":false,"sort":true,"filter_active":false,"filter_summary":"","width_dip":100,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},
                    "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                    "paged_values":p}}))
        }
        let h:crate::owner_header::Header=serde_json::from_value(json!({
            "stamp":pair().header,"columns":columns,"visible_order":["i:1"],"sort":[],"presets":[],
            "source_total":1,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":"","inline_filter_profile":"b1"})).unwrap();
        let mut view=crate::owner_header::HeaderRender::new(scope(),pair(),h);
        // Compare both real profile Vec allocation charges to the book
        // capacity ceiling, not an architecture-dependent guessed margin.
        let expected=view.header.columns.iter().map(|c|{
            let p=c.inline_filter.as_ref().unwrap().paged_values.as_ref().unwrap();
            p.policy(&actual_policy(),true).unwrap();
            p.finite_raw_cost().unwrap()
        }).collect::<Vec<_>>();
        let total=expected.iter().sum::<usize>();
        assert_eq!(finite_header_memory(&view.header),Ok(total));
        let in_bound=expected.iter().scan(0usize,|n,x|{*n+=x;Some(*n)}).take_while(|n|*n<=PROOF_BYTES).count();
        assert!(in_bound>0);view.header.columns.truncate(in_bound);
        assert_eq!(finite_header_memory(&view.header),Ok(expected[..in_bound].iter().sum()));
    }

}

#[cfg(test)]
#[path = "owner_header_facet_paged_renderer.rs"]
mod renderer;
