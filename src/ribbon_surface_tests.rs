// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Public-wire regressions for independently routable ribbon surfaces. The host
//! only changes its own model; it does not fetch files, pick colors or undo edits.
use super::*;
use super::{ChromeAction as A, CompoundChoice as C, CompoundPhase as P};
pub(crate) const XML: &str = r##"<customUI><ribbon>
  <qat id="quick" onAction="OnQuick"><item id="pinSave" ref="save"/><item id="pinPrint" ref="print"/><item id="pinExtra" ref="extra" pinned="false"/></qat>
  <commands><button id="extra" tag="AUX" onAction="OnAux"/></commands>
  <tabs><tab id="home"><group id="g"><editBox id="name" onChange="EditorChanged"/>
    <colorPalette id="pen" label="Pen" onAction="Pick" onPreview="Hint" color="#aa00FF"
         automaticLabel="No color" automaticColor="#FFFFFF" otherLabel="Other">
      <itemGroup id="basic" label="Basic"><item id="blue" label="Blue" color="#1244ff"/><item id="red" label="Red" color="#aa2244"/></itemGroup></colorPalette>
    <gallery id="sty" onAction="Style" onPreview="StyleHint" selectedId="fr" columns="2" itemWidth="64" itemHeight="48" resourceRef="164"><item id="fr" label="Été"/><item id="jp" label="日本"/><button id="styleDialog" onAction="DefineStyle"/></gallery>
    <undoList id="hist" onAction="Undo" onPreview="UndoHint"><item id="u1" label="Newest"/><item id="u2" label="Second"/><item id="blocked" label="Locked" enabled="false"/><item id="u4" label="Old"/></undoList>
    <button id="save" onAction="SaveCommand"/></group></tab>
    <contextGroup id="drawing" accent="#cc1133"><tab id="tools"><group id="tg"><button id="modify" onAction="Modify"/></group></tab></contextGroup></tabs>
  <backstage id="file" onAction="FileState"><page id="open" label="Open" recent="true" recentWidth="300" recentLabel="MRU" onAction="OpenRecent"><menu id="jobs"><toggleButton id="print" tag="ID_PRINT" onAction="PrintCommand"/></menu><item id="old" label="Document 1" tag="owner-not-a-local-path"/></page><page id="about"><button id="help" onAction="Help"/></page></backstage>
  </ribbon></customUI>"##;
