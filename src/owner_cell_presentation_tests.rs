// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use serde_json::{json,Value};
const SVG:&str="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect x='1' y='1' width='22' height='22' fill='#11cc77'/></svg>";
const PNG:&str="89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d240000001549444154789c6310f920f21f8819188044038801003a1405e043ecdda80000000049454e44ae426082";
fn columns()->Vec<Column>{vec![Column{key:"left".into(),label:"Left".into(),width:80.,editable:false},Column{key:"right".into(),label:"Right".into(),width:200.,editable:false}]}
fn rows()->Vec<Row>{vec![Row{key:"i:9007199254740993".into(),cells:vec!["Same".into(),"A\nline".into()]},Row{key:"i:-9223372036854775808".into(),cells:vec!["Same".into(),"B".into()]},Row{key:"s:dXBwZXI".into(),cells:vec!["Same".into(),"C".into()]}]}
fn input(v:Value)->Input {serde_json::from_value::<Object<Input>>(v).unwrap().0}
fn plain()->Value{json!({"assets":[],"row_heights":[],"cells":[]})}
fn art(key:&str)->Value{json!({"key":key,"icon":{"kind":"png","png":PNG}})}
fn dec(row:&str,col:&str,asset:&str,action:bool)->Value{json!({"row":row,"column":col,"mode":"icon_text","icon":asset,"icon_action":action})}
fn prepared(v:Value,press:bool)->Result<Presentation,Code>{Presentation::prepare(input(v),&rows(),&columns(),press,None)}

