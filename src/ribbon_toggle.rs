// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Optional visible checkbox presentation of the existing binary toggle
//! command. No alternate action, pressed state or source callback is invented.
use super::*;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum TogglePresentation {
    #[default]
    Button,
    Checkbox,
}
impl TogglePresentation {
    pub(super) fn is_button(&self) -> bool {
        *self == Self::Button
    }

    pub(super) fn from_xml(tag: &str, value: Option<&str>) -> Result<Self, Code> {
        match (tag, value) {
            // Standard RibbonX spelling is normalized to the same existing
            // ToggleButton identity and pressed/action contract.
            ("checkBox", None | Some("checkbox")) => Ok(Self::Checkbox),
            ("checkBox", _) => Err(INVALID_SCHEMA),
            (_, None | Some("button")) => Ok(Self::Button),
            ("toggleButton", Some("checkbox")) => Ok(Self::Checkbox),
            _ => Err(INVALID_SCHEMA),
        }
    }

    pub(super) fn validate(self, c: &RibbonControl, parent: Option<RibbonKind>) -> Result<(), Code> {
        if self == Self::Button {
            return Ok(());
        }
        // A checkbox never silently discards a supplied image, large-face
        // preference, or half of a split control. Owner patches may clear
        // incompatible properties together before validating their final state.
        checked(
            c.kind == RibbonKind::ToggleButton
                && c.size == "normal"
                && c.large_label_layout == LargeLabelLayout::SingleLine
                && c.image_mso.is_none()
                && c.icon.is_none()
                && !matches!(parent, Some(RibbonKind::SplitButton | RibbonKind::Gallery)),
            INVALID_SCHEMA,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn doc(children: &str) -> Result<RibbonModel, Code> {
        RibbonModel::parse(&format!(r#"<customUI><ribbon><tabs><tab id="t"><group id="g">{children}</group></tab></tabs></ribbon></customUI>"#))
    }

    #[test]
    fn checkbox_alias_preserves_binary_toggle_identity_and_default_omission() {
        let m = doc(r#"<toggleButton id="legacy" label="Legacy"/><checkBox id="a" label="Active" pressed="true" onAction="Toggle" getPressed="ReadState"/><toggleButton id="b" label="Other" togglePresentation="checkbox"/>"#).unwrap();
        let s = serde_json::to_value(&m).unwrap();
        assert_eq!(s["controls"]["a"]["kind"], "toggleButton");
        assert_eq!(s["controls"]["a"]["toggle_presentation"], "checkbox");
        assert_eq!(s["controls"]["a"]["pressed"], true);
        assert_eq!(s["controls"]["a"]["on_action"], "Toggle");
        assert_eq!(s["controls"]["a"]["get_pressed"], "ReadState");
        assert_eq!(s["controls"]["b"]["toggle_presentation"], "checkbox");
        assert!(s["controls"]["legacy"].get("toggle_presentation").is_none());
        let reset = m.patched(r#"{"controls":[{"id":"a","toggle_presentation":"button"}]}"#).unwrap();
        assert!(serde_json::to_value(&reset).unwrap()["controls"]["a"].get("toggle_presentation").is_none());
        assert_eq!(reset.controls["a"].pressed,true);
        let same = reset.patched(r#"{"controls":[{"id":"a","toggle_presentation":"button"}]}"#).unwrap();
        assert_eq!(same.revision, reset.revision);
        // No separate activation pathway: one existing toggle command action.
        let (flipped, ev) = m.apply_action(&RibbonAction::Activate{id:"a".into()}).unwrap();
        assert!(!flipped.controls["a"].pressed);
        assert_eq!(ev["id"],"a");
        assert_eq!(ev["kind"],"toggleButton");
        assert_eq!(ev["pressed"],false);
        assert_eq!(ev["callback"],"Toggle");
        assert_eq!(flipped.revision,m.revision+1);
    }

    #[test]
    fn invalid_checkbox_presentation_is_an_atomic_final_state_error() {
        let m = doc(r#"<button id="plain"/><toggleButton id="a" size="large" imageMso="FileSave" largeLabelLayout="wrap"/><checkBox id="b" pressed="true"/><splitButton id="split"><toggleButton id="c"/><menu id="drop"/></splitButton>"#).unwrap();
        let state = serde_json::to_value(&m).unwrap();
        for bad in [
            r#"{"controls":[{"id":"a","toggle_presentation":"checkbox"}]}"#,
            r#"{"controls":[{"id":"b","toggle_presentation":null}]}"#,
            r#"{"controls":[{"id":"b","toggle_presentation":"mixed"}]}"#,
            r#"{"controls":[{"id":"plain","toggle_presentation":"checkbox"}]}"#,
            r#"{"controls":[{"id":"c","toggle_presentation":"checkbox"}]}"#,
            r#"{"controls":[{"id":"b","size":"small"}]}"#,
            r#"{"controls":[{"id":"b","image_mso":"FileSave"}]}"#,
            r#"{"controls":[{"id":"b","pressed":false},{"id":"plain","toggle_presentation":"checkbox"}]}"#,
        ] {
            assert_eq!(m.patched(bad).unwrap_err(),INVALID_SCHEMA,"{bad}");
            assert_eq!(serde_json::to_value(&m).unwrap(),state);
        }
        let changed = m.patched(r#"{"controls":[{"id":"a","toggle_presentation":"checkbox","size":"normal","large_label_layout":"single_line","image_mso":null,"pressed":true}]}"#).unwrap();
        assert_eq!(changed.controls["a"].toggle_presentation, TogglePresentation::Checkbox);
        assert_eq!(changed.controls["a"].pressed,true);
        assert_eq!(changed.revision,m.revision+1);
        for bad in [
            r#"<checkBox id="b" togglePresentation="button"/>"#,
            r#"<checkBox id="b" size="large"/>"#,
            r#"<checkBox id="b" imageMso="FileSave"/>"#,
            r#"<checkBox id="b" largeLabelLayout="wrap"/>"#,
            r#"<button id="b" togglePresentation="checkbox"/>"#,
            r#"<splitButton id="s"><checkBox id="b"/><menu id="m"/></splitButton>"#,
        ] {
            assert_eq!(doc(bad).unwrap_err(),INVALID_SCHEMA,"{bad}");
        }
    }
}
