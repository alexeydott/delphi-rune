// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! True nested retained CPU render/scroll proof only; no native owner action.
use super::*;
use crate::owner_header_tests::detail_tests::{raster_fixture,RasterFixture};
const MASTER_H:f32=420.;
fn runtime(f:&RasterFixture,w:f32,dark:bool,scale:f32)->(Runtime<WindowState>,String){
    let size=(w,MASTER_H);
    let mut tree:UiNode=serde_json::from_value(json!({"kind":"form","name":"NeutralMasterRoot","w":w,"h":MASTER_H,"fmx_layout":true,
        "children":[{"kind":"table","name":"Grid","x":0,"y":0,"w":w,"h":MASTER_H,"align":"client","data_nav":{"empty_view":true}}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let mut parent=f.parent.clone();parent.w=w;parent.h=MASTER_H;parent.x=0.;parent.y=0.;parent.align=tree.children[0].align.clone();
    tree.children[0]=parent;
    let mut state=WindowState::with_theme(GuiClient::render_only(),ViewSnapshot{stamp:ViewStamp::default(),tree,
        owner_menu:None,ribbon_source_pending:false,ribbon_source_terminal:None,overlays:Default::default()},None,crate::theme::WindowTheme::preview(dark),true);
    let child=super::super::detail::install_test_view(&mut state,f.view.clone());
    let mut rt=rune::AppSpec::without_init("Neutral inline detail",size,render).with_state(state).headless_runtime(size,rune::Env::new(dark,scale));
    attach_text(&mut rt.text.atlas);(rt,child)
}
fn master(rt:&Runtime<WindowState>)->String{root_key(rt.state.snapshot.stamp,"Grid")}
fn retained_master(rt:&Runtime<WindowState>)->&Arc<crate::data_nav::Spec>{&rt.state.snapshot.tree.children[0].data_nav.as_ref().unwrap().0}
#[test]
fn c1_actual_inline_child_header_rows_scroll_and_compact_catalogue(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5]{
        let f=raster_fixture(24,true);let (mut rt,child)=runtime(&f,w,dark,scale);let pixels=paint(&mut rt);
        let root=master(&rt);let master_cell=elem(&rt,&table_cell_key(&root,CellCoord::new(0,0)));
        let child_cell=elem(&rt,&table_cell_key(&child,CellCoord::new(0,0)));
        let child_panel=elem(&rt,&format!("{child}-detail-panel"));let next=elem(&rt,&table_cell_key(&root,CellCoord::new(1,0)));
        assert!(master_cell.visible[2]>60.&&master_cell.visible[3]>10.);
        assert!(child_panel.visible[2]>w*0.6&&child_panel.visible[3]>100.);
        assert!(child_panel.rect[1]>=master_cell.rect[1]+master_cell.rect[3]);
        assert!(next.rect[1]>=child_panel.rect[1]+child_panel.rect[3]);
        assert!(child_cell.visible[2]>60.&&child_cell.visible[3]>10.);
        let mt=descendant_text(&rt,&master_cell,"Master row 1");let ct=descendant_text(&rt,&child_cell,"Detail row 1");
        assert!(ink_range(&rt,&pixels,mt.visible)>60&&ink_range(&rt,&pixels,ct.visible)>60);
        let parent_spec=f.parent.data_nav.as_ref().unwrap().0.clone();assert!(Arc::ptr_eq(retained_master(&rt),&parent_spec));
        assert_eq!(retained_master(&rt).rows.len(),24);assert_eq!(rt.state.snapshot.tree.children.len(),1);
        let root_vp=format!("{root}-viewport");let child_vp=format!("{child}-viewport");
        let before=rt.scroll_offset_f64(&root_vp).unwrap();let child_before=rt.scroll_offset_f64(&child_vp).unwrap();
        let max=rt.scroll_max_f64(&child_vp).unwrap();assert!(max.1>56.);
        let child_x=40_f64.min(max.0);if w<500.{assert!(child_x>0.);}
        let vp=child_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(vp,child_x,56.);});frames(&mut rt);
        assert_eq!(rt.scroll_offset_f64(&root_vp).unwrap(),before);let child_after=rt.scroll_offset_f64(&child_vp).unwrap();
        assert!(child_after.1>child_before.1+40.&&(child_after.0-child_x).abs()<1.);
        close(elem(&rt,&table_cell_key(&root,CellCoord::new(0,0))).rect[1],master_cell.rect[1]);
        // Actual child local chooser opens in the child viewport, not master.
        click(&mut rt,&format!("{child}-column-chooser"));let popup=elem(&rt,&format!("{child}-chooser-popup"));assert!(popup.visible[2]>0.&&popup.visible[3]>0.);
        assert!(rt.elements().iter().all(|e|e.exiting||e.key.as_deref()!=Some(format!("{root}-chooser-popup").as_str())));
        let child_marker=format!("rune-owner-chooser:{child}");
        assert!(rt.elements().iter().all(|e|e.exiting||!e.test_id.as_deref().is_some_and(|id|id.starts_with(&child_marker))));
        click(&mut rt,&format!("{child}-chooser-close"));assert!(rt.state.owner_cell_ui.chrome_open.is_none());
        let vp=root_vp.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(vp,before.0,28.);});frames(&mut rt);
        assert!(rt.scroll_offset_f64(&root_vp).unwrap().1>before.1+20.);
        let child_after_master=rt.scroll_offset_f64(&child_vp).unwrap();
        assert!((child_after_master.0-child_after.0).abs()<1.&&(child_after_master.1-child_after.1).abs()<1.);
        assert!(Arc::ptr_eq(retained_master(&rt),&parent_spec));assert!(rt.state.owner_cell_ui.native_scope().is_none());
    }}}
}
#[test]
fn c1_inline_zero_child_and_exact_collapse_retire_local_view(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for (rows,visible) in [(0,true),(4,false)]{
        let mut f=raster_fixture(rows,visible);let (mut rt,child)=runtime(&f,480.,false,1.5);let _=paint(&mut rt);let root=master(&rt);
        let panel=elem(&rt,&format!("{child}-detail-panel"));assert!(panel.visible[3]>100.);
        assert!(elem(&rt,&format!("{child}-column-chooser")).visible[3]>0.);
        let child_spec=f.view.node().data_nav.as_ref().unwrap().0.clone();assert_eq!(child_spec.rows.len(),0);
        assert_eq!(child_spec.columns.len(),if visible{2}else{0});
        let prefix=format!("{child}-");assert!(rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(format!("{prefix}filter-status").as_str())));
        let before=elem(&rt,&table_cell_key(&root,CellCoord::new(1,0))).rect[1];
        click(&mut rt,&format!("{child}-column-chooser"));assert!(rt.state.owner_cell_ui.chrome_open.is_some());
        f.collapse();rt.update(|s,_|s.update_fields(false));frames(&mut rt);
        assert!(rt.state.owner_cell_ui.detail_mount.is_none()&&rt.state.owner_cell_ui.chrome_open.is_none());
        assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&prefix))));
        let after=elem(&rt,&table_cell_key(&root,CellCoord::new(1,0))).rect[1];close(before-after,super::super::detail::EXTENT);
        assert_eq!(retained_master(&rt).rows.len(),24);assert!(rt.state.owner_cell_ui.native_scope().is_none());
    }
}

