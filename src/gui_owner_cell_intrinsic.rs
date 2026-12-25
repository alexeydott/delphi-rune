// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in Rune-intrinsic local ordinal table layout. Source supplies exact
//! bounded stable rows, explicitly authored text/font/wrap policy and scope,
//! not unknown native heights. Actual Drawn determines local visible row
//! extents. No global pixel range or independent source/business authority.
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE};
use crate::data_nav::{Column,Row,Spec};
use crate::owner_cell::{Cell,valid_key};
use crate::owner_cell_window::{Anchor,Binding,OrderStamp,PageVersion,Range,extent::{OrdinalPosition,MIN_ROW_DIP,MAX_ROW_DIP},ordinal::{OrdinalDrawn,OrdinalRowDrawn}};
pub(crate) use crate::owner_cell_window::ordinal::IntrinsicFamily;
use rune::{Color,El,Family,Pick,Runtime,TextStyle,col,el,row,text};
use rune_kit_core::headless::table::{aria_row,aria_cell_selected,table_cell_key,table_row_key,CellCoord};
use std::{collections::{HashMap,HashSet},io::{self,Write},sync::Arc};
#[derive(Clone,Debug)]
pub(crate) struct IntrinsicColumn{
    pub column:Column,pub size:f32,pub bold:bool,pub italic:bool,pub wrap:bool,pub family:IntrinsicFamily,
}
#[derive(Clone,Debug)]
struct PreparedColumn{column:Column,font:TextStyle,wrap:bool}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct IntrinsicStamp{pub order:OrderStamp,pub page:PageVersion,pub layout_epoch:u64}
enum PageRows{Owned(Vec<Row>),Canonical(Arc<Spec>)}
impl std::ops::Deref for PageRows{
    type Target=[Row];fn deref(&self)->&[Row]{match self{Self::Owned(rows)=>rows,Self::Canonical(spec)=>&spec.rows}}
}
pub(crate) struct IntrinsicPage{
    stamp:IntrinsicStamp,position:OrdinalPosition,range:Range,
    columns:Vec<PreparedColumn>,rows:PageRows,anchor:Option<Anchor>,
}
fn plain(s:&str,n:usize)->bool{s.len()<=n&&!s.contains('\0')}
fn font_name(s:&str)->bool{plain(s,512)&&!s.trim().is_empty()&&!s.chars().any(char::is_control)}
impl IntrinsicPage{
    /// Complete detached local source page; existing bound host Snapshot,
    /// readback budget and ordinary Book remain mandatory at publication.
    pub(crate) fn prepare(stamp:IntrinsicStamp,position:OrdinalPosition,rows:Vec<Row>,columns:Vec<IntrinsicColumn>,anchor:Option<Anchor>)->Result<Self,Code>{
        if stamp.layout_epoch==0||stamp.order.source_epoch==0||stamp.order.order_epoch==0||
            stamp.order.content_revision==0||stamp.order.extent_epoch==0||
            stamp.page.version.generation==0||stamp.page.version.revision==0||stamp.page.data_epoch==0||
            columns.len()>64||(position.total>0&&columns.is_empty()){return Err(INVALID_SCHEMA)}
        let range=position.requested()?;if rows.len()!=range.count as usize{return Err(INVALID_SCHEMA)}
        let mut ids=HashSet::new();let mut width=0f64;
        for c in &columns{
            let d=&c.column;
            if !valid_key(&d.key)||!plain(&d.label,4096)||!ids.insert(d.key.as_str())||d.editable||
                !d.width.is_finite()||!(28. ..=4096.).contains(&d.width)||!c.size.is_finite()||!(4. ..=128.).contains(&c.size)||
                matches!(&c.family,IntrinsicFamily::NamedRuneFallback(s) if !font_name(s)){return Err(INVALID_SCHEMA)}
            width+=f64::from(d.width);
        }
        if width>f64::from(crate::model::MAX_GEOMETRY){return Err(OUT_OF_RANGE)}
        let mut row_ids=HashSet::new();
        for (i,r) in rows.iter().enumerate(){
            if !valid_key(&r.key)||!row_ids.insert(r.key.as_str())||r.cells.len()!=columns.len()||r.cells.iter().any(|s|!plain(s,4096)){return Err(INVALID_SCHEMA)}
            if anchor.as_ref().is_some_and(|a|a.cell.row==r.key&&a.index!=range.start+i as u64){return Err(STALE)}
        }
        if let Some(a)=&anchor{
            if !a.cell.valid()||a.order_epoch!=stamp.order.order_epoch||a.index>=position.total||!ids.contains(a.cell.column.as_str()){return Err(INVALID_SCHEMA)}
            if range.contains(a.index)&&rows[(a.index-range.start) as usize].key!=a.cell.row{return Err(STALE)}
        }
        // Exact real escaped bounded rows before any font interning or view.
        struct Budget(usize);
        impl Write for Budget{
            fn write(&mut self,b:&[u8])->io::Result<usize>{
                self.0=self.0.checked_add(b.len()).filter(|v|*v<=crate::data_nav::owner::MAX_SNAPSHOT_BYTES)
                    .ok_or_else(||io::Error::other("intrinsic source page budget"))?;Ok(b.len())
            }
            fn flush(&mut self)->io::Result<()>{Ok(())}
        }
        serde_json::to_writer(Budget(0),&rows).map_err(|_|OUT_OF_RANGE)?;
        let mut prepared=Vec::new();prepared.try_reserve_exact(columns.len()).map_err(|_|OUT_OF_RANGE)?;
        for c in columns{
            let family=match c.family{
                IntrinsicFamily::RuneSans=>Family::Sans,IntrinsicFamily::RuneMono=>Family::Mono,
                IntrinsicFamily::NamedRuneFallback(s)=>Family::try_intern(&s).ok_or(OUT_OF_RANGE)?,
            };
            let mut font=TextStyle::new(c.size,if c.bold{700.}else{400.}).family(family);if c.italic{font=font.italic()}
            prepared.push(PreparedColumn{column:c.column,font,wrap:c.wrap});
        }
        Ok(Self{stamp,position,range,columns:prepared,rows:PageRows::Owned(rows),anchor})
    }
    /// Actual existing bridge renderer borrows the one canonical source
    /// Spec cache. Admission/escaped-byte budget and exact stable rows were
    /// validated by the worker before publication; do not reserialize or
    /// duplicate that matrix for every retained view construction.
    pub(crate) fn from_canonical(spec:Arc<Spec>)->Result<Self,Code>{
        let header=spec.owner_cell_window.as_ref().ok_or(STALE)?;
        let layout=header.order.extents.intrinsic().ok_or(crate::UNSUPPORTED)?;
        let view=spec.owner_cell.as_ref().ok_or(STALE)?;
        if spec.owner_cell_presentation.is_some()||view.stamp.version()!=header.version.version||view.stamp.data_epoch!=header.version.data_epoch||
            view.stamp.source_epoch!=header.order.stamp.source_epoch||spec.columns.len()!=layout.columns.len()||spec.rows.len()!=header.range.count as usize{return Err(STALE)}
        let position=OrdinalPosition{top:header.range.start,total:header.order.total,capacity:header.order.capacity};
        if position.requested()!=Ok(header.range){return Err(STALE)}
        let stamp=IntrinsicStamp{order:header.order.stamp,page:header.version,layout_epoch:layout.layout_epoch};
        let mut columns=Vec::new();columns.try_reserve_exact(spec.columns.len()).map_err(|_|OUT_OF_RANGE)?;
        for ((column,expected),style) in spec.columns.iter().zip(&header.order.columns).zip(&layout.columns){
            if column.key!=expected.key||column.label!=expected.label||column.width.to_bits()!=expected.width.to_bits()||column.editable||expected.editable{return Err(STALE)}
            columns.push(PreparedColumn{column:column.clone(),font:style.resolve()?,wrap:style.wrap});
        }
        let range=header.range;let anchor=header.anchor.clone();
        Ok(Self{stamp,position,range,columns,rows:PageRows::Canonical(spec),anchor})
    }
    fn width(&self)->f32{self.columns.iter().map(|c|f64::from(c.column.width)).sum::<f64>() as f32}
    pub(crate) fn position(&self)->OrdinalPosition{self.position}
    pub(crate) fn stamp(&self)->IntrinsicStamp{self.stamp}
    pub(crate) fn rows(&self)->&[Row]{&self.rows}
}
#[derive(Clone,Debug,PartialEq,Eq)]
struct IntrinsicCellTag{stamp:IntrinsicStamp,index:u64,cell:Cell}
fn row_id(root:&str,key:&str)->String{table_row_key(root,key)}
fn cell_id(root:&str,idx:u64,col:usize)->Result<String,Code>{
    // Absolute source ordinal is not cell identity; exact stable keys are
    // carried by the immutable actual Marker. Refuse ARIA width overflow.
    let i=usize::try_from(idx).map_err(|_|OUT_OF_RANGE)?;
    if i.checked_add(2).is_none(){return Err(OUT_OF_RANGE)}
    Ok(table_cell_key(root,CellCoord::new(i,col)))
}
fn body_key(root:&str)->String{format!("{root}-intrinsic-body")}
/// Real local retained layout, bounded by page capacity, not total source.
/// First intrinsic scope plain text/blank with owner font/wrap and standard
/// palette. No artifactually measured icon/action band or hidden native fit.
/// Source art and distinct action/hint geometry must opt into separately
/// proven intrinsic holder/marker semantics before publication.
pub(crate) fn intrinsic_body<S:'static>(page:&IntrinsicPage,root:&str,body:[f32;2],dark:bool)->Result<El,Code>{
    intrinsic_body_layout::<S>(page,root,body,crate::theme::palette(dark),true)
}
/// Actual bridge header and rows share one outer horizontal scroll space;
/// the neutral leaf fixture retains its independent body scroll path.
pub(crate) fn intrinsic_body_layout<S:'static>(page:&IntrinsicPage,root:&str,body:[f32;2],t:&crate::theme::Palette,own_horizontal_scroll:bool)->Result<El,Code>{
    if body.iter().any(|v|!v.is_finite()||*v<=0.||*v>crate::model::MAX_GEOMETRY){return Err(OUT_OF_RANGE)}
    // With admitted minimum row height, the complete bounded request must
    // be enough even in the shortest-row case unless genuine source end.
    let minimum_needed=(f64::from(body[1])/f64::from(MIN_ROW_DIP)).ceil() as u64;
    if u64::from(page.range.count)<minimum_needed&&page.range.end()!=Some(page.position.total){return Err(OUT_OF_RANGE)}
    let width=page.width().max(body[0]);
    let mut content=col().key(format!("{root}-local-page")).w(width).gap(0.).shrink_by(0.);
    for (local,r) in page.rows.iter().enumerate(){
        let index=page.range.start+local as u64;
        let index_for_aria=usize::try_from(index).ok().and_then(|n|n.checked_add(2)).ok_or(OUT_OF_RANGE)?;
        let mut line=row().key(row_id(root,&r.key)).w(width).min_h(MIN_ROW_DIP as f32)
            .max_h(MAX_ROW_DIP as f32).shrink_by(0.).items_stretch().gap(0.).clip_rounded(0.);
        for (i,c) in page.columns.iter().enumerate(){
            let cell=Cell{row:r.key.clone(),column:c.column.key.clone()};let selected=page.anchor.as_ref().is_some_and(|a|a.cell==cell);
            let bg=if selected{t.selected}else if index%2==0{t.row}else{t.row_alt};
            let ink=if selected{t.selected_ink}else{t.ink};
            let tag=IntrinsicCellTag{stamp:page.stamp,index,cell};let w=c.column.width;
            let parent=col().key(cell_id(root,index,i)?).w(w).min_h(MIN_ROW_DIP as f32)
                .max_h(MAX_ROW_DIP as f32).padding(5.).shrink_by(0.).fill(Color::srgb(bg)).clip_rounded(0.)
                .data(tag).on_press(|_:&mut S|{}).focusable(false);
            let caption=text(r.cells[i].as_str()).w(w-10.).font(c.font).color(Color::srgb(ink));
            let caption=if c.wrap{caption.wrap()}else{caption.truncate()};
            line=line.child(aria_cell_selected(parent.child(caption),true,Some(i+1),None,Some(selected)));
        }
        content=content.child(aria_row(line,None,Some(index_for_aria),None));
    }
    // Horizontal scroll is genuine actual width; no local vertical pixel
    // track or fake global scroll extent for unknown-height ordinal rows.
    let viewport=col().key(body_key(root)).size(if own_horizontal_scroll{body[0]}else{width},body[1]).gap(0.).clip_rounded(0.);
    Ok(if own_horizontal_scroll{viewport.scroll_x().child(content)}else{viewport.child(content)})
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct IntrinsicScope{
    pub binding:Binding,pub activation:u64,pub viewport_epoch:u64,pub focus_epoch:u64,pub input_epoch:u64,pub frame:u64,pub focused:bool,
}
impl IntrinsicScope{
    fn valid(self)->bool{self.binding.session!=0&&self.binding.attachment!=0&&self.activation!=0&&self.viewport_epoch!=0&&self.focus_epoch!=0&&self.frame!=0}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
struct FontWitness{epoch:u64,metrics:(u64,u64)}
fn fonts()->Option<FontWitness>{Some(FontWitness{epoch:rune::text::font_epoch(),metrics:rune::text::metrics_stamp()?})}
#[derive(Clone,Debug,PartialEq)]
pub(crate) struct VisibleRow{
    pub key:String,pub index:u64,pub rect:[f32;4],pub visible:[f32;4],path:String,
}
pub(crate) struct IntrinsicProof{
    root:String,stamp:IntrinsicStamp,position:OrdinalPosition,scope:IntrinsicScope,font:FontWitness,
    body:[f32;4],body_rect:[f32;4],body_path:String,visible:Vec<VisibleRow>,fully:u32,partial:u32,
}
fn near(a:f32,b:f32)->bool{a.is_finite()&&b.is_finite()&&(a-b).abs()<=0.25}
fn inside(rect:[f32;4],p:[f32;2])->bool{p[0]>=rect[0]&&p[1]>=rect[1]&&p[0]<rect[0]+rect[2]&&p[1]<rect[1]+rect[3]}
fn live_element(e:&rune::ElementInfo)->bool{!e.exiting&&!e.inert&&!e.disabled&&e.opacity>0.&&e.layer_opacity>0.}
fn descendant(parent:&str,path:&str)->bool{path==parent||path.strip_prefix(parent).is_some_and(|s|s.starts_with('/'))}
fn strict_descendant(parent:&str,path:&str)->bool{parent!=path&&descendant(parent,path)}
fn exact_presented<S:'static>(rt:&Runtime<S>,e:&rune::ElementInfo)->bool{
    e.key.as_deref().is_some_and(|k|rt.presented(k).is_some_and(|(r,o)|r==e.rect&&o>0.))
}
impl IntrinsicProof{
    /// Actual successful presented frame only. Session supplies its exact
    /// trusted native lifecycle, never wire/user coordinates. Caller has
    /// already revoked foreign modal/overlay scopes. Marker geometry is
    /// independently rechecked for every source business candidate.
    pub(crate) fn presented<S:'static>(rt:&Runtime<S>,page:&IntrinsicPage,root:&str,scope:IntrinsicScope)->Result<Self,Code>{
        if !scope.valid()||scope.binding.thread!=std::thread::current().id(){return Err(STALE)}
        let font=fonts().ok_or(STALE)?;
        let elements=rt.elements();let body_name=body_key(root);
        let mut bodies=elements.iter().filter(|e|e.key.as_deref()==Some(body_name.as_str())&&!e.exiting);
        let elem=bodies.next().ok_or(STALE)?;
        if bodies.next().is_some()||!live_element(elem)||!exact_presented(rt,elem)||elem.visible[2]<=0.||elem.visible[3]<=0.||!near(elem.visible[1],elem.rect[1]){return Err(STALE)}
        let body=elem.visible;let bottom=body[1]+body[3];
        let ids:HashMap<String,usize>=page.rows.iter().enumerate().map(|(i,r)|(row_id(root,&r.key),i)).collect();
        let mut actual=HashMap::<usize,&rune::ElementInfo>::new();
        for e in &elements{
            if let Some(i)=e.key.as_ref().and_then(|k|ids.get(k.as_str())){
                if !e.exiting&&!strict_descendant(&elem.path,&e.path){return Err(STALE)}
                if !e.exiting&&actual.insert(*i,e).is_some(){return Err(STALE)}
            }
        }
        let mut visible=Vec::new();let mut cursor=body[1];let mut fully=0u32;let mut partial=0u32;
        for (local,row) in page.rows.iter().enumerate(){
            if cursor>=bottom{break}
            let r=actual.get(&local).ok_or(STALE)?;
            let [_,y,_,h]=r.rect;
            if !live_element(r)||!exact_presented(rt,r)||!near(y,cursor)||!h.is_finite()||h<(MIN_ROW_DIP as f32)-0.25||h>(MAX_ROW_DIP as f32)+0.25{return Err(STALE)}
            let stop=(y+h).min(bottom);let ih=(stop-y).max(0.);
            if ih<=0.||r.visible[2]<=0.||!near(r.visible[1],y)||!near(r.visible[3],ih){return Err(STALE)}
            if y+h<=bottom&&r.visible[1]==y&&r.visible[3]==h{fully+=1}else{partial+=1;}
            visible.push(VisibleRow{key:row.key.clone(),index:page.range.start+local as u64,rect:r.rect,visible:r.visible,path:r.path.clone()});
            cursor=y+h;
        }
        if (visible.is_empty()&&page.position.total!=0)||(cursor<bottom-0.25&&page.range.end()!=Some(page.position.total))
            ||fonts()!=Some(font){return Err(STALE)}
        Ok(Self{root:root.to_owned(),stamp:page.stamp,position:page.position,scope,font,body,body_rect:elem.rect,body_path:elem.path.clone(),visible,fully,partial})
    }
    /// Exact detached actual local geometry, independent of canonical
    /// values and not a physical gesture or source callback on its own.
    pub(crate) fn ordinal_drawn<S:'static>(&self,rt:&Runtime<S>,page:&IntrinsicPage,scope:IntrinsicScope)->Result<Arc<OrdinalDrawn>,Code>{
        if !self.current(rt,page,scope){return Err(STALE)}
        Ok(Arc::new(OrdinalDrawn{binding:scope.binding,activation:scope.activation,viewport_epoch:scope.viewport_epoch,input_epoch:scope.input_epoch,
            focus_epoch:scope.focus_epoch,frame:scope.frame,focused:scope.focused,view:self.stamp.page,layout_epoch:self.stamp.layout_epoch,
            position:self.position,body:self.body,font_epoch:self.font.epoch,metrics:self.font.metrics,fully:self.fully,partial:self.partial,
            rows:self.visible.iter().map(|r|OrdinalRowDrawn{key:r.key.clone(),index:r.index,rect:r.rect,visible:r.visible}).collect()}))
    }
    pub(crate) fn counts(&self)->(u32,u32){(self.fully,self.partial)}
    pub(crate) fn rows(&self)->&[VisibleRow]{&self.visible}
    /// Explicit ordinal scroll-only intent. Full rows count; retain partial
    /// last as next top, min one if current first oversized row is partial.
    /// Actual native wheel/page path is separate trusted owner dispatch;
    /// this model computes a candidate only, never changes source selection.
    pub(crate) fn step<S:'static>(&self,rt:&Runtime<S>,page:&IntrinsicPage,scope:IntrinsicScope,delta:i64)->Result<OrdinalPosition,Code>{
        if !self.current(rt,page,scope){return Err(STALE)}
        self.position.step(delta)
    }
    pub(crate) fn page_step<S:'static>(&self,rt:&Runtime<S>,page:&IntrinsicPage,scope:IntrinsicScope,forward:bool)->Result<OrdinalPosition,Code>{
        if !self.current(rt,page,scope){return Err(STALE)}
        if self.visible.is_empty(){return Ok(self.position)}
        let n=i64::from(self.fully.max(1));self.position.step(if forward{n}else{-n})
    }
    fn current<S:'static>(&self,rt:&Runtime<S>,page:&IntrinsicPage,scope:IntrinsicScope)->bool{
        if page.stamp!=self.stamp||page.position!=self.position||scope!=self.scope||fonts()!=Some(self.font){return false}
        let elements=rt.elements();let body=body_key(&self.root);
        let mut bodies=elements.iter().filter(|e|e.key.as_deref()==Some(body.as_str())&&!e.exiting);
        let Some(parent)=bodies.next() else{return false};
        if bodies.next().is_some()||!live_element(parent)||!exact_presented(rt,parent)||parent.path!=self.body_path||parent.rect!=self.body_rect||parent.visible!=self.body{return false}
        for row in &self.visible{
            let id=row_id(&self.root,&row.key);
            let mut hits=elements.iter().filter(|e|e.key.as_deref()==Some(id.as_str())&&!e.exiting);
            let Some(e)=hits.next() else{return false};
            if hits.next().is_some()||!live_element(e)||!exact_presented(rt,e)||!strict_descendant(&parent.path,&e.path)||e.path!=row.path||e.rect!=row.rect||e.visible!=row.visible{return false}
        }
        fonts()==Some(self.font)
    }
    /// Exact actual visible keyed cell under the physical point. No action
    /// emission, no source callback, no reinterpretation of old geometry.
    /// Host must additionally use its ordinary current Book/claim receipt.
    pub(crate) fn pick_candidate<S:'static>(&self,rt:&Runtime<S>,page:&IntrinsicPage,scope:IntrinsicScope,p:[f32;2])->Result<Cell,Code>{
        if !self.current(rt,page,scope)||!scope.focused||scope.input_epoch==0||!inside(self.body,p){return Err(STALE)}
        let hit=rt.element_at_with(p[0],p[1],Pick::new().interactive(true)).ok_or(STALE)?;
        let tag=hit.data::<IntrinsicCellTag>().ok_or(STALE)?;
        if tag.stamp!=self.stamp||!page.range.contains(tag.index){return Err(STALE)}
        let row=&page.rows[(tag.index-page.range.start) as usize];
        if row.key!=tag.cell.row{return Err(STALE)}
        let i=page.columns.iter().position(|c|c.column.key==tag.cell.column).ok_or(STALE)?;
        let id=cell_id(&self.root,tag.index,i)?;
        if hit.key()!=Some(id.as_str()){return Err(STALE)}
        let top=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
        if !top.first().is_some_and(|e|descendant(hit.path(),e.path())&&e.data::<IntrinsicCellTag>()==Some(tag)){return Err(STALE)}
        let row_proof=self.visible.iter().find(|r|r.key==row.key&&r.index==tag.index).ok_or(STALE)?;
        if !inside(row_proof.visible,p){return Err(STALE)}
        let elements=rt.elements();let mut matches=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(id.as_str()));
        let elem=matches.next().ok_or(STALE)?;
        if matches.next().is_some()||elem.path!=hit.path()||!strict_descendant(&row_proof.path,&elem.path)||
            !strict_descendant(&self.body_path,&elem.path)||!live_element(elem)||!exact_presented(rt,elem)||!inside(elem.visible,p){return Err(STALE)}
        Ok(tag.cell.clone())
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    use crate::data_nav::owner::Version;
    use crate::owner_cell::{Book,Capabilities,Gesture,NativeLease,Page,Reply};
    use rune::Cx;
    const HEIGHT:f32=160.;const FOOTER:f32=24.;const BODY:f32=HEIGHT-FOOTER;
    const LONG:&str="Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau";
    struct State{page:IntrinsicPage,width:f32,notches:u32,foreign:bool}
    fn data(range:Range)->Vec<Row>{
        (range.start..range.end().unwrap()).map(|i|Row{key:format!("row.{i}"),cells:vec![
            if i<2{"same caption".into()}else{format!("label {i}")},
            if i<2{"same source value".into()}else if i==2{LONG.into()}else if i==3{"Alpha\nBeta".into()}else{format!("cell {i}")}]}).collect()
    }
    fn cols(w:f32)->Vec<IntrinsicColumn>{vec![
        IntrinsicColumn{column:Column{key:"name".into(),label:"Name".into(),width:80.,editable:false},size:13.,bold:false,italic:false,wrap:false,family:IntrinsicFamily::RuneSans},
        IntrinsicColumn{column:Column{key:"detail".into(),label:"Detail".into(),width:w-80.,editable:false},size:13.,bold:false,italic:false,wrap:true,family:IntrinsicFamily::RuneSans},
    ]}
    fn stamp(rev:u64,layout:u64)->IntrinsicStamp{IntrinsicStamp{order:OrderStamp{source_epoch:3,order_epoch:7,content_revision:11,extent_epoch:layout},page:PageVersion{version:Version{generation:19,revision:rev},data_epoch:rev},layout_epoch:layout}}
    fn page(w:f32,top:u64,rev:u64,layout:u64)->IntrinsicPage{
        let p=OrdinalPosition{top,total:513,capacity:16};IntrinsicPage::prepare(stamp(rev,layout),p,data(p.requested().unwrap()),cols(w),None).unwrap()
    }
    fn scene(s:&State,_:&mut Cx<State>)->El{
        let body=intrinsic_body::<State>(&s.page,"intrinsic",[s.width,BODY],false).unwrap();
        // A real explicit ordinal next-record control, NOT a fabricated
        // vertical pixel scrollbar or replayed wheel. Actual headless Rune
        // input edge in this fixture only; native V2 route remains separate.
        let next=el().key("next-record").size(s.width,FOOTER).fill(Color::srgb(0xcccccc))
            .on_press(|s:&mut State|s.notches+=1);
        let root=col().size(s.width,HEIGHT).gap(0.).child(body).child(next);
        if !s.foreign{return root}
        // Deliberately foreign duplicate semantic ID under another retained
        // visual parent at the genuine cell point. Never accept that tag as
        // the actual row's cell, even if its source key and stamp match.
        let tag=IntrinsicCellTag{stamp:s.page.stamp,index:s.page.range.start,cell:Cell{row:s.page.rows[0].key.clone(),column:"detail".into()}};
        root.child(el().key("foreign-wrapper").absolute(80.,0.).size(100.,30.)
            .child(el().key(cell_id("intrinsic",tag.index,1).unwrap()).size(100.,30.).data(tag)
            .fill(Color::srgb(0xdd99cc)).on_press(|_:&mut State|{})))
    }
    fn scope(n:u64)->IntrinsicScope{
        IntrinsicScope{binding:Binding{session:1,attachment:1,thread:std::thread::current().id()},
            activation:1,viewport_epoch:n,focus_epoch:1,input_epoch:n,frame:n,focused:true}
    }
    fn frames(rt:&mut Runtime<State>){for _ in 0..16{rt.frame(1./60.);}}
    fn app(w:f32)->Runtime<State>{
        let mut rt=rune::AppSpec::without_init("actual intrinsic ordinal",(w,HEIGHT),scene)
            .with_state(State{page:page(w,0,1,1),width:w,notches:0,foreign:false})
            .headless_runtime((w,HEIGHT),rune::Env::new(false,1.));
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);frames(&mut rt);rt
    }
    fn book_page(p:&IntrinsicPage)->Page{
        Page::new(p.rows.iter().map(|r|r.key.as_str()),p.columns.iter().map(|c|c.column.key.as_str())).unwrap()
    }
    fn lease(n:u64)->NativeLease{
        let s=scope(n);
        NativeLease{session:s.binding.session,attachment:s.binding.attachment,scope_epoch:1,geometry_epoch:n,focus_epoch:s.focus_epoch,thread:s.binding.thread,interactive:true}
    }
    fn point_for(proof:&IntrinsicProof,key:&str,x:f32)->[f32;2]{
        let r=proof.rows().iter().find(|r|r.key==key).unwrap();
        [x,r.visible[1]+r.visible[3]*0.5]
    }
    #[test]
    fn actual_intrinsic_reflow_duplicate_caption_identity_and_stale_width(){
        let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let mut rt=app(360.);let p0=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",scope(1)).unwrap();
        let mut book=Book::default();
        let initial=rt.state.page.stamp;
        book.install_with_lease("intrinsic",initial.page.version,initial.order.source_epoch,book_page(&rt.state.page),
            Capabilities{press:false,double:false,enter:false,copy:false},None,Some(lease(1))).unwrap();
        let old_stamp=book.view("intrinsic").unwrap().stamp;
        let h0=rt.presented(&row_id("intrinsic","row.2")).unwrap().0[3];
        let old_point=point_for(&p0,"row.0",100.);
        let old_cell=p0.pick_candidate(&rt,&rt.state.page,scope(1),old_point).unwrap();
        assert_eq!(old_cell,Cell{row:"row.0".into(),column:"detail".into()});
        assert_eq!(rt.state.page.rows()[0].cells,rt.state.page.rows()[1].cells);
        book.presented("intrinsic",old_stamp,lease(1),&[old_cell.clone()]).unwrap();
        // Actual renderer width reflow on new source layout epoch, not data
        // replacement guessed by display caption. Native viewport also changes.
        rt.update(|s,_|{s.width=180.;s.page=page(180.,0,2,2)});
        rt.set_viewport((180.,HEIGHT),1.);frames(&mut rt);
        let p1=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",scope(2)).unwrap();
        let current=rt.state.page.stamp;
        book.replace_data("intrinsic",initial.page.version,current.order.source_epoch,book_page(&rt.state.page),None).unwrap();
        book.native_scope("intrinsic",lease(2)).unwrap();
        let mid_stamp=book.view("intrinsic").unwrap().stamp;
        assert_eq!(mid_stamp.version(),current.page.version);assert_eq!(mid_stamp.data_epoch,current.page.data_epoch);
        assert_eq!(book.offer("intrinsic",old_stamp,lease(1),old_cell.clone(),Gesture::Select).err(),Some(STALE));
        // Exact older source page version cannot replace the reflowed page.
        let old_result=page(360.,0,1,1);
        assert_eq!(book.replace_data("intrinsic",initial.page.version,initial.order.source_epoch,book_page(&old_result),None).err(),Some(STALE));
        assert_eq!(book.view("intrinsic").unwrap().stamp,mid_stamp);
        let h1=rt.presented(&row_id("intrinsic","row.2")).unwrap().0[3];
        assert!(h1>h0+10.,"actual wrapped row must grow after width shrink: {h0} -> {h1}");
        assert_eq!(rt.state.page.position().top,0);assert!(p1.counts().1>0,"actual partial last row");
        assert_eq!(p1.rows()[0].key,"row.0");assert_eq!(p1.rows()[1].key,"row.1");
        assert_eq!(p0.pick_candidate(&rt,&rt.state.page,scope(2),old_point),Err(STALE));
        assert_eq!(p0.pick_candidate(&rt,&rt.state.page,scope(1),old_point),Err(STALE));
        assert_eq!(p1.page_step(&rt,&rt.state.page,scope(2),true).unwrap().top,u64::from(p1.counts().0.max(1)));
        // One actual headless Rune pointer press/release on explicit ordinal
        // next-record control; the pure source model doesn't call a callback.
        let b=rt.presented("next-record").unwrap().0;let bp=[b[0]+b[2]*0.5,b[1]+b[3]*0.5];
        rt.pointer_down(bp[0],bp[1]);rt.pointer_up(bp[0],bp[1]);frames(&mut rt);
        assert_eq!(rt.state.notches,1);
        assert_eq!(p0.step(&rt,&rt.state.page,scope(1),1),Err(STALE));
        let next=p1.step(&rt,&rt.state.page,scope(2),1).unwrap();assert_eq!(next.top,1);
        // Exact neutral owner result for that requested ordinal. No query,
        // cursor, clipboard, fake key or source edit: real loaded stable rows.
        rt.update(|s,_|s.page=page(180.,next.top,3,2));frames(&mut rt);
        let p2=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",scope(3)).unwrap();
        let latest=rt.state.page.stamp;
        book.replace_data("intrinsic",current.page.version,latest.order.source_epoch,book_page(&rt.state.page),None).unwrap();
        book.native_scope("intrinsic",lease(3)).unwrap();
        assert_eq!(p2.rows()[0].key,"row.1");
        assert_eq!(rt.state.page.rows()[0].cells,data(Range{start:0,count:1})[0].cells);
        let point=point_for(&p2,"row.1",100.);rt.pointer_down(point[0],point[1]);rt.pointer_up(point[0],point[1]);frames(&mut rt);
        let picked=p2.pick_candidate(&rt,&rt.state.page,scope(3),point).unwrap();
        assert_eq!(picked,Cell{row:"row.1".into(),column:"detail".into()});
        assert_eq!(rt.state.notches,1);assert_eq!(p1.pick_candidate(&rt,&rt.state.page,scope(2),point),Err(STALE));
        // Actual current geometric candidate plus neutral exact Book
        // acknowledgement. This is a model source selection fixture, NOT an
        // OS-authenticated input or actual application source callback.
        let source=&rt.state.page;let lease=lease(3);let ver=source.stamp.page.version;
        let view=book.view("intrinsic").unwrap();
        assert_eq!(view.stamp.version(),ver);assert_eq!(view.stamp.data_epoch,source.stamp.page.data_epoch);
        assert_eq!(view.active,None);
        book.presented("intrinsic",view.stamp,lease,&[picked.clone()]).unwrap();
        let serial=book.offer("intrinsic",view.stamp,lease,picked.clone(),Gesture::Select).unwrap().0;
        let claim=book.claim("intrinsic",serial,ver,source.stamp.order.source_epoch,lease.thread).unwrap();
        let (out,_)=book.reply("intrinsic",claim.claim_id,Reply::Selection{expected:ver,active:picked.clone()},lease.thread).unwrap();
        assert_eq!(out.terminal,1);assert_eq!(book.view("intrinsic").unwrap().active,Some(picked));
        assert_eq!(rt.state.page.anchor,None,"pure renderer/page source did not invent selection");
    }
    #[test]
    fn actual_intrinsic_duplicate_cell_occurrence_and_zero_input_fail_closed(){
        let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let mut rt=app(180.);let passive=IntrinsicScope{input_epoch:0,..scope(1)};
        let passive_proof=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",passive).unwrap();
        let point=point_for(&passive_proof,"row.0",100.);
        assert_eq!(passive_proof.pick_candidate(&rt,&rt.state.page,passive,point),Err(STALE));
        let proof=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",scope(1)).unwrap();
        assert!(proof.pick_candidate(&rt,&rt.state.page,scope(1),point).is_ok());
        rt.update(|s,_|s.foreign=true);frames(&mut rt);
        let id=cell_id("intrinsic",0,1).unwrap();
        let elements=rt.elements();let hits=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(id.as_str())).collect::<Vec<_>>();
        assert_eq!(hits.len(),2,"actual duplicate retained cell occurrences");
        assert!(hits.iter().any(|e|!strict_descendant(&proof.rows()[0].path,&e.path)));
        assert_eq!(proof.pick_candidate(&rt,&rt.state.page,scope(1),point),Err(STALE));
    }
    #[test]
    fn intrinsic_source_and_actual_body_capacity_fail_closed(){
        let p=OrdinalPosition{top:0,total:513,capacity:2};let mut r=data(p.requested().unwrap());r[1].key=r[0].key.clone();
        assert_eq!(IntrinsicPage::prepare(stamp(1,1),p,r,cols(180.),None).err(),Some(INVALID_SCHEMA));
        let p=OrdinalPosition{top:0,total:513,capacity:2};
        let actual=IntrinsicPage::prepare(stamp(1,1),p,data(p.requested().unwrap()),cols(180.),None).unwrap();
        assert_eq!(intrinsic_body::<State>(&actual,"body",[180.,BODY],false).err(),Some(OUT_OF_RANGE));
        let mut c=cols(180.);c[0].family=IntrinsicFamily::NamedRuneFallback("".into());
        assert_eq!(IntrinsicPage::prepare(stamp(1,1),p,data(p.requested().unwrap()),c,None).err(),Some(INVALID_SCHEMA));
    }
    #[test]
    fn actual_intrinsic_oversize_first_row_retains_min_one_ordinal_progress(){
        let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let mut rt=app(180.);
        let position=rt.state.page.position();
        let mut rows=data(position.requested().unwrap());
        rows[0].cells[1]="very long wrapped source text ".repeat(60);
        let p=IntrinsicPage::prepare(stamp(2,2),position,rows,cols(180.),None).unwrap();
        rt.update(|s,_|s.page=p);frames(&mut rt);
        let proof=IntrinsicProof::presented(&rt,&rt.state.page,"intrinsic",scope(2)).unwrap();
        assert_eq!(proof.counts(),(0,1));assert_eq!(proof.rows()[0].key,"row.0");
        assert!(proof.rows()[0].rect[3]>BODY&&proof.rows()[0].visible[3]<=BODY);
        assert_eq!(proof.page_step(&rt,&rt.state.page,scope(2),true).unwrap().top,1);
    }

}
