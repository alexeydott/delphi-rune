// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed toolkit-neutral input. Physical/navigation keys are never used as text
//! commits inside an editor: the toolkit's Unicode/IME commit is authoritative.
use super::{RuneEmbedInputV1,RuneEmbedInputV2,Session};
use crate::{Code,BAD_ARGUMENT,BAD_UTF8,OUT_OF_RANGE,STALE};
use std::sync::atomic::{AtomicU64,Ordering};
use rune::{Ime,Key,KeyEvent,Mods,Modifier};

pub(super) unsafe fn validate<'a>(e:&'a RuneEmbedInputV1)->Result<&'a str,Code>{
    unsafe{validate_fields(e,None)}
}
unsafe fn validate_fields<'a>(e:&'a RuneEmbedInputV1,paired:Option<PackedKey>)->Result<&'a str,Code>{
    if e.reserved!=0 || e.modifiers&!31!=0 || !(1..=14).contains(&e.kind)
        || ![e.x,e.y,e.dx,e.dy].iter().all(|x|x.is_finite()){return Err(BAD_ARGUMENT)}
    if e.text_len>65536{return Err(OUT_OF_RANGE)}
    if e.text_len!=0&&e.text.is_null(){return Err(BAD_ARGUMENT)}
    let bytes=if e.text_len==0{&[][..]}else{unsafe{std::slice::from_raw_parts(e.text.cast::<u8>(),e.text_len as usize)}};
    let text=std::str::from_utf8(bytes).map_err(|_|BAD_UTF8)?;
    match e.kind {
        7|8=>match paired{
            None=>{if e.code!=0||text.is_empty()||text.chars().any(char::is_control){return Err(BAD_ARGUMENT)}},
            Some(p)=>{if !p.valid_text(text){return Err(BAD_ARGUMENT)}}
        },
        9=>{if e.code!=0||text.is_empty()||text.chars().any(|c|c.is_control()&&!matches!(c,'\n'|'\t')){return Err(BAD_ARGUMENT)}}
        10=>{if text.chars().any(char::is_control)||(e.code!=0&&!text.is_char_boundary((e.code-1) as usize)){return Err(BAD_ARGUMENT)}}
        12..=14=>{if e.code>1||!text.is_empty(){return Err(BAD_ARGUMENT)}}
        _=>{if e.code!=0||!text.is_empty(){return Err(BAD_ARGUMENT)}}
    }
    Ok(text)
}
// Input origin values are deliberately disjoint from the legacy event kinds.
const NATIVE_POINTER:u32=1;
const NATIVE_CAPTURE_CANCEL:u32=2;
const NATIVE_KEY:u32=3;
const NATIVE_TEXT:u32=4;
const NATIVE_IME:u32=5;
const NATIVE_LIFECYCLE:u32=6;
const NATIVE_CAPTURED:u32=1;
const NATIVE_DOUBLE_DOWN:u32=2;
// V2-only opt-in result extension. Existing native physical flags and V1
// shape are unchanged; unflagged output remains exactly 0 or 1.
pub(super) const REQUEST_B1_ADMISSION:u32=4;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) enum NativeAdmission{None,B1,OrdinaryBoundary}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) struct NativeInputResult{handled:bool,admission:NativeAdmission}
impl NativeInputResult{
    pub(super) fn ordinary(handled:bool)->Self{Self{handled,admission:NativeAdmission::None}}
    #[cfg(any(windows,test))]
    pub(super) fn b1(handled:bool,admitted:bool)->Self{Self{handled,admission:if admitted{NativeAdmission::B1}else{NativeAdmission::None}}}
    pub(super) fn ordinary_boundary(handled:bool,boundary:bool)->Self{Self{handled,admission:if boundary{NativeAdmission::OrdinaryBoundary}else{NativeAdmission::None}}}
    pub(super) fn encode(self,request:bool)->u32{
        u32::from(self.handled)|if request{match self.admission{
            NativeAdmission::None=>0,NativeAdmission::B1=>2,NativeAdmission::OrdinaryBoundary=>4,
        }}else{0}
    }
}
const NATIVE_MOUSE:u64=1;
const NATIVE_PRIMARY:u32=1;

