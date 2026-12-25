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

// Root-switch isolated actual actor regressions. Geometric/native inputs are
// exact synthetic presenter witnesses only; linked actual GUI still mandatory.
fn switch_fixture() -> Actor {
    let mut m=RibbonModel::parse(r#"<customUI><ribbon><tabs><tab id="tab"><group id="g"><menu id="root"/><menu id="other"/><menu id="plain"><button id="plainLeaf" onAction="do"/></menu><menu id="disabled" enabled="false"><button id="x"/></menu><button id="stable"/></group></tab><tab id="second"><group id="g2"><menu id="offTab"><button id="y"/></menu></group></tab></tabs></ribbon></customUI>"#).unwrap();
    m.generation=9;
    let mut a=Actor::new(ManagedDoc::new(m,vec![decl("root",10),decl("other",20)]).unwrap());
    a.attach(lease(1,1)).unwrap();refresh_root(&mut a);a
}
fn switched_old(a:&mut Actor,nested:bool)->(Proof,Vec<Request>){
    begin(a,"root",1);
    let (b,root)=if nested{accepted(a,"<menu id=\"inner\"/>",vec![decl("inner",30)])}
        else{accepted(a,"<button id=\"work\"/>",vec![])};
    logical(a,&b,&root);let frame=a.last_frame;
    let p=presented(a,&b,1,frame).unwrap();
    if nested{
        nav(a,&b,path(&["root","inner"])).unwrap();
        let (n,inner)=accepted(a,"<button id=\"innerLeaf\"/>",vec![]);
        logical(a,&n,&inner);let frame=a.last_frame;
        let p=presented(a,&n,1,frame).unwrap();(p,vec![inner,root])
    }else{(p,vec![root])}
}
fn fence(frame:u64,popup:u64)->SwitchFence{SwitchFence{session:10,binding:3,viewport:7,frame,popup}}
fn exact_source_patch(a:&mut Actor,d:&Delivery,wire:&str)->Result<(),Code>{
    let mut v:serde_json::Value=serde_json::from_str(wire).unwrap();
    let o=v.as_object_mut().unwrap();
    o.insert("generation".into(),serde_json::json!(a.doc.model.generation));
    o.insert("revision".into(),serde_json::json!(a.doc.model.revision));
    a.root_switch_source_patch(d,&v.to_string())
}
fn target_point(rect:[u32;4])->SwitchPoint{
    SwitchPoint{logical:[rect[0] as f32,rect[1] as f32],pixel:[rect[0],rect[1]]}
}
fn target(a:&Actor,id:&str,rect:[u32;4])->Result<SwitchTarget,Code>{
    SwitchTarget::capture(&a.doc,a.doc.model.controls[id].clone(),rect,ROOT_BASE,target_point(rect))
}
const ROOT_RECT:[u32;4]=[240,12,356,98];
const ROOT_BASE:[u32;4]=[0,0,500,100];
fn reserve(a:&mut Actor,p:&Proof,rs:&[Request],id:&str,t:std::time::Instant)->u64{
    let i=input(a);let to=target(a,id,ROOT_RECT).unwrap();
    a.reserve_root_switch(p,i,fence(10,5),to,rs,t,t).unwrap();
    i.serial
}
fn finish_old(a:&mut Actor,r:&Request,success:bool){
    assert!(a.begin_drain());let d=claim(a);closed(&d,r,true,CloseReason::Replaced);
    a.begin_root_switch_source_execution(&d).unwrap();
    a.finish(&d,success).unwrap();a.end_drain().unwrap();
}
fn resume(a:&mut Actor,serial:u64,id:&str,rect:[u32;4],f:SwitchFence,now:std::time::Instant)->Result<Branch,Code>{
    refresh_root(a);let dest=target(a,id,rect)?;
    a.resume_root_switch(serial,&dest,a.last_frame,f,now)
}
#[test]
fn root_switch_static_exact_prior_close_then_fresh_draw_and_no_fake_provider(){
    let now=std::time::Instant::now();let mut a=switch_fixture();let (p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",now);
    assert!(a.current().is_none()&&a.has_pending_effects());
    assert!(a.root_switch_legacy_blocked("plain")&&a.root_switch_legacy_blocked("plainLeaf"));
    assert_eq!(a.legacy_activate("plainLeaf",None),Err(STALE));
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),now),Err(STALE));
    assert!(a.root_switch.is_some());
    finish_old(&mut a,&rs[0],true);
    let stale=target(&a,"plain",ROOT_RECT).unwrap();
    // An alien serial has no authority; it cannot consume the earned permit.
    assert_eq!(a.resume_root_switch(serial+1,&stale,a.last_frame,fence(11,0),now),Err(STALE));
    assert!(a.root_switch.is_some());
    let to=resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),now).unwrap();
    assert_eq!(to.path,path(&["plain"]));assert_eq!(to.managed,vec![false]);
    assert_eq!(a.last_trigger,serial);assert!(!a.has_pending_effects());
    assert!(a.root_switch_legacy_blocked("plainLeaf"));
    assert_eq!(a.legacy_activate("plainLeaf",None),Err(STALE));
    assert_eq!(a.resume_root_switch(serial,&stale,a.last_frame,fence(12,0),now),Err(STALE));
    let frame=a.last_frame;let proof=presented(&mut a,&to,1,frame).unwrap();
    let leaf=a.doc.model.controls["plainLeaf"].clone();
    assert!(Arc::ptr_eq(&take_leaf(&mut a,&proof,&leaf).unwrap(),&leaf));
    assert!(!a.root_switch_legacy_blocked("plainLeaf"));assert!(a.current().is_none());
    assert!(a.legacy_activate("plainLeaf",None).is_ok());
    assert!(matches!(take_leaf(&mut a,&proof,&leaf),Err(STALE)));
}
#[test]
fn root_switch_managed_destination_nested_reverse_close_exact_order_then_one_request(){
    let now=std::time::Instant::now();let mut a=switch_fixture();let (p,rs)=switched_old(&mut a,true);
    let serial=reserve(&mut a,&p,&rs,"other",now);
    finish_old(&mut a,&rs[0],true);
    assert_eq!(resume(&mut a,serial,"other",ROOT_RECT,fence(11,0),now),Err(STALE));
    assert!(a.root_switch.is_some());finish_old(&mut a,&rs[1],true);
    let other=resume(&mut a,serial,"other",ROOT_RECT,fence(12,0),now).unwrap();
    assert_eq!(other.path,path(&["other"]));assert_eq!(other.managed,vec![true]);
    assert_eq!(a.render_rows(&other),Err(STALE));
    assert!(a.begin_drain());let d=claim(&mut a);assert_eq!(request(&d).branch,other);
    reply(&mut a,&d,"<button id=\"newLeaf\"/>",vec![]);a.finish(&d,true).unwrap();a.end_drain().unwrap();
    assert!(!a.has_pending_effects());assert!(a.root_switch.is_none());
}
#[test]
fn root_switch_invalid_attested_debt_is_atomic_and_input_spent(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let (p,rs)=switched_old(&mut a,true);
    let i=input(&a);let to=target(&a,"plain",ROOT_RECT).unwrap();
    assert_eq!(a.reserve_root_switch(&p,i,fence(10,5),to.clone(),&[rs[1].clone(),rs[0].clone()],t,t),Err(STALE));
    assert_eq!(a.current(),Some(&p.branch));assert_eq!(a.last_trigger,i.serial);
    assert!(!a.has_pending_effects()&&a.root_switch.is_none());
    assert_eq!(a.reserve_root_switch(&p,i,fence(10,5),to,&rs,t,t),Err(STALE));
}
#[test]
fn root_switch_refused_old_close_no_replay_but_remaining_reverse_close_durable(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,true);
    let serial=reserve(&mut a,&p,&rs,"plain",t);
    assert!(a.begin_drain());let refused=offer(&mut a);closed(&refused,&rs[0],true,CloseReason::Replaced);
    assert!(!a.claim_effect(&refused,false).unwrap());a.end_drain().unwrap();assert!(a.root_switch.is_none());
    finish_old(&mut a,&rs[1],true);
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(12,0),t),Err(STALE));assert!(a.current().is_none());
}
#[test]
fn root_switch_old_close_failure_or_expiry_never_drops_durable_close(){
    for fail in [true,false]{
        let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,true);
        let serial=reserve(&mut a,&p,&rs,"plain",t);
        let late=t+std::time::Duration::from_secs(5);
        if fail{finish_old(&mut a,&rs[0],false)}else{
            assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
            a.begin_root_switch_source_execution(&d).unwrap();
            assert!(a.root_switch_expire(late));a.finish(&d,true).unwrap();a.end_drain().unwrap();
        }
        assert!(a.root_switch.is_none());finish_old(&mut a,&rs[1],true);
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(12,0),late),Err(STALE));
    }
}
#[test]
fn root_switch_authorized_old_callback_unrelated_patch_keeps_exact_occurrence_and_fresh_revision(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);let before=a.doc.model.revision;
    let exact=a.doc.model.controls["plain"].clone();
    assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
    a.begin_root_switch_source_execution(&d).unwrap();
    exact_source_patch(&mut a,&d,r#"{"controls":[{"id":"stable","label":"Owner CloseUp acknowledged unrelated update"}]}"#).unwrap();
    assert!(a.root_switch.is_some());assert!(a.doc.model.revision>before);
    assert!(Arc::ptr_eq(&exact,&a.doc.model.controls["plain"]));
    a.finish(&d,true).unwrap();a.end_drain().unwrap();
    let b=resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t).unwrap();assert_eq!(b.model_revision,a.doc.model.revision);
}
#[test]
fn root_switch_external_mutation_or_authorized_target_aba_poison_continuation(){
    for which in 0..4{
        let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",t);
        if which==0{a.patch(r#"{"controls":[{"id":"stable","label":"alien update"}]}"#).unwrap();finish_old(&mut a,&rs[0],true);}
        else{
            assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
            a.begin_root_switch_source_execution(&d).unwrap();
            let change=match which {1=>r#"{"controls":[{"id":"plain","label":"changed"}]}"#,
                2=>r#"{"controls":[{"id":"g","label":"changed ancestor"}]}"#,
                _=>r#"{"controls":[{"id":"plain","enabled":false}]}"#};
            exact_source_patch(&mut a,&d,change).unwrap();assert!(a.root_switch.is_none());
            if which==1{a.patch(r#"{"controls":[{"id":"plain","label":""}]}"#).unwrap();}
            if which==3{a.patch(r#"{"controls":[{"id":"plain","enabled":true}]}"#).unwrap();}
            a.finish(&d,true).unwrap();a.end_drain().unwrap();
        }
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));assert!(a.current().is_none());
    }
}
#[test]
fn root_switch_new_native_boundary_focus_or_viewport_retires_only_inert_destination(){
    for which in 0..4{
        let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",t);
        let owner=a.owner().unwrap().clone();let mut alien=owner.clone();alien.epoch+=1;
        assert!(!a.root_switch_boundary(&alien,a.activation,1,serial+1));
        assert!(!a.root_switch_boundary(&owner,a.activation,1,serial));
        match which{0=>{assert!(a.root_switch_boundary(&owner,a.activation,1,serial+1));},
            1=>{a.eligibility(false).unwrap();a.eligibility(true).unwrap();},
            2=>{a.viewport(2).unwrap();},_=>{a.relayout(2).unwrap();}}
        assert!(a.root_switch.is_none());finish_old(&mut a,&rs[0],true);
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
    }
}
#[test]
fn root_switch_requires_fresh_same_rect_native_contraction_and_no_retry(){
    for which in 0..6{
        let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",t);finish_old(&mut a,&rs[0],true);
        let mut native=fence(11,0);let mut rect=ROOT_RECT;
        match which{0=>{native.frame=10;},1=>{native.popup=5;},2=>{native.binding=4;},
            3=>{native.viewport=8;},4=>{rect[0]+=1;},_=>{}}
        if which==5{let dest=target(&a,"plain",rect).unwrap();assert_eq!(a.resume_root_switch(serial,&dest,a.last_frame,native,t),Err(STALE));}
        else{assert_eq!(resume(&mut a,serial,"plain",rect,native,t),Err(STALE));}
        assert!(a.root_switch.is_none());assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(12,0),t),Err(STALE));
    }
}
#[test]
fn root_switch_target_only_direct_enabled_active_tab_and_exact_arc(){
    let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);let t=std::time::Instant::now();
    assert!(matches!(target(&a,"disabled",ROOT_RECT),Err(STALE)));
    assert!(matches!(target(&a,"offTab",ROOT_RECT),Err(STALE)));
    assert!(matches!(target(&a,"plainLeaf",ROOT_RECT),Err(STALE)));
    assert!(matches!(target(&a,"plain",[0,0,0,1]),Err(STALE)));
    let fake=Arc::new((*a.doc.model.controls["plain"]).clone());assert!(matches!(SwitchTarget::capture(&a.doc,fake,ROOT_RECT,ROOT_BASE,target_point(ROOT_RECT)),Err(STALE)));
    let i=input(&a);let same=target(&a,"root",ROOT_RECT).unwrap();
    assert_eq!(a.reserve_root_switch(&p,i,fence(10,5),same,&rs,t,t),Err(STALE));assert_eq!(a.current(),Some(&p.branch));
}
#[test]
fn root_switch_source_uncertainty_revokes_even_successful_cleanup_without_spending_alien(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);
    let mut alien=p.branch.clone();alien.gesture+=1;
    assert!(!a.revoke_root_switch(&alien));assert!(a.root_switch.is_some());
    assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
    // Cleanup may later successfully finish, but the source commit authority
    // was already revoked. No new root may be inferred from that success.
    a.begin_root_switch_source_execution(&d).unwrap();
    assert!(a.revoke_root_switch_request(&rs[0]));assert!(!a.revoke_root_switch(&p.branch));
    a.finish(&d,true).unwrap();a.end_drain().unwrap();
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
}
#[test]
fn root_switch_settlement_survives_cancel_expiry_and_blocks_new_root_until_terminal(){
    for expire in [false,true]{
        let now=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,true);
        let serial=reserve(&mut a,&p,&rs,"plain",now);let owner=a.owner().unwrap().clone();
        if expire{assert!(a.root_switch_expire(now+std::time::Duration::from_secs(5)));}
        else{assert!(a.root_switch_boundary(&owner,a.activation,1,serial+1));}
        assert!(a.root_switch.is_none()&&a.root_switch_settlement_pending());
        refresh_root(&mut a);let i=input(&a);let rev=a.doc.model.revision;
        assert_eq!(a.begin(&owner,i,rev,None,"other"),Err(STALE));
        assert!(a.current().is_none()&&a.last_trigger==i.serial);
        finish_old(&mut a,&rs[0],true);assert!(a.root_switch_settlement_pending());
        refresh_root(&mut a);let i=input(&a);assert_eq!(a.begin(&owner,i,rev,None,"plain"),Err(STALE));
        // Explicit no-sink terminal disposition is also a settled debt; it
        // does NOT grant the canceled same-gesture continuation.
        assert!(a.begin_drain());let d=offer(&mut a);closed(&d,&rs[1],true,CloseReason::Replaced);
        assert!(!a.claim_effect(&d,false).unwrap());a.end_drain().unwrap();
        assert!(!a.root_switch_settlement_pending()&&a.current().is_none());
        let fresh=begin(&mut a,"other",i.serial+1);assert_eq!(fresh.path,path(&["other"]));
    }
}
#[test]
fn root_switch_mere_claim_is_not_executing_source_mutation_authority(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);
    assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
    a.patch(r#"{"controls":[{"id":"stable","label":"not proven executing"}]}"#).unwrap();
    assert!(a.root_switch.is_none()&&a.root_switch_settlement_pending());
    a.finish(&d,true).unwrap();a.end_drain().unwrap();assert!(!a.root_switch_settlement_pending());
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
}
#[test]
fn root_switch_invalid_direct_legacy_id_not_a_meaningful_boundary(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);
    assert!(a.legacy_activate("nonexistent",None).is_err());assert!(a.root_switch.is_some());
    assert!(a.legacy_activate("stable",Some(123)).is_err());assert!(a.root_switch.is_some());
    finish_old(&mut a,&rs[0],true);
    assert!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t).is_ok());
}
#[test]
fn root_switch_ordinary_reentrant_patch_retires_even_during_begun_source_execution(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);assert!(a.begin_drain());let d=claim(&mut a);
    a.begin_root_switch_source_execution(&d).unwrap();
    a.patch(r#"{"controls":[{"id":"stable","label":"ordinary reentered app pump"}]}"#).unwrap();
    assert!(a.root_switch.is_none()&&a.root_switch_settlement_pending());
    // Exact authoritative old source reply still publishes even though the
    // destination was canceled. No replay and no silent rollback.
    exact_source_patch(&mut a,&d,r#"{"controls":[{"id":"stable","label":"exact source readback"}]}"#).unwrap();
    assert_eq!(a.doc.model.controls["stable"].label,"exact source readback");
    a.finish(&d,true).unwrap();a.end_drain().unwrap();
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
}
#[test]
fn root_switch_explicit_source_patch_one_attempt_alien_no_spend_and_failure_cancels(){
    for invalid in [false,true]{
        let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",t);assert!(a.begin_drain());let d=claim(&mut a);
        let mut alien=d.clone();alien.receiver+=1;
        assert_eq!(a.begin_root_switch_source_execution(&alien),Err(STALE));a.begin_root_switch_source_execution(&d).unwrap();
        assert_eq!(a.root_switch_source_patch(&alien,"{}"),Err(STALE));assert!(a.root_switch.is_some());
        if invalid{assert!(a.root_switch_source_patch(&d,"bad JSON").is_err());}
        else{exact_source_patch(&mut a,&d,r#"{"controls":[{"id":"stable","label":"exact"}]}"#).unwrap();assert!(a.root_switch.is_some());}
        assert_eq!(a.root_switch_source_patch(&d,r#"{"controls":[{"id":"stable","label":"duplicate"}]}"#),Err(STALE));
        assert!(a.root_switch.is_none()&&a.root_switch_settlement_pending());
        a.finish(&d,true).unwrap();a.end_drain().unwrap();
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
    }
}
#[test]
fn root_switch_success_finish_without_begun_execution_settles_debt_but_never_opens(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",t);assert!(a.begin_drain());let d=claim(&mut a);
    a.finish(&d,true).unwrap();a.end_drain().unwrap();
    assert!(!a.root_switch_settlement_pending()&&a.root_switch.is_none());
    assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),t),Err(STALE));
    let fresh=begin(&mut a,"other",serial+1);assert_eq!(fresh.path,path(&["other"]));
}
#[test]
fn root_switch_canceled_target_does_not_allow_competing_static_menu_legacy_leaf_before_settlement(){
    let t=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"other",t);
    let owner=a.owner().unwrap().clone();assert!(a.root_switch_boundary(&owner,a.activation,1,serial+1));
    assert!(a.root_switch.is_none()&&a.root_switch_settlement_pending());
    assert!(a.root_switch_legacy_blocked("plain")&&a.root_switch_legacy_blocked("plainLeaf"));
    assert_eq!(a.legacy_activate("plainLeaf",None),Err(STALE));
    assert!(!a.root_switch_legacy_blocked("stable"));assert!(a.legacy_activate("stable",None).is_ok());
    assert!(a.root_switch_settlement_pending());finish_old(&mut a,&rs[0],true);
    assert!(!a.root_switch_legacy_blocked("plainLeaf"));assert!(a.legacy_activate("plainLeaf",None).is_ok());
}

#[test]
fn root_switch_fresh_hit_different_point_same_exact_row_and_rect_cannot_resume(){
    let now=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",now);finish_old(&mut a,&rs[0],true);
    refresh_root(&mut a);
    let actual=SwitchTarget::capture(&a.doc,a.doc.model.controls["plain"].clone(),ROOT_RECT,ROOT_BASE,
        SwitchPoint{logical:[241.,13.],pixel:[241,13]}).unwrap();
    assert_eq!(a.resume_root_switch(serial,&actual,a.last_frame,fence(11,0),now),Err(STALE));
    assert!(a.current().is_none()&&a.root_switch_view().is_none());
}


#[test]
fn root_switch_exact_duplicate_or_out_of_order_source_protocol_never_reopens(){
    let now=std::time::Instant::now();
    for mode in 0..3{
        let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",now);
        assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
        if mode==0{
            a.begin_root_switch_source_execution(&d).unwrap();
            assert_eq!(a.begin_root_switch_source_execution(&d),Err(STALE));
        }else{
            if mode==1{assert_eq!(a.root_switch_bad_source_patch(&d),Err(INVALID_SCHEMA));}
            else{assert_eq!(a.root_switch_source_patch(&d,r#"{"controls":[{"id":"stable","label":"before begin"}]}"#),Err(STALE));}
            assert_eq!(a.begin_root_switch_source_execution(&d),Err(STALE));
        }
        assert!(a.root_switch_view().is_none()&&a.root_switch_settlement_pending());
        a.finish(&d,true).unwrap();a.end_drain().unwrap();
        assert!(!a.root_switch_settlement_pending());
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),now),Err(STALE));
        assert!(a.current().is_none());
    }
}


#[test]
fn root_switch_fresh_base_extent_change_cannot_resume_same_root_geometry(){
    let now=std::time::Instant::now();let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
    let serial=reserve(&mut a,&p,&rs,"plain",now);finish_old(&mut a,&rs[0],true);refresh_root(&mut a);
    let actual=SwitchTarget::capture(&a.doc,a.doc.model.controls["plain"].clone(),ROOT_RECT,[0,0,501,100],target_point(ROOT_RECT)).unwrap();
    assert_eq!(a.resume_root_switch(serial,&actual,a.last_frame,fence(11,0),now),Err(STALE));
    assert!(a.current().is_none());
}

#[test]
fn root_switch_source_patch_requires_exact_current_generation_revision_once(){
    let now=std::time::Instant::now();
    for mode in 0..3{
        let mut a=switch_fixture();let(p,rs)=switched_old(&mut a,false);
        let serial=reserve(&mut a,&p,&rs,"plain",now);
        assert!(a.begin_drain());let d=claim(&mut a);closed(&d,&rs[0],true,CloseReason::Replaced);
        a.begin_root_switch_source_execution(&d).unwrap();let rev=a.doc.model.revision;
        let g=a.doc.model.generation;
        let wrong=match mode{
            0=>r#"{"controls":[{"id":"stable","label":"missing version"}]}"#.to_owned(),
            1=>format!(r#"{{"generation":{},"revision":{},"controls":[{{"id":"stable","label":"stale generation"}}]}}"#,g+1,rev),
            _=>format!(r#"{{"generation":{},"revision":{},"controls":[{{"id":"stable","label":"stale revision"}}]}}"#,g,rev+1)
        };
        assert_eq!(a.root_switch_source_patch(&d,&wrong),Err(STALE));
        assert_eq!(a.doc.model.revision,rev);
        assert!(!a.root_switch_view().is_some());
        assert_eq!(exact_source_patch(&mut a,&d,r#"{"controls":[{"id":"stable","label":"no retry"}]}"#),Err(STALE));
        a.finish(&d,true).unwrap();a.end_drain().unwrap();
        assert_eq!(resume(&mut a,serial,"plain",ROOT_RECT,fence(11,0),now),Err(STALE));
    }
}
