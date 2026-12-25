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
