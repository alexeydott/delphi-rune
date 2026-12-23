// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Adapt Rune Kit's retained graph, including its own world-space geometry,
//! keyboard interaction and wire validator. Only completed gestures cross the FIFO.
use super::{Origin, WindowState};
use crate::rich_controls::{GraphEdge, GraphMove, GraphSpec, Input};
use rune::El;
use rune_kit_core::node_graph as kit;
use std::rc::Rc;

// Rune keys are path-like, and Kit concatenates node/port IDs with ':'. Escape
// all structural delimiters. Preserve normal SDK keys for accessible tooling.
fn ui_id(s: &str) -> String {
    s.replace('%', "%25")
        .replace('/', "%2F")
        .replace(':', "%3A")
}
fn sdk_id(s: &str) -> String {
    s.replace("%3A", ":")
        .replace("%2F", "/")
        .replace("%25", "%")
}

fn materialize(m: &GraphSpec) -> kit::NodeGraphState {
    let mut g = kit::NodeGraphState::new();
    g.set_allow_cycles(m.allow_cycles);
    g.set_allow_parallel_edges(m.allow_parallel_edges);
    g.set_allow_self_loops(m.allow_self_loops);
    for n in m.nodes.iter() {
        let mut node = kit::GraphNode::new(ui_id(&n.key), n.label.clone(), [n.x, n.y]);
        for (port, is_out) in n
            .inputs
            .iter()
            .map(|p| (p, false))
            .chain(n.outputs.iter().map(|p| (p, true)))
        {
            let mut k = if is_out {
                kit::PortSpec::output(ui_id(&port.key), &port.label)
            } else {
                kit::PortSpec::input(ui_id(&port.key), &port.label)
            };
            if let Some(t) = &port.data_type {
                k = k.data_type(t);
            }
            node = node.port(k);
        }
        let rows = n.inputs.len().max(n.outputs.len());
        // Port handles must not overlap even when an owner supplies more
        // endpoints than the Kit's two-line default card was designed for.
        node = node.size(160., 76f32.max(28. + rows as f32 * 22.));
        g.add_node(node);
    }
    for e in m.edges.iter() {
        g.add_edge(kit::GraphEdge::new(
            ui_id(&e.key),
            kit::PortEndpoint::new(ui_id(&e.from_node), ui_id(&e.from_port)),
            kit::PortEndpoint::new(ui_id(&e.to_node), ui_id(&e.to_port)),
        ));
    }
    for k in &m.selected_nodes {
        g.select_node(&ui_id(k).into(), true);
    }
    for k in &m.selected_edges {
        g.select_edge(&ui_id(k).into(), true);
    }
    g
}
pub(super) struct Entry {
    pub(super) state: kit::NodeGraphState,
    scope: u64,
    rev: u64,
    expected: Option<u64>,
    lifetime: Rc<()>,
    touched: bool,
    camera: (f32, [f32; 2]),
    notify: Option<std::time::Instant>,
}
impl Entry {
    pub(super) fn new(m: &GraphSpec, scope: u64, rev: u64) -> Self {
        Self {
            state: materialize(m),
            scope,
            rev,
            expected: None,
            lifetime: Rc::new(()),
            touched: false,
            camera: (1., [0., 0.]),
            notify: None,
        }
    }
    pub(super) fn sync(&mut self, m: &GraphSpec, scope: u64, rev: u64) {
        if self.rev == rev && self.scope == scope {
            return;
        }
        if self.scope == scope && self.expected.take() == Some(rev) {
            // The very gesture already applied by Kit. Preserve its pointer capture,
            // camera and selection through synchronous Delphi readback.
            self.rev = rev;
        } else {
            // Same address but replaced externally (including re-entrant owner changes):
            // discard the uncommitted drag, and fence callbacks retained by Rune.
            let mut next = Self::new(m, scope, rev);
            std::mem::swap(self.state.camera_mut(), next.state.camera_mut());
            next.camera = next.state.camera().resolved();
            *self = next;
        }
    }
}

