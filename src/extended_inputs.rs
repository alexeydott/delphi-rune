// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Typed, validated snapshots and patches for Delphi-authored input controls.
use crate::{Code, UiNode, INVALID_SCHEMA, OUT_OF_RANGE, UNKNOWN_CONTROL};
use rune_kit_core::DateValue;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashSet;

#[derive(Clone, Debug, Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct Choice {
    pub key: String,
    pub label: String,
    #[serde(default = "yes")]
    pub enabled: bool,
}
/// Complete owner patch. Parsing the original JSON into this type catches repeated
/// top-level fields and repeated option fields before Value can collapse them.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ComboOwnerSnapshot {
    options: Vec<Choice>,
    selected: Value,
}

fn yes() -> bool {
    true
}

#[derive(Clone, Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Input {
    Slider {
        min: f32,
        max: f32,
        step: f32,
        value: f32,
    },
    Range {
        min: f32,
        max: f32,
        step: f32,
        low: f32,
        high: f32,
    },
    Switch {
        checked: bool,
    },
    Radio {
        options: Vec<Choice>,
        selected: Option<String>,
    },
    Combo {
        options: Vec<Choice>,
        selected: Option<String>,
    },
    Number {
        #[serde(default)]
        integer: bool,
        min: f64,
        max: f64,
        step: f64,
        value: f64,
    },
    Date {
        value: Option<String>,
    },
    Color {
        value: String,
    },
}
fn domain(min: f64, max: f64, step: f64) -> bool {
    [min, max, step, max - min].iter().all(|n| n.is_finite()) && min < max && step >= 0.0
}
fn rgb(s: &str) -> bool {
    s.len() == 7 && s.starts_with('#') && s.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
}
fn date(s: &str) -> bool {
    s.len() == 10 && s.parse::<DateValue>().is_ok_and(|v| v.to_string() == s)
}
impl Input {
    /// Configure editable and headless fields identically; never round into a disallowed boundary.
    pub(crate) fn configure_number_field(
        field: rune_kit_core::NumberField,
        integer: bool,
        min: f64,
        max: f64,
    ) -> rune_kit_core::NumberField {
        if integer {
            field
                .integer()
                .preserve_invalid_draft(true)
                .range(min.ceil()..=max.floor())
        } else {
            field.range(min..=max)
        }
    }
    pub(crate) fn validate(&self) -> Result<(), Code> {
        let ok = match self {
            Self::Slider {
                min,
                max,
                step,
                value,
            } => {
                domain((*min).into(), (*max).into(), (*step).into())
                    && (max - min).is_finite()
                    && (*min..=*max).contains(value)
            }
            Self::Range {
                min,
                max,
                step,
                low,
                high,
            } => {
                domain((*min).into(), (*max).into(), (*step).into())
                    && (max - min).is_finite()
                    && (*min..=*high).contains(low)
                    && high <= max
            }
            Self::Switch { .. } => true,
            Self::Radio { options, selected } | Self::Combo { options, selected } => {
                let mut keys = HashSet::new();
                options.len() <= 4096
                    && options.iter().all(|o| {
                        !o.key.trim().is_empty()
                            && o.key.len() <= 512
                            && !o.key.contains('\0')
                            && o.label.len() <= 4096
                            && !o.label.contains('\0')
                            && keys.insert(o.key.as_str())
                    })
                    && selected.as_ref().is_none_or(|s| keys.contains(s.as_str()))
            }
            Self::Number {
                min,
                max,
                step,
                value,
                integer,
            } => {
                domain(*min, *max, *step)
                    && *step > 0.0
                    && (*min..=*max).contains(value)
                    && (!integer || (value.fract() == 0.0 && step.fract() == 0.0))
            }
            Self::Date { value } => value.as_deref().is_none_or(date),
            Self::Color { value } => rgb(value),
        };
        if ok {
            Ok(())
        } else {
            Err(INVALID_SCHEMA)
        }
    }
    pub(crate) fn patch(&mut self, data: &Value, interactive: bool) -> Result<(), Code> {
        let obj = data.as_object().ok_or(INVALID_SCHEMA)?;
        if obj.len()
            != (if matches!(self, Self::Range { .. }) {
                2
            } else {
                1
            })
        {
            return Err(INVALID_SCHEMA);
        }
        let num = |key: &str| obj.get(key).and_then(Value::as_f64).ok_or(INVALID_SCHEMA);
        match self {
            Self::Slider {
                min, max, value, ..
            } => {
                let v = num("value")?;
                if !(f64::from(*min)..=f64::from(*max)).contains(&v) {
                    return Err(OUT_OF_RANGE);
                }
                *value = v as f32;
            }
            Self::Range {
                min,
                max,
                low,
                high,
                ..
            } => {
                let (l, h) = (num("low")?, num("high")?);
                if !(f64::from(*min)..=h).contains(&l) || h > f64::from(*max) {
                    return Err(OUT_OF_RANGE);
                }
                *low = l as f32;
                *high = h as f32;
            }
            Self::Switch { checked } => {
                *checked = obj
                    .get("checked")
                    .and_then(Value::as_bool)
                    .ok_or(INVALID_SCHEMA)?
            }
            Self::Number {
                min,
                max,
                value,
                integer,
                ..
            } => {
                let v = num("value")?;
                if !(*min..=*max).contains(&v) || (*integer && v.fract() != 0.0) {
                    return Err(OUT_OF_RANGE);
                }
                *value = v;
            }
            Self::Color { value } => {
                let s = obj
                    .get("value")
                    .and_then(Value::as_str)
                    .filter(|s| rgb(s))
                    .ok_or(INVALID_SCHEMA)?;
                *value = s.to_ascii_lowercase();
            }
            Self::Date { value } => {
                let v = obj.get("value").ok_or(INVALID_SCHEMA)?;
                *value = if v.is_null() {
                    None
                } else {
                    Some(
                        v.as_str()
                            .filter(|s| date(s))
                            .ok_or(INVALID_SCHEMA)?
                            .to_owned(),
                    )
                }
            }
            Self::Radio { options, selected } | Self::Combo { options, selected } => {
                let v = obj.get("selected").ok_or(INVALID_SCHEMA)?;
                if v.is_null() {
                    *selected = None;
                } else {
                    let s = v.as_str().ok_or(INVALID_SCHEMA)?;
                    let o = options.iter().find(|o| o.key == s).ok_or(OUT_OF_RANGE)?;
                    if interactive && !o.enabled {
                        return Err(UNKNOWN_CONTROL);
                    }
                    *selected = Some(s.to_owned())
                }
            }
        }
        Ok(())
    }
    pub(crate) fn value(&self) -> Value {
        match self {
            Self::Slider { value, .. } => json!({"value":value}),
            Self::Number { value, .. } => json!({"value":value}),
            Self::Range { low, high, .. } => json!({"low":low,"high":high}),
            Self::Switch { checked } => json!({"checked":checked}),
            Self::Radio { selected, .. } | Self::Combo { selected, .. } => {
                json!({"selected":selected})
            }
            Self::Color { value } => json!({"value":value.to_ascii_lowercase()}),
            Self::Date { value } => json!({"value":value}),
        }
    }
}
impl UiNode {
    pub(crate) fn patch_input(&mut self, patch: &Value, local: bool) -> Result<Value, Code> {
        let input = self.input.as_mut().ok_or(UNKNOWN_CONTROL)?;
        if local && self.read_only && matches!(input, Input::Number { .. } | Input::Date { .. }) {
            return Err(UNKNOWN_CONTROL);
        }
        // A full dynamic ComboBox snapshot is an owner-only transaction. Validate
        // the candidate before touching either options or selection/token.
        if patch.get("options").is_some() {
            if local {
                return Err(INVALID_SCHEMA);
            }
            let Input::Combo { options, selected } = input else {
                return Err(INVALID_SCHEMA);
            };
            let full: ComboOwnerSnapshot = serde_json::from_value(patch.clone()).map_err(|_| INVALID_SCHEMA)?;
            let new_selected = match full.selected {
                Value::Null => None,
                Value::String(key) => Some(key),
                _ => return Err(INVALID_SCHEMA),
            };
            let candidate = Input::Combo {
                options: full.options,
                selected: new_selected,
            };
            candidate.validate()?;
            let Input::Combo { options: new_options, selected: new_selected } = candidate else {
                unreachable!()
            };
            if *options != new_options || *selected != new_selected {
                *options = new_options;
                *selected = new_selected;
                self.input_token = self.input_token.wrapping_add(1);
            }
            return Ok(input.value());
        }
        input.patch(patch, local)?;
        // An explicit patch wins even when the committed value is unchanged: it cancels
        // stale gestures and replaces unfinished number/date drafts without an event.
        if !local {
            self.input_token = self.input_token.wrapping_add(1);
        }
        Ok(input.value())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validated_patches_are_atomic_and_typed() {
        let mut i = Input::Range {
            min: 0.,
            max: 100.,
            step: 0.1,
            low: 12.,
            high: 44.,
        };
        assert_eq!(
            i.patch(&json!({"low":55,"high":40}), true),
            Err(OUT_OF_RANGE)
        );
        assert_eq!(i.value(), json!({"low":12.0,"high":44.0}));
        assert_eq!(
            i.patch(&json!({"low":10,"value":11}), false),
            Err(INVALID_SCHEMA)
        );
        assert!(i.patch(&json!({"low":11,"high":16}), false).is_ok());
        let mut d = Input::Date { value: None };
        assert!(d.patch(&json!({"value":"2024-02-29"}), true).is_ok());
        assert!(d.patch(&json!({"value":"2026-02-29"}), true).is_err());
        let mut c = Input::Color {
            value: "#000000".into(),
        };
        assert!(c.patch(&json!({"value":"#12zz00"}), true).is_err());
        let mut choice = Input::Combo {
            options: vec![Choice {
                key: "1".into(),
                label: "same".into(),
                enabled: false,
            }],
            selected: None,
        };
        assert_eq!(
            choice.patch(&json!({"selected":"1"}), true),
            Err(UNKNOWN_CONTROL)
        );
        assert!(choice.patch(&json!({"selected":"1"}), false).is_ok());
    }
}

#[cfg(test)]
mod integer_draft_tests {
    use super::Input;
    use rune::{col, el, Cx, El, Env, Key, KeyEvent, Mods, Runtime};
    use rune_kit_core::{Kit, NumberField, NumberFieldState};

