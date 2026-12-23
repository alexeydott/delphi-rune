// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit semantic roles for the independent Win64 specimen. It does not link the
//! bridge. The native/Delphi theme acceptance compares these same surfaces in live windows.
use rune::ColorScheme;

#[derive(Clone, Copy)]
pub struct Palette {
    pub window: u32,
    pub panel: u32,
    pub row: u32,
    pub field: u32,
    pub ink: u32,
    pub muted: u32,
    pub edge: u32,
    pub focus: u32,
    pub selection: u32,
    pub button: u32,
    pub button_ink: u32,
    pub hover: u32,
    pub press: u32,
    pub error: u32,
}
pub const DARK: Palette = Palette {
    window: 0x151a22,
    panel: 0x202936,
    row: 0x26354a,
    field: 0x253241,
    ink: 0xf3f6fa,
    muted: 0xb9c6d6,
    edge: 0x65768b,
    focus: 0x81b6ff,
    selection: 0x304d6c,
    button: 0x315eab,
    button_ink: 0xffffff,
    hover: 0x3c70bf,
    press: 0x294e90,
    error: 0xfa8590,
};
pub const LIGHT: Palette = Palette {
    window: 0xf7f8fb,
    panel: 0xf0f3f8,
    row: 0xffffff,
    field: 0xffffff,
    ink: 0x172b42,
    muted: 0x475c73,
    edge: 0x8190a3,
    focus: 0x155696,
    selection: 0xd1e4fa,
    button: 0x22599c,
    button_ink: 0xffffff,
    hover: 0x184d87,
    press: 0x153e6e,
    error: 0xb32137,
};
pub const GLYPH_INK: u32 = 0x17202f;
pub const GLYPH_PAPER: u32 = 0xffffff;

// Per-window only: Rune owns OS preference observation and notification. Explicit choices
// are authoritative even if Windows reports an opposite system appearance later.
pub fn colors(mode: ColorScheme, system_dark: bool) -> (Palette, bool) {
    let dark = mode.is_dark(system_dark);
    (if dark { DARK } else { LIGHT }, dark)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_system_tracks_windows_and_glyph_colors_do_not_follow_the_form() {
        for sys in [false, true] {
            for (mode, want) in [
                (ColorScheme::System, sys),
                (ColorScheme::Light, false),
                (ColorScheme::Dark, true),
            ] {
                let (p, dark) = colors(mode, sys);
                assert_eq!(dark, want);
                assert_eq!(p.window, if want { DARK.window } else { LIGHT.window });
                assert_ne!(p.ink, p.window);
                assert_ne!(p.error, p.window);
                assert_ne!(p.button, p.hover);
                assert_ne!(p.press, p.hover);
            }
        }
        assert_eq!((GLYPH_INK, GLYPH_PAPER), (0x17202f, 0xffffff));
    }
}
