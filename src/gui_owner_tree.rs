// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal owner-tree presenter. Source state remains immutable between CAS.
use super::{view, WindowState};
use crate::data_nav::{
    owner::{Scope, Version},
    owner_tree::{Action, Children, Resolved},
    Spec,
};
use crate::host::ViewStamp;
use rune::{el, row, text, El};
use rune_kit_core::{Button, ControlSize, Tree, TreeModel, TreeSelectCause};
use std::sync::Arc;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Fence {
    version: Version,
    scope: Scope,
}

pub(super) struct TreeView {
    source: Arc<Resolved>,
    fence: Fence,
    model: TreeModel<String>,
    more_labels: std::collections::BTreeMap<String, String>,
    /// Stock kit pointer press runs select_with(Pointer) and, if it has
    /// toggled the branch, synchronously calls on_toggle in that same turn.
    /// Never call external code between arming and consuming this marker.
    compound: Option<(String, bool)>,
}
impl Fence {
    fn of(spec: &Spec) -> Option<Self> {
        Some(Self {
            version: spec.owner_version?,
            scope: spec.owner_scope?,
        })
    }
}
impl TreeView {
    fn new(source: Arc<Resolved>, fence: Fence, key: String) -> Self {
        let mut model = TreeModel::new().key(key);
        for node in &source.nodes {
            let inserted = if node.has_children {
                model.insert_branch(node.parent.as_deref(), node.key.clone(), node.label.clone())
            } else {
                model.insert(node.parent.as_deref(), node.key.clone(), node.label.clone())
            };
            assert!(inserted, "validated owner tree hierarchy");
            if !node.enabled {
                model.set_disabled(&node.key, true);
            }
            if node.expanded {
                model.set_expanded(&node.key, true);
            }
        }
        let more_labels = more_labels(&source);
        let mut t = Self {
            source,
            fence,
            model,
            more_labels,
            compound: None,
        };
        t.restore();
        t
    }
    fn restore(&mut self) {
        self.compound = None;
        // A veto or unchanged publication still needs to restore the source
        // truth if the stock kit moved its cursor/selection/toggle optimistically.
        for node in &self.source.nodes {
            if self.model.is_expanded(&node.key) != node.expanded {
                self.model.set_expanded(&node.key, node.expanded);
            }
        }
        if let Some(selected) = self.source.selected.as_ref() {
            if self.model.cursor() != Some(selected.as_str()) || !self.model.is_selected(selected) {
                self.model.select(selected);
            }
        } else {
            self.model.clear_selection();
        }
    }
}

pub(super) fn sync(
    trees: &mut std::collections::BTreeMap<String, TreeView>,
    name: &str,
    stamp: ViewStamp,
    spec: &Spec,
) {
    let Some((source, fence)) = spec.owner_tree.clone().zip(Fence::of(spec)) else {
        trees.remove(name);
        return;
    };
    if !trees
        .get(name)
        .is_some_and(|v| v.fence == fence && Arc::ptr_eq(&v.source, &source))
    {
        trees.insert(
            name.to_owned(),
            TreeView::new(source, fence, view::node_key(stamp, name)),
        );
    }
}

fn current<'a>(s: &'a WindowState, name: &str, fence: Fence) -> Option<&'a TreeView> {
    s.nav
        .owner_trees
        .get(name)
        .filter(|t| t.fence == fence && fence.scope.interactive)
}
fn current_mut<'a>(s: &'a mut WindowState, name: &str, fence: Fence) -> Option<&'a mut TreeView> {
    s.nav
        .owner_trees
        .get_mut(name)
        .filter(|t| t.fence == fence && fence.scope.interactive)
}

fn dispatch(s: &mut WindowState, stamp: ViewStamp, name: &str, fence: Fence, action: Action) {
    if current(s, name, fence).is_none() {
        return;
    }
    s.flush_edits();
    if s.shutdown.get().is_none() {
        let _ = s
            .client
            .owner_tree_action(stamp, name, fence.version, fence.scope.token, action);
        s.refresh();
        // Also after rejected callbacks with unchanged snapshot, do not echo.
        if let Some(v) = s.nav.owner_trees.get_mut(name) {
            v.restore();
        }
    }
}

// Compute branch-specific accessibility names once per immutable source,
// not one scan of the full tree for every visible accessory on every frame.
fn more_labels(source: &Resolved) -> std::collections::BTreeMap<String, String> {
    use std::collections::BTreeMap;
    let partial = || {
        source
            .nodes
            .iter()
            .filter(|n| n.expanded && matches!(&n.children, Children::Partial { .. }))
    };
    let mut counts = BTreeMap::new();
    for n in partial() {
        *counts.entry(n.label.as_str()).or_insert(0usize) += 1;
    }
    let mut seen = BTreeMap::new();
    partial()
        .map(|n| {
            let total = counts[n.label.as_str()];
            let ordinal = seen.entry(n.label.as_str()).or_insert(0usize);
            *ordinal += 1;
            let label = if total > 1 || n.label.is_empty() {
                format!(
                    "More children for {} (branch {ordinal} of {total})",
                    n.label
                )
            } else {
                format!("More children for {}", n.label)
            };
            (n.key.clone(), label)
        })
        .collect()
}

fn more_key(name: &str, parent: &str) -> String {
    format!("owner-tree-more:{}:{name}:{parent}", name.len())
}

