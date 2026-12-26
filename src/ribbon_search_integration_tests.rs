// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual RibbonModel integration; no source action/renderer mock here.
use super::*;
fn png(v:u16)->String{
    let mut bytes=Vec::new();{
        let mut e=png::Encoder::new(&mut bytes,1,1);e.set_color(png::ColorType::Rgba);e.set_depth(png::BitDepth::Eight);
        e.write_header().unwrap().write_image_data(&[(v&255) as u8,(v>>8) as u8,71,255]).unwrap();
    }bytes.iter().map(|v|format!("{v:02x}")).collect()
}
fn search(id:&str,a:&str,b:&str,text:&str)->String{
    format!(r#"<searchBox id="{id}" label="Search" onDraft="Draft" onSubmit="Submit" onClear="Clear" text="{text}" maxLength="4096" shiftEnter="true"><glyph role="submit" label="Find" imagePng="{a}"/><glyph role="clear" label="Clear" imagePng="{b}"/></searchBox>"#)
}
fn doc(body:&str)->String{format!(r#"<customUI><ribbon><tabs><tab id="home"><group id="g">{body}</group></tab></tabs></ribbon></customUI>"#)}
fn model(n:u16,unique:bool)->RibbonModel{
    let mut body=String::new();let p=png(0);for i in 0..n{let (a,b)=if unique{(png(i*2),png(i*2+1))}else{(p.clone(),p.clone())};body.push_str(&search(&format!("q{i}"),&a,&b,""));}
    body.push_str("<editBox id='legacy' text='old'/><button id='spare'/><menu id='managed'/>");RibbonModel::parse(&doc(&body)).unwrap()
}
#[test]fn actual_builder_internal_glyphs_and_legacy_separate(){
    let m=model(1,false);let c=&m.controls["q0"];assert_eq!(c.kind,RibbonKind::SearchBox);assert!(c.children.is_empty());assert_eq!(m.controls.len(),6);assert!(!c.kind.is_editor());assert!(m.can_activate("q0"));assert_eq!(m.activate("q0",None).unwrap_err(),INVALID_SCHEMA);assert_eq!(m.editor_commit("q0",RibbonEdit::Text("x".into())).unwrap_err(),INVALID_SCHEMA);
    let j=serde_json::to_value(&m).unwrap();assert_eq!(j["controls"]["q0"]["kind"],"searchBox");assert_eq!(j["controls"]["q0"]["search_box"]["submit"]["label"],"Find");assert_eq!(j["controls"]["q0"]["search_box"]["on_submit"],"Submit");assert!(j["controls"]["legacy"].get("search_box").is_none());
    let (legacy,event)=m.editor_commit("legacy",RibbonEdit::Text("new".into())).unwrap().unwrap();assert_eq!(event["kind"],"editBox");assert_eq!(event["text"],"new");assert_eq!(legacy.controls["q0"].search_box,c.search_box);
}
#[test]fn actual_patch_is_typed_named_and_atomic(){
    let m=model(1,false);let before=serde_json::to_value(&m).unwrap();
    for bad in [
       r#"{"controls":[{"id":"q0","text":"legacyWrong"}]}"#,
       r#"{"controls":[{"id":"legacy","search_box":{"text":"wrong"}}]}"#,
       r#"{"controls":[{"id":"q0","search_box":[]}]}"#,
       r#"{"controls":[{"id":"q0","search_box":{"submit":[]}}]}"#,
       r#"{"controls":[{"id":"q0","search_box":{"text":"a","text":"b"}}]}"#,
       r#"{"controls":[{"id":"q0","search_box":{"clear":{"width":16,"width":32}}}]}"#,
       r#"{"controls":[{"id":"q0","search_box":null}]}"#,
       r#"{"controls":[{"id":"q0","label":"  "}]}"#,
       r#"{"controls":[{"id":"q0","search_box":{"on_submit":"alien"}}]}"#,
    ]{assert!(m.patched(bad).is_err(),"{bad}");assert_eq!(serde_json::to_value(&m).unwrap(),before);}
    let n=m.patched(r#"{"revision":1,"controls":[{"id":"q0","search_box":{"text":"  a Ω  ","clear":{"tooltip":"Erase"},"submit":{"width":28}}}]}"#).unwrap();let s=n.controls["q0"].search_box.as_ref().unwrap();assert_eq!(s.text,"  a Ω  ");assert_eq!(s.clear.as_ref().unwrap().tooltip.as_deref(),Some("Erase"));assert_eq!(s.submit.as_ref().unwrap().width,28);assert_eq!(n.revision,2);assert!(Arc::ptr_eq(&m.controls["legacy"],&n.controls["legacy"]));assert_eq!(m.controls["q0"].search_box.as_ref().unwrap().text,"");
    let no=n.patched(r#"{"revision":2,"controls":[{"id":"q0","search_box":{}}]}"#).unwrap();assert_eq!(no.revision,2);
}
#[test]fn actual_search_box_group_only_and_no_generic_action_attrs(){
    let p=png(0);let field=search("q",&p,&p,"");assert!(RibbonModel::parse(&doc(&field)).is_ok());assert!(RibbonModel::parse(&doc(&field.replace("<searchBox ","<searchBox onAction='No' "))).is_err());assert!(RibbonModel::parse(&doc(&format!("<menu id='m'>{field}</menu>"))).is_err());assert!(RibbonModel::parse(&doc(&field.replace("role=\"submit\"","role='submit' id='foreign'"))).is_err());
}
#[test]fn shared_asset_quota_accounts_for_both_glyphs_and_atomic_swap(){
    let m=model(64,true);let replacement=png(128);let n=m.patched(&json!({"controls":[{"id":"q0","search_box":{"submit":{"icon":{"kind":"png","png":replacement}}}}]}).to_string()).unwrap();assert_eq!(n.revision,2);
    // 128 distinct glyph rasters survive. A normal button cannot escape quota.
    assert_eq!(n.patched(&json!({"controls":[{"id":"spare","icon":{"kind":"png","png":png(129)}}]}).to_string()).unwrap_err(),OUT_OF_RANGE);
    // Drop one unique glyph by using a surviving exact asset, add one new ordinary icon, order-independent.
    let a=json!({"id":"q0","search_box":{"submit":{"icon":{"kind":"png","png":png(1)}}}});let b=json!({"id":"spare","icon":{"kind":"png","png":png(129)}});
    let x=n.patched(&json!({"controls":[a.clone(),b.clone()]}).to_string()).unwrap();let y=n.patched(&json!({"controls":[b,a]}).to_string()).unwrap();assert_eq!(serde_json::to_value(x).unwrap(),serde_json::to_value(y).unwrap());
    let z=n.patched(r#"{"controls":[{"id":"q0","search_box":{"text":"changed"}},{"id":"legacy","text":"ok"}]}"#).unwrap();assert_eq!(z.controls["q0"].search_box.as_ref().unwrap().text,"changed");
}
#[test]fn managed_subtree_replacement_cannot_escape_retained_search_assets(){
    use super::owner_menu::{ManagedDoc,Declaration,Prepared,Profile};let m=model(64,true);let d=ManagedDoc::new(m,vec![Declaration{id:"managed".into(),provider:1,profile:Profile::Regular}]).unwrap();
    let bad=format!("<menuContents><button id='new' imagePng='{}'/></menuContents>",png(128));assert!(matches!(d.prepare("managed",1,d.model.revision,&bad,vec![]),Err(OUT_OF_RANGE)));
    let good=format!("<menuContents><button id='existingAsset' imagePng='{}'/></menuContents>",png(1));let n=match d.prepare("managed",1,d.model.revision,&good,vec![]).unwrap(){Prepared::Publish(v)=>v,_=>panic!("expected publish")};assert!(Arc::ptr_eq(&d.model.controls["q0"],&n.model.controls["q0"]));
}
#[test]fn aggregate_search_text_budget_survives_dynamic_subtree_and_legacy_edit(){
    use super::owner_menu::{ManagedDoc,Declaration,Prepared,Profile};let m=model(260,false);let text="x".repeat(4096);let make=|lo:u16,hi:u16|json!({"controls":(lo..hi).map(|i|json!({"id":format!("q{i}"),"search_box":{"text":text}})).collect::<Vec<_>>()}).to_string();
    let n=m.patched(&make(0,130)).unwrap();assert!(n.text_bytes>130*4096);let d=ManagedDoc::new(n,vec![Declaration{id:"managed".into(),provider:7,profile:Profile::Regular}]).unwrap();let next=match d.prepare("managed",7,d.model.revision,"<menuContents><button id='new'/></menuContents>",vec![]).unwrap(){Prepared::Publish(v)=>v,_=>panic!()};assert_eq!(next.model.text_bytes,d.model.text_bytes);
    assert_eq!(next.model.patched(&make(130,260)).unwrap_err(),OUT_OF_RANGE);
    let (legacy,_)=next.model.editor_commit("legacy",RibbonEdit::Text("longer".into())).unwrap().unwrap();assert_eq!(legacy.text_bytes,next.model.text_bytes+3);
}

