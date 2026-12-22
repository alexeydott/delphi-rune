//! Windows-only, explicitly enabled observer of the ordinary GUI bridge.
//! Workload, timers, event routing and rendering remain outside this observer.
use super::{view, WindowState};
use crate::UiNode;
use rune::{App, CpuFirst, FrameOutcome, FrameStage, RenderTier, StageBoundary};
use std::cell::{Cell, RefCell};
use std::fs::File;
use std::io::{self, BufWriter, Write};
use std::path::Path;
use std::rc::Rc;
use std::time::Instant;

#[link(name = "kernel32")]
extern "system" {
    fn QueryPerformanceCounter(value: *mut i64) -> i32;
    fn QueryPerformanceFrequency(value: *mut i64) -> i32;
}

fn invalid(s: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, s)
}
fn counter(read: unsafe extern "system" fn(*mut i64) -> i32) -> io::Result<i64> {
    let mut n = 0;
    // The Windows API writes one signed 64-bit integer to the supplied pointer.
    if unsafe { read(&mut n) } == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(n)
    }
}

#[derive(Clone, Copy)]
struct Clock {
    freq: i64,
    tick: i64,
    instant: Instant,
    bracket: i64,
}
impl Clock {
    fn new() -> io::Result<Self> {
        let freq = counter(QueryPerformanceFrequency)?;
        if freq <= 0 {
            return Err(invalid("QPC frequency is not positive"));
        }
        let mut best: Option<Self> = None;
        for _ in 0..16 {
            let before = counter(QueryPerformanceCounter)?;
            let instant = Instant::now();
            let after = counter(QueryPerformanceCounter)?;
            if after >= before && best.is_none_or(|b| after - before < b.bracket) {
                best = Some(Self {
                    freq,
                    instant,
                    tick: before + (after - before) / 2,
                    bracket: after - before,
                });
            }
        }
        best.ok_or_else(|| invalid("QPC clock not monotone"))
    }
    // Use Rune's timestamp, not the later callback-delivery time.
    fn ticks(self, at: Instant) -> i64 {
        let ns = if at >= self.instant {
            at.duration_since(self.instant).as_nanos() as i128
        } else {
            -(self.instant.duration_since(at).as_nanos() as i128)
        };
        let p = ns * i128::from(self.freq);
        self.tick + ((p + p.signum() * 500_000_000) / 1_000_000_000) as i64
    }
}
fn policy(s: Option<&str>) -> io::Result<(CpuFirst, &'static str)> {
    match s {
        None | Some("cpu") => Ok((CpuFirst::Only, "cpu")),
        Some("auto") => Ok((CpuFirst::Auto, "auto")),
        Some("gpu") => Ok((CpuFirst::Off, "gpu")),
        _ => Err(invalid("RUNE_COMPARE_RENDERER must be cpu, gpu or auto")),
    }
}
fn marker(n: &UiNode) -> Option<u64> {
    let s = n.text.as_deref()?;
    (n.kind == "label"
        && n.name == "BenchSeq"
        && n.visible
        && !s.is_empty()
        && s.bytes().all(|c| c.is_ascii_digit()))
    .then(|| s.parse::<u64>().ok())
    .flatten()
}
fn find_marker(n: &UiNode, path: &mut Vec<usize>) -> bool {
    if !n.visible {
        return false;
    }
    if n.name == "BenchSeq" {
        return marker(n).is_some();
    }
    for (i, c) in n.children.iter().enumerate() {
        path.push(i);
        if find_marker(c, path) {
            return true;
        }
        path.pop();
    }
    false
}
fn marker_at(mut n: &UiNode, path: &[usize]) -> Option<u64> {
    for &i in path {
        if !n.visible {
            return None;
        }
        n = n.children.get(i)?;
    }
    marker(n)
}

