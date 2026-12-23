// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;

fn xml(body: &str) -> String {
    format!(
        r#"<customUI><ribbon><tabs><tab id="T"><group id="G">{body}</group></tab></tabs></ribbon></customUI>"#
    )
}
fn model(body: &str) -> RibbonModel {
    RibbonModel::parse_with_fonts(&xml(body), || {
        FontCatalog::from_names([
            ("Synthetic System".into(), false),
            ("Private Local".into(), true),
        ])
    })
    .unwrap()
}
fn patch(m: &RibbonModel, controls: Value) -> Result<RibbonModel, Code> {
    m.patched(&json!({"controls":controls}).to_string())
}
const CHOICE: &str = r#"<comboBox id="C" onChange="Choice" tag="17" selectedId="a">
    <item id="a" label="Duplicate"/><item id="b" label="Duplicate"/><item id="off" label="Hidden" visible="false"/>
  </comboBox>"#;

#[test]
fn edit_unicode_scalar_budget_commit_only_and_bad_imports() {
    let m = model(
        r#"<editBox id="E" maxLength="3" width="128" getText="Read" onChange="Changed" text="語𝄞а"/>"#,
    );
    let s = serde_json::to_value(&m).unwrap();
    let c = &s["controls"]["E"];
    assert_eq!(
        (
            c["kind"].as_str(),
            c["text"].as_str(),
            c["max_length"].as_u64(),
            c["width"].as_u64()
        ),
        (Some("editBox"), Some("語𝄞а"), Some(3), Some(128))
    );
    assert_eq!(
        (c["get_text"].as_str(), c["on_change"].as_str()),
        (Some("Read"), Some("Changed"))
    );
    assert!(s["font_families"].as_array().unwrap().is_empty());
    assert!(m
        .editor_commit("E", RibbonEdit::Text("語𝄞а".into()))
        .unwrap()
        .is_none());
    for text in ["a\nb", "a\0b", "a\u{2028}b", "a\t", "四个字啊"] {
        assert!(m
            .validate_edit("E", &RibbonEdit::Text(text.into()))
            .is_err());
        assert!(m.editor_commit("E", RibbonEdit::Text(text.into())).is_err());
    }
    let final_text = "你🙂Я";
    let (n, event) = m
        .editor_commit("E", RibbonEdit::Text(final_text.into()))
        .unwrap()
        .unwrap();
    assert_eq!(n.controls["E"].text.as_deref(), Some(final_text));
    assert_eq!(m.controls["E"].text.as_deref(), Some("語𝄞а"));
    assert_eq!(event["text"], final_text);
    assert_eq!(event["callback"], "Changed");
    assert_eq!(event["phase"], "commit");
    assert_eq!(event["revision"], m.revision + 1);
    assert!(event.get("value").is_none());
    let owner = patch(&n, json!([{"id":"E","text":"","max_length":1,"width":24}])).unwrap();
    assert_eq!(owner.controls["E"].text.as_deref(), Some(""));
    for fields in [
        json!({"text":null}),
        json!({"text":"abcd"}),
        json!({"editable":false}),
        json!({"value":0}),
        json!({"width":23}),
        json!({"width":2049}),
        json!({"max_length":0}),
        json!({"max_length":4097}),
    ] {
        let mut v = fields;
        v["id"] = json!("E");
        assert!(patch(&owner, json!([v])).is_err());
    }
    for body in [
        r#"<editBox id="E" text="AB" maxLength="1"/>"#,
        r#"<editBox id="E" text="A&#13;B"/>"#,
        r#"<editBox id="E" getText="bad callback"/>"#,
        r#"<editBox id="E" value="2"/>"#,
        r#"<menu id="M"><editBox id="E"/></menu>"#,
        r#"<spinBox id="E" onAction="Wrong"/>"#,
    ] {
        assert!(RibbonModel::parse(&xml(body)).is_err(), "{body}");
    }
}

