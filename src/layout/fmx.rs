// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! FMX rectangle projection. The authored tree is the reference, not a mutable
//! layout state: running the window through multiple sizes cannot accumulate error.
//! The docking order and placement rules follow RAD Studio 23's AlignObjects.

use super::{Anchors, Insets};
use crate::{model::MAX_GEOMETRY, UiNode};

const LIMIT: f64 = MAX_GEOMETRY as f64;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord)]
enum Align {
    MostTop,
    MostBottom,
    MostLeft,
    MostRight,
    Top,
    Bottom,
    Left,
    Right,
    FitLeft,
    FitRight,
    Client,
    Horizontal,
    Vertical,
    Contents,
    Center,
    HorzCenter,
    VertCenter,
    Scale,
    Fit,
    #[default]
    None,
}

impl Align {
    fn parse(name: &str) -> Self {
        match name {
            "most_top" => Self::MostTop,
            "most_bottom" => Self::MostBottom,
            "most_left" => Self::MostLeft,
            "most_right" => Self::MostRight,
            "top" => Self::Top,
            "bottom" => Self::Bottom,
            "left" => Self::Left,
            "right" => Self::Right,
            "fit_left" => Self::FitLeft,
            "fit_right" => Self::FitRight,
            "client" => Self::Client,
            "horizontal" => Self::Horizontal,
            "vertical" => Self::Vertical,
            "contents" => Self::Contents,
            "center" => Self::Center,
            "horz_center" => Self::HorzCenter,
            "vert_center" => Self::VertCenter,
            "scale" => Self::Scale,
            "fit" => Self::Fit,
            _ => Self::None,
        }
    }

    fn anchors(self) -> Anchors {
        use Align::*;
        let (left, top, right, bottom) = match self {
            MostTop | Top => (true, true, true, false),
            MostBottom | Bottom => (true, false, true, true),
            MostLeft | Left => (true, true, false, true),
            MostRight | Right => (false, true, true, true),
            Client | Contents | Scale | Fit | FitLeft | FitRight => (true, true, true, true),
            Horizontal | VertCenter => (true, false, true, false),
            Vertical | HorzCenter => (false, true, false, true),
            Center => (false, false, false, false),
            None => (true, true, false, false),
        };
        Anchors {
            left,
            top,
            right,
            bottom,
        }
    }
}

#[derive(Clone, Copy)]
struct Size {
    w: f64,
    h: f64,
}

impl Size {
    fn new(w: f32, h: f32) -> Self {
        Self {
            w: f64::from(w),
            h: f64::from(h),
        }
    }
}

#[derive(Clone, Copy)]
struct Bounds {
    x: f64,
    y: f64,
    w: f64,
    h: f64,
}

impl Bounds {
    fn measured(node: &UiNode) -> Self {
        Self {
            x: f64::from(node.x),
            y: f64::from(node.y),
            w: f64::from(node.w),
            h: f64::from(node.h),
        }
    }

    fn new(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self {
            x,
            y,
            w: w.max(0.0),
            h: h.max(0.0),
        }
    }

    fn margins(self, m: Insets) -> Self {
        let [l, t, r, b] = insets(m);
        Self::new(self.x + l, self.y + t, self.w - l - r, self.h - t - b)
    }

    fn anchored(self, a: Anchors, reference: Size, current: Size) -> Self {
        let (x, w) = anchor(self.x, self.w, a.left, a.right, reference.w, current.w);
        let (y, h) = anchor(self.y, self.h, a.top, a.bottom, reference.h, current.h);
        Self::new(x, y, w, h)
    }

    fn carry_reference(self, before: Self, after: Self) -> Self {
        Self::new(
            self.x + (after.x - before.x),
            self.y + (after.y - before.y),
            self.w + (after.w - before.w),
            self.h + (after.h - before.h),
        )
    }

    fn write(self, node: &mut UiNode, x_only: bool) {
        node.x = self.x.clamp(-LIMIT, LIMIT) as f32;
        node.w = self.w.min(LIMIT) as f32;
        if !x_only {
            node.y = self.y.clamp(-LIMIT, LIMIT) as f32;
            node.h = self.h.min(LIMIT) as f32;
        }
    }
}

/// Working client rectangle. Its edges can cross if authored sidebars don't
/// fit in a very small window; this collapses the client without flipping it.
#[derive(Clone, Copy)]
struct Edges {
    left: f64,
    top: f64,
    right: f64,
    bottom: f64,
}

