// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Standalone retained Kit controls. The authored tree owns geometry, children and IDs.
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE, STALE};
use serde::{Deserialize, Deserializer, Serialize};
use serde_json::{json, Map, Value};
use std::collections::HashSet;
use std::sync::Arc;

const MAX_ITEMS: usize = 4096;
const MAX_LABEL: usize = 4096;
const MAX_BODY: usize = 65536;
fn fraction<'de, D: Deserializer<'de>>(d: D) -> Result<f32, D::Error> {
    let x = f64::deserialize(d)?;
    if !(0.0..=1.0).contains(&x) {
        return Err(serde::de::Error::custom(
            "progress must be a finite fraction in [0,1]",
        ));
    }
    Ok(x as f32)
}
fn yes() -> bool {
    true
}
fn one() -> u32 {
    1
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Tone {
    #[default]
    Neutral,
    Accent,
    Subtle,
    Warning,
    Danger,
    Success,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Orientation {
    #[default]
    Horizontal,
    Vertical,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum DrawerEdge {
    #[default]
    Left,
    Right,
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Choice {
    pub key: String,
    pub label: String,
    #[serde(default = "yes")]
    pub enabled: bool,
    #[serde(default = "yes")]
    pub visible: bool,
}
mod choice_array {
    use super::*;
    pub(super) fn serialize<S: serde::Serializer>(
        a: &Arc<Vec<Choice>>,
        s: S,
    ) -> Result<S::Ok, S::Error> {
        a.as_ref().serialize(s)
    }
    pub(super) fn deserialize<'de, D: Deserializer<'de>>(
        d: D,
    ) -> Result<Arc<Vec<Choice>>, D::Error> {
        Vec::<Choice>::deserialize(d).map(Arc::new)
    }
}
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Section {
    pub key: String,
    pub label: String,
    pub child: String,
    #[serde(default)]
    pub expanded: bool,
    #[serde(default = "yes")]
    pub enabled: bool,
    #[serde(default = "yes")]
    pub visible: bool,
}

#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(tag = "type", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Spec {
    Chart(crate::rich_controls::ChartSpec),
    CodeEditor(crate::rich_controls::EditorSpec),
    Markdown(crate::rich_controls::MarkdownSpec),
    Media(crate::rich_controls::MediaSpec),
    NodeGraph(crate::rich_controls::GraphSpec),
    Link {
        label: String,
        href: String,
    },
    Badge {
        label: String,
        #[serde(default)]
        tone: Tone,
    },
    Divider {
        #[serde(default)]
        orientation: Orientation,
    },
    Card {
        title: String,
        #[serde(default)]
        description: String,
        #[serde(default)]
        accent: Option<String>,
    },
    Accordion {
        label: String,
        #[serde(default)]
        multiple: bool,
        sections: Vec<Section>,
    },
    Segmented {
        label: String,
        #[serde(with = "choice_array")]
        options: Arc<Vec<Choice>>,
        #[serde(default)]
        selected: Option<String>,
    },
    Spinner {
        label: String,
        #[serde(default = "yes")]
        running: bool,
    },
    Loader {
        label: String,
        #[serde(default = "yes")]
        running: bool,
    },
    Skeleton {
        #[serde(default = "one")]
        lines: u32,
        #[serde(default)]
        circle: bool,
        #[serde(default = "yes")]
        running: bool,
    },
    ProgressCircle {
        label: String,
        #[serde(deserialize_with = "fraction")]
        value: f32,
    },
    DateRange {
        label: String,
        #[serde(default)]
        start: Option<String>,
        #[serde(default)]
        end: Option<String>,
        #[serde(default)]
        min: Option<String>,
        #[serde(default)]
        max: Option<String>,
    },
    Time {
        label: String,
        #[serde(default)]
        value: Option<String>,
        #[serde(default)]
        min: Option<String>,
        #[serde(default)]
        max: Option<String>,
    },
    DateTime {
        label: String,
        #[serde(default)]
        value: Option<String>,
        #[serde(default)]
        min: Option<String>,
        #[serde(default)]
        max: Option<String>,
    },
    HoverCard {
        label: String,
        title: String,
        #[serde(default)]
        body: String,
        #[serde(default)]
        open: bool,
    },
    Drawer {
        label: String,
        title: String,
        #[serde(default)]
        body: String,
        #[serde(default)]
        open: bool,
        #[serde(default)]
        edge: DrawerEdge,
    },
    Sheet {
        label: String,
        title: String,
        #[serde(default)]
        body: String,
        #[serde(default)]
        open: bool,
    },
}

#[derive(Clone, Debug)]
pub(crate) struct Control {
    pub spec: Arc<Spec>,
    pub revision: u64,
    /// Worker-local token for this control's physical eligibility, not displayed state.
    pub(crate) scope: u64,
    pub(crate) reachable: bool,
    // Index section children once per replacement. A tree walk does not scan every section per child.
    section_gates: Option<Arc<std::collections::HashMap<String, (bool, bool)>>>,
    choice_positions: Option<Arc<std::collections::HashMap<String, usize>>>,
}
impl<'de> Deserialize<'de> for Control {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let spec = Spec::deserialize(d)?;
        Ok(Self::new(spec, 1))
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
// The public SDK also recognizes reserved "outside"/"swipe". The pinned Kit
// does not distinguish those from a regular Drawer/Sheet dismissal.
pub(crate) enum OpenReason {
    Trigger,
    Hover,
    Focus,
    Escape,
    Close,
}
#[derive(Clone, Debug)]
pub(crate) enum Gesture {
    Rich(crate::rich_controls::Input),
    Press,
    Toggle {
        key: String,
        expanded: bool,
    },
    Select {
        key: String,
    },
    Range {
        start: Option<String>,
        end: Option<String>,
    },
    Value {
        value: Option<String>,
    },
    Open {
        open: bool,
        reason: OpenReason,
    },
}
pub(crate) fn checked(ok: bool) -> Result<(), Code> {
    if ok {
        Ok(())
    } else {
        Err(INVALID_SCHEMA)
    }
}
pub(crate) fn text(s: &str, limit: usize, required: bool, multiline: bool) -> Result<(), Code> {
    if s.len() > limit {
        return Err(OUT_OF_RANGE);
    }
    checked(
        (!required || !s.trim().is_empty())
            && !s.contains('\0')
            && (multiline || !s.contains(['\n', '\r', '\u{0085}', '\u{2028}', '\u{2029}'])),
    )
}
pub(crate) fn label(s: &str) -> Result<(), Code> {
    text(s, MAX_LABEL, true, false)
}
pub(crate) fn id(s: &str) -> Result<(), Code> {
    text(s, 512, true, false)
}
pub(crate) fn bounded(n: usize) -> Result<(), Code> {
    if n > MAX_ITEMS {
        Err(OUT_OF_RANGE)
    } else {
        Ok(())
    }
}
fn digits(s: &[u8]) -> Option<u32> {
    s.iter().try_fold(0u32, |v, c| {
        if c.is_ascii_digit() {
            Some(v * 10 + u32::from(c - b'0'))
        } else {
            None
        }
    })
}
/// Exact Gregorian civil date wire validation, shared by ordinary controls and Ribbon.
pub(crate) fn date(s: &str) -> bool {
    let b = s.as_bytes();
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return false;
    }
    let (Some(y), Some(m), Some(d)) = (digits(&b[..4]), digits(&b[5..7]), digits(&b[8..])) else {
        return false;
    };
    let last = match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) => 29,
        2 => 28,
        _ => 0,
    };
    y >= 1 && d >= 1 && d <= last
}
fn time(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 8
        && b[2] == b':'
        && b[5] == b':'
        && digits(&b[..2]).is_some_and(|v| v < 24)
        && digits(&b[3..5]).is_some_and(|v| v < 60)
        && digits(&b[6..]).is_some_and(|v| v < 60)
}
fn datetime(s: &str) -> bool {
    s.len() == 19 && s.split_once('T').is_some_and(|(d, t)| date(d) && time(t))
}
fn temporal(
    allowed: fn(&str) -> bool,
    min: &Option<String>,
    max: &Option<String>,
    values: &[&Option<String>],
) -> Result<(), Code> {
    checked(
        min.as_deref().is_none_or(allowed)
            && max.as_deref().is_none_or(allowed)
            && min
                .as_deref()
                .zip(max.as_deref())
                .is_none_or(|(a, b)| a <= b)
            && values.iter().all(|v| {
                v.as_deref().is_none_or(|v| {
                    allowed(v)
                        && min.as_deref().is_none_or(|m| m <= v)
                        && max.as_deref().is_none_or(|m| v <= m)
                })
            }),
    )
}

impl Spec {
    pub(crate) fn kind(&self) -> &'static str {
        match self {
            Self::Chart(_) => "chart",
            Self::CodeEditor(_) => "code_editor",
            Self::Markdown(_) => "markdown",
            Self::Media(_) => "media",
            Self::NodeGraph(_) => "node_graph",
            Self::Link { .. } => "link",
            Self::Badge { .. } => "badge",
            Self::Divider { .. } => "divider",
            Self::Card { .. } => "card",
            Self::Accordion { .. } => "accordion",
            Self::Segmented { .. } => "segmented",
            Self::Spinner { .. } => "spinner",
            Self::Loader { .. } => "loader",
            Self::Skeleton { .. } => "skeleton",
            Self::ProgressCircle { .. } => "progress_circle",
            Self::DateRange { .. } => "date_range",
            Self::Time { .. } => "time",
            Self::DateTime { .. } => "date_time",
            Self::HoverCard { .. } => "hover_card",
            Self::Drawer { .. } => "drawer",
            Self::Sheet { .. } => "sheet",
        }
    }
    pub(crate) fn open(&self) -> Option<bool> {
        match self {
            Self::HoverCard { open, .. } | Self::Drawer { open, .. } | Self::Sheet { open, .. } => {
                Some(*open)
            }
            _ => None,
        }
    }
    pub(crate) fn modal(&self) -> bool {
        matches!(self, Self::Sheet { .. } | Self::Drawer { .. })
    }
    fn close(&mut self) {
        if let Self::HoverCard { open, .. } | Self::Drawer { open, .. } | Self::Sheet { open, .. } =
            self
        {
            *open = false;
        }
    }
    fn validate(&self, children: &[UiNode]) -> Result<(), Code> {
        use Spec::*;
        if !matches!(
            self,
            Card { .. } | Accordion { .. } | HoverCard { .. } | Drawer { .. } | Sheet { .. }
        ) && !children.is_empty()
        {
            return Err(INVALID_SCHEMA);
        }
        if matches!(self, HoverCard { .. }) && !children.iter().all(validate_hover_content) {
            return Err(INVALID_SCHEMA);
        }
        match self {
            Chart(_) | CodeEditor(_) | Markdown(_) | Media(_) | NodeGraph(_) => {
                crate::rich_controls::validate(self)
            }
            Link { label: l, href } => {
                label(l)?;
                text(href, MAX_LABEL, true, false)
            }
            Badge { label: l, .. } | Spinner { label: l, .. } | Loader { label: l, .. } => label(l),
            Divider { .. } => Ok(()),
            Card {
                title,
                description,
                accent,
            } => {
                label(title)?;
                text(description, MAX_BODY, false, true)?;
                checked(accent.as_deref().is_none_or(|s| {
                    s.len() == 7
                        && s.starts_with('#')
                        && s.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
                }))
            }
            Accordion {
                label: l,
                multiple,
                sections,
            } => {
                label(l)?;
                bounded(sections.len())?;
                checked(sections.len() == children.len())?;
                let mut keys = HashSet::new();
                let mut names: HashSet<_> = children.iter().map(|n| n.name.as_str()).collect();
                let mut expanded = 0;
                for s in sections {
                    id(&s.key)?;
                    label(&s.label)?;
                    id(&s.child)?;
                    checked(
                        keys.insert(&s.key)
                            && names.remove(s.child.as_str())
                            && (!s.expanded || s.visible),
                    )?;
                    expanded += usize::from(s.expanded);
                }
                checked(*multiple || expanded <= 1)
            }
            Segmented {
                label: l,
                options,
                selected,
            } => {
                label(l)?;
                bounded(options.len())?;
                let mut keys = HashSet::new();
                for o in options.iter() {
                    id(&o.key)?;
                    label(&o.label)?;
                    checked(keys.insert(&o.key))?;
                }
                checked(selected.as_ref().is_none_or(|s| {
                    options
                        .iter()
                        .any(|o| o.enabled && o.visible && o.key == *s)
                }))
            }
            Skeleton { lines, circle, .. } => {
                bounded(*lines as usize)?;
                checked(*lines >= 1 && (!circle || *lines == 1))
            }
            ProgressCircle { label: l, value } => {
                label(l)?;
                checked(value.is_finite() && (0.0..=1.0).contains(value))
            }
            DateRange {
                label: l,
                start,
                end,
                min,
                max,
            } => {
                label(l)?;
                checked(start.is_some() == end.is_some() && start <= end)?;
                temporal(date, min, max, &[start, end])
            }
            Time {
                label: l,
                value,
                min,
                max,
            } => {
                label(l)?;
                temporal(time, min, max, &[value])
            }
            DateTime {
                label: l,
                value,
                min,
                max,
            } => {
                label(l)?;
                temporal(datetime, min, max, &[value])
            }
            HoverCard {
                label: l,
                title,
                body,
                ..
            }
            | Drawer {
                label: l,
                title,
                body,
                ..
            }
            | Sheet {
                label: l,
                title,
                body,
                ..
            } => {
                label(l)?;
                label(title)?;
                text(body, MAX_BODY, false, true)
            }
        }
    }
}

