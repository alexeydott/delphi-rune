// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn req()->RuneRibbonSourceClaimV1{RuneRibbonSourceClaimV1{struct_size:96,operation:1,kind:1,permission:0,receiver:7,serial:8,reserved:0,native_session:0,native_binding:0,native_viewport:0,native_frame:0,native_popup:0,strip_left:0,strip_top:0,strip_right:0,strip_bottom:0}}
#[test]fn exact_fixed_record_alignment_and_offsets(){
    assert_eq!(core::mem::size_of::<RuneRibbonSourceClaimV1>(),96);
    assert_eq!(core::mem::align_of::<RuneRibbonSourceClaimV1>(),8);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,receiver),16);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,serial),24);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,reserved),32);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,native_session),40);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,native_binding),48);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,native_viewport),56);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,native_frame),64);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,native_popup),72);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,strip_left),80);
    assert_eq!(core::mem::offset_of!(RuneRibbonSourceClaimV1,strip_bottom),92);
}
#[test]fn discriminants_and_permission_closed_domain(){
    for op in 1..=5{for kind in 1..=5{
        let r=RuneRibbonSourceClaimV1{operation:op,kind,..req()};assert!(decode(r).is_ok());
        let p=RuneRibbonSourceClaimV1{permission:1,..r};
        assert_eq!(decode(p).is_ok(),op==3);
    }}
    for bad in [
        RuneRibbonSourceClaimV1{struct_size:95,..req()},RuneRibbonSourceClaimV1{operation:8,..req()},
        RuneRibbonSourceClaimV1{kind:6,..req()},RuneRibbonSourceClaimV1{permission:2,..req()},
        RuneRibbonSourceClaimV1{receiver:0,..req()},RuneRibbonSourceClaimV1{serial:0,..req()},
        RuneRibbonSourceClaimV1{reserved:1,..req()},
    ]{assert!(matches!(decode(bad),Err(BAD_ARGUMENT)));}
}

#[test]fn applied_or_revoked_mask_exact_native_fields_and_strip_only(){
    let good=RuneRibbonSourceClaimV1{operation:6,receiver:0,serial:0,kind:0,native_session:10,native_binding:3,
        native_viewport:2,native_frame:7,native_popup:100,strip_right:320,strip_bottom:90,..req()};
    assert!(matches!(decode(good),Ok(Decoded::Applied{ack:RibbonSourceApplied{
        fence:NativeMenuFence{session:10,binding:3,viewport:2,frame:7,popup:100},strip:[0,0,320,90]},revoke:false})));
    assert!(matches!(decode(RuneRibbonSourceClaimV1{native_popup:0,..good}),Ok(Decoded::Applied{ack:RibbonSourceApplied{
        fence:NativeMenuFence{popup:0,..},..},revoke:false})));
    assert!(matches!(decode(RuneRibbonSourceClaimV1{operation:7,..good}),Ok(Decoded::Applied{revoke:true,..})));
    for bad in [RuneRibbonSourceClaimV1{native_session:0,..good},RuneRibbonSourceClaimV1{native_binding:u64::from(u32::MAX)+1,..good},
        RuneRibbonSourceClaimV1{receiver:1,..good},RuneRibbonSourceClaimV1{serial:1,..good},RuneRibbonSourceClaimV1{kind:1,..good},
        RuneRibbonSourceClaimV1{permission:1,..good},RuneRibbonSourceClaimV1{strip_bottom:0,..good},
        RuneRibbonSourceClaimV1{strip_left:320,..good},RuneRibbonSourceClaimV1{strip_right:i32::MAX as u32+1,..good},
        RuneRibbonSourceClaimV1{native_frame:1,..req()},RuneRibbonSourceClaimV1{strip_right:1,..req()}]
        {assert!(matches!(decode(bad),Err(BAD_ARGUMENT)));}
}

#[cfg(any(windows,target_os="linux"))]
#[test]fn raw_editor_kind5_alien_receipt_cannot_create_source_work(){
    let mut h=Box::new(RuneHost::start(None,std::ptr::null_mut()).unwrap());
    for op in 1..=5 {
        let r=RuneRibbonSourceClaimV1{kind:5,operation:op,..req()};
        assert_eq!(unsafe{rune_bridge_ribbon_claim_event_v1(&mut*h,&r)},crate::STALE);
    }
    let r=RuneRibbonSourceClaimV1{kind:5,operation:3,permission:1,..req()};
    assert_eq!(unsafe{rune_bridge_ribbon_claim_event_v1(&mut*h,&r)},crate::STALE);
    let forged=RuneRibbonSourceClaimV1{native_session:1,..r};
    assert_eq!(unsafe{rune_bridge_ribbon_claim_event_v1(&mut*h,&forged)},BAD_ARGUMENT);
}