#[test] fn exact_sparse_cells_and_variable_row_prefix(){
    let r=rows();let c=columns();
    let v=json!({"assets":[art("mark")],"row_heights":[{"row":r[2].key,"height_dip":74.5},{"row":r[0].key,"height_dip":36.25}],"cells":[
        {"row":r[2].key,"column":"right","mode":"text","wrap":true,"hint":{"region":"cell","text":"First\nSecond"}},
        {"row":r[0].key,"column":"left","mode":"icon_only","icon":"mark","accessible_name":"Open source","icon_action":true,"hint":{"region":"icon","text":"Open"}}
    ]});
    let p=prepared(v,true).unwrap();assert_eq!(p.row_extent(0),Some((0.,36.25)));assert_eq!(p.row_extent(1),Some((36.25,28.)));assert_eq!(p.row_extent(2),Some((64.25,74.5)));assert!(p.row_extent(3).is_none());assert!(p.row_extent(usize::MAX).is_none());
    assert_eq!(p.cell(0,0).unwrap().mode,Mode::IconOnly);assert_eq!(p.cell(0,0).unwrap().icon_size,Some(16));assert_eq!(p.cell(0,0).unwrap().gap,None);
    assert!(p.cell(2,1).unwrap().wrap);assert!(p.cell(2,0).is_none());assert_eq!(p.icon_actions().collect::<Vec<_>>(),vec![Cell{row:r[0].key.clone(),column:c[0].key.clone()}]);
    assert_eq!(p.asset("mark").unwrap(),&p.assets[0].icon);
    let wire=serde_json::to_value(&p).unwrap();assert!(wire.get("prefix").is_none());assert!(wire.get("cells_by_index").is_none());assert_eq!(wire["cells"][0]["row"],r[0].key);
    let again=Presentation::prepare(input(wire),&r,&c,true,Some(&p)).unwrap();assert_eq!(p,again);
}
#[test] fn strict_named_records_nulls_and_duplicate_members(){
    for raw in [r#"[]"#,r#"null"#,r#"{"assets":[],"row_heights":[],"cells":[],"extra":0}"#,
        r#"{"assets":[["key",{}]],"row_heights":[],"cells":[]}"#,
        r#"{"assets":[],"row_heights":[["row",30]],"cells":[]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[["r","c","text"]]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","row":"r","column":"c","mode":"text"}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":{"text":null}}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":"text","icon":null}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":"text","hint":null}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":"text","hint":["cell","text"]}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":"text","hint":{"region":{"cell":null},"text":"text"}}]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[{"row":"r","column":"c","mode":"text","hint":{"region":"cell","text":"text","x":0}}]}"#,
        r#"{"assets":[],"assets":[],"row_heights":[],"cells":[]}"#,
        r#"{"assets":[{"key":"a","icon":{"kind":"png","png":"x","extra":0}}],"row_heights":[],"cells":[]}"#]{
        assert!(serde_json::from_str::<Object<Input>>(raw).is_err(),"{raw}");
    }
}
#[test] fn duplicate_unknown_unowned_references_fail_before_decode(){
    let r=rows();let d=dec(&r[0].key,"left","mark",true);
    let cases=[json!({"assets":[art("mark"),art("mark")],"row_heights":[],"cells":[d.clone()]}),
        json!({"assets":[art("mark")],"row_heights":[],"cells":[d.clone(),d.clone()]}),
        json!({"assets":[art("mark")],"row_heights":[],"cells":[dec("unknown","left","mark",true)]}),
        json!({"assets":[art("mark")],"row_heights":[],"cells":[dec(&r[0].key,"unknown","mark",true)]}),
        json!({"assets":[art("mark")],"row_heights":[],"cells":[dec(&r[0].key,"left","missing",true)]}),
        json!({"assets":[art("mark")],"row_heights":[],"cells":[]}),
        json!({"assets":[],"row_heights":[{"row":"missing","height_dip":30}],"cells":[]}),
        json!({"assets":[],"row_heights":[{"row":r[0].key,"height_dip":30},{"row":r[0].key,"height_dip":30}],"cells":[]})];
    for v in cases{assert_eq!(prepared(v,true).unwrap_err(),INVALID_SCHEMA);}
    assert_eq!(prepared(json!({"assets":[art("mark")],"row_heights":[],"cells":[d]}),false).unwrap_err(),INVALID_SCHEMA);
}
#[test] fn mode_accessible_hint_and_extent_bounds(){
    let source_rows=rows();let row=&source_rows[0].key;
    for cell in [json!({"row":row,"column":"left","mode":"icon_only","icon":"mark"}),
        json!({"row":row,"column":"left","mode":"icon_only","icon":"mark","accessible_name":"x","wrap":true}),
        json!({"row":row,"column":"left","mode":"icon_only","icon":"mark","accessible_name":"a\n"}),
        json!({"row":row,"column":"left","mode":"icon_only","icon":"mark","accessible_name":"a","gap":4}),
        json!({"row":row,"column":"left","mode":"icon_text","icon":"mark","hint":{"region":"icon","text":"invalid\rtext"}}),
        json!({"row":row,"column":"left","mode":"icon_text","icon":"mark","hint":{"region":"icon","text":"x\n".repeat(17)}})]{
        assert_eq!(prepared(json!({"assets":[art("mark")],"row_heights":[],"cells":[cell]}),true).unwrap_err(),INVALID_SCHEMA);
    }
    for cell in [json!({"row":row,"column":"left","mode":"text","icon_action":true}),json!({"row":row,"column":"left","mode":"text","hint":{"region":"icon","text":"x"}}),json!({"row":row,"column":"left","mode":"text","icon_size":16})]{
        assert_eq!(prepared(json!({"assets":[],"row_heights":[],"cells":[cell]}),true).unwrap_err(),INVALID_SCHEMA);
    }
    for h in [0.,11.99,512.01,-1.]{assert_eq!(prepared(json!({"assets":[],"row_heights":[{"row":row,"height_dip":h}],"cells":[]}),true).unwrap_err(),OUT_OF_RANGE);}
    let all=(0..MAX_ROWS).map(|i|Row{key:i.to_string(),cells:vec![String::new();2]}).collect::<Vec<_>>();
    let mut v=plain();v["row_heights"]=json!(all.iter().map(|r|json!({"row":r.key,"height_dip":512})).collect::<Vec<_>>());
    assert_eq!(Presentation::prepare(input(v),&all,&columns(),true,None).unwrap_err(),OUT_OF_RANGE);
}
#[test] fn shared_validated_raster_and_source_rename_no_orphan(){
    let r=rows();let v=json!({"assets":[art("one"),art("two")],"row_heights":[],"cells":[dec(&r[0].key,"left","one",true),dec(&r[1].key,"right","two",false)]});
    let p=prepared(v,true).unwrap();let get=|x:&RibbonIcon| match x{RibbonIcon::Png{png,raster}=>{assert_eq!(raster.area(),4);png.clone()},_=>panic!()};
    assert!(std::sync::Arc::ptr_eq(&get(p.asset("one").unwrap()),&get(p.asset("two").unwrap())));
    let next=Presentation::prepare(input(json!({"assets":[art("renamed")],"row_heights":[],"cells":[dec(&r[2].key,"left","renamed",false)]})),&r,&columns(),true,Some(&p)).unwrap();
    assert!(next.asset("one").is_none());assert!(next.asset("two").is_none());assert!(next.cell(0,0).is_none());assert!(std::sync::Arc::ptr_eq(&get(p.asset("one").unwrap()),&get(next.asset("renamed").unwrap())));
    // Invalid new candidate never writes into the live model or its shared raster.
    let bad=json!({"assets":[{"key":"bad","icon":{"kind":"svg","svg":"<svg><image href='https://example.invalid/x'/></svg>"}}],"row_heights":[],"cells":[dec(&r[0].key,"left","bad",true)]});
    assert!(Presentation::prepare(input(bad),&r,&columns(),true,Some(&next)).is_err());assert!(next.asset("renamed").is_some());
    let svg=json!({"assets":[{"key":"vector","icon":{"kind":"svg","svg":SVG}}],"row_heights":[],"cells":[dec(&r[0].key,"left","vector",false)]});assert!(prepared(svg,true).is_ok());
}
#[test] fn streaming_named_sequence_limit(){
    let oversized=json!({"assets":(0..=MAX_ASSETS).map(|i|art(&i.to_string())).collect::<Vec<_>>(),"row_heights":[],"cells":[]});
    assert!(serde_json::from_str::<Object<Input>>(&oversized.to_string()).err().unwrap().to_string().starts_with(SEQUENCE_LIMIT));
}

