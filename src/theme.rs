// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Per-host appearance and semantic colors shared by native windows and PNG exports.
//! No process-wide scheme, OS preference, widget data or view epoch is mutated.
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::Arc;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
#[repr(u8)]
pub(crate) enum Mode {
    System = 0,
    Light = 1,
    Dark = 2,
}
impl Mode {
    pub(crate) fn from_wire(v: u32) -> Result<Self, crate::Code> {
        match v {
            0 => Ok(Self::System),
            1 => Ok(Self::Light),
            2 => Ok(Self::Dark),
            _ => Err(crate::OUT_OF_RANGE),
        }
    }
    #[cfg(any(windows, target_os = "linux"))]
    pub(crate) fn scheme(self) -> rune::ColorScheme {
        match self {
            Self::System => rune::ColorScheme::System,
            Self::Light => rune::ColorScheme::Light,
            Self::Dark => rune::ColorScheme::Dark,
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Info {
    pub requested: Mode,
    pub dark: bool,
    pub source: u32,
}

// Bits 0..1: requested mode. Bits 2..3: last known native preference
// (0 unknown, 1 light, 2 dark). Bit 4 marks the owning toolkit override.
// Coupled fields are read as one snapshot.
#[derive(Debug, Default)]
pub(crate) struct ThemeState {
    bits: AtomicU8,
}
impl ThemeState {
    pub(crate) fn set(&self, mode: Mode) -> bool {
        self.bits
            .try_update(Ordering::AcqRel, Ordering::Acquire, |v| {
                let new = (v & !3) | mode as u8;
                (v != new).then_some(new)
            })
            .is_ok()
    }
    pub(crate) fn observe(&self, os_dark: Option<bool>) {
        let v = match os_dark {
            Some(true) => 2 << 2,
            Some(false) => 1 << 2,
            None => 0,
        };
        let _ = self
            .bits
            .try_update(Ordering::AcqRel, Ordering::Acquire, |bits| {
                if bits & 16 != 0 { return None; }
                let next = (bits & 3) | v;
                (bits != next).then_some(next)
            });
    }
    fn host_override(&self, dark: Option<bool>) {
        let setting = match dark { Some(false)=>16|4, Some(true)=>16|8, None=>0 };
        let _=self.bits.try_update(Ordering::AcqRel, Ordering::Acquire, |bits| {
            let next=(bits & 3)|setting; (next!=bits).then_some(next)
        });
    }
    pub(crate) fn info(&self) -> Info {
        let v = self.bits.load(Ordering::Acquire);
        match v & 3 {
            1 => Info {
                requested: Mode::Light,
                dark: false,
                source: 0,
            },
            2 => Info {
                requested: Mode::Dark,
                dark: true,
                source: 0,
            },
            _ => Info {
                requested: Mode::System,
                dark: ((v >> 2) & 3) != 1,
                source: if ((v >> 2) & 3) == 0 { 2 } else { 1 },
            },
        }
    }
    /// Detached queries use the exact preference reader used by this pinned Rune.
    /// No registry writes, process-global appearance overrides or window creation.
    pub(crate) fn query(&self) -> Info {
        if self.bits.load(Ordering::Acquire) & 19 == 0 {
            #[cfg(windows)]
            {
                // A plain reread can consume the cache transition before Windows
                // broadcasts WM_SETTINGCHANGE, leaving an already-open window
                // asleep. Use Rune's notification-aware refresh: it wakes live
                // windows only if the actual native preference has changed.
                rune_host::platform::preferences::on_windows_setting_change();
                self.observe(rune_host::platform::preferences::dark());
            }
            #[cfg(target_os = "linux")]
            self.observe(rune_host::platform::preferences::dark());
        }
        self.info()
    }
}
/// Packed sRGB role values, never applied on top of caller-owned image/vector pixels.
/// The Kit widgets take the same effective preference and preserve native semantic states.
pub(crate) struct Palette {
    pub window: u32,
    pub panel: u32,
    pub tab: u32,
    pub field: u32,
    pub edge: u32,
    pub ink: u32,
    pub muted: u32,
    pub focus: u32,
    pub icon: u32,
    pub hover: u32,
    pub press: u32,
    pub selected: u32,
    pub selected_ink: u32,
    pub selected_detail: u32,
    pub button: u32,
    pub button_ink: u32,
    pub button_hover: u32,
    pub button_press: u32,
    pub selected_row: u32,
    pub check: u32,
    pub track: u32,
    pub row: u32,
    pub row_alt: u32,
    pub error: u32,
    pub keytip: u32,
    pub keytip_ink: u32,
}
impl Palette {
    /// Resolve a role deliberately authored in a UiNode fill or text_color.
    /// Never traverse SVG, raster pixels, canvas commands or color-picker values.
    pub(crate) fn role(&self, value: &str) -> Option<u32> {
        Some(match value {
            "@window" => self.window,
            "@panel" => self.panel,
            "@tab" => self.tab,
            "@field" => self.field,
            "@ink" => self.ink,
            "@muted" => self.muted,
            "@edge" => self.edge,
            "@icon" => self.icon,
            "@focus" => self.focus,
            "@button" => self.button,
            "@button_ink" => self.button_ink,
            "@button_hover" => self.button_hover,
            "@button_press" => self.button_press,
            "@selected" => self.selected,
            "@selected_ink" => self.selected_ink,
            "@selected_detail" => self.selected_detail,
            "@selected_row" => self.selected_row,
            "@error" => self.error,
            "@hover" => self.hover,
            "@press" => self.press,
            "@check" => self.check,
            "@track" => self.track,
            "@row" => self.row,
            "@row_alt" => self.row_alt,
            "@keytip" => self.keytip,
            "@keytip_ink" => self.keytip_ink,
            "@accent" => self.focus,
            _ => return None,
        })
    }

    /// Common backing for an authored node in both window and PNG renderers.
    /// A Kit wrapper has no brush of its own: any space its child leaves empty
    /// reveals the authored parent. Opaque defaults are opt-in surfaces.
    pub(crate) fn frame_fill(&self, kind: &str, authored: Option<&str>) -> rune::Color {
        use rune::Color;
        let fallback = match kind {
            "form" => Color::srgb(self.window),
            "rect" | "list" | "scroll" | "ribbon" => Color::srgb(self.panel),
            "button" => Color::srgb(self.button),
            "edit" => Color::srgb(self.field),
            _ => Color::srgba(0),
        };
        self.authored(authored, fallback)
    }

    pub(crate) fn authored(&self, value: Option<&str>, fallback: rune::Color) -> rune::Color {
        match value.and_then(|s| self.role(s)) {
            Some(rgb) => rune::Color::srgb(rgb),
            None => crate::rune_renderer::color_or(value, fallback),
        }
    }
}

pub(crate) const DARK: Palette = Palette {
    window: 0x151a22,
    panel: 0x202936,
    tab: 0x192331,
    field: 0x253241,
    edge: 0x65768b,
    ink: 0xf3f6fa,
    muted: 0xb9c6d6,
    focus: 0x81b6ff,
    icon: 0xb9d8fa,
    hover: 0x374b61,
    press: 0x405e7a,
    selected: 0x304d6c,
    selected_ink: 0xe4f0ff,
    selected_detail: 0xe4f0ff,
    button: 0x315eab,
    button_ink: 0xffffff,
    button_hover: 0x3c70bf,
    button_press: 0x294e90,
    selected_row: 0x2362ba,
    check: 0x69d1b3,
    track: 0x324359,
    row: 0x26354a,
    row_alt: 0x202d40,
    error: 0xfa8590,
    keytip: 0xf9cb72,
    keytip_ink: 0x162030,
};
pub(crate) const LIGHT: Palette = Palette {
    window: 0xf7f8fb,
    panel: 0xf0f3f8,
    tab: 0xe7edf5,
    field: 0xffffff,
    edge: 0x8190a3,
    ink: 0x172b42,
    muted: 0x475c73,
    focus: 0x155696,
    icon: 0x264f7c,
    hover: 0xd9e6f4,
    press: 0xc2d7ef,
    selected: 0xd1e4fa,
    selected_ink: 0x102c4a,
    selected_detail: 0x475c73,
    button: 0x22599c,
    button_ink: 0xffffff,
    button_hover: 0x184d87,
    button_press: 0x153e6e,
    selected_row: 0xd1e4fa,
    check: 0x127460,
    track: 0xc8d4e4,
    row: 0xffffff,
    row_alt: 0xeaf0f6,
    error: 0xb32137,
    keytip: 0xffe399,
    keytip_ink: 0x382a0c,
};
pub(crate) fn palette(dark: bool) -> &'static Palette {
    if dark {
        &DARK
    } else {
        &LIGHT
    }
}

// Multiple hosts can live on a single thread, and the Kit contains Rc. Keep both
// palettes in the view, not process global; changing appearance never rebuilds editors.
#[cfg(any(windows, target_os = "linux"))]
pub(crate) struct WindowTheme {
    state: Arc<ThemeState>,
    mode: Mode,
    dark: std::cell::Cell<bool>,
    embedded_os: std::cell::Cell<Option<bool>>,
    light_kit: rune_kit_core::Kit,
    dark_kit: rune_kit_core::Kit,
}
#[cfg(any(windows, target_os = "linux"))]
impl Drop for WindowTheme {
    fn drop(&mut self) {
        if self.embedded_os.get().is_some() {self.state.host_override(None);}
    }
}
impl WindowTheme {
    pub(crate) fn new(state: Arc<ThemeState>) -> Self {
        let info = state.query();
        Self {
            state,
            mode: info.requested,
            dark: std::cell::Cell::new(info.dark),
            embedded_os: std::cell::Cell::new(None),
            light_kit: rune_kit_core::Kit::neutral(false),
            dark_kit: rune_kit_core::Kit::neutral(true),
        }
    }
    pub(crate) fn preview(dark: bool) -> Self {
        let s = Arc::new(ThemeState::default());
        s.set(if dark { Mode::Dark } else { Mode::Light });
        Self::new(s)
    }
    pub(crate) fn mode(&self) -> Mode {
        self.mode
    }
    pub(crate) fn poll(&mut self, tx: &mut rune::Tx) -> bool {
        let next = self.state.info().requested;
        if self.mode == next {
            return false;
        }
        self.mode = next;
        tx.set_color_scheme(next.scheme());
        true
    }
    pub(crate) fn begin(&self, _system_dark: bool) {
        // Reading Cx::env() subscribes this view to the runtime's native theme changes.
        // Its bool alone does not distinguish an observed preference from an
        // unsupported compositor. The pinned preference reader is cached by Rune.
        if self.state.info().requested == Mode::System {
            self.apply_native(self.embedded_os.get().or_else(rune_host::platform::preferences::dark));
        } else {
            self.dark.set(self.state.info().dark);
        }
    }
    pub(crate) fn set_embedded_system(&self, dark: bool) {
        self.embedded_os.set(Some(dark));
        self.state.host_override(Some(dark));self.dark.set(self.state.info().dark);
    }
    pub(crate) fn apply_native(&self, os: Option<bool>) {
        self.state.observe(os);
        self.dark.set(self.state.info().dark);
    }
    pub(crate) fn palette(&self) -> &'static Palette {
        palette(self.dark.get())
    }
    pub(crate) fn kit(&self) -> &rune_kit_core::Kit {
        if self.dark.get() {
            &self.dark_kit
        } else {
            &self.light_kit
        }
    }
}
