// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual retained owner-grid preview tests, extending the direct header filter
//! neutral fixture lineage: real CPU raster and local pointer/scroll mechanics,
//! no native input claim, external source callback, business data or OS window.
use super::*;
use crate::{data_nav::{Column,Row},host::{GuiClient,ViewSnapshot,WINDOW_TEST_LOCK},
    owner_cell::{Capabilities,View},owner_cell_presentation::Input,owner_cell_wire::Object};
use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target};
use serde_json::{Value,json};

const TABLE:&str="NeutralCatalogueGrid";
const HEIGHT:f32=344.;
const LONG:&str="Длинное название поля для проверки полного описания";
fn stamp()->Stamp{Stamp{generation:1,revision:1,data_epoch:1,source_epoch:1,scope_epoch:1,
    geometry_epoch:1,attachment:1,focus_epoch:1}}
fn caption(i:usize)->String{if i<2{LONG.into()}else{format!("Поле каталога {}",i+1)}}
fn wire_key(i:usize)->String{if i==0{"i:11".into()}else if i==1{"u:11".into()}else{format!("u:{}",100+i)}}
fn cols(n:usize)->Vec<Column>{(0..n).map(|i|Column{key:wire_key(i),label:caption(i),
    width:100.+(i%3) as f32*12.,editable:false}).collect()}
fn rows(n:usize,c:usize)->Vec<Row>{(0..n).map(|i|Row{key:format!("i:{}",i+1),
    cells:(0..c).map(|j|format!("R{} C{}",i+1,j+1)).collect()}).collect()}
