// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! D1 root body marker and owner-authoritative selection decoration. Actual
//! retained layout/paint and shared native root hit authority for primary,
//! double and keyboard copy gestures; no separate cell writer.
use super::*;
use crate::owner_header::{HeaderRender,PairStamp,Scope,body::{BodyAction,BodyAnchor,BodyDirection,BodyGesture,BodyProjection,BodyTarget,SelectionMode}};
use rune::Runtime;

#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) struct BodyIcon{holder:String,art:String,local:Option<[u32;4]>,size:[u32;2]}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) struct BodyMarker{cell:Cell,icon:Option<BodyIcon>,copy_focus:bool,navigate_focus:bool}
impl BodyMarker{pub(super) fn cell(&self)->&Cell{&self.cell} pub(super) fn copy_focus(&self)->bool{self.copy_focus||self.navigate_focus} pub(super) fn art_key(&self)->Option<&str>{self.icon.as_ref().filter(|i|i.local.is_some()).map(|i|i.art.as_str())}}
/// Semantic selection belongs to actual owner projection, not ordinary
/// native focus or owner_cell.active. Hidden/zero-column selection no hit.
pub(super) fn selected(h:&HeaderRender,cell:&Cell)->Option<(bool,bool)>{
    let p=h.body_action_profile.as_ref()?;let s=p.selection.as_ref().filter(|s|s.presented);
    let row=s.is_some_and(|s|s.target.row()==cell.row);
    let exact=row&&s.is_some_and(|s|s.target.column().is_none_or(|k|k==cell.column));Some((exact,row))
}
fn cell_target(c:&Cell)->BodyTarget{BodyTarget::Cell{row:c.row.clone(),column:c.column.clone()}}
fn row_target(c:&Cell)->BodyTarget{BodyTarget::Row{row:c.row.clone()}}
fn raster_ink(p:&Presentation,d:&Decoration)->bool{d.icon.as_deref().and_then(|k|p.asset(k)).is_some_and(|a|match a{
    crate::ribbon::RibbonIcon::Png{raster,..}|crate::ribbon::RibbonIcon::Svg{raster,..}=>raster.has_ink(),_=>false})}
