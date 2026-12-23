// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! A bounded projection shared by paint, hit testing and keyboard traversal.
//! It indexes stable authored entries. Only mounted rows create Rune elements.
use super::*;
use std::collections::HashMap;

#[derive(Clone)]
pub(super) struct Cell {
    pub choice: Choice,
    pub label: String,
    pub index: Option<usize>,
    pub enabled: bool,
    pub row: usize,
    pub col: usize,
}
pub(super) struct Row {
    pub heading: Option<String>,
    pub cells: Vec<usize>,
}
pub(super) struct Plan {
    pub rows: Vec<Row>,
    pub cells: Vec<Cell>,
    pub columns: usize,
    pub width: f32,
    pub height: f32,
    pub viewport: f32,
}
impl Plan {
    pub fn new(c: &Control, window: (f32, f32), requested: Option<(f32, f32)>) -> Self {
        let v = c.collection.as_ref().expect("collection invariant");
        let undo = c.kind == Kind::UndoList;
        let gallery = c.kind == Kind::Gallery;
        let available = (window.0 - 38.).max(1.);
        let cap = requested.map_or(available.min(272.), |v| v.0.clamp(1., available));
        let nominal = if undo {
            cap
        } else {
            (v.item_width as f32).clamp(if gallery { 44. } else { 22. }, 160.)
        };
        let row = if undo {
            26.
        } else {
            (v.item_height as f32).clamp(if gallery { 38. } else { 22. }, 96.)
        };
        let cols = if undo {
            1
        } else {
            (if v.columns == 0 {
                if gallery {
                    4
                } else {
                    8
                }
            } else {
                v.columns as usize
            })
            .min(((cap - 17.) / nominal).floor().max(1.) as usize)
            .max(1)
        };
        let width = if requested.is_some() {
            cap
        } else if undo {
            cap.min(236.)
        } else {
            (cols as f32 * nominal + 17.).min(cap).max(cap.min(92.))
        };
        let ah = (window.1 - 88.).max(1.);
        let viewport = requested.map_or(ah.min(222.), |v| v.1.clamp(1., ah));
        let mut plan = Self {
            rows: Vec::new(),
            cells: Vec::new(),
            columns: cols,
            width,
            height: row,
            viewport,
        };
        let mut section: Option<&str> = None;
        let names: HashMap<&str, &str> = v
            .groups
            .iter()
            .map(|g| (g.id.as_str(), g.label.as_str()))
            .collect();
        let mut allowed = true;
        if let Some(s) = v.automatic_label.as_deref().filter(|_| v.automatic_top) {
            plan.special(Choice::Automatic, s);
        }
        for (index, i) in v.entries.iter().enumerate() {
            // The complete newest-first prefix is significant, including hidden rows.
            if undo && (!i.visible || !i.enabled) {
                allowed = false;
            }
            if !i.visible {
                continue;
            }
            let key = i.group_id.as_deref();
            let changed = section != key;
            let heading = if changed {
                key.and_then(|k| names.get(k).copied()).map(str::to_owned)
            } else {
                None
            };
            section = key;
            let full = plan.rows.last().is_none_or(|r| {
                r.cells.len() >= cols
                    || r.cells
                        .first()
                        .is_some_and(|&j| plan.cells[j].index.is_none())
            });
            if changed || full {
                plan.rows.push(Row {
                    heading,
                    cells: vec![],
                });
            }
            plan.push(
                Choice::Item(i.id.clone()),
                i.label.clone(),
                Some(index),
                allowed && i.enabled,
            );
        }
        if let Some(s) = v.automatic_label.as_deref().filter(|_| !v.automatic_top) {
            plan.special(Choice::Automatic, s);
        }
        if let Some(s) = v.none_label.as_deref() {
            plan.special(Choice::NoColor, s);
        }
        if let Some(s) = v.other_label.as_deref() {
            plan.special(Choice::Other, s);
        }
        plan
    }
    fn special(&mut self, choice: Choice, label: &str) {
        self.rows.push(Row {
            heading: None,
            cells: vec![],
        });
        self.push(choice, label.to_owned(), None, true);
    }
    fn push(&mut self, choice: Choice, label: String, index: Option<usize>, enabled: bool) {
        let row = self.rows.len() - 1;
        let col = self.rows[row].cells.len();
        self.rows[row].cells.push(self.cells.len());
        self.cells.push(Cell {
            choice,
            label,
            index,
            enabled,
            row,
            col,
        });
    }
    pub fn content_height(&self) -> f32 {
        self.height * self.rows.len() as f32
            + 17. * self.rows.iter().filter(|r| r.heading.is_some()).count() as f32
    }
    pub fn initial(&self, c: &Control) -> Option<usize> {
        let v = c.collection.as_ref()?;
        self.cells
            .iter()
            .position(|cell| {
                cell.enabled
                    && match &cell.choice {
                        Choice::Item(id) => v.selected_id.as_ref() == Some(id),
                        Choice::Automatic => v.automatic,
                        Choice::NoColor => v.no_color,
                        _ => false,
                    }
            })
            .or_else(|| self.cells.iter().position(|v| v.enabled))
    }
    pub fn travel(&self, at: usize, key: &Key) -> Option<usize> {
        let cell = self.cells.get(at)?;
        match key {
            Key::Home => self.cells.iter().position(|v| v.enabled),
            Key::End => self.cells.iter().rposition(|v| v.enabled),
            Key::Left => self.cells[..at].iter().rposition(|v| v.enabled),
            Key::Right => (at + 1..self.cells.len()).find(|&n| self.cells[n].enabled),
            Key::Up | Key::Down | Key::PageUp | Key::PageDown => {
                let up = matches!(key, Key::Up | Key::PageUp);
                let mut n = cell.row;
                let pages = if matches!(key, Key::PageUp | Key::PageDown) {
                    (self.viewport / self.height).floor().max(1.) as usize
                } else {
                    1
                };
                let mut pick = None;
                for _ in 0..pages {
                    loop {
                        let Some(next) = (if up {
                            n.checked_sub(1)
                        } else {
                            (n + 1 < self.rows.len()).then_some(n + 1)
                        }) else {
                            return pick;
                        };
                        n = next;
                        if let Some(&j) = self.rows[n]
                            .cells
                            .iter()
                            .filter(|&&id| self.cells[id].enabled)
                            .min_by_key(|&&id| self.cells[id].col.abs_diff(cell.col))
                        {
                            pick = Some(j);
                            break;
                        }
                    }
                }
                pick
            }
            _ => None,
        }
    }
}
