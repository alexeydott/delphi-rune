// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Actual embedded managed-menu presentation and native input provenance.
//! No current ordinal/path lookup may mint a source action after re-render.
use super::*;
use crate::{
    host::OwnerMenuView,
    ribbon::owner_menu::actor::{Branch, CloseReason, Owner as ActorOwner, Proof, Trigger},
};
use std::collections::{BTreeMap, VecDeque};
#[path="gui_ribbon_owner_switch.rs"]
pub(in crate::gui) mod switches;

#[derive(Clone)]
struct Hit {
    key: String,
    id: String,
    root: bool,
    row: Arc<Control>,
    rect: [f32; 4],
}
#[derive(Clone)]
struct Drawn {
    owner: ActorOwner,
    revision: u64,
    activation: u64,
    viewport: u64,
    frame: u64,
    branch: Option<Branch>,
    proof: Option<Proof>,
    hits: Arc<BTreeMap<String, Hit>>,
}
#[derive(Clone)]
enum Route {
    Click(Hit),
    Key,
    Hover(Hit),
    Outside,
}
#[derive(Clone)]
struct Captured {
    tag: u64,
    drawn: Drawn,
    route: Route,
    point: [f32; 2],
}
#[derive(Default)]
pub(in crate::gui) struct Ui {
    frame: u64,
    drawn: Option<Drawn>,
    inputs: VecDeque<Captured>,
    held: Option<Captured>,
    hover: Option<Captured>,
    keytips: Option<(ActorOwner, u64)>,
    switches:switches::Local,
}
impl Ui {
    pub(in crate::gui) fn retire(&mut self) {
        self.drawn = None;
        self.inputs.clear();
        self.held = None;
        self.hover = None;
        self.switches.retire();
    }
    fn push(&mut self, c: Captured) {
        if self.inputs.len() == 64 {
            self.inputs.pop_front();
        }
        self.inputs.push_back(c);
    }
    fn current(&self) -> Option<&Drawn> {
        self.drawn.as_ref()
    }
    fn peek(&self, tag: u64) -> Option<Captured> {
        self.inputs.iter().find(|c| c.tag == tag).cloned()
    }
    fn take(&mut self, tag: u64) -> Option<Captured> {
        let i = self.inputs.iter().position(|c| c.tag == tag)?;
        self.inputs.remove(i)
    }
}
fn same_hit(a: &Hit, b: &Hit) -> bool {
    a.key == b.key
        && a.id == b.id
        && a.root == b.root
        && a.rect == b.rect
        && Arc::ptr_eq(&a.row, &b.row)
}
fn contains(r: [f32; 4], p: [f32; 2]) -> bool {
    r.iter().chain(p.iter()).all(|n| n.is_finite())
        && r[2] > 0.
        && r[3] > 0.
        && p[0] >= r[0]
        && p[1] >= r[1]
        && p[0] < r[0] + r[2]
        && p[1] < r[1] + r[3]
}
fn same_scope(a: &Drawn, b: &Drawn) -> bool {
    a.owner == b.owner
        && a.revision == b.revision
        && a.activation == b.activation
        && a.viewport == b.viewport
        && a.branch == b.branch
}
fn token(v: &OwnerMenuView, id: &str) -> String {
    format!(
        "rune-managed-root-{}-{}-{}-{}-{}",
        v.owner.generation, v.model.revision, v.activation, v.viewport, id
    )
}
fn portal_token(b: &Branch, key: &str) -> String {
    format!(
        "rune-managed-portal-{}-{}-{}-{}",
        b.gesture, b.serial, b.model_revision, key
    )
}
pub(super) fn managed<'a>(s: &'a WindowState, o: &Owner) -> Option<&'a OwnerMenuView> {
    s.snapshot.owner_menu.as_ref().filter(|v| {
        v.registered
            && v.target == o.mount.as_ref()
            && v.model.generation == o.generation
            && v.model.revision == o.revision
    })
}
pub(super) fn has_entries(s: &WindowState, m: &Model, c: &Control) -> bool {
    s.snapshot.owner_menu.as_ref().is_some_and(|v| {
        v.registered
            && v.model.generation == m.generation
            && v.model.revision == m.revision
            && v.providers.contains_key(&c.id)
    }) || menu::has_entries(m, c)
}
pub(super) fn mark_root(p: &Paint<'_>, c: &Control, button: El) -> El {
    let button=if let Some(v) = managed(p.s, &p.o).filter(|v| v.managed_root(&c.id)) {
        button.test_id(token(v, &c.id))
    } else {button};
    switches::mark_root(p,c,button)
}
pub(super) fn mark_portals(s: &WindowState, layers: &mut [El]) {
    switches::mark_scrim(s,layers);
    if s.ribbon_ui.popup_geometry {
        return;
    } // existing physical overlay marker wins
    let Some(p) = s.ribbon_ui.popup.as_ref() else {
        return;
    };
    let Some(b) = &p.managed else {
        return;
    };
    let keys = portal_keys(&p.owner, &b.path);
    for layer in layers {
        if let Some(k) = layer
            .key_ref()
            .filter(|k| keys.iter().any(|x| x == k))
            .map(str::to_owned)
        {
            *layer = std::mem::replace(layer, el()).test_id(portal_token(b, &k));
        }
    }
}
fn portal_keys(o: &Owner, path: &[String]) -> Vec<String> {
    path.iter()
        .enumerate()
        .map(|(i, id)| {
            if i == 0 {
                format!("{}-menu", o.key("popup", id))
            } else {
                format!("{}-sub-menu", o.key("entry", id))
            }
        })
        .collect()
}
/// Synchronize local transient Kit representation from the worker. The actor
/// owns whether a pending level is actually allowed to render.
pub(in crate::gui) fn sync(s: &mut WindowState) {
    let v = s.snapshot.owner_menu.as_ref();
    if let (Some(v), Some(b)) = (
        v.filter(|v| v.registered),
        v.and_then(|v| v.branch.as_ref()),
    ) {
        if !v.render_path.is_empty() {
            let owner = Owner::new(&v.target, s.snapshot.stamp, &v.model);
            let root = v.render_path[0].clone();
            let path = v.render_path[1..].to_vec();
            if let Some(p) = s.ribbon_ui.popup.as_mut().filter(|p| {
                p.managed
                    .as_ref()
                    .is_some_and(|old| old.owner == b.owner && old.gesture == b.gesture)
            }) {
                if p.managed.as_ref() != Some(b) || p.path != path {
                    p.level_session = std::rc::Rc::new(());
                    p.path = path;
                    p.renew_overlay_mark();
                    p.prefix.clear();
                }
                p.owner = owner;
                p.managed = Some(b.clone());
            } else {
                let mark = if s.ribbon_ui.popup_geometry {
                    menu::next_overlay_mark()
                } else {
                    0
                };
                s.ribbon_ui.popup =
                    Some(Popup {
                        session: std::rc::Rc::new(()),
                        level_session: std::rc::Rc::new(()),
                        overlay_token: mark,
                        overlay_mark: mark,
                        owner,
                        id: root,
                        path,
                        keytips: s.owner_menu_ui.keytips.as_ref().is_some_and(
                            |(owner, gesture)| owner == &b.owner && *gesture == b.gesture,
                        ),
                        prefix: String::new(),
                        managed: Some(b.clone()),
                    });
            }
            return;
        }
    }
    if v.and_then(|v| v.branch.as_ref()).is_none() {
        s.owner_menu_ui.keytips = None;
    }
    if s.ribbon_ui
        .popup
        .as_ref()
        .is_some_and(|p| p.managed.is_some())
    {
        s.ribbon_ui.popup = None;
    }
}
fn visible_element(rt: &rune::Runtime<WindowState>, e: &rune::ElementInfo) -> bool {
    !e.exiting
        && !e.inert
        && !e.disabled
        && e.visible[2] > 0.
        && e.visible[3] > 0.
        && e.key.as_ref().is_some_and(|key| {
            rt.presented(key)
                .is_some_and(|(r, opacity)| r == e.rect && opacity > 0. && e.layer_opacity > 0.)
        })
}
/// Count only the full retained enumeration shared by geometry and managed
/// presentation; the existing independent downstream collectors are unchanged.
pub(in crate::gui) fn read_drawn_elements(rt: &rune::Runtime<WindowState>) -> Vec<rune::ElementInfo> {
    #[cfg(test)]
    DRAWN_ELEMENT_READS.with(|n| n.set(n.get()+1));
    rt.elements()
}
#[cfg(test)]
thread_local!{static DRAWN_ELEMENT_READS:std::cell::Cell<usize>=const{std::cell::Cell::new(0)};}
#[cfg(test)]
pub(in crate::gui) fn count_drawn_element_reads<T>(f:impl FnOnce()->T)->(T,usize) {
    DRAWN_ELEMENT_READS.with(|n|n.set(0));
    let value=f();
    (value,DRAWN_ELEMENT_READS.with(|n|n.get()))
}

