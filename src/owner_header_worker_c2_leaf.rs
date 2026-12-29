// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actor-only exact private Pair worker; no independent root/raw dispatch
//! or owner source Apply. All pair publication requires actor-issued permit.
use super::*;
use crate::owner_header::detail_tree_model::actor::leaf_private_worker::WorkerPermit;
use crate::owner_header::{Header,PublicationId};
use crate::owner_cell_wire::Snapshot;

// Same-current proof: build actual detached evidence without advancing raw
// or Book/UiNode. Actor compares complete canonical before/current.
pub(crate) fn same_current(
    cells:&owner_cell::Book,headers:&header::Book,node:&UiNode,
    document:u64,permit:&WorkerPermit,projection:Header,snapshot:Snapshot,
)->Result<Pair,Code>{
    permit.check_private(headers,cells,node,document)?;
    let scope=permit.private_scope();let expected=permit.expected();let view=cells.view(&node.name)?;
    let live=cells.lease(&node.name);headers.check_bound_native(scope,live,document)?;
    let patch=Patch::ReplaceData{expected:expected.body.version,source_epoch:expected.body.source_epoch,
        snapshot,caps:Some(Capabilities::default())};
    let(mut candidate,version)=detached_body_node(node,expected.body,&view,patch,CandidateVersion::Current)?;
    if version!=expected.body.version{return Err(STALE)}
    finish_detached_pair(&mut candidate,scope,projection,expected.body,view,None)
}

// All fallible private candidate checks and new metadata allocations happen
// before raw/Book/Nav commit. Metadata and PublicationId then move into
// pre-borrowed slots with no fallible work after first actual mutation.
pub(crate) fn refresh_atomic<T>(
    cells:&mut owner_cell::Book,headers:&mut header::Book,node:&mut UiNode,
    document:u64,permit:&WorkerPermit,projection:Header,snapshot:Snapshot,
    internal_publication:&mut Option<PublicationId>,staged:&mut Option<T>,
    prepare_metadata:impl FnOnce(&Pair,&PublicationId)->Result<T,Code>,
)->Result<(),Code>{
    if staged.is_some()||internal_publication.as_ref()!=Some(permit.private_publication()){return Err(crate::BUSY)}
    permit.check_private(headers,cells,node,document)?;
    let scope=permit.private_scope();let expected=permit.expected();let live=cells.lease(&node.name);
    headers.check_bound_native(scope,live,document)?;
    let view=cells.view(&node.name)?;
    let patch=Patch::ReplaceData{expected:expected.body.version,source_epoch:expected.body.source_epoch,
        snapshot,caps:Some(Capabilities::default())};
    let(mut candidate,next)=detached_body_node(node,expected.body,&view,patch,CandidateVersion::Next)?;
    let spec=&candidate.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0;
    let page=Page::new(spec.rows.iter().map(|r|r.key.as_str()),spec.columns.iter().map(|c|c.key.as_str()))?;
    let raw=cells.prepare_header_page(&node.name,view.stamp,page)?;
    if raw.view().stamp.version()!=next{return Err(STALE)}
    let actual=BodyStamp::from(raw.view().stamp);
    let pair=finish_detached_pair(&mut candidate,scope,projection,actual,raw.view().clone(),None)?;
    // Real candidate Pair uses the identical prospective Nav Spec Arc.
    let inspect=pair.clone();
    let nav=candidate.data_nav.take().ok_or(UNKNOWN_CONTROL)?;
    let prepared=headers.prepare_refresh(scope,expected,pair)?;
    let id=prepared.detail_publication_identity().ok_or(INVALID_SCHEMA)?;
    if id.scope!=*scope||id.actual!=inspect.stamp()||id.prior.header!=Some(expected.header)||id.prior.body!=expected.body{return Err(STALE)}
    let metadata=prepare_metadata(&inspect,&id)?;
    // No allocation, lookup, validation or callback after this point.
    raw.commit();prepared.commit();node.data_nav=Some(nav);*internal_publication=Some(id);*staged=Some(metadata);Ok(())
}
