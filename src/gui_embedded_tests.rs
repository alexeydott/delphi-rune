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
