// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use serde_json::{json,Value};
const SVG:&str="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect x='1' y='1' width='22' height='22' fill='#11cc77'/></svg>";
const PNG:&str="89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d240000001549444154789c6310f920f21f8819188044038801003a1405e043ecdda80000000049454e44ae426082";
fn icon()->Value{json!({"kind":"svg","svg":SVG})}
fn face()->Value{json!({"icon":icon()})}
fn button(name:&str,f:Value)->Value{json!({"kind":"button","name":name,"text":"Save","w":120,"h":40,"button_face":f})}
fn tree(children:Vec<Value>)->Result<UiNode,Code>{
    let mut n:UiNode=serde_json::from_value(json!({"kind":"form","name":"Root","children":children})).map_err(|_|INVALID_SCHEMA)?;
    n.prepare(&mut Default::default())?;
    Ok(n)
}
fn patch(root:&mut UiNode,v:Value)->Result<bool,Code>{apply(root,parse(v.to_string().as_bytes())?)}

#[test]
fn strict_new_objects_and_nonnull_members() {
    for value in [json!(null),json!([icon()]),json!({"icon":["svg",SVG]}),
        json!({"icon":icon(),"disabled_icon":null}),json!({"icon":icon(),"position":{"left":null}}),
        json!({"icon":icon(),"accessible_name":null}),json!({"icon":icon(),"caption_visible":null}),
        json!({"icon":icon(),"extra":true}),json!({"icon":{"kind":"svg","svg":SVG,"png":PNG}})] {
        assert_eq!(tree(vec![button("B",value)]).unwrap_err(),INVALID_SCHEMA);
    }
    for wire in [r#"{"buttons":[["B",null]]}"#,r#"[[{"id":"B","face":null}]]"#,
        r#"{"buttons":[{"id":"B"}]}"#,r#"{"buttons":[{"id":"B","face":null,"text":null}]}"#,
        r#"{"buttons":[{"id":"B","face":null,"face":null}]}"#,
        r#"{"buttons":[{"id":"B","face":{"icon":{"kind":"svg","svg":"x","svg":"x"}}}]}"#,
        r#"{"buttons":[],"buttons":[]}"#] {
        assert_eq!(parse(wire.as_bytes()).err(),Some(INVALID_SCHEMA),"{wire}");
    }
    let reused=json!({"kind":"label","name":"NotButton","text":"Label","button_face":face()});
    assert_eq!(tree(vec![reused]).unwrap_err(),INVALID_SCHEMA);
    let mut nested=button("B",face()); nested["children"]=json!([{"kind":"image","name":"Child"}]);
    assert_eq!(tree(vec![nested]).unwrap_err(),INVALID_SCHEMA);
}

#[test]
fn unnamed_icon_only_rejects_and_caption_update_keeps_accessible_label() {
    let mut b=button("B",face()); b["text"]=json!("");
    assert_eq!(tree(vec![b.clone()]).unwrap_err(),INVALID_SCHEMA);
    b["button_face"]=json!({"icon":icon(),"caption_visible":false,"accessible_name":"Save record"});
    let mut t=tree(vec![b]).unwrap();
    let b=&mut t.children[0];
    assert_eq!(b.button_face.as_ref().unwrap().label(""),"Save record");
    assert!(b.set_text("".into()).is_ok());
    assert!(b.set_text("bad\ncaption".into()).is_err());
    let mut t=tree(vec![button("Other",face())]).unwrap();
    assert_eq!(t.children[0].set_text("".into()),Err(INVALID_SCHEMA));
    assert_eq!(t.children[0].display_text(),"Save");
}

#[test]
fn unicode_white_space_and_supplementary_accessible_name() {
    for blank in ["\u{00a0}", "\u{1680}\u{2000}\u{2007}\u{200a}\u{202f}\u{205f}\u{3000}"] {
        let mut b=button("B",face()); b["text"]=json!(blank);
        assert_eq!(tree(vec![b.clone()]).unwrap_err(),INVALID_SCHEMA);
        b["button_face"]=json!({"icon":icon(),"accessible_name":blank});
        assert_eq!(tree(vec![b.clone()]).unwrap_err(),INVALID_SCHEMA);
        b["button_face"]=json!({"icon":icon(),"accessible_name":"\u{1f642}"});
        let t=tree(vec![b]).unwrap();
        assert_eq!(t.children[0].button_face.as_ref().unwrap().label(blank),"\u{1f642}");
        assert_eq!(parse(json!({"buttons":[{"id":blank,"face":null}]}).to_string().as_bytes()).err(),Some(INVALID_SCHEMA));
    }
}

