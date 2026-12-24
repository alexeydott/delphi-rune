// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;
fn owner(generation: u64) -> Owner {
    Owner {
        epoch: 1,
        gui_scope: 1,
        mount: "Ribbon".into(),
        generation,
    }
}
fn path(ids: &[&str]) -> Vec<String> {
    ids.iter().map(|s| (*s).into()).collect()
}
fn requested(events: &[Lifecycle]) -> Request {
    match events.last().unwrap() {
        Lifecycle::Requested(r) => r.clone(),
        other => panic!("expected request: {other:?}"),
    }
}
fn claim(l: &mut Ledger, r: &Request) {
    assert!(l.claim_request(r, r.revision));
    assert!(!l.claim_request(r, r.revision));
}
fn open(l: &mut Ledger, r: &Request, revision: u64) -> Branch {
    claim(l, r);
    let b = l.accept_prepared(r, r.revision, revision).unwrap();
    assert_eq!(
        l.opened(r, revision).unwrap(),
        Some(Lifecycle::Opened {
            request: r.clone(),
            revision
        })
    );
    assert_eq!(l.opened(r, revision).unwrap(), None);
    assert!(l.claim_opened(r, revision, revision));
    assert!(!l.claim_opened(r, revision, revision));
    b
}
fn closed(r: &Request, was_opened: bool, reason: CloseReason) -> Lifecycle {
    Lifecycle::Closed {
        request: r.clone(),
        was_opened,
        reason,
    }
}
fn nav(
    l: &mut Ledger,
    from: &Branch,
    ids: &[&str],
    managed: &[bool],
    rev: u64,
) -> (Branch, Vec<Lifecycle>) {
    l.navigate(from, path(ids), managed.to_vec(), rev).unwrap()
}

