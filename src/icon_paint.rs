// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Shared immutable artwork paint for Ribbon and ordinary button faces.
use crate::ribbon::RibbonIcon;
use rune::{el,text,Align,Color,El};
pub(crate) fn custom_symbol(source: &RibbonIcon, points: f32, color: Color) -> Option<El> {
    match source {
        RibbonIcon::Font { face, glyph, .. } => Some(
            text(glyph.as_str())
                .font(
                    rune::TextStyle::new(points, 400.)
                        .family(*face)
                        .features("'liga' 1"),
                )
                .align(Align::Center)
                .align_y(Align::Center)
                .color(color)
                .size(points, points),
        ),
        RibbonIcon::Svg { raster, .. } | RibbonIcon::Png { raster, .. } => Some(crate::image::paint(
            el().size(points, points),
            Some(raster),
            Some("fit"),
            points,
            points,
        )),
    }
}
