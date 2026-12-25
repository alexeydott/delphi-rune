// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual drawn, read-only cell surface. No stock select/copy handler is bound
//! to owner cells. Only trusted embedded V2 input can propose source actions.
use super::{Spec,WindowState};
use crate::{Code,UiNode,owner_cell::{Cell,Gesture,NativeLease,Stamp},host::{NativeCellScope,ViewStamp}};
use rune::{Color,El,Pick,Runtime,TextStyle,col,el,row,text};
use rune_kit_core::{ScrollBar,ScrollBarStyle};
use rune_kit_core::headless::table::{CellCoord,TableRole,SortDir,aria_table,aria_row,aria_column_header,aria_cell_selected,table_cell_key,table_row_key};
use std::{borrow::Cow,collections::{HashMap,HashSet},sync::Arc,time::{Duration,Instant}};
const MARK:&str="rune-owner-cell/";
const ROW_H:f32=28.;


#[derive(Clone,Debug,PartialEq,Eq)]
struct Marker {table:String,root:String,stamp:Stamp,cell:Cell}
#[derive(Clone,Debug,PartialEq)]
struct Geometry {root:String,cells:HashMap<Cell,[f32;4]>}
#[derive(Clone)]
struct Frame {stamp:Stamp,lease:NativeLease,root:String,cells:HashMap<Cell,[f32;4]>,accepted_first:Option<u64>,scroll:Option<ScrollProof>}
#[derive(Clone,Copy,Debug,PartialEq)]
struct ScrollProof {offset:[f64;2],max:[f64;2],viewport:[f32;4]}
fn near_offset(a:[f64;2],b:[f64;2])->bool{a.iter().chain(b.iter()).all(|v|v.is_finite())&&(a[0]-b[0]).abs()<=0.25&&(a[1]-b[1]).abs()<=0.25}
#[derive(Clone)]
struct Hit {marker:Marker,lease:NativeLease}
impl Hit {fn same_incarnation(&self,other:&Self)->bool{self.marker.table==other.marker.table&&self.marker.cell==other.marker.cell&&self.lease==other.lease&&Stamp{revision:other.marker.stamp.revision,..self.marker.stamp}==other.marker.stamp}}
struct Held {hit:Option<Hit>,point:[f32;2],drag:[f32;2],time:u64,cancelled:bool,second:Option<u64>}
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
}
impl Local {
    pub(in crate::gui) fn native_scope(&self)->Option<NativeCellScope>{self.native}
    pub(in crate::gui) fn retire(&mut self){self.frames.clear();self.first=None;if let Some(h)=self.held.as_mut(){h.cancelled=true;}}
    pub(in crate::gui) fn cancel_navigation(&mut self){self.navigation=None;}
    pub(in crate::gui) fn native(&mut self,native:Option<NativeCellScope>){if self.native!=native{
        if self.navigation.as_ref().is_some_and(|nav|native.is_none_or(|n|!nav.matches_native(n))){self.navigation=None;}

        if self.native.map(|n|(n.session,n.attachment,n.geometry_epoch,n.focus_epoch))!=native.map(|n|(n.session,n.attachment,n.geometry_epoch,n.focus_epoch)){self.geometry.clear();}
        self.retire();self.native=native;}}
    fn lease(&self,stamp:Stamp,allowed:bool)->Option<NativeLease>{let n=self.native?;if n.attachment!=stamp.attachment||n.geometry_epoch!=stamp.geometry_epoch||n.focus_epoch!=stamp.focus_epoch{return None}
        Some(NativeLease{session:n.session,attachment:n.attachment,scope_epoch:stamp.scope_epoch,geometry_epoch:n.geometry_epoch,focus_epoch:n.focus_epoch,thread:n.thread,interactive:n.interactive&&allowed})}
    fn hit(&self,m:&Marker,point:[f32;2])->Option<Hit>{let f=self.frames.get(&m.table)?;
        (f.stamp==m.stamp&&f.root==m.root&&f.lease.interactive&&f.cells.get(&m.cell).is_some_and(|r|inside(*r,point))).then(||Hit{marker:m.clone(),lease:f.lease})}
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
fn view<'a>(s:&'a WindowState,name:&str)->Option<&'a owner_cell_view::View>{s.nav.tables.get(name)?.source.owner_cell.as_deref()}
mod owner_cell_view{pub(super) use crate::owner_cell::View;}
fn root_key(stamp:ViewStamp,name:&str)->String{super::view::node_key(stamp,name)+"-owner-cell"}
fn marker_key(stamp:Stamp,index:usize,column:usize)->String{format!("{MARK}{}/{}/{}/{}/{}/{}/{}/{}/{}",stamp.generation,stamp.revision,stamp.data_epoch,stamp.scope_epoch,stamp.geometry_epoch,stamp.attachment,stamp.focus_epoch,index,column)}

