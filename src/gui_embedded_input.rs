// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed toolkit-neutral input. Physical/navigation keys are never used as text
//! commits inside an editor: the toolkit's Unicode/IME commit is authoritative.
use super::{RuneEmbedInputV1,RuneEmbedInputV2,Session};
use crate::{Code,BAD_ARGUMENT,BAD_UTF8,OUT_OF_RANGE,STALE};
use std::sync::atomic::{AtomicU64,Ordering};
use rune::{Ime,Key,KeyEvent,Mods,Modifier};

pub(super) unsafe fn validate<'a>(e:&'a RuneEmbedInputV1)->Result<&'a str,Code>{
    if e.reserved!=0 || e.modifiers&!31!=0 || !(1..=14).contains(&e.kind)
        || ![e.x,e.y,e.dx,e.dy].iter().all(|x|x.is_finite()){return Err(BAD_ARGUMENT)}
    if e.text_len>65536{return Err(OUT_OF_RANGE)}
    if e.text_len!=0&&e.text.is_null(){return Err(BAD_ARGUMENT)}
    let bytes=if e.text_len==0{&[][..]}else{unsafe{std::slice::from_raw_parts(e.text.cast::<u8>(),e.text_len as usize)}};
    let text=std::str::from_utf8(bytes).map_err(|_|BAD_UTF8)?;
    match e.kind {
        7|8=>{if e.code!=0||text.is_empty()||text.chars().any(char::is_control){return Err(BAD_ARGUMENT)}}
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
const NATIVE_MOUSE:u64=1;
const NATIVE_PRIMARY:u32=1;

pub(super) unsafe fn validate_v2<'a>(e:&'a RuneEmbedInputV2)->Result<&'a str,Code> {
    let i=&e.input;
    let text=unsafe{validate(i)?};
    if e.attachment_generation==0||e.native_sequence==0||e.flags&!(NATIVE_CAPTURED|NATIVE_DOUBLE_DOWN)!=0{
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
        10|11=>NATIVE_IME,
        12..=14=>NATIVE_LIFECYCLE,
        _=>return Err(BAD_ARGUMENT),
    };
    if e.origin!=expected_origin
        ||e.pointer_id!=(if pointer||cancel{NATIVE_MOUSE}else{0})
        ||e.button!=(if matches!(i.kind,2|3){NATIVE_PRIMARY}else{0})
        ||(!matches!(i.kind,1..=3)&&e.flags!=0)
        ||(i.kind!=2&&e.flags&NATIVE_DOUBLE_DOWN!=0)
        ||(i.kind!=7&&i.modifiers&16!=0)
        ||(!matches!(i.kind,1..=3|6)&&(i.x!=0.||i.y!=0.))
        ||(i.kind!=6&&(i.dx!=0.||i.dy!=0.))
        ||(!matches!(i.kind,1..=3|6..=8)&&i.modifiers!=0) {
        return Err(BAD_ARGUMENT)
    }
    if matches!(i.kind,7|8) { let _=logical(text,modifiers(i.modifiers),i.kind==7)?; }
    Ok(text)
}

/// Consumes observations exactly once per live attachment. A renewed native
/// surface has its own counter; an old generation can never reset the floor.
#[derive(Default)]
pub(super) struct NativeInputState { generation:u32, sequence:u64, time_ms:u64 }
impl NativeInputState {
    pub(super) fn accept(&mut self,generation:u32,e:&RuneEmbedInputV2)->Result<(),Code> {
        if generation==0||e.attachment_generation!=generation {return Err(STALE)}
        if e.native_sequence==0 {return Err(BAD_ARGUMENT)}
        if self.generation==generation&&(e.native_sequence<=self.sequence||e.native_time_ms<self.time_ms) {
            return Err(STALE)
        }
        self.generation=generation;
        self.sequence=e.native_sequence;
        self.time_ms=e.native_time_ms;
        Ok(())
    }
}
// Tags are process-global, even across sessions/attachments. Exhaustion is
// terminal rather than reusing a tag which might remain in a deferred queue.
static NEXT_NATIVE_TAG:AtomicU64=AtomicU64::new(1);
fn next_native_tag()->Result<u64,Code>{
    NEXT_NATIVE_TAG.try_update(Ordering::AcqRel,Ordering::Acquire,|n|n.checked_add(1)).map_err(|_|OUT_OF_RANGE)
}
pub(super) fn dispatch_v2(s:&mut Session,e:&RuneEmbedInputV2,text:&str)->Result<bool,Code> {
    let observed_at=std::time::Instant::now();
    if e.flags&NATIVE_DOUBLE_DOWN!=0&&!s.cell_strict{return Err(BAD_ARGUMENT)}
    s.native_input.accept(s.generation,e)?;
    let tag=next_native_tag()?;
    let _scope=rune_host::input::time::owner_scope(Some(tag));
    let cell_focus_gain=if e.input.kind==12{s.cell_focus_changed(e.input.code!=0)?}else{false};
    if s.cell_enabled()&&s.live(){
        // A discrete newer native edge retires an unclaimed prior offer. Mere
        // hover/motion and the matching physical Up do not starve dispatch.
        if s.cell_sent&&matches!(e.input.kind,2|5|6|7|9|10){
            s.ui.runtime_mut().state.owner_cell_ui.cancel_navigation();
            let keep=super::super::data_nav::owner_cell::continuation_keep(s.ui.runtime(),e);
            s.ui.runtime().state.client.owner_cell_native_boundary(s.gate.id,u64::from(s.generation),keep)?;
        }
    }
    // Native sequence was spent once, and any owner-cell discrete boundary
    // was retired first. A checked popup may consume a true exact Escape;
    // never dispatch that same key through cell or stock Kit routing.
    if e.input.kind==7&&e.origin==NATIVE_KEY&&e.input.modifiers==0&&text=="Escape"&&s.live()&&s.menu_focused{
        if s.popup_overlay.checked_escape(s.ui.runtime_mut(),true,tag){
            // The actor boundary above already retired pending/accepted
            // owner-cell receipt. Match that local classifier retirement,
            // including held cancellation tombstone and actual frame fence.
            s.ui.runtime_mut().state.owner_cell_ui.retire();
            s.gate.notify();return Ok(true)
        }
    }
    s.record_owner_menu_input(tag,e)?;
    if s.cell_enabled()&&s.live(){
        let scale=s.cell_pixels.map_or(1.,|p|p.2);
        match super::super::data_nav::owner_cell::input(s.ui.runtime_mut(),e,text,scale){
            super::super::data_nav::owner_cell::Route::Handled=>{s.gate.notify();return Ok(true)}
            super::super::data_nav::owner_cell::Route::Geometry=>s.cell_geometry_changed()?,
            super::super::data_nav::owner_cell::Route::GeometryHandled=>{s.cell_geometry_changed()?;s.gate.notify();return Ok(true)},
            super::super::data_nav::owner_cell::Route::Legacy=>{}
        }
    }
    let handled=dispatch_at(s,&e.input,text,Some(observed_at))?;
    if cell_focus_gain{s.draw_frame();}
    Ok(handled)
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
pub(super) fn dispatch(s:&mut Session,e:&RuneEmbedInputV1,text:&str)->Result<bool,Code>{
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
    if focus_gain&&s.ui.runtime().state.snapshot.owner_menu.is_some(){s.draw_frame();}
    s.gate.notify();Ok(handled)
}
