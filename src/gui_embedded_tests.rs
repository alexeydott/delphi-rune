// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use std::{mem::size_of,ptr,sync::atomic::AtomicU32};
fn record()->RuneEmbedInputV1{RuneEmbedInputV1{size:size_of::<RuneEmbedInputV1>() as u32,kind:1,modifiers:0,code:0,x:0.,y:0.,dx:0.,dy:0.,text:ptr::null(),text_len:0,reserved:0}}
#[test]fn abi_safety_short_header_and_stale_id(){
    let short=4u32;assert_eq!(unsafe{size_checked::<RuneEmbedSurfaceV1>((&short as *const u32).cast())}.err(),Some(BAD_ARGUMENT));
    let(mut flags,mut timeout)=(1,0);assert_eq!(unsafe{rune_bridge_embed_frame_v1(0,&mut flags,&mut timeout)},STALE);assert_eq!((flags,timeout),(0,u32::MAX));
    assert_eq!(rune_bridge_embed_close_v1(0),STALE);
}
#[test]fn deadline_hidden_and_animating(){
    assert_eq!(frame_policy(false,false,false,None),(0,u32::MAX));assert_eq!(frame_policy(true,true,false,Some(6.0)),(3,16));
    assert_eq!(frame_policy(false,true,true,Some(0.0021)),(6,3));assert_eq!(frame_policy(false,false,true,Some(f64::NAN)),(4,u32::MAX));
    assert_eq!(geometry(0,100,1.,true),Ok((0.,100.)));assert!(geometry(0,100,1.,false).is_err());assert!(geometry(100,20,0.,true).is_err());
}
#[test]fn accepts_only_verified_utf8_offsets_and_valid_events(){
    let mut ev=record();ev.kind=10;ev.text="\u{e9}".as_ptr().cast();ev.text_len=2;ev.code=2;
    assert_eq!(unsafe{input::validate(&ev)},Err(BAD_ARGUMENT));ev.code=3;assert_eq!(unsafe{input::validate(&ev)},Ok("\u{e9}"));
    ev.text=[0xffu8].as_ptr().cast();ev.text_len=1;assert_eq!(unsafe{input::validate(&ev)},Err(crate::BAD_UTF8));
    ev=record();ev.x=f32::NAN;assert_eq!(unsafe{input::validate(&ev)},Err(BAD_ARGUMENT));ev=record();ev.modifiers=32;assert_eq!(unsafe{input::validate(&ev)},Err(BAD_ARGUMENT));
}
#[test]fn wake_coalescing_lifetime_and_reentry(){
    extern "C" fn ping(ctx:*mut c_void,id:u64,gen:u32){assert_eq!(id,77);assert_eq!(may_enter(),Err(BUSY));unsafe{&*ctx.cast::<AtomicU32>()}.fetch_add(gen,Ordering::AcqRel);}
    let n=AtomicU32::new(0);let g=WakeGate::new(77);g.notify();g.install(ping,(&n as *const AtomicU32).cast_mut().cast(),1);
    g.notify();g.notify();assert_eq!(n.load(Ordering::Acquire),1);g.acknowledge();g.notify();assert_eq!(n.load(Ordering::Acquire),2);
    g.enable(false);g.notify();g.clear();g.notify();assert_eq!(n.load(Ordering::Acquire),2);
    g.install(ping,(&n as *const AtomicU32).cast_mut().cast(),2);g.notify();assert_eq!(n.load(Ordering::Acquire),4);
}
#[test]fn sessions_do_not_cross_threads_even_for_invalid_input(){
    let id=next_id().unwrap();lock(&OWNERS).insert(id,thread::current().id());
    let code=std::thread::spawn(move||rune_bridge_embed_unbind_v1(id)).join().unwrap();assert_eq!(code,WRONG_THREAD);
    lock(&OWNERS).remove(&id); assert_eq!(rune_bridge_embed_unbind_v1(id),STALE)
}

#[test]
fn system_theme_is_per_host_and_not_overwritten_by_readers() {
    use crate::theme::{Mode,ThemeState,WindowTheme};
    let a=Arc::new(ThemeState::default());let b=Arc::new(ThemeState::default());
    let va=WindowTheme::new(a.clone());let vb=WindowTheme::new(b.clone());
    va.set_embedded_system(true);vb.set_embedded_system(false);
    assert!(a.query().dark);assert!(!b.query().dark);
    a.observe(Some(false));b.observe(Some(true));assert!(a.query().dark);assert!(!b.query().dark);
    a.set(Mode::Light);assert!(!a.query().dark);a.set(Mode::System);assert!(a.query().dark);
    drop(va);drop(vb);a.observe(Some(false));b.observe(Some(true));assert!(!a.info().dark);assert!(b.info().dark);
}

// These three are renderer-independent routing/ownership oracles exercised with
// the same native Rune APIs as the Window/GTK adapters, not synthetic counters.
#[test]
fn passive_surface_does_not_consume_wheel_or_wake_for_idle_pointer() {
    fn passive(_: &bool,_:&mut rune::Cx<bool>)->rune::El{rune::el().size(240.,140.)}
    let mut rt=rune::Runtime::new(false,passive,(240.,140.),rune::Env::new(false,1.));
    rt.frame(0.);let _=rt.observe_pointer(36.,48.);rt.frame(0.);
    assert!(!rt.observe_pointer(36.,48.));
    let (repaint,claimed)=rt.core_mut().web_wheel_event(rune::WheelEvent::new(0.,37.).at(36.,48.));
    assert!(!claimed&&!repaint,"a surrounding native scroller owns this wheel");
}
#[test]
fn overflowing_rune_scroll_takes_the_wheel() {
    fn view(_: &bool,_:&mut rune::Cx<bool>)->rune::El{
        rune::el().key("list").size(200.,100.).scroll(rune::ScrollSpec::default()).child(rune::el().size(190.,650.))
    }
    let mut rt=rune::Runtime::new(false,view,(200.,100.),rune::Env::new(false,1.));
    rt.frame(0.);let mut claimed=false;
    for dy in [-40.,40.] {let (_,result)=rt.core_mut().web_wheel_event(rune::WheelEvent::new(0.,dy).at(50.,50.));claimed|=result;rt.frame(0.016);}
    assert!(claimed,"a genuinely overflowing Rune viewport must be able to claim a wheel direction");
}
#[test]
fn nested_ffi_from_application_callback_rejects_even_before_lookup() {
    let res=crate::host::with_callback(||rune_bridge_embed_close_v1(0));
    assert_eq!(res,BUSY);assert_eq!(rune_bridge_embed_close_v1(0),STALE);
}
#[test]
fn embedded_tab_leaves_last_and_first_rune_control_without_wrapping() {
    fn view(_: &bool,_:&mut rune::Cx<bool>)->rune::El {
        rune::col().size(180.,90.)
            .child(rune::el().key("first").size(35.,24.).focusable(true))
            .child(rune::el().key("last").size(35.,24.).focusable(true))
    }
    let mut rt=rune::Runtime::new(false,view,(180.,90.),rune::Env::new(false,1.));
    rt.core_mut().set_tab_visits_controls(true);rt.core_mut().set_preserve_host_focus(true);rt.frame(0.);
    for (current,backwards) in [("last",false),("first",true)]{
        rt.update(|_,tx|tx.focus(current,true));rt.frame(0.);
        let _=rt.core_mut().take_tab_exit();let _=rt.core_mut().take_key_consumed();
        rt.key(rune::KeyEvent{key:rune::Key::Tab,mods:rune::Mods{shift:backwards,..Default::default()}});
        rt.frame(0.);
        assert!(rt.core_mut().take_tab_exit().is_some(),"native sibling must receive boundary Tab");
        assert!(!rt.core_mut().take_key_consumed(),"Tab may not be trapped inside the child");
    }
}

#[test]
fn lone_alt_release_fires_real_menu_bar_once_and_ordinary_keyup_stays_distinct() {
    fn view(_: &usize,_:&mut rune::Cx<usize>)->rune::El{
        rune::el().size(200.,80.).on_menu_bar_key(|n:&mut usize,_,_|{*n+=1;true})
    }
    fn ev(pressed:bool,ctrl:bool)->rune::KeyEvent{rune::KeyEvent{
        key:rune::Key::Modifier{modifier:rune::Modifier::AltLeft,pressed},
        mods:rune::Mods{alt:pressed,ctrl,cmd:ctrl,..Default::default()}}}
    let mut rt=rune::Runtime::new(0usize,view,(200.,80.),rune::Env::new(false,1.));
    rt.set_modifier_keys(true);rt.frame(0.);
    for pressed in [true,false,false]{
        assert!(input::queue_key(&mut rt,ev(pressed,false),pressed,false).is_none());
        rt.frame(0.);
    }
    assert_eq!(rt.state,1,"the release after Alt opens once; a stray release cannot reopen");
    for pressed in [true,false]{
        let _=input::queue_key(&mut rt,ev(pressed,true),pressed,false);rt.frame(0.);
    }
    assert_eq!(rt.state,1,"Ctrl+Alt/AltGr must never activate the menu");
    let ordinary=rune::KeyEvent{key:rune::Key::Text("a".into()),mods:Default::default()};
    assert_eq!(input::queue_key(&mut rt,ordinary,false,false),Some(false));
    rt.frame(0.);assert_eq!(rt.state,1);
}

#[test]
fn native_wake_callback_may_not_destroy_an_unrelated_idle_host() {
    use std::sync::atomic::AtomicI32;
    struct Context { other:usize, destroy:AtomicI32, nil:AtomicI32 }
    extern "C" fn on_wake(p:*mut c_void,_:u64,_:u32){
        let c=unsafe{&*p.cast::<Context>()};
        c.destroy.store(unsafe{crate::rune_host_destroy(c.other as *mut RuneHost)},Ordering::Release);
        c.nil.store(unsafe{crate::rune_host_destroy(std::ptr::null_mut())},Ordering::Release);
    }
    let other=crate::rune_host_create(None,std::ptr::null_mut());
    assert!(!other.is_null());
    let context=Context{other:other as usize,destroy:AtomicI32::new(1),nil:AtomicI32::new(1)};
    let gate=WakeGate::new(901);
    gate.install(on_wake,(&raw const context).cast_mut().cast(),1);
    // Exercise the actual worker-thread post boundary without starting a desktop renderer.
    std::thread::scope(|s| { s.spawn(|| gate.notify()).join().unwrap(); });
    assert_eq!(context.destroy.load(Ordering::Acquire),BUSY);
    assert_eq!(context.nil.load(Ordering::Acquire),crate::OK);
    gate.clear();
    assert_eq!(unsafe{crate::rune_bridge_load_tree(other,c"{\"name\":\"F\",\"kind\":\"form\"}".as_ptr())},crate::OK);
    assert_eq!(unsafe{crate::rune_host_destroy(other)},crate::OK);
}

