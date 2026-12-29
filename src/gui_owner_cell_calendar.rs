// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A date filter uses the same Kit calendar as the Ribbon, but the integrated
//! owner-header pair remains the only authority. Navigation and popup state
//! are local; never call a Ribbon source or mutate a grid from a Kit callback.
use super::*;
use crate::owner_cell::NativeLease;
use crate::owner_header::{FilterCommitted,FilterCriterion,FilterOperator,FilterScalar};
use rune_kit_core::{DatePicker as KitDatePicker,DatePickerState,DateValue,DateLabels,MonthGrid,Weekday};
use rune_i18n::{LocaleFormats,RelativeNumeric,RelativeUnit};

#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Target {
    Open{column:String,field:String,root:String,cycle:bool},
    Navigate{token:u64,revision:u64,month:(i32,u8),delta:i32},
    Operator{token:u64,revision:u64,month:(i32,u8),before:FilterOperator},
    Day{token:u64,revision:u64,month:(i32,u8),value:DateValue},
    Today{token:u64,revision:u64,month:(i32,u8),value:DateValue},
}

pub(super) fn projection<'a>(h:&'a crate::owner_header::Header,column:&str)->Option<&'a crate::owner_header::FilterProjection>{
    let p=inline_filter::editable(h,column)?;
    let d=p.date_picker.as_ref()?;
    d.can_open(&p.committed).then_some(p)
}

fn operand_operator(o:FilterOperator)->bool{
    matches!(o,FilterOperator::Equal|FilterOperator::NotEqual|FilterOperator::Less|FilterOperator::LessEqual|FilterOperator::Greater|FilterOperator::GreaterEqual)
}

fn parse(s:Option<&str>)->Option<DateValue>{s.and_then(|s|s.parse().ok())}
fn labels(tag:Option<&str>)->DateLabels{tag.map(|v|DateLabels::from_locale(&LocaleFormats::new(v))).unwrap_or_default()}
fn today_caption(tag:Option<&str>)->String{
    let Some(tag)=tag else{return "Today".into()};
    let caption=LocaleFormats::new(tag).relative(0,RelativeUnit::Day,RelativeNumeric::Auto);
    if caption=="today"||caption.is_empty(){"Today".into()}else{caption}
}
fn displayed(p:&crate::owner_header::FilterProjection)->Option<DateValue>{
    match &p.committed {
        FilterCommitted::Exact{criterion}=>match criterion.values.as_slice(){
            [FilterScalar::Date{value}]=>parse(Some(value)),_=>None},
        _=>None,
    }
}
fn operators(p:&crate::owner_header::FilterProjection)->Vec<FilterOperator>{
    p.policy.as_ref().map_or_else(Vec::new,|p|p.operators.iter().copied().filter(|o|operand_operator(*o)).collect())
}
pub(super) fn operator(p:&crate::owner_header::FilterProjection,cycle:bool)->Option<FilterOperator>{
    let choices=operators(p);
    let selected=match &p.committed{FilterCommitted::Exact{criterion}=>Some(criterion.operator),_=>None};
    let index=selected.and_then(|o|choices.iter().position(|v|*v==o)).unwrap_or(0);
    if choices.is_empty(){return None}
    Some(choices[(index+usize::from(cycle))%choices.len()])
}
fn month_tuple(s:&DatePickerState)->(i32,u8){(s.year(),s.month())}
fn fits(root:[f32;4],anchor:[f32;4],w:f32,h:f32)->Option<[f32;4]>{
    let [rx,ry,rw,rh]=root;let [ax,ay,aw,ah]=anchor;let m=4.;
    if !root.iter().chain(anchor.iter()).chain([w,h].iter()).all(|v|v.is_finite())||
        aw<=0.||ah<=0.||w<=0.||h<=0.||rw<w+2.*m||rh<h+2.*m||
        ax<rx||ay<ry||ax+aw>rx+rw||ay+ah>ry+rh{return None}
    let x=(ax-rx).clamp(m,rw-w-m);
    let below=ay-ry+ah+m;let above=ay-ry-h-m;
    let y=if below+h<=rh-m{below}else if above>=m{above}else{below.clamp(m,rh-h-m)};
    Some([x,y,w,h])
}
fn panel_size(k:&rune_kit_core::Kit,show_today:bool,multi:bool)->[f32;2]{
    // Match the pinned Kit DatePicker's 7*32+6*2 grid, header and six-week
    // calendar. Room for weekday row, gap, 6-DIP margin and optional footer.
    [(k.text_size(32.)*7.+24.).max(252.),
     k.text_size(28.)*7.+k.text_size(24.)+6.+14.+12.+
       (if show_today{k.text_size(24.)+4.}else{0.})+(if multi{k.text_size(24.)+4.}else{0.})]
}

