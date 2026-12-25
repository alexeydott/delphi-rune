// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Value, passive text and inert link metadata for versioned Ribbon controls.
use super::*;

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub(crate) struct Values {
    #[serde(flatten)]
    pub(crate) editor: super::editors::Editor,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(crate) date: Option<super::date::RibbonDate>,
    pub(crate) min: Option<i32>,
    pub(crate) max: Option<i32>,
    pub(crate) step: Option<i32>,
    pub(crate) value: Option<i32>,
    pub(crate) zoom_buttons: bool,
    pub(crate) indeterminate: bool,
    pub(crate) href: Option<String>,
    pub(crate) tooltip: Option<String>,
    pub(crate) on_preview: Option<String>,
    pub(crate) get_value: Option<String>,
    pub(crate) get_indeterminate: Option<String>,
}

fn xml_int(node: Node<'_, '_>, name: &str, default: i32) -> Result<i32, Code> {
    node.attribute(name)
        .map_or(Ok(default), |s| s.parse().map_err(|_| INVALID_SCHEMA))
}

fn inert_target(s: &str) -> bool {
    !s.trim().is_empty() && text_ok(s, MAX_LABEL)
}

impl Values {
    pub(super) fn from_xml(kind: RibbonKind, node: Node<'_, '_>) -> Result<Self, Code> {
        let callback = |name| -> Result<Option<String>, Code> {
            let v = node.attribute(name);
            checked(v.is_none_or(key_ok), INVALID_SCHEMA)?;
            Ok(v.map(str::to_owned))
        };
        let mut v = Self {
            editor: super::editors::Editor::from_xml(kind, node)?,
            date: (kind == RibbonKind::DateField).then(|| super::date::RibbonDate::from_xml(node)).transpose()?,
            href: node.attribute("href").map(str::to_owned),
            tooltip: node.attribute("tooltip").map(str::to_owned),
            on_preview: callback("onPreview")?,
            get_value: callback("getValue")?,
            get_indeterminate: callback("getIndeterminate")?,
            ..Default::default()
        };
        if matches!(kind, RibbonKind::Slider | RibbonKind::Progress | RibbonKind::SpinBox) {
            let min = xml_int(node, "min", 0)?;
            v.min = Some(min);
            v.max = Some(xml_int(node, "max", 100)?);
            v.value = Some(xml_int(node, "value", min)?);
            if matches!(kind, RibbonKind::Slider | RibbonKind::SpinBox) {
                v.step = Some(xml_int(node, "step", 1)?);
                if kind == RibbonKind::Slider { v.zoom_buttons = parse_bool(node.attribute("zoomButtons"), false)?; }
            } else {
                v.indeterminate = parse_bool(node.attribute("indeterminate"), false)?;
            }
        }
        v.validate(kind)?;
        Ok(v)
    }

    fn validate(&self, kind: RibbonKind) -> Result<(), Code> {
        if let Some(date) = &self.date {
            checked(kind == RibbonKind::DateField, INVALID_SCHEMA)?;
            date.validate()?;
        } else {
            checked(kind != RibbonKind::DateField, INVALID_SCHEMA)?;
        }
        checked(
            self.tooltip
                .as_deref()
                .is_none_or(|s| text_ok(s, MAX_LABEL)),
            INVALID_SCHEMA,
        )?;
        if kind == RibbonKind::Hyperlink {
            checked(
                self.href.as_deref().is_some_and(inert_target),
                INVALID_SCHEMA,
            )?;
        }
        if matches!(kind, RibbonKind::Slider | RibbonKind::Progress | RibbonKind::SpinBox) {
            let (lo, hi, val) = (
                self.min.ok_or(INVALID_SCHEMA)?,
                self.max.ok_or(INVALID_SCHEMA)?,
                self.value.ok_or(INVALID_SCHEMA)?,
            );
            checked(lo < hi && (lo..=hi).contains(&val), OUT_OF_RANGE)?;
            if matches!(kind, RibbonKind::Slider | RibbonKind::SpinBox) {
                let step = i64::from(self.step.ok_or(INVALID_SCHEMA)?);
                checked(
                    step > 0 && (val == hi || (i64::from(val) - i64::from(lo)) % step == 0),
                    OUT_OF_RANGE,
                )?;
            }
        }
        Ok(())
    }

