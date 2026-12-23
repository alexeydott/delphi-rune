// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A deliberately narrow input envelope for a memory-backed, video-only OS player.
//! Inspect local containers, not the AVC bitstream; codecs report decoding errors.
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE};
use std::ops::Range;
const BAD: Code = INVALID_SCHEMA;
#[derive(Clone, Copy)]
struct Atom<'a> {
    k: &'a [u8],
    p: &'a [u8],
    at: usize,
    base: usize,
}
fn u32b(v: &[u8], i: usize) -> Result<u32, Code> {
    v.get(i..i + 4)
        .ok_or(BAD)?
        .try_into()
        .map(u32::from_be_bytes)
        .map_err(|_| BAD)
}
fn u64b(v: &[u8], i: usize) -> Result<u64, Code> {
    v.get(i..i + 8)
        .ok_or(BAD)?
        .try_into()
        .map(u64::from_be_bytes)
        .map_err(|_| BAD)
}
fn u16b(v: &[u8], i: usize) -> Result<u16, Code> {
    v.get(i..i + 2)
        .ok_or(BAD)?
        .try_into()
        .map(u16::from_be_bytes)
        .map_err(|_| BAD)
}
fn atoms(v: &[u8], base: usize) -> Result<Vec<Atom<'_>>, Code> {
    let mut at = 0;
    let mut r = Vec::new();
    while at < v.len() {
        let a = &v[at..];
        let k = a.get(4..8).ok_or(BAD)?;
        let mut h = 8;
        let size = match u32b(a, 0)? {
            0 => a.len(),
            1 => {
                h = 16;
                usize::try_from(u64b(a, 8)?).map_err(|_| OUT_OF_RANGE)?
            }
            n => n as usize,
        };
        if size < h || size > a.len() {
            return Err(BAD);
        }
        if r.len() >= 16_384 {
            return Err(OUT_OF_RANGE);
        }
        r.push(Atom {
            k,
            p: &a[h..size],
            at: base + at,
            base: base + at + h,
        });
        at += size;
    }
    Ok(r)
}
fn one<'a>(list: &[Atom<'a>], k: &[u8]) -> Result<Atom<'a>, Code> {
    let mut o = list.iter().filter(|x| x.k == k);
    let a = *o.next().ok_or(BAD)?;
    if o.next().is_some() {
        Err(BAD)
    } else {
        Ok(a)
    }
}
fn scope<'a>(a: Atom<'a>, allowed: &[&[u8]]) -> Result<Vec<Atom<'a>>, Code> {
    let v = atoms(a.p, a.base)?;
    if v.iter().any(|a| !allowed.contains(&a.k)) {
        Err(BAD)
    } else {
        Ok(v)
    }
}
fn full(a: Atom<'_>) -> Result<(), Code> {
    if u32b(a.p, 0)? == 0 {
        Ok(())
    } else {
        Err(BAD)
    }
}
fn inside(pos: u64, data: &[Range<usize>]) -> bool {
    usize::try_from(pos).ok().is_some_and(|p| {
        let i = data.partition_point(|r| r.end <= p);
        data.get(i).is_some_and(|r| r.contains(&p))
    })
}
fn table(a: Atom<'_>, width: usize) -> Result<usize, Code> {
    full(a)?;
    let n = u32b(a.p, 4)? as usize;
    if n == 0 || a.p.len() - 8 != n.checked_mul(width).ok_or(BAD)? {
        return Err(BAD);
    }
    Ok(n)
}
fn check_track(
    track: Atom<'_>,
    data: &[Range<usize>],
    bytes: usize,
    strip: &mut Vec<usize>,
) -> Result<bool, Code> {
    let tr = scope(track, &[b"tkhd", b"edts", b"mdia", b"udta", b"free"])?;
    strip.extend(tr.iter().filter(|a| a.k == b"udta").map(|a| a.at + 4));
    let md = scope(
        one(&tr, b"mdia")?,
        &[b"mdhd", b"hdlr", b"minf", b"elng", b"free"],
    )?;
    let h = one(&md, b"hdlr")?;
    let video = match h.p.get(8..12) {
        Some(b"vide") => true,
        Some(b"soun") => false,
        _ => return Err(BAD),
    };
    let mi = scope(
        one(&md, b"minf")?,
        &[b"vmhd", b"smhd", b"dinf", b"stbl", b"free"],
    )?;
    let di = scope(one(&mi, b"dinf")?, &[b"dref", b"free"])?;
    let dr = one(&di, b"dref")?;
    full(dr)?;
    let n = u32b(dr.p, 4)? as usize;
    let refs = atoms(&dr.p[8..], dr.base + 8)?;
    if n == 0 || n != refs.len() || !refs.iter().all(|a| a.k == b"url " && a.p == [0, 0, 0, 1]) {
        return Err(BAD);
    }
    let st = scope(
        one(&mi, b"stbl")?,
        &[
            b"stsd", b"stts", b"ctts", b"stss", b"stsc", b"stsz", b"stco", b"co64", b"sdtp",
            b"sgpd", b"sbgp", b"free",
        ],
    )?;
    let sd = one(&st, b"stsd")?;
    full(sd)?;
    let d = u32b(sd.p, 4)? as usize;
    let es = atoms(&sd.p[8..], sd.base + 8)?;
    if d == 0 || d != es.len() {
        return Err(BAD);
    }
    for e in es {
        let rf = u16b(e.p, 6)? as usize;
        if rf == 0 || rf > n {
            return Err(BAD);
        }
        if video {
            if !(e.k == b"avc1" || e.k == b"avc3") {
                return Err(BAD);
            }
            let w = u16b(e.p, 24)? as u32;
            let h = u16b(e.p, 26)? as u32;
            if w == 0 || h == 0 || w > 4096 || h > 4096 || w * h > 8_388_608 {
                return Err(OUT_OF_RANGE);
            }
            let children = atoms(e.p.get(78..).ok_or(BAD)?, e.base + 78)?;
            let config = one(&children, b"avcC")?;
            if config.p.len() < 7 || config.p[0] != 1 {
                return Err(BAD);
            }
        } else if e.k != b"mp4a" {
            return Err(BAD);
        }
    }
    let sizes = one(&st, b"stsz")?;
    full(sizes)?;
    let size = u32b(sizes.p, 4)? as usize;
    let count = u32b(sizes.p, 8)? as usize;
    if count == 0 || count > bytes {
        return Err(BAD);
    }
    let total = if size == 0 {
        if sizes.p.len() - 12 != count.checked_mul(4).ok_or(BAD)? {
            return Err(BAD);
        }
        sizes.p[12..].chunks_exact(4).try_fold(0usize, |s, b| {
            let z = u32b(b, 0)? as usize;
            if z == 0 {
                return Err(BAD);
            }
            s.checked_add(z).ok_or(BAD)
        })?
    } else {
        if sizes.p.len() != 12 {
            return Err(BAD);
        }
        size.checked_mul(count).ok_or(BAD)?
    };
    if total > bytes {
        return Err(BAD);
    }
    let mut offsets = st.iter().filter(|a| a.k == b"stco" || a.k == b"co64");
    let off = *offsets.next().ok_or(BAD)?;
    if offsets.next().is_some() {
        return Err(BAD);
    }
    let width = if off.k == b"stco" { 4 } else { 8 };
    let chunks = table(off, width)?;
    for v in off.p[8..].chunks_exact(width) {
        let p = if width == 4 {
            u64::from(u32b(v, 0)?)
        } else {
            u64b(v, 0)?
        };
        if !inside(p, data) {
            return Err(BAD);
        }
    }
    let sc = one(&st, b"stsc")?;
    let _ = table(sc, 12)?;
    let mut previous = 0;
    for v in sc.p[8..].chunks_exact(12) {
        let first = u32b(v, 0)? as usize;
        let per = u32b(v, 4)? as usize;
        let ix = u32b(v, 8)? as usize;
        if first <= previous
            || first > chunks
            || (previous == 0 && first != 1)
            || per == 0
            || per > count
            || ix == 0
            || ix > d
        {
            return Err(BAD);
        }
        previous = first;
    }
    let ts = one(&st, b"stts")?;
    let _ = table(ts, 8)?;
    let samples = ts.p[8..]
        .chunks_exact(8)
        .try_fold(0u64, |sum, v| u32b(v, 0).map(|n| sum + u64::from(n)))?;
    if samples != count as u64 {
        return Err(BAD);
    }
    Ok(video)
}
/// Neutralize uninterpreted metadata in the playback copy, preserving all sample offsets.
pub(super) fn local_video(bytes: &mut [u8]) -> Result<(), Code> {
    let roots = atoms(bytes, 0)?;
    if roots.first().is_none_or(|a| a.k != b"ftyp")
        || roots.iter().any(|a| {
            ![b"ftyp", b"moov", b"mdat", b"free", b"skip", b"wide"]
                .iter()
                .any(|k| a.k == *k)
        })
    {
        return Err(BAD);
    }
    let f = one(&roots, b"ftyp")?;
    if f.p.len() < 8 || (f.p.len() - 8) % 4 != 0 {
        return Err(BAD);
    }
    let brands = std::iter::once(&f.p[..4]).chain(f.p[8..].chunks_exact(4));
    if !brands.into_iter().any(|s| {
        s == b"isom"
            || s == b"mp41"
            || s == b"mp42"
            || s == b"avc1"
            || (s.starts_with(b"iso") && s[3].is_ascii_digit())
    }) {
        return Err(BAD);
    }
    let data: Vec<_> = roots
        .iter()
        .filter(|a| a.k == b"mdat" && !a.p.is_empty())
        .map(|a| a.base..a.base + a.p.len())
        .collect();
    let media: usize = data.iter().map(|r| r.len()).sum();
    if media == 0 {
        return Err(BAD);
    }
    let mo = scope(one(&roots, b"moov")?, &[b"mvhd", b"trak", b"udta", b"free"])?;
    let mut strip: Vec<_> = mo
        .iter()
        .filter(|a| a.k == b"udta")
        .map(|a| a.at + 4)
        .collect();
    let mut video = 0;
    for tr in mo.iter().filter(|a| a.k == b"trak") {
        video += usize::from(check_track(*tr, &data, media, &mut strip)?)
    }
    if video != 1 {
        return Err(BAD);
    }
    for start in strip {
        bytes[start..start + 4].copy_from_slice(b"free")
    }
    Ok(())
}
