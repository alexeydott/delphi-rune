// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::*;

fn row(id: &str, parent: Option<&str>, label: &str, expanded: bool, children: Children) -> Node {
    let has_children = !matches!(&children, Children::Leaf);
    Node {
        key: id.into(),
        parent: parent.map(str::to_owned),
        label: label.into(),
        enabled: true,
        has_children,
        expanded,
        children,
    }
}

fn base() -> Snapshot {
    Snapshot {
        nodes: vec![
            row("branch.a", None, "Duplicate", true, Children::Complete),
            row("branch.b", None, "Duplicate", false, Children::Unloaded),
            row(
                "i:9223372036854775807",
                Some("branch.a"),
                "Same",
                false,
                Children::Leaf,
            ),
            row("s:東京😀", Some("branch.a"), "Same", false, Children::Leaf),
            row("empty", None, "Empty branch", false, Children::Complete),
        ],
        selection: Selection::Key("s:東京😀".into()),
    }
}

fn selected(model: &Model) -> Option<&str> {
    model.snapshot().selected.as_deref()
}

fn own() -> Model {
    Model::install(10, base()).unwrap()
}

fn scope(token: u64) -> Scope {
    Scope {
        interactive: true,
        token,
    }
}

#[test]
fn tree_owner_hierarchy_is_parent_first_but_visible_order_is_depth_first_and_keyed() {
    let model = own();
    let r = model.snapshot();
    // Input contains the second root before descendants of the first root.
    let actual: Vec<_> = r.visible.iter().map(|i| r.nodes[*i].key.as_str()).collect();
    assert_eq!(
        actual,
        [
            "branch.a",
            "i:9223372036854775807",
            "s:東京😀",
            "branch.b",
            "empty"
        ]
    );
    assert_eq!(r.roots, [0, 1, 4]);
    assert_eq!(r.children[0], [2, 3]);
    assert_eq!(r.depths, [0, 0, 1, 1, 0]);
    assert_eq!(selected(&model), Some("s:東京😀"));
    assert!(r.node("branch.b").unwrap().has_children);
    assert!(r.children[1].is_empty());
    assert!(
        r.node("empty").unwrap().has_children,
        "empty complete folder is still a branch"
    );
}

#[test]
fn tree_owner_replacement_retains_stable_occurrence_selection_or_clears_only_if_ineligible() {
    let mut model = own();
    let v1 = model.version();
    let before = model.snapshot().clone();
    let mut next = base();
    next.selection = Selection::Keep;
    next.nodes.swap(2, 3); // duplicate captions, stable occurrence ID wins
    next.nodes[2].parent = Some("empty".into()); // invalid parent-before-child initially
    let bad = model.replace(v1, next.clone());
    assert_eq!(bad, Err(INVALID_SCHEMA));
    assert!(Arc::ptr_eq(model.snapshot(), &before));
    let moved = next.nodes.remove(2);
    next.nodes.push(moved); // same occurrence reparented, now parent precedes it
    next.nodes[3].expanded = true; // empty branch is now opened
    let v2 = model.replace(v1, next.clone()).unwrap().version;
    assert_eq!(v2.revision, 2);
    assert_eq!(selected(&model), Some("s:東京😀"));
    assert_eq!(
        model.snapshot().node("s:東京😀").unwrap().parent.as_deref(),
        Some("empty")
    );
    assert_eq!(
        before.node("s:東京😀").unwrap().parent.as_deref(),
        Some("branch.a")
    );
    next.nodes[3].expanded = false; // selected child no longer visible
    let v3 = model.replace(v2, next.clone()).unwrap().version;
    assert_eq!(selected(&model), None);
    next.selection = Selection::Key("s:東京😀".into());
    let old = model.snapshot().clone();
    assert_eq!(model.replace(v3, next.clone()), Err(INVALID_SCHEMA));
    assert!(Arc::ptr_eq(model.snapshot(), &old));
    next.nodes[3].expanded = true;
    next.nodes.last_mut().unwrap().enabled = false;
    assert_eq!(model.replace(v3, next), Err(INVALID_SCHEMA));
    assert!(Arc::ptr_eq(model.snapshot(), &old));
}

