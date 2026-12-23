// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Deterministic stress fixture; no application or user data is loaded.
use serde_json::{json, Value};

pub(crate) const TITLE: &str = "Rune Render Stress";
pub(crate) const COMPACT_WIDTH: f32 = 810.0;
const VIEW_MARGIN: f32 = 14.0;
const ROW_MARGIN: f32 = 6.0;
pub(crate) const ROWS_VALUE: &str = "StressRowsValue";
pub(crate) const COLS_VALUE: &str = "StressColsValue";
pub(crate) const APPLY: &str = "StressApply";
pub(crate) const GRID_INFO: &str = "StressGridInfo";
pub(crate) const SCROLL: &str = "Scroll";
pub(crate) const FORM: &str = "Stress";
pub(crate) const ROW_MINUS: &str = "StressRowsMinus";
pub(crate) const ROW_PLUS: &str = "StressRowsPlus";
pub(crate) const COL_MINUS: &str = "StressColsMinus";
pub(crate) const COL_PLUS: &str = "StressColsPlus";
pub(crate) const LOAD: &str = "StressLoad";
pub(crate) const COLORS: [(&str, u32); 4] = [
    ("#294562", 0x294562),
    ("#39516c", 0x39516c),
    ("#36564c", 0x36564c),
    ("#39485e", 0x39485e),
];

/// Bounded rows and columns for the separate render-stress executable.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct StressGrid {
    rows: usize,
    cols: usize,
}

impl Default for StressGrid {
    fn default() -> Self {
        Self {
            rows: 240,
            cols: 48,
        }
    }
}

impl StressGrid {
    pub const MIN_ROWS: usize = 1;
    pub const MAX_ROWS: usize = u32::MAX as usize;
    pub const MIN_COLS: usize = 1;
    pub const MAX_COLS: usize = u32::MAX as usize;

    /// Reject configurations that exceed the measured fixture bounds.
    pub fn new(rows: usize, cols: usize) -> Option<Self> {
        ((Self::MIN_ROWS..=Self::MAX_ROWS).contains(&rows)
            && (Self::MIN_COLS..=Self::MAX_COLS).contains(&cols))
        .then_some(Self { rows, cols })
    }

    pub fn rows(self) -> usize {
        self.rows
    }

    pub fn cols(self) -> usize {
        self.cols
    }

    pub fn cells(self) -> u64 {
        self.rows as u64 * self.cols as u64
    }

    pub(crate) fn label(self) -> String {
        format!("{} cells", self.cells())
    }

    pub(crate) fn adjust(self, control: &str) -> Option<Self> {
        let mut next = self;
        match control {
            ROW_MINUS => next.rows = next.rows.saturating_sub(40).max(Self::MIN_ROWS),
            ROW_PLUS => next.rows = next.rows.saturating_add(40).min(Self::MAX_ROWS),
            COL_MINUS => next.cols = next.cols.saturating_sub(12).max(Self::MIN_COLS),
            COL_PLUS => next.cols = next.cols.saturating_add(12).min(Self::MAX_COLS),
            _ => return None,
        }
        Some(next)
    }
}

/// Options local to the stress host. They do not change defaults or env for other windows.
#[derive(Default)]
pub struct StressOptions {
    pub grid: StressGrid,
    pub auto: bool,
    pub load: bool,
    pub trace: Option<std::path::PathBuf>,
}

pub(crate) fn parse_axis(text: &str) -> Option<usize> {
    let text = text.trim();
    if text.is_empty()
        || text.trim_start_matches('0').len() > 10
        || !text.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    text.parse::<u32>()
        .ok()
        .filter(|&n| n != 0)
        .map(|n| n as usize)
}

pub(crate) const ROW_HEIGHT: f64 = 19.0;
// A native f32 scroll offset cannot carry the raw unbounded logical height.
// Above this physical span the scroll thumb linearizes logical rows, while
// Home/End still select the exact first/last viewport.
const MAX_SCROLL_SPAN: f64 = 950_000.0;
// Prevent oversized high-DPI windows from allocating an unbounded draw list.
// This caps only projected stripes, never logical rows, cols or their product.
const MAX_DRAW_RECTS: usize = 262_144;

