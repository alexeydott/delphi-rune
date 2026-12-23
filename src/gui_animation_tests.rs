// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::super::{view, WindowState};
use crate::{animation, host::WINDOW_TEST_LOCK, RuneHost, UiNode};
use serde_json::json;
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};
use std::time::{Duration, Instant};

extern "C" fn record(
    user: *mut c_void,
    name: *const c_char,
    kind: *const c_char,
    _payload: *const c_char,
) {
    unsafe {
        if CStr::from_ptr(kind).to_bytes() == b"press" {
            (&*user.cast::<RefCell<Vec<String>>>())
                .borrow_mut()
                .push(CStr::from_ptr(name).to_string_lossy().into_owned());
        }
    }
}
#[test]
fn live_translation_moves_painted_hit_target_without_a_geometry_or_model_revision() {
    let _lock = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let events = RefCell::new(Vec::<String>::new());
    let host = RuneHost::start(
        Some(record),
        (&events as *const RefCell<Vec<String>>).cast_mut().cast(),
    )
    .unwrap();
    let mut scene:UiNode=serde_json::from_value(json!({"name":"F","kind":"form","w":250,"h":60,"children":[
        {"name":"Move","kind":"button","w":32,"h":28,"x":10,"y":12,"event_graphics":{"motion":[160,0],"opacity_motion":[1,0.65]},"text":"M"}
    ]})).unwrap();
    scene.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(scene);
        Ok(())
    })
    .unwrap();
    let lease = host.open_gui().unwrap();
    let client = lease.client();
    let snap = client.snapshot(None).unwrap().unwrap();
    let base = snap.stamp;
    let key = view::node_key(base, "Move");
    let state = WindowState::from_snapshot(client, snap, None);
    // Drive the same window and retained Rune scene as production, but supply an independent,
    // monotonic presentation time explicitly to avoid timing-sensitive sleeps in this test.
    let spec = rune::AppSpec::without_init("test", (250., 60.), view::view);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((250., 60.), rune::Env::new(true, 1.));
    rt.frame(0.);
    let (x, y) = rt.find(&key).unwrap();
    let anchor = Instant::now();
    host.change_content(move |s| {
        animation::apply(s.node("Move", false)?, anchor, animation::PLAY, 1., 1000)?;
        s.tree.as_mut().unwrap().controlled_animation_count = 1;
        Ok(())
    })
    .unwrap();
    let client = lease.client();
    let changed = client.snapshot(Some(base)).unwrap().unwrap().stamp;
    assert_eq!(changed.geometry_revision, base.geometry_revision);
    rt.update_if(|s, _| s.refresh());
    rt.frame(0.016);
    for (ms, expected) in [(250, 40.), (500, 80.), (750, 120.), (1000, 160.)] {
        rt.update_if(|s, tx| {
            s.animations.tick(anchor + Duration::from_millis(ms), tx);
            false
        });
        rt.frame(0.016);
        let at = rt.find(&key).unwrap();
        assert!(
            (at.0 - x - expected).abs() < 1.0,
            "Rune hit position {at:?} at {ms}ms, origin {x}"
        );
        assert!(
            client.snapshot(Some(changed)).unwrap().is_none(),
            "visual sampling changed model"
        );
    }
    for px in [x, x + 160.] {
        rt.pointer_move(px, y);
        rt.pointer_down(px, y);
        rt.pointer_up(px, y);
        rt.frame(0.016);
        assert_eq!(
            events.borrow().len(),
            if px == x { 0 } else { 1 },
            "wrong individual hit"
        );
    }
    assert_eq!(
        *events.borrow(),
        vec![String::from("Move")],
        "unmoved hit region or missing translated hit"
    );

    host.change(|s| {
        s.node("Move", false)?.visible = false;
        Ok(())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    rt.frame(0.016);
    assert!(rt.find(&key).is_none());
    rt.update_if(|s, _| {
        assert!(s.animations.active.is_empty());
        false
    });
    // Time on a hidden logical track still elapses, but it does not dispatch completion.
    let past = Instant::now() - Duration::from_secs(2);
    host.change_content(move |s| {
        let n = s.node("Move", false)?;
        animation::apply(n, past, animation::STOP, 0., 0)?;
        animation::apply(n, past, animation::PLAY, 1., 100)?;
        Ok(())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    rt.frame(0.016);
    assert!(rt.find(&key).is_none());
    assert_eq!(events.borrow().len(), 1);
    let status = host
        .run(|s| animation::sample(s.node("Move", false)?, Instant::now()))
        .unwrap();
    assert_eq!(status.phase, animation::AT_TARGET);
    host.change(|s| {
        s.node("Move", false)?.visible = true;
        Ok(())
    })
    .unwrap();
    rt.update_if(|s, _| s.refresh());
    rt.frame(0.016);
    assert!((rt.find(&key).unwrap().0 - x - 160.).abs() < 1.);
    let mut next:UiNode=serde_json::from_value(json!({"name":"F","kind":"form","w":250,"h":60,
        "children":[{"name":"Move","kind":"button","w":32,"h":28,"x":10,"y":12,"event_graphics":{"motion":[160,0]}}]})).unwrap();
    next.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(next);
        Ok(())
    })
    .unwrap();
    let next = client.snapshot(None).unwrap().unwrap().stamp;
    assert_ne!(next.epoch, base.epoch);
    rt.update_if(|s, _| s.refresh());
    rt.frame(0.016);
    assert!(rt.find(&key).is_none());
    assert!((rt.find(&view::node_key(next, "Move")).unwrap().0 - x).abs() < 1.);
}
#[test]
fn minimized_window_does_not_publish_or_rearm_and_resumes_at_monotonic_phase() {
    use super::{Bindings, Playing};

    let anchor = Instant::now();
    let mut control = animation::Track::at(0.0, anchor);
    assert!(control.command(anchor, animation::PLAY, 1.0, 4000).unwrap());
    let offset = rune::Live::new([0.0, 0.0]);
    let alpha = rune::Live::new(1.0);
    let mut bindings = Bindings::default();
    bindings.active.push(Playing {
        control,
        offset: Some(([20.0, 0.0], offset.clone())),
        opacity: Some(([1.0, 0.35], alpha.clone())),
    });
    let spec = rune::AppSpec::without_init(
        "visibility test",
        (48.0, 32.0),
        |_: &Bindings, _: &mut rune::Cx<Bindings>| rune::el(),
    );
    let mut rt = spec
        .with_state(bindings)
        .headless_runtime((48.0, 32.0), rune::Env::new(true, 1.0));
    rt.frame(0.0);

    // Drive the same visibility signal that the native host uses. Inspect only wakes
    // requested by Bindings, not the host's legitimate one-shot visibility notification.
    let mut step = |shown: bool, ms: u64, x: f32, opacity: f32, wake: bool, active: usize| {
        rt.set_live_visible(shown);
        rt.update_if(|s, tx| {
            assert_eq!(tx.window_visible(), shown);
            s.tick(anchor + Duration::from_millis(ms), tx);
            assert_eq!(tx.has_arming_wakes(), wake);
            assert_eq!(tx.has_immediate_wake_at(tx.clock(), 0), wake);
            assert_eq!(s.active.len(), active);
            false
        });
        assert!((offset.get()[0] - x).abs() < 1e-5);
        assert!((alpha.get() - opacity).abs() < 1e-5);
    };
    step(true, 500, 2.5, 0.91875, true, 1);
    step(false, 1200, 2.5, 0.91875, false, 1);
    step(false, 1900, 2.5, 0.91875, false, 1);
    step(true, 2000, 10.0, 0.675, true, 1);
    step(false, 4250, 10.0, 0.675, false, 1);
    step(true, 4500, 20.0, 0.35, false, 0);
    step(true, 4800, 20.0, 0.35, false, 0);
}

#[test]
fn optional_abi_rejects_bad_commands_and_tracks_last_legacy_takeover() {
    use crate::*;
    use std::{ffi::CString, ptr};
    let scene=CString::new(json!({"kind":"form","name":"Root","w":160,"h":60,"children":[
        {"kind":"rect","name":"OnlyAlpha","w":20,"h":20,"event_graphics":{"opacity_motion":[0.4,1]}},
        {"kind":"label","name":"Offset","w":20,"h":20,"event_graphics":{"motion":[30,0]}},
        {"kind":"progress","name":"Other","w":20,"h":20}
    ]}).to_string()).unwrap();
    let h = rune_host_create(None, ptr::null_mut());
    assert!(!h.is_null());
    struct Close(*mut RuneHost);
    impl Drop for Close {
        fn drop(&mut self) {
            assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
        }
    }
    let _close = Close(h);
    unsafe {
        assert_eq!(rune_bridge_load_tree(h, scene.as_ptr()), OK);
        let raw = |name: &CStr, op, value, ms, out| {
            rune_bridge_animation_v1(h, name.as_ptr(), op, value, ms, out)
        };
        let count = || {
            (*h).run(|s| Ok(s.tree.as_ref().unwrap().controlled_animation_count))
                .unwrap()
        };
        let mut info = animation::AnimationInfo {
            phase: 77,
            ..Default::default()
        };
        assert_eq!(
            raw(c"Other", animation::QUERY, 0., 0, &mut info),
            UNKNOWN_CONTROL
        );
        assert_eq!(info.phase, 77);
        assert_eq!(
            raw(c"OnlyAlpha", animation::PLAY, 1., 100, &mut info),
            BAD_ARGUMENT
        );
        assert_eq!(
            raw(c"OnlyAlpha", animation::QUERY, 0., 0, ptr::null_mut()),
            BAD_ARGUMENT
        );
        assert_eq!(
            raw(c"OnlyAlpha", animation::PLAY, 1., 2000, ptr::null_mut()),
            OK
        );
        assert_eq!(
            raw(c"OnlyAlpha", animation::PLAY, 0.1, 1000, ptr::null_mut()),
            OK
        );
        assert_eq!(raw(c"Offset", animation::SEEK, 0.3, 0, ptr::null_mut()), OK);
        assert_eq!(count(), 2);
        assert_eq!(
            rune_bridge_set_value(h, c"OnlyAlpha".as_ptr(), -1.),
            OUT_OF_RANGE
        );
        assert_eq!(count(), 2);
        assert_eq!(rune_bridge_set_value(h, c"OnlyAlpha".as_ptr(), 0.25), OK);
        assert_eq!(raw(c"OnlyAlpha", animation::QUERY, 0., 0, &mut info), OK);
        assert_eq!(info.phase, animation::DORMANT);
        assert_eq!(info.position, 0.25);
        assert_eq!(count(), 1);
        assert_eq!(rune_bridge_set_value(h, c"Offset".as_ptr(), 0.), OK);
        assert_eq!(count(), 0);
    }
}
