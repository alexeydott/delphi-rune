// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Identity and geometry witness for the bounded embedded Ribbon menu presenter.
//! Changing the presentation key would remount focus and menu state. Instead,
//! mark the actual Kit menu surfaces, never the full-window dismiss scrim.
use super::*;
use std::sync::atomic::{AtomicU64, Ordering};

static NEXT_MARK: AtomicU64 = AtomicU64::new(1);

/// Zero is permanently invalid. Exhaustion must fail closed, not reuse an
/// identity or expose an allocator address to diagnostics.
pub(in crate::gui) fn next_overlay_mark() -> u64 {
    NEXT_MARK
        .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
        .unwrap_or(0)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(in crate::gui) enum SurfaceRole { Menu, Dialog }
#[derive(Clone, Debug, PartialEq, Eq)]
pub(in crate::gui) struct SurfaceKey {
    pub key:String,
    pub role:SurfaceRole,
    // Child dialog lifecycle must not rotate surviving parent menu markers.
    child_mark:Option<u64>,
}
impl SurfaceKey {
    fn menu(key:String)->Self{Self{key,role:SurfaceRole::Menu,child_mark:None}}
    fn dialog(key:String,mark:u64)->Self{Self{key,role:SurfaceRole::Dialog,child_mark:Some(mark)}}
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(in crate::gui) enum MenuPlan {
    Closed,
    Unsupported,
    Open {
        token: u64,
        mark: u64,
        revision: u64,
        keys: Vec<SurfaceKey>,
    },
}
impl MenuPlan {
    pub(in crate::gui) fn token(&self) -> u64 {
        if let Self::Open { token, .. } = self {
            *token
        } else {
            0
        }
    }
    pub(in crate::gui) fn marker(&self, key: &str) -> Option<String> {
        let Self::Open {
            token,
            mark,
            revision,
            keys,
        } = self
        else {
            return None;
        };
        let surface=keys.iter().find(|k|k.key==key)?;
        let mark=surface.child_mark.unwrap_or(*mark);
        // Not an authored semantic ID or a pointer. This witness is attached
        // to an existing surface only while the opt-in presenter is enabled.
        Some(format!("rune-overlay-{token}-{mark}-{revision}-{key}"))
    }
}

/// First bounded phase supports plain menu rows and drop-down choices only.
/// Native editors, collections, custom controls and other modal surfaces need
/// their own geometry and cancellation semantics; never approximate them.
fn supported(m: &Model, c: &Control, depth: usize) -> bool {
    if depth > 32 {
        return false;
    }
    match c.kind {
        Kind::Menu | Kind::Group | Kind::SplitButton => {
            visible(m, &c.children).all(|v| supported(m, v, depth + 1))
        }
        Kind::DropDown
        | Kind::Button
        | Kind::ToggleButton
        | Kind::Hyperlink
        | Kind::Label
        | Kind::Separator
        | Kind::MenuSeparator | Kind::DateField | Kind::SearchBox => true,
        _ => false,
    }
}
fn is_plain_menu(c: &Control) -> bool {
    matches!(
        c.kind,
        Kind::Menu | Kind::Group | Kind::SplitButton | Kind::DropDown
    )
}

pub(in crate::gui) fn inspect_plan(s: &WindowState) -> MenuPlan {
    if !s.ribbon_ui.popup_geometry {
        return MenuPlan::Closed;
    }
    if s.ribbon_ui.file_mount.is_some()
        || s.ribbon_ui.chrome.is_customizing()
        || s.ribbon_ui.utilities.modal()
        || blocked_by_app_overlay(&s.snapshot)
    {
        return MenuPlan::Unsupported;
    }
    let date=super::dates::geometry(s);
    let Some(p) = &s.ribbon_ui.popup else {
        return date.map_or(MenuPlan::Closed,|(token,mark,revision,key)|MenuPlan::Open{
            token,mark,revision,keys:vec![SurfaceKey::dialog(key,mark)],
        });
    };
    let Some(m) = p.owner.doc(s) else {
        return MenuPlan::Unsupported;
    };
    let Some(root) = m.controls.get(&p.id) else {
        return MenuPlan::Unsupported;
    };
    if p.overlay_token == 0
        || p.overlay_mark == 0
        || !is_plain_menu(root)
        || !m.can_activate(&root.id)
        || !supported(m, root, 0)
    {
        return MenuPlan::Unsupported;
    }
    // The pinned Kit uses <root key>-menu and <explicit row key>-sub-menu.
    // Validate the real parent path, not merely a depth or an arbitrary key.
    let mut keys = vec![SurfaceKey::menu(format!("{}-menu", p.owner.key("popup", &p.id)))];
    let mut parent = &p.id;
    for id in &p.path {
        let Some(c) = m.controls.get(id) else {
            return MenuPlan::Unsupported;
        };
        if c.parent.as_deref() != Some(parent.as_str())
            || !is_plain_menu(c)
            || !m.can_activate(id)
            || !has_entries(m, c)
        {
            return MenuPlan::Unsupported;
        }
        keys.push(SurfaceKey::menu(format!("{}-sub-menu", p.owner.key("entry", id))));
        parent = id;
    }
    if let Some((_,child_mark,revision,key))=date{
        if revision!=m.revision||child_mark==0||keys.len()>=33{return MenuPlan::Unsupported;}
        keys.push(SurfaceKey::dialog(key,child_mark));
    }
    MenuPlan::Open {
        token: p.overlay_token,
        mark: p.overlay_mark,
        revision: m.revision,
        keys,
    }
}

pub(super) fn mark_surfaces(s: &WindowState, layers: &mut [El]) {
    let plan = inspect_plan(s);
    let MenuPlan::Open { ref keys, .. } = plan else {
        return;
    };
    for layer in layers {
        let Some(key) = layer.key_ref().filter(|key| keys.iter().any(|k|k.key.as_str()==*key)) else {
            continue;
        };
        let marker = plan.marker(key).expect("open menu");
        *layer = std::mem::replace(layer, el()).test_id(marker);
    }
}

pub(in crate::gui) fn configure_geometry(s: &mut WindowState, enabled: bool) {
    if s.ribbon_ui.popup_geometry == enabled {
        return;
    }
    s.ribbon_ui.popup_geometry = enabled;
    if let Some(p) = &mut s.ribbon_ui.popup {
        let mark = if enabled { next_overlay_mark() } else { 0 };
        p.overlay_token = mark;
        p.overlay_mark = mark;
    }
}

/// Close the expected plain menu gesture without replaying a click, issuing an
/// owner command, or stealing OS focus from a native sibling. The caller must
/// separately check the session, binding and viewport fence and schedule draw.
pub(in crate::gui) fn dismiss_geometry(s: &mut WindowState, expected_token: u64) -> bool {
    if expected_token == 0 || inspect_plan(s).token() != expected_token {
        return false;
    }
    let date_closed=super::dates::dismiss_geometry(s,super::dates::CloseDisposition::Structural);
    let Some(p) = &s.ribbon_ui.popup else {
        return date_closed;
    };
    if let Some(b)=p.managed.clone(){super::super::owner_menu::retire(s,&b);true}else{Gate::new(p).dismiss(&mut s.ribbon_ui)}
}


/// Exact owner attestation is separate from programmatic invalidation.
pub(in crate::gui) fn dismiss_geometry_observed(
    s:&mut WindowState,fence:crate::host::NativeMenuFence,reason:crate::ribbon::owner_menu::actor::CloseReason
)->bool{
    if fence.popup==0||inspect_plan(s).token()!=fence.popup{return false;}
    let date_closed=super::dates::dismiss_geometry(s,super::dates::CloseDisposition::Away);
    let Some(p)=&s.ribbon_ui.popup else{return date_closed};
    if let Some(b)=p.managed.clone(){super::super::owner_menu::dismiss_observed(s,&b,fence,reason)}
    else{Gate::new(p).dismiss(&mut s.ribbon_ui)}
}
