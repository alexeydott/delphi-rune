// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native Rune Kit data controls. The kit owns focus/drag state, not the application model.
use super::{
    geometry::{split_sizes, Placed, Rect},
    view, WindowState,
};
use crate::data_nav::{owner::Version, Action, Spec};
use crate::{host::ViewStamp, UiNode};
use rune::{el, El};
use rune_kit_core::shell::{SplitAxis, SplitPane, TabItem, TabOrientation, TabStrip};
use rune_kit_core::{Cell, Collapsible, SortDir, Table, TableColumn, TableState, Tree, TreeModel};
use std::borrow::Cow;
#[path = "gui_editable_grid.rs"]
mod editable_grid;
#[path="gui_owner_cell.rs"]
pub(super) mod owner_cell;
#[path = "gui_owner_tree.rs"]
mod owner_tree;
use rune_kit_core::GridEditState;
use std::collections::{BTreeMap, HashSet};
use std::sync::Arc;

struct TreeView {
    source: Arc<Spec>,
    model: TreeModel<String>,
}
struct GridView {
    source: Arc<Spec>,
    model: TableState,
    editor: GridEditState,
    revision: u64,
}
impl GridView {
    // Reassert authored state even when a callback was rejected or ignored
    // and the host consequently has no new snapshot to refresh.
    fn restore_owner(&mut self, next: &Spec) {
        for old in &self.source.columns {
            if !next.columns.iter().any(|c| c.key == old.key) {
                self.model.reset_column_width(&old.key);
            }
        }
        for col in &next.columns {
            self.model.set_column_width(&col.key, col.width);
        }
        if next.sort.is_empty() {
            self.model.clear_sort();
        } else {
            self.model.set_sort(
                &next.sort,
                if next.descending {
                    SortDir::Descending
                } else {
                    SortDir::Ascending
                },
            );
        }
        if next.active.is_empty() {
            self.model.reset_selection();
        } else if self.model.selected_len() != 1
            || self.model.cursor() != Some(next.active.as_str())
            || !self.model.is_selected(&next.active)
        {
            self.model.select(&next.active);
        }
        editable_grid::restore_owner(self, next);
    }
}