#[test]
fn tree_owner_invalid_structure_and_branch_metadata_are_atomic() {
    let mut model = own();
    let version = model.version();
    let old = model.snapshot().clone();
    let mut cases = Vec::new();

    let mut s = base();
    s.nodes.push(s.nodes[0].clone());
    cases.push(s);
    let mut s = base();
    s.nodes[2].parent = Some("missing".into());
    cases.push(s);
    let mut s = base();
    s.nodes[0].parent = Some("branch.a".into());
    cases.push(s);
    let mut s = base();
    s.nodes[0].parent = Some("s:東京😀".into());
    cases.push(s); // cycle via its own later child
    let mut s = base();
    s.nodes[1].has_children = false;
    cases.push(s);
    let mut s = base();
    s.nodes[3].expanded = true;
    cases.push(s);
    let mut s = base();
    s.nodes[0].children = Children::Leaf;
    s.nodes[0].has_children = false;
    s.nodes[0].expanded = false;
    cases.push(s);
    let mut s = base();
    s.nodes[0].children = Children::Unloaded;
    s.nodes[0].expanded = false;
    cases.push(s);
    let mut s = base();
    s.nodes[1].expanded = true;
    cases.push(s); // unloaded may not be expanded without explicit loading
    let mut s = base();
    s.nodes[0].children = Children::Loading {
        request: "req".into(),
        continuation: None,
    };
    cases.push(s);
    let mut s = base();
    s.nodes[0].children = Children::Partial {
        continuation: "".into(),
    };
    cases.push(s);
    let mut s = base();
    s.nodes[1].children = Children::Loading {
        request: "req".into(),
        continuation: None,
    };
    s.nodes[4].children = Children::Loading {
        request: "req".into(),
        continuation: None,
    };
    cases.push(s);
    let mut s = base();
    s.nodes[1].children = Children::Loading {
        request: "req".into(),
        continuation: Some("\0".into()),
    };
    cases.push(s);
    let mut s = base();
    s.nodes[1].label = "bad\nline".into();
    cases.push(s);
    let mut s = base();
    s.nodes[1].key = "bad\0id".into();
    cases.push(s);
    let mut s = base();
    s.selection = Selection::Key("missing".into());
    cases.push(s);
    for s in cases {
        assert!(model.replace(version, s).is_err());
        assert_eq!(model.version(), version);
        assert!(Arc::ptr_eq(model.snapshot(), &old));
    }
}

#[test]
fn tree_owner_bounded_nodes_depth_and_encoded_bytes() {
    let mut model = own();
    let version = model.version();
    let old = model.snapshot().clone();
    let roots = |count| Snapshot {
        nodes: (0..count)
            .map(|i| row(&format!("r{i}"), None, "", false, Children::Leaf))
            .collect(),
        selection: Selection::Clear,
    };
    assert_eq!(
        model.replace(version, roots(MAX_NODES + 1)),
        Err(OUT_OF_RANGE)
    );
    let chain = |edges| {
        let nodes = (0..=edges)
            .map(|i| {
                let id = format!("chain.{i}");
                let parent = (i != 0).then(|| format!("chain.{}", i - 1));
                row(
                    &id,
                    parent.as_deref(),
                    "",
                    i < edges,
                    if i < edges {
                        Children::Complete
                    } else {
                        Children::Leaf
                    },
                )
            })
            .collect();
        Snapshot {
            nodes,
            selection: Selection::Clear,
        }
    };
    assert_eq!(
        model.replace(version, chain(MAX_DEPTH + 1)),
        Err(OUT_OF_RANGE)
    );
    let mut big = roots(700);
    for n in &mut big.nodes {
        n.label = "\u{0001}".repeat(4096); // each char costs a 6-byte JSON escape
    }
    assert_eq!(model.replace(version, big), Err(OUT_OF_RANGE));
    assert!(Arc::ptr_eq(model.snapshot(), &old));
    let v2 = model.replace(version, chain(MAX_DEPTH)).unwrap().version;
    assert_eq!(model.snapshot().visible.len(), MAX_DEPTH + 1);
    let _v3 = model.replace(v2, roots(MAX_NODES)).unwrap().version;
    assert_eq!(model.snapshot().nodes.len(), MAX_NODES);
}