#[test]
fn popup_abi_checks_exact_output_size_and_zeroes_only_valid_extent() {
    let mut bytes=[0xa5u8;600];
    let out=unsafe{bytes.as_mut_ptr().add(4).cast::<RuneEmbedPopupSnapshotV1>()};
    let size=std::mem::size_of::<RuneEmbedPopupSnapshotV1>() as u32;
    for cap in [0,size-1,size+1] {
        assert_eq!(unsafe{rune_bridge_embed_popup_snapshot_v1(0,1,out,cap)},BAD_ARGUMENT);
        assert!(bytes.iter().all(|v|*v==0xa5));
    }
    assert_eq!(unsafe{rune_bridge_embed_popup_snapshot_v1(0,1,std::ptr::null_mut(),size)},BAD_ARGUMENT);
    assert_eq!(unsafe{rune_bridge_embed_popup_snapshot_v1(0,1,out,size)},STALE);
    assert_eq!(&bytes[..4],&[0xa5;4]);
    assert!(bytes[4..596].iter().all(|v|*v==0));
    assert_eq!(&bytes[596..],&[0xa5;4]);
    assert_eq!(rune_bridge_embed_popup_mode_v1(0,1,2),BAD_ARGUMENT);
    let mut changed=7;
    assert_eq!(unsafe{rune_bridge_embed_popup_dismiss_v1(0,1,1,0,0,&mut changed)},BAD_ARGUMENT);
    assert_eq!(changed,0);
    assert_eq!(unsafe{rune_bridge_embed_popup_dismiss_v1(0,1,1,0,1,&mut changed)},STALE);
    assert_eq!(changed,0);
}