pub(super) struct Cache {
    trees: BTreeMap<String, TreeView>,
    owner_trees: BTreeMap<String, owner_tree::TreeView>,
    tables: BTreeMap<String, GridView>,
    dead_tree: TreeModel<String>,
    dead_table: TableState,
    dead_grid: GridEditState,
}
impl Default for Cache {
    fn default() -> Self {
        Self {
            trees: BTreeMap::new(),
            owner_trees: BTreeMap::new(),
            tables: BTreeMap::new(),
            dead_tree: TreeModel::new(),
            dead_table: TableState::new(),
            dead_grid: GridEditState::new(),
        }
    }
}
impl Cache {
    pub(super) fn sync(&mut self, root: &UiNode, stamp: ViewStamp, reset: bool) {
        if reset {
            self.trees.clear();
            self.owner_trees.clear();
            self.tables.clear();
        }
        self.visit(root, stamp, true);
    }
    fn visit(&mut self, n: &UiNode, stamp: ViewStamp, ancestor_active: bool) {
        let active = ancestor_active && n.visible && n.enabled;
        if let Some(data) = &n.data_nav {
            let s = &data.0;
            match &*n.kind {
                "tree" if s.owner_tree.is_some() => {
                    self.trees.remove(&n.name);
                    owner_tree::sync(&mut self.owner_trees, &n.name, stamp, s);
                    return;
                }
                "tree" => {
                    let t = self.trees.entry(n.name.clone()).or_insert_with(|| {
                        let mut model = TreeModel::new().key(view::node_key(stamp, &n.name));
                        let parents: HashSet<&str> =
                            s.entries.iter().map(|e| e.parent.as_str()).collect();
                        for e in &s.entries {
                            let p = (!e.parent.is_empty()).then_some(e.parent.as_str());
                            if parents.contains(e.key.as_str()) {
                                model.insert_branch(p, e.key.clone(), e.label.clone());
                            } else {
                                model.insert(p, e.key.clone(), e.label.clone());
                            }
                        }
                        for e in &s.entries {
                            if !e.enabled {
                                model.set_disabled(&e.key, true);
                            }
                            if e.expanded {
                                model.set_expanded(&e.key, true)
                            }
                        }
                        if !s.active.is_empty() {
                            model.select(&s.active)
                        }
                        TreeView {
                            model,
                            source: s.clone(),
                        }
                    });
                    if !Arc::ptr_eq(&t.source, s) {
                        for e in &s.entries {
                            if t.model.is_expanded(&e.key) != e.expanded {
                                t.model.set_expanded(&e.key, e.expanded)
                            }
                        }
                        if !s.active.is_empty() && !t.model.selected().any(|id| id == s.active) {
                            t.model.select(&s.active)
                        }
                        t.source = s.clone();
                    }
                }
                "table" => {
                    let t = self.tables.entry(n.name.clone()).or_insert_with(|| {
                        let mut model = TableState::new().key(view::node_key(stamp, &n.name));
                        for c in &s.columns {
                            model.set_column_width(&c.key, c.width)
                        }
                        if !s.sort.is_empty() {
                            model.set_sort(
                                &s.sort,
                                if s.descending {
                                    SortDir::Descending
                                } else {
                                    SortDir::Ascending
                                },
                            )
                        }
                        if !s.active.is_empty() {
                            model.select(&s.active)
                        }
                        let mut editor =
                            GridEditState::new().key(view::node_key(stamp, &n.name) + "-cells");
                        if let Some(i) = s.rows.iter().position(|r| r.key == s.active) {
                            editor.select_cell(rune_kit_core::CellCoord::new(i, 0));
                        }
                        GridView {
                            editor,
                            revision: 0,
                            model,
                            source: s.clone(),
                        }
                    });
                    if !active && t.editor.is_editing() {
                        t.editor.cancel_edit(false, None);
                    }
                    if !Arc::ptr_eq(&t.source, s) {
                        t.revision = t.revision.wrapping_add(1);
                        if s.owner_version.is_some() {
                            // A fresh source version invalidates pending resize/reorder gestures
                            // and cell drags. Reuse the same widget key for focus/viewport identity.
                            if t.source.owner_version != s.owner_version
                                || t.source.owner_scope != s.owner_scope
                            {
                                t.model = TableState::new().key(view::node_key(stamp, &n.name));
                            }
                            t.restore_owner(s);
                            t.source = s.clone();
                            return; // a validated table is a leaf
                        }
                        editable_grid::reconcile(t, s);
                        for (a, b) in t.source.columns.iter().zip(&s.columns) {
                            if a.width != b.width {
                                t.model.set_column_width(&b.key, b.width)
                            }
                        }
                        if !s.sort.is_empty() {
                            t.model.set_sort(
                                &s.sort,
                                if s.descending {
                                    SortDir::Descending
                                } else {
                                    SortDir::Ascending
                                },
                            )
                        }
                        if !s.active.is_empty() && !t.model.selected().any(|id| id == s.active) {
                            t.model.select(&s.active)
                        }
                        t.source = s.clone();
                    }
                }
                _ => (),
            }
        }
        let mounted = n.interactive_range();
        for (i, c) in n.children.iter().enumerate() {
            self.visit(
                c,
                stamp,
                active && mounted.contains(&i) && n.permits_child(i, true),
            )
        }
    }
}
fn apply(s: &mut WindowState, stamp: ViewStamp, id: &str, a: Action) {
    apply_at(s, stamp, id, None, a);
}
fn apply_at(s: &mut WindowState, stamp: ViewStamp, id: &str, version: Option<Version>, a: Action) {
    s.flush_edits();
    if s.shutdown.get().is_none() {
        if version.is_some() {
            let _ = s.client.data_nav_at(stamp, id, version, a);
        } else {
            let _ = s.client.data_nav(stamp, id, a);
        }
        s.refresh();
        // Kit state moves before on_select/on_sort/resize_end. Without this
        // reconciliation a veto would falsely appear accepted until a later
        // host update. Never echo another event from this state restoration.
        if let Some(grid) = s.nav.tables.get_mut(id) {
            if grid.source.owner_version.is_some() {
                let source = grid.source.clone();
                grid.restore_owner(&source);
            }
        }
    }
}
type ChildView = fn(&WindowState, Placed<'_>, bool, &mut Vec<El>) -> Option<El>;

fn pane(
    s: &WindowState,
    node: Placed<'_>,
    size: (f32, f32),
    enabled: bool,
    layers: &mut Vec<El>,
    child_view: ChildView,
) -> El {
    let child = if node.is_projected() {
        child_view(s, node, enabled, layers)
    } else {
        // Fixed-size preview uses its own authored layout, never the window cache.
        let mut basis = node.model.clone();
        basis.fmx_layout = s.snapshot.tree.fmx_layout;
        (basis.w, basis.h) = node.rect.size();
        basis.project_layout(size.0.max(0.01), size.1.max(0.01));
        basis.x = 0.0;
        basis.y = 0.0;
        child_view(
            s,
            Placed::with_bounds(&basis, Rect::from(&basis)),
            enabled,
            layers,
        )
    };
    el().w_full()
        .h_full()
        .clip_rounded(0.0)
        .child(child.unwrap_or_else(el))
}
pub(super) fn control(
    s: &WindowState,
    placed: Placed<'_>,
    frame: El,
    enabled: bool,
    layers: &mut Vec<El>,
    child_view: ChildView,
) -> El {
    let n = placed.model;
    let rect = placed.rect;
    let Some(spec) = n.data_nav.as_ref().map(|v| &v.0) else {
        return frame;
    };
    // An explicit, finite read-only owner-grid preview keeps its local
    // header corner/summary when every column is hidden. The actual wire
    // empty_view has no physical rows/cells; never synthesize their authority.
    // All legacy empty views and other controls retain their original branch.
    let local_chrome_recovery=n.kind=="table"&&spec.owner_cell.is_some()&&
        (spec.owner_header.is_some()||spec.owner_cell_presentation.as_ref().is_some_and(|p|p.grid_chrome_preview().is_some()));
    if spec.empty_view&&!local_chrome_recovery{
        return frame;
    }
    let kit = s.theme.kit();
    let stamp = s.snapshot.stamp;
    let name = &n.name;
    let key = view::node_key(stamp, name);
    let get = name.clone();
    let get_mut = name.clone();
    let select = name.clone();
    let result = match &*n.kind {
        "tabs" => {
            let header = TabStrip::<WindowState>::new(key, TabOrientation::Horizontal)
                .tabs(spec.entries.iter().map(|e| {
                    let tab = TabItem::new(e.key.as_str(), e.label.as_str()).closable(false);
                    if e.enabled {
                        tab
                    } else {
                        tab.decorate(|el, _| el.inert().disabled(true).opacity(0.5))
                    }
                }))
                .active((!spec.active.is_empty()).then_some(spec.active.as_str()))
                .viewport_width(Some(rect.w.max(0.0)))
                .gap(3.0)
                .on_select(move |s, id, _| {
                    apply(s, stamp, &select, Action::Select { key: id.into() })
                })
                .build(kit);
            if let Some(h) = &spec.tab_header {
                use crate::data_nav::TabPosition;
                let height = h.height.min(rect.h);
                let mut container = el().w_full().h_full().clip_rounded(0.0);
                if let Some(i) = n.presented_range().next() {
                    let page = placed.child(i);
                    if page.rect.w > 0.0 && page.rect.h > 0.0 {
                        let page_allowed = !n.interactive_range().is_empty();
                        if let Some(page_view) =
                            child_view(s, page, enabled && page_allowed, layers)
                        {
                            let page_frame = el()
                                .absolute(page.rect.x, page.rect.y)
                                .size(page.rect.w, page.rect.h)
                                .clip_rounded(0.0)
                                .child(page_view.absolute(0.0, 0.0));
                            // A disabled header is not a disabled ancestor in the authored tree.
                            // Dim its presented page once, without disabling the other headers.
                            container = container.child(if enabled && !page_allowed {
                                page_frame.inert().disabled(true).opacity(0.55)
                            } else {
                                page_frame
                            });
                        }
                    }
                }
                if !matches!(h.position, TabPosition::None) && height > 0.0 {
                    let y = if matches!(h.position, TabPosition::Bottom) {
                        rect.h - height
                    } else {
                        0.0
                    };
                    container = container.child(
                        el().absolute(0.0, y)
                            .size(rect.w, height)
                            .clip_rounded(0.0)
                            .child(header.w_full().h_full()),
                    );
                }
                container
            } else {
                header
            }
        }
        "tree" if spec.owner_tree.is_some() => owner_tree::draw(s, name, spec, stamp),
        "tree" => {
            let expand = name.clone();
            Tree::new(
                move |s: &WindowState| {
                    s.nav
                        .trees
                        .get(&get)
                        .map(|t| &t.model)
                        .unwrap_or(&s.nav.dead_tree)
                },
                move |s: &mut WindowState| {
                    s.nav
                        .trees
                        .get_mut(&get_mut)
                        .map(|t| &mut t.model)
                        .unwrap_or(&mut s.nav.dead_tree)
                },
                |v: &String| v.as_str(),
            )
            .name(&spec.title)
            .scroll_bar(true)
            .on_select(move |s, id, _| apply(s, stamp, &select, Action::Select { key: id.into() }))
            .on_toggle(move |s, id, open, _| {
                apply(
                    s,
                    stamp,
                    &expand,
                    Action::Expand {
                        key: id.into(),
                        open,
                    },
                )
            })
            .build(s, kit)
        }
        "table" if spec.owner_cell.is_some()=>owner_cell::control(s,n,rect.size(),spec.clone()),
        "table" => {
            let version = spec.owner_version;
            let editable = spec.columns.iter().any(|c| c.editable);
            let len = name.clone();
            let key_at = name.clone();
            let cells = name.clone();
            let sort = name.clone();
            let widths = name.clone();
            let mut table = Table::new(
                move |s: &WindowState| {
                    s.nav
                        .tables
                        .get(&get)
                        .map(|t| &t.model)
                        .unwrap_or(&s.nav.dead_table)
                },
                move |s: &mut WindowState| {
                    s.nav
                        .tables
                        .get_mut(&get_mut)
                        .map(|t| &mut t.model)
                        .unwrap_or(&mut s.nav.dead_table)
                },
                move |s: &WindowState| {
                    if editable {
                        0
                    } else {
                        s.nav.tables.get(&len).map_or(0, |t| t.source.rows.len())
                    }
                },
                move |s: &WindowState, i| {
                    Cow::Borrowed(
                        s.nav
                            .tables
                            .get(&key_at)
                            .and_then(|t| t.source.rows.get(i))
                            .map_or("", |r| r.key.as_str()),
                    )
                },
            )
            .name(if editable {
                format!("{}: column headers", spec.title)
            } else {
                spec.title.clone()
            })
            .keyboard_resize(true)
            .scroll_wide(!editable)
            .scroll_bar(!editable)
            .zebra(true);
            for c in &spec.columns {
                table = table.column(
                    TableColumn::new(&c.key, &c.label)
                        .width(c.width)
                        .min(28.0)
                        .max(4096.0)
                        .sortable(),
                )
            }
            let standard = table
                .cell(move |s, i, col| {
                    Cell::text(
                        s.nav
                            .tables
                            .get(&cells)
                            .and_then(|t| {
                                let at = t.source.columns.iter().position(|c| c.key == col)?;
                                t.source.rows.get(i)?.cells.get(at)
                            })
                            .map_or("", String::as_str),
                    )
                })
                .on_select(move |s, id, _| {
                    apply_at(
                        s,
                        stamp,
                        &select,
                        version,
                        Action::Select { key: id.into() },
                    )
                })
                .on_sort(move |s, id, dir, _| {
                    apply_at(
                        s,
                        stamp,
                        &sort,
                        version,
                        Action::Sort {
                            key: id.into(),
                            descending: dir == SortDir::Descending,
                        },
                    )
                })
                .on_column_resize_end(move |s, cols, _| {
                    if !cols.is_empty() {
                        apply_at(
                            s,
                            stamp,
                            &widths,
                            version,
                            Action::Columns {
                                widths: cols.iter().map(|(k, w)| (k.to_string(), *w)).collect(),
                            },
                        )
                    }
                })
                .build(s, kit);
            if editable {
                editable_grid::control(s, n, rect.size(), standard, spec.clone())
            } else {
                standard
            }
        }
        "split" => {
            if n.children.len() != 2 {
                return frame;
            }
            let axis = if spec.vertical {
                SplitAxis::Vertical
            } else {
                SplitAxis::Horizontal
            };
            let [first_size, second_size] = split_sizes(rect.size(), spec.vertical, spec.ratio);
            SplitPane::new(
                axis,
                spec.ratio,
                pane(s, placed.child(0), first_size, enabled, layers, child_view),
                pane(s, placed.child(1), second_size, enabled, layers, child_view),
            )
            .key(key)
            .divider_width(8.0)
            .min_sizes(0.0, 0.0)
            .label(&spec.title)
            .tab_stop(true)
            .on_change(move |s: &mut WindowState, ratio| {
                apply(s, stamp, &select, Action::Split { ratio })
            })
            .build(kit)
        }
        "disclosure" => {
            let open = spec.open;
            let mut body = el().w_full().h((rect.h - 32.0).max(0.0)).clip_rounded(0.0);
            if n.presents_children() {
                for child in placed.children() {
                    if let Some(c) = child_view(s, child, enabled, layers) {
                        body = body.child(c);
                    }
                }
            }
            Collapsible::new(&spec.title, open)
                .key(key)
                .arrow_start()
                .arrow_always()
                .child(body)
                .on_toggle(move |s: &mut WindowState| {
                    apply(s, stamp, &select, Action::Disclosure { open: !open })
                })
                .build(kit)
        }
        _ => return frame,
    };
    let view = result.w_full().h_full();
    frame.clip_rounded(0.0).child(if enabled {
        view
    } else {
        // The enclosing authored frame already applies the disabled subtree opacity.
        view.inert().disabled(true)
    })
}

#[cfg(test)]
#[path = "gui_owner_table_tests.rs"]
mod owner_tests;
