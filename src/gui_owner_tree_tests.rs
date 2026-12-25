// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Real stock Rune tree gestures, no OS window or application data.
use super::*;
use crate::{
    data_nav::{
        owner::Selection,
        owner_tree::{wire::Update, Node, Snapshot},
    },
    gui::{poll, view, WindowState},
    host::WINDOW_TEST_LOCK,
    RuneHost, UiNode, STALE,
};
use rune::{Key, KeyEvent};
use serde_json::{json, Value};
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};

type Events = RefCell<Vec<(String, String, Value)>>;
extern "C" fn event(
    ctx: *mut c_void,
    id: *const c_char,
    kind: *const c_char,
    payload: *const c_char,
) {
    let events = unsafe { &*ctx.cast::<Events>() };
    events.borrow_mut().push((
        unsafe { CStr::from_ptr(id) }.to_str().unwrap().into(),
        unsafe { CStr::from_ptr(kind) }.to_str().unwrap().into(),
        serde_json::from_slice(unsafe { CStr::from_ptr(payload) }.to_bytes()).unwrap(),
    ));
}
fn node(key: &str, parent: Option<&str>, expanded: bool, children: Children) -> Node {
    Node {
        key: key.into(),
        parent: parent.map(str::to_owned),
        label: format!("Node {key}"),
        enabled: true,
        has_children: !matches!(&children, Children::Leaf),
        expanded,
        children,
    }
}
fn source() -> Snapshot {
    let mut disabled = node("disabled", None, false, Children::Leaf);
    disabled.enabled = false;
    Snapshot {
        nodes: vec![
            node("root", None, true, Children::Complete),
            node("lazy", Some("root"), false, Children::Unloaded),
            node("leaf", Some("root"), false, Children::Leaf),
            node(
                "page",
                None,
                true,
                Children::Partial {
                    continuation: "next.page".into(),
                },
            ),
            node("loaded", Some("page"), false, Children::Leaf),
            node("empty", None, false, Children::Complete),
            disabled,
        ],
        selection: Selection::Key("root".into()),
    }
}
fn authored() -> UiNode {
    let mut n:UiNode=serde_json::from_value(json!({"kind":"form","name":"Form","w":480,"h":340,"children":[
        {"kind":"layout","name":"Parent","x":8,"y":8,"w":462,"h":320,"children":[
            {"kind":"tree","name":"Tree","x":4,"y":4,"w":440,"h":308,"data_nav":{"title":"Owner tree"}}
        ]}
    ]})).unwrap();
    n.prepare(&mut Default::default()).unwrap();
    n
}
fn frames(rt: &mut rune::Runtime<WindowState>) {
    for _ in 0..4 {
        rt.frame(0.016);
    }
}
fn area(rt: &rune::Runtime<WindowState>, key: &str) -> [f32; 4] {
    rt.elements()
        .into_iter()
        .filter(|e| !e.exiting && e.key.as_deref() == Some(key) && e.rect[2] > 0. && e.rect[3] > 0.)
        .min_by(|a, b| {
            a.rect[1]
                .total_cmp(&b.rect[1])
                .then(a.rect[0].total_cmp(&b.rect[0]))
        })
        .unwrap_or_else(|| {
            panic!(
                "missing {key}, keys {:?}",
                rt.elements()
                    .iter()
                    .filter_map(|e| e.key.as_deref())
                    .collect::<Vec<_>>()
            )
        })
        .rect
}
fn click(rt: &mut rune::Runtime<WindowState>, key: &str) {
    let [x, y, w, h] = area(rt, key);
    let (x, y) = (x + w * 0.4, y + h * 0.5);
    rt.pointer_move(x, y);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    frames(rt);
}
fn key(rt: &mut rune::Runtime<WindowState>, key: Key) {
    rt.key(KeyEvent {
        key,
        mods: Default::default(),
    });
    frames(rt);
}
fn run(test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Events, Version)) {
    run_profile(false,test)
}
fn run_profile(passive:bool,test: impl FnOnce(&mut rune::Runtime<WindowState>, &RuneHost, &Events, Version)) {
    let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let mut events = Events::default();
    let host = RuneHost::start(Some(event), (&mut events as *mut Events).cast()).unwrap();
    let version = if passive {
        host.change(|s|s.try_replace_tree(authored())).unwrap();
        let wire=json!({"op":"install","snapshot":source()}).to_string();
        assert!(matches!(host.owner_tree_patch_bytes("Tree".into(),wire,crate::MAX_INPUT_BYTES).unwrap(),
            crate::host::BufferedTreePublication::Accepted{..}));
        host.run(|s|s.owner_tree_state("Tree").map(|p|p.version)).unwrap()
    } else {host
        .change(move |s| {
            s.replace_tree(authored());
            let payload = json!({"op":"install","snapshot":source()}).to_string();
            s.owner_tree_update_wire("Tree", &payload)
                .map(|p| p.version)
        })
        .unwrap()};
    let gui = host.open_gui().unwrap();
    let client = gui.client();
    let state = WindowState::from_snapshot(
        client.clone(),
        client.snapshot(None).unwrap().unwrap(),
        None,
    );
    let mut spec = rune::AppSpec::without_init("Owner tree probe", (480., 340.), view::view);
    spec.poll = Some(poll);
    let mut rt = spec
        .with_state(state)
        .headless_runtime((480., 340.), rune::Env::new(true, 1.0));
    frames(&mut rt);
    test(&mut rt, &host, &events, version);
}