#[test] fn icon_text_without_visible_text_requires_explicit_accessible_name(){
    let mut r=rows();r[0].cells[0]=" \t".into();let c=columns();
    for action in [false,true]{
        let v=json!({"assets":[art("mark")],"row_heights":[],"cells":[dec(&r[0].key,"left","mark",action)]});
        assert_eq!(Presentation::prepare(input(v),&r,&c,true,None).unwrap_err(),INVALID_SCHEMA);
        let mut d=dec(&r[0].key,"left","mark",action);d["accessible_name"]=json!("Meaningful visual mark");
        let v=json!({"assets":[art("mark")],"row_heights":[],"cells":[d]});
        assert!(Presentation::prepare(input(v),&r,&c,true,None).is_ok());
    }
}
#[test] fn entirely_transparent_raster_cannot_own_icon_action(){
    let mut bytes=Vec::new();{
        let mut encoder=png::Encoder::new(&mut bytes,2,1);encoder.set_color(png::ColorType::Rgba);encoder.set_depth(png::BitDepth::Eight);
        let mut writer=encoder.write_header().unwrap();writer.write_image_data(&[255,0,0,0,0,255,0,0]).unwrap();
    }
    let source=bytes.iter().map(|b|format!("{b:02x}")).collect::<String>();
    let raster=crate::image::decode(&bytes).unwrap();assert!(!raster.has_ink());
    assert!(crate::image::Raster::from_rgba(1,1,vec![0,0,0,1]).has_ink());
    let r=rows();let asset=json!({"key":"clear","icon":{"kind":"png","png":source}});
    let passive=json!({"assets":[asset.clone()],"row_heights":[],"cells":[dec(&r[0].key,"left","clear",false)]});
    let old=prepared(passive,true).unwrap();assert!(old.asset("clear").is_some());
    let active=json!({"assets":[asset],"row_heights":[],"cells":[dec(&r[0].key,"left","clear",true)]});
    assert_eq!(Presentation::prepare(input(active),&r,&columns(),true,Some(&old)).unwrap_err(),INVALID_SCHEMA);
    assert!(!old.cell(0,0).unwrap().icon_action);
}


