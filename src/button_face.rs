// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! An optional stock button face: one semantic button, caller-owned artwork.
//! The ordinary image API and legacy caption-only buttons remain independent.
use crate::{Code, UiNode, BAD_ARGUMENT, BAD_UTF8, INVALID_SCHEMA, OUT_OF_RANGE, UNKNOWN_CONTROL};
use crate::ribbon::{IconAssets, IconInput, RibbonIcon};
use serde::{Deserialize, Deserializer};
use serde::de::{self, MapAccess, SeqAccess, Visitor};
use std::{collections::BTreeMap, fmt, marker::PhantomData};

const MAX_FACES: usize = 4096;
const MAX_METADATA: usize = 1024 * 1024;
pub(crate) const MAX_PATCH_BYTES: usize = 2 * 1024 * 1024;
const MAX_CAPTION: usize = 4096;
const MAX_ACCESSIBLE_NAME: usize = 2048;

// Serde's derived structs also accept positional sequences. Require actual JSON
// objects at every new wire record boundary, without a JSON Value backbuffer.
#[derive(Clone, Debug)]
struct MapOnly<T>(T);
impl<'de, T: Deserialize<'de>> Deserialize<'de> for MapOnly<T> {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        struct MapVisitor<T>(PhantomData<T>);
        impl<'de, T: Deserialize<'de>> Visitor<'de> for MapVisitor<T> {
            type Value = MapOnly<T>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("an object")
            }
            fn visit_map<A: MapAccess<'de>>(self, a: A) -> Result<Self::Value, A::Error> {
                T::deserialize(de::value::MapAccessDeserializer::new(a)).map(MapOnly)
            }
        }
        d.deserialize_map(MapVisitor(PhantomData))
    }
}

fn present<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<Option<T>, D::Error> {
    T::deserialize(d).map(Some)
}
fn yes() -> bool { true }
fn icon_size() -> u16 { 16 }
fn icon_gap() -> u16 { 4 }

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum Position { #[default] Left, Right, Top, Bottom }
impl<'de> Deserialize<'de> for Position {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=Position;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("left, right, top or bottom")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<Position,E>{
                match v {"left"=>Ok(Position::Left),"right"=>Ok(Position::Right),
                    "top"=>Ok(Position::Top),"bottom"=>Ok(Position::Bottom),_=>Err(E::custom("invalid icon position"))}
            }
        }
        d.deserialize_str(V)
    }
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FaceInput {
    icon: MapOnly<IconInput>,
    #[serde(default, deserialize_with="present")]
    disabled_icon: Option<MapOnly<IconInput>>,
    #[serde(default="icon_size")]
    size: u16,
    #[serde(default="icon_gap")]
    gap: u16,
    #[serde(default)]
    position: Position,
    #[serde(default="yes")]
    caption_visible: bool,
    #[serde(default, deserialize_with="present")]
    accessible_name: Option<String>,
}