/// Real retained virtual rows with a sticky column header, one shared XY
/// scroll coordinate space, and the actual themed Rune scrollbar tracks.
/// Unlike an interactive stock grid, no source mutation, implicit sort,
/// range drag, edit or cached clipboard callback is registered.
pub(super) fn control(s:&WindowState,n:&UiNode,(w,h):(f32,f32),spec:Arc<Spec>)->El{
    let Some(view)=spec.owner_cell.clone() else{return el()};
    let t=s.theme.palette();let name=n.name.clone();let key=root_key(s.snapshot.stamp,&name);
    let total=spec.columns.iter().map(|c|c.width).sum::<f32>().max(w.max(0.));
    let mut root=aria_table(col().key(key.clone()).size(w.max(0.),h.max(0.)).clip_rounded(0.).fill(Color::srgb(t.field)),
        TableRole::Grid,Some(&spec.title),Some(spec.rows.len()+1),Some(spec.columns.len())).focusable(true);
    if let Some(active)=view.active.as_ref(){
        if let (Some(r),Some(c))=(spec.rows.iter().position(|r|r.key==active.row),spec.columns.iter().position(|c|c.key==active.column)){
            root=root.active_descendant(table_cell_key(&key,CellCoord::new(r,c)));
        }
    }
    // The sticky header is an explicit non-command hit barrier: a partially
    // occluded body cell may not steal a release through the header.
    let mut header=row().key(format!("{key}-header")).size(total,ROW_H).fill(Color::srgb(t.panel)).sticky_top(0.)
        .on_press(|_:&mut WindowState|{}).focusable(false);
    for (i,c) in spec.columns.iter().enumerate(){
        let sort=(spec.sort==c.key).then_some(if spec.descending{SortDir::Descending}else{SortDir::Ascending});
        let e=el().size(c.width,ROW_H).padding(5.).clip_rounded(0.)
            .child(text(c.label.as_str()).font(TextStyle::new(13.,600.)).color(Color::srgb(t.muted)).truncate());
        header=header.child(aria_column_header(e,c.label.clone(),sort,Some(i+1)));
    }
    header=aria_row(header,None,Some(1),None);
    let colors=(t.row,t.row_alt,t.selected,t.ink,t.selected_ink);
    let rows=spec.clone();let row_keys=spec.clone();let rk=key.clone();let root_key=key.clone();let vm=view.clone();
    let version=s.nav.tables.get(&name).map_or(0,|v|v.revision);
    let body=col().key(format!("{key}-rows")).w(total).growth(rune::GrowthSpec::default())
        .virtual_rows(spec.rows.len(),ROW_H,
            move |_:&WindowState,i|Cow::Owned(table_row_key(&rk,&row_keys.rows[i].key)),
            move |_:&WindowState,index|{
                let Some(row_data)=rows.rows.get(index) else{return el()};
                let mut body=row().key(table_row_key(&root_key,&row_data.key)).size(total,ROW_H);
                for (i,c) in rows.columns.iter().enumerate(){
                    let cell=Cell{row:row_data.key.clone(),column:c.key.clone()};let selected=vm.active.as_ref()==Some(&cell);
                    let color=if selected{colors.2}else if index%2==0{colors.0}else{colors.1};
                    let mark=Marker{table:name.clone(),root:root_key.clone(),stamp:vm.stamp,cell};
                    let e=el().key(table_cell_key(&root_key,CellCoord::new(index,i))).size(c.width,ROW_H)
                        .fill(Color::srgb(color)).clip_rounded(0.).padding(5.)
                        .test_id(marker_key(vm.stamp,index,i)).data(mark)
                        // No stock source action; actual V2 physical hit/release
                        // is intercepted before the normal press dispatcher.
                        .on_press(|_:&mut WindowState|{}).focusable(false)
                        .child(text(row_data.cells.get(i).map_or("",String::as_str)).font(TextStyle::new(13.,400.))
                            .color(Color::srgb(if selected{colors.4}else{colors.3})).truncate());
                    body=body.child(aria_cell_selected(e,true,Some(i+1),None,Some(selected)));
                }
                aria_row(body,None,Some(index+2),None)
            }).virtual_rows_version(version);
    let content=col().key(format!("{key}-content")).w(total).child(header).child(body);
    let observe=key.clone();
    let viewport=col().key(format!("{key}-viewport")).w_full().grow(1.).min_h(0.).scroll_xy().child(content)
        .on_scroll_offset_state(move |s:&mut WindowState,pos,tx|{tx.live_only();s.owner_cell_ui.scrolls.insert(observe.clone(),pos);});
    let bar=ScrollBarStyle::windows(s.theme.kit()).inside().always_visible();
    root.child(viewport.scroll_bars_xy_styled(bar.track_offset(ROW_H,0.),bar.horizontal()))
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
fn window_cells(rt:&Runtime<WindowState>)->HashMap<String,Geometry>{
    let mut result=HashMap::<String,Geometry>::new();let mut duplicates=HashSet::new();
    for e in rt.elements(){
        if e.exiting||e.inert||e.disabled||e.visible[2]<=0.||e.visible[3]<=0.||e.layer_opacity<=0.||!e.test_id.as_deref().is_some_and(|s|s.starts_with(MARK)){continue}
        let Some(key)=e.key.as_deref() else{continue};
        if !rt.presented(key).is_some_and(|(rect,opacity)|rect==e.rect&&opacity>0.){continue}
        let [x,y,w,h]=e.visible;
        let Some(m)=picked(rt,[x+w*0.5,y+h*0.5]) else{continue};
        let Some(v)=view(&rt.state,&m.table) else{continue};
        if m.stamp!=v.stamp||!rt.element_at_with(x+w*0.5,y+h*0.5,Pick::new().interactive(true)).is_some_and(|p|p.key()==Some(key)){continue}
        if duplicates.contains(&m.table){continue}
        let g=result.entry(m.table.clone()).or_insert_with(||Geometry{root:m.root.clone(),cells:HashMap::new()});
        if g.root!=m.root||g.cells.insert(m.cell,e.visible).is_some(){result.remove(&m.table);duplicates.insert(m.table);}
    }
    result
}
/// True means actual visible cell geometry changed and the owning Session must
/// increment the native geometry epoch BEFORE any new authoritative frame.
/// This method is called only on a successful LayerHost Drawn.
pub(in crate::gui) fn after_drawn(rt:&mut Runtime<WindowState>)->bool{
    let geometry=window_cells(rt);
    let changed=!rt.state.owner_cell_ui.geometry.is_empty()&&rt.state.owner_cell_ui.geometry!=geometry;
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
        let Some(v)=view(&rt.state,&name).cloned() else{continue};
        let Some(lease)=rt.state.owner_cell_ui.lease(v.stamp,v.interactive) else{continue};
        if !lease.interactive{continue}
        let scroll=scroll_proof(rt,&g.root);
        let unchanged=rt.state.owner_cell_ui.frames.get(&name).is_some_and(|f|f.stamp==v.stamp&&f.lease==lease&&f.cells==g.cells&&f.accepted_first==v.accepted_first&&f.scroll==scroll);
        if unchanged||client.owner_cell_presented(name.clone(),origin,v.stamp,lease,g.cells.keys().cloned().collect()).is_ok(){
            frames.insert(name,Frame{stamp:v.stamp,lease,root:g.root,cells:g.cells,accepted_first:v.accepted_first,scroll});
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
                    let h=Hit{marker:Marker{table:nav.table,root:f.root,stamp:f.stamp,cell:nav.cell},lease:f.lease};
                    let _=propose_at(rt,&h,Gesture::Select,Some(nav.arrived));
                }else{rt.state.owner_cell_ui.navigation=Some(nav);}
            }else if waiting_for_geometry&&rt.state.owner_cell_ui.native.is_some_and(|n|nav.matches_native(n)){
                rt.state.owner_cell_ui.navigation=Some(nav);
            }
        }
    }
    false
}

