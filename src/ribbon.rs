// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Owned, versioned subset of Office customUI. All source strings are copied at import.
//! No XML node, foreign closure, UI element or Delphi object survives the parse.
//! Owner patches and user actions run through the same authoritative host queue.
use std::collections::{BTreeMap, HashSet};
use std::sync::Arc;

use roxmltree::{Document, Node, ParsingOptions};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use serde_json::{json, Value};

use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL};

#[path = "ribbon_icon.rs"]
mod icon;
pub(crate) use icon::{RibbonIcon, IconAssets, IconInput};
#[path = "ribbon_toggle.rs"]
mod toggle;
pub(crate) use toggle::TogglePresentation;
#[path = "ribbon_date.rs"]
mod date;
pub(crate) use date::{DateCommitIntent, RibbonDate, locale_ok as date_locale_ok};
#[path = "ribbon_values.rs"]
mod values;
pub(crate) use values::Values;
#[path = "ribbon_editors.rs"]
mod editors;
pub(crate) use editors::RibbonEdit;
pub(crate) use editors::FontCatalog;
#[path = "ribbon_search_box.rs"]
mod search_box;
pub(crate) use search_box::{SearchBox, SearchGlyph, SearchValueState, SearchLocalIntent, SearchSubmitTrigger};
#[path = "ribbon_compound.rs"]
mod compound;
pub(crate) use compound::{Collection, CollectionEntry, CompoundChoice, CompoundPhase};
#[path = "ribbon_utilities.rs"]
mod utilities;
pub(crate) use utilities::RibbonUtilities;
#[path = "ribbon_chrome.rs"]
mod chrome;
pub(crate) use chrome::{ChromeAction, QatPosition, RibbonQat, RibbonBackstage};
#[path="ribbon_menu_subtree.rs"]
pub(crate) mod owner_menu;


pub(crate) const MAX_XML_BYTES: usize = 1024 * 1024;
const MAX_CONTROLS: usize = 4096;
const MAX_ITEMS: usize = 4096;
const MAX_DEPTH: usize = 32;
const MAX_LABEL: usize = 2048;
const MAX_ID: usize = 256;
const ANON: &str = "__rune_anon_";
const NS_2006: &str = "http://schemas.microsoft.com/office/2006/01/customui";
const NS_2009: &str = "http://schemas.microsoft.com/office/2009/07/customui";
const NS_PROPOSAL: &str = "http://microsoft.com";

#[derive(Clone, Copy, PartialEq, Eq, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum RibbonKind {
    Tab,
    Group,
    Button,
    ToggleButton,
    DropDown,
    Menu,
    SplitButton,
    Separator,
    MenuSeparator,
    Label,
    Slider,
    Progress,
    Hyperlink,
    EditBox,
    SearchBox,
    ComboBox,
    SpinBox,
    FontComboBox,
    DateField,
    ColorPalette, Gallery, UndoList, Backstage, Page, ContextGroup,
}

impl RibbonKind {
    fn from_xml(s: &str) -> Option<Self> {
        use RibbonKind::*;
        Some(match s {
            "tab" => Tab,
            "group" => Group,
            "button" => Button,
            "toggleButton" | "checkBox" => ToggleButton,
            "dropDown" => DropDown,
            "menu" => Menu,
            "splitButton" => SplitButton,
            "separator" => Separator,
            "menuSeparator" => MenuSeparator,
            "label" | "labelControl" => Label,
            "slider" => Slider,
            "progress" => Progress,
            "hyperlink" => Hyperlink,
            "editBox" => EditBox,
            "searchBox" => SearchBox,
            "comboBox" => ComboBox,
            "spinBox" => SpinBox,
            "fontComboBox" => FontComboBox,
            "dateField" => DateField,
            "colorPalette" => ColorPalette, "gallery" => Gallery, "undoList" => UndoList,
            "backstage" => Backstage, "page" => Page, "contextGroup" => ContextGroup,
            _ => return None,
        })
    }

    fn accepts(self, other: Self) -> bool {
        use RibbonKind::*;
        match self {
            Tab => other == Group,
            ContextGroup => other == Tab,
            Backstage => other == Page,
            Page => matches!(other, Group | Button | ToggleButton | Menu | SplitButton | Separator | MenuSeparator | Label | Hyperlink),
            Gallery => matches!(other, Button | ToggleButton | Menu | Separator | MenuSeparator | Hyperlink),
            Group => matches!(
                other,
                Button | ToggleButton | DropDown | Menu | SplitButton | Separator | Label | Slider | Progress | Hyperlink | EditBox | SearchBox | ComboBox | SpinBox | FontComboBox | DateField | ColorPalette | Gallery | UndoList
            ),
            Menu => matches!(
                other,
                Button | ToggleButton | DropDown | Menu | SplitButton | MenuSeparator | Separator | Label | Hyperlink
            ),
            SplitButton => matches!(other, Button | ToggleButton | Menu),
            _ => false,
        }
    }

    pub(crate) fn passive(self) -> bool { matches!(self, Self::Label | Self::Progress) }

    fn is_action(self) -> bool {
        matches!(self, Self::Button | Self::ToggleButton | Self::DropDown | Self::Slider | Self::Hyperlink)
    }
}

fn yes() -> bool {
    true
}

#[derive(Clone, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct RibbonItem {
    pub(crate) id: String,
    pub(crate) label: String,
    #[serde(default = "yes")]
    pub(crate) enabled: bool,
    #[serde(default = "yes")]
    pub(crate) visible: bool,
}

