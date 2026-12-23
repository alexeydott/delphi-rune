// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Author-controlled event and graphic metadata with strict resource budgets.
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE};
use rune::{canvas, Color, El, Shape};
use serde::Deserialize;
use std::path::PathBuf;
use std::sync::Arc;

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub(crate) struct EventGraphics {
    pub file_drop: bool,
    pub shortcuts: Vec<String>,
    #[serde(skip)]
    pub chords: Vec<rune::Chord>,
    pub motion: Option<[f32; 2]>,
    pub opacity_motion: Option<[f32; 2]>,
    #[serde(skip)]
    pub(crate) transport: Option<crate::animation::Track>,
    pub canvas: Option<ArcCanvas>,
    pub svg: Option<String>,
}
// Share scene data across queued snapshots; Serde needs no global rc feature.
#[derive(Clone, Debug)]
pub(crate) struct ArcCanvas(Arc<CanvasScene>);
impl<'de> Deserialize<'de> for ArcCanvas {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        CanvasScene::deserialize(d).map(|v| Self(Arc::new(v)))
    }
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct CanvasScene {
    size: [f32; 2],
    paths: Vec<CanvasPath>,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct CanvasPath {
    points: Vec<[f32; 2]>,
    #[serde(default)]
    fill: Option<String>,
    #[serde(default)]
    stroke: Option<String>,
    #[serde(default = "one")]
    width: f32,
}
fn one() -> f32 {
    1.
}
fn color(s:&str)->Result<Color,Code>{
    crate::rune_renderer::packed_rgba(s).map(Color::srgba).ok_or(INVALID_SCHEMA)
}
impl ArcCanvas {
    pub(crate) fn validate(&self) -> Result<(), Code> {
        let v = &self.0;
        if !v
            .size
            .iter()
            .all(|n| n.is_finite() && *n > 0. && *n <= 8192.)
        {
            return Err(INVALID_SCHEMA);
        }
        if v.paths.len() > 64 || v.paths.iter().map(|p| p.points.len()).sum::<usize>() > 2048 {
            return Err(OUT_OF_RANGE);
        }
        for p in &v.paths {
            if p.fill.is_none() && p.stroke.is_none()
                || p.points.len() < if p.fill.is_some() { 3 } else { 2 }
                || !p.width.is_finite()
                || !(0.05..=128.).contains(&p.width)
                || !p
                    .points
                    .iter()
                    .flatten()
                    .all(|n| n.is_finite() && n.abs() <= 16384.)
            {
                return Err(INVALID_SCHEMA);
            }
            if let Some(c) = &p.fill {
                color(c)?;
            }
            if let Some(c) = &p.stroke {
                color(c)?;
            }
        }
        Ok(())
    }
    fn shape(&self) -> Shape {
        let scene = &self.0;
        let mut shape = Shape::new();
        for p in &scene.paths {
            if let Some(c) = &p.fill {
                shape = shape.fill(
                    p.points.clone(),
                    crate::rune_renderer::color_or(Some(c), Color::TRANSPARENT),
                );
            }
            if let Some(c) = &p.stroke {
                shape = shape.stroke(
                    p.points.clone(),
                    p.width,
                    crate::rune_renderer::color_or(Some(c), Color::TRANSPARENT),
                );
            }
        }
        shape.view_box(scene.size[0], scene.size[1])
    }
}
pub(crate) fn prepare(n: &mut UiNode, remaining: &mut u64) -> Result<(), Code> {
    let Some(o) = n.event_graphics.as_mut() else {
        return if matches!(n.kind.as_str(), "canvas" | "svg") {
            Err(INVALID_SCHEMA)
        } else {
            Ok(())
        };
    };
    if (n.kind == "canvas") != o.canvas.is_some() || (n.kind == "svg") != o.svg.is_some() {
        return Err(INVALID_SCHEMA);
    }
    if o.shortcuts.len() > 32 {
        return Err(OUT_OF_RANGE);
    }
    o.chords.clear();
    for spec in &o.shortcuts {
        if spec.is_empty() || spec.len() > 96 || spec.contains('\0') {
            return Err(INVALID_SCHEMA);
        }
        let chord = rune::Chord::parse(spec).map_err(|_| INVALID_SCHEMA)?;
        if o.chords.contains(&chord) {
            return Err(INVALID_SCHEMA);
        }
        o.chords.push(chord);
    }
    if o.motion
        .is_some_and(|delta| !delta.iter().all(|v| v.is_finite() && v.abs() <= 8192.))
    {
        return Err(OUT_OF_RANGE);
    }
    if o.opacity_motion
        .is_some_and(|ends| !ends.into_iter().all(|v| (0.0..=1.0).contains(&v)))
    {
        return Err(OUT_OF_RANGE);
    }
    if let Some(c) = &o.canvas {
        c.validate()?;
    }
    if let Some(xml) = o.svg.take() {
        let raster = decode_svg(&xml, n.w.max(n.h), *remaining)?;
        *remaining = remaining.checked_sub(raster.area()).ok_or(OUT_OF_RANGE)?;
        n.raster = Some(raster);
    }
    Ok(())
}
pub(crate) fn decode_svg(xml: &str, logical: f32, remaining: u64) -> Result<crate::image::Raster, Code> {
    if xml.is_empty() || xml.contains('\0') {
        return Err(INVALID_SCHEMA);
    }
    if xml.len() > 131_072 || remaining == 0 {
        return Err(OUT_OF_RANGE);
    }
    // No filesystem/network resolver or external image decode callbacks.
    let mut options = rune_svg::SvgOptions::default();
    let b = &mut options.budget;
    b.max_bytes = 131_072;
    b.max_nodes = 2048;
    b.max_xml_depth = 48;
    b.max_pixels = remaining.min(1_048_576);
    b.max_side = 1024;
    b.max_alloc_bytes = 32 << 20;
    b.max_resource_refs = 64;
    b.max_resource_depth = 8;
    b.max_sub_svg_count = 0;
    b.max_sub_svg_depth = 0;
    b.max_css_match_work = 100_000;
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    let _fp = crate::svg_float::Scope::enter();
    let px = (logical * 2.).ceil().clamp(1., 1024.) as u32;
    let (w, h, _, v) =
        rune_svg::render_svg_rgba(xml.as_bytes(), px, &options).map_err(|_| INVALID_SCHEMA)?;
    Ok(crate::image::Raster::from_rgba(w, h, v))
}
pub(crate) fn paint(node: &UiNode, frame: El, w: f32, h: f32) -> El {
    match node.kind.as_str() {
        "svg" => crate::image::paint(frame, node.raster.as_ref(), Some("fit"), w, h),
        "canvas" => match node.event_graphics.as_ref().and_then(|o| o.canvas.as_ref()) {
            Some(scene) => frame
                .clip_rounded(0.)
                .child(canvas(scene.shape()).size(w, h)),
            None => frame,
        },
        _ => frame,
    }
}
/// Same-epoch snapshots retain stable shape; visibility changes must not revive hidden motion.
pub(crate) fn retargeted(old: &UiNode, new: &UiNode) -> bool {
    old.visible
        && new.visible
        && old.name == new.name
        && ((old.value != new.value
            && new
                .event_graphics
                .as_ref()
                .is_none_or(|o| o.transport.is_none())
            && new
                .event_graphics
                .as_ref()
                .is_some_and(|o| o.motion.is_some()))
            || old
                .children
                .iter()
                .zip(&new.children)
                .any(|(a, b)| retargeted(a, b)))
}
pub(crate) fn destination(node: &UiNode, x: f32, y: f32) -> [f32; 2] {
    let [dx, dy] = node
        .event_graphics
        .as_ref()
        .and_then(|e| e.motion)
        .unwrap_or_default();
    let p = crate::animation::visual_position(node);
    [dx.mul_add(p, x), dy.mul_add(p, y)]
}
// Never touch dropped paths. Decline the entire batch if even one cannot be faithfully represented.
pub(crate) fn acceptable_paths(paths: &[PathBuf]) -> bool {
    if paths.is_empty() || paths.len() > 64 {
        return false;
    }
    paths
        .iter()
        .try_fold(0usize, |total, path| {
            let s = path.to_str()?;
            if s.is_empty() || s.len() > 32_768 || s.contains('\0') {
                return None;
            }
            total.checked_add(s.len()).filter(|n| *n <= 131_072)
        })
        .is_some()
}
pub(crate) fn path_payload(paths: &[PathBuf]) -> Option<String> {
    #[derive(serde::Serialize)]
    struct Files<'a> {
        paths: &'a [PathBuf],
    }
    if !acceptable_paths(paths) {
        return None;
    }
    serde_json::to_string(&Files { paths }).ok()
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn drop_paths_do_not_access_disk_or_truncate() {
        let p = vec![
            PathBuf::from("C:/unavailable/Ежик.txt"),
            PathBuf::from("C:/unavailable/曲線.svg"),
        ];
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&path_payload(&p).unwrap()).unwrap()["paths"]
                [1],
            "C:/unavailable/曲線.svg"
        );
        assert!(path_payload(&[]).is_none());
        assert!(path_payload(&vec![p[0].clone(); 65]).is_none());
    }
    #[test]
    fn snapshot_validates_controls_and_aliases() {
        let parse = |v: &str| {
            let mut n: UiNode = serde_json::from_str(v).unwrap();
            n.prepare(&mut Default::default())
        };
        assert_eq!(
            parse(
                r#"{"kind":"button","name":"b","event_graphics":{"shortcuts":["ctrl+shift+j","F4"]}}"#
            ),
            Ok(())
        );
        assert!(parse(r#"{"kind":"button","name":"b","event_graphics":{"shortcuts":["ctrl+shift+j","Shift+Ctrl+J"]}}"#).is_err());
        assert!(parse(r#"{"kind":"canvas","name":"b"}"#).is_err());
        assert!(parse(r#"{"kind":"svg","name":"b","event_graphics":{"svg":"not XML"}}"#).is_err());
    }

    #[test]
    fn canvas_and_svg_paint_distinct_pixels_and_reject_bad_patch_atomically() {
        use crate::*;
        use serde_json::json;
        use std::{ffi::CString, fs::File, ptr};
        let path = tempfile::tempdir().unwrap();
        let c = |s: &str| CString::new(s).unwrap();
        let host = rune_host_create(None, ptr::null_mut());
        assert!(!host.is_null());
        struct Guard(*mut RuneHost);
        impl Drop for Guard {
            fn drop(&mut self) {
                assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
            }
        }
        let _drop_host = Guard(host);
        let scene = |color: &str| json!({"size":[20,20],"paths":[{"points":[[0,0],[20,0],[20,20],[0,20]],"fill":color}]});
        let svg = r##"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><circle cx="10" cy="10" r="9" fill="#00ff00"/></svg>"##;
        let tree = json!({"name":"F","kind":"form","w":80,"h":50,"fill":"#ffffff","children":[
          {"name":"V","kind":"canvas","x":2,"y":1,"w":24,"h":24,"event_graphics":{"canvas":scene("#ff0000")}},
          {"name":"S","kind":"svg","x":38,"y":1,"w":24,"h":24,"event_graphics":{"svg":svg}}]});
        assert_eq!(
            unsafe { rune_bridge_load_tree(host, c(&tree.to_string()).as_ptr()) },
            OK
        );
        let read = || {
            let f = path.path().join("pixels.png");
            assert_eq!(
                unsafe {
                    rune_bridge_render_headless_png(host, 80, 50, c(f.to_str().unwrap()).as_ptr())
                },
                OK
            );
            let mut reader = png::Decoder::new(File::open(f).unwrap())
                .read_info()
                .unwrap();
            let mut buf = vec![0; reader.output_buffer_size()];
            reader.next_frame(&mut buf).unwrap();
            buf
        };
        let at = |b: &[u8], x: usize, y: usize| {
            let a = (80 * y + x) * 4;
            [b[a], b[a + 1], b[a + 2], b[a + 3]]
        };
        let before = read();
        assert_eq!(at(&before, 12, 12), [255, 0, 0, 255]);
        assert_eq!(at(&before, 50, 13), [0, 255, 0, 255]);
        assert_eq!(at(&before, 38, 1), [255, 255, 255, 255]);
        let patch = |name: &str, value: &serde_json::Value| unsafe {
            rune_bridge_patch_canvas(host, c(name).as_ptr(), c(&value.to_string()).as_ptr())
        };
        assert_eq!(patch("V", &scene("bad")), INVALID_SCHEMA);
        assert_eq!(patch("S", &scene("#0000ff")), UNKNOWN_CONTROL);
        assert_eq!(read(), before);
        assert_eq!(patch("V", &scene("#0000ff")), OK);
        let after = read();
        assert_eq!(at(&after, 12, 12), [0, 0, 255, 255]);
        assert_eq!(at(&after, 50, 13), [0, 255, 0, 255]);
    }
}