    pub(super) fn apply(&mut self, kind: RibbonKind, p: &ControlPatch) -> Result<(), Code> {
        self.editor.apply(kind, p)?;
        if let Some(delta) = &p.date {
            self.date.as_mut().ok_or(INVALID_SCHEMA)?.apply(delta)?;
        }
        let range = matches!(kind, RibbonKind::Slider | RibbonKind::Progress | RibbonKind::SpinBox);
        checked(
            range || (p.min.is_none() && p.max.is_none() && p.value.is_none()),
            INVALID_SCHEMA,
        )?;
        checked(
            (matches!(kind, RibbonKind::Slider | RibbonKind::SpinBox) || p.step.is_none()) && (kind == RibbonKind::Slider || p.zoom_buttons.is_none()),
            INVALID_SCHEMA,
        )?;
        checked(
            kind == RibbonKind::Progress || p.indeterminate.is_none(),
            INVALID_SCHEMA,
        )?;
        checked(
            kind == RibbonKind::Hyperlink || p.href.is_none(),
            INVALID_SCHEMA,
        )?;
        if let Some(v) = &p.tooltip {
            self.tooltip.clone_from(v);
        }
        if let Some(v) = &p.href {
            self.href = Some(v.clone());
        }
        if let Some(v) = p.min {
            self.min = Some(v);
        }
        if let Some(v) = p.max {
            self.max = Some(v);
        }
        if let Some(v) = p.step {
            self.step = Some(v);
        }
        if let Some(v) = p.value {
            self.value = Some(v);
        }
        if let Some(v) = p.indeterminate {
            self.indeterminate = v;
        }
        if let Some(v) = p.zoom_buttons {
            self.zoom_buttons = v;
        }
        // Validate the final owner tuple, not invalid intermediate field order.
        self.validate(kind)
    }
}

impl std::ops::Deref for RibbonControl {
    type Target = Values;
    fn deref(&self) -> &Values {
        &self.values
    }
}

impl RibbonControl {
    /// Nearest Tick, ties upward; max remains a legal terminal tick for short last intervals.
    /// This method is for a validated Slider, not a way to coerce invalid owner patches.
    pub(crate) fn snap_slider(&self, raw: i64) -> i32 {
        let (lo, hi, step) = self.slider_bounds();
        let x = raw.clamp(lo, hi);
        let lower = lo + ((x - lo) / step) * step;
        let upper = (lower + step).min(hi);
        (if x - lower < upper - x { lower } else { upper }) as i32
    }

    /// Advance by the signed number of ticks requested by Rune: one for arrows and zoom,
    /// ten for a page. An irregular last interval ending at max counts as one real tick.
    pub(crate) fn step_slider(&self, current: i32, ticks: i32) -> i32 {
        let (lo, hi, step) = self.slider_bounds();
        let current = i64::from(self.snap_slider(i64::from(current)));
        // All intermediates fit i64, including a full-width signed i32 range.
        let last = (hi - lo + step - 1) / step;
        let index = if current == hi { last } else { (current - lo) / step };
        let next = (index + i64::from(ticks)).clamp(0, last);
        (lo + next * step).min(hi) as i32
    }
    fn slider_bounds(&self) -> (i64, i64, i64) {
        debug_assert!(matches!(self.kind, RibbonKind::Slider | RibbonKind::SpinBox));
        (
            i64::from(self.min.expect("validated slider min")),
            i64::from(self.max.expect("validated slider max")),
            i64::from(self.step.expect("validated slider step")),
        )
    }
}