    #[test]
    fn in_range_signed_fractional_drafts_do_not_reach_the_application_on_enter_or_blur() {
        struct App {
            field: NumberFieldState,
            commits: Vec<f64>,
        }
        fn view(s: &App, _: &mut Cx<App>) -> El {
            let field = Input::configure_number_field(NumberField::new(&s.field), true, -9.0, 9.0);
            col()
                .child(
                    field
                        .allow_empty(false)
                        .controlled_value(Some(1.0))
                        .on_edit(|s: &mut App| &mut s.field)
                        .on_commit(|s: &mut App, v| {
                            if let Some(v) = v {
                                s.commits.push(v)
                            }
                        })
                        .build(&Kit::neutral(true))
                        .key("n"),
                )
                .child(el().key("next").focusable(true).size(20.0, 20.0))
        }
        // Both half-ties are in range. A bounds check alone must not pass this test.
        for spelling in ["2.5", "-2.5"] {
            let mut r = Runtime::new(
                App {
                    field: NumberFieldState::new(Some(1.0)),
                    commits: vec![],
                },
                view,
                (260.0, 120.0),
                Env::new(true, 1.0),
            );
            r.frame(0.0);
            r.update(|_, tx| tx.focus_in("n", "input", false));
            r.frame(0.0);
            r.update(|s, _| s.field.edit_mut().replace_text(""));
            r.frame(0.0);
            for c in spelling.chars() {
                r.key(KeyEvent {
                    key: Key::Text(c.to_string()),
                    mods: Mods::default(),
                });
            }
            r.key(KeyEvent {
                key: Key::Enter,
                mods: Mods::default(),
            });
            r.frame(1.0 / 60.0);
            assert!(r.state.field.is_invalid());
            assert_eq!(r.state.field.text(), spelling);
            r.update(|_, tx| tx.focus("next", true));
            r.frame(1.0 / 60.0);
            assert_eq!(r.state.field.text(), spelling);
            assert!(r.state.commits.is_empty());
            r.update(|_, tx| tx.focus_in("n", "input", false));
            r.frame(0.0);
            r.key(KeyEvent {
                key: Key::Escape,
                mods: Mods::default(),
            });
            r.frame(1.0 / 60.0);
            // Escape reverts to Rune’s local valid prefix, not to a newly committed Delphi value.
            assert_eq!(r.state.field.text(), spelling.trim_end_matches(".5"));
            assert!(!r.state.field.is_invalid());
            r.update(|_, tx| tx.focus("next", true));
            r.frame(1.0 / 60.0);
            assert!(r.state.commits.is_empty());
        }
    }
}
