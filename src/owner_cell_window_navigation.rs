// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Inert one-use cross-window arrow continuation. No source action, row
//! ordinal-to-key fabrication, or native input synthesis. The actual Session
//! must retain at most one, retire on any newer meaningful native edge or
//! lifecycle change, and use existing exact Book/Presented authority at finish.
use crate::{Code,OUT_OF_RANGE,STALE,UNSUPPORTED};
use crate::data_nav::Row;
use crate::owner_cell::Cell;
use super::{Anchor,Drawn,Order,OrderStamp,PageVersion,Range,Request,HEADER_DIP,near,contained};

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) enum Arrow{Up,Down,Left,Right}
pub(crate) struct Navigation{
    source:OrderStamp,view:PageVersion,original:Drawn,anchor:Anchor,
    target_index:u64,target_column:String,expected_offset:[f64;2],
    expected_scope:u64,input:u64,
}
pub(crate) struct AwaitPage{navigation:Navigation,reveal_frame:Drawn,request:Request}
pub(crate) enum Revealed{Ready(Ready),Fetch(AwaitPage)}
pub(crate) struct Ready{navigation:Navigation,view:PageVersion,frame:Drawn}
impl Navigation{
    /// Actual trusted non-repeat Arrow after exact current source active
    /// anchor. The embedding actor attests input token, focus and attachment;
    /// never accept this structure from JSON or user-supplied coordinates.
    pub(crate) fn begin(order:&Order,view:PageVersion,drawn:Drawn,anchor:&Anchor,arrow:Arrow,input:u64)->Result<Self,Code>{
        order.validate()?;drawn.needed(order)?;anchor.validate(order)?;
        if input<=drawn.input_epoch||!drawn.focused{return Err(STALE)}
        let ci=order.columns.iter().position(|c|c.key==anchor.cell.column).ok_or(STALE)?;
        let (index,col)=match arrow{
            Arrow::Up=>(anchor.index.checked_sub(1).ok_or(OUT_OF_RANGE)?,ci),
            Arrow::Down=>(anchor.index.checked_add(1).filter(|i|*i<order.total).ok_or(OUT_OF_RANGE)?,ci),
            Arrow::Left=>(anchor.index,ci.checked_sub(1).ok_or(OUT_OF_RANGE)?),
            Arrow::Right=>(anchor.index,ci.checked_add(1).filter(|c|*c<order.columns.len()).ok_or(OUT_OF_RANGE)?),
        };
        let x=order.columns[..col].iter().map(|c|f64::from(c.width)).sum::<f64>();
        let (top,height)=order.row_extent(index).ok_or(STALE)?;
        let y=f64::from(HEADER_DIP)+top;
        let starts=[x,y];let extents=[f64::from(order.columns[col].width),height];
        let clip=[drawn.body_clip[0]-drawn.viewport[0],drawn.body_clip[1]-drawn.viewport[1]];
        let spans=[drawn.body_clip[2],drawn.body_clip[3]];
        let mut offset=drawn.offset;
        for i in 0..2{
            // This first scoped policy needs a full actually visible cell.
            // A column/row larger than the clipped body is not silently guessed.
            if extents[i]>spans[i]||spans[i]<=0.{return Err(UNSUPPORTED)}
            let low=starts[i]+extents[i]-clip[i]-spans[i];
            let high=starts[i]-clip[i];
            offset[i]=offset[i].clamp(low,high).clamp(0.,drawn.max[i]);
            if starts[i]<offset[i]+clip[i]-0.25||starts[i]+extents[i]>offset[i]+clip[i]+spans[i]+0.25{return Err(UNSUPPORTED)}
        }
        let changed=offset!=drawn.offset;
        let scope=if changed{drawn.viewport_epoch.checked_add(1).ok_or(OUT_OF_RANGE)?}else{drawn.viewport_epoch};
        Ok(Self{source:order.stamp,view,original:drawn,anchor:anchor.clone(),target_index:index,
            target_column:order.columns[col].key.clone(),expected_offset:offset,expected_scope:scope,input})
    }
    /// Exact single scoped XY scroll. The production GUI must use
    /// Tx::scroll_to_instant_f64 on the exact retained viewport key
    /// (one operation, never separate row/column scroll requests).
    pub(crate) fn offset(&self)->[f64;2]{self.expected_offset}
    fn current(&self,order:&Order,anchor:Option<&Anchor>,drawn:Drawn)->bool{
        order.stamp==self.source&&anchor==Some(&self.anchor)&&drawn.binding==self.original.binding&&
            drawn.activation==self.original.activation&&drawn.focus_epoch==self.original.focus_epoch&&drawn.focused&&drawn.viewport_epoch==self.expected_scope&&drawn.input_epoch==self.input&&
            drawn.frame>self.original.frame&&drawn.visible&&drawn.viewport==self.original.viewport&&
            drawn.body_clip==self.original.body_clip&&drawn.max==self.original.max&&
            near(drawn.offset[0],self.expected_offset[0])&&near(drawn.offset[1],self.expected_offset[1])
    }
    /// Consumes the one plan. Only exact actual settled geometry after its
    /// own one trusted arrow is admissible. Missing source row -> exact
    /// already-observed page request, never an ordinal business command.
    pub(crate) fn reveal(self,order:&Order,view:PageVersion,anchor:Option<&Anchor>,drawn:Drawn,loaded:Range,request:Option<Request>)->Result<Revealed,Code>{
        if view!=self.view||!self.current(order,anchor,drawn)||!drawn.needed(order)?.contains(self.target_index){return Err(STALE)}
        if loaded.contains(self.target_index){return Ok(Revealed::Ready(Ready{navigation:self,view,frame:drawn}))}
        let r=request.filter(|r|r.view==view&&r.order==order.stamp&&r.pixel_drawn()==Some(drawn)&&r.range.contains(self.target_index)).ok_or(STALE)?;
        Ok(Revealed::Fetch(AwaitPage{navigation:self,reveal_frame:drawn,request:r}))
    }
}
impl AwaitPage{
    pub(crate) fn request(&self)->&Request{&self.request}
    /// Only the exact successful worker publication of this read receipt
    /// may advance the page revision once. Never rebase from latest state.
    /// A fresh actual Drawn on the same exact intended geometry is required.
    pub(crate) fn published(self,request:&Request,next:PageVersion,order:&Order,anchor:Option<&Anchor>,drawn:Drawn,loaded:Range)->Result<Ready,Code>{
        let n=self.navigation;
        if self.request!=*request||request.view.next_data()?!=next||!n.current(order,anchor,drawn)||
            drawn.frame<=self.reveal_frame.frame||loaded!=request.range||!loaded.contains(n.target_index){return Err(STALE)}
        Ok(Ready{navigation:n,view:next,frame:drawn})
    }
}
impl Ready{
    /// Actual exact source key in loaded page plus its fully visible actual
    /// Presented cell rect. This returns a candidate only; caller still
    /// uses existing actor/Book's exact native selection receipt once.
    pub(crate) fn finish(self,order:&Order,view:PageVersion,anchor:Option<&Anchor>,drawn:Drawn,range:Range,rows:&[Row],
        actual_cell:&Cell,actual_rect:[f64;4])->Result<Cell,Code>{
        let n=self.navigation;
        if view!=self.view||!n.current(order,anchor,drawn)||drawn.frame<self.frame.frame||
            !drawn.same_context(self.frame)||!range.contains(n.target_index)||rows.len()!=range.count as usize{return Err(STALE)}
        let target=Cell{row:rows[(n.target_index-range.start) as usize].key.clone(),column:n.target_column};
        let ci=order.columns.iter().position(|c|c.key==target.column).ok_or(STALE)?;
        let (top,height)=order.row_extent(n.target_index).ok_or(STALE)?;
        let expected=[
            drawn.viewport[0]+order.columns[..ci].iter().map(|c|f64::from(c.width)).sum::<f64>()-drawn.offset[0],
            drawn.viewport[1]+f64::from(HEADER_DIP)+top-drawn.offset[1],
            f64::from(order.columns[ci].width),height];
        if &target!=actual_cell||!target.valid()||!contained(drawn.body_clip,actual_rect)||
            !actual_rect.iter().zip(expected).all(|(a,b)|near(*a,b)){return Err(STALE)}
        Ok(target)
    }
}