#[test]
fn raw_clear_face_caption_retains_bounded_wire_and_is_atomic() {
    use std::ffi::CString;
    let mut h=crate::RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let source=CString::new(json!({"kind":"form","name":"Root","children":[button("A",face()),button("B",face())]}).to_string()).unwrap();
    assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut h,source.as_ptr())},crate::OK);
    let apply_raw=|h:&mut crate::RuneHost,caption:&str| {
        let bytes=json!({"buttons":[{"id":"A","face":null,"text":"Changed"},{"id":"B","face":null,"text":caption}]}).to_string();
        unsafe{rune_bridge_patch_button_faces_v1(h,bytes.as_ptr(),bytes.len())}
    };
    for rejected in ["x".repeat(4097), "\u{1f642}".repeat(1025), "line\nbreak".into()] {
        assert_eq!(apply_raw(&mut h,&rejected),INVALID_SCHEMA);
        assert!(h.run(|s|Ok(s.node("A",false)?.button_face.is_some() && s.node("B",false)?.button_face.is_some()
            && s.node("A",false)?.display_text()=="Save" && s.node("B",false)?.display_text()=="Save")).unwrap());
    }
    let boundary="\u{1f642}".repeat(1024); // 4096 UTF-8 bytes, 2048 UTF-16 code units.
    assert_eq!(apply_raw(&mut h,&boundary),crate::OK);
    assert_eq!(h.run(|s|Ok(s.node("B",false)?.display_text().to_owned())).unwrap(),boundary);
    assert!(h.run(|s|Ok(s.node("A",false)?.button_face.is_none() && s.node("B",false)?.button_face.is_none())).unwrap());
}

#[test]
fn genuine_png_svg_dedup_and_malformed_sources_rejected() {
    let p=json!({"icon":{"kind":"png","png":PNG}});
    let t=tree(vec![button("A",p.clone()),button("B",p)]).unwrap();
    let source=|n:&UiNode| match &n.button_face.as_ref().unwrap().icon {
        RibbonIcon::Png{png,raster}=>{assert_eq!(raster.area(),4);png.clone()},_=>panic!("expected PNG")};
    assert!(std::sync::Arc::ptr_eq(&source(&t.children[0]),&source(&t.children[1])));
    for bad in [json!({"kind":"png","png":format!("{PNG}0000000049454e44ae426082")}),
        json!({"kind":"svg","svg":"<svg><image href='https://example.invalid/a.png'/></svg>"}),
        json!({"kind":"font","family":"Nonexistent exact family 92c4b5","glyph":"A"})] {
        assert!(tree(vec![button("B",json!({"icon":bad}))]).is_err());
    }
}

#[test]
fn atomic_batch_duplicate_wrong_kind_missing_caption_and_noop() {
    let mut t=tree(vec![button("A",face()),button("B",face()),json!({"name":"L","kind":"label"})]).unwrap();
    let old=t.children[0].button_face.clone();
    let valid=json!({"id":"A","face":{"icon":{"kind":"png","png":PNG}},"text":"Save new"});
    for invalid in [json!({"id":"B","face":{"icon":{"kind":"svg","svg":"broken"}}}),
        json!({"id":"L","face":null}),json!({"id":"missing","face":null}),
        json!({"id":"B","face":{"icon":icon()},"text":""}),valid.clone()] {
        assert!(patch(&mut t,json!({"buttons":[valid.clone(),invalid]})).is_err());
        assert_eq!(t.children[0].button_face,old);
        assert_eq!(t.children[0].display_text(),"Save");
    }
    let both=json!({"buttons":[valid.clone(),{"id":"B","face":null,"text":"Plain"}]});
    assert_eq!(patch(&mut t,both.clone()),Ok(true));
    assert_eq!(t.children[0].display_text(),"Save new");
    assert!(t.children[1].button_face.is_none());
    assert_eq!(patch(&mut t,both),Ok(false));
    assert_eq!(patch(&mut t,json!({"buttons":[]})),Ok(false));
}

