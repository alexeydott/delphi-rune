// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! C1 inline authoritative detail view, one real child grid under its master.
//! Parent Pair Spec is never patched; same shared grid renderer, bounded
//! independent child viewport/scroll, native root chevron marker only.
use super::*;
use crate::owner_header::{HeaderRender,PairStamp,Scope,detail::{DetailView,DetailCatalogue,DetailIntent}};
pub(super) const GUTTER:f32=24.;
const INDENT:f32=16.;
const GAP:f32=6.;
const PANEL_H:f32=184.;
pub(super) const EXTENT:f32=PANEL_H+GAP*2.;
#[derive(Clone)]
pub(super) struct Mount{view:DetailView,key:String}
impl Mount{
    pub(super) fn node(&self)->&UiNode{self.view.node()}
    pub(super) fn occurrence(&self)->&str{self.view.occurrence()}
    pub(super) fn lease(&self)->u64{self.view.scope().lease}
}
fn locate<'a>(n:&'a UiNode,name:&str)->Option<&'a UiNode>{
    if !n.visible||!n.enabled{return None}if n.name==name{return Some(n)}
    n.interactive_indices().find_map(|i|locate(&n.children[i],name))
}
fn authoritative(n:&UiNode)->Option<(&UiNode,&Arc<DetailView>)>{
    if !n.visible||!n.enabled{return None}
    if let Some(view)=n.owner_detail_view.as_ref().filter(|v|n.data_nav.as_ref().is_some_and(|p|v.matches_parent(&p.0))){return Some((n,view))}
    n.interactive_indices().find_map(|i|authoritative(&n.children[i]))
}
pub(super) fn current_mount(s:&WindowState)->Option<&Mount>{
    let m=s.owner_cell_ui.detail_mount.as_ref()?;
    let n=locate(&s.snapshot.tree,&m.view.parent().instance.root)?;
    let spec=&n.data_nav.as_ref()?.0;
    let live=n.owner_detail_view.as_ref()?;
    (live.scope()==m.view.scope()&&m.view.matches_parent(spec)&&live.matches_parent(spec)).then_some(m)
}
pub(super) fn for_parent(s:&WindowState,n:&UiNode,spec:&Arc<Spec>)->Option<Mount>{
    let m=current_mount(s)?;
    (n.name==m.view.parent().instance.root&&m.view.matches_parent(spec)).then(||m.clone())
}
pub(super) fn key_for_child(s:&WindowState,n:&UiNode,spec:&Arc<Spec>)->Option<String>{
    let m=current_mount(s)?;m.view.matches_child(n,spec).then(||m.key.clone())
}
fn clear(s:&mut WindowState){if let Some(m)=s.owner_cell_ui.detail_mount.take(){
    s.owner_cell_ui.scrolls.remove(&m.key);let scope=m.view.scope();let prior=s.owner_cell_ui.detail_retired;
    s.owner_cell_ui.detail_retired=Some((scope.document_generation,prior.filter(|(d,_)|*d==scope.document_generation).map_or(scope.lease,|(_,l)|l.max(scope.lease))));
}}
fn mount_key(stamp:crate::host::ViewStamp,view:&DetailView)->String{
    let scope=view.scope();format!("{}-detail-lease-{}-source-{}",root_key(stamp,&view.node().name),scope.lease,scope.owner_incarnation)
}
pub(super) fn reconcile(s:&mut WindowState,reset:bool){
    if !reset&&current_mount(s).is_some(){return}
    clear(s);let Some((_,view))=authoritative(&s.snapshot.tree)else{return};let view=(**view).clone();let scope=view.scope();
    if s.owner_cell_ui.detail_retired.is_some_and(|(doc,l)|doc==scope.document_generation&&scope.lease<=l){return}
    let key=mount_key(s.snapshot.stamp,&view);s.owner_cell_ui.detail_mount=Some(Mount{view,key});
}
#[cfg(test)]pub(super) fn install_test_view(s:&mut WindowState,view:DetailView)->String{
    let key=mount_key(s.snapshot.stamp,&view);let n=s.snapshot.tree.find(&view.parent().instance.root,false).unwrap();n.owner_detail_view=Some(Arc::new(view));
    reconcile(s,false);assert!(current_mount(s).is_some());reconcile_chrome(s,false);key
}
pub(super) fn catalogue(n:&UiNode,spec:&Spec)->Option<Arc<DetailCatalogue>>{
    n.owner_detail_catalogue.as_ref().filter(|c|n.name==c.scope.instance.root&&c.matches_spec(spec)).cloned()
}
pub(super) fn root_busy_scope(s:&WindowState,scope:&Scope)->bool{
    if !scope.instance.path.is_empty(){return false}
    #[cfg(all(windows,target_pointer_width="64"))]if super::detail_tree::root_busy(s,scope){return true}
    locate(&s.snapshot.tree,&scope.instance.root).and_then(|n|catalogue(n,&n.data_nav.as_ref()?.0)).is_some_and(|c|c.scope==*scope&&c.busy())
}
#[cfg(windows)]pub(super) fn current_intent(s:&WindowState,scope:&Scope,pair:PairStamp,intent:&DetailIntent)->bool{
    locate(&s.snapshot.tree,&scope.instance.root).and_then(|n|catalogue(n,&n.data_nav.as_ref()?.0)).is_some_and(|c|c.scope==*scope&&c.pair==pair&&c.intent(&intent.relation.occurrence).as_ref()==Some(intent))
}
pub(super) fn chevron(s:&WindowState,h:&HeaderRender,catalogue:&DetailCatalogue,row:&str,root:&str,height:f32)->El{
    let t=s.theme.palette();let key=format!("{root}-detail-chevron-{}",row.as_bytes().iter().map(|b|format!("{b:02x}")).collect::<String>());
    let empty=||el().key(key.clone()).size(GUTTER,height).fill(Color::srgb(t.panel)).inert().a11y_hidden();
    if catalogue.relation(row).is_none(){return empty()}
    let expanded=catalogue.expanded(row);let loading=catalogue.loading(row);
    let symbol=if loading{"…"}else if expanded{"−"}else{"+"};let label=if loading{"Cancel detail load"}else if expanded{"Collapse details"}else{"Expand details"};
    let e=el().key(key.clone()).size(GUTTER,height).center().clip_rounded(0.).fill(Color::srgb(t.panel)).border_sides([0.,1.,1.,0.],Color::srgb(t.edge))
        .role("button").label(label).help(label).expanded(expanded).focusable(false)
        .child(el().size(14.,14.).center().border(1.,Color::srgb(t.edge)).child(text(symbol).font(TextStyle::new(12.,600.)).color(Color::srgb(t.ink)).inert().a11y_hidden()));
    if let Some(intent)=catalogue.intent(row){super::chrome::mark_detail(e.hover_fill(Color::srgb(t.hover)),h,key,intent)}else{e.read_only(true).disabled(true)}
}
/// A master virtual item retains its real row, with one bounded actual child
/// control immediately below it. Body data/row count/row keys are not changed.
pub(super) fn expanded_row(s:&WindowState,m:&Mount,row_key:String,master:El,total:f32,viewport_width:f32,master_height:f32)->El{
    // No stale detached view, no nested recursion beyond one child.
    let current=current_mount(s).is_some_and(|v|v.key==m.key);
    if !current{return master}
    let Some(spec)=m.node().data_nav.as_ref().map(|n|n.0.clone())else{return master};
    let w=(viewport_width-INDENT*2.).max(0.);
    // The panel is inside the actual master XY viewport. Pin only its
    // horizontal axis to that viewport's physical aperture, preserving the
    // vertical virtual row and the independent child XY scroll. The full
    // parent row is the sticky clamp; both side insets fit at max parent X.
    let panel=el().key(format!("{}-detail-panel",m.key)).size(w,PANEL_H).sticky_left(INDENT).unmirrored().clip_rounded(0.)
        .border(1.,Color::srgb(s.theme.palette().edge)).child(control(s,m.node(),(w,PANEL_H),spec));
    let detail=col().key(format!("{}-detail-frame",m.key)).size(total,EXTENT).gap(0.)
        .child(el().size(total,GAP)).child(row().size(total,PANEL_H).gap(0.)
            .child(el().size(INDENT,PANEL_H).inert().a11y_hidden()).child(panel))
        .child(el().size(total,GAP));
    col().key(row_key).size(total,master_height+EXTENT).gap(0.).child(master).child(detail)
}