fn preview_json(visible:usize)->Value{
    json!({"assets":[],"row_heights":[],"cells":[],
        "grid_chrome_preview":{"instance":"neutral-root","summary":"Committed criterion (opaque)",
            "columns":(0..37).map(|i|{
                let mut c=json!({"key":wire_key(i),"caption":caption(i),"visible":i<visible});
                if i!=2{c["filter_text"]=json!(if i==1{"Alpha"}else{""});}c
            }).collect::<Vec<_>>()}})
}
fn parsed(v:Value)->Input{let Object(x)=serde_json::from_value::<Object<Input>>(v).unwrap();x}
fn presentation(v:Value,r:&[Row],c:&[Column])->Presentation{
    Presentation::prepare(parsed(v),r,c,false,None).unwrap()
}
fn render(s:&WindowState,cx:&mut rune::Cx<WindowState>)->El{
    el().size(s.snapshot.tree.w,s.snapshot.tree.h).key("neutral-chrome-test-root")
        .child(super::super::view::view(s,cx))
}
fn fixture(w:f32,dark:bool,scale:f32,nrows:usize,ncols:usize)->Runtime<WindowState>{
    fixture_mode(w,dark,scale,nrows,ncols,false)
}
fn fixture_mode(w:f32,dark:bool,scale:f32,nrows:usize,ncols:usize,integrated:bool)->Runtime<WindowState>{
    fixture_profile(w,dark,scale,nrows,ncols,integrated,false)
}
fn fixture_profile(w:f32,dark:bool,scale:f32,nrows:usize,ncols:usize,integrated:bool,b1:bool)->Runtime<WindowState>{
    let size=if integrated{(w,HEIGHT)}else{(w+16.,HEIGHT+16.)};
    let mut authored=json!({"kind":"form","name":"NeutralRoot","w":size.0,"h":size.1,
        "children":[{"kind":"table","name":TABLE,"x":8,"y":8,"w":w,"h":HEIGHT,
           "data_nav":{"empty_view":true}}]});
    // Match the embedded smoke's client-aligned FMX-style host geometry.
    if integrated{
        authored["fmx_layout"]=json!(true);
        authored["children"][0]["align"]=json!("client");
        authored["children"][0]["x"]=json!(0);authored["children"][0]["y"]=json!(0);
    }
    let mut tree:UiNode=serde_json::from_value(authored).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let spec=Arc::make_mut(&mut tree.children[0].data_nav.as_mut().unwrap().0);
    // Match real owner Snapshot::replace: zero visible columns is the genuine
    // wire empty_view with no physical rows; logical owner totals are separate.
    assert!(ncols>0||nrows==0);
    spec.empty_view=ncols==0;spec.columns=cols(ncols);spec.rows=rows(nrows,ncols);
    if integrated{
        // The same immutable HeaderRender constructor used by the actual
        // worker's admitted pair; no raw preview property or second writer.
        // This is raster-only: no native lease/claim or business callback.
        use crate::owner_header::{Header,HeaderColumn,HeaderRender,HeaderStamp,BodyStamp,PairStamp,Scope,Instance,Preset};
        let mut header=Header{stamp:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},
            columns:(0..37).map(|i|HeaderColumn{key:wire_key(i),caption:caption(i),visible:i<ncols,
                mandatory:false,eligible:true,visibility:true,movable:false,sort:true,filter_active:i==1,
                filter_summary:if i==1{"Alpha".into()}else{String::new()},width_dip:100.+(i%3) as f32*12.,resize:None,inline_filter:None}).collect(),
            visible_order:spec.columns.iter().map(|c|c.key.clone()).collect(),sort:vec![],
            presets:vec![Preset{key:"t:default".into(),caption:"Default".into(),enabled:true}],
            source_total:nrows as u64,allow_zero_visible:true,allow_multi_sort:false,
            owner_summary:"Committed criterion (opaque)".into(),inline_filter_profile:None};
        if b1{
            use crate::owner_header::{FilterProfile,FilterProjection,FilterCommitted,FilterPolicy,FilterCriterion,FilterScalar,FilterOperator,FilterEditor,FilterEntry,FilterEmpty,FilterValueKind};
            header.inline_filter_profile=Some(FilterProfile::B1);
            for c in &mut header.columns{
                c.inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:if c.filter_active{
                    FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:c.key.clone(),operator:FilterOperator::Equal,
                        values:vec![FilterScalar::Text{value:"Alpha".into()}]}}
                }else{FilterCommitted::Absent},
                policy:Some(FilterPolicy{editor:FilterEditor::Text,operators:vec![FilterOperator::Equal,FilterOperator::Contains],
                    value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Clear})});
            }
        }
        header.validate().unwrap();
        let scope=Scope{instance:Instance{root:TABLE.into(),path:vec![]},lease:1,owner_incarnation:1,attachment:1,document_generation:1};
        assert!(scope.valid());
        spec.owner_version=Some(stamp().version());
        spec.owner_header=Some(Arc::new(HeaderRender::new(scope,PairStamp{header:header.stamp,body:BodyStamp::from(stamp())},header)));
    }else{
        spec.owner_cell_presentation=Some(Arc::new(presentation(preview_json(ncols),&spec.rows,&spec.columns)));
    }
    spec.owner_cell=Some(Arc::new(View{stamp:stamp(),active:None,capabilities:Capabilities::default(),
        interactive:false,presented:false,accepted_first:None,pending:None,busy:false,header_filter_presented:vec![]}));
    let s=WindowState::with_theme(GuiClient::render_only(),ViewSnapshot{stamp:ViewStamp::default(),tree,
        owner_menu:None,ribbon_source_pending:false,ribbon_source_terminal:None,overlays:Default::default()},
        None,crate::theme::WindowTheme::preview(dark),true);
    let mut rt=rune::AppSpec::without_init("Neutral integrated grid",size,render).with_state(s)
        .headless_runtime(size,rune::Env::new(dark,scale));
    attach_text(&mut rt.text.atlas);rt
}
fn frames(rt:&mut Runtime<WindowState>){for _ in 0..12{rt.frame(1./60.);}}
fn paint(rt:&mut Runtime<WindowState>)->Vec<u8>{
    frames(rt);
    let scale=rt.core().env.scale;
    let w=(rt.state.snapshot.tree.w*scale).round() as u32;
    let h=(rt.state.snapshot.tree.h*scale).round() as u32;
    let mut pixels=vec![0;w as usize*h as usize*4];
    let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
    let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color())
        .spatial_nodes(rt.spatial_nodes());
    painter.paint(&scene,&mut Target::new(&mut pixels,w,h)).unwrap();pixels
}
fn root(rt:&Runtime<WindowState>)->String{root_key(rt.state.snapshot.stamp,TABLE)}
fn elem(rt:&Runtime<WindowState>,key:&str)->rune::ElementInfo{
    let mut found=rt.elements().into_iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
    let a=found.next().unwrap_or_else(||panic!("missing actual {key}"));
    assert!(found.next().is_none(),"duplicate actual {key}");a
}
fn click(rt:&mut Runtime<WindowState>,key:&str){
    let e=elem(rt,key);assert!(e.visible[2]>0.&&e.visible[3]>0.);
    let [x,y,w,h]=e.visible;rt.pointer_move(x+w/2.,y+h/2.);rt.pointer_down(x+w/2.,y+h/2.);
    rt.pointer_up(x+w/2.,y+h/2.);frames(rt);
}
fn close(a:f32,b:f32){assert!((a-b).abs()<=0.25,"{a} != {b}")}
fn header(rt:&Runtime<WindowState>,index:usize)->rune::ElementInfo{
    rt.elements().into_iter().filter(|e|!e.exiting&&e.role=="columnheader").nth(index).unwrap()
}
fn verify_no_source(rt:&Runtime<WindowState>,r:usize,c:usize){
    let src=&rt.state.nav.tables[TABLE].source;
    assert_eq!((src.rows.len(),src.columns.len()),(r,c));
    assert_eq!(src.columns.iter().map(|c|c.key.clone()).collect::<Vec<_>>(),(0..c).map(wire_key).collect::<Vec<_>>());
    assert_eq!(src.rows.iter().map(|r|r.cells.clone()).collect::<Vec<_>>(),rows(r,c).iter().map(|r|r.cells.clone()).collect::<Vec<_>>());
    let view=src.owner_cell.as_ref().unwrap();assert_eq!(view.stamp,stamp());
    assert!(view.active.is_none()&&!view.busy&&!view.interactive&&view.pending.is_none()&&!view.presented);
    assert!(rt.state.owner_cell_ui.native_scope().is_none());
    assert!(rt.state.owner_cell_ui.frames.is_empty()&&window_cells(rt).is_empty());
}
#[test]
fn integrated_preview_wire_is_bounded_exact_and_not_an_action_profile(){
    let c=cols(7);let r=rows(2,7);
    let p=presentation(preview_json(7),&r,&c);
    let canon=serde_json::to_value(&p).unwrap();
    assert_eq!(canon["grid_chrome_preview"],preview_json(7)["grid_chrome_preview"]);
    let mut reversed=c.clone();reversed.reverse();
    assert!(Presentation::prepare(parsed(preview_json(7)),&r,&reversed,false,None).is_ok());
    for invalid in [0,1,2,3,4,5]{
        let mut v=preview_json(7);
        match invalid{
            0=>v["grid_chrome_preview"]["columns"][1]["key"]=json!(wire_key(0)),
            1=>v["grid_chrome_preview"]["columns"][0]["visible"]=json!(false),
            2=>v["grid_chrome_preview"]["columns"][0]["caption"]=json!("Wrong caption"),
            3=>v["grid_chrome_preview"]["columns"][8]["visible"]=json!(true),
            4=>v["grid_chrome_preview"]["summary"]=json!("line\nbreak"),
            _=>v["grid_chrome_preview"]["instance"]=json!(""),
        }
        assert!(Presentation::prepare(parsed(v),&r,&c,false,None).is_err());
    }
    let mut bad=preview_json(7);
    bad["grid_chrome_preview"]["columns"]=json!(vec![json!({"key":"u:1","caption":"Column","visible":false});257]);
    assert!(serde_json::from_value::<Object<Input>>(bad).is_err());
    let mut bad=preview_json(7);bad["grid_chrome_preview"]["foreign"]=json!(true);
    assert!(serde_json::from_value::<Object<Input>>(bad).is_err());
    let mut bad=preview_json(7);bad["grid_chrome_preview"]=Value::Null;
    assert!(serde_json::from_value::<Object<Input>>(bad).is_err());
    let mut mixed=preview_json(7);
    mixed["header_filters"]=json!([{"column":wire_key(0),"active":false,"accessible_name":"Filter"}]);
    assert!(Presentation::prepare(parsed(mixed),&r,&c,false,None).is_err());
    assert!(Presentation::prepare(parsed(preview_json(7)),&r,&c,true,None).is_err());
    assert!(Presentation::prepare_uniform(parsed(preview_json(7)),&r,&c,false,None,28).is_err());
    let legacy=json!({"assets":[],"row_heights":[],"cells":[]});
    assert!(Presentation::prepare(parsed(legacy),&r,&c,false,None).unwrap().grid_chrome_preview().is_none());
}
#[test]
fn integrated_preview_actual_shared_sticky_geometry_raster_and_compact_chooser(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5]{
        let mut rt=fixture(w,dark,scale,37,7);let _=paint(&mut rt);
        let root=root(&rt);let vk=format!("{root}-viewport");
        let status=elem(&rt,&format!("{root}-filter-status"));
        assert_eq!(status.role,"status");assert_eq!(elem(&rt,&format!("{root}-inline-filters")).role,"group");
        let corner=elem(&rt,&format!("{root}-column-chooser"));
        let first=header(&rt,0);let f0=elem(&rt,&format!("{root}-inline-filter-0"));
        close(first.rect[0],f0.rect[0]);close(first.rect[2],f0.rect[2]);
        close(first.rect[1]+first.rect[3],f0.rect[1]);
        close(status.rect[1]+status.rect[3],corner.rect[1]);
        close(corner.rect[0]+corner.rect[2],first.rect[0]);
        let second=header(&rt,1);let f1=elem(&rt,&format!("{root}-inline-filter-1"));
        close(second.rect[0],f1.rect[0]);close(second.rect[2],f1.rect[2]);
        let body=elem(&rt,&table_cell_key(&root,CellCoord::new(0,0)));
        close(first.rect[0],body.rect[0]);close(first.rect[2],body.rect[2]);
        close(f0.rect[1]+f0.rect[3],body.rect[1]);
        let vp=elem(&rt,&vk);let area=vp.path.rsplit_once('/').unwrap().0.to_owned();
        // Raw layout rects alone are insufficient: the original zero-width
        // wrapper still laid out invisible descendants and scroll extents.
        assert!(vp.rect[2]>w*0.7&&vp.visible[2]>w*0.7);
        assert!(first.visible[2]>90.&&first.visible[3]>0.);
        assert!(body.visible[2]>90.&&body.visible[3]>0.);
        let tracks:Vec<_>=rt.elements().into_iter().filter(|e|!e.exiting&&e.path.rsplit_once('/').is_some_and(|(p,_)|p==area)&&
            matches!(e.key.as_deref(),Some("scroll-bar"|"scroll-bar-x"))).collect();
        assert_eq!(tracks.len(),2);
        for t in tracks{
            if t.visible[2]>0.&&t.visible[3]>0.{
                assert!(!overlapping(vp.rect,t.visible),"gutter must not cover actual viewport: {:?} {:?}",vp.rect,t.visible);
            }
        }
        let max=rt.scroll_max_f64(&vk).unwrap();assert!(max.0>=30.&&max.1>=56.);
        let key=vk.clone();rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(key,30.,56.);});frames(&mut rt);
        let a=header(&rt,1);let b=elem(&rt,&format!("{root}-inline-filter-1"));
        close(a.rect[0],second.rect[0]-30.);close(a.rect[0],b.rect[0]);close(a.rect[1],second.rect[1]);close(b.rect[1],f1.rect[1]);
        let body=elem(&rt,&table_cell_key(&root,CellCoord::new(4,1)));
        close(body.rect[0],a.rect[0]);close(body.rect[2],a.rect[2]);
        close(elem(&rt,&format!("{root}-filter-status")).rect[1],status.rect[1]);
        let off=rt.scroll_offset_f64(&vk).unwrap();
        verify_no_source(&rt,37,7);
        let closed=paint(&mut rt);
        click(&mut rt,&format!("{root}-column-chooser"));
        let open=paint(&mut rt);assert_ne!(closed,open);
        let popup=elem(&rt,&format!("{root}-chooser-popup"));assert_eq!(popup.role,"group");
        let item0=elem(&rt,&format!("{root}-chooser-item-0"));
        let item1=elem(&rt,&format!("{root}-chooser-item-1"));
        assert_eq!(item0.help.as_deref(),Some(LONG));assert_eq!(item1.help.as_deref(),Some(LONG));
        assert_ne!(item0.path,item1.path);assert!(!item0.focusable&&!item1.focusable&&item0.disabled&&item1.disabled);
        click(&mut rt,&format!("{root}-chooser-item-0"));
        assert!(rt.state.owner_cell_ui.chrome_open.is_some());verify_no_source(&rt,37,7);
        assert!(item0.visible[2]>0.&&item0.visible[3]>0.);
        close(item0.rect[0],item1.rect[0]);assert!(item1.rect[1]>item0.rect[1]);
        assert!(popup.rect[2]<=320.25&&popup.rect[2]<=w*0.72+0.25);
        assert!(popup.rect[3]<=280.25&&popup.rect[3]<HEIGHT*0.60);
        let list=format!("{root}-chooser-list");let list_e=elem(&rt,&list);
        assert_eq!(list_e.scroll_axes,[false,true]);
        assert!(popup.rect[0]>=8.&&popup.rect[0]+popup.rect[2]<=8.+w+0.25);
        let key=list.clone();let last=rt.scroll_max_f64(&list).unwrap().1;
        rt.update(|_,tx|{tx.instant();tx.scroll_to_instant_f64(key,0.,last);});frames(&mut rt);
        let last=elem(&rt,&format!("{root}-chooser-item-36"));assert!(last.visible[3]>0.);
        assert_eq!(rt.scroll_offset_f64(&vk).unwrap(),off);
        rt.key(rune::KeyEvent{key:rune::Key::Escape,mods:Default::default()});frames(&mut rt);
        assert!(rt.elements().iter().all(|e|e.key.as_deref()!=Some(format!("{root}-chooser-popup").as_str())||e.exiting));
        verify_no_source(&rt,37,7);
    }}}
}
// Actual pixels within an existing visible text element, not just raw
// element rects or owner readback counts. Exclude the surrounding border.
fn ink_range(rt:&Runtime<WindowState>,pixels:&[u8],rect:[f32;4])->u16{
    let scale=rt.core().env.scale;
    let width=(rt.state.snapshot.tree.w*scale).round() as usize;
    let height=(rt.state.snapshot.tree.h*scale).round() as usize;
    let x0=((rect[0]+1.)*scale).ceil().max(0.) as usize;
    let y0=((rect[1]+1.)*scale).ceil().max(0.) as usize;
    let x1=(((rect[0]+rect[2]-1.)*scale).floor().max(0.) as usize).min(width);
    let y1=(((rect[1]+rect[3]-1.)*scale).floor().max(0.) as usize).min(height);
    assert!(x1>x0+2&&y1>y0+2,"text must have real pixel area: {rect:?}");
    let (mut low,mut high)=(765_u16,0_u16);
    for y in y0..y1{for x in x0..x1{
        let i=(y*width+x)*4;
        let lum=pixels[i..i+3].iter().map(|&v|u16::from(v)).sum::<u16>();
        low=low.min(lum);high=high.max(lum);
    }}
    high-low
}
fn descendant_text(rt:&Runtime<WindowState>,parent:&rune::ElementInfo,value:&str)->rune::ElementInfo{
    let prefix=format!("{}/",parent.path);
    rt.elements().into_iter().find(|e|!e.exiting&&e.path.starts_with(&prefix)&&e.text.as_deref()==Some(value))
        .expect("actual text inside cell")
}
#[test]
fn integrated_owner_pair_client_geometry_renders_text_and_keeps_visible_rows_under_compact_dropdown(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5]{
        let mut rt=fixture_mode(w,dark,scale,37,7,true);
        let closed_pixels=paint(&mut rt);let root=root(&rt);
        let vp=elem(&rt,&format!("{root}-viewport"));
        let corner=elem(&rt,&format!("{root}-column-chooser"));
        let strip=ScrollBarStyle::windows(rt.state.theme.kit()).strip();
        assert!(vp.visible[2]>w*0.7&&vp.visible[3]>HEIGHT*0.7,"actual integrated viewport {w} {dark} {scale}: {:?}",vp.visible);
        close(vp.rect[2],w-corner.rect[2]-strip);close(vp.visible[2],vp.rect[2]);
        let first=header(&rt,0);
        let cell=elem(&rt,&table_cell_key(&root,CellCoord::new(0,0)));
        let filter=elem(&rt,&format!("{root}-inline-filter-0"));
        close(first.rect[0],filter.rect[0]);close(first.rect[0],cell.rect[0]);
        close(first.visible[2],first.rect[2]);close(cell.visible[2],cell.rect[2]);
        let ht=descendant_text(&rt,&first,LONG);
        let bt=descendant_text(&rt,&cell,"R1 C1");
        assert!(ink_range(&rt,&closed_pixels,ht.visible)>60,"closed heading glyph pixels");
        assert!(ink_range(&rt,&closed_pixels,bt.visible)>60,"closed body glyph pixels");
        let src=&rt.state.nav.tables[TABLE].source;
        assert!(src.owner_header.is_some()&&src.owner_cell_presentation.is_none());
        verify_no_source(&rt,37,7);
        click(&mut rt,&format!("{root}-column-chooser"));
        let open_pixels=paint(&mut rt);
        let popup=elem(&rt,&format!("{root}-chooser-popup"));
        assert!(popup.rect[2]<=320.25&&popup.rect[2]<=w*0.72+0.25);
        assert!(popup.rect[3]<=280.25&&popup.rect[3]<HEIGHT*0.60);
        assert!(popup.rect[1]>=first.rect[1]+first.rect[3]-0.25);
        let ht=descendant_text(&rt,&header(&rt,0),LONG);
        assert!(ink_range(&rt,&open_pixels,ht.visible)>60,"heading remains painted above dropdown");
        let bottom=popup.rect[1]+popup.rect[3];
        let tail=rt.elements().into_iter().find(|e|!e.exiting&&e.visible[1]>=bottom+2.&&e.visible[2]>30.&&e.visible[3]>10.&&
            e.text.as_deref().is_some_and(|t|t.starts_with("R")&&t.ends_with(" C1")))
            .expect("actual data text below compact dropdown");
        assert!(ink_range(&rt,&open_pixels,tail.visible)>60,"body glyphs remain visible outside dropdown");
        let list=elem(&rt,&format!("{root}-chooser-list"));
        assert_eq!(list.scroll_axes,[false,true]);
        assert!(rt.scroll_max_f64(&format!("{root}-chooser-list")).unwrap().1>0.);
        verify_no_source(&rt,37,7);
        click(&mut rt,&format!("{root}-chooser-close"));
        assert!(rt.state.owner_cell_ui.chrome_open.is_none());
        verify_no_source(&rt,37,7);
    }}}
}
#[test]
fn integrated_preview_zero_grid_cases_retain_recovery_without_fake_rows(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for (r,c) in [(0,7),(0,0)]{
        let mut rt=fixture(320.,false,1.5,r,c);let _=paint(&mut rt);
        let key=root(&rt);
        assert_eq!(rt.state.snapshot.tree.children[0].data_nav.as_ref().unwrap().0.empty_view,c==0);
        assert_eq!(rt.elements().iter().filter(|e|!e.exiting&&e.role=="columnheader").count(),c);
        assert!(elem(&rt,&format!("{key}-filter-status")).visible[3]>0.);
        assert!(elem(&rt,&format!("{key}-column-chooser")).visible[3]>0.);
        click(&mut rt,&format!("{key}-column-chooser"));
        assert!(elem(&rt,&format!("{key}-chooser-popup")).visible[3]>0.);
        click(&mut rt,&format!("{key}-chooser-close"));
        assert!(rt.state.owner_cell_ui.chrome_open.is_none());
        click(&mut rt,&format!("{key}-column-chooser"));
        click(&mut rt,&format!("{key}-filter-status"));
        assert!(rt.state.owner_cell_ui.chrome_open.is_none());
        verify_no_source(&rt,r,c);
    }
}


