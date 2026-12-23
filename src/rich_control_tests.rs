// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! These exercise the same typed transport and worker as Kit, not standalone JSON parsing.
use crate::{
    controls::Gesture,
    rich_controls::{Input, MediaStatus, Selection, Transport},
    *,
};
use serde_json::{json, Value};
use std::ffi::CString;
use std::ptr;
fn c(s: impl AsRef<str>) -> CString {
    CString::new(s.as_ref()).unwrap()
}
struct Owner {
    h: *mut RuneHost,
}
impl Drop for Owner {
    fn drop(&mut self) {
        assert_eq!(unsafe { rune_host_destroy(self.h) }, crate::OK);
    }
}
impl Owner {
    fn new(s: Value) -> Self {
        let h = Self {
            h: rune_host_create(None, ptr::null_mut()),
        };
        assert_eq!(h.load(s), OK);
        h
    }
    fn load(&self, s: Value) -> Code {
        let tree = json!({"name":"root","kind":"form","children":[{"name":"w","kind":"widget","widget":s}]});
        unsafe { rune_bridge_load_tree(self.h, c(tree.to_string()).as_ptr()) }
    }
    fn read(&self) -> Value {
        let mut n = 0;
        assert_eq!(
            unsafe {
                rune_bridge_control_get_v1(self.h, c"w".as_ptr(), ptr::null_mut(), 0, &mut n)
            },
            OK
        );
        let mut b = vec![0u8; n as usize];
        assert_eq!(
            unsafe {
                rune_bridge_control_get_v1(self.h, c"w".as_ptr(), b.as_mut_ptr().cast(), n, &mut n)
            },
            OK
        );
        serde_json::from_slice(&b[..b.len() - 1]).unwrap()
    }
    fn at(&self, receipt: &Value, p: Value) -> Code {
        let x = json!({"generation":receipt["generation"],"revision":receipt["revision"],"set":p});
        unsafe { rune_bridge_control_patch_v1(self.h, c"w".as_ptr(), c(x.to_string()).as_ptr()) }
    }
    fn p(&self, p: Value) -> Code {
        self.at(&self.read(), p)
    }
    fn rejected(&self, v: Value) {
        let old = self.read();
        assert_ne!(self.at(&old, v), OK);
        assert_eq!(self.read(), old)
    }
}
#[test]
fn rich_get_patch_five_kinds_and_revision_rollback() {
    for t in ["chart", "code_editor", "markdown", "media", "node_graph"] {
        let h = Owner::new(json!({"type":t,"label":"Live"}));
        let s = h.read();
        assert_eq!(s["widget"]["type"], t);
        h.rejected(json!({"type":"badge"}));
        h.rejected(json!({"label":"half","unknown":true}));
        assert_eq!(h.p(json!({"label":"Changed"})), OK);
        assert_eq!(h.at(&s, json!({"label":"stale"})), STALE);
        assert_eq!(h.read()["widget"]["label"], "Changed");
    }
}
#[test]
fn rich_chart_and_utf16_semantics_and_rollback() {
    let h = Owner::new(
        json!({"type":"chart","label":"A","chart_kind":"bar","categories":[{"key":"a","label":"X"},{"key":"b","label":"X"}],"series":[{"key":"s","label":"S","values":[-3,2.0]}],"selected_key":"a"}),
    );
    h.rejected(json!({"series":[]}));
    h.rejected(json!({"selected_key":"x"}));
    h.rejected(json!({"series":[{"key":"s","label":"S","values":[3]}]}));
    h.rejected(json!({"chart_kind":"line","horizontal":true}));
    assert_eq!(
        h.p(json!({"categories":[{"key":"b","label":"B"},{"key":"c","label":"C"}]})),
        OK
    );
    assert!(h.read()["widget"]["selected_key"].is_null());
    let t = "A\u{1f642}\r\n\u{0416}";
    let h = Owner::new(
        json!({"type":"code_editor","label":"A","text":t,"selection":{"anchor":6,"focus":1}}),
    );
    assert_eq!(h.read()["widget"]["text"], t);
    h.rejected(json!({"selection":{"anchor":2,"focus":1}}));
    h.rejected(json!({"text":"x","selection":{"anchor":2,"focus":0}}));
    assert_eq!(h.p(json!({"text":"x"})), OK);
    assert_eq!(
        h.read()["widget"]["selection"],
        json!({"anchor":1,"focus":1})
    );
}
#[test]
fn rich_links_are_inert_and_schemes_validated() {
    use crate::rich_controls::allowed_markdown_link as allow;
    for u in [
        "app:atlas/station/north",
        "https://example.test/a?q=b",
        "https://[::1]:443/",
        "mailto:person@example.test",
    ] {
        assert!(allow(u), "{u}")
    }
    for u in [
        "https://user@example.test/p",
        "http://example.test/x",
        "javascript:noop",
        "file:///tmp/x",
        "app://host",
        "app:ok%0d",
        "https://x:70000",
        "https://a/%zz",
        "relative.txt",
        "https://a/\n",
    ] {
        assert!(!allow(u), "{u}")
    }
}
fn node(k: &str) -> Value {
    json!({"key":k,"label":"Same","x":0.0,"y":0.0,"inputs":[{"key":"i","label":"I","data_type":"v"}],"outputs":[{"key":"o","label":"O","data_type":"v"}]})
}
fn edge(k: &str, a: &str, b: &str) -> Value {
    json!({"key":k,"from_node":a,"from_port":"o","to_node":b,"to_port":"i"})
}
#[test]
fn rich_graph_direction_cycles_parallel_endpoints_and_atomic_selection() {
    let ab = edge("one", "a", "b");
    let ba = edge("two", "b", "a");
    let aa = edge("self", "a", "a");
    let second = edge("parallel", "a", "b");
    let h = Owner::new(
        json!({"type":"node_graph","label":"Graph","nodes":[node("a"),node("b")],"edges":[ab],"selected_edges":["one"]}),
    );
    for b in [&ba, &aa, &second] {
        h.rejected(json!({"edges":[ab,b]}))
    }
    let mut wrong = ab.clone();
    wrong["to_port"] = "o".into();
    h.rejected(json!({"edges":[wrong]}));
    let mut wrong = node("b");
    wrong["inputs"][0]["data_type"] = "other".into();
    h.rejected(json!({"nodes":[node("a"),wrong]}));
    let mut double = node("a");
    double["outputs"][0]["key"] = "i".into();
    h.rejected(json!({"nodes":[double,node("b")]}));
    h.rejected(json!({"nodes":[node("a")]}));
    assert_eq!(h.p(json!({"allow_self_loops":true,"edges":[ab,aa]})), OK);
    h.rejected(json!({"edges":[ab,ba,aa]}));
    assert_eq!(
        h.p(json!({"allow_cycles":true,"allow_parallel_edges":true,"edges":[ab,ba,aa,second]})),
        OK
    );
    h.rejected(json!({"edges":[ab,ab]}));
    h.rejected(json!({"selected_edges":["one","one"]}));
    assert_eq!(h.p(json!({"nodes":[],"edges":[]})), OK);
    assert_eq!(h.read()["widget"]["selected_edges"], json!([]));
}
fn atom(k: &[u8; 4], v: Vec<u8>) -> Vec<u8> {
    [
        u32::try_from(v.len() + 8).unwrap().to_be_bytes().as_slice(),
        k,
        v.as_slice(),
    ]
    .concat()
}
fn ints(v: &[u32]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_be_bytes()).collect()
}
/// Synthetic container, intentionally not a playable compressed frame. Playback is tested separately using the authored clip.
fn clip(external: bool) -> Vec<u8> {
    let ftyp = atom(b"ftyp", b"isom\0\0\0\0isom".to_vec());
    let at = ftyp.len() as u32 + 8;
    let mdat = atom(b"mdat", vec![0x51]);
    let mut entry = vec![0; 78];
    entry[7] = 1;
    entry[25] = 2;
    entry[27] = 2;
    entry.extend(atom(b"avcC", vec![1, 66, 0, 10, 255, 225, 0]));
    let stbl = atom(
        b"stbl",
        [
            atom(b"stsd", [ints(&[0, 1]), atom(b"avc1", entry)].concat()),
            atom(b"stts", ints(&[0, 1, 1, 1000])),
            atom(b"stsc", ints(&[0, 1, 1, 1, 1])),
            atom(b"stsz", ints(&[0, 1, 1])),
            atom(b"stco", ints(&[0, 1, at])),
        ]
        .concat(),
    );
    let url = if external {
        [ints(&[0]), b"file:other.bin\0".to_vec()].concat()
    } else {
        ints(&[1])
    };
    let dinf = atom(
        b"dinf",
        atom(b"dref", [ints(&[0, 1]), atom(b"url ", url)].concat()),
    );
    let minf = atom(b"minf", [dinf, stbl].concat());
    let mdia = atom(
        b"mdia",
        [
            atom(b"hdlr", [ints(&[0, 0]), b"vide".to_vec()].concat()),
            minf,
        ]
        .concat(),
    );
    [
        ftyp,
        mdat,
        atom(
            b"moov",
            [atom(b"trak", mdia), atom(b"udta", b"ignored".to_vec())].concat(),
        ),
    ]
    .concat()
}
fn b64(data: &[u8]) -> String {
    let alpha = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    for c in data.chunks(3) {
        let x = c[0] as u32 * 65536
            + u32::from(*c.get(1).unwrap_or(&0)) * 256
            + u32::from(*c.get(2).unwrap_or(&0));
        for i in 0..4 {
            out.push(if i > c.len() {
                '='
            } else {
                alpha[((x >> (18 - i * 6)) & 63) as usize] as char
            })
        }
    }
    out
}
fn source(ext: bool) -> Value {
    json!({"mime":"video/mp4","data_base64":b64(&clip(ext))})
}
#[test]
fn rich_media_envelope_rejects_external_dref_invalid_codec_paths_and_owner_spoof() {
    let src = source(false);
    let parsed: crate::rich_controls::MediaSource = serde_json::from_value(src.clone()).unwrap();
    let original = clip(false);
    let mut decoder = original.clone();
    let metadata_tag = decoder.windows(4).position(|k| k == b"udta").unwrap();
    decoder[metadata_tag..metadata_tag + 4].copy_from_slice(b"free");
    // All data offsets, lengths and compressed samples are unchanged. Only the
    // unconsumed metadata tag differs in the private decoder view, never in the wire.
    assert_eq!(&*parsed.bytes, decoder.as_slice());
    assert_eq!(parsed.data_base64.as_ref(), b64(&original));
    assert_eq!(serde_json::to_value(&parsed).unwrap(), src);
    let h = Owner::new(json!({"type":"media","label":"Silent","source":src}));
    assert_eq!(h.read()["widget"]["source"], src);
    for p in [
        json!({"source":source(true)}),
        json!({"source":{"mime":"video/mp4","data_base64":"file:movie.mp4"}}),
        json!({"source":"/a/clip.mp4"}),
        json!({"duration_ms":42}),
        json!({"status":"playing"}),
        json!({"error":"forged"}),
        json!({"source":null,"transport":"playing"}),
    ] {
        h.rejected(p)
    }
    assert_eq!(h.p(json!({"transport":"playing"})), OK);
    assert_eq!(h.read()["widget"]["status"], "unloaded");
    assert_eq!(h.p(json!({"source":null})), OK);
    assert_eq!(h.read()["widget"]["transport"], "stopped");
    let previous = h.read();
    assert_ne!(
        h.load(json!({"type":"media","label":"Auto","source":src,"transport":"playing"})),
        OK
    );
    assert_eq!(previous, h.read());
}
#[cfg(any(windows, target_os = "linux"))]
#[test]
fn rich_fifo_receipts_only_on_commits_source_identity_and_visibility_failure() {
    let _guard = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Owner::new(json!({"type":"media","label":"Video","source":source(false)}));
    let scope = unsafe { &*h.h }.open_gui().unwrap();
    let gui = scope.client();
    let state = || gui.snapshot(None).unwrap().unwrap();
    let s = state();
    let actual = || {
        let s = state();
        let crate::controls::Spec::Media(m) =
            s.tree.children[0].widget.as_ref().unwrap().spec.as_ref()
        else {
            panic!()
        };
        m.source.as_ref().unwrap().clone()
    };
    let ptr = actual();
    let g = |rev, v| gui.control_gesture(s.stamp, "w", rev, Gesture::Rich(v));
    assert_eq!(
        g(
            1,
            Input::MediaTransport {
                transport: Transport::Playing,
                position_ms: 0
            }
        ),
        Ok(2)
    );
    assert!(std::sync::Arc::ptr_eq(&ptr, &actual()));
    assert_eq!(
        g(
            2,
            Input::MediaObserved {
                status: MediaStatus::Playing,
                duration_ms: Some(5000),
                position_ms: 0,
                error: None
            }
        ),
        Ok(3)
    );
    assert_eq!(
        g(
            3,
            Input::MediaObserved {
                status: MediaStatus::Playing,
                duration_ms: Some(5000),
                position_ms: 290,
                error: None
            }
        ),
        Ok(3)
    );
    assert_eq!(h.read()["widget"]["position_ms"], 0);
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.h, c"w".as_ptr(), 0) },
        OK
    );
    let hidden = h.read();
    assert_eq!(hidden["widget"]["transport"], "paused");
    assert_eq!(h.at(&hidden, json!({"transport":"playing"})), STALE);
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.h, c"w".as_ptr(), 1) },
        OK
    );
    assert_eq!(g(3, Input::MediaSeek { position_ms: 200 }), Err(STALE));
    assert_eq!(h.read()["widget"]["transport"], "paused");
    drop(scope);
    let h = Owner::new(json!({"type":"code_editor","label":"Edit","text":"old"}));
    let scope = unsafe { &*h.h }.open_gui().unwrap();
    let gui = scope.client();
    let s = gui.snapshot(None).unwrap().unwrap();
    let edit = || {
        Gesture::Rich(Input::EditorCommit {
            text: "x\u{1f642}".into(),
            selection: Selection {
                anchor: 3,
                focus: 1,
            },
        })
    };
    assert_eq!(gui.control_gesture(s.stamp, "w", 1, edit()), Ok(2));
    assert_eq!(gui.control_gesture(s.stamp, "w", 1, edit()), Err(STALE));
    assert_eq!(gui.control_gesture(s.stamp, "w", 2, edit()), Ok(2));
    assert_eq!(h.p(json!({"read_only":true})), OK);
    assert_eq!(gui.control_gesture(s.stamp, "w", 3, edit()), Err(STALE));
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn aggregate_receipt_budget_rejects_small_delta_and_native_graph_selection_atomically() {
    // All three replacements fit independently. The final combined descriptor does not.
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let label = "a".repeat(4000);
    let mut nodes = vec![node("a"), node("b")];
    nodes.extend((0..3150).map(|i| json!({"key":format!("n{i}"),"label":label,"x":1.0,"y":1.0})));
    let keys: Vec<_> = (0..4096)
        .map(|i| format!("e{i:04}{}", "x".repeat(507)))
        .collect();
    let edges: Vec<_> = keys.iter().map(|k| edge(k, "a", "b")).collect();
    let h = Owner::new(
        json!({"type":"node_graph","label":"Receiptable","allow_parallel_edges":true,"nodes":nodes}),
    );
    let v = h.read();
    assert_eq!(h.at(&v, json!({"edges":edges})), OK);
    let before = h.read();
    assert!(serde_json::to_vec(&before).unwrap().len() < crate::MAX_INPUT_BYTES);
    let mut candidate = before.clone();
    candidate["widget"]["selected_edges"] = json!(keys);
    assert!(serde_json::to_vec(&candidate).unwrap().len() >= crate::MAX_INPUT_BYTES);
    drop(candidate);
    assert_eq!(h.at(&before, json!({"selected_edges":keys})), OUT_OF_RANGE);
    let scope = unsafe { &*h.h }.open_gui().unwrap();
    let gui = scope.client();
    let stamp = gui.snapshot(None).unwrap().unwrap().stamp;
    assert_eq!(
        gui.control_gesture(
            stamp,
            "w",
            2,
            Gesture::Rich(Input::GraphSelect {
                nodes: vec![],
                edges: keys
            })
        ),
        Err(OUT_OF_RANGE)
    );
    assert_eq!(h.read(), before);
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn same_decoder_terminal_observation_settles_each_explicit_play_request() {
    let _hold = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let h = Owner::new(json!({"type":"media","label":"Retry","source":source(false)}));
    let scope = unsafe { &*h.h }.open_gui().unwrap();
    let gui = scope.client();
    let stamp = gui.snapshot(None).unwrap().unwrap().stamp;
    let mut revision = 1;
    for status in [
        MediaStatus::Error,
        MediaStatus::Error,
        MediaStatus::Ended,
        MediaStatus::Ended,
        MediaStatus::Paused,
        MediaStatus::Paused,
    ] {
        let play = Gesture::Rich(Input::MediaTransport {
            transport: Transport::Playing,
            position_ms: 0,
        });
        assert_eq!(
            gui.control_gesture(stamp, "w", revision, play),
            Ok(revision + 1)
        );
        revision += 1;
        let observe = || {
            Gesture::Rich(Input::MediaObserved {
                status,
                duration_ms: None,
                position_ms: 0,
                error: (status == MediaStatus::Error).then(|| "Decoder unavailable".into()),
            })
        };
        assert_eq!(
            gui.control_gesture(stamp, "w", revision, observe()),
            Ok(revision + 1)
        );
        revision += 1;
        assert_eq!(
            h.read()["widget"]["transport"],
            if status == MediaStatus::Paused {
                "paused"
            } else {
                "stopped"
            }
        );
        assert_eq!(
            gui.control_gesture(stamp, "w", revision, observe()),
            Ok(revision)
        ); // duplicate without a new command stays silent
    }
}
