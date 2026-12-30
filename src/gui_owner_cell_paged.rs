// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Real owner-paged popup. Visual state only; actual Book owns the catalogue,
//! exact page, checkbox ledger, query and source receipt. No owner data I/O.
use super::*;
use crate::{host::ViewStamp,owner_cell::NativeLease,owner_header::{FilterCommitted,FilterProjection,
    facet_paged_model::{RuleState,wire::{PagedVisual,PagedQuery,PagedGesture,WitnessIntent}}}};
const ROW:f32=24.;
const HEAD:f32=28.;
const FIXED:f32=134.;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) enum Control{SearchField,Search,Back,Prev,Next,Apply,Clear,None,Cancel,AllCurrent}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Item{Toggle(String),Expand(String),Control(Control)}
#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Target{Open{column:String,field:String,root:String},Local{token:u64,revision:u64,item:Item}}
pub(super) fn projection<'a>(h:&'a crate::owner_header::Header,column:&str)->Option<&'a FilterProjection>{
    let f=h.column(column).filter(|c|c.visible)?.inline_filter.as_ref()?;
    f.paged_values.as_ref()?;
    if matches!(&f.committed,FilterCommitted::Opaque){return None}
    Some(f)
}
pub(super) fn finite_profile(p:&FilterProjection)->bool{p.paged_values.as_ref().is_some_and(|p|p.is_finite())}
fn fixed(finite:bool)->f32{FIXED+if finite{ROW+4.}else{0.}}
pub(super) fn can_fit(host:[f32;2],finite:bool)->bool{
    host[0].is_finite()&&host[1].is_finite()&&host[0]>=248.&&host[1]>=fixed(finite)+2.*ROW+8.
}
fn bounds(root:[f32;4],anchor:[f32;4],finite:bool)->Option<([f32;4],usize)>{
    let [rx,ry,rw,rh]=root;let [ax,ay,aw,ah]=anchor;
    if !can_fit([rw,rh],finite)||!root.iter().chain(anchor.iter()).all(|v|v.is_finite())||
        aw<=0.||ah<=0.||ax<rx||ay<ry||ax+aw>rx+rw||ay+ah>ry+rh{return None}
    let w=(rw-8.).min(360.);let rows=(((rh-8.).min(440.)-fixed(finite))/ROW).floor()as usize;
    let rows=rows.min(12);if rows<2{return None}
    let h=fixed(finite)+rows as f32*ROW;let x=(ax-rx).clamp(4.,rw-w-4.);
    let below=ay-ry+ah+4.;let above=ay-ry-h-4.;
    let y=if below+h<=rh-4.{below}else if above>=4.{above}else{below.clamp(4.,rh-h-4.)};
    Some(([x,y,w,h],rows))
}
pub(super) enum Command{Local,Close,Query(PagedQuery),Toggle(PagedGesture),Action(WitnessIntent)}
pub(super) struct Popup{
    pub scope:Scope,pub pair:PairStamp,pub column:String,pub root:String,pub field:String,pub lease:NativeLease,
    pub root_rect:[f32;4],pub anchor_rect:[f32;4],pub token:u64,frame_rect:[f32;4],rows:usize,start:usize,
    revision:u64,focus:Item,edit:String,visual:PagedVisual,closing:bool,submitted:bool,close_sent:bool,
    pub last_stamp:Option<ViewStamp>,pub needs_sync:bool,
}
impl Popup{
    pub fn open(h:&HeaderRender,column:&str,field:&str,root:&str,lease:NativeLease,root_rect:[f32;4],
        anchor_rect:[f32;4],visual:PagedVisual)->Option<Self>{
        if !lease.interactive||!h.scope.instance.path.is_empty(){return None}
        let finite=finite_profile(projection(&h.header,column)?);
        let (frame_rect,rows)=bounds(root_rect,anchor_rect,finite)?;
        let p=visual.panel.as_ref()?;
        if p.finite!=finite{return None}
        if p.scope!=h.scope||p.pair!=h.pair||p.column!=column||p.retired||p.session==0{return None}
        Some(Self{scope:h.scope.clone(),pair:h.pair,column:column.into(),field:field.into(),root:root.into(),
            lease,root_rect,anchor_rect,frame_rect,rows,start:0,token:p.session,revision:1,
            focus:Item::Control(if p.pending{Control::Cancel}else{Control::SearchField}),edit:p.search.clone(),visual,closing:false,submitted:false,
            close_sent:false,last_stamp:None,needs_sync:true})
    }
    pub fn fits(root:[f32;4],anchor:[f32;4],finite:bool)->bool{bounds(root,anchor,finite).is_some()}
    pub fn key(&self)->String{format!("{}-paged-{}",self.field,self.token)}
    pub fn list_key(&self)->String{format!("{}-list",self.key())}
    fn item_key(&self,i:&Item)->String{
        let k=self.key();match i{
            Item::Toggle(v)=>format!("{k}-toggle-{}",stable_suffix(v)),
            Item::Expand(v)=>format!("{k}-expand-{}",stable_suffix(v)),
            Item::Control(c)=>format!("{k}-{}",match c{Control::SearchField=>"search-field",Control::Search=>"search",
                Control::Back=>"back",Control::Prev=>"prev",Control::Next=>"next",Control::Apply=>"apply",
                Control::Clear=>"clear",Control::None=>"none",Control::Cancel=>"cancel",Control::AllCurrent=>"all-current"}),
        }
    }
    pub fn focus_key(&self)->String{self.item_key(&self.focus)}
    pub fn focused_target(&self)->Target{self.target(self.focus.clone())}
    fn target(&self,item:Item)->Target{Target::Local{token:self.token,revision:self.revision,item}}
    pub fn current(&self,h:&HeaderRender)->bool{self.scope==h.scope&&self.pair==h.pair&&projection(&h.header,&self.column).is_some()}
    pub fn closing(&self)->bool{self.closing}
    pub fn submitted(&self)->bool{self.submitted}
    pub fn request_close(&mut self)->bool{
        if self.closing||self.submitted{return false}
        self.closing=true;self.needs_sync=true;true
    }
    pub fn take_close(&mut self)->bool{if self.closing&&!self.close_sent&&!self.submitted{self.close_sent=true;true}else{false}}
    pub fn mark_submitted(&mut self){self.submitted=true;self.needs_sync=true;}
    pub fn settled(&self)->bool{self.visual.panel.as_ref().is_none_or(|p|p.retired&&!p.pending&&!self.visual.action_held)}
    fn bump(&mut self)->bool{if let Some(n)=self.revision.checked_add(1){self.revision=n;true}else{self.request_close();false}}
    pub fn observe(&mut self,v:PagedVisual)->bool{
        let exact=v.panel.as_ref().is_some_and(|p|p.session==self.token&&p.scope==self.scope&&p.pair==self.pair&&p.column==self.column&&p.finite==self.panel().finite);
        if !exact{self.request_close();return false}
        // Receipt already delivered: retain the exact old presentation, but
        // enabled() independently disables every local source marker. The
        // actor's held/retired visual never replaces this proof before ACK.
        if self.submitted&&v.action_held{return false}
        if self.visual==v{return false}
        let old=self.visual.panel.as_ref().and_then(|p|p.publication.as_ref());
        let new=v.panel.as_ref().and_then(|p|p.publication.as_ref());
        if old!=new{self.start=0;self.focus=Item::Control(Control::SearchField);}
        self.visual=v;self.bump();true
    }
    fn panel(&self)->&crate::owner_header::facet_paged_model::wire::PagedPanel{self.visual.panel.as_ref().expect("exact live panel")}
    fn enabled(&self,i:&Item)->bool{
        if self.submitted||self.closing||self.panel().retired{return false}
        let p=self.panel();
        match i{
            Item::Control(Control::Cancel)=>true,
            Item::Control(Control::SearchField)=>p.can_search,
            Item::Control(Control::Search)=>p.can_search&&self.edit!=p.search,
            Item::Control(Control::Back)=>p.back,Item::Control(Control::Prev)=>p.previous,
            Item::Control(Control::Next)=>p.next,Item::Control(Control::Apply)=>p.apply,
            Item::Control(Control::Clear)=>p.clear,Item::Control(Control::None)=>p.none,Item::Control(Control::AllCurrent)=>p.finite&&p.all_current,
            Item::Toggle(k)=>p.nodes.iter().skip(self.start).take(self.rows).any(|n|n.key==*k&&n.toggle),
            Item::Expand(k)=>p.nodes.iter().skip(self.start).take(self.rows).any(|n|n.key==*k&&n.expand),
        }
    }
    pub fn token_match(&self,t:&Target,h:&crate::owner_header::Header)->bool{
        projection(h,&self.column).is_some()&&match t{Target::Open{..}=>false,Target::Local{token,revision,item}=>
            *token==self.token&&*revision==self.revision&&self.enabled(item)}
    }
    pub fn command(&mut self,t:&Target,h:&crate::owner_header::Header)->Option<Command>{
        if !self.token_match(t,h){return None}
        let Target::Local{item,..}=t else{return None};
        self.focus=item.clone();
        let p=self.panel();
        Some(match item{
            Item::Control(Control::SearchField)=>Command::Local,
            Item::Control(Control::Cancel)=>Command::Close,
            Item::Control(Control::Search)=>Command::Query(PagedQuery::Search(self.edit.clone())),
            Item::Control(Control::Back)=>Command::Query(PagedQuery::Back),
            Item::Control(Control::Prev)=>Command::Query(PagedQuery::Previous),
            Item::Control(Control::Next)=>Command::Query(PagedQuery::Next),
            Item::Control(Control::Apply)=>Command::Action(WitnessIntent::Selection),
            Item::Control(Control::Clear)=>Command::Action(WitnessIntent::Clear),
            Item::Control(Control::None)=>Command::Action(WitnessIntent::MatchNone),
            Item::Control(Control::AllCurrent)=>Command::Action(WitnessIntent::AllCurrent),
            Item::Toggle(k)=>Command::Toggle(PagedGesture{page:p.publication.clone()?,key:k.clone(),desired:p.nodes.iter().find(|n|n.key==*k)?.desired,revision:self.visual.revision}),
            Item::Expand(k)=>Command::Query(PagedQuery::Expand{page:p.publication.clone()?,key:k.clone()}),
        })
    }
    pub fn worker_revision(&self)->u64{self.visual.revision}
    pub fn move_window(&mut self,delta:i32)->bool{
        if self.submitted||self.closing||self.panel().pending||delta==0{return false}
        let max=self.panel().nodes.len().saturating_sub(self.rows);
        let n=if delta<0{self.start.saturating_sub(delta.unsigned_abs()as usize)}else{(self.start+delta as usize).min(max)};
        if n==self.start{return false}
        self.start=n;self.focus=Item::Control(Control::SearchField);self.bump()
    }
    pub fn search_focused(&self)->bool{self.focus==Item::Control(Control::SearchField)&&self.enabled(&self.focus)}
    pub fn append_search(&mut self,value:&str)->bool{
        if !self.search_focused()||value.is_empty()||value.chars().any(|c|c.is_control()){return false}
        let mut next=self.edit.clone();next.push_str(value);
        if next.chars().count()>256||next.encode_utf16().count()>512||next.len()>1024{return false}
        self.edit=next;self.bump()
    }
    pub fn backspace(&mut self)->bool{if !self.search_focused()||self.edit.pop().is_none(){return false}self.bump()}
    pub fn search_target(&self)->Target{self.target(Item::Control(Control::Search))}
    fn focus_items(&self)->Vec<Item>{
        let mut v=vec![Item::Control(Control::SearchField),Item::Control(Control::Search),Item::Control(Control::Back)];
        for n in self.panel().nodes.iter().skip(self.start).take(self.rows){
            v.push(Item::Toggle(n.key.clone()));v.push(Item::Expand(n.key.clone()));
        }
        v.extend([Control::Prev,Control::Next,Control::Apply,Control::Clear,Control::None,Control::Cancel].map(Item::Control));
        if self.panel().finite{v.push(Item::Control(Control::AllCurrent))}
        v.retain(|i|self.enabled(i));v
    }
    pub fn navigate(&mut self,name:&str,shift:bool)->bool{
        if self.closing||self.submitted{return false}
        let v=self.focus_items();if v.is_empty(){return false}
        if matches!(name,"PageUp"|"PageDown"){return self.move_window(if name=="PageUp"{-(self.rows as i32)}else{self.rows as i32})}
        let i=v.iter().position(|x|x==&self.focus).unwrap_or(0);
        let n=match name{"ArrowUp"|"ArrowLeft"=>i.saturating_sub(1),"ArrowDown"|"ArrowRight"=>(i+1).min(v.len()-1),
            "Home"=>0,"End"=>v.len()-1,"Tab"=>if shift{(i+v.len()-1)%v.len()}else{(i+1)%v.len()},_=>return false};
        self.focus=v[n].clone();self.bump()
    }
    fn button(&self,s:&WindowState,h:&HeaderRender,i:Item,title:&str,w:f32,style:TextStyle)->El{
        let t=s.theme.palette();let key=self.item_key(&i);let enabled=self.enabled(&i);
        let e=el().key(key.clone()).size(w,ROW).padding(3.).clip_rounded(0.).center_y()
            .fill(Color::srgb(if self.focus==i{t.selected}else{t.panel})).border(1.,Color::srgb(t.edge))
            .role("button").label(title.to_owned()).help(title.to_owned())
            .child(text(title).font(style).color(Color::srgb(if enabled{t.ink}else{t.muted})).truncate().inert().a11y_hidden());
        if enabled{mark_target(e,h,key,super::Target::Paged(self.target(i))).focusable(true)}else{e.disabled(true).focusable(false)}
    }
    pub fn render(&self,s:&WindowState,h:&HeaderRender,style:TextStyle)->El{
        let t=s.theme.palette();let [x,y,w,height]=self.frame_rect;let iw=w-12.;let panel=self.panel();
        let title=panel.parent.as_deref().unwrap_or("Filter values");
        let field=if self.edit.is_empty(){"Search values"}else{self.edit.as_str()};
        // Retained raster clip quantizes to physical pixels. At 144 DPI an
        // odd DIP boundary can crop the first complete marker by half a pixel.
        // Keep all actual interactive row rectangles inside the list crop,
        // including the first/last visible rows and both disjoint targets.
        // No tolerance/waiver in current Drawn or complete aperture proofs.
        let inset=2.;let lw=iw-2.*inset;
        let mut list=col().key(self.list_key()).size(iw,self.rows as f32*ROW+2.*inset).padding(inset)
            .gap(0.).clip_rounded(0.).fill(Color::srgb(t.field));
        for n in panel.nodes.iter().skip(self.start).take(self.rows){
            let item=Item::Toggle(n.key.clone());let key=self.item_key(&item);let enabled=self.enabled(&item);
            let caption=format!("{}{}",n.caption,n.count.map_or(String::new(),|v|format!(" ({v})")));
            let label=if n.state==RuleState::Mixed{format!("{caption} (partially selected)")}else{caption.clone()};
            let a=if n.expand{32.}else{0.};
            let mut checked=crate::rune_renderer::check_mark(n.state==RuleState::Included,ROW,t);
            if n.state==RuleState::Mixed{checked=checked.child(el().absolute(4.,8.).size(10.,2.).fill(Color::srgb(t.check)))}
            let mut e=el().key(key.clone()).size(lw-a,ROW).clip_rounded(0.)
                .fill(Color::srgb(if self.focus==item{t.selected}else{t.field})).role("checkbox").label(label.clone()).help(label)
                .focus_ring(1.,0.,Color::srgb(t.focus)).child(checked.inert().a11y_hidden())
                .child(text(caption).absolute(23.,3.).size((lw-a-26.).max(0.),ROW-6.).font(style)
                    .color(Color::srgb(if enabled{t.ink}else{t.muted})).truncate().inert().a11y_hidden());
            if n.state!=RuleState::Mixed{e=e.checked(n.state==RuleState::Included)}
            let e=if enabled{mark_target(e,h,key,super::Target::Paged(self.target(item))).focusable(true)}else{e.read_only(true).disabled(true).focusable(false)};
            let mut r=row().size(lw,ROW).gap(0.).child(e);
            if n.expand{r=r.child(self.button(s,h,Item::Expand(n.key.clone()),">",a,style));}
            list=list.child(r)
        }
        if panel.nodes.is_empty(){list=list.child(el().size(lw,ROW).padding(3.)
            .child(text(if panel.pending{"Loading values..."}else{"No values available"}).font(style).color(Color::srgb(t.muted)).inert()));}
        let head=el().size(iw,HEAD).padding(3.).clip_rounded(0.).child(text(title).font(style).color(Color::srgb(t.ink)).truncate().inert());
        let search=row().size(iw,ROW).gap(2.).child(self.button(s,h,Item::Control(Control::SearchField),field,iw-70.,style))
            .child(self.button(s,h,Item::Control(Control::Search),"Search",68.,style));
        let nav=row().size(iw,ROW).gap(2.)
            .child(self.button(s,h,Item::Control(Control::Back),"Back",(iw-4.)/3.,style))
            .child(self.button(s,h,Item::Control(Control::Prev),"Previous",(iw-4.)/3.,style))
            .child(self.button(s,h,Item::Control(Control::Next),"Next",(iw-4.)/3.,style));
        let controls=row().size(iw,ROW).gap(2.)
            .child(self.button(s,h,Item::Control(Control::Apply),"Apply",(iw-6.)/4.,style))
            .child(self.button(s,h,Item::Control(Control::Clear),"Clear",(iw-6.)/4.,style))
            .child(self.button(s,h,Item::Control(Control::None),"None",(iw-6.)/4.,style))
            .child(self.button(s,h,Item::Control(Control::Cancel),"Cancel",(iw-6.)/4.,style));
        let popup=col().key(self.key()).absolute(x,y).size(w,height).padding(6.).gap(4.).raise().clip_rounded(4.)
            .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("dialog").label("Filter values")
            .on_press(|_:&mut WindowState|{}).focusable(false).child(head).child(search).child(nav).child(list).child(controls);
        if self.panel().finite{popup.child(self.button(s,h,Item::Control(Control::AllCurrent),"All current",iw,style))}else{popup}
    }
}
