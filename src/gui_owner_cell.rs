// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual drawn, read-only cell surface. No stock select/copy handler is bound
//! to owner cells. Only trusted embedded V2 input can propose source actions.
use super::{Spec,WindowState};
use crate::{Code,UiNode,owner_cell::{Cell,Gesture,NativeLease,Stamp},host::{NativeCellScope,ViewStamp}};
use rune::{Color,El,Pick,Runtime,TextStyle,col,el,row,text};
use crate::owner_cell_presentation::{Decoration,HintRegion,Mode,Presentation};
use rune_kit_core::{ScrollBar,ScrollBarStyle};
use rune_kit_core::headless::table::{CellCoord,TableRole,SortDir,aria_table,aria_row,aria_column_header,aria_cell_selected,table_cell_key,table_row_key};
use std::{borrow::Cow,collections::{HashMap,HashSet},sync::Arc,time::{Duration,Instant}};
const MARK:&str="rune-owner-cell/";
const ROW_H:f32=crate::owner_cell_presentation::DEFAULT_ROW_HEIGHT;
const ICON_MARK:&str="rune-owner-cell-icon/";
const BAND_MARK:&str="rune-owner-cell-band/";
const HEADER_FILTER_MARK:&str="rune-owner-cell-header-filter/";
const HEADER_FILTER_WIDTH:f32=24.;
#[path="gui_owner_cell_window.rs"]
mod sparse_window;
#[path="gui_owner_cell_intrinsic.rs"]
mod intrinsic;
#[path="gui_owner_cell_chrome.rs"]
mod chrome;
#[cfg(all(test,windows,target_pointer_width="64"))]
pub(in crate::gui) use chrome::c2_test_retained_capability;
#[cfg(all(windows,target_pointer_width="64"))]
#[path="gui_owner_cell_body.rs"]
mod body_actions;
#[path="gui_owner_cell_detail.rs"]
pub(crate) mod detail;
#[cfg(all(windows,target_pointer_width="64"))]
#[path="gui_owner_cell_detail_tree.rs"]
mod detail_tree;

// The authored node already carries validated logical font size/family.
// Preserve the original default and weights, and let Rune's renderer apply
// the current DPI exactly once. Intern the family once per rendered table,
// never inside the virtual row/cell factory.
fn owner_cell_text_style(n:&UiNode)->TextStyle{
    let style=TextStyle::new(n.font_size.unwrap_or(13.),400.);
    n.font_family.as_deref().and_then(rune::Family::try_intern)
        .map_or(style,|family|style.family(family))
}


#[derive(Clone,Debug,PartialEq)]
struct IconMarker {key:String,local:[f32;4],cell_size:[f32;2]}
#[derive(Clone,Debug,PartialEq)]
struct BandMarker {key:String,local:[f32;4],cell_size:[f32;2],requires_art:bool,art:Option<IconMarker>}
#[derive(Clone,Debug,PartialEq)]
struct Marker {table:String,root:String,stamp:Stamp,cell:Cell,icon:Option<IconMarker>,band:Option<BandMarker>}
#[derive(Clone,Debug,PartialEq)]
struct IconGeometry {reserved:[f32;4],visible:Option<[f32;4]>,authorized:bool,block_body:bool}
#[derive(Clone,Debug,PartialEq)]
struct BandGeometry {area:IconGeometry,parent_key:String,parent_path:String,parent_rect:[f32;4]}
#[derive(Clone,Debug,PartialEq)]
struct HeaderMarker{table:String,root:String,stamp:Stamp,column:String,key:String}
#[derive(Clone,Debug)]
struct HeaderGeometry{marker:HeaderMarker,path:String,rect:[f32;4]}
// Layout equality, not authority equality. Native frame/stamp and exact held
// HeaderHit compare the full current marker independently.
impl PartialEq for HeaderGeometry{fn eq(&self,other:&Self)->bool{
    self.marker.table==other.marker.table&&self.marker.root==other.marker.root&&self.marker.column==other.marker.column&&
        self.marker.key==other.marker.key&&self.path==other.path&&self.rect==other.rect
}}
#[derive(Clone,Debug,PartialEq)]
struct Geometry {root:String,cells:HashMap<Cell,[f32;4]>,icons:HashMap<Cell,IconGeometry>,bands:HashMap<Cell,BandGeometry>,headers:HashMap<String,HeaderGeometry>}
#[derive(Clone)]
struct Frame {stamp:Stamp,lease:NativeLease,root:String,cells:HashMap<Cell,[f32;4]>,icons:HashMap<Cell,IconGeometry>,bands:HashMap<Cell,BandGeometry>,headers:HashMap<String,HeaderGeometry>,accepted_first:Option<u64>,scroll:Option<ScrollProof>}
#[derive(Clone,Copy,Debug,PartialEq)]
struct ScrollProof {offset:[f64;2],max:[f64;2],viewport:[f32;4]}
#[cfg(windows)]
#[derive(Clone,Copy,Debug,PartialEq)]
struct WindowGeometry{scroll:ScrollProof,body:[f32;4]}
#[cfg(windows)]
#[derive(Clone,Copy)]
pub(in crate::gui) struct WindowDrawnEpoch{pub activation:u64,pub input:u64,pub frame:u64}
fn near_offset(a:[f64;2],b:[f64;2])->bool{a.iter().chain(b.iter()).all(|v|v.is_finite())&&(a[0]-b[0]).abs()<=0.25&&(a[1]-b[1]).abs()<=0.25}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Region { Body, Icon, LeadingBand }
#[derive(Clone)]
struct Hit {marker:Marker,lease:NativeLease,region:Region}
impl Hit {fn same_incarnation(&self,other:&Self)->bool{self.marker.table==other.marker.table&&self.marker.cell==other.marker.cell&&self.region==other.region&&self.lease==other.lease&&Stamp{revision:other.marker.stamp.revision,..self.marker.stamp}==other.marker.stamp}}
#[derive(Clone,Debug,PartialEq)]
struct HeaderHit{marker:HeaderMarker,lease:NativeLease,rect:[f32;4],path:String}
struct Held {hit:Option<Hit>,header:Option<HeaderHit>,point:[f32;2],drag:[f32;2],time:u64,tag:u64,arrived:Instant,cancelled:bool,second:Option<u64>}
struct First {hit:Hit,time:u64,up:u64,serial:u64}
/// A real keyboard edge may request a scoped reveal of one offscreen cell.
/// Geometry may advance only through its own explicit reveal; no other stamp
/// component can change and no owner callback occurs before actual visibility.
struct Navigation {table:String,root:String,cell:Cell,stamp:Stamp,lease:NativeLease,expected_geometry:u64,arrived:Instant,expected_offset:[f64;2],viewport:[f32;4],materialization_fence:bool}
impl Navigation {
    fn expired(&self)->bool{self.arrived.elapsed()>=Duration::from_secs(2)}
    fn matches_native(&self,n:NativeCellScope)->bool{n.interactive&&n.session==self.lease.session&&n.attachment==self.lease.attachment&&n.focus_epoch==self.lease.focus_epoch&&n.thread==self.lease.thread&&n.geometry_epoch==self.expected_geometry}
    fn matches_scroll(&self,p:ScrollProof)->bool{p.viewport==self.viewport&&near_offset(p.offset,self.expected_offset)}
    fn matches_frame(&self,f:&Frame)->bool{
        f.root==self.root&&f.stamp==Stamp{geometry_epoch:self.expected_geometry,..self.stamp}&&
          f.lease==NativeLease{geometry_epoch:self.expected_geometry,..self.lease}&&
          f.scroll.is_some_and(|p|self.matches_scroll(p))
    }
}
#[derive(Default)]
pub(in crate::gui) struct Local {
    geometry:HashMap<String,Geometry>,frames:HashMap<String,Frame>,held:Option<Held>,first:Option<First>,
    native:Option<NativeCellScope>,interval:u64,suppressed_tail:bool,navigation:Option<Navigation>,
    scrolls:HashMap<String,rune::ScrollPos>,
    chrome_open:Option<chrome::OpenKey>,
    chrome_sorted:Option<chrome::OpenKey>,
    detail_mount:Option<detail::Mount>,detail_retired:Option<(u64,u64)>,
    #[cfg(all(windows,target_pointer_width="64"))]detail_tree:detail_tree::LocalTree,
    #[cfg(windows)]chooser_native:chrome::NativeChooser,
    #[cfg(windows)]window_geometry:HashMap<String,WindowGeometry>,
    #[cfg(windows)]window_receipts:HashMap<String,crate::host::WindowReceipt>,
    #[cfg(windows)]ordinal_geometry:HashMap<String,Arc<crate::owner_cell_window::ordinal::OrdinalDrawn>>,
    #[cfg(windows)]ordinal_held:Option<OrdinalHeld>,
    #[cfg(windows)]ordinal_earned:Option<OrdinalEarned>,
    #[cfg(windows)]ordinal_suppressed_tail:bool,
}
impl Local {
    pub(in crate::gui) fn native_scope(&self)->Option<NativeCellScope>{self.native}
    pub(in crate::gui) fn retire(&mut self){self.frames.clear();self.first=None;if let Some(h)=self.held.as_mut(){h.cancelled=true;}
        #[cfg(windows)]{self.clear_window_receipts();self.chooser_native.retire();}
    }
    #[cfg(windows)]
    fn retire_after_filter_focus_release(&mut self){
        self.frames.clear();self.first=None;if let Some(h)=self.held.as_mut(){h.cancelled=true;}
        self.clear_window_receipts();self.chooser_native.retire_geometry();
    }
    // A newer discrete edge is negative-only for a held header glyph.
    // Body-cell navigation/release semantics are deliberately unchanged.
    fn header_discrete(kind:u32)->bool{matches!(kind,4..=14)}
    pub(in crate::gui) fn header_native_tracking(&self)->bool{
        let ordinary=self.held.as_ref().is_some_and(|h|h.header.is_some())||
        self.geometry.values().any(|g|!g.headers.is_empty())||self.frames.values().any(|f|!f.headers.is_empty());
        #[cfg(windows)]{ordinary||self.chooser_native.tracking()}
        #[cfg(not(windows))]{ordinary}
    }
    pub(in crate::gui) fn cancel_header_on_discrete(&mut self,kind:u32){
        #[cfg(all(windows,target_pointer_width="64"))]self.chooser_native.body_discrete(kind);
        #[cfg(windows)]if kind==15{self.chooser_native.cancel_resize();}
        // Pointer/geometry/capture edges supersede a pending scalar focus
        // placeholder. Keyboard/IME edges are handled in the exact filter
        // path so a genuine Tab retains its ordinary navigation fallback.
        #[cfg(windows)]if matches!(kind,2..=6|12..=14){self.chooser_native.cancel_scalar_focus();}
        if Self::header_discrete(kind){
            if let Some(h)=self.held.as_mut().filter(|h|h.header.is_some()){h.cancelled=true;}
            #[cfg(windows)]self.chooser_native.cancel_held();
        }
    }
    pub(in crate::gui) fn cancel_navigation(&mut self){self.navigation=None;}
    pub(in crate::gui) fn native(&mut self,native:Option<NativeCellScope>){if self.native!=native{
        if self.native.map(|n|(n.session,n.attachment))!=native.map(|n|(n.session,n.attachment))||
            self.native.is_some_and(|n|n.interactive)&&native.is_none_or(|n|!n.interactive){self.chrome_open=None;self.chrome_sorted=None;}

        if self.navigation.as_ref().is_some_and(|nav|native.is_none_or(|n|!nav.matches_native(n))){self.navigation=None;}

        if self.native.map(|n|(n.session,n.attachment,n.geometry_epoch,n.focus_epoch))!=native.map(|n|(n.session,n.attachment,n.geometry_epoch,n.focus_epoch)){self.geometry.clear();
            #[cfg(windows)]{self.window_geometry.clear();self.ordinal_geometry.clear();}
        }
        #[cfg(windows)]if self.native.map(|n|(n.session,n.attachment,n.focus_epoch))!=native.map(|n|(n.session,n.attachment,n.focus_epoch)){let _=self.chooser_native.reset_filter_tail();}
        self.retire();self.native=native;}}
    /// Future scheduler takes each exact detached local slot once; any
    /// actor claim/deny/expiry is independent. Never requeue on stale result.
    #[cfg(windows)]
    fn take_window_receipt(&mut self,name:&str)->Option<crate::host::WindowReceipt>{self.window_receipts.remove(name)}
    /// Exact window-only local revocation; never changes ordinary cell pair,
    /// held physical tail, navigation or existing ordinary Drawn frames.
    #[cfg(windows)]
    pub(in crate::gui) fn clear_window_receipts(&mut self){self.window_receipts.clear();self.ordinal_earned=None;
        if let Some(held)=&mut self.ordinal_held{held.cancelled=true;}
    }
    fn lease(&self,stamp:Stamp,allowed:bool)->Option<NativeLease>{let n=self.native?;if n.attachment!=stamp.attachment||n.geometry_epoch!=stamp.geometry_epoch||n.focus_epoch!=stamp.focus_epoch{return None}
        Some(NativeLease{session:n.session,attachment:n.attachment,scope_epoch:stamp.scope_epoch,geometry_epoch:n.geometry_epoch,focus_epoch:n.focus_epoch,thread:n.thread,interactive:n.interactive&&allowed})}
    fn hit(&self,m:&Marker,point:[f32;2])->Option<Hit>{let f=self.frames.get(&m.table)?;
        if f.stamp!=m.stamp||f.root!=m.root||!f.lease.interactive||!f.cells.get(&m.cell).is_some_and(|r|inside(*r,point)){return None}
        if m.icon.is_some()&&m.band.is_some(){return None}
        let region=if m.band.is_some(){
            let band=&f.bands.get(&m.cell)?.area;
            if band.block_body{return None}
            if inside(band.reserved,point){
                // The full source band, not the art rectangle, reserves this
                // gesture. Missing/clipped/stale art or band never falls back.
                if !band.authorized||!band.visible.is_some_and(|r|inside(r,point)){return None}
                Region::LeadingBand
            }else{Region::Body}
        }else if m.icon.is_some(){
            let icon=f.icons.get(&m.cell)?;
            if icon.block_body{return None}
            if inside(icon.reserved,point){
                // Even partially clipped or not yet drawn art still owns this
                // narrow physical region. Never reinterpret it as a body press.
                if !icon.authorized||!icon.visible.is_some_and(|r|inside(r,point)){return None}
                Region::Icon
            }else{Region::Body}
        }else{Region::Body};
        Some(Hit{marker:m.clone(),lease:f.lease,region})
    }
    fn header_hit(&self,m:&HeaderMarker,p:[f32;2])->Option<HeaderHit>{
        let f=self.frames.get(&m.table)?;
        if !f.lease.interactive||f.stamp!=m.stamp||f.root!=m.root{return None}
        let g=f.headers.get(&m.column)?;
        if &g.marker!=m||!inside(g.rect,p){return None}
        Some(HeaderHit{marker:m.clone(),lease:f.lease,rect:g.rect,path:g.path.clone()})
    }
}
/// Run after each real snapshot refresh, even when no grid remains mounted.
/// A later reappearance of the same key cannot resurrect a retired catalogue.
pub(in crate::gui) fn reconcile_chrome(s:&mut WindowState,reset:bool){
    detail::reconcile(s,reset);
    #[cfg(all(windows,target_pointer_width="64"))]detail_tree::reconcile(s,reset);
    if reset||s.owner_cell_ui.chrome_open.as_ref().is_some_and(|k|!k.current(s)){
        s.owner_cell_ui.chrome_open=None;
    }
    if reset||s.owner_cell_ui.chrome_sorted.as_ref().is_some_and(|k|!k.current(s)){s.owner_cell_ui.chrome_sorted=None;}
    #[cfg(windows)]chrome::reconcile_filter(s,reset);
}
fn inside(r:[f32;4],p:[f32;2])->bool{r.iter().all(|x|x.is_finite())&&p.iter().all(|x|x.is_finite())&&r[2]>0.&&r[3]>0.&&p[0]>=r[0]&&p[0]<r[0]+r[2]&&p[1]>=r[1]&&p[1]<r[1]+r[3]}
fn within_drag(a:[f32;2],b:[f32;2],limits:[f32;2])->bool{
    a.iter().chain(b.iter()).all(|v|v.is_finite())&&(a[0]-b[0]).abs()<=limits[0]&&(a[1]-b[1]).abs()<=limits[1]
}
#[cfg(windows)]
fn drag_limits(scale:f32)->[f32;2]{
    #[link(name="user32")]unsafe extern "system"{fn GetSystemMetricsForDpi(index:i32,dpi:u32)->i32;}
    let scale=scale.max(1.);let dpi=(scale*96.).round() as u32;
    // Actual OS physical drag limits, distinct from the native DBLCLK edge.
    [unsafe{GetSystemMetricsForDpi(68,dpi)}.max(1) as f32/scale,
     unsafe{GetSystemMetricsForDpi(69,dpi)}.max(1) as f32/scale]
}
#[cfg(not(windows))]
fn drag_limits(_scale:f32)->[f32;2]{[0.,0.]}
pub(in crate::gui) fn has_mode(s:&WindowState)->bool{s.nav.tables.values().any(|t|t.source.owner_cell.is_some())}
#[cfg(windows)]pub(in crate::gui) fn poll_filter(s:&mut WindowState,tx:&mut rune::Tx)->bool{chrome::poll_filter(s,tx)}
#[cfg(windows)]pub(in crate::gui) fn filter_start_current(rt:&Runtime<WindowState>)->bool{chrome::filter_start_current(rt)}
#[cfg(windows)]pub(in crate::gui) fn filter_reject_start(rt:&mut Runtime<WindowState>)->bool{chrome::filter_reject_start(rt)}
#[cfg(windows)]
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(in crate::gui) struct FilterInputResult{pub handled:bool,pub admitted:bool}
#[cfg(windows)]
impl FilterInputResult{
    pub(super) fn consumed(handled:bool)->Self{Self{handled,admitted:false}}
}
#[cfg(windows)]
#[derive(Clone,Debug,PartialEq)]
pub(in crate::gui) struct OrdinaryBoundaryFocus{key:String,path:String,model_id:u64,rect:[f32;4],scope:Option<NativeCellScope>}
#[cfg(windows)]pub(in crate::gui) fn filter_ordinary_focus(rt:&Runtime<WindowState>)->Option<OrdinaryBoundaryFocus>{chrome::filter_ordinary_focus(rt)}
#[cfg(windows)]pub(in crate::gui) fn paged_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<(bool,bool)>{chrome::paged_input(rt,e,text,tag)}
#[cfg(windows)]pub(in crate::gui) fn facet_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{chrome::facet_input(rt,e,text,tag)}
#[cfg(windows)]pub(in crate::gui) fn clear_header_source_release(rt:&mut Runtime<WindowState>){
    rt.state.owner_cell_ui.chooser_native.clear_header_source_release();
}
#[cfg(all(windows,target_pointer_width="64"))]pub(in crate::gui) fn c2_live_edge_needed(rt:&Runtime<WindowState>)->bool{detail_tree::live_edge_needed(&rt.state)}
#[cfg(windows)]pub(in crate::gui) fn take_header_source_release(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,tag:u64)
    ->Option<crate::owner_header::HeaderReleasePermit>{chrome::take_header_source_release(rt,e,tag)}
