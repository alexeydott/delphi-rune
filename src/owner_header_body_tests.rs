// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::owner_header::{BodyStamp,HeaderColumn,HeaderStamp,Instance,Occurrence};
use crate::data_nav::owner::Version;
use crate::owner_cell_presentation::Input;
use serde_json::{json,Value};

fn scope()->Scope{Scope{instance:Instance{root:"Grid".into(),path:vec![]},lease:1,owner_incarnation:9,attachment:2,document_generation:3}}
fn stamp()->PairStamp{PairStamp{header:HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1},body:BodyStamp{version:Version{generation:2,revision:4},data_epoch:5,source_epoch:9}}}
fn col(key:&str,visible:bool)->HeaderColumn{HeaderColumn{key:key.into(),caption:key.into(),visible,mandatory:false,eligible:true,visibility:true,movable:false,sort:false,filter_active:false,filter_summary:String::new(),width_dip:128.,resize:None,inline_filter:None}}
fn header()->Header{Header{stamp:stamp().header,columns:vec![col("u:1",true),col("i:1",false)],visible_order:vec!["u:1".into()],sort:vec![],presets:vec![],source_total:2,allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:None}}
fn columns()->Vec<Column>{vec![Column{key:"u:1".into(),label:"u:1".into(),width:128.,editable:false}]}
fn rows()->Vec<Row>{vec![Row{key:"i:1".into(),cells:vec!["Same".into()]},Row{key:"u:1".into(),cells:vec!["Same".into()]}]}
fn row(k:&str)->BodyTarget{BodyTarget::Row{row:k.into()}}
fn cell(k:&str)->BodyTarget{BodyTarget::Cell{row:k.into(),column:"u:1".into()}}
fn command(k:&str,kind:BodyCommandKind,gesture:BodyGesture,selection_effect:SelectionEffect)->BodyCommand{BodyCommand{key:k.into(),kind,gesture,selection_effect}}
fn binding(k:&str,target:BodyTarget,anchor:BodyAnchor)->BodyBinding{BodyBinding{command:k.into(),target,anchor}}
fn invoke(k:&str,target:BodyTarget,gesture:BodyGesture,anchor:BodyAnchor)->BodyAction{BodyAction::Invoke{command:k.into(),pressed_cell:if gesture==BodyGesture::CopyChord{None}else{Some(target.clone())},target,gesture,anchor}}
fn select(k:&str)->BodyAction{BodyAction::Press{target:row(k),cell:cell(k)}}
fn profile()->BodyProjection{BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:1,selection_mode:SelectionMode::Row,
    selection:Some(BodySelection{target:row("i:1"),presented:true}),copy_source:Some(BodyCopySource{target:cell("i:1"),epoch:1}),
    commands:vec![command("copy",BodyCommandKind::Copy,BodyGesture::CopyChord,SelectionEffect::Preserve),command("open",BodyCommandKind::Activate,BodyGesture::Double,SelectionEffect::TargetRow)],
    bindings:vec![binding("copy",cell("i:1"),BodyAnchor::FocusedCell),binding("copy",cell("u:1"),BodyAnchor::FocusedCell),binding("open",cell("i:1"),BodyAnchor::Cell),binding("open",cell("u:1"),BodyAnchor::Cell)]}}
fn check(p:&BodyProjection)->Result<(),Code>{p.validate_for(&scope(),&header(),&columns(),&rows(),None)}
fn receipt(action:BodyAction)->BodyReceipt{BodyReceipt{serial:7,scope:scope(),expected:stamp(),action}}
fn copy()->BodyAction{invoke("copy",cell("i:1"),BodyGesture::CopyChord,BodyAnchor::FocusedCell)}

