// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact detached owner-cell + header + UiNode publication. A future host
//! caller must borrow all three real live targets in one worker actor turn;
//! no ordinary owner-cell Patch/second publication is permitted.
use crate::{Code,INVALID_SCHEMA,STALE,UNKNOWN_CONTROL,UNSUPPORTED};
use crate::data_nav::owner::{self,Selection,Version};
use crate::model::UiNode;
use crate::owner_cell::{self,Capabilities,Page};
use crate::owner_cell_presentation::Presentation;
use crate::owner_cell_wire::{self,Patch};
use crate::owner_header::{self as header,BodyStamp,Pair};
use crate::owner_header_wire::PairRequest;
use std::sync::Arc;

/// No mutation if any body/header/node preparation fails. The returned version
/// is actual raw Book successor; caller invalidates geometry in the same worker
/// turn, then obtains fresh actual Drawn only after local controller adoption.
pub(crate) fn commit(
    cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,document_generation:u64,request:PairRequest,
)->Result<Version,Code>{
    let name=node.name.as_str();
    if node.kind!="table"||request.scope().instance.root!=name||!headers.manages(name){return Err(UNKNOWN_CONTROL)}
    commit_resolved(cells,headers,node,document_generation,request,|_,next|Ok(next))
}
/// Exact C1 worker seam. Only Registry supplies exact child scope,
/// canonical private raw Book and node; no root-name or authored JSON fallback.
pub(crate) fn commit_detail(cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,
    document_generation:u64,scope:&header::Scope,request:PairRequest)->Result<header::PublicationId,Code>{
    if node.kind!="table"||scope.instance.path.len()!=1||scope.instance.root==node.name||request.scope()!=scope||
        headers.scope().as_ref()!=Some(scope)||!matches!(&request,PairRequest::Install{..}){return Err(UNKNOWN_CONTROL)}
    commit_resolved(cells,headers,node,document_generation,request,|p,_|p.detail_publication_identity().ok_or(INVALID_SCHEMA))
}
enum ReceiptLane{Header(header::Receipt),#[cfg(any(test,all(windows,target_pointer_width="64")))]Body(header::body::BodyReceipt)}
struct PairInput{scope:header::Scope,expected:BodyStamp,old_header:Option<header::HeaderStamp>,body:Patch,projection:header::Header,receipt:Option<ReceiptLane>,profile:Option<header::body::BodyProjection>}
fn commit_resolved<T>(cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,document_generation:u64,request:PairRequest,
    result:impl FnOnce(&header::Prepared<'_>,Version)->Result<T,Code>)->Result<T,Code>{
    let (scope,expected,old_header,body,projection,receipt)=match request{
        PairRequest::Install{scope,expected,header,body}=>(scope,expected,None,body,header,None),
        PairRequest::Refresh{scope,expected,header,body}=>(scope,expected.body,Some(expected.header),body,header,None),
        PairRequest::Publish{receipt,header,body}=>(receipt.scope.clone(),receipt.expected.body,Some(receipt.expected.header),body,header,Some(ReceiptLane::Header(receipt))),
    };
    commit_input(cells,headers,node,document_generation,PairInput{scope,expected,old_header,body,projection,receipt,profile:None},result)
}
enum CandidateVersion{Next,#[cfg(any(test,all(windows,target_pointer_width="64")))]Current}
fn detached_body_node(node:&UiNode,expected:BodyStamp,view:&owner_cell::View,body:Patch,mode:CandidateVersion)->Result<(UiNode,Version),Code>{
    let prior=node.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0.clone();
    if prior.owner_version!=Some(expected.version)||prior.owner_cell.as_deref()!=Some(view)||prior.owner_cell_window.is_some(){return Err(STALE)}
    if prior.owner_cell_presentation.as_deref().is_some_and(|p|p.grid_chrome_preview().is_some()||p.has_header_filters()||p.icon_actions().next().is_some()||p.region_actions().next().is_some()){return Err(UNSUPPORTED)}
    let Patch::ReplaceData{expected:body_expected,source_epoch,snapshot,caps:Some(caps)}=body else{return Err(INVALID_SCHEMA)};
    if body_expected!=expected.version||source_epoch!=expected.source_epoch||caps!=Capabilities::default()||snapshot.active.is_some(){return Err(INVALID_SCHEMA)}
    // Existing strict owner Snapshot validation, no duplicate body schema.
    let owner=owner::Snapshot{columns:snapshot.columns,rows:snapshot.rows,selection:Selection::Clear,sort:snapshot.sort};
    let (mut candidate,next)=match mode{
        CandidateVersion::Next=>{let mut n=node.clone();let next=owner.replace(&mut n,expected.version)?;(n,next)},
        // Same-current proof deliberately does NOT create a successor, even
        // in the detached evidence. It cannot mutate the actual UiNode.
        #[cfg(any(test,all(windows,target_pointer_width="64")))]CandidateVersion::Current=>(owner.current_candidate(node,expected.version)?,expected.version),
    };
    let nav=candidate.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;
    let spec=Arc::make_mut(&mut nav.0);
    spec.owner_cell_presentation=snapshot.presentation.map(|p|Presentation::prepare(p,&spec.rows,&spec.columns,false,prior.owner_cell_presentation.as_deref())).transpose()?.map(Arc::new);
    if spec.owner_cell_presentation.as_deref().is_some_and(|p|p.grid_chrome_preview().is_some()||p.has_header_filters()||p.icon_actions().next().is_some()||p.region_actions().next().is_some()){return Err(UNSUPPORTED)}
    owner_cell_wire::check_readback_capacity(spec)?;Ok((candidate,next))
}
fn finish_detached_pair(candidate:&mut UiNode,scope:&header::Scope,projection:header::Header,actual:BodyStamp,view:owner_cell::View,profile:Option<header::body::BodyProjection>)->Result<Pair,Code>{
    let nav=candidate.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;let spec=Arc::make_mut(&mut nav.0);
    spec.owner_cell=Some(Arc::new(view));spec.owner_cell_window=None;
    let mut render=header::HeaderRender::new(scope.clone(),header::PairStamp{header:projection.stamp,body:actual},projection.clone());render.body_action_profile=profile.map(Arc::new);spec.owner_header=Some(Arc::new(render));
    // The prospective Nav and Book will share this identical Spec Arc.
    Ok(Pair{header:projection,body:actual,spec:nav.0.clone()})
}
fn commit_input<T>(cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,document_generation:u64,input:PairInput,
    result:impl FnOnce(&header::Prepared<'_>,Version)->Result<T,Code>)->Result<T,Code>{
    let name=node.name.as_str();let PairInput{scope,expected,old_header,body,projection,receipt,profile}=input;
    let live=cells.lease(name);headers.check_bound_native(&scope,live,document_generation)?;
    let view=cells.view(name)?;
    if BodyStamp::from(view.stamp)!=expected||cells.header_only(name)!=old_header.is_some()||!cells.window_source_certain(name){return Err(STALE)}
    #[cfg(any(test,all(windows,target_pointer_width="64")))]if profile.is_some(){if let Some(old)=old_header{
        headers.check_body_current_spec(&scope,header::PairStamp{header:old,body:expected},&node.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0,&view)?;
    }}
    let (mut candidate,next)=detached_body_node(node,expected,&view,body,CandidateVersion::Next)?;
    let spec=&candidate.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0;
    let page=Page::new(spec.rows.iter().map(|r|r.key.as_str()),spec.columns.iter().map(|c|c.key.as_str()))?;
    // No raw cell claim/busy; exact detached next view from existing Book.
    let raw=cells.prepare_header_page(name,view.stamp,page)?;
    if raw.view().stamp.version()!=next{return Err(STALE)}
    let actual=BodyStamp::from(raw.view().stamp);
    let pair=finish_detached_pair(&mut candidate,&scope,projection,actual,raw.view().clone(),profile)?;
    let new_nav=candidate.data_nav.take().ok_or(UNKNOWN_CONTROL)?;
    let prepared=match (receipt,old_header){
        (Some(ReceiptLane::Header(r)),Some(_))=>headers.prepare_pair(&r,pair)?,
        #[cfg(any(test,all(windows,target_pointer_width="64")))](Some(ReceiptLane::Body(r)),Some(_))=>headers.prepare_body_pair(&r,pair,live,document_generation)?,
        (None,Some(old))=>headers.prepare_refresh(&scope,header::PairStamp{header:old,body:expected},pair)?,
        (None,None)=>headers.prepare_install(&scope,expected,pair)?,
        _=>return Err(INVALID_SCHEMA),
    };
    let actual=result(&prepared,next)?;
    // No lookup, allocation, callback, validation or fallible call after this
    // first mutation. All three live targets were exclusively borrowed above.
    raw.commit();prepared.commit();node.data_nav=Some(new_nav);Ok(actual)
}
/// Held D1 actual-worker typed request. There is no public wire parser or
/// live/FFI activation until the common portable contract is reviewed.
#[cfg(any(test,all(windows,target_pointer_width="64")))]
pub(crate) enum D1PairRequest{
    Install{scope:header::Scope,expected:BodyStamp,header:header::Header,profile:header::body::BodyProjection,body:Patch},
    Refresh{scope:header::Scope,expected:header::PairStamp,header:header::Header,profile:header::body::BodyProjection,body:Patch},
    PublishHeader{receipt:header::Receipt,header:header::Header,profile:header::body::BodyProjection,body:Patch},
    PublishBody{receipt:header::body::BodyReceipt,header:header::Header,profile:header::body::BodyProjection,body:Patch},
}
#[cfg(any(test,all(windows,target_pointer_width="64")))]
impl D1PairRequest{
    pub(crate) fn scope(&self)->&header::Scope{match self{Self::Install{scope,..}|Self::Refresh{scope,..}=>scope,Self::PublishHeader{receipt,..}=>&receipt.scope,Self::PublishBody{receipt,..}=>&receipt.scope}}
}
#[cfg(any(test,all(windows,target_pointer_width="64")))]
pub(crate) fn commit_d1(cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,document_generation:u64,request:D1PairRequest)->Result<Version,Code>{
    let s=request.scope();if node.kind!="table"||!s.valid()||!s.instance.path.is_empty()||s.instance.root!=node.name||!headers.manages(&node.name){return Err(UNKNOWN_CONTROL)}
    let (scope,expected,old_header,body,projection,profile,receipt)=match request{
        D1PairRequest::Install{scope,expected,header,profile,body}=>(scope,expected,None,body,header,profile,None),
        D1PairRequest::Refresh{scope,expected,header,profile,body}=>(scope,expected.body,Some(expected.header),body,header,profile,None),
        D1PairRequest::PublishHeader{receipt,header,profile,body}=>(receipt.scope.clone(),receipt.expected.body,Some(receipt.expected.header),body,header,profile,Some(ReceiptLane::Header(receipt))),
        D1PairRequest::PublishBody{receipt,header,profile,body}=>(receipt.scope.clone(),receipt.expected.body,Some(receipt.expected.header),body,header,profile,Some(ReceiptLane::Body(receipt))),
    };
    commit_input(cells,headers,node,document_generation,PairInput{scope,expected,old_header,body,projection,receipt,profile:Some(profile)},|_,next|Ok(next))
}
/// Actual worker full-current readback: positive raw/body/node/current pair
/// proof, strict detached evidence at the SAME stamp, no mutation to live
/// raw cell Book or UiNode. Only the already marked body receipt terminal
/// changes, after exact full equality and native attachment/tree proof.
#[cfg(any(test,all(windows,target_pointer_width="64")))]
pub(crate) fn complete_d1_current(cells:&owner_cell::Book,headers:&mut header::Book,node:&UiNode,doc:u64,request:header::body::CompleteBodyCurrent)->Result<header::body::CompletedBodyCurrent,Code>{
    request.validate_shape()?;let header::body::CompleteBodyCurrent{op:_,receipt,effect,header:projection,body_action_profile,body}=request;
    let scope=&receipt.scope;let name=node.name.as_str();if node.kind!="table"||scope.instance.root!=name||!scope.instance.path.is_empty()||!headers.manages(name){return Err(UNKNOWN_CONTROL)}
    let live=cells.lease(name);headers.check_bound_native(scope,live,doc)?;let view=cells.view(name)?;
    if BodyStamp::from(view.stamp)!=receipt.expected.body||!cells.header_only(name)||!cells.window_source_certain(name){return Err(STALE)}
    headers.check_body_current_spec(scope,receipt.expected,&node.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0,&view)?;
    let (mut candidate,version)=detached_body_node(node,receipt.expected.body,&view,body,CandidateVersion::Current)?;
    if version!=receipt.expected.body.version{return Err(STALE)}
    let evidence=finish_detached_pair(&mut candidate,scope,projection,receipt.expected.body,view,Some(body_action_profile))?;
    headers.complete_body_current(&receipt,&evidence,effect,live,doc)
}

#[cfg(all(windows,target_pointer_width="64"))]
#[path="owner_header_worker_c2_leaf.rs"]
pub(crate) mod c2_leaf_pair;
