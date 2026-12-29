// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

use crate::layout::{Anchors, Insets, LayoutAdjust, LayoutChildren};
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL};

// Screen sizes are much smaller. Leave ample room for scroll content while
// bounding sums passed to Rune's physical-pixel layout/paint pipeline.
pub(crate) const MAX_GEOMETRY: f32 = 1_048_576.0;

/// One contract for authored geometry and in-place patches.
pub(crate) fn valid_coordinate(v: f32) -> bool { v.is_finite() && v.abs() <= MAX_GEOMETRY }
pub(crate) fn valid_extent(v: f32) -> bool { (0.0..=MAX_GEOMETRY).contains(&v) }
pub(crate) fn valid_font_size(v: f32) -> bool { v.is_finite() && v > 0.0 && v <= 256.0 }

fn default_true() -> bool {
    true
}

fn present_widget<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<crate::controls::Control>, D::Error> {
    crate::controls::Control::deserialize(d).map(Some)
}

// Distinguish an omitted styling override from an explicit null/type error.
fn present_button_feedback<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<bool>, D::Error> {
    bool::deserialize(d).map(Some)
}

#[derive(Deserialize, Clone, Debug)]
pub struct ListItemNode {
    pub key: String,
    pub text: String,
    #[serde(default)]
    pub detail: String,
    #[serde(default)]
    pub selected: bool,
    #[serde(default = "default_true")]
    pub enabled: bool,
}

