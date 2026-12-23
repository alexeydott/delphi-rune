// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Experimental UI-only bridge controls. No model transaction or public C symbol is needed.
use super::WindowState;
use rune::{AppHandle, CpuFirst, RenderTier};
use std::cell::{Cell, RefCell};
use std::fs::File;
use std::io::{BufWriter, Write};
use std::rc::Rc;
use std::sync::mpsc::{Receiver, TryRecvError};
use std::time::Instant;

type Reply = Receiver<Result<(), String>>;
type Output = Rc<RefCell<BufWriter<File>>>;

pub(super) const CPU_CONTROL: &str = "StressRendererCPU";
pub(super) const AUTO_CONTROL: &str = "StressRendererAuto";

pub(super) fn mode_for(name: &str) -> Option<CpuFirst> {
    match name {
        CPU_CONTROL => Some(CpuFirst::Only),
        AUTO_CONTROL => Some(CpuFirst::Auto),
        _ => None,
    }
}

pub(super) struct Live {
    last_accepted: Cell<CpuFirst>,
    serial: Cell<u64>,
    handle: RefCell<Option<AppHandle<WindowState>>>,
    pending: RefCell<Option<(u64, CpuFirst, Reply)>>,
    trace: RefCell<Option<(Output, Instant)>>,
    error: RefCell<Option<String>>,
    drawn: RefCell<Option<String>>,
}

impl Live {
    pub(super) fn new(initial: CpuFirst) -> Self {
        Self {
            last_accepted: Cell::new(initial),
            serial: Cell::new(0),
            handle: RefCell::new(None),
            pending: RefCell::new(None),
            trace: RefCell::new(None),
            error: RefCell::new(None),
            drawn: RefCell::new(None),
        }
    }

    pub(super) fn bind(&self, handle: AppHandle<WindowState>) {
        self.handle.replace(Some(handle));
    }

    pub(super) fn unbind(&self) {
        self.handle.take();
        self.pending.take();
        self.trace.take();
    }

    pub(super) fn bind_trace(&self, trace: Output, start: Instant) {
        self.trace.replace(Some((trace, start)));
    }

    fn trace(&self, event: &str, serial: u64, mode: CpuFirst, detail: &str) {
        if let Some((trace, start)) = self.trace.borrow().as_ref() {
            let time = start.elapsed().as_micros();
            let detail = detail.replace(['\n', '\r', ','], " ");
            let mut out = trace.borrow_mut();
            let _ = writeln!(out, "policy,{time},{serial},{event},{mode:?},{detail}");
            let _ = out.flush();
        }
    }

    pub(super) fn request(&self, mode: CpuFirst) {
        self.poll();
        let serial = self.serial.get().saturating_add(1);
        self.serial.set(serial);
        self.error.take();
        self.trace("request", serial, mode, "");
        let result = self
            .handle
            .borrow()
            .as_ref()
            .ok_or_else(|| "Window is not running".to_owned())
            .and_then(|handle| handle.request_live_renderer_policy(mode));
        match result {
            Ok(reply) => {
                if let Some((old, prev, _)) = self.pending.replace(Some((serial, mode, reply))) {
                    self.trace("superseded", old, prev, "");
                }
            }
            Err(reason) => {
                self.trace("rejected", serial, mode, &reason);
                self.error.replace(Some(reason));
            }
        }
    }

    pub(super) fn poll(&self) -> bool {
        let mut pending = self.pending.borrow_mut();
        let Some((serial, mode, reply)) = pending.as_ref() else {
            return false;
        };
        let result = match reply.try_recv() {
            Ok(result) => result,
            Err(TryRecvError::Empty) => return false,
            Err(TryRecvError::Disconnected) => {
                Err("Window closed before applying the switch".into())
            }
        };
        let (serial, mode) = (*serial, *mode);
        pending.take();
        match result {
            Ok(()) => {
                self.trace("accepted", serial, mode, "");
                self.last_accepted.set(mode);
            }
            Err(reason) => {
                self.trace("rejected", serial, mode, &reason);
                self.error.replace(Some(reason));
            }
        }
        true
    }

    pub(super) fn note_drawn(&self, tier: Option<RenderTier>, gpu: Option<String>) {
        let next = match tier {
            Some(RenderTier::HardwareGpu) => gpu.unwrap_or_else(|| "Hardware GPU".into()),
            Some(RenderTier::SoftwareGpu) => "Software GPU".into(),
            Some(RenderTier::SoftwareCpu) => "CPU".into(),
            _ if self.drawn.borrow().is_none() => "Backend unreported".into(),
            _ => return, // Keep the last actually shown backend during preparation.
        };
        let mut drawn = self.drawn.borrow_mut();
        if drawn.as_deref() == Some(&next) {
            return;
        }
        *drawn = Some(next);
        drop(drawn);
        if let Some(handle) = self.handle.borrow().as_ref() {
            handle.update(|_, _| {});
        }
    }

    pub(super) fn caption(&self) -> String {
        self.drawn
            .borrow()
            .clone()
            .unwrap_or_else(|| "Renderer starting".into())
    }

    pub(super) fn details(&self) -> String {
        if let Some(reason) = &*self.error.borrow() {
            return format!("Policy rejected: {reason}");
        }
        if let Some((_, mode, _)) = self.pending.borrow().as_ref() {
            return format!("Requested: {mode:?}");
        }
        format!(
            "Last accepted: {}",
            match self.last_accepted.get() {
                CpuFirst::Only => "CPU",
                CpuFirst::Off => "GPU",
                _ => "Auto",
            }
        )
    }
}