#[cfg(windows)]pub(in crate::gui) fn complete_header_source_release(rt:&mut Runtime<WindowState>,permit:&crate::owner_header::HeaderReleasePermit){
    // Worker retained the exact one-shot source receipt. Revoke local held
    // geometry without invalidating that original worker Drawn; a new actual
    // presentation cannot replace it while Claim/Begin is pending.
    let l=&mut rt.state.owner_cell_ui;
    l.frames.clear();l.first=None;if let Some(h)=l.held.as_mut(){h.cancelled=true;}
    l.clear_window_receipts();l.chooser_native.retire_geometry_after_source_release(permit);rt.invalidate();
}
#[cfg(windows)]pub(in crate::gui) fn calendar_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{chrome::calendar_input(rt,e,text,tag)}
#[cfg(all(windows,target_pointer_width="64"))]pub(in crate::gui) fn body_copy_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<bool>{chrome::body_copy_input(rt,e,text,tag)}
#[cfg(windows)]pub(in crate::gui) fn filter_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,tag:u64)->Option<FilterInputResult>{chrome::filter_input(rt,e,text,tag)}
#[cfg(windows)]pub(in crate::gui) fn has_owner_chrome(s:&WindowState)->bool{s.nav.tables.values().any(|t|t.source.owner_header.is_some())}
#[cfg(windows)]pub(in crate::gui) fn owner_chrome_after_drawn(rt:&mut Runtime<WindowState>,frame:u64){chrome::owner_after_drawn(rt,frame)}
#[cfg(windows)]
pub(in crate::gui) fn has_windows(s:&WindowState)->bool{s.nav.tables.values().any(|t|t.source.owner_cell_window.is_some())}
fn view<'a>(s:&'a WindowState,name:&str)->Option<&'a owner_cell_view::View>{s.nav.tables.get(name)?.source.owner_cell.as_deref()}
mod owner_cell_view{pub(super) use crate::owner_cell::View;}
fn root_key(stamp:ViewStamp,name:&str)->String{super::view::node_key(stamp,name)+"-owner-cell"}
fn marker_key(stamp:Stamp,index:usize,column:usize)->String{format!("{MARK}{}/{}/{}/{}/{}/{}/{}/{}/{}",stamp.generation,stamp.revision,stamp.data_epoch,stamp.scope_epoch,stamp.geometry_epoch,stamp.attachment,stamp.focus_epoch,index,column)}
fn row_extent(p:Option<&Presentation>,index:usize)->Option<(f64,f32)>{
    if let Some(p)=p{p.row_extent(index)}else{Some((f64::from(ROW_H)*index as f64,ROW_H))}
}
#[derive(Clone,Copy,Debug)]
struct CellLayout {icon:Option<[f32;4]>,caption:Option<[f32;4]>}
fn cell_layout(d:&Decoration,w:f32,h:f32)->CellLayout{
    let px=5_f32.min(w*0.25);let py=5_f32.min(h*0.25);
    let aw=(w-2.*px).max(0.);let ah=(h-2.*py).max(0.);
    if d.mode==Mode::Blank{return CellLayout{icon:None,caption:None}}
    if d.mode==Mode::Text{return CellLayout{icon:None,caption:Some([px,py,aw,ah])}}
    let art=f32::from(d.icon_size.unwrap_or(16)).min(aw).min(ah);
    if d.mode==Mode::IconOnly{return CellLayout{icon:(art>=1.).then_some([(w-art)*0.5,(h-art)*0.5,art,art]),caption:None}}
    let gap=f32::from(d.gap.unwrap_or(4)).min((aw-2.).max(0.)/3.);
    let art=art.min((aw-gap).max(0.)/2.);
    if art<1.{return CellLayout{icon:None,caption:Some([px,py,aw,ah])}}
    CellLayout{icon:Some([px,py+(ah-art)*0.5,art,art]),caption:Some([px+art+gap,py,(aw-art-gap).max(0.),ah])}
}
fn cell_colors(d:Option<&Decoration>,active_cell:bool,active_row:bool,normal_bg:u32,normal_ink:u32,selected_bg:u32,selected_ink:u32)->(u32,u32){
    let role=d.and_then(|d|d.colors.as_ref());
    let selected=role.map_or(active_cell,|style|style.selected_scope.selected(active_cell,active_row));
    let (bg,ink)=if selected{(selected_bg,selected_ink)}else{(normal_bg,normal_ink)};
    role.map_or((bg,ink),|style|style.resolved(selected,bg,ink))
}
fn decorated_cell(parent:El,p:&Presentation,d:&Decoration,caption:&str,layout:CellLayout,icon_key:&str,band_key:&str,cell_height:f32,ink:Color,style:TextStyle)->El{
    decorated_body_cell(parent,p,d,caption,layout,icon_key,band_key,cell_height,ink,style,None)
}
fn decorated_body_cell(mut parent:El,p:&Presentation,d:&Decoration,caption:&str,layout:CellLayout,icon_key:&str,band_key:&str,cell_height:f32,ink:Color,style:TextStyle,d1_art:Option<&str>)->El{
    // Decoration is passive in the semantic tree. Explicit pointer icon
    // actions remain one deferred owner-cell receipt, never a nested button.
    parent=parent.label(d.accessible_name.as_deref().unwrap_or(caption).to_owned());
    // A source-authored leading band is geometry, never a second semantic
    // element or painted button. Its actual Drawn rect is independently
    // checked together with required artwork and the topmost parent pick.
    if let Some(region)=d.action_region.as_ref(){
        parent=parent.child(el().key(band_key.to_owned()).test_id(format!("{BAND_MARK}{band_key}"))
            .absolute(0.,0.).size(region.width_dip,cell_height).a11y_hidden().focusable(false));
    }
    if let Some(h)=d.hint.as_ref().filter(|h|h.region==HintRegion::Cell){parent=parent.help(h.text.clone());}
    if let Some([x,y,w,h])=layout.icon{
        if let Some(glyph)=d.icon.as_deref().and_then(|k|p.asset(k)).and_then(|art|crate::icon_paint::custom_symbol(art,w,ink)){
            let glyph=if let Some(key)=d1_art{glyph.key(key.to_owned()).test_id(format!("rune-d1-body-art:{key}"))}else{glyph};
            let mut holder=el().key(icon_key.to_owned()).test_id(format!("{ICON_MARK}{icon_key}"))
                .absolute(x,y).size(w,h).a11y_hidden().focusable(false).child(glyph.inert().a11y_hidden());
            // Only passive tooltip help on this holder. No pointer/focus/press
            // callback, so interactive picking still resolves the parent cell.
            if let Some(hint)=d.hint.as_ref().filter(|h|h.region==HintRegion::Icon){holder=holder.help(hint.text.clone());}
            parent=parent.child(holder);
        }
    }
    if let Some(h)=d.hint.as_ref().filter(|h|h.region==HintRegion::LeadingCenter){
        if let Some((w,hgt))=h.width_dip.zip(h.height_dip){
            // Independent passive hotspot. It does not acquire source action,
            // move focus or need a displayed icon.
            parent=parent.child(el().key(format!("{band_key}-passive-hint")).absolute(0.,(cell_height-hgt)*0.5).size(w,hgt)
                .a11y_hidden().focusable(false).help(h.text.clone()));
        }
    }
    if let Some([x,y,w,h])=layout.caption.filter(|r|r[2]>=1.&&r[3]>=1.){
        let caption=text(caption.to_owned()).absolute(x,y).size(w,h).clip_rounded(0.)
            .font(style).color(ink).inert().a11y_hidden();
        parent=parent.child(if d.wrap{caption.wrap()}else{caption.truncate()});
    }
    parent
}

