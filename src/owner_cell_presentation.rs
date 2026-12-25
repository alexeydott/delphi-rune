// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Immutable, bounded owner-cell presentation. The source owns every displayed
//! value and sparse decoration; the renderer never reads a source cursor.
//! The actor independently authorizes only explicitly actionable, drawn icons.
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE};
use crate::data_nav::{Column, Row};
use crate::owner_cell::{Cell, valid_key};
use crate::owner_cell_wire::Object;
use crate::ribbon::{IconAssets, IconInput, RibbonIcon};
use serde::{Deserialize, Deserializer, Serialize, de::{self, SeqAccess, Visitor}};
use std::{collections::{BTreeMap, HashMap, HashSet}, fmt, marker::PhantomData};

pub(crate) const DEFAULT_ROW_HEIGHT: f32 = 28.;
const MAX_ROWS: usize = 4096;
const MAX_COLUMNS: usize = 64;
const MAX_ASSETS: usize = 128;
// A sparse decoration does not carry a duplicate raster or source per cell.
const MAX_DECORATIONS: usize = 32768;
const MAX_HINT_BYTES: usize = 4096;
const MAX_HINT_LINES: usize = 16;
const MAX_NAME_BYTES: usize = 2048;
const MAX_METADATA_BYTES: usize = 4 * 1024 * 1024;
pub(crate) const SEQUENCE_LIMIT: &str = "owner cell presentation sequence limit";

