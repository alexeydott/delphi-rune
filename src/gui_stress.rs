// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in instrumentation exclusively for the separate render stress executable.
use std::{
    cell::RefCell,
    fs::File,
    io::{BufWriter, Write},
    rc::Rc,
    time::Instant,
};

type Output = Rc<RefCell<BufWriter<File>>>;

use crate::stress_fixture::{self as fixture, StressGrid};
use rune::{AppHandle, FrameOutcome, RenderTier, Tx};
use std::cell::Cell;
use std::collections::VecDeque;
use std::time::Duration;

const SAMPLE: Duration = Duration::from_millis(250);
const WINDOW: Duration = Duration::from_secs(1);
// Wake the native display scheduler; the upper bound also avoids stepping twice
// on a rapid native input/poll burst within a single frame.
const LOAD_STEP: Duration = Duration::from_millis(7);
const GRID_SETTLE: Duration = Duration::from_millis(180);

#[derive(Clone, Copy, PartialEq, Eq)]
enum Backend {
    Starting,
    Cpu,
    HardwareGpu,
    SoftwareGpu,
    Unreported,
}
impl Backend {
    fn label(self) -> &'static str {
        match self {
            Self::Starting => "Starting",
            Self::Cpu => "CPU",
            Self::HardwareGpu => "Hardware GPU",
            Self::SoftwareGpu => "Software GPU",
            Self::Unreported => "Backend unreported",
        }
    }

    fn from_drawn(self, tier: Option<RenderTier>) -> Self {
        match tier {
            Some(RenderTier::SoftwareCpu) => Self::Cpu,
            Some(RenderTier::HardwareGpu) => Self::HardwareGpu,
            Some(RenderTier::SoftwareGpu) => Self::SoftwareGpu,
            _ if self == Self::Starting => Self::Unreported,
            _ => self, // During handover keep the last proven backend, not the requested policy.
        }
    }
}

#[derive(Clone, Copy)]
struct GridChange {
    stamp: crate::host::ViewStamp,
    next: StressGrid,
    due: Instant,
}

#[derive(Default)]
struct Meter {
    frames: VecDeque<Instant>,
    total: u64,
    due: Option<Instant>,
    shown: usize,
}

impl Meter {
    fn prune(&mut self, now: Instant) {
        while self
            .frames
            .front()
            .is_some_and(|at| now.saturating_duration_since(*at) >= WINDOW)
        {
            self.frames.pop_front();
        }
    }

    /// Arming a sleeping meter needs one UI wake, not a model update/redraw.
    fn note_drawn(&mut self, at: Instant) -> bool {
        self.prune(at);
        self.frames.push_back(at);
        self.total += 1;
        if self.due.is_none() {
            self.due = Some(at);
            true
        } else {
            false
        }
    }

    fn sample(&mut self, now: Instant) -> Option<usize> {
        if self.due.is_none_or(|due| now < due) {
            return None;
        }
        self.prune(now);
        self.due = (!self.frames.is_empty()).then_some(now + SAMPLE);
        Some(self.frames.len())
    }
}

/// Stand-only hooks. Observing FPS never mutates the bridge model or requests a UI commit.
pub(super) struct Stress {
    title: String,
    grid: Cell<StressGrid>,
    input_error: Cell<bool>,
    viewport_trace: Cell<Option<(u32, u32, u32)>>,
    geometry_trace: Cell<Option<(u32, u32, u32, u32)>>,
    pending_grid: Cell<Option<GridChange>>,
    backend: Cell<Backend>,
    title_dirty: Cell<bool>,
    shown: Cell<bool>,
    load: Cell<bool>,
    phase: Cell<usize>,
    last_step: Cell<Option<Instant>>,
    meter: RefCell<Meter>,
    trace: RefCell<Option<(Output, Instant)>>,
}

impl Stress {
    pub(super) fn new(title: String, grid: StressGrid, load: bool) -> Self {
        Self {
            title,
            grid: Cell::new(grid),
            input_error: Cell::new(false),
            viewport_trace: Cell::new(None),
            geometry_trace: Cell::new(None),
            pending_grid: Cell::new(None),
            backend: Cell::new(Backend::Starting),
            title_dirty: Cell::new(false),
            shown: Cell::new(true),
            load: Cell::new(load),
            phase: Cell::new(0),
            last_step: Cell::new(None),
            meter: RefCell::new(Meter::default()),
            trace: RefCell::new(None),
        }
    }

    pub(super) fn title(&self, fps: usize) -> String {
        format!(
            "{} | FPS (drawn): {fps} | {}",
            self.title,
            self.backend.get().label()
        )
    }