/// Real retained virtual rows with a sticky column header, one shared XY
/// scroll coordinate space, and the actual themed Rune scrollbar tracks.
/// Unlike an interactive stock grid, no source mutation, implicit sort,
/// range drag, edit or cached clipboard callback is registered.
pub(super) fn control(s:&WindowState,n:&UiNode,size:(f32,f32),spec:Arc<Spec>)->El{
    #[cfg(all(windows,target_pointer_width="64"))]{let context=detail_tree::root(s,n,&spec);control_inner(s,n,size,spec,context)}
    #[cfg(not(all(windows,target_pointer_width="64")))]{control_inner(s,n,size,spec)}
}
fn control_inner(s:&WindowState,n:&UiNode,(w,h):(f32,f32),spec:Arc<Spec>,
    #[cfg(all(windows,target_pointer_width="64"))]tree:Option<detail_tree::Context>)->El{
    let Some(view)=spec.owner_cell.clone() else{return el()};
    let t=s.theme.palette();let name=n.name.clone();let key=root_key(s.snapshot.stamp,&name);
    let key=detail::key_for_child(s,n,&spec).unwrap_or(key);let detail_mount=detail::for_parent(s,n,&spec);
    let catalogue=detail::catalogue(n,&spec);let gutter=if catalogue.is_some(){detail::GUTTER}else{0.};
    let detail_busy=catalogue.as_ref().is_some_and(|c|c.busy());
    #[cfg(all(windows,target_pointer_width="64"))]let key=tree.as_ref().and_then(|t|t.key(s)).unwrap_or(key);
    #[cfg(all(windows,target_pointer_width="64"))]let gutter=tree.as_ref().map_or(gutter,|t|t.gutter());
    #[cfg(all(windows,target_pointer_width="64"))]let detail_busy=detail_busy||tree.is_some()||n.owner_detail_tree_blocked;
    #[cfg(all(windows,target_pointer_width="64"))]let passive_child=tree.as_ref().is_some_and(|t|t.branch());
    #[cfg(not(all(windows,target_pointer_width="64")))]let passive_child=false;
    let window=spec.owner_cell_window.clone();
    if window.as_ref().is_some_and(|p|p.order.extents.intrinsic().is_some()){
        return intrinsic_window_control(s,n,(w,h),spec,&key);
    }
    let absolute_start=window.as_ref().map_or(0,|p|p.range.start as usize);
    let real_count=window.as_ref().map_or(spec.rows.len(),|p|p.order.total as usize);
    let integrated=spec.owner_header.as_deref();
    let preview=if passive_child{None}else{integrated.map(|r|&r.chrome).or_else(||spec.owner_cell_presentation.as_ref().and_then(|p|p.grid_chrome_preview()))};
    let preview_layout=preview.map(|_|chrome::Layout::new(s,w,h));
    let content_width=preview_layout.as_ref().map_or(w.max(0.),|l|l.viewport[0]);
    let total=window.as_ref().map_or_else(||spec.columns.iter().map(|c|c.width).sum::<f32>()+gutter,|p|p.order.width() as f32).max(content_width);
    let body_style=owner_cell_text_style(n);
    let header_style=TextStyle{weight:600.,..body_style};
    let mut root=aria_table(col().key(key.clone()).size(w.max(0.),h.max(0.)).clip_rounded(0.).fill(Color::srgb(t.field)),
        TableRole::Grid,Some(&spec.title),Some(real_count+1),Some(spec.columns.len())).focusable(preview.is_none()&&!passive_child);
    if let Some(active)=view.active.as_ref().filter(|_|preview.is_none()){
        if let (Some(r),Some(c))=(spec.rows.iter().position(|r|r.key==active.row),spec.columns.iter().position(|c|c.key==active.column)){
            root=root.active_descendant(table_cell_key(&key,CellCoord::new(absolute_start+r,c)));
        }
    }
    // The sticky header is an explicit non-command hit barrier: a partially
    // occluded body cell may not steal a release through the header.
    let mut header=row().key(format!("{key}-header")).size(total,ROW_H).fill(Color::srgb(t.panel))
        .on_press(|_:&mut WindowState|{}).focusable(false);
    if preview.is_none(){header=header.sticky_top(0.);}else{header=header.gap(0.);}
    if gutter>0.{header=header.child(el().size(gutter,ROW_H).fill(Color::srgb(t.panel)).inert().a11y_hidden());}
    for (i,c) in spec.columns.iter().enumerate(){
        let owner_sort=integrated.and_then(|r|r.header.sort.iter().find(|t|t.key==c.key));
        let sort=if integrated.is_some(){owner_sort.map(|t|if t.descending{SortDir::Descending}else{SortDir::Ascending})}
            else{(spec.sort==c.key).then_some(if spec.descending{SortDir::Descending}else{SortDir::Ascending})};
        #[cfg(windows)]if let Some(authority)=integrated.filter(|_|!detail_busy){
            let label=owner_sort.map_or_else(||c.label.clone(),|t|format!("{} {}",c.label,if t.descending{"▼"}else{"▲"}));
            if let Some(e)=chrome::resize_header(s,authority,&key,c,&label,header_style,[w,h]).or_else(||chrome::facet_header(s,authority,&key,c,&label,header_style,[w,h])){
                header=header.child(aria_column_header(e,c.label.clone(),sort,Some(i+1)));continue
            }
        }
        let filter=(!passive_child&&window.is_none()).then(||spec.owner_cell_presentation.as_ref().and_then(|p|p.header_filter(i))).flatten();
        let e=if let Some(f)=filter{
            let glyph_key=format!("{key}-filter-{i}");
            let mark=HeaderMarker{table:name.clone(),root:key.clone(),stamp:view.stamp,column:c.key.clone(),key:glyph_key.clone()};
            // A real logical-DIP funnel: no font/glyph asset dependency. The
            // selected fill + contrasting ink shows owner committed state.
            let (bg,ink)=if f.active{(t.selected,t.selected_ink)}else{(t.panel,t.icon)};
            let funnel=col().size(14.,14.).gap(0.).center()
                .child(el().size(14.,2.).fill(Color::srgb(ink)))
                .child(el().size(10.,3.).fill(Color::srgb(ink)))
                .child(el().size(6.,3.).fill(Color::srgb(ink)))
                .child(el().size(3.,6.).fill(Color::srgb(ink)))
                .inert().a11y_hidden();
            let glyph=el().key(glyph_key.clone()).test_id(format!("{HEADER_FILTER_MARK}{glyph_key}"))
                .size(HEADER_FILTER_WIDTH,ROW_H).fill(Color::srgb(bg)).clip_rounded(0.).center()
                .label(f.accessible_name.clone()).help(f.accessible_name.clone()).data(mark)
                // Native pointer classifier owns the local request; no stock
                // press, keyboard or automation invocation callback.
                .on_press(|_:&mut WindowState|{}).focusable(false).child(funnel);
            row().size(c.width,ROW_H).gap(0.).clip_rounded(0.)
                .child(el().size((c.width-HEADER_FILTER_WIDTH).max(0.),ROW_H).padding(5.).clip_rounded(0.)
                    .child(text(c.label.as_str()).font(header_style).color(Color::srgb(t.muted)).truncate()))
                .child(glyph)
        }else{
            let label=owner_sort.map_or_else(||c.label.clone(),|t|format!("{} {}",c.label,if t.descending{"▼"}else{"▲"}));
            el().size(c.width,ROW_H).padding(5.).clip_rounded(0.)
                .child(text(label).font(header_style).color(Color::srgb(t.muted)).truncate())
        };
        let e=if preview.is_some(){e.help(c.label.clone())}else{e};
        let e=if let Some(h)=integrated{if detail_busy{e.read_only(true).disabled(true)}else{chrome::sort_marker(e,h,&key,c)}}else{e};
        #[cfg(all(windows,target_pointer_width="64"))]
        let e=if i==0{if let Some(t)=tree.as_ref().filter(|t|t.branch()){t.clear_header(s,e,&key,c.width,ROW_H)}else{e}}else{e};
        header=header.child(aria_column_header(e,c.label.clone(),sort,Some(i+1)));
    }
    header=aria_row(header,None,Some(1),None);
    let header_stack=if let Some(p)=preview{
        let filters=chrome::filter_row(s,&key,(total-gutter).max(0.),&spec.columns,p,body_style,integrated.filter(|_|!detail_busy),[w,h]);
        let filters=if gutter>0.{row().size(total,chrome::FILTER_H).gap(0.).fill(Color::srgb(t.panel)).child(el().size(gutter,chrome::FILTER_H).inert().a11y_hidden()).child(filters)}else{filters};
        col().key(format!("{key}-chrome-stack")).size(total,ROW_H+chrome::FILTER_H).gap(0.)
            .sticky_top(0.).fill(Color::srgb(t.panel))
            .on_press(|_:&mut WindowState|{}).focusable(false).role("group").label("Grid header and filters")
            .child(header).child(filters)
    }else{header};
    let colors=(t.row,t.row_alt,t.selected,t.ink,t.selected_ink);
    let rows=spec.clone();let row_keys=spec.clone();let rk=key.clone();let root_key=key.clone();let vm=view.clone();
    let version=s.nav.tables.get(&name).map_or(0,|v|v.revision);
    let version=if catalogue.is_some(){s.snapshot.stamp.generation()}else if detail::key_for_child(s,n,&spec).is_some(){view.stamp.revision}else{version};
    #[cfg(all(windows,target_pointer_width="64"))]let version=if tree.is_some(){s.snapshot.stamp.generation()}else{version};
    #[cfg(all(windows,target_pointer_width="64"))]let row_tree=tree.clone();
    let visual=spec.owner_cell_presentation.clone();let detail_row=detail_mount.clone();let row_catalogue=catalogue.clone();
    let read_only_preview=preview.is_some()||passive_child;
    let build_row=move |state:&WindowState,index|{
                let Some(row_data)=rows.rows.get(index) else{return el()};
                let absolute=absolute_start+index;
                let extent=if let Some(window)=rows.owner_cell_window.as_ref(){window.order.row_extent(absolute as u64).map(|(top,h)|(top,h as f32))}
                    else{row_extent(rows.owner_cell_presentation.as_deref(),index)};
                let Some((_,height))=extent else{return el()};
                let row_key=table_row_key(&root_key,&row_data.key);
                let expanded=detail_row.as_ref().filter(|m|m.occurrence()==row_data.key.as_str()&&detail::current_mount(state).is_some_and(|v|v.lease()==m.lease()));
                let expanded_here=expanded.is_some();
                #[cfg(all(windows,target_pointer_width="64"))]let expanded_here=expanded_here||row_tree.as_ref().is_some_and(|t|t.mounted_current(state,&row_data.key));
                let body_key=if expanded_here{format!("{row_key}-master")}else{row_key.clone()};
                let mut body=row().key(body_key).size(total,height);
                if let (Some(c),Some(h))=(row_catalogue.as_deref(),rows.owner_header.as_deref()){body=body.child(detail::chevron(state,h,c,&row_data.key,&root_key,height));}
                #[cfg(all(windows,target_pointer_width="64"))]if let Some(t)=row_tree.as_ref().filter(|t|t.gutter()>0.){body=body.child(t.chevron(state,&row_data.key,&root_key,height));}
                for (i,c) in rows.columns.iter().enumerate(){
                    let cell=Cell{row:row_data.key.clone(),column:c.key.clone()};let selected=vm.active.as_ref()==Some(&cell);
                    let normal=if absolute%2==0{colors.0}else{colors.1};
                    let cell_key=table_cell_key(&root_key,CellCoord::new(absolute,i));
                    let decor=rows.owner_cell_presentation.as_deref().and_then(|p|Some((p,p.cell(index,i)?)));
                    // Source color state can explicitly follow the stable
                    // active row; semantic selected remains the exact cell.
                    let active_row=vm.active.as_ref().is_some_and(|a|a.row==cell.row);
                    #[cfg(all(windows,target_pointer_width="64"))]let (selected,active_row)=rows.owner_header.as_deref().and_then(|h|body_actions::selected(h,&cell)).unwrap_or((selected,active_row));
                    #[cfg(all(windows,target_pointer_width="64"))]let (selected,active_row)=row_tree.as_ref().and_then(|t|t.selected(&cell.row,&cell.column)).unwrap_or((selected,active_row));
                    let (color,ink)=cell_colors(decor.map(|(_,d)|d),selected,active_row,normal,colors.3,colors.2,colors.4);
                    let ink=Color::srgb(ink);
                    let layout=decor.map(|(_,d)|cell_layout(d,c.width,height));
                    let icon_key=format!("{cell_key}-owner-icon");
                    let band_key=format!("{cell_key}-owner-band");
                    let art=layout.and_then(|l|l.icon).map(|local|IconMarker{key:icon_key.clone(),local,cell_size:[c.width,height]});
                    let icon=decor.and_then(|(_,d)|d.icon_action.then(||art.clone())).flatten();
                    let band=decor.and_then(|(_,d)|d.action_region.as_ref()).map(|region|BandMarker{
                        key:band_key.clone(),local:[0.,0.,region.width_dip,height],
                        cell_size:[c.width,height],requires_art:region.requires_art,art:art.clone()});
                    #[cfg(all(windows,target_pointer_width="64"))]let body_marker=if !detail_busy{rows.owner_header.as_ref().and_then(|h|body_actions::marker(h,&cell,decor,layout,&icon_key,[c.width,height]))}else{None};
                    #[cfg(all(windows,target_pointer_width="64"))]let d1_art=body_marker.as_ref().and_then(|m|m.art_key()).map(str::to_owned);
                    #[cfg(not(all(windows,target_pointer_width="64")))]let d1_art:Option<String>=None;
                    let mark=Marker{table:name.clone(),root:root_key.clone(),stamp:vm.stamp,cell,icon,band};
                    let e=el().key(cell_key.clone()).size(c.width,height).fill(Color::srgb(color)).clip_rounded(0.).focusable(false);
                    // The explicit internal preview has no owner-cell marker
                    // and therefore cannot acquire native or keyboard authority.
                    let e=if read_only_preview{e}else{e
                        .test_id(marker_key(vm.stamp,absolute,i)).data(mark)
                        .on_press(|_:&mut WindowState|{})};
                    #[cfg(all(windows,target_pointer_width="64"))]let e=if let Some((m,h))=body_marker.zip(rows.owner_header.as_deref()){chrome::mark_body_cell(e,h,cell_key.clone(),m)}else{e};
                    #[cfg(all(windows,target_pointer_width="64"))]let e=if let Some(t)=row_tree.as_ref().filter(|t|t.branch()){
                        t.selection_cell(state,e,&row_data.key,&c.key,cell_key)
                    }else{e};
                    let value=row_data.cells.get(i).map_or("",String::as_str);
                    let e=if let (Some((p,d)),Some(layout))=(decor,layout){if let Some(key)=d1_art.as_deref(){decorated_body_cell(e,p,d,value,layout,&icon_key,&band_key,height,ink,body_style,Some(key))}else{decorated_cell(e,p,d,value,layout,&icon_key,&band_key,height,ink,body_style)}}
                        else{e.padding(5.).child(text(value).font(body_style).color(ink).truncate())};
                    body=body.child(aria_cell_selected(e,true,Some(i+1),None,Some(selected)));
                }
                let body=aria_row(body,None,Some(absolute+2),None);
                if let Some(m)=expanded{return detail::expanded_row(state,m,row_key,body,total,content_width,height);}
                #[cfg(all(windows,target_pointer_width="64"))]if let Some(t)=row_tree.as_ref().filter(|t|t.mounted_current(state,&row_data.key)){
                    return t.expanded_row(state,&row_data.key,row_key,body,total,content_width,height)
                }body
            };
    let body=if let Some(window)=window{
        // Only canonical host admitted extent/range can reach this branch.
        // A broken internal snapshot gets no hit/ordinary table fallback.
        let Ok(body)=sparse_window::sparse_body(&key,&window.order,window.range,total,view.stamp.data_epoch,move |_:&WindowState,i|Cow::Owned(table_row_key(&rk,&row_keys.rows[i].key)),build_row)else{return el()};body
    }else{
        let body_key=format!("{key}-rows");let body_key=detail_mount.as_ref().map_or(body_key.clone(),|m|format!("{body_key}-detail-{}",m.lease()));
        let body=col().key(body_key).w(total).growth(rune::GrowthSpec::default())
            .virtual_rows(spec.rows.len(),ROW_H,move |_:&WindowState,i|Cow::Owned(table_row_key(&rk,&row_keys.rows[i].key)),build_row).virtual_rows_version(version);
        let c1_heights=|mut b:El|{
            if let Some(m)=detail_mount{
                let rows=spec.clone();let occurrence=m.occurrence().to_owned();
                b=b.virtual_row_heights(move |_:&WindowState,index|row_extent(visual.as_deref(),index).map(|(_,h)|h+if rows.rows.get(index).is_some_and(|r|r.key==occurrence){detail::EXTENT}else{0.})).virtual_row_heights_version(view.stamp.data_epoch);
            }else if let Some(p)=visual{
                b=b.virtual_row_heights(move |_:&WindowState,index|p.row_extent(index).map(|(_,height)|height)).virtual_row_heights_version(view.stamp.data_epoch);
            }b
        };
        #[cfg(all(windows,target_pointer_width="64"))]{
            if let Some(t)=tree{
                // Direct descendants only: grandchildren live within their
                // parent's own child viewport, never duplicated root extent.
                let rows=spec.clone();let own_visual=spec.owner_cell_presentation.clone();
                body.virtual_row_heights(move |state:&WindowState,index|row_extent(own_visual.as_deref(),index).map(|(_,h)|h+if rows.rows.get(index).is_some_and(|r|t.mounted_current(state,&r.key)){detail_tree::EXTENT}else{0.})).virtual_row_heights_version(version)
            }else{c1_heights(body)}
        }
        #[cfg(not(all(windows,target_pointer_width="64")))]{c1_heights(body)}
    };
    let content=col().key(format!("{key}-content")).w(total).child(header_stack).child(body);
    let content=if preview.is_some(){content.gap(0.)}else{content};
    let observe=key.clone();
    let viewport=col().key(format!("{key}-viewport")).w_full().min_h(0.).scroll_xy().child(content)
        .on_scroll_offset_state(move |s:&mut WindowState,pos,tx|{tx.live_only();s.owner_cell_ui.scrolls.insert(observe.clone(),pos);});
    if let (Some(p),Some(layout))=(preview,preview_layout){
        // The paired Kit gutter is positioned beside its actual viewport.
        // Explicitly reserve both strips: the preset alone does not resize it.
        let bar=ScrollBarStyle::windows(s.theme.kit()).gutter().always_visible();
        // The paired scroll-area wrapper is a child of the horizontal chrome
        // row. grow(0) is not a fixed basis in Rune: it sets flex-basis=0 and
        // grow=0, collapsing the whole viewport despite its explicit width.
        // Keep the default fixed placement and move it to the wrapper.
        let viewport=viewport.size(layout.viewport[0],layout.viewport[1])
            .scroll_bars_xy_styled(bar.track_offset(ROW_H+chrome::FILTER_H,0.),bar.horizontal());
        return chrome::compose_owned(s,&n.name,&key,root,viewport,p,&view.stamp,layout,body_style,integrated)
    }
    let bar=ScrollBarStyle::windows(s.theme.kit()).inside().always_visible();
    root.child(viewport.grow(1.).scroll_bars_xy_styled(bar.track_offset(ROW_H,0.),bar.horizontal()))
}

