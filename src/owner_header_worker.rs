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
fn commit_resolved<T>(cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,document_generation:u64,request:PairRequest,
    result:impl FnOnce(&header::Prepared<'_>,Version)->Result<T,Code>)->Result<T,Code>{
    let name=node.name.as_str();
    let (scope,expected,old_header,body,projection,receipt)=match request{
        PairRequest::Install{scope,expected,header,body}=>(scope,expected,None,body,header,None),
        PairRequest::Refresh{scope,expected,header,body}=>(scope,expected.body,Some(expected.header),body,header,None),
        PairRequest::Publish{receipt,header,body}=>(receipt.scope.clone(),receipt.expected.body,Some(receipt.expected.header),body,header,Some(receipt)),
    };
    headers.check_bound_native(&scope,cells.lease(name),document_generation)?;
    let view=cells.view(name)?;
    if BodyStamp::from(view.stamp)!=expected||cells.header_only(name)!=old_header.is_some()||!cells.window_source_certain(name){return Err(STALE)}
    let prior=node.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0.clone();
    if prior.owner_version!=Some(expected.version)||prior.owner_cell.as_deref()!=Some(&view)||prior.owner_cell_window.is_some(){return Err(STALE)}
    if prior.owner_cell_presentation.as_deref().is_some_and(|p|p.grid_chrome_preview().is_some()||p.has_header_filters()||p.icon_actions().next().is_some()||p.region_actions().next().is_some()){return Err(UNSUPPORTED)}
    let Patch::ReplaceData{expected:body_expected,source_epoch,snapshot,caps:Some(caps)}=body else{return Err(INVALID_SCHEMA)};
    if body_expected!=expected.version||source_epoch!=expected.source_epoch||caps!=Capabilities::default()||snapshot.active.is_some(){return Err(INVALID_SCHEMA)}
    // Existing strict owner Snapshot validation, no duplicate body schema.
    let mut candidate=node.clone();
    let next=owner::Snapshot{columns:snapshot.columns,rows:snapshot.rows,selection:Selection::Clear,sort:snapshot.sort}.replace(&mut candidate,expected.version)?;
    let nav=candidate.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?;
    let spec=Arc::make_mut(&mut nav.0);
    spec.owner_cell_presentation=snapshot.presentation.map(|p|Presentation::prepare(p,&spec.rows,&spec.columns,false,prior.owner_cell_presentation.as_deref())).transpose()?.map(Arc::new);
    if spec.owner_cell_presentation.as_deref().is_some_and(|p|p.grid_chrome_preview().is_some()||p.has_header_filters()||p.icon_actions().next().is_some()||p.region_actions().next().is_some()){return Err(UNSUPPORTED)}
    owner_cell_wire::check_readback_capacity(spec)?;
    let page=Page::new(spec.rows.iter().map(|r|r.key.as_str()),spec.columns.iter().map(|c|c.key.as_str()))?;

    // No raw cell claim/busy; exact detached next view from existing Book.
    let raw=cells.prepare_header_page(name,view.stamp,page)?;
    if raw.view().stamp.version()!=next{return Err(STALE)}
    let actual=BodyStamp::from(raw.view().stamp);
    spec.owner_cell=Some(Arc::new(raw.view().clone()));
    spec.owner_cell_window=None;
    spec.owner_header=Some(Arc::new(header::HeaderRender::new(scope.clone(),header::PairStamp{header:projection.stamp,body:actual},projection.clone())));
    // New Nav and Header Pair use the identical immutable Spec Arc, so there
    // is no secondary independently updated or renderer-reconstructed body.
    let new_nav=candidate.data_nav.take().ok_or(UNKNOWN_CONTROL)?;
    let pair=Pair{header:projection,body:actual,spec:new_nav.0.clone()};
    let prepared=match (receipt,old_header){
        (Some(r),Some(_))=>headers.prepare_pair(&r,pair)?,
        (None,Some(old))=>headers.prepare_refresh(&scope,header::PairStamp{header:old,body:expected},pair)?,
        (None,None)=>headers.prepare_install(&scope,expected,pair)?,
        _=>return Err(INVALID_SCHEMA),
    };
    let actual=result(&prepared,next)?;
    // No lookup, allocation, callback, validation or fallible call after this
    // first mutation. All three live targets were exclusively borrowed above.
    raw.commit();prepared.commit();node.data_nav=Some(new_nav);
    Ok(actual)
}
