// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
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
    canonical: String,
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
    let canonical = returned.iter().find(|n| norm(n) == expected_key).cloned().ok_or(INVALID_SCHEMA)?;
    if rune::Family::try_intern(&canonical).is_none() {
        return Err(OUT_OF_RANGE);
    }
    // Even a caller registering unrelated faces concurrently outside the bridge cannot
    // have an existing face replaced: this is Rune's additive, not default Replace, path.
    let (arrived, _) = rune::text::full_faces::add_font_additive_checked(b.clone());
    if !arrived.iter().any(|v| norm(v) == expected_key) {
        return Err(INVALID_SCHEMA);
    }
    reg.faces.push(Face { names, canonical, data: b });
    Ok(())
}

/// Native family names and bridge-owned private registrations. No font files are loaded,
/// installed, or supplied by the markup; this bounded catalogue is sampled once per import.
pub(crate) fn ribbon_families() -> Result<crate::ribbon::FontCatalog, Code> {
    let private: Vec<_> = FONTS.lock().map_err(|_| crate::HOST_ERROR)?.faces.iter()
        .map(|f| (f.canonical.clone(), true)).collect();
    if rune::text::system_fonts_enabled() {
        let installed = rune::text::installed_families();
        crate::ribbon::FontCatalog::from_names(private.into_iter()
            .chain(installed.iter().map(|family| (family.name().to_owned(), false))))
    } else {
        crate::ribbon::FontCatalog::from_names(private)
    }
}

/// Per-transaction font verifier. No shaper, OS-font source, or retained layout
/// is kept in a snapshot. A private registration is matched by its exact bytes;
/// an explicitly named installed family is matched by its actual shaped OpenType
/// family, not by whatever fallback Rune could draw. No font files are copied,
/// installed or downloaded by Ribbon. One Unicode scalar or working ligature.
#[derive(Default)]
pub(crate) struct IconFonts {
    private: Option<rune::text::TextSystem>,
    system: Option<rune::text::TextSystem>,
    loaded_private: std::collections::BTreeSet<String>,
    loaded_system: std::collections::BTreeSet<String>,
    verified: std::collections::BTreeMap<(String, String), (String, rune::Family)>,
}
impl IconFonts {
    pub(crate) fn resolve(&mut self, family: &str, glyph: &str) -> Result<(String, rune::Family), Code> {
        if !valid_family(family) || glyph.is_empty() || glyph.len() > 96
            || glyph.chars().count() > 24 || glyph.chars().any(|c| c.is_control() || c.is_whitespace()) {
            return Err(INVALID_SCHEMA);
        }
        let key = norm(family);
        if reserved(&key) {return Err(INVALID_SCHEMA);}
        let cache_key = (key.clone(), glyph.to_string());
        if let Some(ok) = self.verified.get(&cache_key) {return Ok(ok.clone());}
        let private = {
            let registry = FONTS.lock().map_err(|_| crate::HOST_ERROR)?;
            registry.faces.iter().find(|f| f.names.contains(&key)).map(|f| (f.canonical.clone(), f.data.clone()))
        };
        let (canonical, private_bytes, probe) = if let Some((canonical, bytes)) = private {
            let probe = self.private.get_or_insert_with(|| rune::text::TextSystem::with_config(
                rune::text::FontConfig::new().system_fonts(false)
            ));
            if self.loaded_private.insert(canonical.clone()) && probe.add_font_bytes(bytes.clone()).is_empty() {
                return Err(INVALID_SCHEMA);
            }
            (canonical, Some(bytes), probe)
        } else {
            if !rune::text::system_fonts_enabled() {return Err(INVALID_SCHEMA);}
            // installed_families is the cached native enumeration (DirectWrite
            // on Windows, fontconfig on Linux). Never treat user input as a path.
            let name=rune::text::installed_families().iter().find(|f|norm(f.name())==key).ok_or(INVALID_SCHEMA)?.name();
            if !self.loaded_system.contains(name) && self.loaded_system.len() >= MAX_FACES {return Err(OUT_OF_RANGE);}
            self.loaded_system.insert(name.to_string());
            let probe=self.system.get_or_insert_with(||rune::text::TextSystem::with_config(
                rune::text::FontConfig::new().system_fonts(true)
            ));
            (name.to_owned(), None, probe)
        };
        let face = rune::Family::try_intern(&canonical).ok_or(OUT_OF_RANGE)?;
        let style = rune::TextStyle::new(24., 400.).family(face).features("'liga' 1");
        let layout = probe.layout_rich(glyph, &[], style, 1., None);
        let mut count = 0;
        for line in layout.lines() {
            for run in line.glyph_runs() {
                let font = run.run().font();
                // Rune's FontBlob::from_arc_slice preserves our Arc's allocation.
                // Pointer + length comparison is constant-time even for large fonts.
                if let Some(bytes) = &private_bytes {
                    if font.index != 0 || !std::ptr::eq::<[u8]>(font.blob.as_ref(), bytes.as_ref()) {
                        return Err(INVALID_SCHEMA);
                    }
                }
                for g in run.glyphs() {
                    count += 1;
                    if g.id == 0 || count > 1 {return Err(INVALID_SCHEMA);}
                }
            }
        }
        if count != 1 {return Err(INVALID_SCHEMA);}
        if private_bytes.is_none() {
            // With exactly one visible glyph, this is its OpenType family from
            // the shaped face blob, not a catalog lookup of the requested name.
            let actual=rune::text::resolved_family_of(&rune::text::TextLayout::Single(layout)).ok_or(INVALID_SCHEMA)?;
            if norm(&actual)!=key {return Err(INVALID_SCHEMA);}
        }
        let out=(canonical,face);
        self.verified.insert(cache_key,out.clone());
        Ok(out)
    }
}
