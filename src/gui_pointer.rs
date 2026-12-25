// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Generic opt-in in-window input adapters. No application rules or Win32 coordinates.
use super::{ViewStamp, WindowState};
use crate::host::{GuiClient, PointerEventKind as Event};
use crate::UiNode;
use rune::{Cursor, DragPayload, El, PayloadDragOutcome, PointerEvent, Tx};
use serde::Serialize;
use serde_json::json;
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

const MOVE_INTERVAL: Duration = Duration::from_millis(32);

#[derive(Clone, Copy, PartialEq, Serialize)]
struct Coordinates {
    x: f32,
    y: f32,
    window_x: f32,
    window_y: f32,
    pressing: bool,
}

impl Coordinates {
    fn from_pointer(p: PointerEvent) -> Option<Self> {
        let [x, y, window_x, window_y] = [p.x, p.y, p.window_x, p.window_y];
        [x, y, window_x, window_y]
            .iter()
            .all(|v| v.is_finite())
            .then_some(Self {
                x,
                y,
                window_x,
                window_y,
                pressing: p.pressing,
            })
    }
}

#[derive(Default)]
pub(super) struct InputState {
    // Rune's drag bus is process-wide. Accept only this window's, current epoch's payloads.
    window: Arc<()>,
    pending: BTreeMap<String, (ViewStamp, Coordinates)>,
    last_move: BTreeMap<String, Coordinates>,
    last_flush: Option<Instant>,
}

impl InputState {
    pub(super) fn forget_moves(&mut self) {
        self.pending.clear();
        self.last_move.clear();
        self.last_flush = None;
    }

    fn queue_move(&mut self, stamp: ViewStamp, control: &str, point: Coordinates, tx: &mut Tx) {
        if self.last_move.get(control) == Some(&point) {
            self.pending.remove(control);
        } else {
            if let Some(slot) = self.pending.get_mut(control) {
                *slot = (stamp, point);
            } else {
                self.pending.insert(control.to_owned(), (stamp, point));
            }
            // A final position still arrives if the physical mouse stops moving.
            let delay = self.last_flush.map_or(Duration::ZERO, |t| {
                MOVE_INTERVAL.saturating_sub(t.elapsed())
            });
            tx.wake_after(delay);
        }
        tx.live_only();
    }

    pub(super) fn flush_moves(&mut self, client: &GuiClient, tx: &mut Tx) {
        if self.pending.is_empty() {
            return;
        }
        if let Some(delay) = self
            .last_flush
            .and_then(|t| MOVE_INTERVAL.checked_sub(t.elapsed()))
        {
            tx.wake_after(delay);
            return;
        }
        self.last_flush = Some(Instant::now());
        for (control, (stamp, point)) in std::mem::take(&mut self.pending) {
            if let Ok(payload) = serde_json::to_string(&point) {
                let _ = client.pointer_event(stamp, &control, Event::Move, &payload);
                self.last_move.insert(control, point);
            }
        }
    }

    fn leave(&mut self, client: &GuiClient, name: &str) {
        if let Some((stamp, point)) = self.pending.remove(name) {
            // Deliver the final sample before the matching leave, even between poll ticks.
            if let Ok(payload) = serde_json::to_string(&point) {
                let _ = client.pointer_event(stamp, name, Event::Move, &payload);
            }
        }
        self.last_move.remove(name);
    }
}

#[derive(Clone)]
struct Transfer {
    window: Arc<()>,
    stamp: ViewStamp,
    group: Arc<str>,
    source: Arc<str>,
}

fn current_source(n: &UiNode, source: &str, group: &str) -> bool {
    if !n.visible || !n.enabled { return false; }
    if n.name == source { return n.drag_group.as_deref() == Some(group); }
    n.interactive_indices().any(|i| current_source(&n.children[i], source, group))
}

impl Transfer {
    fn accepted(&self, state: &WindowState, destination: &str) -> bool {
        Arc::ptr_eq(&self.window, &state.pointer.window)
            && self.stamp.epoch == state.snapshot.stamp.epoch
            && self.group.as_ref() == destination
            && (self.stamp == state.snapshot.stamp
                || current_source(&state.snapshot.tree, &self.source, &self.group))
    }
}

