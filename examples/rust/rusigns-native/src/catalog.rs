// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Read the packaged inputs once and bind the sign catalog to the verified font snapshot.
use serde::Deserialize;
use std::{
    collections::{HashMap, HashSet},
    fs::File,
    io::Read,
    path::Path,
    sync::Arc,
};
use windows_sys::Win32::Security::Cryptography::{BCryptHash, BCRYPT_SHA256_ALG_HANDLE};

pub const FAMILY: &str = "RuSignsFont Hybrid";
pub const SIGN_SHA: &str = "236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12";
pub const INTER_SHA: &str = "40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82";
const BINDINGS_SHA: &str = "702e55e1ec0c15d618060195d5323479c5d08d87b81978de277c57adb1b512db";
pub const COUNT: usize = 332;
#[derive(Clone, Deserialize)]
pub struct Entry {
    pub code: String,
    pub pua: u32,
    pub glyph: String,
}
impl Entry {
    pub fn direct(&self) -> char {
        char::from_u32(self.pua).expect("catalog verified")
    }
}
#[derive(Deserialize)]
struct CatalogFile {
    catalog_version: u32,
    ttf_sha256: String,
    ttf_family: String,
    font_style: String,
    sign_count: usize,
    signs: Vec<Entry>,
}
pub struct Catalog {
    pub signs: Vec<Entry>,
    by_code: HashMap<String, usize>,
}
pub fn digest(data: &[u8]) -> Result<String, String> {
    let n: u32 = data
        .len()
        .try_into()
        .map_err(|_| "SHA256 input too large")?;
    let mut out = [0u8; 32];
    // Windows 10+ supplies this SHA-256 pseudo-handle; BCryptHash needs no allocated provider.
    let rc = unsafe {
        BCryptHash(
            BCRYPT_SHA256_ALG_HANDLE,
            std::ptr::null(),
            0,
            data.as_ptr(),
            n,
            out.as_mut_ptr(),
            out.len() as u32,
        )
    };
    if rc != 0 {
        return Err(format!("Windows SHA-256 provider returned {rc:#x}"));
    }
    Ok(out.iter().map(|b| format!("{b:02x}")).collect())
}
fn snapshot(path: &Path, max: usize, exact: Option<(usize, &str)>) -> Result<Vec<u8>, String> {
    let f = File::open(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut data = Vec::new();
    f.take(max as u64 + 1)
        .read_to_end(&mut data)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    if data.is_empty() || data.len() > max {
        return Err(format!("Invalid size: {}", path.display()));
    }
    if let Some((size, sha)) = exact {
        if data.len() != size || digest(&data)? != sha {
            return Err(format!("Wrong font bytes: {}", path.display()));
        }
    }
    Ok(data)
}
fn segments(code: &str) -> Option<Vec<u32>> {
    if code.is_empty() || code.len() > 64 {
        return None;
    }
    code.split('.')
        .map(|s| {
            if s.is_empty() || !s.bytes().all(|b| b.is_ascii_digit()) {
                None
            } else {
                s.parse().ok()
            }
        })
        .collect()
}
impl Catalog {
    pub fn from_bytes(raw: &[u8]) -> Result<Self, String> {
        let c: CatalogFile =
            serde_json::from_slice(raw.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(raw))
                .map_err(|e| format!("Invalid signs-catalog.json: {e}"))?;
        if c.catalog_version != 1
            || c.ttf_family != FAMILY
            || c.ttf_sha256 != SIGN_SHA
            || c.font_style != "Regular"
            || c.sign_count != COUNT
            || c.signs.len() != COUNT
        {
            return Err("Wrong catalog header or fixture size".into());
        }
        let mut cp = HashSet::new();
        let mut keyed = Vec::with_capacity(COUNT);
        for entry in c.signs {
            let code = segments(&entry.code).ok_or("Malformed sign code")?;
            if !cp.insert(entry.pua)
                || !(0xe000..=0xe14b).contains(&entry.pua)
                || entry.glyph != format!("sign_{}", entry.code)
            {
                return Err(format!("Invalid mapping for {}", entry.code));
            }
            keyed.push((code, entry));
        }
        keyed.sort_by(|a, b| a.0.cmp(&b.0));
        let mut by_code = HashMap::with_capacity(COUNT);
        let mut lines = String::new();
        let signs = keyed.into_iter().map(|(_, e)| e).collect::<Vec<_>>();
        use std::fmt::Write;
        for (i, e) in signs.iter().enumerate() {
            if by_code.insert(e.code.clone(), i).is_some() {
                return Err("Duplicate code".into());
            }
            writeln!(lines, "{}:{}:{}", e.code, e.pua, e.glyph).unwrap();
        }
        if digest(lines.as_bytes())? != BINDINGS_SHA {
            return Err("Catalog bindings differ from the verified specimen".into());
        }
        Ok(Self { signs, by_code })
    }
    pub fn parse<'a>(&self, input: &'a str) -> (Vec<usize>, Vec<&'a str>) {
        let mut good = Vec::new();
        let mut bad = Vec::new();
        for token in input.split_whitespace() {
            if let Some(&id) = self.by_code.get(token) {
                good.push(id)
            } else {
                bad.push(token)
            }
        }
        (good, bad)
    }
    pub fn filtered(&self, q: &str) -> Vec<usize> {
        let q = q.trim();
        self.signs
            .iter()
            .enumerate()
            .filter(|(_, e)| e.code.contains(q))
            .map(|(i, _)| i)
            .collect()
    }
}
/// Use the actual registered natural family, not the web page's CSS alias; OS installation is never performed.
pub fn load(dir: &Path) -> Result<Catalog, String> {
    let inter: Arc<[u8]> = snapshot(
        &dir.join("Inter-Regular.ttf"),
        411640,
        Some((411640, INTER_SHA)),
    )?
    .into();
    let assets = dir.join("ru-signs-font");
    let sign: Arc<[u8]> = snapshot(
        &assets.join("RuSignsFont-Regular.ttf"),
        2285192,
        Some((2285192, SIGN_SHA)),
    )?
    .into();
    let catalog = Catalog::from_bytes(&snapshot(
        &assets.join("signs-catalog.json"),
        1024 * 1024,
        None,
    )?)?;
    // This application explicitly owns its Rune text collection from process startup.
    // Replace any fallback face for Inter *only in this process* with the exact packaged bytes.
    for (name, data) in [("Inter", inter), (FAMILY, sign)] {
        let names = rune::text::add_font(data);
        if !names.iter().any(|n| n == name) {
            return Err(format!(
                "Rune did not register the verified {name} family: {names:?}"
            ));
        }
    }
    Ok(catalog)
}