#[test]
fn tree_owner_proposal_select_expand_is_atomic_and_inert_until_owner_cas() {
    let mut model = own();
    let version = model.version();
    let old = model.snapshot().clone();
    let p = Proposal::from_action(
        &model,
        version,
        7,
        scope(7),
        Action::SelectExpand {
            key: "branch.b".into(),
            open: true,
        },
    )
    .unwrap();
    assert_eq!(p.version, version);
    assert_eq!(p.scope, 7);
    assert!(matches!(p.action, Action::SelectExpand { open: true, .. }));
    assert!(Arc::ptr_eq(model.snapshot(), &old));
    assert_eq!(selected(&model), Some("s:東京😀"));
    assert!(!model.snapshot().node("branch.b").unwrap().expanded);

    // No fake "More" or unloaded child may be selected.
    assert_eq!(
        Proposal::from_action(
            &model,
            version,
            7,
            scope(7),
            Action::Select {
                key: "more.branch.b".into()
            }
        )
        .unwrap_err(),
        UNKNOWN_CONTROL
    );
    let mut s = base();
    s.nodes[1].children = Children::Loading {
        request: "req.initial".into(),
        continuation: None,
    };
    s.nodes[1].expanded = true;
    s.selection = Selection::Key("branch.b".into());
    let v2 = model.replace(version, s).unwrap().version;
    assert_eq!(selected(&model), Some("branch.b"));
    assert!(model.snapshot().node("branch.b").unwrap().expanded);
    assert!(model.snapshot().children[1].is_empty());
    assert_eq!(
        Proposal::from_action(
            &model,
            version,
            7,
            scope(7),
            Action::SelectExpand {
                key: "branch.b".into(),
                open: true
            }
        )
        .unwrap_err(),
        STALE
    );
    assert!(
        Proposal::from_action(
            &model,
            v2,
            7,
            scope(7),
            Action::Expand {
                key: "branch.b".into(),
                open: true
            }
        )
        .is_err(),
        "same expansion not requested twice"
    );
}