#[test] fn a2_blank_visual_preserves_source_value_and_requires_meaningful_explicit_name(){
    let r=rows();let key=&r[0].key;
    let source=r[0].cells[0].clone();
    let page=|d|json!({"assets":[],"row_heights":[],"cells":[d]});
    let good=json!({"row":key,"column":"left","mode":"blank","accessible_name":"Source value, visually hidden"});
    let p=prepared(page(good.clone()),true).unwrap();let d=p.cell(0,0).unwrap();
    assert_eq!(d.mode,Mode::Blank);assert_eq!(r[0].cells[0],source);assert!(p.icon_actions().next().is_none());assert!(p.region_actions().next().is_none());
    let wire=serde_json::to_value(&p).unwrap();assert_eq!(wire["cells"][0]["mode"],"blank");assert!(wire["cells"][0].get("icon").is_none());
    assert_eq!(Presentation::prepare(input(wire),&r,&columns(),true,Some(&p)).unwrap(),p);
    for bad_name in ["", "\u{00a0}\t", "\u{200b}\u{200d}", "\u{e000}", "\nLabel", "—"]{
        let mut d=good.clone();d["accessible_name"]=json!(bad_name);assert_eq!(prepared(page(d),true).unwrap_err(),INVALID_SCHEMA);
    }
    for (name,val) in [("wrap",json!(true)),("icon",json!("mark")),("icon_size",json!(16)),("gap",json!(4)),("icon_action",json!(true)),("hint",json!({"region":"icon","text":"wrong"}))]{
        let mut d=good.clone();d[name]=val;assert_eq!(prepared(page(d),true).unwrap_err(),INVALID_SCHEMA);
    }
    let mut no_name=good.clone();no_name.as_object_mut().unwrap().remove("accessible_name");assert_eq!(prepared(page(no_name),true).unwrap_err(),INVALID_SCHEMA);
    let mut unicode=good;unicode["accessible_name"]=json!("\u{5217}\u{540d}\u{1d49c}");assert!(prepared(page(unicode),true).is_ok());
}

#[test] fn a2_leading_band_explicit_art_scope_and_exclusive_action_membership(){
    let r=rows();let row=&r[0].key;let mut d=dec(row,"left","mark",false);
    d["action_region"]=json!({"kind":"leading_band","width_dip":23.5,"requires_art":true});
    let page=|d|json!({"assets":[art("mark")],"row_heights":[],"cells":[d]});
    let p=prepared(page(d.clone()),true).unwrap();assert!(p.icon_actions().next().is_none());
    assert_eq!(p.region_actions().collect::<Vec<_>>(),vec![Cell{row:row.clone(),column:"left".into()}]);
    assert_eq!(p.cell(0,0).unwrap().action_region.as_ref().unwrap().width_dip,23.5);
    let wire=serde_json::to_value(&p).unwrap();assert_eq!(wire["cells"][0]["action_region"]["requires_art"],true);assert_eq!(Presentation::prepare(input(wire),&r,&columns(),true,Some(&p)).unwrap(),p);
    for bad in [0.,3.99,4.,20.99,80.01,129.,-1.]{let mut x=d.clone();x["action_region"]["width_dip"]=json!(bad);assert_eq!(prepared(page(x),true).unwrap_err(),OUT_OF_RANGE);}
    let mut centered=d.clone();centered["mode"]=json!("icon_only");centered["accessible_name"]=json!("Centered artwork");
    assert_eq!(prepared(page(centered.clone()),true).unwrap_err(),OUT_OF_RANGE);
    centered["action_region"]["width_dip"]=json!(48);assert!(prepared(page(centered),true).is_ok());
    let mut oversized=d.clone();oversized["icon_size"]=json!(24);
    assert_eq!(prepared(page(oversized),true).unwrap_err(),OUT_OF_RANGE);
    let mut collision=d.clone();collision["icon_action"]=json!(true);assert_eq!(prepared(page(collision),true).unwrap_err(),INVALID_SCHEMA);
    assert_eq!(prepared(page(d),false).unwrap_err(),INVALID_SCHEMA);
    let artless=json!({"assets":[],"row_heights":[],"cells":[{"row":row,"column":"left","mode":"blank","accessible_name":"Explicit source action","action_region":{"kind":"leading_band","width_dip":24,"requires_art":false}}]});
    // No authorization or test-only bypass before the actual native-source proof.
    assert_eq!(prepared(artless.clone(),true).unwrap_err(),UNSUPPORTED);
    let mut no_name=artless.clone();no_name["cells"][0]["accessible_name"]=json!("\u{200b}");assert_eq!(prepared(no_name,true).unwrap_err(),INVALID_SCHEMA);
    let mut need_art=artless;need_art["cells"][0]["action_region"]["requires_art"]=json!(true);assert_eq!(prepared(need_art,true).unwrap_err(),INVALID_SCHEMA);
}