#[cfg(test)]
pub(in crate::gui) fn after_drawn(
    rt: &mut rune::Runtime<WindowState>,
    native: Option<crate::host::NativeMenuFence>,
) {
    after_drawn_with_elements(rt,native,None)
}

/// Only call after actual successful Drawn, never layout-only/failed acquire.
/// A fresh worker proof and the real presented element keys/rectangles must agree.
/// The optional elements can only come from the synchronous native geometry
/// collection in PopupOverlay::after_drawn_and_managed before any callback.
pub(in crate::gui) fn after_drawn_with_elements(
    rt: &mut rune::Runtime<WindowState>,
    native: Option<crate::host::NativeMenuFence>,
    current: Option<&[rune::ElementInfo]>,
) {
    let Some(v) = rt.state.snapshot.owner_menu.clone() else {
        rt.state.owner_menu_ui.retire();
        return;
    };
    if !v.eligible {
        rt.state.owner_menu_ui.retire();
        return;
    }
    let Some(frame) = rt.state.owner_menu_ui.frame.checked_add(1) else {
        rt.state.owner_menu_ui.retire();
        return;
    };
    rt.state.owner_menu_ui.frame = frame;
    let o = Owner::new(&v.target, rt.state.snapshot.stamp, &v.model);
    let owned;
    let elems = match current {
        Some(current) => current,
        None => { owned=read_drawn_elements(rt); &owned }
    };
    let mut hits = BTreeMap::new();
    for c in v.model.controls.values().filter(|c| v.managed_root(&c.id)) {
        let key = o.key("command", &c.id);
        let mark = token(&v, &c.id);
        if let Some(e) = elems.iter().find(|e| {
            e.key.as_deref() == Some(&key)
                && e.test_id.as_deref() == Some(&mark)
                && visible_element(rt, e)
        }) {
            hits.insert(
                key.clone(),
                Hit {
                    key,
                    id: c.id.clone(),
                    root: true,
                    row: c.clone(),
                    rect: e.visible,
                },
            );
        }
    }
    let mut proof = None;
    if let Some(b) = &v.branch {
        let exact_path = v.render_path == b.path && !v.render_path.is_empty() && v.accepted;
        let plan = menu::inspect_plan(&rt.state);
        let keys = portal_keys(&o, &v.render_path);
        let verified = exact_path
            && (!rt.state.ribbon_ui.popup_geometry || native.is_some())
            && !keys.is_empty()
            && keys.iter().all(|key| {
                let mark = if rt.state.ribbon_ui.popup_geometry {
                    plan.marker(key)
                } else {
                    Some(portal_token(b, key))
                };
                mark.is_some_and(|mark| {
                    elems
                        .iter()
                        .filter(|e| {
                            e.role == "menu"
                                && e.key.as_deref() == Some(key)
                                && e.test_id.as_deref() == Some(&mark)
                                && !e.exiting
                        })
                        .count()
                        == 1
                        && elems.iter().any(|e| {
                            e.key.as_deref() == Some(key)
                                && e.test_id.as_deref() == Some(&mark)
                                && e.visible == e.rect
                                && visible_element(rt, e)
                        })
                })
            });
        if verified {
            if rt
                .state
                .client
                .owner_menu_presented(b.clone(), v.viewport, v.activation, frame, native)
                .is_err()
            {
                rt.state.owner_menu_ui.retire();
                return;
            }
            proof = Some(Proof {
                branch: b.clone(),
                viewport: v.viewport,
                activation: v.activation,
                frame,
            });
            for level in &v.render_path {
                if let Some(c) = v.model.controls.get(level) {
                    for id in &c.children {
                        let Some(row) = v.model.controls.get(id) else {
                            continue;
                        };
                        let key = o.key("entry", id);
                        if let Some(e) = elems
                            .iter()
                            .find(|e| e.key.as_deref() == Some(&key) && visible_element(rt, e))
                        {
                            hits.insert(
                                key.clone(),
                                Hit {
                                    key,
                                    id: id.clone(),
                                    root: false,
                                    row: row.clone(),
                                    rect: e.visible,
                                },
                            );
                        }
                    }
                }
            }
        }
    }
    if proof.is_none()
        && rt
            .state
            .client
            .owner_menu_root_presented(
                v.owner.clone(),
                v.viewport,
                v.activation,
                v.model.revision,
                frame,
            )
            .is_err()
    {
        rt.state.owner_menu_ui.retire();
        return;
    }
    let d = Drawn {
        owner: v.owner,
        revision: v.model.revision,
        activation: v.activation,
        viewport: v.viewport,
        frame,
        branch: v.branch,
        proof,
        hits: Arc::new(hits),
    };
    // Delayed hover remains a genuine captured input only if the exact original
    // row, branch, clip rectangle and actual point still hit in this new Drawn.
    if let Some(mut hover) = rt.state.owner_menu_ui.hover.take() {
        if same_scope(&hover.drawn, &d) {
            if let Route::Hover(old) = &hover.route {
                if hit_at(rt, &d, hover.point).is_some_and(|h| same_hit(&h, old)) {
                    hover.drawn = d.clone();
                    rt.state.owner_menu_ui.hover = Some(hover);
                }
            }
        }
    }
    rt.state.owner_menu_ui.drawn = Some(d);
}
fn hit_at(rt: &rune::Runtime<WindowState>, d: &Drawn, point: [f32; 2]) -> Option<Hit> {
    let picked = rt.element_at_with(point[0], point[1], rune::Pick::new().interactive(true))?;
    let key = picked.key.as_deref()?;
    let h = d.hits.get(key)?;
    contains(h.rect, point).then(|| h.clone())
}
/// Capture actual native input *before* dispatch, using the last real Drawn
/// hit and its exact model/branch; the runtime queues this unique native tag.
pub(in crate::gui) fn input(
    rt: &mut rune::Runtime<WindowState>,
    tag: u64,
    kind: u32,
    point: [f32; 2],
    origin: u32,
    button: u32,
    captured: bool,
    repeat: bool,
) {
    let Some(d) = rt.state.owner_menu_ui.current().cloned() else {
        return;
    };
    let hit = hit_at(rt, &d, point);
    let u = &mut rt.state.owner_menu_ui;
    if matches!(kind, 4 | 5) {
        u.hover = None;
        if kind == 5 {
            u.held = None;
        }
        return;
    }
    if kind == 1 && origin == 1 {
        if let Some(held) = &u.held {
            if (point[0] - held.point[0]).abs() > 4. || (point[1] - held.point[1]).abs() > 4. {
                u.held = None;
            }
        }
        u.hover = hit.map(|h| Captured {
            tag,
            drawn: d.clone(),
            route: Route::Hover(h),
            point,
        });
        if let Some(h) = u.hover.clone() {
            u.push(h);
        }
        return;
    }
    if kind == 2 && origin == 1 && button == 1 {
        u.hover = None;
        u.held = hit.clone().map(|h| Captured {
            tag,
            drawn: d.clone(),
            route: Route::Click(h),
            point,
        });
        if hit.is_none() {
            u.push(Captured {
                tag,
                drawn: d,
                route: Route::Outside,
                point,
            });
        }
        return;
    }
    if kind == 3 && origin == 1 && button == 1 {
        let held = u.held.take();
        u.hover = None;
        if let (Some(old), Some(h)) = (held, hit.as_ref()) {
            if captured
                && same_scope(&old.drawn, &d)
                && matches!(&old.route,Route::Click(old_hit) if same_hit(old_hit,h))
                && (point[0] - old.point[0]).abs() <= 4.
                && (point[1] - old.point[1]).abs() <= 4.
            {
                u.push(Captured {
                    tag,
                    drawn: d,
                    route: Route::Click(h.clone()),
                    point,
                });
            }
        } else if hit.is_none() {
            u.push(Captured {
                tag,
                drawn: d,
                route: Route::Outside,
                point,
            });
        }
        return;
    }
    if kind == 7 && origin == 3 && !repeat {
        u.hover = None;
        u.push(Captured {
            tag,
            drawn: d,
            route: Route::Key,
            point,
        });
    }
}
fn take(s: &mut WindowState, id: Option<&str>, root: bool, hover: bool) -> Option<Captured> {
    let u = &mut s.owner_menu_ui;
    let tag = rune_host::input::time::owner_tag();
    let c = if let Some(tag) = tag {
        u.peek(tag)?
    } else if hover {
        u.hover.clone()?
    } else {
        return None;
    };
    let d = u.drawn.as_ref()?;
    if !same_scope(&c.drawn, d) || c.drawn.frame != d.frame {
        return None;
    }
    let valid = match (&c.route, id) {
        (Route::Click(h), Some(id)) => h.id == id && h.root == root,
        (Route::Hover(h), Some(id)) => hover && h.id == id && !h.root,
        (Route::Key, Some(id)) => d.hits.values().any(|h| h.id == id && h.root == root),
        (Route::Outside, None) | (Route::Key, None) => true,
        (Route::Click(_), None) | (Route::Hover(_), None) => true,
        _ => false,
    };
    if !valid {
        return None;
    }
    if let Some(tag) = tag {
        u.take(tag);
        if u.hover.as_ref().is_some_and(|h| h.tag == tag) {
            u.hover = None;
        }
    } else {
        u.hover = None;
    }
    Some(c)
}
fn intent(c: &Captured) -> Trigger {
    Trigger {
        viewport: c.drawn.viewport,
        activation: c.drawn.activation,
        frame: c.drawn.frame,
        serial: c.tag,
    }
}
pub(super) fn popup_open_blocked(s:&WindowState)->bool {
    s.snapshot.owner_menu.as_ref().is_some_and(|v|v.switch_settling||v.root_switch.is_some())
}
pub(super) fn toggle(s: &mut WindowState, o: &Owner, id: &str) -> bool {
    let Some(v) = managed(s, o).filter(|v| v.managed_root(id)) else {
        return false;
    };
    let old = v.branch.clone();
    let Some(c) = take(s, Some(id), true, false) else {
        return true;
    };
    if let Some(b) = old
        .as_ref()
        .filter(|b| b.path.first().is_some_and(|x| x == id))
    {
        let _ = s.client.owner_menu_dismiss(b.clone(), Some(intent(&c)));
    } else {
        let _ = s.client.owner_menu_begin(
            c.drawn.owner.clone(),
            intent(&c),
            o.revision,
            old,
            id.into(),
        );
    }
    s.refresh();
    true
}
pub(super) fn keytip_requested(s: &mut WindowState, o: &Owner, id: &str) {
    if let Some(v) = managed(s, o) {
        if let Some(b) = v
            .branch
            .as_ref()
            .filter(|b| b.path.first().is_some_and(|root| root == id))
        {
            s.owner_menu_ui.keytips = Some((b.owner.clone(), b.gesture));
        }
    } else if let Some(b) = s
        .snapshot
        .owner_menu
        .as_ref()
        .filter(|v| v.registered && v.target == o.mount.as_ref())
        .and_then(|v| v.branch.as_ref())
        .filter(|b| b.path.first().is_some_and(|root| root == id))
    {
        s.owner_menu_ui.keytips = Some((b.owner.clone(), b.gesture));
    }
}
pub(super) fn navigate(
    s: &mut WindowState,
    b: &Branch,
    parent: &[String],
    id: &str,
    open: bool,
) -> bool {
    if !s
        .snapshot
        .owner_menu
        .as_ref()
        .is_some_and(|v| v.branch.as_ref() == Some(b))
    {
        return false;
    }
    let mut path = parent.to_vec();
    if open {
        path.push(id.into());
    }
    if !open {
        let u = &s.owner_menu_ui;
        let offered = rune_host::input::time::owner_tag()
            .and_then(|tag| u.peek(tag))
            .or_else(|| u.hover.clone());
        if offered.as_ref().is_some_and(|c|matches!(&c.route,Route::Click(h)|Route::Hover(h) if h.id!=id&&h.row.kind==Kind::Menu)){return false;}
    }
    let c = if open {
        take(s, Some(id), false, true)
    } else {
        take(s, None, false, true)
    };
    let Some(c) = c else {
        return false;
    };
    let _ = s
        .client
        .owner_menu_navigate(b.clone(), intent(&c), c.drawn.proof.clone(), path);
    s.refresh();
    true
}
pub(super) fn dismiss(s: &mut WindowState, b: &Branch) {
    let Some(c) = take(s, None, false, false) else {
        return;
    };
    let _ = s.client.owner_menu_dismiss(b.clone(), Some(intent(&c)));
    s.refresh();
}
pub(super) fn retire(s: &mut WindowState, b: &Branch) {
    let _ = s.client.owner_menu_dismiss(b.clone(), None);
    s.refresh();
}

