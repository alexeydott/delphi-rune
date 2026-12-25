// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Shared real retained sparse table body. Host supplies only actual loaded
//! stable row keys/renderer and a validated exact uniform whole-source extent.
//! No semantic rows or actions in spacer geometry, no total-sized key vector.
use crate::{Code,OUT_OF_RANGE};
use crate::owner_cell_window::{Order,Range,spacers};
use rune::{col,el,El,GrowthSpec};
use std::borrow::Cow;

/// To be used by the existing owner-cell control, preserving its exact
/// cell renderer, stable source IDs and actual Drawn scope. A page swap
/// increments version, not the outer scroll identity.
pub(crate) fn sparse_body<S:'static>(
    root:&str, order:&Order, page:Range, total_width:f32, version:u64,
    row_key:impl for<'a> Fn(&'a S,usize)->Cow<'a,str>+'static,
    row:impl Fn(&S,usize)->El+'static,
)->Result<El,Code>{
    order.validate()?;
    if !total_width.is_finite()||total_width<order.width() as f32||
        total_width<0.||total_width>crate::model::MAX_GEOMETRY{return Err(OUT_OF_RANGE)}
    let (before,after)=spacers(order,page)?;
    let mut body=col().key(format!("{root}-body")).w(total_width).gap(0.);
    if before>0.{
        // Passive unkeyed visual extent: no role, hit, callback or focus.
        body=body.child(el().size(total_width,before).shrink_by(0.));
    }
    if page.count!=0{
        let height=order.row_extent(page.start).ok_or(OUT_OF_RANGE)?.1 as f32;
        let extents=order.extents.clone();let total=order.total;
        let list=col().key(format!("{root}-loaded")).w(total_width).gap(0.)
            .growth(GrowthSpec::default()).virtual_rows(page.count as usize,height,row_key,row)
            .virtual_rows_version(version);
        let list=if matches!(&extents,crate::owner_cell_window::extent::Extents::Measured(_)){
            list.virtual_row_heights(move |_:&S,i|extents.row(total,page.start+i as u64).map(|(_,h)|h as f32))
                .virtual_row_heights_version(version)
        }else{list};
        body=body.child(list);
    }
    if after>0.{body=body.child(el().size(total_width,after).shrink_by(0.));}
    Ok(body)
}

