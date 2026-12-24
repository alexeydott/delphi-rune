// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal, opt-in geometry ledger for a bounded native child presenter.
//! No C exports yet. Future owner-thread ABI calls must use the existing
//! with_session / generation checks, enable this ledger explicitly, and copy
//! the entire bounded snapshot (never expose a mutable pointer to Rune).
use super::super::{
    ribbon::menu::{configure_geometry, dismiss_geometry, inspect_plan, MenuPlan},
    WindowState,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct PhysicalRect {
    pub left: u32,
    pub top: u32,
    pub right: u32,
    pub bottom: u32,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Status {
    Closed,
    Pending,
    Presented,
    Unsupported,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Fence {
    pub session: u64,
    pub binding: u32,
    pub viewport: u64,
    pub frame: u64,
    pub popup: u64,
}
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Snapshot {
    pub fence: Fence,
    pub status: Status,
    pub rects: Vec<PhysicalRect>,
}

/// Use the real physical viewport and outward rounding; never introduce a
/// negative rectangle, an overflow, or a native hit area outside this surface.
fn physical_rect(
    rect: [f32; 4],
    opacity: f32,
    pixels: (u32, u32),
    scale: f32,
) -> Option<PhysicalRect> {
    let [x, y, w, h] = rect.map(f64::from);
    let k = f64::from(scale);
    if ![x, y, w, h, k].iter().all(|v| v.is_finite())
        || !opacity.is_finite()
        || opacity <= 0.0
        || w <= 0.0
        || h <= 0.0
        || k <= 0.0
    {
        return None;
    }
    let clip_x = |v: f64| v.clamp(0.0, f64::from(pixels.0)) as u32;
    let clip_y = |v: f64| v.clamp(0.0, f64::from(pixels.1)) as u32;
    let r = PhysicalRect {
        left: clip_x((x * k).floor()),
        top: clip_y((y * k).floor()),
        right: clip_x(((x + w) * k).ceil()),
        bottom: clip_y(((y + h) * k).ceil()),
    };
    (r.left < r.right && r.top < r.bottom).then_some(r)
}

fn compatible_viewport(rt: &rune::Runtime<WindowState>, pixels: (u32, u32), scale: f32) -> bool {
    let (vw, vh) = rt.window_viewport();
    // LayerHost may clamp requested dimensions. Never authorize a different
    // logical zoom or physical window extent, even before its next draw.
    rt.zoom() == 1.0
        && rt.window_scale() == scale
        && (f64::from(vw) * f64::from(scale) - f64::from(pixels.0)).abs() <= 0.5
        && (f64::from(vh) * f64::from(scale) - f64::from(pixels.1)).abs() <= 0.5
}

fn collect(
    rt: &rune::Runtime<WindowState>,
    plan: &MenuPlan,
    pixels: (u32, u32),
    scale: f32,
) -> Option<Vec<PhysicalRect>> {
    let MenuPlan::Open { keys, .. } = plan else {
        return None;
    };
    if keys.is_empty() || keys.len() > 33 {
        return None;
    }
    if !compatible_viewport(rt, pixels, scale) {
        return None;
    }
    let elements = rt.elements();
    let mut rects = Vec::with_capacity(keys.len());
    for key in keys {
        let marker = plan.marker(key)?;
        let mut matches = elements.iter().filter(|e| {
            !e.exiting
                && e.role == "menu"
                && e.key.as_deref() == Some(key)
                && e.test_id.as_deref() == Some(&marker)
        });
        let e = matches.next()?;
        if matches.next().is_some() {
            return None;
        }
        // Elements lists last-frame presented and exiting slots. The exact
        // geometry marker above excludes old/reused keys and exit remnants.
        // Reject non-presented slots as well, instead of relying on target.
        let (rect, opacity) = rt.presented(key)?;
        if e.rect != rect {
            return None;
        }
        rects.push(physical_rect(
            e.visible,
            opacity * e.layer_opacity,
            pixels,
            scale,
        )?);
    }
    Some(rects)
}

/// Never use a frame from before the last binding/geometry/visibility change.
/// A pending frame or stale cached marker yields no popup rectangles.
pub(super) struct PopupOverlay {
    enabled: bool,
    valid: bool,
    session: u64,
    binding: u32,
    viewport: u64,
    frame: u64,
    pixels: (u32, u32),
    scale: f32,
    cached: Option<(MenuPlan, Vec<PhysicalRect>)>,
}
impl PopupOverlay {
    pub fn new(session: u64, binding: u32, pixels: (u32, u32), scale: f32) -> Self {
        Self {
            enabled: false,
            valid: true,
            session,
            binding,
            viewport: 1,
            frame: 0,
            pixels,
            scale,
            cached: None,
        }
    }
    pub fn set_enabled(&mut self, rt: &mut rune::Runtime<WindowState>, value: bool) {
        if value == self.enabled {
            return;
        }
        self.enabled = value;
        self.invalidate();
        rt.update(|s, _| configure_geometry(s, value));
    }
    pub fn is_enabled(&self) -> bool {
        self.enabled
    }

    pub fn geometry(&self) -> ((u32, u32), f32) {
        (self.pixels, self.scale)
    }

    /// Called before losing native focus/visibility or unbinding. Only plain
    /// supported menu gestures are closed here; no owner callback or replay.
    pub fn focus_lost(&mut self, rt: &mut rune::Runtime<WindowState>) {
        if !self.enabled {
            return;
        }
        let token = inspect_plan(&rt.state).token();
        if token != 0 {
            rt.update(|s, _| {
                dismiss_geometry(s, token);
            });
        }
        self.cached = None;
    }

    fn invalidate(&mut self) {
        self.cached = None;
        if let Some(next) = self.viewport.checked_add(1) {
            self.viewport = next
        } else {
            self.valid = false;
        }
    }
    pub fn rebind(&mut self, binding: u32, pixels: (u32, u32), scale: f32) {
        self.binding = binding;
        self.pixels = pixels;
        self.scale = scale;
        self.invalidate();
    }
    pub fn resize(&mut self, pixels: (u32, u32), scale: f32) {
        if self.pixels == pixels && self.scale == scale {
            return;
        }
        self.pixels = pixels;
        self.scale = scale;
        self.invalidate();
    }
    pub fn visibility_changed(&mut self) {
        self.invalidate();
    }

    /// Call after every actual draw, including immediate keyboard resolution
    /// in the embedded input path. A false draw must never validate geometry.
    pub fn after_frame(&mut self, rt: &rune::Runtime<WindowState>, drew: bool) {
        if !self.enabled || !self.valid || !drew {
            return;
        }
        let Some(next) = self.frame.checked_add(1) else {
            self.valid = false;
            self.cached = None;
            return;
        };
        self.frame = next;
        let plan = inspect_plan(&rt.state);
        self.cached = collect(rt, &plan, self.pixels, self.scale).map(|rects| (plan, rects));
    }
    pub fn snapshot(&self, rt: &rune::Runtime<WindowState>, live: bool) -> Snapshot {
        let plan = if self.enabled && live && self.valid {
            let plan = inspect_plan(&rt.state);
            if matches!(plan, MenuPlan::Open { .. })
                && !compatible_viewport(rt, self.pixels, self.scale)
            {
                // The old presented region is invalid for this physical
                // viewport. Keep the logical token while waiting for resize.
                // A later actual frame may validate it.
                return Snapshot {
                    fence: Fence {
                        session: self.session,
                        binding: self.binding,
                        viewport: self.viewport,
                        frame: self.frame,
                        popup: plan.token(),
                    },
                    status: Status::Pending,
                    rects: Vec::new(),
                };
            }
            plan
        } else {
            MenuPlan::Closed
        };
        let fence = Fence {
            session: self.session,
            binding: self.binding,
            viewport: self.viewport,
            frame: self.frame,
            popup: plan.token(),
        };
        let mut rects = Vec::new();
        let status = match plan {
            MenuPlan::Closed => Status::Closed,
            MenuPlan::Unsupported => Status::Unsupported,
            MenuPlan::Open { .. } => {
                if let Some((p, r)) = self.cached.as_ref().filter(|(p, _)| p == &plan) {
                    debug_assert_eq!(p, &plan);
                    rects = r.clone();
                    Status::Presented
                } else {
                    Status::Pending
                }
            }
        };
        Snapshot {
            fence,
            status,
            rects,
        }
    }
    pub fn dismiss(
        &mut self,
        rt: &mut rune::Runtime<WindowState>,
        live: bool,
        expected: Fence,
    ) -> bool {
        let current = self.snapshot(rt, live).fence;
        // A frame may advance while the same gesture remains open. Geometry
        // changes are fenced by viewport; a reopened root has a new token.
        if expected.popup == 0
            || current.popup != expected.popup
            || current.session != expected.session
            || current.binding != expected.binding
            || current.viewport != expected.viewport
            || expected.frame > current.frame
        {
            return false;
        }
        let mut closed = false;
        rt.update(|s, _| closed = dismiss_geometry(s, expected.popup));
        if closed {
            self.cached = None;
        }
        closed
    }
}

#[cfg(test)]
#[path = "gui_embedded_popup_tests.rs"]
mod tests;