#[test]fn actual_builder_editor_only_zero_glyph_partial_and_no_id_reuse(){
    let body=r#"<searchBox id="field" label="Editor" presentation="editorOnly" onDraft="Draft" onSubmit="Submit" maxLength="6" inputMode="asciiDigits" digitLimit="6" text="123" shiftEnter="true"/><button id="other"/>"#;
    let m=RibbonModel::parse(&doc(body)).unwrap();let c=&m.controls["field"];assert!(c.search_box.as_ref().unwrap().is_editor_only());assert!(c.children.is_empty());assert_eq!(m.controls.len(),4);assert_eq!(m.activate("field",None).unwrap_err(),INVALID_SCHEMA);
    let n=m.patched(r#"{"controls":[{"id":"field","search_box":{"text":"12"}}]}"#).unwrap();assert_eq!(n.controls["field"].search_box.as_ref().unwrap().text,"12");assert!(n.patched(r#"{"controls":[{"id":"field","search_box":{"submit":{}}}]}"#).is_err());
}

#[test]
fn actual_search_distinct_draft_clear_and_unchanged_submit_offers() {
    let p=png(0);
    let m=RibbonModel::parse(&doc(&search("q",&p,&p,"  exact ?  "))).unwrap();
    let before=serde_json::to_value(&m).unwrap();
    // Returning to the old owner baseline is still an actual changed local draft.
    let restored=m.search_local_offer("q",SearchLocalIntent::Draft("  exact ?  ".into())).unwrap().unwrap();
    assert_eq!(restored["phase"],"draft");assert_eq!(restored["search_text"],"  exact ?  ");
    let draft=m.search_local_offer("q",SearchLocalIntent::Draft("  next ?  ".into())).unwrap().unwrap();
    assert_eq!(draft["phase"],"draft");assert_eq!(draft["callback"],"Draft");
    assert_eq!(draft["search_text"],"  next ?  ");assert_eq!(draft["search_value_state"],"text");
    let clear=m.search_local_offer("q",SearchLocalIntent::Clear{actual_draft:"  next ?  ".into()}).unwrap().unwrap();
    assert_eq!(clear["phase"],"clear");assert_eq!(clear["callback"],"Clear");
    assert_eq!(clear["search_text"],"");assert_eq!(clear["search_value_state"],"null");
    for (trigger,expected) in [(SearchSubmitTrigger::Enter,"enter"),(SearchSubmitTrigger::ShiftEnter,"shift_enter"),(SearchSubmitTrigger::Glyph,"glyph")] {
        let submit=m.search_submit_offer("q","  exact ?  ".into(),SearchValueState::Text,trigger).unwrap().unwrap();
        assert_eq!(submit["phase"],"request");assert_eq!(submit["callback"],"Submit");assert_eq!(submit["search_trigger"],expected);
        assert_eq!(submit["previous_search_text"],"  exact ?  ");assert_eq!(submit["candidate_differs"],false);
        assert_eq!(submit["generation"],m.generation);assert_eq!(submit["revision"],m.revision);
        assert!(submit.get("source_receipt").is_none());
    }
    for local in [&draft,&clear] {assert!(local.get("search_trigger").is_none());assert!(local.get("source_receipt").is_none());}
    assert_eq!(serde_json::to_value(&m).unwrap(),before);
}