pub(super) fn draw(s: &WindowState, name: &str, spec: &Spec, stamp: ViewStamp) -> El {
    let Some(fence) = Fence::of(spec) else {
        return el();
    };
    let Some(source) = spec.owner_tree.as_ref() else {
        return el();
    };
    // Accessors must admit noninteractive current models for painting but
    // never mutable access to a retired or disabled owner gesture cache.
    let get = name.to_owned();
    let get_mut = name.to_owned();
    let pick = name.to_owned();
    let toggle = name.to_owned();
    let activate = name.to_owned();
    let accessory = name.to_owned();
    let rendered = source.clone();
    let passive = spec.owner_tree_external_passive;
    let tree = Tree::new(
        move |s: &WindowState| {
            s.nav
                .owner_trees
                .get(&get)
                .filter(|t| t.fence == fence)
                .map(|t| &t.model)
                .unwrap_or(&s.nav.dead_tree)
        },
        move |s: &mut WindowState| {
            // Use disjoint cache fields for the dead model fallback.
            s.nav
                .owner_trees
                .get_mut(&get_mut)
                .filter(|t| t.fence == fence && fence.scope.interactive)
                .map(|t| &mut t.model)
                .unwrap_or(&mut s.nav.dead_tree)
        },
        |v: &String| v.as_str(),
    )
    .name(&spec.title)
    .scroll_bar(true)
    .on_select_with(move |s, id, cause, _tx| {
        let Some(t) = current_mut(s, &pick, fence) else {
            return;
        };
        t.compound = None;
        if cause == TreeSelectCause::Pointer
            && t.source
                .node(id)
                .is_some_and(|n| n.has_children && n.expanded != t.model.is_expanded(id))
        {
            // on_toggle is the next callback for this modified branch. No
            // dispatch yet; one compound source decision for the row press.
            t.compound = Some((id.to_owned(), t.model.is_expanded(id)));
            return;
        }
        dispatch(s, stamp, &pick, fence, Action::Select { key: id.into() });
    })
    .on_toggle(move |s, id, open, _tx| {
        let Some(t) = current_mut(s, &toggle, fence) else {
            return;
        };
        let compound = match t.compound.take() {
            Some((k, o)) if k == id && o == open => true,
            Some(_) => {
                t.restore();
                return;
            }
            None => false,
        };
        if !t
            .source
            .node(id)
            .is_some_and(|n| n.has_children && n.expanded != open)
            || t.model.is_expanded(id) != open
        {
            t.restore();
            return;
        }
        let action = if compound {
            Action::SelectExpand {
                key: id.into(),
                open,
            }
        } else {
            Action::Expand {
                key: id.into(),
                open,
            }
        };
        dispatch(s, stamp, &toggle, fence, action);
    })
    .on_open(move |s, id, _tx| {
        dispatch(s, stamp, &activate, fence, Action::Open { key: id.into() })
    })
    .row_el(move |s, _label, r, node_row| {
        // Even a passive mounted owner tree preserves source row/branch
        // presentation, rather than inventing a selectable dummy. Explicitly
        // noninteractive at both row and root until trusted source authority.
        let node_row=if passive {node_row.disabled(true).focusable(false)} else {node_row};
        // More is an independent command, not a fake business/selectable row.
        // Place outside Rune's row press handler so no select/toggle is emitted.
        let Some(node) = rendered.node(r.id) else {
            return node_row;
        };
        if !node.expanded {
            return node_row;
        }
        let status = match &node.children {
            Children::Loading { .. } => text("Loading...")
                .font(rune::TextStyle::new(11., 400.))
                .color(s.theme.kit().c.text_base)
                .role("status"),
            Children::Partial { continuation } => {
                let name = accessory.clone();
                let parent = node.key.clone();
                let continuation = continuation.clone();
                let key = more_key(&name, &parent);
                let keyboard = (name.clone(), parent.clone(), continuation.clone());
                let label = s
                    .nav
                    .owner_trees
                    .get(&name)
                    .filter(|t| t.fence == fence && Arc::ptr_eq(&t.source, &rendered))
                    .and_then(|t| t.more_labels.get(&parent))
                    .cloned()
                    .unwrap_or_else(|| format!("More children for {}", node.label));
                Button::new("More")
                    .control_size(ControlSize::Small)
                    .disabled(!fence.scope.interactive || !node.enabled)
                    .on_press(move |s: &mut WindowState, _tx: &mut rune::Tx| {
                        dispatch(
                            s,
                            stamp,
                            &name,
                            fence,
                            Action::MoreChildren {
                                parent: parent.clone(),
                                continuation: continuation.clone(),
                            },
                        );
                    })
                    .build(s.theme.kit())
                    .key(key)
                    .label(label)
                    // More is independently reachable by keyboard, even
                    // inside the Tree's roving-focus group. Intercept its
                    // activation before the ancestor Tree root interprets
                    // Enter as Open on the business cursor.
                    .tab_always(true)
                    .on_key(move |s: &mut WindowState, ev, tx| {
                        if ev.key != rune::Key::Enter
                            && !matches!(&ev.key, rune::Key::Text(t) if t == " ")
                        {
                            return false;
                        }
                        if ev.mods == rune::Mods::NONE && !tx.key_repeat() {
                            dispatch(
                                s,
                                stamp,
                                &keyboard.0,
                                fence,
                                Action::MoreChildren {
                                    parent: keyboard.1.clone(),
                                    continuation: keyboard.2.clone(),
                                },
                            );
                        }
                        true
                    })
                    .press_on_return()
            }
            _ => return node_row,
        };
        row()
            .w_full()
            .h_full()
            .align(rune::Align::Center)
            .child(node_row.grow(1.0).min_w(0.))
            .child(status)
    })
    .build(s, s.theme.kit());
    if passive { tree.disabled(true).focusable(false) } else { tree }
}

#[cfg(test)]
#[path = "gui_owner_tree_tests.rs"]
mod tests;
