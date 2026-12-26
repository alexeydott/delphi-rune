// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Internal, opt-in geometry ledger for a bounded native child presenter.
//! No C exports yet. Future owner-thread ABI calls must use the existing
//! with_session / generation checks, enable this ledger explicitly, and copy
//! the entire bounded snapshot (never expose a mutable pointer to Rune).
use std::time::{Duration,Instant};
const RETIRED_FOCUS_TIMEOUT:Duration=Duration::from_millis(250);
use super::super::{
    ribbon::menu::{configure_geometry, dismiss_geometry, dismiss_geometry_observed, inspect_plan, MenuPlan, SurfaceRole},
    WindowState,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct PhysicalRect {
    pub left: u32,
    pub top: u32,
    pub right: u32,
    pub bottom: u32,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Status {
    Closed,
    Pending,
    Presented,
    Unsupported,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Fence {
    pub session: u64,
    pub binding: u32,
    pub viewport: u64,
    pub frame: u64,
    pub popup: u64,
}
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Snapshot {
    pub fence: Fence,
    pub status: Status,
    pub rects: Vec<PhysicalRect>,
}

/// Use the real physical viewport and outward rounding; never introduce a
/// negative rectangle, an overflow, or a native hit area outside this surface.
fn physical_rect(
    rect: [f32; 4],
    opacity: f32,
    pixels: (u32, u32),
    scale: f32,
) -> Option<PhysicalRect> {
    let [x, y, w, h] = rect.map(f64::from);
    let k = f64::from(scale);
    if ![x, y, w, h, k].iter().all(|v| v.is_finite())
        || !opacity.is_finite()
        || opacity <= 0.0
        || w <= 0.0
        || h <= 0.0
        || k <= 0.0
    {
        return None;
    }
    let clip_x = |v: f64| v.clamp(0.0, f64::from(pixels.0)) as u32;
    let clip_y = |v: f64| v.clamp(0.0, f64::from(pixels.1)) as u32;
    let r = PhysicalRect {
        left: clip_x((x * k).floor()),
        top: clip_y((y * k).floor()),
        right: clip_x(((x + w) * k).ceil()),
        bottom: clip_y(((y + h) * k).ceil()),
    };
    (r.left < r.right && r.top < r.bottom).then_some(r)
}

fn compatible_viewport(rt: &rune::Runtime<WindowState>, pixels: (u32, u32), scale: f32) -> bool {
    let (vw, vh) = rt.window_viewport();
    // LayerHost may clamp requested dimensions. Never authorize a different
    // logical zoom or physical window extent, even before its next draw.
    rt.zoom() == 1.0
        && rt.window_scale() == scale
        && (f64::from(vw) * f64::from(scale) - f64::from(pixels.0)).abs() <= 0.5
        && (f64::from(vh) * f64::from(scale) - f64::from(pixels.1)).abs() <= 0.5
}

fn collect(
    rt: &rune::Runtime<WindowState>,
    plan: &MenuPlan,
    pixels: (u32, u32),
    scale: f32,
    drawn_elements: &mut Option<Vec<rune::ElementInfo>>,
) -> Option<Vec<PhysicalRect>> {
    let MenuPlan::Open { keys, .. } = plan else {
        return None;
    };
    if keys.is_empty() || keys.len() > 33 {
        return None;
    }
    if !compatible_viewport(rt, pixels, scale) {
        return None;
    }
    let elements = drawn_elements.get_or_insert_with(||
        super::super::ribbon::owner_menu::read_drawn_elements(rt));
    let mut rects = Vec::with_capacity(keys.len());
    for surface in keys {
        let key=&surface.key;
        let role=match surface.role{SurfaceRole::Menu=>"menu",SurfaceRole::Dialog=>"dialog"};
        let marker = plan.marker(key)?;
        if surface.role==SurfaceRole::Dialog&&elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key)).count()!=1{return None;}
        let mut matches = elements.iter().filter(|e| {
            !e.exiting
                && e.role == role
                && e.key.as_deref() == Some(key)
                && e.test_id.as_deref() == Some(&marker)
        });
        let e = matches.next()?;
        if matches.next().is_some() {
            return None;
        }
        // Elements lists last-frame presented and exiting slots. The exact
        // geometry marker above excludes old/reused keys and exit remnants.
        // Reject non-presented slots as well, instead of relying on target.
        let (rect, opacity) = rt.presented(key)?;
        if e.rect != rect||(surface.role==SurfaceRole::Dialog&&!super::super::source_input::exact_full_dialog(rt,e)) {
            return None;
        }
        rects.push(physical_rect(
            if surface.role==SurfaceRole::Dialog{e.rect}else{e.visible},
            opacity * e.layer_opacity,
            pixels,
            scale,
        )?);
    }
    Some(rects)
}

/// Never use a frame from before the last binding/geometry/visibility change.
/// A pending frame or stale cached marker yields no popup rectangles.
pub(super) struct PopupOverlay {
    enabled: bool,
    valid: bool,
    session: u64,
    binding: u32,
    viewport: u64,
    frame: u64,
    pixels: (u32, u32),
    scale: f32,
    cached: Option<(MenuPlan, Vec<PhysicalRect>)>,
    // Monotone exact identical rendered-plan/rectangle run. A host may
    // still have installed its earlier frame, but never a different plan.
    compatible_since_frame:u64,
    retired_focus: Option<(Fence,crate::ribbon::owner_menu::actor::Branch,u64,u64,Instant,u64)>,
    observed_outside: Option<(Fence,crate::ribbon::owner_menu::actor::Branch)> ,
}
impl PopupOverlay {
    pub fn new(session: u64, binding: u32, pixels: (u32, u32), scale: f32) -> Self {
        Self {
            enabled: false,
            valid: true,
            session,
            binding,
            viewport: 1,
            frame: 0,
            pixels,
            scale,
            cached: None,
            compatible_since_frame:0,
            retired_focus:None,observed_outside:None,
        }
    }
    pub fn set_enabled(&mut self, rt: &mut rune::Runtime<WindowState>, value: bool) {
        if value == self.enabled {
            return;
        }
        self.enabled = value;
        self.invalidate();
        rt.update(|s, _| configure_geometry(s, value));
    }
    pub fn is_enabled(&self) -> bool {
        self.enabled
    }

    pub fn geometry(&self) -> ((u32, u32), f32) {
        (self.pixels, self.scale)
    }
    pub fn source_viewport(&self)->Option<u64>{self.valid.then_some(self.viewport)}
    pub fn source_geometry(&self,rt:&rune::Runtime<WindowState>,live:bool)->Option<crate::host::RibbonSourceGeometry>{
        use crate::host::{NativeMenuFence,RibbonSourceGeometry,RibbonSourcePanel,RibbonSourcePanelRole};
        if !self.enabled||!self.valid||!live||!compatible_viewport(rt,self.pixels,self.scale){return None;}
        let snap=self.snapshot(rt,live);
        if snap.fence.frame==0{return None;}
        let parts=match snap.status{
            Status::Closed if snap.fence.popup==0&&snap.rects.is_empty()=>Vec::new(),
            Status::Presented=>{
                let plan=inspect_plan(&rt.state);
                let MenuPlan::Open{keys,..}=&plan else{return None;};
                if keys.len()!=snap.rects.len()||plan.token()!=snap.fence.popup{return None;}
                let elements=rt.elements();let mut parts=Vec::with_capacity(keys.len());
                for (surface,rect) in keys.iter().zip(&snap.rects){
                    let key=&surface.key;
                    let (role,typed_role)=match surface.role{
                        SurfaceRole::Menu=>("menu",RibbonSourcePanelRole::Menu),
                        SurfaceRole::Dialog=>("dialog",RibbonSourcePanelRole::Dialog)};
                    let marker=plan.marker(key)?;
                    if surface.role==SurfaceRole::Dialog&&elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())).count()!=1{return None;}
                    let mut found=elements.iter().filter(|e|!e.exiting&&e.key.as_deref()==Some(key.as_str())&&
                        e.test_id.as_deref()==Some(marker.as_str())&&e.role==role&&
                        if surface.role==SurfaceRole::Dialog{super::super::source_input::exact_full_dialog(rt,e)}else{e.visible==e.rect});
                    let e=found.next()?;if found.next().is_some(){return None;}
                    let (actual,opacity)=rt.presented(key)?;
                    if actual!=e.rect||physical_rect(actual,opacity,self.pixels,self.scale)!=Some(*rect){return None;}
                    // Exact cached actual plan/rect list, independent of
                    // actionable rows. Date/Multi later extend typed roles.
                    parts.push(RibbonSourcePanel{key:key.clone(),marker,role:typed_role,
                        rect:[rect.left,rect.top,rect.right,rect.bottom]});
                }
                parts
            }
            _=>return None,
        };
        Some(RibbonSourceGeometry{fence:NativeMenuFence{session:snap.fence.session,binding:snap.fence.binding,
            viewport:snap.fence.viewport,frame:snap.fence.frame,popup:snap.fence.popup},
            pixels:[self.pixels.0,self.pixels.1],scale_bits:self.scale.to_bits(),parts})
    }


    /// Called before losing native focus/visibility or unbinding. Only plain
    /// supported menu gestures are closed here; no owner callback or replay.
    // Close-only witness: a source-accepted revision may wait for its next
    // draw while the exact same popup path's previously applied mask is
    // still on screen. Never use this older physical receipt for a row hit,
    // navigation, focus, or a new gesture.
    fn close_witness(&self,rt:&rune::Runtime<WindowState>,live:bool)->Option<Fence>{
        if !self.enabled||!self.valid||!live||!compatible_viewport(rt,self.pixels,self.scale){return None}
        let current=inspect_plan(&rt.state);
        let (old,rects)=self.cached.as_ref()?;
        match (&current,old){
            (MenuPlan::Open{token:a,keys:ak,..},MenuPlan::Open{token:b,keys:bk,..})
                if a==b&&ak==bk&&!rects.is_empty()=>Some(Fence{session:self.session,binding:self.binding,
                    viewport:self.viewport,frame:self.frame,popup:*a}),
            _=>None
        }
    }
    pub fn capture_focus_retirement(&mut self,rt:&rune::Runtime<WindowState>,live:bool,at:Instant){
        self.retired_focus=None;
        let Some(fence)=self.close_witness(rt,live) else{return};
        let Some(view)=rt.state.snapshot.owner_menu.as_ref() else{return};
        let Some(branch)=&view.branch else{return};
        // A pending consumed selection may have revoked the input proof;
        // the previous actually applied whole-popup witness still exists.
        // Worker matches the original provider/branch/native receipt again.
        if !view.registered||!view.eligible||view.model.revision!=branch.model_revision{return}
        if at.elapsed()<RETIRED_FOCUS_TIMEOUT{
            self.retired_focus=Some((fence,branch.clone(),view.activation,view.viewport,at,self.compatible_since_frame));
        }
    }
    pub fn clear_focus_retirement(&mut self){self.retired_focus=None;self.observed_outside=None;}
    pub fn focus_lost(&mut self, rt: &mut rune::Runtime<WindowState>) {
        if !self.enabled {
            return;
        }
        let token = inspect_plan(&rt.state).token();
        if token != 0 {
            rt.update(|s, _| {
                dismiss_geometry(s, token);
            });
        }
        self.cached = None;
    }

    fn invalidate(&mut self) {
        self.cached = None;
        self.clear_focus_retirement();
        if let Some(next) = self.viewport.checked_add(1) {
            self.viewport = next
        } else {
            self.valid = false;
        }
    }
    pub fn rebind(&mut self, binding: u32, pixels: (u32, u32), scale: f32) {
        self.binding = binding;
        self.pixels = pixels;
        self.scale = scale;
        self.invalidate();
    }
    pub fn resize(&mut self, pixels: (u32, u32), scale: f32) {
        if self.pixels == pixels && self.scale == scale {
            return;
        }
        self.pixels = pixels;
        self.scale = scale;
        self.invalidate();
    }
    pub fn visibility_changed(&mut self) {
        self.invalidate();
    }

    /// Geometry-only tests keep the original false-draw guard.
    #[cfg(test)]
    pub fn after_frame(&mut self, rt: &rune::Runtime<WindowState>, drew: bool) {
        drop(self.collect_frame(rt, drew));
    }

    /// Called only after one actual completed Drawn. The optional elements
    /// belong to this invocation, never to cached geometry or another frame.
    /// Before managed proof runs, both geometry collection and snapshot are
    /// read-only in the Runtime. No worker call, owner callback, update,
    /// layout or frame can intervene. The vector is dropped here and never
    /// reused by the independent source/mask/input collectors.
    pub fn after_drawn_and_managed(
        &mut self, rt: &mut rune::Runtime<WindowState>, live: bool,
    ) -> Snapshot {
        let elements = self.collect_frame(rt, true);
        let snap = self.snapshot(rt, live);
        let native = (snap.status == Status::Presented).then(||crate::host::NativeMenuFence{
            session:snap.fence.session,binding:snap.fence.binding,
            viewport:snap.fence.viewport,frame:snap.fence.frame,popup:snap.fence.popup,
        });
        super::super::ribbon::owner_menu::after_drawn_with_elements(rt,native,elements.as_deref());
        snap
    }

    fn collect_frame(
        &mut self, rt: &rune::Runtime<WindowState>, drew: bool,
    ) -> Option<Vec<rune::ElementInfo>> {
        if !self.enabled || !self.valid || !drew {
            return None;
        }
        let Some(next) = self.frame.checked_add(1) else {
            self.valid = false;
            self.cached = None;
            return None;
        };
        self.frame = next;
        let plan = inspect_plan(&rt.state);
        if self.observed_outside.as_ref().is_some_and(|(f,_)|
            plan.token()!=0 && plan.token()!=f.popup){self.observed_outside=None;}
        let mut drawn_elements=None;
        let next=collect(rt,&plan,self.pixels,self.scale,&mut drawn_elements).map(|rects|(plan,rects));
        if self.cached!=next||next.is_none(){self.compatible_since_frame=self.frame;}
        self.cached=next;
        drawn_elements
    }
    pub fn snapshot(&self, rt: &rune::Runtime<WindowState>, live: bool) -> Snapshot {
        let plan = if self.enabled && live && self.valid {
            let plan = inspect_plan(&rt.state);
            if matches!(plan, MenuPlan::Open { .. })
                && !compatible_viewport(rt, self.pixels, self.scale)
            {
                // The old presented region is invalid for this physical
                // viewport. Keep the logical token while waiting for resize.
                // A later actual frame may validate it.
                return Snapshot {
                    fence: Fence {
                        session: self.session,
                        binding: self.binding,
                        viewport: self.viewport,
                        frame: self.frame,
                        popup: plan.token(),
                    },
                    status: Status::Pending,
                    rects: Vec::new(),
                };
            }
            plan
        } else {
            MenuPlan::Closed
        };
        let fence = Fence {
            session: self.session,
            binding: self.binding,
            viewport: self.viewport,
            frame: self.frame,
            popup: plan.token(),
        };
        let mut rects = Vec::new();
        let status = match plan {
            MenuPlan::Closed => Status::Closed,
            MenuPlan::Unsupported => Status::Unsupported,
            MenuPlan::Open { .. } => {
                if let Some((p, r)) = self.cached.as_ref().filter(|(p, _)| p == &plan) {
                    debug_assert_eq!(p, &plan);
                    rects = r.clone();
                    Status::Presented
                } else {
                    Status::Pending
                }
            }
        };
        Snapshot {
            fence,
            status,
            rects,
        }
    }
    /// Only actual toolkit V2 unmodified non-repeat Escape may enter here.
    /// Refresh immutable worker snapshot before reading the exact still
    /// displayed popup, and never use this close witness for row activation.
    pub fn checked_escape(&mut self,rt:&mut rune::Runtime<WindowState>,live:bool,serial:u64)->bool{
        rt.update(|s,_|{s.refresh();});
        let Some(w)=self.close_witness(rt,live) else{return false};
        let Some(v)=rt.state.snapshot.owner_menu.as_ref().filter(|v|v.registered&&v.eligible&&v.accepted) else{return false};
        let Some(branch)=v.branch.clone() else{return false};
        if v.render_path!=branch.path{return false;}
        let activation=v.activation;let viewport=v.viewport;
        let fence=crate::host::NativeMenuFence{session:w.session,binding:w.binding,viewport:w.viewport,frame:w.frame,popup:w.popup};
        let mut closed=false;
        rt.update(|s,_|{
            closed=s.client.owner_menu_checked_escape(branch,fence,activation,viewport,serial).unwrap_or(false);
            s.refresh();
        });
        if closed{self.cached=None;}
        closed
    }
    pub fn dismiss_observed(
        &mut self,rt:&mut rune::Runtime<WindowState>,live:bool,expected:Fence,reason:crate::ribbon::owner_menu::actor::CloseReason
    )->bool{
        rt.update(|s,_|{s.refresh();});
        let snap=self.snapshot(rt,live);
        let current=snap.fence;
        let actual=self.close_witness(rt,live);
        if actual.is_none() {
            use crate::ribbon::owner_menu::actor::CloseReason;
            if reason!=CloseReason::OwnerDeactivated||!live||!self.enabled||!self.valid{return false}
            // A genuine subsequent owner deactivation cancels only the
            // outstanding unclaimed toggle from the already attested outside
            // gesture. It never revokes the earlier durable dirty close.
            if let Some((old,_))=&self.observed_outside {
                if old.session==expected.session&&old.binding==expected.binding&&old.viewport==expected.viewport&&
                    old.popup==expected.popup&&expected.frame==old.frame&&
                    current.session==old.session&&current.binding==old.binding&&current.viewport==old.viewport{
                    let (_,branch)=self.observed_outside.take().unwrap();
                    let fence=crate::host::NativeMenuFence{session:expected.session,binding:expected.binding,
                        viewport:expected.viewport,frame:expected.frame,popup:expected.popup};
                    let mut changed=false;
                    rt.update(|s,_|{changed=s.client.owner_menu_cancel_outside(branch,fence).unwrap_or(false);s.refresh();});
                    return changed
                }
            }
            let Some((old,_,_,_,created,floor))=&self.retired_focus else{return false};
            if created.elapsed()>=RETIRED_FOCUS_TIMEOUT{
                self.retired_focus=None;return false;
            }
            if old.session!=expected.session||old.binding!=expected.binding||old.viewport!=expected.viewport||
                old.popup!=expected.popup||expected.frame==0||expected.frame<*floor||expected.frame>old.frame||
                current.session!=old.session||current.binding!=old.binding||current.viewport!=old.viewport{return false}
            let (_,branch,activation,viewport,_,_)=self.retired_focus.take().unwrap();
            let fence=crate::host::NativeMenuFence{session:expected.session,binding:expected.binding,
                viewport:expected.viewport,frame:expected.frame,popup:expected.popup};
            let mut changed=false;
            rt.update(|s,_|{
                changed=s.client.owner_menu_attest_retired_deactivation(branch,fence,activation,viewport).unwrap_or(false);
                s.refresh();
            });
            return changed
        }
        let current=actual.unwrap();
        if expected.popup==0 || current.popup!=expected.popup ||
            current.session!=expected.session||current.binding!=expected.binding||
            current.viewport!=expected.viewport||expected.frame==0||expected.frame<self.compatible_since_frame||expected.frame>current.frame{
            return false
        }
        let fence=crate::host::NativeMenuFence{session:expected.session,binding:expected.binding,
            viewport:expected.viewport,frame:expected.frame,popup:expected.popup};
        let branch=rt.state.snapshot.owner_menu.as_ref().and_then(|v|v.branch.clone());
        let mut closed=false;
        rt.update(|s,_|closed=dismiss_geometry_observed(s,fence,reason));
        if closed{
            self.cached=None;
            if reason==crate::ribbon::owner_menu::actor::CloseReason::OutsideObserved{
                self.observed_outside=branch.map(|b|(expected,b));
            }
        }
        closed
    }
    pub fn dismiss(
        &mut self,
        rt: &mut rune::Runtime<WindowState>,
        live: bool,
        expected: Fence,
    ) -> bool {
        let current = self.snapshot(rt, live).fence;
        // A frame may advance while the same gesture remains open. Geometry
        // changes are fenced by viewport; a reopened root has a new token.
        if expected.popup == 0
            || current.popup != expected.popup
            || current.session != expected.session
            || current.binding != expected.binding
            || current.viewport != expected.viewport
            || expected.frame > current.frame
        {
            return false;
        }
        let mut closed = false;
        rt.update(|s, _| closed = dismiss_geometry(s, expected.popup));
        if closed {
            self.cached = None;
        }
        closed
    }
}

#[cfg(test)]
#[path = "gui_embedded_popup_tests.rs"]
mod tests;
