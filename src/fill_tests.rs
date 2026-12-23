// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;

fn send(h: &Host, batch: &str) -> Code {
    unsafe { rune_bridge_patch_fill(h.0, c(batch).as_ptr()) }
}

#[test]
fn explicit_fill_wire_rejects_bad_inputs_and_stops_at_256() {
    let h = Host::new();
    unsafe {
        assert_eq!(
            rune_bridge_patch_fill(null_mut(), c"[]".as_ptr()),
            BAD_ARGUMENT
        );
        assert_eq!(rune_bridge_patch_fill(h.0, null()), BAD_ARGUMENT);
        assert_eq!(
            rune_bridge_patch_fill(h.0, [255u8, 0].as_ptr().cast()),
            BAD_UTF8
        );
    }
    assert_eq!(send(&h, "[]"), OK);
    let entries = (0..257)
        .map(|i| json!({"name":format!("R{i}"),"fill":"#aaaaaA"}))
        .collect::<Vec<_>>();
    let children = (0..256)
        .map(|i| json!({"name":format!("R{i}"),"kind":"rect"}))
        .collect::<Vec<_>>();
    assert_eq!(
        h.load(&json!({"name":"F","kind":"form","children":children}).to_string()),
        OK
    );
    assert_eq!(
        send(&h, &serde_json::to_string(&entries[..256]).unwrap()),
        OK
    );
    assert_eq!(
        send(&h, &serde_json::to_string(&entries).unwrap()),
        OUT_OF_RANGE
    );
    for s in [
        "#abc",
        "881122",
        "#aabbcc00ff",
        "#aabbcg",
        "#aabbc ",
        "#aabbc\u{100}",
        " #AABBCC",
    ] {
        assert_eq!(
            send(&h, &json!([{"name":"R1","fill":s}]).to_string()),
            INVALID_SCHEMA
        );
    }
    for payload in [
        json!([{"name":"R0","fill":"#000011","unknown":1}]),
        json!([{"name":"","fill":"#000011"}]),
        json!([{"name":"A\u{0}X","fill":"#222233"}]),
        json!([{"name":"R0","fill":"#000011"},{"name":"R0","fill":"#eeeeff"}]),
        json!([{"name":"F","fill":"#000000"}]),
        json!(true),
    ] {
        assert_eq!(send(&h, &payload.to_string()), INVALID_SCHEMA);
    }
    assert_eq!(send(&h, "[]x"), INVALID_SCHEMA);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn fill_batch_is_atomic_paint_only_and_semantically_idempotent() {
    let _serial = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    let scene = json!({"name":"Form","kind":"form","w":24,"h":24,"fill":"#FFFFFF",
      "children":[{"name":"Parent","kind":"rect","x":0,"y":0,"w":20,"h":20,"fill":"#123456",
        "children":[{"name":"Child","kind":"rect","x":4,"y":4,"w":12,"h":12,"fill":"#778899"}]},
        {"name":"InnerLabel","kind":"label","x":22,"w":1,"h":1,"text":"x"}]});
    assert_eq!(h.load(&scene.to_string()), OK);
    let scope = unsafe { host_ref(h.0).unwrap().open_gui().unwrap() };
    let client = scope.client();
    let original = client.snapshot(None).unwrap().unwrap().stamp;
    let apply = |s: Value| send(&h, &s.to_string());
    assert_eq!(
        apply(json!([{"name":"Parent","fill":"#123456FF"},{"name":"Child","fill":"#778899ff"}])),
        OK
    );
    for (name, expected) in [("missing", UNKNOWN_CONTROL), ("InnerLabel", INVALID_SCHEMA)] {
        assert_eq!(
            apply(json!([{"name":"Parent","fill":"#FF0000"},{"name":name,"fill":"#000000"}])),
            expected
        );
    }
    assert!(
        client.snapshot(Some(original)).unwrap().is_none(),
        "error or opaque-case alias published a revision"
    );
    assert_eq!(
        apply(json!([{"name":"Child","fill":"#00FF00ff"},{"name":"Parent","fill":"#FF0000"}])),
        OK
    );
    let snap = client.snapshot(Some(original)).unwrap().unwrap();
    assert_eq!(snap.stamp.epoch, original.epoch);
    assert_eq!(snap.stamp.geometry_revision, original.geometry_revision);
    assert_eq!(snap.tree.children[0].fill.as_deref(), Some("#FF0000"));
    assert_eq!(
        snap.tree.children[0].children[0].fill.as_deref(),
        Some("#00FF00ff")
    );
    let dir = tempfile::tempdir().unwrap();
    let png = dir.path().join("fill.png");
    crate::rune_renderer::render_tree_to_png_file(Some(&snap.tree), 24, 24, png.to_str().unwrap())
        .unwrap();
    let mut dec = png::Decoder::new(fs::File::open(png).unwrap())
        .read_info()
        .unwrap();
    let mut pix = vec![0u8; dec.output_buffer_size()];
    dec.next_frame(&mut pix).unwrap();
    let p = |x: usize, y: usize| &pix[4 * (y * 24 + x)..4 * (y * 24 + x + 1)];
    assert_eq!(p(2, 2), [255, 0, 0, 255]);
    assert_eq!(p(9, 9), [0, 255, 0, 255]);
    assert_eq!(p(22, 21), [255, 255, 255, 255]);
    assert_eq!(
        apply(json!([{"name":"Parent","fill":"#ff0000ff"},{"name":"Child","fill":"#00ff00"}])),
        OK
    );
    assert!(
        client.snapshot(Some(snap.stamp)).unwrap().is_none(),
        "replaying equivalent fill should not wake the GUI"
    );
}
