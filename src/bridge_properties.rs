// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Deterministic API/property tests. All ABI pointers name live, accessible storage.
//! Inputs are ordinary bounded malformed documents or authored state traces.

use super::*;
use serde::Serialize;
use serde_json::{json, Value};
use std::cell::RefCell;
use std::fs;
use std::ptr::null_mut;

const SEEDS: [u64; 3] = [
    0x273b_af41_7c19_2e01,
    0x07d4_8a66_e530_f92b,
    0xb5c8_620a_3118_ead7,
];
const JSON_CASES: usize = 96;
const TRACE_STEPS: usize = 256;

struct Samples(u64);
impl Samples {
    fn number(&mut self, n: usize) -> usize {
        let mut v = self.0;
        v ^= v << 13;
        v ^= v >> 7;
        v ^= v << 17;
        self.0 = v;
        (v % n as u64) as usize
    }
    fn text(&mut self) -> String {
        const PARTS: &[&str] = &[
            "a",
            "ñ",
            "Я",
            "😀",
            "е\u{301}",
            " 中",
            "\"",
            "\\",
            "\t",
            "\n",
        ];
        let mut output = String::new();
        for _ in 0..self.number(7) {
            output.push_str(PARTS[self.number(PARTS.len())]);
        }
        output
    }
}

fn c(s: &str) -> CString {
    CString::new(s).unwrap()
}

#[derive(Debug, PartialEq, Eq)]
struct Event(String, String, String);
extern "C" fn record(
    user: *mut c_void,
    name: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    // Don't assert or unwind inside the foreign callback. The body is checked by the test.
    let log = unsafe { &*user.cast::<RefCell<Vec<Event>>>() };
    fn copy(p: *const c_char) -> String {
        if p.is_null() {
            "<null>".into()
        } else {
            unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
        }
    }
    log.borrow_mut()
        .push(Event(copy(name), copy(kind), copy(payload)));
}

