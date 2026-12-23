// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! The shipped Linux ABI is x86-64. A Free Pascal caller (or a worker it
//! spawns) can have unmasked FP exceptions. Even finite SVG viewBox inputs
//! produce invalid in unused SIMD division lanes in release builds. Rust and
//! the rasterizer expect ordinary nontrapping, round-to-nearest arithmetic.
//! This guard surrounds only numeric SVG decoding, never a foreign callback.
use std::{arch::asm, marker::PhantomData};

/// 64-bit mode's default-operand-size FNSTENV/FLDENV use the 28-byte
/// legacy x87 environment. MXCSR is separate and includes SSE sticky flags,
/// rounding, exception masks, flush-to-zero and denormals-are-zero.
#[repr(C, align(16))]
pub(crate) struct Scope {
    x87: [u8; 28],
    mxcsr: u32,
    // Restoration must be on the original thread.
    _not_send_sync: PhantomData<*mut ()>,
}

impl Scope {
    #[inline]
    pub(crate) fn enter() -> Self {
        let mut saved = Self { x87: [0; 28], mxcsr: 0, _not_send_sync: PhantomData };
        let x87_nearest: u16 = 0x037f;
        let sse_nearest: u32 = 0x1f80;
        // FNSTENV is the non-waiting form; it saves before masking exceptions.
        // FNCLEX clears only transient status; the original is already saved.
        // The operands live through the asm; no x87/XMM data register is used.
        unsafe {
            asm!(
                "stmxcsr [{mx}]",
                "fnstenv [{env}]",
                "fnclex",
                "fldcw [{cw}]",
                "ldmxcsr [{defmx}]",
                mx = in(reg) &mut saved.mxcsr,
                env = in(reg) saved.x87.as_mut_ptr(),
                cw = in(reg) &x87_nearest,
                defmx = in(reg) &sse_nearest,
                options(nostack, preserves_flags),
            );
        }
        saved
    }
}

impl Drop for Scope {
    #[inline]
    fn drop(&mut self) {
        // Restore without merging the rasterizer's sticky flags into the
        // caller's. Every saved bit came from this very thread and CPU.
        unsafe {
            asm!(
                "fldenv [{env}]",
                "ldmxcsr [{mx}]",
                env = in(reg) self.x87.as_ptr(),
                mx = in(reg) &self.mxcsr,
                options(nostack, preserves_flags),
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ribbon::RibbonModel, RuneHost};

    fn registers() -> (u16, u16, u32) {
        let (mut control, mut status, mut sse) = (0_u16, 0_u16, 0_u32);
        unsafe {
            asm!(
                "fnstcw [{cw}]", "fnstsw [{sw}]", "stmxcsr [{mx}]",
                cw = in(reg) &mut control, sw = in(reg) &mut status, mx = in(reg) &mut sse,
                options(nostack, preserves_flags),
            );
        }
        (control, status, sse)
    }

    #[test]
    fn fifo_svg_patch_restores_worker_fp_state_on_success_and_error() {
        let host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
        host.run(|state| {
            let tree = serde_json::from_str(r#"{"kind":"ribbon","name":"R","w":120,"h":60}"#).unwrap();
            state.replace_tree(tree);
            let xml = "<customUI><ribbon><tabs><tab id='t'><group id='g'><button id='b'/></group></tab></tabs></ribbon></customUI>";
            state.install_ribbon("R", RibbonModel::parse(xml)?)?;
            let _restore_thread = Scope::enter();
            // x87 downward, SSE upward+flush-to-zero+pre-existing masked underflow,
            // invalid/divide-by-zero/overflow traps on both.
            let (cw, mx) = (0x0772_u16, 0xd910_u32);
            unsafe {
                asm!("fldcw [{cw}]", "ldmxcsr [{mx}]", cw = in(reg) &cw, mx = in(reg) &mx,
                     options(nostack, preserves_flags));
            }
            let before = registers();
            assert_eq!(before.0, cw);
            assert_eq!(before.2, mx);
            assert!(state.patch_ribbon("R", r#"{"controls":[{"id":"b","icon":{"kind":"svg","svg":"<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'><path d='M12 1L23 12L12 23L1 12Z'/></svg>"}}]}"#)?);
            assert_eq!(registers(), before);
            assert!(crate::event_graphics::decode_svg("not XML", 48.0, 9_216).is_err());
            assert_eq!(registers(), before);
            {
                let _nested = Scope::enter();
                assert_eq!(registers(), (0x037f, before.1 & !0x80ff, 0x1f80));
            }
            assert_eq!(registers(), before);
            Ok(())
        }).unwrap();
    }
}
