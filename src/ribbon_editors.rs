// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Ribbon editors and their committed host-owned values. Composition, dirty text,
//! query filters and validation decoration belong to the window, not this model.
use super::*;

pub(crate) const MAX_EDIT_SCALARS: usize = 4096;
const MAX_FONT_NAMES: usize = 4096;
const MAX_FONT_NAME_BYTES: usize = 1024 * 1024;

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub(crate) struct Editor {
    pub(crate) text: Option<String>,
    pub(crate) max_length: Option<usize>,
    pub(crate) width: Option<u16>,
    pub(crate) editable: Option<bool>,
    pub(crate) on_change: Option<String>,
    pub(crate) get_text: Option<String>,
    pub(crate) font_available: Option<bool>,
    pub(crate) font_source: Option<&'static str>,
}

impl std::ops::Deref for Values {
    type Target = Editor;
    fn deref(&self) -> &Editor {
        &self.editor
    }
}

impl RibbonKind {
    pub(crate) fn is_editor(self) -> bool {
        matches!(
            self,
            Self::EditBox | Self::ComboBox | Self::SpinBox | Self::FontComboBox | Self::DateField
        )
    }
    pub(super) fn is_text_editor(self) -> bool {
        matches!(self, Self::EditBox | Self::ComboBox | Self::FontComboBox)
    }
}

fn one_line(s: &str, max: usize) -> Result<(), Code> {
    checked(
        !s.chars()
            .any(|c| c.is_control() || matches!(c, '\u{2028}' | '\u{2029}')),
        INVALID_SCHEMA,
    )?;
    checked(s.len() <= max * 4 && s.chars().count() <= max, OUT_OF_RANGE)
}
fn width(v: u16) -> Result<(), Code> {
    checked((24..=2048).contains(&v), OUT_OF_RANGE)
}
fn editor_width(kind: RibbonKind, v: u16) -> Result<(), Code> {
    width(v)?;
    if kind == RibbonKind::DateField { checked(v >= 160, OUT_OF_RANGE)?; }
    Ok(())
}
fn max_len(v: usize) -> Result<(), Code> {
    checked((1..=MAX_EDIT_SCALARS).contains(&v), OUT_OF_RANGE)
}

impl Editor {
    pub(super) fn from_xml(kind: RibbonKind, node: Node<'_, '_>) -> Result<Self, Code> {
        if !kind.is_editor() {
            return Ok(Self::default());
        }
        let callback = |name| -> Result<Option<String>, Code> {
            let val = node.attribute(name);
            checked(val.is_none_or(key_ok), INVALID_SCHEMA)?;
            Ok(val.map(str::to_owned))
        };
        let w: u16 = node
            .attribute("width")
            .unwrap_or(if kind == RibbonKind::DateField { "188" } else { "120" })
            .parse()
            .map_err(|_| OUT_OF_RANGE)?;
        editor_width(kind, w)?;
        let mut p = Self {
            width: Some(w),
            on_change: callback("onChange")?,
            ..Default::default()
        };
        if !kind.is_text_editor() {
            return Ok(p);
        }
        let max: usize = node
            .attribute("maxLength")
            .unwrap_or("256")
            .parse()
            .map_err(|_| OUT_OF_RANGE)?;
        max_len(max)?;
        let text = node.attribute("text");
        let s = text.unwrap_or("");
        one_line(s, max)?;
        p.text = Some(s.to_owned());
        p.get_text = callback("getText")?;
        p.max_length = Some(max);
        if kind == RibbonKind::ComboBox {
            let editable = parse_bool(node.attribute("editable"), true)?;
            checked(
                text.is_none() || (editable && node.attribute("selectedId").is_none()),
                INVALID_SCHEMA,
            )?;
            p.editable = Some(editable);
        }
        Ok(p)
    }

    pub(super) fn apply(&mut self, kind: RibbonKind, update: &ControlPatch) -> Result<(), Code> {
        if let Some(w) = update.width {
            checked(kind.is_editor(), INVALID_SCHEMA)?;
            editor_width(kind, w)?;
            self.width = Some(w);
        }
        if let Some(max) = update.max_length {
            checked(kind.is_text_editor(), INVALID_SCHEMA)?;
            max_len(max)?;
            self.max_length = Some(max);
        }
        if let Some(v) = update.editable {
            checked(kind == RibbonKind::ComboBox, INVALID_SCHEMA)?;
            self.editable = Some(v);
        }
        if let Some(s) = &update.text {
            checked(
                kind.is_text_editor()
                    && self.editable != Some(false)
                    && update.selected_id.is_none()
                    && update.selected_index.is_none(),
                INVALID_SCHEMA,
            )?;
            self.text = Some(s.clone());
        }
        Ok(())
    }
}

