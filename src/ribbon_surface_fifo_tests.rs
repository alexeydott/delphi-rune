// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Public owner API against real host FIFO and internal, revision-checked GUI input.
use super::*;
use crate::ribbon::{ChromeAction as A, CompoundChoice as C, CompoundPhase as P, RibbonEdit};
fn xm() -> std::ffi::CString {
    std::ffi::CString::new(crate::ribbon::wave3_tests::XML).unwrap()
}
#[test]
fn no_callback_native_editor_palette_and_chrome_publish_real_revision() {
    let _window = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let ptr = &mut host as *mut RuneHost;
    assert_eq!(unsafe { rune_bridge_load_tree(ptr, TREE.as_ptr()) }, OK);
    assert_eq!(
        unsafe { rune_bridge_ribbon_load_v1(ptr, c"MainRibbon".as_ptr(), xm().as_ptr()) },
        OK
    );
    let s = read(ptr);
    let gen = s["generation"].as_u64().unwrap();
    let rev = s["revision"].as_u64().unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let stamp = client.snapshot(None).unwrap().unwrap().stamp;
    let r = client
        .ribbon_edit(
            stamp,
            "MainRibbon",
            gen,
            rev,
            "name",
            RibbonEdit::Text("Draft✓".into()),
        )
        .unwrap();
    assert_eq!(r, rev + 1);
    assert_eq!(read(ptr)["controls"]["name"]["text"], "Draft✓");
    let r2 = client
        .ribbon_chrome(
            stamp,
            "MainRibbon",
            gen,
            r,
            A::QatInvoke {
                item_id: "pinPrint".into(),
            },
        )
        .unwrap();
    assert_eq!(r2, r + 1);
    assert_eq!(read(ptr)["controls"]["print"]["pressed"], true);
    let r3 = client
        .ribbon_compound(
            stamp,
            "MainRibbon",
            gen,
            r2,
            "pen",
            C::Item("red".into()),
            P::Commit,
        )
        .unwrap();
    assert_eq!(r3, r2 + 1);
    assert_eq!(
        read(ptr)["controls"]["pen"]["collection"]["selected_id"],
        "red"
    );
    assert_eq!(
        client.ribbon_chrome(stamp, "MainRibbon", gen, r2, A::BackstageOpen(true)),
        Err(STALE)
    );
    let r4 = client
        .ribbon_chrome(stamp, "MainRibbon", gen, r3, A::BackstageOpen(true))
        .unwrap();
    assert_eq!(r4, r3 + 1);
    assert_eq!(read(ptr)["backstage"]["open"], true);
    assert_eq!(
        client.ribbon_compound(
            stamp,
            "MainRibbon",
            gen,
            r4,
            "pen",
            C::Item("blue".into()),
            P::Commit
        ),
        Err(STALE)
    );
}
#[test]
fn reentrant_delphi_owner_patch_invalidates_preview_then_import_and_overlay_fence_actions() {
    struct Sink {
        p: *mut RuneHost,
        events: Vec<(String, serde_json::Value, Code)>,
    }
    extern "C" fn record(
        data: *mut c_void,
        _target: *const c_char,
        kind: *const c_char,
        body: *const c_char,
    ) {
        let s = unsafe { &mut *data.cast::<Sink>() };
        let k = unsafe { CStr::from_ptr(kind) }
            .to_string_lossy()
            .into_owned();
        let v: serde_json::Value =
            serde_json::from_slice(unsafe { CStr::from_ptr(body) }.to_bytes()).unwrap_or_default();
        let result = if k == "ribbon_preview" {
            unsafe {
                rune_bridge_ribbon_patch_v1(
                    s.p,
                    c"MainRibbon".as_ptr(),
                    c"{\"controls\":[{\"id\":\"pen\",\"enabled\":false}]}".as_ptr(),
                )
            }
        } else if v["source"] == "qat" {
            unsafe { rune_bridge_ribbon_load_v1(s.p, c"MainRibbon".as_ptr(), xm().as_ptr()) }
        } else {
            OK
        };
        s.events.push((k, v, result));
    }
    let _window = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut sink = Sink {
        p: std::ptr::null_mut(),
        events: vec![],
    };
    let mut h = RuneHost::start(Some(record), (&mut sink as *mut Sink).cast()).unwrap();
    let ptr = &mut h as *mut RuneHost;
    sink.p = ptr;
    assert_eq!(unsafe { rune_bridge_load_tree(ptr, TREE.as_ptr()) }, OK);
    assert_eq!(
        unsafe { rune_bridge_ribbon_load_v1(ptr, c"MainRibbon".as_ptr(), xm().as_ptr()) },
        OK
    );
    let scope = h.open_gui().unwrap();
    let client = scope.client();
    let stamp = client.snapshot(None).unwrap().unwrap().stamp;
    let s = read(ptr);
    let gen = s["generation"].as_u64().unwrap();
    let rev = s["revision"].as_u64().unwrap();
    assert!(sink.events.is_empty());
    assert_eq!(
        client.ribbon_compound(
            stamp,
            "MainRibbon",
            gen,
            rev,
            "pen",
            C::Item("red".into()),
            P::Preview
        ),
        Ok(rev)
    );
    assert_eq!(sink.events.len(), 1);
    assert_eq!(sink.events[0].0, "ribbon_preview");
    assert_eq!(sink.events[0].1["phase"], "preview");
    assert_eq!(sink.events[0].2, OK);
    assert_eq!(
        client.ribbon_compound(
            stamp,
            "MainRibbon",
            gen,
            rev,
            "pen",
            C::Item("red".into()),
            P::Commit
        ),
        Err(STALE)
    );
    assert_eq!(
        client.ribbon_compound(
            stamp,
            "MainRibbon",
            gen,
            rev + 1,
            "pen",
            C::Item("red".into()),
            P::Commit
        ),
        Err(STALE)
    );
    assert_eq!(
        read(ptr)["controls"]["pen"]["collection"]["color"],
        "#AA00FF"
    );
    assert_eq!(sink.events.len(), 1);
    assert_eq!(
        client.ribbon_chrome(
            stamp,
            "MainRibbon",
            gen,
            rev + 1,
            A::QatInvoke {
                item_id: "pinPrint".into()
            }
        ),
        Ok(rev + 2)
    );
    let s = read(ptr);
    let newer = s["generation"].as_u64().unwrap();
    let nr = s["revision"].as_u64().unwrap();
    assert!(newer > gen);
    assert_eq!(sink.events.len(), 2);
    assert_eq!(sink.events[1].1["id"], "print");
    assert_eq!(sink.events[1].1["source"], "qat");
    assert_eq!(s["controls"]["print"]["pressed"], false); // reimport, not an echo
    assert_eq!(
        client.ribbon_chrome(stamp, "MainRibbon", gen, rev + 2, A::BackstageOpen(true)),
        Err(STALE)
    );
    assert_eq!(
        unsafe { rune_bridge_set_overlay_open(ptr, c"Modal".as_ptr(), 1) },
        OK
    );
    assert_eq!(
        client.ribbon_chrome(stamp, "MainRibbon", newer, nr, A::BackstageOpen(true)),
        Err(STALE)
    );
    assert_eq!(sink.events.len(), 2);
}
