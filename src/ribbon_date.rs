// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Canonical civil days only. Drafts, navigation and actual commit intent belong
//! to one rendered occurrence, never to the committed Ribbon model.
use super::*;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RibbonDate {
    pub(crate) value: Option<String>,
    pub(crate) min: Option<String>,
    pub(crate) max: Option<String>,
    /// Explicit owner clock override (for deterministic documents/tests).
    pub(crate) today: Option<String>,
    pub(crate) locale: Option<String>,
    pub(crate) get_value: Option<String>,
    pub(crate) allow_empty: bool,
    pub(crate) read_only: bool,
    pub(crate) show_today: bool,
    /// A source-owned field offers the proposal, but only an authoritative owner update publishes it.
    pub(crate) source_owned: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct DatePatch {
    #[serde(default, deserialize_with = "present")]
    value: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    min: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    max: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    today: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    locale: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    allow_empty: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    read_only: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    show_today: Option<bool>,
}

pub(crate) fn locale_ok(s: &str) -> bool {
    // A bounded tag for the pinned locale format resolver, not a filesystem
    // path or a claim that every calendar language has a translation catalog.
    (2..=64).contains(&s.len()) &&
        s.split('-').all(|part| !part.is_empty() && part.len() <= 8 && part.bytes().all(|c| c.is_ascii_alphanumeric())) &&
        s.split('-').next().is_some_and(|p| p.len() >= 2 && p.bytes().all(|c| c.is_ascii_alphabetic()))
}

impl RibbonDate {
    pub(super) fn from_xml(node: Node<'_, '_>) -> Result<Self, Code> {
        let attr = |name| node.attribute(name).map(str::to_owned);
        let c = Self {
            value: attr("dateValue"), min: attr("dateMin"), max: attr("dateMax"),
            today: attr("dateToday"), locale: attr("dateLocale"),
            get_value: attr("getDateValue"),
            allow_empty: parse_bool(node.attribute("allowEmpty"), true)?,
            read_only: parse_bool(node.attribute("readOnly"), false)?,
            show_today: parse_bool(node.attribute("showToday"), false)?,
            source_owned: parse_bool(node.attribute("sourceOwned"), false)?,
        };
        c.validate()?;
        Ok(c)
    }
    pub(super) fn validate(&self) -> Result<(), Code> {
        for date in [&self.value, &self.min, &self.max, &self.today] {
            checked(date.as_deref().is_none_or(crate::controls::date), INVALID_SCHEMA)?;
        }
        checked(self.locale.as_deref().is_none_or(locale_ok), INVALID_SCHEMA)?;
        checked(self.get_value.as_deref().is_none_or(key_ok), INVALID_SCHEMA)?;
        checked(self.min.as_ref().zip(self.max.as_ref()).is_none_or(|(a,b)| a <= b), OUT_OF_RANGE)?;
        self.validate_value(self.value.as_deref())
    }
    pub(crate) fn validate_value(&self, value: Option<&str>) -> Result<(), Code> {
        if let Some(value) = value {
            checked(crate::controls::date(value), INVALID_SCHEMA)?;
            checked(self.min.as_deref().is_none_or(|min| min <= value) &&
                    self.max.as_deref().is_none_or(|max| value <= max), OUT_OF_RANGE)
        } else {
            checked(self.allow_empty, OUT_OF_RANGE)
        }
    }
    pub(super) fn apply(&mut self, delta: &DatePatch) -> Result<(), Code> {
        if let Some(v) = &delta.value { self.value.clone_from(v); }
        if let Some(v) = &delta.min { self.min.clone_from(v); }
        if let Some(v) = &delta.max { self.max.clone_from(v); }
        if let Some(v) = &delta.today { self.today.clone_from(v); }
        if let Some(v) = &delta.locale { self.locale.clone_from(v); }
        if let Some(v) = delta.allow_empty { self.allow_empty = v; }
        if let Some(v) = delta.read_only { self.read_only = v; }
        if let Some(v) = delta.show_today { self.show_today = v; }
        self.validate()
    }
}

/// The renderer may emit these only from one actual current occurrence.
/// Typed requires a dirty complete edit; initial Enter and blur are inert.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum DateCommitIntent { Typed, Calendar, Today, Clear }

impl RibbonModel {
    fn date_proposal<'a>(&'a self, id: &str, value: &Option<String>, intent: DateCommitIntent)
        -> Result<(&'a RibbonControl, &'a RibbonDate, bool), Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind == RibbonKind::DateField, INVALID_SCHEMA)?;
        checked(self.can_activate(id), STALE)?;
        let spec = c.date.as_ref().ok_or(INVALID_SCHEMA)?;
        checked(!spec.read_only, STALE)?;
        checked((intent == DateCommitIntent::Clear) == value.is_none(), INVALID_SCHEMA)?;
        if intent == DateCommitIntent::Today {
            // With no override the renderer samples the platform's local
            // civil clock at the actual Today click. It never derives UTC.
            checked(spec.show_today, INVALID_SCHEMA)?;
            checked(spec.today.as_ref().is_none_or(|day| Some(day) == value.as_ref()), OUT_OF_RANGE)?;
        }
        spec.validate_value(value.as_deref())?;
        let changed = &spec.value != value;
        Ok((c.as_ref(), spec, changed))
    }
    pub(crate) fn date_commit(
        &self, id: &str, value: Option<String>, intent: DateCommitIntent,
    ) -> Result<Option<(Option<Self>, Value)>, Code> {
        let (c, spec, changed) = self.date_proposal(id, &value, intent)?;
        checked(!spec.source_owned, INVALID_SCHEMA)?;
        if !changed && intent == DateCommitIntent::Clear { return Ok(None); }
        let next = if changed {
            let mut model = self.clone();
            model.revision = model.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
            let mut updated = c.clone();
            updated.values.date.as_mut().ok_or(INVALID_SCHEMA)?.value.clone_from(&value);
            Arc::make_mut(&mut model.controls).insert(id.to_owned(), Arc::new(updated));
            Some(model)
        } else { None };
        // Same displayed day can still be an explicit owner commit, e.g. a
        // native source stores a hidden time component. Do not fake a model
        // change/revision or emit for unmodified Enter or incidental blur.
        let event = json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":c.on_change,
            "on_change":c.on_change,"generation":self.generation,
            "revision":next.as_ref().map_or(self.revision, |m| m.revision),
            "phase":"commit","date_value":value,"date_intent":intent,"date_changed":changed});
        Ok(Some((next, event)))
    }

    /// The exact source-owned proposal has not changed the document. The
    /// transport must attach a one-shot receipt before delivering this event;
    /// a live authorized source owner publishes only authoritative readback.
    pub(crate) fn date_offer(
        &self, id: &str, value: Option<String>, intent: DateCommitIntent,
    ) -> Result<Option<Value>, Code> {
        let (c, spec, differs) = self.date_proposal(id, &value, intent)?;
        checked(spec.source_owned, INVALID_SCHEMA)?;
        if !differs && intent == DateCommitIntent::Clear { return Ok(None); }
        Ok(Some(json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":c.on_change,
            "on_change":c.on_change,"generation":self.generation,"revision":self.revision,
            "phase":"request","date_value":value,"date_intent":intent,
            "candidate_differs":differs,"previous_date_value":spec.value})))
    }
}

#[cfg(test)]
#[path = "ribbon_date_tests.rs"]
mod tests;