const ORDINAL_FOOTER:f32=26.;
#[derive(Clone,Debug,PartialEq,Eq)]
struct OrdinalControlMarker{table:String,root:String,stamp:intrinsic::IntrinsicStamp,action:crate::owner_cell_window::ordinal::OrdinalMove}
#[cfg(windows)]
#[derive(Clone)]
struct OrdinalHeld{control:Option<OrdinalControlProof>,prior:Option<Arc<crate::owner_cell_window::ordinal::OrdinalDrawn>>,tag:u64,point:[f32;2],drag:[f32;2],time:u64,arrived:Instant,cancelled:bool}
#[cfg(windows)]
struct OrdinalEarned{control:OrdinalControlProof,up:[f32;2],prior:Arc<crate::owner_cell_window::ordinal::OrdinalDrawn>,tag:u64,arrived:Instant}
#[cfg(windows)]
#[derive(Clone,Debug,PartialEq)]
struct OrdinalControlProof{marker:OrdinalControlMarker,path:String,rect:[f32;4]}
fn ordinal_control_key(root:&str,action:crate::owner_cell_window::ordinal::OrdinalMove)->String{
    use crate::owner_cell_window::ordinal::OrdinalMove::*;let suffix=match action{NextRecord=>"next",PreviousRecord=>"prev",NextPage=>"next-page",PreviousPage=>"prev-page"};format!("{root}-ordinal-{suffix}")
}
/// Real local intrinsic rows and horizontal same-space header. Explicit
/// ordinal scroll controls do not claim total pixel extent, native keyboard
/// FocusNextPage, edit/copy/business callbacks, or unknown source art.
fn intrinsic_window_control(s:&WindowState,n:&UiNode,(w,h):(f32,f32),spec:Arc<Spec>,key:&str)->El{
    use crate::owner_cell_window::ordinal::OrdinalMove::*;
    if w<=0.||h<=ROW_H+ORDINAL_FOOTER{return el()}
    let Ok(page)=intrinsic::IntrinsicPage::from_canonical(spec.clone())else{return el()};
    let t=s.theme.palette();let total=spec.columns.iter().map(|c|f64::from(c.width)).sum::<f64>() as f32;let total=total.max(w);
    let Ok(body)=intrinsic::intrinsic_body_layout::<WindowState>(&page,key,[w,h-ROW_H-ORDINAL_FOOTER],t,false)else{return el()};
    let mut header=row().key(format!("{key}-header")).size(total,ROW_H).fill(Color::srgb(t.panel));
    for (i,c) in spec.columns.iter().enumerate(){
        let sort=(spec.sort==c.key).then_some(if spec.descending{SortDir::Descending}else{SortDir::Ascending});
        header=header.child(aria_column_header(el().size(c.width,ROW_H).padding(5.).clip_rounded(0.)
            .child(text(c.label.as_str()).font(TextStyle::new(13.,600.)).color(Color::srgb(t.muted)).truncate()),c.label.clone(),sort,Some(i+1)));
    }
    let viewport=col().key(format!("{key}-intrinsic-horizontal")).size(w,h-ORDINAL_FOOTER).gap(0.).scroll_x().clip_rounded(0.)
        .child(col().w(total).gap(0.).child(aria_row(header,None,Some(1),None)).child(body));
    // No vertical scroll track: unseen row heights are explicitly unknown.
    // Use ordinary real semantic controls for bounded record/page intent.
    let mut footer=row().key(format!("{key}-ordinal-controls")).size(w,ORDINAL_FOOTER).gap(0.);
    for (action,label) in [(PreviousPage,"Previous page"),(PreviousRecord,"Previous record"),(NextRecord,"Next record"),(NextPage,"Next page")]{
        let mark=OrdinalControlMarker{table:n.name.clone(),root:key.to_owned(),stamp:page.stamp(),action};
        let control=el().key(ordinal_control_key(key,action)).size(w/4.,ORDINAL_FOOTER).fill(Color::srgb(t.panel)).clip_rounded(0.)
            .data(mark).label(label).on_press(|_:&mut WindowState|{}).focusable(false)
            .child(text(label).font(TextStyle::new(10.,500.)).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden());
        footer=footer.child(control);
    }
    aria_table(col().key(key.to_owned()).size(w,h).gap(0.).clip_rounded(0.).fill(Color::srgb(t.field)),TableRole::Grid,Some(&spec.title),Some(page.position().total as usize+1),Some(spec.columns.len()))
        .focusable(true).child(viewport.scroll_bar_styled(ScrollBarStyle::windows(s.theme.kit()).gutter().always_visible().horizontal())).child(footer)
}
fn scroll_proof(rt:&Runtime<WindowState>,root:&str)->Option<ScrollProof>{
    let observed=rt.state.owner_cell_ui.scrolls.get(root)?;
    let key=format!("{root}-viewport");let (viewport,opacity)=rt.presented(&key)?;
    let (x,y)=rt.scroll_offset_f64(&key)?;
    let offset=[x,y];let max=observed.max.map(f64::from);
    if opacity<=0.||observed.direction!=rune::Direction::Ltr||viewport[2]<=0.||viewport[3]<=0.||
        !viewport.iter().all(|x|x.is_finite())||!max.iter().all(|x|x.is_finite()&&*x>=0.)||
        (observed.drawn[0]-viewport[2]).abs()>0.5||(observed.drawn[1]-viewport[3]).abs()>0.5||
        !near_offset(offset,observed.offset.map(f64::from)){return None}
    Some(ScrollProof{offset,max,viewport})
}
fn picked(rt:&Runtime<WindowState>,p:[f32;2])->Option<Marker>{rt.element_at_with(p[0],p[1],Pick::new().interactive(true))?.data::<Marker>().cloned()}
fn picked_header(rt:&Runtime<WindowState>,p:[f32;2])->Option<HeaderMarker>{rt.element_at_with(p[0],p[1],Pick::new().interactive(true))?.data::<HeaderMarker>().cloned()}
fn header_visual_point(rt:&Runtime<WindowState>,m:&HeaderMarker,path:&str,p:[f32;2])->bool{
    let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
    if !stack.first().is_some_and(|top|in_subtree(path,top.path())&&top.data::<HeaderMarker>()==Some(m)){return false}
    rt.element_at_with(p[0],p[1],Pick::new().interactive(true)).is_some_and(|hit|hit.path()==path&&hit.key()==Some(m.key.as_str())&&hit.data::<HeaderMarker>()==Some(m))
}
fn current_header_hit(rt:&Runtime<WindowState>,m:&HeaderMarker,p:[f32;2])->Option<HeaderHit>{
    let h=rt.state.owner_cell_ui.header_hit(m,p)?;
    if !rt.presented(&h.marker.key).is_some_and(|(r,o)|r==h.rect&&o>0.)||!header_visual_point(rt,&h.marker,&h.path,p){return None}
    Some(h)
}
/// Exact retained path ancestry, never key-prefix resemblance.
fn in_subtree(parent:&str,path:&str)->bool{
    path==parent||path.strip_prefix(parent).is_some_and(|rest|rest.starts_with('/'))
}
fn descendant(parent:&str,path:&str)->bool{path!=parent&&in_subtree(parent,path)}
fn overlapping(a:[f32;4],b:[f32;4])->bool{
    a.iter().chain(b.iter()).all(|v|v.is_finite())&&a[2]>0.&&a[3]>0.&&b[2]>0.&&b[3]>0.&&
    a[0]<b[0]+b[2]&&b[0]<a[0]+a[2]&&a[1]<b[1]+b[3]&&b[1]<a[1]+a[3]
}
/// The interactive pick alone skips inert/transparent foreign visual layers.
/// Require the actual unskipped visual top AND exact interactive parent.
fn strict_band_visual_point<S:'static>(rt:&Runtime<S>,key:&str,path:&str,marker:&Marker,p:[f32;2])->bool{
    let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
    if !stack.first().is_some_and(|top|in_subtree(path,top.path())&&top.data::<Marker>()==Some(marker)){return false}
    rt.element_at_with(p[0],p[1],Pick::new().interactive(true)).is_some_and(|hit|hit.path()==path&&hit.key()==Some(key)&&hit.data::<Marker>()==Some(marker))
}
/// A genuine complete band must not be obscured anywhere by a foreign
/// painted surface, text, inert/transparent holder, sticky item or tooltip.
/// The actual paint order is authoritative, not source declaration order.
/// Match the pinned runtime's drawn_above_node ordering, including its
/// normal no-overlay present-walk fallback (an empty layer tape is not
/// evidence of occlusion). Foreign overlapping unknown nodes still fail closed.
fn band_paint_positions<S:'static>(rt:&Runtime<S>)->HashMap<usize,usize>{
    let order=rt.core().paint.layer_paint_order();
    if order.is_empty(){
        rt.core().tree.walk_present().chain(rt.core().tree.exiting_slots())
            .enumerate().map(|(p,i)|(i,p)).collect()
    }else{
        order.iter().enumerate().map(|(p,i)|(*i as usize,p)).collect()
    }
}
/// Unknown overlapping foreign visual paths conservatively fail closed.
fn strict_band_uncovered<S:'static>(rt:&Runtime<S>,parent:&rune::ElementInfo,band:[f32;4],
    elements:&[rune::ElementInfo],positions:&HashMap<usize,usize>)->bool{
    let Some(index)=rt.core().node_index(&parent.path) else{return false};
    let Some(&position)=positions.get(&index) else{return false};
    let edges=[band[0],band[1],band[0]+band[2],band[1]+band[3]];
    // Pinned runtime's actual occluder probe excludes the parent's own
    // descendants; includes painted foreign surfaces, tooltip/drag overlays.
    if !rt.core().drawn_above_node(index,edges).is_empty(){return false}
    // That surface probe intentionally omits text and icons. Conservatively
    // use the actual retained element/paint order for foreign geometry,
    // including passive/inert layers; own ancestors/descendants are allowed.
    !elements.iter().any(|other|{
        if in_subtree(&parent.path,&other.path)||in_subtree(&other.path,&parent.path)||!overlapping(band,other.visible){return false}
        rt.core().node_index(&other.path).and_then(|i|positions.get(&i)).is_none_or(|p|*p>position)
    })
}
fn strict_band_point_current(rt:&Runtime<WindowState>,marker:&Marker,p:[f32;2])->bool{
    let Some(b)=rt.state.owner_cell_ui.frames.get(&marker.table).and_then(|f|f.bands.get(&marker.cell)) else{return false};
    b.area.authorized&&rt.presented(&b.parent_key).is_some_and(|(rect,o)|rect==b.parent_rect&&o>0.)&&
        strict_band_visual_point(rt,&b.parent_key,&b.parent_path,marker,p)
}
fn window_cells(rt:&Runtime<WindowState>)->HashMap<String,Geometry>{
    let mut result=HashMap::<String,Geometry>::new();let mut duplicates=HashSet::new();
    let elements=rt.elements();let mut icon_elements=HashMap::new();let mut band_elements=HashMap::new();
    // Build actual paint positions only if this frame has a new band marker.
    // Legacy icon/body paths do not gain this extra work.
    let positions:HashMap<usize,usize>=if elements.iter().any(|e|e.test_id.as_deref().is_some_and(|s|s.starts_with(BAND_MARK)||s.starts_with(HEADER_FILTER_MARK))){
        band_paint_positions(rt)
    }else{HashMap::new()};
    // A passive holder never becomes an interactive Pick target. Collect its
    // actual drawn rect by unique key/test marker, independently of the cell.
    for e in &elements{
        if !e.exiting&&e.test_id.as_deref().is_some_and(|s|s.starts_with(ICON_MARK)){
            if let Some(key)=e.key.as_deref(){icon_elements.entry(key).and_modify(|v|*v=None).or_insert(Some(e));}
        }
        if !e.exiting&&e.test_id.as_deref().is_some_and(|s|s.starts_with(BAND_MARK)){
            if let Some(key)=e.key.as_deref(){band_elements.entry(key).and_modify(|v|*v=None).or_insert(Some(e));}
        }
    }
    for e in &elements{
        if e.exiting||e.inert||e.disabled||e.visible[2]<=0.||e.visible[3]<=0.||e.layer_opacity<=0.||!e.test_id.as_deref().is_some_and(|s|s.starts_with(MARK)){continue}
        let Some(key)=e.key.as_deref() else{continue};
        if !rt.presented(key).is_some_and(|(rect,opacity)|rect==e.rect&&opacity>0.){continue}
        let [x,y,w,h]=e.visible;
        let Some(m)=picked(rt,[x+w*0.5,y+h*0.5]) else{continue};
        let Some(v)=view(&rt.state,&m.table) else{continue};
        if m.stamp!=v.stamp||!rt.element_at_with(x+w*0.5,y+h*0.5,Pick::new().interactive(true)).is_some_and(|p|p.key()==Some(key)){continue}
        if duplicates.contains(&m.table){continue}
        let g=result.entry(m.table.clone()).or_insert_with(||Geometry{root:m.root.clone(),cells:HashMap::new(),icons:HashMap::new(),bands:HashMap::new(),headers:HashMap::new()});
        if g.root!=m.root||g.cells.insert(m.cell.clone(),e.visible).is_some(){result.remove(&m.table);duplicates.insert(m.table);continue}
        if let Some(icon)=m.icon.as_ref(){
            // The authored local box is solely a fail-closed reservation; the
            // actual Drawn holder and clipping are necessary to authorize it.
            let [ix,iy,iw,ih]=icon.local;let reserved=[e.rect[0]+ix,e.rect[1]+iy,iw,ih];
            let parent_exact=(e.rect[2]-icon.cell_size[0]).abs()<=0.25&&(e.rect[3]-icon.cell_size[1]).abs()<=0.25;
            let mut proof=IconGeometry{reserved,visible:None,authorized:false,block_body:!parent_exact};
            if let Some(Some(visual))=icon_elements.get(icon.key.as_str()){
                let test_id=format!("{ICON_MARK}{}",icon.key);
                let identity_exact=visual.test_id.as_deref()==Some(test_id.as_str())&&
                    visual.rect.iter().zip(reserved).all(|(a,b)|(a-b).abs()<=0.25);
                let drawn=identity_exact&&!visual.disabled&&visual.layer_opacity>0.&&
                    rt.presented(&icon.key).is_some_and(|(r,opacity)|r==visual.rect&&opacity>0.);
                if drawn{
                    proof.reserved=visual.rect;proof.visible=Some(visual.visible);
                    let [vx,vy,vw,vh]=visual.visible;
                    proof.authorized=parent_exact&&visual.visible==visual.rect&&vw>0.&&vh>0.&&
                        vx>=e.visible[0]&&vy>=e.visible[1]&&vx+vw<=e.visible[0]+e.visible[2]&&vy+vh<=e.visible[1]+e.visible[3]&&
                        picked(rt,[vx+vw*0.5,vy+vh*0.5]).is_some_and(|hit|hit.table==m.table&&hit.cell==m.cell&&hit.stamp==m.stamp);
                }else if !identity_exact{proof.block_body=true;}
            }
            g.icons.insert(m.cell.clone(),proof);
        }
        if let Some(band)=m.band.as_ref(){
            // Local authored width is only a reservation. Both the current
            // real full parent and the actual unoccluded clicked part matter;
            // clipped/absent/wrong holder cannot authorize a body fallback.
            let [bx,by,bw,bh]=band.local;
            let reserved=[e.rect[0]+bx,e.rect[1]+by,bw,bh];
            let parent_exact=(e.rect[2]-band.cell_size[0]).abs()<=0.25&&(e.rect[3]-band.cell_size[1]).abs()<=0.25&&
                rt.element_at_with(x+w*0.5,y+h*0.5,Pick::new().interactive(true)).is_some_and(|hit|hit.path()==e.path&&hit.key()==Some(key)&&hit.data::<Marker>()==Some(&m));
            let mut proof=IconGeometry{reserved,visible:None,authorized:false,block_body:!parent_exact};
            let contains=|outer:[f32;4],inner:[f32;4]|outer.iter().chain(inner.iter()).all(|v|v.is_finite())&&outer[2]>0.&&outer[3]>0.&&inner[2]>0.&&inner[3]>0.&&
                inner[0]>=outer[0]&&inner[1]>=outer[1]&&inner[0]+inner[2]<=outer[0]+outer[2]&&inner[1]+inner[3]<=outer[1]+outer[3];
            if let Some(Some(visual))=band_elements.get(band.key.as_str()){
                let test_id=format!("{BAND_MARK}{}",band.key);
                let identity_exact=visual.test_id.as_deref()==Some(test_id.as_str())&&descendant(&e.path,&visual.path)&&visual.rect.iter().zip(reserved).all(|(a,b)|(a-b).abs()<=0.25);
                let drawn=identity_exact&&!visual.disabled&&visual.layer_opacity>0.&&rt.presented(&band.key).is_some_and(|(r,opacity)|r==visual.rect&&opacity>0.);
                if drawn{
                    proof.reserved=visual.rect;proof.visible=Some(visual.visible);
                    // No artless action is accepted in this wave. Required
                    // artwork must exist as an exact fully drawn passive
                    // holder, fully contained in this leading band.
                    let art_ok=band.requires_art&&band.art.as_ref().is_some_and(|art|{
                        let Some(Some(holder))=icon_elements.get(art.key.as_str()) else{return false};
                        let [ix,iy,iw,ih]=art.local;
                        let expected=[e.rect[0]+ix,e.rect[1]+iy,iw,ih];
                        let mark=format!("{ICON_MARK}{}",art.key);
                        holder.test_id.as_deref()==Some(mark.as_str())&&descendant(&e.path,&holder.path)&&!holder.disabled&&holder.layer_opacity>0.&&
                            holder.rect.iter().zip(expected).all(|(a,b)|(a-b).abs()<=0.25)&&holder.visible==holder.rect&&
                            contains(visual.rect,holder.rect)&&contains(e.visible,holder.rect)&&
                            rt.presented(&art.key).is_some_and(|(r,opacity)|r==holder.rect&&opacity>0.)&&
                            strict_band_visual_point(rt,key,&e.path,&m,[holder.rect[0]+holder.rect[2]*0.5,holder.rect[1]+holder.rect[3]*0.5])
                    });
                    let [vx,vy,vw,vh]=visual.visible;
                    proof.authorized=parent_exact&&art_ok&&visual.visible==visual.rect&&contains(e.visible,visual.rect)&&
                        strict_band_uncovered(rt,e,visual.rect,&elements,&positions)&&
                        strict_band_visual_point(rt,key,&e.path,&m,[vx+vw*0.5,vy+vh*0.5]);
                }else if !identity_exact{proof.block_body=true;}
            }
            g.bands.insert(m.cell,BandGeometry{area:proof,parent_key:key.to_owned(),parent_path:e.path.clone(),parent_rect:e.rect});
        }
    }
    // Header proof is collected independently of body rows, including genuine
    // 0 x N. Require actual full retained rect, no clipped/foreign painted region,
    // exact interactive pick and current immutable owner metadata.
    let mut header_counts=HashMap::<&str,usize>::new();
    for e in &elements{if !e.exiting&&e.test_id.as_deref().is_some_and(|s|s.starts_with(HEADER_FILTER_MARK)){
        if let Some(key)=e.key.as_deref(){*header_counts.entry(key).or_default()+=1}
    }}
    let mut seen_headers=HashSet::new();
    for e in &elements{
        if e.exiting||e.inert||e.disabled||e.layer_opacity<=0.||e.visible!=e.rect||
            !e.test_id.as_deref().is_some_and(|s|s.starts_with(HEADER_FILTER_MARK)){continue}
        let Some(key)=e.key.as_deref()else{continue};
        let [x,y,w,h]=e.rect;if (w-HEADER_FILTER_WIDTH).abs()>0.25||(h-ROW_H).abs()>0.25{continue}
        if !rt.presented(key).is_some_and(|(r,o)|r==e.rect&&o>0.){continue}
        let point=[x+w*0.5,y+h*0.5];
        let Some(m)=picked_header(rt,point)else{continue};
        if m.key!=key||header_counts.get(key)!=Some(&1)||!seen_headers.insert((m.table.clone(),m.column.clone())){duplicates.insert(m.table.clone());result.remove(&m.table);continue}
        if duplicates.contains(&m.table){continue}
        let Some(table)=rt.state.nav.tables.get(&m.table)else{continue};
        let Some(v)=table.source.owner_cell.as_ref()else{continue};
        if table.source.owner_cell_window.is_some()||v.stamp!=m.stamp||root_key(rt.state.snapshot.stamp,&m.table)!=m.root{continue}
        let Some(i)=table.source.columns.iter().position(|c|c.key==m.column)else{continue};
        if !table.source.owner_cell_presentation.as_ref().is_some_and(|p|p.header_filter(i).is_some_and(|f|f.column==m.column)){continue}
        if !strict_band_uncovered(rt,e,e.rect,&elements,&positions)||!header_visual_point(rt,&m,&e.path,point){continue}
        let g=result.entry(m.table.clone()).or_insert_with(||Geometry{root:m.root.clone(),cells:HashMap::new(),icons:HashMap::new(),bands:HashMap::new(),headers:HashMap::new()});
        if g.root!=m.root||g.headers.insert(m.column.clone(),HeaderGeometry{marker:m.clone(),path:e.path.clone(),rect:e.rect}).is_some(){result.remove(&m.table);duplicates.insert(m.table);}
    }
    result
}
/// Actual retained body clip of the windowed table, not any row's hit or
/// a guessed font extent. The pinned Kit XY wrapper puts both inside tracks
/// under the same exact scrollbar-area parent as the viewport.
#[cfg(windows)]
fn window_viewports(rt:&Runtime<WindowState>)->HashMap<String,WindowGeometry>{
    let mut out=HashMap::new();if !has_windows(&rt.state){return out}
    let elements=rt.elements();let positions=band_paint_positions(rt);
    fn unique<'a>(elements:&'a[rune::ElementInfo],key:&str)->Option<&'a rune::ElementInfo>{
        let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));let e=found.next()?;
        (found.next().is_none()&&!e.inert&&!e.disabled&&e.layer_opacity>0.&&e.opacity>0.).then_some(e)
    }
    fn exact(rt:&Runtime<WindowState>,e:&rune::ElementInfo)->bool{
        e.key.as_deref().is_some_and(|k|rt.presented(k).is_some_and(|(r,o)|r==e.rect&&o>0.))
    }
    for (name,table) in &rt.state.nav.tables{
        let Some(header)=table.source.owner_cell_window.as_ref()else{continue};
        if header.order.extents.intrinsic().is_some(){continue}
        let root=root_key(rt.state.snapshot.stamp,name);let key=format!("{root}-viewport");
        let (Some(parent),Some(viewport),Some(head),Some(scroll))=(unique(&elements,&root),unique(&elements,&key),unique(&elements,&format!("{root}-header")),scroll_proof(rt,&root))else{continue};
        if !exact(rt,parent)||!exact(rt,viewport)||!exact(rt,head)||!descendant(&parent.path,&viewport.path)||!descendant(&viewport.path,&head.path)||
            scroll.viewport!=viewport.rect||(head.rect[1]-viewport.rect[1]).abs()>0.25||head.rect[3]!=ROW_H||
            (scroll.max[0]-(header.order.width()-f64::from(viewport.rect[2])).max(0.)).abs()>0.25{continue}
        let Some((area,_))=viewport.path.rsplit_once('/') else{continue};
        if !descendant(&parent.path,area){continue}
        let left=viewport.visible[0].max(viewport.rect[0]);let top=viewport.visible[1].max(head.rect[1]+head.rect[3]);
        let mut right=(viewport.visible[0]+viewport.visible[2]).min(viewport.rect[0]+viewport.rect[2]);
        let mut bottom=(viewport.visible[1]+viewport.visible[3]).min(viewport.rect[1]+viewport.rect[3]);
        // Always-visible inside tracks are actual visual blockers. Missing or
        // ambiguous required live track invalidates this body observation.
        let mut bad=false;
        for (axis,track_key) in [(0,"scroll-bar-x"),(1,"scroll-bar")]{
            let mut tracks=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(track_key)&&e.path.rsplit_once('/').is_some_and(|(a,_)|a==area));
            let track=tracks.next();if tracks.next().is_some(){bad=true;break}
            let Some(track)=track else{if scroll.max[axis]>0.25{bad=true;}continue};
            if track.opacity<=0.||track.layer_opacity<=0.||track.visible[2]<=0.||track.visible[3]<=0.{if scroll.max[axis]>0.25{bad=true;}continue}
            // Track keys are scoped within this exact wrapper, not globally
            // unique across widgets; actual element rect/paint path is used.
            if !track.rect.iter().chain(track.visible.iter()).all(|v|v.is_finite()){bad=true;break}
            if overlapping([left,top,(right-left).max(0.),(bottom-top).max(0.)],track.visible){
                if axis==0{bottom=bottom.min(track.visible[1]);}else{right=right.min(track.visible[0]);}
            }
        }
        if bad||right<=left||bottom<=top{continue}
        let body=[left,top,right-left,bottom-top];
        if !strict_band_uncovered(rt,parent,body,&elements,&positions){continue}
        out.insert(name.clone(),WindowGeometry{scroll,body});
    }out
}
/// True means actual visible cell geometry changed and the owning Session must
/// increment the native geometry epoch BEFORE any new authoritative frame.
/// This method is called only on a successful LayerHost Drawn.
pub(in crate::gui) fn after_drawn(rt:&mut Runtime<WindowState>)->bool{
    let geometry=window_cells(rt);
    let changed=!rt.state.owner_cell_ui.geometry.is_empty()&&rt.state.owner_cell_ui.geometry!=geometry;
    #[cfg(windows)]let changed={
        let windows=window_viewports(rt);
        let changed=changed||(!rt.state.owner_cell_ui.window_geometry.is_empty()&&rt.state.owner_cell_ui.window_geometry!=windows);
        rt.state.owner_cell_ui.window_geometry=windows;changed
    };
    if changed{
        // One additional materialization transition is permitted only when
        // this actual frame proves the exact requested physical viewport
        // offset and intended key. Never follow arbitrary geometry changes.
        let keep_nav=rt.state.owner_cell_ui.navigation.as_ref().is_some_and(|nav|
            !nav.expired()&&!nav.materialization_fence&&
            geometry.get(&nav.table).is_some_and(|g|g.root==nav.root&&g.cells.contains_key(&nav.cell))&&
            scroll_proof(rt,&nav.root).is_some_and(|p|nav.matches_scroll(p))&&
            view(&rt.state,&nav.table).is_some_and(|v|v.stamp==Stamp{geometry_epoch:nav.expected_geometry,..nav.stamp})&&
            focused_table(rt).as_deref()==Some(nav.table.as_str()));
        let l=&mut rt.state.owner_cell_ui;l.geometry=geometry;l.retire();
        if keep_nav{
            if let Some(nav)=l.navigation.as_mut(){
                if let Some(next)=nav.expected_geometry.checked_add(1){nav.expected_geometry=next;nav.materialization_fence=true}
                else{l.navigation=None}
            }
        }else{l.navigation=None}
        return true
    }
    rt.state.owner_cell_ui.geometry=geometry.clone();
    let client=rt.state.client.clone();let origin=rt.state.snapshot.stamp;
    let mut frames=HashMap::new();
    for (name,g) in geometry{
        // Staged window cache has no public business/input route yet. Do not
        // use legacy frame authority even though real cells are rendered.
        if rt.state.nav.tables.get(&name).is_some_and(|t|t.source.owner_cell_window.is_some()){continue}
        let Some(v)=view(&rt.state,&name).cloned() else{continue};
        let Some(lease)=rt.state.owner_cell_ui.lease(v.stamp,v.interactive) else{continue};
        if !lease.interactive{continue}
        let scroll=scroll_proof(rt,&g.root);
        let unchanged=rt.state.owner_cell_ui.frames.get(&name).is_some_and(|f|f.stamp==v.stamp&&f.lease==lease&&f.cells==g.cells&&f.icons==g.icons&&f.bands==g.bands&&f.headers==g.headers&&f.accepted_first==v.accepted_first&&f.scroll==scroll);
        if unchanged||client.owner_cell_presented(name.clone(),origin,v.stamp,lease,g.cells.keys().cloned().collect(),g.icons.iter().filter(|(_,i)|i.authorized).map(|(c,_)|c.clone()).collect(),g.bands.iter().filter(|(_,b)|b.area.authorized).map(|(c,_)|c.clone()).collect(),g.headers.keys().cloned().collect()).is_ok(){
            frames.insert(name,Frame{stamp:v.stamp,lease,root:g.root,cells:g.cells,icons:g.icons,bands:g.bands,headers:g.headers,accepted_first:v.accepted_first,scroll});
        }
    }
    rt.state.owner_cell_ui.frames=frames;
    let live_keys:HashSet<_>=rt.state.nav.tables.iter().filter(|(_,t)|t.source.owner_cell.is_some()).map(|(n,_)|root_key(rt.state.snapshot.stamp,n)).collect();
    rt.state.owner_cell_ui.scrolls.retain(|k,_|live_keys.contains(k));
    if let Some(nav)=rt.state.owner_cell_ui.navigation.take(){
        let frame=rt.state.owner_cell_ui.frames.get(&nav.table).cloned();
        let current=view(&rt.state,&nav.table).is_some_and(|v|v.stamp==Stamp{geometry_epoch:nav.expected_geometry,..nav.stamp});
        let waiting_for_geometry=view(&rt.state,&nav.table).is_some_and(|v|v.stamp.geometry_epoch<nav.expected_geometry&&
            v.stamp==Stamp{geometry_epoch:v.stamp.geometry_epoch,..nav.stamp});
        if !nav.expired()&&(current||waiting_for_geometry)&&focused_table(rt).as_deref()==Some(nav.table.as_str()){
            if let Some(f)=frame.filter(|f|nav.matches_frame(f)&&current){
                if f.cells.contains_key(&nav.cell){
                    let h=Hit{marker:Marker{table:nav.table,root:f.root,stamp:f.stamp,cell:nav.cell,icon:None,band:None},lease:f.lease,region:Region::Body};
                    let _=propose_at(rt,&h,Gesture::Select,Some(nav.arrived));
                }else{rt.state.owner_cell_ui.navigation=Some(nav);}
            }else if waiting_for_geometry&&rt.state.owner_cell_ui.native.is_some_and(|n|nav.matches_native(n)){
                rt.state.owner_cell_ui.navigation=Some(nav);
            }
        }
    }
    false
}

