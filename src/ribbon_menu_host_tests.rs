// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Worker-side lifecycle/expiry tests. NativeMenuFence values here are synthetic
//! protocol observations; actual Win64 rendering/region tests are separate.
use super::*;
fn fixture() -> OwnerMenuHost {
    let mut m=RibbonModel::parse(r#"<customUI><ribbon><tabs><tab id="tab"><group id="g"><menu id="root"/><menu id="other"/></group></tab></tabs></ribbon></customUI>"#).unwrap();
    m.generation = 9;
    let mut h = OwnerMenuHost::new(
        "Ribbon".into(),
        ManagedDoc::new(
            m,
            vec![
                Declaration {
                    id: "root".into(),
                    provider: 1,
            profile: crate::ribbon::owner_menu::Profile::Regular,
                },
                Declaration {
                    id: "other".into(),
                    provider: 2,
            profile: crate::ribbon::owner_menu::Profile::Regular,
                },
            ],
        )
        .unwrap(),
    );
    h.attach(
        5,
        &MenuGuiScope {
            id: 1,
            thread: std::thread::current().id(),
            embedded: true,
            native_eligible: true,
            viewport: 1,
        },
    )
    .unwrap();
    h
}
fn begin(h: &mut OwnerMenuHost, serial: u64, frame: u64, now: Instant) {
    let (l, activation, _) = h.actor.scope().unwrap();
    let owner = l.owner;
    let rev = h.actor.doc.model.revision;
    h.actor
        .root_presented(&owner, l.viewport, activation, rev, frame)
        .unwrap();
    h.actor
        .begin(
            &owner,
            Trigger {
                activation,
                viewport: l.viewport,
                frame,
                serial,
            },
            rev,
            h.actor.current().cloned().as_ref(),
            "root",
        )
        .unwrap();
    h.track_pending(now);
}
fn t(o: &Value) -> u64 {
    o["ticket"].as_u64().unwrap()
}
fn requested(h: &mut OwnerMenuHost, now: Instant) -> u64 {
    let o = h.next(1, now).unwrap().unwrap();
    assert_eq!(o["kind"], "requested");
    assert!(h.claim(t(&o), true, now).unwrap());
    t(&o)
}
fn reply(h: &mut OwnerMenuHost, t: u64) {
    h.reply(
        t,
        r#"<menuContents><button id="leaf"/></menuContents>"#,
        vec![],
    )
    .unwrap();
    h.finish(t, true).unwrap();
}
fn fence(v: u64, f: u64, p: u64) -> Option<NativeMenuFence> {
    Some(NativeMenuFence {
        session: 1,
        binding: 1,
        viewport: v,
        frame: f,
        popup: p,
    })
}
fn draw(h: &mut OwnerMenuHost, frame: u64, native: Option<NativeMenuFence>) {
    let (l, a, _) = h.actor.scope().unwrap();
    h.actual_presented(
        &h.actor.current().cloned().unwrap(),
        l.viewport,
        a,
        frame,
        native,
    )
    .unwrap();
}
#[test]
fn never_read_requested_and_reserved_requested_both_expire_without_source_turn() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    assert!(h.expire(now + OFFER_TIMEOUT).unwrap());
    assert!(h.actor.current().is_none());
    assert!(h.next(1, now + OFFER_TIMEOUT).unwrap().is_none());
    assert!(h.providers.is_empty());
    let now = now + OFFER_TIMEOUT;
    begin(&mut h, 2, 2, now);
    let old = h.next(1, now).unwrap().unwrap();
    assert!(h.expire(now + OFFER_TIMEOUT).unwrap());
    assert_eq!(h.claim(t(&old), true, now + OFFER_TIMEOUT), Err(STALE));
    assert!(h.next(1, now + OFFER_TIMEOUT).unwrap().is_none());
}
#[test]
fn accepted_without_actual_draw_expires_with_not_presented_cleanup() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    let at = h.pending_since.as_ref().unwrap().2;
    assert!(h.expire(at + OFFER_TIMEOUT).unwrap());
    assert!(h.actor.current().is_none());
    let c = h.next(1, at + OFFER_TIMEOUT).unwrap().unwrap();
    assert_eq!(c["kind"], "closed");
    assert_eq!(c["presented"], false);
    assert!(h.claim(t(&c), true, at + OFFER_TIMEOUT).unwrap());
    h.finish(t(&c), true).unwrap();
    assert!(h.next(1, at + OFFER_TIMEOUT).unwrap().is_none());
}
#[test]
fn opened_offer_reissues_for_new_physical_viewport_but_not_same_portal_repaint() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    draw(&mut h, 2, fence(1, 2, 10));
    let old = h.next(1, now).unwrap().unwrap();
    assert_eq!(old["kind"], "opened");
    draw(&mut h, 3, fence(1, 3, 10));
    assert_eq!(h.next(1, now).unwrap().unwrap(), old);
    h.actor.relayout(2).unwrap();
    assert!(h.next(1, now).unwrap().is_none());
    assert_eq!(h.claim(t(&old), true, now), Ok(false));
    draw(&mut h, 4, fence(2, 4, 11));
    let fresh = h.next(1, now).unwrap().unwrap();
    assert_eq!(fresh["kind"], "opened");
    assert_ne!(t(&old), t(&fresh));
    assert_eq!(fresh["native_viewport"], 2);
    assert_eq!(fresh["native_popup"], 11);
    assert_eq!(fresh["request"], old["request"]);
    assert_eq!(h.claim(t(&old), true, now), Err(STALE));
    assert!(h.claim(t(&fresh), true, now).unwrap());
    h.finish(t(&fresh), true).unwrap();
    assert!(h.next(1, now).unwrap().is_none());
}
#[test]
fn unacknowledged_shown_expiry_and_declined_opened_never_become_presented() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    draw(&mut h, 2, None);
    let at = h.providers.values().next().unwrap().shown_since.unwrap() + OFFER_TIMEOUT;
    assert!(h.expire(at).unwrap());
    let c = h.next(1, at).unwrap().unwrap();
    assert_eq!(c["kind"], "closed");
    assert_eq!(c["presented"], false);
    assert!(h.claim(t(&c), true, at).unwrap());
    h.finish(t(&c), true).unwrap();
    assert!(h.next(1, at).unwrap().is_none());
    begin(&mut h, 2, 3, at);
    let q = requested(&mut h, at);
    reply(&mut h, q);
    draw(&mut h, 4, None);
    let o = h.next(1, at).unwrap().unwrap();
    assert_eq!(h.claim(t(&o), false, at), Ok(false));
    let c = h.next(1, at).unwrap().unwrap();
    assert_eq!(c["kind"], "closed");
    assert_eq!(c["presented"], false);
}

