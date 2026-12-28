// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Real DateField and DatePicker integration, staged with the future shared
//! source action transport. No source callback from a scratch fallback.
use super::*;
use crate::ribbon::{DateCommitIntent, RibbonDate};
use rune_kit_core::{DateField, DateFieldGesture, DateFieldState, DateLabels, DatePicker,
    DatePickerState, DateValue, MonthGrid, Weekday, Popover, Button, IconButton, IconButtonVariant};
use rune_i18n::{LocaleFormats, RelativeNumeric, RelativeUnit};
use std::{collections::HashMap,rc::Rc,sync::atomic::{AtomicU64,Ordering},time::{SystemTime,UNIX_EPOCH}};
#[path="gui_ribbon_date_draft.rs"]
mod draft;
use draft::{Draft,Outcome};
#[path="gui_ribbon_date_geometry.rs"]
mod stable_geometry;

#[derive(Clone)]
struct Address {
    owner:Owner,
    id:String,
    slot:String,
    token:u64,
    gate:Option<menu::Gate>,
}
impl Address {
    fn same_scope(&self,other:&Self)->bool{
        self.owner.same(&other.owner)&&self.owner.revision==other.owner.revision&&self.owner.stamp.control_scope==other.owner.stamp.control_scope&&self.owner.stamp.geometry_revision==other.owner.stamp.geometry_revision&&self.id==other.id&&self.slot==other.slot&&
        match(&self.gate,&other.gate){(None,None)=>true,(Some(a),Some(b))=>a.same_scope(b),_=>false}
    }
    fn model<'a>(&self,s:&'a WindowState)->Option<&'a RibbonDate>{
        if blocked_by_app_overlay(&s.snapshot)||s.ribbon_ui.file_mount.is_some()||s.ribbon_ui.chrome.is_customizing()
            ||s.ribbon_ui.utilities.modal()||self.gate.as_ref().is_some_and(|g|!g.current(&s.ribbon_ui)){return None}
        if self.owner.stamp.control_scope!=s.snapshot.stamp.control_scope||self.owner.stamp.geometry_revision!=s.snapshot.stamp.geometry_revision{return None}
        let m=self.owner.doc(s).filter(|m|m.revision==self.owner.revision&&m.can_activate(&self.id))?;
        m.controls.get(&self.id)?.date.as_ref()
    }
    fn key(&self)->String{format!("{}-{}",self.slot,self.token)}
    fn trigger(&self)->String{format!("{}-calendar-trigger",self.key())}
    fn host_key(&self)->String{format!("{}-host",self.key())}
    fn parent_portal(&self,s:&WindowState)->Option<crate::gui::source_input::Portal>{
        let gate=self.gate.as_ref()?;
        let pop=s.ribbon_ui.popup.as_ref().filter(|p|gate.current(&s.ribbon_ui)&&p.managed.is_none()&&p.owner.same(&self.owner))?;
        let plan=menu::inspect_plan(s);
        if pop.overlay_token==0||pop.overlay_mark==0||plan.token()!=pop.overlay_token{return None;}
        let key=gate.level_panel_key(&self.owner);
        Some(crate::gui::source_input::Portal{token:pop.overlay_mark,marker:plan.marker(&key)?,key,
            role:"menu",geometry_token:Some(pop.overlay_token)})
    }
    fn segment_keys(&self)->[String;3]{
        [format!("{}-year",self.key()),format!("{}-month",self.key()),format!("{}-day",self.key())]
    }
    fn focused_segment(&self,tx:&Tx)->Option<String>{
        self.segment_keys().into_iter().find(|key|tx.focus_within(key))
    }
    fn remember_focus(&self,s:&mut WindowState,tx:&Tx){
        if !self.live(s){return;}
        let Some(key)=self.focused_segment(tx)else{return;};
        if let Some(slot)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
            slot.last_segment=Some(key);
        }
    }
    fn in_composite(&self,s:&WindowState,tx:&Tx)->bool{
        tx.focus_within(&self.host_key())||s.ribbon_ui.dates.calendar.as_ref().is_some_and(|c|
            c.a.field.token==self.token&&c.a.current(s)&&tx.focus_within(&c.a.key))
    }
    fn discard(&self,s:&mut WindowState){
        if let Some(slot)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token&&d.pending.is_none()){
            let base=slot.draft.base();slot.draft.rehydrate(base);slot.field.set_value(base);slot.last_segment=None;
        }
    }
    fn first(&self,spec:&RibbonDate)->String{
        let order=spec.locale.as_deref().map(rune::DateOrder::from_locale).unwrap_or(rune::DateOrder::Ymd);
        format!("{}-{}",self.key(),match order{rune::DateOrder::Ymd=>"year",rune::DateOrder::Mdy=>"month",rune::DateOrder::Dmy=>"day"})
    }
    fn get<'a>(&self,s:&'a WindowState)->Option<&'a Slot>{
        s.ribbon_ui.dates.slots.get(&self.slot).filter(|d|d.a.token==self.token&&d.a.same_scope(self))
    }
    fn live(&self,s:&WindowState)->bool{self.model(s).is_some()&&self.get(s).is_some_and(|d|d.mounted)}
    fn writable(&self,s:&WindowState)->bool{
        self.model(s).is_some_and(|v|!v.read_only&&(!v.source_owned||
            !s.snapshot.ribbon_source_pending&&s.snapshot.ribbon_source_terminal.is_none()&&
            (self.gate.is_some()||s.ribbon_ui.popup.is_none())))&&self.get(s).is_some_and(|d|d.mounted&&d.pending.is_none())
    }
    fn reject(&self,s:&mut WindowState){
        if let Some(d)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token&&d.pending.is_none()){
            let base=d.draft.base();d.draft.rehydrate(base);d.field.set_value(base);
        }
    }
    fn restore(&self,s:&mut WindowState){
        if let Some(d)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
            let value=d.draft.base(); d.field.set_value(value);
        }
    }
    fn offer(&self,s:&mut WindowState,candidate:Option<DateValue>,intent:DateCommitIntent,
        proof:Option<crate::host::RibbonSourceInputProof>,retiring_portal:Option<crate::gui::source_input::Portal>){
        let value=candidate.map(|d|d.to_string());
        let Some(spec)=self.model(s).filter(|v|!v.read_only&&v.validate_value(value.as_deref()).is_ok()).cloned()
        else {self.reject(s);return};
        if spec.source_owned {
            use crate::host::{RibbonSourceAnchor,RibbonSourceKind,RibbonSourceContinuation,SourceContinuationMode};
            // Only the exact captured typed action may produce the matching
            // proposal. The actor validates current source state atomically.
            let offered=proof.and_then(|proof|{
                let exact=match intent{
                    DateCommitIntent::Typed|DateCommitIntent::Clear=>proof.exposure.action==RibbonSourceAnchor::DateEnter&&retiring_portal.is_none(),
                    DateCommitIntent::Calendar=>proof.exposure.action==RibbonSourceAnchor::DateDay&&value.as_ref()==Some(&proof.exposure.detail)&&
                        retiring_portal.as_ref().is_some_and(|p|p.token==proof.exposure.portal),
                    DateCommitIntent::Today=>proof.exposure.action==RibbonSourceAnchor::DateToday&&
                        retiring_portal.as_ref().is_some_and(|p|p.token==proof.exposure.portal),
                };
                if !exact{return None;}
                let original_portal=proof.exposure.portal;
                let id=self.id.clone();
                let receipt=s.client.ribbon_source_offer(self.owner.stamp,&self.owner.mount,&self.id,
                    self.owner.generation,self.owner.revision,self.token,RibbonSourceKind::Date,proof,
                    move|model|model.date_offer(&id,value,intent)).ok()?;
                let mode=if retiring_portal.is_some(){SourceContinuationMode::TerminalPortalClosed}
                    else{SourceContinuationMode::PendingMasked};
                Some(PendingDate{receipt,continuation:RibbonSourceContinuation{receipt,mode,original_portal},retiring_portal})
            });
            if let Some(slot)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
                slot.pending=offered;
                // Keep the genuine candidate visibly pending but read-only.
                // The immutable owner model remains unchanged until exact
                // source readback; decline/expiry/retirement restores the base.
                if slot.pending.is_some(){slot.field.set_value(candidate)}
                else{let base=slot.draft.base();slot.field.set_value(base);slot.draft.rehydrate(base)}
            }
            s.refresh();
            sync_mounts(s);
            return;
        }
        s.flush_edits();
        if s.shutdown.get().is_none() && self.live(s) {
            let _=s.client.ribbon_date(self.owner.stamp,&self.owner.mount,
                self.owner.generation,self.owner.revision,&self.id,value,intent);
        }
        s.refresh(); // rehydrate authoritative snapshot, including callback mutation.
        if let Some(slot)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
            let base=slot.draft.base();slot.draft.rehydrate(base);slot.field.set_value(base);
        }
    }
    fn signal(&self,s:&mut WindowState,signal:DateFieldGesture,tx:&mut Tx){
        if !self.writable(s){return;}
        if matches!(signal,DateFieldGesture::Blur){
            // Rune's DateField reports field-internal blur after its segment
            // state transition. Moving to our actual sibling glyph or owned
            // portal is still the same editor, not a source focus loss.
            if self.in_composite(s,tx){
                if let Some(d)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
                    d.draft.composite_blur(&d.field);
                }
            }else{
                self.discard(s);
                if let Some(cal)=s.ribbon_ui.dates.calendar.as_ref().filter(|c|c.a.field.token==self.token).map(|c|c.a.clone()){
                    cal.close(s,CloseDisposition::Away,Some(tx));
                }
            }
            return;
        }
        self.remember_focus(s,tx);
        let Some(spec)=self.model(s).cloned()else{return};
        let Some(d)=s.ribbon_ui.dates.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token)else{return};
        let outcome=d.draft.observe(signal,&d.field,spec.allow_empty,false);
        match outcome{
            Outcome::None=>{},
            Outcome::Restore|Outcome::CancelAndRestore=>self.restore(s),
            Outcome::Offer{value,intent}=>{
                let proof=if spec.source_owned{crate::gui::source_input::take_date_field(s,&self.key(),self.token,tx)}else{None};
                self.offer(s,value,intent,proof,None);
            }
        }
    }

}
struct PendingDate{
    receipt:crate::host::RibbonSourceReceipt,
    continuation:crate::host::RibbonSourceContinuation,
    retiring_portal:Option<crate::gui::source_input::Portal>,
}
struct Slot {
    a:Address, mounted:bool, field:DateFieldState, draft:Draft,
    pending:Option<PendingDate>,last_segment:Option<String>,
    geometry:stable_geometry::Cache,
}
impl Slot{
    fn new(a:Address,spec:&RibbonDate)->Self{
        let base=parse(spec.value.as_deref());
        Self{a,mounted:false,field:DateFieldState::new(base),draft:Draft::new(base),pending:None,last_segment:None,geometry:stable_geometry::Cache::default()}
    }
}
fn parse(s:Option<&str>)->Option<DateValue>{s.and_then(|s|s.parse().ok())}
fn today(spec:&RibbonDate)->Option<DateValue>{
    if let Some(v)=&spec.today{return parse(Some(v));}
    let epoch=i64::try_from(SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_millis()).ok()?;
    let local=rune::LocalTime::at(epoch);
    DateValue::new(local.year,u8::try_from(local.month).ok()?,u8::try_from(local.day).ok()?)
}
fn in_bounds(v:DateValue,spec:&RibbonDate)->bool{spec.validate_value(Some(&v.to_string())).is_ok()}
fn labels(spec:&RibbonDate)->DateLabels{
    spec.locale.as_deref().map(|tag|DateLabels::from_locale(&LocaleFormats::new(tag))).unwrap_or_default()
}
fn today_caption(spec:&RibbonDate)->String{
    let Some(tag)=spec.locale.as_deref()else{return "Today".into()};
    let caption=LocaleFormats::new(tag).relative(0,RelativeUnit::Day,RelativeNumeric::Auto);
    // Keep the established English caption, including the locale resolver's
    // English fallback. Other locales keep their natural localized text.
    if caption=="today"||caption.is_empty(){"Today".into()}else{caption}
}
#[derive(Clone)]
struct CalendarAddress {field:Address,session:Rc<()>,token:u64,key:String}
struct Calendar {a:CalendarAddress,state:DatePickerState,return_key:Option<String>}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(in crate::gui) enum CloseDisposition{AnchorToggle,Escape,Away,Commit,Structural}
impl CalendarAddress {
    // Popover's marked dialog and DatePicker's retained group must never
    // share a key. The actual day keys carry the distinct inner prefix.
    fn picker_key(&self)->String{format!("{}-picker",self.key)}
    fn day_key(&self,value:DateValue)->String{format!("{}-day-{value}",self.picker_key())}
    fn today_key(&self)->String{format!("{}-today",self.picker_key())}
    fn current(&self,s:&WindowState)->bool{
        self.field.live(s)&&(self.field.gate.is_some()||s.ribbon_ui.popup.is_none())&&s.ribbon_ui.dates.calendar.as_ref().is_some_and(|p|p.a.token==self.token&&
            Rc::ptr_eq(&self.session,&p.a.session))
    }
    fn portal(&self,s:&WindowState)->Option<crate::gui::source_input::Portal>{
        if !self.current(s){return None;}
        let plan=menu::inspect_plan(s);
        let root=plan.token();
        if root==0{return None;}
        Some(crate::gui::source_input::Portal{token:self.token,key:self.key.clone(),marker:plan.marker(&self.key)?,
            role:"dialog",geometry_token:Some(root)})
    }
    fn close(&self,s:&mut WindowState,why:CloseDisposition,tx:Option<&mut Tx>)->bool{
        if !self.current(s){return false}
        let Some(cal)=s.ribbon_ui.dates.calendar.take()else{return false;};
        // Child lifecycle and actual bounded geometry change, but the
        // surviving parent menu marker/identity MUST stay unchanged.
        match why{
            CloseDisposition::AnchorToggle=>{
                if let Some(tx)=tx.filter(|_|self.field.writable(s)){
                    if let Some(key)=cal.return_key.filter(|key|self.field.segment_keys().contains(key))
                        .or_else(||self.field.model(s).map(|spec|self.field.first(spec))){
                        tx.focus(key,true); // current exact segment, no future focus latch
                    }
                }
            }
            CloseDisposition::Commit=>{}, // offer carries old exact portal proof; no optimistic source
            CloseDisposition::Escape|CloseDisposition::Away|CloseDisposition::Structural=>{
                self.field.discard(s);
                if let Some(tx)=tx.filter(|tx|tx.focus_within(&self.key)||tx.focus_within(&self.field.host_key())){
                    tx.blur(); // never steal focus from the actual clicked sibling
                }
            }
        }
        sync_mounts(s);
        true
    }
    fn select(&self,s:&mut WindowState,value:DateValue,is_today:bool,tx:&mut Tx){
        let Some(spec)=self.field.model(s).filter(|v|!v.read_only&&in_bounds(value,v)).cloned()else{return};
        if !self.current(s)||!self.field.writable(s){return;}
        let (proof,retiring)=if spec.source_owned{
            let Some(portal)=self.portal(s)else{return;};
            let Some(proof)=crate::gui::source_input::take_date_calendar(s,&self.picker_key(),self.token,self.field.token,value,is_today,tx)else{return;};
            (Some(proof),Some(portal))
        }else{(None,None)};
        // Capture actual input and exact retired portal before local close.
        if !self.close(s,CloseDisposition::Commit,Some(tx)){return;}
        let Some(slot)=s.ribbon_ui.dates.slots.get_mut(&self.field.slot).filter(|d|d.a.token==self.field.token)else{return};
        if let Outcome::Offer{value,intent}=slot.draft.calendar(value,is_today){
            self.field.offer(s,value,intent,proof,retiring);
        }
    }
}

