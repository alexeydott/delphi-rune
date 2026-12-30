// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Held retained Rune renderer component for the paged owner actor.
//! No public header profile/FFI registration, no real HWND/input or owner I/O.
use super::*;
use rune::{Color,El,TextStyle,TextEdit,Align,Tx,Key,Runtime,Pick,el,row,col,text,text_input,edit_access_opt};
use serde_json::json;
const ROW:f32=24.;
const PAD:f32=6.;
const GAP:f32=4.;
const HEAD:f32=24.;
const SEARCH:f32=26.;
const BREAD:f32=24.;
const PAGER:f32=24.;
const FOOT:f32=28.;
const FIXED:f32=HEAD+SEARCH+BREAD+PAGER+FOOT+2.*PAD+5.*GAP;
const POP_KEY:&str="grouped-paged-popup";
const LIST_KEY:&str="grouped-paged-list";
const EDIT_KEY:&str="grouped-paged-search";
fn suffix(s:&str)->String{s.bytes().map(|b|format!("{b:02x}")).collect::<Vec<_>>().concat()}
#[derive(Clone,Debug,PartialEq,Eq)]
enum Target{Toggle(Marker,bool),Expand(Selector),Back,Search,Prev,Next,Apply,Clear,MatchNone,Cancel,AllCurrent}
#[derive(Clone,Debug,PartialEq,Eq)]
struct UiMarker{id:CatalogueId,revision:u64,key:String,target:Target}
#[derive(Clone,Debug)]
struct Submission{criterion:Option<CriterionWire>,witness:WitnessWire}
struct Panel{
    actor:HeldActor,size:(f32,f32),dark:bool,frame:[f32;4],rows:usize,offset:usize,
    edit:TextEdit,revision:u64,display:Option<PageResponseWire>,last_ack:Option<TerminalWire>,
    outbound:VecDeque<TokenWire>,submission:Option<Submission>,closing:bool,closed:bool,unavailable:bool,
    #[cfg(test)]foreign_cover:Option<[f32;4]>,
}
fn panel_bounds(size:(f32,f32),finite:bool)->Option<([f32;4],usize)>{
    let (w,h)=size;let fixed=FIXED+if finite{FOOT+GAP}else{0.};
    if !w.is_finite()||!h.is_finite()||w<248.||h<fixed+2.*ROW+8.{return None}
    let width=(w-8.).min(360.);let rows=(((h-8.).min(420.)-fixed)/ROW).floor()as usize;
    let rows=rows.min(11);if rows<2{return None}
    let height=fixed+rows as f32*ROW;
    Some(([(w-width)*0.5,4.,width,height],rows))
}
fn req(kind:&str,args:serde_json::Value)->Vec<u8>{
    let mut f=args.as_object().unwrap().clone();f.insert("kind".into(),json!(kind));
    serde_json::to_vec(&json!({"op":"paged_facet","paged_facet":f})).unwrap()
}
impl Panel{
    fn new(actor:HeldActor,size:(f32,f32),dark:bool)->Result<Self,Code>{
        let(frame,rows)=panel_bounds(size,actor.session.policy.finite_universe.is_some()).ok_or(UNSUPPORTED)?;
        let mut p=Self{actor,size,dark,frame,rows,offset:0,edit:TextEdit::new("").with_input_budget(rune::InputBudget::chars(256).user_input_only()),
            revision:1,display:None,last_ack:None,outbound:VecDeque::new(),submission:None,closing:false,closed:false,unavailable:false,
            #[cfg(test)]foreign_cover:None};
        p.query(None,String::new())?;Ok(p)
    }
    fn bump(&mut self)->Result<(),Code>{self.revision=self.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;Ok(())}
    fn idle(&self)->bool{!self.closing&&!self.closed&&self.submission.is_none()&&self.actor.session.idle().is_ok()}
    fn query(&mut self,parent:Option<Selector>,search:String)->Result<(),Code>{
        if !self.idle()||!self.outbound.is_empty(){return Err(BUSY)}
        let t=self.actor.query(&QueryWire{parent:parent.as_ref().map(SelectorWire::of),search})?;
        self.outbound.push_back(t);self.display=None;self.offset=0;self.unavailable=false;self.bump()
    }
    fn committed_search(&self)->&str{&self.actor.session.chain.query.search}
    fn search(&mut self)->Result<(),Code>{
        if self.edit.is_composing()||self.edit.text==self.committed_search(){return Err(STALE)}
        self.query(self.actor.session.chain.query.parent.clone(),self.edit.text.clone())
    }
    fn take_request(&mut self)->Option<TokenWire>{self.outbound.pop_front()}
    fn read_page(&mut self,p:&PublicationWire)->Result<(),Code>{
        let b=self.actor.exchange(&req("page",json!({"publication":p})),None)?.ok_or(STALE)?;
        let response:PageResponseWire=serde_json::from_slice(&b).map_err(|_|INVALID_SCHEMA)?;
        response.validate()?;if &response.publication!=p{return Err(STALE)}
        self.display=Some(response);self.offset=0;self.unavailable=false;self.bump()
    }
    // Actual typed actor readback outside compose. Only exact positive ACK can
    // supply the current page. No renderer-imagined owner data.
    fn observe(&mut self)->Result<(),Code>{
        let scope=self.actor.session.id.scope.clone();
        let b=self.actor.exchange(&req("state",json!({"scope":scope})),None)?.ok_or(STALE)?;
        let state:StateWire=serde_json::from_slice(&b).map_err(|_|INVALID_SCHEMA)?;state.validate()?;
        if self.closing{
            if state.pending.is_none()&&state.publication.is_none()&&state.terminal.is_none(){self.closed=true;self.bump()?}
            return Ok(())
        }
        if state.retired{self.closing=true;self.display=None;self.bump()?;return Ok(())}
        if state.pending.is_some()||state.publication.is_some()||state.terminal.is_some(){return Ok(())}
        if state.last_ack!=self.last_ack{
            self.last_ack=state.last_ack.clone();
            if let Some(end)=state.last_ack{
                if end.kind==TerminalKind::Resolved{
                    let p=end.publication.ok_or(INVALID_SCHEMA)?;self.read_page(&p)?;
                }else{self.display=None;self.offset=0;self.unavailable=true;self.bump()?;}
            }
        }
        Ok(())
    }
    fn cached_index(&self)->Option<usize>{
        let p=self.display.as_ref()?.publication.model().ok()?;
        self.actor.session.cache.iter().position(|c|c.publication==p)
    }
    fn prev(&mut self)->Result<(),Code>{
        if !self.idle(){return Err(BUSY)}
        let i=self.cached_index().filter(|i|*i>0).ok_or(STALE)?;
        let p=PublicationWire::of(&self.actor.session.cache[i-1].publication);self.read_page(&p)
    }
    fn next(&mut self)->Result<(),Code>{
        if !self.idle()||!self.outbound.is_empty(){return Err(BUSY)}
        if let Some(i)=self.cached_index(){
            if let Some(c)=self.actor.session.cache.get(i+1){let p=PublicationWire::of(&c.publication);return self.read_page(&p)}
        }
        let t=self.actor.next()?;self.outbound.push_back(t);self.display=None;self.offset=0;self.unavailable=false;self.bump()
    }
    fn total_nodes(&self)->usize{self.display.as_ref().map_or(0,|p|p.page.nodes.len())}
    fn scroll(&mut self,dy:f32)->Result<(),Code>{
        if !self.idle()||!dy.is_finite()||dy==0.{return Err(STALE)}
        let max=self.total_nodes().saturating_sub(self.rows);
        let next=if dy>0.{self.offset.saturating_sub(3)}else{(self.offset+3).min(max)};
        if next==self.offset{return Err(STALE)}self.offset=next;self.bump()
    }
    fn marker(&self,key:String,target:Target)->UiMarker{UiMarker{id:self.actor.session.id.clone(),revision:self.revision,key,target}}
    fn can_toggle(&self,m:&Marker,desired:bool)->bool{
        let s=&self.actor.session;
        if !s.editable||s.gestures.len()>=GESTURE_LIMIT{return false}
        let Some(revision)=s.revision.checked_add(1)else{return false};
        let Some(c)=s.cache.iter().find(|c|c.publication==m.publication)else{return false};
        let Some(n)=c.page.nodes.iter().find(|n|n.key==m.key&&n.selector==m.selector)else{return false};
        let Ok(rules)=changed_rules_for(&s.policy,&s.rules,s.mode,n,desired)else{return false};
        if rules==s.rules{return false}
        let bytes=s.gesture_bytes.saturating_add(Gesture{marker:m.clone(),node:n.clone(),desired,revision}.cost());
        s.id.cost().saturating_add(s.prior.as_ref().map_or(0,Predicate::cost))
            .saturating_add(escaped(&s.id.grouping_id)+rules_cost(&rules)+128)
            .saturating_add(bytes).saturating_add(1024).saturating_add(s.finite_transition_cost(&rules))<=PROOF_BYTES
    }
    fn enabled(&self,target:&Target)->bool{
        if self.closed{return false}
        if matches!(target,Target::Cancel){return !self.closing&&self.submission.is_none()}
        if !self.idle(){return false}
        match target{
            Target::Back=>self.actor.session.chain.query.parent.is_some(),
            Target::Search=>!self.edit.is_composing()&&self.edit.text!=self.committed_search()&&(Query{parent:None,search:self.edit.text.clone()}).valid(),
            Target::Prev=>self.cached_index().is_some_and(|i|i>0),
            Target::Next=>self.cached_index().is_some_and(|i|i+1<self.actor.session.cache.len())||!self.actor.session.chain.complete,
            Target::Apply=>{
                let s=&self.actor.session;
                s.editable&&!s.rules.is_empty()&&!s.gestures.is_empty()&&
                    s.prior.as_ref().is_none_or(|p|p.mode!=s.mode||p.rules!=s.rules)
            },
            Target::Clear=>self.actor.session.explicit_reset(Desired::Clear).is_ok(),
            Target::MatchNone=>self.actor.session.explicit_reset(Desired::MatchNone).is_ok(),
            Target::AllCurrent=>self.display.is_some()&&self.actor.session.all_current().is_ok(),
            Target::Expand(s)=>s.branch()&&self.display.as_ref().is_some_and(|p|p.page.nodes.iter().any(|n|n.selector.model(self.actor.session.id.grouping).ok().as_ref()==Some(s))),
            Target::Toggle(m,desired)=>{
                let Some(display)=&self.display else{return false};
                display.publication.model().ok().as_ref()==Some(&m.publication)&&self.can_toggle(m,*desired)
            },
            Target::Cancel=>false,
        }
    }
    fn submit(&mut self,desired:Target)->Result<(),Code>{
        let proof=match desired{
            Target::Apply=>self.actor.session.apply_selection()?,
            Target::Clear=>self.actor.session.explicit_reset(Desired::Clear)?,
            Target::MatchNone=>self.actor.session.explicit_reset(Desired::MatchNone)?,
            Target::AllCurrent=>self.actor.session.all_current()?,_=>return Err(INVALID_SCHEMA)
        };
        let witness=WitnessWire::of(&proof);witness.validate_shape()?;
        let criterion=match &proof.desired{
            Desired::Selection(p)|Desired::AllCurrent(p)=>Some(CriterionWire{column:proof.id.column.clone(),operator:"facet_set".into(),values:vec![],paged_selection:PredicateWire::of(p)}),
            Desired::MatchNone=>Some(CriterionWire{column:proof.id.column.clone(),operator:"facet_set".into(),values:vec![],
                paged_selection:PredicateWire{grouping_id:proof.id.grouping_id.clone(),mode:FacetMode::MatchNone,rules:vec![]}}),
            Desired::Clear=>None,
        };
        if let Some(c)=&criterion{c.model(&proof.id)?;}
        // Held typed proposal only. Actual owner Apply/CAS isn't enabled.
        self.submission=Some(Submission{criterion,witness});self.bump()
    }
    fn activate(&mut self,m:&UiMarker)->Result<(),Code>{
        if m.id!=self.actor.session.id||m.revision!=self.revision||!self.enabled(&m.target){return Err(STALE)}
        match &m.target{
            Target::Toggle(marker,v)=>{self.actor.session.toggle(marker,*v)?;self.bump()},
            Target::Expand(s)=>self.query(Some(s.clone()),self.committed_search().into()),
            Target::Back=>self.query(self.actor.session.chain.query.parent.as_ref().and_then(Selector::parent),self.committed_search().into()),
            Target::Search=>self.search(),Target::Prev=>self.prev(),Target::Next=>self.next(),
            Target::Apply|Target::Clear|Target::MatchNone|Target::AllCurrent=>self.submit(m.target.clone()),
            Target::Cancel=>{self.closing=true;self.actor.session.retire();self.display=None;self.bump()?;self.observe()},
        }
    }
}

fn modal_button(p:&Panel,key:String,target:Target,label:&str,help:&str,w:f32,h:f32)->El{
    let t=crate::theme::palette(p.dark);let en=p.enabled(&target);
    let e=el().key(key.clone()).size(w,h).radius(2.).center().clip_rounded(2.)
        .fill(Color::srgb(t.panel)).border(1.,Color::srgb(t.edge)).label(help).help(help)
        .hover_fill(Color::srgb(t.hover)).focus_ring(1.,0.,Color::srgb(t.focus))
        .child(text(label).font(TextStyle::new(12.,400.)).color(Color::srgb(if en{t.ink}else{t.muted})).truncate().inert().a11y_hidden());
    if en{e.data(p.marker(key,target)).on_press(|_:&mut Panel|{}).role("button").focusable(false)}
    else{e.role("button").disabled(true).read_only(true).focusable(false)}
}
fn render_panel(p:&Panel,_:&mut rune::Cx<Panel>)->El{
    let t=crate::theme::palette(p.dark);let [x,y,w,h]=p.frame;let inner=w-2.*PAD;
    let root=el().size(p.size.0,p.size.1).fill(Color::srgb(t.window));
    if p.closed{return root}
    let mut out=col().key(POP_KEY).absolute(x,y).size(w,h).padding(PAD).gap(GAP).raise()
        .fill(Color::srgb(t.field)).border(1.,Color::srgb(t.edge)).clip_rounded(2.)
        .on_press(|_:&mut Panel|{}).focusable(false).role("group").label("Filter values");
    out=out.child(el().size(inner,HEAD).center_y().clip_rounded(0.).padding(3.)
        .child(text("Filter values").font(TextStyle::new(13.,600.)).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()));
    let en=!p.closing&&!p.closed&&p.submission.is_none();
    let mut search=text_input(&p.edit,TextStyle::new(12.,400.)).key(EDIT_KEY).size(inner-68.,SEARCH).single_line().px(5.).align_y(Align::Center)
        .radius(2.).fill(Color::srgb(t.field)).color(Color::srgb(t.ink)).caret(Color::srgb(t.ink),Color::srgb(t.selected))
        .label("Search values").help("Type a query, then Search or Enter").border(1.,Color::srgb(t.edge)).role("textbox")
        .focus_ring(1.,0.,Color::srgb(t.focus)).disabled(!en).read_only(!en).focusable(en).tab_always(en)
        .input_budget(rune::InputBudget::chars(256).user_input_only());
    if en{
        search=search.on_edit_opt(edit_access_opt(|s:&mut Panel|{
            if s.closing||s.closed||s.submission.is_some(){None}else{Some(&mut s.edit)}
        })).on_input_change(|s:&mut Panel,_:&mut Tx|{let _=s.bump();})
            .on_key_preview(|s:&mut Panel,e:&rune::KeyEvent,tx:&mut Tx|{
                if e.key!=Key::Enter||e.mods.alt||e.mods.ctrl||e.mods.cmd||e.mods.logo||e.mods.shift{return false}
                let extra=tx.key_modifier_state();
                if extra.alt_graph()||extra.hyper()||extra.xkb_meta(){return false}
                if !tx.key_repeat()&&tx.focus_within(EDIT_KEY)&&!s.edit.is_composing(){let _=s.search();}
                true
            });
    }
    out=out.child(row().size(inner,SEARCH).gap(0.).child(search)
        .child(modal_button(p,"paged-search-commit".into(),Target::Search,"Search","Submit owner values query",68.,SEARCH)));
    let parent=p.actor.session.chain.query.parent.as_ref();
    let path=match parent{Some(Selector::Year(y))=>format!("{y} (expand months)"),
        Some(Selector::Month(y,m))=>format!("{y}-{m:02} (expand days)"),_=>"All value groups".into()};
    out=out.child(row().size(inner,BREAD).gap(0.)
        .child(modal_button(p,"paged-back".into(),Target::Back,"Back","Collapse to parent values",56.,BREAD))
        .child(el().size(inner-56.,BREAD).center_y().padding(3.).clip_rounded(0.)
            .child(text(path.clone()).font(TextStyle::new(12.,500.)).color(Color::srgb(t.ink)).truncate().inert().a11y_hidden()).help(path)));
    let count=p.total_nodes();let range=if p.closing{"Closing (waiting for owner)".into()}
        else if p.submission.is_some(){"Typed filter proposal (held)".into()}
        else if p.actor.session.pending.is_some(){"Loading values".into()}
        else if p.unavailable{"Values unavailable".into()}
        else if let Some(pg)=&p.display{
            let total=pg.page.total.map_or("unknown".into(),|n|n.to_string());
            if count==0{format!("No values / {total}")}else{format!("{}-{} of page В· query total {total}",p.offset+1,(p.offset+p.rows).min(count))}
        }else{"No current page".into()};
    out=out.child(row().size(inner,PAGER).gap(0.)
        .child(modal_button(p,"paged-prev".into(),Target::Prev,"<","Previous cached page",28.,PAGER))
        .child(el().size(inner-56.,PAGER).center().clip_rounded(0.)
            .child(text(range.clone()).font(TextStyle::new(11.,400.)).color(Color::srgb(t.muted)).truncate().inert().a11y_hidden()).help(range))
        .child(modal_button(p,"paged-next".into(),Target::Next,">","Next cached or owner page",28.,PAGER)));
    let listw=inner-10.;let track_h=p.rows as f32*ROW;
    let mut list=col().key(LIST_KEY).size(listw,track_h).gap(0.).clip_rounded(0.).fill(Color::srgb(t.panel))
        .on_press(|_:&mut Panel|{}).focusable(false).role("group").label("Paged distinct values");
    if let Some(pg)=&p.display{
        if let Ok(pubid)=pg.publication.model(){
            for (i,n) in pg.page.nodes.iter().enumerate().skip(p.offset).take(p.rows){
                let Ok(sel)=n.selector.model(p.actor.session.id.grouping)else{continue};
                let state=p.actor.session.state(&sel).unwrap_or(RuleState::Excluded);
                let desired=state!=RuleState::Included;let ident=suffix(&n.key);
                let indent=match parent{Some(Selector::Year(_))=>8.,Some(Selector::Month(..))=>16.,_=>0.};
                let expand_key=format!("paged-expand-{ident}");let toggle_key=format!("paged-toggle-{ident}");
                let mut line=el().size(listw,ROW).clip_rounded(0.).fill(Color::srgb(if i%2==0{t.field}else{t.row_alt}));
                if sel.branch(){
                    line=line.child(modal_button(p,expand_key,Target::Expand(sel.clone()),">","Expand group",22.,ROW).absolute(indent,0.));
                }
                if let Ok(m)=p.actor.session.marker(&pubid,&n.key){
                    let tar=Target::Toggle(m,desired);let enabled=p.enabled(&tar);
                    let mixed=state==RuleState::Mixed;let checked=state==RuleState::Included;
                    let label=if mixed{format!("Mixed: {}",n.caption)}else{n.caption.clone()};
                    let glyph=if mixed{el().size(22.,ROW).center().child(el().size(9.,2.).fill(Color::srgb(t.check)))}else{crate::rune_renderer::check_mark(checked,ROW,t)};
                    let e=el().key(toggle_key.clone()).absolute(indent+22.,0.).size(23.,ROW).center()
                        .label(label.clone()).help(label).child(glyph.inert().a11y_hidden()).focus_ring(1.,0.,Color::srgb(t.focus));
                    let e=if enabled{e.data(p.marker(toggle_key,tar)).on_press(|_:&mut Panel|{}).focusable(false)}
                    else{e.disabled(true).read_only(true).focusable(false)};
                    // Rune's current bool checked interface cannot represent mixed;
                    // expose that group as an explicit labeled toggle button.
                    line=line.child(if mixed{e.role("button")}else{e.role("checkbox").checked(checked)});
                }
                let caption=n.row_count.map_or_else(||n.caption.clone(),|c|format!("{} ({c})",n.caption));
                line=line.child(text(caption.clone()).absolute(indent+48.,3.).size((listw-indent-52.).max(0.),ROW-6.)
                    .font(TextStyle::new(12.,400.)).color(Color::srgb(if n.enabled{t.ink}else{t.muted})).truncate().inert().help(caption));
                list=list.child(line);
            }
        }
    }
    let mut track=el().size(10.,track_h).fill(Color::srgb(t.panel)).inert().a11y_hidden();
    if count>p.rows{
        let thumb=(track_h*p.rows as f32/count as f32).max(12.).min(track_h);
        let pos=(track_h-thumb)*p.offset as f32/(count-p.rows)as f32;
        track=track.child(el().absolute(2.,pos).size(6.,thumb).radius(3.).fill(Color::srgb(t.edge)).inert().a11y_hidden());
    }
    out=out.child(row().size(inner,track_h).gap(0.).child(list).child(track));
    let bw=inner/4.;
    out=out.child(row().size(inner,FOOT).gap(0.)
        .child(modal_button(p,"paged-apply".into(),Target::Apply,"Apply","Apply exact selected values",bw,FOOT))
        .child(modal_button(p,"paged-clear".into(),Target::Clear,"Clear","Clear whole-domain filter",bw,FOOT))
        .child(modal_button(p,"paged-none".into(),Target::MatchNone,"None","Explicit match no values",bw,FOOT))
        .child(modal_button(p,"paged-cancel".into(),Target::Cancel,"Cancel","Close and settle without owner effect",bw,FOOT)));
    if p.actor.session.policy.finite_universe.is_some(){
        out=out.child(modal_button(p,"paged-all-current".into(),Target::AllCurrent,"All current","Apply every exact available date or blank",inner,FOOT));
    }
    let root=root.child(out);
    // Test-only actual retained foreign visual; deliberately not a modal
    // descendant. It cannot mint a marker or permit any covered target.
    #[cfg(test)]if let Some([x,y,w,h])=p.foreign_cover{
        return root.child(el().key("foreign-retained-cover").absolute(x,y).size(w,h).raise().fill(Color::srgb(0x884422)));
    }
    root
}
// Retained-only local modal ingress. The production owner grid will bind
// these points to its own current Drawn/lease/geometry/sequence; this
// component never grants public source authority.
fn inside(r:[f32;4],p:[f32;2])->bool{
    r.iter().chain(p.iter()).all(|v|v.is_finite())&&r[2]>0.&&r[3]>0.&&
        p[0]>=r[0]&&p[1]>=r[1]&&p[0]<r[0]+r[2]&&p[1]<r[1]+r[3]
}
fn under(parent:&str,path:&str)->bool{path==parent||path.strip_prefix(parent).is_some_and(|r|r.starts_with('/'))}
fn overlap(a:[f32;4],b:[f32;4])->bool{
    a[2]>0.&&a[3]>0.&&b[2]>0.&&b[3]>0.&&a[0]<b[0]+b[2]&&b[0]<a[0]+a[2]&&a[1]<b[1]+b[3]&&b[1]<a[1]+a[3]
}
fn full_geometry(rt:&Runtime<Panel>,key:&str)->Option<rune::ElementInfo>{
    let (rect,opacity)=rt.presented(key)?;if opacity<=0.||rect[2]<=0.||rect[3]<=0.{return None}
    let elements=rt.elements();let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
    let e=found.next()?;if found.next().is_some()||e.rect!=rect||e.visible!=rect||e.layer_opacity<=0.{return None}
    Some(e.clone())
}
fn complete_aperture(rt:&Runtime<Panel>,key:&str)->Option<rune::ElementInfo>{
    let e=full_geometry(rt,key)?;let rect=e.rect;let elements=rt.elements();
    let index=rt.core().node_index(&e.path)?;
    if !rt.core().drawn_above_node(index,[rect[0],rect[1],rect[0]+rect[2],rect[1]+rect[3]]).is_empty(){return None}
    let order=rt.core().paint.layer_paint_order();
    let positions:std::collections::HashMap<usize,usize>=if order.is_empty(){
        rt.core().tree.walk_present().chain(rt.core().tree.exiting_slots()).enumerate().map(|(p,i)|(i,p)).collect()
    }else{order.iter().enumerate().map(|(p,i)|(*i as usize,p)).collect()};
    let position=*positions.get(&index)?;
    if elements.iter().any(|o|!under(&e.path,&o.path)&&!under(&o.path,&e.path)&&overlap(rect,o.visible)&&
        rt.core().node_index(&o.path).and_then(|i|positions.get(&i)).is_none_or(|p|*p>position)){return None}
    Some(e)
}
fn actual_hit(rt:&Runtime<Panel>,point:[f32;2])->Option<(UiMarker,[f32;4])>{
    // Full popup geometry is required for containment. Its entire surface
    // need not be unobscured when a DIFFERENT target is fully visible. The
    // chosen target still requires strict complete paint and exact top pick,
    // as in the existing embedded flat facet route.
    let pop=full_geometry(rt,POP_KEY)?;if !inside(pop.rect,point){return None}
    let h=rt.element_at_with(point[0],point[1],Pick::new().interactive(true))?;
    let m=h.data::<UiMarker>()?.clone();if h.key()!=Some(m.key.as_str())||m.id!=rt.state.actor.session.id||
        m.revision!=rt.state.revision||!rt.state.enabled(&m.target){return None}
    let current=complete_aperture(rt,&m.key)?;
    let r=current.rect;let p=pop.rect;
    if current.path!=h.path()||!under(&pop.path,&current.path)||current.path==pop.path||!inside(r,point)||
        r[0]<p[0]||r[1]<p[1]||r[0]+r[2]>p[0]+p[2]||r[1]+r[3]>p[1]+p[3]{return None}
    let stack=rt.elements_at_with(point[0],point[1],Pick::new().transparent(true));
    if !stack.first().is_some_and(|top|under(&current.path,top.path())&&top.data::<UiMarker>()==Some(&m)){return None}
    Some((m,current.rect))
}
#[derive(Default)]
struct RetainedModalInput{held:Option<(UiMarker,[f32;4],[f32;2],u64)>}
impl RetainedModalInput{
    fn down(&mut self,rt:&Runtime<Panel>,p:[f32;2],sequence:u64)->bool{
        if self.held.take().is_some()||sequence==0{return false}
        let Some((m,r))=actual_hit(rt,p)else{return false};self.held=Some((m,r,p,sequence));true
    }
    fn motion(&mut self,p:[f32;2]){
        if self.held.as_ref().is_some_and(|(_,r,start,_)|!inside(*r,p)||(p[0]-start[0]).abs()>4.||(p[1]-start[1]).abs()>4.){self.held=None;}
    }
    fn cancel(&mut self){self.held=None}
    fn up(&mut self,rt:&mut Runtime<Panel>,p:[f32;2],sequence:u64,owned_primary:bool)->Result<(),Code>{
        let (m,r,start,down)=self.held.take().ok_or(STALE)?;
        if !owned_primary||down.checked_add(1)!=Some(sequence)||(p[0]-start[0]).abs()>4.||(p[1]-start[1]).abs()>4.||
            actual_hit(rt,p)!=Some((m.clone(),r)){return Err(STALE)}
        let mut result=Err(STALE);rt.update(|s,_|{result=s.activate(&m)});result
    }
    fn wheel(&mut self,rt:&mut Runtime<Panel>,p:[f32;2],dy:f32)->Result<(),Code>{
        self.cancel();let e=complete_aperture(rt,LIST_KEY).ok_or(STALE)?;
        if !inside(e.rect,p)||!rt.elements_at_with(p[0],p[1],Pick::new().transparent(true)).first().is_some_and(|o|under(&e.path,o.path())){return Err(STALE)}
        let mut result=Err(STALE);rt.update(|s,_|{result=s.scroll(dy)});result
    }
}
#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::{BodyStamp,HeaderStamp,Instance,FilterOperator,FilterEntry,FilterEmpty};
    use crate::data_nav::owner::Version;
    use rune::render::cpu_boot::{attach_text,CpuPainter,Scene,Target as CpuTarget};
    fn fixture(group:GroupWire,w:f32,dark:bool,scale:f32)->Runtime<Panel>{
        let scope=Scope{instance:Instance{root:"NeutralPagedGrid".into(),path:vec![]},lease:5,owner_incarnation:7,attachment:2,document_generation:1};
        let pair=PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:4},body:BodyStamp{version:Version{generation:1,revision:2},data_epoch:2,source_epoch:7}};
        let finite=group==GroupWire::CivilDateYmdFinite;
        let value_kinds=if matches!(group,GroupWire::CivilDateYmd|GroupWire::CivilDateYmdFinite){vec![FilterValueKind::Null,FilterValueKind::Date]}else{vec![FilterValueKind::Unsigned]};
        let profile=ProfileWire{grouping:group,grouping_id:"s:Z3JvdXA".into(),catalog_revision:37,catalog_fingerprint:"a".repeat(64),
            allow_include:true,allow_exclude:!finite,allow_match_none:true,max_rules:64,value_kinds:value_kinds.clone(),
            finite_universe:finite.then(||vec![SelectorWire::Value{value:FilterScalar::Null},SelectorWire::Day{year:2025,month:1,day:1},
                SelectorWire::Day{year:2026,month:12,day:28},SelectorWire::Day{year:2026,month:12,day:31}])};
        let policy=FilterPolicy{editor:FilterEditor::Facet,operators:vec![FilterOperator::FacetSet],value_kinds,
            entry_mode:FilterEntry::Explicit,delay_ms:0,empty_policy:FilterEmpty::Reject};
        let actor=HeldActor::new(&profile,&policy,scope,pair,"i:1".into(),1,true,None).unwrap();
        let size=(w,460.);let panel=Panel::new(actor,size,dark).unwrap();
        let mut rt=rune::AppSpec::without_init("Neutral paged filter",size,render_panel).with_state(panel).headless_runtime(size,rune::Env::new(dark,scale));
        attach_text(&mut rt.text.atlas);rt.window_focus(true);frames(&mut rt);rt
    }
    fn frames(rt:&mut Runtime<Panel>){for _ in 0..8{rt.frame(1./60.);}}
    fn request(rt:&mut Runtime<Panel>)->TokenWire{rt.state.take_request().expect("one actual minted request")}
    fn deliver(rt:&mut Runtime<Panel>,t:&TokenWire,page:PageWire)->PublicationWire{
        // Neutral owner responds to the exact held actor's typed request.
        let mut answer=None;rt.update(|s,_|{
            let a=&mut s.actor;
            a.exchange(&req("begin",json!({"token":t})),None).unwrap();
            let proof=t.model().unwrap();a.exchange(&req("resolve",json!({"token":t,"page":page})),Some(&proof)).unwrap();
            let p=a.state().publication.unwrap().identity;
            assert!(s.display.is_none());
            a.exchange(&req("adopt",json!({"publication":p})),None).unwrap();
            let terminal=a.state().terminal.unwrap();assert_eq!(terminal.kind,TerminalKind::Resolved);
            a.exchange(&req("ack",json!({"terminal":terminal})),None).unwrap();
            s.observe().unwrap();assert_eq!(s.display.as_ref().unwrap().publication,p);answer=Some(p);
        });frames(rt);answer.unwrap()
    }
    fn data(nodes:Vec<NodeWire>,total:Option<u64>,cursor:Option<&str>)->PageWire{
        PageWire{nodes,total,next_cursor:cursor.map(str::to_owned),complete:cursor.is_none()}
    }
    fn n(key:&str,sel:SelectorWire,caption:&str,enabled:bool,whole:bool,count:Option<u64>)->NodeWire{
        NodeWire{key:key.into(),selector:sel,caption:caption.into(),enabled,whole_subtree:whole,row_count:count}
    }
    fn root_data()->PageWire{data(vec![
        n("year:2026",SelectorWire::Year{year:2026},"2026",true,true,Some(120)),
        n("year:2025",SelectorWire::Year{year:2025},"2025 (read-only group)",false,false,Some(10)),
        n("null",SelectorWire::Value{value:FilterScalar::Null},"(Empty)",true,false,Some(1)),
    ],Some(3),None)}
    fn month_data()->PageWire{data(vec![n("month:2026-12",SelectorWire::Month{year:2026,month:12},"December",true,true,Some(31))],Some(1),None)}
    fn day_data()->PageWire{data(vec![n("day:2026-12-28",SelectorWire::Day{year:2026,month:12,day:28},"28",true,false,Some(2))],Some(1),None)}
    fn button(sel:&str,key:&str)->String{format!("paged-{sel}-{}",suffix(key))}
    fn rect(rt:&Runtime<Panel>,key:&str)->[f32;4]{let e=complete_aperture(rt,key).unwrap_or_else(||panic!("not completely presented {key}"));e.rect}
    fn center(r:[f32;4])->[f32;2]{[r[0]+r[2]*0.5,r[1]+r[3]*0.5]}
    fn gesture(rt:&mut Runtime<Panel>,key:&str,seq:u64){
        // Model the pointer move of an actual next click. In particular the
        // prior search field must not stay hovered behind a potential tooltip.
        // Initial geometry is for moving the retained pointer ONLY; it grants
        // no action authority. The complete current aperture remains required.
        let elements=rt.elements();let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let e=found.next().expect("unique current pointer destination");
        assert!(found.next().is_none()&&e.rect==e.visible&&e.rect[2]>0.&&e.rect[3]>0.,"pointer destination not full {key}: rect={:?} visible={:?}",e.rect,e.visible);
        let p=center(e.rect);rt.pointer_move(p[0],p[1]);frames(rt);
        if complete_aperture(rt,key).is_none(){
            let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
            let paint=rt.core().node_index(&e.path).map(|i|rt.core().drawn_above_node(i,[e.rect[0],e.rect[1],e.rect[0]+e.rect[2],e.rect[1]+e.rect[3]]));
            panic!("actual current aperture failed {key}: pre={:?} presented={:?} stack={:?} occluders={:?}",
                e.rect,rt.presented(key),stack.iter().map(|h|h.path()).collect::<Vec<_>>(),paint);
        }
        let p=center(rect(rt,key));let mut i=RetainedModalInput::default();
        if !i.down(rt,p,seq){
            let hit=rt.element_at_with(p[0],p[1],Pick::new().interactive(true));
            let stack=rt.elements_at_with(p[0],p[1],Pick::new().transparent(true));
            let popup=full_geometry(rt,POP_KEY);
            panic!("actual hit denied {key}: popupGeometry={:?} popupUncovered={} targetUncovered={} hit={:?} marker={:?} stateRevision={} top={:?}",
                popup.as_ref().map(|e|e.rect),complete_aperture(rt,POP_KEY).is_some(),complete_aperture(rt,key).is_some(),
                hit.as_ref().map(|h|(h.key(),h.path())),hit.as_ref().and_then(|h|h.data::<UiMarker>()),rt.state.revision,
                stack.first().map(|h|(h.key(),h.path())));
        }
        i.up(rt,p,seq+1,true).unwrap();frames(rt);
    }
    fn rendered(rt:&mut Runtime<Panel>){
        frames(rt);let scale=rt.core().env.scale;let w=(rt.state.size.0*scale).round()as u32;let h=(rt.state.size.1*scale).round()as u32;
        let pop=rect(rt,POP_KEY);let search=rect(rt,EDIT_KEY);let list=rect(rt,LIST_KEY);
        assert!(pop[2]<=360.&&pop[3]<=420.&&pop[0]>=4.&&pop[1]>=0.&&pop[0]+pop[2]<=rt.state.size.0&&pop[1]+pop[3]<=rt.state.size.1);
        assert!(inside(pop,center(search))&&inside(pop,center(list)));assert!(search[2]>100.);
        let cancel=rect(rt,"paged-cancel");assert!(inside(pop,center(cancel)));
        let mut pixels=vec![0;w as usize*h as usize*4];let mut painter=CpuPainter::new(1);painter.fill_masks(&mut rt.text.atlas);
        let scene=Scene::new(&rt.instances,&rt.text.atlas,&rt.images,(w,h),rt.clear_color()).spatial_nodes(rt.spatial_nodes());
        painter.paint(&scene,&mut CpuTarget::new(&mut pixels,w,h)).unwrap();
        let x0=((pop[0]+4.)*scale).ceil()as usize;let y0=((pop[1]+4.)*scale).ceil()as usize;
        let x1=((pop[0]+pop[2]-4.)*scale).floor()as usize;let y1=((pop[1]+pop[3]-4.)*scale).floor()as usize;
        let mut rgb=(765u16,0u16);
        for y in y0..y1{for x in x0..x1{let i=(y*w as usize+x)*4;let q=pixels[i]as u16+pixels[i+1]as u16+pixels[i+2]as u16;rgb.0=rgb.0.min(q);rgb.1=rgb.1.max(q);}}
        assert!(rgb.1-rgb.0>60,"modal pixels lack contrast");
    }
    #[test]
    fn grouped_paged_retained_date_tree_search_and_exact_proposal(){
        let _lock=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        for (w,dark,scale) in [(320.,false,1.),(480.,true,1.5),(720.,false,2.)]{
            let mut rt=fixture(GroupWire::CivilDateYmd,w,dark,scale);let t=request(&mut rt);assert!(t.query.parent.is_none()&&t.query.search.is_empty());
            deliver(&mut rt,&t,root_data());rendered(&mut rt);
            let e=rect(&rt,&button("expand","year:2026"));let c=rect(&rt,&button("toggle","year:2026"));assert!(!overlap(e,c));
            // Actual foreign visual elsewhere in pane must not suppress a
            // fully presented, unobscured exact target. Covering that target
            // itself must still deny both strict aperture and actual hit.
            let [x,y,_,_]=rect(&rt,POP_KEY);rt.update(|s,_|s.foreign_cover=Some([x+10.,y+8.,24.,12.]));frames(&mut rt);
            assert!(full_geometry(&rt,POP_KEY).is_some()&&complete_aperture(&rt,POP_KEY).is_none());
            assert!(complete_aperture(&rt,&button("expand","year:2026")).is_some()&&actual_hit(&rt,center(e)).is_some());
            rt.update(|s,_|s.foreign_cover=Some(e));frames(&mut rt);
            assert!(complete_aperture(&rt,&button("expand","year:2026")).is_none()&&actual_hit(&rt,center(e)).is_none());
            rt.update(|s,_|s.foreign_cover=None);frames(&mut rt);
            let disabled=rect(&rt,&button("toggle","year:2025"));assert!(actual_hit(&rt,center(disabled)).is_none());
            gesture(&mut rt,&button("toggle","year:2026"),10);
            assert_eq!(rt.state.actor.session.state(&Selector::Year(2026)),Ok(RuleState::Excluded));
            gesture(&mut rt,&button("expand","year:2026"),12);let t=request(&mut rt);assert_eq!(t.query.parent,Some(SelectorWire::Year{year:2026}));
            deliver(&mut rt,&t,month_data());gesture(&mut rt,&button("toggle","month:2026-12"),14);
            assert_eq!(rt.state.actor.session.state(&Selector::Year(2026)),Ok(RuleState::Mixed));
            gesture(&mut rt,&button("expand","month:2026-12"),16);let t=request(&mut rt);assert_eq!(t.query.parent,Some(SelectorWire::Month{year:2026,month:12}));
            deliver(&mut rt,&t,day_data());gesture(&mut rt,&button("toggle","day:2026-12-28"),18);
            // Real retained Rune TextEdit focus + preedit/Commit. Query only
            // after explicit committed text action, never on preedit.
            let p=center(rect(&rt,EDIT_KEY));rt.pointer_move(p[0],p[1]);rt.window_pointer_down(p[0],p[1]);rt.window_pointer_up(p[0],p[1]);frames(&mut rt);
            assert_eq!(rt.presented_focus_key(),Some(EDIT_KEY));
            rt.ime(rune::Ime::Preedit("28".into(),None,vec![]));frames(&mut rt);
            assert!(rt.state.outbound.is_empty());
            rt.ime(rune::Ime::Commit("28".into()));frames(&mut rt);assert_eq!(rt.state.edit.text,"28");
            assert!(rt.state.outbound.is_empty());
            gesture(&mut rt,"paged-search-commit",20);let t=request(&mut rt);assert_eq!(t.query.search,"28");
            assert_eq!(t.query.parent,Some(SelectorWire::Month{year:2026,month:12}));
            deliver(&mut rt,&t,day_data());gesture(&mut rt,"paged-back",22);let t=request(&mut rt);assert_eq!(t.query.parent,Some(SelectorWire::Year{year:2026}));
            deliver(&mut rt,&t,month_data());gesture(&mut rt,"paged-back",24);let t=request(&mut rt);assert!(t.query.parent.is_none());deliver(&mut rt,&t,root_data());
            assert_eq!(rt.state.actor.session.state(&Selector::Year(2026)),Ok(RuleState::Mixed));
            assert_eq!(rt.state.actor.session.state(&Selector::Day(2026,12,28)),Ok(RuleState::Excluded));
            assert_eq!(rt.state.actor.session.gestures.len(),3);
            gesture(&mut rt,"paged-apply",26);let s=rt.state.submission.as_ref().unwrap();assert_eq!(s.witness.gestures.len(),3);
            assert_eq!(s.witness.intent,WitnessIntent::Selection);s.witness.validate_shape().unwrap();
            let predicate=s.criterion.as_ref().unwrap().model(&rt.state.actor.session.id).unwrap();
            assert_eq!(predicate.mode,FacetMode::Exclude);assert_eq!(predicate.rules.len(),3);
            assert!(rt.state.outbound.is_empty()); // held typed proposal, no owner mutation
        }
    }
    fn flat_data(start:u64,count:u64,total:Option<u64>,next:Option<&str>)->PageWire{
        data((start..start+count).map(|i|n(&format!("value:{i}"),SelectorWire::Value{value:FilterScalar::Unsigned{value:i}},&format!("Value {i}"),true,false,Some(i+1))).collect(),total,next)
    }
    #[test]
    fn grouped_paged_retained_flat_scroll_cached_pages_and_negative_ack(){
        let _lock=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let mut rt=fixture(GroupWire::PagedFlat,480.,true,1.5);let t=request(&mut rt);
        deliver(&mut rt,&t,flat_data(0,128,Some(256),Some("opaque-second")));rendered(&mut rt);
        let first=button("toggle","value:0");let first_p=center(rect(&rt,&first));
        let old=actual_hit(&rt,first_p).unwrap().0;
        let mut input=RetainedModalInput::default();assert!(input.down(&rt,first_p,10));
        input.motion([first_p[0]+50.,first_p[1]]);
        assert_eq!(input.up(&mut rt,first_p,11,true),Err(STALE));assert!(rt.state.actor.session.gestures.is_empty());
        gesture(&mut rt,&first,12);assert_eq!(rt.state.actor.session.gestures.len(),1);
        let list=center(rect(&rt,LIST_KEY));input.wheel(&mut rt,list,-1.).unwrap();frames(&mut rt);assert_eq!(rt.state.offset,3);
        assert!(!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(first.as_str())));
        input.wheel(&mut rt,list,1.).unwrap();frames(&mut rt);assert_eq!(rt.state.offset,0);
        assert_eq!(input.wheel(&mut rt,[1.,1.],-1.),Err(STALE));assert_eq!(rt.state.offset,0);
        gesture(&mut rt,"paged-next",14);let t=request(&mut rt);assert_eq!(t.cursor.as_deref(),Some("opaque-second"));
        deliver(&mut rt,&t,flat_data(128,128,Some(256),None));gesture(&mut rt,&button("toggle","value:128"),16);
        gesture(&mut rt,"paged-prev",18);assert!(rt.state.outbound.is_empty());
        assert_eq!(rt.state.actor.session.gestures.len(),2);
        assert_eq!(rt.state.activate(&old),Err(STALE));
        gesture(&mut rt,"paged-next",20);assert!(rt.state.outbound.is_empty()); // cached second page
        let p=center(rect(&rt,EDIT_KEY));rt.window_pointer_down(p[0],p[1]);rt.window_pointer_up(p[0],p[1]);frames(&mut rt);
        assert_eq!(rt.presented_focus_key(),Some(EDIT_KEY));rt.ime(rune::Ime::Commit("Value".into()));frames(&mut rt);
        gesture(&mut rt,"paged-search-commit",22);let t=request(&mut rt);assert_eq!(t.query.search,"Value");
        gesture(&mut rt,"paged-cancel",24);assert!(rt.state.closing&&!rt.state.closed);assert_eq!(rt.state.actor.state().pending.unwrap().phase,ReadPhase::Retiring);
        rt.update(|s,_|{
            let proof=t.model().unwrap();let cancel=req("cancel",json!({"token":t}));
            assert_eq!(s.actor.exchange(&cancel,None),Err(STALE));
            s.actor.exchange(&cancel,Some(&proof)).unwrap();s.observe().unwrap();assert!(!s.closed);
            let end=s.actor.state().terminal.unwrap();assert_eq!(end.kind,TerminalKind::Cancelled);
            s.actor.exchange(&req("ack",json!({"terminal":end})),None).unwrap();s.observe().unwrap();assert!(s.closed);
        });frames(&mut rt);assert!(rt.state.submission.is_none());assert!(rt.presented(POP_KEY).is_none());
    }
    #[test]
    fn finite_civil_retained_branch_all_current_and_cover(){
        let _lock=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        for scale in [1.,1.25,1.5,2.]{
            let mut rt=fixture(GroupWire::CivilDateYmdFinite,480.,true,scale);
            let t=request(&mut rt);let mut root=root_data();root.nodes.rotate_right(1);root.nodes.swap(1,2);
            // Null, 2025, 2026 is the exact derived root roster.
            deliver(&mut rt,&t,root);rendered(&mut rt);
            let k=button("toggle","year:2026");let r=rect(&rt,&k);
            assert_eq!(rt.state.actor.session.state(&Selector::Year(2026)),Ok(RuleState::Included));
            rt.update(|s,_|s.foreign_cover=Some(r));frames(&mut rt);
            assert!(complete_aperture(&rt,&k).is_none()&&actual_hit(&rt,center(r)).is_none());
            rt.update(|s,_|s.foreign_cover=None);frames(&mut rt);
            gesture(&mut rt,&k,100);assert_eq!(rt.state.actor.session.state(&Selector::Year(2026)),Ok(RuleState::Excluded));
            assert!(rt.state.submission.is_none()&&rt.state.outbound.is_empty());
            let all=rect(&rt,"paged-all-current");
            rt.update(|s,_|s.foreign_cover=Some(all));frames(&mut rt);
            assert!(actual_hit(&rt,center(all)).is_none());
            rt.update(|s,_|s.foreign_cover=None);frames(&mut rt);
            gesture(&mut rt,"paged-all-current",102);
            let submission=rt.state.submission.as_ref().unwrap();
            assert_eq!(submission.witness.intent,WitnessIntent::AllCurrent);
            assert!(submission.witness.gestures.is_empty());
            let p=submission.criterion.as_ref().unwrap().model(&rt.state.actor.session.id).unwrap();
            assert_eq!(p.rules.len(),4);assert_eq!(p.mode,FacetMode::Include);
            assert!(!selected(&p.rules,p.mode,&Selector::Day(2026,12,29)));
            assert!(selected(&p.rules,p.mode,&Selector::Day(2026,12,28)));
        }
        assert!(panel_bounds((320.,FIXED+2.*ROW+8.),false).is_some());
        assert!(panel_bounds((320.,FIXED+2.*ROW+8.),true).is_none());
    }

}
