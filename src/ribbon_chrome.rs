// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Structural Ribbon surfaces: ordered QAT references, owner-controlled File pages,
//! and context ancestors for ordinary tabs. All command routes are inert data.
use super::compound::{rgb, Gesture};
use super::*;
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub(crate) enum QatPosition {
    Above,
    Below,
}
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct QatItem {
    pub(crate) id: String,
    pub(crate) command_id: String,
    #[serde(default = "yes")]
    pub(crate) pinned: bool,
}
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct RibbonQat {
    pub(crate) id: String,
    pub(crate) label: String,
    pub(crate) visible: bool,
    pub(crate) position: QatPosition,
    pub(crate) items: Vec<QatItem>,
    pub(crate) on_action: Option<String>,
}
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct RibbonBackstage {
    pub(crate) id: String,
    pub(crate) open: bool,
    pub(crate) active_page: Option<String>,
    pub(crate) pages: Vec<String>,
}
#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct QatPatch {
    #[serde(default, deserialize_with = "present")]
    position: Option<QatPosition>,
    #[serde(default, deserialize_with = "present")]
    visible: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    items: Option<Vec<QatItem>>,
}
#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct BackstagePatch {
    #[serde(default, deserialize_with = "present")]
    open: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    active_page: Option<Option<String>>,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum ChromeAction {
    UtilityInvoke {item_id:String,in_file:bool},
    QatInvoke {
        item_id: String,
    },
    QatPin {
        item_id: String,
        pinned: bool,
    },
    QatMove {
        item_id: String,
        before_id: Option<String>,
    },
    QatPosition {
        position: QatPosition,
    },
    BackstageOpen(bool),
    BackstagePage {
        id: String,
    },
    BackstageRecent {
        page_id: String,
        item_id: String,
    },
}
pub(super) struct Shell {
    pub(super) utilities: Option<RibbonUtilities>,
    pub(super) tabs: Vec<String>,
    pub(super) context_groups: Vec<String>,
    pub(super) commands: Vec<String>,
    pub(super) qat: Option<RibbonQat>,
    pub(super) backstage: Option<RibbonBackstage>,
}
pub(super) fn surface_attrs(k: RibbonKind, a: &str) -> bool {
    use RibbonKind::*;
    match a {
        "accent" => k == ContextGroup,
        "recent" | "recentWidth" | "recentLabel" => k == Page,
        "open" | "activePage" => k == Backstage,
        "noneLabel" | "noneTooltip" | "noColor" | "color" | "automatic" | "automaticLabel"
        | "automaticColor" | "automaticTooltip" | "otherLabel" | "otherTooltip"
        | "automaticTop" | "automaticBorder" | "simpleLook" => k == ColorPalette,
        "selectedId" => matches!(k, ColorPalette | Gallery),
        "defaultCommand" | "inline" | "columns" | "itemWidth" | "itemHeight" | "resourceRef"
        | "menuResize" => k.is_compound(),
        "onPreview" => k.is_compound(),
        "onAction" => k.is_compound() || matches!(k, Backstage | Page),
        _ => false,
    }
}
pub(super) fn page_meta(
    k: RibbonKind,
    n: Node<'_, '_>,
) -> Result<(Option<String>, bool, u16, Option<String>), Code> {
    let accent = n.attribute("accent").map(rgb).transpose()?;
    let recent = parse_bool(n.attribute("recent"), false)?;
    let rw = match n.attribute("recentWidth") {
        Some(v) => {
            checked(k == RibbonKind::Page && recent, INVALID_SCHEMA)?;
            let w: u16 = v.parse().map_err(|_| OUT_OF_RANGE)?;
            checked((1..=2048).contains(&w), OUT_OF_RANGE)?;
            w
        }
        None if recent => 300,
        None => 0,
    };
    let recent_label = n.attribute("recentLabel");
    checked(
        recent_label.is_none_or(|v| recent && text_ok(v, MAX_LABEL)),
        INVALID_SCHEMA,
    )?;
    Ok((accent, recent, rw, recent_label.map(str::to_owned)))
}
impl Builder<'_> {
    pub(super) fn shell(&mut self, root: Node<'_, '_>) -> Result<Shell, Code> {
        let mut sh = Shell {
            utilities: None,
            tabs: vec![],
            context_groups: vec![],
            commands: vec![],
            qat: None,
            backstage: None,
        };
        let mut inputs = HashSet::new();
        for n in root.children().filter(Node::is_element) {
            let slot = n.tag_name().name();
            checked(inputs.insert(slot), INVALID_SCHEMA)?;
            match slot {
                "tabs" => {
                    check_element(n, self.namespace, |_| false)?;
                    for t in n.children().filter(Node::is_element) {
                        match t.tag_name().name() {
                            "tab" => sh.tabs.push(self.control(t, None, None, 1)?),
                            "contextGroup" => {
                                let id = self.control(t, None, None, 1)?;
                                let group = &self.controls[&id];
                                checked(!group.children.is_empty(), INVALID_SCHEMA)?;
                                sh.tabs.extend(group.children.iter().cloned());
                                sh.context_groups.push(id);
                            }
                            _ => return Err(INVALID_SCHEMA),
                        }
                    }
                }
                "commands" => {
                    check_element(n, self.namespace, |_| false)?;
                    for x in n.children().filter(Node::is_element) {
                        let k = RibbonKind::from_xml(x.tag_name().name()).ok_or(INVALID_SCHEMA)?;
                        checked(qat_kind(k), INVALID_SCHEMA)?;
                        sh.commands
                            .push(self.control(x, None, Some(RibbonKind::Page), 1)?);
                    }
                }
                "utilities" => sh.utilities=Some(RibbonUtilities::parse(self,n)?),
                "qat" => {
                    check_element(n, self.namespace, |a| {
                        matches!(a, "id" | "label" | "position" | "visible" | "onAction")
                    })?;
                    let id = self.identity(n, false, false)?;
                    let l = n.attribute("label").unwrap_or("");
                    checked(text_ok(l, MAX_LABEL), INVALID_SCHEMA)?;
                    let cb = n.attribute("onAction");
                    checked(cb.is_none_or(key_ok), INVALID_SCHEMA)?;
                    let position = match n.attribute("position").unwrap_or("above") {
                        "above" => QatPosition::Above,
                        "below" => QatPosition::Below,
                        _ => return Err(INVALID_SCHEMA),
                    };
                    let mut items = Vec::new();
                    for i in n.children().filter(Node::is_element) {
                        checked(
                            i.tag_name().name() == "item" && !i.children().any(|e| e.is_element()),
                            INVALID_SCHEMA,
                        )?;
                        check_element(i, self.namespace, |a| matches!(a, "id" | "ref" | "pinned"))?;
                        checked(
                            items.len() < 256 && self.item_count < MAX_ITEMS,
                            OUT_OF_RANGE,
                        )?;
                        self.item_count += 1;
                        let pin = self.identity(i, false, false)?;
                        let target = i.attribute("ref").ok_or(INVALID_SCHEMA)?;
                        items.push(QatItem {
                            id: pin,
                            command_id: target.into(),
                            pinned: parse_bool(i.attribute("pinned"), true)?,
                        });
                    }
                    sh.qat = Some(RibbonQat {
                        id,
                        label: l.into(),
                        visible: parse_bool(n.attribute("visible"), true)?,
                        position,
                        items,
                        on_action: cb.map(str::to_owned),
                    });
                }
                "backstage" => {
                    let id = self.control(n, None, None, 1)?;
                    let pages = self.controls[&id].children.clone();
                    checked(!pages.is_empty(), INVALID_SCHEMA)?;
                    sh.backstage = Some(RibbonBackstage {
                        id,
                        open: parse_bool(n.attribute("open"), false)?,
                        active_page: n.attribute("activePage").map(str::to_owned),
                        pages,
                    });
                }
                _ => return Err(INVALID_SCHEMA),
            }
        }
        checked(
            inputs.contains("tabs")
                && (!sh.tabs.is_empty() || sh.qat.is_some() || sh.backstage.is_some() || sh.utilities.is_some()),
            INVALID_SCHEMA,
        )?;
        Ok(sh)
    }
}
fn qat_kind(k: RibbonKind) -> bool {
    matches!(
        k,
        RibbonKind::Button | RibbonKind::ToggleButton | RibbonKind::Hyperlink
    )
}
impl QatPatch {
    pub(super) fn changes_membership(&self) -> bool {
        self.items.is_some()
    }
}
impl BackstagePatch {
    pub(super) fn initial(b: &RibbonBackstage) -> Self {
        Self {
            open: Some(b.open),
            active_page: b.active_page.clone().map(Some),
        }
    }
}
impl RibbonModel {
    pub(crate) fn tab_available(&self, id: &str) -> bool {
        self.controls
            .get(id)
            .is_some_and(|c| c.kind == RibbonKind::Tab)
            && self.ancestors_allow(id, |c| c.visible && c.enabled)
    }
    fn page_available(&self, id: &str) -> bool {
        self.controls
            .get(id)
            .is_some_and(|c| c.kind == RibbonKind::Page)
            && self.ancestors_allow(id, |c| c.visible && c.enabled)
    }
    pub(super) fn normalize_shell(
        &mut self,
        requested_tab: Option<&str>,
        bp: Option<BackstagePatch>,
    ) -> Result<(), Code> {
        if let Some(id) = requested_tab {
            let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
            checked(c.kind == RibbonKind::Tab, INVALID_SCHEMA)?;
            checked(self.tab_available(id), OUT_OF_RANGE)?;
            self.active_tab = Some(id.into());
        } else if !self
            .active_tab
            .as_deref()
            .is_some_and(|id| self.tab_available(id))
        {
            self.active_tab = self.tabs.iter().find(|t| self.tab_available(t)).cloned();
        }
        let Some(old) = self.backstage.as_ref() else {
            return checked(bp.is_none(), INVALID_SCHEMA);
        };
        let p = bp.unwrap_or_default();
        let explicit_open = p.open == Some(true);
        let mut b = old.clone();
        if let Some(id) = p.active_page {
            if let Some(key) = id.as_ref() {
                checked(b.pages.contains(key), UNKNOWN_CONTROL)?;
                checked(self.page_available(key), OUT_OF_RANGE)?;
            }
            b.active_page = id;
        }
        if !b
            .active_page
            .as_deref()
            .is_some_and(|id| self.page_available(id))
        {
            b.active_page = b.pages.iter().find(|id| self.page_available(id)).cloned();
        }
        if let Some(open) = p.open {
            b.open = open;
        }
        if b.open && b.active_page.is_none() {
            checked(!explicit_open, OUT_OF_RANGE)?;
            b.open = false;
        }
        self.backstage = Some(b);
        Ok(())
    }
    pub(super) fn apply_qat(&mut self, p: QatPatch) -> Result<(), Code> {
        let q = self.qat.as_mut().ok_or(INVALID_SCHEMA)?;
        if let Some(items) = p.items {
            checked(items.len() <= 256, OUT_OF_RANGE)?;
            q.items = items;
        }
        if let Some(v) = p.visible {
            q.visible = v;
        }
        if let Some(v) = p.position {
            q.position = v;
        }
        Ok(())
    }
    pub(super) fn validate_graph(&self) -> Result<(), Code> {
        let mut used = HashSet::<String>::new();
        if let Some(q) = &self.qat {
            checked(
                !self.controls.contains_key(&q.id) && used.insert(q.id.clone()),
                INVALID_SCHEMA,
            )?;
        }
        if let Some(u)=&self.utilities {checked(!self.controls.contains_key(&u.id) && used.insert(u.id.clone()),INVALID_SCHEMA)?;}
        let mut count = 0usize;
        let mut bytes = 0usize;
        let mut reserve = |id: &str, sz: usize, allow_legacy_anon: bool| -> Result<(), Code> {
            checked(
                key_ok(id)
                    && (allow_legacy_anon || !id.starts_with(ANON))
                    && !self.controls.contains_key(id)
                    && used.insert(id.into()),
                INVALID_SCHEMA,
            )?;
            count += 1;
            bytes = bytes.checked_add(sz).ok_or(OUT_OF_RANGE)?;
            checked(
                count <= MAX_ITEMS && bytes <= 4 * MAX_XML_BYTES,
                OUT_OF_RANGE,
            )
        };
        if let Some(u)=&self.utilities {
            let mut targets=HashSet::new();
            for item in u.items.iter(){
                reserve(&item.id,item.id.len()+item.command_id.len(),false)?;
                let c=self.controls.get(&item.command_id).ok_or(UNKNOWN_CONTROL)?;
                checked(qat_kind(c.kind) && targets.insert(&item.command_id),INVALID_SCHEMA)?;
            }
        }
        for c in self.controls.values() {
            for e in &c.items {
                reserve(&e.id, 0, true)?;
            }
            if let Some(co) = &c.collection {
                for g in co.groups.iter() {
                    reserve(&g.id, g.id.len() + g.label.len(), false)?;
                }
                for e in co.entries.iter() {
                    reserve(
                        &e.id,
                        e.id.len()
                            + e.label.len()
                            + e.tag.len()
                            + e.resource_ref.as_ref().map_or(0, String::len),
                        false,
                    )?;
                }
            }
        }
        if let Some(q) = &self.qat {
            let mut targets = HashSet::new();
            for e in &q.items {
                reserve(&e.id, e.id.len() + e.command_id.len(), false)?;
                let target = self.controls.get(&e.command_id).ok_or(UNKNOWN_CONTROL)?;
                checked(
                    qat_kind(target.kind) && targets.insert(&e.command_id),
                    INVALID_SCHEMA,
                )?;
            }
        }
        Ok(())
    }
    pub(crate) fn target_available(&self, id: &str) -> bool {
        self.controls.get(id).is_some_and(|c| qat_kind(c.kind))
            && self.ancestors_allow(id, |c| c.enabled && c.visible)
    }
    pub(crate) fn can_qat_invoke(&self, pin: &str) -> bool {
        if self.backstage.as_ref().is_some_and(|b| b.open) {
            return false;
        }
        self.qat
            .as_ref()
            .filter(|q| q.visible)
            .and_then(|q| q.items.iter().find(|x| x.id == pin))
            .is_some_and(|e| e.pinned && self.target_available(&e.command_id))
    }
    pub(crate) fn chrome_input(&self, a: ChromeAction) -> Result<Gesture, Code> {
        let mut next = self.clone();
        let (source, id, action, cb, mut ext) = match a {
            ChromeAction::UtilityInvoke{item_id,in_file} => return self.invoke_utility(&item_id,in_file),
            ChromeAction::QatInvoke { item_id } => {
                checked(self.can_qat_invoke(&item_id), STALE)?;
                let q = self.qat.as_ref().ok_or(STALE)?;
                let pin = q.items.iter().find(|x| x.id == item_id).ok_or(STALE)?;
                let (new, mut event) = self.activate_routed(&pin.command_id, None, true)?;
                event["source"] = json!("qat");
                event["source_id"] = json!(item_id);
                event["phase"] = json!("commit");
                return Ok(Some((
                    (new.revision != self.revision).then_some(new),
                    "ribbon_action",
                    event,
                )));
            }
            ChromeAction::BackstageRecent { page_id, item_id } => {
                let b = self.backstage.as_ref().ok_or(STALE)?;
                checked(
                    b.open
                        && b.active_page.as_deref() == Some(&page_id)
                        && self.page_available(&page_id),
                    STALE,
                )?;
                let c = &self.controls[&page_id];
                let e = c
                    .collection
                    .as_ref()
                    .and_then(|v| v.item(&item_id))
                    .filter(|e| e.visible && e.enabled)
                    .ok_or(STALE)?;
                return Ok(Some((
                    None,
                    "ribbon_action",
                    json!({"source":"backstage","id":c.id,"kind":c.kind,"tag":c.tag,"item_id":e.id,"item_tag":e.tag,"callback":c.on_action,"on_action":c.on_action,"phase":"commit","generation":self.generation,"revision":self.revision}),
                )));
            }
            ChromeAction::BackstageOpen(open) => {
                let old = self.backstage.as_ref().ok_or(STALE)?;
                checked(
                    self.ancestors_allow(&old.id, |c| c.visible && c.enabled),
                    STALE,
                )?;
                next.normalize_shell(
                    None,
                    Some(BackstagePatch {
                        open: Some(open),
                        ..Default::default()
                    }),
                )?;
                (
                    "backstage",
                    old.id.as_str(),
                    "open",
                    self.controls[&old.id].on_action.as_ref(),
                    json!({}),
                )
            }
            ChromeAction::BackstagePage { id } => {
                let old = self.backstage.as_ref().ok_or(STALE)?;
                checked(old.open && self.page_available(&id), STALE)?;
                next.normalize_shell(
                    None,
                    Some(BackstagePatch {
                        active_page: Some(Some(id)),
                        open: None,
                    }),
                )?;
                (
                    "backstage",
                    old.id.as_str(),
                    "page",
                    self.controls[&old.id].on_action.as_ref(),
                    json!({}),
                )
            }
            action => {
                checked(!self.backstage.as_ref().is_some_and(|b| b.open), STALE)?;
                let q = next.qat.as_mut().filter(|q| q.visible).ok_or(STALE)?;
                let (reason, ext) = match action {
                    ChromeAction::QatPin { item_id, pinned } => {
                        let e = q.items.iter_mut().find(|x| x.id == item_id).ok_or(STALE)?;
                        e.pinned = pinned;
                        ("pin", json!({"source_id":item_id,"pinned":pinned}))
                    }
                    ChromeAction::QatPosition { position } => {
                        q.position = position;
                        ("position", json!({"position":position}))
                    }
                    ChromeAction::QatMove { item_id, before_id } => {
                        let from = q.items.iter().position(|x| x.id == item_id).ok_or(STALE)?;
                        if before_id.as_deref() != Some(&item_id) {
                            let pin = q.items.remove(from);
                            let pos = match before_id.as_deref() {
                                Some(id) => q.items.iter().position(|x| x.id == id).ok_or(STALE)?,
                                None => q.items.len(),
                            };
                            q.items.insert(pos, pin);
                        }
                        ("move", json!({"source_id":item_id,"before_id":before_id}))
                    }
                    _ => return Err(INVALID_SCHEMA),
                };
                let q = self.qat.as_ref().ok_or(STALE)?;
                ("qat", q.id.as_str(), reason, q.on_action.as_ref(), ext)
            }
        };
        if next.backstage == self.backstage && next.qat == self.qat {
            return Ok(None);
        }
        next.revision = next.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        for (k, v) in [
            ("source", json!(source)),
            ("id", json!(id)),
            ("kind", json!(source)),
            (
                "tag",
                json!(self.controls.get(id).map_or("", |c| c.tag.as_str())),
            ),
            ("action", json!(action)),
            ("phase", json!("commit")),
            ("callback", json!(cb)),
            ("generation", json!(self.generation)),
            ("revision", json!(next.revision)),
        ] {
            ext[k] = v;
        }
        if source == "backstage" {
            let b = next.backstage.as_ref().ok_or(STALE)?;
            ext["open"] = json!(b.open);
            ext["active_page"] = json!(b.active_page);
        }
        Ok(Some((Some(next), "ribbon_navigation", ext)))
    }
}