pub(crate) fn present_face<'de, D: Deserializer<'de>>(d: D) -> Result<Option<FaceInput>, D::Error> {
    MapOnly::<FaceInput>::deserialize(d).map(|x| Some(x.0))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Face {
    icon: RibbonIcon,
    disabled_icon: Option<RibbonIcon>,
    size: u16,
    gap: u16,
    position: Position,
    caption_visible: bool,
    accessible_name: Option<String>,
}

pub(crate) fn valid_plain(s: &str, max: usize) -> bool {
    s.len() <= max && !s.chars().any(|c| c.is_control() || matches!(c, '\u{2028}' | '\u{2029}'))
}
fn check_caption(caption: &str, name: Option<&str>) -> Result<(), Code> {
    if !valid_plain(caption, MAX_CAPTION) || name.is_some_and(|n|
        !valid_plain(n, MAX_ACCESSIBLE_NAME) || n.trim().is_empty()) ||
        (caption.trim().is_empty() && name.is_none()) {
        return Err(INVALID_SCHEMA);
    }
    Ok(())
}
fn font_bytes(icon: &RibbonIcon) -> usize {
    match icon { RibbonIcon::Font { family, glyph, .. } => family.len() + glyph.len(), _ => 0 }
}

impl Face {
    pub(crate) fn check_caption(&self, caption: &str) -> Result<(), Code> {
        check_caption(caption, self.accessible_name.as_deref())
    }
    pub(crate) fn label<'a>(&'a self, caption: &'a str) -> &'a str {
        self.accessible_name.as_deref().unwrap_or(caption)
    }
    fn symbol(&self, enabled: bool) -> &RibbonIcon {
        if enabled { &self.icon } else { self.disabled_icon.as_ref().unwrap_or(&self.icon) }
    }
    fn metadata(&self) -> usize {
        self.accessible_name.as_ref().map_or(0, String::len)
            + font_bytes(&self.icon) + self.disabled_icon.as_ref().map_or(0, font_bytes)
    }
}

#[derive(Default)]
pub(crate) struct Budget {
    assets: IconAssets,
    count: usize,
    metadata: usize,
}
impl Budget {
    fn account(&mut self, f: &Face) -> Result<(), Code> {
        self.count = self.count.checked_add(1).filter(|n| *n <= MAX_FACES).ok_or(OUT_OF_RANGE)?;
        self.metadata = self.metadata.checked_add(f.metadata())
            .filter(|n| *n <= MAX_METADATA).ok_or(OUT_OF_RANGE)?;
        Ok(())
    }
    fn seed(&mut self, f: &Face) {
        self.assets.seed(&f.icon);
        if let Some(i) = &f.disabled_icon { self.assets.seed(i); }
    }
    pub(crate) fn keep(&mut self, f: &Face, caption: &str) -> Result<(), Code> {
        f.check_caption(caption)?;
        self.account(f)?;
        self.assets.keep(&f.icon)?;
        if let Some(i) = &f.disabled_icon { self.assets.keep(i)?; }
        Ok(())
    }
    pub(crate) fn prepare(&mut self, input: FaceInput, caption: &str, old: Option<&Face>) -> Result<Face, Code> {
        check_caption(caption, input.accessible_name.as_deref())?;
        if self.count == MAX_FACES || !(4..=96).contains(&input.size) || input.gap > 32 {
            return Err(OUT_OF_RANGE);
        }
        let icon = self.assets.prepare(input.icon.0, old.map(|f| &f.icon))?;
        let disabled_icon = input.disabled_icon
            .map(|i| self.assets.prepare(i.0, old.and_then(|f| f.disabled_icon.as_ref())))
            .transpose()?;
        let face = Face { icon, disabled_icon, size:input.size, gap:input.gap,
            position:input.position, caption_visible:input.caption_visible,
            accessible_name:input.accessible_name };
        self.account(&face)?;
        Ok(face)
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct BoxRect { x:f32, y:f32, w:f32, h:f32 }
impl BoxRect {
    fn new(x:f32,y:f32,w:f32,h:f32)->Self { Self{x,y,w,h} }
    fn positive(self)->bool { self.w>=1. && self.h>=1. }
}
#[derive(Debug)]
struct Layout { icon: BoxRect, caption: Option<BoxRect> }

// DIP layout only: no host DPI derived from a stale monitor. Both painters use
// actual placed dimensions. Keep the two boxes disjoint, scale art down in a
// tight face, and let existing clipping/truncation policy apply to the caption.
fn layout(f: &Face, caption: &str, w:f32, h:f32) -> Layout {
    let px = 6_f32.min(w*0.25);
    let py = 4_f32.min(h*0.25);
    let aw = (w-2.*px).max(0.);
    let ah = (h-2.*py).max(0.);
    let art = f32::from(f.size).min(aw).min(ah);
    if !f.caption_visible || caption.is_empty() {
        return Layout{icon:BoxRect::new((w-art)/2.,(h-art)/2.,art,art),caption:None};
    }
    let horizontal = matches!(f.position,Position::Left|Position::Right);
    let main = if horizontal { aw } else { ah };
    let gap = f32::from(f.gap).min((main-2.).max(0.)/3.);
    let size = art.min((main-gap).max(0.)/2.);
    if size < 1. {
        return Layout{icon:BoxRect::new(px,py,0.,0.),caption:Some(BoxRect::new(px,py,aw,ah))};
    }
    let rest = (main-size-gap).max(0.);
    let (icon, cap) = match f.position {
        Position::Left => (BoxRect::new(px,py+(ah-size)/2.,size,size),BoxRect::new(px+size+gap,py,rest,ah)),
        Position::Right => (BoxRect::new(px+rest+gap,py+(ah-size)/2.,size,size),BoxRect::new(px,py,rest,ah)),
        Position::Top => (BoxRect::new(px+(aw-size)/2.,py,size,size),BoxRect::new(px,py+size+gap,aw,rest)),
        Position::Bottom => (BoxRect::new(px+(aw-size)/2.,py+rest+gap,size,size),BoxRect::new(px,py,aw,rest)),
    };
    Layout{icon,caption:Some(cap)}
}

pub(crate) fn paint(mut parent:rune::El, node:&UiNode, f:&Face, caption:&str,
    w:f32,h:f32,font:f32,ink:rune::Color,enabled:bool) -> rune::El {
    let boxes=layout(f,caption,w,h);
    if boxes.icon.positive() {
        let b=boxes.icon;
        if let Some(glyph)=crate::icon_paint::custom_symbol(f.symbol(enabled),b.w,ink) {
            parent=parent.child(glyph.absolute(b.x,b.y).inert().a11y_hidden());
        }
    }
    if let Some(b)=boxes.caption.filter(|b|b.positive()) {
        parent=parent.child(rune::text(caption.to_owned())
            .absolute(b.x,b.y).size(b.w,b.h).clip_rounded(0.)
            .font(crate::fonts::style(node,font))
            .color(ink).align(rune::Align::Center).align_y(rune::Align::Center)
            .truncate().inert().a11y_hidden());
    }
    parent
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PatchEntry {
    id: String,
    // Required member. Explicit null clears the face; omission is invalid.
    #[serde(deserialize_with="nullable_face")]
    face: Option<MapOnly<FaceInput>>,
    #[serde(default,deserialize_with="present")]
    text: Option<String>,
}
fn nullable_face<'de,D:Deserializer<'de>>(d:D)->Result<Option<MapOnly<FaceInput>>,D::Error>{
    Option::<MapOnly<FaceInput>>::deserialize(d)
}
struct Entries(Vec<PatchEntry>);
impl<'de> Deserialize<'de> for Entries {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=Entries;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("up to 4096 button assignments")}
            fn visit_seq<A:SeqAccess<'de>>(self,mut seq:A)->Result<Entries,A::Error>{
                let mut out=Vec::new();
                while let Some(MapOnly(entry))=seq.next_element::<MapOnly<PatchEntry>>()? {
                    if out.len()==MAX_FACES { return Err(de::Error::custom("too many button assignments")); }
                    out.push(entry);
                }
                Ok(Entries(out))
            }
        }
        d.deserialize_seq(V)
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Patch { buttons:Entries }

fn parse(bytes:&[u8])->Result<BTreeMap<String,PatchEntry>,Code>{
    if bytes.is_empty() { return Err(BAD_ARGUMENT); }
    if bytes.len()>MAX_PATCH_BYTES { return Err(OUT_OF_RANGE); }
    let s=std::str::from_utf8(bytes).map_err(|_|BAD_UTF8)?;
    let MapOnly(p)=serde_json::from_str::<MapOnly<Patch>>(s).map_err(|_|INVALID_SCHEMA)?;
    let mut entries=BTreeMap::new();
    for e in p.buttons.0 {
        if !valid_plain(&e.id,256)||e.id.trim().is_empty() { return Err(INVALID_SCHEMA); }
        if entries.insert(e.id.clone(),e).is_some(){return Err(INVALID_SCHEMA);}
    }
    Ok(entries)
}

type Plan = BTreeMap<String,(Option<Face>,Option<String>)>;
fn seed_tree(n:&UiNode,b:&mut Budget){
    if let Some(f)=&n.button_face { b.seed(f); }
    for child in &n.children { seed_tree(child,b); }
}
fn stage_tree(n:&UiNode,b:&mut Budget,entries:&mut BTreeMap<String,PatchEntry>,plan:&mut Plan)->Result<(),Code>{
    if let Some(e)=entries.remove(&n.name) {
        if n.kind!="button" || !n.children.is_empty(){return Err(UNKNOWN_CONTROL);}
        let caption=e.text.as_deref().unwrap_or_else(||n.display_text());
        let next=e.face.map(|f|b.prepare(f.0,caption,n.button_face.as_ref())).transpose()?;
        // Clearing a face may return to the original, unbounded legacy caption
        // API, but this new bounded wire still rejects control text/overlong text.
        if e.text.as_ref().is_some_and(|s|!valid_plain(s,MAX_CAPTION)){return Err(INVALID_SCHEMA);}
        if n.button_face!=next || e.text.as_ref().is_some_and(|s|s.as_str()!=n.display_text()){
            plan.insert(n.name.clone(),(next,e.text));
        }
    } else if let Some(f)=&n.button_face {
        b.keep(f,n.display_text())?;
    }
    for child in &n.children { stage_tree(child,b,entries,plan)?; }
    Ok(())
}
fn publish(n:&mut UiNode,plan:&mut Plan){
    if let Some((face,caption))=plan.remove(&n.name){
        n.button_face=face;
        if let Some(text)=caption { n.text=Some(text); }
    }
    for child in &mut n.children{publish(child,plan);}
}
fn apply(root:&mut UiNode,mut entries:BTreeMap<String,PatchEntry>)->Result<bool,Code>{
    if entries.is_empty(){return Ok(false);}
    let mut budget=Budget::default();
    seed_tree(root,&mut budget);
    let mut plan=Plan::new();
    stage_tree(root,&mut budget,&mut entries,&mut plan)?;
    if !entries.is_empty(){return Err(UNKNOWN_CONTROL);}
    if plan.is_empty(){return Ok(false);}
    // All allocation, decoding, validation and exact lookup precede publication.
    publish(root,&mut plan);
    debug_assert!(plan.is_empty());
    Ok(true)
}

/// Update a bounded complete set of ordinary button artwork/captions without
/// replacing the tree, reassigning event routes, or synthesizing user actions.
/// This synchronous FIFO write targets the current tree by exact ID, like other
/// stock visual writes. It is not an asynchronous epoch/CAS primitive.
/// Foreign callers must serialize tree replacement and discard retired writes;
/// the typed Pascal projection additionally checks its owner generation.
/// # Safety
/// A live host and `length` readable UTF-8 bytes are required; data is borrowed only for this call.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_patch_button_faces_v1(host:*mut crate::RuneHost,
    data:*const u8,length:usize)->Code {
    crate::call(||{
        let h=unsafe{crate::host_ref(host)?};
        if length>MAX_PATCH_BYTES{return Err(OUT_OF_RANGE);}
        if data.is_null()||length==0{return Err(BAD_ARGUMENT);}
        let entries=parse(unsafe{std::slice::from_raw_parts(data,length)})?;
        // Do not touch native source components; the FIFO owns Rune visual data.
        h.change_if(false,move|s|{
            let root=s.tree.as_mut().ok_or(UNKNOWN_CONTROL)?;
            apply(root,entries)
        })
    })
}

#[cfg(test)]
#[path="button_face_tests.rs"]
mod tests;