impl Edges {
    fn from_parent(size: Size, padding: Insets) -> Self {
        let [l, t, r, b] = insets(padding);
        Self {
            left: l,
            top: t,
            right: size.w - r,
            bottom: size.h - b,
        }
    }

    fn rect(self) -> Bounds {
        Bounds::new(
            self.left,
            self.top,
            self.right - self.left,
            self.bottom - self.top,
        )
    }

    fn clamp(&mut self) {
        // Prevent pathological signed margins and many docked siblings from
        // amplifying values. Ordinary FMX designs never get near this bound.
        let limit = LIMIT * 4.0;
        self.left = self.left.clamp(-limit, limit);
        self.top = self.top.clamp(-limit, limit);
        self.right = self.right.clamp(-limit, limit);
        self.bottom = self.bottom.clamp(-limit, limit);
    }
}

fn insets(i: Insets) -> [f64; 4] {
    [i.left, i.top, i.right, i.bottom].map(|v| f64::from(v).clamp(-LIMIT, LIMIT))
}

fn anchor(pos: f64, length: f64, near: bool, far: bool, base: f64, now: f64) -> (f64, f64) {
    if base <= 0.0 || now == base {
        return (pos, length);
    }
    match (near, far) {
        (true, true) => (pos, (length + now - base).max(0.0)),
        (false, true) => (pos + now - base, length),
        (true, false) => (pos, length),
        // Unlike Center docking, this preserves the original center *ratio*.
        (false, false) => ((pos + length / 2.0) * (now / base) - length / 2.0, length),
    }
}

fn fit(content: Size, region: Bounds, align: Align) -> Bounds {
    let factor = if content.w > 0.0 && content.h > 0.0 {
        (region.w / content.w).min(region.h / content.h)
    } else {
        0.0
    };
    let w = content.w * factor;
    let h = content.h * factor;
    let x = match align {
        Align::FitLeft => region.x,
        Align::FitRight => region.x + region.w - w,
        _ => region.x + (region.w - w) / 2.0,
    };
    Bounds::new(x, region.y + (region.h - h) / 2.0, w, h)
}

