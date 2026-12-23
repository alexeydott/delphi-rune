// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Built-in Rune vectors and caller-owned, prevalidated Ribbon artwork.
use super::{Control, Kind, Model};
use crate::ribbon::RibbonIcon;
use rune::{el, icon, text, Align, Color, El, Icon};

static PASTE: Icon = Icon {
    name: "ribbon-paste",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2"><path d="M8 5H5v16h14V5h-3"/><rect x="8" y="2" width="8" height="5" rx="1"/></g>"#,
};
static BOLD: Icon = Icon {
    name: "ribbon-bold",
    view: 24.,
    body: r#"<path fill="none" stroke="currentColor" stroke-width="2.8" d="M6 4h7a4 4 0 0 1 0 8H6z M6 12h8a4 4 0 0 1 0 8H6z"/>"#,
};
static SAVE: Icon = Icon {
    name: "ribbon-save",
    view: 24.,
    body: r#"<path fill="none" stroke="currentColor" stroke-width="2" d="M3 3h13l5 5v13H3z M7 3v6h9V3 M7 21v-8h10v8"/>"#,
};
static PICTURE: Icon = Icon {
    name: "ribbon-picture",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2"><rect x="2" y="3" width="20" height="18" rx="2"/><circle cx="8" cy="8" r="2"/><path d="m3 18 5-6 4 4 4-6 6 8"/></g>"#,
};
static UNDO: Icon = Icon {
    name: "ribbon-undo",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 4 3 10l6 6M4 10h10a7 7 0 0 1 7 7v2"/></g>"#,
};
static REDO: Icon = Icon {
    name: "ribbon-redo",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 4 6 6-6 6m5-6H10a7 7 0 0 0-7 7v2"/></g>"#,
};
static PRINT: Icon = Icon {
    name: "ribbon-print",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M7 8V3h10v5M6 17H3V9h18v8h-3M7 14h10v7H7zM17 11h1"/></g>"#,
};
static CUT: Icon = Icon {
    name: "ribbon-cut",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="6" cy="6" r="3"/><circle cx="6" cy="18" r="3"/><path d="m8 8 12 12M8 16 20 4"/></g>"#,
};
static SELECT_ALL: Icon = Icon {
    name: "ribbon-select-all",
    view: 24.,
    body: r#"<g stroke="currentColor" fill="none" stroke-width="2"><path d="M3 8V3h5m8 0h5v5m0 8v5h-5m-8 0H3v-5"/><path d="M7 8h10v8H7z"/></g>"#,
};
static SAVE_AS: Icon = Icon {
    name: "ribbon-save-as",
    view: 24.,
    body: r#"<g fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M11 20H3V3h12l4 4v3M6 3v6h7V3M6 18v-5h7"/><path d="m13 19 6-7 3 2-6 7-4 1z"/></g>"#,
};
static GENERIC: Icon = Icon {
    name: "ribbon-command",
    view: 24.,
    body: r#"<rect x="4" y="4" width="16" height="16" rx="3" fill="none" stroke="currentColor" stroke-width="2"/>"#,
};
pub(super) fn recognized_glyph(name: &str) -> Option<&'static Icon> {
    Some(match name {
        "Paste" => &PASTE,
        "Cut" => &CUT,
        "SelectAll" => &SELECT_ALL,
        "FileSaveAs" => &SAVE_AS,
        "Copy" => &rune_kit_core::glyphs::COPY,
        "Bold" => &BOLD,
        "FileSave" => &SAVE,
        "PictureInsertFromFile" => &PICTURE,
        "ZoomToSelection" => &rune_kit_core::glyphs::FIT,
        "Find" => &rune_kit_core::glyphs::SEARCH,
        "FilePrintPreview" => &rune_kit_core::glyphs::FILE_TEXT,
        "FileOpen" => &rune_kit_core::glyphs::FOLDER_OPEN,
        "FileNew" | "FileNewDefault" => &rune_kit_core::glyphs::FILE,
        "Undo" => &UNDO,
        "Redo" => &REDO,
        "FilePrint" | "FilePrintQuick" => &PRINT,
        "Lock" => &rune_kit_core::glyphs::LOCK,
        "ViewGridlines" => &rune_kit_core::glyphs::EYE,
        "TableInsert" => &rune_kit_core::glyphs::FILE,
        _ => return None,
    })
}
pub(super) fn glyph(c: &Control) -> Option<&'static Icon> {
    c.image_mso
        .as_deref()
        .map(|name| recognized_glyph(name).unwrap_or(&GENERIC))
}

pub(super) fn has_icon(c: &Control) -> bool {
    c.icon.is_some() || c.image_mso.is_some()
}
pub(super) fn identifiable(c: &Control) -> bool {
    c.icon.is_some() || c.image_mso.as_deref().and_then(recognized_glyph).is_some()
}
/// A split's image belongs to its primary hit target only. The submenu must
/// not masquerade as the primary when that action is hidden.
pub(super) fn symbol_source<'a>(m: &'a Model, c: &'a Control) -> &'a Control {
    if matches!(c.kind, Kind::Button | Kind::ToggleButton) {
        if let Some(parent) = c
            .parent
            .as_ref()
            .and_then(|id| m.controls.get(id))
            .filter(|n| n.kind == Kind::SplitButton && has_icon(n))
        {
            return parent;
        }
    }
    c
}
/// Only builds a retained paint node; faces were registered and SVG decoded
/// by the owner/importer. Never parse markup or look up a file while drawing.
pub(super) fn command_symbol(c: &Control, points: f32, color: Color) -> Option<El> {
    if let Some(icon) = &c.icon { return custom_symbol(icon, points, color); }
    glyph(c).map(|g| icon(g, points).color(color))
}
/// Image data and font handles were resolved on the owner side, never during paint.
pub(super) fn custom_symbol(source: &RibbonIcon, points: f32, color: Color) -> Option<El> {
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