#[test] fn a2_centered_passive_hint_independent_of_art_and_action_geometry(){
    let r=rows();let key=&r[0].key;let mut d=json!({"row":key,"column":"left","mode":"blank","accessible_name":"Source cell","hint":{"region":"leading_center","text":"Passive\nHint","width_dip":20,"height_dip":16}});
    let page=|d|json!({"assets":[],"row_heights":[],"cells":[d]});let p=prepared(page(d.clone()),false).unwrap();
    let h=p.cell(0,0).unwrap().hint.as_ref().unwrap();assert_eq!(h.region,HintRegion::LeadingCenter);assert_eq!(h.width_dip,Some(20.));assert_eq!(h.height_dip,Some(16.));assert!(p.icon_actions().next().is_none());assert!(p.region_actions().next().is_none());
    for (field,v) in [("width_dip",80.01),("height_dip",28.01),("height_dip",3.99),("width_dip",0.)]{let mut x=d.clone();x["hint"][field]=json!(v);assert_eq!(prepared(page(x),false).unwrap_err(),OUT_OF_RANGE);}
    let mut missing=d.clone();missing["hint"].as_object_mut().unwrap().remove("height_dip");assert_eq!(prepared(page(missing),false).unwrap_err(),INVALID_SCHEMA);
    d["hint"]["region"]=json!("cell");assert_eq!(prepared(page(d),false).unwrap_err(),INVALID_SCHEMA);
}