#[test]
fn integrated_preview_source_scope_and_remount_retire_local_popup(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut rt=fixture(480.,false,1.,2,7);frames(&mut rt);
    let root=root(&rt);let corner=format!("{root}-column-chooser");let popup=format!("{root}-chooser-popup");
    let closed=|rt:&Runtime<WindowState>|{
        assert!(rt.state.owner_cell_ui.chrome_open.is_none());
        assert!(rt.elements().iter().all(|e|e.exiting||e.key.as_deref()!=Some(popup.as_str())));
    };
    // Real source snapshot replacement through the same field/cache refresh
    // used by a host; show then retire at each incarnation/scope transition.
    for axis in [0,1,2]{
        click(&mut rt,&corner);assert!(rt.state.owner_cell_ui.chrome_open.is_some());
        rt.update(|s,_|{
            let spec=Arc::make_mut(&mut s.snapshot.tree.children[0].data_nav.as_mut().unwrap().0);
            let v=Arc::make_mut(spec.owner_cell.as_mut().unwrap());
            match axis{0=>v.stamp.source_epoch+=1,1=>v.stamp.attachment+=1,_=>v.stamp.scope_epoch+=1}
            s.update_fields(false);
        });frames(&mut rt);closed(&rt);
        rt.update(|s,_|{
            let spec=Arc::make_mut(&mut s.snapshot.tree.children[0].data_nav.as_mut().unwrap().0);
            Arc::make_mut(spec.owner_cell.as_mut().unwrap()).stamp=stamp();s.update_fields(false);
        });frames(&mut rt);closed(&rt);
    }
    click(&mut rt,&corner);
    let removed=rt.state.snapshot.tree.children[0].clone();
    rt.update(|s,_|{s.snapshot.tree.children.clear();s.update_fields(false);});frames(&mut rt);closed(&rt);
    rt.update(|s,_|{s.snapshot.tree.children.push(removed);s.update_fields(false);});frames(&mut rt);closed(&rt);
    click(&mut rt,&corner);assert!(rt.state.owner_cell_ui.chrome_open.is_some());
    // Reset/reopen must retire even if the replacement reused every stable key.
    rt.update(|s,_|s.update_fields(true));frames(&mut rt);closed(&rt);
    verify_no_source(&rt,2,7);
}

