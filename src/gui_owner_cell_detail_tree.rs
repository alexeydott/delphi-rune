// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual passive C2 placement. Each private retained table owns its
//! immediate parent's bounded viewport, not a duplicate root geometry.
use super::*;
use crate::owner_header::{Scope,PairStamp,detail_tree_model::{Parent,visual::{Projection,Branch,Intent,LeafIntent}}};
pub(super) const GUTTER:f32=24.;
pub(super) const EXTENT:f32=196.;
const PANEL:f32=184.;
const INDENT:f32=16.;
const GAP:f32=6.;
// Live V2 frame edge is actual layout space, not paint-only clipping.
const V2_PANEL_EDGE:f32=1.;
pub(super) fn v2_panel_inner(w:f32)->(f32,f32,f32){
    let x=V2_PANEL_EDGE.min(w.max(0.)*0.5);
    (x,(w-2.*x).max(0.),PANEL-2.*V2_PANEL_EDGE)
}
#[derive(Clone)]
pub(super) struct Context{view:Arc<Projection>,parent:Parent}
#[derive(Default)]
pub(super) struct LocalTree{
    view:Option<Arc<Projection>>,seen:Option<(Scope,u64,u64)>,keys:HashSet<String>,
    // Ingress retirement is independent of transient presentation. Once an
    // exact live V2 projection has been observed, keep forwarding meaningful
    // native edges for this window lifetime; an inactive worker is a no-op.
    observed_live_v2:bool,
}
fn locate<'a>(n:&'a UiNode,name:&str)->Option<&'a UiNode>{
    if !n.visible||!n.enabled{return None}if n.name==name{return Some(n)}
    n.interactive_indices().find_map(|i|locate(&n.children[i],name))
}
fn authoritative(n:&UiNode)->Option<Arc<Projection>>{
    if !n.visible||!n.enabled{return None}
    if let Some(p)=n.owner_detail_tree_view.as_ref().filter(|p|n.data_nav.as_ref().is_some_and(|v|p.matches_root(&v.0))&&p.scope().instance.root==n.name){return Some(p.clone())}
    n.interactive_indices().find_map(|i|authoritative(&n.children[i]))
}
fn hex(s:&str)->String{s.as_bytes().iter().map(|x|format!("{x:02x}")).collect()}
pub(super) fn branch_key(stamp:ViewStamp,b:&Branch)->String{
    let p=b.publication();let scope=&p.scope;let path=scope.path.iter().map(|x|format!("{}-{}",hex(&x.master_occurrence),hex(&x.relation))).collect::<Vec<_>>().join("--");
    format!("{}-c2-{}-{}-{}-{}",root_key(stamp,&scope.root.instance.root),scope.registry,scope.lease,scope.source_incarnation,path)
}
pub(super) fn reconcile(s:&mut WindowState,reset:bool){
    let fresh=authoritative(&s.snapshot.tree);let stamp=s.snapshot.stamp;
    let l=&mut s.owner_cell_ui.detail_tree;
    if reset{l.seen=None;}
    let fresh=fresh.filter(|p|l.seen.as_ref().is_none_or(|(scope,registry,serial)|
        scope.document_generation<p.scope().document_generation||scope.document_generation==p.scope().document_generation&&p.registry()>*registry||
        scope==p.scope()&&p.registry()==*registry&&p.serial()>=*serial));
    let keys=fresh.as_ref().map_or_else(HashSet::new,|p|p.branches().iter().map(|b|branch_key(stamp,b)).collect());
    for k in l.keys.difference(&keys){s.owner_cell_ui.scrolls.remove(k);}
    l.keys=keys;
    if let Some(p)=&fresh{l.seen=Some((p.scope().clone(),p.registry(),p.serial()));l.observed_live_v2|=p.is_live_v2();}
    l.view=fresh;
}
fn live<'a>(s:&'a WindowState,scope:&Scope)->Option<&'a Arc<Projection>>{
    let p=s.owner_cell_ui.detail_tree.view.as_ref().filter(|p|p.scope()==scope)?;
    let n=locate(&s.snapshot.tree,&scope.instance.root)?;
    (n.owner_detail_tree_view.as_ref().is_some_and(|x|Arc::ptr_eq(x,p))&&n.data_nav.as_ref().is_some_and(|v|p.matches_root(&v.0))).then_some(p)
}
pub(super) fn root(s:&WindowState,n:&UiNode,spec:&Arc<Spec>)->Option<Context>{
    let p=n.owner_detail_tree_view.as_ref()?;
    if !p.matches_root(spec)||!live(s,p.scope()).is_some_and(|x|Arc::ptr_eq(x,p)){return None}
    Some(Context{view:p.clone(),parent:Parent::Root(p.scope().clone())})
}
pub(super) fn live_edge_needed(s:&WindowState)->bool{s.owner_cell_ui.detail_tree.observed_live_v2}
pub(super) fn root_busy(s:&WindowState,scope:&Scope)->bool{
    locate(&s.snapshot.tree,&scope.instance.root).is_some_and(|n|n.owner_detail_tree_blocked&&n.data_nav.as_ref().and_then(|v|v.0.owner_header.as_ref()).is_some_and(|h|h.scope==*scope))
}
pub(super) fn current_intent(s:&WindowState,scope:&Scope,pair:PairStamp,i:&Intent)->bool{
    live(s,scope).is_some_and(|p|p.pair()==pair&&p.current(i))
}
pub(super) fn current_leaf(s:&WindowState,scope:&Scope,pair:PairStamp,i:&LeafIntent)->bool{
    live(s,scope).is_some_and(|p|p.pair()==pair&&p.current_leaf(i))
}
impl Context{
    fn current(&self,s:&WindowState)->bool{live(s,self.view.scope()).is_some_and(|x|Arc::ptr_eq(x,&self.view))}
    pub(super) fn branch(&self)->bool{matches!(&self.parent,Parent::Branch(_))}
    fn branch_view(&self)->Option<&Branch>{match &self.parent{
        Parent::Branch(scope)=>self.view.branches().iter().find(|b|&b.publication().scope==scope),
        _=>None,
    }}
    pub(super) fn selected(&self,row:&str,column:&str)->Option<(bool,bool)>{
        self.branch_view()?.selection().map(|m|m.selected(row,column))
    }
    pub(super) fn selection_cell(&self,s:&WindowState,e:El,row:&str,column:&str,key:String)->El{
        if !self.current(s){return e}
        let Some(b)=self.branch_view()else{return e};
        let Some(i)=self.view.leaf_intent(&b.publication().scope,Some(row),Some(column))else{return e};
        // This marker belongs to the root native Drawn and exact mounted
        // stable occurrence/selection epoch; no stock raw/D1 child writer.
        super::chrome::mark_detail_tree_leaf(e,self.view.header(),key,i)
    }
    /// A distinct compact targetless ClearSelection button, always reserves
    /// the same header width when the owner policy allows it. It is inert
    /// when there is no selected target, stale or root-family debt.
    pub(super) fn clear_header(&self,s:&WindowState,e:El,key:&str,w:f32,h:f32)->El{
        let Some(b)=self.branch_view()else{return e};
        if !b.selection().is_some_and(|m|m.clear_allowed())||w<42.{return e}
        const SLOT:f32=22.;
        let t=s.theme.palette();let k=format!("{key}-c2-selection-clear");
        let button=el().key(k.clone()).size(SLOT,h).center().clip_rounded(0.).role("button").label("Clear detail selection").focusable(false)
            .child(text("×").font(TextStyle::new(13.,600.)).color(Color::srgb(t.muted)).inert().a11y_hidden());
        let button=if self.current(s){if let Some(i)=self.view.leaf_intent(&b.publication().scope,None,None){
            super::chrome::mark_detail_tree_leaf(button.hover_fill(Color::srgb(t.hover)),self.view.header(),k,i)
        }else{button.read_only(true).disabled(true)}}else{button.read_only(true).disabled(true)};
        row().size(w,h).gap(0.).clip_rounded(0.).child(e.w(w-SLOT)).child(button)
    }

