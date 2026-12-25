// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Managed Ribbon root switch. Only exact own modal dismiss scrim can be
//! bypassed by a genuine held native root gesture; no pointer is replayed.
use super::*;
use crate::ribbon::owner_menu::actor::{SwitchFence,SwitchPoint,SwitchAppliedPlan};
use crate::RuneEmbedInputV2;
use std::time::Instant;

#[derive(Clone)]
struct RootMark {owner:ActorOwner,revision:u64,activation:u64,viewport:u64,row:Arc<Control>}
#[derive(Clone)]
struct ScrimMark {branch:Branch}
#[derive(Clone)]
struct RootHit {row:Arc<Control>,key:String,path:String,rect:[u32;4],proof:Proof,native:SwitchFence,base:[u32;4],portals:Vec<[u32;4]>}
fn same_root(a:&RootHit,b:&RootHit)->bool{
    Arc::ptr_eq(&a.row,&b.row)&&a.key==b.key&&a.path==b.path&&a.rect==b.rect&&a.base==b.base&&a.portals==b.portals&&
    a.proof.branch==b.proof.branch&&a.proof.activation==b.proof.activation&&a.proof.viewport==b.proof.viewport&&
    a.native.session==b.native.session&&a.native.binding==b.native.binding&&a.native.viewport==b.native.viewport&&a.native.popup==b.native.popup
}
struct Held {attachment:u32,pointer:u64,point:[f32;2],hit:RootHit,cancelled:bool}
/// Only common actual applied-region ACK supplies this value, including
/// popup=0. Never construct it from logical Closed or Rust snapshot alone.
#[derive(Clone)]
pub(in crate::gui) struct AppliedSwitchMask {
    pub(in crate::gui) fence:SwitchFence,
    pub(in crate::gui) base:[u32;4],
    pub(in crate::gui) portals:Vec<[u32;4]>,
}
#[derive(Default)]
pub(super) struct Local {held:Option<Held>,native_drawn:Option<(u64,SwitchFence)>,applied:Option<AppliedSwitchMask>}
impl Local {
    pub(super) fn retire(&mut self){self.applied=None;self.native_drawn=None;if let Some(h)=&mut self.held{h.cancelled=true;}}
}
fn exact_scope(a:SwitchFence,b:SwitchFence)->bool{a.session==b.session&&a.binding==b.binding&&a.viewport==b.viewport&&a.popup==b.popup}
fn pixels(rect:[f32;4],scale:f32)->Option<[u32;4]>{
    let [x,y,w,h]=rect.map(f64::from);let scale=f64::from(scale);
    if ![x,y,w,h,scale].iter().all(|v|v.is_finite())||x<0.||y<0.||w<=0.||h<=0.||scale<=0.{return None}
    let b=[(x*scale).floor(),(y*scale).floor(),((x+w)*scale).ceil(),((y+h)*scale).ceil()];
    if b.iter().any(|v|*v>u32::MAX as f64){return None}
    Some(b.map(|v|v as u32))
}
fn contains_rect(a:[u32;4],b:[u32;4])->bool{a[0]<=b[0]&&a[1]<=b[1]&&a[2]>=b[2]&&a[3]>=b[3]&&b[0]<b[2]&&b[1]<b[3]}
fn overlaps(a:[u32;4],b:[u32;4])->bool{a[0]<b[2]&&b[0]<a[2]&&a[1]<b[3]&&b[1]<a[3]}
fn switch_point(logical:[f32;2],scale:f32)->Option<SwitchPoint>{
    let px=logical.map(|v|f64::from(v)*f64::from(scale));
    if !px.iter().all(|v|v.is_finite()&&*v>=0.&&*v<=u32::MAX as f64){return None}
    Some(SwitchPoint{logical,pixel:px.map(|v|v.floor() as u32)})
}
fn in_rect(rect:[u32;4],p:[f32;2],scale:f32)->bool{
    let [x,y]=p.map(f64::from);let s=f64::from(scale);x*s>=f64::from(rect[0])&&x*s<f64::from(rect[2])&&y*s>=f64::from(rect[1])&&y*s<f64::from(rect[3])
}
fn actual_element(rt:&rune::Runtime<WindowState>,e:&rune::ElementInfo)->bool{
    !e.exiting&&!e.disabled&&e.visible==e.rect&&e.rect[2]>0.&&e.rect[3]>0.&&
    e.key.as_ref().is_some_and(|k|rt.presented(k).is_some_and(|(r,o)|r==e.rect&&o>0.&&e.layer_opacity>0.))&&
    rt.core().node(&e.path).is_some_and(|n|!n.inert())
}
fn direct_root(v:&OwnerMenuView,row:&Control)->bool{
    row.kind==Kind::Menu&&!v.transient.contains(&row.id)&&v.model.can_activate(&row.id)&&
    row.parent.as_ref().and_then(|id|v.model.controls.get(id)).is_some_and(|g|g.kind==Kind::Group&&
        g.parent.as_ref().and_then(|id|v.model.controls.get(id)).is_some_and(|t|t.kind==Kind::Tab&&v.model.active_tab.as_ref()==Some(&t.id)))
}
pub(super) fn mark_root(p:&Paint<'_>,c:&Control,button:El)->El{
    let Some(v)=managed(p.s,&p.o)else{return button};
    if !direct_root(v,c){return button}
    let Some(row)=v.model.controls.get(&c.id)else{return button};
    button.test_id(token(v,&c.id)).data(RootMark{owner:v.owner.clone(),revision:v.model.revision,activation:v.activation,viewport:v.viewport,row:row.clone()})
}
pub(super) fn mark_scrim(s:&WindowState,layers:&mut[El]){
    let Some(p)=s.ribbon_ui.popup.as_ref()else{return};let Some(branch)=p.managed.as_ref()else{return};
    let key=format!("{}-scrim",p.owner.key("popup",&p.id));
    // The exact Kit root scrim is a single separate layer; never tag a
    // foreign dialog, nested editor backdrop, or arbitrary invisible layer.
    if layers.iter().filter(|l|l.key_ref()==Some(key.as_str())).count()!=1{return}
    if let Some(l)=layers.iter_mut().find(|l|l.key_ref()==Some(key.as_str())){
        *l=std::mem::replace(l,el()).data(ScrimMark{branch:branch.clone()});
    }
}
fn mark_current(v:&OwnerMenuView,r:&RootMark)->bool{
    r.owner==v.owner&&r.revision==v.model.revision&&r.activation==v.activation&&r.viewport==v.viewport&&
        v.model.controls.get(&r.row.id).is_some_and(|c|Arc::ptr_eq(c,&r.row))&&direct_root(v,&r.row)
}
fn root_element(rt:&rune::Runtime<WindowState>,v:&OwnerMenuView,row:&Arc<Control>)->Option<rune::ElementInfo>{
    let o=Owner::new(&v.target,rt.state.snapshot.stamp,&v.model);let key=o.key("command",&row.id);let mark=token(v,&row.id);
    let mut es=rt.elements().into_iter().filter(|e|e.key.as_deref()==Some(key.as_str())&&e.test_id.as_deref()==Some(mark.as_str())&&!e.exiting);
    let e=es.next()?;if es.next().is_some()||!actual_element(rt,&e){return None}Some(e)
}
fn same_descendant(hit:&rune::Picked,e:&rune::ElementInfo)->bool{
    hit.path()==e.path||hit.path().strip_prefix(&e.path).is_some_and(|p|p.starts_with('/'))
}
fn old_root_pick(rt:&rune::Runtime<WindowState>,point:[f32;2])->Option<RootHit>{
    let s=&rt.state;let v=s.snapshot.owner_menu.as_ref().filter(|v|v.registered&&v.eligible&&v.accepted&&!v.checked_pending&&!v.switch_settling)?;
    let d=s.owner_menu_ui.current()?;let proof=d.proof.as_ref()?;
    let branch=v.branch.as_ref()?;
    if proof.branch!=*branch||d.revision!=v.model.revision||d.activation!=v.activation||d.viewport!=v.viewport||v.render_path!=branch.path{return None}
    let loc=&s.owner_menu_ui.switches;let (frame,current)=loc.native_drawn?;let mask=loc.applied.as_ref()?;
    // A derivative GUI mask alone is not input authorization, even on Down.
    let source=s.ribbon_source_input.current()?;
    if s.ribbon_source_input.faulted()||s.ribbon_source_input.retirement_pending(){return None}
    let applied=s.client.ribbon_source_applied_for_input(source).ok().flatten()?;
    if applied.fence.session!=mask.fence.session||applied.fence.binding!=mask.fence.binding||
        applied.fence.viewport!=mask.fence.viewport||applied.fence.popup!=mask.fence.popup||
        applied.fence.frame>mask.fence.frame||applied.strip!=mask.base{return None}
    if frame!=d.frame||!exact_scope(current,mask.fence)||current.frame<mask.fence.frame||current.popup==0{return None}
    let scale=rt.window_scale();if !in_rect(mask.base,point,scale)||mask.portals.iter().any(|r|in_rect(*r,point,scale)){return None}
    let plan=menu::inspect_plan(s);let menu::MenuPlan::Open{token,keys,..}=&plan else{return None};
    if *token!=mask.fence.popup||keys.len()!=mask.portals.len(){return None}
    let es=rt.elements();let mut expected=Vec::new();
    for (key,physical) in keys.iter().zip(&mask.portals){
        // The held root-switch permit is limited to managed menu surfaces.
        // A concurrently presented Date dialog is a distinct modal scope.
        if key.role!=menu::SurfaceRole::Menu{return None}
        let mark=plan.marker(key.key.as_str())?;let mut found=es.iter().filter(|e|e.key.as_deref()==Some(key.key.as_str())&&e.test_id.as_deref()==Some(mark.as_str())&&!e.exiting);
        let e=found.next()?;if found.next().is_some()||e.role!="menu"||!actual_element(rt,e)||pixels(e.rect,scale)!=Some(*physical){return None}
        expected.push(rt.core().node_index(&e.path)?);
    }
    let active=rt.core().active_modals();
    if active.is_empty()||!active.iter().all(|i|expected.contains(i))||!rt.core().modal_blocking_point(point[0],point[1]).is_some_and(|i|expected.contains(&i)){return None}
    let p=s.ribbon_ui.popup.as_ref()?;if p.managed.as_ref()!=Some(branch){return None}
    let scrim_key=format!("{}-scrim",p.owner.key("popup",&p.id));
    let mut scrims=es.iter().filter(|e|e.key.as_deref()==Some(scrim_key.as_str())&&!e.exiting);
    let scrim=scrims.next()?;if scrims.next().is_some(){return None}
    let stack=rt.elements_at_with(point[0],point[1],rune::Pick::new().transparent(true));
    let mut stack=stack.iter();let first=stack.next()?;
    if first.path()!=scrim.path||!first.data::<ScrimMark>().is_some_and(|m|m.branch==*branch){return None}
    let hit=stack.next()?;let r=hit.data::<RootMark>()?;
    if !mark_current(v,r)||branch.path.first()==Some(&r.row.id){return None}
    let e=root_element(rt,v,&r.row)?;let rect=pixels(e.rect,scale)?;
    if !same_descendant(hit,&e)||!contains_rect(mask.base,rect)||!in_rect(rect,point,scale)||mask.portals.iter().any(|r|overlaps(*r,rect)){return None}
    Some(RootHit{row:r.row.clone(),key:e.key?,path:e.path,rect,proof:proof.clone(),native:mask.fence,base:mask.base,portals:mask.portals.clone()})
}
/// Record only an actual completed Rust/native frame. This is NOT a region ACK.
pub(in crate::gui) fn native_drawn(rt:&mut rune::Runtime<WindowState>,native:Option<SwitchFence>){
    let frame=rt.state.owner_menu_ui.current().map(|d|d.frame);
    rt.state.owner_menu_ui.switches.native_drawn=frame.zip(native);
    // Every intermediate real Drawn must retain exact hit+old modal geometry.
    let h=rt.state.owner_menu_ui.switches.held.as_ref().filter(|h|!h.cancelled).map(|h|(h.point,h.hit.clone()));
    if let Some((point,old))=h{
        if !old_root_pick(rt,point).is_some_and(|current|same_root(&old,&current)){
            if let Some(h)=&mut rt.state.owner_menu_ui.switches.held{h.cancelled=true;}
        }
    }
}
/// Prepare at most one exact fresh renderer proposal. No actor/worker
/// mutation here; native common ACK and root resume/cancel share one FIFO.
pub(in crate::gui) fn prepare_applied(rt:&mut rune::Runtime<WindowState>,mask:&AppliedSwitchMask)->Option<SwitchAppliedPlan>{
    if mask.fence.popup!=0{return None}
    let (frame,native)=rt.state.owner_menu_ui.switches.native_drawn?;
    if !exact_scope(native,mask.fence)||mask.fence.frame!=native.frame||mask.base[0]>=mask.base[2]||mask.base[1]>=mask.base[3]||!mask.portals.is_empty(){return None}
    rt.update(|s,_|{s.refresh();});
    let v=rt.state.snapshot.owner_menu.as_ref()?;let sw=v.root_switch.clone()?;let floor=sw.ready_after_frame?;
    let d=rt.state.owner_menu_ui.current()?;
    if frame!=d.frame||frame<=floor||v.branch.is_some()||!v.eligible||v.model.revision!=sw.revision||d.revision!=sw.revision||
        mask.fence.session!=sw.native.session||mask.fence.binding!=sw.native.binding||mask.fence.viewport!=sw.native.viewport||
        mask.fence.frame<=sw.native.frame{return None}
    let target=root_element(rt,v,&sw.row).and_then(|e|{
        if e.inert||!rt.core().active_modals().is_empty()||mask.base!=sw.base{return None}
        let rect=pixels(e.rect,rt.window_scale())?;if rect!=sw.rect||!contains_rect(mask.base,rect){return None}
        let p=sw.point.logical;
        if switch_point(p,rt.window_scale())!=Some(sw.point)||!in_rect(rect,p,rt.window_scale()){return None}
        let stack=rt.elements_at_with(p[0],p[1],rune::Pick::new().transparent(true));
        let top=stack.first()?;
        let exact=|hit:&rune::Picked|{
            hit.data::<RootMark>().is_some_and(|mark|same_descendant(hit,&e)&&mark_current(v,mark)&&Arc::ptr_eq(&mark.row,&sw.row))
        };
        if !exact(top){return None}
        let hit=rt.element_at_with(p[0],p[1],rune::Pick::new().interactive(true))?;
        exact(&hit).then_some(rect)
    });
    let owner=v.owner.clone();
    Some(if let Some(rect)=target{
        SwitchAppliedPlan::Resume{owner,serial:sw.serial,row:sw.row,rect,base:mask.base,point:sw.point,frame,native:mask.fence}
    }else{SwitchAppliedPlan::Cancel{owner,serial:sw.serial,frame,native:mask.fence}})
}
/// Derivative local cache follows actual worker authority after the complete
/// common ACK/reconcile. Stale alien failure does not erase another live mask.
pub(in crate::gui) fn accept_applied(rt:&mut rune::Runtime<WindowState>,mask:Option<AppliedSwitchMask>,
    current:Option<crate::host::RibbonSourceApplied>,root_changed:bool){
    let loc=&mut rt.state.owner_menu_ui.switches;
    if let Some(current)=current{
        let matches=|m:&AppliedSwitchMask| m.fence.session==current.fence.session&&m.fence.binding==current.fence.binding&&
            m.fence.viewport==current.fence.viewport&&m.fence.frame==current.fence.frame&&m.fence.popup==current.fence.popup&&m.base==current.strip;
        if let Some(mask)=mask.filter(|m|matches(m)){loc.applied=Some(mask)}
        else if !loc.applied.as_ref().is_some_and(matches){loc.applied=None;if let Some(h)=&mut loc.held{h.cancelled=true;}}
    }else{loc.applied=None;if let Some(h)=&mut loc.held{h.cancelled=true;}}
    if root_changed{rt.update(|s,_|{s.refresh();});}
}
pub(in crate::gui) fn cancel_held(rt:&mut rune::Runtime<WindowState>){
    if let Some(h)=&mut rt.state.owner_menu_ui.switches.held{h.cancelled=true;}
}
/// Claim only real V2 physical primary Down/Up. All owned canceled tails
/// swallowed; never send a synthetic click to Kit to retarget after close.
pub(in crate::gui) fn input(rt:&mut rune::Runtime<WindowState>,tag:u64,e:&RuneEmbedInputV2,at:Instant,meaningful:bool)->bool{
    let kind=e.input.kind;let point=[e.input.x,e.input.y];let attachment=e.attachment_generation;
    let source=if rt.state.ribbon_source_input.faulted()||rt.state.ribbon_source_input.retirement_pending(){None}
        else{rt.state.ribbon_source_input.current()};
    if source.is_none(){cancel_held(rt);}
    if meaningful{
        if rt.state.snapshot.owner_menu.as_ref().is_some_and(|v|v.root_switch.is_some()){
            rt.update(|s,_|{s.refresh();});
        }
    }
    if rt.state.owner_menu_ui.switches.held.as_ref().is_some_and(|h|h.attachment!=attachment){rt.state.owner_menu_ui.switches.held=None;}
    if let Some(h)=&mut rt.state.owner_menu_ui.switches.held{
        if kind==1&&((point[0]-h.point[0]).abs()>4.||(point[1]-h.point[1]).abs()>4.){h.cancelled=true;}
        if matches!(kind,4|5|7|9|10|11|12|13){h.cancelled=true;}
        if kind==2{h.cancelled=true;return true}
        if kind==5{return true}
        if kind==3&&e.pointer_id==h.pointer&&e.button==1{
            let held=rt.state.owner_menu_ui.switches.held.take().unwrap();
            if !held.cancelled&&e.origin==1&&e.button==1&&e.flags&1!=0&&e.input.modifiers==0&&
                (point[0]-held.point[0]).abs()<=4.&&(point[1]-held.point[1]).abs()<=4.{
                if let Some(hit)=old_root_pick(rt,point).filter(|hit|same_root(&held.hit,hit)){
                    let input=Trigger{viewport:hit.proof.viewport,activation:hit.proof.activation,frame:hit.proof.frame,serial:tag};
                    if let Some(actual)=switch_point(point,rt.window_scale()){
                        if let Some(source)=source{
                            let _=rt.state.client.owner_menu_reserve_root_switch(hit.proof,input,hit.native,hit.row,hit.rect,hit.base,actual,source,hit.portals,at);
                        }
                    }
                    rt.update(|s,_|{s.refresh();});
                }
            }
            return true
        }
        if kind==1||kind==4{return true}
    }
    if source.is_none()||kind!=2||e.origin!=1||e.button!=1||e.pointer_id!=1||e.flags!=0||e.input.modifiers!=0||rt.pointer_captured(){return false}
    let Some(hit)=old_root_pick(rt,point)else{return false};
    rt.state.owner_menu_ui.switches.held=Some(Held{attachment,pointer:e.pointer_id,point,hit,cancelled:false});true
}