// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Display-only meter for successful encoded frames, not physical scanout or timer frequency.
use rune::{App, FrameOutcome, RenderTier, Tx};
use std::{
    cell::{Cell, RefCell},
    collections::VecDeque,
    io::Write,
    rc::Rc,
    time::{Duration, Instant},
};
pub const TITLE: &str = "Road Signs - Native Rune";
const WINDOW: Duration = Duration::from_secs(1);
const STEP: Duration = Duration::from_millis(250);
pub struct Meter {
    origin: Instant,
    recent: RefCell<VecDeque<Instant>>,
    total: Cell<u64>,
    next: Cell<Option<Instant>>,
    backend: RefCell<String>,
    previous: RefCell<String>,
    fingerprint: Cell<bool>,
    trace: RefCell<Option<Vec<String>>>,
}
impl Meter {
    pub fn new(trace: bool) -> Rc<Self> {
        Rc::new(Self {
            origin: Instant::now(),
            recent: RefCell::new(VecDeque::new()),
            total: Cell::new(0),
            next: Cell::new(None),
            backend: RefCell::new("Starting".into()),
            previous: RefCell::new(String::new()),
            fingerprint: Cell::new(true),
            trace: RefCell::new(trace.then(Vec::new)),
        })
    }
    fn record(&self, row: impl FnOnce() -> String) {
        if let Some(rows) = self.trace.borrow_mut().as_mut() {
            rows.push(row())
        }
    }
    fn count(&self, at: Instant) -> bool {
        self.total.set(self.total.get().saturating_add(1));
        let mut q = self.recent.borrow_mut();
        Self::prune(&mut q, at);
        q.push_back(at);
        self.record(|| {
            format!(
                "drawn,{},{}",
                at.saturating_duration_since(self.origin).as_nanos(),
                self.total.get()
            )
        });
        if self.next.get().is_none() {
            self.next.set(Some(at));
            true
        } else {
            false
        }
    }
    fn prune(q: &mut VecDeque<Instant>, now: Instant) {
        while q
            .front()
            .is_some_and(|t| now.saturating_duration_since(*t) >= WINDOW)
        {
            q.pop_front();
        }
    }
    fn sample(&self, now: Instant) -> Option<String> {
        let mut q = self.recent.borrow_mut();
        Self::prune(&mut q, now);
        self.next.set((!q.is_empty()).then_some(now + STEP));
        let title = format!(
            "{TITLE} | {} | FPS (drawn): {} | frames: {}",
            self.backend.borrow(),
            q.len(),
            self.total.get()
        );
        if title == *self.previous.borrow() {
            return None;
        }
        self.previous.replace(title.clone());
        self.record(|| {
            format!(
                "title,{},{},{},{}",
                now.saturating_duration_since(self.origin).as_nanos(),
                self.total.get(),
                q.len(),
                self.backend.borrow().replace([',', '\n', '\r'], " ")
            )
        });
        Some(title)
    }
    pub fn poll(&self, tx: &mut Tx) {
        let now = Instant::now();
        let need = self.fingerprint.replace(false);
        if need || self.next.get().is_some_and(|at| at <= now) {
            if let Some(title) = self.sample(now) {
                tx.set_title(title);
            }
        }
        if let Some(at) = self.next.get() {
            tx.wake_after(at.saturating_duration_since(now));
        }
    }
    pub fn attach<S: 'static>(self: &Rc<Self>, app: App<S>) -> App<S> {
        let handle = app.handle();
        let wake = handle.clone();
        let meter = self.clone();
        let back = self.clone();
        app.on_frame_encoded(move |e| {
            if e.outcome() == FrameOutcome::Drawn && meter.count(e.at()) {
                wake.wake();
            }
        })
        .on_frame_drawn(move |rt| {
            let name = match rt.render_tier() {
                Some(RenderTier::SoftwareCpu) => "CPU".to_string(),
                Some(RenderTier::HardwareGpu) | Some(RenderTier::SoftwareGpu) => {
                    let label = if rt.render_tier() == Some(RenderTier::HardwareGpu) {
                        "GPU"
                    } else {
                        "Software GPU"
                    };
                    handle.gpu_adapter_info().map_or_else(
                        || label.into(),
                        |a| format!("{label} {:?} {}", a.backend, a.name),
                    )
                }
                _ => "Unknown renderer".into(),
            };
            if *back.backend.borrow() != name {
                back.backend.replace(name);
                back.fingerprint.set(true);
                handle.wake();
            }
        })
    }
    pub fn finish(&self, mut f: std::fs::File) -> std::io::Result<()> {
        if let Some(rows) = self.trace.borrow_mut().take() {
            writeln!(f, "meta,protocol,runesigns-drawn-v1")?;
            for row in rows {
                writeln!(f, "{row}")?;
            }
            f.flush()?;
        }
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn idle_is_zero_and_title_does_not_count() {
        let m = Meter::new(false);
        let t = m.origin;
        assert!(m.count(t));
        assert!(!m.count(t + Duration::from_millis(50)));
        assert!(m
            .sample(t + Duration::from_millis(60))
            .unwrap()
            .contains("FPS (drawn): 2 | frames: 2"));
        assert!(m
            .sample(t + Duration::from_millis(1050))
            .unwrap()
            .contains("FPS (drawn): 0 | frames: 2"));
        assert!(m.next.get().is_none());
        assert_eq!(m.total.get(), 2);
    }
}
