// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Transaction-local validation and bounded rasterization for private Ribbon icons.
use super::{check_prolog, checked};
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE};
use roxmltree::{Document, Node, ParsingOptions};
use serde::{Deserialize, Serialize, Serializer};
use std::collections::BTreeMap;
use std::sync::Arc;

const MAX_SVG: usize = 64 * 1024;
const MAX_UNIQUE_SOURCE_BYTES: usize = 512 * 1024;
const MAX_UNIQUE_RASTERS: usize = 128;
const MAX_UNIQUE_PIXELS: u64 = 128 * 96 * 96;
// Every placement still serializes its source in readback. Cap the expanded
// source independently of the shared prepared-raster budget, including hex.
const MAX_EXPANDED_SOURCE_BYTES: usize = 1024 * 1024;
const SIDE: u32 = 96;
const SVG_NS: &str = "http://www.w3.org/2000/svg";
const XLINK: &str = "http://www.w3.org/1999/xlink";

#[derive(Clone, Debug, Serialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub(crate) enum RibbonIcon {
    Font {
        family: String,
        glyph: String,
        #[serde(skip)]
        face: rune::Family,
    },
    Png {
        #[serde(serialize_with = "serialize_svg")]
        png: Arc<str>,
        #[serde(skip)]
        raster: crate::image::Raster,
    },
    Svg {
        #[serde(serialize_with = "serialize_svg")]
        svg: Arc<str>,
        #[serde(skip)]
        raster: crate::image::Raster,
    },
}
fn serialize_svg<S: Serializer>(s: &str, ser: S) -> Result<S::Ok, S::Error> {
    ser.serialize_str(s)
}
// The private family registry is immutable per registered family. Raster output
// for an identical source is immutable once validated. Compare neither GPU ids
// nor multi-kilobyte pixel buffers on an unrelated state change.
impl PartialEq for RibbonIcon {
    fn eq(&self, rhs: &Self) -> bool {
        match (self, rhs) {
            (
                Self::Font {
                    family: a,
                    glyph: b,
                    ..
                },
                Self::Font {
                    family: c,
                    glyph: d,
                    ..
                },
            ) => a == c && b == d,
            (Self::Png { png: a, .. }, Self::Png { png: b, .. }) => Arc::ptr_eq(a, b) || a == b,
            (Self::Svg { svg: a, .. }, Self::Svg { svg: b, .. }) => Arc::ptr_eq(a, b) || a == b,
            _ => false,
        }
    }
}
impl Eq for RibbonIcon {}

#[derive(Clone, Debug, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
pub(crate) enum IconInput {
    Font { family: String, glyph: String },
    Svg { svg: String },
    Png { png: String },
}
impl IconInput {
    pub(super) fn xml(n: Node<'_, '_>) -> Result<Option<Self>, Code> {
        match (
            n.attribute("imageFont"),
            n.attribute("imageGlyph"),
            n.attribute("imageSvg"),
            n.attribute("imagePng"),
        ) {
            (None, None, None, None) => Ok(None),
            (Some(family), Some(glyph), None, None) => Ok(Some(Self::Font {
                family: family.into(),
                glyph: glyph.into(),
            })),
            (None, None, None, Some(png)) => Ok(Some(Self::Png { png: png.into() })),
            (None, None, Some(svg), None) => Ok(Some(Self::Svg { svg: svg.into() })),
            _ => Err(INVALID_SCHEMA),
        }
    }
}