#[test] fn a2_source_colors_are_final_independent_normal_selected_roles(){
    let r=rows();let d=json!({"row":r[0].key,"column":"left","mode":"text","colors":{"base":{"background":"#11CC77","foreground":"#010203"},"selected":{"background":"#FEDCBA"}}});
    let page=|d|json!({"assets":[],"row_heights":[],"cells":[d]});let p=prepared(page(d.clone()),false).unwrap();let c=p.cell(0,0).unwrap().colors.as_ref().unwrap();
    assert_eq!(c.resolved(false,0x123456,0xabcdef),(0x11cc77,0x010203));
    // Selected background is authoritative; omitted selected ink takes the
    // theme selected ink, not a reapplication or blend of base source roles.
    assert_eq!(c.resolved(true,0x123456,0xabcdef),(0xfedcba,0xabcdef));
    let wire=serde_json::to_value(&p).unwrap();assert_eq!(wire["cells"][0]["colors"]["base"]["background"],"#11cc77");assert_eq!(Presentation::prepare(input(wire),&r,&columns(),false,Some(&p)).unwrap(),p);
    let mut base_only=d.clone();base_only["colors"].as_object_mut().unwrap().remove("selected");let q=prepared(page(base_only),false).unwrap();assert_eq!(q.cell(0,0).unwrap().colors.as_ref().unwrap().resolved(true,1,2),(1,2));
    for colors in [json!({}),json!({"base":{}}),json!({"selected":{}})]{let mut x=d.clone();x["colors"]=colors;assert_eq!(prepared(page(x),false).unwrap_err(),INVALID_SCHEMA);}
    for color in [json!("#ff112233"),json!("#123"),json!("#12zz33"),json!("transparent"),json!(16777215),json!(null)]{let mut x=d.clone();x["colors"]["base"]["background"]=color;assert!(serde_json::from_value::<Object<Input>>(page(x)).is_err());}
    let mut row=d.clone();row["colors"]["selected_scope"]=json!("active_row");
    let selected_row=prepared(page(row.clone()),false).unwrap();
    let roles=selected_row.cell(0,0).unwrap().colors.as_ref().unwrap();
    assert!(roles.selected_scope.selected(false,true));assert!(!roles.selected_scope.selected(false,false));
    assert_eq!(roles.resolved(roles.selected_scope.selected(false,true),1,2),(0xfedcba,2));
    assert_eq!(serde_json::to_value(&selected_row).unwrap()["cells"][0]["colors"]["selected_scope"],"active_row");
    let mut cell=row;cell["colors"]["selected_scope"]=json!("active_cell");
    let default_scope=prepared(page(cell),false).unwrap();
    assert!(serde_json::to_value(default_scope).unwrap()["cells"][0]["colors"].get("selected_scope").is_none());
    let mut legacy=d;legacy.as_object_mut().unwrap().remove("colors");let q=prepared(page(legacy),false).unwrap();let old=serde_json::to_value(q).unwrap();assert!(old["cells"][0].get("colors").is_none());assert!(old["cells"][0].get("action_region").is_none());
}

#[test] fn a2_new_nested_wire_records_strict_shapes_and_bounds(){
    let raw_cell=|extra:&str|format!(r#"{{"assets":[],"row_heights":[],"cells":[{{"row":"r","column":"c","mode":"text",{extra}}}]}}"#);
    for raw in [r#""colors":null"#,r#""colors":[{},{}]"#,r#""colors":{"base":null}"#,r##""colors":{"base":["#112233"]}"##,r##""colors":{"base":{"foreground":"#112233","foreground":"#223344"}}"##,r##""colors":{"unknown":{"background":"#123456"}}"##,r#""colors":{"selected_scope":null}"#,r#""colors":{"selected_scope":"unknown"}"#,r#""colors":{"selected_scope":{"active_row":null}}"#,
        r#""action_region":null"#,r#""action_region":["leading_band",20,true]"#,r#""action_region":{"kind":"leading_band","width_dip":20}"#,r#""action_region":{"kind":"leading_band","width_dip":null,"requires_art":true}"#,r#""action_region":{"kind":"leading_band","width_dip":20,"width_dip":21,"requires_art":true}"#,r#""action_region":{"kind":{"leading_band":null},"width_dip":20,"requires_art":true}"#,r#""action_region":{"kind":"unknown","width_dip":20,"requires_art":true}"#,
        r#""hint":{"region":"leading_center","text":"Hint","width_dip":null,"height_dip":16}"#,r#""hint":{"region":"leading_center","text":"Hint","height_dip":16,"height_dip":17}"#]{
        assert!(serde_json::from_str::<Object<Input>>(&raw_cell(raw)).is_err(),"{raw}");
    }
}