fn plan(
    control: &UiNode,
    mode: Align,
    client: &mut Edges,
    reference: Size,
    current: Size,
    reserves_space: bool,
) -> Bounds {
    use Align::*;
    let anchors = control.anchors.unwrap_or_else(|| mode.anchors());
    let base = Bounds::measured(control);
    let measured = if mode == None || anchors != mode.anchors() {
        base.anchored(anchors, reference, current)
    } else {
        base
    };
    if mode == None {
        return measured;
    }
    let [l, t, r, b] = insets(control.margins);
    let outer_w = (measured.w + l + r).max(0.0);
    let outer_h = (measured.h + t + b).max(0.0);
    let room = client.rect();
    // FMX centers over the signed remainder if docked siblings exceed the
    // viewport. Clip extents, but do not shift these centers towards the near edge.
    let center_x = room.x + ((client.right - client.left - outer_w) / 2.0).trunc();
    let center_y = room.y + ((client.bottom - client.top - outer_h) / 2.0).trunc();

    let outer = match mode {
        MostTop | Top => {
            if reserves_space {
                client.top += outer_h;
            }
            Bounds::new(room.x, room.y, room.w, outer_h)
        }
        MostBottom | Bottom => {
            let y = client.bottom - outer_h;
            if reserves_space {
                client.bottom = y;
            }
            Bounds::new(room.x, y, room.w, outer_h)
        }
        MostLeft | Left => {
            if reserves_space {
                client.left += outer_w;
            }
            Bounds::new(room.x, room.y, outer_w, room.h)
        }
        MostRight | Right => {
            let x = client.right - outer_w;
            if reserves_space {
                client.right = x;
            }
            Bounds::new(x, room.y, outer_w, room.h)
        }
        Client => room,
        // FMX Contents covers the entire parent, ignoring its padding/docks.
        Contents => return Bounds::new(0.0, 0.0, current.w, current.h).margins(control.margins),
        Horizontal => Bounds::new(room.x, measured.y - t, room.w, outer_h),
        Vertical => Bounds::new(measured.x - l, room.y, outer_w, room.h),
        Center => Bounds::new(center_x, center_y, outer_w, outer_h),
        HorzCenter => Bounds::new(center_x, room.y, outer_w, room.h),
        VertCenter => Bounds::new(room.x, center_y, room.w, outer_h),
        Scale => {
            let sx = if reference.w > 0.0 {
                current.w / reference.w
            } else {
                1.0
            };
            let sy = if reference.h > 0.0 {
                current.h / reference.h
            } else {
                1.0
            };
            return Bounds::new(
                (measured.x - l) * sx,
                (measured.y - t) * sy,
                outer_w * sx,
                outer_h * sy,
            )
            .margins(control.margins);
        }
        Fit | FitLeft | FitRight => {
            // FMX uses the current client origin but the full parent far edge
            // for the fit box, even when prior docks reduced the client rect.
            let outer = fit(
                Size {
                    w: outer_w,
                    h: outer_h,
                },
                Bounds::new(room.x, room.y, current.w - room.x, current.h - room.y),
                mode,
            );
            if reserves_space {
                match mode {
                    FitLeft => client.left += outer.w,
                    FitRight => client.right -= outer.w,
                    _ => {}
                }
                client.clamp();
            }
            return outer.margins(control.margins);
        }
        None => unreachable!(),
    };

    let mut inner = outer.margins(control.margins);
    let adjust = control.layout_adjust;
    if matches!(
        mode,
        MostTop
            | Top
            | MostBottom
            | Bottom
            | Center
            | HorzCenter
            | VertCenter
            | Horizontal
            | Client
    ) {
        if let Some(width) = adjust.width {
            let width = f64::from(width);
            inner.x += ((inner.w - width) / 2.0).round_ties_even().max(0.0);
            inner.w = width;
        }
    }
    if matches!(
        mode,
        MostLeft | Left | MostRight | Right | Center | HorzCenter | VertCenter | Vertical | Client
    ) {
        if let Some(height) = adjust.height {
            let height = f64::from(height);
            inner.y += ((inner.h - height) / 2.0).round_ties_even().max(0.0);
            inner.h = height;
        }
    }
    if reserves_space {
        // Ordinary dock/client adjustment if a fixed-size FMX style is
        // smaller than the offered slot; the Most* modes omit this in FMX.
        match mode {
            Top => client.top -= outer.h - (inner.h + t + b),
            Bottom => client.bottom += outer.h - (inner.h + t + b),
            Left => client.left -= outer.w - (inner.w + l + r),
            Right => client.right += outer.w - (inner.w + l + r),
            Client => {
                client.right += outer.w - (inner.w + l + r);
                client.bottom += outer.h - (inner.h + t + b);
            }
            _ => {}
        }
        client.clamp();
    }
    inner
}

fn ordered(children: &[UiNode]) -> Vec<(usize, Align)> {
    let mut order: Vec<_> = children
        .iter()
        .enumerate()
        .map(|(i, n)| (i, Align::parse(&n.align)))
        .collect();
    order.sort_unstable_by(|&(a, mode_a), &(b, mode_b)| {
        use Align::*;
        let ca = &children[a];
        let cb = &children[b];
        mode_a.cmp(&mode_b).then_with(|| match mode_a {
            Top | MostTop => ca.y.total_cmp(&cb.y).then(a.cmp(&b)),
            Left | MostLeft => ca.x.total_cmp(&cb.x).then(a.cmp(&b)),
            Bottom | MostBottom => (cb.y + cb.h).total_cmp(&(ca.y + ca.h)).then(b.cmp(&a)),
            Right | MostRight => (cb.x + cb.w).total_cmp(&(ca.x + ca.w)).then(b.cmp(&a)),
            _ => a.cmp(&b),
        })
    });
    order
}

pub(super) fn relayout_children(node: &mut UiNode, base_w: f32, base_h: f32) {
    reflow(node, base_w, base_h, false);
}