/// Strict, portable vector subset: geometry, gradients, clipping, masks and local
/// <use> fragments. Embedded images, stylesheets, text fonts, scripting, external
/// URLs, foreign namespaces and processing instructions aren't icon sources.
/// The Rune SVG compiler then enforces geometry/CSS/paint/work/allocation budgets.
fn check_vector(source: &str) -> Result<(), Code> {
    check_prolog(source)?;
    let doc = Document::parse_with_options(
        source,
        ParsingOptions {
            allow_dtd: false,
            nodes_limit: 2048,
            entity_resolver: None,
        },
    )
    .map_err(|_| INVALID_SCHEMA)?;
    let root = doc.root_element();
    let ns = root.tag_name().namespace();
    checked(
        matches!(ns, None | Some(SVG_NS)) && root.tag_name().name() == "svg",
        INVALID_SCHEMA,
    )?;
    for n in doc.descendants() {
        checked(!n.is_pi(), INVALID_SCHEMA)?;
        if !n.is_element() {
            continue;
        }
        checked(
            n.tag_name().namespace() == ns
                && matches!(
                    n.tag_name().name(),
                    "svg"
                        | "g"
                        | "path"
                        | "rect"
                        | "circle"
                        | "ellipse"
                        | "line"
                        | "polyline"
                        | "polygon"
                        | "defs"
                        | "linearGradient"
                        | "radialGradient"
                        | "stop"
                        | "clipPath"
                        | "mask"
                        | "symbol"
                        | "use"
                        | "title"
                        | "desc"
                ),
            INVALID_SCHEMA,
        )?;
        for a in n.attributes() {
            let name = a.name();
            let v = a.value().trim();
            checked(
                a.namespace().is_none() || (a.namespace() == Some(XLINK) && name == "href"),
                INVALID_SCHEMA,
            )?;
            checked(
                !name.to_ascii_lowercase().starts_with("on") && !v.contains(['\\', '@']),
                INVALID_SCHEMA,
            )?;
            if name == "href" {
                checked(local_fragment(v), INVALID_SCHEMA)?;
            }
            // CSS function spelling is case-insensitive. Only local fragment
            // references are accepted. CSS comments/escapes/imports are not needed
            // for icon attributes; no resource resolution is delegated to the OS.
            let lower = v.to_ascii_lowercase();
            checked(
                !lower.contains("/*")
                    && !lower.contains("://")
                    && !lower.contains("data:")
                    && !lower.contains("file:"),
                INVALID_SCHEMA,
            )?;
            let mut s = lower.as_str();
            while let Some((_, tail)) = s.split_once("url(") {
                let (arg, rest) = tail.split_once(')').ok_or(INVALID_SCHEMA)?;
                let arg = arg.trim();
                let arg = arg
                    .strip_prefix('\'')
                    .and_then(|v| v.strip_suffix('\''))
                    .or_else(|| arg.strip_prefix('"').and_then(|v| v.strip_suffix('"')))
                    .unwrap_or(arg);
                checked(local_fragment(arg), INVALID_SCHEMA)?;
                s = rest;
            }
        }
    }
    Ok(())
}
fn local_fragment(s: &str) -> bool {
    s.strip_prefix('#').is_some_and(|id| {
        !id.is_empty()
            && id
                .chars()
                .all(|c| c.is_alphanumeric() || matches!(c, '_' | '-' | '.' | ':'))
    })
}