/// One bounded immutable catalogue per Ribbon, regardless of Font Combo count.
/// Canonical names, not paths. Serialize both the simple choice list and its exact provenance.
#[derive(Clone, Debug, Default, Serialize)]
pub(crate) struct FontCatalog {
    #[serde(serialize_with = "serialize_names")]
    pub(crate) font_families: Arc<Vec<String>>,
    #[serde(serialize_with = "serialize_sources")]
    pub(crate) font_sources: Arc<BTreeMap<String, &'static str>>,
}

fn serialize_names<S: Serializer>(v: &Arc<Vec<String>>, s: S) -> Result<S::Ok, S::Error> {
    v.as_ref().serialize(s)
}
fn serialize_sources<S: Serializer>(
    v: &Arc<BTreeMap<String, &'static str>>,
    s: S,
) -> Result<S::Ok, S::Error> {
    v.as_ref().serialize(s)
}

impl FontCatalog {
    pub(crate) fn from_names(
        names: impl IntoIterator<Item = (String, bool)>,
    ) -> Result<Self, Code> {
        let mut folded = BTreeMap::<String, (String, &'static str)>::new();
        let mut bytes = 0usize;
        for (name, private) in names {
            // Inventory entries must be selectable by the same single-line field
            // that exposes them. U+2028/U+2029 are not Unicode control characters.
            if !crate::fonts::valid_family(&name) || one_line(&name, MAX_EDIT_SCALARS).is_err() {
                continue;
            }
            let key = name.to_lowercase();
            let origin = if private { "private" } else { "system" };
            match folded.entry(key) {
                std::collections::btree_map::Entry::Vacant(e) => {
                    bytes = bytes.checked_add(name.len()).ok_or(OUT_OF_RANGE)?;
                    checked(bytes <= MAX_FONT_NAME_BYTES, OUT_OF_RANGE)?;
                    e.insert((name, origin));
                }
                std::collections::btree_map::Entry::Occupied(mut e) => {
                    // Same folded name: prefer an explicitly registered private face;
                    // a case-alias tie is deterministic, independent of OS order.
                    let (old, src) = e.get();
                    if (private && *src == "system") || (*src == origin && name < *old) {
                        bytes = bytes - old.len() + name.len();
                        checked(bytes <= MAX_FONT_NAME_BYTES, OUT_OF_RANGE)?;
                        e.insert((name, origin));
                    }
                }
            }
            checked(folded.len() <= MAX_FONT_NAMES, OUT_OF_RANGE)?;
        }
        let mut list = Vec::with_capacity(folded.len());
        let mut map = BTreeMap::new();
        for (name, source) in folded.into_values() {
            list.push(name.clone());
            map.insert(name, source);
        }
        Ok(Self {
            font_families: Arc::new(list),
            font_sources: Arc::new(map),
        })
    }

    pub(crate) fn lookup(&self, name: &str) -> Option<(&str, &'static str)> {
        if let Some((canon, source)) = self.font_sources.get_key_value(name) {
            return Some((canon.as_str(), *source));
        }
        let key = name.to_lowercase();
        let ix = self
            .font_families
            .binary_search_by(|s| s.to_lowercase().cmp(&key))
            .ok()?;
        let canon = self.font_families[ix].as_str();
        Some((canon, *self.font_sources.get(canon)?))
    }

    fn set_font(&self, e: &mut Editor, allow_missing: bool) -> Result<(), Code> {
        let name = e.text.as_deref().ok_or(INVALID_SCHEMA)?;
        if name.is_empty() {
            e.font_available = Some(false);
            e.font_source = None;
            return Ok(());
        }
        checked(crate::fonts::valid_family(name), INVALID_SCHEMA)?;
        if let Some((canon, source)) = self.lookup(name) {
            // Canonical case can change the number of Unicode scalars.
            one_line(canon, e.max_length.ok_or(INVALID_SCHEMA)?)?;
            e.text = Some(canon.to_owned());
            e.font_source = Some(source);
            e.font_available = Some(true);
        } else {
            checked(allow_missing, OUT_OF_RANGE)?;
            e.font_source = None;
            e.font_available = Some(false);
        }
        Ok(())
    }
}

impl std::ops::Deref for RibbonModel {
    type Target = FontCatalog;
    fn deref(&self) -> &FontCatalog {
        &self.fonts
    }
}

impl RibbonControl {
    /// Strict canonical wire numeric input: optional ASCII sign, decimal digits only.
    /// No locale/silent rounding. The last, short interval may end at max.
    pub(crate) fn parse_spin_text(&self, text: &str) -> Result<i32, Code> {
        checked(self.kind == RibbonKind::SpinBox, INVALID_SCHEMA)?;
        let digits = text.strip_prefix(['+', '-']).unwrap_or(text);
        // Reject unbounded strings of leading zeros and Unicode look-alike digits.
        checked(text.len() <= MAX_EDIT_SCALARS, OUT_OF_RANGE)?;
        checked(
            !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()),
            INVALID_SCHEMA,
        )?;
        let value = text.parse::<i32>().map_err(|_| OUT_OF_RANGE)?;
        self.validate_spin(value)?;
        Ok(value)
    }