#[test]
fn tree_owner_lazy_page_receipts_fence_out_of_order_and_invalid_completion() {
    let mut model = own();
    let mut loading = base();
    loading.nodes[1].children = Children::Loading {
        request: "initial".into(),
        continuation: None,
    };
    loading.nodes[1].expanded = true;
    let v2 = model
        .replace(model.version(), loading.clone())
        .unwrap()
        .version;
    let first = model.pending_page("branch.b").unwrap();
    assert_eq!(first.expected, v2);
    let before = model.snapshot().clone();
    let mut wrong = first.clone();
    wrong.request = "another".into();
    let mut partial = base();
    partial.nodes[1].children = Children::Partial {
        continuation: "page.next".into(),
    };
    partial.nodes[1].expanded = true;
    partial.nodes.push(row(
        "first.real",
        Some("branch.b"),
        "Loaded",
        false,
        Children::Leaf,
    ));
    assert_eq!(model.complete_page(&wrong, partial.clone()), Err(STALE));
    assert_eq!(model.complete_page(&first, loading), Err(INVALID_SCHEMA));
    assert!(Arc::ptr_eq(model.snapshot(), &before));
    let v3 = model
        .complete_page(&first, partial.clone())
        .unwrap()
        .version;
    assert!(model.snapshot().reachable("first.real"));
    assert_eq!(model.complete_page(&first, partial.clone()), Err(STALE));

    let p = Proposal::from_action(
        &model,
        v3,
        7,
        scope(7),
        Action::MoreChildren {
            parent: "branch.b".into(),
            continuation: "page.next".into(),
        },
    )
    .unwrap();
    assert!(matches!(p.action, Action::MoreChildren { .. }));
    assert!(Proposal::from_action(
        &model,
        v3,
        7,
        scope(7),
        Action::MoreChildren {
            parent: "branch.b".into(),
            continuation: "obsolete".into()
        }
    )
    .is_err());
    let mut next_loading = partial.clone();
    next_loading.nodes[1].children = Children::Loading {
        request: "second".into(),
        continuation: Some("page.next".into()),
    };
    let v4 = model.replace(v3, next_loading.clone()).unwrap().version;
    let second = model.pending_page("branch.b").unwrap();
    assert_eq!(second.expected, v4);
    assert!(Proposal::from_action(
        &model,
        v4,
        7,
        scope(7),
        Action::MoreChildren {
            parent: "branch.b".into(),
            continuation: "page.next".into()
        }
    )
    .is_err());
    assert_eq!(
        model.complete_page(&second, partial.clone()),
        Err(INVALID_SCHEMA),
        "successful paging must advance or finish the continuation"
    );
    // A later source decision collapses the branch; old asynchronous approval
    // may not reopen/repopulate the presentation with its stale snapshot.
    next_loading.nodes[1].expanded = false;
    assert_eq!(model.replace(v4, next_loading.clone()), Err(INVALID_SCHEMA));
    model
        .prepare_pending(&mut next_loading, &second, PendingDecision::Cancel)
        .unwrap();
    assert!(
        matches!(&next_loading.nodes[1].children, Children::Partial { continuation } if continuation=="page.next")
    );
    let retired = model.replace(v4, next_loading).unwrap();
    assert_eq!(retired.retired, vec![second.clone()]);
    let v5 = retired.version;
    let mut finished = partial;
    finished.nodes[1].children = Children::Complete;
    finished.nodes.push(row(
        "second.real",
        Some("branch.b"),
        "Loaded",
        false,
        Children::Leaf,
    ));
    assert_eq!(model.complete_page(&second, finished.clone()), Err(STALE));
    assert_eq!(model.version(), v5);
    assert!(!model.snapshot().node("branch.b").unwrap().expanded);
    // Cancellation removes the pending marker rather than advertising work
    // that can never complete. The detached second response remains stale.
    assert_eq!(model.pending_page("branch.b"), Err(INVALID_SCHEMA));
    // A new owner-issued request makes a fresh detached result eligible;
    // source updates are valid even while the branch/control is not visible.
    let mut restart = base();
    restart.nodes[1].children = Children::Loading {
        request: "third".into(),
        continuation: Some("page.next".into()),
    };
    restart.nodes[1].expanded = false;
    restart.nodes.push(row(
        "first.real",
        Some("branch.b"),
        "Loaded",
        false,
        Children::Leaf,
    ));
    let v6 = model.replace(v5, restart).unwrap().version;
    let now = model.pending_page("branch.b").unwrap();
    assert_eq!(now.expected, v6);
    assert_ne!(now.request, second.request);
    finished.nodes[1].expanded = false;
    finished.nodes.last_mut().unwrap().label = "Freshly fetched".into();
    let done = model.complete_page(&now, finished).unwrap();
    assert!(
        done.retired.is_empty(),
        "successful work must not be cancelled"
    );
    assert!(model.snapshot().node("second.real").is_some());
    assert!(!model.snapshot().reachable("second.real"));
}

