// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual Kit portals. The canonical open value and children belong to the SDK;
//! drag/detent, pointer crossing and pending hover delays belong to this window.
use super::{active, geometry, Target, WindowState};
use crate::{
    controls::{DrawerEdge, Gesture, OpenReason, Spec},
    UiNode,
};
use rune::{el, text, BoolHandler, Color, Cx, El, SwipeEdge, Tx};
use rune_kit_core::{
    Button, Drawer, DrawerConfig, DrawerState, HoverCard, Sheet, SheetDesktopPresentation,
    SheetMetrics, SheetState,
};
use std::time::{Duration, Instant};
const SHOW: Duration = Duration::from_millis(380);
const HIDE: Duration = Duration::from_millis(180);
pub(super) fn is_panel(s: &Spec) -> bool {
    matches!(
        s,
        Spec::HoverCard { .. } | Spec::Drawer { .. } | Spec::Sheet { .. }
    )
}
#[derive(Default)]
pub(super) struct Entry {
    rev: u64,
    open: bool,
    init: bool,
    over: bool,
    focus: bool,
    inside: bool,
    suppressed: bool,
    pending: Option<(Instant, bool, OpenReason)>,
    drawer: DrawerState,
    sheet: SheetState,
    geometry: geometry::Cache,
}
impl Entry {
    pub(super) fn sync(&mut self, s: &Spec, rev: u64) {
        // Mirroring an owner patch updates native state. Returned Kit effects
        // are intentionally not forwarded as new user events (no owner echo).
        let open = match s {
            Spec::Drawer { open, edge, .. } => {
                let side = if matches!(edge, DrawerEdge::Right) {
                    SwipeEdge::Right
                } else {
                    SwipeEdge::Left
                };
                let cfg = DrawerConfig {
                    edge: side,
                    width: 330.,
                    max_fraction: 0.80,
                    ..*self.drawer.config()
                };
                self.drawer.set_config(cfg);
                if *open && !self.drawer.is_open() {
                    drop(self.drawer.open());
                } else if !open && self.drawer.is_visible() {
                    drop(self.drawer.close());
                }
                *open
            }
            Spec::Sheet { open, .. } => {
                if *open && !self.sheet.is_open() {
                    drop(self.sheet.open());
                } else if !open && self.sheet.is_open() {
                    drop(self.sheet.close());
                }
                *open
            }
            Spec::HoverCard { open, .. } => *open,
            _ => return,
        };
        if self.init && self.rev != rev {
            self.pending = None;
            if self.open && !open {
                self.suppressed = self.over || self.focus || self.inside;
                self.inside = false;
            }
        }
        self.open = open;
        self.rev = rev;
        self.init = true;
    }
}
enum Source {
    Trigger,
    Focus,
    Card,
}
fn hover(s: &mut WindowState, t: &Target, source: Source, on: bool, tx: &mut Tx) {
    if !t.valid(s) {
        return;
    }
    let Some(e) = s.advanced.panels.get_mut(&t.name) else {
        return;
    };
    let slot = match source {
        Source::Trigger => &mut e.over,
        Source::Focus => &mut e.focus,
        Source::Card => &mut e.inside,
    };
    if *slot == on {
        return;
    }
    *slot = on;
    let active = e.over || e.focus || e.inside;
    if !active {
        e.suppressed = false;
    }
    if e.suppressed || active == e.open {
        e.pending = None;
        return;
    }
    let delay = if active {
        if e.focus {
            Duration::ZERO
        } else {
            SHOW
        }
    } else {
        HIDE
    };
    let why = if matches!(source, Source::Focus) {
        OpenReason::Focus
    } else {
        OpenReason::Hover
    };
    let at = Instant::now() + delay;
    e.pending = Some((at, active, why));
    s.advanced.next_hover = Some(s.advanced.next_hover.map_or(at, |prior| prior.min(at)));
    tx.wake_after(delay);
}
pub(super) fn tick(s: &mut WindowState, tx: &mut Tx) -> bool {
    let Some(next) = s.advanced.next_hover else {
        return false;
    };
    let now = Instant::now();
    if next > now {
        tx.wake_after(next - now);
        return false;
    }
    s.advanced.next_hover = None;
    let stamp = s.snapshot.stamp;
    let mut due = Vec::new();
    for (name, e) in &mut s.advanced.panels {
        if let Some((at, _, _)) = &e.pending {
            if *at <= now {
                let (_, open, reason) = e.pending.take().unwrap();
                due.push((
                    Target {
                        stamp,
                        name: name.clone(),
                        rev: e.rev,
                    },
                    open,
                    reason,
                ));
            } else {
                s.advanced.next_hover =
                    Some(s.advanced.next_hover.map_or(*at, |prior| prior.min(*at)));
            }
        }
    }
    if let Some(at) = s.advanced.next_hover {
        tx.wake_after(at.saturating_duration_since(now));
    }
    let mut changed = false;
    for (t, open, reason) in due {
        changed |= t.send(s, Gesture::Open { open, reason });
    }
    changed
}
pub(super) fn trigger(
    s: &WindowState,
    spec: &Spec,
    t: Target,
    frame: El,
    en: bool,
    _layers: &mut Vec<El>,
) -> El {
    let (label, open, is_hover) = match spec {
        Spec::HoverCard { label, open, .. } => (label, *open, true),
        Spec::Drawer { label, open, .. } | Spec::Sheet { label, open, .. } => (label, *open, false),
        _ => return frame,
    };
    let key = format!("{}-trigger", t.key());
    let mut b = Button::new(label.as_str()).disabled(!en);
    if en && !is_hover {
        let a = t.clone();
        b = b.on_press(move |s: &mut WindowState, _: &mut Tx| {
            a.send(
                s,
                Gesture::Open {
                    open: !open,
                    reason: OpenReason::Trigger,
                },
            );
        });
    }
    let mut face = b
        .build(s.theme.kit())
        .w_full()
        .key(&key)
        .expanded(open)
        .press_on_return();
    if is_hover && en {
        let a = t.clone();
        let b = t.clone();
        let esc = t.clone();
        face = face
            .chain_on_hover_change_handler(BoolHandler::new(move |s: &mut WindowState, on, tx| {
                hover(s, &a, Source::Trigger, on, tx)
            }))
            .chain_on_focus_change(move |s: &mut WindowState, on, tx| {
                hover(s, &b, Source::Focus, on, tx)
            })
            .on_key(move |s: &mut WindowState, ev, _tx| {
                if ev.key == rune::Key::Escape && open {
                    esc.send(
                        s,
                        Gesture::Open {
                            open: false,
                            reason: OpenReason::Escape,
                        },
                    );
                    // Closing changes the retained portal and can synchronously
                    // change owner-authored status text. Let Rune re-run the view.
                    true
                } else {
                    false
                }
            });
    }
    if !is_hover {
        face = face.has_popup(rune::HasPopup::Dialog);
    }
    frame.child(face)
}
fn dismiss(s: &mut WindowState, t: &Target) {
    // At this pin Kit supplies the same successful dismissal callback for the
    // scrim, its native close button, Escape and swipe. Do not invent a source.
    t.send(
        s,
        Gesture::Open {
            open: false,
            reason: OpenReason::Close,
        },
    );
}
fn children(
    s: &WindowState,
    n: &UiNode,
    e: &Entry,
    w: f32,
    h: f32,
    cx: &Cx<WindowState>,
    nested: &mut Vec<El>,
    read_only: bool,
) -> El {
    let p = e
        .geometry
        .project(s.snapshot.stamp, n, (w.max(1.), h.max(1.)), cx.env().scale);
    let at = geometry::Placed::resolved(n, &p);
    let mut span = (w.max(1.), 0_f32);
    let mut contents = Vec::new();
    for ix in n.presented_indices() {
        let child = at.child(ix);
        if !child.model.visible {
            continue;
        }
        span.0 = span.0.max(child.rect.x + child.rect.w);
        span.1 = span.1.max(child.rect.y + child.rect.h);
        if let Some(c) = super::super::view::control(s, child, !read_only, nested) {
            contents.push(c);
        }
    }
    let body = contents.into_iter().fold(
        el().size(span.0, span.1).min_w(span.0).min_h(span.1),
        El::child,
    );
    el().w_full()
        .h(span.1.min(h.max(1.)))
        .clip_rounded(0.)
        .scroll(rune::ScrollSpec::default())
        .child(body)
}
pub(super) fn layers(s: &WindowState, cx: &mut Cx<WindowState>, layers: &mut Vec<El>) {
    if s.ribbon_ui.file_mount.is_some() || super::super::ribbon::blocked_by_app_overlay(&s.snapshot)
    {
        return;
    }
    // First mount the active modal's true children (their keys anchor nested
    // informative cards). Never present cards with a background/sibling origin.
    let names = s.advanced.front.iter().map(String::as_str).chain(
        s.advanced
            .hover_open
            .iter()
            .map(String::as_str)
            .filter(|name| super::permits(s, name)),
    );
    let k = s.theme.kit();
    let (ww, hh) = cx.window_size();
    if ww < 2. || hh < 2. {
        return;
    }
    for name in names {
        let Some(n) = active(&s.snapshot.tree, name) else {
            continue;
        };
        let Some(w) = &n.widget else { continue };
        let Some(e) = s.advanced.panels.get(name) else {
            continue;
        };
        let t = Target::new(s, n);
        let key = format!("{}-surface", t.key());
        let trigger = format!("{}-trigger", t.key());
        let mut nested = Vec::new();
        match w.spec.as_ref() {
            Spec::HoverCard { title, body, .. } => {
                let (over, esc) = (t.clone(), t.clone());
                let content = children(
                    s,
                    n,
                    e,
                    (ww - 36.).clamp(48., 284.),
                    (hh - 74.).clamp(24., 240.),
                    cx,
                    &mut nested,
                    true,
                );
                HoverCard::new(&key)
                    .open(true)
                    .label(title.as_str())
                    .role("note")
                    .anchor_key(&trigger)
                    .width((ww - 20.).clamp(48., 310.))
                    .child(
                        text(title.clone())
                            .color(Color::srgb(s.theme.palette().ink))
                            .w_full(),
                    )
                    .child(
                        text(body.clone())
                            .color(Color::srgb(s.theme.palette().ink))
                            .w_full(),
                    )
                    .child(content)
                    .on_hover_tx(move |s: &mut WindowState, v, tx| {
                        hover(s, &over, Source::Card, v, tx)
                    })
                    .on_escape(move |s: &mut WindowState, _| {
                        esc.send(
                            s,
                            Gesture::Open {
                                open: false,
                                reason: OpenReason::Escape,
                            },
                        );
                    })
                    .build_overlay(k, layers);
            }
            Spec::Drawer { title, body, .. } => {
                let binding = t.clone();
                let cb = t.clone();
                let content = children(
                    s,
                    n,
                    e,
                    (e.drawer.config().panel_width(ww) - 32.).max(1.),
                    (hh - 96.).max(1.),
                    cx,
                    &mut nested,
                    false,
                );
                Drawer::new(&key, &e.drawer)
                    .edge(e.drawer.config().edge)
                    .width(330.)
                    .max_fraction(0.80)
                    .label(title.as_str())
                    .title(title.as_str())
                    .focus_return(&trigger)
                    .child(
                        text(body.clone())
                            .color(Color::srgb(s.theme.palette().ink))
                            .w_full(),
                    )
                    .child(content)
                    .outside_dismiss(true)
                    .close_button(true)
                    .bind(move |s: &mut WindowState| {
                        if binding.valid(s) {
                            if let Some(e) = s.advanced.panels.get_mut(&binding.name) {
                                return &mut e.drawer;
                            }
                        }
                        &mut s.advanced.panel_scratch.drawer
                    })
                    .on_close_tx(move |s: &mut WindowState, _| dismiss(s, &cb))
                    .build(k, cx, layers);
            }
            Spec::Sheet { title, body, .. } => {
                let binding = t.clone();
                let cb = t.clone();
                let height = SheetMetrics::new((ww, hh), cx.safe_area(), cx.keyboard_inset())
                    .layout(e.sheet.detent(), e.sheet.config())
                    .height;
                let content = children(
                    s,
                    n,
                    e,
                    (ww - 40.).max(1.),
                    (height - 96.).max(1.),
                    cx,
                    &mut nested,
                    false,
                );
                Sheet::new(&key, &e.sheet)
                    .desktop_presentation(SheetDesktopPresentation::Sheet)
                    .label(title.as_str())
                    .title(title.as_str())
                    .description(body.as_str())
                    .focus_return(&trigger)
                    .child(content)
                    .close_button(true)
                    .outside_dismiss(true)
                    .bind(move |s: &mut WindowState| {
                        if binding.valid(s) {
                            if let Some(e) = s.advanced.panels.get_mut(&binding.name) {
                                return &mut e.sheet;
                            }
                        }
                        &mut s.advanced.panel_scratch.sheet
                    })
                    .on_close_tx(move |s: &mut WindowState, _| dismiss(s, &cb))
                    .build(k, cx, layers);
            }
            _ => {}
        }
        layers.extend(nested);
    }
}