#[test]
fn editable_combo_keeps_stable_identity_and_never_guesses_duplicate_label() {
    let m = model(CHOICE);
    assert_eq!(m.controls["C"].text.as_deref(), Some("Duplicate"));
    assert_eq!(m.controls["C"].selected_index, Some(0));
    let (bound, evt) = m
        .editor_commit("C", RibbonEdit::SelectItem("b".into()))
        .unwrap()
        .unwrap();
    assert_eq!(evt["item_id"], "b");
    assert_eq!(evt["selected_index"], 1);
    assert_eq!(evt["text"], "Duplicate");
    assert_eq!(evt["tag"], "17");
    assert_eq!(evt["kind"], "comboBox");
    let (free, evt) = bound
        .editor_commit("C", RibbonEdit::Text("Duplicate".into()))
        .unwrap()
        .unwrap();
    assert!(evt["item_id"].is_null() && evt["selected_index"].is_null());
    assert!(free
        .editor_commit("C", RibbonEdit::Text("Duplicate".into()))
        .unwrap()
        .is_none());
    for bad in ["missing", "off"] {
        assert_eq!(
            free.editor_commit("C", RibbonEdit::SelectItem(bad.into()))
                .unwrap_err(),
            STALE
        );
    }
    let items = json!([{"id":"b","label":"Новое имя"},{"id":"a","label":"Duplicate"}]);
    let reordered = patch(&bound, json!([{"id":"C","items":items}])).unwrap();
    assert_eq!(
        (
            reordered.controls["C"].selected_index,
            reordered.controls["C"].text.as_deref()
        ),
        (Some(0), Some("Новое имя"))
    );
    let unbound = patch(&free, json!([{"id":"C","items":[]}])).unwrap();
    assert_eq!(unbound.controls["C"].text.as_deref(), Some("Duplicate"));
    let hidden = patch(
        &reordered,
        json!([{"id":"C","items":[{"id":"b","label":"gone","enabled":false}]}]),
    )
    .unwrap();
    assert_eq!(
        (
            hidden.controls["C"].selected_index,
            hidden.controls["C"].text.as_deref()
        ),
        (None, Some(""))
    );
    let snapshot = serde_json::to_value(&bound).unwrap();
    assert!(patch(
        &bound,
        json!([{"id":"C","max_length":3,"items":[{"id":"b","label":"four"}]}])
    )
    .is_err());
    assert!(patch(
        &bound,
        json!([{"id":"C","selected_id":"b","text":"Duplicate"}])
    )
    .is_err());
    assert_eq!(serde_json::to_value(&bound).unwrap(), snapshot);
}