fn report_transfer(
    state: &mut WindowState, stamp: ViewStamp, id: &str, kind: Event,
    t: &Transfer, payload: serde_json::Value, tx: &mut Tx,
) {
    if Arc::ptr_eq(&t.window, &state.pointer.window) && t.stamp.epoch == stamp.epoch {
        let _ = state.client.transfer_event(stamp, id, kind, &payload.to_string(),
                                            t.source.clone(), t.group.clone());
    }
    if !state.refresh() { tx.live_only(); }
}

fn report(
    state: &mut WindowState,
    stamp: ViewStamp,
    id: &str,
    event: Event,
    payload: serde_json::Value,
    tx: &mut Tx,
) {
    let _ = state
        .client
        .pointer_event(stamp, id, event, &payload.to_string());
    if !state.refresh() {
        tx.live_only();
    }
}

pub(super) fn bind(element: El, node: &UiNode, stamp: ViewStamp, enabled: bool) -> El {
    let mut element = super::event_graphics::bind_drop(element, node, stamp, enabled);

    if !enabled {
        return element;
    }
    let id: Arc<str> = node.name.clone().into();
    if node.track_pointer {
        let moving = id.clone();
        let hover = id.clone();
        element = element
            .chain_on_pointer_move_local_handler(rune::PointerHandler::new(
                move |s: &mut WindowState, p, tx| {
                    if let (true, Some(point)) = (
                        s.snapshot.stamp.epoch == stamp.epoch,
                        Coordinates::from_pointer(p),
                    ) {
                        s.pointer.queue_move(stamp, &moving, point, tx);
                    }
                },
            ))
            .chain_on_hover_change_handler(rune::BoolHandler::new(
                move |s: &mut WindowState, inside, tx| {
                    if !inside {
                        s.pointer.leave(&s.client, &hover);
                    }
                    report(
                        s,
                        stamp,
                        &hover,
                        if inside { Event::Enter } else { Event::Leave },
                        json!({}),
                        tx,
                    );
                },
            ));
    }
    if node.track_pointer
        && node.drag_group.is_none()
        && matches!(
            node.kind.as_str(),
            "form" | "layout" | "rect" | "label" | "image" | "canvas" | "svg" | "progress"
        )
    {
        // A passive pressing observer alone is not a Rune hit target. Give a marked
        // static surface a background target, never a fake Delphi click or a Tab stop.
        element = element.on_background_press(rune::TxHandler::any(|tx| tx.live_only()));
    }
    if node.track_pointer || node.drag_group.is_some() {
        let press = id.clone();
        element = element.chain_on_pressing_change_handler(rune::BoolHandler::new(
            move |s: &mut WindowState, pressed, tx| {
                report(
                    s,
                    stamp,
                    &press,
                    if pressed { Event::Down } else { Event::End },
                    json!({}),
                    tx,
                );
            },
        ));
    }
    if let Some(group) = &node.drag_group {
        let scope: Arc<str> = group.clone().into();
        let source = id.clone();
        let start = id.clone();
        let end = id.clone();
        element = element
            .cursor(Cursor::Grab)
            .draggable(move |s: &WindowState| {
                (s.snapshot.stamp.epoch == stamp.epoch &&
                    (s.snapshot.stamp == stamp || current_source(&s.snapshot.tree, &source, &scope))).then(|| {
                    DragPayload::new(Transfer {
                        window: s.pointer.window.clone(),
                        stamp: s.snapshot.stamp,
                        group: scope.clone(),
                        source: source.clone(),
                    })
                })
            })
            .on_payload_drag_start(move |s: &mut WindowState, item, tx| {
                if let Some(item) = item.downcast_ref::<Transfer>() {
                    report(
                        s,
                        stamp,
                        &start,
                        Event::DragStart,
                        json!({"group":item.group.as_ref()}),
                        tx,
                    );
                }
            })
            .on_payload_drag_end(move |s: &mut WindowState, outcome, tx| {
                let outcome = match outcome {
                    PayloadDragOutcome::Dropped => "dropped",
                    PayloadDragOutcome::ReleasedOutside { .. } => "outside",
                    PayloadDragOutcome::Escaped => "escaped",
                    _ => "cancelled",
                };
                report(
                    s,
                    stamp,
                    &end,
                    Event::DragEnd,
                    json!({"outcome":outcome}),
                    tx,
                );
            });
        // The stock label snapshots the current colors at drag start. Keep its
        // public label metadata, but let Rune rebuild a visual-only pill on view
        // commits (including a per-window theme change), not on pointer moves.
        if !node.display_text().is_empty() {
            let label = node.display_text().to_owned();
            element = element
                .drag_preview_label(label.clone())
                .drag_preview_opacity(0.95)
                .drag_preview(move |s: &WindowState| {
                    let t = s.theme.palette();
                    rune::el()
                        .fill(rune::Color::srgb(t.panel))
                        .border(1., rune::Color::srgb(t.edge))
                        .radius(6.)
                        .px(10.)
                        .py(5.)
                        .child(
                            rune::text(label.as_str())
                                .font(rune::TextStyle::new(13., 500.).lh(18.))
                                .color(rune::Color::srgb(t.ink)),
                        )
                });
        }
    }
    if let Some(group) = &node.drop_group {
        let scope: Arc<str> = group.clone().into();
        let hover = id.clone();
        let dest = id;
        element = element
            .accepts_payload(move |s: &WindowState, p| {
                p.downcast_ref::<Transfer>().is_some_and(|t| t.accepted(s, &scope))
            })
            .on_payload_hover(move |s: &mut WindowState, h, tx| {
                if let Some(t) = h.downcast_ref::<Transfer>() {
                    if h.entered() {
                        report_transfer(s, stamp, &hover, Event::DragEnter, t,
                            json!({"source": t.source.as_ref(), "point": h.point().and_then(Coordinates::from_pointer)}), tx);
                    } else if h.left() {
                        // A leave is cleanup, not a transfer: owners can still unwind their highlight.
                        report(s, stamp, &hover, Event::DragLeave,
                            json!({"source": t.source.as_ref(), "point": h.point().and_then(Coordinates::from_pointer)}), tx);
                    } else {
                        tx.live_only();
                    }
                }
            })
            .on_payload_drop_as(move |s: &mut WindowState, t: &Transfer, p, tx| {
                report_transfer(s, stamp, &dest, Event::Drop, t,
                       json!({"source":t.source.as_ref(), "point":Coordinates::from_pointer(p)}), tx);
            });
    }
    element
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{host::WINDOW_TEST_LOCK, RuneHost};
    use std::cell::{Cell, RefCell};
    use std::ffi::{c_char, c_void, CStr};
    use std::rc::Rc;

    type Events = RefCell<Vec<(String, String, serde_json::Value)>>;

    extern "C" fn record(
        user: *mut c_void,
        name: *const c_char,
        kind: *const c_char,
        json: *const c_char,
    ) {
        // This fixture owns the event sink until both the Rune view and its host are dropped.
        unsafe {
            let events = &*user.cast::<Events>();
            if let (Ok(name), Ok(kind), Ok(value)) = (
                CStr::from_ptr(name).to_str(),
                CStr::from_ptr(kind).to_str(),
                serde_json::from_slice(CStr::from_ptr(json).to_bytes()),
            ) {
                events
                    .borrow_mut()
                    .push((name.to_owned(), kind.to_owned(), value));
            }
        }
    }

    #[test]
    fn actual_rune_drag_paints_preview_routes_coordinates_and_cleans_up() {
        let _window_test = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut events = Events::new(Vec::new());
        let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
        let mut tree = serde_json::from_value::<UiNode>(json!({
          "name":"Root","kind":"form","w":320,"h":200,"children":[
            {"name":"Area","kind":"rect","w":320,"h":200,"track_pointer":true,"children":[
              {"name":"Token","kind":"button","text":"Card","w":80,"h":40,"x":12,"y":12,"drag_group":"note"},
              {"name":"First","kind":"rect","w":72,"h":55,"x":120,"y":75,"drop_group":"note"},
              {"name":"WrongGroup","kind":"rect","w":72,"h":55,"x":225,"y":75,"drop_group":"other"},
              {"name":"Hidden","kind":"rect","w":80,"h":55,"x":120,"y":140,"visible":false,"drop_group":"note"}
            ]}
          ]
        })).unwrap();
        tree.prepare(&mut std::collections::HashSet::new()).unwrap();
        host.change(|s| {
            s.replace_tree(tree);
            Ok(())
        })
        .unwrap();
        let scope = host.open_gui().unwrap();
        let client = scope.client();
        let snapshot = client.snapshot(None).unwrap().unwrap();
        let stamp = snapshot.stamp;
        let mut spec =
            rune::AppSpec::without_init("drag-test", (320.0, 200.0), super::super::view::view);
        spec.poll = Some(super::super::poll);
        let mut rt = spec
            .with_state(WindowState {
                theme: crate::theme::WindowTheme::preview(true),
                #[cfg(all(feature = "bench-telemetry", windows))]
                trace: None,
                #[cfg(all(feature = "bench-telemetry", windows))]
                compare_live: None,
                animations: Default::default(),
                #[cfg(feature = "render-stress")]
                stress: None,
                #[cfg(feature = "render-stress")]
                stress_scale: Cell::new(1.0),
                #[cfg(feature = "live-render-switch")]
                live: None,
                nav: Default::default(),
                geometry: Default::default(),
                overlay_input: Default::default(),
                advanced: Default::default(),
                documents: Default::default(),
                studio: Default::default(),
                ribbon_ui: Default::default(),
                owner_menu_ui: Default::default(),
                owner_cell_ui: Default::default(),
                ribbon_source_input: Default::default(),
                close_query: None,
                client,
                snapshot,
                fields: BTreeMap::new(),
                has_owner_editor: false,
                viewport_offsets: BTreeMap::new(),

                shutdown: Rc::new(Cell::new(None)),
                inputs: Default::default(),
                pointer: InputState::default(),
            })
            .headless_runtime((320.0, 200.0), rune::Env::new(true, 1.5));
        rt.frame(0.0);

        rt.pointer_move(55.0, 40.0);
        rt.pointer_down(55.0, 40.0);
        rt.pointer_move(155.0, 94.0);
        rt.frame(1.0 / 60.0);
        let preview = rt
            .app_drag_preview_rect()
            .expect("native Rune painted a preview");
        assert!(preview[2] > 15.0 && preview[3] > 12.0, "{preview:?}");
        assert_eq!(
            rt.app_drag_hovered(),
            Some(super::super::view::node_key(stamp, "First"))
        );
        rt.pointer_move(260.0, 94.0);
        rt.frame(1.0 / 60.0);
        let moved = rt
            .app_drag_preview_rect()
            .expect("preview followed pointer");
        assert!(
            (moved[0] - preview[0] - 105.0).abs() < 0.6,
            "{preview:?} -> {moved:?}"
        );
        assert_eq!(rt.app_drag_hovered(), None);
        rt.pointer_move(140.0, 102.0);
        rt.pointer_up(140.0, 102.0);
        rt.frame(1.0 / 60.0);
        assert!(rt.app_drag_preview_rect().is_none());
        let event_log = events.borrow();
        assert!(event_log
            .iter()
            .any(|e| e.0 == "First" && e.1 == "drag_enter"));
        assert!(event_log
            .iter()
            .any(|e| e.0 == "First" && e.1 == "drag_leave"));
        assert!(!event_log.iter().any(|e| e.0 == "WrongGroup"));
        let drop = event_log
            .iter()
            .find(|e| e.1 == "drop")
            .expect("delivered drop");
        assert_eq!(drop.0, "First");
        assert_eq!(drop.2["source"], "Token");
        assert_eq!(drop.2["point"]["window_x"], 140.0);
        assert_eq!(drop.2["point"]["window_y"], 102.0);
        assert_eq!(drop.2["point"]["x"], 20.0);
        assert_eq!(drop.2["point"]["y"], 27.0);
        std::mem::drop(event_log);

        rt.pointer_down(50.0, 35.0);
        rt.pointer_move(154.0, 96.0);
        rt.frame(1.0 / 60.0);
        assert!(rt.app_drag_preview_rect().is_some());
        rt.key(rune::KeyEvent {
            key: rune::Key::Escape,
            mods: rune::Mods::default(),
        });
        rt.frame(1.0 / 60.0);
        assert!(rt.app_drag_preview_rect().is_none());
        let event_log = events.borrow();
        assert_eq!(event_log.iter().filter(|e| e.1 == "drop").count(), 1);
        assert!(event_log
            .iter()
            .any(|e| e.0 == "Token" && e.1 == "drag_end" && e.2["outcome"] == "escaped"));
    }

    #[test]
    fn plain_pointer_surface_reports_press_without_intercepting_child_commands_or_drags() {
        let _guard = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let mut events = Events::new(Vec::new());
        let host = RuneHost::start(Some(record), (&mut events as *mut Events).cast()).unwrap();
        let mut tree: UiNode = serde_json::from_value(json!({
            "name":"Root","kind":"form","w":320,"h":180,"children":[
                {"name":"Area","kind":"rect","track_pointer":true,"x":4,"y":4,"w":300,"h":130,
                 "children":[
                    {"name":"Plain","kind":"button","text":"Press","track_pointer":true,"x":8,"y":8,"w":75,"h":40},
                    {"name":"Normal","kind":"button","text":"Normal","x":90,"y":8,"w":75,"h":40},
                    {"name":"Drag","kind":"button","text":"Drag","track_pointer":true,"drag_group":"note","x":168,"y":8,"w":60,"h":40},
                    {"name":"Disabled","kind":"button","track_pointer":true,"enabled":false,"x":230,"y":8,"w":60,"h":40}
                 ]}
            ]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(|s| {
            s.replace_tree(tree);
            Ok(())
        })
        .unwrap();
        let scope = host.open_gui().unwrap();
        let client = scope.client();
        let snapshot = client.snapshot(None).unwrap().unwrap();
        let state = WindowState::from_snapshot(client, snapshot, None);
        let mut spec =
            rune::AppSpec::without_init("pointer", (320., 180.), super::super::view::view);
        spec.poll = Some(super::super::poll);
        let mut rt = spec
            .with_state(state)
            .headless_runtime((320., 180.), rune::Env::new(true, 1.));
        rt.frame(0.);
        let lifecycle = |id: &str| {
            events
                .borrow()
                .iter()
                .filter(|e| {
                    e.0 == id
                        && matches!(
                            e.1.as_str(),
                            "pointer_down" | "pointer_end" | "press" | "drag_start" | "drag_end"
                        )
                })
                .map(|e| e.1.clone())
                .collect::<Vec<_>>()
        };
        let mut click = |x, y, release_x, release_y| {
            rt.pointer_move(x, y);
            rt.pointer_down(x, y);
            rt.frame(0.016);
            rt.pointer_move(release_x, release_y);
            rt.pointer_up(release_x, release_y);
            rt.frame(0.016);
        };
        // An empty area of the tracked rectangle owns its press, even if released outside.
        click(25., 92., 315., 165.);
        assert_eq!(lifecycle("Area"), ["pointer_down", "pointer_end"]);
        // A child's own click wins; the containing rectangle is not its press owner.
        click(33., 32., 33., 32.);
        let plain = lifecycle("Plain");
        assert_eq!(plain.iter().filter(|e| *e == "press").count(), 1);
        assert_eq!(
            plain
                .into_iter()
                .filter(|e| e != "press")
                .collect::<Vec<_>>(),
            ["pointer_down", "pointer_end"]
        );
        click(134., 32., 134., 32.);
        assert_eq!(lifecycle("Normal"), ["press"]);
        assert_eq!(lifecycle("Area"), ["pointer_down", "pointer_end"]);
        click(192., 32., 192., 32.);
        let drag = lifecycle("Drag");
        assert_eq!(drag.iter().filter(|e| *e == "press").count(), 1);
        assert_eq!(
            drag.into_iter()
                .filter(|e| e != "press")
                .collect::<Vec<_>>(),
            ["pointer_down", "pointer_end"]
        );
        click(269., 32., 269., 32.);
        assert!(lifecycle("Disabled").is_empty());
    }

    #[test]
    fn drag_source_and_destination_are_rechecked_on_release_even_before_repaint() {
        let _lock = WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        for mutation in ["none", "unrelated", "source-disabled", "parent-disabled",
                         "parent-hidden", "other-tab", "target-disabled", "target-hidden",
                         "different-group", "epoch"] {
            let mut events=Events::new(Vec::new());
            let host=RuneHost::start(Some(record),(&mut events as *mut Events).cast()).unwrap();
            let mut tree:UiNode=serde_json::from_value(json!({
                "name":"Root","kind":"form","w":360,"h":200,"children":[
                    {"name":"Tabs","kind":"tabs","w":170,"h":180,
                     "data_nav":{"active":"first","tab_header":{"position":"top","height":32},
                                 "entries":[{"key":"first","label":"A","page":"SourcePage"},
                                            {"key":"second","label":"B","page":"Other"}]},
                     "children":[{"name":"SourcePage","kind":"layout","w":170,"h":145,
                                 "children":[{"name":"Card","kind":"button","w":68,"h":50,
                                              "x":12,"y":12,"text":"Test","drag_group":"note"}]},
                                 {"name":"Other","kind":"layout","w":170,"h":145}]},
                    {"name":"Basket","kind":"rect","x":190,"y":55,"w":84,"h":64,"drop_group":"note"},
                    {"name":"Unrelated","kind":"label","x":0,"y":185,"w":60,"h":12,"text":"x"}
            ]})).unwrap();
            tree.prepare(&mut Default::default()).unwrap();
            host.change(|s| {s.replace_tree(tree); Ok(())}).unwrap();
            let scope=host.open_gui().unwrap();
            let client=scope.client();
            let snapshot=client.snapshot(None).unwrap().unwrap();
            let stamp=snapshot.stamp;
            let source_key=super::super::view::node_key(stamp,"Card");
            let dest_key=super::super::view::node_key(stamp,"Basket");
            let mut spec=rune::AppSpec::without_init("drag eligibility",(360.,200.),super::super::view::view);
            spec.poll=Some(super::super::poll);
            let mut rt=spec.with_state(WindowState::from_snapshot(client,snapshot,None))
                .headless_runtime((360.,200.),rune::Env::new(true,1.));
            rt.frame(0.);
            let (x,y)=rt.find(&source_key).expect("mounted source");
            let (dx,dy)=rt.find(&dest_key).expect("mounted target");
            rt.pointer_move(x,y); rt.pointer_down(x,y); rt.pointer_move(dx,dy); rt.frame(0.016);
            assert_eq!(rt.app_drag_hovered().as_deref(),Some(dest_key.as_str()),"real native drag: {mutation}");
            assert!(events.borrow().iter().any(|e|e.0=="Card" && e.1=="drag_start"),"{mutation}");
            // Deliberately do not poll a new view before releasing. Its stale callbacks are
            // still installed and the host must linearize eligibility against the current tree.
            host.change(move |s| {
                match mutation {
                    "none" => (),
                    "unrelated" => s.node("Unrelated",false)?.set_text("owner".into())?,
                    "source-disabled" => s.node("Card",false)?.enabled=false,
                    "parent-disabled" => s.node("SourcePage",false)?.enabled=false,
                    "parent-hidden" => s.node("SourcePage",false)?.visible=false,
                    "other-tab" => s.apply_nav("Tabs",false,&crate::data_nav::Action::Select{key:"second".into()})?,
                    "target-disabled" => s.node("Basket",false)?.enabled=false,
                    "target-hidden" => s.node("Basket",false)?.visible=false,
                    "different-group" => s.node("Card",false)?.drag_group=Some("other".into()),
                    "epoch" => {let tree=s.tree.as_ref().unwrap().clone();s.replace_tree(tree);},
                    _=>unreachable!(),
                }
                Ok(())
            }).unwrap();
            rt.pointer_up(dx,dy); rt.frame(0.016);
            assert_eq!(events.borrow().iter().filter(|e|e.0=="Basket" && e.1=="drop").count(),
                        usize::from(matches!(mutation,"none"|"unrelated")),"{mutation}");
            assert!(rt.app_drag_preview_rect().is_none(),"finish cleanup: {mutation}");
        }
    }

}
