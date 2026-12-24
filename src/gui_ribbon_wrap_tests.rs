// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

use super::*;
use crate::{INVALID_SCHEMA, UNKNOWN_CONTROL};
use super::super::{layout::{pack, Deck, Face, TABS}, Tier};

const XML: &str = r#"<customUI><ribbon><tabs><tab id="t" label="Design">
<group id="g" label="Selection">
  <button id="legacy" label="Prepare analysis packet for A" size="large"/>
  <button id="wrapped" label="Prepare analysis packet for B" size="large" largeLabelLayout="wrap"/>
  <splitButton id="split" size="large" largeLabelLayout="wrap">
     <button id="primary" label="Apply selected collection" imageMso="FileSave"/>
     <menu id="drop" label="More available options"><button id="child" label="Detail"/></menu>
  </splitButton>
</group></tab></tabs></ribbon></customUI>"#;

#[test]
fn bounded_width_uses_unclamped_measurement_and_checks_unbreakable_width() {
    let mut seen = Vec::new();
    let fitted = preferred_width(false, |available| {
        seen.push(available);
        if available < 66. { (available, 42.) } else { (available, 28.) }
    });
    assert_eq!(fitted, WidthPlan { width: 72., anywhere: false });
    assert_eq!(seen, [50., 58., 66.]);
    let menu = preferred_width(true, |available| {
        if available < 66. { (available, 42.) } else { (available, 28.) }
    });
    assert_eq!(menu.width, 92., "the arrow occupies real caption width");

    let oversized = preferred_width(false, |available| {
        if available == 0. { (300., 14.) } else { (300., 14.) }
    });
    assert_eq!(oversized, WidthPlan { width: 116., anywhere: true });
    let ordinary = preferred_width(false, |available| {
        if available == 0. { (24., 14.) } else { (available, 56.) }
    });
    assert_eq!(ordinary, WidthPlan { width: 116., anywhere: false });
    let malformed = preferred_width(false, |_| (f32::NAN, -1.));
    assert_eq!(malformed, WidthPlan { width: 116., anywhere: true });
}

#[test]
fn exact_caption_geometry_reserves_two_lines_and_real_symbol() {
    assert!(geometry(f32::NAN).is_none());
    assert!(geometry(52.99).is_none());
    assert_eq!(geometry(53.), Some(Geometry { symbol: 24., icon_area: 24., caption_y: 25. }));
    assert_eq!(geometry(61.), Some(Geometry { symbol: 32., icon_area: 32., caption_y: 33. }));
    assert_eq!(geometry(77. - SPLIT_DROP_HEIGHT).unwrap().symbol, 24.);
    assert!(geometry(71. - SPLIT_DROP_HEIGHT).is_none());
    assert_eq!(caption_width(56., true), 37.);
}