pub(super) fn can_fit(p:&crate::owner_header::FilterProjection,k:&rune_kit_core::Kit,host:[f32;2])->bool{
    let Some(spec)=p.date_picker.as_ref()else{return false};
    let [w,h]=panel_size(k,spec.show_today,operators(p).len()>1);
    host[0]>=w+8.&&host[1]>=h+8.
}
pub(super) struct Popup{
    pub scope:Scope,pub pair:PairStamp,pub column:String,pub field:String,pub root:String,
    pub lease:NativeLease,pub root_rect:[f32;4],pub anchor_rect:[f32;4],pub frame_rect:[f32;4],
    pub token:u64,view_revision:u64,op:FilterOperator,operators:Vec<FilterOperator>,state:DatePickerState,spec:crate::owner_header::DatePicker,
}
impl Popup{
    pub fn open(h:&HeaderRender,column:&str,field:&str,root:&str,lease:NativeLease,
        root_rect:[f32;4],anchor_rect:[f32;4],token:u64,cycle:bool,k:&rune_kit_core::Kit)->Option<Self>{
        if token==0||!lease.interactive||!h.scope.instance.path.is_empty(){return None}
        let p=projection(&h.header,column)?;
        let spec=p.date_picker.as_ref()?.clone();
        let selected=displayed(p);
        // An explicit owner Today is the only Today authority. An old
        // out-of-bounds criterion remains selected/readable, but navigate
        // to a valid anchor without silently changing that criterion.
        let mut anchor=selected.or_else(||parse(spec.today.as_deref()))
            .or_else(||parse(spec.min.as_deref())).or_else(||parse(spec.max.as_deref()))
            .unwrap_or_else(||DateValue::new(2026,1,1).expect("fixed calendar anchor"));
        if let Some(m)=parse(spec.min.as_deref()){anchor=anchor.max(m)}
        if let Some(m)=parse(spec.max.as_deref()){anchor=anchor.min(m)}
        let operators=operators(p);
        let [w,height]=panel_size(k,spec.show_today,operators.len()>1);
        let frame_rect=fits(root_rect,anchor_rect,w,height)?;
        Some(Self{scope:h.scope.clone(),pair:h.pair,column:column.into(),field:field.into(),root:root.into(),
            lease,root_rect,anchor_rect,frame_rect,token,view_revision:1,op:operator(p,cycle)?,
            operators,state:DatePickerState::with_focus(selected,anchor),spec})
    }
    pub fn key(&self)->String{format!("{}-calendar-{}",self.field,self.token)}
    pub fn operator(&self)->FilterOperator{self.op}
    pub fn focus_key(&self)->String{format!("{}-picker-day-{}",self.key(),self.state.focused())}
    pub fn focused_target(&self)->Target{Target::Day{token:self.token,revision:self.view_revision,month:month_tuple(&self.state),value:self.state.focused()}}
    fn clamp(&self,mut v:DateValue)->DateValue{
        if let Some(min)=parse(self.spec.min.as_deref()){v=v.max(min)}
        if let Some(max)=parse(self.spec.max.as_deref()){v=v.min(max)}
        v
    }
    // Local keyboard navigation, same civil date state and bounds; never an owner proposal.
    pub fn key_navigate(&mut self,key:&str,shift:bool,h:&HeaderRender)->bool{
        if !self.current(h){return false}
        let v=self.state.focused();
        let first=self.spec.locale.as_deref().and_then(Weekday::try_first_day_from_locale).unwrap_or(Weekday::Sunday);
        let weekday=(i32::from(v.weekday().num_days_from_sunday())-i32::from(first.num_days_from_sunday())).rem_euclid(7);
        let next=match (key,shift){
            ("ArrowLeft",false)=>v.add_days(-1),("ArrowRight",false)=>v.add_days(1),
            ("ArrowUp",false)=>v.add_days(-7),("ArrowDown",false)=>v.add_days(7),
            ("Home",false)=>v.add_days(-weekday),("End",false)=>v.add_days(6-weekday),
            ("PageUp",false)=>v.add_months(-1),("PageDown",false)=>v.add_months(1),
            ("PageUp",true)=>v.add_months(-12),("PageDown",true)=>v.add_months(12),
            _=>None,
        };
        let Some(next)=next.map(|v|self.clamp(v))else{return false};
        if next==v||!self.spec.permits(&next.to_string()){return false}
        let Some(revision)=self.view_revision.checked_add(1)else{return false};
        self.state.focus_date(next);self.view_revision=revision;true
    }
    #[cfg(test)]pub fn revision(&self)->u64{self.view_revision}
    pub fn current(&self,h:&HeaderRender)->bool{
        self.scope==h.scope&&self.pair==h.pair&&projection(&h.header,&self.column)
            .and_then(|p|p.date_picker.as_ref())==Some(&self.spec)
    }
    pub fn matching(&self,t:&Target,h:&HeaderRender)->bool{self.current(h)&&self.token_match(t)}
    pub fn token_match(&self,t:&Target)->bool{
        let month=month_tuple(&self.state);
        match t{
            Target::Open{..}=>false,
            Target::Navigate{token,revision,month:m,delta}=>*token==self.token&&*revision==self.view_revision&&*m==month&&self.can_navigate(*delta),
            Target::Operator{token,revision,month:m,before}=>*token==self.token&&*revision==self.view_revision&&*m==month&&*before==self.op&&self.operators.len()>1,
            Target::Day{token,revision,month:m,value}=>*token==self.token&&*revision==self.view_revision&&*m==month&&self.spec.permits(&value.to_string())&&self.days().contains(value),
            Target::Today{token,revision,month:m,value}=>*token==self.token&&*revision==self.view_revision&&*m==month&&self.spec.today_allowed()==Some(value.to_string().as_str()),
        }
    }
    fn days(&self)->Vec<DateValue>{
        let first=self.spec.locale.as_deref().and_then(Weekday::try_first_day_from_locale).unwrap_or(Weekday::Sunday);
        MonthGrid::build(self.state.view_month(),first).weeks.iter().flatten().flatten().map(|d|d.date).collect()
    }
    fn can_navigate(&self,delta:i32)->bool{
        if !matches!(delta,-12|-1|1|12){return false}
        let Some(m)=self.state.view_month().add_months(delta)else{return false};
        let first=m.first_day().to_string();
        let Some(last)=DateValue::new(m.year,m.month,DateValue::days_in_month(m.year,m.month))else{return false};
        self.spec.max.as_deref().is_none_or(|max|first.as_str()<=max)&&
            self.spec.min.as_deref().is_none_or(|min|min<=last.to_string().as_str())
    }
    pub fn local_change(&mut self,t:&Target,h:&HeaderRender)->bool{
        if !self.matching(t,h){return false}
        let Some(next)=self.view_revision.checked_add(1)else{return false};
        match t{
            Target::Navigate{delta,..}=>{
                let Some(m)=self.state.view_month().add_months(*delta)else{return false};
                self.state.set_view_month(m.year,m.month);let focus=self.clamp(self.state.focused());self.state.focus_date(focus);self.view_revision=next;true
            }
            Target::Operator{..}=>{
                let Some(i)=self.operators.iter().position(|v|*v==self.op)else{return false};
                self.op=self.operators[(i+1)%self.operators.len()];self.view_revision=next;true
            }
            _=>false,
        }
    }
    pub fn action(&self,t:&Target,h:&HeaderRender)->Option<Action>{
        if !self.matching(t,h){return None}
        let value=match t{Target::Day{value,..}|Target::Today{value,..}=>*value,_=>return None};
        let a=Action::ApplyFilter{column:self.column.clone(),criterion:FilterCriterion{paged_selection:None,selection:None,column:self.column.clone(),
            operator:self.op,values:vec![FilterScalar::Date{value:value.to_string()}]}};
        a.validate(&h.header).is_ok().then_some(a)
    }
    pub fn render(&self,s:&WindowState,h:&HeaderRender)->El{
        let t=s.theme.palette();let [x,y,w,height]=self.frame_rect;let key=self.key();let prefix=format!("{key}-picker");
        let month=month_tuple(&self.state);
        // No Kit lens/callback can mutate the local model or offer an owner
        // action. Attach exact native markers to the actual Kit day/nav keys.
        let mut picker=KitDatePicker::new(&self.state).key(prefix.clone()).labels(labels(self.spec.locale.as_deref()));
        if let Some(tag)=self.spec.locale.as_deref(){picker=picker.locale(tag)}
        if let Some(v)=parse(self.spec.min.as_deref()){picker=picker.min(v)}
        if let Some(v)=parse(self.spec.max.as_deref()){picker=picker.max(v)}
        if let Some(v)=parse(self.spec.today.as_deref()){picker=picker.today(v)}
        let mut calendar=picker.build(s.theme.kit());
        let mut targets=std::collections::HashMap::new();
        for day in self.days().into_iter().filter(|v|self.spec.permits(&v.to_string())){
            targets.insert(format!("{prefix}-day-{day}"),Target::Day{token:self.token,revision:self.view_revision,month,value:day});
        }
        for (suffix,delta) in [("prev-year",-12),("prev-month",-1),("next-month",1),("next-year",12)]{
            if self.can_navigate(delta){targets.insert(format!("{prefix}-{suffix}"),Target::Navigate{token:self.token,revision:self.view_revision,month,delta});}
        }
        fn bind(e:&mut El,h:&HeaderRender,targets:&mut std::collections::HashMap<String,Target>,focused:&str){
            if let Some(key)=e.key_ref().map(str::to_owned){
                if let Some(target)=targets.remove(&key){
                    let old=std::mem::replace(e,el());
                    *e=mark_target(old,h,key.clone(),super::Target::Calendar(target)).focusable(key==focused).tab_always(false);return
                }
            }
            for child in &mut e.children{bind(child,h,targets,focused)}
        }
        bind(&mut calendar,h,&mut targets,&self.focus_key());
        let mut popup=col().key(key.clone()).absolute(x,y).size(w,height).padding(6.).gap(4.).raise()
            .fill(Color::srgb(t.field)).border(1.,Color::srgb(t.edge)).clip_rounded(2.)
            .on_press(|_:&mut WindowState|{}).focusable(false).role("group").label("Calendar");
        if self.operators.len()>1{
            let k=format!("{key}-operator");let label=format!("Operator: {}",inline_filter::op_label(self.op));
            let bar=row().key(k.clone()).size(w-12.,s.theme.kit().text_size(24.)).center_y().gap(4.).padding(2.)
                .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("button").label(label.clone()).help(label.clone())
                .child(rune::icon(filter_operator_glyph(self.op),14.).color(Color::srgb(t.ink)).inert().a11y_hidden())
                .child(text(label).font(s.theme.kit().ty.ui_compact).color(Color::srgb(t.ink)).inert().a11y_hidden());
            popup=popup.child(mark_target(bar,h,k,super::Target::Calendar(Target::Operator{token:self.token,revision:self.view_revision,month,before:self.op})));
        }
        popup=popup.child(calendar);
        if self.spec.show_today{
            let k=format!("{key}-today");
            let v=parse(self.spec.today_allowed());
            let label=today_caption(self.spec.locale.as_deref());
            let footer=el().size(w-12.,s.theme.kit().text_size(24.)).center().role("button").label(label.clone()).help(label.clone())
                .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).child(text(label).font(s.theme.kit().ty.ui_compact)
                    .color(Color::srgb(t.ink)).inert().a11y_hidden());
            popup=popup.child(if let Some(day)=v{mark_target(footer.key(k.clone()),h,k,super::Target::Calendar(Target::Today{token:self.token,revision:self.view_revision,month,value:day}))}
                else{footer.key(k).disabled(true).focusable(false)});
        }
        popup
    }
}