#[cfg(windows)]
#[test]
fn b1_inline_filter_zero_rows_distinct_typed_fields_clear_and_stock_denial(){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true]{for scale in [1.,1.5]{
        let mut rt=fixture_profile(480.,dark,scale,0,2,true,true);let _=paint(&mut rt);let k=root(&rt);
        let first=elem(&rt,&format!("{k}-b1-filter-693a3131")); // i:11
        let second=elem(&rt,&format!("{k}-b1-filter-753a3131")); // u:11
        let clear=elem(&rt,&format!("{k}-b1-clear-753a3131"));
        assert!(first.visible==first.rect&&second.visible==second.rect&&clear.visible==clear.rect);
        assert!(first.rect[0]+first.rect[2]<=second.rect[0]&&second.rect[0]+second.rect[2]<=clear.rect[0]);
        assert!(header(&rt,0).rect[1]+header(&rt,0).rect[3]<=first.rect[1]);
        assert_eq!(rt.elements().iter().filter(|e|!e.exiting&&e.role=="gridcell").count(),0);
        // Stock local action cannot create an actual native B1 draft or Clear.
        click(&mut rt,&format!("{k}-b1-filter-693a3131"));click(&mut rt,&format!("{k}-b1-clear-753a3131"));
        assert!(!rt.state.owner_cell_ui.chooser_native.has_filter_draft());verify_no_source(&rt,0,2);
        assert!(rt.state.nav.tables[TABLE].source.owner_header.as_ref().unwrap().header.column("u:11").unwrap().filter_active);
    }}
}