/// Independent read-cache observation after a successful stable native
/// Drawn. Even a true off-page inert spacer with zero actual cell markers
/// may produce the one exact passive request. No source callback/ABI yet.
#[cfg(windows)]
pub(in crate::gui) fn window_after_drawn(rt:&mut Runtime<WindowState>,epoch:WindowDrawnEpoch)->bool{
    let Some(native)=rt.state.owner_cell_ui.native_scope()else{return false};
    if epoch.activation==0||epoch.frame==0{return false}
    let origin=rt.state.snapshot.stamp;let client=rt.state.client.clone();
    // Actual successful retained intrinsic geometry, independent of pixel
    // viewport or fake prefix. Any real reflow retires old proof and demands
    // new native geometry epoch/actual Drawn before owner read authority.
    let ordinal=ordinal_viewports(rt,native,epoch);
    let old=&rt.state.owner_cell_ui.ordinal_geometry;
    let changed=!old.is_empty()&&(old.len()!=ordinal.len()||old.iter().any(|(name,d)|ordinal.get(name).is_none_or(|new|!d.same_geometry(new))));
    rt.state.owner_cell_ui.ordinal_geometry=ordinal;
    if changed{rt.state.owner_cell_ui.clear_window_receipts();return true}
    let earned=rt.state.owner_cell_ui.ordinal_earned.take();
    let mut observed=Vec::new();
    for (name,g) in &rt.state.owner_cell_ui.window_geometry{
        let Some(v)=view(&rt.state,name)else{continue};
        if rt.state.owner_cell_ui.lease(v.stamp,v.interactive).is_none(){continue}
        let d=crate::owner_cell_window::Drawn{binding:crate::owner_cell_window::Binding{session:native.session,attachment:native.attachment,thread:native.thread},
            activation:epoch.activation,viewport_epoch:native.geometry_epoch,input_epoch:epoch.input,focus_epoch:native.focus_epoch,frame:epoch.frame,
            viewport:g.scroll.viewport.map(f64::from),body_clip:g.body.map(f64::from),offset:g.scroll.offset,max:g.scroll.max,visible:true,focused:native.interactive};
        observed.push((name.clone(),client.owner_window_drawn(name.clone(),origin,d)));
    }
    for (name,d) in &rt.state.owner_cell_ui.ordinal_geometry{
        let mut result=client.owner_window_ordinal_drawn(name.clone(),origin,d.clone());
        if let Some(intent)=earned.as_ref().filter(|i|i.control.marker.table==*name){
            let same=epoch.input==intent.tag&&d.input_epoch==intent.tag&&d.frame>intent.prior.frame&&d.binding==intent.prior.binding&&
                d.activation==intent.prior.activation&&d.viewport_epoch==intent.prior.viewport_epoch&&d.focus_epoch==intent.prior.focus_epoch&&d.focused&&d.view==intent.prior.view&&
                d.same_geometry(&intent.prior)&&intent.arrived.elapsed()<Duration::from_secs(2)&&
                ordinal_control_at(rt,intent.up).as_ref()==Some(&intent.control);
            if same&&result.is_ok(){
                // One earned real ordinal control release, validated again on
                // actual new Drawn. No source callback while in frame.
                result=client.owner_window_ordinal_request(name.clone(),origin,d.clone(),intent.control.marker.action,intent.tag,intent.arrived)
                    .map(|offer|crate::host::WindowObservation{pending:offer.as_ref().map(crate::host::WindowReceipt::serial),offer});
            }
        }
        observed.push((name.clone(),result));
    }
    // Remove local slots for disappeared geometry or failed scope. Retire
    // only that exact owned still-unclaimed actor offer (if still current).
    let checked:HashSet<_>=observed.iter().map(|(name,_)|name.as_str()).collect();
    let unchecked=rt.state.owner_cell_ui.window_receipts.keys().filter(|name|!checked.contains(name.as_str())).cloned().collect::<Vec<_>>();
    for name in unchecked{if let Some(old)=rt.state.owner_cell_ui.take_window_receipt(&name){let _=client.owner_window_decline(name,old);}}
    for (name,result) in observed{
        match result{
            Ok(status)=>{
                let prior=rt.state.owner_cell_ui.window_receipts.get(&name).map(crate::host::WindowReceipt::serial);
                if prior.is_some()&&prior!=status.pending{rt.state.owner_cell_ui.take_window_receipt(&name);}
                // Only genuinely new actor offers are installed; same pending
                // serial returned as status never re-inserts a consumed slot.
                if let Some(r)=status.offer{rt.state.owner_cell_ui.window_receipts.insert(name,r);}
            }
            Err(_)=>{if let Some(old)=rt.state.owner_cell_ui.take_window_receipt(&name){let _=client.owner_window_decline(name,old);}}
        }
    }false
}
/// Real current intrinsic table body under exact own root. Actual font and
/// clipping/foreground are independently sampled here; no source text clone.
#[cfg(windows)]
fn ordinal_viewports(rt:&Runtime<WindowState>,native:NativeCellScope,epoch:WindowDrawnEpoch)->HashMap<String,Arc<crate::owner_cell_window::ordinal::OrdinalDrawn>>{
    let mut out=HashMap::new();let elements=rt.elements();let positions=band_paint_positions(rt);
    for (name,t) in &rt.state.nav.tables{
        if !t.source.owner_cell_window.as_ref().is_some_and(|w|w.order.extents.intrinsic().is_some()){continue}
        let Some(v)=view(&rt.state,name)else{continue};if rt.state.owner_cell_ui.lease(v.stamp,v.interactive).is_none(){continue}
        let Ok(page)=intrinsic::IntrinsicPage::from_canonical(t.source.clone())else{continue};let key=root_key(rt.state.snapshot.stamp,name);
        let scope=intrinsic::IntrinsicScope{binding:crate::owner_cell_window::Binding{session:native.session,attachment:native.attachment,thread:native.thread},
            activation:epoch.activation,viewport_epoch:native.geometry_epoch,focus_epoch:native.focus_epoch,input_epoch:epoch.input,frame:epoch.frame,focused:native.interactive};
        let Ok(proof)=intrinsic::IntrinsicProof::presented(rt,&page,&key,scope)else{continue};
        let Ok(d)=proof.ordinal_drawn(rt,&page,scope)else{continue};
        let mut roots=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));let Some(root)=roots.next()else{continue};
        if roots.next().is_some()||!rt.presented(&key).is_some_and(|(r,o)|r==root.rect&&o>0.)||!strict_band_uncovered(rt,root,d.body,&elements,&positions){continue}
        // Actual horizontal header and body are from one same retained
        // scroll container. Never count an uncovered body behind header.
        let header_key=format!("{key}-header");let body_key=format!("{key}-intrinsic-body");
        let (Some(h),Some(body))=(rt.presented(&header_key).map(|x|x.0),rt.presented(&body_key).map(|x|x.0))else{continue};
        if (h[0]-body[0]).abs()>0.25||(h[2]-body[2]).abs()>0.25||h[3]!=ROW_H||(h[1]+h[3]-body[1]).abs()>0.25{continue}
        let horizontal=format!("{key}-intrinsic-horizontal");let Some(vp)=elements.iter().find(|e|!e.exiting&&e.key.as_deref()==Some(horizontal.as_str()))else{continue};
        let Some((area,_))=vp.path.rsplit_once('/')else{continue};
        let tracks=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some("scroll-bar")&&e.path.rsplit_once('/').is_some_and(|(a,_)|a==area)).collect::<Vec<_>>();
        if tracks.len()>1||tracks.iter().any(|e|e.opacity>0.&&e.layer_opacity>0.&&overlapping(e.visible,d.body)){continue}
        out.insert(name.clone(),d);
    }out
}
pub(in crate::gui) enum Route {
    Legacy,Handled,Geometry,GeometryHandled,
    // A genuine local B1 focus/operator Up (or exact retained release)
    // needs its actual focus Drawn before another native key may arrive.
    #[cfg(windows)] FilterFocusFrame,
}
/// Use actual OS double-click policy, not an arbitrary hard-coded interval.
#[cfg(windows)]fn double_time()->u64{#[link(name="user32")]unsafe extern "system"{fn GetDoubleClickTime()->u32;}u64::from(unsafe{GetDoubleClickTime()}).max(1)}
#[cfg(not(windows))]fn double_time()->u64{500}
fn propose(rt:&mut Runtime<WindowState>,h:&Hit,g:Gesture)->Result<Option<u64>,Code>{
    propose_at(rt,h,g,None)
}
fn propose_at(rt:&mut Runtime<WindowState>,h:&Hit,g:Gesture,arrival:Option<Instant>)->Result<Option<u64>,Code>{
    rt.state.client.owner_cell_offer(h.marker.table.clone(),rt.state.snapshot.stamp,h.marker.stamp,h.lease,h.marker.cell.clone(),g,arrival)
}
fn focused_table(rt:&Runtime<WindowState>)->Option<String>{
    let focus=rt.presented_focus_key()?;
    rt.state.nav.tables.iter().find(|(name,t)|t.source.owner_cell.is_some()&&root_key(rt.state.snapshot.stamp,name)==focus).map(|(n,_)|n.clone())
}
fn copy_chord(text:&str,mods:u32)->bool{(text.eq_ignore_ascii_case("c")||text=="с"||text=="С")&&mods&15==2}
fn keyboard(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str)->Route{
    let Some(name)=focused_table(rt) else{return Route::Legacy};
    let mods=e.input.modifiers;
    let copy=copy_chord(text,mods);
    let enter=text=="Enter"&&mods&15==0;
    let nav=matches!(text,"ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown")&&mods&15==0;
    if !(copy||enter||nav){return Route::Legacy}
    rt.state.owner_cell_ui.first=None;
    let Some(frame)=rt.state.owner_cell_ui.frames.get(&name).cloned() else{return Route::Handled};
    let Some(v)=view(&rt.state,&name).cloned() else{return Route::Handled};
    let Some(table)=rt.state.nav.tables.get(&name) else{return Route::Handled};
    let gesture=if enter{if mods&16!=0||!v.capabilities.enter{return Route::Handled}Gesture::Enter}
      else if copy{if mods&16!=0||!v.capabilities.copy{return Route::Handled}Gesture::Copy}
      else{Gesture::Select};
    let cell=if nav{
        let current=v.active.as_ref().and_then(|c|Some((table.source.rows.iter().position(|r|r.key==c.row)?,table.source.columns.iter().position(|col|col.key==c.column)?)));
        if let Some((r,c))=current {
            let next=match text{"ArrowLeft"=>c.checked_sub(1).map(|n|(r,n)),"ArrowRight"=>c.checked_add(1).map(|n|(r,n)),"ArrowUp"=>r.checked_sub(1).map(|n|(n,c)),"ArrowDown"=>r.checked_add(1).map(|n|(n,c)),_=>None};
            next.and_then(|(r,c)|Some(Cell{row:table.source.rows.get(r)?.key.clone(),column:table.source.columns.get(c)?.key.clone()}))
        }else{table.source.rows.iter().find_map(|r|table.source.columns.iter().find_map(|c|{let cell=Cell{row:r.key.clone(),column:c.key.clone()};frame.cells.contains_key(&cell).then_some(cell)}))}
    }else{v.active};
    if let Some(cell)=cell{
        if frame.cells.contains_key(&cell){
            let h=Hit{marker:Marker{table:name,root:frame.root,stamp:frame.stamp,cell,icon:None,band:None},lease:frame.lease,region:Region::Body};let _=propose(rt,&h,gesture);
        }else if nav{
            let Some(r)=table.source.rows.iter().position(|r|r.key==cell.row) else{return Route::Handled};
            let Some(c)=table.source.columns.iter().position(|c|c.key==cell.column) else{return Route::Handled};
            let Some(next)=frame.lease.geometry_epoch.checked_add(1) else{return Route::Handled};
            let Some(scroll)=frame.scroll else{return Route::Handled};
            // The immutable source page has exact row extents and column
            // widths. Plan one scoped XY instant scroll from its last Drawn
            // offset/range. Only a new actual visible cell can be offered.
            let Some((row_top,row_height))=row_extent(table.source.owner_cell_presentation.as_deref(),r) else{return Route::Handled};
            let row_center=f64::from(ROW_H)+row_top+f64::from(row_height)*0.5;
            let col_center=table.source.columns[..c].iter().map(|v|f64::from(v.width)).sum::<f64>()+f64::from(table.source.columns[c].width)*0.5;
            let vh=f64::from(scroll.viewport[3]);let vw=f64::from(scroll.viewport[2]);
            let mut target=scroll.offset;
            if row_center<scroll.offset[1]+f64::from(ROW_H)||row_center>scroll.offset[1]+vh-4.{
                target[1]=(row_center-(vh+f64::from(ROW_H))*0.5).clamp(0.,scroll.max[1]);
            }
            if col_center<scroll.offset[0]+4.||col_center>scroll.offset[0]+vw-8.{
                target[0]=(col_center-vw*0.5).clamp(0.,scroll.max[0]);
            }
            // If the intended cell is not hit-eligible even at the current
            // offset, do not synthesize a selection or a no-op reveal.
            if near_offset(target,scroll.offset){return Route::Handled}
            let root=frame.root.clone();let viewport_key=format!("{root}-viewport");
            rt.state.owner_cell_ui.navigation=Some(Navigation{table:name,root,cell,stamp:frame.stamp,lease:frame.lease,expected_geometry:next,arrived:Instant::now(),
                expected_offset:target,viewport:scroll.viewport,materialization_fence:false});
            rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(viewport_key,target[0],target[1]);});
            return Route::GeometryHandled
        }
    }Route::Handled
}
/// Preserve only the exact previous first gesture for a potential second
/// physical Down. The actor will independently validate whether it is its
/// current unclaimed/accepted first (never trust the caller serial alone).
pub(in crate::gui) fn continuation_keep(rt:&Runtime<WindowState>,e:&crate::RuneEmbedInputV2)->Option<(String,u64)>{
    if e.input.kind!=2||e.flags&2==0||e.origin!=1||e.button!=1||e.input.modifiers!=0||rt.pointer_captured(){return None}
    let l=&rt.state.owner_cell_ui;if l.held.is_some(){return None}
    let first=l.first.as_ref()?;let point=[e.input.x,e.input.y];
    let hit=l.hit(&picked(rt,point)?,point)?;let now=e.native_time_ms;
    (hit.same_incarnation(&first.hit)&&now>=first.up&&
        now.checked_sub(first.time).is_some_and(|d|d<=double_time())).then(||(hit.marker.table,first.serial))
}
/// Exact actual local ordinal control hit, not a source row/number, with
/// unskipped visual top and a unique genuine fully visible control rect.
#[cfg(windows)]
fn ordinal_control_at(rt:&Runtime<WindowState>,p:[f32;2])->Option<OrdinalControlProof>{
    let hit=rt.element_at_with(p[0],p[1],Pick::new().interactive(true))?;
    let m=hit.data::<OrdinalControlMarker>()?;let key=ordinal_control_key(&m.root,m.action);
    if hit.key()!=Some(key.as_str())||!rt.elements_at_with(p[0],p[1],Pick::new().transparent(true)).first().is_some_and(|top|in_subtree(hit.path(),top.path())&&top.data::<OrdinalControlMarker>()==Some(m)){return None}
    let elements=rt.elements();let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str()));let e=found.next()?;
    if found.next().is_some()||e.path!=hit.path()||e.inert||e.disabled||e.opacity<=0.||e.layer_opacity<=0.||e.rect!=e.visible||!inside(e.rect,p)||
        !rt.presented(&key).is_some_and(|(r,o)|r==e.rect&&o>0.){return None}
    let source=&rt.state.nav.tables.get(&m.table)?.source;let header=source.owner_cell_window.as_ref()?;let layout=header.order.extents.intrinsic()?;
    if m.stamp!=(intrinsic::IntrinsicStamp{order:header.order.stamp,page:header.version,layout_epoch:layout.layout_epoch}){return None}
    Some(OrdinalControlProof{marker:m.clone(),path:e.path.clone(),rect:e.rect})
}
#[cfg(windows)]
fn ordinal_owned_pick(rt:&Runtime<WindowState>,p:[f32;2])->Option<OrdinalControlMarker>{
    rt.element_at_with(p[0],p[1],Pick::new().interactive(true))?.data::<OrdinalControlMarker>().cloned()
}
/// Actual native first pointer-only ordinal scroll controls. Preserve exact
/// held capture/tail and never reinterpret denied control as a source cell.
#[cfg(windows)]
fn ordinal_input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,scale:f32,tag:u64)->Option<Route>{
    let kind=e.input.kind;let p=[e.input.x,e.input.y];
    if kind==5&&rt.state.owner_cell_ui.ordinal_held.is_some(){
        rt.state.owner_cell_ui.ordinal_earned=None;
        rt.state.owner_cell_ui.ordinal_held=None;rt.state.owner_cell_ui.ordinal_suppressed_tail=true;return Some(Route::Handled)
    }
    if kind==1{if let Some(held)=&mut rt.state.owner_cell_ui.ordinal_held{
        if e.flags&1==0||!within_drag(held.point,p,held.drag){held.cancelled=true}return Some(Route::Handled)
    }}
    if kind==2{
        if let Some(held)=&mut rt.state.owner_cell_ui.ordinal_held{held.cancelled=true;return Some(Route::Handled)}
        rt.state.owner_cell_ui.ordinal_suppressed_tail=false;
        let marker=ordinal_owned_pick(rt,p)?;
        if rt.pointer_captured()||rt.state.owner_cell_ui.held.is_some(){return None}
        let actual=ordinal_control_at(rt,p);
        let prior=rt.state.owner_cell_ui.ordinal_geometry.get(&marker.table).cloned().filter(|d|d.focused&&d.view==marker.stamp.page&&
            rt.state.owner_cell_ui.native_scope().is_some_and(|n|n.interactive&&n.session==d.binding.session&&n.attachment==d.binding.attachment&&n.geometry_epoch==d.viewport_epoch&&n.focus_epoch==d.focus_epoch));
        let valid=actual.as_ref().is_some_and(|p|p.marker==marker)&&prior.is_some()&&tag!=0&&e.origin==1&&e.button==1&&e.input.modifiers==0;
        rt.state.owner_cell_ui.ordinal_held=Some(OrdinalHeld{control:actual,prior,tag,point:p,drag:drag_limits(scale),time:e.native_time_ms,arrived:Instant::now(),cancelled:!valid});
        return Some(Route::Handled)
    }
    if kind==3{
        if std::mem::take(&mut rt.state.owner_cell_ui.ordinal_suppressed_tail){return Some(Route::Handled)}
        let held=rt.state.owner_cell_ui.ordinal_held.take();
        let Some(held)=held else{return if ordinal_owned_pick(rt,p).is_some()&&!rt.pointer_captured(){Some(Route::Handled)}else{None}};
        let actual=ordinal_control_at(rt,p);
        if held.cancelled||e.origin!=1||e.button!=1||e.flags&1==0||e.input.modifiers!=0||!within_drag(held.point,p,held.drag)||
            tag<=held.tag||e.native_time_ms.checked_sub(held.time).is_none()||actual.is_none()||actual!=held.control||held.arrived.elapsed()>=Duration::from_secs(2){return Some(Route::Handled)}
        if let (Some(prior),Some(control))=(held.prior,actual){
            // Native Up earns at most one candidate; source read is only
            // requested after fresh actual Drawn of same layout/scope.
            rt.state.owner_cell_ui.ordinal_earned=Some(OrdinalEarned{control,up:p,prior,tag:held.tag,arrived:held.arrived});rt.invalidate();
        }
        return Some(Route::Handled)
    }
    None
}
/// Actual V2 input arrives after session/sequence validation, before legacy
/// Rune Press/DoublePress dispatch. An owner-cell held tail is exclusive.
#[cfg(windows)]pub(in crate::gui) fn cancel_stale_resize(rt:&mut Runtime<WindowState>,capture_released:bool){chrome::cancel_stale_resize(rt,capture_released);}
pub(in crate::gui) fn input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,scale:f32,_tag:u64)->Route{
    if rt.state.owner_cell_ui.native.is_none(){return Route::Legacy}
    rt.state.owner_cell_ui.cancel_header_on_discrete(e.input.kind);
    #[cfg(windows)]if let Some(route)=chrome::owner_input(rt,e,scale,_tag){return route}
    #[cfg(windows)]if rt.state.owner_cell_ui.ordinal_held.is_some()||rt.state.owner_cell_ui.ordinal_suppressed_tail||has_windows(&rt.state){
        if let Some(route)=ordinal_input(rt,e,scale,_tag){return route}
    }
    let p=[e.input.x,e.input.y];let kind=e.input.kind;
    if kind==7&&e.origin==3{return keyboard(rt,e,text)}
    if kind==5{
        let l=&mut rt.state.owner_cell_ui;
        l.retire();if l.held.take().is_some(){l.suppressed_tail=true}
        return Route::Legacy
    }
    let header_marker=picked_header(rt,p);let header=header_marker.as_ref().and_then(|m|current_header_hit(rt,m,p));
    let marker=picked(rt,p);
    let hit=marker.as_ref().and_then(|m|rt.state.owner_cell_ui.hit(m,p))
        .filter(|h|h.region!=Region::LeadingBand||strict_band_point_current(rt,&h.marker,p));
    let stock=rt.pointer_captured();
    let inside_table=marker.is_some()||header_marker.is_some()||rt.state.owner_cell_ui.geometry.values().any(|g|rt.presented(&g.root).is_some_and(|(r,_)|inside(r,p)));
    if kind==6 {
        if inside_table{rt.state.owner_cell_ui.retire();return Route::Geometry}return Route::Legacy
    }
    if kind==1 {
        if let Some(h)=rt.state.owner_cell_ui.held.as_mut(){if e.flags&1==0||!within_drag(h.point,p,h.drag){h.cancelled=true;}return Route::Handled}
        return Route::Legacy
    }
    if kind==2 {
        let l=&mut rt.state.owner_cell_ui;
        if let Some(held)=l.held.as_mut(){held.cancelled=true;l.first=None;return Route::Handled}
        // An actual new primary Down after native capture cancellation starts
        // a fresh gesture. A cancelled tail never becomes a stock release.
        l.suppressed_tail=false;
        if stock{l.first=None;return Route::Legacy}
        if header_marker.is_some(){
            l.first=None;
            let valid=header.is_some()&&e.origin==1&&e.button==1&&e.input.modifiers==0&&_tag!=0;
            // The owned glyph reservation consumes the tail even when clipped,
            // stale, a double marker, or otherwise not authorized. No body focus.
            l.held=Some(Held{hit:None,header:header.clone(),point:p,drag:drag_limits(scale),time:e.native_time_ms,tag:_tag,arrived:Instant::now(),cancelled:!valid||e.flags&2!=0,second:None});
            return Route::Handled
        }
        if marker.is_none(){l.first=None;if inside_table{l.retire();return Route::Geometry}return Route::Legacy}
        l.interval=double_time();let now=e.native_time_ms;let mut second=None;
        let valid=hit.is_some()&&e.origin==1&&e.button==1&&e.input.modifiers==0;
        if let (Some(h),Some(f))=(hit.as_ref(),l.first.take()){
            if valid&&e.flags&2!=0&&h.same_incarnation(&f.hit)&&now>=f.up&&now.checked_sub(f.time).is_some_and(|d|d<=l.interval){second=Some(f.serial)}
        }
        l.held=Some(Held{hit:hit.clone(),header:None,point:p,drag:drag_limits(scale),time:now,tag:_tag,arrived:Instant::now(),cancelled:!valid,second});
        if let Some(h)=hit.filter(|_|valid){let key=h.marker.root;rt.update(|_,tx|tx.focus(key,false));}
        return Route::Handled
    }
    if kind==3 {
        if std::mem::take(&mut rt.state.owner_cell_ui.suppressed_tail){return Route::Handled}
        let held=rt.state.owner_cell_ui.held.take();
        let Some(held)=held else{return if (marker.is_some()||header_marker.is_some())&&!stock{Route::Handled}else{Route::Legacy}};
        if held.cancelled||e.origin!=1||e.button!=1||e.flags&1==0||e.input.modifiers!=0||!within_drag(held.point,p,held.drag){return Route::Handled}
        if let Some(down)=held.header{
            if _tag<=held.tag||e.native_time_ms<held.time||held.arrived.elapsed()>=Duration::from_secs(2)||header.as_ref()!=Some(&down){return Route::Handled}
            let _=rt.state.client.owner_cell_offer_header_filter(down.marker.table,rt.state.snapshot.stamp,down.marker.stamp,down.lease,down.marker.column,held.arrived);
            return Route::Handled
        }
        let (Some(down),Some(up))=(held.hit,hit) else{return Route::Handled};
        if !down.same_incarnation(&up){return Route::Handled}
        let Some(duration)=e.native_time_ms.checked_sub(held.time) else{return Route::Handled};
        let short=duration<=rt.state.owner_cell_ui.interval;
        let Some(v)=view(&rt.state,&up.marker.table).cloned() else{return Route::Handled};
        // A first owner selection may complete between the second Down/Up.
        // Only its exact accepted serial and cell can attest that revision-only
        // transition. Any other view mutation invalidates the physical pair.
        if down.marker.stamp!=up.marker.stamp&&
            !(held.second.is_some_and(|id|v.accepted_first==Some(id))&&v.active.as_ref()==Some(&up.marker.cell)){
            return Route::Handled
        }
        if !short&&held.second.is_some(){
            // A long-held second click is a new single, not a deferred double.
            // Retire only unclaimed old offers; an in-flight source is never reentered.
            if rt.state.client.owner_cell_native_boundary(up.lease.session,up.lease.attachment,None).is_err(){return Route::Handled}
        }
        let gesture=if up.region==Region::Icon{
            // An explicitly actionable icon is a one-use pointer-only source
            // operation. It cannot become a body press or arm a double.
            if !v.capabilities.press{return Route::Handled}Gesture::PressIcon
        }else if up.region==Region::LeadingBand{
            // One exact pointer-only source-region release; never arm double.
            if !v.capabilities.press{return Route::Handled}Gesture::PressRegion
        }else if !v.capabilities.press{Gesture::Select}else if short&&v.capabilities.double&&held.second.is_some(){Gesture::Double{first:held.second.unwrap()}}else{Gesture::Press{arm:short&&v.capabilities.double}};
        if let Ok(Some(serial))=propose(rt,&up,gesture){if matches!(gesture,Gesture::Press{arm:true}){rt.state.owner_cell_ui.first=Some(First{hit:up,time:held.time,up:e.native_time_ms,serial});}}
        return Route::Handled
    }
    Route::Legacy
}
/// V1/manual input cannot authorize an opted-in owner command or clear a
/// strict owned capture tail through ordinary stock handlers.
pub(in crate::gui) fn untrusted(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV1,text:&str)->bool{
    rt.state.owner_cell_ui.cancel_header_on_discrete(e.kind);
    #[cfg(windows)]if chrome::owner_untrusted(rt,e){return true}
    #[cfg(windows)]if matches!(e.kind,1..=3|5|6)&& (rt.state.owner_cell_ui.ordinal_held.is_some()||rt.state.owner_cell_ui.ordinal_suppressed_tail||has_windows(&rt.state)&&ordinal_owned_pick(rt,[e.x,e.y]).is_some()){
        rt.state.owner_cell_ui.clear_window_receipts();
        if e.kind==5&&rt.state.owner_cell_ui.ordinal_held.take().is_some(){rt.state.owner_cell_ui.ordinal_suppressed_tail=true;}
        return true
    }
    if matches!(e.kind,2|5|6|7|9|10|12){rt.state.owner_cell_ui.cancel_navigation();}
    if matches!(e.kind,7|8)&&focused_table(rt).is_some()&&(matches!(text,"Enter"|"ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown")||copy_chord(text,e.modifiers)){rt.state.owner_cell_ui.first=None;return true}
    let strict=matches!(e.kind,1..=3|6)&&(picked(rt,[e.x,e.y]).is_some()||picked_header(rt,[e.x,e.y]).is_some());
    let l=&mut rt.state.owner_cell_ui;
    if (l.held.is_some()||l.suppressed_tail)&&matches!(e.kind,1..=3){l.retire();return true}
    if strict{l.retire();return true}false
}