    fn bind(&self, trace: Output, start: Instant) {
        self.trace.replace(Some((trace, start)));
        self.trace_scene();
    }

    fn trace_scene(&self) {
        if let Some((trace, start)) = self.trace.borrow().as_ref() {
            let time = start.elapsed().as_micros();
            let grid = self.grid.get();
            let mut out = trace.borrow_mut();
            let _ = writeln!(
                out,
                "scene,{time},{},{},{},{}",
                grid.rows(),
                grid.cols(),
                grid.cells(),
                self.load.get()
            );
            let _ = out.flush();
        }
    }

    fn note_frame(&self, e: &rune::FrameEncoded, wake: &AppHandle<super::WindowState>) {
        if e.outcome() == FrameOutcome::Drawn && self.meter.borrow_mut().note_drawn(e.at()) {
            wake.wake();
        }
    }

    fn note_backend(&self, tier: Option<RenderTier>, wake: &AppHandle<super::WindowState>) {
        let old = self.backend.get();
        let next = old.from_drawn(tier);
        if next != old {
            self.backend.set(next);
            if !self.title_dirty.replace(true) {
                wake.wake();
            }
        }
    }

    /// Keep a bound-clamped control actionable: an immediate inverse must cancel
    /// a queued step even before the committed count moves away from that bound.
    pub(super) fn has_control(&self, name: &str) -> bool {
        matches!(name, fixture::LOAD | fixture::APPLY) || self.grid.get().adjust(name).is_some()
    }

    pub(super) fn grid(&self) -> StressGrid {
        self.grid.get()
    }

    pub(super) fn phase(&self) -> usize {
        self.phase.get()
    }

    pub(super) fn input_error(&self) -> bool {
        self.input_error.get()
    }

    pub(super) fn apply_input(
        &self,
        stamp: crate::host::ViewStamp,
        rows: &str,
        cols: &str,
        tx: &mut Tx,
    ) {
        let next = fixture::parse_axis(rows)
            .zip(fixture::parse_axis(cols))
            .and_then(|(r, c)| StressGrid::new(r, c));
        self.input_error.set(next.is_none());
        if let Some(next) = next {
            self.pending_grid.set(Some(GridChange {
                stamp,
                next,
                due: Instant::now(),
            }));
            tx.wake_after(Duration::ZERO);
        } else {
            self.pending_grid.set(None);
        }
    }

    pub(super) fn trace_geometry(&self, width: f32, height: f32, scale: f32, slots: u32) {
        let record = (width.to_bits(), height.to_bits(), scale.to_bits(), slots);
        if self.geometry_trace.replace(Some(record)) == Some(record) {
            return;
        }
        if let Some((trace, start)) = self.trace.borrow().as_ref() {
            let time = start.elapsed().as_micros();
            let mut out = trace.borrow_mut();
            let _ = writeln!(out, "grid_geometry,{time},{width},{height},{scale},{slots}");
            let _ = out.flush();
        }
    }

    pub(super) fn trace_viewport(&self, v: fixture::Viewport) {
        let record = (v.first, v.end, v.stripes);
        if self.viewport_trace.replace(Some(record)) == Some(record) {
            return;
        }
        if let Some((trace, start)) = self.trace.borrow().as_ref() {
            let time = start.elapsed().as_micros();
            let mut out = trace.borrow_mut();
            let _ = writeln!(out, "grid_view,{time},{},{},{}", v.first, v.end, v.stripes);
            let _ = out.flush();
        }
    }

