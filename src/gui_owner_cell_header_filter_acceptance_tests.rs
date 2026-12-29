// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Independent neutral finite header-filter comparator. Real retained
//! production view + CPU raster, never native Session or OS input authority.
use super::*;
use crate::{
    data_nav::{Column,Row},
    host::{GuiClient,ViewSnapshot,WINDOW_TEST_LOCK},
    owner_cell::{Capabilities,View},
    owner_cell_presentation::Input,
    owner_cell_wire::Object,
};
use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};

const W:f32=472.;
const H:f32=180.;
const CW:f32=110.;
const FIRST:&str="i:11";
const SECOND:&str="u:11";
const UNSUPPORTED:&str="s:dW5zdXBwb3J0ZWQ";
const EXTRA:&str="i:-99";
const LONG:&str="Identical long column caption with many words";
const TABLE:&str="NeutralGrid";
const OCCLUDER:&str="neutral-filter-foreign-cover";

fn owned_stamp()->Stamp{
    Stamp{generation:1,revision:1,data_epoch:1,source_epoch:1,scope_epoch:1,
        geometry_epoch:1,attachment:1,focus_epoch:1}
}
fn column(key:&str)->Column{
    Column{key:key.into(),label:LONG.into(),width:CW,editable:false}
}
fn rendered_view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    el().key("neutral-header-root").size(W,H)
        .child(super::super::view::view(s,cx))
}
thread_local! {
    // Fixture-only, guarded by WINDOW_TEST_LOCK and reset by CoverScope.
    static COVER:std::cell::Cell<Option<[f32;4]>>=const{std::cell::Cell::new(None)};
}
struct CoverScope;
impl Drop for CoverScope{
    fn drop(&mut self){COVER.with(|c|c.set(None))}
}
fn covered_view(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    let root=rendered_view(s,cx);
    if let Some([x,y,w,h])=COVER.with(|c|c.get()){
        root.child(el().key(OCCLUDER).absolute(x,y).size(w,h)
            .fill(Color::srgb(0xa91492)).inert())
    }else{root}
}
fn fixture(dark:bool,scale:f32,width:f32,rows:usize,swapped:bool,
           filters:Option<[bool;2]>,covered:bool)->Runtime<WindowState>{
    let mut tree:UiNode=serde_json::from_value(serde_json::json!({
        "kind":"form","name":"NeutralRoot","w":W,"h":H,"children":[
            {"kind":"table","name":TABLE,"x":8,"y":8,"w":width,"h":164,
             "data_nav":{"empty_view":true}}
        ]
    })).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let spec=Arc::make_mut(&mut tree.children[0].data_nav.as_mut().unwrap().0);
    spec.empty_view=false;
    spec.columns=if swapped{[SECOND,FIRST,UNSUPPORTED,EXTRA]}else{[FIRST,SECOND,UNSUPPORTED,EXTRA]}
        .into_iter().map(column).collect();
    spec.rows=(0..rows).map(|r|Row{key:format!("i:{}",r+1),
        cells:vec!["Synthetic A".into(),"Synthetic B".into(),"Synthetic C".into(),"Synthetic D".into()]}).collect();
    spec.sort=UNSUPPORTED.into();spec.descending=true;
    if let Some([first,second])=filters{
        let Object(input):Object<Input>=serde_json::from_value(serde_json::json!({
            "assets":[],"row_heights":[],"cells":[],
            "header_filters":[
                {"column":FIRST,"active":first,"accessible_name":if first{"Filter first, active"}else{"Filter first"}},
                {"column":SECOND,"active":second,"accessible_name":if second{"Filter second, active"}else{"Filter second"}}
            ]
        })).unwrap();
        spec.owner_cell_presentation=Some(Arc::new(Presentation::prepare(
            input,&spec.rows,&spec.columns,false,None).unwrap()));
    }
    spec.owner_cell=Some(Arc::new(View{
        stamp:owned_stamp(),active:(rows>0).then(||Cell{row:"i:1".into(),column:EXTRA.into()}),
        capabilities:Capabilities::default(),interactive:false,presented:false,
        accepted_first:None,pending:None,busy:false,header_filter_presented:vec![],
    }));
    let state=WindowState::with_theme(
        GuiClient::render_only(),ViewSnapshot{stamp:ViewStamp::default(),tree,owner_menu:None,
            ribbon_source_pending:false,ribbon_source_terminal:None,overlays:Default::default()},
        None,crate::theme::WindowTheme::preview(dark),true);
    let f:fn(&WindowState,&mut rune::Cx<WindowState>)->El=
        if covered{covered_view}else{rendered_view};
    let mut rt=rune::AppSpec::without_init("Neutral direct header filter",(W,H),f)
        .with_state(state).headless_runtime((W,H),rune::Env::new(dark,scale));
    attach_text(&mut rt.text.atlas);
    rt
}
struct Raster{pixels:Vec<u8>,w:u32,h:u32,scale:f32}
fn paint(rt:&mut Runtime<WindowState>)->Raster{
    for _ in 0..12{rt.frame(1./60.);}
    let scale=rt.core().env.scale;
    let w=(W*scale).round() as u32;let h=(H*scale).round() as u32;
    let mut pixels=vec![0;w as usize*h as usize*4];
    let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color())
        .spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut Target::new(&mut pixels,w,h)).unwrap();
    Raster{pixels,w,h,scale}
}
fn center(r:[f32;4])->[f32;2]{[r[0]+r[2]*0.5,r[1]+r[3]*0.5]}
fn glyphs(rt:&Runtime<WindowState>)->Vec<rune::ElementInfo>{
    rt.elements().into_iter().filter(|e|!e.exiting&&e.test_id.as_deref()
        .is_some_and(|id|id.starts_with(HEADER_FILTER_MARK))).collect()
}
fn actual_marker(rt:&Runtime<WindowState>,key:&str)->(rune::ElementInfo,HeaderMarker){
    let found:Vec<_>=glyphs(rt).into_iter().filter_map(|e|{
        let m=picked_header(rt,center(e.rect))?;
        (m.column==key&&e.key.as_deref()==Some(m.key.as_str())).then_some((e,m))
    }).collect();
    assert_eq!(found.len(),1,"exact one actual marker for stable column {key}");
    found.into_iter().next().unwrap()
}
fn actual_geometry(rt:&Runtime<WindowState>,key:&str)->HeaderGeometry{
    let geometry=window_cells(rt);
    geometry.get(TABLE).and_then(|g|g.headers.get(key)).cloned()
        .expect("actual current full/uncovered retained header geometry")
}
fn no_native_authority(rt:&Runtime<WindowState>){
    assert!(rt.state.owner_cell_ui.native_scope().is_none());
    assert!(rt.state.owner_cell_ui.frames.is_empty());
    let v=rt.state.nav.tables[TABLE].source.owner_cell.as_ref().unwrap();
    assert_eq!(v.stamp,owned_stamp());
    assert!(!v.busy&&!v.interactive&&!v.presented&&v.pending.is_none());
    for e in glyphs(rt){
        if let Some(m)=picked_header(rt,center(e.rect)){
            assert!(current_header_hit(rt,&m,center(e.rect)).is_none());
        }
    }
}
fn unchanged_source(rt:&Runtime<WindowState>,rows:usize,swapped:bool){
    let s=&rt.state.nav.tables[TABLE].source;
    assert_eq!(s.rows.len(),rows);
    assert_eq!(s.sort,UNSUPPORTED);assert!(s.descending);
    let keys:Vec<_>=s.columns.iter().map(|c|c.key.as_str()).collect();
    assert_eq!(keys,if swapped{[SECOND,FIRST,UNSUPPORTED,EXTRA]}else{[FIRST,SECOND,UNSUPPORTED,EXTRA]});
    let active=s.owner_cell.as_ref().unwrap().active.as_ref();
    if rows==0{assert!(active.is_none())}else{
        assert_eq!(active,Some(&Cell{row:"i:1".into(),column:EXTRA.into()}));
    }
}
fn contained(a:[f32;4],b:[f32;4])->bool{
    a[0]>=b[0]-0.01&&a[1]>=b[1]-0.01
        &&a[0]+a[2]<=b[0]+b[2]+0.01&&a[1]+a[3]<=b[1]+b[3]+0.01
}
fn pixel_changes(a:&Raster,b:&Raster,rect:[f32;4])->(usize,usize){
    assert_eq!((a.w,a.h,a.scale),(b.w,b.h,b.scale));
    let [x,y,w,h]=rect.map(|v|v*a.scale);
    let (mut inside,mut outside)=(0,0);
    for py in 0..a.h{for px in 0..a.w{
        let i=(py as usize*a.w as usize+px as usize)*4;
        if a.pixels[i..i+4]!=b.pixels[i..i+4]{
            // Pixel-edge snap/AA allowance only; do not ignore another cell.
            if (px as f32)>=x.floor()-1.&&(px as f32)<(x+w).ceil()+1.
                &&(py as f32)>=y.floor()-1.&&(py as f32)<(y+h).ceil()+1.{inside+=1}
            else{outside+=1}
        }
    }}
    (inside,outside)
}
fn check_visible(rt:&Runtime<WindowState>,key:&str,name:&str)->[f32;4]{
    let(e,m)=actual_marker(rt,key);
    assert_eq!(m.stamp,owned_stamp());assert_eq!(m.table,TABLE);
    assert_eq!(e.rect[2..],[HEADER_FILTER_WIDTH,ROW_H]);assert_eq!(e.visible,e.rect);
    assert_eq!(e.label.as_deref(),Some(name));
    // The canonical Linux bridge omits the semantic a11y tree. The
    // authored label and all visual/actual hit proofs stay mandatory there.
    #[cfg(any(windows,feature="date-test-a11y"))]
    assert_eq!(e.accessible_name.as_deref(),Some(name));
    #[cfg(not(any(windows,feature="date-test-a11y")))]
    assert!(e.accessible_name.is_none());
    assert!(!e.focusable&&!e.focused);
    assert!(picked(rt,center(e.rect)).is_none(),"glyph cannot be a body cell");
    let g=actual_geometry(rt,key);
    assert_eq!((g.marker,g.path,g.rect),(m,e.path.clone(),e.rect));
    let all=rt.elements();
    let parent=all.iter().find(|p|p.role=="columnheader"&&descendant(&p.path,&e.path))
        .expect("actual parent column header");
    assert!(contained(e.rect,parent.rect));
    assert!((e.rect[0]+e.rect[2]-parent.rect[0]-parent.rect[2]).abs()<=0.25);
    let cap=all.iter().find(|p|p.text.as_deref()==Some(LONG)&&descendant(&parent.path,&p.path))
        .expect("actual long caption");
    assert!(cap.truncate);
    assert!(cap.visible[0]+cap.visible[2]<=e.rect[0]+0.25,
        "caption reserved area may not overlap the filter glyph");
    assert!(picked_header(rt,center(cap.rect)).is_none());
    e.rect
}