#[cfg(test)]
mod tests{
    use super::*;
    use crate::data_nav::{Column,Row,owner::Version};
    use crate::owner_cell_window::{OrderStamp,PageVersion,WindowLane,Binding,Drawn,HEADER_DIP};
    use rune::{Color,Runtime,ScrollPos};
    use std::{cell::Cell as Counter,rc::Rc,time::Instant};
    struct Scene{
        order:Order,page:Range,rows:Vec<Row>,version:u64,
        keys:Rc<Counter<usize>>,builds:Rc<Counter<usize>>,scroll:Option<ScrollPos>,
    }
    fn row_from(i:u64)->Row{Row{key:format!("row.{i}"),cells:vec![format!("value {i}")]}}
    fn rows(r:Range)->Vec<Row>{(r.start..r.end().unwrap()).map(row_from).collect()}
    fn view(s:&Scene,_:&mut rune::Cx<Scene>)->El{
        let keys=s.keys.clone();let builds=s.builds.clone();let width=s.order.width() as f32;
        let body=sparse_body("sparse",&s.order,s.page,width,s.version,
            move |s:&Scene,i|{keys.set(keys.get()+1);Cow::Borrowed(s.rows[i].key.as_str())},
            move |s:&Scene,i|{
                builds.set(builds.get()+1);
                let r=&s.rows[i];el().key(r.key.clone()).size(width,s.order.row_extent(s.page.start+i as u64).unwrap().1 as f32)
                    .data(r.key.clone()).fill(Color::srgb(0x99ccff))
            }).unwrap();
        let header=el().key("header").size(width,HEADER_DIP as f32)
            .fill(Color::srgb(0x333333)).sticky_top(0.);
        col().key("viewport").size(180.,128.).scroll_xy().clip_rounded(0.)
            .child(col().w(width).gap(0.).child(header).child(body))
            .on_scroll_offset_state(|s:&mut Scene,p,tx|{tx.live_only();s.scroll=Some(p);})
    }
    fn settle(rt:&mut Runtime<Scene>){for _ in 0..120{rt.frame(1./60.);}}
    fn scroll(rt:&mut Runtime<Scene>,x:f32,y:f32){
        rt.update(|_,tx|tx.scroll_to_instant("viewport",x,y));settle(rt);
    }
    fn proof(rt:&Runtime<Scene>,binding:Binding,epoch:u64,frame:u64)->Drawn{
        let (vp,opacity)=rt.presented("viewport").unwrap();assert!(opacity>0.);
        let (hdr,a)=rt.presented("header").unwrap();assert!(a>0.&& (hdr[1]-vp[1]).abs()<0.25);
        let s=rt.state.scroll.as_ref().unwrap();let (x,y)=rt.scroll_offset_f64("viewport").unwrap();
        assert!((s.offset[0] as f64-x).abs()<0.25&&(s.offset[1] as f64-y).abs()<0.25);
        Drawn{binding,activation:1,viewport_epoch:epoch,input_epoch:epoch,focus_epoch:1,frame,
            viewport:vp.map(f64::from),body_clip:[vp[0] as f64,(vp[1]+hdr[3]) as f64,vp[2] as f64,(vp[3]-hdr[3]) as f64],
            offset:[x,y],max:s.max.map(f64::from),visible:true,focused:false}
    }
    #[test]
    fn actual_sparse_scroll_extent_and_loaded_rows_are_not_fake_total(){
        let order=Order{stamp:OrderStamp{source_epoch:3,order_epoch:7,content_revision:11,extent_epoch:1},total:1000,
            extents:crate::owner_cell_window::extent::Extents::Uniform(20),capacity:24,columns:vec![Column{key:"one".into(),label:"One".into(),width:480.,editable:false}],sort:None};
        let initial=Range{start:0,count:12};
        let version=PageVersion{version:Version{generation:9,revision:1},data_epoch:1};
        let mut lane=WindowLane::new(order.clone(),version,initial,&rows(initial),None,None).unwrap();
        let binding=Binding{session:1,attachment:1,thread:std::thread::current().id()};lane.bind(binding).unwrap();
        let keys=Rc::new(Counter::new(0));let builds=Rc::new(Counter::new(0));
        let mut rt=rune::AppSpec::without_init("actual sparse source window",(180.,128.),view)
            .with_state(Scene{order,page:initial,rows:rows(initial),version:1,keys:keys.clone(),builds:builds.clone(),scroll:None})
            .headless_runtime((180.,128.),rune::Env::new(false,1.));
        settle(&mut rt);
        let near=proof(&rt,binding,1,1);
        assert_eq!(near.max,[300.,19900.]); // 28 header + 20000 body - 128 viewport
        assert_eq!(near.needed(lane.order()).unwrap(),Range{start:0,count:5});
        assert!(rt.presented("row.0").is_some()&&rt.presented("row.500").is_none());
        assert_eq!(lane.observe(version,near,Instant::now()).unwrap(),None);
        let floor=keys.get();let old_builds=builds.get();
        scroll(&mut rt,150.,10000.);
        let far=proof(&rt,binding,2,2);
        assert_eq!(far.offset,[150.,10000.]);assert_eq!(far.max,near.max);
        assert_eq!(far.needed(lane.order()).unwrap(),Range{start:500,count:5});
        // No fake visual or semantic row at the physically present inert spacer.
        assert!(rt.elements_at_with(50.,80.,rune::Pick::new().transparent(true)).iter().all(|e|e.data::<String>().is_none()));
        let now=Instant::now();let request=lane.observe(version,far,now).unwrap().unwrap();
        assert!(request.range.contains(500)&&request.range.contains(504)&&request.range.count<=24);
        assert!(keys.get()-floor<=24*8&&builds.get()-old_builds<=24*8);
        let id=lane.claim(&request,binding.thread,now,true).unwrap();
        let prepared=lane.prepare(id,&request,binding.thread,&rt.state.rows,None,rows(request.range),None).unwrap();let next=prepared.next();
        let (loaded,art)=lane.commit(prepared).unwrap();assert!(art.is_none());
        rt.update(|s,_|{s.page=request.range;s.rows=loaded;s.version+=1;});settle(&mut rt);
        let shown=proof(&rt,binding,2,3);
        assert_eq!(shown.offset,far.offset);assert_eq!(shown.max,near.max);
        assert!(rt.presented("row.500").is_some()&&rt.presented("row.0").is_none());
        assert!(rt.elements_at_with(50.,80.,rune::Pick::new().transparent(true)).iter().any(|e|e.data::<String>().is_some()));
        assert_eq!(lane.observe(next,shown,Instant::now()).unwrap(),None);
        scroll(&mut rt,300.,19900.);
        let end=proof(&rt,binding,3,4);assert_eq!(end.offset,[300.,19900.]);
        assert_eq!(end.needed(lane.order()).unwrap(),Range{start:995,count:5});
        let last=lane.observe(next,end,Instant::now()).unwrap().unwrap();assert_eq!(last.range.end(),Some(1000));
        assert!(rt.presented("row.999").is_none());
        assert!(keys.get()<1000&&builds.get()<1000,"bounded actual keys/builds, not total");
    }
    #[test]
    fn actual_measured_fractional_pixel_prefix_sparse_scroll_window(){
        use crate::owner_cell_window::extent::{ExtentIndex,ExtentRun,Extents,Quantum};
        use std::sync::Arc;
        let stamp=OrderStamp{source_epoch:1,order_epoch:2,content_revision:3,extent_epoch:4};
        let units=[31,45,61];let runs=(0..1000).map(|i|ExtentRun{count:1,height_units:units[i%3]}).collect::<Vec<_>>();
        let idx=Arc::new(ExtentIndex::prepare(stamp,1,Quantum::pixels(144).unwrap(),1000,&runs).unwrap());
        let order=Order{stamp,total:1000,extents:Extents::Measured(idx.clone()),capacity:24,
            columns:vec![Column{key:"one".into(),label:"One".into(),width:480.,editable:false}],sort:None};
        let initial=Range{start:0,count:12};let version=PageVersion{version:Version{generation:9,revision:1},data_epoch:1};
        let mut lane=WindowLane::new(order.clone(),version,initial,&rows(initial),None,None).unwrap();
        let binding=Binding{session:1,attachment:1,thread:std::thread::current().id()};lane.bind(binding).unwrap();
        let keys=Rc::new(Counter::new(0));let builds=Rc::new(Counter::new(0));
        let mut rt=rune::AppSpec::without_init("actual measured sparse source window",(180.,128.),view)
            .with_state(Scene{order,page:initial,rows:rows(initial),version:1,keys:keys.clone(),builds:builds.clone(),scroll:None})
            .headless_runtime((180.,128.),rune::Env::new(false,1.));
        settle(&mut rt);
        let near=proof(&rt,binding,1,1);assert!((near.max[1]-(idx.body_dip()-100.)).abs()<0.25);
        assert!(rt.presented("row.0").is_some()&&rt.presented("row.500").is_none());
        assert_eq!(lane.observe(version,near,Instant::now()).unwrap(),None);
        let want=idx.prefix(500).unwrap();rt.update(|_,tx|tx.scroll_to_instant_f64("viewport",130.,want));settle(&mut rt);
        let far=proof(&rt,binding,2,2);assert!((far.offset[1]-want).abs()<0.25);
        assert!((far.max[1]-near.max[1]).abs()<0.25);
        assert!(rt.elements_at_with(50.,80.,rune::Pick::new().transparent(true)).iter().all(|e|e.data::<String>().is_none()));
        let now=Instant::now();let request=lane.observe(version,far,now).unwrap().unwrap();assert!(request.range.contains(500));
        let id=lane.claim(&request,binding.thread,now,true).unwrap();
        let p=lane.prepare(id,&request,binding.thread,&rt.state.rows,None,rows(request.range),None).unwrap();let next=p.next();
        let (loaded,_)=lane.commit(p).unwrap();
        rt.update(|s,_|{s.page=request.range;s.rows=loaded;s.version+=1;});settle(&mut rt);
        let drawn=proof(&rt,binding,2,3);assert!((drawn.offset[1]-want).abs()<0.25&&(drawn.max[1]-near.max[1]).abs()<0.25);
        let a=rt.presented("row.500").unwrap().0;let b=rt.presented("row.501").unwrap().0;
        let ah=idx.extent(500).unwrap().1;let bh=idx.extent(501).unwrap().1;
        assert!((f64::from(a[1])-28.).abs()<0.25&&(f64::from(a[3])-ah).abs()<0.25);
        assert!((f64::from(b[1])-28.-ah).abs()<0.25&&(f64::from(b[3])-bh).abs()<0.25);
        assert_eq!(lane.observe(next,drawn,Instant::now()).unwrap(),None);
        rt.update(|_,tx|tx.scroll_to_instant_f64("viewport",300.,near.max[1]));settle(&mut rt);
        let end=proof(&rt,binding,3,4);let last=lane.observe(next,end,Instant::now()).unwrap().unwrap();
        assert_eq!(last.range.end(),Some(1000));assert!(keys.get()<1000&&builds.get()<1000);
    }

