// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
use crate::gui::{poll, view};
use crate::host::WINDOW_TEST_LOCK;
use crate::ribbon::RibbonModel;
use crate::{RuneHost, UiNode};
use serde_json::json;

fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..6 {
        rt.frame(0.016);
    }
}
fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let suffix = key
        .as_bytes()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect::<String>();
    let e = rt
        .elements()
        .into_iter()
        .find(|e| {
            !e.exiting
                && e.key.as_ref().is_some_and(|k| {
                    (k.contains("-command-") || k.contains("-entry-"))
                        && k.ends_with(&format!("-{suffix}"))
                })
        })
        .unwrap_or_else(|| {
            panic!(
                "missing menu command {key}: {:?}",
                rt.elements()
                    .iter()
                    .filter_map(|e| e.key.as_ref())
                    .collect::<Vec<_>>()
            )
        });
    let [x, y, w, h] = e.rect;
    let (x, y) = (x + w * 0.5, y + h * 0.5);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
use std::sync::atomic::{AtomicU32, Ordering};
extern "C" fn count_events(
    user: *mut std::ffi::c_void,
    _id: *const std::ffi::c_char,
    _kind: *const std::ffi::c_char,
    _payload: *const std::ffi::c_char,
) {
    unsafe { &*user.cast::<AtomicU32>() }.fetch_add(1, Ordering::Relaxed);
}
fn with_menu(
    w: f32,
    h: f32,
    content: &str,
    test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &AtomicU32),
) {
    let _g = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let events = AtomicU32::new(0);
    let host = RuneHost::start(
        Some(count_events),
        (&events as *const AtomicU32).cast_mut().cast(),
    )
    .unwrap();
    let mut tree: UiNode = serde_json::from_value(json!({
        "name":"Root","kind":"form","w":w,"h":h,"fmx_layout":true,"children":[
            {"name":"Ribbon","kind":"ribbon","x":5,"y":5,"w":w-10.0,"h":132.0,
            "anchors":{"right":true}}
        ]
    }))
    .unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    let xml = format!(
        r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs><tab id="t" label="Tab"><group id="g" label="Tools">{content}</group></tab></tabs></ribbon></customUI>"#
    );
    let model = RibbonModel::parse(&xml).unwrap();
    host.change(move |s| {
        s.replace_tree(tree);
        s.install_ribbon("Ribbon", model)
    })
    .unwrap();
    let scope = host.open_gui().unwrap();
    let client = scope.client();
    let snapshot = client.snapshot(None).unwrap().unwrap();
    let state = WindowState::from_snapshot(client, snapshot, None);
    let mut spec = rune::AppSpec::without_init("Embedded popup geometry test", (w, h), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((w, h), rune::Env::new(true, 1.));
    frames(&mut rt);
    test(&mut rt, &host, &events);
}

#[test]
fn outward_rounding_clips_and_rejects_bad_geometry() {
    assert_eq!(
        physical_rect([-1.1, 2.2, 7.4, 4.1], 1., (10, 10), 1.5),
        Some(PhysicalRect {
            left: 0,
            top: 3,
            right: 10,
            bottom: 10
        })
    );
    for invalid in [
        [0., 0., 0., 1.],
        [f32::NAN, 0., 1., 1.],
        [0., f32::INFINITY, 1., 1.],
        [20., 20., 1., 1.],
        [-2., 0., 1., 1.],
        [0., 0., 1., -1.],
    ] {
        assert_eq!(physical_rect(invalid, 1., (10, 10), 1.), None);
    }
    assert_eq!(physical_rect([0., 0., 1., 1.], 0., (10, 10), 1.), None);
    assert_eq!(
        physical_rect([0., 0., 1., 1.], 1., (10, 10), f32::NAN),
        None
    );
}

#[test]
fn actual_root_and_nested_surfaces_token_and_frame_fences() {
    with_menu(
        640.,
        400.,
        r#"<menu id="outer" label="Outer"><button id="one" label="First"/><menu id="nested" label="Nested"><button id="two" label="Second"/></menu></menu>"#,
        |rt, _, _| {
            let mut ledger = PopupOverlay::new(19, 1, (640, 400), 1.);
            ledger.set_enabled(rt, true);
            frames(rt);
            click(rt, "outer");
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            ledger.after_frame(rt, false);
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            ledger.after_frame(rt, true);
            let first = ledger.snapshot(rt, true);
            assert_eq!(
                first.status,
                Status::Presented,
                "actual menu metadata: {:?}",
                rt.elements()
                    .iter()
                    .filter(|e| e.role == "menu")
                    .map(|e| (&e.key, &e.test_id, e.rect, e.exiting))
                    .collect::<Vec<_>>()
            );
            assert_eq!(first.rects.len(), 1); // no full-window scrim
            assert_ne!(
                first.rects[0],
                PhysicalRect {
                    left: 0,
                    top: 0,
                    right: 640,
                    bottom: 400
                }
            );
            click(rt, "nested");
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            ledger.after_frame(rt, true);
            let nested = ledger.snapshot(rt, true);
            assert_eq!(
                nested.status,
                Status::Presented,
                "nested metadata: {:?}",
                rt.elements()
                    .iter()
                    .filter(|e| e.role == "menu")
                    .map(|e| (&e.key, &e.test_id, e.rect, e.exiting))
                    .collect::<Vec<_>>()
            );
            assert_eq!(nested.rects.len(), 2);
            assert_eq!(nested.fence.popup, first.fence.popup);
            assert!(nested.fence.frame > first.fence.frame);
            assert_eq!(ledger.snapshot(rt, false).status, Status::Closed);
            ledger.visibility_changed();
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            ledger.resize((960, 600), 1.5);
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            assert!(!ledger.dismiss(rt, true, nested.fence));
            rt.set_viewport((640., 400.), 1.5);
            frames(rt);
            ledger.after_frame(rt, true);
            let resized = ledger.snapshot(rt, true);
            assert_eq!(resized.status, Status::Presented);
            assert!(resized
                .rects
                .iter()
                .all(|r| r.right <= 960 && r.bottom <= 600));
            ledger.rebind(2, (960, 600), 1.5);
            assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
            assert!(!ledger.dismiss(rt, true, resized.fence));
            rt.invalidate();
            frames(rt);
            ledger.after_frame(rt, true);
            let rebound = ledger.snapshot(rt, true);
            assert_eq!(rebound.status, Status::Presented);
            assert!(ledger.dismiss(rt, true, rebound.fence));
            assert!(!ledger.dismiss(rt, true, rebound.fence));
            assert_eq!(ledger.snapshot(rt, true).status, Status::Closed); // even while exit pixels exist
            frames(rt);
            click(rt, "outer");
            ledger.after_frame(rt, true);
            let reopened = ledger.snapshot(rt, true);
            assert_eq!(reopened.status, Status::Presented);
            assert_ne!(reopened.fence.popup, rebound.fence.popup);
            assert!(!ledger.dismiss(rt, true, rebound.fence));
            assert!(ledger.dismiss(rt, true, reopened.fence));
            ledger.set_enabled(rt, false);
            frames(rt);
            click(rt, "outer");
            assert_eq!(ledger.snapshot(rt, true).status, Status::Closed);
            assert!(rt.elements().iter().all(|e| e
                .test_id
                .as_ref()
                .is_none_or(|m| !m.starts_with("rune-overlay-"))));
        },
    );
}

#[test]
fn long_menu_is_bounded_and_custom_rows_are_not_claimed() {
    let rows = (0..60)
        .map(|i| format!(r#"<button id="b{i}" label="Choice {i}"/>"#))
        .collect::<String>();
    let markup = format!(r#"<menu id="long" label="Long">{rows}</menu>"#);
    with_menu(340., 260., &markup, |rt, _, _| {
        let mut ledger = PopupOverlay::new(20, 1, (340, 260), 1.);
        ledger.set_enabled(rt, true);
        frames(rt);
        click(rt, "long");
        ledger.after_frame(rt, true);
        let v = ledger.snapshot(rt, true);
        assert_eq!(v.status, Status::Presented);
        assert_eq!(v.rects.len(), 1);
        let r = v.rects[0];
        assert!(r.left < r.right && r.top < r.bottom && r.right <= 340 && r.bottom <= 260);
        // End must scroll the final item into the visible (not merely
        // authored) surface before a native overlay may advertise it.
        rt.key(rune::KeyEvent {
            key: rune::Key::End,
            mods: Default::default(),
        });
        frames(rt);
        let last = rt
            .elements()
            .into_iter()
            .find(|e| !e.exiting && e.key.as_ref().is_some_and(|k| k.ends_with("-entry-623539")))
            .expect("last long-menu row");
        assert!(
            last.visible[2] > 0.0 && last.visible[3] > 0.0,
            "End left final row clipped: {:?}",
            last.visible
        );
        assert!(ledger.dismiss(rt, true, v.fence));
    });
    // Group collapse is the supported schema route for a custom edit row.
    // The bounded presenter must not advertise that compound popup as plain.
    with_menu(
        86.,
        260.,
        r#"<editBox id="edit" label="Edit" width="140" onChange="Edit"/><editBox id="second" label="Other" width="140"/><button id="save" label="Save"/>"#,
        |rt, _, _| {
            let mut ledger = PopupOverlay::new(21, 1, (86, 260), 1.);
            ledger.set_enabled(rt, true);
            frames(rt);
            click(rt, "g");
            ledger.after_frame(rt, true);
            let v = ledger.snapshot(rt, true);
            assert_eq!(v.status, Status::Unsupported);
            assert!(v.rects.is_empty());
        },
    );
}

#[test]
fn branch_and_reimport_fence_no_replay_and_opaque_square_surfaces() {
    const MENU: &str = r#"<menu id="outer" label="Outer"><menu id="branchA" label="A"><button id="itemA" label="A action" onAction="A"/></menu><menu id="branchB" label="B"><button id="itemB" label="B action" onAction="B"/></menu></menu>"#;
    with_menu(640., 400., MENU, |rt, host, events| {
        let mut ledger = PopupOverlay::new(30, 1, (640, 400), 1.);
        ledger.set_enabled(rt, true);
        frames(rt);
        click(rt, "outer");
        click(rt, "branchA");
        ledger.after_frame(rt, true);
        let a = ledger.snapshot(rt, true);
        assert_eq!(a.status, Status::Presented);
        assert_eq!(a.rects.len(), 2);
        let surfaces = rt
            .elements()
            .into_iter()
            .filter(|e| {
                !e.exiting
                    && e.role == "menu"
                    && e.test_id
                        .as_ref()
                        .is_some_and(|m| m.starts_with("rune-overlay-"))
            })
            .collect::<Vec<_>>();
        assert_eq!(surfaces.len(), 2);
        assert!(surfaces
            .iter()
            .all(|e| e.radius == 0. && e.effective_fill.is_some_and(|c| c.a == 1.0)));
        click(rt, "branchB");
        assert_eq!(ledger.snapshot(rt, true).status, Status::Pending);
        ledger.after_frame(rt, true);
        let b = ledger.snapshot(rt, true);
        assert_eq!(b.status, Status::Presented);
        assert_eq!(a.fence.popup, b.fence.popup);
        // A whole-menu outside dismiss remains valid for its gesture even
        // after the nested branch/frame changes. It is never reused for hit routing.
        assert!(ledger.dismiss(rt, true, a.fence));
        assert_eq!(events.load(Ordering::Relaxed), 0);
        frames(rt);
        click(rt, "outer");
        ledger.after_frame(rt, true);
        let old = ledger.snapshot(rt, true);
        let xml = format!(
            r#"<customUI><ribbon><tabs><tab id="t" label="Tab"><group id="g" label="Tools">{MENU}</group></tab></tabs></ribbon></customUI>"#
        );
        let model = RibbonModel::parse(&xml).unwrap();
        host.change(move |s| s.install_ribbon("Ribbon", model))
            .unwrap();
        frames(rt);
        assert_eq!(ledger.snapshot(rt, true).status, Status::Closed);
        assert!(!ledger.dismiss(rt, true, old.fence));
        click(rt, "outer");
        click(rt, "branchB");
        ledger.after_frame(rt, true);
        assert_ne!(ledger.snapshot(rt, true).fence.popup, old.fence.popup);
        assert_eq!(events.load(Ordering::Relaxed), 0);
        click(rt, "itemB");
        assert_eq!(events.load(Ordering::Relaxed), 1);
        assert_eq!(ledger.snapshot(rt, true).status, Status::Closed);
    });
}
/// Headless pinned Rune draws/hits with a modelled native region fence;
/// actual Win64 applied HRGN and genuine input are a separate owner fixture.
fn managed_checked_geometry(
    run:impl FnOnce(&mut rune::Runtime<WindowState>,&RuneHost,&mut PopupOverlay,Fence,u64)
) {
    use crate::ribbon::owner_menu::{Declaration,Profile};
    let _g=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let host=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_value(json!({"name":"Root","kind":"form","w":700,"h":400,"fmx_layout":true,
        "children":[{"name":"Ribbon","kind":"ribbon","x":0,"y":0,"w":700,"h":132}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    host.change(move|s|{
        s.replace_tree(tree);s.install_ribbon("Ribbon",RibbonModel::parse(r#"<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g"><menu id="root" label="Root"/></group></tab></tabs></ribbon></customUI>"#)?)
    }).unwrap();
    let m=host.run(|s|s.ribbon_model("Ribbon",false)).unwrap();
    host.menu_register("Ribbon".into(),m.generation,m.revision,vec![Declaration{id:"root".into(),provider:1,profile:Profile::PersistentChecked}]).unwrap();
    let scope=host.open_embedded_gui().unwrap();let client=scope.client();
    let id=client.owner_menu_gui_id().unwrap();client.owner_menu_native_scope(id,Some(true),None).unwrap();
    let snap=client.snapshot(None).unwrap().unwrap();
    let state=WindowState::from_snapshot(client,snap,None);
    let mut spec=rune::AppSpec::without_init("Checked geometry fixture",(700.,400.),view::view);spec.poll=Some(poll);
    let mut rt=spec.with_state(state).headless_runtime((700.,400.),rune::Env::new(true,1.));
    let mut geometry=PopupOverlay::new(19,1,(700,400),1.);
    geometry.set_enabled(&mut rt,true);
    fn draw(rt:&mut rune::Runtime<WindowState>,g:&mut PopupOverlay){
        for _ in 0..6 {
            rt.frame(0.016);
            if rt.core().last_frame_paint_passes()>0{
                g.after_drawn_and_managed(rt,true);
            }
        }
    }
    fn physical_click(rt:&mut rune::Runtime<WindowState>,g:&mut PopupOverlay,id:&str,tag:&mut u64){
        let suffix=id.as_bytes().iter().map(|b|format!("{b:02x}")).collect::<String>();
        let e=rt.elements().into_iter().find(|e|!e.exiting&&e.key.as_ref().is_some_and(|k|
            (k.contains("-command-")||k.contains("-entry-"))&&k.ends_with(&format!("-{suffix}")))).unwrap();
        let p=[e.visible[0]+e.visible[2]/2.,e.visible[1]+e.visible[3]/2.];
        let at=std::time::Instant::now();
        *tag+=1;crate::gui::ribbon::owner_menu::input(rt,*tag,2,p,1,1,false,false);
        {let _t=rune_host::input::time::scope(Some(at));let _o=rune_host::input::time::owner_scope(Some(*tag));rt.window_pointer_down(p[0],p[1]);}
        *tag+=1;crate::gui::ribbon::owner_menu::input(rt,*tag,3,p,1,1,true,false);
        {let _t=rune_host::input::time::scope(Some(at));let _o=rune_host::input::time::owner_scope(Some(*tag));rt.window_pointer_up(p[0],p[1]);}
        draw(rt,g);
    }
    fn take(h:&RuneHost,kind:&str)->u64{
        let o=h.menu_next().unwrap().unwrap();assert_eq!(o["kind"],kind,"{o}");let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());t
    }
    draw(&mut rt,&mut geometry);let mut tag=0;
    physical_click(&mut rt,&mut geometry,"root",&mut tag);
    let q=take(&host,"requested");
    host.menu_reply(q,r#"<menuContents sourceRevision="1"><toggleButton id="one" label="One"/><toggleButton id="two" label="Two"/></menuContents>"#.into(),vec![]).unwrap();host.menu_finish(q,true).unwrap();draw(&mut rt,&mut geometry);
    let q=take(&host,"opened");host.menu_finish(q,true).unwrap();draw(&mut rt,&mut geometry);
    physical_click(&mut rt,&mut geometry,"one",&mut tag);
    let prior=geometry.snapshot(&rt,true);
    assert_eq!(prior.status,Status::Presented);assert!(!prior.rects.is_empty());
    let q=take(&host,"action");
    host.menu_reply(q,r#"<checkedState sourceRevision="2"><item id="one" pressed="true"/><item id="two" pressed="false"/></checkedState>"#.into(),vec![]).unwrap();host.menu_finish(q,true).unwrap();
    // No draw or native region update after accepting this new selection.
    rt.update(|s,_|{s.refresh();});
    assert_eq!(geometry.snapshot(&rt,true).status,Status::Pending);
    assert_eq!(geometry.close_witness(&rt,true),Some(prior.fence));
    run(&mut rt,&host,&mut geometry,prior.fence,tag);
    drop(rt);drop(scope);
}

#[test]
fn checked_selection_ack_before_paint_whole_close_preserves_only_exact_source(){
    use crate::ribbon::owner_menu::actor::CloseReason;
    for mode in 0..3 {
        managed_checked_geometry(|rt,h,g,f,tag|{
            match mode {
                0=>assert!(g.checked_escape(rt,true,tag+1)),
                1=>assert!(g.dismiss_observed(rt,true,f,CloseReason::OutsideObserved)),
                2=>{
                    // Genuine ordering model: child focus loss before owner's
                    // separately observed deactivation, old actual mask retained.
                    g.capture_focus_retirement(rt,true,std::time::Instant::now());
                    let id=rt.state.client.owner_menu_gui_id().unwrap();
                    rt.state.client.owner_menu_native_scope(id,Some(false),None).unwrap();
                    g.focus_lost(rt);
                    assert!(g.dismiss_observed(rt,true,f,CloseReason::OwnerDeactivated));
                },
                _=>unreachable!()
            }
            let o=h.menu_next().unwrap().unwrap();
            assert_eq!(o["kind"],"closed");assert_eq!(o["source_revision"],2);assert_eq!(o["commit"],true);
            assert_eq!(o["reason"],["dismissed","outside_observed","owner_deactivated"][mode]);
            assert_eq!(o["checked_state"][0]["pressed"],true);
            let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());h.menu_finish(t,true).unwrap();
            assert!(h.menu_next().unwrap().is_none());
        });
    }
}

#[test]
fn checked_close_only_cannot_authorize_stale_viewport_or_unrelated_model_patch(){
    use crate::ribbon::owner_menu::actor::CloseReason;
    managed_checked_geometry(|rt,_h,g,f,tag|{
        g.resize((701,400),1.);
        let id=rt.state.client.owner_menu_gui_id().unwrap();
        rt.state.client.owner_menu_native_scope(id,None,Some(2)).unwrap();
        assert!(!g.checked_escape(rt,true,tag+1));
        assert!(!g.dismiss_observed(rt,true,f,CloseReason::OutsideObserved));
    });
    managed_checked_geometry(|rt,h,g,f,tag|{
        h.change_content(|s|s.patch_ribbon("Ribbon",r#"{"controls":[{"id":"root","label":"Changed root"}]}"#)).unwrap();
        assert!(!g.checked_escape(rt,true,tag+1));
        assert!(!g.dismiss_observed(rt,true,f,CloseReason::OutsideObserved));
        // A new actual render has a changed plan. The previously applied old
        // mask must not be promoted merely because token/path are unchanged.
        for _ in 0..6{
            rt.frame(0.016);
            if rt.core().last_frame_paint_passes()>0{
                g.after_frame(rt,true);let snap=g.snapshot(rt,true);
                let native=(snap.status==Status::Presented).then(||crate::host::NativeMenuFence{
                    session:snap.fence.session,binding:snap.fence.binding,viewport:snap.fence.viewport,frame:snap.fence.frame,popup:snap.fence.popup});
                crate::gui::ribbon::owner_menu::after_drawn(rt,native);
            }
        }
        let fresh=g.snapshot(rt,true);assert_eq!(fresh.status,Status::Presented);
        assert!(fresh.fence.frame>f.frame);
        assert!(!g.dismiss_observed(rt,true,f,CloseReason::OutsideObserved));
        assert!(g.dismiss_observed(rt,true,fresh.fence,CloseReason::OutsideObserved));
        let o=h.menu_next().unwrap().unwrap();assert_eq!(o["commit"],true);assert_eq!(o["source_revision"],2);
        let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());h.menu_finish(t,true).unwrap();
    });
}
#[test]
fn checked_native_close_accepts_actual_earlier_identical_plan_and_rectangles_only(){
    use crate::ribbon::owner_menu::actor::CloseReason;
    managed_checked_geometry(|rt,h,g,_old,_tag|{
        let draw=|rt:&mut rune::Runtime<WindowState>,g:&mut PopupOverlay|{
            rt.invalidate();rt.frame(0.016);assert!(rt.core().last_frame_paint_passes()>0);
            g.after_frame(rt,true);let snap=g.snapshot(rt,true);assert_eq!(snap.status,Status::Presented);
            crate::gui::ribbon::owner_menu::after_drawn(rt,Some(crate::host::NativeMenuFence{
                session:snap.fence.session,binding:snap.fence.binding,viewport:snap.fence.viewport,frame:snap.fence.frame,popup:snap.fence.popup}));
        };
        // First actual paint of selection acknowledgement establishes a new
        // plan floor. Another identical real active paint does not retire
        // the earlier native mask when every physical rectangle still agrees.
        for _ in 0..12{draw(rt,g);}
        let applied=g.snapshot(rt,true);
        draw(rt,g);let latest=g.snapshot(rt,true);
        assert!(latest.fence.frame>applied.fence.frame);assert_eq!(latest.rects,applied.rects);
        assert!(applied.fence.frame>=g.compatible_since_frame);
        assert!(g.dismiss_observed(rt,true,applied.fence,CloseReason::OutsideObserved));
        let o=h.menu_next().unwrap().unwrap();assert_eq!(o["commit"],true);
        let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());h.menu_finish(t,true).unwrap();
    });
}

#[test]
fn expired_actual_focus_ingress_never_mints_a_new_late_deactivation_candidate(){
    use crate::ribbon::owner_menu::actor::CloseReason;
    managed_checked_geometry(|rt,h,g,f,_|{
        let ingress=std::time::Instant::now()-RETIRED_FOCUS_TIMEOUT;
        g.capture_focus_retirement(rt,true,ingress);
        assert!(g.retired_focus.is_none());
        let id=rt.state.client.owner_menu_gui_id().unwrap();
        rt.state.client.owner_menu_native_scope_at(id,Some(false),None,ingress).unwrap();
        g.focus_lost(rt);
        assert!(!g.dismiss_observed(rt,true,f,CloseReason::OwnerDeactivated));
        let o=h.menu_next().unwrap().unwrap();assert_eq!(o["commit"],false);assert_eq!(o["reason"],"deactivated");
        let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());h.menu_finish(t,true).unwrap();
    });
}


#[test]
fn actual_managed_popup_shares_one_enumeration_only_within_the_same_drawn() {
    use crate::gui::ribbon::owner_menu::count_drawn_element_reads;
    use crate::ribbon::owner_menu::actor::CloseReason;
    managed_checked_geometry(|rt,h,g,old,_|{
        // The accepted source selection has not yet been drawn. No old full
        // element vector can be retained, even though the old close witness
        // is still legitimately available for close-only settlement.
        assert_eq!(g.snapshot(rt,true).status,Status::Pending);
        assert!(g.source_geometry(rt,true).is_none());
        let ((),reads)=count_drawn_element_reads(||g.after_frame(rt,false));
        assert_eq!(reads,0);
        assert_eq!(g.frame,old.frame);

        let mut next=||{
            rt.invalidate();rt.frame(0.016);
            assert!(rt.core().last_frame_paint_passes()>0);
            let (snap,reads)=count_drawn_element_reads(||g.after_drawn_and_managed(rt,true));
            assert_eq!(reads,1, "geometry and managed proof use one actual full element read");
            assert_eq!(snap.status,Status::Presented);
            assert!(!snap.rects.is_empty());
            assert_eq!(g.snapshot(rt,true),snap);
            snap
        };
        let first=next();
        assert!(first.fence.frame>old.frame);
        let later=next();
        assert!(later.fence.frame>first.fence.frame);
        assert_eq!(later.rects,first.rects);
        drop(next);
        // The exact later frame remains a real independently acknowledged
        // managed-menu close; no extra source offer/leaf or replay.
        assert!(g.dismiss_observed(rt,true,later.fence,CloseReason::OutsideObserved));
        let o=h.menu_next().unwrap().unwrap();
        assert_eq!(o["kind"],"closed");assert_eq!(o["source_revision"],2);
        assert_eq!(o["commit"],true);assert_eq!(o["checked_state"][0]["pressed"],true);
        let t=o["ticket"].as_u64().unwrap();assert!(h.menu_claim(t,true).unwrap());
        h.menu_finish(t,true).unwrap();assert!(h.menu_next().unwrap().is_none());
    });
}
