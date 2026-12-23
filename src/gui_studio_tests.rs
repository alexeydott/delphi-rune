// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::super::{poll, view};
use super::*;
use crate::{host::WINDOW_TEST_LOCK, RuneHost};
use rune::{Key, KeyEvent};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

type Rt = rune::Runtime<WindowState>;
type Events = RefCell<Vec<(String, Value)>>;
extern "C" fn record(
    context: *mut c_void,
    _id: *const c_char,
    event: *const c_char,
    payload: *const c_char,
) {
    unsafe {
        (&*context.cast::<Events>()).borrow_mut().push((
            CStr::from_ptr(event).to_string_lossy().into_owned(),
            serde_json::from_slice(CStr::from_ptr(payload).to_bytes()).unwrap_or_default(),
        ));
    }
}
fn run(spec: Value, cb: impl FnOnce(&mut Rt, &Events, &RuneHost)) {
    let _g = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let events = Events::default();
    let host = RuneHost::start(Some(record), (&raw const events).cast_mut().cast()).unwrap();
    let mut scene: UiNode =
        serde_json::from_value(json!({"name":"F","kind":"form","w":660,"h":400,
        "children":[{"name":"Object","kind":"widget","w":640,"h":350,"widget":spec},{"name":"Proof","kind":"button","text":"Unaffected sibling","x":10,"y":356,"w":180,"h":35}]}))
        .unwrap();
    scene.prepare(&mut Default::default()).unwrap();
    host.change(move |s| {
        s.replace_tree(scene);
        Ok(())
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let state = WindowState::from_snapshot(
        client.clone(),
        client.snapshot(None).unwrap().unwrap(),
        None,
    );
    let mut app = rune::AppSpec::without_init("SDK surfaces", (660., 400.), view::view);
    app.poll = Some(poll);
    let mut rt = app
        .with_state(state)
        .headless_runtime((660., 400.), rune::Env::new(false, 1.));
    rt.set_render_tier(Some(rune::RenderTier::HardwareGpu));
    frames(&mut rt);
    cb(&mut rt, &events, &host);
}
fn frames(rt: &mut Rt) {
    for _ in 0..3 {
        rt.frame(0.016);
    }
}
fn key(rt: &mut Rt, k: Key) {
    rt.key(KeyEvent {
        key: k,
        mods: Default::default(),
    });
    frames(rt);
}
fn focus(rt: &mut Rt, k: &str) {
    rt.update(|_, tx| tx.focus(k, true));
    frames(rt);
}
fn center(rt: &Rt, k: &str) -> (f32, f32) {
    let el = rt
        .elements()
        .into_iter()
        .find(|r| !r.exiting && r.key.as_deref() == Some(k))
        .unwrap_or_else(|| panic!("missing {k}"));
    (el.rect[0] + el.rect[2] * 0.5, el.rect[1] + el.rect[3] * 0.5)
}
fn click(rt: &mut Rt, k: &str) {
    let (x, y) = center(rt, k);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn widget(rt: &Rt) -> Value {
    let snap = rt.state.client.snapshot(None).unwrap().unwrap();
    serde_json::to_value(snap.tree.children[0].widget.as_ref().unwrap().spec.as_ref()).unwrap()
}
fn graph() -> Value {
    json!({"type":"node_graph","label":"Pipeline","nodes":[
        {"key":"A","label":"Input","x":-215,"y":-34,"outputs":[{"key":"v","label":"Value","data_type":"video"}]},
        {"key":"B","label":"Export","x":40,"y":-34,"inputs":[{"key":"v","label":"Picture","data_type":"video"},{"key":"t","label":"Wrong type","data_type":"text"}]}],"edges":[]})
}
#[test]
fn graph_real_keyboard_connection_typed_ports_duplicate_refusal_and_cascade() {
    run(graph(), |rt, ev, _| {
        let p = format!("{}-graph", node_key(rt.state.snapshot.stamp, "Object"));
        let src = format!("{p}:port:A:v");
        let dst = format!("{p}:port:B:v");
        let bad = format!("{p}:port:B:t");
        focus(rt, &src);
        key(rt, Key::Enter);
        focus(rt, &bad);
        key(rt, Key::Enter);
        key(rt, Key::Escape);
        assert!(widget(rt)["edges"].as_array().unwrap().is_empty());
        assert!(ev.borrow().iter().all(|(k, _)| k != "control_change"));
        focus(rt, &src);
        key(rt, Key::Enter);
        focus(rt, &dst);
        key(rt, Key::Enter);
        let got = widget(rt);
        let edges = got["edges"].as_array().unwrap();
        assert_eq!(edges.len(), 1);
        assert_eq!(
            (&edges[0]["from_node"], &edges[0]["to_node"]),
            (&json!("A"), &json!("B"))
        );
        let edge = edges[0]["key"].as_str().unwrap().to_string();
        focus(rt, &src);
        key(rt, Key::Enter);
        focus(rt, &dst);
        key(rt, Key::Enter);
        key(rt, Key::Escape);
        assert_eq!(widget(rt)["edges"][0]["key"], edge);
        click(rt, &format!("{p}:node:B"));
        assert_eq!(widget(rt)["selected_nodes"], json!(["B"]));
        key(rt, Key::Delete);
        let got = widget(rt);
        assert_eq!(got["nodes"].as_array().unwrap().len(), 1);
        assert_eq!(got["edges"], json!([]));
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(_, v)| v["action"] == "connect")
                .count(),
            1
        );
    });
}
#[test]
fn graph_pointer_move_is_local_until_release_and_escape_never_commits() {
    run(graph(), |rt, ev, _| {
        let k = format!(
            "{}-graph:node:A",
            node_key(rt.state.snapshot.stamp, "Object")
        );
        let (x, y) = center(rt, &k);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_move(x + 30., y + 14.);
        frames(rt);
        assert_eq!(widget(rt)["nodes"][0]["x"].as_f64(), Some(-215.));
        key(rt, Key::Escape);
        rt.pointer_up(x + 30., y + 14.);
        frames(rt);
        assert_eq!(widget(rt)["nodes"][0]["x"].as_f64(), Some(-215.));
        let (x, y) = center(rt, &k);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_move(x + 28., y + 11.);
        rt.pointer_up(x + 28., y + 11.);
        frames(rt);
        let new = widget(rt)["nodes"][0]["x"].as_f64().unwrap();
        assert!(new > -203., "actual x={new}");
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(_, v)| v["action"] == "move")
                .count(),
            1
        );
    });
}
#[test]
fn graph_owner_replacement_mid_drag_fences_stale_lens() {
    run(graph(), |rt, ev, host| {
        let k = format!(
            "{}-graph:node:A",
            node_key(rt.state.snapshot.stamp, "Object")
        );
        let (x, y) = center(rt, &k);
        rt.pointer_move(x, y);
        rt.pointer_down(x, y);
        rt.pointer_move(x + 35., y);
        frames(rt);
        let g = widget(rt);
        let mut nodes = g["nodes"].clone();
        nodes[0]["x"] = json!(-70.);
        let gen = rt.state.snapshot.stamp.epoch;
        let rev = rt.state.snapshot.tree.children[0]
            .widget
            .as_ref()
            .unwrap()
            .revision;
        host.change(move |s| {
            s.control_patch(
                "Object",
                crate::control_ffi::Patch {
                    generation: gen,
                    revision: rev,
                    set: json!({"nodes":nodes}).as_object().unwrap().clone(),
                },
            )
            .map(|_| ())
        })
        .unwrap();
        frames(rt);
        rt.pointer_up(x + 35., y);
        frames(rt);
        assert_eq!(widget(rt)["nodes"][0]["x"].as_f64(), Some(-70.));
        assert!(!ev.borrow().iter().any(|(_, v)| v["action"] == "move"));
    });
}
#[test]
fn read_only_graph_allows_selection_but_not_move_or_delete() {
    let mut g = graph();
    g["read_only"] = json!(true);
    run(g, |rt, _, _| {
        let k = format!(
            "{}-graph:node:A",
            node_key(rt.state.snapshot.stamp, "Object")
        );
        click(rt, &k);
        key(rt, Key::Right);
        key(rt, Key::Delete);
        let g = widget(rt);
        assert_eq!(g["selected_nodes"], json!(["A"]));
        assert_eq!(g["nodes"][0]["x"].as_f64(), Some(-215.));
        assert_eq!(g["nodes"].as_array().unwrap().len(), 2);
    })
}
#[test]
fn source_less_media_is_quiet_and_does_not_create_a_player() {
    run(
        json!({"type":"media","label":"Local movie"}),
        |rt, ev, _| {
            let k = node_key(rt.state.snapshot.stamp, "Object");
            click(rt, &format!("{k}-Play"));
            frames(rt);
            assert!(ev.borrow().is_empty());
            assert!(rt.state.studio.media["Object"].player.is_none());
            assert_eq!(widget(rt)["transport"], "stopped");
        },
    );
}
fn encode(bytes: &[u8]) -> String {
    const A: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    for b in bytes.chunks(3) {
        let x = (u32::from(b[0]) << 16)
            | (u32::from(*b.get(1).unwrap_or(&0)) << 8)
            | u32::from(*b.get(2).unwrap_or(&0));
        for (i, s) in [18, 12, 6, 0].into_iter().enumerate() {
            out.push(if i > b.len() {
                '='
            } else {
                A[(x >> s) as usize & 63] as char
            });
        }
    }
    out
}
#[test]
fn media_source_mount_is_inert_and_hide_releases_actual_video_handle_without_replay() {
    let source = json!({"mime":"video/mp4","data_base64":encode(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"))});
    run(
        json!({"type":"media","label":"Observatory","source":source}),
        |rt, ev, _| {
            let k = node_key(rt.state.snapshot.stamp, "Object");
            assert!(rt.state.studio.media["Object"].player.is_none());
            assert!(ev.borrow().is_empty());
            // Exercise the real transport; inspect handle synchronously, before any native
            // decoder/codec differences. Visual decoding is gated separately by platform.
            let (x, y) = center(rt, &format!("{k}-Play"));
            rt.pointer_move(x, y);
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
            frames(rt);
            assert!(
                ev.borrow().iter().any(|(_, v)| v["action"] == "play"),
                "no real Kit button event: {:?}",
                ev.borrow()
            );
            let p = rt.state.studio.media["Object"]
                .player
                .as_ref()
                .expect("explicit Play allocated a real player");
            assert!(p.is_video_only());
            rt.set_live_visible(false);
            rt.update(|s, tx| super::visibility(s, false, tx));
            assert!(rt.state.studio.media["Object"].player.is_none());
            assert_eq!(widget(rt)["transport"], "paused");
            rt.set_live_visible(true);
            rt.update(|s, tx| super::visibility(s, true, tx));
            frames(rt);
            assert!(
                rt.state.studio.media["Object"].player.is_none(),
                "show alone must not restart decoder"
            );
            assert_eq!(widget(rt)["transport"], "paused");
        },
    );
}

#[test]
fn media_status_caption_renders_expected_separator_and_loading_ellipsis() {
    let source = json!({"mime":"video/mp4","data_base64":encode(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"))});
    run(
        json!({"type":"media","label":"Transport","source":source}),
        |rt, _, _| {
            // Keep the genuine initial CPU -> Auto handover pending in a retained runtime.
            // Inspect both painted text and the public accessibility label, not a formatter.
            rt.state.studio.set_renderer_policy(rune::CpuFirst::Auto);
            rt.set_render_tier(Some(rune::RenderTier::SoftwareCpu));
            let id = node_key(rt.state.snapshot.stamp, "Object");
            let caption = |rt: &Rt| {
                let key = format!("{id}-status");
                let item = rt
                    .elements()
                    .into_iter()
                    .find(|e| !e.exiting && e.key.as_deref() == Some(key.as_str()))
                    .expect("live media status");
                assert_eq!(item.role, "status");
                (
                    item.text.expect("drawn caption"),
                    item.label.expect("accessible caption"),
                )
            };
            let stopped = caption(rt);
            click(rt, &format!("{id}-Play"));
            let loading = caption(rt);
            let stopped_expected = "Stopped \u{00b7} 0:00.0 / ?:??";
            let loading_expected = "Opening video\u{2026} \u{00b7} 0:00.0 / ?:??";
            assert_eq!(
                (
                    stopped.0.as_str(),
                    stopped.1.as_str(),
                    loading.0.as_str(),
                    loading.1.as_str()
                ),
                (
                    stopped_expected,
                    stopped_expected,
                    loading_expected,
                    loading_expected
                )
            );
        },
    );
}

#[test]
fn fresh_decoder_after_visibility_loss_waits_for_the_saved_frame_before_playing() {
    let source = json!({"mime":"video/mp4","data_base64":encode(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"))});
    run(
        json!({"type":"media","label":"Mount","source":source}),
        |rt, _, host| {
            owner_patch(rt, host, json!({"transport":"paused","position_ms":2400}));
            assert!(rt.state.studio.media["Object"].player.is_some());
            rt.set_live_visible(false);
            rt.update(|s, tx| super::visibility(s, false, tx));
            rt.set_live_visible(true);
            rt.update(|s, tx| super::visibility(s, true, tx));
            frames(rt);
            assert!(
                rt.state.studio.media["Object"].player.is_none(),
                "mapping by itself cannot decode or play"
            );
            assert_eq!(widget(rt)["position_ms"], 2400);
            owner_patch(rt, host, json!({"transport":"playing"}));
            let p = rt.state.studio.media["Object"].player.as_ref().unwrap();
            assert!(
                !p.is_playing(),
                "fresh decoder must not run ahead from zero before its saved frame is presented"
            );
            assert_eq!(widget(rt)["position_ms"], 2400);
            owner_patch(rt, host, json!({"transport":"stopped","position_ms":0}));
            let p = rt.state.studio.media["Object"].player.as_ref().unwrap();
            assert!(!p.is_playing(), "Stop cancels a pending resume");
            owner_patch(rt, host, json!({"transport":"playing"}));
            assert!(
                rt.state.studio.media["Object"]
                    .player
                    .as_ref()
                    .unwrap()
                    .is_playing(),
                "fresh normal start from zero must not wait on an old checkpoint"
            );
        },
    );
}

#[test]
fn graph_camera_observes_settled_native_view_without_changing_model_revision() {
    run(graph(), |rt, ev, _| {
        let before = rt.state.snapshot.tree.children[0]
            .widget
            .as_ref()
            .unwrap()
            .revision;
        // A genuine wheel over empty space goes through the Kit camera (not a synthetic
        // new viewport or a raw-pointer SDK callback).
        rt.wheel_event(rune::WheelEvent::new(0., -90.).at(302., 38.));
        frames(rt);
        rt.wheel_event(rune::WheelEvent::new(0., -90.).at(302., 38.));
        frames(rt);
        assert_ne!(
            rt.state.studio.graphs["Object"].state.camera().resolved(),
            (1., [0., 0.]),
            "native graph did not pan"
        );
        std::thread::sleep(std::time::Duration::from_millis(175));
        frames(rt);
        let got = ev.borrow();
        let v: Vec<_> = got
            .iter()
            .filter(|(k, v)| k == "control_action" && v["action"] == "viewport")
            .collect();
        assert_eq!(v.len(), 1, "{got:?}");
        assert_eq!(v[0].1["revision"].as_u64(), Some(before));
        assert_eq!(
            rt.state.snapshot.tree.children[0]
                .widget
                .as_ref()
                .unwrap()
                .revision,
            before
        );
        drop(got);
        frames(rt);
        assert!(rt.state.studio.graphs["Object"].state.camera().resolved() != (1., [0., 0.]));
    });
}

#[test]
fn export_of_an_already_playing_control_never_allocates_a_decoder() {
    let source = json!({"mime":"video/mp4","data_base64":encode(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"))});
    run(
        json!({"type":"media","label":"Movie","source":source}),
        |rt, _, _| {
            let at = Origin::new(
                &rt.state,
                "Object",
                rt.state.snapshot.tree.children[0]
                    .widget
                    .as_ref()
                    .unwrap()
                    .revision,
            );
            at.dispatch(
                &mut rt.state,
                Input::MediaTransport {
                    transport: crate::rich_controls::Transport::Playing,
                    position_ms: 0,
                },
                false,
            )
            .expect("owner accepts play");
            // Use the identical constructor and forwarded current snapshot as public PNG export.
            let snap = rt.state.client.snapshot(None).unwrap().unwrap();
            let exported = WindowState::with_theme(
                crate::host::GuiClient::render_only(),
                snap,
                None,
                crate::theme::WindowTheme::preview(false),
                true,
            );
            assert!(exported.studio.media["Object"].player.is_none());
            let mut scene = rune::Runtime::new(
                exported,
                view::preview_view,
                (660., 400.),
                rune::Env::new(false, 1.),
            );
            frames(&mut scene);
            assert!(
                scene.state.studio.media["Object"].player.is_none(),
                "export never submits a native playback session"
            );
        },
    );
}

fn movie_source(bytes: &[u8]) -> Value {
    json!({"mime":"video/mp4","data_base64":encode(bytes)})
}
fn owner_patch(rt: &mut Rt, host: &RuneHost, set: Value) {
    let generation = rt.state.snapshot.stamp.epoch;
    let revision = rt.state.snapshot.tree.children[0]
        .widget
        .as_ref()
        .unwrap()
        .revision;
    host.change(move |s| {
        s.control_patch(
            "Object",
            crate::control_ffi::Patch {
                generation,
                revision,
                set: set.as_object().unwrap().clone(),
            },
        )
        .map(|_| ())
    })
    .unwrap();
    // Refresh the actual owner snapshot, without asking the headless renderer to
    // manufacture video frames or pretend to be Media Foundation/GStreamer.
    rt.update(|s, _| {
        s.refresh();
    });
}
#[test]
fn cpu_only_play_reports_one_error_per_attempt_keeps_sibling_usable_and_never_opens_decoder() {
    let src = movie_source(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"));
    run(
        json!({"type":"media","label":"Movie","source":src}),
        |rt, ev, _| {
            rt.state.studio.set_renderer_policy(rune::CpuFirst::Only);
            rt.set_render_tier(Some(rune::RenderTier::SoftwareCpu));
            frames(rt);
            let id = node_key(rt.state.snapshot.stamp, "Object");
            for attempt in 1..=2 {
                click(rt, &format!("{id}-Play"));
                assert!(rt.state.studio.media["Object"].player.is_none());
                let m = widget(rt);
                assert_eq!(m["status"], "error");
                assert_eq!(m["transport"], "stopped");
                assert!(m["error"].as_str().unwrap().contains("GPU"));
                assert_eq!(
                    ev.borrow()
                        .iter()
                        .filter(|(k, v)| k == "control_status" && v["status"] == "error")
                        .count(),
                    attempt
                );
                assert!(!rt
                    .elements()
                    .iter()
                    .any(|e| !e.exiting && e.key.as_deref() == Some(&format!("{id}-video"))));
                assert!(rt
                    .elements()
                    .iter()
                    .any(|e| !e.exiting && e.key.as_deref() == Some(&format!("{id}-status"))));
                let btn = node_key(rt.state.snapshot.stamp, "Proof");
                click(rt, &btn);
                assert_eq!(
                    ev.borrow().iter().filter(|(k, _)| k == "press").count(),
                    attempt
                );
            }
        },
    )
}
#[test]
fn replacing_a_previously_positioned_clip_is_not_a_seek_or_decode_of_its_successor() {
    let raw = include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4");
    let src = movie_source(raw);
    run(
        json!({"type":"media","label":"Review","source":src}),
        |rt, ev, host| {
            owner_patch(rt, host, json!({"transport":"paused","position_ms":1200}));
            assert_eq!(widget(rt)["position_ms"], 1200);
            assert!(rt.state.studio.media["Object"].player.is_some());
            // Valid distinct self-contained ISO movie; media data/sample offsets unchanged.
            let mut successor = raw.to_vec();
            successor.extend_from_slice(b"\x00\x00\x00\x08free");
            let replacement = movie_source(&successor);
            owner_patch(
                rt,
                host,
                json!({"source":replacement,"transport":"stopped","position_ms":0}),
            );
            assert!(rt.state.studio.media["Object"].player.is_none());
            let published = widget(rt);
            assert_eq!(published["source"], replacement);
            assert_eq!(published["status"], "unloaded");
            assert_eq!(published["position_ms"], 0);
            assert!(ev.borrow().is_empty(), "owner change must be silent");
            owner_patch(rt, host, json!({"transport":"playing"}));
            assert!(rt.state.studio.media["Object"]
                .player
                .as_ref()
                .is_some_and(|p| p.is_video_only()));
        },
    )
}

#[test]
fn simultaneous_media_receipts_survive_reentrant_caption_but_never_leak_to_replaced_source() {
    use std::{cell::Cell, ffi::CString};
    struct Owner {
        host: Cell<*mut RuneHost>,
        gen: Cell<u64>,
        revision: Cell<u64>,
        replace: bool,
        rc: Cell<Option<i32>>,
        notices: RefCell<Vec<(String, String)>>,
    }
    extern "C" fn reply(
        c: *mut c_void,
        id: *const c_char,
        kind: *const c_char,
        data: *const c_char,
    ) {
        // The host and owner outlive these synchronous, process-local ABI callbacks.
        let (o, id, kind, d) = unsafe {
            (
                &*c.cast::<Owner>(),
                CStr::from_ptr(id),
                CStr::from_ptr(kind),
                CStr::from_ptr(data),
            )
        };
        if kind.to_bytes() != b"control_status" {
            return;
        }
        let Ok(d) = serde_json::from_slice::<Value>(d.to_bytes()) else {
            return;
        };
        o.notices.borrow_mut().push((
            id.to_string_lossy().into_owned(),
            d["status"].as_str().unwrap_or("").into(),
        ));
        if id.to_bytes() != b"A" || o.rc.get().is_some() {
            return;
        }
        let change = if o.replace {
            json!({"source":null,"position_ms":0,"transport":"stopped"})
        } else {
            json!({"label":"Renamed by A"})
        };
        let Ok(packet) = CString::new(
            json!({"generation":o.gen.get(),"revision":o.revision.get(),"set":change}).to_string(),
        ) else {
            return;
        };
        let rc = unsafe {
            crate::rune_bridge_control_patch_v1(o.host.get(), c"B".as_ptr(), packet.as_ptr())
        };
        o.rc.set(Some(rc));
    }
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    for replace in [false, true] {
        let owner = Owner {
            host: Cell::new(std::ptr::null_mut()),
            gen: Cell::new(0),
            revision: Cell::new(0),
            replace,
            rc: Cell::new(None),
            notices: Default::default(),
        };
        let mut host = RuneHost::start(Some(reply), (&raw const owner).cast_mut().cast()).unwrap();
        owner.host.set(&raw mut host);
        let source = movie_source(include_bytes!("../examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"));
        let children: Vec<_> = ["A", "B"]
            .iter()
            .enumerate()
            .map(|(i, id)| {
                json!({"name":id,"kind":"widget","x":i*320,"w":300,"h":290,
            "widget":{"type":"media","label":id,"source":source}})
            })
            .collect();
        let mut tree: UiNode = serde_json::from_value(
            json!({"kind":"form","name":"Root","w":660,"h":400,"children":children}),
        )
        .unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(move |s| {
            s.replace_tree(tree);
            Ok(())
        })
        .unwrap();
        let lease = host.open_gui().unwrap();
        let client = lease.client();
        let state = WindowState::from_snapshot(
            client.clone(),
            client.snapshot(None).unwrap().unwrap(),
            None,
        );
        let mut spec = rune::AppSpec::without_init("Simultaneous media", (660., 400.), view::view);
        spec.poll = Some(poll);
        let mut rt = spec
            .with_state(state)
            .headless_runtime((660., 400.), rune::Env::new(false, 1.));
        rt.state.studio.set_renderer_policy(rune::CpuFirst::Only);
        rt.set_render_tier(Some(rune::RenderTier::SoftwareCpu));
        frames(&mut rt);
        let generation = rt.state.snapshot.stamp.epoch;
        owner.gen.set(generation);
        let updates: Vec<_> = rt
            .state
            .snapshot
            .tree
            .children
            .iter()
            .map(|n| (n.name.clone(), n.widget.as_ref().unwrap().revision))
            .collect();
        host.change(move |s| {
            for (name, revision) in updates {
                s.control_patch(
                    &name,
                    crate::control_ffi::Patch {
                        generation,
                        revision,
                        set: json!({"transport":"playing"}).as_object().unwrap().clone(),
                    },
                )?;
            }
            Ok(())
        })
        .unwrap();
        rt.update(|s, _| {
            s.refresh();
        });
        owner.revision.set(
            rt.state.snapshot.tree.children[1]
                .widget
                .as_ref()
                .unwrap()
                .revision,
        );
        frames(&mut rt);
        assert_eq!(owner.rc.get(), Some(crate::OK));
        let ids: Vec<_> = owner
            .notices
            .borrow()
            .iter()
            .map(|(i, s)| (i.clone(), s.clone()))
            .collect();
        assert_eq!(
            ids,
            if replace {
                vec![("A".into(), "error".into())]
            } else {
                vec![("A".into(), "error".into()), ("B".into(), "error".into())]
            }
        );
        let snap = client.snapshot(None).unwrap().unwrap();
        let v = serde_json::to_value(snap.tree.children[1].widget.as_ref().unwrap().spec.as_ref())
            .unwrap();
        assert_eq!(v["transport"], "stopped");
        if replace {
            assert!(v["source"].is_null());
            assert_eq!(v["status"], "unloaded");
        } else {
            assert_eq!(v["label"], "Renamed by A");
            assert_eq!(v["status"], "error");
        }
    }
}