#[test]
fn tree_owner_scope_fences_visibility_disabled_and_branch_reachability() {
    let mut model = own();
    let version = model.version();
    let select = || Action::Select {
        key: "s:東京😀".into(),
    };
    assert_eq!(
        Proposal::from_action(&model, version, 5, scope(6), select()).unwrap_err(),
        STALE
    );
    assert_eq!(
        Proposal::from_action(
            &model,
            version,
            5,
            Scope {
                interactive: false,
                token: 5
            },
            select()
        )
        .unwrap_err(),
        STALE
    );
    assert!(Proposal::from_action(&model, version, 5, scope(5), select()).is_ok());
    let old = model.snapshot().clone();
    let mut next = base();
    next.selection = Selection::Keep;
    next.nodes[0].expanded = false;
    let v2 = model.replace(version, next.clone()).unwrap().version;
    assert_eq!(selected(&model), None);
    assert!(!model.snapshot().reachable("s:東京😀"));
    assert_eq!(
        Proposal::from_action(&model, v2, 6, scope(6), select()).unwrap_err(),
        STALE
    );
    next.nodes[0].expanded = true;
    next.nodes[3].enabled = false;
    let v3 = model.replace(v2, next).unwrap().version;
    assert_eq!(
        Proposal::from_action(&model, v3, 6, scope(6), select()).unwrap_err(),
        STALE
    );
    assert!(old.reachable("s:東京😀"));
}

#[test]
fn tree_owner_same_display_aba_generation_and_revision_exhaustion() {
    let mut model = own();
    let v1 = model.version();
    let v2 = model.replace(v1, base()).unwrap().version;
    assert_ne!(v1, v2);
    assert_eq!(
        Proposal::from_action(
            &model,
            v1,
            1,
            scope(1),
            Action::Open {
                key: "s:東京😀".into()
            }
        )
        .unwrap_err(),
        STALE
    );
    let other = Model::install(11, base()).unwrap();
    assert_eq!(other.version().revision, v1.revision);
    assert_eq!(
        Proposal::from_action(
            &other,
            v1,
            1,
            scope(1),
            Action::Open {
                key: "s:東京😀".into()
            }
        )
        .unwrap_err(),
        STALE
    );
    assert_eq!(Model::install(0, base()).unwrap_err(), INVALID_SCHEMA);
    model.version.revision = u64::MAX;
    let before = model.snapshot().clone();
    assert_eq!(model.replace(model.version(), base()), Err(OUT_OF_RANGE));
    assert!(Arc::ptr_eq(model.snapshot(), &before));
}

#[test]
fn tree_owner_active_request_identity_cannot_move_or_change_continuation() {
    let mut model = own();
    let mut loading = base();
    loading.nodes[1].children = Children::Loading {
        request: "active".into(),
        continuation: None,
    };
    loading.nodes[1].expanded = true;
    let version = model
        .replace(model.version(), loading.clone())
        .unwrap()
        .version;
    let original = model.pending_page("branch.b").unwrap();
    let before = model.snapshot().clone();

    let mut changed = loading.clone();
    changed.nodes[1].children = Children::Loading {
        request: "active".into(),
        continuation: Some("different".into()),
    };
    assert_eq!(model.replace(version, changed), Err(INVALID_SCHEMA));
    let mut moved = base();
    moved.nodes[4].children = Children::Loading {
        request: "active".into(),
        continuation: None,
    };
    assert_eq!(model.replace(version, moved), Err(INVALID_SCHEMA));
    assert!(Arc::ptr_eq(model.snapshot(), &before));
    assert_eq!(model.version(), version);
    assert_eq!(model.pending_page("branch.b").unwrap(), original);

    // An unrelated selection or label update cannot publish a permanently
    // stale Loading. The old receipt remains valid after the rejected CAS.
    loading.nodes[0].label = "Unrelated update".into();
    loading.selection = Selection::Clear;
    assert_eq!(model.replace(version, loading.clone()), Err(INVALID_SCHEMA));
    assert_eq!(model.pending_page("branch.b").unwrap(), original);
    assert_eq!(
        model.prepare_pending(&mut loading, &original, PendingDecision::Reissue("active")),
        Err(INVALID_SCHEMA)
    );
    model
        .prepare_pending(&mut loading, &original, PendingDecision::Reissue("fresh"))
        .unwrap();
    let next = model.replace(version, loading).unwrap();
    assert_eq!(next.version.revision, version.revision + 1);
    assert_eq!(next.retired, vec![original.clone()]);
    let reissued = model.pending_page("branch.b").unwrap();
    assert_eq!(reissued.expected, next.version);
    assert_eq!(reissued.request, "fresh");
    let mut fresh = base();
    fresh.nodes[1].children = Children::Complete;
    fresh.nodes[1].expanded = true;
    assert_eq!(model.complete_page(&original, fresh.clone()), Err(STALE));
    assert!(model
        .complete_page(&reissued, fresh)
        .unwrap()
        .retired
        .is_empty());
}

