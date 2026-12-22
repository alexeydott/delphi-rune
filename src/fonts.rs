//! Explicit application-private font registration for projected Rune labels.
//! No OS installation, disk discovery, or per-view re-registration. Restrict the
//! size and number of registrations because their lifetime is the process.
use crate::{Code, BAD_ARGUMENT, INVALID_SCHEMA, OUT_OF_RANGE, STALE};
use std::sync::{Arc, Mutex};

const MAX_FILE: usize = 16 * 1024 * 1024;
const MAX_SUM: usize = 64 * 1024 * 1024;
const MAX_FACES: usize = 32;
struct Face {
    names: Vec<String>,
    data: Arc<[u8]>,
}
struct Registry {
    faces: Vec<Face>,
    sealed: bool,
}
static FONTS: Mutex<Registry> = Mutex::new(Registry { faces: Vec::new(), sealed: false });
/// Registration is locked against the first interactive or offscreen renderer.
pub(super) fn seal() {
    FONTS.lock().unwrap_or_else(|e| e.into_inner()).sealed = true;
}
fn reserved(name: &str) -> bool {
    matches!(name, "inter" | "sans" | "sans-serif" | "serif" | "mono" | "monospace" |
        "system-ui" | "ui-sans-serif" | "ui-serif" | "ui-monospace" | "emoji" | "math" |
        "cursive" | "fantasy" | "fangsong")
}

fn norm(s: &str) -> String {
    s.trim().to_lowercase()
}
pub(super) fn valid_family(s: &str) -> bool {
    !s.is_empty()
        && s.trim() == s
        && s.len() <= 256
        && !s.chars().any(|c| c.is_control() || c == ',')
}
pub(super) fn style(n: &crate::UiNode, size: f32) -> rune::TextStyle {
    let mut t = rune::TextStyle::new(size, 400.);
    if let Some(ref family) = n.font_family {
        if let Some(f) = rune::Family::try_intern(family) {
            t = t.family(f);
        }
    }
    match n.ligatures {
        Some(true) => t.features("'liga' 1"),
        Some(false) => t.features("'liga' 0"),
        None => t,
    }
}
/// The caller owns `len` valid bytes until this synchronous call returns. Only SFNT TTF/OTF single faces are accepted.
pub(super) unsafe fn register(p: *const u8, len: usize, expected: &str) -> Result<(), Code> {
    if p.is_null() || len < 12 || !valid_family(expected) {
        return Err(BAD_ARGUMENT);
    }
    if len > MAX_FILE {
        return Err(OUT_OF_RANGE);
    }
    let bytes = unsafe { std::slice::from_raw_parts(p, len) };
    if !matches!(&bytes[..4], b"\x00\x01\x00\x00" | b"OTTO" | b"true") {
        return Err(INVALID_SCHEMA);
    }
    let expected_key = norm(expected);
    let mut reg = FONTS.lock().map_err(|_| crate::HOST_ERROR)?;
    if let Some(face) = reg.faces.iter().find(|f| f.names.contains(&expected_key)) {
        return if face.data.as_ref() == bytes {
            Ok(())
        } else {
            Err(STALE)
        };
    }
    if reg.sealed || reserved(&expected_key) {
        return Err(STALE);
    }
    // A foreign application registered Rune faces outside this ABI. The public registry counter
    // doesn't expose their names: refuse ambiguous shadowing rather than replace any of them.
    if rune::text::full_faces::count() != reg.faces.len() {
        return Err(STALE);
    }
    if reg.faces.len() >= MAX_FACES || reg.faces.iter().map(|f| f.data.len()).sum::<usize>() + len > MAX_SUM {
        return Err(OUT_OF_RANGE);
    }
    let b: Arc<[u8]> = Arc::from(bytes);
    // Ask the *same* Rune font parser in an isolated collection first. A wrong name or
    // collision therefore never replaces a live face. Do not silently use the UI font.
    let mut probe =
        rune::text::TextSystem::with_config(rune::text::FontConfig::new().system_fonts(false));
    let returned = probe.add_font_bytes(b.clone());
    drop(probe);
    let mut names: Vec<_> = returned.iter().map(|n| norm(n)).collect();
    names.sort();
    names.dedup();
    if !names.contains(&expected_key) || names.is_empty() {
        return Err(INVALID_SCHEMA);
    }
    if names.iter().any(|name| reserved(name))
        || rune::text::installed_families().iter().any(|installed| {
            let n = norm(installed.name());
            names.contains(&n)
        })
    {
        return Err(STALE);
    }
    if reg.faces
        .iter()
        .any(|f| f.names.iter().any(|n| names.contains(n)))
    {
        return Err(STALE);
    }
    if rune::Family::try_intern(expected).is_none() {
        return Err(OUT_OF_RANGE);
    }
    // Even a caller registering unrelated faces concurrently outside the bridge cannot
    // have an existing face replaced: this is Rune's additive, not default Replace, path.
    let (arrived, _) = rune::text::full_faces::add_font_additive_checked(b.clone());
    if !arrived.iter().any(|v| norm(v) == expected_key) {
        return Err(INVALID_SCHEMA);
    }
    reg.faces.push(Face { names, data: b });
    Ok(())
}
