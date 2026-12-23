// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Adapters for the pinned Rune Kit feedback, display and selection controls.
//! The Kit owns focus, keys and painting. Only an explicit user gesture enters
//! the owner FIFO; displaying or synchronizing state never synthesizes one.
use super::{advanced, geometry::Placed, ribbon, view::node_key, WindowState};
use crate::controls::{Choice, Gesture, Orientation, Section, Spec, Tone};
use crate::host::ViewStamp;
use rune::{el, El, Tx};
use rune_kit_core::{
    Accordion, AccordionItem, Badge, BadgeVariant, Card, Divider, Link, Loader, ProgressCircle,
    SegmentedControl, Skeleton, Spinner, State,
};
use std::sync::Arc;

type ChildView = fn(&WindowState, Placed<'_>, bool, &mut Vec<El>) -> Option<El>;

/// The captured widget token is tied to this logical control, not a row number.
/// A preceding edit may synchronously replace it, its ancestry or its modal scope.
#[derive(Clone)]
pub(super) struct Address {
    stamp: ViewStamp,
    name: String,
    revision: u64,
}

impl Address {
    #[cfg(test)]
    pub(super) fn for_test(rt: &rune::Runtime<WindowState>, name: &str) -> Self {
        let s = &rt.state;
        let n = s
            .snapshot
            .tree
            .children
            .iter()
            .find(|n| n.name == name)
            .unwrap();
        Self {
            stamp: s.snapshot.stamp,
            name: name.to_owned(),
            revision: n.widget.as_ref().unwrap().revision,
        }
    }

    pub(super) fn send(&self, s: &mut WindowState, action: Gesture) {
        let current = |s: &WindowState| advanced::current(s, self.stamp, &self.name, self.revision);
        if !current(s) {
            return;
        }
        s.flush_edits();
        if current(s) {
            let _ = s
                .client
                .control_gesture(self.stamp, &self.name, self.revision, action);
        }
        s.refresh();
    }

    fn item_key(&self, id: &str) -> String {
        // Never feed user-supplied slashes to Rune's hierarchical focus paths.
        format!(
            "{}-{}",
            node_key(self.stamp, &self.name),
            node_key(self.stamp, id)
        )
    }
}

/// The pinned Kit builds each Skeleton bar with its own wall-clock opacity
/// cycle. Scaling a multi-line parent to zero freezes pixels, but that cycle
/// still rearms the shared ambient deadline. Detach just those leaf tracks
/// while paused; keep the exact Kit geometry, colors, alpha and a11y tree.
/// Active bars use its unmodified renderer. No timer or hidden companion tree.
fn pause_skeleton(e: &mut El) {
    if e.children.is_empty() {
        if let Some(extra) = e.cold_mut().rare.get_mut_if_some() {
            extra.looping = None;
        }
    } else {
        for child in &mut e.children {
            pause_skeleton(child);
        }
    }
}

fn badge_variant(v: &Tone) -> BadgeVariant {
    match v {
        Tone::Accent => BadgeVariant::Accent,
        Tone::Warning => BadgeVariant::Warning,
        Tone::Danger => BadgeVariant::Danger,
        Tone::Success => BadgeVariant::Success,
        Tone::Subtle => BadgeVariant::Subtle,
        Tone::Neutral => BadgeVariant::Neutral,
    }
}

fn motion(s: &WindowState, id: &str, enabled: bool, running: bool) -> bool {
    running
        && s.ribbon_ui.file_mount.is_none()
        && !ribbon::blocked_by_app_overlay(&s.snapshot)
        // Informational hover content is noninteractive, not necessarily
        // disabled. A genuinely visible, enabled passive indicator may animate.
        && ((enabled && advanced::permits(s, id))
            || (!enabled && advanced::passive_feedback_enabled(s, id)))
}

fn segment(
    s: &WindowState,
    a: &Address,
    dims: (f32, f32),
    enabled: bool,
    name: &str,
    choices: &Arc<Vec<Choice>>,
    selected: Option<&str>,
) -> El {
    let (w, h) = dims;
    // Keep only visible source indices. The gesture can share the validated
    // immutable catalog across rebuilds instead of copying every choice ID.
    let items: Vec<usize> = choices
        .iter()
        .enumerate()
        .filter_map(|(i, o)| o.visible.then_some(i))
        .collect();
    let labels: Vec<&str> = items.iter().map(|&i| choices[i].label.as_str()).collect();
    let selected = items
        .iter()
        .position(|&i| Some(choices[i].key.as_str()) == selected);
    let kit = s.theme.kit();
    let mut group = SegmentedControl::new(&labels, selected).label(name);
    // Share space when possible; use the Kit's own native scrolling track
    // instead of squeezing long labels into indistinguishable slivers.
    let height = h.min(44.0);
    group = group.segment_size(1.0, height).width(Some(w));
    if !group.labels_fit(kit) {
        group = group.fit().scrolls(true);
    }
    for (i, &source) in items.iter().enumerate() {
        let option = &choices[source];
        group = group.segment_key(i, a.item_key(&option.key));
        // A disabled ancestor already dims and inerts the entire frame; only a
        // locally disabled option in an otherwise active group needs an extra tint.
        if enabled && !option.enabled {
            group = group.segment_state(i, State::Disabled);
        }
    }
    if enabled {
        let a = a.clone();
        let catalog = Arc::clone(choices);
        group = group.on_pick(move |s: &mut WindowState, i, _| {
            if let Some(&source) = items.get(i) {
                a.send(
                    s,
                    Gesture::Select {
                        key: catalog[source].key.clone(),
                    },
                );
            }
        });
    }
    group.build(kit).max_w(w)
}

fn accordion(
    s: &WindowState,
    a: &Address,
    p: Placed<'_>,
    dims: (f32, f32),
    enabled: bool,
    name: &str,
    sections: &[Section],
    layers: &mut Vec<El>,
    child_view: ChildView,
) -> El {
    let (w, h) = dims;
    let kit = s.theme.kit();
    let mut body = Accordion::new().width(w);
    // Stable member IDs are independent of the order the owner uses to present
    // sections. Do not mount hidden content, including its motion and portals.
    let children = p
        .children()
        .map(|child| (child.model.name.as_str(), child))
        .collect::<std::collections::HashMap<_, _>>();
    for section in sections.iter().filter(|sec| sec.visible) {
        let en = enabled && section.enabled;
        let mut item = AccordionItem::new(&section.label)
            .key(a.item_key(&section.key))
            .expanded(section.expanded);
        if en {
            let address = a.clone();
            let key = section.key.clone();
            let expanded = !section.expanded;
            item = item.on_toggle_tx(move |s: &mut WindowState, _| {
                address.send(
                    s,
                    Gesture::Toggle {
                        key: key.clone(),
                        expanded,
                    },
                );
            });
        } else {
            item = item.state(State::Disabled);
        }
        if section.expanded {
            if let Some(&child) = children.get(section.child.as_str()) {
                if let Some(content) = child_view(s, child, en, layers) {
                    let extent = (child.rect.y + child.rect.h).max(0.0);
                    let mut region = el().w_full().h(extent).clip_rounded(0.0).child(content);
                    if !en {
                        region = region.disabled(true).inert();
                        if enabled {
                            region = region.opacity(0.55);
                        }
                    }
                    item = item.child(region);
                }
            }
        }
        body = body.item(item);
    }
    // Keep the native accordion's roving heading keys while the viewport owns
    // wheel, keyboard reveal and overflow thumb; scrollbar only when needed.
    let viewport = el()
        .size(w, h)
        .scroll(rune::ScrollSpec::default())
        .clip_rounded(0.0)
        .child(body.build(kit).label(name));
    super::view::scroll_chrome(viewport, Some("y"), kit, enabled)
}

pub(super) fn control(
    s: &WindowState,
    p: Placed<'_>,
    frame: El,
    enabled: bool,
    layers: &mut Vec<El>,
    child_view: ChildView,
) -> El {
    let n = p.model;
    let Some(widget) = &n.widget else {
        return frame;
    };
    let (w, h) = p.rect.size();
    let kit = s.theme.kit();
    let palette = s.theme.palette();
    let address = Address {
        stamp: s.snapshot.stamp,
        name: n.name.clone(),
        revision: widget.revision,
    };
    let fg = |color| palette.authored(n.text_color.as_deref(), color);
    let mut frame = frame
        .clip_rounded(n.radius.unwrap_or(0.0))
        .disabled(!enabled);
    let child = match widget.spec.as_ref() {
        Spec::Link { label, href } => {
            // Never install a URL launcher. href is data for the owner event.
            let mut link = Link::new(label).truncate().help(href);
            if n.text_color.is_some() {
                link = link.color(fg(kit.c.text_base));
            }
            if let Some(size) = n.font_size {
                link = link.font(crate::fonts::style(n, size));
            }
            if enabled {
                link = link.on_press(move |s: &mut WindowState, _tx: &mut Tx| {
                    address.send(s, Gesture::Press)
                });
            } else {
                link = link.state(State::Disabled);
            }
            link.build(kit).layer_opacity(1.0).max_w(w).h(h)
        }
        Spec::Badge { label, tone } => {
            let mut badge = Badge::new(label)
                .variant(badge_variant(tone))
                .role(Some("status"))
                .a11y_label(label)
                .truncate();
            if n.font_size.is_some() {
                badge = badge.font(crate::fonts::style(n, n.font_size.unwrap_or(14.0)));
            }
            if n.text_color.is_some() {
                badge = badge.color(fg(kit.c.text_base));
            }
            badge.build(kit).max_w(w)
        }
        Spec::Divider { orientation } => {
            let bar = match orientation {
                Orientation::Horizontal => Divider::horizontal(),
                Orientation::Vertical => Divider::vertical(),
            };
            let bar = bar.build(kit);
            if n.text_color.is_some() {
                bar.fill(fg(kit.c.border_base))
            } else {
                bar
            }
        }
        Spec::Card {
            title,
            description,
            accent,
        } => {
            let mut card = Card::new();
            if accent.is_some() {
                card = card.accent(palette.authored(accent.as_deref(), kit.c.icon_base));
            }
            // The Kit title-with-no-icon adds a decorative dash. Our descriptor
            // has no icon, so use the Kit body's supported slot for actual text.
            let mut copy = rune::col().w_full().gap(6.0);
            if !title.is_empty() {
                copy = copy.child(
                    rune::text(title.clone())
                        .role("heading")
                        .level(3)
                        .font(kit.ty.body_medium)
                        .color(fg(kit.c.text_base))
                        .truncate(),
                );
            }
            if !description.is_empty() {
                copy = copy.child(
                    rune::text(description.clone())
                        .font(kit.ty.body)
                        .color(fg(kit.c.text_muted))
                        .wrap()
                        .w_full(),
                );
            }
            if !title.is_empty() || !description.is_empty() {
                card = card.child(copy);
            }
            // FMX child coordinate origins are the card's authored bounds, not
            // an extra Kit padding/heading offset. Keep them inside its group.
            let mut card =
                card.build(kit)
                    .size(w, h)
                    .label(if title.is_empty() { &n.name } else { title });
            for child in p.children() {
                if let Some(child) = child_view(s, child, enabled, layers) {
                    card = card.child(child);
                }
            }
            card
        }
        Spec::Accordion {
            label, sections, ..
        } => accordion(
            s,
            &address,
            p,
            (w, h),
            enabled,
            label,
            sections,
            layers,
            child_view,
        ),
        Spec::Segmented {
            label,
            options,
            selected,
        } => {
            frame = frame.center_y();
            segment(
                s,
                &address,
                (w, h),
                enabled,
                label,
                options,
                selected.as_deref(),
            )
        }
        Spec::Spinner { label, running } => {
            frame = frame.center();
            let active = motion(s, &n.name, enabled, *running);
            let e = Spinner::new()
                .size(w.min(h))
                .color(fg(kit.c.std_text))
                .essential(false)
                .build(kit)
                .label(label);
            if active {
                e
            } else {
                e.time_scale(0.0)
            }
        }
        Spec::Loader { label, running } => {
            frame = frame.center();
            let active = motion(s, &n.name, enabled, *running);
            Loader::new()
                .size(w.min(h))
                .color(fg(kit.c.icon_muted))
                .essential(false)
                .paused(!active)
                .build(kit)
                .label(label)
        }
        Spec::Skeleton {
            lines,
            circle,
            running,
        } => {
            let active = motion(s, &n.name, enabled, *running);
            let lines = (*lines).max(1) as usize;
            // Each Kit skeleton line has an 8-DIP interline gap. Keep the
            // author's requested number; an undersized container clips excess.
            let mut shape = if *circle {
                Skeleton::new().circle(w.min(h))
            } else {
                let line_h = ((h - 8.0 * (lines.saturating_sub(1) as f32)) / lines as f32).max(1.0);
                Skeleton::new().size(w, line_h).lines(lines)
            };
            if n.text_color.is_some() {
                shape = shape.color(fg(kit.c.text_muted));
            }
            let mut e = shape.build(kit);
            if !active {
                pause_skeleton(&mut e);
            }
            e
        }
        Spec::ProgressCircle { label, value } => {
            frame = frame.center();
            ProgressCircle::new(*value)
                .size(w.min(h))
                .color(fg(kit.c.std_text))
                .label(label)
                .build(kit)
        }
        _ => return frame,
    };
    let frame = frame.child(child);
    if enabled {
        frame
    } else {
        frame.inert()
    }
}
