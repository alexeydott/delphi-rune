// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use crate::theme::Mode;
use crate::{call, host_ref, Code, RuneHost, BAD_ARGUMENT};
/// Choose the appearance for this host and any of its current/future windows.
/// 0=System, 1=Light, 2=Dark. No tree, render thread or callback is required.
/// # Safety
/// `host` must be a live Rune host, not concurrently destroyed.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_set_theme_v1(host: *mut RuneHost, requested: u32) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        h.set_theme(Mode::from_wire(requested)?);
        Ok(())
    })
}
/// Return one coherent triple. Effective is always Light or Dark. Source 0 =
/// explicit, 1 = native appearance observed, 2 = unavailable (Dark fallback).
/// # Safety
/// The caller supplies three distinct, aligned writable u32 locations, and a live host.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_get_theme_v1(
    host: *mut RuneHost,
    requested: *mut u32,
    effective: *mut u32,
    source: *mut u32,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        if [requested, effective, source]
            .iter()
            .any(|p| p.is_null() || !p.is_aligned())
            || requested == effective
            || requested == source
            || effective == source
        {
            return Err(BAD_ARGUMENT);
        }
        let info = h.theme_info();
        unsafe {
            requested.write(info.requested as u32);
            effective.write(if info.dark { 2 } else { 1 });
            source.write(info.source);
        }
        Ok(())
    })
}