impl RibbonModel {
    /// A preview has no persistent draft/revision. The GUI coalesces equal snapped
    /// positions, owns the gesture, and drops it on cancellation or external change.
    /// A commit publishes before dispatch, once and only for a changed owner value.
    pub(crate) fn slider_input(
        &self,
        id: &str,
        proposed: i32,
        commit: bool,
    ) -> Result<Option<(Option<Self>, Value)>, Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind == RibbonKind::Slider, INVALID_SCHEMA)?;
        checked(self.can_activate(id), STALE)?;
        let value = c.snap_slider(i64::from(proposed));
        if (commit && Some(value) == c.value) || (!commit && c.on_preview.is_none()) {
            return Ok(None);
        }
        // Preview dispatch does not copy the tab list or control map.
        let next = if commit {
            let mut next = self.clone();
            next.revision = next.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
            let mut changed = (**c).clone();
            changed.values.value = Some(value);
            Arc::make_mut(&mut next.controls).insert(id.to_owned(), Arc::new(changed));
            Some(next)
        } else {
            None
        };
        let evt = json!({"id":id, "kind":c.kind, "tag":c.tag,
            "callback":if commit { &c.on_action } else { &c.on_preview },
            "on_action":c.on_action, "on_preview":c.on_preview,
            "generation":self.generation, "revision":next.as_ref().map_or(self.revision, |n| n.revision),
            "value":value, "phase":if commit {"commit"} else {"preview"}});
        Ok(Some((next, evt)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn document(body: &str) -> String {
        format!(
            r#"<customUI><ribbon><tabs><tab id="T"><group id="G">{body}</group></tab></tabs></ribbon></customUI>"#
        )
    }
    fn parse(body: &str) -> RibbonModel {
        RibbonModel::parse(&document(body)).unwrap()
    }

    #[test]
    fn stable_types_passive_metadata_and_inert_link() {
        let m = parse(
            r#"<labelControl id="L" label="File" tooltip="Info"/>
          <menu id="M"><label id="Heading"/><hyperlink id="Link" href="notepad" tag="32922" onAction="OnLink"/></menu>
          <progress id="P" min="-3" max="9" value="2" indeterminate="true" getValue="GetPos" getIndeterminate="Busy"/>
          <slider id="S" zoomButtons="true" onPreview="Preview" onAction="Commit" getValue="Speed"/>"#,
        );
        let snap = serde_json::to_value(&m).unwrap();
        assert_eq!(snap["controls"]["L"]["kind"], "label");
        for id in ["L", "Heading", "P"] {
            assert!(m.controls[id].keytip.is_empty());
            assert!(!m.can_activate(id));
            assert_eq!(m.activate(id, None).unwrap_err(), STALE);
        }
        let slider = &snap["controls"]["S"];
        assert_eq!(
            (
                slider["min"].as_i64(),
                slider["max"].as_i64(),
                slider["step"].as_i64(),
                slider["value"].as_i64()
            ),
            (Some(0), Some(100), Some(1), Some(0))
        );
        assert_eq!(slider["get_value"], "Speed");
        assert_eq!(slider["zoom_buttons"], true);
        assert_eq!(snap["controls"]["P"]["get_indeterminate"], "Busy");
        let (after, event) = m.activate("Link", None).unwrap();
        assert_eq!(after.revision, m.revision);
        assert_eq!(event["href"], "notepad");
        assert_eq!(event["callback"], "OnLink");
        assert_eq!(event["tag"], "32922");
        let next=m.patched(r#"{"controls":[{"id":"L","label":"Next","tooltip":null},{"id":"Link","href":"mailto:test@example.invalid"},{"id":"P","min":-30,"max":4,"value":-22,"indeterminate":false}]}"#).unwrap();
        assert!(next.controls["L"].tooltip.is_none());
        assert!(next.controls["L"].keytip.is_empty());
        assert_eq!(m.controls["L"].tooltip.as_deref(), Some("Info"));
        assert_eq!(next.controls["P"].value, Some(-22));
        assert!(!next.controls["P"].indeterminate);
        assert_eq!(
            next.activate("Link", None).unwrap().1["href"],
            "mailto:test@example.invalid"
        );
    }

    #[test]
    fn extreme_ticks_include_the_short_max_in_both_directions() {
        let m = parse(
            r#"<slider id="S" min="-2147483648" max="2147483647" step="2147483647" value="-2147483648" onPreview="Changing" onAction="Changed"/>"#,
        );
        let c = &m.controls["S"];
        let ticks = [i32::MIN, -1, 2147483646, i32::MAX];
        for pair in ticks.windows(2) {
            assert_eq!(c.step_slider(pair[0], 1), pair[1]);
            assert_eq!(c.step_slider(pair[1], -1), pair[0]);
        }
        assert_eq!(c.snap_slider(i64::MIN), i32::MIN);
        assert_eq!(c.snap_slider(i64::MAX), i32::MAX);
        assert_eq!(c.step_slider(i32::MIN, -1), i32::MIN);
        assert_eq!(c.step_slider(i32::MAX, 1), i32::MAX);
        assert_eq!(c.step_slider(i32::MAX, -2), -1);
        assert_eq!(c.step_slider(i32::MIN, 2), 2147483646);
        assert_eq!(c.step_slider(-1, i32::MAX), i32::MAX);
        assert_eq!(c.step_slider(-1, i32::MIN), i32::MIN);
        assert_eq!(c.step_slider(i32::MAX, 0), i32::MAX);
        let (preview, p) = m.slider_input("S", 0, false).unwrap().unwrap();
        assert!(preview.is_none());
        assert_eq!(p["revision"], m.revision);
        assert_eq!(p["value"], -1);
        assert_eq!(p["callback"], "Changing");
        assert_eq!(p["on_action"], "Changed");
        assert_eq!(p["phase"], "preview");
        let (after, p) = m.slider_input("S", 0, true).unwrap().unwrap();
        let after = after.unwrap();
        assert_eq!(after.revision, m.revision + 1);
        assert_eq!(p["revision"], after.revision);
        assert_eq!(p["callback"], "Changed");
        assert_eq!(p["phase"], "commit");
        assert!(after.slider_input("S", 0, true).unwrap().is_none());
        let ordinary = parse(r#"<slider id="S" min="-2" max="9" step="4"/>"#);
        assert!(ordinary.slider_input("S", 4, false).unwrap().is_none());
        let d = &ordinary.controls["S"];
        assert_eq!(d.snap_slider(0), 2);
        assert_eq!(d.snap_slider(4), 6);
        assert_eq!(d.snap_slider(7), 6);
        assert_eq!(d.snap_slider(8), 9);
    }

    #[test]
    fn strict_schema_owner_tuple_and_transaction_rollback() {
        for child in [
            r#"<label id="A" onAction="click"/>"#,
            r#"<label id="A" keytip="L"/>"#,
            r#"<progress id="A" keytip="P"/>"#,
            r#"<progress id="A" step="1"/>"#,
            r#"<progress id="A" indeterminate="maybe"/>"#,
            r#"<slider id="A" step="0"/>"#,
            r#"<slider id="A" min="2" max="2"/>"#,
            r#"<slider id="A" min="0" max="9" step="4" value="5"/>"#,
            r#"<slider id="A" max="2147483648"/>"#,
            r#"<menu id="M"><slider id="A"/></menu>"#,
            r#"<hyperlink id="A" href="  "/>"#,
            r#"<hyperlink id="A"/>"#,
        ] {
            assert!(RibbonModel::parse(&document(child)).is_err(), "{child}");
        }
        let m = parse(
            r#"<label id="L"/><slider id="S" min="0" max="11" step="4" value="4"/><progress id="P"/>"#,
        );
        let before = serde_json::to_value(&m).unwrap();
        for bad in [
            r#"{"id":"S","value":5}"#,
            r#"{"id":"S","step":0}"#,
            r#"{"id":"S","value":2147483648}"#,
            r#"{"id":"S","indeterminate":true}"#,
            r#"{"id":"S","value":null}"#,
            r#"{"id":"P","step":1}"#,
            r#"{"id":"L","keytip":"L"}"#,
            r#"{"id":"P","href":"notepad"}"#,
        ] {
            let patch = format!(r#"{{"controls":[{{"id":"L","label":"not published"}},{bad}]}}"#);
            assert!(m.patched(&patch).is_err(), "{patch}");
            assert_eq!(serde_json::to_value(&m).unwrap(), before);
        }
        let m2=m.patched(r#"{"controls":[{"id":"S","min":1,"max":10,"step":4,"value":10,"zoom_buttons":true}]}"#).unwrap();
        assert_eq!(m2.controls["S"].step_slider(10, -1), 9);
        assert!(m2.controls["S"].zoom_buttons);
        let disabled = m2
            .patched(r#"{"controls":[{"id":"G","enabled":false}]}"#)
            .unwrap();
        assert_eq!(disabled.slider_input("S", 1, true).unwrap_err(), STALE);
    }
}