#[test]
fn neutral_header_filter_actual_raster_theme_dpi_and_non_glyph_invariance(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true]{for scale in [1.,1.5]{
        let mut normal=fixture(dark,scale,456.,1,false,Some([false,false]),false);
        let normal_pixels=paint(&mut normal);
        let a=check_visible(&normal,FIRST,"Filter first");
        let b=check_visible(&normal,SECOND,"Filter second");
        assert_ne!(a,b);assert_eq!(glyphs(&normal).len(),2);
        let mut active=fixture(dark,scale,456.,1,false,Some([true,false]),false);
        let active_pixels=paint(&mut active);
        assert_eq!(check_visible(&active,FIRST,"Filter first, active"),a);
        assert_eq!(check_visible(&active,SECOND,"Filter second"),b);
        let(changed,other)=pixel_changes(&normal_pixels,&active_pixels,a);
        assert!(changed>20,"actual active/inactive pixel distinction: dark={dark}, scale={scale}");
        assert_eq!(other,0,"active-state paint must not move/paint caption, other glyph, sort or body");
        let mut omitted=fixture(dark,scale,456.,1,false,None,false);
        let _=paint(&mut omitted);
        assert!(glyphs(&omitted).is_empty());
        let off=window_cells(&omitted);
        assert!(off.get(TABLE).is_none_or(|g|g.headers.is_empty()));
        for rt in [&normal,&active,&omitted]{
            assert_eq!(rt.elements().iter().filter(|e|!e.exiting&&e.role=="columnheader").count(),4);
            unchanged_source(rt,1,false);no_native_authority(rt);
        }
    }}
}

