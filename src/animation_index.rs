// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Animation-owner lookups address the entire *model*, even when a page/control is
//! not mounted or is disabled. User-input lookups deliberately never use this cache.
use super::State;
use crate::{animation::configured, Code, UiNode, UNKNOWN_CONTROL};
use std::collections::HashMap;

/// A parent-link arena needs one edge per node, not one whole path per name.
/// Only authored animation names are duplicated; scratch is reused and bounded
/// by tree depth. Neither borrowed nodes nor pointers survive a command.
#[derive(Default)]
pub(super) struct AnimationIndex {
    edges: Vec<(usize, usize)>,
    named: HashMap<Box<str>, usize>,
    scratch: Vec<usize>,
}

impl AnimationIndex {
    fn build(root: &UiNode) -> Self {
        let mut index = Self::default();
        index.visit(root, 0, 0);
        index
    }

    fn visit(&mut self, node: &UiNode, parent: usize, child: usize) {
        let at = self.edges.len();
        self.edges.push((parent, child));
        if configured(node) {
            self.named.insert(node.name.as_str().into(), at);
        }
        for (i, c) in node.children.iter().enumerate() {
            self.visit(c, at, i);
        }
    }

    fn select(&mut self, name: &str) -> Option<&[usize]> {
        self.scratch.clear();
        let mut cursor = *self.named.get(name)?;
        while cursor != 0 {
            let (parent, child) = self.edges[cursor];
            self.scratch.push(child);
            cursor = parent;
        }
        self.scratch.reverse();
        Some(&self.scratch)
    }
}

fn lookup<'a>(mut node: &'a UiNode, path: &[usize]) -> Option<&'a UiNode> {
    for &i in path {
        node = node.children.get(i)?;
    }
    Some(node)
}

fn lookup_mut<'a>(mut node: &'a mut UiNode, path: &[usize]) -> Option<&'a mut UiNode> {
    for &i in path {
        node = node.children.get_mut(i)?;
    }
    Some(node)
}

impl State {
    /// Resolve an exact-case, authored owner target. Explicit topology changes
    /// invalidate the entire index; the verified slow fallback also handles a
    /// future in-place reorder, inserted control, or name/animation edit safely.
    pub(crate) fn animation_node(&mut self, name: &str) -> Result<&mut UiNode, Code> {
        let root = self.tree.as_mut().ok_or(UNKNOWN_CONTROL)?;
        let index = self
            .animation_index
            .get_or_insert_with(|| AnimationIndex::build(root));
        let valid = index
            .select(name)
            .and_then(|path| lookup(root, path))
            .is_some_and(|node| node.name == name && configured(node));
        if !valid {
            // Unknown caller-supplied names are not retained. The generic owner
            // DFS is intentionally only the recovery path, never per successful tick.
            if !root.find(name, false).is_some_and(|node| configured(node)) {
                index.named.remove(name);
                return Err(UNKNOWN_CONTROL);
            }
            *index = AnimationIndex::build(root);
            index.select(name).ok_or(UNKNOWN_CONTROL)?;
        }
        lookup_mut(root, &index.scratch).ok_or(UNKNOWN_CONTROL)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::animation::{apply, sample, PLAY};
    use serde_json::{json, Value};
    use std::collections::HashSet;
    use std::time::Instant;

    fn rect(name: &str, value: f32) -> Value {
        json!({"kind":"rect", "name":name, "w":12, "h":10, "value":value,
            "event_graphics":{"opacity_motion":[1.0,0.35]}})
    }

    fn tree(children: Vec<Value>) -> UiNode {
        let mut node: UiNode = serde_json::from_value(
            json!({"kind":"form","name":"Root","w":200,"h":120,"children":children}),
        )
        .unwrap();
        node.prepare(&mut HashSet::new()).unwrap();
        node
    }

    #[test]
    fn exact_owner_visibility_and_input_remain_separate() {
        let mut s = State::default();
        assert_eq!(s.animation_node("A").unwrap_err(), UNKNOWN_CONTROL);
        s.replace_tree(tree(vec![
            json!({"kind":"layout","name":"Closed","visible":false,"enabled":false,
                  "children":[rect("A",0.5)]}),
            json!({"kind":"rect","name":"Ordinary"}),
        ]));
        assert!(s.node("A", true).is_err());
        let target = s.animation_node("A").unwrap();
        assert_eq!(sample(target, Instant::now()).unwrap().position, 0.5);
        assert!(s.node("A", true).is_err());
        assert_eq!(s.animation_node("a").unwrap_err(), UNKNOWN_CONTROL);
        assert_eq!(s.animation_node("Ordinary").unwrap_err(), UNKNOWN_CONTROL);
    }

    #[test]
    fn replace_epoch_and_stale_paths_cannot_mutate_another_control() {
        let mut s = State::default();
        s.replace_tree(tree(vec![rect("A", 0.1), rect("B", 0.2)]));
        assert_eq!(s.animation_node("A").unwrap().value, 0.1);
        // Deliberately omit the normal topology invalidation: recovery must be safe.
        s.tree.as_mut().unwrap().children.swap(0, 1);
        s.animation_node("A").unwrap().value = 0.7;
        assert_eq!(s.animation_node("B").unwrap().value, 0.2);
        s.tree.as_mut().unwrap().children.pop(); // A
        assert_eq!(s.animation_node("A").unwrap_err(), UNKNOWN_CONTROL);
        let mut new_tree = tree(vec![rect("Added", 0.3)]);
        s.tree
            .as_mut()
            .unwrap()
            .children
            .append(&mut new_tree.children);
        assert_eq!(s.animation_node("Added").unwrap().value, 0.3);
        s.replace_tree(tree(vec![rect("A", 0.4)]));
        assert!(s.animation_index.is_none());
        assert_eq!(s.animation_node("A").unwrap().value, 0.4);
        assert_eq!(s.animation_node("Added").unwrap_err(), UNKNOWN_CONTROL);
    }

    #[test]
    fn errors_and_repeated_unknown_names_never_publish_or_grow_names() {
        let mut s = State::default();
        s.replace_tree(tree(vec![rect("One", 0.6)]));
        let now = Instant::now();
        let original = sample(s.animation_node("One").unwrap(), now).unwrap();
        let err = apply(s.animation_node("One").unwrap(), now, PLAY, 2., 1000).unwrap_err();
        assert_eq!(err, crate::OUT_OF_RANGE);
        let after = sample(s.animation_node("One").unwrap(), now).unwrap();
        assert_eq!(
            (original.phase, original.position),
            (after.phase, after.position)
        );
        assert_eq!(s.tree.as_ref().unwrap().controlled_animation_count, 0);
        for i in 0..50 {
            assert_eq!(
                s.animation_node(&format!("absent-{i}")).unwrap_err(),
                UNKNOWN_CONTROL
            );
        }
        let cached = s.animation_index.as_ref().unwrap();
        assert_eq!((cached.named.len(), cached.edges.len()), (1, 2));
    }
}