fn native_record()->RuneEmbedInputV2 {
    let mut prefix=record();
    prefix.size=size_of::<RuneEmbedInputV2>() as u32;
    RuneEmbedInputV2{input:prefix,attachment_generation:2,origin:1,native_sequence:1,
        native_time_ms:0,pointer_id:1,button:0,flags:0}
}
#[test]
fn native_v2_layout_and_short_header_are_independent_from_v1() {
    use std::mem::{align_of,offset_of};
    assert_eq!(size_of::<RuneEmbedInputV1>(),48);
    assert_eq!(size_of::<RuneEmbedInputV2>(),88);
    assert_eq!(align_of::<RuneEmbedInputV2>(),8);
    assert_eq!([offset_of!(RuneEmbedInputV2,input),offset_of!(RuneEmbedInputV2,attachment_generation),
        offset_of!(RuneEmbedInputV2,origin),offset_of!(RuneEmbedInputV2,native_sequence),
        offset_of!(RuneEmbedInputV2,native_time_ms),offset_of!(RuneEmbedInputV2,pointer_id),
        offset_of!(RuneEmbedInputV2,button),offset_of!(RuneEmbedInputV2,flags)],
        [0,48,52,56,64,72,80,84]);
    let old=record();assert_eq!(unsafe{size_checked::<RuneEmbedInputV2>((&old as *const RuneEmbedInputV1).cast())}.err(),Some(BAD_ARGUMENT));
    let v2=native_record();assert!(unsafe{size_checked(&v2)}.is_ok());
    let mut handled=99;assert_eq!(unsafe{rune_bridge_embed_input_v2(0,&v2,&mut handled)},STALE);assert_eq!(handled,0);
}
#[test]
fn native_v2_provenance_and_reserved_fields_are_strict() {
    let mut e=native_record();assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.input.kind=2;e.button=1;assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.flags=1;assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.flags=2;assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.input.kind=3;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));e.input.kind=2;
    e.flags=4;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.flags=0;e.button=0;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.button=1;e.pointer_id=2;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.pointer_id=1;e.origin=2;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e=native_record();e.input.kind=5;e.origin=2;assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.flags=1;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.flags=0;e.pointer_id=0;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e=native_record();e.input.kind=7;e.origin=3;e.pointer_id=0;e.input.text=b"Enter".as_ptr().cast();e.input.text_len=5;
    assert_eq!(unsafe{input::validate_v2(&e)},Ok("Enter"));
    e.input.modifiers=16;assert_eq!(unsafe{input::validate_v2(&e)},Ok("Enter"));
    e.input.kind=8;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.input.modifiers=0;e.input.x=1.;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.input.x=0.;e.input.text=b"InvalidKey".as_ptr().cast();e.input.text_len=10;
    assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.input.kind=9;e.origin=4;assert_eq!(unsafe{input::validate_v2(&e)},Ok("InvalidKey"));
    e.origin=5;assert_eq!(unsafe{input::validate_v2(&e)},Ok("InvalidKey"));
    e.input.kind=12;e.origin=6;e.input.text=ptr::null();e.input.text_len=0;e.input.code=1;
    assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.pointer_id=1;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.pointer_id=0;e.native_sequence=0;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.native_sequence=1;e.attachment_generation=0;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
}
#[test]
fn b1_native_ime_start_kind15_is_v2_only_exact_empty_and_not_a_malformed_alias(){
    let mut e=native_record();e.input.kind=15;e.origin=5;e.pointer_id=0;
    assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    assert_eq!(unsafe{input::validate(&e.input)},Err(BAD_ARGUMENT));
    for change in 0..10{
        let mut bad=native_record();bad.input.kind=15;bad.origin=5;bad.pointer_id=0;
        match change{
            0=>bad.origin=6,1=>bad.input.code=1,2=>bad.flags=1,3=>bad.pointer_id=1,
            4=>bad.input.modifiers=1,5=>bad.input.x=1.,6=>bad.input.dx=f32::NAN,
            7=>bad.input.reserved=1,8=>{bad.input.text=b"x".as_ptr().cast();bad.input.text_len=1},
            9=>bad.button=1,_=>unreachable!(),
        }
        assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    }
    let mut handled=99;assert_eq!(unsafe{rune_bridge_embed_input_v2(0,&e,&mut handled)},STALE);assert_eq!(handled,0);
}
#[test]
fn requested_native_b1_admission_result_bits_and_legacy_unflagged_boolean(){
    use input::NativeInputResult as R;
    for handled in [false,true]{
        let old=u32::from(handled);
        assert_eq!(R::ordinary(handled).encode(false),old);
        assert_eq!(R::ordinary(handled).encode(true),old);
        assert_eq!(R::b1(handled,false).encode(true),old);
        assert_eq!(R::b1(handled,true).encode(false),old);
        assert_eq!(R::b1(handled,true).encode(true),old|2);
        assert_eq!(R::ordinary_boundary(handled,true).encode(false),old);
        assert_eq!(R::ordinary_boundary(handled,true).encode(true),old|4);
        assert_eq!(R::ordinary_boundary(handled,false).encode(true),old);
    }
    let mut e=native_record();e.input.kind=7;e.origin=3;e.pointer_id=0;e.flags=input::REQUEST_B1_ADMISSION;
    e.input.text=b"a".as_ptr().cast();e.input.text_len=1;
    assert_eq!(unsafe{input::validate_v2(&e)},Ok("a"));
    e.input.kind=9;e.origin=4;assert_eq!(unsafe{input::validate_v2(&e)},Ok("a"));
    e.input.kind=10;e.origin=5;assert_eq!(unsafe{input::validate_v2(&e)},Ok("a"));
    e.input.kind=15;e.input.text=ptr::null();e.input.text_len=0;assert_eq!(unsafe{input::validate_v2(&e)},Ok(""));
    e.flags|=1;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    e.flags=input::REQUEST_B1_ADMISSION|8;assert_eq!(unsafe{input::validate_v2(&e)},Err(BAD_ARGUMENT));
    for kind in [1,2,3,4,5,6,12,13,14]{
        let mut bad=native_record();bad.input.kind=kind;bad.flags=input::REQUEST_B1_ADMISSION;
        assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    }
    let mut handled=99;let mut stale=native_record();stale.input.kind=15;stale.origin=5;stale.pointer_id=0;stale.flags=input::REQUEST_B1_ADMISSION;
    assert_eq!(unsafe{rune_bridge_embed_input_v2(0,&stale,&mut handled)},STALE);assert_eq!(handled,0);
}
#[cfg(windows)]
#[test]
fn requested_ordinary_boundary_rejects_repeat_packed_no_logical_and_ime_or_unknown(){
    let mut e=native_record();e.input.kind=7;e.origin=3;e.pointer_id=0;e.flags=input::REQUEST_B1_ADMISSION;
    assert!(input::ordinary_boundary_candidate(&e,"a"));assert!(input::ordinary_boundary_candidate(&e,"Enter"));
    assert!(!input::ordinary_boundary_candidate(&e,"Shift"));assert!(!input::ordinary_boundary_candidate(&e,"F1"));
    e.input.modifiers=16;assert!(!input::ordinary_boundary_candidate(&e,"a"));e.input.modifiers=0;
    e.input.code=0x8000_0000|0x41|(0x1e<<8)|(3<<17);assert!(!input::ordinary_boundary_candidate(&e,""));
    e.input.code=0;e.input.kind=9;e.origin=4;assert!(input::ordinary_boundary_candidate(&e,"я"));
    assert!(!input::ordinary_boundary_candidate(&e,"ab"));e.origin=5;assert!(!input::ordinary_boundary_candidate(&e,"я"));
}
fn packed_record(kind:u32,vk:u8,scan:u16,family:u32,text:&'static str,mods:u32)->RuneEmbedInputV2{
    let mut e=native_record();e.input.kind=kind;e.origin=3;e.pointer_id=0;
    e.input.code=0x8000_0000|u32::from(vk)|(u32::from(scan)<<8)|(family<<17);
    e.input.text_len=text.len() as u32;e.input.text=if text.is_empty(){ptr::null()}else{text.as_ptr().cast()};e.input.modifiers=mods;e
}
#[test]
fn native_v2_paired_printable_contract_is_strict_and_v1_unchanged(){
    let e=packed_record(7,82,19,1,"к",0);
    assert_eq!(unsafe{input::validate_v2(&e)},Ok("к"));
    let p=input::packed_key(&e.input).unwrap().unwrap();assert_eq!((p.vk,p.scan,p.family),(82,19,input::KeyFamily::Text));
    assert_eq!(unsafe{input::validate(&e.input)},Err(BAD_ARGUMENT));
    assert_eq!(unsafe{input::validate_v2(&packed_record(8,82,19,1,"к",2))},Ok("к")); // truthful changed Ctrl
    assert_eq!(unsafe{input::validate_v2(&packed_record(7,82,19,2,"r",2))},Ok("r"));
    assert_eq!(unsafe{input::validate_v2(&packed_record(8,82,19,2,"r",0))},Ok("r")); // original Command release
    assert_eq!(unsafe{input::validate_v2(&packed_record(7,186,39,3,"",0))},Ok(""));
    assert!(super::super::source_input::meaningful(7,""),"NoLogical actual Down retires older source arrival");
    assert!(!super::super::source_input::meaningful(8,""),"matching Up is not another source arrival");
    assert_eq!(unsafe{input::validate_v2(&packed_record(7,82,19,3,"",16))},Ok(""));
    for bad in [packed_record(7,0,19,1,"к",0),packed_record(7,82,256,1,"к",0),
        packed_record(7,82,19,0,"к",0),packed_record(7,82,19,1,"ab",0),
        packed_record(7,82,19,1,"",0),packed_record(7,82,19,3,"r",0),
        packed_record(7,82,19,1,"к",2),packed_record(7,82,19,2,"r",0),
        packed_record(8,82,19,1,"к",16),packed_record(7,82,19,1,"\n",0),
        packed_record(7,82,19,1," ",0),packed_record(7,82,19,1,"\u{85}",0)]{
        assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    }
    let mut bad=e;bad.input.code|=1<<19;assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    bad=e;bad.origin=4;assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    bad=e;bad.input.kind=9;assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    bad=e;bad.input.code&=0x7fff_ffff;assert_eq!(unsafe{input::validate_v2(&bad)},Err(BAD_ARGUMENT));
    let mut ordinary=native_record();ordinary.input.kind=7;ordinary.origin=3;ordinary.pointer_id=0;
    ordinary.input.text="r".as_ptr().cast();ordinary.input.text_len=1;assert_eq!(unsafe{input::validate_v2(&ordinary)},Ok("r"));
    ordinary.input.text=" ".as_ptr().cast();assert_eq!(unsafe{input::validate_v2(&ordinary)},Ok(" "));
    ordinary.input.kind=8;ordinary.input.modifiers=2;assert_eq!(unsafe{input::validate_v2(&ordinary)},Ok(" "),"ordinary actual Space Up keeps current modifiers");
}
#[test]
fn native_paired_keys_alias_repeat_editor_bypass_and_exact_terminal_release(){
    use input::{KeyFamily::*,PackedKey as P,KeyPairRoute as R,NativeKeyLedger};use rune::Key;
    let mut l=NativeKeyLedger::default();let a=P{vk:82,scan:19,family:Text};let alien=P{vk:83,scan:31,family:Text};
    let no=P{family:NoLogical,..a};let command=P{family:Command,..a};
    assert_eq!(l.offer(a,"к",true,false),Ok(R::Down(a,Key::Text("к".into()))));l.queued(a,"к").unwrap();
    assert_eq!(l.offer(a,"к",true,true),Ok(R::Down(a,Key::Text("к".into()))));
    assert_eq!(l.offer(alien,"к",true,false),Ok(R::Suppressed(true)),"alias physical key cannot overwrite prior logical press origin");
    assert_eq!(l.offer(alien,"к",false,false),Ok(R::Suppressed(true)));
    assert_eq!(l.offer(no,"",true,true),Ok(R::Suppressed(true)),"blocked physical repeat retires repeat, not original Up");
    assert_eq!(l.offer(a,"к",true,true),Ok(R::Suppressed(true)));
    assert_eq!(l.offer(a,"к",false,false),Ok(R::Up(Key::Text("к".into()))));
    assert_eq!(l.offer(command,"r",true,false),Ok(R::Down(command,Key::Command('r'))));l.queued(command,"r").unwrap();
    assert_eq!(l.offer(command,"r",false,false),Ok(R::Up(Key::Command('r'))));
    // Real editor bypass: no key was queued; even after editor focus changes
    // the matching physical release must not reach a fresh stock handler.
    assert_eq!(l.offer(a,"к",true,false),Ok(R::Down(a,Key::Text("к".into()))));l.block(a,"к",true);
    assert_eq!(l.offer(a,"к",true,true),Ok(R::Suppressed(false)));
    assert_eq!(l.offer(a,"к",false,false),Ok(R::Suppressed(false)));
    assert_eq!(l.offer(no,"",true,false),Ok(R::Suppressed(true)));assert_eq!(l.offer(no,"",false,false),Ok(R::Suppressed(true)));
    // All possible nonzero VKs remain bounded; no same-VK scan alias may
    // make a 256th physical press or preserve a stale prior release origin.
    l.clear();
    for vk in 1..=255{assert_eq!(l.offer(P{vk,scan:1,family:NoLogical},"",true,false),Ok(R::Suppressed(true)));}
    assert_eq!(l.offer(P{vk:1,scan:2,family:NoLogical},"",true,false),Err(STALE));
    assert_eq!(l.offer(P{vk:1,scan:1,family:NoLogical},"",false,false),Err(STALE));
}
#[test]
fn native_paired_continuity_loss_never_releases_or_rearms_old_origin(){
    use input::{KeyFamily::*,PackedKey as P,KeyPairRoute as R,NativeKeyLedger};use rune::Key;
    let a=P{vk:82,scan:19,family:Text};let scan=P{scan:20,..a};let command=P{family:Command,..a};
    for (p,text,down,repeat) in [(a,"к",true,false),(scan,"к",true,false),
        (scan,"к",false,false),(scan,"к",true,true),(command,"r",false,false),(a,"x",false,false)]{
        let mut l=NativeKeyLedger::default();
        l.offer(a,"к",true,false).unwrap();l.queued(a,"к").unwrap();
        assert_eq!(l.offer(p,text,down,repeat),Err(STALE));
        assert_eq!(l.offer(a,"к",false,false),Err(STALE));
        assert_eq!(l.offer(a,"к",true,false),Err(STALE),"no rearm until exact lifecycle cancel");
        assert_eq!(l.legacy("Escape"),Err(STALE));
        l.clear();assert_eq!(l.offer(a,"к",true,false),Ok(R::Down(a,Key::Text("к".into()))));
    }
    for (down,repeat) in [(true,true),(false,false)]{
        let mut l=NativeKeyLedger::default();assert_eq!(l.offer(a,"к",down,repeat),Err(STALE));
        assert_eq!(l.offer(a,"к",true,false),Err(STALE));
    }
}
#[test]
fn native_paired_and_code_zero_printable_lanes_never_mix_in_either_order(){
    use input::{KeyFamily::Text,PackedKey as P,KeyPairRoute as R,NativeKeyLedger};use rune::Key;
    let a=P{vk:82,scan:19,family:Text};let mut l=NativeKeyLedger::default();
    // Pure legacy caller and ordinary named/manual navigation keep old behavior.
    assert_eq!(l.legacy("r"),Ok(()));assert_eq!(l.legacy(" "),Ok(()));assert_eq!(l.legacy("r"),Ok(()));assert_eq!(l.legacy("Tab"),Ok(()));
    assert_eq!(l.offer(a,"r",true,false),Err(STALE),"legacy first cannot overwrite its pinned origin");
    assert_eq!(l.legacy("r"),Err(STALE));
    l.clear();assert_eq!(l.legacy("Alt"),Ok(()));assert_eq!(l.legacy("Tab"),Ok(()));
    assert_eq!(l.legacy(" "),Ok(()));assert_eq!(l.legacy(" "),Ok(())); // actual ordinary Space down/up before paired lane
    assert_eq!(l.offer(a,"r",true,false),Ok(R::Down(a,Key::Text("r".into()))));l.queued(a,"r").unwrap();
    assert_eq!(l.legacy(" "),Ok(()));assert_eq!(l.legacy(" "),Ok(())); // actual ordinary Space down/up while paired held
    assert_eq!(l.offer(a,"r",false,false),Ok(R::Up(Key::Text("r".into()))));
    assert_eq!(l.legacy(" "),Ok(()));assert_eq!(l.legacy(" "),Ok(())); // paired scope remains active after release
    assert_eq!(l.offer(a,"r",true,false),Ok(R::Down(a,Key::Text("r".into()))));l.queued(a,"r").unwrap();
    assert_eq!(l.legacy("Control"),Ok(()));assert_eq!(l.legacy("r"),Err(STALE),"paired first may not enter legacy");
    assert_eq!(l.offer(a,"r",false,false),Err(STALE));
    l.clear();assert_eq!(l.legacy("r"),Ok(()));
}
#[test]
fn native_paired_logical_up_preserves_original_retained_focus_and_current_modifiers(){
    use input::{KeyFamily,NativeKeyLedger,PackedKey,KeyPairRoute};use rune::{Key,KeyEvent,Mods};
    #[derive(Default)]struct State{ups:Vec<(&'static str,Key,Mods)>,downs:usize}
    fn view(_: &State,_:&mut rune::Cx<State>)->rune::El{rune::col().size(180.,100.)
        .child(rune::el().key("first").size(100.,38.).focusable(true).on_key(|s:&mut State,_,_|{s.downs+=1;true})
            .on_key_up(|s:&mut State,e,_|{s.ups.push(("first",e.key.clone(),e.mods));true}))
        .child(rune::el().key("second").size(100.,38.).focusable(true)
            .on_key_up(|s:&mut State,e,_|{s.ups.push(("second",e.key.clone(),e.mods));true}))}
    let mut rt=rune::Runtime::new(State::default(),view,(180.,100.),rune::Env::new(false,1.));let mut ledger=NativeKeyLedger::default();rt.frame(0.);
    let ctrl=Mods{ctrl:true,cmd:true,..Default::default()};let alt=Mods{alt:true,..Default::default()};
    for (family,text,initial,release,want) in [
        (KeyFamily::Text,"к",Mods::default(),ctrl,Key::Text("к".into())),
        (KeyFamily::Command,"r",ctrl,Mods::default(),Key::Command('r')),
        (KeyFamily::Text,"r",Mods::default(),alt,Key::Text("r".into()))]{
        rt.update(|_,tx|tx.focus("first",false));rt.frame(0.);
        let proof=PackedKey{vk:82,scan:19,family};let Ok(KeyPairRoute::Down(_,key))=ledger.offer(proof,text,true,false)else{panic!("valid down")};
        ledger.queued(proof,text).unwrap();let _=input::queue_key(&mut rt,KeyEvent{key,mods:initial},true,false);rt.frame(0.);
        rt.update(|_,tx|tx.focus("second",false));rt.frame(0.);
        let Ok(KeyPairRoute::Up(key))=ledger.offer(proof,text,false,false)else{panic!("valid up")};
        assert_eq!(key,want);let _=input::queue_key(&mut rt,KeyEvent{key,mods:release},false,false);rt.frame(0.);
        assert_eq!(rt.state.ups.last(),Some(&("first",want,release)),"release keeps original logical press origin, truthful current modifiers");
    }
    assert_eq!(rt.state.downs,3);assert_eq!(rt.state.ups.len(),3);
    // A real reported fresh nonrepeat while already held invalidates the
    // original origin. Actual runtime focus cancellation is the existing
    // native toolkit CancelInput path; no fabricated old Up.
    let proof=PackedKey{vk:82,scan:19,family:KeyFamily::Text};
    let Ok(KeyPairRoute::Down(_,key))=ledger.offer(proof,"к",true,false)else{panic!("fresh down")};
    ledger.queued(proof,"к").unwrap();let _=input::queue_key(&mut rt,KeyEvent{key,mods:Mods::default()},true,false);rt.frame(0.);
    assert_eq!(ledger.offer(proof,"к",true,false),Err(STALE));
    assert_eq!(ledger.offer(proof,"к",false,false),Err(STALE));
    rt.window_focus(false);ledger.clear();rt.frame(0.);rt.window_focus(true);rt.frame(0.);
    assert_eq!(ledger.offer(proof,"к",false,false),Err(STALE));
    assert_eq!(rt.state.ups.len(),3,"retired press cannot deliver a late Up to either focus");
}