fn present<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<Option<T>, D::Error> {
    T::deserialize(d).map(Some)
}
fn present_named<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<Option<T>, D::Error> {
    Object::<T>::deserialize(d).map(|x| Some(x.0))
}
fn required_named<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<T, D::Error> {
    Object::<T>::deserialize(d).map(|x| x.0)
}
fn named_sequence<'de, D, T, const N: usize>(d: D) -> Result<Vec<T>, D::Error>
where D: Deserializer<'de>, T: Deserialize<'de> {
    struct B<T, const N: usize>(PhantomData<T>);
    impl<'de, T: Deserialize<'de>, const N: usize> Visitor<'de> for B<T, N> {
        type Value = Vec<T>;
        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            write!(f, "at most {N} named presentation records")
        }
        fn visit_seq<A: SeqAccess<'de>>(self, mut a: A) -> Result<Vec<T>, A::Error> {
            let mut v = Vec::new();
            while let Some(Object(next)) = a.next_element::<Object<T>>()? {
                if v.len() == N { return Err(de::Error::custom(SEQUENCE_LIMIT)); }
                v.push(next);
            }
            Ok(v)
        }
    }
    d.deserialize_seq(B::<T, N>(PhantomData))
}
fn assets<'de, D: Deserializer<'de>>(d:D) -> Result<Vec<AssetInput>,D::Error> {
    named_sequence::<D,AssetInput,MAX_ASSETS>(d)
}
fn heights<'de, D: Deserializer<'de>>(d:D) -> Result<Vec<RowHeight>,D::Error> {
    named_sequence::<D,RowHeight,MAX_ROWS>(d)
}
fn cells<'de, D: Deserializer<'de>>(d:D) -> Result<Vec<CellInput>,D::Error> {
    named_sequence::<D,CellInput,MAX_DECORATIONS>(d)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Mode { Text, IconOnly, IconText }
impl<'de> Deserialize<'de> for Mode {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=Mode;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("text, icon_only or icon_text")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<Mode,E>{match v{"text"=>Ok(Mode::Text),"icon_only"=>Ok(Mode::IconOnly),"icon_text"=>Ok(Mode::IconText),_=>Err(E::custom("invalid presentation mode"))}}
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum HintRegion { Cell, Icon }
impl<'de> Deserialize<'de> for HintRegion {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=HintRegion;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("cell or icon")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<HintRegion,E>{match v{"cell"=>Ok(HintRegion::Cell),"icon"=>Ok(HintRegion::Icon),_=>Err(E::custom("invalid hint region"))}}
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Hint { pub(crate) region:HintRegion, pub(crate) text:String }
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct AssetInput {key:String,#[serde(deserialize_with="required_named")]icon:IconInput}
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct RowHeight {row:String,height_dip:f32}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct CellInput {
    row:String,column:String,mode:Mode,
    #[serde(default,deserialize_with="present")]icon:Option<String>,
    #[serde(default,deserialize_with="present")]icon_size:Option<u16>,
    #[serde(default,deserialize_with="present")]gap:Option<u16>,
    #[serde(default)]wrap:bool,
    #[serde(default,deserialize_with="present")]accessible_name:Option<String>,
    #[serde(default,deserialize_with="present_named")]hint:Option<Hint>,
    #[serde(default)]icon_action:bool,
}
/// Complete optional presentation; omission from a replacement means plain
/// cells, explicit null and positional/nested alternative forms are invalid.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Input {
    #[serde(deserialize_with="assets")]assets:Vec<AssetInput>,
    #[serde(deserialize_with="heights")]row_heights:Vec<RowHeight>,
    #[serde(deserialize_with="cells")]cells:Vec<CellInput>,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
struct Asset {key:String,icon:RibbonIcon}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub(crate) struct Decoration {
    pub(crate) row:String,pub(crate) column:String,pub(crate) mode:Mode,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) icon:Option<String>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) icon_size:Option<u16>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) gap:Option<u16>,
    pub(crate) wrap:bool,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) accessible_name:Option<String>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) hint:Option<Hint>,
    pub(crate) icon_action:bool,
}
/// Immutable resolved candidate, indexed by exact page order only after stable
/// key validation. Public readback serializes actual source keys, never these
/// indices or raster handles. The controller may compare by detached contents.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub(crate) struct Presentation {
    assets:Vec<Asset>,row_heights:Vec<RowHeight>,cells:Vec<Decoration>,
    #[serde(skip)]assets_by_key:BTreeMap<String,usize>,
    #[serde(skip)]cells_by_index:HashMap<(usize,usize),usize>,
    #[serde(skip)]prefix:Vec<f64>,
}
fn plain(s:&str,max:usize)->bool{
    !s.trim().is_empty() && s.len()<=max && !s.chars().any(|c|c.is_control()||matches!(c,'\u{2028}'|'\u{2029}'))
}
fn valid_hint(s:&str)->bool{
    !s.trim().is_empty()&&s.len()<=MAX_HINT_BYTES&&s.split('\n').count()<=MAX_HINT_LINES&&
        !s.chars().any(|c|(c.is_control()&&c!='\n')||matches!(c,'\u{2028}'|'\u{2029}'))
}
fn charge(total:&mut usize,n:usize)->Result<(),Code>{
    *total=total.checked_add(n).filter(|&n|n<=MAX_METADATA_BYTES).ok_or(OUT_OF_RANGE)?;Ok(())
}
fn icon_metadata(icon:&IconInput)->usize{
    match icon {IconInput::Font{family,glyph}=>family.len()+glyph.len(),_=>0}
}
impl Presentation {
    pub(crate) fn prepare(input:Input, rows:&[Row], columns:&[Column], press:bool, old:Option<&Self>)->Result<Self,Code>{
        if rows.len()>MAX_ROWS||columns.len()>MAX_COLUMNS||input.assets.len()>MAX_ASSETS||input.row_heights.len()>MAX_ROWS||input.cells.len()>MAX_DECORATIONS{return Err(OUT_OF_RANGE)}
        let by_row:HashMap<_,_>=rows.iter().enumerate().map(|(i,r)|(r.key.as_str(),i)).collect();
        let by_col:HashMap<_,_>=columns.iter().enumerate().map(|(i,c)|(c.key.as_str(),i)).collect();
        if by_row.len()!=rows.len()||by_col.len()!=columns.len()||rows.iter().any(|r|r.cells.len()!=columns.len()){return Err(INVALID_SCHEMA)}
        let mut total=0usize;
        let mut pending_assets=BTreeMap::new();
        for a in input.assets{
            if !valid_key(&a.key){return Err(INVALID_SCHEMA)}
            charge(&mut total,a.key.len())?;charge(&mut total,icon_metadata(&a.icon))?;
            if pending_assets.insert(a.key,a.icon).is_some(){return Err(INVALID_SCHEMA)}
        }
        let mut row_heights=BTreeMap::new();
        let mut actual=vec![DEFAULT_ROW_HEIGHT;rows.len()];
        for h in input.row_heights{
            if !valid_key(&h.row){return Err(INVALID_SCHEMA)}
            let index=*by_row.get(h.row.as_str()).ok_or(INVALID_SCHEMA)?;
            if !h.height_dip.is_finite()||!(12. ..=512.).contains(&h.height_dip){return Err(OUT_OF_RANGE)}
            charge(&mut total,h.row.len())?;
            actual[index]=h.height_dip;
            if row_heights.insert(index,h).is_some(){return Err(INVALID_SCHEMA)}
        }
        let mut prefix=Vec::with_capacity(rows.len()+1);prefix.push(0.);
        for height in actual {
            let next=prefix.last().copied().unwrap_or(0.)+f64::from(height);
            // Explicit bounded finite page; no wrap/float overflow in later reveal.
            if !next.is_finite()||next>f64::from(crate::model::MAX_GEOMETRY){return Err(OUT_OF_RANGE)}
            prefix.push(next);
        }
        let mut used=HashSet::new();let mut actionable=HashSet::new();let mut entries=BTreeMap::new();
        for c in input.cells{
            let cell=Cell{row:c.row,column:c.column};
            if !cell.valid(){return Err(INVALID_SCHEMA)}
            let index=(*by_row.get(cell.row.as_str()).ok_or(INVALID_SCHEMA)?,*by_col.get(cell.column.as_str()).ok_or(INVALID_SCHEMA)?);
            charge(&mut total,cell.row.len()+cell.column.len())?;
            if c.accessible_name.as_ref().is_some_and(|s|!plain(s,MAX_NAME_BYTES)){return Err(INVALID_SCHEMA)}
            if let Some(name)=&c.accessible_name{charge(&mut total,name.len())?;}
            if let Some(hint)=&c.hint{if !valid_hint(&hint.text){return Err(INVALID_SCHEMA)}charge(&mut total,hint.text.len())?;}
            match c.mode {
                Mode::Text if c.icon.is_some()||c.icon_size.is_some()||c.gap.is_some()||c.icon_action||c.hint.as_ref().is_some_and(|h|h.region==HintRegion::Icon)=>return Err(INVALID_SCHEMA),
                Mode::IconOnly if c.accessible_name.is_none()||c.wrap||c.gap.is_some()=>return Err(INVALID_SCHEMA),
                Mode::IconText if rows[index.0].cells[index.1].trim().is_empty()&&c.accessible_name.is_none()=>return Err(INVALID_SCHEMA),
                _=>{}
            }
            let has_icon=c.mode!=Mode::Text;
            if has_icon{
                let key=c.icon.as_ref().ok_or(INVALID_SCHEMA)?;
                if !valid_key(key)||!pending_assets.contains_key(key){return Err(INVALID_SCHEMA)}
                charge(&mut total,key.len())?;used.insert(key.clone());if c.icon_action{actionable.insert(key.clone());}
                if !(4..=96).contains(&c.icon_size.unwrap_or(16))||c.gap.unwrap_or(4)>32{return Err(OUT_OF_RANGE)}
            }
            if c.icon_action&&(!has_icon||!press){return Err(INVALID_SCHEMA)}
            let decoration=Decoration{row:cell.row,column:cell.column,mode:c.mode,icon:c.icon,
                icon_size:has_icon.then_some(c.icon_size.unwrap_or(16)),
                gap:(c.mode==Mode::IconText).then_some(c.gap.unwrap_or(4)),wrap:c.wrap,accessible_name:c.accessible_name,hint:c.hint,icon_action:c.icon_action};
            if entries.insert(index,decoration).is_some(){return Err(INVALID_SCHEMA)}
        }
        // A complete candidate cannot retain orphan/removed assets. Decode only
        // after reference, key, extent and metadata checks all succeed.
        if used.len()!=pending_assets.len(){return Err(INVALID_SCHEMA)}
        let mut budget=IconAssets::default();
        if let Some(old)=old{for a in &old.assets{budget.seed(&a.icon)}}
        let mut assets=Vec::with_capacity(pending_assets.len());let mut assets_by_key=BTreeMap::new();
        for (key,source) in pending_assets {
            let previous=old.and_then(|o|o.asset(&key));
            let icon=budget.prepare(source,previous)?;
            // An entirely transparent decoded raster cannot be an actionable
            // icon. Geometry remains the hit authority, not an alpha mask;
            // passive transparent artwork in other controls is unchanged.
            if actionable.contains(&key)&&matches!(&icon,RibbonIcon::Png{raster,..}|RibbonIcon::Svg{raster,..} if !raster.has_ink()){return Err(INVALID_SCHEMA)}
            assets_by_key.insert(key.clone(),assets.len());assets.push(Asset{key,icon});
        }
        let mut cells=Vec::with_capacity(entries.len());let mut cells_by_index=HashMap::with_capacity(entries.len());
        for (index,entry) in entries{cells_by_index.insert(index,cells.len());cells.push(entry)}
        Ok(Self{assets,row_heights:row_heights.into_values().collect(),cells,assets_by_key,cells_by_index,prefix})
    }
    pub(crate) fn asset(&self,key:&str)->Option<&RibbonIcon>{Some(&self.assets[*self.assets_by_key.get(key)?].icon)}
    pub(crate) fn cell(&self,row:usize,column:usize)->Option<&Decoration>{self.cells.get(*self.cells_by_index.get(&(row,column))?)}
    pub(crate) fn row_extent(&self,row:usize)->Option<(f64,f32)>{let start=*self.prefix.get(row)?;let end=*self.prefix.get(row.checked_add(1)?)?;Some((start,(end-start) as f32))}
    pub(crate) fn icon_actions(&self)->impl Iterator<Item=Cell>+'_ {self.cells.iter().filter(|c|c.icon_action).map(|c|Cell{row:c.row.clone(),column:c.column.clone()})}
}

#[cfg(test)]
#[path="owner_cell_presentation_tests.rs"] mod tests;
