//! Real retained popup, pointer, keyboard, stale-handler and accessibility checks.
use super::super::tests::{click, frames, key, rect, test_app};
use super::*;
use crate::host::RuneHost;
const START:&str="<customUI><ribbon><tabs><tab id='t' label='Home' keytip='H'><group id='group' label='Tools' keytip='G'>";
const STOP: &str = "</group></tab></tabs></ribbon></customUI>";
type Rt = rune::Runtime<WindowState>;
fn install(rt: &mut Rt, host: &RuneHost, body: &str) -> Owner {
    let m = Model::parse(&format!("{START}{body}{STOP}")).unwrap();
    host.change(move |s| s.install_ribbon("MainRibbon", m))
        .unwrap();
    frames(rt);
    let snap = &rt.state.snapshot;
    Owner::new(
        "MainRibbon",
        snap.stamp,
        find_active(&snap.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap(),
    )
}
fn choice(o: &Owner, id: &str, item: &str) -> String {
    o.key("choice", &format!("{}:{id}{item}", id.len()))
}
fn hover(rt: &mut Rt, key: &str) {
    let [x, y, w, h] = rect(rt, key);
    rt.pointer_move(x + w * 0.5, y + h * 0.5);
    frames(rt);
}
fn element(rt: &mut Rt, key: &str) -> rune::ElementInfo {
    rt.elements()
        .into_iter()
        .find(|e| !e.exiting && e.key.as_deref() == Some(key))
        .unwrap_or_else(|| panic!("missing {key}"))
}
fn move_off(rt: &mut Rt) {
    rt.pointer_move(650., 378.);
    frames(rt);
}
const PALETTE:&str="<colorPalette id='paint' label='Paint' keytip='P' columns='2' itemWidth='30' itemHeight='27' onAction='PaintPicked' onPreview='PreviewColor' automaticLabel='Automatic' automaticColor='#182C44' noneLabel='No color' otherLabel='More colors'><itemGroup id='base' label='Base colors'><item id='red' label='Red' color='#FF1010'/><item id='blue' label='Blue' color='#1020F0'/></itemGroup></colorPalette>";
#[test]
fn palette_real_swatches_preview_cancel_and_single_commit() {
    test_app(652., |rt, host, _, ev| {
        let o = install(rt, host, PALETTE);
        let field = o.key("command", "paint");
        let blue = choice(&o, "paint", "blue");
        click(rt, &field);
        let a = rect(rt, &choice(&o, "paint", "red"));
        let b = rect(rt, &blue);
        assert!(
            b[0] > a[0] + a[2] * 0.7 && (b[1] - a[1]).abs() < 1.,
            "a swatch grid, not vertical menu rows: {a:?} {b:?}"
        );
        assert_eq!(element(rt, &blue).role, "gridcell");
        // Verify the visible image, not just JSON or an accessibility property.
        // Authored colors must survive either theme unchanged.
        let pixel = crate::gui::theme_contract_tests::live_frame(rt, 700, 400);
        let sample =
            |r: [f32; 4]| pixel.rgb((r[0] + r[2] * 0.5) as usize, (r[1] + r[3] * 0.5) as usize);
        assert_eq!(sample(a), [255, 16, 16]);
        assert_eq!(sample(b), [16, 32, 240]);
        ev.borrow_mut().clear();
        hover(rt, &blue);
        hover(rt, &blue);
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, v)| k == "ribbon_preview"
                    && v["phase"] == "preview"
                    && v["item_id"] == "blue")
                .count(),
            1
        );
        assert_eq!(o.doc(&rt.state).unwrap().revision, o.revision);
        key(rt, Key::Escape);
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, v)| k == "ribbon_preview" && v["phase"] == "cancel")
                .count(),
            1
        );
        assert!(!ev.borrow().iter().any(|(k, _)| k == "ribbon_change"));
        click(rt, &field);
        click(rt, &blue);
        let m = o.doc(&rt.state).unwrap();
        let v = m.controls["paint"].collection.as_ref().unwrap();
        assert_eq!(v.selected_id.as_deref(), Some("blue"));
        assert_eq!(v.color.as_deref(), Some("#1020F0"));
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, v)| k == "ribbon_change" && v["item_id"] == "blue")
                .count(),
            1
        );
        click(rt, &field);
        click(rt, &o.key("no-color", "5:paint"));
        let m = o.doc(&rt.state).unwrap();
        let v = m.controls["paint"].collection.as_ref().unwrap();
        assert!(v.no_color && !v.automatic && v.color.is_none() && v.selected_id.is_none());
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, v)| k == "ribbon_change" && v["action"] == "no_color")
                .count(),
            1
        );
    });
}
#[test]
fn actual_undo_highlights_newest_prefix_and_never_mutates_the_document_itself() {
    let xml="<undoList id='history' label='Undo' keytip='U' onAction='ApplyUndo' onPreview='PreviewUndo'><item id='n3' label='Three'/><item id='n2' label='Two'/><item id='barrier' label='Protected' enabled='false'/><item id='n1' label='Old'/></undoList>";
    test_app(652., |rt, host, _, ev| {
        let o = install(rt, host, xml);
        let b = o.key("command", "history");
        click(rt, &b);
        let target = choice(&o, "history", "n2");
        hover(rt, &target);
        let v = ev
            .borrow()
            .iter()
            .rev()
            .find(|(k, p)| k == "ribbon_preview" && p["phase"] == "preview")
            .unwrap()
            .1
            .clone();
        assert_eq!(v["undo_ids"], serde_json::json!(["n3", "n2"]));
        assert_eq!(v["count"], 2);
        assert!(element(rt, &choice(&o, "history", "n1")).disabled);
        assert_eq!(element(rt, &target).role, "option");
        key(rt, Key::End);
        key(rt, Key::Enter);
        let ev = ev.borrow();
        let a: Vec<_> = ev.iter().filter(|(k, _)| k == "ribbon_action").collect();
        assert_eq!(a.len(), 1);
        assert_eq!(a[0].1["undo_ids"], serde_json::json!(["n3", "n2"]));
        let m = o.doc(&rt.state).unwrap();
        assert_eq!(m.revision, o.revision + 1);
        assert_eq!(
            m.controls["history"]
                .collection
                .as_ref()
                .unwrap()
                .entries
                .len(),
            4
        );
    });
}
#[test]
fn gallery_inline_real_contents_missing_asset_and_independent_secondary_command() {
    let xml="<gallery id='styles' label='Style' inline='true' columns='2' itemWidth='56' itemHeight='50' onAction='Pick'><itemGroup id='shapes' label='Shapes'><item id='one' label='Red square' imageSvg='&lt;svg xmlns=&quot;http://www.w3.org/2000/svg&quot; viewBox=&quot;0 0 16 16&quot;&gt;&lt;rect width=&quot;16&quot; height=&quot;16&quot; fill=&quot;#ff1624&quot;/&gt;&lt;/svg&gt;'/><item id='two' label='Text style'/></itemGroup></gallery><gallery id='missing' label='Pictures' resourceRef='ID164'><button id='manage' label='Manage' onAction='Manage'/></gallery>";
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host, xml);
        let short = o.key("inline-choice", "6:stylesone");
        assert!(rt.find(&short).is_some(), "inline real tile missing");
        click(rt, &short);
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["styles"]
                .collection
                .as_ref()
                .unwrap()
                .selected_id
                .as_deref(),
            Some("one")
        );
        click(rt, &o.key("command", "missing"));
        assert!(
            rt.find(&o.key("collection-status", "missing")).is_some(),
            "resource identity must not disappear or turn into fabricated tiles"
        );
        click(rt, &o.key("entry", "manage"));
        assert_eq!(ev.borrow().last().unwrap().1["id"], "manage");
    });
}
#[test]
fn keyboard_collapsed_virtual_gallery_reaches_last_stable_item_and_no_idle_preview() {
    let mut xml=String::from("<gallery id='gallery' label='Tiles' keytip='J' columns='4' itemWidth='44' itemHeight='42' onAction='Picked' onPreview='Probe'>");
    for i in 0..360 {
        xml.push_str(&format!("<item id='i{i}' label='Tile {i}'/>"));
    }
    xml.push_str("</gallery>");
    test_app(75., |rt, host, _, ev| {
        let o = install(rt, host, &xml);
        move_off(rt);
        for k in [
            Key::Function(10),
            Key::Text("h".into()),
            Key::Text("g".into()),
            Key::Text("j".into()),
        ] {
            key(rt, k);
        }
        assert!(rt.find(&choice(&o, "gallery", "i0")).is_some());
        assert!(
            rt.find(&choice(&o, "gallery", "i359")).is_none(),
            "offscreen tile was eagerly mounted"
        );
        assert!(
            rt.elements()
                .iter()
                .filter(|e| e.role == "gridcell")
                .count()
                < 100,
            "more than the viewport and overscan was materialized"
        );
        key(rt, Key::End);
        for _ in 0..24 {
            rt.frame(0.06);
        }
        let last = choice(&o, "gallery", "i359");
        assert!(rt.find(&last).is_some(),"End must reveal final virtual row; preview={:?}, focused={:?}, grid/rows={:?}, mounted edge={:?}",
             ev.borrow().last(),rt.elements().iter().filter(|e|e.focused).map(|e|&e.key).collect::<Vec<_>>(),
             rt.elements().iter().filter(|e|e.role=="grid"||e.key.as_deref()==Some(&o.key("collection-rows","gallery"))).map(|e|(&e.key,e.rect,e.scrolled)).collect::<Vec<_>>(),
             rt.elements().iter().filter(|e|e.role=="gridcell").map(|e|(&e.label,e.rect)).last());
        let viewport = o.key("collection-view", "gallery");
        let shown = |rt: &mut Rt, k: &str| {
            let e = element(rt, k);
            let v = rect(rt, &viewport);
            assert!(
                e.focused,
                "mounted but not focused: {k}; focused={:?}",
                rt.elements()
                    .iter()
                    .filter(|e| e.focused)
                    .map(|e| &e.key)
                    .collect::<Vec<_>>()
            );
            assert!(
                e.rect[1] >= v[1] - 1. && e.rect[1] + e.rect[3] <= v[1] + v[3] + 1.,
                "keyboard target outside viewport: {:?} {v:?}",
                e.rect
            );
        };
        shown(rt, &last);
        key(rt, Key::PageUp);
        for _ in 0..24 {
            rt.frame(0.06);
        }
        let mid = ev
            .borrow()
            .iter()
            .rev()
            .find(|(k, p)| k == "ribbon_preview" && p["phase"] == "preview")
            .unwrap()
            .1["item_id"]
            .as_str()
            .unwrap()
            .to_string();
        assert_ne!(mid, "i359");
        assert_ne!(mid, "i0");
        shown(rt, &choice(&o, "gallery", &mid));
        key(rt, Key::Home);
        for _ in 0..24 {
            rt.frame(0.06);
        }
        shown(rt, &choice(&o, "gallery", "i0"));
        key(rt, Key::PageDown);
        for _ in 0..24 {
            rt.frame(0.06);
        }
        let mid = ev
            .borrow()
            .iter()
            .rev()
            .find(|(k, p)| k == "ribbon_preview" && p["phase"] == "preview")
            .unwrap()
            .1["item_id"]
            .as_str()
            .unwrap()
            .to_string();
        assert_ne!(mid, "i0");
        shown(rt, &choice(&o, "gallery", &mid));
        key(rt, Key::End);
        for _ in 0..24 {
            rt.frame(0.06);
        }
        shown(rt, &last);
        let preview = ev.borrow().len();
        for _ in 0..16 {
            rt.frame(0.1);
        }
        assert_eq!(ev.borrow().len(), preview, "idle-generated events");
        key(rt, Key::Enter);
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, p)| k == "ribbon_change" && p["item_id"] == "i359")
                .count(),
            1
        );
        assert_eq!(
            o.doc(&rt.state).unwrap().controls["gallery"]
                .collection
                .as_ref()
                .unwrap()
                .selected_id
                .as_deref(),
            Some("i359")
        );
    });
}
#[test]
fn retained_cell_from_old_popup_cannot_commit_or_close_reopened_palette() {
    use rune::runtime::AppDriver;
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host, PALETTE);
        let trigger = o.key("command", "paint");
        let blue = choice(&o, "paint", "blue");
        click(rt, &trigger);
        let path = element(rt, &blue).path;
        let tree = &rt.core().tree;
        let press = tree
            .node_by_id(tree.id_of_path(&path).unwrap())
            .unwrap()
            .handlers
            .on_press
            .clone()
            .expect("real cell press");
        key(rt, Key::Escape);
        click(rt, &trigger);
        ev.borrow_mut().clear();
        let (_, mut driver) = rt.split_mut();
        let mut tx = Tx::default();
        press(driver.states(), &mut tx);
        frames(rt);
        assert!(rt.find(&blue).is_some());
        assert!(ev.borrow().is_empty());
        click(rt, &blue);
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, p)| k == "ribbon_change" && p["item_id"] == "blue")
                .count(),
            1
        );
    });
}
#[test]
fn default_command_is_a_real_split_no_selection_and_repeatable_owner_actions() {
    let xml="<colorPalette id='paint' label='Paint' keytip='P' size='large' defaultCommand='true' onAction='Paint'><item id='red' label='Red' color='#FF2244'/></colorPalette><undoList id='undo' label='Undo' keytip='U' defaultCommand='true' onAction='Undo'><item id='a' label='Latest'/><item id='b' label='Older'/></undoList>";
    test_app(652., |rt, host, _, ev| {
        let o = install(rt, host, xml);
        let primary = o.key("collection-apply", "paint");
        let arrow = o.key("command", "paint");
        let p = rect(rt, &primary);
        let q = rect(rt, &arrow);
        assert!(
            p[0] + p[2] <= q[0] + 1. && p[3] >= 40. && q[2] >= 15.,
            "separate real large primary and arrow {p:?} {q:?}"
        );
        assert!(element(rt, &primary).disabled);
        assert!(!element(rt, &arrow).disabled);
        click(rt, &primary);
        assert!(rt.state.ribbon_ui.popup.is_none() && ev.borrow().is_empty());
        click(rt, &arrow);
        click(rt, &choice(&o, "paint", "red"));
        let rev = o.doc(&rt.state).unwrap().revision;
        ev.borrow_mut().clear();
        for _ in 0..2 {
            click(rt, &primary);
        }
        assert!(rt.state.ribbon_ui.popup.is_none());
        assert_eq!(o.doc(&rt.state).unwrap().revision, rev);
        assert_eq!(
            ev.borrow()
                .iter()
                .filter(|(k, p)| k == "ribbon_action"
                    && p["action"] == "apply_current"
                    && p["color"] == "#FF2244")
                .count(),
            2
        );
        key(rt, Key::Down);
        assert!(rt.find(&choice(&o, "paint", "red")).is_some());
        key(rt, Key::Escape);
        ev.borrow_mut().clear();
        click(rt, &o.key("collection-apply", "undo"));
        let r = ev.borrow().last().unwrap().1.clone();
        assert_eq!(r["action"], "apply_current");
        assert_eq!(r["undo_ids"], serde_json::json!(["a"]));
        click(rt, &o.key("command", "undo"));
        click(rt, &choice(&o, "undo", "b"));
        assert_eq!(
            ev.borrow().last().unwrap().1["undo_ids"],
            serde_json::json!(["a", "b"])
        );
        assert_eq!(o.doc(&rt.state).unwrap().revision, rev + 1);
    });
}
#[test]
fn collapsed_split_primary_cannot_replace_the_arrow_or_choose_an_older_history() {
    test_app(75., |rt, host, _, ev| {
        let o=install(rt,host,"<undoList id='undo' keytip='U' label='Undo' defaultCommand='true' onAction='Undo'><item id='a' label='Newest'/><item id='b' label='Older'/></undoList><button id='tail' label='Another command' onAction='Done'/>");
        let group = o.key("command", "group");
        click(rt, &group);
        let primary = o.key("collection-apply", "undo");
        let arrow = o.key("entry", "undo");
        assert_ne!(rect(rt, &primary), rect(rt, &arrow));
        click(rt, &primary);
        assert!(rt.state.ribbon_ui.popup.is_none());
        let last = ev.borrow().last().unwrap().1.clone();
        assert_eq!(last["undo_ids"], serde_json::json!(["a"]));
        assert_eq!(last["action"], "apply_current");
        click(rt, &group);
        click(rt, &arrow);
        click(rt, &choice(&o, "undo", "b"));
        assert_eq!(
            ev.borrow().last().unwrap().1["undo_ids"],
            serde_json::json!(["a", "b"])
        );
    });
}
#[test]
fn popup_resize_grip_changes_only_local_extent_and_respects_vertical_mode() {
    for mode in ["vertical", "both"] {
        test_app(645., |rt, host, _, ev| {
            let mut s = format!("<gallery id='g' label='Gallery' menuResize='{mode}' columns='3'>");
            for i in 0..50 {
                s.push_str(&format!("<item id='r{i}' label='Real tile {i}'/>"));
            }
            s.push_str("</gallery>");
            let o = install(rt, host, &s);
            click(rt, &o.key("command", "g"));
            let v = o.key("collection-view", "g");
            let before = rect(rt, &v);
            let grip = element(rt, &o.key("collection-resize", "g"));
            assert_eq!(grip.role, "separator");
            let [x, y, w, h] = grip.rect;
            let (x, y) = (x + w * 0.5, y + h * 0.5);
            rt.pointer_move(x, y);
            rt.pointer_down(x, y);
            rt.pointer_move(x + 25., y - 25.);
            rt.pointer_up(x + 25., y - 25.);
            frames(rt);
            let after = rect(rt, &v);
            assert!(
                after[3] < before[3] - 10.,
                "{mode}: {before:?} -> {after:?}"
            );
            if mode == "both" {
                assert!(after[2] > before[2] + 10.);
            } else {
                assert!((after[2] - before[2]).abs() < 1.);
            }
            assert_eq!(o.doc(&rt.state).unwrap().revision, o.revision);
            assert!(ev.borrow().is_empty());
        });
    }
}

