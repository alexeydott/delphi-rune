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
use rune_kit_core::{ScrollBar,ScrollBarStyle};

pub(super) const FILTER_H:f32=24.;
const STATUS_H:f32=26.;
const CORNER_W:f32=28.;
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
#[cfg(windows)]
fn filter_cell(s:&WindowState,h:&HeaderRender,root:&str,c:&Column,style:TextStyle,host_size:[f32;2])->El{
    let t=s.theme.palette();
    let p=h.header.column(&c.key).and_then(|x|x.inline_filter.as_ref());
    let clear=p.is_some_and(|p|p.can_clear());
    let clear_w=if clear&&c.width>=30.{18.}else{0.};
    let inner=(c.width-6.-clear_w).max(0.);
    let mut body=row().absolute(3.,3.).size((c.width-6.).max(0.),FILTER_H-6.).gap(0.);
    let field_key=format!("{root}-b1-filter-{}",stable_suffix(&c.key));
    if let Some(_p)=facet_popup::projection(&h.header,&c.key).filter(|_|inner>=40.&&facet_popup::can_fit(host_size)){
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
            .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("button").label(help.clone()).help(help)
            .child(rune::icon(filter_operator_glyph(op),14.).key(format!("{op_key}-glyph")).color(Color::srgb(t.ink)).inert().a11y_hidden());
        if policy.operators.len()>1{button=mark_target(button,h,op_key,Target::Operator{column:c.key.clone(),field:field_key.clone()});}
        else{button=button.role("img").read_only(true).focusable(false);}
        let w=(inner-op_width).max(0.);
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
        body=body.child(button).child(mark_target(f.key(field_key.clone()).size(w,FILTER_H-6.).radius(2.)
            .border(1.,Color::srgb(if invalid{t.error}else{t.edge})).fill(Color::srgb(t.field)).clip_rounded(2.)
            .role("textbox").label(format!("Filter: {}",c.label)).invalid(invalid),h,field_key,target)
            .focusable(draft.is_some()).tab_always(false));
    }else{
        let v=h.header.column(&c.key).map_or("",|x|x.filter_summary.as_str());
        let reason=if manual_editable(&h.header,&c.key).is_some()||date_calendar::projection(&h.header,&c.key).is_some()||facet_popup::projection(&h.header,&c.key).is_some(){"Filter editor needs more room"}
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
    if pop.is_some(){
        selector=selector.hover_fill(Color::srgb(t.hover)).press_fill(Color::srgb(t.press))
            .on_press(move|s:&mut WindowState,tx:&mut Tx|{
                #[cfg(windows)]if s.owner_cell_ui.chooser_native.facet().is_some(){return}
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
enum Target{Action(Action),Detail(crate::owner_header::detail::DetailIntent),#[cfg(windows)]Focus{column:String,field:String},#[cfg(windows)]Operator{column:String,field:String},#[cfg(windows)]Calendar(date_calendar::Target),#[cfg(windows)]Facet(facet_popup::Target)}
impl Target{
    fn valid(&self,h:&crate::owner_header::Header)->bool{match self{
        Self::Action(a)=>a.validate(h).is_ok(),Self::Detail(_)=>true,
        #[cfg(windows)]Self::Focus{column,..}|Self::Operator{column,..}=>manual_editable(h,column).is_some(),
        #[cfg(windows)]Self::Calendar(date_calendar::Target::Open{column,..})=>date_calendar::projection(h,column).is_some(),
        #[cfg(windows)]Self::Calendar(_)=>true,
        #[cfg(windows)]Self::Facet(facet_popup::Target::Open{column,..})=>facet_popup::projection(h,column).is_some(),
        #[cfg(windows)]Self::Facet(_)=>true,
    }}
    #[cfg(windows)]fn current(&self,s:&WindowState,scope:&Scope,pair:PairStamp)->bool{match self{
        Self::Detail(intent)=>s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none()&&super::detail::current_intent(s,scope,pair,intent),
        Self::Calendar(t)=>scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.facet().is_none()&&
            match t{date_calendar::Target::Open{..}=>s.owner_cell_ui.chooser_native.calendar().is_none(),
                _=>s.owner_cell_ui.chooser_native.calendar().is_some_and(|p|p.scope==*scope&&p.pair==pair&&p.token_match(t))},
        Self::Facet(t)=>scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.calendar().is_none()&&
            match t{
                facet_popup::Target::Open{..}=>s.owner_cell_ui.chooser_native.facet().is_none(),
                _=>s.nav.tables.get(&scope.instance.root).and_then(|x|x.source.owner_header.as_deref())
                    .filter(|h|h.scope==*scope&&h.pair==pair).is_some_and(|h|s.owner_cell_ui.chooser_native.facet()
                        .is_some_and(|p|p.scope==*scope&&p.pair==pair&&p.token_match(t,h))),
            },
        _=>scope.instance.path.is_empty()&&!super::detail::root_busy_scope(s,scope)&&s.owner_cell_ui.chooser_native.calendar().is_none()&&s.owner_cell_ui.chooser_native.facet().is_none(),
    }}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct ChooserMarker{scope:Scope,pair:PairStamp,target:Target,key:String}
pub(super) fn mark_detail(e:El,h:&HeaderRender,key:String,intent:crate::owner_header::detail::DetailIntent)->El{mark_target(e,h,key,Target::Detail(intent))}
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
    let p=facet_popup::projection(&h.header,&c.key)?;
    if c.width<28.{return None}
    let t=s.theme.palette();let fw=24.;
    let active=!matches!(&p.committed,crate::owner_header::FilterCommitted::Absent);
    let (bg,ink)=if active{(t.selected,t.selected_ink)}else{(t.panel,t.icon)};
    let title=format!("Filter values: {}",c.label);let fk=format!("{root}-facet-funnel-{}",stable_suffix(&c.key));
    let e=el().key(fk.clone()).size(fw,ROW_H).fill(Color::srgb(bg)).clip_rounded(0.).center()
        .role("button").label(title.clone()).help(title).expanded(s.owner_cell_ui.chooser_native.facet().is_some_and(|p|p.current(h)&&p.column==c.key))
        .child(facet_funnel(ink));
    let glyph=if facet_popup::can_fit(host){mark_target(e,h,fk.clone(),Target::Facet(facet_popup::Target::Open{
        column:c.key.clone(),field:fk,root:root.into()})).focusable(true)}else{e.read_only(true).disabled(true).focusable(false)};
    let left=el().size((c.width-fw).max(0.),ROW_H).padding(5.).clip_rounded(0.).help(c.label.clone())
        .child(text(label).font(style).color(Color::srgb(t.muted)).truncate());
    Some(row().size(c.width,ROW_H).gap(0.).clip_rounded(0.).child(sort_marker(left,h,root,c)).child(glyph))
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

#[cfg(windows)]
mod native{
    use super::*;
    use super::super::{Route,FilterInputResult,OrdinaryBoundaryFocus,band_paint_positions,strict_band_uncovered,in_subtree,inside,within_drag,drag_limits};
    use crate::owner_header::Drawn;
    use rune::{Pick,Runtime};
    use std::{collections::HashMap,time::{Instant,Duration}};
    #[derive(Clone,Debug,PartialEq)]
    struct Hit{marker:ChooserMarker,path:String,rect:[f32;4]}
    type HitProof=(Hit,Drawn,u64);
    #[derive(Clone)]
    struct PassiveFacet{token:u64,scope:Scope,pair:PairStamp,lease:crate::owner_cell::NativeLease,geometry:u64,sequence:u64}
    struct Held{proof:Option<HitProof>,point:[f32;2],limits:[f32;2],tag:u64,time:u64,arrival:Instant,cancelled:bool,
        passive_facet:Option<PassiveFacet>}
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
    #[derive(Default)]
    pub(in crate::gui) struct Local{
        hits:HashMap<String,Hit>,drawn:Option<Drawn>,scope:Option<Scope>,geometry:u64,held:Option<Held>,suppressed:bool,
        draft:Option<inline_filter::Draft>,retired_tail:inline_filter::RetiredTail,focus_release:Option<FocusRelease>,
        date_popup:Option<date_calendar::Popup>,date_popup_serial:u64,date_release:Option<CalendarRelease>,
        calendar_key:Option<CalendarKeyHold>,header_source_release:Option<HeaderSourceRelease>,
        facet_popup:Option<facet_popup::Popup>,facet_popup_serial:u64,facet_release:Option<CalendarRelease>,facet_key:Option<CalendarKeyHold>,

    }
    impl Local{
        pub fn retire(&mut self){
            self.retire_geometry();self.cancel_draft();self.dismiss_calendar();self.calendar_key=None;self.request_facet_close();
        }
        pub(in crate::gui) fn retire_geometry(&mut self){
            self.hits.clear();self.drawn=None;self.scope=None;self.cancel_held();self.focus_release=None;self.date_release=None;self.calendar_key=None;self.facet_release=None;self.facet_key=None;self.header_source_release=None;
        }
        pub(super) fn draft(&self)->Option<&inline_filter::Draft>{self.draft.as_ref()}
        pub(super) fn calendar(&self)->Option<&date_calendar::Popup>{self.date_popup.as_ref()}
        pub(super) fn facet(&self)->Option<&facet_popup::Popup>{self.facet_popup.as_ref()}
        fn request_facet_close(&mut self)->bool{
            self.facet_release=None;self.facet_key=None;self.facet_popup.as_mut().is_some_and(|p|p.request_close())
        }
        pub(super) fn dismiss_calendar_token(&mut self,token:u64){
            if self.date_popup.as_ref().is_some_and(|p|p.token==token){self.dismiss_calendar();}
        }
        fn dismiss_calendar(&mut self)->bool{
            self.date_release=None;self.calendar_key=None;self.date_popup.take().is_some()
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
            let old=self.retired_tail.blocked()||self.focus_release.is_some()||self.calendar_key.is_some()||self.facet_key.is_some();
            let draft=self.cancel_draft();let calendar=self.dismiss_calendar();
            let facet=self.request_facet_close();self.retired_tail=Default::default();self.calendar_key=None;draft||calendar||facet||old
        }
        #[cfg(test)]pub(in crate::gui) fn has_filter_draft(&self)->bool{self.draft.is_some()}
        pub fn tracking(&self)->bool{self.held.is_some()||self.suppressed||!self.hits.is_empty()||self.date_popup.is_some()||self.facet_popup.is_some()}
        pub fn cancel_held(&mut self){if let Some(h)=self.held.as_mut(){h.cancelled=true;h.passive_facet=None}}
        fn passive_current(&self,p:&PassiveFacet)->bool{
            self.geometry==p.geometry&&self.scope.as_ref()==Some(&p.scope)&&self.drawn.is_some_and(|w|w.lease==p.lease&&w.pair==p.pair)&&
                self.facet_popup.as_ref().is_some_and(|f|f.token==p.token&&f.scope==p.scope&&f.pair==p.pair&&f.lease==p.lease&&!f.closing()&&!f.submitted())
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
            self.held=Some(Held{proof,point,limits,tag,time,arrival,cancelled,passive_facet:None});
        }
    }
    pub(in crate::gui) fn untrusted(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV1)->bool{
        rt.state.owner_cell_ui.chooser_native.clear_header_source_release();
        // V1 cannot spend a native B1 draft or edit its model via a stock
        // fallback. Any such edge retires the draft and suppresses its input.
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
    fn visual(rt:&Runtime<WindowState>,h:&Hit,p:[f32;2])->bool{
        let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
        if !stack.first().is_some_and(|top|in_subtree(&h.path,top.path())&&top.data::<ChooserMarker>()==Some(&h.marker)){return false}
        rt.element_at_with(p[0],p[1],Pick::new().interactive(true)).is_some_and(|e|e.path()==h.path&&e.key()==Some(h.marker.key.as_str())&&e.data::<ChooserMarker>()==Some(&h.marker))
    }
    fn facet_aperture(rt:&Runtime<WindowState>,key:&str,point:[f32;2],require_uncovered:bool)->bool{
        let Some((rect,opacity))=rt.presented(key)else{return false};
        if opacity<=0.||!inside(rect,point){return false}
        let elements=rt.elements();let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let Some(e)=found.next()else{return false};
        if found.next().is_some()||e.rect!=rect||e.visible!=rect||e.layer_opacity<=0.{return false}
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
        let l=&rt.state.owner_cell_ui.chooser_native;let h=l.hits.get(&m.key)?;
        let w=l.drawn?;if &h.marker!=m||w.pair!=m.pair||!m.target.current(&rt.state,&m.scope,m.pair)||!inside(h.rect,p)||
            !rt.presented(&m.key).is_some_and(|(r,o)|r==h.rect&&o>0.)||!visual(rt,h,p){return None}
        let elements=rt.elements();let positions=band_paint_positions(rt);
        let e=elements.iter().find(|e|e.path==h.path&&e.key.as_deref()==Some(m.key.as_str())&&e.visible==e.rect)?;
        if !strict_band_uncovered(rt,e,h.rect,&elements,&positions){return None}
        Some((h.clone(),w,l.geometry))
    }
    /// Invoked only after actual embedded Drawn, never tree construction.
    pub(in crate::gui) fn after_drawn(rt:&mut Runtime<WindowState>,frame:u64){
        let elements=rt.elements();
        let calendar_stale=rt.state.owner_cell_ui.chooser_native.calendar().is_some_and(|p|
            render(&rt.state,&p.scope,p.pair).is_none_or(|h|!p.current(h))||
            !rt.presented(&p.root).is_some_and(|(rect,o)|rect==p.root_rect&&o>0.)||
            !elements.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(p.field.as_str())&&e.visible==e.rect&&e.rect==p.anchor_rect)||
            rt.state.nav.tables.get(&p.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
              .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))!=Some(p.lease));
        if calendar_stale{rt.state.owner_cell_ui.chooser_native.dismiss_calendar();rt.invalidate();}
        let facet_stale=rt.state.owner_cell_ui.chooser_native.facet().is_some_and(|p|!p.closing()&&!p.submitted()&&(
            render(&rt.state,&p.scope,p.pair).is_none_or(|h|!p.current(h))||
            !rt.presented(&p.root).is_some_and(|(rect,o)|rect==p.root_rect&&o>0.)||
            !elements.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(p.field.as_str())&&e.visible==e.rect&&e.rect==p.anchor_rect)||
            rt.state.nav.tables.get(&p.scope.instance.root).and_then(|n|n.source.owner_cell.as_ref())
              .and_then(|v|rt.state.owner_cell_ui.lease(v.stamp,true))!=Some(p.lease)));
        if facet_stale&&rt.state.owner_cell_ui.chooser_native.request_facet_close(){rt.invalidate();}
        let elements=rt.elements();let positions=band_paint_positions(rt);
        let mut hits=HashMap::new();let mut current_scope=None;let mut proof=None;let mut invalid=false;
        for e in &elements{
            if e.exiting||e.disabled||e.inert||e.layer_opacity<=0.||e.visible!=e.rect||e.rect[2]<=0.||e.rect[3]<=0.||
                !e.test_id.as_deref().is_some_and(|k|k.starts_with(OWNER_CHROME_MARK)){continue}
            let Some(key)=e.key.as_deref()else{continue};
            let p=[e.rect[0]+e.rect[2]*0.5,e.rect[1]+e.rect[3]*0.5];
            let Some(m)=picked(rt,p).filter(|m|m.key==key)else{continue};
            if !rt.presented(key).is_some_and(|(r,o)|r==e.rect&&o>0.){continue}
            let h=Hit{marker:m.clone(),path:e.path.clone(),rect:e.rect};
            if !visual(rt,&h,p)||!strict_band_uncovered(rt,e,e.rect,&elements,&positions){continue}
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
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        if l.hits!=hits||l.scope!=current_scope{
            if let Some(old)=l.scope.clone(){let _=client.owner_header_invalidate(old);}
            l.cancel_held();l.clear_header_source_release();
            let Some(g)=l.geometry.checked_add(1)else{l.retire();return};l.geometry=g;
        }
        l.hits=hits;l.scope=current_scope.clone();l.drawn=None;
        if let (Some(scope),Some(w))=(current_scope,proof){
            if client.owner_header_drawn(scope,origin,w).is_ok(){l.drawn=Some(w);}
        }
        submit_after_drawn(rt);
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
    pub(in crate::gui) fn input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,scale:f32,tag:u64)->Option<Route>{
        let p=[e.input.x,e.input.y];let kind=e.input.kind;
        // Explicit native cancel releases the chooser reservation but keeps an
        // owned suppression tail. Let the existing cancel route also run.
        if kind==5{
            let competing=competing(rt);
            let l=&mut rt.state.owner_cell_ui.chooser_native;
            let release=l.focus_release.take();
            let day_release=l.date_release.take();
            let facet_release=l.facet_release.take();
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
        if matches!(kind,4..=14){
            let l=&mut rt.state.owner_cell_ui.chooser_native;l.cancel_held();
            if (kind==12||kind==13&&e.input.code==0)&&l.reset_filter_tail(){rt.invalidate();}
            else if matches!(kind,6|14){
                let draft=l.cancel_draft();let calendar=l.dismiss_calendar();if draft||calendar{rt.invalidate();}
            }
            return None
        }
        let other=competing(rt);
        let marker=picked(rt,p);let actual=marker.as_ref().and_then(|m|current(rt,m,p));
        let passive_tracking=rt.state.owner_cell_ui.chooser_native.held.as_ref().is_some_and(|h|h.passive_facet.is_some());
        let inside_facet=(kind==2||passive_tracking)&&rt.state.owner_cell_ui.chooser_native.facet().is_some_and(|popup|facet_aperture(rt,&popup.key(),p,false));
        let actual_facet=actual.as_ref().is_some_and(|(hit,_,_)|matches!(&hit.marker.target,Target::Facet(facet_popup::Target::Local{..})));
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        if kind==1{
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
            l.calendar_key=None;l.facet_key=None;
            // The new physical edge cancels a not-yet-offered delayed draft
            // deadline before a new pointer pair can earn another operation.
            if let Some(d)=l.draft.as_mut(){d.cancel_pending();}
            // A second Down never replaces the earlier held reservation,
            // including a denied/foreign marker or an outside second Down.
            let valid=tag!=0&&e.origin==1&&e.button==1&&e.flags&2==0&&e.input.modifiers==0;
            if l.facet_popup.is_some()&&!other&&l.held.is_none(){
                if !inside_facet{
                    // A real outside Down closes the exact modal, even if a
                    // foreign/underlying marker is geometrically present.
                    // Its matching Up is swallowed, never retargeted.
                    l.request_facet_close();l.reserve_down(None,false,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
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
                        let passive=l.facet_popup.as_ref().map(|f|PassiveFacet{token:f.token,scope:f.scope.clone(),pair:f.pair,
                            lease:f.lease,geometry:l.geometry,sequence:e.native_sequence});
                        if let Some(passive)=passive.filter(|r|l.passive_current(r)){
                            if let Some(held)=l.held.as_mut(){held.passive_facet=Some(passive)}
                        }
                    }
                    return Some(Route::Handled)
                }
            }
            if l.date_popup.is_some()&&!other&&l.held.is_none()&&marker.is_none(){
                l.dismiss_calendar();l.reserve_down(None,false,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
                rt.invalidate();return Some(Route::Handled)
            }
            match down_route(l.held.is_some(),other,marker.is_some()){
                DownRoute::CancelOwned=>{l.cancel_held();return Some(Route::Handled)}
                DownRoute::Pass=>{l.suppressed=false;if l.cancel_draft(){rt.invalidate();}return None}
                DownRoute::Reserve=>l.suppressed=false,
            }
            l.reserve_down(actual,valid,p,drag_limits(scale),tag,e.native_time_ms,Instant::now());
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
                    l.facet_release=Some(CalendarRelease{token:passive.token,sequence:e.native_sequence,time:e.native_time_ms,tag,arrived:Instant::now()});
                }
                // This denied inside gesture never falls into a marker offer.
                return Some(Route::Handled)
            }
            if other||!held.earns(p,e.flags,e.origin,e.button,e.input.modifiers,tag,e.native_time_ms,Instant::now(),actual.as_ref()){
                return Some(Route::Handled)
            }
            let Some((hit,w,_))=actual else{return Some(Route::Handled)};
            let focus_frame=match hit.marker.target{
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
                Target::Detail(intent)=>{
                    if rt.state.owner_cell_ui.chooser_native.cancel_draft(){rt.invalidate();}
                    let _=rt.state.client.detail_toggle(hit.marker.scope,rt.state.snapshot.stamp,w,intent,Instant::now());false
                },
                Target::Focus{column,field}=>activate_draft(rt,&hit.marker.scope,w,&column,&field,tag,e.native_sequence,e.native_time_ms,false),
                Target::Operator{column,field}=>activate_draft(rt,&hit.marker.scope,w,&column,&field,tag,e.native_sequence,e.native_time_ms,true),
                Target::Calendar(target)=>calendar_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,held.arrival,true),
                Target::Facet(target)=>facet_action(rt,&hit.marker.scope,w,target,tag,e.native_sequence,e.native_time_ms,held.arrival,true),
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
                if ao<=0.||!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.rect==anchor_rect&&e.visible==e.rect){return false}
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
                if ao<=0.||!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.rect==anchor_rect&&e.visible==e.rect){return false}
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
        let e=rt.elements().into_iter().find(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key)&&e.path==h.path&&e.visible==e.rect)?;
        if !e.focusable{return None}
        let p=[h.rect[0]+h.rect[2]*0.5,h.rect[1]+h.rect[3]*0.5];current(rt,&h.marker,p)
    }
    /// Return Some(needs synchronous frame) only for genuinely handled
    /// calendar-local native input. Never sets scalar B1 admission or routes
    /// stock semantic presses. Native START is not an editor here.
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
        let e=rt.elements().into_iter().find(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key)&&e.path==h.path&&e.visible==e.rect)?;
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
        if l.draft.is_some()||l.retired_tail.blocked()||l.focus_release.is_some()||l.date_popup.is_some()||l.calendar_key.is_some()||l.facet_popup.is_some()||l.facet_key.is_some()||
            l.held.is_some()||l.suppressed||competing(rt){return None}
        let key=rt.presented_focus_key()?;
        if l.hits.get(key).is_some_and(|h|matches!(&h.marker.target,Target::Focus{..})){return None}
        let elements=rt.elements();let mut found=elements.iter().filter(|e|e.focused&&!e.exiting&&e.key.as_deref()==Some(key));
        let e=found.next()?;
        if found.next().is_some()||e.disabled||e.inert||e.layer_opacity<=0.||e.visible!=e.rect||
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
    fn submit_after_drawn(rt:&mut Runtime<WindowState>){
        let Some(d)=rt.state.owner_cell_ui.chooser_native.draft.as_ref()else{return};
        if !focused(rt,d,true){
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return
        }
        let Some(h)=render(&rt.state,&d.id.scope,d.id.pair).map(|r|r.header.clone())else{
            rt.state.owner_cell_ui.chooser_native.cancel_draft();rt.invalidate();return
        };
        let other=competing(rt);
        let l=&mut rt.state.owner_cell_ui.chooser_native;
        if other||l.held.is_some()||l.suppressed{if let Some(d)=l.draft.as_mut(){d.cancel_pending();}return}
        let Some(w)=l.drawn else{return};
        let Some(d)=l.draft.as_mut()else{return};
        let now=Instant::now();let Some(action)=d.take_due(&h,now)else{return};
        let scope=d.id.scope.clone();
        // Spend once before foreign delivery, regardless of error. No owner
        // result is inferred, no retry after callback/claim/transport failure.
        l.cancel_draft();
        let _=rt.state.client.owner_header_offer(scope,rt.state.snapshot.stamp,w,action,now);
        rt.invalidate();
    }
    pub(in crate::gui) fn poll_filter(s:&mut WindowState,tx:&mut Tx)->bool{
        let facet_changed=poll_facet(s,tx);
        s.owner_cell_ui.chooser_native.draft.as_mut().is_some_and(|d|d.wake_due(Instant::now(),tx))||facet_changed
    }
    pub(in crate::gui) fn reconcile_filter(s:&mut WindowState,reset:bool){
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
    }

    #[cfg(test)]
    mod tests{
        use super::*;
        use crate::{owner_cell::NativeLease,owner_header::{Instance,HeaderStamp,BodyStamp},data_nav::owner::Version};
        fn proof(frame:u64)->HitProof{
            let pair=PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
                body:BodyStamp{version:Version{generation:1,revision:1},source_epoch:1,data_epoch:1}};
            let scope=Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:1,owner_incarnation:1,attachment:1,document_generation:1};
            let action=Action::SetColumnVisible{column:"u:1".into(),visible:false};
            let marker=ChooserMarker{scope,pair,target:Target::Action(action),key:"stable".into()};
            let hit=Hit{marker,path:"root/item".into(),rect:[0.,0.,20.,20.]};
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
                        filter_active:true,filter_summary:"contains Alpha".into(),width_dip:128.,inline_filter:Some(FilterProjection{distinct_values:None,date_picker:None,
                            clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{selection:None,column:"u:1".into(),operator:FilterOperator::Contains,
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
                assert_eq!(receipt.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{selection:None,column:"u:1".into(),operator:expected_op,values:vec![FilterScalar::Text{value:"x".into()}]}});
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
                        filter_active:true,filter_summary:"Equal 2024-01-03".into(),width_dip:184.,inline_filter:Some(FilterProjection{distinct_values:None,date_picker:Some(DatePicker{
                            locale:Some("ru-RU".into()),min:Some("2026-04-01".into()),max:Some("2026-07-31".into()),today:Some("2026-04-15".into()),show_today:true}),
                            clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{selection:None,column:"u:1".into(),operator:FilterOperator::Equal,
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
                assert_eq!(receipt.action,Action::ApplyFilter{column:"u:1".into(),criterion:FilterCriterion{selection:None,column:"u:1".into(),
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
pub(in crate::gui) use native::{Local as NativeChooser,after_drawn as owner_after_drawn,input as owner_input,untrusted as owner_untrusted,poll_filter,reconcile_filter,filter_start_current,filter_reject_start,filter_ordinary_focus,filter_input,calendar_input,facet_input,take_header_source_release};
