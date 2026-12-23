// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! An authored toolbar of fixed command occurrences. Unlike the QAT there is no
//! user-editable membership or second copy of the target's state.
use super::*;

#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct UtilityItem {
    pub(crate) id: String,
    pub(crate) command_id: String,
}

#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct RibbonUtilities {
    pub(crate) id: String,
    pub(crate) label: String,
    pub(crate) keytip: String,
    pub(crate) visible: bool,
    #[serde(serialize_with = "items_wire")]
    pub(crate) items: Arc<Vec<UtilityItem>>,
    #[serde(skip)]
    inferred_keytip: bool,
}

fn items_wire<S: Serializer>(items: &[UtilityItem], serializer: S) -> Result<S::Ok, S::Error> {
    items.serialize(serializer)
}

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct UtilitiesPatch {
    #[serde(default, deserialize_with = "present")]
    visible: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    label: Option<String>,
    #[serde(default, deserialize_with = "present")]
    keytip: Option<String>,
}

impl RibbonUtilities {
    pub(super) fn parse(b: &mut Builder<'_>, n: Node<'_, '_>) -> Result<Self, Code> {
        check_element(n, b.namespace, |a| {
            matches!(a, "id" | "label" | "keytip" | "visible")
        })?;
        let id = b.identity(n, false, false)?;
        let label = n.attribute("label").ok_or(INVALID_SCHEMA)?;
        checked(
            !label.trim().is_empty() && text_ok(label, MAX_LABEL),
            INVALID_SCHEMA,
        )?;
        let keytip = if let Some(key) = n.attribute("keytip") {
            let k = key.to_uppercase();
            checked(!k.is_empty() && keytip_ok(&k), INVALID_SCHEMA)?;
            k
        } else {
            infer_keytip(label)
        };
        let visible = parse_bool(n.attribute("visible"), true)?;
        let mut items = Vec::new();
        for row in n.children().filter(Node::is_element) {
            checked(
                row.tag_name().name() == "item" && !row.children().any(|e| e.is_element()),
                INVALID_SCHEMA,
            )?;
            check_element(row, b.namespace, |a| matches!(a, "id" | "ref"))?;
            checked(items.len() < 256 && b.item_count < MAX_ITEMS, OUT_OF_RANGE)?;
            let target = row.attribute("ref").ok_or(INVALID_SCHEMA)?;
            checked(key_ok(target), INVALID_SCHEMA)?;
            let id = b.identity(row, false, false)?;
            b.item_count += 1;
            items.push(UtilityItem {
                id,
                command_id: target.to_owned(),
            });
        }
        checked(!items.is_empty(), INVALID_SCHEMA)?;
        Ok(Self {
            id,
            label: label.to_owned(),
            keytip,
            visible,
            items: Arc::new(items),
            inferred_keytip: n.attribute("keytip").is_none(),
        })
    }
    pub(super) fn patch(&mut self, p: UtilitiesPatch) -> Result<(), Code> {
        if let Some(label) = p.label {
            checked(
                !label.trim().is_empty() && text_ok(&label, MAX_LABEL),
                INVALID_SCHEMA,
            )?;
            if self.inferred_keytip {
                self.keytip = infer_keytip(&label);
            }
            self.label = label;
        }
        if let Some(keytip) = p.keytip {
            let k = keytip.to_uppercase();
            checked(keytip_ok(&k), INVALID_SCHEMA)?;
            self.keytip = k;
            self.inferred_keytip = false;
        }
        if let Some(v) = p.visible {
            self.visible = v;
        }
        Ok(())
    }
}
impl RibbonModel {
    // The occurrence is authorized in exactly one of the two presentations:
    // normal Ribbon or inside the File modal. A stale background click must
    // never acquire authority to act on a modal document, even on the same host.
    pub(crate) fn utility_target(&self, item: &str, in_file: bool) -> Option<&RibbonControl> {
        if self.backstage.as_ref().is_some_and(|b| b.open) != in_file {
            return None;
        }
        let u = self.utilities.as_ref().filter(|v| v.visible)?;
        let e = u.items.iter().find(|r| r.id == item)?;
        self.target_available(&e.command_id)
            .then(|| self.controls.get(&e.command_id).map(AsRef::as_ref))
            .flatten()
    }
    pub(super) fn invoke_utility(
        &self,
        item: &str,
        in_file: bool,
    ) -> Result<compound::Gesture, Code> {
        let target = self.utility_target(item, in_file).ok_or(STALE)?;
        let (next, mut e) = self.activate_routed(&target.id, None, true)?;
        e["source"] = json!("utilities");
        e["source_id"] = json!(item);
        e["phase"] = json!("commit");
        Ok(Some((
            (next.revision != self.revision).then_some(next),
            "ribbon_action",
            e,
        )))
    }
}
