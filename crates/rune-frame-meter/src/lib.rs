// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Shared Rune drawn-frame and backend observer for the bridge and native comparison.
//!
//! The passive mode only updates a window title. Interactive comparison mode may
//! request a normal Step operation; externally driven traced comparisons do not
//! construct this observer. It does not own application state or render a scene.
use rune::{App, FrameOutcome, RenderTier, Tx};
use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::rc::Rc;
use std::time::{Duration, Instant};

const WINDOW: Duration = Duration::from_secs(1);
const SAMPLE: Duration = Duration::from_millis(250);
const STEP: Duration = Duration::from_millis(7);

pub struct Live {
    base_title: String,
    loading: Cell<bool>,
    metrics_only: bool,
    total: Cell<u64>,
    last_step: Cell<Option<Instant>>,
    next_sample: Cell<Option<Instant>>,
    frames: RefCell<VecDeque<Instant>>,
    backend: RefCell<String>,
    dirty: Cell<bool>,
    last_stats: RefCell<String>,
}

impl Live {
    pub fn new(title: String, load: bool) -> Rc<Self> {
        Self::mode(title, load, false)
    }

    /// A passive completion meter for ordinary demo windows; never dispatches Step.
    pub fn new_metrics(title: String) -> Rc<Self> {
        Self::mode(title, false, true)
    }

    fn mode(title: String, load: bool, metrics_only: bool) -> Rc<Self> {
        Rc::new(Self {
            base_title: title,
            loading: Cell::new(load),
            metrics_only,
            total: Cell::new(0),
            last_step: Cell::new(None),
            next_sample: Cell::new(None),
            frames: RefCell::new(VecDeque::new()),
            backend: RefCell::new("Starting".into()),
            dirty: Cell::new(true),
            last_stats: RefCell::new(if metrics_only { "FPS (drawn): 0 | frames: 0" } else { "0 FPS drawn | p95 gap --" }.into()),
        })
    }

    pub fn caption(&self) -> &'static str {
        if self.loading.get() { "Stop load" } else { "Start load" }
    }

    pub fn toggle(&self, tx: &mut Tx) {
        if self.metrics_only { return; }
        self.loading.set(!self.loading.get());
        self.last_step.set(None);
        self.dirty.set(true);
        tx.wake_after(Duration::ZERO);
    }

    fn prune(frames: &mut VecDeque<Instant>, now: Instant) {
        while frames.front().is_some_and(|t| now.saturating_duration_since(*t) >= WINDOW) {
            frames.pop_front();
        }
    }

    fn note_frame(&self, at: Instant) -> bool {
        self.total.set(self.total.get().saturating_add(1));
        let mut frames = self.frames.borrow_mut();
        Self::prune(&mut frames, at);
        frames.push_back(at);
        if self.next_sample.get().is_none() {
            self.next_sample.set(Some(at));
            true
        } else { false }
    }

    fn sample(&self, now: Instant) {
        let mut frames = self.frames.borrow_mut();
        Self::prune(&mut frames, now);
        let mut prior = None::<Instant>;
        let mut gaps = Vec::with_capacity(frames.len().saturating_sub(1));
        for &at in frames.iter() {
            if let Some(p) = prior {
                gaps.push(at.saturating_duration_since(p).as_secs_f64()*1000.);
            }
            prior=Some(at);
        }
        gaps.sort_by(f64::total_cmp);
        let p95 = if gaps.is_empty() { "--".into() } else {
            let at = (gaps.len() as f64 * 0.95).ceil() as usize - 1;
            format!("{:.1} ms",gaps[at])
        };
        let next=if self.metrics_only {
            format!("FPS (drawn): {} | frames: {}",frames.len(),self.total.get())
        } else { format!("{} FPS drawn | p95 gap {}",frames.len(),p95) };
        if *self.last_stats.borrow()!=next {
            self.last_stats.replace(next);
            self.dirty.set(true);
        }
        self.next_sample.set((!frames.is_empty()).then_some(now+SAMPLE));
    }

    // True means: dispatch exactly one normal Step operation. The caller
    // owns the actual state changes. The scheduler never draws a fake frame.
    pub fn tick(&self, tx:&mut Tx) -> bool {
        let now=Instant::now();
        if self.next_sample.get().is_some_and(|due| now>=due) { self.sample(now); }
        if self.dirty.replace(false) {
            if self.metrics_only {
                tx.set_title(format!("{} | {} | {}", self.base_title, self.backend.borrow(), self.last_stats.borrow()));
            } else {
                tx.set_title(format!("{} | {} | {} | {}", self.base_title,
                    self.backend.borrow(), if self.loading.get() {"LOAD"} else {"IDLE"}, self.last_stats.borrow()));
            }
        }
        if let Some(due)=self.next_sample.get() { tx.wake_after(due.saturating_duration_since(now)); }
        if !self.loading.get() || !tx.window_visible() {
            self.last_step.set(None);
            return false;
        }
        let remaining=self.last_step.get().map_or(Duration::ZERO,|last| STEP.saturating_sub(now.saturating_duration_since(last)));
        if remaining>Duration::ZERO { tx.wake_after(remaining); return false; }
        self.last_step.set(Some(now));
        tx.wake_after(STEP);
        true
    }

    pub fn observe<S:'static>(self:&Rc<Self>, app:App<S>)->App<S> {
        let handle=app.handle();
        let wake=handle.clone();
        let meter=self.clone();
        let backend=self.clone();
        app.on_frame_encoded(move |e| {
            if e.outcome()==FrameOutcome::Drawn && meter.note_frame(e.at()) { wake.wake(); }
        }).on_frame_drawn(move |rt| {
            let tier=rt.render_tier();
            let name=match tier {
                Some(RenderTier::SoftwareCpu)=>"CPU".to_owned(),
                Some(RenderTier::HardwareGpu)|Some(RenderTier::SoftwareGpu)=>{
                    let label=if tier==Some(RenderTier::HardwareGpu) {"GPU"} else {"Software GPU"};
                    handle.gpu_adapter_info().map_or_else(|| label.into(),|a| format!("{label} {:?}",a.backend))
                }
                _=>"Renderer unknown".to_owned(),
            };
            if *backend.backend.borrow()!=name {
                backend.backend.replace(name);
                backend.dirty.set(true);
                handle.wake();
            }
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn passive_meter_retains_total_when_idle() {
        let m=Live::new_metrics("Test".into());
        let t=Instant::now();
        m.note_frame(t);
        m.note_frame(t+Duration::from_millis(12));
        m.sample(t+Duration::from_millis(20));
        assert_eq!(&*m.last_stats.borrow(),"FPS (drawn): 2 | frames: 2");
        m.sample(t+Duration::from_millis(1100));
        assert_eq!(&*m.last_stats.borrow(),"FPS (drawn): 0 | frames: 2");
        assert!(!m.loading.get());
    }
    #[test]
    fn actual_frame_completions_are_counted_and_drain_to_zero() {
        let m=Live::new("Test".into(),false);
        let t=Instant::now();
        assert!(m.note_frame(t));
        assert!(!m.note_frame(t+Duration::from_millis(10)));
        m.sample(t+Duration::from_millis(20));
        assert_eq!(&*m.last_stats.borrow(),"2 FPS drawn | p95 gap 10.0 ms");
        m.sample(t+Duration::from_millis(1100));
        assert_eq!(&*m.last_stats.borrow(),"0 FPS drawn | p95 gap --");
        assert!(m.next_sample.get().is_none());
    }
}