#[test]
fn external_passive_tree_preserves_source_selection_and_does_not_emit_stock_actions(){
    run_profile(true,|rt,host,events,version|{
        let before=host.owner_tree_get_bytes("Tree".into()).unwrap();
        let state:Value=serde_json::from_slice(&before[..before.len()-1]).unwrap();
        assert_eq!(state["scope"]["interactive"],false);
        assert!(model(rt).is_selected("root"));assert!(!model(rt).is_expanded("lazy"));
        // Genuine stock headless clicks/keyboard dispatch through the actual
        // retained tree renderer, not a fabricated source proposal callback.
        click(rt,"lazy");click(rt,"leaf");click(rt,&more_key("Tree","page"));
        key(rt,Key::Down); key(rt,Key::Enter);
        assert!(events.borrow().is_empty());
        assert!(model(rt).is_selected("root"));assert!(!model(rt).is_expanded("lazy"));
        assert!(model(rt).is_expanded("page"));
        assert_eq!(host.owner_tree_get_bytes("Tree".into()).unwrap(),before);
        let current=host.run(|s|s.owner_tree_state("Tree")).unwrap();
        assert_eq!(current.version,version);assert!(!current.scope.interactive);
        // Even a manually derived current-looking stock proposal has no
        // external receipt capability before the actual trusted native path.
        assert_eq!(host.run(move|s|s.owner_tree_check_proposal("Tree",version,current.scope.token,Action::Select{key:"leaf".into()})).unwrap_err(),STALE);
        host.change_content(|s|{s.node("Parent",false)?.visible=false;s.invalidate_control_scope();Ok(())}).unwrap();
        frames(rt);
        let hidden=host.owner_tree_get_bytes("Tree".into()).unwrap();
        let hidden:Value=serde_json::from_slice(&hidden[..hidden.len()-1]).unwrap();
        assert_eq!(hidden["scope"]["interactive"],false);
        assert_eq!(hidden["selected"],"root");
        host.change_content(|s|{s.node("Parent",false)?.visible=true;s.invalidate_control_scope();Ok(())}).unwrap();
        frames(rt);
        let shown=host.owner_tree_get_bytes("Tree".into()).unwrap();
        let shown:Value=serde_json::from_slice(&shown[..shown.len()-1]).unwrap();
        assert_eq!(shown["scope"]["interactive"],false);
        assert_eq!(shown["version"],state["version"]);
        assert!(events.borrow().is_empty());assert!(model(rt).is_selected("root"));
    })
}
fn actions(events: &Events) -> Vec<Value> {
    events
        .borrow()
        .iter()
        .map(|(id, kind, p)| {
            assert_eq!(id, "Tree");
            assert_eq!(kind, "tree_proposal");
            p["action"].clone()
        })
        .collect()
}
fn model(rt: &rune::Runtime<WindowState>) -> &TreeModel<String> {
    &rt.state.nav.owner_trees["Tree"].model
}
fn replace(host: &RuneHost, expected: Version, snapshot: Snapshot) -> Version {
    host.change_content(move |s| {
        s.owner_tree_update("Tree", Update::Replace { expected, snapshot })
            .map(|p| p.version)
    })
    .unwrap()
}

