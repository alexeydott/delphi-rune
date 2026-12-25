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


#[derive(Clone,Debug,PartialEq)]
struct IconMarker {key:String,local:[f32;4],cell_size:[f32;2]}
#[derive(Clone,Debug,PartialEq)]
struct Marker {table:String,root:String,stamp:Stamp,cell:Cell,icon:Option<IconMarker>}
#[derive(Clone,Debug,PartialEq)]
struct IconGeometry {reserved:[f32;4],visible:Option<[f32;4]>,authorized:bool,block_body:bool}
#[derive(Clone,Debug,PartialEq)]
struct Geometry {root:String,cells:HashMap<Cell,[f32;4]>,icons:HashMap<Cell,IconGeometry>}
#[derive(Clone)]
struct Frame {stamp:Stamp,lease:NativeLease,root:String,cells:HashMap<Cell,[f32;4]>,icons:HashMap<Cell,IconGeometry>,accepted_first:Option<u64>,scroll:Option<ScrollProof>}
#[derive(Clone,Copy,Debug,PartialEq)]
struct ScrollProof {offset:[f64;2],max:[f64;2],viewport:[f32;4]}
fn near_offset(a:[f64;2],b:[f64;2])->bool{a.iter().chain(b.iter()).all(|v|v.is_finite())&&(a[0]-b[0]).abs()<=0.25&&(a[1]-b[1]).abs()<=0.25}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Region { Body, Icon }
#[derive(Clone)]
struct Hit {marker:Marker,lease:NativeLease,region:Region}
impl Hit {fn same_incarnation(&self,other:&Self)->bool{self.marker.table==other.marker.table&&self.marker.cell==other.marker.cell&&self.region==other.region&&self.lease==other.lease&&Stamp{revision:other.marker.stamp.revision,..self.marker.stamp}==other.marker.stamp}}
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
        if f.stamp!=m.stamp||f.root!=m.root||!f.lease.interactive||!f.cells.get(&m.cell).is_some_and(|r|inside(*r,point)){return None}
        let region=if m.icon.is_some(){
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
fn row_extent(p:Option<&Presentation>,index:usize)->Option<(f64,f32)>{
    if let Some(p)=p{p.row_extent(index)}else{Some((f64::from(ROW_H)*index as f64,ROW_H))}
}
#[derive(Clone,Copy,Debug)]
struct CellLayout {icon:Option<[f32;4]>,caption:Option<[f32;4]>}
fn cell_layout(d:&Decoration,w:f32,h:f32)->CellLayout{
    let px=5_f32.min(w*0.25);let py=5_f32.min(h*0.25);
    let aw=(w-2.*px).max(0.);let ah=(h-2.*py).max(0.);
    if d.mode==Mode::Text{return CellLayout{icon:None,caption:Some([px,py,aw,ah])}}
    let art=f32::from(d.icon_size.unwrap_or(16)).min(aw).min(ah);
    if d.mode==Mode::IconOnly{return CellLayout{icon:(art>=1.).then_some([(w-art)*0.5,(h-art)*0.5,art,art]),caption:None}}
    let gap=f32::from(d.gap.unwrap_or(4)).min((aw-2.).max(0.)/3.);
    let art=art.min((aw-gap).max(0.)/2.);
    if art<1.{return CellLayout{icon:None,caption:Some([px,py,aw,ah])}}
    CellLayout{icon:Some([px,py+(ah-art)*0.5,art,art]),caption:Some([px+art+gap,py,(aw-art-gap).max(0.),ah])}
}
fn decorated_cell(mut parent:El,p:&Presentation,d:&Decoration,caption:&str,layout:CellLayout,icon_key:&str,ink:Color)->El{
    // Decoration is passive in the semantic tree. Explicit pointer icon
    // actions remain one deferred owner-cell receipt, never a nested button.
    parent=parent.label(d.accessible_name.as_deref().unwrap_or(caption).to_owned());
    if let Some(h)=d.hint.as_ref().filter(|h|h.region==HintRegion::Cell){parent=parent.help(h.text.clone());}
    if let Some([x,y,w,h])=layout.icon{
        if let Some(glyph)=d.icon.as_deref().and_then(|k|p.asset(k)).and_then(|art|crate::icon_paint::custom_symbol(art,w,ink)){
            let mut holder=el().key(icon_key.to_owned()).test_id(format!("{ICON_MARK}{icon_key}"))
                .absolute(x,y).size(w,h).a11y_hidden().focusable(false).child(glyph.inert().a11y_hidden());
            // Only passive tooltip help on this holder. No pointer/focus/press
            // callback, so interactive picking still resolves the parent cell.
            if let Some(hint)=d.hint.as_ref().filter(|h|h.region==HintRegion::Icon){holder=holder.help(hint.text.clone());}
            parent=parent.child(holder);
        }
    }
    if let Some([x,y,w,h])=layout.caption.filter(|r|r[2]>=1.&&r[3]>=1.){
        let caption=text(caption.to_owned()).absolute(x,y).size(w,h).clip_rounded(0.)
            .font(TextStyle::new(13.,400.)).color(ink).inert().a11y_hidden();
        parent=parent.child(if d.wrap{caption.wrap()}else{caption.truncate()});
    }
    parent
}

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
    let visual=spec.owner_cell_presentation.clone();
    let mut body=col().key(format!("{key}-rows")).w(total).growth(rune::GrowthSpec::default())
        .virtual_rows(spec.rows.len(),ROW_H,
            move |_:&WindowState,i|Cow::Owned(table_row_key(&rk,&row_keys.rows[i].key)),
            move |_:&WindowState,index|{
                let Some(row_data)=rows.rows.get(index) else{return el()};
                let Some((_,height))=row_extent(rows.owner_cell_presentation.as_deref(),index) else{return el()};
                let mut body=row().key(table_row_key(&root_key,&row_data.key)).size(total,height);
                for (i,c) in rows.columns.iter().enumerate(){
                    let cell=Cell{row:row_data.key.clone(),column:c.key.clone()};let selected=vm.active.as_ref()==Some(&cell);
                    let color=if selected{colors.2}else if index%2==0{colors.0}else{colors.1};
                    let ink=Color::srgb(if selected{colors.4}else{colors.3});
                    let cell_key=table_cell_key(&root_key,CellCoord::new(index,i));
                    let decor=rows.owner_cell_presentation.as_deref().and_then(|p|Some((p,p.cell(index,i)?)));
                    let layout=decor.map(|(_,d)|cell_layout(d,c.width,height));
                    let icon_key=format!("{cell_key}-owner-icon");
                    let icon=decor.and_then(|(_,d)|d.icon_action.then_some(())).and_then(|_|layout?.icon).map(|local|IconMarker{key:icon_key.clone(),local,cell_size:[c.width,height]});
                    let mark=Marker{table:name.clone(),root:root_key.clone(),stamp:vm.stamp,cell,icon};
                    let e=el().key(cell_key).size(c.width,height).fill(Color::srgb(color)).clip_rounded(0.)
                        .test_id(marker_key(vm.stamp,index,i)).data(mark)
                        // No stock source action; actual V2 physical hit/release
                        // is intercepted before the normal press dispatcher.
                        .on_press(|_:&mut WindowState|{}).focusable(false);
                    let value=row_data.cells.get(i).map_or("",String::as_str);
                    let e=if let (Some((p,d)),Some(layout))=(decor,layout){decorated_cell(e,p,d,value,layout,&icon_key,ink)}
                        else{e.padding(5.).child(text(value).font(TextStyle::new(13.,400.)).color(ink).truncate())};
                    body=body.child(aria_cell_selected(e,true,Some(i+1),None,Some(selected)));
                }
                aria_row(body,None,Some(index+2),None)
            }).virtual_rows_version(version);
    if let Some(p)=visual{
        body=body.virtual_row_heights(move |_:&WindowState,index|p.row_extent(index).map(|(_,height)|height))
            .virtual_row_heights_version(view.stamp.data_epoch);
    }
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
    let elements=rt.elements();let mut icon_elements=HashMap::new();
    // A passive holder never becomes an interactive Pick target. Collect its
    // actual drawn rect by unique key/test marker, independently of the cell.
    for e in &elements{
        if !e.exiting&&e.test_id.as_deref().is_some_and(|s|s.starts_with(ICON_MARK)){
            if let Some(key)=e.key.as_deref(){icon_elements.entry(key).and_modify(|v|*v=None).or_insert(Some(e));}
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
        let g=result.entry(m.table.clone()).or_insert_with(||Geometry{root:m.root.clone(),cells:HashMap::new(),icons:HashMap::new()});
        if g.root!=m.root||g.cells.insert(m.cell.clone(),e.visible).is_some(){result.remove(&m.table);duplicates.insert(m.table);continue}
        if let Some(icon)=m.icon{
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
            g.icons.insert(m.cell,proof);
        }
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
        let unchanged=rt.state.owner_cell_ui.frames.get(&name).is_some_and(|f|f.stamp==v.stamp&&f.lease==lease&&f.cells==g.cells&&f.icons==g.icons&&f.accepted_first==v.accepted_first&&f.scroll==scroll);
        if unchanged||client.owner_cell_presented(name.clone(),origin,v.stamp,lease,g.cells.keys().cloned().collect(),g.icons.iter().filter(|(_,i)|i.authorized).map(|(c,_)|c.clone()).collect()).is_ok(){
            frames.insert(name,Frame{stamp:v.stamp,lease,root:g.root,cells:g.cells,icons:g.icons,accepted_first:v.accepted_first,scroll});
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
                    let h=Hit{marker:Marker{table:nav.table,root:f.root,stamp:f.stamp,cell:nav.cell,icon:None},lease:f.lease,region:Region::Body};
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
            let h=Hit{marker:Marker{table:name,root:frame.root,stamp:frame.stamp,cell,icon:None},lease:frame.lease,region:Region::Body};let _=propose(rt,&h,gesture);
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
        let gesture=if up.region==Region::Icon{
            // An explicitly actionable icon is a one-use pointer-only source
            // operation. It cannot become a body press or arm a double.
            if !v.capabilities.press{return Route::Handled}Gesture::PressIcon
        }else if !v.capabilities.press{Gesture::Select}else if short&&v.capabilities.double&&held.second.is_some(){Gesture::Double{first:held.second.unwrap()}}else{Gesture::Press{arm:short&&v.capabilities.double}};
        if let Ok(Some(serial))=propose(rt,&up,gesture){if matches!(gesture,Gesture::Press{arm:true}){rt.state.owner_cell_ui.first=Some(First{hit:up,time:held.time,up:e.native_time_ms,serial});}}
        return Route::Handled
    }
    Route::Legacy
}
/// V1/manual input cannot authorize an opted-in owner command or clear a
/// strict owned capture tail through ordinary stock handlers.
pub(in crate::gui) fn untrusted(rt:&mut Runtime<WindowState>,e:&crate::RuneEmbedInputV1,text:&str)->bool{
    if matches!(e.kind,2|5|6|7|9|10|12){rt.state.owner_cell_ui.cancel_navigation();}
    if matches!(e.kind,7|8)&&focused_table(rt).is_some()&&(matches!(text,"Enter"|"ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown")||copy_chord(text,e.modifiers)){rt.state.owner_cell_ui.first=None;return true}
    let strict=matches!(e.kind,1..=3|6)&&picked(rt,[e.x,e.y]).is_some();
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
            let cell=decorated_cell(parent,&s.presentation,d,CAPTION,cell_layout(d,CW,height),"no-art",Color::srgb(t.ink));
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
