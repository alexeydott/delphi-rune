// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Retained document and chart adapters. The owner snapshot is the committed state;
//! display hints and an unsubmitted native editor live only in this window.
use super::{advanced, geometry::Placed, view::node_key, WindowState};
use crate::controls::{Gesture, Spec};
use crate::host::ViewStamp;
use crate::rich_controls::{Input, MarkdownSpec};
use crate::UiNode;
use rune::{El, Tx};
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::sync::Arc;

#[path = "gui_document_chart.rs"]
mod chart;
#[path = "gui_document_editor.rs"]
mod editor;
#[cfg(test)]
#[path = "gui_document_tests.rs"]
mod tests;

pub(super) fn supports(spec: &Spec) -> bool {
    matches!(
        spec,
        Spec::Chart(_) | Spec::CodeEditor(_) | Spec::Markdown(_)
    )
}

struct Seen<T> {
    rev: u64,
    scope: u64,
    seen: bool,
    data: T,
}

pub(super) struct Local {
    pub(super) visible: bool,
    editors: RefCell<BTreeMap<String, Seen<editor::Slot>>>,
    charts: BTreeMap<String, Seen<chart::Cursor>>,
}

impl Local {
    pub(super) fn visibility(&mut self, shown: bool) -> bool {
        let changed = self.visible != shown;
        self.visible = shown;
        changed && !self.editors.borrow().is_empty()
    }
}

impl Default for Local {
    fn default() -> Self {
        Self {
            visible: true,
            editors: RefCell::new(BTreeMap::new()),
            charts: BTreeMap::new(),
        }
    }
}

#[derive(Clone)]
struct Address {
    stamp: ViewStamp,
    name: Arc<str>,
    rev: u64,
    scope: u64,
    spec: Arc<Spec>,
}

impl Address {
    fn current(&self, s: &WindowState) -> bool {
        advanced::current(s, self.stamp, &self.name, self.rev)
    }
    fn matches<T>(&self, slot: &Seen<T>) -> bool {
        slot.rev == self.rev && slot.scope == self.scope
    }
    /// Flush unrelated ordinary text fields before an action. A synchronous
    /// Delphi callback may invalidate the original mount; never rebase its action.
    fn submit(&self, s: &mut WindowState, input: Input) -> Option<u64> {
        if !self.current(s) {
            return None;
        }
        s.flush_edits();
        if !self.current(s) {
            return None;
        }
        let rc = s
            .client
            .control_gesture(self.stamp, &self.name, self.rev, Gesture::Rich(input));
        s.refresh();
        rc.ok()
    }
    fn key(&self) -> String {
        node_key(self.stamp, &self.name)
    }
}

// No traversal or markup parsing in unrelated scenes. Only already materialised
// local state is checked, once per changed model and never from the idle poll.
pub(super) fn sync(s: &mut WindowState, reset: bool) {
    let local = &mut s.documents;
    let editors = local.editors.get_mut();
    let charts = &mut local.charts;
    if reset {
        editors.clear();
        charts.clear();
        return;
    }
    if editors.is_empty() && charts.is_empty() {
        return;
    }
    for v in editors.values_mut() {
        v.seen = false
    }
    for v in charts.values_mut() {
        v.seen = false
    }
    fn visit(
        n: &UiNode,
        e: &mut BTreeMap<String, Seen<editor::Slot>>,
        c: &mut BTreeMap<String, Seen<chart::Cursor>>,
    ) {
        if !n.visible || !n.enabled {
            return;
        }
        if let Some(w) = &n.widget {
            if let Some(slot) = e.get_mut(&n.name) {
                slot.seen = w.reachable && slot.rev == w.revision && slot.scope == w.scope
            }
            if let Some(slot) = c.get_mut(&n.name) {
                slot.seen = w.reachable && slot.rev == w.revision && slot.scope == w.scope
            }
        }
        for i in n.interactive_indices() {
            visit(&n.children[i], e, c)
        }
    }
    visit(&s.snapshot.tree, editors, charts);
    editors.retain(|_, v| v.seen);
    charts.retain(|_, v| v.seen);
}

pub(super) fn control(s: &WindowState, p: Placed<'_>, frame: El, enabled: bool) -> El {
    let n = p.model;
    let Some(w) = n.widget.as_ref() else {
        return frame;
    };
    let a = Address {
        stamp: s.snapshot.stamp,
        name: Arc::from(n.name.as_str()),
        rev: w.revision,
        scope: w.scope,
        spec: w.spec.clone(),
    };
    let dim = p.rect.size();
    let child = match a.spec.as_ref() {
        Spec::Chart(chart) => chart::build(s, &a, chart, dim, enabled),
        Spec::CodeEditor(editor) => editor::build(s, &a, editor, dim, enabled),
        Spec::Markdown(md) => markdown(s, &a, md, dim, enabled),
        _ => return frame,
    };
    let out = frame.clip_rounded(0.).child(child);
    if enabled {
        out
    } else {
        out.disabled(true).inert()
    }
}

fn markdown(s: &WindowState, a: &Address, md: &MarkdownSpec, (w, h): (f32, f32), en: bool) -> El {
    use crate::rich_controls::allowed_markdown_link;
    use rune_kit_core::markdown::MissingImage;
    use rune_kit_core::Markdown;
    // Do not install an image resolver, code-link finder, HTML renderer or a
    // platform Open/Copy link context menu. Even real links are owner events.
    let mut doc = Markdown::from_shared(md.source.clone())
        .key(format!("{}-markdown", a.key()))
        .html_as_text(false)
        .link_menu(false)
        .link_targets(allowed_markdown_link)
        .missing_image(MissingImage::AltText);
    if en {
        let lease = a.clone();
        doc = doc
            .on_link_key((a.key(), a.stamp.control_scope, a.scope, a.rev))
            .on_link_tx(move |state: &mut WindowState, href: &str, _: &mut Tx| {
                if allowed_markdown_link(href) {
                    lease.submit(
                        state,
                        Input::MarkdownLink {
                            href: href.to_owned(),
                        },
                    );
                }
            });
    }
    let viewport = rune::el()
        .key(format!("{}-document-scroll", a.key()))
        .role("document")
        .label(&md.label)
        .size(w, h)
        .scroll(rune::ScrollSpec::default())
        .child(doc.build(s.theme.kit()).w_full());
    super::view::scroll_chrome(viewport, Some("y"), s.theme.kit(), en)
}