/// Exact declared icon gets a reservation even if absent or too small. If
/// its intended location cannot be positively resolved, conservatively
/// deny the whole cell rather than retarget a denied icon to row selection.
pub(super) fn marker(h:&HeaderRender,cell:&Cell,decor:Option<(&Presentation,&Decoration)>,layout:Option<CellLayout>,icon_key:&str,size:[f32;2])->Option<BodyMarker>{
    let p=h.body_action_profile.as_ref()?;if !h.scope.instance.path.is_empty(){return None}
    let icon=p.bindings.iter().any(|b|b.target==cell_target(cell)&&b.anchor==BodyAnchor::Icon).then(||{
        let local=layout.and_then(|l|l.icon).filter(|_|decor.is_some_and(|(p,d)|raster_ink(p,d))).map(|r|r.map(f32::to_bits));
        BodyIcon{holder:icon_key.into(),art:format!("{icon_key}-d1-art"),local,size:size.map(f32::to_bits)}
    });let copy_focus=p.bindings.iter().any(|b|b.target==cell_target(cell)&&b.anchor==BodyAnchor::FocusedCell&&p.command(&b.command).is_some_and(|c|c.gesture==BodyGesture::CopyChord));Some(BodyMarker{cell:cell.clone(),icon,copy_focus,navigate_focus:p.selection_mode==SelectionMode::Cell})
}
pub(super) fn spec_for<'a>(s:&'a WindowState,scope:&Scope,pair:PairStamp)->Option<&'a Spec>{
    fn locate<'a>(n:&'a UiNode,name:&str)->Option<&'a UiNode>{if !n.visible||!n.enabled{return None}if n.name==name{return Some(n)}n.interactive_indices().find_map(|i|locate(&n.children[i],name))}
    if !scope.instance.path.is_empty(){return None}
    let live=locate(&s.snapshot.tree,&scope.instance.root)?;
    let live_spec=&live.data_nav.as_ref()?.0;
    // Root D1 can coexist with the exact enabled idle catalogue; mounted,
    // pending, unacknowledged terminal or stale parent pair remains denied.
    if live.owner_detail_catalogue.as_ref().is_some_and(|c|c.scope!=*scope||c.pair!=pair||c.busy()||!c.matches_spec(live_spec)){return None}
    let actual=live_spec.owner_header.as_ref()?;
    let nav=&s.nav.tables.get(&scope.instance.root)?.source;let h=nav.owner_header.as_ref()?;
    if actual.scope!=*scope||actual.pair!=pair||h.scope!=*scope||h.pair!=pair||!Arc::ptr_eq(actual,h)||h.body_action_profile.is_none(){return None}
    Some(nav.as_ref())
}
pub(super) fn current(s:&WindowState,scope:&Scope,pair:PairStamp,m:&BodyMarker)->bool{
    spec_for(s,scope,pair).is_some_and(|s|s.rows.iter().any(|r|r.key==m.cell.row)&&s.columns.iter().any(|c|c.key==m.cell.column))
}
fn gesture_action(p:&BodyProjection,s:&Spec,m:&BodyMarker,icon:bool,gesture:BodyGesture)->Option<BodyAction>{
    let cell=cell_target(&m.cell);let row=row_target(&m.cell);
    let mut matches=p.bindings.iter().filter_map(|b|{
        let c=p.command(&b.command)?;if c.gesture!=gesture{return None}
        let hit=if icon{b.anchor==BodyAnchor::Icon&&b.target==cell}else{(b.anchor==BodyAnchor::Cell&&b.target==cell)||(b.anchor==BodyAnchor::Row&&b.target==row)};
        hit.then(||BodyAction::Invoke{command:b.command.clone(),target:b.target.clone(),gesture:c.gesture,anchor:b.anchor,pressed_cell:p.has_copy().then(||cell.clone())})
    });
    let first=matches.next();if matches.next().is_some(){return None}
    let action=if let Some(a)=first{a}else if icon||gesture!=BodyGesture::Primary{return None}else{
        let target=match p.selection_mode{SelectionMode::None=>return None,SelectionMode::Row=>row,SelectionMode::Cell=>cell.clone()};
        if p.has_copy(){BodyAction::Press{target,cell}}else{BodyAction::Select{target}}
    };
    // A declared but invalid command never falls through to selection.
    p.validate_action(&action,&s.columns,&s.rows).ok()?;Some(action)
}
fn contains(outer:[f32;4],inner:[f32;4])->bool{outer.iter().chain(inner.iter()).all(|x|x.is_finite())&&outer[2]>0.&&outer[3]>0.&&inner[2]>0.&&inner[3]>0.&&inner[0]>=outer[0]&&inner[1]>=outer[1]&&inner[0]+inner[2]<=outer[0]+outer[2]&&inner[1]+inner[3]<=outer[1]+outer[3]}
fn ink_drawn(rt:&Runtime<WindowState>,s:&Spec,m:&BodyMarker,i:&BodyIcon,parent:&str,cell:[f32;4],box_rect:[f32;4])->bool{
    let Some((r,c))=s.rows.iter().position(|r|r.key==m.cell.row).zip(s.columns.iter().position(|c|c.key==m.cell.column))else{return false};
    if !s.owner_cell_presentation.as_deref().is_some_and(|p|p.cell(r,c).is_some_and(|d|raster_ink(p,d))){return false}
    let elements=rt.elements();let positions=band_paint_positions(rt);
    fn unique<'a>(elements:&'a[rune::ElementInfo],key:&str)->Option<&'a rune::ElementInfo>{let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));let e=found.next()?;(found.next().is_none()&&e.visible==e.rect&&e.layer_opacity>0.&&e.opacity>0.&&!e.disabled).then_some(e)}
    let (Some(holder),Some(art))=(unique(&elements,&i.holder),unique(&elements,&i.art))else{return false};
    let close=|a:[f32;4],b:[f32;4]|a.iter().zip(b).all(|(a,b)|(a-b).abs()<=0.25);
    if !close(holder.rect,box_rect)||!contains(cell,holder.rect)||!in_subtree(parent,&holder.path)||!in_subtree(&holder.path,&art.path)||!contains(holder.rect,art.rect)||
        !rt.presented(&i.holder).is_some_and(|(r,o)|r==holder.rect&&o>0.)||!rt.presented(&i.art).is_some_and(|(r,o)|r==art.rect&&o>0.){return false}
    // Raster was resolved and has decoded nontransparent ink, the actual
    // keyed painted child is Drawn and both boxes are wholly unoccluded.
    // No font holder or invisible/transparent marker is icon authority.
    strict_band_uncovered(rt,holder,holder.rect,&elements,&positions)&&strict_band_uncovered(rt,art,art.rect,&elements,&positions)
}
pub(super) fn resolve(rt:&Runtime<WindowState>,scope:&Scope,pair:PairStamp,m:&BodyMarker,parent:&str,cell:[f32;4],p:[f32;2],gesture:BodyGesture)->Option<BodyAction>{
    let s=spec_for(&rt.state,scope,pair)?;let profile=s.owner_header.as_ref()?.body_action_profile.as_ref()?;
    if !inside(cell,p){return None}
    if let Some(i)=&m.icon{
        let local=i.local?.map(f32::from_bits);let size=i.size.map(f32::from_bits);
        if (cell[2]-size[0]).abs()>0.25||(cell[3]-size[1]).abs()>0.25{return None}
        let reserved=[cell[0]+local[0],cell[1]+local[1],local[2],local[3]];
        if inside(reserved,p){if !ink_drawn(rt,s,m,i,parent,cell,reserved){return None}return gesture_action(profile,s,m,true,gesture)}
    }
    gesture_action(profile,s,m,false,gesture)
}
pub(super) fn resolve_copy(s:&WindowState,scope:&Scope,pair:PairStamp,m:&BodyMarker)->Option<BodyAction>{
    if !m.copy_focus{return None}
    let spec=spec_for(s,scope,pair)?;let p=spec.owner_header.as_ref()?.body_action_profile.as_ref()?;
    let target=cell_target(&m.cell);let mut matches=p.bindings.iter().filter(|b|b.target==target&&b.anchor==BodyAnchor::FocusedCell&&p.command(&b.command).is_some_and(|c|c.gesture==BodyGesture::CopyChord));
    let b=matches.next()?;if matches.next().is_some(){return None}
    let a=BodyAction::Invoke{command:b.command.clone(),target,gesture:BodyGesture::CopyChord,anchor:BodyAnchor::FocusedCell,pressed_cell:None};
    p.validate_action(&a,&spec.columns,&spec.rows).ok()?;Some(a)
}

/// Next cell from the exact focused and owner-selected current cell, in the
/// actual finite visible row/column order. No stock selection or source Apply.
pub(super) fn resolve_navigation(s:&WindowState,scope:&Scope,pair:PairStamp,m:&BodyMarker,direction:BodyDirection)->Option<BodyAction>{
    if !m.navigate_focus{return None}let spec=spec_for(s,scope,pair)?;let p=spec.owner_header.as_ref()?.body_action_profile.as_ref()?;
    let from=cell_target(&m.cell);let target=p.navigation_target(&from,direction,&spec.columns,&spec.rows)?;
    let action=BodyAction::Navigate{from,target,direction};p.validate_action(&action,&spec.columns,&spec.rows).ok()?;Some(action)
}