/// Optional large-command caption preference. The default keeps the
/// legacy single-line renderer and is omitted from readback.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum LargeLabelLayout {
    #[default]
    SingleLine,
    Wrap,
}
impl LargeLabelLayout {
    fn is_single_line(&self) -> bool { *self == Self::SingleLine }
    fn from_xml(value: Option<&str>) -> Result<Self, Code> {
        match value {
            None | Some("singleLine") => Ok(Self::SingleLine),
            Some("wrap") => Ok(Self::Wrap),
            _ => Err(INVALID_SCHEMA),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct RibbonControl {
    pub(crate) collection: Option<Collection>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(crate) search_box: Option<SearchBox>,
    pub(crate) accent: Option<String>,
    pub(crate) recent: bool,
    pub(crate) recent_width: u16,
    pub(crate) recent_label: Option<String>,
    pub(crate) id: String,
    pub(crate) kind: RibbonKind,
    pub(crate) parent: Option<String>,
    pub(crate) children: Vec<String>,
    pub(crate) label: String,
    pub(crate) tag: String,
    pub(crate) keytip: String,
    #[serde(skip)]
    pub(crate) inferred_keytip: bool,
    pub(crate) image_mso: Option<String>,
    pub(crate) icon: Option<RibbonIcon>,
    pub(crate) size: String,
    #[serde(skip_serializing_if = "LargeLabelLayout::is_single_line")]
    pub(crate) large_label_layout: LargeLabelLayout,
    #[serde(skip_serializing_if = "TogglePresentation::is_button")]
    pub(crate) toggle_presentation: TogglePresentation,
    pub(crate) visible: bool,
    pub(crate) enabled: bool,
    pub(crate) pressed: bool,
    pub(crate) items: Vec<RibbonItem>,
    pub(crate) selected_index: Option<usize>,
    pub(crate) on_action: Option<String>,
    pub(crate) get_label: Option<String>,
    pub(crate) get_visible: Option<String>,
    pub(crate) get_enabled: Option<String>,
    pub(crate) get_pressed: Option<String>,
    pub(crate) get_item_count: Option<String>,
    pub(crate) get_item_label: Option<String>,
    pub(crate) get_selected_item_index: Option<String>,
    #[serde(flatten)]
    pub(crate) values: Values,
}

type ControlMap = BTreeMap<String, Arc<RibbonControl>>;
fn serialize_controls<S: Serializer>(v: &ControlMap, s: S) -> Result<S::Ok, S::Error> {
    s.collect_map(v.iter().map(|(id, c)| (id, c.as_ref())))
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct RibbonModel {
    pub(crate) utilities: Option<RibbonUtilities>,
    pub(crate) qat: Option<RibbonQat>,
    pub(crate) backstage: Option<RibbonBackstage>,
    pub(crate) context_groups: Vec<String>,
    pub(crate) commands: Vec<String>,
    pub(crate) generation: u64,
    pub(crate) revision: u64,
    pub(crate) active_tab: Option<String>,
    pub(crate) tabs: Vec<String>,
    #[serde(flatten)]
    pub(crate) fonts: FontCatalog,
    #[serde(skip)]
    text_bytes: usize,
    #[serde(serialize_with = "serialize_controls")]
    pub(crate) controls: Arc<ControlMap>,
}

#[cfg(test)]
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum RibbonAction {
    SelectTab { id: String },
    Activate { id: String },
    SelectItem { id: String, item_id: String },
}

fn checked(ok: bool, code: Code) -> Result<(), Code> {
    if ok {
        Ok(())
    } else {
        Err(code)
    }
}

fn text_ok(v: &str, max: usize) -> bool {
    v.len() <= max && !v.chars().any(|c| c.is_control())
}

fn key_ok(v: &str) -> bool {
    !v.is_empty()
        && v.len() <= MAX_ID
        && v.chars()
            .all(|c| c.is_alphanumeric() || matches!(c, '_' | '-' | '.' | ':'))
}

fn infer_keytip(label: &str) -> String {
    label
        .chars()
        .find(|c| c.is_alphanumeric())
        .map(|c| c.to_uppercase().collect())
        .unwrap_or_default()
}

fn keytip_ok(v: &str) -> bool {
    v.chars().count() <= 3 && v.chars().all(char::is_alphanumeric)
}

fn parse_bool(v: Option<&str>, default: bool) -> Result<bool, Code> {
    match v {
        None => Ok(default),
        Some("true" | "1") => Ok(true),
        Some("false" | "0") => Ok(false),
        _ => Err(INVALID_SCHEMA),
    }
}

// roxmltree permits an empty DTD even when DTDs are disabled. Keep the entire
// DTD surface outside our dialect, without rejecting DOCTYPE text in comments.
fn check_prolog(xml: &str) -> Result<(), Code> {
    let mut rest = xml.trim_start_matches('\u{feff}');
    loop {
        rest = rest.trim_start_matches([' ', '\n', '\r', '\t']);
        if let Some(decl) = rest
            .strip_prefix("<?xml")
            .filter(|d| d.starts_with([' ', '\n', '\r', '\t']))
        {
            let (body, tail) = decl.split_once("?>").ok_or(INVALID_SCHEMA)?;
            if let Some((_, attr)) = body.split_once("encoding") {
                let value = attr
                    .trim_start()
                    .strip_prefix('=')
                    .ok_or(INVALID_SCHEMA)?
                    .trim_start();
                let quote = value.chars().next().ok_or(INVALID_SCHEMA)?;
                checked(matches!(quote, '\'' | '"'), INVALID_SCHEMA)?;
                let encoding = value[1..].split_once(quote).ok_or(INVALID_SCHEMA)?.0;
                checked(encoding.eq_ignore_ascii_case("utf-8"), INVALID_SCHEMA)?;
            }
            rest = tail;
        } else if let Some(after) = rest.strip_prefix("<!--") {
            rest = after.split_once("-->").ok_or(INVALID_SCHEMA)?.1;
        } else if let Some(after) = rest.strip_prefix("<?") {
            rest = after.split_once("?>").ok_or(INVALID_SCHEMA)?.1;
        } else {
            return checked(!rest.starts_with("<!DOCTYPE"), INVALID_SCHEMA);
        }
    }
}

fn check_element(
    node: Node<'_, '_>,
    ns: Option<&str>,
    allowed: impl Fn(&str) -> bool,
) -> Result<(), Code> {
    checked(
        node.tag_name().namespace() == ns
            && node
                .attributes()
                .all(|a| a.namespace().is_none() && allowed(a.name())),
        INVALID_SCHEMA,
    )?;
    checked(
        node.children().all(|c| {
            c.is_element()
                || c.is_comment()
                || (c.is_text()
                    && c.text()
                        .is_none_or(|t| t.chars().all(|ch| matches!(ch, ' ' | '\t' | '\r' | '\n'))))
        }),
        INVALID_SCHEMA,
    )
}

fn only_child<'a, 'i>(node: Node<'a, 'i>, name: &str) -> Result<Node<'a, 'i>, Code> {
    let mut children = node.children().filter(|n| n.is_element());
    let child = children.next().ok_or(INVALID_SCHEMA)?;
    checked(
        child.tag_name().name() == name && children.next().is_none(),
        INVALID_SCHEMA,
    )?;
    Ok(child)
}

fn allowed_attr(kind: RibbonKind, a: &str) -> bool {
    if kind == RibbonKind::SearchBox { return search_box::SearchBox::allowed_attr(a); }
    if chrome::surface_attrs(kind, a) { return true; }
    use RibbonKind::*;
    match a {
        "id" | "label" | "tag" | "tooltip" | "visible" | "enabled" | "getLabel" | "getVisible"
        | "getEnabled" => true,
        "idMso" => kind == Tab,
        "keytip" => !kind.passive(),
        "imageMso" => !kind.is_editor() && !matches!(kind, Separator | MenuSeparator | Label | Slider | Progress | Hyperlink),
        "min" | "max" | "value" | "getValue" => matches!(kind, Slider | Progress | SpinBox),
        "step" => matches!(kind, Slider | SpinBox),
        "zoomButtons" | "onPreview" => kind == Slider,
        "width" | "onChange" => kind.is_editor(),
        "maxLength" | "text" | "getText" => kind.is_text_editor(),
        "editable" | "selectedId" => kind == ComboBox,
        "dateValue" | "dateMin" | "dateMax" | "dateToday" | "dateLocale"
        | "getDateValue" | "allowEmpty" | "readOnly" | "showToday" | "sourceOwned" => kind == DateField,
        "indeterminate" | "getIndeterminate" => kind == Progress,
        "href" => kind == Hyperlink,
        "imageFont" | "imageGlyph" | "imageSvg" | "imagePng" => {
            matches!(kind, Button | ToggleButton | Menu | SplitButton | DropDown | ColorPalette | Gallery | UndoList)
        }
        "size" => matches!(kind, Button | ToggleButton | Menu | SplitButton | ColorPalette | Gallery | UndoList),
        "largeLabelLayout" => matches!(kind, Button | ToggleButton | Menu | SplitButton),
        "togglePresentation" => kind == ToggleButton,
        "onAction" => kind.is_action() || kind == Tab,
        "pressed" | "getPressed" => kind == ToggleButton,
        "getItemCount" | "getItemLabel" | "getSelectedItemIndex" => matches!(kind, DropDown | ComboBox),
        _ => false,
    }
}

struct Builder<'a> {
    namespace: Option<&'a str>,
    controls: ControlMap,
    ids: HashSet<String>,
    item_count: usize,
    anon: usize,
    assets: IconAssets,
}

impl Builder<'_> {
    fn identity(&mut self, node: Node<'_, '_>, anonymous: bool, tab: bool) -> Result<String, Code> {
        let custom = node.attribute("id");
        let mso = node.attribute("idMso");
        checked(mso.is_none() || (tab && custom.is_none()), INVALID_SCHEMA)?;
        let id = match custom.or(mso) {
            Some(s) if key_ok(s) && !s.starts_with(ANON) => s.into(),
            None if anonymous => {
                self.anon += 1;
                format!("{ANON}{}", self.anon)
            }
            _ => return Err(INVALID_SCHEMA),
        };
        checked(self.ids.insert(id.clone()), INVALID_SCHEMA)?;
        Ok(id)
    }

    fn item(&mut self, node: Node<'_, '_>) -> Result<RibbonItem, Code> {
        checked(self.item_count < MAX_ITEMS, OUT_OF_RANGE)?;
        check_element(node, self.namespace, |a| {
            matches!(a, "id" | "label" | "visible" | "enabled")
        })?;
        checked(!node.children().any(|n| n.is_element()), INVALID_SCHEMA)?;
        let id = self.identity(node, true, false)?;
        let label = node.attribute("label").ok_or(INVALID_SCHEMA)?;
        checked(text_ok(label, MAX_LABEL), INVALID_SCHEMA)?;
        self.item_count += 1;
        Ok(RibbonItem {
            id,
            label: label.to_owned(),
            visible: parse_bool(node.attribute("visible"), true)?,
            enabled: parse_bool(node.attribute("enabled"), true)?,
        })
    }

    fn control(
        &mut self,
        node: Node<'_, '_>,
        parent: Option<&str>,
        parent_kind: Option<RibbonKind>,
        depth: usize,
    ) -> Result<String, Code> {
        checked(
            depth <= MAX_DEPTH && self.ids.len() - self.item_count < MAX_CONTROLS,
            OUT_OF_RANGE,
        )?;
        let kind = RibbonKind::from_xml(node.tag_name().name()).ok_or(INVALID_SCHEMA)?;
        checked(
            parent_kind.map_or(matches!(kind, RibbonKind::Tab|RibbonKind::ContextGroup|RibbonKind::Backstage), |p| p.accepts(kind)),
            INVALID_SCHEMA,
        )?;
        check_element(node, self.namespace, |a| allowed_attr(kind, a))?;
        let id = self.identity(
            node,
            matches!(kind, RibbonKind::Separator | RibbonKind::MenuSeparator),
            kind == RibbonKind::Tab,
        )?;
        let label = node.attribute("label").unwrap_or(&id);
        let tag = node.attribute("tag").unwrap_or("");
        let image = node.attribute("imageMso");
        let custom = IconInput::xml(node)?;
        checked(image.is_none() || custom.is_none(), INVALID_SCHEMA)?;
        let size = node.attribute("size").unwrap_or("normal");
        let large_label_layout = LargeLabelLayout::from_xml(node.attribute("largeLabelLayout"))?;
        let toggle_presentation = TogglePresentation::from_xml(node.tag_name().name(),node.attribute("togglePresentation"))?;
        let keytip = match node.attribute("keytip") {
            Some(k) => {
                let key = k.to_uppercase();
                checked(!key.is_empty() && keytip_ok(&key), INVALID_SCHEMA)?;
                key
            }
            None if kind.passive() => String::new(),
            None => infer_keytip(label),
        };
        checked(
            text_ok(label, MAX_LABEL)
                && text_ok(tag, MAX_LABEL)
                && image.is_none_or(key_ok)
                && matches!(size, "small" | "normal" | "large"),
            INVALID_SCHEMA,
        )?;
        let callback = |name| -> Result<Option<String>, Code> {
            let v = node.attribute(name);
            checked(v.is_none_or(key_ok), INVALID_SCHEMA)?;
            Ok(v.map(str::to_owned))
        };
        let (accent, recent, recent_width, recent_label) = chrome::page_meta(kind,node)?;
        let collection = Collection::from_xml(self,kind,node,recent)?;
        let search_box = if kind == RibbonKind::SearchBox {
            Some(SearchBox::from_xml(node,self.namespace,&mut self.assets)?)
        } else { None };
        let mut c = RibbonControl {
            accent, recent, recent_width, recent_label, collection, search_box,
            id: id.clone(),
            kind,
            parent: parent.map(str::to_owned),
            children: vec![],
            label: label.to_owned(),
            tag: tag.to_owned(),
            keytip,
            inferred_keytip: !kind.passive() && node.attribute("keytip").is_none(),
            image_mso: image.map(str::to_owned),
            icon: custom
                .map(|icon| self.assets.prepare(icon, None))
                .transpose()?,
            size: size.into(),
            large_label_layout,
            toggle_presentation,
            visible: parse_bool(node.attribute("visible"), kind != RibbonKind::ContextGroup)?,
            enabled: parse_bool(node.attribute("enabled"), true)?,
            pressed: parse_bool(node.attribute("pressed"), false)?,
            items: vec![],
            selected_index: None,
            on_action: callback("onAction")?,
            get_label: callback("getLabel")?,
            get_visible: callback("getVisible")?,
            get_enabled: callback("getEnabled")?,
            get_pressed: callback("getPressed")?,
            get_item_count: callback("getItemCount")?,
            get_item_label: callback("getItemLabel")?,
            get_selected_item_index: callback("getSelectedItemIndex")?,
            values: Values::from_xml(kind, node)?,
        };
        for child in node.children().filter(Node::is_element) {
            // The strict SearchBox parser consumed exactly its two internal glyphs.
            // They are not generic Ribbon controls or public action IDs.
            if kind == RibbonKind::SearchBox { continue; }
            if (kind.is_compound() || (kind == RibbonKind::Page && recent))
                && matches!(child.tag_name().name(), "item"|"itemGroup") { continue; }
            if matches!(kind, RibbonKind::DropDown | RibbonKind::ComboBox) && child.tag_name().name() == "item" {
                c.items.push(self.item(child)?);
            } else {
                c.children
                    .push(self.control(child, Some(&id), Some(kind), depth + 1)?);
            }
        }
        if kind == RibbonKind::SplitButton {
            checked(
                c.children.len() == 2
                    && matches!(
                        self.controls[&c.children[0]].kind,
                        RibbonKind::Button | RibbonKind::ToggleButton
                    )
                    && self.controls[&c.children[1]].kind == RibbonKind::Menu,
                INVALID_SCHEMA,
            )?;
        }
        if matches!(kind, RibbonKind::DropDown | RibbonKind::ComboBox) {
            checked(
                c.get_item_count.is_some() == c.get_item_label.is_some()
                    && (c.items.is_empty() || c.get_item_count.is_none()),
                INVALID_SCHEMA,
            )?;
            c.check_combo_options()?;
            if kind == RibbonKind::DropDown {
                c.selected_index = c.items.iter().position(|i| i.visible && i.enabled);
            } else if let Some(key) = node.attribute("selectedId") {
                let idx = c.items.iter().position(|i| i.id == key).ok_or(UNKNOWN_CONTROL)?;
                c.set_combo_choice(Some(idx))?;
            }
        }
        c.toggle_presentation.validate(&c, parent_kind)?;
        self.controls.insert(id.clone(), Arc::new(c));
        Ok(id)
    }
}

// An Option<Option<T>> with a custom deserializer distinguishes JSON null from
// omission. For ordinary properties, an explicit null is a schema error.
fn present<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<Option<T>, D::Error> {
    Ok(Some(T::deserialize(d)?))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Patch {
    #[serde(default, deserialize_with = "present")]
    utilities: Option<utilities::UtilitiesPatch>,
    #[serde(default, deserialize_with = "present")]
    qat: Option<chrome::QatPatch>,
    #[serde(default, deserialize_with = "present")]
    backstage: Option<chrome::BackstagePatch>,
    #[serde(default, deserialize_with = "present")]
    generation: Option<u64>,
    #[serde(default, deserialize_with = "present")]
    revision: Option<u64>,
    #[serde(default, deserialize_with = "present")]
    active_tab: Option<String>,
    #[serde(default)]
    controls: Vec<ControlPatch>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ControlPatch {
    #[serde(default, deserialize_with = "present")]
    collection: Option<compound::CollectionPatch>,
    #[serde(default, deserialize_with = "present")]
    search_box: Option<search_box::SearchBoxPatch>,
    #[serde(default, deserialize_with = "present")]
    accent: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    date: Option<date::DatePatch>,
    id: String,
    #[serde(default, deserialize_with = "present")]
    text: Option<String>,
    #[serde(default, deserialize_with = "present")]
    max_length: Option<usize>,
    #[serde(default, deserialize_with = "present")]
    width: Option<u16>,
    #[serde(default, deserialize_with = "present")]
    editable: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    min: Option<i32>,
    #[serde(default, deserialize_with = "present")]
    max: Option<i32>,
    #[serde(default, deserialize_with = "present")]
    step: Option<i32>,
    #[serde(default, deserialize_with = "present")]
    value: Option<i32>,
    #[serde(default, deserialize_with = "present")]
    indeterminate: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    zoom_buttons: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    href: Option<String>,
    #[serde(default, deserialize_with = "present")]
    tooltip: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    visible: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    enabled: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    label: Option<String>,
    #[serde(default, deserialize_with = "present")]
    tag: Option<String>,
    #[serde(default, deserialize_with = "present")]
    keytip: Option<String>,
    #[serde(default, deserialize_with = "present")]
    image_mso: Option<Option<String>>,
    #[serde(default, deserialize_with = "present")]
    icon: Option<Option<IconInput>>,
    #[serde(default, deserialize_with = "present")]
    size: Option<String>,
    #[serde(default, deserialize_with = "present")]
    large_label_layout: Option<LargeLabelLayout>,
    #[serde(default, deserialize_with = "present")]
    toggle_presentation: Option<TogglePresentation>,
    #[serde(default, deserialize_with = "present")]
    pressed: Option<bool>,
    #[serde(default, deserialize_with = "present")]
    items: Option<Vec<RibbonItem>>,
    #[serde(default, deserialize_with = "present")]
    selected_index: Option<Option<usize>>,
    #[serde(default, deserialize_with = "present")]
    selected_id: Option<Option<String>>,
}

impl ControlPatch {
    fn changes_icon(&self) -> bool {
        self.icon.is_some() || self.image_mso.is_some()
    }
    fn apply(self, c: &mut RibbonControl, assets: &mut IconAssets, fonts: &FontCatalog) -> Result<(), Code> {
        let was_bound = c.selected_index.is_some();
        let selection_specified = self.selected_index.is_some() || self.selected_id.is_some();
        let explicit_text = self.text.is_some();
        // An unavailable imported spelling may survive unrelated patches. An explicit
        // text assignment, even of the same spelling, must resolve on this machine.
        let allow_missing_font = !explicit_text;
        let items_changed = self.items.is_some();
        let recheck_combo_options = items_changed || self.max_length.is_some();
        checked(
            self.icon.is_none() || self.image_mso.is_none(),
            INVALID_SCHEMA,
        )?;
        checked(
            self.selected_index.is_none() || self.selected_id.is_none(),
            INVALID_SCHEMA,
        )?;
        c.values.apply(c.kind, &self)?;
        if let Some(v) = self.search_box {
            c.search_box = Some(c.search_box.as_ref().ok_or(INVALID_SCHEMA)?.apply_owner_patch(v, assets)?);
        }
        if let Some(v) = self.accent {
            checked(c.kind == RibbonKind::ContextGroup, INVALID_SCHEMA)?;
            c.accent = v.as_deref().map(compound::rgb).transpose()?;
        }
        if let Some(v) = self.collection { c.collection.as_mut().ok_or(INVALID_SCHEMA)?.patched(c.kind, v, assets)?; }
        if let Some(v) = self.visible {
            c.visible = v;
        }
        if let Some(v) = self.enabled {
            c.enabled = v;
        }
        if let Some(v) = self.label {
            checked(text_ok(&v, MAX_LABEL) && (c.search_box.is_none() || !v.trim().is_empty()), INVALID_SCHEMA)?;
            if c.inferred_keytip {
                c.keytip = infer_keytip(&v);
            }
            c.label = v;
        }
        if let Some(v) = self.tag {
            checked(text_ok(&v, MAX_LABEL), INVALID_SCHEMA)?;
            c.tag = v;
        }
        if let Some(v) = self.keytip {
            let k = v.to_uppercase();
            checked(!c.kind.passive() && keytip_ok(&k), INVALID_SCHEMA)?;
            c.keytip = k;
            c.inferred_keytip = false;
        }
        if let Some(v) = self.image_mso {
            checked(
                v.as_deref().is_none_or(key_ok)
                    && allowed_attr(c.kind, "imageMso"),
                INVALID_SCHEMA,
            )?;
            c.image_mso = v;
            c.icon = None;
        }
        if let Some(new_icon) = self.icon {
            checked(allowed_attr(c.kind, "imageSvg"), INVALID_SCHEMA)?;
            c.icon = new_icon
                .map(|v| assets.prepare(v, c.icon.as_ref()))
                .transpose()?;
            c.image_mso = None;
        }
        if let Some(size) = self.size {
            checked(
                allowed_attr(c.kind, "size")
                    && matches!(size.as_str(), "small" | "normal" | "large"),
                INVALID_SCHEMA,
            )?;
            c.size = size;
        }
        if let Some(v) = self.large_label_layout {
            checked(allowed_attr(c.kind, "largeLabelLayout"), INVALID_SCHEMA)?;
            c.large_label_layout = v;
        }
        if let Some(v) = self.toggle_presentation {
            checked(c.kind == RibbonKind::ToggleButton, INVALID_SCHEMA)?;
            c.toggle_presentation = v;
        }
        if let Some(v) = self.pressed {
            checked(c.kind == RibbonKind::ToggleButton, INVALID_SCHEMA)?;
            c.pressed = v;
        }
        if self.items.is_some() || self.selected_id.is_some() || self.selected_index.is_some() {
            checked(matches!(c.kind, RibbonKind::DropDown | RibbonKind::ComboBox), INVALID_SCHEMA)?;
        }
        if let Some(items) = self.items {
            checked(items.len() <= MAX_ITEMS, OUT_OF_RANGE)?;
            let previous = c.selected_index.and_then(|i| c.items.get(i)).map(|i| &i.id);
            let mut used = HashSet::new();
            for item in &items {
                checked(
                    key_ok(&item.id) && text_ok(&item.label, MAX_LABEL) && used.insert(&item.id),
                    INVALID_SCHEMA,
                )?;
            }
            // Preserve a selected ID on reorder; never reinterpret an old ordinal.
            c.selected_index = previous.and_then(|k| {
                items
                    .iter()
                    .position(|i| &i.id == k && i.visible && i.enabled)
            });
            c.items = items;
        }
        let requested = match (self.selected_index, self.selected_id) {
            (Some(i), None) => Some(i),
            (None, Some(Some(id))) => Some(Some(
                c.items
                    .iter()
                    .position(|i| i.id == id)
                    .ok_or(UNKNOWN_CONTROL)?,
            )),
            (None, Some(None)) => Some(None),
            _ => None,
        };
        if let Some(index) = requested {
            if let Some(i) = index {
                let item = c.items.get(i).ok_or(OUT_OF_RANGE)?;
                checked(item.visible && item.enabled, OUT_OF_RANGE)?;
            }
            c.selected_index = index;
        }
        if recheck_combo_options {
            c.check_combo_options()?;
        }
        c.finish_editor_patch(fonts, was_bound, selection_specified, explicit_text, items_changed, allow_missing_font)
    }
}

impl RibbonControl {
    fn dynamic_text_bytes(&self) -> usize {
        self.text.as_ref().map_or(0, String::len) + self.search_box.as_ref().map_or(0, SearchBox::text_bytes)
    }
}

impl RibbonModel {
    pub(crate) fn parse(xml: &str) -> Result<Self, Code> {
        Self::parse_with_fonts(xml, crate::fonts::ribbon_families)
    }

    fn parse_with_fonts(xml: &str, catalogue: impl FnOnce() -> Result<FontCatalog, Code>) -> Result<Self, Code> {
        checked(xml.len() <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        check_prolog(xml)?;
        let doc = Document::parse_with_options(
            xml,
            ParsingOptions {
                allow_dtd: false,
                nodes_limit: 32768,
                entity_resolver: None,
            },
        )
        .map_err(|_| INVALID_SCHEMA)?;
        let root = doc.root_element();
        let ns = root.tag_name().namespace();
        checked(
            root.tag_name().name() == "customUI"
                && matches!(ns, None | Some(NS_2006 | NS_2009 | NS_PROPOSAL)),
            INVALID_SCHEMA,
        )?;
        check_element(root, ns, |_| false)?;
        let ribbon = only_child(root, "ribbon")?;
        check_element(ribbon, ns, |_| false)?;
        let mut b = Builder {
            namespace: ns,
            controls: BTreeMap::new(),
            ids: HashSet::new(),
            item_count: 0,
            anon: 0,
            assets: IconAssets::default(),
        };
        let sh = b.shell(ribbon)?;
        // The local catalogue is captured only when needed and is shared by every
        // Font Combo. Import is portable: preserve a missing authored family explicitly.
        let fonts = if b.controls.values().any(|c| c.kind == RibbonKind::FontComboBox) {
            catalogue()?
        } else { FontCatalog::default() };
        for ctl in b.controls.values_mut().filter(|c| c.kind == RibbonKind::FontComboBox) {
            let c = Arc::make_mut(ctl);
            c.finish_editor_patch(&fonts, false, false, false, false, true)?;
        }
        let text_bytes = b.controls.values().map(|c| c.dynamic_text_bytes()).sum();
        checked(text_bytes <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        let mut result = Self {
            fonts, text_bytes, generation: 0, revision: 1, active_tab: None,
            utilities:sh.utilities, qat:sh.qat, backstage:sh.backstage, commands:sh.commands,
            context_groups:sh.context_groups, tabs:sh.tabs, controls:Arc::new(b.controls),
        };
        result.validate_graph()?;
        let initial = result.backstage.as_ref().map(chrome::BackstagePatch::initial);
        result.normalize_shell(None, initial)?;
        Ok(result)
    }

    fn ancestors_allow(&self, id: &str, predicate: impl Fn(&RibbonControl) -> bool) -> bool {
        let Some(mut c) = self.controls.get(id) else {
            return false;
        };
        loop {
            if !predicate(c) {
                return false;
            }
            let Some(parent) = c.parent.as_ref() else {
                return true;
            };
            let Some(next) = self.controls.get(parent) else {
                return false;
            };
            c = next;
        }
    }

    pub(crate) fn effectively_visible(&self, id: &str) -> bool {
        self.ancestors_allow(id, |n| n.visible)
    }
    pub(crate) fn effectively_enabled(&self, id: &str) -> bool {
        self.ancestors_allow(id, |n| n.enabled)
    }

    pub(crate) fn can_activate(&self, id: &str) -> bool {
        let Some(c) = self.controls.get(id) else {
            return false;
        };
        if c.kind.passive() || (c.parent.is_none() && self.commands.iter().any(|key|key==id)) { return false; }
        let file = self.backstage.as_ref();
        self.ancestors_allow(id, |a| {
            a.enabled && a.visible && match a.kind {
                RibbonKind::Tab => !file.is_some_and(|b|b.open)
                    && (c.kind == RibbonKind::Tab || self.active_tab.as_deref() == Some(&a.id)),
                RibbonKind::Page => file.is_some_and(|b|b.open && b.active_page.as_deref()==Some(a.id.as_str())),
                _ => true,
            }
        })
    }

    /// The published document never changes on failure. Untouched controls and
    /// entire maps (plain button clicks) are shared with preceding snapshots.
    pub(crate) fn patched(&self, patch_json: &str) -> Result<Self, Code> {
        checked(patch_json.len() <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        let p: Patch = serde_json::from_str(patch_json).map_err(|_| INVALID_SCHEMA)?;
        checked(
            p.generation.is_none_or(|v| v == self.generation)
                && p.revision.is_none_or(|v| v == self.revision),
            STALE,
        )?;
        checked(p.controls.len() <= MAX_CONTROLS, OUT_OF_RANGE)?;
        let mut assets = IconAssets::default();
        // Pre-account only unaffected icons. Swapping icons and clearing one to make
        // room for another must be atomic, independent of the order of the batch.
        if p.controls.iter().any(|p|p.changes_icon() || p.search_box.is_some() || p.collection.as_ref().is_some_and(|v|v.replaces_entries())) {
            let updates:BTreeMap<_,_> = p.controls.iter().map(|p|(p.id.as_str(),p)).collect();
            for c in self.controls.values() {
                let p=updates.get(c.id.as_str());
                if let Some(i) = &c.icon {
                    assets.seed(i);
                    if !p.is_some_and(|p| p.changes_icon()) {
                        assets.keep(i)?;
                    }
                }
                if let Some(search) = &c.search_box {
                    search.seed_assets(&mut assets);
                    // A SearchBox patch revalidates both glyphs itself, exactly once.
                    // Pre-account only retained untouched references here.
                    if !p.is_some_and(|p|p.search_box.is_some()) { search.keep_assets(&mut assets)?; }
                }
                if let Some(v) = &c.collection {
                    let replaced = p.is_some_and(|p| p.collection.as_ref().is_some_and(|v| v.replaces_entries()));
                    for i in v.entries.iter().filter_map(|e| e.icon.as_ref()) {
                        assets.seed(i);
                        if !replaced {
                            assets.keep(i)?;
                        }
                    }
                }
            }
        }
        let mut next = self.clone();
        let mut seen = HashSet::new();
        let mut changed = false;
        let mut changed_items = false;
        for update in p.controls {
            let id = update.id.clone();
            checked(seen.insert(id.clone()), INVALID_SCHEMA)?;
            let before = self.controls.get(&id).ok_or(UNKNOWN_CONTROL)?;
            let mut c = (**before).clone();
            let items = update.items.is_some() || update.collection.as_ref().is_some_and(|p|p.changes_membership());
            update.apply(&mut c, &mut assets, &self.fonts)?;
            let parent_kind = c.parent.as_deref().and_then(|id| self.controls.get(id)).map(|p|p.kind);
            c.toggle_presentation.validate(&c, parent_kind)?;
            if **before != c {
                next.text_bytes = next.text_bytes - before.dynamic_text_bytes() + c.dynamic_text_bytes();
                Arc::make_mut(&mut next.controls).insert(id, Arc::new(c));
                changed_items |= items;
                changed = true;
            }
        }
        checked(next.text_bytes <= MAX_XML_BYTES, OUT_OF_RANGE)?;
        let check_qat = p.qat.as_ref().is_some_and(|q|q.changes_membership());
        if let Some(q)=p.qat {next.apply_qat(q)?;}
        if let Some(u)=p.utilities {next.utilities.as_mut().ok_or(INVALID_SCHEMA)?.patch(u)?;}
        if changed_items || check_qat {next.validate_graph()?;}
        next.normalize_shell(p.active_tab.as_deref(),p.backstage)?;
        changed |= next.utilities!=self.utilities || next.active_tab!=self.active_tab || next.qat!=self.qat || next.backstage!=self.backstage;
        if changed {
            next.revision = next.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        }
        Ok(next)
    }

    #[cfg(test)]
    pub(crate) fn apply_action(&self, action: &RibbonAction) -> Result<(Self, Value), Code> {
        let (id, index) = match action {
            RibbonAction::Activate { id } => {
                let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
                checked(
                    matches!(c.kind, RibbonKind::Button | RibbonKind::ToggleButton | RibbonKind::Hyperlink),
                    INVALID_SCHEMA,
                )?;
                (id, None)
            }
            RibbonAction::SelectTab { id } => {
                checked(
                    self.controls.get(id).ok_or(UNKNOWN_CONTROL)?.kind == RibbonKind::Tab,
                    INVALID_SCHEMA,
                )?;
                (id, None)
            }
            RibbonAction::SelectItem { id, item_id } => {
                let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
                checked(c.kind == RibbonKind::DropDown, INVALID_SCHEMA)?;
                let idx = c.items.iter().position(|i| &i.id == item_id).ok_or(STALE)?;
                (id, Some(idx))
            }
        };
        self.activate(id, index)
    }

    pub(crate) fn activate(
        &self,
        id: &str,
        item_index: Option<usize>,
    ) -> Result<(Self, Value), Code> {
        self.activate_routed(id, item_index, false)
    }

    fn activate_routed(&self, id: &str, item_index:Option<usize>, qat: bool) -> Result<(Self,Value),Code> {
        let c = self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(if qat {self.target_available(id)}else{self.can_activate(id)}, STALE)?;
        let mut next = self.clone();
        let mut payload = json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":c.on_action,
            "on_action":c.on_action,"generation":self.generation});
        if !qat && self.backstage.as_ref().is_some_and(|b|b.open) &&
           !self.ancestors_allow(id,|n|n.kind!=RibbonKind::Page) {
            payload["source"]=json!("backstage"); payload["phase"]=json!("commit");
        }
        let changed = match c.kind {
            RibbonKind::Tab if item_index.is_none() => {
                let changed = next.active_tab.as_deref() != Some(id);
                if changed {
                    next.active_tab = Some(id.to_owned());
                }
                changed
            }
            RibbonKind::Button if item_index.is_none() => false,
            RibbonKind::Hyperlink if item_index.is_none() => {
                payload["href"] = json!(c.href);
                false
            },
            RibbonKind::ToggleButton if item_index.is_none() => {
                let mut n = (**c).clone();
                n.pressed = !n.pressed;
                payload["pressed"] = json!(n.pressed);
                Arc::make_mut(&mut next.controls).insert(id.to_owned(), Arc::new(n));
                true
            }
            RibbonKind::DropDown => {
                let index = item_index.ok_or(INVALID_SCHEMA)?;
                let item = c.items.get(index).ok_or(OUT_OF_RANGE)?;
                checked(item.visible && item.enabled, STALE)?;
                payload["selected_index"] = json!(index);
                payload["item_id"] = json!(item.id);
                let changed = c.selected_index != Some(index);
                if changed {
                    let mut n = (**c).clone();
                    n.selected_index = Some(index);
                    Arc::make_mut(&mut next.controls).insert(id.to_owned(), Arc::new(n));
                }
                changed
            }
            _ => return Err(INVALID_SCHEMA),
        };
        if changed {
            next.revision = next.revision.checked_add(1).ok_or(OUT_OF_RANGE)?;
        }
        payload["revision"] = json!(next.revision);
        Ok((next, payload))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn document(body: &str) -> String {
        format!("<customUI xmlns='{NS_2009}'><ribbon><tabs>{body}</tabs></ribbon></customUI>")
    }
    fn sample() -> RibbonModel {
        RibbonModel::parse(&document(r#"<tab idMso="Home" label="Главная">
          <group id="Edit"><toggleButton id="b" tag="style" label="Жирный" onAction="OnBold" getPressed="GetBold"/>
            <dropDown id="d" onAction="OnFont"><item id="f1" label="Шрифт"/><item id="f2" label="明朝"/></dropDown>
            <menu id="m"><menuSeparator/><menu id="sub"><toggleButton id="check"/></menu></menu>
            <splitButton id="s"><button id="p"/><menu id="more"><button id="paste"/></menu></splitButton>
          </group></tab><tab id="Other"><group id="g2"><button id="inactive"/></group></tab>"#)).unwrap()
    }
    #[test]
    fn imports_once_preserves_order_unicode_callbacks_and_complete_nested_kinds() {
        let m = sample();
        assert_eq!(m.tabs, ["Home", "Other"]);
        assert_eq!(m.active_tab.as_deref(), Some("Home"));
        assert_eq!(m.controls["b"].label, "Жирный");
        assert_eq!(m.controls["b"].keytip, "Ж");
        assert_eq!(m.controls["b"].on_action.as_deref(), Some("OnBold"));
        assert_eq!(m.controls["b"].get_pressed.as_deref(), Some("GetBold"));
        assert_eq!(m.controls["d"].items[1].label, "明朝");
        assert_eq!(m.controls["s"].children, ["p", "more"]);
        let s = serde_json::to_value(&m).unwrap();
        assert_eq!(s["controls"]["check"]["kind"], "toggleButton");
        assert_eq!(s["controls"]["inactive"]["parent"], "g2");
        assert_eq!(s["controls"]["d"]["selected_index"], 0);
        assert!(m.can_activate("check"));
        assert!(!m.can_activate("inactive"));
        assert!(!m.can_activate("does-not-exist"));
    }

    #[test]
    fn exact_namespaces_and_structure_no_silent_fallback() {
        let base = document("<tab id='t'><group id='g'><button id='b'/></group></tab>");
        for ns in [NS_2006, NS_2009, NS_PROPOSAL] {
            assert!(RibbonModel::parse(&base.replace(NS_2009, ns)).is_ok());
        }
        let no_ns = base.replace(&format!(" xmlns='{NS_2009}'"), "");
        assert!(RibbonModel::parse(&no_ns).is_ok());
        let prefixed = format!("<r:customUI xmlns:r='{NS_2009}'><r:ribbon><r:tabs><r:tab id='a'/></r:tabs></r:ribbon></r:customUI>");
        assert!(RibbonModel::parse(&prefixed).is_ok());
        let bad = [
            base.replace(NS_2009, "urn:mine"),
            base.replace("<button ", "<button xmlns='urn:mine' "),
            base.replace("<tab id='t'>", "<tab id='t' idMso='t'>"),
            base.replace("<button id='b'/>", "<group id='other'/>"),
            base.replace("<button id='b'/>", "<button id='g'/>"),
            base.replace("<button id='b'/>", "<button/>"),
            base.replace("<button id='b'/>", "<toggleButton id='b' enabled='maybe'/>"),
            base.replace("<button id='b'/>", "<toggleButton id='b' unknown='x'/>"),
            base.replace("<button id='b'/>", "<button id='b'>unconsumed text</button>"),
            base.replace("<button id='b'/>", "<splitButton id='s'><menu id='m'/><button id='b'/></splitButton>"),
            base.replace("<button id='b'/>", "<splitButton id='s'><button id='b'/></splitButton>"),
            base.replace("<button id='b'/>", "<dropDown id='d' getItemCount='c'/>"),
            base.replace("<button id='b'/>", "<dropDown id='d' getItemCount='c' getItemLabel='l'><item id='f' label='x'/></dropDown>"),
            base.replace("<button id='b'/>", "<dropDown id='d'><item id='t' label='x'/></dropDown>"),
            base.replace("<button id='b'/>", "<button id='b' keytip='ABCD'/>"),
            base.replace("<button id='b'/>", "<button id='b' imageMso='../foo'/>"),
            base.replace("<button id='b'/>", "<ribbon/>"),
            format!("<!DOCTYPE customUI>{base}"),
            format!("<!-- harmless --><!DOCTYPE customUI []>{base}"),
            format!("<?xml version='1.0' encoding='windows-1251'?>{base}"),
            "<customUI><ribbon><tabs/></ribbon></customUI>".into(),
            "<broken".into(),
        ];
        for (i, s) in bad.iter().enumerate() {
            assert!(RibbonModel::parse(s).is_err(), "unexpected acceptance {i}");
        }
        assert!(RibbonModel::parse(&format!(
            "<?xml version='1.0' encoding='UTF-8'?><!-- <!DOCTYPE is only a comment -->{base}"
        ))
        .is_ok());
    }

    #[test]
    fn bounds_checked_before_install_and_zero_mutation_on_bad_owner_data() {
        let m = sample();
        assert_eq!(
            RibbonModel::parse(&" ".repeat(MAX_XML_BYTES + 1)).unwrap_err(),
            OUT_OF_RANGE
        );
        let menus = (0..40)
            .map(|i| format!("<menu id='m{i}'>"))
            .collect::<String>();
        let deep = format!(
            "<tab id='t'><group id='g'>{menus}<button id='b'/>{}</group></tab>",
            "</menu>".repeat(40)
        );
        assert_eq!(
            RibbonModel::parse(&document(&deep)).unwrap_err(),
            OUT_OF_RANGE
        );
        let too_many = (0..4095)
            .map(|i| format!("<button id='b{i}'/>"))
            .collect::<String>();
        assert_eq!(
            RibbonModel::parse(&document(&format!(
                "<tab id='t'><group id='g'>{too_many}</group></tab>"
            )))
            .unwrap_err(),
            OUT_OF_RANGE
        );
        let too_many_items = (0..4097)
            .map(|i| format!("<item id='i{i}' label='z'/>"))
            .collect::<String>();
        assert_eq!(RibbonModel::parse(&document(&format!("<tab id='t'><group id='g'><dropDown id='d'>{too_many_items}</dropDown></group></tab>"))).unwrap_err(), OUT_OF_RANGE);
        let old_json = serde_json::to_string(&m).unwrap();
        let bad = [
            r#"{"controls":[{"id":"b","pressed":true},{"id":"missing","label":"oops"}]}"#,
            r#"{"controls":[{"id":"b","pressed":"true"}]}"#,
            r#"{"controls":[{"id":"d","selected_index":1,"selected_id":"f2"}]}"#,
            r#"{"controls":[{"id":"d","selected_index":2}]}"#,
            r#"{"controls":[{"id":"d","selected_id":"absent"}]}"#,
            r#"{"controls":[{"id":"d","items":[{"id":"b","label":"x"}]}]}"#,
            r#"{"controls":[{"id":"d","items":[{"id":"i","label":"x"},{"id":"i","label":"y"}]}]}"#,
            r#"{"controls":[{"id":"b","pressed":true},{"id":"b","pressed":false}]}"#,
            r#"{"active_tab":"g2"}"#,
            r#"{"active_tab":"Other","controls":[{"id":"Other","enabled":false}]}"#,
            r#"{"controls":[{"id":"d","label":null}]}"#,
            r#"{"activeTab":"Other"}"#,
            r#"{"controls":[{"id":"p","pressed":true}]}"#,
        ];
        for s in bad {
            assert!(m.patched(s).is_err(), "{s}");
        }
        assert_eq!(serde_json::to_string(&m).unwrap(), old_json);
        assert_eq!(
            m.patched(&"x".repeat(MAX_XML_BYTES + 1)).unwrap_err(),
            OUT_OF_RANGE
        );
        assert_eq!(m.patched(r#"{"revision":7}"#).unwrap_err(), STALE);
        assert_eq!(m.patched(r#"{"generation":7}"#).unwrap_err(), STALE);
    }

    #[test]
    fn snapshot_revision_durable_selection_and_effective_gates() {
        let mut m = sample();
        m.generation = 71;
        let idle = m
            .patched(r#"{"generation":71,"revision":1,"controls":[{"id":"b","pressed":false}]}"#)
            .unwrap();
        assert!(Arc::ptr_eq(&m.controls, &idle.controls));
        assert_eq!(idle.revision, 1);
        let n = m.patched(r#"{"controls":[{"id":"d","items":[{"id":"f2","label":"two"},{"id":"f1","label":"one"}]},{"id":"b","image_mso":"Bold","keytip":"b"}]}"#).unwrap();
        assert_eq!(n.controls["d"].selected_index, Some(1));
        assert_eq!(n.controls["b"].keytip, "B");
        assert_eq!(n.revision, 2);
        assert!(Arc::ptr_eq(&n.controls["p"], &m.controls["p"]));
        let v = n
            .patched(r#"{"controls":[{"id":"d","items":[{"id":"f2","label":"two"}]}]}"#)
            .unwrap();
        assert_eq!(v.controls["d"].selected_index, None);
        assert_eq!(
            v.apply_action(&RibbonAction::SelectItem {
                id: "d".into(),
                item_id: "f1".into()
            })
            .unwrap_err(),
            STALE
        );
        let with_selection = v
            .patched(r#"{"controls":[{"id":"d","selected_id":"f2"}]}"#)
            .unwrap();
        assert_eq!(with_selection.controls["d"].selected_index, Some(0));
        let cleared = with_selection
            .patched(r#"{"controls":[{"id":"d","selected_index":null}]}"#)
            .unwrap();
        assert_eq!(cleared.controls["d"].selected_index, None);
        let off = n
            .patched(r#"{"controls":[{"id":"m","enabled":false}]}"#)
            .unwrap();
        assert!(!off.effectively_enabled("check"));
        assert!(off.effectively_visible("check"));
        assert_eq!(off.activate("check", None).unwrap_err(), STALE);
        let hidden = n
            .patched(r#"{"controls":[{"id":"Home","visible":false}]}"#)
            .unwrap();
        assert_eq!(hidden.active_tab.as_deref(), Some("Other"));
        assert!(!hidden.effectively_visible("p"));
        assert!(!hidden.can_activate("b"));
        assert!(hidden.can_activate("inactive"));
        let none = hidden
            .patched(r#"{"controls":[{"id":"Other","enabled":false}]}"#)
            .unwrap();
        assert_eq!(none.active_tab, None);
        assert_eq!(
            none.patched(r#"{"controls":[{"id":"Home","visible":true}]}"#)
                .unwrap()
                .active_tab
                .as_deref(),
            Some("Home")
        );
    }

    #[test]
    fn actions_carry_committed_values_and_stable_callback_identity() {
        let m = sample();
        let (pressed, ev) = m
            .apply_action(&RibbonAction::Activate { id: "b".into() })
            .unwrap();
        assert_eq!(ev["pressed"], true);
        assert_eq!(ev["revision"], pressed.revision);
        assert_eq!(ev["callback"], "OnBold");
        assert_eq!(ev["tag"], "style");
        assert!(pressed.controls["b"].pressed && !m.controls["b"].pressed);
        let (pick, ev) = pressed.activate("d", Some(1)).unwrap();
        assert_eq!(ev["selected_index"], 1);
        assert_eq!(ev["item_id"], "f2");
        assert_eq!(pick.controls["d"].selected_index, Some(1));
        let (button, ev) = pick.activate("p", None).unwrap();
        assert_eq!(button.revision, pick.revision);
        assert!(Arc::ptr_eq(&pick.controls, &button.controls));
        assert!(ev["pressed"].is_null());
        let (other, ev) = pick
            .apply_action(&RibbonAction::SelectTab { id: "Other".into() })
            .unwrap();
        assert_eq!(ev["kind"], "tab");
        assert_eq!(other.active_tab.as_deref(), Some("Other"));
        assert_eq!(other.activate("b", None).unwrap_err(), STALE);
        let disabled_items = pick.patched(r#"{"controls":[{"id":"d","items":[{"id":"v","label":"V","enabled":false},{"id":"h","label":"H","visible":false}]}]}"#).unwrap();
        for index in [0, 1] {
            assert_eq!(
                disabled_items.activate("d", Some(index)).unwrap_err(),
                STALE
            );
        }
    }
    #[test]
    fn caller_resolves_getters_atomically_and_keytips_follow_dynamic_labels_unless_overridden() {
        let mut m = RibbonModel::parse(&document(r#"<tab id="t"><group id="g">
            <toggleButton id="b" label="Bold" getLabel="GetLabel" getEnabled="IsEnabled" getVisible="IsVisible" getPressed="IsPressed"/>
            <dropDown id="list" getItemCount="Count" getItemLabel="ItemLabel" getSelectedItemIndex="Selected"/>
            </group></tab>"#)).unwrap();
        m.generation = 12;
        let s = serde_json::to_value(&m).unwrap();
        for (attr, name) in [
            ("get_label", "GetLabel"),
            ("get_enabled", "IsEnabled"),
            ("get_visible", "IsVisible"),
            ("get_pressed", "IsPressed"),
        ] {
            assert_eq!(s["controls"]["b"][attr], name);
        }
        for (attr, name) in [
            ("get_item_count", "Count"),
            ("get_item_label", "ItemLabel"),
            ("get_selected_item_index", "Selected"),
        ] {
            assert_eq!(s["controls"]["list"][attr], name);
        }
        let p = m.patched(r#"{"generation":12,"revision":1,"controls":[{"id":"b","visible":true,"enabled":false,"label":"Italic","pressed":true},
                   {"id":"list","items":[{"id":"v0","label":"First"},{"id":"v1","label":"Second"}],"selected_index":1}]}"#).unwrap();
        assert_eq!(p.revision, 2);
        assert!(p.controls["b"].pressed);
        assert_eq!(p.controls["b"].keytip, "I");
        assert_eq!(p.activate("b", None).unwrap_err(), STALE);
        assert_eq!(p.controls["list"].selected_index, Some(1));
        let p = p
            .patched(r#"{"controls":[{"id":"b","keytip":"","label":"Underline"}]}"#)
            .unwrap();
        assert!(p.controls["b"].keytip.is_empty());
        let p = p
            .patched(r#"{"controls":[{"id":"b","label":"Roman"}]}"#)
            .unwrap();
        assert!(p.controls["b"].keytip.is_empty());
    }
}

#[cfg(test)]
#[path = "ribbon_search_integration_tests.rs"]
mod search_integration_tests;

#[cfg(test)]
#[path = "ribbon_surface_tests.rs"]
pub(crate) mod wave3_tests;
