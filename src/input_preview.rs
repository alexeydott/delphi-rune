// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Closed-state preview of the same kit inputs used by the interactive window.
//! Headless paint has no pointer or focused editor; no portal or user callback is installed.
use super::Snapshot;
use crate::{extended_inputs::Input, UiNode};
use rune::El;
use rune_kit_core::{
    ColorPicker, Combobox, ComboboxOption, ComboboxState, DateField, DateFieldState, Hsv, Kit,
    NumberField, NumberFieldState, RadioGroup, RadioItem, RangeSlider, Slider, Switch,
};

pub(super) fn element(n: &UiNode, w: f32, h: f32, k: &Kit) -> El {
    let key = n.name.clone();
    match n.input.as_ref() {
        Some(Input::Slider {
            min,
            max,
            step,
            value,
        }) => Slider::new(key, *value)
            .width(w)
            .range(*min..=*max)
            .step(*step)
            .build(k),
        Some(Input::Range {
            min,
            max,
            step,
            low,
            high,
        }) => RangeSlider::new(key, *low, *high)
            .width(w)
            .range(*min..=*max)
            .step(*step)
            .build(k),
        Some(Input::Switch { checked }) => Switch::new(*checked).key(key).standard().build(k),
        Some(Input::Radio { options, selected }) => {
            let mut r = RadioGroup::new()
                .key(key)
                .horizontal()
                .hide_label()
                .gap(12.);
            for o in options {
                r = r.item(
                    RadioItem::new(o.label.clone(), selected.as_ref() == Some(&o.key))
                        .disabled(!o.enabled),
                );
            }
            r.build(k)
        }
        Some(Input::Combo { options, selected }) => {
            let options: Vec<_> = options
                .iter()
                .map(|o| ComboboxOption::new(o.key.clone(), o.label.clone()).disabled(!o.enabled))
                .collect();
            // The snapshot Runtime never receives input. Supply a valid lens instead of an unreachable callback.
            Combobox::new(
                key,
                &ComboboxState::default(),
                &options,
                |s: &mut Snapshot| &mut s.preview_combo,
            )
            .current(selected.as_deref())
            .width(w)
            .build(k, &mut Vec::new())
        }
        Some(Input::Number {
            min,
            max,
            step,
            value,
            integer,
        }) => Input::configure_number_field(
            NumberField::new(&NumberFieldState::new(Some(*value))),
            *integer,
            *min,
            *max,
        )
        .step(*step)
        .width(Some(w))
        .stepper(true)
        .read_only(n.read_only)
        .build(k),
        Some(Input::Date { value }) => DateField::new(&DateFieldState::new(
            value.as_ref().and_then(|d| d.parse().ok()),
        ))
        .width(Some(w))
        .key(key)
        .read_only(n.read_only)
        .build(k, &mut Vec::new()),
        Some(Input::Color { value }) => Hsv::from_hex(value)
            .map(|c| ColorPicker::new(c).size(w, (h - 30.).max(48.)).build(k))
            .unwrap_or_else(rune::el),
        None => rune::el(),
    }
}
