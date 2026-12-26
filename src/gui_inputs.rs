// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Native input elements; field-local editing and popup state never escape the UI thread.
use super::{ViewStamp, WindowState};
use crate::{extended_inputs::Input, UiNode};
use rune::El;
use rune_kit_core::{
    ColorInputState, ColorPicker, Combobox, ComboboxOption, ComboboxState, DateField,
    DateFieldState, Hsv, NumberField, NumberFieldState, RadioGroup, RadioItem, RangeHandle,
    RangeSlider, Slider, Switch, TextArea,
};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub(super) struct Inputs {
    tokens: BTreeMap<String, u64>,
    dates: BTreeMap<String, DateFieldState>,
    numbers: BTreeMap<String, NumberFieldState>,
    combos: BTreeMap<String, ComboboxState>,
    colors: BTreeMap<String, Hsv>,
    color_inputs: BTreeMap<String, ColorInputState>,
}
impl Default for Inputs {
    fn default() -> Self {
        Self {
            tokens: BTreeMap::new(),
            dates: BTreeMap::new(),
            numbers: BTreeMap::new(),
            combos: BTreeMap::new(),
            colors: BTreeMap::new(),
            color_inputs: BTreeMap::new(),
        }
    }
}
impl Inputs {
    pub(super) fn sync(&mut self, n: &UiNode, active: bool) {
        let active = active && n.visible && n.enabled;
        if let Some(i) = &n.input {
            // A hidden choice/calendar must not reopen an old popup when the page is shown again.
            let old = self.tokens.insert(n.name.clone(), n.input_token);
            let fresh = old != Some(n.input_token);
            match i {
                Input::Date { value } if fresh || !active => {
                    self.dates.insert(
                        n.name.clone(),
                        DateFieldState::new(value.as_ref().and_then(|d| d.parse().ok())),
                    );
                }
                Input::Number { value, .. } if fresh => {
                    self.numbers
                        .insert(n.name.clone(), NumberFieldState::new(Some(*value)));
                }
                Input::Combo { .. } if fresh || !active => {
                    self.combos.insert(n.name.clone(), ComboboxState::default());
                }
                Input::Color { value } if fresh => {
                    if let Some(h) = Hsv::from_hex(value) {
                        let mut input = ColorInputState::new(h);
                        if let Some(prior) = self.color_inputs.get(&n.name) {
                            input.set_format(prior.format());
                        }
                        self.color_inputs.insert(n.name.clone(), input);
                        self.colors.insert(n.name.clone(), h);
                    }
                }
                _ => {}
            }
        }
        let mounted = n.interactive_range();
        for (i, c) in n.children.iter().enumerate() {
            self.sync(c, active && mounted.contains(&i) && n.permits_child(i,true));
        }
    }
}
#[derive(Clone)]
struct Target {
    name: String,
    stamp: ViewStamp,
    token: u64,
}
impl Target {
    fn change(&self, s: &mut WindowState, data: Value) -> bool {
        // Programmatic patches/reloads from a previous callback win over old view gestures.
        s.flush_edits();
        // The host commits local input before emitting a notification. A host
        // without a callback still accepted the gesture.
        let accepted = matches!(
            s.client.input_change(self.stamp, &self.name, self.token, data),
            Ok(()) | Err(crate::NO_CALLBACK)
        );
        s.refresh();
        accepted
    }