#[test]
fn tree_parallel_full_snapshot_requests_retire_or_reissue_without_losing_loaded_children() {
    // Exercise each possible first completion rather than depending on hash iteration.
    for second_finishes_first in [false, true] {
        let mut s = base();
        s.nodes[1].expanded = true; // initial request without loaded children
        s.nodes[1].children = Children::Loading {
            request: "ra".into(),
            continuation: None,
        };
        s.nodes[4].expanded = true; // next page, with a child already loaded
        s.nodes[4].children = Children::Loading {
            request: "rb".into(),
            continuation: Some("p2".into()),
        };
        s.nodes
            .push(row("kept", Some("empty"), "Kept", false, Children::Leaf));
        let mut m = Model::install(901, s.clone()).unwrap();
        let a = m.pending_page("branch.b").unwrap();
        let b = m.pending_page("empty").unwrap();
        let (winner, loser, wi, li) = if second_finishes_first {
            (&b, &a, 4, 1)
        } else {
            (&a, &b, 1, 4)
        };
        let mut done = s.clone();
        done.nodes[wi].children = Children::Complete;
        done.selection = Selection::Key(winner.parent.clone());
        done.nodes.push(row(
            "winner.child",
            Some(&winner.parent),
            "Win",
            false,
            Children::Leaf,
        ));
        let before = m.snapshot().clone();
        assert_eq!(
            m.complete_page(winner, done.clone()),
            Err(INVALID_SCHEMA),
            "must explicitly resolve the other request"
        );
        assert!(Arc::ptr_eq(&before, m.snapshot()));
        assert_eq!(m.pending_page(&loser.parent).unwrap(), *loser);
        // Cancel only the other outstanding request in this detached draft.
        m.prepare_pending(&mut done, loser, PendingDecision::Cancel)
            .unwrap();
        if loser.continuation.is_some() {
            assert!(
                matches!(&done.nodes[li].children,Children::Partial{continuation} if continuation=="p2")
            );
            assert!(done.nodes[li].expanded);
        } else {
            assert_eq!(done.nodes[li].children, Children::Unloaded);
            assert!(!done.nodes[li].expanded);
        }
        let committed = m.complete_page(winner, done.clone()).unwrap();
        assert_eq!(committed.retired, vec![(*loser).clone()]);
        assert_eq!(m.pending_page(&loser.parent), Err(INVALID_SCHEMA));
        assert_eq!(m.pending_page(&winner.parent), Err(INVALID_SCHEMA));
        assert!(m.snapshot().node("kept").is_some());
        assert_eq!(selected(&m), Some(winner.parent.as_str()));
        assert_eq!(m.complete_page(loser, s.clone()), Err(STALE));
        assert_eq!(m.complete_page(winner, s.clone()), Err(STALE));
        assert_eq!(
            m.prepare_pending(&mut done, loser, PendingDecision::Cancel),
            Err(STALE)
        );
        done.nodes[li].children = Children::Loading {
            request: "really.new".into(),
            continuation: loser.continuation.clone(),
        };
        done.nodes[li].expanded = true;
        let v = m.replace(committed.version, done.clone()).unwrap();
        let next = m.pending_page(&loser.parent).unwrap();
        assert_eq!(next.expected, v.version);
        assert_ne!(next.request, loser.request);
        assert_eq!(next.continuation, loser.continuation);
        done.nodes[li].children = Children::Complete;
        done.nodes.push(row(
            "fresh.child",
            Some(&loser.parent),
            "Fresh",
            false,
            Children::Leaf,
        ));
        m.complete_page(&next, done)
            .map(|p| assert!(p.retired.is_empty()))
            .unwrap();
        assert!(m.snapshot().node("winner.child").is_some());
        assert!(m.snapshot().node("fresh.child").is_some());
        assert!(m.snapshot().node("kept").is_some());
    }
}