#[test] fn a2_region_required_art_rejects_transparent_and_old_page_unchanged(){
    let mut bytes=Vec::new();{let mut enc=png::Encoder::new(&mut bytes,1,1);enc.set_color(png::ColorType::Rgba);enc.set_depth(png::BitDepth::Eight);let mut writer=enc.write_header().unwrap();writer.write_image_data(&[0,255,0,0]).unwrap();}
    let png=bytes.iter().map(|b|format!("{b:02x}")).collect::<String>();
    let r=rows();let row=&r[0].key;let d=dec(row,"left","clear",false);
    for image in [json!({"kind":"png","png":png}),json!({"kind":"svg","svg":"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect width='24' height='24' fill='#00ff00' fill-opacity='0'/></svg>"})]{
        let asset=json!({"key":"clear","icon":image});let old=prepared(json!({"assets":[asset.clone()],"row_heights":[],"cells":[d.clone()]}),true).unwrap();
        let mut active=d.clone();active["action_region"]=json!({"kind":"leading_band","width_dip":24,"requires_art":true});
        assert_eq!(Presentation::prepare(input(json!({"assets":[asset],"row_heights":[],"cells":[active]})),&r,&columns(),true,Some(&old)).unwrap_err(),INVALID_SCHEMA);
        assert!(old.cell(0,0).unwrap().action_region.is_none());assert_eq!(old.region_actions().count(),0);
    }
}

#[test] fn leading_band_rejects_font_before_glyph_resolution_legacy_font_policy_unchanged(){
    let r=rows();let row=&r[0].key;
    let asset=json!({"key":"font","icon":{"kind":"font","family":"deliberately unavailable source font","glyph":"X"}});
    let mut d=dec(row,"left","font",false);
    d["action_region"]=json!({"kind":"leading_band","width_dip":24,"requires_art":true});
    // Required-art band must use validated PNG/SVG, irrespective of glyph availability.
    assert_eq!(prepared(json!({"assets":[asset.clone()],"row_heights":[],"cells":[d.clone()]}),true).unwrap_err(),UNSUPPORTED);
    d.as_object_mut().unwrap().remove("action_region");
    // A font remains subject to the existing font resolver (which may reject
    // this deliberately unavailable family), not the new band-only restriction.
    assert!(!matches!(prepared(json!({"assets":[asset],"row_heights":[],"cells":[d]}),true),Err(UNSUPPORTED)));
}

#[test] fn exact_header_filter_metadata_is_optional_bounded_and_column_only(){
    let raw=json!({"assets":[],"row_heights":[],"cells":[],"header_filters":[
        {"column":"right","active":true,"accessible_name":"Filter Right active"},
        {"column":"left","active":false,"accessible_name":"Filter Left"}]});
    let p=Presentation::prepare(input(raw.clone()),&[],&columns(),false,None).unwrap();
    assert!(p.has_header_filters());assert_eq!(p.header_filter(0).unwrap().column,"left");assert!(p.header_filter(1).unwrap().active);
    assert_eq!(p.header_filter_actions().collect::<Vec<_>>(),vec!["left","right"]);
    let v=serde_json::to_value(&p).unwrap();assert_eq!(v["header_filters"][0]["column"],"left");
    assert!(serde_json::to_value(prepared(plain(),false).unwrap()).unwrap().get("header_filters").is_none());
    for entry in [json!({"column":"missing","active":false,"accessible_name":"Filter"}),
                  json!({"column":"left","active":false,"accessible_name":" "})]{
        let mut bad=plain();bad["header_filters"]=json!([entry]);assert_eq!(prepared(bad,false).unwrap_err(),INVALID_SCHEMA)
    }
    let mut duplicate=plain();duplicate["header_filters"]=json!([raw["header_filters"][0].clone(),raw["header_filters"][0].clone()]);
    assert_eq!(prepared(duplicate,false).unwrap_err(),INVALID_SCHEMA);
    for raw in [r#"{"assets":[],"row_heights":[],"cells":[],"header_filters":null}"#,
        r#"{"assets":[],"row_heights":[],"cells":[],"header_filters":[["left",false,"Filter"]]}"#,
        r#"{"assets":[],"row_heights":[],"cells":[],"header_filters":[{"column":"left","active":1,"accessible_name":"Filter"}]}"#]{
        assert!(serde_json::from_str::<Object<Input>>(raw).is_err())
    }
}
