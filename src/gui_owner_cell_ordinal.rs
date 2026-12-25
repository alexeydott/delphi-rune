// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit bounded owner ordinal page view when a complete global pixel
//! prefix is unavailable. No fabricated global scroll range. Same future
//! WindowLane page-receipt lifecycle/Book; this is only local geometry.
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE};
use crate::owner_cell_window::{Range,extent::{OrdinalPosition,Quantum,MIN_ROW_DIP,MAX_ROW_DIP}};
use rune::{el,col,El};
pub(crate) struct OrdinalLayout{
    pub position:OrdinalPosition,pub loaded:Range,pub shown:u32,
    pub heights:Vec<f32>,pub body_height:f32,
}
impl OrdinalLayout{
    /// Current page owner attests exact measured heights of these loaded
    /// rows only, in the same source order. If the source can't attest its
    /// local row heights, this mode is not a native-parity layout claim.
    pub(crate) fn prepare(position:OrdinalPosition,loaded:Range,quantum:Quantum,units:&[u32],body_height:f32)->Result<Self,Code>{
        let requested=position.requested()?;
        quantum.validate()?;
        if loaded!=requested||units.len()!=loaded.count as usize||!body_height.is_finite()||body_height<0.||body_height>crate::model::MAX_GEOMETRY{return Err(INVALID_SCHEMA)}
        let mut heights=Vec::new();heights.try_reserve_exact(units.len()).map_err(|_|OUT_OF_RANGE)?;
        let mut prefix=0f64;let mut shown=0u32;
        for &u in units{
            if !quantum.valid_height(u){return Err(INVALID_SCHEMA)}
            let height=quantum.dip(u64::from(u));if !(f64::from(MIN_ROW_DIP)..=f64::from(MAX_ROW_DIP)).contains(&height){return Err(INVALID_SCHEMA)}
            if prefix<f64::from(body_height){shown+=1}
            prefix+=height;heights.push(height as f32);
        }
        // Capacity must cover the actual visible interval (unless true
        // end-of-source). A short page is not a fake blank last row.
        if prefix<f64::from(body_height)&&loaded.end()!=Some(position.total){return Err(OUT_OF_RANGE)}
        Ok(Self{position,loaded,shown,heights,body_height})
    }
    /// Forward explicit page navigation advances by actually shown
    /// measured rows. Host must also attest actual rendered visible prefix.
    pub(crate) fn next_visible_page(&self)->Result<OrdinalPosition,Code>{
        if self.shown==0{return Err(STALE)}
        let next=self.position.top.checked_add(u64::from(self.shown)).ok_or(OUT_OF_RANGE)?;
        if next>=self.position.total{return Ok(self.position)}
        Ok(OrdinalPosition{top:next,..self.position})
    }
    /// No guessed previous page height: one exact previous record until
    /// the owner supplies a prior measured-page anchor.
    pub(crate) fn previous_record(&self)->Result<OrdinalPosition,Code>{self.position.step(-1)}

}
/// Actual loaded row geometry only; no unknown row slots or global vertical
/// pixel scrollbar. Host-owned ordinary horizontal scroll may wrap this
/// body; the separately keyed ordinal navigation controls are not cells.
pub(crate) fn ordinal_body(layout:&OrdinalLayout,width:f32,key:&str,mut row:impl FnMut(usize,f32)->El)->Result<El,Code>{
    if !width.is_finite()||width<0.||width>crate::model::MAX_GEOMETRY||
        layout.shown as usize>layout.heights.len(){return Err(INVALID_SCHEMA)}
    let mut out=col().key(key.to_owned()).size(width,layout.body_height).gap(0.).clip_rounded(0.);
    for i in 0..layout.shown as usize{
        let h=layout.heights[i];out=out.child(el().size(width,h).shrink_by(0.).child(row(i,h)));
    }
    Ok(out)
}

#[cfg(test)]
mod tests{
    use super::*;
    use rune::{Color,Cx};
    struct Scene{layout:OrdinalLayout,key_base:u64}
    fn view(s:&Scene,_:&mut Cx<Scene>)->El{
        ordinal_body(&s.layout,220.,"ordinal-body",|i,h|{
            let key=format!("row.{}",s.key_base+i as u64);
            el().key(key.clone()).data(key).size(220.,h).fill(Color::srgb(0xaabbcc))
        }).unwrap()
    }
    #[test]fn actual_ordinal_page_variable_rows_no_fake_global_pixel_scroll(){
        let p=OrdinalPosition{top:500,total:513,capacity:8};let q=Quantum::pixels(144).unwrap();
        let r=p.requested().unwrap();
        let layout=OrdinalLayout::prepare(p,r,q,&[30,45,60,30,45,60,30,45],80.).unwrap();
        assert_eq!(layout.shown,3);assert_eq!(layout.next_visible_page().unwrap().top,503);
        assert_eq!(layout.previous_record().unwrap().top,499);
        let mut rt=rune::AppSpec::without_init("actual ordinal source page",(220.,80.),view)
            .with_state(Scene{layout,key_base:500}).headless_runtime((220.,80.),rune::Env::new(false,1.));
        for _ in 0..12{rt.frame(1./60.);}
        let a=rt.presented("row.500").unwrap().0;let b=rt.presented("row.501").unwrap().0;let c=rt.presented("row.502").unwrap().0;
        assert_eq!(a,[0.,0.,220.,20.]);assert_eq!(b,[0.,20.,220.,30.]);assert_eq!(c,[0.,50.,220.,40.]);
        assert!(rt.presented("row.503").is_none()&&rt.presented("row.0").is_none()&&rt.presented("row.512").is_none());
        assert!(rt.scroll_offset_f64("ordinal-body").is_none());
        assert_eq!(p.global_pixel_extent(),Err(crate::UNSUPPORTED));
    }
    #[test]fn incomplete_ordinal_page_does_not_guess_global_or_local_extent(){
        let p=OrdinalPosition{top:10,total:13,capacity:2};let q=Quantum::pixels(96).unwrap();
        assert_eq!(OrdinalLayout::prepare(p,p.requested().unwrap(),q,&[20,20],80.).err(),Some(OUT_OF_RANGE));
        let p=OrdinalPosition{top:11,total:13,capacity:2};
        assert!(OrdinalLayout::prepare(p,p.requested().unwrap(),q,&[20,20],80.).is_ok());
        assert_eq!(OrdinalLayout::prepare(p,p.requested().unwrap(),q,&[20,0],80.).err(),Some(INVALID_SCHEMA));
    }
}