#[derive(Default)]
pub(super) struct Local{
    slots:HashMap<String,Slot>,
    calendar:Option<Calendar>,
    sync_stamp:Option<ViewStamp>,
    sync_popup:Option<Rc<()>>,
    sync_blocked:bool,
}
// Process-wide nonreuse across host reload, WindowState reset and native rebind.
static NEXT_OCCURRENCE:AtomicU64=AtomicU64::new(1);
impl Local{
    fn next(&mut self)->Option<u64>{NEXT_OCCURRENCE.try_update(Ordering::Relaxed,Ordering::Relaxed,|n|n.checked_add(1)).ok()}
    pub(super) fn retire(&mut self,o:&Owner){
        self.sync_stamp=None;
        self.slots.retain(|_,slot|!slot.a.owner.same(o));
        if self.calendar.as_ref().is_some_and(|c|c.a.field.owner.same(o)){self.calendar=None;}
    }
    fn install(&mut self,mut a:Address,spec:&RibbonDate){
        if self.slots.get(&a.slot).is_some_and(|d|d.a.same_scope(&a)){return}
        self.slots.remove(&a.slot);
        let Some(serial)=self.next()else{return};
        a.token=serial;
        self.slots.insert(a.slot.clone(),Slot::new(a,spec));
    }
    fn unmount(&mut self,a:&Address,still_current:bool){
        if !self.slots.get(&a.slot).is_some_and(|d|d.a.token==a.token&&d.mounted){return}
        let Some(mut old)=self.slots.remove(&a.slot)else{return};
        if self.calendar.as_ref().is_some_and(|c|c.a.field.token==a.token){self.calendar=None;}
        if !still_current{self.sync_stamp=None;return;}
        let Some(serial)=self.next()else{return};
        old.a.token=serial;old.mounted=false;old.pending=None;old.last_segment=None;
        let base=old.draft.base();old.draft.rehydrate(base);old.field=DateFieldState::new(base);
        self.slots.insert(a.slot.clone(),old);
    }
}
fn address(o:&Owner,c:&Control,gate:Option<menu::Gate>)->Address{
    Address{owner:o.clone(),id:c.id.clone(),slot:o.key(if gate.is_some(){"date-popup"}else{"date-deck"},&c.id),token:0,gate}
}
// All desired slots prepared outside immutable view, once per authoritative
// document change or actual menu open/close. Inactive decks do not retain data.
pub(in crate::gui) fn sync(s:&mut WindowState){
    fn walk(n:&UiNode,stamp:ViewStamp,desired:&mut Vec<(Address,RibbonDate)>){
        if !n.enabled||!n.visible{return;}
        if let Some(m)=n.ribbon.as_deref(){
            let o=Owner::new(&n.name,stamp,m);
            for c in m.controls.values().filter(|c|c.kind==Kind::DateField&&m.can_activate(&c.id)){
                if let Some(spec)=&c.date{desired.push((address(&o,c,None),spec.clone()));}
            }
        }
        for i in n.interactive_indices(){walk(&n.children[i],stamp,desired)}
    }
    let blocked=blocked_by_app_overlay(&s.snapshot)||s.ribbon_ui.file_mount.is_some()||s.ribbon_ui.chrome.is_customizing()||s.ribbon_ui.utilities.modal();
    let popup=s.ribbon_ui.popup.as_ref().map(|p|p.level_session.clone());
    let same_popup=match(&s.ribbon_ui.dates.sync_popup,&popup){(None,None)=>true,(Some(a),Some(b))=>Rc::ptr_eq(a,b),_=>false};
    if s.ribbon_ui.dates.sync_stamp!=Some(s.snapshot.stamp)||!same_popup||s.ribbon_ui.dates.sync_blocked!=blocked{
        s.ribbon_ui.dates.sync_stamp=Some(s.snapshot.stamp);
        s.ribbon_ui.dates.sync_popup=popup;
        s.ribbon_ui.dates.sync_blocked=blocked;
        let mut desired=Vec::new();
        if !blocked{
        walk(&s.snapshot.tree,s.snapshot.stamp,&mut desired);
        if let Some(p)=s.ribbon_ui.popup.as_ref().filter(|p|p.managed.is_none()){
            if let Some(m)=p.owner.doc(s){
                let parent=p.path.last().unwrap_or(&p.id);
                if let Some(group)=m.controls.get(parent).filter(|c|c.kind==Kind::Group){
                    let mut g=menu::Gate::new(p);for id in &p.path{g=g.child(id)}
                    for c in visible(m,&group.children).filter(|c|c.kind==Kind::DateField&&m.can_activate(&c.id)){
                        if let Some(spec)=&c.date{desired.push((address(&p.owner,c,Some(g.clone())),spec.clone()));}
                    }
                }
            }
        }
    }
        let mut desired:HashMap<_,_>=desired.into_iter().map(|(a,v)|(a.slot.clone(),(a,v))).collect();
        s.ribbon_ui.dates.slots.retain(|key,slot|desired.get(key).is_some_and(|(a,_)|a.same_scope(&slot.a)));
        for(_, (a,spec))in desired.drain(){s.ribbon_ui.dates.install(a,&spec)}
    }
    if s.ribbon_ui.dates.calendar.as_ref().is_some_and(|c|!c.a.current(s)){
        s.ribbon_ui.dates.calendar=None;
    }
    // Durable exact terminal is part of the common worker snapshot, not a
    // lossy callback or model revision change. Reset only matching slot token.
    if let Some(terminal)=s.snapshot.ribbon_source_terminal.as_ref().cloned(){
        if let Some(d)=s.ribbon_ui.dates.slots.values_mut().find(|d|d.a.token==terminal.occurrence&&d.pending.as_ref().is_some_and(|p|p.receipt==terminal.receipt)){
            let base=d.draft.base();d.field.set_value(base);d.draft.rehydrate(base);d.pending=None;
        }
        if terminal.receipt.is_date(){let _=s.client.ribbon_source_terminal_ack(terminal.receipt);}
    }
    sync_mounts(s);
}
/// Record current actual physical V2 focus before dispatch moves it to the
/// calendar glyph. This is presentation state only, never an action receipt.
pub(in crate::gui) fn remember_native_focus(s:&mut WindowState,tx:&Tx){
    let Some(a)=s.ribbon_ui.dates.slots.values().find(|slot|slot.a.live(s)&&slot.a.focused_segment(tx).is_some()).map(|slot|slot.a.clone())else{return;};
    a.remember_focus(s,tx);
}
/// Whole bounded declaration rebuild from real live mounts. Calendar page
/// changes do not mutate the parsed document, so derive the actual 6x7 grid
/// from the same pinned MonthGrid and locale used by the renderer.
pub(in crate::gui) fn sync_mounts(s:&mut WindowState){
    use crate::gui::source_input::{Anchor,Action,Mount,marker};
    use crate::host::RibbonSourceKind;
    let mut mounts=Vec::new();
    for slot in s.ribbon_ui.dates.slots.values(){
        let a=&slot.a;
        let Some(spec)=a.model(s).filter(|v|v.source_owned&&!v.read_only)else{continue;};
        if !slot.mounted{continue;}
        // The exact parent menu panel is required for collapsed fields.
        let parent=if a.gate.is_some(){
            let Some(parent)=a.parent_portal(s)else{continue;};
            Some(parent)
        }else{
            if s.ribbon_ui.popup.is_some(){continue;} // unrelated menu active
            None
        };
        let mut portals:Vec<_>=parent.iter().cloned().collect();
        let mut anchors:Vec<_>=a.segment_keys().into_iter().map(|key|Anchor{key,role:"spinbutton",
            action:Action::DateEnter,portal:parent.clone()}).collect();
        if let Some(cal)=s.ribbon_ui.dates.calendar.as_ref().filter(|c|c.a.field.token==a.token&&c.a.current(s)){
            let Some(portal)=cal.a.portal(s)else{continue;};
            let first=spec.locale.as_deref().and_then(Weekday::try_first_day_from_locale).unwrap_or(Weekday::Sunday);
            let grid=MonthGrid::build(cal.state.view_month(),first);
            for day in grid.weeks.iter().flatten().flatten(){
                let value=day.date;
                anchors.push(Anchor{key:cal.a.day_key(value),role:"gridcell",action:Action::DateDay(value),portal:Some(portal.clone())});
            }
            if spec.show_today{
                anchors.push(Anchor{key:cal.a.today_key(),role:"button",action:Action::DateToday,portal:Some(portal.clone())});
            }
            portals.push(portal);
        }
        mounts.push(Mount{base_key:a.host_key(),marker:marker(a.token),target:a.owner.mount.to_string(),id:a.id.clone(),
            generation:a.owner.generation,revision:a.owner.revision,occurrence:a.token,anchors,portals,
            continuation:slot.pending.as_ref().map(|p|p.continuation),
            retiring_portal:slot.pending.as_ref().and_then(|p|p.retiring_portal.clone())});
    }
    s.ribbon_source_input.set_mounts(RibbonSourceKind::Date,mounts);
}
fn open_calendar(a:&Address,s:&mut WindowState,tx:&mut Tx){
    if super::owner_menu::popup_open_blocked(s){return;}
    if !a.writable(s)||s.geometry.viewport_width().unwrap_or(s.snapshot.tree.w)<252.
        ||s.geometry.viewport_height().unwrap_or(s.snapshot.tree.h)<250.{return;}
    if let Some(existing)=s.ribbon_ui.dates.calendar.as_ref().map(|v|v.a.clone()){
        if existing.field.token==a.token{existing.close(s,CloseDisposition::AnchorToggle,Some(tx));return;}
        existing.close(s,CloseDisposition::Away,Some(tx));
    }
    let Some(spec)=a.model(s).cloned()else{return};
    if s.ribbon_ui.popup.as_ref().is_some_and(|p|p.path.len()>=32){return;}
    if spec.source_owned&&(!s.ribbon_ui.popup_geometry||s.ribbon_source_input.current().is_none()){return;}
    let Some(slot)=a.get(s)else{return;};
    let selected=slot.draft.calendar_seed(&slot.field).filter(|&value|in_bounds(value,&spec));
    let return_key=a.focused_segment(tx).or_else(||slot.last_segment.clone());
    let lower=parse(spec.min.as_deref());let upper=parse(spec.max.as_deref());
    let anchor=selected.or_else(||today(&spec)).or(lower).or(upper).unwrap_or_else(||DatePickerState::new(None).focused());
    let anchor=lower.map_or(anchor,|lo|anchor.max(lo));let anchor=upper.map_or(anchor,|hi|anchor.min(hi));
    let mark=menu::next_overlay_mark();
    if mark==0{return;}
    let ca=CalendarAddress{field:a.clone(),session:Rc::new(()),token:mark,key:format!("{}-calendar-{}",a.key(),mark)};
    s.ribbon_ui.dates.calendar=Some(Calendar{a:ca,state:DatePickerState::with_focus(selected,anchor),return_key});
    sync_mounts(s);
}
pub(super) fn focus_key(s:&WindowState,o:&Owner,id:&str,gate:Option<&menu::Gate>)->Option<String>{
    let m=o.doc(s)?;let c=m.controls.get(id)?;
    let a=address(o,c,gate.cloned());let slot=s.ribbon_ui.dates.slots.get(&a.slot).filter(|d|d.a.same_scope(&a)&&d.mounted)?;
    Some(slot.a.first(c.date.as_ref()?))
}
fn owns_key(d:&Slot,key:&str)->bool{
    let prefix=format!("{}-",d.a.key());
    key.split('/').any(|x|x.starts_with(&prefix))
}
pub(super) fn owns_focus(s:&WindowState,key:&str)->bool{
    s.ribbon_ui.dates.slots.values().any(|d|d.a.live(s)&&owns_key(d,key))
}
pub(super) fn owns_field_focus(s:&WindowState,o:&Owner,id:&str,gate:Option<&menu::Gate>,key:&str)->bool{
    let Some(c)=o.doc(s).and_then(|m|m.controls.get(id))else{return false};
    let a=address(o,c,gate.cloned());
    s.ribbon_ui.dates.slots.get(&a.slot).is_some_and(|d|d.a.same_scope(&a)&&d.a.live(s)&&owns_key(d,key))
}
const BUTTON_WIDTH:f32=26.;
pub(super) const STACKED_CAPTION_HEIGHT:f32=22.;