#[test]fn d1_named_target_action_and_receipt_wire_reject_aliases(){
    assert_ne!(row("i:1"),row("u:1"));assert_ne!(row("i:1"),cell("i:1"));
    for x in [r#"{"kind":"row","row":"i:1","column":null}"#,r#"{"kind":"row","row":"i:1","column":"u:1"}"#,r#"{"kind":"cell","row":"i:1"}"#,r#"{"kind":"row","row":1}"#,r#"["row","i:1"]"#,r#"{"kind":"row","row":"i:1","row":"u:1"}"#]{assert!(serde_json::from_str::<BodyTarget>(x).is_err(),"{x}")}
    for x in [r#"{"kind":"body_select","target":{"kind":"row","row":"i:1"},"command":null}"#,r#"{"kind":"body_invoke","command":"copy","target":{"kind":"row","row":"i:1"},"gesture":"copy_chord","anchor":"focused_cell"}"#,r#"{"kind":"body_invoke","command":"copy","target":{"kind":"cell","row":"i:1","column":"u:1"},"gesture":"primary","anchor":"focused_cell"}"#,r#"{"kind":"body_select","target":["row","i:1"]}"#]{assert!(serde_json::from_str::<BodyAction>(x).is_err(),"{x}")}
    let r=receipt(copy());let mut v=serde_json::to_value(&r).unwrap();assert!(serde_json::from_value::<Object<BodyReceipt>>(v.clone()).unwrap().0.valid());
    v["facet_witness"]=json!({});assert!(serde_json::from_value::<Object<BodyReceipt>>(v).is_err());
    let mut q=r.clone();q.scope.owner_incarnation+=1;assert!(!q.valid());q=r.clone();q.scope.instance.path.push(Occurrence{master_occurrence:"i:1".into(),relation:"r".into()});assert!(!q.valid());
}
#[test]fn d1_projection_requires_named_explicit_selection_and_bounded_ordered_catalogue(){
    let p=profile();assert_eq!(check(&p),Ok(()));let mut v=serde_json::to_value(&p).unwrap();
    assert_eq!(serde_json::from_value::<Object<BodyProjection>>(v.clone()).unwrap().0,p);
    v.as_object_mut().unwrap().remove("selection");assert!(serde_json::from_value::<Object<BodyProjection>>(v.clone()).is_err());
    v["selection"]=Value::Null;assert!(serde_json::from_value::<Object<BodyProjection>>(v.clone()).is_ok());
    v["commands"]=json!(vec![v["commands"][0].clone();MAX_BODY_COMMANDS+1]);assert!(serde_json::from_value::<Object<BodyProjection>>(v).is_err());
    let mut q=p.clone();q.commands.reverse();assert_eq!(check(&q),Err(INVALID_SCHEMA));q=p.clone();q.bindings.push(q.bindings.last().unwrap().clone());assert_eq!(check(&q),Err(INVALID_SCHEMA));q=p.clone();q.policy_epoch=0;assert_eq!(check(&q),Err(INVALID_SCHEMA));
}
#[test]fn d1_exact_stable_row_cell_selection_copy_and_no_foreign_hit(){
    let p=profile();let c=columns();let r=rows();assert_eq!(p.validate_action(&select("u:1"),&c,&r),Ok(()));
    assert_eq!(p.validate_action(&select("i:1"),&c,&r),Ok(()));assert_eq!(p.validate_action(&BodyAction::Select{target:row("i:1")},&c,&r),Err(INVALID_SCHEMA));
    assert_eq!(p.validate_action(&select("i:2"),&c,&r),Err(STALE));
    assert_eq!(p.validate_action(&BodyAction::Select{target:cell("u:1")},&c,&r),Err(INVALID_SCHEMA));
    assert_eq!(p.validate_action(&copy(),&c,&r),Ok(()));
    assert_eq!(p.validate_action(&invoke("copy",cell("u:1"),BodyGesture::CopyChord,BodyAnchor::FocusedCell),&c,&r),Err(STALE));
    assert_eq!(p.validate_action(&invoke("open",cell("i:1"),BodyGesture::Primary,BodyAnchor::Cell),&c,&r),Err(STALE));
    assert_eq!(p.validate_action(&invoke("unknown",cell("i:1"),BodyGesture::Double,BodyAnchor::Cell),&c,&r),Err(UNSUPPORTED));
}
#[test]fn d1_hidden_owner_selection_zero_visible_and_zero_rows_without_hit_or_fake_member(){
    let mut p=profile();p.bindings.clear();p.policy_epoch+=1;p.copy_source=None;p.selection.as_mut().unwrap().presented=false;
    let mut h=header();h.columns[0].visible=false;h.visible_order.clear();assert_eq!(p.validate_for(&scope(),&h,&[],&[],None),Ok(()));
    assert_eq!(p.validate_action(&select("u:1"),&[],&[]),Err(STALE));assert_eq!(p.validate_transition(&profile()),Ok(()));
    h.source_total=0;assert_eq!(p.validate_for(&scope(),&h,&[],&[],None),Err(INVALID_SCHEMA));
    let mut p=profile();p.selection_mode=SelectionMode::Cell;p.commands.clear();p.bindings.clear();p.copy_source=None;
    p.selection=Some(BodySelection{target:BodyTarget::Cell{row:"i:1".into(),column:"i:1".into()},presented:false});assert_eq!(check(&p),Ok(()));
    p.selection.as_mut().unwrap().presented=true;assert_eq!(check(&p),Err(INVALID_SCHEMA));
    p.selection.as_mut().unwrap().presented=false;p.selection.as_mut().unwrap().target=BodyTarget::Cell{row:"i:9".into(),column:"i:1".into()};assert_eq!(check(&p),Err(INVALID_SCHEMA));
}
#[test]fn d1_command_target_gesture_overlap_and_icon_authority_are_negative_only(){
    let p=profile();let mut q=p.clone();q.commands.push(command("other",BodyCommandKind::OwnerCommand,BodyGesture::Double,SelectionEffect::Preserve));q.bindings.push(binding("other",row("i:1"),BodyAnchor::Row));assert_eq!(check(&q),Err(INVALID_SCHEMA));
    q=p.clone();q.commands[0].gesture=BodyGesture::Primary;assert_eq!(check(&q),Err(INVALID_SCHEMA));
    q=p.clone();q.bindings[2].anchor=BodyAnchor::Icon;assert_eq!(check(&q),Err(INVALID_SCHEMA));
    let make=|svg:&str,action:bool|{let v=json!({"assets":[{"key":"mark","icon":{"kind":"svg","svg":svg}}],"row_heights":[],"cells":[{"row":"i:1","column":"u:1","mode":"icon_only","icon":"mark","accessible_name":"Open","icon_action":action}]});let x=serde_json::from_value::<Object<Input>>(v).unwrap().0;Presentation::prepare(x,&rows(),&columns(),action,None).unwrap()};
    let ink="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect width='24' height='24' fill='#00ff00'/></svg>";
    let transparent="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect width='24' height='24' fill='#00ff00' fill-opacity='0'/></svg>";
    assert_eq!(q.validate_for(&scope(),&header(),&columns(),&rows(),Some(&make(ink,false))),Ok(()));
    assert_eq!(q.validate_for(&scope(),&header(),&columns(),&rows(),Some(&make(transparent,false))),Err(INVALID_SCHEMA));
    assert_eq!(q.validate_for(&scope(),&header(),&columns(),&rows(),Some(&make(ink,true))),Err(INVALID_SCHEMA));
    // Construct the exact holder *without* asking installed platform fonts
    // to resolve it. This is a variant-classification check, not glyph ink.
    let font=RibbonIcon::Font{family:"d1a-unresolved-font-holder".into(),glyph:"A".into(),
        face:rune::Family::try_intern("d1a-unresolved-font-holder").unwrap()};
    assert_eq!(validate_icon_anchor(&font),Err(UNSUPPORTED));
}
#[test]fn d1_selection_commit_requires_exact_changed_target_epoch_no_implicit_external_current(){
    let p=profile();let mut n=p.clone();n.selection=Some(BodySelection{target:row("u:1"),presented:true});
    assert_eq!(p.matches_selection_commit(&select("u:1"),&n,&columns(),&rows()),Err(STALE));n.selection_epoch+=1;assert_eq!(p.matches_selection_commit(&select("u:1"),&n,&columns(),&rows()),Err(STALE));n.copy_source=Some(BodyCopySource{target:cell("u:1"),epoch:2});assert_eq!(check(&n),Ok(()));assert_eq!(p.matches_selection_commit(&select("u:1"),&n,&columns(),&rows()),Ok(()));
    assert_eq!(p.matches_selection_commit(&copy(),&n,&columns(),&rows()),Err(STALE));assert_eq!(p.matches_selection_commit(&invoke("open",cell("u:1"),BodyGesture::Double,BodyAnchor::Cell),&n,&columns(),&rows()),Ok(()));
    assert_eq!(p.matches_selection_commit(&select("u:1"),&p,&columns(),&rows()),Err(STALE));
    let mut q=n.clone();q.policy_epoch+=1;assert_eq!(q.validate_transition(&p),Err(STALE));q=n.clone();q.bindings.remove(0);assert_eq!(q.validate_transition(&p),Err(STALE));q.policy_epoch+=1;assert_eq!(q.validate_transition(&p),Ok(()));
}
#[test]fn d1_completed_current_permits_only_known_same_selection_side_effect_or_rejection(){
    let p=profile();let c=columns();let r=rows();
    assert_eq!(p.permits_current(&copy(),BodyCurrentEffect::Committed,&c,&r),Ok(()));
    assert_eq!(p.permits_current(&invoke("open",cell("i:1"),BodyGesture::Double,BodyAnchor::Cell),BodyCurrentEffect::Committed,&c,&r),Err(STALE));let mut plain=p.clone();plain.copy_source=None;plain.commands.retain(|c|c.kind!=BodyCommandKind::Copy);plain.bindings.retain(|b|b.command!="copy");let no_press=BodyAction::Invoke{command:"open".into(),target:cell("i:1"),gesture:BodyGesture::Double,anchor:BodyAnchor::Cell,pressed_cell:None};assert_eq!(plain.permits_current(&no_press,BodyCurrentEffect::Committed,&c,&r),Ok(()));
    assert_eq!(p.permits_current(&invoke("open",cell("u:1"),BodyGesture::Double,BodyAnchor::Cell),BodyCurrentEffect::Committed,&c,&r),Err(STALE));
    assert_eq!(p.permits_current(&select("u:1"),BodyCurrentEffect::Committed,&c,&r),Err(STALE));assert_eq!(p.permits_current(&select("u:1"),BodyCurrentEffect::Rejected,&c,&r),Ok(()));
}
fn current_json()->Value{json!({"op":"complete_body_current","receipt":receipt(copy()),"effect":"committed","header":header(),"body_action_profile":profile(),"body":{"op":"replace_data","expected":stamp().body.version,"source_epoch":stamp().body.source_epoch,"snapshot":{"columns":columns(),"rows":rows(),"sort":null,"active":null},"capabilities":Capabilities::default()}})}
#[test]fn d1_complete_current_shape_strict_old_pair_cas_caps_and_profile_only(){
    let v=current_json();let parse=|x:&Value|parse_complete_body_current(&serde_json::to_vec(x).unwrap()).map(|_|());assert_eq!(parse(&v),Ok(()));
    for (field,value) in [("effect",json!("unchanged")),("op",json!("finish")),("body_action_profile",Value::Null)]{let mut q=v.clone();q[field]=value;assert!(parse(&q).is_err());}
    let mut q=v.clone();q["body"]["expected"]["revision"]=json!(5);assert_eq!(parse(&q),Err(INVALID_SCHEMA));
    q=v.clone();q["body"]["snapshot"]["active"]=json!({"row":"i:1","column":"u:1"});assert!(parse(&q).is_err());
    q=v.clone();q["body"]["capabilities"]["press"]=json!(true);assert!(parse(&q).is_err());
    q=v.clone();q["body_action_profile"]["selection_epoch"]=json!(0);assert!(parse(&q).is_err());
    q=v.clone();q["receipt"]["action"]=serde_json::to_value(select("u:1")).unwrap();assert_eq!(parse(&q),Err(STALE));
    // This is only detached shape. A syntactically valid altered body/string
    // still needs exact actual retained Pair canonical equality in the worker.
    q=v.clone();q["body"]["snapshot"]["rows"][0]["cells"][0]=json!("different");assert_eq!(parse(&q),Ok(()));
}
#[test]fn d1_terminal_identity_and_ack_predicate_no_pair_successor_or_header_current(){
    let r=receipt(copy());let t=CompletedBodyCurrent{receipt:r.clone(),phase:BodyCurrentPhase::Terminal,effect:BodyCurrentEffect::Committed,view:BodyCurrentView::CompletedCurrent,actual:r.expected};
    assert!(t.valid_shape()&&t.ack_matches(&r,BodyCurrentEffect::Committed,BodyCurrentView::CompletedCurrent));
    let mut q=r.clone();q.serial+=1;assert!(!t.ack_matches(&q,BodyCurrentEffect::Committed,BodyCurrentView::CompletedCurrent));assert!(!t.ack_matches(&r,BodyCurrentEffect::Rejected,BodyCurrentView::CompletedCurrent));
    let mut n=t.clone();n.actual.body.version.revision+=1;assert!(!n.valid_shape());n=t.clone();n.receipt.action=select("u:1");assert!(!n.valid_shape());
    let mut v=serde_json::to_value(t).unwrap();v["view"]=json!("current");assert!(serde_json::from_value::<Object<CompletedBodyCurrent>>(v).is_err());
}