#[derive(Clone, Copy, Debug)]
pub(crate) struct Viewport {
    pub extent: f32,
    pub physical_offset: f32,
    pub first: u32,
    pub end: u32,
    pub local_origin: f32,
    pub stripes: u32,
}

impl StressGrid {
    pub(crate) fn viewport(self, offset: f32, width: f32, height: f32, scale: f32) -> Viewport {
        let h = height.max(0.) as f64;
        let logical_max = (self.rows as f64 * ROW_HEIGHT - h).max(0.0);
        let physical_max = logical_max.min(MAX_SCROLL_SPAN);
        let at = (offset as f64).max(0.0).min(physical_max);
        let logical = if physical_max > 0.0 {
            if at + 0.0625 >= physical_max {
                logical_max
            } else {
                at / physical_max * logical_max
            }
        } else {
            0.0
        };
        let row = (logical / ROW_HEIGHT).floor();
        let top = row * ROW_HEIGHT;
        let first = (row as u32).min(self.rows as u32);
        let end = (((logical + h) / ROW_HEIGHT).ceil() as u32).min(self.rows as u32);
        let bounded = MAX_DRAW_RECTS / (end.saturating_sub(first) as usize).max(1);
        let stripes = ((width - 2. * ROW_MARGIN).max(0.) * scale.max(1.0)).ceil() as usize;
        Viewport {
            extent: (h + physical_max) as f32,
            physical_offset: at as f32,
            first,
            end,
            local_origin: (top - logical) as f32,
            stripes: (stripes.max(1).min(self.cols).min(bounded.max(1))) as u32,
        }
    }

    pub(crate) fn rendered_col(self, slot: u32, stripes: u32) -> usize {
        (u64::from(slot) * self.cols as u64 / u64::from(stripes)) as usize
    }
}

/// Validate the authored v2 controls and ensure that the first displayed values
/// describe the workload selected by the native caller.
pub(crate) fn validate_blueprint(root: &crate::UiNode, grid: StressGrid) -> Result<(), crate::Code> {
    let invalid = crate::INVALID_SCHEMA;
    if root.name != FORM || root.kind != "form" || !root.visible || !root.enabled {
        return Err(invalid);
    }
    let control = |name, kind| {
        root.children.iter().find(|child| {
            child.name == name && child.kind == kind && child.children.is_empty()
                && child.visible && child.enabled && child.w > 0.0 && child.h > 0.0
        }).ok_or(invalid)
    };
    if control(SCROLL, "scroll")?.axis.as_deref() != Some("y") {
        return Err(invalid);
    }
    control(GRID_INFO, "label")?;
    for (name, count) in [(ROWS_VALUE, grid.rows()), (COLS_VALUE, grid.cols())] {
        let field = control(name, "edit")?;
        if field.read_only || field.multiline
            || field.edit_state().and_then(|edit| parse_axis(&edit.text)) != Some(count) {
            return Err(invalid);
        }
    }
    for name in [APPLY, LOAD, ROW_MINUS, ROW_PLUS, COL_MINUS, COL_PLUS] {
        control(name, "button")?;
    }
    #[cfg(feature = "live-render-switch")]
    for name in ["StressRendererCPU", "StressRendererAuto"] {
        control(name, "button")?;
    }
    Ok(())
}

