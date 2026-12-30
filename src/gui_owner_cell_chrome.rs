// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Local, read-only integrated grid header preview. The owner catalogue and
//! committed filter display are immutable; no source callback lives here.
use super::{ROW_H,Stamp,WindowState};
use crate::{data_nav::Column,owner_cell_presentation::GridChromePreview,owner_header::{Action,HeaderRender,PairStamp,Scope,SortTerm}};
use rune::{Color,El,Key,TextStyle,Tx,col,el,row,text};
#[cfg(windows)]
#[path="gui_owner_cell_filter.rs"]
mod inline_filter;
#[cfg(windows)]
#[path="gui_owner_cell_calendar.rs"]
mod date_calendar;
#[cfg(windows)]
#[path="gui_owner_cell_facet.rs"]
mod facet_popup;
#[cfg(windows)]
#[path="gui_owner_cell_paged.rs"]
mod paged_popup;
use rune_kit_core::{ScrollBar,ScrollBarStyle};

pub(super) const FILTER_H:f32=24.;
const STATUS_H:f32=26.;
const CORNER_W:f32=28.;
#[cfg(all(windows,target_pointer_width="64"))]const C2_READY_MARK:&str="rune-c2-renderer-ready:";
#[cfg(all(windows,target_pointer_width="64"))]
#[derive(Clone,Debug)]
struct C2CapabilityMarker{scope:Scope,pair:PairStamp,root:String,key:String,header:std::sync::Arc<HeaderRender>}
#[cfg(all(windows,target_pointer_width="64"))]
impl PartialEq for C2CapabilityMarker{
    fn eq(&self,o:&Self)->bool{self.scope==o.scope&&self.pair==o.pair&&self.root==o.root&&self.key==o.key&&std::sync::Arc::ptr_eq(&self.header,&o.header)}
}
#[cfg(all(windows,target_pointer_width="64"))]
impl Eq for C2CapabilityMarker{}
/// Same immutable root HeaderRender allocation in the actual visible snapshot
/// and local navigation cache. A reconstructed same-pair value is not proof.
#[cfg(all(windows,target_pointer_width="64"))]
fn c2_current_header<'a>(s:&'a WindowState,name:&str)->Option<&'a std::sync::Arc<HeaderRender>>{
    fn locate<'a>(n:&'a crate::UiNode,name:&str)->Option<&'a crate::UiNode>{
        if !n.visible||!n.enabled{return None}
        if n.name==name{return Some(n)}
        n.interactive_indices().find_map(|i|locate(&n.children[i],name))
    }
    let snap=locate(&s.snapshot.tree,name)?.data_nav.as_ref()?.0.owner_header.as_ref()?;
    let nav=s.nav.tables.get(name)?.source.owner_header.as_ref()?;
    std::sync::Arc::ptr_eq(snap,nav).then_some(nav)
}
const POP_ROW:f32=24.;
const POP_HEAD:f32=28.;
const POP_MARGIN:f32=4.;
const POP_MAX_W:f32=320.;
const POP_MAX_H:f32=280.;
const POP_WIDTH_FRACTION:f32=0.72;
const POP_HEIGHT_FRACTION:f32=0.60;

// Stable identity is independent of mutable geometry/data/filter epochs.
// The empty path is the root preview. A child will use the parent occurrence
// key plus relation slot, not the displayed record or caption.
#[derive(Clone,Debug,PartialEq,Eq)]
struct GridInstanceKey {root:String,occurrence_path:Vec<(String,String)>}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) struct OpenKey {
    table:String,instance:GridInstanceKey,generation:u64,source_epoch:u64,attachment:u64,scope_epoch:u64,integrated:Option<Scope>,
}
impl OpenKey {
    fn new(table:&str,preview:&GridChromePreview,stamp:&Stamp,integrated:Option<&HeaderRender>)->Self{
        let occurrence_path=integrated.map_or_else(Vec::new,|r|r.scope.instance.path.iter().map(|p|(p.master_occurrence.clone(),p.relation.clone())).collect());
        Self{table:table.into(),instance:GridInstanceKey{root:preview.instance.clone(),occurrence_path},
            generation:stamp.generation,source_epoch:stamp.source_epoch,attachment:stamp.attachment,scope_epoch:stamp.scope_epoch,integrated:integrated.map(|r|r.scope.clone())}
    }
    pub(super) fn current(&self,s:&WindowState)->bool{
        // The navigation cache may retain an absent table. Validate the live
        // interactive authored tree, including parent tabs/visibility, instead.
        fn locate<'a>(n:&'a crate::UiNode,name:&str)->Option<&'a crate::UiNode>{
            if !n.visible||!n.enabled{return None}
            if n.name==name{return Some(n)}
            n.interactive_indices().find_map(|i|locate(&n.children[i],name))
        }
        let n=if self.instance.occurrence_path.is_empty(){locate(&s.snapshot.tree,&self.table)}else{super::detail::current_mount(s).filter(|m|m.node().name==self.table).map(|m|m.node())};
        let Some(n)=n else{return false};
        let Some(spec)=n.data_nav.as_ref().map(|nav|&nav.0)else{return false};
        let Some(v)=spec.owner_cell.as_ref()else{return false};
        let integrated=spec.owner_header.as_deref();
        if self.integrated.as_ref()!=integrated.map(|r|&r.scope){return false}
        let Some(p)=integrated.map(|r|&r.chrome).or_else(||spec.owner_cell_presentation.as_ref().and_then(|v|v.grid_chrome_preview()))else{return false};
        let occurrence_path=integrated.map_or_else(Vec::new,|r|r.scope.instance.path.iter().map(|p|(p.master_occurrence.clone(),p.relation.clone())).collect());
        self.instance.root==p.instance&&self.instance.occurrence_path==occurrence_path&&
            self.generation==v.stamp.generation&&self.source_epoch==v.stamp.source_epoch&&
            self.attachment==v.stamp.attachment&&self.scope_epoch==v.stamp.scope_epoch
    }
}
#[derive(Clone,Copy,Debug)]
pub(super) struct Layout {pub(super) viewport:[f32;2],size:[f32;2],status:f32,corner:f32,strip:f32}
impl Layout {
    pub(super) fn new(s:&WindowState,w:f32,h:f32)->Self{
        let w=w.max(0.);let h=h.max(0.);
        let status=STATUS_H.min(h);
        let corner=CORNER_W.min(w);
        // Paired gutter tracks need actual room beside and below the viewport.
        let strip=ScrollBarStyle::windows(s.theme.kit()).strip();
        Self{viewport:[(w-corner-strip).max(0.),(h-status-strip).max(0.)],size:[w,h],status,corner,strip}
    }
    fn popup(self,count:usize)->Option<PopupLayout>{self.popup_extra(count,0)}
    fn popup_extra(self,count:usize,extra:usize)->Option<PopupLayout>{
        // A column catalogue is a compact dropdown, not a replacement
        // for the data viewport. Preserve visible grid context to the right
        // and below even for a large catalogue; the list owns one Y scroll.
        let w=(self.size[0]-2.*POP_MARGIN).min(POP_MAX_W).min(self.size[0]*POP_WIDTH_FRACTION);
        let y=self.status+ROW_H;
        let available=(self.size[1]-y-POP_MARGIN).max(0.);
        let h=available.min(POP_MAX_H).min(available*POP_HEIGHT_FRACTION)
            .min(POP_HEAD+POP_ROW*(count.max(1)+extra) as f32);
        // A tiny viewport must not create clipped or inaccessible controls.
        if w<116.||h<POP_HEAD+POP_ROW{return None}
        Some(PopupLayout{w,h,y,cols:1,list_w:(w-self.strip-2.*POP_MARGIN).max(0.),
            list_h:h-POP_HEAD})
    }
}
#[derive(Clone,Copy,Debug)]
struct PopupLayout {w:f32,h:f32,y:f32,cols:usize,list_w:f32,list_h:f32}

fn separator(w:f32,h:f32,t:&crate::theme::Palette)->El{
    el().size(w,h).fill(Color::srgb(t.edge)).inert().a11y_hidden()
}
fn close(s:&mut WindowState,who:&OpenKey,corner:&str,tx:&mut Tx){
    if s.owner_cell_ui.chrome_open.as_ref()==Some(who){
        s.owner_cell_ui.chrome_open=None;tx.focus(corner.to_owned(),true);
    }
}

/// Sticky filter display uses the very same ordered widths as heading/body.
/// No faux data row/row key or actionable editor is registered. Only the
/// owner-authored display is shown; editable targets come with Wave 2/3.
pub(super) fn filter_row(s:&WindowState,key:&str,total:f32,columns:&[Column],preview:&GridChromePreview,style:TextStyle,integrated:Option<&HeaderRender>,_host_size:[f32;2])->El{
    #[cfg(not(windows))]let _=integrated;
    let t=s.theme.palette();
    let mut out=row().key(format!("{key}-inline-filters")).size(total,FILTER_H).gap(0.)
        .fill(Color::srgb(t.panel)).on_press(|_:&mut WindowState|{}).focusable(false)
        .role("group").label("Column filter values");
    for (i,c) in columns.iter().enumerate(){
        let display=preview.column(&c.key).and_then(|p|p.filter_text.as_deref());
        let mut cell=el().key(format!("{key}-inline-filter-{i}")).size(c.width,FILTER_H).clip_rounded(0.)
            .border_sides([0.,1.,1.,0.],Color::srgb(t.edge)).fill(Color::srgb(t.panel))
            .on_press(|_:&mut WindowState|{}).focusable(false).role("group");
        #[cfg(windows)]
        if let Some(h)=integrated.filter(|h|h.header.inline_filter_profile==Some(crate::owner_header::FilterProfile::B1)){
            cell=cell.child(filter_cell(s,h,key,c,style,_host_size));
            out=out.child(cell);continue
        }
        if let Some(v)=display{
            let field_w=(c.width-6.).max(0.);
            cell=cell.child(el().key(format!("{key}-filter-value-{i}")).absolute(3.,3.).size(field_w,FILTER_H-6.)
                .radius(2.).border(1.,Color::srgb(t.edge)).fill(Color::srgb(t.field)).clip_rounded(2.).padding(2.)
                .role("textbox").label(format!("Filter: {}",c.label)).read_only(true).a11y_value(v.to_owned())
                .help(if v.is_empty(){c.label.clone()}else{format!("{}: {v}",c.label)}).focusable(false)
                .child(text(v).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()));
        }
        out=out.child(cell);
    }
    out
}