struct Harness {
    host: *mut RuneHost,
    log: Box<RefCell<Vec<Event>>>,
}
impl Harness {
    fn new() -> Self {
        let mut log = Box::new(RefCell::new(Vec::new()));
        let host = rune_host_create(Some(record), (&mut *log as *mut RefCell<Vec<Event>>).cast());
        assert!(!host.is_null());
        Self { host, log }
    }
    fn load(&self, tree: &Value) -> Code {
        self.load_raw(&c(&tree.to_string()))
    }
    fn load_raw(&self, bytes: &CStr) -> Code {
        unsafe { rune_bridge_load_tree(self.host, bytes.as_ptr()) }
    }
    fn patch_edit(&self, patch: &Value) -> Code {
        unsafe {
            rune_bridge_patch_edit(self.host, c"field".as_ptr(), c(&patch.to_string()).as_ptr())
        }
    }
    fn edit(&self, text: &str, caret: u32) -> Code {
        unsafe { rune_bridge_edit_input(self.host, c"field".as_ptr(), c(text).as_ptr(), caret) }
    }
    fn patch_rows(&self, rows: &Value) -> Code {
        unsafe {
            rune_bridge_patch_list_items(
                self.host,
                c"choices".as_ptr(),
                c(&rows.to_string()).as_ptr(),
            )
        }
    }
    fn select(&self, index: usize) -> Code {
        unsafe {
            rune_bridge_select_item(self.host, c"choices".as_ptr(), index.try_into().unwrap())
        }
    }
    fn render(&self, w: u32, h: u32, path: &std::path::Path) -> Code {
        unsafe {
            rune_bridge_render_headless_png(self.host, w, h, c(path.to_str().unwrap()).as_ptr())
        }
    }
    fn state(&self, case: &str) -> Value {
        let mut required = 0;
        unsafe {
            assert_eq!(
                rune_bridge_get_edit(self.host, c"field".as_ptr(), null_mut(), 0, &mut required),
                OK,
                "{case}"
            );
            assert!(required > 1, "{case}: missing JSON");
            let mut out = vec![0u8; required as usize + 1];
            out[required as usize] = 0xa5;
            assert_eq!(
                rune_bridge_get_edit(
                    self.host,
                    c"field".as_ptr(),
                    out.as_mut_ptr().cast(),
                    required,
                    &mut required
                ),
                OK,
                "{case}"
            );
            assert_eq!(
                out[required as usize], 0xa5,
                "{case}: overran reported size"
            );
            assert_eq!(out[required as usize - 1], 0, "{case}: no NUL terminator");
            let exact = CStr::from_ptr(out.as_ptr().cast()).to_bytes();
            assert_eq!(
                exact.len() + 1,
                required as usize,
                "{case}: incorrect byte count"
            );
            serde_json::from_slice(exact).unwrap()
        }
    }
    fn rows(&self) -> (Option<usize>, Vec<Row>) {
        // There is no public list query. Read the completed state without mutation
        // to cross-check primary index and all flags in the reference machine.
        let host = unsafe { &*self.host };
        host.run(|s| {
            let list = s.node("choices", false)?;
            let primary = list.selected_index.and_then(|i| usize::try_from(i).ok());
            let items = list
                .items
                .iter()
                .map(|r| Row {
                    key: r.key.clone(),
                    text: r.text.clone(),
                    enabled: r.enabled,
                    selected: r.selected,
                })
                .collect();
            Ok((primary, items))
        })
        .unwrap()
    }
    fn expect_event(&self, event: Option<(&str, &str, Value)>, case: &str) {
        let calls = self.log.take();
        match event {
            Some((name, kind, payload)) => {
                assert_eq!(calls.len(), 1, "{case}: {calls:?}");
                assert_eq!(
                    (calls[0].0.as_str(), calls[0].1.as_str()),
                    (name, kind),
                    "{case}"
                );
                assert_eq!(
                    serde_json::from_str::<Value>(&calls[0].2).unwrap(),
                    payload,
                    "{case}"
                );
            }
            None => assert!(calls.is_empty(), "{case}: unexpected {calls:?}"),
        }
    }
}
impl Drop for Harness {
    fn drop(&mut self) {
        assert_eq!(unsafe { rune_host_destroy(self.host) }, crate::OK);
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
struct Row {
    key: String,
    text: String,
    enabled: bool,
    selected: bool,
}

fn sample_rows(rng: &mut Samples) -> Vec<Row> {
    let count = rng.number(6);
    (0..count)
        .map(|i| Row {
            key: format!("k/{i}/{}", rng.number(8)),
            text: rng.text(),
            enabled: rng.number(4) != 0,
            selected: rng.number(4) == 0,
        })
        .collect()
}

fn tree(text: &str, rows: &[Row]) -> Value {
    json!({"name":"form","kind":"form","w":160,"h":120,"children":[
        {"name":"field","kind":"edit","w":110,"h":28,"text":text},
        {"name":"go","kind":"button","y":35,"w":50,"h":28,"text":"OK"},
        {"name":"choices","kind":"list","y":68,"w":110,"h":52,"items":rows}
    ]})
}

fn trunc_doc(mut input: String, count: usize) -> CString {
    for _ in 0..count {
        input.pop();
    } // remove whole UTF-8 characters
    c(&input)
}

#[test]
fn seeded_malformed_snapshots_leave_current_state_recoverable() {
    for seed in SEEDS {
        let h = Harness::new();
        let mut rng = Samples(seed);
        let mut text = rng.text();
        let mut rows = sample_rows(&mut rng);
        assert_eq!(h.load(&tree(&text, &rows)), OK);
        let mut offset = 0;
        for case in 0..JSON_CASES {
            if case % 12 == 0 {
                offset = rng.number(12);
            }
            let mode = (case + offset) % 12;
            let mut candidate = tree(&rng.text(), &sample_rows(&mut rng));
            let (bytes, code) = match mode {
                0 => (
                    CString::new(vec![b'{', b'"', 0x80 + rng.number(64) as u8, b'"', b'}'])
                        .unwrap(),
                    BAD_UTF8,
                ),
                1 => (
                    trunc_doc(candidate.to_string(), rng.number(7) + 1),
                    INVALID_SCHEMA,
                ),
                2 => {
                    candidate["children"][0]["kind"] = json!("unknown-widget");
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                3 => {
                    candidate["children"][1]["name"] = json!("FiELD");
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                4 => {
                    candidate["children"][2]["selected_index"] = json!(100 + rng.number(6));
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                5 => {
                    candidate["children"][1]["name"] = json!("\u{0000}");
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                6 => {
                    candidate["children"][0]["w"] = json!(-1i32 - rng.number(300) as i32);
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                7 => {
                    candidate["children"][0]["font_size"] = json!(257 + rng.number(300));
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                8 => {
                    candidate["children"][2]["items"] =
                        json!([{"key":"dup","text":"a"},{"key":"dup","text":"б"}]);
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                9 => (
                    c(r#"{"name":"bad","kind":"form","x":1e300}"#),
                    INVALID_SCHEMA,
                ),
                10 => {
                    candidate["children"] = json!({"one":true});
                    (c(&candidate.to_string()), INVALID_SCHEMA)
                }
                _ => (c("[null]"), INVALID_SCHEMA),
            };
            let context = format!("schema seed={seed:016x} case={case} mode={mode}");
            let before = h.state(&context);
            assert_eq!(h.load_raw(&bytes), code, "{context}: {bytes:?}");
            assert_eq!(
                h.state(&context),
                before,
                "{context}: rejected load mutated edit"
            );
            assert_eq!(h.rows().1, rows, "{context}: rejected load mutated list");
            h.expect_event(None, &context);

            // The very next valid load and query must succeed; don't recreate h to mask
            // any poisoned state, stale revision, or accidental terminal worker.
            text = rng.text();
            rows = sample_rows(&mut rng);
            assert_eq!(h.load(&tree(&text, &rows)), OK, "{context}: recovery");
            assert_eq!(
                h.state(&context),
                json!({"rev":0,"text":text,"caret":text.chars().count(),"error":null}),
                "{context}"
            );
        }
    }
}

struct Reference {
    enabled: bool,
    text: String,
    caret: usize,
    rev: u64,
    error: Option<String>,
    rows: Vec<Row>,
    primary: Option<usize>,
}
impl Reference {
    fn new(text: String, rows: Vec<Row>) -> Self {
        let primary = rows.iter().position(|r| r.selected);
        let caret = text.chars().count();
        Self {
            enabled: true,
            text,
            caret,
            rev: 0,
            error: None,
            rows,
            primary,
        }
    }
    fn snapshot(&self) -> Value {
        json!({"text":self.text,"caret":self.caret,"rev":self.rev,"error":self.error})
    }
    fn change(&mut self, text: String, caret: Option<usize>, rev: u64, error: Option<String>) {
        let size = text.chars().count();
        self.text = text;
        self.caret = caret.unwrap_or(self.caret).min(size);
        self.rev = rev;
        self.error = error;
    }
}

#[test]
fn seeded_action_traces_match_reference_and_callback_contract() {
    const MODES: usize = 16;
    for seed in SEEDS {
        let mut rng = Samples(seed);
        let h = Harness::new();
        let mut oracle = Reference::new(rng.text(), sample_rows(&mut rng));
        assert_eq!(h.load(&tree(&oracle.text, &oracle.rows)), OK);
        let mut offset = 0;
        for step in 0..TRACE_STEPS {
            // Every block of sixteen steps visits every mutation/error family.
            if step % MODES == 0 {
                offset = rng.number(MODES);
            }
            let mode = (step + offset) % MODES;
            let context = format!("trace seed={seed:016x} step={step} mode={mode}");
            let text = rng.text();
            let caret = rng.number(20);
            let mut event = None;
            let (actual, want) = match mode {
                0 | 15 => {
                    let actual = h.edit(&text, caret as u32);
                    if oracle.enabled {
                        oracle.change(text, Some(caret), oracle.rev + 1, None);
                        event = Some((
                            "field",
                            "change",
                            json!({"rev":oracle.rev,"text":oracle.text,"caret":oracle.caret}),
                        ));
                        (actual, OK)
                    } else {
                        (actual, UNKNOWN_CONTROL)
                    }
                }
                1 | 2 | 4 => {
                    let force = mode == 4;
                    let wire_rev = if force {
                        0
                    } else if mode == 1 {
                        oracle.rev
                    } else {
                        oracle.rev + 1 + rng.number(7) as u64
                    };
                    let next_rev = if force { oracle.rev + 1 } else { wire_rev };
                    let caret = (rng.number(2) == 0).then_some(caret);
                    let error = (rng.number(2) == 0).then(|| "needs review".to_owned());
                    let actual = h.patch_edit(&json!({"rev":wire_rev,"text":text,"caret":caret,"force":force,"error":error}));
                    oracle.change(text, caret, next_rev, error);
                    (actual, OK)
                }
                3 => {
                    if oracle.rev == 0 {
                        assert_eq!(
                            h.patch_edit(&json!({"rev":1,"text":oracle.text,"caret":oracle.caret})),
                            OK,
                            "{context}: setup"
                        );
                        oracle.rev = 1;
                    }
                    (
                        h.patch_edit(&json!({"rev":oracle.rev-1,"text":text,"reset_undo":true})),
                        STALE,
                    )
                }
                5 => {
                    let rc = unsafe {
                        rune_bridge_push_text(h.host, c"field".as_ptr(), c(&text).as_ptr())
                    };
                    oracle.change(text, None, oracle.rev + 1, None);
                    (rc, OK)
                }
                6 => {
                    oracle = Reference::new(text, sample_rows(&mut rng));
                    (h.load(&tree(&oracle.text, &oracle.rows)), OK)
                }
                7 => {
                    oracle.enabled = !oracle.enabled;
                    (
                        unsafe {
                            rune_bridge_set_enabled(
                                h.host,
                                c"form".as_ptr(),
                                u32::from(oracle.enabled),
                            )
                        },
                        OK,
                    )
                }
                8 => {
                    if oracle.enabled {
                        event = Some(("go", "press", json!({})));
                    }
                    (
                        unsafe { rune_bridge_press(h.host, c"go".as_ptr()) },
                        if oracle.enabled { OK } else { UNKNOWN_CONTROL },
                    )
                }
                9 => {
                    oracle.rows = sample_rows(&mut rng);
                    oracle.primary = oracle.rows.iter().position(|r| r.selected);
                    (h.patch_rows(&json!(oracle.rows)), OK)
                }
                10 | 11 => {
                    let index = if mode == 10 && !oracle.rows.is_empty() {
                        rng.number(oracle.rows.len())
                    } else {
                        oracle.rows.len() + rng.number(3)
                    };
                    let want = if !oracle.enabled {
                        UNKNOWN_CONTROL
                    } else {
                        match oracle.rows.get(index) {
                            None => OUT_OF_RANGE,
                            Some(row) if !row.enabled => UNKNOWN_CONTROL,
                            Some(row) => {
                                event = Some((
                                    "choices",
                                    "select",
                                    json!({"index":index,"key":row.key,"text":row.text}),
                                ));
                                for (i, item) in oracle.rows.iter_mut().enumerate() {
                                    item.selected = i == index;
                                }
                                oracle.primary = Some(index);
                                OK
                            }
                        }
                    };
                    (h.select(index), want)
                }
                12 => (
                    h.patch_rows(&json!([{"key":"  ","text":text}])),
                    INVALID_SCHEMA,
                ),
                13 => (
                    h.patch_edit(&json!({"rev":oracle.rev,"text":false})),
                    INVALID_SCHEMA,
                ),
                _ => (
                    unsafe { rune_bridge_select_item(h.host, c"field".as_ptr(), 0) },
                    UNKNOWN_CONTROL,
                ),
            };
            assert_eq!(actual, want, "{context}");
            assert_eq!(
                h.state(&context),
                oracle.snapshot(),
                "{context}: edit state"
            );
            assert_eq!(
                h.rows(),
                (oracle.primary, oracle.rows.clone()),
                "{context}: list state"
            );
            h.expect_event(event, &context);
        }
    }
}

#[test]
fn bounded_get_edit_sizes_never_truncate_or_overrun() {
    let h = Harness::new();
    for seed in SEEDS {
        let mut rng = Samples(seed);
        for case in 0..24 {
            let context = format!("buffer seed={seed:016x} case={case}");
            assert_eq!(h.load(&tree(&rng.text(), &[])), OK);
            let mut needed = 0;
            unsafe {
                assert_eq!(
                    rune_bridge_get_edit(h.host, c"field".as_ptr(), null_mut(), 0, &mut needed),
                    OK
                );
                let mut out = vec![0xa7u8; needed as usize + 2];
                let cap = rng.number(needed as usize) as u32;
                let mut again = 0;
                assert_eq!(
                    rune_bridge_get_edit(
                        h.host,
                        c"field".as_ptr(),
                        out.as_mut_ptr().cast(),
                        cap,
                        &mut again
                    ),
                    BUFFER_SHORT,
                    "{context}"
                );
                assert_eq!(again, needed, "{context}");
                assert!(
                    out.iter().all(|b| *b == 0xa7),
                    "{context}: short buffer changed"
                );
            }
            let _ = h.state(&context);
        }
    }
}

#[test]
fn revision_limit_rejects_all_increment_paths_without_losing_state() {
    let h = Harness::new();
    assert_eq!(h.load(&tree("separate", &[])), OK);
    assert_eq!(
        h.patch_edit(&json!({"rev":u64::MAX-1,"text":"unchanged","caret":2,"error":"keep"})),
        OK
    );
    let before = h.state("before reserved MAX");
    assert_eq!(h.edit("not accepted", 3), OUT_OF_RANGE);
    assert_eq!(
        h.patch_edit(&json!({"rev":0,"force":true,"text":"not accepted"})),
        OUT_OF_RANGE
    );
    assert_eq!(
        unsafe { rune_bridge_push_text(h.host, c"field".as_ptr(), c"not accepted".as_ptr()) },
        OUT_OF_RANGE
    );
    assert_eq!(
        h.patch_edit(&json!({"rev":u64::MAX,"text":"not accepted"})),
        OUT_OF_RANGE
    );
    h.expect_event(None, "exhausted revision");
    assert_eq!(h.state("after refused operations"), before);
    assert_eq!(
        h.patch_edit(&json!({"rev":u64::MAX-1,"text":"same revision correction"})),
        OK
    );
    assert_eq!(h.load(&tree("new snapshot", &[])), OK);
    assert_eq!(h.edit("again", 21), OK);
    assert_eq!(h.state("new history")["rev"], 1);
}

#[test]
fn png_rejection_preserves_existing_file_and_leaves_no_temporary_artifacts() {
    let h = Harness::new();
    let dir = tempfile::tempdir().unwrap();
    let ok = dir.path().join("проверка.png");
    let occupied = dir.path().join("occupied.png");
    fs::create_dir(&occupied).unwrap();
    fs::write(&ok, "previous complete output").unwrap();
    assert_eq!(h.render(160, 120, &ok), UNKNOWN_CONTROL);
    assert_eq!(h.load(&tree("test", &[])), OK);
    for (w, he) in [(0, 1), (u32::MAX, 300), (8192, 8192)] {
        assert_eq!(h.render(w, he, &ok), OUT_OF_RANGE);
        assert_eq!(fs::read_to_string(&ok).unwrap(), "previous complete output");
    }
    assert_eq!(h.render(160, 120, &occupied), IO_ERROR);
    assert!(occupied.is_dir());
    assert_eq!(
        h.render(160, 120, &dir.path().join("missing/preview.png")),
        IO_ERROR
    );
    assert_eq!(
        fs::read_dir(dir.path()).unwrap().count(),
        2,
        "failed writes must not leave temp files"
    );
    assert_eq!(h.render(160, 120, &ok), OK);
    let mut result = png::Decoder::new(fs::File::open(ok).unwrap())
        .read_info()
        .unwrap();
    let mut pixels = vec![0; result.output_buffer_size()];
    let info = result.next_frame(&mut pixels).unwrap();
    assert_eq!((info.width, info.height), (160, 120));
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 2);
}

#[test]
fn worker_drops_waiters_and_fresh_host_works_after_a_test_only_internal_failure() {
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let host = RuneHost::start(None, null_mut()).unwrap();
        assert_eq!(
            host.run::<()>(|_| panic!("test-only worker fault")),
            Err(HOST_ERROR)
        );
        assert_eq!(host.run(|_| Ok(())), Err(HOST_ERROR));
        drop(host);
        let h = Harness::new();
        assert_eq!(h.load(&tree("after", &[])), OK);
        assert_eq!(h.state("fresh worker")["text"], "after");
        tx.send(()).unwrap();
    });
    rx.recv_timeout(std::time::Duration::from_secs(5))
        .expect("an internal failure must release pending callers and permit a fresh host");
}

#[test]
fn replacing_a_scrolled_list_with_fewer_rows_paints_its_remaining_content() {
    let h = Harness::new();
    // Compare scroll snapshots, not the initial asynchronous Linux desktop answer.
    assert_eq!(unsafe { rune_bridge_set_theme_v1(h.host, 2) }, OK);
    let dir = tempfile::tempdir().unwrap();
    let dest = dir.path().join("list.png");
    let new_rows = vec![Row {
        key: "remaining".into(),
        text: "Осталась".into(),
        enabled: true,
        selected: true,
    }];
    let old_rows: Vec<_> = (0..20)
        .map(|i| Row {
            key: format!("old{i}"),
            text: format!("Row {i}"),
            enabled: true,
            selected: false,
        })
        .collect();
    for axis in ["x", "y"] {
        let mut doc = tree("", &old_rows);
        let list = &mut doc["children"][2];
        list["axis"] = json!(axis);
        list["item_height"] = json!(24);
        list[if axis == "x" { "scroll_x" } else { "scroll_y" }] = json!(320.0);
        assert_eq!(h.load(&doc), OK);
        assert_eq!(h.patch_rows(&json!(new_rows)), OK);
        assert_eq!(h.render(160, 120, &dest), OK);
        let actual = fs::read(&dest).unwrap();
        assert_eq!(h.patch_rows(&json!([])), OK);
        assert_eq!(h.render(160, 120, &dest), OK);
        assert_ne!(
            actual,
            fs::read(&dest).unwrap(),
            "{axis}: remaining row disappeared"
        );

        let list = &mut doc["children"][2];
        list[if axis == "x" { "scroll_x" } else { "scroll_y" }] = json!(0.0);
        list["items"] = json!(new_rows);
        assert_eq!(h.load(&doc), OK);
        assert_eq!(h.render(160, 120, &dest), OK);
        assert_eq!(
            actual,
            fs::read(&dest).unwrap(),
            "{axis}: clamped snapshot differs from a fresh viewport"
        );
    }
}
