// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Host-owned compound controls. The view owns focus/hover lifetimes, never a copy of the owner's history.
use super::*;

fn arc_list<S: Serializer, T: Serialize>(v: &Arc<Vec<T>>, s: S) -> Result<S::Ok, S::Error> {
    v.as_ref().serialize(s)
}
pub(super) fn rgb(s: &str) -> Result<String, Code> {
    checked(
        s.len() == 7 && s.starts_with('#') && s.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit),
        INVALID_SCHEMA,
    )?;
    Ok(s.to_ascii_uppercase())
}
fn label(s: &str) -> Result<(), Code> {
    checked(
        text_ok(s, MAX_LABEL) && !s.contains(['\u{2028}', '\u{2029}']),
        INVALID_SCHEMA,
    )
}
fn opt_label(s: Option<&str>) -> Result<Option<String>, Code> {
    s.map(|s| {
        label(s)?;
        checked(!s.is_empty(), INVALID_SCHEMA)?;
        Ok(s.to_owned())
    })
    .transpose()
}
fn uint(s: Option<&str>, default: u16, min: u16, max: u16) -> Result<u16, Code> {
    let n = match s {
        Some(x) => x.parse::<u16>().map_err(|_| OUT_OF_RANGE)?,
        None => default,
    };
    checked((min..=max).contains(&n), OUT_OF_RANGE)?;
    Ok(n)
}
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct CollectionGroup {
    pub(crate) id: String,
    pub(crate) label: String,
}
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct CollectionEntry {
    pub(crate) id: String,
    pub(crate) label: String,
    pub(crate) tag: String,
    pub(crate) group_id: Option<String>,
    pub(crate) visible: bool,
    pub(crate) enabled: bool,
    pub(crate) color: Option<String>,
    pub(crate) resource_ref: Option<String>,
    pub(crate) image_mso: Option<String>,
    pub(crate) icon: Option<RibbonIcon>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct EntryInput {
    id: String,
    label: String,
    #[serde(default)]
    tag: String,
    group_id: Option<String>,
    #[serde(default = "yes")]
    visible: bool,
    #[serde(default = "yes")]
    enabled: bool,
    color: Option<String>,
    resource_ref: Option<String>,
    image_mso: Option<String>,
    icon: Option<IconInput>,
}
impl EntryInput {
    fn xml(n: Node<'_, '_>, ns: Option<&str>, group: Option<&str>) -> Result<Self, Code> {
        check_element(n, ns, |a| {
            matches!(
                a,
                "id" | "label"
                    | "tag"
                    | "visible"
                    | "enabled"
                    | "color"
                    | "resourceRef"
                    | "imageMso"
                    | "imageSvg"
                    | "imageFont"
                    | "imageGlyph"
                    | "imagePng"
            )
        })?;
        checked(!n.children().any(|v| v.is_element()), INVALID_SCHEMA)?;
        Ok(Self {
            id: n.attribute("id").ok_or(INVALID_SCHEMA)?.into(),
            label: n.attribute("label").ok_or(INVALID_SCHEMA)?.into(),
            tag: n.attribute("tag").unwrap_or("").into(),
            group_id: group.map(str::to_owned),
            visible: parse_bool(n.attribute("visible"), true)?,
            enabled: parse_bool(n.attribute("enabled"), true)?,
            color: n.attribute("color").map(str::to_owned),
            resource_ref: n.attribute("resourceRef").map(str::to_owned),
            image_mso: n.attribute("imageMso").map(str::to_owned),
            icon: IconInput::xml(n)?,
        })
    }
    fn build(
        self,
        kind: RibbonKind,
        assets: &mut IconAssets,
        old: Option<&CollectionEntry>,
    ) -> Result<CollectionEntry, Code> {
        let Self {
            id,
            label: caption,
            tag,
            group_id,
            visible,
            enabled,
            color,
            resource_ref,
            image_mso,
            icon,
        } = self;
        checked(
            key_ok(&id) && !id.starts_with(ANON) && group_id.as_deref().is_none_or(key_ok),
            INVALID_SCHEMA,
        )?;
        label(&caption)?;
        label(&tag)?;
        checked(
            image_mso.as_deref().is_none_or(key_ok) && !(image_mso.is_some() && icon.is_some()),
            INVALID_SCHEMA,
        )?;
        checked(
            kind != RibbonKind::ColorPalette || color.is_some(),
            INVALID_SCHEMA,
        )?;
        checked(kind != RibbonKind::Page || color.is_none(), INVALID_SCHEMA)?;
        if matches!(kind, RibbonKind::UndoList | RibbonKind::Page) {
            checked(group_id.is_none(), INVALID_SCHEMA)?;
        }
        let color = color.as_deref().map(rgb).transpose()?;
        let resource_ref = opt_label(resource_ref.as_deref())?;
        let icon = icon
            .map(|v| assets.prepare(v, old.and_then(|e| e.icon.as_ref())))
            .transpose()?;
        Ok(CollectionEntry {
            id,
            label: caption,
            tag,
            group_id,
            visible,
            enabled,
            color,
            resource_ref,
            image_mso,
            icon,
        })
    }
}
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub(crate) struct Collection {
    #[serde(serialize_with = "arc_list")]
    pub(crate) groups: Arc<Vec<CollectionGroup>>,
    #[serde(serialize_with = "arc_list")]
    pub(crate) entries: Arc<Vec<CollectionEntry>>,
    pub(crate) selected_id: Option<String>,
    pub(crate) color: Option<String>,
    pub(crate) automatic: bool,
    pub(crate) default_command: bool,
    pub(crate) no_color: bool,
    pub(crate) none_label: Option<String>,
    pub(crate) none_tooltip: Option<String>,
    pub(crate) columns: u16,
    pub(crate) item_width: u16,
    pub(crate) item_height: u16,
    pub(crate) inline: bool,
    pub(crate) resource_ref: Option<String>,
    pub(crate) menu_resize: String,
    pub(crate) simple_look: bool,
    pub(crate) automatic_label: Option<String>,
    pub(crate) automatic_color: Option<String>,
    pub(crate) automatic_tooltip: Option<String>,
    pub(crate) automatic_top: bool,
    pub(crate) automatic_border: bool,
    pub(crate) other_label: Option<String>,
    pub(crate) other_tooltip: Option<String>,
}
#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
pub(super) struct CollectionPatch {
    #[serde(default, deserialize_with = "present")]
    default_command: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    no_color: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    none_label: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    none_tooltip: Option<Option<String>>,

    #[serde(default, deserialize_with = "present")]
    groups: Option<Vec<CollectionGroup>>,
    #[serde(default, deserialize_with = "present")]
    entries: Option<Vec<EntryInput>>,
    #[serde(default, deserialize_with = "present")]
    selected_id: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    color: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    automatic: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    columns: Option<u16>,
    #[serde(default, deserialize_with = "present")]
    item_width: Option<u16>,
    #[serde(default, deserialize_with = "present")]
    item_height: Option<u16>,
    #[serde(default, deserialize_with = "present")]
    inline: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    resource_ref: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    menu_resize: Option<String>,
    #[serde(default, deserialize_with = "present")]
    simple_look: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    automatic_label: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    automatic_color: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    automatic_tooltip: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    other_label: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    other_tooltip: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    automatic_top: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    automatic_border: Option<bool>,
}
impl CollectionPatch {
    pub(super) fn changes_membership(&self) -> bool {
        self.entries.is_some() || self.groups.is_some()
    }
    pub(super) fn replaces_entries(&self) -> bool {
        self.entries.is_some()
    }
}
impl RibbonKind {
    pub(crate) fn is_compound(self) -> bool {
        matches!(self, Self::ColorPalette | Self::Gallery | Self::UndoList)
    }
}
impl Collection {
    pub(super) fn from_xml(
        b: &mut Builder<'_>,
        k: RibbonKind,
        n: Node<'_, '_>,
        recent: bool,
    ) -> Result<Option<Self>, Code> {
        if !k.is_compound() && !recent {
            return Ok(None);
        }
        let a = |v: &str| n.attribute(v).map(str::to_owned);
        let mut c = Self {
            groups: Arc::default(),
            entries: Arc::default(),
            selected_id: None,
            color: None,
            automatic: false,
            no_color: false,
            default_command: parse_bool(n.attribute("defaultCommand"), false)?,
            none_label: opt_label(n.attribute("noneLabel"))?,
            none_tooltip: opt_label(n.attribute("noneTooltip"))?,
            columns: uint(n.attribute("columns"), 0, 0, 64)?,
            item_width: uint(n.attribute("itemWidth"), 32, 1, 512)?,
            item_height: uint(n.attribute("itemHeight"), 32, 1, 512)?,
            inline: parse_bool(n.attribute("inline"), false)?,
            resource_ref: opt_label(n.attribute("resourceRef"))?,
            menu_resize: a("menuResize").unwrap_or_else(|| "none".into()),
            simple_look: parse_bool(n.attribute("simpleLook"), false)?,
            automatic_label: opt_label(n.attribute("automaticLabel"))?,
            automatic_color: n.attribute("automaticColor").map(rgb).transpose()?,
            automatic_tooltip: opt_label(n.attribute("automaticTooltip"))?,
            automatic_top: parse_bool(n.attribute("automaticTop"), true)?,
            automatic_border: parse_bool(n.attribute("automaticBorder"), false)?,
            other_label: opt_label(n.attribute("otherLabel"))?,
            other_tooltip: opt_label(n.attribute("otherTooltip"))?,
        };
        for x in n.children().filter(Node::is_element) {
            match x.tag_name().name() {
                "item" => {
                    c.xml_item(b, k, x, None)?;
                }
                "itemGroup" => {
                    checked(
                        matches!(k, RibbonKind::Gallery | RibbonKind::ColorPalette),
                        INVALID_SCHEMA,
                    )?;
                    check_element(x, b.namespace, |a| matches!(a, "id" | "label"))?;
                    let id = b.identity(x, false, false)?;
                    let l = x.attribute("label").ok_or(INVALID_SCHEMA)?;
                    label(l)?;
                    checked(b.item_count < MAX_ITEMS, OUT_OF_RANGE)?;
                    b.item_count += 1;
                    Arc::make_mut(&mut c.groups).push(CollectionGroup {
                        id: id.clone(),
                        label: l.into(),
                    });
                    for i in x.children().filter(Node::is_element) {
                        checked(i.tag_name().name() == "item", INVALID_SCHEMA)?;
                        c.xml_item(b, k, i, Some(&id))?;
                    }
                }
                _ => {}
            }
        }
        let sid = a("selectedId");
        let color = a("color");
        let auto = n
            .attribute("automatic")
            .map(|v| parse_bool(Some(v), false))
            .transpose()?;
        let none = n
            .attribute("noColor")
            .map(|v| parse_bool(Some(v), false))
            .transpose()?;
        c.assign(k, sid.map(Some), color.map(Some), auto, none, false)?;
        c.validate(k, true)?;
        Ok(Some(c))
    }
    fn xml_item(
        &mut self,
        b: &mut Builder<'_>,
        k: RibbonKind,
        n: Node<'_, '_>,
        group: Option<&str>,
    ) -> Result<(), Code> {
        checked(b.item_count < MAX_ITEMS, OUT_OF_RANGE)?;
        let input = EntryInput::xml(n, b.namespace, group)?;
        b.identity(n, false, false)?;
        b.item_count += 1;
        Arc::make_mut(&mut self.entries).push(input.build(k, &mut b.assets, None)?);
        Ok(())
    }
    pub(crate) fn item(&self, id: &str) -> Option<&CollectionEntry> {
        self.entries.iter().find(|e| e.id == id)
    }
    fn validate(&self, k: RibbonKind, check_rows: bool) -> Result<(), Code> {
        checked(
            self.columns <= 64
                && (1..=512).contains(&self.item_width)
                && (1..=512).contains(&self.item_height),
            OUT_OF_RANGE,
        )?;
        checked(
            matches!(self.menu_resize.as_str(), "none" | "vertical" | "both"),
            INVALID_SCHEMA,
        )?;
        checked(
            self.automatic_label.is_some() || self.automatic_tooltip.is_none(),
            INVALID_SCHEMA,
        )?;
        checked(
            self.other_label.is_some() || self.other_tooltip.is_none(),
            INVALID_SCHEMA,
        )?;
        checked(
            self.none_label.is_some() || self.none_tooltip.is_none(),
            INVALID_SCHEMA,
        )?;
        checked(
            !self.no_color
                || (k == RibbonKind::ColorPalette
                    && self.none_label.is_some()
                    && !self.automatic
                    && self.color.is_none()
                    && self.selected_id.is_none()),
            INVALID_SCHEMA,
        )?;
        // A scalar owner update shares the previously validated immutable rows.
        // Do not allocate a 4K identity set just to change the current color.
        if check_rows {
            let mut ids = HashSet::new();
            let mut groups = HashSet::new();
            for g in self.groups.iter() {
                checked(
                    key_ok(&g.id) && !g.id.starts_with(ANON) && ids.insert(&g.id),
                    INVALID_SCHEMA,
                )?;
                label(&g.label)?;
                groups.insert(&g.id);
            }
            for e in self.entries.iter() {
                checked(
                    ids.insert(&e.id) && e.group_id.as_ref().is_none_or(|g| groups.contains(g)),
                    INVALID_SCHEMA,
                )?;
            }
        }
        checked(
            !self.automatic || (k == RibbonKind::ColorPalette && self.automatic_label.is_some()),
            INVALID_SCHEMA,
        )
    }
    fn assign(
        &mut self,
        k: RibbonKind,
        sel: Option<Option<String>>,
        color: Option<Option<String>>,
        auto: Option<bool>,
        none: Option<bool>,
        implicit: bool,
    ) -> Result<(), Code> {
        checked(
            usize::from(sel.is_some())
                + usize::from(color.is_some())
                + usize::from(auto.is_some())
                + usize::from(none.is_some())
                <= 1,
            INVALID_SCHEMA,
        )?;
        if let Some(selected) = sel {
            checked(
                matches!(k, RibbonKind::Gallery | RibbonKind::ColorPalette),
                INVALID_SCHEMA,
            )?;
            let child_color = match selected.as_deref() {
                None => None,
                Some(id) => {
                    let e = self.item(id).ok_or(UNKNOWN_CONTROL)?;
                    checked(e.visible && e.enabled, OUT_OF_RANGE)?;
                    e.color.clone()
                }
            };
            self.selected_id = selected;
            self.color = child_color;
            self.automatic = false;
            self.no_color = false;
        } else if let Some(v) = color {
            checked(k == RibbonKind::ColorPalette, INVALID_SCHEMA)?;
            self.color = v.as_deref().map(rgb).transpose()?;
            self.selected_id = None;
            self.automatic = false;
            self.no_color = false;
        } else if let Some(v) = auto {
            checked(k == RibbonKind::ColorPalette, INVALID_SCHEMA)?;
            if v {
                checked(self.automatic_label.is_some(), OUT_OF_RANGE)?;
                self.color = self.automatic_color.clone();
                self.selected_id = None;
                self.no_color = false;
            } else if self.automatic {
                self.color = None;
            }
            self.automatic = v;
        } else if let Some(v) = none {
            checked(k == RibbonKind::ColorPalette, INVALID_SCHEMA)?;
            if v {
                checked(self.none_label.is_some(), OUT_OF_RANGE)?;
                self.color = None;
                self.selected_id = None;
                self.automatic = false;
            }
            self.no_color = v;
        } else if implicit {
            if let Some(id) = self.selected_id.as_deref() {
                if let Some(e) = self.item(id).filter(|e| e.visible && e.enabled) {
                    self.color = e.color.clone();
                } else {
                    self.selected_id = None;
                    self.color = None;
                }
            } else if self.automatic {
                self.automatic = self.automatic_label.is_some();
                self.color = if self.automatic {
                    self.automatic_color.clone()
                } else {
                    None
                };
            } else if self.no_color && self.none_label.is_none() {
                self.no_color = false;
            }
        }
        Ok(())
    }
    pub(super) fn patched(
        &mut self,
        k: RibbonKind,
        p: CollectionPatch,
        assets: &mut IconAssets,
    ) -> Result<(), Code> {
        let check_rows = p.changes_membership();
        let rebind = check_rows
            || p.automatic_label.is_some()
            || p.automatic_color.is_some()
            || p.none_label.is_some();
        let color = k == RibbonKind::ColorPalette;
        let visual = matches!(
            k,
            RibbonKind::ColorPalette | RibbonKind::Gallery | RibbonKind::UndoList
        );
        checked(
            color
                || !(p.no_color.is_some()
                    || p.none_label.is_some()
                    || p.none_tooltip.is_some()
                    || p.color.is_some()
                    || p.automatic.is_some()
                    || p.simple_look.is_some()
                    || p.automatic_label.is_some()
                    || p.automatic_color.is_some()
                    || p.automatic_tooltip.is_some()
                    || p.other_label.is_some()
                    || p.other_tooltip.is_some()
                    || p.automatic_top.is_some()
                    || p.automatic_border.is_some()),
            INVALID_SCHEMA,
        )?;
        checked(
            visual
                || !(p.default_command.is_some()
                    || p.columns.is_some()
                    || p.item_width.is_some()
                    || p.item_height.is_some()
                    || p.inline.is_some()
                    || p.menu_resize.is_some()
                    || p.resource_ref.is_some()),
            INVALID_SCHEMA,
        )?;
        if let Some(gs) = p.groups {
            checked(
                matches!(k, RibbonKind::Gallery | RibbonKind::ColorPalette),
                INVALID_SCHEMA,
            )?;
            checked(gs.len() <= MAX_ITEMS, OUT_OF_RANGE)?;
            self.groups = Arc::new(gs);
        }
        if let Some(es) = p.entries {
            checked(es.len() <= MAX_ITEMS, OUT_OF_RANGE)?;
            let old: BTreeMap<&str, &CollectionEntry> =
                self.entries.iter().map(|e| (e.id.as_str(), e)).collect();
            let mut out = Vec::with_capacity(es.len());
            for e in es {
                let prev = old.get(e.id.as_str()).copied();
                out.push(e.build(k, assets, prev)?);
            }
            self.entries = Arc::new(out);
        }
        if let Some(v) = p.none_label {
            self.none_label = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.none_tooltip {
            self.none_tooltip = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.default_command {
            self.default_command = v;
        }
        if let Some(v) = p.columns {
            self.columns = v;
        }
        if let Some(v) = p.item_width {
            self.item_width = v;
        }
        if let Some(v) = p.item_height {
            self.item_height = v;
        }
        if let Some(v) = p.inline {
            self.inline = v;
        }
        if let Some(v) = p.menu_resize {
            self.menu_resize = v;
        }
        if let Some(v) = p.resource_ref {
            self.resource_ref = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.automatic_label {
            self.automatic_label = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.automatic_color {
            self.automatic_color = v.as_deref().map(rgb).transpose()?;
        }
        if let Some(v) = p.automatic_tooltip {
            self.automatic_tooltip = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.other_label {
            self.other_label = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.other_tooltip {
            self.other_tooltip = opt_label(v.as_deref())?;
        }
        if let Some(v) = p.automatic_top {
            self.automatic_top = v;
        }
        if let Some(v) = p.automatic_border {
            self.automatic_border = v;
        }
        if let Some(v) = p.simple_look {
            self.simple_look = v;
        }
        self.assign(k, p.selected_id, p.color, p.automatic, p.no_color, rebind)?;
        self.validate(k, check_rows)
    }
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum CompoundChoice {
    Item(String),
    Color(String),
    Automatic,
    NoColor,
    Other,
    ApplyCurrent,
    Clear,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum CompoundPhase {
    Preview,
    Cancel,
    Commit,
}
pub(super) type Gesture = Option<(Option<RibbonModel>, &'static str, Value)>;

/// A borrowed prefix makes eligibility checks free of allocation even for long Undo history.
#[derive(Default)]
struct Resolved<'a> {
    entry: Option<&'a CollectionEntry>,
    color: Option<String>,
    automatic: bool,
    no_color: bool,
    undo: &'a [CollectionEntry],
}
fn through<'a>(v: &'a Collection, id: &str) -> Result<&'a [CollectionEntry], Code> {
    for (i, e) in v.entries.iter().enumerate() {
        checked(e.visible && e.enabled, STALE)?;
        if e.id == id {
            return Ok(&v.entries[..=i]);
        }
    }
    Err(STALE)
}
impl RibbonModel {
    pub(crate) fn undo_prefix<'a>(
        &'a self,
        id: &str,
        cutoff: &str,
    ) -> Result<&'a [CollectionEntry], Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind == RibbonKind::UndoList, INVALID_SCHEMA)?;
        checked(self.can_activate(id), STALE)?;
        let col = c.collection.as_ref().ok_or(INVALID_SCHEMA)?;
        through(col, cutoff)
    }
    pub(crate) fn can_choose(&self, id: &str, a: &CompoundChoice) -> bool {
        self.resolve_choice(id, a).is_ok()
    }
    fn resolve_choice<'a>(
        &'a self,
        id: &str,
        a: &CompoundChoice,
    ) -> Result<(&'a RibbonControl, Resolved<'a>), Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind.is_compound(), INVALID_SCHEMA)?;
        checked(self.can_activate(id), STALE)?;
        let co = c.collection.as_ref().ok_or(INVALID_SCHEMA)?;
        let bound = |id: &str| co.item(id).filter(|e| e.visible && e.enabled).ok_or(STALE);
        let mut v = Resolved::default();
        match a {
            CompoundChoice::Item(key) => {
                let e = bound(key)?;
                v.entry = Some(e);
                v.color = e.color.clone();
                if c.kind == RibbonKind::UndoList {
                    v.undo = self.undo_prefix(id, key)?;
                }
            }
            CompoundChoice::Color(x) => {
                checked(
                    c.kind == RibbonKind::ColorPalette && co.other_label.is_some(),
                    STALE,
                )?;
                v.color = Some(rgb(x)?);
            }
            CompoundChoice::Automatic => {
                checked(
                    c.kind == RibbonKind::ColorPalette && co.automatic_label.is_some(),
                    STALE,
                )?;
                v.color = co.automatic_color.clone();
                v.automatic = true;
            }
            CompoundChoice::NoColor => {
                checked(
                    c.kind == RibbonKind::ColorPalette && co.none_label.is_some(),
                    STALE,
                )?;
                v.no_color = true;
            }
            CompoundChoice::Other => {
                checked(
                    c.kind == RibbonKind::ColorPalette && co.other_label.is_some(),
                    STALE,
                )?;
            }
            CompoundChoice::ApplyCurrent => {
                checked(co.default_command, STALE)?;
                match c.kind {
                    RibbonKind::ColorPalette => {
                        checked(co.automatic || co.no_color || co.color.is_some(), STALE)?;
                        v.entry = co.selected_id.as_deref().map(bound).transpose()?;
                        v.automatic = co.automatic;
                        v.no_color = co.no_color;
                        v.color = co.color.clone();
                    }
                    RibbonKind::Gallery => {
                        let e = bound(co.selected_id.as_deref().ok_or(STALE)?)?;
                        v.entry = Some(e);
                        v.color = e.color.clone();
                    }
                    RibbonKind::UndoList => {
                        let e = co
                            .entries
                            .first()
                            .filter(|e| e.visible && e.enabled)
                            .ok_or(STALE)?;
                        v.entry = Some(e);
                        v.undo = &co.entries[..1];
                    }
                    _ => return Err(INVALID_SCHEMA),
                }
            }
            CompoundChoice::Clear => return Err(INVALID_SCHEMA),
        }
        Ok((c.as_ref(), v))
    }
    pub(crate) fn compound_input(
        &self,
        id: &str,
        a: CompoundChoice,
        p: CompoundPhase,
    ) -> Result<Gesture, Code> {
        let (c, v) = if p == CompoundPhase::Cancel {
            let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
            checked(
                c.kind.is_compound() && a == CompoundChoice::Clear,
                INVALID_SCHEMA,
            )?;
            checked(self.can_activate(id), STALE)?;
            (c.as_ref(), Resolved::default())
        } else {
            self.resolve_choice(id, &a)?
        };
        let preview = p != CompoundPhase::Commit;
        if preview && c.on_preview.is_none() {
            return Ok(None);
        }
        let item = v.entry.map(|v| v.id.clone());
        let other = a == CompoundChoice::Other;
        let primary = a == CompoundChoice::ApplyCurrent;
        if (other || primary) && preview {
            return Ok(None);
        }
        let mut next = None;
        if !preview && !other && !primary {
            if c.kind == RibbonKind::UndoList {
                // Retire this cutoff gesture. The history entries and document are owned by Delphi.
                let mut m = self.clone();
                m.revision = m.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
                next = Some(m);
            } else {
                let old = c.collection.as_ref().ok_or(INVALID_SCHEMA)?;
                if old.selected_id == item
                    && old.color == v.color
                    && old.automatic == v.automatic
                    && old.no_color == v.no_color
                {
                    return Ok(None);
                }
                let mut n = c.clone();
                let col = n.collection.as_mut().ok_or(INVALID_SCHEMA)?;
                col.selected_id = item.clone();
                col.color = v.color.clone();
                col.automatic = v.automatic;
                col.no_color = v.no_color;
                let mut m = self.clone();
                m.revision = m.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
                Arc::make_mut(&mut m.controls).insert(id.into(), Arc::new(n));
                next = Some(m);
            }
        }
        let event = if preview {
            "ribbon_preview"
        } else if other || primary || c.kind == RibbonKind::UndoList {
            "ribbon_action"
        } else {
            "ribbon_change"
        };
        let cb = if preview { &c.on_preview } else { &c.on_action };
        let phase = match p {
            CompoundPhase::Preview => "preview",
            CompoundPhase::Cancel => "cancel",
            CompoundPhase::Commit if other => "request",
            _ => "commit",
        };
        let ids = v.undo.iter().map(|e| e.id.as_str()).collect::<Vec<_>>();
        let mut j = json!({"id":id,"kind":c.kind,"tag":c.tag,"source":"control","phase":phase,"callback":cb,"on_action":c.on_action,"on_preview":c.on_preview,"generation":self.generation,"revision":next.as_ref().map_or(self.revision,|n|n.revision),"item_id":item,"item_tag":v.entry.map(|e|e.tag.as_str()),"color":v.color,"automatic":v.automatic,"no_color":v.no_color,"undo_ids":ids,"count":ids.len()});
        if other {
            j["action"] = json!("other_color");
        } else if primary {
            j["action"] = json!("apply_current");
        } else if v.no_color {
            j["action"] = json!("no_color");
        }
        Ok(Some((next, event, j)))
    }
}
