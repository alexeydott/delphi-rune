// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Source-owned retained single-line Ribbon search. Real submit uses the
//! existing exact native SearchSubmit receipt; draft/clear are local events.
use super::*;
use crate::ribbon::{SearchBox,SearchGlyph,SearchLocalIntent,SearchSubmitTrigger,SearchValueState};
use crate::host::{RibbonSourceAnchor,RibbonSourceContinuation,RibbonSourceKind,SourceContinuationMode};
use rune::{edit_access_opt,text_input,Align,TextEdit,TextStyle};
use std::{collections::HashMap,rc::Rc,sync::atomic::{AtomicU64,Ordering}};

#[derive(Clone)]
struct Address{owner:Owner,id:String,slot:String,token:u64,gate:Option<menu::Gate>}
impl Address{
    fn same_scope(&self,o:&Self)->bool{
        self.owner.same(&o.owner)&&self.owner.revision==o.owner.revision&&
        self.owner.stamp.control_scope==o.owner.stamp.control_scope&&self.owner.stamp.geometry_revision==o.owner.stamp.geometry_revision&&
        self.id==o.id&&self.slot==o.slot&&match(&self.gate,&o.gate){(None,None)=>true,(Some(a),Some(b))=>a.same_scope(b),_=>false}
    }
    fn model<'a>(&self,s:&'a WindowState)->Option<&'a SearchBox>{
        if blocked_by_app_overlay(&s.snapshot)||s.ribbon_ui.file_mount.is_some()||s.ribbon_ui.chrome.is_customizing()||s.ribbon_ui.utilities.modal()||
            self.gate.as_ref().is_some_and(|g|!g.current(&s.ribbon_ui)){return None;}
        if self.owner.stamp.control_scope!=s.snapshot.stamp.control_scope||self.owner.stamp.geometry_revision!=s.snapshot.stamp.geometry_revision{return None;}
        let m=self.owner.doc(s).filter(|m|m.revision==self.owner.revision&&m.can_activate(&self.id))?;
        m.controls.get(&self.id)?.search_box.as_ref()
    }
    fn prefix(&self)->String{format!("{}-{}",self.slot,self.token)}
    fn base(&self)->String{format!("{}-host",self.prefix())}
    fn field(&self)->String{format!("{}-text",self.prefix())}
    fn glyph(&self,submit:bool)->String{format!("{}-{}",self.prefix(),if submit{"submit"}else{"clear"})}
    fn logical(&self)->String{self.owner.key("search-logical",&self.id)}
    fn get<'a>(&self,s:&'a WindowState)->Option<&'a Slot>{
        s.ribbon_ui.searches.slots.get(&self.slot).filter(|d|d.a.token==self.token&&d.a.same_scope(self))
    }
    fn live(&self,s:&WindowState)->bool{self.model(s).is_some()&&self.get(s).is_some_and(|d|d.mounted)}
    fn writable(&self,s:&WindowState)->bool{self.live(s)&&!s.snapshot.ribbon_source_pending&&s.ribbon_source_input.current().is_some()&&!s.ribbon_source_input.faulted()&&(self.gate.is_some()||s.ribbon_ui.popup.is_none())&&self.get(s).is_some_and(|d|d.pending.is_none())}
    fn parent_portal(&self,s:&WindowState)->Option<crate::gui::source_input::Portal>{
        let gate=self.gate.as_ref()?;
        let pop=s.ribbon_ui.popup.as_ref().filter(|p|gate.current(&s.ribbon_ui)&&p.managed.is_none()&&p.owner.same(&self.owner))?;
        let plan=menu::inspect_plan(s);if pop.overlay_token==0||pop.overlay_mark==0||plan.token()!=pop.overlay_token{return None;}
        let key=gate.level_panel_key(&self.owner);
        Some(crate::gui::source_input::Portal{token:pop.overlay_mark,marker:plan.marker(&key)?,key,role:"menu",geometry_token:Some(pop.overlay_token)})
    }
    fn restore_last(&self,s:&mut WindowState){
        if let Some(d)=s.ribbon_ui.searches.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token&&d.pending.is_none()){
            if d.edit.text!=d.raw{d.edit.replace_text(d.raw.clone());}
        }
    }
    fn publish_local(&self,s:&mut WindowState,intent:SearchLocalIntent,new_raw:String,state:SearchValueState)->bool{
        if !self.writable(s){return false;}
        // Retain the actual unchanged immutable source+ancestor objects, not
        // a rebased stale receipt or a guessed value comparison.
        let Some(chain)=self.owner.doc(s).and_then(|m|draft_chain(m,&self.id))else{return false;};
        let Ok(sequence)=NEXT_LOCAL.try_update(Ordering::Relaxed,Ordering::Relaxed,|n|n.checked_add(1))else{self.restore_last(s);return false;};
        let ok=s.client.ribbon_search_local(self.owner.stamp,&self.owner.mount,self.owner.generation,self.owner.revision,&self.id,self.token,sequence,intent).is_ok();
        if !ok{self.restore_last(s);s.refresh();return false;}
        if let Some(d)=s.ribbon_ui.searches.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token&&d.pending.is_none()){
            if d.edit.text!=new_raw{d.edit.replace_text(new_raw.clone());}
            d.raw=new_raw.clone();d.state=state;
            s.ribbon_ui.searches.drafts.insert(self.logical(),Draft{owner:self.owner.clone(),chain,raw:new_raw.clone(),state});
            // A collapsed popup and its retained deck share data only, never
            // occurrence or native receipt. Update the nonauthoritative face.
            for other in s.ribbon_ui.searches.slots.values_mut().filter(|v|v.a.token!=self.token&&v.a.logical()==self.logical()&&
                v.a.owner.revision==self.owner.revision&&v.pending.is_none()&&!v.edit.is_composing()){
                other.raw=new_raw.clone();other.state=state;other.edit.replace_text(new_raw.clone());
            }
        }
        // Reconcile exact authority; a callback's arbitrary newer model/owner
        // is never adopted into the old mounted occurrence.
        s.refresh();sync_mounts(s);
        self.live(s)
    }
    fn changed(&self,s:&mut WindowState){
        if !self.writable(s){return;}
        let Some(d)=self.get(s).filter(|d|!d.edit.is_composing())else{return;};
        let raw=d.edit.text.clone();
        if d.raw==raw&&d.state==SearchValueState::Text{return;}
        if !self.model(s).is_some_and(|spec|spec.accepts_draft(&raw).is_ok()){
            self.restore_last(s);return;
        }
        if let Some(gate)=self.gate.as_ref(){gate.disarm_keytips(&mut s.ribbon_ui);}else{s.ribbon_ui.tips=None;}
        self.publish_local(s,SearchLocalIntent::Draft(raw.clone()),raw,SearchValueState::Text);
    }
    fn clear(&self,s:&mut WindowState,tx:&mut Tx){
        if !self.writable(s){return;}
        let Some(d)=self.get(s).filter(|d|!d.edit.is_composing()&&d.edit.text==d.raw)else{return;};
        if !self.model(s).is_some_and(|v|v.clear_visible_for(&d.raw)){return;}
        let raw=d.raw.clone();
        if self.publish_local(s,SearchLocalIntent::Clear{actual_draft:raw},String::new(),SearchValueState::Null){tx.focus(self.field(),true);}
    }
    fn submit(&self,s:&mut WindowState,trigger:SearchSubmitTrigger){
        #[cfg(test)]
        eprintln!("SEARCH-DIAG submit trigger={:?} writable={} live={} pending={} native={} faulted={}",trigger,self.writable(s),self.live(s),s.snapshot.ribbon_source_pending,s.ribbon_source_input.current().is_some(),s.ribbon_source_input.faulted());
        if !self.writable(s){return;}
        #[cfg(test)]
        if let Some(d)=self.get(s){eprintln!("SEARCH-DIAG draft equal={} composing={} locally_pending={}",d.edit.text==d.raw,d.edit.is_composing(),d.pending.is_some());}
        let Some(d)=self.get(s).filter(|d|!d.edit.is_composing()&&d.edit.text==d.raw)else{return;};
        let raw=d.raw.clone();let state=d.state;
        let glyph=trigger==SearchSubmitTrigger::Glyph;let shift=trigger==SearchSubmitTrigger::ShiftEnter;
        let key=if glyph{self.glyph(true)}else{self.field()};
        let Some(proof)=crate::gui::source_input::take_search(s,&key,self.token,glyph,shift)else{
            #[cfg(test)] eprintln!("SEARCH-DIAG submit no captured proof");
            return;
        };
        // The immutable Drawn exposure detail is the authored Shift
        // allowance, not the actual modifier. take_search has already matched
        // the captured exact actual key action including its actual Shift.
        let exact=if glyph{proof.exposure.action==RibbonSourceAnchor::SearchGlyph&&proof.exposure.detail.is_empty()}
            else{proof.exposure.action==RibbonSourceAnchor::SearchEnter&&self.model(s).is_some_and(|v|proof.exposure.detail==v.shift_enter.to_string())};
        #[cfg(test)]
        eprintln!("SEARCH-DIAG proof exact={} action={:?} detail={:?} frame={} occurrence={} input_tag={} portal={}",exact,proof.exposure.action,proof.exposure.detail,proof.exposure.frame,proof.exposure.occurrence,proof.input_tag,proof.exposure.portal);
        if !exact{return;}
        let original_portal=proof.exposure.portal;
        let id=self.id.clone();
        let offered=s.client.ribbon_source_offer(self.owner.stamp,&self.owner.mount,&self.id,self.owner.generation,
            self.owner.revision,self.token,RibbonSourceKind::SearchSubmit,proof,move|m|m.search_submit_offer(&id,raw,state,trigger));
        #[cfg(test)]
        eprintln!("SEARCH-DIAG worker offer status={:?}",offered.as_ref().map(|_|()));
        let Ok(receipt)=offered else{return;};
        if let Some(d)=s.ribbon_ui.searches.slots.get_mut(&self.slot).filter(|d|d.a.token==self.token){
            d.pending=Some(RibbonSourceContinuation{receipt,mode:SourceContinuationMode::PendingMasked,original_portal});
        }
        s.refresh();sync_mounts(s);
    }
    fn key(&self,s:&mut WindowState,ev:&KeyEvent,tx:&mut Tx)->bool{
        #[cfg(test)]
        if ev.key==Key::Enter {
            let extra=tx.key_modifier_state();
            eprintln!("SEARCH-DIAG key Enter shift={} ctrl={} alt={} cmd={} logo={} altgraph={} hyper={} meta={} repeat={} writable={} composing={} focused={:?} within={}",ev.mods.shift,ev.mods.ctrl,ev.mods.alt,ev.mods.cmd,ev.mods.logo,extra.alt_graph(),extra.hyper(),extra.xkb_meta(),tx.key_repeat(),self.writable(s),self.get(s).is_some_and(|d|d.edit.is_composing()),tx.focused(),tx.focus_within(&self.field()));
        }
        if ev.key!=Key::Enter||ev.mods.alt||ev.mods.ctrl||ev.mods.cmd||ev.mods.logo{return false;}
        let extra=tx.key_modifier_state();if extra.alt_graph()||extra.hyper()||extra.xkb_meta(){return false;}
        if !self.writable(s){return true;}
        if self.get(s).is_some_and(|d|d.edit.is_composing())||tx.key_repeat(){return true;}
        if ev.mods.shift&&!self.model(s).is_some_and(|v|v.shift_enter){return false;}
        if !tx.focus_within(&self.field()){return true;}
        self.submit(s,if ev.mods.shift{SearchSubmitTrigger::ShiftEnter}else{SearchSubmitTrigger::Enter});true
    }
}
#[derive(Clone)]
struct Draft{owner:Owner,chain:Vec<Arc<Control>>,raw:String,state:SearchValueState}
// Model patching shares untouched Arc<Control>s. Retain the strong prior
// identity, including every ancestor: even hide/restore or replace/recreate
// ABA cannot be mistaken for the original unchanged authored source.
fn draft_chain(m:&Model,id:&str)->Option<Vec<Arc<Control>>>{
    if !m.can_activate(id){return None;}
    let mut c=m.controls.get(id)?;
    if c.search_box.is_none(){return None;}
    let mut chain=Vec::new();
    loop {
        if chain.len()>=16{return None;}
        chain.push(c.clone());
        let Some(parent)=c.parent.as_deref()else{return Some(chain);};
        c=m.controls.get(parent)?;
    }
}
impl Draft{
    fn matches(&self,a:&Address)->bool{self.owner.same(&a.owner)&&self.owner.revision==a.owner.revision}
    fn retain_for(&mut self,a:&Address,chain:&[Arc<Control>],source_pending:bool)->bool{
        if !self.owner.same(&a.owner){return false;}
        if self.owner.revision==a.owner.revision{return true;} // existing responsive move policy
        // Do not adopt an invisible/intermediate source turn, a changed control
        // scope/geometry, an old source pending receipt, or a skipped revision.
        // The new physical occurrence/Drawn is always separately established.
        if source_pending||self.owner.revision.checked_add(1)!=Some(a.owner.revision)||
            self.owner.stamp.control_scope!=a.owner.stamp.control_scope||
            self.owner.stamp.geometry_revision!=a.owner.stamp.geometry_revision||
            self.chain.len()!=chain.len()||!self.chain.iter().zip(chain).all(|(old,new)|Arc::ptr_eq(old,new)){return false;}
        self.owner=a.owner.clone();true
    }
}
struct Slot{a:Address,mounted:bool,edit:TextEdit,raw:String,state:SearchValueState,pending:Option<RibbonSourceContinuation>}
#[derive(Default)]
pub(super) struct Local{slots:HashMap<String,Slot>,drafts:HashMap<String,Draft>,sync_stamp:Option<ViewStamp>,sync_popup:Option<Rc<()>>,sync_blocked:bool}
static NEXT:AtomicU64=AtomicU64::new(1);
static NEXT_LOCAL:AtomicU64=AtomicU64::new(1); // nonrecycled across actual local occurrences
impl Local{
    fn next()->Option<u64>{NEXT.try_update(Ordering::Relaxed,Ordering::Relaxed,|n|n.checked_add(1)).ok()}
    pub(super) fn retire(&mut self,o:&Owner){self.sync_stamp=None;self.slots.retain(|_,d|!d.a.owner.same(o));self.drafts.retain(|_,d|!d.owner.same(o));}
    fn install(&mut self,mut a:Address,spec:&SearchBox){
        if self.slots.get(&a.slot).is_some_and(|d|d.a.same_scope(&a)){return;}
        let Some(token)=Self::next()else{return;};a.token=token;
        let draft=self.drafts.get(&a.logical()).filter(|d|d.matches(&a));
        let (raw,state)=draft.map_or_else(||(spec.text.clone(),spec.value_state),|d|(d.raw.clone(),d.state));
        let edit=TextEdit::new(&raw);
        self.slots.insert(a.slot.clone(),Slot{a,mounted:false,edit,raw,state,pending:None});
    }
    fn unmount(&mut self,a:&Address,still_current:bool){
        if !self.slots.get(&a.slot).is_some_and(|d|d.a.token==a.token&&d.mounted){return;}
        let Some(mut old)=self.slots.remove(&a.slot)else{return;};
        if !still_current{self.sync_stamp=None;return;}
        let Some(token)=Self::next()else{return;};old.a.token=token;old.mounted=false;old.pending=None;old.edit=TextEdit::new(&old.raw);
        self.slots.insert(a.slot.clone(),old);
    }
}
fn addr(o:&Owner,c:&Control,gate:Option<menu::Gate>)->Address{Address{owner:o.clone(),id:c.id.clone(),slot:o.key(if gate.is_some(){"search-popup"}else{"search-deck"},&c.id),token:0,gate}}

