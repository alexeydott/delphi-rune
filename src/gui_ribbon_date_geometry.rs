// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Stable source-owned DateField pill geometry. Date values and placeholders
//! cannot resize an already-visible source action while its receipt is pending.
use rune::{DateFieldFormat,TextStyle};
use rune_kit_core::{DateLabels,DateSegment,FieldMetrics,Kit};
use std::cell::Cell;

#[derive(Clone,Copy)]
pub(super) struct Plan {pub widths:[f32;3],pub required:f32}
#[derive(Clone,Copy,PartialEq)]
struct Key {style:TextStyle,scale:f32,padding:f32,epoch:u64,metrics:(u64,u64)}
// Per DateSlot only: its exact immutable model revision includes locale/labels;
// a changed source locale always gets a fresh Slot and cache.
#[derive(Default)]
pub(super) struct Cache(Cell<Option<(Key,Plan)>>);
fn stable(before:Option<Key>,after:Option<Key>)->Option<Key>{before.filter(|key|after==Some(*key))}

fn width(text:&str,style:TextStyle)->Option<f32>{
    if text.is_empty(){return Some(0.);}
    let w=rune::text::measure(text,&[],style,None).0;
    (w.is_finite()&&w>0.).then_some(w)
}
fn padding(kit:&Kit)->f32{
    let p=kit.metrics.field.unwrap_or_else(||FieldMetrics::kit(kit)).padding_x;
    if p.is_finite(){p.max(0.)}else{0.}
}
fn plan(style:TextStyle,scale:f32,padding:f32,labels:&DateLabels,format:DateFieldFormat)->Option<Plan>{
    if !scale.is_finite()||scale<=0.||!style.size.is_finite()||style.size<=0.{return None}
    // Pinned DateField's displayed numeric slots are ASCII digits, at most
    // two for day/month and four for the supported civil year. Reserve a
    // conservative stable envelope with actual shaped advances and padding.
    let mut widest_digit=0f32;
    let mut widest_two=0f32;
    let mut widest_four=0f32;
    for digit in '0'..='9'{
        let glyph=digit.to_string();
        widest_digit=widest_digit.max(width(&glyph,style)?);
        widest_two=widest_two.max(width(&glyph.repeat(2),style)?);
        widest_four=widest_four.max(width(&glyph.repeat(4),style)?);
    }
    let margin=style.size.mul_add(0.08,0.).max(1.);
    let numeric_two=widest_two.max(widest_digit*2.)+margin*2.;
    let numeric_four=widest_four.max(widest_digit*4.)+margin*4.;
    let mut widths=[0.;3];
    for (i,seg) in [DateSegment::Day,DateSegment::Month,DateSegment::Year].into_iter().enumerate(){
        let (digits,old_min)=if i==2{(numeric_four,36.)}else{(numeric_two,22.)};
        // Same kit segment padding (3 points per edge), with one extra
        // logical point to cover shaped fractional advances.
        widths[i]=(digits.max(width(labels.date_placeholder(seg),style)?)+7.).max(old_min*scale).ceil();
    }
    let separators=width(format.separator(0),style)?+width(format.separator(1),style)?+width(format.trailing(),style)?;
    // The kit's segment row has one-point gaps. Six points conservatively
    // reserve all separators/trailing gaps; field uses the same exact padding.
    let required=(widths.iter().sum::<f32>()+separators+2.*padding+6.).ceil();
    (required.is_finite()&&required>0.&&widths.iter().all(|w|w.is_finite()&&*w>0.))
        .then_some(Plan{widths,required})
}
impl Cache{
    pub(super) fn get(&self,kit:&Kit,labels:&DateLabels,locale:Option<&str>)->Option<Plan>{
        let style=kit.ty.ui_compact;let scale=kit.text_scale();let padding=padding(kit);
        let font=||rune::text::metrics_stamp().map(|metrics|Key{style,scale,padding,epoch:rune::text::font_epoch(),metrics});
        let before=font();
        if let Some((old,plan))=self.0.get(){if before==Some(old){return Some(plan)}}
        let format=locale.map(DateFieldFormat::from_locale).unwrap_or_default();
        let next=plan(style,scale,padding,labels,format)?;
        // Neither cache nor authorize provisional metrics. If measurement
        // materialized a font/fallback, a later genuine Drawn can retry.
        let Some(key)=stable(before,font())else{self.0.set(None);return None;};
        self.0.set(Some((key,next)));Some(next)
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    use rune_i18n::LocaleFormats;
    #[test]
    fn unsettled_metric_epochs_are_not_actionable() {
        let a=Key{style:TextStyle::new(14.,400.),scale:1.,padding:8.,epoch:1,metrics:(2,3)};
        let b=Key{epoch:2,..a};
        assert!(stable(None,None).is_none());
        assert!(stable(None,Some(a)).is_none());
        assert!(stable(Some(a),None).is_none());
        assert!(stable(Some(a),Some(b)).is_none());
        assert!(stable(Some(a),Some(a))==Some(a));
    }
    #[test]
    fn measured_plan_covers_actual_numeric_and_placeholder_advances(){
        for dark in [false,true]{
            let kit=Kit::neutral(dark);
            for locale in ["en-GB","ru-RU","ja-JP"]{
                let labels=DateLabels::from_locale(&LocaleFormats::new(locale));let cache=Cache::default();
                let p=(0..3).find_map(|_|cache.get(&kit,&labels,Some(locale))).expect("stable actual measured plan");
                assert!(p.required<=162.,"normal source-owned field width can fit actual measured plan");
                let style=kit.ty.ui_compact;
                for v in 0..100{
                    for w in [format!("{v}"),format!("{v:02}")]{
                        assert!(rune::text::measure(&w,&[],style,None).0+6.<=p.widths[0].min(p.widths[1]));
                    }
                }
                for w in ["0000","9999","8888","7777","6666","5555","4444","3333","2222","1111","1234","9876","2024","0101","9089"]{
                    assert!(rune::text::measure(w,&[],style,None).0+6.<=p.widths[2]);
                }
                for (i,seg) in [DateSegment::Day,DateSegment::Month,DateSegment::Year].into_iter().enumerate(){
                    assert!(rune::text::measure(labels.date_placeholder(seg),&[],style,None).0+6.<=p.widths[i]);
                }
                assert_eq!(p.widths,cache.get(&kit,&labels,Some(locale)).unwrap().widths);
            }
        }
    }
}