#[test]
fn actual_search_value_state_owner_patch_atomic_and_empty_distinct() {
    let p=png(0);
    let body=search("q",&p,&p,"").replace("<searchBox ","<searchBox valueState='null' ");
    let m=RibbonModel::parse(&doc(&body)).unwrap();let before=serde_json::to_value(&m).unwrap();
    assert_eq!(m.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Null);
    assert!(!m.controls["q"].search_box.as_ref().unwrap().clear_visible());
    let empty=m.search_local_offer("q",SearchLocalIntent::Draft(String::new())).unwrap().unwrap();
    assert_eq!(empty["search_value_state"],"text");assert_eq!(empty["previous_search_value_state"],"null");
    let explicit=m.search_submit_offer("q",String::new(),SearchValueState::Null,SearchSubmitTrigger::Enter).unwrap().unwrap();
    assert_eq!(explicit["search_text"],"");assert_eq!(explicit["search_value_state"],"null");assert_eq!(explicit["candidate_differs"],false);
    let n=m.patched(r#"{"controls":[{"id":"q","search_box":{"text":""}}]}"#).unwrap();
    assert_eq!(n.revision,2);assert_eq!(n.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Text);
    let u=n.patched(r#"{"controls":[{"id":"q","search_box":{"value_state":"unset"}}]}"#).unwrap();
    assert_eq!(u.revision,3);assert_eq!(u.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Unset);
    let w=u.patched(r#"{"controls":[{"id":"q","search_box":{"width":144}}]}"#).unwrap();
    assert_eq!(w.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Unset);
    let text=w.patched(r#"{"controls":[{"id":"q","search_box":{"text":"nonempty"}}]}"#).unwrap();
    assert_eq!(text.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Text);
    let t=serde_json::to_value(&text).unwrap();
    for bad in [r#"{"controls":[{"id":"q","search_box":{"value_state":"null"}}]}"#,
        r#"{"controls":[{"id":"q","search_box":{"value_state":"unset","text":"x"}}]}"#,
        r#"{"controls":[{"id":"q","search_box":{"value_state":null}}]}"#,
        r#"{"controls":[{"id":"q","search_box":{"value_state":"alien"}}]}"#] {
        assert!(text.patched(bad).is_err());assert_eq!(serde_json::to_value(&text).unwrap(),t);
    }
    let cleared=text.patched(r#"{"controls":[{"id":"q","search_box":{"value_state":"null","text":""}}]}"#).unwrap();
    assert_eq!(cleared.controls["q"].search_box.as_ref().unwrap().value_state,SearchValueState::Null);
    assert_eq!(serde_json::to_value(&m).unwrap(),before);
    assert!(RibbonModel::parse(&doc(&body.replace("text=\"\"","text=\"bad\""))).is_err());
}

#[test]
fn actual_search_offer_policy_rejects_hidden_inactive_legacy_and_invalid_trigger() {
    let edit=r#"<searchBox id="q" label="Editor" presentation="editorOnly" onDraft="Draft" onSubmit="Submit" maxLength="6" inputMode="asciiDigits" digitLimit="6" text="123"/><editBox id="legacy"/>"#;
    let body=format!(r#"<customUI><ribbon><tabs><tab id="first"><group id="a">{edit}</group></tab><tab id="second"><group id="b"><button id="other"/></group></tab></tabs></ribbon></customUI>"#);
    let m=RibbonModel::parse(&body).unwrap();
    let enter=|v:&RibbonModel,id:&str,raw:&str|v.search_submit_offer(id,raw.into(),SearchValueState::Text,SearchSubmitTrigger::Enter);
    assert_eq!(enter(&m,"q","12").unwrap().unwrap()["search_text"],"12");
    assert_eq!(enter(&m,"q","12a").unwrap_err(),INVALID_SCHEMA);
    assert_eq!(m.search_submit_offer("q","12".into(),SearchValueState::Null,SearchSubmitTrigger::Enter).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(m.search_submit_offer("q","12".into(),SearchValueState::Text,SearchSubmitTrigger::ShiftEnter).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(m.search_submit_offer("q","12".into(),SearchValueState::Text,SearchSubmitTrigger::Glyph).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(m.search_local_offer("q",SearchLocalIntent::Clear{actual_draft:"123".into()}).unwrap_err(),STALE);
    assert_eq!(enter(&m,"legacy","12").unwrap_err(),INVALID_SCHEMA);
    assert_eq!(enter(&m,"absent","12").unwrap_err(),UNKNOWN_CONTROL);
    let hidden=m.patched(r#"{"controls":[{"id":"q","visible":false}]}"#).unwrap();
    assert_eq!(enter(&hidden,"q","12").unwrap_err(),STALE);
    let disabled=m.patched(r#"{"controls":[{"id":"a","enabled":false}]}"#).unwrap();
    assert_eq!(enter(&disabled,"q","12").unwrap_err(),STALE);
    let (inactive,_)=m.activate("second",None).unwrap();assert_eq!(enter(&inactive,"q","12").unwrap_err(),STALE);
}
