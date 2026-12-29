// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Bounded complete, flat, owner-authoritative distinct-value popup.
//! No database access, per-checkbox owner callback, stock action, or
//! conversion of an incomplete page into "all". Local draft only.
use super::*;
use crate::{host::ViewStamp,owner_cell::NativeLease,owner_header::{
    FilterCommitted,FilterCriterion,FilterOperator,FilterProjection,
    DistinctValues,FacetMode,FacetRule,FacetSelection,FacetSelector,
    facet::{FacetIntent,FacetNode,FacetPage,FacetPublicationId,FacetState,FacetTerminalKind,FacetToken,FacetWitness}
}};
use std::collections::BTreeSet;

const ROW:f32=24.;
const HEAD:f32=28.;
const PAGER:f32=24.;
const FOOT:f32=28.;
const PAD:f32=6.;
const GAP:f32=4.;
const FIXED:f32=HEAD+PAGER+FOOT+2.*PAD+3.*GAP;

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) enum Control{Apply,Clear,None,Cancel,Prev,Next}

#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Item{Node(String),Control(Control)}

#[derive(Clone,Debug,PartialEq,Eq)]
pub(super) enum Target{
    Open{column:String,field:String,root:String},
    Local{token:u64,revision:u64,item:Item},
}

pub(super) fn projection<'a>(h:&'a crate::owner_header::Header,column:&str)->Option<&'a FilterProjection>{
    let p=h.column(column).filter(|c|c.visible)?.inline_filter.as_ref()?;
    let m=p.distinct_values.as_ref()?;
    // First visible wave promises all three complete-flat modes only.
    if p.date_picker.is_some()||matches!(&p.committed,FilterCommitted::Opaque)||
        !m.allow_include||!m.allow_exclude||!m.allow_match_none{return None}
    Some(p)
}

pub(super) fn can_fit(host:[f32;2])->bool{
    host[0].is_finite()&&host[1].is_finite()&&host[0]>=248.&&host[1]>=FIXED+2.*ROW+8.
}

fn bounds(root:[f32;4],anchor:[f32;4])->Option<([f32;4],usize)>{
    let [rx,ry,rw,rh]=root;let [ax,ay,aw,ah]=anchor;
    if !can_fit([rw,rh])||!root.iter().chain(anchor.iter()).all(|v|v.is_finite())||
        aw<=0.||ah<=0.||ax<rx||ay<ry||ax+aw>rx+rw||ay+ah>ry+rh{return None}
    let w=(rw-8.).min(360.);let rows=(((rh-8.).min(420.)-FIXED)/ROW).floor() as usize;
    let rows=rows.min(12);
    if rows<2{return None}
    let h=FIXED+rows as f32*ROW;let x=(ax-rx).clamp(4.,rw-w-4.);
    let below=ay-ry+ah+4.;let above=ay-ry-h-4.;
    let y=if below+h<=rh-4.{below}else if above>=4.{above}else{below.clamp(4.,rh-h-4.)};
    Some(([x,y,w,h],rows))
}

fn member(s:Option<&FacetSelection>,selector:&FacetSelector)->bool{
    s.map_or(true,|s|s.rules.binary_search_by(|r|r.selector.canonical_cmp(selector)).ok()
        .map_or(s.mode==FacetMode::Exclude,|i|s.rules[i].include))
}

