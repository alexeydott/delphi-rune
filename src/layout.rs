// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Responsive geometry for Rune windows from a resolved FMX snapshot.
//!
//! The reference coordinates supplied by FMX already include alignment, padding and margins.
//! Apply viewport changes to the immutable reference snapshot. New FMX exports opt
//! into ordered docking; older fixed/direct JSON retains its original edge-delta
//! behavior. Offscreen/fixed rendering never uses either window projection.

use serde::Deserialize;

#[cfg(any(windows, target_os = "linux", test))]
mod fmx;

#[cfg(any(windows, target_os = "linux", test))]
use crate::UiNode;

fn yes() -> bool {
    true
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq)]
pub struct Anchors {
    #[serde(default = "yes")]
    pub left: bool,
    #[serde(default = "yes")]
    pub top: bool,
    #[serde(default)]
    pub right: bool,
    #[serde(default)]
    pub bottom: bool,
}

impl Default for Anchors {
    fn default() -> Self {
        Self {
            left: true,
            top: true,
            right: false,
            bottom: false,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Insets {
    pub left: f32,
    pub top: f32,
    pub right: f32,
    pub bottom: f32,
}

impl Insets {
    pub(crate) fn is_finite(self) -> bool {
        [self.left, self.top, self.right, self.bottom]
            .iter()
            .all(|v| v.is_finite())
    }
}

/// Child layout is resolved in FMX itself for containers with custom layout rules.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum LayoutChildren {
    Fixed,
    /// Explicit projected scroll content: flow visible, fixed-size children in authored order.
    Flow,
}

#[derive(Clone, Copy, Debug, Default, Deserialize)]
#[serde(default)]
pub(crate) struct LayoutAdjust {
    pub width: Option<f32>,
    pub height: Option<f32>,
}

impl LayoutAdjust {
    pub(crate) fn is_valid(self) -> bool {
        [self.width, self.height]
            .into_iter()
            .flatten()
            // Positive finite IEEE-754 values sort by their unsigned bits.
            // Comparing bits also prevents speculative floating compares of
            // an absent Option payload from setting a foreign caller's flags.
            .all(|v| (1..=crate::model::MAX_GEOMETRY.to_bits()).contains(&v.to_bits()))
    }
}

#[cfg(any(windows, target_os = "linux", test))]
fn finite_delta(initial: f32, delta: f32) -> f32 {
    (f64::from(initial) + f64::from(delta)).clamp(f64::from(f32::MIN), f64::from(f32::MAX)) as f32
}

#[cfg(any(windows, target_os = "linux", test))]
fn adjust_axis(pos: &mut f32, extent: &mut f32, delta: f32, near: bool, far: bool) {
    if far {
        if near {
            *extent = finite_delta(*extent, delta).max(0.0);
        } else {
            *pos = finite_delta(*pos, delta);
        }
    }
}

#[cfg(any(windows, target_os = "linux", test))]
fn relayout_children(node: &mut UiNode, dx: f32, dy: f32) {
    // A scroll viewport normally has an independent content surface. An opt-in
    // vertical document stretches its content across X, never along the scroll axis.
    let dy = match node.kind.as_str() {
        "scroll" if node.stretch_scroll_width => 0.0,
        "scroll" | "list" => return,
        _ => dy,
    };
    if dx == 0.0 && dy == 0.0 {
        return;
    }
    for child in &mut node.children {
        let (w, h) = (child.w, child.h);
        let edges = match child.align.as_str() {
            "top" => Anchors {
                right: true,
                ..Default::default()
            },
            "bottom" => Anchors {
                top: false,
                right: true,
                bottom: true,
                ..Default::default()
            },
            "left" => Anchors {
                bottom: true,
                ..Default::default()
            },
            "right" => Anchors {
                left: false,
                right: true,
                bottom: true,
                ..Default::default()
            },
            "client" => Anchors {
                right: true,
                bottom: true,
                ..Default::default()
            },
            _ => child.anchors.unwrap_or_default(),
        };
        adjust_axis(&mut child.x, &mut child.w, dx, edges.left, edges.right);
        adjust_axis(&mut child.y, &mut child.h, dy, edges.top, edges.bottom);
        let (child_dx, child_dy) = (child.w - w, child.h - h);
        relayout_children(child, child_dx, child_dy);
    }
}

#[cfg(any(windows, target_os = "linux", test))]
impl UiNode {
    /// Returns a disposable window-specific projection in logical points. For a root
    /// without reference dimensions, the initial coordinate system is used as-is.
    pub(crate) fn layout_for_viewport(&self, width: f32, height: f32) -> Self {
        let mut output = self.clone();
        output.project_layout(width, height);
        output
    }

    /// Project a disposable copy in place; never call this on the authored model.
    pub(crate) fn project_layout(&mut self, width: f32, height: f32) {
        let width = if width.is_finite() && width > 0.0 {
            width
        } else {
            self.w
        };
        let height = if height.is_finite() && height > 0.0 {
            height
        } else {
            self.h
        };
        let (base_w, base_h) = (self.w, self.h);
        if self.fmx_layout {
            self.w = width.min(crate::model::MAX_GEOMETRY);
            self.h = height.min(crate::model::MAX_GEOMETRY);
            fmx::relayout_children(self, base_w, base_h);
        } else {
            let dx = if base_w > 0.0 { width - base_w } else { 0.0 };
            let dy = if base_h > 0.0 { height - base_h } else { 0.0 };
            self.w = width;
            self.h = height;
            relayout_children(self, dx, dy);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn design_extent_accepts_only_positive_finite_values_through_max() {
        let max = crate::model::MAX_GEOMETRY;
        assert!(LayoutAdjust::default().is_valid());
        for v in [f32::from_bits(1), f32::MIN_POSITIVE, 0.5, max] {
            assert!(LayoutAdjust { width: Some(v), height: None }.is_valid());
        }
        for v in [0.0, -0.0, -1.0, f32::from_bits(max.to_bits() + 1),
                  f32::INFINITY, f32::NEG_INFINITY, f32::NAN, f32::from_bits(0x7f80_0001)] {
            assert!(!LayoutAdjust { width: None, height: Some(v) }.is_valid());
        }
    }

    fn bbox(node: &UiNode) -> (f32, f32, f32, f32) {
        (node.x, node.y, node.w, node.h)
    }

    fn design() -> UiNode {
        serde_json::from_value(json!({
            "name":"Root","kind":"form","w":800,"h":600,"padding":{"left":10,"right":10},
            "children":[
                {"name":"North","kind":"layout","align":"top","x":10,"y":10,"w":780,"h":52,
                 "margins":{"top":10},"children":[
                    {"name":"bar","kind":"edit","x":10,"y":3,"w":690,"h":32,"anchors":{"right":true}},
                    {"name":"go","kind":"button","x":709,"y":3,"w":50,"h":32,"anchors":{"left":false,"right":true}}
                 ]},
                {"name":"West","kind":"layout","align":"left","x":10,"y":64,"w":220,"h":484,
                 "children":[{"name":"phone","kind":"edit","x":10,"y":10,"w":200,"h":460,
                               "anchors":{"bottom":true}}]},
                {"name":"East","kind":"layout","align":"right","x":640,"y":64,"w":150,"h":484},
                {"name":"South","kind":"layout","align":"bottom","x":10,"y":552,"w":780,"h":38},
                {"name":"Center","kind":"scroll","align":"client","x":238,"y":64,"w":400,"h":484,
                 "scroll_y":37,"children":[{"name":"fixedContent","kind":"layout","x":10,"y":10,
                   "w":360,"h":900,"anchors":{"left":true,"right":true,"top":true,"bottom":true}}]},
                {"name":"Badge","kind":"label","x":775,"y":580,"w":18,"h":14,
                 "anchors":{"left":false,"top":false,"right":true,"bottom":true}},
                {"name":"LeftAlone","kind":"rect","x":4,"y":2,"w":1,"h":1,"anchors":{"left":false,"top":false}}
            ],
       })).unwrap()
    }

    #[test]
    fn layout_reflows_docking_and_nested_anchors_on_each_axis() {
        let root = design();
        let p = root.layout_for_viewport(980.0, 720.0);
        let c = &p.children;
        assert_eq!(bbox(&c[0]), (10.0, 10.0, 960.0, 52.0));
        assert_eq!(bbox(&c[0].children[0]), (10.0, 3.0, 870.0, 32.0)); // left + right
        assert_eq!(bbox(&c[0].children[1]), (889.0, 3.0, 50.0, 32.0)); // right
        assert_eq!(bbox(&c[1]), (10.0, 64.0, 220.0, 604.0));
        assert_eq!(bbox(&c[1].children[0]), (10.0, 10.0, 200.0, 580.0)); // top + bottom
        assert_eq!(bbox(&c[2]), (820.0, 64.0, 150.0, 604.0));
        assert_eq!(bbox(&c[3]), (10.0, 672.0, 960.0, 38.0));
        assert_eq!(bbox(&c[4]), (238.0, 64.0, 580.0, 604.0));
        assert_eq!(bbox(&c[4].children[0]), (10.0, 10.0, 360.0, 900.0)); // not anchored to viewport
        assert_eq!(c[4].scroll_y, 37.0);
        assert_eq!(bbox(&c[5]), (955.0, 700.0, 18.0, 14.0));
        assert_eq!(bbox(&c[6]), bbox(&root.children[6]));
    }

    #[test]
    fn layout_shrink_then_restore_never_reuses_mutated_reference_coordinates() {
        let root = design();
        let width_at_zero = root.layout_for_viewport(100.0, 50.0);
        assert_eq!(width_at_zero.children[4].w, 0.0);
        assert_eq!(width_at_zero.children[4].h, 0.0);
        for size in [(800.0, 600.0), (f32::NAN, f32::INFINITY), (800.0, 600.0)] {
            let returned = root.layout_for_viewport(size.0, size.1);
            assert_eq!(bbox(&returned), bbox(&root));
            for (after, before) in returned.children.iter().zip(&root.children) {
                assert_eq!(bbox(after), bbox(before));
                for (after, before) in after.children.iter().zip(&before.children) {
                    assert_eq!(bbox(after), bbox(before));
                }
            }
        }
        assert_eq!(bbox(&root.children[4]), (238.0, 64.0, 400.0, 484.0));
    }
}
