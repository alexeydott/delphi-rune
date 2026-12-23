// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Bounded declarative FMX popup descriptors and host-owned transient identities.
use crate::{Code, UiNode, INVALID_SCHEMA, STALE, UNKNOWN_CONTROL};
use serde::Deserialize;
use std::collections::HashSet;
use std::time::Instant;

#[derive(Clone, Copy, PartialEq, Eq, Debug, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Kind {
    ContextMenu,
    Tooltip,
    Popover,
    Toast,
    Modal,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Action {
    pub id: String,
    pub label: String,
}
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Spec {
    pub kind: Kind,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub body: String,
    #[serde(default)]
    pub actions: Vec<Action>,
    #[serde(default)]
    pub dismiss_label: String,
    /// Zero keeps a notification until dismissed, otherwise between 1000 and 60000 ms.
    #[serde(default = "default_timeout")]
    pub duration_ms: u32,
}
fn default_timeout() -> u32 {
    5000
}
fn line(s: &str, max: usize) -> bool {
    s.len() <= max && !s.contains('\0')
}
impl Spec {
    pub(crate) fn validate(&self, node_kind: &str) -> Result<(), Code> {
        use Kind::*;
        if node_kind != "button"
            || !line(&self.title, 512)
            || !line(&self.body, 4096)
            || !line(&self.dismiss_label, 256)
            || self.actions.len() > 16
            || !(self.duration_ms == 0 || (1000..=60000).contains(&self.duration_ms))
            || match self.kind {
                ContextMenu => self.actions.is_empty(),
                Tooltip => self.body.trim().is_empty() || !self.actions.is_empty(),
                Popover | Modal => self.title.trim().is_empty(),
                Toast => self.title.trim().is_empty() || self.actions.len() > 1,
            }
        {
            return Err(INVALID_SCHEMA);
        }
        let mut ids = HashSet::new();
        if self.actions.iter().any(|a| {
            a.id.is_empty()
                || a.id.len() > 96
                || !a
                    .id
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_' | b'.'))
                || !ids.insert(&a.id)
                || !line(&a.label, 256)
                || a.label.trim().is_empty()
        }) {
            return Err(INVALID_SCHEMA);
        }
        Ok(())
    }
}
/// Popup lookup is exact and respects hidden/disabled ancestors, even after reentrant patches.
pub(crate) fn target<'a>(node: &'a UiNode, name: &str) -> Option<&'a Spec> {
    if !node.visible || !node.enabled {
        return None;
    }
    if node.name == name {
        return node.overlay.as_ref();
    }
    node.interactive_indices()
        .find_map(|i| target(&node.children[i], name))
}
#[derive(Clone, Debug)]
pub(crate) struct Open {
    pub name: String,
    pub serial: u64,
    pub point: Option<[f32; 2]>,
    pub at: Instant,
}
#[derive(Clone, Default, Debug)]
pub(crate) struct Sessions {
    serial: u64,
    pub popup: Option<Open>,
    pub toast: Option<Open>,
}
impl Sessions {
    fn slot_mut(&mut self, k: Kind) -> &mut Option<Open> {
        if k == Kind::Toast {
            &mut self.toast
        } else {
            &mut self.popup
        }
    }
    pub(crate) fn open(
        &mut self,
        name: &str,
        k: Kind,
        point: Option<[f32; 2]>,
    ) -> Result<bool, Code> {
        // Mouse overlap or delayed focus cannot replace an interactive overlay with a tooltip.
        if k == Kind::Tooltip && self.popup.is_some() {
            return Ok(false);
        }
        self.serial = self.serial.checked_add(1).ok_or(crate::OUT_OF_RANGE)?;
        let entry = Open {
            name: name.to_owned(),
            serial: self.serial,
            point,
            at: Instant::now(),
        };
        *self.slot_mut(k) = Some(entry);
        Ok(true)
    }
    pub(crate) fn close(&mut self, name: &str, k: Kind, serial: Option<u64>) -> Result<bool, Code> {
        let slot = self.slot_mut(k);
        if slot
            .as_ref()
            .is_none_or(|x| x.name != name || serial.is_some_and(|n| x.serial != n))
        {
            return if serial.is_some() {
                Err(STALE)
            } else {
                Ok(false)
            };
        }
        *slot = None;
        Ok(true)
    }
    pub(crate) fn prune(&mut self, tree: Option<&UiNode>) {
        for slot in [&mut self.popup, &mut self.toast] {
            if slot.as_ref().is_some_and(|open| {
                tree.and_then(|root| target(root, &open.name)).is_none_or(|spec|
                    // Retire the existing passive session silently. Hiding it only
                    // at paint time would resurrect it when Backstage closes.
                    spec.kind == Kind::Tooltip && tree.and_then(UiNode::foremost_ribbon_file).is_some())
            }) {
                *slot = None;
            }
        }
    }
}
impl crate::host::State {
    pub(crate) fn show_overlay(
        &mut self,
        name: &str,
        open: bool,
        point: Option<[f32; 2]>,
    ) -> Result<bool, Code> {
        // An explicit owner operation may present a dialog from another branch.
        // Genuine pointer origins are checked against the foreground scope in GuiClient.
        let kind = self.tree.as_mut().and_then(|root| root.find(name,open)).ok_or(UNKNOWN_CONTROL)?
            .overlay
            .as_ref()
            .ok_or(UNKNOWN_CONTROL)?
            .kind;
        if open && kind == Kind::Tooltip
            && (self.tree.as_ref().and_then(UiNode::foremost_ribbon_file).is_some()
                || self.node(name, true).is_err())
        {
            return Ok(false);
        }
        if open {
            self.overlays.open(name, kind, point)
        } else {
            self.overlays.close(name, kind, None)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};

    fn api(spec: Value) -> Result<(), Code> {
        serde_json::from_value::<Spec>(spec)
            .map_err(|_| INVALID_SCHEMA)?
            .validate("button")
    }

    #[test]
    fn descriptors_bound_untrusted_blueprint_fields_and_reserve_action_identity() {
        let act = json!({"id":"pin.1","label":"Pin"});
        assert_eq!(
            api(json!({"kind":"context_menu","actions":[act.clone()]})),
            Ok(())
        );
        assert_eq!(
            api(json!({"kind":"context_menu","actions":[act.clone(),act.clone()]})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"tooltip","body":"One hint","actions":[act.clone()]})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"toast","title":"Done","actions":vec![act.clone();17]})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"toast","title":"Done","duration_ms":0})),
            Ok(())
        );
        assert_eq!(
            api(json!({"kind":"toast","title":"Done","duration_ms":999})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"modal","title":" ","actions":[]})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"popover","title":"a","body":"x".repeat(4097)})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"popover","title":"a","href":"outside"})),
            Err(INVALID_SCHEMA)
        );
        assert_eq!(
            api(json!({"kind":"context_menu","actions":[{"id":" ","label":"x"}]})),
            Err(INVALID_SCHEMA)
        );
    }

    #[test]
    fn notification_and_one_popup_are_independent_and_stale_results_cannot_close_a_reopen() {
        let mut s = Sessions::default();
        assert_eq!(s.open("help", Kind::Tooltip, None), Ok(true));
        assert_eq!(s.open("help", Kind::Tooltip, None), Ok(false));
        s.open("publish", Kind::Modal, None).unwrap();
        let initial = s.popup.as_ref().unwrap().serial;
        assert_eq!(s.open("help", Kind::Tooltip, None), Ok(false));
        s.open("news", Kind::Toast, None).unwrap();
        assert_eq!(s.popup.as_ref().unwrap().name, "publish");
        s.open("publish", Kind::Modal, None).unwrap();
        assert_eq!(s.close("publish", Kind::Modal, Some(initial)), Err(STALE));
        assert_eq!(s.close("help", Kind::Tooltip, None), Ok(false));
        assert_eq!(s.close("publish", Kind::Modal, None), Ok(true));
        assert_eq!(s.toast.as_ref().unwrap().name, "news");
    }

    #[test]
    fn hidden_or_disabled_ancestors_remove_only_their_own_transient() {
        let mut tree:UiNode=serde_json::from_value(json!({"name":"F","kind":"form","children":[{"name":"page","kind":"layout","children":[{"name":"M","kind":"button","overlay":{"kind":"modal","title":"Confirm"}}]},{"name":"T","kind":"button","overlay":{"kind":"toast","title":"Done"}}]})).unwrap();
        let mut s = Sessions::default();
        assert!(target(&tree, "M").is_some());
        s.open("M", Kind::Modal, None).unwrap();
        s.open("T", Kind::Toast, None).unwrap();
        tree.children[0].visible = false;
        s.prune(Some(&tree));
        assert!(s.popup.is_none() && s.toast.is_some());
        tree.children[0].visible = true;
        tree.children[0].enabled = false;
        assert!(target(&tree, "M").is_none());
        s.prune(None);
        assert!(s.toast.is_none());
    }
    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn public_abi_rejects_bad_targets_and_retired_gui_actions() {
        use crate::*;
        use std::{ffi::CString, ptr::null_mut};
        let _window_test = crate::host::WINDOW_TEST_LOCK
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let raw = rune_host_create(None, null_mut());
        struct Guard(*mut RuneHost);
        impl Drop for Guard {
            fn drop(&mut self) {
                assert_eq!(unsafe { rune_host_destroy(self.0) }, crate::OK);
            }
        }
        assert!(!raw.is_null());
        let _guard = Guard(raw);
        let wire=CString::new(json!({"name":"F","kind":"form","children":[{"name":"P","kind":"layout","children":[{"name":"M","kind":"button","overlay":{"kind":"modal","title":"Confirm","actions":[{"id":"ok","label":"Yes"}]}}]},{"name":"T","kind":"button","overlay":{"kind":"toast","title":"Done"}}]}).to_string()).unwrap();
        let host = unsafe { &*raw };
        let name_m = c"M";
        let name_t = c"T";
        unsafe {
            assert_eq!(rune_bridge_load_tree(raw, wire.as_ptr()), OK);
        }
        let scope = host.open_gui().unwrap();
        let gui = scope.client();
        unsafe {
            assert_eq!(
                rune_bridge_set_overlay_open(raw, c"missing".as_ptr(), 1),
                UNKNOWN_CONTROL
            );
            assert_eq!(
                rune_bridge_set_overlay_open(raw, c"F".as_ptr(), 1),
                UNKNOWN_CONTROL
            );
            assert_eq!(
                rune_bridge_set_overlay_open(raw, name_m.as_ptr(), 2),
                BAD_ARGUMENT
            );
            assert_eq!(rune_bridge_set_overlay_open(raw, name_m.as_ptr(), 1), OK);
            assert_eq!(rune_bridge_set_overlay_open(raw, name_t.as_ptr(), 1), OK);
        }
        let snap = gui.snapshot(None).unwrap().unwrap();
        let old = snap.overlays.popup.unwrap().serial;
        assert!(snap.overlays.toast.is_some());
        assert_eq!(
            gui.finish_overlay(snap.stamp, "M", old, Some("invented"), "action"),
            Err(UNKNOWN_CONTROL)
        );
        unsafe {
            assert_eq!(rune_bridge_set_overlay_open(raw, name_m.as_ptr(), 1), OK);
        }
        assert_eq!(
            gui.finish_overlay(snap.stamp, "M", old, Some("ok"), "action"),
            Err(STALE)
        );
        unsafe {
            assert_eq!(
                rune_bridge_patch_visibility(raw, c"[{\"name\":\"P\",\"visible\":false}]".as_ptr()),
                OK
            );
            assert_eq!(
                rune_bridge_set_overlay_open(raw, name_m.as_ptr(), 1),
                UNKNOWN_CONTROL
            );
        }
        let hidden = gui.snapshot(None).unwrap().unwrap();
        assert!(hidden.overlays.popup.is_none() && hidden.overlays.toast.is_some());
        unsafe {
            assert_eq!(rune_bridge_load_tree(raw, wire.as_ptr()), OK);
        }
        let fresh = gui.snapshot(None).unwrap().unwrap();
        assert!(fresh.overlays.popup.is_none() && fresh.overlays.toast.is_none());
        assert_eq!(
            gui.finish_overlay(snap.stamp, "M", old, Some("ok"), "action"),
            Err(STALE)
        );
    }
}