#[test]
fn tree_wire_records_children_receipts_and_gestures_have_only_canonical_shapes() {
    use serde_json::{json, Value};
    use wire::Update;
    let b = base();
    let make = |snap: &Value| json!({"snapshot":snap,"op":"install"});
    let source = serde_json::to_value(&b).unwrap();
    let Update::Install(s) = wire::parse_update(&make(&source).to_string()).unwrap() else {
        panic!("install")
    };
    let mut m = Model::install(42, s).unwrap();
    let v = m.version();
    let got = m.snapshot().clone();
    let expected = serde_json::to_value(v).unwrap();
    let mut bads = vec![
        json!(["install", source]),
        json!({"op":{"install":null},"snapshot":source}),
        json!({"op":"install","snapshot":source,"expected":null}),
        json!({"op":"install","snapshot":source,"extra":false}),
        json!({"op":"replace","snapshot":source,"expected":[42,1]}),
        json!({"op":"replace","snapshot":source,"expected":{"generation":42,"revision":1,"other":2}}),
        json!({"op":"complete_page","snapshot":source,"receipt":[expected,"branch.b","ra",null]}),
        json!({"op":"complete_page","snapshot":source,"receipt":{"expected":expected,"parent":"branch.b","request":"ra"}}),
        json!({"op":"complete_page","snapshot":source,"receipt":{"expected":expected,"parent":"branch.b","request":"ra","continuation":null,"other":true}}),
        make(&json!([source["nodes"], "clear"])),
        make(&json!({"nodes":[],"selection":{"clear":null}})),
        make(&json!({"nodes":[],"selection":"clear","more":[] })),
    ];
    let leaf = json!({"key":"a","parent":null,"label":"A","children":{"state":"leaf"},"has_children":false,"expanded":false,"enabled":true});
    for (field, val) in [
        ("children", json!(["leaf"])),
        ("children", json!({"state":{"leaf":null}})),
        ("children", json!({"state":"leaf","future":1})),
        ("children", json!({"state":"complete","request":"x"})),
        ("children", json!({"state":"unloaded","continuation":null})),
        ("children", json!({"state":"partial","continuation":null})),
        ("children", json!({"state":"loading","request":"x"})),
        (
            "children",
            json!({"state":"loading","request":null,"continuation":null}),
        ),
        ("key", json!(17)),
        ("key", json!("q".repeat(257))),
        ("label", json!("line\nbreak")),
        ("label", json!("z".repeat(4097))),
    ] {
        let mut n = leaf.clone();
        n[field] = val;
        bads.push(make(&json!({"nodes":[n],"selection":"clear"})));
    }
    for mut n in [
        leaf.clone(),
        json!(["a",null,"A",true,false,false,{"state":"leaf"}]),
    ] {
        if let Some(o) = n.as_object_mut() {
            o.remove("parent");
        }
        bads.push(make(&json!({"nodes":[n],"selection":"clear"})));
    }
    for bad in bads {
        assert_eq!(
            wire::parse_update(&bad.to_string()).unwrap_err(),
            INVALID_SCHEMA,
            "{bad}"
        );
        assert!(Arc::ptr_eq(&got, m.snapshot()));
    }
    for bad in [
        r#"{"op":"install","snapshot":{"nodes":[],"nodes":[],"selection":"clear"}}"#,
        r#"{"op":"install","snapshot":{"nodes":[{"key":"x","parent":null,"label":"","enabled":true,"has_children":false,"expanded":false,"children":{"state":"leaf","state":"leaf"}}],"selection":"clear"}}"#,
    ] {
        assert_eq!(wire::parse_update(bad).unwrap_err(), INVALID_SCHEMA);
    }
    let ok = Action::SelectExpand {
        key: "branch.b".into(),
        open: true,
    };
    let proposed = wire::parse_action(&serde_json::to_string(&ok).unwrap()).unwrap();
    assert!(matches!(
        Proposal::from_action(&m, v, 7, scope(7), proposed)
            .unwrap()
            .action,
        Action::SelectExpand { open: true, .. }
    ));
    for good in [
        Action::Select {
            key: "branch.a".into(),
        },
        Action::Open {
            key: "branch.a".into(),
        },
        Action::Expand {
            key: "branch.a".into(),
            open: false,
        },
        Action::MoreChildren {
            parent: "branch.a".into(),
            continuation: "p2".into(),
        },
    ] {
        assert!(wire::parse_action(&serde_json::to_string(&good).unwrap()).is_ok());
    }
    for bad in [
        r#"["select","branch.b"]"#,
        r#"{"op":{"select":null},"key":"branch.b"}"#,
        r#"{"op":"open","key":"branch.b","parent":null}"#,
        r#"{"op":"expand","key":"branch.a","open":1}"#,
        r#"{"op":"select","key":"branch.b","key":"other"}"#,
        r#"{"op":"more_children","parent":"branch.a","continuation":null}"#,
        r#"{"op":"select","key":"branch.a","ignored":true}"#,
    ] {
        assert_eq!(wire::parse_action(bad).unwrap_err(), INVALID_SCHEMA);
    }
    let mut loading = base();
    loading.nodes[1].children = Children::Loading {
        request: "fresh".into(),
        continuation: None,
    };
    loading.nodes[1].expanded = true;
    let raw = json!({"snapshot":loading,"op":"replace","expected":expected});
    let Update::Replace {
        expected: e,
        snapshot,
    } = wire::parse_update(&raw.to_string()).unwrap()
    else {
        panic!("replace")
    };
    assert_eq!(e, v);
    m.replace(e, snapshot)
        .map(|p| assert!(p.retired.is_empty()))
        .unwrap();
    let request = m.pending_page("branch.b").unwrap();
    let mut finished = loading;
    finished.nodes[1].children = Children::Partial {
        continuation: "next".into(),
    };
    let raw = json!({"snapshot":finished,"op":"complete_page","receipt":request});
    let Update::CompletePage { receipt, snapshot } = wire::parse_update(&raw.to_string()).unwrap()
    else {
        panic!("page")
    };
    assert_eq!(receipt, request);
    m.complete_page(&receipt, snapshot)
        .map(|p| assert!(p.retired.is_empty()))
        .unwrap();
}