#[test]
fn selection_only_empty_runtime_list_and_atomic_mode_changes() {
    let m =
        model(r#"<comboBox id="C" editable="false" getItemCount="Count" getItemLabel="Label"/>"#);
    assert_eq!(m.controls["C"].editable, Some(false));
    assert_eq!(m.controls["C"].text.as_deref(), Some(""));
    assert_eq!(m.controls["C"].selected_index, None);
    assert!(m
        .editor_commit("C", RibbonEdit::Text("free".into()))
        .is_err());
    assert!(patch(&m, json!([{"id":"C","text":""}])).is_err());
    let l = patch(&m, json!([{"id":"C","items":[{"id":"x","label":"選択"}]}])).unwrap();
    assert_eq!(
        l.controls["C"].selected_index, None,
        "no automatic first choice"
    );
    let r = patch(&l, json!([{"id":"C","selected_id":"x"}])).unwrap();
    assert_eq!(r.controls["C"].text.as_deref(), Some("選択"));
    let a = patch(&r, json!([{"id":"C","editable":true,"text":"typed"}])).unwrap();
    assert!(patch(&a, json!([{"id":"C","editable":false}])).is_err());
    for key in ["selected_id", "selected_index"] {
        let mut p = json!({"id":"C","editable":false});
        p[key] = Value::Null;
        let z = patch(&a, json!([p])).unwrap();
        assert_eq!(z.controls["C"].selected_index, None);
        assert_eq!(z.controls["C"].text.as_deref(), Some(""));
    }
    for body in [
        r#"<comboBox id="X" editable="false" text="x"/>"#,
        r#"<comboBox id="X" selectedId="i" text="x"><item id="i" label="x"/></comboBox>"#,
        r#"<comboBox id="X" selectedId="x"><item id="x" enabled="false" label="x"/></comboBox>"#,
        r#"<comboBox id="X" getItemCount="Count"/>"#,
        r#"<editBox id="E"><item id="a" label="a"/></editBox>"#,
    ] {
        assert!(RibbonModel::parse(&xml(body)).is_err(), "{body}");
    }
}

#[test]
fn full_int32_spin_ticks_invalid_draft_and_atomic_range_patch() {
    let m = model(
        r#"<spinBox id="S" min="-2147483648" max="2147483647" step="2147483647" value="-1" onChange="OnSpin" getValue="GetSpin"/>"#,
    );
    let c = &m.controls["S"];
    assert_eq!(c.parse_spin_text("-2147483648"), Ok(i32::MIN));
    assert_eq!(c.parse_spin_text("+2147483647"), Ok(i32::MAX));
    assert_eq!(c.step_slider(2147483646, 1), i32::MAX);
    assert_eq!(c.step_slider(i32::MAX, -1), 2147483646);
    for text in [
        "",
        "-",
        "+",
        "1.5",
        "1,5",
        "1 000",
        "−1",
        "１",
        " 0",
        "2147483648",
        "-2147483649",
        "0",
        "1e2",
    ] {
        assert!(c.parse_spin_text(text).is_err(), "{text}");
    }
    let (n, event) = m
        .editor_commit("S", RibbonEdit::Number(i32::MAX))
        .unwrap()
        .unwrap();
    assert_eq!(event["value"], i32::MAX);
    assert_eq!(event["callback"], "OnSpin");
    assert!(event.get("text").is_none());
    assert!(n
        .editor_commit("S", RibbonEdit::Number(i32::MAX))
        .unwrap()
        .is_none());
    assert!(n.editor_commit("S", RibbonEdit::Text("42".into())).is_err());
    let n = patch(&n, json!([{"id":"S","max":10,"value":10,"step":4,"min":0}])).unwrap();
    assert_eq!(n.controls["S"].step_slider(10, -1), 8);
    for bad in [
        json!({"min":11}),
        json!({"step":0}),
        json!({"value":5}),
        json!({"value":4.0}),
        json!({"max_length":8}),
        json!({"zoom_buttons":true}),
    ] {
        let mut v = bad;
        v["id"] = json!("S");
        assert!(patch(&n, json!([v])).is_err());
    }
}

#[test]
fn fonts_stable_catalogue_real_source_no_fallback_or_repeated_enumeration() {
    let m = model(
        r#"<fontComboBox id="A" text="missing-family"/><fontComboBox id="B" text="pRiVaTe LoCaL" onChange="Face"/>"#,
    );
    assert_eq!(
        m.font_families.as_slice(),
        ["Private Local", "Synthetic System"]
    );
    let j = serde_json::to_value(&m).unwrap();
    assert_eq!(j["font_sources"]["Synthetic System"], "system");
    assert_eq!(j["font_sources"]["Private Local"], "private");
    let (a, b) = (&m.controls["A"], &m.controls["B"]);
    assert_eq!(a.font_available, Some(false));
    assert_eq!(a.font_source, None);
    assert_eq!(a.text.as_deref(), Some("missing-family"));
    assert_eq!(b.font_available, Some(true));
    assert_eq!(b.font_source, Some("private"));
    assert_eq!(b.text.as_deref(), Some("Private Local"));
    let unchanged = patch(
        &m,
        json!([{"id":"A","label":"Unavailable, not substituted"}]),
    )
    .unwrap();
    assert!(!unchanged.controls["A"].font_available.unwrap());
    assert!(patch(&m, json!([{"id":"B","text":"still-missing"}])).is_err());
    assert_eq!(
        patch(&m, json!([{"id":"A","text":"missing-family"}])).unwrap_err(),
        OUT_OF_RANGE
    );
    assert!(m
        .editor_commit("A", RibbonEdit::Text("missing-family".into()))
        .is_err());
    let (n, evt) = m
        .editor_commit("A", RibbonEdit::Text("synthetic system".into()))
        .unwrap()
        .unwrap();
    assert_eq!(evt["font_source"], "system");
    assert_eq!(evt["text"], "Synthetic System");
    assert!(Arc::ptr_eq(&m.font_families, &n.font_families));
    let z = patch(&n, json!([{"id":"A","text":""}])).unwrap();
    assert_eq!(z.controls["A"].font_available, Some(false));
    assert!(
        RibbonModel::parse_with_fonts(&xml("<editBox id='E'/>"), || panic!(
            "no Font Combo should scan native fonts"
        ))
        .is_ok()
    );
    let empty =
        RibbonModel::parse_with_fonts(&xml("<fontComboBox id='F' text='Missing'/>"), || {
            Ok(FontCatalog::default())
        })
        .unwrap();
    assert!(empty.font_families.is_empty() && empty.controls["F"].font_available == Some(false));
    let names = |n: usize| FontCatalog::from_names((0..n).map(|i| (format!("Font {i}"), false)));
    let good =
        RibbonModel::parse_with_fonts(&xml("<fontComboBox id='F'/>"), || names(4096)).unwrap();
    assert_eq!(good.font_families.len(), 4096);
    let refused = RibbonModel::parse_with_fonts(&xml("<fontComboBox id='F'/>"), || names(4097));
    assert_eq!(refused.unwrap_err(), OUT_OF_RANGE);
    // No implicit truncation or modification of an already accepted catalogue/model.
    assert_eq!(good.font_families.len(), 4096);
    assert!(good.fonts.lookup("font 4095").is_some());
    let lines = FontCatalog::from_names([
        ("line\u{2028}break".into(), false),
        ("paragraph\u{2029}break".into(), true),
    ])
    .unwrap();
    assert!(lines.font_families.is_empty());
    let mixed = FontCatalog::from_names([("Font".into(), false), ("fONT".into(), true)]).unwrap();
    assert_eq!(mixed.lookup("FONT"), Some(("fONT", "private")));
}

#[test]
fn editor_rejection_on_hidden_ancestors_or_inactive_tab_and_document_text_budget() {
    let nonactive=RibbonModel::parse(r#"<customUI><ribbon><tabs><tab id="First"><group id="A"/></tab><tab id="Second"><group id="G"><editBox id="E"/></group></tab></tabs></ribbon></customUI>"#).unwrap();
    assert_eq!(
        nonactive
            .editor_commit("E", RibbonEdit::Text("x".into()))
            .unwrap_err(),
        STALE
    );
    let m = nonactive
        .patched(r#"{"active_tab":"Second","controls":[{"id":"G","enabled":false}]}"#)
        .unwrap();
    assert_eq!(
        m.editor_commit("E", RibbonEdit::Text("x".into()))
            .unwrap_err(),
        STALE
    );
    let body = (0..257)
        .map(|i| format!(r#"<editBox id="e{i}" maxLength="4096"/>"#))
        .collect::<String>();
    let mut m = model(&body);
    let chunk = "x".repeat(4096);
    for j in 0..4 {
        let batch = (0..64)
            .map(|i| json!({"id":format!("e{}",j*64+i),"text":chunk}))
            .collect::<Vec<_>>();
        m = patch(&m, Value::Array(batch)).unwrap();
    }
    assert_eq!(m.text_bytes, MAX_XML_BYTES);
    assert_eq!(
        m.editor_commit("e256", RibbonEdit::Text("z".into()))
            .unwrap_err(),
        OUT_OF_RANGE
    );
    assert!(patch(&m, json!([{"id":"e256","text":"z"}])).is_err());
    let n = patch(&m, json!([{"id":"e256","text":"z"},{"id":"e0","text":""}])).unwrap();
    assert_eq!(
        n.text_bytes,
        MAX_XML_BYTES + 1 - 4096,
        "rebalancing an atomic final tuple is legal"
    );
}

#[test]
fn public_combo_options_always_fit_the_final_field_without_truncating_or_partial_patch() {
    for editable in ["true", "false"] {
        let doc = |body: &str, attrs: &str| {
            xml(&format!("<editBox id='E' text='before'/><comboBox id='C' editable='{editable}' maxLength='3' {attrs}>{body}</comboBox>"))
        };
        let ok = "<item id='k' label='ok'/>";
        let long = "<item id='x' label='four'/>";
        for selection in ["", "selectedId='k'"] {
            assert_eq!(
                RibbonModel::parse(&doc(&format!("{ok}{long}"), selection)).unwrap_err(),
                OUT_OF_RANGE
            );
        }
        let line = "<item id='x' label='a&#x2028;b'/>";
        assert_eq!(
            RibbonModel::parse(&doc(line, "")).unwrap_err(),
            INVALID_SCHEMA
        );

        // These are 2 Unicode scalars, not their seven UTF-8 bytes.
        let two = "<item id='u' label='&#x1F642;&#x4E00;'/>";
        let m = RibbonModel::parse(&doc(
            &format!("{ok}{two}<item id='h' label='long' visible='false'/><item id='d' label='longer' enabled='false'/>"),
            "selectedId='k'"
        )).unwrap();
        let initial = serde_json::to_value(&m).unwrap();
        assert_eq!(initial["controls"]["C"]["selected_index"], 0);
        // All invalid updates follow a genuine change to another field. The
        // old selected ID, labels, list, text and revision remain unchanged.
        for (fields, code) in [
            (
                json!({"items":[{"id":"k","label":"ok"},{"id":"h","label":"long"}]}),
                OUT_OF_RANGE,
            ),
            (
                json!({"items":[{"id":"k","label":"ok"},{"id":"d","label":"longer","visible":true,"enabled":true}]}),
                OUT_OF_RANGE,
            ),
            (
                json!({"items":[{"id":"k","label":"way too long"}]}),
                OUT_OF_RANGE,
            ),
            (
                json!({"items":[{"id":"k","label":"ok"},{"id":"x","label":"a\u{2029}b"}]}),
                INVALID_SCHEMA,
            ),
            (json!({"max_length":1,"selected_id":null}), OUT_OF_RANGE),
        ] {
            let mut fields = fields;
            fields["id"] = json!("C");
            assert_eq!(
                patch(&m, json!([{"id":"E","text":"changed"},fields])).unwrap_err(),
                code
            );
            assert_eq!(serde_json::to_value(&m).unwrap(), initial);
        }
        let unbound = patch(&m, json!([{"id":"C","selected_id":null}])).unwrap();
        assert_eq!(
            patch(
                &unbound,
                json!([{"id":"C","items":[{"id":"x","label":"four"}]}])
            )
            .unwrap_err(),
            OUT_OF_RANGE
        );
        let valid = patch(
            &m,
            json!([{"id":"C","max_length":4,
            "items":[{"id":"h","label":"long"},{"id":"k","label":"ok"}],"selected_id":"h"}]),
        )
        .unwrap();
        assert_eq!(valid.controls["C"].text.as_deref(), Some("long"));
        assert_eq!(valid.controls["C"].selected_index, Some(0));
        let hidden = patch(
            &valid,
            json!([{"id":"C","max_length":2,"items":[
                {"id":"h","label":"long","enabled":false},{"id":"k","label":"ok"}
            ]}]),
        )
        .unwrap();
        assert_eq!(hidden.controls["C"].selected_index, None);
        assert_eq!(hidden.controls["C"].text.as_deref(), Some(""));
        assert_eq!(hidden.controls["C"].items[0].label, "long");
        let (choice, _) = m
            .editor_commit("C", RibbonEdit::SelectItem("u".into()))
            .unwrap()
            .unwrap();
        assert_eq!(
            choice.controls["C"].text.as_deref(),
            Some("\u{1F642}\u{4E00}")
        );
    }

    // One Font Combo's max_length does not trim any shared names; it does
    // constrain both a manual commit and the field's own current value.
    let m = model(
        "<fontComboBox id='small' maxLength='2'/><fontComboBox id='normal' text='Private Local'/>",
    );
    assert_eq!(
        m.fonts.lookup("private local"),
        Some(("Private Local", "private"))
    );
    assert_eq!(
        m.validate_edit("small", &RibbonEdit::Text("private local".into())),
        Err(OUT_OF_RANGE)
    );
    assert_eq!(
        patch(&m, json!([{"id":"normal","max_length":2}])).unwrap_err(),
        OUT_OF_RANGE
    );
    let z = patch(&m, json!([{"id":"normal","max_length":2,"text":""}])).unwrap();
    assert_eq!(z.controls["normal"].text.as_deref(), Some(""));
    assert!(Arc::ptr_eq(&m.font_families, &z.font_families));
}
