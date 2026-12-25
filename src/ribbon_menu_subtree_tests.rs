// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;

fn decl(id: &str, provider: u64) -> Declaration {
    Declaration {
        id: id.into(),
        provider,
        profile: crate::ribbon::owner_menu::Profile::Regular,
    }
}
fn fixture() -> ManagedDoc {
    let mut m=RibbonModel::parse(r#"<customUI><ribbon><qat id="qat"><item id="pin" ref="stable"/></qat><utilities id="utils" label="Tools"><item id="uPin" ref="stable"/></utilities><tabs><tab id="tab"><group id="group"><menu id="static" label="Static"><menu id="owner" label="Load"/></menu><menu id="other"/><button id="stable" label="Original"/><dropDown id="combo"><item id="existingItem" label="Choice"/></dropDown></group></tab><tab id="second"><group id="secondGroup"><button id="outside"/></group></tab></tabs></ribbon></customUI>"#).unwrap();
    m.generation = 9;
    ManagedDoc::new(m, vec![decl("owner", 10), decl("other", 20)]).unwrap()
}
fn publish(
    d: &ManagedDoc,
    root: &str,
    provider: u64,
    xml: &str,
    nested: Vec<Declaration>,
) -> ManagedDoc {
    match d
        .prepare(root, provider, d.model.revision, xml, nested)
        .unwrap()
    {
        Prepared::Publish(n) => n,
        Prepared::Empty => panic!("unexpected empty reply"),
    }
}
fn fragment(body: &str) -> String {
    format!("<menuContents>{body}</menuContents>")
}
fn path(ids: &[&str]) -> Vec<String> {
    ids.iter().map(|s| (*s).into()).collect()
}
fn state(d: &ManagedDoc) -> serde_json::Value {
    serde_json::to_value(&d.model).unwrap()
}
fn assert_unchanged(
    d: &ManagedDoc,
    before: &serde_json::Value,
    stable: &Arc<RibbonControl>,
    rev: u64,
) {
    assert_eq!(&state(d), before);
    assert_eq!(d.model.revision, rev);
    assert!(Arc::ptr_eq(stable, &d.model.controls["stable"]));
}

#[test]
fn managed_subtree_atomic_replacement_preserves_outside_and_revises_equal_population() {
    let d = fixture();
    let text = fragment(
        r#"<button id="a" label="Action" onAction="Handle"/><menu id="lazy" label="Open"/><toggleButton id="b" label="Check" pressed="true"/><menuSeparator id="s"/>"#,
    );
    let n = publish(&d, "owner", 10, &text, vec![decl("lazy", 11)]);
    assert_eq!(n.model.generation, d.model.generation);
    assert_eq!(n.model.revision, d.model.revision + 1);
    for id in [
        "static", "stable", "combo", "other", "tab", "group", "outside",
    ] {
        assert!(
            Arc::ptr_eq(&d.model.controls[id], &n.model.controls[id]),
            "{id}"
        );
    }
    assert_eq!(
        n.model.controls["owner"].children,
        path(&["a", "lazy", "b", "s"])
    );
    assert!(n.model.controls["b"].pressed);
    assert_eq!(n.provider("lazy"), Some(11));
    assert!(n.is_transient("a") && n.is_transient("lazy"));
    assert!(!n.is_transient("owner") && !n.is_transient("stable"));
    let n2 = publish(&n, "owner", 10, &text, vec![decl("lazy", 11)]);
    assert_eq!(n2.model.revision, n.model.revision + 1);
    assert!(!Arc::ptr_eq(
        &n.model.controls["a"],
        &n2.model.controls["a"]
    ));
    assert!(Arc::ptr_eq(
        &n.model.controls["stable"],
        &n2.model.controls["stable"]
    ));
    let next = publish(
        &n2,
        "owner",
        10,
        &fragment(r#"<button id="new" label="Next"/>"#),
        vec![],
    );
    assert_eq!(next.model.controls["owner"].children, path(&["new"]));
    for id in ["a", "b", "s", "lazy"] {
        assert!(!next.model.controls.contains_key(id));
        assert!(!next.is_transient(id));
    }
    assert!(next.provider("lazy").is_none());
    assert!(d.model.controls["owner"].children.is_empty());
}

#[test]
fn managed_subtree_nested_declarations_have_exact_anchor_incarnation() {
    let d = fixture();
    let n = publish(
        &d,
        "owner",
        10,
        &fragment(r#"<menu id="lazy"/><button id="a"/>"#),
        vec![decl("lazy", 11)],
    );
    let key = n
        .path_identity(&path(&["static", "owner", "lazy"]))
        .unwrap();
    assert_eq!(key.anchor, path(&["tab", "group", "static"]));
    assert_eq!(
        key.path,
        vec![
            ("static".into(), None),
            ("owner".into(), Some(10)),
            ("lazy".into(), Some(11))
        ]
    );
    assert_eq!(n.path_identity(&path(&["lazy"])), Err(STALE));
    assert_eq!(n.path_identity(&path(&["owner"])), Err(STALE));
    assert_eq!(n.path_identity(&path(&["static", "lazy"])), Err(STALE));
    assert_eq!(
        n.path_identity(&path(&["static", "owner", "other"])),
        Err(STALE)
    );
    let nested = publish(&n, "lazy", 11, &fragment(r#"<button id="work"/>"#), vec![]);
    assert!(nested.is_transient("work"));
    assert_eq!(nested.model.controls["lazy"].children, path(&["work"]));
    assert!(Arc::ptr_eq(
        &nested.model.controls["a"],
        &n.model.controls["a"]
    ));
    let rebind = publish(
        &nested,
        "owner",
        10,
        &fragment(r#"<menu id="lazy"/><button id="a"/>"#),
        vec![decl("lazy", 12)],
    );
    assert_ne!(
        key,
        rebind
            .path_identity(&path(&["static", "owner", "lazy"]))
            .unwrap()
    );
    assert!(!rebind.model.controls.contains_key("work"));
    assert!(matches!(
        rebind.prepare(
            "lazy",
            11,
            rebind.model.revision,
            &fragment("<button id=\"never\"/>"),
            vec![]
        ),
        Err(STALE)
    ));
}

#[test]
fn managed_subtree_exact_stale_provider_revision_and_owner_eligibility_fail() {
    let d = fixture();
    let xml = fragment(r#"<button id="a"/>"#);
    assert!(matches!(
        d.prepare("owner", 11, d.model.revision, &xml, vec![]),
        Err(STALE)
    ));
    assert!(matches!(
        d.prepare("owner", 10, d.model.revision + 1, &xml, vec![]),
        Err(STALE)
    ));
    assert!(matches!(
        d.prepare("static", 10, d.model.revision, &xml, vec![]),
        Err(STALE)
    ));
    for change in [
        r#"{"controls":[{"id":"static","visible":false}]}"#,
        r#"{"controls":[{"id":"owner","enabled":false}]}"#,
        r#"{"active_tab":"second"}"#,
    ] {
        let n = d.patch(change).unwrap();
        assert!(matches!(
            n.prepare("owner", 10, n.model.revision, &xml, vec![]),
            Err(STALE)
        ));
        assert_eq!(n.path_identity(&path(&["static", "owner"])), Err(STALE));
    }
}

#[test]
fn managed_subtree_bad_fragments_and_declarations_are_atomic() {
    let d = fixture();
    let before = state(&d);
    let stable = d.model.controls["stable"].clone();
    let rev = d.model.revision;
    for xml in [
        "<menuContents bad=\"1\"/>", "<menuContents>extra</menuContents>",
        "<!DOCTYPE menuContents><menuContents/>", "<menuContents xmlns=\"urn:wrong\"/>",
        "<menuContents><button id=\"stable\"/></menuContents>",
        "<menuContents><button id=\"existingItem\"/></menuContents>",
        "<menuContents><button id=\"qat\"/></menuContents>",
        "<menuContents><button id=\"pin\"/></menuContents>",
        "<menuContents><button id=\"uPin\"/></menuContents>",
        "<menuContents><button id=\"owner\"/></menuContents>",
        "<menuContents><button id=\"a\"/><button id=\"a\"/></menuContents>",
        "<menuContents><button id=\"a\"><button id=\"b\"/></button></menuContents>",
        "<menuContents><menuSeparator/></menuContents>",
        "<menuContents><button id=\"__rune_anon_1\"/></menuContents>",
        "<menuContents><button id=\"a\" idMso=\"x\"/></menuContents>",
        "<menuContents><editBox id=\"nativeEdit\"/></menuContents>",
        "<menuContents><button id=\"a\" getLabel=\"Unowned\"/></menuContents>",
        "<menuContents><menu id=\"fake\"/></menuContents>",
        "<menuContents><splitButton id=\"s\"><button id=\"a\"/><menu id=\"m\"/></splitButton></menuContents>",
        "<menuContents><button id=\"a\" visible=\"invalid\"/></menuContents>",
    ] {
        assert!(d.prepare("owner",10,rev,xml,vec![]).is_err(),"{xml}");
        assert_unchanged(&d,&before,&stable,rev);
    }
    let xml = fragment(r#"<menu id="lazy"/><button id="a"/>"#);
    for declarations in [
        vec![decl("other", 11)],
        vec![decl("owner", 11)],
        vec![decl("a", 11)],
        vec![decl("lazy", 0)],
        vec![decl("lazy", 20)],
        vec![decl("lazy", 11), decl("lazy", 12)],
    ] {
        assert!(d.prepare("owner", 10, rev, &xml, declarations).is_err());
        assert_unchanged(&d, &before, &stable, rev);
    }
    let nonempty = fragment(r#"<menu id="lazy"><button id="a"/></menu>"#);
    assert!(d
        .prepare("owner", 10, rev, &nonempty, vec![decl("lazy", 11)])
        .is_err());
    assert_unchanged(&d, &before, &stable, rev);
}

#[test]
fn managed_subtree_empty_reply_never_reuses_cached_rows_or_changes_model() {
    let d = publish(
        &fixture(),
        "owner",
        10,
        &fragment(r#"<button id="cached"/>"#),
        vec![],
    );
    let before = state(&d);
    let stable = d.model.controls["stable"].clone();
    let rev = d.model.revision;
    for body in [
        "",
        r#"<menuSeparator id="s"/>"#,
        r#"<button id="a" visible="false"/>"#,
    ] {
        assert!(matches!(
            d.prepare("owner", 10, rev, &fragment(body), vec![]),
            Ok(Prepared::Empty)
        ));
        assert_unchanged(&d, &before, &stable, rev);
    }
    // Explanatory disabled menu items are real authored rows, not empty.
    let n = publish(
        &d,
        "owner",
        10,
        &fragment(r#"<button id="blocked" enabled="false"/>"#),
        vec![],
    );
    assert!(!n.model.can_activate("blocked"));
    assert!(!n.model.controls.contains_key("cached"));
}

#[test]
fn managed_subtree_external_refs_rejected_even_for_cached_reused_ids() {
    let d = publish(
        &fixture(),
        "owner",
        10,
        &fragment(r#"<button id="dynamic"/>"#),
        vec![],
    );
    let patch = r#"{"qat":{"items":[{"id":"newPin","command_id":"dynamic"}]}}"#;
    assert!(
        d.model.patched(patch).is_ok(),
        "test must exercise a valid ordinary patch: {patch}"
    );
    assert!(matches!(d.patch(patch), Err(INVALID_SCHEMA)));
    // Utilities membership is immutable in today's patch dialect, but a future
    // bypass or bad imported sidecar must fail the same complete validation.
    let mut utility = d.clone();
    Arc::make_mut(
        &mut Arc::make_mut(&mut utility.model)
            .utilities
            .as_mut()
            .unwrap()
            .items,
    )[0]
    .command_id = "dynamic".into();
    assert_eq!(utility.validate(), Err(INVALID_SCHEMA));
    assert!(matches!(
        utility.prepare(
            "owner",
            10,
            utility.model.revision,
            &fragment(r#"<button id="dynamic"/>"#),
            vec![]
        ),
        Err(INVALID_SCHEMA)
    ));
    // Defense-in-depth if a caller bypasses the managed patch route.
    let mut corrupt = d.clone();
    corrupt.model = Arc::new(
        corrupt
            .model
            .patched(r#"{"qat":{"items":[{"id":"newPin","command_id":"dynamic"}]}}"#)
            .unwrap(),
    );
    let before = state(&corrupt);
    assert!(matches!(
        corrupt.prepare(
            "owner",
            10,
            corrupt.model.revision,
            &fragment(r#"<button id="dynamic"/>"#),
            vec![]
        ),
        Err(INVALID_SCHEMA)
    ));
    assert_eq!(state(&corrupt), before);
}

#[test]
fn managed_subtree_depth_count_and_wire_bound_use_actual_whole_model() {
    let d = fixture();
    let rev = d.model.revision;
    let n = MAX_DEPTH - 3; // owner is depth 4; last candidate exactly over depth 32
    let mut body = String::new();
    for i in 0..n {
        body.push_str(&format!("<menu id=\"nested{i}\">"));
    }
    body.push_str("<button id=\"leaf\"/>");
    for _ in 0..n {
        body.push_str("</menu>");
    }
    assert!(matches!(
        d.prepare("owner", 10, rev, &fragment(&body), vec![]),
        Err(OUT_OF_RANGE)
    ));
    let count = MAX_CONTROLS - d.model.controls.len();
    let body = (0..count)
        .map(|i| format!("<button id=\"node{i}\"/>"))
        .collect::<String>();
    let at = publish(&d, "owner", 10, &fragment(&body), vec![]);
    assert_eq!(at.model.controls.len(), MAX_CONTROLS);
    assert!(matches!(
        at.prepare(
            "other",
            20,
            at.model.revision,
            &fragment("<button id=\"tooMany\"/>"),
            vec![]
        ),
        Err(OUT_OF_RANGE)
    ));
    assert!(matches!(
        d.prepare("owner", 10, rev, &"x".repeat(MAX_XML_BYTES + 1), vec![]),
        Err(OUT_OF_RANGE)
    ));
}

#[test]
fn managed_subtree_aggregate_metadata_bound_across_two_roots() {
    let d = fixture();
    let label = "X".repeat(2000);
    let body = (0..320)
        .map(|i| format!("<button id=\"first{i}\" label=\"{label}\"/>"))
        .collect::<String>();
    let n = publish(&d, "owner", 10, &fragment(&body), vec![]);
    let body = (0..320)
        .map(|i| format!("<button id=\"second{i}\" label=\"{label}\"/>"))
        .collect::<String>();
    assert!(fragment(&body).len() < MAX_XML_BYTES);
    assert!(matches!(
        n.prepare("other", 20, n.model.revision, &fragment(&body), vec![]),
        Err(OUT_OF_RANGE)
    ));
    // A replacement, not an additional root, retires the former budget.
    let n2 = publish(&n, "owner", 10, &fragment(&body), vec![]);
    assert!(!n2.model.controls.contains_key("first0"));
    assert!(n2.model.controls.contains_key("second319"));
}

#[test]
fn managed_subtree_reuses_canonical_icon_raster_across_retained_and_new_controls() {
    let d = fixture();
    let svg="&lt;svg xmlns=&quot;http://www.w3.org/2000/svg&quot; viewBox=&quot;0 0 8 8&quot;&gt;&lt;rect width=&quot;8&quot; height=&quot;8&quot; fill=&quot;red&quot;/&gt;&lt;/svg&gt;";
    let a = fragment(&format!("<button id=\"a\" imageSvg=\"{svg}\"/>"));
    let n = publish(&d, "owner", 10, &a, vec![]);
    let b = fragment(&format!("<button id=\"b\" imageSvg=\"{svg}\"/>"));
    let n2 = publish(&n, "other", 20, &b, vec![]);
    let i1 = n2.model.controls["a"].icon.as_ref().unwrap();
    let i2 = n2.model.controls["b"].icon.as_ref().unwrap();
    assert_eq!(i1, i2);
    let (RibbonIcon::Svg { svg: s1, .. }, RibbonIcon::Svg { svg: s2, .. }) = (i1, i2) else {
        panic!("wrong icon")
    };
    assert!(Arc::ptr_eq(s1, s2));
    assert!(Arc::ptr_eq(&n.model.controls["a"], &n2.model.controls["a"]));
    let bad = fragment(r#"<button id="bad" imageSvg="not an SVG"/>"#);
    assert!(n2
        .prepare("other", 20, n2.model.revision, &bad, vec![])
        .is_err());
    let n3 = publish(&n2, "owner", 10, &a, vec![]);
    let RibbonIcon::Svg { svg: s3, .. } = n3.model.controls["a"].icon.as_ref().unwrap() else {
        panic!()
    };
    assert!(Arc::ptr_eq(s2, s3));
}
