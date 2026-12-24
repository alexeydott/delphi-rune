// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual checkbox occurrences: rendered mark, scoped input and the
//! authoritative model (not a second locally toggled Boolean).
use super::super::tests::{click, frames, key, rect, test_app_xml};
use super::super::*;
use crate::theme::{Mode, DARK, LIGHT};

const XML: &str = r#"<customUI><ribbon>
<qat id="q" position="above"><item id="pin" ref="active"/></qat>
<utilities id="u" label="Options"><item id="util" ref="active"/></utilities>
<tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Selection" keytip="G">
<checkBox id="active" label="Include details" onAction="Toggle" keytip="I"/>
<checkBox id="disabled" label="Read only setting" pressed="true" enabled="false"/>
<toggleButton id="legacy" label="Legacy toggle"/>
</group></tab></tabs></ribbon></customUI>"#;

fn check_occurrence(rt: &mut rune::Runtime<WindowState>, key: &str, name: &str, checked: bool, enabled: bool) -> [f32;4] {
    let elements = rt.elements();
    let node = elements.iter().find(|e| !e.exiting && e.key.as_deref()==Some(key)).unwrap();
    assert_eq!(node.role,"checkbox");
    assert_eq!(node.label.as_deref(),Some(name));
    #[cfg(windows)]
    assert_eq!(node.accessible_name.as_deref(),Some(name));
    assert_eq!(node.disabled,!enabled);
    assert_eq!(node.focusable,enabled);
    let indicator = elements.iter().find(|e| !e.exiting && e.path==format!("{}/checkbox-indicator",node.path)).unwrap();
    assert!(indicator.rect[2]>=12. && indicator.rect[3]==indicator.rect[2]);
    let mark = elements.iter().any(|e| !e.exiting && e.path==format!("{}/checkbox-indicator/checkbox-mark",node.path));
    assert_eq!(mark,checked,"vector mark must reflect committed state");
    indicator.rect
}

#[cfg(windows)]
fn checked_accessibility(rt: &rune::Runtime<WindowState>, name: &str, checked: bool, count: usize) {
    let tree=rt.accessibility_tree();
    let nodes=tree.nodes.iter().filter(|(_,n)| n.role()==rune::a11y::Role::CheckBox && n.label()==Some(name)).collect::<Vec<_>>();
    assert_eq!(nodes.len(),count,"native accessibility checkbox occurrences");
    let expected = if checked {rune::a11y::Toggled::True} else {rune::a11y::Toggled::False};
    assert!(nodes.iter().all(|(_,n)| n.toggled()==Some(expected)),"exact native checked state");
}
#[cfg(not(windows))]
fn checked_accessibility(_: &rune::Runtime<WindowState>,_:&str,_:bool,_:usize) {}

fn roi(r: [f32;4]) -> [usize;4] {
    let [x,y,w,h]=r;
    let a=x.ceil() as usize;
    let b=y.ceil() as usize;
    [a,b,(x+w).floor() as usize-a,(y+h).floor() as usize-b]
}
fn rgb(u:u32)->[u8;3] {[(u>>16)as u8,(u>>8)as u8,u as u8]}

