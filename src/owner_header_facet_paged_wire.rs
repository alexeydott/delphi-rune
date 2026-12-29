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
fn bounded_gestures<'de,D:Deserializer<'de>>(d:D)->Result<Vec<GestureWire>,D::Error>{bounded_named::<D,GestureWire,GESTURE_LIMIT>(d)}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
enum GroupWire{PagedFlat,CivilDateYmd}
impl GroupWire{
    fn model(self)->Grouping{match self{Self::PagedFlat=>Grouping::FlatPaged,Self::CivilDateYmd=>Grouping::CivilDateYmd}}
    fn of(g:Grouping)->Self{match g{Grouping::FlatPaged=>Self::PagedFlat,Grouping::CivilDateYmd=>Self::CivilDateYmd}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ProfileWire{
    grouping:GroupWire,grouping_id:String,catalog_revision:u64,catalog_fingerprint:String,
    allow_include:bool,allow_exclude:bool,allow_match_none:bool,max_rules:u16,value_kinds:Vec<FilterValueKind>,
}
impl ProfileWire{
    fn policy(&self,actual:&FilterPolicy,clear_allowed:bool)->Result<Policy,Code>{
        actual.validate(clear_allowed)?;
        if actual.editor!=FilterEditor::Facet||actual.value_kinds!=self.value_kinds{return Err(INVALID_SCHEMA)}
        let p=Policy{clear:clear_allowed,match_none:self.allow_match_none,allow_include:self.allow_include,
            allow_exclude:self.allow_exclude,max_rules:self.max_rules,value_kinds:self.value_kinds.clone()};
        p.validate()?;
        // First held portable Facet profile retains existing one non-null
        // kind plus optional Null. Profile value_kinds must match actual
        // Facet policy in future root actor.
        let nonnull:Vec<_>=p.value_kinds.iter().copied().filter(|k|*k!=FilterValueKind::Null).collect();
        if nonnull.len()!=1||self.grouping==GroupWire::CivilDateYmd&&nonnull[0]!=FilterValueKind::Date||
            !valid_key(&self.grouping_id)||self.catalog_revision==0||self.catalog_fingerprint.len()!=64||
            !self.catalog_fingerprint.bytes().all(|b|b.is_ascii_digit()||(b'a'..=b'f').contains(&b)){return Err(INVALID_SCHEMA)}
        Ok(p)
    }
    pub(crate) fn validate_projection(&self,actual:&FilterPolicy,clear_allowed:bool,total:&mut usize)->Result<(),Code>{
        self.policy(actual,clear_allowed)?;
        super::super::text(&self.grouping_id,total)?;super::super::text(&self.catalog_fingerprint,total)
    }
    pub(crate) fn stable_matches(&self,other:&Self)->bool{
        self.grouping==other.grouping&&self.grouping_id==other.grouping_id&&self.allow_include==other.allow_include&&
            self.allow_exclude==other.allow_exclude&&self.allow_match_none==other.allow_match_none&&
            self.max_rules==other.max_rules&&self.value_kinds==other.value_kinds
    }
    pub(crate) fn catalogue_identity(&self)->(&str,&str,u64,&str){
        (match self.grouping{GroupWire::PagedFlat=>"paged_flat",GroupWire::CivilDateYmd=>"civil_date_ymd"},&self.grouping_id,self.catalog_revision,&self.catalog_fingerprint)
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
}
impl HeldActor{
    fn new(profile:&ProfileWire,actual:&FilterPolicy,scope:Scope,pair:PairStamp,column:String,session:u64,clear_allowed:bool,prior:Option<&PredicateWire>)->Result<Self,Code>{
        let policy=profile.policy(actual,clear_allowed)?;
        let id=profile.catalogue(scope,pair,column,session)?;
        let prior=prior.map(|p|p.model(&id)).transpose()?;
        Ok(Self{session:Session::new(id,policy,prior)?,negative:None,last_ack:None})
    }
    // Internal only: eventual native presented-marker route opens query and
    // posts this exact actor-minted token. No tagged caller can mint one.
    fn query(&mut self,q:&QueryWire)->Result<TokenWire,Code>{
        self.session.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;self.session.open_query(q.model(self.session.id.grouping)?)?;Ok(TokenWire::of(&self.session.request()?))
    }
    fn next(&mut self)->Result<TokenWire,Code>{Ok(TokenWire::of(&self.session.request()?))}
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
                self.last_ack=Some(t);Ok(None)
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
    fn known_undelivered(&mut self,t:&TokenWire)->Result<(),Code>{self.session.discard_known_undelivered(&t.model()?)}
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
    pub previous:bool,pub next:bool,pub back:bool,pub can_search:bool,pub apply:bool,pub clear:bool,pub none:bool,
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct PagedPanelNode{
    pub key:String,pub caption:String,pub count:Option<u64>,pub state:RuleState,pub expand:bool,pub toggle:bool,pub desired:bool,
}

impl PagedLane{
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
    pub(crate) fn open(&mut self,view:&super::super::HeaderRender,column:&str)->Result<TokenWire,Code>{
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
        let t=a.query(&QueryWire{parent:None,search:String::new()})?;
        if let Some(old)=self.actor.as_ref().and_then(|a|a.last_ack.clone()){self.previous_ack=Some(old)}
        self.next_session=session;self.view_revision=1;self.actor=Some(a);self.display=None;self.delivered=None;Ok(t)
    }
    pub(crate) fn current(&mut self,view:&super::super::HeaderRender,session:u64)->Result<(),Code>{
        if self.held.is_some(){return Err(BUSY)}
        let a=self.actor.as_mut().ok_or(STALE)?;
        if a.session.id.session!=session{return Err(STALE)}
        let result=(||{
            let f=view.header.column(&a.session.id.column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(STALE)?;
            let p=f.paged_values.as_ref().ok_or(STALE)?;let policy=f.policy.as_ref().ok_or(STALE)?;
            let id=p.catalogue(view.scope.clone(),view.pair,a.session.id.column.clone(),session)?;
            let policy=p.policy(policy,f.clear_allowed)?;
            a.session.revalidate(&id,&policy)
        })();
        if result.is_err(){a.session.retire();self.display=None}result
    }
    pub(crate) fn query(&mut self,view:&super::super::HeaderRender,session:u64,revision:u64,command:PagedQuery)->Result<Option<TokenWire>,Code>{
        if revision!=self.view_revision{return Err(STALE)}
        let next_revision=revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.current(view,session)?;let a=self.actor.as_mut().ok_or(STALE)?;a.session.idle()?;
        let mut query=a.session.chain.query.clone();
        let minted=match command{
            PagedQuery::Next=>{
                if let Some(i)=self.display.as_ref().and_then(|p|a.session.cache.iter().position(|c|&c.publication==p)){
                    if let Some(c)=a.session.cache.get(i+1){self.display=Some(c.publication.clone());self.view_revision=next_revision;return Ok(None)}
                }
                a.next()?
            },
            PagedQuery::Previous=>{
                let i=self.display.as_ref().and_then(|p|a.session.cache.iter().position(|c|&c.publication==p)).filter(|i|*i>0).ok_or(STALE)?;
                self.display=Some(a.session.cache[i-1].publication.clone());self.view_revision=next_revision;return Ok(None)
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
        self.display=None;self.delivered=None;self.view_revision=next_revision;Ok(Some(minted))
    }
    pub(crate) fn toggle(&mut self,view:&super::super::HeaderRender,session:u64,g:PagedGesture)->Result<(),Code>{
        if g.revision!=self.view_revision{return Err(STALE)}
        let next_revision=g.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.current(view,session)?;let a=self.actor.as_mut().ok_or(STALE)?;
        let p=g.page.model()?;if self.display.as_ref()!=Some(&p){return Err(STALE)}
        let m=a.session.marker(&p,&g.key)?;a.session.toggle(&m,g.desired)?;
        self.view_revision=next_revision;Ok(())
    }
    pub(crate) fn mark_delivered(&mut self,t:&TokenWire)->Result<(),Code>{
        let t=t.model()?;let a=self.actor.as_ref().ok_or(STALE)?;
        if self.delivered.is_some()||!matches!(a.session.pending.as_ref(),Some(Pending::Issued(current))if current==&t){return Err(STALE)}
        self.delivered=Some(t);Ok(())
    }
    pub(crate) fn known_undelivered(&mut self,t:&TokenWire)->Result<(),Code>{
        if self.delivered.is_some(){return Err(STALE)}
        // EventTarget errors are proved pre-callback by caller. Never called
        // for a timeout or unknown foreign return.
        let revision=self.view_revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        self.actor.as_mut().ok_or(STALE)?.known_undelivered(t)?;self.view_revision=revision;Ok(())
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
                    let Ok(rules)=changed_rules(&s.rules,s.mode,n,desired,s.policy.max_rules as usize)else{return false};
                    if rules==s.rules{return false}
                    let bytes=s.gesture_bytes.saturating_add(Gesture{marker:m,node:n.clone(),desired,revision}.cost());
                    s.id.cost().saturating_add(s.prior.as_ref().map_or(0,Predicate::cost))
                       .saturating_add(escaped(&s.id.grouping_id)+rules_cost(&rules)+128)
                       .saturating_add(bytes).saturating_add(1024)<=PROOF_BYTES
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
            none:idle&&index.is_some()&&s.explicit_reset(Desired::MatchNone).is_ok()};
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
            self.previous_ack=None;return Ok((result,true))
        }
        if let Request::Begin(t)=&request{if self.delivered.as_ref()!=Some(t){return Err(STALE)}}
        let proof=if let Some(t)=request.return_token(){
            if self.delivered.as_ref()!=Some(t){return Err(STALE)}Some(t.clone())
        }else{None};
        Ok((a.dispatch(request,proof.as_ref())?,true))
    }
}
pub(crate) struct PreparedPagedAction{
    pub action:super::super::Action,pub witness:WitnessWire,proof:ApplyProof,
}
struct HeldPagedAction{receipt:super::super::Receipt,proof:ApplyProof}
impl PagedLane{
    pub(crate) fn prepare_action(&mut self,view:&super::super::HeaderRender,session:u64,revision:u64,intent:WitnessIntent)->Result<PreparedPagedAction,Code>{
        if revision!=self.view_revision||self.display.is_none(){return Err(STALE)}
        self.current(view,session)?;
        let a=self.actor.as_ref().ok_or(STALE)?;
        let proof=match intent{
            WitnessIntent::Selection=>a.session.apply_selection()?,
            WitnessIntent::MatchNone=>a.session.explicit_reset(Desired::MatchNone)?,
            WitnessIntent::Clear=>a.session.explicit_reset(Desired::Clear)?,
        };
        let witness=WitnessWire::of(&proof);witness.validate_shape()?;
        let action=match &proof.desired{
            Desired::Selection(p)=>super::super::Action::ApplyFilter{column:proof.id.column.clone(),criterion:super::super::FilterCriterion{
                column:proof.id.column.clone(),operator:super::super::FilterOperator::FacetSet,values:vec![],selection:None,paged_selection:Some(PredicateWire::of(p))}},
            Desired::MatchNone=>super::super::Action::ApplyFilter{column:proof.id.column.clone(),criterion:super::super::FilterCriterion{
                column:proof.id.column.clone(),operator:super::super::FilterOperator::FacetSet,values:vec![],selection:None,
                paged_selection:Some(PredicateWire{grouping_id:proof.id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]})}},
            Desired::Clear=>super::super::Action::ClearFilter{column:proof.id.column.clone()},
        };
        action.validate(&view.header)?;
        Ok(PreparedPagedAction{action,witness,proof})
    }
    // Only Book's one native root offer path can hold this prevalidated
    // proposal; no raw caller can supply proof or alter the source.
    pub(crate) fn hold_action(&mut self,r:&super::super::Receipt,p:PreparedPagedAction)->Result<(),Code>{
        if self.held.is_some()||r.paged_facet_witness.as_ref()!=Some(&p.witness)||r.action!=p.action||
            r.scope!=p.proof.id.scope||r.expected!=p.proof.id.pair||r.serial==0{return Err(STALE)}
        let a=self.actor.as_ref().ok_or(STALE)?;
        if a.session.id!=p.proof.id||a.session.policy!=p.proof.policy||a.session.revision!=p.proof.revision||a.session.pending.is_some()||a.session.retired{return Err(STALE)}
        self.held=Some(HeldPagedAction{receipt:r.clone(),proof:p.proof});Ok(())
    }
    pub(crate) fn held_receipt_matches(&self,r:&super::super::Receipt)->bool{
        self.held.as_ref().is_some_and(|h|h.receipt==*r)
    }
    pub(crate) fn release_action(&mut self,r:&super::super::Receipt)->Result<(),Code>{
        let h=self.held.as_ref().ok_or(STALE)?;
        if h.receipt!=*r||r.paged_facet_witness.as_ref()!=Some(&WitnessWire::of(&h.proof)){return Err(STALE)}
        self.held=None;self.invalidate();Ok(())
    }
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum WitnessIntent{Selection,MatchNone,Clear}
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
        if serde_json::to_vec(self).map_or(true,|b|b.len()>MAX_PACKET){return Err(OUT_OF_RANGE)}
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
            (super::super::Action::ApplyFilter{column,criterion},WitnessIntent::Selection|WitnessIntent::MatchNone)
                if column==&id.column&&criterion.column==id.column&&criterion.operator==super::super::FilterOperator::FacetSet&&criterion.selection.is_none()&&criterion.values.is_empty()=>
                criterion.paged_selection.as_ref().is_some_and(|p|p.model(&id).is_ok()&&
                    match(self.intent,p.mode()){(WitnessIntent::Selection,FacetMode::Include|FacetMode::Exclude)|(WitnessIntent::MatchNone,FacetMode::MatchNone)=>true,_=>false}),
            (super::super::Action::ClearFilter{column},WitnessIntent::Clear)=>column==&id.column,
            _=>false,
        }
    }
    fn of(p:&ApplyProof)->Self{
        let intent=match p.desired{Desired::Selection(_)=>WitnessIntent::Selection,Desired::MatchNone=>WitnessIntent::MatchNone,Desired::Clear=>WitnessIntent::Clear};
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
        allow_include:true,allow_exclude:true,allow_match_none:true,max_rules:64,value_kinds:vec![FilterValueKind::Null,FilterValueKind::Date]}}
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
}

#[cfg(test)]
#[path = "owner_header_facet_paged_renderer.rs"]
mod renderer;
