// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Host-independent, allocation-free bootstrap for the exact desktop SDK contract.
use crate::{Code, BAD_ARGUMENT, BUFFER_SHORT, OK};

#[path = "sdk_contract_generated.rs"]
mod generated;

/// Copy the canonical 32-byte SDK identity into the caller's output buffer.
///
/// # Safety
/// A non-null pointer with capacity >= 32 must denote at least 32 writable
/// bytes. No other bytes are touched. This function does not create a host,
/// start threads or probe runtime capabilities.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_sdk_contract_v1(digest32: *mut u8, capacity: u32) -> Code {
    if digest32.is_null() {
        return BAD_ARGUMENT;
    }
    let id = &generated::SDK_CONTRACT_SHA256;
    if capacity < id.len() as u32 {
        return BUFFER_SHORT;
    }
    unsafe { std::ptr::copy_nonoverlapping(id.as_ptr(), digest32, id.len()) };
    OK
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hostless_bootstrap_rejects_null_and_short_without_touching_output() {
        for cap in [0, 1, 31, 32, u32::MAX] {
            assert_eq!(unsafe { rune_bridge_sdk_contract_v1(std::ptr::null_mut(), cap) }, BAD_ARGUMENT);
        }
        for cap in 0..32 {
            let mut out = [0xa5; 64];
            assert_eq!(unsafe { rune_bridge_sdk_contract_v1(out.as_mut_ptr(), cap) }, BUFFER_SHORT);
            assert_eq!(out, [0xa5; 64]);
        }
    }

    #[test]
    fn hostless_bootstrap_writes_exactly_the_current_identity_not_a_c_string() {
        for cap in [32, 33, 65] {
            let mut out = [0xa5; 67];
            assert_eq!(unsafe { rune_bridge_sdk_contract_v1(out.as_mut_ptr().add(1), cap) }, OK);
            assert_eq!(&out[1..33], &generated::SDK_CONTRACT_SHA256);
            assert_eq!(out[0], 0xa5);
            assert!(out[33..].iter().all(|&b| b == 0xa5));
        }
    }
}
