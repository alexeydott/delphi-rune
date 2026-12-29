// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Strict status/read-only chooser exchange. Pair requests are returned to the
//! worker for existing owner-cell detached preparation and one atomic commit.
//! No exported entry or native offer route until that worker seam is attached.
use crate::{Code,RuneHost,INVALID_SCHEMA,OUT_OF_RANGE};
use crate::owner_cell::Capabilities;
use crate::owner_cell_wire::{Object,Patch,decode_nested_patch};
use crate::host::{owner_header_detail_host::DetailRequest,owner_header_detail_wire::{DetailWire,parse_detail}};
use crate::host::owner_header_facet_wire::{FacetRequest,FacetWire,parse_facet};
use crate::owner_header::facet_paged_model::wire as paged;
#[cfg(all(windows,target_pointer_width="64"))]
use crate::owner_header::detail_tree_model::wire as detail_tree;
use crate::owner_header::{self as h,Action,Book,BodyStamp,Effect,Header,Instance,PairStamp,PublicationId,Receipt,Scope,ViewResult};
use serde::{Deserialize,Deserializer,Serialize};
use std::{thread::ThreadId,time::Instant};
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
fn named<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{h::named(d).map(Some)}
fn patch<'de,D:Deserializer<'de>>(d:D)->Result<Option<Patch>,D::Error>{decode_nested_patch(d).map(Some)}
#[cfg(all(windows,target_pointer_width="64"))]
#[path="owner_header_body_wire.rs"]mod d1;
#[cfg(all(windows,target_pointer_width="64"))]
pub(crate) use d1::wire_reply;
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Wire{
    op:String,
    #[serde(default,deserialize_with="named")]action:Option<Action>,
    #[serde(default,deserialize_with="named")]instance:Option<Instance>,
    #[serde(default,deserialize_with="named")]scope:Option<Scope>,
    #[serde(default,deserialize_with="named")]expected:Option<PairStamp>,
    #[serde(default,deserialize_with="named")]expected_body:Option<BodyStamp>,
    #[serde(default,deserialize_with="named")]header:Option<Header>,
    #[serde(default,deserialize_with="patch")]body:Option<Patch>,
    #[serde(default,deserialize_with="named")]receipt:Option<Receipt>,
    #[serde(default,deserialize_with="named")]publication:Option<PublicationId>,
    #[serde(default,deserialize_with="named")]actual:Option<PairStamp>,
    #[serde(default,deserialize_with="present")]effect:Option<Effect>,
    #[serde(default,deserialize_with="present")]view:Option<ViewResult>,
    #[serde(default,deserialize_with="named")]detail:Option<DetailWire>,
    #[serde(default,deserialize_with="named")]facet:Option<FacetWire>,
    #[serde(default,deserialize_with="named")]paged_facet:Option<paged::Fields>,
    #[cfg(all(windows,target_pointer_width="64"))]
    #[serde(default,deserialize_with="named")]detail_tree:Option<detail_tree::RequestFields>,
    #[cfg(all(windows,target_pointer_width="64"))]
    #[serde(default,deserialize_with="named")]detail_tree_v2:Option<detail_tree::leaf_wire::FieldsV2>,
    #[cfg(all(windows,target_pointer_width="64"))]
    #[serde(default,deserialize_with="named")]d1:Option<d1::D1Wire>,
}
pub(crate) enum PairRequest{
    Install{scope:Scope,expected:BodyStamp,header:Header,body:Patch},
    Refresh{scope:Scope,expected:PairStamp,header:Header,body:Patch},
    Publish{receipt:Receipt,header:Header,body:Patch},
}
impl PairRequest{
    pub(crate) fn scope(&self)->&Scope{match self{Self::Install{scope,..}|Self::Refresh{scope,..}=>scope,Self::Publish{receipt,..}=>&receipt.scope}}
}
pub(crate) enum Request{
    Get(Instance),GetTransaction(Receipt),GetPublication(PublicationId),ProgrammaticWidthAt(Scope,PairStamp,Action),Register(Instance,BodyStamp),AbortRegistration(Scope),Pair(PairRequest),
    Claim(Receipt),Begin(Receipt),Decline(Receipt),Mark(Receipt,Effect),Adopted(Receipt,PairStamp),Finish(Receipt,Effect,ViewResult),
    AdoptAt(PublicationId),RetirePublication(PublicationId),RetireTransaction(Receipt),RetireAt(Scope,PairStamp),Detail(DetailRequest),Facet(FacetRequest),PagedFacet(paged::Request),
    #[cfg(all(windows,target_pointer_width="64"))]DetailTree(detail_tree::Request),
    #[cfg(all(windows,target_pointer_width="64"))]DetailTreeV2(detail_tree::leaf_wire::LiveRequest),
    #[cfg(all(windows,target_pointer_width="64"))]D1(crate::host::BodyWorkerRequest),
}
impl Request{
    pub(crate) fn read_only(&self)->bool{match self{Self::Detail(r)=>r.read_only(),Self::Facet(r)=>r.read_only(),Self::PagedFacet(r)=>r.read_only(),#[cfg(all(windows,target_pointer_width="64"))]Self::DetailTree(r)=>r.read_only(),#[cfg(all(windows,target_pointer_width="64"))]Self::DetailTreeV2(r)=>r.read_only(),#[cfg(all(windows,target_pointer_width="64"))]Self::D1(r)=>r.read_only(),_=>matches!(self,Self::Get(_)|Self::GetTransaction(_)|Self::GetPublication(_))}}
}
fn valid_body(p:&Patch,expected:BodyStamp)->bool{
    match p{Patch::ReplaceData{expected:e,source_epoch,snapshot,caps:Some(c)}=>
        *e==expected.version&&*source_epoch==expected.source_epoch&&*c==Capabilities::default()&&snapshot.active.is_none(),_=>false}
}
pub(crate) fn parse(bytes:&[u8])->Result<Request,Code>{
    if bytes.is_empty()||bytes.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    let Object(w):Object<Wire>=serde_json::from_slice(bytes).map_err(|e|if e.to_string().contains("sequence limit"){OUT_OF_RANGE}else{INVALID_SCHEMA})?;
    use Request::*;
    let Wire{op,action,instance,scope,expected,expected_body,header,body,receipt,publication,actual,effect,view,detail,facet,paged_facet,#[cfg(all(windows,target_pointer_width="64"))]detail_tree,#[cfg(all(windows,target_pointer_width="64"))]detail_tree_v2,#[cfg(all(windows,target_pointer_width="64"))]d1}=w;
    // Disjoint typed V2 root member: no fallback to V1 or untagged
    // allocation, regardless of field ordering. Every other field absent.
    #[cfg(all(windows,target_pointer_width="64"))]
    if let Some(t)=detail_tree_v2{
        if op=="detail_tree_v2"&&detail_tree.is_none()&&d1.is_none()&&paged_facet.is_none()&&facet.is_none()&&detail.is_none()&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){
            return detail_tree::leaf_wire::parse_live_fields(t).map(DetailTreeV2)
        }
        return Err(INVALID_SCHEMA)
    }
    // Exact C2 nested branch first; every other root/tagged member absent.
    // The typed RequestFields decode in the same streaming map, not Value.
    #[cfg(all(windows,target_pointer_width="64"))]
    if let Some(t)=detail_tree{
        if op=="detail_tree"&&d1.is_none()&&paged_facet.is_none()&&facet.is_none()&&detail.is_none()&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){
            return detail_tree::parse_fields(t).map(DetailTree)
        }
        return Err(INVALID_SCHEMA)
    }
    #[cfg(all(windows,target_pointer_width="64"))]
    if let Some(d)=d1{
        if op=="d1"&&paged_facet.is_none()&&detail.is_none()&&facet.is_none()&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){
            return d1::parse(d).map(D1)
        }
        return Err(INVALID_SCHEMA)
    }
    // New additive paired paged route uses the same strict top-level
    // envelope and exact bounded typed fields; no mixed legacy/detail/flat.
    // Candidate requires matched generated/portable semantic before load.
    if let Some(p)=paged_facet{
        if op=="paged_facet"&&facet.is_none()&&detail.is_none()&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){
            return paged::parse_fields(p,bytes.len()).map(PagedFacet)
        }
        return Err(INVALID_SCHEMA)
    }
    if let Some(f)=facet{
        if op=="facet"&&detail.is_none()&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){let f=parse_facet(f)?;if bytes.len()>f.max_wire(){return Err(OUT_OF_RANGE)}return Ok(Facet(f))}
        return Err(INVALID_SCHEMA)
    }
    if let Some(d)=detail{
        if op=="detail"&&action.is_none()&&instance.is_none()&&scope.is_none()&&expected.is_none()&&expected_body.is_none()&&header.is_none()&&body.is_none()&&receipt.is_none()&&publication.is_none()&&actual.is_none()&&effect.is_none()&&view.is_none(){return parse_detail(d).map(Detail)}
        return Err(INVALID_SCHEMA)
    }
    if let Some(a)=action{
        return match(op.as_str(),instance,scope,expected,expected_body,header,body,receipt,publication,actual,effect,view,Some(a)){
            ("programmatic_width_at",None,Some(s),Some(e),None,None,None,None,None,None,None,None,Some(a))
                if s.valid()&&e.valid()&&e.body.source_epoch==s.owner_incarnation&&matches!(&a,Action::SetColumnWidth{..})=>Ok(ProgrammaticWidthAt(s,e,a)),
            _=>Err(INVALID_SCHEMA),
        }
    }
    match(op.as_str(),instance,scope,expected,expected_body,header,body,receipt,publication,actual,effect,view){
        ("get",Some(i),None,None,None,None,None,None,None,None,None,None)=>{i.validate()?;Ok(Get(i))}
        ("register_at",Some(i),None,None,Some(e),None,None,None,None,None,None,None) if e.valid()=>{i.validate()?;Ok(Register(i,e))}
        ("abort_registration",None,Some(s),None,None,None,None,None,None,None,None,None) if s.valid()=>Ok(AbortRegistration(s)),
        ("get_transaction",None,None,None,None,None,None,Some(r),None,None,None,None) if r.valid()=>Ok(GetTransaction(r)),
        ("get_publication",None,None,None,None,None,None,None,Some(p),None,None,None) if p.valid()=>Ok(GetPublication(p)),
        ("install_at",None,Some(s),None,Some(e),Some(h),Some(b),None,None,None,None,None)
            if s.valid()&&e.valid()&&e.source_epoch==s.owner_incarnation&&valid_body(&b,e)=>{h.validate()?;Ok(Pair(PairRequest::Install{scope:s,expected:e,header:h,body:b}))}
        ("refresh_at",None,Some(s),Some(e),None,Some(h),Some(b),None,None,None,None,None)
            if s.valid()&&e.valid()&&e.body.source_epoch==s.owner_incarnation&&valid_body(&b,e.body)=>{h.validate()?;Ok(Pair(PairRequest::Refresh{scope:s,expected:e,header:h,body:b}))}
        ("publish_pair",None,None,None,None,Some(h),Some(b),Some(r),None,None,None,None)
            if r.valid()&&valid_body(&b,r.expected.body)=>{h.validate()?;Ok(Pair(PairRequest::Publish{receipt:r,header:h,body:b}))}
        ("claim",None,None,None,None,None,None,Some(r),None,None,None,None) if r.valid()=>Ok(Claim(r)),
        ("begin",None,None,None,None,None,None,Some(r),None,None,None,None) if r.valid()=>Ok(Begin(r)),
        ("decline",None,None,None,None,None,None,Some(r),None,None,None,None) if r.valid()=>Ok(Decline(r)),
        ("mark_effect",None,None,None,None,None,None,Some(r),None,None,Some(e),None) if r.valid()=>Ok(Mark(r,e)),
        ("adopted",None,None,None,None,None,None,Some(r),None,Some(a),None,None) if r.valid()&&a.valid()=>Ok(Adopted(r,a)),
        ("finish",None,None,None,None,None,None,Some(r),None,None,Some(e),Some(v)) if r.valid()=>Ok(Finish(r,e,v)),
        ("adopt_at",None,None,None,None,None,None,None,Some(p),None,None,None) if p.valid()=>Ok(AdoptAt(p)),
        ("retire_publication",None,None,None,None,None,None,None,Some(p),None,None,None) if p.valid()=>Ok(RetirePublication(p)),
        ("retire_transaction",None,None,None,None,None,None,Some(r),None,None,None,None) if r.valid()=>Ok(RetireTransaction(r)),
        ("retire_at",None,Some(s),Some(e),None,None,None,None,None,None,None,None) if s.valid()&&e.valid()=>Ok(RetireAt(s,e)),
        _=>Err(INVALID_SCHEMA),
    }
}
pub(crate) enum ResultWire{Read(Vec<u8>),Status,Pair(PairRequest),Register(Instance,BodyStamp)}
fn encode<T:Serialize>(value:&T)->Result<ResultWire,Code>{
    let b=serde_json::to_vec(value).map_err(|_|INVALID_SCHEMA)?;
    if b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}Ok(ResultWire::Read(b))
}
#[derive(Serialize)] struct TransactionReply<'a>{transaction:Option<&'a h::Transaction>}
#[derive(Serialize)] struct PublicationReply<'a>{publication:Option<&'a h::Publication>}
// Actual caller ThreadId and callback phase supplied by host, not decoded.
pub(crate) fn dispatch(book:&mut Book,r:Request,thread:ThreadId,now:Instant,native_callback_active:bool)->Result<ResultWire,Code>{
    use Request::*;
    match r{
        Get(i)=>return encode(&book.read(&i)?),
        GetTransaction(r)=>return encode(&TransactionReply{transaction:book.transaction(&r)}),
        GetPublication(p)=>return encode(&PublicationReply{publication:book.publication(&p)}),
        Register(i,e)=>return Ok(ResultWire::Register(i,e)),
        AbortRegistration(s)=>{book.check_thread(&s,thread)?;book.abort_attach(&s)?}
        Pair(p)=>{book.check_thread(p.scope(),thread)?;return Ok(ResultWire::Pair(p))}
        Claim(r)=>{book.check_thread(&r.scope,thread)?;book.claim(&r,thread,now)?}
        Begin(r)=>{book.check_thread(&r.scope,thread)?;book.begin(&r,thread,now,native_callback_active)?}
        Decline(r)=>{book.check_thread(&r.scope,thread)?;book.decline(&r)?}
        Mark(r,e)=>{book.check_thread(&r.scope,thread)?;book.mark_effect(&r,e)?}
        Adopted(r,a)=>{book.check_thread(&r.scope,thread)?;book.adopted(&r,a)?}
        Finish(r,e,v)=>{book.check_thread(&r.scope,thread)?;book.finish(&r,e,v)?}
        AdoptAt(p)=>{book.check_thread(&p.scope,thread)?;book.adopt_at(&p)?}
        RetirePublication(p)=>{book.check_thread(&p.scope,thread)?;book.retire_publication(&p)?}
        RetireTransaction(r)=>{book.check_thread(&r.scope,thread)?;book.retire_transaction(&r)?}
        RetireAt(s,e)=>{book.check_thread(&s,thread)?;book.retire_at(&s,e)?}
        ProgrammaticWidthAt(..)|Detail(_)|Facet(_)|PagedFacet(_)=>return Err(crate::HOST_ERROR), // actual host routes before root Book
        #[cfg(all(windows,target_pointer_width="64"))]DetailTree(_)|DetailTreeV2(_)=>return Err(crate::HOST_ERROR),
        #[cfg(all(windows,target_pointer_width="64"))]D1(_)=>return Err(crate::HOST_ERROR),
    }
    Ok(ResultWire::Status)
}
type Address=(usize,usize);
fn range(p:usize,n:usize)->Result<Address,Code>{
    if p==0||n==0||n>isize::MAX as usize{return Err(crate::BAD_ARGUMENT)}
    Ok((p,p.checked_add(n).ok_or(crate::BAD_ARGUMENT)?))
}
fn overlap(a:Address,b:Address)->bool{a.0<b.1&&b.0<a.1}
/// Exact length-delimited owner-header exchange. Only reads have output/size
/// pointers. Registration/claim/publication/terminal calls are status-only.
pub(crate) unsafe fn exchange(host:*mut RuneHost,request:*const u8,request_len:u32,output:*mut u8,capacity:u32,required:*mut u32)->Code{
    use std::mem::{align_of,size_of};
    crate::call(||{
        let len=request_len as usize;let cap=capacity as usize;
        if len==0||len>crate::MAX_INPUT_BYTES||cap>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
        if host.is_null()||(host as usize)%align_of::<RuneHost>()!=0||output.is_null()!=(cap==0)||
            (!required.is_null()&&(required as usize)%align_of::<u32>()!=0){return Err(crate::BAD_ARGUMENT)}
        let mut ranges=vec![range(host as usize,size_of::<RuneHost>())?,range(request as usize,len)?];
        if !required.is_null(){ranges.push(range(required as usize,size_of::<u32>())?)}if cap!=0{ranges.push(range(output as usize,cap)?)}
        if ranges.iter().enumerate().any(|(i,a)|ranges[i+1..].iter().any(|b|overlap(*a,*b))){return Err(crate::BAD_ARGUMENT)}
        let r=parse(unsafe{std::slice::from_raw_parts(request,len)})?;let read=r.read_only();
        if read!=!required.is_null()||!read&&cap!=0{return Err(crate::BAD_ARGUMENT)}
        let h=unsafe{crate::host_ref(host)?};
        match h.owner_header_exchange(r)?{
            ResultWire::Read(b)=>{
                unsafe{required.write(b.len() as u32)};if cap==0{return Ok(())}
                if cap<b.len(){return Err(crate::BUFFER_SHORT)}
                unsafe{std::ptr::copy_nonoverlapping(b.as_ptr(),output,b.len())}Ok(())
            }
            ResultWire::Status=>Ok(()),
            _=>Err(crate::HOST_ERROR),
        }
    })
}
/// # Safety
/// Live host; readable request and distinct optional writable output/required
/// ranges valid for call; no concurrent destruction or foreign unwind.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_owner_table_header_v1(host:*mut RuneHost,request:*const u8,request_len:u32,output:*mut u8,capacity:u32,required:*mut u32)->Code{
    unsafe{exchange(host,request,request_len,output,capacity,required)}
}