pub(super) fn dismiss_observed(s:&mut WindowState,b:&Branch,fence:crate::host::NativeMenuFence,reason:CloseReason)->bool{
    let result=s.client.owner_menu_native_dismiss(b.clone(),fence,reason).unwrap_or(false);
    s.refresh();result
}
pub(super) fn select(s: &mut WindowState, b: &Branch, o: &Owner, id: &str) -> Option<bool> {
    if !s
        .snapshot
        .owner_menu
        .as_ref()
        .is_some_and(|v| v.branch.as_ref() == Some(b))
    {
        return Some(false);
    }
    let Some(c) = take(s, Some(id), false, false) else {
        return Some(false);
    };
    let Some(proof) = c.drawn.proof.clone() else {
        return Some(false);
    };
    let row = match c.route {
        Route::Click(ref h) => h.row.clone(),
        Route::Key => c
            .drawn
            .hits
            .values()
            .find(|h| h.id == id && !h.root)?
            .row
            .clone(),
        _ => return Some(false),
    };
    let revision = proof.branch.model_revision;
    let receipt = row.clone();
    let Ok(dynamic) = s.client.owner_menu_leaf(proof, intent(&c), row) else {
        return Some(false);
    };
    s.refresh();
    if !dynamic {
        // Wake is synchronous on the raw C event route. A recipient may
        // reimport or patch this static row before the actual legacy action.
        // Never rebase a spent physical receipt to the latest model revision.
        if !o.doc(s).is_some_and(|m| {
            m.revision == revision && m.controls.get(id).is_some_and(|r| Arc::ptr_eq(r, &receipt))
        }) {
            return Some(false);
        }
        return Some(activate_at(s, o, id, None, revision));
    }
    Some(true)
}

#[cfg(test)]
#[path = "gui_ribbon_owner_tests.rs"]
mod tests;
