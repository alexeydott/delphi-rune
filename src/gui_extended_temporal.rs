// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Time fields are real segmented Rune Kit editors. A range is a two-pick
//! Gregorian calendar, not two locale-dependent strings or an OS timestamp.
use super::{Target, WindowState};
use crate::controls::{Gesture, Spec};
use rune::{El, Key, Tx};
use rune_kit_core::{
    Button, DateOrder, DatePicker, DatePickerState, DateRange, DateTimeField, DateTimeFieldState,
    DateTimeValue, DateValue, HourCycle, Popover, TimeField, TimeFieldState, TimeValue, Weekday,
};

enum Model {
    Range(DatePickerState),
    Time(TimeFieldState),
    DateTime(DateTimeFieldState),
}
pub(super) struct Entry {
    rev: u64,
    state: Model,
    suppress_step_commit: bool,
    invalid_before_native: bool,
}
pub(super) struct Scratch {
    range: DatePickerState,
    time: TimeFieldState,
    dt: DateTimeFieldState,
}
impl Default for Scratch {
    fn default() -> Self {
        Self {
            range: DatePickerState::new_range(None),
            time: TimeFieldState::default(),
            dt: DateTimeFieldState::default(),
        }
    }
}
fn parse<T: std::str::FromStr>(s: &Option<String>) -> Option<T> {
    s.as_deref().and_then(|v| v.parse().ok())
}
impl Entry {
    fn seeded(s: &Spec, rev: u64) -> Option<Self> {
        let state = match s {
            Spec::DateRange {
                start,
                end,
                min,
                max,
                ..
            } => {
                let r = parse::<DateValue>(start)
                    .zip(parse::<DateValue>(end))
                    .map(|(a, b)| DateRange::new(a, b));
                let st = if let Some(range) = r {
                    DatePickerState::new_range(Some(range))
                } else {
                    // Rune's unselected default has a fixed focus date. Start on
                    // an actually selectable day, without making it a selection.
                    let mut focus = DatePickerState::new_range(None).focused();
                    if let Some(min) = parse::<DateValue>(min) {
                        focus = focus.max(min);
                    }
                    if let Some(max) = parse::<DateValue>(max) {
                        focus = focus.min(max);
                    }
                    DatePickerState::with_range_focus(None, focus)
                };
                Model::Range(st)
            }
            Spec::Time { value, .. } => Model::Time(TimeFieldState::new(parse(value))),
            Spec::DateTime { value, .. } => Model::DateTime(DateTimeFieldState::new(parse(value))),
            _ => return None,
        };
        Some(Self {
            rev,
            state,
            suppress_step_commit: false,
            invalid_before_native: false,
        })
    }
    pub(super) fn seed_if_needed(spec: &Spec, rev: u64, prior: Option<&Entry>) -> Option<Self> {
        if prior.is_some_and(|p| p.rev == rev) {
            None
        } else {
            Self::seeded(spec, rev)
        }
    }
}
fn restore(s: &mut WindowState, t: &Target) {
    if !t.valid(s) {
        return;
    }
    let fresh = super::active(&s.snapshot.tree, &t.name)
        .and_then(|n| n.widget.as_ref())
        .and_then(|w| Entry::seeded(&w.spec, w.revision));
    if let Some(fresh) = fresh {
        s.advanced.times.insert(t.name.clone(), fresh);
    }
}
macro_rules! lens {
    ($fn:ident,$ty:ty,$variant:ident,$fallback:ident,$invalid:expr) => {
        fn $fn<'a>(s: &'a mut WindowState, t: &Target) -> &'a mut $ty {
            let yes = t.valid(s);
            if yes {
                if let Some(Entry {
                    rev,
                    state: Model::$variant(value),
                    invalid_before_native,
                    ..
                }) = s.advanced.times.get_mut(&t.name)
                {
                    if *rev == t.rev {
                        *invalid_before_native = ($invalid)(value);
                        return value;
                    }
                }
            }
            &mut s.advanced.scratch.$fallback
        }
    };
}
lens!(time, TimeFieldState, Time, time, TimeFieldState::is_invalid);
lens!(
    datetime,
    DateTimeFieldState,
    DateTime,
    dt,
    DateTimeFieldState::is_invalid
);
lens!(
    range,
    DatePickerState,
    Range,
    range,
    |_: &DatePickerState| false
);
fn key_policy(s: &mut WindowState, t: &Target, ev: &rune::KeyEvent) -> bool {
    if !t.valid(s) {
        return false;
    }
    if ev.key == Key::Delete && (ev.mods.ctrl || ev.mods.cmd) && !ev.mods.alt {
        if t.send(s, Gesture::Value { value: None }) {
            restore(s, t);
        }
        return true;
    }
    match &ev.key {
        Key::Escape => {
            restore(s, t);
            true
        }
        Key::Up | Key::Down | Key::PageUp | Key::PageDown | Key::Home | Key::End => {
            // The pinned Kit calls on_commit for EVERY spin/step, including Home
            // and End. These are valid editable drafts until explicit commit or blur.
            if let Some(e) = s.advanced.times.get_mut(&t.name) {
                e.suppress_step_commit = true;
            }
            false
        }
        _ => false,
    }
}
fn end_popup(s: &mut WindowState, t: &Target, tx: &mut Tx) {
    if s.advanced.range_popup.as_deref() == Some(&t.name) && t.valid(s) {
        s.advanced.range_popup = None;
        restore(s, t);
        tx.focus(format!("{}-range-trigger", t.key()), true);
    }
}
fn time_has_slots(x: &TimeFieldState) -> bool {
    x.hour().is_some() || x.minute().is_some() || x.second().is_some()
}
fn committed(s: &mut WindowState, t: &Target, v: Option<String>) {
    if !t.valid(s) {
        return;
    }
    if let Some(e) = s.advanced.times.get_mut(&t.name) {
        if std::mem::take(&mut e.suppress_step_commit) {
            return;
        }
        // Kit clears its invalid flag and may clamp before notifying us. Sample
        // the real prior draft in the binding to reject invalid explicit commits.
        if e.invalid_before_native {
            restore(s, t);
            return;
        }
    }
    // An incomplete draft is not an explicit clear. The editor exposes that
    // distinction even though its on_commit callback uses Option for both.
    let complete = s
        .advanced
        .times
        .get(&t.name)
        .is_some_and(|entry| match &entry.state {
            Model::Time(x) => !x.is_invalid() && (v.is_some() || !time_has_slots(x)),
            Model::DateTime(x) => {
                !x.is_invalid()
                    && (v.is_some()
                        || (x.year().is_none()
                            && x.month().is_none()
                            && x.day().is_none()
                            && !time_has_slots(x.time_state())))
            }
            _ => false,
        });
    if !complete || !t.send(s, Gesture::Value { value: v }) {
        restore(s, t);
    }
}
pub(super) fn field(
    s: &WindowState,
    spec: &Spec,
    t: Target,
    frame: El,
    (w, h): (f32, f32),
    en: bool,
    layers: &mut Vec<El>,
) -> El {
    // Disabled widgets paint their actual owner value without bindable stale editor state.
    let temp;
    let entry = if let Some(e) = s.advanced.times.get(&t.name) {
        e
    } else {
        temp = Entry::seeded(spec, t.rev);
        let Some(ref e) = temp else { return frame };
        e
    };
    let key = format!("{}-temporal", t.key());
    let k = s.theme.kit();
    let edit = t.clone();
    let commit = t.clone();
    let esc = t.clone();
    let view = match (spec, &entry.state) {
        (
            Spec::Time {
                label, min, max, ..
            },
            Model::Time(x),
        ) => {
            let mut field = TimeField::new(x)
                .key(key)
                .label(label.as_str())
                .hour_cycle(HourCycle::H24)
                .width(Some(w.max(1.)))
                .show_seconds(true)
                .allow_empty(true)
                .disabled(!en)
                .on_edit(move |s: &mut WindowState| time(s, &edit))
                .on_commit(move |s: &mut WindowState, v| {
                    committed(s, &commit, v.map(|v| v.to_string()))
                })
                .on_key(move |s: &mut WindowState, e, _| key_policy(s, &esc, e));
            if let Some(a) = parse::<TimeValue>(min) {
                field = field.min(a);
            }
            if let Some(b) = parse::<TimeValue>(max) {
                field = field.max(b);
            }
            field.build(k)
        }
        (
            Spec::DateTime {
                label, min, max, ..
            },
            Model::DateTime(x),
        ) => {
            let mut field = DateTimeField::new(x)
                .key(key)
                .label(label.as_str())
                .date_order(DateOrder::Ymd)
                .hour_cycle(HourCycle::H24)
                .width(Some(w.max(1.)))
                .show_seconds(true)
                .allow_empty(true)
                .disabled(!en)
                .on_edit(move |s: &mut WindowState| datetime(s, &edit))
                .on_commit(move |s: &mut WindowState, v| {
                    committed(s, &commit, v.map(|v| v.to_string()))
                })
                .on_key(move |s: &mut WindowState, e, _| key_policy(s, &esc, e));
            if let Some(a) = parse::<DateTimeValue>(min) {
                field = field.min(a);
            }
            if let Some(b) = parse::<DateTimeValue>(max) {
                field = field.max(b);
            }
            field.build_with_picker(k, layers)
        }
        (
            Spec::DateRange {
                label,
                start,
                end,
                min,
                max,
                ..
            },
            Model::Range(x),
        ) => {
            let inline = w >= 278. && h >= 332.;
            let trig_key = format!("{}-range-trigger", t.key());
            let summary = match (start, end) {
                (Some(a), Some(b)) => format!("{a} – {b}"),
                _ => label.clone(),
            };
            let show = s.advanced.range_popup.as_deref() == Some(&t.name) && en && t.valid(s);
            let pick = t.clone();
            let xclose = t.clone();
            let mut cal = DatePicker::new(x)
                .key(&key)
                .label(label.as_str())
                .first_day_of_week(Weekday::Monday)
                .disabled(!en)
                .on_edit(move |s: &mut WindowState| range(s, &edit))
                .on_select_range_tx(move |s: &mut WindowState, r, tx| {
                    let valid = pick.send(
                        s,
                        Gesture::Range {
                            start: Some(r.start.to_string()),
                            end: Some(r.end.to_string()),
                        },
                    );
                    if valid && !inline {
                        s.advanced.range_popup = None;
                        tx.focus(format!("{}-range-trigger", pick.key()), true);
                    }
                })
                .on_escape(move |s: &mut WindowState, tx| end_popup(s, &xclose, tx));
            if let Some(a) = parse::<DateValue>(min) {
                cal = cal.min(a);
            }
            if let Some(b) = parse::<DateValue>(max) {
                cal = cal.max(b);
            }
            let clear = t.clone();
            let clear_button = Button::new("Clear range")
                .disabled(!en || (start.is_none() && x.range_anchor().is_none()))
                .on_press(move |s: &mut WindowState, tx: &mut Tx| {
                    if clear.send(
                        s,
                        Gesture::Range {
                            start: None,
                            end: None,
                        },
                    ) {
                        // Clearing an uncommitted first pick can be an owner no-op.
                        // Restore the local calendar even when its revision did not move.
                        restore(s, &clear);
                        if !inline {
                            s.advanced.range_popup = None;
                            tx.focus(format!("{}-range-trigger", clear.key()), true);
                        }
                    }
                })
                .build(k)
                .key(format!("{key}-clear"))
                .press_on_return();
            let calendar = rune::col().w_full().child(cal.build(k)).child(clear_button);
            if inline {
                calendar
            } else {
                if show {
                    let close = t.clone();
                    Popover::new(format!("{key}-popup"))
                        .anchor_key(&trig_key)
                        .focus_return_key(&trig_key)
                        .open(true)
                        .title(label.as_str())
                        .width(302.)
                        .child(calendar)
                        .on_close(move |s: &mut WindowState| {
                            if close.valid(s) {
                                s.advanced.range_popup = None;
                                restore(s, &close);
                            }
                        })
                        .build_overlay(k, layers);
                }
                let op = t.clone();
                Button::new(&summary)
                    .disabled(!en)
                    .on_press(move |s: &mut WindowState, _: &mut Tx| {
                        if !op.valid(s) {
                            return;
                        }
                        if s.advanced.range_popup.as_deref() == Some(&op.name) {
                            s.advanced.range_popup = None;
                            restore(s, &op);
                        } else {
                            s.advanced.range_popup = Some(op.name.clone());
                        }
                    })
                    .build(k)
                    .key(trig_key)
                    .has_popup(rune::HasPopup::Dialog)
                    .expanded(show)
                    .press_on_return()
            }
        }
        _ => return frame,
    };
    frame.child(view)
}