#[cfg(windows)]
#[test]
fn b1_filter_operator_vectors_fit_have_ink_and_keep_exact_native_marker(){
    use crate::owner_header::{FilterOperator as O,FilterProfile,FilterProjection,FilterCommitted,FilterPolicy,
        FilterCriterion,FilterScalar,FilterEditor,FilterEntry,FilterEmpty,FilterValueKind,HeaderRender};
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let operators=[(O::Equal,"Equal"),(O::NotEqual,"Not equal"),(O::Less,"Less than"),(O::LessEqual,"Less than or equal"),
        (O::Greater,"Greater than"),(O::GreaterEqual,"Greater than or equal"),(O::Starts,"Starts with"),(O::Contains,"Contains"),
        (O::Like,"Matches pattern"),(O::Blanks,"Blank"),(O::NonBlanks,"Nonblank"),(O::OwnerRaw,"Owner expression")];
    let check=|op,label:&str,w:f32,dark:bool,scale:f32,single:bool|{
        let mut rt=fixture_profile(w,dark,scale,0,2,true,true);
        rt.update(|s,_|{
            let spec=Arc::make_mut(&mut s.snapshot.tree.children[0].data_nav.as_mut().unwrap().0);
            let old=spec.owner_header.as_ref().unwrap();let mut h=old.header.clone();
            assert_eq!(h.inline_filter_profile,Some(FilterProfile::B1));
            let c=h.columns.iter_mut().find(|c|c.key=="u:11").unwrap();
            let mut ops=if single||op==O::OwnerRaw{vec![op]}else if op==O::Equal{vec![O::Equal,O::NotEqual]}else{vec![O::Equal,op]};
            ops.sort();
            c.inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,
                column:c.key.clone(),operator:op,values:if matches!(op,O::Blanks|O::NonBlanks){vec![]}else{vec![FilterScalar::Text{value:"Alpha".into()}]}}},
                policy:Some(FilterPolicy{editor:if op==O::OwnerRaw{FilterEditor::OwnerRaw}else{FilterEditor::Text},operators:ops,
                    value_kinds:vec![FilterValueKind::Text],entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Clear})});
            c.filter_summary=label.into();h.validate().unwrap();
            spec.owner_header=Some(Arc::new(HeaderRender::new(old.scope.clone(),old.pair,h)));s.update_fields(false);
        });
        let pixels=paint(&mut rt);let k=root(&rt);
        let field_key=format!("{k}-b1-filter-753a3131");
        let button_key=format!("{field_key}-operator");
        let button=elem(&rt,&button_key);let glyph=elem(&rt,&format!("{button_key}-glyph"));let field=elem(&rt,&field_key);
        let name=format!("Operator: {label}");
        assert_eq!(button.label.as_deref(),Some(name.as_str()));assert_eq!(button.help.as_deref(),Some(name.as_str()));
        close(button.rect[2],if single||op==O::OwnerRaw{20.}else{28.});
        assert_eq!(button.visible,button.rect);assert_eq!(glyph.visible,glyph.rect);
        close(glyph.rect[2],14.);close(glyph.rect[3],14.);
        assert!(glyph.rect[0]>button.rect[0]&&glyph.rect[0]+glyph.rect[2]<button.rect[0]+button.rect[2]);
        assert!(button.rect[0]+button.rect[2]<=field.rect[0]&&glyph.rect[1]>button.rect[1]);
        assert!(ink_range(&rt,&pixels,glyph.visible)>60,"operator {label} vector not painted ({w} {dark} {scale})");
        if !single&&op!=O::OwnerRaw{
            let p=[glyph.rect[0]+glyph.rect[2]*0.5,glyph.rect[1]+glyph.rect[3]*0.5];
            let actual=rt.element_at_with(p[0],p[1],rune::Pick::new().interactive(true)).expect("native operator target");
            assert_eq!(actual.key(),Some(button_key.as_str()));
            assert!(button.test_id.as_deref().is_some_and(|v|v.contains(&button_key)));
            click(&mut rt,&button_key); // stock only, cannot make a native draft
            assert!(!rt.state.owner_cell_ui.chooser_native.has_filter_draft());
        }else{assert!(!button.focusable&&button.test_id.is_none());assert_eq!(button.role,"img");}
        verify_no_source(&rt,0,2);
    };
    for (op,label) in operators{check(op,label,480.,false,1.,false);check(op,label,480.,true,1.5,true);}
    for w in [320.,480.,720.]{for dark in [false,true]{for scale in [1.,1.5,2.]{
        check(O::Contains,"Contains",w,dark,scale,false);
    }}}
}