#[test]
fn static_menus_produce_no_lifecycle() {
    let mut l = Ledger::default();
    let (b, e) = l
        .begin(owner(1), Placement::Control, "root".into(), false, 1)
        .unwrap();
    assert!(e.is_empty());
    let (b, e) = nav(&mut l, &b, &["root", "plain"], &[false, false], 1);
    assert!(e.is_empty());
    assert!(
        l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed)
            .is_empty()
    );
}
#[test]
fn one_edge_and_full_ancestor_declarations_cannot_skip_authorization() {
    let mut l = Ledger::default();
    let (b, _) = l
        .begin(owner(1), Placement::Control, "root".into(), false, 1)
        .unwrap();
    assert_eq!(
        l.navigate(
            &b,
            path(&["root", "dynamicParent", "child"]),
            vec![false, true, true],
            1
        ),
        Err(Reject::Invalid)
    );
    assert_eq!(
        l.navigate(&b, path(&["root"]), vec![true], 1),
        Err(Reject::Stale)
    );
    let (a, e) = nav(&mut l, &b, &["root", "dynamicParent"], &[false, true], 1);
    let r = requested(&e);
    assert_eq!(
        l.navigate(
            &a,
            path(&["root", "dynamicParent", "child"]),
            vec![false, true, false],
            1
        ),
        Err(Reject::Stale)
    );
    let a = open(&mut l, &r, 2);
    assert_eq!(
        l.navigate(
            &a,
            path(&["root", "dynamicParent", "child"]),
            vec![false, false, false],
            2
        ),
        Err(Reject::Stale)
    );
    let (c, e) = nav(
        &mut l,
        &a,
        &["root", "dynamicParent", "child"],
        &[false, true, false],
        2,
    );
    assert!(e.is_empty());
    assert_eq!(
        l.dismiss(&c.owner, c.gesture, CloseReason::Dismissed),
        vec![closed(&r, true, CloseReason::Dismissed)]
    );
}
#[test]
fn pending_request_requires_live_claim_and_atomic_revision() {
    let mut l = Ledger::default();
    let (b, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 4)
        .unwrap();
    let r = requested(&e);
    assert_eq!(
        l.navigate(&b, b.path.clone(), b.managed.clone(), 4)
            .unwrap(),
        (b.clone(), vec![])
    );
    assert_eq!(
        l.navigate(&b, b.path.clone(), b.managed.clone(), 5),
        Err(Reject::Stale)
    );
    assert_eq!(l.accept_prepared(&r, 4, 5), Err(Reject::Stale));
    assert!(!l.claim_request(&r, 5));
    claim(&mut l, &r);
    assert_eq!(l.accept_prepared(&r, 5, 6), Err(Reject::Stale));
    assert_eq!(l.accept_prepared(&r, 4, 3), Err(Reject::Invalid));
    let a = l.accept_prepared(&r, 4, 5).unwrap();
    assert_ne!(a, b);
    assert_eq!(
        l.opened(&r, 5).unwrap(),
        Some(Lifecycle::Opened {
            request: r.clone(),
            revision: 5
        })
    );
    assert_eq!(l.opened(&r, 5).unwrap(), None);
    assert_eq!(l.accept_prepared(&r, 4, 5), Err(Reject::Stale));
    assert_eq!(
        l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed),
        vec![closed(&r, true, CloseReason::Dismissed)]
    );
    assert!(
        l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed)
            .is_empty()
    );
}
#[test]
fn undelivered_no_sink_or_replacement_has_no_close_callback() {
    let mut l = Ledger::default();
    let (a, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let old = requested(&e);
    let (b, e) = l
        .begin(owner(1), Placement::Control, "other".into(), true, 1)
        .unwrap();
    let new = requested(&e);
    assert_eq!(e.len(), 1);
    assert_ne!(a.gesture, b.gesture);
    assert!(!l.claim_request(&old, 1));
    assert_eq!(
        l.cancel_request(&new, CloseReason::Rejected).unwrap(),
        (None, vec![])
    );
    assert!(!l.claim_request(&new, 1));
}
#[test]
fn nested_aba_and_reverse_retirement() {
    let mut l = Ledger::default();
    let (_, e) = l
        .begin(
            owner(1),
            Placement::QuickAccess("placement".into()),
            "root".into(),
            true,
            1,
        )
        .unwrap();
    let r = requested(&e);
    let root = open(&mut l, &r, 2);
    let (_, e) = nav(&mut l, &root, &["root", "A"], &[true, true], 2);
    let ra = requested(&e);
    let a = open(&mut l, &ra, 3);
    let (b, e) = nav(&mut l, &a, &["root", "B"], &[true, true], 3);
    let rb = requested(&e);
    assert_eq!(e[0], closed(&ra, true, CloseReason::BranchChanged));
    claim(&mut l, &rb);
    assert_eq!(
        l.navigate(&a, path(&["root", "A", "stale"]), vec![true, true, true], 3),
        Err(Reject::Stale)
    );
    let (back, e) = nav(&mut l, &b, &["root", "A"], &[true, true], 3);
    let anew = requested(&e);
    assert_eq!(e[0], closed(&rb, false, CloseReason::BranchChanged));
    assert_ne!(ra.id, anew.id);
    assert_ne!(ra.branch.serial, anew.branch.serial);
    assert_eq!(a.gesture, back.gesture);
    assert_eq!(l.accept_prepared(&rb, 3, 4), Err(Reject::Stale));
    let _ = open(&mut l, &anew, 4);
    assert_eq!(
        l.dismiss(&root.owner, root.gesture, CloseReason::Dismissed),
        vec![
            closed(&anew, true, CloseReason::Dismissed),
            closed(&r, true, CloseReason::Dismissed)
        ]
    );
}
#[test]
fn nested_reject_restores_only_authorized_parent_and_new_fence() {
    let mut l = Ledger::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    let root = open(&mut l, &r, 2);
    let (child, e) = nav(&mut l, &root, &["root", "dyn"], &[true, true], 2);
    let req = requested(&e);
    claim(&mut l, &req);
    let (parent, e) = l.cancel_request(&req, CloseReason::Rejected).unwrap();
    let parent = parent.unwrap();
    assert_eq!(parent.path, root.path);
    assert_ne!(parent.serial, root.serial);
    assert_eq!(e, vec![closed(&req, false, CloseReason::Rejected)]);
    assert_eq!(
        l.cancel_request(&req, CloseReason::Rejected),
        Err(Reject::Stale)
    );
    assert_eq!(
        l.navigate(&child, path(&["root", "dyn2"]), vec![true, true], 2),
        Err(Reject::Stale)
    );
    let (_, e) = nav(&mut l, &parent, &["root", "dyn"], &[true, true], 2);
    let req2 = requested(&e);
    claim(&mut l, &req2);
    let _ = l.accept_prepared(&req2, 2, 3).unwrap();
    let (_, e) = l.cancel_request(&req2, CloseReason::Invalidated).unwrap();
    assert_eq!(e, vec![closed(&req2, false, CloseReason::Invalidated)]);
    assert_eq!(l.opened(&req2, 3), Err(Reject::Stale));
    assert_eq!(
        l.dismiss(&root.owner, root.gesture, CloseReason::Dismissed),
        vec![closed(&r, true, CloseReason::Dismissed)]
    );
}
#[test]
fn reconcile_retires_pending_accepted_and_changed_declarations_immediately() {
    for accepted in [false, true] {
        let mut l = Ledger::default();
        let (b, e) = l
            .begin(owner(1), Placement::Control, "root".into(), true, 7)
            .unwrap();
        let r = requested(&e);
        claim(&mut l, &r);
        let b = if accepted {
            l.accept_prepared(&r, 7, 8).unwrap()
        } else {
            b
        };
        assert_eq!(
            l.reconcile(
                &b.owner,
                &b.placement,
                &b.path,
                &b.managed,
                b.model_revision + 1,
                true
            ),
            (None, vec![closed(&r, false, CloseReason::Invalidated)])
        );
        assert_eq!(l.opened(&r, 8), Err(Reject::Stale));
    }
    let mut l = Ledger::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    let b = open(&mut l, &r, 2);
    let (new, e) = l.reconcile(&b.owner, &b.placement, &b.path, &b.managed, 3, true);
    assert!(e.is_empty());
    let new = new.unwrap();
    assert_eq!(
        l.navigate(&b, b.path.clone(), b.managed.clone(), 3),
        Err(Reject::Stale)
    );
    assert_eq!(
        l.reconcile(&new.owner, &new.placement, &new.path, &[false], 3, true),
        (None, vec![closed(&r, true, CloseReason::Invalidated)])
    );
}
#[test]
fn same_model_new_gui_and_scope_placement_ineligibility() {
    for kind in 0..3 {
        let mut l = Ledger::default();
        let (b, e) = l
            .begin(
                owner(1),
                Placement::QuickAccess("p1".into()),
                "root".into(),
                true,
                9,
            )
            .unwrap();
        let r = requested(&e);
        claim(&mut l, &r);
        let mut o = b.owner.clone();
        let mut placement = b.placement.clone();
        if kind == 0 {
            o.gui_scope = 2
        }
        if kind == 1 {
            placement = Placement::QuickAccess("p2".into())
        }
        assert_eq!(
            l.reconcile(&o, &placement, &b.path, &b.managed, 9, kind != 2),
            (None, vec![closed(&r, false, CloseReason::Invalidated)])
        );
        assert_eq!(l.accept_prepared(&r, 9, 10), Err(Reject::Stale));
    }
}
#[test]
fn identity_exhaustion_and_invalid_path_are_atomic() {
    let mut l = Ledger::default();
    let (b, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 2)
        .unwrap();
    let r = requested(&e);
    claim(&mut l, &r);
    assert_eq!(
        l.navigate(&b, path(&["root", "root"]), vec![true, true], 2),
        Err(Reject::Invalid)
    );
    l.last_id = u64::MAX - 1;
    assert_eq!(
        l.begin(owner(1), Placement::Control, "replacement".into(), true, 2),
        Err(Reject::Exhausted)
    );
    assert!(l.validate_resolution(&r, 2).is_ok());
    assert_eq!(l.last_id, u64::MAX - 1);
}
fn fifo_open(
    l: &mut Ledger,
    q: &mut EffectFifo,
    e: Vec<Lifecycle>,
    r: &Request,
    accepted_revision: u64,
) -> Branch {
    q.enqueue(l, &e).unwrap();
    assert!(q.begin_drain());
    assert_eq!(q.pop(), Some(Lifecycle::Requested(r.clone())));
    assert!(q.claim_request(l, r, r.revision));
    let b = l.accept_prepared(r, r.revision, accepted_revision).unwrap();
    let opened = l.opened(r, accepted_revision).unwrap().unwrap();
    q.enqueue(l, &[opened.clone()]).unwrap();
    assert_eq!(q.pop(), Some(opened));
    assert!(q.claim_opened(l, r, accepted_revision, accepted_revision));
    assert!(q.pop().is_none());
    q.end_drain().unwrap();
    b
}
#[test]
fn close_handler_reentrancy_drops_queued_replacement_request() {
    let mut l = Ledger::default();
    let mut q = EffectFifo::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "A".into(), true, 1)
        .unwrap();
    let a = requested(&e);
    let _ = fifo_open(&mut l, &mut q, e, &a, 1);
    let (_, e) = l
        .begin(owner(1), Placement::Control, "B".into(), true, 1)
        .unwrap();
    let b = requested(&e);
    q.enqueue(&l, &e).unwrap();
    assert!(q.begin_drain());
    let close = closed(&a, true, CloseReason::Replaced);
    assert_eq!(q.pop(), Some(close.clone()));
    assert!(q.claim_closed(&close));
    // OnCloseUp opens C and further replacements, all without nested drain.
    let (_, e) = l
        .begin(owner(1), Placement::Control, "C".into(), true, 1)
        .unwrap();
    let c = requested(&e);
    q.enqueue(&l, &e).unwrap();
    assert!(!q.begin_drain());
    assert!(!l.claim_request(&b, 1));
    assert_eq!(q.pop(), Some(Lifecycle::Requested(c.clone())));
    assert!(q.claim_request(&mut l, &c, 1));
    assert!(q.pop().is_none());
    q.end_drain().unwrap();
}
#[test]
fn request_handler_reimport_and_stale_open_effect_no_callback_after_death() {
    let mut l = Ledger::default();
    let mut q = EffectFifo::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "A".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    q.enqueue(&l, &e).unwrap();
    assert!(q.begin_drain());
    assert_eq!(q.pop(), Some(Lifecycle::Requested(r.clone())));
    assert!(q.claim_request(&mut l, &r, 1));
    let (_, e) = l
        .begin(owner(2), Placement::Control, "new".into(), true, 1)
        .unwrap();
    let s = requested(&e);
    q.enqueue(&l, &e).unwrap();
    assert_eq!(l.validate_resolution(&r, 1), Err(Reject::Stale));
    let close = closed(&r, false, CloseReason::Replaced);
    assert_eq!(q.pop(), Some(close.clone()));
    assert!(q.claim_closed(&close));
    assert_eq!(q.pop(), Some(Lifecycle::Requested(s.clone())));
    assert!(q.claim_request(&mut l, &s, 1));
    let b = l.accept_prepared(&s, 1, 1).unwrap();
    let opened = l.opened(&s, 1).unwrap().unwrap();
    q.enqueue(&l, &[opened]).unwrap();
    let e = l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed);
    q.enqueue(&l, &e).unwrap();
    // The now-stale Opened effect is compacted. Delivered source Closed survives.
    let dead_close = closed(&s, true, CloseReason::Dismissed);
    assert_eq!(q.pop(), Some(dead_close.clone()));
    assert!(!q.skip_volatile(&dead_close));
    q.kill(&mut l);
    assert!(!q.begin_drain());
    assert!(q.pop().is_none());
    assert!(!l.claim_request(&s, 1));
    assert!(q.close_credits.is_empty());
}
#[test]
fn unclaimed_no_sink_uses_no_credit_and_stale_effect_is_never_delivered() {
    let mut l = Ledger::default();
    let mut q = EffectFifo::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    q.enqueue(&l, &e).unwrap();
    assert!(q.begin_drain());
    let requested_event = q.pop().unwrap();
    assert!(q.skip_volatile(&requested_event));
    assert!(q.close_credits.is_empty());
    let (_, e) = l.cancel_request(&r, CloseReason::Rejected).unwrap();
    assert!(e.is_empty());
    q.enqueue(&l, &e).unwrap();
    assert!(q.pop().is_none());
    q.end_drain().unwrap();
}
#[test]
fn many_reentrant_replacements_coalesce_only_undelivered_effects_and_keep_all_closes() {
    let mut l = Ledger::default();
    let mut q = EffectFifo::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    let mut b = fifo_open(&mut l, &mut q, e, &r, 1);
    let mut requests = vec![r];
    for i in 1..MAX_CLOSE_CREDITS {
        let mut path = b.path.clone();
        path.push(format!("level{i}"));
        let mut managed = b.managed.clone();
        managed.push(true);
        let (_, e) = l.navigate(&b, path, managed, 1).unwrap();
        let r = requested(&e);
        b = fifo_open(&mut l, &mut q, e, &r, 1);
        requests.push(r);
    }
    assert_eq!(q.close_credits.len(), MAX_CLOSE_CREDITS);
    let (_, e) = l
        .begin(owner(1), Placement::Control, "next".into(), true, 1)
        .unwrap();
    q.enqueue(&l, &e).unwrap();
    assert_eq!(q.pending.len(), MAX_CLOSE_CREDITS + 1);
    assert!(q.begin_drain());
    let first = closed(requests.last().unwrap(), true, CloseReason::Replaced);
    assert_eq!(q.pop(), Some(first.clone()));
    assert!(q.claim_closed(&first));
    let mut last = None;
    for i in 0..10_000 {
        let (_, e) = l
            .begin(
                owner(1),
                Placement::Control,
                format!("replacement{i}"),
                true,
                1,
            )
            .unwrap();
        last = Some(requested(&e));
        q.enqueue(&l, &e).unwrap();
        assert_eq!(q.pending.len(), MAX_CLOSE_CREDITS);
        assert!(!q.begin_drain());
    }
    // Original claimed closes are never coalesced or dropped, FIFO reverse path.
    for r in requests.iter().rev().skip(1) {
        let close = closed(r, true, CloseReason::Replaced);
        assert_eq!(q.pop(), Some(close.clone()));
        assert!(q.claim_closed(&close));
    }
    assert!(q.close_credits.is_empty());
    let last = last.unwrap();
    assert_eq!(q.pop(), Some(Lifecycle::Requested(last.clone())));
    assert!(q.claim_request(&mut l, &last, 1));
    assert!(q.pop().is_none());
    q.end_drain().unwrap();
}
#[test]
fn invalid_admission_is_atomic_and_cannot_drop_claimed_closed() {
    let mut l = Ledger::default();
    let mut q = EffectFifo::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    let b = fifo_open(&mut l, &mut q, e, &r, 1);
    let e = l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed);
    q.enqueue(&l, &e).unwrap();
    let prior = q.pending.clone();
    // Duplicate/forged close is refused without changing the pending batch.
    assert_eq!(q.enqueue(&l, &e), Err(Reject::Invalid));
    assert_eq!(q.pending, prior);
    assert_eq!(q.close_credits.len(), 1);
    let oversized = vec![Lifecycle::Requested(r.clone()); MAX_EFFECTS + 1];
    assert_eq!(q.enqueue(&l, &oversized), Err(Reject::Exhausted));
    assert_eq!(q.pending, prior);
    assert!(q.begin_drain());
    let close = q.pop().unwrap();
    assert_eq!(q.end_drain(), Err(Reject::Invalid));
    assert!(q.claim_closed(&close));
    assert!(!q.claim_closed(&close));
    q.end_drain().unwrap();
    assert!(q.close_credits.is_empty());
}
#[test]
fn externally_referenced_transient_descendants_are_refused() {
    let outside = path(&["root", "static"]);
    let old = path(&["old", "stableWithin"]);
    assert_eq!(
        validate_transient_membership(
            &outside,
            &old,
            &path(&["stableWithin", "new"]),
            &path(&["root", "static"])
        ),
        Ok(())
    );
    for refs in [path(&["old"]), path(&["stableWithin"]), path(&["new"])] {
        assert_eq!(
            validate_transient_membership(&outside, &old, &path(&["stableWithin", "new"]), &refs),
            Err(Reject::Invalid)
        );
    }
    assert_eq!(
        validate_transient_membership(&outside, &old, &path(&["static"]), &[]),
        Err(Reject::Invalid)
    );
    assert_eq!(
        validate_transient_membership(&outside, &old, &path(&["duplicate", "duplicate"]), &[]),
        Err(Reject::Invalid)
    );
}