#[derive(Deserialize, Clone, Debug)]
pub struct UiNode {
    // Root-only fast path: ordinary trees do not need a playback binding scan.
    #[serde(skip)]
    pub(crate) controlled_animation_count: usize,
    /// Maintained during normal validation: old FMX trees pay no second topology walk.
    #[serde(skip)]
    pub(crate) has_widgets: bool,
    #[serde(default, deserialize_with = "present_widget")]
    pub(crate) widget: Option<crate::controls::Control>,
    #[serde(default)]
    pub(crate) input: Option<crate::extended_inputs::Input>,
    #[serde(skip)]
    pub(crate) input_token: u64,
    #[serde(default)]
    pub(crate) multiline: bool,
    #[serde(default)]
    pub(crate) data_nav: Option<crate::data_nav::Nav>,
    #[serde(skip)]
    pub(crate) owner_detail_view:Option<std::sync::Arc<crate::owner_header::detail::DetailView>>,
    #[serde(skip)]
    pub(crate) owner_detail_catalogue:Option<std::sync::Arc<crate::owner_header::detail::DetailCatalogue>>,
    #[cfg(all(windows,target_pointer_width="64"))]
    #[serde(skip)]
    pub(crate) owner_detail_tree_view:Option<std::sync::Arc<crate::owner_header::detail_tree_model::visual::Projection>>,
    #[cfg(all(windows,target_pointer_width="64"))]
    #[serde(skip)]
    pub(crate) owner_detail_tree_blocked:bool,
    /// A parsed ribbon is attached only by the validated ribbon ABI; authored
    /// JSON provides a named, sized leaf. The immutable snapshot is shared.
    #[serde(skip)]
    pub(crate) ribbon: Option<std::sync::Arc<crate::ribbon::RibbonModel>>,
    #[serde(default)]
    pub(crate) read_only: bool,
    // Zero is the FMX default: unrestricted. This contract is single-line only.
    #[serde(default)]
    pub(crate) max_length: u32,
    // Recognize an explicit request for protected input and reject it rather than
    // treating text as an ordinary visible field. Absent or false preserves existing JSON.
    #[serde(default)]
    password: bool,
    #[serde(default)]
    pub(crate) input_label: Option<String>,
    #[serde(default)]
    pub(crate) input_search: Option<String>,
    #[serde(default)]
    pub(crate) input_empty: Option<String>,
    pub name: String,
    pub kind: String,
    /// Optional visual button feedback; never changes hit testing, focus, or activation.
    #[serde(default, deserialize_with = "present_button_feedback")]
    pub(crate) button_feedback: Option<bool>,
    /// Optional authored, bounded artwork for one semantic stock button.
    #[serde(default, rename = "button_face", deserialize_with = "crate::button_face::present_face")]
    button_face_input: Option<crate::button_face::FaceInput>,
    #[serde(skip)]
    pub(crate) button_face: Option<crate::button_face::Face>,
    #[serde(default)]
    pub align: String,
    #[serde(default)]
    pub anchors: Option<Anchors>,
    #[serde(default)]
    pub padding: Insets,
    #[serde(default)]
    pub margins: Insets,
    /// Opt in at the root; unmarked JSON retains the original resize policy.
    #[serde(default)]
    pub(crate) fmx_layout: bool,
    #[serde(default)]
    pub(crate) layout_children: Option<LayoutChildren>,
    #[serde(default)]
    pub(crate) layout_adjust: LayoutAdjust,
    #[serde(skip)]
    pub(crate) layout_reference_visible: Option<bool>,
    #[serde(default)]
    pub font_size: Option<f32>,
    #[serde(default)]
    pub font_family: Option<String>,
    #[serde(default)]
    pub ligatures: Option<bool>,
    #[serde(default)]
    pub text_color: Option<String>,
    #[serde(default)]
    pub x: f32,
    #[serde(default)]
    pub y: f32,
    #[serde(default)]
    pub w: f32,
    #[serde(default)]
    pub h: f32,
    #[serde(default = "default_true")]
    pub visible: bool,
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default)]
    pub opacity: Option<f32>,
    #[serde(default)]
    pub text: Option<String>,
    #[serde(default)]
    pub placeholder: Option<String>,
    #[serde(default)]
    pub fill: Option<String>,
    #[serde(default)]
    pub(crate) value: f32,
    #[serde(default)]
    pub(crate) image_mode: Option<String>,
    #[serde(default)]
    image_png_hex: Option<String>,
    #[serde(skip)]
    pub(crate) raster: Option<crate::image::Raster>,
    #[serde(default)]
    pub radius: Option<f32>,
    #[serde(default)]
    pub axis: Option<String>,
    /// Optional cross-axis layout for a vertical document-style viewport.
    #[serde(default)]
    pub(crate) stretch_scroll_width: bool,
    #[serde(default)]
    pub(crate) track_pointer: bool,
    #[serde(default)]
    pub(crate) event_graphics: Option<Box<crate::event_graphics::EventGraphics>>,
    #[serde(default)]
    pub(crate) overlay: Option<crate::overlay_model::Spec>,
    #[serde(default)]
    pub(crate) drag_group: Option<String>,
    #[serde(default)]
    pub(crate) drop_group: Option<String>,
    /// Viewport offset in FMX logical pixels, independent of the control's own position.
    #[serde(default)]
    pub scroll_x: f32,
    #[serde(default)]
    pub scroll_y: f32,
    #[serde(default)]
    pub item_height: Option<f32>,
    #[serde(default)]
    pub selected_index: Option<i32>,
    #[serde(default)]
    pub items: Vec<ListItemNode>,
    #[serde(default)]
    pub children: Vec<UiNode>,
    #[serde(skip)]
    edit: Option<EditState>,
    /// Internal typed owner publication only. Authored JSON cannot install a source receipt.
    #[serde(skip)]
    pub(crate) owner_editor: Option<crate::owner_editor::Link>,
    // Independent of the public edit revision: a remote correction can use
    // the same revision and still invalidate a gesture from an older frame.
    #[serde(skip)]
    edit_token: u64,
    #[serde(skip)]
    edit_history_token: u64,
}

#[derive(Default, Clone, Debug, Serialize)]
pub struct EditState {
    pub text: String,
    #[serde(rename = "caret")]
    pub caret_chars: usize,
    pub rev: u64,
    pub error: Option<String>,
}

#[derive(Serialize)]
pub struct EditChangePayload<'a> {
    pub rev: u64,
    pub text: &'a str,
    pub caret: usize,
}

#[derive(Deserialize, Clone, Debug)]
pub struct EditPatchPayload {
    pub rev: u64,
    pub text: String,
    #[serde(default)]
    pub caret: Option<usize>,
    #[serde(default)]
    pub force: bool,
    /// Explicit draft/context switch; ordinary echoes and validation preserve undo.
    #[serde(default)]
    pub reset_undo: bool,
    #[serde(default)]
    pub error: Option<String>,
}