// V2 opt-in native printable pairing. No raw layout/export expansion.
// code: bit31 marker, VK bits0..7, scan bits8..16 (bit8 extended),
// family bits17..18, reserved19..30 zero. This is toolkit provenance,
// not authentication of arbitrary caller input as operating-system events.
const KEY_PAIR_MARKER:u32=0x8000_0000;
const KEY_PAIR_MASK:u32=KEY_PAIR_MARKER|0x0007_ffff;
const MAX_NATIVE_KEYS:usize=256;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) enum KeyFamily{Text,Command,NoLogical}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(super) struct PackedKey{pub(super) vk:u8,pub(super) scan:u16,pub(super) family:KeyFamily}
impl PackedKey{
    fn physical(self,other:Self)->bool{self.vk==other.vk&&self.scan==other.scan}
    fn valid_text(self,text:&str)->bool{
        match self.family{KeyFamily::NoLogical=>text.is_empty(),_=>{
            let mut chars=text.chars();chars.next().is_some_and(|c|!c.is_control()&&c!=' ')&&chars.next().is_none()
        }}
    }
    fn key(self,text:&str)->Option<Key>{match self.family{
        KeyFamily::Text=>Some(Key::Text(text.into())),KeyFamily::Command=>text.chars().next().map(|c|Key::Command(c.to_ascii_lowercase())),
        KeyFamily::NoLogical=>None,
    }}
    fn valid_down(self,m:Mods)->bool{match self.family{
        KeyFamily::Text=>!m.ctrl||m.alt,KeyFamily::Command=>m.ctrl&&!m.alt,KeyFamily::NoLogical=>true,
    }}
}
pub(super) fn packed_key(i:&RuneEmbedInputV1)->Result<Option<PackedKey>,Code>{
    if i.code==0||!matches!(i.kind,7|8){return Ok(None)}
    let c=i.code;
    if c&KEY_PAIR_MARKER==0||c&!KEY_PAIR_MASK!=0{return Err(BAD_ARGUMENT)}
    let vk=(c&0xff) as u8;let scan=((c>>8)&0x1ff) as u16;
    if vk==0||scan&0xff==0{return Err(BAD_ARGUMENT)}
    let family=match (c>>17)&3{1=>KeyFamily::Text,2=>KeyFamily::Command,3=>KeyFamily::NoLogical,_=>return Err(BAD_ARGUMENT)};
    Ok(Some(PackedKey{vk,scan,family}))
}
#[derive(Debug,PartialEq)]
pub(super) enum KeyPairRoute{Down(PackedKey,Key),Up(Key),Suppressed(bool)}
struct KeyPress{proof:PackedKey,text:String,key:Option<Key>,queued:bool,repeat_allowed:bool,fallback:bool}
#[derive(Default,Clone,Copy,PartialEq,Eq)]
enum KeyLane{#[default]Unset,Legacy,Paired,Retired}
#[derive(Default)]
pub(super) struct NativeKeyLedger{held:Vec<KeyPress>,lane:KeyLane}
impl NativeKeyLedger{
    pub(super) fn clear(&mut self){self.held.clear();self.lane=KeyLane::Unset;}
    fn reject<T>(&mut self,code:Code)->Result<T,Code>{
        // Continuity is no longer provable. No old Up or later key may
        // borrow a retired runtime press origin. Caller must perform real
        // native cancellation/focus loss before further key delivery.
        self.held.clear();self.lane=KeyLane::Retired;Err(code)
    }
    pub(super) fn legacy(&mut self,text:&str)->Result<(),Code>{
        if self.lane==KeyLane::Retired{return Err(STALE)}
        // The first printable lane selects the whole focus/cancel scope,
        // not just an outstanding alias. Ordinary code0-only behavior and
        // named/manual navigation/modifiers and ordinary literal Space
        // are unchanged. A paired scalar can never be ASCII space, so its
        // historical code-zero key cannot alias a paired logical origin.
        if text!=" "&&text.chars().count()==1{
            if self.lane==KeyLane::Paired{return self.reject(STALE)}
            self.lane=KeyLane::Legacy;
        }
        Ok(())
    }
    fn position(&self,p:PackedKey)->Option<usize>{self.held.iter().position(|e|e.proof.physical(p))}
    fn conflicts(&self,key:&Key)->bool{self.held.iter().any(|e|e.key.as_ref()==Some(key))}
    pub(super) fn offer(&mut self,p:PackedKey,text:&str,down:bool,repeat:bool)->Result<KeyPairRoute,Code>{
        if !p.valid_text(text)||(!down&&repeat){return Err(BAD_ARGUMENT)}
        if matches!(self.lane,KeyLane::Legacy|KeyLane::Retired){return self.reject(STALE)}
        self.lane=KeyLane::Paired;
        let exact=self.position(p);
        if !down{
            let Some(at)=exact else{return self.reject(STALE)};let e=&self.held[at];
            if e.proof!=p||e.text!=text{return self.reject(STALE)}
            let e=self.held.swap_remove(at);
            return Ok(if e.queued{KeyPairRoute::Up(e.key.ok_or(STALE)?)}else{KeyPairRoute::Suppressed(!e.fallback)})
        }
        if repeat{
            let Some(at)=exact else{return self.reject(STALE)};let e=&mut self.held[at];
            // A real blocked repeat closes only repeat eligibility; the
            // original logical Up remains owed, with its original family.
            if p.family==KeyFamily::NoLogical{e.repeat_allowed=false;return Ok(KeyPairRoute::Suppressed(!e.fallback))}
            if e.proof!=p||e.text!=text{return self.reject(STALE)}
            return Ok(if e.queued&&e.repeat_allowed{KeyPairRoute::Down(p,e.key.clone().ok_or(STALE)?)}else{KeyPairRoute::Suppressed(!e.fallback)})
        }
        // One currently held VK, even when a caller reports a different
        // scan for its fresh Down. This is not a second physical press proof.
        if self.held.iter().any(|e|e.proof.vk==p.vk){return self.reject(STALE)}
        if self.held.len()>=MAX_NATIVE_KEYS{return self.reject(OUT_OF_RANGE)}
        let key=p.key(text);let alias=key.as_ref().is_some_and(|k|self.conflicts(k));
        let repeat_allowed=key.is_some()&&!alias;
        self.held.try_reserve(1).map_err(|_|OUT_OF_RANGE)?;
        self.held.push(KeyPress{proof:p,text:text.into(),key:key.clone(),queued:false,repeat_allowed,fallback:false});
        Ok(if repeat_allowed{KeyPairRoute::Down(p,key.expect("validated logical key"))}else{KeyPairRoute::Suppressed(true)})
    }
    pub(super) fn queued(&mut self,p:PackedKey,text:&str)->Result<(),Code>{
        let at=self.position(p).ok_or(STALE)?;let e=&mut self.held[at];
        if e.proof!=p||e.text!=text||!e.repeat_allowed||e.key.is_none(){return Err(STALE)}
        e.queued=true;Ok(())
    }
    pub(super) fn block(&mut self,p:PackedKey,text:&str,fallback:bool){
        if let Some(at)=self.position(p){let e=&mut self.held[at];if e.proof==p&&e.text==text{
            e.repeat_allowed=false;if !e.queued{e.fallback=fallback;}
        }}
    }
}

pub(super) unsafe fn validate_v2<'a>(e:&'a RuneEmbedInputV2)->Result<&'a str,Code> {
    let i=&e.input;let paired=packed_key(i)?;
    // V2-only actual B1 IME START observation. V1 validation still
    // admits only 1..14; no other new event/pointer/text shape is accepted.
    let text=if i.kind==15{
        if i.reserved!=0||i.code!=0||i.modifiers!=0||i.text_len!=0||
            [i.x,i.y,i.dx,i.dy]!=[0.;4]{return Err(BAD_ARGUMENT)}
        ""
    }else{unsafe{validate_fields(i,paired)?}};
    let request=e.flags&REQUEST_B1_ADMISSION!=0;
    let native_flags=e.flags&!REQUEST_B1_ADMISSION;
    if e.attachment_generation==0||e.native_sequence==0||native_flags&!(NATIVE_CAPTURED|NATIVE_DOUBLE_DOWN)!=0||
        request&&!matches!(i.kind,7..=11|15){
        return Err(BAD_ARGUMENT)
    }
    let pointer=matches!(i.kind,1..=4|6);
    let cancel=i.kind==5;
    let expected_origin=match i.kind {
        1..=4|6=>NATIVE_POINTER,
        5=>NATIVE_CAPTURE_CANCEL,
        7|8=>NATIVE_KEY,
        9 if e.origin==NATIVE_IME=>NATIVE_IME,
        9=>NATIVE_TEXT,
        10|11|15=>NATIVE_IME,
        12..=14=>NATIVE_LIFECYCLE,
        _=>return Err(BAD_ARGUMENT),
    };
    if e.origin!=expected_origin
        ||e.pointer_id!=(if pointer||cancel{NATIVE_MOUSE}else{0})
        ||e.button!=(if matches!(i.kind,2|3){NATIVE_PRIMARY}else{0})
        ||(!matches!(i.kind,1..=3)&&native_flags!=0)
        ||(i.kind!=2&&e.flags&NATIVE_DOUBLE_DOWN!=0)
        ||(i.kind!=7&&i.modifiers&16!=0)
        ||(!matches!(i.kind,1..=3|6)&&(i.x!=0.||i.y!=0.))
        ||(i.kind!=6&&(i.dx!=0.||i.dy!=0.))
        ||(!matches!(i.kind,1..=3|6..=8)&&i.modifiers!=0) {
        return Err(BAD_ARGUMENT)
    }
    if matches!(i.kind,7|8) {
        if let Some(p)=paired{if i.kind==7&&!p.valid_down(modifiers(i.modifiers)){return Err(BAD_ARGUMENT)}}
        else{let _=logical(text,modifiers(i.modifiers),i.kind==7)?;}
    }
    Ok(text)
}