#[test]
fn deactivation_root_handler_failure_and_cancel_at_identity_exhaustion() {
    let mut l = Ledger::default();
    let (root, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    claim(&mut l, &r);
    assert_eq!(
        l.dismiss(&root.owner, root.gesture, CloseReason::Deactivated),
        vec![closed(&r, false, CloseReason::Deactivated)]
    );
    assert_eq!(l.validate_resolution(&r, 1), Err(Reject::Stale));
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    claim(&mut l, &r);
    assert_eq!(
        l.cancel_request(&r, CloseReason::Rejected).unwrap(),
        (None, vec![closed(&r, false, CloseReason::Rejected)])
    );
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    let root = open(&mut l, &r, 2);
    let (_, e) = nav(&mut l, &root, &["root", "child"], &[true, true], 2);
    let child = requested(&e);
    claim(&mut l, &child);
    l.last_id = u64::MAX;
    assert_eq!(
        l.cancel_request(&child, CloseReason::Rejected).unwrap(),
        (
            None,
            vec![
                closed(&child, false, CloseReason::Invalidated),
                closed(&r, true, CloseReason::Invalidated)
            ]
        )
    );
    assert!(
        l.dismiss(&root.owner, root.gesture, CloseReason::Dismissed)
            .is_empty()
    );
}
#[test]
fn delayed_opened_ancestor_claim_only_while_actual_logical_ancestor_live() {
    let mut l = Ledger::default();
    let (_, e) = l
        .begin(owner(1), Placement::Control, "root".into(), true, 1)
        .unwrap();
    let r = requested(&e);
    claim(&mut l, &r);
    let root = l.accept_prepared(&r, 1, 2).unwrap();
    let event = l.opened(&r, 2).unwrap().unwrap();
    let (_, e) = nav(&mut l, &root, &["root", "child"], &[true, true], 2);
    let child = requested(&e);
    let b = open(&mut l, &child, 3);
    assert_eq!(
        event,
        Lifecycle::Opened {
            request: r.clone(),
            revision: 2
        }
    );
    assert!(l.claim_opened(&r, 2, 3));
    assert!(!l.claim_opened(&r, 2, 3));
    assert_eq!(
        l.dismiss(&b.owner, b.gesture, CloseReason::Dismissed),
        vec![
            closed(&child, true, CloseReason::Dismissed),
            closed(&r, true, CloseReason::Dismissed)
        ]
    );
    assert!(!l.claim_opened(&r, 2, 3));
}