fn next_revision(rev: u64) -> Result<u64, Code> {
    // All write paths reserve MAX. At exhaustion a tree reload can start a
    // fresh history without allowing a counter to wrap into an old revision.
    rev.checked_add(1)
        .filter(|next| *next < u64::MAX)
        .ok_or(OUT_OF_RANGE)
}

// Delphi UnicodeString.Length counts UTF-16 code units; the public edit caret
// is a Unicode scalar offset and must not be used to measure this budget.
fn check_edit_length(text: &str, max_length: u32) -> Result<(), Code> {
    if max_length != 0
        && text.len() > max_length as usize
        && text.encode_utf16().count() > max_length as usize
    {
        return Err(OUT_OF_RANGE);
    }
    Ok(())
}

impl EditState {
    pub fn on_local_input(&mut self, new_text: String, caret: usize) -> Result<String, Code> {
        let rev = next_revision(self.rev)?;
        let caret_chars = caret.min(new_text.chars().count());
        let payload = serde_json::to_string(&EditChangePayload {
            rev,
            text: &new_text,
            caret: caret_chars,
        })
        .map_err(|_| crate::HOST_ERROR)?;

        self.rev = rev;
        self.caret_chars = caret_chars;
        self.text = new_text;
        self.error = None;
        Ok(payload)
    }

    pub fn apply_remote_patch(&mut self, patch: EditPatchPayload) -> Result<(), Code> {
        self.apply_remote_patch_with_length(patch, 0)
    }

    fn apply_remote_patch_with_length(
        &mut self,
        patch: EditPatchPayload,
        max_length: u32,
    ) -> Result<(), Code> {
        if patch.rev == u64::MAX {
            return Err(OUT_OF_RANGE);
        }
        if !patch.force && patch.rev < self.rev {
            return Err(STALE);
        }
        check_edit_length(&patch.text, max_length)?;
        let rev = if patch.force {
            next_revision(self.rev)?.max(patch.rev)
        } else {
            patch.rev
        };
        self.caret_chars = patch
            .caret
            .unwrap_or(self.caret_chars)
            .min(patch.text.chars().count());
        self.text = patch.text;
        self.rev = rev;
        self.error = patch.error;
        Ok(())
    }
}

fn validate_items(items: &[ListItemNode]) -> Result<(), Code> {
    let mut keys = HashSet::new();
    if items
        .iter()
        .any(|i| i.key.trim().is_empty() || i.key.contains('\0') || !keys.insert(&i.key))
    {
        return Err(INVALID_SCHEMA);
    }
    Ok(())
}

impl UiNode {
    pub fn display_text(&self) -> &str {
        if let Some(owner)=&self.owner_editor{return &owner.field().display;}
        self.edit
            .as_ref()
            .map(|e| e.text.as_str())
            .or(self.text.as_deref())
            .unwrap_or_default()
    }

    pub fn edit_state(&self) -> Option<&EditState> {
        // Do not return a stale legacy local-state readback for a source-owned field.
        if self.owner_editor.is_some(){return None;}
        self.edit.as_ref()
    }

    pub(crate) fn accepts_unissued_owner_editor(&self)->bool{
        self.kind=="edit"&&!self.multiline&&!self.password&&self.children.is_empty()&&
            self.widget.is_none()&&self.input.is_none()&&self.ribbon.is_none()&&
            self.edit.is_some()&&!self.read_only
    }
    pub(crate) fn accepts_owner_editor(&self,f:&crate::owner_editor::Field)->bool{
        self.kind=="edit"&&!self.multiline&&!self.password&&self.children.is_empty()&&
            self.widget.is_none()&&self.input.is_none()&&self.ribbon.is_none()&&
            self.edit.is_some()&&self.name==f.name&&self.read_only!=f.editable&&self.max_length==f.max_units
    }