// Capture only scalars in the timed path. CPU frame_damage() clones all populated
// element paths, and is intentionally NOT called. GPU planner stats are already in the event.
const LIMIT: usize = 250_000;
#[derive(Clone, Copy)]
struct Draw {
    app: u64,
    host: u64,
    tick: i64,
    redraw: Option<(i64, i64)>,
    damage: Option<u8>,
}
#[derive(Clone, Copy, PartialEq, Eq)]
struct Geom {
    w: u32,
    h: u32,
    dpi: u32,
}
#[derive(Default)]
pub(super) struct BackendTracker {
    tier: Option<Option<RenderTier>>,
    next_probe: Option<Instant>,
    adapter: Option<String>,
}
impl BackendTracker {
    // All callers are explicit benchmark observers. Stable CPU never reads a clock
    // or probes a GPU. A GPU tier transition probes its adapter immediately; both
    // missing and known descriptions are sampled at most once per second thereafter.
    pub(super) fn observe(
        &mut self,
        tier: Option<RenderTier>,
        adapter: impl FnOnce() -> Option<String>,
    ) -> Option<String> {
        self.observe_with(tier, Instant::now, adapter)
    }
    fn observe_with(
        &mut self,
        tier: Option<RenderTier>,
        now: impl FnOnce() -> Instant,
        adapter: impl FnOnce() -> Option<String>,
    ) -> Option<String> {
        let changed_tier = self.tier != Some(tier);
        let gpu = matches!(tier, Some(RenderTier::SoftwareGpu | RenderTier::HardwareGpu));
        let next = if gpu {
            let at = now();
            if !changed_tier && self.next_probe.is_some_and(|due| at < due) {
                return None;
            }
            self.next_probe = Some(at + std::time::Duration::from_secs(1));
            adapter().filter(|s| !s.trim().is_empty())
        } else {
            if !changed_tier { return None; }
            self.next_probe = None;
            None
        };
        let changed = changed_tier || self.adapter != next;
        self.tier = Some(tier);
        if !changed { return None; }
        self.adapter = next;
        let name = match tier {
            Some(RenderTier::HardwareGpu) => "HardwareGpu",
            Some(RenderTier::SoftwareGpu) => "SoftwareGpu",
            Some(RenderTier::SoftwareCpu) => "SoftwareCpu",
            _ => "Unknown",
        };
        Some(match &self.adapter {
            Some(a) => format!("{name} {a}"),
            None => name.to_owned(),
        })
    }
}
enum Row {
    Draw(Draw, Geom, Option<f64>),
    Damage(u64, u64, rune::PresentedDamage),
    Backend(i64, String),
    Skip(u64, i64),
    Unchanged(u64, i64),
}
struct Buffer {
    rows: Vec<Row>,
    failed: Option<&'static str>,
    draw_count: usize,
    diagnostic_rects: usize,
}
impl Buffer {
    fn push(&mut self, row: Row) {
        if self.rows.len() < LIMIT {
            self.rows.push(row)
        } else {
            self.failed = Some("trace event capacity exceeded");
        }
    }
}
pub(super) struct Trace {
    file: RefCell<Option<File>>,
    requested: &'static str,
    pub(super) mode: CpuFirst,
    capture_damage: Cell<bool>,
    clock: Clock,
    path: Vec<usize>,
    epoch: u64,
    animation: bool,
    scroll_key: String,
    committed: Cell<Option<u64>>,
    pending: Cell<Option<Draw>>,
    buf: RefCell<Buffer>,
}
impl Trace {
    pub(super) fn from_env(state: &WindowState, animation: bool) -> io::Result<Option<Rc<Self>>> {
        let Some(path) = std::env::var_os("RUNE_COMPARE_TRACE") else {
            return Ok(None);
        };
        let raw = std::env::var("RUNE_COMPARE_RENDERER");
        let s = match raw.as_ref() {
            Ok(s) => Some(s.as_str()),
            Err(std::env::VarError::NotPresent) => None,
            Err(_) => return Err(invalid("RUNE_COMPARE_RENDERER is not Unicode")),
        };
        let (mode, requested) = policy(s)?;
        let damage = match std::env::var("RUNE_COMPARE_CAPTURE_DAMAGE") {
            Err(std::env::VarError::NotPresent) => false,
            Ok(s) if s == "0" => false,
            Ok(s) if s == "1" => true,
            _ => return Err(invalid("RUNE_COMPARE_CAPTURE_DAMAGE must be 0 or 1")),
        };
        let trace = Self::open(Path::new(&path), mode, requested, state, animation)?;
        if let Some(t) = &trace {
            t.capture_damage.set(!animation && damage);
        }
        Ok(trace)
    }
    fn open(
        path: &Path,
        mode: CpuFirst,
        requested: &'static str,
        state: &WindowState,
        animation: bool,
    ) -> io::Result<Option<Rc<Self>>> {
        if !path.is_absolute() {
            return Err(invalid("RUNE_COMPARE_TRACE must be an absolute, new file"));
        }
        let mut seq_path = Vec::new();
        if !animation && (!find_marker(&state.snapshot.tree, &mut seq_path)
            || marker_at(&state.snapshot.tree, &seq_path) != Some(0))
        {
            return Err(invalid(
                "benchmark requires visible BenchSeq label initially equal to 0",
            ));
        }
        let clock = Clock::new()?;
        let epoch = state.snapshot.stamp.epoch;
        let scroll_key = if animation { String::new() } else { view::node_key(state.snapshot.stamp, "BenchScroll") };
        Ok(Some(Rc::new(Self {
            file: RefCell::new(Some(File::create_new(path)?)),
            requested,
            mode,
            capture_damage: Cell::new(false),
            clock,
            path: seq_path,
            epoch,
            animation,
            scroll_key,
            committed: Cell::new(None),
            pending: Cell::new(None),
            buf: RefCell::new(Buffer {
                rows: Vec::with_capacity(4096),
                failed: None,
                draw_count: 0,
                diagnostic_rects: 0,
            }),
        })))
    }
    pub(super) fn note_view(&self, state: &WindowState) {
        // No per-frame DFS, dequeue, host snapshot request, string allocation, or producer-side 'last seq' read.
        let previous = self.committed.get();
        let now = if self.animation {Some(0)} else {marker_at(&state.snapshot.tree, &self.path)};
        if state.snapshot.stamp.epoch != self.epoch
            || now.is_none()
            || matches!((previous,now),(Some(a),Some(b)) if b<a)
        {
            self.buf.borrow_mut().failed = Some("committed benchmark tree or marker invalidated");
        }
        self.committed.set(now);
    }
    pub(super) fn attach(self: &Rc<Self>, app: App<WindowState>, anim: Option<Rc<super::animation_bench::Meter>>) -> App<WindowState> {
        // Win CPU-first, GPU and Win32 synchronous resize call drawn_with_present
        // then inspect_frame in the same UI turn. A missing pair is an invalid run;
        // never borrow metadata from another frame.
        let (a, b, c) = (self.clone(), self.clone(), self.clone());
        // The animation workload has no BenchScroll/BenchSeq and does not request
        // redraw-stage or damage profiling. Do not register a stage callback: even
        // a no-op callback would be dispatched for every stage only in this mode.
        let stage = (!self.animation).then(|| Rc::new(Cell::new(None::<(u64, i64, Option<i64>)>)));
        let s2 = stage.clone();
        let h = app.handle();
        let mut backend = BackendTracker::default();
        let app = if let Some(stage) = stage { app.on_frame_stage(move |e| {
            if e.stage() != FrameStage::Redraw {
                return;
            }
            let Some(id) = e.seq() else { return };
            let t = a.clock.ticks(e.at());
            match e.boundary() {
                StageBoundary::Begin => stage.set(Some((id, t, None))),
                StageBoundary::End => {
                    if let Some((n, start, None)) = stage.get() {
                        if n == id {
                            stage.set(Some((id, start, Some(t))))
                        }
                    }
                }
            }
        }) } else { app };
        app.on_frame_encoded(move |e| {
            if b.pending.take().is_some() {
                b.buf.borrow_mut().failed = Some("unpaired drawn callback");
            }
            let host = e.seq();
            let tick = b.clock.ticks(e.at());
            let redraw = s2.as_ref().and_then(|s| s.take()).and_then(|(id, start, end)| {
                if id == host {
                    end.map(|end| (start, end))
                } else {
                    None
                }
            });
            match e.outcome() {
                FrameOutcome::Drawn => {
                    if let Some(app) = b.committed.get() {
                        b.pending.set(Some(Draw {
                            app,
                            host,
                            tick,
                            redraw,
                            damage: if b.animation { None } else { e.gpu_stats().map(|g| g.damage_pct) },
                        }));
                    } else {
                        b.buf.borrow_mut().failed = Some("draw without committed BenchSeq");
                    }
                }
                FrameOutcome::Skipped => b.buf.borrow_mut().push(Row::Skip(host, tick)),
                FrameOutcome::Unchanged => b.buf.borrow_mut().push(Row::Unchanged(host, tick)),
                _ => b.buf.borrow_mut().failed = Some("unknown Rune frame outcome"),
            }
        })
        .on_frame_drawn(move |rt| {
            let Some(draw) = c.pending.take() else {
                c.buf.borrow_mut().failed = Some("drawn callback without matching frame");
                return;
            };
            let tier = rt.render_tier();
            let (w, h_dip) = rt.window_viewport();
            let scale = rt.window_scale();
            let g = Geom {
                w: (w * scale).round() as u32,
                h: (h_dip * scale).round() as u32,
                dpi: (scale * 96.0).round() as u32,
            };
            let y = if c.animation { None } else {
                rt.scroll_offset_f64(&c.scroll_key).map(|p| p.1).filter(|v| v.is_finite())
            };
            let mut out = c.buf.borrow_mut();
            if let Some(desc) = backend.observe(tier, || {
                h.gpu_adapter_info()
                    .filter(|a| !a.name.trim().is_empty())
                    .map(|a| format!("{:?} {}", a.backend, a.name))
            }) {
                if let Some(ref m) = anim { m.backend(&desc); }
                out.push(Row::Backend(draw.tick, desc));
            }
            if c.capture_damage.get() && out.failed.is_none() {
                // Pinned Rune: read only its last damage plan, NOT frame_damage()
                // (which also allocates paths for every rebuilt/repainted element).
                if let Some(d) = rt.core().frame.last_damage.to_public() {
                    let n = match &d {
                        rune::PresentedDamage::Rects(r) => r.len(),
                        _ => 1,
                    };
                    out.diagnostic_rects = out.diagnostic_rects.saturating_add(n);
                    if out.diagnostic_rects > 500_000 {
                        out.failed = Some("diagnostic rectangle limit exceeded");
                    } else {
                        out.push(Row::Damage(draw.app, draw.host, d));
                    }
                }
            }
            if let Some(ref m) = anim { m.draw(); }
            out.draw_count += 1;
            out.push(Row::Draw(draw, g, y));
        })
    }
    pub(super) fn finish(&self) -> io::Result<()> {
        let file = self
            .file
            .borrow_mut()
            .take()
            .ok_or_else(|| invalid("trace already finalized"))?;
        let mut w = BufWriter::new(file);
        let b = self.buf.borrow();
        writeln!(w,"meta,mode,bridge-render\nmeta,qpc_frequency,{}\nmeta,requested_backend,{}\nmeta,qpc_bracket_ticks,{}",self.clock.freq,self.requested,self.clock.bracket)?;
        writeln!(
            w,
            "meta,diagnostic_damage,{}",
            u8::from(self.capture_damage.get())
        )?;
        let mut last_g = None;
        let mut last_y = None;
        for row in &b.rows {
            match row {
                Row::Backend(t, s) => writeln!(w, "backend,{t},\"{}\"", s.replace('"', "\"\""))?,
                Row::Draw(d, g, y) => {
                    if last_g != Some(*g) {
                        writeln!(w, "geometry,{},{},{},{}", d.tick, g.w, g.h, g.dpi)?;
                        last_g = Some(*g);
                    }
                    if last_y != *y {
                        if let Some(y) = y {
                            writeln!(w, "scroll,{},{}", d.tick, y)?;
                        }
                        last_y = *y;
                    }
                    write!(
                        w,
                        "frame,{},encoded,{},{},{},{},",
                        d.app, d.tick, g.w, g.h, g.dpi
                    )?;
                    if let Some(y) = y {
                        write!(w, "{y}")?;
                    }
                    writeln!(w, ",{}", d.host)?;
                    if let Some((a, z)) = d.redraw {
                        writeln!(w, "redraw,{},{a},{z},{}", d.app, d.host)?;
                    }
                    if let Some(p) = d.damage {
                        writeln!(w, "damage,{},{},gpu_percent,{p}", d.app, d.host)?;
                    }
                }
                Row::Damage(seq, host, rune::PresentedDamage::Whole(reason)) => {
                    writeln!(w, "damage_geometry,{seq},{host},whole,{reason}")?;
                }
                Row::Damage(seq, host, rune::PresentedDamage::Rects(r)) => {
                    writeln!(w, "damage_geometry,{seq},{host},rects,{}", r.len())?;
                    for [x, y, a, b] in r {
                        writeln!(w, "damage_rect,{seq},{host},{x},{y},{a},{b}")?;
                    }
                }
                Row::Damage(seq, host, _) => writeln!(w, "damage_geometry,{seq},{host},unknown")?,
                Row::Skip(id, t) => writeln!(w, "attempt,{id},skipped,{t}")?,
                Row::Unchanged(id, t) => writeln!(w, "attempt,{id},unchanged,{t}")?,
            }
        }
        let fail = b
            .failed
            .or(self
                .pending
                .get()
                .is_some()
                .then_some("unpaired last frame"))
            .or((b.draw_count == 0).then_some("no drawn frames"));
        if let Some(why) = fail {
            writeln!(w, "error,{why}")?;
        }
        w.flush()?;
        if let Some(why) = fail {
            return Err(invalid(why));
        }
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn missing_adapter_is_throttled_and_identity_changes_inside_one_tier_are_reported() {
        let mut b = BackendTracker::default();
        let base = Instant::now();
        let time = |ms| move || base + std::time::Duration::from_millis(ms);
        let gpu = Some(RenderTier::HardwareGpu);
        let cpu = Some(RenderTier::SoftwareCpu);
        assert_eq!(b.observe_with(None, || panic!(), || panic!()).as_deref(), Some("Unknown"));
        assert_eq!(b.observe_with(gpu, time(0), || None).as_deref(), Some("HardwareGpu"));
        assert_eq!(b.observe_with(gpu, time(999), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(1000), || Some("Dx12 NVIDIA".into())).as_deref(), Some("HardwareGpu Dx12 NVIDIA"));
        assert_eq!(b.observe_with(gpu, time(1500), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(2000), || Some("Dx12 NVIDIA".into())), None);
        assert_eq!(b.observe_with(gpu, time(3000), || Some("Dx12 Intel".into())).as_deref(), Some("HardwareGpu Dx12 Intel"));
        assert_eq!(b.observe_with(gpu, time(4000), || Some(" ".into())).as_deref(), Some("HardwareGpu"));
        assert_eq!(b.observe_with(cpu, || panic!(), || panic!()).as_deref(), Some("SoftwareCpu"));
        assert_eq!(b.observe_with(cpu, || panic!(), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(4100), || Some("Dx12 AMD".into())).as_deref(), Some("HardwareGpu Dx12 AMD"));
    }
    fn scene() -> UiNode {
        serde_json::from_value(serde_json::json!({"kind":"form","name":"Root","children":[{"kind":"layout","name":"Body","children":[{"kind":"label","name":"BenchSeq","text":"0"}]}]})).unwrap()
    }
    #[test]
    fn semantic_marker_is_anchored_and_strict() {
        let mut n = scene();
        let mut path = vec![];
        assert!(find_marker(&n, &mut path));
        assert_eq!(path, vec![0, 0]);
        assert_eq!(marker_at(&n, &path), Some(0));
        n.children[0].children[0].text = Some("101".into());
        assert_eq!(marker_at(&n, &path), Some(101));
        n.children[0].visible = false;
        assert_eq!(marker_at(&n, &path), None);
        n.children[0].visible = true;
        for bad in ["", "-2", "2.7", "+1", " 1", "18446744073709551616"] {
            n.children[0].children[0].text = Some(bad.into());
            assert_eq!(marker_at(&n, &path), None);
        }
        n.children.clear();
        assert_eq!(marker_at(&n, &path), None);
    }

    fn state() -> WindowState {
        WindowState::from_snapshot(
            crate::host::GuiClient::render_only(),
            crate::host::ViewSnapshot {
                tree: scene(),
                stamp: Default::default(),
                overlays: Default::default(),
            },
            None,
        )
    }

    #[test]
    fn trace_requires_explicit_fresh_absolute_path_and_valid_public_marker() {
        let d = tempfile::tempdir().unwrap();
        let path = d.path().join("trace.csv");
        let mut st = state();
        assert!(Trace::open(Path::new("not-absolute.csv"), CpuFirst::Only, "cpu", &st, false).is_err());
        st.snapshot.tree.children[0].visible = false;
        assert!(Trace::open(&path, CpuFirst::Auto, "auto", &st, false).is_err());
        assert!(!path.exists());
        st.snapshot.tree.children[0].visible = true;
        st.snapshot.tree.children[0].children[0].text = Some("2".into());
        assert!(Trace::open(&path, CpuFirst::Only, "cpu", &st, false).is_err());
        st.snapshot.tree.children[0].children[0].text = Some("0".into());
        std::fs::write(&path, b"preserve").unwrap();
        assert!(Trace::open(&path, CpuFirst::Only, "cpu", &st, false).is_err());
        assert_eq!(std::fs::read(path).unwrap(), b"preserve");
    }

    #[test]
    fn incoming_state_is_not_a_draw_receipt_and_missing_frames_invalidate() {
        let d = tempfile::tempdir().unwrap();
        let path = d.path().join("trace.csv");
        let mut st = state();
        let t = Trace::open(&path, CpuFirst::Only, "cpu", &st, false)
            .unwrap()
            .unwrap();
        t.note_view(&st);
        assert_eq!(t.committed.get(), Some(0));
        st.snapshot.tree.children[0].children[0].text = Some("1".into());
        assert_eq!(t.committed.get(), Some(0));
        t.note_view(&st);
        assert_eq!(t.committed.get(), Some(1));
        assert!(t.finish().is_err());
        let log = std::fs::read_to_string(path).unwrap();
        assert!(log.contains("error,no drawn frames"));
        assert!(!log.contains("frame,1,encoded"));
    }
    #[test]
    fn qpc_scale_and_policy() {
        let c = Clock::new().unwrap();
        let half = std::time::Duration::from_millis(500);
        assert!(c.freq > 0);
        assert_eq!(c.ticks(c.instant), c.tick);
        assert!((c.ticks(c.instant + half) - c.tick - c.freq / 2).abs() <= 1);
        assert!((c.tick - c.ticks(c.instant - half) - c.freq / 2).abs() <= 1);
        assert!(policy(None).is_ok());
        assert!(policy(Some("auto")).is_ok());
        assert!(policy(Some("gpu!")).is_err());
    }
}