pub(in crate::gui) fn sync(s:&mut WindowState){
    fn walk(n:&UiNode,stamp:ViewStamp,desired:&mut Vec<(Address,SearchBox)>){
        if !n.enabled||!n.visible{return;}
        if let Some(m)=n.ribbon.as_deref(){let o=Owner::new(&n.name,stamp,m);
            for c in m.controls.values().filter(|c|c.kind==Kind::SearchBox&&m.can_activate(&c.id)){
                if let Some(spec)=&c.search_box{desired.push((addr(&o,c,None),spec.clone()));}
            }
        }
        for i in n.interactive_indices(){walk(&n.children[i],stamp,desired);}
    }
    let blocked=blocked_by_app_overlay(&s.snapshot)||s.ribbon_ui.file_mount.is_some()||s.ribbon_ui.chrome.is_customizing()||s.ribbon_ui.utilities.modal();
    let popup=s.ribbon_ui.popup.as_ref().map(|p|p.level_session.clone());
    let same_popup=match(&s.ribbon_ui.searches.sync_popup,&popup){(None,None)=>true,(Some(a),Some(b))=>Rc::ptr_eq(a,b),_=>false};
    if s.ribbon_ui.searches.sync_stamp!=Some(s.snapshot.stamp)||!same_popup||s.ribbon_ui.searches.sync_blocked!=blocked{
        s.ribbon_ui.searches.sync_stamp=Some(s.snapshot.stamp);s.ribbon_ui.searches.sync_popup=popup;s.ribbon_ui.searches.sync_blocked=blocked;
        let mut desired=Vec::new();
        if !blocked{
            walk(&s.snapshot.tree,s.snapshot.stamp,&mut desired);
            if let Some(p)=s.ribbon_ui.popup.as_ref().filter(|p|p.managed.is_none()){
                if let Some(m)=p.owner.doc(s){let parent=p.path.last().unwrap_or(&p.id);
                    if let Some(group)=m.controls.get(parent).filter(|c|c.kind==Kind::Group){
                        let mut g=menu::Gate::new(p);for id in &p.path{g=g.child(id)}
                        for c in visible(m,&group.children).filter(|c|c.kind==Kind::SearchBox&&m.can_activate(&c.id)){
                            if let Some(spec)=&c.search_box{desired.push((addr(&p.owner,c,Some(g.clone())),spec.clone()));}
                        }
                    }
                }
            }
        }
        // Draft data (not source authority) also survives one actual unrelated
        // revision if the entire immutable authored Search+ancestor path and
        // owner scope are unchanged. A genuinely changed value/policy or
        // hidden/retired path falls back to the new authored source.
        let logical:HashMap<_,_>=desired.iter().filter_map(|(a,_)|{
            let chain=draft_chain(a.owner.doc(s)?,&a.id)?;
            Some((a.logical(),(a.clone(),chain)))
        }).collect();
        let pending=s.snapshot.ribbon_source_pending;
        s.ribbon_ui.searches.drafts.retain(|k,d|logical.get(k).is_some_and(|(a,chain)|d.retain_for(a,chain,pending)));
        let desired:HashMap<_,_>=desired.into_iter().map(|(a,v)|(a.slot.clone(),(a,v))).collect();
        s.ribbon_ui.searches.slots.retain(|k,d|desired.get(k).is_some_and(|(a,_)|a.same_scope(&d.a)));
        for(_, (a,v))in desired{s.ribbon_ui.searches.install(a,&v);}
    }
    if let Some(terminal)=s.snapshot.ribbon_source_terminal.as_ref().cloned().filter(|t|t.receipt.kind==RibbonSourceKind::SearchSubmit){
        if let Some(d)=s.ribbon_ui.searches.slots.values_mut().find(|d|d.a.token==terminal.occurrence&&d.pending.as_ref().is_some_and(|p|p.receipt==terminal.receipt)){
            d.pending=None;if d.edit.text!=d.raw{d.edit.replace_text(d.raw.clone());}
        }
        let _=s.client.ribbon_source_terminal_ack(terminal.receipt);
    }
    sync_mounts(s);
}
pub(in crate::gui) fn sync_mounts(s:&mut WindowState){
    use crate::gui::source_input::{Anchor,Action,Mount,marker};
    let mut mounts=Vec::new();
    for d in s.ribbon_ui.searches.slots.values(){
        let a=&d.a;let Some(spec)=a.model(s)else{continue;};if !d.mounted{continue;}
        let parent=if a.gate.is_some(){let Some(p)=a.parent_portal(s)else{continue;};Some(p)}else{if s.ribbon_ui.popup.is_some(){continue;}None};
        let mut anchors=vec![Anchor{key:a.field(),role:"textbox",action:Action::SearchEnter{shift:spec.shift_enter},portal:parent.clone()}];
        if spec.submit.is_some(){anchors.push(Anchor{key:a.glyph(true),role:"button",action:Action::SearchGlyph,portal:parent.clone()});}
        mounts.push(Mount{base_key:a.base(),marker:marker(a.token),target:a.owner.mount.to_string(),id:a.id.clone(),
            generation:a.owner.generation,revision:a.owner.revision,occurrence:a.token,anchors,portals:parent.into_iter().collect(),
            continuation:d.pending,retiring_portal:None});
    }
    s.ribbon_source_input.set_mounts(RibbonSourceKind::SearchSubmit,mounts);
}
pub(super) fn focus_key(s:&WindowState,o:&Owner,id:&str,gate:Option<&menu::Gate>)->Option<String>{
    let c=o.doc(s)?.controls.get(id)?;let a=addr(o,c,gate.cloned());
    let d=s.ribbon_ui.searches.slots.get(&a.slot).filter(|d|d.a.same_scope(&a)&&d.a.writable(s))?;Some(d.a.field())
}
fn owns(d:&Slot,k:&str)->bool{let prefix=format!("{}-",d.a.prefix());k.split('/').any(|v|v.starts_with(&prefix))}
pub(super) fn owns_focus(s:&WindowState,k:&str)->bool{s.ribbon_ui.searches.slots.values().any(|d|d.a.live(s)&&owns(d,k))}
pub(super) fn owns_field_focus(s:&WindowState,o:&Owner,id:&str,gate:Option<&menu::Gate>,k:&str)->bool{
    let Some(c)=o.doc(s).and_then(|m|m.controls.get(id))else{return false;};let a=addr(o,c,gate.cloned());
    s.ribbon_ui.searches.slots.get(&a.slot).is_some_and(|d|d.a.same_scope(&a)&&d.a.live(s)&&owns(d,k))
}
pub(super) fn has_composition(s:&WindowState)->bool{s.ribbon_ui.searches.slots.values().any(|d|d.a.live(s)&&d.edit.is_composing())}