#[test]
fn opened_owner_failure_cancels_once_without_business_action() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    draw(&mut h, 2, None);
    let o = h.next(1, now).unwrap().unwrap();
    assert!(h.claim(t(&o), true, now).unwrap());
    h.finish(t(&o), false).unwrap();
    let c = h.next(1, now).unwrap().unwrap();
    assert_eq!(c["kind"], "closed");
    assert_eq!(c["presented"], true);
    assert_eq!(c["reason"], "rejected");
    assert!(h.claim(t(&c), true, now).unwrap());
    h.finish(t(&c), true).unwrap();
    assert!(h.next(1, now).unwrap().is_none());
}

#[test]
fn owed_reverse_closed_offer_survives_delay_and_retired_document_until_exact_claim() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    h.reply(
        q,
        r#"<menuContents><menu id="nested"/></menuContents>"#,
        vec![Declaration {
            id: "nested".into(),
            provider: 3,
            profile: crate::ribbon::owner_menu::Profile::Regular,
        }],
    )
    .unwrap();
    h.finish(q, true).unwrap();
    draw(&mut h, 2, None);
    let o = h.next(1, now).unwrap().unwrap();
    assert!(h.claim(t(&o), true, now).unwrap());
    h.finish(t(&o), true).unwrap();
    let p = h.actor.proof().unwrap();
    let from = p.branch.clone();
    h.actor
        .navigate(
            &from,
            Trigger {
                viewport: p.viewport,
                activation: p.activation,
                frame: p.frame,
                serial: 2,
            },
            Some(&p),
            vec!["root".into(), "nested".into()],
        )
        .unwrap();
    h.track_pending(now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    draw(&mut h, 3, None);
    let o = h.next(1, now).unwrap().unwrap();
    assert!(h.claim(t(&o), true, now).unwrap());
    h.finish(t(&o), true).unwrap();
    h.retire().unwrap();
    let child = h.next(1, now).unwrap().unwrap();
    assert_eq!(child["kind"], "closed");
    assert_eq!(child["provider"], 3);
    let late = now + OFFER_TIMEOUT * 10;
    assert!(!h.expire(late).unwrap());
    assert_eq!(h.next(1, late).unwrap().unwrap(), child);
    assert!(h.claim(t(&child), true, late).unwrap());
    h.finish(t(&child), true).unwrap();
    assert_eq!(h.claim(t(&child), true, late), Err(STALE));
    let parent = h.next(1, late).unwrap().unwrap();
    assert_eq!(parent["kind"], "closed");
    assert_eq!(parent["provider"], 1);
    let later = late + OFFER_TIMEOUT * 10;
    assert_eq!(h.next(1, later).unwrap().unwrap(), parent);
    assert!(h.claim(t(&parent), true, later).unwrap());
    h.finish(t(&parent), true).unwrap();
    assert!(h.next(1, later).unwrap().is_none());
    assert!(h.providers.is_empty());
    assert!(h.view().is_none());
}

#[test]
fn unclaimed_action_expires_from_consumption_even_if_never_fetched_and_never_renews() {
    for fetched in [false, true] {
        let now = Instant::now();
        let mut h = fixture();
        begin(&mut h, 1, 1, now);
        let q = requested(&mut h, now);
        reply(&mut h, q);
        draw(&mut h, 2, None);
        let o = h.next(1, now).unwrap().unwrap();
        assert!(h.claim(t(&o), true, now).unwrap());
        h.finish(t(&o), true).unwrap();
        let proof = h.actor.proof().unwrap();
        let row = h.actor.doc.model.controls["leaf"].clone();
        assert!(h
            .leaf(
                &proof,
                Trigger {
                    viewport: proof.viewport,
                    activation: proof.activation,
                    frame: proof.frame,
                    serial: 2
                },
                &row
            )
            .unwrap());
        let created = h.action.as_ref().unwrap().created;
        // Owed cleanup does not expire even while the spent leaf does.
        if fetched {
            let c = h.next(1, created + OFFER_TIMEOUT / 2).unwrap().unwrap();
            assert_eq!(c["kind"], "closed");
            assert!(h.claim(t(&c), true, created + OFFER_TIMEOUT / 2).unwrap());
            h.finish(t(&c), true).unwrap();
            let a = h.next(1, created + OFFER_TIMEOUT / 2).unwrap().unwrap();
            assert_eq!(a["kind"], "action");
            assert!(h.expire(created + OFFER_TIMEOUT).unwrap());
            assert_eq!(h.claim(t(&a), true, created + OFFER_TIMEOUT), Err(STALE));
        } else {
            assert!(h.expire(created + OFFER_TIMEOUT).unwrap());
            let c = h.next(1, created + OFFER_TIMEOUT).unwrap().unwrap();
            assert_eq!(c["kind"], "closed");
            assert!(h.claim(t(&c), true, created + OFFER_TIMEOUT).unwrap());
            h.finish(t(&c), true).unwrap();
        }
        assert!(h.next(1, created + OFFER_TIMEOUT).unwrap().is_none());
        begin(&mut h, 3, 3, created + OFFER_TIMEOUT);
        assert_eq!(
            h.next(1, created + OFFER_TIMEOUT).unwrap().unwrap()["kind"],
            "requested"
        );
    }
}

