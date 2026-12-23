// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Content-only batch mutation of rectangle fills in the current desktop SDK.
use super::{
    call, host_ref, string, Code, RuneHost, UiNode, BAD_ARGUMENT, INVALID_SCHEMA, OUT_OF_RANGE,
    UNKNOWN_CONTROL,
};
use std::collections::HashMap;
use std::ffi::c_char;

const MAX_PATCH: usize = 256;
#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct Entry {
    name: String,
    fill: String,
}
struct Target {
    rgba: u32,
    fill: String,
}
type Plan = HashMap<String, Target>;

/// Deserialize at most MAX_PATCH entries. The overall UTF-8 byte limit matches
/// all bridge calls; unlike collecting a Vec first, a large JSON array cannot
/// allocate an unbounded number of per-target Strings or hash entries.
fn parse(input: &str) -> Result<Plan, Code> {
    use serde::de::{Deserializer as _, Error as _, IgnoredAny, SeqAccess, Visitor};
    use std::{cell::Cell, fmt};
    struct List<'a>(&'a Cell<bool>);
    impl<'de> Visitor<'de> for List<'_> {
        type Value = Plan;
        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("up to 256 named rectangle fill assignments")
        }
        fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Plan, A::Error> {
            let mut plan = Plan::new();
            while plan.len() < MAX_PATCH {
                let Some(e) = seq.next_element::<Entry>()? else {
                    return Ok(plan);
                };
                if e.name.is_empty() || e.name.contains('\0') {
                    return Err(A::Error::custom("empty/NUL control name"));
                }
                let rgba = crate::rune_renderer::packed_rgba(&e.fill)
                    .ok_or_else(|| A::Error::custom("invalid rectangle fill"))?;
                if plan.insert(e.name, Target { rgba, fill: e.fill }).is_some() {
                    return Err(A::Error::custom("duplicate control name"));
                }
            }
            if seq.next_element::<IgnoredAny>()?.is_some() {
                self.0.set(true);
                return Err(A::Error::custom("fill patch too large"));
            }
            Ok(plan)
        }
    }
    let overflow = Cell::new(false);
    let mut de = serde_json::Deserializer::from_str(input);
    let plan = de.deserialize_seq(List(&overflow)).map_err(|_| {
        if overflow.get() {
            OUT_OF_RANGE
        } else {
            INVALID_SCHEMA
        }
    })?;
    de.end().map_err(|_| INVALID_SCHEMA)?;
    Ok(plan)
}

/// Borrow disjoint fill fields only; parents and children may appear together.
/// All targets are validated before any field is changed. The single worker
/// walks at most one tree per batch, not two DFS searches per entry.
fn collect<'a>(
    n: &'a mut UiNode,
    plan: &mut Plan,
    out: &mut Vec<(&'a mut Option<String>, String)>,
) -> Result<(), Code> {
    if let Some(target) = plan.remove(&n.name) {
        if n.kind != "rect" {
            return Err(INVALID_SCHEMA);
        }
        if n.fill
            .as_deref()
            .and_then(crate::rune_renderer::packed_rgba)
            != Some(target.rgba)
        {
            out.push((&mut n.fill, target.fill));
        }
    }
    for c in &mut n.children {
        if plan.is_empty() {
            break;
        }
        collect(c, plan, out)?;
    }
    Ok(())
}

/// Atomically set up to 256 named rectangle fills. Colors use #RRGGBB or
/// #RRGGBBAA, straight alpha. Empty/no-change batches are true no-ops.
/// This is a required application export in the matched desktop SDK.
/// A missing target returns UNKNOWN_CONTROL. Invalid color, non-rect target,
/// empty/duplicate name or malformed JSON returns INVALID_SCHEMA. More than
/// 256 assignments returns OUT_OF_RANGE. No geometry invalidation or user event.
/// # Safety
/// Caller supplies a live host and readable, NUL-terminated UTF-8 JSON.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_fill(
    host: *mut RuneHost,
    patch_json_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        if patch_json_utf8.is_null() {
            return Err(BAD_ARGUMENT);
        }
        let mut plan = parse(&unsafe { string(patch_json_utf8)? })?;
        h.change_if(false, move |s| {
            if plan.is_empty() {
                return Ok(false);
            }
            let mut updates = Vec::with_capacity(plan.len());
            collect(
                s.tree.as_mut().ok_or(UNKNOWN_CONTROL)?,
                &mut plan,
                &mut updates,
            )?;
            if !plan.is_empty() {
                return Err(UNKNOWN_CONTROL);
            }
            let changed = !updates.is_empty();
            for (field, fill) in updates {
                *field = Some(fill);
            }
            Ok(changed)
        })
    })
}