/// Only used for a scroll that explicitly opts in. Do not assign new widths or new identities:
/// a resize wraps the declared-size controls, and filter-hidden entries occupy no slot.
fn flow_scroll(node: &mut UiNode) {
    let edge = |v: f32| f64::from(v).clamp(0.0, LIMIT);
    let left = edge(node.padding.left);
    let right = (edge(node.w) - edge(node.padding.right)).max(left);
    let (mut x, mut y, mut line_height, mut occupied) = (left, edge(node.padding.top), 0.0_f64, false);
    for child in node.children.iter_mut().filter(|c| c.visible) {
        let m = child.margins;
        let width = edge(m.left) + edge(child.w) + edge(m.right);
        if occupied && x + width > right {
            x = left;
            y = (y + line_height).min(LIMIT);
            line_height = 0.0;
        }
        child.x = (x + edge(m.left)).min(LIMIT) as f32;
        child.y = (y + edge(m.top)).min(LIMIT) as f32;
        x = (x + width).min(LIMIT);
        line_height = line_height.max(edge(m.top) + edge(child.h) + edge(m.bottom));
        occupied = true;
    }
}

fn reflow(node: &mut UiNode, base_w: f32, base_h: f32, ancestor_x_only: bool) {
    if let Some(policy) = node.layout_children {
        match policy {
            super::LayoutChildren::Flow if node.kind == "scroll" => flow_scroll(node),
            _ => {}
        }
        return;
    }
    if node.children.is_empty() {
        return;
    }
    let x_only = match node.kind.as_str() {
        "scroll" if node.stretch_scroll_width => true,
        "scroll" | "list" => return,
        _ => ancestor_x_only,
    };
    // A scroll document never stretches along its scrolling axis. The
    // canonical control model continues to own offsets/items/keys.
    let reference = Size::new(base_w, base_h);
    let current = Size::new(node.w, if x_only { base_h } else { node.h });
    let mut before_client = Edges::from_parent(reference, node.padding);
    let mut after_client = Edges::from_parent(current, node.padding);
    for (i, mode) in ordered(&node.children) {
        let child = &mut node.children[i];
        let was_visible = child.layout_reference_visible.unwrap_or(child.visible);
        let before = plan(
            child,
            mode,
            &mut before_client,
            reference,
            reference,
            was_visible,
        );
        // A docked disclosure reserves only its header when closed. The change is only
        // in this viewport projection; reopening restores exact Designer measurements.
        let measured = Bounds::measured(child);
        let (w, h) = (child.w, child.h);
        if matches!(
            mode,
            Align::Top | Align::MostTop | Align::Bottom | Align::MostBottom
        ) && child.kind == "disclosure"
            && child.data_nav.as_ref().is_some_and(|d| !d.0.open)
        {
            child.h = child.h.min(32.0);
        }
        let after = plan(
            child,
            mode,
            &mut after_client,
            reference,
            current,
            child.visible,
        );
        // Keep authored styling offsets, preserve canonical geometry at the
        // design viewport, and arrange a newly shown dock that FMX did not lay out.
        let projected = if mode != Align::None && !was_visible && child.visible {
            after
        } else {
            measured.carry_reference(before, after)
        };
        projected.write(child, x_only);
        if child.visible {
            reflow(child, w, h, x_only);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};
    use std::collections::HashSet;

    #[test]
    fn explicit_scroll_flow_wraps_only_visible_children_and_restores() {
        let mut tree: UiNode = serde_json::from_value(json!({
            "name":"Root","kind":"form","w":200,"h":200,"fmx_layout":true,
            "children":[{"name":"Grid","kind":"scroll","w":200,"h":150,
                "anchors":{"left":true,"right":true}, "layout_children":"flow","padding":{"left":4,"top":3,"right":4},
                "children":[{"name":"A","kind":"rect","w":80,"h":30,"margins":{"right":4,"bottom":2}},
                    {"name":"Ignored","kind":"rect","w":80,"h":90,"visible":false},
                    {"name":"B","kind":"rect","w":80,"h":31,"margins":{"left":2,"top":1}}]}]
        })).unwrap();
        tree.prepare(&mut HashSet::new()).unwrap();
        let loc = |width| {
            let frame = tree.layout_for_viewport(width,200.0);
            let cs = &frame.children[0].children;
            (cs[0].x,cs[0].y,cs[2].x,cs[2].y)
        };
        assert_eq!(loc(200.0),(4.,3.,90.,4.));
        assert_eq!(loc(140.0),(4.,3.,6.,36.));
        assert_eq!(loc(200.0),(4.,3.,90.,4.));
    }

    fn adaptive(w: u32, h: u32, padding: Value, children: Value) -> UiNode {
        let mut node: UiNode = serde_json::from_value(json!({
            "name":"Root", "kind":"form", "fmx_layout":true, "w":w, "h":h,
            "padding":padding, "children":children
        }))
        .unwrap();
        node.prepare(&mut HashSet::new()).unwrap();
        node
    }

    fn bounds(node: &UiNode) -> [f32; 4] {
        [node.x, node.y, node.w, node.h]
    }

    fn child<'a>(node: &'a UiNode, name: &str) -> &'a UiNode {
        node.children.iter().find(|c| c.name == name).unwrap()
    }

    fn check(node: &UiNode, name: &str, expected: [f32; 4]) {
        assert_eq!(bounds(child(node, name)), expected, "{name}");
    }

    #[test]
    fn most_docks_precede_ordinary_edges_without_changing_draw_order() {
        let root = adaptive(
            500,
            400,
            json!({"left":12,"top":15,"right":20,"bottom":21}),
            json!([
                {"name":"client","kind":"layout","align":"client","x":166,"y":93,"w":238,"h":238,
                    "margins":{"left":7,"top":5,"right":9,"bottom":12}},
                {"name":"topB","kind":"layout","align":"top","x":91,"y":58,"w":385,"h":23,
                    "margins":{"left":5,"top":2,"right":4,"bottom":7}},
                {"name":"mostLeft","kind":"layout","align":"most_left","x":15,"y":17,"w":65,"h":357,
                    "margins":{"left":3,"top":2,"right":6,"bottom":5}},
                {"name":"bottom","kind":"layout","align":"bottom","x":89,"y":347,"w":385,"h":25,
                    "margins":{"left":3,"top":4,"right":6,"bottom":7}},
                {"name":"topA","kind":"layout","align":"top","x":90,"y":18,"w":380,"h":34,
                    "margins":{"left":4,"top":3,"right":10,"bottom":4}},
                {"name":"left","kind":"layout","align":"left","x":90,"y":94,"w":64,"h":244,
                    "margins":{"left":4,"top":6,"right":5,"bottom":5}},
                {"name":"right","kind":"layout","align":"right","x":416,"y":96,"w":58,"h":241,
                    "margins":{"left":3,"top":8,"right":6,"bottom":6}},
                {"name":"contents","kind":"layout","align":"contents","x":1,"y":2,"w":496,"h":394,
                    "margins":{"left":1,"top":2,"right":3,"bottom":4}}
            ]),
        );
        let wide = root.layout_for_viewport(620.0, 470.0);
        check(&wide, "mostLeft", [15.0, 17.0, 65.0, 427.0]);
        check(&wide, "topA", [90.0, 18.0, 500.0, 34.0]);
        check(&wide, "topB", [91.0, 58.0, 505.0, 23.0]);
        check(&wide, "bottom", [89.0, 417.0, 505.0, 25.0]);
        check(&wide, "left", [90.0, 94.0, 64.0, 314.0]);
        check(&wide, "right", [536.0, 96.0, 58.0, 311.0]);
        check(&wide, "client", [166.0, 93.0, 358.0, 308.0]);
        check(&wide, "contents", [1.0, 2.0, 616.0, 464.0]);
        assert_eq!(
            wide.children.iter().map(|n| &n.name).collect::<Vec<_>>(),
            root.children.iter().map(|n| &n.name).collect::<Vec<_>>()
        );
        let tiny = root.layout_for_viewport(100.0, 60.0);
        let c = child(&tiny, "client");
        assert_eq!([c.w, c.h], [0.0, 0.0]);
        let restore = root.layout_for_viewport(500.0, 400.0);
        for (reference, restored) in root.children.iter().zip(&restore.children) {
            assert_eq!(bounds(reference), bounds(restored), "{}", reference.name);
        }
    }

    #[test]
    fn both_far_near_and_empty_anchor_cases_remain_independent() {
        let root = adaptive(
            200,
            160,
            json!({}),
            json!([
                {"name":"both","kind":"layout","x":12,"y":14,"w":60,"h":30,
                    "anchors":{"left":true,"top":true,"right":true,"bottom":true}},
                {"name":"far","kind":"button","x":150,"y":130,"w":30,"h":20,
                    "anchors":{"left":false,"top":false,"right":true,"bottom":true}},
                {"name":"near","kind":"label","x":9,"y":11,"w":20,"h":20},
                {"name":"empty","kind":"label","x":30,"y":90,"w":20,"h":20,
                    "anchors":{"left":false,"top":false}},
                {"name":"nested","kind":"layout","align":"contents","w":200,"h":160,"children":[
                    {"name":"nested_far","kind":"label","x":150,"y":130,"w":30,"h":20,
                        "anchors":{"left":false,"top":false,"right":true,"bottom":true}}
                ]}
            ]),
        );
        let out = root.layout_for_viewport(300.0, 240.0);
        check(&out, "both", [12.0, 14.0, 160.0, 110.0]);
        check(&out, "far", [250.0, 210.0, 30.0, 20.0]);
        check(&out, "near", [9.0, 11.0, 20.0, 20.0]);
        check(&out, "empty", [50.0, 140.0, 20.0, 20.0]);
        check(
            child(&out, "nested"),
            "nested_far",
            [250.0, 210.0, 30.0, 20.0],
        );
        let mut legacy = root;
        legacy.fmx_layout = false;
        check(
            &legacy.layout_for_viewport(300.0, 240.0),
            "empty",
            [30.0, 90.0, 20.0, 20.0],
        );
    }

    #[test]
    fn centering_uses_remaining_client_and_fmx_integer_half_insets() {
        let root = adaptive(
            201,
            161,
            json!({"left":3,"top":7,"right":5,"bottom":9}),
            json!([
                {"name":"T","kind":"rect","align":"top","x":3,"y":7,"w":193,"h":21},
                {"name":"R","kind":"rect","align":"right","x":168,"y":28,"w":28,"h":124},
                {"name":"C","kind":"layout","align":"center","x":63,"y":77,"w":40,"h":24,
                    "margins":{"left":2,"top":2,"right":7,"bottom":3}},
                {"name":"H","kind":"layout","align":"horz_center","x":68,"y":33,"w":35,"h":113,
                    "margins":{"left":4,"top":5,"right":3,"bottom":6}},
                {"name":"V","kind":"layout","align":"vert_center","x":9,"y":81,"w":155,"h":16,
                    "margins":{"left":6,"top":1,"right":4,"bottom":2}},
                {"name":"Row","kind":"layout","align":"horizontal","x":3,"y":100,"w":165,"h":17},
                {"name":"Col","kind":"layout","align":"vertical","x":126,"y":28,"w":13,"h":124}
            ]),
        );
        let out = root.layout_for_viewport(254.0, 200.0);
        check(&out, "C", [89.0, 97.0, 40.0, 24.0]);
        check(&out, "H", [95.0, 33.0, 35.0, 152.0]);
        check(&out, "V", [9.0, 101.0, 208.0, 16.0]);
        check(&out, "Row", [3.0, 100.0, 218.0, 17.0]);
        check(&out, "Col", [126.0, 28.0, 13.0, 163.0]);
    }

    #[test]
    fn fit_uses_unchanged_aspect_for_standard_anchors_and_side_docks_consume_space() {
        for (mode, fit_x, client_x, client_width) in [
            ("fit", 100.0, 0.0, 400.0),
            ("fit_left", 0.0, 200.0, 200.0),
            ("fit_right", 200.0, 0.0, 200.0),
        ] {
            let root = adaptive(
                300,
                200,
                json!({}),
                json!([
                    {"name":"Fit","kind":"layout","align":mode,"w":300,"h":150,"y":25,
                        "anchors":{"left":true,"top":true,"right":true,"bottom":true}},
                    {"name":"Client","kind":"layout","align":"client",
                        "x": if mode == "fit_left" { 300 } else { 0 },
                        "w": if mode == "fit" { 300 } else { 0 }, "h":200}
                ]),
            );
            let out = root.layout_for_viewport(400.0, 100.0);
            check(&out, "Fit", [fit_x, 0.0, 200.0, 100.0]);
            check(&out, "Client", [client_x, 0.0, client_width, 100.0]);
        }
    }

    #[test]
    fn scaling_geometry_and_style_adjustment_preserve_the_design_reference() {
        let root = adaptive(
            300,
            200,
            json!({}),
            json!([
                {"name":"StyleTop","kind":"edit","align":"top","x":85,"y":2,"w":130,"h":20,
                    "margins":{"top":2,"bottom":2},"layout_adjust":{"width":130}},
                {"name":"Scaled","kind":"rect","align":"scale","x":40,"y":20,"w":100,"h":60,
                    "margins":{"left":10,"top":5,"right":5,"bottom":3}}
            ]),
        );
        let out = root.layout_for_viewport(600.0, 300.0);
        check(&out, "StyleTop", [235.0, 2.0, 130.0, 20.0]);
        check(&out, "Scaled", [70.0, 27.5, 215.0, 94.0]);
        check(&root, "StyleTop", [85.0, 2.0, 130.0, 20.0]);
        check(&root, "Scaled", [40.0, 20.0, 100.0, 60.0]);
    }

    #[test]
    fn visibility_reclaims_dock_space_without_losing_reference_or_descendant_state() {
        let mut root = adaptive(
            300,
            180,
            json!({}),
            json!([
                {"name":"Top","kind":"rect","align":"top","w":300,"h":25},
                {"name":"LateLeft","kind":"layout","align":"left","w":50,"h":80,"visible":false},
                {"name":"Client","kind":"layout","align":"client","w":300,"h":155,"y":25,"children":[
                    {"name":"Edit","kind":"edit","x":5,"y":5,"w":90,"h":20,"text":"draft","anchors":{"right":true}}
                ]}
            ]),
        );
        root.find("Top", false).unwrap().visible = false;
        root.find("LateLeft", false).unwrap().visible = true;
        let switched = root.layout_for_viewport(300.0, 180.0);
        check(&switched, "LateLeft", [0.0, 0.0, 50.0, 180.0]);
        check(&switched, "Client", [50.0, 0.0, 250.0, 180.0]);
        let edit = child(child(&switched, "Client"), "Edit");
        assert_eq!(bounds(edit), [5.0, 5.0, 40.0, 20.0]);
        assert_eq!(edit.display_text(), "draft");
        assert_eq!(edit.edit_state().unwrap().rev, 0);
        root.find("Top", false).unwrap().visible = true;
        root.find("LateLeft", false).unwrap().visible = false;
        check(
            &root.layout_for_viewport(300.0, 180.0),
            "Client",
            [0.0, 25.0, 300.0, 155.0],
        );
    }

    #[test]
    fn custom_container_children_and_scroll_axes_remain_fixed_as_requested() {
        let root = adaptive(
            200,
            200,
            json!({}),
            json!([
                {"name":"Custom","kind":"layout","align":"client","w":200,"h":200,
                    "layout_children":"fixed","children":[
                    {"name":"Cell","kind":"label","w":100,"h":60,"anchors":{"right":true,"bottom":true}}
                ]},
                {"name":"FixedScroll","kind":"scroll","align":"client","w":200,"h":200,"axis":"both",
                    "scroll_x":20,"scroll_y":35,"children":[
                    {"name":"Canvas","kind":"rect","w":280,"h":450,"anchors":{"right":true,"bottom":true}}
                ]},
                {"name":"Doc","kind":"scroll","align":"client","w":200,"h":200,"axis":"y",
                    "stretch_scroll_width":true,"scroll_y":39,"children":[
                    {"name":"Section","kind":"layout","x":10,"y":20,"w":180,"h":450,
                        "anchors":{"right":true,"bottom":true},"children":[
                        {"name":"Proof","kind":"rect","align":"fit","w":180,"h":90,"y":180}
                    ]}
                ]}
            ]),
        );
        let out = root.layout_for_viewport(300.0, 250.0);
        check(&out, "Custom", [0.0, 0.0, 300.0, 250.0]);
        check(child(&out, "Custom"), "Cell", [0.0, 0.0, 100.0, 60.0]);
        let fixed = child(&out, "FixedScroll");
        check(fixed, "Canvas", [0.0, 0.0, 280.0, 450.0]);
        assert_eq!([fixed.scroll_x, fixed.scroll_y], [20.0, 35.0]);
        let doc = child(&out, "Doc");
        check(doc, "Section", [10.0, 20.0, 280.0, 450.0]);
        check(child(doc, "Section"), "Proof", [0.0, 180.0, 280.0, 90.0]);
        assert_eq!(doc.scroll_y, 39.0);
    }

    #[test]
    fn fmx_metadata_validation_keeps_geometry_bounded_and_recovers() {
        for children in [
            json!([{"name":"test","kind":"layout","fmx_layout":true}]),
            json!([{"name":"test","kind":"layout","layout_adjust":{"height":0}}]),
            json!([{"name":"test","kind":"layout","layout_adjust":{"width":2e10}}]),
        ] {
            let mut bad: UiNode = serde_json::from_value(json!({
                "name":"Root","kind":"form","w":300,"h":200,"fmx_layout":true,"children":children
            }))
            .unwrap();
            assert_eq!(bad.prepare(&mut HashSet::new()), Err(crate::INVALID_SCHEMA));
        }
        let root = adaptive(
            200,
            200,
            json!({"right":1e18, "left":-1e18}),
            json!([{"name":"Extreme","kind":"layout","align":"scale","x":1,"w":100,"h":50,
                "margins":{"left":-1e20}}]),
        );
        let out = root.layout_for_viewport(f32::MAX, f32::NAN);
        assert!(bounds(child(&out, "Extreme"))
            .iter()
            .all(|v| v.is_finite() && v.abs() <= MAX_GEOMETRY));
        assert_eq!(bounds(&out), [0.0, 0.0, MAX_GEOMETRY, 200.0]);
    }

    #[test]
    #[ignore = "generate a real RAD Studio 23 Win64 snapshot with RuneRobustnessTests --layout-oracle"]
    fn real_delphi_fmx_layout_oracle() {
        #[derive(serde::Deserialize)]
        struct Oracle {
            reference: UiNode,
            cases: Vec<Case>,
        }

        #[derive(serde::Deserialize)]
        struct Case {
            name: String,
            hide_extra_dock: bool,
            fmx: UiNode,
        }

        fn compare(
            native: &UiNode,
            rune: &UiNode,
            differences: &mut Vec<String>,
            collapsed_fit: &mut usize,
        ) -> usize {
            assert_eq!(native.name, rune.name, "resize changed logical child order");
            assert_eq!(
                native.visible, rune.visible,
                "visibility of {}",
                native.name
            );
            if !native.visible {
                return 0;
            }
            let excluded_position = matches!(
                Align::parse(&native.align),
                Align::Fit | Align::FitLeft | Align::FitRight
            ) && [native.w, native.h, rune.w, rune.h] == [0.0; 4];
            // Delphi's separate width and height setters can refit an already
            // collapsed control using only its margins. Its origin in that state
            // depends on resize history. Both 0x0 rectangles must still agree in size.
            *collapsed_fit += usize::from(excluded_position);
            let start_axis = if excluded_position { 2 } else { 0 };
            if bounds(native)[start_axis..]
                .iter()
                .zip(&bounds(rune)[start_axis..])
                .any(|(&n, &r)| (n - r).abs() > 0.03)
            {
                differences.push(format!(
                    "{} ({}): FMX {:?}, Rune {:?}",
                    native.name,
                    native.align,
                    bounds(native),
                    bounds(rune),
                ));
            }
            // Custom FMX subclass layout is resolved at export, not emulated.
            if native.layout_children.is_some() {
                return 1;
            }
            assert_eq!(
                native.children.len(),
                rune.children.len(),
                "{}",
                native.name
            );
            1 + native
                .children
                .iter()
                .zip(&rune.children)
                .map(|(n, r)| compare(n, r, differences, collapsed_fit))
                .sum::<usize>()
        }

        let path = std::env::var_os("RUNE_FMX_LAYOUT_ORACLE")
            .expect("set RUNE_FMX_LAYOUT_ORACLE to the generated UTF-8 snapshot");
        let raw = std::fs::read(path).unwrap();
        let data = raw.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(&raw);
        let mut oracle: Oracle = serde_json::from_slice(data).unwrap();
        oracle.reference.prepare(&mut HashSet::new()).unwrap();
        let mut total_differences = Vec::new();
        assert!(oracle.cases.len() >= 4);
        for case in oracle.cases {
            let mut reference = oracle.reference.clone();
            if case.hide_extra_dock {
                reference.find("ExtraDock", false).unwrap().visible = false;
            }
            let rune = reference.layout_for_viewport(case.fmx.w, case.fmx.h);
            let mut differences = Vec::new();
            let mut collapsed_fit = 0;
            let compared = compare(&case.fmx, &rune, &mut differences, &mut collapsed_fit);
            println!(
                "{}: {} compared, {} outside 0.03 DIP, {} collapsed Fit compared for extent only",
                case.name,
                compared,
                differences.len(),
                collapsed_fit
            );
            assert!(compared >= 70);
            total_differences.extend(
                differences
                    .into_iter()
                    .map(|d| format!("{}: {d}", case.name)),
            );
        }
        assert!(
            total_differences.is_empty(),
            "{}",
            total_differences.join("\n")
        );
    }
}