#[test]
fn new_real_root_gesture_retires_unfetched_expired_action_without_poll_or_next() {
    let now = Instant::now();
    let mut h = fixture();
    begin(&mut h, 1, 1, now);
    let q = requested(&mut h, now);
    reply(&mut h, q);
    draw(&mut h, 2, None);
    let o = h.next(1, now).unwrap().unwrap();
    assert!(h.claim(t(&o), true, now).unwrap());
    h.finish(t(&o), true).unwrap();
    let p = h.actor.proof().unwrap();
    let row = h.actor.doc.model.controls["leaf"].clone();
    assert!(h
        .leaf(
            &p,
            Trigger {
                viewport: p.viewport,
                activation: p.activation,
                frame: p.frame,
                serial: 2
            },
            &row
        )
        .unwrap());
    let created = h.action.as_ref().unwrap().created;
    let (l, a, _) = h.actor.scope().unwrap();
    let rev = h.actor.doc.model.revision;
    h.actor
        .root_presented(&l.owner, l.viewport, a, rev, 3)
        .unwrap();
    assert_eq!(
        h.begin(
            &l.owner,
            Trigger {
                viewport: l.viewport,
                activation: a,
                frame: 3,
                serial: 3
            },
            rev,
            None,
            "other",
            created + OFFER_TIMEOUT / 2
        )
        .unwrap(),
        (Err(crate::BUSY), false)
    );
    // No next(), no poll(), no explicit expiry: the next genuine trigger itself
    // retires the old work and publishes the new root.
    assert_eq!(
        h.begin(
            &l.owner,
            Trigger {
                viewport: l.viewport,
                activation: a,
                frame: 3,
                serial: 4
            },
            rev,
            None,
            "other",
            created + OFFER_TIMEOUT
        )
        .unwrap(),
        (Ok(()), true)
    );
    assert!(h.action.is_none());
    let c = h.next(1, created + OFFER_TIMEOUT).unwrap().unwrap();
    assert_eq!(c["kind"], "closed");
    assert_eq!(c["provider"], 1);
    assert!(h.claim(t(&c), true, created + OFFER_TIMEOUT).unwrap());
    h.finish(t(&c), true).unwrap();
    let new = h.next(1, created + OFFER_TIMEOUT).unwrap().unwrap();
    assert_eq!(new["kind"], "requested");
    assert_eq!(new["provider"], 2);
}

fn checked_fixture(now:Instant)->OwnerMenuHost{
    let mut h=fixture();
    h.actor.doc.profiles.insert("root".into(),Profile::PersistentChecked);
    h.actor.doc.validate().unwrap();
    begin(&mut h,1,1,now);
    let q=requested(&mut h,now);
    h.reply(q,r#"<menuContents sourceRevision="1"><toggleButton id="a" pressed="true"/><toggleButton id="b"/></menuContents>"#,vec![]).unwrap();
    h.finish(q,true).unwrap();draw(&mut h,2,None);
    let opened=h.next(1,now).unwrap().unwrap();
    assert_eq!(opened["profile"],"persistent_checked");
    assert_eq!(opened["source_revision"],1);
    assert_eq!(opened["checked_state"],json!([{"id":"a","pressed":true},{"id":"b","pressed":false}]));
    assert!(h.claim(t(&opened),true,now).unwrap());h.finish(t(&opened),true).unwrap();
    h
}
fn checked_click(h:&mut OwnerMenuHost,id:&str,serial:u64){
    let proof=h.actor.proof().unwrap();let row=h.actor.doc.model.controls[id].clone();
    assert!(h.leaf(&proof,Trigger{viewport:proof.viewport,activation:proof.activation,frame:proof.frame,serial},&row).unwrap());
}
fn ack_checked(h:&mut OwnerMenuHost,now:Instant,source:u64,a:bool,b:bool){
    let o=h.next(1,now).unwrap().unwrap();assert_eq!(o["kind"],"action");assert_eq!(o["profile"],"persistent_checked");
    assert!(h.claim(t(&o),true,now).unwrap());
    h.reply(t(&o),&format!("<checkedState sourceRevision=\"{source}\"><item id=\"a\" pressed=\"{a}\"/><item id=\"b\" pressed=\"{b}\"/></checkedState>"),vec![]).unwrap();
    h.finish(t(&o),true).unwrap();
}
#[test]
fn persistent_checked_ack_retains_branch_and_sticky_dirty_without_optimistic_model(){
    let now=Instant::now();let mut h=checked_fixture(now);
    checked_click(&mut h,"a",2);
    assert!(h.actor.current().is_some());assert!(h.actor.doc.model.controls["a"].pressed);
    assert!(h.checked_pending());let old=h.actor.doc.model.revision;
    ack_checked(&mut h,now,2,false,false);
    assert!(!h.checked_pending());assert!(!h.actor.doc.model.controls["a"].pressed);
    assert_eq!(h.actor.doc.model.revision,old+1);assert!(h.actor.current().is_some());
    draw(&mut h,3,None);checked_click(&mut h,"a",3);ack_checked(&mut h,now,3,true,false);
    let b=h.actor.current().cloned().unwrap();h.actor.dismiss_owner(&b,CloseReason::Dismissed).unwrap();
    let close=h.next(1,now).unwrap().unwrap();assert_eq!(close["kind"],"closed");
    assert_eq!(close["source_revision"],3);assert_eq!(close["dirty"],true);assert_eq!(close["commit"],true);
    assert_eq!(close["checked_state"],json!([{"id":"a","pressed":true},{"id":"b","pressed":false}]));
    assert!(h.claim(t(&close),true,now).unwrap());h.finish(t(&close),true).unwrap();
    assert!(h.next(1,now).unwrap().is_none());
}
#[test]
fn persistent_checked_consumed_toggle_precedes_ordinary_durable_close(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);
    let b=h.actor.current().cloned().unwrap();
    h.actor.dismiss_owner(&b,CloseReason::OutsideObserved).unwrap();h.ordinary_closed(&b,CloseReason::OutsideObserved);
    ack_checked(&mut h,now,2,true,true);
    let close=h.next(1,now).unwrap().unwrap();assert_eq!(close["kind"],"closed");
    assert_eq!(close["reason"],"outside_observed");assert_eq!(close["commit"],true);assert_eq!(close["checked_state"][1]["pressed"],true);
}
#[test]
fn persistent_generic_lifecycle_loss_never_attests_deactivation_commit(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    h.sync(false).unwrap();let close=h.next(1,now).unwrap().unwrap();
    assert_eq!(close["reason"],"deactivated");assert_eq!(close["dirty"],true);assert_eq!(close["commit"],false);
}
#[test]
fn persistent_explicit_owner_deactivation_only_commits_accepted_snapshot(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    draw(&mut h,3,None);checked_click(&mut h,"a",3); // consumed but unclaimed
    let b=h.actor.current().cloned().unwrap();h.actor.dismiss_owner(&b,CloseReason::OwnerDeactivated).unwrap();h.action=None;
    let close=h.next(1,now).unwrap().unwrap();
    assert_eq!(close["reason"],"owner_deactivated");assert_eq!(close["commit"],true);
    assert_eq!(close["checked_state"],json!([{"id":"a","pressed":true},{"id":"b","pressed":true}]));
}
#[test]
fn persistent_retirement_revokes_already_reserved_commit_ticket(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    let b=h.actor.current().cloned().unwrap();h.actor.dismiss_owner(&b,CloseReason::Dismissed).unwrap();
    let old=h.next(1,now).unwrap().unwrap();assert_eq!(old["commit"],true);
    h.retire().unwrap();assert_eq!(h.claim(t(&old),true,now),Ok(false));
    let fresh=h.next(1,now).unwrap().unwrap();assert_ne!(t(&fresh),t(&old));assert_eq!(fresh["commit"],false);
    assert!(h.claim(t(&fresh),true,now).unwrap());h.finish(t(&fresh),true).unwrap();
}
#[test]
fn persistent_bad_order_ack_is_one_shot_and_never_commits_uncertain_source(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);
    let o=h.next(1,now).unwrap().unwrap();assert!(h.claim(t(&o),true,now).unwrap());
    let old=h.actor.doc.model.clone();
    let invalid=r#"<checkedState sourceRevision="2"><item id="b" pressed="true"/><item id="a" pressed="false"/></checkedState>"#;
    assert_eq!(h.reply(t(&o),invalid,vec![]),Err(crate::INVALID_SCHEMA));
    let valid=r#"<checkedState sourceRevision="2"><item id="a" pressed="true"/><item id="b" pressed="true"/></checkedState>"#;
    assert_eq!(h.reply(t(&o),valid,vec![]),Err(STALE));h.finish(t(&o),false).unwrap();
    assert!(Arc::ptr_eq(&old,&h.actor.doc.model));
    let close=h.next(1,now).unwrap().unwrap();assert_eq!(close["commit"],false);
}