    pub(crate) fn image_area(&self) -> u64 {
        self.raster.as_ref().map_or(0, crate::image::Raster::area)
            + self.children.iter().map(UiNode::image_area).sum::<u64>()
    }
    pub(crate) fn prepare(&mut self, names: &mut HashSet<String>) -> Result<(), Code> {
        let mut remaining = crate::image::MAX_TREE_PIXELS;
        let mut button_budget = crate::button_face::Budget::default();
        self.prepare_with_budget(names, &mut remaining, &mut button_budget, true)?;
        if self.has_widgets {
            crate::controls::validate_scene(self)?;
        }
        Ok(())
    }
    fn prepare_with_budget(
        &mut self,
        names: &mut HashSet<String>,
        remaining: &mut u64,
        button_budget: &mut crate::button_face::Budget,
        is_root: bool,
    ) -> Result<(), Code> {
        if (self.max_length != 0
            && (self.kind != "edit" || self.max_length > i32::MAX as u32))
            || self.password
            || (self.button_feedback.is_some() && self.kind != "button")
            || self.name.trim().is_empty()
            || self.name.contains('\0')
            || !names.insert(self.name.to_lowercase())
        {
            return Err(INVALID_SCHEMA);
        }
        crate::data_nav::validate(self)?;
        if (self.kind == "widget") != self.widget.is_some() { return Err(INVALID_SCHEMA); }
        if let Some(w) = &self.widget {
            if self.overlay.is_some() { return Err(INVALID_SCHEMA); }
            w.validate(&self.children)?;
        }
        if (self.ribbon.is_some() && self.kind != "ribbon")
            || (self.kind == "ribbon" && (!self.children.is_empty() || self.overlay.is_some()))
        {
            return Err(INVALID_SCHEMA);
        }
        if !(crate::data_nav::is_kind(&self.kind)
            || matches!(
                self.kind.as_str(),
                "form"
                    | "layout"
                    | "scroll"
                    | "list"
                    | "rect"
                    | "label"
                    | "button"
                    | "edit"
                    | "image"
                    | "checkbox"
                    | "progress"
                    | "input"
                    | "canvas"
                    | "svg"
                    | "ribbon"
                    | "widget"
            ))
            || [self.x, self.y, self.scroll_x, self.scroll_y]
                .into_iter()
                .any(|v| !valid_coordinate(v))
            || (matches!(self.layout_children, Some(LayoutChildren::Flow)) && self.kind != "scroll")
            || !self.padding.is_finite()
            || !self.margins.is_finite()
            || !self.layout_adjust.is_valid()
            || (!is_root && self.fmx_layout)
            || self
                .font_size
                .is_some_and(|v| !valid_font_size(v))
            || self.font_family.as_deref().is_some_and(|s| !crate::fonts::valid_family(s))
            || !valid_extent(self.w)
            || !valid_extent(self.h)
            || self.opacity.is_some_and(|v| !(0.0..=1.0).contains(&v))
            || self
                .item_height
                .is_some_and(|v| !(0.0..=MAX_GEOMETRY).contains(&v))
            || self
                .radius
                .is_some_and(|v| !(0.0..=MAX_GEOMETRY).contains(&v))
        {
            return Err(INVALID_SCHEMA);
        }

        if (self.kind == "input") != self.input.is_some() || (self.multiline && self.kind != "edit")
        {
            return Err(INVALID_SCHEMA);
        }
        if let Some(spec) = &self.input {
            spec.validate()?;
        }
        if let Some(model) = &self.overlay {
            model.validate(&self.kind)?;
        }
        self.layout_reference_visible = Some(self.visible);
        if !self.value.is_finite()
            || !(0.0..=1.0).contains(&self.value)
            || (self.kind == "checkbox" && self.value != 0.0 && self.value != 1.0)
        {
            return Err(INVALID_SCHEMA);
        }
        crate::event_graphics::prepare(self, remaining)?;
        if self.button_face_input.is_some() || self.button_face.is_some() {
            if self.kind != "button" || !self.children.is_empty() || !crate::button_face::valid_plain(&self.name, 256) {
                return Err(INVALID_SCHEMA);
            }
            if let Some(input) = self.button_face_input.take() {
                let face = button_budget.prepare(input, self.display_text(), self.button_face.as_ref())?;
                self.button_face = Some(face);
            } else if let Some(face) = &self.button_face {
                button_budget.keep(face, self.display_text())?;
            }
        }
        if self.kind == "image" {
            if self.image_mode.as_deref().is_some_and(|s| {
                !matches!(
                    s,
                    "fit" | "stretch" | "center" | "place" | "original" | "tile"
                )
            }) {
                return Err(INVALID_SCHEMA);
            }
            if let Some(hex) = self.image_png_hex.take() {
                let raster = crate::image::from_hex(&hex)?;
                *remaining = remaining.checked_sub(raster.area()).ok_or(OUT_OF_RANGE)?;
                self.raster = Some(raster);
            }
        } else if self.image_mode.is_some() || self.image_png_hex.is_some() {
            return Err(INVALID_SCHEMA);
        }
        if self.kind == "edit" {
            let text = self.text.take().unwrap_or_default();
            check_edit_length(&text, self.max_length)?;
            self.edit = Some(EditState {
                caret_chars: text.chars().count(),
                text,
                ..Default::default()
            });
        }
        let valid_group = |name: &String| {
            (1..=64).contains(&name.len())
                && name
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_' | b'.'))
        };
        if self
            .drag_group
            .as_ref()
            .is_some_and(|group| !valid_group(group))
            || self
                .drop_group
                .as_ref()
                .is_some_and(|group| !valid_group(group))
            || (self.stretch_scroll_width
                && !(self.kind == "scroll" && self.axis.as_deref().is_none_or(|a| a == "y")))
        {
            return Err(INVALID_SCHEMA);
        }
        if self.kind == "list" {
            validate_items(&self.items)?;
            if let Some(ix) = self.selected_index {
                if ix < -1 || (ix >= 0 && ix as usize >= self.items.len()) {
                    return Err(INVALID_SCHEMA);
                }
                if ix >= 0 {
                    self.items[ix as usize].selected = true;
                }
            } else {
                self.selected_index = Some(
                    self.items
                        .iter()
                        .position(|i| i.selected)
                        .map_or(-1, |i| i as i32),
                );
            }
        } else if !self.items.is_empty() || self.selected_index.is_some() {
            return Err(INVALID_SCHEMA);
        }
        self.has_widgets = self.widget.is_some();
        for child in &mut self.children {
            child.prepare_with_budget(names, remaining, button_budget, false)?;
            self.has_widgets |= child.has_widgets;
        }
        Ok(())
    }

