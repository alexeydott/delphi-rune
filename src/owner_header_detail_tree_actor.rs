// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Passive C2 branch worker. Public-shaped identity never uses the private
//! node/root scope. The host owns actual renderer admission; there is no
//! ordinary raw child endpoint or child business receipt.
use super::{Tree,RootLifetime,FamilyState,Parent,Token,Publication,Catalogue,ReadPhase,wire,visual};
use crate::owner_header::{self as h,Book,Scope,PairStamp,Instance,BodyStamp,PublicationId,PublicationPhase,Header,Pair};
use crate::owner_header_wire::PairRequest;
use crate::data_nav::{Spec,owner::{self,Selection,Version}};
use crate::owner_cell::{Book as RawBook,NativeLease,Capabilities,Page,View};
use crate::owner_cell_wire::{Snapshot,Patch};
use crate::{Code,STALE,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,HOST_ERROR,UiNode};
use std::sync::Arc;

pub(crate) enum Reply{Status,Read(Vec<u8>)}
pub(crate) struct RootView{pub(crate) scope:Scope,pub(crate) pair:PairStamp,pub(crate) lease:NativeLease,pub(crate) spec:Arc<Spec>}
fn paired_root<'a>(book:&'a Book,scope:&Scope)->Result<&'a Pair,Code>{
    let e=book.entry(scope)?;
    if e.retired||e.source_uncertain||e.publication.as_ref().is_none_or(|p|p.phase!=PublicationPhase::Adopted){return Err(STALE)}
    e.pair.as_ref().ok_or(STALE)
}
pub(crate) fn actual_root(book:&Book,scope:&Scope)->Result<PairStamp,Code>{Ok(paired_root(book,scope)?.stamp())}
pub(crate) fn root_projection(book:&Book,scope:&Scope,lease:NativeLease,spec:Arc<Spec>,raw:&View)->Result<RootView,Code>{
    let p=paired_root(book,scope)?;let stamp=p.stamp();
    if !p.spec.owner_header.as_ref().zip(spec.owner_header.as_ref()).is_some_and(|(a,b)|Arc::ptr_eq(a,b)&&b.scope==*scope&&b.pair==stamp)||
        spec.owner_cell.as_deref()!=Some(raw)||BodyStamp::from(raw.stamp)!=stamp.body||spec.owner_version!=Some(stamp.body.version){return Err(STALE)}
    // Same source HeaderRender may coexist with a native geometry/focus COW
    // of Spec. Validate the observed full paired body, not only its stamp.
    let observed=Pair{header:p.header.clone(),body:stamp.body,spec:spec.clone()};observed.validate()?;
    if !observed.same_content(p)?{return Err(STALE)}
    Ok(RootView{scope:scope.clone(),pair:stamp,lease,spec})
}
pub(crate) fn root_view(book:&Book,scope:&Scope,lease:NativeLease,spec:Arc<Spec>,raw:&View)->Result<RootView,Code>{
    let e=book.entry(scope)?;
    // C08 ordinary scalar receipt may already be ACKed, but the exact
    // owner focus continuation is retained until natural local settlement/
    // exact cancellation. Exclusive C2 is not allowed to consume it.
    if e.held()||e.resize_capture.is_some()||e.scalar_focus_intent.is_some()||e.unacknowledged()!=0||e.facet.debt()||e.facet.has_page()||
        e.facet.mutation_held()||e.paged.active()||e.paged.debt()||e.paged.mutation_held()||book.detail_registry.is_some(){return Err(BUSY)}
    root_projection(book,scope,lease,spec,raw)
}
#[derive(serde::Serialize)]
struct ChildReply<'a>{
    version:u16,publication:&'a Publication,actual:PairStamp,adopted:bool,
    header:&'a Header,snapshot:h::SnapshotView<'a>,relations:&'a [h::detail::Relation],
}
struct PrivateChild{
    token:Token,external:Option<Publication>,node:UiNode,raw:RawBook,headers:Book,
    internal_scope:Scope,internal_publication:Option<PublicationId>,poisoned:bool,
}
impl PrivateChild{
    fn prepare(token:Token,header:Header,snapshot:Snapshot,lease:NativeLease,document:u64,generation:u64,source:u64,name:String)
        ->Result<Self,(Code,Option<Self>)>{
        let base=(||{
            let mut node:UiNode=serde_json::from_value(serde_json::json!({"kind":"table","name":name,"w":300,"h":184,"data_nav":{"empty_view":true}})).map_err(|_|INVALID_SCHEMA)?;
            node.prepare(&mut Default::default())?;
            let initial=owner::Snapshot{columns:vec![],rows:vec![],selection:Selection::Clear,sort:None}.install(&mut node,generation)?;
            let next=Version{generation:initial.generation,revision:initial.revision.checked_add(1).ok_or(OUT_OF_RANGE)?};
            let mut raw=RawBook::default();let page=Page::new(std::iter::empty::<&str>(),std::iter::empty::<&str>())?;
            let v=raw.install_with_lease(&node.name,next,source,page,Capabilities::default(),None,Some(lease))?;
            let spec=Arc::make_mut(&mut node.data_nav.as_mut().ok_or(INVALID_SCHEMA)?.0);
            spec.owner_version=Some(v.stamp.version());spec.owner_cell=Some(Arc::new(v.clone()));
            let body=BodyStamp::from(v.stamp);let mut headers=Book::default();
            let scope=headers.attach(Instance{root:node.name.clone(),path:vec![]},body,lease,document,false)?;
            Ok((node,raw,headers,scope,body))
        })();
        let (node,raw,headers,internal_scope,body)=base.map_err(|code|(code,None))?;
        let mut child=Self{token,external:None,node,raw,headers,internal_scope,internal_publication:None,poisoned:false};
        let patch=Patch::ReplaceData{expected:body.version,source_epoch:body.source_epoch,snapshot,caps:Some(Capabilities::default())};
        let req=PairRequest::Install{scope:child.internal_scope.clone(),expected:body,header,body:patch};
        match crate::owner_header_worker::commit(&mut child.raw,&mut child.headers,&mut child.node,document,req){
            Ok(_)=>{
                let Some(id)=child.headers.entry(&child.internal_scope).ok().and_then(|e|e.publication.as_ref().map(|p|p.identity.clone()))else{
                    child.poisoned=true;return Err((HOST_ERROR,Some(child)))
                };
                child.internal_publication=Some(id);
                if let Err(code)=child.checked(PublicationPhase::PendingAdoption){
                    // Do not discard any actual committed private Book simply
                    // because a subsequent identity/verification is adverse.
                    child.poisoned=true;return Err((code,Some(child)))
                }
                Ok(child)
            }
            Err(code)=>{
                // Existing actual commit is prevalidated atomic; only exact
                // abort of the provisional private attachment allows removal.
                if child.headers.abort_attach(&child.internal_scope).is_ok(){child.raw.retire_all();Err((code,None))}
                else{child.poisoned=true;Err((code,Some(child)))}
            }
        }
    }
    fn checked(&self,phase:PublicationPhase)->Result<&Pair,Code>{
        if self.poisoned{return Err(BUSY)}
        let id=self.internal_publication.as_ref().ok_or(STALE)?;let e=self.headers.entry(&self.internal_scope)?;
        let pair=e.pair.as_ref().ok_or(STALE)?;let raw=self.raw.view(&self.node.name)?;
        if e.retired||e.source_uncertain||e.unacknowledged()!=0||e.transaction.is_some()||
            e.publication.as_ref().is_none_or(|p|p.identity!=*id||p.phase!=phase)||
            id.scope!=self.internal_scope||pair.stamp()!=id.actual||self.internal_scope.instance.root!=self.node.name||
            self.raw.has_active_claims()||self.raw.has_pending()||!self.raw.header_only(&self.node.name)||!self.raw.window_source_certain(&self.node.name)||
            pair.spec.owner_cell.as_deref()!=Some(&raw)||BodyStamp::from(raw.stamp)!=pair.stamp().body||
            self.node.data_nav.as_ref().is_none_or(|n|!Arc::ptr_eq(&n.0,&pair.spec))||
            !h::detail::passive_header(&pair.header)||pair.body_profile().is_some(){return Err(STALE)}
        Ok(pair)
    }
    fn current(&self,id:&Publication,phase:PublicationPhase)->Result<&Pair,Code>{
        if self.external.as_ref()!=Some(id)||self.token!=id.token{return Err(STALE)}
        let p=self.checked(phase)?;if p.stamp()!=id.pair{return Err(STALE)}Ok(p)
    }
    fn projected(&self,id:&Publication,adopted:bool,relations:&[h::detail::Relation])->Result<Vec<u8>,Code>{
        let phase=if adopted{PublicationPhase::Adopted}else{PublicationPhase::PendingAdoption};
        let p=self.checked(phase)?;
        if self.token!=id.token||self.external.as_ref().is_some_and(|x|x!=id)||p.stamp()!=id.pair{return Err(STALE)}
        let reply=ChildReply{version:1,publication:id,actual:id.pair,adopted,header:&p.header,snapshot:h::body_value(p).snapshot,relations};
        let bytes=serde_json::to_vec(&reply).map_err(|_|INVALID_SCHEMA)?;
        if bytes.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
        let read=wire::parse_child(&bytes)?; // actual canonical public-shaped read, not emitted private identity
        if read.adopted()!=adopted{return Err(INVALID_SCHEMA)}
        Ok(bytes)
    }
    fn adopt(&mut self,id:&Publication)->Result<(),Code>{
        self.current(id,PublicationPhase::PendingAdoption)?;
        self.headers.adopt_at(self.internal_publication.as_ref().ok_or(STALE)?)
    }
    fn retire(&mut self,phase:PublicationPhase)->Result<(),Code>{
        self.checked(phase)?;
        let id=self.internal_publication.as_ref().ok_or(STALE)?;
        let result=match phase{
            PublicationPhase::PendingAdoption=>self.headers.retire_publication(id),
            PublicationPhase::Adopted=>self.headers.retire_at(&id.scope,id.actual),
            _=>return Err(STALE),
        }.and_then(|_|self.headers.detach_retired(&self.internal_scope));
        if let Err(code)=result{self.poisoned=true;return Err(code)}
        self.raw.retire_all();Ok(())
    }
}
pub(crate) struct Actor{
    clock:RootLifetime,family:Option<FamilyState>,children:Vec<PrivateChild>,orphan:Option<PrivateChild>,uncertain:bool,
    leaf_core:Option<leaf_private_worker::root_core::Core>,
}
fn emit_state(s:wire::State)->Result<Vec<u8>,Code>{
    let b=serde_json::to_vec(&s).map_err(|_|INVALID_SCHEMA)?;
    if b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    wire::parse_state(&b)?;Ok(b)
}
pub(crate) fn disabled_state(scope:Scope,actual:PairStamp)->Result<Reply,Code>{emit_state(wire::State::disabled(scope,actual,None)?).map(Reply::Read)}
fn catalogue(view:&RootView,r:Vec<h::detail::Relation>)->Result<Catalogue,Code>{
    let rows:Vec<_>=view.spec.rows.iter().map(|x|x.key.clone()).collect();Catalogue::new(&rows,r)
}
impl Actor{
    // Exact adopted private nodes only; unknown or orphan never projected.
    pub(crate) fn projection(&self,book:&Book,v:&RootView)->Result<Option<visual::Projection>,Code>{
        if self.live_v2(){return self.live_projection(book,v)}
        if self.leaf_core.is_some(){return Err(BUSY)}
        if !self.active(){return Ok(None)}
        if self.uncertain||self.orphan.is_some()||book.serial!=self.clock.serial||book.detail_child_incarnation!=self.clock.source_floor{return Err(BUSY)}
        let f=self.family.as_ref().ok_or(BUSY)?;
        if f.root!=v.scope||f.root_pair!=v.pair||f.released||!self.clock.active{return Err(STALE)}
        let registry=f.registry.ok_or(STALE)?;
        let staged=f.pending.as_ref().and_then(|p|match &p.phase{ReadPhase::Staged(c)=>Some(c),_=>None});
        if self.children.len()!=f.mounted.len()+usize::from(staged.is_some()){return Err(STALE)}
        if let Some(staged)=staged{
            self.children.iter().find(|c|c.external.as_ref()==Some(&staged.publication)).ok_or(STALE)?
                .current(&staged.publication,PublicationPhase::PendingAdoption)?;
        }
        let mut branches=Vec::with_capacity(f.mounted.len());
        for m in &f.mounted{
            let c=self.children.iter().find(|c|c.external.as_ref()==Some(&m.publication)).ok_or(STALE)?;
            c.current(&m.publication,PublicationPhase::Adopted)?;
            if m.pair!=m.publication.pair{return Err(STALE)}
            branches.push(visual::Branch{publication:m.publication.clone(),node:Arc::new(c.node.clone()),relations:m.catalogue.relations.clone(),current:m.pair,selection:None,layout:None});
        }
        let pending=f.pending.as_ref().map(|p|visual::Pending{token:p.token.clone(),cancelable:!p.cancel&&!matches!(&p.phase,ReadPhase::Staged(_))});
        Ok(Some(visual::Projection{root:v.scope.clone(),pair:v.pair,registry,serial:self.clock.serial,
            header:v.spec.owner_header.clone().ok_or(STALE)?,relations:f.root_catalogue.as_ref().ok_or(STALE)?.relations.clone(),
            branches,pending,blocked:f.terminal.is_some()||f.leaf_hold.is_some(),live_v2:false}))
    }
    pub(crate) fn scope(&self)->&Scope{&self.clock.root}
    pub(crate) fn active(&self)->bool{self.clock.active||self.family.is_none()||self.uncertain||self.orphan.is_some()||!self.children.is_empty()}
    pub(crate) fn new(book:&mut Book,view:&RootView,r:Vec<h::detail::Relation>)->Result<Self,Code>{
        let root=view.scope.clone();let cat=catalogue(view,r)?;
        let mut clock=RootLifetime::new(root.clone(),view.pair,book.serial,book.detail_child_incarnation.max(root.owner_incarnation))?;
        let mut t=Tree::new(&mut clock)?;t.enable(cat)?;let family=t.pause();
        book.serial=clock.serial;book.detail_child_incarnation=book.detail_child_incarnation.max(clock.source_floor);
        Ok(Self{clock,family:Some(family),children:vec![],orphan:None,uncertain:false,leaf_core:None})
    }
    // The real Book owns the serial/source floor; this continuation is
    // retained in the same actual State until exact disabled release.
    fn call<R>(&mut self,book:&mut Book,f:impl FnOnce(&mut Tree<'_>,&mut Vec<PrivateChild>,&mut Option<PrivateChild>,&mut bool)->Result<R,Code>)->Result<R,Code>{
        let state=self.family.take().ok_or(BUSY)?;
        let mut t=match Tree::resume(&mut self.clock,state){Ok(t)=>t,Err((code,state))=>{self.family=Some(state);return Err(code)}};
        // Never allow a positive mint to recreate a prior actor serial.
        if !t.clock.active||book.serial!=t.clock.serial||book.detail_child_incarnation!=t.clock.source_floor{
            self.family=Some(t.pause());self.uncertain=true;return Err(STALE)
        }
        let result=f(&mut t,&mut self.children,&mut self.orphan,&mut self.uncertain);
        book.serial=book.serial.max(t.clock.serial);book.detail_child_incarnation=book.detail_child_incarnation.max(t.clock.source_floor);
        self.family=Some(t.pause());result
    }
    pub(crate) fn enable(&mut self,book:&mut Book,v:&RootView,r:Vec<h::detail::Relation>)->Result<(),Code>{
        if self.leaf_core.is_some(){return Err(BUSY)}
        if self.active()||self.scope()!=&v.scope{return Err(BUSY)}
        let old=self.clock.pair;let actual=v.pair;
        // This is an actual adopted root Book/raw/node proof, not a caller
        // guessed stamp successor. Dormant C2 may miss multiple root commits.
        if actual!=old&&(!actual.header.same_or_newer(old.header)||actual.body.source_epoch!=old.body.source_epoch||
            actual.body.version.generation!=old.body.version.generation||
            actual.body.version.revision<=old.body.version.revision||actual.body.data_epoch<=old.body.data_epoch||
            actual.body.version.revision-old.body.version.revision!=actual.body.data_epoch-old.body.data_epoch){return Err(STALE)}
        let cat=catalogue(v,r)?;
        if self.family.as_ref().is_none_or(|f|!f.released||f.registry.is_some()||f.pending.is_some()||f.terminal.is_some()||!f.mounted.is_empty()||f.leaf_hold.is_some()){return Err(BUSY)}
        if book.serial<self.clock.serial||book.detail_child_incarnation<self.clock.source_floor{return Err(STALE)}
        self.clock.pair=actual;self.clock.serial=book.serial;self.clock.source_floor=book.detail_child_incarnation;
        let mut t=Tree::new(&mut self.clock)?;
        if let Err(code)=t.enable(cat){self.family=Some(t.pause());self.uncertain=true;return Err(code)}
        book.serial=t.clock.serial;self.family=Some(t.pause());Ok(())
    }
    fn verify_mapping(t:&Tree<'_>,children:&[PrivateChild])->Result<(),Code>{
        let staged=t.pending.as_ref().and_then(|p|match &p.phase{ReadPhase::Staged(c)=>Some(c),_=>None});
        if children.len()!=t.mounted.len()+usize::from(staged.is_some()){return Err(STALE)}
        for mounted in &t.mounted{
            let c=children.iter().find(|x|x.external.as_ref()==Some(&mounted.publication)).ok_or(STALE)?;
            c.current(&mounted.publication,PublicationPhase::Adopted)?;
            if mounted.pair!=mounted.publication.pair{return Err(STALE)}
        }
        if let Some(staged)=staged{
            let c=children.iter().find(|x|x.external.as_ref()==Some(&staged.publication)).ok_or(STALE)?;
            c.current(&staged.publication,PublicationPhase::PendingAdoption)?;
        }
        Ok(())
    }
    pub(crate) fn state(&mut self,book:&mut Book,actual:Option<PairStamp>)->Result<Reply,Code>{
        if self.leaf_core.is_some(){return Err(BUSY)}
        if !self.active(){return emit_state(wire::State::disabled(self.clock.root.clone(),actual.ok_or(STALE)?,self.clock.last_ack.clone())?).map(Reply::Read)}
        if self.uncertain||self.orphan.is_some()||self.family.is_none(){return Err(BUSY)}
        let observed=actual.ok_or(BUSY)?;let exact_root=actual_root(book,&self.clock.root).map_err(|_|BUSY)?;
        self.call(book,|t,children,_,uncertain|{
            if observed!=t.root_pair||exact_root!=t.root_pair||Self::verify_mapping(t,children).is_err(){*uncertain=true;return Err(BUSY)}
            emit_state(wire::State::from_tree(t)?).map(Reply::Read)
        })
    }
    // Parent membership/canonical private pair must still exist in the same
    // worker turn. Root current proof is supplied by exact State ingress.
    fn parent(t:&Tree<'_>,children:&[PrivateChild],parent:&Parent,expected:PairStamp,v:&RootView)->Result<(),Code>{
        if v.scope!=t.root||v.pair!=t.root_pair{return Err(STALE)}
        t.current_parent(parent,expected)?;
        if let Parent::Branch(s)=parent{
            let m=t.branch(s)?;let child=children.iter().find(|c|c.external.as_ref()==Some(&m.publication)).ok_or(STALE)?;
            child.current(&m.publication,PublicationPhase::Adopted)?;
        }
        Ok(())
    }
    pub(crate) fn mint(&mut self,book:&mut Book,v:&RootView,parent:Parent,expected:PairStamp,row:&str,slot:&str)->Result<Token,Code>{
        if self.leaf_core.is_some(){return Err(BUSY)}
        self.call(book,|t,children,orphan,uncertain|{
            if *uncertain||orphan.is_some(){return Err(BUSY)}
            Self::parent(t,children,&parent,expected,v)?;t.load(parent,expected,row,slot)
        })
    }
    pub(crate) fn issued_current(&mut self,book:&mut Book,v:&RootView,k:&Token)->Result<(),Code>{
        if self.leaf_core.is_some(){return Err(BUSY)}
        self.call(book,|t,children,orphan,uncertain|{
            if *uncertain||orphan.is_some(){return Err(BUSY)}
            let p=t.pending_exact(k)?;if p.phase!=ReadPhase::Issued||p.cancel{return Err(STALE)}
            Self::parent(t,children,&k.parent,k.parent_pair,v)
        })
    }
    pub(crate) fn delivered(&mut self,book:&mut Book,k:&Token,delivered:bool)->Result<(),Code>{
        if self.leaf_core.is_some(){return Err(BUSY)}
        self.call(book,|t,_,_,_|t.delivery(k,if delivered{super::Delivery::Delivered}else{super::Delivery::DefinitelyNotDelivered}))
    }
    fn child_read(t:&Tree<'_>,children:&[PrivateChild],token:&Token)->Result<Vec<u8>,Code>{
        if let Ok(pending)=t.pending_exact(token){
            if let ReadPhase::Staged(c)=&pending.phase{
                let child=children.iter().find(|x|x.external.as_ref()==Some(&c.publication)).ok_or(STALE)?;
                return child.projected(&c.publication,false,&c.catalogue.relations)
            }
        }
        let mounted=t.mounted.iter().find(|m|m.load==*token).ok_or(STALE)?;
        let child=children.iter().find(|x|x.external.as_ref()==Some(&mounted.publication)).ok_or(STALE)?;
        child.projected(&mounted.publication,true,&mounted.catalogue.relations)
    }
    fn cleanup_rejected(t:&mut Tree<'_>,token:&Token,mut child:PrivateChild,orphan:&mut Option<PrivateChild>,uncertain:&mut bool,code:Code)->Result<Reply,Code>{
        if child.retire(PublicationPhase::PendingAdoption).is_err(){*orphan=Some(child);*uncertain=true;return Err(HOST_ERROR)}
        t.reject_returned(token)?;Err(code)
    }
    fn resolve(t:&mut Tree<'_>,children:&mut Vec<PrivateChild>,orphan:&mut Option<PrivateChild>,uncertain:&mut bool,
        token:Token,header:Header,snapshot:Snapshot,relations:Vec<h::detail::Relation>,current:Result<RootView,Code>,
        allocate:impl FnOnce(u64)->Result<(u64,u64,String),Code>)->Result<Reply,Code>{
        if t.pending_exact(&token)?.phase!=ReadPhase::Returned{return Err(STALE)}
        let prepared=(||{
            let v=current?;Self::parent(t,children,&token.parent,token.parent_pair,&v)?;
            wire::detached(&token,&header,&snapshot,&relations)?;
            let rows:Vec<_>=snapshot.rows.iter().map(|r|r.key.clone()).collect();
            let cat=Catalogue::new(&rows,relations)?;let (generation,source,name)=allocate(t.clock.source_floor)?;
            if source<=t.clock.source_floor{return Err(STALE)}
            Ok((v,cat,generation,source,name))
        })();
        let (view,cat,generation,source,name)=match prepared{Ok(x)=>x,Err(code)=>{t.reject_returned(&token)?;return Err(code)}};
        let mut child=match PrivateChild::prepare(token.clone(),header,snapshot,view.lease,view.scope.document_generation,generation,source,name){
            Ok(x)=>x,Err((code,Some(x)))=>{*orphan=Some(x);*uncertain=true;return Err(code)},
            Err((code,None))=>{t.reject_returned(&token)?;return Err(code)},
        };
        // Exact actual private pair first, then conservative external read
        // size with predicted logical publication (same serialized actor turn).
        let prepared=(||{
            let pair=child.checked(PublicationPhase::PendingAdoption)?.stamp();
            let (publication,_)=t.plan_stage(&token,pair,&cat,1)?;
            let bytes=child.projected(&publication,false,&cat.relations)?;
            let (exact,_)=t.plan_stage(&token,pair,&cat,bytes.len())?;
            if exact!=publication{return Err(STALE)}
            Ok((exact,bytes.len()))
        })();
        let (publication,bytes)=match prepared{Ok(x)=>x,Err(code)=>return Self::cleanup_rejected(t,&token,child,orphan,uncertain,code)};
        // All exact stage proofs prechecked; unexpected divergence is retained
        // as a real cleanup fence, not fabricated rejection/drop.
        match t.stage(&token,publication.pair,cat,bytes){
            Ok(id) if id==publication=>{child.external=Some(id);children.push(child);Ok(Reply::Status)}
            _=>{*orphan=Some(child);*uncertain=true;Err(HOST_ERROR)}
        }
    }
    pub(crate) fn request(&mut self,book:&mut Book,r:wire::Request,current:Result<RootView,Code>,
        allocate:impl FnOnce(u64)->Result<(u64,u64,String),Code>)->Result<Reply,Code>{
        use wire::Request::*;
        if self.leaf_core.is_some(){return Err(BUSY)}
        r.validate()?;if r.root_scope()!=self.scope(){return Err(STALE)}
        if let State{..}=r{
            // A disabled family with a retained ACK is still a visual/source
            // readback, not permission to substitute the old Book stamp for
            // an unavailable or drifted raw/node current proof.
            let proven=current.as_ref().ok().map(|v|v.pair);
            return self.state(book,proven)
        }
        if let Enable{relations,..}=r{self.enable(book,&current?,relations)?;return Ok(Reply::Status)}
        if let Ack{ref terminal,..}=r{if !self.active()&&self.clock.last_ack.as_ref()==Some(terminal){return Ok(Reply::Status)}}
        if !self.clock.active{return Err(if self.active(){BUSY}else{STALE})}
        self.call(book,|t,children,orphan,uncertain|{
            if *uncertain||orphan.is_some(){return Err(BUSY)}
            match r{
                State{..}|Enable{..}=>Err(HOST_ERROR),
                Rebind{registry,expected,actual,relations,..}=>{
                    let v=current?;if v.pair!=actual{return Err(STALE)}
                    let cat=catalogue(&v,relations)?;t.rebind_root(registry,expected,actual,cat)?;Ok(Reply::Status)
                }
                Child{token,..}=>Self::child_read(t,children,&token).map(Reply::Read),
                BeginRead{token,..}=>{
                    Self::parent(t,children,&token.parent,token.parent_pair,&current?)?;t.begin_read(&token)?;Ok(Reply::Status)
                }
                Returned{token,..}=>{t.end_read(&token)?;Ok(Reply::Status)}
                Resolve{token,header,snapshot,relations,..}=>Self::resolve(t,children,orphan,uncertain,token,header,snapshot,relations,current,allocate),
                Reject{token,..}=>{t.reject_returned(&token)?;Ok(Reply::Status)}
                Cancel{token,..}=>{t.cancel(&token)?;Ok(Reply::Status)}
                Adopt{publication,..}=>{
                    Self::parent(t,children,&publication.token.parent,publication.token.parent_pair,&current?)?;
                    t.staged(&publication)?;
                    let child=children.iter_mut().find(|x|x.external.as_ref()==Some(&publication)).ok_or(STALE)?;
                    child.adopt(&publication)?;
                    if t.adopt(&publication).is_err(){*uncertain=true;return Err(HOST_ERROR)}
                    Ok(Reply::Status)
                }
                Discard{publication,..}=>{
                    t.staged(&publication)?;let idx=children.iter().position(|x|x.external.as_ref()==Some(&publication)).ok_or(STALE)?;
                    if children[idx].retire(PublicationPhase::PendingAdoption).is_err(){*uncertain=true;return Err(HOST_ERROR)}
                    if t.discard(&publication).is_err(){*uncertain=true;return Err(HOST_ERROR)}
                    children.remove(idx);Ok(Reply::Status)
                }
                Collapse{branch,expected,publication,..}=>{
                    if !t.lane_idle()||t.mounted.iter().any(|m|m.scope().under(&branch)){return Err(BUSY)}
                    let m=t.branch(&branch)?;if m.pair!=expected||m.publication!=publication{return Err(STALE)}
                    t.next()?; // terminal serial before ANY actual private retirement
                    let idx=children.iter().position(|x|x.external.as_ref()==Some(&publication)).ok_or(STALE)?;
                    children[idx].current(&publication,PublicationPhase::Adopted)?;
                    if children[idx].retire(PublicationPhase::Adopted).is_err(){*uncertain=true;return Err(HOST_ERROR)}
                    if t.collapse_leaf(&branch,expected).is_err(){*uncertain=true;return Err(HOST_ERROR)}
                    children.remove(idx);Ok(Reply::Status)
                }
                Disable{registry,..}=>{
                    if !children.is_empty(){return Err(BUSY)}
                    t.disable(registry)?;t.release()?;Ok(Reply::Status)
                }
                Ack{terminal,..}=>{t.ack(&terminal)?;Ok(Reply::Status)}
            }
        })
    }
    // Only a held test may inspect private names to prove they are NOT
    // addressable by the raw/root API. Never serialized in a C2 reply.
    #[cfg(test)]
    pub(crate) fn private_names_for_test(&self)->Vec<String>{self.children.iter().map(|c|c.node.name.clone()).collect()}
}


#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::HeaderStamp;
    fn scope()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn pair(source:u64)->PairStamp{PairStamp{header:HeaderStamp{source,columns:1,filters:1,order:1,choices:1},
        body:BodyStamp{version:Version{generation:source,revision:1},data_epoch:1,source_epoch:source}}}
    #[test]
    fn c2_worker_unknown_continuation_floor_drift_and_missing_private_mapping_fail_closed(){
        let root=scope();let p=pair(10);let mut clock=RootLifetime::new(root.clone(),p,10,10).unwrap();
        let mut t=Tree::new(&mut clock).unwrap();t.enable(Catalogue::new(&["a".into()],vec![h::detail::Relation{occurrence:"a".into(),slot:"detail".into(),revision:1}]).unwrap()).unwrap();
        let k=t.load(Parent::Root(root),p,"a","detail").unwrap();t.delivery(&k,super::super::Delivery::Delivered).unwrap();
        t.begin_read(&k).unwrap();t.end_read(&k).unwrap();
        let pubid=t.stage(&k,pair(11),Catalogue::new(&[],vec![]).unwrap(),64).unwrap();
        assert!(matches!(Actor::verify_mapping(&t,&[]),Err(STALE))); // staged logical record without private Book is not visible
        t.adopt(&pubid).unwrap();assert!(matches!(Actor::verify_mapping(&t,&[]),Err(STALE)));
        let state=t.pause();let mut book=Book::default();book.serial=clock.serial+1;book.detail_child_incarnation=clock.source_floor;
        let mut actor=Actor{clock,family:Some(state),children:vec![],orphan:None,uncertain:false,leaf_core:None};
        assert!(matches!(actor.call(&mut book,|_,_,_,_|->Result<(),Code>{panic!("drift must not execute positive operation")}),Err(STALE)));
        assert!(actor.active()&&actor.uncertain);
        assert!(matches!(actor.state(&mut book,None),Err(BUSY)));
        // No actual private resources were ever attached in this pure edge
        // fixture. Missing continuation cannot be interpreted as disabled.
        actor.family=None;actor.clock.active=false;actor.uncertain=false;assert!(actor.active());
        assert!(matches!(actor.state(&mut book,None),Err(BUSY)));
    }
}

#[path="owner_header_detail_tree_leaf_private_worker.rs"]
pub(crate) mod leaf_private_worker;
pub(crate) use leaf_private_worker::{HostLeafReceipt,HostLeafProof,NativeLeafUp,NativeLeafEdge};
#[cfg(test)]pub(crate) use leaf_private_worker::{HostLeafIntent,HostLeafObservation,HostLeafReceiver,HostLeafScenario,run_actual_host_scenario};
