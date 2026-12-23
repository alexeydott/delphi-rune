// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Versioned Ribbon XML control API. The GUI receives immutable snapshots from
//! the host FIFO. Only a genuine accepted user action dispatches a callback.
use crate::{call, host_ref, string, Code, RuneHost, BAD_ARGUMENT, BUFFER_SHORT, HOST_ERROR, OUT_OF_RANGE};
use std::ffi::{c_char, CStr};

// The generic string ABI admits larger control trees; the Ribbon dialect is
// deliberately smaller. Validate byte length before allocating an owned copy.
unsafe fn ribbon_text(p: *const c_char) -> Result<String, Code> {
    if p.is_null() { return Err(BAD_ARGUMENT); }
    let bytes = unsafe { CStr::from_ptr(p) }.to_bytes();
    if bytes.len() > crate::ribbon::MAX_XML_BYTES { return Err(OUT_OF_RANGE); }
    std::str::from_utf8(bytes).map(str::to_owned).map_err(|_| crate::BAD_UTF8)
}

/// Parse a supported Office Ribbon XML document once, validate it, and replace
/// the ribbon model on an existing named `kind: "ribbon"` leaf. Neither the
/// enclosing tree nor other controls' history/identity are replaced. Loading
/// generates a fresh document generation; stale earlier gestures are rejected.
/// No owner callbacks are executed during parsing, import or rendering.
/// # Safety
/// `host` must be live. `target_utf8` and `xml_utf8` must be readable,
/// NUL-terminated UTF-8 strings.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_load_v1(
    host: *mut RuneHost, target_utf8: *const c_char, xml_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let target = unsafe { string(target_utf8)? };
        let xml = unsafe { ribbon_text(xml_utf8)? };
        let model = crate::ribbon::RibbonModel::parse(&xml)?;
        h.change_content(move |state| state.install_ribbon(&target, model))
    })
}

/// Apply a bounded, atomic JSON property batch to a loaded ribbon. Optional
/// expected generation/revision reject a stale read/modify/write. The model
/// performs all validation before publication. Owner patches do not emit
/// action events, including when a dropdown or toggle's state changes.
/// # Safety
/// `host` must be live; both strings must be readable NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_patch_v1(
    host: *mut RuneHost, target_utf8: *const c_char, patch_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let target = unsafe { string(target_utf8)? };
        let patch = unsafe { ribbon_text(patch_utf8)? };
        h.change_if(false, move |state| state.patch_ribbon(&target, &patch))
    })
}

/// Read the immutable ribbon document metadata and resolved control values as
/// UTF-8 JSON. `required` includes the trailing NUL. NULL/0 queries size; on
/// BUFFER_SHORT the buffer is untouched and required is the current length.
/// The snapshot may change between calls, so callers should retry the read.
/// # Safety
/// `host` and `target_utf8` must be valid; `required` must point to a writable
/// aligned u32. Non-null `buffer` must point to capacity writable bytes and
/// must not overlap required or any other input.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_get_v1(
    host: *mut RuneHost, target_utf8: *const c_char,
    buffer: *mut c_char, capacity: u32, required: *mut u32,
) -> Code {
    call(|| {
        if required.is_null() || (buffer.is_null() && capacity != 0) {
            return Err(BAD_ARGUMENT);
        }
        unsafe { *required = 0; }
        let h = unsafe { host_ref(host)? };
        let target = unsafe { string(target_utf8)? };
        let model = h.run(move |state| state.ribbon_model(&target, false))?;
        let state = serde_json::to_string(&*model).map_err(|_| HOST_ERROR)?;
        let needed = u32::try_from(state.len() + 1).map_err(|_| OUT_OF_RANGE)?;
        unsafe { *required = needed; }
        if buffer.is_null() { return Ok(()); }
        if capacity < needed { return Err(BUFFER_SHORT); }
        unsafe {
            std::ptr::copy_nonoverlapping(state.as_ptr(), buffer.cast::<u8>(), state.len());
            *buffer.add(state.len()) = 0;
        }
        Ok(())
    })
}
