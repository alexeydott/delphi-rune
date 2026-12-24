// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A genuine binary checkbox face shared by command-deck, Quick Access and
//! utility occurrences. Native menu rows use Kit's menuitemcheckbox instead.
use super::*;
use crate::ribbon::TogglePresentation;

pub(super) fn is_checkbox(c: &Control) -> bool {
    c.toggle_presentation == TogglePresentation::Checkbox
}

/// Space beyond the authored caption in compact command aliases (DIP).
pub(super) const LABEL_EXTRA: f32 = 31.;

pub(super) fn face(
    p: &Paint<'_>, c: &Control, key: String, w: f32, h: f32, en: bool,
) -> El {
    let enabled = p.enabled && en && w >= 1. && h >= 1.;
    let t = p.palette;
    let title = title(c);
    let size = (h - 4.).clamp(0., 16.).min((w - 5.).max(0.));
    let mut content = el()
        .key(key)
        .size(w.max(0.), h.max(0.))
        .clip_rounded(2.)
        .radius(2.)
        .fill(Color::TRANSPARENT)
        .focus_ring(2., 0., Color::srgb(t.focus));
    if size >= 8. {
        let checked = c.pressed;
        let mut marker = el()
            .key("checkbox-indicator")
            .absolute(5., (h - size) / 2.)
            .size(size, size)
            .radius(2.)
            .border(1., Color::srgb(if checked && enabled { t.focus } else { t.edge }))
            .fill(Color::srgb(if checked && enabled { t.button } else { t.field }))
            .a11y_hidden()
            .inert();
        if checked {
            let symbol = (size-3.).clamp(5.,12.);
            marker = marker.child(
                icon(&rune_kit_core::glyphs::CHECK_SMALL, symbol)
                    .key("checkbox-mark")
                    .absolute((size-symbol)/2., (size-symbol)/2.)
                    .color(Color::srgb(if enabled { t.button_ink } else { t.muted })),
            );
        }
        content = content.child(marker);
    }
    let x = 5. + size + 6.;
    content = content.child(
        text(title)
            .key("caption")
            .font(rune::TextStyle::new(12.,400.))
            .color(if enabled { p.normal_ink } else { Color::srgb(t.muted) })
            .truncate()
            .align(rune::Align::Start)
            .align_y(rune::Align::Center)
            .absolute(x,0.)
            .size((w-x-4.).max(0.),h.max(0.))
            .a11y_hidden()
            .inert(),
    );
    // The headless Rune checkbox supplies the accessibility role, exact
    // checked state and keyboard semantics. The existing Ribbon activation
    // route adds one handler to this element, rather than a second inner click.
    let mut b = rune_kit_core::headless::Checkbox::new(c.pressed,content)
        .label(title)
        .disabled(!enabled)
        .build();
    if let Some(tip) = c.tooltip.as_deref() {
        b = b.help(tip);
    } else {
        b = b.help_when_descendant_truncated("caption",title,None);
    }
    if enabled {
        // Ribbon keyboard commands support Enter as well as the native
        // checkbox's Space action. KeyTips still activate the same command.
        b.cursor(Cursor::Pointer)
            .press_on_return()
            .hover_fill(Color::srgb(t.hover))
            .press_fill(Color::srgb(t.press))
    } else if !p.enabled {
        b.inert()
    } else {
        // A disabled checkbox remains a semantically disabled, readable
        // checkbox. It is not a passive label and its check mark stays visible.
        b
    }
}

#[cfg(test)]
#[path = "gui_ribbon_checkbox_tests.rs"]
mod tests;