    fn change_color(&self, s: &mut WindowState, hsv: Hsv) {
        if self.change(s, json!({"value":hsv.hex()}))
            && s.inputs.tokens.get(&self.name) == Some(&self.token)
        {
            s.inputs.colors.insert(self.name.clone(), hsv);
        }
    }
}
pub(super) fn memo(
    s: &WindowState,
    n: &UiNode,
    (layout_w, layout_h): (f32, f32),
    enabled: bool,
) -> El {
    let Some(f) = s.fields.get(&n.name) else {
        return rune::el();
    };
    let name = n.name.clone();
    let mut input = TextArea::new(&f.editor)
        .label(n.input_label.clone().unwrap_or_else(|| n.name.clone()))
        .width(Some(layout_w.max(1.0)))
        .rows(((layout_h / 18.).round() as usize).clamp(2, 128))
        .max_height(layout_h.max(1.))
        .scroll_bar(true)
        .return_inserts_newline(true)
        .read_only(!enabled || n.read_only)
        .disabled(!enabled)
        .on_edit_opt(move |s: &mut WindowState| s.fields.get_mut(&name).map(|w| &mut w.editor));
    if n.max_length > 0 {
        input = input.input_budget(rune::InputBudget::utf16_user(n.max_length as usize));
    }
    input.build(s.theme.kit())
}
pub(super) fn build(
    s: &WindowState,
    n: &UiNode,
    (layout_w, layout_h): (f32, f32),
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    let k = s.theme.kit();
    let key = super::view::node_key(s.snapshot.stamp, &n.name) + "-input";
    let name = n.name.clone();
    let label = n
        .input_label
        .clone()
        .filter(|x| !x.is_empty())
        .unwrap_or_else(|| name.clone());
    let target = Target {
        name: name.clone(),
        stamp: s.snapshot.stamp,
        token: n.input_token,
    };
    let width = layout_w.max(1.);
    match &n.input {
        Some(Input::Slider {
            min,
            max,
            step,
            value,
        }) => Slider::new(key, *value)
            .range(*min..=*max)
            .step(*step)
            .width(width)
            .label(label)
            .hide_label()
            .disabled(!enabled)
            .on_change(move |s: &mut WindowState, v, _| {
                target.change(s, json!({"value":v}));
            })
            .build(k),
        Some(Input::Range {
            min,
            max,
            step,
            low,
            high,
        }) => {
            let (lo, hi) = (*low, *high);
            RangeSlider::new(key, lo, hi)
                .range(*min..=*max)
                .step(*step)
                .width(width)
                .label(label)
                .hide_label()
                .disabled(!enabled)
                .on_change(move |s: &mut WindowState, h, v, _| {
                    let data = match h {
                        RangeHandle::Low => json!({"low":v,"high":hi}),
                        RangeHandle::High => json!({"low":lo,"high":v}),
                    };
                    target.change(s, data);
                })
                .build(k)
        }
        Some(Input::Switch { checked }) => {
            let next = !*checked;
            Switch::new(*checked)
                .key(key)
                .label(label)
                .hide_label()
                .standard()
                .disabled(!enabled)
                .on_toggle(move |s: &mut WindowState| {
                    target.change(s, json!({"checked":next}));
                })
                .build(k)
        }
        Some(Input::Radio { options, selected }) => {
            let mut r = RadioGroup::new()
                .key(key.clone())
                .label(label)
                .hide_label()
                .horizontal()
                .gap(12.)
                .disabled(!enabled);
            for (ix, o) in options.iter().enumerate() {
                let id = o.key.clone();
                let t = target.clone();
                r = r.item(
                    RadioItem::new(o.label.clone(), selected.as_ref() == Some(&o.key))
                        .key(format!("{key}-{ix}"))
                        .disabled(!o.enabled || !enabled)
                        .on_select(move |s: &mut WindowState| {
                            t.change(s, json!({"selected":id}));
                        }),
                );
            }
            r.build(k)
        }
        Some(Input::Combo { options, selected }) => {
            let Some(v) = s.inputs.combos.get(&name) else {
                return rune::el();
            };
            let opts: Vec<_> = options
                .iter()
                .map(|o| ComboboxOption::new(o.key.clone(), o.label.clone()).disabled(!o.enabled))
                .collect();
            let mut combo = Combobox::new(key, v, &opts, move |s: &mut WindowState| {
                s.inputs.combos.entry(name.clone()).or_default()
            })
            .label(label)
            .width(width)
            .disabled(!enabled)
            .current(selected.as_deref());
            if let Some(t) = &n.placeholder {
                combo = combo.placeholder(t);
            }
            if let Some(t) = &n.input_search {
                combo = combo.search_placeholder(t).search_label(t);
            }
            if let Some(t) = &n.input_empty {
                combo = combo.empty_message(t);
            }
            combo
                .on_choose(move |s, id, _| {
                    target.change(s, json!({"selected":id}));
                })
                .build(k, layers)
        }
        Some(Input::Number {
            min,
            max,
            step,
            value,
            integer,
        }) => {
            let Some(v) = s.inputs.numbers.get(&name) else {
                return rune::el();
            };
            let initial = *value;
            let field = Input::configure_number_field(NumberField::new(v), *integer, *min, *max);
            field
                .label(label)
                .width(Some(width))
                .step(*step)
                .allow_empty(false)
                .stepper(true)
                .disabled(!enabled)
                .read_only(n.read_only)
                .controlled_value(Some(initial))
                .on_edit(move |s: &mut WindowState| {
                    s.inputs
                        .numbers
                        .entry(name.clone())
                        .or_insert_with(|| NumberFieldState::new(Some(initial)))
                })
                .on_commit(move |s: &mut WindowState, val| {
                    if let Some(v) = val {
                        target.change(s, json!({"value":v}));
                    }
                })
                .build(k)
        }
        Some(Input::Date { .. }) => {
            let Some(v) = s.inputs.dates.get(&name) else {
                return rune::el();
            };
            DateField::new(v)
                .read_only(n.read_only)
                .key(key)
                .label(label)
                .width(Some(width))
                .disabled(!enabled)
                .on_edit(move |s: &mut WindowState| {
                    s.inputs
                        .dates
                        .entry(name.clone())
                        .or_insert_with(|| DateFieldState::new(None))
                })
                .on_change(move |s: &mut WindowState, d| {
                    target.change(s, json!({"value":d.map(|v|v.to_string())}));
                })
                .build(k, layers)
        }
        Some(Input::Color { .. }) => {
            let Some(h) = s.inputs.colors.get(&name).copied() else {
                return rune::el();
            };
            let Some(input) = s.inputs.color_inputs.get(&name) else {
                return rune::el();
            };
            let field_name = name.clone();
            ColorPicker::new(h)
                .size(width, (layout_h - 76.).max(14.))
                .inputs(input, move |s: &mut WindowState| {
                    s.inputs
                        .color_inputs
                        .entry(field_name.clone())
                        .or_insert_with(|| ColorInputState::new(h))
                })
                .disabled(!enabled)
                .on_change(move |s: &mut WindowState, h, _| target.change_color(s, h))
                .build(k)
        }
        None => rune::el(),
    }
}

