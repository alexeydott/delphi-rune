// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Controlled data for optional Rune Kit surfaces. No document text, link or media source is executed.
use crate::controls::{bounded, checked, id, label, text, Control, Spec};
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE, STALE};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::HashSet;
use std::sync::Arc;
#[path = "rich_graph.rs"]
mod graph;
#[path = "rich_media.rs"]
mod media;
#[path = "rich_receipt.rs"]
mod receipt;
pub(crate) use graph::{GraphEdge, GraphMove, GraphSpec};
pub(crate) use media::{MediaSource, MediaSpec, MediaStatus, Transport};
pub(crate) use receipt::fits as receipt_fits;
pub(crate) const TEXT_BYTES: usize = 1024 * 1024;
const MAX_CHART_VALUES: usize = 262_144;
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum ChartKind {
    #[default]
    Line,
    Bar,
}
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ChartCategory {
    pub key: String,
    pub label: String,
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ChartSeries {
    pub key: String,
    pub label: String,
    pub values: Vec<f32>,
    #[serde(default)]
    pub color: Option<String>,
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ChartSpec {
    pub label: String,
    #[serde(default)]
    pub selected_key: Option<String>,
    #[serde(default)]
    pub chart_kind: ChartKind,
    #[serde(default)]
    pub horizontal: bool,
    #[serde(default)]
    pub categories: Arc<Vec<ChartCategory>>,
    #[serde(default)]
    pub series: Arc<Vec<ChartSeries>>,
}
impl ChartSpec {
    fn validate(&self) -> Result<(), Code> {
        label(&self.label)?;
        bounded(self.categories.len())?;
        bounded(self.series.len())?;
        checked(
            (self.chart_kind == ChartKind::Bar || !self.horizontal)
                && (self.chart_kind != ChartKind::Bar
                    || (self.series.len() <= 1
                        && (self.categories.is_empty() || self.series.len() == 1))),
        )?;
        let n = self
            .categories
            .len()
            .checked_mul(self.series.len())
            .ok_or(OUT_OF_RANGE)?;
        if n > MAX_CHART_VALUES {
            return Err(OUT_OF_RANGE);
        }
        let mut keys = HashSet::with_capacity(self.categories.len());
        for v in self.categories.iter() {
            id(&v.key)?;
            label(&v.label)?;
            checked(keys.insert(&v.key))?;
        }
        checked(self.selected_key.as_ref().is_none_or(|k| keys.contains(k)))?;
        let mut sk = HashSet::with_capacity(self.series.len());
        for v in self.series.iter() {
            id(&v.key)?;
            label(&v.label)?;
            checked(
                sk.insert(&v.key)
                    && v.values.len() == self.categories.len()
                    && v.values.iter().all(|n| n.is_finite())
                    && v.color.as_deref().is_none_or(|c| {
                        c.len() == 7
                            && c.as_bytes()[0] == b'#'
                            && c.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
                    }),
            )?;
        }
        Ok(())
    }
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Selection {
    pub anchor: u32,
    pub focus: u32,
}
fn plain() -> String {
    "plain".into()
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct EditorSpec {
    pub label: String,
    #[serde(default)]
    pub selection: Selection,
    #[serde(default)]
    pub text: Arc<str>,
    #[serde(default = "plain")]
    pub language: String,
    #[serde(default)]
    pub read_only: bool,
    #[serde(default)]
    pub wrap: bool,
}
/// Return the boundary's UTF-8 byte position, never splitting a Unicode scalar.
pub(crate) fn utf16_to_byte(s: &str, offset: u32) -> Option<usize> {
    let mut at = 0usize;
    for (i, c) in s.char_indices() {
        if at == offset as usize {
            return Some(i);
        };
        at += c.len_utf16();
        if at > offset as usize {
            return None;
        }
    }
    (at == offset as usize).then_some(s.len())
}
pub(crate) fn byte_to_utf16(s: &str, i: usize) -> Option<u32> {
    s.get(..i)?.encode_utf16().count().try_into().ok()
}
impl Selection {
    pub(crate) fn valid(self, s: &str) -> bool {
        utf16_to_byte(s, self.anchor).is_some()
            && (self.anchor == self.focus || utf16_to_byte(s, self.focus).is_some())
    }
}
impl EditorSpec {
    fn validate(&self) -> Result<(), Code> {
        label(&self.label)?;
        id(&self.language)?;
        text(&self.text, TEXT_BYTES, false, true)?;
        checked(self.selection.valid(&self.text))
    }
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct MarkdownSpec {
    pub label: String,
    #[serde(default)]
    pub source: Arc<str>,
}
/// Native links send inert owner data only. Remote resources are never resolved by the bridge.
pub(crate) fn allowed_markdown_link(uri: &str) -> bool {
    if uri.is_empty()
        || uri.len() > 4096
        || uri.chars().any(|c| {
            c.is_control() || c.is_whitespace() || matches!(c, '\\' | '<' | '>' | '"' | '\'')
        })
    {
        return false;
    }
    let Some((scheme, body)) = uri.split_once(':') else {
        return false;
    };
    if body.is_empty() {
        return false;
    }
    let bytes = uri.as_bytes();
    for (i, b) in bytes.iter().enumerate() {
        if *b == b'%' {
            let Some(pair) = bytes.get(i + 1..i + 3) else {
                return false;
            };
            if !pair.iter().all(u8::is_ascii_hexdigit) {
                return false;
            }
            let val = u8::from_str_radix(std::str::from_utf8(pair).unwrap_or(""), 16).unwrap_or(0);
            if val < 32 || val == 127 || val == b'\\' {
                return false;
            }
        }
    }
    if scheme.eq_ignore_ascii_case("https") {
        let Some(h) = body
            .strip_prefix("//")
            .and_then(|b| b.split(['/', '?', '#']).next())
        else {
            return false;
        };
        if h.is_empty() || h.contains('@') || !h.is_ascii() {
            return false;
        }
        if h.starts_with('[') {
            let Some((addr, rest)) = h[1..].split_once(']') else {
                return false;
            };
            return addr.parse::<std::net::Ipv6Addr>().is_ok()
                && (rest.is_empty()
                    || rest.strip_prefix(':').is_some_and(|p| {
                        p.parse::<u16>().is_ok() && p.bytes().all(|c| c.is_ascii_digit())
                    }));
        }
        let (host, port) = h.split_once(':').map_or((h, None), |(a, b)| (a, Some(b)));
        let host = host.strip_suffix('.').unwrap_or(host);
        !host.is_empty()
            && host.len() <= 253
            && host.split('.').all(|label| {
                !label.is_empty()
                    && label.len() <= 63
                    && !label.starts_with('-')
                    && !label.ends_with('-')
                    && label
                        .bytes()
                        .all(|c| c.is_ascii_alphanumeric() || c == b'-')
            })
            && port.is_none_or(|p| {
                !p.is_empty() && p.bytes().all(|c| c.is_ascii_digit()) && p.parse::<u16>().is_ok()
            })
    } else if scheme.eq_ignore_ascii_case("mailto") {
        let addr = body.split('?').next().unwrap_or("");
        addr.split_once('@').is_some_and(|(a, b)| {
            !a.is_empty() && !b.is_empty() && !b.contains('@') && !addr.contains(['/', '#', ':'])
        })
    } else {
        scheme.eq_ignore_ascii_case("app")
            && !body.starts_with('/')
            && !body.starts_with('#')
            && !body.starts_with('?')
    }
}
pub(crate) fn is_rich(s: &Spec) -> bool {
    matches!(
        s,
        Spec::Chart(_)
            | Spec::CodeEditor(_)
            | Spec::Markdown(_)
            | Spec::Media(_)
            | Spec::NodeGraph(_)
    )
}
pub(crate) fn validate(s: &Spec) -> Result<(), Code> {
    match s {
        Spec::Chart(x) => x.validate(),
        Spec::CodeEditor(x) => x.validate(),
        Spec::Markdown(x) => {
            label(&x.label)?;
            text(&x.source, TEXT_BYTES, false, true)
        }
        Spec::NodeGraph(x) => x.validate(),
        Spec::Media(x) => x.validate(),
        _ => Err(INVALID_SCHEMA),
    }
}
pub(crate) fn validate_authored(s: &Spec) -> Result<(), Code> {
    if let Spec::Media(x) = s {
        x.authored()?
    }
    Ok(())
}
#[derive(Clone, Debug)]
pub(crate) enum Input {
    ChartSelect {
        key: String,
    },
    EditorCommit {
        text: String,
        selection: Selection,
    },
    MarkdownLink {
        href: String,
    },
    GraphViewport {
        pan_x: f32,
        pan_y: f32,
        zoom: f32,
    },
    GraphSelect {
        nodes: Vec<String>,
        edges: Vec<String>,
    },
    GraphMove {
        moves: Vec<GraphMove>,
    },
    GraphConnect {
        edge: GraphEdge,
    },
    GraphDelete {
        nodes: Vec<String>,
        edges: Vec<String>,
    },
    MediaTransport {
        transport: Transport,
        position_ms: u64,
    },
    MediaSeek {
        position_ms: u64,
    },
    MediaObserved {
        status: MediaStatus,
        duration_ms: Option<u64>,
        position_ms: u64,
        error: Option<String>,
    },
}
pub(super) fn take<T: serde::de::DeserializeOwned>(
    set: &mut Map<String, Value>,
    field: &str,
    out: &mut T,
) -> Result<bool, Code> {
    let Some(raw) = set.remove(field) else {
        return Ok(false);
    };
    *out = serde_json::from_value(raw).map_err(|_| INVALID_SCHEMA)?;
    Ok(true)
}
pub(super) fn rest(set: &Map<String, Value>) -> Result<(), Code> {
    checked(set.is_empty())
}
pub(crate) fn patch(
    c: &Control,
    mut set: Map<String, Value>,
    children: &[UiNode],
) -> Result<Option<Control>, Code> {
    checked(children.is_empty())?;
    let mut next = (*c.spec).clone();
    match &mut next {
        Spec::Chart(x) => {
            take(&mut set, "label", &mut x.label)?;
            take(&mut set, "chart_kind", &mut x.chart_kind)?;
            take(&mut set, "horizontal", &mut x.horizontal)?;
            let cats = take(&mut set, "categories", &mut x.categories)?;
            take(&mut set, "series", &mut x.series)?;
            let chosen = take(&mut set, "selected_key", &mut x.selected_key)?;
            if cats
                && !chosen
                && x.selected_key
                    .as_ref()
                    .is_some_and(|v| !x.categories.iter().any(|k| k.key == *v))
            {
                x.selected_key = None;
            }
        }
        Spec::CodeEditor(x) => {
            take(&mut set, "label", &mut x.label)?;
            let changed = take(&mut set, "text", &mut x.text)?;
            take(&mut set, "read_only", &mut x.read_only)?;
            take(&mut set, "wrap", &mut x.wrap)?;
            take(&mut set, "language", &mut x.language)?;
            let sel = take(&mut set, "selection", &mut x.selection)?;
            if changed && !sel && !x.selection.valid(&x.text) {
                let end = x
                    .text
                    .encode_utf16()
                    .count()
                    .try_into()
                    .map_err(|_| OUT_OF_RANGE)?;
                x.selection = Selection {
                    anchor: end,
                    focus: end,
                }
            }
        }
        Spec::Markdown(x) => {
            take(&mut set, "label", &mut x.label)?;
            take(&mut set, "source", &mut x.source)?;
        }
        Spec::NodeGraph(x) => x.patch(&mut set)?,
        Spec::Media(x) => x.patch(&mut set)?,
        _ => return Err(INVALID_SCHEMA),
    }
    rest(&set)?;
    validate(&next)?;
    c.successor(next)
}
pub(crate) type Event = Option<(Option<Control>, &'static str, Value)>;
pub(crate) fn gesture(c: &Control, input: Input, children: &[UiNode]) -> Result<Event, Code> {
    checked(children.is_empty())?;
    let mut next = (*c.spec).clone();
    let (kind, detail) = match (&mut next, input) {
        (Spec::Chart(x), Input::ChartSelect { key }) => {
            if !x.categories.iter().any(|o| o.key == key) {
                return Err(STALE);
            }
            x.selected_key = Some(key.clone());
            ("control_change", json!({"action":"select","key":key}))
        }
        (Spec::CodeEditor(x), Input::EditorCommit { text: t, selection }) => {
            if x.read_only {
                return Err(STALE);
            }
            text(&t, TEXT_BYTES, false, true)?;
            checked(selection.valid(&t))?;
            x.selection = selection;
            if x.text.as_ref() != t {
                x.text = Arc::from(t)
            }
            (
                "control_change",
                json!({"action":"commit","text":x.text,"selection":selection}),
            )
        }
        (Spec::Markdown(_), Input::MarkdownLink { href }) => {
            if !allowed_markdown_link(&href) {
                return Err(STALE);
            }
            return Ok(Some((
                None,
                "control_action",
                json!({"action":"link","href":href}),
            )));
        }
        (Spec::NodeGraph(_), Input::GraphViewport { pan_x, pan_y, zoom }) => {
            checked(pan_x.is_finite() && pan_y.is_finite() && zoom.is_finite() && zoom > 0.)?;
            return Ok(Some((
                None,
                "control_action",
                json!({"action":"viewport","pan_x":pan_x,"pan_y":pan_y,"zoom":zoom}),
            )));
        }
        (Spec::NodeGraph(x), v) => ("control_change", x.gesture(v)?),
        (Spec::Media(x), v) => x.gesture(v)?,
        _ => return Err(crate::UNKNOWN_CONTROL),
    };
    Ok(c.successor(next)?.map(|n| (Some(n), kind, detail)))
}