#[test]
fn native_v2_sequence_rejects_replay_out_of_order_and_attachment_aba() {
    let mut state=input::NativeInputState::default();let mut e=native_record();
    assert_eq!(state.accept(2,&e),Ok(()));
    assert_eq!(state.accept(2,&e),Err(STALE));
    e.native_sequence=3;e.native_time_ms=u64::MAX-1;assert_eq!(state.accept(2,&e),Ok(()));
    e.native_sequence=4;e.native_time_ms=12;assert_eq!(state.accept(2,&e),Err(STALE));
    e.native_time_ms=u64::MAX-1;assert_eq!(state.accept(2,&e),Ok(()),"rejected clock regression does not consume serial");
    e.native_sequence=2;e.native_time_ms=u64::MAX;assert_eq!(state.accept(2,&e),Err(STALE));
    assert_eq!(state.accept(3,&e),Err(STALE),"old attachment cannot reset current floor");
    e.attachment_generation=3;e.native_sequence=1;e.native_time_ms=0;assert_eq!(state.accept(3,&e),Ok(()));
    e.attachment_generation=2;e.native_sequence=u64::MAX;assert_eq!(state.accept(3,&e),Err(STALE));
    e.attachment_generation=3;e.native_sequence=u64::MAX;assert_eq!(state.accept(3,&e),Ok(()));
    assert_eq!(state.accept(3,&e),Err(STALE));e.native_sequence=0;assert_eq!(state.accept(3,&e),Err(BAD_ARGUMENT));
}


/// Actual retained neutral Ribbon + exact common source worker. The internal
/// controlled native scope and applied ACK are expressly test fixtures, never
/// raw native input or an installed OS HRGN. Genuine local KeyTips, modifier
/// lifecycle, marked dialog, day focus and source callback/terminal remain real.
#[test]
fn actual_date_calendar_collects_distinct_dialog_and_consumes_selected_once(){
    use crate::host::{RibbonSourceNative,RibbonSourceApplied,RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp,WINDOW_TEST_LOCK};
    use crate::gui::{source_input as source,ribbon::{dates,menu}};
    use crate::{UiNode,ribbon::RibbonModel,OK};
    use rune::Env;
    use std::{cell::{Cell,RefCell},ffi::{CStr,CString}};
    #[derive(Default)]
    struct Sink{host:Cell<*const RuneHost>,receipt:Cell<Option<RibbonSourceReceipt>>,payload:RefCell<Option<serde_json::Value>>,
        codes:RefCell<Vec<Result<(),Code>>>,calls:Cell<usize>}
    extern "C" fn record(u:*mut c_void,_:*const c_char,kind:*const c_char,payload:*const c_char){
        let sink=unsafe{&*u.cast::<Sink>()};
        if unsafe{CStr::from_ptr(kind)}.to_bytes()!=b"ribbon_source_offer"{return;}
        let Ok(v)=serde_json::from_slice::<serde_json::Value>(unsafe{CStr::from_ptr(payload)}.to_bytes())else{return};
        let r=&v["source_receipt"];
        let (Some(receiver),Some(serial))=(r["receiver"].as_u64(),r["serial"].as_u64())else{return;};
        if r["kind"]!="date"{return;}
        let receipt=RibbonSourceReceipt{receiver,serial,kind:RibbonSourceKind::Date};
        sink.receipt.set(Some(receipt));sink.calls.set(sink.calls.get()+1);
        *sink.payload.borrow_mut()=Some(v);
        let h=unsafe{&*sink.host.get()};
        sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Reserve,false));
        sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Posted,false));
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let xml=r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H">
<group id="period" label="Period"><dateField id="first" label="From" width="188" keytip="D" dateLocale="en-GB" dateValue="2024-03-10" dateMin="2024-01-01" dateMax="2024-12-31" dateToday="2024-06-15" showToday="true" allowEmpty="true" sourceOwned="true" onChange="SetFirst"/>
<dateField id="second" label="To" width="188" keytip="E" dateLocale="en-GB" dateValue="2024-03-12" allowEmpty="true" sourceOwned="true" onChange="SetSecond"/></group>
<group id="other" label="Commands"><button id="ordinary" label="Ordinary" keytip="B" onAction="Ordinary"/></group>
</tab></tabs></ribbon></customUI>"#;
    for (locale,owned,glyph,scale,select) in [("en-GB",true,false,1.5,true),("en-GB",false,false,1.5,false),
        ("en-GB",true,true,1.5,false),("ru-RU",true,false,1.,false),("ja-JP",true,false,1.5,false)]{
        let sink=Sink::default();
        let mut h=Box::new(RuneHost::start(Some(record),(&sink as *const Sink as *mut Sink).cast()).unwrap());
        sink.host.set(&*h);
        let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"RuneRibbonOverlayRoot","w":900,"h":142,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":900,"h":142}]}"#).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        let own_xml=if owned{xml.to_string()}else{xml.replace("sourceOwned=\"true\"","sourceOwned=\"false\"")};
        let model=RibbonModel::parse(&own_xml.replace("en-GB",locale)).unwrap();
        h.change(move|s|{s.replace_tree(tree);s.install_ribbon("Ribbon",model)}).unwrap();
        let scope=h.open_embedded_gui().unwrap();let client=scope.client();let snap=client.snapshot(None).unwrap().unwrap();
        let state=WindowState::from_snapshot(client.clone(),snap,None);
        let viewport=(780./scale,600./scale);
        let mut app=rune::AppSpec::without_init("Date calendar exact test",viewport,view::view);
        app.poll=Some(poll);
        let mut rt=app.with_state(state).headless_runtime(viewport,Env::new(true,scale));
        rt.set_modifier_keys(true);rt.core_mut().set_tab_visits_controls(true);rt.core_mut().set_preserve_host_focus(true);
        let mut overlay=popup::PopupOverlay::new(701,1,(780,600),scale);
        overlay.set_enabled(&mut rt,true);
        let mut tag=input::native_tag_floor();
        let mut native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:701,binding:1,
            viewport:overlay.source_viewport().unwrap(),activation:2,arrival:0};
        client.ribbon_source_native(Some(native),tag,None).unwrap();
        rt.state.ribbon_source_input.native(Some(native));
        fn frame(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay){
            let drew=rt.frame(0.016);overlay.after_frame(rt,drew);
            if drew{
                if let Some(native)=rt.state.ribbon_source_input.current(){
                    let geometry=overlay.source_geometry(rt,true);
                    source::after_drawn(rt,native,geometry,true);
                }
            }
        }
        for _ in 0..4{frame(&mut rt,&mut overlay);}
        fn edge(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,native:&mut RibbonSourceNative,tag:&mut u64,text:&str,flags:u32,down:bool){
            let kind=if down{7}else{8};let meaningful=source::meaningful(kind,text);
            if meaningful{rt.update(|s,tx|{dates::remember_native_focus(s,tx);tx.live_only();});}
            *tag=tag.checked_add(1).unwrap();
            let next=RibbonSourceNative{arrival:if meaningful{*tag}else{native.arrival},..*native};
            rt.state.client.ribbon_source_native(Some(next),*tag,Some(*native)).unwrap();
            rt.state.ribbon_source_input.native(Some(next));*native=next;
            let _input_scope=rune_host::input::time::owner_scope(Some(*tag));
            source::input(rt,*tag,kind,[0.,0.],3,0,false,flags,text);
            let queued=input::calendar_test_key(rt,text,flags,down);
            frame(rt,overlay);
            if queued.is_none(){let _=rt.core_mut().take_key_consumed();let _=rt.core_mut().take_tab_exit();}
            for _ in 0..2{frame(rt,overlay);}
        }
        for (text,flags,down) in [("Alt",4,true),("Alt",0,false),("h",0,true),("h",0,false),("d",0,true),("d",0,false)]{
            edge(&mut rt,&mut overlay,&mut native,&mut tag,text,flags,down);
        }
        fn click(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,key:&str){
            let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).unwrap();
            let (x,y)=(e.rect[0]+e.rect[2]/2.,e.rect[1]+e.rect[3]/2.);
            rt.pointer_move(x,y);rt.pointer_down(x,y);rt.pointer_up(x,y);
            for _ in 0..4{frame(rt,overlay);}
        }
        let day=dates::calendar_test_state(&rt.state,"first").0;
        // Locale can legitimately put year/month first. Exercise the actual
        // retained day hit (headless only) before changing that civil day.
        if rt.presented_focus_key()!=Some(day.as_str()){click(&mut rt,&mut overlay,&day);}
        assert_eq!(rt.presented_focus_key(),Some(day.as_str()));
        edge(&mut rt,&mut overlay,&mut native,&mut tag,"ArrowUp",0,true);
        edge(&mut rt,&mut overlay,&mut native,&mut tag,"ArrowUp",0,false);
        let field=dates::calendar_test_state(&rt.state,"first");
        assert_eq!(field.2.as_deref(),Some("2024-03-11"));assert!(field.3);
        if glyph{click(&mut rt,&mut overlay,&field.1.unwrap());}
        else {
            for (text,flags,down) in [("Alt",4,true),("ArrowDown",4,true),("ArrowDown",4,false),("Alt",0,false)]{
                edge(&mut rt,&mut overlay,&mut native,&mut tag,text,flags,down);
            }
        }
        assert!(dates::calendar_test_state(&rt.state,"first").4.is_some());
        let menu::MenuPlan::Open{keys,..}=menu::inspect_plan(&rt.state)else{panic!("actual open calendar")};
        assert_eq!(keys.len(),1);let panel_key=keys[0].key.clone();
        let mut previous=None;
        for n in 0..8 {
            frame(&mut rt,&mut overlay);
            let snapshot=overlay.snapshot(&rt,true);
            assert_eq!(snapshot.status,popup::Status::Presented,"actual strict popup collector locale={locale} frame={n}");
            let geometry=overlay.source_geometry(&rt,true).expect("actual source geometry");
            assert_eq!(geometry.parts.len(),1);
            assert_eq!(geometry.parts[0].key,panel_key);
            let elems=rt.elements();
            assert_eq!(elems.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(panel_key.as_str())).count(),1);
            let panel=elems.iter().find(|e|!e.exiting&&e.key.as_deref()==Some(panel_key.as_str())).unwrap();
            assert!(source::exact_full_dialog(&rt,panel));
            let picker=format!("{panel_key}-picker");let selected=format!("{picker}-day-2024-03-11");
            assert_eq!(elems.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(picker.as_str())).count(),1);
            assert_eq!(rt.presented_focus_key(),Some(selected.as_str()));
            assert!(elems.iter().any(|e|!e.exiting&&e.key.as_deref()==Some(selected.as_str())&&e.role=="gridcell"&&e.path.starts_with(&format!("{}/",panel.path))));
            if let Some(old)=previous{assert_eq!(snapshot.rects,old,"stable exact native mask during calendar display");}
            previous=Some(snapshot.rects);
        }
        assert_eq!(sink.calls.get(),0,"opening dirty calendar never commits");
        if select{
            // Controlled internal ACK from this exact real retained collector,
            // only in this neutral test. Raw API would reject fake OS sessions.
            let geometry=overlay.source_geometry(&rt,true).unwrap();
            h.ribbon_source_applied_ack(RibbonSourceApplied{fence:geometry.fence,strip:[0,0,780,213]},false,None).unwrap().result.unwrap();
            assert!(client.ribbon_source_applied_for_input(native).unwrap().is_some());
            edge(&mut rt,&mut overlay,&mut native,&mut tag,"Enter",0,true);
            edge(&mut rt,&mut overlay,&mut native,&mut tag,"Enter",0,false);
            assert!(dates::calendar_test_state(&rt.state,"first").4.is_none());
            let r=sink.receipt.get().expect("one actual Date source offer");
            assert_eq!(sink.calls.get(),1);assert_eq!(*sink.codes.borrow(),vec![Ok(()),Ok(())]);
            let offer=sink.payload.borrow().clone().unwrap();
            assert_eq!(offer["date_intent"],"calendar");assert_eq!(offer["date_value"],"2024-03-11");
            assert_eq!(offer["previous_date_value"],"2024-03-10");
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.controls["first"].date.as_ref().unwrap().value.clone())).unwrap().as_deref(),Some("2024-03-10"));
            assert_eq!(h.ribbon_source_claim_event(r,RibbonSourceOp::Consume,true),Ok(()));
            // Synthetic neutral authoritative owner readback only after actual
            // worker consumption. Exact original rendered model was unchanged.
            let payload=CString::new(serde_json::json!({"generation":offer["generation"],"revision":offer["revision"],
                "controls":[{"id":"first","date":{"value":"2024-03-11"}}]}).to_string()).unwrap();
            assert_eq!(unsafe{crate::rune_bridge_ribbon_patch_v1(&mut*h,c"Ribbon".as_ptr(),payload.as_ptr())},OK);
            assert_eq!(h.ribbon_source_claim_event(r,RibbonSourceOp::Finish,false),Ok(()));
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.controls["first"].date.as_ref().unwrap().value.clone())).unwrap().as_deref(),Some("2024-03-11"));
            for _ in 0..4{frame(&mut rt,&mut overlay);}
            assert_eq!(sink.calls.get(),1);
        }else{
            edge(&mut rt,&mut overlay,&mut native,&mut tag,"Escape",0,true);
            edge(&mut rt,&mut overlay,&mut native,&mut tag,"Escape",0,false);
            assert!(dates::calendar_test_state(&rt.state,"first").4.is_none());
            assert_eq!(sink.calls.get(),0);
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.controls["first"].date.as_ref().unwrap().value.clone())).unwrap().as_deref(),Some("2024-03-10"));
        }
        let _=client.ribbon_source_retire_native_exact(native,tag);
    }
}