#[cfg(test)]
#[test]
fn owner_cell_copy_chord_preserves_actual_unicode_keys(){
    for key in ["c","C","\u{441}","\u{421}"] {
        assert!(copy_chord(key,2));
        for mods in [0,1,3,4,6,8,10] {assert!(!copy_chord(key,mods));}
    }
    assert!(!copy_chord("x",2));assert!(!copy_chord("\u{421}\u{403}",2));
}


#[cfg(test)]
#[test]
fn actual_owner_cell_caption_wrap_pixels_stay_inside_authored_row() {
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};
    use crate::data_nav::{Column,Row};
    use crate::owner_cell_wire::Object;
    use crate::owner_cell_presentation::Input;
    const W:f32=160.; const H:f32=192.; const CW:f32=132.; const RH:f32=80.;
    const CAPTION:&str="Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi";
    struct Source { presentation:Presentation, dark:bool }
    fn cells(s:&Source,_:&mut rune::Cx<Source>)->El {
        let t=crate::theme::palette(s.dark);
        let mut root=el().size(W,H).fill(Color::srgb(t.window));
        for (i,top) in [8.,100.].into_iter().enumerate(){
            let d=s.presentation.cell(i,0).unwrap();
            let (_,height)=s.presentation.row_extent(i).unwrap();
            assert_eq!(height,RH);
            let parent=el().key(format!("actual-wrap-cell-{i}")).absolute(8.,top).size(CW,height)
                .fill(Color::srgb(t.field)).clip_rounded(0.).focusable(false);
            let cell=decorated_cell(parent,&s.presentation,d,CAPTION,cell_layout(d,CW,height),"no-art","no-band",height,Color::srgb(t.ink),TextStyle::new(13.,400.));
            root=root.child(aria_cell_selected(cell,true,Some(1),None,Some(false)));
        }
        root
    }
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true] {
        // Use the same validated sparse source metadata as an actual owner row,
        // not handwritten wrapping lines or a different test renderer.
        let rows=[Row{key:"wrap".into(),cells:vec![CAPTION.into()]},Row{key:"plain".into(),cells:vec![CAPTION.into()]}];
        let cols=[Column{key:"c".into(),label:"Caption".into(),width:CW,editable:false}];
        let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({
            "assets":[],"row_heights":[{"row":"wrap","height_dip":RH},{"row":"plain","height_dip":RH}],
            "cells":[{"row":"wrap","column":"c","mode":"text","wrap":true},{"row":"plain","column":"c","mode":"text","wrap":false}]
        })).unwrap();
        let presentation=Presentation::prepare(input,&rows,&cols,false,None).unwrap();
        let mut rt=rune::AppSpec::without_init("owner cell actual caption wrap",(W,H),cells)
            .with_state(Source{presentation,dark}).headless_runtime((W,H),rune::Env::new(dark,1.));
        attach_text(&mut rt.text.atlas);
        let mut painter=CpuPainter::new(1);let (w,h)=(W as u32,H as u32);
        let mut pixels=vec![0;w as usize*h as usize*4];
        for _ in 0..8{rt.frame(1./60.);}
        painter.fill_masks(&mut rt.text.atlas);
        let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&scene,&mut Target::new(&mut pixels,w,h)).unwrap();
        let ink=|top:u32,y0:u32,y1:u32|->usize{
            let bg=(((top+2)*w+10)*4) as usize;
            (top+y0..top+y1).flat_map(|y|(14..134).map(move |x|((y*w+x)*4) as usize))
                .filter(|&n|(0..3).any(|c|pixels[n+c].abs_diff(pixels[bg+c])>24)).count()
        };
        // The ordinary comparison establishes the first line and unchanged
        // background. Only actual glyph ink in later bands proves wrapping.
        assert!(ink(8,4,22)>20 && ink(100,4,22)>20,"both actual first lines, dark={dark}");
        assert!(ink(8,24,42)>20 && ink(8,42,64)>20,
            "actual source wrap must paint second and third line, dark={dark}");
        assert_eq!(ink(100,24,64),0,"ordinary truncation stays one line, dark={dark}");
        // Both parent cells retain their exact fixed clips: the gap must remain
        // ordinary window background, not glyph paint leaking out of a row.
        let background=((92*w+10)*4) as usize;
        for y in 88..100 {for x in 14..134 {let n=((y*w+x)*4) as usize;assert_eq!(&pixels[n..n+3],&pixels[background..background+3]);}}
        for i in 0..2 {let key=format!("actual-wrap-cell-{i}");assert_eq!(rt.elements().iter().filter(|e|e.key.as_deref()==Some(key.as_str())).count(),1);}
    }
}


