// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! FIFO-owned controlled widget model and modal scope. No owner callback runs on this worker.
use super::*;
use crate::controls::{Control, Spec};
use serde::Serialize;

#[derive(Default)]
pub(super) struct Scopes {
    pub(super) any: bool,
    pub(super) dirty: bool,
    has_ribbon: bool,
    // Only mixed legacy/widget trees need this index; passive paint nodes
    // and ordinary legacy-only stress documents allocate no entries.
    legacy_intervals: std::collections::HashMap<String, (bool, u64)>,
    pub(super) modal: Option<String>,
}
impl Scopes {
    pub(super) fn new(root: &UiNode) -> Self {
        if !root.has_widgets {
            return Self::default();
        }
        fn visit(n: &UiNode, s: &mut Scopes) {
            s.has_ribbon |= n.kind == "ribbon";
            if let Some(w) = &n.widget {
                s.any = true;
                if w.spec.open() == Some(true) && w.spec.modal() {
                    s.modal = Some(n.name.clone());
                }
            }
            for c in &n.children {
                visit(c, s)
            }
        }
        let mut s = Self::default();
        visit(root, &mut s);
        s
    }
}
pub(super) fn open_file(m: &crate::ribbon::RibbonModel) -> bool {
    m.backstage
        .as_ref()
        .is_some_and(|b| b.open && m.effectively_visible(&b.id) && m.effectively_enabled(&b.id))
}
#[derive(Serialize)]
pub(crate) struct Snapshot {
    version: u8,
    id: String,
    generation: u64,
    revision: u64,
    #[serde(serialize_with = "write_spec")]
    widget: Arc<Spec>,
}
fn write_spec<S: serde::Serializer>(value: &Arc<Spec>, s: S) -> Result<S::Ok, S::Error> {
    value.as_ref().serialize(s)
}

impl State {
    /// Owner tables also require the continuously eligible interval for a
    /// legacy-mounted control. Enable the same scope tracking on demand only
    /// after a successful owner installation, never for plain legacy trees.
    pub(super) fn activate_owner_table_scope(&mut self) {
        if !self.widget_scopes.any {
            fn has_ribbon(n: &UiNode) -> bool {
                n.kind == "ribbon" || n.children.iter().any(has_ribbon)
            }
            self.widget_scopes.has_ribbon = self.tree.as_ref().is_some_and(has_ribbon);
            self.widget_scopes.any = true;
        }
        self.invalidate_control_scope();
    }

    pub(super) fn owner_table_scope(&self, name: &str) -> Result<(bool, u64), Code> {
        self.widget_scopes.legacy_intervals.get(name).copied().ok_or(crate::HOST_ERROR)
    }

