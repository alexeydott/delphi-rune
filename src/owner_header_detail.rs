// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! One opt-in root + one actual read-only detail branch, no existing root
//! Instance::validate() relaxation or child business writer.
use super::{BodyStamp,Book,Entry,Header,HeaderRender,Instance,Occurrence,Pair,PairStamp,PublicationId,PublicationKind,Read,Scope};
#[cfg(test)]use super::CommitRecord;
use serde::{Deserialize,Serialize};
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED,owner_cell::{NativeLease,valid_key}};
use std::{collections::HashSet,sync::{Arc,Weak}};
use crate::{data_nav::Spec,UiNode};

const MAX_RELATIONS:usize=4096;

/// Owner-declared relation for one exact, currently displayed master occurrence.
/// Stable wire keys are compared as opaque case-sensitive strings, never joined,
/// coerced to numbers or derived from captions/row order/business record keys.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Relation{pub occurrence:String,pub slot:String,pub revision:u64}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct LoadToken{#[serde(deserialize_with="super::named")]parent:Scope,#[serde(deserialize_with="super::named")]parent_pair:PairStamp,
    #[serde(deserialize_with="super::named")]instance:Instance,relation_revision:u64,registry_incarnation:u64,nonce:u64}
pub(crate) fn decode_relations<'de,D:serde::Deserializer<'de>>(d:D)->Result<Vec<Relation>,D::Error>{super::bounded_named::<D,Relation,MAX_RELATIONS>(d)}
/// First public child is passive. Committed sort/filter summaries remain
/// visible, but no selectable owner mutation rights are advertised.
pub(crate) fn passive_header(h:&Header)->bool{
    h.inline_filter_profile.is_none()&&h.presets.is_empty()&&h.allow_multi_sort==(h.sort.len()>1)&&
        h.columns.iter().all(|c|!c.eligible&&!c.visibility&&!c.movable&&!c.sort&&c.resize.is_none())
}
pub(crate) fn valid_relations(rels:&[Relation])->bool{
    if rels.len()>MAX_RELATIONS{return false}
    let mut seen=HashSet::new();rels.iter().all(|r|valid_key(&r.occurrence)&&valid_key(&r.slot)&&r.revision!=0&&seen.insert(r.occurrence.as_str()))
}
impl LoadToken{
    #[cfg(test)]
    pub(crate) fn instance(&self)->&Instance{&self.instance}
    pub(crate) fn parent(&self)->&Scope{&self.parent}
    pub(crate) fn valid(&self)->bool{
        self.parent.valid()&&self.parent_pair.valid()&&self.parent_pair.body.source_epoch==self.parent.owner_incarnation&&
        self.instance.root==self.parent.instance.root&&self.instance.path.len()==1&&valid_key(&self.instance.path[0].master_occurrence)&&valid_key(&self.instance.path[0].relation)&&
        [self.relation_revision,self.registry_incarnation,self.nonce].iter().all(|&n|n!=0)
    }
    pub(crate) fn child_scope(&self,s:&Scope)->bool{
        self.valid()&&child_scope_valid(s)&&s.instance==self.instance&&s.attachment==self.parent.attachment&&s.document_generation==self.parent.document_generation
    }
    pub(crate) fn child_publication(&self,p:&PublicationId)->bool{
        self.child_scope(&p.scope)&&p.serial!=0&&p.kind==PublicationKind::Install&&p.prior.header.is_none()&&p.prior.body.valid()&&p.actual.valid()&&
        p.actual.body.source_epoch==p.scope.owner_incarnation&&p.actual.body.successor(p.prior.body)
    }
}
/// Immutable catalogue projection of actual worker state. One chevron per
/// declared real occurrence; no source Spec mutation or authored identity.
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) enum DetailIntentKind{Expand,Cancel(LoadToken),Collapse{token:LoadToken,publication:PublicationId}}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct DetailIntent{pub incarnation:u64,pub relation:Relation,pub kind:DetailIntentKind}
#[derive(Clone,Debug)]
pub(crate) struct DetailCatalogue{
    pub scope:Scope,pub pair:PairStamp,pub incarnation:u64,render_identity:Weak<HeaderRender>,relations:Arc<Vec<Relation>>,
    pending:Option<LoadToken>,mounted:Option<LoadToken>,adopted:Option<PublicationId>,terminal_debt:bool,
}
impl DetailCatalogue{
    pub(crate) fn matches_spec(&self,spec:&Spec)->bool{
        self.render_identity.upgrade().is_some_and(|current|spec.owner_header.as_ref().is_some_and(|h|Arc::ptr_eq(&current,h)&&h.scope==self.scope&&h.pair==self.pair))&&spec_body_matches(spec,self.pair.body)
    }
    pub(crate) fn busy(&self)->bool{self.pending.is_some()||self.mounted.is_some()||self.terminal_debt}
    pub(crate) fn relation(&self,row:&str)->Option<&Relation>{self.relations.iter().find(|r|r.occurrence==row)}
    pub(crate) fn intent(&self,row:&str)->Option<DetailIntent>{
        if self.terminal_debt{return None}
        let relation=self.relation(row)?.clone();
        let kind=if let Some(t)=&self.pending{
            if t.instance.path[0].master_occurrence!=row{return None}DetailIntentKind::Cancel(t.clone())
        }else if let Some(t)=&self.mounted{
            if t.instance.path[0].master_occurrence!=row{return None}
            DetailIntentKind::Collapse{token:t.clone(),publication:self.adopted.clone()?}
        }else{DetailIntentKind::Expand};
        Some(DetailIntent{incarnation:self.incarnation,relation,kind})
    }
    pub(crate) fn expanded(&self,row:&str)->bool{self.mounted.as_ref().is_some_and(|t|t.instance.path[0].master_occurrence==row)&&self.adopted.is_some()}
    pub(crate) fn loading(&self,row:&str)->bool{self.pending.as_ref().or(self.mounted.as_ref().filter(|_|self.adopted.is_none())).is_some_and(|t|t.instance.path[0].master_occurrence==row)}
}
/// Render-only immutable mounted detail. No authority to mint input; dropping
/// the registry mount lifetime permanently invalidates retained visual copies.
#[derive(Clone,Debug)]
pub(crate) struct DetailView{
    parent:Scope,parent_pair:PairStamp,parent_render:Weak<HeaderRender>,scope:Scope,child_pair:PairStamp,
    occurrence:String,node:Arc<UiNode>,life:Weak<()>,
}
impl DetailView{
    pub(crate) fn parent(&self)->&Scope{&self.parent}
    pub(crate) fn scope(&self)->&Scope{&self.scope}
    pub(crate) fn occurrence(&self)->&str{&self.occurrence}
    pub(crate) fn node(&self)->&UiNode{&self.node}
    pub(crate) fn matches_parent(&self,spec:&Arc<Spec>)->bool{
        self.life.upgrade().is_some()&&self.parent_render.upgrade().is_some_and(|p|spec.owner_header.as_ref().is_some_and(|h|Arc::ptr_eq(&p,h)&&h.scope==self.parent&&h.pair==self.parent_pair))&&
            spec_body_matches(spec,self.parent_pair.body)&&spec.rows.iter().any(|r|r.key==self.occurrence)
    }
    pub(crate) fn matches_child(&self,node:&UiNode,spec:&Arc<Spec>)->bool{
        self.life.upgrade().is_some()&&node.name==self.node.name&&self.node.data_nav.as_ref().is_some_and(|n|Arc::ptr_eq(&n.0,spec))&&
            spec.owner_header.as_ref().is_some_and(|h|h.scope==self.scope&&h.pair==self.child_pair)
    }
}

