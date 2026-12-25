// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn path(ids: &[&str]) -> Vec<String> {
    ids.iter().map(|s| (*s).into()).collect()
}
fn decl(id: &str, provider: u64) -> Declaration {
    Declaration {
        id: id.into(),
        provider,
        profile: crate::ribbon::owner_menu::Profile::Regular,
    }
}
fn lease(gui: u64, receiver: u64) -> Lease {
    Lease {
        owner: Owner {
            epoch: 5,
            gui_scope: gui,
            mount: "Ribbon".into(),
            generation: 9,
        },
        receiver,
        viewport: 1,
    }
}
fn fixture() -> Actor {
    let mut m=RibbonModel::parse(r#"<customUI><ribbon><tabs><tab id="tab"><group id="g"><menu id="static"><menu id="nested"/></menu><menu id="root"/><menu id="other"/><button id="stable"/></group></tab><tab id="second"><group id="g2"/></tab></tabs></ribbon></customUI>"#).unwrap();
    m.generation = 9;
    let mut a = Actor::new(
        ManagedDoc::new(
            m,
            vec![decl("root", 10), decl("other", 20), decl("nested", 30)],
        )
        .unwrap(),
    );
    a.attach(lease(1, 1)).unwrap();
    refresh_root(&mut a);
    a
}
fn trigger(viewport: u64, frame: u64, serial: u64) -> Trigger {
    Trigger {
        viewport,
        activation: 1,
        frame,
        serial,
    }
}
fn refresh_root(a: &mut Actor) {
    let owner = a.owner().unwrap().clone();
    let v = a.lease.as_ref().unwrap().viewport;
    a.root_presented(
        &owner,
        v,
        a.activation,
        a.doc.model.revision,
        a.last_frame + 1,
    )
    .unwrap();
}
fn input(a: &Actor) -> Trigger {
    Trigger {
        viewport: a.lease.as_ref().unwrap().viewport,
        activation: a.activation,
        frame: a.anchor_frame.map_or(a.last_frame, |p| p.0),
        serial: a.last_trigger + 1,
    }
}
fn begin(a: &mut Actor, id: &str, serial: u64) -> Branch {
    if a.anchor_frame.is_none_or(|p| p.1 != a.doc.model.revision) {
        refresh_root(a);
    }
    let owner = a.owner().unwrap().clone();
    let old = a.current().cloned();
    let mut i = input(a);
    i.serial = i.serial.max(serial);
    a.begin(&owner, i, a.doc.model.revision, old.as_ref(), id)
        .unwrap()
}
fn presented(a: &mut Actor, b: &Branch, v: u64, f: u64) -> Result<Proof, Code> {
    a.presented(b, v, a.activation, f + 1)
}
fn nav(a: &mut Actor, b: &Branch, path: Vec<String>) -> Result<Branch, Code> {
    let i = input(a);
    let p = a.proof.clone();
    a.navigate(b, i, p.as_ref(), path)
}
fn take_leaf(
    a: &mut Actor,
    p: &Proof,
    row: &Arc<RibbonControl>,
) -> Result<Arc<RibbonControl>, Code> {
    let i = input(a);
    a.claim_leaf(p, i, row)
}
fn offer(a: &mut Actor) -> Delivery {
    let receiver = a.lease.as_ref().unwrap().receiver;
    a.offer_effect(receiver).unwrap().expect("missing delivery")
}
fn claim(a: &mut Actor) -> Delivery {
    let o = offer(a);
    assert!(a.claim_effect(&o, true).unwrap());
    o
}
fn request(d: &Delivery) -> Request {
    match &d.effect {
        Lifecycle::Requested(r) => r.clone(),
        e => panic!("not requested: {e:?}"),
    }
}
fn reply(a: &mut Actor, d: &Delivery, body: &str, nested: Vec<Declaration>) {
    a.reply(d, &format!("<menuContents>{body}</menuContents>"), nested)
        .unwrap();
}
fn closed(d: &Delivery, expected: &Request, opened: bool, reason: CloseReason) {
    assert_eq!(
        &d.effect,
        &Lifecycle::Closed {
            request: expected.clone(),
            was_opened: opened,
            reason
        }
    );
}
fn accepted(a: &mut Actor, body: &str, nested: Vec<Declaration>) -> (Branch, Request) {
    assert!(a.begin_drain());
    let d = claim(a);
    let r = request(&d);
    reply(a, &d, body, nested);
    a.finish(&d, true).unwrap();
    a.end_drain().unwrap();
    (a.current().unwrap().clone(), r)
}
fn logical(a: &mut Actor, b: &Branch, r: &Request) {
    a.logical_opened(b, r).unwrap();
    assert!(a.begin_drain());
    let d = claim(a);
    assert_eq!(
        d.effect,
        Lifecycle::Opened {
            request: r.clone(),
            revision: b.model_revision
        }
    );
    a.finish(&d, true).unwrap();
    a.end_drain().unwrap();
}

#[test]
fn managed_actor_pending_and_accepted_render_no_rows_until_logical_open_and_actual_proof() {
    let mut a = fixture();
    let initial = begin(&mut a, "root", 1);
    assert_eq!(a.render_rows(&initial), Err(STALE));
    assert_eq!(presented(&mut a, &initial, 1, 1), Err(STALE));
    assert!(a.begin_drain());
    let d = claim(&mut a);
    let r = request(&d);
    assert!(!a.begin_drain());
    reply(&mut a, &d, "<button id=\"work\"/>", vec![]);
    assert_eq!(a.doc.model.revision, initial.model_revision);
    assert!(!a.doc.model.controls.contains_key("work"));
    assert_eq!(a.reply(&d, "<menuContents/>", vec![]), Err(STALE));
    a.finish(&d, true).unwrap();
    a.end_drain().unwrap();
    let b = a.current().unwrap().clone();
    assert_eq!(b.model_revision, initial.model_revision + 1);
    let row = a.doc.model.controls["work"].clone();
    assert_eq!(a.render_rows(&b), Err(STALE));
    assert_eq!(presented(&mut a, &b, 1, 1), Err(STALE));
    assert_eq!(a.legacy_activate("work", None), Err(STALE));
    assert_eq!(a.legacy_activate("root", None), Err(STALE));
    logical(&mut a, &b, &r);
    assert_eq!(a.render_rows(&b).unwrap(), path(&["work"]));
    let p = presented(&mut a, &b, 1, 1).unwrap();
    assert_eq!(a.legacy_activate("work", None), Err(STALE));
    let spoof = Arc::new((*row).clone());
    assert!(matches!(take_leaf(&mut a, &p, &spoof), Err(STALE)));
    assert!(Arc::ptr_eq(&take_leaf(&mut a, &p, &row).unwrap(), &row));
    assert!(a.current().is_none());
    assert!(matches!(take_leaf(&mut a, &p, &row), Err(STALE)));
    assert_eq!(a.legacy_activate("work", None), Err(STALE));
    assert!(a.begin_drain());
    let c = claim(&mut a);
    closed(&c, &r, true, CloseReason::Dismissed);
    a.finish(&c, true).unwrap();
    assert!(a.offer_effect(1).unwrap().is_none());
    a.end_drain().unwrap();
    assert!(a.legacy_activate("stable", None).is_ok());
}

#[test]
fn managed_actor_empty_reply_never_exposes_cached_rows_or_same_rev_replay() {
    let mut a = fixture();
    begin(&mut a, "root", 1);
    let (b, r) = accepted(&mut a, "<button id=\"cached\"/>", vec![]);
    logical(&mut a, &b, &r);
    let p = presented(&mut a, &b, 1, 1).unwrap();
    let row = a.doc.model.controls["cached"].clone();
    a.dismiss_owner(&b, CloseReason::Dismissed).unwrap();
    assert!(a.begin_drain());
    let d = claim(&mut a);
    closed(&d, &r, true, CloseReason::Dismissed);
    a.finish(&d, true).unwrap();
    a.end_drain().unwrap();
    let next = begin(&mut a, "root", 2);
    assert_eq!(a.render_rows(&next), Err(STALE));
    assert!(a.doc.model.can_activate("cached"));
    assert_eq!(a.legacy_activate("cached", None), Err(STALE));
    assert!(a.begin_drain());
    let d = claim(&mut a);
    let rr = request(&d);
    reply(&mut a, &d, "", vec![]);
    a.finish(&d, true).unwrap();
    let c = claim(&mut a);
    closed(&c, &rr, false, CloseReason::Rejected);
    a.finish(&c, true).unwrap();
    a.end_drain().unwrap();
    assert_eq!(a.doc.model.revision, b.model_revision);
    assert!(a.current().is_none());
    assert!(Arc::ptr_eq(&row, &a.doc.model.controls["cached"]));
    assert!(matches!(take_leaf(&mut a, &p, &row), Err(STALE)));
    assert_eq!(a.legacy_activate("cached", None), Err(STALE));
    let owner = a.owner().unwrap().clone();
    let rev = a.doc.model.revision;
    assert_eq!(
        a.begin(&owner, trigger(1, 1, 2), rev, None, "root"),
        Err(STALE)
    );
    let i = input(&a);
    assert!(a.begin(&owner, i, rev, None, "root").is_ok());
}

#[test]
fn managed_actor_reentrant_offer_replacement_claims_only_current_provider() {
    let mut a = fixture();
    begin(&mut a, "root", 1);
    assert!(a.begin_drain());
    let obsolete = offer(&mut a);
    let replacement = begin(&mut a, "other", 2);
    assert!(!a.claim_effect(&obsolete, true).unwrap());
    let current = claim(&mut a);
    assert_eq!(request(&current).branch, replacement);
    let r = request(&current);
    reply(&mut a, &current, "<button id=\"candidate\"/>", vec![]);
    let third = begin(&mut a, "root", 3);
    assert!(!a.begin_drain());
    a.finish(&current, true).unwrap();
    assert!(!a.doc.model.controls.contains_key("candidate"));
    let close = claim(&mut a);
    closed(&close, &r, false, CloseReason::Replaced);
    // A source CloseUp can reenter and replace the queued next request; never
    // deliver the now-retired root Requested after it opens another menu.
    let fourth = begin(&mut a, "other", 4);
    assert_ne!(third.gesture, fourth.gesture);
    a.finish(&close, true).unwrap();
    let new = claim(&mut a);
    assert_eq!(request(&new).branch, fourth);
    a.finish(&new, false).unwrap();
    let final_close = claim(&mut a);
    closed(&final_close, &request(&new), false, CloseReason::Rejected);
    a.finish(&final_close, true).unwrap();
    assert!(a.offer_effect(1).unwrap().is_none());
    a.end_drain().unwrap();
    assert!(a.current().is_none());
}

#[test]
fn managed_actor_no_sink_invalid_reply_exception_and_no_reply_fail_closed() {
    let mut a = fixture();
    begin(&mut a, "root", 1);
    assert!(a.begin_drain());
    let d = offer(&mut a);
    assert!(!a.claim_effect(&d, false).unwrap());
    assert!(a.current().is_none());
    assert!(a.offer_effect(1).unwrap().is_none());
    a.end_drain().unwrap(); // no paired Close for undelivered provider
    for (serial, case) in [(2, 0), (3, 1), (4, 2)] {
        begin(&mut a, "root", serial);
        let rev = a.doc.model.revision;
        assert!(a.begin_drain());
        let d = claim(&mut a);
        let r = request(&d);
        match case {
            0 => {
                assert_eq!(a.reply(&d, "<not-menu/>", vec![]), Err(INVALID_SCHEMA));
                assert_eq!(
                    a.reply(
                        &d,
                        "<menuContents><button id=\"never\"/></menuContents>",
                        vec![]
                    ),
                    Err(STALE)
                );
            }
            1 => reply(&mut a, &d, "<button id=\"never\"/>", vec![]),
            _ => {}
        }
        a.finish(&d, case != 1).unwrap();
        let close = claim(&mut a);
        closed(&close, &r, false, CloseReason::Rejected);
        a.finish(&close, true).unwrap();
        assert!(a.offer_effect(1).unwrap().is_none());
        a.end_drain().unwrap();
        assert_eq!(a.doc.model.revision, rev);
        assert!(!a.doc.model.controls.contains_key("never"));
    }
}

#[test]
fn managed_actor_source_scope_hide_show_and_unrelated_revision_retire_pending() {
    for changes in [false, true] {
        let mut a = fixture();
        begin(&mut a, "root", 1);
        assert!(a.begin_drain());
        let d = claim(&mut a);
        let r = request(&d);
        reply(&mut a, &d, "<button id=\"never\"/>", vec![]);
        if changes {
            a.patch(r#"{"controls":[{"id":"stable","label":"Changed"}]}"#)
                .unwrap();
        } else {
            a.eligibility(false).unwrap();
            a.eligibility(true).unwrap();
        }
        assert!(a.current().is_none());
        assert_eq!(a.reply(&d, "<menuContents/>", vec![]), Err(STALE));
        a.finish(&d, true).unwrap();
        let c = claim(&mut a);
        closed(
            &c,
            &r,
            false,
            if changes {
                CloseReason::Invalidated
            } else {
                CloseReason::Deactivated
            },
        );
        a.finish(&c, true).unwrap();
        a.end_drain().unwrap();
        assert!(!a.doc.model.controls.contains_key("never"));
        assert!(begin(&mut a, "root", 2).gesture > r.branch.gesture);
    }
}

#[test]
fn managed_actor_nested_one_edge_and_ancestor_presentation_required() {
    let mut a = fixture();
    let owner = a.owner().unwrap().clone();
    let rev = a.doc.model.revision;
    assert_eq!(
        a.begin(&owner, trigger(1, 1, 1), rev, None, "nested"),
        Err(STALE)
    );
    let root = begin(&mut a, "static", 2);
    assert_eq!(nav(&mut a, &root, path(&["static", "nested"])), Err(STALE));
    presented(&mut a, &root, 1, 1).unwrap();
    let n = nav(&mut a, &root, path(&["static", "nested"])).unwrap();
    assert_eq!(a.render_rows(&n), Err(STALE));
    let (b, r) = accepted(&mut a, "<menu id=\"child\"/>", vec![decl("child", 31)]);
    assert_eq!(
        nav(&mut a, &b, path(&["static", "nested", "child"])),
        Err(STALE)
    );
    logical(&mut a, &b, &r);
    presented(&mut a, &b, 1, 2).unwrap();
    assert_eq!(nav(&mut a, &root, path(&["static", "nested"])), Err(STALE));
    let child = nav(&mut a, &b, path(&["static", "nested", "child"])).unwrap();
    let (cb, cr) = accepted(&mut a, "<button id=\"leaf\"/>", vec![]);
    logical(&mut a, &cb, &cr);
    let proof = presented(&mut a, &cb, 1, 3).unwrap();
    let leaf = a.doc.model.controls["leaf"].clone();
    assert_eq!(a.legacy_activate("leaf", None), Err(STALE));
    let back = nav(&mut a, &cb, path(&["static", "nested"])).unwrap();
    assert_ne!(back.serial, child.serial);
    assert_eq!(a.render_rows(&back).unwrap(), path(&["child"]));
    assert!(matches!(take_leaf(&mut a, &proof, &leaf), Err(STALE)));
    assert!(a.begin_drain());
    let c = claim(&mut a);
    closed(&c, &cr, true, CloseReason::BranchChanged);
    a.finish(&c, true).unwrap();
    a.end_drain().unwrap();
    a.dismiss_owner(&back, CloseReason::Dismissed).unwrap();
    assert!(a.begin_drain());
    let c = claim(&mut a);
    closed(&c, &r, true, CloseReason::Dismissed);
    a.finish(&c, true).unwrap();
    a.end_drain().unwrap();
}

#[test]
fn managed_actor_stale_receiver_and_detach_during_callback_no_rebind_until_return() {
    let mut a = fixture();
    begin(&mut a, "root", 1);
    assert!(a.begin_drain());
    assert_eq!(a.offer_effect(99), Err(STALE));
    let d = offer(&mut a);
    let mut forged = d.clone();
    forged.receiver = 99;
    assert_eq!(a.claim_effect(&forged, true), Err(STALE));
    assert!(a.claim_effect(&d, true).unwrap());
    reply(&mut a, &d, "<button id=\"never\"/>", vec![]);
    a.detach();
    assert_eq!(a.attach(lease(2, 2)), Err(STALE));
    assert!(!a.begin_drain());
    assert_eq!(a.reply(&d, "<menuContents/>", vec![]), Err(STALE));
    a.finish(&d, true).unwrap();
    assert_eq!(a.attach(lease(1, 2)), Err(STALE));
    a.attach(lease(2, 2)).unwrap();
    assert!(a.begin_drain());
    assert!(a.offer_effect(2).unwrap().is_none());
    a.end_drain().unwrap();
    assert!(!a.doc.model.controls.contains_key("never"));
    let b = begin(&mut a, "root", 1);
    assert!(b.gesture > request(&d).branch.gesture);
    assert_eq!(a.finish(&d, true), Err(STALE));
}

#[test]
fn managed_actor_viewport_and_new_frame_retire_stale_hit_without_action() {
    let mut a = fixture();
    begin(&mut a, "root", 1);
    let (b, r) = accepted(&mut a, "<button id=\"leaf\"/>", vec![]);
    logical(&mut a, &b, &r);
    let p1 = presented(&mut a, &b, 1, 10).unwrap();
    let p2 = presented(&mut a, &b, 1, 11).unwrap();
    let row = a.doc.model.controls["leaf"].clone();
    assert!(matches!(take_leaf(&mut a, &p1, &row), Err(STALE)));
    assert_eq!(presented(&mut a, &b, 1, 10), Err(STALE));
    assert_eq!(presented(&mut a, &b, 2, 12), Err(STALE));
    a.viewport(2).unwrap();
    assert!(matches!(take_leaf(&mut a, &p2, &row), Err(STALE)));
    assert!(a.current().is_none());
    let owner = a.owner().unwrap().clone();
    let rev = a.doc.model.revision;
    assert_eq!(
        a.begin(&owner, trigger(1, 11, 2), rev, None, "root"),
        Err(STALE)
    );
    assert_eq!(
        a.begin(&owner, trigger(2, 11, 2), rev, None, "root"),
        Err(STALE)
    );
    refresh_root(&mut a);
    let i = input(&a);
    assert!(a.begin(&owner, i, rev, None, "root").is_ok());
}

#[test]
fn managed_actor_away_back_rejects_unused_delayed_input_and_late_draw() {
    let mut a = fixture();
    let owner = a.owner().unwrap().clone();
    let rev = a.doc.model.revision;
    let old = input(&a); // captured but never delivered before native deactivation
    a.eligibility(false).unwrap();
    a.eligibility(true).unwrap();
    assert_eq!(a.begin(&owner, old, rev, None, "root"), Err(STALE));
    assert_eq!(
        a.root_presented(&owner, 1, old.activation, rev, old.frame + 1),
        Err(STALE)
    );
    let no_draw = input(&a);
    assert_eq!(a.begin(&owner, no_draw, rev, None, "root"), Err(STALE));
    refresh_root(&mut a);
    assert_eq!(a.begin(&owner, old, rev, None, "root"), Err(STALE));
    let fresh = input(&a);
    assert!(a.begin(&owner, fresh, rev, None, "root").is_ok());
    a.eligibility(false).unwrap();
    a.eligibility(true).unwrap();
    a.activation = u64::MAX;
    assert_eq!(a.eligibility(false), Err(OUT_OF_RANGE));
    assert!(a.lease.is_none());
    assert!(a.current().is_none());
}
#[test]
fn managed_actor_same_branch_new_frame_refuses_stale_navigation_and_ui_close() {
    let mut a = fixture();
    let b = begin(&mut a, "static", 1);
    let p1 = presented(&mut a, &b, 1, 1).unwrap();
    let old = input(&a);
    let p2 = presented(&mut a, &b, 1, 2).unwrap();
    assert_eq!(
        a.navigate(&b, old, Some(&p1), path(&["static", "nested"])),
        Err(STALE)
    );
    let i = input(&a);
    assert_eq!(
        a.navigate(&b, i, Some(&p1), path(&["static", "nested"])),
        Err(STALE)
    );
    let i = input(&a);
    let child = a
        .navigate(&b, i, Some(&p2), path(&["static", "nested"]))
        .unwrap();
    let i = input(&a);
    assert_eq!(a.dismiss_ui(&b, i), Err(STALE)); // exact old branch, even new input
    let i = input(&a);
    let back = a.navigate(&child, i, None, path(&["static"])).unwrap();
    assert_ne!(back.serial, b.serial);
    let p3 = presented(&mut a, &back, 1, 3).unwrap();
    let i = input(&a);
    assert_eq!(
        a.navigate(&b, i, Some(&p3), path(&["static", "nested"])),
        Err(STALE)
    );
    let old = input(&a);
    presented(&mut a, &back, 1, 4).unwrap();
    assert_eq!(a.dismiss_ui(&back, old), Err(STALE));
    // An explicit owner-global cancellation is intentionally whole-gesture.
    assert!(a.dismiss_owner(&b, CloseReason::Dismissed).unwrap());
    assert!(a.current().is_none());
}
#[test]
fn managed_actor_stale_model_frame_cannot_mint_root_trigger_even_new_revision() {
    let mut a = fixture();
    let owner = a.owner().unwrap().clone();
    let prior = a.doc.model.revision;
    a.patch(r#"{"controls":[{"id":"stable","label":"new"}]}"#)
        .unwrap();
    let rev = a.doc.model.revision;
    assert_eq!(
        a.root_presented(&owner, 1, a.activation, prior, 2),
        Err(STALE)
    );
    let i = input(&a);
    assert_eq!(a.begin(&owner, i, rev, None, "root"), Err(STALE));
    refresh_root(&mut a);
    let i = input(&a);
    assert!(a.begin(&owner, i, rev, None, "root").is_ok());
}
