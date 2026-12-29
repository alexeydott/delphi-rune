// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use super::super::check_prolog;
use roxmltree::{Document,ParsingOptions};

fn esc(s:&str)->String {
    s.replace('&',"&amp;").replace('<',"&lt;").replace('>',"&gt;").replace('"',"&quot;").replace('\'',"&apos;")
}
fn png(color:[u8;4])->String {
    let mut bytes=Vec::new();
    {
        let mut encoder=png::Encoder::new(&mut bytes,1,1);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer=encoder.write_header().unwrap();
        writer.write_image_data(&color).unwrap();
    }
    bytes.iter().map(|b|format!("{b:02x}")).collect()
}
fn svg(color:&str)->String {
    format!("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'><rect width='12' height='12' fill='{color}'/></svg>")
}
fn glyph(role:&str,label:&str,attrs:&str)->String {
    format!("<glyph role=\"{role}\" label=\"{label}\" {attrs}/>")
}
fn default_glyphs()->String {
    format!("{}{}",glyph("submit","Find",&format!("imagePng=\"{}\"",png([64,128,255,255]))),
      glyph("clear","Clear",&format!("imageSvg=\"{}\"",esc(&svg("#883311")))))
}
fn xml(attrs:&str,children:&str)->String {
    format!("<searchBox id=\"query\" label=\"Search\" onDraft=\"Draft\" onSubmit=\"Submit\" onClear=\"Clear\" {attrs}>{children}</searchBox>")
}
fn parse_with(s:&str,assets:&mut IconAssets)->Result<SearchBox,Code>{
    checked(s.len()<=1024*1024,OUT_OF_RANGE)?;
    check_prolog(s)?;
    let d=Document::parse_with_options(s,ParsingOptions{allow_dtd:false,nodes_limit:8192,entity_resolver:None}).map_err(|_|INVALID_SCHEMA)?;
    let n=d.root_element();
    SearchBox::from_xml(n,n.tag_name().namespace(),assets)
}
fn parse(s:&str)->Result<SearchBox,Code>{parse_with(s,&mut IconAssets::default())}
fn valid(attrs:&str)->SearchBox{parse(&xml(attrs,&default_glyphs())).unwrap()}

