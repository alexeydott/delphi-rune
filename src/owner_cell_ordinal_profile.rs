// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit local Rune-intrinsic ordinal mode, not a global pixel extent.
//! Source approves text layout; actual current retained row geometry is the
//! only page-size witness. No unknown native row measurement, fake prefix,
//! source cursor or second business authority.
use super::{Binding,Order,PageVersion,Range,extent::{OrdinalPosition,MIN_ROW_DIP,MAX_ROW_DIP}};
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use crate::data_nav::Row;
use rune::{Family,TextStyle};
#[derive(Clone,Debug,PartialEq,serde::Serialize)]
pub(crate) enum IntrinsicFamily{RuneSans,RuneMono,NamedRuneFallback(String)}
#[derive(Clone,Debug,PartialEq,serde::Serialize)]
pub(crate) struct IntrinsicStyle{pub size:f32,pub bold:bool,pub italic:bool,pub wrap:bool,pub family:IntrinsicFamily}
impl IntrinsicStyle{
    pub(crate) fn resolve(&self)->Result<TextStyle,Code>{
        if !self.size.is_finite()||!(4. ..=128.).contains(&self.size){return Err(INVALID_SCHEMA)}
        let family=match &self.family{
            IntrinsicFamily::RuneSans=>Family::Sans,IntrinsicFamily::RuneMono=>Family::Mono,
            IntrinsicFamily::NamedRuneFallback(s)=>{
                if s.len()>512||s.trim().is_empty()||s.chars().any(char::is_control){return Err(INVALID_SCHEMA)}
                Family::try_intern(s).ok_or(OUT_OF_RANGE)?
            }
        };
        let mut font=TextStyle::new(self.size,if self.bold{700.}else{400.}).family(family);if self.italic{font=font.italic()}Ok(font)
    }
}
#[derive(Clone,Debug,PartialEq,serde::Serialize)]
pub(crate) struct IntrinsicLayout{pub layout_epoch:u64,pub columns:Vec<IntrinsicStyle>}
impl IntrinsicLayout{
    pub(crate) fn validate(&self,total:u64,columns:usize)->Result<(),Code>{
        if self.layout_epoch==0||self.columns.len()!=columns||usize::try_from(total).ok().and_then(|n|n.checked_add(2)).is_none(){return Err(INVALID_SCHEMA)}
        for c in &self.columns{c.resolve()?;}Ok(())
    }
}
/// Exact actual local row proof; source data is not repeated (stable key plus
/// absolute position and actual rectangles only).
#[derive(Clone,Debug,PartialEq)]
pub(crate) struct OrdinalRowDrawn{pub key:String,pub index:u64,pub rect:[f32;4],pub visible:[f32;4]}
#[derive(Clone,Debug,PartialEq)]
pub(crate) struct OrdinalDrawn{
    pub binding:Binding,pub activation:u64,pub viewport_epoch:u64,pub input_epoch:u64,pub focus_epoch:u64,pub frame:u64,pub focused:bool,
    pub view:PageVersion,pub layout_epoch:u64,pub position:OrdinalPosition,pub body:[f32;4],
    pub font_epoch:u64,pub metrics:(u64,u64),pub fully:u32,pub partial:u32,pub rows:Vec<OrdinalRowDrawn>,
}
fn finite(r:[f32;4])->bool{r.iter().all(|v|v.is_finite())&&r[2]>0.&&r[3]>0.}
fn near(a:f32,b:f32)->bool{a.is_finite()&&b.is_finite()&&(a-b).abs()<=0.25}
impl OrdinalDrawn{
    pub(crate) fn same_context(&self,other:&Self)->bool{
        self.binding==other.binding&&self.activation==other.activation&&self.viewport_epoch==other.viewport_epoch&&self.input_epoch==other.input_epoch&&
        self.focus_epoch==other.focus_epoch&&self.focused==other.focused&&self.view==other.view&&self.same_geometry(other)
    }
    pub(crate) fn same_geometry(&self,other:&Self)->bool{
        self.layout_epoch==other.layout_epoch&&self.position==other.position&&self.body==other.body&&self.font_epoch==other.font_epoch&&self.metrics==other.metrics&&
        self.fully==other.fully&&self.partial==other.partial&&self.rows==other.rows
    }
    pub(crate) fn validate(&self,order:&Order,range:Range,previous:&[Row])->Result<(),Code>{
        let layout=order.extents.intrinsic().ok_or(UNSUPPORTED)?;
        if !self.binding.valid()||self.activation==0||self.viewport_epoch==0||self.focus_epoch==0||self.frame==0||self.layout_epoch!=layout.layout_epoch||
            self.position.total!=order.total||self.position.capacity!=order.capacity||self.position.requested()?!=range||previous.len()!=range.count as usize||
            !finite(self.body)||self.rows.len()>previous.len(){return Err(STALE)}
        let bottom=self.body[1]+self.body[3];let mut cursor=self.body[1];let(mut fully,mut partial)=(0u32,0u32);
        for (local,r) in self.rows.iter().enumerate(){
            if partial!=0||cursor>=bottom||r.index!=range.start+local as u64||r.key!=previous[local].key||!finite(r.rect)||!finite(r.visible)||
                !near(r.rect[1],cursor)||r.rect[3]<(MIN_ROW_DIP as f32)-0.25||r.rect[3]>(MAX_ROW_DIP as f32)+0.25{return Err(STALE)}
            let stop=(r.rect[1]+r.rect[3]).min(bottom);
            if !near(r.visible[1],r.rect[1])||!near(r.visible[3],stop-r.rect[1])||
                r.visible[0]<self.body[0]||r.visible[0]+r.visible[2]>self.body[0]+self.body[2]+0.25||
                f64::from(r.rect[0])+order.width()<=f64::from(self.body[0])||r.rect[0]>=self.body[0]+self.body[2]{return Err(STALE)}
            if r.rect[1]+r.rect[3]<=bottom&&r.visible[1]==r.rect[1]&&r.visible[3]==r.rect[3]{fully+=1}else{partial+=1;}
            cursor=r.rect[1]+r.rect[3];
        }
        if fully!=self.fully||partial!=self.partial||(!previous.is_empty()&&self.rows.is_empty())||
            (cursor<bottom-0.25&&range.end()!=Some(order.total)){return Err(STALE)}
        Ok(())
    }
}
/// Scroll-only explicit record/page controls. Native focus-aware PageUp/Down
/// and owner business selection are not conflated with these controls.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum OrdinalMove{NextRecord,PreviousRecord,NextPage,PreviousPage}
impl OrdinalMove{
    pub(crate) fn destination(self,drawn:&OrdinalDrawn)->Result<OrdinalPosition,Code>{
        if drawn.rows.is_empty(){return Ok(drawn.position)}
        let full=i64::from(drawn.fully.max(1));let delta=match self{Self::NextRecord=>1,Self::PreviousRecord=>-1,Self::NextPage=>full,Self::PreviousPage=>-full};
        // Honest local end: may reveal the true last record as top, never
        // estimate an earlier pixel-equivalent last page from unknown rows.
        drawn.position.step(delta)
    }
}