#[derive(Clone,Debug)]
struct Draft{
    base:Option<FacetSelection>,value:FacetSelection,touched:BTreeSet<String>,max_rules:usize,units:usize,
}
impl Draft{
    fn new(p:&FilterProjection,m:&DistinctValues)->Option<Self>{
        let base=match &p.committed{
            FilterCommitted::Absent=>None,
            FilterCommitted::Exact{criterion}=>Some(criterion.selection.as_ref()?.clone()),
            FilterCommitted::Opaque=>return None,
        };
        let value=match &base{
            None=>FacetSelection{mode:FacetMode::Exclude,grouping_id:m.grouping_id.clone(),rules:vec![]},
            Some(b) if b.mode==FacetMode::MatchNone=>FacetSelection{mode:FacetMode::Include,grouping_id:m.grouping_id.clone(),rules:vec![]},
            Some(b)=>b.clone(),
        };
        let units=Self::rule_units(&value)?;
        Some(Self{base,value,touched:BTreeSet::new(),max_rules:m.max_rules as usize,units})
    }
    fn selected(&self,n:&FacetNode)->bool{member(Some(&self.value),&n.selector)}
    fn rule_units(v:&FacetSelection)->Option<usize>{
        let mut total=v.grouping_id.encode_utf16().count();
        for r in &v.rules{r.selector.count_text(&mut total).ok()?}
        Some(total)
    }
    fn can_toggle(&self,n:&FacetNode)->bool{
        if !n.enabled{return false}
        // Removing a rule is always smaller. Adding uses the model's exact
        // finite rule/text cap; no per-row clone of an up-to-512-item draft.
        if (!self.selected(n))==(self.value.mode==FacetMode::Exclude){return true}
        let mut units=self.units;
        self.value.rules.len()<self.max_rules&&n.selector.count_text(&mut units).is_ok()&&units<=262_144
    }
    fn toggle(&mut self,n:&FacetNode)->bool{
        if !self.can_toggle(n){return false}
        let next=!self.selected(n);let base=member(self.base.as_ref(),&n.selector);
        let mut rules=self.value.rules.clone();
        let place=rules.binary_search_by(|r|r.selector.canonical_cmp(&n.selector));
        // The mode never flips when a leaf is toggled. An empty Include or
        // Exclude is a transient draft only, never a published criterion.
        if next==(self.value.mode==FacetMode::Exclude){
            if let Ok(i)=place{rules.remove(i);}
        }else{
            let r=FacetRule{selector:n.selector.clone(),include:next};
            match place{Ok(i)=>rules[i]=r,Err(i)=>rules.insert(i,r)}
        }
        if rules.len()>self.max_rules{return false}
        let mut candidate=self.value.clone();candidate.rules=rules;
        if !candidate.rules.is_empty()&&candidate.validate().is_err(){return false}
        let Some(units)=Self::rule_units(&candidate)else{return false};self.units=units;self.value=candidate;
        if next==base{self.touched.remove(&n.key);}else{self.touched.insert(n.key.clone());}
        true
    }
    fn has_selection(&self)->bool{!self.touched.is_empty()&&!self.value.rules.is_empty()}
    fn selection(&self)->Option<FacetSelection>{
        (self.has_selection()&&self.value.validate().is_ok()).then(||self.value.clone())
    }
    fn global_allowed(&self,page:&FacetPage,next:Option<&FacetSelection>)->bool{
        page.nodes.iter().all(|n|n.enabled||member(self.base.as_ref(),&n.selector)==member(next,&n.selector))
    }
}

