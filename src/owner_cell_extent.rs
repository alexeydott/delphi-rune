// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact bounded numeric source extents. No row IDs or data, no lazy native
//! measurement, no inferred pixel prefix from partial/ordinal source.
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED};
use std::sync::Arc;
use super::{Range,OrderStamp,HEADER_DIP};
pub(crate) const MIN_ROW_DIP:u32=12;
pub(crate) const MAX_ROW_DIP:u32=512;
const MAX_QUANTUM:u32=65536;
const MAX_RUNS:usize=((crate::model::MAX_GEOMETRY as u64-HEADER_DIP as u64)/MIN_ROW_DIP as u64) as usize;
#[derive(Clone,Copy,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct Quantum{pub numerator:u32,pub denominator:u32}
fn gcd(mut a:u32,mut b:u32)->u32{while b!=0{let r=a%b;a=b;b=r}a}
impl Quantum{
    pub(crate) fn pixels(dpi:u32)->Result<Self,Code>{
        if dpi==0{return Err(INVALID_SCHEMA)}
        let g=gcd(96,dpi);let q=Self{numerator:96/g,denominator:dpi/g};q.validate()?;Ok(q)
    }
    pub(crate) fn validate(self)->Result<(),Code>{
        if self.numerator==0||self.denominator==0||self.numerator>MAX_QUANTUM||self.denominator>MAX_QUANTUM||
            gcd(self.numerator,self.denominator)!=1{return Err(INVALID_SCHEMA)}Ok(())
    }
    pub(crate) fn valid_height(self,units:u32)->bool{
        let v=u64::from(units)*u64::from(self.numerator);
        v>=u64::from(MIN_ROW_DIP)*u64::from(self.denominator)&&v<=u64::from(MAX_ROW_DIP)*u64::from(self.denominator)
    }
    pub(crate) fn dip(self,units:u64)->f64{units as f64*f64::from(self.numerator)/f64::from(self.denominator)}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct ExtentRun{pub count:u32,pub height_units:u32}
#[derive(Clone,Debug,PartialEq,Eq,serde::Serialize)]
struct Run{start:u64,prefix_units:u64,len:u32,height:u32}
#[derive(Clone,Debug,PartialEq,Eq,serde::Serialize)]
pub(crate) struct ExtentIndex{
    stamp:OrderStamp,layout_epoch:u64,quantum:Quantum,rows:u64,total_units:u64,runs:Vec<Run>,
}
impl ExtentIndex{
    /// Source attests complete exact numeric runs in current ordered source
    /// and layout epoch. Layout epoch tracks measured column widths, font,
    /// focus-dependent layout, wrap policy and actual DPI. Host never obtains
    /// these by hidden native cursor/measurement/query.
    pub(crate) fn prepare(stamp:OrderStamp,layout_epoch:u64,quantum:Quantum,total:u64,source:&[ExtentRun])->Result<Self,Code>{
        quantum.validate()?;
        if !stamp.valid()||layout_epoch==0{return Err(INVALID_SCHEMA)}
        if source.len()>MAX_RUNS||total>MAX_RUNS as u64{return Err(OUT_OF_RANGE)}
        let mut runs=Vec::new();runs.try_reserve_exact(source.len()).map_err(|_|OUT_OF_RANGE)?;
        let mut rows=0u64;let mut units=0u64;let mut previous=None;
        for r in source{
            if r.count==0||!quantum.valid_height(r.height_units)||previous==Some(r.height_units){return Err(INVALID_SCHEMA)}
            runs.push(Run{start:rows,prefix_units:units,len:r.count,height:r.height_units});
            rows=rows.checked_add(u64::from(r.count)).filter(|v|*v<=total).ok_or(OUT_OF_RANGE)?;
            units=units.checked_add(u64::from(r.count).checked_mul(u64::from(r.height_units)).ok_or(OUT_OF_RANGE)?).ok_or(OUT_OF_RANGE)?;
            // Exact rational total + sticky header, never f32 rounded budget.
            let total_num=u128::from(units)*u128::from(quantum.numerator)+u128::from(HEADER_DIP)*u128::from(quantum.denominator);
            if total_num>u128::from(crate::model::MAX_GEOMETRY as u64)*u128::from(quantum.denominator){return Err(OUT_OF_RANGE)}
            previous=Some(r.height_units);
        }
        if rows!=total{return Err(INVALID_SCHEMA)}
        Ok(Self{stamp,layout_epoch,quantum,rows,total_units:units,runs})
    }
    pub(crate) fn stamp(&self)->OrderStamp{self.stamp}
    pub(crate) fn layout_epoch(&self)->u64{self.layout_epoch}
    pub(crate) fn total(&self)->u64{self.rows}
    pub(crate) fn body_dip(&self)->f64{self.quantum.dip(self.total_units)}
    /// Structural height identity excludes new owner content attestation;
    /// the actual measured layout and exact units/runs remain immutable.
    pub(crate) fn same_geometry(&self,next:&Self)->bool{
        self.layout_epoch==next.layout_epoch&&self.quantum==next.quantum&&self.rows==next.rows&&
            self.total_units==next.total_units&&self.runs==next.runs
    }
    fn run_at(&self,index:u64)->Option<&Run>{
        if index>=self.rows{return None}
        let pos=self.runs.partition_point(|r|r.start<=index).checked_sub(1)?;
        let r=&self.runs[pos];(index<r.start+u64::from(r.len)).then_some(r)
    }
    fn prefix_units(&self,index:u64)->Option<u64>{
        if index==self.rows{return Some(self.total_units)}
        let r=self.run_at(index)?;r.prefix_units.checked_add((index-r.start).checked_mul(u64::from(r.height))?)
    }
    pub(crate) fn prefix(&self,index:u64)->Option<f64>{Some(self.quantum.dip(self.prefix_units(index)?))}
    pub(crate) fn extent(&self,index:u64)->Option<(f64,f64)>{
        let r=self.run_at(index)?;Some((self.prefix(index)?,self.quantum.dip(u64::from(r.height))))
    }
    /// True half-open absolute range for actual settled pixel offsets.
    /// Binary search only numeric prefixes; no total-sized keys or rows.
    pub(crate) fn visible(&self,top:f64,bottom:f64)->Result<(u64,u64),Code>{
        if !top.is_finite()||!bottom.is_finite()||bottom<top{return Err(STALE)}
        let body=self.body_dip();let a=top.clamp(0.,body);let b=bottom.clamp(0.,body);
        if a==b{return Ok((0,0))}
        let mut lo=0;let mut hi=self.rows;
        while lo<hi{let mid=lo+(hi-lo+1)/2;if self.prefix(mid).ok_or(STALE)?<=a{lo=mid}else{hi=mid-1}}
        let start=lo;lo=start;hi=self.rows;
        while lo<hi{let mid=lo+(hi-lo)/2;if self.prefix(mid).ok_or(STALE)?<b{lo=mid+1}else{hi=mid}}
        Ok((start,lo))
    }
}
#[derive(Clone,Debug,serde::Serialize)]
pub(crate) enum Extents{Uniform(u32),Measured(Arc<ExtentIndex>),IntrinsicOrdinal(Arc<super::ordinal::IntrinsicLayout>)}
impl Extents{
    pub(crate) fn validate(&self,stamp:OrderStamp,total:u64)->Result<f64,Code>{
        match self{
            Self::Uniform(h)=>{
                if !(MIN_ROW_DIP..=MAX_ROW_DIP).contains(h){return Err(OUT_OF_RANGE)}
                let units=total.checked_mul(u64::from(*h)).ok_or(OUT_OF_RANGE)?;
                if units.checked_add(u64::from(HEADER_DIP)).is_none_or(|v|v>crate::model::MAX_GEOMETRY as u64){return Err(OUT_OF_RANGE)}
                Ok(units as f64)
            }
            Self::Measured(x)=>if x.stamp()==stamp&&x.total()==total{Ok(x.body_dip())}else{Err(STALE)},
            Self::IntrinsicOrdinal(_)=>Err(UNSUPPORTED),
        }
    }
    pub(crate) fn intrinsic(&self)->Option<&super::ordinal::IntrinsicLayout>{match self{Self::IntrinsicOrdinal(x)=>Some(x),_=>None}}
    pub(crate) fn quantum(&self)->Option<Quantum>{match self{Self::Measured(x)=>Some(x.quantum),_=>None}}
    pub(crate) fn layout_epoch(&self)->Option<u64>{match self{Self::Uniform(_)=>None,Self::Measured(x)=>Some(x.layout_epoch()),Self::IntrinsicOrdinal(x)=>Some(x.layout_epoch)}}
    pub(crate) fn same_geometry(&self,other:&Self)->bool{match(self,other){
        (Self::Uniform(a),Self::Uniform(b))=>a==b,
        (Self::Measured(a),Self::Measured(b))=>a.same_geometry(b),
        (Self::IntrinsicOrdinal(a),Self::IntrinsicOrdinal(b))=>a==b,
        _=>false,
    }}
    pub(crate) fn prefix(&self,total:u64,index:u64)->Option<f64>{
        if index>total{return None}
        match self{Self::Uniform(h)=>Some(index.checked_mul(u64::from(*h))? as f64),Self::Measured(x)=>x.prefix(index),Self::IntrinsicOrdinal(_)=>None}
    }
    pub(crate) fn row(&self,total:u64,index:u64)->Option<(f64,f64)>{
        if index>=total{return None}
        match self{Self::Uniform(h)=>Some((self.prefix(total,index)?,f64::from(*h))),Self::Measured(x)=>x.extent(index),Self::IntrinsicOrdinal(_)=>None}
    }
    pub(crate) fn visible(&self,total:u64,top:f64,bottom:f64)->Result<(u64,u64),Code>{
        if !top.is_finite()||!bottom.is_finite()||bottom<top{return Err(STALE)}
        match self{
            Self::Uniform(h)=>{
                let h=f64::from(*h);let body=total as f64*h;let a=top.clamp(0.,body);let b=bottom.clamp(0.,body);
                if a==b{return Ok((0,0))}
                Ok(((a/h).floor() as u64,(b/h).ceil() as u64))
            }
            Self::Measured(x)=>x.visible(top,bottom),Self::IntrinsicOrdinal(_)=>Err(UNSUPPORTED),
        }
    }
}

/// Explicit native ordinal source mode, not pixel extent authority. It can
/// request a bounded source window at an owner-authored absolute top row
/// without pretending to know other row heights. Production must use an
/// actual ordinal scroll control or explicit Prev/Next pages; never feed
/// this into the pixel-scroll sparse spacer calculation.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct OrdinalPosition{pub top:u64,pub total:u64,pub capacity:u32}
impl OrdinalPosition{
    pub(crate) fn requested(self)->Result<Range,Code>{
        if self.capacity==0||self.capacity>4096||self.top>self.total||
            (self.total>0&&self.top==self.total){return Err(OUT_OF_RANGE)}
        Ok(Range{start:self.top,count:(self.total-self.top).min(u64::from(self.capacity)) as u32})
    }
    /// Step in actual source record ordinals, not guessed DIP distances.
    pub(crate) fn step(self,delta:i64)->Result<Self,Code>{
        self.requested()?;
        if self.total==0{return Ok(self)}
        let top=if delta>=0{self.top.saturating_add(delta as u64)}else{self.top.saturating_sub(delta.unsigned_abs())};
        Ok(Self{top:top.min(self.total-1),..self})
    }
    pub(crate) fn global_pixel_extent(self)->Result<f64,Code>{Err(UNSUPPORTED)}
}
