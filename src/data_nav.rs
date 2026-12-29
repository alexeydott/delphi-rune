// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed wire contract for single-window, Designer-authored data controls.
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE, UNKNOWN_CONTROL};
use serde::{Deserialize, Deserializer, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
#[path = "data_nav_owner_tree.rs"]
pub(crate) mod owner_tree;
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
    /// Internal owner version: deserializing a designer table never opts in.
    #[serde(skip)]
    pub(crate) owner_version: Option<owner::Version>,
    /// Interaction retirement token in the rendered snapshot; not a data
    /// revision and not writable through the authored tree or owner CAS.
    #[serde(skip)]
    pub(crate) owner_scope: Option<owner::Scope>,
    /// Internal immutable owner-tree payload; not an authored JSON field.
    #[serde(skip)]
    pub(crate) owner_tree: Option<Arc<owner_tree::Resolved>>,
    /// External bounded T1 publication has no trusted interactive receipt path.
    /// Internal legacy owner-tree fixtures retain their existing proposal mode.
    #[serde(skip)]
    pub(crate) owner_tree_external_passive: bool,
    /// Explicit cell ownership is internal; authored designer JSON cannot enable it.
    #[serde(skip)]
    pub(crate) owner_cell:Option<Arc<crate::owner_cell::View>>,
    /// Immutable opt-in sparse visual metadata, only installed through owner-cell CAS.
    #[serde(skip)]
    pub(crate) owner_cell_presentation:Option<Arc<crate::owner_cell_presentation::Presentation>>,
    /// Opt-in exact sparse window metadata, never designer JSON. Render rows
    /// remain this Spec's sole canonical source cache.
    #[serde(skip)]
    pub(crate) owner_cell_window:Option<Arc<crate::host::WindowView>>,
    /// Internal integrated header projection; never accepted in authored JSON.
    #[serde(skip)]
    pub(crate) owner_header:Option<Arc<crate::owner_header::HeaderRender>>,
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
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Column {
    pub key: String,
    pub label: String,
    pub width: f32,
    /// Per-column opt-in: old snapshots are read-only.
    #[serde(default)]
    pub editable: bool,
}
#[derive(Clone, Debug, Deserialize, Serialize)]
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
fn check_widths(s: &Spec, widths: &[(String, f32)]) -> Result<(), Code> {
    let mut seen = HashSet::new();
    if widths.is_empty()
        || widths.len() > s.columns.len()
        || !widths.iter().all(|(k, w)| {
            seen.insert(k) && (28.0..=4096.0).contains(w) && s.columns.iter().any(|c| c.key == *k)
        })
    {
        return Err(INVALID_SCHEMA);
    }
    Ok(())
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
                let spec = &n.data_nav.as_ref().ok_or(UNKNOWN_CONTROL)?.0;
                if spec.owner_version.is_some() {
                    return Err(INVALID_SCHEMA);
                }
                check_edits(spec, edits).map(|_| ())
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
        // Source-owned state can only change through an owner snapshot CAS.
        // Never let a legacy select/sort/cell mutation bypass that revision.
        if arc.owner_version.is_some() {
            return Err(INVALID_SCHEMA);
        }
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
                check_widths(arc, widths)?;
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

/// Whether an existing native edit draft still addresses the same stable cell.
/// Reordering columns with identical displayed text must not retarget a draft.
/// Owner-controlled replacements invalidate an older owner's version even when
/// the display happens to be unchanged (the source may have changed and back).
pub(super) fn same_draft_cell(old: &Spec, next: &Spec, row: usize, col: usize) -> bool {
    let (Some(old_row), Some(new_row), Some(old_col), Some(new_col)) = (
        old.rows.get(row),
        next.rows.get(row),
        old.columns.get(col),
        next.columns.get(col),
    ) else {
        return false;
    };
    old.owner_version == next.owner_version
        && old.owner_scope == next.owner_scope
        && old.active == next.active
        && old_row.key == new_row.key
        && old_col.key == new_col.key
        && old_col.editable
        && new_col.editable
        && old_row.cells.get(col) == new_row.cells.get(col)
}

// Ownership is enabled explicitly through the versioned table API, never by
// a field in a designer-authored tree. Legacy snapshots keep their behavior.
pub(crate) mod owner {
    use super::*;
    use serde::de::{
        value::MapAccessDeserializer, DeserializeSeed, Error as _, MapAccess, SeqAccess, Visitor,
    };
    use std::{
        fmt,
        io::{self, Write},
        marker::PhantomData,
    };

    /// Both fields are required to identify a source-owned snapshot. A fresh
    /// generation is supplied by the host on installation, not by a user.
    #[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize, Serialize)]
    #[serde(deny_unknown_fields)]
    pub(crate) struct Version {
        pub generation: u64,
        pub revision: u64,
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub(crate) struct Scope {
        pub interactive: bool,
        pub token: u64,
    }

    #[derive(Clone, Debug, Serialize)]
    #[serde(rename_all = "snake_case")]
    pub(crate) enum Selection {
        /// Preserve only the identical key, if it still exists in the new rows.
        Keep,
        Clear,
        Key(String),
    }

    impl<'de> Deserialize<'de> for Selection {
        fn deserialize<D: Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
            struct SelectionVisitor;
            impl<'de> Visitor<'de> for SelectionVisitor {
                type Value = Selection;

                fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                    f.write_str(r#""keep", "clear", or an object with a single "key" string"#)
                }
                fn visit_str<E: serde::de::Error>(self, value: &str) -> Result<Selection, E> {
                    match value {
                        "keep" => Ok(Selection::Keep),
                        "clear" => Ok(Selection::Clear),
                        _ => Err(E::custom("invalid owner selection")),
                    }
                }
                fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Selection, A::Error> {
                    #[derive(Deserialize)]
                    #[serde(field_identifier, rename_all = "snake_case")]
                    enum Field {
                        Key,
                    }
                    let Some(Field::Key) = map.next_key()? else {
                        return Err(A::Error::missing_field("key"));
                    };
                    let key = map.next_value()?;
                    if map.next_key::<Field>()?.is_some() {
                        return Err(A::Error::duplicate_field("key"));
                    }
                    Ok(Selection::Key(key))
                }
            }
            de.deserialize_any(SelectionVisitor)
        }
    }

    /// Derived Rust structs also accept positional JSON arrays. Owner records
    /// require named fields; pass the original streaming map on, not a Value.
    struct Object<T>(T);
    impl<'de, T: Deserialize<'de>> Deserialize<'de> for Object<T> {
        fn deserialize<D: Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
            struct Named<T>(PhantomData<T>);
            impl<'de, T: Deserialize<'de>> Visitor<'de> for Named<T> {
                type Value = Object<T>;
                fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                    f.write_str("an owner table record with named fields")
                }
                fn visit_map<A: MapAccess<'de>>(self, map: A) -> Result<Object<T>, A::Error> {
                    T::deserialize(MapAccessDeserializer::new(map)).map(Object)
                }
            }
            de.deserialize_map(Named(PhantomData))
        }
    }

    fn decode_object<'de, D: Deserializer<'de>, T: Deserialize<'de>>(de: D) -> Result<T, D::Error> {
        Object::deserialize(de).map(|x| x.0)
    }

    #[derive(Clone, Debug, Deserialize, Serialize)]
    #[serde(deny_unknown_fields)]
    pub(crate) struct Sort {
        pub key: String,
        pub descending: bool,
    }

    const MAX_ROWS: usize = 4096;
    const MAX_COLUMNS: usize = 64;

    // The ordinary serde Vec visitor parses every element before model
    // validation. A small JSON input with millions of empty strings can then
    // transiently allocate far more than its encoded length. Bound the owner
    // sequences at decode time, including cells within each row. Preserve the
    // legacy Row/Spec parser and separately validate Rust-constructed models.
    pub(crate) const OWNER_SEQUENCE_LIMIT: &str = "Rune owner table row or column count exceeded";
    const OWNER_CELL_LIMIT: &str = "Rune owner table cell count exceeded";

    struct RejectExtra(&'static str);
    impl<'de> DeserializeSeed<'de> for RejectExtra {
        type Value = ();
        fn deserialize<D: Deserializer<'de>>(self, _: D) -> Result<(), D::Error> {
            // Called only when another element exists. Fail before decoding
            // that element, not after allocating it or parsing a nested tail.
            Err(D::Error::custom(self.0))
        }
    }

    fn bounded_seq<'de, D, Wire, Item, const N: usize>(
        de: D,
        marker: &'static str,
        into_item: fn(Wire) -> Item,
    ) -> Result<Vec<Item>, D::Error>
    where
        D: Deserializer<'de>,
        Wire: Deserialize<'de>,
    {
        struct Bounded<W, T, const N: usize>(&'static str, fn(W) -> T);
        impl<'de, W: Deserialize<'de>, T, const N: usize> Visitor<'de> for Bounded<W, T, N> {
            type Value = Vec<T>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                write!(f, "an array of at most {N} elements")
            }
            fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Self::Value, A::Error> {
                let mut items = Vec::with_capacity(seq.size_hint().unwrap_or(0).min(N));
                while items.len() < N {
                    let Some(value) = seq.next_element::<W>()? else {
                        return Ok(items);
                    };
                    items.push((self.1)(value));
                }
                // No extra element is ever decoded to discover the excess count.
                if seq.next_element_seed(RejectExtra(self.0))?.is_some() {
                    return Err(A::Error::custom(self.0));
                }
                Ok(items)
            }
        }
        de.deserialize_seq(Bounded::<Wire, Item, N>(marker, into_item))
    }

    pub(crate) fn decode_columns<'de, D: Deserializer<'de>>(de: D) -> Result<Vec<Column>, D::Error> {
        bounded_seq::<D, Object<Column>, _, MAX_COLUMNS>(de, OWNER_SEQUENCE_LIMIT, |x| x.0)
    }

    fn decode_cells<'de, D: Deserializer<'de>>(de: D) -> Result<Vec<String>, D::Error> {
        bounded_seq::<D, String, _, MAX_COLUMNS>(de, OWNER_CELL_LIMIT, std::convert::identity)
    }

    // Only this owner wire path has bounded visitors; Row itself remains the
    // common valid display representation used by legacy tables.
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct OwnerRow {
        key: String,
        #[serde(deserialize_with = "decode_cells")]
        cells: Vec<String>,
    }

    pub(crate) fn decode_rows<'de, D: Deserializer<'de>>(de: D) -> Result<Vec<Row>, D::Error> {
        bounded_seq::<D, Object<OwnerRow>, _, MAX_ROWS>(de, OWNER_SEQUENCE_LIMIT, |Object(r)| Row {
            key: r.key,
            cells: r.cells,
        })
    }

    pub(crate) fn decode_sort<'de, D: Deserializer<'de>>(de: D) -> Result<Option<Sort>, D::Error> {
        Option::<Object<Sort>>::deserialize(de).map(|s| s.map(|x| x.0))
    }

    /// Complete bounded snapshot supplied by the owner. Rows already have the
    /// desired presentation order; Rune never guesses a source collation.
    #[derive(Clone, Debug, Deserialize, Serialize)]
    #[serde(deny_unknown_fields)]
    pub(crate) struct Snapshot {
        #[serde(deserialize_with = "decode_columns")]
        pub columns: Vec<Column>,
        #[serde(deserialize_with = "decode_rows")]
        pub rows: Vec<Row>,
        pub selection: Selection,
        #[serde(default, deserialize_with = "decode_sort")]
        pub sort: Option<Sort>,
    }

    /// Only the explicit owner protocol may publish a new table.
    #[derive(Debug)]
    pub(crate) enum Patch {
        Install {
            snapshot: Snapshot,
        },
        Replace {
            expected: Version,
            snapshot: Snapshot,
        },
    }

    enum PatchOp {
        Install,
        Replace,
    }

    impl<'de> Deserialize<'de> for PatchOp {
        fn deserialize<D: Deserializer<'de>>(de: D) -> Result<Self, D::Error> {
            struct OpVisitor;
            impl<'de> Visitor<'de> for OpVisitor {
                type Value = PatchOp;
                fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                    f.write_str(r#""install" or "replace""#)
                }
                fn visit_str<E: serde::de::Error>(self, value: &str) -> Result<PatchOp, E> {
                    match value {
                        "install" => Ok(PatchOp::Install),
                        "replace" => Ok(PatchOp::Replace),
                        _ => Err(E::custom("invalid owner table operation")),
                    }
                }
            }
            de.deserialize_str(OpVisitor)
        }
    }

    fn decode_expected<'de, D: Deserializer<'de>>(de: D) -> Result<Option<Version>, D::Error> {
        // Missing is distinguished from explicitly null. Install rejects
        // either form of an unexpected expected version field; replace needs
        // a complete integer Version.
        decode_object(de).map(Some)
    }

    // An internally-tagged serde enum collects a generic Content tree before
    // visiting its selected variant. That would bypass our bounds and allocate
    // the entire malicious matrix first. Stream the flat object directly,
    // then validate the opcode's field requirements after the bounded decode.
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct PatchWire {
        op: PatchOp,
        #[serde(deserialize_with = "decode_object")]
        snapshot: Snapshot,
        #[serde(default, deserialize_with = "decode_expected")]
        expected: Option<Version>,
    }

    /// Parse only after the outer ABI string-size check. Keep the size status
    /// for excess rows/columns and invalid-schema status for malformed cell
    /// shape. The private exact marker originates only from our visitor.
    pub(crate) fn parse_patch(wire: &str) -> Result<Patch, Code> {
        let Object(p): Object<PatchWire> = serde_json::from_str(wire).map_err(|e| {
            if e.is_data() && e.to_string().starts_with(OWNER_SEQUENCE_LIMIT) {
                OUT_OF_RANGE
            } else {
                INVALID_SCHEMA
            }
        })?;
        match (p.op, p.expected) {
            (PatchOp::Install, None) => Ok(Patch::Install {
                snapshot: p.snapshot,
            }),
            (PatchOp::Replace, Some(expected)) => Ok(Patch::Replace {
                expected,
                snapshot: p.snapshot,
            }),
            _ => Err(INVALID_SCHEMA),
        }
    }

    /// Borrowed readback of published state (no extra matrix of display strings).
    #[derive(Serialize)]
    pub(crate) struct Readback<'a> {
        pub version: Version,
        pub interactive: bool,
        /// Eligibility interval independent of the owner's data revision.
        pub scope: u64,
        pub columns: &'a [Column],
        pub rows: &'a [Row],
        pub selected: Option<&'a str>,
        pub sort: Option<Sort>,
    }
    impl<'a> Readback<'a> {
        pub(crate) fn from_spec(
            spec: &'a Spec,
            interactive: bool,
            scope: u64,
        ) -> Result<Self, Code> {
            Ok(Self {
                version: spec.owner_version.ok_or(UNKNOWN_CONTROL)?,
                interactive,
                scope,
                columns: &spec.columns,
                rows: &spec.rows,
                selected: (!spec.active.is_empty()).then_some(spec.active.as_str()),
                sort: (!spec.sort.is_empty()).then(|| Sort {
                    key: spec.sort.clone(),
                    descending: spec.descending,
                }),
            })
        }
    }

    /// Receipt from the exact rendered snapshot. It is inert until the owner
    /// accepts, captures the new authoritative snapshot, and publishes a CAS.
    #[derive(Clone, Debug, Serialize)]
    pub(crate) struct Proposal {
        pub version: Version,
        pub scope: u64,
        pub action: Action,
    }

    // Bound the actual encoded snapshot without allocating another JSON
    // buffer. Reserve envelope space for the table ID/version/operation in
    // the existing input byte limit.
    pub(crate) const MAX_SNAPSHOT_BYTES: usize = crate::MAX_INPUT_BYTES - 1024;

    struct Budget(usize);
    impl Write for Budget {
        fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
            self.0 = self
                .0
                .checked_add(bytes.len())
                .filter(|n| *n <= MAX_SNAPSHOT_BYTES)
                .ok_or_else(|| {
                    io::Error::new(
                        io::ErrorKind::InvalidData,
                        "table snapshot exceeds byte budget",
                    )
                })?;
            Ok(bytes.len())
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

    impl Snapshot {
        /// Enable ownership once on an existing table. Use a host-reserved,
        /// never-reused generation, including across tree loads/host frees.
        pub(crate) fn install(self, n: &mut UiNode, generation: u64) -> Result<Version, Code> {
            if generation == 0 {
                return Err(INVALID_SCHEMA);
            }
            self.publish(n, None, generation)
        }

        /// Atomic source publication. Bump even on identical displayed data,
        /// since the owner's invisible source state may have changed (ABA).
        pub(crate) fn replace(self, n: &mut UiNode, expected: Version) -> Result<Version, Code> {
            self.publish(n, Some(expected), expected.generation)
        }

        fn publish(
            self,
            n: &mut UiNode,
            expected: Option<Version>,
            generation: u64,
        ) -> Result<Version, Code> {
            if n.kind != "table" {
                return Err(INVALID_SCHEMA);
            }
            let prior = &n.data_nav.as_ref().ok_or(INVALID_SCHEMA)?.0;
            if prior.owner_version != expected {
                return Err(crate::STALE);
            }
            let next = Version {
                generation,
                revision: expected
                    .map_or(0, |v| v.revision)
                    .checked_add(1)
                    .ok_or(OUT_OF_RANGE)?,
            };
            n.data_nav = self.prepare_nav(n, prior, next)?;
            Ok(next)
        }

        /// Detached same-current readback only; no revision increment, live
        /// node mutation or stock input. Existing full snapshot validation.
        #[cfg(any(test,all(windows,target_pointer_width="64")))]
        pub(crate) fn current_candidate(self,n:&UiNode,expected:Version)->Result<UiNode,Code>{
            if n.kind!="table"{return Err(INVALID_SCHEMA)}
            let prior=&n.data_nav.as_ref().ok_or(INVALID_SCHEMA)?.0;
            if prior.owner_version!=Some(expected){return Err(crate::STALE)}
            let mut candidate=n.clone();candidate.data_nav=self.prepare_nav(n,prior,expected)?;Ok(candidate)
        }
        fn prepare_nav(self,n:&UiNode,prior:&Spec,version:Version)->Result<Option<Nav>,Code>{
            if self.rows.len() > MAX_ROWS || self.columns.len() > MAX_COLUMNS {
                return Err(OUT_OF_RANGE);
            }
            serde_json::to_writer(Budget(0), &self).map_err(|_| OUT_OF_RANGE)?;
            let active = match self.selection {
                Selection::Keep => self
                    .rows
                    .iter()
                    .find(|r| r.key == prior.active)
                    .map_or_else(String::new, |r| r.key.clone()),
                Selection::Clear => String::new(),
                Selection::Key(key) if super::key(&key) => key,
                Selection::Key(_) => return Err(INVALID_SCHEMA),
            };
            let (sort, descending) = match self.sort {
                Some(Sort { key, descending }) if super::key(&key) => (key, descending),
                Some(_) => return Err(INVALID_SCHEMA),
                None => (String::new(), false),
            };
            let mut candidate = n.clone();
            candidate.data_nav = Some(Nav(Arc::new(Spec {
                empty_view: self.columns.is_empty(),
                columns: self.columns,
                rows: self.rows,
                active,
                sort,
                descending,
                title: prior.title.clone(),
                owner_version: Some(version),
                owner_scope: prior.owner_scope,
                ..Spec::default()
            })));
            // Reuse the strict existing table validator, including duplicate
            // stable IDs, shape, label lengths, widths, sort and selection.
            validate(&candidate)?;
            Ok(candidate.data_nav)
        }
    }

    impl Proposal {
        /// Validate an owner gesture without applying it. The rendered view
        /// supplies Version, not the current host revision at delivery time.
        /// For the first owner contract, edits are one explicit cell only:
        /// legacy multi-cell snapshots remain supported on legacy tables.
        pub(crate) fn from_action(
            n: &UiNode,
            version: Version,
            scope: u64,
            action: Action,
        ) -> Result<Self, Code> {
            if n.kind != "table" {
                return Err(INVALID_SCHEMA);
            }
            let spec = &n.data_nav.as_ref().ok_or(INVALID_SCHEMA)?.0;
            if spec.owner_version != Some(version)||spec.owner_cell.is_some() {
                return Err(crate::STALE);
            }
            match &action {
                Action::Select { key } if spec.rows.iter().any(|r| r.key == *key) => (),
                Action::Sort { key, .. } if spec.columns.iter().any(|c| c.key == *key) => (),
                Action::EditCells { edits } if edits.len() == 1 => {
                    check_edits(spec, edits)?;
                }
                Action::Columns { widths } => check_widths(spec, widths)?,
                _ => return Err(INVALID_SCHEMA),
            }
            Ok(Self {
                version,
                scope,
                action,
            })
        }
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

/// Read an immutable source-owned table including its exact version.
/// As with other SDK get calls, required includes the trailing NUL and a
/// short buffer is never written. Legacy tables do not have an owner state.
/// # Safety
/// Live host and readable NUL-terminated name; aligned writable required and
/// optional buffer of the stated capacity. All input/output ranges disjoint.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_get_v1(
    host: *mut crate::RuneHost,
    name: *const std::ffi::c_char,
    buffer: *mut std::ffi::c_char,
    capacity: u32,
    required: *mut u32,
) -> Code {
    crate::call(|| {
        if required.is_null() || (buffer.is_null() && capacity != 0) {
            return Err(crate::BAD_ARGUMENT);
        }
        unsafe { *required = 0 };
        let h = unsafe { crate::host_ref(host)? };
        let id = unsafe { crate::string(name)? };
        let (spec, interactive, scope) = h.run(move |s| s.owner_table_state(&id))?;
        let data = serde_json::to_vec(&owner::Readback::from_spec(&spec, interactive, scope)?)
            .map_err(|_| crate::HOST_ERROR)?;
        let n = u32::try_from(data.len() + 1).map_err(|_| OUT_OF_RANGE)?;
        unsafe { *required = n };
        if buffer.is_null() {
            return Ok(());
        }
        if capacity < n {
            return Err(crate::BUFFER_SHORT);
        }
        unsafe {
            std::ptr::copy_nonoverlapping(data.as_ptr(), buffer.cast(), data.len());
            *buffer.add(data.len()) = 0;
        }
        Ok(())
    })
}

/// Install ownership with a fresh generation or atomically replace the
/// snapshot with an exact expected version; no callbacks or local sorting.
/// Return the committed version from that same worker transaction.
/// # Safety
/// Live host and readable NUL-terminated name/patch strings. Generation and
/// revision must each be nonnull, aligned writable u64s and nonoverlapping
/// with each other or the inputs. Both are zero on failure after validation
/// of the output pointer contract.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_patch_v1(
    host: *mut crate::RuneHost,
    name: *const std::ffi::c_char,
    patch: *const std::ffi::c_char,
    generation: *mut u64,
    revision: *mut u64,
) -> Code {
    crate::call(|| {
        if generation.is_null() || revision.is_null() || generation == revision {
            return Err(crate::BAD_ARGUMENT);
        }
        unsafe {
            *generation = 0;
            *revision = 0;
        }
        let h = unsafe { crate::host_ref(host)? };
        let id = unsafe { crate::string(name)? };
        let patch = owner::parse_patch(&unsafe { crate::string(patch)? })?;
        let version = h.change_content(move |s| s.owner_table_patch(&id, patch))?;
        unsafe {
            *generation = version.generation;
            *revision = version.revision;
        }
        Ok(())
    })
}

#[cfg(test)]
#[path = "data_nav_tests.rs"]
mod tests;
