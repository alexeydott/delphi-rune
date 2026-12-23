// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Transactional, non-structural owner updates. A font/geometry patch does not remount Rune keys.
use crate::{
    call, host_ref, model, string, Code, RuneHost, UiNode, INVALID_SCHEMA, OUT_OF_RANGE,
    UNKNOWN_CONTROL,
};
use serde::de::{Error as _, IgnoredAny, SeqAccess, Visitor};
use serde::{Deserialize, Deserializer};
use std::cell::Cell;
use std::collections::{HashMap, HashSet};
use std::ffi::c_char;
use std::fmt;

// Supports a dense scene while bounding the number of individually allocated entries.
// JSON bytes are also bounded by the common bridge string limit before parsing.
const MAX_ENTRIES: usize = 32_768;

// Missing means "leave unchanged". In particular a JSON null must not be silently
// interpreted as a request to leave a field unchanged (or to reset inherited fonts).
fn present<'de, D, T>(d: D) -> Result<Option<T>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    T::deserialize(d).map(Some)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Entry {
    name: String,
    #[serde(default, deserialize_with = "present")]
    x: Option<f32>,
    #[serde(default, deserialize_with = "present")]
    y: Option<f32>,
    #[serde(default, deserialize_with = "present")]
    w: Option<f32>,
    #[serde(default, deserialize_with = "present")]
    h: Option<f32>,
    #[serde(default, deserialize_with = "present")]
    font_size: Option<f32>,
    #[serde(default, deserialize_with = "present")]
    text: Option<String>,
}

impl Entry {
    fn valid(&self) -> bool {
        !self.name.trim().is_empty()
            && !self.name.contains('\0')
            && (self.x.is_some()
                || self.y.is_some()
                || self.w.is_some()
                || self.h.is_some()
                || self.font_size.is_some()
                || self.text.is_some())
            && self.x.is_none_or(model::valid_coordinate)
            && self.y.is_none_or(model::valid_coordinate)
            && self.w.is_none_or(model::valid_extent)
            && self.h.is_none_or(model::valid_extent)
            && self.font_size.is_none_or(model::valid_font_size)
            && !self.text.as_ref().is_some_and(|s| s.contains('\0'))
    }

    fn geometry_differs(&self, n: &UiNode) -> bool {
        self.x.is_some_and(|v| v != n.x)
            || self.y.is_some_and(|v| v != n.y)
            || self.w.is_some_and(|v| v != n.w)
            || self.h.is_some_and(|v| v != n.h)
    }

    fn content_differs(&self, n: &UiNode) -> bool {
        self.font_size.is_some_and(|v| n.font_size != Some(v))
            || self.text.as_ref().is_some_and(|s| n.display_text() != s)
    }

    fn write(self, n: &mut UiNode) {
        if let Some(v) = self.x {
            n.x = v;
        }
        if let Some(v) = self.y {
            n.y = v;
        }
        if let Some(v) = self.w {
            n.w = v;
        }
        if let Some(v) = self.h {
            n.h = v;
        }
        if let Some(v) = self.font_size {
            n.font_size = Some(v);
        }
        if let Some(v) = self.text {
            if n.display_text() != v {
                n.text = Some(v);
            }
        }
    }
}

type Plan = HashMap<String, Entry>;

fn parse(input: &str) -> Result<Plan, Code> {
    struct Batch<'a>(&'a Cell<bool>);
    impl<'de> Visitor<'de> for Batch<'_> {
        type Value = Plan;
        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            write!(f, "an array of up to {MAX_ENTRIES} named layout updates")
        }
        fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Plan, A::Error> {
            let mut plan = Plan::new();
            let mut unique = HashSet::new();
            while plan.len() < MAX_ENTRIES {
                let Some(mut item) = seq.next_element::<Entry>()? else {
                    return Ok(plan);
                };
                if !item.valid() {
                    return Err(A::Error::custom("invalid layout update"));
                }
                // UiNode::prepare uses the same Unicode lowercasing rule for the entire tree;
                // lookup below remains case-sensitive like every bridge owner setter.
                if !unique.insert(item.name.to_lowercase()) {
                    return Err(A::Error::custom("duplicate layout target"));
                }
                let name = std::mem::take(&mut item.name);
                plan.insert(name, item);
            }
            if seq.next_element::<IgnoredAny>()?.is_some() {
                self.0.set(true);
                return Err(A::Error::custom("too many layout updates"));
            }
            Ok(plan)
        }
    }
    let overflow = Cell::new(false);
    let mut de = serde_json::Deserializer::from_str(input);
    let plan = de.deserialize_seq(Batch(&overflow)).map_err(|_| {
        if overflow.get() {
            OUT_OF_RANGE
        } else {
            INVALID_SCHEMA
        }
    })?;
    de.end().map_err(|_| INVALID_SCHEMA)?;
    Ok(plan)
}

#[derive(Default)]
struct Checked {
    found: usize,
    geometry: bool,
    content: bool,
}

fn check(n: &UiNode, plan: &Plan, checked: &mut Checked) -> Result<(), Code> {
    if let Some(e) = plan.get(&n.name) {
        if e.text.is_some() && n.kind != "label" {
            return Err(INVALID_SCHEMA);
        }
        checked.found += 1;
        checked.geometry |= e.geometry_differs(n);
        checked.content |= e.content_differs(n);
    }
    for child in &n.children {
        if checked.found == plan.len() {
            break;
        }
        check(child, plan, checked)?;
    }
    Ok(())
}

fn apply(n: &mut UiNode, plan: &mut Plan) {
    if let Some(e) = plan.remove(&n.name) {
        e.write(n);
    }
    for child in &mut n.children {
        if plan.is_empty() {
            break;
        }
        apply(child, plan);
    }
}

/// Apply a UTF-8 JSON array to existing controls without replacing the tree:
/// `[{"name":"Glyph","x":10,"y":20,"w":48,"h":48,"font_size":32,"text":"1.1"}]`.
/// Only a label accepts text; edits keep their drafts, selection and history.
/// Unspecified fields remain unchanged; explicit null, unknown/duplicate fields,
/// case-folded duplicate names and empty assignments are rejected. Target names
/// match the authored spelling exactly. Model geometry and font-size limits
/// apply. The model owner validates all targets, including hidden descendants,
/// before changing any; neither failed nor idempotent batches publish changes.
/// At most 32,768 entries and 16 MiB UTF-8. An empty array succeeds.
/// # Safety
/// Caller must supply a live host and readable, NUL-terminated UTF-8 JSON.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_layout_v1(
    host: *mut RuneHost,
    json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let mut plan = parse(&unsafe { string(json_utf8)? })?;
        h.change_if(false, move |s| {
            if plan.is_empty() {
                return Ok(false);
            }
            let root = s.tree.as_mut().ok_or(UNKNOWN_CONTROL)?;
            // The serial owner makes these two linear walks one transaction. No n*m
            // rescans, cloned trees, or retained pointers, even for nested targets.
            let mut checked = Checked::default();
            check(root, &plan, &mut checked)?;
            if checked.found != plan.len() {
                return Err(UNKNOWN_CONTROL);
            }
            if !checked.geometry && !checked.content {
                return Ok(false);
            }
            apply(root, &mut plan);
            // The FMX projection caches bounds, not glyphs; fresh label and font
            // state is read from the new snapshot even on a geometry cache hit.
            if checked.geometry {
                s.invalidate_geometry();
            }
            Ok(true)
        })
    })
}
