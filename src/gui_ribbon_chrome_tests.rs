// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Drive the presented Rune controls; the FIFO snapshot and real callbacks, not
//! a mirror of our transient widgets, are the acceptance oracle.
use super::tests::{click, frames, key, rect, test_app};
use super::*;
use crate::{host::RuneHost, theme::Mode};

const XML: &str = r##"<customUI><ribbon>
<qat id="quick" position="above" onAction="OnQuick"><item id="ps" ref="save"/><item id="pe" ref="export" pinned="false"/>
<item id="pd" ref="disabled"/><item id="ph" ref="hidden"/></qat>
<tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Commands"><button id="save" label="Save" onAction="Save"/>
<button id="disabled" label="Not enabled" enabled="false"/><button id="hidden" label="Not visible" visible="false"/></group></tab>
<tab id="more" label="More"><group id="other" label="Other"><button id="export" label="Export" onAction="Export"/></group></tab>
<contextGroup id="tools" label="Picture Tools" visible="false" accent="#FF4080">
<tab id="format" label="Format"><group id="fmt" label="Format"><button id="crop" label="Crop" onAction="Crop"/></group></tab></contextGroup></tabs>
<backstage id="file" label="File" keytip="F" onAction="FileView">
<page id="info" label="Info"><button id="print" label="Print" onAction="Print"/></page>
<page id="recent" label="Recent files" recent="true" recentLabel="Pinned documents" recentWidth="300" onAction="Reopen">
<item id="doc1" label="Document A" tag="owner:path"/><item id="doc2" label="Do not open" enabled="false"/></page>
</backstage></ribbon></customUI>"##;
fn install(rt: &mut rune::Runtime<WindowState>, host: &RuneHost) -> Owner {
    let m = Model::parse(XML).unwrap();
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
fn exists(rt: &mut rune::Runtime<WindowState>, key: &str) -> bool {
    rt.elements()
        .into_iter()
        .any(|e| !e.exiting && e.key.as_deref() == Some(key))
}
fn patch(rt: &mut rune::Runtime<WindowState>, host: &RuneHost, json: &'static str) {
    host.change(move |s| s.patch_ribbon("MainRibbon", json).map(|_| ()))
        .unwrap();
    rt.update_if(|s, _| s.refresh());
    frames(rt);
}
pub(super) fn held(
    rt: &mut rune::Runtime<WindowState>,
    key: &str,
) -> impl Fn(&mut rune::Runtime<WindowState>) + use<> {
    let path = rt
        .elements()
        .into_iter()
        .find(|e| !e.inert && !e.exiting && e.key.as_deref() == Some(key))
        .expect("interactive mounted command")
        .path;
    let tree = &rt.core().tree;
    let press = tree
        .node_by_id(tree.id_of_path(&path).unwrap())
        .unwrap()
        .handlers
        .on_press
        .clone()
        .unwrap();
    move |rt| {
        use rune::runtime::AppDriver;
        let mut tx = Tx::default();
        let (_, mut app) = rt.split_mut();
        press(app.states(), &mut tx);
        frames(rt);
    }
}
#[test]
fn quick_access_customizes_real_pins_order_position_and_routes_inactive_target_once() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        let q = o.key("qat", "quick");
        assert!(rect(rt, &q)[1] < rect(rt, &o.key("tab", "home"))[1]);
        assert!(!exists(rt, &o.key("command", "pe")));
        assert!(!exists(rt, &o.key("command", "ph")));
        let disabled = rt
            .elements()
            .into_iter()
            .find(|e| e.key.as_deref() == Some(&o.key("command", "pd")))
            .unwrap();
        assert!(disabled.inert);
        click(rt, &o.key("command", "ps"));
        {
            let e = events.borrow();
            assert_eq!(e.last().unwrap().1["source"], "qat");
            assert_eq!(e.last().unwrap().1["id"], "save");
        }
        click(rt, &o.key("open", "quick"));
        click(rt, &o.key("qat-pin", "pe"));
        click(rt, &o.key("qat-earlier", "pe"));
        click(rt, &o.key("qat-position", "quick"));
        assert_eq!(
            o.doc(&rt.state).unwrap().qat.as_ref().unwrap().items[0].id,
            "pe"
        );
        click(rt, &o.key("qat-done", "quick"));
        assert!(rect(rt, &q)[1] > rect(rt, &o.key("tab", "home"))[1]);
        assert!(rect(rt, &o.key("command", "pe"))[0] < rect(rt, &o.key("command", "ps"))[0]);
        events.borrow_mut().clear();
        // E belongs to the inactive 'more' tab. Its pinned occurrence must
        // change neither the active tab nor the command/callback identity.
        click(rt, &o.key("command", "pe"));
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("home")
        );
        let e = events.borrow();
        assert_eq!(e.len(), 1);
        assert_eq!(e[0].0, "ribbon_action");
        assert_eq!(e[0].1["id"], "export");
        assert_eq!(e[0].1["source_id"], "pe");
        assert_eq!(e[0].1["callback"], "Export");
    });
}
#[test]
fn quick_access_reopened_customize_rejects_retained_row_and_hidden_target() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        click(rt, &o.key("open", "quick"));
        let old = held(rt, &o.key("qat-pin", "pe"));
        key(rt, Key::Escape);
        click(rt, &o.key("open", "quick"));
        let before = o.doc(&rt.state).unwrap().revision;
        let count = events.borrow().len();
        old(rt);
        assert!(exists(rt, &o.key("qat-dialog", "quick")));
        assert_eq!(o.doc(&rt.state).unwrap().revision, before);
        assert_eq!(events.borrow().len(), count);
        key(rt, Key::Escape);
        let was = held(rt, &o.key("command", "ps"));
        patch(rt, host, r#"{"controls":[{"id":"g","visible":false}]}"#);
        was(rt);
        assert_eq!(events.borrow().len(), count);
        assert!(!exists(rt, &o.key("command", "ps")));
        patch(rt, host, r#"{"qat":{"visible":false}}"#);
        assert!(!exists(rt, &o.key("qat", "quick")));
        assert!(!exists(rt, &o.key("open", "quick")));
    });
}
#[test]
fn backstage_is_a_client_sized_pane_with_real_nested_commands_pages_mru_and_escape() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        key(rt, Key::Function(10));
        key(rt, Key::Text("f".into()));
        let pane = rect(rt, &o.key("backstage", "file"));
        assert!(
            pane[2] >= 690. && pane[3] >= 390.,
            "window client, not the 132-DIP ribbon: {pane:?}"
        );
        assert!(!exists(rt, &o.key("command", "save")));
        assert!(exists(rt, &o.key("command", "print")));
        click(rt, &o.key("command", "print"));
        assert_eq!(events.borrow().last().unwrap().1["callback"], "Print");
        click(rt, &o.key("backstage-page", "recent"));
        assert!(!exists(rt, &o.key("command", "print")));
        assert!(exists(rt, &o.key("backstage-recent", "doc1")));
        let pending = held(rt, &o.key("backstage-recent", "doc1"));
        host.set_theme(Mode::Light);
        frames(rt);
        assert_eq!(
            o.doc(&rt.state)
                .unwrap()
                .backstage
                .as_ref()
                .unwrap()
                .active_page
                .as_deref(),
            Some("recent")
        );
        events.borrow_mut().clear();
        click(rt, &o.key("backstage-recent", "doc1"));
        {
            let e = events.borrow();
            assert_eq!(e.len(), 1);
            assert_eq!(e[0].1["source"], "backstage");
            assert_eq!(e[0].1["item_id"], "doc1");
            assert_eq!(e[0].1["item_tag"], "owner:path");
        }
        let rev = o.doc(&rt.state).unwrap().revision;
        key(rt, Key::Escape);
        assert!(!exists(rt, &o.key("backstage", "file")));
        assert!(o.doc(&rt.state).unwrap().revision > rev);
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("open", "file").as_str())
        );
        click(rt, &o.key("open", "file"));
        let count = events.borrow().len();
        pending(rt);
        assert_eq!(
            events.borrow().len(),
            count,
            "an old recent item cannot invoke on reopen"
        );
        click(rt, &o.key("backstage-close", "file"));
        assert!(exists(rt, &o.key("command", "save")));
    });
}
#[test]
fn context_group_band_and_keyboard_follow_visibility_active_fallback_and_owner_patch_is_quiet() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        assert!(!exists(rt, &o.key("tab", "format")));
        assert!(!exists(rt, &o.key("context", "tools")));
        events.borrow_mut().clear();
        patch(
            rt,
            host,
            r##"{"controls":[{"id":"tools","visible":true,"accent":"#008080"}],"active_tab":"format"}"##,
        );
        assert!(events.borrow().is_empty());
        let (c, f) = (
            rect(rt, &o.key("context", "tools")),
            rect(rt, &o.key("tab", "format")),
        );
        assert!(
            c[2] >= f[2] && c[1] + c[3] <= f[1] + 0.01,
            "band {c:?}, tab {f:?}"
        );
        assert!(exists(rt, &o.key("command", "crop")));
        let old = held(rt, &o.key("command", "crop"));
        patch(rt, host, r#"{"controls":[{"id":"tools","visible":false}]}"#);
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("home")
        );
        assert!(!exists(rt, &o.key("tab", "format")));
        assert!(!exists(rt, &o.key("command", "crop")));
        old(rt);
        assert!(events.borrow().is_empty());
        click(rt, &o.key("tab", "home"));
        key(rt, Key::Right);
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("more")
        );
        key(rt, Key::Right);
        assert_eq!(
            o.doc(&rt.state).unwrap().active_tab.as_deref(),
            Some("home")
        );
        // Chrome KeyTips must not join Left/Right's ordinary tabs list.
        assert!(!o.doc(&rt.state).unwrap().backstage.as_ref().unwrap().open);
    });
}