    pub(super) fn load_caption(&self) -> &'static str {
        if self.load.get() {
            "Stop load"
        } else {
            "Start load"
        }
    }

    pub(super) fn press(&self, stamp: crate::host::ViewStamp, name: &str, tx: &mut Tx) -> bool {
        if name == fixture::LOAD {
            self.load.set(!self.load.get());
            self.phase.set(0);
            self.last_step.set(None);
            self.trace_scene();
            return true;
        }
        let Some(next) = self.queue_grid(stamp, name, Instant::now()) else {
            return false;
        };
        let cleared_error = self.input_error.replace(false);
        if let Some((trace, start)) = self.trace.borrow().as_ref() {
            let time = start.elapsed().as_micros();
            let _ = writeln!(
                trace.borrow_mut(),
                "grid_request,{time},{},{}",
                next.rows(),
                next.cols()
            );
        }
        if self.pending_grid.get().is_some() {
            tx.wake_after(GRID_SETTLE);
        }
        // Coalesce consecutive dimension changes. The view and summary use only committed settings.
        if !cleared_error {
            tx.live_only();
        }
        true
    }

    fn queue_grid(
        &self,
        stamp: crate::host::ViewStamp,
        name: &str,
        now: Instant,
    ) -> Option<StressGrid> {
        let applied = self.grid.get();
        let current = self
            .pending_grid
            .get()
            .filter(|change| change.stamp.epoch == stamp.epoch)
            .map_or(applied, |change| change.next);
        let next = current.adjust(name)?;
        self.pending_grid
            .set((next != applied).then_some(GridChange {
                stamp,
                next,
                due: now + GRID_SETTLE,
            }));
        Some(next)
    }

    pub(super) fn apply_grid(
        &self,
        client: &crate::host::GuiClient,
        current: crate::host::ViewStamp,
        tx: &mut Tx,
    ) {
        let Some(change) = self.pending_grid.get() else {
            return;
        };
        if change.stamp.epoch != current.epoch {
            self.pending_grid.set(None);
            return;
        }
        if !tx.window_visible() {
            return;
        }
        let now = Instant::now();
        if change.due > now {
            tx.wake_after(change.due.saturating_duration_since(now));
            return;
        }
        self.pending_grid.set(None);
        match client.set_stress_grid(change.stamp, change.next) {
            Ok(()) => {
                self.grid.set(change.next);
                self.trace_scene();
            }
            Err(code) => eprintln!("Rune stress: could not update grid: {code}"),
        }
    }

    pub(super) fn tick(&self, tx: &mut Tx) -> bool {
        let now = Instant::now();
        let visible = tx.window_visible();
        if self.shown.replace(visible) != visible {
            if let Some((trace, start)) = self.trace.borrow().as_ref() {
                let at = now.saturating_duration_since(*start).as_micros();
                let mut out = trace.borrow_mut();
                let _ = writeln!(out, "visibility,{at},{visible}");
                let _ = out.flush();
            }
        }
        let mut title_dirty = self.title_dirty.replace(false);
        let mut meter = self.meter.borrow_mut();
        if let Some(fps) = meter.sample(now) {
            title_dirty |= fps != meter.shown;
            meter.shown = fps;
            if let Some((trace, start)) = self.trace.borrow().as_ref() {
                let at = now.saturating_duration_since(*start).as_micros();
                let from = at.saturating_sub(WINDOW.as_micros());
                let mut out = trace.borrow_mut();
                let _ = writeln!(out, "fps,{at},{from},{fps},{}", meter.total);
                let _ = out.flush();
            }
        }
        if title_dirty {
            tx.set_title(self.title(meter.shown));
        }
        if let Some(due) = meter.due {
            tx.wake_after(due.saturating_duration_since(now));
        }
        // Pinned Rune wakes poll once when a window becomes visible again.
        // Let the meter drain its final trailing second, but do not continue
        // the 7 ms animation poll loop while minimized/covered.
        if !visible {
            self.last_step.set(None);
            return false;
        }
        if !self.load.get() {
            return false;
        }
        let remaining = self.last_step.get().map_or(Duration::ZERO, |last| {
            LOAD_STEP.saturating_sub(now.saturating_duration_since(last))
        });
        if remaining > Duration::ZERO {
            tx.wake_after(remaining);
            return false;
        }
        self.last_step.set(Some(now));
        self.phase
            .set((self.phase.get() + 1) % fixture::COLORS.len());
        tx.wake_after(LOAD_STEP);
        true
    }
}

pub(super) fn observe_meter(
    app: rune::App<super::WindowState>,
    stress: Rc<Stress>,
    #[cfg(feature = "live-render-switch")] live: Option<Rc<super::live_render::Live>>,
) -> rune::App<super::WindowState> {
    let wake = app.handle();
    let meter = stress.clone();
    let drawn = wake.clone();
    #[cfg(feature = "live-render-switch")]
    let mut previous = None;
    app.on_frame_encoded(move |e| meter.note_frame(e, &wake))
        .on_frame_drawn(move |rt| {
            let tier = rt.render_tier();
            stress.note_backend(tier, &drawn);
            #[cfg(feature = "live-render-switch")]
            if let Some(live) = &live {
                let adapter = drawn.gpu_adapter_info();
                if previous
                    .as_ref()
                    .is_none_or(|(t, a)| *t != tier || a != &adapter)
                {
                    live.note_drawn(
                        tier,
                        adapter
                            .as_ref()
                            .map(|a| format!("{:?} / {}", a.backend, a.name)),
                    );
                    previous = Some((tier, adapter));
                }
            }
        })
}

