// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Ownership receipts: no failed precondition consumes the caller's handle.
use super::*;
use std::cell::Cell;
use std::ptr::null_mut;

const F: *const c_char = c"{\"name\":\"F\",\"kind\":\"form\"}".as_ptr();

#[test]
fn nil_and_accepted_destruction_have_unambiguous_ownership() {
    assert_eq!(unsafe { rune_host_destroy(null_mut()) }, OK);
    let h = rune_host_create(None, null_mut());
    assert!(!h.is_null());
    assert_eq!(unsafe { rune_host_destroy(h) }, OK);
    // Deliberately never call destroy(h) a second time; that is invalid even to test.
}

struct Two {
    source: Cell<*mut RuneHost>,
    other: *mut RuneHost,
    result: Cell<[Code; 3]>,
}
extern "C" fn try_both(p: *mut c_void, _: *const c_char, _: *const c_char, _: *const c_char) {
    let p = unsafe { &*p.cast::<Two>() };
    // Assert after exiting this C callback rather than unwinding across its ABI.
    p.result.set(unsafe {
        [rune_host_destroy(null_mut()), rune_host_destroy(p.source.get()), rune_host_destroy(p.other)]
    });
}

#[test]
fn actual_event_blocks_both_hosts_and_keeps_them_usable_after_return() {
    let other = rune_host_create(None, null_mut());
    assert!(!other.is_null());
    let mut owner = Two { source: Cell::new(null_mut()), other, result: Cell::new([1; 3]) };
    let h = rune_host_create(Some(try_both), (&raw mut owner).cast());
    assert!(!h.is_null());
    owner.source.set(h);
    let event = unsafe { rune_bridge_emit_test_event(h, c"test".as_ptr(), c"press".as_ptr(), c"{}".as_ptr()) };
    assert_eq!(event, OK);
    assert_eq!(owner.result.get(), [OK, BUSY, BUSY]);
    for host in [h, other] {
        assert_eq!(unsafe { rune_bridge_load_tree(host, F) }, OK);
        assert_eq!(unsafe { rune_host_destroy(host) }, OK);
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn standalone_and_retained_embedded_scope_block_target_only() {
    let _serial=host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    for standalone in [true,false] {
        let h=rune_host_create(None,null_mut());
        assert!(!h.is_null());
        assert_eq!(unsafe{rune_bridge_load_tree(h,F)},OK);
        let lease=if standalone { unsafe{&*h}.open_gui() } else { unsafe{&*h}.open_embedded_gui() }.unwrap();
        assert_eq!(unsafe{rune_host_destroy(h)},BUSY);
        let other=rune_host_create(None,null_mut());
        assert!(!other.is_null());
        assert_eq!(unsafe{rune_host_destroy(other)},OK);
        drop(lease);
        assert_eq!(unsafe{rune_bridge_load_tree(h,F)},OK);
        assert_eq!(unsafe{rune_host_destroy(h)},OK);
    }
}

#[cfg(panic = "unwind")]
#[test]
fn a_drop_unwind_cannot_create_a_retryable_after_consumption_result() {
    struct BadDrop<'a>(&'a Cell<u32>);
    impl Drop for BadDrop<'_> {
        fn drop(&mut self) {
            self.0.set(self.0.get() + 1);
            panic!("simulated teardown failure after taking ownership");
        }
    }
    let drops=Cell::new(0);
    assert_eq!(consume_host(Box::new(BadDrop(&drops))), OK);
    assert_eq!(drops.get(),1);
}
