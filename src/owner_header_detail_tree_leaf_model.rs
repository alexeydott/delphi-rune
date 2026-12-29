// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Held TEST-ONLY C2 leaf transaction model. No wire, native marker, private
//! Book, source Apply, or production admission. Logical evidence below must
//! eventually be supplied by the actual worker/owner, never by a wire bool.
use super::*;
use super::super::{Header,HeaderColumn,HeaderStamp,BodyStamp,FilterCriterion,
    FilterCommitted,FilterOperator,FilterProfile,FilterProjection,FilterScalar,
    body::{BodyTarget,SelectionMode},filter::{FilterEditor,FilterPolicy,FilterValueKind,FilterEntry,FilterEmpty}};
use crate::data_nav::owner::Version;

const LEAF_READ_CAP:usize=8*1024*1024;
const LEAF_CATALOGUE_CAP:usize=2*1024*1024;
const LEAF_REPLACE_CEILING:usize=LEAF_READ_CAP+LEAF_CATALOGUE_CAP+CONTROL_CHARGE;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum FamilyMode{PassiveV1,InteractiveV2}
#[derive(Clone,Debug,PartialEq,Eq)]
struct LogicalRow{key:String,cells:Vec<String>,style:String}
// Presentation facts are logical detached test evidence, not a native Pair
// or serialized readback. A live worker must validate the actual full Pair.
#[derive(Clone,Debug,PartialEq)]
struct LeafView{
    mount:Publication,pair:PairStamp,header:Header,rows:Vec<LogicalRow>,body_style:String,
    relations:Vec<Relation>,interactive:bool,selection_mode:SelectionMode,clear_selection:bool,
    selection:Option<BodyTarget>,selection_epoch:u64,prepared_read_bytes:usize,
}
impl LeafView{
    fn scope(&self)->&BranchScope{&self.mount.scope}
    fn catalogue(&self)->Result<Catalogue,Code>{
        Catalogue::new(&self.rows.iter().map(|r|r.key.clone()).collect::<Vec<_>>(),self.relations.clone())
    }
    fn selection_present(&self,s:&BodyTarget)->bool{
        match(s,self.selection_mode){
            (BodyTarget::Row{row},SelectionMode::Row)=>self.rows.iter().any(|r|&r.key==row),
            (BodyTarget::Cell{row,column},SelectionMode::Cell)=>self.rows.iter().any(|r|&r.key==row)&&self.header.visible_order.contains(column),
            _=>false,
        }
    }
    fn validate(&self)->Result<(),Code>{
        if !self.scope().valid()||!pair_source(self.pair,self.scope().source_incarnation)||
            self.mount.token.root!=self.scope().root||self.mount.token.registry!=self.scope().registry||
            self.mount.token.path!=self.scope().path||self.header.stamp!=self.pair.header||self.selection_epoch==0{return Err(INVALID_SCHEMA)}
        self.header.validate()?;
        if self.header.columns.iter().any(|c|c.visibility||c.movable||c.sort||c.resize.is_some())||
            !self.header.presets.is_empty()||self.header.allow_multi_sort!=(self.header.sort.len()>1){return Err(UNSUPPORTED)}
        // Static owner sort terms may remain visible but never mint a sort action.
        if self.header.visible_order.is_empty(){if !self.rows.is_empty(){return Err(INVALID_SCHEMA)}}
        else if self.header.source_total!=self.rows.len()as u64{return Err(INVALID_SCHEMA)}
        if self.rows.iter().any(|r|r.cells.len()!=self.header.visible_order.len()||r.cells.iter().any(|s|s.len()>4096)){return Err(INVALID_SCHEMA)}
        let c=self.catalogue()?;
        if self.interactive{
            if self.prepared_read_bytes==0||self.prepared_read_bytes>LEAF_READ_CAP||c.charge>LEAF_CATALOGUE_CAP{return Err(OUT_OF_RANGE)}
            if self.header.columns.iter().any(|c|c.inline_filter.as_ref().is_some_and(|p|
                p.distinct_values.is_some()||p.paged_values.is_some()||
                p.policy.as_ref().is_some_and(|p|matches!(p.editor,FilterEditor::Facet|FilterEditor::OwnerRaw)))){return Err(UNSUPPORTED)}
        }else if !super::super::detail::passive_header(&self.header)||self.selection_mode!=SelectionMode::None||self.clear_selection||self.selection.is_some(){return Err(UNSUPPORTED)}
        if self.selection_mode==SelectionMode::None&&self.clear_selection||self.selection.as_ref().is_some_and(|s|!self.selection_present(s)){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    // True means a changed, typed action; false is an exact owner no-op.
    fn admit(&self,a:&LeafAction)->Result<bool,Code>{
        self.validate()?;if !self.interactive{return Err(UNSUPPORTED)}
        match a{
            LeafAction::ApplyFilter{column,criterion}=>{
                if matches!(criterion.operator,FilterOperator::FacetSet|FilterOperator::OwnerRaw)||
                    criterion.selection.is_some()||criterion.paged_selection.is_some(){return Err(UNSUPPORTED)}
                let action=a.header_action().ok_or(INVALID_SCHEMA)?;action.validate(&self.header)?;
                let c=self.header.column(column).and_then(|c|c.inline_filter.as_ref()).ok_or(INVALID_SCHEMA)?;
                Ok(!matches!(&c.committed,FilterCommitted::Exact{criterion:old}if old==criterion))
            },
            LeafAction::ClearFilter{column}=>{
                let c=self.header.column(column).filter(|c|c.visible).ok_or(INVALID_SCHEMA)?;
                let p=c.inline_filter.as_ref().ok_or(UNSUPPORTED)?;
                if !p.clear_allowed{return Err(UNSUPPORTED)}
                if matches!(&p.committed,FilterCommitted::Absent){return Ok(false)}
                a.header_action().ok_or(INVALID_SCHEMA)?.validate(&self.header)?;Ok(true)
            },
            LeafAction::Select{target}=>{
                if !self.selection_present(target){return Err(INVALID_SCHEMA)}
                Ok(self.selection.as_ref()!=Some(target))
            },
            LeafAction::ClearSelection=>{
                if !self.clear_selection||self.selection_mode==SelectionMode::None{return Err(UNSUPPORTED)}
                Ok(self.selection.is_some())
            }
        }
    }
    // Once a changed action is known, reserve only if every required
    // monotonic counter has headroom. A filter may remove an existing
    // selection, so its possible explicit clear must also be representable.
    // No-effect actions are classified before invoking this preflight.
    fn require_successor(&self,a:&LeafAction)->Result<(),Code>{
        if self.pair.body.version.revision==u64::MAX||self.pair.body.data_epoch==u64::MAX{return Err(OUT_OF_RANGE)}
        let may_change_selection=match a{
            LeafAction::ApplyFilter{..}|LeafAction::ClearFilter{..}=>{
                if self.header.stamp.filters==u64::MAX{return Err(OUT_OF_RANGE)}
                self.selection.is_some()
            },
            LeafAction::Select{..}|LeafAction::ClearSelection=>true,
        };
        if may_change_selection&&self.selection_epoch==u64::MAX{return Err(OUT_OF_RANGE)}
        Ok(())
    }
}
fn same_policy(a:&LeafView,b:&LeafView)->bool{
    a.mount==b.mount&&a.interactive==b.interactive&&a.selection_mode==b.selection_mode&&
        a.clear_selection==b.clear_selection&&a.body_style==b.body_style
}
fn epoch_for(before:&LeafView,selection:&Option<BodyTarget>)->Option<u64>{
    if &before.selection==selection{Some(before.selection_epoch)}else{before.selection_epoch.checked_add(1)}
}
// Pure comparator uses existing typed B1 Action/criterion policy and header
// transition validation. No predicate is executed here; actual source owns
// returned filtered rows. Surviving row facts/relations/order are exact.
fn action_only(before:&LeafView,after:&LeafView,a:&LeafAction)->Result<(),Code>{
    if !before.admit(a)?||!same_policy(before,after)||!successor(before.pair,after.pair){return Err(STALE)}
    after.validate()?;
    match a{
        LeafAction::Select{target}=>{
            if after.header!=before.header||after.rows!=before.rows||after.relations!=before.relations||
                after.selection.as_ref()!=Some(target)||epoch_for(before,&after.selection)!=Some(after.selection_epoch){return Err(INVALID_SCHEMA)}
        },
        LeafAction::ClearSelection=>{
            if after.header!=before.header||after.rows!=before.rows||after.relations!=before.relations||
                after.selection.is_some()||epoch_for(before,&after.selection)!=Some(after.selection_epoch){return Err(INVALID_SCHEMA)}
        },
        LeafAction::ApplyFilter{column,..}|LeafAction::ClearFilter{column}=>{
            let action=a.header_action().ok_or(INVALID_SCHEMA)?;
            let changed=after.header.changes_from(&before.header)?;
            if !action.matches_committed(&before.header,&after.header,changed)||after.header.stamp.choices!=before.header.stamp.choices{
                return Err(INVALID_SCHEMA)
            }
            // First slice explicitly preserves global metadata. Only target
            // committed criterion/its displayed summary, filter stamp and
            // actual displayed count may differ; no unrelated policy/width.
            let mut expected=before.header.clone();expected.stamp.filters=after.header.stamp.filters;
            expected.source_total=after.header.source_total;
            let c=expected.columns.iter_mut().find(|c|&c.key==column).ok_or(INVALID_SCHEMA)?;
            let n=after.header.column(column).ok_or(INVALID_SCHEMA)?;
            c.filter_active=n.filter_active;c.filter_summary=n.filter_summary.clone();
            c.inline_filter.as_mut().ok_or(INVALID_SCHEMA)?.committed=n.inline_filter.as_ref().ok_or(INVALID_SCHEMA)?.committed.clone();
            if expected!=after.header{return Err(INVALID_SCHEMA)}
            let old_surviving=before.rows.iter().filter(|r|after.rows.iter().any(|n|n.key==r.key)).map(|r|&r.key).collect::<Vec<_>>();
            let new_surviving=after.rows.iter().filter(|r|before.rows.iter().any(|n|n.key==r.key)).map(|r|&r.key).collect::<Vec<_>>();
            if old_surviving!=new_surviving{return Err(INVALID_SCHEMA)}
            for r in &before.rows{
                if let Some(n)=after.rows.iter().find(|n|n.key==r.key){
                    if n!=r||before.relations.iter().find(|x|x.occurrence==r.key)!=after.relations.iter().find(|x|x.occurrence==r.key){return Err(INVALID_SCHEMA)}
                }
            }
            let expected_selection=before.selection.as_ref().filter(|s|after.selection_present(s)).cloned();
            if after.selection!=expected_selection||epoch_for(before,&after.selection)!=Some(after.selection_epoch){return Err(INVALID_SCHEMA)}
        },
    }
    Ok(())
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct ModelMarker{branch:BranchScope,mount:Publication,pair:PairStamp,family_serial:u64,layout_epoch:u64}
#[derive(Clone,Debug,PartialEq,Eq)]
struct LeafReceipt{serial:u64,root:Scope,registry:u64,branch:BranchScope,mount:Publication,expected:PairStamp,action:LeafAction}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum LeafOutcome{Committed,Rejected,Cancelled}
#[derive(Clone,Debug,PartialEq,Eq)]
struct LeafTerminal{receipt:LeafReceipt,outcome:LeafOutcome,actual:PairStamp}
#[derive(Clone,Debug,PartialEq,Eq)]
enum AckIdentity{Read(Terminal),Leaf(LeafTerminal)}
#[derive(Clone,Debug)]
enum Phase{Issued,Delivered,Borrowed,Returned(LeafView),Staged(LeafView),Adopted{view:LeafView,terminal:LeafTerminal},Negative(LeafTerminal),Uncertain}
#[derive(Clone,Debug)]
struct LeafTx{receipt:LeafReceipt,hold:std::sync::Arc<LeafHold>,before:LeafView,origin_layout_epoch:u64,prefire_proven:bool,phase:Phase}
#[derive(Clone,Debug,PartialEq,Eq)]
enum DisplayProof{Stable{pair:PairStamp,actionable:bool},PreviousPassive{pair:PairStamp,staged:Option<PairStamp>},
    AdoptedAwaitingAck{pair:PairStamp},Uncertain}
enum NaturalReturn{NoEffect(LeafView),Committed(LeafView),Unknown}
// Test-only model with existing root-owned Tree allocator/fence. The latest
// logical ACK ledger is separately borrowed from the root lifetime and never
// reset on family reconstruction in tests.
struct Lane<'a>{mode:FamilyMode,tree:Tree<'a>,latest:&'a mut Option<AckIdentity>,views:Vec<LeafView>,
    transaction:Option<LeafTx>,layout_epoch:u64,layout_exhausted:bool,closing:bool}
impl<'a> Lane<'a>{
    fn new(tree:Tree<'a>,latest:&'a mut Option<AckIdentity>,mode:FamilyMode)->Self{
        Self{mode,tree,latest,views:vec![],transaction:None,layout_epoch:1,layout_exhausted:false,closing:false}
    }
    fn view(&self,b:&BranchScope)->Result<&LeafView,Code>{
        let m=self.tree.branch(b)?;let v=self.views.iter().find(|v|v.scope()==b).ok_or(STALE)?;
        let cat=v.catalogue()?;
        if v.mount!=m.publication||v.pair!=m.pair||cat!=m.catalogue||charged(v.prepared_read_bytes,&cat)?!=m.charge{return Err(STALE)}Ok(v)
    }
    fn register_view(&mut self,v:LeafView)->Result<(),Code>{
        if self.mode==FamilyMode::PassiveV1&&v.interactive{return Err(UNSUPPORTED)}
        v.validate()?;let m=self.tree.branch(v.scope())?;let cat=v.catalogue()?;
        if v.mount!=m.publication||v.pair!=m.pair||cat!=m.catalogue||charged(v.prepared_read_bytes,&cat)?!=m.charge||
            self.views.iter().any(|old|old.scope()==v.scope()){return Err(STALE)}
        self.views.push(v);Ok(())
    }
    fn relayout(&mut self)->Result<(),Code>{
        if self.layout_exhausted{return Err(OUT_OF_RANGE)}
        if let Some(next)=self.layout_epoch.checked_add(1){self.layout_epoch=next;Ok(())}
        else{self.layout_exhausted=true;Err(OUT_OF_RANGE)}
    }
    fn marker(&self,b:&BranchScope)->Option<ModelMarker>{
        let v=self.view(b).ok()?;
        if self.mode!=FamilyMode::InteractiveV2||!v.interactive||self.closing||self.layout_exhausted||!self.tree.lane_idle()||
            self.tree.mounted.iter().any(|m|m.scope().under(b)){return None}
        Some(ModelMarker{branch:b.clone(),mount:v.mount.clone(),pair:v.pair,family_serial:self.tree.clock.serial,layout_epoch:self.layout_epoch})
    }
    fn display(&self,b:&BranchScope)->Result<DisplayProof,Code>{
        let v=self.view(b)?;
        let Some(x)=self.transaction.as_ref().filter(|x|&x.receipt.branch==b)else{
            return Ok(DisplayProof::Stable{pair:v.pair,actionable:self.marker(b).is_some()})
        };
        Ok(match &x.phase{
            Phase::Uncertain=>DisplayProof::Uncertain,
            Phase::Staged(candidate)=>DisplayProof::PreviousPassive{pair:v.pair,staged:Some(candidate.pair)},
            Phase::Adopted{view,..}=>DisplayProof::AdoptedAwaitingAck{pair:view.pair},
            _=>DisplayProof::PreviousPassive{pair:v.pair,staged:None},
        })
    }
    fn offer(&mut self,m:&ModelMarker,a:LeafAction)->Result<Option<LeafReceipt>,Code>{
        if self.mode!=FamilyMode::InteractiveV2{return Err(UNSUPPORTED)}
        if self.transaction.is_some()||self.closing||!self.tree.lane_idle(){return Err(BUSY)}
        if self.marker(&m.branch).as_ref()!=Some(m){return Err(STALE)}
        let before=self.view(&m.branch)?.clone();
        if !before.admit(&a)?{return Ok(None)}
        before.require_successor(&a)?;
        let hold=self.tree.reserve_leaf(&m.branch,m.pair,LEAF_REPLACE_CEILING)?;
        let receipt=LeafReceipt{serial:hold.serial,root:hold.scope.root.clone(),registry:hold.scope.registry,
            branch:hold.scope.clone(),mount:before.mount.clone(),expected:before.pair,action:a};
        self.transaction=Some(LeafTx{receipt:receipt.clone(),hold,before,origin_layout_epoch:m.layout_epoch,prefire_proven:false,phase:Phase::Issued});Ok(Some(receipt))
    }
    fn exact(&self,r:&LeafReceipt)->Result<&LeafTx,Code>{
        let x=self.transaction.as_ref().filter(|x|&x.receipt==r).ok_or(STALE)?;
        if r.root!=r.branch.root||r.registry!=r.branch.registry||r.mount.scope!=r.branch||
            self.tree.leaf_hold.as_ref()!=Some(&x.hold){return Err(STALE)}Ok(x)
    }
    fn phase(&mut self,r:&LeafReceipt,phase:Phase)->Result<(),Code>{self.exact(r)?;self.transaction.as_mut().unwrap().phase=phase;Ok(())}
    fn prefire(&mut self,r:&LeafReceipt)->Result<(),Code>{
        let x=self.exact(r)?;
        if !matches!(x.phase,Phase::Issued)||self.closing||self.layout_exhausted||self.layout_epoch!=x.origin_layout_epoch||
            self.tree.clock.serial!=r.serial||self.view(&r.branch)?!=&x.before{return Err(STALE)}
        x.before.require_successor(&r.action)?;
        self.transaction.as_mut().unwrap().prefire_proven=true;Ok(())
    }
    fn delivered(&mut self,r:&LeafReceipt,proof:Delivery)->Result<(),Code>{
        let x=self.exact(r)?.clone();if !matches!(x.phase,Phase::Issued){return Err(STALE)}
        // If actual delivery occurred, keep its debt even after stale
        // prefire proof. Only definite undelivered evidence releases.
        match proof{
            Delivery::Delivered=>self.phase(r,Phase::Delivered),
            Delivery::DefinitelyNotDelivered=>{self.tree.settle_leaf(&x.hold,LeafSettlement::NoEffect)?;self.transaction=None;Ok(())},
        }
    }
    fn request_close(&mut self){self.closing=true}
    fn begin(&mut self,r:&LeafReceipt,owner_before:&LeafView)->Result<(),Code>{
        if self.closing{return Err(BUSY)}
        let x=self.exact(r)?;if !matches!(x.phase,Phase::Delivered)||&x.before!=owner_before||!x.prefire_proven||self.layout_exhausted||self.layout_epoch!=x.origin_layout_epoch{return Err(STALE)}
        x.before.require_successor(&r.action)?;
        self.phase(r,Phase::Borrowed)
    }
    fn terminal(r:&LeafReceipt,outcome:LeafOutcome,actual:PairStamp)->LeafTerminal{LeafTerminal{receipt:r.clone(),outcome,actual}}
    fn decline(&mut self,r:&LeafReceipt,owner_before:&LeafView)->Result<LeafTerminal,Code>{
        let x=self.exact(r)?;if !matches!(x.phase,Phase::Delivered)||&x.before!=owner_before{return Err(STALE)}
        let t=Self::terminal(r,LeafOutcome::Cancelled,r.expected);self.phase(r,Phase::Negative(t.clone()))?;Ok(t)
    }
    fn returned(&mut self,r:&LeafReceipt,result:NaturalReturn)->Result<(),Code>{
        let x=self.exact(r)?.clone();if !matches!(x.phase,Phase::Borrowed){return Err(STALE)}
        match result{
            NaturalReturn::Unknown=>{self.phase(r,Phase::Uncertain)?;Err(BUSY)},
            NaturalReturn::NoEffect(v)=>{
                if v!=x.before{self.phase(r,Phase::Uncertain)?;return Err(STALE)}
                self.phase(r,Phase::Negative(Self::terminal(r,LeafOutcome::Rejected,r.expected)))
            },
            NaturalReturn::Committed(v)=>{
                if let Err(code)=action_only(&x.before,&v,&r.action){self.phase(r,Phase::Uncertain)?;return Err(code)}
                // Budget pre-reserved; validate the detached logical Read
                // charge, not an untrusted wire size or native authority.
                let charge=match v.catalogue().and_then(|c|charged(v.prepared_read_bytes,&c)){
                    Ok(n)=>n,Err(code)=>{self.phase(r,Phase::Uncertain)?;return Err(code)}
                };
                if charge>x.hold.replacement_ceiling{self.phase(r,Phase::Uncertain)?;return Err(OUT_OF_RANGE)}
                self.phase(r,Phase::Returned(v))
            }
        }
    }
    fn stage(&mut self,r:&LeafReceipt,observed_private_candidate:LeafView)->Result<(),Code>{
        let x=self.exact(r)?.clone();let Phase::Returned(v)=x.phase else{return Err(STALE)};
        if observed_private_candidate!=v{self.phase(r,Phase::Uncertain)?;return Err(STALE)}
        self.phase(r,Phase::Staged(v))
    }
    fn adopt(&mut self,r:&LeafReceipt,exact_candidate:PairStamp)->Result<LeafTerminal,Code>{
        let x=self.exact(r)?.clone();let Phase::Staged(v)=x.phase else{return Err(STALE)};
        if v.pair!=exact_candidate{return Err(STALE)}
        let t=Self::terminal(r,LeafOutcome::Committed,v.pair);
        self.phase(r,Phase::Adopted{view:v,terminal:t.clone()})?;Ok(t)
    }
    fn pending_terminal(&self,r:&LeafReceipt)->Result<LeafTerminal,Code>{
        match &self.exact(r)?.phase{Phase::Negative(t)|Phase::Adopted{terminal:t,..}=>Ok(t.clone()),_=>Err(BUSY)}
    }
    fn ack_leaf(&mut self,t:&LeafTerminal)->Result<(),Code>{
        let id=AckIdentity::Leaf(t.clone());
        if self.latest.as_ref()==Some(&id){return Ok(())}
        let x=self.exact(&t.receipt)?.clone();
        match x.phase{
            Phase::Adopted{view,terminal}if terminal==*t=>{
                let idx=self.views.iter().position(|v|v.scope()==view.scope()).ok_or(STALE)?;
                let c=view.catalogue()?;
                if let Err(code)=self.tree.settle_leaf(&x.hold,LeafSettlement::Adopted{pair:view.pair,catalogue:c,prepared_read_bytes:view.prepared_read_bytes}){
                    self.phase(&t.receipt,Phase::Uncertain)?;return Err(code)
                }
                self.views[idx]=view;
            },
            Phase::Negative(terminal)if terminal==*t=>self.tree.settle_leaf(&x.hold,LeafSettlement::NoEffect)?,
            _=>return Err(STALE),
        }
        *self.latest=Some(id);self.transaction=None;Ok(())
    }
    fn ack_read(&mut self,t:&Terminal)->Result<(),Code>{
        let id=AckIdentity::Read(t.clone());if self.latest.as_ref()==Some(&id){return Ok(())}
        if self.tree.terminal.as_ref()!=Some(t){return Err(STALE)}
        self.tree.ack(t)?;*self.latest=Some(id);Ok(())
    }
    fn collapse(&mut self,b:&BranchScope,pair:PairStamp)->Result<Terminal,Code>{
        // The real v2 terminal wire must retain original mount plus current
        // pair; this logical model never feeds it to the passive v1 parser.
        self.view(b)?;self.tree.collapse_leaf(b,pair)?;
        self.views.retain(|v|v.scope()!=b);Ok(self.tree.terminal.clone().unwrap())
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    fn root()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn p(source:u64)->PairStamp{PairStamp{header:HeaderStamp{source,columns:1,filters:1,order:1,choices:1},
        body:BodyStamp{version:Version{generation:source,revision:1},data_epoch:1,source_epoch:source}}}
    fn next_body(v:&mut LeafView){v.pair.body.version.revision+=1;v.pair.body.data_epoch+=1}
    fn rel(row:&str)->Relation{Relation{occurrence:row.into(),slot:"detail".into(),revision:1}}
    fn cat(rows:&[&str])->Catalogue{Catalogue::new(&rows.iter().map(|r|r.to_string()).collect::<Vec<_>>(),rows.iter().map(|r|rel(r)).collect()).unwrap()}
    fn clock()->RootLifetime{RootLifetime::new(root(),p(10),10,10).unwrap()}
    fn lane<'a>(clock:&'a mut RootLifetime,latest:&'a mut Option<AckIdentity>,mode:FamilyMode)->Lane<'a>{
        let mut t=Tree::new(clock).unwrap();t.enable(cat(&["a","b","c"])).unwrap();Lane::new(t,latest,mode)
    }
    fn policy()->FilterPolicy{FilterPolicy{editor:FilterEditor::Text,operators:vec![FilterOperator::Equal,FilterOperator::NotEqual,FilterOperator::Contains,FilterOperator::Blanks,FilterOperator::NonBlanks],value_kinds:vec![FilterValueKind::Null,FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,delay_ms:200,empty_policy:FilterEmpty::Literal}}
    fn hdr(pair:PairStamp,n:usize,interactive:bool)->Header{
        let columns=["i:1","i:2"].iter().map(|s|HeaderColumn{key:s.to_string(),caption:s.to_string(),visible:true,mandatory:false,eligible:false,
            visibility:false,movable:false,sort:false,filter_active:false,filter_summary:String::new(),width_dip:120.,resize:None,
            inline_filter:interactive.then(||FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Absent,policy:Some(policy())})}).collect();
        Header{stamp:pair.header,columns,visible_order:vec!["i:1".into(),"i:2".into()],sort:vec![],presets:vec![],source_total:n as u64,
            allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:interactive.then_some(FilterProfile::B1)}
    }
    fn mount(l:&mut Lane<'_>,parent:Parent,expected:PairStamp,row:&str,source:u64,interactive:bool,read:usize)->BranchScope{
        let k=l.tree.load(parent,expected,row,"detail").unwrap();l.tree.delivery(&k,Delivery::Delivered).unwrap();
        l.tree.begin_read(&k).unwrap();l.tree.end_read(&k).unwrap();
        let rows=vec![LogicalRow{key:"same".into(),cells:vec!["x".into(),"one".into()],style:"a".into()},
                      LogicalRow{key:"other".into(),cells:vec!["y".into(),"two".into()],style:"b".into()}];
        let catalogue=cat(&["same","other"]);let id=l.tree.stage(&k,p(source),catalogue.clone(),read).unwrap();
        l.tree.adopt(&id).unwrap();let term=l.tree.terminal.clone().unwrap();l.ack_read(&term).unwrap();
        let view=LeafView{mount:id.clone(),pair:id.pair,header:hdr(id.pair,rows.len(),interactive),rows,
            body_style:"exact logical body".into(),relations:catalogue.relations,interactive,
            selection_mode:if interactive{SelectionMode::Cell}else{SelectionMode::None},clear_selection:interactive,
            selection:None,selection_epoch:1,prepared_read_bytes:read};
        l.register_view(view).unwrap();id.scope
    }
    fn two(l:&mut Lane<'_>)->(BranchScope,BranchScope){let a=mount(l,Parent::Root(root()),p(10),"a",11,true,256);let b=mount(l,Parent::Root(root()),p(10),"b",12,true,256);(a,b)}
    fn target(row:&str)->BodyTarget{BodyTarget::Cell{row:row.into(),column:"i:1".into()}}
    fn select(row:&str)->LeafAction{LeafAction::Select{target:target(row)}}
    fn select_effect(v:&LeafView,selection:Option<BodyTarget>)->LeafView{
        let mut n=v.clone();next_body(&mut n);n.selection=selection;n.selection_epoch+=1;n
    }
    fn filter(value:&str)->LeafAction{LeafAction::ApplyFilter{column:"i:1".into(),criterion:FilterCriterion{column:"i:1".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:value.into()}],selection:None,paged_selection:None}}}
    fn filter_effect(v:&LeafView,a:&LeafAction,keep:&[&str])->LeafView{
        let mut n=v.clone();next_body(&mut n);n.header.stamp.filters+=1;n.pair.header=n.header.stamp;
        let p=&mut n.header.columns[0];let x=p.inline_filter.as_mut().unwrap();
        match a{LeafAction::ApplyFilter{criterion,..}=>{x.committed=FilterCommitted::Exact{criterion:criterion.clone()};p.filter_active=true;p.filter_summary="typed".into()},LeafAction::ClearFilter{..}=>{x.committed=FilterCommitted::Absent;p.filter_active=false;p.filter_summary.clear()},_=>panic!("filter")}
        n.rows.retain(|r|keep.contains(&r.key.as_str()));n.relations.retain(|r|keep.contains(&r.occurrence.as_str()));n.header.source_total=n.rows.len()as u64;
        let selection=n.selection.clone().filter(|s|n.selection_present(s));if n.selection!=selection{n.selection=selection;n.selection_epoch+=1}n
    }
    fn offer(l:&mut Lane<'_>,b:&BranchScope,a:LeafAction)->LeafReceipt{let m=l.marker(b).unwrap();l.offer(&m,a).unwrap().unwrap()}
    fn borrow(l:&mut Lane<'_>,r:&LeafReceipt)->LeafView{let old=l.view(&r.branch).unwrap().clone();l.prefire(r).unwrap();l.delivered(r,Delivery::Delivered).unwrap();l.begin(r,&old).unwrap();old}
    fn commit(l:&mut Lane<'_>,r:&LeafReceipt,v:LeafView)->LeafTerminal{l.returned(r,NaturalReturn::Committed(v.clone())).unwrap();l.stage(r,v.clone()).unwrap();l.adopt(r,v.pair).unwrap()}
    #[test]
    fn c2_leaf_v1_passive_and_v2_passive_branch_never_offer(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::PassiveV1);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,false,256);
        assert!(l.marker(&a).is_none());assert_eq!(l.display(&a),Ok(DisplayProof::Stable{pair:p(11),actionable:false}));
        let fake=ModelMarker{branch:a.clone(),mount:l.view(&a).unwrap().mount.clone(),pair:p(11),family_serial:l.tree.clock.serial,layout_epoch:1};
        assert_eq!(l.offer(&fake,select("same")),Err(UNSUPPORTED));assert!(l.tree.leaf_hold.is_none());
        let mut forged=l.view(&a).unwrap().clone();forged.interactive=true;assert_eq!(l.register_view(forged),Err(UNSUPPORTED));
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,false,256);assert!(l.marker(&a).is_none());
    }
    #[test]
    fn c2_leaf_scope_siblings_same_keys_old_marker_stale_after_layout(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let (a,b)=two(&mut l);
        let ma=l.marker(&a).unwrap();let mb=l.marker(&b).unwrap();
        let mut wrong=ma.clone();wrong.branch=b.clone();assert_eq!(l.offer(&wrong,select("same")),Err(STALE));
        let mut wrong=ma.clone();wrong.branch.lease+=1;assert_eq!(l.offer(&wrong,select("same")),Err(STALE));
        let mut wrong=ma.clone();wrong.branch.registry+=1;assert_eq!(l.offer(&wrong,select("same")),Err(STALE));
        let mut wrong=ma.clone();wrong.pair=p(12);assert_eq!(l.offer(&wrong,select("same")),Err(STALE));
        l.relayout().unwrap();assert_eq!(l.offer(&ma,select("same")),Err(STALE));assert_eq!(l.offer(&mb,select("same")),Err(STALE));
        let r=offer(&mut l,&a,select("same"));assert_eq!(r.branch,a);assert_eq!(l.offer(&mb,select("same")),Err(BUSY));
    }
    #[test]
    fn c2_leaf_selection_changes_only_selection_epoch_and_sibling_preserved(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);
        let sibling=l.view(&b).unwrap().clone();let root_pair=l.tree.root_pair;
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let n=select_effect(&old,Some(target("same")));
        for bad in [ {let mut v=n.clone();v.header.owner_summary="foreign".into();v},
                     {let mut v=n.clone();v.rows[0].cells[0]="bad".into();v},
                     {let mut v=n.clone();v.relations.clear();v},
                     {let mut v=n.clone();v.body_style="changed".into();v},
                     {let mut v=n.clone();v.selection_epoch+=1;v}]{
            assert!(action_only(&old,&bad,&r.action).is_err())
        }
        let term=commit(&mut l,&r,n.clone());assert_eq!(l.display(&a),Ok(DisplayProof::AdoptedAwaitingAck{pair:n.pair}));assert!(l.marker(&a).is_none()&&l.marker(&b).is_none());
        l.ack_leaf(&term).unwrap();assert_eq!(l.view(&a).unwrap().selection,Some(target("same")));assert_eq!(l.view(&b).unwrap(),&sibling);assert_eq!(l.tree.root_pair,root_pair);
        let m=l.marker(&a).unwrap();let serial=l.tree.clock.serial;assert_eq!(l.offer(&m,select("same")),Ok(None));assert_eq!(l.tree.clock.serial,serial);
        let r=offer(&mut l,&a,LeafAction::ClearSelection);let old=borrow(&mut l,&r);let t=commit(&mut l,&r,select_effect(&old,None));l.ack_leaf(&t).unwrap();
        assert_eq!(l.view(&a).unwrap().selection,None);
    }
    #[test]
    fn c2_leaf_noop_invalid_or_unsupported_action_no_serial(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let m=l.marker(&a).unwrap();let serial=l.tree.clock.serial;
        assert_eq!(l.offer(&m,LeafAction::ClearSelection),Ok(None));
        assert_eq!(l.offer(&m,LeafAction::ClearFilter{column:"i:1".into()}),Ok(None));
        l.views[0].header.columns[0].inline_filter.as_mut().unwrap().clear_allowed=false;
        assert_eq!(l.offer(&m,LeafAction::ClearFilter{column:"i:1".into()}),Err(UNSUPPORTED));
        l.views[0].header.columns[0].inline_filter.as_mut().unwrap().clear_allowed=true;
        assert_eq!(l.offer(&m,select("foreign")),Err(INVALID_SCHEMA));
        let LeafAction::ApplyFilter{column,mut criterion}=filter("x")else{unreachable!()};criterion.operator=FilterOperator::FacetSet;
        assert_eq!(l.offer(&m,LeafAction::ApplyFilter{column,criterion}),Err(UNSUPPORTED));
        assert_eq!(l.tree.clock.serial,serial);assert!(l.tree.leaf_hold.is_none());
    }
    #[test]
    fn c2_leaf_filter_zero_rows_schema_clear_and_sibling_exact(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);let sibling=l.view(&b).unwrap().clone();
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let t=commit(&mut l,&r,select_effect(&old,Some(target("same"))));l.ack_leaf(&t).unwrap();
        let r=offer(&mut l,&a,filter("absent"));let old=borrow(&mut l,&r);let n=filter_effect(&old,&r.action,&[]);
        assert_eq!(n.header.visible_order,old.header.visible_order);assert!(n.rows.is_empty()&&n.relations.is_empty()&&n.selection.is_none());
        let t=commit(&mut l,&r,n);l.ack_leaf(&t).unwrap();assert_eq!(l.view(&b).unwrap(),&sibling);
        assert_eq!(l.tree.branch(&a).unwrap().catalogue.relations.len(),0);
        let m=l.marker(&a).unwrap();let serial=l.tree.clock.serial;assert_eq!(l.offer(&m,filter("absent")),Ok(None));assert_eq!(l.tree.clock.serial,serial);
        let clear=LeafAction::ClearFilter{column:"i:1".into()};let r=offer(&mut l,&a,clear);let old=borrow(&mut l,&r);
        let mut restored=filter_effect(&old,&r.action,&[]);restored.rows=vec![LogicalRow{key:"same".into(),cells:vec!["x".into(),"one".into()],style:"a".into()}];restored.relations=vec![rel("same")];restored.header.source_total=1;
        let t=commit(&mut l,&r,restored);l.ack_leaf(&t).unwrap();assert_eq!(l.view(&a).unwrap().selection,None);
        assert_eq!(l.view(&b).unwrap(),&sibling);
    }
    #[test]
    fn c2_leaf_filter_surviving_selection_exact_and_removed_never_retarget(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let t=commit(&mut l,&r,select_effect(&old,Some(target("same"))));l.ack_leaf(&t).unwrap();
        let old=l.view(&a).unwrap().clone();let action=filter("x");let survives=filter_effect(&old,&action,&["same"]);
        assert_eq!(survives.selection,old.selection);assert_eq!(survives.selection_epoch,old.selection_epoch);
        assert!(action_only(&old,&survives,&action).is_ok());
        let mut dropped=survives.clone();dropped.selection=None;dropped.selection_epoch+=1;assert!(action_only(&old,&dropped,&action).is_err());
        let absent=filter_effect(&old,&action,&["other"]);assert_eq!(absent.selection,None);assert!(action_only(&old,&absent,&action).is_ok());
        let mut retarget=absent;retarget.selection=Some(target("other"));assert!(action_only(&old,&retarget,&action).is_err());
        let mut corrupt=survives.clone();corrupt.rows[0].cells[0]="bad".into();assert!(action_only(&old,&corrupt,&action).is_err());
        let mut relation=survives.clone();relation.relations[0].revision+=1;assert!(action_only(&old,&relation,&action).is_err());
        let mut other=survives;other.header.columns[1].width_dip=150.;assert!(action_only(&old,&other,&action).is_err());
    }
    #[test]
    fn c2_leaf_staged_previous_passive_adopt_actual_held_until_ack(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);
        let r=offer(&mut l,&a,filter("x"));let old=borrow(&mut l,&r);let n=filter_effect(&old,&r.action,&["same"]);
        l.returned(&r,NaturalReturn::Committed(n.clone())).unwrap();
        assert_eq!(l.display(&a),Ok(DisplayProof::PreviousPassive{pair:old.pair,staged:None}));
        l.stage(&r,n.clone()).unwrap();assert_eq!(l.display(&a),Ok(DisplayProof::PreviousPassive{pair:old.pair,staged:Some(n.pair)}));
        assert_eq!(l.adopt(&r,old.pair),Err(STALE));assert!(l.marker(&a).is_none()&&l.marker(&b).is_none());
        let term=l.adopt(&r,n.pair).unwrap();assert_eq!(l.pending_terminal(&r),Ok(term.clone()));
        assert_eq!(l.display(&a),Ok(DisplayProof::AdoptedAwaitingAck{pair:n.pair}));assert_eq!(l.collapse(&a,n.pair),Err(BUSY));
        let mut foreign=term.clone();foreign.receipt.branch=b;assert_eq!(l.ack_leaf(&foreign),Err(STALE));
        l.ack_leaf(&term).unwrap();assert_eq!(l.display(&a),Ok(DisplayProof::Stable{pair:n.pair,actionable:true}));assert_eq!(l.view(&a).unwrap().mount,old.mount);
    }
    #[test]
    fn c2_leaf_delivery_negative_close_before_begin_and_exact_ack(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let m=l.marker(&a).unwrap();let r=l.offer(&m,select("same")).unwrap().unwrap();l.delivered(&r,Delivery::DefinitelyNotDelivered).unwrap();
        assert!(l.tree.leaf_hold.is_none());assert_eq!(l.offer(&m,select("same")),Err(STALE));
        let r=offer(&mut l,&a,select("same"));l.prefire(&r).unwrap();l.delivered(&r,Delivery::Delivered).unwrap();let old=l.view(&a).unwrap().clone();l.request_close();
        assert_eq!(l.begin(&r,&old),Err(BUSY));assert_eq!(l.collapse(&a,old.pair),Err(BUSY));
        let term=l.decline(&r,&old).unwrap();assert_eq!(l.pending_terminal(&r),Ok(term.clone()));
        l.ack_leaf(&term).unwrap();assert_eq!(l.view(&a).unwrap(),&old);
        let collapsed=l.collapse(&a,old.pair).unwrap();assert_eq!(collapsed.kind,TerminalKind::Collapsed);l.ack_read(&collapsed).unwrap();
    }
    #[test]
    fn c2_leaf_close_during_borrow_committed_must_adopt_ack_not_cancel(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);l.request_close();assert_eq!(l.decline(&r,&old),Err(STALE));
        let n=select_effect(&old,Some(target("same")));let t=commit(&mut l,&r,n.clone());assert_eq!(t.outcome,LeafOutcome::Committed);
        assert_eq!(l.collapse(&a,old.pair),Err(BUSY));l.ack_leaf(&t).unwrap();let collapsed=l.collapse(&a,n.pair).unwrap();
        assert_eq!(collapsed.publication,Some(old.mount));assert_eq!(collapsed.actual,Some(n.pair));l.ack_read(&collapsed).unwrap();
    }
    #[test]
    fn c2_leaf_unknown_or_malformed_posteffect_holds_close_and_sibling(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let mut bad=select_effect(&old,Some(target("same")));bad.rows.clear();
        assert!(l.returned(&r,NaturalReturn::Committed(bad)).is_err());assert_eq!(l.display(&a),Ok(DisplayProof::Uncertain));assert!(l.marker(&b).is_none());
        l.request_close();assert_eq!(l.collapse(&a,old.pair),Err(BUSY));assert!(l.tree.leaf_hold.is_some());assert!(l.pending_terminal(&r).is_err());
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let r=offer(&mut l,&a,select("same"));let _=borrow(&mut l,&r);assert_eq!(l.returned(&r,NaturalReturn::Unknown),Err(BUSY));assert_eq!(l.display(&a),Ok(DisplayProof::Uncertain));
    }
    #[test]
    fn c2_leaf_rejected_exact_before_and_old_typed_ack_does_not_clear_new(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);
        let old_read=match l.latest.as_ref().unwrap(){AckIdentity::Read(t)=>t.clone(),_=>panic!("read")};
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);
        l.ack_read(&old_read).unwrap();assert!(l.tree.leaf_hold.is_some());
        l.returned(&r,NaturalReturn::NoEffect(old.clone())).unwrap();let terminal=l.pending_terminal(&r).unwrap();
        assert_eq!(terminal.outcome,LeafOutcome::Rejected);assert_eq!(terminal.actual,old.pair);l.ack_leaf(&terminal).unwrap();
        let next=offer(&mut l,&b,select("same"));l.ack_leaf(&terminal).unwrap();assert_eq!(l.exact(&next).unwrap().receipt,next);
        assert_eq!(l.ack_read(&old_read),Err(STALE));l.delivered(&next,Delivery::DefinitelyNotDelivered).unwrap();
    }
    #[test]
    fn c2_leaf_descendant_and_budget_headroom_preflight_no_effect(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let(a,b)=two(&mut l);
        let n=mount(&mut l,Parent::Branch(a.clone()),p(11),"same",13,true,256);
        assert!(l.marker(&a).is_none());assert!(l.marker(&n).is_some());assert!(l.marker(&b).is_some());
        let term=l.collapse(&n,p(13)).unwrap();l.ack_read(&term).unwrap();assert!(l.marker(&a).is_some());
        l.tree.clock.serial=u64::MAX-2;let m=l.marker(&a).unwrap();assert_eq!(l.offer(&m,select("same")),Err(OUT_OF_RANGE));
        assert_eq!(l.tree.clock.serial,u64::MAX-2);assert!(l.tree.leaf_hold.is_none());let ca=l.collapse(&a,p(11)).unwrap();l.ack_read(&ca).unwrap();let cb=l.collapse(&b,p(12)).unwrap();l.ack_read(&cb).unwrap();
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let _=mount(&mut l,Parent::Root(root()),p(10),"b",12,false,15*1024*1024);
        let _=mount(&mut l,Parent::Root(root()),p(10),"c",13,false,10*1024*1024);
        let serial=l.tree.clock.serial;let m=l.marker(&a).unwrap();assert_eq!(l.offer(&m,select("same")),Err(OUT_OF_RANGE));
        assert_eq!(l.tree.clock.serial,serial);assert!(l.tree.leaf_hold.is_none());
    }
    #[test]
    fn c2_leaf_reopen_same_path_new_scope_and_old_ack_does_not_retarget(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);let old_marker=l.marker(&a).unwrap();
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let n=select_effect(&old,Some(target("same")));let t=commit(&mut l,&r,n.clone());l.ack_leaf(&t).unwrap();
        let ca=l.collapse(&a,n.pair).unwrap();l.ack_read(&ca).unwrap();
        let new=mount(&mut l,Parent::Root(root()),p(10),"a",12,true,256);
        assert_eq!(new.path,a.path);assert_ne!(new.lease,a.lease);assert_ne!(new.source_incarnation,a.source_incarnation);
        assert_eq!(l.offer(&old_marker,select("same")),Err(STALE));assert_eq!(l.ack_leaf(&t),Err(STALE));assert_eq!(l.view(&new).unwrap().selection,None);
    }
    #[test]
    fn c2_leaf_prefire_layout_and_delivered_begin_stale_exact_negative(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let r=offer(&mut l,&a,select("same"));l.relayout().unwrap();assert_eq!(l.prefire(&r),Err(STALE));assert!(l.tree.leaf_hold.is_some());
        l.delivered(&r,Delivery::DefinitelyNotDelivered).unwrap();assert!(l.tree.leaf_hold.is_none());
        let r=offer(&mut l,&a,select("same"));let old=l.view(&a).unwrap().clone();l.prefire(&r).unwrap();l.relayout().unwrap();l.delivered(&r,Delivery::Delivered).unwrap();
        assert_eq!(l.begin(&r,&old),Err(STALE));assert!(l.tree.leaf_hold.is_some());let t=l.decline(&r,&old).unwrap();l.ack_leaf(&t).unwrap();
        assert_eq!(l.view(&a).unwrap(),&old);
    }
    #[test]
    fn c2_leaf_row_mode_hidden_column_and_historical_clear_only(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        // Detached initial policy fixture; no live source mutation.
        l.views[0].selection_mode=SelectionMode::Row;
        let h=&mut l.views[0].header;h.columns[1].visible=false;h.visible_order.pop();
        for row in &mut l.views[0].rows{row.cells.pop();}
        let v=&mut l.views[0];let col=&mut v.header.columns[0];col.filter_active=true;col.filter_summary="historical".into();
        let f=col.inline_filter.as_mut().unwrap();f.policy=None;f.committed=FilterCommitted::Opaque;v.validate().unwrap();
        let m=l.marker(&a).unwrap();assert_eq!(l.offer(&m,select("same")),Err(INVALID_SCHEMA));
        assert_eq!(l.offer(&m,filter("x")),Err(INVALID_SCHEMA));
        let hidden=LeafAction::ApplyFilter{column:"i:2".into(),criterion:FilterCriterion{column:"i:2".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:"x".into()}],selection:None,paged_selection:None}};
        assert_eq!(l.offer(&m,hidden),Err(INVALID_SCHEMA));
        let r=offer(&mut l,&a,LeafAction::Select{target:BodyTarget::Row{row:"same".into()}});let old=borrow(&mut l,&r);
        let t=commit(&mut l,&r,select_effect(&old,Some(BodyTarget::Row{row:"same".into()})));l.ack_leaf(&t).unwrap();
        let r=offer(&mut l,&a,LeafAction::ClearFilter{column:"i:1".into()});let old=borrow(&mut l,&r);
        let n=filter_effect(&old,&r.action,&["same","other"]);let t=commit(&mut l,&r,n);l.ack_leaf(&t).unwrap();
        assert_eq!(l.view(&a).unwrap().selection,Some(BodyTarget::Row{row:"same".into()}));
    }
    #[test]
    fn c2_leaf_exact_old_ack_during_new_read_and_uncertain_stage(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let t=commit(&mut l,&r,select_effect(&old,Some(target("same"))));l.ack_leaf(&t).unwrap();
        let k=l.tree.load(Parent::Root(root()),p(10),"b","detail").unwrap();l.ack_leaf(&t).unwrap();assert_eq!(l.tree.pending.as_ref().unwrap().token,k);
        l.tree.delivery(&k,Delivery::DefinitelyNotDelivered).unwrap();assert!(l.tree.pending.is_none());
        let r=offer(&mut l,&a,LeafAction::ClearSelection);let old=borrow(&mut l,&r);let n=select_effect(&old,None);
        l.returned(&r,NaturalReturn::Committed(n.clone())).unwrap();let mut bad=n;bad.body_style="foreign private stage".into();
        assert_eq!(l.stage(&r,bad),Err(STALE));assert_eq!(l.display(&a),Ok(DisplayProof::Uncertain));assert!(l.tree.leaf_hold.is_some());
    }

    #[test]
    fn c2_leaf_static_owner_sort_is_read_only_and_preserved(){
        use super::super::super::SortTerm;
        let sorted=vec![SortTerm{key:"i:1".into(),descending:true},SortTerm{key:"i:2".into(),descending:false}];
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::PassiveV1);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,false,256);
        l.views[0].header.sort=sorted.clone();l.views[0].header.allow_multi_sort=true;
        assert!(l.view(&a).unwrap().validate().is_ok()&&l.marker(&a).is_none());
        let mut bad=l.views[0].clone();bad.header.allow_multi_sort=false;assert!(bad.validate().is_err());
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        l.views[0].header.sort=sorted.clone();l.views[0].header.allow_multi_sort=true;
        assert!(l.view(&a).unwrap().validate().is_ok());
        let mut bad=l.views[0].clone();bad.header.columns[0].sort=true;assert_eq!(bad.validate(),Err(UNSUPPORTED));
        let mut bad=l.views[0].clone();bad.header.sort.pop();assert_eq!(bad.validate(),Err(UNSUPPORTED));
        let r=offer(&mut l,&a,select("same"));let old=borrow(&mut l,&r);let n=select_effect(&old,Some(target("same")));
        let mut changed=n.clone();changed.header.sort[0].descending=false;assert!(action_only(&old,&changed,&r.action).is_err());
        let t=commit(&mut l,&r,n);l.ack_leaf(&t).unwrap();
        let r=offer(&mut l,&a,filter("x"));let old=borrow(&mut l,&r);let n=filter_effect(&old,&r.action,&["same"]);
        let mut changed=n.clone();changed.header.sort[0].descending=false;changed.header.stamp.order+=1;changed.pair.header=changed.header.stamp;
        assert!(action_only(&old,&changed,&r.action).is_err());
        let t=commit(&mut l,&r,n);l.ack_leaf(&t).unwrap();
        assert_eq!(l.view(&a).unwrap().header.sort,sorted);
    }
    #[test]
    fn c2_leaf_required_counter_headroom_before_mint_noop_and_unrelated_max(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        let initial=l.views[0].clone();let serial=l.tree.clock.serial;
        // Detached owner-current fixtures, not v2 refresh/adoption authority.
        for field in 0..3{
            let mut v=initial.clone();
            match field{0=>v.pair.body.version.revision=u64::MAX,1=>v.pair.body.data_epoch=u64::MAX,
                _=>{v.header.stamp.filters=u64::MAX;v.pair.header=v.header.stamp}}
            l.tree.mounted[0].pair=v.pair;l.views[0]=v;
            let m=l.marker(&a).unwrap();
            assert_eq!(l.offer(&m,filter("x")),Err(OUT_OF_RANGE));
            assert_eq!(l.offer(&m,LeafAction::ClearFilter{column:"i:1".into()}),Ok(None));
            assert_eq!(l.offer(&m,LeafAction::ClearSelection),Ok(None));
            if field!=2{assert_eq!(l.offer(&m,select("same")),Err(OUT_OF_RANGE));}
            assert_eq!(l.tree.clock.serial,serial);assert!(l.tree.leaf_hold.is_none());
        }
        l.tree.mounted[0].pair=initial.pair;l.views[0]=initial;
        l.views[0].selection_epoch=u64::MAX;l.views[0].selection=Some(target("same"));
        let m=l.marker(&a).unwrap();
        assert_eq!(l.offer(&m,select("same")),Ok(None));
        assert_eq!(l.offer(&m,select("other")),Err(OUT_OF_RANGE));
        assert_eq!(l.offer(&m,LeafAction::ClearSelection),Err(OUT_OF_RANGE));
        assert_eq!(l.offer(&m,filter("x")),Err(OUT_OF_RANGE));
        assert_eq!(l.tree.clock.serial,serial);assert!(l.tree.leaf_hold.is_none());
        // A valid changed filter with absent selection needs no selection
        // successor. An exhausted unrelated columns/order/choices is safe.
        l.views[0].selection=None;l.views[0].header.stamp.columns=u64::MAX;
        l.views[0].header.stamp.order=u64::MAX;l.views[0].header.stamp.choices=u64::MAX;
        l.views[0].pair.header=l.views[0].header.stamp;l.tree.mounted[0].pair=l.views[0].pair;
        let r=offer(&mut l,&a,filter("x"));let before=borrow(&mut l,&r);
        let after=filter_effect(&before,&r.action,&["same"]);
        assert_eq!(after.selection_epoch,u64::MAX);
        let term=commit(&mut l,&r,after);l.ack_leaf(&term).unwrap();
        assert_eq!(l.view(&a).unwrap().selection_epoch,u64::MAX);
    }
    #[test]
    fn c2_leaf_layout_exhaustion_sticky_denies_fresh_and_retains_exact_debt(){
        let mut c=clock();let mut x=None;let mut l=lane(&mut c,&mut x,FamilyMode::InteractiveV2);
        let a=mount(&mut l,Parent::Root(root()),p(10),"a",11,true,256);
        l.layout_epoch=u64::MAX-1;l.relayout().unwrap();
        let m=l.marker(&a).unwrap();assert_eq!(m.layout_epoch,u64::MAX);
        let r=l.offer(&m,select("same")).unwrap().unwrap();let before=l.view(&a).unwrap().clone();
        l.prefire(&r).unwrap();
        assert_eq!(l.relayout(),Err(OUT_OF_RANGE));assert!(l.layout_exhausted);
        assert_eq!(l.prefire(&r),Err(STALE));l.delivered(&r,Delivery::Delivered).unwrap();
        assert_eq!(l.begin(&r,&before),Err(STALE));assert!(l.tree.leaf_hold.is_some());
        let t=l.decline(&r,&before).unwrap();l.ack_leaf(&t).unwrap();
        assert_eq!(l.relayout(),Err(OUT_OF_RANGE));assert!(l.marker(&a).is_none());
        assert_eq!(l.offer(&m,select("same")),Err(STALE));assert!(l.tree.leaf_hold.is_none());
        assert_eq!(l.display(&a),Ok(DisplayProof::Stable{pair:before.pair,actionable:false}));
        let c=l.collapse(&a,before.pair).unwrap();l.ack_read(&c).unwrap();
    }

}