#[test]
fn native_paired_owner_editor_interception_never_creates_false_press_or_steals_owed_release(){
    use input::{KeyFamily,KeyPairRoute,NativeKeyLedger,OwnerEditorKeyRoute,PackedKey};
    use rune::{Key,KeyEvent,Mods};
    #[derive(Default)]struct Retained{downs:usize,ups:Vec<(&'static str,Key,Mods)>}
    fn view(_: &Retained,_:&mut rune::Cx<Retained>)->rune::El{
        rune::col().size(180.,100.)
          .child(rune::el().key("prior").size(100.,38.).focusable(true)
            .on_key(|s:&mut Retained,_,_|{s.downs+=1;true})
            .on_key_up(|s:&mut Retained,e,_|{s.ups.push(("prior",e.key.clone(),e.mods));true}))
          .child(rune::el().key("current").size(100.,38.).focusable(true)
            .on_key(|s:&mut Retained,_,_|{s.downs+=1;true})
            .on_key_up(|s:&mut Retained,e,_|{s.ups.push(("current",e.key.clone(),e.mods));true}))
    }
    let mut rt=rune::Runtime::new(Retained::default(),view,(180.,100.),rune::Env::new(false,1.));
    rt.frame(0.);
    let mut keys=NativeKeyLedger::default();let proof=PackedKey{vk:82,scan:19,family:KeyFamily::Text};
    let text="\u{43a}";
    // Exact ledger admission followed by the current owned-editor denial.
    // This routing unit uses the same interceptor decision as dispatch_v2;
    // actual owner editor focus/text authority is tested separately.
    rt.update(|_,tx|tx.focus("current",false));rt.frame(0.);
    let route=Some(keys.offer(proof,text,true,false).unwrap());
    assert!(input::owner_editor_can_intercept(&route));
    assert_eq!(input::route_owner_editor_key(&mut keys,route,text,true),OwnerEditorKeyRoute::Handled);
    for down in [true,false]{
        let route=Some(keys.offer(proof,text,down,down).unwrap());
        assert!(!input::owner_editor_can_intercept(&route));
        assert_eq!(input::route_owner_editor_key(&mut keys,route,text,true),
            OwnerEditorKeyRoute::Paired(KeyPairRoute::Suppressed(true)));
    }
    assert_eq!(rt.state.downs,0);assert!(rt.state.ups.is_empty());
    // A genuinely queued prior press survives current owner denial of its
    // repeat. Its exact original logical Up remains owed to Rune's actual
    // retained press origin even when actual focus moved.
    rt.update(|_,tx|tx.focus("prior",false));rt.frame(0.);
    let route=Some(keys.offer(proof,text,true,false).unwrap());
    let OwnerEditorKeyRoute::Paired(KeyPairRoute::Down(p,key))=input::route_owner_editor_key(&mut keys,route,text,false)
        else{panic!("exact ordinary paired Down")};
    keys.queued(p,text).unwrap();
    let _=input::queue_key(&mut rt,KeyEvent{key,mods:Mods::default()},true,false);rt.frame(0.);
    assert_eq!(rt.state.downs,1);
    rt.update(|_,tx|tx.focus("current",false));rt.frame(0.);
    let route=Some(keys.offer(proof,text,true,true).unwrap());
    assert!(input::owner_editor_can_intercept(&route));
    assert_eq!(input::route_owner_editor_key(&mut keys,route,text,true),OwnerEditorKeyRoute::Handled);
    let route=Some(keys.offer(proof,text,false,false).unwrap());
    assert!(!input::owner_editor_can_intercept(&route));
    let OwnerEditorKeyRoute::Paired(KeyPairRoute::Up(key))=input::route_owner_editor_key(&mut keys,route,text,true)
        else{panic!("owed release must remain exact")};
    let current_mods=Mods{ctrl:true,cmd:true,..Default::default()};
    let _=input::queue_key(&mut rt,KeyEvent{key,mods:current_mods},false,false);rt.frame(0.);
    assert_eq!(rt.state.downs,1);
    assert_eq!(rt.state.ups,vec![("prior",Key::Text(text.into()),current_mods)]);
    // An earlier IME/editor-bypassed press keeps its original fallback bit,
    // never a new source command; NoLogical keeps its admitted suppression.
    let route=Some(keys.offer(proof,text,true,false).unwrap());
    assert!(input::owner_editor_can_intercept(&route));
    keys.block(proof,text,true);
    let route=Some(keys.offer(proof,text,false,false).unwrap());
    assert!(!input::owner_editor_can_intercept(&route));
    assert_eq!(input::route_owner_editor_key(&mut keys,route,text,true),
        OwnerEditorKeyRoute::Paired(KeyPairRoute::Suppressed(false)));
    let no=PackedKey{vk:192,scan:41,family:KeyFamily::NoLogical};
    for down in [true,false]{
        let route=Some(keys.offer(no,"",down,false).unwrap());
        assert!(!input::owner_editor_can_intercept(&route));
        assert_eq!(input::route_owner_editor_key(&mut keys,route,"",true),
            OwnerEditorKeyRoute::Paired(KeyPairRoute::Suppressed(true)));
    }
    assert_eq!(input::route_owner_editor_key(&mut keys,None,"a",true),OwnerEditorKeyRoute::Handled);
    assert_eq!(input::route_owner_editor_key(&mut keys,None,"a",false),OwnerEditorKeyRoute::Legacy);
    // Fresh duplicate physical press after an editor-blocked origin is
    // continuity loss, not a new press or a later release authority.
    let route=Some(keys.offer(proof,text,true,false).unwrap());
    assert_eq!(input::route_owner_editor_key(&mut keys,route,text,true),OwnerEditorKeyRoute::Handled);
    assert_eq!(keys.offer(proof,text,true,false),Err(STALE));
    assert_eq!(keys.offer(proof,text,false,false),Err(STALE));
    assert_eq!(rt.state.downs,1);assert_eq!(rt.state.ups.len(),1);
}


