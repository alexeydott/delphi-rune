// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use std::ffi::{CStr, c_void};

const TREE: &CStr = c"{\"kind\":\"form\",\"name\":\"Root\",\"w\":640,\"h\":320,\"children\":[{\"kind\":\"layout\",\"name\":\"Owner\",\"w\":640,\"h\":240,\"children\":[{\"kind\":\"ribbon\",\"name\":\"MainRibbon\",\"w\":640,\"h\":180}]},{\"kind\":\"edit\",\"name\":\"Editor\",\"y\":250,\"w\":300,\"h\":32,\"text\":\"original\"},{\"kind\":\"button\",\"name\":\"Modal\",\"x\":400,\"y\":250,\"w\":200,\"h\":32,\"text\":\"Modal\",\"overlay\":{\"kind\":\"modal\",\"title\":\"Confirm\"}}]}";
const XML: &CStr = c"<customUI xmlns=\"http://schemas.microsoft.com/office/2009/07/customui\"><ribbon><tabs><tab id=\"home\" label=\"Home\"><group id=\"group\" label=\"Tools\"><button id=\"btn\" label=\"Save\" onAction=\"OnSave\"/><toggleButton id=\"toggle\" label=\"Bold\" onAction=\"OnToggle\"/><dropDown id=\"dd\" label=\"Theme\" onAction=\"OnTheme\"><item id=\"red\" label=\"Red\"/><item id=\"green\" label=\"Green\"/></dropDown></group></tab><tab id=\"other\" label=\"Other\"><group id=\"g2\" label=\"Other\"><button id=\"b2\" label=\"Other\"/></group></tab></tabs></ribbon></customUI>";

fn read(host: *mut RuneHost) -> serde_json::Value {
    let mut needed = 0;
    assert_eq!(unsafe { rune_bridge_ribbon_get_v1(host, c"MainRibbon".as_ptr(), std::ptr::null_mut(), 0, &mut needed) }, OK);
    let mut out = vec![0u8; needed as usize];
    assert_eq!(unsafe { rune_bridge_ribbon_get_v1(host, c"MainRibbon".as_ptr(), out.as_mut_ptr().cast(), needed, &mut needed) }, OK);
    serde_json::from_slice(&out[..needed as usize - 1]).unwrap()
}