#[test]
fn checkbox_deck_qat_utility_have_one_authoritative_binary_state_and_real_ink() {
    use super::super::super::theme_contract_tests::{advance,live_frame};
    test_app_xml(675.,132.,XML,|rt,host,o,events|{
        rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
        let keys=[o.key("command","active"),o.key("command","pin"),o.key("utility","util")];
        let assert_all=|rt:&mut rune::Runtime<WindowState>,pressed:bool|{
            for k in &keys {check_occurrence(rt,k,"Include details",pressed,true);}
            checked_accessibility(rt,"Include details",pressed,3);
        };
        let actual_events=|e: &super::super::tests::Events| e.borrow().iter().filter(|(k,v)|k=="ribbon_action"&&v["id"]=="active").count();
        let m=o.doc(&rt.state).unwrap();
        assert!(!m.controls["active"].pressed);
        let legacy=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(&o.key("command","legacy"))).unwrap();
        assert_eq!(legacy.role,"button","old toggle presentation stays unchanged");
        let disabled=o.key("command","disabled");
        let _=check_occurrence(rt,&disabled,"Read only setting",true,false);
        checked_accessibility(rt,"Read only setting",true,1);
        assert_all(rt,false);
        host.set_theme(Mode::Dark);
        frames(rt);advance(rt);
        let r=roi(check_occurrence(rt,&keys[0],"Include details",false,true));
        let unchecked=live_frame(rt,700,400);
        click(rt,&disabled);
        assert_eq!(actual_events(events),0);
        assert!(o.doc(&rt.state).unwrap().controls["disabled"].pressed);
        click(rt,&keys[0]);
        assert_eq!(actual_events(events),1);
        assert_all(rt,true);
        rt.pointer_move(695.,380.);advance(rt);
        let checked_dark=live_frame(rt,700,400);
        assert!(checked_dark.diff(&unchecked,r)>20);
        assert!(checked_dark.contains(rgb(DARK.button),3,r));
        // The other command occurrences mirror rather than maintain their own Boolean.
        click(rt,&keys[1]);
        assert_eq!(actual_events(events),2);
        assert_all(rt,false);
        click(rt,&keys[2]);
        assert_eq!(actual_events(events),3);
        assert_all(rt,true);
        host.set_theme(Mode::Light);
        frames(rt);advance(rt);
        assert_all(rt,true);
        let light=live_frame(rt,700,400);
        assert!(light.contains(rgb(LIGHT.button),3,r));
        assert!(checked_dark.diff(&light,r)>20);
        assert_eq!(actual_events(events),3);
        // Owner updates are quiet; no local echo. A retired gesture from the
        // old rendered revision cannot flip a checkbox in its new state.
        let retired=super::super::chrome_tests::held(rt,&keys[0]);
        host.change(|s|s.patch_ribbon("MainRibbon",r#"{"controls":[{"id":"active","pressed":false}]}"#).map(|_|())).unwrap();
        frames(rt);
        assert_all(rt,false);
        retired(rt);
        assert_all(rt,false);
        assert_eq!(actual_events(events),3);
        click(rt,&keys[0]);
        key(rt,Key::Text(" ".into()));
        assert_all(rt,false);
        assert_eq!(actual_events(events),5);
        key(rt,Key::Function(10));key(rt,Key::Text("h".into()));key(rt,Key::Text("i".into()));
        assert_all(rt,true);
        assert_eq!(actual_events(events),6);
        // A hidden source hides every occurrence.
        host.change(|s|s.patch_ribbon("MainRibbon",r#"{"controls":[{"id":"active","visible":false}]}"#).map(|_|())).unwrap();
        frames(rt);
        assert!(rt.elements().iter().all(|e|e.exiting||keys.iter().all(|k|e.key.as_deref()!=Some(k.as_str()))));
        assert_eq!(actual_events(events),6);
    });
}

#[test]
fn narrow_checkbox_uses_a_true_checkable_menu_and_keeps_its_command_identity() {
    let xml=r#"<customUI><ribbon><tabs><tab id="t" label="Home"><group id="g" label="Preferences">
      <checkBox id="a" label="Include all selected detail layers" onAction="Toggle"/>
      <checkBox id="b" label="Other enabled option"/>
      </group></tab></tabs></ribbon></customUI>"#;
    test_app_xml(675.,132.,xml,|rt,_,o,events|{
        let deck=o.key("command","a");
        check_occurrence(rt,&deck,"Include all selected detail layers",false,true);
        rt.set_viewport((106.,400.),1.5);frames(rt);
        let group=o.key("command","g");
        let _=rect(rt,&group);
        assert!(rt.elements().iter().all(|e|e.exiting||e.key.as_deref()!=Some(deck.as_str())));
        click(rt,&group);
        let row=o.key("entry","a");
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_deref()==Some(row.as_str())).unwrap();
        assert_eq!(e.role,"menuitemcheckbox");
        assert_eq!(e.label.as_deref(),Some("Include all selected detail layers"));
        #[cfg(windows)]
        assert_eq!(e.accessible_name.as_deref(),Some("Include all selected detail layers"));
        #[cfg(windows)] {
            let at=rt.accessibility_tree();
            assert!(at.nodes.iter().any(|(_,n)| n.role()==rune::a11y::Role::MenuItemCheckBox && n.label()==Some("Include all selected detail layers") && n.toggled()==Some(rune::a11y::Toggled::False)));
        }
        click(rt,&row);
        assert_eq!(events.borrow().last().unwrap().1["id"],"a");
        assert_eq!(events.borrow().last().unwrap().1["pressed"],true);
        assert!(o.doc(&rt.state).unwrap().controls["a"].pressed);
        rt.set_viewport((700.,400.),1.5);frames(rt);
        check_occurrence(rt,&deck,"Include all selected detail layers",true,true);
        click(rt,&deck);
        assert_eq!(events.borrow().last().unwrap().1["id"],"a");
        assert_eq!(events.borrow().last().unwrap().1["pressed"],false);
        assert_eq!(events.borrow().iter().filter(|(k,v)|k=="ribbon_action"&&v["id"]=="a").count(),2);
    });
}