/// Real retained Rune UI + exact internal synthetic V2 source scope, no OS
/// native child/HRGN, no physical input, no real business or private data.
#[test]
fn actual_search_retained_draft_clear_blur_and_distinct_native_submit_offers(){
    use crate::host::{RibbonSourceNative,RibbonSourceApplied,RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp,WINDOW_TEST_LOCK};
    use crate::gui::{source_input as source,ribbon::searches};
    use crate::{UiNode,ribbon::{RibbonModel,SearchValueState},OK};
    use rune::{Env,Key,KeyEvent,Mods};
    use std::{cell::{Cell,RefCell},ffi::{CStr,CString}};
    #[derive(Default)]
    struct Sink{host:Cell<*const RuneHost>,receipt:Cell<Option<RibbonSourceReceipt>>,events:RefCell<Vec<(String,serde_json::Value)>>,codes:RefCell<Vec<Result<(),Code>>>}
    extern "C" fn record(u:*mut c_void,_:*const c_char,kind:*const c_char,payload:*const c_char){
        let sink=unsafe{&*u.cast::<Sink>()};let kind=unsafe{CStr::from_ptr(kind)}.to_string_lossy().into_owned();
        let Ok(v)=serde_json::from_slice::<serde_json::Value>(unsafe{CStr::from_ptr(payload)}.to_bytes())else{return;};
        if kind=="ribbon_source_offer"{
            let r=&v["source_receipt"];let (Some(receiver),Some(serial))=(r["receiver"].as_u64(),r["serial"].as_u64())else{return;};
            if r["kind"]!="search_submit"{return;}
            let receipt=RibbonSourceReceipt{receiver,serial,kind:RibbonSourceKind::SearchSubmit};sink.receipt.set(Some(receipt));
            let h=unsafe{&*sink.host.get()};sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Reserve,false));
            sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Posted,false));
        }
        sink.events.borrow_mut().push((kind,v));
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());let sink=Sink::default();
    let mut h=Box::new(RuneHost::start(Some(record),(&sink as *const Sink as *mut Sink).cast()).unwrap());sink.host.set(&*h);
    let mut raster=Vec::new();{let mut e=png::Encoder::new(&mut raster,1,1);e.set_color(png::ColorType::Rgba);e.set_depth(png::BitDepth::Eight);
        e.write_header().unwrap().write_image_data(&[30,120,210,255]).unwrap();}
    let hex=raster.iter().map(|v|format!("{v:02x}")).collect::<String>();
    let xml=format!(r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Search">
        <searchBox id="q" label="Search" keytip="Q" width="150" text="seed" shiftEnter="true" onDraft="Draft" onClear="Clear" onSubmit="Submit">
        <glyph role="submit" label="Find" imagePng="{hex}"/><glyph role="clear" label="Clear" imagePng="{hex}"/></searchBox>
        <button id="other" label="Other" onAction="Other"/></group></tab></tabs></ribbon></customUI>"#);
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"RuneRibbonOverlayRoot","w":780,"h":142,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":780,"h":142}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();let model=RibbonModel::parse(&xml).unwrap();
    h.change(move|s|{s.replace_tree(tree);s.install_ribbon("Ribbon",model)}).unwrap();let scope=h.open_embedded_gui().unwrap();let client=scope.client();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    let mut app=rune::AppSpec::without_init("Search exact retained test",(780.,600.),view::view);app.setup=Some(setup);app.poll=Some(poll);
    let mut rt=app.with_state(state).headless_runtime((780.,600.),Env::new(true,1.));rt.set_modifier_keys(true);rt.core_mut().set_tab_visits_controls(true);rt.core_mut().set_preserve_host_focus(true);
    let mut overlay=popup::PopupOverlay::new(709,1,(780,600),1.);overlay.set_enabled(&mut rt,true);
    let mut tag=input::native_tag_floor();let mut native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:709,binding:1,viewport:overlay.source_viewport().unwrap(),activation:2,arrival:0};
    client.ribbon_source_native(Some(native),tag,None).unwrap();rt.state.ribbon_source_input.native(Some(native));
    fn frame(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay){
        for _ in 0..4{
            // Runtime::frame returns animation continuation, NOT Drawn.
            // Pinned headless RuntimeCore reports actual completed full
            // paint passes plus monotonically advanced drawn geometry and
            // instance paint-count stamps. A stationary real paint counts;
            // animation or an unchanged/idle frame alone never does.
            let before=rt.core().semantic_view().drawn_gen();
            let before_instances=rt.core().instances_digest_key();
            let animating=rt.frame(0.016);
            let after=rt.core().semantic_view().drawn_gen();
            let after_instances=rt.core().instances_digest_key();
            let passes=rt.core().last_frame_paint_passes();
            let drew=passes>0&&after>before&&after_instances.1>before_instances.1;
            if drew||animating{eprintln!("SEARCH-DIAG actual headless paint={} animating={} passes={} drawn={}->{} instance_paint={}->{}",drew,animating,passes,before,after,before_instances.1,after_instances.1);}
            overlay.after_frame(rt,drew);
            if drew{if let Some(native)=rt.state.ribbon_source_input.current(){let geometry=overlay.source_geometry(rt,true);source::after_drawn(rt,native,geometry,true);}}
        }
    }
    fn click(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,key:&str){
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(key)).expect("actual retained hit target");
        let(x,y)=(e.rect[0]+e.rect[2]/2.,e.rect[1]+e.rect[3]/2.);rt.pointer_move(x,y);rt.pointer_down(x,y);rt.pointer_up(x,y);frame(rt,overlay);
    }
    fn replace(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,text:&str){
        rt.key(KeyEvent{key:Key::Text("a".into()),mods:Mods{cmd:true,ctrl:true,..Default::default()}});
        rt.key(KeyEvent{key:Key::Text(text.into()),mods:Mods::default()});frame(rt,overlay);
    }
    fn edge(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,native:&mut RibbonSourceNative,tag:&mut u64,text:&str,flags:u32,down:bool){
        let kind=if down{7}else{8};*tag=tag.checked_add(1).unwrap();
        let next=RibbonSourceNative{arrival:if source::meaningful(kind,text){*tag}else{native.arrival},..*native};
        rt.state.client.ribbon_source_native(Some(next),*tag,Some(*native)).unwrap();rt.state.ribbon_source_input.native(Some(next));*native=next;
        let _scope=rune_host::input::time::owner_scope(Some(*tag));source::input(rt,*tag,kind,[0.,0.],3,0,false,flags,text);
        source::search_test_diagnostic(rt,if down{"captured-down-before-dispatch"}else{"captured-up-before-dispatch"});
        let _=input::calendar_test_key(rt,text,flags,down);
        source::search_test_diagnostic(rt,if down{"after-dispatch-down"}else{"after-dispatch-up"});
        frame(rt,overlay);
    }
    frame(&mut rt,&mut overlay);let (field,submit,clear,raw,state)=searches::test_state(&rt.state,"q").unwrap();
    assert_eq!((raw,state),("seed".into(),SearchValueState::Text));
    assert!(rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())&&e.role=="textbox"));
    for k in [&submit,&clear]{assert!(rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(k.as_str())&&e.role=="button"));}
    click(&mut rt,&mut overlay,&field);sink.events.borrow_mut().clear();
    replace(&mut rt,&mut overlay,"typed");replace(&mut rt,&mut overlay,"seed");
    let events=sink.events.borrow();assert_eq!(events.len(),2);assert_eq!(events[0].0,"ribbon_search_draft");assert_eq!(events[0].1["search_text"],"typed");
    assert_eq!(events[1].0,"ribbon_search_draft");assert_eq!(events[1].1["search_text"],"seed");drop(events);
    // Actual retained blur: no submission, no source receipt or duplicate draft.
    rt.update(|_,tx|tx.blur());frame(&mut rt,&mut overlay);assert_eq!(sink.events.borrow().len(),2);
    // Untagged headless submit click cannot create a source receipt.
    click(&mut rt,&mut overlay,&submit);assert_eq!(sink.events.borrow().len(),2);
    click(&mut rt,&mut overlay,&clear);let events=sink.events.borrow();assert_eq!(events.len(),3);assert_eq!(events[2].0,"ribbon_search_clear");
    assert_eq!(events[2].1["search_value_state"],"null");assert!(events[2].1.get("source_receipt").is_none());drop(events);
    let(_,_,clear_after,raw,state)=searches::test_state(&rt.state,"q").unwrap();assert_eq!((raw,state),(String::new(),SearchValueState::Null));
    assert!(!rt.elements().iter().any(|e|!e.exiting&&e.key.as_deref()==Some(clear_after.as_str())));
    // Both plain Enter and opted-in Shift+Enter use actual captured actions.
    // Declaration's Shift=true is permission, not the actual pressed modifier.
    // Source model remains unchanged until the neutral owner publishes.
    // Real background roles are distinct even for an empty/Null field in
    // each pinned theme; authority still comes only from the actual Drawn.
    for p in [&crate::theme::DARK,&crate::theme::LIGHT]{assert_ne!(p.panel,p.field);}
    let mut masked_floor=0;
    for (want,flags,focus_submit) in [("enter",0,false),("shift_enter",1,false),("glyph",0,true)]{
        let(field,submit,_,_,_)=searches::test_state(&rt.state,"q").unwrap();
        let focus=if focus_submit{submit}else{field};rt.update(|_,tx|tx.focus(focus.clone(),true));frame(&mut rt,&mut overlay);
        eprintln!("SEARCH-DIAG case={} flags={} focus={:?} masked_floor={}",want,flags,focus,masked_floor);
        source::search_test_diagnostic(&rt,"after-focus-before-current-geometry-ack");
        // No simulated input or collector injection. A pending-masked frame
        // remains nonauthoritative until the ordinary production setup/waker
        // and actual frame(true) collector observes the newly enabled face.
        let mut current=None;
        for _ in 0..64 {
            current=source::search_test_current_hit(&rt,&focus,focus_submit,masked_floor);
            if current.is_some(){break;}
            frame(&mut rt,&mut overlay);
        }
        source::search_test_diagnostic(&rt,"bounded-current-hit-before-geometry-ack");
        assert!(current.is_some(),"fresh unmasked actual Drawn required before {want}, floor={masked_floor}");
        assert_eq!(rt.presented_focus_key(),Some(focus.as_str()));
        let geo=overlay.source_geometry(&rt,true).expect("actual closed source collector");
        h.ribbon_source_applied_ack(RibbonSourceApplied{fence:geo.fence,strip:[0,0,780,142]},false,None).unwrap().result.unwrap();
        sink.receipt.set(None);let before=sink.events.borrow().len();edge(&mut rt,&mut overlay,&mut native,&mut tag,"Enter",flags,true);
        edge(&mut rt,&mut overlay,&mut native,&mut tag,"Enter",flags,false);
        let r=sink.receipt.get().unwrap_or_else(||panic!("one matching search source offer: case={want} before={before} after={}",sink.events.borrow().len()));let events=sink.events.borrow();assert_eq!(events.len(),before+1);
        let offer=events.last().unwrap().1.clone();assert_eq!(offer["search_trigger"],want);assert_eq!(offer["search_text"],"");assert_eq!(offer["search_value_state"],"null");
        drop(events);
        let actual_masked=source::search_test_masked_frame(&rt.state).expect("actual pending Drawn has no interactive Search proof");
        assert_eq!(h.ribbon_source_claim_event(r,RibbonSourceOp::Consume,true),Ok(()));
        // One neutral authoritative model readback only; no query executed.
        let patch=CString::new(serde_json::json!({"generation":offer["generation"],"revision":offer["revision"],"controls":[{"id":"q","search_box":{"text":"","value_state":"null"}}]}).to_string()).unwrap();
        assert_eq!(unsafe{crate::rune_bridge_ribbon_patch_v1(&mut*h,c"Ribbon".as_ptr(),patch.as_ptr())},OK);
        masked_floor=source::search_test_drawn_floor(&rt.state);
        assert_eq!(actual_masked,masked_floor);
        assert_eq!(h.ribbon_source_claim_event(r,RibbonSourceOp::Finish,false),Ok(()));
        // Terminal receipt alone does not change any actual collector; the
        // exact masked frame remains inert before the next genuine draw.
        assert_eq!(source::search_test_masked_frame(&rt.state),Some(masked_floor));
        assert!(source::search_test_current_hit(&rt,&focus,focus_submit,masked_floor).is_none());
        frame(&mut rt,&mut overlay);
        assert_eq!(sink.events.borrow().len(),before+1);
    }
    assert_eq!(*sink.codes.borrow(),vec![Ok(());6]);let _=client.ribbon_source_retire_native_exact(native,tag);
}

