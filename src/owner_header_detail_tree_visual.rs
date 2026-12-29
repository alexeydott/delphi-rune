// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Immutable internal projection; canonical root Pair and actual adopted
//! private children only. No wire setter.
use super::{Parent,Publication,Token,Relation,PairStamp,Scope,BranchScope,LeafAction,MAX_DEPTH,MAX_MOUNTS};
use crate::owner_header::body::{BodyTarget,SelectionMode};
use crate::{UiNode,data_nav::Spec,owner_header::HeaderRender};
use std::sync::Arc;
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) enum IntentKind{Expand,Cancel(Token),Collapse(Publication,PairStamp)}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct Intent{pub(crate) version:u16,pub(crate) registry:u64,pub(crate) parent:Parent,pub(crate) expected:PairStamp,
    pub(crate) relation:Relation,pub(crate) kind:IntentKind}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct SelectionView{pub(super) mode:SelectionMode,pub(super) clear:bool,pub(super) epoch:u64,pub(super) target:Option<BodyTarget>}
impl SelectionView{
    pub(crate) fn clear_allowed(&self)->bool{self.clear}
    pub(crate) fn selected(&self,row:&str,column:&str)->(bool,bool){
        match &self.target{
            Some(BodyTarget::Row{row:r})=>(r==row,r==row),
            Some(BodyTarget::Cell{row:r,column:c})=>(r==row&&c==column,r==row),
            None=>(false,false),
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(crate) struct LeafIntent{pub(crate) registry:u64,pub(crate) serial:u64,pub(crate) publication:Publication,
    pub(crate) expected:PairStamp,pub(crate) selection_epoch:u64,pub(crate) action:LeafAction}
#[derive(Clone,Debug)]
pub(crate) struct Branch{pub(super) publication:Publication,pub(super) node:Arc<UiNode>,pub(super) relations:Vec<Relation>,
    pub(super) current:PairStamp,pub(super) selection:Option<SelectionView>,pub(super) layout:Option<Arc<()>>}

impl Branch{
    pub(crate) fn publication(&self)->&Publication{&self.publication}
    pub(crate) fn node(&self)->&UiNode{&self.node}
    pub(crate) fn selection(&self)->Option<&SelectionView>{self.selection.as_ref()}
}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) struct Pending{pub(super) token:Token,pub(super) cancelable:bool}
#[derive(Clone,Debug)]
pub(crate) struct Projection{
    pub(super) root:Scope,pub(super) pair:PairStamp,pub(super) registry:u64,pub(super) serial:u64,
    pub(super) header:Arc<HeaderRender>,pub(super) relations:Vec<Relation>,pub(super) branches:Vec<Branch>,
    pub(super) pending:Option<Pending>,pub(super) blocked:bool,pub(super) live_v2:bool,
}
impl Projection{
    pub(crate) fn scope(&self)->&Scope{&self.root}
    pub(crate) fn is_live_v2(&self)->bool{self.live_v2}
    pub(crate) fn pair(&self)->PairStamp{self.pair}
    pub(crate) fn registry(&self)->u64{self.registry}
    pub(crate) fn serial(&self)->u64{self.serial}
    pub(crate) fn header(&self)->&HeaderRender{&self.header}
    pub(crate) fn matches_root(&self,spec:&Spec)->bool{
        spec.owner_header.as_ref().is_some_and(|h|Arc::ptr_eq(h,&self.header)&&h.scope==self.root&&h.pair==self.pair)
    }
    pub(crate) fn branches(&self)->&[Branch]{&self.branches}
    pub(crate) fn relations(&self,parent:&Parent)->Option<&[Relation]>{match parent{
        Parent::Root(s) if *s==self.root=>Some(&self.relations),
        Parent::Branch(b)=>self.branches.iter().find(|m|m.publication.scope==*b).map(|m|m.relations.as_slice()),
        _=>None,
    }}
    fn pair_for(&self,parent:&Parent)->Option<PairStamp>{match parent{
        Parent::Root(s) if *s==self.root=>Some(self.pair),
        Parent::Branch(b)=>self.branches.iter().find(|m|m.publication.scope==*b).map(|m|m.current),
        _=>None,
    }}
    pub(crate) fn direct(&self,parent:&Parent,row:&str)->Option<&Branch>{
        self.branches.iter().find(|b|b.publication.token.parent==*parent&&
            b.publication.scope.path.last().is_some_and(|p|p.master_occurrence==row))
    }
    pub(crate) fn loading(&self,parent:&Parent,row:&str)->bool{self.pending.as_ref().is_some_and(|p|
        p.token.parent==*parent&&p.token.path.last().is_some_and(|r|r.master_occurrence==row))}
    pub(crate) fn intent(&self,parent:&Parent,row:&str)->Option<Intent>{
        let expected=self.pair_for(parent)?;let relation=self.relations(parent)?.iter().find(|r|r.occurrence==row)?.clone();
        let kind=if let Some(p)=&self.pending{
            if !p.cancelable||p.token.parent!=*parent||p.token.path.last().is_none_or(|r|r.master_occurrence!=row||r.relation!=relation.slot)||p.token.relation_revision!=relation.revision{return None}
            IntentKind::Cancel(p.token.clone())
        }else{
            if self.blocked{return None}
            if let Some(b)=self.direct(parent,row){
                if self.branches.iter().any(|c|c.publication.scope.under(&b.publication.scope)){return None}
                IntentKind::Collapse(b.publication.clone(),b.current)
            }else{
                if parent.path().len()>=MAX_DEPTH||self.branches.len()>=MAX_MOUNTS{return None}
                IntentKind::Expand
            }
        };
        Some(Intent{version:if self.live_v2{2}else{1},registry:self.registry,parent:parent.clone(),expected,relation,kind})
    }
    pub(crate) fn current(&self,intent:&Intent)->bool{self.intent(&intent.parent,&intent.relation.occurrence).as_ref()==Some(intent)}
    pub(crate) fn leaf_intent(&self,scope:&BranchScope,row:Option<&str>,column:Option<&str>)->Option<LeafIntent>{
        if !self.live_v2||self.blocked||self.pending.is_some()||self.branches.iter().any(|c|c.publication.scope.under(scope)){return None}
        let b=self.branches.iter().find(|b|&b.publication.scope==scope)?;let s=b.selection.as_ref()?;
        let spec=&b.node.data_nav.as_ref()?.0;
        let action=if let Some(row)=row{
            if !spec.rows.iter().any(|r|r.key==row){return None}
            let target=match s.mode{
                SelectionMode::Row=>BodyTarget::Row{row:row.into()},
                SelectionMode::Cell=>{let c=column?;if !spec.columns.iter().any(|x|x.key==c){return None}BodyTarget::Cell{row:row.into(),column:c.into()}},
                SelectionMode::None=>return None,
            };
            if s.target.as_ref()==Some(&target){return None}LeafAction::Select{target}
        }else{
            if column.is_some()||!s.clear||s.target.is_none(){return None}LeafAction::ClearSelection
        };
        Some(LeafIntent{registry:self.registry,serial:self.serial,publication:b.publication.clone(),expected:b.current,selection_epoch:s.epoch,action})
    }
    pub(crate) fn current_leaf(&self,i:&LeafIntent)->bool{
        let current=match &i.action{
            LeafAction::Select{target}=>self.leaf_intent(&i.publication.scope,Some(target.row()),target.column()),
            LeafAction::ClearSelection=>self.leaf_intent(&i.publication.scope,None,None),
            _=>None,
        };
        current.as_ref()==Some(i)
    }
    pub(crate) fn same_layout(&self,other:&Self)->bool{
        self.live_v2==other.live_v2&&self.root==other.root&&self.pair==other.pair&&self.registry==other.registry&&self.relations==other.relations&&self.branches.len()==other.branches.len()&&self.branches.iter().zip(&other.branches).all(|(a,b)|a.publication==b.publication&&a.relations==b.relations&&
            match (&a.layout,&b.layout){
                // Only V2 selection-only exact action comparator permits the
                // original immutable mount layout identity across new pairs.
                (Some(x),Some(y)) if self.live_v2=>Arc::ptr_eq(x,y),
                (None,None) if !self.live_v2=>a.node.data_nav.as_ref().zip(b.node.data_nav.as_ref()).is_some_and(|(x,y)|Arc::ptr_eq(&x.0,&y.0)),
                _=>false,
            })
    }
    pub(crate) fn same(&self,other:&Self)->bool{
        self.same_layout(other)&&self.pair==other.pair&&self.serial==other.serial&&Arc::ptr_eq(&self.header,&other.header)&&self.pending==other.pending&&self.blocked==other.blocked&&
            self.branches.iter().zip(&other.branches).all(|(a,b)|a.current==b.current&&a.selection==b.selection&&a.node.data_nav.as_ref().zip(b.node.data_nav.as_ref()).is_some_and(|(x,y)|Arc::ptr_eq(&x.0,&y.0)))
    }
}
