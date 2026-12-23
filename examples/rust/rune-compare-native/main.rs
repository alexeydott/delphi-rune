// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#![cfg_attr(all(windows, not(test)), windows_subsystem = "windows")]

//! Independent, native Rune renderer benchmark. All interaction is routed by Rune itself.
//! No process-local synthetic click, timer-driven paint or disk I/O in measured callbacks.
use rune::{
    el, text, Align, AppSpec, Color, CpuFirst, Cursor, Cx, El, FrameOutcome, ScrollSpec, TextStyle,
};
use rune_kit_core::{Kit, ScrollBar, ScrollBarStyle};
use std::{
    cell::{Cell, RefCell},
    ffi::OsString,
    fs::File,
    io::{self, BufWriter, Write},
    path::PathBuf,
    rc::Rc,
    time::Instant,
};

use rune_frame_meter as live;

const ROWS: usize = 40;
const COLS: usize = 20;
const N: usize = ROWS * COLS;
const VISIBLE_AT_BASE: usize = 400;
const BACK: u32 = 0x151A22;
const INK: u32 = 0xE9EFF8;
const TITLE: &str = "Rune Compare - Rune";
const SCROLL: &str = "BenchScroll";

#[link(name = "kernel32")]
extern "system" {
    fn QueryPerformanceCounter(value: *mut i64) -> i32;
    fn QueryPerformanceFrequency(value: *mut i64) -> i32;
}
fn tick() -> i64 {
    let mut n = 0;
    unsafe {
        QueryPerformanceCounter(&mut n);
    }
    n
}
#[derive(Clone, Copy)]
struct Clock {
    freq: i64,
    point: Instant,
    midpoint: i64,
    width: i64,
}
impl Clock {
    fn new() -> io::Result<Self> {
        let mut freq = 0;
        if unsafe { QueryPerformanceFrequency(&mut freq) } == 0 || freq <= 0 {
            return Err(io::Error::last_os_error());
        }
        let mut c = Self {
            freq,
            point: Instant::now(),
            midpoint: 0,
            width: i64::MAX,
        };
        for _ in 0..32 {
            let lo = tick();
            let p = Instant::now();
            let hi = tick();
            if hi - lo < c.width {
                c.point = p;
                c.midpoint = lo + (hi - lo) / 2;
                c.width = hi - lo;
            }
        }
        Ok(c)
    }
    fn at(&self, p: Instant) -> i64 {
        let f = |d: std::time::Duration| {
            ((d.as_nanos() * self.freq as u128 + 500_000_000) / 1_000_000_000) as i64
        };
        if p >= self.point {
            self.midpoint + f(p - self.point)
        } else {
            self.midpoint - f(self.point - p)
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Geometry {
    w: u32,
    h: u32,
    dpi: u32,
}
#[derive(Debug)]
enum Row {
    Build(i64, i64),
    Model(i64, i64),
    Op(u64, &'static str, usize, i64, i64),
    Frame(u64, i64, Geometry, Option<f64>, u64),
    Geometry(i64, Geometry),
    Scroll(i64, f64),
    Backend(i64, String),
    Attempt(u64, &'static str, i64),
    Unmatched(&'static str),
}
#[derive(Clone)]
struct Trace {
    rows: Rc<RefCell<Vec<Row>>>,
    enabled: bool,
    scene_seq: Rc<Cell<u64>>,
    first: Rc<Cell<bool>>,
}
impl Trace {
    fn new() -> Self {
        Self {
            rows: Rc::new(RefCell::new(Vec::with_capacity(4096))),
            enabled: true,
            scene_seq: Rc::new(Cell::new(0)),
            first: Rc::new(Cell::new(true)),
        }
    }
    fn disabled() -> Self {
        Self {
            rows: Rc::new(RefCell::new(Vec::new())),
            enabled: false,
            scene_seq: Rc::new(Cell::new(0)),
            first: Rc::new(Cell::new(true)),
        }
    }
    fn record(&self, r: Row) {
        if self.enabled {
            self.rows.borrow_mut().push(r);
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Profile {
    Labels,
    Tiles,
}
impl Profile {
    fn name(self) -> &'static str {
        match self {
            Self::Labels => "labels",
            Self::Tiles => "tiles",
        }
    }
}
const TILE_A: u32 = 0x294562;
const TILE_B: u32 = 0x39516c;
struct Item {
    fill: u32,
    key: String,
    value: String,
}
struct Scene {
    profile: Profile,
    items: Vec<Item>,
    seq: u64,
    marker: String,
    trace: Trace,
    live: Option<Rc<live::Live>>,
}
fn name_pair(i: usize) -> Item {
    Item {
        fill: TILE_A,
        key: format!("BenchCell{i:04}"),
        value: format!("A{i:04}"),
    }
}
fn plan(seq: u64) -> (&'static str, usize) {
    match (seq - 1) % 4 {
        0 => ("single", 1),
        1 => ("dirty1", VISIBLE_AT_BASE / 100),
        2 => ("dirty10", VISIBLE_AT_BASE / 10),
        _ => ("dirty100", VISIBLE_AT_BASE),
    }
}
impl Scene {
    fn new(trace: Trace, profile: Profile) -> Self {
        let begin = tick();
        let items = (0..N).map(name_pair).collect();
        let s = Self {
            profile,
            items,
            seq: 0,
            marker: "0".into(),
            trace,
            live: None,
        };
        s.trace.record(Row::Model(begin, tick()));
        s
    }
    fn step(&mut self) {
        let begin = tick();
        self.seq += 1;
        let (kind, count) = plan(self.seq);
        for item in &mut self.items[..count] {
            match self.profile {
                Profile::Labels => {
                    let p = if item.value.starts_with('A') {
                        "B"
                    } else {
                        "A"
                    };
                    item.value.replace_range(0..1, p);
                }
                Profile::Tiles => {
                    item.fill = if item.fill == TILE_A { TILE_B } else { TILE_A };
                }
            }
        }
        self.marker.clear();
        use std::fmt::Write;
        write!(&mut self.marker, "{}", self.seq).unwrap();
        let end = tick();
        self.trace
            .record(Row::Op(self.seq, kind, count, begin, end));
    }
}
fn caption(s: &str, w: f32, font: f32) -> El {
    text(s.to_owned())
        .font(TextStyle::new(font, 400.0))
        .color(Color::srgb(INK))
        .w(w)
        .truncate()
}
fn label(key: &str, s: &str, x: f32, y: f32, w: f32, h: f32, font: f32) -> El {
    el().key(key.to_owned())
        .absolute(x, y)
        .size(w, h)
        .clip_rounded(0.)
        .center_y()
        .child(caption(s, w, font))
}
fn view(s: &Scene, cx: &mut Cx<Scene>) -> El {
    let first = s.trace.first.get();
    let began = if first { tick() } else { 0 };
    let (cw, ch) = cx.window_size();
    let vw = (cw - 40.).max(1.);
    let vh = (ch - 120.).max(1.);
    // Geometry is physical-size comparable at the same DPI. Tiles occupy the
    // entire 880 x 480 grid ROI. Label ink damage is NOT the cell bounding area.
    let (width_cell, height_cell) = match s.profile {
        Profile::Labels => (40., 20.),
        Profile::Tiles => (44., 24.),
    };
    let width = vw.max(10. + 44. * (COLS - 1) as f32 + width_cell);
    let height = vh.max(24. * (ROWS - 1) as f32 + height_cell);
    let mut body = el().size(width, height).min_w(width).min_h(height);
    for (i, c) in s.items.iter().enumerate() {
        let x = 10. + 44. * (i % COLS) as f32;
        let y = 24. * (i / COLS) as f32;
        let element = match s.profile {
            Profile::Labels => label(&c.key, &c.value, x, y, width_cell, height_cell, 11.),
            Profile::Tiles => el()
                .key(c.key.clone())
                .absolute(x, y)
                .size(width_cell, height_cell)
                .fill(Color::srgb(c.fill)),
        };
        body = body.child(element);
    }
    let scroll = el()
        .key(SCROLL)
        .absolute(20., 80.)
        .size(vw, vh)
        .fill(Color::srgb(BACK))
        .scroll(ScrollSpec::default())
        .clip_rounded(0.)
        .child(body)
        .scroll_bar_styled(ScrollBarStyle::windows(&Kit::neutral(true)).inside().always_visible());
    let button = el()
        .key("BenchStep")
        .absolute(20., 16.)
        .size(112., 40.)
        .radius(6.)
        .fill(Color::srgb(0x315eab))
        .clip_rounded(6.)
        .center()
        .role("button")
        .label("Step")
        .focusable(true)
        .cursor(Cursor::Pointer)
        .focus_ring(2., 0., Color::srgb(0x8cbeff))
        .press_on_return()
        .hover_brightness(1.1)
        .press_brightness(0.9)
        .on_press(|s: &mut Scene| s.step())
        .child(caption("Step", 96., 13.).align(Align::Center));
    let mut tree = el()
        .w_full()
        .h_full()
        .fill(Color::srgb(BACK))
        .clip_rounded(0.)
        .child(button)
        .child(label("BenchSeq", &s.marker, 150., 16., 220., 30., 13.))
        .child(scroll);
    if let Some(live) = &s.live {
        let caption_text=live.caption();
        let load = el().key("BenchLoad").absolute(384.,16.).size(150.,40.)
            .radius(6.).fill(Color::srgb(0x315eab)).center().role("button")
            .label(caption_text).focusable(true).cursor(Cursor::Pointer)
            .on_press(|s: &mut Scene, tx: &mut rune::Tx| {
                if let Some(live)=&s.live { live.toggle(tx); }
            }).child(caption(caption_text,136.,13.).align(Align::Center));
        tree=tree.child(load).child(label("BenchInfo","Cycle: 1 / 4 / 40 / 400 cells | FPS in title",552.,16.,380.,30.,13.));
    }
    // This is the sequence of the returned tree (decimal visible marker), not the last input id.
    s.trace.scene_seq.set(s.seq);
    if first {
        s.trace.first.set(false);
        s.trace.record(Row::Build(began, tick()));
    }
    tree
}
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum RendererMode { Cpu, Gpu, Auto }

impl RendererMode {
    fn name(self) -> &'static str {
        match self { Self::Cpu => "cpu", Self::Gpu => "gpu", Self::Auto => "auto" }
    }
    fn policy(self) -> CpuFirst {
        match self { Self::Cpu => CpuFirst::Only, Self::Gpu => CpuFirst::Off, Self::Auto => CpuFirst::Auto }
    }
    fn configure(self) {
        std::env::set_var("RUNE_CPU_FIRST", match self {
            Self::Cpu => "only", Self::Gpu => "off", Self::Auto => "auto",
        });
        if self == Self::Cpu { std::env::remove_var("WGPU_ADAPTER_NAME"); }
    }
}

fn launch_options<I: IntoIterator<Item = OsString>>(args: I)
    -> Result<(RendererMode, Profile, Option<PathBuf>, bool), String> {
    let mut a = args.into_iter();
    let (mut mode, mut profile, mut path) = (None, None, None);
    let mut load=false;
    while let Some(arg) = a.next() {
        if let Some(renderer) = match arg.to_str() {
            Some("--cpu") => Some(RendererMode::Cpu),
            Some("--gpu") => Some(RendererMode::Gpu),
            Some("--auto") => Some(RendererMode::Auto),
            _ => None,
        } {
            if mode.replace(renderer).is_some() { return Err("choose exactly one of --cpu, --gpu, --auto".into()); }
        } else if arg == "--profile" && profile.is_none() {
            profile = Some(match a.next().and_then(|v| v.into_string().ok()).as_deref() {
                Some("tiles") => Profile::Tiles,
                Some("labels") => Profile::Labels,
                _ => return Err("--profile requires labels or tiles".into()),
            });
        } else if arg == "--load" && !load {
            load=true;
        } else if arg == "--trace" && path.is_none() {
            let p = PathBuf::from(a.next().ok_or("missing --trace path")?);
            if !p.is_absolute() { return Err("--trace must be an absolute path".into()); }
            path = Some(p);
        } else {
            return Err("usage: RuneCompareNative.exe [--cpu | --gpu | --auto] [--profile labels|tiles] [--load | --trace ABS_NEW.csv]".into());
        }
    }
    if load && path.is_some() { return Err("--load is interactive only; the timed driver supplies steps".into()); }
    Ok((mode.unwrap_or(RendererMode::Auto),profile.unwrap_or(Profile::Labels),path,load))
}
fn write_trace(file: File, t: &Trace, c: Clock, renderer: RendererMode, profile: Profile) -> io::Result<()> {
    let mut f = BufWriter::new(file);
    writeln!(f,"meta,mode,rune\nmeta,qpc_frequency,{}\nmeta,policy,{}\nmeta,qpc_calibration_span_ticks,{}\nmeta,build_scope,first_native_widget_tree",c.freq,renderer.name(),c.width)?;
    writeln!(
        f,
        "meta,profile,{}\nmeta,model_cells,800\nmeta,grid_roi_dip,880x480",
        profile.name()
    )?;
    writeln!(
        f,
        "meta,trace_row_bytes,{}\nmeta,trace_initial_capacity,4096\nmeta,trace_final_capacity,{}",
        std::mem::size_of::<Row>(),
        t.rows.borrow().capacity()
    )?;
    for r in t.rows.borrow().iter() {
        match r {
            Row::Build(b, e) => writeln!(f, "build,{b},{e},{N}")?,
            Row::Model(b, e) => writeln!(f, "model,{b},{e},{N}")?,
            Row::Op(s, k, n, b, e) => writeln!(f, "op,{s},{k},{n},{b},{e},0")?,
            Row::Frame(s, z, g, offset, host_seq) => {
                write!(f, "frame,{s},encoded,{z},{},{},{},", g.w, g.h, g.dpi)?;
                if let Some(y) = offset {
                    write!(f, "{y:.4}")?;
                }
                writeln!(f, ",{host_seq}")?;
            }
            Row::Geometry(z, g) => writeln!(f, "geometry,{z},{},{},{}", g.w, g.h, g.dpi)?,
            Row::Scroll(z, y) => writeln!(f, "scroll,{z},{y:.4}")?,
            Row::Backend(z, b) => writeln!(f, "backend,{z},\"{}\"", b.replace('"', "\"\""))?,
            Row::Attempt(host, k, z) => writeln!(f, "attempt,{host},{k},{z}")?,
            Row::Unmatched(e) => writeln!(f, "invalid,{e}")?,
        }
    }
    f.flush()
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let (renderer, profile, path, load) = launch_options(std::env::args_os().skip(1))?;
    renderer.configure();
    let file = path.as_ref().map(File::create_new).transpose()?;
    let clock = if file.is_some() { Some(Clock::new()?) } else { None };
    let t = if file.is_some() { Trace::new() } else { Trace::disabled() };
    let mut spec = AppSpec::without_init(TITLE, (960., 600.), view);
    let mut scene=Scene::new(t.clone(), profile);
    let live=if file.is_none() { Some(live::Live::new(TITLE.into(),load)) } else { None };
    scene.live=live.clone();
    if live.is_some() { spec.poll=Some(|scene,_,tx| {
        if scene.live.as_ref().is_some_and(|live| live.tick(tx)) {
            scene.step();
            true
        } else { false }
    }); }
    // Fixed benchmark scene and chrome: set the native policy on App, not AppSpec.
    let app = spec
        .with_state(scene)
        .color_scheme(rune::ColorScheme::Dark)
        .args([])
        .cpu_first(renderer.policy())
        .tab_visits_controls(true);
    // Manual mode deliberately does not install measurement observers and
    // never opens a trace file. It still runs the exact same scene and input.
    rune::orderly_exit();
    let Some(file) = file else {
        live.expect("interactive launch has observer").observe(app).try_run().map_err(|e| format!("native Rune window: {e}"))?;
        return Ok(());
    };
    let c = clock.expect("measurement file has a calibrated clock");
    let handle = app.handle();
    let staged = Rc::new(Cell::new(None::<(u64, i64, u64)>));
    let q = staged.clone();
    let check_join = staged.clone();
    let tr = t.clone();
    let dr = t.clone();
    let mut geometry = None;
    let mut scroll: Option<f64> = None;
    let mut tier = None;
    let mut tier_known_adapter = false;
    let result = app
        .on_frame_encoded(move |f| {
            let s = tr.scene_seq.get();
            let z = c.at(f.at());
            match f.outcome() {
                FrameOutcome::Drawn => {
                    if q.replace(Some((s, z, f.seq()))).is_some() {
                        tr.record(Row::Unmatched("encoded_without_drawn_hook"));
                    }
                }
                FrameOutcome::Skipped => tr.record(Row::Attempt(f.seq(), "skipped", z)),
                FrameOutcome::Unchanged => tr.record(Row::Attempt(f.seq(), "unchanged", z)),
                _ => tr.record(Row::Attempt(f.seq(), "unknown", z)),
            }
        })
        .on_frame_drawn(move |rt| {
            let Some((s, z, host_seq)) = staged.take() else {
                dr.record(Row::Unmatched("drawn_hook_without_encoded"));
                return;
            };
            let (w, h) = rt.window_viewport();
            let scale = rt.window_scale();
            let g = Geometry {
                w: (w * scale).round() as u32,
                h: (h * scale).round() as u32,
                dpi: (scale * 96.).round() as u32,
            };
            if geometry != Some(g) {
                geometry = Some(g);
                dr.record(Row::Geometry(z, g));
            }
            let actual = rt.render_tier();
            if tier != Some(actual) || (actual.is_some_and(|t| !t.is_cpu()) && !tier_known_adapter)
            {
                let adapter = if actual.is_some_and(|t| !t.is_cpu()) {
                    handle.gpu_adapter_info()
                } else {
                    None
                };
                let known = adapter.is_some();
                if tier != Some(actual) || known {
                    let key = actual.map_or_else(|| "Unknown".to_owned(), |v| format!("{v:?}"));
                    let desc = adapter.map_or_else(
                        || key.clone(),
                        |a| format!("{key} {:?} {}", a.backend, a.name),
                    );
                    dr.record(Row::Backend(z, desc));
                }
                tier_known_adapter = known;
                tier = Some(actual);
            }
            let y = rt.scroll_offset_f64(SCROLL).map(|p| p.1);
            if let Some(y) = y {
                if scroll != Some(y) {
                    dr.record(Row::Scroll(z, y));
                    scroll = Some(y);
                }
            }
            dr.record(Row::Frame(s, z, g, y, host_seq));
        })
        .try_run();
    if check_join.get().is_some() {
        t.record(Row::Unmatched("last_encoded_without_drawn_hook"));
    }
    write_trace(file, &t, c, renderer, profile)?;
    result.map_err(|e| format!("native Rune window: {e}"))?;
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("RuneCompareNative: {e}");
        // Windows GUI executables have no visible stderr when opened in Explorer.
        // Do not block automated CLI failures with a modal dialog.
        if std::env::args_os().len() == 1 {
            #[link(name = "user32")]
            extern "system" {
                fn MessageBoxW(hwnd: *mut std::ffi::c_void, text: *const u16,
                               caption: *const u16, kind: u32) -> i32;
            }
            let message: Vec<u16> = format!("{e}").encode_utf16().chain([0]).collect();
            let caption: Vec<u16> = "Rune Compare - Rune".encode_utf16().chain([0]).collect();
            unsafe { MessageBoxW(std::ptr::null_mut(), message.as_ptr(), caption.as_ptr(), 0x10); }
        }
        std::process::exit(1)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn exact_mutations_and_hidden_page() {
        let mut s = Scene::new(Trace::new(), Profile::Labels);
        let mut expected = vec![false; N];
        for seq in 1..13 {
            let exp = [1, 4, 40, 400][(seq as usize - 1) % 4];
            s.step();
            assert_eq!(s.seq, seq);
            for p in &mut expected[..exp] {
                *p = !*p;
            }
            for (i, item) in s.items.iter().enumerate() {
                assert_eq!(
                    item.value,
                    format!("{}{i:04}", if expected[i] { 'B' } else { 'A' })
                );
                assert_eq!(item.key, format!("BenchCell{i:04}"));
            }
        }
    }
    #[test]
    fn tiles_toggle_exactly_the_target_area_and_never_the_second_page() {
        let mut s = Scene::new(Trace::new(), Profile::Tiles);
        for k in [1, 4, 40, 400, 1, 4, 40, 400] {
            let old: Vec<_> = s.items.iter().map(|x| x.fill).collect();
            s.step();
            assert_eq!(
                s.items
                    .iter()
                    .zip(old)
                    .map(|(a, b)| a.fill != b)
                    .collect::<Vec<_>>(),
                (0..800).map(|i| i < k).collect::<Vec<_>>()
            );
        }
    }
    #[test]
    fn cli_accepts_only_complete_unique_arguments() {
        let parser = |v: &[&str]| launch_options(v.iter().map(OsString::from));
        assert_eq!(
            parser(&["--auto", "--trace", r"C:\a.csv"]).unwrap().1,
            Profile::Labels
        );
        assert_eq!(
            parser(&["--cpu", "--profile", "tiles", "--trace", r"C:\a.csv"])
                .unwrap()
                .1,
            Profile::Tiles
        );
        assert!(parser(&["--cpu", "--auto", "--trace", r"C:\a.csv"]).is_err());
        assert!(parser(&["--auto", "--trace", "relative.csv"]).is_err());
        assert!(parser(&["--auto", "--profile", "bogus", "--trace", r"C:\a.csv"]).is_err());
    }
    #[test]
    fn empty_launch_prefers_gpu_and_has_no_trace_buffer() {
        let (renderer, profile, path, load) = launch_options(Vec::<OsString>::new()).unwrap();
        assert!(!load);
        assert_eq!(renderer, RendererMode::Auto);
        assert_eq!(launch_options(["--cpu"].map(OsString::from)).unwrap().0, RendererMode::Cpu);
        assert_eq!(profile, Profile::Labels);
        assert!(path.is_none());
        assert_eq!(launch_options(["--gpu"].map(OsString::from)).unwrap().0, RendererMode::Gpu);
        assert_eq!(launch_options(["--auto"].map(OsString::from)).unwrap().0, RendererMode::Auto);
        assert!(launch_options(["--cpu","--gpu"].map(OsString::from)).is_err());
        assert!(launch_options(["--trace"].map(OsString::from)).is_err());
        let trace = Trace::disabled();
        let mut scene = Scene::new(trace.clone(), profile);
        scene.step();
        assert_eq!(scene.seq, 1);
        assert!(trace.rows.borrow().is_empty());
        assert_eq!(trace.rows.borrow().capacity(), 0);
    }
    #[test]
    fn input_clock_is_monotone() {
        let c = Clock::new().unwrap();
        let b = tick();
        let m = c.at(Instant::now());
        let e = tick();
        let tol = c.width + 2;
        assert!(m >= b - tol && m <= e + tol);
    }
}
