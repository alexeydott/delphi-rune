// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! One window-local geometry projection. It retains rectangles, not authored controls or El.
//! Fresh model fields (including edit tokens and handlers) are read even on a cache hit.
use crate::{host::ViewStamp, UiNode};
use std::cell::{Ref, RefCell};

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Rect {
    pub(super) x: f32,
    pub(super) y: f32,
    pub(super) w: f32,
    pub(super) h: f32,
}

impl From<&UiNode> for Rect {
    fn from(n: &UiNode) -> Self {
        Self::from([n.x, n.y, n.w, n.h])
    }
}

impl From<[f32; 4]> for Rect {
    fn from([x, y, w, h]: [f32; 4]) -> Self {
        Self { x, y, w, h }
    }
}

impl Rect {
    pub(super) fn size(self) -> (f32, f32) {
        (self.w, self.h)
    }
}

/// SplitPane has an eight-point divider. Use exactly the same geometry for the host
/// projection and the fixed-size preview, including the zero-width pane policy.
pub(super) fn split_sizes((w, h): (f32, f32), vertical: bool, ratio: f32) -> [(f32, f32); 2] {
    let span = if vertical { h } else { w };
    let total = (span - 8.0).max(0.0);
    let one = total * ratio;
    let two = total - one;
    if vertical {
        [(w, one), (w, two)]
    } else {
        [(one, h), (two, h)]
    }
}

pub(super) struct Projection {
    /// Root layout before the nested split-pane projections (shortcut bounds).
    window: Rect,
    /// The coordinates the Rune widget receives after all pane projections.
    painted: Rect,
    children: Vec<Self>,
}

impl Projection {
    fn capture(n: &UiNode) -> Self {
        let window = Rect::from(n);
        Self {
            window,
            painted: window,
            children: n.children.iter().map(Self::capture).collect(),
        }
    }

    fn build(root: &UiNode, width: f32, height: f32, _stress: bool) -> Self {
        let mut computed = root.layout_for_viewport(width, height);
        #[cfg(feature = "render-stress")]
        if _stress {
            crate::stress_fixture::compact_viewport(&mut computed);
        }
        let mut layout = Self::capture(&computed);
        layout.resolve_panes(&mut computed, root.fmx_layout);
        layout
    }

    fn resolve_panes(&mut self, n: &mut UiNode, fmx: bool) {
        self.painted = Rect::from(&*n);
        if !n.visible || n.w <= 0.0 || n.h <= 0.0 {
            return;
        }
        if let Some(spec) = n.data_nav.as_ref().map(|d| &d.0) {
            if spec.empty_view {
                return;
            }
            if n.kind == "split" {
                let sizes = split_sizes(self.painted.size(), spec.vertical, spec.ratio);
                for (child, (w, h)) in n.children.iter_mut().zip(sizes) {
                    // Same local basis as the historical per-split view. Set the root mode
                    // only on this disposable projection, never the canonical control.
                    child.fmx_layout = fmx;
                    child.project_layout(w.max(0.01), h.max(0.01));
                    child.x = 0.0;
                    child.y = 0.0;
                }
            }
        }
        // Unmounted tab/disclosure subtrees aren't rendered. Selecting a different page
        // or reopening invalidates this projection before the newly mounted controls use it.
        for i in n.presented_range() {
            if !n.permits_child(i,false) { continue; }
            self.children[i].resolve_panes(&mut n.children[i], fmx);
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Key {
    epoch: u64,
    geometry_revision: u64,
    viewport: [u32; 2],
    scale: u32,
    stress: bool,
}

#[derive(Default)]
pub(super) struct Cache(RefCell<Option<(Key, Projection)>>);

impl Cache {
    /// Real projected client width; independent from an authored control’s width.
    pub(super) fn viewport_width(&self) -> Option<f32> {
        self.0.borrow().as_ref().map(|(key, _)| f32::from_bits(key.viewport[0]))
    }
    /// Physical client height expressed in Rune layout units, not an authored node height.
    pub(super) fn viewport_height(&self) -> Option<f32> {
        self.0.borrow().as_ref().map(|(key, _)| f32::from_bits(key.viewport[1]))
    }
    /// Current runtime scale for font-measurement cache keys; offscreen
    /// authored previews can use their deterministic 1.0 scale.
    pub(super) fn viewport_scale(&self) -> Option<f32> {
        self.0.borrow().as_ref().map(|(key, _)| f32::from_bits(key.scale))
    }
    pub(super) fn project(
        &self,
        stamp: ViewStamp,
        root: &UiNode,
        (w, h): (f32, f32),
        scale: f32,
    ) -> Ref<'_, Projection> {
        self.project_inner(stamp, root, (w, h), scale, false)
    }

    #[cfg(feature = "render-stress")]
    pub(super) fn project_stress(
        &self,
        stamp: ViewStamp,
        root: &UiNode,
        viewport: (f32, f32),
        scale: f32,
    ) -> Ref<'_, Projection> {
        self.project_inner(stamp, root, viewport, scale, true)
    }

    fn project_inner(
        &self,
        stamp: ViewStamp,
        root: &UiNode,
        (w, h): (f32, f32),
        scale: f32,
        stress: bool,
    ) -> Ref<'_, Projection> {
        let key = Key {
            epoch: stamp.epoch,
            geometry_revision: stamp.geometry_revision,
            viewport: [w.to_bits(), h.to_bits()],
            scale: scale.to_bits(),
            stress,
        };
        let hit = self.0.borrow().as_ref().is_some_and(|(k, _)| *k == key);
        if !hit {
            self.0
                .replace(Some((key, Projection::build(root, w, h, stress))));
        }
        Ref::map(self.0.borrow(), |slot| {
            &slot.as_ref().expect("initialized projection").1
        })
    }
}

/// Borrow a control's current model and a stable geometry entry with matching topology.
/// A preview can use authored coordinates instead, and never invokes the native cache.
#[derive(Clone, Copy)]
pub(super) struct Placed<'a> {
    pub(super) model: &'a UiNode,
    pub(super) rect: Rect,
    projection: Option<&'a Projection>,
    use_window: bool,
}

impl<'a> Placed<'a> {
    pub(super) fn resolved(model: &'a UiNode, projection: &'a Projection) -> Self {
        Self::from_projection(model, projection, false)
    }

    pub(super) fn with_bounds(model: &'a UiNode, rect: Rect) -> Self {
        Self {
            model,
            rect,
            projection: None,
            use_window: false,
        }
    }

    fn from_projection(model: &'a UiNode, projection: &'a Projection, use_window: bool) -> Self {
        debug_assert_eq!(model.children.len(), projection.children.len());
        Self {
            model,
            rect: if use_window {
                projection.window
            } else {
                projection.painted
            },
            projection: Some(projection),
            use_window,
        }
    }

    pub(super) fn window(self) -> Self {
        self.projection
            .map_or(self, |p| Self::from_projection(self.model, p, true))
    }

    pub(super) fn is_projected(self) -> bool {
        self.projection.is_some()
    }

    pub(super) fn child(self, index: usize) -> Self {
        let model = &self.model.children[index];
        self.projection.map_or_else(
            || Self::with_bounds(model, Rect::from(model)),
            |p| Self::from_projection(model, &p.children[index], self.use_window),
        )
    }

    pub(super) fn children(self) -> impl DoubleEndedIterator<Item = Self> + ExactSizeIterator + 'a {
        (0..self.model.children.len()).map(move |i| self.child(i))
    }
}

#[cfg(test)]
#[path = "gui_geometry_tests.rs"]
mod tests;