    pub(super) fn key(&self,s:&WindowState)->Option<String>{match &self.parent{
        Parent::Root(_)=>None,
        Parent::Branch(p)=>self.view.branches().iter().find(|b|b.publication().scope==*p).map(|b|branch_key(s.snapshot.stamp,b)),
    }}
    pub(super) fn gutter(&self)->f32{if self.view.relations(&self.parent).is_some_and(|r|!r.is_empty()){GUTTER}else{0.}}
    pub(super) fn mounted(&self,row:&str)->bool{self.view.direct(&self.parent,row).is_some()}
    pub(super) fn mounted_current(&self,s:&WindowState,row:&str)->bool{self.current(s)&&self.mounted(row)}
    pub(super) fn chevron(&self,s:&WindowState,row:&str,root:&str,h:f32)->El{
        let t=s.theme.palette();let key=format!("{root}-c2-chevron-{}",hex(row));
        let base=el().key(key.clone()).size(GUTTER,h).center().clip_rounded(0.).fill(Color::srgb(t.panel))
            .border_sides([0.,1.,1.,0.],Color::srgb(t.edge));
        if self.view.relations(&self.parent).is_none_or(|r|!r.iter().any(|x|x.occurrence==row)){return base.inert().a11y_hidden()}
        let expanded=self.mounted(row);let loading=self.view.loading(&self.parent,row);
        let symbol=if loading{":"}else if expanded{"-"}else{"+"};
        let label=if loading{"Cancel detail load"}else if expanded{"Collapse details"}else{"Expand details"};
        let button=el().size(GUTTER-4.,(h-4.).max(0.)).center().clip_rounded(0.).role("button").label(label).help(label).expanded(expanded).focusable(false)
            .child(el().size(14.,14.).center().border(1.,Color::srgb(t.edge)).child(text(symbol).font(TextStyle::new(12.,600.)).color(Color::srgb(t.ink)).inert().a11y_hidden()));
        let button=if self.current(s){if let Some(i)=self.view.intent(&self.parent,row){super::chrome::mark_detail_tree(button.key(format!("{key}-target")).hover_fill(Color::srgb(t.hover)),self.view.header(),format!("{key}-target"),i)}else{button.read_only(true).disabled(true)}}else{button.read_only(true).disabled(true)};
        base.child(button)
    }
    pub(super) fn expanded_row(&self,s:&WindowState,occurrence:&str,row_key:String,master:El,total:f32,viewport:f32,height:f32)->El{
        if !self.current(s){return master}
        let Some(b)=self.view.direct(&self.parent,occurrence)else{return master};
        let n=b.node();let Some(spec)=n.data_nav.as_ref().map(|v|v.0.clone())else{return master};
        let key=branch_key(s.snapshot.stamp,b);let ctx=Context{view:self.view.clone(),parent:Parent::Branch(b.publication().scope.clone())};
        let w=(viewport-INDENT*2.).max(0.);
        let panel=el().key(format!("{key}-detail-panel")).size(w,PANEL).sticky_left(INDENT).unmirrored().clip_rounded(0.);
        let panel=if self.view.is_live_v2(){
            // The original painted border clips to its inner padding box,
            // but does not take layout space. Reserve a real structural edge
            // instead: outer frame and all private header/body/viewport
            // content share one actual, explicitly reduced inner rectangle.
            let (x,inner_w,inner_h)=v2_panel_inner(w);
            let framed=panel.fill(Color::srgb(s.theme.palette().edge)).px(x).py(V2_PANEL_EDGE);
            if inner_w>0.{framed.child(super::control_inner(s,n,(inner_w,inner_h),spec,Some(ctx)).pixel_snap(false))}
            else{framed.inert().a11y_hidden()}
        }else{
            // The passive V1 compatibility layout remains unchanged.
            panel.border(1.,Color::srgb(s.theme.palette().edge)).child(super::control_inner(s,n,(w,PANEL),spec,Some(ctx)))
        };
        let detail=col().key(format!("{key}-detail-frame")).size(total,EXTENT).gap(0.)
            .child(el().size(total,GAP)).child(row().size(total,PANEL).gap(0.)
                .child(el().size(INDENT,PANEL).inert().a11y_hidden()).child(panel)).child(el().size(total,GAP));
        col().key(row_key).size(total,height+EXTENT).gap(0.).child(master).child(detail)
    }
}
