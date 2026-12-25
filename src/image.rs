// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A bounded, decoded-once image shared across Rune view snapshots. The bridge never opens a source path.
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE};
use rune::{El, Pixels, SurfaceFit};
use std::io::Cursor;
pub(crate) const MAX_BYTES: usize = 2 * 1024 * 1024;
const MAX_PIXELS: u64 = 2_097_152;
pub(crate) const MAX_TREE_PIXELS: u64 = 8_388_608;
#[derive(Debug, Clone)]
pub(crate) struct Raster {
    pixels: Pixels,
    w: u32,
    h: u32,
    has_ink: bool,
}

impl Raster {
    pub(crate) fn from_rgba(w: u32, h: u32, rgba: Vec<u8>) -> Self {
        // Record only the decoded alpha witness once; never re-decode an asset
        // or use a per-pixel source hit mask. Ordinary transparent images remain valid.
        let has_ink = rgba.as_chunks::<4>().0.iter().any(|p| p[3] != 0);
        Self {
            pixels: Pixels::from_rgba(w, h, rgba),
            w,
            h,
            has_ink,
        }
    }
    pub(crate) fn has_ink(&self) -> bool { self.has_ink }
    pub(crate) fn area(&self) -> u64 {
        u64::from(self.w) * u64::from(self.h)
    }
}

pub(crate) fn from_hex(hex: &str) -> Result<Raster, Code> {
    if hex.len() > MAX_BYTES * 2 {
        return Err(OUT_OF_RANGE);
    }
    if !hex.len().is_multiple_of(2) {
        return Err(INVALID_SCHEMA);
    }
    let mut bytes = Vec::with_capacity(hex.len() / 2);
    for p in hex.as_bytes().as_chunks::<2>().0 {
        let digit = |b: u8| (b as char).to_digit(16).ok_or(INVALID_SCHEMA);
        bytes.push((digit(p[0])? * 16 + digit(p[1])?) as u8);
    }
    decode(&bytes)
}
pub(crate) fn decode(bytes: &[u8]) -> Result<Raster, Code> {
    if bytes.len() > MAX_BYTES {
        return Err(OUT_OF_RANGE);
    }
    let mut d = png::Decoder::new(Cursor::new(bytes));
    d.set_limits(png::Limits {
        bytes: 32 * 1024 * 1024,
    });
    d.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut r = d.read_info().map_err(|_| INVALID_SCHEMA)?;
    let (w, h) = (r.info().width, r.info().height);
    if w == 0 || h == 0 || w > 4096 || h > 4096 || u64::from(w) * u64::from(h) > MAX_PIXELS {
        return Err(OUT_OF_RANGE);
    }
    if r.info().animation_control.is_some() {
        return Err(INVALID_SCHEMA);
    }
    let mut buf = vec![0; r.output_buffer_size()];
    let info = r.next_frame(&mut buf).map_err(|_| INVALID_SCHEMA)?;
    r.finish().map_err(|_| INVALID_SCHEMA)?;
    let src = &buf[..info.buffer_size()];
    let rgba = match info.color_type {
        png::ColorType::Rgba => src.to_vec(),
        png::ColorType::Rgb => src
            .as_chunks::<3>()
            .0
            .iter()
            .flat_map(|p| [p[0], p[1], p[2], 255])
            .collect(),
        png::ColorType::Grayscale => src.iter().flat_map(|&v| [v, v, v, 255]).collect(),
        png::ColorType::GrayscaleAlpha => src
            .as_chunks::<2>()
            .0
            .iter()
            .flat_map(|p| [p[0], p[0], p[0], p[1]])
            .collect(),
        png::ColorType::Indexed => return Err(INVALID_SCHEMA),
    };
    Ok(Raster::from_rgba(w, h, rgba))
}
pub(crate) fn paint(frame: El, image: Option<&Raster>, mode: Option<&str>, w: f32, h: f32) -> El {
    let Some(i) = image else { return frame };
    let (iw, ih) = (i.w as f32, i.h as f32);
    let draw = match mode.unwrap_or("fit") {
        "stretch" => frame.pixels(&i.pixels),
        "tile" => frame.pixels_tile(&i.pixels, [iw, ih]),
        "original" | "center" | "place" => {
            let factor = if mode == Some("place") {
                (w / iw).min(h / ih).min(1.0)
            } else {
                1.0
            };
            let (sw, sh) = (iw * factor, ih * factor);
            let (x, y) = if mode == Some("original") {
                (0.0, 0.0)
            } else {
                ((w - sw) * 0.5, (h - sh) * 0.5)
            };
            frame.child(rune::el().absolute(x, y).size(sw, sh).pixels(&i.pixels))
        }
        _ => frame.pixels_fit(&i.pixels, SurfaceFit::Fit),
    };
    draw.clip_rounded(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{collections::HashSet, io::Read};
    fn palette() -> Vec<u8> {
        let mut bytes = Vec::new();
        {
            let mut e = png::Encoder::new(&mut bytes, 2, 1);
            e.set_depth(png::BitDepth::Eight);
            e.set_color(png::ColorType::Indexed);
            e.set_palette(vec![255, 0, 0, 0, 255, 0]);
            e.set_trns(vec![255, 0]);
            e.write_header().unwrap().write_image_data(&[0, 1]).unwrap();
        }
        bytes
    }
    #[test]
    fn image_controls_paint_real_palette_transparency_and_letterbox() {
        let p = palette();
        let mut node:crate::UiNode=serde_json::from_value(serde_json::json!({"name":"r","kind":"form","w":40,"h":40,"fill":"#ffffff","children":[{"name":"img","kind":"image","w":40,"h":40}]})).unwrap();
        node.prepare(&mut HashSet::new()).unwrap();
        node.children[0].raster = Some(decode(&p).unwrap());
        let td = tempfile::tempdir().unwrap();
        let path = td.path().join("png.png");
        crate::render_tree_to_png_file(Some(&node), 40, 40, path.to_str().unwrap()).unwrap();
        let mut input = Vec::new();
        std::fs::File::open(path)
            .unwrap()
            .read_to_end(&mut input)
            .unwrap();
        let mut r = png::Decoder::new(Cursor::new(input)).read_info().unwrap();
        let mut out = vec![0; r.output_buffer_size()];
        r.next_frame(&mut out).unwrap();
        let pix = |x: usize, y: usize| &out[4 * (y * 40 + x)..4 * (y * 40 + x) + 4];
        assert_eq!(pix(1, 2), [255, 255, 255, 255], "fit letterbox");
        let opaque = pix(4, 20);
        assert!(
            opaque[0] > 220 && opaque[1] < 40,
            "opaque image missing: {opaque:?}"
        );
        let clear = pix(36, 20);
        assert!(
            clear[0] > 235 && clear[1] > 235 && clear[2] > 235,
            "alpha not respected: {clear:?}"
        );
    }
    #[test]
    fn images_reject_oversize_malformed_or_truncated_data() {
        assert!(decode(&[]).is_err());
        assert!(from_hex("f").is_err());
        assert!(from_hex("xx").is_err());
        let mut bytes = palette();
        bytes.truncate(bytes.len() - 9);
        assert!(decode(&bytes).is_err());
        assert_eq!(decode(&vec![0; MAX_BYTES + 1]).unwrap_err(), OUT_OF_RANGE);
    }
}
