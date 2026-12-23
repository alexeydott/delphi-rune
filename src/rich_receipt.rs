// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Delphi/FPC cap includes the snapshot document and trailing NUL. Validate the
//! candidate before publishing, not only the latest (possibly small) delta.
use crate::{controls::Spec, Code, MAX_INPUT_BYTES, OUT_OF_RANGE};
use serde::Serialize;
use std::io::{self, Write};
fn txt(s: &str) -> usize {
    3usize.saturating_add(6usize.saturating_mul(s.len()))
}
fn opt(s: &Option<String>) -> usize {
    s.as_deref().map_or(4, txt)
}
fn gross(spec: &Spec) -> usize {
    // All lengths are already checked at this point. The estimates overcount
    // JSON escaping and delimiters. Common small inputs need no serialization.
    match spec {
        Spec::Media(m) => {
            1024 + txt(&m.label)
                + opt(&m.error)
                + m.source.as_ref().map_or(0, |s| s.data_base64.len() + 64)
        }
        Spec::Markdown(m) => 256 + txt(&m.label) + txt(&m.source),
        Spec::CodeEditor(m) => 512 + txt(&m.label) + txt(&m.text) + txt(&m.language),
        Spec::Chart(c) => {
            512 + txt(&c.label)
                + opt(&c.selected_key)
                + c.categories
                    .iter()
                    .map(|x| 32 + txt(&x.key) + txt(&x.label))
                    .sum::<usize>()
                + c.series
                    .iter()
                    .map(|x| 72 + txt(&x.key) + txt(&x.label) + opt(&x.color) + 64 * x.values.len())
                    .sum::<usize>()
        }
        Spec::NodeGraph(g) => {
            512 + txt(&g.label)
                + g.nodes
                    .iter()
                    .map(|n| {
                        192 + txt(&n.key)
                            + txt(&n.label)
                            + n.inputs
                                .iter()
                                .chain(&n.outputs)
                                .map(|p| 48 + txt(&p.key) + txt(&p.label) + opt(&p.data_type))
                                .sum::<usize>()
                    })
                    .sum::<usize>()
                + g.edges
                    .iter()
                    .map(|e| {
                        96 + txt(&e.key)
                            + txt(&e.from_node)
                            + txt(&e.from_port)
                            + txt(&e.to_node)
                            + txt(&e.to_port)
                    })
                    .sum::<usize>()
                + g.selected_nodes
                    .iter()
                    .chain(&g.selected_edges)
                    .map(|s| txt(s))
                    .sum::<usize>()
        }
        _ => 0,
    }
}
pub(crate) fn fits(name: &str, generation: u64, revision: u64, spec: &Spec) -> Result<(), Code> {
    if !super::is_rich(spec)
        || gross(spec).saturating_add(txt(name)).saturating_add(160) <= MAX_INPUT_BYTES
    {
        return Ok(());
    }
    #[derive(Serialize)]
    struct Snapshot<'a> {
        version: u8,
        id: &'a str,
        generation: u64,
        revision: u64,
        widget: &'a Spec,
    }
    struct Count(usize);
    impl Write for Count {
        fn write(&mut self, b: &[u8]) -> io::Result<usize> {
            self.0 = self
                .0
                .checked_sub(b.len())
                .ok_or_else(|| io::Error::other("control receipt exceeds ABI buffer"))?;
            Ok(b.len())
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }
    serde_json::to_writer(
        Count(MAX_INPUT_BYTES - 1),
        &Snapshot {
            version: 1,
            id: name,
            generation,
            revision,
            widget: spec,
        },
    )
    .map_err(|_| OUT_OF_RANGE)
}
