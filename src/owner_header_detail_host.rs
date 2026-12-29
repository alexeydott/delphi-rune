// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in C1 actual worker/owner-callback; read-only child lane, not another
//! source writer or root receipt. Native marker shares root owner pointer lane.
use super::{State,RuneHost,ViewStamp,reserve_generation,DOCUMENT_GENERATIONS};
use crate::{Code,BUSY,HOST_ERROR,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNKNOWN_CONTROL,UNSUPPORTED,UiNode};
use crate::data_nav::{owner::{self,Selection,Version},Spec};
use crate::owner_cell::{Book as RawBook,Capabilities,NativeLease,Page};
use crate::owner_cell_wire::Snapshot;
use crate::owner_header::{BodyStamp,Book,Drawn,Header,PairStamp,PublicationId,Scope,detail::{DetailView,DetailCatalogue,DetailIntent,DetailIntentKind,LoadToken,Registry,Relation,passive_header}};
use std::{sync::{Arc,atomic::Ordering},thread::ThreadId,time::{Duration,Instant}};
const LOAD_AGE:Duration=Duration::from_secs(30);

/// Typed internal exchange carried over the real worker queue. Public JSON
/// shape and ABI digest are deliberately held until the later C1t peer.
pub(crate) enum DetailRequest{
    Enable{scope:Scope,expected:PairStamp,relations:Vec<Relation>},
    Rebind{scope:Scope,expected:PairStamp,relations:Vec<Relation>},
    #[cfg(test)]Read{scope:Scope},State{scope:Scope},ReadChild{token:LoadToken},Resolve{token:LoadToken,header:Header,snapshot:Snapshot},
    Cancel{token:LoadToken},Adopt{token:LoadToken,publication:PublicationId},
    DiscardPending{token:LoadToken,publication:PublicationId},
    Collapse{token:LoadToken,scope:Scope,expected:PairStamp},AckTerminal{identity:DetailTerminalId},Disable{scope:Scope},
}
impl DetailRequest{
    pub(crate) fn read_only(&self)->bool{match self{
        #[cfg(test)]Self::Read{..}=>true,
        Self::State{..}|Self::ReadChild{..}=>true,_=>false
    }}
    fn root_scope(&self)->&Scope{match self{
        #[cfg(test)]Self::Read{scope}=>scope,
        Self::Enable{scope,..}|Self::Rebind{scope,..}|Self::State{scope}|Self::Disable{scope}=>scope,
        Self::ReadChild{token}|Self::Resolve{token,..}|Self::Cancel{token}|Self::Adopt{token,..}|Self::DiscardPending{token,..}|Self::Collapse{token,..}=>token.parent(),
        Self::AckTerminal{identity}=>identity.token.parent(),
    }}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,serde::Serialize,serde::Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum DetailTerminalKind{Cancelled,Rejected,Discarded,Collapsed}
fn optional_publication<'de,D:serde::Deserializer<'de>>(d:D)->Result<Option<PublicationId>,D::Error>{
    use serde::Deserialize;Option::<crate::owner_cell_wire::Object<PublicationId>>::deserialize(d).map(|x|x.map(|o|o.0))
}
#[derive(Clone,Debug,PartialEq,Eq,serde::Serialize,serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct DetailTerminalId{
    #[serde(deserialize_with="crate::owner_header::named")]pub(crate) token:LoadToken,pub(crate) kind:DetailTerminalKind,
    #[serde(deserialize_with="optional_publication")]pub(crate) publication:Option<PublicationId>,
}
impl DetailTerminalId{
    pub(crate) fn valid(&self)->bool{
        self.token.valid()&&match self.kind{
            DetailTerminalKind::Cancelled|DetailTerminalKind::Rejected=>self.publication.is_none(),
            DetailTerminalKind::Discarded|DetailTerminalKind::Collapsed=>self.publication.as_ref().is_some_and(|p|self.token.child_publication(p)),
        }
    }
}
/// One exact owner-visible terminal retained after readback. No replacement
/// until acknowledged; known-undelivered native mint creates no owner debt.
#[derive(Clone,Debug,serde::Serialize)]
pub(crate) struct DetailTerminal{pub(crate) identity:DetailTerminalId,pub(crate) acknowledged:bool}
/// Small exact state separate from the complete child read. Null fields in
/// known disabled state are explicit, never a fabricated child publication.
#[derive(Debug,serde::Serialize)]
pub(crate) struct DetailStatus{
    pub(crate) scope:Scope,pub(crate) enabled:bool,pub(crate) parent_pair:Option<PairStamp>,pub(crate) registry_incarnation:Option<u64>,
    pub(crate) pending:Option<LoadToken>,pub(crate) mounted:Option<LoadToken>,pub(crate) terminal:Option<DetailTerminal>,
}
#[cfg(test)]#[derive(Debug)]
pub(crate) struct DetailReadState{
    pub(crate) pending:Option<LoadToken>,pub(crate) mounted:Option<LoadToken>,pub(crate) terminal:Option<DetailTerminal>,
    /// Exact existing Book readback. Separate internal bytes; C1t must reserve
    /// any eventual public wrapper, not guess that two responses fit one.
    pub(crate) child:Option<Vec<u8>>,
}
#[derive(Debug)]
pub(crate) enum DetailReply{Status,#[cfg(test)]Read(DetailReadState),State(DetailStatus),Child(Vec<u8>)}
struct Child{token:LoadToken,scope:Scope,node:UiNode,raw:RawBook,publication:Option<PublicationId>}
pub(super) struct DetailHost{registry:Registry,child:Option<Child>,load_started:Option<Instant>,terminal:Option<DetailTerminal>}
impl DetailHost{
    pub(super) fn can_parent_change(&self)->bool{self.registry.can_parent_change()&&self.child.is_none()&&!self.terminal_debt()}
    #[cfg(all(windows,target_pointer_width="64"))]pub(super) fn idle_body_permit<'a>(&'a self,root:&Book,scope:&Scope,pair:PairStamp)->Result<crate::owner_header::detail::IdleBodyPermit<'a>,Code>{
        if !self.can_parent_change(){return Err(BUSY)}self.registry.idle_body_permit(root,scope,pair)
    }
    fn owner_scope(&self)->&Scope{self.registry.parent_scope()}
    fn catalogue(&self)->DetailCatalogue{self.registry.catalogue(self.child.as_ref().and_then(|c|c.publication.as_ref()),self.terminal_debt())}
    fn state(&self)->DetailStatus{DetailStatus{scope:self.owner_scope().clone(),enabled:true,parent_pair:Some(self.registry.parent_stamp()),
        registry_incarnation:Some(self.registry.incarnation()),pending:self.registry.pending_token().cloned(),mounted:self.registry.mounted_token().cloned(),terminal:self.terminal.clone()}}
    fn read_child(&self,token:&LoadToken)->Result<Vec<u8>,Code>{
        if self.registry.mounted_token()!=Some(token)||self.child.as_ref().is_none_or(|c|c.token!=*token){return Err(STALE)}
        let b=serde_json::to_vec(&self.registry.child_read().ok_or(STALE)?).map_err(|_|INVALID_SCHEMA)?;
        if b.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}Ok(b)
    }
    #[cfg(test)]fn read(&self)->Result<DetailReadState,Code>{
        let child=self.registry.child_read().map(|x|serde_json::to_vec(&x).map_err(|_|INVALID_SCHEMA)).transpose()?;
        if child.as_ref().is_some_and(|x|x.len()>crate::MAX_INPUT_BYTES){return Err(OUT_OF_RANGE)}
        Ok(DetailReadState{pending:self.registry.pending_token().cloned(),mounted:self.registry.mounted_token().cloned(),terminal:self.terminal.clone(),child})
    }
    fn terminal_debt(&self)->bool{self.terminal.as_ref().is_some_and(|t|!t.acknowledged)}
    fn record_terminal(&mut self,identity:DetailTerminalId){debug_assert!(!self.terminal_debt());self.terminal=Some(DetailTerminal{identity,acknowledged:false});}
    fn ack_terminal(&mut self,id:&DetailTerminalId)->Result<bool,Code>{
        let t=self.terminal.as_mut().filter(|t|t.identity==*id).ok_or(STALE)?;
        let changed=!t.acknowledged;t.acknowledged=true;Ok(changed)
    }
    fn cancel(&mut self,t:&LoadToken,kind:Option<DetailTerminalKind>)->Result<(),Code>{
        if self.terminal_debt(){return Err(BUSY)}
        let identity=kind.map(|kind|DetailTerminalId{token:t.clone(),kind,publication:None});
        self.registry.cancel(t)?;self.load_started=None;if let Some(id)=identity{self.record_terminal(id)}Ok(())
    }
    fn resolve(&mut self,root:&mut Book,t:LoadToken,header:Header,snapshot:Snapshot,lease:NativeLease,
        document_generation:u64,generation:u64,source_epoch:u64,name:String,now:Instant)->Result<(),Code>{
        if self.registry.pending_token()!=Some(&t)||self.child.is_some(){return Err(STALE)}
        let fresh=self.load_started.is_some_and(|start|now.checked_duration_since(start).is_some_and(|age|age<=LOAD_AGE));
        if !fresh{self.cancel(&t,Some(DetailTerminalKind::Rejected))?;return Err(STALE)}
        // Initial raw/node live only in this detached private child lane, no
        // tree author name or ordinary root cell API can address them yet.
        let prepared:Result<(UiNode,RawBook,BodyStamp),Code>=(||{
            if !passive_header(&header)||snapshot.active.is_some()||snapshot.columns.iter().any(|c|c.editable){return Err(INVALID_SCHEMA)}
            header.validate()?;
            let mut node:UiNode=serde_json::from_value(serde_json::json!({"kind":"table","name":name,"w":300,"h":184,"data_nav":{"empty_view":true}})).map_err(|_|INVALID_SCHEMA)?;
            node.prepare(&mut Default::default())?;
            let initial=owner::Snapshot{columns:vec![],rows:vec![],selection:Selection::Clear,sort:None}.install(&mut node,generation)?;
            let mut raw=RawBook::default();let page=Page::new(std::iter::empty::<&str>(),std::iter::empty::<&str>())?;
            let next=Version{generation:initial.generation,revision:initial.revision.checked_add(1).ok_or(OUT_OF_RANGE)?};
            let view=raw.install_with_lease(&node.name,next,source_epoch,page,Capabilities::default(),None,Some(lease))?;
            let spec=Arc::make_mut(&mut node.data_nav.as_mut().ok_or(INVALID_SCHEMA)?.0);spec.owner_version=Some(view.stamp.version());spec.owner_cell=Some(Arc::new(view.clone()));
            Ok((node,raw,BodyStamp::from(view.stamp)))
        })();
        let (node,raw,body)=match prepared{Ok(v)=>v,Err(code)=>{self.cancel(&t,Some(DetailTerminalKind::Rejected))?;return Err(code)}};
        let scope=match self.registry.mount(root,&t,body,lease){Ok(v)=>v,Err(code)=>{self.cancel(&t,Some(DetailTerminalKind::Rejected))?;return Err(code)}};
        self.load_started=None;
        let mut child=Child{token:t.clone(),scope:scope.clone(),node,raw,publication:None};
        // Same existing three-target worker preparation/commit, not retargeting
        // an already prepared root Pair or reconstructing a renderer snapshot.
        match self.registry.install_actual(root,&t,&scope,&mut child.raw,&mut child.node,document_generation,header,snapshot){
            Ok(id)=>{child.publication=Some(id);self.child=Some(child);Ok(())}
            Err(code)=>{
                // No business effect here. Only exact provisional absence
                // allows dropping private raw/node. Unexpected cleanup failure
                // is retained and vetoes parent/host close rather than guessed.
                if self.registry.abort_mount(&t,&scope).is_err(){self.child=Some(child);}
                else{self.record_terminal(DetailTerminalId{token:t,kind:DetailTerminalKind::Rejected,publication:None});}
                Err(code)
            }
        }
    }
    fn adopt(&mut self,root:&Book,t:&LoadToken,id:&PublicationId,parent_spec:&Arc<Spec>)->Result<Arc<DetailView>,Code>{
        let child=self.child.as_ref().filter(|c|c.token==*t&&c.publication.as_ref()==Some(id)&&c.scope==id.scope).ok_or(STALE)?;
        self.registry.adopt_actual_view(root,t,id,parent_spec,&child.node)
    }
    fn check_raw(&self,t:&LoadToken,scope:&Scope,expected:PairStamp)->Result<(),Code>{
        let child=self.child.as_ref().filter(|c|c.token==*t&&c.scope==*scope).ok_or(STALE)?;
        if child.raw.has_active_claims()||child.raw.has_pending()||!child.raw.window_source_certain(&child.node.name)||
            !child.raw.header_only(&child.node.name)||BodyStamp::from(child.raw.view(&child.node.name)?.stamp)!=expected.body{return Err(BUSY)}
        Ok(())
    }
    fn collapse(&mut self,t:&LoadToken,scope:&Scope,expected:PairStamp)->Result<(),Code>{
        if self.terminal_debt(){return Err(BUSY)}self.check_raw(t,scope,expected)?;
        let publication=self.child.as_ref().and_then(|c|c.publication.clone()).filter(|p|p.scope==*scope&&p.actual==expected).ok_or(STALE)?;
        let identity=DetailTerminalId{token:t.clone(),kind:DetailTerminalKind::Collapsed,publication:Some(publication)};
        self.registry.collapse(t,scope,expected)?;self.child=None;self.record_terminal(identity);Ok(())
    }
    fn discard_pending(&mut self,t:&LoadToken,id:&PublicationId)->Result<(),Code>{
        if self.terminal_debt(){return Err(BUSY)}
        if self.child.as_ref().is_none_or(|c|c.token!=*t||c.publication.as_ref()!=Some(id)||c.scope!=id.scope){return Err(STALE)}
        self.check_raw(t,&id.scope,id.actual)?;
        let identity=DetailTerminalId{token:t.clone(),kind:DetailTerminalKind::Discarded,publication:Some(id.clone())};
        self.registry.retire_pending_publication(t,id)?;self.registry.collapse(t,&id.scope,id.actual)?;self.child=None;self.record_terminal(identity);Ok(())
    }
}
impl State{
    fn detail_scope(&self,scope:&Scope)->Result<(),Code>{
        let host=self.owner_detail.as_ref().filter(|d|d.owner_scope()==scope).ok_or(STALE)?;
        host.registry.active(&self.owner_headers)
    }
    /// Exact parent raw source and canonical immutable header before mint,
    /// resolve or adopt. A native-only Spec clone is allowed; divergent raw
    /// book/source/owner version or replaced HeaderRender is not.
    fn detail_parent_current(&mut self,scope:&Scope)->Result<Arc<Spec>,Code>{
        let name=&scope.instance.root;let spec=self.cell_spec(name)?;
        let host=self.owner_detail.as_ref().filter(|d|d.owner_scope()==scope).ok_or(STALE)?;
        let render=host.registry.parent_render(&self.owner_headers,&spec)?;
        let raw=self.owner_cells.view(name)?;
        if !self.owner_cells.header_only(name)||!self.owner_cells.window_source_certain(name)||BodyStamp::from(raw.stamp)!=render.pair.body||
            spec.owner_cell.as_deref()!=Some(&raw){return Err(STALE)}
        Ok(spec)
    }
    #[cfg(all(windows,target_pointer_width="64"))]pub(super) fn detail_body_preflight(&mut self,scope:&Scope,pair:PairStamp)->Result<(),Code>{
        if self.owner_detail.is_none(){return Ok(())}
        if !self.owner_detail.as_ref().is_some_and(DetailHost::can_parent_change){return Err(BUSY)}
        let spec=self.detail_parent_current(scope)?;
        if spec.owner_header.as_ref().is_none_or(|r|r.scope!=*scope||r.pair!=pair){return Err(STALE)}
        Ok(())
    }
    fn detail_publish_projection(&mut self,scope:&Scope){
        let catalogue=self.owner_detail.as_ref().filter(|d|d.owner_scope()==scope).map(|d|Arc::new(d.catalogue()));
        if let Some(n)=self.tree.as_mut().and_then(|root|root.find(&scope.instance.root,false)){n.owner_detail_catalogue=catalogue;}
    }
    fn detail_clear_visual(&mut self,scope:&Scope){
        if let Some(n)=self.tree.as_mut().and_then(|root|root.find(&scope.instance.root,false)){n.owner_detail_view=None;}
        self.invalidate_geometry();
    }
    /// Internal worker results distinguish exact state-changing rejection
    /// (token canceled/provisional aborted) from a fully inert foreign request.
    fn detail_dispatch(&mut self,r:DetailRequest,thread:ThreadId,callback:bool,now:Instant)->Result<(Result<DetailReply,Code>,bool),Code>{
        let scope=r.root_scope().clone();let result=self.detail_dispatch_core(r,thread,callback,now);
        if result.as_ref().is_ok_and(|(_,changed)|*changed){self.detail_publish_projection(&scope)}result
    }
    fn detail_dispatch_core(&mut self,r:DetailRequest,thread:ThreadId,callback:bool,now:Instant)->Result<(Result<DetailReply,Code>,bool),Code>{
        if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
        if callback&&!r.read_only(){return Err(BUSY)}
        // D1 body receipt is the one existing root writer. No detail
        // mutation (including idle catalogue disable/rebind) is admitted
        // while its exact receipt or terminal acknowledgement is owed.
        if !r.read_only()&&self.owner_headers.paged_holds_detail(){return Err(BUSY)}
        #[cfg(all(windows,target_pointer_width="64"))]if !r.read_only()&&self.owner_headers.body_holds_detail(){return Err(BUSY)}
        use DetailRequest::*;
        match r{
            Enable{scope,expected,relations}=>{
                if self.owner_detail.is_some(){return Err(BUSY)}self.header_other_idle()?;
                let lease=self.header_live_lease(&scope.instance.root)?;if lease.thread!=thread||!lease.interactive{return Err(STALE)}
                self.owner_headers.check_bound_native(&scope,Some(lease),self.stamp.epoch)?;
                let registry=Registry::new(&mut self.owner_headers,scope,expected,relations)?;
                self.owner_detail=Some(DetailHost{registry,child:None,load_started:None,terminal:None});Ok((Ok(DetailReply::Status),true))
            }
            Rebind{scope,expected,relations}=>{
                self.detail_scope(&scope)?;self.owner_headers.check_thread(&scope,thread)?;
                if !self.owner_detail.as_ref().unwrap().can_parent_change(){return Err(BUSY)}
                self.owner_detail.as_mut().unwrap().registry.rebind_parent(&self.owner_headers,expected,relations)?;Ok((Ok(DetailReply::Status),true))
            }
            #[cfg(test)]Read{scope}=>{self.detail_scope(&scope)?;Ok((self.owner_detail.as_ref().unwrap().read().map(DetailReply::Read),false))}
            State{scope}=>{
                if self.owner_headers.scope().as_ref()!=Some(&scope){return Err(STALE)}
                let state=if let Some(host)=&self.owner_detail{self.detail_scope(&scope)?;host.state()}
                else{DetailStatus{scope,enabled:false,parent_pair:None,registry_incarnation:None,pending:None,mounted:None,terminal:None}};
                Ok((Ok(DetailReply::State(state)),false))
            }
            ReadChild{token}=>{self.detail_scope(token.parent())?;Ok((self.owner_detail.as_ref().unwrap().read_child(&token).map(DetailReply::Child),false))}
            Cancel{token}=>{
                self.detail_scope(token.parent())?;self.owner_headers.check_thread(token.parent(),thread)?;
                self.owner_detail.as_mut().unwrap().cancel(&token,Some(DetailTerminalKind::Cancelled))?;Ok((Ok(DetailReply::Status),true))
            }
            Resolve{token,header,snapshot}=>{
                let parent=token.parent().clone();self.detail_scope(&parent)?;self.owner_headers.check_thread(&parent,thread)?;
                if self.owner_detail.as_ref().unwrap().registry.pending_token()!=Some(&token){return Err(STALE)}
                // Exact same parent live native context on the owner turn.
                let allocation:Result<(NativeLease,u64,u64,String),Code>=(||{
                    let lease=self.header_live_lease(&parent.instance.root)?;self.owner_headers.check_bound_native(&parent,Some(lease),self.stamp.epoch)?;
                    self.detail_parent_current(&parent)?;
                    let generation=reserve_generation(&DOCUMENT_GENERATIONS)?;let source_epoch=reserve_generation(&DOCUMENT_GENERATIONS)?;
                    let name=format!("__rune_detail_{generation}");
                    if self.tree.as_mut().and_then(|root|root.find(&name,false)).is_some(){return Err(INVALID_SCHEMA)}
                    Ok((lease,generation,source_epoch,name))
                })();
                let host=self.owner_detail.as_mut().unwrap();let result=match allocation{
                    Ok((lease,generation,source_epoch,name))=>host.resolve(&mut self.owner_headers,token,header,snapshot,lease,self.stamp.epoch,generation,source_epoch,name,now),
                    Err(code)=>{host.cancel(&token,Some(DetailTerminalKind::Rejected))?;Err(code)}
                };
                Ok((result.map(|_|DetailReply::Status),true))
            }
            Adopt{token,publication}=>{
                let parent=token.parent().clone();self.detail_scope(&parent)?;self.owner_headers.check_thread(&parent,thread)?;
                let lease=self.header_live_lease(&parent.instance.root)?;self.owner_headers.check_bound_native(&parent,Some(lease),self.stamp.epoch)?;
                let parent_spec=self.detail_parent_current(&parent)?;
                let n=self.tree.as_mut().and_then(|root|root.find(&parent.instance.root,false)).ok_or(UNKNOWN_CONTROL)?;
                let view=self.owner_detail.as_mut().unwrap().adopt(&self.owner_headers,&token,&publication,&parent_spec)?;
                n.owner_detail_view=Some(view);self.invalidate_geometry();Ok((Ok(DetailReply::Status),true))
            }
            DiscardPending{token,publication}=>{
                let parent=token.parent().clone();self.detail_scope(&parent)?;self.owner_headers.check_thread(&parent,thread)?;
                self.owner_detail.as_mut().unwrap().discard_pending(&token,&publication)?;self.detail_clear_visual(&parent);Ok((Ok(DetailReply::Status),true))
            }
            Collapse{token,scope,expected}=>{
                let parent=token.parent().clone();self.detail_scope(&parent)?;self.owner_headers.check_thread(&parent,thread)?;
                self.owner_detail.as_mut().unwrap().collapse(&token,&scope,expected)?;self.detail_clear_visual(&parent);Ok((Ok(DetailReply::Status),true))
            }
            AckTerminal{identity}=>{
                self.detail_scope(identity.token.parent())?;self.owner_headers.check_thread(identity.token.parent(),thread)?;
                let changed=self.owner_detail.as_mut().unwrap().ack_terminal(&identity)?;Ok((Ok(DetailReply::Status),changed))
            }
            Disable{scope}=>{
                self.detail_scope(&scope)?;self.owner_headers.check_thread(&scope,thread)?;
                if !self.owner_detail.as_ref().unwrap().can_parent_change(){return Err(BUSY)}
                self.owner_detail.as_ref().unwrap().registry.release(&mut self.owner_headers)?;
                self.owner_detail=None;self.detail_clear_visual(&scope);Ok((Ok(DetailReply::Status),true))
            }
        }
    }
    #[cfg(windows)]fn detail_proof(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,intent:&DetailIntent)->Result<(),Code>{
        self.detail_scope(scope)?;
        // Same exclusive root-body receipt debt as the typed detail mutation
        // dispatch. Do not treat a new native detail gesture as a stale retry.
        if self.owner_headers.paged_holds_detail(){return Err(BUSY)}
        #[cfg(target_pointer_width="64")]if self.owner_headers.body_holds_detail(){return Err(BUSY)}
        if self.stamp!=origin{return Err(STALE)}let lease=self.header_live_lease(&scope.instance.root)?;
        if lease!=w.lease||!lease.interactive{return Err(STALE)}
        self.owner_headers.check_bound_native(scope,Some(lease),self.stamp.epoch)?;self.owner_headers.detail_drawn_matches(scope,w)?;
        let spec=self.detail_parent_current(scope)?;
        if spec.owner_header.as_ref().is_none_or(|r|r.scope!=*scope||r.pair!=w.pair){return Err(STALE)}
        let catalogue=self.owner_detail.as_ref().unwrap().catalogue();
        if catalogue.pair!=w.pair||!catalogue.matches_spec(&spec)||catalogue.intent(&intent.relation.occurrence).as_ref()!=Some(intent){return Err(STALE)}Ok(())
    }
    #[cfg(windows)]fn detail_request_intent(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,intent:&DetailIntent,now:Instant)->Result<LoadToken,Code>{
        self.header_other_idle()?;if intent.kind!=DetailIntentKind::Expand{return Err(STALE)}
        self.detail_proof(scope,origin,w,intent)?;
        let host=self.owner_detail.as_mut().unwrap();let token=host.registry.request(&self.owner_headers,&intent.relation.occurrence,&intent.relation.slot)?;host.load_started=Some(now);
        self.detail_publish_projection(scope);Ok(token)
    }
    #[cfg(all(windows,test))]fn detail_request_from_drawn(&mut self,scope:&Scope,origin:ViewStamp,w:Drawn,occurrence:&str,slot:&str,now:Instant)->Result<LoadToken,Code>{
        self.detail_scope(scope)?;self.header_other_idle()?;let intent=self.owner_detail.as_ref().unwrap().catalogue().intent(occurrence).filter(|i|i.relation.slot==slot).ok_or(STALE)?;
        self.detail_request_intent(scope,origin,w,&intent,now)
    }

}
impl RuneHost{
    pub(crate) fn detail_internal_exchange(&self,r:DetailRequest)->Result<DetailReply,Code>{
        let thread=std::thread::current().id();let callback=super::in_callback();let now=Instant::now();let queue=self.queue.clone();
        self.run(move|s|{
            if matches!(&r,DetailRequest::Enable{..}){queue.owner_header_possible.store(true,Ordering::Release)}
            let result=s.mutate_if(false,|s|s.detail_dispatch(r,thread,callback,now));
            queue.owner_header_possible.store(!s.headers_can_detach(),Ordering::Release);result
        })?
    }
}
#[cfg(windows)]impl super::GuiClient{
    /// Actual native pointer lane supplies only its earned exact marker and
    /// current Drawn. Expanding emits one owner read; cancellation/collapse
    /// are read-only lifecycle mutations and retain exact terminal debt.
    pub(crate) fn detail_toggle(&self,scope:Scope,origin:ViewStamp,w:Drawn,intent:DetailIntent,now:Instant)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;
        match intent.kind.clone(){
            DetailIntentKind::Expand=>{
                if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
                let name=scope.instance.root.clone();let token=e.queue.run(move|s|s.mutate(false,|s|s.detail_request_intent(&scope,origin,w,&intent,now)))?;
                Self::deliver_detail_token(&e,&name,token,|r|serde_json::to_string(r).map_err(|_|INVALID_SCHEMA))
            }
            kind=>{
                let thread=std::thread::current().id();let callback=super::in_callback();
                let request=match kind{
                    DetailIntentKind::Cancel(token)=>DetailRequest::Cancel{token},
                    DetailIntentKind::Collapse{token,publication}=>DetailRequest::Collapse{token,scope:publication.scope,expected:publication.actual},
                    DetailIntentKind::Expand=>unreachable!(),
                };
                let result=e.queue.run(move|s|s.mutate_if(false,|s|{s.detail_proof(&scope,origin,w,&intent)?;s.detail_dispatch(request,thread,callback,now)}))??;
                match result{DetailReply::Status=>Ok(()),_=>Err(HOST_ERROR)}
            }
        }
    }
    fn deliver_detail_token(e:&super::GuiEndpoint,name:&str,token:LoadToken,encode:impl FnOnce(&LoadToken)->Result<String,Code>)->Result<(),Code>{
        let delivered=encode(&token).and_then(|payload|e.events.emit(name,"table_detail_load",&payload));
        if let Err(code)=delivered{
            e.queue.run(move|s|s.mutate(false,|s|{let scope=token.parent().clone();s.detail_scope(&scope)?;s.owner_detail.as_mut().unwrap().cancel(&token,None)?;s.detail_publish_projection(&scope);Ok(())}))?;
            return Err(code)
        }Ok(())
    }
    #[cfg(test)]pub(crate) fn detail_offer_internal(&self,scope:Scope,origin:ViewStamp,w:Drawn,occurrence:String,slot:String,now:Instant)->Result<(),Code>{
        self.deliver_detail_internal(scope,origin,w,occurrence,slot,now,|r|serde_json::to_string(r).map_err(|_|INVALID_SCHEMA))
    }
    #[cfg(test)]pub(super) fn deliver_detail_internal(&self,scope:Scope,origin:ViewStamp,w:Drawn,occurrence:String,slot:String,now:Instant,
        encode:impl FnOnce(&LoadToken)->Result<String,Code>)->Result<(),Code>{
        let e=self.0.upgrade().ok_or(HOST_ERROR)?;if e.events.callback.is_none(){return Err(crate::NO_CALLBACK)}
        let name=scope.instance.root.clone();let token=e.queue.run(move|s|s.mutate(false,|s|s.detail_request_from_drawn(&scope,origin,w,&occurrence,&slot,now)))?;
        Self::deliver_detail_token(&e,&name,token,encode)
    }
}