/// Consumes observations exactly once per live attachment. A renewed native
/// surface has its own counter; an old generation can never reset the floor.
#[derive(Default)]
pub(super) struct NativeInputState { generation:u32, sequence:u64, time_ms:u64, keys:NativeKeyLedger }
impl NativeInputState {
    pub(super) fn accept(&mut self,generation:u32,e:&RuneEmbedInputV2)->Result<(),Code> {
        if generation==0||e.attachment_generation!=generation {return Err(STALE)}
        if e.native_sequence==0 {return Err(BAD_ARGUMENT)}
        if self.generation==generation&&(e.native_sequence<=self.sequence||e.native_time_ms<self.time_ms) {
            return Err(STALE)
        }
        if self.generation!=generation{self.keys.clear();}
        self.generation=generation;
        self.sequence=e.native_sequence;
        self.time_ms=e.native_time_ms;
        Ok(())
    }
    pub(super) fn clear_keys(&mut self){self.keys.clear();}
}
// Tags are process-global, even across sessions/attachments. Exhaustion is
// terminal rather than reusing a tag which might remain in a deferred queue.
static NEXT_NATIVE_TAG:AtomicU64=AtomicU64::new(1);
// Initial scope carries no meaningful arrival, but knows the process-global floor.
pub(super) fn native_tag_floor()->u64{NEXT_NATIVE_TAG.load(Ordering::Acquire).saturating_sub(1)}
pub(super) fn next_native_tag()->Result<u64,Code>{
    NEXT_NATIVE_TAG.try_update(Ordering::AcqRel,Ordering::Acquire,|n|n.checked_add(1)).map_err(|_|OUT_OF_RANGE)
}
/// Same owner-cell early discrete stage for production dispatch and the
/// retained CPU/real-worker test. No test-only decision branch.
pub(super) fn cell_header_boundary_stage(rt:&mut rune::Runtime<super::super::WindowState>,e:&RuneEmbedInputV2,session:u64,attachment:u64,sent:bool)->Result<(),Code>{
    rt.state.owner_cell_ui.cancel_header_on_discrete(e.input.kind);
    #[cfg(windows)]super::super::data_nav::owner_cell::cancel_stale_resize(rt,e.input.kind==5);
    if sent&&rt.state.owner_cell_ui.header_native_tracking()&&matches!(e.input.kind,3|4|8|11|12|13|14){
        rt.state.client.owner_cell_header_boundary(session,attachment)?;
    }
    Ok(())
}
#[cfg(windows)]
pub(super) fn cell_native_boundary_stage(rt:&mut rune::Runtime<super::super::WindowState>,e:&RuneEmbedInputV2,tag:u64,session:u64,attachment:u64,strict:bool)
    ->Result<bool,Code>{
    rt.state.owner_cell_ui.clear_window_receipts();
    rt.state.owner_cell_ui.cancel_navigation();
    let keep=super::super::data_nav::owner_cell::continuation_keep(rt,e);
    let permit=if strict{super::super::data_nav::owner_cell::take_header_source_release(rt,e,tag)}else{None};
    let client=rt.state.client.clone();
    if let Some(permit)=permit{
        let retained=client.owner_cell_native_boundary_with_header_release(session,attachment,keep,Some(permit.clone()))?;
        if retained{
            super::super::data_nav::owner_cell::complete_header_source_release(rt,&permit);
            return Ok(true)
        }
        return Ok(false)
    }
    client.owner_cell_native_boundary(session,attachment,keep)?;Ok(false)
}
pub(super) fn dispatch_v2(s:&mut Session,e:&RuneEmbedInputV2,text:&str)->Result<NativeInputResult,Code> {
    let observed_at=std::time::Instant::now();
    if e.flags&(NATIVE_DOUBLE_DOWN|REQUEST_B1_ADMISSION)!=0&&!s.cell_strict{return Err(BAD_ARGUMENT)}
    if let Err(code)=s.native_input.accept(s.generation,e){
        #[cfg(all(windows,target_pointer_width="64"))]s.ui.runtime_mut().state.owner_cell_ui.cancel_header_on_discrete(14);
        #[cfg(windows)]{super::super::data_nav::owner_cell::clear_header_source_release(s.ui.runtime_mut());super::super::data_nav::owner_cell::cancel_stale_resize(s.ui.runtime_mut(),false);}
        return Err(code)
    }
    let tag=next_native_tag()?;
    #[cfg(all(windows,target_pointer_width="64"))]if s.cell_sent&&s.cell_strict&&s.live()&&super::super::data_nav::owner_cell::c2_live_edge_needed(s.ui.runtime()){s.ui.runtime().state.client.c2_live_native_edge(s.gate.id,u64::from(s.generation),tag,e)?;}
    #[cfg(windows)]if e.input.kind!=5||!s.cell_strict||!s.cell_sent||!s.live(){
        super::super::data_nav::owner_cell::clear_header_source_release(s.ui.runtime_mut());
    }
    let _scope=rune_host::input::time::owner_scope(Some(tag));
    // New start is a scoped observation, not an ordinary IME action. Outside
    // an exact focused/current B1 field it returns false without retiring
    // unrelated existing owners or dispatching any stock path.
    if e.input.kind==15{
        #[cfg(windows)]{s.ui.runtime_mut().state.owner_cell_ui.cancel_header_on_discrete(15);super::super::data_nav::owner_cell::cancel_stale_resize(s.ui.runtime_mut(),false);}
        #[cfg(windows)]if s.cell_enabled()&&s.live()&&super::super::data_nav::owner_cell::filter_start_current(s.ui.runtime()){
            if s.cell_sent{
                s.cell_window_input=tag;s.ui.runtime_mut().state.owner_cell_ui.clear_window_receipts();
                s.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();
                if let Err(code)=s.ui.runtime_mut().state.client.owner_cell_native_boundary(s.gate.id,u64::from(s.generation),None){
                    if super::super::data_nav::owner_cell::filter_reject_start(s.ui.runtime_mut()){s.gate.notify();}
                    return Err(code)
                }
            }
            let result=super::super::data_nav::owner_cell::filter_input(s.ui.runtime_mut(),e,text,tag)
                .map_or(NativeInputResult::ordinary(false),|r|NativeInputResult::b1(r.handled,r.admitted));
            if !result.handled{let _=super::super::data_nav::owner_cell::filter_reject_start(s.ui.runtime_mut());}
            s.gate.notify();
            return Ok(result)
        }
        // A real START can race a previous text update awaiting fresh Drawn.
        // Failing exact current presentation must deny that old draft now,
        // not allow its delayed deadline while the native IME is active.
        #[cfg(windows)]if super::super::data_nav::owner_cell::filter_reject_start(s.ui.runtime_mut()){s.gate.notify();}
        return Ok(NativeInputResult::ordinary(false))
    }
    if s.cell_enabled(){
        // Existing broad/discrete retirement; actual source receipt
        // continuation is handled only in the kind5 worker boundary below.
        cell_header_boundary_stage(s.ui.runtime_mut(),e,s.gate.id,u64::from(s.generation),s.cell_sent)?;
    }
    // Source-owned failures quarantine that lane; ordinary stock/cell and
    // physical focus/hide native lifecycle must continue unchanged.
    if s.record_source_input(tag,e,text).is_err(){
        if s.ui.runtime().state.ribbon_source_input.current().is_some(){let _=s.source_retire();}
        s.ui.runtime_mut().state.ribbon_source_input.quarantine_local();
    }
    let cell_focus_gain=if e.input.kind==12{s.cell_focus_changed(e.input.code!=0)?}else{false};
    if s.cell_enabled()&&s.live(){
        // A discrete newer native edge retires an unclaimed prior offer. Mere
        // hover/motion and the matching physical Up do not starve dispatch.
        if s.cell_sent&&matches!(e.input.kind,2|5|6|7|9|10){
            #[cfg(windows)]{
                s.cell_window_input=tag;
                match cell_native_boundary_stage(s.ui.runtime_mut(),e,tag,s.gate.id,u64::from(s.generation),s.cell_strict){
                    Ok(true)=>{s.gate.notify();return Ok(NativeInputResult::ordinary(true))},
                    Ok(false)=>{},
                    Err(code)=>{s.quarantine_window_scope(None);return Err(code)}
                }
            }
            #[cfg(not(windows))]{
                s.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();
                let keep=super::super::data_nav::owner_cell::continuation_keep(s.ui.runtime(),e);
                s.ui.runtime().state.client.owner_cell_native_boundary(s.gate.id,u64::from(s.generation),keep)?;
            }
        }
    }
    // Exact B1 draft (and its exact canceled physical tail) is the only
    // strict-cell exception before the existing packed-key denial. It
    // consumes the native packet completely or returns native fallback;
    // neither result goes through stock/Ribbon/body routing again.
    #[cfg(windows)]if s.cell_enabled()&&s.live(){
        if let Some((handled,frame))=super::super::data_nav::owner_cell::paged_input(s.ui.runtime_mut(),e,text,tag){
            if frame{s.draw_frame();}s.gate.notify();return Ok(NativeInputResult::ordinary(handled))
        }
        #[cfg(all(windows,target_pointer_width="64"))]if let Some(frame)=super::super::data_nav::owner_cell::body_copy_input(s.ui.runtime_mut(),e,text,tag){
            if frame{s.draw_frame();}s.gate.notify();return Ok(NativeInputResult::ordinary(true))
        }
        if let Some(frame)=super::super::data_nav::owner_cell::facet_input(s.ui.runtime_mut(),e,text,tag){
            if frame{s.draw_frame();}s.gate.notify();return Ok(NativeInputResult::ordinary(true))
        }
        if let Some(frame)=super::super::data_nav::owner_cell::calendar_input(s.ui.runtime_mut(),e,text,tag){
            if frame{s.draw_frame();}s.gate.notify();return Ok(NativeInputResult::ordinary(true))
        }
        if let Some(r)=super::super::data_nav::owner_cell::filter_input(s.ui.runtime_mut(),e,text,tag){
            s.gate.notify();return Ok(NativeInputResult::b1(r.handled,r.admitted))
        }
    }
    // Physical pair metadata is opt-in and does not authenticate a raw caller.
    // It can only add a bounded previously admitted release identity, never
    // turn a suppressed/IME/alias event into another source action.
    let pair=if let Some(p)=packed_key(&e.input)?{
        if s.cell_strict{return Err(BAD_ARGUMENT)}
        if !s.live()||!s.menu_focused{return Err(STALE)}
        s.native_input.keys.offer(p,text,e.input.kind==7,e.input.modifiers&16!=0).map(Some)
    }else{
        if matches!(e.input.kind,7|8){s.native_input.keys.legacy(text).map(|()|None)}else{Ok(None)}
    };
    let pair=match pair{Ok(pair)=>pair,Err(code)=>{
        // Even a mismatched actual Up is proof of lost key continuity.
        // Retire only exact source authority, never invent another input
        // or authorize a later release. The toolkit must cancel (no replay).
        let _=s.source_retire();return Err(code)
    }};
    // Native sequence was spent once, and any owner-cell discrete boundary
    // was retired first. A checked popup may consume a true exact Escape;
    // never dispatch that same key through cell or stock Kit routing.
    if e.input.kind==7&&e.origin==NATIVE_KEY&&e.input.modifiers==0&&text=="Escape"&&s.live()&&s.menu_focused{
        if s.popup_overlay.checked_escape(s.ui.runtime_mut(),true,tag){
            // The actor boundary above already retired pending/accepted
            // owner-cell receipt. Match that local classifier retirement,
            // including held cancellation tombstone and actual frame fence.
            s.ui.runtime_mut().state.owner_cell_ui.retire();
            super::super::ribbon::owner_menu::switches::cancel_held(s.ui.runtime_mut());
            s.gate.notify();return Ok(NativeInputResult::ordinary(true))
        }
    }
    if s.live()&&super::super::ribbon::owner_menu::switches::input(s.ui.runtime_mut(),tag,e,observed_at,super::super::source_input::meaningful(e.input.kind,text)){
        // Existing native cell meaningful boundary ran above; retire the local
        // capture/pair too. Do not send the owned root tail into stock Kit.
        s.ui.runtime_mut().state.owner_cell_ui.retire();
        s.ui.runtime_mut().state.ribbon_source_input.retire();
        if let Some(KeyPairRoute::Down(p,_))=pair.as_ref(){s.native_input.keys.block(*p,text,false);}
        if let Some(up@KeyPairRoute::Up(_))=pair{return dispatch_paired(s,&e.input,text,up).map(NativeInputResult::ordinary)}
        s.gate.notify();return Ok(NativeInputResult::ordinary(true))
    }
    s.record_owner_menu_input(tag,e)?;
    if s.cell_enabled()&&s.live(){
        let scale=s.cell_pixels.map_or(1.,|p|p.2);
        match super::super::data_nav::owner_cell::input(s.ui.runtime_mut(),e,text,scale,tag){
            super::super::data_nav::owner_cell::Route::Handled=>{s.gate.notify();return Ok(NativeInputResult::ordinary(true))}
            #[cfg(windows)]super::super::data_nav::owner_cell::Route::FilterFocusFrame=>{
                // The actual local Up has already earned focus but tx.focus
                // is only presented by Drawn. Do that existing frame now,
                // before native return can deliver its first key. There is no
                // source offer/debt on this path, and no fabricated Drawn if
                // the renderer cannot present (the next key fails closed).
                s.draw_frame();s.gate.notify();return Ok(NativeInputResult::ordinary(true))
            }
            super::super::data_nav::owner_cell::Route::Geometry=>s.cell_geometry_changed()?,
            super::super::data_nav::owner_cell::Route::GeometryHandled=>{s.cell_geometry_changed()?;s.gate.notify();return Ok(NativeInputResult::ordinary(true))},
            super::super::data_nav::owner_cell::Route::Legacy=>{}
        }
    }
    // The packed ledger already admitted this exact original edge. Never
    // route a queued release or suppressed physical packet through the
    // source editor, and never let an intercepted Down create a Rune Up.
    let editor_handled=owner_editor_can_intercept(&pair)&&s.live()&&
        super::super::source_input::owner_editor_input(s.ui.runtime_mut(),e.input.kind,e.origin,text);
    let route=route_owner_editor_key(&mut s.native_input.keys,pair,text,editor_handled);
    // Only a requested fresh represented ordinary key/direct Unicode in the
    // existing Legacy stock path can replace the old same-HWND B1 fence.
    // The proof is actual presented editable ordinary focus before/after,
    // not merely handled/fallback or a consumed owner/packed route.
    #[cfg(windows)]
    let ordinary_before=if e.flags&REQUEST_B1_ADMISSION!=0&&s.cell_strict&&s.live()&&
        matches!(&route,OwnerEditorKeyRoute::Legacy)&&ordinary_boundary_candidate(e,text){
        super::super::data_nav::owner_cell::filter_ordinary_focus(s.ui.runtime())
    }else{None};
    let handled=match route{
        OwnerEditorKeyRoute::Handled=>{s.gate.notify();true},
        OwnerEditorKeyRoute::Paired(route)=>dispatch_paired(s,&e.input,text,route)?,
        OwnerEditorKeyRoute::Legacy=>dispatch_at(s,&e.input,text,Some(observed_at))?,
    };
    if cell_focus_gain{s.draw_frame();}
    #[cfg(windows)]
    let boundary=ordinary_before.is_some_and(|before|
        (e.input.kind==7||handled)&&super::super::data_nav::owner_cell::filter_ordinary_focus(s.ui.runtime()).as_ref()==Some(&before));
    #[cfg(not(windows))]
    let boundary=false;
    Ok(NativeInputResult::ordinary_boundary(handled,boundary))
}
#[cfg(windows)]
pub(super) fn ordinary_boundary_candidate(e:&RuneEmbedInputV2,text:&str)->bool{
    match(e.input.kind,e.origin){
        (7,NATIVE_KEY)=>e.input.code==0&&e.input.modifiers&24==0&&
            (e.input.modifiers&4==0||e.input.modifiers&2!=0)&&
            (text.chars().count()==1&&!text.chars().any(char::is_control)||
             matches!(text,"Space"|"Enter"|"Tab"|"Escape"|"ArrowLeft"|"ArrowRight"|"ArrowUp"|"ArrowDown"|
                 "Home"|"End"|"PageUp"|"PageDown"|"Backspace"|"Delete")),
        (9,NATIVE_TEXT)=>text.chars().count()==1&&!text.chars().any(char::is_control),
        _=>false,
    }
}
// One final routing choice for the existing ledger and the exact source
// editor. A packed Up which was actually queued belongs to its original
// Rune press; a suppressed edge retains the ledger's handled/fallback bit.
// Neither is a new owned editor input. Down/repeat can be denied by the
// current owned editor without losing an earlier queued release.
#[derive(Debug,PartialEq)]
pub(super) enum OwnerEditorKeyRoute{Legacy,Handled,Paired(KeyPairRoute)}
pub(super) fn owner_editor_can_intercept(pair:&Option<KeyPairRoute>)->bool{
    matches!(pair,None|Some(KeyPairRoute::Down(..)))
}
pub(super) fn route_owner_editor_key(keys:&mut NativeKeyLedger,pair:Option<KeyPairRoute>,text:&str,editor_handled:bool)->OwnerEditorKeyRoute{
    match pair{
        Some(KeyPairRoute::Down(p,_)) if editor_handled=>{
            keys.block(p,text,false);OwnerEditorKeyRoute::Handled
        }
        Some(route)=>OwnerEditorKeyRoute::Paired(route),
        None if editor_handled=>OwnerEditorKeyRoute::Handled,
        None=>OwnerEditorKeyRoute::Legacy,
    }
}
fn modifiers(n:u32)->Mods{Mods{shift:n&1!=0,ctrl:n&2!=0,cmd:n&2!=0,alt:n&4!=0,logo:n&8!=0}}
fn logical(t:&str,mods:Mods,down:bool)->Result<Key,Code>{
    let modifier=match t{"Shift"=>Some(Modifier::ShiftLeft),"Control"=>Some(Modifier::ControlLeft),"Alt"=>Some(Modifier::AltLeft),"Meta"=>Some(Modifier::SuperLeft),_=>None};
    if let Some(modifier)=modifier{return Ok(Key::Modifier{modifier,pressed:down})}
    Ok(match t{
        "Tab"=>Key::Tab,"Enter"=>Key::Enter,"Escape"=>Key::Escape,"ArrowLeft"=>Key::Left,"ArrowRight"=>Key::Right,
        "ArrowUp"=>Key::Up,"ArrowDown"=>Key::Down,"Home"=>Key::Home,"End"=>Key::End,"PageUp"=>Key::PageUp,"PageDown"=>Key::PageDown,
        "Backspace"=>Key::Backspace,"Delete"=>Key::Delete,"Insert"=>Key::Insert,"Space"=>Key::Text(" ".into()),
        "PrintScreen"=>Key::PrintScreen,"CapsLock"=>Key::CapsLock,"ScrollLock"=>Key::ScrollLock,"NumLock"=>Key::NumLock,
        "Pause"=>Key::Pause,"ContextMenu"=>Key::ContextMenu,
        _ if t.len()>=2 && t.starts_with('F') && t[1..].parse::<u8>().is_ok_and(|n|(1..=24).contains(&n)&&n.to_string()==t[1..])=>Key::Function(t[1..].parse().unwrap()),
        _=>{let mut it=t.chars();let c=it.next().ok_or(BAD_ARGUMENT)?;if it.next().is_some(){return Err(BAD_ARGUMENT)}
            if mods.ctrl&&!mods.alt {Key::Command(c.to_ascii_lowercase())}else{Key::Text(t.into())}}
    })
}
// Rune logical modifiers carry their own edge (pressed true/false). A direct
// KeyUp observer is not a modifier release and cannot complete a bare Alt tap.
// None means a frame must resolve Rune's synchronous consumption decision.
pub(super) fn queue_key<S:'static>(rt:&mut rune::Runtime<S>,ev:KeyEvent,down:bool,repeat:bool)->Option<bool>{
    if !down && !matches!(ev.key,Key::Modifier{..}){return Some(rt.key_up(ev))}
    let _=rt.core_mut().take_tab_exit();let _=rt.core_mut().take_key_consumed();
    if down&&repeat{rt.repeat_key(ev)}else{rt.key(ev)}
    None
}
// Same actual retained Rune queue as ordinary V2 logical keys. An explicit
// paired Up carries the original logical variant even if current Ctrl/IME
// or editor focus differs. An editor-bypassed Down never creates an Up.
fn dispatch_paired(s:&mut Session,e:&RuneEmbedInputV1,text:&str,route:KeyPairRoute)->Result<bool,Code>{
    let mods=modifiers(e.modifiers);let pressed=e.kind==7;
    let (down,key)=match route{
        KeyPairRoute::Suppressed(handled)=>return Ok(handled),
        KeyPairRoute::Up(key)=>(None,key),
        KeyPairRoute::Down(p,key)=>{
            let printable=matches!(key,Key::Text(_))&&!mods.logo&&(!mods.ctrl||mods.alt);
            if printable&&s.ui.runtime().ime_area().is_some(){s.native_input.keys.block(p,text,true);return Ok(false)}
            (Some(p),key)
        }
    };
    let ev=KeyEvent{key,mods};let rt=s.ui.runtime_mut();
    let handled=if let Some(handled)=queue_key(rt,ev,pressed,e.modifiers&16!=0){handled}else{
        // Pinned Runtime may consume a key immediately to end autoscroll,
        // without queuing a logical press. queue_key cleared the prior flag.
        // Such a Down must not manufacture a later release origin.
        let early=rt.core_mut().take_key_consumed();
        if let Some(p)=down{
            if early{s.native_input.keys.block(p,text,false);}else{s.native_input.keys.queued(p,text)?;}
        }
        s.draw_frame();let rt=s.ui.runtime_mut();
        let consumed=rt.core_mut().take_key_consumed()||early;consumed&&rt.core_mut().take_tab_exit().is_none()
    };
    s.gate.notify();Ok(handled)
}