#[test]
fn persistent_outside_pending_survives_exact_same_owner_focus_departure(){
    let now=Instant::now();let mut h=checked_fixture(now);
    checked_click(&mut h,"b",2);let branch=h.actor.current().cloned().unwrap();
    h.actor.dismiss_owner(&branch,CloseReason::OutsideObserved).unwrap();
    h.ordinary_closed(&branch,CloseReason::OutsideObserved);
    h.sync(false).unwrap();
    assert!(h.action.as_ref().unwrap().outside_focus_epoch.is_some());
    ack_checked(&mut h,now,2,true,true);
    let close=h.next(1,now).unwrap().unwrap();assert_eq!(close["commit"],true);
    assert_eq!(close["checked_state"][1]["pressed"],true);
}
#[test]
fn persistent_outside_focus_regain_cancels_unclaimed_toggle(){
    let now=Instant::now();let mut h=checked_fixture(now);
    checked_click(&mut h,"b",2);let branch=h.actor.current().cloned().unwrap();
    h.actor.dismiss_owner(&branch,CloseReason::OutsideObserved).unwrap();
    h.ordinary_closed(&branch,CloseReason::OutsideObserved);
    h.sync(false).unwrap();h.sync(true).unwrap();
    assert!(h.action.is_none());let close=h.next(1,now).unwrap().unwrap();
    assert_eq!(close["commit"],false);assert_eq!(close["checked_state"][1]["pressed"],false);
}
#[test]
fn late_actual_deactivation_upgrades_only_exact_unclaimed_terminal_provider(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    draw(&mut h,3,fence(1,3,10));
    let b=h.actor.current().cloned().unwrap();let (_,activation,_)=h.actor.scope().unwrap();
    h.sync(false).unwrap();
    let inert=h.next(1,now).unwrap().unwrap();assert_eq!(inert["reason"],"deactivated");assert_eq!(inert["commit"],false);
    let mut alien=fence(1,3,10).unwrap();alien.binding=2;
    assert_eq!(h.attest_retired_deactivation(&b,alien,activation,1,now),Err(STALE));
    // Alien binding cannot consume the exact original terminal witness.
    assert!(h.attest_retired_deactivation(&b,fence(1,3,10).unwrap(),activation,1,now).unwrap());
}
#[test]
fn late_deactivation_reissues_reserved_inert_closed_ticket_once(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    draw(&mut h,3,fence(1,3,10));let b=h.actor.current().cloned().unwrap();let (_,activation,_)=h.actor.scope().unwrap();
    h.sync(false).unwrap();let old=h.next(1,now).unwrap().unwrap();assert_eq!(old["commit"],false);
    assert!(h.attest_retired_deactivation(&b,fence(1,3,10).unwrap(),activation,1,now).unwrap());
    assert_eq!(h.claim(t(&old),true,now),Ok(false));
    let fresh=h.next(1,now).unwrap().unwrap();assert_ne!(t(&old),t(&fresh));
    assert_eq!(fresh["reason"],"owner_deactivated");assert_eq!(fresh["commit"],true);
    assert!(h.claim(t(&fresh),true,now).unwrap());h.finish(t(&fresh),true).unwrap();
    assert!(!h.attest_retired_deactivation(&b,fence(1,3,10).unwrap(),activation,1,now).unwrap());
}
#[test]
fn invalidation_before_late_deactivation_attestation_never_upgrades(){
    let now=Instant::now();let mut h=checked_fixture(now);checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    draw(&mut h,3,fence(1,3,10));let b=h.actor.current().cloned().unwrap();let (_,activation,_)=h.actor.scope().unwrap();
    h.sync(false).unwrap();h.revoke_retired_business();
    assert!(!h.attest_retired_deactivation(&b,fence(1,3,10).unwrap(),activation,1,now).unwrap());
    assert_eq!(h.next(1,now).unwrap().unwrap()["commit"],false);
}
#[test]
fn retired_focus_deadline_is_not_renewed_or_durable_close_expiry(){
    for (delay,upgrade) in [(RETIRED_FOCUS_TIMEOUT-Duration::from_millis(1),true),
                            (RETIRED_FOCUS_TIMEOUT,false),(RETIRED_FOCUS_TIMEOUT+Duration::from_secs(20),false)]{
        let now=Instant::now();let mut h=checked_fixture(now);
        checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
        draw(&mut h,3,fence(1,3,10));let b=h.actor.current().cloned().unwrap();let (_,activation,_)=h.actor.scope().unwrap();
        h.sync_at(false,now).unwrap();
        let old=h.next(1,now).unwrap().unwrap();assert_eq!(old["commit"],false);
        h.sync_at(false,now+delay).unwrap(); // redundant loss cannot renew
        assert_eq!(h.attest_retired_deactivation(&b,fence(1,3,10).unwrap(),activation,1,now+delay).unwrap(),upgrade);
        let far=now+Duration::from_secs(50);
        let fresh=h.next(1,far).unwrap().unwrap();
        assert_eq!(fresh["commit"],upgrade);
        if upgrade{assert_ne!(t(&fresh),t(&old));}else{assert_eq!(t(&fresh),t(&old));}
        assert!(h.claim(t(&fresh),true,far).unwrap());h.finish(t(&fresh),true).unwrap();
    }
}
#[test]
fn nested_checked_cannot_borrow_ordinary_ancestor_draw_after_external_patch(){
    for reason in [CloseReason::OutsideObserved,CloseReason::OwnerDeactivated]{
        for fresh in [false,true]{
            let now=Instant::now();let mut h=fixture();begin(&mut h,1,1,now);
            let q=requested(&mut h,now);
            h.reply(q,r#"<menuContents><menu id="nested"/></menuContents>"#,vec![Declaration{
                id:"nested".into(),provider:3,profile:Profile::PersistentChecked}]).unwrap();h.finish(q,true).unwrap();
            draw(&mut h,2,fence(1,2,10));let o=h.next(1,now).unwrap().unwrap();assert!(h.claim(t(&o),true,now).unwrap());h.finish(t(&o),true).unwrap();
            let p=h.actor.proof().unwrap();h.actor.navigate(&p.branch,Trigger{viewport:p.viewport,activation:p.activation,frame:p.frame,serial:2},Some(&p),vec!["root".into(),"nested".into()]).unwrap();
            h.track_pending(now);let q=requested(&mut h,now);
            h.reply(q,r#"<menuContents sourceRevision="1"><toggleButton id="a" pressed="true"/><toggleButton id="b"/></menuContents>"#,vec![]).unwrap();h.finish(q,true).unwrap();
            draw(&mut h,3,fence(1,3,10));let o=h.next(1,now).unwrap().unwrap();assert_eq!(o["provider"],3);assert!(h.claim(t(&o),true,now).unwrap());h.finish(t(&o),true).unwrap();
            checked_click(&mut h,"b",3);ack_checked(&mut h,now,2,true,true);
            let candidate=h.actor.doc.patch(r#"{"controls":[{"id":"root","label":"External"}]}"#).unwrap();
            h.publish_external(candidate).unwrap();let b=h.actor.current().cloned().unwrap();
            assert_eq!(h.native_close(&b,fence(1,3,10).unwrap(),reason),Err(STALE));
            assert_eq!(h.actor.current(),Some(&b));
            if fresh{
                draw(&mut h,4,fence(1,4,10));
                assert!(h.native_close(&b,fence(1,4,10).unwrap(),reason).unwrap());
            }else{assert!(h.actor.dismiss_owner(&b,CloseReason::Invalidated).unwrap());}
            let c=h.next(1,now).unwrap().unwrap();assert_eq!(c["provider"],3);assert_eq!(c["commit"],fresh);assert_eq!(c["source_revision"],2);
            assert_eq!(c["checked_state"][1]["pressed"],true);
            assert!(h.claim(t(&c),true,now).unwrap());h.finish(t(&c),true).unwrap();
            let parent=h.next(1,now).unwrap().unwrap();assert_eq!(parent["provider"],1);assert_eq!(parent["commit"],false);
            assert!(h.claim(t(&parent),true,now).unwrap());h.finish(t(&parent),true).unwrap();assert!(h.next(1,now).unwrap().is_none());
        }
    }
}