    /// A closed disclosure itself remains interactive; its body, including portal
    /// owners and keyboard shortcuts, is not mounted until it reopens.
    pub(crate) fn presents_children(&self) -> bool {
        !(self.kind == "disclosure" && self.data_nav.as_ref().is_some_and(|d| !d.0.open))
    }

    /// Mounted branch only: all page models remain addressable to their owner.
    /// The range is also used by event dispatch, edit/popup lifecycle and scroll restoration.
    pub(crate) fn presented_range(&self) -> std::ops::Range<usize> {
        if self.kind == "tabs" {
            let at = self
                .data_nav
                .as_ref()
                .and_then(|d| {
                    d.0.entries
                        .iter()
                        .find(|e| e.key == d.0.active)
                        .and_then(|e| e.page.as_ref())
                })
                .and_then(|p| self.children.iter().position(|c| c.name == *p));
            return at.map_or(0..0, |i| i..i + 1);
        }
        if self.presents_children() {
            0..self.children.len()
        } else {
            0..0
        }
    }
    /// A selected but disabled tab still paints its page. The header's disabled
    /// state takes precedence over separate owner changes to the page or its children.
    pub(crate) fn interactive_range(&self) -> std::ops::Range<usize> {
        if self.kind == "tabs"
            && self.data_nav.as_ref().is_some_and(|d| {
                d.0.entries
                    .iter()
                    .any(|e| e.key == d.0.active && !e.enabled)
            })
        {
            return 0..0;
        }
        self.presented_range()
    }

