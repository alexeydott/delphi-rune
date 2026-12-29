// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! C2 v1 named-record lifecycle transport, sharing the tested logical
//! family identity types with the disjoint root tagged dispatcher.
//! Actual renderer admission is a host proof; no child writer.
//! Structural validity never proves actual owner/current pair/native authority.
use super::{BranchScope,Parent,Token,Publication,Terminal,TerminalKind,PairStamp,Scope,
    Catalogue,Relation,MAX_DEPTH,MAX_MOUNTS,pair_source,successor};
use crate::owner_header as h;
use crate::owner_header::{Header,detail::{decode_relations,valid_relations,passive_header}};
use crate::owner_cell_wire::{Object,Snapshot};
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE};
use serde::{Serialize,Deserialize,Deserializer};
use std::collections::HashSet;

const VERSION:u16=1;
fn root_pair(root:&Scope,pair:PairStamp)->bool{root.valid()&&pair_source(pair,root.owner_incarnation)}
fn scoped(s:&BranchScope)->bool{
    s.valid()&&s.registry>s.root.lease&&s.lease>s.registry&&s.source_incarnation>s.root.owner_incarnation
}
fn token_valid(t:&Token)->bool{
    if !t.root.valid()||t.registry<=t.root.lease||t.nonce<=t.registry||t.relation_revision==0||
        !(1..=MAX_DEPTH).contains(&t.path.len())||
        t.path.iter().any(|p|!h::valid_key(&p.master_occurrence)||!h::valid_key(&p.relation))||
        t.path.len()!=t.parent.path().len()+1||!t.path.starts_with(t.parent.path()){return false}
    match &t.parent{
        Parent::Root(r)=>*r==t.root&&root_pair(r,t.parent_pair),
        Parent::Branch(s)=>scoped(s)&&s.root==t.root&&s.registry==t.registry&&s.lease<t.nonce&&
            pair_source(t.parent_pair,s.source_incarnation),
    }
}
fn publication_valid(p:&Publication)->bool{
    if !token_valid(&p.token)||!scoped(&p.scope)||p.serial!=p.scope.lease||p.serial<=p.token.nonce||
        p.scope.root!=p.token.root||p.scope.registry!=p.token.registry||p.scope.path!=p.token.path||
        !pair_source(p.pair,p.scope.source_incarnation){return false}
    match &p.token.parent{Parent::Root(_)=>true,Parent::Branch(s)=>p.scope.source_incarnation>s.source_incarnation}
}
// v1 is passive lifecycle. A future *separately qualified* child mutation
// receipt may advance the adopted child pair; do not accept that today.
fn terminal_valid(t:&Terminal)->bool{
    if !token_valid(&t.token){return false}
    let exact=|p:&Publication|publication_valid(p)&&p.token==t.token;
    match t.kind{
        TerminalKind::Cancelled|TerminalKind::Rejected=>t.serial==t.token.nonce&&t.publication.is_none()&&t.actual.is_none(),
        TerminalKind::Discarded=>t.serial==t.token.nonce&&t.publication.as_ref().is_some_and(exact)&&t.actual.is_none(),
        TerminalKind::Mounted=>t.serial==t.token.nonce&&t.publication.as_ref().is_some_and(|p|exact(p)&&t.actual==Some(p.pair)),
        TerminalKind::Collapsed=>t.publication.as_ref().is_some_and(|p|exact(p)&&t.serial>p.serial&&t.actual==Some(p.pair)),
    }
}
fn terminal_floor(t:&Terminal)->u64{t.publication.as_ref().map_or(t.serial,|p|t.serial.max(p.serial))}
fn error(e:serde_json::Error)->Code{
    let s=e.to_string();
    if s.contains("sequence limit")||s.contains(crate::data_nav::owner::OWNER_SEQUENCE_LIMIT)||
        s.contains(crate::owner_cell_presentation::SEQUENCE_LIMIT){OUT_OF_RANGE}else{INVALID_SCHEMA}
}
fn decode<T:serde::de::DeserializeOwned>(b:&[u8])->Result<T,Code>{
    if b.is_empty()||b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    let Object(v)=serde_json::from_slice::<Object<T>>(b).map_err(error)?;Ok(v)
}
// Shape and membership preflight only. Actual child install still must use
// the canonical Pair/raw/UiNode preparation, existing presentation validator,
// real source allocation and exact full read reservation together.
pub(super) fn detached(token:&Token,header:&Header,snapshot:&Snapshot,relations:&[Relation])->Result<(),Code>{
    if !token_valid(token)||!passive_header(header)||header.has_paged_values()||snapshot.active.is_some()||
        snapshot.columns.iter().any(|c|c.editable)||token.path.len()==MAX_DEPTH&&!relations.is_empty(){return Err(INVALID_SCHEMA)}
    header.validate()?;
    if snapshot.columns.len()!=header.visible_order.len()||
        (snapshot.columns.is_empty()&&!snapshot.rows.is_empty())||
        (!snapshot.columns.is_empty()&&header.source_total!=snapshot.rows.len() as u64){return Err(INVALID_SCHEMA)}
    for (c,key) in snapshot.columns.iter().zip(&header.visible_order){
        let projected=header.column(key).ok_or(INVALID_SCHEMA)?;
        if c.key!=*key||c.label!=projected.caption||c.width.to_bits()!=projected.width_dip.to_bits(){return Err(INVALID_SCHEMA)}
    }
    if snapshot.rows.iter().any(|r|r.cells.len()!=snapshot.columns.len()||r.cells.iter().any(|c|c.len()>4096)){return Err(INVALID_SCHEMA)}
    match (header.sort.first().filter(|t|header.visible_order.contains(&t.key)),&snapshot.sort){
        (Some(a),Some(b)) if a.key==b.key&&a.descending==b.descending=>{},
        (None,None)=>{},_=>return Err(INVALID_SCHEMA),
    }
    let rows:Vec<_>=snapshot.rows.iter().map(|r|r.key.clone()).collect();
    Catalogue::new(&rows,relations.to_vec())?;
    Ok(())
}
// Exact typed variants are built only after streaming named-field decode;
// no unbounded internally tagged enum or generic JSON Value in request path.
#[derive(Debug)]
pub(crate) enum Request{
    Enable{version:u16,scope:Scope,expected:PairStamp,relations:Vec<Relation>},
    Rebind{version:u16,scope:Scope,registry:u64,expected:PairStamp,actual:PairStamp,relations:Vec<Relation>},
    State{version:u16,scope:Scope},
    Child{version:u16,token:Token},
    BeginRead{version:u16,token:Token},
    Returned{version:u16,token:Token},
    Resolve{version:u16,token:Token,header:Header,snapshot:Snapshot,relations:Vec<Relation>},
    Reject{version:u16,token:Token},
    Cancel{version:u16,token:Token},
    Adopt{version:u16,publication:Publication},
    Discard{version:u16,publication:Publication},
    Collapse{version:u16,branch:BranchScope,expected:PairStamp,publication:Publication},
    Disable{version:u16,scope:Scope,registry:u64},
    Ack{version:u16,terminal:Terminal},
}
fn read_relations<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<Relation>>,D::Error>{decode_relations(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct RequestFields{
    version:u16,kind:String,
    #[serde(default,deserialize_with="super::present_named")]scope:Option<Scope>,
    #[serde(default,deserialize_with="super::present_named")]expected:Option<PairStamp>,
    #[serde(default,deserialize_with="super::present_named")]actual:Option<PairStamp>,
    #[serde(default,deserialize_with="super::present_u64")]registry:Option<u64>,
    #[serde(default,deserialize_with="read_relations")]relations:Option<Vec<Relation>>,
    #[serde(default,deserialize_with="super::present_named")]token:Option<Token>,
    #[serde(default,deserialize_with="super::present_named")]header:Option<Header>,
    #[serde(default,deserialize_with="super::present_named")]snapshot:Option<Snapshot>,
    #[serde(default,deserialize_with="super::present_named")]publication:Option<Publication>,
    #[serde(default,deserialize_with="super::present_named")]branch:Option<BranchScope>,
    #[serde(default,deserialize_with="super::present_named")]terminal:Option<Terminal>,
}
pub(crate) fn parse_fields(w:RequestFields)->Result<Request,Code>{
    use Request::*;
    let RequestFields{version,kind,scope,expected,actual,registry,relations,token,header,snapshot,publication,branch,terminal}=w;
    let request=match(kind.as_str(),scope,expected,actual,registry,relations,token,header,snapshot,publication,branch,terminal){
        ("enable",Some(scope),Some(expected),None,None,Some(relations),None,None,None,None,None,None)=>
            Enable{version,scope,expected,relations},
        ("rebind",Some(scope),Some(expected),Some(actual),Some(registry),Some(relations),None,None,None,None,None,None)=>
            Rebind{version,scope,registry,expected,actual,relations},
        ("state",Some(scope),None,None,None,None,None,None,None,None,None,None)=>State{version,scope},
        ("child",None,None,None,None,None,Some(token),None,None,None,None,None)=>Child{version,token},
        ("begin_read",None,None,None,None,None,Some(token),None,None,None,None,None)=>BeginRead{version,token},
        ("returned",None,None,None,None,None,Some(token),None,None,None,None,None)=>Returned{version,token},
        ("resolve",None,None,None,None,Some(relations),Some(token),Some(header),Some(snapshot),None,None,None)=>
            Resolve{version,token,header,snapshot,relations},
        ("reject",None,None,None,None,None,Some(token),None,None,None,None,None)=>Reject{version,token},
        ("cancel",None,None,None,None,None,Some(token),None,None,None,None,None)=>Cancel{version,token},
        ("adopt",None,None,None,None,None,None,None,None,Some(publication),None,None)=>Adopt{version,publication},
        ("discard",None,None,None,None,None,None,None,None,Some(publication),None,None)=>Discard{version,publication},
        ("collapse",None,Some(expected),None,None,None,None,None,None,Some(publication),Some(branch),None)=>
            Collapse{version,branch,expected,publication},
        ("disable",Some(scope),None,None,Some(registry),None,None,None,None,None,None,None)=>Disable{version,scope,registry},
        ("ack",None,None,None,None,None,None,None,None,None,None,Some(terminal))=>Ack{version,terminal},
        _=>return Err(INVALID_SCHEMA),
    };
    request.validate()?;Ok(request)
}
impl Request{
    pub(crate) fn root_scope(&self)->&Scope{
        use Request::*;
        match self{
            Enable{scope,..}|Rebind{scope,..}|State{scope,..}|Disable{scope,..}=>scope,
            Child{token,..}|BeginRead{token,..}|Returned{token,..}|Resolve{token,..}|Reject{token,..}|Cancel{token,..}=>&token.root,
            Adopt{publication,..}|Discard{publication,..}|Collapse{publication,..}=>&publication.token.root,
            Ack{terminal,..}=>&terminal.token.root,
        }
    }
    pub(crate) fn read_only(&self)->bool{matches!(self,Self::State{..}|Self::Child{..})}
    pub(crate) fn validate(&self)->Result<(),Code>{
        use Request::*;
        match self{
            Enable{version,scope,expected,relations} if *version==VERSION&&root_pair(scope,*expected)&&valid_relations(relations)=>Ok(()),
            Rebind{version,scope,registry,expected,actual,relations} if *version==VERSION&&*registry>scope.lease&&root_pair(scope,*expected)&&successor(*expected,*actual)&&valid_relations(relations)=>Ok(()),
            State{version,scope} if *version==VERSION&&scope.valid()=>Ok(()),
            Child{version,token}|BeginRead{version,token}|Returned{version,token}|Reject{version,token}|Cancel{version,token}
                if *version==VERSION&&token_valid(token)=>Ok(()),
            Resolve{version,token,header,snapshot,relations} if *version==VERSION=>detached(token,header,snapshot,relations),
            Adopt{version,publication}|Discard{version,publication} if *version==VERSION&&publication_valid(publication)=>Ok(()),
            Collapse{version,branch,expected,publication}
                if *version==VERSION&&publication_valid(publication)&&*branch==publication.scope&&*expected==publication.pair=>Ok(()),
            Disable{version,scope,registry} if *version==VERSION&&scope.valid()&&*registry>scope.lease=>Ok(()),
            Ack{version,terminal} if *version==VERSION&&terminal_valid(terminal)=>Ok(()),
            _=>Err(INVALID_SCHEMA),
        }
    }
}
#[cfg(test)]
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope{op:String,#[serde(deserialize_with="h::named")]detail_tree:RequestFields}
#[cfg(test)]
pub(crate) fn parse_request(b:&[u8])->Result<Request,Code>{
    let e:Envelope=decode(b)?;
    if e.op!="detail_tree"{return Err(INVALID_SCHEMA)}
    parse_fields(e.detail_tree)
}

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
enum Phase{Issued,Delivered,Borrowed,Returned,Staged}
impl<'de> Deserialize<'de> for Phase{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        match String::deserialize(d)?.as_str(){
            "issued"=>Ok(Self::Issued),"delivered"=>Ok(Self::Delivered),"borrowed"=>Ok(Self::Borrowed),
            "returned"=>Ok(Self::Returned),"staged"=>Ok(Self::Staged),
            _=>Err(serde::de::Error::custom("unknown detail tree read phase")),
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct PendingState{#[serde(deserialize_with="h::named")]token:Token,phase:Phase,cancel:bool,
    #[serde(deserialize_with="super::nullable_named")]publication:Option<Publication>}
impl PendingState{
    fn valid(&self)->bool{
        token_valid(&self.token)&&match self.phase{
            Phase::Issued|Phase::Borrowed=>self.publication.is_none(),
            Phase::Delivered|Phase::Returned=>!self.cancel&&self.publication.is_none(),
            Phase::Staged=>!self.cancel&&self.publication.as_ref().is_some_and(|p|publication_valid(p)&&p.token==self.token),
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
struct MountedState{#[serde(deserialize_with="h::named")]publication:Publication,#[serde(deserialize_with="h::named")]actual:PairStamp}
fn mounts<'de,D:Deserializer<'de>>(d:D)->Result<Vec<MountedState>,D::Error>{h::bounded_named::<D,MountedState,MAX_MOUNTS>(d)}
fn nullable_u64<'de,D:Deserializer<'de>>(d:D)->Result<Option<u64>,D::Error>{Option::<u64>::deserialize(d)}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct State{
    version:u16,#[serde(deserialize_with="h::named")]scope:Scope,
    #[serde(deserialize_with="h::named")]actual:PairStamp,enabled:bool,
    #[serde(deserialize_with="nullable_u64")]registry:Option<u64>,
    #[serde(deserialize_with="super::nullable_named")]pending:Option<PendingState>,
    #[serde(deserialize_with="mounts")]mounted:Vec<MountedState>,
    #[serde(deserialize_with="super::nullable_named")]terminal:Option<Terminal>,
    #[serde(deserialize_with="super::nullable_named")]last_ack:Option<Terminal>,
}
impl State{
    pub(super) fn from_tree(t:&super::Tree<'_>)->Result<Self,Code>{
        let pending=t.pending.as_ref().map(|p|{let (phase,publication)=match &p.phase{
            super::ReadPhase::Issued=>(Phase::Issued,None),super::ReadPhase::Delivered=>(Phase::Delivered,None),
            super::ReadPhase::Borrowed=>(Phase::Borrowed,None),super::ReadPhase::Returned=>(Phase::Returned,None),
            super::ReadPhase::Staged(c)=>(Phase::Staged,Some(c.publication.clone())),
        };PendingState{token:p.token.clone(),phase,cancel:p.cancel,publication}});
        let s=Self{version:VERSION,scope:t.root.clone(),actual:t.root_pair,enabled:t.registry.is_some(),registry:t.registry,pending,
            mounted:t.mounted.iter().map(|m|MountedState{publication:m.publication.clone(),actual:m.pair}).collect(),
            terminal:t.terminal.clone(),last_ack:t.clock.last_ack.clone()};
        if !s.valid(){return Err(INVALID_SCHEMA)}Ok(s)
    }
    pub(super) fn disabled(scope:Scope,actual:PairStamp,last_ack:Option<Terminal>)->Result<Self,Code>{
        let s=Self{version:VERSION,scope,actual,enabled:false,registry:None,pending:None,mounted:vec![],terminal:None,last_ack};
        if !s.valid(){return Err(INVALID_SCHEMA)}Ok(s)
    }
    fn token_current(&self,t:&Token)->bool{
        token_valid(t)&&t.root==self.scope&&self.registry==Some(t.registry)&&match &t.parent{
            Parent::Root(s)=>*s==self.scope&&t.parent_pair==self.actual,
            Parent::Branch(s)=>self.mounted.iter().any(|m|m.publication.scope==*s&&m.actual==t.parent_pair),
        }
    }
    fn path_mounted(&self,t:&Token)->bool{self.mounted.iter().any(|m|m.publication.scope.path==t.path)}
    fn valid(&self)->bool{
        if self.version!=VERSION||!root_pair(&self.scope,self.actual)||self.enabled!=self.registry.is_some()||self.mounted.len()>MAX_MOUNTS{return false}
        if self.last_ack.as_ref().is_some_and(|t|!terminal_valid(t)||t.token.root!=self.scope||
            self.registry.is_some_and(|r|t.token.registry>r||t.token.registry<r&&terminal_floor(t)>=r)){return false}
        let Some(registry)=self.registry else{return self.pending.is_none()&&self.mounted.is_empty()&&self.terminal.is_none()};
        if registry<=self.scope.lease||self.pending.is_some()&&self.terminal.is_some(){return false}
        let mut leases=HashSet::new();let mut sources=HashSet::new();
        for (i,m) in self.mounted.iter().enumerate(){
            let p=&m.publication;
            if !publication_valid(p)||m.actual!=p.pair||!self.token_current(&p.token)||
                !leases.insert(p.scope.lease)||!sources.insert(p.scope.source_incarnation)||
                self.mounted[..i].iter().any(|old|old.publication.scope.path==p.scope.path){return false}
            // Actor append/removal preserves global mint order and source
            // incarnation floor. This also disallows cross-mount nonce/lease
            // alias and a child appearing before its parent in the readback.
            if i>0{
                let prior=&self.mounted[i-1].publication;
                if prior.serial>=p.token.nonce||prior.scope.source_incarnation>=p.scope.source_incarnation{return false}
            }
        }
        if let Some(p)=&self.pending{
            if !p.valid()||!self.token_current(&p.token)||self.path_mounted(&p.token)||self.mounted.len()>=MAX_MOUNTS||
                self.mounted.iter().any(|m|m.publication.serial>=p.token.nonce)||
                self.last_ack.as_ref().is_some_and(|a|terminal_floor(a)>=p.token.nonce){return false}
            if p.publication.as_ref().is_some_and(|v|leases.contains(&v.scope.lease)||sources.contains(&v.scope.source_incarnation)||
                self.mounted.iter().any(|m|m.publication.scope.source_incarnation>=v.scope.source_incarnation)){return false}
        }
        if let Some(t)=&self.terminal{
            if !terminal_valid(t)||!self.token_current(&t.token)||self.last_ack.as_ref().is_some_and(|a|terminal_floor(a)>=t.serial){return false}
            match t.kind{
                TerminalKind::Mounted=>{
                    let Some(publication)=t.publication.as_ref()else{return false};
                    if !self.mounted.iter().any(|m|m.publication==*publication&&t.actual==Some(m.actual))||
                        self.mounted.iter().filter(|m|m.publication!=*publication).any(|m|m.publication.serial>=t.serial||
                            m.publication.scope.source_incarnation>=publication.scope.source_incarnation){return false}
                }
                _=>{
                    if self.path_mounted(&t.token)||self.mounted.iter().any(|m|m.publication.serial>=t.serial){return false}
                    if t.kind==TerminalKind::Discarded&&t.publication.as_ref().is_some_and(|p|
                        self.mounted.iter().any(|m|m.publication.scope.source_incarnation>=p.scope.source_incarnation)){return false}
                }
            }
        }
        true
    }
}
pub(super) fn parse_state(b:&[u8])->Result<State,Code>{let v:State=decode(b)?;if !v.valid(){return Err(INVALID_SCHEMA)}Ok(v)}
#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct ChildRead{
    version:u16,#[serde(deserialize_with="h::named")]publication:Publication,
    #[serde(deserialize_with="h::named")]actual:PairStamp,adopted:bool,
    #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]snapshot:Snapshot,
    #[serde(deserialize_with="decode_relations")]relations:Vec<Relation>,
}
impl ChildRead{
    pub(super) fn adopted(&self)->bool{self.adopted}
}
pub(super) fn parse_child(b:&[u8])->Result<ChildRead,Code>{
    let v:ChildRead=decode(b)?;
    if v.version!=VERSION||!publication_valid(&v.publication)||v.actual!=v.publication.pair||v.header.stamp!=v.actual.header{return Err(INVALID_SCHEMA)}
    // Adopted is readback only. It never confers receipt authority.
    detached(&v.publication.token,&v.header,&v.snapshot,&v.relations)?;
    Ok(v)
}

#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::{Instance,Occurrence,BodyStamp,HeaderStamp};
    use crate::data_nav::owner::Version;
    use serde_json::{json,Value};
    use super::super::{RootLifetime,Tree,ReadPhase,Delivery};
    fn root()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn pair(source:u64,rev:u64)->PairStamp{
        PairStamp{header:HeaderStamp{source,columns:rev,filters:rev,order:rev,choices:rev},
            body:BodyStamp{version:Version{generation:source,revision:rev},data_epoch:rev,source_epoch:source}}
    }
    fn rel(row:&str)->Relation{Relation{occurrence:row.into(),slot:"detail".into(),revision:1}}
    fn cat(rows:&[&str])->Catalogue{Catalogue::new(&rows.iter().map(|r|r.to_string()).collect::<Vec<_>>(),rows.iter().map(|r|rel(r)).collect()).unwrap()}
    fn clock()->RootLifetime{RootLifetime::new(root(),pair(10,1),10,10).unwrap()}
    fn tree(c:&mut RootLifetime)->Tree<'_>{let mut t=Tree::new(c).unwrap();t.enable(cat(&["a","b"])).unwrap();t}
    fn read(t:&mut Tree<'_>,p:Parent,stamp:PairStamp,row:&str)->Token{
        let k=t.load(p,stamp,row,"detail").unwrap();t.delivery(&k,Delivery::Delivered).unwrap();t.begin_read(&k).unwrap();t.end_read(&k).unwrap();k
    }
    fn ack(t:&mut Tree<'_>){let id=t.terminal.clone().unwrap();t.ack(&id).unwrap()}
    fn mount(t:&mut Tree<'_>,parent:Parent,stamp:PairStamp,row:&str,source:u64,children:&[&str])->Publication{
        let k=read(t,parent,stamp,row);let p=t.stage(&k,pair(source,1),cat(children),128).unwrap();t.adopt(&p).unwrap();ack(t);p
    }
    fn env(mut v:Value)->Value{v["version"]=json!(VERSION);json!({"op":"detail_tree","detail_tree":v})}
    fn req(v:Value)->Result<Request,Code>{parse_request(&serde_json::to_vec(&env(v)).unwrap())}
    fn bytes(v:&Value)->Vec<u8>{serde_json::to_vec(v).unwrap()}
    fn header(source:u64,rows:u64)->Value{
        json!({"stamp":pair(source,1).header,"columns":[{"key":"child","caption":"Child","visible":true,
            "mandatory":false,"eligible":false,"visibility":false,"move":false,"sort":false,"filter_active":false,
            "filter_summary":"","width_dip":120.0}],"visible_order":["child"],"sort":[],"presets":[],
            "source_total":rows,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":""})
    }
    fn snapshot(rows:&[&str])->Value{
        json!({"columns":[{"key":"child","label":"Child","width":120.0,"editable":false}],
            "rows":rows.iter().map(|r|json!({"key":r,"cells":["x"]})).collect::<Vec<_>>(),"sort":null,"active":null})
    }
    fn state(t:&Tree<'_>)->State{
        let pending=t.pending.as_ref().map(|p|{let (phase,publication)=match &p.phase{
            ReadPhase::Issued=>(Phase::Issued,None),ReadPhase::Delivered=>(Phase::Delivered,None),
            ReadPhase::Borrowed=>(Phase::Borrowed,None),ReadPhase::Returned=>(Phase::Returned,None),
            ReadPhase::Staged(c)=>(Phase::Staged,Some(c.publication.clone())),
        };PendingState{token:p.token.clone(),phase,cancel:p.cancel,publication}});
        State{version:VERSION,scope:t.root.clone(),actual:t.root_pair,enabled:t.registry.is_some(),registry:t.registry,pending,
            mounted:t.mounted.iter().map(|m|MountedState{publication:m.publication.clone(),actual:m.pair}).collect(),
            terminal:t.terminal.clone(),last_ack:t.clock.last_ack.clone()}
    }
    fn round(t:&Tree<'_>)->Value{
        let s=state(t);let v=serde_json::to_value(&s).unwrap();assert_eq!(parse_state(&bytes(&v)).unwrap(),s);v
    }
    #[test]
    fn c2_wire_versioned_lifecycle_requests_and_untouched_public_root(){
        let mut c=clock();let mut t=tree(&mut c);let r=root();let p=pair(10,1);
        assert!(matches!(req(json!({"kind":"enable","scope":r,"expected":p,"relations":[rel("a")]})),Ok(Request::Enable{..})));
        assert!(matches!(req(json!({"kind":"rebind","scope":r,"registry":t.registry.unwrap(),"expected":p,"actual":pair(10,2),"relations":[]})),Ok(Request::Rebind{..})));
        assert!(req(json!({"kind":"rebind","scope":r,"expected":p,"actual":pair(10,2),"relations":[]})).is_err());
        assert!(req(json!({"kind":"rebind","scope":r,"registry":r.lease,"expected":p,"actual":pair(10,2),"relations":[]})).is_err());
        assert!(req(json!({"kind":"state","scope":r})).unwrap().read_only());
        assert!(matches!(req(json!({"kind":"disable","scope":r,"registry":t.registry.unwrap()})),Ok(Request::Disable{..})));
        let a=read(&mut t,Parent::Root(r.clone()),p,"a");
        for kind in ["child","begin_read","returned","reject","cancel"]{
            let cmd=req(json!({"kind":kind,"token":a})).unwrap();assert_eq!(cmd.read_only(),kind=="child");
        }
        assert!(matches!(req(json!({"kind":"resolve","token":a,"header":header(11,1),"snapshot":snapshot(&["same"]),"relations":[rel("same")]})),Ok(Request::Resolve{..})));
        let pubid=t.stage(&a,pair(11,1),cat(&["same"]),128).unwrap();
        for kind in ["adopt","discard"]{assert!(!req(json!({"kind":kind,"publication":pubid})).unwrap().read_only());}
        assert!(matches!(req(json!({"kind":"collapse","branch":pubid.scope,"expected":pubid.pair,"publication":pubid})),Ok(Request::Collapse{..})));
        t.adopt(&pubid).unwrap();assert!(matches!(req(json!({"kind":"ack","terminal":t.terminal.as_ref().unwrap()})),Ok(Request::Ack{..})));
        let v=env(json!({"kind":"state","scope":r}));assert!(matches!(crate::owner_header_wire::parse(&bytes(&v)),Ok(crate::owner_header_wire::Request::DetailTree(Request::State{..}))));
        // Only exact C2 typed parser is promoted; no ordinary root path widened.
        let ordinary=json!({"op":"get","instance":{"root":"grid","path":[{"master_occurrence":"a","relation":"detail"}]}});
        assert!(crate::owner_header_wire::parse(&bytes(&ordinary)).is_err());
    }
    #[test]
    fn c2_wire_strict_named_bounded_paths_versions_and_envelope(){
        let mut c=clock();let mut t=tree(&mut c);let a=read(&mut t,Parent::Root(root()),pair(10,1),"a");
        let good=env(json!({"kind":"child","token":a}));
        for (key,value) in [("version",json!(2)),("version",json!("1")),("token",Value::Null),("scope",json!(root())),("action",json!({}))]{
            let mut bad=good.clone();bad["detail_tree"][key]=value;assert!(parse_request(&bytes(&bad)).is_err());
        }
        let mut bad=good.clone();bad["op"]=json!("detail");assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=good.clone();bad["facet"]=json!({});assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=good.clone();bad["detail_tree"]["token"]["parent"]["scope"]=json!(["grid"]);assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=good.clone();bad["detail_tree"]["token"]["path"]=json!([a.path[0],a.path[0],a.path[0]]);
        assert!(matches!(parse_request(&bytes(&bad)),Err(OUT_OF_RANGE)));
        let mut bad=good.clone();bad["detail_tree"]["token"]["root"]["instance"]["path"]=json!([a.path[0]]);
        assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=good.clone();bad["detail_tree"]["token"]["parent"]["scope"]["attachment"]=json!(5);
        assert!(parse_request(&bytes(&bad)).is_err());
        let bad=String::from_utf8(bytes(&good)).unwrap().replace("\"nonce\":12","\"nonce\":12,\"nonce\":12");
        assert_ne!(bad.as_bytes(),bytes(&good));assert!(parse_request(bad.as_bytes()).is_err());
        assert!(matches!(parse_request(&[]),Err(OUT_OF_RANGE)));
    }
    #[test]
    fn c2_wire_exact_nested_token_publication_and_terminal_phase(){
        let mut c=clock();let mut t=tree(&mut c);let a=mount(&mut t,Parent::Root(root()),pair(10,1),"a",11,&["same"]);
        let k=read(&mut t,Parent::Branch(a.scope.clone()),a.pair,"same");
        assert!(req(json!({"kind":"child","token":k})).is_ok());
        let mut wrong=k.clone();wrong.path[0]=Occurrence{master_occurrence:"b".into(),relation:"detail".into()};
        assert!(req(json!({"kind":"child","token":wrong})).is_err());
        let mut wrong=k.clone();wrong.parent_pair.body.source_epoch+=1;assert!(req(json!({"kind":"child","token":wrong})).is_err());
        assert!(req(json!({"kind":"resolve","token":k,"header":header(12,1),"snapshot":snapshot(&["nested"]),"relations":[rel("nested")]})).is_err()); // max depth passive leaf
        let p=t.stage(&k,pair(12,1),cat(&[]),128).unwrap();
        let mut wrong=p.clone();wrong.scope.lease+=1;assert!(req(json!({"kind":"adopt","publication":wrong})).is_err());
        let mut wrong=p.clone();wrong.scope.path[0].master_occurrence="other".into();assert!(req(json!({"kind":"adopt","publication":wrong})).is_err());
        t.adopt(&p).unwrap();let terminal=t.terminal.clone().unwrap();
        assert!(req(json!({"kind":"ack","terminal":terminal})).is_ok());
        let mut bad=terminal.clone();bad.actual=None;assert!(req(json!({"kind":"ack","terminal":bad})).is_err());
        let mut v=serde_json::to_value(&terminal).unwrap();v.as_object_mut().unwrap().remove("actual");assert!(req(json!({"kind":"ack","terminal":v})).is_err());
        for kind in [json!({"mounted":null}),json!(3),json!("Mounted")]{
            let mut v=serde_json::to_value(&terminal).unwrap();v["kind"]=kind;assert!(req(json!({"kind":"ack","terminal":v})).is_err());
        }
        let mut bad=terminal.clone();bad.kind=TerminalKind::Rejected;assert!(req(json!({"kind":"ack","terminal":bad})).is_err());
        ack(&mut t);t.collapse_leaf(&p.scope,p.pair).unwrap();let mut bad=t.terminal.clone().unwrap();bad.actual=Some(pair(12,2));
        assert!(req(json!({"kind":"ack","terminal":bad})).is_err()); // no child mutation activation
        assert!(req(json!({"kind":"ack","terminal":t.terminal.as_ref().unwrap()})).is_ok());
    }
    #[test]
    fn c2_wire_passive_resolve_and_child_read_exact_projection(){
        let mut c=clock();let mut t=tree(&mut c);let k=read(&mut t,Parent::Root(root()),pair(10,1),"a");
        let good=json!({"kind":"resolve","token":k,"header":header(11,1),"snapshot":snapshot(&["same"]),"relations":[rel("same")]});
        assert!(req(good.clone()).is_ok());
        let mut bad=good.clone();bad["header"]["columns"][0]["resize"]=json!({"min_width_dip":60.0,"max_width_dip":150.0});assert!(req(bad).is_err());
        let mut bad=good.clone();bad["header"]["columns"][0]["sort"]=json!(true);assert!(req(bad).is_err());
        let mut bad=good.clone();bad["snapshot"]["columns"][0]["width"]=json!(121.0);assert!(req(bad).is_err());
        let mut bad=good.clone();bad["snapshot"]["active"]=json!({"row":"same","column":"child"});assert!(req(bad).is_err());
        let mut bad=good.clone();bad["relations"]=json!([rel("foreign")]);assert!(req(bad).is_err());
        let mut bad=good.clone();bad["snapshot"]["rows"]=json!([{"key":"same","cells":["x"]},{"key":"same","cells":["y"]}]);bad["header"]["source_total"]=json!(2);
        assert!(req(bad).is_err());
        let p=t.stage(&k,pair(11,1),cat(&[]),128).unwrap();
        let child=json!({"version":1,"publication":p,"actual":p.pair,"adopted":false,"header":header(11,0),"snapshot":snapshot(&[]),"relations":[]});
        let v=parse_child(&bytes(&child)).unwrap();assert!(!v.adopted()&&v.snapshot.rows.is_empty()&&v.header.visible_order.len()==1);
        let mut mounted=child.clone();mounted["adopted"]=json!(true);assert!(parse_child(&bytes(&mounted)).unwrap().adopted());
        let mut bad=child.clone();bad["adopted"]=json!("true");assert!(parse_child(&bytes(&bad)).is_err());
        let mut bad=child.clone();bad["actual"]=json!(pair(11,2));assert!(parse_child(&bytes(&bad)).is_err());
        let mut bad=child;bad["header"]["stamp"]=json!(pair(12,1).header);assert!(parse_child(&bytes(&bad)).is_err());
    }
    #[test]
    fn c2_wire_read_state_exact_pending_natural_return_mount_and_old_ack(){
        let mut c=clock();let mut t=tree(&mut c);round(&t);
        let k=t.load(Parent::Root(root()),pair(10,1),"a","detail").unwrap();round(&t);
        t.delivery(&k,Delivery::Delivered).unwrap();round(&t);t.begin_read(&k).unwrap();round(&t);
        t.end_read(&k).unwrap();round(&t);let p=t.stage(&k,pair(11,1),cat(&["same"]),128).unwrap();round(&t);
        t.adopt(&p).unwrap();round(&t);ack(&mut t);round(&t);
        let k=t.load(Parent::Branch(p.scope.clone()),p.pair,"same","detail").unwrap();t.delivery(&k,Delivery::Delivered).unwrap();t.begin_read(&k).unwrap();
        t.cancel(&k).unwrap();let active=round(&t);assert_eq!(active["pending"]["cancel"],true);
        let mut bad=active.clone();bad["pending"]["phase"]=json!("returned");assert!(parse_state(&bytes(&bad)).is_err());
        for phase in [json!({"borrowed":null}),json!(2),json!("Borrowed")]{
            let mut bad=active.clone();bad["pending"]["phase"]=phase;assert!(parse_state(&bytes(&bad)).is_err());
        }
        let mut bad=active.clone();bad["pending"]["token"]["nonce"]=json!(p.serial);assert!(parse_state(&bytes(&bad)).is_err());
        t.end_read(&k).unwrap();let ended=round(&t);assert_eq!(ended["terminal"]["kind"],"cancelled");
        let mut bad=ended;bad["last_ack"]=bad["terminal"].clone();assert!(parse_state(&bytes(&bad)).is_err());
        ack(&mut t);t.collapse_leaf(&p.scope,p.pair).unwrap();round(&t);ack(&mut t);
        t.disable(t.registry.unwrap()).unwrap();round(&t);
    }
    #[test]
    fn c2_wire_state_multiple_scopes_orphans_caps_and_stale_acks_deny(){
        let mut c=clock();let mut t=tree(&mut c);
        let a=mount(&mut t,Parent::Root(root()),pair(10,1),"a",11,&["same"]);
        mount(&mut t,Parent::Root(root()),pair(10,1),"b",12,&["same"]);
        mount(&mut t,Parent::Branch(a.scope.clone()),a.pair,"same",13,&[]);
        let s=round(&t);let mut bad=s.clone();bad["mounted"].as_array_mut().unwrap().remove(0);assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"][1]=bad["mounted"][0].clone();assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"][1]["publication"]["token"]["nonce"]=s["mounted"][0]["publication"]["token"]["nonce"].clone();assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"][1]["publication"]["token"]["nonce"]=s["mounted"][0]["publication"]["serial"].clone();assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"].as_array_mut().unwrap().reverse();assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"]=Value::Array(vec![s["mounted"][0].clone();MAX_MOUNTS+1]);assert!(matches!(parse_state(&bytes(&bad)),Err(OUT_OF_RANGE)));
        let mut bad=s.clone();bad["enabled"]=json!(false);assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["mounted"][2]["actual"]=json!(pair(13,2));assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s.clone();bad["last_ack"]["token"]["root"]["attachment"]=json!(999);assert!(parse_state(&bytes(&bad)).is_err());
        let mut bad=s;bad.as_object_mut().unwrap().remove("pending");assert!(parse_state(&bytes(&bad)).is_err());
    }
    #[test]
    fn c2_streamed_fields_early_bounds_and_exact_union_no_content_buffer(){
        let mut c=clock();let mut t=tree(&mut c);
        let a=mount(&mut t,Parent::Root(root()),pair(10,1),"a",11,&["same"]);
        let k=read(&mut t,Parent::Branch(a.scope.clone()),a.pair,"same");
        // Deliberately malformed trailing JSON after the *first excess path
        // element*. Streaming bounded decode must return the sequence limit
        // without buffering and reaching that later syntax error.
        let long=r#"{"op":"detail_tree","detail_tree":{"version":1,"kind":"child","token":{"path":[{"master_occurrence":"a","relation":"r"},{"master_occurrence":"b","relation":"r"},null,THIS_MUST_NOT_BE_READ"#;
        assert!(matches!(parse_request(long.as_bytes()),Err(OUT_OF_RANGE)));
        let long_parent=r#"{"op":"detail_tree","detail_tree":{"token":{"parent":{"scope":{"path":[{"master_occurrence":"a","relation":"r"},{"master_occurrence":"b","relation":"r"},null,THIS_MUST_NOT_BE_READ"#;
        assert!(matches!(parse_request(long_parent.as_bytes()),Err(OUT_OF_RANGE)));
        // Reverse field order is legal; no hidden assumption that kind first.
        let parent=serde_json::to_value(&k.parent).unwrap();
        let text=format!(r#"{{"detail_tree":{{"token":{{"path":{},"parent":{{"scope":{},"kind":"branch"}},"relation_revision":{},"root":{},"registry":{},"nonce":{},"parent_pair":{}}},"kind":"child","version":1}},"op":"detail_tree"}}"#,
            serde_json::to_string(&k.path).unwrap(),serde_json::to_string(&parent["scope"]).unwrap(),k.relation_revision,
            serde_json::to_string(&k.root).unwrap(),k.registry,k.nonce,serde_json::to_string(&k.parent_pair).unwrap());
        assert!(matches!(parse_request(text.as_bytes()),Ok(Request::Child{token,..}) if token==k));
        let mut bad=env(json!({"kind":"child","token":k}));bad["detail_tree"]["token"]["parent"]["scope"]["instance"]=json!(root().instance);
        assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=env(json!({"kind":"child","token":k}));bad["detail_tree"]["relations"]=Value::Null;
        assert!(parse_request(&bytes(&bad)).is_err());
        let mut bad=env(json!({"kind":"child","token":k}));bad["detail_tree"]["relations"]=json!([]);
        assert!(parse_request(&bytes(&bad)).is_err());
    }
}

#[cfg(test)]
#[test]
fn c2_root_typed_dispatch_streaming_bounds_no_mixed_legacy(){
    use crate::owner_header_wire::{parse,Request as Root};
    // In the real root map, the first excess path member beyond depth two rejects
    // before consuming a malformed third value even when op/kind are later.
    let a=r#"{"detail_tree":{"token":{"path":[{"master_occurrence":"a","relation":"r"},{"master_occurrence":"b","relation":"r"},!"#;
    assert!(matches!(parse(a.as_bytes()),Err(OUT_OF_RANGE)));
    // null is not an omitted top-level or inner tagged member.
    for x in [r#"{"op":"detail_tree","detail_tree":null}"#,r#"{"op":"detail_tree","detail_tree":{"kind":"state","version":1,"scope":null}}"#,r#"{"op":"detail_tree","detail_tree":{"kind":"state","version":1,"version":1}}"#,r#"{"op":"detail_tree","detail_tree":{"kind":"load","version":1}}"#]{
        assert!(matches!(parse(x.as_bytes()),Err(INVALID_SCHEMA)));
    }
    let get=r#"{"op":"get","instance":{"root":"grid","path":[]}}"#;
    assert!(matches!(parse(get.as_bytes()),Ok(Root::Get(_))));
}

#[path="owner_header_detail_tree_leaf_wire.rs"]
pub(crate) mod leaf_wire;