#[cfg(test)]
mod collapsed_popup_test {
    use super::*;
    use rune_kit_core::ComboboxEvent;

    #[test]
    fn color_change_without_callback_keeps_canvas_in_sync_with_committed_value() {
        let _guard = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let host = crate::RuneHost::start(None, std::ptr::null_mut()).unwrap();
        let mut tree: UiNode = serde_json::from_value(json!({
            "name":"Root","kind":"form","children":[{"name":"Color","kind":"input",
                "input":{"type":"color","value":"#112233"}}]
        })).unwrap();
        tree.prepare(&mut Default::default()).unwrap();
        host.change(|state| {
            state.replace_tree(tree);
            Ok(())
        }).unwrap();
        let scope = host.open_gui().unwrap();
        let client = scope.client();
        let snapshot = client.snapshot(None).unwrap().unwrap();
        let id = String::from("Color");
        let target = Target {
            name: id.clone(),
            stamp: snapshot.stamp,
            token: snapshot.tree.children[0].input_token,
        };
        let mut state = WindowState::from_snapshot(client, snapshot, None);
        let chosen = Hsv::from_hex("#229944").unwrap();
        target.change_color(&mut state, chosen);
        let actual = state.snapshot.tree.children[0].input.as_ref().unwrap().value();
        assert_eq!(actual["value"].as_str().unwrap().to_ascii_lowercase(), "#229944");
        assert_eq!(state.inputs.colors[&id].hex().to_ascii_lowercase(), "#229944");
    }

    #[test]
    fn expanding_does_not_restore_a_hidden_inputs_popup() {
        let mut section: UiNode = serde_json::from_value(json!({
            "name":"Section","kind":"disclosure","data_nav":{"open":true},"children":[{
                "name":"Choice","kind":"input","input":{"type":"combo","options":[{"key":"a","label":"A"}],"selected":"a"}
            }]
        })).unwrap();
        let mut cache = Inputs::default();
        cache.sync(&section, true);
        let combo = cache.combos.get_mut("Choice").unwrap();
        let _ = combo.step(ComboboxEvent::Toggle { current: Some("a") });
        assert!(combo.is_open());
        crate::data_nav::Action::Disclosure { open: false }
            .apply(&mut section)
            .unwrap();
        cache.sync(&section, true);
        assert!(!cache.combos["Choice"].is_open());
        crate::data_nav::Action::Disclosure { open: true }
            .apply(&mut section)
            .unwrap();
        cache.sync(&section, true);
        assert!(!cache.combos["Choice"].is_open());
    }
}