    fn validate_spin(&self, v: i32) -> Result<(), Code> {
        let (lo, hi, step) = (
            i64::from(self.min.ok_or(INVALID_SCHEMA)?),
            i64::from(self.max.ok_or(INVALID_SCHEMA)?),
            i64::from(self.step.ok_or(INVALID_SCHEMA)?),
        );
        let v = i64::from(v);
        checked(
            step > 0 && lo < hi && (lo..=hi).contains(&v) && (v == hi || (v - lo) % step == 0),
            OUT_OF_RANGE,
        )
    }

    /// Every selectable Combo option is also a legal editor value. Hidden or
    /// disabled rows may carry an unselectable label until the owner enables
    /// them; never truncate labels, manufacture a selection, or alter a Font
    /// Combo's shared inventory to satisfy just one field's limit.
    pub(super) fn check_combo_options(&self) -> Result<(), Code> {
        if self.kind == RibbonKind::ComboBox {
            let max = self.max_length.ok_or(INVALID_SCHEMA)?;
            for item in self.items.iter().filter(|i| i.visible && i.enabled) {
                one_line(&item.label, max)?;
            }
        }
        Ok(())
    }

    fn check_text_type(&self) -> Result<(), Code> {
        if !self.kind.is_text_editor() {
            return Ok(());
        }
        let text = self.text.as_deref().ok_or(INVALID_SCHEMA)?;
        one_line(text, self.max_length.ok_or(INVALID_SCHEMA)?)?;
        if self.kind == RibbonKind::ComboBox
            && self.editable == Some(false)
            && self.selected_index.is_none()
        {
            checked(text.is_empty(), INVALID_SCHEMA)?;
        }
        Ok(())
    }

    pub(super) fn set_combo_choice(&mut self, index: Option<usize>) -> Result<(), Code> {
        let text = match index {
            Some(i) => {
                let item = self.items.get(i).ok_or(OUT_OF_RANGE)?;
                checked(item.visible && item.enabled, OUT_OF_RANGE)?;
                item.label.clone()
            }
            None => String::new(),
        };
        self.selected_index = index;
        self.values.editor.text = Some(text);
        self.check_text_type()
    }