impl Control {
    fn new(spec: Spec, revision: u64) -> Self {
        let section_gates = match &spec {
            Spec::Accordion { sections, .. }
                if sections.len() <= MAX_ITEMS && sections.iter().all(|s| s.child.len() <= 512) =>
            {
                Some(Arc::new(
                    sections
                        .iter()
                        .map(|s| (s.child.clone(), (s.visible && s.expanded, s.enabled)))
                        .collect(),
                ))
            }
            _ => None,
        };
        let choice_positions = match &spec {
            Spec::Segmented { options, .. }
                if options.len() <= MAX_ITEMS && options.iter().all(|s| s.key.len() <= 512) =>
            {
                Some(Arc::new(
                    options
                        .iter()
                        .enumerate()
                        .map(|(i, o)| (o.key.clone(), i))
                        .collect(),
                ))
            }
            _ => None,
        };
        Self {
            spec: Arc::new(spec),
            revision,
            scope: 0,
            reachable: true,
            section_gates,
            choice_positions,
        }
    }
    pub(crate) fn validate(&self, children: &[UiNode]) -> Result<(), Code> {
        crate::rich_controls::validate_authored(&self.spec)?;
        self.spec.validate(children)
    }
    pub(crate) fn allows_child(&self, name: &str, interactive: bool) -> bool {
        if self.spec.open() == Some(false) {
            return false;
        }
        if let Some(gates) = &self.section_gates {
            return gates
                .get(name)
                .is_some_and(|(open, enabled)| *open && (!interactive || *enabled));
        }
        true
    }
    pub(crate) fn close_quietly(&mut self) {
        if self.spec.open() == Some(true) {
            Arc::make_mut(&mut self.spec).close();
            self.revision = self.revision.saturating_add(1);
        }
    }
    pub(crate) fn pause_media_quietly(&mut self) {
        if matches!(self.spec.as_ref(),Spec::Media(m) if m.transport==crate::rich_controls::Transport::Playing)
        {
            if let Spec::Media(m) = Arc::make_mut(&mut self.spec) {
                m.quiet_pause();
            }
            self.revision = self.revision.saturating_add(1);
        }
    }
    pub(crate) fn successor(&self, spec: Spec) -> Result<Option<Self>, Code> {
        if self.spec.as_ref() == &spec {
            return Ok(None);
        }
        let next = self
            .revision
            .checked_add(1)
            .filter(|n| *n < u64::MAX)
            .ok_or(OUT_OF_RANGE)?;
        let mut out = Self::new(spec, next);
        out.scope = self.scope;
        out.reachable = self.reachable;
        Ok(Some(out))
    }
    pub(crate) fn patch(
        &self,
        set: Map<String, Value>,
        children: &[UiNode],
    ) -> Result<Option<Self>, Code> {
        if set.contains_key("type") {
            return Err(INVALID_SCHEMA);
        }
        if set.is_empty() {
            return Ok(None);
        }
        if crate::rich_controls::is_rich(self.spec.as_ref()) {
            return crate::rich_controls::patch(self, set, children);
        }
        let mut value = serde_json::to_value(self.spec.as_ref()).map_err(|_| crate::HOST_ERROR)?;
        let base = value.as_object_mut().ok_or(crate::HOST_ERROR)?;
        for (k, v) in set {
            if !base.contains_key(&k) {
                return Err(INVALID_SCHEMA);
            }
            base.insert(k, v);
        }
        let spec: Spec = serde_json::from_value(value).map_err(|_| INVALID_SCHEMA)?;
        spec.validate(children)?;
        self.successor(spec)
    }
    pub(crate) fn gesture(
        &self,
        g: Gesture,
        children: &[UiNode],
    ) -> Result<Option<(Option<Control>, &'static str, Value)>, Code> {
        use Gesture::*;
        if let Rich(input) = g {
            return crate::rich_controls::gesture(self, input, children);
        }
        let s = self.spec.as_ref();
        if let (Press, Spec::Link { href, .. }) = (&g, s) {
            return Ok(Some((
                None,
                "control_action",
                json!({"action":"activate","href":href}),
            )));
        }
        // An arrow press changes only one key. Do not copy/revalidate the entire
        // already validated list (or allocate thousands of new label strings).
        if let (
            Select { key },
            Spec::Segmented {
                selected, options, ..
            },
        ) = (&g, s)
        {
            self.choice_positions
                .as_ref()
                .and_then(|m| m.get(key))
                .and_then(|&i| options.get(i))
                .filter(|v| v.enabled && v.visible)
                .ok_or(STALE)?;
            if selected.as_ref() == Some(key) {
                return Ok(None);
            }
            let mut next = self.clone();
            next.revision = next
                .revision
                .checked_add(1)
                .filter(|n| *n < u64::MAX)
                .ok_or(OUT_OF_RANGE)?;
            let Spec::Segmented { selected, .. } = Arc::make_mut(&mut next.spec) else {
                unreachable!()
            };
            *selected = Some(key.clone());
            return Ok(Some((
                Some(next),
                "control_change",
                json!({"action":"select","key":key}),
            )));
        }
        let mut new = s.clone();
        let data = match (g, &mut new) {
            (
                Toggle { key, expanded },
                Spec::Accordion {
                    sections, multiple, ..
                },
            ) => {
                let i = sections
                    .iter()
                    .position(|v| v.key == key && v.enabled && v.visible)
                    .ok_or(STALE)?;
                if expanded && !*multiple {
                    for s in sections.iter_mut() {
                        s.expanded = false
                    }
                }
                sections[i].expanded = expanded;
                json!({"action":"toggle","key":key,"expanded":expanded})
            }
            (
                Range { mut start, mut end },
                Spec::DateRange {
                    start: a, end: b, ..
                },
            ) => {
                if start.is_some() && end.is_some() && start > end {
                    std::mem::swap(&mut start, &mut end)
                }
                *a = start;
                *b = end;
                json!({"action":"commit","start":a,"end":b})
            }
            (Value { value: v }, Spec::Time { value, .. } | Spec::DateTime { value, .. }) => {
                *value = v;
                json!({"action":"commit","value":value})
            }
            (
                Open { open: v, reason },
                Spec::HoverCard { open, .. } | Spec::Drawer { open, .. } | Spec::Sheet { open, .. },
            ) => {
                *open = v;
                json!({"action":if v{"open"}else{"close"},"open":v,"reason":reason})
            }
            _ => return Err(crate::UNKNOWN_CONTROL),
        };
        new.validate(children)?;
        Ok(self
            .successor(new)?
            .map(|next| (Some(next), "control_change", data)))
    }
}

