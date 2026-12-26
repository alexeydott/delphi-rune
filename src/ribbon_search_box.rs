// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Explicit source-owned Ribbon text composite metadata.
//! Does not dispatch a generic Ribbon action. The host binds the separate
//! draft/submit/clear callbacks to the exact owner receipt protocol.
//! Pure model proposals only; actual renderer/native receipt is separate.
use super::{check_element, checked, key_ok, keytip_ok, parse_bool, text_ok, MAX_LABEL};
use super::icon::{IconAssets, IconInput, RibbonIcon};
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, STALE, UNKNOWN_CONTROL};
use super::{RibbonControl, RibbonKind, RibbonModel};
use serde_json::{json, Value};
use roxmltree::Node;
use serde::{Deserialize, Serialize};

const MAX_TEXT_SCALARS: usize = 4096;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum SearchClearVisibility {
    NonEmpty,
    AsciiTrimmedNonEmpty,
    UnicodeTrimmedNonEmpty,
}
impl SearchClearVisibility {
    fn parse(v: Option<&str>) -> Result<Self, Code> {
        match v {
            None | Some("nonEmpty") => Ok(Self::NonEmpty),
            Some("asciiTrimmedNonEmpty") => Ok(Self::AsciiTrimmedNonEmpty),
            Some("unicodeTrimmedNonEmpty") => Ok(Self::UnicodeTrimmedNonEmpty),
            _ => Err(INVALID_SCHEMA),
        }
    }
    pub(crate) fn visible(self, text: &str) -> bool {
        match self {
            Self::NonEmpty => !text.is_empty(),
            Self::AsciiTrimmedNonEmpty => !text.trim_matches(|c| c <= ' ').is_empty(),
            Self::UnicodeTrimmedNonEmpty => !text.trim().is_empty(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub(crate) enum SearchInputPolicy {
    Plain,
    /// Explicit authored ASCII digit filter, not a validation/completeness
    /// policy for submission. Empty and partial values are valid drafts.
    AsciiDigits { digit_limit: usize },
}
impl SearchInputPolicy {
    fn from_xml(node: Node<'_, '_>, max: usize) -> Result<Self, Code> {
        match (node.attribute("inputMode"), node.attribute("digitLimit")) {
            (None | Some("plain"), None) => Ok(Self::Plain),
            (Some("asciiDigits"), Some(v)) => {
                let n: usize = v.parse().map_err(|_| OUT_OF_RANGE)?;
                checked((1..=max).contains(&n), OUT_OF_RANGE)?;
                Ok(Self::AsciiDigits { digit_limit: n })
            }
            _ => Err(INVALID_SCHEMA),
        }
    }

    fn validate(self, text: &str, max: usize) -> Result<(), Code> {
        checked(
            !text.chars().any(|c| c.is_control() || matches!(c, '\u{2028}' | '\u{2029}')),
            INVALID_SCHEMA,
        )?;
        checked(text.len() <= max * 4 && text.chars().count() <= max, OUT_OF_RANGE)?;
        if let Self::AsciiDigits { digit_limit } = self {
            checked((1..=max).contains(&digit_limit), OUT_OF_RANGE)?;
            checked(text.bytes().all(|b| b.is_ascii_digit()), INVALID_SCHEMA)?;
            checked(text.len() <= digit_limit, OUT_OF_RANGE)?;
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum GlyphRole { Submit, Clear }

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct SearchGlyph {
    // Used as its own accessible action label, not a generic control ID.
    pub(crate) label: String,
    pub(crate) tooltip: Option<String>,
    pub(crate) width: u16,
    pub(crate) icon: RibbonIcon,
}
impl SearchGlyph {
    fn from_xml(
        node: Node<'_, '_>, ns: Option<&str>, assets: &mut IconAssets,
    ) -> Result<(GlyphRole, Self), Code> {
        checked(node.tag_name().name()=="glyph", INVALID_SCHEMA)?;
        check_element(node,ns,|a| matches!(a,
            "role"|"label"|"tooltip"|"width"|"imageFont"|"imageGlyph"|"imageSvg"|"imagePng"))?;
        checked(!node.children().any(|n| n.is_element()), INVALID_SCHEMA)?;
        let role=match node.attribute("role") {
            Some("submit")=>GlyphRole::Submit, Some("clear")=>GlyphRole::Clear,
            _=>return Err(INVALID_SCHEMA),
        };
        let label=node.attribute("label").ok_or(INVALID_SCHEMA)?;
        checked(!label.trim().is_empty() && text_ok(label,MAX_LABEL), INVALID_SCHEMA)?;
        let tooltip=node.attribute("tooltip");
        checked(tooltip.is_none_or(|t|text_ok(t,MAX_LABEL)),INVALID_SCHEMA)?;
        let width=node.attribute("width").unwrap_or("22").parse::<u16>().map_err(|_|OUT_OF_RANGE)?;
        checked((16..=64).contains(&width),OUT_OF_RANGE)?;
        // Both internal action glyphs must have authored assets, validated by
        // the existing transaction-local IconAssets. No placeholder, path or
        // separately activated generic Ribbon button is created.
        let input=IconInput::xml(node)?.ok_or(INVALID_SCHEMA)?;
        let icon=assets.prepare(input,None)?;
        Ok((role, Self{label:label.into(),tooltip:tooltip.map(str::to_owned),width,icon}))
    }

    fn apply(
        &self, patch: SearchGlyphPatch, assets: &mut IconAssets,
    ) -> Result<Self, Code> {
        let patch=patch.0;
        let label=patch.label.unwrap_or_else(||self.label.clone());
        checked(!label.trim().is_empty()&&text_ok(&label,MAX_LABEL), INVALID_SCHEMA)?;
        let tooltip=patch.tooltip.unwrap_or_else(||self.tooltip.clone());
        checked(tooltip.as_ref().is_none_or(|t|text_ok(t,MAX_LABEL)), INVALID_SCHEMA)?;
        let width=patch.width.unwrap_or(self.width);
        checked((16..=64).contains(&width),OUT_OF_RANGE)?;
        let icon=if let Some(icon)=patch.icon{assets.prepare(icon,Some(&self.icon))?}
          else{assets.keep(&self.icon)?;self.icon.clone()};
        Ok(Self{label,tooltip,width,icon})
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum SearchPresentation { Composite, EditorOnly }

/// Source text states are distinct even when they have the same empty face.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) enum SearchValueState { Text, Null, Unset }
impl SearchValueState {
    fn from_xml(v: Option<&str>) -> Result<Self, Code> {
        match v {
            None | Some("text") => Ok(Self::Text),
            Some("null") => Ok(Self::Null),
            Some("unset") => Ok(Self::Unset),
            _ => Err(INVALID_SCHEMA),
        }
    }
    fn validate(self, text: &str) -> Result<(), Code> {
        checked(self == Self::Text || text.is_empty(), INVALID_SCHEMA)
    }
}

/// Submit can only be sent by actual matching input through the separate
/// SearchSubmit actor receipt. A local draft/clear is never a submission.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum SearchSubmitTrigger { Enter, ShiftEnter, Glyph }

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum SearchLocalIntent {
    Draft(String),
    Clear { actual_draft: String },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct SearchBox {
    pub(crate) presentation: SearchPresentation,
    pub(crate) text: String,
    pub(crate) value_state: SearchValueState,
    /// Width of the text field, excluding the two authored glyph widths.
    pub(crate) width: u16,
    pub(crate) max_length: usize,
    pub(crate) shift_enter: bool,
    #[serde(skip_serializing_if="Option::is_none")]
    pub(crate) clear_visibility: Option<SearchClearVisibility>,
    pub(crate) input_policy: SearchInputPolicy,
    pub(crate) on_draft: String,
    pub(crate) on_submit: String,
    #[serde(skip_serializing_if="Option::is_none")]
    pub(crate) on_clear: Option<String>,
    #[serde(skip_serializing_if="Option::is_none")]
    pub(crate) submit: Option<SearchGlyph>,
    #[serde(skip_serializing_if="Option::is_none")]
    pub(crate) clear: Option<SearchGlyph>,
}

impl SearchBox {
    pub(crate) fn allowed_attr(a: &str) -> bool {
        matches!(a,
            "id"|"label"|"tag"|"tooltip"|"visible"|"enabled"|"getLabel"|"getVisible"|"getEnabled"|"keytip"|
            "presentation"|"width"|"maxLength"|"text"|"valueState"|"shiftEnter"|"clearVisibility"|"inputMode"|"digitLimit"|
            "onDraft"|"onSubmit"|"onClear")
    }

    pub(super) fn from_xml(
        node: Node<'_, '_>, ns: Option<&str>, assets: &mut IconAssets,
    )->Result<Self,Code> {
        checked(node.tag_name().name()=="searchBox", INVALID_SCHEMA)?;
        check_element(node,ns,Self::allowed_attr)?;
        let required_key=|a| -> Result<String,Code> {let v=node.attribute(a).ok_or(INVALID_SCHEMA)?;
            checked(key_ok(v),INVALID_SCHEMA)?;Ok(v.to_owned())};
        // Owner-action routes require exact authored identity; never generate
        // an anonymous callback ID from labels, positions, or glyph captions.
        let id=required_key("id")?;
        checked(!id.starts_with("__rune_anon_"),INVALID_SCHEMA)?;
        let label=node.attribute("label").ok_or(INVALID_SCHEMA)?;
        checked(!label.trim().is_empty() && text_ok(label,MAX_LABEL), INVALID_SCHEMA)?;
        let on_draft=required_key("onDraft")?;
        let on_submit=required_key("onSubmit")?;
        let presentation=match node.attribute("presentation") {
            None|Some("composite")=>SearchPresentation::Composite,
            Some("editorOnly")=>SearchPresentation::EditorOnly,
            _=>return Err(INVALID_SCHEMA),
        };
        let on_clear=if presentation==SearchPresentation::Composite {Some(required_key("onClear")?)}
            else {checked(node.attribute("onClear").is_none(),INVALID_SCHEMA)?;None};
        // Do not accept legacy editor onChange or generic onAction here.
        // The enclosing Builder also validates these common fields. Keep
        // isolated metadata parsing fail-closed on the same exact syntax.
        for attr in ["tag","tooltip"] {
            checked(node.attribute(attr).is_none_or(|t|text_ok(t,MAX_LABEL)),INVALID_SCHEMA)?;
        }
        for attr in ["getLabel","getVisible","getEnabled"] {
            checked(node.attribute(attr).is_none_or(key_ok),INVALID_SCHEMA)?;
        }
        let _=parse_bool(node.attribute("visible"),true)?;
        let _=parse_bool(node.attribute("enabled"),true)?;
        if let Some(k)=node.attribute("keytip") {
            let canonical=k.to_uppercase();
            checked(!canonical.is_empty() && keytip_ok(&canonical),INVALID_SCHEMA)?;
        }
        let max_length=node.attribute("maxLength").unwrap_or("256").parse::<usize>().map_err(|_|OUT_OF_RANGE)?;
        checked((1..=MAX_TEXT_SCALARS).contains(&max_length),OUT_OF_RANGE)?;
        let width=node.attribute("width").unwrap_or("120").parse::<u16>().map_err(|_|OUT_OF_RANGE)?;
        checked((24..=2048).contains(&width),OUT_OF_RANGE)?;
        let text=node.attribute("text").unwrap_or("");
        let input_policy=SearchInputPolicy::from_xml(node,max_length)?;
        input_policy.validate(text,max_length)?;
        let value_state=SearchValueState::from_xml(node.attribute("valueState"))?;
        value_state.validate(text)?;
        let shift_enter=parse_bool(node.attribute("shiftEnter"),false)?;
        let clear_visibility=if presentation==SearchPresentation::Composite {
            Some(SearchClearVisibility::parse(node.attribute("clearVisibility"))?)
        } else {checked(node.attribute("clearVisibility").is_none(),INVALID_SCHEMA)?;None};
        if presentation==SearchPresentation::EditorOnly {
            checked(!node.children().any(|n|n.is_element()),INVALID_SCHEMA)?;
            return Ok(Self{presentation,text:text.into(),value_state,width,max_length,shift_enter,clear_visibility,input_policy,
                on_draft,on_submit,on_clear,submit:None,clear:None});
        }
        // Structural preflight before any icon preparation. The enclosing
        // Builder owns this asset transaction; any failure discards it.
        let mut submit_node=None;
        let mut clear_node=None;
        for child in node.children().filter(Node::is_element) {
            checked(child.tag_name().name()=="glyph" && child.tag_name().namespace()==ns, INVALID_SCHEMA)?;
            match child.attribute("role") {
                Some("submit") if submit_node.is_none()=>submit_node=Some(child),
                Some("clear") if clear_node.is_none()=>clear_node=Some(child),
                _=>return Err(INVALID_SCHEMA),
            }
        }
        let submit_node=submit_node.ok_or(INVALID_SCHEMA)?;
        let clear_node=clear_node.ok_or(INVALID_SCHEMA)?;
        let (submit_role,submit)=SearchGlyph::from_xml(submit_node,ns,assets)?;
        let (clear_role,clear)=SearchGlyph::from_xml(clear_node,ns,assets)?;
        checked(submit_role==GlyphRole::Submit&&clear_role==GlyphRole::Clear,INVALID_SCHEMA)?;
        Ok(Self{presentation,text:text.into(),value_state,width,max_length,shift_enter,clear_visibility,input_policy,
            on_draft,on_submit,on_clear,submit:Some(submit),clear:Some(clear)})
    }

    pub(crate) fn accepts_draft(&self,text:&str)->Result<(),Code>{
        self.input_policy.validate(text,self.max_length)
    }
    pub(crate) fn clear_visible(&self)->bool { self.clear_visible_for(&self.text) }
    pub(crate) fn is_editor_only(&self)->bool { self.presentation==SearchPresentation::EditorOnly }
    pub(crate) fn clear_visible_for(&self,text:&str)->bool {
        self.clear.is_some() && self.clear_visibility.is_some_and(|v|v.visible(text))
    }

    /// Includes all dynamic non-raster search metadata. Raster source bytes
    /// are independently bounded by the transaction-wide IconAssets.
    pub(super) fn text_bytes(&self) -> usize {
        let glyph = |g: &SearchGlyph| {
            g.label.len() + g.tooltip.as_ref().map_or(0, String::len) + match &g.icon {
                RibbonIcon::Font { family, glyph, .. } => family.len() + glyph.len(),
                _ => 0,
            }
        };
        self.text.len() + self.on_draft.len() + self.on_submit.len() + self.on_clear.as_ref().map_or(0,String::len)
            + self.submit.as_ref().map_or(0,&glyph) + self.clear.as_ref().map_or(0,glyph)
    }

    /// Seed/keep both internal glyphs when the enclosing Ribbon candidate
    /// model revalidates its asset transaction, including unchanged controls.
    pub(super) fn seed_assets(&self,assets:&mut IconAssets){
        for g in self.submit.iter().chain(self.clear.iter()) {assets.seed(&g.icon);}
    }
    pub(super) fn keep_assets(&self,assets:&mut IconAssets)->Result<(),Code>{
        for g in self.submit.iter().chain(self.clear.iter()) {assets.keep(&g.icon)?;}
        Ok(())
    }

    /// Source-origin model replacement only. The host must not call this as
    /// a substitute for source acceptance of a provisional renderer draft.
    /// Route incarnation/change/submit policy is immutable for this model;
    /// policy or callback changes require new source route registration.
    pub(super) fn apply_owner_patch(&self,patch:SearchBoxPatch,assets:&mut IconAssets)->Result<Self,Code>{
        let patch=patch.0;
        // A newly authored text, including explicitly empty text, defaults
        // to Text. A nontext state is never silently coerced from old text.
        let value_state=patch.value_state.unwrap_or(if patch.text.is_some(){SearchValueState::Text}else{self.value_state});
        let text=patch.text.unwrap_or_else(||self.text.clone());
        value_state.validate(&text)?;
        let width=patch.width.unwrap_or(self.width);
        let max_length=patch.max_length.unwrap_or(self.max_length);
        checked((1..=MAX_TEXT_SCALARS).contains(&max_length),OUT_OF_RANGE)?;
        checked((24..=2048).contains(&width),OUT_OF_RANGE)?;
        self.input_policy.validate(&text,max_length)?;
        let (submit,clear)=if self.is_editor_only(){
            checked(patch.submit.is_none()&&patch.clear.is_none(),INVALID_SCHEMA)?;
            (None,None)
        }else{(
            Some(self.submit.as_ref().ok_or(INVALID_SCHEMA)?.apply(patch.submit.unwrap_or_default(),assets)?),
            Some(self.clear.as_ref().ok_or(INVALID_SCHEMA)?.apply(patch.clear.unwrap_or_default(),assets)?),
        )};
        Ok(Self{text,value_state,width,max_length,submit,clear,..self.clone()})
    }
}

impl RibbonModel {
    fn current_search(&self,id:&str)->Result<(&RibbonControl,&SearchBox),Code>{
        let c=self.controls.get(id).ok_or(UNKNOWN_CONTROL)?;
        checked(c.kind==RibbonKind::SearchBox,INVALID_SCHEMA)?;
        checked(self.can_activate(id),STALE)?;
        Ok((c.as_ref(),c.search_box.as_ref().ok_or(INVALID_SCHEMA)?))
    }

    /// Pure candidate from one actual current renderer occurrence. No
    /// optimistic document update, source receipt or command dispatch here.
    /// The caller must reserve the matching SearchSubmit native proof first;
    /// the host's existing FIFO spends that exact receipt before business.
    /// Explicit unchanged or empty Enter remains distinct from a draft change.
    pub(crate) fn search_submit_offer(&self,id:&str,raw:String,value_state:SearchValueState,
        trigger:SearchSubmitTrigger)->Result<Option<Value>,Code>{
        let (c,spec)=self.current_search(id)?;
        spec.accepts_draft(&raw)?;value_state.validate(&raw)?;
        match trigger {
            SearchSubmitTrigger::Enter=>{},
            SearchSubmitTrigger::ShiftEnter=>checked(spec.shift_enter,INVALID_SCHEMA)?,
            SearchSubmitTrigger::Glyph=>checked(spec.presentation==SearchPresentation::Composite && spec.submit.is_some(),INVALID_SCHEMA)?,
        }
        let differs=spec.text!=raw||spec.value_state!=value_state;
        Ok(Some(json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":spec.on_submit,
            "generation":self.generation,"revision":self.revision,"phase":"request",
            "search_text":raw,"search_value_state":value_state,"search_trigger":trigger,
            "candidate_differs":differs,"previous_search_text":spec.text,"previous_search_value_state":spec.value_state})))
    }

    /// Separate presentation-only owner intent. A caller must attest its
    /// exact actual text/glyph occurrence; neither branch can create a submit
    /// receipt. Clear has an explicit Null result, not synthesized empty text.
    pub(crate) fn search_local_offer(&self,id:&str,intent:SearchLocalIntent)->Result<Option<Value>,Code>{
        let (c,spec)=self.current_search(id)?;
        let (phase,callback,raw,state)=match intent {
            SearchLocalIntent::Draft(raw)=>{
                spec.accepts_draft(&raw)?;
                // Exact prior completed local draft is deduped by the retained renderer, not this immutable owner baseline.
                ("draft",spec.on_draft.as_str(),raw,SearchValueState::Text)
            },
            SearchLocalIntent::Clear{actual_draft}=>{
                spec.accepts_draft(&actual_draft)?;
                checked(spec.clear_visible_for(&actual_draft),STALE)?;
                ("clear",spec.on_clear.as_deref().ok_or(INVALID_SCHEMA)?,String::new(),SearchValueState::Null)
            }
        };
        Ok(Some(json!({"id":id,"kind":c.kind,"tag":c.tag,"callback":callback,
            "generation":self.generation,"revision":self.revision,"phase":phase,
            "search_text":raw,"search_value_state":state,"previous_search_text":spec.text,
            "previous_search_value_state":spec.value_state})))
    }
}

// Strict model patch metadata; the existing outer ControlPatch supplies the
// authoritative target/revision and distinguishes source replacement.
fn present<'de,D,T>(d:D)->Result<Option<T>,D::Error>
where D:serde::Deserializer<'de>,T:Deserialize<'de>{
    T::deserialize(d).map(Some)
}
// Serde's derived struct visitor also accepts positional JSON sequences.
// Restrict both public patch boundaries to named maps before delegating to
// deny_unknown_fields / duplicate-field checks on the actual fields.
fn named_record<'de,D,T>(d:D,name:&'static str)->Result<T,D::Error>
where D:serde::Deserializer<'de>,T:Deserialize<'de>{
    struct Named<T>(std::marker::PhantomData<T>, &'static str);
    impl<'de,T:Deserialize<'de>> serde::de::Visitor<'de> for Named<T>{
        type Value=T;
        fn expecting(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{f.write_str(self.1)}
        fn visit_map<M:serde::de::MapAccess<'de>>(self,m:M)->Result<T,M::Error>{
            T::deserialize(serde::de::value::MapAccessDeserializer::new(m))
        }
    }
    d.deserialize_map(Named(std::marker::PhantomData,name))
}
fn present_icon<'de,D:serde::Deserializer<'de>>(d:D)->Result<Option<IconInput>,D::Error>{
    named_record(d,"named search icon patch").map(Some)
}
#[derive(Default)]
pub(crate) struct SearchGlyphPatch(SearchGlyphPatchFields);
impl<'de> Deserialize<'de> for SearchGlyphPatch {
    fn deserialize<D:serde::Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        named_record(d,"named search glyph patch").map(Self)
    }
}
#[derive(Default,Deserialize)]
#[serde(deny_unknown_fields)]
struct SearchGlyphPatchFields {
    #[serde(default,deserialize_with="present")]
    label:Option<String>,
    #[serde(default,deserialize_with="present")]
    tooltip:Option<Option<String>>,
    #[serde(default,deserialize_with="present")]
    width:Option<u16>,
    #[serde(default,deserialize_with="present_icon")]
    icon:Option<IconInput>,
}
#[derive(Default)]
pub(crate) struct SearchBoxPatch(SearchBoxPatchFields);
impl<'de> Deserialize<'de> for SearchBoxPatch {
    fn deserialize<D:serde::Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        named_record(d,"named search box patch").map(Self)
    }
}
#[derive(Default,Deserialize)]
#[serde(deny_unknown_fields)]
struct SearchBoxPatchFields {
    #[serde(default,deserialize_with="present")]
    text:Option<String>,
    #[serde(default,deserialize_with="present")]
    value_state:Option<SearchValueState>,
    #[serde(default,deserialize_with="present")]
    width:Option<u16>,
    #[serde(default,deserialize_with="present")]
    max_length:Option<usize>,
    #[serde(default,deserialize_with="present")]
    submit:Option<SearchGlyphPatch>,
    #[serde(default,deserialize_with="present")]
    clear:Option<SearchGlyphPatch>,
}

#[cfg(test)]
#[path="ribbon_search_box_tests.rs"]
mod tests;
