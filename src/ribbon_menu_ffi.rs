// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit deferred owner-menu offer/claim/reply/finish. The ordinary Ribbon
//! API never manufactures provider callbacks from a model query or import.
use crate::ribbon::owner_menu::{Declaration,Profile};
use crate::{
    call, host_ref, Code, RuneHost, BAD_ARGUMENT, BUFFER_SHORT, BUSY, INVALID_SCHEMA, OUT_OF_RANGE,
    STALE,
};
use serde::{
    de::{self, SeqAccess, Visitor},
    Deserialize, Deserializer,
};
use std::{
    ffi::{c_char, CStr},
    fmt,
};
const LIMIT: usize = crate::ribbon::MAX_XML_BYTES;
const MAX_PROVIDERS: usize = 4096;
const MAX_OFFER: usize = 65536;
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Provider {
    id: String,
    provider: u64,
    #[serde(default)]
    profile: Profile,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Providers {
    #[serde(deserialize_with = "bounded_providers")]
    providers: Vec<Provider>,
}
fn bounded_providers<'de, D: Deserializer<'de>>(d: D) -> Result<Vec<Provider>, D::Error> {
    struct V;
    impl<'de> Visitor<'de> for V {
        type Value = Vec<Provider>;
        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("a bounded array of menu provider declarations")
        }
        fn visit_seq<A: SeqAccess<'de>>(self, mut a: A) -> Result<Self::Value, A::Error> {
            let mut out = Vec::new();
            while let Some(p) = a.next_element::<Provider>()? {
                if out.len() >= MAX_PROVIDERS || p.id.len() > 256 || p.provider == 0 {
                    return Err(de::Error::custom(
                        "invalid menu provider or declaration limit",
                    ));
                }
                out.push(p);
            }
            Ok(out)
        }
    }
    d.deserialize_seq(V)
}
unsafe fn text(p: *const c_char) -> Result<String, Code> {
    if p.is_null() {
        return Err(BAD_ARGUMENT);
    }
    let b = unsafe { CStr::from_ptr(p) }.to_bytes();
    if b.len() > LIMIT {
        return Err(OUT_OF_RANGE);
    }
    std::str::from_utf8(b)
        .map(str::to_owned)
        .map_err(|_| crate::BAD_UTF8)
}
fn declarations(s: &str) -> Result<Vec<Declaration>, Code> {
    let p: Providers = serde_json::from_str(s).map_err(|_| INVALID_SCHEMA)?;
    Ok(p.providers
        .into_iter()
        .map(|v| Declaration {
            id: v.id,
            provider: v.provider,
            profile: v.profile,
        })
        .collect())
}
fn owner_turn() -> Result<(), Code> {
    if crate::host::in_callback() {
        Err(BUSY)
    } else {
        Ok(())
    }
}
/// Opt in to one managed Ribbon mount per host. The registered XML controls
/// must be genuine empty ordinary Menu nodes. Registration is generation and
/// revision fenced and does not call a provider. Reimport retires registration.
/// # Safety
/// Live host and readable NUL-terminated UTF-8 inputs; serialize host lifecycle.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_menu_register_v1(
    host: *mut RuneHost,
    target_utf8: *const c_char,
    generation: u64,
    revision: u64,
    declarations_utf8: *const c_char,
) -> Code {
    call(|| {
        owner_turn()?;
        let h = unsafe { host_ref(host)? };
        let target = unsafe { text(target_utf8)? };
        let d = declarations(&unsafe { text(declarations_utf8)? })?;
        h.menu_register(target, generation, revision, d)
    })
}
/// Reserve/read one inert, bounded offer on the native owner thread. NULL/0
/// queries the same reservation; `required=0` means no work. BUFFER_SHORT
/// leaves buffer untouched and preserves the offer until claim/expiry.
/// # Safety
/// Live host; required writable; buffer writable for capacity bytes and not
/// overlapping required or any other argument. No foreign callbacks are run.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_menu_next_v1(
    host: *mut RuneHost,
    buffer: *mut c_char,
    capacity: u32,
    required: *mut u32,
) -> Code {
    call(|| {
        if required.is_null() || (buffer.is_null() && capacity != 0) {
            return Err(BAD_ARGUMENT);
        }
        unsafe {
            *required = 0;
        }
        owner_turn()?;
        let h = unsafe { host_ref(host)? };
        let Some(offer) = h.menu_next()? else {
            return Ok(());
        };
        let s = serde_json::to_string(&offer).map_err(|_| crate::HOST_ERROR)?;
        if s.len() >= MAX_OFFER {
            return Err(OUT_OF_RANGE);
        }
        let n = (s.len() + 1) as u32;
        unsafe {
            *required = n;
        }
        if buffer.is_null() {
            return Ok(());
        }
        if capacity < n {
            return Err(BUFFER_SHORT);
        }
        unsafe {
            std::ptr::copy_nonoverlapping(s.as_ptr(), buffer.cast::<u8>(), s.len());
            *buffer.add(s.len()) = 0;
        }
        Ok(())
    })
}
/// Claim the exact live, unexpired offer immediately before calling its weak,
/// validated source receiver on the owner UI thread. `accept=0` explicitly drops
/// a missing/vetoed receiver and never invokes a source callback. No replay.
/// # Safety
/// Live host. On accepted claim, call Finish exactly once even on exception.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_menu_claim_v1(
    host: *mut RuneHost,
    ticket: u64,
    accept: u32,
) -> Code {
    call(|| {
        if ticket == 0 || accept > 1 {
            return Err(BAD_ARGUMENT);
        }
        owner_turn()?;
        let h = unsafe { host_ref(host)? };
        let claimed = h.menu_claim(ticket, accept != 0)?;
        if accept != 0 && !claimed {
            Err(STALE)
        } else {
            Ok(())
        }
    })
}
/// Prepare a single complete, bounded ordinary menu contents fragment for the
/// exact claimed Requested offer. XML root is `menuContents`; nested lazy menus
/// are declared separately using the same provider JSON. No publication until
/// the owner successfully finishes; invalid/empty content never opens old rows.
/// # Safety
/// Live host; readable NUL-terminated UTF-8 strings; exact owner callback turn.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_menu_reply_v1(
    host: *mut RuneHost,
    ticket: u64,
    contents_xml_utf8: *const c_char,
    nested_declarations_utf8: *const c_char,
) -> Code {
    call(|| {
        if ticket == 0 {
            return Err(BAD_ARGUMENT);
        }
        owner_turn()?;
        let h = unsafe { host_ref(host)? };
        let xml = unsafe { text(contents_xml_utf8)? };
        let nested = declarations(&unsafe { text(nested_declarations_utf8)? })?;
        h.menu_reply(ticket, xml, nested)
    })
}
/// End the exact owner callback turn. A successful Requested response publishes
/// only if its complete input, model, branch and receiver lease are still live.
/// A source action error is not retried. Closing/destroying a host is forbidden
/// during its outstanding claimed owner turn; terminal detach cannot revive it.
/// # Safety
/// Live host, owner UI thread, exact claimed ticket.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_ribbon_menu_finish_v1(
    host: *mut RuneHost,
    ticket: u64,
    success: u32,
) -> Code {
    call(|| {
        if ticket == 0 || success > 1 {
            return Err(BAD_ARGUMENT);
        }
        owner_turn()?;
        unsafe { host_ref(host)? }.menu_finish(ticket, success != 0)
    })
}