#[cfg(windows)]
#[test]
fn b1_unsupported_and_opaque_filters_are_visibly_passive_not_editors(){
    use crate::owner_header::{FilterCommitted,FilterProjection,HeaderRender};
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for dark in [false,true]{for scale in [1.,1.5,2.]{
        let mut rt=fixture_profile(480.,dark,scale,0,3,true,true);
        rt.update(|s,_|{
            let spec=Arc::make_mut(&mut s.snapshot.tree.children[0].data_nav.as_mut().unwrap().0);
            let old=spec.owner_header.as_ref().unwrap();let mut h=old.header.clone();
            h.columns[0].inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:false,committed:FilterCommitted::Absent,policy:None});
            h.columns[1].inline_filter=Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Opaque,policy:None});
            h.columns[1].filter_summary="Applied group".into();h.validate().unwrap();
            spec.owner_header=Some(Arc::new(HeaderRender::new(old.scope.clone(),old.pair,h)));s.update_fields(false);
        });
        let pixels=paint(&mut rt);let k=root(&rt);let t=rt.state.theme.palette();
        let no=elem(&rt,&format!("{k}-b1-filter-693a3131"));
        let opaque=elem(&rt,&format!("{k}-b1-filter-753a3131"));
        let edit=elem(&rt,&format!("{k}-b1-filter-753a313032"));
        let clear=elem(&rt,&format!("{k}-b1-clear-753a3131"));
        for e in [&no,&opaque]{
            assert_eq!(e.role,"group");assert_eq!(e.fill,Color::srgb(t.panel));assert!(e.border_color.is_none()&&!e.focusable&&e.test_id.is_none());
        }
        assert!(no.help.as_deref().unwrap().contains("Filter unavailable"));
        assert!(opaque.help.as_deref().unwrap().contains("Applied filter (read-only): Applied group"));
        let actual=descendant_text(&rt,&opaque,"Applied group");assert!(ink_range(&rt,&pixels,actual.visible)>40);
        assert_eq!(edit.role,"textbox");assert_eq!(edit.fill,Color::srgb(t.field));assert!(edit.border_color.is_some()&&edit.test_id.is_some());
        assert_eq!(clear.role,"button");assert!(clear.test_id.is_some()&&clear.visible==clear.rect);
        assert!(!rt.elements().iter().any(|e|e.key.as_deref()==Some(format!("{k}-b1-clear-693a3131").as_str())&&!e.exiting));
        click(&mut rt,&format!("{k}-b1-filter-693a3131"));click(&mut rt,&format!("{k}-b1-filter-753a3131"));
        assert!(!rt.state.owner_cell_ui.chooser_native.has_filter_draft());verify_no_source(&rt,0,3);
    }}
}

#[path="gui_owner_cell_detail_tests.rs"]
mod detail_render_tests;
