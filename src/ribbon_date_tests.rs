// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn xml(body: &str) -> String {
    format!(r#"<customUI><ribbon><tabs><tab id="T"><group id="G">{body}</group></tab></tabs></ribbon></customUI>"#)
}
fn patch(m: &RibbonModel, controls: Value) -> Result<RibbonModel, Code> {
    m.patched(&json!({"controls":controls}).to_string())
}
fn snapshot(m: &RibbonModel) -> Value { serde_json::to_value(m).unwrap() }
const DATE: &str = r#"<dateField id="D" dateValue="2024-02-29" dateMin="1900-01-01" dateMax="2099-12-31" dateToday="2026-04-15" dateLocale="ru-RU" showToday="true" onChange="Changed" getDateValue="Read"/>"#;

#[test]
fn exact_civil_import_and_legacy_shape() {
    let m=RibbonModel::parse(&xml(&format!(r#"{DATE}<editBox id="E"/><button id="B"/>"#))).unwrap();
    let s=snapshot(&m);
    let c=&s["controls"]["D"];
    assert_eq!(c["kind"],"dateField");
    assert_eq!(c["width"],188);
    assert_eq!(c["date"],json!({"value":"2024-02-29","min":"1900-01-01","max":"2099-12-31",
        "today":"2026-04-15","locale":"ru-RU","get_value":"Read","allow_empty":true,"read_only":false,"show_today":true,"source_owned":false}));
    assert!(s["controls"]["E"].get("date").is_none()&&s["controls"]["B"].get("date").is_none());
    for input in ["0000-01-01","1900-02-29","2024-2-29","2024-02-29T00:00:00"," 2024-02-29",
        "2024-02-29 ","2024/02/29","2024-13-01","2024-04-31","10000-01-01",""] {
        assert!(RibbonModel::parse(&xml(&format!(r#"<dateField id="D" dateValue="{input}"/>"#))).is_err(),"{input:?}");
    }
    for body in [
        r#"<dateField id="D" allowEmpty="false"/>"#,
        r#"<dateField id="D" dateMin="2025-03-15" dateMax="2025-03-14"/>"#,
        r#"<dateField id="D" dateValue="2000-03-01" dateMax="2000-02-29"/>"#,
        r#"<dateField id="D" value="1"/>"#,
        r#"<dateField id="D" width="159"/>"#,
        r#"<dateField id="D" text="value"/>"#,
        r#"<dateField id="D" dateLocale="../x"/>"#,
        r#"<button id="D" dateValue="2024-02-29"/>"#,
        r#"<menu id="M"><dateField id="D"/></menu>"#,
    ] { assert!(RibbonModel::parse(&xml(body)).is_err(),"{body}"); }
    let single=RibbonModel::parse(&xml(r#"<dateField id="D" dateMin="2000-02-29" dateMax="2000-02-29" dateValue="2000-02-29" width="160"/>"#)).unwrap();
    assert_eq!(single.controls["D"].date.as_ref().unwrap().value.as_deref(),Some("2000-02-29"));
}
#[test]
fn transactional_nullable_owner_updates_no_implicit_clamp_or_event() {
    let m=RibbonModel::parse(&xml(&format!(r#"{DATE}<button id="B"/>"#))).unwrap();
    let old=snapshot(&m);
    for bad in [
        json!([{"id":"D","date":null}]),
        json!([{"id":"D","date":{"allow_empty":null}}]),
        json!([{"id":"D","date":{"min":"2030-01-01"}}]),
        json!([{"id":"D","date":{"min":"2030-01-01","max":"2029-12-31","value":"2030-01-01"}}]),
        json!([{"id":"D","date":{"value":"2024-02-30"}}]),
        json!([{"id":"D","date":{"value":null,"allow_empty":false}}]),
        json!([{"id":"D","date":{"unknown":true}}]),
        json!([{"id":"D","value":1}]),
        json!([{"id":"B","date":{"value":"2025-02-10"}}]),
        json!([{"id":"D","label":"candidate"},{"id":"B","date":{"value":null}}]),
    ] { assert!(patch(&m,bad).is_err()); assert_eq!(snapshot(&m),old); }
    let n=patch(&m,json!([{"id":"D","date":{"min":"2030-01-01","max":"2031-12-31","value":"2030-05-16","allow_empty":false}}])).unwrap();
    assert_eq!(n.revision,m.revision+1);
    assert_eq!(n.controls["D"].date.as_ref().unwrap().value.as_deref(),Some("2030-05-16"));
    let n2=patch(&n,json!([{"id":"D","date":{"allow_empty":true,"value":null,"min":null,"max":null,"today":null,"locale":null,"read_only":true}}])).unwrap();
    let d=n2.controls["D"].date.as_ref().unwrap();
    assert!(d.value.is_none()&&d.min.is_none()&&d.max.is_none()&&d.locale.is_none()&&d.today.is_none()&&d.read_only);
    assert_eq!(n2.date_commit("D",Some("2030-05-16".into()),DateCommitIntent::Typed).unwrap_err(),STALE);
    assert_eq!(snapshot(&m),old);
    assert_eq!(patch(&n2,json!([{"id":"D","date":{}}])).unwrap().revision,n2.revision);
}
#[test]
fn exact_effective_or_explicit_same_day_commit_and_quiet_clear() {
    let m=RibbonModel::parse(&xml(DATE)).unwrap();
    for intent in [DateCommitIntent::Typed,DateCommitIntent::Calendar] {
        let (next,event)=m.date_commit("D",Some("2024-02-29".into()),intent).unwrap().unwrap();
        assert!(next.is_none());
        assert_eq!(event["revision"],m.revision);
        assert_eq!(event["date_value"],"2024-02-29");
        assert_eq!(event["date_changed"],false);
        assert_eq!(event["callback"],"Changed");
        assert!(event.get("text").is_none()&&event.get("value").is_none());
    }
    let (next,event)=m.date_commit("D",Some("2026-04-15".into()),DateCommitIntent::Today).unwrap().unwrap();
    let n=next.unwrap();
    assert_eq!(event["date_intent"],"today");assert_eq!(event["date_changed"],true);
    assert_eq!(n.revision,m.revision+1);
    assert_eq!(n.controls["D"].date.as_ref().unwrap().value.as_deref(),Some("2026-04-15"));
    assert_eq!(m.controls["D"].date.as_ref().unwrap().value.as_deref(),Some("2024-02-29"));
    let (next,event)=n.date_commit("D",Some("2026-04-15".into()),DateCommitIntent::Today).unwrap().unwrap();
    assert!(next.is_none());assert_eq!(event["date_changed"],false);
    let (next,event)=n.date_commit("D",None,DateCommitIntent::Clear).unwrap().unwrap();
    let cleared=next.unwrap();
    assert_eq!(event["date_intent"],"clear");assert!(event["date_value"].is_null());
    assert_eq!(cleared.controls["D"].date.as_ref().unwrap().value,None);
    assert!(cleared.date_commit("D",None,DateCommitIntent::Clear).unwrap().is_none());
    for i in [DateCommitIntent::Typed,DateCommitIntent::Calendar,DateCommitIntent::Today] {
        assert!(m.date_commit("D",None,i).is_err());
    }
    assert!(m.date_commit("D",Some("2026-04-16".into()),DateCommitIntent::Today).is_err());
    assert!(m.date_commit("D",Some("2026-04-15".into()),DateCommitIntent::Clear).is_err());
    assert!(m.date_commit("D",Some("2100-01-01".into()),DateCommitIntent::Typed).is_err());
    let hidden=patch(&m,json!([{"id":"G","visible":false}])).unwrap();
    assert_eq!(hidden.date_commit("D",Some("2026-04-15".into()),DateCommitIntent::Calendar).unwrap_err(),STALE);
}
#[test]
fn source_owned_offer_never_optimistically_publishes_even_same_day_or_null() {
    let owned=DATE.replace("/>",r#" sourceOwned="true"/>"#);
    let m=RibbonModel::parse(&xml(&owned)).unwrap();
    let old=snapshot(&m);
    assert!(m.controls["D"].date.as_ref().unwrap().source_owned);
    assert!(m.date_commit("D",Some("2026-04-15".into()),DateCommitIntent::Calendar).is_err());
    let same=m.date_offer("D",Some("2024-02-29".into()),DateCommitIntent::Typed).unwrap().unwrap();
    assert_eq!(same["phase"],"request");assert_eq!(same["candidate_differs"],false);
    assert_eq!(same["previous_date_value"],"2024-02-29");
    let clear=m.date_offer("D",None,DateCommitIntent::Clear).unwrap().unwrap();
    assert!(clear["date_value"].is_null());
    assert_eq!(clear["candidate_differs"],true);
    let offer=m.date_offer("D",Some("2026-04-15".into()),DateCommitIntent::Today).unwrap().unwrap();
    assert_eq!(offer["revision"],m.revision);
    assert_eq!(offer["date_value"],"2026-04-15");
    assert_eq!(snapshot(&m),old);
    // Only explicit authoritative owner readback changes the model.
    let readback=patch(&m,json!([{"id":"D","date":{"value":"2026-04-14"}}])).unwrap();
    assert_eq!(readback.controls["D"].date.as_ref().unwrap().value.as_deref(),Some("2026-04-14"));
    assert_eq!(readback.revision,m.revision+1);
    assert!(patch(&m,json!([{"id":"D","date":{"source_owned":false}}])).is_err(),"owner routing mode is structural");
    let local=RibbonModel::parse(&xml(DATE)).unwrap();
    assert!(local.date_offer("D",Some("2026-04-15".into()),DateCommitIntent::Calendar).is_err());
}