fn m() -> RibbonModel {
    RibbonModel::parse(XML).unwrap()
}
fn patch(m: &RibbonModel, p: Value) -> Result<RibbonModel, Code> {
    m.patched(&p.to_string())
}
fn collection<'a>(m: &'a RibbonModel, id: &str) -> &'a Collection {
    m.controls[id].collection.as_ref().unwrap()
}
fn go(m: &RibbonModel, a: A) -> RibbonModel {
    m.chrome_input(a).unwrap().unwrap().0.unwrap()
}
#[test]
fn shell_structure_bindings_and_immutable_reference_registry() {
    let m = m();
    let s = serde_json::to_value(&m).unwrap();
    assert_eq!(s["tabs"], json!(["home", "tools"]));
    assert_eq!(s["context_groups"], json!(["drawing"]));
    assert_eq!(s["backstage"]["pages"], json!(["open", "about"]));
    assert_eq!(s["backstage"]["active_page"], "open");
    assert_eq!(s["controls"]["drawing"]["accent"], "#CC1133");
    assert!(!m.tab_available("tools"));
    assert_eq!(s["controls"]["sty"]["children"], json!(["styleDialog"]));
    assert_eq!(s["controls"]["sty"]["collection"]["resource_ref"], "164");
    assert_eq!(
        s["controls"]["sty"]["collection"]["entries"][1]["label"],
        "日本"
    );
    assert!(s["controls"]["sty"]["collection"]["entries"][0]["icon"].is_null());
    assert_eq!(
        s["controls"]["pen"]["collection"]["entries"][0]["group_id"],
        "basic"
    );
    assert!(!m.can_activate("print"));
    assert!(m.can_qat_invoke("pinPrint"));
    assert!(!m.can_activate("extra"));
    let (n, name, event) = m
        .chrome_input(A::QatInvoke {
            item_id: "pinPrint".into(),
        })
        .unwrap()
        .unwrap();
    assert_eq!(name, "ribbon_action");
    assert_eq!(event["id"], "print");
    assert_eq!(event["source"], "qat");
    assert_eq!(event["source_id"], "pinPrint");
    assert_eq!(event["callback"], "PrintCommand");
    assert_eq!(event["tag"], "ID_PRINT");
    assert!(n.unwrap().controls["print"].pressed);
    assert!(!m.controls["print"].pressed);
    assert!(!m.can_qat_invoke("pinExtra"));
    let n = go(
        &m,
        A::QatPin {
            item_id: "pinExtra".into(),
            pinned: true,
        },
    );
    assert_eq!(
        n.chrome_input(A::QatInvoke {
            item_id: "pinExtra".into()
        })
        .unwrap()
        .unwrap()
        .2["callback"],
        "OnAux"
    );
    let sorted = go(
        &n,
        A::QatMove {
            item_id: "pinExtra".into(),
            before_id: Some("pinSave".into()),
        },
    );
    assert_eq!(sorted.qat.as_ref().unwrap().items[0].id, "pinExtra");
    assert_eq!(m.qat.as_ref().unwrap().items[0].id, "pinSave");
    assert!(sorted
        .chrome_input(A::QatMove {
            item_id: "pinExtra".into(),
            before_id: Some("pinSave".into())
        })
        .unwrap()
        .is_none());
    let pos = go(
        &sorted,
        A::QatPosition {
            position: QatPosition::Below,
        },
    );
    assert_eq!(pos.qat.as_ref().unwrap().position, QatPosition::Below);
    let muted = patch(&pos, json!({"controls":[{"id":"jobs","enabled":false}]})).unwrap();
    assert!(!muted.can_qat_invoke("pinPrint"));
    assert_eq!(
        muted
            .chrome_input(A::QatInvoke {
                item_id: "pinPrint".into()
            })
            .unwrap_err(),
        STALE
    );
    let absent = RibbonModel::parse(
        "<customUI><ribbon><tabs/><backstage id='f'><page id='p'/></backstage></ribbon></customUI>",
    )
    .unwrap();
    assert_eq!(absent.active_tab, None);
    assert!(absent.qat.is_none());
}
#[test]
fn file_navigation_context_fallback_and_mru_never_open_external_resources() {
    let m = m();
    let ctx = patch(
        &m,
        json!({"controls":[{"id":"drawing","visible":true}],"active_tab":"tools"}),
    )
    .unwrap();
    assert!(ctx.can_activate("modify"));
    assert!(!ctx.can_activate("save"));
    let f = go(&ctx, A::BackstageOpen(true));
    assert!(!f.can_activate("modify"));
    assert!(
        !f.can_qat_invoke("pinPrint"),
        "File covers QAT including when positioned above"
    );
    assert_eq!(
        f.chrome_input(A::QatPin {
            item_id: "pinExtra".into(),
            pinned: true
        })
        .unwrap_err(),
        STALE
    );
    assert!(f.can_activate("print"));
    let (_, ename, ev) = f
        .chrome_input(A::BackstageRecent {
            page_id: "open".into(),
            item_id: "old".into(),
        })
        .unwrap()
        .unwrap();
    assert_eq!(ename, "ribbon_action");
    assert_eq!(ev["phase"], "commit");
    assert_eq!(ev["source"], "backstage");
    assert_eq!(ev["id"], "open");
    assert_eq!(ev["item_tag"], "owner-not-a-local-path");
    assert_eq!(ev["callback"], "OpenRecent");
    let (_, ev) = f.activate("print", None).unwrap();
    assert_eq!(ev["source"], "backstage");
    let (g, name, ev) = f
        .chrome_input(A::BackstagePage { id: "about".into() })
        .unwrap()
        .unwrap();
    let g = g.unwrap();
    assert_eq!(name, "ribbon_navigation");
    assert_eq!(ev["active_page"], "about");
    assert!(g.can_activate("help"));
    assert!(!g.can_activate("print"));
    assert_eq!(
        g.chrome_input(A::BackstageRecent {
            page_id: "open".into(),
            item_id: "old".into()
        })
        .unwrap_err(),
        STALE
    );
    let h = patch(
        &g,
        json!({"controls":[{"id":"about","visible":false},{"id":"drawing","visible":false}]}),
    )
    .unwrap();
    assert_eq!(
        h.backstage.as_ref().unwrap().active_page.as_deref(),
        Some("open")
    );
    assert_eq!(h.active_tab.as_deref(), Some("home"));
    let closed = patch(&h, json!({"controls":[{"id":"open","enabled":false}]})).unwrap();
    let b = closed.backstage.as_ref().unwrap();
    assert!(!b.open);
    assert!(b.active_page.is_none());
    assert!(!closed.can_qat_invoke("pinPrint"));
    assert!(closed.can_activate("save"));
}
#[test]
fn compound_preview_cancel_other_selection_undo_prefix_and_owner_only_history() {
    let m = m();
    let original = serde_json::to_value(&m).unwrap();
    let (n, kind, p) = m
        .compound_input("pen", C::Item("blue".into()), P::Preview)
        .unwrap()
        .unwrap();
    assert!(n.is_none());
    assert_eq!(kind, "ribbon_preview");
    assert_eq!(p["color"], "#1244FF");
    assert_eq!(p["callback"], "Hint");
    let (_, _, p) = m
        .compound_input("pen", C::Clear, P::Cancel)
        .unwrap()
        .unwrap();
    assert_eq!(p["phase"], "cancel");
    assert!(p["item_id"].is_null());
    assert_eq!(p["undo_ids"], json!([]));
    let (n, kind, p) = m
        .compound_input("pen", C::Other, P::Commit)
        .unwrap()
        .unwrap();
    assert!(n.is_none());
    assert_eq!(kind, "ribbon_action");
    assert_eq!(p["phase"], "request");
    assert_eq!(p["action"], "other_color");
    assert_eq!(serde_json::to_value(&m).unwrap(), original);
    let (n, kind, p) = m
        .compound_input("pen", C::Automatic, P::Commit)
        .unwrap()
        .unwrap();
    let n = n.unwrap();
    assert_eq!(kind, "ribbon_change");
    assert_eq!(p["callback"], "Pick");
    assert_eq!(p["color"], "#FFFFFF");
    assert_eq!(p["automatic"], true);
    assert_eq!(n.revision, m.revision + 1);
    assert!(n
        .compound_input("pen", C::Automatic, P::Commit)
        .unwrap()
        .is_none());
    let (n, _, _) = n
        .compound_input("pen", C::Color("#acAd00".into()), P::Commit)
        .unwrap()
        .unwrap();
    let n = n.unwrap();
    assert_eq!(collection(&n, "pen").color.as_deref(), Some("#ACAD00"));
    assert!(!collection(&n, "pen").automatic);
    assert!(!n.can_choose("hist", &C::Item("u4".into())));
    for phase in [P::Preview, P::Commit] {
        let (new, event, p) = n
            .compound_input("hist", C::Item("u2".into()), phase)
            .unwrap()
            .unwrap();
        assert_eq!(p["undo_ids"], json!(["u1", "u2"]));
        assert_eq!(p["count"], 2);
        if phase == P::Preview {
            assert!(new.is_none());
            assert_eq!(event, "ribbon_preview")
        } else {
            let new = new.unwrap();
            assert_eq!(event, "ribbon_action");
            assert_eq!(new.revision, n.revision + 1);
            assert!(Arc::ptr_eq(&n.controls, &new.controls));
            assert_eq!(collection(&new, "hist").entries.len(), 4);
        }
    }
    assert!(n
        .compound_input("hist", C::Item("u4".into()), P::Commit)
        .is_err());
    let muted = patch(&n, json!({"controls":[{"id":"g","enabled":false}]})).unwrap();
    assert!(!muted.can_choose("sty", &C::Item("jp".into())));
}
#[test]
fn all_collection_and_surface_updates_validate_as_one_transaction() {
    let m = m();
    let json0 = serde_json::to_value(&m).unwrap();
    let renamed=patch(&m,json!({"controls":[{"id":"sty","collection":{"entries":[{"id":"jp","label":"A"},{"id":"fr","label":"B"}]}}]})).unwrap();
    assert_eq!(
        collection(&renamed, "sty").selected_id.as_deref(),
        Some("fr")
    );
    assert_eq!(collection(&renamed, "sty").entries[0].id, "jp");
    let cleared=patch(&renamed,json!({"controls":[{"id":"sty","collection":{"entries":[{"id":"fr","label":"B","enabled":false}]}}]})).unwrap();
    assert!(collection(&cleared, "sty").selected_id.is_none());
    let entries = |rows: Value| json!({"controls":[{"id":"save","visible":false},{"id":"sty","collection":{"entries":rows}}]});
    for p in [
        entries(json!([{"id":"red","label":"collides with a different collection"}])),
        entries(json!([{"id":"home","label":"collides with a control"}])),
        entries(json!([{"id":"x","label":"X","group_id":"unknown"}])),
        entries(json!([{"id":"x","label":"A"},{"id":"x","label":"B"}])),
        json!({"controls":[{"id":"sty","collection":{"selected_id":"no-such-item"}}]}),
        json!({"controls":[{"id":"pen","collection":{"selected_id":"red","color":"#000000"}}]}),
        json!({"qat":{"items":[{"id":"x","command_id":"missing"}]},"active_tab":"home"}),
        json!({"qat":{"items":[{"id":"x","command_id":"save"},{"id":"y","command_id":"save"}]}}),
        json!({"qat":{"items":[{"id":"x","command_id":"g"}]}}),
        json!({"backstage":{"active_page":"home"}}),
        json!({"controls":[{"id":"drawing","accent":"red"}]}),
        json!({"controls":[{"id":"save","enabled":false},{"id":"sty","collection":{"columns":65}}]}),
    ] {
        assert!(patch(&m, p.clone()).is_err(), "accepted {p}");
        assert_eq!(serde_json::to_value(&m).unwrap(), json0);
    }
    let moved=patch(&m,json!({"controls":[{"id":"sty","collection":{"entries":[{"id":"x","label":"released from File"}]}},{"id":"open","collection":{"entries":[]}}],"qat":{"items":[{"id":"old","command_id":"save"}]}})).unwrap();
    assert_eq!(
        moved.qat.as_ref().unwrap().items[0].id,
        "old",
        "cross-container ID reuse must use final state, not patch order"
    );
    assert!(RibbonModel::parse(
        &XML.replace("otherLabel=\"Other\"", "otherLabel=\"Other\" color=\"red\"")
    )
    .is_err());
    assert!(RibbonModel::parse(&XML.replace(
        "<backstage id=\"file\"",
        "<backstage id=\"file\" activePage=\"nonpage\""
    ))
    .is_err());
}
fn png_hex(w: u32, h: u32) -> String {
    png_hex_with_red(w, h, 21)
}
fn png_hex_with_red(w: u32, h: u32, red: u8) -> String {
    let mut bytes = Vec::new();
    {
        let mut enc = png::Encoder::new(&mut bytes, w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().unwrap();
        let mut pixels = vec![0u8; 4 * w as usize * h as usize];
        for p in pixels.chunks_exact_mut(4) {
            p.copy_from_slice(&[red, 144, 199, 97]);
        }
        writer.write_image_data(&pixels).unwrap();
    }
    use std::fmt::Write;
    let mut s = String::new();
    for b in bytes {
        write!(&mut s, "{b:02x}").unwrap();
    }
    s
}
#[test]
fn own_png_bytes_immutable_cached_bounded_and_never_resolved_from_a_resource_ref() {
    let p = png_hex(4, 3);
    let doc = XML
        .replace(
            "<button id=\"save\"",
            &format!("<button imagePng=\"{}\" id=\"save\"", p.to_uppercase()),
        )
        .replace(
            "<item id=\"fr\"",
            &format!("<item imagePng=\"{p}\" id=\"fr\""),
        );
    let m = RibbonModel::parse(&doc).unwrap();
    match (
        m.controls["save"].icon.as_ref().unwrap(),
        collection(&m, "sty").entries[0].icon.as_ref().unwrap(),
    ) {
        (RibbonIcon::Png { png: a, raster: r }, RibbonIcon::Png { png: b, .. }) => {
            assert!(Arc::ptr_eq(a, b));
            assert_eq!(r.area(), 12);
        }
        _ => panic!("both declared icons must be real bitmaps"),
    }
    let png_json = serde_json::to_value(&m.controls["save"].icon).unwrap();
    assert_eq!(png_json, json!({"kind":"png","png":p}));
    assert!(collection(&m, "sty").entries[1].icon.is_none());
    let mut bad_crc = p.clone();
    // Same header, dimensions and IEND as the cached PNG, but a different
    // IHDR CRC. A partial fingerprint must never reuse the valid raster.
    bad_crc.replace_range(64..66, if &p[64..66] == "00" { "ff" } else { "00" });
    for bad in [
        bad_crc,
        "file:///tmp/icon.png".into(),
        "ff00".into(),
        p[0..p.len() - 32].into(),
        png_hex(257, 1),
        format!("{p}00"),
        format!("{p}0000000049454e44ae426082"),
        "aa".repeat(65537),
    ] {
        assert!(patch(
            &m,
            json!({"controls":[{"id":"save","icon":{"kind":"png","png":bad}}]})
        )
        .is_err());
    }
    assert!(RibbonModel::parse(&doc.replace("imagePng=", "imageMso='Copy' imagePng=")).is_err());
    let repeated = (0..160)
        .map(|i| {
            let png = if i % 2 == 0 { p.clone() } else { p.to_uppercase() };
            json!({"id":format!("same{i}"),"label":"tile","icon":{"kind":"png","png":png}})
        })
        .collect::<Vec<_>>();
    let unchanged = json!({"id":"save","icon":{"kind":"png","png":p.to_uppercase()}});
    let gallery = json!({"id":"sty","collection":{"entries":repeated}});
    let Some(RibbonIcon::Png { png: shared, .. }) = &m.controls["save"].icon else { panic!("expected PNG") };
    for pairs in [
        [gallery.clone(), unchanged.clone()],
        [unchanged.clone(), gallery.clone()],
    ] {
        let equal = patch(&m, json!({"controls":pairs})).unwrap();
        let Some(RibbonIcon::Png { png, .. }) = &equal.controls["save"].icon else { panic!("expected PNG") };
        assert!(Arc::ptr_eq(shared, png));
        for e in collection(&equal, "sty").entries.iter() {
            let Some(RibbonIcon::Png { png, .. }) = &e.icon else { panic!("expected PNG") };
            assert!(Arc::ptr_eq(shared, png));
        }
        // The gallery itself is now a semantic no-op when explicitly
        // replaced; changing a new control first must still reuse its source.
        let both = patch(&equal, json!({"controls":[
            {"id":"print","icon":{"kind":"png","png":p}},
            gallery,
            unchanged
        ]})).unwrap();
        let Some(RibbonIcon::Png { png, .. }) = &both.controls["print"].icon else { panic!("expected PNG") };
        assert!(Arc::ptr_eq(shared, png));
        let before = serde_json::to_vec(&both).unwrap();
        let mut corrupt = p.clone();
        corrupt.replace_range(64..66, if &p[64..66] == "00" { "ff" } else { "00" });
        assert!(patch(&both, json!({"controls":[
            {"id":"save","label":"must not commit"},
            {"id":"sty","collection":{"entries":[{"id":"bad","label":"bad","icon":{"kind":"png","png":corrupt}}]}}
        ]})).is_err());
        assert_eq!(serde_json::to_vec(&both).unwrap(), before);
    }
    // The unique area budget still rejects distinct sources even if every
    // bitmap has the same physical dimensions.
    let distinct = (0..18u8).map(|i| png_hex_with_red(256, 256, i)).collect::<Vec<_>>();
    let stack = |n: usize| {
        distinct.iter().take(n).enumerate()
            .map(|(i,png)| json!({"id":format!("i{i}"),"label":"tile","icon":{"kind":"png","png":png}}))
            .collect::<Vec<_>>()
    };
    let m=m.patched(&json!({"controls":[{"id":"save","icon":null},{"id":"sty","collection":{"entries":stack(18)}}]}).to_string()).unwrap();
    assert!(patch(
        &m,
        json!({"controls":[{"id":"save","icon":{"kind":"png","png":p}}]})
    )
    .is_err());
    let swapped=patch(&m,json!({"controls":[{"id":"save","icon":{"kind":"png","png":p}},{"id":"sty","collection":{"entries":stack(17)}}]})).unwrap();
    assert!(swapped.controls["save"].icon.is_some());
}
#[test]
fn unique_raster_count_is_independent_of_area_and_shared_between_png_and_svg() {
    let model = m();
    let entries = (0..128u8)
        .map(|i| json!({"id":format!("tiny{i}"),"label":"tiny",
                       "icon":{"kind":"png","png":png_hex_with_red(1, 1, i)}}))
        .collect::<Vec<_>>();
    let at = patch(&model, json!({"controls":[{"id":"sty","collection":{"entries":entries}}]})).unwrap();
    let add_new_kind = json!({"id":"save","icon":{"kind":"svg",
        "svg":"<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10'><rect width='10' height='10'/></svg>"}});
    assert_eq!(patch(&at, json!({"controls":[add_new_kind]})).unwrap_err(), OUT_OF_RANGE);
    let shared = patch(&at, json!({"controls":[{"id":"save","icon":{"kind":"png","png":png_hex_with_red(1,1,0)}}]})).unwrap();
    assert!(shared.controls["save"].icon.is_some());
    // The old lookup may contain all 128 sources, but retired sources must
    // not consume the budget of the final document.
    let next = patch(&at, json!({"controls":[add_new_kind,{"id":"sty","collection":{"entries":[]}}]})).unwrap();
    assert!(next.controls["save"].icon.is_some());
    assert!(collection(&next,"sty").entries.is_empty());
}
#[test]
fn global_row_quota_counts_legacy_anonymous_and_new_rows_and_rejects_malformed_scopes() {
    let m = m();
    let many = (0..4096)
        .map(|i| json!({"id":format!("row{i}"),"label":"x"}))
        .collect::<Vec<_>>();
    assert_eq!(
        patch(
            &m,
            json!({"controls":[{"id":"sty","collection":{"entries":many}}]})
        )
        .unwrap_err(),
        OUT_OF_RANGE
    );
    let malformed = [
        ("<item id=\"blue\"", "<itemGroup id=\"bad\""),
        ("<item id=\"u2\"", "<item id=\"save\""),
        ("ref=\"print\"", "ref=\"sty\""),
        ("color=\"#1244ff\"", "color=\"#1G44ff\""),
        ("<page id=\"open\"", "<page id=\"open\" recentWidth=\"42\""),
    ];
    for (old, new) in malformed {
        assert!(RibbonModel::parse(&XML.replace(old, new)).is_err());
    }
}

#[test]
fn no_color_is_neither_unset_nor_automatic_white_and_default_command_applies_current_once_per_gesture(
) {
    let xml=XML.replace("otherLabel=\"Other\"","otherLabel=\"Other\" noneLabel=\"Transparent\" noneTooltip=\"Owner decides\" defaultCommand=\"true\"")
        .replace("<gallery id=\"sty\"","<gallery defaultCommand=\"true\" id=\"sty\"")
        .replace("<undoList id=\"hist\"","<undoList defaultCommand=\"true\" id=\"hist\"");
    let m = RibbonModel::parse(&xml).unwrap();
    let reset = patch(
        &m,
        json!({"controls":[{"id":"pen","collection":{"color":null}}]}),
    )
    .unwrap();
    assert!(!reset.can_choose("pen", &C::ApplyCurrent));
    assert!(!collection(&reset, "pen").no_color);
    let (unchanged, kind, event) = reset
        .compound_input("pen", C::NoColor, P::Preview)
        .unwrap()
        .unwrap();
    assert!(unchanged.is_none());
    assert_eq!(kind, "ribbon_preview");
    assert_eq!(event["no_color"], true);
    assert_eq!(event["automatic"], false);
    assert!(event["color"].is_null());
    let (new, kind, event) = reset
        .compound_input("pen", C::NoColor, P::Commit)
        .unwrap()
        .unwrap();
    let none = new.unwrap();
    assert_eq!(kind, "ribbon_change");
    assert_eq!(event["action"], "no_color");
    assert_eq!(none.revision, reset.revision + 1);
    assert!(collection(&none, "pen").no_color);
    assert!(!collection(&none, "pen").automatic);
    assert!(none
        .compound_input("pen", C::NoColor, P::Commit)
        .unwrap()
        .is_none());
    for id in ["pen", "sty", "hist"] {
        for _ in 0..2 {
            let (new, kind, ev) = none
                .compound_input(id, C::ApplyCurrent, P::Commit)
                .unwrap()
                .unwrap();
            assert!(new.is_none());
            assert_eq!(kind, "ribbon_action");
            assert_eq!(ev["phase"], "commit");
            assert_eq!(ev["action"], "apply_current");
            assert_eq!(ev["revision"], none.revision);
            match id {
                "pen" => {
                    assert_eq!(ev["no_color"], true);
                    assert!(ev["color"].is_null());
                }
                "sty" => assert_eq!(ev["item_id"], "fr"),
                _ => {
                    assert_eq!(ev["count"], 1);
                    assert_eq!(ev["undo_ids"], json!(["u1"]));
                }
            }
        }
    }
    let white = patch(
        &none,
        json!({"controls":[{"id":"pen","collection":{"color":"#FFFFFF"}}]}),
    )
    .unwrap();
    assert!(!collection(&white, "pen").no_color);
    assert!(!collection(&white, "pen").automatic);
    let auto = patch(
        &white,
        json!({"controls":[{"id":"pen","collection":{"automatic":true}}]}),
    )
    .unwrap();
    assert!(!collection(&auto, "pen").no_color);
    assert!(collection(&auto, "pen").automatic);
    assert_eq!(
        collection(&auto, "pen").color,
        collection(&white, "pen").color
    );
    assert_ne!(auto.revision, white.revision);
    let clear_no_on_white = patch(
        &white,
        json!({"controls":[{"id":"pen","collection":{"no_color":false}}]}),
    )
    .unwrap();
    assert_eq!(clear_no_on_white.revision, white.revision);
    let removed=patch(&none,json!({"controls":[{"id":"pen","collection":{"none_label":null,"none_tooltip":null}},{"id":"sty","collection":{"selected_id":null}},{"id":"hist","collection":{"entries":[{"id":"blocked","label":"Locked","enabled":false},{"id":"u4","label":"Do not skip"}]}}]})).unwrap();
    assert!(!collection(&removed, "pen").no_color);
    for id in ["pen", "sty", "hist"] {
        assert!(!removed.can_choose(id, &C::ApplyCurrent));
    }
    assert!(removed
        .compound_input("pen", C::NoColor, P::Commit)
        .is_err());
    assert!(patch(
        &none,
        json!({"controls":[{"id":"pen","collection":{"no_color":true,"automatic":true}}]})
    )
    .is_err());
    assert!(patch(
        &none,
        json!({"controls":[{"id":"open","collection":{"default_command":true}}]})
    )
    .is_err());
    assert!(patch(
        &none,
        json!({"controls":[{"id":"sty","collection":{"no_color":false}}]})
    )
    .is_err());
    assert!(
        RibbonModel::parse(&xml.replace("color=\"#aa00FF\"", "noColor=\"true\""))
            .unwrap()
            .controls["pen"]
            .collection
            .as_ref()
            .unwrap()
            .no_color
    );
}
