// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::ribbon::RibbonEdit;
use serde_json::Value;

const DOC: &CStr = c"<customUI><ribbon><tabs><tab id='T'><group id='G'><editBox id='E' text='old' onChange='edit'/><button id='B' onAction='go'/><spinBox id='N' min='0' max='7' step='3' value='3' onChange='spin'/></group></tab></tabs></ribbon></customUI>";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Intervention {
    None,
    Disable,
    Hide,
    Reload,
    OpenModal,
}

#[test]
fn editor_fifo_commit_receipt_adjacent_click_no_echo_and_reentrant_fences() {
    struct Sink {
        host: *mut RuneHost,
        mode: Intervention,
        events: Vec<(String, Value, Option<String>, Code)>,
    }
    extern "C" fn on_event(
        data: *mut c_void,
        _: *const c_char,
        kind: *const c_char,
        payload: *const c_char,
    ) {
        let sink = unsafe { &mut *data.cast::<Sink>() };
        let evt: Value = serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes())
            .unwrap_or_default();
        let k = unsafe { CStr::from_ptr(kind) }
            .to_string_lossy()
            .into_owned();
        // Inspect authoritative state *inside* the actual caller-thread callback.
        // No assertions or formatting failures may unwind across the C ABI.
        let visible = unsafe { &*sink.host }
            .run(|s| {
                Ok(s.ribbon_model("MainRibbon", false)?.controls["E"]
                    .text
                    .clone())
            })
            .ok()
            .flatten();
        let code = if k == "ribbon_change" {
            match sink.mode {
                Intervention::None => OK,
                Intervention::Disable => unsafe {
                    rune_bridge_ribbon_patch_v1(
                        sink.host,
                        c"MainRibbon".as_ptr(),
                        c"{\"controls\":[{\"id\":\"B\",\"enabled\":false}]}".as_ptr(),
                    )
                },
                Intervention::Hide => unsafe {
                    rune_bridge_ribbon_patch_v1(
                        sink.host,
                        c"MainRibbon".as_ptr(),
                        c"{\"controls\":[{\"id\":\"G\",\"visible\":false}]}".as_ptr(),
                    )
                },
                Intervention::Reload => unsafe {
                    rune_bridge_ribbon_load_v1(sink.host, c"MainRibbon".as_ptr(), DOC.as_ptr())
                },
                Intervention::OpenModal => unsafe {
                    rune_bridge_set_overlay_open(sink.host, c"Modal".as_ptr(), 1)
                },
            }
        } else {
            OK
        };
        sink.events.push((k, evt, visible, code));
    }
    let _window = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    for mode in [
        Intervention::None,
        Intervention::Disable,
        Intervention::Hide,
        Intervention::Reload,
        Intervention::OpenModal,
    ] {
        let mut sink = Sink {
            host: std::ptr::null_mut(),
            mode,
            events: vec![],
        };
        let mut host = RuneHost::start(Some(on_event), (&mut sink as *mut Sink).cast()).unwrap();
        let p = &mut host as *mut RuneHost;
        sink.host = p;
        assert_eq!(unsafe { rune_bridge_load_tree(p, TREE.as_ptr()) }, OK);
        assert_eq!(
            unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), DOC.as_ptr()) },
            OK
        );
        let scope = host.open_gui().unwrap();
        let gui = scope.client();
        let stamp = gui.snapshot(None).unwrap().unwrap().stamp;
        let first = read(p);
        if mode == Intervention::None {
            let bad_font = c"<customUI><ribbon><tabs><tab id='X'><group id='G'><fontComboBox id='F' width='23'/></group></tab></tabs></ribbon></customUI>";
            assert_eq!(
                unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), bad_font.as_ptr()) },
                OUT_OF_RANGE
            );
            assert_eq!(
                read(p),
                first,
                "rejected font document cannot replace the installed generation"
            );
            assert!(sink.events.is_empty());
        }
        let gen = first["generation"].as_u64().unwrap();
        let rev = first["revision"].as_u64().unwrap();
        // Repeated same field, malformed integer and foreign owner patch emit nothing.
        assert_eq!(
            gui.ribbon_edit(
                stamp,
                "MainRibbon",
                gen,
                rev,
                "E",
                RibbonEdit::Text("old".into())
            ),
            Ok(rev)
        );
        assert!(gui
            .ribbon_edit(stamp, "MainRibbon", gen, rev, "N", RibbonEdit::Number(4))
            .is_err());
        assert_eq!(
            unsafe {
                rune_bridge_ribbon_patch_v1(
                    p,
                    c"MainRibbon".as_ptr(),
                    c"{\"controls\":[{\"id\":\"E\",\"text\":\"old\"}]}".as_ptr(),
                )
            },
            OK
        );
        assert!(sink.events.is_empty());
        assert_eq!(read(p), first);
        let receipt = gui
            .ribbon_edit(
                stamp,
                "MainRibbon",
                gen,
                rev,
                "E",
                RibbonEdit::Text("変更🙂".into()),
            )
            .unwrap();
        assert_eq!(receipt, rev + 1);
        assert_eq!(sink.events.len(), 1);
        assert_eq!(sink.events[0].0, "ribbon_change");
        assert_eq!(sink.events[0].1["text"], "変更🙂");
        assert_eq!(sink.events[0].2.as_deref(), Some("変更🙂"));
        assert_eq!(sink.events[0].3, OK);
        let click = gui.ribbon_activate(stamp, "MainRibbon", gen, receipt, "B", None);
        if mode == Intervention::None {
            assert_eq!(click, Ok(()));
            assert_eq!(sink.events.len(), 2);
            assert_eq!(sink.events[1].0, "ribbon_action");
            let r = gui
                .ribbon_edit(
                    stamp,
                    "MainRibbon",
                    gen,
                    receipt,
                    "N",
                    RibbonEdit::Number(7),
                )
                .unwrap();
            assert_eq!(r, receipt + 1);
            assert_eq!(sink.events[2].1["value"], 7);
            assert_eq!(sink.events[2].1["callback"], "spin");
            assert_eq!(
                unsafe {
                    rune_bridge_ribbon_patch_v1(
                        p,
                        c"MainRibbon".as_ptr(),
                        c"{\"controls\":[{\"id\":\"E\",\"text\":\"author\"}]}".as_ptr(),
                    )
                },
                OK
            );
            assert_eq!(
                gui.ribbon_edit(
                    stamp,
                    "MainRibbon",
                    gen,
                    r,
                    "E",
                    RibbonEdit::Text("expired draft".into())
                ),
                Err(STALE)
            );
            assert_eq!(read(p)["controls"]["E"]["text"], "author");
            assert_eq!(sink.events.len(), 3);
        } else {
            assert_eq!(click, Err(STALE), "{mode:?}");
            assert_eq!(
                sink.events.len(),
                1,
                "a reentrant owner must prevent obsolete action {mode:?}"
            );
        }
    }
}