#[cfg(test)]
#[test]
fn leading_band_geometry_reserves_region_without_icon_body_fallback() {
    let cell=Cell{row:"r".into(),column:"c".into()};
    let stamp=Stamp{generation:1,revision:1,data_epoch:1,scope_epoch:1,geometry_epoch:1,attachment:1,focus_epoch:1,source_epoch:1};
    let lease=NativeLease{session:1,attachment:1,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
    let band=BandMarker{key:"band".into(),local:[0.,0.,24.,28.],cell_size:[80.,28.],requires_art:true,
        art:Some(IconMarker{key:"art".into(),local:[5.,6.,16.,16.],cell_size:[80.,28.]})};
    let marker=Marker{table:"T".into(),root:"R".into(),stamp,cell:cell.clone(),icon:None,band:Some(band)};
    let rect=[10.,20.,24.,28.];let mut local=Local::default();
    let mut bands=HashMap::new();bands.insert(cell.clone(),BandGeometry{area:IconGeometry{reserved:rect,visible:Some(rect),authorized:true,block_body:false},parent_key:"p".into(),parent_path:"p".into(),parent_rect:[10.,20.,80.,28.]});
    let cells=[(cell.clone(),[10.,20.,80.,28.])].into_iter().collect();
    local.frames.insert("T".into(),Frame{stamp,lease,root:"R".into(),cells,icons:HashMap::new(),bands,headers:HashMap::new(),accepted_first:None,scroll:None});
    // The leading strip includes top/bottom and non-art points, unlike the
    // actual icon rectangle; ordinary body stays disjoint at its half-open edge.
    assert_eq!(local.hit(&marker,[11.,20.5]).unwrap().region,Region::LeadingBand);
    assert_eq!(local.hit(&marker,[33.99,47.5]).unwrap().region,Region::LeadingBand);
    assert_eq!(local.hit(&marker,[34.,34.]).unwrap().region,Region::Body);
    let p=&mut local.frames.get_mut("T").unwrap().bands.get_mut(&cell).unwrap().area;
    p.authorized=false;p.visible=Some([10.,24.,24.,24.]);
    assert!(local.hit(&marker,[16.,31.]).is_none());
    assert_eq!(local.hit(&marker,[50.,31.]).unwrap().region,Region::Body);
    local.frames.get_mut("T").unwrap().bands.get_mut(&cell).unwrap().area.block_body=true;
    assert!(local.hit(&marker,[50.,31.]).is_none());
    let stale=Marker{stamp:Stamp{geometry_epoch:2,..stamp},..marker.clone()};
    assert!(local.hit(&stale,[16.,31.]).is_none());
}

#[cfg(test)]
#[test]
fn actual_owner_cell_band_blank_style_and_independent_hint_render() {
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};
    use crate::data_nav::{Column,Row};
    use crate::owner_cell_wire::Object;
    use crate::owner_cell_presentation::Input;
    const W:f32=120.;const H:f32=120.;const CW:f32=90.;const RH:f32=32.;
    const SOURCE:&str="Hidden but retained source value";
    struct Source { presentation:Presentation,dark:bool }
    fn scene(s:&Source,_:&mut rune::Cx<Source>)->El{
        let palette=crate::theme::palette(s.dark);
        let mut root=el().size(W,H).fill(Color::srgb(palette.window));
        for (i,top) in [8_f32,48.,88.].into_iter().enumerate(){
            let d=s.presentation.cell(i,0).unwrap();let selected=i==2;
            let (bg,fg)=cell_colors(Some(d),selected,selected,palette.row,palette.ink,palette.selected,palette.selected_ink);
            let parent=el().key(format!("band-parent-{i}")).absolute(8.,top).size(CW,RH)
                .fill(Color::srgb(bg)).clip_rounded(0.).on_press(|_:&mut Source|{}).focusable(false);
            let art=format!("art-{i}");let band=format!("band-{i}");
            let cell=decorated_cell(parent,&s.presentation,d,SOURCE,cell_layout(d,CW,RH),&art,&band,RH,Color::srgb(fg),TextStyle::new(13.,400.));
            root=root.child(aria_cell_selected(cell,true,Some(1),None,Some(selected)));
        }
        root
    }
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true]{
        let rows=["r0","r1","r2"].map(|key|Row{key:key.into(),cells:vec![SOURCE.into()]});
        let cols=[Column{key:"c".into(),label:"Caption".into(),width:CW,editable:false}];
        let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({
            "assets":[{"key":"art","icon":{"kind":"svg","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'><rect x='1' y='1' width='14' height='14' fill='#11cc77'/></svg>"}}],
            "row_heights":[{"row":"r0","height_dip":RH},{"row":"r1","height_dip":RH},{"row":"r2","height_dip":RH}],
            "cells":[{"row":"r0","column":"c","mode":"icon_text","icon":"art","action_region":{"kind":"leading_band","width_dip":24,"requires_art":true}},
                {"row":"r1","column":"c","mode":"blank","accessible_name":"Hidden source label","hint":{"region":"leading_center","text":"Passive source hint","width_dip":20,"height_dip":16},"colors":{"base":{"background":"#444444","foreground":"#ffffff"},"selected":{"background":"#bbbbbb"}}},
                {"row":"r2","column":"c","mode":"blank","accessible_name":"Selected source label","colors":{"base":{"background":"#444444"},"selected":{"background":"#bbbbbb"}}}]
        })).unwrap();
        let presentation=Presentation::prepare(input,&rows,&cols,true,None).unwrap();
        assert!(rows.iter().all(|r|r.cells[0]==SOURCE));
        let mut rt=rune::AppSpec::without_init("actual source cell band and blank",(W,H),scene)
            .with_state(Source{presentation,dark}).headless_runtime((W,H),rune::Env::new(dark,1.));
        attach_text(&mut rt.text.atlas);
        for _ in 0..8{rt.frame(1./60.);}
        let elements=rt.elements();
        let at=|key:&str|elements.iter().find(|e|e.key.as_deref()==Some(key)).expect("actual element");
        let parent=at("band-parent-0");let band=at("band-0");let art=at("art-0");
        assert_eq!(parent.rect,[8.,8.,CW,RH]);assert_eq!(band.rect,[8.,8.,24.,RH]);
        assert_eq!(band.visible,band.rect);assert_eq!(art.rect,[13.,16.,16.,16.]);assert_eq!(art.visible,art.rect);
        let hint=at("band-1-passive-hint");assert_eq!(hint.rect,[8.,56.,20.,16.]);
        assert_eq!(hint.help.as_deref(),Some("Passive source hint"));
        for (x,y,k) in [(9.,9.,"band-parent-0"),(20.,24.,"band-parent-0"),(40.,24.,"band-parent-0"),(12.,60.,"band-parent-1")]{
            assert!(rt.element_at_with(x,y,Pick::new().interactive(true)).is_some_and(|p|p.key()==Some(k)));
        }
        let mut painter=CpuPainter::new(1);let (w,h)=(W as u32,H as u32);
        let mut pixels=vec![0;w as usize*h as usize*4];painter.fill_masks(&mut rt.text.atlas);
        let sc=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&sc,&mut Target::new(&mut pixels,w,h)).unwrap();
        // Both visually blank rows keep one exact solid source-authored role;
        // no hidden display text paint or theme selected blend may leak.
        for (top,value) in [(48_u32,0x44_u8),(88,0xbb)]{
            for y in top+2..top+30 {for x in 10..96 {
                let n=((y*w+x)*4) as usize;assert!(pixels[n..n+3].iter().all(|c|c.abs_diff(value)<=1),"actual blank source color {:?} expected {value}",&pixels[n..n+3]);
            }}
        }
    }
}
#[cfg(test)]
#[test]
fn actual_owner_cell_explicit_row_color_scope_does_not_change_active_cell(){
    use rune::render::cpu_boot::{CpuPainter,Scene,Target};
    use crate::data_nav::{Column,Row};
    use crate::owner_cell_wire::Object;
    use crate::owner_cell_presentation::Input;
    const W:f32=168.;const H:f32=88.;const CW:f32=48.;const RH:f32=32.;
    struct Source{presentation:Presentation,dark:bool,active:Cell}
    fn scene(s:&Source,_:&mut rune::Cx<Source>)->El{
        let palette=crate::theme::palette(s.dark);let mut root=el().size(W,H).fill(Color::srgb(palette.window));
        for r in 0..2{for c in 0..3{
            let d=s.presentation.cell(r,c).unwrap();let active_row=d.row==s.active.row;let active_cell=active_row&&d.column==s.active.column;
            let (bg,fg)=cell_colors(Some(d),active_cell,active_row,palette.row,palette.ink,palette.selected,palette.selected_ink);
            let name=format!("row-color-{r}-{c}");let parent=el().key(name.clone()).absolute(8.+c as f32*52.,8.+r as f32*38.).size(CW,RH).fill(Color::srgb(bg)).clip_rounded(0.);
            let cell=decorated_cell(parent,&s.presentation,d,"Retained source",cell_layout(d,CW,RH),"unused-art","unused-band",RH,Color::srgb(fg),TextStyle::new(13.,400.));
            root=root.child(aria_cell_selected(cell,true,Some(c+1),None,Some(active_cell)));
        }}
        root
    }
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true]{
        let rows=["r0","r1"].map(|k|Row{key:k.into(),cells:vec!["x".into();3]});
        let cols=["c0","c1","c2"].map(|k|Column{key:k.into(),label:k.into(),width:CW,editable:false});
        let mut cells=Vec::new();
        for r in 0..2{for c in 0..3{
            let mut color=serde_json::json!({"base":{"background":"#444444"},"selected":{"background":"#bbbbbb"}});
            if c==1{color["selected_scope"]=serde_json::json!("active_row")}
            cells.push(serde_json::json!({"row":rows[r].key,"column":cols[c].key,"mode":"blank","accessible_name":"Source cell","colors":color}));
        }}
        let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({"assets":[],"row_heights":[],"cells":cells})).unwrap();
        let presentation=Presentation::prepare(input,&rows,&cols,false,None).unwrap();
        let active=Cell{row:"r1".into(),column:"c0".into()};
        let mut rt=rune::AppSpec::without_init("actual source row appearance",(W,H),scene)
            .with_state(Source{presentation,dark,active:active.clone()}).headless_runtime((W,H),rune::Env::new(dark,1.));
        for _ in 0..8{rt.frame(1./60.);}
        let mut painter=CpuPainter::new(1);let (w,h)=(W as u32,H as u32);let mut pixels=vec![0;w as usize*h as usize*4];
        let sc=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&sc,&mut Target::new(&mut pixels,w,h)).unwrap();
        for r in 0..2{for c in 0..3{
            let expected=if r==1&&(c==0||c==1){0xbb_u8}else{0x44_u8};
            let x=24+c*52;let y=24+r*38;let n=((y*w as usize+x)*4) as usize;
            // Same active row paints selected color only where explicit; a
            // third ordinary semantic cell in that row keeps normal color.
            assert!(pixels[n..n+3].iter().all(|p|p.abs_diff(expected)<=1));
        }}
        assert_eq!(rt.state.active,active);
    }
}

