// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact nested facet request; no public owner action/receipt mint.
use crate::{Code,INVALID_SCHEMA};
use crate::owner_header::{Scope,named};
use crate::owner_header::facet::{FacetToken,FacetPage,FacetPublicationId,FacetTerminalIdentity};
use serde::{Deserialize,Deserializer};
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{named(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetWire{
    kind:String,
    #[serde(default,deserialize_with="present")]scope:Option<Scope>,
    #[serde(default,deserialize_with="present")]token:Option<FacetToken>,
    #[serde(default,deserialize_with="present")]page:Option<FacetPage>,
    #[serde(default,deserialize_with="present")]publication:Option<FacetPublicationId>,
    #[serde(default,deserialize_with="present")]terminal:Option<FacetTerminalIdentity>,
}
pub(crate) enum FacetRequest{
    State(Scope),Begin(FacetToken),Resolve(FacetToken,FacetPage),Page(FacetPublicationId),Adopt(FacetPublicationId),
    Cancel(FacetToken),Reject(FacetToken),Ack(FacetTerminalIdentity),
}
impl FacetRequest{
    pub(crate) fn read_only(&self)->bool{matches!(self,Self::State(_)|Self::Page(_))}
    pub(crate) fn max_wire(&self)->usize{if matches!(self,Self::Resolve(..)){4*1024*1024}else{64*1024}}
    pub(crate) fn scope(&self)->&Scope{match self{
        Self::State(s)=>s,Self::Begin(t)|Self::Resolve(t,_)|Self::Cancel(t)|Self::Reject(t)=>&t.scope,
        Self::Page(p)|Self::Adopt(p)=>&p.token.scope,Self::Ack(t)=>&t.token.scope}}
}
pub(crate) fn parse_facet(w:FacetWire)->Result<FacetRequest,Code>{
    use FacetRequest::*;
    let FacetWire{kind,scope,token,page,publication,terminal}=w;
    match(kind.as_str(),scope,token,page,publication,terminal){
        ("state",Some(s),None,None,None,None) if s.valid()=>Ok(State(s)),
        ("begin",None,Some(t),None,None,None) if t.valid()=>Ok(Begin(t)),
        ("resolve",None,Some(t),Some(p),None,None) if t.valid()=>Ok(Resolve(t,p)),
        ("page",None,None,None,Some(p),None) if p.valid()=>Ok(Page(p)),
        ("adopt",None,None,None,Some(p),None) if p.valid()=>Ok(Adopt(p)),
        ("cancel",None,Some(t),None,None,None) if t.valid()=>Ok(Cancel(t)),
        ("reject",None,Some(t),None,None,None) if t.valid()=>Ok(Reject(t)),
        ("ack",None,None,None,None,Some(t)) if t.valid()=>Ok(Ack(t)),
        _=>Err(INVALID_SCHEMA)
    }
}
