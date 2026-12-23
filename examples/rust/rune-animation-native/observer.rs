// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Buffer measurements in memory. An encoded frame is *not* scanout or a display-rate sample.
use rune::{App, FrameOutcome, RenderTier, Tx};
use std::{
    cell::{Cell, RefCell},
    collections::VecDeque,
    fs::File,
    io::{self, BufWriter, Write},
    rc::Rc,
    time::{Duration, Instant},
};
#[link(name = "kernel32")]
extern "system" {
    fn QueryPerformanceCounter(value: *mut i64) -> i32;
    fn QueryPerformanceFrequency(value: *mut i64) -> i32;
}
#[derive(Clone, Copy)]
pub(super) struct Clock {
    frequency: i64,
    origin: Instant,
    mid: i64,
    bracket: i64,
}
impl Clock {
    pub fn now() -> i64 {
        let mut n = 0;
        unsafe { QueryPerformanceCounter(&mut n) };
        n
    }
    fn new() -> io::Result<Self> {
        let mut frequency = 0;
        if unsafe { QueryPerformanceFrequency(&mut frequency) } == 0 || frequency <= 0 {
            return Err(io::Error::last_os_error());
        }
        let mut c = Self {
            frequency,
            origin: Instant::now(),
            mid: 0,
            bracket: i64::MAX,
        };
        for _ in 0..32 {
            let a = Self::now();
            let i = Instant::now();
            let b = Self::now();
            if a > 0 && b >= a && b - a < c.bracket {
                c.origin = i;
                c.mid = a + (b - a) / 2;
                c.bracket = b - a;
            }
        }
        if c.bracket == i64::MAX {
            return Err(io::Error::other("QPC calibration failed"));
        }
        Ok(c)
    }
    fn at(self, i: Instant) -> i64 {
        let ticks = |d: Duration| {
            ((d.as_nanos() * self.frequency as u128 + 500_000_000) / 1_000_000_000) as i64
        };
        if i >= self.origin {
            self.mid + ticks(i - self.origin)
        } else {
            self.mid - ticks(self.origin - i)
        }
    }
}
const MAX_ROWS: usize = 262_144;
const FPS_WINDOW: Duration = Duration::from_secs(1);
const HUD_PERIOD: Duration = Duration::from_millis(250);
pub(super) enum Record {
    Build(i64, i64, usize),
    Event(i64, &'static str, u64, &'static str),
    Reset(u64, i64, i64, usize),
    Leg(u64, u64, bool, i64, i64, usize),
    View(i64, u64),
    Frame(i64, u64, u64),
    Attempt(i64, &'static str, u64, u64),
    Visibility(i64, bool),
    Geometry(i64, u32, u32, u32),
    Backend(i64, String, String, String),
    Error(&'static str),
}
#[derive(Default)]
struct Fps {
    frames: VecDeque<Instant>,
    due: Option<Instant>,
}
impl Fps {
    fn prune(&mut self, now: Instant) {
        while self
            .frames
            .front()
            .is_some_and(|t| now.saturating_duration_since(*t) >= FPS_WINDOW)
        {
            self.frames.pop_front();
        }
    }
    fn drew(&mut self, t: Instant) -> bool {
        self.prune(t);
        self.frames.push_back(t);
        if self.due.is_none() {
            self.due = Some(t);
            true
        } else {
            false
        }
    }
    fn sample(&mut self, now: Instant) -> Option<usize> {
        if self.due.is_some_and(|t| now >= t) {
            self.prune(now);
            self.due = (!self.frames.is_empty()).then_some(now + HUD_PERIOD);
            Some(self.frames.len())
        } else {
            None
        }
    }
}
pub(super) struct Meter {
    pub run: Cell<u64>,
    pub has_frame: Cell<bool>,
    clock: Clock,
    visible: Cell<Option<bool>>,
    recording: bool,
    rows: RefCell<Vec<Record>>,
    overflow: Cell<bool>,
    incomplete: Cell<bool>,
    pending: Cell<Option<(i64, u64, u64, Instant)>>,
    fps: RefCell<Fps>,
    framerate: Cell<usize>,
    backend: RefCell<String>,
    title: RefCell<String>,
}
fn quote(s: &str) -> String {
    if s.chars().any(|c| matches!(c, ',' | '"' | '\r' | '\n')) {
        format!("\"{}\"", s.replace('"', "\"\""))
    } else {
        s.to_owned()
    }
}
impl Meter {
    pub fn new(recording: bool) -> io::Result<Rc<Self>> {
        Ok(Rc::new(Self {
            run: Cell::new(0),
            has_frame: Cell::new(false),
            clock: Clock::new()?,
            visible: Cell::new(None),
            recording,
            rows: RefCell::new(Vec::with_capacity(if recording { 8192 } else { 0 })),
            overflow: Cell::new(false),
            incomplete: Cell::new(false),
            pending: Cell::new(None),
            fps: RefCell::new(Fps::default()),
            framerate: Cell::new(0),
            backend: RefCell::new("Starting".into()),
            title: RefCell::new(String::new()),
        }))
    }
    pub fn note(&self, r: Record) {
        if self.recording {
            let mut rows = self.rows.borrow_mut();
            if rows.len() < MAX_ROWS {
                rows.push(r)
            } else {
                self.overflow.set(true);
            }
        }
    }
    fn error(&self, m: &'static str) {
        self.incomplete.set(true);
        self.note(Record::Error(m));
    }
    pub fn set_visible(&self, shown: bool) {
        if self.visible.replace(Some(shown)) == Some(shown) {
            return;
        }
        if self.recording {
            self.note(Record::Visibility(Clock::now(), shown));
        }
        if !shown {
            // Drop old FPS history instead of waking a hidden HWND to age the caption.
            self.fps.replace(Fps::default());
            self.framerate.set(0);
        }
        self.mark_title_dirty();
    }
    pub fn mark_title_dirty(&self) {
        self.title.borrow_mut().clear();
    }
    pub fn update_title(&self, base: &str, grid: super::Grid, count: usize, tx: &mut Tx) {
        let now = Instant::now();
        let mut meter = self.fps.borrow_mut();
        let sample = meter.sample(now);
        if let Some(due) = meter.due {
            tx.wake_after(due.saturating_duration_since(now));
        }
        drop(meter);
        if let Some(n) = sample {
            self.framerate.set(n);
        }
        // Non-client caption only. Never invalidate the scene to draw the HUD.
        // On an active track poll can run at frame cadence; format only at sampling time
        // or after an explicit state/backend change.
        if sample.is_none() && !self.title.borrow().is_empty() {
            return;
        }
        let n = grid.side;
        let total = grid.total();
        let phase = if self.run.get() != 0 {
            "running"
        } else {
            "idle"
        };
        let s = format!(
            "{base} | {} | {} FPS drawn | {phase} | {n}×{n} | active {count}/{total}",
            self.backend.borrow(),
            self.framerate.get()
        );
        if *self.title.borrow() != s {
            tx.set_title(s.clone());
            *self.title.borrow_mut() = s;
        }
    }
    pub fn observe<S: 'static>(self: &Rc<Self>, app: App<S>) -> App<S> {
        let h = app.handle();
        let ctx = self.clone();
        let dr = self.clone();
        let mut geom = None;
        let mut tier = None;
        let mut desc = None;
        let mut next_adapter: Option<Instant> = None;
        app.on_frame_encoded(move |f| {
            let at = f.at();
            let stamp = ctx.clock.at(at);
            let id = ctx.run.get();
            // Every encoded outcome, including a skipped attempt, delimits the previous
            // receipt. Never attach a late on_frame_drawn to a different attempt.
            if ctx.pending.take().is_some() {
                ctx.error("encoded-without-corresponding-drawn-hook");
            }
            match f.outcome() {
                FrameOutcome::Drawn => {
                    ctx.pending.set(Some((stamp, f.seq(), id, at)));
                }
                FrameOutcome::Skipped => ctx.note(Record::Attempt(stamp, "skipped", f.seq(), id)),
                FrameOutcome::Unchanged => {
                    ctx.note(Record::Attempt(stamp, "unchanged", f.seq(), id))
                }
                _ => ctx.error("unrecognized-frame-outcome"),
            }
        })
        .on_frame_drawn(move |rt| {
            let Some((tick, host, run, at)) = dr.pending.take() else {
                dr.error("drawn-hook-without-encoded");
                return;
            };
            let (w, hg) = rt.window_viewport();
            let scale = rt.window_scale();
            let geometry = (
                (w * scale).round() as u32,
                (hg * scale).round() as u32,
                (scale * 96.).round() as u32,
            );
            if geom != Some(geometry) {
                geom = Some(geometry);
                dr.note(Record::Geometry(tick, geometry.0, geometry.1, geometry.2));
            }
            let actual = rt.render_tier();
            let gpu = matches!(
                actual,
                Some(RenderTier::SoftwareGpu | RenderTier::HardwareGpu)
            );
            if tier != Some(actual) || (gpu && next_adapter.is_none_or(|t| at >= t)) {
                let adapter = if gpu {
                    h.gpu_adapter_info().filter(|a| !a.name.trim().is_empty())
                } else {
                    None
                };
                next_adapter = Some(at + Duration::from_secs(1));
                let class = match actual {
                    Some(RenderTier::SoftwareCpu) => "SoftwareCpu",
                    Some(RenderTier::HardwareGpu) => "HardwareGpu",
                    Some(RenderTier::SoftwareGpu) => "SoftwareGpu",
                    _ => "Unknown",
                };
                let (api, name) = adapter.map_or_else(
                    || {
                        if class == "SoftwareCpu" {
                            ("CPU".into(), String::new())
                        } else {
                            (String::new(), String::new())
                        }
                    },
                    |a| (format!("{:?}", a.backend), a.name),
                );
                let identity = (class, api, name);
                if desc.as_ref() != Some(&identity) {
                    dr.note(Record::Backend(
                        tick,
                        class.into(),
                        identity.1.clone(),
                        identity.2.clone(),
                    ));
                    dr.backend.replace(
                        format!("{} {} {}", identity.0, identity.1, identity.2)
                            .trim()
                            .to_owned(),
                    );
                    dr.title.borrow_mut().clear();
                    if dr.visible.get() != Some(false) {
                        h.wake();
                    }
                    desc = Some(identity);
                }
                tier = Some(actual);
            }
            dr.note(Record::Frame(tick, host, run));
            // Keep a genuine late hidden frame in the trace for diagnostics. It must
            // not re-arm our FPS/auto-start polling or contaminate the post-show HUD.
            if dr.visible.get() == Some(false) {
                return;
            }
            let started = dr.fps.borrow_mut().drew(at);
            if !dr.has_frame.replace(true) || started {
                h.wake();
            }
        })
    }
    pub fn finish(
        &self,
        file: Option<File>,
        requested: &str,
        grid: super::Grid,
        count: usize,
        run_result: &io::Result<()>,
    ) -> io::Result<()> {
        if self.pending.get().is_some() {
            self.error("last-encoded-without-drawn-hook");
        }
        if let Some(f) = file {
            let mut out = BufWriter::new(f);
            writeln!(out,"meta,protocol,rune-animation-1\nmeta,mode,rune\nmeta,qpc_frequency,{}\nmeta,count,{count}\nmeta,grid,{}\nmeta,total,{}\nmeta,requested,{requested}\nmeta,qpc_calibration_span,{}",
                self.clock.frequency,grid.side,grid.total(),self.clock.bracket)?;
            writeln!(
                out,
                "meta,frame_endpoint,Rune Drawn/encoded (not physical presentation)"
            )?;
            for r in self.rows.borrow().iter() {
                match r {
                    Record::Build(a, b, total) => writeln!(out, "build,{a},{b},{total}")?,
                    Record::Event(t, what, run, origin) => {
                        writeln!(out, "event,{t},{what},{run}")?;
                        writeln!(out, "control_origin,{run},{what},{t},{origin}")?;
                    }
                    Record::Leg(run, id, forward, a, b, n) => writeln!(
                        out,
                        "leg,{run},{id},{},{a},{b},{n}",
                        if *forward { "forward" } else { "reverse" }
                    )?,
                    Record::Reset(run, a, b, n) => writeln!(out, "reset,{run},{a},{b},{n}")?,
                    Record::Frame(t, seq, run) => writeln!(out, "frame,{t},encoded,{seq},{run}")?,
                    Record::View(t, run) => writeln!(out, "view,{t},{run}")?,
                    Record::Attempt(t, kind, seq, run) => {
                        writeln!(out, "attempt,{t},{kind},{seq},{run}")?
                    }
                    Record::Visibility(t, shown) => {
                        writeln!(out, "visibility,{t},{}", u8::from(*shown))?
                    }
                    Record::Geometry(t, w, h, d) => writeln!(out, "geometry,{t},{w},{h},{d}")?,
                    Record::Backend(t, class, api, name) => writeln!(
                        out,
                        "backend,{t},{},{},{}",
                        quote(class),
                        quote(api),
                        quote(name)
                    )?,
                    Record::Error(msg) => writeln!(out, "error,{}", quote(msg))?,
                }
            }
            if let Err(e) = run_result {
                writeln!(out, "error,{}", quote(&e.to_string()))?;
            }
            if self.overflow.get() {
                writeln!(out, "error,trace-capacity-exceeded")?;
            }
            out.flush()?;
        }
        if self.overflow.get() || self.incomplete.get() {
            return Err(io::Error::other("animation trace incomplete"));
        }
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fps_counts_actual_draws_and_reaches_idle_without_new_frames() {
        let mut f = Fps::default();
        let a = Instant::now();
        assert!(f.drew(a));
        f.drew(a + Duration::from_millis(15));
        assert_eq!(f.sample(a + Duration::from_millis(20)), Some(2));
        assert_eq!(f.sample(a + Duration::from_millis(1120)), Some(0));
        assert!(f.due.is_none());
    }
    #[test]
    fn visibility_edges_survive_same_poll_hide_show_and_drop_hud_wakes() {
        let m = Meter::new(true).unwrap();
        m.set_visible(true);
        m.fps.borrow_mut().drew(Instant::now());
        m.framerate.set(45);
        m.set_visible(false);
        m.set_visible(false);
        assert!(m.fps.borrow().due.is_none());
        assert_eq!(m.framerate.get(), 0);
        m.set_visible(true);
        let rows: Vec<_> = m
            .rows
            .borrow()
            .iter()
            .filter_map(|row| match row {
                Record::Visibility(tick, visible) => Some((*tick, *visible)),
                _ => None,
            })
            .collect();
        assert_eq!(
            rows.iter().map(|(_, v)| *v).collect::<Vec<_>>(),
            [true, false, true]
        );
        assert!(rows.windows(2).all(|p| p[0].0 <= p[1].0));
    }
    #[test]
    fn adapter_csv_is_escaped() {
        assert_eq!(quote("A,\"B\""), "\"A,\"\"B\"\"\"");
    }
    #[test]
    fn qpc_and_instant_move_together() {
        let c = Clock::new().unwrap();
        let at = c.origin + Duration::from_secs(1);
        assert_eq!(c.at(at) - c.at(c.origin), c.frequency);
    }
}