    /// Accordion sections can present discontiguous direct children. These
    /// iterators preserve declaration order without collecting a temporary Vec.
    pub(crate) fn presented_indices(&self) -> impl DoubleEndedIterator<Item = usize> + '_ {
        self.presented_range().filter(|&i| self.permits_child(i, false))
    }

    pub(crate) fn interactive_indices(&self) -> impl DoubleEndedIterator<Item = usize> + '_ {
        self.interactive_range().filter(|&i| self.permits_child(i, true))
    }

    pub(crate) fn permits_child(&self, i: usize, interactive: bool) -> bool {
        self.widget.as_ref().is_none_or(|w| w.allows_child(&self.children[i].name, interactive))
    }

    /// Returns the last presented, interactive File surface (native layers are
    /// painted in declaration order). A host can mount several independent
    /// Ribbon documents, including two with identical local control IDs.
    pub(crate) fn foremost_ribbon_file(&self) -> Option<&str> {
        if !self.visible || !self.enabled { return None; }
        if self.ribbon.as_deref().is_some_and(|m| m.backstage.as_ref().is_some_and(|b|
            b.open && m.effectively_visible(&b.id) && m.effectively_enabled(&b.id))) {
            return Some(&self.name);
        }
        self.interactive_indices().rev().find_map(|i| self.children[i].foremost_ribbon_file())
    }

    pub(crate) fn find(&mut self, name: &str, interactive: bool) -> Option<&mut Self> {
        if interactive && (!self.visible || !self.enabled) {
            return None;
        }
        if self.name == name {
            return Some(self);
        }
        let range = if interactive {
            self.interactive_range()
        } else {
            0..self.children.len()
        };
        let widget = self.widget.as_ref();
        self.children[range]
            .iter_mut()
            .filter(|child| !interactive || widget.is_none_or(|w| w.allows_child(&child.name, true)))
            .find_map(|child| child.find(name, interactive))
    }

    #[cfg(any(windows, target_os = "linux"))]
    pub(crate) fn edit_token(&self) -> u64 {
        self.edit_token
    }

    #[cfg(any(windows, target_os = "linux"))]
    pub(crate) fn edit_history_token(&self) -> u64 {
        self.edit_history_token
    }

    pub(crate) fn local_edit(&mut self, text: String, caret: usize) -> Result<String, Code> {
        if self.owner_editor.is_some(){return Err(crate::UNSUPPORTED); }
        if self.read_only {
            return Err(UNKNOWN_CONTROL);
        }
        check_edit_length(&text, self.max_length)?;
        let payload = self
            .edit
            .as_mut()
            .ok_or(UNKNOWN_CONTROL)?
            .on_local_input(text, caret)?;
        self.edit_token = self.edit_token.wrapping_add(1);
        Ok(payload)
    }

    pub(crate) fn patch_edit(&mut self, patch: EditPatchPayload) -> Result<(), Code> {
        if self.owner_editor.is_some(){return Err(crate::UNSUPPORTED); }
        let reset_undo = patch.reset_undo;
        self.edit
            .as_mut()
            .ok_or(UNKNOWN_CONTROL)?
            .apply_remote_patch_with_length(patch, self.max_length)?;
        self.edit_token = self.edit_token.wrapping_add(1);
        if reset_undo {
            self.edit_history_token = self.edit_history_token.wrapping_add(1);
        }
        Ok(())
    }

    /// Captions which can be replaced without editing a buffer or changing a value.
    pub(crate) fn has_mutable_caption(&self) -> bool {
        matches!(self.kind.as_str(), "label" | "button" | "checkbox")
    }

    pub(crate) fn set_text(&mut self, text: String) -> Result<(), Code> {
        match self.kind.as_str() {
            "edit" => self.patch_edit(EditPatchPayload {
                rev: self.edit.as_ref().ok_or(UNKNOWN_CONTROL)?.rev,
                text,
                caret: None,
                force: true,
                reset_undo: false,
                error: None,
            }),
            _ if self.has_mutable_caption() => {
                if let Some(face) = &self.button_face { face.check_caption(&text)?; }
                self.text = Some(text);
                Ok(())
            }
            _ => Err(UNKNOWN_CONTROL),
        }
    }

    pub(crate) fn set_items(&mut self, items: Vec<ListItemNode>) -> Result<(), Code> {
        if self.kind != "list" {
            return Err(UNKNOWN_CONTROL);
        }
        validate_items(&items)?;
        self.selected_index = Some(
            items
                .iter()
                .position(|i| i.selected)
                .map_or(-1, |i| i as i32),
        );
        self.items = items;
        Ok(())
    }

    pub(crate) fn select(&mut self, index: usize) -> Result<String, Code> {
        if self.kind != "list" {
            return Err(UNKNOWN_CONTROL);
        }
        let item = self.items.get(index).ok_or(OUT_OF_RANGE)?;
        if !item.enabled {
            return Err(UNKNOWN_CONTROL);
        }
        let payload =
            serde_json::json!({"index":index,"key":item.key,"text":item.text}).to_string();
        for (i, item) in self.items.iter_mut().enumerate() {
            item.selected = i == index;
        }
        self.selected_index = Some(index as i32);
        Ok(payload)
    }
}