pub(super) fn glyph_width(spec:&SearchBox)->f32{spec.clear.iter().chain(spec.submit.iter()).map(|v|f32::from(v.width)).sum()}
fn glyph(p:&Paint<'_>,g:&SearchGlyph,a:Option<&Address>,submit:bool,w:f32,h:f32,en:bool)->El{
    let t=p.palette;
    let symbol=super::icons::custom_symbol(&g.icon,16.,p.normal_ink);
    let en=en&&symbol.is_some();
    let mut b=el().size(w,h).role("button").label(&g.label).center().radius(3.).disabled(!en).focusable(en).tab_always(en);
    if let Some(tip)=g.tooltip.as_ref(){b=b.help(tip.clone());}
    if let Some(icon)=symbol{b=b.child(icon.inert().a11y_hidden());}
    else{b=b.description("Authored search artwork unavailable").inert();}
    if let Some(a)=a{b=b.key(a.glyph(submit));if en{
        let a=a.clone();b=b.cursor(Cursor::Pointer).focus_ring(2.,0.,Color::srgb(t.focus)).hover_fill(Color::srgb(t.hover)).press_fill(Color::srgb(t.press))
            .press_on_return().on_press(move|s:&mut WindowState,tx:&mut Tx|{if submit{a.submit(s,SearchSubmitTrigger::Glyph)}else{a.clear(s,tx)}});
    }}
    if !en{b=b.inert();}b
}
pub(super) fn element(p:&Paint<'_>,c:&Control,w:f32,h:f32,gate:Option<menu::Gate>)->El{
    let Some(spec)=c.search_box.as_ref()else{return el().size(w,h);};
    let address=addr(&p.o,c,gate);let slot=p.s.ribbon_ui.searches.slots.get(&address.slot).filter(|d|d.a.same_scope(&address));
    let raw=slot.map_or(spec.text.as_str(),|d|d.raw.as_str());let initial=TextEdit::new(raw);let edit=slot.map_or(&initial,|d|&d.edit);
    let total=glyph_width(spec);let field_w=(w-total).max(0.).min(f32::from(spec.width));let label_w=(w-total-field_w).max(0.);
    let en=p.enabled&&p.m.can_activate(&c.id)&&field_w>=24.&&slot.is_some_and(|d|d.pending.is_none())&&!p.s.snapshot.ribbon_source_pending;
    let t=p.palette;
    // Pending source ownership already makes this exact Search face inert.
    // Give the editor a genuine masked appearance as well. In particular an
    // empty/Null field still changes paint when the exact receipt is retired
    // and the current occurrence becomes writable. The next actual Drawn
    // can then collect its fresh source hit; a semantic-only enabled change
    // must not leave the previous masked frame indefinitely. No global
    // repaint, timer, fake hit, or authority change.
    let masked=p.s.snapshot.ribbon_source_pending||slot.is_some_and(|d|d.pending.is_some());
    let field_fill=Color::srgb(if masked{t.panel}else{t.field});
    let field_ink=if masked{Color::srgb(t.muted)}else{p.normal_ink};
    let mut field=text_input(edit,TextStyle::new(13.,400.)).size(field_w,h).single_line().px(5.).align_y(Align::Center)
        .radius(3.).fill(field_fill).color(field_ink).caret(Color::srgb(t.ink),Color::srgb(t.selected)).label(title(c))
        .border(1.,Color::srgb(t.edge)).focus_ring(2.,0.,Color::srgb(t.focus)).role("textbox").disabled(!en).read_only(!en).focusable(en)
        .focus_group_item(address.gate.is_none()).tab_always(en).input_budget(rune::InputBudget::chars(spec.max_length).user_input_only());
    if let Some(tip)=c.tooltip.as_ref(){field=field.help(tip.clone());}
    let mut root=el().size(w,h);
    if label_w>0.&&!c.label.is_empty(){root=root.child(text(&c.label).font(TextStyle::new(12.,400.)).color(p.normal_ink).truncate().align_y(Align::Center).size(label_w,h).absolute(0.,0.).inert().a11y_hidden());}
    if let Some(d)=slot{
        let a=d.a.clone();let edit_a=a.clone();let changed=a.clone();let key=a.clone();
        field=field.key(a.field());if en{
            field=field.on_edit_opt(edit_access_opt(move|s:&mut WindowState|{
                if !edit_a.writable(s){return None;}
                s.ribbon_ui.searches.slots.get_mut(&edit_a.slot).filter(|d|d.a.token==edit_a.token).map(|d|&mut d.edit)
            })).on_input_change(move|s:&mut WindowState,_:&mut Tx|changed.changed(s))
                .on_key_preview(move|s:&mut WindowState,ev:&KeyEvent,tx:&mut Tx|key.key(s,ev,tx));
        }
        let mount=a.clone();let unmount=a.clone();
        root=root.key(a.base()).test_id(crate::gui::source_input::marker(a.token))
            .on_mount(move|s:&mut WindowState,_|{
                if mount.model(s).is_none(){return;}
                if let Some(d)=s.ribbon_ui.searches.slots.get_mut(&mount.slot).filter(|d|d.a.token==mount.token&&d.a.same_scope(&mount)){d.mounted=true;}
                sync_mounts(s);
            }).on_unmount(move|s:&mut WindowState,_|{let current=unmount.model(s).is_some();s.ribbon_ui.searches.unmount(&unmount,current);sync_mounts(s);});
    }
    root=root.child(field.absolute(label_w,0.));let mut x=label_w+field_w;
    if let Some(g)=&spec.clear{let gw=f32::from(g.width);if spec.clear_visible_for(raw){root=root.child(glyph(p,g,slot.map(|d|&d.a),false,gw,h,en).absolute(x,0.));}x+=gw;}
    if let Some(g)=&spec.submit{root=root.child(glyph(p,g,slot.map(|d|&d.a),true,f32::from(g.width),h,en).absolute(x,0.));}
    root
}

#[cfg(test)]
pub(in crate::gui) fn test_state(s:&WindowState,id:&str)->Option<(String,String,String,String,SearchValueState)> {
    let d=s.ribbon_ui.searches.slots.values().find(|d|d.a.id==id&&d.a.live(s))?;
    Some((d.a.field(),d.a.glyph(true),d.a.glyph(false),d.raw.clone(),d.state))
}