#[test] fn actual_png_svg_two_distinct_roles_and_labels(){
    let m=valid("text=\"  Ω中  \" width=\"180\" maxLength=\"32\" shiftEnter=\"true\" clearVisibility=\"asciiTrimmedNonEmpty\"");
    assert_eq!(m.text,"  Ω中  ");assert_eq!((m.width,m.max_length),(180,32));
    assert!(m.shift_enter);assert!(m.clear_visible());
    assert_eq!((m.on_draft.as_str(),m.on_submit.as_str(),m.on_clear.as_deref().unwrap()),("Draft","Submit","Clear"));
    assert_eq!((m.submit.as_ref().unwrap().label.as_str(),m.clear.as_ref().unwrap().label.as_str()),("Find","Clear"));
    assert!(matches!(m.submit.as_ref().unwrap().icon,RibbonIcon::Png{..}));assert!(matches!(m.clear.as_ref().unwrap().icon,RibbonIcon::Svg{..}));
    let v=serde_json::to_value(&m).unwrap();
    assert_eq!(v["submit"]["icon"]["kind"],"png");assert_eq!(v["clear"]["icon"]["kind"],"svg");
}
#[test] fn explicit_kind_not_legacy_editbox(){
    let s=xml("",&default_glyphs());
    assert_eq!(parse(&s.replace("searchBox","editBox")).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(parse(&xml("onChange=\"legacy\"",&default_glyphs())).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(parse(&xml("onAction=\"legacy\"",&default_glyphs())).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn default_plain_and_no_implicit_shift(){
    let m=valid("");assert_eq!(m.width,120);assert_eq!(m.max_length,256);
    assert!(!m.shift_enter);assert!(!m.clear_visible());assert_eq!(m.input_policy,SearchInputPolicy::Plain);
    assert!(m.accepts_draft("spaces Ω").is_ok());
}
#[test] fn explicit_clear_visibility_distinguishes_unicode_space(){
    let a=valid("clearVisibility=\"asciiTrimmedNonEmpty\" text=\"  \"");
    assert!(!a.clear_visible());assert!(a.clear_visible_for("\u{a0}"));assert!(a.clear_visible_for("x"));
    let b=valid("clearVisibility=\"unicodeTrimmedNonEmpty\"");
    assert!(!b.clear_visible_for("\u{a0}"));
    let c=valid("clearVisibility=\"nonEmpty\" text=\" \"");
    assert!(c.clear_visible());
}
#[test] fn partial_masked_digits_are_valid_not_completion_gate(){
    let m=valid("inputMode=\"asciiDigits\" digitLimit=\"6\" maxLength=\"12\" text=\"123\" shiftEnter=\"true\"");
    assert_eq!(m.input_policy,SearchInputPolicy::AsciiDigits{digit_limit:6});
    for t in ["","1","123","123456"]{assert!(m.accepts_draft(t).is_ok());}
    assert_eq!(m.accepts_draft("1234567").unwrap_err(),OUT_OF_RANGE);
    for t in ["12a","١٢٣","１２３"," 12","1.2"]{assert_eq!(m.accepts_draft(t).unwrap_err(),INVALID_SCHEMA)}
    // No minimum length or "complete mask" submit condition in metadata.
    assert!(m.shift_enter);
}
#[test] fn invalid_mask_declarations_rejected(){
    for a in ["inputMode=\"asciiDigits\"","digitLimit=\"6\"","inputMode=\"plain\" digitLimit=\"3\"",
        "inputMode=\"made-up\" digitLimit=\"1\""]{
        assert_eq!(parse(&xml(a,&default_glyphs())).unwrap_err(),INVALID_SCHEMA);
    }
    assert_eq!(parse(&xml("inputMode=\"asciiDigits\" digitLimit=\"0\"",&default_glyphs())).unwrap_err(),OUT_OF_RANGE);
    assert_eq!(parse(&xml("inputMode=\"asciiDigits\" digitLimit=\"5\" maxLength=\"4\"",&default_glyphs())).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn scalar_limit_exact_utf8_not_bytes(){
    let m=valid("maxLength=\"2\" text=\"🩵中\"");
    assert_eq!(m.text.chars().count(),2);
    assert_eq!(m.accepts_draft("🩵中a").unwrap_err(),OUT_OF_RANGE);
    assert_eq!(parse(&xml("maxLength=\"1\" text=\"🩵中\"",&default_glyphs())).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn control_and_separator_chars_rejected(){
    let m=valid("");
    for t in ["a\0","a\n","a\r","a\t","a\u{2028}","a\u{2029}"]{
       assert_eq!(m.accepts_draft(t).unwrap_err(),INVALID_SCHEMA)
    }
}
#[test] fn required_explicit_owner_identity_and_callbacks(){
    let s=xml("",&default_glyphs());
    for a in ["id=\"query\" ","label=\"Search\" ","onDraft=\"Draft\" ","onSubmit=\"Submit\" ","onClear=\"Clear\" "] {
        assert_eq!(parse(&s.replace(a,"")).unwrap_err(),INVALID_SCHEMA);
    }
    assert_eq!(parse(&s.replace("id=\"query\"","id=\"__rune_anon_42\"")).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(parse(&s.replace("onSubmit=\"Submit\"","onSubmit=\"wrong callback\"")).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn explicit_accessible_labels_not_empty(){
    let s=xml("",&default_glyphs());
    assert_eq!(parse(&s.replace("label=\"Search\"","label=\"   \"")).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(parse(&s.replace("label=\"Clear\"","label=\"\"")).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn common_schema_unknown_and_invalid_attrs_rejected(){
    for a in ["visible=\"maybe\"","enabled=\"2\"","getLabel=\"not valid\"","keytip=\"long\"","unrelated=\"x\"","shiftEnter=\"maybe\"","clearVisibility=\"none\""]{
        assert_eq!(parse(&xml(a,&default_glyphs())).unwrap_err(),INVALID_SCHEMA)
    }
    assert!(parse(&xml("visible=\"false\" enabled=\"true\" keytip=\"xy\" tooltip=\"help\"",&default_glyphs())).is_ok());
}
#[test] fn width_ranges_are_explicit(){
    for a in ["width=\"0\"","width=\"23\"","width=\"2049\"","maxLength=\"0\"","maxLength=\"4097\""] {
        assert_eq!(parse(&xml(a,&default_glyphs())).unwrap_err(),OUT_OF_RANGE)
    }
    let s=xml("",&default_glyphs()).replace("role=\"submit\"","role=\"submit\" width=\"65\"");
    assert_eq!(parse(&s).unwrap_err(),OUT_OF_RANGE);
    assert!(parse(&xml("width=\"24\"",&default_glyphs())).is_ok());
}
#[test] fn exactly_two_roles_order_independent(){
    let submit=glyph("submit","Find",&format!("imagePng=\"{}\"",png([1,2,3,255])));
    let clear=glyph("clear","Clear",&format!("imagePng=\"{}\"",png([2,3,4,255])));
    let m=parse(&xml("",&format!("{clear}{submit}"))).unwrap();
    assert_eq!(m.submit.as_ref().unwrap().label,"Find");assert_eq!(m.clear.as_ref().unwrap().label,"Clear");
    for b in [submit.clone(),clear.clone(),format!("{submit}{submit}{clear}"),format!("{submit}{clear}{clear}"),format!("{submit}<button id=\"fake\"/>{clear}")]{
        assert_eq!(parse(&xml("",&b)).unwrap_err(),INVALID_SCHEMA)
    }
}
#[test] fn internal_glyph_no_generic_activation_or_nested_children(){
    let s=xml("",&default_glyphs());
    for a in [" onAction=\"Command\""," id=\"separate\""," keytip=\"X\""]{
        assert_eq!(parse(&s.replace(" role=\"submit\"",&format!(" role=\"submit\"{a}"))).unwrap_err(),INVALID_SCHEMA)
    }
    let s=s.replacen("/>","><glyph role=\"submit\"/></glyph>",1);
    assert_eq!(parse(&s).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn namespace_and_non_whitespace_text_are_rejected(){
    let s=xml("",&default_glyphs());
    assert!(parse(&s.replace("<searchBox","<searchBox xmlns=\"http://schemas.microsoft.com/office/2009/07/customui\"")).is_ok());
    assert_eq!(parse(&s.replace(" role=\"submit\""," xmlns=\"foreign\" role=\"submit\"")).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(parse(&s.replace("</searchBox>","unexpected character data</searchBox>")).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn icon_required_no_placeholder_or_mixed_input(){
    let s=xml("",&format!("{}{}",glyph("submit","Find",""),glyph("clear","Clear",&format!("imagePng=\"{}\"",png([1,2,3,255])))));
    assert_eq!(parse(&s).unwrap_err(),INVALID_SCHEMA);
    let s=xml("",&default_glyphs()).replace("role=\"submit\"","role=\"submit\" imageFont=\"Arial\" imageGlyph=\"A\"");
    assert_eq!(parse(&s).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn actual_png_decoder_rejects_tail_and_invalid_bytes(){
    let bad=format!("{}0000000049454e44ae426082",png([1,2,3,255]));
    let b=format!("{}{}",glyph("submit","Find",&format!("imagePng=\"{bad}\"")),glyph("clear","Clear",&format!("imagePng=\"{}\"",png([4,5,6,255]))));
    assert_eq!(parse(&xml("",&b)).unwrap_err(),INVALID_SCHEMA);
    let b=b.replace(&bad,"zzzz");
    assert_eq!(parse(&xml("",&b)).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn actual_png_bounds_reject_oversize_dimensions(){
    let mut raw=png([1,2,3,255]);raw.replace_range(32..40,"00000101");
    let b=format!("{}{}",glyph("submit","Find",&format!("imagePng=\"{raw}\"")),glyph("clear","Clear",&format!("imagePng=\"{}\"",png([4,5,6,255]))));
    assert_eq!(parse(&xml("",&b)).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn actual_svg_rejects_external_reference_and_script(){
    for bad in ["<svg xmlns='http://www.w3.org/2000/svg'><use href='https://example.invalid/a'/></svg>",
        "<svg xmlns='http://www.w3.org/2000/svg'><script/></svg>",
        "<svg xmlns='http://www.w3.org/2000/svg'><rect fill='url(https://example.invalid/a)'/></svg>"]{
        let child=glyph("submit","Find",&format!("imageSvg=\"{}\"",esc(bad)));
        let b=format!("<glyph role=\"clear\" label=\"Clear\" imagePng=\"{}\"/>{child}",png([1,2,3,255]));
        assert_eq!(parse(&xml("",&b)).unwrap_err(),INVALID_SCHEMA);
    }
}
#[test] fn actual_installed_font_descriptor_resolves_and_unavailable_rejects(){
    let mut actual=None;
    // Use exact installed families appropriate to the supported host.
    // This is not a font fallback: each candidate must parse and resolve
    // its real glyph; the unavailable-family negative stays unconditional.
    #[cfg(target_os="linux")]
    let families=["DejaVu Sans","Liberation Sans","FreeSans"];
    #[cfg(not(target_os="linux"))]
    let families=["Arial","Segoe UI Symbol","Tahoma"];
    for family in families {
        let attrs=format!("imageFont=\"{family}\" imageGlyph=\"A\"");
        let b=format!("{}{}",glyph("submit","Find",&attrs),glyph("clear","Clear",&format!("imagePng=\"{}\"",png([1,2,3,255]))));
        if let Ok(m)=parse(&xml("",&b)) {
            assert!(matches!(m.submit.as_ref().unwrap().icon,RibbonIcon::Font{..}));
            actual=Some(family);break
        }
    }
    assert!(actual.is_some(),"actual installed font unavailable in this native fixture");
    let b=format!("{}{}",glyph("submit","Find","imageFont=\"No such exact family ZZ42\" imageGlyph=\"A\""),
        glyph("clear","Clear",&format!("imagePng=\"{}\"",png([1,2,3,255]))));
    assert_eq!(parse(&xml("",&b)).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn actual_shared_asset_budget_counts_two_glyphs_per_composite(){
    let mut assets=IconAssets::default();
    for n in 0..64u32 {
        let a=svg(&format!("#{:06x}",2*n+1));
        let b=svg(&format!("#{:06x}",2*n+2));
        let children=format!("{}{}",glyph("submit","Find",&format!("imageSvg=\"{}\"",esc(&a))),
            glyph("clear","Clear",&format!("imageSvg=\"{}\"",esc(&b))));
        parse_with(&xml("",&children),&mut assets).unwrap();
    }
    let children=format!("{}{}",glyph("submit","Find",&format!("imageSvg=\"{}\"",esc(&svg("#000081")))),
        glyph("clear","Clear",&format!("imageSvg=\"{}\"",esc(&svg("#000082")))));
    assert_eq!(parse_with(&xml("",&children),&mut assets).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn actual_expanded_asset_reference_budget_counts_reuse_for_both_glyphs(){
    let mut assets=IconAssets::default();
    let svg=format!("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 12 12'><!--{}--><rect width='10' height='10'/></svg>"," ".repeat(33000));
    let a=format!("imageSvg=\"{}\"",esc(&svg));
    let children=format!("{}{}",glyph("submit","Find",&a),glyph("clear","Clear",&a));
    for _ in 0..15 { parse_with(&xml("",&children),&mut assets).unwrap(); }
    assert_eq!(parse_with(&xml("",&children),&mut assets).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn owner_patch_validates_exact_new_text_without_changing_callback_policy(){
    let m=valid("text=\"before\" shiftEnter=\"true\"");
    let p:SearchBoxPatch=serde_json::from_str(r#"{"text":"  after Ω  ","width":220,"max_length":20}"#).unwrap();
    let mut a=IconAssets::default();m.seed_assets(&mut a);
    let got=m.apply_owner_patch(p,&mut a).unwrap();
    assert_eq!(got.text,"  after Ω  ");assert_eq!(got.width,220);assert_eq!(got.max_length,20);
    assert_eq!(got.on_draft,m.on_draft);assert_eq!(got.on_clear,m.on_clear);assert!(got.shift_enter);
    assert_eq!(m.text,"before");assert_eq!(got.submit.as_ref().unwrap().icon,m.submit.as_ref().unwrap().icon);
}
#[test] fn owner_patch_rejects_hidden_null_or_route_changes(){
    for s in [r#"{"text":null}"#,r#"{"max_length":null}"#,r#"{"submit":{"icon":null}}"#,
        r#"{"on_submit":"other"}"#,r#"{"shift_enter":true}"#,r#"{"clear_visibility":"nonEmpty"}"#]{
        assert!(serde_json::from_str::<SearchBoxPatch>(s).is_err(),"{s}");
    }
}
#[test] fn owner_patch_glyph_asset_replacement_keeps_other_immutable(){
    let m=valid("");
    let b=serde_json::json!({"submit":{"label":"Locate","icon":{"kind":"png","png":png([10,20,30,128])}}});
    let p:SearchBoxPatch=serde_json::from_value(b).unwrap();
    let mut a=IconAssets::default();m.seed_assets(&mut a);
    let got=m.apply_owner_patch(p,&mut a).unwrap();
    assert_eq!(got.submit.as_ref().unwrap().label,"Locate");assert_ne!(got.submit.as_ref().unwrap().icon,m.submit.as_ref().unwrap().icon);
    assert_eq!(got.clear,m.clear);assert_eq!(m.submit.as_ref().unwrap().label,"Find");
}
#[test] fn owner_patch_failure_does_not_mutate_existing_composite(){
    let m=valid("text=\"correct\"");
    let p:SearchBoxPatch=serde_json::from_value(serde_json::json!({"submit":{"label":"replacement"},"clear":{"icon":{"kind":"png","png":"not-png"}}})).unwrap();
    let mut a=IconAssets::default(); m.seed_assets(&mut a);
    assert_eq!(m.apply_owner_patch(p,&mut a).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(m.submit.as_ref().unwrap().label,"Find");assert_eq!(m.text,"correct");
    let p:SearchBoxPatch=serde_json::from_value(serde_json::json!({"max_length":2})).unwrap();
    assert_eq!(m.apply_owner_patch(p,&mut IconAssets::default()).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn unchanged_models_seed_and_keep_both_actual_icon_references(){
    let m=valid("");
    let mut a=IconAssets::default();m.seed_assets(&mut a);
    m.keep_assets(&mut a).unwrap();m.keep_assets(&mut a).unwrap();
    let got=m.apply_owner_patch(SearchBoxPatch::default(),&mut a).unwrap();
    assert_eq!(m,got);
}
#[test] fn masked_policy_patch_does_not_implicitly_shrink_authored_filter(){
    let m=valid("inputMode=\"asciiDigits\" digitLimit=\"6\" maxLength=\"12\" text=\"123\"");
    let p:SearchBoxPatch=serde_json::from_value(serde_json::json!({"max_length":4})).unwrap();
    assert_eq!(m.apply_owner_patch(p,&mut IconAssets::default()).unwrap_err(),OUT_OF_RANGE);
    let p:SearchBoxPatch=serde_json::from_value(serde_json::json!({"text":"12x"})).unwrap();
    assert_eq!(m.apply_owner_patch(p,&mut IconAssets::default()).unwrap_err(),INVALID_SCHEMA);
}


#[test]
fn named_patch_boundaries_reject_positional_arrays_duplicate_unknown_and_null(){
    let invalid=[
        "[]", r#"["draft",120,256]"#, "null", "false",
        r#"{"submit":[]}"#, r#"{"clear":["clear",null,22]}"#,
        r#"{"submit":null}"#, r#"{"clear":null}"#,
        r#"{"text":null}"#, r#"{"max_length":null}"#,
        r#"{"text":"a","text":"b"}"#, r#"{"submit":{},"submit":{}}"#,
        r#"{"submit":{"label":"a","label":"b"}}"#,
        r#"{"clear":{"width":22,"width":24}}"#,
        r#"{"submit":{"label":null}}"#, r#"{"clear":{"icon":null}}"#,
        r#"{"submit":{"onAction":"bad"}}"#,
        r#"{"clear":{"icon":["png","bad"]}}"#,
    ];
    for v in invalid { assert!(serde_json::from_str::<SearchBoxPatch>(v).is_err(),"accepted {v}"); }
    let m=valid("");let patch=serde_json::from_str::<SearchBoxPatch>(r#"{"submit":{"tooltip":null},"clear":{"width":24}}"#).unwrap();
    let mut assets=IconAssets::default();m.seed_assets(&mut assets);
    let n=m.apply_owner_patch(patch,&mut assets).unwrap();assert_eq!(n.submit.as_ref().unwrap().tooltip,None);assert_eq!(n.clear.as_ref().unwrap().width,24);
}


#[test]
fn explicit_editor_only_has_no_glyph_no_clear_command_and_partial_mask(){
    let node=r#"<searchBox id="field" label="Editor" presentation="editorOnly" onDraft="Draft" onSubmit="Submit" inputMode="asciiDigits" digitLimit="6" text="123" shiftEnter="true"/>"#;
    let m=parse(node).unwrap();assert!(m.is_editor_only());assert!(m.submit.is_none()&&m.clear.is_none()&&m.on_clear.is_none()&&m.clear_visibility.is_none());assert!(m.shift_enter);assert_eq!(m.text,"123");assert!(m.accepts_draft("12").is_ok()&&m.accepts_draft("").is_ok());assert!(!m.clear_visible_for("123"));
    let state=serde_json::to_value(&m).unwrap();assert_eq!(state["presentation"],"editorOnly");for key in ["submit","clear","on_clear","clear_visibility"]{assert!(state.get(key).is_none());}
    for bad in [node.replace("presentation=\"editorOnly\"","presentation='composite'"),node.replace("onDraft=", "onClear='Clear' onDraft="),node.replace("onDraft=", "clearVisibility='nonEmpty' onDraft="),node.replace("/>",&format!(">{}</searchBox>",default_glyphs())),node.replace("presentation=\"editorOnly\"","presentation='other'")] {assert!(parse(&bad).is_err(),"{bad}");}
    let mut a=IconAssets::default();m.seed_assets(&mut a);m.keep_assets(&mut a).unwrap();let candidate=m.apply_owner_patch(serde_json::from_str(r#"{"text":"12"}"#).unwrap(),&mut a).unwrap();assert_eq!(candidate.text,"12");for bad in [r#"{"submit":{}}"#,r#"{"clear":{"label":"bad"}}"#]{assert_eq!(m.apply_owner_patch(serde_json::from_str(bad).unwrap(),&mut IconAssets::default()).unwrap_err(),INVALID_SCHEMA);}
}
