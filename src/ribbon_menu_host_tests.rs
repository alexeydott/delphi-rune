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
                },
                Declaration {
                    id: "other".into(),
                    provider: 2,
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