pub(in crate::gui) enum Route { Legacy,Handled,Geometry,GeometryHandled }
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
fn keyboard(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str)->Route{
    let Some(name)=focused_table(rt) else{return Route::Legacy};
    let mods=e.input.modifiers;
    let copy=(text.eq_ignore_ascii_case("c")||text=="с"||text=="С")&&mods&15==2;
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
            let h=Hit{marker:Marker{table:name,root:frame.root,stamp:frame.stamp,cell},lease:frame.lease};let _=propose(rt,&h,gesture);
        }else if nav{
            let Some(r)=table.source.rows.iter().position(|r|r.key==cell.row) else{return Route::Handled};
            let Some(c)=table.source.columns.iter().position(|c|c.key==cell.column) else{return Route::Handled};
            let Some(next)=frame.lease.geometry_epoch.checked_add(1) else{return Route::Handled};
            let Some(scroll)=frame.scroll else{return Route::Handled};
            // The actual virtual viewport has a fixed-height body and exact
            // source column widths. Plan one scoped XY instant scroll from
            // its last Drawn offset/range, not competing row/cell requests.
            let row_center=ROW_H as f64*(r as f64+1.5);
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
/// Actual V2 input arrives after session/sequence validation, before legacy
/// Rune Press/DoublePress dispatch. An owner-cell held tail is exclusive.
pub(in crate::gui) fn input(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV2,text:&str,scale:f32)->Route{
    if rt.state.owner_cell_ui.native.is_none(){return Route::Legacy}
    let p=[e.input.x,e.input.y];let kind=e.input.kind;
    if kind==7&&e.origin==3{return keyboard(rt,e,text)}
    if kind==5{
        let l=&mut rt.state.owner_cell_ui;
        l.retire();if l.held.take().is_some(){l.suppressed_tail=true}
        return Route::Legacy
    }
    let marker=picked(rt,p);
    let hit=marker.as_ref().and_then(|m|rt.state.owner_cell_ui.hit(m,p));
    let stock=rt.pointer_captured();
    let inside_table=marker.is_some()||rt.state.owner_cell_ui.geometry.values().any(|g|rt.presented(&g.root).is_some_and(|(r,_)|inside(r,p)));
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
        if marker.is_none(){l.first=None;if inside_table{l.retire();return Route::Geometry}return Route::Legacy}
        l.interval=double_time();let now=e.native_time_ms;let mut second=None;
        let valid=hit.is_some()&&e.origin==1&&e.button==1&&e.input.modifiers==0;
        if let (Some(h),Some(f))=(hit.as_ref(),l.first.take()){
            if valid&&e.flags&2!=0&&h.same_incarnation(&f.hit)&&now>=f.up&&now.checked_sub(f.time).is_some_and(|d|d<=l.interval){second=Some(f.serial)}
        }
        l.held=Some(Held{hit:hit.clone(),point:p,drag:drag_limits(scale),time:now,cancelled:!valid,second});
        if let Some(h)=hit.filter(|_|valid){let key=h.marker.root;rt.update(|_,tx|tx.focus(key,false));}
        return Route::Handled
    }
    if kind==3 {
        if std::mem::take(&mut rt.state.owner_cell_ui.suppressed_tail){return Route::Handled}
        let held=rt.state.owner_cell_ui.held.take();
        let Some(held)=held else{return if marker.is_some()&&!stock{Route::Handled}else{Route::Legacy}};
        if held.cancelled||e.origin!=1||e.button!=1||e.flags&1==0||e.input.modifiers!=0||!within_drag(held.point,p,held.drag){return Route::Handled}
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
        let gesture=if !v.capabilities.press{Gesture::Select}else if short&&v.capabilities.double&&held.second.is_some(){Gesture::Double{first:held.second.unwrap()}}else{Gesture::Press{arm:short&&v.capabilities.double}};
        if let Ok(Some(serial))=propose(rt,&up,gesture){if matches!(gesture,Gesture::Press{arm:true}){rt.state.owner_cell_ui.first=Some(First{hit:up,time:held.time,up:e.native_time_ms,serial});}}
        return Route::Handled
    }
    Route::Legacy
}
/// V1/manual input cannot authorize an opted-in owner command or clear a
/// strict owned capture tail through ordinary stock handlers.
pub(in crate::gui) fn untrusted(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV1,text:&str)->bool{
    if matches!(e.kind,2|5|6|7|9|10|12){rt.state.owner_cell_ui.cancel_navigation();}
    if matches!(e.kind,7|8)&&focused_table(rt).is_some()&&(matches!(text,"Enter"|"ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown")||((text.eq_ignore_ascii_case("c")||text=="с"||text=="С")&&e.modifiers&15==2)){rt.state.owner_cell_ui.first=None;return true}
    let strict=matches!(e.kind,1..=3|6)&&picked(rt,[e.x,e.y]).is_some();
    let l=&mut rt.state.owner_cell_ui;
    if (l.held.is_some()||l.suppressed_tail)&&matches!(e.kind,1..=3){l.retire();return true}
    if strict{l.retire();return true}false
}