fn csv_field(value: &str) -> String {
    format!("\"{}\"", value.replace('"', "\"\""))
}

pub(super) fn observe(
    app: rune::App<super::WindowState>,
    path: &std::path::Path,
    stress: Option<Rc<Stress>>,
    #[cfg(feature = "live-render-switch")] live: Option<Rc<super::live_render::Live>>,
) -> std::io::Result<rune::App<super::WindowState>> {
    let output = Rc::new(RefCell::new(BufWriter::new(File::create_new(path)?)));
    let wall = std::time::SystemTime::now();
    let start = Instant::now();
    writeln!(
        output.borrow_mut(),
        "wall_ns,{}",
        wall.duration_since(std::time::UNIX_EPOCH)
            .map_err(std::io::Error::other)?
            .as_nanos()
    )?;
    #[cfg(feature = "live-render-switch")]
    if let Some(live) = &live {
        live.bind_trace(output.clone(), start);
    }
    if let Some(stress) = &stress {
        stress.bind(output.clone(), start);
    }
    let us = move |at: Instant| at.saturating_duration_since(start).as_micros();
    let (stages, encoded, pointer, keys, presented) = (
        output.clone(),
        output.clone(),
        output.clone(),
        output.clone(),
        output.clone(),
    );
    let handle = app.handle();
    let meter_wake = handle.clone();
    let trace_meter = stress.clone();
    let mut previous = None;
    #[cfg(feature = "live-render-switch")]
    let mut inspect_damage = 0u32;
    Ok(app
        .on_frame_stage(move |e| {
            if e.stage() == rune::FrameStage::Redraw {
                if let Some(seq) = e.seq() {
                    let _ = writeln!(
                        stages.borrow_mut(),
                        "stage,{seq},{:?},{}",
                        e.boundary(),
                        us(e.at())
                    );
                }
            }
        })
        .on_frame_encoded(move |e| {
            let _ = writeln!(
                encoded.borrow_mut(),
                "frame,{},{:?},{}",
                e.seq(),
                e.outcome(),
                us(e.at())
            );
            if let Some(stress) = &trace_meter {
                stress.note_frame(e, &meter_wake);
            }
        })
        .on_frame_drawn(move |rt| {
            let tier = rt.render_tier();
            if let Some(stress) = &stress {
                stress.note_backend(tier, &handle);
            }
            let a = handle.gpu_adapter_info();
            if previous
                .as_ref()
                .is_none_or(|(t, adapter)| *t != tier || adapter != &a)
            {
                let mut out = output.borrow_mut();
                #[cfg(feature = "live-render-switch")]
                if let Some(live) = &live {
                    live.note_drawn(
                        tier,
                        a.as_ref().map(|a| format!("{:?} / {}", a.backend, a.name)),
                    );
                }
                let _ = writeln!(
                    out,
                    "tier,{},{tier:?},{:?},{}",
                    us(Instant::now()),
                    a.as_ref().map(|x| x.backend),
                    csv_field(a.as_ref().map_or("", |x| x.name.as_str()))
                );
                #[cfg(feature = "live-render-switch")]
                if live.is_some() {
                    inspect_damage = 64;
                    let s = &rt.state;
                    let offset = s
                        .viewport_offsets
                        .get("Scroll")
                        .copied()
                        .unwrap_or_default();
                    let _ = writeln!(
                        out,
                        "continuity,{},{},{},{},{},{},{}",
                        us(Instant::now()),
                        s.snapshot.stamp.epoch,
                        s.snapshot.stamp.geometry_revision,
                        0, // Reserved: prior stress traces included an editor length.
                        0, // Reserved: prior stress traces included an editor caret.
                        offset[0],
                        offset[1]
                    );
                }
                previous = Some((tier, a));
                let _ = out.flush();
            }
            #[cfg(feature = "live-render-switch")]
            if inspect_damage > 0 {
                inspect_damage -= 1;
                // Limit allocations in frame_damage() to a few frames after each renderer change.
                let _ = writeln!(
                    output.borrow_mut(),
                    "damage,{},{tier:?},{}",
                    us(Instant::now()),
                    csv_field(&format!("{:?}", rt.frame_damage().presented))
                );
            }
        })
        .on_window_pointer(move |e| {
            if matches!(e.kind(), rune::WindowPointerKind::Scroll) {
                let t = e.input_time().map_or_else(|| us(e.at()), us);
                let _ = writeln!(pointer.borrow_mut(), "wheel,{},{t}", us(e.at()));
            }
        })
        .on_window_key(move |e| {
            if e.pressed() && e.has_focus() {
                let t = e.input_time().map_or_else(|| us(e.at()), us);
                let _ = writeln!(keys.borrow_mut(), "key,{},{t}", us(e.at()));
            }
        })
        .on_frame_presented(move |e| {
            let t = e.presented_at().map(us).unwrap_or_default();
            let _ = writeln!(presented.borrow_mut(), "present,{},{}", e.seq(), t);
        }))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn trailing_window_counts_draws_then_disarms_after_idle() {
        let mut m = Meter::default();
        let start = Instant::now();
        assert!(m.note_drawn(start));
        assert_eq!(m.sample(start), Some(1));
        assert!(!m.note_drawn(start + Duration::from_millis(200)));
        assert_eq!(m.sample(start + Duration::from_millis(240)), None);
        assert_eq!(m.sample(start + SAMPLE), Some(2));
        // At exactly one second the earliest frame is outside (from, now].
        assert_eq!(m.sample(start + WINDOW), Some(1));
        assert_eq!(m.sample(start + WINDOW + SAMPLE), Some(0));
        assert!(m.due.is_none());
        assert_eq!(m.total, 2);
        // A later interaction re-arms without counting timers as frames.
        assert!(m.note_drawn(start + 2 * WINDOW));
        assert_eq!(m.sample(start + 2 * WINDOW), Some(1));
    }

    #[test]
    fn rapid_grid_actions_coalesce_and_can_cancel_back_to_the_applied_size() {
        let base = StressGrid::new(440, 84).unwrap();
        let s = Stress::new(fixture::TITLE.to_owned(), base, false);
        let stamp = crate::host::ViewStamp::default();
        let now = Instant::now();
        for (i, (button, dims)) in [
            (fixture::ROW_PLUS, (480, 84)),
            (fixture::COL_PLUS, (480, 96)),
            (fixture::ROW_MINUS, (440, 96)),
            (fixture::COL_MINUS, (440, 84)),
        ]
        .into_iter()
        .enumerate()
        {
            let at = now + Duration::from_millis((i as u64) * 100);
            let next = s.queue_grid(stamp, button, at).unwrap();
            assert_eq!((next.rows(), next.cols()), dims);
            if i < 3 {
                assert_eq!(s.pending_grid.get().unwrap().due, at + GRID_SETTLE);
            }
        }
        assert!(s.pending_grid.get().is_none());
        assert_eq!(s.grid.get(), base);
    }

    #[test]
    fn immediate_inverse_also_works_at_both_committed_bounds() {
        let stamp = crate::host::ViewStamp::default();
        for (grid, first, second) in [
            (
                StressGrid::new(1, 1).unwrap(),
                fixture::ROW_PLUS,
                fixture::ROW_MINUS,
            ),
            (
                StressGrid::new(u32::MAX as usize, u32::MAX as usize).unwrap(),
                fixture::COL_MINUS,
                fixture::COL_PLUS,
            ),
        ] {
            let stress = Stress::new(fixture::TITLE.to_owned(), grid, false);
            assert!(stress.has_control(first) && stress.has_control(second));
            let start = Instant::now();
            let a = stress.queue_grid(stamp, first, start).unwrap();
            assert_ne!(a, grid);
            let b = stress
                .queue_grid(stamp, second, start + Duration::from_millis(100))
                .unwrap();
            assert_eq!(b, grid);
            assert!(stress.pending_grid.get().is_none());
        }
    }

    #[test]
    fn heading_distinguishes_unreported_backend_and_live_transitions() {
        let s = Stress::new(fixture::TITLE.to_owned(), StressGrid::default(), false);
        assert!(s.title(0).ends_with("| Starting"));
        s.backend.set(Backend::Starting.from_drawn(None));
        assert!(s.title(1).ends_with("| Backend unreported"));
        s.backend
            .set(s.backend.get().from_drawn(Some(RenderTier::HardwareGpu)));
        assert!(s.title(60).ends_with("| Hardware GPU"));
        assert!(s.backend.get().from_drawn(None) == Backend::HardwareGpu);
        s.backend
            .set(s.backend.get().from_drawn(Some(RenderTier::SoftwareCpu)));
        assert!(s.title(20).ends_with("| CPU"));
    }

    #[test]
    fn trace_adapter_with_punctuation_stays_one_csv_field() {
        assert_eq!(
            super::csv_field("llvmpipe (LLVM 21, 256 bits)"),
            "\"llvmpipe (LLVM 21, 256 bits)\""
        );
        assert_eq!(
            super::csv_field("name containing \"quotes\""),
            "\"name containing \"\"quotes\"\"\""
        );
    }
}