#[test]fn d1_bounded_full_profile_escaped_budget_before_actor_publication(){
    let long=|prefix:&str|format!("{prefix}{}","x".repeat(238));
    let keys=[long("a"),long("b")];let command_keys=[long("c"),long("d")];
    let columns=keys.iter().map(|k|Column{key:k.clone(),label:k.clone(),width:128.,editable:false}).collect::<Vec<_>>();
    let rows=(0..4096).map(|i|Row{key:long(&format!("r{i:04}")),cells:vec![String::new(),String::new()]}).collect::<Vec<_>>();
    let mut h=header();h.columns=keys.iter().map(|k|col(k,true)).collect();h.visible_order=keys.to_vec();h.source_total=rows.len()as u64;
    let mut p=BodyProjection{profile:BodyProfileKind::D1,policy_epoch:1,selection_epoch:1,selection_mode:SelectionMode::None,selection:None,copy_source:None,
        commands:command_keys.iter().map(|k|command(k,BodyCommandKind::OwnerCommand,BodyGesture::Primary,SelectionEffect::Preserve)).collect(),bindings:vec![]};
    for (k,column) in command_keys.iter().zip(keys.iter()){for r in &rows{p.bindings.push(binding(k,BodyTarget::Cell{row:r.key.clone(),column:column.clone()},BodyAnchor::Cell));}}
    assert_eq!(p.bindings.len(),MAX_BODY_BINDINGS);assert_eq!(p.validate_for(&scope(),&h,&columns,&rows,None),Err(OUT_OF_RANGE));
}