#[test]
fn tree_wire_caps_stop_at_the_first_excess_node_before_its_value_is_parsed() {
    use wire::Update;
    let n = row("x", None, "X", false, Children::Leaf);
    let encoded = serde_json::to_string(&n).unwrap();
    let head = format!(
        r#"{{"snapshot":{{"nodes":[{},"#,
        vec![encoded.as_str(); MAX_NODES].join(",")
    );
    // Malformed next value deliberately distinguishes early count rejection
    // from the default Vec visitor or a generic internally-tagged Content tree.
    assert_eq!(
        wire::parse_update(&(head + "{not JSON")).unwrap_err(),
        OUT_OF_RANGE
    );
    assert_eq!(
        wire::parse_update(&" ".repeat(crate::MAX_INPUT_BYTES + 1)).unwrap_err(),
        OUT_OF_RANGE
    );
    let nodes = (0..MAX_NODES)
        .map(|i| row(&format!("r{i}"), None, "", false, Children::Leaf))
        .collect();
    let snap = Snapshot {
        nodes,
        selection: Selection::Clear,
    };
    let raw = format!(
        r#"{{"snapshot":{},"op":"install"}}"#,
        serde_json::to_string(&snap).unwrap()
    );
    let Update::Install(s) = wire::parse_update(&raw).unwrap() else {
        panic!("install")
    };
    assert_eq!(
        Model::install(101, s).unwrap().snapshot().visible.len(),
        MAX_NODES
    );
}