#[test]
fn dirty_editor_to_inline_choice_and_keyboard_tab_leave_preserve_order_without_echo() {
    let xml="<editBox id='edit' label='Edit' onChange='Changed'/><gallery id='styles' label='Styles' inline='true' onPreview='Preview' onAction='Choose'><item id='one' label='One'/><item id='two' label='Two'/></gallery></group></tab><tab id='v' label='View' keytip='V'><group id='vg' label='Commands'><button id='end' label='Finish' onAction='End'/>";
    test_app(675., |rt, host, _, ev| {
        let o = install(rt, host, xml);
        let one = o.key("inline-choice", "6:stylesone");
        let two = o.key("inline-choice", "6:stylestwo");
        click(rt, &o.key("command", "edit"));
        key(rt, Key::Text("x".into()));
        ev.borrow_mut().clear();
        click(rt, &one);
        let trace = ev
            .borrow()
            .iter()
            .filter(|(k, _)| k == "ribbon_change")
            .map(|(_, p)| p["id"].as_str().unwrap().to_string())
            .collect::<Vec<_>>();
        assert_eq!(
            trace,
            ["edit", "styles"],
            "the first physical click commits the draft then the chosen tile"
        );
        hover(rt, &two);
        assert_eq!(ev.borrow().last().unwrap().1["phase"], "preview");
        ev.borrow_mut().clear();
        key(rt, Key::Function(10));
        key(rt, Key::Text("v".into()));
        let rows = ev.borrow();
        let last = rows
            .iter()
            .position(|(k, _)| k == "ribbon_select_tab")
            .expect("real tab action");
        assert_eq!(
            rows[..last]
                .iter()
                .filter(|(k, p)| k == "ribbon_preview" && p["phase"] == "cancel")
                .count(),
            1
        );
        assert!(rows[last..].iter().all(|(k, _)| k != "ribbon_preview"));
        assert_eq!(o.doc(&rt.state).unwrap().active_tab.as_deref(), Some("v"));
    });
}

#[test]
fn automatic_ink_preserves_authored_help_and_exposes_rgb_independently() {
    test_app(652., |rt, host, _, _| {
        for explicit in [true, false] {
            let attr = if explicit {
                " automaticTooltip='Use the document ink'"
            } else {
                ""
            };
            let xml=format!("<colorPalette id='ink' label='Ink' automaticLabel='Automatic ink' automaticColor='#344957'{attr}/>");
            let o = install(rt, host, &xml);
            click(rt, &o.key("command", "ink"));
            let e = element(rt, &o.key("automatic", "3:ink"));
            assert_eq!(e.label.as_deref(), Some("Automatic ink"));
            assert_eq!(e.description.as_deref(), Some("Automatic ink: #344957"));
            assert_eq!(
                e.help.as_deref(),
                Some(if explicit {
                    "Use the document ink"
                } else {
                    "Automatic ink: #344957"
                })
            );
            key(rt, Key::Escape);
        }
    });
}