#[test]
fn neutral_header_filter_zero_rows_reordered_same_caption_stable_identity(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut a=fixture(false,1.5,456.,0,false,Some([true,false]),false);
    let _=paint(&mut a);
    let first=check_visible(&a,FIRST,"Filter first, active");
    let second=check_visible(&a,SECOND,"Filter second");
    let actual=window_cells(&a);assert!(actual[TABLE].cells.is_empty());
    assert_eq!(actual[TABLE].headers.len(),2);
    let mut b=fixture(false,1.5,456.,0,true,Some([true,false]),false);
    let _=paint(&mut b);
    assert_eq!(check_visible(&b,FIRST,"Filter first, active"),second);
    assert_eq!(check_visible(&b,SECOND,"Filter second"),first);
    let actual=window_cells(&b);assert!(actual[TABLE].cells.is_empty());
    assert_eq!(actual[TABLE].headers.len(),2);
    unchanged_source(&a,0,false);unchanged_source(&b,0,true);
    no_native_authority(&a);no_native_authority(&b);
}

#[test]
fn neutral_header_filter_actual_clip_scroll_occlusion_are_negative_only(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut narrow=fixture(false,1.,205.,12,false,Some([true,false]),false);
    let _=paint(&mut narrow);
    let clipped=glyphs(&narrow).into_iter().find(|e|
        e.label.as_deref()==Some("Filter second")).expect("actual clipped second glyph");
    assert!(clipped.visible[2]>0.&&clipped.visible[2]<clipped.rect[2],
        "real partially clipped glyph, not merely absent metadata");
    let actual=window_cells(&narrow);
    assert!(!actual.get(TABLE).is_some_and(|g|g.headers.contains_key(SECOND)));
    let before=check_visible(&narrow,FIRST,"Filter first, active");
    let root=root_key(narrow.state.snapshot.stamp,TABLE);
    let viewport=format!("{root}-viewport");
    let max=narrow.scroll_max_f64(&viewport).expect("actual scroll container");
    assert!(max.0>=100.&&max.1>=56.);
    let key=viewport.clone();
    narrow.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(key,100.,56.);});
    let _=paint(&mut narrow);
    let off=narrow.scroll_offset_f64(&viewport).unwrap();
    assert!((off.0-100.).abs()<=0.25&&(off.1-56.).abs()<=0.25);
    let after=check_visible(&narrow,SECOND,"Filter second");
    assert!((after[1]-before[1]).abs()<=0.25,"actual sticky header stays on its top");
    let g=window_cells(&narrow);
    assert!(!g.get(TABLE).is_some_and(|x|x.headers.contains_key(FIRST)));
    unchanged_source(&narrow,12,false);no_native_authority(&narrow);

    let mut clear=fixture(true,1.5,456.,1,false,Some([true,false]),true);
    let clear_pixels=paint(&mut clear);
    let first=check_visible(&clear,FIRST,"Filter first, active");
    // Cover only a real corner, not the center. A positive center pick cannot
    // substitute for the complete uncovered actual paint proof.
    let cover=[first[0]+1.,first[1]+1.,5.,5.];
    let _reset=CoverScope;
    COVER.with(|c|c.set(Some(cover)));
    let mut covered=fixture(true,1.5,456.,1,false,Some([true,false]),true);
    let covered_pixels=paint(&mut covered);
    assert!(covered.elements().iter().any(|e|e.key.as_deref()==Some(OCCLUDER)
        &&e.inert&&e.visible==e.rect&&overlapping(e.rect,first)));
    assert_eq!(picked_header(&covered,center(first)).unwrap().column,FIRST);
    let(changed,other)=pixel_changes(&clear_pixels,&covered_pixels,cover);
    assert!(changed>0);assert_eq!(other,0);
    let g=window_cells(&covered);
    assert!(!g.get(TABLE).is_some_and(|x|x.headers.contains_key(FIRST)));
    assert!(g.get(TABLE).is_some_and(|x|x.headers.contains_key(SECOND)));
    COVER.with(|c|c.set(None));
    covered.invalidate();
    let _=paint(&mut covered);
    assert_eq!(check_visible(&covered,FIRST,"Filter first, active"),first);
    no_native_authority(&covered);unchanged_source(&covered,1,false);
}