#[test]
fn retained_asset_bounds_charge_final_cohort_and_not_only_update() {
    let distinct=|i:usize|json!({"icon":{"kind":"svg","svg":SVG.replace("</svg>",&format!("<!--{i}--></svg>"))}});
    let mut t=tree((0..128).map(|i|button(&format!("B{i}"),distinct(i))).chain(
        [json!({"name":"Extra","kind":"button","text":"Extra"})]).collect()).unwrap();
    assert_eq!(patch(&mut t,json!({"buttons":[{"id":"Extra","face":distinct(128)}]})),Err(OUT_OF_RANGE));
    assert!(t.children.last().unwrap().button_face.is_none());
    assert_eq!(patch(&mut t,json!({"buttons":[{"id":"B0","face":null},{"id":"Extra","face":distinct(128)}]})),Ok(true));
    assert!(t.children[0].button_face.is_none());
    assert!(t.children.last().unwrap().button_face.is_some());
    let too_many=(0..=512).map(|i|button(&format!("B{i}"),
        json!({"icon":icon(),"accessible_name":"n".repeat(2048)}))).collect();
    assert_eq!(tree(too_many).unwrap_err(),OUT_OF_RANGE);
}

#[test]
fn layout_nonoverlap_all_positions_and_tiny_dimensions() {
    for position in ["left","right","top","bottom"] {
        let t=tree(vec![button("B",json!({"icon":icon(),"size":24,"gap":6,"position":position}))]).unwrap();
        let f=t.children[0].button_face.as_ref().unwrap();
        for (w,h) in [(120.,64.),(23.,20.),(2.,1.)] {
            let b=layout(f,"Save",w,h);
            for r in std::iter::once(b.icon).chain(b.caption) {
                assert!(r.x>=0. && r.y>=0. && r.w>=0. && r.h>=0. && r.x+r.w<=w+0.001 && r.y+r.h<=h+0.001);
            }
            if let Some(c)=b.caption.filter(|c|c.positive()) {
                let i=b.icon;
                if i.positive(){assert!(i.x+i.w<=c.x+0.001 || c.x+c.w<=i.x+0.001 ||
                    i.y+i.h<=c.y+0.001 || c.y+c.h<=i.y+0.001);}
            }
        }
    }
}

#[test]
fn raw_patch_bounds_and_invalid_utf8_do_not_touch_host() {
    use std::ffi::CString;
    let mut h=crate::RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let tree=CString::new(json!({"kind":"form","name":"Root","children":[button("B",face())]}).to_string()).unwrap();
    assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut h,tree.as_ptr())},crate::OK);
    assert_eq!(unsafe{rune_bridge_patch_button_faces_v1(&mut h,std::ptr::null(),0)},BAD_ARGUMENT);
    // The over-limit pointer is intentionally unreadable; size preflight precedes dereference.
    assert_eq!(unsafe{rune_bridge_patch_button_faces_v1(&mut h,std::ptr::null(),MAX_PATCH_BYTES+1)},OUT_OF_RANGE);
    assert_eq!(unsafe{rune_bridge_patch_button_faces_v1(&mut h,[0xffu8].as_ptr(),1)},BAD_UTF8);
    assert_eq!(h.run(|s|Ok(s.node("B",false)?.display_text().to_owned())).unwrap(),"Save");
}

#[cfg(any(windows,target_os="linux"))]
#[test]
fn exact_equal_face_batch_has_no_snapshot_publication_and_invalid_batch_is_inert(){
    use std::ffi::CString;
    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let mut h=crate::RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let tree=CString::new(json!({"kind":"form","name":"Root","w":320,"h":160,
        "children":[button("B",face())]}).to_string()).unwrap();
    assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut h,tree.as_ptr())},crate::OK);
    let scope=h.open_gui().unwrap();let client=scope.client();
    let first=client.snapshot(None).unwrap().unwrap();
    let apply_raw=|h:&mut crate::RuneHost,body:Value|{
        let bytes=body.to_string();
        unsafe{rune_bridge_patch_button_faces_v1(h,bytes.as_ptr(),bytes.len())}
    };
    assert_eq!(apply_raw(&mut h,json!({"buttons":[{"id":"B","face":face(),"text":"Save"}]})),crate::OK);
    assert!(client.snapshot(Some(first.stamp)).unwrap().is_none(),"exact no-op must not publish/redraw");
    assert_eq!(apply_raw(&mut h,json!({"buttons":[{"id":"B","face":{"icon":icon(),"position":"right"},"text":"Stored"}]})),crate::OK);
    let changed=client.snapshot(Some(first.stamp)).unwrap().expect("real content publication");
    assert_eq!(changed.stamp.epoch,first.stamp.epoch);
    assert_ne!(changed.stamp,first.stamp);
    assert_eq!(apply_raw(&mut h,json!({"buttons":[{"id":"B","face":null,"text":"Bad candidate"},{"id":"missing","face":null}]})),UNKNOWN_CONTROL);
    assert!(client.snapshot(Some(changed.stamp)).unwrap().is_none(),"invalid batch must not publish");
}
