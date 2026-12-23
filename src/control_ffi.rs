// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit versioned, host-owned API for standalone Rune Kit controls.
use crate::{
    call, host_ref, string, Code, RuneHost, BAD_ARGUMENT, BUFFER_SHORT, HOST_ERROR, INVALID_SCHEMA,
    OUT_OF_RANGE,
};
use serde::Deserialize;
use std::ffi::c_char;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Patch {
    pub(crate) generation: u64,
    pub(crate) revision: u64,
    #[serde(deserialize_with = "unique_set")]
    pub(crate) set: serde_json::Map<String, serde_json::Value>,
}
/// Read one immutable widget's descriptor and identity, even when it is hidden.
/// A query (NULL/0) returns the byte count including the terminating NUL. No
/// partial writes occur if the capacity is too small.
/// # Safety
/// Host and NUL-terminated UTF-8 target must be valid; required is a writable,
/// aligned u32 and the optional buffer must have capacity writable bytes.
/// Do not overlap the input, required or buffer memory.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_control_get_v1(
    host: *mut RuneHost,
    target_utf8: *const c_char,
    buffer: *mut c_char,
    capacity: u32,
    required: *mut u32,
) -> Code {
    call(|| {
        if required.is_null() || (buffer.is_null() && capacity != 0) {
            return Err(BAD_ARGUMENT);
        }
        unsafe { *required = 0 };
        let h = unsafe { host_ref(host)? };
        let target = unsafe { string(target_utf8)? };
        let snapshot = h.run(move |s| s.control_snapshot(target))?;
        let data = serde_json::to_vec(&snapshot).map_err(|_| HOST_ERROR)?;
        let n = u32::try_from(data.len() + 1).map_err(|_| OUT_OF_RANGE)?;
        unsafe { *required = n };
        if buffer.is_null() {
            return Ok(());
        }
        if capacity < n {
            return Err(BUFFER_SHORT);
        }
        unsafe {
            std::ptr::copy_nonoverlapping(data.as_ptr(), buffer.cast(), data.len());
            *buffer.add(data.len()) = 0;
        }
        Ok(())
    })
}
/// Quietly apply a validated descriptor patch at an exact generation and
/// revision. Failed validation and stale writes leave all fields unchanged.
/// # Safety
/// Host is live and both strings are readable, NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_control_patch_v1(
    host: *mut RuneHost,
    target_utf8: *const c_char,
    patch_utf8: *const c_char,
) -> Code {
    call(|| {
        let h = unsafe { host_ref(host)? };
        let target = unsafe { string(target_utf8)? };
        let p: Patch =
            serde_json::from_str(&unsafe { string(patch_utf8)? }).map_err(|_| INVALID_SCHEMA)?;
        h.change_if(false, move |s| s.control_patch(&target, p))
    })
}

// Do not collapse duplicate keys in incoming replacements. Parsing directly
// into Value would otherwise turn a contradictory transaction into "last wins".
fn unique_set<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<serde_json::Map<String, serde_json::Value>, D::Error> {
    use serde::de::{Error, MapAccess, SeqAccess, Visitor};
    use serde_json::Value;
    struct Unique(Value);
    impl<'de> Deserialize<'de> for Unique {
        fn deserialize<T: serde::Deserializer<'de>>(d: T) -> Result<Self, T::Error> {
            struct V;
            impl<'de> Visitor<'de> for V {
                type Value = Unique;
                fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                    f.write_str("JSON with unique object keys")
                }
                fn visit_bool<E: Error>(self, v: bool) -> Result<Unique, E> {
                    Ok(Unique(v.into()))
                }
                fn visit_u64<E: Error>(self, v: u64) -> Result<Unique, E> {
                    Ok(Unique(v.into()))
                }
                fn visit_i64<E: Error>(self, v: i64) -> Result<Unique, E> {
                    Ok(Unique(v.into()))
                }
                fn visit_f64<E: Error>(self, v: f64) -> Result<Unique, E> {
                    serde_json::Number::from_f64(v)
                        .map(|v| Unique(Value::Number(v)))
                        .ok_or_else(|| E::custom("nonfinite number"))
                }
                fn visit_str<E: Error>(self, v: &str) -> Result<Unique, E> {
                    Ok(Unique(v.into()))
                }
                fn visit_string<E: Error>(self, v: String) -> Result<Unique, E> {
                    Ok(Unique(v.into()))
                }
                fn visit_unit<E: Error>(self) -> Result<Unique, E> {
                    Ok(Unique(Value::Null))
                }
                fn visit_seq<A: SeqAccess<'de>>(self, mut a: A) -> Result<Unique, A::Error> {
                    let mut out = Vec::new();
                    while let Some(v) = a.next_element::<Unique>()? {
                        out.push(v.0)
                    }
                    Ok(Unique(Value::Array(out)))
                }
                fn visit_map<A: MapAccess<'de>>(self, mut a: A) -> Result<Unique, A::Error> {
                    let mut out = serde_json::Map::new();
                    while let Some(key) = a.next_key::<String>()? {
                        if out.contains_key(&key) {
                            return Err(A::Error::custom("duplicate object key"));
                        }
                        out.insert(key, a.next_value::<Unique>()?.0);
                    }
                    Ok(Unique(Value::Object(out)))
                }
            }
            d.deserialize_any(V)
        }
    }
    match Unique::deserialize(d)?.0 {
        Value::Object(m) => Ok(m),
        _ => Err(D::Error::custom("set must be an object")),
    }
}