#[test]
fn c1_removed_master_retires_child_local_popup_without_resurrection(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut f=raster_fixture(4,true);let (mut rt,child)=runtime(&f,480.,false,1.);frames(&mut rt);
    click(&mut rt,&format!("{child}-column-chooser"));assert!(rt.state.owner_cell_ui.chrome_open.is_some());
    // Real authored tree removal/reappearance; retained mount is not an
    // authorization to resurrect a disappeared master or its child popup.
    let removed=rt.state.snapshot.tree.children[0].clone();
    rt.update(|s,_|{s.snapshot.tree.children.clear();s.update_fields(false);});frames(&mut rt);
    assert!(rt.state.owner_cell_ui.detail_mount.is_none()&&rt.state.owner_cell_ui.chrome_open.is_none());
    rt.update(|s,_|{s.snapshot.tree.children.push(removed);s.update_fields(false);});frames(&mut rt);
    assert!(rt.state.owner_cell_ui.detail_mount.is_none());
    assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&child))));
    f.collapse();
}

#[test]
fn c1t_real_chevron_gutter_visible_and_shared_alignment_no_stock_effect(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5]{
        let mut f=raster_fixture(4,true);f.parent.owner_detail_catalogue=Some(Arc::new(f.catalogue()));
        let (mut rt,child)=runtime(&f,w,dark,scale);let _=paint(&mut rt);let root=master(&rt);
        let mark=format!("{root}-detail-chevron-693a31");let chev=elem(&rt,&mark);
        let master_cell=elem(&rt,&table_cell_key(&root,CellCoord::new(0,0)));
        let first_filter=elem(&rt,&format!("{root}-inline-filter-0"));let header=elem(&rt,&format!("{root}-header"));
        assert!(chev.visible[2]>=20.&&chev.visible[3]>10.);close(chev.rect[0]+super::super::detail::GUTTER,master_cell.rect[0]);close(first_filter.rect[0],master_cell.rect[0]);close(header.rect[0],chev.rect[0]);
        let test_id=format!("rune-owner-chooser:{mark}");assert_eq!(chev.test_id.as_deref(),Some(test_id.as_str()));
        let child_native_prefix=format!("rune-owner-chooser:{child}");assert!(rt.elements().iter().all(|e|e.exiting||!e.test_id.as_deref().is_some_and(|v|v.starts_with(&child_native_prefix))));
        // Stock semantic click is only a barrier, cannot mint or collapse.
        click(&mut rt,&mark);assert!(rt.state.owner_cell_ui.detail_mount.is_some());
        f.collapse();let catalogue=Arc::new(f.catalogue());rt.update(|state,_|{state.snapshot.tree.children[0].owner_detail_catalogue=Some(catalogue);state.update_fields(false);});frames(&mut rt);
        let closed=elem(&rt,&mark);assert!(closed.visible[2]>=20.&&rt.state.owner_cell_ui.detail_mount.is_none());
        assert!(rt.elements().iter().all(|e|e.exiting||!e.key.as_ref().is_some_and(|k|k.starts_with(&child))));
        assert_eq!(retained_master(&rt).rows.len(),24);assert!(rt.state.owner_cell_ui.native_scope().is_none());
    }}}
}

