// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! One exact complete flat facet read/terminal ledger, separate from source Apply.
//! Held in test-only module until actual root worker/Native Drawn route is wired.
use super::{bounded_named,named,text,Action,FilterCommitted,FilterOperator,HeaderRender,PairStamp,Scope};
use super::filter::{FacetSelector,FacetMode,FilterProjection,FacetSelection,valid_fingerprint,MAX_FACET_RULES,MAX_FACET_TEXT,MAX_FACET_JSON};
use crate::{Code,BUSY,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED,owner_cell::valid_key};
use serde::{Deserialize,Deserializer,Serialize};
use std::collections::HashSet;
const MAX_CONTROL:usize=64*1024;
const MAX_COMBINED_JSON:usize=8*1024*1024;
const MAX_COMBINED_TEXT:usize=1_048_576;
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
fn nullable_publication<'de,D:Deserializer<'de>>(d:D)->Result<Option<FacetPublicationId>,D::Error>{
    Option::<crate::owner_cell_wire::Object<FacetPublicationId>>::deserialize(d).map(|x|x.map(|o|o.0))
}
fn nodes<'de,D:Deserializer<'de>>(d:D)->Result<Vec<FacetNode>,D::Error>{bounded_named::<D,FacetNode,MAX_FACET_RULES>(d)}
fn touched<'de,D:Deserializer<'de>>(d:D)->Result<Vec<String>,D::Error>{super::bounded::<D,String,MAX_FACET_RULES>(d)}
fn encoded<T:Serialize>(v:&T,max:usize)->Result<usize,Code>{let n=serde_json::to_vec(v).map_err(|_|INVALID_SCHEMA)?.len();if n>max{Err(OUT_OF_RANGE)}else{Ok(n)}}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetToken{
    #[serde(deserialize_with="named")]pub scope:Scope,
    #[serde(deserialize_with="named")]pub pair:PairStamp,
    pub column:String,pub grouping_id:String,pub catalog_revision:u64,pub catalog_fingerprint:String,pub nonce:u64,
}
impl FacetToken{
    pub(crate) fn valid(&self)->bool{self.scope.valid()&&self.pair.valid()&&self.pair.body.source_epoch==self.scope.owner_incarnation&&valid_key(&self.column)&&valid_key(&self.grouping_id)&&self.catalog_revision!=0&&valid_fingerprint(&self.catalog_fingerprint)&&self.nonce!=0}
    fn projection<'a>(&self,view:&'a HeaderRender)->Result<&'a FilterProjection,Code>{
        if !self.valid()||self.scope!=view.scope||self.pair!=view.pair{return Err(STALE)}
        let p=view.header.column(&self.column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(STALE)?;
        let d=p.distinct_values.as_ref().ok_or(STALE)?;
        if d.grouping_id!=self.grouping_id||d.catalog_revision!=self.catalog_revision||d.catalog_fingerprint!=self.catalog_fingerprint||
            matches!(&p.committed,FilterCommitted::Opaque){return Err(STALE)}
        Ok(p)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetNode{
    pub key:String,#[serde(deserialize_with="named")]pub selector:FacetSelector,pub caption:String,pub enabled:bool,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="present")]pub row_count:Option<u64>,
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetPage{
    pub complete:bool,pub catalog_fingerprint:String,pub total:u32,
    #[serde(deserialize_with="nodes")]pub nodes:Vec<FacetNode>,
}
impl FacetPage{
    fn text_count(&self)->Result<usize,Code>{
        let mut total=0;text(&self.catalog_fingerprint,&mut total)?;
        for n in &self.nodes{text(&n.key,&mut total)?;text(&n.caption,&mut total)?;n.selector.count_text(&mut total)?}
        if total>MAX_FACET_TEXT{return Err(OUT_OF_RANGE)}Ok(total)
    }
    pub(crate) fn validate(&self,t:&FacetToken,view:&HeaderRender)->Result<(),Code>{
        let p=t.projection(view)?;let policy=p.policy.as_ref().ok_or(INVALID_SCHEMA)?;
        if !self.complete||self.catalog_fingerprint!=t.catalog_fingerprint||self.total as usize!=self.nodes.len(){return Err(INVALID_SCHEMA)}
        if self.nodes.len()>MAX_FACET_RULES{return Err(OUT_OF_RANGE)}
        let mut keys=HashSet::new();let mut selectors=Vec::with_capacity(self.nodes.len());
        for n in &self.nodes{
            if !valid_key(&n.key)||!keys.insert(&n.key)||n.caption.is_empty()||n.caption.contains('\0')||!n.selector.permitted(policy){return Err(INVALID_SCHEMA)}
            n.selector.validate()?;selectors.push(&n.selector);
        }
        selectors.sort_by(|a,b|a.canonical_cmp(b));
        if selectors.windows(2).any(|w|w[0].canonical_cmp(w[1])==std::cmp::Ordering::Equal){return Err(INVALID_SCHEMA)}
        self.text_count()?;encoded(self,MAX_FACET_JSON)?;Ok(())
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetPublicationId{#[serde(deserialize_with="named")]pub token:FacetToken,pub serial:u64}
impl FacetPublicationId{pub(crate) fn valid(&self)->bool{self.serial!=0&&self.token.valid()}}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetPendingPhase{Offered,Executing}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetPending{#[serde(deserialize_with="named")]pub token:FacetToken,pub phase:FacetPendingPhase}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetPublicationPhase{PendingAdoption,Adopted}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetPublication{#[serde(deserialize_with="named")]pub identity:FacetPublicationId,pub phase:FacetPublicationPhase}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetTerminalKind{Resolved,Cancelled,Rejected,Discarded}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetTerminalIdentity{
    #[serde(deserialize_with="named")]pub token:FacetToken,pub kind:FacetTerminalKind,
    #[serde(deserialize_with="nullable_publication")]pub publication:Option<FacetPublicationId>,
}
impl FacetTerminalIdentity{
    pub(crate) fn valid(&self)->bool{self.token.valid()&&match(self.kind,&self.publication){
        (FacetTerminalKind::Resolved|FacetTerminalKind::Discarded,Some(p))=>p.valid()&&p.token==self.token,
        (FacetTerminalKind::Cancelled|FacetTerminalKind::Rejected,None)=>true,_=>false}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct FacetState{
    pub scope:Scope,pub pair:PairStamp,pub pending:Option<FacetPending>,pub publication:Option<FacetPublication>,
    pub terminal:Option<FacetTerminalIdentity>,pub last_ack:Option<FacetTerminalIdentity>,
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct FacetPageReply<'a>{pub publication:&'a FacetPublicationId,pub page:&'a FacetPage}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum FacetIntent{Selection,MatchNone,Clear}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FacetWitness{
    #[serde(deserialize_with="named")]pub publication:FacetPublicationId,pub draft_revision:u64,pub intent:FacetIntent,
    #[serde(deserialize_with="touched")]pub touched_keys:Vec<String>,
}
impl FacetWitness{
    pub(crate) fn valid(&self)->bool{self.publication.valid()&&self.draft_revision!=0&&self.touched_keys.len()<=MAX_FACET_RULES&&
        self.touched_keys.iter().all(|k|valid_key(k))&&self.touched_keys.windows(2).all(|w|w[0].as_bytes()<w[1].as_bytes())&&
        (self.intent==FacetIntent::Selection||self.touched_keys.is_empty())}
}
struct StoredPage{publication:FacetPublication,page:FacetPage}
/// Caller MUST prove current root actual lease/Drawn/callback phase. The pure
/// ledger does not synthesize either actual native hit or provider read.
#[derive(Default)]
pub(crate) struct FacetBook{
    serial:u64,pending:Option<FacetPending>,stored:Option<StoredPage>,terminal:Option<FacetTerminalIdentity>,last_ack:Option<FacetTerminalIdentity>,
    retired_page:bool,held:Option<FacetWitness>,
}
impl FacetBook{
    fn next(&self)->Result<u64,Code>{self.serial.checked_add(1).ok_or(OUT_OF_RANGE)}
    pub(crate) fn state(&self,view:&HeaderRender)->Result<FacetState,Code>{
        if self.pending.as_ref().is_some_and(|p|p.token.scope!=view.scope)||
            self.stored.as_ref().is_some_and(|p|p.publication.identity.token.scope!=view.scope)||
            self.terminal.as_ref().is_some_and(|t|t.token.scope!=view.scope)||
            self.last_ack.as_ref().is_some_and(|t|t.token.scope!=view.scope){return Err(STALE)}
        let s=FacetState{scope:view.scope.clone(),pair:view.pair,pending:self.pending.clone(),publication:self.stored.as_ref().map(|p|p.publication.clone()),terminal:self.terminal.clone(),last_ack:self.last_ack.clone()};
        encoded(&s,MAX_CONTROL)?;Ok(s)
    }
    pub(crate) fn blocks_column(&self,column:&str)->bool{
        self.pending.as_ref().is_some_and(|p|p.token.column==column)||
        self.terminal.as_ref().is_some_and(|t|t.token.column==column)||
        self.stored.as_ref().is_some_and(|p|p.publication.identity.token.column==column&&p.publication.phase==FacetPublicationPhase::PendingAdoption)
    }
    pub(crate) fn has_page(&self)->bool{self.stored.is_some()}
    pub(crate) fn mutation_held(&self)->bool{self.held.is_some()}
    pub(crate) fn display(&self,view:&HeaderRender)->Option<(FacetPublicationId,FacetPage)>{
        let p=self.ready_page(view).ok()?;Some((p.publication.identity.clone(),p.page.clone()))
    }
    pub(crate) fn reserve_receipt(&self,view:&HeaderRender,r:&super::Receipt)->Result<(),Code>{
        let p=self.ready_page(view)?;
        let receipt=encoded(r,MAX_FACET_JSON)?;
        let page=encoded(&FacetPageReply{publication:&p.publication.identity,page:&p.page},MAX_FACET_JSON)?;
        let draft=encoded(&r.action,MAX_FACET_JSON)?;
        let state=encoded(&self.state(view)?,MAX_CONTROL)?;
        if receipt.checked_add(page).and_then(|n|n.checked_add(draft)).and_then(|n|n.checked_add(state)).is_none_or(|n|n>MAX_COMBINED_JSON){return Err(OUT_OF_RANGE)}
        let mut total=p.page.text_count()?;
        let token=&p.publication.identity.token;
        // Page envelope, current adoption record and acknowledged token/
        // publication, witness token and root receipt scope: bounded copies.
        for _ in 0..5{
            text(&token.scope.instance.root,&mut total)?;text(&token.column,&mut total)?;
            text(&token.grouping_id,&mut total)?;text(&token.catalog_fingerprint,&mut total)?;
        }
        text(&r.scope.instance.root,&mut total)?;
        if let Some(w)=&r.facet_witness{for k in &w.touched_keys{text(k,&mut total)?}}
        match &r.action{
            Action::ApplyFilter{column,criterion}=>{
                for _ in 0..2{
                    text(column,&mut total)?;text(&criterion.column,&mut total)?;
                    if let Some(s)=&criterion.selection{text(&s.grouping_id,&mut total)?;for rule in &s.rules{rule.selector.count_text(&mut total)?}}
                }
            }
            Action::ClearFilter{column}=>{text(column,&mut total)?;text(column,&mut total)?}
            _=>return Err(INVALID_SCHEMA)
        }
        if total>MAX_COMBINED_TEXT{return Err(OUT_OF_RANGE)}Ok(())
    }
    pub(crate) fn debt(&self)->bool{self.pending.is_some()||self.terminal.is_some()||self.held.is_some()||
        self.stored.as_ref().is_some_and(|p|p.publication.phase==FacetPublicationPhase::PendingAdoption)}
    pub(crate) fn offer(&mut self,view:&HeaderRender,column:&str)->Result<FacetToken,Code>{
        if self.debt()||self.stored.is_some(){return Err(BUSY)}
        let p=view.header.column(column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(UNSUPPORTED)?;
        let d=p.distinct_values.as_ref().ok_or(UNSUPPORTED)?;
        let t=FacetToken{scope:view.scope.clone(),pair:view.pair,column:column.into(),grouping_id:d.grouping_id.clone(),catalog_revision:d.catalog_revision,catalog_fingerprint:d.catalog_fingerprint.clone(),nonce:self.next()?};
        t.projection(view)?;encoded(&t,MAX_CONTROL)?;
        self.serial=t.nonce;self.pending=Some(FacetPending{token:t.clone(),phase:FacetPendingPhase::Offered});Ok(t)
    }
    pub(crate) fn begin(&mut self,t:&FacetToken,view:&HeaderRender)->Result<(),Code>{
        t.projection(view)?;
        let p=self.pending.as_mut().filter(|p|p.token==*t).ok_or(STALE)?;
        if p.phase==FacetPendingPhase::Offered{p.phase=FacetPendingPhase::Executing;self.last_ack=None}
        Ok(())
    }
    pub(crate) fn resolve(&mut self,t:&FacetToken,page:FacetPage,view:&HeaderRender)->Result<FacetPublicationId,Code>{
        if !self.pending.as_ref().is_some_and(|p|p.token==*t&&p.phase==FacetPendingPhase::Executing)||self.stored.is_some()||self.terminal.is_some(){return Err(STALE)}
        page.validate(t,view)?;
        let id=FacetPublicationId{token:t.clone(),serial:self.next()?};
        encoded(&FacetPageReply{publication:&id,page:&page},MAX_FACET_JSON)?;
        self.serial=id.serial;self.pending=None;self.retired_page=false;
        self.stored=Some(StoredPage{publication:FacetPublication{identity:id.clone(),phase:FacetPublicationPhase::PendingAdoption},page});Ok(id)
    }
    pub(crate) fn page(&self,id:&FacetPublicationId)->Result<FacetPageReply<'_>,Code>{
        let p=self.stored.as_ref().filter(|p|p.publication.identity==*id).ok_or(STALE)?;
        Ok(FacetPageReply{publication:&p.publication.identity,page:&p.page})
    }
    pub(crate) fn adopt(&mut self,id:&FacetPublicationId,view:&HeaderRender)->Result<(),Code>{
        id.token.projection(view)?;
        let p=self.stored.as_mut().filter(|p|p.publication.identity==*id&&!self.retired_page).ok_or(STALE)?;
        if p.publication.phase==FacetPublicationPhase::Adopted{return Ok(())}
        if self.terminal.is_some()||self.pending.is_some(){return Err(STALE)}
        self.terminal=Some(FacetTerminalIdentity{token:id.token.clone(),kind:FacetTerminalKind::Resolved,publication:Some(id.clone())});
        p.publication.phase=FacetPublicationPhase::Adopted;Ok(())
    }
    fn terminate_pending(&mut self,t:&FacetToken,kind:FacetTerminalKind)->Result<(),Code>{
        if self.terminal.is_some()||!self.pending.as_ref().is_some_and(|p|p.token==*t){return Err(STALE)}
        self.pending=None;self.terminal=Some(FacetTerminalIdentity{token:t.clone(),kind,publication:None});Ok(())
    }
    pub(crate) fn reject(&mut self,t:&FacetToken)->Result<(),Code>{
        if !self.pending.as_ref().is_some_and(|p|p.token==*t&&p.phase==FacetPendingPhase::Executing){return Err(STALE)}
        self.terminate_pending(t,FacetTerminalKind::Rejected)
    }
    pub(crate) fn cancel(&mut self,t:&FacetToken)->Result<(),Code>{
        if self.held.is_some(){return Err(BUSY)}
        if self.pending.is_some(){return self.terminate_pending(t,FacetTerminalKind::Cancelled)}
        if self.terminal.is_some(){return Err(STALE)}
        let p=self.stored.as_ref().filter(|p|p.publication.identity.token==*t&&p.publication.phase==FacetPublicationPhase::PendingAdoption).ok_or(STALE)?;
        self.terminal=Some(FacetTerminalIdentity{token:t.clone(),kind:FacetTerminalKind::Discarded,publication:Some(p.publication.identity.clone())});
        self.retired_page=true;Ok(())
    }
    /// Local native negative-only close when no positive Drawn is available.
    /// Retire an exactly acknowledged adopted page, not its explicit Resolved
    /// ACK tombstone. Never create a second terminal, admit a source action,
    /// or cancel the held root receipt/owner read over a foreign old token.
    #[cfg(any(windows,test))]
    pub(crate) fn cancel_local(&mut self,t:&FacetToken)->Result<(),Code>{
        if self.held.is_some(){return Err(BUSY)}
        if self.pending.is_some(){return self.cancel(t)}
        if self.terminal.is_some()||self.retired_page{return Err(STALE)}
        let p=self.stored.as_ref().filter(|p|p.publication.identity.token==*t).ok_or(STALE)?;
        if p.publication.phase==FacetPublicationPhase::PendingAdoption{return self.cancel(t)}
        if p.publication.phase!=FacetPublicationPhase::Adopted||
            !self.last_ack.as_ref().is_some_and(|a|a.kind==FacetTerminalKind::Resolved&&a.token==*t&&a.publication.as_ref()==Some(&p.publication.identity)){return Err(STALE)}
        self.stored=None;Ok(())
    }
    /// Only caller's positively undelivered callback, before accepted Begin.
    /// Never replaces prior explicitly acknowledged terminal tombstone.
    pub(crate) fn reject_undelivered(&mut self,t:&FacetToken)->Result<(),Code>{
        if !self.pending.as_ref().is_some_and(|p|p.token==*t&&p.phase==FacetPendingPhase::Offered){return Err(STALE)}
        self.pending=None;Ok(())
    }
    pub(crate) fn ack(&mut self,term:&FacetTerminalIdentity)->Result<(),Code>{
        if !term.valid(){return Err(INVALID_SCHEMA)}
        if self.last_ack.as_ref()==Some(term){return Ok(())}
        if self.terminal.as_ref()!=Some(term){return Err(STALE)}
        self.terminal=None;self.last_ack=Some(term.clone());
        if term.kind!=FacetTerminalKind::Resolved||self.retired_page{self.stored=None;self.retired_page=false}
        Ok(())
    }
    fn ready_page(&self,view:&HeaderRender)->Result<&StoredPage,Code>{
        if self.debt()||self.retired_page{return Err(BUSY)}
        let p=self.stored.as_ref().ok_or(STALE)?;
        if p.publication.phase!=FacetPublicationPhase::Adopted||
            !self.last_ack.as_ref().is_some_and(|a|a.kind==FacetTerminalKind::Resolved&&a.publication.as_ref()==Some(&p.publication.identity)){return Err(STALE)}
        p.publication.identity.token.projection(view)?;Ok(p)
    }
    pub(crate) fn invalidate(&mut self){
        if self.held.is_some(){return} // actual root terminal must release exactly
        if let Some(t)=self.pending.as_ref().map(|p|p.token.clone()){let _=self.cancel(&t);return}
        if let Some(p)=self.stored.as_ref(){
            if p.publication.phase==FacetPublicationPhase::PendingAdoption&&self.terminal.is_none(){
                let t=p.publication.identity.token.clone();let _=self.cancel(&t);
            }else if self.terminal.is_some(){self.retired_page=true}else{self.stored=None;self.retired_page=false}
        }
    }
    /// Internal only. The native local draft actor must supply exact actual
    /// touched enabled-marker witnesses and current actual Drawn, not decoded
    /// caller data. This ledger checks complete immutable page/criterion delta.
    pub(crate) fn hold_action(&mut self,view:&HeaderRender,action:&Action,w:FacetWitness)->Result<(),Code>{
        let p=self.ready_page(view)?;
        if !w.valid()||w.publication!=p.publication.identity{return Err(STALE)}
        let projection=w.publication.token.projection(view)?;
        action.validate(&view.header)?;
        let old=match &projection.committed{FilterCommitted::Absent=>None,FilterCommitted::Exact{criterion}=>criterion.selection.as_ref(),FilterCommitted::Opaque=>return Err(STALE)};
        let member=|s:Option<&FacetSelection>,n:&FacetNode|s.map_or(true,|s|{
            s.rules.binary_search_by(|r|r.selector.canonical_cmp(&n.selector)).ok().map_or(s.mode==FacetMode::Exclude,|i|s.rules[i].include)
        });
        let touched=|n:&FacetNode|w.touched_keys.binary_search_by(|k|k.as_bytes().cmp(n.key.as_bytes())).is_ok();
        for k in &w.touched_keys{if !p.page.nodes.iter().any(|n|n.enabled&&n.key==*k){return Err(INVALID_SCHEMA)}}
        let next=match(action,w.intent){
            (Action::ApplyFilter{column,criterion},FacetIntent::Selection|FacetIntent::MatchNone) if *column==w.publication.token.column&&criterion.operator==FilterOperator::FacetSet=>{
                let s=criterion.selection.as_ref().ok_or(INVALID_SCHEMA)?;
                if (w.intent==FacetIntent::MatchNone)!=(s.mode==FacetMode::MatchNone){return Err(INVALID_SCHEMA)}Some(s)
            }
            (Action::ClearFilter{column},FacetIntent::Clear) if *column==w.publication.token.column=>None,
            _=>return Err(INVALID_SCHEMA)
        };
        for n in &p.page.nodes{
            if member(old,n)!=member(next,n)&&(!n.enabled||w.intent==FacetIntent::Selection&&!touched(n)){return Err(INVALID_SCHEMA)}
        }
        if w.intent==FacetIntent::Selection{
            let next=next.ok_or(INVALID_SCHEMA)?;
            let prior=old.map_or(&[][..],|s|s.rules.as_slice());
            // Every rule addition/removal must be backed by current page
            // marker; unchanged absent/disabled historic rules remain exact.
            for r in &next.rules{if !prior.contains(r)&&!p.page.nodes.iter().any(|n|n.enabled&&touched(n)&&n.selector==r.selector){return Err(INVALID_SCHEMA)}}
            for r in prior{if !next.rules.contains(r)&&!p.page.nodes.iter().any(|n|n.enabled&&touched(n)&&n.selector==r.selector){return Err(INVALID_SCHEMA)}}
        }
        let mut total=p.page.text_count()?;
        for k in &w.touched_keys{text(k,&mut total)?}
        if let Some(s)=next{for r in &s.rules{r.selector.count_text(&mut total)?}text(&s.grouping_id,&mut total)?}
        // Prospective action/witness independent upper bound and combined page.
        let a=encoded(&(action,&w),MAX_FACET_JSON)?;
        let page=encoded(&FacetPageReply{publication:&p.publication.identity,page:&p.page},MAX_FACET_JSON)?;
        if total>MAX_COMBINED_TEXT||a.checked_add(page).is_none_or(|n|n>MAX_COMBINED_JSON){return Err(OUT_OF_RANGE)}
        self.held=Some(w);Ok(())
    }
    pub(crate) fn release_action(&mut self,w:&FacetWitness)->Result<(),Code>{
        if self.held.as_ref()!=Some(w){return Err(STALE)}
        self.held=None;self.stored=None;self.retired_page=false;Ok(())
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    use super::super::{Instance,Header,HeaderStamp,BodyStamp,FilterCriterion};
    use crate::data_nav::owner::Version;
    use serde_json::json;
    fn view()->HeaderRender{
        let h:Header=serde_json::from_value(json!({
            "stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},"columns":[{
                "key":"i:1","caption":"Value","visible":true,"mandatory":false,"eligible":true,"visibility":true,"move":false,"sort":true,
                "filter_active":false,"filter_summary":"","width_dip":120,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},
                  "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                  "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"flat","allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}}}],
            "visible_order":["i:1"],"sort":[],"presets":[],"source_total":2,"allow_zero_visible":true,"allow_multi_sort":false,"owner_summary":"","inline_filter_profile":"b1"
        })).unwrap();h.validate().unwrap();
        let scope=Scope{instance:Instance{root:"Grid".into(),path:vec![]},lease:1,owner_incarnation:1,attachment:2,document_generation:1};
        let pair=PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},body:BodyStamp{version:Version{generation:1,revision:2},data_epoch:2,source_epoch:1}};
        HeaderRender::new(scope,pair,h)
    }
    fn page()->FacetPage{serde_json::from_value(json!({"complete":true,"catalog_fingerprint":"a".repeat(64),"total":3,
        "nodes":[{"key":"s:YQ","selector":{"kind":"value","value":{"kind":"text","value":"a"}},"caption":"A","enabled":true,"row_count":2},
                 {"key":"s:bnVsbA","selector":{"kind":"value","value":{"kind":"null"}},"caption":"(Null)","enabled":false},
                 {"key":"s:ZW1wdHk","selector":{"kind":"value","value":{"kind":"text","value":""}},"caption":"(Empty)","enabled":true,"row_count":0}]})).unwrap()}
    fn adopted(b:&mut FacetBook,h:&HeaderRender)->FacetPublicationId{
        let t=b.offer(h,"i:1").unwrap();b.begin(&t,h).unwrap();let id=b.resolve(&t,page(),h).unwrap();
        assert_eq!(b.page(&id).unwrap().page,&page());b.adopt(&id,h).unwrap();
        let term=b.state(h).unwrap().terminal.unwrap();b.ack(&term).unwrap();id
    }
    fn action(mode:&str,values:&[serde_json::Value])->Action{
        let c:FilterCriterion=serde_json::from_value(json!({"column":"i:1","operator":"facet_set","values":[],"selection":{"mode":mode,"grouping_id":"s:Z3JvdXA",
            "rules":values.iter().map(|v|json!({"selector":{"kind":"value","value":v},"include":mode=="include"})).collect::<Vec<_>>()}})).unwrap();
        Action::ApplyFilter{column:"i:1".into(),criterion:c}
    }
    fn w(id:&FacetPublicationId,intent:FacetIntent,keys:&[&str])->FacetWitness{
        FacetWitness{publication:id.clone(),draft_revision:1,intent,touched_keys:keys.iter().map(|s|(*s).into()).collect()}
    }
    #[test]
    fn facet_complete_page_rejects_incomplete_false_fingerprint_duplicate_and_null_count(){
        let h=view();let mut b=FacetBook::default();let t=b.offer(&h,"i:1").unwrap();b.begin(&t,&h).unwrap();
        let p=page();p.validate(&t,&h).unwrap();
        let mut bad=p.clone();bad.complete=false;assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        let mut bad=p.clone();bad.total=2;assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        let mut bad=p.clone();bad.catalog_fingerprint="b".repeat(64);assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        let mut bad=p.clone();bad.nodes[1].selector=bad.nodes[0].selector.clone();assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        let mut bad=p.clone();bad.nodes[1].key=bad.nodes[0].key.clone();assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        let mut bad=p.clone();bad.nodes[1].caption="\0".into();assert_eq!(b.resolve(&t,bad,&h),Err(INVALID_SCHEMA));
        // JSON escape spelling aliases decode to identical typed payload;
        // duplicate selector remains invalid even with distinct node keys.
        let escaped:FacetPage=serde_json::from_str(r#"{"complete":true,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","total":2,"nodes":[{"key":"s:YQ","selector":{"kind":"value","value":{"kind":"text","value":"a"}},"caption":"A","enabled":true},{"key":"s:Yg","selector":{"kind":"value","value":{"kind":"text","value":"\u0061"}},"caption":"Alias","enabled":true}]}"#).unwrap();
        assert_eq!(b.resolve(&t,escaped,&h),Err(INVALID_SCHEMA));
        let mut raw=serde_json::to_value(&p).unwrap();raw["nodes"][0]["row_count"]=json!(null);
        assert!(serde_json::from_value::<FacetPage>(raw).is_err());
        let id=b.resolve(&t,p,&h).unwrap();assert!(b.debt());assert_eq!(b.page(&id).unwrap().page.nodes[2].row_count,Some(0));
        assert_eq!(b.page(&id).unwrap().page.nodes[1].row_count,None);
    }
    #[test]
    fn facet_actor_exact_ack_loss_undelivered_and_stale_pair(){
        let h=view();let mut b=FacetBook::default();let t=b.offer(&h,"i:1").unwrap();assert_eq!(b.offer(&h,"i:1"),Err(BUSY));
        b.begin(&t,&h).unwrap();b.begin(&t,&h).unwrap();let id=b.resolve(&t,page(),&h).unwrap();
        assert_eq!(b.resolve(&t,page(),&h),Err(STALE));b.adopt(&id,&h).unwrap();b.adopt(&id,&h).unwrap();
        let terminal=b.state(&h).unwrap().terminal.unwrap();let mut wrong=terminal.clone();wrong.token.nonce+=1;
        assert_eq!(b.ack(&wrong),Err(INVALID_SCHEMA));assert!(b.debt());
        b.ack(&terminal).unwrap();b.ack(&terminal).unwrap();assert!(!b.debt());b.ready_page(&h).unwrap();b.cancel_local(&t).unwrap();
        let next=b.offer(&h,"i:1").unwrap();assert_eq!(b.state(&h).unwrap().last_ack,Some(terminal.clone()));
        b.reject_undelivered(&next).unwrap();b.ack(&terminal).unwrap();
        let next=b.offer(&h,"i:1").unwrap();b.begin(&next,&h).unwrap();assert!(b.state(&h).unwrap().last_ack.is_none());
        let mut newer=h.clone();newer.pair.body.version.revision+=1;newer.pair.body.data_epoch+=1;
        assert_eq!(b.resolve(&next,page(),&newer),Err(STALE));b.invalidate();assert!(b.debt());
        let end=b.state(&newer).unwrap().terminal.unwrap();assert_eq!(end.kind,FacetTerminalKind::Cancelled);
        assert_eq!(b.resolve(&next,page(),&newer),Err(STALE));b.ack(&end).unwrap();assert!(!b.debt());
        let mut foreign=newer;foreign.scope.lease+=1;assert!(b.state(&foreign).is_err());
    }
    #[test]
    fn facet_actor_exact_discard_and_reject_terminal(){
        let h=view();let mut b=FacetBook::default();
        let t=b.offer(&h,"i:1").unwrap();assert_eq!(b.reject(&t),Err(STALE));b.begin(&t,&h).unwrap();b.reject(&t).unwrap();
        let end=b.state(&h).unwrap().terminal.unwrap();assert_eq!(end.kind,FacetTerminalKind::Rejected);assert!(end.publication.is_none());b.ack(&end).unwrap();
        let t=b.offer(&h,"i:1").unwrap();b.begin(&t,&h).unwrap();let id=b.resolve(&t,page(),&h).unwrap();
        b.cancel(&t).unwrap();assert_eq!(b.adopt(&id,&h),Err(STALE));let end=b.state(&h).unwrap().terminal.unwrap();
        assert_eq!(end.kind,FacetTerminalKind::Discarded);assert_eq!(end.publication,Some(id.clone()));assert_eq!(b.page(&id).unwrap().page,&page());
        b.ack(&end).unwrap();assert!(!b.debt());assert_eq!(b.page(&id).err(),Some(STALE));
        let mut raw=serde_json::to_value(&end).unwrap();raw.as_object_mut().unwrap().remove("publication");
        assert!(serde_json::from_value::<FacetTerminalIdentity>(raw).is_err());
    }
    #[test]
    fn facet_actor_local_negative_adopted_discard_exact_ack_and_held_guard(){
        let h=view();let mut b=FacetBook::default();
        let t=b.offer(&h,"i:1").unwrap();b.begin(&t,&h).unwrap();let id=b.resolve(&t,page(),&h).unwrap();
        b.adopt(&id,&h).unwrap();let end=b.state(&h).unwrap().terminal.unwrap();
        // Neither wire nor internal local cancel may erase unacknowledged debt.
        assert_eq!(b.cancel_local(&t),Err(STALE));assert!(b.debt());assert!(b.page(&id).is_ok());
        b.ack(&end).unwrap();assert_eq!(b.cancel(&t),Err(STALE)); // unchanged tagged Cancel
        let mut foreign=t.clone();foreign.nonce+=1;
        assert_eq!(b.cancel_local(&foreign),Err(STALE));assert!(b.page(&id).is_ok());
        b.cancel_local(&t).unwrap();assert!(b.page(&id).is_err());assert!(!b.debt());
        assert_eq!(b.state(&h).unwrap().last_ack,Some(end.clone()));assert!(b.state(&h).unwrap().terminal.is_none());
        b.ack(&end).unwrap();assert_eq!(b.cancel_local(&t),Err(STALE));
        let newer=adopted(&mut b,&h);assert_ne!(newer.token,t);
        assert_eq!(b.cancel_local(&t),Err(STALE));assert!(b.page(&newer).is_ok());
        let exclude=action("exclude",&[json!({"kind":"text","value":"a"})]);
        let witness=w(&newer,FacetIntent::Selection,&["s:YQ"]);
        b.hold_action(&h,&exclude,witness.clone()).unwrap();
        assert_eq!(b.cancel_local(&newer.token),Err(BUSY));assert!(b.page(&newer).is_ok());
        b.release_action(&witness).unwrap();assert!(!b.debt());
    }
    #[test]
    fn facet_actor_only_exact_enabled_changed_leaf_and_no_global_disabled_bypass(){
        let h=view();let mut b=FacetBook::default();let id=adopted(&mut b,&h);
        let exclude=action("exclude",&[json!({"kind":"text","value":"a"})]);
        assert_eq!(b.hold_action(&h,&exclude,w(&id,FacetIntent::Selection,&[])),Err(INVALID_SCHEMA));
        assert_eq!(b.hold_action(&h,&exclude,w(&id,FacetIntent::Selection,&["s:bnVsbA"])),Err(INVALID_SCHEMA));
        let null=action("exclude",&[json!({"kind":"null"})]);
        assert_eq!(b.hold_action(&h,&null,w(&id,FacetIntent::Selection,&["s:bnVsbA"])),Err(INVALID_SCHEMA));
        let none=action("match_none",&[]);assert_eq!(b.hold_action(&h,&none,w(&id,FacetIntent::MatchNone,&[])),Err(INVALID_SCHEMA));
        let witness=w(&id,FacetIntent::Selection,&["s:YQ"]);b.hold_action(&h,&exclude,witness.clone()).unwrap();
        assert!(b.debt());b.invalidate();assert_eq!(b.page(&id).unwrap().page,&page());
        assert_eq!(b.hold_action(&h,&exclude,witness.clone()),Err(BUSY));let mut wrong=witness.clone();wrong.draft_revision+=1;
        assert_eq!(b.release_action(&wrong),Err(STALE));b.release_action(&witness).unwrap();assert!(!b.debt());assert_eq!(b.page(&id).err(),Some(STALE));
    }
}