#[test]
fn short_qat_only_and_narrow_backstage_keep_keyboard_reachable_and_do_not_reopen_customize() {
    test_app(675., |rt, host, _, events| {
        let o = install(rt, host);
        click(rt, &o.key("open", "quick"));
        assert!(exists(rt, &o.key("qat-dialog", "quick")));
        // The anchored demo mount shrinks from 132 to 32 DIP at this client size.
        rt.set_viewport((315., 300.), 1.);
        frames(rt);
        assert!(!exists(rt, &o.key("qat", "quick")));
        assert!(!exists(rt, &o.key("qat-dialog", "quick")));
        rt.set_viewport((315., 400.), 1.);
        frames(rt);
        assert!(exists(rt, &o.key("qat", "quick")));
        assert!(!exists(rt, &o.key("qat-dialog", "quick")));
        click(rt, &o.key("open", "file"));
        let pg = o.key("backstage-page", "info");
        click(rt, &pg);
        key(rt, Key::Right);
        assert_eq!(
            o.doc(&rt.state)
                .unwrap()
                .backstage
                .as_ref()
                .unwrap()
                .active_page
                .as_deref(),
            Some("recent")
        );
        assert_eq!(
            rt.presented_focus_key(),
            Some(o.key("backstage-page", "recent").as_str())
        );
        let pane = rect(rt, &o.key("backstage", "file"));
        assert!((pane[2] - 315.).abs() < 1. && pane[3] >= 395.);
        let count = events.borrow().len();
        rt.set_viewport((700., 400.), 1.);
        frames(rt);
        assert_eq!(events.borrow().len(), count);
        let pane = rect(rt, &o.key("backstage", "file"));
        assert!(pane[2] >= 695.);
        assert!(exists(rt, &o.key("backstage-recent", "doc1")));
        key(rt, Key::Escape);
        let only = r#"<customUI><ribbon><commands><button id="s" label="Save" onAction="Save"/></commands><tabs/><qat id="q"><item id="p" ref="s"/></qat></ribbon></customUI>"#;
        let model = Model::parse(only).unwrap();
        host.change(move |s| s.install_ribbon("MainRibbon", model))
            .unwrap();
        frames(rt);
        rt.set_viewport((500., 296.), 1.);
        frames(rt);
        let m = find_active(&rt.state.snapshot.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap();
        let other = Owner::new("MainRibbon", rt.state.snapshot.stamp, m);
        assert!(exists(rt, &other.key("command", "p")));
        events.borrow_mut().clear();
        click(rt, &other.key("command", "p"));
        assert_eq!(events.borrow().len(), 1);
        assert_eq!(events.borrow()[0].1["id"], "s");
    });
}

#[test]
fn keyboard_file_navigation_ends_inline_preview_before_unmount() {
    test_app(675., |rt, host, _, ev| {
        let xml = r#"<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Styles">
            <gallery id="styles" label="Styles" inline="true" columns="2" itemWidth="50" itemHeight="32" onPreview="PreviewStyle">
              <item id="first" label="First style"/><item id="next" label="Next style"/>
            </gallery></group></tab></tabs><backstage id="file" label="File" keytip="F" onAction="FileView">
            <page id="info" label="Info"/></backstage></ribbon></customUI>"#;
        let model = Model::parse(xml).unwrap();
        host.change(move |s| s.install_ribbon("MainRibbon", model))
            .unwrap();
        frames(rt);
        let snap = &rt.state.snapshot;
        let m = find_active(&snap.tree, "MainRibbon")
            .unwrap()
            .ribbon
            .as_ref()
            .unwrap();
        let o = Owner::new("MainRibbon", snap.stamp, m);
        let [x, y, w, h] = rect(rt, &o.key("inline-choice", "6:stylesfirst"));
        rt.pointer_move(x + w / 2., y + h / 2.);
        frames(rt);
        assert!(ev.borrow().iter().any(|(k, p)| k == "ribbon_preview"
            && p["phase"] == "preview"
            && p["item_id"] == "first"));
        // No pointer departure to synthesize a leave event.
        key(rt, Key::Function(10));
        key(rt, Key::Text("f".into()));
        let m = o.doc(&rt.state).unwrap();
        assert!(m.backstage.as_ref().unwrap().open);
        assert_eq!(
            m.controls["styles"]
                .collection
                .as_ref()
                .unwrap()
                .selected_id,
            None
        );
        let log = ev.borrow();
        let terminal = log
            .iter()
            .enumerate()
            .filter(|(_, (k, p))| k == "ribbon_preview" && p["phase"] == "cancel")
            .map(|(i, _)| i)
            .collect::<Vec<_>>();
        let opened = log
            .iter()
            .position(|(k, p)| {
                k == "ribbon_navigation" && p["action"] == "open" && p["open"] == true
            })
            .unwrap();
        assert_eq!(
            terminal.len(),
            1,
            "expected one preview cancellation before opening File: {log:?}"
        );
        assert!(terminal[0] < opened && !log.iter().any(|(k, _)| k == "ribbon_change"));
    });
}