/// Only the stress fixture uses this narrow toolbar projection. The regular
/// FMX layout has already projected the vertically scrolling document and
/// its scaled column widths; this just repositions the compact header.
pub(crate) fn compact_viewport(root: &mut crate::UiNode) {
    if root.w >= COMPACT_WIDTH {
        return;
    }
    let inner = (root.w - 2.0 * VIEW_MARGIN).max(0.0);
    let gap = 6.0;
    let density_w = ((inner - 3.0 * gap) / 4.0).max(1.0);
    for control in &mut root.children {
        match control.name.as_str() {
            "StressRendererCPU" | "StressRendererAuto" => {
                control.x = VIEW_MARGIN
                    + 116.0
                    + if control.name == "StressRendererAuto" {
                        64.0
                    } else {
                        0.0
                    };
                control.y = 48.0;
                control.w = 58.0;
                control.font_size = Some(13.0);
            }
            ROW_MINUS | ROW_PLUS | COL_MINUS | COL_PLUS => {
                let i = match control.name.as_str() {
                    ROW_MINUS => 0,
                    ROW_PLUS => 1,
                    COL_MINUS => 2,
                    _ => 3,
                };
                control.x = VIEW_MARGIN + i as f32 * (density_w + gap);
                control.w = density_w;
            }
            LOAD => {
                control.x = VIEW_MARGIN;
                control.y = 48.0;
            }
            "StressRowsLabel" => {
                control.x = 14.0;
                control.y = 114.0;
            }
            ROWS_VALUE => {
                control.x = 56.0;
                control.y = 114.0;
                control.w = 82.0;
            }
            "StressColsLabel" => {
                control.x = 146.0;
                control.y = 114.0;
                control.w = 37.0;
            }
            COLS_VALUE => {
                control.x = 184.0;
                control.y = 114.0;
                control.w = 67.0;
            }
            APPLY => {
                control.x = 256.0;
                control.y = 114.0;
                control.w = 50.0;
            }
            GRID_INFO => {
                control.x = VIEW_MARGIN;
                control.y = 82.0;
                control.w = (root.w - control.x - VIEW_MARGIN).max(0.0);
            }
            SCROLL => {
                control.y = 170.0;
                control.h = (root.h - control.y - 20.0).max(0.0);
            }
            _ => {}
        }
    }
}

pub(crate) fn status_y(width: f32) -> f32 {
    if width < COMPACT_WIDTH {
        147.0
    } else {
        80.0
    }
}