#[derive(Default)]
pub(crate) struct IconAssets {
    unique_count: usize,
    unique_bytes: usize,
    unique_pixels: u64,
    expanded_bytes: usize,
    png: BTreeMap<Arc<str>, crate::image::Raster>,
    // Source-keyed reuse lasts only for this batch (no global pixel/source cache).
    svg: BTreeMap<Arc<str>, crate::image::Raster>,
    // All old sources, including controls/entries replaced by this patch.
    // They are trusted immutable rasters, not charged to the final model
    // until keep() or prepare() encounters its first surviving reference.
    old_png: BTreeMap<Arc<str>, crate::image::Raster>,
    old_svg: BTreeMap<Arc<str>, crate::image::Raster>,
    fonts: crate::fonts::IconFonts,
}
impl IconAssets {
    // Charge every reference's wire source bytes, even on an exact cache hit.
    // The separate unique budget limits actual source storage, pixels and work.
    fn reserve_reference(&mut self, n: usize) -> Result<(), Code> {
        checked(
            n <= MAX_EXPANDED_SOURCE_BYTES - self.expanded_bytes,
            OUT_OF_RANGE,
        )?;
        self.expanded_bytes += n;
        Ok(())
    }
    fn reserve_unique(&mut self, n: usize, area: u64) -> Result<(), Code> {
        checked(
            n <= MAX_SVG
                && self.unique_count < MAX_UNIQUE_RASTERS
                && n <= MAX_UNIQUE_SOURCE_BYTES - self.unique_bytes
                && area <= MAX_UNIQUE_PIXELS - self.unique_pixels,
            OUT_OF_RANGE,
        )?;
        self.unique_count += 1;
        self.unique_bytes += n;
        self.unique_pixels += area;
        Ok(())
    }
    pub(crate) fn seed(&mut self, icon: &RibbonIcon) {
        match icon {
            RibbonIcon::Svg { svg, raster } => {
                self.old_svg
                    .entry(svg.clone())
                    .or_insert_with(|| raster.clone());
            }
            RibbonIcon::Png { png, raster } => {
                self.old_png
                    .entry(png.clone())
                    .or_insert_with(|| raster.clone());
            }
            RibbonIcon::Font { .. } => {}
        }
    }
    pub(crate) fn keep(&mut self, icon: &RibbonIcon) -> Result<(), Code> {
        match icon {
            RibbonIcon::Svg { svg, raster } => {
                self.reserve_reference(svg.len())?;
                if !self.svg.contains_key(svg.as_ref()) {
                    self.reserve_unique(svg.len(), u64::from(SIDE).pow(2))?;
                    self.svg.insert(svg.clone(), raster.clone());
                }
            }
            RibbonIcon::Png { png, raster } => {
                self.reserve_reference(png.len())?;
                if !self.png.contains_key(png.as_ref()) {
                    self.reserve_unique(png.len() / 2, raster.area())?;
                    self.png.insert(png.clone(), raster.clone());
                }
            }
            RibbonIcon::Font { .. } => {}
        }
        Ok(())
    }
    fn png(&mut self, mut hex: String) -> Result<RibbonIcon, Code> {
        checked(hex.len() <= MAX_SVG * 2, OUT_OF_RANGE)?;
        checked(
            hex.len() >= 48
                && hex.len().is_multiple_of(2)
                && hex.bytes().all(|v| v.is_ascii_hexdigit()),
            INVALID_SCHEMA,
        )?;
        hex.make_ascii_lowercase();
        // The entire admitted byte string is one PNG, not a path, data URI
        // or a valid image followed by unrelated ignored data.
        checked(hex.ends_with("0000000049454e44ae426082"), INVALID_SCHEMA)?;
        checked(
            hex.starts_with("89504e470d0a1a0a0000000d49484452"),
            INVALID_SCHEMA,
        )?;
        let w = u32::from_str_radix(&hex[32..40], 16).map_err(|_| INVALID_SCHEMA)?;
        let h = u32::from_str_radix(&hex[40..48], 16).map_err(|_| INVALID_SCHEMA)?;
        checked(
            (1..=256).contains(&w) && (1..=256).contains(&h),
            OUT_OF_RANGE,
        )?;
        self.reserve_reference(hex.len())?;
        if let Some((source, raster)) = self.png.get_key_value(hex.as_str()) {
            return Ok(RibbonIcon::Png {
                png: source.clone(),
                raster: raster.clone(),
            });
        }
        self.reserve_unique(hex.len() / 2, u64::from(w) * u64::from(h))?;
        if let Some((png, raster)) = self.old_png.get_key_value(hex.as_str()) {
            self.png.insert(png.clone(), raster.clone());
            return Ok(RibbonIcon::Png {
                png: png.clone(),
                raster: raster.clone(),
            });
        }
        // A PNG decoder can legally stop at the first IEND. Reject any bytes
        // after that chunk even if a second terminal chunk was appended. No
        // chunk payload is interpreted or expanded by this length-only walk.
        let mut bytes = Vec::with_capacity(hex.len() / 2);
        for at in (0..hex.len()).step_by(2) {
            bytes.push(u8::from_str_radix(&hex[at..at + 2], 16).map_err(|_| INVALID_SCHEMA)?);
        }
        let mut off = 8usize;
        loop {
            let head = bytes.get(off..off + 8).ok_or(INVALID_SCHEMA)?;
            let n = u32::from_be_bytes(head[..4].try_into().map_err(|_| INVALID_SCHEMA)?) as usize;
            let end = off
                .checked_add(12)
                .and_then(|v| v.checked_add(n))
                .ok_or(INVALID_SCHEMA)?;
            checked(end <= bytes.len(), INVALID_SCHEMA)?;
            if &head[4..8] == b"IEND" {
                checked(n == 0 && end == bytes.len(), INVALID_SCHEMA)?;
                break;
            }
            off = end;
        }
        let raster = crate::image::decode(&bytes)?;
        let png: Arc<str> = hex.into();
        self.png.insert(png.clone(), raster.clone());
        Ok(RibbonIcon::Png { png, raster })
    }
    pub(crate) fn prepare(
        &mut self,
        input: IconInput,
        old: Option<&RibbonIcon>,
    ) -> Result<RibbonIcon, Code> {
        match input {
            IconInput::Png { png } => self.png(png),
            IconInput::Font { family, glyph } => {
                if let Some(
                    icon @ RibbonIcon::Font {
                        family: f,
                        glyph: g,
                        ..
                    },
                ) = old
                {
                    if *f == family && *g == glyph {
                        return Ok(icon.clone());
                    }
                }
                let (family, face) = self.fonts.resolve(&family, &glyph)?;
                Ok(RibbonIcon::Font {
                    family,
                    glyph,
                    face,
                })
            }
            IconInput::Svg { svg } => {
                checked(svg.len() <= MAX_SVG, OUT_OF_RANGE)?;
                self.reserve_reference(svg.len())?;
                if let Some((source, raster)) = self.svg.get_key_value(svg.as_str()) {
                    return Ok(RibbonIcon::Svg {
                        svg: source.clone(),
                        raster: raster.clone(),
                    });
                }
                self.reserve_unique(svg.len(), u64::from(SIDE).pow(2))?;
                if let Some((source, raster)) = self.old_svg.get_key_value(svg.as_str()) {
                    self.svg.insert(source.clone(), raster.clone());
                    return Ok(RibbonIcon::Svg {
                        svg: source.clone(),
                        raster: raster.clone(),
                    });
                }
                check_vector(&svg)?;
                let raster = crate::event_graphics::decode_svg(
                    &svg,
                    SIDE as f32 / 2.,
                    u64::from(SIDE).pow(2),
                )?;
                let source: Arc<str> = svg.into();
                self.svg.insert(source.clone(), raster.clone());
                Ok(RibbonIcon::Svg {
                    svg: source,
                    raster,
                })
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ribbon::RibbonModel;
    use serde_json::json;
    const SVG: &str = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path fill='#33aa99' d='M1 1h22v22H1z'/></svg>";
    fn xml(buttons: &str) -> String {
        format!("<customUI><ribbon><tabs><tab id='t'><group id='group'>{buttons}</group></tab></tabs></ribbon></customUI>")
    }
    fn escape_attr(s: &str) -> String {
        s.replace('&', "&amp;")
            .replace('"', "&quot;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    }
    fn b(id: usize, s: &str) -> String {
        format!(
            "<button id='b{id}' size='small' imageSvg=\"{}\"/>",
            escape_attr(s)
        )
    }
    fn svg(s: &str) -> serde_json::Value {
        json!({"kind":"svg","svg":s})
    }
    #[test]
    fn inline_svg_is_real_prepared_once_and_never_serializes_pixels() {
        let doc = xml(&(b(1, SVG) + &b(2, SVG) + "<button id='b3'/>"));
        let m = RibbonModel::parse(&doc).unwrap();
        let Some(RibbonIcon::Svg {
            svg: source,
            raster,
        }) = &m.controls["b1"].icon
        else {
            panic!()
        };
        assert_eq!(raster.area(), 96 * 96);
        assert_eq!(&**source, SVG);
        let Some(RibbonIcon::Svg { svg: other, .. }) = &m.controls["b2"].icon else {
            panic!()
        };
        assert!(Arc::ptr_eq(source, other));
        let snapshot = serde_json::to_value(&m).unwrap();
        assert_eq!(snapshot["controls"]["b1"]["icon"], svg(SVG));
        assert_eq!(snapshot["controls"]["b1"]["size"], "small");
        assert_eq!(snapshot["controls"]["b3"]["size"], "normal");
        let p = m
            .patched(&json!({"controls":[{"id":"b1","icon":svg(SVG),"size":"small"}]}).to_string())
            .unwrap();
        assert_eq!(p.revision, m.revision);
        assert!(Arc::ptr_eq(&p.controls, &m.controls));
        let q = p
            .patched(r#"{"controls":[{"id":"b1","image_mso":"Paste","size":"large"}]}"#)
            .unwrap();
        assert_eq!(q.revision, m.revision + 1);
        assert!(q.controls["b1"].icon.is_none());
        assert_eq!(q.controls["b1"].image_mso.as_deref(), Some("Paste"));
        assert!(Arc::ptr_eq(&q.controls["b2"], &m.controls["b2"]));
        let r = q
            .patched(&json!({"controls":[{"id":"b1","icon":svg(SVG)}]}).to_string())
            .unwrap();
        assert!(r.controls["b1"].image_mso.is_none());
        assert!(r.controls["b1"].icon.is_some());
        assert!(q
            .patched(r#"{"controls":[{"id":"b1","icon":null}]}"#)
            .unwrap()
            .controls["b1"]
            .image_mso
            .is_none());
        assert!(r
            .patched(r#"{"controls":[{"id":"b1","icon":null}]}"#)
            .unwrap()
            .controls["b1"]
            .icon
            .is_none());
    }
    #[test]
    fn conflicting_or_nonlocal_sources_and_illegal_sizes_are_atomic() {
        let m = RibbonModel::parse(&xml("<button id='b' imageMso='Paste'/><dropDown id='d'/>"))
            .unwrap();
        for attrs in [
            "imageSvg='w'",
            "imageGlyph='x'",
            "imageFont='no-such-private-font'",
            "imageFont='unknown' imageGlyph='x'",
            "imageSvg='&lt;svg/&gt;' imageMso='Copy'",
            "imageFont='unknown' imageGlyph='x' imageSvg='&lt;svg/&gt;'",
            "size='huge'",
        ] {
            assert!(
                RibbonModel::parse(&xml(&format!("<button id='b' {attrs}/>"))).is_err(),
                "{attrs}"
            );
        }
        let invalid = [
            json!({"id":"b","icon":null,"image_mso":null}),
            json!({"id":"b","icon":{"kind":"file","svg":SVG}}),
            json!({"id":"b","icon":{"kind":"svg","svg":SVG,"glyph":"A"}}),
            json!({"id":"b","icon":{"kind":"font","family":"system-ui","glyph":"A"}}),
            json!({"id":"b","icon":{"kind":"font","family":"No private fixture by this name","glyph":"X"}}),
            json!({"id":"b","size":null}),
            json!({"id":"b","size":"giant"}),
            json!({"id":"group","icon":svg(SVG)}),
            json!({"id":"d","size":"normal"}),
        ];
        for v in invalid {
            assert!(m.patched(&json!({"controls":[v]}).to_string()).is_err());
        }
        for bad in [
            "https://example.invalid/icon.svg",
            "<svg>",
            "<!DOCTYPE svg><svg/>",
            "<svg><use href='outside.svg#fixture'/></svg>",
            "<svg><rect style='fill:url(outside.svg#fixture)'/></svg>",
            "<svg><image href='file:///absent.png'/></svg>",
            "<svg xmlns='urn:not-svg'/>",
            "<svg><style/></svg>",
        ] {
            assert!(
                m.patched(
                    &json!({"controls":[{"id":"d","label":"changed"},{"id":"b","icon":svg(bad)}]})
                        .to_string()
                )
                .is_err(),
                "{bad}"
            );
        }
        assert_eq!(m.revision, 1);
        assert_eq!(m.controls["d"].label, "d");
        assert_eq!(m.controls["b"].image_mso.as_deref(), Some("Paste"));
    }
    #[test]
    fn image_count_and_source_budgets_survive_incremental_patches_and_reordering() {
        let distinct = |i: usize| SVG.replace("</svg>", &format!("<!--{i:04}--></svg>"));
        let buttons = (0..MAX_UNIQUE_RASTERS)
            .map(|i| b(i, &distinct(i)))
            .collect::<String>();
        let m = RibbonModel::parse(&xml(&(buttons.clone() + "<button id='extra'/>"))).unwrap();
        let new_icon = distinct(MAX_UNIQUE_RASTERS);
        assert_eq!(
            RibbonModel::parse(&xml(&(buttons + &b(MAX_UNIQUE_RASTERS, &new_icon)))).unwrap_err(),
            OUT_OF_RANGE
        );
        let add = json!({"id":"extra","icon":svg(&new_icon)});
        assert_eq!(
            m.patched(&json!({"controls":[add]}).to_string())
                .unwrap_err(),
            OUT_OF_RANGE
        );
        // A shared reference to an existing source does not consume a new slot.
        let duplicate = m
            .patched(&json!({"controls":[{"id":"extra","icon":svg(&distinct(0))}]}).to_string())
            .unwrap();
        assert_eq!(duplicate.controls["extra"].icon, m.controls["b0"].icon);
        // Dropping only one reference does not free the last reference's unique budget.
        assert_eq!(
            duplicate
                .patched(&json!({"controls":[{"id":"b0","icon":svg(&new_icon)}]}).to_string())
                .unwrap_err(),
            OUT_OF_RANGE
        );
        for pairs in [
            [add.clone(), json!({"id":"b0","icon":null})],
            [json!({"id":"b0","image_mso":"Copy"}), add.clone()],
        ] {
            let replaced = m.patched(&json!({"controls":pairs}).to_string()).unwrap();
            assert!(replaced.controls["extra"].icon.is_some());
            assert!(replaced.controls["b0"].icon.is_none());
        }
        let large = |i: usize| {
            SVG.replace(
                "</svg>",
                &format!("<!--{i:04}{}--></svg>", "x".repeat(9000)),
            )
        };
        let cap = MAX_UNIQUE_SOURCE_BYTES / large(0).len();
        let limited = (0..cap).map(|i| b(i, &large(i))).collect::<String>();
        let at = RibbonModel::parse(&xml(&(limited.clone() + "<button id='extra'/>"))).unwrap();
        assert_eq!(
            at.patched(&json!({"controls":[{"id":"extra","icon":svg(&large(cap))}]}).to_string())
                .unwrap_err(),
            OUT_OF_RANGE
        );
        assert_eq!(
            RibbonModel::parse(&xml(&(limited + &b(cap, &large(cap))))).unwrap_err(),
            OUT_OF_RANGE
        );
        let too_long = SVG.replace("</svg>", &format!("<!--{}--></svg>", "x".repeat(MAX_SVG)));
        assert_eq!(
            RibbonModel::parse(&xml(&b(1, &too_long))).unwrap_err(),
            OUT_OF_RANGE
        );
    }

    #[test]
    fn many_equal_svg_placements_share_one_source_and_preserve_noop_revision() {
        let buttons = (0..300).map(|i| b(i, SVG)).collect::<String>();
        let m = RibbonModel::parse(&xml(&(buttons + "<button id='extra'/>"))).unwrap();
        let source = |icon: &RibbonIcon| match icon {
            RibbonIcon::Svg { svg, .. } => svg.clone(),
            _ => panic!("expected SVG"),
        };
        let shared = source(m.controls["b0"].icon.as_ref().unwrap());
        for i in 0..300 {
            assert!(Arc::ptr_eq(
                &shared,
                &source(m.controls[&format!("b{i}")].icon.as_ref().unwrap())
            ));
        }
        let input = json!({"controls":[{"id":"extra","icon":svg(SVG)}]}).to_string();
        let next = m.patched(&input).unwrap();
        assert!(Arc::ptr_eq(
            &shared,
            &source(next.controls["extra"].icon.as_ref().unwrap())
        ));
        let same = next.patched(&input).unwrap();
        assert_eq!(same.revision, next.revision);
        assert!(Arc::ptr_eq(&same.controls, &next.controls));
        let bad = SVG.replace("</svg>", "<image href='file:///forbidden'/></svg>");
        let before = serde_json::to_vec(&same).unwrap();
        assert!(same.patched(&json!({"controls":[{"id":"extra","icon":svg(&bad)},{"id":"b0","label":"not committed"}]}).to_string()).is_err());
        assert_eq!(serde_json::to_vec(&same).unwrap(), before);
    }

    #[test]
    fn patched_and_unchanged_svg_sources_are_canonical_in_both_update_orders() {
        let base = RibbonModel::parse(&xml(&(b(0, SVG) + "<button id='b1'/>"))).unwrap();
        let get = |m: &RibbonModel, id: &str| match m.controls[id].icon.as_ref().unwrap() {
            RibbonIcon::Svg { svg, .. } => svg.clone(),
            _ => panic!("expected SVG"),
        };
        let original = get(&base, "b0");
        let unchanged = json!({"id":"b0","icon":svg(SVG)});
        let new = json!({"id":"b1","icon":svg(SVG)});
        for pairs in [
            [new.clone(), unchanged.clone()],
            [unchanged.clone(), new.clone()],
        ] {
            let mut m = base
                .patched(&json!({"controls":pairs}).to_string())
                .unwrap();
            for _ in 0..4 {
                assert!(Arc::ptr_eq(&original, &get(&m, "b0")));
                assert!(Arc::ptr_eq(&original, &get(&m, "b1")));
                // Alternate removing and restoring one placement; the other
                // is explicitly mentioned but semantically unchanged.
                m = m
                    .patched(&json!({"controls":[{"id":"b1","icon":null},unchanged]}).to_string())
                    .unwrap();
                m = m
                    .patched(&json!({"controls":[new,unchanged]}).to_string())
                    .unwrap();
            }
        }
    }

    #[test]
    fn expanded_source_budget_is_enforced_on_final_model_across_patch_batches() {
        let payload = SVG.replace("</svg>", &format!("<!--{}--></svg>", "x".repeat(32000)));
        let cap = MAX_EXPANDED_SOURCE_BYTES / payload.len();
        let controls = (0..=cap)
            .map(|i| format!("<button id='b{i}'/>"))
            .collect::<String>();
        let mut m = RibbonModel::parse(&xml(&controls)).unwrap();
        for i in 0..cap {
            m = m
                .patched(
                    &json!({"controls":[{"id":format!("b{i}"),"icon":svg(&payload)}]}).to_string(),
                )
                .unwrap();
        }
        let before = serde_json::to_vec(&m).unwrap();
        let add = json!({"id":format!("b{cap}"),"icon":svg(&payload)});
        assert_eq!(
            m.patched(&json!({"controls":[add]}).to_string())
                .unwrap_err(),
            OUT_OF_RANGE
        );
        assert_eq!(serde_json::to_vec(&m).unwrap(), before);
        // Clearing and adding a placement in either order does not change the
        // expanded final budget. The unique asset itself is still shared.
        for pairs in [
            [add.clone(), json!({"id":"b0","icon":null})],
            [json!({"id":"b0","icon":null}), add.clone()],
        ] {
            let next = m.patched(&json!({"controls":pairs}).to_string()).unwrap();
            assert!(next.controls["b0"].icon.is_none());
            assert!(next.controls[&format!("b{cap}")].icon.is_some());
        }
    }

    #[test]
    fn exact_installed_family_glyph_or_no_icon_without_system_fallback() {
        let cases = [
            ("Segoe Fluent Icons", "\u{e8a5}"),
            ("Segoe MDL2 Assets", "\u{e8a5}"),
            ("FontAwesome", "\u{f00c}"),
            ("Font Awesome 6 Free", "\u{f005}"),
            ("Material Icons", "home"),
            ("Material Symbols Outlined", "home"),
            ("DejaVu Sans", "\u{2605}"),
        ];
        for (family, glyph) in cases {
            let present = rune::text::system_fonts_enabled()
                && rune::text::installed_families()
                    .iter()
                    .any(|f| f.name() == family);
            let parse = |v: &str| {
                RibbonModel::parse(&xml(&format!(
                    "<button id='b' imageFont='{family}' imageGlyph='{v}'/>"
                )))
            };
            if !present {
                assert!(parse(glyph).is_err());
                continue;
            }
            // Loading an installed family does not touch the private registry or
            // seal; it is safe alongside the renderer tests in this test process.
            // Optional third-party distributions differ in style/coverage (regular
            // vs solid, variable vs old). If the single character is not present,
            // rejection, never the default icon, is the required result.
            if let Some(ch) = glyph.chars().next().filter(|_| glyph.chars().count() == 1) {
                if rune::text::installed_families()
                    .iter()
                    .find(|f| f.name() == family)
                    .unwrap()
                    .maps(ch)
                    != Some(true)
                {
                    assert!(
                        parse(glyph).is_err(),
                        "{family} unexpectedly accepted missing {glyph}"
                    );
                    continue;
                }
            }
            if matches!(family, "Material Icons" | "Material Symbols Outlined") {
                // Older local builds can lack this GSUB ligature. A separate
                // known fixture checks working ligatures; here never accept text fallback.
                let _ = parse(glyph);
            } else {
                let m = parse(glyph).unwrap_or_else(|code| {
                    panic!("listed {family}, known glyph {glyph}, code {code}")
                });
                assert_eq!(
                    serde_json::to_value(&m.controls["b"].icon).unwrap(),
                    json!({"kind":"font","family":family,"glyph":glyph})
                );
            }
            assert!(
                parse("\u{10fffd}").is_err(),
                "fallback accepted for {family}"
            );
            if !glyph.is_ascii() {
                assert!(parse(&format!("{glyph}{glyph}")).is_err());
            }
        }
    }
}
