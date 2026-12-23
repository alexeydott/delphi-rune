// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use std::ptr::null;
fn layout(h: &Host, s: &str) -> Code {
    unsafe { rune_bridge_patch_layout_v1(h.0, c(s).as_ptr()) }
}

#[test]
fn layout_wire_rejects_bad_fields_and_never_partially_applies() {
    let h = Host::new();
    assert_eq!(layout(&h, "[]"), OK);
    assert_eq!(layout(&h, r#"[{"name":"F","x":0}]"#), UNKNOWN_CONTROL);
    unsafe {
        assert_eq!(
            rune_bridge_patch_layout_v1(null_mut(), c"[]".as_ptr()),
            BAD_ARGUMENT
        );
        assert_eq!(rune_bridge_patch_layout_v1(h.0, null()), BAD_ARGUMENT);
        assert_eq!(
            rune_bridge_patch_layout_v1(h.0, [0xffu8, 0].as_ptr().cast()),
            BAD_UTF8
        );
    }
    assert_eq!(h.load(r#"{"name":"F","kind":"form","children":[{"name":"L","kind":"label","text":"old"},{"name":"E","kind":"edit","text":"draft"}]}"#), OK);
    let unchanged = || {
        unsafe { host_ref(h.0) }
            .unwrap()
            .run(|s| Ok(s.node("L", false)?.display_text().to_owned()))
            .unwrap()
    };
    for tail in [
        r#"{"name":"l","text":"alias"}"#,
        r#"{"name":"E","text":"not an edit patch"}"#,
        r#"{"name":"E","w":-1}"#,
        r#"{"name":"E","h":1048577}"#,
        r#"{"name":"E","x":-1048577}"#,
        r#"{"name":"E","font_size":0}"#,
        r#"{"name":"E","font_size":257}"#,
        r#"{"name":"E","x":null}"#,
        r#"{"name":"E","x":1,"x":2}"#,
        r#"{"name":"E","text":null}"#,
        r#"{"name":"E","typo":1}"#,
        r#"{"name":"E"}"#,
        r#"{"name":"\u0000","x":1}"#,
        r#"{"name":"  ","x":1}"#,
    ] {
        assert_eq!(
            layout(&h, &format!(r#"[{{"name":"L","text":"changed"}},{tail}]"#)),
            INVALID_SCHEMA,
            "{tail}"
        );
        assert_eq!(unchanged(), "old");
    }
    assert_eq!(
        layout(
            &h,
            r#"[{"name":"L","text":"new"},{"name":"Missing","x":1}]"#
        ),
        UNKNOWN_CONTROL
    );
    assert_eq!(
        layout(&h, r#"[{"name":"l","text":"wrong case"}]"#),
        UNKNOWN_CONTROL
    );
    assert_eq!(
        layout(&h, r#"[{"name":"L","text":"\u0000x"}]"#),
        INVALID_SCHEMA
    );
    for malformed in [
        "null",
        "{}",
        "[]x",
        "[1]",
        "[",
        "[{\"name\":\"L\",\"x\":1e3000}]",
    ] {
        assert_eq!(layout(&h, malformed), INVALID_SCHEMA);
    }
    assert_eq!(unchanged(), "old");
    assert_eq!(h.read("E")["text"], "draft");
}

#[test]
fn layout_wire_bounds_entry_count_before_looking_up_any_target() {
    let h = Host::new();
    let mut batch = String::from("[");
    use std::fmt::Write as _;
    for i in 0..32768 {
        if i != 0 {
            batch.push(',');
        }
        write!(batch, r#"{{"name":"L{i}","x":0}}"#).unwrap();
    }
    batch.push(']');
    assert_eq!(
        layout(&h, &batch),
        UNKNOWN_CONTROL,
        "at the limit, lookup must run"
    );
    batch.pop();
    batch.push_str(r#",{"name":"TooMany","x":0}]"#);
    assert_eq!(
        layout(&h, &batch),
        OUT_OF_RANGE,
        "before the host/model is touched"
    );
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn layout_batch_publishes_one_geometry_revision_without_replacing_controls_or_transport() {
    let _guard = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Host::new();
    let tree = json!({"name":"F","kind":"form","w":300,"h":200,"children":[
        {"name":"Parent","kind":"layout","visible":false,"children":[
            {"name":"L","kind":"label","x":8,"text":"old","font_size":14},
            {"name":"Anim","kind":"rect","event_graphics":{"opacity_motion":[1.0,0.2]}}]},
        {"name":"Scroll","kind":"scroll","scroll_y":35,"children":[{"name":"E","kind":"edit","text":"draft"}]}
    ]});
    assert_eq!(h.load(&tree.to_string()), OK);
    let raw = unsafe { host_ref(h.0) }.unwrap();
    let scope = raw.open_gui().unwrap();
    let client = scope.client();
    let ptr = std::ptr::null_mut();
    unsafe {
        assert_eq!(
            rune_bridge_animation_v1(h.0, c"Anim".as_ptr(), crate::animation::SEEK, 0.625, 0, ptr),
            OK
        );
    }
    let initial = client.snapshot(None).unwrap().unwrap().stamp;
    let edit = h.read("E");
    for batch in [
        r#"[]"#,
        r#"[{"name":"L","text":"old","font_size":14,"x":8}]"#,
    ] {
        assert_eq!(layout(&h, batch), OK);
        assert!(client.snapshot(Some(initial)).unwrap().is_none());
    }
    let patch = r#"[{"name":"Parent","w":120,"h":100},{"name":"L","x":-4,"y":11,"font_size":255,"text":"1.1 1.2"},{"name":"Anim","x":13},{"name":"E","w":77}]"#;
    assert_eq!(layout(&h, patch), OK);
    let snap = client.snapshot(Some(initial)).unwrap().unwrap();
    assert_eq!(snap.stamp.epoch, initial.epoch);
    assert_eq!(snap.stamp.geometry_revision, initial.geometry_revision + 1);
    let group = &snap.tree.children[0];
    let label = &group.children[0];
    assert_eq!(
        (
            group.w,
            group.h,
            label.x,
            label.y,
            label.font_size,
            label.display_text()
        ),
        (120., 100., -4., 11., Some(255.), "1.1 1.2")
    );
    assert_eq!(snap.tree.children[1].scroll_y, 35.);
    assert_eq!(snap.tree.controlled_animation_count, 1);
    let mut info = AnimationInfo::default();
    assert_eq!(
        unsafe {
            rune_bridge_animation_v1(
                h.0,
                c"Anim".as_ptr(),
                crate::animation::QUERY,
                0.,
                0,
                &mut info,
            )
        },
        OK
    );
    assert_eq!(info.position, 0.625);
    assert_eq!(edit, h.read("E"));
    assert_eq!(layout(&h, patch), OK);
    assert!(client.snapshot(Some(snap.stamp)).unwrap().is_none());
    assert_eq!(
        layout(&h, r#"[{"name":"L","x":-4,"text":"glyph","font_size":32}]"#),
        OK
    );
    let paint = client.snapshot(Some(snap.stamp)).unwrap().unwrap();
    assert_eq!(
        paint.stamp.geometry_revision, snap.stamp.geometry_revision,
        "font/text are not FMX layout bounds"
    );
    assert_eq!(paint.tree.children[0].children[0].font_size, Some(32.));
    assert_eq!(paint.tree.children[0].children[0].display_text(), "glyph");
    assert_eq!(
        layout(&h, r#"[{"name":"Parent","h":1},{"name":"E","text":"bad"}]"#),
        INVALID_SCHEMA
    );
    assert!(client.snapshot(Some(paint.stamp)).unwrap().is_none());
}