#[test]
fn actual_pointer_branch_uses_one_atomic_proposal_veto_and_more_is_not_a_row() {
    run(|rt, host, events, v| {
        click(rt, "lazy");
        assert_eq!(
            actions(events),
            vec![json!({"op":"select_expand","key":"lazy","open":true})]
        );
        assert!(!model(rt).is_expanded("lazy"));
        assert!(model(rt).is_selected("root"));
        assert!(model(rt).is_branch("empty"));
        click(rt, "empty");
        assert_eq!(
            actions(events).last().unwrap(),
            &json!({"op":"select_expand","key":"empty","open":true})
        );
        assert_eq!(events.borrow().len(), 2);
        click(rt, "disabled");
        assert_eq!(events.borrow().len(), 2);
        click(rt, &more_key("Tree", "page"));
        assert_eq!(
            actions(events).last().unwrap(),
            &json!({"op":"more_children","parent":"page","continuation":"next.page"})
        );
        assert_eq!(events.borrow().len(), 3);
        assert_eq!(model(rt).len(), 7, "More must never be a selectable node");
        click(rt, "leaf");
        assert_eq!(
            actions(events).last().unwrap(),
            &json!({"op":"select","key":"leaf"})
        );
        assert_eq!(events.borrow().len(), 4);
        let state = host.run(|s| s.owner_tree_state("Tree")).unwrap();
        assert_eq!(state.version, v);
        assert_eq!(state.source.selected.as_deref(), Some("root"));
        assert_eq!(
            host.change_content(|s| s.apply_nav(
                "Tree",
                false,
                &crate::data_nav::Action::Select { key: "leaf".into() }
            )),
            Err(crate::INVALID_SCHEMA)
        );
        assert_eq!(host.run(|s| s.owner_tree_state("Tree")).unwrap().version, v);
    });
}

#[test]
fn real_keyboard_expand_select_and_open_are_distinct_and_owner_publication_does_not_echo() {
    run(|rt, host, events, v| {
        click(rt, "root");
        events.borrow_mut().clear(); // establish tree focus, owner vetoes collapse
        key(rt, Key::Left);
        assert_eq!(
            actions(events),
            vec![json!({"op":"expand","key":"root","open":false})]
        );
        assert!(model(rt).is_expanded("root"));
        key(rt, Key::Right);
        assert_eq!(
            actions(events).last().unwrap(),
            &json!({"op":"select","key":"lazy"})
        );
        assert_eq!(events.borrow().len(), 2);
        let mut next = source();
        next.selection = Selection::Key("leaf".into());
        let _ = replace(host, v, next);
        frames(rt);
        assert!(model(rt).is_selected("leaf"));
        assert_eq!(events.borrow().len(), 2);
        key(rt, Key::Enter);
        assert_eq!(
            actions(events).last().unwrap(),
            &json!({"op":"open","key":"leaf"})
        );
        assert_eq!(events.borrow().len(), 3);
    });
}