#[test]
fn optional_preference_is_strict_and_legacy_omission_is_preserved() {
    let start = Model::parse(XML).unwrap();
    let snapshot = serde_json::to_value(&start).unwrap();
    assert!(snapshot["controls"]["legacy"].get("large_label_layout").is_none());
    assert_eq!(snapshot["controls"]["wrapped"]["large_label_layout"], "wrap");
    assert_eq!(snapshot["controls"]["split"]["large_label_layout"], "wrap");
    assert!(snapshot["controls"]["primary"].get("large_label_layout").is_none());

    for bad in [
        r#"<button id="b" largeLabelLayout="auto"/>"#,
        r#"<label id="b" largeLabelLayout="wrap"/>"#,
        r#"<dropDown id="b" largeLabelLayout="wrap"/>"#,
    ] {
        let xml = format!(r#"<customUI><ribbon><tabs><tab id="t"><group id="g">{bad}</group></tab></tabs></ribbon></customUI>"#);
        assert_eq!(Model::parse(&xml).unwrap_err(), INVALID_SCHEMA);
    }
    for bad in [
        r#"{"controls":[{"id":"wrapped","large_label_layout":null}]}"#,
        r#"{"controls":[{"id":"wrapped","large_label_layout":"bad"}]}"#,
        r#"{"controls":[{"id":"g","large_label_layout":"wrap"}]}"#,
        r#"{"controls":[{"id":"wrapped","large_label_layout":"wrap","large_label_layout":"single_line"}]}"#,
    ] {
        assert_eq!(start.patched(bad).unwrap_err(), INVALID_SCHEMA);
        assert_eq!(serde_json::to_value(&start).unwrap(), snapshot);
    }
    assert_eq!(start.patched(r#"{"controls":[{"id":"absent","large_label_layout":"wrap"}]}"#).unwrap_err(), UNKNOWN_CONTROL);
    let reset = start.patched(r#"{"controls":[{"id":"wrapped","large_label_layout":"single_line"}]}"#).unwrap();
    assert!(serde_json::to_value(&reset).unwrap()["controls"]["wrapped"].get("large_label_layout").is_none());
    assert_eq!(reset.revision, start.revision+1);
    let repeated = reset.patched(r#"{"controls":[{"id":"wrapped","large_label_layout":"single_line"}]}"#).unwrap();
    assert_eq!(repeated.revision, reset.revision);
    // Preference is dormant with a non-large authored size, not a hidden
    // override of normal/icon presentation.
    let dormant = start.patched(r#"{"controls":[{"id":"wrapped","size":"normal"}]}"#).unwrap();
    let mut cache = Cache::default();
    let plan = cache.prepare(&dormant, &dormant.controls["t"], 1.);
    assert!(plan.get("wrapped").is_none());
}

fn test_font(epoch: u64, shape: u64) -> FontKey {
    FontKey { epoch, metrics: (1, shape) }
}

#[test]
fn measured_cache_keys_label_style_arrow_scale_and_invalidates_control_map() {
    let mut c = Cache::default();
    let font = Some(test_font(1, 1));
    let m = Model::parse(XML).unwrap();
    let plan = c.prepare_with_font(&m, &m.controls["t"], 1., || font);
    assert!(plan.get("legacy").is_none());
    assert!(plan.get("wrapped").unwrap().width <= 116.);
    assert_eq!(plan.get("split"), plan.get("primary"));
    assert!(plan.get("drop").is_none());
    let initial = c.measurements;
    assert_eq!(initial, 2);
    assert!(Arc::ptr_eq(&plan, &c.prepare_with_font(&m, &m.controls["t"], 1., || font)));
    assert_eq!(c.measurements, initial);
    let hi = c.prepare_with_font(&m, &m.controls["t"], 1.5, || font);
    assert!(!Arc::ptr_eq(&plan, &hi));
    assert_eq!(c.measurements, initial + 2);
    let changed = m.patched(r#"{"controls":[{"id":"wrapped","label":"Another different long caption"}]}"#).unwrap();
    let next = c.prepare_with_font(&changed, &changed.controls["t"], 1.5, || font);
    assert!(!Arc::ptr_eq(&hi, &next));
    assert_eq!(c.measurements, initial + 3, "unchanged split measurement reused");
    let lone = changed.patched(r#"{"controls":[{"id":"primary","visible":false}]}"#).unwrap();
    let lone_plan = c.prepare_with_font(&lone, &lone.controls["t"], 1.5, || font);
    assert_eq!(lone_plan.get("split"), lone_plan.get("drop"));
    assert!(lone_plan.get("primary").is_none());

    // Cache budget deterministic; lookup still exact after eviction.
    for i in 0..(MAX_CACHE + 9) {
        let _ = c.width(&format!("Small caption {i}"), false, 1f32.to_bits(), font);
    }
    assert!(c.entries.len() <= MAX_CACHE);
    assert_eq!(c.entries.len(), c.order.len());
}


#[test]
fn font_scope_invalidation_is_bounded_and_never_caches_unresolved_fallback() {
    let model = Model::parse(XML).unwrap();
    let tab = &model.controls["t"];
    let mut c = Cache::default();
    let f1 = Some(test_font(1, 1));
    let f2 = Some(test_font(2, 1));
    let f3 = Some(test_font(2, 2)); // same epoch, different actual metric stamp
    let f4 = Some(test_font(3, 3));
    let f5 = Some(test_font(4, 4));
    let f6 = Some(test_font(5, 5));
    let first = c.prepare_with_font(&model, tab, 1., || f1);
    let measured = c.measurements;
    assert_eq!(measured, 2);
    assert!(Arc::ptr_eq(&first, &c.prepare_with_font(&model, tab, 1., || f1)));
    assert_eq!(c.measurements, measured);
    let second = c.prepare_with_font(&model, tab, 1., || f2);
    assert!(!Arc::ptr_eq(&first, &second));
    assert_eq!(c.measurements, measured + 2);
    let third = c.prepare_with_font(&model, tab, 1., || f3);
    assert!(!Arc::ptr_eq(&second, &third));
    assert_eq!(c.measurements, measured + 4);
    // Unknown fallback is deliberately transient (no new Entry/LastPlan).
    let transient = c.prepare_with_font(&model, tab, 1., || None);
    assert!(transient.get("wrapped").is_some());
    assert!(c.last.is_none());
    assert_eq!(c.measurements, measured + 6);
    assert_eq!(c.entries.len(), 6);
    // A font that finishes materializing while measured may get one retry.
    let mut settles = [None, f4, f4].into_iter();
    let stable = c.prepare_with_font(&model, tab, 1., || settles.next().expect("two bounded attempts"));
    assert!(settles.next().is_none());
    assert!(Arc::ptr_eq(&stable, &c.prepare_with_font(&model, tab, 1., || f4)));
    assert_eq!(c.last.as_ref().unwrap().font, f4);
    assert_eq!(c.measurements, measured + 10);
    // The metric scope changes during BOTH attempts: discard both sampled
    // environments' entries; no third measurement or stale LastPlan.
    let mut unsettled = [f5, f6, None].into_iter();
    let transient = c.prepare_with_font(
        &model, tab, 1., || unsettled.next().expect("bounded retry must terminate")
    );
    assert!(unsettled.next().is_none());
    assert!(transient.get("split").is_some());
    assert!(c.last.is_none());
    assert!(c.entries.values().all(|e| Some(e.font)!=f5 && Some(e.font)!=f6));
    assert_eq!(c.entries.len(), c.order.len());
    assert_eq!(c.measurements, measured + 14);
    let fresh = c.prepare_with_font(&model, tab, 1., || f5);
    assert!(Arc::ptr_eq(&fresh, &c.prepare_with_font(&model, tab, 1., || f5)));
    assert_eq!(c.measurements, measured + 16);
    // Fully legacy plan must neither consult nor initialize font measurement.
    let legacy = model.patched(r#"{"controls":[
        {"id":"wrapped","large_label_layout":"single_line"},
        {"id":"split","large_label_layout":"single_line"}
    ]}"#).unwrap();
    let never = || panic!("legacy default queried a measurement font scope");
    let empty = c.prepare_with_font(&legacy, &legacy.controls["t"], 1., never);
    assert!(empty.0.is_empty());
    assert!(Arc::ptr_eq(&empty, &c.prepare_with_font(&legacy,&legacy.controls["t"], 1., never)));
}

#[test]
fn pack_and_painter_share_wrapped_width_and_short_deck_demotes_only_opt_in() {
    let m = Model::parse(XML).unwrap();
    let mut c = Cache::default();
    let p = c.prepare(&m, &m.controls["t"], 1.);
    let g = &m.controls["g"];
    let deck = Deck::from_body(104.);
    let mut faces = BTreeMap::new();
    pack(&m, g, Tier::Full, deck, &p, |slot| {
        faces.insert(slot.c.id.clone(), (slot.w, slot.h, slot.face));
    });
    assert_eq!(faces["legacy"].2, Face::Large);
    assert_eq!(faces["legacy"].0, 145.);
    assert_eq!(faces["wrapped"].2, Face::Large);
    assert_eq!(faces["wrapped"].0, p.get("wrapped").unwrap().width);
    assert_eq!(faces["split"].2, Face::Large);
    assert!(geometry(faces["split"].1 - SPLIT_DROP_HEIGHT).is_some());
    let short = Deck::from_body(78.);
    let mut short_faces = BTreeMap::new();
    pack(&m, g, Tier::Full, short, &p, |slot| {
        short_faces.insert(slot.c.id.clone(), slot.face);
    });
    assert_eq!(short_faces["legacy"], Face::Large, "legacy 2-row policy unchanged");
    assert_eq!(short_faces["wrapped"], Face::Normal);
    assert_eq!(short_faces["split"], Face::Normal);
}

#[test]
fn actual_cpu_caption_pixels_distinguish_commands_in_both_themes() {
    // Two full labels differing only near the end used to paint identically
    // even in a wide viewport. Same icon, no hover/selection and full tier.
    // Inspect real RGBA glyph paint, not merely the authored text.
    let _guard = crate::host::WINDOW_TEST_LOCK
        .lock().unwrap_or_else(|e| e.into_inner());
    const W: u32 = 800;
    const H: u32 = 168;
    let xml = r#"<customUI><ribbon><tabs><tab id="t" label="Design"><group id="g" label="Selection">
    <button id="first" size="large" label="Prepare analysis packet for A" imageMso="FileSave"/>
    <button id="second" size="large" label="Prepare analysis packet for B" imageMso="FileSave"/>
    </group></tab></tabs></ribbon></customUI>"#;
    let legacy = Model::parse(xml).unwrap();
    let wrapped = legacy.patched(r#"{"controls":[
        {"id":"first","large_label_layout":"wrap"},
        {"id":"second","large_label_layout":"wrap"}
    ]}"#).unwrap();
    let disabled = wrapped.patched(r#"{"controls":[
        {"id":"first","enabled":false},
        {"id":"second","enabled":false}
    ]}"#).unwrap();
    let mut tree: crate::UiNode = serde_json::from_value(serde_json::json!({
        "kind":"form","name":"NeutralForm","w":W,"h":H,
        "children":[{"kind":"ribbon","name":"Tools","x":0,"y":0,"w":W,"h":132}]
    })).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let deck = Deck::from_body(132. - TABS);
    let mut cache = Cache::default();
    let mut render = |m: &Model, dark: bool, caption_height: f32| {
        let metrics = cache.prepare(m, &m.controls["t"], 1.);
        let mut slots = Vec::new();
        let total = pack(m, &m.controls["g"], Tier::Full, deck, &metrics, |slot| {
            assert_eq!(slot.face, Face::Large);
            slots.push([slot.x, slot.y, slot.w, slot.h]);
        });
        assert!(total < W as f32, "no forced compact tier");
        assert_eq!(slots.len(), 2);
        assert_eq!(slots[0][2], slots[1][2], "equal-width glyph comparison");
        tree.children[0].ribbon = Some(Arc::new(m.clone()));
        let rgba = crate::gui::preview_widgets_themed(&tree, W, H, dark).unwrap();
        assert_eq!(rgba.len(), (W*H*4) as usize);
        let pixels = |slot: [f32; 4]| {
            let [x,y,w,h] = slot;
            let from_x = (x + 3.) as usize;
            let to_x = (x + w - 3.) as usize;
            let from_y = (TABS + y + h - caption_height) as usize;
            let to_y = (TABS + y + h) as usize;
            let mut crop = Vec::new();
            for y in from_y..to_y {
                crop.extend_from_slice(&rgba[(y*W as usize+from_x)*4 .. (y*W as usize+to_x)*4]);
            }
            crop
        };
        (pixels(slots[0]), pixels(slots[1]), slots[0][2])
    };
    for dark in [false, true] {
        let (a, b, width) = render(&legacy, dark, 19.);
        assert_eq!(width, 145.);
        assert!(a == b, "baseline suffix is genuinely indistinguishable in theme {dark}");
        let (a, b, width) = render(&wrapped, dark, CAPTION_HEIGHT);
        assert!(width <= 116. && width >= 56.);
        let line_bytes = (width as usize - 6) * 4;
        let second_line = 14 * line_bytes;
        assert!(a.len() > second_line && b.len() == a.len());
        let changed = a[second_line..].chunks_exact(4).zip(b[second_line..].chunks_exact(4))
            .filter(|(a,b)| a != b).count();
        assert!(changed >= 2, "real distinguishing ink on lower caption row, theme {dark}");
        let (da, db, disabled_width) = render(&disabled, dark, CAPTION_HEIGHT);
        assert_eq!(disabled_width, width);
        let disabled_changed = da[second_line..].chunks_exact(4).zip(db[second_line..].chunks_exact(4))
            .filter(|(a,b)| a != b).count();
        assert!(disabled_changed >= 2, "disabled distinguishing ink on lower row, theme {dark}");
        assert!(da != a, "actual disabled ink changes from enabled ink");
    }
}

#[test]
fn measured_unicode_captions_remain_bounded_and_keep_exact_source() {
    let mut cache = Cache::default();
    let token = "unbreakablelongidentifier".repeat(20);
    let font = Some(test_font(1, 1));
    for text in [
        "Choose shared reference layers",
        "Собрать выбранные материалы",
        "選択した資料をまとめる",
        "إعداد حزمة التحليل المختارة",
        "A\u{301}nalysis e\u{301}léments",
        token.as_str(),
    ] {
        for scale in [1f32, 1.5, 2.] {
            let plan = cache.width(text, false, scale.to_bits(), font);
            assert!(WIDTHS.contains(&plan.width));
            assert!(cache.entries.values().any(|e| e.label == text && e.scale == scale.to_bits()));
        }
    }
    assert!(cache.width(&token, false, 1f32.to_bits(), font).anywhere);
}