#[test]
fn exact_owner_finish_wrong_ticket_and_alien_thread_are_nonconsuming(){
    let now=Instant::now();let mut h=fixture();begin(&mut h,1,1,now);
    let thread=std::thread::current().id();let alien=std::thread::spawn(||std::thread::current().id()).join().unwrap();
    let mut state=State::default();state.owner_menu=Some(h);
    state.menu_gui_scope=Some(MenuGuiScope{id:1,thread,embedded:true,native_eligible:true,viewport:1});
    let offer=state.owner_menu_next(thread,now).unwrap().unwrap();let ticket=t(&offer);
    assert!(state.owner_menu_claim(thread,ticket,true,now).unwrap());
    assert_eq!(state.owner_menu_finish(alien,ticket,true),Err(crate::WRONG_THREAD));
    assert_eq!(state.owner_menu_finish(thread,ticket+1,true),Err(STALE));
    let live=state.owner_menu.as_ref().unwrap();assert_eq!(live.turn_thread,Some(thread));assert!(live.turn.is_some());
    // Exact rightful owner can still consume its one terminal turn. Rejection
    // avoids model publication (this unit test has no actual UiNode tree).
    assert_eq!(state.owner_menu_finish(thread,ticket,false),Ok(true));
    let done=state.owner_menu.as_ref().unwrap();assert_eq!(done.turn_thread,None);assert!(done.turn.is_none());
}
// Exact production OwnerMenuHost tests, to append to ribbon_menu_host_tests.rs
// after frozen source review. NativeMenuFence inputs here are test observations,
// not actual Win32 applied mask evidence; physical paired GUI remains required.
const SWITCH_RECT:[u32;4]=[119,25,205,77];
const SWITCH_BASE:[u32;4]=[0,0,300,100];
const SWITCH_POINT:SwitchPoint=SwitchPoint{logical:[140.,40.],pixel:[140,40]};
fn switch_fence(frame:u64,popup:u64)->SwitchFence{
    SwitchFence{session:1,binding:1,viewport:1,frame,popup}
}
fn switch_ready_checked(now:Instant)->OwnerMenuHost{
    let mut h=checked_fixture(now);
    checked_click(&mut h,"b",2);ack_checked(&mut h,now,2,true,true);
    draw(&mut h,3,fence(1,3,10));
    assert!(!h.checked_pending());
    assert!(h.actor.doc.model.controls["b"].pressed);
    h
}
fn reserve_actual_switch(h:&mut OwnerMenuHost,now:Instant,f:SwitchFence,serial:u64)->Result<(),Code>{
    let proof=h.actor.proof().unwrap();let row=h.actor.doc.model.controls["other"].clone();
    h.reserve_root_switch(&proof,Trigger{activation:proof.activation,viewport:proof.viewport,
        frame:proof.frame,serial},f,row,SWITCH_RECT,SWITCH_BASE,SWITCH_POINT,now,now)
}
fn switch_terminal(h:&mut OwnerMenuHost,now:Instant)->u64{
    let c=h.next(1,now).unwrap().unwrap();
    assert_eq!((c["kind"].as_str(),c["reason"].as_str()),(Some("closed"),Some("replaced")));
    assert_eq!(c["presented"],true);assert_eq!(c["dirty"],true);assert_eq!(c["commit"],true);
    assert_eq!(c["native_popup"],10);assert_eq!(c["source_revision"],2);
    assert_eq!(c["checked_state"][1]["pressed"],true);
    assert!(h.claim(t(&c),true,now).unwrap());t(&c)
}
fn switch_resume(h:&mut OwnerMenuHost,now:Instant,serial:u64,frame:u64,fence:SwitchFence)->Result<(),Code>{
    let (l,a,_)=h.actor.scope().unwrap();let rev=h.actor.doc.model.revision;
    h.actor.root_presented(&l.owner,l.viewport,a,rev,frame).unwrap();
    let row=h.actor.doc.model.controls["other"].clone();
    h.resume_root_switch(serial,row,SWITCH_RECT,SWITCH_BASE,SWITCH_POINT,frame,fence,now)
}
#[test]
fn root_switch_actual_host_dirty_attested_terminal_before_requested_and_explicit_xml_source_patch(){
    let now=Instant::now();let mut h=switch_ready_checked(now);
    let pinned=h.actor.doc.model.controls["other"].clone();
    reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    assert!(h.actor.current().is_none());assert!(h.actor.root_switch_settlement_pending());
    assert!(h.actor.root_switch_view().unwrap().ready_after_frame.is_none());
    let old=switch_terminal(&mut h,now);
    assert_eq!(h.reply(old+1,"<rootSwitchSourceBegin/>",vec![]),Err(STALE));
    h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();
    let xml=format!(r#"<rootSwitchSourcePatch>{{"generation":{},"revision":{},"controls":[{{"id":"root","label":"Owner &amp; &lt;done&gt; \"quoted\""}}]}}</rootSwitchSourcePatch>"#,h.actor.doc.model.generation,h.actor.doc.model.revision);
    h.reply(old,&xml,vec![]).unwrap();
    assert_eq!(h.actor.doc.model.controls["root"].label,"Owner & <done> \"quoted\"");
    assert!(Arc::ptr_eq(&pinned,&h.actor.doc.model.controls["other"]));
    assert!(h.actor.root_switch_settlement_pending());
    h.finish(old,true).unwrap();
    assert!(!h.actor.root_switch_settlement_pending());
    assert!(h.next(1,now).unwrap().is_none());
    switch_resume(&mut h,now,3,4,switch_fence(4,0)).unwrap();
    let next=h.next(1,now).unwrap().unwrap();assert_eq!(next["kind"],"requested");assert_eq!(next["provider"],2);
    assert_ne!(t(&next),old);
}
#[test]
fn root_switch_host_wrong_native_fence_and_old_model_lineage_do_not_create_business_close(){
    let now=Instant::now();
    for mode in 0..3{
        let mut h=switch_ready_checked(now);let mut native=switch_fence(3,10);
        if mode==0{native.binding=2}else if mode==1{native.popup=20}else{
            let candidate=h.actor.doc.patch(r#"{"controls":[{"id":"root","label":"external"}]}"#).unwrap();
            h.publish_external(candidate).unwrap();
            // Actual old drawn proof may now be absent; inspect worker current
            // branch and do not fabricate a new presentation.
            assert!(h.actor.proof().is_none());continue
        }
        assert_eq!(reserve_actual_switch(&mut h,now,native,3),Err(STALE));
        assert!(h.actor.current().is_some()&&!h.actor.root_switch_settlement_pending());
        assert!(h.next(1,now).unwrap().is_none());
        assert_eq!(reserve_actual_switch(&mut h,now,switch_fence(3,10),3),Err(STALE)); // consumed native tag
    }
}
#[test]
fn root_switch_host_missing_marker_bad_xml_and_external_mutation_only_settle_old_debt(){
    let now=Instant::now();
    for mode in 0..7 {
        let mut h=switch_ready_checked(now);
        reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
        let old=switch_terminal(&mut h,now);
        if matches!(mode,1|2|3|6){h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();}
        if mode==1{
            assert_eq!(h.reply(old,"<rootSwitchSourcePatch><child/></rootSwitchSourcePatch>",vec![]),Err(INVALID_SCHEMA));
            assert_eq!(h.reply(old,r#"<rootSwitchSourcePatch>{"controls":[]}</rootSwitchSourcePatch>"#,vec![]),Err(STALE));
        }
        if mode==2{
            let candidate=h.actor.doc.patch(r#"{"controls":[{"id":"root","label":"unrelated external"}]}"#).unwrap();h.publish_external(candidate).unwrap();
        }
        if mode==3{assert_eq!(h.reply(old,"<rootSwitchSourceBegin/>",vec![]),Err(STALE));}
        if mode==4{
            assert_eq!(h.reply(old,"<rootSwitchSourceBegin/>",vec![Declaration{id:"other".into(),provider:2,profile:Profile::Regular}]),Err(INVALID_SCHEMA));
            assert_eq!(h.reply(old,"<rootSwitchSourceBegin/>",vec![]),Err(STALE));
        }
        if mode==5{
            assert_eq!(h.reply(old,r#"<rootSwitchSourcePatch>{"controls":[{"id":"root","label":"before begin"}]}</rootSwitchSourcePatch>"#,vec![]),Err(STALE));
            assert_eq!(h.reply(old,"<rootSwitchSourceBegin/>",vec![]),Err(STALE));
        }
        if mode==6{
            assert_eq!(h.reply(old,r#"<!--outside--><rootSwitchSourcePatch>{"controls":[]}</rootSwitchSourcePatch>"#,vec![]),Err(INVALID_SCHEMA));
            assert_eq!(h.reply(old,"<rootSwitchSourceBegin/>",vec![]),Err(STALE));
        }
        h.finish(old,true).unwrap();assert!(h.next(1,now).unwrap().is_none());
        assert!(!h.actor.root_switch_settlement_pending());assert!(h.actor.root_switch_view().is_none());
        assert_eq!(switch_resume(&mut h,now,3,4,switch_fence(4,0)),Err(STALE));assert!(h.actor.current().is_none());
    }
}
#[test]
fn root_switch_host_new_input_and_expiry_do_not_bypass_durable_old_settlement(){
    let now=Instant::now();
    for later in [false,true]{
        let mut h=switch_ready_checked(now);reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
        let (l,a,_)=h.actor.scope().unwrap();let rev=h.actor.doc.model.revision;let when=if later{now+OFFER_TIMEOUT}else{now};
        h.actor.root_presented(&l.owner,l.viewport,a,rev,4).unwrap();
        let (attempt,_)=h.begin(&l.owner,Trigger{activation:a,viewport:l.viewport,frame:4,serial:4},rev,None,"other",when).unwrap();
        assert!(attempt.is_err()&&h.actor.current().is_none()&&h.actor.root_switch_settlement_pending());
        let old=switch_terminal(&mut h,when);h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();h.finish(old,true).unwrap();
        assert!(h.next(1,when).unwrap().is_none());assert!(!h.actor.root_switch_settlement_pending());
        h.actor.root_presented(&l.owner,l.viewport,a,rev,5).unwrap();
        let (fresh,_)=h.begin(&l.owner,Trigger{activation:a,viewport:l.viewport,frame:5,serial:5},rev,None,"other",when).unwrap();
        fresh.unwrap();assert_eq!(h.next(1,when).unwrap().unwrap()["provider"],2);
    }
}


#[test]
fn root_switch_closed_wire_uses_applied_old_native_frame_not_latest_rust_draw(){
    let now=Instant::now();let mut h=switch_ready_checked(now);
    draw(&mut h,4,fence(1,4,10));
    reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    let close=h.next(1,now).unwrap().unwrap();
    assert_eq!(close["reason"],"replaced");assert_eq!(close["commit"],true);
    assert_eq!(close["drawn_frame"],4);assert_eq!(close["native_frame"],3);
    assert_eq!(close["native_session"],1);assert_eq!(close["native_binding"],1);
    assert_eq!(close["native_viewport"],1);assert_eq!(close["native_popup"],10);
    assert!(h.claim(t(&close),true,now).unwrap());h.reply(t(&close),"<rootSwitchSourceBegin/>",vec![]).unwrap();
    h.finish(t(&close),true).unwrap();assert!(h.next(1,now).unwrap().is_none());
    switch_resume(&mut h,now,3,5,switch_fence(5,0)).unwrap();
}


#[test]
fn root_switch_exact_reserved_native_attestation_change_retires_commit_not_debt(){
    let now=Instant::now();let mut h=switch_ready_checked(now);
    reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    let old=h.next(1,now).unwrap().unwrap();assert_eq!(old["commit"],true);
    let p=h.providers.values_mut().next().unwrap();p.attested_switch=None;
    assert_eq!(h.claim(t(&old),true,now),Ok(false));
    let clean=h.next(1,now).unwrap().unwrap();
    assert_ne!(t(&clean),t(&old));assert_eq!(clean["commit"],false);
    assert!(h.actor.root_switch_view().is_none()&&h.actor.root_switch_settlement_pending());
    assert!(h.claim(t(&clean),true,now).unwrap());h.reply(t(&clean),"<rootSwitchSourceBegin/>",vec![]).unwrap();
    h.finish(t(&clean),true).unwrap();assert!(h.next(1,now).unwrap().is_none());
    assert!(!h.actor.root_switch_settlement_pending());assert!(h.actor.current().is_none());
}

#[test]
fn common_native_arrival_retires_pending_root_without_gui_snapshot_or_old_debt(){
    let now=Instant::now();let mut h=switch_ready_checked(now);
    reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    let mut s=State::default();s.owner_menu=Some(h);
    let n=super::super::RibbonSourceNative{receiver:1,session:1,binding:1,viewport:1,activation:7,arrival:2};
    assert!(!s.owner_menu_switch_native_arrival(Some(n),Some(n)));
    let mut alien=n;alien.session=2;
    assert!(!s.owner_menu_switch_native_arrival(Some(alien),None));
    let mut newer=n;newer.arrival=4;
    assert!(s.owner_menu_switch_native_arrival(Some(n),Some(newer)));
    let h=s.owner_menu.as_mut().unwrap();assert!(h.actor.root_switch_view().is_none()&&h.actor.root_switch_settlement_pending());
    let old=switch_terminal(h,now);h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();
    h.finish(old,true).unwrap();assert!(!h.actor.root_switch_settlement_pending()&&h.actor.current().is_none());
}

#[test]
fn common_ack_root_proposal_ready_exact_and_source_idle_only(){
    let now=Instant::now();
    for idle in [false,true]{
        let mut h=switch_ready_checked(now);
        reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
        let old=switch_terminal(&mut h,now);h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();
        h.finish(old,true).unwrap();assert!(h.next(1,now).unwrap().is_none());
        let (l,a,_)=h.actor.scope().unwrap();let rev=h.actor.doc.model.revision;
        h.actor.root_presented(&l.owner,l.viewport,a,rev,4).unwrap();
        let row=h.actor.doc.model.controls["other"].clone();
        let native=switch_fence(4,0);let ack=super::super::RibbonSourceApplied{
            fence:NativeMenuFence{session:1,binding:1,viewport:1,frame:4,popup:0},strip:SWITCH_BASE};
        let plan=SwitchAppliedPlan::Resume{owner:l.owner,serial:3,row,rect:SWITCH_RECT,base:SWITCH_BASE,point:SWITCH_POINT,frame:4,native};
        let mut state=State::default();state.owner_menu=Some(h);
        assert!(state.owner_menu_switch_apply(plan,ack,idle));
        let h=state.owner_menu.as_mut().unwrap();
        if idle{assert_eq!(h.next(1,now).unwrap().unwrap()["provider"],2);}
        else{assert!(h.next(1,now).unwrap().is_none()&&h.actor.current().is_none());}
    }
}
#[test]
fn common_revoke_exact_old_installed_after_own_logical_close_never_loses_debt(){
    let now=Instant::now();let mut h=switch_ready_checked(now);
    reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    let mut state=State::default();state.owner_menu=Some(h);
    let ack=super::super::RibbonSourceApplied{fence:NativeMenuFence{session:1,binding:1,viewport:1,frame:3,popup:10},strip:SWITCH_BASE};
    let alien=super::super::RibbonSourceApplied{fence:NativeMenuFence{frame:2,..ack.fence},..ack};
    assert!(!state.owner_menu_switch_revoke_ack(alien,false));
    assert!(state.owner_menu_switch_revoke_ack(ack,false));assert!(!state.owner_menu_switch_revoke_ack(ack,false));
    let h=state.owner_menu.as_mut().unwrap();assert!(h.actor.root_switch_settlement_pending());
    let old=switch_terminal(h,now);h.reply(old,"<rootSwitchSourceBegin/>",vec![]).unwrap();h.finish(old,true).unwrap();
    assert!(!h.actor.root_switch_settlement_pending()&&h.actor.current().is_none());
}


#[cfg(windows)]
#[test]
fn exact_window_read_blocks_new_managed_claim_but_old_dirty_closed_retires_publication_and_finishes(){
    use crate::host::owner_cell_window_host::tests as window;
    let now=Instant::now();let mut state=window::setup();let d=window::scope(&mut state,1,1);
    let read=window::offer(&mut state,d);let claim=window::claim(&mut state,&read);
    let scope=MenuGuiScope{id:1,thread:d.binding.thread,embedded:true,native_eligible:true,viewport:1};
    let mut h=fixture();begin(&mut h,1,1,now);let requested=h.next(1,now).unwrap().unwrap();
    state.menu_gui_scope=Some(scope.clone());state.owner_menu=Some(h);
    assert_eq!(state.owner_menu_claim(d.binding.thread,t(&requested)+1,true,now),Err(STALE));
    assert_eq!(state.owner_menu_claim(d.binding.thread,t(&requested),true,now),Err(crate::BUSY));
    assert_eq!(state.owner_menu.as_ref().unwrap().offer.as_ref().unwrap().ticket,t(&requested));
    assert_eq!(state.owner_menu_claim(d.binding.thread,t(&requested),false,now),Ok(false));
    // The existing checked replacement fixture carries a genuinely owed
    // dirty commit terminal, not a newly fabricated business offer.
    let mut h=switch_ready_checked(now);reserve_actual_switch(&mut h,now,switch_fence(3,10),3).unwrap();
    let old=h.next(1,now).unwrap().unwrap();assert_eq!(old["commit"],true);
    state.owner_menu=Some(h);
    assert_eq!(state.owner_menu_claim(d.binding.thread,t(&old),true,now),Ok(true));
    state.owner_menu_reply(d.binding.thread,t(&old),"<rootSwitchSourceBegin/>",vec![]).unwrap();
    state.owner_menu_finish(d.binding.thread,t(&old),true).unwrap();
    // Even after the dirty Closed worker turn has ended, the older read
    // result must never publish. Exact terminal cleanup remains owed.
    let range=read.range();let rows=(range.start..range.end().unwrap()).map(|i|crate::data_nav::Row{key:format!("row.{i}"),cells:vec![format!("value {i}")]}).collect();
    assert_eq!(state.window_publish("Grid",claim,&read,d.binding.thread,rows,None),Err(STALE));
    assert!(state.cell_windows.read_busy());assert_eq!(state.window_finish("Grid",claim,&read,d.binding.thread),Ok(()));
    assert!(!state.cell_windows.read_busy());
}

#[cfg(windows)]
#[test]
fn exact_live_managed_turn_blocks_new_window_read_claim_nonconsuming(){
    use crate::host::owner_cell_window_host::tests as window;
    let now=Instant::now();let mut state=window::setup();let d=window::scope(&mut state,1,1);
    let read=window::offer(&mut state,d);
    let mut h=fixture();begin(&mut h,1,1,now);let requested=h.next(1,now).unwrap().unwrap();
    state.menu_gui_scope=Some(MenuGuiScope{id:1,thread:d.binding.thread,embedded:true,native_eligible:true,viewport:1});state.owner_menu=Some(h);
    assert_eq!(state.owner_menu_claim(d.binding.thread,t(&requested),true,now),Ok(true));
    assert_eq!(state.window_claim("Grid",&read,d.binding.thread,now),Err(STALE));
    assert!(!state.cell_windows.read_busy());
    let blocked=crate::owner_cell_window::Drawn{frame:2,..d};
    assert!(state.window_observe("Grid",state.stamp,blocked,Instant::now()).unwrap().is_none());
    state.owner_menu_finish(d.binding.thread,t(&requested),false).unwrap();
    assert_eq!(state.window_observe("Grid",state.stamp,blocked,Instant::now()),Err(STALE));
    let fresh=window::offer(&mut state,crate::owner_cell_window::Drawn{frame:3,..d});
    let id=window::claim(&mut state,&fresh);assert_eq!(state.window_finish("Grid",id,&fresh,d.binding.thread),Ok(()));
}
