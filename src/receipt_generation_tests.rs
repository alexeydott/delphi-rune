// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Test the fail-closed boundary with a private allocator: never manipulate the global
//! source or let worker/test execution order decide whether another host can load.
use super::*;
use crate::{ribbon::RibbonModel, OUT_OF_RANGE};
use std::collections::HashSet;

fn scene() -> UiNode {
    let mut tree: UiNode = serde_json::from_str(r#"{"kind":"form","name":"Root","children":[{"kind":"ribbon","name":"R"},{"kind":"widget","name":"E","widget":{"type":"code_editor","label":"Editor","text":"old"}}]}"#).unwrap();
    tree.prepare(&mut HashSet::new()).unwrap();
    tree
}

fn ribbon() -> RibbonModel {
    RibbonModel::parse(r#"<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs><tab id="home" label="Home"><group id="io" label="Tools"><button id="s" label="Save"/></group></tab></tabs></ribbon></customUI>"#).unwrap()
}

#[test]
fn receipt_generation_exhaustion_preserves_both_active_models() {
    let last = AtomicU64::new(u64::MAX - 2);
    let mut state = State::default();
    state.replace_tree_from(scene(), &last).unwrap();
    assert_eq!(state.stamp.epoch, u64::MAX - 1);
    state.install_ribbon_from("R", ribbon(), &last).unwrap();
    let stamp = state.stamp;
    let model = state.ribbon_model("R", false).unwrap();
    assert_eq!(model.generation, u64::MAX);
    assert_eq!(state.replace_tree_from(scene(), &last), Err(OUT_OF_RANGE));
    assert_eq!(state.install_ribbon_from("R", ribbon(), &last), Err(OUT_OF_RANGE));
    assert_eq!(state.stamp, stamp);
    assert!(Arc::ptr_eq(&model, &state.ribbon_model("R", false).unwrap()));
    let snapshot = serde_json::to_value(state.control_snapshot("E".into()).unwrap()).unwrap();
    assert_eq!(snapshot["generation"].as_u64(), Some(u64::MAX - 1));
    assert_eq!(snapshot["widget"]["text"], "old");
    assert_eq!(last.load(Ordering::Relaxed), u64::MAX);
}