#[test]
fn hidden_parent_scope_retirement_and_reimport_reject_old_proposals_while_owner_can_publish() {
    run(|rt, host, events, v| {
        let original = rt.state.snapshot.stamp;
        let interval = host.run(|s| s.owner_tree_state("Tree")).unwrap().scope;
        let client = rt.state.client.clone();
        host.change_content(|s| {
            s.node("Parent", false)?.visible = false;
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        assert_eq!(
            client.owner_tree_action(
                original,
                "Tree",
                v,
                interval.token,
                Action::Select { key: "leaf".into() }
            ),
            Err(STALE)
        );
        let mut next = source();
        next.selection = Selection::Key("leaf".into());
        let v2 = replace(host, v, next);
        assert!(
            !host
                .run(|s| s.owner_tree_state("Tree"))
                .unwrap()
                .scope
                .interactive
        );
        frames(rt);
        assert!(events.borrow().is_empty());
        host.change_content(|s| {
            s.node("Parent", false)?.visible = true;
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        let current_stamp = rt.state.snapshot.stamp;
        assert_eq!(
            client.owner_tree_action(
                current_stamp,
                "Tree",
                v2,
                interval.token,
                Action::Select { key: "root".into() }
            ),
            Err(STALE)
        );
        frames(rt);
        assert!(model(rt).is_selected("leaf"));
        let old = rt.state.snapshot.stamp;
        let scope = host.run(|s| s.owner_tree_state("Tree")).unwrap().scope;
        // Disappear and reappear without a GUI poll/frame. New scope fences the
        // retained old element handlers even when source version hasn't changed.
        host.change_content(|s| {
            s.node("Parent", false)?.enabled = false;
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        host.change_content(|s| {
            s.node("Parent", false)?.enabled = true;
            s.invalidate_control_scope();
            Ok(())
        })
        .unwrap();
        assert_eq!(
            client.owner_tree_action(
                old,
                "Tree",
                v2,
                scope.token,
                Action::Open { key: "leaf".into() }
            ),
            Err(STALE)
        );
        assert!(events.borrow().is_empty());
        frames(rt);
        let v3 = host
            .change(|s| {
                s.replace_tree(authored());
                s.owner_tree_update("Tree", Update::Install(source()))
                    .map(|x| x.version)
            })
            .unwrap();
        assert_ne!(v3.generation, v2.generation);
        assert_eq!(
            client.owner_tree_action(
                old,
                "Tree",
                v2,
                scope.token,
                Action::Open { key: "leaf".into() }
            ),
            Err(STALE)
        );
        frames(rt);
        assert!(events.borrow().is_empty());
        assert!(model(rt).is_selected("root"));
    });
}

#[test]
fn async_publication_rejection_and_reissued_lazy_branch_are_fenced_in_host() {
    run(|rt, host, events, v| {
        let mut a = source();
        a.nodes[1].children = Children::Loading {
            request: "first".into(),
            continuation: None,
        };
        a.nodes[1].expanded = true;
        a.selection = Selection::Key("lazy".into());
        let v2 = replace(host, v, a.clone());
        frames(rt);
        assert!(model(rt).is_expanded("lazy"));
        let mut reissue = a.clone();
        reissue.nodes[1].children = Children::Loading {
            request: "second".into(),
            continuation: None,
        };
        assert!(host
            .change_content(move |s| s.owner_tree_update(
                "Tree",
                Update::Replace {
                    expected: v2,
                    snapshot: a
                }
            ))
            .is_err());
        let before = host.run(|s| s.owner_tree_state("Tree")).unwrap();
        let old = host.run(|s| s.owner_tree_pending("Tree", "lazy")).unwrap();
        assert_eq!(old.expected, v2);
        assert_eq!(old.request, "first");
        let committed = host
            .change_content(move |s| {
                s.owner_tree_update(
                    "Tree",
                    Update::Replace {
                        expected: v2,
                        snapshot: reissue,
                    },
                )
            })
            .unwrap();
        assert_eq!(committed.retired, vec![old.clone()]);
        let mut result = source();
        result.nodes[1].expanded = true;
        result.nodes[1].children = Children::Complete;
        result
            .nodes
            .push(node("new-child", Some("lazy"), false, Children::Leaf));
        let stale = result.clone();
        assert_eq!(
            host.change_content(move |s| s.owner_tree_update(
                "Tree",
                Update::CompletePage {
                    receipt: old,
                    snapshot: stale
                }
            )),
            Err(STALE)
        );
        let now = host.run(|s| s.owner_tree_pending("Tree", "lazy")).unwrap();
        assert_eq!(now.expected, committed.version);
        assert_eq!(now.request, "second");
        let got = host
            .change_content(move |s| {
                s.owner_tree_update(
                    "Tree",
                    Update::CompletePage {
                        receipt: now,
                        snapshot: result,
                    },
                )
            })
            .unwrap();
        assert!(got.retired.is_empty());
        frames(rt);
        assert!(model(rt).contains("new-child"));
        assert_eq!(before.source.children[1].len(), 0);
        assert!(events.borrow().is_empty());
    });
}

#[test]
fn more_commands_keep_separate_branch_identity_without_selection() {
    run(|rt, host, events, v| {
        let mut next = source();
        next.selection = Selection::Clear;
        next.nodes[5].expanded = true;
        next.nodes[5].children = Children::Partial {
            continuation: "second.page".into(),
        };
        let _ = replace(host, v, next);
        frames(rt);
        let mut buttons: Vec<_> = rt
            .elements()
            .into_iter()
            .filter(|el| {
                !el.exiting
                    && el
                        .key
                        .as_deref()
                        .is_some_and(|k| k.starts_with("owner-tree-more:"))
                    && el.rect[2] > 0.
                    && el.rect[3] > 0.
            })
            .map(|e| e.rect)
            .collect();
        buttons.sort_by(|a, b| a[1].total_cmp(&b[1]));
        assert_eq!(buttons.len(), 2);
        for r in buttons {
            let (x, y) = (r[0] + r[2] * 0.5, r[1] + r[3] * 0.5);
            rt.pointer_move(x, y);
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
            frames(rt);
        }
        assert_eq!(
            actions(events),
            vec![
                json!({"op":"more_children","parent":"page","continuation":"next.page"}),
                json!({"op":"more_children","parent":"empty","continuation":"second.page"}),
            ]
        );
        assert!(model(rt).selected().next().is_none());
        assert_eq!(model(rt).len(), 7);
    });
}

#[test]
fn multiple_owner_scopes_install_failure_and_reimport_keep_their_exact_receipts() {
    use crate::data_nav::{owner, owner_tree};
    fn several() -> UiNode {
        let mut n: UiNode = serde_json::from_value(json!({"kind":"form","name":"Form","children":[
            {"kind":"tree","name":"A","data_nav":{"title":"A"}},
            {"kind":"tree","name":"B","data_nav":{"title":"B"}},
            {"kind":"table","name":"Grid","data_nav":{"empty_view":true}}
        ]}))
        .unwrap();
        n.prepare(&mut Default::default()).unwrap();
        n
    }
    fn loading() -> Snapshot {
        let mut x = source();
        x.nodes[1].expanded = true;
        x.nodes[1].children = Children::Loading {
            request: "initial".into(),
            continuation: None,
        };
        x
    }
    let host = RuneHost::start(None, std::ptr::null_mut()).unwrap();
    let first = host
        .change(move |s| {
            s.replace_tree(several());
            s.owner_tree_update("A", Update::Install(loading()))
                .map(|p| p.version)
        })
        .unwrap();
    let a = host.run(|s| s.owner_tree_state("A")).unwrap();
    let receipt = host.run(|s| s.owner_tree_pending("A", "lazy")).unwrap();
    assert_eq!(receipt.expected, first);
    let second = host
        .change_content(|s| {
            s.owner_tree_update("B", Update::Install(source()))
                .map(|p| p.version)
        })
        .unwrap();
    let grid = host
        .change_content(|s| {
            s.owner_table_patch(
                "Grid",
                owner::Patch::Install {
                    snapshot: owner::Snapshot {
                        columns: vec![],
                        rows: vec![],
                        selection: Selection::Clear,
                        sort: None,
                    },
                },
            )
        })
        .unwrap();
    let unchanged = host.run(|s| s.owner_tree_state("A")).unwrap();
    assert_eq!(unchanged.scope, a.scope);
    assert_eq!(unchanged.version, a.version);
    assert!(Arc::ptr_eq(&unchanged.source, &a.source));
    assert_ne!(second.generation, first.generation);
    assert_ne!(grid.generation, second.generation);
    let b_before = host.run(|s| s.owner_tree_state("B")).unwrap();
    let wrong = host.change_content(|s| s.owner_tree_update("Grid", Update::Install(source())));
    assert_eq!(wrong, Err(crate::INVALID_SCHEMA));
    assert_eq!(
        host.change_content(|s| s.owner_tree_update_wire(
            "A",
            r#"{"op":"replace","snapshot":{"nodes":[],"selection":"clear"},"expected":null}"#
        )),
        Err(crate::INVALID_SCHEMA)
    );
    let mut invalid = source();
    invalid.nodes.push(invalid.nodes[0].clone());
    assert_eq!(
        host.change_content(move |s| s.owner_tree_update(
            "A",
            Update::Replace {
                expected: first,
                snapshot: invalid
            }
        )),
        Err(crate::INVALID_SCHEMA)
    );
    let b_after = host.run(|s| s.owner_tree_state("B")).unwrap();
    assert_eq!(b_before.scope, b_after.scope);
    assert!(Arc::ptr_eq(&b_before.source, &b_after.source));
    let still_a = host.run(|s| s.owner_tree_state("A")).unwrap();
    assert_eq!(still_a.version, first);
    assert!(Arc::ptr_eq(&a.source, &still_a.source));
    // Simulate the separate owner check after capturing an inert proposal,
    // against an unchanged view or a newer scope/version.
    let displayed = a.scope.token;
    assert!(host
        .run(move |s| s.owner_tree_check_proposal(
            "A",
            first,
            displayed,
            Action::Select { key: "lazy".into() }
        ))
        .is_ok());
    let fresh = host
        .change(|s| {
            s.replace_tree(several());
            s.owner_tree_update("A", Update::Install(loading()))
                .map(|p| p.version)
        })
        .unwrap();
    let new_receipt = host.run(|s| s.owner_tree_pending("A", "lazy")).unwrap();
    assert_eq!(receipt.request, new_receipt.request);
    assert_ne!(receipt.expected.generation, new_receipt.expected.generation);
    let mut done = source();
    done.nodes[1].children = Children::Complete;
    done.nodes[1].expanded = true;
    assert_eq!(
        host.change_content(move |s| s.owner_tree_update(
            "A",
            Update::CompletePage {
                receipt,
                snapshot: done
            }
        )),
        Err(STALE)
    );
    let now = host.run(|s| s.owner_tree_state("A")).unwrap();
    assert_eq!(now.version, fresh);
    assert!(matches!(
        &now.source.node("lazy").unwrap().children,
        owner_tree::Children::Loading { .. }
    ));
    assert!(host.run(|s| s.owner_tree_state("B")).is_err());
    assert_eq!(
        host.run(move |s| s.owner_tree_check_proposal(
            "A",
            first,
            displayed,
            Action::Select { key: "lazy".into() }
        ))
        .unwrap_err(),
        STALE
    );
}

#[test]
fn keyboard_more_is_independent_and_accessible_for_each_branch() {
    run(|rt, host, events, v| {
        let mut next = source();
        next.selection = Selection::Clear;
        next.nodes[5].expanded = true;
        next.nodes[5].children = Children::Partial {
            continuation: "second.page".into(),
        };
        // Identical display labels must not make More's accessible name ambiguous.
        next.nodes[3].label = "Duplicate branch".into();
        next.nodes[5].label = "Duplicate branch".into();
        let _ = replace(host, v, next);
        frames(rt);

        #[cfg(windows)]
        {
            let a11y = rt.accessibility_tree();
            let labels: Vec<_> = a11y
                .nodes
                .iter()
                .filter_map(|(_, n)| n.label())
                .filter(|s| s.starts_with("More children for Duplicate branch"))
                .collect();
            assert_eq!(labels.len(), 2, "{labels:?}");
            assert!(labels.iter().any(|s| s.contains("branch 1 of 2")));
            assert!(labels.iter().any(|s| s.contains("branch 2 of 2")));
        }

        let reach = |rt: &mut rune::Runtime<WindowState>, parent: &str| {
            let target = more_key("Tree", parent);
            for _ in 0..20 {
                key(rt, Key::Tab);
                if rt
                    .presented_focus_key()
                    .is_some_and(|k| k == target || k.ends_with(&format!("/{target}")))
                {
                    return;
                }
            }
            panic!(
                "keyboard could not reach {target}: {:?}",
                rt.presented_focus_key()
            );
        };
        reach(rt, "page");
        assert!(events.borrow().is_empty(), "focus is not owner selection");
        key(rt, Key::Enter);
        assert_eq!(
            actions(events),
            vec![json!({"op":"more_children","parent":"page","continuation":"next.page"})]
        );
        reach(rt, "empty");
        key(rt, Key::Text(" ".into()));
        assert_eq!(
            actions(events),
            vec![
                json!({"op":"more_children","parent":"page","continuation":"next.page"}),
                json!({"op":"more_children","parent":"empty","continuation":"second.page"}),
            ]
        );
        assert!(!model(rt).is_selected("page") && !model(rt).is_selected("empty"));
    });
}

#[test]
fn owner_tree_live_spec_kind_version_source_and_retirement_fail_closed() {
    run(|rt, host, events, v| {
        let s = host.run(|s| s.owner_tree_state("Tree")).unwrap();
        let token = s.scope.token;
        let shown = rt.state.snapshot.stamp;
        let client = rt.state.client.clone();

        // Corrupt only the internal render authority in this fixture; the
        // owner model itself remains unchanged. Never trust an inconsistent
        // spec in release simply because the name-keyed model exists.
        let old = host
            .run(|s| {
                let node = s.node("Tree", false)?;
                let nav = node.data_nav.as_mut().unwrap();
                let old = nav.0.clone();
                Arc::make_mut(&mut nav.0).owner_tree = Some(Arc::new(
                    (*old.owner_tree.as_ref().unwrap().as_ref()).clone(),
                ));
                Ok(old)
            })
            .unwrap();
        assert_eq!(host.run(|s| s.owner_tree_state("Tree")).unwrap_err(), STALE);
        assert_eq!(
            client.owner_tree_action(
                shown,
                "Tree",
                v,
                token,
                Action::Select { key: "leaf".into() }
            ),
            Err(STALE)
        );
        host.run(move |s| {
            let node = s.node("Tree", false)?;
            node.data_nav.as_mut().unwrap().0 = old;
            Ok(())
        })
        .unwrap();

        let old = host
            .run(|s| {
                let node = s.node("Tree", false)?;
                let nav = node.data_nav.as_mut().unwrap();
                let old = nav.0.clone();
                Arc::make_mut(&mut nav.0).owner_version = None;
                Ok(old)
            })
            .unwrap();
        assert_eq!(host.run(|s| s.owner_tree_state("Tree")).unwrap_err(), STALE);
        assert_eq!(
            host.run(|s| s.owner_tree_pending("Tree", "lazy"))
                .unwrap_err(),
            STALE
        );
        assert_eq!(
            client.owner_tree_action(
                shown,
                "Tree",
                v,
                token,
                Action::Select { key: "leaf".into() }
            ),
            Err(STALE)
        );
        host.run(move |s| {
            let node = s.node("Tree", false)?;
            node.data_nav.as_mut().unwrap().0 = old;
            node.kind = "label".into();
            Ok(())
        })
        .unwrap();
        assert_eq!(host.run(|s| s.owner_tree_state("Tree")).unwrap_err(), STALE);
        assert_eq!(
            client.owner_tree_action(
                shown,
                "Tree",
                v,
                token,
                Action::Select { key: "leaf".into() }
            ),
            Err(STALE)
        );

        let empty: UiNode =
            serde_json::from_value(json!({"kind":"form","name":"Form","w":480,"h":340})).unwrap();
        host.change(move |s| {
            s.replace_tree(empty);
            Ok(())
        })
        .unwrap();
        assert_eq!(host.run(|s| s.owner_tree_state("Tree")).unwrap_err(), STALE);
        assert_eq!(
            host.run(move |s| s.owner_tree_check_proposal(
                "Tree",
                v,
                token,
                Action::Open { key: "leaf".into() }
            ))
            .unwrap_err(),
            STALE
        );
        assert_eq!(
            host.change_content(move |s| s.owner_tree_update(
                "Tree",
                Update::Replace {
                    expected: v,
                    snapshot: source()
                }
            )),
            Err(STALE)
        );
        assert!(events.borrow().is_empty());
    });
}