// Native geometry/focus changes replace the transient raw view in Spec,
// not its immutable source HeaderRender. BodyStamp excludes those native
// epochs and still binds the authoritative owner version/data/source.
fn spec_body_matches(spec:&Spec,body:BodyStamp)->bool{
    spec.owner_version==Some(body.version)&&spec.owner_cell.as_ref().is_some_and(|v|BodyStamp::from(v.stamp)==body)
}

// Logical scope validation is deliberately independent of the old root-only
// wire verifier. One child can share the native HWND/attachment with master.
pub(super) fn child_scope_valid(s:&Scope)->bool{
    let i=&s.instance;
    valid_key(&i.root)&&i.path.len()==1&&valid_key(&i.path[0].master_occurrence)&&valid_key(&i.path[0].relation)&&
        [s.lease,s.owner_incarnation,s.attachment,s.document_generation].iter().all(|&v|v!=0)
}

/// Actual root Book remains owner of the master. The child ledger reuses the
/// existing Book/Entry and Pair validators (not a second business dispatcher).
/// Separate internal Book serials are disambiguated by full Scope; the child
/// book is retained across collapses so its lease/transaction serials never reset.
/// At most one load or mount; two complete 16MiB read ceilings bound the slice.
pub(crate) struct Registry{
    parent:Scope,parent_pair:PairStamp,render_identity:Weak<HeaderRender>,relations:Arc<Vec<Relation>>,incarnation:u64,nonce:u64,pending:Option<LoadToken>,
    child:Book,mount:Option<LoadToken>,render_life:Option<Arc<()>>,
}
pub(crate) struct IdleBodyPermit<'a>{registry:&'a Registry}
impl IdleBodyPermit<'_>{
    // Borrowed root authority for D1 and paged, not a caller boolean or
    // wire token. Registry cannot mutate between proof and synchronous use.
    pub(crate) fn matches(&self,root:&Book,scope:&Scope,pair:PairStamp,id:u64)->bool{
        let r=self.registry;r.incarnation==id&&r.parent==*scope&&r.parent_pair==pair&&r.can_parent_change()&&
            r.active(root).is_ok()&&Registry::parent_entry(root,scope,pair).is_ok()
    }
}
impl Registry{
    #[cfg(any(test,all(windows,target_pointer_width="64")))]pub(crate) fn idle_body_permit(&self,root:&Book,scope:&Scope,pair:PairStamp)->Result<IdleBodyPermit<'_>,Code>{
        self.active(root)?;if !self.can_parent_change(){return Err(BUSY)}
        if self.parent!=*scope||self.parent_pair!=pair{return Err(STALE)}Self::parent_entry(root,scope,pair)?;
        Ok(IdleBodyPermit{registry:self})
    }
    fn parent_entry<'a>(root:&'a Book,scope:&Scope,stamp:PairStamp)->Result<&'a Entry,Code>{
        scope.instance.validate()?;
        let e=root.entry(scope)?;
        if e.retired||e.source_uncertain||e.pair.as_ref().map(Pair::stamp)!=Some(stamp){return Err(STALE)}
        // Strict C1 global coordinator: no parent claim/publication/ACK debt
        // overlaps detail load or mount. Query-only callers make no changes.
        if e.held()||e.unacknowledged()!=0{return Err(BUSY)}
        Ok(e)
    }
    fn check_relations(e:&Entry,rels:&[Relation])->Result<(),Code>{
        if rels.len()>MAX_RELATIONS{return Err(OUT_OF_RANGE)}
        if !valid_relations(rels){return Err(INVALID_SCHEMA)}
        let pair=e.pair.as_ref().ok_or(STALE)?;
        let rows:HashSet<_>=pair.spec.rows.iter().map(|r|r.key.as_str()).collect();
        if rels.iter().any(|r|!rows.contains(r.occurrence.as_str())){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    pub(crate) fn new(root:&mut Book,parent:Scope,parent_pair:PairStamp,relations:Vec<Relation>)->Result<Self,Code>{
        if root.detail_registry.is_some(){return Err(BUSY)}
        let e=Self::parent_entry(root,&parent,parent_pair)?;
        Self::check_relations(e,&relations)?;
        let render_identity=Arc::downgrade(e.pair.as_ref().and_then(|p|p.spec.owner_header.as_ref()).ok_or(STALE)?);
        let incarnation=root.next()?;
        let registry=Self{parent,parent_pair,render_identity,relations:Arc::new(relations),incarnation,nonce:0,pending:None,child:Book::default(),mount:None,render_life:None};
        // Authoritative parent Book lifetime, not time/random/local nonce.
        root.serial=incarnation;root.detail_registry=Some(incarnation);Ok(registry)
    }
    pub(crate) fn active(&self,root:&Book)->Result<(),Code>{
        if root.detail_registry!=Some(self.incarnation){return Err(STALE)}
        root.entry(&self.parent)?;Ok(())
    }
    /// Replacement is explicit and only after exact empty branch. A dropped
    /// or lost registry does not silently clear authority or cleanup debt.
    pub(crate) fn release(&self,root:&mut Book)->Result<(),Code>{
        self.active(root)?;if !self.can_parent_change(){return Err(BUSY)}
        root.detail_registry=None;Ok(())
    }
    pub(crate) fn parent_scope(&self)->&Scope{&self.parent}
    pub(crate) fn parent_stamp(&self)->PairStamp{self.parent_pair}
    pub(crate) fn catalogue(&self,publication:Option<&PublicationId>,terminal_debt:bool)->DetailCatalogue{
        DetailCatalogue{scope:self.parent.clone(),pair:self.parent_pair,incarnation:self.incarnation,render_identity:self.render_identity.clone(),relations:self.relations.clone(),
            pending:self.pending.clone(),mounted:self.mount.clone(),adopted:if self.render_life.is_some(){publication.cloned()}else{None},terminal_debt}
    }
    pub(crate) fn incarnation(&self)->u64{self.incarnation}
    pub(crate) fn pending_token(&self)->Option<&LoadToken>{self.pending.as_ref()}
    pub(crate) fn mounted_token(&self)->Option<&LoadToken>{self.mount.as_ref()}
    pub(crate) fn child_read(&self)->Option<Read<'_>>{
        let e=self.child.root.as_ref()?;
        Some(Read{scope:&e.scope,actual:e.pair.as_ref().map(Pair::stamp),body:e.body,body_value:e.pair.as_ref().map(super::body_value),
            header:e.pair.as_ref().map(|p|&p.header),transaction:e.transaction.as_ref(),publication:e.publication.as_ref(),body_action_profile:None,
            source_uncertain:e.source_uncertain,retired:e.retired,presented:false,enabled:false})
    }
    /// Pure gate before parent mutation, layout removal, or actual close.
    /// A pending read must be canceled explicitly; a mounted child must retire.
    pub(crate) fn can_parent_change(&self)->bool{self.pending.is_none()&&self.mount.is_none()&&!self.child.has_mode()}
    pub(crate) fn rebind_parent(&mut self,root:&Book,actual:PairStamp,relations:Vec<Relation>)->Result<(),Code>{
        self.active(root)?;if !self.can_parent_change(){return Err(BUSY)}
        let e=Self::parent_entry(root,&self.parent,actual)?;
        Self::check_relations(e,&relations)?;
        let render_identity=Arc::downgrade(e.pair.as_ref().and_then(|p|p.spec.owner_header.as_ref()).ok_or(STALE)?);
        self.parent_pair=actual;self.render_identity=render_identity;self.relations=Arc::new(relations);Ok(())
    }
    /// One posted read-only owner request; no source Apply, no internal retry.
    pub(crate) fn request(&mut self,root:&Book,occurrence:&str,slot:&str)->Result<LoadToken,Code>{
        self.active(root)?;if !self.can_parent_change(){return Err(BUSY)}
        Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let r=self.relations.iter().find(|r|r.occurrence==occurrence&&r.slot==slot).ok_or(UNSUPPORTED)?;
        let nonce=self.nonce.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let instance=Instance{root:self.parent.instance.root.clone(),path:vec![Occurrence{master_occurrence:r.occurrence.clone(),relation:r.slot.clone()}]};
        let token=LoadToken{parent:self.parent.clone(),parent_pair:self.parent_pair,instance,relation_revision:r.revision,registry_incarnation:self.incarnation,nonce};
        self.nonce=nonce;self.pending=Some(token.clone());Ok(token)
    }
    /// Exact cancellation/error before mount; a late response cannot install.
    pub(crate) fn cancel(&mut self,t:&LoadToken)->Result<(),Code>{
        if self.pending.as_ref()!=Some(t){return Err(STALE)}self.pending=None;Ok(())
    }
    /// Internal reservation after the exact successful lazy response. The
    /// actual native attachment may be shared with parent; source incarnation
    /// is fresh for each child mount, and the child Book lease increases.
    pub(crate) fn mount(&mut self,root:&mut Book,t:&LoadToken,body:BodyStamp,lease:NativeLease)->Result<Scope,Code>{
        self.active(root)?;
        if self.pending.as_ref()!=Some(t)||self.mount.is_some()||self.child.has_mode(){return Err(STALE)}
        let e=Self::parent_entry(root,&self.parent,self.parent_pair)?;
        if t.parent!=self.parent||t.parent_pair!=self.parent_pair||t.registry_incarnation!=self.incarnation||t.nonce!=self.nonce||t.instance.root!=self.parent.instance.root||t.instance.path.len()!=1||
            !self.relations.iter().any(|r|r.occurrence==t.instance.path[0].master_occurrence&&r.slot==t.instance.path[0].relation&&r.revision==t.relation_revision)||
            !body.valid()||body.source_epoch<=root.detail_child_incarnation||lease.session!=e.session||lease.thread!=e.thread||
            lease.attachment!=self.parent.attachment||lease.scope_epoch!=e.native_scope_epoch{return Err(STALE)}
        // Parent lifetime owns every child lease, so release/recreation cannot
        // reuse a mount lease even if several child transactions advanced it.
        let next=root.serial.max(self.child.serial).checked_add(1).ok_or(OUT_OF_RANGE)?;
        let scope=Scope{instance:t.instance.clone(),lease:next,owner_incarnation:body.source_epoch,
            attachment:lease.attachment,document_generation:self.parent.document_generation};
        if !child_scope_valid(&scope){return Err(INVALID_SCHEMA)}
        self.child.attach_prevalidated(scope.clone(),body,lease);
        root.serial=next;root.detail_child_incarnation=body.source_epoch;self.mount=self.pending.take();Ok(scope)
    }
    /// Only a genuinely prepared detached child pair can enter the Book. The
    /// later real worker must prepare raw child Book + actual UiNode in the
    /// same actor turn; this detached foundation does not claim that transport.
    #[cfg(test)]pub(crate) fn install(&mut self,root:&Book,t:&LoadToken,scope:&Scope,pair:Pair)->Result<PublicationId,Code>{
        self.active(root)?;
        if self.mount.as_ref()!=Some(t)||scope.instance!=t.instance{return Err(STALE)}
        Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let e=self.child.entry(scope)?;
        let prior=e.body;
        if e.pair.is_some(){return Err(BUSY)}
        // Same existing preparation now reserves maximum escaped occurrence
        // + relation keys for every actual child pair, before any mutation.
        let prepared=self.child.prepare_install(scope,prior,pair)?;
        let id=match &prepared.record{CommitRecord::Publication(p)=>p.identity.clone(),CommitRecord::Transaction(_)|CommitRecord::Body(_)=>unreachable!("install record")};
        prepared.commit();Ok(id)
    }
    /// Actual C1 worker preparation, not detached Pair retargeting. Private
    /// raw node and cell book are created by the explicit host lane only.
    pub(crate) fn install_actual(&mut self,root:&Book,t:&LoadToken,scope:&Scope,raw:&mut crate::owner_cell::Book,node:&mut UiNode,
        document_generation:u64,header:Header,snapshot:crate::owner_cell_wire::Snapshot)->Result<PublicationId,Code>{
        self.active(root)?;
        if self.mount.as_ref()!=Some(t)||scope.instance!=t.instance{return Err(STALE)}
        Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let e=self.child.entry(scope)?;let prior=e.body;if e.pair.is_some(){return Err(BUSY)}
        let body=crate::owner_cell_wire::Patch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,snapshot,caps:Some(crate::owner_cell::Capabilities::default())};
        crate::owner_header_worker::commit_detail(raw,&mut self.child,node,document_generation,scope,
            crate::owner_header_wire::PairRequest::Install{scope:scope.clone(),expected:prior,header,body})
    }
    #[cfg(test)]pub(crate) fn adopt(&mut self,root:&Book,t:&LoadToken,id:&PublicationId)->Result<(),Code>{
        self.active(root)?;
        if self.mount.as_ref()!=Some(t)||id.scope.instance!=t.instance{return Err(STALE)}
        Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let life=Arc::new(());self.child.adopt_at(id)?;self.render_life=Some(life);Ok(())
    }
    /// Exact canonical parent publication, independent of native-only Spec
    /// COW. Worker also compares the real current parent raw Book view.
    pub(crate) fn parent_render<'a>(&self,root:&Book,spec:&'a Arc<Spec>)->Result<&'a Arc<HeaderRender>,Code>{
        self.active(root)?;let e=Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let paired=e.pair.as_ref().ok_or(STALE)?.spec.owner_header.as_ref().ok_or(STALE)?;
        let current=spec.owner_header.as_ref().ok_or(STALE)?;
        if !Arc::ptr_eq(paired,current)||current.scope!=self.parent||current.pair!=self.parent_pair||!spec_body_matches(spec,self.parent_pair.body){return Err(STALE)}
        Ok(current)
    }
    /// Actual worker adoption prepares the canonical render Arc and exact live
    /// parent identity before changing publication phase. After adopt succeeds
    /// only infallible registry/node assignments remain in the actor turn.
    pub(crate) fn adopt_actual_view(&mut self,root:&Book,t:&LoadToken,id:&PublicationId,parent_spec:&Arc<Spec>,node:&UiNode)->Result<Arc<DetailView>,Code>{
        self.active(root)?;
        if self.mount.as_ref()!=Some(t)||id.scope.instance!=t.instance{return Err(STALE)}
        let parent_render=self.parent_render(root,parent_spec)?;
        let e=self.child.entry(&id.scope)?;let pair=e.pair.as_ref().ok_or(STALE)?;
        if !parent_spec.rows.iter().any(|r|r.key==t.instance.path[0].master_occurrence)||e.retired||e.source_uncertain||e.unacknowledged()!=0||
            e.publication.as_ref().is_none_or(|p|p.identity!=*id||p.phase!=super::PublicationPhase::PendingAdoption)||pair.stamp()!=id.actual||
            node.kind!="table"||!node.visible||!node.enabled||node.name==self.parent.instance.root||!valid_key(&node.name)||!node.children.is_empty()||
            node.data_nav.as_ref().is_none_or(|n|!Arc::ptr_eq(&n.0,&pair.spec)){return Err(STALE)}
        let life=Arc::new(());let view=Arc::new(DetailView{parent:self.parent.clone(),parent_pair:self.parent_pair,parent_render:Arc::downgrade(parent_render),scope:id.scope.clone(),
            child_pair:pair.stamp(),occurrence:t.instance.path[0].master_occurrence.clone(),node:Arc::new(node.clone()),life:Arc::downgrade(&life)});
        self.child.adopt_at(id)?;self.render_life=Some(life);Ok(view)
    }
    /// The parent and child actual Pair Arcs are untouched. The helper may
    /// project a canonical child node only after exact same-mount adoption.
    #[cfg(test)]pub(crate) fn render_view(&self,root:&Book,scope:&Scope,node:&UiNode)->Result<DetailView,Code>{
        self.active(root)?;let parent=Self::parent_entry(root,&self.parent,self.parent_pair)?;
        let parent_pair=parent.pair.as_ref().ok_or(STALE)?;
        let parent_render=self.parent_render(root,&parent_pair.spec)?;
        let t=self.mount.as_ref().ok_or(STALE)?;let e=self.child.entry(scope)?;let pair=e.pair.as_ref().ok_or(STALE)?;
        if scope.instance!=t.instance||e.retired||e.source_uncertain||e.held()||e.unacknowledged()!=0||
            e.publication.as_ref().is_none_or(|p|p.phase!=super::PublicationPhase::Adopted)||
            node.kind!="table"||!node.visible||!node.enabled||node.name==self.parent.instance.root||!valid_key(&node.name)||!node.children.is_empty()||
            node.data_nav.as_ref().is_none_or(|n|!Arc::ptr_eq(&n.0,&pair.spec)){return Err(STALE)}
        let life=self.render_life.as_ref().ok_or(STALE)?;
        Ok(DetailView{parent:self.parent.clone(),parent_pair:self.parent_pair,parent_render:Arc::downgrade(parent_render),scope:scope.clone(),
            child_pair:pair.stamp(),occurrence:t.instance.path[0].master_occurrence.clone(),node:Arc::new(node.clone()),life:Arc::downgrade(life)})
    }
    /// Read only by exact scope. Never resolve child by the root table name,
    /// visible ordinal, or caption. No mutable body/header duplication.
    #[cfg(test)]pub(crate) fn child_pair(&self,scope:&Scope)->Result<&Pair,Code>{
        let e=self.child.entry(scope)?;e.pair.as_ref().ok_or(STALE)
    }
    // Tests drive the same Book receipt state, not a second model or Boolean
    // fake terminal. This module and seam are not compiled into the SDK.
    #[cfg(test)]pub(crate) fn child_book_for_test(&mut self,scope:&Scope)->Result<&mut Book,Code>{
        self.child.entry(scope)?;Ok(&mut self.child)
    }
    pub(crate) fn retire_pending_publication(&mut self,t:&LoadToken,id:&PublicationId)->Result<(),Code>{
        if self.mount.as_ref()!=Some(t)||id.scope.instance!=t.instance{return Err(STALE)}
        self.child.retire_publication(id)
    }
    pub(crate) fn abort_mount(&mut self,t:&LoadToken,scope:&Scope)->Result<(),Code>{
        if self.mount.as_ref()!=Some(t){return Err(STALE)}
        self.child.abort_attach(scope)?;self.mount=None;self.render_life=None;Ok(())
    }
    /// No closure inferred from a hidden view/Boolean. Actual exact Book
    /// retirement followed by detach checks held/ACK/uncertainty. Failure
    /// leaves the mount present, and keeps parent/host close vetoed.
    pub(crate) fn collapse(&mut self,t:&LoadToken,scope:&Scope,expected:PairStamp)->Result<(),Code>{
        if self.mount.as_ref()!=Some(t){return Err(STALE)}
        let e=self.child.entry(scope)?;
        if e.pair.as_ref().map(Pair::stamp)!=Some(expected){return Err(STALE)}
        if e.held()||e.unacknowledged()!=0||e.source_uncertain{return Err(BUSY)}
        if !e.retired{self.child.retire_at(scope,expected)?;}
        self.child.detach_retired(scope)?;self.mount=None;self.render_life=None;Ok(())
    }
}