fn input(change: kit::NodeGraphChange) -> Option<Input> {
    Some(match change {
        kit::NodeGraphChange::MoveNodes {
            phase: kit::ChangePhase::Commit,
            moves,
        } => Input::GraphMove {
            moves: moves
                .into_iter()
                .map(|m| GraphMove {
                    key: sdk_id(m.id.as_str()),
                    x: m.to[0],
                    y: m.to[1],
                })
                .collect(),
        },
        kit::NodeGraphChange::Connect { edge } => Input::GraphConnect {
            edge: GraphEdge {
                key: sdk_id(edge.id.as_str()),
                from_node: sdk_id(edge.from.node.as_str()),
                from_port: sdk_id(edge.from.port.as_str()),
                to_node: sdk_id(edge.to.node.as_str()),
                to_port: sdk_id(edge.to.port.as_str()),
            },
        },
        kit::NodeGraphChange::SelectionChanged { nodes, edges } => Input::GraphSelect {
            nodes: nodes.iter().map(|n| sdk_id(n.as_str())).collect(),
            edges: edges.iter().map(|e| sdk_id(e.as_str())).collect(),
        },
        kit::NodeGraphChange::RemoveNodes { ids, .. } => Input::GraphDelete {
            nodes: ids.iter().map(|n| sdk_id(n.as_str())).collect(),
            edges: vec![],
        },
        kit::NodeGraphChange::RemoveEdges { ids } => Input::GraphDelete {
            nodes: vec![],
            edges: ids.iter().map(|e| sdk_id(e.as_str())).collect(),
        },
        kit::NodeGraphChange::MoveNodes { .. } | kit::NodeGraphChange::Reparent { .. } => {
            return None
        }
    })
}
pub(super) fn control(
    s: &WindowState,
    m: &GraphSpec,
    t: Origin,
    frame: El,
    sz: (f32, f32),
    en: bool,
) -> El {
    let Some(e) = s.studio.graphs.get(&t.name) else {
        return frame;
    };
    let own = e.lifetime.clone();
    let lens = own.clone();
    let name = t.name.clone();
    let key = format!("{}-graph", t.key());
    let mut graph = kit::NodeGraph::new(move |s: &mut WindowState| {
        if let Some(e) = s
            .studio
            .graphs
            .get_mut(&name)
            .filter(|e| Rc::ptr_eq(&e.lifetime, &lens))
        {
            e.touched = true;
            s.studio.graph_work = true;
            &mut e.state
        } else {
            &mut s.studio.graph_scratch
        }
    })
    .key(key)
    .label(&m.label)
    .read_only(m.read_only || !en)
    .focusable_edges(true)
    .reparent_validator(|_, _, _| false);
    if en {
        graph = graph.on_change(move |s, change, _tx| {
            let Some(action) = input(change) else {
                return;
            };
            let Some(e) = s
                .studio
                .graphs
                .get(&t.name)
                .filter(|e| Rc::ptr_eq(&e.lifetime, &own))
            else {
                return;
            };
            // Selection followed by Begin/Commit may share one captured lens. Only
            // this unchanged native instance may advance through its own accepted mutations.
            let at = Origin {
                name: t.name.clone(),
                stamp: t.stamp,
                revision: e.rev,
            };
            let receipt = at.dispatch(s, action, true);
            if let Some(current) = s
                .studio
                .graphs
                .get_mut(&at.name)
                .filter(|c| Rc::ptr_eq(&c.lifetime, &own))
            {
                current.expected = receipt;
                // Local Kit changed first. A stale/invalid FIFO submission must not
                // leave speculative topology visible, even if the owner produced no redraw.
                if receipt.is_none() {
                    current.rev = 0;
                }
            }
            if !s.refresh() && receipt.is_none() {
                super::sync(s, false);
            }
        });
    }
    let built = graph.build(&e.state, [sz.0.max(1.), sz.1.max(1.)], s.theme.kit());
    frame.child(if en {
        built
    } else {
        built.inert().disabled(true)
    })
}

pub(super) fn tick(s: &mut WindowState, tx: &mut rune::Tx) -> bool {
    if !std::mem::take(&mut s.studio.graph_work) {
        return false;
    }
    let now = std::time::Instant::now();
    let mut due = Vec::new();
    for (name, e) in &mut s.studio.graphs {
        if std::mem::take(&mut e.touched) {
            let camera = e.state.camera().resolved();
            if e.camera != camera {
                e.camera = camera;
                e.notify = Some(now + std::time::Duration::from_millis(150));
            }
        }
        if let Some(at) = e.notify {
            if at <= now {
                e.notify = None;
                due.push((name.clone(), e.rev, e.camera));
            } else {
                tx.wake_after(at - now);
                s.studio.graph_work = true;
            }
        }
    }
    let mut dirty = false;
    for (name, rev, (zoom, [pan_x, pan_y])) in due {
        let o = Origin::new(s, &name, rev);
        if o.dispatch(s, Input::GraphViewport { pan_x, pan_y, zoom }, false)
            .is_some()
        {
            dirty |= s.refresh();
        }
    }
    dirty
}
