// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::{
    bounded, checked, id, json, label, take, Arc, Code, Deserialize, HashSet, Input, Map,
    Serialize, Value, OUT_OF_RANGE, STALE,
};
use std::collections::HashMap;
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GraphPort {
    pub key: String,
    pub label: String,
    #[serde(default)]
    pub data_type: Option<String>,
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GraphNode {
    pub key: String,
    pub label: String,
    pub x: f32,
    pub y: f32,
    #[serde(default)]
    pub inputs: Vec<GraphPort>,
    #[serde(default)]
    pub outputs: Vec<GraphPort>,
}
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GraphEdge {
    pub key: String,
    pub from_node: String,
    pub from_port: String,
    pub to_node: String,
    pub to_port: String,
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GraphMove {
    pub key: String,
    pub x: f32,
    pub y: f32,
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GraphSpec {
    pub label: String,
    #[serde(default)]
    pub nodes: Arc<Vec<GraphNode>>,
    #[serde(default)]
    pub edges: Arc<Vec<GraphEdge>>,
    #[serde(default)]
    pub selected_nodes: Vec<String>,
    #[serde(default)]
    pub selected_edges: Vec<String>,
    #[serde(default)]
    pub read_only: bool,
    #[serde(default)]
    pub allow_cycles: bool,
    #[serde(default)]
    pub allow_parallel_edges: bool,
    #[serde(default)]
    pub allow_self_loops: bool,
}
fn subset<'a>(keys: &'a [String], exists: impl Fn(&str) -> bool) -> Result<HashSet<&'a str>, Code> {
    bounded(keys.len())?;
    let mut set = HashSet::with_capacity(keys.len());
    for k in keys {
        checked(exists(k) && set.insert(k.as_str()))?
    }
    Ok(set)
}
impl GraphSpec {
    /// Validate endpoints and graph policy in linear time. Never recurse through an owner graph.
    pub(super) fn validate(&self) -> Result<(), Code> {
        label(&self.label)?;
        bounded(self.nodes.len())?;
        bounded(self.edges.len())?;
        let mut nodes = HashMap::with_capacity(self.nodes.len());
        let mut ports = HashMap::new();
        for (i, n) in self.nodes.iter().enumerate() {
            id(&n.key)?;
            label(&n.label)?;
            checked(
                nodes.insert(n.key.as_str(), i).is_none() && n.x.is_finite() && n.y.is_finite(),
            )?;
            if n.inputs
                .len()
                .saturating_add(n.outputs.len())
                .saturating_add(ports.len())
                > 16_384
            {
                return Err(OUT_OF_RANGE);
            }
            for (output, group) in [(false, &n.inputs), (true, &n.outputs)] {
                for p in group {
                    id(&p.key)?;
                    label(&p.label)?;
                    if let Some(t) = &p.data_type {
                        id(t)?
                    }
                    checked(
                        ports
                            .insert((i, p.key.as_str()), (output, p.data_type.as_deref()))
                            .is_none(),
                    )?;
                }
            }
        }
        let mut edges = HashSet::with_capacity(self.edges.len());
        let mut pairs = HashSet::new();
        let mut outgoing = vec![Vec::<usize>::new(); self.nodes.len()];
        let mut indegree = vec![0usize; self.nodes.len()];
        for e in self.edges.iter() {
            id(&e.key)?;
            checked(edges.insert(e.key.as_str()))?;
            let a = *nodes
                .get(e.from_node.as_str())
                .ok_or(crate::INVALID_SCHEMA)?;
            let b = *nodes.get(e.to_node.as_str()).ok_or(crate::INVALID_SCHEMA)?;
            let &(out, ty) = ports
                .get(&(a, e.from_port.as_str()))
                .ok_or(crate::INVALID_SCHEMA)?;
            let &(into, tz) = ports
                .get(&(b, e.to_port.as_str()))
                .ok_or(crate::INVALID_SCHEMA)?;
            checked(out && !into && ty.zip(tz).is_none_or(|(x, y)| x == y))?;
            checked(
                self.allow_parallel_edges
                    || pairs.insert((a, e.from_port.as_str(), b, e.to_port.as_str())),
            )?;
            if a == b {
                checked(self.allow_self_loops)?
            } else if !self.allow_cycles {
                outgoing[a].push(b);
                indegree[b] += 1;
            }
        }
        if !self.allow_cycles {
            let mut ready: Vec<usize> = indegree
                .iter()
                .enumerate()
                .filter_map(|(i, &n)| (n == 0).then_some(i))
                .collect();
            let mut seen = 0;
            while let Some(k) = ready.pop() {
                seen += 1;
                for &j in &outgoing[k] {
                    indegree[j] -= 1;
                    if indegree[j] == 0 {
                        ready.push(j)
                    }
                }
            }
            checked(seen == self.nodes.len())?;
        }
        subset(&self.selected_nodes, |k| nodes.contains_key(k))?;
        subset(&self.selected_edges, |k| edges.contains(k))?;
        Ok(())
    }
    pub(super) fn patch(&mut self, s: &mut Map<String, Value>) -> Result<(), Code> {
        take(s, "label", &mut self.label)?;
        let n = take(s, "nodes", &mut self.nodes)?;
        let e = take(s, "edges", &mut self.edges)?;
        let sn = take(s, "selected_nodes", &mut self.selected_nodes)?;
        let se = take(s, "selected_edges", &mut self.selected_edges)?;
        if n && !sn {
            let exists: HashSet<_> = self.nodes.iter().map(|n| n.key.as_str()).collect();
            self.selected_nodes.retain(|k| exists.contains(k.as_str()))
        }
        if e && !se {
            let exists: HashSet<_> = self.edges.iter().map(|e| e.key.as_str()).collect();
            self.selected_edges.retain(|k| exists.contains(k.as_str()))
        }
        take(s, "read_only", &mut self.read_only)?;
        take(s, "allow_cycles", &mut self.allow_cycles)?;
        take(s, "allow_self_loops", &mut self.allow_self_loops)?;
        take(s, "allow_parallel_edges", &mut self.allow_parallel_edges)?;
        Ok(())
    }
    pub(super) fn gesture(&mut self, v: Input) -> Result<Value, Code> {
        match v {
            Input::GraphSelect { nodes, edges } => {
                let ns: HashSet<_> = self.nodes.iter().map(|n| n.key.as_str()).collect();
                let es: HashSet<_> = self.edges.iter().map(|e| e.key.as_str()).collect();
                subset(&nodes, |k| ns.contains(k)).map_err(|_| STALE)?;
                subset(&edges, |k| es.contains(k)).map_err(|_| STALE)?;
                self.selected_nodes = nodes;
                self.selected_edges = edges;
                Ok(
                    json!({"action":"select","selected_nodes":self.selected_nodes,"selected_edges":self.selected_edges}),
                )
            }
            _ if self.read_only => Err(STALE),
            Input::GraphMove { moves } => {
                bounded(moves.len())?;
                let p: HashMap<_, _> = self
                    .nodes
                    .iter()
                    .enumerate()
                    .map(|(i, n)| (n.key.clone(), i))
                    .collect();
                let mut seen = HashSet::new();
                for m in &moves {
                    if !m.x.is_finite()
                        || !m.y.is_finite()
                        || !p.contains_key(&m.key)
                        || !seen.insert(m.key.as_str())
                    {
                        return Err(STALE);
                    }
                }
                let ns = Arc::make_mut(&mut self.nodes);
                for m in &moves {
                    let n = &mut ns[p[&m.key]];
                    n.x = m.x;
                    n.y = m.y
                }
                Ok(json!({"action":"move","moves":moves}))
            }
            Input::GraphConnect { edge } => {
                let result = json!({"action":"connect","edge":edge});
                Arc::make_mut(&mut self.edges).push(edge);
                self.validate().map_err(|_| STALE)?;
                Ok(result)
            }
            Input::GraphDelete { nodes, edges } => {
                let ns: HashSet<_> = self.nodes.iter().map(|n| n.key.as_str()).collect();
                let es: HashSet<_> = self.edges.iter().map(|e| e.key.as_str()).collect();
                let rn = subset(&nodes, |k| ns.contains(k)).map_err(|_| STALE)?;
                let re = subset(&edges, |k| es.contains(k)).map_err(|_| STALE)?;
                let removed: Vec<_> = self
                    .edges
                    .iter()
                    .filter(|e| {
                        re.contains(e.key.as_str())
                            || rn.contains(e.from_node.as_str())
                            || rn.contains(e.to_node.as_str())
                    })
                    .map(|e| e.key.clone())
                    .collect();
                let r: HashSet<_> = removed.iter().map(String::as_str).collect();
                if !rn.is_empty() {
                    Arc::make_mut(&mut self.nodes).retain(|n| !rn.contains(n.key.as_str()));
                    self.selected_nodes.retain(|k| !rn.contains(k.as_str()))
                }
                if !r.is_empty() {
                    Arc::make_mut(&mut self.edges).retain(|e| !r.contains(e.key.as_str()));
                    self.selected_edges.retain(|k| !r.contains(k.as_str()))
                }
                Ok(json!({"action":"delete","node_keys":nodes,"edge_keys":removed}))
            }
            _ => Err(crate::UNKNOWN_CONTROL),
        }
    }
}