/// Build the same FMX-style control tree exercised by the stand's native load path.
pub fn stress_blueprint(grid: StressGrid, width: u32, height: u32) -> Value {
    let mut scene = json!({"name":FORM,"kind":"form","w":width,"h":height,"fmx_layout":true,"children":[
        {"name":ROW_MINUS,"kind":"button","x":14,"y":12,"w":76,"h":32,"text":"Rows -"},
        {"name":ROW_PLUS,"kind":"button","x":96,"y":12,"w":76,"h":32,"text":"Rows +"},
        {"name":COL_MINUS,"kind":"button","x":178,"y":12,"w":76,"h":32,"text":"Cols -"},
        {"name":COL_PLUS,"kind":"button","x":260,"y":12,"w":76,"h":32,"text":"Cols +"},
        {"name":LOAD,"kind":"button","x":342,"y":12,"w":110,"h":32,"text":"Start load"},
        {"name":"StressRowsLabel","kind":"label","x":14,"y":48,"w":42,"h":30,"text":"Rows"},
        {"name":ROWS_VALUE,"kind":"edit","x":57,"y":48,"w":96,"h":30,"font_size":12,"text":grid.rows().to_string()},
        {"name":"StressColsLabel","kind":"label","x":163,"y":48,"w":40,"h":30,"text":"Cols"},
        {"name":COLS_VALUE,"kind":"edit","x":208,"y":48,"w":96,"h":30,"font_size":12,"text":grid.cols().to_string()},
        {"name":APPLY,"kind":"button","x":313,"y":48,"w":83,"h":30,"text":"Apply"},
        {"name":GRID_INFO,"kind":"label","x":410,"y":48,"w":318,"h":30,"font_size":13,
         "text":grid.label()},
        {"name":SCROLL,"kind":"scroll","x":VIEW_MARGIN,"y":106,"w":width.saturating_sub(28),"h":height.saturating_sub(126),"axis":"y",
         "fill":"#182c3f","anchors":{"left":true,"top":true,"right":true,"bottom":true},
         "stretch_scroll_width":true,
         "children":[]}
    ]});
    if cfg!(feature = "live-render-switch") {
        scene["children"]
            .as_array_mut()
            .expect("authored form children")
            .extend([
                json!({"name":"StressRendererCPU","kind":"button","x":638,"y":12,"w":72,"h":32,
             "text":"CPU","event_graphics":{"shortcuts":["F6"]}}),
                json!({"name":"StressRendererAuto","kind":"button","x":718,"y":12,"w":76,"h":32,
             "text":"Auto","event_graphics":{"shortcuts":["F7"]}}),
            ]);
    }
    scene
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validates_ordinary_and_unsigned_max_blueprints_with_authored_summary() {
        for grid in [StressGrid::default(), StressGrid::new(u32::MAX as usize, u32::MAX as usize).unwrap()] {
            let mut authored = stress_blueprint(grid, 1080, 680);
            let summary = authored["children"].as_array_mut().unwrap().iter_mut()
                .find(|child| child["name"] == GRID_INFO).unwrap();
            summary["text"] = json!(format!("{} x {} / {}", grid.rows(), grid.cols(), grid.cells()));
            let mut model: crate::UiNode = serde_json::from_value(authored).unwrap();
            model.prepare(&mut std::collections::HashSet::new()).unwrap();
            assert_eq!(validate_blueprint(&model, grid), Ok(()));
        }
    }

    #[test]
    fn layout_is_constant_size_even_at_representability_edge() {
        let small = stress_blueprint(StressGrid::default(), 1080, 680);
        let largest = StressGrid::new(u32::MAX as usize, u32::MAX as usize).unwrap();
        let big = stress_blueprint(largest, 1080, 680);
        assert!(big.to_string().len() < small.to_string().len() + 128);
        let model: crate::UiNode = serde_json::from_value(big).unwrap();
        for width in [320.0, 480.0, 640.0, 1080.0, 1480.0] {
            let mut projected = model.layout_for_viewport(width, 420.0);
            compact_viewport(&mut projected);
            let strip = projected
                .children
                .iter()
                .find(|n| n.name == SCROLL)
                .unwrap();
            assert!(strip.children.is_empty());
            for control in projected
                .children
                .iter()
                .filter(|n| n.kind == "button" || n.kind == "edit")
            {
                assert!(
                    control.w >= 50.0 && control.x + control.w <= width - 8.0,
                    "{}",
                    control.name
                );
            }
        }
        assert_eq!(largest.cells(), 18_446_744_065_119_617_025);
        assert_eq!(largest.adjust(ROW_PLUS), Some(largest));
        assert_eq!(largest.adjust(COL_PLUS), Some(largest));
    }

    #[test]
    fn visible_projection_reaches_true_last_row_and_bounds_columns() {
        for (r, c) in [(1, 1), (4_800, 960), (10_000, 2_048), (u32::MAX, u32::MAX)] {
            let grid = StressGrid::new(r as usize, c as usize).unwrap();
            let top = grid.viewport(0.0, 1080.0, 520.0, 1.0);
            let end = grid.viewport(f32::MAX, 1080.0, 520.0, 1.0);
            assert_eq!(top.first, 0);
            assert_eq!(end.end, r);
            assert!(end.end - end.first <= 29);
            assert!(end.stripes <= c && end.stripes <= 1080);
            assert!(grid.rendered_col(end.stripes - 1, end.stripes) < c as usize);
        }
    }

    #[test]
    fn numeric_entry_and_stepping_are_checked() {
        assert_eq!(parse_axis("4294967295"), Some(u32::MAX as usize));
        for n in [
            "",
            "0",
            "4294967296",
            "12345678901",
            "-1",
            "+1",
            "1.5",
            "9e3",
        ] {
            assert_eq!(parse_axis(n), None);
        }
        let low = StressGrid::new(1, 1).unwrap();
        assert_eq!(low.adjust(ROW_MINUS), Some(low));
        assert_eq!(low.adjust(COL_MINUS), Some(low));
    }
}