    #[test]
    fn actual_sparse_read_only_multiline_source_paints_two_lines_and_keeps_raw(){
        use rune::render::cpu_boot::{attach_text,CpuPainter,Scene as CpuScene,Target};
        use rune::{text,TextStyle};
        use crate::owner_cell_window::extent::{ExtentIndex,ExtentRun,Extents,Quantum};
        use std::sync::Arc;
        const W:f32=160.;const H:f32=80.;const RAW:&str="Alpha\nBeta";
        struct Source{order:Order,raw:Vec<Row>,dark:bool}
        fn multiline(s:&Source,_:&mut rune::Cx<Source>)->El{
            let t=crate::theme::palette(s.dark);
            let row=sparse_body("multiline",&s.order,Range{start:0,count:1},W,1,
                |s:&Source,i|Cow::Borrowed(s.raw[i].key.as_str()),
                move |s:&Source,i|{
                    let r=&s.raw[i];let h=s.order.row_extent(i as u64).unwrap().1 as f32;
                    el().key(r.key.clone()).data(r.key.clone()).size(W,h).clip_rounded(0.)
                        .fill(Color::srgb(t.field))
                        .child(text(r.cells[0].as_str()).absolute(5.,5.).size(W-10.,h-10.)
                            .font(TextStyle::new(13.,400.)).color(Color::srgb(t.ink)).wrap())
                }).unwrap();
            col().size(W,H).fill(Color::srgb(t.window)).scroll_xy().child(row)
        }
        let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let stamp=OrderStamp{source_epoch:1,order_epoch:1,content_revision:1,extent_epoch:1};
        let extent=ExtentIndex::prepare(stamp,1,Quantum::pixels(144).unwrap(),1,&[ExtentRun{count:1,height_units:105}]).unwrap();
        let order=Order{stamp,total:1,extents:Extents::Measured(Arc::new(extent)),capacity:1,
            columns:vec![Column{key:"c".into(),label:"Caption".into(),width:W,editable:false}],sort:None};
        for dark in [false,true]{
            let raw=vec![Row{key:"multiline-source".into(),cells:vec![RAW.into()]}];
            let lane=WindowLane::new(order.clone(),PageVersion{version:Version{generation:1,revision:1},data_epoch:1},
                Range{start:0,count:1},&raw,None,None).unwrap();
            assert_eq!(lane.rendered_active(),None);
            let mut rt=rune::AppSpec::without_init("actual sparse read-only caption",(W,H),multiline)
                .with_state(Source{order:order.clone(),raw,dark}).headless_runtime((W,H),rune::Env::new(dark,1.));
            attach_text(&mut rt.text.atlas);settle_multiline(&mut rt);
            let (w,h)=(W as u32,H as u32);let mut painter=CpuPainter::new(1);let mut pixels=vec![0;w as usize*h as usize*4];
            painter.fill_masks(&mut rt.text.atlas);
            let scene=CpuScene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
            painter.paint(&scene,&mut Target::new(&mut pixels,w,h)).unwrap();
            let bg=((2*w+2)*4) as usize;
            let ink=|a:u32,b:u32|{(a..b).flat_map(|y|(6..140).map(move |x|((y*w+x)*4) as usize))
                .filter(|&n|(0..3).any(|c|pixels[n+c].abs_diff(pixels[bg+c])>24)).count()};
            assert!(ink(5,22)>15&&ink(22,42)>15,"both actual source lines, dark={dark}");
            assert_eq!(rt.state.raw[0].cells[0],RAW);
            assert_eq!(rt.elements().iter().filter(|e|e.key.as_deref()==Some("multiline-source")).count(),1);
            assert!(rt.element_at_with(30.,30.,rune::Pick::new().transparent(true)).is_some_and(|e|e.data::<String>().is_some_and(|s|s=="multiline-source")));
            assert_eq!(rt.presented("multiline-source").unwrap().0,[0.,0.,160.,70.]);
        }
        fn settle_multiline(rt:&mut Runtime<Source>){for _ in 0..12{rt.frame(1./60.);}}
    }

}