pub(super) fn dispatch(s:&mut Session,e:&RuneEmbedInputV1,text:&str)->Result<bool,Code>{
    // V1 cannot borrow prior exact source-owner V2 native observations.
    s.source_v2=false;let _=s.source_retire();
    if matches!(e.kind,7|8){s.native_input.keys.legacy(text)?;}
    dispatch_at(s,e,text,None)
}
fn dispatch_at(s:&mut Session,e:&RuneEmbedInputV1,text:&str,observed_at:Option<std::time::Instant>)->Result<bool,Code>{
    match e.kind{
        13=>{let was=s.live();s.requested_visible=e.code!=0;s.transition(was);return Ok(true)}
        14=>{let dark=e.code!=0;let rt=s.ui.runtime_mut();rt.state.theme.set_embedded_system(dark);
            rt.set_system_dark(dark);rt.invalidate();if s.live(){s.gate.notify()}return Ok(true)}
        _ if !s.live()=>return Ok(false),
        _=>{}
    }
    let focus_gain=e.kind==12&&e.code!=0&&!s.menu_focused;
    if e.kind==12 { s.owner_menu_focus(e.code!=0,observed_at)?; }
    let rt=s.ui.runtime_mut();
    let mods=modifiers(e.modifiers);
    let modifiers_changed=(1..=6).contains(&e.kind)&&rt.held_mods()!=mods;
    if modifiers_changed {
        rt.physical_key_input_with_modifier(rune::PhysicalInput::Modifiers(mods),None,None,None);
    }
    let handled=match e.kind{
        1=>{let repaint=rt.observe_pointer(e.x,e.y);if repaint||modifiers_changed{s.gate.notify()}return Ok(repaint)},
        2=>rt.window_pointer_down(e.x,e.y),3=>rt.window_pointer_up(e.x,e.y),
        4=>{let redraw=rt.core_mut().observe_pointer_leave();if redraw||modifiers_changed{s.gate.notify()}return Ok(redraw)},5=>{let held=rt.pointer_captured();rt.cancel_pointer();held},
        6=>{let mut ev=rune::WheelEvent::new(e.dx,e.dy).at(e.x,e.y);ev.mods=mods;
            let (redraw,claimed)=rt.core_mut().web_wheel_event(ev);
            if redraw||modifiers_changed{s.gate.notify()}return Ok(claimed)},
        7|8=>{
            let mods=modifiers(e.modifiers);let pressed=e.kind==7;let key=logical(text,mods,pressed)?;
            let printable=matches!(key,Key::Text(_))&&!mods.logo&&(!mods.ctrl||mods.alt);
            if printable&&rt.ime_area().is_some(){return Ok(false)}
            let ev=KeyEvent{key,mods};
            if let Some(handled)=queue_key(rt,ev,pressed,e.modifiers&16!=0){handled}else{
                // Rune queues logical input until a frame. Resolve it here, before
                // returning to the toolkit's normal key/focus traversal. This draw
                // is an actual surface presentation, not a second headless tree.
                s.draw_frame();let rt=s.ui.runtime_mut();
                let consumed=rt.core_mut().take_key_consumed();
                consumed&&rt.core_mut().take_tab_exit().is_none()
            }
        },
        9..=11=>{if rt.ime_area().is_none(){return Ok(false)}
            let action=match e.kind{9=>Ime::Commit(text.to_owned()),10=>Ime::Preedit(text.to_owned(),e.code.checked_sub(1).map(|n|(n as usize,n as usize)),Vec::new()),
                _=>Ime::Preedit(String::new(),None,Vec::new())};
            rt.ime(action);true
        },
        12=>{rt.window_focus(e.code!=0);if e.code==0{rt.cancel_pointer();s.popup_overlay.focus_lost(rt)}true},
        _=>return Err(BAD_ARGUMENT),
    };
    // A newly focused managed island must present its renewed scope before
    // a following native press. Ordinary/unchanged-focus input remains unchanged.
    if focus_gain&&(s.ui.runtime().state.snapshot.owner_menu.is_some()||s.source_v2&&s.ui.runtime().state.ribbon_source_input.has_mounts()){s.draw_frame();}
    s.gate.notify();Ok(handled)
}


// Existing native decoder and queue; test-only local retained runtime adapter.
// No native V2/session or OS permission can be created by this helper.
#[cfg(test)]
pub(super) fn calendar_test_key<S:'static>(rt:&mut rune::Runtime<S>,text:&str,flags:u32,down:bool)->Option<bool>{
    let mods=modifiers(flags);let key=logical(text,mods,down).expect("valid native logical key");
    queue_key(rt,KeyEvent{key,mods},down,flags&16!=0)
}
