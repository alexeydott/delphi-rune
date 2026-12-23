// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed wire contract for single-window, Designer-authored data controls.
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE, UNKNOWN_CONTROL};
use serde::{Deserialize, Deserializer, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
#[derive(Clone, Debug)]
pub(crate) struct Nav(pub(crate) Arc<Spec>);
impl<'de> Deserialize<'de> for Nav {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        Spec::deserialize(d).map(|s| Self(Arc::new(s)))
    }
}
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Spec {
    /// Optional placed tab header. Absence preserves the old fill-the-control strip.
    #[serde(default)]
    pub(crate) tab_header: Option<TabHeader>,
    /// A valid authored grid/strip currently has no visible headers.
    #[serde(default)]
    pub(crate) empty_view: bool,
    #[serde(default)]
    pub(crate) entries: Vec<Entry>,
    #[serde(default)]
    pub(crate) columns: Vec<Column>,
    #[serde(default)]
    pub(crate) rows: Vec<Row>,
    #[serde(default)]
    pub(crate) active: String,
    #[serde(default)]
    pub(crate) sort: String,
    #[serde(default)]
    pub(crate) descending: bool,
    #[serde(default = "half")]
    pub(crate) ratio: f32,
    #[serde(default)]
    pub(crate) vertical: bool,
    #[serde(default)]
    pub(crate) open: bool,
    #[serde(default)]
    pub(crate) title: String,
}
fn half() -> f32 {
    0.5
}
fn yes() -> bool {
    true
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct TabHeader {
    pub height: f32,
    pub position: TabPosition,
}
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum TabPosition {
    Top,
    Bottom,
    None,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Entry {
    /// Exact name of the owned layout, not the label or an index in the visible strip.
    #[serde(default)]
    pub page: Option<String>,
    pub key: String,
    pub label: String,
    #[serde(default)]
    pub parent: String,
    #[serde(default)]
    pub expanded: bool,
    #[serde(default = "yes")]
    pub enabled: bool,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Column {
    pub key: String,
    pub label: String,
    pub width: f32,
    /// Per-column opt-in: old snapshots are read-only.
    #[serde(default)]
    pub editable: bool,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Row {
    pub key: String,
    pub cells: Vec<String>,
}
/// Stable source keys plus the value seen when editing began. Never a visible ordinal.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct CellWrite {
    pub row: String,
    pub column: String,
    pub previous: String,
    pub value: String,
}

pub(crate) fn cell_value(s: &str) -> bool {
    label(s) && !s.contains(['\n', '\r'])
}

fn check_edits(s: &Spec, edits: &[CellWrite]) -> Result<Vec<(usize, usize)>, Code> {
    if edits.is_empty() || edits.len() > 4096 {
        return Err(OUT_OF_RANGE);
    }
    let rows: HashMap<_, _> = s
        .rows
        .iter()
        .enumerate()
        .map(|(i, r)| (r.key.as_str(), i))
        .collect();
    let cols: HashMap<_, _> = s
        .columns
        .iter()
        .enumerate()
        .filter(|(_, c)| c.editable)
        .map(|(i, c)| (c.key.as_str(), i))
        .collect();
    let mut seen = HashSet::new();
    let mut bytes = 0usize;
    let mut positions = Vec::with_capacity(edits.len());
    for e in edits {
        if !key(&e.row) || !key(&e.column) || !cell_value(&e.value) || !label(&e.previous) {
            return Err(INVALID_SCHEMA);
        }
        bytes =
            bytes.saturating_add(e.value.len() + e.previous.len() + e.row.len() + e.column.len());
        // Keeps escaped JSON within the ABI input limit, even with control characters.
        if bytes > 1024 * 1024 {
            return Err(OUT_OF_RANGE);
        }
        let r = *rows.get(e.row.as_str()).ok_or(UNKNOWN_CONTROL)?;
        let c = *cols.get(e.column.as_str()).ok_or(UNKNOWN_CONTROL)?;
        if !seen.insert((r, c)) {
            return Err(INVALID_SCHEMA);
        }
        if s.rows[r].cells[c] != e.previous {
            return Err(crate::STALE);
        }
        positions.push((r, c));
    }
    Ok(positions)
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Action {
    Select { key: String },
    Expand { key: String, open: bool },
    Sort { key: String, descending: bool },
    Columns { widths: Vec<(String, f32)> },
    EditCells { edits: Vec<CellWrite> },
    Split { ratio: f32 },
    Disclosure { open: bool },
}
fn key(s: &str) -> bool {
    !s.trim().is_empty() && s.len() <= 256 && !s.chars().any(char::is_control)
}
fn label(s: &str) -> bool {
    s.len() <= 4096 && !s.contains('\0')
}
pub(crate) fn is_kind(s: &str) -> bool {
    matches!(s, "tree" | "table" | "tabs" | "split" | "disclosure")
}
#[cfg(any(windows, target_os = "linux"))]
pub(crate) fn uses_widgets(n: &UiNode) -> bool {
    n.visible && (n.data_nav.is_some() || n.children.iter().any(uses_widgets))
}
pub(crate) fn validate(n: &UiNode) -> Result<(), Code> {
    if !is_kind(&n.kind) {
        return if n.data_nav.is_some() {
            Err(INVALID_SCHEMA)
        } else {
            Ok(())
        };
    }
    let s = &n.data_nav.as_ref().ok_or(INVALID_SCHEMA)?.0;
    if s.entries.len() > 4096 || s.rows.len() > 4096 || s.columns.len() > 64 || !label(&s.title) {
        return Err(OUT_OF_RANGE);
    }
    if !matches!(n.kind.as_str(), "split" | "disclosure" | "tabs") && !n.children.is_empty() {
        return Err(INVALID_SCHEMA);
    }
    if !matches!(n.kind.as_str(), "tree" | "tabs") && !s.entries.is_empty()
        || n.kind != "table" && (!s.rows.is_empty() || !s.columns.is_empty() || !s.sort.is_empty())
    {
        return Err(INVALID_SCHEMA);
    }
    if s.tab_header.as_ref().is_some_and(|h| {
        n.kind != "tabs"
            || !h.height.is_finite()
            || !(0.0..=crate::model::MAX_GEOMETRY).contains(&h.height)
    }) {
        return Err(INVALID_SCHEMA);
    }
    let mut pages = HashSet::new();
    let mut keys = HashMap::<&str, usize>::new();
    for e in &s.entries {
        if !key(&e.key)
            || !label(&e.label)
            || keys.contains_key(e.key.as_str())
            || n.kind == "tabs" && !e.parent.is_empty()
        {
            return Err(INVALID_SCHEMA);
        }
        if let Some(page) = &e.page {
            if n.kind != "tabs" || page.is_empty() || !pages.insert(page.as_str()) {
                return Err(INVALID_SCHEMA);
            }
        }
        let depth = if e.parent.is_empty() {
            0
        } else {
            keys.get(e.parent.as_str()).ok_or(INVALID_SCHEMA)? + 1
        };
        if depth > 64 {
            return Err(OUT_OF_RANGE);
        }
        keys.insert(&e.key, depth);
    }
    if s.empty_view
        && (!matches!(n.kind.as_str(), "table" | "tabs")
            || !s.entries.is_empty()
            || !s.rows.is_empty()
            || !s.columns.is_empty()
            || !s.sort.is_empty()
            || !s.active.is_empty())
    {
        return Err(INVALID_SCHEMA);
    }
    if n.kind == "tabs" && ((!s.empty_view && s.entries.is_empty()) || s.entries.len() > 128) {
        return Err(INVALID_SCHEMA);
    }
    if n.kind == "tabs"
        && (pages.len() != n.children.len()
            || !pages.is_empty() && s.tab_header.is_none()
            || n.children
                .iter()
                .any(|c| c.kind != "layout" || !pages.contains(c.name.as_str())))
    {
        return Err(INVALID_SCHEMA);
    }
    let mut cols = HashSet::new();
    for c in &s.columns {
        if !key(&c.key)
            || !cols.insert(c.key.as_str())
            || !label(&c.label)
            || !(28.0..=4096.0).contains(&c.width)
        {
            return Err(INVALID_SCHEMA);
        }
    }
    if n.kind == "table"
        && ((!s.empty_view && cols.is_empty())
            || !s.sort.is_empty() && !cols.contains(s.sort.as_str()))
    {
        return Err(INVALID_SCHEMA);
    }
    for row in &s.rows {
        if !key(&row.key)
            || keys.insert(&row.key, 0).is_some()
            || row.cells.len() != s.columns.len()
            || !row.cells.iter().all(|v| label(v))
        {
            return Err(INVALID_SCHEMA);
        }
    }
    if !s.active.is_empty() && !keys.contains_key(s.active.as_str()) {
        return Err(INVALID_SCHEMA);
    }
    if n.kind == "split" && (n.children.len() != 2 || !(0.0..=1.0).contains(&s.ratio)) {
        return Err(INVALID_SCHEMA);
    }
    Ok(())
}
fn sort_rows(s: &mut Spec, i: usize, descending: bool) {
    // Stable sort preserves the prior order of ties.
    s.rows.sort_by(|a, b| {
        let v = rune_kit_core::natural_cmp(&a.cells[i], &b.cells[i]);
        if descending {
            v.reverse()
        } else {
            v
        }
    });
}
impl Action {
    pub fn event(&self) -> &'static str {
        match self {
            Self::Select { .. } => "select",
            Self::Expand { .. } => "expand",
            Self::Sort { .. } => "sort",
            Self::Columns { .. } => "columns",
            Self::EditCells { .. } => "edit_cells",
            Self::Split { .. } => "split",
            Self::Disclosure { .. } => "disclosure",
        }
    }
    /// GUI commits are proposals only. A Delphi handler accepts with the same typed ABI action.
    pub(crate) fn check_proposal(&self, n: &UiNode) -> Result<(), Code> {
        match self {
            Self::EditCells { edits } if n.kind == "table" => {
                check_edits(&n.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0, edits).map(|_| ())
            }
            _ => Err(INVALID_SCHEMA),
        }
    }

    /// These actions can affect the view projection even though the authored bounds stay fixed.
    pub(crate) fn changes_geometry(&self, n: &UiNode) -> bool {
        let Some(spec) = n.data_nav.as_ref().map(|d| &d.0) else {
            return false;
        };
        match self {
            Self::Select { key } if n.kind == "tabs" => spec.active != *key,
            Self::Disclosure { open } if n.kind == "disclosure" => spec.open != *open,
            Self::Split { ratio } if n.kind == "split" => spec.ratio.to_bits() != ratio.to_bits(),
            _ => false,
        }
    }

    /// An action never changes the reference geometry, other widgets or the node's identity.
    pub fn apply(&self, n: &mut UiNode) -> Result<(), Code> {
        let kind = n.kind.as_str();
        let arc = &mut n.data_nav.as_mut().ok_or(UNKNOWN_CONTROL)?.0;
        match self {
            Self::Select { key }
                if (matches!(kind, "tabs" | "tree")
                    && arc.entries.iter().any(|e| e.enabled && e.key == *key))
                    || (kind == "table" && arc.rows.iter().any(|r| r.key == *key)) =>
            {
                Arc::make_mut(arc).active.clone_from(key)
            }
            Self::Expand { key, open }
                if kind == "tree"
                    && arc.entries.iter().any(|e| e.parent == *key)
                    && arc.entries.iter().any(|e| e.enabled && e.key == *key) =>
            {
                if let Some(e) = Arc::make_mut(arc)
                    .entries
                    .iter_mut()
                    .find(|e| e.key == *key)
                {
                    e.expanded = *open
                }
            }
            Self::Sort { key, descending } if kind == "table" => {
                let i = arc
                    .columns
                    .iter()
                    .position(|c| c.key == *key)
                    .ok_or(INVALID_SCHEMA)?;
                let s = Arc::make_mut(arc);
                sort_rows(s, i, *descending);
                s.sort.clone_from(key);
                s.descending = *descending;
            }
            Self::EditCells { edits } if kind == "table" => {
                let pos = check_edits(arc, edits)?;
                let s = Arc::make_mut(arc);
                let mut sort_affected = false;
                for (&(r, c), e) in pos.iter().zip(edits) {
                    if e.value != e.previous && e.column == s.sort {
                        sort_affected = true;
                    }
                    s.rows[r].cells[c].clone_from(&e.value);
                }
                if sort_affected {
                    let i = s
                        .columns
                        .iter()
                        .position(|c| c.key == s.sort)
                        .expect("validated sort column");
                    sort_rows(s, i, s.descending);
                }
            }
            Self::Columns { widths } if kind == "table" => {
                let mut seen = HashSet::new();
                if widths.is_empty()
                    || widths.len() > arc.columns.len()
                    || !widths.iter().all(|(k, w)| {
                        seen.insert(k)
                            && (28.0..=4096.0).contains(w)
                            && arc.columns.iter().any(|c| c.key == *k)
                    })
                {
                    return Err(INVALID_SCHEMA);
                }
                for (key, w) in widths {
                    if let Some(c) = Arc::make_mut(arc)
                        .columns
                        .iter_mut()
                        .find(|c| &c.key == key)
                    {
                        c.width = *w
                    }
                }
            }
            Self::Split { ratio } if kind == "split" && (0.0..=1.0).contains(ratio) => {
                Arc::make_mut(arc).ratio = *ratio
            }
            Self::Disclosure { open } if kind == "disclosure" => Arc::make_mut(arc).open = *open,
            _ => return Err(INVALID_SCHEMA),
        }
        Ok(())
    }
}
/// Apply one typed action without notifying Delphi (for application-driven updates).
/// # Safety
/// Caller owns a live host; name and JSON are valid NUL-terminated UTF-8 strings.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_data_nav(
    host: *mut crate::RuneHost,
    name: *const std::ffi::c_char,
    action: *const std::ffi::c_char,
) -> Code {
    crate::call(|| {
        let h = unsafe { crate::host_ref(host)? };
        let id = unsafe { crate::string(name)? };
        let a: Action = unsafe { crate::json(action)? };
        h.change_content(move |s| s.apply_nav(&id, false, &a))
    })
}

#[cfg(test)]
#[path = "data_nav_tests.rs"]
mod tests;