#[test]
fn actual_search_local_draft_survives_unrelated_patch_but_retires_changed_source(){
    use crate::host::{RibbonSourceNative,WINDOW_TEST_LOCK};
    use crate::gui::{source_input as source,ribbon::searches};
    use crate::{UiNode,ribbon::{RibbonModel,SearchValueState},OK};
    use rune::{Env,Key,KeyEvent,Mods};
    use std::{cell::RefCell,ffi::{CStr,CString}};
    #[derive(Default)]struct Sink{events:RefCell<Vec<(String,serde_json::Value)>>}
    extern "C" fn record(u:*mut c_void,_:*const c_char,k:*const c_char,p:*const c_char){
        let sink=unsafe{&*u.cast::<Sink>()};
        let kind=unsafe{CStr::from_ptr(k)}.to_string_lossy().into_owned();
        if let Ok(v)=serde_json::from_slice(unsafe{CStr::from_ptr(p)}.to_bytes()){sink.events.borrow_mut().push((kind,v));}
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let sink=Sink::default();let mut h=Box::new(RuneHost::start(Some(record),(&sink as *const Sink as *mut Sink).cast()).unwrap());
    let xml=|seed:&str,route:&str|format!(r#"<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Search">
        <searchBox id="q" label="Search" width="150" presentation="editorOnly" text="{seed}" onDraft="Draft" onSubmit="{route}"/>
        <button id="other" label="Other" onAction="Other"/></group></tab></tabs></ribbon></customUI>"#);
    let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"RuneRibbonOverlayRoot","w":780,"h":142,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":780,"h":142}]}"#).unwrap();
    tree.prepare(&mut Default::default()).unwrap();let model=RibbonModel::parse(&xml("seed","Submit")).unwrap();
    h.change(move|s|{s.replace_tree(tree);s.install_ribbon("Ribbon",model)}).unwrap();
    let scope=h.open_embedded_gui().unwrap();let client=scope.client();
    let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
    let mut app=rune::AppSpec::without_init("Search draft revision",(780.,600.),view::view);app.setup=Some(setup);app.poll=Some(poll);
    let mut rt=app.with_state(state).headless_runtime((780.,600.),Env::new(true,1.));rt.set_modifier_keys(true);
    rt.core_mut().set_tab_visits_controls(true);rt.core_mut().set_preserve_host_focus(true);
    let mut overlay=popup::PopupOverlay::new(711,1,(780,600),1.);overlay.set_enabled(&mut rt,true);
    let tag=input::native_tag_floor();let native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:711,binding:1,viewport:overlay.source_viewport().unwrap(),activation:2,arrival:0};
    client.ribbon_source_native(Some(native),tag,None).unwrap();rt.state.ribbon_source_input.native(Some(native));
    fn frame(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay){
        for _ in 0..8{
            let b=rt.core().semantic_view().drawn_gen();let ib=rt.core().instances_digest_key();
            let _=rt.frame(0.016);let a=rt.core().semantic_view().drawn_gen();let ia=rt.core().instances_digest_key();
            let drew=rt.core().last_frame_paint_passes()>0&&a>b&&ia.1>ib.1;
            overlay.after_frame(rt,drew);
            if drew{if let Some(n)=rt.state.ribbon_source_input.current(){let g=overlay.source_geometry(rt,true);source::after_drawn(rt,n,g,true);}}
        }
    }
    fn type_text(rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,text:&str){
        let(field,_,_,_,_)=searches::test_state(&rt.state,"q").unwrap();
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(field.as_str())).unwrap();
        let(x,y)=(e.rect[0]+e.rect[2]/2.,e.rect[1]+e.rect[3]/2.);rt.pointer_move(x,y);rt.pointer_down(x,y);rt.pointer_up(x,y);frame(rt,overlay);
        assert!(source::search_test_current_hit(rt,&field,false,0).is_some(),"genuine current Search field Drawn");
        rt.key(KeyEvent{key:Key::Text("a".into()),mods:Mods{cmd:true,ctrl:true,..Default::default()}});
        rt.key(KeyEvent{key:Key::Text(text.into()),mods:Mods::default()});frame(rt,overlay);
    }
    fn model_patch(h:&mut RuneHost,p:&str){
        let p=CString::new(p).unwrap();
        assert_eq!(unsafe{crate::rune_bridge_ribbon_patch_v1(h,c"Ribbon".as_ptr(),p.as_ptr())},OK);
    }
    fn patch(h:&mut RuneHost,rt:&mut rune::Runtime<WindowState>,overlay:&mut popup::PopupOverlay,p:&str){model_patch(h,p);frame(rt,overlay);}

    fn raw(rt:&rune::Runtime<WindowState>)->String{searches::test_state(&rt.state,"q").unwrap().3}
    frame(&mut rt,&mut overlay);assert_eq!(raw(&rt),"seed");
    type_text(&mut rt,&mut overlay,"typed");assert_eq!(raw(&rt),"typed");
    let old_field=searches::test_state(&rt.state,"q").unwrap().0;
    let old_floor=source::search_test_drawn_floor(&rt.state);
    let old=sink.events.borrow().len();assert_eq!(old,1);assert_eq!(sink.events.borrow()[0].0,"ribbon_search_draft");
    patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"other","label":"Updated"}]}"#);
    assert_eq!(raw(&rt),"typed","an unrelated committed revision must not reset actual local input");
    assert_ne!(searches::test_state(&rt.state,"q").unwrap().0,old_field,"new occurrence, not reused old native authority");
    assert!(source::search_test_drawn_floor(&rt.state)>old_floor,"genuine full new frame");
    assert!(source::search_test_current_hit(&rt,&old_field,false,old_floor).is_none());
    assert_eq!(sink.events.borrow().len(),old,"no synthetic local callback on carrying presentation");
    type_text(&mut rt,&mut overlay,"typed again");assert_eq!(raw(&rt),"typed again");assert_eq!(sink.events.borrow().len(),old+1);
    assert!(sink.events.borrow()[old].1["revision"].as_u64().unwrap()>sink.events.borrow()[0].1["revision"].as_u64().unwrap());
    patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"q","search_box":{"text":"owner","value_state":"text"}}]}"#);
    assert_eq!(raw(&rt),"owner","explicit owner value always retires local draft");
    type_text(&mut rt,&mut overlay,"own hide");patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"q","visible":false}]}"#);
    assert!(searches::test_state(&rt.state,"q").is_none());
    patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"q","visible":true}]}"#);assert_eq!(raw(&rt),"owner");
    type_text(&mut rt,&mut overlay,"ancestor hide");patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"g","visible":false}]}"#);
    assert!(searches::test_state(&rt.state,"q").is_none());
    patch(&mut h,&mut rt,&mut overlay,r#"{"controls":[{"id":"g","visible":true}]}"#);assert_eq!(raw(&rt),"owner");
    type_text(&mut rt,&mut overlay,"missed revisions");
    model_patch(&mut h,r#"{"controls":[{"id":"other","label":"A"}]}"#);
    model_patch(&mut h,r#"{"controls":[{"id":"other","label":"B"}]}"#);
    frame(&mut rt,&mut overlay);assert_eq!(raw(&rt),"owner","unobserved revision is not attested unchanged");
    type_text(&mut rt,&mut overlay,"visibility ABA");
    model_patch(&mut h,r#"{"controls":[{"id":"q","visible":false}]}"#);
    model_patch(&mut h,r#"{"controls":[{"id":"q","visible":true}]}"#);
    frame(&mut rt,&mut overlay);assert_eq!(raw(&rt),"owner");
    type_text(&mut rt,&mut overlay,"old route");let new=CString::new(xml("new","NewSubmit")).unwrap();
    assert_eq!(unsafe{crate::rune_bridge_ribbon_load_v1(&mut*h,c"Ribbon".as_ptr(),new.as_ptr())},OK);
    frame(&mut rt,&mut overlay);assert_eq!(raw(&rt),"new");
    assert_eq!(searches::test_state(&rt.state,"q").unwrap().4,SearchValueState::Text);
    assert_eq!(sink.events.borrow().iter().map(|(k,_)|k.as_str()).collect::<Vec<_>>(),vec!["ribbon_search_draft";7]);
    assert!(sink.events.borrow().iter().all(|(_,v)|v.get("source_receipt").is_none()));
    let _=client.ribbon_source_retire_native_exact(native,tag);
}

/// Actual complete mixed mounted Ribbon, real retained DateField/Search controls.
/// Native scope, tags and applied-mask ACK use the existing *test-only* ingress;
/// no Win32 input, OS HRGN or foreign business source is claimed.
#[test]
fn actual_mixed_date_and_search_pending_masks_only_its_owner_and_retires_real_drift(){
    use crate::host::{RibbonSourceNative,RibbonSourceApplied,RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp,WINDOW_TEST_LOCK};
    use crate::gui::{source_input as source,ribbon::{dates,searches}};
    use crate::{UiNode,ribbon::RibbonModel,OK};
    use rune::{Env,El,Cx,Key,KeyEvent,Mods};
    use std::{cell::{Cell,RefCell},ffi::{CStr,CString}};
    #[derive(Default)]
    struct Sink{host:Cell<*const RuneHost>,offers:RefCell<Vec<(RibbonSourceReceipt,serde_json::Value)>>,
        codes:RefCell<Vec<Result<(),Code>>>,local:Cell<usize>}
    extern "C" fn record(u:*mut c_void,_:*const c_char,kind:*const c_char,payload:*const c_char){
        let sink=unsafe{&*u.cast::<Sink>()};
        let kind=unsafe{CStr::from_ptr(kind)}.to_bytes();
        if kind!=b"ribbon_source_offer"{
            if kind==b"ribbon_search_draft"||kind==b"ribbon_search_clear"{sink.local.set(sink.local.get()+1);}
            return;
        }
        let Ok(v)=serde_json::from_slice::<serde_json::Value>(unsafe{CStr::from_ptr(payload)}.to_bytes())else{return};
        let r=&v["source_receipt"];
        let (Some(receiver),Some(serial))=(r["receiver"].as_u64(),r["serial"].as_u64())else{return;};
        let kind=match r["kind"].as_str(){Some("date")=>RibbonSourceKind::Date,Some("search_submit")=>RibbonSourceKind::SearchSubmit,_=>return};
        let receipt=RibbonSourceReceipt{receiver,serial,kind};
        sink.offers.borrow_mut().push((receipt,v));
        let h=unsafe{&*sink.host.get()};
        sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Reserve,false));
        sink.codes.borrow_mut().push(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Posted,false));
    }
    // A test-only actual foreign layout displacement in the view tree, not an
    // injected exposure, owner model patch, or replacement viewport. All other
    // stock real UI construction and common collector remain unchanged.
    thread_local!{static FOREIGN_SHIFT:RefCell<Option<String>>=const{RefCell::new(None)};}
    fn shift(e:&mut El,key:&str)->usize{
        let mut count=0;
        if e.key_ref()==Some(key){
            *e=std::mem::replace(e,rune::el()).offset(8.,0.).offset_motion(rune::Spring::NONE);
            count+=1;
        }
        for c in &mut e.children{count+=shift(c,key);}
        count
    }
    fn paint(s:&WindowState,cx:&mut Cx<WindowState>)->El{
        let mut root=view::view(s,cx);
        FOREIGN_SHIFT.with(|k|if let Some(k)=k.borrow().as_deref(){assert_eq!(shift(&mut root,k),1,"exact real foreign composite");});
        root
    }
    struct ResetShift;
    impl Drop for ResetShift{fn drop(&mut self){FOREIGN_SHIFT.with(|k|*k.borrow_mut()=None);}}
    // Actual full paint result, not Runtime::frame's animation continuation.
    fn frame(rt:&mut rune::Runtime<WindowState>,g:&mut popup::PopupOverlay,force:bool)->bool{
        if force{rt.invalidate();}
        let before=rt.core().semantic_view().drawn_gen();let digest=rt.core().instances_digest_key();
        rt.frame(0.016);
        let drew=rt.core().last_frame_paint_passes()>0&&rt.core().semantic_view().drawn_gen()>before&&rt.core().instances_digest_key().1>digest.1;
        g.after_frame(rt,drew);
        if drew{
            let n=rt.state.ribbon_source_input.current().expect("same actual neutral native scope");
            let geometry=g.source_geometry(rt,true).expect("exact current closed geometry");
            source::after_drawn(rt,n,Some(geometry),true);
        }
        drew
    }
    fn fresh(rt:&mut rune::Runtime<WindowState>,g:&mut popup::PopupOverlay){
        for _ in 0..16{if frame(rt,g,true){return;}}
        panic!("no actual full paint");
    }
    fn edge(rt:&mut rune::Runtime<WindowState>,g:&mut popup::PopupOverlay,n:&mut RibbonSourceNative,tag:&mut u64,text:&str,down:bool,draw:bool){
        let kind=if down{7}else{8};
        if source::meaningful(kind,text){rt.update(|s,tx|{dates::remember_native_focus(s,tx);tx.live_only();});}
        *tag=tag.checked_add(1).unwrap();
        let next=RibbonSourceNative{arrival:if source::meaningful(kind,text){*tag}else{n.arrival},..*n};
        rt.state.client.ribbon_source_native(Some(next),*tag,Some(*n)).unwrap();
        rt.state.ribbon_source_input.native(Some(next));*n=next;
        let _scope=rune_host::input::time::owner_scope(Some(*tag));
        source::input(rt,*tag,kind,[0.,0.],3,0,false,0,text);
        let _=input::calendar_test_key(rt,text,0,down);
        if draw{fresh(rt,g);}
    }
    fn inspect(rt:&rune::Runtime<WindowState>,key:&str,role:&str)->(String,[f32;4],bool){
        let elements=rt.elements();
        let mut matches=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key));
        let e=matches.next().expect("real current keyed source element");assert!(matches.next().is_none());
        assert_eq!(e.role,role);assert!(e.visible[2]>0.&&e.visible[3]>0.);
        assert!(rt.presented(key).is_some_and(|(r,o)|r==e.rect&&o>0.));
        (e.path.clone(),e.visible,!e.disabled&&!e.inert)
    }
    let _guard=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut raster=Vec::new();{let mut e=png::Encoder::new(&mut raster,1,1);e.set_color(png::ColorType::Rgba);e.set_depth(png::BitDepth::Eight);e.write_header().unwrap().write_image_data(&[30,120,210,255]).unwrap();}
    let hex=raster.iter().map(|v|format!("{v:02x}")).collect::<String>();
    let xml=format!(r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H">
        <group id="period" label="Period"><dateField id="first" label="From" width="188" keytip="D" dateLocale="en-GB" dateValue="2024-03-10" allowEmpty="true" sourceOwned="true" onChange="SetFirst"/>
        <dateField id="second" label="To" width="188" keytip="E" dateLocale="en-GB" dateValue="2024-03-12" allowEmpty="true" sourceOwned="true" onChange="SetSecond"/></group>
        <group id="find" label="Search"><searchBox id="q" label="Search" keytip="Q" width="188" valueState="text" text="seed" maxLength="16" onDraft="Draft" onClear="Clear" onSubmit="Submit"><glyph role="submit" label="Find" imagePng="{hex}"/><glyph role="clear" label="Clear" imagePng="{hex}"/></searchBox></group>
        </tab></tabs></ribbon></customUI>"#);
    // Two genuine posted/settled directions, one genuine unrelated Drawn
    // geometry change, one new meaningful input/foreign capture exclusion.
    for mode in 0..4{
        let _reset=ResetShift;let sink=Sink::default();
        let mut h=Box::new(RuneHost::start(Some(record),(&sink as *const Sink as *mut Sink).cast()).unwrap());sink.host.set(&*h);
        let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Neutral","w":960,"h":440,"fmx_layout":true,"children":[{"kind":"ribbon","name":"Ribbon","align":"top","x":0,"y":0,"w":960,"h":142}]}"#).unwrap();
        tree.prepare(&mut Default::default()).unwrap();let model=RibbonModel::parse(&xml).unwrap();
        h.change(move|s|{s.replace_tree(tree);s.install_ribbon("Ribbon",model)}).unwrap();
        let window=h.open_embedded_gui().unwrap();let client=window.client();
        let state=WindowState::from_snapshot(client.clone(),client.snapshot(None).unwrap().unwrap(),None);
        let mut app=rune::AppSpec::without_init("Mixed source fixture",(960.,440.),paint);app.setup=Some(setup);app.poll=Some(poll);
        let mut rt=app.with_state(state).headless_runtime((960.,440.),Env::new(true,1.5));
        rt.set_modifier_keys(true);rt.core_mut().set_tab_visits_controls(true);rt.core_mut().set_preserve_host_focus(true);
        let mut g=popup::PopupOverlay::new(899,1,(1440,660),1.5);g.set_enabled(&mut rt,true);
        let mut tag=input::native_tag_floor();
        let mut native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:899,binding:1,viewport:g.source_viewport().unwrap(),activation:2,arrival:0};
        client.ribbon_source_native(Some(native),tag,None).unwrap();rt.state.ribbon_source_input.native(Some(native));
        for _ in 0..4{frame(&mut rt,&mut g,false);}
        fresh(&mut rt,&mut g);
        let first=dates::calendar_test_state(&rt.state,"first").0;
        let second=dates::calendar_test_state(&rt.state,"second").0;
        let (search,glyph,_,raw,_)=searches::test_state(&rt.state,"q").unwrap();
        assert_eq!(raw,"seed");
        let search_base=format!("{}-host",search.strip_suffix("-text").unwrap());
        let target=if mode==1{&search}else{&first};
        rt.update(|_,tx|{tx.focus(target.clone(),true);});fresh(&mut rt,&mut g);
        assert_eq!(rt.presented_focus_key(),Some(target.as_str()));
        if mode!=1{
            edge(&mut rt,&mut g,&mut native,&mut tag,"ArrowUp",true,true);
            edge(&mut rt,&mut g,&mut native,&mut tag,"ArrowUp",false,true);
            assert_eq!(dates::calendar_test_state(&rt.state,"first").2.as_deref(),Some("2024-03-11"));
        }
        let before=[inspect(&rt,&first,"spinbutton"),inspect(&rt,&second,"spinbutton"),inspect(&rt,&search,"textbox"),inspect(&rt,&glyph,"button")];
        assert!(before.iter().all(|x|x.2),"all genuine mounted sibling anchors initially interactive");
        let geo=g.source_geometry(&rt,true).unwrap();
        h.ribbon_source_applied_ack(RibbonSourceApplied{fence:geo.fence,strip:[0,0,1440,213]},false,None).unwrap().result.unwrap();
        let version=h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.revision)).unwrap();
        edge(&mut rt,&mut g,&mut native,&mut tag,"Enter",true,true);
        // Matching release can never be a new meaningful owner action.
        edge(&mut rt,&mut g,&mut native,&mut tag,"Enter",false,true);
        let (receipt,offer)=sink.offers.borrow().first().expect("one actual mixed offer").clone();
        assert_eq!(receipt.receiver,native.receiver);
        assert_eq!(receipt.kind,if mode==1{RibbonSourceKind::SearchSubmit}else{RibbonSourceKind::Date});
        assert_eq!(*sink.codes.borrow(),vec![Ok(()),Ok(())]);
        if mode==1{assert_eq!(offer["search_text"],"seed");}else{assert_eq!(offer["date_intent"],"typed");assert_eq!(offer["date_value"],"2024-03-11");assert_eq!(offer["previous_date_value"],"2024-03-10");}
        assert_eq!(sink.offers.borrow().len(),1);
        let check_pending=|rt:&rune::Runtime<WindowState>|{
            // Observe the actual drawable interactivity independently from
            // worker permission. Foreign exposures must remain identical.
            for (i,(key,role)) in [(&first,"spinbutton"),(&second,"spinbutton"),(&search,"textbox"),(&glyph,"button")].into_iter().enumerate(){
                let after=inspect(rt,key,role);
                assert_eq!((&after.0,after.1),(&before[i].0,before[i].1));
                assert_eq!(after.2,!(if mode==1{i>=2}else{i==0}),"only exact owning occurrence masked, sibling {i}");
            }
            let current=client.snapshot(None).unwrap().unwrap();
            assert!(current.ribbon_source_pending&&current.ribbon_source_terminal.is_none(),"actual receipt must survive a mixed pending Drawn");
        };
        check_pending(&rt);
        fresh(&mut rt,&mut g);check_pending(&rt);
        assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.revision)).unwrap(),version);
        if mode==0||mode==1{
            // Untagged/ordinary local foreign edit is not admitted while the
            // exact source receipt is pending; no fake native arrival.
            let other=if mode==1{&second}else{&search};
            rt.update(|_,tx|{tx.focus(other.clone(),true);});fresh(&mut rt,&mut g);
            if mode==1{rt.key(KeyEvent{key:Key::Up,mods:Mods::default()});}
            else{rt.key(KeyEvent{key:Key::Text("x".into()),mods:Mods::default()});}
            fresh(&mut rt,&mut g);check_pending(&rt);
            assert_eq!(dates::calendar_test_state(&rt.state,"second").2.as_deref(),Some("2024-03-12"));
            assert_eq!(searches::test_state(&rt.state,"q").unwrap().3,"seed");
            assert_eq!(sink.local.get(),0);assert_eq!(sink.offers.borrow().len(),1);
            assert_eq!(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Consume,true),Ok(()));
            assert_ne!(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Consume,true),Ok(()));
            let controls=if mode==1{serde_json::json!([{"id":"q","search_box":{"text":"accepted","value_state":"text"}}])}
                else{serde_json::json!([{"id":"first","date":{"value":"2024-03-11"}}])};
            let patch=CString::new(serde_json::json!({"generation":offer["generation"],"revision":offer["revision"],"controls":controls}).to_string()).unwrap();
            assert_eq!(unsafe{crate::rune_bridge_ribbon_patch_v1(&mut*h,c"Ribbon".as_ptr(),patch.as_ptr())},OK);
            assert_eq!(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Finish,false),Ok(()));
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.revision)).unwrap(),version+1);
            for _ in 0..4{frame(&mut rt,&mut g,false);}
        }else if mode==2{
            // Actual foreign retained geometry moves with the same source and
            // native identity; exact own-pending allowance must still deny.
            FOREIGN_SHIFT.with(|k|*k.borrow_mut()=Some(search_base.clone()));
            fresh(&mut rt,&mut g);
            let moved=inspect(&rt,&search,"textbox");
            assert_eq!(moved.0,before[2].0);assert_ne!(moved.1,before[2].1);
            let now=client.snapshot(None).unwrap().unwrap();
            assert!(now.ribbon_source_terminal.as_ref().is_some_and(|t|t.receipt==receipt));
            assert_eq!(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Consume,true),Err(STALE));
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.revision)).unwrap(),version);
        }else{
            // Real later meaningful foreign edge retires the original exact
            // pending receipt; stale snapshot cannot capture a new offer on it.
            rt.update(|_,tx|{tx.focus(search.clone(),true);});fresh(&mut rt,&mut g);check_pending(&rt);
            let old=native.arrival;
            edge(&mut rt,&mut g,&mut native,&mut tag,"Enter",true,false);
            assert!(native.arrival>old);assert!(source::test_no_capture(&rt.state));
            let now=client.snapshot(None).unwrap().unwrap();
            assert!(now.ribbon_source_terminal.as_ref().is_some_and(|t|t.receipt==receipt));
            assert_eq!(h.ribbon_source_claim_event(receipt,RibbonSourceOp::Consume,true),Err(STALE));
            edge(&mut rt,&mut g,&mut native,&mut tag,"Enter",false,true);
            assert_eq!(h.run(|s|Ok(s.ribbon_model("Ribbon",true)?.revision)).unwrap(),version);
        }
        assert_eq!(sink.local.get(),0);assert_eq!(sink.offers.borrow().len(),1);
        let _=client.ribbon_source_retire_native_exact(native,tag);
    }
}