#[test]fn d1_pressed_p_and_focused_w_navigation_exact_copy_witness(){
    let mut p=profile();p.selection_mode=SelectionMode::Cell;p.selection=Some(BodySelection{target:cell("i:1"),presented:true});
    p.commands.retain(|c|c.kind==BodyCommandKind::Copy);p.bindings.retain(|b|b.command=="copy");
    let press=BodyAction::Press{target:cell("i:1"),cell:cell("i:1")};let mut same=p.clone();same.copy_source.as_mut().unwrap().epoch+=1;
    assert_eq!(p.matches_selection_commit(&press,&same,&columns(),&rows()),Ok(()));assert_eq!(p.matches_selection_commit(&press,&p,&columns(),&rows()),Err(STALE));
    let nav=BodyAction::Navigate{from:cell("i:1"),target:cell("u:1"),direction:BodyDirection::Down};let mut next=same.clone();next.selection=Some(BodySelection{target:cell("u:1"),presented:true});next.selection_epoch+=1;
    assert_eq!(same.matches_selection_commit(&nav,&next,&columns(),&rows()),Ok(()));let mut wrong=next.clone();wrong.copy_source=Some(BodyCopySource{target:cell("u:1"),epoch:3});assert_eq!(same.matches_selection_commit(&nav,&wrong,&columns(),&rows()),Err(STALE));
    let copy_w=BodyAction::Invoke{command:"copy".into(),target:cell("u:1"),gesture:BodyGesture::CopyChord,anchor:BodyAnchor::FocusedCell,pressed_cell:None};assert_eq!(next.copy_source.as_ref().unwrap().target,cell("i:1"));assert_eq!(next.permits_current(&copy_w,BodyCurrentEffect::Committed,&columns(),&rows()),Ok(()));
    assert_eq!(next.permits_current(&copy(),BodyCurrentEffect::Committed,&columns(),&rows()),Err(STALE));let mut absent=next.clone();absent.copy_source=None;assert_eq!(absent.permits_current(&copy_w,BodyCurrentEffect::Committed,&columns(),&rows()),Err(STALE));
    let wrong=BodyAction::Navigate{from:cell("i:1"),target:cell("u:1"),direction:BodyDirection::Up};assert_eq!(same.validate_action(&wrong,&columns(),&rows()),Err(STALE));
    let mut wire=serde_json::to_value(&next).unwrap();wire["copy_source"]=Value::Null;assert!(serde_json::from_value::<Object<BodyProjection>>(wire).is_err());
}