// Operator affordances are vectors, not truncated captions. Retain the
// existing stable button marker and full accessible/help name on the parent.
#[cfg(windows)]
fn filter_operator_glyph(op:crate::owner_header::FilterOperator)->&'static rune::Icon{
    use crate::owner_header::FilterOperator::*;
    static EQ:rune::Icon=rune::Icon{name:"grid-filter-equal",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M3 6h10M3 10h10"/>"#};
    static NE:rune::Icon=rune::Icon{name:"grid-filter-not-equal",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M3 6h10M3 10h10M11 3 5 13"/>"#};
    static LT:rune::Icon=rune::Icon{name:"grid-filter-less",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="m11 3-6 5 6 5"/>"#};
    static LE:rune::Icon=rune::Icon{name:"grid-filter-less-equal",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="m11 2-6 4 6 4M5 13h7"/>"#};
    static GT:rune::Icon=rune::Icon{name:"grid-filter-greater",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="m5 3 6 5-6 5"/>"#};
    static GE:rune::Icon=rune::Icon{name:"grid-filter-greater-equal",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="m5 2 6 4-6 4M4 13h7"/>"#};
    static START:rune::Icon=rune::Icon{name:"grid-filter-starts",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M3 3v10M6 8h7m-3-3 3 3-3 3"/>"#};
    static LIKE:rune::Icon=rune::Icon{name:"grid-filter-wildcard",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M8 2v12M2.8 5l10.4 6M2.8 11l10.4-6"/>"#};
    static BLANK:rune::Icon=rune::Icon{name:"grid-filter-blank",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M3 4h10v8H3z"/>"#};
    static NONBLANK:rune::Icon=rune::Icon{name:"grid-filter-nonblank",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M3 4h10v8H3zM6 8h4"/>"#};
    static RAW:rune::Icon=rune::Icon{name:"grid-filter-owner-raw",view:16.,body:r#"<path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M6 2H5v4L3 8l2 2v4h1M10 2h1v4l2 2-2 2v4h-1"/>"#};
    match op{Equal=>&EQ,NotEqual=>&NE,Less=>&LT,LessEqual=>&LE,Greater=>&GT,GreaterEqual=>&GE,
        Starts=>&START,Contains=>&rune_kit_core::glyphs::SEARCH,Like=>&LIKE,Blanks=>&BLANK,NonBlanks=>&NONBLANK,OwnerRaw=>&RAW,FacetSet=>&rune_kit_core::glyphs::SEARCH}
}

#[cfg(windows)]
fn manual_editable<'a>(h:&'a crate::owner_header::Header,column:&str)->Option<&'a crate::owner_header::FilterProjection>{
    inline_filter::editable(h,column).filter(|p|p.date_picker.is_none())
}
#[cfg(all(test,windows,target_pointer_width="64"))]
thread_local!{static OMIT_SCALAR_HELP:std::cell::Cell<bool>=const{std::cell::Cell::new(false)};}
#[cfg(all(test,windows,target_pointer_width="64"))]
thread_local!{static D5_OLD_MARGINS:std::cell::Cell<Option<(f32,f32)>>=const{std::cell::Cell::new(None)};}
#[cfg(windows)]
fn filter_cell(s:&WindowState,h:&HeaderRender,root:&str,c:&Column,style:TextStyle,host_size:[f32;2])->El{
    let t=s.theme.palette();
    let p=h.header.column(&c.key).and_then(|x|x.inline_filter.as_ref());
    let clear=p.is_some_and(|p|p.can_clear()&&p.paged_values.is_none());
    let clear_w=if clear&&c.width>=30.{18.}else{0.};
    let inner=(c.width-6.-clear_w).max(0.);
    let mut body=row().absolute(3.,3.).size((c.width-6.).max(0.),FILTER_H-6.).gap(0.);
    let field_key=format!("{root}-b1-filter-{}",stable_suffix(&c.key));
    if let Some(_p)=paged_popup::projection(&h.header,&c.key).filter(|p|inner>=40.&&paged_popup::can_fit(host_size,paged_popup::finite_profile(p))){
        let v=h.header.column(&c.key).map_or("",|x|x.filter_summary.as_str());
        let label=if v.is_empty(){format!("Choose filter values: {}",c.label)}else{format!("Choose filter values: {} ({v})",c.label)};
        let field=row().key(field_key.clone()).size(inner,FILTER_H-6.).radius(2.).center_y().gap(0.)
            .border(1.,Color::srgb(t.edge)).fill(Color::srgb(t.field)).clip_rounded(2.)
            .role("button").expanded(s.owner_cell_ui.chooser_native.paged().is_some_and(|p|p.current(h)&&p.column==c.key))
            .label(label.clone()).help(label)
            .child(el().size((inner-20.).max(0.),FILTER_H-6.).padding(2.).clip_rounded(0.)
                .child(text(if v.is_empty(){"All values"}else{v}).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()))
            .child(el().size(20.,FILTER_H-6.).center().child(facet_funnel(t.icon).inert().a11y_hidden()));
        body=body.child(mark_target(field,h,field_key.clone(),Target::Paged(paged_popup::Target::Open{
            column:c.key.clone(),field:field_key,root:root.into()})).focusable(true));
    }else if let Some(_p)=facet_popup::projection(&h.header,&c.key).filter(|_|inner>=40.&&facet_popup::can_fit(host_size)){
        let v=h.header.column(&c.key).map_or("",|x|x.filter_summary.as_str());
        let label=if v.is_empty(){format!("Choose filter values: {}",c.label)}else{format!("Choose filter values: {} ({v})",c.label)};
        let field=row().key(field_key.clone()).size(inner,FILTER_H-6.).radius(2.).center_y().gap(0.)
            .border(1.,Color::srgb(t.edge)).fill(Color::srgb(t.field)).clip_rounded(2.)
            .role("button").expanded(s.owner_cell_ui.chooser_native.facet().is_some_and(|p|p.current(h)&&p.column==c.key))
            .label(label.clone()).help(label)
            .child(el().size((inner-20.).max(0.),FILTER_H-6.).padding(2.).clip_rounded(0.)
                .child(text(if v.is_empty(){"All values"}else{v}).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()))
            .child(el().size(20.,FILTER_H-6.).center().child(facet_funnel(t.icon).inert().a11y_hidden()));
        body=body.child(mark_target(field,h,field_key.clone(),Target::Facet(facet_popup::Target::Open{
            column:c.key.clone(),field:field_key,root:root.into()})).focusable(true));
    }else if let Some(p)=date_calendar::projection(&h.header,&c.key).filter(|p|inner>=48.&&date_calendar::can_fit(p,s.theme.kit(),host_size)){
        let policy=p.policy.as_ref().expect("calendar policy");
        let current=inline_filter::initial(p).expect("calendar committed projection");
        let active=s.owner_cell_ui.chooser_native.calendar().filter(|v|v.current(h)&&v.column==c.key);
        let op=active.map_or(date_calendar::operator(p,false).expect("calendar comparison"),|v|v.operator());
        let op_width=if policy.operators.iter().filter(|op|matches!(op,crate::owner_header::FilterOperator::Equal|crate::owner_header::FilterOperator::NotEqual|
            crate::owner_header::FilterOperator::Less|crate::owner_header::FilterOperator::LessEqual|crate::owner_header::FilterOperator::Greater|crate::owner_header::FilterOperator::GreaterEqual)).count()>1{28.}else{20.};
        let k=format!("{field_key}-operator");
        let label=format!("Operator: {}",inline_filter::op_label(op));
        let button=el().key(k.clone()).size(op_width,FILTER_H-6.).center().clip_rounded(2.)
            .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("button").label(label.clone()).help(label)
            .child(rune::icon(filter_operator_glyph(op),14.).color(Color::srgb(t.ink)).inert().a11y_hidden());
        let button=if op_width==28.{mark_target(button,h,k,Target::Calendar(date_calendar::Target::Open{column:c.key.clone(),field:field_key.clone(),root:root.into(),cycle:true}))}
            else{button.role("img").read_only(true).focusable(false)};
        let width=(inner-op_width).max(0.);
        let label=if current.1.is_empty(){format!("Choose date: {}",c.label)}else{format!("Choose date: {} ({})",c.label,current.1)};
        let field=row().key(field_key.clone()).size(width,FILTER_H-6.).radius(2.).center_y().gap(0.)
            .border(1.,Color::srgb(t.edge)).fill(Color::srgb(t.field)).clip_rounded(2.)
            .role("button").expanded(active.is_some()).label(label.clone()).help(label)
            .child(el().size((width-20.).max(0.),FILTER_H-6.).padding(2.).clip_rounded(0.)
                .child(text(current.1).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()))
            .child(el().size(20.,FILTER_H-6.).center().child(rune::icon(&rune_kit_core::glyphs::CALENDAR,14.)
                .color(Color::srgb(t.icon)).inert().a11y_hidden()));
        body=body.child(button).child(mark_target(field,h,field_key.clone(),Target::Calendar(date_calendar::Target::Open{
            column:c.key.clone(),field:field_key,root:root.into(),cycle:false})).focusable(true));
    }else if let Some(p)=manual_editable(&h.header,&c.key).filter(|_|inner>=48.){
        let policy=p.policy.as_ref().expect("editable policy");
        let target=Target::Focus{column:c.key.clone(),field:field_key.clone()};
        let draft=s.owner_cell_ui.chooser_native.draft().filter(|d|d.id.scope==h.scope&&d.id.pair==h.pair&&d.id.column==c.key);
        let (initial_op,initial_text)=inline_filter::initial(p).expect("validated scalar projection");
        let op=draft.map_or(initial_op,|d|d.operator);
        let op_width=if policy.operators.len()>1{28.}else{20.};
        let op_key=format!("{field_key}-operator");
        let help=format!("Operator: {}",inline_filter::op_label(op));
        let mut button=el().key(op_key.clone()).size(op_width,FILTER_H-6.).center().clip_rounded(2.)
            .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("button").label(help.clone())
            .child(rune::icon(filter_operator_glyph(op),14.).key(format!("{op_key}-glyph")).color(Color::srgb(t.ink)).inert().a11y_hidden());
        // Only the retained matrix omits this one operator's stock hover help.
        #[cfg(all(test,target_pointer_width="64"))]
        let omit_help=c.key=="u:1"&&OMIT_SCALAR_HELP.with(|s|s.get());
        #[cfg(not(all(test,target_pointer_width="64")))]
        let omit_help=false;
        if !omit_help{button=button.help(help);}
        if policy.operators.len()>1{button=mark_target(button,h,op_key,Target::Operator{column:c.key.clone(),field:field_key.clone()});}
        else{button=button.role("img").read_only(true).focusable(false);}
        // Independent DIP edge reconstruction can make touching siblings
        // overlap. Split one DIP across both sides of the editor in both
        // states. Keep the operator and the 18 DIP Clear at full width.
        let (field_left,field_right)=(0.5_f32,0.5_f32);
        #[cfg(all(test,windows,target_pointer_width="64"))]
        let (field_left,field_right)=D5_OLD_MARGINS.with(|s|s.get().unwrap_or((field_left,field_right)));
        let w=(inner-op_width-field_left-field_right).max(0.);
        // Only one real stock TextEdit model exists. The passive field and
        // active input retain exactly the same geometry and stable key.
        let f=if let Some(d)=draft{
            rune::text_input(&d.edit,style).single_line().px(2.).align_y(rune::Align::Center)
                .color(Color::srgb(t.ink)).caret(Color::srgb(t.ink),Color::srgb(t.selected))
                // Refuse all stock semantic/synthetic mutation. Actual V2
                // records are routed to this exact same TextEdit below.
                .on_edit_opt(rune::edit_access_opt(|_:&mut WindowState|None))
        }else{el().padding(2.).child(text(initial_text).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden())};
        let invalid=draft.is_some_and(|d|d.invalid(&h.header));
        let reserved=s.owner_cell_ui.chooser_native.scalar_focus_reserved(h,&c.key,&field_key);
        body=body.child(button).child(mark_target(f.key(field_key.clone()).size(w,FILTER_H-6.).ml(field_left).mr(field_right).radius(2.)
            .border(1.,Color::srgb(if invalid{t.error}else{t.edge})).fill(Color::srgb(t.field)).clip_rounded(2.)
            .role("textbox").label(format!("Filter: {}",c.label)).invalid(invalid),h,field_key,target)
            .focusable(draft.is_some()||reserved).tab_always(false));
    }else{
        let v=h.header.column(&c.key).map_or("",|x|x.filter_summary.as_str());
        let reason=if manual_editable(&h.header,&c.key).is_some()||date_calendar::projection(&h.header,&c.key).is_some()||facet_popup::projection(&h.header,&c.key).is_some()||paged_popup::projection(&h.header,&c.key).is_some(){"Filter editor needs more room"}
            else if p.is_some_and(|p|!matches!(&p.committed,crate::owner_header::FilterCommitted::Absent)){"Applied filter (read-only)"}
            else{"Filter unavailable"};
        // No faux white editable textbox for an unsupported/opaque/too
        // narrow field. The owner summary stays visible; explicit Clear,
        // when permitted, is its own existing native action on the right.
        let help=if v.is_empty(){format!("{}: {reason}",c.label)}else{format!("{}: {reason}: {v}",c.label)};
        body=body.child(el().key(field_key).size(inner,FILTER_H-6.).fill(Color::srgb(t.panel))
            .clip_rounded(2.).padding(2.).role("group").label(help.clone()).help(help).read_only(true).focusable(false)
            .child(text(if v.is_empty(){"—"}else{v}).font(style).color(Color::srgb(t.muted)).truncate().inert().a11y_hidden()));
    }
    if clear_w>0.{
        let k=format!("{root}-b1-clear-{}",stable_suffix(&c.key));
        body=body.child(action_button(s,h,k,Action::ClearFilter{column:c.key.clone()},"×",clear_w,style).h(FILTER_H-6.)
            .label(format!("Clear filter: {}",c.label)).help(format!("Clear filter: {}",c.label)));
    }
    body
}

fn popup(s:&WindowState,p:&GridChromePreview,who:&OpenKey,root:&str,corner:&str,l:PopupLayout,style:TextStyle,integrated:Option<&HeaderRender>)->El{
    let t=s.theme.palette();
    let close_key=format!("{root}-chooser-close");
    let c1=who.clone();let k1=corner.to_owned();
    let c2=who.clone();let k2=corner.to_owned();
    let visible=p.columns.iter().filter(|c|c.visible).count();
    let title_text=if let Some(h)=integrated{
        let mutable=h.header.columns.iter().filter(|c|c.eligible&&c.visibility&&!c.mandatory).collect::<Vec<_>>();
        let selected=mutable.iter().filter(|c|c.visible).count();
        let state=if mutable.is_empty(){"Locked"}else if selected==0{"None"}else if selected==mutable.len(){"All"}else{"Mixed"};
        format!("Columns: {visible}/{} ({state})",p.columns.len())
    }else{format!("Columns: {visible}/{}",p.columns.len())};
    let title=row().key(format!("{root}-chooser-title")).size(l.w,POP_HEAD).items_center().gap(0.)
        .child(el().size((l.w-POP_HEAD-POP_MARGIN).max(0.),POP_HEAD).padding(4.).clip_rounded(0.)
            .child(text(title_text).font(TextStyle{weight:600.,..style})
                .color(Color::srgb(t.ink)).truncate()))
        .child(el().key(close_key).size(POP_HEAD,POP_HEAD).center().role("button").label("Close columns")
            .focusable(true).press_on_return().focus_ring(1.,0.,Color::srgb(t.focus))
            .hover_fill(Color::srgb(t.hover)).press_fill(Color::srgb(t.press))
            .child(text("×").font(TextStyle::new(17.,500.)).color(Color::srgb(t.ink)).inert())
            .on_press(move|s:&mut WindowState,tx:&mut Tx|close(s,&c1,&k1,tx))
            .on_key(move|s:&mut WindowState,e,tx|if e.key==Key::Escape&&s.owner_cell_ui.chrome_open.as_ref()==Some(&c2){close(s,&c2,&k2,tx);true}else{false}));
    let mut contents=col().key(format!("{root}-chooser-items")).w(l.list_w).gap(0.);
    let item_w=l.list_w/l.cols as f32;
    let mut ordered=p.columns.iter().collect::<Vec<_>>();
    if integrated.is_some()&&s.owner_cell_ui.chrome_sorted.as_ref()==Some(who){
        ordered.sort_by(|a,b|a.caption.cmp(&b.caption).then(a.key.cmp(&b.key)));
    }
    if let Some(h)=integrated{
        let controls=row().key(format!("{root}-chooser-bulk")).size(l.list_w,POP_ROW).gap(0.)
            .child(action_button(s,h,format!("{root}-chooser-all"),Action::SetEligibleVisibility{visible:true},"All",l.list_w*0.5,style))
            .child(action_button(s,h,format!("{root}-chooser-none"),Action::SetEligibleVisibility{visible:false},"None",l.list_w*0.5,style));
        let id=who.clone();let sorted=s.owner_cell_ui.chrome_sorted.as_ref()==Some(who);
        let sorted_item=el().key(format!("{root}-chooser-sorted-list")).size(l.list_w,POP_ROW).padding(3.).role("checkbox")
            .label("Sorted list").checked(sorted).focusable(true).press_on_return()
            .on_press(move|s:&mut WindowState|{if id.current(s){s.owner_cell_ui.chrome_sorted=if s.owner_cell_ui.chrome_sorted.as_ref()==Some(&id){None}else{Some(id.clone())}}})
            .child(text(if sorted{"✓ Sorted list"}else{"Sorted list"}).font(style).color(Color::srgb(t.ink)).truncate());
        contents=contents.child(controls).child(sorted_item);
        for preset in &h.header.presets{
            contents=contents.child(action_button(s,h,format!("{root}-chooser-preset-{}",stable_suffix(&preset.key)),Action::ApplyPreset{preset:preset.key.clone()},&preset.caption,l.list_w,style));
        }
    }
    for (r,chunk) in ordered.chunks(l.cols).enumerate(){
        let mut line=row().key(format!("{root}-chooser-row-{r}")).size(l.list_w,POP_ROW).gap(0.);
        for (i,c) in chunk.iter().enumerate(){
            let ix=r*l.cols+i;
            let item_color=if r%2==0{t.field}else{t.row_alt};
            // This is a passive catalogue in Wave 1. State is shown, but no
            // checkbox can dispatch a fake or optimistic source mutation.
            let item_key=if integrated.is_some(){format!("{root}-chooser-item-{}",stable_suffix(&c.key))}else{format!("{root}-chooser-item-{ix}")};
            let mut item=el().key(item_key.clone()).size(item_w,POP_ROW).clip_rounded(0.)
                .fill(Color::srgb(item_color)).role("checkbox").label(c.caption.clone())
                .help(c.caption.clone()).checked(c.visible).focusable(false)
                .child(crate::rune_renderer::check_mark(c.visible,POP_ROW,t).inert().a11y_hidden())
                .child(text(c.caption.clone()).absolute(23.,3.).size((item_w-27.).max(0.),POP_ROW-6.)
                    .font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden());
            if let Some(h)=integrated.filter(|h|!super::detail::root_busy_scope(s,&h.scope)){
                let action=Action::SetColumnVisible{column:c.key.clone(),visible:!c.visible};
                item=mark_action(item,h,item_key,action);
            }else{item=item.read_only(true).disabled(true);}
            line=line.child(item);
        }
        contents=contents.child(line);
    }
    if p.columns.is_empty(){
        contents=contents.child(el().size(l.list_w,POP_ROW).padding(4.)
            .child(text("No columns").font(style).color(Color::srgb(t.muted)).truncate()));
    }
    let list=col().key(format!("{root}-chooser-list")).size(l.list_w,l.list_h).scroll(rune::ScrollSpec{stick_bottom:false})
        .child(contents)
        .scroll_bar_styled(ScrollBarStyle::windows(s.theme.kit()).gutter().always_visible());
    col().key(format!("{root}-chooser-popup")).absolute(POP_MARGIN,l.y).size(l.w,l.h).gap(0.).raise()
        .fill(Color::srgb(t.field)).border(1.,Color::srgb(t.edge)).clip_rounded(2.)
        .on_press(|_:&mut WindowState|{}).preserve_focus_on_press(true).focusable(false).role("group").label(if integrated.is_some(){"Columns"}else{"Columns preview"})
        .child(title).child(row().size(l.w,l.list_h).gap(0.).child(el().size(POP_MARGIN,l.list_h)).child(list))
}

pub(super) fn compose_owned(s:&WindowState,name:&str,key:&str,root:El,viewport:El,p:&GridChromePreview,stamp:&Stamp,l:Layout,style:TextStyle,integrated:Option<&HeaderRender>)->El{
    let t=s.theme.palette();let [w,h]=l.size;
    let who=OpenKey::new(name,p,stamp,integrated);
    let corner=format!("{key}-column-chooser");
    let pop=if let Some(h)=integrated{l.popup_extra(p.columns.len(),2+h.header.presets.len())}else{l.popup(p.columns.len())};
    let opened=pop.is_some()&&s.owner_cell_ui.chrome_open.as_ref()==Some(&who);
    let activate=who.clone();let close_at=who.clone();let focus=corner.clone();
    let focus2=corner.clone();let popup_focus=format!("{key}-chooser-close");
    // Local root-fixed status row is deliberately not part of horizontal data
    // scrolling. The owner summary is opaque even with grouped criteria.
    let summary=if p.summary.is_empty(){"No applied filter"}else{p.summary.as_str()};
    #[cfg(windows)]let guide=integrated.and_then(|h|s.owner_cell_ui.chooser_native.resize_guide(h,key));
    #[cfg(windows)]let resize_summary=guide.map(|(_,width)|format!("Width: {:.1} DIP",width));
    #[cfg(windows)]let summary=resize_summary.as_deref().unwrap_or(summary);
    let status=el().key(format!("{key}-filter-status")).size(w,l.status).padding(4.).clip_rounded(0.)
        .fill(Color::srgb(t.panel)).help(summary.to_owned()).label(summary.to_owned())
        .on_press(|_:&mut WindowState|{}).focusable(false).role("status")
        .child(text(summary).font(style).color(Color::srgb(t.ink)).truncate().inert());
    let mut selector=el().key(corner.clone()).size(l.corner,ROW_H.min((h-l.status).max(0.))).center()
        .role("button").label("Columns").expanded(opened).help("Show column catalogue").focusable(pop.is_some())
        .disabled(pop.is_none()).press_on_return().focus_ring(1.,0.,Color::srgb(t.focus))
        .fill(Color::srgb(if opened{t.selected}else{t.panel})).border(1.,Color::srgb(t.edge))
        .child(col().size(14.,14.).gap(2.).center().inert().a11y_hidden()
            .child(separator(12.,2.,t)).child(separator(12.,2.,t)).child(separator(12.,2.,t)));
    #[cfg(all(windows,target_pointer_width="64"))]if let Some(header)=c2_current_header(s,name).filter(|h|
        integrated.is_some_and(|i|std::ptr::eq(i,h.as_ref()))&&h.scope.instance.path.is_empty()&&
        !super::detail::root_busy_scope(s,&h.scope)&&!opened&&s.owner_cell_ui.chooser_native.calendar().is_none()&&
        s.owner_cell_ui.chooser_native.facet().is_none()&&s.owner_cell_ui.chooser_native.paged().is_none()){
        let h=header.as_ref();
        // Local corner retains its exact old stock behavior. This distinct
        // tag is visual observation only, not a source proposal target.
        selector=selector.test_id(format!("{C2_READY_MARK}{corner}")).data(C2CapabilityMarker{
            scope:h.scope.clone(),pair:h.pair,root:key.into(),key:corner.clone(),header:header.clone()});
    }
    if pop.is_some(){
        selector=selector.hover_fill(Color::srgb(t.hover)).press_fill(Color::srgb(t.press))
            .on_press(move|s:&mut WindowState,tx:&mut Tx|{
                #[cfg(windows)]if s.owner_cell_ui.chooser_native.facet().is_some()||s.owner_cell_ui.chooser_native.paged().is_some(){return}
                if !activate.current(s){return}
                if s.owner_cell_ui.chrome_open.as_ref()==Some(&activate){
                    close(s,&activate,&focus,tx);
                }else{
                    s.owner_cell_ui.chrome_open=Some(activate.clone());tx.focus(popup_focus.clone(),true);
                }
            })
            .on_key(move|s:&mut WindowState,e,tx|if e.key==Key::Escape&&s.owner_cell_ui.chrome_open.as_ref()==Some(&close_at){close(s,&close_at,&focus2,tx);true}else{false});
    }
    let rail=col().key(format!("{key}-chrome-rail")).size(l.corner,(h-l.status).max(0.)).gap(0.)
        .fill(Color::srgb(t.panel)).child(selector);
    let mut root=root.gap(0.).child(status)
        .child(row().size(w,(h-l.status).max(0.)).gap(0.).child(rail).child(viewport));
    // Root-relative guide, clipped to the shared header/body viewport, not
    // the status band or either scrollbar. No layout or input authority.
    #[cfg(windows)]if let Some(guide)=integrated.and_then(|h|s.owner_cell_ui.chooser_native.resize_overlay(h,key,l,Color::srgb(t.focus))){
        root=root.child(guide);
    }
    #[cfg(windows)]if let Some((facet,header))=s.owner_cell_ui.chooser_native.paged().zip(integrated)
        .filter(|(facet,header)|facet.root==key&&facet.current(header)){
        root=root.child(el().key(format!("{key}-paged-dismiss")).absolute(0.,0.).size(w,h).raise()
            // Stock input is a barrier only. Actual native outside Down or
            // keyboard close retires the exact token through the worker.
            .on_press(|_:&mut WindowState|{}).focusable(false).a11y_hidden());
        if facet.root_rect[2]==w&&facet.root_rect[3]==h{root=root.child(facet.render(s,header,style));}
        return root
    }
    #[cfg(windows)]if let Some((facet,header))=s.owner_cell_ui.chooser_native.facet().zip(integrated)
        .filter(|(facet,header)|facet.root==key&&facet.current(header)){
        root=root.child(el().key(format!("{key}-facet-dismiss")).absolute(0.,0.).size(w,h).raise()
            // Stock input is a barrier only. Actual native outside Down or
            // keyboard close retires the exact token through the worker.
            .on_press(|_:&mut WindowState|{}).focusable(false).a11y_hidden());
        if facet.root_rect[2]==w&&facet.root_rect[3]==h{root=root.child(facet.render(s,header,style));}
        return root
    }
    #[cfg(windows)]if let Some((cal,header))=s.owner_cell_ui.chooser_native.calendar().zip(integrated)
        .filter(|(cal,header)|cal.root==key&&cal.current(header)){
        let token=cal.token;
        root=root.child(el().key(format!("{key}-calendar-dismiss")).absolute(0.,0.).size(w,h).raise()
            .on_press(move|s:&mut WindowState|{s.owner_cell_ui.chooser_native.dismiss_calendar_token(token);})
            .focusable(false).a11y_hidden()).child(cal.render(s,header));
        return root
    }
    if let Some(popup_l)=pop.filter(|_|opened){
        // An in-grid modal capture layer consumes outside clicks within the
        // host instead of letting them hit a source cell behind the catalogue.
        let c=who.clone();let k=corner.clone();
        root=root.child(el().key(format!("{key}-chooser-dismiss")).absolute(0.,0.).size(w,h).raise()
            .on_press(move|s:&mut WindowState,tx:&mut Tx|close(s,&c,&k,tx)).focusable(false).a11y_hidden())
            .child(popup(s,p,&who,key,&corner,popup_l,style,integrated));
    }
    root
}
fn stable_suffix(s:&str)->String{s.as_bytes().iter().map(|b|format!("{b:02x}")).collect()}
const OWNER_CHROME_MARK:&str="rune-owner-chooser:";
#[derive(Clone,Debug,PartialEq,Eq)]
enum Target{Action(Action),#[cfg(windows)]ResizeGrip{column:String},Detail(crate::owner_header::detail::DetailIntent),#[cfg(all(windows,target_pointer_width="64"))]DetailTree(crate::owner_header::detail_tree_model::visual::Intent),#[cfg(all(windows,target_pointer_width="64"))]DetailTreeLeaf(crate::owner_header::detail_tree_model::visual::LeafIntent),#[cfg(all(windows,target_pointer_width="64"))]Body(super::body_actions::BodyMarker),#[cfg(windows)]Focus{column:String,field:String},#[cfg(windows)]Operator{column:String,field:String},#[cfg(windows)]Calendar(date_calendar::Target),#[cfg(windows)]Facet(facet_popup::Target),#[cfg(windows)]Paged(paged_popup::Target)}
impl Target{
    fn valid(&self,h:&crate::owner_header::Header)->bool{match self{
        Self::Action(a)=>a.validate(h).is_ok(),Self::Detail(_)=>true,
        #[cfg(all(windows,target_pointer_width="64"))]Self::DetailTree(_)|Self::DetailTreeLeaf(_)=>true,
        #[cfg(windows)]Self::ResizeGrip{column}=>h.column(column).is_some_and(|c|c.visible&&c.resize.is_some_and(crate::owner_header::ColumnResize::can_change)),
        #[cfg(all(windows,target_pointer_width="64"))]Self::Body(_)=>true,
        #[cfg(windows)]Self::Focus{column,..}|Self::Operator{column,..}=>manual_editable(h,column).is_some(),
        #[cfg(windows)]Self::Calendar(date_calendar::Target::Open{column,..})=>date_calendar::projection(h,column).is_some(),
        #[cfg(windows)]Self::Calendar(_)=>true,
        #[cfg(windows)]Self::Facet(facet_popup::Target::Open{column,..})=>facet_popup::projection(h,column).is_some(),
        #[cfg(windows)]Self::Facet(_)=>true,
        #[cfg(windows)]Self::Paged(paged_popup::Target::Open{column,..})=>paged_popup::projection(h,column).is_some(),
        #[cfg(windows)]Self::Paged(_)=>true,
    }}
    #[cfg(windows)]fn current(&self,s:&WindowState,scope:&Scope,pair:PairStamp)->bool{match self{
        #[cfg(target_pointer_width="64")]Self::Body(m)=>s.owner_cell_ui.chooser_native.paged().is_none()&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&!super::detail::root_busy_scope(s,scope)&&super::body_actions::current(s,scope,pair,m),
        #[cfg(target_pointer_width="64")]Self::DetailTree(intent)=>s.owner_cell_ui.chooser_native.paged().is_none()&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&super::detail_tree::current_intent(s,scope,pair,intent),
        #[cfg(target_pointer_width="64")]Self::DetailTreeLeaf(intent)=>s.owner_cell_ui.chooser_native.paged().is_none()&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&super::detail_tree::current_leaf(s,scope,pair,intent),
        Self::Detail(intent)=>s.owner_cell_ui.chooser_native.paged().is_none()&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&super::detail::current_intent(s,scope,pair,intent),
        Self::Calendar(t)=>s.owner_cell_ui.chooser_native.paged().is_none()&&scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.facet().is_none()&&
            match t{date_calendar::Target::Open{..}=>s.owner_cell_ui.chooser_native.calendar().is_none(),
                _=>s.owner_cell_ui.chooser_native.calendar().is_some_and(|p|p.scope==*scope&&p.pair==pair&&p.token_match(t))},
        Self::Facet(t)=>s.owner_cell_ui.chooser_native.paged().is_none()&&scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.calendar().is_none()&&
            match t{
                facet_popup::Target::Open{..}=>s.owner_cell_ui.chooser_native.facet().is_none(),
                _=>s.nav.tables.get(&scope.instance.root).and_then(|x|x.source.owner_header.as_deref())
                    .filter(|h|h.scope==*scope&&h.pair==pair).is_some_and(|h|s.owner_cell_ui.chooser_native.facet()
                        .is_some_and(|p|p.scope==*scope&&p.pair==pair&&p.token_match(t,h))),
            },
        Self::Paged(t)=>scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&
            s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&
            match t{
                paged_popup::Target::Open{..}=>s.owner_cell_ui.chooser_native.paged().is_none(),
                _=>s.nav.tables.get(&scope.instance.root).and_then(|x|x.source.owner_header.as_deref())
                    .filter(|h|h.scope==*scope&&h.pair==pair).is_some_and(|h|s.owner_cell_ui.chooser_native.paged()
                        .is_some_and(|p|p.scope==*scope&&p.pair==pair&&p.token_match(t,&h.header))),
            },
        _=>s.owner_cell_ui.chooser_native.paged().is_none()&&scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none(),
    }}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct ChooserMarker{scope:Scope,pair:PairStamp,target:Target,key:String}
pub(super) fn mark_detail(e:El,h:&HeaderRender,key:String,intent:crate::owner_header::detail::DetailIntent)->El{mark_target(e,h,key,Target::Detail(intent))}
#[cfg(all(windows,target_pointer_width="64"))]pub(super) fn mark_detail_tree(e:El,h:&HeaderRender,key:String,intent:crate::owner_header::detail_tree_model::visual::Intent)->El{mark_target(e,h,key,Target::DetailTree(intent))}
#[cfg(all(windows,target_pointer_width="64"))]pub(super) fn mark_detail_tree_leaf(e:El,h:&HeaderRender,key:String,intent:crate::owner_header::detail_tree_model::visual::LeafIntent)->El{mark_target(e,h,key,Target::DetailTreeLeaf(intent))}
#[cfg(all(windows,target_pointer_width="64"))]pub(super) fn mark_body_cell(e:El,h:&HeaderRender,key:String,body:super::body_actions::BodyMarker)->El{let focus=body.copy_focus();mark_target(e,h,key,Target::Body(body)).focusable(focus)}
fn mark_action(e:El,h:&HeaderRender,key:String,a:Action)->El{
    mark_target(e,h,key,Target::Action(a))
}
fn mark_target(e:El,h:&HeaderRender,key:String,target:Target)->El{
    if !h.scope.instance.path.is_empty()||!target.valid(&h.header){return e.read_only(true).disabled(true).focusable(false)}
    // Stock presses are only a hit barrier. Native V2 classifier below is
    // the sole source proposal route, never synthetic/automation invocation.
    e.test_id(format!("{OWNER_CHROME_MARK}{key}")).data(ChooserMarker{scope:h.scope.clone(),pair:h.pair,target,key})
        .on_press(|_:&mut WindowState|{}).focusable(false)
}
fn action_button(s:&WindowState,h:&HeaderRender,key:String,a:Action,label:&str,w:f32,style:TextStyle)->El{
    let t=s.theme.palette();let e=el().key(key.clone()).size(w,POP_ROW).padding(4.).clip_rounded(0.).role("button")
        .label(label.to_owned()).help(label.to_owned()).fill(Color::srgb(t.panel)).hover_fill(Color::srgb(t.hover))
        .child(text(label).font(style).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden());
    if super::detail::root_busy_scope(s,&h.scope){e.read_only(true).disabled(true)}else{mark_action(e,h,key,a)}
}
#[cfg(windows)]
fn facet_funnel(ink:u32)->El{
    col().size(14.,14.).gap(0.).center()
        .child(el().size(14.,2.).fill(Color::srgb(ink)))
        .child(el().size(10.,3.).fill(Color::srgb(ink)))
        .child(el().size(6.,3.).fill(Color::srgb(ink)))
        .child(el().size(3.,6.).fill(Color::srgb(ink))).inert().a11y_hidden()
}
/// Only the left label is a sortable marker. The right funnel is an exact
/// sibling native target, not a nested press inside the sort hit.
#[cfg(windows)]
pub(super) fn facet_header(s:&WindowState,h:&HeaderRender,root:&str,c:&Column,label:&str,style:TextStyle,host:[f32;2])->Option<El>{
    let paged=paged_popup::projection(&h.header,&c.key).is_some();
    let p=paged_popup::projection(&h.header,&c.key).or_else(||facet_popup::projection(&h.header,&c.key))?;
    if c.width<18.{return None}
    let t=s.theme.palette();let fw=24_f32.min(c.width);let inset=2.;
    let lw=(c.width-fw).max(0.);let target_h=ROW_H-2.*inset;
    let active=!matches!(&p.committed,crate::owner_header::FilterCommitted::Absent);
    let (bg,ink)=if active{(t.selected,t.selected_ink)}else{(t.panel,t.icon)};
    let title=format!("Filter values: {}",c.label);let fk=format!("{root}-facet-funnel-{}",stable_suffix(&c.key));
    // The sibling slots remain exactly column width x ROW_H. Native targets
    // are separately inset within the row's actual physical crop, so a
    // fractional status/header origin cannot clip an otherwise visible icon
    // (120 DPI observed 26->26.4 DIP). Never loosen current hit or Drawn.
    let e=el().key(fk.clone()).absolute(inset,inset).size(fw-2.*inset,target_h).fill(Color::srgb(bg)).clip_rounded(0.).center()
        .role("button").label(title.clone()).help(title).expanded(s.owner_cell_ui.chooser_native.facet().is_some_and(|p|p.current(h)&&p.column==c.key)||s.owner_cell_ui.chooser_native.paged().is_some_and(|p|p.current(h)&&p.column==c.key))
        .child(facet_funnel(ink));
    let glyph=if paged&&paged_popup::can_fit(host,paged_popup::finite_profile(p)){mark_target(e,h,fk.clone(),Target::Paged(paged_popup::Target::Open{column:c.key.clone(),field:fk,root:root.into()})).focusable(true)}
    else if !paged&&facet_popup::can_fit(host){mark_target(e,h,fk.clone(),Target::Facet(facet_popup::Target::Open{
        column:c.key.clone(),field:fk,root:root.into()})).focusable(true)}else{e.read_only(true).disabled(true).focusable(false)};
    let left=el().absolute(inset,inset).size((lw-2.*inset).max(0.),target_h).padding(3.).clip_rounded(0.).help(c.label.clone())
        .child(text(label).font(style).color(Color::srgb(t.muted)).truncate());
    let left=if lw>2.*inset{sort_marker(left,h,root,c)}else{left.read_only(true).disabled(true).focusable(false)};
    Some(row().size(c.width,ROW_H).gap(0.).clip_rounded(0.)
        .child(el().size(lw,ROW_H).child(left)).child(el().size(fw,ROW_H).child(glyph)))
}

/// Real sibling resize grip occupies the trailing slot inside the existing
/// exact column width. Label/sort and optional funnel never overlap it.
#[cfg(windows)]
pub(super) fn resize_header(s:&WindowState,h:&HeaderRender,root:&str,c:&Column,label:&str,style:TextStyle,host:[f32;2])->Option<El>{
    let policy=h.header.column(&c.key)?.resize?;
    if !policy.can_change(){return None}
    let slot=if c.width>=30.{12.}else{10.};let inset=2.;let left_w=c.width-slot;
    let mut left=c.clone();left.width=left_w;
    let t=s.theme.palette();
    let left=facet_header(s,h,root,&left,label,style,host).unwrap_or_else(||{
        let e=el().absolute(inset,inset).size((left_w-2.*inset).max(0.),ROW_H-2.*inset).padding(3.).clip_rounded(0.)
            .help(c.label.clone()).child(text(label).font(style).color(Color::srgb(t.muted)).truncate());
        el().size(left_w,ROW_H).child(sort_marker(e,h,root,c))
    });
    let key=format!("{root}-resize-grip-{}",stable_suffix(&c.key));let title=format!("Resize {}",c.label);
    let active=s.owner_cell_ui.chooser_native.resize_active(h,&c.key);
    let e=el().key(key.clone()).absolute(inset,inset).size(slot-2.*inset,ROW_H-2.*inset).center().clip_rounded(0.)
        // Native captured motion bypasses stock pointer_down (and its help
        // dismissal). A delayed grip tooltip must not cover the live grid
        // while dragging. The label, cursor and live width remain available.
        .role("separator").label(title).cursor(rune::Cursor::ResizeEw)
        .fill(Color::srgb(if active{t.selected}else{t.panel})).hover_fill(Color::srgb(t.hover))
        .child(el().size(1.,ROW_H-8.).fill(Color::srgb(if active{t.focus}else{t.edge})).inert().a11y_hidden());
    Some(row().size(c.width,ROW_H).gap(0.).clip_rounded(0.).child(left)
        .child(el().size(slot,ROW_H).child(mark_target(e,h,key,Target::ResizeGrip{column:c.key.clone()}))))
}
pub(super) fn sort_marker(e:El,h:&HeaderRender,root:&str,column:&Column)->El{
    let mut sort=h.header.sort.clone();
    if let Some(i)=sort.iter().position(|t|t.key==column.key){
        if sort[i].descending{sort.remove(i);}else{sort[i].descending=true;}
    }else if h.header.allow_multi_sort{sort.push(SortTerm{key:column.key.clone(),descending:false})}
    else{sort=vec![SortTerm{key:column.key.clone(),descending:false}]}
    let key=format!("{root}-chooser-sort-{}",stable_suffix(&column.key));
    mark_action(e.key(key.clone()),h,key,Action::SetSort{sort})
}

#[cfg(all(test,windows,target_pointer_width="64"))]
pub(in crate::gui) use native::c2_test_retained_capability;
#[cfg(windows)]
mod native{
    use super::*;
    use super::super::{Route,FilterInputResult,OrdinaryBoundaryFocus,band_paint_positions,strict_band_uncovered,in_subtree,inside,within_drag,drag_limits};
    use crate::owner_header::Drawn;
    use rune::{Pick,Runtime};
    use std::{collections::HashMap,time::{Instant,Duration}};
    #[derive(Clone,Debug,PartialEq)]
    struct Hit{marker:ChooserMarker,path:String,rect:[f32;4],#[cfg(target_pointer_width="64")]body_action:Option<crate::owner_header::body::BodyAction>,#[cfg(target_pointer_width="64")]body_double:Option<crate::owner_header::body::BodyAction>}
    type HitProof=(Hit,Drawn,u64);
    #[derive(Clone,Copy)]
    struct ResizeTail{session:u64,attachment:u64,released:bool}
    impl ResizeTail{
        fn matches(self,n:crate::host::NativeCellScope)->bool{self.session==n.session&&self.attachment==n.attachment}
        fn from_lease(n:crate::owner_cell::NativeLease,released:bool)->Self{Self{session:n.session,attachment:n.attachment,released}}
    }
    // Private data on the sole decorative overlay, never an input marker.
    #[derive(Clone,PartialEq,Eq)]
    struct ResizeGuideMark{root:String,hold:crate::owner_header::ResizeCapture}
    struct ResizeDrag{
        hold:crate::owner_header::ResizeCapture,proof:HitProof,point:[f32;2],root:String,root_rect:[f32;4],
        viewport_rect:[f32;4],scroll_offset:(f64,f64),
        old:f32,policy:crate::owner_header::ColumnResize,width:crate::owner_header::WidthDip,
        sequence:u64,time:u64,tag:u64,arrived:Instant,cancelled:bool,theme:crate::theme::Mode,dark:bool,scale:f32,
    }
    impl ResizeDrag{
        fn width_at(&self,x:f32)->Option<crate::owner_header::WidthDip>{
            if !x.is_finite(){return None}
            let width=f64::from(self.old)+f64::from(x)-f64::from(self.point[0]);
            self.policy.normalize(width).ok()
        }
        fn geometry_current(&self,rt:&Runtime<WindowState>)->bool{
            let viewport=format!("{}-viewport",self.root);
            !self.cancelled&&self.arrived.elapsed()<=Duration::from_secs(30)&&!competing(rt)&&rt.state.theme.mode()==self.theme&&
                std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true))==self.dark&&rt.core().env.scale.to_bits()==self.scale.to_bits()&&
                rt.presented(&self.root).is_some_and(|(r,o)|r==self.root_rect&&o>0.)&&
                rt.presented(&viewport).is_some_and(|(r,o)|r==self.viewport_rect&&o>0.)&&rt.scroll_offset_f64(&viewport)==Some(self.scroll_offset)
        }
        fn current(&self,rt:&Runtime<WindowState>,want_guide_current:bool)->Option<(Drawn,bool)>{
            if !self.geometry_current(rt){return None}
            let (hit,w,g,guide_current)=current_with_resize(rt,&self.proof.0.marker,self.point,Some(self),want_guide_current)?;
            if hit!=self.proof.0||w.lease!=self.proof.1.lease||w.pair!=self.proof.1.pair||g!=self.proof.2{return None}
            Some((w,guide_current))
        }
        fn same_drawn_guide(&self,e:&rune::ElementInfo)->bool{
            let x=self.proof.0.rect[0]+self.proof.0.rect[2]+2.-self.root_rect[0]+self.width.get()-self.old;
            let corner=self.viewport_rect[0]-self.root_rect[0];
            let left=(x-1.).max(corner);let right=(x+1.).min(corner+self.viewport_rect[2]);
            let expected=[self.root_rect[0]+left,self.viewport_rect[1],right-left,self.viewport_rect[3]];
            same_aperture(e.rect,expected)&&same_aperture(e.visible,e.rect)
        }
        fn guide_mark(&self)->ResizeGuideMark{ResizeGuideMark{root:self.root.clone(),hold:self.hold.clone()}}
        fn next(&self,e:&crate::RuneEmbedInputV2,tag:u64)->bool{
            e.native_sequence==self.sequence.saturating_add(1)&&e.native_time_ms>=self.time&&tag>self.tag&&
                u64::from(e.attachment_generation)==self.proof.1.lease.attachment&&e.origin==1&&e.pointer_id==1&&e.flags==1&&e.input.modifiers==0
        }
    }
    /// Compare the same effective hit rectangle as inside(): exact f32
    /// left/top and exact f32 x+w/y+h, finite positive extent. A retained
    /// intersection reconstructs width from its right edge; one ULP in that
    /// decomposition can be the identical geometric region. No tolerance,
    /// rounding to pixels or allowance for even a fractional genuine crop.
    /// The actual retained marker/path/paint/lease/geometry proofs still run.
    fn same_aperture(a:[f32;4],b:[f32;4])->bool{
        fn edges(r:[f32;4])->Option<[f32;4]>{
            let [x,y,w,h]=r;let right=x+w;let bottom=y+h;
            (r.iter().all(|v|v.is_finite())&&right.is_finite()&&bottom.is_finite()&&w>0.&&h>0.&&right>x&&bottom>y)
                .then_some([x,y,right,bottom])
        }
        match(edges(a),edges(b)){(Some(a),Some(b))=>a==b,_=>false}
    }
    #[derive(Clone)]
    struct PassiveFacet{paged:bool,token:u64,scope:Scope,pair:PairStamp,lease:crate::owner_cell::NativeLease,geometry:u64,sequence:u64}
    struct Held{proof:Option<HitProof>,point:[f32;2],limits:[f32;2],tag:u64,time:u64,arrival:Instant,cancelled:bool,
        passive_facet:Option<PassiveFacet>,#[cfg(target_pointer_width="64")]body_second:bool}
    impl Held{
        fn same_hit(&self,actual:Option<&HitProof>,p:[f32;2])->bool{
            match (&self.proof,actual){
                (Some((old,old_drawn,old_geometry)),Some((hit,w,g)))=>
                    old==hit&&old_geometry==g&&old_drawn.lease==w.lease&&old_drawn.pair==w.pair&&inside(hit.rect,p),
                _=>false,
            }
        }
        fn motion(&mut self,p:[f32;2],flags:u32,actual:Option<&HitProof>){
            if flags&1==0||!within_drag(self.point,p,self.limits)||!self.same_hit(actual,p){self.cancelled=true}
        }
        fn earns(&self,p:[f32;2],flags:u32,origin:u32,button:u32,modifiers:u32,tag:u64,time:u64,now:Instant,actual:Option<&HitProof>)->bool{
            !self.cancelled&&self.same_hit(actual,p)&&within_drag(self.point,p,self.limits)&&
                tag>self.tag&&time>=self.time&&origin==1&&button==1&&flags&1!=0&&flags&2==0&&modifiers==0&&
                now.checked_duration_since(self.arrival).is_some_and(|d|d<Duration::from_secs(2))
        }
    }
    // Exact independently completed first body pair. Only a declared double
    // action with no competing primary command can arbitrate a single
    // selection. Capture retirement is a local no-effect continuation.
    #[cfg(target_pointer_width="64")]
    struct BodyFirst{proof:HitProof,point:[f32;2],limits:[f32;2],down:u64,time:u64,sequence:u64,tag:u64,arrival:Instant,due:Instant,capture:bool,woken:bool}
    #[cfg(target_pointer_width="64")]
    impl BodyFirst{
        fn matches(&self,actual:Option<&HitProof>,p:[f32;2])->bool{
            actual.is_some_and(|(h,w,g)|h==&self.proof.0&&w.lease==self.proof.1.lease&&w.pair==self.proof.1.pair&&*g==self.proof.2)&&within_drag(self.point,p,self.limits)
        }
        fn live(&self,now:Instant)->bool{now<=self.due&&now.checked_duration_since(self.arrival).is_some_and(|d|d<Duration::from_secs(2))}
        fn next(&self,sequence:u64,time:u64,tag:u64)->bool{self.sequence.checked_add(1)==Some(sequence)&&time>=self.time&&tag>self.tag}
    }
    #[cfg(target_pointer_width="64")]
    struct BodyNavigateFocus{receipt:crate::owner_header::body::BodyReceipt,lease:crate::owner_cell::NativeLease,scrolled:bool}
    #[cfg(target_pointer_width="64")]
    struct BodyCopyHold{
        proof:Option<(HitProof,crate::owner_header::body::BodyAction)>,
        code:u32,name:String,attachment:u32,sequence:u64,time:u64,tag:u64,arrival:Instant,
    }
    #[cfg(target_pointer_width="64")]
    impl BodyCopyHold{
        fn next(&self,e:&crate::RuneEmbedInputV2,tag:u64)->bool{
            self.attachment==e.attachment_generation&&self.sequence.checked_add(1)==Some(e.native_sequence)&&e.native_time_ms>=self.time&&tag>self.tag&&
                self.arrival.elapsed()<Duration::from_secs(2)
        }
        fn same_key(&self,e:&crate::RuneEmbedInputV2,text:&str)->bool{e.input.code==self.code&&text==self.name}
        fn advance(&mut self,e:&crate::RuneEmbedInputV2,tag:u64){self.sequence=e.native_sequence;self.time=e.native_time_ms;self.tag=tag}
        fn same_focus(&self,focus:Option<&(HitProof,crate::owner_header::body::BodyAction)>)->bool{
            self.proof.as_ref().zip(focus).is_some_and(|((a,x),(b,y))|a.0==b.0&&a.1.lease==b.1.lease&&a.1.pair==b.1.pair&&a.2==b.2&&x==y)
        }
    }
    #[derive(Clone)]
    struct FocusRelease{id:inline_filter::Identity,sequence:u64,time:u64,tag:u64,arrived:Instant}
    impl FocusRelease{
        fn matches(&self,id:&inline_filter::Identity,sequence:u64,time:u64,tag:u64,at:Instant)->bool{
            &self.id==id&&self.sequence.checked_add(1)==Some(sequence)&&time>=self.time&&tag>self.tag&&
                at.checked_duration_since(self.arrived).is_some_and(|d|d<Duration::from_secs(1))
        }
    }
    #[derive(Clone)]
    struct CalendarKeyHold{proof:HitProof,name:String,code:u32,mods:u32,sequence:u64,time:u64,tag:u64,arrived:Instant,space_char_seen:bool}
    #[derive(Clone,Copy)]
    struct CalendarRelease{token:u64,sequence:u64,time:u64,tag:u64,arrived:Instant}
    struct HeaderSourceRelease{permit:crate::owner_header::HeaderReleasePermit,geometry:u64,sequence:u64,time:u64,tag:u64,arrived:Instant}
    // Non-actionable presentation evidence belonging only to the actual
    // successfully delivered paged receipt. Never reinsert it as a Hit or
    // publish a new worker Drawn while the original offer is unspent.
    struct SubmittedBand{key:String,path:String,rect:[f32;4]}
    struct SubmittedPaint{
        scope:Scope,drawn:Drawn,origin:crate::host::ViewStamp,token:u64,
        root:String,root_rect:[f32;4],field:String,anchor_rect:[f32;4],
        viewport_rect:[f32;4],scroll_offset:(f64,f64),popup:SubmittedBand,bands:Vec<SubmittedBand>,
        theme:crate::theme::Mode,dark:bool,scale:f32,
    }
    struct SubmittedPaged{permit:crate::owner_header::PagedSubmitPermit,paint:SubmittedPaint,failed:bool}
    impl SubmittedBand{
        fn current(&self,rt:&Runtime<WindowState>,elements:&[rune::ElementInfo],positions:&HashMap<usize,usize>,disabled:bool)->bool{
            let mut matches=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(self.key.as_str()));
            let Some(e)=matches.next()else{return false};
            matches.next().is_none()&&e.path==self.path&&e.rect==self.rect&&same_aperture(e.visible,e.rect)&&
                !e.flying&&e.opacity>0.&&e.layer_opacity>0.&&(!disabled||(e.disabled&&!e.focusable))&&
                rt.presented(&self.key).is_some_and(|(r,o)|r==self.rect&&o>0.)&&strict_band_uncovered(rt,e,e.rect,elements,positions)
        }
    }
    impl SubmittedPaint{
        fn prepare(rt:&Runtime<WindowState>,h:&HeaderRender,w:Drawn,t:&paged_popup::Target)->Option<Self>{
            let l=&rt.state.owner_cell_ui.chooser_native;let p=l.paged()?;
            if p.submitted()||p.closing()||l.paged_submission.is_some()||l.scope.as_ref()!=Some(&h.scope)||l.drawn!=Some(w)||
                !p.current(h)||p.lease!=w.lease||l.hits.is_empty()||l.hits.len()>64||competing(rt){return None}
            let mut named=false;let mut bands=Vec::with_capacity(l.hits.len());
            for hit in l.hits.values(){
                let Target::Paged(local)=&hit.marker.target else{return None};
                if hit.marker.scope!=h.scope||hit.marker.pair!=h.pair||!p.token_match(local,&h.header){return None}
                named|=local==t;
                bands.push(SubmittedBand{key:hit.marker.key.clone(),path:hit.path.clone(),rect:hit.rect});
            }
            if !named{return None}
            let elements=rt.elements();let positions=band_paint_positions(rt);let key=p.key();
            let mut popup=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));
            let e=popup.next()?;if popup.next().is_some(){return None}
            let popup=SubmittedBand{key,path:e.path.clone(),rect:e.rect};
            if !popup.current(rt,&elements,&positions,false)||!bands.iter().all(|b|b.current(rt,&elements,&positions,false)){return None}
            let viewport=format!("{}-viewport",p.root);let (viewport_rect,opacity)=rt.presented(&viewport)?;
            if opacity<=0.{return None}
            let paint=Self{scope:h.scope.clone(),drawn:w,origin:rt.state.snapshot.stamp,token:p.token,
                root:p.root.clone(),root_rect:p.root_rect,field:p.field.clone(),anchor_rect:p.anchor_rect,
                viewport_rect,scroll_offset:rt.scroll_offset_f64(&viewport)?,popup,bands,
                theme:rt.state.theme.mode(),dark:std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true)),scale:rt.core().env.scale};
            paint.geometry_current(rt).then_some(paint)
        }
        fn geometry_current(&self,rt:&Runtime<WindowState>)->bool{
            let l=&rt.state.owner_cell_ui.chooser_native;let Some(p)=l.paged()else{return false};
            let viewport=format!("{}-viewport",self.root);
            if p.token!=self.token||p.scope!=self.scope||p.pair!=self.drawn.pair||p.lease!=self.drawn.lease||
                p.root!=self.root||p.field!=self.field||p.root_rect!=self.root_rect||p.anchor_rect!=self.anchor_rect||
                rt.state.snapshot.stamp!=self.origin||competing(rt)||l.held.is_some()||l.suppressed||
                rt.state.theme.mode()!=self.theme||std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true))!=self.dark||
                rt.core().env.scale.to_bits()!=self.scale.to_bits()||
                !rt.presented(&self.root).is_some_and(|(r,o)|r==self.root_rect&&o>0.)||
                !rt.presented(&self.field).is_some_and(|(r,o)|r==self.anchor_rect&&o>0.)||
                !rt.presented(&viewport).is_some_and(|(r,o)|r==self.viewport_rect&&o>0.)||
                rt.scroll_offset_f64(&viewport)!=Some(self.scroll_offset)||render(&rt.state,&self.scope,self.drawn.pair).is_none(){return false}
            rt.state.nav.tables.get(&self.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
                .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))==Some(self.drawn.lease)
        }
        fn visual_current(&self,rt:&Runtime<WindowState>,disabled:bool)->bool{
            if !self.geometry_current(rt){return false}
            let elements=rt.elements();let positions=band_paint_positions(rt);
            self.popup.current(rt,&elements,&positions,false)&&self.bands.iter().all(|b|b.current(rt,&elements,&positions,disabled))
        }
    }
    impl SubmittedPaged{
        fn current(&self,rt:&Runtime<WindowState>,disabled:bool)->bool{
            !self.failed&&rt.state.owner_cell_ui.chooser_native.paged().is_some_and(|p|p.submitted())&&
                self.permit.scope()==&self.paint.scope&&self.permit.drawn()==self.paint.drawn&&self.paint.visual_current(rt,disabled)&&
                rt.state.client.owner_paged_submit_current(self.permit.clone(),self.paint.origin).unwrap_or(false)
        }
    }
    // One local placeholder keeps the exact pre-existing focused path alive
    // while the typed source transaction owns it. It cannot edit, submit or
    // assume a new pair. A worker ACK and a new actual Drawn are independent.
    struct ScalarFocusSeed{
        id:inline_filter::Identity,path:String,root:String,root_path:String,root_rect:[f32;4],viewport_path:String,viewport_rect:[f32;4],scroll:(f64,f64),
        focus_gen:u64,spent_tag:u64,old_clear:bool,theme:crate::theme::Mode,dark:bool,scale:f32,
    }
    struct ScalarFocusContinuation{
        seed:ScalarFocusSeed,receipt:crate::owner_header::Receipt,pair:PairStamp,lease:crate::owner_cell::NativeLease,
        until:Instant,expiry_scheduled:bool,
    }
    fn scalar_complete_rect(rt:&Runtime<WindowState>,elements:&[rune::ElementInfo],key:&str)->Option<([f32;4],String)>{
        let (rect,opacity)=rt.presented(key)?;if opacity<=0.{return None}
        let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));let e=found.next()?;
        if found.next().is_some()||e.rect!=rect||!same_aperture(e.visible,rect)||e.layer_opacity<=0.{return None}
        Some((rect,e.path.clone()))
    }
    fn scalar_other_chrome(rt:&Runtime<WindowState>)->bool{
        let l=&rt.state.owner_cell_ui.chooser_native;
        competing(rt)||rt.state.owner_cell_ui.chrome_open.is_some()||l.held.is_some()||l.suppressed||l.resize.is_some()||l.resize_tail.is_some()||
            l.date_popup.is_some()||l.facet_popup.is_some()||l.paged_popup.is_some()||l.retired_tail.blocked()
    }
    #[cfg(all(test,target_pointer_width="64"))]
    // Diagnostic only. Never creates an aperture. Re-read the immutable retained
    // scene after a failed strict check (or from the CPU test before dispatch).
    // No labels, keys, coordinates, pointers or business values leave this call.
    fn scalar_band_report(rt:&Runtime<WindowState>,field:&rune::ElementInfo,
        elements:&[rune::ElementInfo],positions:&HashMap<usize,usize>)->(u64,u64,u64){
        use super::super::overlapping;
        let Some(i)=rt.core().node_index(&field.path)else{return (1,0,0)};
        let Some(&rank)=positions.get(&i)else{return (2,0,0)};
        let band=field.rect;
        let edges=[band[0],band[1],band[0]+band[2],band[1]+band[3]];
        let surfaces=rt.core().drawn_above_node(i,edges);
        let unique=|key:&str|{
            let mut matches=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
            let e=matches.next()?;
            matches.next().is_none().then_some(e)
        };
        let name=field.key.as_deref().unwrap_or_default();
        let operator=unique(&format!("{name}-operator"));
        let clear=name.rsplit_once("-b1-filter-").and_then(|(root,column)|
            unique(&format!("{root}-b1-clear-{column}")));
        let help=rt.core().pointer.help_occluders();
        // Only intersection extents, never absolute positions. Diagnostic
        // rounding is a tag. It must not be fed back into strict geometry.
        let extent=|r:[f32;4]|{
            let w=(edges[2].min(r[0]+r[2])-edges[0].max(r[0])).max(0.);
            let h=(edges[3].min(r[1]+r[3])-edges[1].max(r[1])).max(0.);
            u64::from(w.to_bits())|(u64::from(h.to_bits())<<32)
        };
        let mut overlap=surfaces.first().map_or(0,|s|extent(s.rect));
        let mut flags=0u64;
        if rt.core().help_tooltip().is_some(){flags|=1<<14}
        if surfaces.first().is_some_and(|s|s.alpha<1.){flags|=1<<15}
        if help.iter().any(Option::is_some){flags|=1}
        if rt.core().pointer.help_leaving(){flags|=4096}
        if rt.core().help_tooltip().is_some()&&!rt.core().pointer.help_leaving()&&
            help.iter().flatten().count()==1&&operator.is_some_and(|o|
                rt.core().node_index(&o.path).is_some_and(|idx|rt.core().help_over_ref().1==Some(idx)&&
                    rt.core().tree.node(i).parent().is_some_and(|p|rt.core().tree.node(idx).parent()==Some(p)))){
            flags|=2;
        }
        if help.iter().flatten().any(|o|overlapping(band,o.rect)){flags|=4}
        if surfaces.first().is_some_and(|a|help.iter().flatten().any(|b|a==b)){flags|=8}
        if let Some(c)=clear{
            flags|=8192;
            if overlapping(band,c.visible){
                flags|=16;
                let scale=rt.core().env.scale;
                if c.visible[0]>band[0]&&(c.visible[0]*scale).round()==(edges[2]*scale).round(){flags|=64}
            }
            if surfaces.first().is_some_and(|s|same_aperture(s.rect,c.visible)){flags|=1024}
        }
        if surfaces.len()>1{flags|=2048}
        let mut found=false;
        for e in elements{
            if in_subtree(&field.path,&e.path)||in_subtree(&e.path,&field.path)||!overlapping(band,e.visible){continue}
            let other=rt.core().node_index(&e.path).and_then(|j|positions.get(&j));
            if other.is_some_and(|r|*r<=rank){continue}
            if !found{
                if surfaces.is_empty(){overlap=extent(e.visible);}
                let role:u64=match e.role{"button"=>1,"text"=>2,"textbox"=>3,"group"=>4,"img"=>5,
                    "link"=>6,"separator"=>7,_=>8};
                flags|=role<<16;
                if e.exiting{flags|=1<<20}
                if other.is_none(){flags|=1<<21}
                if e.inert{flags|=1<<22}
                if e.raised{flags|=1<<23}
                if e.flying{flags|=1<<24}
                if e.virtual_extent{flags|=1<<25}
                if !same_aperture(e.visible,e.rect){flags|=1<<26}
                if clear.is_some_and(|c|c.path==e.path){flags|=1<<27}
                if clear.is_some_and(|c|in_subtree(&c.path,&e.path)){flags|=1<<28}
                if operator.is_some_and(|o|in_subtree(&o.path,&e.path)){flags|=1<<29}
                if surfaces.first().is_some_and(|s|same_aperture(e.visible,s.rect)){flags|=1<<30}
                if rt.core().node_index(&e.path).is_some_and(|j|rt.core().tree.node(i).parent()
                    .is_some_and(|p|rt.core().tree.node(j).parent()==Some(p))){flags|=1<<31}
            }
            found=true;
            if other.is_none(){flags|=128}
            if e.exiting{flags|=256}
            if clear.is_some_and(|c|in_subtree(&c.path,&e.path)){flags|=32}else{flags|=512}
        }
        (if !surfaces.is_empty(){3}else if found{4}else{0},flags,overlap)
    }
    impl ScalarFocusContinuation{
        fn expired(&self)->bool{Instant::now()>=self.until}
        fn retained_native(&self,rt:&Runtime<WindowState>)->bool{
            rt.presented_focus_key()==Some(self.seed.id.key.as_str())&&rt.core().focus_gen()==self.seed.focus_gen&&
                rt.state.owner_cell_ui.native_scope().is_some_and(|n|n.interactive&&n.session==self.lease.session&&n.attachment==self.lease.attachment&&
                    n.geometry_epoch==self.lease.geometry_epoch&&n.focus_epoch==self.lease.focus_epoch&&n.thread==self.lease.thread)
        }
        fn geometry_current(&self,rt:&Runtime<WindowState>)->bool{
            let viewport=format!("{}-viewport",self.seed.root);let elements=rt.elements();
            rt.state.theme.mode()==self.seed.theme&&std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true))==self.seed.dark&&
                rt.core().env.scale.to_bits()==self.seed.scale.to_bits()&&
                scalar_complete_rect(rt,&elements,&self.seed.root).is_some_and(|(r,path)|r==self.seed.root_rect&&path==self.seed.root_path)&&
                scalar_complete_rect(rt,&elements,&viewport).is_some_and(|(r,path)|r==self.seed.viewport_rect&&path==self.seed.viewport_path)&&
                rt.scroll_offset_f64(&viewport)==Some(self.seed.scroll)
        }
        fn field_visual(&self,rt:&Runtime<WindowState>,pair:PairStamp)->Option<[f32;4]>{
            let h=render(&rt.state,&self.seed.id.scope,pair)?;let p=manual_editable(&h.header,&self.seed.id.column)?;
            let key=self.seed.id.key.as_str();let elements=rt.elements();
            let mut matches=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));let e=matches.next()?;
            if matches.next().is_some()||e.path!=self.seed.path||!same_aperture(e.visible,e.rect)||e.layer_opacity<=0.||
                !rt.presented(key).is_some_and(|(r,o)|r==e.rect&&o>0.){return None}
            let mut expected=self.seed.id.rect;let clear=p.can_clear()&&p.paged_values.is_none();
            // Only the real 18 DIP scalar clear affordance may alter field
            // width; the stable left/top/height and root/viewport stay exact.
            if self.seed.old_clear!=clear{expected[2]+=if clear{-18.}else{18.};}
            if !same_aperture(e.rect,expected){return None}
            let point=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];let m=picked(rt,point)?;
            if m.scope!=self.seed.id.scope||m.pair!=pair||m.key!=key||m.target!=(Target::Focus{column:self.seed.id.column.clone(),field:key.into()}){return None}
            let hit=Hit{marker:m,path:e.path.clone(),rect:e.rect,#[cfg(target_pointer_width="64")]body_action:None,#[cfg(target_pointer_width="64")]body_double:None};
            let positions=band_paint_positions(rt);
            if !visual(rt,&hit,point,None)||!strict_band_uncovered(rt,e,e.rect,&elements,&positions){return None}
            Some(e.rect)
        }
    }
    #[derive(Default)]
    pub(in crate::gui) struct Local{
        hits:HashMap<String,Hit>,drawn:Option<Drawn>,scope:Option<Scope>,geometry:u64,held:Option<Held>,suppressed:bool,
        resize:Option<ResizeDrag>,resize_tail:Option<ResizeTail>,
        draft:Option<inline_filter::Draft>,retired_tail:inline_filter::RetiredTail,focus_release:Option<FocusRelease>,
        scalar_focus:Option<ScalarFocusContinuation>,scalar_focus_cancelled:Option<crate::owner_header::Receipt>,
        date_popup:Option<date_calendar::Popup>,date_popup_serial:u64,date_release:Option<CalendarRelease>,
        calendar_key:Option<CalendarKeyHold>,header_source_release:Option<HeaderSourceRelease>,
        facet_popup:Option<facet_popup::Popup>,facet_popup_serial:u64,facet_release:Option<CalendarRelease>,facet_key:Option<CalendarKeyHold>,
        paged_popup:Option<paged_popup::Popup>,paged_release:Option<CalendarRelease>,paged_key:Option<CalendarKeyHold>,paged_submission:Option<SubmittedPaged>,
        #[cfg(target_pointer_width="64")]body_first:Option<BodyFirst>,
        #[cfg(target_pointer_width="64")]body_keys:Vec<BodyCopyHold>,
        #[cfg(target_pointer_width="64")]body_nav_focus:Option<BodyNavigateFocus>,

    }
    impl Local{
        pub fn retire(&mut self){
            self.retire_geometry();self.cancel_draft();self.dismiss_calendar();self.calendar_key=None;self.request_facet_close();self.request_paged_close();
        }
        pub(in crate::gui) fn retire_geometry(&mut self){
            self.cancel_scalar_focus();
            #[cfg(target_pointer_width="64")]{self.body_first=None;for k in &mut self.body_keys{k.proof=None;}}
            self.hits.clear();self.drawn=None;self.scope=None;self.cancel_held();self.focus_release=None;self.date_release=None;self.calendar_key=None;self.facet_release=None;self.facet_key=None;self.paged_release=None;self.paged_key=None;self.header_source_release=None;self.paged_submission=None;
        }
        pub(in crate::gui) fn retire_geometry_after_source_release(&mut self,permit:&crate::owner_header::HeaderReleasePermit){
            let retained=self.paged_submission.take().filter(|p|!p.failed&&p.permit.matches_release(permit));
            self.retire_geometry();self.paged_submission=retained;
        }
        pub(super) fn draft(&self)->Option<&inline_filter::Draft>{self.draft.as_ref()}
        pub(super) fn calendar(&self)->Option<&date_calendar::Popup>{self.date_popup.as_ref()}
        pub(super) fn facet(&self)->Option<&facet_popup::Popup>{self.facet_popup.as_ref()}
        pub(super) fn paged(&self)->Option<&paged_popup::Popup>{self.paged_popup.as_ref()}
        fn request_paged_close(&mut self)->bool{
            self.paged_release=None;self.paged_key=None;self.paged_popup.as_mut().is_some_and(|p|p.request_close())
        }
        fn request_facet_close(&mut self)->bool{
            self.facet_release=None;self.facet_key=None;self.facet_popup.as_mut().is_some_and(|p|p.request_close())
        }
        pub(super) fn dismiss_calendar_token(&mut self,token:u64){
            if self.date_popup.as_ref().is_some_and(|p|p.token==token){self.dismiss_calendar();}
        }
        fn dismiss_calendar(&mut self)->bool{
            self.date_release=None;self.calendar_key=None;self.date_popup.take().is_some()
        }
        pub(in crate::gui) fn cancel_scalar_focus(&mut self)->bool{
            if let Some(c)=self.scalar_focus.take(){self.scalar_focus_cancelled=Some(c.receipt);true}else{false}
        }
        pub(super) fn scalar_focus_reserved(&self,h:&HeaderRender,column:&str,key:&str)->bool{
            self.scalar_focus.as_ref().is_some_and(|c|!c.expired()&&c.seed.id.scope==h.scope&&c.pair==h.pair&&c.seed.id.column==column&&c.seed.id.key==key)
        }
        fn cancel_draft(&mut self)->bool{
            self.focus_release=None;
            if let Some(d)=self.draft.take(){d.retire(&mut self.retired_tail);true}else{false}
        }
        fn reject_start(&mut self)->bool{
            // Only the existing exact local B1 draft is retired. A START
            // that was not acknowledged creates no new owned IME tail.
            self.cancel_draft()
        }
        pub(in crate::gui) fn reset_filter_tail(&mut self)->bool{
            let old=self.retired_tail.blocked()||self.focus_release.is_some()||self.calendar_key.is_some()||self.facet_key.is_some()||self.paged_key.is_some();
            let draft=self.cancel_draft();let calendar=self.dismiss_calendar();
            let facet=self.request_facet_close();let paged=self.request_paged_close();self.retired_tail=Default::default();self.calendar_key=None;draft||calendar||facet||paged||old
        }
        #[cfg(test)]pub(in crate::gui) fn has_filter_draft(&self)->bool{self.draft.is_some()}
        pub fn tracking(&self)->bool{self.resize.is_some()||self.resize_tail.is_some()||self.held.is_some()||self.suppressed||!self.hits.is_empty()||self.date_popup.is_some()||self.facet_popup.is_some()||self.paged_popup.is_some()}
        #[cfg(target_pointer_width="64")]pub(in crate::gui) fn body_discrete(&mut self,kind:u32){if !matches!(kind,1..=3|5){self.body_first=None;}if !matches!(kind,7..=9){for k in &mut self.body_keys{k.proof=None;}}if matches!(kind,2..=5|12..=15){self.body_nav_focus=None;}}
        pub fn cancel_held(&mut self){if let Some(h)=self.held.as_mut(){h.cancelled=true;h.passive_facet=None}self.cancel_resize();}
        pub(in crate::gui) fn cancel_resize(&mut self){if let Some(h)=self.resize.as_mut(){h.cancelled=true;}}
        pub(super) fn resize_active(&self,h:&HeaderRender,column:&str)->bool{self.resize.as_ref().is_some_and(|r|!r.cancelled&&r.proof.0.marker.scope==h.scope&&r.proof.1.pair==h.pair&&matches!(&r.proof.0.marker.target,Target::ResizeGrip{column:c} if c==column))}
        fn resize_for(&self,h:&HeaderRender,root:&str)->Option<&ResizeDrag>{
            self.resize.as_ref().filter(|r|!r.cancelled&&r.proof.0.marker.scope==h.scope&&r.proof.1.pair==h.pair&&r.root==root)
        }
        pub(super) fn resize_guide(&self,h:&HeaderRender,root:&str)->Option<(f32,f32)>{
            let r=self.resize_for(h,root)?;
            let x=r.proof.0.rect[0]+r.proof.0.rect[2]+2.-r.root_rect[0]+r.width.get()-r.old;
            Some((x,r.width.get()))
        }
        pub(super) fn resize_overlay(&self,h:&HeaderRender,root:&str,l:Layout,color:Color)->Option<El>{
            let (x,_)=self.resize_guide(h,root)?;
            let left=(x-1.).max(l.corner);let right=(x+1.).min(l.corner+l.viewport[0]);
            if !x.is_finite()||right<=left||l.viewport[1]<=0.{return None}
            Some(el().key(format!("{root}-resize-guide")).absolute(left,l.status).size(right-left,l.viewport[1])
                .raise().fill(color).occludes(false).inert().a11y_hidden().data(self.resize_for(h,root)?.guide_mark()))
        }
        fn passive_current(&self,p:&PassiveFacet)->bool{
            self.geometry==p.geometry&&self.scope.as_ref()==Some(&p.scope)&&self.drawn.is_some_and(|w|w.lease==p.lease&&w.pair==p.pair)&&
                (if p.paged{self.paged_popup.as_ref().is_some_and(|f|f.token==p.token&&f.scope==p.scope&&f.pair==p.pair&&f.lease==p.lease&&!f.closing()&&!f.submitted())}else{self.facet_popup.as_ref().is_some_and(|f|f.token==p.token&&f.scope==p.scope&&f.pair==p.pair&&f.lease==p.lease&&!f.closing()&&!f.submitted())})
        }
        fn cancel_native(&mut self){self.header_source_release=None;if self.held.take().is_some(){self.suppressed=true}}
        pub(in crate::gui) fn clear_header_source_release(&mut self){self.header_source_release=None;}
        fn retain_header_source_release(&mut self,permit:crate::owner_header::HeaderReleasePermit,scope:&Scope,w:Drawn,tag:u64,sequence:u64,time:u64){
            self.header_source_release=None;
            if tag!=0&&sequence!=0&&permit.scope()==scope&&permit.drawn()==w&&self.scope.as_ref()==Some(scope)&&self.drawn==Some(w)&&
                self.held.is_none()&&!self.suppressed{
                self.header_source_release=Some(HeaderSourceRelease{permit,geometry:self.geometry,sequence,time,tag,arrived:Instant::now()});
            }
        }
        fn reserve_down(&mut self,proof:Option<HitProof>,valid:bool,point:[f32;2],limits:[f32;2],tag:u64,time:u64,arrival:Instant){
            if self.held.is_some(){self.cancel_held();return}
            self.suppressed=false;
            let cancelled=!valid||proof.is_none();
            self.held=Some(Held{proof,point,limits,tag,time,arrival,cancelled,passive_facet:None,#[cfg(target_pointer_width="64")]body_second:false});
        }
    }
    pub(in crate::gui) fn untrusted(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV1)->bool{
        rt.state.owner_cell_ui.chooser_native.clear_header_source_release();
        if rt.state.owner_cell_ui.chooser_native.resize.is_some()||rt.state.owner_cell_ui.chooser_native.resize_tail.is_some(){
            rt.state.owner_cell_ui.chooser_native.cancel_resize();cancel_stale_resize(rt,false);return true
        }
        #[cfg(target_pointer_width="64")]{
            let lane=copy_focus_lane(rt);
            let l=&mut rt.state.owner_cell_ui.chooser_native;l.body_first=None;
            for k in &mut l.body_keys{k.proof=None;}l.body_nav_focus=None;
            // No stock clipboard/key route from an opted-in D1 focus or
            // already owned native copy tail via the unsupported V1 route.
            if matches!(e.kind,7..=11)&&(lane||!l.body_keys.is_empty()){return true}
        }
        // V1 cannot spend a native B1 draft or edit its model via a stock
        // fallback. Any such edge retires the draft and suppresses its input.
        if (rt.state.owner_cell_ui.chooser_native.paged().is_some()||rt.state.owner_cell_ui.chooser_native.paged_key.is_some())&&matches!(e.kind,1..=14){
            if rt.state.owner_cell_ui.chooser_native.request_paged_close(){rt.invalidate()}
            return true
        }
        if (rt.state.owner_cell_ui.chooser_native.facet().is_some()||rt.state.owner_cell_ui.chooser_native.facet_key.is_some())&&matches!(e.kind,1..=14){
            if rt.state.owner_cell_ui.chooser_native.request_facet_close(){rt.invalidate()}
            return true
        }
        if (rt.state.owner_cell_ui.chooser_native.calendar().is_some()||rt.state.owner_cell_ui.chooser_native.calendar_key.is_some())&&matches!(e.kind,1..=14){
            let l=&mut rt.state.owner_cell_ui.chooser_native;let held=l.calendar_key.take().is_some();if l.dismiss_calendar()||held{rt.invalidate();}
            return true
        }
        if matches!(e.kind,7..=11)&&rt.state.owner_cell_ui.chooser_native.draft.is_some(){
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return true
        }
        if matches!(e.kind,2|5|6|12..=14)&&rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
        if !matches!(e.kind,1..=3|5|6){return false}
        let hit=picked(rt,[e.x,e.y]).is_some();
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        let captured=l.held.is_some()||l.suppressed;
        if hit||captured{l.cancel_held();return true}false
    }
    fn picked(rt:&Runtime<WindowState>,p:[f32;2])->Option<ChooserMarker>{
        rt.element_at_with(p[0],p[1],Pick::new().interactive(true))?.data::<ChooserMarker>().cloned()
    }
    // Only the actually drawn, root-owned inert guide of this same capture
    // is transparent to chooser visual proofs. All other covers (including
    // tooltips, exiting layers and other inert elements) remain strict.
    fn guide_path(rt:&Runtime<WindowState>,elements:&[rune::ElementInfo],drag:Option<&ResizeDrag>)->Option<String>{
        let drag=drag.filter(|r|!r.cancelled)?;
        let key=format!("{}-resize-guide",drag.root);
        let mut guides=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));
        let e=guides.next()?;
        let mut roots=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(drag.root.as_str()));
        let root_element=roots.next()?;
        if roots.next().is_some()||root_element.rect!=drag.root_rect{return None}
        let root=rt.core().node_index(&root_element.path)?;
        let idx=rt.core().node_index(&e.path)?;
        if guides.next().is_some()||!e.inert||e.focusable||e.flying||!e.raised||e.opacity<=0.||e.layer_opacity<=0.||
            rt.core().tree.node(idx).parent()!=Some(root)||
            !e.visible.iter().all(|v|v.is_finite())||e.visible[2]<=0.||e.visible[3]<=0.{return None}
        let p=[e.visible[0]+e.visible[2]*0.5,e.visible[1]+e.visible[3]*0.5];
        let mark=drag.guide_mark();
        rt.elements_at_with(p[0],p[1],Pick::new().transparent(true)).iter()
            .any(|top|top.path()==e.path&&top.data::<ResizeGuideMark>()==Some(&mark)).then(||e.path.clone())
    }
    fn visual(rt:&Runtime<WindowState>,h:&Hit,p:[f32;2],guide:Option<&str>)->bool{
        let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
        if !stack.iter().find(|top|guide!=Some(top.path())).is_some_and(|top|in_subtree(&h.path,top.path())&&top.data::<ChooserMarker>()==Some(&h.marker)){return false}
        rt.element_at_with(p[0],p[1],Pick::new().interactive(true)).is_some_and(|e|e.path()==h.path&&e.key()==Some(h.marker.key.as_str())&&e.data::<ChooserMarker>()==Some(&h.marker))
    }
    fn facet_aperture(rt:&Runtime<WindowState>,key:&str,point:[f32;2],require_uncovered:bool)->bool{
        let Some((rect,opacity))=rt.presented(key)else{return false};
        if opacity<=0.||!inside(rect,point){return false}
        let elements=rt.elements();let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let Some(e)=found.next()else{return false};
        if found.next().is_some()||e.rect!=rect||!same_aperture(e.visible,rect)||e.layer_opacity<=0.{return false}
        if require_uncovered{
            let positions=band_paint_positions(rt);
            if !strict_band_uncovered(rt,e,rect,&elements,&positions){return false}
            // Actual wheel must target this list subtree, not a different
            // overlapping presentation. No wheel moves the body at all.
            let stack=rt.elements_at_with(point[0],point[1],Pick::new().transparent(true));
            if !stack.first().is_some_and(|top|in_subtree(&e.path,top.path())){return false}
        }
        true
    }
    fn current(rt:&Runtime<WindowState>,m:&ChooserMarker,p:[f32;2])->Option<(Hit,Drawn,u64)>{
        current_with_resize(rt,m,p,None,false).map(|(hit,w,g,_)|(hit,w,g))
    }
    fn current_with_resize(rt:&Runtime<WindowState>,m:&ChooserMarker,p:[f32;2],drag:Option<&ResizeDrag>,want_guide_current:bool)->Option<(Hit,Drawn,u64,bool)>{
        let l=&rt.state.owner_cell_ui.chooser_native;let h=l.hits.get(&m.key)?;
        let w=l.drawn?;if &h.marker!=m||w.pair!=m.pair||!m.target.current(&rt.state,&m.scope,m.pair)||!inside(h.rect,p)||
            !rt.presented(&m.key).is_some_and(|(r,o)|r==h.rect&&o>0.){return None}
        let mut elements=rt.elements();let guide=guide_path(rt,&elements,drag);
        if !visual(rt,h,p,guide.as_deref()){return None}
        let positions=band_paint_positions(rt);
        let guide_current=want_guide_current&&drag.zip(guide.as_deref()).is_some_and(|(r,path)|elements.iter().find(|e|e.path==path).is_some_and(|e|
            r.same_drawn_guide(e)&&e.key.as_deref().and_then(|key|rt.presented(key)).is_some_and(|(rect,opacity)|same_aperture(rect,e.rect)&&opacity>0.)&&
                strict_band_uncovered(rt,e,e.rect,&elements,&positions)));
        if let Some(path)=guide{elements.retain(|e|e.path!=path);}
        let e=elements.iter().find(|e|e.path==h.path&&e.key.as_deref()==Some(m.key.as_str())&&same_aperture(e.visible,e.rect))?;
        if !strict_band_uncovered(rt,e,h.rect,&elements,&positions){return None}
        #[cfg(target_pointer_width="64")]if let Target::Body(m)=&h.marker.target{
            let mut hit=h.clone();
            hit.body_action=super::super::body_actions::resolve(rt,&h.marker.scope,h.marker.pair,m,&h.path,h.rect,p,crate::owner_header::body::BodyGesture::Primary);
            hit.body_double=super::super::body_actions::resolve(rt,&h.marker.scope,h.marker.pair,m,&h.path,h.rect,p,crate::owner_header::body::BodyGesture::Double);
            // Down/Up compares full Hit including this exact resolved action;
            // entering/stale/denied icon can never retarget to body selection.
            return Some((hit,w,l.geometry,guide_current))
        }
        Some((h.clone(),w,l.geometry,guide_current))
    }
    #[cfg(target_pointer_width="64")]
    fn c2_whole<'a>(rt:&Runtime<WindowState>,elements:&'a [rune::ElementInfo],positions:&HashMap<usize,usize>,key:&str)->Option<&'a rune::ElementInfo>{
        let (rect,opacity)=rt.presented(key)?;
        let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let e=found.next()?;
        if found.next().is_some()||opacity<=0.||e.layer_opacity<=0.||e.rect!=rect||!same_aperture(e.visible,rect)||!strict_band_uncovered(rt,e,rect,elements,positions){return None}
        Some(e)
    }
    /// C2 only: the physical scissor of the independently proved viewport
    /// must be exactly the canonical snapped four viewport edges. Rune's
    /// pixel_snap::round uses (v + 0.5).floor(); the actual child clip is read
    /// from that viewport's retained paint state, never inferred from header
    /// visibility. No tolerance permits a one-pixel cut or expansion.
    #[cfg(target_pointer_width="64")]
    fn c2_physical_aperture(rect:[f32;4],scale:f32,clip_px:[f32;4])->Option<[f32;4]>{
        if !scale.is_finite()||scale<=0.||!rect.iter().all(|v|v.is_finite())||rect[2]<=0.||rect[3]<=0.||
            !clip_px.iter().all(|v|v.is_finite()&&v.abs()<9e5)||clip_px[0]>=clip_px[2]||clip_px[1]>=clip_px[3]{return None}
        let edges=[rect[0],rect[1],rect[0]+rect[2],rect[1]+rect[3]];
        if !edges.iter().all(|v|v.is_finite())||edges[0]>=edges[2]||edges[1]>=edges[3]{return None}
        let expected=edges.map(|v|(v*scale+0.5).floor());
        // Rune's spatial_clip_px_from uses abs >= 9e5 for OPEN edges;
        // never admit an open sentinel even if an absurd nominal box matches.
        if !expected.iter().all(|v|v.is_finite()&&v.abs()<9e5)||expected!=clip_px{return None}
        let points=clip_px.map(|v|v/scale);
        (points.iter().all(|v|v.is_finite())&&points[0]<points[2]&&points[1]<points[3]).then_some(points)
    }
    #[cfg(target_pointer_width="64")]
    fn c2_clip_intersection(rect:[f32;4],clip:[f32;4])->[f32;4]{
        let x=rect[0].max(clip[0]);let y=rect[1].max(clip[1]);
        let right=(rect[0]+rect[2]).min(clip[2]);let bottom=(rect[1]+rect[3]).min(clip[3]);
        [x,y,right-x,bottom-y]
    }
    /// Exact authored immediate content child of the independently whole
    /// viewport. Its own *presented* clip includes Rune's retained spatial
    /// scroll chain; legacy screen_clip_of_parent can be NO_CLIP even when
    /// the actual child is clipped. This witness is independent of the header.
    #[cfg(target_pointer_width="64")]
    fn c2_viewport_content<'a>(rt:&Runtime<WindowState>,elements:&'a [rune::ElementInfo],viewport:&rune::ElementInfo)->Option<&'a rune::ElementInfo>{
        let root=viewport.key.as_deref()?.strip_suffix("-viewport")?;
        let key=format!("{root}-content");
        let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));
        let c=found.next()?;
        if found.next().is_some()||c.path.rsplit_once('/').map(|(p,_)|p)!=Some(viewport.path.as_str())||
            c.flying||c.scale!=1.||c.clips||c.layer_opacity<=0.||c.opacity<=0.||
            !c.rect.iter().all(|v|v.is_finite())||c.rect[2]<=0.||c.rect[3]<=0.||
            !rt.presented(&key).is_some_and(|(r,o)|r==c.rect&&o>0.){return None}
        Some(c)
    }
    // C2 readiness only: a header logically shortened solely by the
    // independently proved canonical viewport top can have its complete
    // *physical* height. A raw fractional crop must still fail: neither
    // rounded logical intersection nor an inferred paint rectangle suffices.
    #[cfg(target_pointer_width="64")]
    fn c2_canonical_header_top(rect:[f32;4],viewport:[f32;4],scale:f32,clip:[f32;4],hp:[f32;4],band:[f32;4],snap:Option<([f32;2],[f32;2])>)->bool{
        let Some(aperture)=c2_physical_aperture(viewport,scale,clip)else{return false};
        if hp!=clip||rect[1]!=viewport[1]||rect[3]!=ROW_H+FILTER_H||band[1]<=rect[1]||
            band[1]!=aperture[1]||band[1]+band[3]!=rect[1]+rect[3]||
            !same_aperture(band,c2_clip_intersection(rect,aperture)){return false}
        let exact=[rect[1]*scale,(rect[1]+rect[3])*scale];
        let rounded=exact.map(|v|(v+0.5).floor());
        if !exact.iter().chain(rounded.iter()).all(|v|v.is_finite()&&v.abs()<9e5)||rounded[0]>=rounded[1]||
            rounded[0]!=clip[1]||rounded[1]>clip[3]||
            [(band[1]*scale+0.5).floor(),((band[1]+band[3])*scale+0.5).floor()]!=rounded{return false}
        // Required actual own stationary snap record, not rounded nominal
        // edges alone. No raw hp crop, including <0.5 device pixel.
        snap==Some((exact,rounded))
    }
    #[cfg(target_pointer_width="64")]
    fn c2_stationary_header_snap_y(rt:&Runtime<WindowState>,vp:usize,ci:usize,hi:usize)->Option<([f32;2],[f32;2])>{
        let c=rt.core();let p=&c.paint;
        // The newly admitted case is restricted to an unshifted vertical
        // stationary materialized snap record. Unknown retained transforms
        // or absent own snap frame stay denied; old path untouched.
        if p.has_active_retained_layers(){return None}
        for i in [vp,ci,hi]{
            let n=c.tree.node(i);let h=p.inh_scratch.get(i)?;let cold=p.inh_cold_of(h);
            if n.vis_flags.no_pixel_snap()||h.snap_off()||h.snap_shifted()||h.held_moving()||h.skip_paint()||
                h.rigid[1]!=0.||cold.rigid_gliding[1]||cold.rigid_corr[1]!=0.||
                cold.snap_offset[1]!=0.||cold.snap_phase!=0.||cold.snap_phase_err!=0.||cold.snap_phase_exact!=0.||
                cold.snap_shift_int!=0||cold.scroll_dy_err!=0.||cold.scroll_rigid_err!=0.||cold.snap_layer!=0{return None}
            let sid=p.spatial.cur_sid_of(i);
            if sid!=0&&(p.spatial.exact_offset_pt(sid)[1]!=0.||p.spatial.nodes.get(usize::from(sid)).is_none_or(|n|n.offset[1]!=0.)){return None}
        }
        let snap=p.inh_cold_of(p.inh_scratch.get(hi)?).snap_parent?;
        if snap.left_moving()||snap.now!=snap.rest{return None}
        Some(([snap.now.exact[1],snap.now.exact[3]],[snap.now.at[1],snap.now.at[3]]))
    }
    #[cfg(target_pointer_width="64")]
    fn c2_header_band(rt:&Runtime<WindowState>,elements:&[rune::ElementInfo],positions:&HashMap<usize,usize>,key:&str,viewport:&rune::ElementInfo)->bool{
        let Some((rect,opacity))=rt.presented(key)else{return false};
        let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let Some(e)=found.next()else{return false};
        if found.next().is_some()||opacity<=0.||e.layer_opacity<=0.||e.rect!=rect||
            e.flying||viewport.flying||e.scale!=1.||viewport.scale!=1.||!viewport.clips||viewport.scroll_axes!=[true,true]||
            e.path==viewport.path||!in_subtree(&viewport.path,&e.path){return false}
        let Some(content)=c2_viewport_content(rt,elements,viewport)else{return false};
        if e.path.rsplit_once('/').map(|(p,_)|p)!=Some(content.path.as_str()){return false}
        let Some(vp)=rt.core().node_index(&viewport.path)else{return false};
        let Some(ci)=rt.core().node_index(&content.path)else{return false};
        let Some(hi)=rt.core().node_index(&e.path)else{return false};
        if rt.core().tree.node(ci).parent()!=Some(vp)||rt.core().tree.node(hi).parent()!=Some(ci){return false}
        // The retained paint modifier is authoritative for rotation/perspective
        // and inherited scale. A unit logical scale alone does not prove that.
        let paint=&rt.core().paint;
        if [vp,ci,hi].into_iter().any(|i|paint.inh_scratch.get(i).is_none_or(|h|{
            let m=paint.inh_mod_of(h);m.turn!=0||m.scale!=1.
        })){return false}
        let scale=rt.core().env.scale;
        let independent_clip=rt.core().presented_node_clip_px(ci,content.rect[1]);
        let Some(aperture)=c2_physical_aperture(viewport.rect,scale,independent_clip)else{return false};
        let band=c2_clip_intersection(rect,aperture);
        // Compare the header's real presented clip against the independent
        // viewport aperture in the header's full-height band as well.
        let hp_px=rt.core().presented_node_clip_px(hi,rect[1]);let hp=hp_px.map(|v|v/scale);
        if !hp.iter().all(|v|v.is_finite())||hp[0]>=hp[2]||hp[1]>=hp[3]{return false}
        let actual=c2_clip_intersection(rect,hp);
        // Preserve the original full logical-height path. The only new
        // alternative is full canonical physical height at the exact
        // stationary, snapped root top, with actual clip and paint evidence.
        let logical_full=band[1]==rect[1]&&band[1]+band[3]==rect[1]+rect[3];
        let full_height=logical_full||{
            let snap=c2_stationary_header_snap_y(rt,vp,ci,hi);
            let ok=c2_canonical_header_top(rect,viewport.rect,scale,independent_clip,hp_px,band,snap);
            #[cfg(test)]if !ok{
                println!("C2_ROOT_TOP rect={rect:?} viewport={:?} band={band:?} actual={actual:?} clip={independent_clip:?} hp={hp_px:?} stationary={snap:?}",viewport.rect);
                for i in [vp,ci,hi]{if let Some(h)=paint.inh_scratch.get(i){let cold=paint.inh_cold_of(h);
                    println!("C2_ROOT_TOP node={i} snap_off={} shifted={} held={} rigid_y={} corr_y={} glide_y={} phase={}/{}/{} shift={} scroll_err={}/{} layer={} own_snap={:?} sid={} retained={}",
                        h.snap_off(),h.snap_shifted(),h.held_moving(),h.rigid[1],cold.rigid_corr[1],cold.rigid_gliding[1],cold.snap_phase,cold.snap_phase_err,cold.snap_phase_exact,
                        cold.snap_shift_int,cold.scroll_dy_err,cold.scroll_rigid_err,cold.snap_layer,cold.snap_parent,paint.spatial.cur_sid_of(i),paint.has_active_retained_layers());
                }}
            }
            ok
        };
        // Full-height header+filter stack, complete actual horizontal viewport
        // intersection; no hidden/foreign/clipped header readiness.
        band[2]>=160.&&rect[3]>=ROW_H+FILTER_H&&full_height&&
            same_aperture(actual,band)&&same_aperture(e.visible,band)&&strict_band_uncovered(rt,e,e.visible,elements,positions)
    }
    #[cfg(target_pointer_width="64")]
    pub(in crate::gui) fn c2_capability_after_drawn(rt:&Runtime<WindowState>,frame:u64)->bool{
        use crate::host::owner_header_detail_tree_host::RendererReady;
        let Some(native)=rt.state.owner_cell_ui.native_scope()else{return false};
        // No C2 observation work or new FIFO call for ordinary raw/nonpaired
        // tables. Existing root/source retirement invalidates any old proof.
        if !rt.state.nav.tables.values().any(|v|v.source.owner_header.as_ref().is_some_and(|h|h.scope.instance.path.is_empty())){return false}
        let lane=&rt.state.owner_cell_ui.chooser_native;
        // C08 scalar continuation/queued exact cancellation and C07 submitted
        // release remain ordinary ownership through this *early* after-Drawn
        // observer. Never mint readiness just before the ordinary continuation
        // restores a draft, or while a submitted popup is only visually gone.
        if competing(rt)||lane.held.is_some()||lane.suppressed||lane.resize.is_some()||lane.resize_tail.is_some()||lane.draft.is_some()||
            lane.scalar_focus.is_some()||lane.scalar_focus_cancelled.is_some()||lane.retired_tail.blocked()||lane.paged_submission.is_some()||
            lane.calendar().is_some()||lane.facet().is_some()||lane.paged().is_some()||rt.state.owner_cell_ui.chrome_open.is_some(){
            return rt.state.client.c2_renderer_observe(rt.state.snapshot.stamp,native,frame,None).unwrap_or(false)
        }
        let elements=rt.elements();let positions=band_paint_positions(rt);
        let mut result=None;let mut duplicate=false;
        for node in &elements{
            if node.exiting||!node.test_id.as_deref().is_some_and(|x|x.starts_with(C2_READY_MARK)){continue}
            let Some(key)=node.key.as_deref()else{continue};
            let Some(corner)=c2_whole(rt,&elements,&positions,key)else{continue};
            let point=[corner.rect[0]+corner.rect[2]*0.5,corner.rect[1]+corner.rect[3]*0.5];
            let top=rt.elements_at_with(point[0],point[1],Pick::new().transparent(true));
            let Some(m)=top.first().filter(|p|in_subtree(&corner.path,p.path())).and_then(|p|p.data::<C2CapabilityMarker>())else{continue};
            if m.key!=key||!m.scope.instance.path.is_empty()||m.root!=super::super::root_key(rt.state.snapshot.stamp,&m.scope.instance.root)||
                !c2_current_header(&rt.state,&m.scope.instance.root).is_some_and(|h|std::sync::Arc::ptr_eq(h,&m.header)&&h.scope==m.scope&&h.pair==m.pair){continue}
            let Some(viewport)=c2_whole(rt,&elements,&positions,&format!("{}-viewport",m.root))else{continue};
            if viewport.rect[2]<160.||viewport.rect[3]<160.||
                c2_whole(rt,&elements,&positions,&format!("{}-filter-status",m.root)).is_none()||
                !c2_header_band(rt,&elements,&positions,&format!("{}-chrome-stack",m.root),viewport){continue}
            let Some(spec)=rt.state.nav.tables.get(&m.scope.instance.root).map(|v|&v.source)else{continue};
            let Some(raw)=spec.owner_cell.as_ref()else{continue};
            let Some(lease)=rt.state.owner_cell_ui.lease(raw.stamp,true).filter(|l|l.interactive)else{continue};
            if result.is_some(){duplicate=true;break}
            result=Some(RendererReady{scope:m.scope.clone(),drawn:Drawn{lease,frame,pair:m.pair},header:m.header.clone()});
        }
        if duplicate{result=None}
        // No source write, no actor enable and no ordinary actionable Drawn.
        // Actual negative frame also replaces the previous ready observation.
        rt.state.client.c2_renderer_observe(rt.state.snapshot.stamp,native,frame,result).unwrap_or(false)
    }
    /// Invoked only after actual embedded Drawn, never tree construction.
    pub(in crate::gui) fn after_drawn(rt:&mut Runtime<WindowState>,frame:u64){
        #[cfg(target_pointer_width="64")]let _=c2_capability_after_drawn(rt,frame);
        let elements=rt.elements();
        let calendar_stale=rt.state.owner_cell_ui.chooser_native.calendar().is_some_and(|p|
            render(&rt.state,&p.scope,p.pair).is_none_or(|h|!p.current(h))||
            !rt.presented(&p.root).is_some_and(|(rect,o)|rect==p.root_rect&&o>0.)||
            !elements.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(p.field.as_str())&&same_aperture(e.visible,e.rect)&&e.rect==p.anchor_rect)||
            rt.state.nav.tables.get(&p.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
              .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))!=Some(p.lease));
        if calendar_stale{rt.state.owner_cell_ui.chooser_native.dismiss_calendar();rt.invalidate();}
        let paged_stale=rt.state.owner_cell_ui.chooser_native.paged().is_some_and(|p|!p.closing()&&!p.submitted()&&(
            render(&rt.state,&p.scope,p.pair).is_none_or(|h|!p.current(h))||
            !rt.presented(&p.root).is_some_and(|(rect,o)|rect==p.root_rect&&o>0.)||
            !elements.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(p.field.as_str())&&same_aperture(e.visible,e.rect)&&e.rect==p.anchor_rect)||
            rt.state.nav.tables.get(&p.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
              .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))!=Some(p.lease)));
        if paged_stale&&rt.state.owner_cell_ui.chooser_native.request_paged_close(){rt.invalidate();}
        let facet_stale=rt.state.owner_cell_ui.chooser_native.facet().is_some_and(|p|!p.closing()&&!p.submitted()&&(
            render(&rt.state,&p.scope,p.pair).is_none_or(|h|!p.current(h))||
            !rt.presented(&p.root).is_some_and(|(rect,o)|rect==p.root_rect&&o>0.)||
            !elements.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(p.field.as_str())&&same_aperture(e.visible,e.rect)&&e.rect==p.anchor_rect)||
            rt.state.nav.tables.get(&p.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
              .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))!=Some(p.lease)));
        if facet_stale&&rt.state.owner_cell_ui.chooser_native.request_facet_close(){rt.invalidate();}
        let mut elements=rt.elements();
        let guide=guide_path(rt,&elements,rt.state.owner_cell_ui.chooser_native.resize.as_ref());
        if let Some(path)=guide.as_deref(){elements.retain(|e|e.path!=path);}
        let positions=band_paint_positions(rt);
        let mut hits=HashMap::new();let mut current_scope=None;let mut proof=None;let mut invalid=false;
        for e in &elements{
            if e.exiting||e.disabled||e.inert||e.layer_opacity<=0.||!same_aperture(e.visible,e.rect)||e.rect[2]<=0.||e.rect[3]<=0.||
                !e.test_id.as_deref().is_some_and(|k|k.starts_with(OWNER_CHROME_MARK)){continue}
            let Some(key)=e.key.as_deref()else{continue};
            let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
            let Some(m)=picked(rt,p).filter(|m|m.key==key)else{continue};
            if !rt.presented(key).is_some_and(|(r,o)|r==e.rect&&o>0.){continue}
            let h=Hit{marker:m.clone(),path:e.path.clone(),rect:e.rect,#[cfg(target_pointer_width="64")]body_action:None,#[cfg(target_pointer_width="64")]body_double:None};
            if !visual(rt,&h,p,guide.as_deref())||!strict_band_uncovered(rt,e,e.rect,&elements,&positions){continue}
            let Some(spec)=rt.state.nav.tables.get(&m.scope.instance.root).map(|x|&x.source)else{continue};
            let Some(render)=spec.owner_header.as_ref().filter(|r|r.scope==m.scope&&r.pair==m.pair)else{continue};
            if !m.target.valid(&render.header)||!m.target.current(&rt.state,&m.scope,m.pair){continue}
            let Some(v)=spec.owner_cell.as_ref()else{continue};
            let Some(lease)=rt.state.owner_cell_ui.lease(v.stamp,true).filter(|l|l.interactive)else{continue};
            let w=Drawn{lease,frame,pair:m.pair};
            if current_scope.as_ref().is_some_and(|s|s!=&m.scope)||proof.is_some_and(|p|p!=w)||hits.insert(key.to_owned(),h).is_some(){invalid=true;break}
            current_scope=Some(m.scope.clone());proof=Some(w);
        }
        if invalid{hits.clear();proof=None;current_scope=None;}
        let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
        let l=&rt.state.owner_cell_ui.chooser_native;
        let changed=l.hits!=hits||l.scope!=current_scope;
        let had_submission=l.paged_submission.is_some();
        let preserve_submission=hits.is_empty()&&current_scope.is_none()&&l.paged_submission.as_ref().is_some_and(|p|p.current(rt,true));
        let failed_submission=l.paged_submission.as_ref().filter(|_|!preserve_submission).map(|p|p.permit.clone());
        let submitted_cancelled=failed_submission.as_ref().is_some_and(|p|client.owner_paged_submit_cancel(p.clone()).is_ok());
        // Other complete drawn hit bands may appear/disappear (e.g. a
        // passive cover over the next column). They still retire ordinary
        // proofs and advance the local roster epoch, but cannot revoke an
        // exclusive resize whose original full, uncovered grip is unchanged.
        // A moved/clipped/covered grip, changed viewport/scroll, lease/pair,
        // competing capture or failed worker Drawn remains a negative.
        let preserve_resize=changed&&l.held.is_none()&&l.resize.as_ref().is_some_and(|r|
            r.geometry_current(rt)&&l.geometry==r.proof.2&&l.scope.as_ref()==Some(&r.proof.0.marker.scope)&&
            current_scope==l.scope&&l.drawn.is_some_and(|w|w.lease==r.proof.1.lease&&w.pair==r.proof.1.pair)&&
            proof.is_some_and(|w|w.lease==r.proof.1.lease&&w.pair==r.proof.1.pair)&&hits.get(&r.proof.0.marker.key)==Some(&r.proof.0));
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        if had_submission&&!preserve_submission{
            l.clear_header_source_release();
            if submitted_cancelled{l.paged_submission=None;}else if let Some(p)=l.paged_submission.as_mut(){p.failed=true;}
        }
        if changed{
            if !preserve_resize&&!preserve_submission{
                // The submitted lane already used exact receipt-specific
                // cancellation, never otherwise invalidate a newer receipt.
                if !had_submission{if let Some(old)=l.scope.clone(){let _=client.owner_header_invalidate(old);}}
                l.cancel_held();
            }
            if !preserve_submission{l.clear_header_source_release();}
            #[cfg(target_pointer_width="64")]{l.body_first=None;for k in &mut l.body_keys{k.proof=None;}}
            let Some(g)=l.geometry.checked_add(1)else{
                if preserve_resize{if let Some(old)=l.scope.clone(){let _=client.owner_header_invalidate(old);}}
                if preserve_submission{if let Some(p)=l.paged_submission.as_ref(){let _=client.owner_paged_submit_cancel(p.permit.clone());}}
                l.retire();return
            };l.geometry=g;
            if preserve_resize{l.resize.as_mut().expect("same exclusive resize").proof.2=g;}
        }
        l.hits=hits;l.scope=current_scope.clone();l.drawn=None;
        if let (Some(scope),Some(w))=(current_scope,proof){
            if client.owner_header_drawn(scope,origin,w).is_ok(){l.drawn=Some(w);}
        }
        if rt.state.owner_cell_ui.chooser_native.resize.as_ref().is_some_and(|r|r.current(rt,false).is_none()){
            // No stale worker fence remains after a denied fresh proof.
            if preserve_resize{if let Some(scope)=rt.state.owner_cell_ui.chooser_native.scope.clone(){let _=client.owner_header_invalidate(scope);}}
            rt.state.owner_cell_ui.chooser_native.cancel_resize();
        }
        cancel_stale_resize(rt,false);
        #[cfg(target_pointer_width="64")]submit_body_first_due(rt);
        #[cfg(target_pointer_width="64")]settle_body_navigation_focus(rt);
        if !continue_scalar_focus_after_drawn(rt){submit_after_drawn(rt);}
    }
    /// Actual native pointer route only. An earlier stock, ordinary or
    /// ordinal capture keeps its own tail; chooser admission cannot steal it.
    fn competing(rt:&Runtime<WindowState>)->bool{
        let l=&rt.state.owner_cell_ui;
        rt.pointer_captured()||l.held.is_some()||l.suppressed_tail||l.ordinal_held.is_some()||l.ordinal_suppressed_tail
    }
    #[derive(Clone,Copy,PartialEq,Eq,Debug)]
    enum DownRoute{CancelOwned,Pass,Reserve}
    fn down_route(held:bool,competing:bool,marker:bool)->DownRoute{
        if held{DownRoute::CancelOwned}else if competing||!marker{DownRoute::Pass}else{DownRoute::Reserve}
    }
    fn unowned_up(competing:bool,marker:bool)->bool{!competing&&marker}
    pub(in crate::gui) fn cancel_stale_resize(rt:&mut Runtime<WindowState>,capture_released:bool){
        let dead=rt.state.owner_cell_ui.chooser_native.resize.as_ref().is_some_and(|r|r.cancelled);
        if dead{
            let l=&mut rt.state.owner_cell_ui.chooser_native;let r=l.resize.take().unwrap();l.resize_tail=Some(ResizeTail::from_lease(r.proof.1.lease,capture_released));
            let _=rt.state.client.owner_header_cancel_resize(r.proof.0.marker.scope,r.hold);rt.invalidate();
        }else if capture_released{
            let actual=rt.state.owner_cell_ui.native_scope();
            if let Some(t)=rt.state.owner_cell_ui.chooser_native.resize_tail.as_mut().filter(|t|actual.is_some_and(|a|t.matches(a))){t.released=true;}
        }
    }
    fn resize_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,tag:u64)->Option<Route>{
        let kind=e.input.kind;let p=[e.input.x,e.input.y];
        cancel_stale_resize(rt,kind==5);
        if let Some(mut drag)=rt.state.owner_cell_ui.chooser_native.resize.take(){
            // The extra visual equivalence proof is only needed for a
            // potential same-width Move. Changed width/Up retain old proof cost.
            let want_guide_current=kind==1&&drag.width_at(p[0]).is_some_and(|w|w.get().to_bits()==drag.width.get().to_bits());
            let current=drag.current(rt,want_guide_current);
            let valid=drag.next(e,tag)&&p.iter().all(|x|x.is_finite());
            if kind==1&&valid&&e.button==0&&current.is_some(){
                if let Some(width)=drag.width_at(p[0]){
                    let repaint=width.get().to_bits()!=drag.width.get().to_bits()||!current.as_ref().is_some_and(|(_,guide)|*guide)||rt.core().help_tooltip().is_some();
                    drag.width=width;drag.sequence=e.native_sequence;drag.time=e.native_time_ms;drag.tag=tag;
                    rt.state.owner_cell_ui.chooser_native.resize=Some(drag);
                    if repaint{rt.invalidate();}return Some(Route::Handled)
                }
            }
            let scope=drag.proof.0.marker.scope.clone();let client=rt.state.client.clone();
            if kind==3&&valid&&e.button==1{
                if let (Some((w,_)),Some(width))=(current,drag.width_at(p[0])){
                    if width.get().to_bits()!=drag.old.to_bits(){
                        if let Ok(permit)=client.owner_header_finish_resize(scope.clone(),rt.state.snapshot.stamp,w,drag.hold.clone(),width,Instant::now()){
                            rt.state.owner_cell_ui.chooser_native.retain_header_source_release(permit,&scope,w,tag,e.native_sequence,e.native_time_ms);
                        }else{let _=client.owner_header_cancel_resize(scope,drag.hold);}
                        rt.invalidate();return Some(Route::Handled)
                    }
                }
            }
            let _=client.owner_header_cancel_resize(scope,drag.hold);let l=&mut rt.state.owner_cell_ui.chooser_native;
            l.resize_tail=(kind!=3).then(||ResizeTail::from_lease(drag.proof.1.lease,kind==5));rt.invalidate();return Some(Route::Handled)
        }
        let native=rt.state.owner_cell_ui.native_scope();let l=&mut rt.state.owner_cell_ui.chooser_native;
        if let Some(t)=l.resize_tail{
            // A packet is validated against the live attachment before this
            // route. A different actual session/attachment cannot inherit
            // an old negative tail. Same attachment focus/geometry loss can.
            if native.is_some_and(|n|!t.matches(n)){l.resize_tail=None;}
            else if kind==3{l.resize_tail=None;return Some(Route::Handled)}
            else if kind==2&&t.released&&e.flags==0{l.resize_tail=None;}
            else if matches!(kind,1|2|5){return Some(Route::Handled)}
        }
        if kind!=2||competing(rt)||rt.state.owner_cell_ui.chooser_native.held.is_some(){return None}
        // A new grip cannot acquire a local input lane behind an existing
        // modal. Preserve its established exact inside/outside close path.
        let l=&rt.state.owner_cell_ui.chooser_native;
        if l.calendar().is_some()||l.facet().is_some()||l.paged().is_some(){return None}
        let marker=picked(rt,p)?;let Target::ResizeGrip{column}= &marker.target else{return None};
        // Every hit on a visible grip owns a negative tail even if its proof
        // went stale; never retarget it to sort, funnel or stock resizing.
        let proof=current(rt,&marker,p);
        let start=if tag!=0&&e.origin==1&&e.button==1&&e.pointer_id==1&&e.flags==0&&e.input.modifiers==0&&e.native_sequence!=0{
            proof.and_then(|proof|{
                let h=render(&rt.state,&marker.scope,proof.1.pair)?;let c=h.header.column(column)?;
                let root=super::super::root_key(rt.state.snapshot.stamp,&marker.scope.instance.root);let (root_rect,opacity)=rt.presented(&root)?;
                let viewport=format!("{root}-viewport");let (viewport_rect,viewport_opacity)=rt.presented(&viewport)?;
                let scroll_offset=rt.scroll_offset_f64(&viewport)?;
                if opacity<=0.||viewport_opacity<=0.||!scroll_offset.0.is_finite()||!scroll_offset.1.is_finite(){return None}
                let old=c.width_dip;let policy=c.resize?;let width=crate::owner_header::WidthDip::new(f64::from(old)).ok()?;
                let hold=rt.state.client.owner_header_begin_resize(marker.scope.clone(),rt.state.snapshot.stamp,proof.1,column.clone()).ok()?;
                Some(ResizeDrag{hold,proof,point:p,root,root_rect,viewport_rect,scroll_offset,old,policy,width,sequence:e.native_sequence,time:e.native_time_ms,tag,arrived:Instant::now(),cancelled:false,theme:rt.state.theme.mode(),dark:std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true)),scale:rt.core().env.scale})
            })
        }else{None};
        let live=rt.state.owner_cell_ui.native_scope();let l=&mut rt.state.owner_cell_ui.chooser_native;l.cancel_draft();
        l.resize_tail=if start.is_none(){live.map(|n|ResizeTail{session:n.session,attachment:n.attachment,released:false})}else{None};l.resize=start;rt.invalidate();Some(Route::Handled)
    }
    pub(in crate::gui) fn input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,scale:f32,tag:u64)->Option<Route>{
        if let Some(route)=resize_input(rt,e,tag){return Some(route)}
        let p=[e.input.x,e.input.y];let kind=e.input.kind;
        // Explicit native cancel releases the chooser reservation but keeps an
        // owned suppression tail. Let the existing cancel route also run.
        if kind==5{
            #[cfg(target_pointer_width="64")]{
                // No source offer from first click; only its one exact
                // redundant capture-cancel is accepted locally.
                let first=rt.state.owner_cell_ui.chooser_native.body_first.take();
                if let Some(mut f)=first{
                    let proof=current(rt,&f.proof.0.marker,f.point);
                    if !competing(rt)&&!f.capture&&f.live(Instant::now())&&f.next(e.native_sequence,e.native_time_ms,tag)&&
                        e.origin==2&&e.pointer_id==1&&e.flags==0&&e.button==0&&e.input.modifiers==0&&e.input.code==0&&
                        [e.input.x,e.input.y,e.input.dx,e.input.dy]==[0.;4]&&e.input.text_len==0&&
                        f.matches(proof.as_ref(),f.point){
                        f.capture=true;f.sequence=e.native_sequence;f.time=e.native_time_ms;f.tag=tag;
                        rt.state.owner_cell_ui.chooser_native.body_first=Some(f);return Some(Route::Handled)
                    }
                }
            }
            let competing=competing(rt);
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            let release=l.focus_release.take();
            let day_release=l.date_release.take();
            let facet_release=l.facet_release.take();
            let paged_release=l.paged_release.take();
            let preserve_paged=!competing&&l.held.is_none()&&!l.suppressed&&l.draft.is_none()&&
                paged_release.is_some_and(|r|l.paged_popup.as_ref().is_some_and(|p|p.token==r.token&&!p.submitted())&&
                    r.sequence.checked_add(1)==Some(e.native_sequence)&&e.native_time_ms>=r.time&&tag>r.tag&&
                    Instant::now().checked_duration_since(r.arrived).is_some_and(|d|d<Duration::from_secs(1)));
            if preserve_paged{
                rt.state.owner_cell_ui.retire_after_filter_focus_release();rt.invalidate();return Some(Route::FilterFocusFrame)
            }
            let preserve_facet=!competing&&l.held.is_none()&&!l.suppressed&&l.draft.is_none()&&
                facet_release.is_some_and(|r|l.facet_popup.as_ref().is_some_and(|p|p.token==r.token&&!p.submitted())&&
                    r.sequence.checked_add(1)==Some(e.native_sequence)&&e.native_time_ms>=r.time&&tag>r.tag&&
                    Instant::now().checked_duration_since(r.arrived).is_some_and(|d|d<Duration::from_secs(1)));
            if preserve_facet{
                rt.state.owner_cell_ui.retire_after_filter_focus_release();rt.invalidate();return Some(Route::FilterFocusFrame)
            }
            let preserve_calendar=!competing&&l.held.is_none()&&!l.suppressed&&l.draft.is_none()&&
                day_release.is_some_and(|r|l.date_popup.as_ref().is_some_and(|p|p.token==r.token)&&
                    r.sequence.checked_add(1)==Some(e.native_sequence)&&e.native_time_ms>=r.time&&tag>r.tag&&
                    Instant::now().checked_duration_since(r.arrived).is_some_and(|d|d<Duration::from_secs(1)));
            if preserve_calendar{
                rt.state.owner_cell_ui.retire_after_filter_focus_release();rt.invalidate();return Some(Route::FilterFocusFrame)
            }
            let preserve=!competing&&l.held.is_none()&&!l.suppressed&&release.as_ref().is_some_and(|r|
                l.draft.as_ref().is_some_and(|d|d.release_safe()&&r.matches(&d.id,e.native_sequence,e.native_time_ms,tag,Instant::now())));
            if preserve{
                // Native actor boundary already ran. The ordinary local
                // frames, held regions and native Drawn all retire here;
                // only the freshly earned, no-source local focus survives.
                rt.state.owner_cell_ui.retire_after_filter_focus_release();rt.invalidate();
                return Some(Route::FilterFocusFrame)
            }
            l.cancel_native();if l.reset_filter_tail(){rt.invalidate();}return None
        }
        rt.state.owner_cell_ui.chooser_native.focus_release=None;
        rt.state.owner_cell_ui.chooser_native.date_release=None;
        rt.state.owner_cell_ui.chooser_native.facet_release=None;
        rt.state.owner_cell_ui.chooser_native.paged_release=None;
        if matches!(kind,4|6)&&rt.state.owner_cell_ui.chooser_native.paged().is_some(){
            let list=rt.state.owner_cell_ui.chooser_native.paged().map(|p|p.list_key());
            let inside_list=list.as_deref().is_some_and(|k|facet_aperture(rt,k,p,true));
            let l=&mut rt.state.owner_cell_ui.chooser_native;l.cancel_held();l.paged_key=None;
            if kind==6&&inside_list&&e.input.dy.is_finite()&&e.input.dy!=0.&&
                l.paged_popup.as_mut().is_some_and(|p|p.move_window(if e.input.dy>0.{-3}else{3})){
                let key=l.paged_popup.as_ref().unwrap().focus_key();
                rt.update(|_,tx|tx.focus(key,true));rt.invalidate();return Some(Route::FilterFocusFrame)
            }
            // Consume wheel on the aperture or outside it, even at the
            // endpoint. It can never scroll the underlying grid.
            return Some(Route::Handled)
        }
        if matches!(kind,4|6)&&rt.state.owner_cell_ui.chooser_native.facet().is_some(){
            let list=rt.state.owner_cell_ui.chooser_native.facet().map(|p|p.list_key());
            let inside_list=list.as_deref().is_some_and(|k|facet_aperture(rt,k,p,true));
            let l=&mut rt.state.owner_cell_ui.chooser_native;l.cancel_held();l.facet_key=None;
            if kind==6&&inside_list&&e.input.dy.is_finite()&&e.input.dy!=0.&&
                l.facet_popup.as_mut().is_some_and(|p|p.move_window(if e.input.dy>0.{-3}else{3})){
                let key=l.facet_popup.as_ref().unwrap().focus_key();
                rt.update(|_,tx|tx.focus(key,true));rt.invalidate();return Some(Route::FilterFocusFrame)
            }
            // Consume wheel on the aperture or outside it, even at the
            // endpoint. It can never scroll the underlying grid.
            return Some(Route::Handled)
        }
        if matches!(kind,4|6)&&rt.state.owner_cell_ui.chooser_native.calendar().is_some(){
            let l=&mut rt.state.owner_cell_ui.chooser_native;l.cancel_held();l.calendar_key=None;return Some(Route::Handled)
        }
        #[cfg(target_pointer_width="64")]if kind==15{rt.state.owner_cell_ui.chooser_native.body_first=None;}
        if matches!(kind,4..=14){
            let l=&mut rt.state.owner_cell_ui.chooser_native;#[cfg(target_pointer_width="64")]{l.body_first=None;}l.cancel_held();
            if (kind==12||kind==13&&e.input.code==0)&&l.reset_filter_tail(){rt.invalidate();}
            else if matches!(kind,6|14){
                let draft=l.cancel_draft();let calendar=l.dismiss_calendar();if draft||calendar{rt.invalidate();}
            }
            return None
        }
        let other=competing(rt);
        let marker=picked(rt,p);let actual=marker.as_ref().and_then(|m|current(rt,m,p));
        let passive_tracking=rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|h.passive_facet.is_some());
        let inside_facet=(kind==2||passive_tracking)&&(rt.state.owner_cell_ui.chooser_native.facet().is_some_and(|popup|facet_aperture(rt,&popup.key(),p,false))||rt.state.owner_cell_ui.chooser_native.paged().is_some_and(|popup|facet_aperture(rt,&popup.key(),p,false)));
        let actual_facet=actual.as_ref().is_some_and(|(hit,_,_)|matches!(&hit.marker.target,Target::Facet(facet_popup::Target::Local{..})|Target::Paged(paged_popup::Target::Local{..})));
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        if kind==1{
            #[cfg(target_pointer_width="64")]if let Some(mut f)=l.body_first.take(){
                if !other&&e.flags==0&&f.live(Instant::now())&&f.next(e.native_sequence,e.native_time_ms,tag)&&f.matches(actual.as_ref(),p){
                    f.sequence=e.native_sequence;f.time=e.native_time_ms;f.tag=tag;l.body_first=Some(f);
                }
            }
            let passive_current=l.held.as_ref().and_then(|h|h.passive_facet.as_ref()).is_some_and(|r|l.passive_current(r));
            if let Some(h)=l.held.as_mut(){
                if h.passive_facet.is_some(){
                    if other||!passive_current||!inside_facet||e.flags&1==0||!within_drag(h.point,p,h.limits){h.passive_facet=None;}
                    return Some(Route::Handled)
                }
                if other{h.cancelled=true}
                h.motion(p,e.flags,actual.as_ref());return Some(Route::Handled)
            }
            if l.suppressed&&!other{return Some(Route::Handled)}
            return None
        }
        if kind==2{
            l.calendar_key=None;l.facet_key=None;l.paged_key=None;
            // The new physical edge cancels a not-yet-offered delayed draft
            // deadline before a new pointer pair can earn another operation.
            if let Some(d)=l.draft.as_mut(){d.cancel_pending();}
            // A second Down never replaces the earlier held reservation,
            // including a denied/foreign marker or an outside second Down.
            let valid=tag!=0&&e.origin==1&&e.button==1&&e.flags&2==0&&e.input.modifiers==0;
            #[cfg(target_pointer_width="64")]let second=l.body_first.take().is_some_and(|f|{
                !other&&l.held.is_none()&&tag!=0&&e.origin==1&&e.button==1&&e.flags&2!=0&&e.input.modifiers==0&&
                f.live(Instant::now())&&f.next(e.native_sequence,e.native_time_ms,tag)&&
                e.native_time_ms.checked_sub(f.down).is_some_and(|d|d<=super::super::double_time().min(1500))&&
                f.matches(actual.as_ref(),p)&&actual.as_ref().is_some_and(|v|v.0.body_double.is_some())
            });
            if (l.facet_popup.is_some()||l.paged_popup.is_some())&&!other&&l.held.is_none(){
                if !inside_facet{
                    // A real outside Down closes the exact modal, even if a
                    // foreign/underlying marker is geometrically present.
                    // Its matching Up is swallowed, never retargeted.
                    l.request_facet_close();l.request_paged_close();l.reserve_down(None,false,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
                    rt.invalidate();return Some(Route::Handled)
                }
                if !actual_facet{
                    // Disabled rows, blank padding, track and clipped/stale
                    // markers inside the real pane are passive barriers,
                    // not outside dismissals or source proposals.
                    l.reserve_down(None,false,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
                    // This is negative-only: it cannot earn a source action.
                    // Retain the actual same modal + Drawn solely so the
                    // eventual normal own capture release will not dismiss
                    // an otherwise passive inside click.
                    if valid&&e.native_sequence!=0{
                        let passive=l.facet_popup.as_ref().map(|f|PassiveFacet{paged:false,token:f.token,scope:f.scope.clone(),pair:f.pair,
                            lease:f.lease,geometry:l.geometry,sequence:e.native_sequence}).or_else(||l.paged_popup.as_ref().map(|f|PassiveFacet{paged:true,token:f.token,scope:f.scope.clone(),pair:f.pair,lease:f.lease,geometry:l.geometry,sequence:e.native_sequence}));
                        if let Some(passive)=passive.filter(|r|l.passive_current(r)){
                            if let Some(held)=l.held.as_mut(){held.passive_facet=Some(passive)}
                        }
                    }
                    return Some(Route::Handled)
                }
            }
            if l.date_popup.is_some()&&!other&&l.held.is_none()&&marker.as_ref().is_none_or(|m|matches!(&m.target,Target::ResizeGrip{..})){
                l.dismiss_calendar();l.reserve_down(None,false,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
                rt.invalidate();return Some(Route::Handled)
            }
            match down_route(l.held.is_some(),other,marker.is_some()){
                DownRoute::CancelOwned=>{l.cancel_held();return Some(Route::Handled)}
                DownRoute::Pass=>{l.suppressed=false;if l.cancel_draft(){rt.invalidate();}return None}
                DownRoute::Reserve=>l.suppressed=false,
            }
            #[cfg(target_pointer_width="64")]let valid=valid||second;
            #[cfg(target_pointer_width="64")]let body_focus=actual.as_ref().filter(|(h,_,_)|valid&&matches!(&h.marker.target,Target::Body(m) if m.copy_focus())).map(|(h,_,_)|h.marker.key.clone());
            l.reserve_down(actual,valid,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
            #[cfg(target_pointer_width="64")]if second{if let Some(h)=l.held.as_mut(){h.body_second=true;}}
            #[cfg(target_pointer_width="64")]if let Some(key)=body_focus{rt.update(|_,tx|tx.focus(key,false));}
            return Some(Route::Handled)
        }
        if kind==3{
            if std::mem::take(&mut l.suppressed){return Some(Route::Handled)}
            let Some(held)=l.held.take()else{return unowned_up(other,marker.is_some()).then_some(Route::Handled)};
            if let Some(passive)=held.passive_facet.as_ref(){
                if !other&&inside_facet&&l.passive_current(passive)&&within_drag(held.point,p,held.limits)&&tag>held.tag&&
                    e.native_sequence>passive.sequence&&e.native_time_ms>=held.time&&e.origin==1&&e.button==1&&
                    e.flags&1!=0&&e.flags&2==0&&e.input.modifiers==0&&
                    Instant::now().checked_duration_since(held.arrival).is_some_and(|d|d<Duration::from_secs(2)){
                    let release=Some(CalendarRelease{token:passive.token,sequence:e.native_sequence,time:e.native_time_ms,tag,arrived:Instant::now()});if passive.paged{l.paged_release=release}else{l.facet_release=release}
                }
                // This denied inside gesture never falls into a marker offer.
                return Some(Route::Handled)
            }
            if other||!held.earns(p,e.flags,e.origin,e.button,e.input.modifiers,tag,e.native_time_ms,Instant::now(),actual.as_ref()){
                return Some(Route::Handled)
            }
            let Some((hit,w,_))=actual else{return Some(Route::Handled)};
            #[cfg(target_pointer_width="64")]let target=hit.marker.target.clone();
            #[cfg(not(target_pointer_width="64"))]let target=hit.marker.target;
            let focus_frame=match target{
                #[cfg(target_pointer_width="64")]Target::Body(_)=>{
                    if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
                    let interval=super::super::double_time().min(1500);
                    if !held.body_second&&hit.body_double.is_some()&&
                        !matches!(&hit.body_action,Some(crate::owner_header::body::BodyAction::Invoke{..}))&&
                        e.native_time_ms.checked_sub(held.time).is_some_and(|d|d<=interval)&&held.arrival.elapsed()<=Duration::from_millis(interval){
                        let f=BodyFirst{proof:(hit,w,rt.state.owner_cell_ui.chooser_native.geometry),point:p,limits:held.limits,
                            down:held.time,time:e.native_time_ms,sequence:e.native_sequence,tag,arrival:held.arrival,
                            due:held.arrival+Duration::from_millis(interval),capture:false,woken:false};
                        rt.state.owner_cell_ui.chooser_native.body_first=Some(f);rt.invalidate();return Some(Route::Handled)
                    }
                    let chosen=if held.body_second{
                        let short=e.native_time_ms.checked_sub(held.time).is_some_and(|d|d<=interval)&&held.arrival.elapsed()<=Duration::from_millis(interval);
                        if short{hit.body_double}else{None}
                    }else{hit.body_action};
                    if let Some(a)=chosen{let scope=hit.marker.scope;let origin=rt.state.snapshot.stamp;let client=rt.state.client.clone();
                        if let Ok(permit)=client.deliver_body_pointer(scope.clone(),origin,w,a,held.arrival){
                            rt.state.owner_cell_ui.chooser_native.retain_header_source_release(permit,&scope,w,tag,e.native_sequence,e.native_time_ms);
                        }
                    }false
                },
                Target::ResizeGrip{..}=>false,
                Target::Action(a)=>{
                    if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
                    let scope=hit.marker.scope;let origin=rt.state.snapshot.stamp;let client=rt.state.client.clone();
                    if render(&rt.state,&scope,w.pair).is_some_and(|h|pointer_source_permitted(&h.header,&a)){
                        if let Ok(permit)=client.owner_header_pointer_offer(scope.clone(),origin,w,a,held.arrival){
                            rt.state.owner_cell_ui.chooser_native.retain_header_source_release(permit,&scope,w,tag,e.native_sequence,e.native_time_ms);
                        }
                    }else{let _=client.owner_header_offer(scope,origin,w,a,held.arrival);}
                    false
                },
                #[cfg(target_pointer_width="64")]Target::DetailTree(intent)=>{
                    if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
                    let _=rt.state.client.c2_toggle(hit.marker.scope,rt.state.snapshot.stamp,w,intent);false
                },
                #[cfg(target_pointer_width="64")]Target::DetailTreeLeaf(intent)=>{
                    // No ordinary scalar continuation may be cancelled to
                    // make this source offer. Exact C2 family excludes them.
                    let _=rt.state.client.c2_leaf_select(hit.marker.scope,rt.state.snapshot.stamp,w,intent,tag,e.native_sequence,e.native_time_ms);false
                },
                Target::Detail(intent)=>{
                    if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
                    let _=rt.state.client.detail_toggle(hit.marker.scope,rt.state.snapshot.stamp,w,intent,Instant::now());false
                },
                Target::Focus{column,field}=>activate_draft(rt,&hit.marker.scope,w,&column,&field,tag,e.native_sequence,e.native_time_ms,false),
                Target::Operator{column,field}=>activate_draft(rt,&hit.marker.scope,w,&column,&field,tag,e.native_sequence,e.native_time_ms,true),
                Target::Calendar(target)=>calendar_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,held.arrival,true),
                Target::Facet(target)=>facet_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,held.arrival,true),
                Target::Paged(target)=>paged_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,held.arrival,true),
            };
            return Some(if focus_frame{Route::FilterFocusFrame}else{Route::Handled})
        }
        None
    }

    fn render<'a>(s:&'a WindowState,scope:&Scope,pair:PairStamp)->Option<&'a HeaderRender>{
        fn locate<'a>(n:&'a crate::UiNode,name:&str)->Option<&'a crate::UiNode>{
            if !n.visible||!n.enabled{return None}
            if n.name==name{return Some(n)}
            n.interactive_indices().find_map(|i|locate(&n.children[i],name))
        }
        let live=locate(&s.snapshot.tree,&scope.instance.root)?.data_nav.as_ref()?.0.owner_header.as_deref()?;
        if live.scope!=*scope||live.pair!=pair{return None}
        let spec=&s.nav.tables.get(&scope.instance.root)?.source;
        spec.owner_header.as_deref().filter(|h|h.scope==*scope&&h.pair==pair)
    }
    /// Only one actual immediately-following capture-cancel observation can
    /// offer the compact worker permit back. No raw receipt data is accepted,
    /// no kind5 is promoted into a source action, and stale state falls back
    /// to the ordinary negative worker boundary.
    pub(in crate::gui) fn take_header_source_release(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,tag:u64)
        ->Option<crate::owner_header::HeaderReleasePermit>{
        let release=rt.state.owner_cell_ui.chooser_native.header_source_release.take()?;
        if e.input.kind!=5||e.origin!=2||e.button!=0||e.flags!=0||e.pointer_id!=1||e.input.modifiers!=0||
            e.input.code!=0||[e.input.x,e.input.y,e.input.dx,e.input.dy]!=[0.;4]||e.input.text_len!=0||
            release.sequence.checked_add(1)!=Some(e.native_sequence)||e.native_time_ms<release.time||tag<=release.tag||
            !Instant::now().checked_duration_since(release.arrived).is_some_and(|d|d<Duration::from_secs(1)){return None}
        let scope=release.permit.scope();let w=release.permit.drawn();let l=&rt.state.owner_cell_ui.chooser_native;
        if let Some(p)=l.paged_submission.as_ref().filter(|p|p.permit.matches_release(&release.permit)){
            let disabled=l.drawn!=Some(w);
            if u64::from(e.attachment_generation)!=w.lease.attachment||!p.current(rt,disabled){return None}
            return Some(release.permit)
        }
        if l.geometry!=release.geometry||l.scope.as_ref()!=Some(scope)||l.drawn!=Some(w)||l.held.is_some()||l.suppressed||
            competing(rt)||u64::from(e.attachment_generation)!=w.lease.attachment||render(&rt.state,scope,w.pair).is_none(){return None}
        let raw=rt.state.nav.tables.get(&scope.instance.root)?.source.owner_cell.as_ref()?;
        if rt.state.owner_cell_ui.lease(raw.stamp,true)!=Some(w.lease){return None}
        Some(release.permit)
    }
    fn pointer_source_permitted(h:&crate::owner_header::Header,a:&Action)->bool{
        if matches!(a,Action::SetColumnVisible{..}|Action::SetEligibleVisibility{..}|Action::ApplyPreset{..}|Action::SetSort{..}){return a.validate(h).is_ok()}
        let Action::ClearFilter{column}=a else{return false};
        h.column(column).and_then(|c|c.inline_filter.as_ref()).is_some_and(|p|p.date_picker.is_some()||p.distinct_values.is_some())
    }
    fn calendar_action(rt:&mut Runtime<WindowState>,scope:&Scope,w:Drawn,target:date_calendar::Target,
        tag:u64,sequence:u64,time:u64,arrival:Instant,pointer:bool)->bool{
        let Some(header)=render(&rt.state,scope,w.pair).cloned()else{return false};
        match target{
            date_calendar::Target::Open{column,field,root,cycle}=>{
                let Some((root_rect,o))=rt.presented(&root)else{return false};if o<=0.{return false}
                let Some((anchor_rect,ao))=rt.presented(&field)else{return false};
                if ao<=0.||!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.rect==anchor_rect&&same_aperture(e.visible,e.rect)){return false}
                let kit=rt.state.theme.kit().clone();
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                l.cancel_draft();if l.retired_tail.blocked(){return false}
                let Some(token)=l.date_popup_serial.checked_add(1)else{return false};
                let Some(popup)=date_calendar::Popup::open(&header,&column,&field,&root,w.lease,root_rect,anchor_rect,token,cycle,&kit)else{return false};
                let key=popup.focus_key();l.date_popup_serial=token;l.date_popup=Some(popup);
                l.date_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                rt.state.owner_cell_ui.chrome_open=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();true
            },
            t@(date_calendar::Target::Navigate{..}|date_calendar::Target::Operator{..})=>{
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let Some(p)=l.date_popup.as_mut()else{return false};
                if !p.local_change(&t,&header){return false}
                let key=p.focus_key();l.date_release=pointer.then(||CalendarRelease{token:p.token,sequence,time,tag,arrived:Instant::now()});
                rt.update(|_,tx|tx.focus(key,true));rt.invalidate();true
            },
            t=>{
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let Some(p)=l.date_popup.as_ref()else{return false};
                let Some(a)=p.action(&t,&header)else{return false};let key=p.field.clone();
                l.dismiss_calendar();rt.update(|_,tx|tx.focus(key,true));rt.invalidate();
                let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
                if pointer{
                    if let Ok(permit)=client.owner_header_pointer_offer(scope.clone(),origin,w,a,arrival){
                        rt.state.owner_cell_ui.chooser_native.retain_header_source_release(permit,scope,w,tag,sequence,time);
                    }
                }else{let _=client.owner_header_offer(scope.clone(),origin,w,a,arrival);}
                false
            }
        }
    }
    fn facet_action(rt:&mut Runtime<WindowState>,scope:&Scope,w:Drawn,target:facet_popup::Target,
        tag:u64,sequence:u64,time:u64,arrival:Instant,pointer:bool)->bool{
        let Some(header)=render(&rt.state,scope,w.pair).cloned()else{return false};
        match target{
            facet_popup::Target::Open{column,field,root}=>{
                let Some((root_rect,o))=rt.presented(&root)else{return false};if o<=0.{return false}
                let Some((anchor_rect,ao))=rt.presented(&field)else{return false};
                if ao<=0.||!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.rect==anchor_rect&&same_aperture(e.visible,e.rect)){return false}
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                l.cancel_draft();if l.retired_tail.blocked()||l.facet_popup.is_some()||l.date_popup.is_some(){return false}
                let Some(token)=l.facet_popup_serial.checked_add(1)else{return false};
                let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
                let Ok(v)=client.owner_facet_visual(scope.clone())else{return false};
                let Some(floor)=facet_popup::Popup::prior_floor(&v.state)else{return false};
                if v.state.scope!=*scope||v.state.pair!=w.pair||v.adopted.is_some(){return false}
                let Some(popup)=facet_popup::Popup::open(&header,&column,&field,&root,w.lease,root_rect,anchor_rect,token,floor)else{return false};
                if client.owner_facet_offer(scope.clone(),origin,w,column).is_err(){return false}
                let key=popup.focus_key();l.facet_popup_serial=token;l.facet_popup=Some(popup);
                l.facet_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                rt.state.owner_cell_ui.chrome_open=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();true
            },
            t=>{
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let Some(p)=l.facet_popup.as_mut()else{return false};
                if p.submitted()||!p.token_match(&t,&header){return false}
                if matches!(&t,facet_popup::Target::Local{item:facet_popup::Item::Control(facet_popup::Control::Cancel),..}){
                    let token=p.token;p.request_close();l.facet_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                    rt.invalidate();return true
                }
                if p.local_change(&t,&header){
                    let key=p.focus_key();let token=p.token;l.facet_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                    rt.update(|_,tx|tx.focus(key,true));rt.invalidate();return true
                }
                let Some((a,witness))=p.action(&t,&header)else{return false};
                let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
                // Keep actual offered Drawn immutable until the posted owner
                // can claim. The local marker cannot submit a second action;
                // definitive worker state, not an optimistic close, settles.
                if pointer{
                    match client.owner_facet_pointer_offer_action(scope.clone(),origin,w,a,witness,arrival){
                        Ok(permit)=>{p.mark_submitted();l.retain_header_source_release(permit,scope,w,tag,sequence,time);}
                        Err(_)=>{p.request_close();rt.invalidate();}
                    }
                }else if client.owner_facet_offer_action(scope.clone(),origin,w,a,witness,arrival).is_ok(){p.mark_submitted();}
                else{p.request_close();rt.invalidate();}
                false
            }
        }
    }
    fn poll_facet(s:&mut WindowState,tx:&mut Tx)->bool{
        let Some(p)=s.owner_cell_ui.chooser_native.facet()else{return false};
        if p.last_stamp==Some(s.snapshot.stamp)&&!p.needs_sync{return false}
        let scope=p.scope.clone();let pair=p.pair;let current=render(s,&scope,pair).is_some_and(|h|p.current(h));
        let client=s.client.clone();let stamp=s.snapshot.stamp;
        let l=&mut s.owner_cell_ui.chooser_native;let Some(p)=l.facet_popup.as_mut()else{return false};
        p.last_stamp=Some(stamp);p.needs_sync=false;
        if !current{
            // Native root pair/source retirement owns the exact outstanding
            // terminal debt. Local stale geometry must not route new input.
            match client.owner_facet_visual(scope.clone()){
                Ok(v)=>{
                    p.request_close();p.observe(v.state.clone(),v.adopted);
                    if let Some(t)=p.cancel_candidate(&v.state){let _=client.owner_facet_cancel(t);}
                    if !p.settled()&&!p.submitted(){return true}
                },
                Err(crate::STALE)=>{}, // exact old owner scope no longer exists
                Err(_)=>{p.request_close();return false}, // unknown: hold, never invent terminal
            }
            l.facet_popup=None;l.facet_key=None;l.facet_release=None;return true
        }
        let Ok(v)=client.owner_facet_visual(scope)else{return false};
        let before=p.focus_key();let changed=p.observe(v.state.clone(),v.adopted);
        if let Some(t)=p.cancel_candidate(&v.state){let _=client.owner_facet_cancel(t);}
        if p.settled(){let key=p.field.clone();l.facet_popup=None;l.facet_key=None;l.facet_release=None;tx.focus(key,true);return true}
        let key=p.focus_key();if changed&&key!=before&&!p.closing(){tx.focus(key,true);}
        changed
    }

    fn paged_action(rt:&mut Runtime<WindowState>,scope:&Scope,w:Drawn,target:paged_popup::Target,
        tag:u64,sequence:u64,time:u64,arrival:Instant,pointer:bool)->bool{
        let Some(header)=render(&rt.state,scope,w.pair).cloned()else{return false};
        let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
        match target{
            paged_popup::Target::Open{column,field,root}=>{
                let Some((root_rect,o))=rt.presented(&root)else{return false};if o<=0.{return false}
                let Some((anchor_rect,ao))=rt.presented(&field)else{return false};
                let Some(profile)=paged_popup::projection(&header.header,&column)else{return false};
                if ao<=0.||!paged_popup::Popup::fits(root_rect,anchor_rect,paged_popup::finite_profile(profile))||
                    !rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.rect==anchor_rect&&same_aperture(e.visible,e.rect)){return false}
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                l.cancel_draft();if l.retired_tail.blocked()||l.facet_popup.is_some()||l.date_popup.is_some()||l.paged_popup.is_some(){return false}
                let Ok((session,delivered))=client.owner_paged_open_ui(scope.clone(),origin,w,column.clone())else{return false};
                // The actual worker already minted this exact read. A local
                // view failure is not known-undelivered or a cleared lifetime.
                // Retire once using only that worker identity; posted owner
                // completion/negative ACK must still settle delivered debt.
                if delivered.is_err(){let _=client.owner_paged_close(scope.clone(),session);return false}
                let Ok(v)=client.owner_paged_visual(scope.clone())else{let _=client.owner_paged_close(scope.clone(),session);return false};
                let Some(p)=paged_popup::Popup::open(&header,&column,&field,&root,w.lease,root_rect,anchor_rect,v)
                    .filter(|p|p.token==session)else{let _=client.owner_paged_close(scope.clone(),session);return false};
                let key=p.focus_key();let token=p.token;l.paged_popup=Some(p);
                l.paged_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                rt.state.owner_cell_ui.chrome_open=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();true
            },
            t=>{
                let submission=matches!(&t,paged_popup::Target::Local{item:paged_popup::Item::Control(
                    paged_popup::Control::Apply|paged_popup::Control::Clear|paged_popup::Control::None|paged_popup::Control::AllCurrent),..})
                    .then(||SubmittedPaint::prepare(rt,&header,w,&t)).flatten();
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let Some(p)=l.paged_popup.as_mut()else{return false};
                let Some(command)=p.command(&t,&header.header)else{return false};
                let token=p.token;let revision=p.worker_revision();
                match command{
                    paged_popup::Command::Action(intent)=>{
                        let Some(paint)=submission else{p.request_close();rt.invalidate();return false};
                        match client.owner_paged_submit(scope.clone(),origin,w,token,revision,intent,arrival,pointer){
                            Ok((permit,release))=>{
                                p.mark_submitted();
                                l.paged_submission=Some(SubmittedPaged{permit,paint,failed:false});
                                if let Some(permit)=release{l.retain_header_source_release(permit,scope,w,tag,sequence,time);}
                            },Err(_)=>{p.request_close();rt.invalidate();}
                        }
                        return false // preserve the exact actual offered Drawn
                    },
                    paged_popup::Command::Close=>{p.request_close();},
                    paged_popup::Command::Query(q)=>{
                        if client.owner_paged_query(scope.clone(),origin,w,token,revision,q).is_err(){return false}
                        p.needs_sync=true;
                    },
                    paged_popup::Command::Toggle(g)=>{
                        if client.owner_paged_toggle(scope.clone(),origin,w,token,g).is_err(){return false}
                        p.needs_sync=true;
                    },
                    paged_popup::Command::Local=>{},
                }
                if let Ok(v)=client.owner_paged_visual(scope.clone()){p.observe(v);}
                let key=p.focus_key();l.paged_release=pointer.then(||CalendarRelease{token,sequence,time,tag,arrived:Instant::now()});
                rt.update(|_,tx|tx.focus(key,true));rt.invalidate();true
            }
        }
    }
    fn poll_paged(s:&mut WindowState,tx:&mut Tx)->bool{
        let Some(p)=s.owner_cell_ui.chooser_native.paged()else{return false};
        if p.last_stamp==Some(s.snapshot.stamp)&&!p.needs_sync{return false}
        let scope=p.scope.clone();let pair=p.pair;let current=render(s,&scope,pair).is_some_and(|h|p.current(h));
        let client=s.client.clone();let stamp=s.snapshot.stamp;
        let l=&mut s.owner_cell_ui.chooser_native;let Some(p)=l.paged_popup.as_mut()else{return false};
        p.last_stamp=Some(stamp);p.needs_sync=false;
        if !current{p.request_close();}
        let mut changed=false;
        if p.take_close(){let _=client.owner_paged_close(scope.clone(),p.token);changed=true;}
        match client.owner_paged_visual(scope){
            Ok(v)=>changed|=p.observe(v),
            Err(crate::STALE) if !current=>{l.paged_popup=None;l.paged_release=None;l.paged_key=None;return true},
            Err(_)=>return changed,
        }
        if p.settled(){let key=p.field.clone();l.paged_popup=None;l.paged_release=None;l.paged_key=None;
            if current{tx.focus(key,true);}return true}
        let key=p.focus_key();if changed&&!p.closing(){tx.focus(key,true);}
        changed
    }
    fn paged_focus(rt:&Runtime<WindowState>)->Option<HitProof>{
        let l=&rt.state.owner_cell_ui.chooser_native;
        if l.held.is_some()||l.suppressed||l.draft.is_some()||l.retired_tail.blocked()||competing(rt){return None}
        let key=rt.presented_focus_key()?;let h=l.hits.get(key)?;
        let Target::Paged(target)=&h.marker.target else{return None};
        if let Some(p)=l.paged_popup.as_ref(){
            if p.submitted()||p.closing()||key!=p.focus_key()||target!=&p.focused_target(){return None}
        }else if !matches!(target,paged_popup::Target::Open{..}){return None}
        let e=rt.elements().into_iter().find(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key)&&e.path==h.path&&same_aperture(e.visible,e.rect))?;
        if !e.focusable{return None}
        current(rt,&h.marker,[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5])
    }
    /// Local search is not a B1 owner edit. Printable key-down grants only
    /// ordinary native fallback, never B1 admission. Actual Unicode WM_CHAR
    /// under exact presented focus changes the bounded local buffer; Search
    /// on an earned pointer/key edge requests the actual owner catalogue.
    pub(in crate::gui) fn paged_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<(bool,bool)>{
        let kind=e.input.kind;if !matches!(kind,7..=11|15){return None}
        let open=rt.state.owner_cell_ui.chooser_native.paged_popup.is_some();
        let held=rt.state.owner_cell_ui.chooser_native.paged_key.is_some();
        let focus=paged_focus(rt);
        let search=open&&focus.is_some()&&rt.state.owner_cell_ui.chooser_native.paged().is_some_and(|p|p.search_focused());
        if !open&&!held&&focus.is_none(){return None}
        if kind==15{return Some((false,false))}
        if matches!(kind,9..=11){
            if search&&kind==9&&e.origin==4&&e.input.code==0&&e.input.modifiers&10==0&&tag!=0{
                let l=&mut rt.state.owner_cell_ui.chooser_native;l.paged_key=None;
                let changed=l.paged_popup.as_mut().is_some_and(|p|p.append_search(text));
                if changed{rt.invalidate()}return Some((true,changed))
            }
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            let valid=l.paged_key.as_mut().is_some_and(|k|{
                let valid=kind==9&&e.origin==4&&e.input.code==0&&e.input.modifiers==0&&text==" "&&k.name=="Space"&&
                 !k.space_char_seen&&e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag;
                if valid{k.space_char_seen=true;k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid});
            if !valid{l.paged_key=None}return Some((true,false))
        }
        let name=if search&&e.origin==3&&e.input.code==0&&e.input.modifiers&!16==0&&text=="Backspace"{
            Some("Backspace".to_owned())
        }else{calendar_key_name(e,text)};
        if kind==7{
            if search&&e.origin==3&&e.input.modifiers&8==0&&
                ((e.input.code==0&&(text.chars().count()==1||text=="Space")&&(e.input.modifiers&2==0||e.input.modifiers&4!=0))||
                 (e.input.code&0x8000_0000!=0&&matches!((e.input.code>>17)&3,1|3))){
                rt.state.owner_cell_ui.chooser_native.paged_key=None;return Some((false,false))
            }
            let allowed=if open{name.is_some()}else{name.as_deref().is_some_and(|v|matches!(v,"Enter"|"Space"))};
            if !open&&!held&&(!allowed||focus.is_none()){return None}
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            if e.input.modifiers&16!=0{
                let valid=l.paged_key.as_mut().is_some_and(|k|{
                    let valid=name.as_ref()==Some(&k.name)&&e.input.code==k.code&&e.input.modifiers&!16==k.mods&&
                        e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag&&focus.as_ref().is_some_and(|(h,w,g)|
                            h==&k.proof.0&&w.lease==k.proof.1.lease&&w.pair==k.proof.1.pair&&*g==k.proof.2);
                    if valid{k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid});
                if !valid{l.paged_key=None}return Some((true,false))
            }
            if l.paged_key.take().is_some(){return Some((true,false))}
            if let(Some(proof),Some(name))=(focus,name.filter(|_|allowed&&tag!=0)){
                l.paged_key=Some(CalendarKeyHold{proof,name,code:e.input.code,mods:e.input.modifiers,sequence:e.native_sequence,
                    time:e.native_time_ms,tag,arrived:Instant::now(),space_char_seen:false});
            }
            return Some((true,false))
        }
        let Some(k)=rt.state.owner_cell_ui.chooser_native.paged_key.take()else{return Some((true,false))};
        let Some((hit,w,g))=focus else{return Some((true,false))};
        if name.as_ref()!=Some(&k.name)||e.input.code!=k.code||e.input.modifiers!=k.mods||tag<=k.tag||
            e.native_sequence<=k.sequence||e.native_time_ms<k.time||
            !Instant::now().checked_duration_since(k.arrived).is_some_and(|v|v<Duration::from_secs(2))||
            hit!=k.proof.0||w.lease!=k.proof.1.lease||w.pair!=k.proof.1.pair||g!=k.proof.2{return Some((true,false))}
        let Target::Paged(mut target)=hit.marker.target else{return Some((true,false))};
        if !open{return Some((true,paged_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false)))}
        if k.name=="Escape"{if rt.state.owner_cell_ui.chooser_native.request_paged_close(){rt.invalidate()}return Some((true,true))}
        if k.name=="Backspace"&&search{
            let changed=rt.state.owner_cell_ui.chooser_native.paged_popup.as_mut().is_some_and(|p|p.backspace());
            if changed{rt.invalidate()}return Some((true,changed))
        }
        if matches!(k.name.as_str(),"Enter"|"Space"){
            if search&&k.name=="Enter"{target=rt.state.owner_cell_ui.chooser_native.paged().unwrap().search_target()}
            return Some((true,paged_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false)))
        }
        let l=&mut rt.state.owner_cell_ui.chooser_native;let Some(p)=l.paged_popup.as_mut()else{return Some((true,false))};
        if !p.navigate(&k.name,k.mods&1!=0){return Some((true,false))}
        let key=p.focus_key();l.paged_release=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();Some((true,true))
    }

    fn calendar_key_name(e:&crate::RuneEmbedInputV2,text:&str)->Option<String>{
        if e.origin!=3||!matches!(e.input.kind,7|8){return None}
        let code=e.input.code;
        let text=if matches!(text," "|"Space"){"Space"}else{text};
        // Named actual native keys use code0. Localized Space may carry the
        // already validated physical VK_SPACE text-family key (not commands).
        if code!=0&&(text!="Space"||code&0x8000_0000==0||code&0xff!=0x20||(code>>17)&3!=1||(code>>8)&0xff==0){return None}
        let mods=e.input.modifiers&!16;
        match (text,mods){
            ("ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown"|"Home"|"End"|"Escape"|"Enter"|"Space",0)|
            ("PageUp"|"PageDown"|"Tab",0|1)=>Some(text.into()),_=>None,
        }
    }
    fn calendar_focus(rt:&Runtime<WindowState>)->Option<HitProof>{
        let l=&rt.state.owner_cell_ui.chooser_native;
        if l.held.is_some()||l.suppressed||l.draft.is_some()||l.retired_tail.blocked()||competing(rt){return None}
        let key=rt.presented_focus_key()?;
        let h=l.hits.get(key)?;
        let Target::Calendar(target)=&h.marker.target else{return None};
        if let Some(p)=l.date_popup.as_ref(){
            if key!=p.focus_key()||target!=&p.focused_target(){return None}
        }else if !matches!(target,date_calendar::Target::Open{cycle:false,..}){return None}
        let e=rt.elements().into_iter().find(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key)&&e.path==h.path&&same_aperture(e.visible,e.rect))?;
        if !e.focusable{return None}
        let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];current(rt,&h.marker,p)
    }
    /// Return Some(needs synchronous frame) only for genuinely handled
    /// calendar-local native input. Never sets scalar B1 admission or routes
    /// stock semantic presses. Native START is not an editor here.
    #[cfg(target_pointer_width="64")]fn copy_focus_lane(rt:&Runtime<WindowState>)->bool{
        let Some(key)=rt.presented_focus_key()else{return false};
        if rt.state.owner_cell_ui.chooser_native.hits.get(key).is_some_and(|h|matches!(&h.marker.target,Target::Body(_))){return true}
        // A focused declared body cell can be temporarily clipped or await
        // new Drawn. Its actual retained data still establishes a negative
        // D1 lane; never promote that to a copy proof.
        let focused=rt.elements().into_iter().any(|e|!e.exiting&&e.focused&&e.key.as_deref()==Some(key)&&e.test_id.as_deref().is_some_and(|x|x.starts_with(OWNER_CHROME_MARK)));
        if focused{
            // Exact canonical actual complete-body cell key from pinned
            // kit table_cell_key, not an ordinal used as action authority.
            // This is negative-only when the exact marker is not Drawn.
            if rt.state.nav.tables.iter().any(|(name,t)|{
                if t.source.owner_header.as_ref().is_none_or(|h|h.body_action_profile.is_none()){return false}
                let root=super::super::root_key(rt.state.snapshot.stamp,name);
                let Some((i,j))=key.strip_prefix(&format!("{root}-cell-")).and_then(|k|k.split_once('-')).and_then(|(i,j)|i.parse::<usize>().ok().zip(j.parse::<usize>().ok()))else{return false};
                i<t.source.rows.len()&&j<t.source.columns.len()&&super::super::table_cell_key(&root,super::super::CellCoord::new(i,j))==key
            }){return true}
        }
        super::super::focused_table(rt).is_some_and(|name|rt.state.nav.tables.get(&name).is_some_and(|t|t.source.owner_header.as_ref().is_some_and(|h|h.body_action_profile.is_some())))
    }
    #[cfg(target_pointer_width="64")]fn body_focused(rt:&Runtime<WindowState>)->Option<(&Hit,&super::super::body_actions::BodyMarker)> {
        let l=&rt.state.owner_cell_ui.chooser_native;
        if competing(rt)||l.held.is_some()||l.suppressed||l.draft.is_some()||l.retired_tail.blocked()||l.date_popup.is_some()||l.facet_popup.is_some()||l.paged_popup.is_some()||l.body_first.is_some(){return None}
        let key=rt.presented_focus_key()?;let h=l.hits.get(key)?;let Target::Body(m)=&h.marker.target else{return None};
        if !rt.elements().into_iter().any(|e|e.focused&&!e.exiting&&e.focusable&&!e.disabled&&e.key.as_deref()==Some(key)&&e.path==h.path&&same_aperture(e.visible,e.rect)){return None}Some((h,m))
    }
    #[cfg(target_pointer_width="64")]fn copy_focus(rt:&Runtime<WindowState>)->Option<(HitProof,crate::owner_header::body::BodyAction)>{
        let (h,m)=body_focused(rt)?;let a=super::super::body_actions::resolve_copy(&rt.state,&h.marker.scope,h.marker.pair,m)?;
        let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];Some((current(rt,&h.marker,p)?,a))
    }
    #[cfg(target_pointer_width="64")]fn navigation_direction(text:&str)->Option<crate::owner_header::body::BodyDirection>{
        use crate::owner_header::body::BodyDirection::*;Some(match text{"ArrowUp"=>Up,"ArrowDown"=>Down,"ArrowLeft"=>Left,"ArrowRight"=>Right,_=>return None})
    }
    #[cfg(target_pointer_width="64")]fn navigation_focus(rt:&Runtime<WindowState>,direction:crate::owner_header::body::BodyDirection)->Option<(HitProof,crate::owner_header::body::BodyAction)>{
        let (h,m)=body_focused(rt)?;let a=super::super::body_actions::resolve_navigation(&rt.state,&h.marker.scope,h.marker.pair,m,direction)?;
        let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];Some((current(rt,&h.marker,p)?,a))
    }
    #[cfg(target_pointer_width="64")]fn copy_key(e:&crate::RuneEmbedInputV2,text:&str)->bool{
        if !matches!(e.input.kind,7|8)||e.origin!=3||!super::super::copy_chord(text,e.input.modifiers){return false}
        let code=e.input.code;
        // Unpaired logical or exact physical VK_C + scan + command family.
        code==0||(code&0x8000_0000!=0&&code&0x7ff8_0000==0&&code&0xff==0x43&&(code>>8)&0xff!=0&&(code>>17)&3==2)
    }
    #[cfg(target_pointer_width="64")]pub(in crate::gui) fn body_copy_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{
        let kind=e.input.kind;let l=&rt.state.owner_cell_ui.chooser_native;let lane=copy_focus_lane(rt)&&l.date_popup.is_none()&&l.facet_popup.is_none()&&l.paged_popup.is_none()&&l.draft.is_none();let direction=navigation_direction(text);let copy_name=super::super::copy_chord(text,2);
        let recognized=matches!(kind,7|8)&&(copy_name||direction.is_some());
        let nav_key=recognized&&direction.is_some()&&e.origin==3&&e.input.code==0&&e.input.modifiers&!16==0;
        let key=copy_key(e,text)||nav_key;let mods=if copy_name{2}else{0};
        let focus=if key{if let Some(d)=direction{navigation_focus(rt,d)}else{copy_focus(rt)}}else{None};
        let mut held=std::mem::take(&mut rt.state.owner_cell_ui.chooser_native.body_keys);held.retain(|k|k.attachment==e.attachment_generation);
        let at=held.iter().position(|k|k.same_key(e,text)||k.name==text||(copy_name&&super::super::copy_chord(&k.name,2)));
        if !matches!(kind,7|8)||at.is_none()&&!recognized{
            let was_held=!held.is_empty();for k in &mut held{k.proof=None;}rt.state.owner_cell_ui.chooser_native.body_keys=held;
            return (was_held&&lane&&kind==9).then_some(false)
        }
        if let Some(i)=at{
            let mut k=held.remove(i);let exact=key&&k.same_key(e,text)&&k.next(e,tag)&&k.same_focus(focus.as_ref());
            if kind==7{if !exact||e.input.modifiers!=(mods|16){k.proof=None;}else{k.advance(e,tag);}held.push(k);rt.state.owner_cell_ui.chooser_native.body_keys=held;return Some(false)}
            rt.state.owner_cell_ui.chooser_native.body_keys=held;
            if !exact||e.input.modifiers!=mods{return Some(false)}
            let Some(((hit,w,_),a))=focus else{return Some(false)};
            let scope=hit.marker.scope;let origin=rt.state.snapshot.stamp;let client=rt.state.client.clone();
            let navigation=matches!(&a,crate::owner_header::body::BodyAction::Navigate{..});
            if let Ok(receipt)=client.deliver_body_action(scope,origin,w,a,k.arrival){
                if navigation{rt.state.owner_cell_ui.chooser_native.body_nav_focus=Some(BodyNavigateFocus{receipt,lease:w.lease,scrolled:false});}
            }
            return Some(false)
        }
        if !lane{rt.state.owner_cell_ui.chooser_native.body_keys=held;return None}
        if kind==7{
            let sole=held.is_empty();for k in &mut held{k.proof=None;}
            // Five distinct logical commands (four directions and C). Only
            // one positive press can be armed; competing keys retain exact
            // negative tails even after focus transfers to an ordinary edit.
            if held.len()<5{let proof=if sole&&key&&e.input.modifiers==mods&&tag!=0{focus}else{None};
                held.push(BodyCopyHold{proof,code:e.input.code,name:text.into(),attachment:e.attachment_generation,sequence:e.native_sequence,time:e.native_time_ms,tag,arrival:Instant::now()});}
        }
        rt.state.owner_cell_ui.chooser_native.body_keys=held;Some(false)
    }
    #[cfg(target_pointer_width="64")]fn settle_body_navigation_focus(rt:&mut Runtime<WindowState>){
        use crate::owner_header::body::BodyAction;
        let Some(mut pending)=rt.state.owner_cell_ui.chooser_native.body_nav_focus.take()else{return};
        let l=&rt.state.owner_cell_ui.chooser_native;
        let Some(w)=l.drawn else{rt.state.owner_cell_ui.chooser_native.body_nav_focus=Some(pending);return};
        let Some(scope)=l.scope.as_ref()else{return};
        if *scope!=pending.receipt.scope||w.lease.session!=pending.lease.session||w.lease.attachment!=pending.lease.attachment||w.lease.thread!=pending.lease.thread||w.lease.focus_epoch!=pending.lease.focus_epoch||w.lease.scope_epoch!=pending.lease.scope_epoch{return}
        // Only an exact NEXT body successor with unchanged header and actual
        // owner selected target may move focus; an old-pair fresh Drawn is a
        // rejection/obsolete navigation, never a guessed success.
        if w.pair.header!=pending.receipt.expected.header||!w.pair.body.successor(pending.receipt.expected.body){return}
        let BodyAction::Navigate{target,..}=&pending.receipt.action else{return};
        let row=target.row();let Some(column)=target.column()else{return};
        let gutter=if rt.state.snapshot.tree.find(&scope.instance.root,false).is_some_and(|n|n.owner_detail_catalogue.is_some()){f64::from(super::super::detail::GUTTER)}else{0.};
        let Some(spec)=super::super::body_actions::spec_for(&rt.state,scope,w.pair)else{
            // C1 may still owe exact same-registry rebind after the successor.
            rt.state.owner_cell_ui.chooser_native.body_nav_focus=Some(pending);return
        };
        if spec.owner_header.as_ref().and_then(|h|h.body_action_profile.as_ref()).and_then(|p|p.selection.as_ref()).is_none_or(|s|!s.presented||s.target!=*target){return}
        let root=super::super::root_key(rt.state.snapshot.stamp,&scope.instance.root);
        let Some(r)=spec.rows.iter().position(|x|x.key==row)else{return};let Some(c)=spec.columns.iter().position(|x|x.key==column)else{return};
        let key=super::super::table_cell_key(&root,super::super::CellCoord::new(r,c));
        if let Some(h)=l.hits.get(&key).filter(|h|matches!(&h.marker.target,Target::Body(m)if m.cell().row==row&&m.cell().column==column)){
            let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];
            if current(rt,&h.marker,p).is_some()&&rt.elements().into_iter().any(|e|!e.exiting&&e.focusable&&!e.disabled&&e.key.as_deref()==Some(key.as_str())&&e.path==h.path&&same_aperture(e.visible,e.rect)){rt.update(|_,tx|tx.focus(key,false));rt.invalidate();return}
        }
        if pending.scrolled{return}
        // Bounded one-shot reveal in the actual measured root viewport;
        // selection already came from the owner, never this geometry.
        let Some(scroll)=super::super::scroll_proof(rt,&root)else{return};let Some((chrome,_))=rt.presented(&format!("{root}-chrome-stack"))else{return};
        let Some((top,height))=super::super::row_extent(spec.owner_cell_presentation.as_deref(),r)else{return};
        let x=gutter+spec.columns[..c].iter().map(|x|f64::from(x.width)).sum::<f64>()+f64::from(spec.columns[c].width)*0.5;
        let y=f64::from(chrome[3])+top+f64::from(height)*0.5;let vw=f64::from(scroll.viewport[2]);let vh=f64::from(scroll.viewport[3]);let hh=f64::from(chrome[3]);
        if vw<=8.||vh<=hh+8.{return}let mut offset=scroll.offset;
        if x<offset[0]+4.||x>offset[0]+vw-4.{offset[0]=(x-vw*0.5).clamp(0.,scroll.max[0]);}
        if y<offset[1]+hh+4.||y>offset[1]+vh-4.{offset[1]=(y-(vh+hh)*0.5).clamp(0.,scroll.max[1]);}
        if super::super::near_offset(offset,scroll.offset){return}pending.scrolled=true;
        rt.state.owner_cell_ui.chooser_native.body_nav_focus=Some(pending);let viewport=format!("{root}-viewport");rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(viewport,offset[0],offset[1]);});rt.invalidate();
    }
    pub(in crate::gui) fn calendar_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{
        let kind=e.input.kind;
        if !matches!(kind,7..=11){return None}
        let open=rt.state.owner_cell_ui.chooser_native.date_popup.is_some();
        let held=rt.state.owner_cell_ui.chooser_native.calendar_key.is_some();
        if matches!(kind,9..=11){
            // A represented Space may have one ordinary WM_CHAR before Up.
            // Never deliver the local modal's text or IME to body or an edit.
            if open||held{
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let exact=l.calendar_key.as_mut().is_some_and(|k|{
                    let valid=kind==9&&e.origin==4&&e.input.code==0&&e.input.modifiers==0&&text==" "&&k.name=="Space"&&
                        !k.space_char_seen&&e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag;
                    if valid{k.space_char_seen=true;k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid
                });
                if !exact{l.calendar_key=None}
                return Some(false)
            }
            return None
        }
        let focus=calendar_focus(rt);
        let name=calendar_key_name(e,text);
        if kind==7{
            let allowed=if open{name.is_some()}else{name.as_deref().is_some_and(|v|matches!(v,"Enter"|"Space"))};
            if !open&&!held&&(!allowed||focus.is_none()){return None}
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            if e.input.modifiers&16!=0{
                // Repeat does not mint a second local or source action, and
                // may retain only the same original physical key proof.
                let valid=l.calendar_key.as_mut().is_some_and(|k|{
                    let valid=name.as_ref()==Some(&k.name)&&e.input.code==k.code&&e.input.modifiers&!16==k.mods&&
                        e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag&&focus.as_ref().is_some_and(|(h,w,g)|
                            h==&k.proof.0&&w.lease==k.proof.1.lease&&w.pair==k.proof.1.pair&&*g==k.proof.2);
                    if valid{k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid
                });
                if !valid{l.calendar_key=None}
                return Some(false)
            }
            if l.calendar_key.take().is_some(){return Some(false)} // competing key never borrows old Up
            if let (Some(proof),Some(name))=(focus,name.filter(|_|allowed&&tag!=0)){
                l.calendar_key=Some(CalendarKeyHold{proof,name,code:e.input.code,mods:e.input.modifiers,
                    sequence:e.native_sequence,time:e.native_time_ms,tag,arrived:Instant::now(),space_char_seen:false});
            }
            return Some(false)
        }
        let Some(k)=rt.state.owner_cell_ui.chooser_native.calendar_key.take()else{return open.then_some(false)};
        let Some((hit,w,g))=focus else{return Some(false)};
        if name.as_ref()!=Some(&k.name)||e.input.code!=k.code||e.input.modifiers!=k.mods||tag<=k.tag||
            e.native_sequence<=k.sequence||e.native_time_ms<k.time||
            !Instant::now().checked_duration_since(k.arrived).is_some_and(|v|v<Duration::from_secs(2))||
            hit!=k.proof.0||w.lease!=k.proof.1.lease||w.pair!=k.proof.1.pair||g!=k.proof.2{return Some(false)}
        let Target::Calendar(target)=hit.marker.target else{return Some(false)};
        if !open{
            return Some(calendar_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false))
        }
        if matches!(k.name.as_str(),"Escape"|"Tab"){
            let l=&mut rt.state.owner_cell_ui.chooser_native;let key=l.date_popup.as_ref()?.field.clone();
            l.dismiss_calendar();rt.update(|_,tx|tx.focus(key,true));rt.invalidate();return Some(true)
        }
        if matches!(k.name.as_str(),"Enter"|"Space"){
            calendar_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false);
            return Some(true) // actual local dismissal/source offer, never B1 admission
        }
        let Some(header)=render(&rt.state,&hit.marker.scope,w.pair).cloned()else{return Some(false)};
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        let Some(p)=l.date_popup.as_mut()else{return Some(false)};
        if !p.key_navigate(&k.name,k.mods&1!=0,&header){return Some(false)}
        let key=p.focus_key();l.date_release=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();Some(true)
    }
    fn facet_focus(rt:&Runtime<WindowState>)->Option<HitProof>{
        let l=&rt.state.owner_cell_ui.chooser_native;
        if l.held.is_some()||l.suppressed||l.draft.is_some()||l.retired_tail.blocked()||competing(rt){return None}
        let key=rt.presented_focus_key()?;
        let h=l.hits.get(key)?;
        let Target::Facet(target)=&h.marker.target else{return None};
        if let Some(p)=l.facet_popup.as_ref(){
            if p.submitted()||p.closing()||key!=p.focus_key()||target!=&p.focused_target(){return None}
        }else if !matches!(target,facet_popup::Target::Open{..}){return None}
        let e=rt.elements().into_iter().find(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key)&&e.path==h.path&&same_aperture(e.visible,e.rect))?;
        if !e.focusable{return None}
        let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];current(rt,&h.marker,p)
    }
    /// Return Some(needs synchronous frame) only for genuinely handled
    /// facet-local native input. Never sets scalar B1 admission or routes
    /// stock semantic presses. Native START is not an editor here.
    pub(in crate::gui) fn facet_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{
        let kind=e.input.kind;
        if !matches!(kind,7..=11){return None}
        let open=rt.state.owner_cell_ui.chooser_native.facet_popup.is_some();
        let held=rt.state.owner_cell_ui.chooser_native.facet_key.is_some();
        if matches!(kind,9..=11){
            // A represented Space may have one ordinary WM_CHAR before Up.
            // Never deliver the local modal's text or IME to body or an edit.
            if open||held{
                let l=&mut rt.state.owner_cell_ui.chooser_native;
                let exact=l.facet_key.as_mut().is_some_and(|k|{
                    let valid=kind==9&&e.origin==4&&e.input.code==0&&e.input.modifiers==0&&text==" "&&k.name=="Space"&&
                        !k.space_char_seen&&e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag;
                    if valid{k.space_char_seen=true;k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid
                });
                if !exact{l.facet_key=None}
                return Some(false)
            }
            return None
        }
        let focus=facet_focus(rt);
        let name=calendar_key_name(e,text);
        if kind==7{
            let allowed=if open{name.is_some()}else{name.as_deref().is_some_and(|v|matches!(v,"Enter"|"Space"))};
            if !open&&!held&&(!allowed||focus.is_none()){return None}
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            if e.input.modifiers&16!=0{
                // Repeat does not mint a second local or source action, and
                // may retain only the same original physical key proof.
                let valid=l.facet_key.as_mut().is_some_and(|k|{
                    let valid=name.as_ref()==Some(&k.name)&&e.input.code==k.code&&e.input.modifiers&!16==k.mods&&
                        e.native_sequence>k.sequence&&e.native_time_ms>=k.time&&tag>k.tag&&focus.as_ref().is_some_and(|(h,w,g)|
                            h==&k.proof.0&&w.lease==k.proof.1.lease&&w.pair==k.proof.1.pair&&*g==k.proof.2);
                    if valid{k.sequence=e.native_sequence;k.time=e.native_time_ms;k.tag=tag}valid
                });
                if !valid{l.facet_key=None}
                return Some(false)
            }
            if l.facet_key.take().is_some(){return Some(false)} // competing key never borrows old Up
            if let (Some(proof),Some(name))=(focus,name.filter(|_|allowed&&tag!=0)){
                l.facet_key=Some(CalendarKeyHold{proof,name,code:e.input.code,mods:e.input.modifiers,
                    sequence:e.native_sequence,time:e.native_time_ms,tag,arrived:Instant::now(),space_char_seen:false});
            }
            return Some(false)
        }
        let Some(k)=rt.state.owner_cell_ui.chooser_native.facet_key.take()else{return open.then_some(false)};
        let Some((hit,w,g))=focus else{return Some(false)};
        if name.as_ref()!=Some(&k.name)||e.input.code!=k.code||e.input.modifiers!=k.mods||tag<=k.tag||
            e.native_sequence<=k.sequence||e.native_time_ms<k.time||
            !Instant::now().checked_duration_since(k.arrived).is_some_and(|v|v<Duration::from_secs(2))||
            hit!=k.proof.0||w.lease!=k.proof.1.lease||w.pair!=k.proof.1.pair||g!=k.proof.2{return Some(false)}
        let Target::Facet(target)=hit.marker.target else{return Some(false)};
        if !open{
            return Some(facet_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false))
        }
        if k.name=="Escape"{
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            if l.request_facet_close(){rt.invalidate();}return Some(true)
        }
        if matches!(k.name.as_str(),"Enter"|"Space"){
            facet_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,k.arrived,false);
            // Source offer must not force a frame that replaces the exact
            // Drawn proof before owner claims. Local navigation does need it.
            return Some(!rt.state.owner_cell_ui.chooser_native.facet().is_some_and(|p|p.submitted()))
        }
        let Some(header)=render(&rt.state,&hit.marker.scope,w.pair).cloned()else{return Some(false)};
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        let Some(p)=l.facet_popup.as_mut()else{return Some(false)};
        if !p.navigate(&k.name,k.mods&1!=0,&header){return Some(false)}
        let key=p.focus_key();l.facet_release=None;rt.update(|_,tx|tx.focus(key,true));rt.invalidate();Some(true)
    }
    fn focus_identity(rt:&Runtime<WindowState>,scope:&Scope,pair:PairStamp,column:&str,key:&str)->Option<inline_filter::Identity>{
        let l=&rt.state.owner_cell_ui.chooser_native;let hit=l.hits.get(key)?;
        let target=Target::Focus{column:column.into(),field:key.into()};
        if hit.marker.scope!=*scope||hit.marker.pair!=pair||hit.marker.target!=target||
            render(&rt.state,scope,pair).is_none_or(|h|!target.valid(&h.header)){return None}
        let p=[hit.rect[0]+hit.rect[2]*0.5,hit.rect[1]+hit.rect[3]*0.5];
        let (_,w,_)=current(rt,&hit.marker,p)?;
        Some(inline_filter::Identity{scope:scope.clone(),pair,column:column.into(),key:key.into(),lease:w.lease,rect:hit.rect})
    }
    fn activate_draft(rt:&mut Runtime<WindowState>,scope:&Scope,w:Drawn,column:&str,key:&str,tag:u64,sequence:u64,time:u64,cycle:bool)->bool{
        let Some(id)=focus_identity(rt,scope,w.pair,column,key)else{
            if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}return false
        };
        let Some(h)=render(&rt.state,scope,w.pair).map(|r|r.header.clone())else{return false};
        let Some(p)=manual_editable(&h,column)else{return false};
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        l.cancel_scalar_focus();
        if l.draft.as_ref().is_none_or(|d|!d.same(&id)){
            l.cancel_draft();if l.retired_tail.blocked(){return false}
            l.draft=inline_filter::Draft::new(id,p,tag);
            // A first operator click selects the displayed successor of the
            // initially visible operator; it still does not submit anything.
            if cycle{if let Some(d)=l.draft.as_mut(){d.cycle(&h)}}
        }else if let Some(d)=l.draft.as_mut(){
            if d.admit(tag)&&cycle{d.cycle(&h)}
        }
        if l.draft.is_none(){return false}
        l.focus_release=l.draft.as_ref().filter(|d|d.release_safe()).map(|d|
            FocusRelease{id:d.id.clone(),sequence,time,tag,arrived:Instant::now()});
        let focus_frame=l.focus_release.is_some();
        rt.update(|_,tx|tx.focus(key.to_owned(),true));rt.invalidate();
        focus_frame
    }
    fn focused(rt:&Runtime<WindowState>,d:&inline_filter::Draft,require_text:bool)->bool{
        rt.presented_focus_key()==Some(d.id.key.as_str())&&rt.core().focused_input().is_some_and(|i|
            i.edit.model_id()==d.edit.model_id()&&(!require_text||i.edit.text==d.edit.text&&
                i.edit.anchor==d.edit.anchor&&i.edit.focus==d.edit.focus))&&
            focus_identity(rt,&d.id.scope,d.id.pair,&d.id.column,&d.id.key).is_some_and(|id|d.same(&id))
    }
    pub(in crate::gui) fn filter_start_current(rt:&Runtime<WindowState>)->bool{
        let l=&rt.state.owner_cell_ui.chooser_native;
        !l.retired_tail.blocked()&&l.draft.as_ref().is_some_and(|d|d.can_start_ime()&&focused(rt,d,true))
    }
    pub(in crate::gui) fn filter_reject_start(rt:&mut Runtime<WindowState>)->bool{
        let changed=rt.state.owner_cell_ui.chooser_native.reject_start();
        if changed{rt.invalidate();}
        changed
    }
    /// Positive ordinary focus replacement proof only, never a B1 event
    /// or an ordinary business/mutation assertion. Requires actual rendered
    /// editable stock input, no live or suppressed B1 route, exact key/model
    /// and fully visible presented rect; the dispatcher compares before/after.
    pub(in crate::gui) fn filter_ordinary_focus(rt:&Runtime<WindowState>)->Option<OrdinaryBoundaryFocus>{
        let l=&rt.state.owner_cell_ui.chooser_native;
        if l.draft.is_some()||l.retired_tail.blocked()||l.focus_release.is_some()||l.date_popup.is_some()||l.calendar_key.is_some()||l.facet_popup.is_some()||l.facet_key.is_some()||l.paged_popup.is_some()||l.paged_key.is_some()||
            l.held.is_some()||l.suppressed||competing(rt){return None}
        let key=rt.presented_focus_key()?;
        if l.hits.get(key).is_some_and(|h|matches!(&h.marker.target,Target::Focus{..})){return None}
        let elements=rt.elements();let mut found=elements.iter().filter(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key));
        let e=found.next()?;
        if found.next().is_some()||e.disabled||e.inert||e.layer_opacity<=0.||!same_aperture(e.visible,e.rect)||
            e.rect[2]<=0.||e.rect[3]<=0.||e.test_id.as_deref().is_some_and(|k|k.starts_with(OWNER_CHROME_MARK))||
            !rt.presented(&e.path).is_some_and(|(r,o)|r==e.rect&&o>0.)||
            rt.core().focused_input_disabled()||rt.core().focused_input_read_only()||rt.ime_area().is_none(){return None}
        let model_id=rt.core().focused_input()?.edit.model_id();
        if model_id==0{return None}
        Some(OrdinaryBoundaryFocus{key:key.into(),path:e.path.clone(),model_id,rect:e.rect,scope:rt.state.owner_cell_ui.native_scope()})
    }
    pub(in crate::gui) fn filter_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<FilterInputResult>{
        // Atomic result separates actual positive B1 event admission from
        // the complete old handled/native-fallback decision.
        let kind=e.input.kind;
        if !matches!(kind,7..=11|15){return None}
        let retained=rt.state.owner_cell_ui.chooser_native.scalar_focus.as_ref().is_some_and(|c|c.retained_native(rt));
        if rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus(){
            rt.invalidate();
            // A real focus change can precede the next Drawn. Cancel our
            // stale placeholder without stealing input for the new focus;
            // preserve the original ordinary/tail dispatch below. Tab on
            // our exact waiting field also retains ordinary navigation.
            if retained{return Some(FilterInputResult::consumed(kind!=15&&!(kind==7&&text=="Tab"&&e.input.modifiers&14==0)))}
        }
        {
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            l.focus_release=None;
            if l.retired_tail.consumes(kind,e.input.code,e.origin,text){return Some(FilterInputResult::consumed(true))}
        }
        let Some(d)=rt.state.owner_cell_ui.chooser_native.draft.as_ref()else{
            if kind==15{return Some(FilterInputResult::consumed(false))}
            let old=rt.presented_focus_key().is_some_and(|k|rt.state.owner_cell_ui.chooser_native.hits.get(k)
                .is_some_and(|h|matches!(&h.marker.target,Target::Focus{..})));
            return old.then_some(FilterInputResult::consumed(true))
        };
        if !focused(rt,d,kind==15){
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return Some(FilterInputResult::consumed(kind!=15))
        }
        if kind==7&&matches!(text,"Escape"|"Tab")&&e.input.modifiers&15==0{
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            let admission=e.input.modifiers&16==0&&l.draft.as_mut().is_some_and(|d|d.fresh_cancel_boundary()&&d.admit(tag));
            l.cancel_draft();rt.invalidate();
            return Some(FilterInputResult{handled:text!="Tab",admitted:admission})
        }
        let Some(h)=render(&rt.state,&d.id.scope,d.id.pair).map(|r|r.header.clone())else{
            rt.state.owner_cell_ui.chooser_native.cancel_draft();return Some(FilterInputResult::consumed(kind!=15))
        };
        let Some(d)=rt.state.owner_cell_ui.chooser_native.draft.as_mut()else{return Some(FilterInputResult::consumed(kind!=15))};
        let mut fallback=false;let mut admitted=false;
        if d.admit(tag){
            let now=Instant::now();let code=e.input.code;let mods=e.input.modifiers;
            match kind{
                7 if e.origin==3=>{
                    let (accepted,positive)=d.key_down_receipt(&h,code,text,mods,now);admitted=positive;
                    let printable=if code==0{(text=="Space"||text.chars().count()==1)&&mods&8==0&&(mods&2==0||mods&4!=0)}
                        else{matches!((code>>17)&3,1|3)};
                    fallback=accepted&&printable;
                },
                8 if e.origin==3=>admitted=d.key_up(&h,code,text,mods,now),
                9..=11=>admitted=d.ime(&h,kind,e.origin,text,code,now),
                15 if e.origin==5=>admitted=d.ime_start(),
                _=>{},
            }
        }
        if kind==15&&!admitted{filter_reject_start(rt);}
        rt.invalidate();
        Some(FilterInputResult{handled:if kind==15{admitted}else{!fallback},admitted})
    }
    #[cfg(target_pointer_width="64")]fn submit_body_first_due(rt:&mut Runtime<WindowState>){
        let now=Instant::now();
        if rt.state.owner_cell_ui.chooser_native.body_first.as_ref().is_none_or(|f|now<f.due){return}
        let Some(f)=rt.state.owner_cell_ui.chooser_native.body_first.take()else{return};
        if !f.capture||competing(rt)||rt.state.owner_cell_ui.chooser_native.suppressed||
            now.checked_duration_since(f.arrival).is_none_or(|d|d>=Duration::from_secs(2)){return}
        let proof=current(rt,&f.proof.0.marker,f.point);if !f.matches(proof.as_ref(),f.point){return}
        let Some((hit,w,_))=proof else{return};
        let Some(a@(crate::owner_header::body::BodyAction::Select{..}|crate::owner_header::body::BodyAction::Press{..}))=hit.body_action else{return};
        // Earned on first actual complete native pair and now due on a
        // new actual Drawn. No source call on capture/hover/deadline itself;
        // one exact owner callback, no replay.
        let scope=hit.marker.scope;let origin=rt.state.snapshot.stamp;let client=rt.state.client.clone();
        let _=client.deliver_body_action(scope,origin,w,a,f.arrival);
    }
    fn scalar_focus_seed(rt:&Runtime<WindowState>,d:&inline_filter::Draft,h:&crate::owner_header::Header)->Option<ScalarFocusSeed>{
        let p=manual_editable(h,&d.id.column)?;
        if !focused(rt,d,true)||d.spent_tag()==0{return None}
        let suffix=format!("-b1-filter-{}",stable_suffix(&d.id.column));let root=d.id.key.strip_suffix(&suffix)?.to_owned();
        let path=rt.state.owner_cell_ui.chooser_native.hits.get(&d.id.key)?.path.clone();
        let elements=rt.elements();let (root_rect,root_path)=scalar_complete_rect(rt,&elements,&root)?;
        let viewport=format!("{root}-viewport");let (viewport_rect,viewport_path)=scalar_complete_rect(rt,&elements,&viewport)?;
        let scroll=rt.scroll_offset_f64(&viewport)?;
        Some(ScalarFocusSeed{id:d.id.clone(),path,root,root_path,root_rect,viewport_path,viewport_rect,scroll,focus_gen:rt.core().focus_gen(),spent_tag:d.spent_tag(),
            old_clear:p.can_clear()&&p.paged_values.is_none(),theme:rt.state.theme.mode(),dark:std::ptr::eq(rt.state.theme.palette(),crate::theme::palette(true)),scale:rt.core().env.scale})
    }
    fn continue_scalar_focus_after_drawn(rt:&mut Runtime<WindowState>)->bool{
        use crate::owner_header::ScalarFocusProgress::*;
        let l=&rt.state.owner_cell_ui.chooser_native;let Some(c)=l.scalar_focus.as_ref()else{return false};
        if c.expired()||!c.retained_native(rt)||!c.geometry_current(rt)||scalar_other_chrome(rt)||l.draft.is_some(){
            rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus();rt.invalidate();return false
        }
        // Check every actual intervening Drawn, even before Claim/ACK.
        // A temporarily covered or clipped field cannot regain continuity
        // merely because the obstruction disappears before the final ACK.
        let Some(r)=c.field_visual(rt,c.pair)else{rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus();rt.invalidate();return false};
        let Some(w)=l.drawn.filter(|w|w.pair==c.pair&&w.lease==c.lease)else{return false};
        let pair=match rt.state.client.owner_scalar_focus_progress(c.receipt.clone(),Some(w)){
            Ok(Acknowledged(pair)) if pair==c.pair=>pair,
            // No local edit authority from a pending/denied receipt. The
            // snapshot reconcile/one-shot expiry decides terminal cleanup.
            _=>return false
        };
        let Some(id)=focus_identity(rt,&c.seed.id.scope,pair,&c.seed.id.column,&c.seed.id.key).filter(|id|id.rect==r&&id.lease==c.lease)else{
            rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus();rt.invalidate();return false
        };
        let Some(p)=render(&rt.state,&id.scope,pair).and_then(|h|manual_editable(&h.header,&id.column))else{
            rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus();rt.invalidate();return false
        };
        let Some(d)=inline_filter::Draft::continued(id,p,c.seed.spent_tag)else{
            rt.state.owner_cell_ui.chooser_native.cancel_scalar_focus();rt.invalidate();return false
        };
        // Same actual local key/generation already focused. Do not request a
        // focus transfer: a new TextEdit binds on the next real Drawn.
        let l=&mut rt.state.owner_cell_ui.chooser_native;let c=l.scalar_focus.take().expect("exact local continuation");
        l.scalar_focus_cancelled=Some(c.receipt);l.draft=Some(d);rt.invalidate();
        // This draft was installed after the completed paint. Schedule its
        // binding paint once. Only that later real Drawn can admit more text.
        rt.state.client.request_scalar_binding_frame();
        true
    }
    fn submit_after_drawn(rt:&mut Runtime<WindowState>){
        let Some(d)=rt.state.owner_cell_ui.chooser_native.draft.as_ref()else{return};
        if !focused(rt,d,true){
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return
        }
        let Some(h)=render(&rt.state,&d.id.scope,d.id.pair).map(|r|r.header.clone())else{
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return
        };
        let other=competing(rt);let now=Instant::now();
        let (w,action,scope)={
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            if other||l.held.is_some()||l.suppressed{if let Some(d)=l.draft.as_mut(){d.cancel_pending();}return}
            let Some(w)=l.drawn else{return};let Some(d)=l.draft.as_mut()else{return};
            let Some(action)=d.take_due(&h,now)else{return};(w,action,d.id.scope.clone())
        };
        // One expensive exact local geometry proof only on actual due offer,
        // not every ordinary editing frame. The spent old draft cannot replay.
        let seed=rt.state.owner_cell_ui.chooser_native.draft.as_ref().and_then(|d|scalar_focus_seed(rt,d,&h));
        // Spend once before foreign delivery, regardless of error. No owner
        // result is inferred, no retry after callback/claim/transport failure.
        rt.state.owner_cell_ui.chooser_native.cancel_draft();
        if let Some(seed)=seed{
            if let Ok(receipt)=rt.state.client.owner_scalar_filter_offer(scope,rt.state.snapshot.stamp,w,action,now){
                // No authority from the stored offer. Even reentrant actual
                // delivery must leave the original local focus unchanged.
                let unchanged=rt.presented_focus_key()==Some(seed.id.key.as_str())&&rt.core().focus_gen()==seed.focus_gen;
                let marked=rt.state.client.owner_scalar_focus_progress(receipt.clone(),None).is_ok_and(|p|!matches!(p,crate::owner_header::ScalarFocusProgress::Denied));
                if unchanged&&marked{
                    let lease=seed.id.lease;let pair=seed.id.pair;
                    rt.state.owner_cell_ui.chooser_native.scalar_focus=Some(ScalarFocusContinuation{seed,receipt,pair,lease,until:now+Duration::from_secs(5),expiry_scheduled:false});
                }else{let _=rt.state.client.owner_scalar_focus_cancel(receipt);}
            }
        }else{let _=rt.state.client.owner_header_offer(scope,rt.state.snapshot.stamp,w,action,now);}
        rt.invalidate();
    }
    pub(in crate::gui) fn poll_filter(s:&mut WindowState,tx:&mut Tx)->bool{
        let facet_changed=poll_facet(s,tx);let paged_changed=poll_paged(s,tx);
        let l=&mut s.owner_cell_ui.chooser_native;
        let expired=l.scalar_focus.as_ref().is_some_and(|c|c.expired());
        if expired{l.cancel_scalar_focus();}
        if let Some(c)=l.scalar_focus.as_mut().filter(|c|!c.expiry_scheduled){
            c.expiry_scheduled=true;tx.wake_after(c.until.saturating_duration_since(Instant::now()));
        }
        if let Some(receipt)=l.scalar_focus_cancelled.take(){let _=s.client.owner_scalar_focus_cancel(receipt);}
        #[cfg(target_pointer_width="64")]let body_due=s.owner_cell_ui.chooser_native.body_first.as_mut().is_some_and(|f|{
            let now=Instant::now();if now<f.due{tx.wake_after(f.due.saturating_duration_since(now));return false}
            if f.woken{return false}f.woken=true;true
        });
        #[cfg(not(target_pointer_width="64"))]let body_due=false;
        s.owner_cell_ui.chooser_native.draft.as_mut().is_some_and(|d|d.wake_due(Instant::now(),tx))||facet_changed||paged_changed||body_due||expired
    }
    pub(in crate::gui) fn reconcile_filter(s:&mut WindowState,reset:bool){
        use crate::owner_header::ScalarFocusProgress::*;
        if let Some(c)=s.owner_cell_ui.chooser_native.scalar_focus.as_ref(){
            let progress=if reset||c.expired(){Denied}else{s.client.owner_scalar_focus_progress(c.receipt.clone(),None).unwrap_or(Denied)};
            let next=match progress{
                Pending(p)|Acknowledged(p)=>{
                    // Worker may have completed a later exact state while
                    // this actual snapshot was in flight. Never activate on
                    // the old pair; merely retain its passive focus placeholder
                    // until the exact authorized successor snapshot arrives.
                    let matches=|pair|render(s,&c.seed.id.scope,pair).is_some_and(|h|manual_editable(&h.header,&c.seed.id.column).is_some());
                    if matches(p){Some(p)}else if matches(c.pair){Some(c.pair)}else{None}
                },Denied=>None
            };
            if let Some(pair)=next{s.owner_cell_ui.chooser_native.scalar_focus.as_mut().unwrap().pair=pair;}
            else{s.owner_cell_ui.chooser_native.cancel_scalar_focus();}
        }
        let width_stale=s.owner_cell_ui.chooser_native.resize.as_ref().is_some_and(|r|render(s,&r.proof.0.marker.scope,r.proof.1.pair).is_none());
        if reset||width_stale{s.owner_cell_ui.chooser_native.cancel_resize();}
        let release_stale=s.owner_cell_ui.chooser_native.header_source_release.as_ref().is_some_and(|r|
            render(s,r.permit.scope(),r.permit.drawn().pair).is_none());
        if reset||release_stale{s.owner_cell_ui.chooser_native.clear_header_source_release();}

        let stale=s.owner_cell_ui.chooser_native.draft.as_ref().is_some_and(|d|
            render(s,&d.id.scope,d.id.pair).is_none_or(|h|manual_editable(&h.header,&d.id.column).is_none()));
        if reset||stale{s.owner_cell_ui.chooser_native.cancel_draft();}
        let date_stale=s.owner_cell_ui.chooser_native.calendar().is_some_and(|p|render(s,&p.scope,p.pair).is_none_or(|h|!p.current(h)));
        if reset||date_stale{s.owner_cell_ui.chooser_native.dismiss_calendar();}
        let facet_stale=s.owner_cell_ui.chooser_native.facet().is_some_and(|p|
            render(s,&p.scope,p.pair).is_none_or(|h|!p.current(h)));
        if reset||facet_stale{s.owner_cell_ui.chooser_native.request_facet_close();}
        let paged_stale=s.owner_cell_ui.chooser_native.paged().is_some_and(|p|render(s,&p.scope,p.pair).is_none_or(|h|!p.current(h)));
        if reset||paged_stale{s.owner_cell_ui.chooser_native.request_paged_close();}
    }

    #[cfg(all(test,target_pointer_width="64"))]
    pub(in crate::gui) fn c2_test_retained_capability(client:crate::host::GuiClient,native:crate::host::NativeCellScope)->bool{
        use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
        use std::sync::atomic::{AtomicU64,Ordering};
        static FRAME:AtomicU64=AtomicU64::new(0);
        let _lock=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let snap=client.snapshot(None).unwrap().unwrap();let size=(snap.tree.w,snap.tree.h);
        let mut state=WindowState::with_theme(client,snap,None,crate::theme::WindowTheme::preview(false),false);
        state.owner_cell_ui.native(Some(native));
        let mut rt=rune::AppSpec::without_init("C2 actual root readiness",size,crate::gui::view::view)
            .with_state(state).headless_runtime(size,rune::Env::new(false,1.));
        attach_text(&mut rt.text.atlas);rt.window_focus(true);
        let (w,h)=(size.0.round()as u32,size.1.round()as u32);
        let mut ready=false;
        for _ in 0..3{
            rt.frame(1./60.);
            let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
            let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
            painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();
            let frame=FRAME.fetch_add(1,Ordering::Relaxed)+1;
            ready=c2_capability_after_drawn(&rt,frame);
        }
        ready
    }
    #[cfg(test)]
    mod tests{
        mod d1_primary_tests{include!("gui_owner_cell_d1_primary_tests.rs");}
        mod paged_submit_reproduction{include!("gui_owner_cell_paged_submit_reproduction.rs");}
        mod scalar_focus_continuation_tests{include!("gui_owner_cell_scalar_focus_continuation_tests.rs");}
        #[cfg(target_pointer_width="64")]mod c2_renderer_tests{include!("gui_owner_cell_c2_renderer_tests.rs");}
        #[cfg(target_pointer_width="64")]mod binding_wake_d2_tests{include!("gui_owner_cell_binding_wake_d2_tests.rs");}
        #[cfg(target_pointer_width="64")]mod scalar_band_d3_tests{include!("gui_owner_cell_scalar_band_d3_tests.rs");}
        use super::*;
        use crate::{owner_cell::NativeLease,owner_header::{Instance,HeaderStamp,BodyStamp},data_nav::owner::Version};
        fn proof(frame:u64)->HitProof{
            let pair=PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
                body:BodyStamp{version:Version{generation:1,revision:1},source_epoch:1,data_epoch:1}};
            let scope=Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:1,owner_incarnation:1,attachment:1,document_generation:1};
            let action=Action::SetColumnVisible{column:"u:1".into(),visible:false};
            let marker=ChooserMarker{scope,pair,target:Target::Action(action),key:"stable".into()};
            let hit=Hit{marker,path:"root/item".into(),rect:[0.,0.,20.,20.],body_action:None,body_double:None};
            let lease=NativeLease{session:1,attachment:1,scope_epoch:1,geometry_epoch:1,focus_epoch:1,
                thread:std::thread::current().id(),interactive:true};
            (hit,Drawn{lease,frame,pair},1)
        }
        #[test]
        fn same_visible_marker_fresh_frame_one_pointer_pair(){
            let mut l=Local::default();let at=Instant::now();let old=proof(1);let next=proof(2);
            l.reserve_down(Some(old),true,[10.,10.],[4.,4.],1,10,at);
            let h=l.held.as_mut().unwrap();h.motion([11.,11.],1,Some(&next));
            assert!(h.earns([11.,11.],1,1,1,0,2,11,at+Duration::from_millis(10),Some(&next)));
            let h=l.held.take().unwrap();
            assert!(!h.earns([11.,11.],1,1,1,0,1,11,at,Some(&next)));
        }
        #[test]
        fn duplicate_down_denied_double_and_away_back_do_not_retarget(){
            let at=Instant::now();let p=proof(1);
            for mode in 0..4{
                let mut l=Local::default();
                l.reserve_down(Some(p.clone()),mode!=0,[10.,10.],[4.,4.],1,10,at);
                match mode{
                    1=>l.reserve_down(None,true,[90.,90.],[4.,4.],2,11,at),
                    2=>l.held.as_mut().unwrap().motion([90.,90.],1,None),
                    3=>l.held.as_mut().unwrap().motion([10.,10.],0,Some(&p)),
                    _=>{},
                }
                let h=l.held.as_ref().unwrap();
                assert!(h.cancelled);
                assert_eq!(h.tag,1);
                assert!(!h.earns([10.,10.],1,1,1,0,3,12,at,Some(&p)));
            }
        }
        #[test]
        fn b1_filter_focus_pointer_pair_never_retargets_stale_column_or_sort(){
            let mut first=proof(1);
            first.0.marker.target=Target::Focus{column:"i:1".into(),field:"stable".into()};
            let mut same=first.clone();same.1.frame=2;
            let at=Instant::now();let mut local=Local::default();
            local.reserve_down(Some(first.clone()),true,[10.,10.],[4.,4.],1,10,at);
            let held=local.held.as_ref().unwrap();
            assert!(held.earns([10.,10.],1,1,1,0,2,11,at,Some(&same)));
            for target in [Target::Focus{column:"u:1".into(),field:"stable".into()},
                           Target::Operator{column:"i:1".into(),field:"stable".into()},
                           Target::Action(Action::SetSort{sort:vec![]})]{
                let mut changed=same.clone();changed.0.marker.target=target;
                assert!(!held.earns([10.,10.],1,1,1,0,2,11,at,Some(&changed)));
            }
            let mut changed=same.clone();changed.0.marker.scope.lease+=1;
            assert!(!held.earns([10.,10.],1,1,1,0,2,11,at,Some(&changed)));
        }
        #[test]
        fn c1t_shared_pointer_detail_intent_never_retargets_revision_or_operation(){
            use crate::owner_header::detail::DetailIntentKind;
            let f=crate::owner_header_tests::detail_tests::raster_fixture(4,true);
            let intent=f.catalogue().intent("i:1").unwrap();let mut first=proof(1);first.0.marker.target=Target::Detail(intent.clone());
            let mut same=first.clone();same.1.frame=2;let at=Instant::now();let mut local=Local::default();
            local.reserve_down(Some(first),true,[10.,10.],[4.,4.],1,10,at);
            let held=local.held.as_ref().unwrap();assert!(held.earns([10.,10.],1,1,1,0,2,11,at,Some(&same)));
            let mut changed=intent.clone();changed.relation.revision+=1;let mut rev=same.clone();rev.0.marker.target=Target::Detail(changed);
            assert!(!held.earns([10.,10.],1,1,1,0,2,11,at,Some(&rev)));
            let mut changed=intent.clone();changed.incarnation+=1;let mut reg=same.clone();reg.0.marker.target=Target::Detail(changed);
            assert!(!held.earns([10.,10.],1,1,1,0,2,11,at,Some(&reg)));
            let mut changed=intent;changed.kind=DetailIntentKind::Expand;same.0.marker.target=Target::Detail(changed);
            assert!(!held.earns([10.,10.],1,1,1,0,2,11,at,Some(&same)));
        }
        #[test]
        fn b1_actual_paired_field_primary_focus_typed_commit_and_release(){
            use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
                data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
                owner_header::{BodyStamp,Header,HeaderColumn,HeaderStamp,Instance,PairStamp,Scope,FilterProfile,FilterProjection,FilterCommitted,
                    FilterPolicy,FilterOperator,FilterEditor,FilterValueKind,FilterEntry,FilterEmpty,FilterCriterion,FilterScalar,Receipt,Effect,ViewResult},
                owner_header_wire::{Request,ResultWire,PairRequest}};
            use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
            use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
            #[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
            extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
                unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
                    e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
            }
            fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,code:u32,text:&str)->crate::RuneEmbedInputV2{
                crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code,
                    x:p[0],y:p[1],dx:0.,dy:0.,text:if text.is_empty(){std::ptr::null()}else{text.as_ptr().cast()},text_len:text.len() as u32,reserved:0},attachment_generation:2,origin,
                    native_sequence:seq,native_time_ms:seq,pointer_id:if origin==1||kind==5{1}else{0},button:if matches!(kind,2|3){1}else{0},flags}
            }
            // Same actor boundary and validated native observation fields as
            // dispatch_v2. This retained CPU test does not claim the OS/FFI.
            fn boundary(rt:&mut Runtime<WindowState>,kind:u32){
                let ui=&mut rt.state.owner_cell_ui;
                ui.cancel_header_on_discrete(kind);
                if matches!(kind,2|5|7|9){ui.clear_window_receipts();ui.cancel_navigation();}
                let client=rt.state.client.clone();
                if matches!(kind,2|5|7|9){client.owner_cell_native_boundary(1,2,None).unwrap();}
                if matches!(kind,3|8){client.owner_cell_header_boundary(1,2).unwrap();}
            }
            fn raster(rt:&mut Runtime<WindowState>){
                rt.frame(1./60.);let scale=rt.core().env.scale;
                let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
                let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
                let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
                painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();
            }
            fn observe(rt:&mut Runtime<WindowState>,f:u64){
                assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"neutral frame unexpectedly changed body geometry");
                after_drawn(rt,f);
            }
            fn probe(rt:&Runtime<WindowState>)->String{
                let l=&rt.state.owner_cell_ui.chooser_native;
                let Some(d)=l.draft.as_ref()else{return "no draft".into()};
                let i=rt.core().focused_input();let actual=focus_identity(rt,&d.id.scope,d.id.pair,&d.id.column,&d.id.key);
                format!("presented={:?} wanted={} model={} actual_model={:?} text={:?} actual_text={:?} anchor/focus={:?} actual_marks={:?} expected_rect={:?} actual_identity={:?} drawn={:?}",
                    rt.presented_focus_key(),d.id.key,d.edit.model_id(),i.as_ref().map(|i|i.edit.model_id()),d.edit.text,
                    i.as_ref().map(|i|i.edit.text.as_str()),(d.edit.anchor,d.edit.focus),i.as_ref().map(|i|(i.edit.anchor,i.edit.focus)),
                    d.id.rect,actual,l.drawn)
            }
            let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
            for (release,sync,operator) in [(false,true,false),(true,true,false),(false,true,true),(false,false,false)]{
                let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
                let size=(480.,344.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
                    "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
                    "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
                tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
                let column=||Column{key:"u:1".into(),label:"Reference".into(),width:128.,editable:false};
                let row=||Row{key:"i:1".into(),cells:vec!["Alpha".into()]};
                let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
                    snapshot:owner::Snapshot{columns:vec![column()],rows:vec![row()],selection:Selection::Clear,sort:None}})).unwrap();
                host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
                let gui=host.open_embedded_gui().unwrap();let client=gui.client();
                let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
                client.owner_cell_native_scope(native).unwrap();let (raw,_)=host.owner_cell_read("Grid".into()).unwrap();
                assert!(raw.interactive&&raw.active.is_none()&&!raw.busy);
                let expected=BodyStamp::from(raw.stamp);let instance=Instance{root:"Grid".into(),path:vec![]};
                host.owner_header_exchange(Request::Register(instance.clone(),expected)).unwrap();
                let read=||{let ResultWire::Read(b)=host.owner_header_exchange(Request::Get(instance.clone())).unwrap()else{panic!("paired read")};
                    serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let scope:Scope=serde_json::from_value(read()["scope"].clone()).unwrap();
                let header=Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
                    columns:vec![HeaderColumn{key:"u:1".into(),caption:"Reference".into(),visible:true,mandatory:false,eligible:true,visibility:true,movable:false,sort:false,
                        filter_active:true,filter_summary:"contains Alpha".into(),width_dip:128.,resize:None,inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,
                            clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:FilterOperator::Contains,
                                values:vec![FilterScalar::Text{value:"Alpha".into()}]}},policy:Some(FilterPolicy{editor:FilterEditor::Text,
                                operators:vec![FilterOperator::Equal,FilterOperator::Contains],value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::Explicit,
                                delay_ms:0,empty_policy:FilterEmpty::Clear})})}],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:1,
                    allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral current result".into(),inline_filter_profile:Some(FilterProfile::B1)};
                host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header,
                    body:CellPatch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
                        snapshot:CellSnapshot{columns:vec![column()],rows:vec![row()],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
                let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
                let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::from_snapshot(client.clone(),snap,None);
                state.owner_cell_ui.native(Some(native));
                let mut app=rune::AppSpec::without_init("Neutral actual B1 field",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
                let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(false,1.5));attach_text(&mut rt.text.atlas);rt.window_focus(true);
                raster(&mut rt);observe(&mut rt,1);raster(&mut rt);observe(&mut rt,2);
                let suffix=if operator{"-b1-filter-753a31-operator"}else{"-b1-filter-753a31"};
                let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref().is_some_and(|k|k.ends_with(suffix))).expect("real visible B1 target");
                let key=e.key.unwrap();assert_eq!(e.rect,e.visible);let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                let l=&rt.state.owner_cell_ui.chooser_native;assert!(l.hits.contains_key(&key)&&l.drawn.is_some(),"actual field marker not admitted: {} hits, Drawn {:?}, picked {:?}",l.hits.len(),l.drawn,picked(&rt,p));
                assert_eq!(read()["enabled"],true);assert!(l.draft.is_none());
                boundary(&mut rt,2);
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&packet(2,1,1,p,0,0,""),"",1.5,1),Route::Handled));
                assert!(rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|!h.cancelled),"Down not reserved for exact marker");
                boundary(&mut rt,3);
                let up=crate::gui::data_nav::owner_cell::input(&mut rt,&packet(3,1,2,p,1,0,""),"",1.5,2);
                assert!(matches!(up,Route::FilterFocusFrame),"only genuine focus/operator Up requests the synchronous focused frame");
                let d=rt.state.owner_cell_ui.chooser_native.draft().expect("actual Up failed to create draft from physical pair");
                let expected_op=if operator{FilterOperator::Equal}else{FilterOperator::Contains};assert_eq!(d.operator,expected_op);
                let packed_x=0x8002_2d58; // represented VK_X, scan 0x2d, Text family
                if !sync{
                    // Previous dispatch behavior: ordinary handled Up merely
                    // posts a frame. An immediately arriving actual printable
                    // key must not borrow the old passive presentation.
                    assert!(!focused(&rt,d,true));
                    boundary(&mut rt,7);let result=filter_input(&mut rt,&packet(7,3,4,[0.,0.],0,packed_x,"x"),"x",4).unwrap();
                    assert!(result.handled&&!result.admitted);
                    assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none()&&events.0.lock().unwrap().is_empty());
                    host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();continue
                }
                // Same synchronous one-frame contract that dispatch_v2 now
                // uses for FilterFocusFrame, with actual CPU Drawn (not a
                // fake Session/GPU/Win32). No intervening posted frame.
                let mut frame=3;
                raster(&mut rt);let before=probe(&rt);observe(&mut rt,frame);
                assert!(rt.state.owner_cell_ui.chooser_native.draft().is_some(),"draft failed fresh actual Drawn: {before}");
                if release{
                    boundary(&mut rt,5);
                    let route=crate::gui::data_nav::owner_cell::input(&mut rt,&packet(5,2,3,[0.,0.],0,0,""),"",1.5,3);
                    assert!(matches!(route,Route::FilterFocusFrame),"exact redundant release must request its own fresh focused frame");
                    assert!(rt.state.owner_cell_ui.chooser_native.draft().is_some(),"owned release retired just-earned local focus");
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                }
                assert!(focused(&rt,rt.state.owner_cell_ui.chooser_native.draft().unwrap(),true),"actual focused input mismatch: {}",probe(&rt));
                assert!(events.0.lock().unwrap().is_empty());
                boundary(&mut rt,7);let r=filter_input(&mut rt,&packet(7,3,4,[0.,0.],0,packed_x,"x"),"x",4).unwrap();assert!(r.admitted&&!r.handled);
                boundary(&mut rt,9);let r=filter_input(&mut rt,&packet(9,4,5,[0.,0.],0,0,"x"),"x",5).unwrap();assert!(r.admitted&&r.handled);
                boundary(&mut rt,8);let r=filter_input(&mut rt,&packet(8,3,6,[0.,0.],0,packed_x,"x"),"x",6).unwrap();assert!(r.admitted&&r.handled);
                frame+=1;raster(&mut rt);let before=probe(&rt);observe(&mut rt,frame);
                let d=rt.state.owner_cell_ui.chooser_native.draft().unwrap_or_else(||panic!("typed draft failed Drawn: {before}"));
                assert_eq!(d.edit.text,"x");assert!(focused(&rt,d,true));assert!(events.0.lock().unwrap().is_empty());
                boundary(&mut rt,7);assert!(filter_input(&mut rt,&packet(7,3,7,[0.,0.],0,0,"Enter"),"Enter",7).unwrap().admitted);
                boundary(&mut rt,8);assert!(filter_input(&mut rt,&packet(8,3,8,[0.,0.],0,0,"Enter"),"Enter",8).unwrap().admitted);
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                let receipt:Receipt={let e=events.0.lock().unwrap();assert_eq!(e.len(),1);assert_eq!((&e[0].0[..],&e[0].1[..]),("Grid","table_header_offer"));serde_json::from_str(&e[0].2).unwrap()};
                assert_eq!(receipt.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:expected_op,values:vec![FilterScalar::Text{value:"x".into()}]}});
                assert_eq!(receipt.expected,pair);assert_eq!(receipt.scope,scope);assert!(rt.state.owner_cell_ui.chooser_native.draft().is_none());
                // Exact neutral no-effect owner decline/terminal ACK; no real source mutation.
                host.owner_header_exchange(Request::Decline(receipt.clone())).unwrap();host.owner_header_exchange(Request::Finish(receipt,Effect::Rejected,ViewResult::Current)).unwrap();
                assert_eq!(read()["actual"],installed["actual"]);host.owner_header_exchange(Request::RetireAt(scope,pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
            }
        }
        #[test]
        fn b2a_actual_calendar_popup_local_navigation_and_one_typed_owner_offer(){
            use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
                data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
                owner_header::{BodyStamp,Header,HeaderColumn,HeaderStamp,Instance,PairStamp,Scope,FilterProfile,FilterProjection,FilterCommitted,
                    DatePicker,FilterPolicy,FilterOperator,FilterEditor,FilterValueKind,FilterEntry,FilterEmpty,FilterCriterion,FilterScalar,Receipt,Effect,ViewResult},
                owner_header_wire::{Request,ResultWire,PairRequest}};
            use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
            use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
            #[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
            extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
                unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
                    e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
            }
            fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,code:u32,text:&str)->crate::RuneEmbedInputV2{
                crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code,
                    x:p[0],y:p[1],dx:0.,dy:0.,text:if text.is_empty(){std::ptr::null()}else{text.as_ptr().cast()},text_len:text.len() as u32,reserved:0},attachment_generation:2,origin,
                    native_sequence:seq,native_time_ms:seq,pointer_id:if origin==1||kind==5{1}else{0},button:if matches!(kind,2|3){1}else{0},flags}
            }
            // Same actor boundary and validated native observation fields as
            // dispatch_v2. This retained CPU test does not claim the OS/FFI.
            fn boundary(rt:&mut Runtime<WindowState>,kind:u32){
                let ui=&mut rt.state.owner_cell_ui;
                ui.cancel_header_on_discrete(kind);
                if matches!(kind,2|5|6|7|9){ui.clear_window_receipts();ui.cancel_navigation();}
                let client=rt.state.client.clone();
                if matches!(kind,2|5|6|7|9){client.owner_cell_native_boundary(1,2,None).unwrap();}
                if matches!(kind,3|8){client.owner_cell_header_boundary(1,2).unwrap();}
            }
            fn raster(rt:&mut Runtime<WindowState>)->Vec<u8>{
                rt.frame(1./60.);let scale=rt.core().env.scale;
                let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
                let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
                let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
                painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();pixels
            }
            fn observe(rt:&mut Runtime<WindowState>,f:u64){
                assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"neutral frame unexpectedly changed body geometry");
                after_drawn(rt,f);
            }
            let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
            for (width,dark,scale,release,cycle) in [(320.,false,1.,true,false),(480.,true,1.5,false,true),(720.,false,2.,false,false)]{
                let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
                let size=(width,420.);let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
                    "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
                    "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
                tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
                let column=||Column{key:"u:1".into(),label:"Start date".into(),width:184.,editable:false};
                let row=||Row{key:"i:1".into(),cells:vec!["2024-01-03".into()]};
                let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
                    snapshot:owner::Snapshot{columns:vec![column()],rows:vec![row()],selection:Selection::Clear,sort:None}})).unwrap();
                host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
                let gui=host.open_embedded_gui().unwrap();let client=gui.client();
                let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
                client.owner_cell_native_scope(native).unwrap();let (raw,_)=host.owner_cell_read("Grid".into()).unwrap();
                assert!(raw.interactive&&raw.active.is_none()&&!raw.busy);
                let expected=BodyStamp::from(raw.stamp);let instance=Instance{root:"Grid".into(),path:vec![]};
                host.owner_header_exchange(Request::Register(instance.clone(),expected)).unwrap();
                let read=||{let ResultWire::Read(b)=host.owner_header_exchange(Request::Get(instance.clone())).unwrap()else{panic!("paired read")};
                    serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let scope:Scope=serde_json::from_value(read()["scope"].clone()).unwrap();
                let mut header=Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
                    columns:vec![HeaderColumn{key:"u:1".into(),caption:"Start date".into(),visible:true,mandatory:false,eligible:true,visibility:true,movable:false,sort:true,
                        filter_active:true,filter_summary:"Equal 2024-01-03".into(),width_dip:184.,resize:Some(crate::owner_header::ColumnResize{min_width_dip:crate::owner_header::WidthDip::new(100.).unwrap(),max_width_dip:crate::owner_header::WidthDip::new(300.).unwrap(),pixel_ppi:None}),inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:Some(DatePicker{
                            locale:Some("ru-RU".into()),min:Some("2026-04-01".into()),max:Some("2026-07-31".into()),today:Some("2026-04-15".into()),show_today:true}),
                            clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),operator:FilterOperator::Equal,
                                values:vec![FilterScalar::Date{value:"2024-01-03".into()}]}},policy:Some(FilterPolicy{editor:FilterEditor::Date,
                                operators:vec![FilterOperator::Equal,FilterOperator::Less,FilterOperator::Greater],value_kinds:vec![FilterValueKind::Date],entry_mode:FilterEntry::OwnerDelayed,
                                delay_ms:200,empty_policy:FilterEmpty::Clear})})}],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:1,
                    allow_zero_visible:true,allow_multi_sort:false,owner_summary:"Neutral current result".into(),inline_filter_profile:Some(FilterProfile::B1)};
                host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header.clone(),
                    body:CellPatch::ReplaceData{expected:expected.version,source_epoch:expected.source_epoch,
                        snapshot:CellSnapshot{columns:vec![column()],rows:vec![row()],sort:None,active:None,presentation:None},caps:Some(Capabilities::default())}})).unwrap();
                let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
                let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(dark),false);
                state.owner_cell_ui.native(Some(native));
                let mut app=rune::AppSpec::without_init("Neutral actual B2a calendar",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
                let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(dark,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
                raster(&mut rt);observe(&mut rt,1);let closed=raster(&mut rt);observe(&mut rt,2);

                let mut seq=0;let mut frame=2;
                let grip=rt.state.owner_cell_ui.chooser_native.hits.values().find(|h|matches!(&h.marker.target,Target::ResizeGrip{column} if column=="u:1")).unwrap().rect;
                let grip_point=[grip[0]+grip[2]*0.5,grip[1]+grip[3]*0.5];
                let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
                let source_click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap();
                    assert_eq!(e.rect,e.visible);assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key));
                    let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    *seq+=1;let down=packet(2,1,*seq,p,0,0,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
                    *seq+=1;let up=packet(3,1,*seq,p,1,0,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
                };
                let source_release=|rt:&mut Runtime<WindowState>,seq:&mut u64,gap:bool|{
                    *seq+=if gap{2}else{1};let cancel=packet(5,2,*seq,[0.,0.],0,0,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&cancel).unwrap();
                    if !retained{let _=crate::gui::data_nav::owner_cell::input(rt,&cancel,"",scale,tag);}
                    retained
                };
                let click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key))
                        .unwrap_or_else(||panic!("missing rendered calendar control {key}"));
                    assert_eq!(e.rect,e.visible,"calendar control clipped: {key}");
                    let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key),"no actual Drawn target {key}");
                    *seq+=1;boundary(rt,2);assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(2,1,*seq,p,0,0,""),"",scale,*seq),Route::Handled));
                    *seq+=1;boundary(rt,3);crate::gui::data_nav::owner_cell::input(rt,&packet(3,1,*seq,p,1,0,""),"",scale,*seq)
                };
                let suffix=if cycle{"-b1-filter-753a31-operator"}else{"-b1-filter-753a31"};
                let key=rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with(suffix))).unwrap();
                if width==720.{
                    // Existing runtime Tab traversal supplies real presented focus;
                    // only actual native Space Down/Up can open the local calendar.
                    for _ in 0..8{
                        if rt.presented_focus_key()==Some(key.as_str()){break}
                        rt.key(rune::KeyEvent{key:rune::Key::Tab,mods:Default::default()});
                        frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    }
                    assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
                    seq+=1;boundary(&mut rt,7);assert_eq!(calendar_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0," ")," ",seq),Some(false));
                    seq+=1;boundary(&mut rt,9);assert_eq!(calendar_input(&mut rt,&packet(9,4,seq,[0.,0.],0,0," ")," ",seq),Some(false));
                    seq+=1;boundary(&mut rt,8);assert_eq!(calendar_input(&mut rt,&packet(8,3,seq,[0.,0.],0,0," ")," ",seq),Some(true));
                }else{assert!(matches!(click(&mut rt,&key,&mut seq),Route::FilterFocusFrame));}
                let calendar=rt.state.owner_cell_ui.chooser_native.calendar().expect("actual local popup");
                let mut pk=calendar.key();let mut token=calendar.token;
                assert_eq!(calendar.operator(),if cycle{FilterOperator::Less}else{FilterOperator::Equal});
                assert_eq!(read()["actual"],installed["actual"]);assert!(events.0.lock().unwrap().is_empty());
                frame+=1;let opened=raster(&mut rt);observe(&mut rt,frame);assert_ne!(closed,opened);
                if width==320.{
                    // Real presented date modal sits below the actual header grip.
                    // An outside captured click closes it, never starts resize or
                    // emits an owner mutation, then a new explicit field opens it.
                    let pane_rect=rt.presented(&pk).unwrap().0;assert!(!inside(pane_rect,grip_point));
                    seq+=1;let down=packet(2,1,seq,grip_point,0,0,"");let (tag,kept)=ingress.borrow_mut().packet(&mut rt,&down).unwrap();assert!(!kept);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&down,"",scale,tag),Route::Handled));
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().is_none()&&rt.state.owner_cell_ui.chooser_native.resize.is_none());
                    seq+=1;let up=packet(3,1,seq,grip_point,1,0,"");let (tag,kept)=ingress.borrow_mut().packet(&mut rt,&up).unwrap();assert!(!kept);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&up,"",scale,tag),Route::Handled));
                    assert!(!source_release(&mut rt,&mut seq,false));assert!(events.0.lock().unwrap().is_empty());assert_eq!(read()["actual"],installed["actual"]);
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(matches!(click(&mut rt,&key,&mut seq),Route::FilterFocusFrame));let next=rt.state.owner_cell_ui.chooser_native.calendar().unwrap();assert_ne!(next.token,token);pk=next.key();token=next.token;
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                }
                let pane=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(pk.as_str())).unwrap();
                assert_eq!(pane.rect,pane.visible);assert_eq!(pane.role,"group");
                assert!(pane.rect[2]>=245.&&pane.rect[0]>=0.&&pane.rect[0]+pane.rect[2]<=width+0.25&&pane.rect[1]+pane.rect[3]<=size.1+0.25);
                let mut prefix=format!("{pk}-picker");
                let april=format!("{prefix}-day-2026-04-15");
                let prev=format!("{prefix}-prev-month");
                assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&prev)); // before owner min
                assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&april)); // real Kit day, current scope
                assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&format!("{pk}-today")));
                // An old out-of-range committed date remains in the owner's exact paired readback.
                assert_eq!(read()["actual"],installed["actual"]);
                if release{
                    seq+=1;boundary(&mut rt,5);
                    let route=crate::gui::data_nav::owner_cell::input(&mut rt,&packet(5,2,seq,[0.,0.],0,0,""),"",scale,seq);
                    assert!(matches!(route,Route::FilterFocusFrame));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().token,token);
                }
                if width==320.{
                    // Exact native Escape dismisses local state and consumes only its matching Up.
                    let retired=date_calendar::Target::Day{token,revision:rt.state.owner_cell_ui.chooser_native.calendar().unwrap().revision(),month:(2026,4),value:"2026-04-15".parse().unwrap()};
                    seq+=1;boundary(&mut rt,7);assert_eq!(calendar_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"Escape"),"Escape",seq),Some(false));
                    seq+=1;boundary(&mut rt,8);assert_eq!(calendar_input(&mut rt,&packet(8,3,seq,[0.,0.],0,0,"Escape"),"Escape",seq),Some(true));
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().is_none());
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(matches!(click(&mut rt,&key,&mut seq),Route::FilterFocusFrame));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    let popup=rt.state.owner_cell_ui.chooser_native.calendar().unwrap();assert_ne!(popup.token,token);
                    assert!(!popup.token_match(&retired));pk=popup.key();token=popup.token;prefix=format!("{pk}-picker");
                }
                let popup=rt.state.owner_cell_ui.chooser_native.calendar().unwrap();
                let mut stale=render(&rt.state,&scope,pair).unwrap().clone();stale.pair.header.filters+=1;
                assert!(!popup.current(&stale));
                if cycle{
                    assert!(matches!(click(&mut rt,&format!("{pk}-operator"),&mut seq),Route::FilterFocusFrame));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().operator(),FilterOperator::Greater);
                }
                let popup=rt.state.owner_cell_ui.chooser_native.calendar().unwrap();
                assert_eq!(rt.presented_focus_key(),Some(popup.focus_key().as_str()));
                // Actual wheel is kind6. The local modal consumes the event,
                // leaves the real viewport's offset and source pair unchanged.
                let root=popup.root.clone();let viewport=format!("{root}-viewport");
                let offset=rt.scroll_offset_f64(&viewport);
                let p=[pane.rect[0]+20.,pane.rect[1]+20.];
                seq+=1;boundary(&mut rt,6);let mut wheel=packet(6,1,seq,p,0,0,"");wheel.input.dy=48.;
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&wheel,"",scale,seq),Route::Handled));
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                assert_eq!(rt.scroll_offset_f64(&viewport),offset);assert_eq!(read()["actual"],installed["actual"]);
                assert!(events.0.lock().unwrap().is_empty());
                let named=|rt:&mut Runtime<WindowState>,seq:&mut u64,name:&str,mods:u32,repeat:bool|{
                    *seq+=1;boundary(rt,7);let mut down=packet(7,3,*seq,[0.,0.],0,0,name);down.input.modifiers=mods;
                    assert_eq!(calendar_input(rt,&down,name,*seq),Some(false));
                    if repeat{
                        *seq+=1;boundary(rt,7);let mut r=packet(7,3,*seq,[0.,0.],0,0,name);r.input.modifiers=mods|16;
                        assert_eq!(calendar_input(rt,&r,name,*seq),Some(false));
                    }
                    *seq+=1;boundary(rt,8);let mut up=packet(8,3,*seq,[0.,0.],0,0,name);up.input.modifiers=mods;
                    calendar_input(rt,&up,name,*seq)
                };
                // Min-clamped focus begins April 1. ArrowRight plus a repeat
                // earns just one move on exact Up, no owner operation.
                assert_eq!(named(&mut rt,&mut seq,"ArrowRight",0,true),Some(true));
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                let focused=rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key();
                assert!(focused.ends_with("-day-2026-04-02"));assert_eq!(rt.presented_focus_key(),Some(focused.as_str()));
                assert_eq!(named(&mut rt,&mut seq,"ArrowDown",0,false),Some(true));
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                let focused=rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key();
                assert!(focused.ends_with("-day-2026-04-09"));assert_eq!(rt.presented_focus_key(),Some(focused.as_str()));
                if width==480.{
                    assert_eq!(named(&mut rt,&mut seq,"Home",0,false),Some(true));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key().ends_with("-day-2026-04-06"));
                    assert_eq!(named(&mut rt,&mut seq,"End",0,false),Some(true));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key().ends_with("-day-2026-04-12"));
                    assert_eq!(named(&mut rt,&mut seq,"ArrowLeft",0,false),Some(true));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(named(&mut rt,&mut seq,"ArrowLeft",0,false),Some(true));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(named(&mut rt,&mut seq,"ArrowLeft",0,false),Some(true));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key().ends_with("-day-2026-04-09"));
                    // Previous year is out of bounds; clamp to admitted min then return with a deliberate local week/day movement.
                    assert_eq!(named(&mut rt,&mut seq,"PageUp",1,false),Some(true));
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key().ends_with("-day-2026-04-01"));
                    assert_eq!(named(&mut rt,&mut seq,"ArrowDown",0,false),Some(true));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert_eq!(named(&mut rt,&mut seq,"ArrowRight",0,false),Some(true));frame+=1;raster(&mut rt);observe(&mut rt,frame);
                }
                // Wrong Up cannot borrow the currently focused Day's held Enter.
                seq+=1;boundary(&mut rt,7);assert_eq!(calendar_input(&mut rt,&packet(7,3,seq,[0.,0.],0,0,"Enter"),"Enter",seq),Some(false));
                seq+=1;boundary(&mut rt,8);assert_eq!(calendar_input(&mut rt,&packet(8,3,seq,[0.,0.],0,0,"Space"),"Space",seq),Some(false));
                assert!(events.0.lock().unwrap().is_empty());assert_eq!(read()["actual"],installed["actual"]);
                let old_target=date_calendar::Target::Day{token,revision:rt.state.owner_cell_ui.chooser_native.calendar().unwrap().revision(),month:(2026,4),value:"2026-04-15".parse().unwrap()};
                if cycle{assert_eq!(named(&mut rt,&mut seq,"PageDown",0,false),Some(true));}
                else{assert!(matches!(click(&mut rt,&format!("{prefix}-next-month"),&mut seq),Route::FilterFocusFrame));}
                frame+=1;raster(&mut rt);observe(&mut rt,frame);
                assert!(!rt.state.owner_cell_ui.chooser_native.calendar().unwrap().token_match(&old_target));
                assert!(events.0.lock().unwrap().is_empty());assert_eq!(read()["actual"],installed["actual"]);
                // A real currently Drawn day produces exactly one owner proposal using the existing typed route.
                let selected=if cycle{
                    let focused=rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key();
                    assert!(focused.ends_with("-day-2026-05-09"));assert_eq!(rt.presented_focus_key(),Some(focused.as_str()));
                    assert_eq!(named(&mut rt,&mut seq,"Enter",0,false),Some(true));"2026-05-09"
                }else if width==720.{
                    // Localized physical VK_SPACE with actual intermediate character.
                    let focused=rt.state.owner_cell_ui.chooser_native.calendar().unwrap().focus_key();assert!(focused.ends_with("-day-2026-05-09"));
                    let code=0x8002_3920;
                    seq+=1;boundary(&mut rt,7);assert_eq!(calendar_input(&mut rt,&packet(7,3,seq,[0.,0.],0,code," ")," ",seq),Some(false));
                    seq+=1;boundary(&mut rt,9);assert_eq!(calendar_input(&mut rt,&packet(9,4,seq,[0.,0.],0,0," ")," ",seq),Some(false));
                    seq+=1;boundary(&mut rt,8);assert_eq!(calendar_input(&mut rt,&packet(8,3,seq,[0.,0.],0,code," ")," ",seq),Some(true));"2026-05-09"
                }else{
                    let may=format!("{prefix}-day-2026-05-12");source_click(&mut rt,&may,&mut seq);"2026-05-12"
                };
                let receipt:Receipt={let e=events.0.lock().unwrap();assert_eq!(e.len(),1);
                    assert_eq!((&e[0].0[..],&e[0].1[..]),("Grid","table_header_offer"));serde_json::from_str(&e[0].2).unwrap()};
                assert_eq!(receipt.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:"u:1".into(),
                    operator:if cycle{FilterOperator::Greater}else{FilterOperator::Equal},values:vec![FilterScalar::Date{value:selected.into()}]}});
                assert_eq!(receipt.expected,pair);assert_eq!(receipt.scope,scope);
                assert!(rt.state.owner_cell_ui.chooser_native.calendar().is_none()&&rt.state.owner_cell_ui.chooser_native.draft().is_none());
                let final_pair=if width==320.{
                    // This is the exact production ingress boundary, using the
                    // validated native packet and actual worker callback. A
                    // permitted redundant own release precedes the posted owner
                    // Claim/Begin. No native HWND or OS mouse is claimed.
                    assert!(source_release(&mut rt,&mut seq,false));assert_eq!(read()["transaction"]["phase"],"offered");
                    host.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();
                    host.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
                    let Action::ApplyFilter{criterion,..}=receipt.action.clone()else{panic!("typed date apply")};
                    header.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
                    header.columns[0].filter_active=true;header.columns[0].filter_summary=format!("Equal {selected}");
                    header.source_total=0;header.stamp.filters+=1;
                    let empty=|prior:BodyStamp,sort:Option<owner::Sort>|CellPatch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,
                        snapshot:CellSnapshot{columns:vec![column()],rows:vec![],sort,active:None,presentation:None},caps:Some(Capabilities::default())};
                    host.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
                    host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:header.clone(),body:empty(pair.body,None)})).unwrap();
                    let post:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
                    host.owner_header_exchange(Request::Adopted(receipt.clone(),post)).unwrap();
                    host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                    host.owner_header_exchange(Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();
                    assert!(post.body.successor(pair.body));assert_eq!(post.header.filters,pair.header.filters+1);
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    assert!(rt.state.nav.tables["Grid"].source.rows.is_empty());
                    // Same existing integrated chooser sort marker, exact
                    // earned Up and one permitted release; one owner change.
                    let sort_key=rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with("-chooser-sort-753a31"))).unwrap();
                    source_click(&mut rt,&sort_key,&mut seq);
                    let r:Receipt={let e=events.0.lock().unwrap();assert_eq!(e.len(),2);assert_eq!(e[1].1,"table_header_offer");serde_json::from_str(&e[1].2).unwrap()};
                    let Action::SetSort{sort}=r.action.clone()else{panic!("chooser sort")};assert_eq!(sort.len(),1);assert!(!sort[0].descending);
                    assert!(source_release(&mut rt,&mut seq,false));assert_eq!(read()["transaction"]["phase"],"offered");
                    host.owner_header_exchange(Request::Claim(r.clone())).unwrap();host.owner_header_exchange(Request::Begin(r.clone())).unwrap();
                    header.sort=sort.clone();header.stamp.order+=1;
                    host.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
                    host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:header.clone(),
                        body:empty(post.body,Some(owner::Sort{key:sort[0].key.clone(),descending:sort[0].descending}))})).unwrap();
                    let sorted:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
                    host.owner_header_exchange(Request::Adopted(r.clone(),sorted)).unwrap();
                    host.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                    host.owner_header_exchange(Request::Finish(r,Effect::Committed,ViewResult::Published)).unwrap();
                    assert!(sorted.body.successor(post.body));assert_eq!(sorted.header.order,post.header.order+1);
                    frame+=1;raster(&mut rt);observe(&mut rt,frame);frame+=1;raster(&mut rt);observe(&mut rt,frame);
                    // An accepted monotone packet with a sequence gap is not
                    // the immediately matching own release. Default boundary
                    // retires the exact new Offer; no third owner Apply.
                    let sort_key=rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with("-chooser-sort-753a31"))).unwrap();
                    source_click(&mut rt,&sort_key,&mut seq);
                    let denied:Receipt={let e=events.0.lock().unwrap();assert_eq!(e.len(),3);serde_json::from_str(&e[2].2).unwrap()};
                    assert!(!source_release(&mut rt,&mut seq,true));assert_eq!(read()["transaction"]["phase"],"terminal");
                    assert_eq!(read()["transaction"]["effect"],"rejected");
                    assert!(host.owner_header_exchange(Request::Claim(denied.clone())).is_err());
                    host.owner_header_exchange(Request::Finish(denied.clone(),Effect::Rejected,ViewResult::Current)).unwrap();
                    host.owner_header_exchange(Request::Finish(denied,Effect::Rejected,ViewResult::Current)).unwrap();
                    assert_eq!(read()["actual"],serde_json::to_value(sorted).unwrap());sorted
                }else{
                    host.owner_header_exchange(Request::Decline(receipt.clone())).unwrap();
                    host.owner_header_exchange(Request::Finish(receipt,Effect::Rejected,ViewResult::Current)).unwrap();
                    assert_eq!(read()["actual"],installed["actual"]);pair
                };
                host.owner_header_exchange(Request::RetireAt(scope,final_pair)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
            }
        }
        #[test]
        fn paged_actual_native_popup_group_page_selection_one_owner_apply(){paged_actual_native_popup_impl(false)}
        #[test]
        fn finite_civil_actual_native_popup_all_current_one_owner_apply(){paged_actual_native_popup_impl(true)}
        fn paged_actual_native_popup_impl(finite:bool){
            use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
                data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
                owner_header::{BodyStamp,Header,Instance,PairStamp,Scope,FilterCommitted,Receipt,Effect,ViewResult},
                owner_header_wire::{Request,ResultWire,PairRequest}};
            use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
            use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
            use serde_json::json;
            #[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
            extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
                unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
                    e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
            }
            fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,text:&str)->crate::RuneEmbedInputV2{
                crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code:0,
                    x:p[0],y:p[1],dx:0.,dy:0.,text:if text.is_empty(){std::ptr::null()}else{text.as_ptr().cast()},text_len:text.len() as u32,reserved:0},
                    attachment_generation:2,origin,native_sequence:seq,native_time_ms:seq,pointer_id:if origin==1||kind==5{1}else{0},
                    button:if matches!(kind,2|3){1}else{0},flags}
            }
            fn boundary(rt:&mut Runtime<WindowState>,kind:u32){
                let ui=&mut rt.state.owner_cell_ui;ui.cancel_header_on_discrete(kind);
                if matches!(kind,2|5|6|7|9){ui.clear_window_receipts();ui.cancel_navigation();}
                let client=rt.state.client.clone();
                if matches!(kind,2|5|6|7|9){client.owner_cell_native_boundary(1,2,None).unwrap();}
                if matches!(kind,3|8){client.owner_cell_header_boundary(1,2).unwrap();}
            }
            fn raster(rt:&mut Runtime<WindowState>)->Vec<u8>{
                rt.frame(1./60.);let scale=rt.core().env.scale;
                let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
                let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
                let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
                painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();pixels
            }
            fn observe(rt:&mut Runtime<WindowState>,frame:&mut u64)->Vec<u8>{
                *frame+=1;let pixels=raster(rt);
                assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"neutral geometry");
                after_drawn(rt,*frame);pixels
            }
            fn event_at(e:&Events,n:usize,kind:&str)->String{
                let e=e.0.lock().unwrap();assert_eq!(e.len(),n+1);assert_eq!((&e[n].0[..],&e[n].1[..]),("Grid",kind));e[n].2.clone()
            }
            // Exact observed 120 DPI width-reconstruction ULP: different
            // stored widths, identical physical hit region, no epsilon.
            let raw:[f32;4]=[355.3375,84.,114.6625,24.];
            let reconstructed:[f32;4]=[355.3375,84.,114.662506,24.];
            assert_ne!(raw,reconstructed);assert!(same_aperture(raw,reconstructed));
            assert_eq!(raw[0]+raw[2],reconstructed[0]+reconstructed[2]);
            // Both earlier actual genuine top-edge crops must remain denied.
            assert!(!same_aperture([122.,107.,316.,24.],[122.,107.333336,316.,23.666664]));
            assert!(!same_aperture([188.,26.,24.,28.],[188.,26.4,24.,27.6]));
            assert!(!same_aperture([0.,0.,24.,24.],[0.,0.,23.999998,24.]));
            assert!(!same_aperture([0.,0.,0.,24.],[0.,0.,0.,24.]));
            assert!(!same_aperture([f32::NAN,0.,24.,24.],[f32::NAN,0.,24.,24.]));
            let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
            for (width,dark,scale) in [(320.,false,1.),(480.,true,1.25),(480.,false,1.5),(720.,true,1.75),(720.,false,2.)]{
                let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
                let size=(width,420.);let mut tree:crate::UiNode=serde_json::from_value(json!({
                    "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
                    "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
                tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
                let column=||Column{key:"i:1".into(),label:"Category".into(),width:184.,editable:false};
                let row=||Row{key:"i:1".into(),cells:vec!["Value 00".into()]};
                let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
                    snapshot:owner::Snapshot{columns:vec![column()],rows:vec![row()],selection:Selection::Clear,sort:None}})).unwrap();
                host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
                let gui=host.open_embedded_gui().unwrap();let client=gui.client();
                let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
                client.owner_cell_native_scope(native).unwrap();let (raw,_)=host.owner_cell_read("Grid".into()).unwrap();
                assert!(raw.interactive&&raw.active.is_none()&&!raw.busy);
                let expected=BodyStamp::from(raw.stamp);let instance=Instance{root:"Grid".into(),path:vec![]};
                host.owner_header_exchange(Request::Register(instance.clone(),expected)).unwrap();
                let read=||{let ResultWire::Read(b)=host.owner_header_exchange(Request::Get(instance.clone())).unwrap()else{panic!("paired read")};
                    serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let scope:Scope=serde_json::from_value(read()["scope"].clone()).unwrap();
                let mut header:Header=serde_json::from_value(json!({
                    "stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},
                    "columns":[{"key":"i:1","caption":"Category","visible":true,"mandatory":false,"eligible":true,"visibility":true,
                        "move":false,"sort":true,"filter_active":false,"filter_summary":"","width_dip":184,
                        "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},
                            "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","date"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                            "paged_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":37,"catalog_fingerprint":"a".repeat(64),"grouping":"civil_date_ymd",
                                "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":64,"value_kinds":["null","date"]}}}],
                    "visible_order":["i:1"],"sort":[],"presets":[],"source_total":1,"allow_zero_visible":true,"allow_multi_sort":false,
                    "owner_summary":"","inline_filter_profile":"b1"})).unwrap();
                if finite{
                    let mut fp=serde_json::to_value(header.columns[0].inline_filter.as_ref().unwrap()).unwrap();
                    fp["paged_values"]["grouping"]="civil_date_ymd_finite".into();fp["paged_values"]["allow_exclude"]=false.into();
                    fp["paged_values"]["finite_universe"]=json!([{"kind":"day","year":2025,"month":1,"day":1},
                        {"kind":"day","year":2026,"month":1,"day":1},{"kind":"day","year":2026,"month":2,"day":1}]);
                    header.columns[0].inline_filter=Some(serde_json::from_value(fp).unwrap());header.validate().unwrap();
                }
                let body=|prior:BodyStamp,empty:bool|CellPatch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,
                    snapshot:CellSnapshot{columns:vec![column()],rows:if empty{vec![]}else{vec![row()]},sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
                host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header.clone(),body:body(expected,false)})).unwrap();
                let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
                let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(dark),false);
                state.owner_cell_ui.native(Some(native));
                let mut app=rune::AppSpec::without_init("Neutral actual grouped paged",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
                let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(dark,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
                let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
                let source_click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap();
                    assert!(same_aperture(e.rect,e.visible),"source marker actual edges differ");assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key));
                    let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    *seq+=1;let down=packet(2,1,*seq,p,0,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
                    *seq+=1;let up=packet(3,1,*seq,p,1,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
                };
                let source_release=|rt:&mut Runtime<WindowState>,seq:&mut u64|{
                    *seq+=1;let cancel=packet(5,2,*seq,[0.,0.],0,"");
                    assert!(ingress.borrow_mut().packet(rt,&cancel).unwrap().1);
                };
                let click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing facet marker {key}"));
                    assert!(same_aperture(e.rect,e.visible),"clipped marker {key}: {:?} vs {:?}",e.rect,e.visible);let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key),"no current actual Drawn {key}");
                    *seq+=1;boundary(rt,2);assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(2,1,*seq,p,0,""),"",scale,*seq),Route::Handled));
                    *seq+=1;boundary(rt,3);crate::gui::data_nav::owner_cell::input(rt,&packet(3,1,*seq,p,1,""),"",scale,*seq)
                };
                let find=|rt:&Runtime<WindowState>,suffix:&str|rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with(suffix))).unwrap();
                let funnel=find(&rt,"-facet-funnel-693a31");let sort=find(&rt,"-chooser-sort-693a31");
                let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(sort.as_str())).unwrap();
                assert!(same_aperture(e.rect,e.visible),"complete actual sort marker at {scale}");
                let hf=&rt.state.owner_cell_ui.chooser_native.hits[&funnel];let hs=&rt.state.owner_cell_ui.chooser_native.hits[&sort];
                assert_eq!(hs.rect,e.rect);assert!(hs.rect[0]+hs.rect[2]<hf.rect[0]); // disjoint actual target interiors
                assert!(matches!(click(&mut rt,&funnel,&mut seq),Route::FilterFocusFrame));
                let token:serde_json::Value=serde_json::from_str(&event_at(&events,0,"table_paged_filter_choices_load")).unwrap();
                assert_eq!(token["catalogue"]["pair"],serde_json::to_value(pair).unwrap());
                let ask=|kind:&str,v:serde_json::Value|{
                    let mut f=v.as_object().unwrap().clone();f.insert("kind".into(),json!(kind));
                    host.owner_header_exchange(crate::owner_header_wire::parse(&serde_json::to_vec(&json!({"op":"paged_facet","paged_facet":f})).unwrap()).unwrap()).unwrap()
                };
                let state=||{let ResultWire::Read(b)=ask("state",json!({"scope":scope}))else{panic!("paged state")};
                    serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let deliver=|token:&serde_json::Value,nodes:serde_json::Value,next:Option<&str>,total:u64,rt:&mut Runtime<WindowState>,frame:&mut u64|{
                    ask("begin",json!({"token":token}));
                    ask("resolve",json!({"token":token,"page":{"nodes":nodes,"next_cursor":next,"complete":next.is_none(),"total":total}}));
                    let pubid=state()["publication"]["identity"].clone();
                    ask("adopt",json!({"publication":pubid}));
                    let terminal=state()["terminal"].clone();ask("ack",json!({"terminal":terminal}));
                    observe(rt,frame);observe(rt,frame);
                };
                let year=|year:u32|json!({"key":format!("year:{year}"),"selector":{"kind":"year","year":year},"caption":year.to_string(),"enabled":true,"whole_subtree":true,"row_count":null});
                deliver(&token,json!([year(2025),year(2026)]),None,2,&mut rt,&mut frame);
                let pk=rt.state.owner_cell_ui.chooser_native.paged().unwrap().key();
                let expand=format!("{pk}-expand-{}",stable_suffix("year:2026"));
                assert!(matches!(click(&mut rt,&expand,&mut seq),Route::FilterFocusFrame));
                let month_token:serde_json::Value=serde_json::from_str(&event_at(&events,1,"table_paged_filter_choices_load")).unwrap();
                assert_eq!(month_token["query"]["parent"],json!({"kind":"year","year":2026}));
                let month=|m:u32|json!({"key":format!("month:2026-{m:02}"),"selector":{"kind":"month","year":2026,"month":m},
                    "caption":format!("Month {m}"),"enabled":true,"whole_subtree":true,"row_count":null});
                deliver(&month_token,json!([month(1)]),Some("month-next"),2,&mut rt,&mut frame);
                let toggle=format!("{pk}-toggle-{}",stable_suffix("month:2026-01"));
                assert!(matches!(click(&mut rt,&toggle,&mut seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                assert_eq!(events.0.lock().unwrap().len(),2); // local check is not owner mutation
                assert!(matches!(click(&mut rt,&format!("{pk}-next"),&mut seq),Route::FilterFocusFrame));
                let next:serde_json::Value=serde_json::from_str(&event_at(&events,2,"table_paged_filter_choices_load")).unwrap();
                assert_eq!(next["cursor"],"month-next");
                deliver(&next,json!([month(2)]),None,2,&mut rt,&mut frame);
                assert!(matches!(click(&mut rt,&format!("{pk}-prev"),&mut seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                assert_eq!(events.0.lock().unwrap().len(),3); // cached page, same selection ledger
                assert!(matches!(click(&mut rt,&format!("{pk}-search-field"),&mut seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                let key=format!("{pk}-search-field");assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
                seq+=1;let down=packet(7,3,seq,[0.,0.],0,"x");let(tag,_)=ingress.borrow_mut().packet(&mut rt,&down).unwrap();
                assert_eq!(paged_input(&mut rt,&down,"x",tag),Some((false,false))); // ordinary key, no B1 admission
                seq+=1;let ch=packet(9,4,seq,[0.,0.],0,"x");let(tag,_)=ingress.borrow_mut().packet(&mut rt,&ch).unwrap();
                assert_eq!(paged_input(&mut rt,&ch,"x",tag),Some((true,true)));
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                seq+=1;let up=packet(8,3,seq,[0.,0.],0,"x");let(tag,_)=ingress.borrow_mut().packet(&mut rt,&up).unwrap();
                assert_eq!(paged_input(&mut rt,&up,"x",tag),Some((true,false)));
                assert_eq!(events.0.lock().unwrap().len(),3); // local text alone has no owner query/effect
                assert!(matches!(click(&mut rt,&format!("{pk}-search"),&mut seq),Route::FilterFocusFrame));
                let search:serde_json::Value=serde_json::from_str(&event_at(&events,3,"table_paged_filter_choices_load")).unwrap();
                assert_eq!(search["query"]["search"],"x");
                deliver(&search,json!([]),None,0,&mut rt,&mut frame);
                assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&format!("{pk}-apply")));
                let submit=if finite{format!("{pk}-all-current")}else{format!("{pk}-apply")};
                if finite{assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&submit));}
                source_click(&mut rt,&submit,&mut seq);source_release(&mut rt,&mut seq);
                let receipt:Receipt=serde_json::from_str(&event_at(&events,4,"table_header_offer")).unwrap();
                assert!(receipt.valid()&&receipt.facet_witness.is_none()&&receipt.paged_facet_witness.is_some());
                let payload=serde_json::to_value(&receipt).unwrap();
                if finite{
                    assert_eq!(payload["paged_facet_witness"]["intent"],"all_current");
                    assert_eq!(payload["paged_facet_witness"]["draft_revision"],1);
                    assert!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().is_empty());
                    assert_eq!(payload["action"]["criterion"]["paged_selection"]["mode"],"include");
                    assert_eq!(payload["action"]["criterion"]["paged_selection"]["rules"],json!([
                        {"selector":{"kind":"day","year":2025,"month":1,"day":1},"include":true},
                        {"selector":{"kind":"day","year":2026,"month":1,"day":1},"include":true},
                        {"selector":{"kind":"day","year":2026,"month":2,"day":1},"include":true}]));
                }else{
                    assert_eq!(payload["paged_facet_witness"]["gestures"].as_array().unwrap().len(),1);
                    assert_eq!(payload["paged_facet_witness"]["gestures"][0]["key"],"month:2026-01");
                    assert_eq!(payload["paged_facet_witness"]["gestures"][0]["desired"],false);
                }
                let Action::ApplyFilter{criterion,..}=receipt.action.clone()else{panic!("typed source filter")};
                host.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();
                host.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
                header.columns[0].filter_active=true;header.columns[0].filter_summary="Grouped owner selection".into();
                header.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
                header.stamp.filters+=1;header.source_total=if finite{1}else{0};
                host.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
                host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:header.clone(),body:body(pair.body,!finite)})).unwrap();
                let zero:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::Adopted(receipt.clone(),zero)).unwrap();
                host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                host.owner_header_exchange(Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                assert!(rt.state.owner_cell_ui.chooser_native.paged().is_none());
                assert_eq!(read()["header"]["source_total"],if finite{1}else{0});
                assert_eq!(events.0.lock().unwrap().len(),5);
                if finite{
                    host.owner_header_exchange(Request::RetireAt(scope,zero)).unwrap();
                    client.owner_cell_native_detach(1,2).unwrap();
                }
            }
        }
        #[test]
        fn b2b_actual_flat_facet_popup_virtual_rows_native_markers_apply_zero_and_clear(){
            use crate::{host::{RuneHost,NativeCellScope,WINDOW_TEST_LOCK},owner_cell::Capabilities,
                data_nav::{Column,Row,owner::{self,Selection}},owner_cell_wire::{Patch as CellPatch,Snapshot as CellSnapshot},
                owner_header::{BodyStamp,Header,Instance,PairStamp,Scope,FilterCommitted,Receipt,Effect,ViewResult,
                    facet::{FacetToken,FacetPublicationId,FacetTerminalIdentity,FacetIntent}},
                owner_header_wire::{Request,ResultWire,PairRequest}};
            use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
            use std::{ffi::{c_char,c_void,CStr},sync::Mutex,mem::size_of};
            use serde_json::json;
            #[derive(Default)]struct Events(Mutex<Vec<(String,String,String)>>);
            extern "C" fn callback(ctx:*mut c_void,node:*const c_char,kind:*const c_char,payload:*const c_char){
                unsafe{let e=&*(ctx as *const Events);let text=|p|CStr::from_ptr(p).to_string_lossy().into_owned();
                    e.0.lock().unwrap().push((text(node),text(kind),text(payload)));}
            }
            fn packet(kind:u32,origin:u32,seq:u64,p:[f32;2],flags:u32,text:&str)->crate::RuneEmbedInputV2{
                crate::RuneEmbedInputV2{input:crate::RuneEmbedInputV1{size:size_of::<crate::RuneEmbedInputV2>() as u32,kind,modifiers:0,code:0,
                    x:p[0],y:p[1],dx:0.,dy:0.,text:if text.is_empty(){std::ptr::null()}else{text.as_ptr().cast()},text_len:text.len() as u32,reserved:0},
                    attachment_generation:2,origin,native_sequence:seq,native_time_ms:seq,pointer_id:if origin==1||kind==5{1}else{0},
                    button:if matches!(kind,2|3){1}else{0},flags}
            }
            fn boundary(rt:&mut Runtime<WindowState>,kind:u32){
                let ui=&mut rt.state.owner_cell_ui;ui.cancel_header_on_discrete(kind);
                if matches!(kind,2|5|6|7|9){ui.clear_window_receipts();ui.cancel_navigation();}
                let client=rt.state.client.clone();
                if matches!(kind,2|5|6|7|9){client.owner_cell_native_boundary(1,2,None).unwrap();}
                if matches!(kind,3|8){client.owner_cell_header_boundary(1,2).unwrap();}
            }
            fn raster(rt:&mut Runtime<WindowState>)->Vec<u8>{
                rt.frame(1./60.);let scale=rt.core().env.scale;
                let w=(rt.state.snapshot.tree.w*scale).round()as u32;let h=(rt.state.snapshot.tree.h*scale).round()as u32;
                let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
                let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
                painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();pixels
            }
            fn observe(rt:&mut Runtime<WindowState>,frame:&mut u64)->Vec<u8>{
                *frame+=1;let pixels=raster(rt);
                assert!(!crate::gui::data_nav::owner_cell::after_drawn(rt),"neutral geometry");
                after_drawn(rt,*frame);pixels
            }
            fn event_at(e:&Events,n:usize,kind:&str)->String{
                let e=e.0.lock().unwrap();assert_eq!(e.len(),n+1);assert_eq!((&e[n].0[..],&e[n].1[..]),("Grid",kind));e[n].2.clone()
            }
            let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
            for (width,dark,scale) in [(320.,false,1.),(320.,true,1.),(480.,false,1.5),(480.,true,1.5),(720.,false,2.),(720.,true,2.)]{
                let mut events=Events::default();let host=RuneHost::start(Some(callback),(&mut events as *mut Events).cast()).unwrap();
                let size=(width,420.);let mut tree:crate::UiNode=serde_json::from_value(json!({
                    "kind":"form","name":"Root","w":size.0,"h":size.1,"fmx_layout":true,
                    "children":[{"kind":"table","name":"Grid","align":"client","x":0,"y":0,"w":size.0,"h":size.1,"data_nav":{"empty_view":true}}]})).unwrap();
                tree.prepare(&mut Default::default()).unwrap();host.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
                let column=||Column{key:"i:1".into(),label:"Category".into(),width:184.,editable:false};
                let row=||Row{key:"i:1".into(),cells:vec!["Value 00".into()]};
                let v=host.change_content(move|s|s.owner_table_patch("Grid",owner::Patch::Install{
                    snapshot:owner::Snapshot{columns:vec![column()],rows:vec![row()],selection:Selection::Clear,sort:None}})).unwrap();
                host.owner_cell_patch("Grid".into(),CellPatch::Enable{expected:v,source_epoch:7,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
                let gui=host.open_embedded_gui().unwrap();let client=gui.client();
                let native=NativeCellScope{session:1,attachment:2,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
                client.owner_cell_native_scope(native).unwrap();let (raw,_)=host.owner_cell_read("Grid".into()).unwrap();
                assert!(raw.interactive&&raw.active.is_none()&&!raw.busy);
                let expected=BodyStamp::from(raw.stamp);let instance=Instance{root:"Grid".into(),path:vec![]};
                host.owner_header_exchange(Request::Register(instance.clone(),expected)).unwrap();
                let read=||{let ResultWire::Read(b)=host.owner_header_exchange(Request::Get(instance.clone())).unwrap()else{panic!("paired read")};
                    serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let scope:Scope=serde_json::from_value(read()["scope"].clone()).unwrap();
                let mut header:Header=serde_json::from_value(json!({
                    "stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},
                    "columns":[{"key":"i:1","caption":"Category","visible":true,"mandatory":false,"eligible":true,"visibility":true,
                        "move":false,"sort":true,"filter_active":false,"filter_summary":"","width_dip":184,
                        "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},
                            "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                            "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"flat",
                                "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}}}],
                    "visible_order":["i:1"],"sort":[],"presets":[],"source_total":1,"allow_zero_visible":true,"allow_multi_sort":false,
                    "owner_summary":"","inline_filter_profile":"b1"})).unwrap();
                let body=|prior:BodyStamp,empty:bool|CellPatch::ReplaceData{expected:prior.version,source_epoch:prior.source_epoch,
                    snapshot:CellSnapshot{columns:vec![column()],rows:if empty{vec![]}else{vec![row()]},sort:None,active:None,presentation:None},caps:Some(Capabilities::default())};
                host.owner_header_exchange(Request::Pair(PairRequest::Install{scope:scope.clone(),expected,header:header.clone(),body:body(expected,false)})).unwrap();
                let installed=read();let pair:PairStamp=serde_json::from_value(installed["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::AdoptAt(serde_json::from_value(installed["publication"]["identity"].clone()).unwrap())).unwrap();
                let snap=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::with_theme(client.clone(),snap,None,crate::theme::WindowTheme::preview(dark),false);
                state.owner_cell_ui.native(Some(native));
                let mut app=rune::AppSpec::without_init("Neutral actual B2b facet",size,crate::gui::view::view);app.poll=Some(crate::gui::poll);
                let mut rt=app.with_state(state).headless_runtime(size,rune::Env::new(dark,scale));attach_text(&mut rt.text.atlas);rt.window_focus(true);
                let mut frame=0;let mut seq=0;observe(&mut rt,&mut frame);let closed=observe(&mut rt,&mut frame);
                let ingress=std::cell::RefCell::new(crate::gui::embedded::RetainedOwnerCellIngress::new(1,2));
                let source_click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap();
                    assert_eq!(e.rect,e.visible);assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key));
                    let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    *seq+=1;let down=packet(2,1,*seq,p,0,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&down).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&down,"",scale,tag),Route::Handled));
                    *seq+=1;let up=packet(3,1,*seq,p,1,"");
                    let (tag,retained)=ingress.borrow_mut().packet(rt,&up).unwrap();assert!(!retained);
                    assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&up,"",scale,tag),Route::Handled));
                };
                let source_release=|rt:&mut Runtime<WindowState>,seq:&mut u64|{
                    *seq+=1;let cancel=packet(5,2,*seq,[0.,0.],0,"");
                    assert!(ingress.borrow_mut().packet(rt,&cancel).unwrap().1);
                };
                let click=|rt:&mut Runtime<WindowState>,key:&str,seq:&mut u64|{
                    let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap_or_else(||panic!("missing facet marker {key}"));
                    assert_eq!(e.rect,e.visible,"clipped marker {key}");let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
                    assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(key),"no current actual Drawn {key}");
                    *seq+=1;boundary(rt,2);assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(2,1,*seq,p,0,""),"",scale,*seq),Route::Handled));
                    *seq+=1;boundary(rt,3);crate::gui::data_nav::owner_cell::input(rt,&packet(3,1,*seq,p,1,""),"",scale,*seq)
                };
                let find=|rt:&Runtime<WindowState>,suffix:&str|rt.elements().into_iter().find_map(|e|e.key.filter(|k|!e.exiting&&k.ends_with(suffix))).unwrap();
                let funnel=find(&rt,"-facet-funnel-693a31");let sort=find(&rt,"-chooser-sort-693a31");
                let hf=&rt.state.owner_cell_ui.chooser_native.hits[&funnel];let hs=&rt.state.owner_cell_ui.chooser_native.hits[&sort];
                assert!(hs.rect[0]+hs.rect[2]<=hf.rect[0]+0.25);
                assert!(matches!(click(&mut rt,&funnel,&mut seq),Route::FilterFocusFrame));
                let token:FacetToken=serde_json::from_str(&event_at(&events,0,"table_filter_choices_load")).unwrap();
                assert_eq!(token.pair,pair);assert_eq!(token.column,"i:1");
                let ask=|v:serde_json::Value|host.owner_header_exchange(crate::owner_header_wire::parse(&serde_json::to_vec(&json!({"op":"facet","facet":v})).unwrap()).unwrap());
                let facet_state=||{let ResultWire::Read(b)=ask(json!({"kind":"state","scope":scope})).unwrap()else{panic!("facet state")};serde_json::from_slice::<serde_json::Value>(&b).unwrap()};
                let pg=json!({"complete":true,"catalog_fingerprint":"a".repeat(64),"total":20,"nodes":(0..20).map(|i|json!({
                    "key":format!("u:{}",i+1),"selector":{"kind":"value","value":{"kind":"text","value":format!("Value {i:02}")}},
                    "caption":if i<2{"Same caption".into()}else{format!("Value {i:02}")},"enabled":i!=1,"row_count":if i==0{1}else{0}
                })).collect::<Vec<_>>()});
                let deliver=|token:&FacetToken,rt:&mut Runtime<WindowState>,frame:&mut u64|{
                    ask(json!({"kind":"begin","token":token})).unwrap();
                    ask(json!({"kind":"resolve","token":token,"page":pg})).unwrap();
                    let id:FacetPublicationId=serde_json::from_value(facet_state()["publication"]["identity"].clone()).unwrap();
                    ask(json!({"kind":"adopt","publication":id})).unwrap();
                    observe(rt,frame);observe(rt,frame);
                    let pk=rt.state.owner_cell_ui.chooser_native.facet().unwrap().key();
                    assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&format!("{pk}-value-753a31")));
                    let term:FacetTerminalIdentity=serde_json::from_value(facet_state()["terminal"].clone()).unwrap();
                    ask(json!({"kind":"ack","terminal":term})).unwrap();
                    observe(rt,frame);observe(rt,frame);
                    id
                };
                let first=deliver(&token,&mut rt,&mut frame);
                let first_key=rt.state.owner_cell_ui.chooser_native.facet().unwrap().key();
                let point_click=|rt:&mut Runtime<WindowState>,p:[f32;2],seq:&mut u64,passive:bool|{
                    *seq+=1;boundary(rt,2);assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(2,1,*seq,p,0,""),"",scale,*seq),Route::Handled));
                    *seq+=1;boundary(rt,3);assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(3,1,*seq,p,1,""),"",scale,*seq),Route::Handled));
                    if passive{
                        // Win owns the actual capture from a consumed Down and
                        // reports normal release as redundant kind5 after Up.
                        *seq+=1;boundary(rt,5);
                        assert!(matches!(crate::gui::data_nav::owner_cell::input(rt,&packet(5,2,*seq,[0.,0.],0,""),"",scale,*seq),Route::FilterFocusFrame));
                    }
                };
                let (pane_rect,_)=rt.presented(&first_key).unwrap();
                let (disabled_rect,_)=rt.presented(&format!("{first_key}-value-753a32")).unwrap();
                let disabled=[disabled_rect[0]+disabled_rect[2]*0.5,disabled_rect[1]+disabled_rect[3]*0.5];
                assert!(facet_aperture(&rt,&first_key,disabled,false));
                point_click(&mut rt,disabled,&mut seq,true);observe(&mut rt,&mut frame);
                let padding=[pane_rect[0]+2.,pane_rect[1]+2.];
                assert!(facet_aperture(&rt,&first_key,padding,false));
                point_click(&mut rt,padding,&mut seq,true);observe(&mut rt,&mut frame);
                assert_eq!(rt.state.owner_cell_ui.chooser_native.facet().unwrap().key(),first_key);
                assert_eq!(events.0.lock().unwrap().len(),1);
                if width==720.{
                    // At wide width the left sort label is geometrically
                    // outside the popup; modal dismissal must not sort.
                    let (r,_)=rt.presented(&sort).unwrap();let outside=[r[0]+r[2]*0.5,r[1]+r[3]*0.5];
                    assert!(!facet_aperture(&rt,&first_key,outside,false));point_click(&mut rt,outside,&mut seq,false);
                }else{assert!(matches!(click(&mut rt,&format!("{first_key}-cancel"),&mut seq),Route::FilterFocusFrame));}
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                assert!(rt.state.owner_cell_ui.chooser_native.facet().is_none());assert!(ask(json!({"kind":"page","publication":first})).is_err());
                assert!(facet_state()["publication"].is_null()&&facet_state()["terminal"].is_null());
                assert_eq!(facet_state()["last_ack"]["publication"],serde_json::to_value(first).unwrap());
                assert_eq!(read()["actual"],installed["actual"]);assert_eq!(events.0.lock().unwrap().len(),1);
                let funnel=find(&rt,"-facet-funnel-693a31");assert!(matches!(click(&mut rt,&funnel,&mut seq),Route::FilterFocusFrame));
                let token_retry:FacetToken=serde_json::from_str(&event_at(&events,1,"table_filter_choices_load")).unwrap();
                assert!(token_retry.nonce>token.nonce);let id=deliver(&token_retry,&mut rt,&mut frame);
                let opened=observe(&mut rt,&mut frame);assert_ne!(closed,opened);
                let popup=rt.state.owner_cell_ui.chooser_native.facet().unwrap();let pk=popup.key();let viewport=format!("{}-viewport",popup.root);
                let pane=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(pk.as_str())).unwrap();
                assert_eq!(pane.rect,pane.visible);assert!(pane.rect[2]<=360.25&&pane.rect[0]+pane.rect[2]<=width+0.25&&pane.rect[1]+pane.rect[3]<=size.1+0.25);
                let rowkey=format!("{pk}-value-753a31");let disabled=format!("{pk}-value-753a32");
                assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&rowkey));
                assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&disabled));
                assert!(rt.elements().iter().filter(|e|e.key.as_ref().is_some_and(|k|k.starts_with(&format!("{pk}-value-")))).count()<20);
                assert!(matches!(click(&mut rt,&rowkey,&mut seq),Route::FilterFocusFrame));observe(&mut rt,&mut frame);
                let offset=rt.scroll_offset_f64(&viewport);let list=rt.state.owner_cell_ui.chooser_native.facet().unwrap().list_key();
                let (r,_)=rt.presented(&list).unwrap();let p=[r[0]+10.,r[1]+10.];
                assert!(facet_aperture(&rt,&list,p,true));
                // Outside the list, the native wheel is still consumed but
                // neither viewport moves and the visible first row survives.
                let outside=[pane.rect[0]+2.,pane.rect[1]+2.];assert!(!facet_aperture(&rt,&list,outside,true));
                seq+=1;boundary(&mut rt,6);let mut wheel=packet(6,1,seq,outside,0,"");wheel.input.dy=48.;
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&wheel,"",scale,seq),Route::Handled));
                observe(&mut rt,&mut frame);assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&rowkey));
                assert_eq!(rt.scroll_offset_f64(&viewport),offset);
                // Win native positive wheel is UP, negative is DOWN.
                seq+=1;boundary(&mut rt,6);let mut wheel=packet(6,1,seq,p,0,"");wheel.input.dy=-48.;
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&wheel,"",scale,seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);assert_eq!(rt.scroll_offset_f64(&viewport),offset);
                assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&rowkey));
                seq+=1;boundary(&mut rt,6);let mut wheel=packet(6,1,seq,p,0,"");wheel.input.dy=48.;
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&wheel,"",scale,seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);assert!(rt.state.owner_cell_ui.chooser_native.hits.contains_key(&rowkey));
                seq+=1;boundary(&mut rt,6);let mut wheel=packet(6,1,seq,p,0,"");wheel.input.dy=-48.;
                assert!(matches!(crate::gui::data_nav::owner_cell::input(&mut rt,&wheel,"",scale,seq),Route::FilterFocusFrame));
                observe(&mut rt,&mut frame);assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&rowkey));
                let named=|rt:&mut Runtime<WindowState>,seq:&mut u64,name:&str,repeat:bool|{
                    *seq+=1;boundary(rt,7);assert_eq!(facet_input(rt,&packet(7,3,*seq,[0.,0.],0,name),name,*seq),Some(false));
                    if repeat{*seq+=1;boundary(rt,7);let mut r=packet(7,3,*seq,[0.,0.],0,name);r.input.modifiers=16;
                        assert_eq!(facet_input(rt,&r,name,*seq),Some(false));}
                    *seq+=1;boundary(rt,8);facet_input(rt,&packet(8,3,*seq,[0.,0.],0,name),name,*seq)
                };
                assert_eq!(named(&mut rt,&mut seq,"Home",true),Some(true));observe(&mut rt,&mut frame);
                assert_eq!(rt.presented_focus_key(),Some(rowkey.as_str()));
                assert_eq!(named(&mut rt,&mut seq,"Space",false),Some(true));observe(&mut rt,&mut frame);
                assert!(!rt.state.owner_cell_ui.chooser_native.hits.contains_key(&format!("{pk}-apply"))); // back to baseline, no empty criterion
                assert_eq!(named(&mut rt,&mut seq,"Space",false),Some(true));observe(&mut rt,&mut frame);
                assert_eq!(events.0.lock().unwrap().len(),2);assert_eq!(read()["actual"],installed["actual"]);
                source_click(&mut rt,&format!("{pk}-apply"),&mut seq);
                let receipt:Receipt=serde_json::from_str(&event_at(&events,2,"table_header_offer")).unwrap();
                assert_eq!(receipt.expected,pair);assert_eq!(receipt.scope,scope);
                let witness=receipt.facet_witness.as_ref().unwrap();assert_eq!(witness.publication,id);assert_eq!(witness.intent,FacetIntent::Selection);assert_eq!(witness.touched_keys,vec!["u:1".to_owned()]);
                let Action::ApplyFilter{criterion,..}=receipt.action.clone()else{panic!("typed facet apply")};
                let sel=criterion.selection.as_ref().unwrap();assert_eq!(sel.mode,crate::owner_header::FacetMode::Exclude);assert_eq!(sel.rules.len(),1);
                assert!(criterion.values.is_empty());assert!(!sel.rules[0].include);
                // Exact one neutral owner callback effect and paired publication;
                // no physical OS interaction or external data query claimed.
                source_release(&mut rt,&mut seq);assert_eq!(read()["transaction"]["phase"],"offered");
                host.owner_header_exchange(Request::Claim(receipt.clone())).unwrap();host.owner_header_exchange(Request::Begin(receipt.clone())).unwrap();
                header.columns[0].filter_active=true;header.columns[0].filter_summary="Exclude Value 00".into();
                header.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion};
                header.source_total=0;header.stamp.filters+=1;
                host.owner_header_exchange(Request::Mark(receipt.clone(),Effect::Committed)).unwrap();
                host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:receipt.clone(),header:header.clone(),body:body(pair.body,true)})).unwrap();
                let post:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::Adopted(receipt.clone(),post)).unwrap();
                host.owner_header_exchange(Request::Finish(receipt.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                host.owner_header_exchange(Request::Finish(receipt,Effect::Committed,ViewResult::Published)).unwrap();
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);
                assert!(rt.state.owner_cell_ui.chooser_native.facet().is_none());assert!(post.body.successor(pair.body));
                assert!(rt.state.nav.tables["Grid"].source.rows.is_empty());
                // At zero rows, the exact same funnel survives, and a new
                // read is independent of the visible body page.
                let funnel=find(&rt,"-facet-funnel-693a31");assert!(matches!(click(&mut rt,&funnel,&mut seq),Route::FilterFocusFrame));
                let token2:FacetToken=serde_json::from_str(&event_at(&events,3,"table_filter_choices_load")).unwrap();assert_ne!(token2.nonce,token.nonce);
                let id2=deliver(&token2,&mut rt,&mut frame);
                let pk=rt.state.owner_cell_ui.chooser_native.facet().unwrap().key();
                source_click(&mut rt,&format!("{pk}-clear"),&mut seq);
                let r:Receipt=serde_json::from_str(&event_at(&events,4,"table_header_offer")).unwrap();
                assert_eq!(r.action,Action::ClearFilter{column:"i:1".into()});let w=r.facet_witness.as_ref().unwrap();
                assert_eq!(w.publication,id2);assert_eq!(w.intent,FacetIntent::Clear);assert!(w.touched_keys.is_empty());
                source_release(&mut rt,&mut seq);assert_eq!(read()["transaction"]["phase"],"offered");
                host.owner_header_exchange(Request::Claim(r.clone())).unwrap();host.owner_header_exchange(Request::Begin(r.clone())).unwrap();
                header.columns[0].filter_active=false;header.columns[0].filter_summary.clear();header.source_total=1;header.stamp.filters+=1;
                header.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Absent;
                host.owner_header_exchange(Request::Mark(r.clone(),Effect::Committed)).unwrap();
                host.owner_header_exchange(Request::Pair(PairRequest::Publish{receipt:r.clone(),header:header.clone(),body:body(post.body,false)})).unwrap();
                let restored:PairStamp=serde_json::from_value(read()["actual"].clone()).unwrap();
                host.owner_header_exchange(Request::Adopted(r.clone(),restored)).unwrap();
                host.owner_header_exchange(Request::Finish(r.clone(),Effect::Committed,ViewResult::Published)).unwrap();
                host.owner_header_exchange(Request::Finish(r,Effect::Committed,ViewResult::Published)).unwrap();
                observe(&mut rt,&mut frame);observe(&mut rt,&mut frame);assert_eq!(rt.state.nav.tables["Grid"].source.rows.len(),1);
                assert!(rt.state.owner_cell_ui.chooser_native.facet().is_none());assert_eq!(events.0.lock().unwrap().len(),5);
                host.owner_header_exchange(Request::RetireAt(scope,restored)).unwrap();client.owner_cell_native_detach(1,2).unwrap();
            }
        }
        #[test]
        fn b1_same_surface_ordinary_focus_replacement_needs_actual_presented_field_and_no_local_debt(){
            use crate::host::{GuiClient,ViewSnapshot,WINDOW_TEST_LOCK};
            let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
            let mut tree:crate::UiNode=serde_json::from_value(serde_json::json!({
                "kind":"form","name":"Root","w":280,"h":120,"children":[
                    {"kind":"edit","name":"OrdinaryA","x":10,"y":8,"w":160,"h":30,"text":"A"},
                    {"kind":"edit","name":"OrdinaryB","x":10,"y":48,"w":160,"h":30,"text":"B"},
                    {"kind":"edit","name":"NoEdit","x":10,"y":88,"w":160,"h":25,"read_only":true}
                ]})).unwrap();
            tree.prepare(&mut Default::default()).unwrap();
            let state=WindowState::with_theme(GuiClient::render_only(),ViewSnapshot{
                stamp:crate::host::ViewStamp::default(),tree,owner_menu:None,
                ribbon_source_pending:false,ribbon_source_terminal:None,overlays:Default::default()
            },None,crate::theme::WindowTheme::preview(false),true);
            let mut rt=rune::AppSpec::without_init("ordinary retained focus",(280.,120.),crate::gui::view::view)
                .with_state(state).headless_runtime((280.,120.),rune::Env::new(false,1.));
            rt.frame(0.);rt.window_focus(true);
            rt.pointer_move(40.,20.);rt.pointer_down(40.,20.);rt.pointer_up(40.,20.);rt.frame(0.);
            let first=filter_ordinary_focus(&rt).expect("actual first ordinary focused input");
            // Same retained surface/HWND model with duplicate local field keys.
            rt.pointer_move(40.,60.);rt.pointer_down(40.,60.);rt.pointer_up(40.,60.);rt.frame(0.);
            let second=filter_ordinary_focus(&rt).expect("actual second ordinary focused input");
            assert_eq!(first.key,second.key);assert_ne!(first.path,second.path);assert_ne!(first.model_id,second.model_id);
            let (_,d)=inline_filter::fixture_for_reject_start(crate::owner_header::FilterEntry::Immediate);
            rt.state.owner_cell_ui.chooser_native.draft=Some(d); // negative local debt fixture; no native input minted
            assert!(filter_ordinary_focus(&rt).is_none());
            assert!(rt.state.owner_cell_ui.chooser_native.reject_start());
            assert_eq!(filter_ordinary_focus(&rt),Some(second));
            rt.pointer_move(40.,98.);rt.pointer_down(40.,98.);rt.pointer_up(40.,98.);rt.frame(0.);
            assert!(filter_ordinary_focus(&rt).is_none()); // readonly ordinary control is not boundary proof
        }
        #[test]
        fn b1_nonack_start_retires_armed_immediate_or_delayed_draft_no_offer(){
            use crate::owner_header::FilterEntry;
            for entry in [FilterEntry::Immediate,FilterEntry::OwnerDelayed]{
                let (h,mut d)=inline_filter::fixture_for_reject_start(entry);
                let at=Instant::now();d.ime(&h,9,4,"armed",0,at);assert!(d.pending_for_test());
                let mut l=Local::default();l.draft=Some(d);
                // Same helper used by the real V2 dispatch on failed START
                // focus/presentation/ACK; no native or synthetic offer here.
                assert!(l.reject_start());assert!(l.draft.is_none());
                assert!(!l.retired_tail.blocked()); // unacknowledged START invents no debt
                assert!(!l.reject_start());
                let (h,mut d)=inline_filter::fixture_for_reject_start(entry);
                assert!(d.ime_start());d.ime(&h,9,5,"result",0,at);assert!(d.pending_for_test());
                l.draft=Some(d);assert!(l.reject_start());assert!(l.draft.is_none()&&l.retired_tail.blocked());
                assert!(l.retired_tail.consumes(9,0,5,"late"));assert!(l.retired_tail.consumes(11,0,5,""));
                assert!(!l.retired_tail.blocked()&&l.draft.is_none());
            }
        }
        #[test]
        fn b1_redundant_capture_release_only_exact_fresh_no_source_local_focus(){
            let p=proof(1);let id=inline_filter::Identity{scope:p.0.marker.scope,pair:p.1.pair,
                column:"i:1".into(),key:"stable".into(),lease:p.1.lease,rect:p.0.rect};
            let at=Instant::now();let mut l=Local::default();
            l.focus_release=Some(FocusRelease{id:id.clone(),sequence:17,time:10,tag:3,arrived:at});
            let token=l.focus_release.take().unwrap();
            assert!(token.matches(&id,18,10,4,at));assert!(l.focus_release.take().is_none());
            assert!(!token.matches(&id,19,10,4,at)&&!token.matches(&id,18,9,4,at)&&!token.matches(&id,18,10,3,at));
            assert!(!token.matches(&id,18,10,4,at+Duration::from_secs(1)));
            let mut changed=id.clone();changed.column="u:1".into();
            assert!(!token.matches(&changed,18,10,4,at));
        }
        #[test]
        fn cross_lane_tail_and_same_point_changed_geometry_or_identity(){
            assert_eq!(down_route(true,false,false),DownRoute::CancelOwned);
            for marker in [false,true]{
                assert_eq!(down_route(false,true,marker),DownRoute::Pass);
                assert!(!unowned_up(true,marker));
            }
            assert_eq!(down_route(false,false,true),DownRoute::Reserve);
            assert!(unowned_up(false,true));
            let mut l=Local::default();let at=Instant::now();l.reserve_down(Some(proof(1)),true,[10.,10.],[4.,4.],1,10,at);
            let mut changed=proof(2);changed.2=2;
            assert!(!l.held.as_ref().unwrap().earns([10.,10.],1,1,1,0,2,11,at,Some(&changed)));
            changed=proof(2);changed.0.marker.target=Target::Action(Action::SetColumnVisible{column:"i:1".into(),visible:false});
            assert!(!l.held.as_ref().unwrap().earns([10.,10.],1,1,1,0,2,11,at,Some(&changed)));
            l.cancel_native();assert!(l.held.is_none()&&l.suppressed);
            l.reserve_down(Some(proof(3)),true,[10.,10.],[4.,4.],3,12,at);
            assert!(!l.suppressed&&!l.held.as_ref().unwrap().cancelled);
        }
    }

}
#[cfg(windows)]
#[cfg(all(windows,target_pointer_width="64"))]pub(in crate::gui) use native::body_copy_input;
#[cfg(windows)]pub(in crate::gui) use native::{Local as NativeChooser,after_drawn as owner_after_drawn,input as owner_input,untrusted as owner_untrusted,poll_filter,reconcile_filter,filter_start_current,filter_reject_start,filter_ordinary_focus,filter_input,calendar_input,facet_input,paged_input,take_header_source_release,cancel_stale_resize};