#[cfg(test)]
#[test]
fn actual_leading_band_visual_ancestry_and_foreign_inert_cover_fail_closed(){
    #[derive(Clone)]
    struct S { marker:Marker,cover:u8 }
    fn scene(s:&S,_:&mut rune::Cx<S>)->El{
        let parent=el().key("strict-cell").absolute(8.,8.).size(80.,28.).fill(Color::srgb(0x444444))
            .data(s.marker.clone()).on_press(|_:&mut S|{}).focusable(false)
            .child(el().key("strict-band").absolute(0.,0.).size(24.,28.).a11y_hidden())
            .child(el().key("strict-art").absolute(5.,6.).size(16.,16.).fill(Color::srgb(0x11cc77)).inert());
        let root=el().size(120.,64.).child(parent);
        match s.cover{
            // Foreign painted/inert cover overlaps a corner away from the
            // actual test point. Full-band conservative occlusion must reject.
            1=>root.child(el().key("foreign-painted").absolute(8.,8.).size(3.,3.).fill(Color::srgb(0xffffff)).inert()),
            // Foreign transparent/inert cover can be skipped by interactive
            // pick at the actual point, but the visual stack must reject it.
            2=>root.child(el().key("foreign-inert").absolute(14.,16.).size(6.,6.).opacity(0.).inert()),
            _=>root
        }
    }
    let stamp=Stamp{generation:1,revision:1,data_epoch:1,scope_epoch:1,geometry_epoch:1,attachment:1,focus_epoch:1,source_epoch:1};
    let marker=Marker{table:"T".into(),root:"R".into(),stamp,cell:Cell{row:"r".into(),column:"c".into()},icon:None,band:None};
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for cover in [0,1,2]{
        let mut rt=rune::AppSpec::without_init("strict actual visual ancestry",(120.,64.),scene)
            .with_state(S{marker:marker.clone(),cover}).headless_runtime((120.,64.),rune::Env::new(false,1.));
        for _ in 0..8{rt.frame(1./60.);}
        let elements=rt.elements();
        let find=|key:&str|elements.iter().find(|e|e.key.as_deref()==Some(key)).expect("actual element");
        let parent=find("strict-cell");let band=find("strict-band");let art=find("strict-art");
        assert!(descendant(&parent.path,&band.path)&&descendant(&parent.path,&art.path));
        assert!(!descendant(&parent.path,&format!("{}-alien/strict-art",parent.path)));
        let point=[17.,19.];
        assert!(rt.element_at_with(point[0],point[1],Pick::new().interactive(true)).is_some_and(|p|p.key()==Some("strict-cell")));
        assert_eq!(strict_band_visual_point(&rt,"strict-cell",&parent.path,&marker,point),cover!=2);
        let positions=band_paint_positions(&rt);
        assert_eq!(strict_band_uncovered(&rt,parent,band.rect,&elements,&positions),cover==0);
    }
}

#[cfg(all(test,windows))]
#[path="gui_owner_cell_window_host_tests.rs"]
mod window_host_tests;

// Actual owner-cell control, including virtual rows, authored sparse
// decoration and sticky headers. This renderer-only test does not fabricate
// native/owner input authority. The DIP style is invariant at both scales.
#[cfg(test)]
#[test]
fn actual_owner_cell_node_typography_reaches_plain_decorated_and_header(){
    use crate::{host::{GuiClient,ViewSnapshot,WINDOW_TEST_LOCK},
        data_nav::{Row,Column},owner_cell::{Capabilities,View},owner_cell_presentation::Input,
        owner_cell_wire::Object};
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let configured=rune::Family::try_intern("Arial").expect("known valid bounded family");
    for scale in [1.,1.5] {
        let mut tree:UiNode=serde_json::from_value(serde_json::json!({
            "name":"Root","kind":"form","w":440,"h":180,
            "children":[
                {"name":"Default","kind":"table","x":4,"y":4,"w":210,"h":152,"data_nav":{"empty_view":true}},
                {"name":"Configured","kind":"table","x":224,"y":4,"w":210,"h":152,
                    "font_size":11,"font_family":"Arial","data_nav":{"empty_view":true}}
            ]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        for n in &mut tree.children{
            let prefix=if n.name=="Default"{"Default"}else{"Configured"};
            let spec=Arc::make_mut(&mut n.data_nav.as_mut().unwrap().0);
            spec.empty_view=false;
            spec.columns=vec![Column{key:"c".into(),label:format!("{prefix} Header"),width:196.,editable:false}];
            spec.rows=vec![
                Row{key:"plain".into(),cells:vec![format!("{prefix} Plain")]},
                Row{key:"decorated".into(),cells:vec![format!("{prefix} Decorated")]}
            ];
            let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({
                "assets":[],"row_heights":[],"cells":[{"row":"decorated","column":"c","mode":"text"}]
            })).unwrap();
            spec.owner_cell_presentation=Some(Arc::new(Presentation::prepare(input,&spec.rows,&spec.columns,false,None).unwrap()));
            spec.owner_cell=Some(Arc::new(View{
                stamp:Stamp{generation:1,revision:1,data_epoch:1,scope_epoch:1,geometry_epoch:1,attachment:1,focus_epoch:1,source_epoch:1},
                active:None,capabilities:Capabilities::default(),interactive:false,presented:false,
                accepted_first:None,pending:None,busy:false,header_filter_presented:vec![],
            }));
        }
        let state=WindowState::from_snapshot(GuiClient::render_only(),
            ViewSnapshot{stamp:ViewStamp::default(),tree,owner_menu:None,ribbon_source_pending:false,
                ribbon_source_terminal:None,overlays:Default::default()},None);
        let mut rt=rune::Runtime::new(state,super::super::view::view,(440.,180.),rune::Env::new(false,scale));
        for _ in 0..12{rt.frame(1./60.);}
        assert_eq!(rt.core().env.scale,scale);
        let elements=rt.elements();
        for (prefix,size,family) in [("Default",13.,rune::Family::Sans),("Configured",11.,configured)]{
            for (suffix,weight) in [("Header",600.),("Plain",400.),("Decorated",400.)]{
                let label=format!("{prefix} {suffix}");
                let mut candidates=elements.iter().filter(|e|!e.exiting&&e.text.as_deref()==Some(label.as_str()));
                let e=candidates.next().expect("actual retained owner-cell label");
                assert!(candidates.next().is_none(),"unique actual retained owner-cell label");
                assert!(e.visible[2]>0.&&e.visible[3]>0.);
                let slot=rt.core().node_index(&e.path).unwrap();
                let spec=rt.core().tree.nodes[slot].text_spec().unwrap();
                assert_eq!((spec.style.size,spec.style.weight,spec.style.family),(size,weight,family),
                    "logical authored style of actual {label} at scale {scale}");
            }
        }
        // Font changes do not alter the existing header/row policy.
        let header_count=elements.iter().filter(|e|e.role=="columnheader"&&e.rect[3]==ROW_H).count();
        assert_eq!(header_count,2);
    }
}

// New renderer-only actual retained scene comparator. No native claim or
// fabricated HWND authority; separate native fixture required for action.
#[cfg(test)]
#[test]
fn actual_header_filter_glyph_is_distinct_and_zero_rows_are_renderable(){
    use crate::{host::{GuiClient,ViewSnapshot,WINDOW_TEST_LOCK},data_nav::{Row,Column},
        owner_cell::{Capabilities,View},owner_cell_presentation::Input,owner_cell_wire::Object};
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for scale in [1.,1.5]{
        for empty in [false,true]{
            let mut tree:UiNode=serde_json::from_value(serde_json::json!({
                "name":"Root","kind":"form","w":240,"h":140,"children":[
                    {"name":"Table","kind":"table","x":4,"y":4,"w":230,"h":132,"data_nav":{"empty_view":true}}
                ]
            })).unwrap();
            tree.prepare(&mut Default::default()).unwrap();
            let spec=Arc::make_mut(&mut tree.children[0].data_nav.as_mut().unwrap().0);
            spec.empty_view=false;
            spec.columns=vec![Column{key:"eligible".into(),label:"Eligible".into(),width:100.,editable:false},
                Column{key:"read-only".into(),label:"Read only".into(),width:100.,editable:false}];
            if !empty{spec.rows=vec![Row{key:"r".into(),cells:vec!["A".into(),"B".into()]}]}
            let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({"assets":[],"row_heights":[],"cells":[],
                "header_filters":[{"column":"eligible","active":true,"accessible_name":"Filter Eligible, active"}]})).unwrap();
            spec.owner_cell_presentation=Some(Arc::new(Presentation::prepare(input,&spec.rows,&spec.columns,false,None).unwrap()));
            spec.owner_cell=Some(Arc::new(View{stamp:Stamp{generation:1,revision:1,data_epoch:1,scope_epoch:1,geometry_epoch:1,attachment:1,focus_epoch:1,source_epoch:1},
                active:None,capabilities:Capabilities::default(),interactive:false,presented:false,accepted_first:None,pending:None,busy:false,header_filter_presented:vec![]}));
            let state=WindowState::from_snapshot(GuiClient::render_only(),ViewSnapshot{stamp:ViewStamp::default(),tree,owner_menu:None,ribbon_source_pending:false,
                ribbon_source_terminal:None,overlays:Default::default()},None);
            let mut rt=rune::Runtime::new(state,super::super::view::view,(240.,140.),rune::Env::new(false,scale));
            for _ in 0..12{rt.frame(1./60.);}
            let elements=rt.elements();let glyphs:Vec<_>=elements.iter().filter(|e|!e.exiting&&e.test_id.as_deref().is_some_and(|id|id.starts_with(HEADER_FILTER_MARK))).collect();
            assert_eq!(glyphs.len(),1);let e=glyphs[0];
            assert_eq!(e.rect[2..], [HEADER_FILTER_WIDTH,ROW_H]);assert_eq!(e.visible,e.rect);
            let p=[e.rect[0]+12.,e.rect[1]+14.];let m=picked_header(&rt,p).expect("actual distinct glyph marker");
            assert_eq!(m.column,"eligible");assert!(picked(&rt,p).is_none());
            assert!(current_header_hit(&rt,&m,p).is_none(),"render-only has no native hit authority");
            assert_eq!(elements.iter().filter(|e|e.role=="columnheader").count(),2);
        }
    }
}


#[cfg(test)]
#[test]
fn header_filter_newer_discrete_edges_cancel_old_pair_not_matching_up(){
    for kind in 4..=14{assert!(Local::header_discrete(kind))}
    for kind in [1,2,3]{assert!(!Local::header_discrete(kind))}
}

#[cfg(test)]
#[path="gui_owner_cell_header_filter_acceptance_tests.rs"]
mod header_filter_neutral_acceptance;

#[cfg(test)]
#[path="gui_owner_cell_chrome_tests.rs"]
mod chrome_tests;
