// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Test-held B2b grouped/paged model. No raw request, provider call, widget,
//! native receipt, or public child activation. Publication and marker
//! evidence here is logical; the real actor must prove native Drawn separately.
use super::{Scope,PairStamp,valid_key};
use super::filter::{FacetSelector,FilterScalar,FilterValueKind,FacetMode};
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use std::{cmp::Ordering,collections::VecDeque};

const PAGE_LIMIT:usize=128;
const PAGE_CACHE:usize=4;
const SEEN_LIMIT:usize=4096;
const SEEN_BYTES:usize=4*1024*1024;
const CURSOR_LIMIT:usize=256;
const RULE_LIMIT:usize=512;
const GESTURE_LIMIT:usize=512;
const PROOF_BYTES:usize=4*1024*1024;
const OBSERVATION_LIMIT:usize=4096;
const OBSERVATION_BYTES:usize=4*1024*1024;
fn escaped(s:&str)->usize{serde_json::to_vec(s).map_or(PROOF_BYTES+1,|b|b.len())}

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Grouping{FlatPaged,CivilDateYmd}
#[derive(Clone,Debug,PartialEq,Eq)]
struct CatalogueId{
    scope:Scope,pair:PairStamp,column:String,grouping_id:String,grouping:Grouping,
    choices_revision:u64,catalog_revision:u64,fingerprint:String,session:u64,
}
impl CatalogueId{
    fn validate(&self)->Result<(),Code>{
        if !self.scope.valid()||!self.pair.valid()||self.pair.body.source_epoch!=self.scope.owner_incarnation||
            !valid_key(&self.column)||!valid_key(&self.grouping_id)||self.choices_revision==0||
            self.choices_revision!=self.pair.header.choices||self.catalog_revision==0||self.session==0||self.fingerprint.len()!=64||
            !self.fingerprint.bytes().all(|b|b.is_ascii_digit()||(b'a'..=b'f').contains(&b)){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn cost(&self)->usize{
        serde_json::to_vec(&self.scope).map_or(PROOF_BYTES+1,|b|b.len())+
        serde_json::to_vec(&self.pair).map_or(PROOF_BYTES+1,|b|b.len())+
        escaped(&self.column)+escaped(&self.grouping_id)+escaped(&self.fingerprint)+512
    }
}
#[derive(Clone,Debug,PartialEq,Eq)]
enum Selector{
    Value(FacetSelector),Year(u16),Month(u16,u8),Day(u16,u8,u8),
}
impl Selector{
    fn validate(&self,g:Grouping)->Result<(),Code>{
        match (g,self){
            (Grouping::FlatPaged,Self::Value(v))=>v.validate(),
            // One canonical spelling of each period. Null is a separate leaf;
            // Value(Date) is deliberately forbidden in civil grouping.
            (Grouping::CivilDateYmd,Self::Value(v)) if matches!(v.value,FilterScalar::Null)=>v.validate(),
            (Grouping::CivilDateYmd,Self::Year(y)) if (1..=9999).contains(y)=>Ok(()),
            (Grouping::CivilDateYmd,Self::Month(y,m)) if (1..=9999).contains(y)&&(1..=12).contains(m)=>Ok(()),
            (Grouping::CivilDateYmd,Self::Day(y,m,d))=>
                FilterScalar::Date{value:format!("{y:04}-{m:02}-{d:02}")}.validate(),
            _=>Err(INVALID_SCHEMA),
        }
    }
    fn value_kind(&self)->FilterValueKind{
        use FilterValueKind as K;
        match self{
            Self::Value(v)=>match &v.value{FilterScalar::Null=>K::Null,FilterScalar::Text{..}=>K::Text,FilterScalar::Boolean{..}=>K::Boolean,
                FilterScalar::Signed{..}=>K::Signed,FilterScalar::Unsigned{..}=>K::Unsigned,FilterScalar::Decimal{..}=>K::Decimal,FilterScalar::Date{..}=>K::Date},
            Self::Year(_)|Self::Month(..)|Self::Day(..)=>K::Date,
        }
    }
    fn rank(&self)->u8{match self{Self::Value(_)=>0,Self::Year(_)=>1,Self::Month(..)=>2,Self::Day(..)=>3}}
    fn cmp(&self,b:&Self)->Ordering{
        self.rank().cmp(&b.rank()).then_with(||match(self,b){
            (Self::Value(a),Self::Value(b))=>a.canonical_cmp(b),
            (Self::Year(a),Self::Year(b))=>a.cmp(b),
            (Self::Month(a,b),Self::Month(c,d))=>(a,b).cmp(&(c,d)),
            (Self::Day(a,b,c),Self::Day(d,e,f))=>(a,b,c).cmp(&(d,e,f)),
            _=>Ordering::Equal,
        })
    }
    fn parent(&self)->Option<Self>{match self{Self::Month(y,_)=>Some(Self::Year(*y)),Self::Day(y,m,_)=>Some(Self::Month(*y,*m)),_=>None}}
    fn branch(&self)->bool{matches!(self,Self::Year(_)|Self::Month(..))}
    fn under(&self,ancestor:&Self)->bool{
        let mut p=self.parent();
        while let Some(a)=p{if &a==ancestor{return true}p=a.parent()}
        false
    }
    fn cost(&self)->usize{match self{Self::Value(v)=>serde_json::to_vec(v).map_or(SEEN_BYTES+1,|s|s.len())+64,_=>64}}
    // Deterministic cross-language conservative UTF-16 payload envelope.
    fn observation_units(&self)->usize{
        match self{
            Self::Value(v)=>match &v.value{
                FilterScalar::Null=>0,FilterScalar::Boolean{..}=>1,
                FilterScalar::Signed{value}=>value.to_string().len(),FilterScalar::Unsigned{value}=>value.to_string().len(),
                FilterScalar::Text{value}|FilterScalar::Decimal{value}|FilterScalar::Date{value}=>value.encode_utf16().count()
            },_=>0
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Rule{selector:Selector,include:bool}
fn rules_cost(rules:&[Rule])->usize{rules.iter().fold(128usize,|n,r|n.saturating_add(r.selector.cost()+64))}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Predicate{grouping_id:String,mode:FacetMode,rules:Vec<Rule>}
fn default_mode(mode:FacetMode)->bool{mode==FacetMode::Exclude}
fn inherited(rules:&[Rule],mode:FacetMode,s:&Selector)->bool{
    let mut p=s.parent();
    while let Some(a)=p{
        if let Some(r)=rules.iter().find(|r|r.selector==a){return r.include}
        p=a.parent();
    }
    default_mode(mode)
}
fn selected(rules:&[Rule],mode:FacetMode,s:&Selector)->bool{
    rules.iter().find(|r|r.selector==*s).map_or_else(||inherited(rules,mode,s),|r|r.include)
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum RuleState{Included,Excluded,Mixed}
fn rule_state(rules:&[Rule],mode:FacetMode,s:&Selector)->RuleState{
    let v=selected(rules,mode,s);
    if s.branch()&&rules.iter().any(|r|r.selector.under(s)&&r.include!=v){RuleState::Mixed}
    else if v{RuleState::Included}else{RuleState::Excluded}
}
impl Predicate{
    fn validate(&self,id:&CatalogueId)->Result<(),Code>{
        self.validate_group(&id.grouping_id,id.grouping)
    }
    fn validate_group(&self,grouping_id:&str,grouping:Grouping)->Result<(),Code>{
        if self.grouping_id!=grouping_id||!valid_key(&self.grouping_id)||self.rules.len()>RULE_LIMIT{return Err(INVALID_SCHEMA)}
        if self.mode==FacetMode::MatchNone{return if self.rules.is_empty(){Ok(())}else{Err(INVALID_SCHEMA)}}
        // Empty Include/Exclude is only a draft; neither implicitly becomes
        // MatchNone or Clear. Explicit owner actions have different meaning.
        if self.rules.is_empty(){return Err(INVALID_SCHEMA)}
        if !self.rules.windows(2).all(|w|w[0].selector.cmp(&w[1].selector)==Ordering::Less){return Err(INVALID_SCHEMA)}
        for r in &self.rules{
            r.selector.validate(grouping)?;
            if r.include==inherited(&self.rules,self.mode,&r.selector){return Err(INVALID_SCHEMA)}
        }
        if self.cost()>PROOF_BYTES{return Err(OUT_OF_RANGE)}
        Ok(())
    }
    fn cost(&self)->usize{escaped(&self.grouping_id)+rules_cost(&self.rules)+128}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Policy{clear:bool,match_none:bool,allow_include:bool,allow_exclude:bool,max_rules:u16,value_kinds:Vec<FilterValueKind>}
impl Policy{
    fn validate(&self)->Result<(),Code>{
        if self.max_rules==0||self.max_rules as usize>RULE_LIMIT||!(self.allow_include||self.allow_exclude||self.match_none)||
            self.value_kinds.is_empty()||self.value_kinds.len()>7||
            self.value_kinds.iter().enumerate().any(|(i,k)|self.value_kinds[..i].contains(k)){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn permits_mode(&self,mode:FacetMode)->bool{match mode{FacetMode::Include=>self.allow_include,FacetMode::Exclude=>self.allow_exclude,FacetMode::MatchNone=>self.match_none}}
    fn permits_selector(&self,s:&Selector)->bool{self.value_kinds.contains(&s.value_kind())}
    fn editable(&self,mode:FacetMode,rules:&[Rule])->bool{
        self.permits_mode(mode)&&rules.len()<=self.max_rules as usize&&rules.iter().all(|r|self.permits_selector(&r.selector))
    }
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Node{
    key:String,selector:Selector,caption:String,enabled:bool,
    // True means owner explicitly authorizes replacing rules throughout
    // this exact whole subtree, including otherwise unavailable descendants.
    // Merely showing or expanding a group is not toggle authority.
    whole_subtree:bool,row_count:Option<u64>,
}
impl Node{
    fn validate(&self,id:&CatalogueId,policy:&Policy,parent:Option<&Selector>)->Result<(),Code>{
        self.selector.validate(id.grouping)?;
        if !policy.permits_selector(&self.selector)||!valid_key(&self.key)||self.caption.contains('\0')||self.caption.encode_utf16().count()>512||
            self.selector.parent().as_ref()!=parent||self.whole_subtree&&(!self.selector.branch()||!self.enabled){
            return Err(INVALID_SCHEMA)
        }
        Ok(())
    }
    fn cost(&self)->usize{escaped(&self.key)+escaped(&self.caption)+self.selector.cost()+192}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Query{parent:Option<Selector>,search:String}
impl Query{
    fn valid(&self)->bool{
        !self.search.contains('\0')&&self.search.chars().count()<=256&&
        self.search.encode_utf16().count()<=512&&self.search.len()<=1024
    }
    fn cost(&self)->usize{escaped(&self.search)+self.parent.as_ref().map_or(0,Selector::cost)+128}
}
fn good_cursor(c:&str)->bool{!c.is_empty()&&c.len()<=512&&!c.contains('\0')}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct ReadToken{id:CatalogueId,nonce:u64,query:Query,cursor:Option<String>,limit:u16}
impl ReadToken{fn cost(&self)->usize{self.id.cost()+self.query.cost()+self.cursor.as_deref().map_or(0,escaped)+192}}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct Page{
    token:ReadToken,nodes:Vec<Node>,total:Option<u64>,next:Option<String>,
    // Completion of this exact parent+search chain only; NOT whole-domain
    // completeness, not a count of visible grid rows.
    complete:bool,
}
impl Page{
    // Token stored once per nonempty acknowledged publication; each observed
    // node occurrence consumes reserve, independent of the four-page cache.
    fn observation_cost(&self)->usize{
        if self.nodes.is_empty(){return 0}
        let t=&self.token;let units=|s:&str|s.encode_utf16().count();
        let token=2048usize.saturating_add(6usize.saturating_mul(
            units(&t.id.scope.instance.root)+units(&t.id.column)+units(&t.id.grouping_id)+units(&t.id.fingerprint)+
            units(&t.query.search)+t.cursor.as_deref().map_or(0,units)+t.query.parent.as_ref().map_or(0,Selector::observation_units)));
        self.nodes.iter().fold(token,|n,row|n.saturating_add(512usize.saturating_add(6usize.saturating_mul(
            units(&row.key)+units(&row.caption)+row.selector.observation_units()))))
    }
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct Publication{token:ReadToken,serial:u64}
#[derive(Clone,Debug,PartialEq,Eq)]
enum LastAck{Positive(Publication),Negative(ReadToken)}
#[derive(Clone,Debug)]
enum Pending{Issued(ReadToken),Begun(ReadToken),Resolved(Publication,Page),Adopted(Publication,Page),Rejected(ReadToken)}
impl Pending{
    fn token(&self)->&ReadToken{match self{Self::Issued(t)|Self::Begun(t)|Self::Rejected(t)=>t,Self::Resolved(p,_)|Self::Adopted(p,_)=>&p.token}}
}
#[derive(Clone,Debug)]
struct Chain{query:Query,started:bool,loaded:u64,total:Option<u64>,next:Option<String>,complete:bool,cursors:Vec<String>,keys:Vec<String>}
#[derive(Clone,Debug)]
struct Cached{publication:Publication,page:Page}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Marker{publication:Publication,key:String,selector:Selector}
#[derive(Clone,Debug,PartialEq,Eq)]
struct Gesture{marker:Marker,node:Node,desired:bool,revision:u64}
impl Gesture{fn cost(&self)->usize{self.marker.publication.token.cost()+escaped(&self.marker.key)+self.marker.selector.cost()+self.node.cost()+512}}
#[derive(Clone,Debug,PartialEq,Eq)]
enum Desired{Selection(Predicate),MatchNone,Clear}
#[derive(Clone,Debug,PartialEq,Eq)]
struct ApplyProof{id:CatalogueId,policy:Policy,prior:Option<Predicate>,desired:Desired,revision:u64,gestures:Vec<Gesture>}
struct Session{
    id:CatalogueId,policy:Policy,prior:Option<Predicate>,mode:FacetMode,rules:Vec<Rule>,editable:bool,
    nonce:u64,publication:u64,revision:u64,chain:Chain,pending:Option<Pending>,last_ack:Option<LastAck>,
    cache:VecDeque<Cached>,seen:Vec<Node>,seen_bytes:usize,observed_nodes:usize,observed_bytes:usize,gestures:Vec<Gesture>,gesture_bytes:usize,retired:bool,
}
impl Session{
    fn new(id:CatalogueId,policy:Policy,prior:Option<Predicate>)->Result<Self,Code>{
        id.validate()?;policy.validate()?;
        if let Some(p)=&prior{p.validate(&id)?}
        let (mode,rules)=match &prior{
            None=>(FacetMode::Exclude,Vec::new()),
            Some(p) if p.mode==FacetMode::MatchNone=>(FacetMode::Include,Vec::new()),
            Some(p)=>(p.mode,p.rules.clone()),
        };
        // An unsupported or now over-cap prior remains readable/clear-only;
        // never silently change its mode or drop unavailable typed rules.
        let editable=policy.editable(mode,&rules)&&prior.as_ref().is_none_or(|p|policy.permits_mode(p.mode));
        Ok(Self{id,policy,prior,mode,rules,editable,nonce:0,publication:0,revision:0,
            chain:Chain{query:Query{parent:None,search:String::new()},started:false,loaded:0,total:None,next:None,complete:false,cursors:vec![],keys:vec![]},
            pending:None,last_ack:None,cache:VecDeque::new(),seen:Vec::new(),seen_bytes:0,observed_nodes:0,observed_bytes:0,gestures:Vec::new(),gesture_bytes:0,retired:false})
    }
    fn idle(&self)->Result<(),Code>{if self.retired{Err(STALE)}else if self.pending.is_some(){Err(BUSY)}else{Ok(())}}
    fn open_query(&mut self,query:Query)->Result<(),Code>{
        self.idle()?;
        if !query.valid(){return Err(INVALID_SCHEMA)}
        if let Some(p)=&query.parent{
            p.validate(self.id.grouping)?;
            if !p.branch()||!self.seen.iter().any(|n|n.selector==*p){return Err(STALE)}
        }
        self.chain=Chain{query,started:false,loaded:0,total:None,next:None,complete:false,cursors:vec![],keys:vec![]};
        self.cache.clear();Ok(())
    }
    fn request(&mut self)->Result<ReadToken,Code>{
        self.idle()?;
        if self.chain.complete{return Err(STALE)}
        if self.chain.started&&self.chain.next.is_none(){return Err(STALE)}
        let nonce=self.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let token=ReadToken{id:self.id.clone(),nonce,query:self.chain.query.clone(),cursor:self.chain.next.clone(),limit:PAGE_LIMIT as u16};
        self.nonce=nonce;self.pending=Some(Pending::Issued(token.clone()));Ok(token)
    }
    fn begin(&mut self,t:&ReadToken)->Result<(),Code>{
        if self.retired||!matches!(&self.pending,Some(Pending::Issued(x))if x==t){return Err(STALE)}
        self.pending=Some(Pending::Begun(t.clone()));Ok(())
    }
    fn check_page(&self,page:&Page)->Result<(),Code>{
        let t=&page.token;
        if t.id!=self.id||t.query!=self.chain.query||t.cursor!=self.chain.next||t.limit as usize!=PAGE_LIMIT||
            page.nodes.len()>PAGE_LIMIT||page.complete!=page.next.is_none(){return Err(INVALID_SCHEMA)}
        if let Some(next)=&page.next{
            if !good_cursor(next)||page.nodes.is_empty()||Some(next)==t.cursor.as_ref()||
                self.chain.cursors.contains(next)||self.chain.cursors.len()>=CURSOR_LIMIT{return Err(INVALID_SCHEMA)}
        }
        let loaded=self.chain.loaded.checked_add(page.nodes.len()as u64).ok_or(OUT_OF_RANGE)?;
        if self.chain.started&&self.chain.total!=page.total{return Err(INVALID_SCHEMA)}
        if let Some(total)=page.total{
            if loaded>total||page.complete!=(loaded==total){return Err(INVALID_SCHEMA)}
        }
        let mut new=0;let mut bytes=self.seen_bytes;
        for (i,n) in page.nodes.iter().enumerate(){
            n.validate(&self.id,&self.policy,t.query.parent.as_ref())?;
            if self.chain.keys.contains(&n.key)||page.nodes[..i].iter().any(|old|old.key==n.key||old.selector==n.selector){return Err(INVALID_SCHEMA)}
            if let Some(old)=self.seen.iter().find(|old|old.key==n.key||old.selector==n.selector){
                // Stable key/selector bijection and owner metadata within the
                // exact fingerprint. Identical reobservation is allowed.
                if old!=n{return Err(INVALID_SCHEMA)}
            }else{new+=1;bytes=bytes.checked_add(n.cost()).ok_or(OUT_OF_RANGE)?;}
        }
        if self.seen.len()+new>SEEN_LIMIT||self.chain.keys.len()+page.nodes.len()>SEEN_LIMIT||bytes>SEEN_BYTES{return Err(OUT_OF_RANGE)}
        if self.observed_nodes.checked_add(page.nodes.len()).is_none_or(|n|n>OBSERVATION_LIMIT)||
            self.observed_bytes.checked_add(page.observation_cost()).is_none_or(|n|n>OBSERVATION_BYTES){return Err(OUT_OF_RANGE)}
        Ok(())
    }
    fn resolve(&mut self,page:Page)->Result<Publication,Code>{
        if self.retired||!matches!(&self.pending,Some(Pending::Begun(t))if t==&page.token){return Err(STALE)}
        self.check_page(&page)?;
        let serial=self.publication.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let p=Publication{token:page.token.clone(),serial};
        self.publication=serial;self.pending=Some(Pending::Resolved(p.clone(),page));Ok(p)
    }
    fn adopt(&mut self,p:&Publication)->Result<(),Code>{
        if self.retired{return Err(STALE)}
        let Some(Pending::Resolved(current,page))=self.pending.as_ref()else{return Err(STALE)};
        if current!=p{return Err(STALE)}
        self.pending=Some(Pending::Adopted(p.clone(),page.clone()));Ok(())
    }
    fn ack(&mut self,p:&Publication)->Result<(),Code>{
        // A lost positive reply can be read back without consuming or
        // altering a newer pending request. Only the most recent exact ACK.
        if self.last_ack.as_ref()==Some(&LastAck::Positive(p.clone())){return Ok(())}
        if self.retired{return Err(STALE)}
        let Some(Pending::Adopted(current,page))=self.pending.as_ref()else{return Err(STALE)};
        if current!=p{return Err(STALE)}
        let page=page.clone();
        // Infallible after resolve and exact adopt; no provider data exposed
        // to the local marker before this positive ACK.
        for n in &page.nodes{
            if !self.seen.iter().any(|x|x.key==n.key){self.seen_bytes+=n.cost();self.seen.push(n.clone())}
            self.chain.keys.push(n.key.clone());
        }
        self.observed_nodes+=page.nodes.len();self.observed_bytes+=page.observation_cost(); // prepared by exact Resolve
        self.chain.started=true;self.chain.loaded+=page.nodes.len()as u64;self.chain.total=page.total;
        self.chain.complete=page.complete;self.chain.next=page.next.clone();
        if let Some(c)=&page.next{self.chain.cursors.push(c.clone())}
        self.cache.push_back(Cached{publication:p.clone(),page});if self.cache.len()>PAGE_CACHE{self.cache.pop_front();}
        self.pending=None;self.last_ack=Some(LastAck::Positive(p.clone()));Ok(())
    }
    // The real delivery actor must positively prove known-undelivered.
    // Issued alone does not imply that a posted callback never reached owner.
    fn discard_known_undelivered(&mut self,t:&ReadToken)->Result<(),Code>{
        if !matches!(&self.pending,Some(Pending::Issued(x))if x==t){return Err(STALE)}
        self.pending=None;Ok(())
    }
    // Actual return/rejection/cancellation creates exact negative terminal
    // debt. Only its separate ACK permits another read or source action.
    fn reject_after_owner_return(&mut self,t:&ReadToken)->Result<(),Code>{
        if self.retired||!matches!(&self.pending,Some(Pending::Begun(x))if x==t){return Err(STALE)}
        self.pending=Some(Pending::Rejected(t.clone()));Ok(())
    }
    // Exact real owner return/cancel proof supplied by the held actor; an
    // already delivered but not yet Begun read is not known-undelivered.
    fn cancel_after_owner_return(&mut self,t:&ReadToken)->Result<(),Code>{
        if self.retired||!self.pending.as_ref().is_some_and(|p|p.token()==t&&!matches!(p,Pending::Rejected(_))){return Err(STALE)}
        self.pending=Some(Pending::Rejected(t.clone()));Ok(())
    }
    fn ack_negative(&mut self,t:&ReadToken)->Result<(),Code>{
        if self.last_ack.as_ref()==Some(&LastAck::Negative(t.clone())){return Ok(())}
        if !matches!(&self.pending,Some(Pending::Rejected(x))if x==t){return Err(STALE)}
        self.pending=None;self.last_ack=Some(LastAck::Negative(t.clone()));Ok(())
    }
    // Actual root actor supplies latest authoritative catalogue AND capability
    // identity. Retire local proof on any change, but keep provider debt.
    fn revalidate(&mut self,latest:&CatalogueId,policy:&Policy)->Result<(),Code>{
        if self.retired||latest!=&self.id||policy!=&self.policy||latest.validate().is_err()||policy.validate().is_err(){
            self.retire();return Err(STALE)
        }
        Ok(())
    }
    fn retire(&mut self){self.retired=true;self.cache.clear();}
    // Caller independently proves real provider returned/canceled. A retired
    // issued callback may already be delivered; do not auto-discard it.
    fn settle_retired_after_owner_return(&mut self,t:&ReadToken)->Result<(),Code>{
        if !self.retired||!self.pending.as_ref().is_some_and(|p|p.token()==t&&!matches!(p,Pending::Rejected(_))){return Err(STALE)}
        self.pending=Some(Pending::Rejected(t.clone()));Ok(())
    }
    fn marker(&self,p:&Publication,key:&str)->Result<Marker,Code>{
        if self.retired{return Err(STALE)}
        let c=self.cache.iter().find(|c|&c.publication==p).ok_or(STALE)?;
        let n=c.page.nodes.iter().find(|n|n.key==key).ok_or(STALE)?;
        Ok(Marker{publication:p.clone(),key:key.into(),selector:n.selector.clone()})
    }
    fn toggle(&mut self,m:&Marker,desired:bool)->Result<(),Code>{
        self.idle()?;
        if !self.editable{return Err(UNSUPPORTED)}
        let c=self.cache.iter().find(|c|c.publication==m.publication).ok_or(STALE)?;
        let n=c.page.nodes.iter().find(|n|n.key==m.key&&n.selector==m.selector).ok_or(STALE)?.clone();
        if self.gestures.len()>=GESTURE_LIMIT{return Err(OUT_OF_RANGE)}
        let revision=self.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let rules=changed_rules(&self.rules,self.mode,&n,desired,self.policy.max_rules as usize)?;
        if rules==self.rules{return Err(STALE)}
        let gesture=Gesture{marker:m.clone(),node:n,desired,revision};
        let bytes=self.gesture_bytes.checked_add(gesture.cost()).ok_or(OUT_OF_RANGE)?;
        let proof_bound=self.id.cost().saturating_add(self.prior.as_ref().map_or(0,Predicate::cost))
            .saturating_add(escaped(&self.id.grouping_id)+rules_cost(&rules)+128)
            .saturating_add(bytes).saturating_add(1024);
        if proof_bound>PROOF_BYTES{return Err(OUT_OF_RANGE)}
        self.rules=rules;self.revision=revision;self.gesture_bytes=bytes;self.gestures.push(gesture);Ok(())
    }
    fn state(&self,s:&Selector)->Result<RuleState,Code>{s.validate(self.id.grouping)?;Ok(rule_state(&self.rules,self.mode,s))}
    fn apply_selection(&self)->Result<ApplyProof,Code>{
        self.idle()?;
        if !self.editable||self.rules.is_empty(){return Err(UNSUPPORTED)} // explicit Clear/MatchNone instead
        let p=Predicate{grouping_id:self.id.grouping_id.clone(),mode:self.mode,rules:self.rules.clone()};
        p.validate(&self.id)?;
        if self.prior.as_ref()==Some(&p)||self.gestures.is_empty(){return Err(STALE)}
        let proof=ApplyProof{id:self.id.clone(),policy:self.policy.clone(),prior:self.prior.clone(),desired:Desired::Selection(p),revision:self.revision,gestures:self.gestures.clone()};
        proof.replay()?;Ok(proof)
    }
    fn explicit_reset(&self,desired:Desired)->Result<ApplyProof,Code>{
        self.idle()?;
        match desired{
            Desired::Clear if self.policy.clear&&self.prior.is_some()=>{},
            Desired::MatchNone if self.policy.match_none&&self.prior.as_ref().is_none_or(|p|
                p.mode!=FacetMode::MatchNone&&self.policy.editable(p.mode,&p.rules))=>{},
            _=>return Err(UNSUPPORTED),
        }
        let proof=ApplyProof{id:self.id.clone(),policy:self.policy.clone(),prior:self.prior.clone(),desired,revision:self.revision,gestures:vec![]};
        if proof.cost()>PROOF_BYTES{return Err(OUT_OF_RANGE)}Ok(proof)
    }
}
fn changed_rules(old:&[Rule],mode:FacetMode,n:&Node,desired:bool,max_rules:usize)->Result<Vec<Rule>,Code>{
    if !n.enabled||n.selector.branch()&&!n.whole_subtree{return Err(UNSUPPORTED)}
    let mut rules=old.to_vec();
    rules.retain(|r|r.selector!=n.selector&&!(n.selector.branch()&&r.selector.under(&n.selector)));
    if desired!=inherited(&rules,mode,&n.selector){rules.push(Rule{selector:n.selector.clone(),include:desired})}
    if rules.len()>max_rules{return Err(OUT_OF_RANGE)}
    rules.sort_by(|a,b|a.selector.cmp(&b.selector));
    if rules_cost(&rules)>PROOF_BYTES{return Err(OUT_OF_RANGE)}Ok(rules)
}
impl ApplyProof{
    // Conservative escaped wire-size envelope; includes duplicated marker
    // selector, node, each full token, prior/new predicate and policy overhead.
    fn cost(&self)->usize{
        let desired=match &self.desired{Desired::Selection(p)=>p.cost(),_=>64};
        self.gestures.iter().fold(self.id.cost().saturating_add(self.prior.as_ref().map_or(0,Predicate::cost)).saturating_add(desired).saturating_add(1024),
            |n,g|n.saturating_add(g.cost()))
    }
    // Pure deterministic rule replay. The future owner actor must separately
    // compare each marker against its exact issued, ACKed, Drawn witness
    // ledger; this method is NOT a provider/public mutation authorization.
    fn replay(&self)->Result<(),Code>{
        self.id.validate()?;self.policy.validate()?;
        if let Some(p)=&self.prior{p.validate(&self.id)?}
        let Desired::Selection(final_p)=&self.desired else{return Err(UNSUPPORTED)};
        final_p.validate(&self.id)?;
        let (mode,mut rules)=match &self.prior{
            None=>(FacetMode::Exclude,vec![]),
            Some(p)if p.mode==FacetMode::MatchNone=>(FacetMode::Include,vec![]),
            Some(p)=>(p.mode,p.rules.clone()),
        };
        if self.gestures.is_empty()||self.gestures.len()>GESTURE_LIMIT||self.revision!=self.gestures.len()as u64||final_p.mode!=mode||
            !self.policy.editable(mode,&rules)||!self.policy.editable(mode,&final_p.rules)||
            self.prior.as_ref().is_some_and(|p|!self.policy.permits_mode(p.mode)){return Err(INVALID_SCHEMA)}
        if self.cost()>PROOF_BYTES{return Err(OUT_OF_RANGE)}
        let mut gesture_bytes=0usize;
        for (i,g) in self.gestures.iter().enumerate(){
            let token=&g.marker.publication.token;
            if g.revision!=i as u64+1||token.id!=self.id||g.marker.key!=g.node.key||
                g.marker.selector!=g.node.selector||g.marker.publication.serial==0||token.nonce==0||
                token.limit as usize!=PAGE_LIMIT||!token.query.valid()||token.cursor.as_deref().is_some_and(|x|!good_cursor(x)){return Err(INVALID_SCHEMA)}
            g.node.validate(&self.id,&self.policy,token.query.parent.as_ref())?;
            let next=changed_rules(&rules,mode,&g.node,g.desired,self.policy.max_rules as usize)?;
            if next==rules{return Err(INVALID_SCHEMA)}
            gesture_bytes=gesture_bytes.checked_add(g.cost()).ok_or(OUT_OF_RANGE)?;
            let bound=self.id.cost().saturating_add(self.prior.as_ref().map_or(0,Predicate::cost))
                .saturating_add(escaped(&self.id.grouping_id)+rules_cost(&next)+128)
                .saturating_add(gesture_bytes).saturating_add(1024);
            if bound>PROOF_BYTES{return Err(OUT_OF_RANGE)}rules=next;
        }
        if rules!=final_p.rules{return Err(INVALID_SCHEMA)}Ok(())
    }
}
#[cfg(test)]
mod tests{
    use super::*;
    use super::super::filter::FacetSelectorKind;
    use crate::data_nav::owner::Version;
    use crate::owner_header::{BodyStamp,HeaderStamp,Instance};
    fn id(kind:Grouping)->CatalogueId{
        CatalogueId{scope:Scope{instance:Instance{root:"Grid".into(),path:vec![]},lease:5,owner_incarnation:7,attachment:2,document_generation:1},
            pair:PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:4},
                body:BodyStamp{version:Version{generation:1,revision:2},data_epoch:2,source_epoch:7}},
            column:"i:1".into(),grouping_id:"s:Z3JvdXA".into(),grouping:kind,choices_revision:4,catalog_revision:37,fingerprint:"a".repeat(64),session:1}
    }
    fn policy(clear:bool,match_none:bool)->Policy{Policy{clear,match_none,allow_include:true,allow_exclude:true,max_rules:RULE_LIMIT as u16,
        value_kinds:vec![FilterValueKind::Null,FilterValueKind::Text,FilterValueKind::Boolean,FilterValueKind::Signed,FilterValueKind::Unsigned,FilterValueKind::Decimal,FilterValueKind::Date]}}
    fn val(v:FilterScalar)->Selector{Selector::Value(FacetSelector{kind:FacetSelectorKind::Value,value:v})}
    fn int(v:u64)->Selector{val(FilterScalar::Unsigned{value:v})}
    fn node(key:String,selector:Selector,enabled:bool,whole_subtree:bool)->Node{
        Node{key,selector,caption:"Same caption".into(),enabled,whole_subtree,row_count:None}
    }
    fn load(s:&mut Session,nodes:Vec<Node>,total:Option<u64>,next:Option<String>)->Publication{
        let t=s.request().unwrap();s.begin(&t).unwrap();let complete=next.is_none();
        let p=s.resolve(Page{token:t,nodes,total,next,complete}).unwrap();s.adopt(&p).unwrap();s.ack(&p).unwrap();p
    }
    #[test]
    fn paged_observation_budget_exact_ack_and_reobserved_publications(){
        let mut s=Session::new(id(Grouping::FlatPaged),policy(true,true),None).unwrap();
        let nodes=(0..128).map(|i|node(format!("observation:{i}"),int(i),true,false)).collect::<Vec<_>>();
        for q in 0..32{
            s.open_query(Query{parent:None,search:format!("query {q}")}).unwrap();
            let t=s.request().unwrap();s.begin(&t).unwrap();
            let page=Page{token:t,nodes:nodes.clone(),total:Some(128),next:None,complete:true};
            let before=s.observed_nodes;let before_bytes=s.observed_bytes;let cost=page.observation_cost();
            let p=s.resolve(page).unwrap();assert_eq!(s.observed_nodes,before);assert_eq!(s.observed_bytes,before_bytes);
            s.adopt(&p).unwrap();s.ack(&p).unwrap();assert_eq!(s.observed_nodes,before+128);assert_eq!(s.observed_bytes,before_bytes+cost);
            s.ack(&p).unwrap();assert_eq!(s.observed_nodes,before+128);
        }
        assert_eq!(s.observed_nodes,4096);assert_eq!(s.seen.len(),128);
        s.open_query(Query{parent:None,search:"additional observation".into()}).unwrap();let t=s.request().unwrap();s.begin(&t).unwrap();
        assert_eq!(s.resolve(Page{token:t.clone(),nodes:vec![nodes[0].clone()],total:Some(1),next:None,complete:true}),Err(OUT_OF_RANGE));
        assert!(matches!(&s.pending,Some(Pending::Begun(x))if x==&t));
        s.reject_after_owner_return(&t).unwrap();s.ack_negative(&t).unwrap();assert_eq!(s.observed_nodes,4096);
        // Separate byte bound prevents repeated escaped text observations
        // despite unique metadata/cursor budgets and node count still under cap.
        let mut s=Session::new(id(Grouping::FlatPaged),policy(true,true),None).unwrap();
        let large=(0..128).map(|i|node(format!("large:{i}"),val(FilterScalar::Text{value:format!("{}{i}","x".repeat(4000))}),true,false)).collect::<Vec<_>>();
        s.open_query(Query{parent:None,search:"first".into()}).unwrap();load(&mut s,large.clone(),Some(128),None);
        let bytes=s.observed_bytes;assert!(bytes>OBSERVATION_BYTES/2&&bytes<OBSERVATION_BYTES);
        s.open_query(Query{parent:None,search:"repeat".into()}).unwrap();let t=s.request().unwrap();s.begin(&t).unwrap();
        assert_eq!(s.resolve(Page{token:t.clone(),nodes:large,total:Some(128),next:None,complete:true}),Err(OUT_OF_RANGE));
        assert_eq!(s.observed_nodes,128);assert_eq!(s.observed_bytes,bytes);
        s.cancel_after_owner_return(&t).unwrap();s.ack_negative(&t).unwrap();
    }
    #[test]
    fn paged_true_complement_evicted_markers_and_unseen_values(){
        let mut s=Session::new(id(Grouping::FlatPaged),policy(true,true),None).unwrap();
        let mut first=None;let mut last=None;
        for page in 0..6u64{
            let p=load(&mut s,(page*128..(page+1)*128).map(|n|node(format!("u:{n}"),int(n),true,false)).collect(),Some(1024),Some(format!("cursor-{}",page+1)));
            if page==0{let m=s.marker(&p,"u:7").unwrap();s.toggle(&m,false).unwrap();first=Some(m)}
            if page==5{let m=s.marker(&p,"u:641").unwrap();s.toggle(&m,false).unwrap();last=Some(m)}
        }
        assert_eq!(s.cache.len(),PAGE_CACHE);assert!(s.seen.len()==768&&!s.chain.complete);
        // Eviction cannot hide an illegal repeated value in the same cursor chain.
        let t=s.request().unwrap();s.begin(&t).unwrap();
        let repeated=Page{token:t.clone(),nodes:vec![node("u:7".into(),int(7),true,false)],total:Some(1024),next:Some("cursor-repeat".into()),complete:false};
        assert_eq!(s.resolve(repeated),Err(INVALID_SCHEMA));s.reject_after_owner_return(&t).unwrap();assert_eq!(s.request(),Err(BUSY));s.ack_negative(&t).unwrap();
        assert_eq!(s.toggle(first.as_ref().unwrap(),true),Err(STALE));assert_eq!(s.state(&int(7)).unwrap(),RuleState::Excluded);
        assert_eq!(s.state(&int(641)).unwrap(),RuleState::Excluded);assert_eq!(s.state(&int(900)).unwrap(),RuleState::Included);
        let proof=s.apply_selection().unwrap();assert_eq!(proof.gestures.len(),2);proof.replay().unwrap();
        assert_eq!(proof.gestures[1].marker,last.unwrap());
        let Desired::Selection(p)=&proof.desired else{panic!("typed selection")};
        assert_eq!(p.mode,FacetMode::Exclude);assert_eq!(p.rules.len(),2);
        let mut tampered=proof.clone();tampered.gestures[0].revision=9;assert_eq!(tampered.replay(),Err(INVALID_SCHEMA));
    }
    #[test]
    fn grouped_civil_dates_rule_override_and_exact_whole_subtree(){
        let id=id(Grouping::CivilDateYmd);
        assert!(Selector::Day(2024,2,29).validate(id.grouping).is_ok());assert!(Selector::Day(2026,2,29).validate(id.grouping).is_err());
        assert!(val(FilterScalar::Date{value:"2026-01-01".into()}).validate(id.grouping).is_err());
        let prior=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Exclude,rules:vec![
            Rule{selector:Selector::Year(2026),include:false},Rule{selector:Selector::Month(2026,1),include:true},
            Rule{selector:Selector::Day(2026,1,2),include:false}]};
        prior.validate(&id).unwrap();
        let mut s=Session::new(id,policy(true,true),Some(prior)).unwrap();
        assert_eq!(s.state(&Selector::Year(2026)).unwrap(),RuleState::Mixed);
        assert_eq!(s.state(&Selector::Day(2026,1,3)).unwrap(),RuleState::Included);
        assert_eq!(s.state(&Selector::Day(2026,2,3)).unwrap(),RuleState::Excluded);
        let p=load(&mut s,vec![node("year:2026".into(),Selector::Year(2026),true,true),node("year:2025".into(),Selector::Year(2025),true,false),
            node("null".into(),val(FilterScalar::Null),true,false)],Some(3),None);
        assert_eq!(s.toggle(&s.marker(&p,"year:2025").unwrap(),false),Err(UNSUPPORTED));
        s.open_query(Query{parent:Some(Selector::Year(2026)),search:String::new()}).unwrap();
        let q=load(&mut s,vec![node("month:2026-01".into(),Selector::Month(2026,1),true,false),node("month:2026-02".into(),Selector::Month(2026,2),true,true)],Some(2),None);
        assert_eq!(s.toggle(&s.marker(&q,"month:2026-01").unwrap(),false),Err(UNSUPPORTED));
        s.open_query(Query{parent:Some(Selector::Month(2026,1)),search:String::new()}).unwrap();
        let d=load(&mut s,vec![node("day:2026-01-02".into(),Selector::Day(2026,1,2),false,false),
            node("day:2026-01-03".into(),Selector::Day(2026,1,3),true,false)],Some(2),None);
        assert_eq!(s.toggle(&s.marker(&d,"day:2026-01-02").unwrap(),true),Err(UNSUPPORTED));
        s.toggle(&s.marker(&d,"day:2026-01-03").unwrap(),false).unwrap();
        // Whole-subtree authority explicitly covers unseen/disabled descendants.
        s.open_query(Query{parent:None,search:"2026".into()}).unwrap();
        let p=load(&mut s,vec![node("year:2026".into(),Selector::Year(2026),true,true)],Some(1),None);
        s.toggle(&s.marker(&p,"year:2026").unwrap(),false).unwrap();
        assert_eq!(s.rules,vec![Rule{selector:Selector::Year(2026),include:false}]);
        let proof=s.apply_selection().unwrap();proof.replay().unwrap();
        assert_eq!(s.state(&Selector::Day(2026,12,31)).unwrap(),RuleState::Excluded);
        assert_eq!(s.state(&val(FilterScalar::Null)).unwrap(),RuleState::Included);
    }
    #[test]
    fn exact_query_page_lifetime_identity_and_do_not_fake_scope(){
        let mut s=Session::new(id(Grouping::FlatPaged),policy(false,true),None).unwrap();
        assert!(s.open_query(Query{parent:None,search:"\u{1F600}".repeat(257)}).is_err());
        s.open_query(Query{parent:None,search:"\u{1F600}".repeat(256)}).unwrap();
        let t=s.request().unwrap();assert_eq!(s.request(),Err(BUSY));s.begin(&t).unwrap();assert_eq!(s.begin(&t),Err(STALE));
        assert_eq!(s.apply_selection(),Err(BUSY));
        let page=Page{token:t.clone(),nodes:vec![node("a".into(),int(1),true,false)],total:None,next:Some("next".into()),complete:false};
        let p=s.resolve(page).unwrap();assert_eq!(s.marker(&p,"a"),Err(STALE));assert_eq!(s.ack(&p),Err(STALE));
        s.adopt(&p).unwrap();assert_eq!(s.marker(&p,"a"),Err(STALE));s.ack(&p).unwrap();
        assert_eq!(s.ack(&p),Ok(()));
        let t2=s.request().unwrap();assert_eq!(s.ack(&p),Ok(()));s.begin(&t2).unwrap();
        let wrong=Page{token:t2.clone(),nodes:vec![node("a".into(),int(2),true,false)],total:None,next:None,complete:true};
        assert_eq!(s.resolve(wrong),Err(INVALID_SCHEMA));
        let repeated=Page{token:t2.clone(),nodes:vec![node("b".into(),int(2),true,false)],total:None,next:Some("next".into()),complete:false};
        assert_eq!(s.resolve(repeated),Err(INVALID_SCHEMA));
        let current=s.id.clone();let cp=s.policy.clone();assert_eq!(s.revalidate(&current,&cp),Ok(()));
        let mut fresh=current;fresh.pair.header.choices+=1;fresh.choices_revision+=1;
        assert_eq!(s.revalidate(&fresh,&cp),Err(STALE));assert!(s.pending.is_some());assert_eq!(s.settle_retired_after_owner_return(&t),Err(STALE));
        let late=Page{token:t2.clone(),nodes:vec![],total:None,next:None,complete:true};
        assert_eq!(s.resolve(late),Err(STALE));s.settle_retired_after_owner_return(&t2).unwrap();assert!(s.pending.is_some());
        assert_eq!(s.ack_negative(&t),Err(STALE));s.ack_negative(&t2).unwrap();assert!(s.pending.is_none());
        assert_eq!(s.request(),Err(STALE));
    }
    #[test]
    fn hidden_prior_rules_search_reobservation_and_explicit_reset_never_alias(){
        let id=id(Grouping::FlatPaged);let null=val(FilterScalar::Null);let blank=val(FilterScalar::Text{value:String::new()});
        let prior=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Exclude,rules:vec![Rule{selector:null.clone(),include:false}]};
        let mut s=Session::new(id,policy(true,true),Some(prior.clone())).unwrap();
        let t=s.request().unwrap();s.discard_known_undelivered(&t).unwrap();assert_eq!(s.begin(&t),Err(STALE));
        s.open_query(Query{parent:None,search:"blank".into()}).unwrap();
        let p=load(&mut s,vec![node("blank".into(),blank.clone(),true,false)],Some(1),None);
        s.toggle(&s.marker(&p,"blank").unwrap(),false).unwrap();assert_eq!(s.state(&null).unwrap(),RuleState::Excluded);
        s.open_query(Query{parent:None,search:"other".into()}).unwrap();
        let q=load(&mut s,vec![node("blank".into(),blank.clone(),true,false)],Some(1),None);
        s.toggle(&s.marker(&q,"blank").unwrap(),true).unwrap();assert_eq!(s.apply_selection(),Err(STALE)); // returned exactly to prior
        assert_eq!(s.explicit_reset(Desired::Clear).unwrap().desired,Desired::Clear);
        assert_eq!(s.explicit_reset(Desired::MatchNone).unwrap().desired,Desired::MatchNone);
        let mut fresh=Session::new(s.id.clone(),policy(true,true),None).unwrap();
        assert_eq!(fresh.explicit_reset(Desired::Clear),Err(UNSUPPORTED));
        assert_eq!(fresh.apply_selection(),Err(UNSUPPORTED));assert_eq!(fresh.explicit_reset(Desired::MatchNone).unwrap().prior,None);
        let p=load(&mut fresh,vec![node("blank".into(),blank.clone(),true,false),node("null".into(),null.clone(),true,false)],None,None);
        fresh.toggle(&fresh.marker(&p,"blank").unwrap(),false).unwrap();assert_eq!(fresh.state(&null).unwrap(),RuleState::Included);
    }

    #[test]
    fn include_from_match_none_and_bounded_page_no_fake_all(){
        let id=id(Grouping::FlatPaged);
        let prior=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]};
        let mut s=Session::new(id,policy(true,true),Some(prior)).unwrap();
        assert_eq!(s.state(&int(900)).unwrap(),RuleState::Excluded);
        assert_eq!(s.apply_selection(),Err(UNSUPPORTED));
        let t=s.request().unwrap();s.begin(&t).unwrap();
        let large=Page{token:t.clone(),nodes:(0..=PAGE_LIMIT as u64).map(|n|node(format!("u:{n}"),int(n),true,false)).collect(),
            total:None,next:None,complete:true};
        assert_eq!(s.resolve(large),Err(INVALID_SCHEMA));s.reject_after_owner_return(&t).unwrap();s.ack_negative(&t).unwrap();
        let p=load(&mut s,vec![node("u:1".into(),int(1),true,false)],Some(1024),Some("cursor-next".into()));
        s.toggle(&s.marker(&p,"u:1").unwrap(),true).unwrap();
        let proof=s.apply_selection().unwrap();proof.replay().unwrap();
        let Desired::Selection(p)=proof.desired else{panic!("include")};
        assert_eq!(p.mode,FacetMode::Include);assert_eq!(p.rules,vec![Rule{selector:int(1),include:true}]);
        assert_eq!(s.state(&int(900)).unwrap(),RuleState::Excluded);
        assert_eq!(s.explicit_reset(Desired::MatchNone),Err(UNSUPPORTED)); // prior is already MatchNone
        assert_eq!(s.explicit_reset(Desired::Clear).unwrap().desired,Desired::Clear);
    }

    #[test]
    fn exact_owner_modes_typed_rule_cap_revision_and_negative_ack(){
        let id=id(Grouping::FlatPaged);let mut p=policy(true,true);
        p.allow_exclude=false;p.max_rules=1;p.value_kinds=vec![FilterValueKind::Unsigned];
        let mut s=Session::new(id.clone(),p.clone(),None).unwrap();
        let pg=load(&mut s,vec![node("u:1".into(),int(1),true,false)],Some(1),None);
        assert_eq!(s.toggle(&s.marker(&pg,"u:1").unwrap(),false),Err(UNSUPPORTED)); // no implicit mode conversion
        assert_eq!(s.explicit_reset(Desired::MatchNone).unwrap().desired,Desired::MatchNone);
        let old_exclude=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Exclude,rules:vec![Rule{selector:int(1),include:false}]};
        let mut held=Session::new(id.clone(),p.clone(),Some(old_exclude.clone())).unwrap();
        assert_eq!(held.state(&int(1)).unwrap(),RuleState::Excluded);
        let q=load(&mut held,vec![node("u:1".into(),int(1),true,false)],Some(1),None);
        assert_eq!(held.toggle(&held.marker(&q,"u:1").unwrap(),true),Err(UNSUPPORTED));
        assert_eq!(held.explicit_reset(Desired::Clear).unwrap().prior,Some(old_exclude));
        assert_eq!(held.explicit_reset(Desired::MatchNone),Err(UNSUPPORTED)); // old mode disallowed
        let over=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Include,rules:vec![
            Rule{selector:int(1),include:true},Rule{selector:int(2),include:true}]};
        let over=Session::new(id.clone(),p.clone(),Some(over)).unwrap();
        assert_eq!(over.explicit_reset(Desired::MatchNone),Err(UNSUPPORTED)); // old owner rule cap exceeded
        assert!(over.explicit_reset(Desired::Clear).is_ok());
        let kind=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Include,rules:vec![
            Rule{selector:val(FilterScalar::Null),include:true}]};
        let kind=Session::new(id.clone(),p.clone(),Some(kind)).unwrap();
        assert_eq!(kind.explicit_reset(Desired::MatchNone),Err(UNSUPPORTED)); // old typed kind disallowed
        assert!(kind.explicit_reset(Desired::Clear).is_ok());
        let eligible=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::Include,rules:vec![Rule{selector:int(1),include:true}]};
        let eligible=Session::new(id.clone(),p.clone(),Some(eligible)).unwrap();
        assert_eq!(eligible.explicit_reset(Desired::MatchNone).unwrap().desired,Desired::MatchNone);
        let mut mismatched=id.clone();mismatched.grouping_id="s:b3RoZXI".into();
        let foreign=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]};
        assert!(matches!(Session::new(mismatched,p.clone(),Some(foreign)),Err(INVALID_SCHEMA))); // separate owner opaque reset path
        let prior=Predicate{grouping_id:id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]};
        let mut s=Session::new(id.clone(),p.clone(),Some(prior)).unwrap();
        let t=s.request().unwrap();s.begin(&t).unwrap();
        let wrong=Page{token:t.clone(),nodes:vec![node("null".into(),val(FilterScalar::Null),true,false)],total:Some(1),next:None,complete:true};
        assert_eq!(s.resolve(wrong),Err(INVALID_SCHEMA));s.reject_after_owner_return(&t).unwrap();
        assert_eq!(s.request(),Err(BUSY));assert_eq!(s.explicit_reset(Desired::Clear),Err(BUSY));
        s.ack_negative(&t).unwrap();assert_eq!(s.ack_negative(&t),Ok(()));
        let pg=load(&mut s,vec![node("u:1".into(),int(1),true,false),node("u:2".into(),int(2),true,false)],Some(2),None);
        s.toggle(&s.marker(&pg,"u:1").unwrap(),true).unwrap();
        assert_eq!(s.toggle(&s.marker(&pg,"u:2").unwrap(),true),Err(OUT_OF_RANGE));
        let proof=s.apply_selection().unwrap();proof.replay().unwrap();assert_eq!(proof.gestures.len(),1);
        let mut invalid=proof.clone();invalid.policy.allow_include=false;assert_eq!(invalid.replay(),Err(INVALID_SCHEMA));
        // Independent owner catalogue revision invalidates even identical pair,
        // choices epoch, opaque fingerprint, and scope.
        s.open_query(Query{parent:None,search:String::new()}).unwrap();let issued=s.request().unwrap();
        let mut latest=id.clone();latest.catalog_revision+=1;
        assert_eq!(s.revalidate(&latest,&p),Err(STALE));assert!(s.pending.is_some());
        assert_eq!(s.request(),Err(STALE));s.settle_retired_after_owner_return(&issued).unwrap();assert!(s.pending.is_some());
        s.ack_negative(&issued).unwrap();assert!(s.pending.is_none());
        // Another retired issued reservation may be positively proven never
        // delivered by the actor. It is this proof, not retire(), that discards it.
        let mut never=Session::new(id,p,None).unwrap();let t=never.request().unwrap();never.retire();assert!(never.pending.is_some());
        never.discard_known_undelivered(&t).unwrap();assert!(never.pending.is_none());assert_eq!(never.request(),Err(STALE));
    }

    #[test]
    fn aggregate_escaped_proof_budget_is_atomic_and_ack_tombstone_exact(){
        let mut s=Session::new(id(Grouping::FlatPaged),policy(true,true),None).unwrap();
        let big=val(FilterScalar::Text{value:"\u{0001}".repeat(4096)});
        let p=load(&mut s,vec![node("large".into(),big.clone(),true,false)],Some(1),None);
        let m=s.marker(&p,"large").unwrap();
        let mut next=false;let mut bounded=false;
        for _ in 0..GESTURE_LIMIT{
            let prior=(s.rules.clone(),s.revision,s.gesture_bytes,s.gestures.len());
            match s.toggle(&m,next){
                Ok(())=>next=!next,
                Err(OUT_OF_RANGE)=>{assert_eq!(prior,(s.rules.clone(),s.revision,s.gesture_bytes,s.gestures.len()));bounded=true;break}
                x=>panic!("unexpected toggle {x:?}"),
            }
        }
        assert!(bounded&&s.gestures.len()<GESTURE_LIMIT&&s.gesture_bytes<PROOF_BYTES);
        // An exact latest negative ACK is idempotent, but never completes a
        // newer pending read. Older positive ACK no longer the last tombstone.
        s.open_query(Query{parent:None,search:"new".into()}).unwrap();
        let t=s.request().unwrap();s.begin(&t).unwrap();s.reject_after_owner_return(&t).unwrap();s.ack_negative(&t).unwrap();
        let newer=s.request().unwrap();assert_eq!(s.ack_negative(&t),Ok(()));assert_eq!(s.ack(&p),Err(STALE));
        s.begin(&newer).unwrap();s.reject_after_owner_return(&newer).unwrap();assert_eq!(s.ack_negative(&t),Ok(()));
        assert_eq!(s.request(),Err(BUSY));s.ack_negative(&newer).unwrap();assert_eq!(s.ack_negative(&t),Err(STALE));
    }
}

#[path = "owner_header_facet_paged_wire.rs"]
pub(crate) mod wire;