    pub(super) fn finish_editor_patch(
        &mut self,
        fonts: &FontCatalog,
        was_bound: bool,
        selected: bool,
        explicit_text: bool,
        items_changed: bool,
        allow_missing_font: bool,
    ) -> Result<(), Code> {
        if self.kind == RibbonKind::ComboBox {
            if explicit_text {
                self.selected_index = None;
            } else if self.selected_index.is_some() || selected || (items_changed && was_bound) {
                self.set_combo_choice(self.selected_index)?;
            }
        } else if self.kind == RibbonKind::FontComboBox {
            fonts.set_font(&mut self.values.editor, allow_missing_font)?;
        }
        self.check_text_type()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum RibbonEdit {
    Text(String),
    SelectItem(String),
    Number(i32),
}

enum ResolvedEdit<'a> {
    Number(i32),
    String {
        text: &'a str,
        index: Option<usize>,
        source: Option<&'static str>,
    },
}

impl RibbonModel {
    /// Resolve a candidate without mutating state. Both local decoration and the
    /// authoritative commit use this exact validator, even for an option's bound
    /// label or a family spelling normalized by the local font catalogue.
    fn resolve_edit<'a>(
        &'a self,
        id: &str,
        change: &'a RibbonEdit,
    ) -> Result<(&'a RibbonControl, ResolvedEdit<'a>), Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind.is_editor(), INVALID_SCHEMA)?;
        checked(self.can_activate(id), STALE)?;
        let (text, index, source) = match change {
            RibbonEdit::Number(v) => {
                checked(c.kind == RibbonKind::SpinBox, INVALID_SCHEMA)?;
                c.validate_spin(*v)?;
                return Ok((c, ResolvedEdit::Number(*v)));
            }
            RibbonEdit::SelectItem(key) => {
                checked(
                    c.kind == RibbonKind::ComboBox && key_ok(key),
                    INVALID_SCHEMA,
                )?;
                let idx = c.items.iter().position(|v| v.id == *key).ok_or(STALE)?;
                let item = &c.items[idx];
                checked(item.visible && item.enabled, STALE)?;
                (item.label.as_str(), Some(idx), None)
            }
            RibbonEdit::Text(s) => {
                checked(
                    c.kind.is_text_editor() && c.editable != Some(false),
                    INVALID_SCHEMA,
                )?;
                one_line(s, c.max_length.ok_or(INVALID_SCHEMA)?)?;
                if c.kind == RibbonKind::FontComboBox && !s.is_empty() {
                    checked(crate::fonts::valid_family(s), INVALID_SCHEMA)?;
                    let (name, src) = self.fonts.lookup(s).ok_or(OUT_OF_RANGE)?;
                    (name, None, Some(src))
                } else {
                    (s.as_str(), None, None)
                }
            }
        };
        one_line(text, c.max_length.ok_or(INVALID_SCHEMA)?)?;
        checked(
            self.text_bytes - c.text.as_ref().map_or(0, String::len) + text.len() <= MAX_XML_BYTES,
            OUT_OF_RANGE,
        )?;
        Ok((
            c,
            ResolvedEdit::String {
                text,
                index,
                source,
            },
        ))
    }

    /// Side-effect-free validity test for the GUI's focused draft. No control copy,
    /// formatting, foreign callback or font scan occurs while editing.
    pub(crate) fn validate_edit(&self, id: &str, change: &RibbonEdit) -> Result<(), Code> {
        self.resolve_edit(id, change).map(|_| ())
    }

    /// A commit resolves once. A duplicate avoids even cloning the control's
    /// items. An effective change produces one immutable revision and event.
    pub(crate) fn editor_commit(
        &self,
        id: &str,
        change: RibbonEdit,
    ) -> Result<Option<(Self, Value)>, Code> {
        let (prior, resolved) = self.resolve_edit(id, &change)?;
        let c = match resolved {
            ResolvedEdit::Number(v) => {
                if prior.value == Some(v) {
                    return Ok(None);
                }
                let mut c = prior.clone();
                c.values.value = Some(v);
                c
            }
            ResolvedEdit::String {
                text,
                index,
                source,
            } => {
                if prior.text.as_deref() == Some(text)
                    && prior.selected_index == index
                    && prior.font_source == source
                {
                    return Ok(None);
                }
                let mut c = prior.clone();
                c.values.editor.text = Some(text.to_owned());
                c.selected_index = index;
                if c.kind == RibbonKind::FontComboBox {
                    c.values.editor.font_source = source;
                    c.values.editor.font_available = Some(source.is_some());
                }
                c
            }
        };
        let mut next = self.clone();
        next.revision = next.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        let mut evt = json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":c.on_change,
            "on_change":c.on_change,"generation":self.generation,"revision":next.revision,"phase":"commit"});
        match c.kind {
            RibbonKind::SpinBox => evt["value"] = json!(c.value),
            RibbonKind::ComboBox => {
                evt["text"] = json!(c.text);
                evt["selected_index"] = json!(c.selected_index);
                evt["item_id"] = json!(c
                    .selected_index
                    .and_then(|i| c.items.get(i))
                    .map(|item| &item.id));
            }
            RibbonKind::FontComboBox => {
                evt["text"] = json!(c.text);
                evt["font_source"] = json!(c.font_source);
            }
            _ => evt["text"] = json!(c.text),
        }
        next.text_bytes = self.text_bytes - prior.text.as_ref().map_or(0, String::len)
            + c.text.as_ref().map_or(0, String::len);
        Arc::make_mut(&mut next.controls).insert(id.to_owned(), Arc::new(c));
        Ok(Some((next, evt)))
    }
}

#[cfg(test)]
#[path = "ribbon_editors_tests.rs"]
mod tests;
