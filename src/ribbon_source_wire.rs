// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! One explicit owner claim entry point. Source payload is supplied only by
//! the validated, actual native event, never by this foreign call.
use crate::{call,host_ref,Code,RuneHost,BAD_ARGUMENT};
use crate::host::{NativeMenuFence,RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp,RibbonSourceApplied};
/// Fixed version-1 request. All reserved fields zero. Permission is 1 only
/// for an authorized Consume after weak-source preflight on owner thread.
#[repr(C)]
#[derive(Clone,Copy)]
pub struct RuneRibbonSourceClaimV1{
    pub struct_size:u32,
    pub operation:u32,
    pub kind:u32,
    pub permission:u32,
    pub receiver:u64,
    pub serial:u64,
    pub reserved:u64,
    pub native_session:u64,
    pub native_binding:u64,
    pub native_viewport:u64,
    pub native_frame:u64,
    pub native_popup:u64,
    pub strip_left:u32,
    pub strip_top:u32,
    pub strip_right:u32,
    pub strip_bottom:u32,
}
const _:()=assert!(core::mem::size_of::<RuneRibbonSourceClaimV1>()==96);
const _:()=assert!(core::mem::align_of::<RuneRibbonSourceClaimV1>()==8);
enum Decoded{Claim{receipt:RibbonSourceReceipt,op:RibbonSourceOp,permission:bool},Applied{ack:RibbonSourceApplied,revoke:bool}}
fn decode(r:RuneRibbonSourceClaimV1)->Result<Decoded,Code>{
    if r.struct_size!=96||r.reserved!=0{return Err(BAD_ARGUMENT)}
    let fields=[r.native_session,r.native_binding,r.native_viewport,r.native_frame,r.native_popup];
    let strip=[r.strip_left,r.strip_top,r.strip_right,r.strip_bottom];
    if matches!(r.operation,6|7){
        if r.kind!=0||r.permission!=0||r.receiver!=0||r.serial!=0||fields[..4].contains(&0)||
            strip[0]>=strip[2]||strip[1]>=strip[3]||strip[2]>i32::MAX as u32||strip[3]>i32::MAX as u32{return Err(BAD_ARGUMENT);}
        return Ok(Decoded::Applied{ack:RibbonSourceApplied{fence:NativeMenuFence{session:r.native_session,
            binding:u32::try_from(r.native_binding).map_err(|_|BAD_ARGUMENT)?,viewport:r.native_viewport,
            frame:r.native_frame,popup:r.native_popup},strip},revoke:r.operation==7});
    }
    let op=RibbonSourceOp::from_wire(r.operation).ok_or(BAD_ARGUMENT)?;
    let kind=RibbonSourceKind::from_wire(r.kind).ok_or(BAD_ARGUMENT)?;
    if r.receiver==0||r.serial==0||fields.iter().any(|&x|x!=0)||strip.iter().any(|&x|x!=0)||
        r.permission>1||(op!=RibbonSourceOp::Consume&&r.permission!=0){return Err(BAD_ARGUMENT)}
    Ok(Decoded::Claim{receipt:RibbonSourceReceipt{receiver:r.receiver,serial:r.serial,kind},op,permission:r.permission==1})
}
/// Reserve/Posted only exact synchronous source-offer callback; Consume only
/// later owner turn with current weak source and permission, then Finish
/// exactly once in finally. Cancel drops unmatched business before execution;
/// exact stale requests retire, alien requests never consume. No source work.
/// # Safety
/// Live host; request readable for the validated complete fixed-size record;
/// no concurrent host destruction. Foreign callbacks must not unwind.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_claim_event_v1(host:*mut RuneHost,request:*const RuneRibbonSourceClaimV1)->Code{
    call(||{
        let h=unsafe{host_ref(host)?};
        if request.is_null(){return Err(BAD_ARGUMENT)}
        let size=unsafe{core::ptr::read_unaligned(request.cast::<u32>())};
        if size!=96{return Err(BAD_ARGUMENT)}
        match decode(unsafe{core::ptr::read_unaligned(request)})?{
            Decoded::Claim{receipt,op,permission}=>{
                if receipt.kind==RibbonSourceKind::EditorDraft{
                    crate::owner_editor_wire::claim_editor(h,receipt,op,permission)
                }else{h.ribbon_source_claim_event(receipt,op,permission)}
            },
            Decoded::Applied{ack,revoke}=>{
                #[cfg(any(windows,target_os="linux"))]
                {crate::gui::embedded::ribbon_source_applied(h,ack,revoke)}
                #[cfg(not(any(windows,target_os="linux")))]
                {let _=(ack,revoke);Err(crate::UNSUPPORTED)}
            },
        }
    })
}
#[cfg(test)]
#[path="ribbon_source_wire_tests.rs"]
mod tests;
