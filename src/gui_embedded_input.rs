// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed toolkit-neutral input. Physical/navigation keys are never used as text
//! commits inside an editor: the toolkit's Unicode/IME commit is authoritative.
use super::{RuneEmbedInputV1,Session};
use crate::{Code,BAD_ARGUMENT,BAD_UTF8,OUT_OF_RANGE};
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
    match e.kind{
        13=>{let was=s.live();s.requested_visible=e.code!=0;s.transition(was);return Ok(true)}
        14=>{let dark=e.code!=0;let rt=s.ui.runtime_mut();rt.state.theme.set_embedded_system(dark);
            rt.set_system_dark(dark);rt.invalidate();if s.live(){s.gate.notify()}return Ok(true)}
        _ if !s.live()=>return Ok(false),
        _=>{}
    }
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
    s.gate.notify();Ok(handled)
}