    pub(crate) fn invalidate_control_scope(&mut self) {
        if self.widget_scopes.any {
            self.stamp.control_scope = self.stamp.control_scope.wrapping_add(1);
            self.widget_scopes.dirty = true;
        }
    }
    #[cfg(any(windows, target_os = "linux"))]
    pub(super) fn check_origin(&self, stamp: ViewStamp, name: &str) -> Result<(), Code> {
        self.check_epoch(stamp)?;
        if stamp.control_scope != self.stamp.control_scope
            && self
                .widget_scopes
                .legacy_intervals
                .get(name)
                .is_some_and(|(_, since)| *since > stamp.control_scope)
        {
            return Err(crate::STALE);
        }
        Ok(())
    }
    fn blocked_by_other_surface(&self) -> bool {
        (self.widget_scopes.has_ribbon
            && self
                .tree
                .as_ref()
                .and_then(UiNode::foremost_ribbon_file)
                .is_some())
            || self
                .overlays
                .popup
                .as_ref()
                .and_then(|p| {
                    self.tree
                        .as_ref()
                        .and_then(|n| crate::overlay_model::target(n, &p.name))
                })
                .is_some_and(|o| {
                    matches!(
                        o.kind,
                        crate::overlay_model::Kind::ContextMenu
                            | crate::overlay_model::Kind::Popover
                            | crate::overlay_model::Kind::Modal
                    )
                })
    }
    fn may_open_control(&mut self, id: &str, modal: bool) -> Result<(), Code> {
        if self.blocked_by_other_surface()
            || (modal && self.widget_scopes.modal.as_deref().is_some_and(|n| n != id))
            || self.node(id, true).is_err()
        {
            return Err(crate::STALE);
        }
        Ok(())
    }
    pub(super) fn reconcile_control_scopes(&mut self) {
        self.widget_scopes.dirty = false;
        if !self.widget_scopes.any {
            return;
        }
        let Some(root) = self.tree.as_mut() else {
            return;
        };
        let legacy = self
            .overlays
            .popup
            .as_ref()
            .and_then(|p| {
                crate::overlay_model::target(root, &p.name)
                    .filter(|o| {
                        matches!(
                            o.kind,
                            crate::overlay_model::Kind::ContextMenu
                                | crate::overlay_model::Kind::Popover
                                | crate::overlay_model::Kind::Modal
                        )
                    })
                    .map(|_| p.name.clone())
            })
            .or_else(|| {
                if self.widget_scopes.has_ribbon {
                    root.foremost_ribbon_file().map(str::to_owned)
                } else {
                    None
                }
            });
        // Only a genuinely nested legacy surface retains its typed parent. A
        // dialog from a different owner retires the panel, not the dialog.
        self.widget_scopes.modal = self.widget_scopes.modal.take().filter(|id| {
            root.find(id, true).is_some_and(|owner| {
                legacy
                    .as_ref()
                    .is_none_or(|n| owner.find(n, true).is_some())
            })
        });
        // A passive legacy hint is painted after new panel layers. Retire
        // an old background session, but retain hints anchored inside the panel.
        if let (Some(front), Some(hint)) = (&self.widget_scopes.modal, &self.overlays.popup) {
            let exterior_hint = crate::overlay_model::target(root, &hint.name)
                .is_some_and(|o| o.kind == crate::overlay_model::Kind::Tooltip)
                && root
                    .find(front, true)
                    .is_none_or(|m| m.find(&hint.name, true).is_none());
            if exterior_hint {
                self.overlays.popup = None;
            }
        }
        fn walk(
            n: &mut UiNode,
            parent: bool,
            inside: bool,
            front: Option<&str>,
            legacy: Option<&str>,
            token: u64,
            origins: &mut std::collections::HashMap<String, (bool, u64)>,
        ) -> bool {
            let active = parent && n.visible && n.enabled;
            let is_front = Some(n.name.as_str()) == front;
            let inside = inside || is_front;
            let eligible = active && (front.is_none() || inside);
            let mut closed = false;
            if let Some(w) = n.widget.as_mut() {
                if w.spec.open() == Some(true) && (!eligible || (legacy.is_some() && !is_front)) {
                    w.close_quietly();
                    closed = true;
                }
                let reachable = eligible && legacy.is_none();
                if !reachable {
                    w.pause_media_quietly();
                }
                if w.reachable != reachable {
                    w.reachable = reachable;
                    w.scope = token;
                }
            }
            // Capture eligibility intervals for existing controls that can dispatch
            // an event. An edit flush can re-enter Delphi and disable an unrelated
            // button; that must not suppress a different continuously eligible Save.
            let has_events = matches!(
                n.kind.as_str(),
                "button" | "edit" | "checkbox" | "list" | "input" | "ribbon"
            ) || n.data_nav.is_some()
                || n.overlay.is_some()
                || n.track_pointer
                || n.drag_group.is_some()
                || n.drop_group.is_some()
                || n.event_graphics
                    .as_ref()
                    .is_some_and(|e| e.file_drop || !e.shortcuts.is_empty());
            if has_events {
                let external_passive = n.data_nav.as_ref().is_some_and(|nav|
                    nav.0.owner_tree_external_passive);
                let allowed = !external_passive && eligible && legacy.is_none_or(|id| id == n.name);
                let since = if let Some((was, since)) = origins.get_mut(&n.name) {
                    if *was != allowed {
                        *was = allowed;
                        *since = token;
                    }
                    *since
                } else {
                    origins.insert(n.name.clone(), (allowed, token));
                    token
                };
                // Owner data versions are independent of interaction scope.
                // Publish an exact retirement token for the mounted widget,
                // including hide/show that happened between rendered frames.
                // Copy the bounded table only on its own eligibility transition,
                // never on unrelated commands or every frame.
                if let Some(nav) = n.data_nav.as_mut() {
                    if nav.0.owner_version.is_some() {
                        let scope = crate::data_nav::owner::Scope { interactive: allowed, token: since };
                        if nav.0.owner_scope != Some(scope) {
                            Arc::make_mut(&mut nav.0).owner_scope = Some(scope);
                        }
                    }
                }
            }
            let r = n.interactive_range();
            for i in 0..n.children.len() {
                let child = active && r.contains(&i) && n.permits_child(i, true);
                closed |= walk(
                    &mut n.children[i],
                    child,
                    inside,
                    front,
                    legacy,
                    token,
                    origins,
                );
            }
            closed
        }
        let closed = walk(
            root,
            true,
            false,
            self.widget_scopes.modal.as_deref(),
            legacy.as_deref(),
            self.stamp.control_scope,
            &mut self.widget_scopes.legacy_intervals,
        );
        if closed {
            self.invalidate_geometry();
        }
    }
    pub(super) fn validate_tree_receipts(root: &UiNode, generation: u64) -> Result<(), Code> {
        fn walk(n: &UiNode, g: u64) -> Result<(), Code> {
            if !n.has_widgets {
                return Ok(());
            }
            if let Some(w) = &n.widget {
                crate::rich_controls::receipt_fits(&n.name, g, w.revision, &w.spec)?
            }
            for c in &n.children {
                walk(c, g)?
            }
            Ok(())
        }
        walk(root, generation)
    }
    pub(crate) fn control_snapshot(&mut self, id: String) -> Result<Snapshot, Code> {
        let generation = self.stamp.epoch;
        let w = self
            .node(&id, false)?
            .widget
            .as_ref()
            .ok_or(UNKNOWN_CONTROL)?;
        Ok(Snapshot {
            version: 1,
            id,
            generation,
            revision: w.revision,
            widget: w.spec.clone(),
        })
    }
    fn publish_control(&mut self, id: &str, old: &Control, next: Control) -> Result<(), Code> {
        if matches!(next.spec.as_ref(), Spec::Media(m) if m.transport==crate::rich_controls::Transport::Playing)
            && !matches!(old.spec.as_ref(), Spec::Media(m) if m.transport==crate::rich_controls::Transport::Playing)
            && (!old.reachable || self.blocked_by_other_surface() || self.node(id, true).is_err())
        {
            return Err(crate::STALE);
        }
        crate::rich_controls::receipt_fits(id, self.stamp.epoch, next.revision, &next.spec)?;
        let before = old.spec.open();
        let after = next.spec.open();
        let modal = next.spec.modal();
        if before != after && after == Some(true) {
            self.may_open_control(id, modal)?;
        }
        let branch_change = match (old.spec.as_ref(), next.spec.as_ref()) {
            (Spec::Accordion { sections: a, .. }, Spec::Accordion { sections: b, .. }) => {
                a.len() != b.len()
                    || a.iter().zip(b).any(|(x, y)| {
                        x.key != y.key
                            || x.child != y.child
                            || x.expanded != y.expanded
                            || x.visible != y.visible
                            || x.enabled != y.enabled
                    })
            }
            _ => false,
        };
        self.node(id, false)?.widget = Some(next);
        if before != after {
            if after == Some(true) {
                if modal {
                    self.widget_scopes.modal = Some(id.to_owned());
                }
            } else if self.widget_scopes.modal.as_deref() == Some(id) {
                self.widget_scopes.modal = None;
            }
        }
        if before != after || branch_change {
            self.invalidate_geometry();
            if modal || branch_change {
                self.invalidate_control_scope();
            }
        }
        Ok(())
    }
    pub(crate) fn control_patch(
        &mut self,
        id: &str,
        p: crate::control_ffi::Patch,
    ) -> Result<bool, Code> {
        if p.generation != self.stamp.epoch {
            return Err(crate::STALE);
        }
        let node = self.node(id, false)?;
        let old = node.widget.as_ref().ok_or(UNKNOWN_CONTROL)?.clone();
        if p.revision != old.revision {
            return Err(crate::STALE);
        }
        let Some(next) = old.patch(p.set, &node.children)? else {
            return Ok(false);
        };
        self.publish_control(id, &old, next)?;
        Ok(true)
    }
}
#[cfg(any(windows, target_os = "linux"))]
impl GuiClient {
    pub(crate) fn control_gesture(
        &self,
        stamp: ViewStamp,
        id: &str,
        revision: u64,
        gesture: crate::controls::Gesture,
    ) -> Result<u64, Code> {
        let endpoint = self.0.upgrade().ok_or(HOST_ERROR)?;
        let name = id.to_owned();
        let target = name.clone();
        let (committed, dispatch) = endpoint.queue.run(move |s| {
            s.mutate_if(false, |s| {
                if stamp.epoch != s.stamp.epoch {
                    return Err(crate::STALE);
                }
                if s.blocked_by_other_surface() {
                    return Err(crate::STALE);
                }
                let generation = s.stamp.epoch;
                let node = s.node(&target, true).map_err(|_| crate::STALE)?;
                let old = node.widget.as_ref().ok_or(UNKNOWN_CONTROL)?.clone();
                if old.revision != revision || !old.reachable || stamp.control_scope < old.scope {
                    return Err(crate::STALE);
                }
                let Some((new, event, mut detail)) = old.gesture(gesture, &node.children)? else {
                    return Ok(((revision, None), false));
                };
                let changed = new.is_some();
                let receipt = new.as_ref().map_or(revision, |n| n.revision);
                let d = detail.as_object_mut().ok_or(HOST_ERROR)?;
                d.insert("id".into(), target.clone().into());
                d.insert("type".into(), old.spec.kind().into());
                d.insert("generation".into(), generation.into());
                d.insert("revision".into(), receipt.into());
                d.insert("version".into(), 1.into());
                d.insert(
                    "phase".into(),
                    (if event == "control_status" {
                        "status"
                    } else {
                        "commit"
                    })
                    .into(),
                );
                let payload = serde_json::to_string(&detail).map_err(|_| HOST_ERROR)?;
                if crate::rich_controls::is_rich(&old.spec)
                    && payload.len() >= crate::MAX_INPUT_BYTES
                {
                    return Err(crate::OUT_OF_RANGE);
                }
                if let Some(new) = new {
                    s.publish_control(&target, &old, new)?;
                }
                Ok(((receipt, Some((event, payload))), changed))
            })
        })?;
        if endpoint.events.callback.is_some() {
            if let Some((kind, data)) = dispatch {
                endpoint.events.emit(&name, kind, &data)?
            }
        }
        Ok(committed)
    }
}
