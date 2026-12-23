// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Render the fixture natively through Rune, never through an image of the supplied browser page.
use crate::{
    catalog::{Catalog, Entry, COUNT},
    view::{label, INK},
};
use rune::render::cpu_boot::{attach_text, CpuPainter, Scene, Target};
use rune::{el, Color, Cx, El, Env, Runtime};
use std::{collections::HashSet, io::BufWriter, path::Path};
const W: usize = 64;
const H: usize = 64;
const COLS: usize = 6;
struct PairScene {
    items: Vec<Entry>,
    disable: bool,
}
fn pair_view(data: &PairScene, _cx: &mut Cx<PairScene>) -> El {
    let mut root = el().w_full().h_full().fill(Color::srgb(0xffffff));
    for (i, e) in data.items.iter().enumerate() {
        let x = (i % COLS * 2 * W) as f32;
        let y = (i / COLS * H) as f32;
        root = root
            .child(label(
                format!("r{i}"),
                e.code.to_owned(),
                [x, y, W as f32, H as f32],
                36.,
                INK,
                Some(!data.disable),
            ))
            .child(label(
                format!("p{i}"),
                e.direct().to_string(),
                [x + W as f32, y, W as f32, H as f32],
                36.,
                INK,
                Some(false),
            ));
    }
    root
}
fn render(items: &[Entry], disable: bool, path: &Path) -> Result<Vec<u8>, String> {
    let w = (W * 2 * COLS) as u32;
    let h = (H * items.len().div_ceil(COLS)) as u32;
    let mut rt = Runtime::new(
        PairScene {
            items: items.to_vec(),
            disable,
        },
        pair_view,
        (w as f32, h as f32),
        Env::new(false, 1.),
    );
    attach_text(&mut rt.text.atlas);
    rt.frame(0.);
    let mut px = vec![0; 4 * w as usize * h as usize];
    let mut painter = CpuPainter::new(1);
    painter.fill_masks(&mut rt.text.atlas);
    let sc = Scene::new(
        &rt.instances,
        &rt.text.atlas,
        &rt.images,
        (w, h),
        rt.clear_color(),
    )
    .spatial_nodes(rt.spatial_nodes());
    painter
        .paint(&sc, &mut Target::new(&mut px, w, h))
        .map_err(|e| format!("paint: {e:?}"))?;
    for p in px.chunks_exact_mut(4) {
        p.swap(0, 2);
    }
    let f = std::fs::File::create_new(path).map_err(|e| e.to_string())?;
    let mut enc = png::Encoder::new(BufWriter::new(f), w, h);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    let mut png = enc.write_header().map_err(|e| e.to_string())?;
    png.write_image_data(&px).map_err(|e| e.to_string())?;
    png.finish().map_err(|e| e.to_string())?;
    Ok(px)
}
fn crop(buf: &[u8], i: usize, j: usize) -> Vec<u8> {
    let x = (i % COLS * 2 + j) * W;
    let y = i / COLS * H;
    let width = 2 * W * COLS;
    let mut out = Vec::with_capacity(W * H * 4);
    for yy in y..y + H {
        let k = (yy * width + x) * 4;
        out.extend_from_slice(&buf[k..k + W * 4]);
    }
    out
}
pub fn verify(c: &Catalog, dir: &Path) -> Result<(), String> {
    std::fs::create_dir(dir)
        .map_err(|e| format!("New evidence directory required {}: {e}", dir.display()))?;
    let buf = render(&c.signs, false, &dir.join("ligatures-and-pua.png"))?;
    let mut unique = HashSet::new();
    let mut equal = 0;
    let mut nonempty = 0;
    let mut chromatic = Vec::new();
    for (i, e) in c.signs.iter().enumerate() {
        let raw = crop(&buf, i, 0);
        if raw == crop(&buf, i, 1) {
            equal += 1;
        }
        if raw.chunks_exact(4).any(|p| p[..3] != [255, 255, 255]) {
            nonempty += 1;
        }
        if raw
            .chunks_exact(4)
            .any(|p| p[..3].iter().max().unwrap() - p[..3].iter().min().unwrap() > 44)
        {
            chromatic.push(e.code.as_str());
        }
        unique.insert(raw);
    }
    let sel = [0, 1, 2, 9, 10, 26, 137, 331].map(|i| c.signs[i].clone());
    let off = render(&sel, true, &dir.join("ligatures-off.png"))?;
    let changed = (0..sel.len())
        .filter(|&i| crop(&off, i, 0) != crop(&off, i, 1))
        .count();
    let signature = crate::catalog::digest(chromatic.join("\n").as_bytes())?;
    let passed = equal == COUNT
        && nonempty == COUNT
        && unique.len() == COUNT
        && chromatic.len() == 255
        && signature == "111f166c9f6401472912f56578143a6fbd99364ecb03f2f8ecf62c3d4e819e51"
        && changed == 8;
    let report = serde_json::json!({"passed":passed,"literal_pua_equal":equal,"unique":unique.len(),"nonempty":nonempty,
        "strongly_chromatic":chromatic.len(),"chromatic_signature":signature,"liga_off_different":changed,
        "sign_ttf_sha256":crate::catalog::SIGN_SHA,"inter_sha256":crate::catalog::INTER_SHA,"method":"actual native Rune CPU raster, 1x, 36 DIP"});
    std::fs::write(
        dir.join("result.json"),
        serde_json::to_vec_pretty(&report).unwrap(),
    )
    .map_err(|e| e.to_string())?;
    if passed {
        Ok(())
    } else {
        Err(report.to_string())
    }
}