#[test]
fn c1t_child_sticks_to_master_horizontal_aperture_and_keeps_own_scroll(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5]{
        let mut f=crate::owner_header_tests::detail_tests::raster_fixture_wide(24,true);
        f.parent.owner_detail_catalogue=Some(Arc::new(f.catalogue()));let (mut rt,child)=runtime(&f,w,dark,scale);let _=paint(&mut rt);
        let root=master(&rt);let rv=format!("{root}-viewport");let cv=format!("{child}-viewport");let pk=format!("{child}-detail-panel");
        let before=elem(&rt,&pk);let parent_vp=elem(&rt,&rv);let child_vp=elem(&rt,&cv);
        let header_key=format!("{root}-header");let row_key=format!("{}-master",table_row_key(&root,"i:1"));
        let header_before=elem(&rt,&header_key).rect[0];let row_before=elem(&rt,&row_key).rect[0];close(header_before,row_before);
        close(before.rect[0],parent_vp.rect[0]+16.);assert!(before.visible[2]>=before.rect[2]-2.&&child_vp.visible[2]>100.);
        let mx=rt.scroll_max_f64(&rv).unwrap().0;assert!(mx>120.);
        let cm=rt.scroll_max_f64(&cv).unwrap();assert!(cm.1>48.);
        let ck=cv.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(ck,cm.0.min(40.),48.);});frames(&mut rt);
        let child_offset=rt.scroll_offset_f64(&cv).unwrap();assert!(child_offset.1>40.);
        let rk=rv.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(rk,mx,0.);});frames(&mut rt);let pixels=paint(&mut rt);
        let after=elem(&rt,&pk);let after_vp=elem(&rt,&cv);
        assert!((rt.scroll_offset_f64(&rv).unwrap().0-mx).abs()<1.);
        close(after.rect[0],before.rect[0]);close(after.rect[1],before.rect[1]);close(after.rect[2],before.rect[2]);
        close(after.visible[2],before.visible[2]);close(after_vp.visible[2],child_vp.visible[2]);
        let header_after=elem(&rt,&header_key).rect[0];let row_after=elem(&rt,&row_key).rect[0];close(header_after,row_after);close(header_before-header_after,mx as f32);close(row_before-row_after,mx as f32);
        let child_after=rt.scroll_offset_f64(&cv).unwrap();assert!((child_after.0-child_offset.0).abs()<1.&&(child_after.1-child_offset.1).abs()<1.);
        // Actual child local chooser remains hit-test reachable in the stuck
        // aperture at max master X; its title is genuinely painted.
        let chooser=format!("{child}-column-chooser");let select=elem(&rt,&chooser);assert!(select.visible[2]>15.&&select.visible[3]>15.);
        let chrome=elem(&rt,&format!("{child}-chrome-stack"));let chrome_bottom=chrome.rect[1]+chrome.rect[3];
        let (row_index,painted_cell)=(0..24).find_map(|i|{
            let k=table_cell_key(&child,CellCoord::new(i,0));rt.elements().into_iter().find(|e|e.key.as_deref()==Some(k.as_str())&&e.visible[2]>60.&&e.visible[3]>12.&&e.rect[1]>=chrome_bottom-0.25).map(|e|(i,e))
        }).expect("real visible child row below sticky chrome at max master horizontal scroll");
        let caption=descendant_text(&rt,&painted_cell,&format!("Detail row {}",row_index+1));assert!(ink_range(&rt,&pixels,caption.visible)>60);
        click(&mut rt,&chooser);let popup=elem(&rt,&format!("{child}-chooser-popup"));assert!(popup.visible[2]>100.&&popup.visible[3]>20.);
        assert!(rt.elements().iter().all(|e|e.exiting||e.key.as_deref()!=Some(format!("{root}-chooser-popup").as_str())));
        click(&mut rt,&format!("{child}-chooser-close"));let final_offset=rt.scroll_offset_f64(&cv).unwrap();assert!((final_offset.0-child_offset.0).abs()<1.&&(final_offset.1-child_offset.1).abs()<1.);
        assert_eq!(retained_master(&rt).rows.len(),24);assert!(rt.state.owner_cell_ui.native_scope().is_none());
    }}}
}
