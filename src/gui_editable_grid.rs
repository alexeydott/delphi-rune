// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! An opt-in grid uses the stock Rune inline editor, not a separate Delphi dialog.
//! Keep the rich Table header (including column-resize callbacks/keyboard handles)
//! and place it above the editable body in ONE horizontal scrolling coordinate space.
use super::{apply_at, GridView, WindowState};
use crate::{
    data_nav::{Action, CellWrite, Spec},
    UiNode,
};
use rune::{col, el, El, Key};
use rune_kit_core::{CellCoord, EditableGrid, EditableGridStyle, GridColumn, GridCommitKind};
use std::{borrow::Cow, cell::RefCell, rc::Rc, sync::Arc};

pub(super) fn reconcile(t: &mut GridView, next: &Spec) {
    // The pinned widget addresses cells by visible coordinates. A programmatic sort,
    // data replacement, or external edit must not rebind a draft to another source cell.
    if let Some(at) = t.editor.editing_cell() {
        if !crate::data_nav::same_draft_cell(&t.source, next, at.row, at.col) {
            t.editor.cancel_edit(false, None);
        }
    }
    let at = t.editor.active_cell();
    if let Some(row) = next.rows.iter().position(|r| r.key == next.active) {
        if at.is_none_or(|a| a.row != row)
            && (next.active != t.source.active
                || at.is_some_and(|a| {
                    t.source.rows.get(a.row).map(|r| &r.key) != next.rows.get(a.row).map(|r| &r.key)
                }))
        {
            t.editor
                .select_cell(CellCoord::new(row, at.map_or(0, |a| a.col)));
        }
    }
}

pub(super) fn restore_owner(t: &mut GridView, next: &Spec) {
    let active = t.editor.active_cell();
    // Preserve the local column cursor by key, not by the old ordinal.
    let col = active
        .and_then(|c| t.source.columns.get(c.col))
        .and_then(|c| next.columns.iter().position(|v| v.key == c.key))
        .unwrap_or(0);
    let desired = next
        .rows
        .iter()
        .position(|r| r.key == next.active)
        .filter(|_| !next.columns.is_empty())
        .map(|row| CellCoord::new(row, col));
    if next.owner_version != t.source.owner_version || next.owner_scope != t.source.owner_scope {
        // An old inline draft or range drag must not bind to a new revision.
        // Runtime viewport/cell container key remains unchanged.
        let key = t.editor.grid_key().to_owned();
        t.editor = rune_kit_core::GridEditState::new().key(key);
    } else if let Some(at) = t.editor.editing_cell() {
        if Some(at) != desired || !crate::data_nav::same_draft_cell(&t.source, next, at.row, at.col)
        {
            t.editor.cancel_edit(false, None);
        }
    }
    match desired {
        Some(at) if t.editor.active_cell() != Some(at) => t.editor.select_cell(at),
        None => t.editor.table_mut().clear_cell_selection(),
        _ => (),
    }
}