pub(crate) fn validate_hover_content(n: &UiNode) -> bool {
    (matches!(
        n.kind.as_str(),
        "layout" | "label" | "rect" | "image" | "svg" | "progress" | "scroll"
    ) || n.kind == "widget"
        && n.widget.as_ref().is_some_and(|w| {
            matches!(
                w.spec.as_ref(),
                Spec::Badge { .. }
                    | Spec::Divider { .. }
                    | Spec::Card { .. }
                    | Spec::Spinner { .. }
                    | Spec::Loader { .. }
                    | Spec::Skeleton { .. }
                    | Spec::ProgressCircle { .. }
            )
        }))
        && !n.track_pointer
        && n.drag_group.is_none()
        && n.drop_group.is_none()
        && n.overlay.is_none()
        && n.event_graphics
            .as_ref()
            .is_none_or(|e| !e.file_drop && e.shortcuts.is_empty())
        && n.children.iter().all(validate_hover_content)
}

/// Validate only declarative initial state. Later transitions use the same mounted-branch
/// rule in the FIFO; a hidden modal is never silently resurrected by a tab change.
pub(crate) fn validate_scene(root: &UiNode) -> Result<(), Code> {
    fn walk(
        n: &UiNode,
        mounted: bool,
        in_modal: bool,
        modal: &mut bool,
        outer_hover: &mut bool,
    ) -> Result<(), Code> {
        if !n.has_widgets {
            return Ok(());
        }
        let active = mounted && n.visible && n.enabled;
        let mut inside = in_modal;
        if let Some(w) = &n.widget {
            if w.spec.open() == Some(true) {
                checked(active)?;
                if w.spec.modal() {
                    checked(!*modal)?;
                    *modal = true;
                    inside = true;
                } else if !inside {
                    *outer_hover = true;
                }
            }
        }
        let r = n.interactive_range();
        for (i, c) in n.children.iter().enumerate() {
            walk(
                c,
                active && r.contains(&i) && n.permits_child(i, true),
                inside,
                modal,
                outer_hover,
            )?
        }
        Ok(())
    }
    let (mut modal, mut outer_hover) = (false, false);
    walk(root, true, false, &mut modal, &mut outer_hover)?;
    checked(!modal || !outer_hover)
}