pub(super) struct Popup{
    pub scope:Scope,pub pair:PairStamp,pub column:String,pub field:String,pub root:String,
    pub lease:NativeLease,pub root_rect:[f32;4],pub anchor_rect:[f32;4],pub frame_rect:[f32;4],pub token:u64,
    meta:DistinctValues, draft:Draft,revision:u64,request:Option<FacetToken>,floor:u64,
    page:Option<(FacetPublicationId,FacetPage)>, rows:usize,start:usize,focus:Item,
    status:Status, closing:bool, pub last_stamp:Option<ViewStamp>, pub needs_sync:bool,
    last_cancel:Option<(FacetToken,u8)>,settled:bool,submitted:bool,
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
enum Status{Loading,Ready,Unavailable,Closing}

impl Popup{
    pub fn open(h:&HeaderRender,column:&str,field:&str,root:&str,lease:NativeLease,root_rect:[f32;4],
        anchor_rect:[f32;4],token:u64,floor:u64)->Option<Self>{
        if token==0||!lease.interactive||!h.scope.instance.path.is_empty(){return None}
        let p=projection(&h.header,column)?;let meta=p.distinct_values.as_ref()?.clone();
        let draft=Draft::new(p,&meta)?;let (frame_rect,rows)=bounds(root_rect,anchor_rect)?;
        Some(Self{scope:h.scope.clone(),pair:h.pair,column:column.into(),field:field.into(),root:root.into(),
            lease,root_rect,anchor_rect,frame_rect,token,meta,draft,revision:1,request:None,floor,
            page:None,rows,start:0,focus:Item::Control(Control::Cancel),status:Status::Loading,
            closing:false,last_stamp:None,needs_sync:true,last_cancel:None,settled:false,submitted:false})
    }
    pub fn key(&self)->String{format!("{}-facet-{}",self.field,self.token)}
    pub fn list_key(&self)->String{format!("{}-list",self.key())}
    fn item_key(&self,i:&Item)->String{
        let k=self.key();match i{
            Item::Node(key)=>format!("{k}-value-{}",stable_suffix(key)),
            Item::Control(c)=>format!("{k}-{}",match c{Control::Apply=>"apply",Control::Clear=>"clear",Control::None=>"none",
                Control::Cancel=>"cancel",Control::Prev=>"prev",Control::Next=>"next"}),
        }
    }
    pub fn focus_key(&self)->String{self.item_key(&self.focus)}
    pub fn focused_target(&self)->Target{self.target(self.focus.clone())}
    fn target(&self,item:Item)->Target{Target::Local{token:self.token,revision:self.revision,item}}
    pub fn current(&self,h:&HeaderRender)->bool{
        self.scope==h.scope&&self.pair==h.pair&&projection(&h.header,&self.column)
            .and_then(|p|p.distinct_values.as_ref())==Some(&self.meta)
    }
    fn valid_request(&self,t:&FacetToken)->bool{
        t.scope==self.scope&&t.pair==self.pair&&t.column==self.column&&t.grouping_id==self.meta.grouping_id&&
            t.catalog_revision==self.meta.catalog_revision&&t.catalog_fingerprint==self.meta.catalog_fingerprint&&t.nonce>self.floor&&
            self.request.as_ref().is_none_or(|old|old==t)
    }
    fn bump(&mut self)->bool{
        let Some(n)=self.revision.checked_add(1)else{self.request_close();return false};self.revision=n;true
    }
    pub fn prior_floor(v:&FacetState)->Option<u64>{
        if v.pending.is_some()||v.publication.is_some()||v.terminal.is_some(){return None}
        Some(v.last_ack.as_ref().map_or(0,|a|a.token.nonce))
    }
    pub fn request_close(&mut self)->bool{
        if self.closing||self.submitted{return false}
        self.closing=true;self.status=Status::Closing;self.needs_sync=true;self.focus=Item::Control(Control::Cancel);true
    }
    pub fn closing(&self)->bool{self.closing}
    pub fn settled(&self)->bool{self.settled}
    pub fn submitted(&self)->bool{self.submitted}
    pub fn mark_submitted(&mut self){self.submitted=true;self.needs_sync=true;}
    /// This is an actual worker status read outside compose. Only a positive
    /// adopted page with the exact read terminal ACK may furnish local rows.
    /// Once a token is observed, never substitute a second token or old page.
    pub fn observe(&mut self,v:FacetState,adopted:Option<(FacetPublicationId,FacetPage)>)->bool{
        if v.scope!=self.scope||v.pair!=self.pair{
            let changed=self.request_close();self.settled=true;return changed
        }
        let token=v.pending.as_ref().map(|p|&p.token).or_else(||v.publication.as_ref().map(|p|&p.identity.token))
            .or_else(||v.terminal.as_ref().map(|t|&t.token)).or_else(||v.last_ack.as_ref().map(|a|&a.token));
        if self.submitted{
            // The actual root action pins the adopted page until definitive
            // terminal. Keep the existing displayed proof unchanged while
            // the owner claim may still be waiting for its posted turn.
            self.settled=v.pending.is_none()&&v.publication.is_none()&&v.terminal.is_none();
            return self.settled
        }
        let old_status=self.status;
        let mut changed=false;
        if let Some(t)=token.filter(|t|self.valid_request(t)){
            if self.request.is_none(){self.request=Some(t.clone());}
        }else if v.pending.is_some()||v.publication.is_some()||v.terminal.is_some(){
            return self.request_close()
        }
        if self.closing{
            self.settled=v.pending.is_none()&&v.publication.is_none()&&v.terminal.is_none();
            return changed||self.settled
        }
        if let Some((id,page))=adopted{
            let exact=self.valid_request(&id.token)&&self.request.as_ref()==Some(&id.token)&&
                v.last_ack.as_ref().is_some_and(|t|t.kind==FacetTerminalKind::Resolved&&t.publication.as_ref()==Some(&id))&&
                v.pending.is_none()&&v.terminal.is_none()&&v.publication.as_ref().is_some_and(|p|p.identity==id&&
                    p.phase==crate::owner_header::facet::FacetPublicationPhase::Adopted)&&page.complete&&page.catalog_fingerprint==self.meta.catalog_fingerprint&&
                page.total as usize==page.nodes.len();
            if !exact{return self.request_close()}
            if let Some(old)=&self.page{if old.0!=id||old.1!=page{return self.request_close()}}
            else{
                self.focus=page.nodes.iter().find(|n|self.draft.can_toggle(n)).map_or(Item::Control(Control::Cancel),|n|Item::Node(n.key.clone()));
                self.page=Some((id,page));changed=true;
                self.reveal_focus();self.bump();
            }
            self.status=Status::Ready;
        }else if self.page.is_some(){
            // Worker no longer exposes the adopted page: do not keep a
            // stale local selection even if the displayed body is unchanged.
            return self.request_close()
        }else if v.pending.is_none()&&v.publication.is_none()&&
            (self.request.is_some()||v.terminal.is_none()){
            self.status=Status::Unavailable;
        }
        changed||old_status!=self.status
    }
    /// One negative-only request per exact observed lifecycle phase. No
    /// automatic repeat of an indeterminate call. A new adopted or pending
    /// phase can independently be retired after the old call settles.
    pub fn cancel_candidate(&mut self,v:&FacetState)->Option<FacetToken>{
        if !self.closing||v.terminal.is_some(){return None}
        let (t,phase)=if let Some(p)=&v.pending{(&p.token,match p.phase{
            crate::owner_header::facet::FacetPendingPhase::Offered=>1,
            crate::owner_header::facet::FacetPendingPhase::Executing=>2})}
            else if let Some(p)=&v.publication{(&p.identity.token,match p.phase{
            crate::owner_header::facet::FacetPublicationPhase::PendingAdoption=>3,
            crate::owner_header::facet::FacetPublicationPhase::Adopted=>4})}
            else{return None};
        if !self.valid_request(t)||self.request.as_ref()!=Some(t)||self.last_cancel.as_ref()==Some(&(t.clone(),phase)){return None}
        self.last_cancel=Some((t.clone(),phase));Some(t.clone())
    }
    fn nodes(&self)->&[FacetNode]{self.page.as_ref().map_or(&[],|(_,p)|p.nodes.as_slice())}
    fn visible_node(&self,key:&str)->Option<&FacetNode>{
        self.nodes().iter().skip(self.start).take(self.rows).find(|n|n.key==key&&self.draft.can_toggle(n))
    }
    fn reveal_focus(&mut self){
        if let Item::Node(key)=&self.focus{
            if let Some(i)=self.nodes().iter().position(|n|n.key==*key){
                if i<self.start{self.start=i}else if i>=self.start+self.rows{self.start=i+1-self.rows}
            }
        }
        self.start=self.start.min(self.nodes().len().saturating_sub(self.rows));
    }
    fn control_allowed(&self,c:Control,h:&HeaderRender)->bool{
        if self.closing{return false}
        if c==Control::Cancel{return true}
        if self.status!=Status::Ready{return false}
        let Some((_,page))=&self.page else{return false};
        let Some(p)=projection(&h.header,&self.column)else{return false};
        (match c{
            Control::Apply=>self.draft.has_selection(), // actual action validates exact typed criterion again
            Control::Clear=>p.can_clear()&&self.draft.global_allowed(page,None),
            Control::None=>self.meta.allow_match_none, // exact action validated below
            Control::Prev=>self.start>0,
            Control::Next=>self.start+self.rows<page.nodes.len(),
            Control::Cancel=>true,
        })&&if c==Control::None{
            let s=FacetSelection{mode:FacetMode::MatchNone,grouping_id:self.meta.grouping_id.clone(),rules:vec![]};
            self.draft.global_allowed(page,Some(&s))&&p.validate_apply(&self.column,&self.criterion(s)).is_ok()
        }else{true}
    }
    fn criterion(&self,s:FacetSelection)->FilterCriterion{
        FilterCriterion{paged_selection:None,column:self.column.clone(),operator:FilterOperator::FacetSet,values:vec![],selection:Some(s)}
    }
    pub fn token_match(&self,t:&Target,h:&HeaderRender)->bool{
        if self.closing||!self.current(h){return false}
        match t{
            Target::Open{..}=>false,
            Target::Local{token,revision,item} if *token==self.token&&*revision==self.revision=>
                match item{Item::Node(k)=>self.status==Status::Ready&&self.visible_node(k).is_some(),
                    Item::Control(c)=>self.control_allowed(*c,h)},
            _=>false,
        }
    }
    pub fn move_window(&mut self,delta:isize)->bool{
        if self.closing||self.submitted||self.status!=Status::Ready{return false}
        let next=self.start.saturating_add_signed(delta).min(self.nodes().len().saturating_sub(self.rows));
        if next==self.start{return false}
        self.start=next;
        let focused_visible=matches!(&self.focus,Item::Node(k) if self.visible_node(k).is_some());
        if !focused_visible{self.focus=self.nodes().iter().skip(self.start).take(self.rows).find(|n|self.draft.can_toggle(n))
            .map_or(Item::Control(Control::Cancel),|n|Item::Node(n.key.clone()));}
        self.bump()
    }
    pub fn local_change(&mut self,t:&Target,h:&HeaderRender)->bool{
        if self.submitted||!self.token_match(t,h){return false}
        let Target::Local{item,..}=t else{return false};
        match item{
            Item::Node(k)=>{let Some(n)=self.visible_node(k).cloned()else{return false};
                if !self.draft.toggle(&n){return false}self.focus=item.clone();self.bump()},
            Item::Control(Control::Prev)=>self.move_window(-(self.rows as isize)),
            Item::Control(Control::Next)=>self.move_window(self.rows as isize),
            _=>false,
        }
    }
    pub fn action(&self,t:&Target,h:&HeaderRender)->Option<(Action,FacetWitness)>{
        if self.submitted||!self.token_match(t,h){return None}
        let Target::Local{item:Item::Control(c),..}=t else{return None};
        let (id,_)=self.page.as_ref()?;
        let (action,intent,keys)=match c{
            Control::Apply=>(Action::ApplyFilter{column:self.column.clone(),criterion:self.criterion(self.draft.selection()?)},
                FacetIntent::Selection,self.draft.touched.iter().cloned().collect()),
            Control::Clear=>(Action::ClearFilter{column:self.column.clone()},FacetIntent::Clear,vec![]),
            Control::None=>{
                let s=FacetSelection{mode:FacetMode::MatchNone,grouping_id:self.meta.grouping_id.clone(),rules:vec![]};
                (Action::ApplyFilter{column:self.column.clone(),criterion:self.criterion(s)},FacetIntent::MatchNone,vec![])},
            _=>return None,
        };
        if action.validate(&h.header).is_err(){return None}
        Some((action,FacetWitness{publication:id.clone(),draft_revision:self.revision,intent,touched_keys:keys}))
    }
    pub fn navigate(&mut self,key:&str,shift:bool,h:&HeaderRender)->bool{
        if self.closing||self.submitted||!self.current(h){return false}
        if key=="Tab"{
            let mut items=Vec::new();
            if let Some(n)=self.nodes().iter().skip(self.start).take(self.rows).find(|n|self.draft.can_toggle(n)){items.push(Item::Node(n.key.clone()));}
            for c in [Control::Apply,Control::Clear,Control::None,Control::Cancel]{
                if self.control_allowed(c,h){items.push(Item::Control(c))}
            }
            if items.is_empty(){return false}
            let index=items.iter().position(|i|i==&self.focus).or_else(||matches!(&self.focus,Item::Node(_)).then_some(0));
            let i=if shift{index.map_or(items.len()-1,|i|(i+items.len()-1)%items.len())}
                else{index.map_or(0,|i|(i+1)%items.len())};
            if self.focus==items[i]{return false}
            self.focus=items[i].clone();return self.bump()
        }
        if self.status!=Status::Ready||shift{return false}
        let nodes=self.nodes();
        let index=match &self.focus{Item::Node(k)=>nodes.iter().position(|n|n.key==*k),_=>None};
        let i=match key{
            "ArrowUp"=>nodes.iter().take(index.unwrap_or(nodes.len())).rposition(|n|self.draft.can_toggle(n)),
            "ArrowDown"=>nodes.iter().enumerate().skip(index.map_or(0,|i|i+1)).find(|(_,n)|self.draft.can_toggle(n)).map(|(i,_)|i),
            "Home"=>nodes.iter().position(|n|self.draft.can_toggle(n)),
            "End"=>nodes.iter().rposition(|n|self.draft.can_toggle(n)),
            "PageUp"=>{let pos=index.unwrap_or(self.start).saturating_sub(self.rows);nodes.iter().take(pos+1).rposition(|n|self.draft.can_toggle(n))
                .or_else(||nodes.iter().position(|n|self.draft.can_toggle(n)))},
            "PageDown"=>{let pos=index.unwrap_or(self.start).saturating_add(self.rows);nodes.iter().enumerate().skip(pos).find(|(_,n)|self.draft.can_toggle(n)).map(|(i,_)|i)
                .or_else(||nodes.iter().rposition(|n|self.draft.can_toggle(n)))},
            _=>None,
        };
        let Some(i)=i else{return false};let next=Item::Node(nodes[i].key.clone());
        if self.focus==next{return false}
        self.focus=next;self.reveal_focus();self.bump()
    }
    pub fn render(&self,s:&WindowState,h:&HeaderRender,style:TextStyle)->El{
        let t=s.theme.palette();let [x,y,w,height]=self.frame_rect;let key=self.key();let inner=w-2.*PAD;
        let label=h.header.column(&self.column).map_or("Filter",|c|c.caption.as_str());
        let title=format!("Filter values: {label}");
        let mut out=col().key(key.clone()).absolute(x,y).size(w,height).padding(PAD).gap(GAP).raise()
            .fill(Color::srgb(t.field)).border(1.,Color::srgb(t.edge)).clip_rounded(2.)
            .on_press(|_:&mut WindowState|{}).focusable(false).role("group").label(title.clone());
        out=out.child(el().size(inner,HEAD).center_y().clip_rounded(0.).padding(3.)
            .child(text(title.clone()).font(TextStyle{weight:600.,..style}).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()).help(title));
        let count=self.nodes().len();
        let range=if self.status==Status::Ready{
            if count==0{"No values".into()}else{format!("{}–{} of {}",self.start+1,(self.start+self.rows).min(count),count)}
        }else{match self.status{Status::Loading=>"Loading values…",Status::Unavailable=>"Values unavailable",Status::Closing=>"Closing…",Status::Ready=>""}.into()};
        let button=|c,label:&str,w:f32,height:f32|{
            let item=Item::Control(c);let k=self.item_key(&item);let enabled=self.control_allowed(c,h);
            let help=match c{Control::Apply=>"Apply selected filter values",Control::Clear=>"Clear filter: all values",
                Control::None=>"Apply filter: match no values",Control::Cancel=>"Cancel without source change",
                Control::Prev=>"Previous values",Control::Next=>"Next values"};
            let e=el().key(k.clone()).size(w,height).radius(2.).center().clip_rounded(2.)
                .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).role("button").label(help).help(help)
                .hover_fill(Color::srgb(t.hover)).focus_ring(1.,0.,Color::srgb(t.focus))
                .child(text(label).font(style).color(Color::srgb(if enabled{t.ink}else{t.muted})).truncate().inert().a11y_hidden());
            if enabled{mark_target(e,h,k,super::Target::Facet(self.target(item.clone()))).focusable(self.focus==item).tab_always(false)}
            else{e.disabled(true).read_only(true).focusable(false)}
        };
        out=out.child(row().size(inner,PAGER).gap(0.).center_y()
            .child(button(Control::Prev,"‹",28.,PAGER))
            .child(el().size(inner-56.,PAGER).center().clip_rounded(0.)
                .child(text(range).font(style).color(Color::srgb(t.muted)).truncate().inert().a11y_hidden()))
            .child(button(Control::Next,"›",28.,PAGER)));
        // A finite row-window is virtualization: only actual visible slices
        // of this immutable complete page are composed, never 512 hit nodes.
        // The right narrow track is a presentation scrollbar; pointer and
        // keyboard page buttons/wheel are the only scroll routes in this wave.
        let mut list=col().key(self.list_key()).size(inner-10.,self.rows as f32*ROW).gap(0.).clip_rounded(0.)
            .fill(Color::srgb(t.panel)).on_press(|_:&mut WindowState|{}).focusable(false).role("group").label("Distinct values");
        if self.status==Status::Ready{
            for (i,n) in self.nodes().iter().enumerate().skip(self.start).take(self.rows){
                let item=Item::Node(n.key.clone());let k=self.item_key(&item);let checked=self.draft.selected(n);let enabled=self.draft.can_toggle(n);
                let caption=if let Some(count)=n.row_count{format!("{} ({count})",n.caption)}else{n.caption.clone()};
                let e=el().key(k.clone()).size(inner-10.,ROW).clip_rounded(0.)
                    .fill(Color::srgb(if i%2==0{t.field}else{t.row_alt})).role("checkbox").label(caption.clone()).help(if n.enabled&&!enabled{format!("{caption} (selection limit reached)")}else{caption.clone()})
                    .checked(checked).focus_ring(1.,0.,Color::srgb(t.focus))
                    .child(crate::rune_renderer::check_mark(checked,ROW,t).inert().a11y_hidden())
                    .child(text(caption).absolute(23.,3.).size((inner-37.).max(0.),ROW-6.).font(style)
                        .color(Color::srgb(if enabled{t.ink}else{t.muted})).truncate().inert().a11y_hidden());
                list=list.child(if enabled{
                    mark_target(e,h,k,super::Target::Facet(self.target(item.clone()))).role("checkbox").checked(checked).focusable(self.focus==item).tab_always(false)
                }else{e.read_only(true).disabled(true).focusable(false)});
            }
        }
        let track_h=self.rows as f32*ROW;
        let mut track=el().size(10.,track_h).fill(Color::srgb(t.panel)).inert().a11y_hidden();
        if count>self.rows{
            let thumb=(track_h*self.rows as f32/count as f32).max(12.).min(track_h);
            let pos=(track_h-thumb)*self.start as f32/(count-self.rows)as f32;
            track=track.child(el().absolute(2.,pos).size(6.,thumb).radius(3.).fill(Color::srgb(t.edge)).inert().a11y_hidden());
        }
        out=out.child(row().size(inner,track_h).gap(0.).child(list).child(track));
        let bw=inner/4.;
        out.child(row().size(inner,FOOT).gap(0.)
            .child(button(Control::Apply,"Apply",bw,FOOT))
            .child(button(Control::Clear,"Clear",bw,FOOT))
            .child(button(Control::None,"None",bw,FOOT))
            .child(button(Control::Cancel,"Cancel",bw,FOOT)))
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::{FilterScalar,FilterProfile,Header,HeaderStamp,BodyStamp,Instance};
    use crate::data_nav::owner::Version;
    use crate::owner_header::facet::{FacetPending,FacetPendingPhase,FacetPublication,FacetPublicationPhase,FacetTerminalIdentity};
    use serde_json::json;
    fn view()->HeaderRender{
        let h:Header=serde_json::from_value(json!({
            "stamp":{"source":1,"columns":1,"filters":1,"order":1,"choices":1},
            "columns":[{"key":"i:1","caption":"Values","visible":true,"mandatory":false,"eligible":true,"visibility":true,
                "move":false,"sort":true,"filter_active":false,"filter_summary":"","width_dip":184,
                "inline_filter":{"clear_allowed":true,"committed":{"kind":"absent"},
                    "policy":{"editor":"facet","operators":["facet_set"],"value_kinds":["null","text"],"entry_mode":"explicit","delay_ms":0,"empty_policy":"reject"},
                    "distinct_values":{"grouping_id":"s:Z3JvdXA","catalog_revision":1,"catalog_fingerprint":"a".repeat(64),"grouping":"flat",
                        "allow_include":true,"allow_exclude":true,"allow_match_none":true,"max_rules":512}}}],
            "visible_order":["i:1"],"sort":[],"presets":[],"source_total":1,"allow_zero_visible":true,"allow_multi_sort":false,
            "owner_summary":"","inline_filter_profile":"b1"})).unwrap();
        h.validate().unwrap();assert_eq!(h.inline_filter_profile,Some(FilterProfile::B1));
        let scope=Scope{instance:Instance{root:"Grid".into(),path:vec![]},lease:1,owner_incarnation:1,attachment:2,document_generation:1};
        let pair=PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},body:BodyStamp{version:Version{generation:1,revision:2},data_epoch:2,source_epoch:1}};
        HeaderRender::new(scope,pair,h)
    }
    fn page()->FacetPage{
        serde_json::from_value(json!({"complete":true,"catalog_fingerprint":"a".repeat(64),"total":3,
            "nodes":[{"key":"s:YQ","selector":{"kind":"value","value":{"kind":"text","value":"a"}},"caption":"Same caption","enabled":true,"row_count":2},
                {"key":"s:bnVsbA","selector":{"kind":"value","value":{"kind":"null"}},"caption":"Same caption","enabled":false},
                {"key":"s:ZW1wdHk","selector":{"kind":"value","value":{"kind":"text","value":""}},"caption":"(Empty)","enabled":true,"row_count":0}]})).unwrap()
    }
    #[test]
    fn b2b_local_draft_fixed_complement_disabled_and_empty_never_alias_clear(){
        let h=view();let p=projection(&h.header,"i:1").unwrap();let m=p.distinct_values.as_ref().unwrap();let pg=page();
        let mut d=Draft::new(p,m).unwrap();
        assert_eq!(d.value.mode,FacetMode::Exclude);assert!(pg.nodes.iter().all(|n|d.selected(n)));
        assert!(!d.toggle(&pg.nodes[1]));assert!(d.touched.is_empty());
        assert!(d.toggle(&pg.nodes[0]));assert!(!d.selected(&pg.nodes[0]));assert!(d.selected(&pg.nodes[1]));
        assert!(d.toggle(&pg.nodes[2]));let s=d.selection().unwrap();
        assert_eq!(s.rules.len(),2);assert!(s.rules.iter().all(|r|!r.include));assert_eq!(s.rules[0].selector.value,FilterScalar::Text{value:"".into()});
        assert_eq!(d.touched.iter().cloned().collect::<Vec<_>>(),vec!["s:YQ".to_owned(),"s:ZW1wdHk".to_owned()]);
        let none=FacetSelection{mode:FacetMode::MatchNone,grouping_id:m.grouping_id.clone(),rules:vec![]};
        assert!(!d.global_allowed(&pg,Some(&none))); // disabled selected null cannot be silently changed
        assert!(d.toggle(&pg.nodes[0])&&d.toggle(&pg.nodes[2]));assert!(d.selection().is_none());assert!(d.touched.is_empty());
        let mut prior=p.clone();let hidden=FacetSelector{kind:pg.nodes[0].selector.kind,value:FilterScalar::Text{value:"not in current domain".into()}};
        prior.committed=FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,column:"i:1".into(),operator:FilterOperator::FacetSet,values:vec![],
            selection:Some(FacetSelection{mode:FacetMode::Include,grouping_id:m.grouping_id.clone(),rules:vec![FacetRule{selector:hidden.clone(),include:true}]})}};
        let mut d=Draft::new(&prior,m).unwrap();assert_eq!(d.value.mode,FacetMode::Include);assert!(d.toggle(&pg.nodes[0]));
        assert!(d.selection().unwrap().rules.iter().any(|r|r.selector==hidden));assert!(!d.global_allowed(&pg,None)); // disabled null prior false
        assert!(d.toggle(&pg.nodes[0]));assert!(d.selection().is_none());assert_eq!(d.value.rules.len(),1);
    }
    #[test]
    fn b2b_local_page_authority_requires_current_token_and_exact_ack(){
        let h=view();let lease=NativeLease{session:1,attachment:2,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true};
        let t=FacetToken{scope:h.scope.clone(),pair:h.pair,column:"i:1".into(),grouping_id:"s:Z3JvdXA".into(),
            catalog_revision:1,catalog_fingerprint:"a".repeat(64),nonce:2};
        let id=FacetPublicationId{token:t.clone(),serial:3};let pg=page();
        let mut p=Popup::open(&h,"i:1","field","root",lease,[0.,0.,320.,420.],[20.,50.,140.,20.],1,1).unwrap();
        let mut v=FacetState{scope:h.scope.clone(),pair:h.pair,pending:Some(FacetPending{token:t.clone(),phase:FacetPendingPhase::Offered}),
            publication:None,terminal:None,last_ack:None};
        p.observe(v.clone(),None);assert!(p.nodes().is_empty());assert!(!p.token_match(&p.target(Item::Node(pg.nodes[0].key.clone())),&h));
        v.pending=None;v.publication=Some(FacetPublication{identity:id.clone(),phase:FacetPublicationPhase::PendingAdoption});
        p.observe(v.clone(),None);assert!(p.nodes().is_empty());
        v.publication.as_mut().unwrap().phase=FacetPublicationPhase::Adopted;
        let term=FacetTerminalIdentity{token:t.clone(),kind:FacetTerminalKind::Resolved,publication:Some(id.clone())};
        v.terminal=Some(term.clone());p.observe(v.clone(),None);assert!(p.nodes().is_empty());
        v.terminal=None;v.last_ack=Some(term);assert!(p.observe(v.clone(),Some((id.clone(),pg.clone()))));
        let old=p.target(Item::Node(pg.nodes[0].key.clone()));assert!(p.token_match(&old,&h));
        assert!(!p.token_match(&p.target(Item::Node(pg.nodes[1].key.clone())),&h));
        assert!(p.local_change(&old,&h));assert!(!p.token_match(&old,&h));assert!(p.action(&p.target(Item::Control(Control::Apply)),&h).is_some());
        assert!(p.request_close());assert_eq!(p.cancel_candidate(&v),Some(t.clone()));assert_eq!(p.cancel_candidate(&v),None);
        let mut stale=h.clone();stale.pair.header.choices+=1;assert!(!p.current(&stale));
        let mut fresh=Popup::open(&h,"i:1","field","root",lease,[0.,0.,320.,420.],[20.,50.,140.,20.],2,2).unwrap();
        assert!(fresh.observe(v,Some((id,pg))));assert!(fresh.closing());
        assert!(!can_fit([240.,320.]));assert!(bounds([0.,0.,320.,420.],[280.,390.,30.,20.]).is_some());
    }
}