pub(super) fn control(
    s: &WindowState,
    n: &UiNode,
    (viewport_w, viewport_h): (f32, f32),
    header: El,
    spec: Arc<Spec>,
) -> El {
    let name = &n.name;
    let stamp = s.snapshot.stamp;
    let owner_version = spec.owner_version;
    let get = name.clone();
    let get_mut = name.clone();
    let rows = spec.clone();
    let keys = spec.clone();
    let texts = spec.clone();
    let events = spec.clone();
    let pick = spec.clone();
    let edit = name.clone();
    let select = name.clone();
    let view = s.nav.tables.get(name);
    let version = view.map_or(0, |v| v.revision);
    let mut grid = EditableGrid::new(
        move |s: &WindowState| {
            s.nav
                .tables
                .get(&get)
                .map(|t| &t.editor)
                .unwrap_or(&s.nav.dead_grid)
        },
        move |s: &mut WindowState| {
            s.nav
                .tables
                .get_mut(&get_mut)
                .map(|t| &mut t.editor)
                .unwrap_or(&mut s.nav.dead_grid)
        },
        move |_| rows.rows.len(),
        move |_, i| Cow::Owned(keys.rows.get(i).map_or("", |r| r.key.as_str()).to_string()),
    )
    .name(&spec.title)
    .show_header(false)
    .zebra(true)
    .version(version);
    let mut width = 0.0;
    for c in &spec.columns {
        let w = view
            .and_then(|v| v.model.column_width(&c.key))
            .unwrap_or(c.width);
        width += w;
        grid = grid.column(
            GridColumn::new(&c.key, &c.label)
                .width(w)
                .min(28.)
                .max(4096.)
                .editable(c.editable),
        );
    }
    // The pinned widget calls the same Edit hook for keystrokes, blur and cell switches.
    // Grant a single edit only for the exact non-IME draft seen by keydown capture.
    // The token is local to this rendered tree, never shared across tabs or grids.
    let explicit_edit = Rc::new(RefCell::new(None::<(CellCoord, String)>));
    let grant = Rc::clone(&explicit_edit);
    let watch = name.clone();
    let body = grid
        .cell_text(move |_, i, col| {
            let Some(c) = texts.columns.iter().position(|c| c.key == col) else {
                return String::new();
            };
            texts
                .rows
                .get(i)
                .and_then(|r| r.cells.get(c))
                .cloned()
                .unwrap_or_default()
        })
        .validate(|_, _, _, v| {
            (!crate::data_nav::cell_value(v))
                .then(|| "Use one line, up to 4096 UTF-8 bytes.".to_owned())
        })
        .on_select(move |s, at, _| {
            if let Some(row) = pick.rows.get(at.row) {
                // Changing columns within the same selected row is local
                // keyboard/cell focus, not an owner navigation command.
                if owner_version.is_some() && row.key == pick.active
                    && s.nav.tables.get(&select).is_some_and(|t| {
                        t.source.owner_version == owner_version && t.source.active == row.key
                    })
                {
                    return;
                }
                apply_at(
                    s,
                    stamp,
                    &select,
                    owner_version,
                    Action::Select {
                        key: row.key.clone(),
                    },
                );
            }
        })
        .on_commit_batch(move |s, changes, kind, _| {
            if changes.is_empty() || changes.len() > 4096 || kind == GridCommitKind::Clear {
                return;
            }
            let granted = explicit_edit.take();
            if kind == GridCommitKind::Edit
                && !matches!((changes.as_slice(), granted), ([e], Some((at, value))) if at == e.coord && value == e.value)
            {
                return;
            }
            let edits = changes
                .into_iter()
                .map(|e| {
                    Some(CellWrite {
                        row: events.rows.get(e.coord.row)?.key.clone(),
                        column: events.columns.get(e.coord.col)?.key.clone(),
                        previous: e.previous,
                        value: e.value,
                    })
                })
                .collect::<Option<Vec<_>>>();
            if let Some(edits) = edits {
                apply_at(s, stamp, &edit, owner_version, Action::EditCells { edits });
            }
        })
        .build(s, s.theme.kit());
    let hh = EditableGridStyle::from_kit(s.theme.kit())
        .header_height
        .min(viewport_h);
    let stack = col()
        .w(width.max(viewport_w))
        .h_full()
        .child(header.h(hh).clip_rounded(0.0))
        .child(body.grow(1.).min_h(0.));
    // Both rows and header translate together; vertical scrolling belongs to the native body.
    el().w_full()
        .h_full()
        .scroll_x()
        .child(stack)
        .on_key_preview(move |s: &mut WindowState, ev, _| {
            let permit = s.nav.tables.get(&watch).and_then(|view| {
                let draft = view.editor.editor();
                let plain = !ev.mods.cmd && !ev.mods.ctrl && !ev.mods.alt && !ev.mods.logo;
                (matches!(ev.key, Key::Enter | Key::Tab)
                    && plain
                    && !draft.is_composing()
                    && crate::data_nav::cell_value(&draft.text))
                .then(|| {
                    view.editor
                        .editing_cell()
                        .map(|at| (at, draft.text.clone()))
                })
                .flatten()
            });
            grant.replace(permit);
            false // let the native widget validate, commit and navigate as usual
        })
}