#[test]
fn ribbon_abi_import_get_patch_transactions_and_bounds() {
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let p = &mut host as *mut RuneHost;
    assert_eq!(unsafe { rune_bridge_load_tree(p, TREE.as_ptr()) }, OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"Editor".as_ptr(), XML.as_ptr()) }, UNKNOWN_CONTROL);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
    let first = read(p);
    let huge = std::ffi::CString::new(vec![b'x'; crate::ribbon::MAX_XML_BYTES + 1]).unwrap();
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), huge.as_ptr()) }, OUT_OF_RANGE);
    assert_eq!(unsafe { rune_bridge_ribbon_patch_v1(p, c"MainRibbon".as_ptr(), huge.as_ptr()) }, OUT_OF_RANGE);
    assert_eq!(read(p), first);
    let generation = first["generation"].as_u64().unwrap();
    assert_eq!(first["controls"]["btn"]["label"], "Save");
    assert_eq!(first["controls"]["dd"]["items"][0]["id"], "red");
    let invalid = c"{\"controls\":[{\"id\":\"btn\",\"label\":\"changed\"},{\"id\":\"not-found\",\"visible\":false}]}";
    assert_ne!(unsafe { rune_bridge_ribbon_patch_v1(p, c"MainRibbon".as_ptr(), invalid.as_ptr()) }, OK);
    assert_eq!(read(p), first, "a rejected batch cannot partially change labels");
    assert_ne!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), c"<customUI><ribbon>".as_ptr()) }, OK);
    assert_eq!(read(p), first, "invalid import leaves current ribbon intact");
    let patch = c"{\"controls\":[{\"id\":\"btn\",\"label\":\"Save 保存 🌍\"},{\"id\":\"toggle\",\"pressed\":true},{\"id\":\"dd\",\"items\":[{\"id\":\"blue\",\"label\":\"Blue\"}],\"selected_id\":\"blue\"}]}";
    assert_eq!(unsafe { rune_bridge_ribbon_patch_v1(p, c"MainRibbon".as_ptr(), patch.as_ptr()) }, OK);
    let updated = read(p);
    assert_eq!(updated["generation"], generation);
    assert_eq!(updated["controls"]["btn"]["label"], "Save 保存 🌍");
    assert_eq!(updated["controls"]["toggle"]["pressed"], true);
    assert_eq!(updated["controls"]["dd"]["selected_index"], 0);
    assert_eq!(unsafe { rune_bridge_ribbon_patch_v1(p, c"MainRibbon".as_ptr(), patch.as_ptr()) }, OK);
    assert_eq!(read(p), updated, "identical owner patch is idempotent");
    let mut needed = 123;
    let mut short = [0x71u8; 3];
    assert_eq!(unsafe { rune_bridge_ribbon_get_v1(p, c"MainRibbon".as_ptr(), short.as_mut_ptr().cast(), 3, &mut needed) }, BUFFER_SHORT);
    assert!(needed > 3); assert_eq!(short, [0x71; 3]);
    assert_eq!(unsafe { rune_bridge_ribbon_get_v1(p, c"MainRibbon".as_ptr(), std::ptr::null_mut(), 1, &mut needed) }, BAD_ARGUMENT);
    assert_eq!(unsafe { rune_bridge_load_tree(p, TREE.as_ptr()) }, OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
    assert!(read(p)["generation"].as_u64().unwrap() > generation);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn ribbon_user_action_fifo_reentrancy_stale_and_hidden_fences() {
    struct Sink { host: *mut RuneHost, events: Vec<(String, serde_json::Value, Code)> }
    extern "C" fn record(data:*mut c_void, name:*const c_char, kind:*const c_char, payload:*const c_char) {
        let sink = unsafe { &mut *data.cast::<Sink>() };
        let kind = unsafe { CStr::from_ptr(kind) }.to_string_lossy().into_owned();
        let target = unsafe { CStr::from_ptr(name) }.to_string_lossy().into_owned();
        let value: serde_json::Value = serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes()).unwrap_or_default();
        // Synchronous Delphi handlers may submit a new owner patch immediately.
        // The worker has committed the toggle before this callback is dispatched.
        let result = if target == "MainRibbon" && value["pressed"] == true {
            unsafe { rune_bridge_ribbon_patch_v1(sink.host, c"MainRibbon".as_ptr(), c"{\"controls\":[{\"id\":\"btn\",\"label\":\"Applied in callback\"}]}".as_ptr()) }
        } else { HOST_ERROR };
        sink.events.push((kind, value, result));
    }
    let _window = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut sink = Sink { host: std::ptr::null_mut(), events: Vec::new() };
    let mut host = RuneHost::start(Some(record), (&mut sink as *mut Sink).cast()).unwrap();
    let p = &mut host as *mut RuneHost;
    sink.host = p;
    assert_eq!(unsafe { rune_bridge_load_tree(p, TREE.as_ptr()) }, OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
    assert!(sink.events.is_empty());
    let scope = host.open_gui().unwrap(); let client = scope.client();
    let stamp = client.snapshot(None).unwrap().unwrap().stamp;
    let initial = read(p);
    let gen = initial["generation"].as_u64().unwrap();
    let rev = initial["revision"].as_u64().unwrap();
    assert_eq!(unsafe { rune_bridge_set_overlay_open(p, c"Modal".as_ptr(), 1) }, OK);
    assert_eq!(client.ribbon_activate(stamp, "MainRibbon", gen, rev, "toggle", None), Err(STALE));
    assert!(sink.events.is_empty(), "modal opened after the original frame must block its gesture");
    assert_eq!(unsafe { rune_bridge_set_overlay_open(p, c"Modal".as_ptr(), 0) }, OK);
    let stamp = client.snapshot(None).unwrap().unwrap().stamp;
    assert_eq!(client.ribbon_activate(stamp, "MainRibbon", gen, rev, "toggle", None), Ok(()));
    assert_eq!(sink.events.len(), 1);
    assert_eq!(sink.events[0].0, "ribbon_action");
    assert_eq!(sink.events[0].1["id"], "toggle");
    assert_eq!(sink.events[0].2, OK);
    let after = read(p);
    assert_eq!(after["controls"]["toggle"]["pressed"], true);
    assert_eq!(after["controls"]["btn"]["label"], "Applied in callback");
    assert_eq!(client.ribbon_activate(stamp, "MainRibbon", gen, rev, "toggle", None), Err(STALE));
    assert_eq!(sink.events.len(), 1);
    assert_eq!(unsafe { rune_bridge_set_enabled(p, c"Owner".as_ptr(), 0) }, OK);
    let current = read(p)["revision"].as_u64().unwrap();
    assert_eq!(client.ribbon_activate(stamp, "MainRibbon", gen, current, "toggle", None), Err(UNKNOWN_CONTROL));
    assert_eq!(sink.events.len(), 1);
    assert_eq!(unsafe { rune_bridge_set_enabled(p, c"Owner".as_ptr(), 1) }, OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
    assert_eq!(client.ribbon_activate(stamp, "MainRibbon", gen, current, "toggle", None), Err(STALE));
    assert_eq!(sink.events.len(), 1);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn ribbon_public_png_render_reflects_owner_patch_without_touching_sibling() {
    let mut host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let p = &mut host as *mut RuneHost;
    assert_eq!(unsafe { rune_bridge_load_tree(p, TREE.as_ptr()) }, OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
    let dir = tempfile::tempdir().unwrap();
    let render = |name: &str| {
        let file = dir.path().join(name);
        let path = std::ffi::CString::new(file.to_str().unwrap()).unwrap();
        assert_eq!(unsafe { rune_bridge_render_headless_png(p, 640, 320, path.as_ptr()) }, OK);
        let mut reader = png::Decoder::new(std::fs::File::open(file).unwrap()).read_info().unwrap();
        let mut data = vec![0; reader.output_buffer_size()];
        let frame = reader.next_frame(&mut data).unwrap();
        assert_eq!((frame.width, frame.height, frame.color_type), (640, 320, png::ColorType::Rgba));
        data.truncate(frame.buffer_size()); data
    };
    let before = render("ribbon-before.png");
    assert_eq!(unsafe { rune_bridge_ribbon_patch_v1(p, c"MainRibbon".as_ptr(), c"{\"controls\":[{\"id\":\"toggle\",\"pressed\":true}]}".as_ptr()) }, OK);
    let after = render("ribbon-after.png");
    let changed = before.chunks_exact(4).zip(after.chunks_exact(4)).enumerate()
        .filter_map(|(i, (a,b))| (a!=b).then_some(i/640)).collect::<Vec<_>>();
    assert!(changed.len() > 100, "owner update must change rendered ribbon pixels");
    assert!(changed.iter().all(|&y| y < 180), "ribbon update must preserve the neighboring editor and modal button");
}


#[cfg(any(windows, target_os = "linux"))]
#[test]
fn slider_fifo_phases_and_inert_links_preserve_owner_authority() {
    type Record = (String, serde_json::Value, Option<i32>);
    struct Sink { host: *mut RuneHost, events: Vec<Record> }
    extern "C" fn record(data: *mut c_void, _: *const c_char, kind: *const c_char, payload: *const c_char) {
        // Read state synchronously inside the real foreign callback, never panic across C.
        let sink = unsafe { &mut *data.cast::<Sink>() };
        let evt = serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes()).unwrap_or_default();
        let k = unsafe { CStr::from_ptr(kind) }.to_string_lossy().into_owned();
        let host = unsafe { &*sink.host };
        let value = host.run(|s| Ok(s.ribbon_model("MainRibbon", false)?.controls.get("s").and_then(|c| c.value))).ok().flatten();
        sink.events.push((k, evt, value));
    }
    const VALUES: &CStr = c"<customUI><ribbon><tabs><tab id='T'><group id='G'><label id='l'/><slider id='s' min='0' max='11' step='4' onPreview='Preview' onAction='Commit'/><progress id='p' indeterminate='true'/><hyperlink id='h' href='notepad' onAction='Link'/></group></tab></tabs></ribbon></customUI>";
    let _win = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut sink = Sink { host: std::ptr::null_mut(), events: vec![] };
    let mut host = RuneHost::start(Some(record), (&mut sink as *mut Sink).cast()).unwrap();
    let p=&mut host as *mut RuneHost;
    sink.host=p;
    assert_eq!(unsafe { rune_bridge_load_tree(p,TREE.as_ptr()) },OK);
    assert_eq!(unsafe { rune_bridge_ribbon_load_v1(p,c"MainRibbon".as_ptr(),VALUES.as_ptr()) },OK);
    let scope=host.open_gui().unwrap(); let client=scope.client();
    let stamp=client.snapshot(None).unwrap().unwrap().stamp;
    let initial=read(p);
    let g=initial["generation"].as_u64().unwrap(); let r=initial["revision"].as_u64().unwrap();
    assert_eq!(client.ribbon_slider(stamp,"MainRibbon",g,r,"s",7,false),Ok(()));
    assert_eq!(sink.events.len(),1); assert_eq!(sink.events[0].0,"ribbon_preview");
    assert_eq!(sink.events[0].1["value"],8); assert_eq!(sink.events[0].2,Some(0));
    assert_eq!(read(p),initial);
    assert_eq!(client.ribbon_slider(stamp,"MainRibbon",g,r,"s",7,true),Ok(()));
    assert_eq!(sink.events.len(),2); assert_eq!(sink.events[1].0,"ribbon_change");
    assert_eq!(sink.events[1].1["revision"],r+1); assert_eq!(sink.events[1].2,Some(8));
    assert_eq!(client.ribbon_slider(stamp,"MainRibbon",g,r,"s",0,false),Err(STALE));
    assert_eq!(client.ribbon_slider(stamp,"MainRibbon",g,r+1,"s",7,true),Ok(()));
    assert_eq!(sink.events.len(),2);
    assert_eq!(client.ribbon_activate(stamp,"MainRibbon",g,r+1,"h",None),Ok(()));
    assert_eq!((sink.events[2].0.as_str(),sink.events[2].1["href"].as_str()),("ribbon_action",Some("notepad")));
    for passive in ["p","l"] { assert!(client.ribbon_activate(stamp,"MainRibbon",g,r+1,passive,None).is_err()); }
    assert_eq!(unsafe { rune_bridge_ribbon_patch_v1(p,c"MainRibbon".as_ptr(),c"{\"controls\":[{\"id\":\"s\",\"value\":11,\"visible\":false}]}".as_ptr()) },OK);
    assert_eq!(client.ribbon_slider(stamp,"MainRibbon",g,r+2,"s",0,true),Err(STALE));
    assert_eq!(sink.events.len(),3);
}

#[cfg(any(windows, target_os = "linux"))]
#[path = "ribbon_editors_fifo_tests.rs"]
mod editor_fifo;

#[cfg(any(windows, target_os = "linux"))]
#[path = "ribbon_surface_fifo_tests.rs"]
mod surface_fifo;

#[test]
fn ribbon_receipt_generations_survive_host_destruction_and_reimport() {
    use serde_json::{json, Value};
    let open = || {
        let mut h = RuneHost::start(None, std::ptr::null_mut()).unwrap();
        assert_eq!(unsafe { rune_bridge_load_tree(&mut h, TREE.as_ptr()) }, OK);
        assert_eq!(unsafe { rune_bridge_ribbon_load_v1(&mut h, c"MainRibbon".as_ptr(), XML.as_ptr()) }, OK);
        h
    };
    let write = |h: &mut RuneHost, token: &Value, label: &str| {
        let patch = CString::new(json!({"generation":token["generation"],"revision":token["revision"],
            "controls":[{"id":"btn","label":label}]}).to_string()).unwrap();
        unsafe { rune_bridge_ribbon_patch_v1(h, c"MainRibbon".as_ptr(), patch.as_ptr()) }
    };
    let mut a = open();
    let saved = read(&mut a);
    let mut b = open();
    let b_before = read(&mut b);
    assert_eq!(saved["revision"], b_before["revision"]);
    assert_eq!(write(&mut b, &saved, "A"), STALE);
    assert_eq!(read(&mut b), b_before);
    drop(a);
    let mut next = open();
    let fresh = read(&mut next);
    assert!(fresh["generation"].as_u64() > b_before["generation"].as_u64());
    assert_eq!(fresh["revision"], saved["revision"]);
    assert_eq!(write(&mut next, &saved, "late A"), STALE);
    assert_ne!(unsafe { rune_bridge_ribbon_load_v1(&mut next, c"MainRibbon".as_ptr(), c"<bad/>".as_ptr()) }, OK);
    assert_eq!(read(&mut next), fresh);
    assert_eq!(write(&mut next, &fresh, "C saved"), OK);
    assert_eq!(read(&mut next)["controls"]["btn"]["label"], "C saved");
    assert_eq!(read(&mut b), b_before);
}