// No active child, occurrence marker, or picker when the actual surface
// cannot contain the authored field and its independent caption.
pub(super) fn unavailable(p:&Paint<'_>,c:&Control,w:f32,h:f32)->El{
    el().size(w.max(0.),h.max(0.)).clip_rounded(0.).inert().disabled(true)
        .label(title(c)).help("Widen the window to edit the date")
        .child(text(format!("{}: widen window",title(c))).font(rune::TextStyle::new(12.,400.))
            .color(p.normal_ink).truncate().inert().a11y_hidden())
}
pub(super) fn element(p:&Paint<'_>,c:&Control,w:f32,h:f32,gate:Option<menu::Gate>,layers:&mut Vec<El>)->El{
    element_layout(p,c,w,h,None,gate,layers)
}
pub(super) fn element_stacked(p:&Paint<'_>,c:&Control,w:f32,h:f32,gate:menu::Gate,layers:&mut Vec<El>)->El{
    element_layout(p,c,w,h,Some(STACKED_CAPTION_HEIGHT),Some(gate),layers)
}
pub(super) fn element_compact(p:&Paint<'_>,c:&Control,w:f32,h:f32,layers:&mut Vec<El>)->El{
    if h!=layout::DATE_COMPACT_ROW_H||c.label.is_empty(){
        return unavailable(p,c,w,h);
    }
    element_layout(p,c,w,layout::DATE_COMPACT_FIELD_H,Some(layout::DATE_COMPACT_CAPTION_H),None,layers)
}
fn element_layout(p:&Paint<'_>,c:&Control,w:f32,h:f32,stacked_caption:Option<f32>,gate:Option<menu::Gate>,layers:&mut Vec<El>)->El{
    let widths=layout::date_widths(c);
    let stacked=stacked_caption.is_some();
    let required=if stacked { widths.field.max(widths.caption) } else { widths.total() };
    let caption_h=if widths.caption>0. {stacked_caption.unwrap_or(0.)}else{0.};
    let total_h=h+caption_h;
    if !w.is_finite()||w<required||!h.is_finite()||h<=0.{
        return unavailable(p,c,w,total_h);
    }
    let field_x=if stacked{0.}else{widths.caption};
    let field_w=widths.field-BUTTON_WIDTH;
    let Some(spec)=c.date.as_ref()else{return el().size(w,total_h)};
    let caption=|root:El|if widths.caption>0.{
        root.child(text(&c.label).font(rune::TextStyle::new(12.,400.)).color(p.normal_ink)
            .truncate().align(rune::Align::Start).align_y(rune::Align::Center)
            .absolute(0.,0.).size(widths.caption,if stacked{caption_h}else{h}).inert().a11y_hidden())
    }else{root};
    let a=address(&p.o,c,gate);
    let slot=p.s.ribbon_ui.dates.slots.get(&a.slot).filter(|d|d.a.same_scope(&a));
    let snapshot;
    let state=if let Some(d)=slot{&d.field}else{snapshot=DateFieldState::new(parse(spec.value.as_deref()));&snapshot};
    let exact_labels=labels(spec);
    let fixed=if spec.source_owned{
        slot.and_then(|d|d.geometry.get(p.s.theme.kit(),&exact_labels,spec.locale.as_deref()))
            .filter(|plan|plan.required<=field_w)
    }else{None};
    let enabled=p.enabled&&p.m.can_activate(&c.id)&&widths.field>=160.&&(!spec.source_owned||fixed.is_some());
    let can_popup=enabled&&!spec.read_only&&p.window_width>=252.&&p.window_height>=250.&&!super::owner_menu::popup_open_blocked(p.s);
    let mut field=DateField::new(state).label(title(c)).height(h).width(Some(field_w))
        .leading_icon(false).show_picker(false).whole_selection(true)
        .allow_empty(spec.allow_empty).read_only(spec.read_only||slot.is_some_and(|d|d.pending.is_some()))
        .disabled(!enabled||slot.is_some_and(|d|d.pending.is_some())).labels(exact_labels);
    if let Some(plan)=fixed{field=field.fixed_segment_widths(plan.widths)}
    if let Some(tag)=&spec.locale{field=field.locale(tag);}
    if let Some(min)=parse(spec.min.as_deref()){field=field.min(min);}
    if let Some(max)=parse(spec.max.as_deref()){field=field.max(max);}
    if let Some(slot)=slot{
        let a=slot.a.clone();let getter=a.clone();let observer=a.clone();let keys=a.clone();
        field=field.key(a.key()).on_edit_opt(move|s:&mut WindowState|{
            if !getter.live(s)||getter.model(s).is_some_and(|v|v.source_owned&&
                (s.snapshot.ribbon_source_pending||s.snapshot.ribbon_source_terminal.is_some())){return None}
            s.ribbon_ui.dates.slots.get_mut(&getter.slot).filter(|d|d.a.token==getter.token&&d.pending.is_none()).map(|d|&mut d.field)
        }).on_gesture(move|s:&mut WindowState,g,tx|observer.signal(s,g,tx))
        .on_focus_change({let a=a.clone();move|s:&mut WindowState,gain,tx|{if gain{a.remember_focus(s,tx);}}})
        .on_key(move|s:&mut WindowState,ev,tx|{
            if !keys.writable(s){return false}
            keys.remember_focus(s,tx);
            let extra=tx.key_modifier_state();
            if extra.alt_graph()||extra.hyper()||extra.xkb_meta()||tx.key_repeat(){return false;}
            if ev.key==Key::Escape&&!(ev.mods.alt||ev.mods.ctrl||ev.mods.shift||ev.mods.cmd||ev.mods.logo){
                if let Some(d)=s.ribbon_ui.dates.slots.get_mut(&keys.slot).filter(|d|d.draft.dirty()){
                    d.draft.escape();keys.restore(s);tx.blur();return true
                }
                return false
            }
            if ev.key==Key::Down&&ev.mods.alt&&!ev.mods.shift&&!ev.mods.ctrl&&!ev.mods.cmd&&!ev.mods.logo{open_calendar(&keys,s,tx);return true}
            false
        });
        let key=a.trigger();let mount=a.clone();let unmount=a.clone();let click=a.clone();
        let button=IconButton::new(&rune_kit_core::glyphs::CALENDAR).variant(IconButtonVariant::Ghost)
            .label("Choose date").disabled(!can_popup||slot.pending.is_some())
            .on_press(move|s:&mut WindowState,tx:&mut Tx|{if can_popup{open_calendar(&click,s,tx)}}).build(p.s.theme.kit())
            .key(key.clone()).size(BUTTON_WIDTH,h).has_popup(rune::HasPopup::Dialog).press_on_return()
            .expanded(p.s.ribbon_ui.dates.calendar.as_ref().is_some_and(|v|v.a.field.token==a.token));
        let root=caption(el().key(a.host_key()).test_id(crate::gui::source_input::marker(a.token)).size(w,total_h));
        let result=root.child(field.build(p.s.theme.kit(),layers).absolute(field_x,caption_h))
            .child(button.absolute(field_x+field_w,caption_h))
            .on_focus_within_change({let address=a.clone();move|s:&mut WindowState,within,tx|{
                if !within&&address.live(s)&&!address.in_composite(s,tx){
                    address.discard(s);
                    if let Some(cal)=s.ribbon_ui.dates.calendar.as_ref().filter(|c|c.a.field.token==address.token).map(|c|c.a.clone()){
                        cal.close(s,CloseDisposition::Away,Some(tx));
                    }
                }
            }})
            .on_mount(move|s:&mut WindowState,_|{
                if mount.model(s).is_none(){
                    if s.ribbon_ui.dates.slots.get(&mount.slot).is_some_and(|d|d.a.token==mount.token){
                        s.ribbon_ui.dates.slots.remove(&mount.slot);s.ribbon_ui.dates.sync_stamp=None;
                    }
                    return;
                }
                if let Some(d)=s.ribbon_ui.dates.slots.get_mut(&mount.slot).filter(|d|d.a.token==mount.token&&d.a.same_scope(&mount)){d.mounted=true}
                sync_mounts(s);
            }).on_unmount(move|s:&mut WindowState,_|{
                let still_current=unmount.model(s).is_some();
                s.ribbon_ui.dates.unmount(&unmount,still_current);
                sync_mounts(s);
            });
        if let Some(cal)=p.s.ribbon_ui.dates.calendar.as_ref().filter(|v|v.a.field.token==a.token&&v.a.current(p.s)){
            calendar(p,spec,cal,layers);
        }
        return result;
    }
    // A passive model snapshot when there is no eligible live occurrence.
    // No fake/scratch mutable DateField binding, no owner callback.
    caption(el().size(w,total_h)).child(field.disabled(true).build(p.s.theme.kit(),layers).absolute(field_x,caption_h))
}
fn calendar(p:&Paint<'_>,spec:&RibbonDate,cal:&Calendar,layers:&mut Vec<El>){
    let a=cal.a.clone();let get=a.clone();let select=a.clone();let escape=a.clone();
    let mut picker=DatePicker::new(&cal.state).key(a.picker_key()).labels(labels(spec))
        .on_edit_opt(move|s:&mut WindowState|{
            if !get.current(s){return None}
            s.ribbon_ui.dates.calendar.as_mut().map(|cal|&mut cal.state)
        }).on_select_tx(move|s:&mut WindowState,v,tx|select.select(s,v,false,tx))
        .on_escape(move|s:&mut WindowState,tx|{escape.close(s,CloseDisposition::Escape,Some(tx));});
    if let Some(tag)=&spec.locale{picker=picker.locale(tag);}
    if let Some(min)=parse(spec.min.as_deref()){picker=picker.min(min);}
    if let Some(max)=parse(spec.max.as_deref()){picker=picker.max(max);}
    if let Some(now)=today(spec){picker=picker.today(now);}
    let mut kit=p.s.theme.kit().clone();
    if p.s.ribbon_ui.popup_geometry{kit.radius=rune_kit_core::Radius::square();kit.elevation.md.clear();kit.elevation.floating.clear();}
    let mut body=rune::col().child(picker.build(&kit));
    if spec.show_today{
        let t=a.clone();let enabled=today(spec).is_some_and(|v|in_bounds(v,spec));
        body=body.child(Button::new(today_caption(spec)).disabled(!enabled).on_press(move|s:&mut WindowState,tx:&mut Tx|{
            if let Some(v)=t.field.model(s).and_then(today){t.select(s,v,true,tx);}
        }).build(&kit).key(a.today_key()).press_on_return());
    }
    let close=a.clone();let from=layers.len();
    Popover::new(format!("{}-portal",a.key)).content_key(a.key.clone()).anchor_key(a.field.trigger())
        .open(true).focus_return(false).non_blocking_dismiss(true).exclude_anchor_press(true).close_on_escape(false)
        .width(252.).padding(6.)
        .surface_fill(kit.c.surface_raised.alpha(1.0)).shadows(Vec::<rune::Shadow>::new())
        .child(body).on_close_tx(move|s:&mut WindowState,tx|{close.close(s,CloseDisposition::Away,Some(tx));})
        .build_overlay(&kit,layers);
    let marker=menu::inspect_plan(p.s).marker(&a.key);
    for layer in &mut layers[from..]{
        if layer.key_ref()!=Some(a.key.as_str()){continue;}
        let esc=a.clone();let mount=a.clone();
        let mut panel=std::mem::replace(layer,el())
            .on_key_preview(move|s:&mut WindowState,ev,tx|{
                if ev.key==Key::Escape&&esc.current(s){
                    let extra=tx.key_modifier_state();
                    if !tx.key_repeat()&&!(ev.mods.alt||ev.mods.ctrl||ev.mods.shift||ev.mods.cmd||ev.mods.logo)&&
                        !extra.alt_graph()&&!extra.hyper()&&!extra.xkb_meta(){
                        esc.close(s,CloseDisposition::Escape,Some(tx));
                    }
                    return true
                }
                false
            }).on_mount(move|s:&mut WindowState,tx|{
                if !mount.current(s)||!mount.field.writable(s){return;}
                if let Some(c)=s.ribbon_ui.dates.calendar.as_ref().filter(|c|c.a.token==mount.token){
                    tx.focus(mount.day_key(c.state.focused()),true);
                }
            });
        if p.s.ribbon_ui.popup_geometry{
            // The embedded physical mask changes atomically to a real fully
            // visible panel. Do not animate this native-interactive surface.
            // The ordinary standalone DatePicker keeps its Kit transition.
            panel=panel.transition(rune::Transition::none());
        }
        if let Some(ref marker)=marker{panel=panel.test_id(marker.clone())}
        *layer=panel;
    }
}
// Public only to the shared internal bounded popup presenter.
pub(in crate::gui) fn geometry(s:&WindowState)->Option<(u64,u64,u64,String)>{
    let c=s.ribbon_ui.dates.calendar.as_ref().filter(|c|c.a.current(s))?;
    Some((c.a.token,c.a.token,c.a.field.owner.revision,c.a.key.clone()))
}
pub(in crate::gui) fn dismiss_geometry(s:&mut WindowState,why:CloseDisposition)->bool{
    let Some(a)=s.ribbon_ui.dates.calendar.as_ref().map(|x|x.a.clone())else{return false};
    a.close(s,why,None)
}

#[cfg(test)]
#[path="gui_ribbon_date_tests.rs"]
mod actual_tests;


// Read-only retained actual DateField state, test-only. No permission.
#[cfg(test)]
pub(in crate::gui) fn calendar_test_state(s:&WindowState,id:&str)->(String,Option<String>,Option<String>,bool,Option<u64>){
    let Some(slot)=s.ribbon_ui.dates.slots.values().find(|d|d.a.id==id&&d.mounted)else{return(String::new(),None,None,false,None)};
    let a=&slot.a;
    (a.segment_keys()[2].clone(),Some(a.trigger()),slot.field.value().map(|v|v.to_string()),slot.draft.dirty(),
        s.ribbon_ui.dates.calendar.as_ref().map(|cal|cal.a.token))
}
