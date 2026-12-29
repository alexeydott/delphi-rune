// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit nested C1t detail command parser/worker bridge. One existing
//! integrated header export; ordinary root wire and depth0 validation unchanged.
use super::{RuneHost,owner_header_detail_host::{DetailReply,DetailRequest,DetailTerminalId}};
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE};
use crate::owner_cell_wire::Snapshot;
use crate::owner_header::{self as h,Header,PairStamp,PublicationId,Scope,detail::{LoadToken,Relation,decode_relations,valid_relations,passive_header}};
use serde::{Deserialize,Deserializer};
fn named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{h::named(d).map(Some)}
fn relations<'de,D:Deserializer<'de>>(d:D)->Result<Option<Vec<Relation>>,D::Error>{decode_relations(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct DetailWire{
    kind:String,
    #[serde(default,deserialize_with="named")]scope:Option<Scope>,
    #[serde(default,deserialize_with="named")]expected:Option<PairStamp>,
    #[serde(default,deserialize_with="relations")]relations:Option<Vec<Relation>>,
    #[serde(default,deserialize_with="named")]token:Option<LoadToken>,
    #[serde(default,deserialize_with="named")]header:Option<Header>,
    #[serde(default,deserialize_with="named")]snapshot:Option<Snapshot>,
    #[serde(default,deserialize_with="named")]publication:Option<PublicationId>,
    #[serde(default,deserialize_with="named")]terminal:Option<DetailTerminalId>,
}
fn parent_pair(s:&Scope,e:PairStamp)->bool{s.valid()&&e.valid()&&e.body.source_epoch==s.owner_incarnation}
pub(crate) fn parse_detail(w:DetailWire)->Result<DetailRequest,Code>{
    let DetailWire{kind,scope,expected,relations,token,header,snapshot,publication,terminal}=w;
    use DetailRequest::*;
    match(kind.as_str(),scope,expected,relations,token,header,snapshot,publication,terminal){
        ("enable",Some(s),Some(e),Some(r),None,None,None,None,None) if parent_pair(&s,e)&&valid_relations(&r)=>Ok(Enable{scope:s,expected:e,relations:r}),
        ("rebind",Some(s),Some(e),Some(r),None,None,None,None,None) if parent_pair(&s,e)&&valid_relations(&r)=>Ok(Rebind{scope:s,expected:e,relations:r}),
        ("state",Some(s),None,None,None,None,None,None,None) if s.valid()=>Ok(State{scope:s}),
        ("child",None,None,None,Some(t),None,None,None,None) if t.valid()=>Ok(ReadChild{token:t}),
        ("resolve",None,None,None,Some(t),Some(h),Some(s),None,None) if t.valid()&&!h.has_paged_values()&&passive_header(&h)&&s.active.is_none()&&s.columns.iter().all(|c|!c.editable)=>{
            h.validate()?;Ok(Resolve{token:t,header:h,snapshot:s})
        }
        ("cancel",None,None,None,Some(t),None,None,None,None) if t.valid()=>Ok(Cancel{token:t}),
        ("adopt",None,None,None,Some(t),None,None,Some(p),None) if t.child_publication(&p)=>Ok(Adopt{token:t,publication:p}),
        ("discard",None,None,None,Some(t),None,None,Some(p),None) if t.child_publication(&p)=>Ok(DiscardPending{token:t,publication:p}),
        ("collapse",Some(s),Some(e),None,Some(t),None,None,None,None) if t.child_scope(&s)&&e.valid()&&e.body.source_epoch==s.owner_incarnation=>Ok(Collapse{token:t,scope:s,expected:e}),
        ("disable",Some(s),None,None,None,None,None,None,None) if s.valid()=>Ok(Disable{scope:s}),
        ("ack",None,None,None,None,None,None,None,Some(identity)) if identity.valid()=>Ok(AckTerminal{identity}),
        _=>Err(INVALID_SCHEMA),
    }
}
#[cfg(test)]pub(super) fn parse(bytes:&[u8])->Result<DetailRequest,Code>{
    match crate::owner_header_wire::parse(bytes)?{crate::owner_header_wire::Request::Detail(r)=>Ok(r),_=>Err(INVALID_SCHEMA)}
}
#[cfg(test)]#[derive(Debug)]
pub(crate) enum WireReply{Status,Read(Vec<u8>)}
impl RuneHost{
    /// Actual existing root header exchange routes explicit detail commands
    /// here before ordinary root source gates; no alternate source Apply.
    pub(crate) fn detail_wire_request(&self,r:DetailRequest)->Result<crate::owner_header_wire::ResultWire,Code>{
        use crate::owner_header_wire::ResultWire;
        let read=r.read_only();
        match self.detail_internal_exchange(r)?{
            DetailReply::Status if !read=>Ok(ResultWire::Status),
            DetailReply::State(s) if read=>{let b=serde_json::to_vec(&s).map_err(|_|INVALID_SCHEMA)?;if b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}Ok(ResultWire::Read(b))}
            DetailReply::Child(b) if read=>Ok(ResultWire::Read(b)),
            _=>Err(crate::HOST_ERROR),
        }
    }
    #[cfg(test)]pub(crate) fn detail_wire_exchange(&self,bytes:&[u8])->Result<WireReply,Code>{
        use crate::owner_header_wire::ResultWire;
        match self.owner_header_exchange(crate::owner_header_wire::Request::Detail(parse(bytes)?))?{
            ResultWire::Status=>Ok(WireReply::Status),ResultWire::Read(b)=>Ok(WireReply::Read(b)),_=>Err(crate::HOST_ERROR),
        }
    }
}
