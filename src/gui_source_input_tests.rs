// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Real pinned Rune headless presented hierarchy and hit routing. The owner
//! thread/worker scope below is explicit synthetic native input test setup;
//! this is not OS-native applied mask or physical capture acceptance.
use super::*;
use crate::{host::WINDOW_TEST_LOCK,RuneHost,UiNode};
use rune::{Cx,El,Env,AppSpec,col,el};
const OCC:u64=12;
fn view(s:&WindowState,_:&mut Cx<WindowState>)->El{
    let glyph=el().key("actual-glyph").role("button").label("Submit").size(100.,30.)
        .focusable(true).hit().fill(rune::Color::srgb(0x286090)).on_press(|_:&mut WindowState|{});
    let base=col().key("actual-base").test_id(marker(OCC)).size(s.snapshot.tree.w,80.).fill(rune::Color::srgb(0xaaaec0));
    let root=col().size(640.,480.);
    // A test-only local view retarget; exact authored worker snapshot is not
    // changed. The child hit can stay fixed while its owning base changes.
    let ordinary=el().key("ordinary-stock").role("button").label("Ordinary").size(100.,32.)
        .focusable(true).hit().fill(rune::Color::srgb(0x669966)).on_press(|s:&mut WindowState|s.snapshot.tree.h+=1.);
    if s.snapshot.tree.h>400.{root.child(base).child(glyph).child(ordinary)}
    else{root.child(base.child(glyph)).child(ordinary)}
}
fn draw(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative)->bool{
    let mut drew=false;
    for _ in 0..5 {
        rt.frame(0.016);
        if rt.core().last_frame_paint_passes()>0{
            after_drawn(rt,native,None,false);drew=true;
        }
    }
    drew
}
// These geometry fixtures deliberately render a detached marked hierarchy, not
// an actual mounted SearchBox. The production synchronizer correctly removes
// a synthetic SearchSubmit declaration for the ordinary authored button. Only
// the test presents that detached declaration at the genuine post-sync seam;
// the actual retained element collector and worker are unchanged.
fn draw_fixture(rt:&mut rune::Runtime<WindowState>,native:RibbonSourceNative,mount:&Mount)->bool{
    let mut drew=false;
    for _ in 0..5 {
        rt.frame(0.016);
        if rt.core().last_frame_paint_passes()>0{
            rt.state.ribbon_source_input.set_mounts(RibbonSourceKind::SearchSubmit,vec![mount.clone()]);
            assert_eq!(rt.state.ribbon_source_input.declarations[1].len(),1);
            assert!(sync_drawn_mounts(rt,native,false,false));
            assert!(rt.state.ribbon_source_input.declarations[1].is_empty(),"ordinary button does not mount production SearchBox authority");
            rt.state.ribbon_source_input.set_mounts(RibbonSourceKind::SearchSubmit,vec![mount.clone()]);
            collect_synced_drawn(rt,native,None,false);drew=true;
        }
    }
    drew
}
fn with_fixture(test:impl FnOnce(&mut rune::Runtime<WindowState>,RibbonSourceNative,&Mount)){
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_value(serde_json::json!({"name":"Root","kind":"form","w":320,"h":300,
        "children":[{"name":"Main","kind":"ribbon","x":0,"y":0,"w":320,"h":100}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();
    h.change(move|s|{
        s.replace_tree(tree);
        s.install_ribbon("Main",crate::ribbon::RibbonModel::parse(
            "<customUI><ribbon><tabs><tab id=\"home\" label=\"Home\"><group id=\"g\" label=\"Tools\"><button id=\"action\" label=\"Action\"/></group></tab></tabs></ribbon></customUI>")?)
    }).unwrap();
    let m=h.run(|s|s.ribbon_model("Main",false)).unwrap();
    let scope=h.open_embedded_gui().unwrap();let client=scope.client();
    let native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:77,binding:1,viewport:1,activation:1,arrival:10};
    client.ribbon_source_native(Some(native),10,None).unwrap();
    let snapshot=client.snapshot(None).unwrap().unwrap();
    let mut state=WindowState::from_snapshot(client,snapshot,None);
    let mount=Mount{
        base_key:"actual-base".into(),marker:marker(OCC),target:"Main".into(),id:"action".into(),
        generation:m.generation,revision:m.revision,occurrence:OCC,anchors:vec![Anchor{
            key:"actual-glyph".into(),role:"button",action:Action::SearchGlyph,portal:None}],
        continuation:None,portals:vec![],retiring_portal:None,
    };
    state.ribbon_source_input.native(Some(native));
    let mut rt=AppSpec::without_init("Source input actual headless",(640.,480.),view)
        .with_state(state).headless_runtime((640.,480.),Env::new(true,1.));
    assert!(draw_fixture(&mut rt,native,&mount));
    assert!(rt.state.ribbon_source_input.drawn.as_ref().unwrap().hits.contains_key("actual-glyph"));
    test(&mut rt,native,&mount);
    drop(rt);drop(scope);
}
fn hit(rt:&rune::Runtime<WindowState>)->Hit{rt.state.ribbon_source_input.drawn.as_ref().unwrap().hits["actual-glyph"].clone()}
fn center(h:&Hit)->[f32;2]{[h.rect[0]+h.rect[2]/2.,h.rect[1]+h.rect[3]/2.]}
#[test]
fn actual_base_away_back_with_same_child_hit_cannot_revive_held_native_gesture(){
    with_fixture(|rt,native,mount|{
        let original=hit(rt);let point=center(&original);
        input(rt,10,2,point,1,1,false,0,"");
        assert!(rt.state.ribbon_source_input.held.is_some(),"actual marked child hit must be held");
        {let _tag=rune_host::input::time::owner_scope(Some(10));rt.window_pointer_down(point[0],point[1]);}
        rt.update(|s,_|s.snapshot.tree.w=360.);
        assert!(draw_fixture(rt,native,mount));
        let changed=hit(rt);assert_eq!(changed.rect,original.rect,"fixed child did not move");
        assert_ne!(changed.base.rect,original.base.rect,"actual owning base changed");
        assert!(rt.state.ribbon_source_input.held.is_none(),"intermediate actual base change must retire hold");
        rt.update(|s,_|s.snapshot.tree.w=320.);
        assert!(draw_fixture(rt,native,mount));assert_eq!(hit(rt).base.rect,original.base.rect);
        rt.state.client.ribbon_source_native(Some(native),11,Some(native)).unwrap();
        input(rt,11,3,point,1,1,true,0,"");
        {let _tag=rune_host::input::time::owner_scope(Some(11));
            assert!(take_search(&mut rt.state,"actual-glyph",OCC,true,false).is_none(),"old held gesture cannot revive");
            rt.window_pointer_up(point[0],point[1]);}
        // A genuinely new physical-tag fixture down/up over the current
        // actual hit is allowed, rather than disabling the whole feature.
        let fresh=RibbonSourceNative{arrival:12,..native};
        rt.state.client.ribbon_source_native(Some(fresh),12,Some(native)).unwrap();
        rt.state.ribbon_source_input.native(Some(fresh));
        input(rt,12,2,point,1,1,false,0,"");assert!(rt.state.ribbon_source_input.held.is_some());
        {let _tag=rune_host::input::time::owner_scope(Some(12));rt.window_pointer_down(point[0],point[1]);}
        rt.state.client.ribbon_source_native(Some(fresh),13,Some(fresh)).unwrap();
        input(rt,13,3,point,1,1,true,0,"");
        let _tag=rune_host::input::time::owner_scope(Some(13));
        let proof=take_search(&mut rt.state,"actual-glyph",OCC,true,false).expect("fresh actual headless hit");
        assert_eq!(proof.input_tag,13);assert_eq!(proof.base.rect,original.base.rect);
        rt.window_pointer_up(point[0],point[1]);
    });
}
#[test]
fn actual_visible_sibling_cannot_borrow_exact_mounted_base_proof(){
    with_fixture(|rt,native,mount|{
        rt.update(|s,_|s.snapshot.tree.h=450.);
        assert!(draw_fixture(rt,native,mount));
        let elems=rt.elements();
        let base=elems.iter().find(|e|e.key.as_deref()==Some("actual-base")).unwrap();
        let sibling=elems.iter().find(|e|e.key.as_deref()==Some("actual-glyph")).unwrap();
        assert!(!sibling.path.strip_prefix(&base.path).is_some_and(|tail|tail.starts_with('/')));
        assert!(rt.state.ribbon_source_input.drawn.is_none(),"real visible unrelated sibling must invalidate source proof");
    });
}

#[test]
fn source_retirement_worker_error_clears_local_authority_and_stock_focus_hide_input_continues(){
    with_fixture(|rt,native,_|{
        let point=center(&hit(rt));input(rt,10,2,point,1,1,false,0,"");
        assert!(rt.state.ribbon_source_input.held.is_some());
        let mut attempted=Vec::new();
        // Inject a source-lane worker STALE exactly at retirement. The
        // actual retained native-independent Runtime continues ordinary
        // focus/visibility and later stock pointer routing.
        assert_eq!(rt.state.ribbon_source_input.revoke_native(|old|{
            attempted.push(old);Err(crate::STALE)
        }),Err(crate::STALE));
        assert_eq!(attempted,vec![native]);
        let u=&rt.state.ribbon_source_input;
        assert!(u.current().is_none()&&u.held.is_none()&&u.captured.is_empty()&&u.faulted());
        assert!(u.retirement_pending());
        rt.window_focus(false);rt.set_live_visible(false);rt.frame(0.016);
        rt.set_live_visible(true);rt.window_focus(true);rt.frame(0.016);
        let stock=rt.elements().into_iter().find(|e|e.key.as_deref()==Some("ordinary-stock")).unwrap().rect;
        let p=[stock[0]+stock[2]/2.,stock[1]+stock[3]/2.];let before=rt.state.snapshot.tree.h;
        rt.window_pointer_down(p[0],p[1]);rt.window_pointer_up(p[0],p[1]);rt.frame(0.016);
        assert_eq!(rt.state.snapshot.tree.h,before+1.,"ordinary stock actual callback unaffected by source retirement failure");
        let client=rt.state.client.clone();
        rt.state.ribbon_source_input.revoke_native(|old|{
            assert_eq!(old,native);client.ribbon_source_retire_native_exact(old,11)
        }).unwrap();
        assert!(rt.state.ribbon_source_input.current().is_none());
        assert!(!rt.state.ribbon_source_input.retirement_pending());
    });
}

#[test]
fn source_quarantine_needs_trusted_reauthorization_and_retirement_before_retry(){
    let mut u=Ui::default();
    assert!(u.may_sync(false));
    u.quarantine_local();
    for _ in 0..64{assert!(!u.may_sync(false),"passive frame must not retry failed activation");}
    assert!(u.may_sync(true),"genuine lifecycle may try again");
    with_fixture(|_,native,_|{
        u.note_attempt(native);
        assert!(!u.may_sync(false)&&!u.may_sync(true),"exact unresolved retirement blocks even meaningful input");
        u.revoke_native(|seen|{assert_eq!(seen,native);Ok(())}).unwrap();
        assert!(u.may_sync(false),"only proven retirement removes quarantine");
    });
}


#[test]
fn dialog_clip_proof_uses_exact_edges_and_rejects_the_smallest_distinct_clip(){
    // Actual animated retained dialog geometry observed in the original
    // failing calendar diagnostic: reconstructed width differs despite
    // exact full represented edges. One ULP true edge loss still rejects.
    let r=[95.113304_f32,62.,251.77342,267.759];
    let edges=[r[0],r[1],r[0]+r[2],r[1]+r[3]];
    let reconstructed=[edges[0],edges[1],edges[2]-edges[0],edges[3]-edges[1]];
    assert_ne!(r,reconstructed);
    assert!(exact_full_edges(r,edges));
    let mut clipped=edges;clipped[2]=f32::from_bits(edges[2].to_bits()-1);
    assert!(!exact_full_edges(r,clipped));
    clipped=edges;clipped[0]=f32::from_bits(edges[0].to_bits()+1);
    assert!(!exact_full_edges(r,clipped));

    fn paint(w:&f32,_:&mut Cx<f32>)->El{
        // The fractional child must actually be INSIDE the physical clip
        // after 144-DPI clip rounding. A zero inset can clip its leading edge
        // even with a wider parent. Keep a real small inset all around.
        el().size(520.,400.).fill(rune::Color::srgb(0x102030))
            .child(el().absolute(94.,61.).size(*w,270.).clip_rounded(0.)
                .child(el().absolute(1.113304,1.).size(251.77342,267.759).key("actual-dialog").role("dialog")
                    .fill(rune::Color::srgb(0x446688)).transition(rune::Transition::none())))
    }
    let mut rt=AppSpec::without_init("Inset dialog clip proof",(520.,400.),paint).with_state(254_f32)
        .headless_runtime((520.,400.),Env::new(true,1.5));
    rt.invalidate();for _ in 0..4{rt.frame(0.016);}
    // Direct retained geometry readback; actual Drawn/collector/worker are
    // separately exercised by the integrated calendar test.
    let before=rt.elements().into_iter().find(|e|e.key.as_deref()==Some("actual-dialog")).unwrap();
    assert!(exact_full_dialog(&rt,&before),"actual unclipped retained dialog");
    let [x,y,w,h]=before.rect;let full=[x,y,x+w,y+h];
    let node=rt.core().node(&before.path).unwrap();
    use rune::runtime::motion::launches::VisibleRect;
    assert_eq!(rt.core().visible_node_rect(node.id),VisibleRect::Rect(full));
    assert_ne!(before.visible,before.rect,"actual width reconstruction ULP, not a true clip");
    rt.update(|w,tx|{*w=252.;tx.instant();});
    rt.invalidate();for _ in 0..4{rt.frame(0.016);}
    let now=rt.elements().into_iter().find(|e|e.key.as_deref()==Some("actual-dialog")).unwrap();
    assert_eq!(now.rect,before.rect,"actual dialog geometry unchanged; only its parent clip moved");
    let VisibleRect::Rect(edges)=rt.core().visible_node_rect(rt.core().node(&now.path).unwrap().id)else{panic!("actual partial clip")};
    assert_eq!(edges[0],full[0]);assert_eq!(edges[1],full[1]);assert!(edges[2]<full[2]);assert_eq!(edges[3],full[3]);
    assert!(now.visible[2]<now.rect[2],"actual nonzero small physical clip");
    assert!(!exact_full_dialog(&rt,&now),"true clipped represented edge cannot authorize");
}

#[test]
fn actual_owned_editor_focus_only_native_text_can_capture_source_proof(){
    // Actual retained own editor view and worker. The native scope/tag are
    // explicit neutral headless test setup, not an HWND or OS input claim.
    // No source provider is invoked by this receipt-routing test.
    use crate::owner_editor::{Group,Field,Selection};
    let _lock=WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
    let h=RuneHost::start(None,std::ptr::null_mut()).unwrap();
    let mut tree:UiNode=serde_json::from_value(serde_json::json!({"name":"Root","kind":"form","w":320,"h":180,
      "children":[{"kind":"edit","name":"Plain","text":"seed","max_length":64,"x":12,"y":12,"w":180,"h":38},
        {"kind":"edit","name":"Derived","text":"SEED","max_length":64,"read_only":true,"x":12,"y":60,"w":180,"h":38}]})).unwrap();
    tree.prepare(&mut Default::default()).unwrap();h.change(move|s|{s.replace_tree(tree);Ok(())}).unwrap();
    let epoch=h.owner_editor_get("Plain".into(),None).unwrap().document_epoch;
    let field=|name:&str,value:&str,editable:bool|Field{name:name.into(),occurrence:0,editable,max_units:64,
        draft:value.into(),raw:value.into(),committed:value.into(),display:value.into(),
        selection:editable.then_some(Selection{anchor:0,focus:4}),error:None};
    h.install_owner_editor_group(epoch,Group{generation:0,revision:1,dirty:false,
        fields:vec![field("Plain","seed",true),field("Derived","SEED",false)]}).unwrap();
    let scope=h.open_embedded_gui().unwrap();let client=scope.client();
    let native=RibbonSourceNative{receiver:client.owner_menu_gui_id().unwrap(),session:91,binding:1,viewport:1,activation:1,arrival:20};
    client.ribbon_source_native(Some(native),20,None).unwrap();
    let snapshot=client.snapshot(None).unwrap().unwrap();let mut state=WindowState::from_snapshot(client,snapshot,None);
    state.ribbon_source_input.native(Some(native));
    let mut rt=AppSpec::without_init("Actual owned editor native text receipt",(320.,180.),super::super::view::view)
        .with_state(state).headless_runtime((320.,180.),Env::new(true,1.));
    rt.frame(0.);
    let key=owner_editor_key(&rt.state,"Plain");
    rt.update(|_,tx|tx.focus(key.as_str(),false));rt.invalidate();
    assert!(draw(&mut rt,native));
    assert_eq!(rt.presented_focus_key(),Some(key.as_str()));
    let hit=rt.state.ribbon_source_input.drawn.as_ref().unwrap().hits[&key].clone();
    assert!(matches!(hit.action,Action::EditorText{..}));
    // Paired key metadata never becomes source text authority. The exact
    // owned focus intercepts physical key edges, but captures no receipt.
    input(&mut rt,20,7,[0.,0.],3,0,false,0,"\u{43a}");
    assert!(owner_editor_input(&mut rt,7,3,"\u{43a}"));
    assert!(owner_editor_input(&mut rt,8,3,"\u{43a}"));
    assert!(rt.state.ribbon_source_input.captured.is_empty());
    input(&mut rt,20,9,[0.,0.],3,0,false,0,"a"); // wrong origin
    input(&mut rt,19,9,[0.,0.],4,0,false,0,"a"); // wrong arrival
    assert!(rt.state.ribbon_source_input.captured.is_empty());
    // Actual retained text anchor + exact native text origin/tag only.
    input(&mut rt,20,9,[0.,0.],4,0,false,0,"a");
    assert_eq!(rt.state.ribbon_source_input.captured.len(),1);
    let _tag=rune_host::input::time::owner_scope(Some(20));
    let proof=take(&mut rt.state,hit.exposure.occurrence,hit.action.clone(),|actual|actual==key)
        .expect("one exact current native text receipt");
    assert_eq!(proof.kind,RibbonSourceKind::EditorDraft);
    assert!(take(&mut rt.state,hit.exposure.occurrence,hit.action,|actual|actual==key).is_none());
    assert_eq!(rt.state.fields["Plain"].editor.text,"seed");
    assert!(rt.state.fields["Plain"].owner_pending.is_none());
}
