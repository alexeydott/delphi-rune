// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Immutable, bounded owner-cell presentation. The source owns every displayed
//! value and sparse decoration; the renderer never reads a source cursor.
//! The actor independently authorizes only explicitly actionable, drawn icons.
use crate::{Code, INVALID_SCHEMA, OUT_OF_RANGE, UNSUPPORTED};
use crate::data_nav::{Column, Row};
use crate::owner_cell::{Cell, valid_key};
use crate::owner_cell_wire::Object;
use crate::ribbon::{IconAssets, IconInput, RibbonIcon};
use serde::{Deserialize, Deserializer, Serialize, Serializer, de::{self, SeqAccess, Visitor}};
use std::{collections::{BTreeMap, HashMap, HashSet}, fmt, marker::PhantomData};

pub(crate) const DEFAULT_ROW_HEIGHT: f32 = 28.;
const MAX_ROWS: usize = 4096;
const MAX_COLUMNS: usize = 64;
const MAX_CHROME_COLUMNS: usize = 256;
const MAX_CHROME_TEXT: usize = 4096;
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
fn header_filters<'de,D:Deserializer<'de>>(d:D)->Result<Vec<HeaderFilter>,D::Error>{
    named_sequence::<D,HeaderFilter,MAX_COLUMNS>(d)
}
/// An internal read-only, complete visual preview of an integrated grid header.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ChromeColumn {
    pub(crate) key:String,pub(crate) caption:String,pub(crate) visible:bool,
    // Omitted when filtering is not available; empty means an empty displayed
    // value, not an instruction to clear an owner criterion.
    #[serde(default,deserialize_with="present",skip_serializing_if="Option::is_none")]
    pub(crate) filter_text:Option<String>,
}
fn chrome_columns<'de,D:Deserializer<'de>>(d:D)->Result<Vec<ChromeColumn>,D::Error>{
    named_sequence::<D,ChromeColumn,MAX_CHROME_COLUMNS>(d)
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct GridChromePreview {
    pub(crate) instance:String,
    #[serde(deserialize_with="chrome_columns")]pub(crate) columns:Vec<ChromeColumn>,
    pub(crate) summary:String,
}
impl GridChromePreview {
    pub(crate) fn column(&self,key:&str)->Option<&ChromeColumn>{self.columns.iter().find(|c|c.key==key)}
    fn validate(&self,columns:&[Column],total:&mut usize)->Result<(),Code>{
        if self.columns.len()>MAX_CHROME_COLUMNS{return Err(OUT_OF_RANGE)}
        fn display(s:&str)->bool{
            s.len()<=MAX_CHROME_TEXT&&!s.chars().any(|c|c.is_control()||matches!(c,'\u{2028}'|'\u{2029}'))
        }
        if !valid_key(&self.instance)||!display(&self.summary){return Err(INVALID_SCHEMA)}
        charge(total,self.instance.len()+self.summary.len())?;
        let mut keys=HashSet::new();let mut visible=HashSet::new();
        // Catalogue declaration order is independent of current visual order.
        for c in &self.columns{
            if !valid_key(&c.key)||!explicit_name(&c.caption)||!keys.insert(c.key.as_str())||
                c.filter_text.as_ref().is_some_and(|s|!display(s)){return Err(INVALID_SCHEMA)}
            if c.visible{visible.insert(c.key.as_str());}
            charge(total,c.key.len()+c.caption.len()+c.filter_text.as_ref().map_or(0,|s|s.len()))?;
        }
        if visible.len()!=columns.len()||columns.iter().any(|c|!visible.contains(c.key.as_str())||
            self.column(&c.key).is_none_or(|v|v.caption!=c.label)){return Err(INVALID_SCHEMA)}
        Ok(())
    }
}
/// Optional local-view affordance, authored from the exact owner column catalog.
/// Presence means eligible; active indicates a committed filter, not a pending draft.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeaderFilter {
    pub(crate) column:String,pub(crate) active:bool,pub(crate) accessible_name:String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Mode { Text, Blank, IconOnly, IconText }
impl<'de> Deserialize<'de> for Mode {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=Mode;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("text, blank, icon_only or icon_text")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<Mode,E>{match v{"text"=>Ok(Mode::Text),"blank"=>Ok(Mode::Blank),"icon_only"=>Ok(Mode::IconOnly),"icon_text"=>Ok(Mode::IconText),_=>Err(E::custom("invalid presentation mode"))}}
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum HintRegion { Cell, Icon, LeadingCenter }
impl<'de> Deserialize<'de> for HintRegion {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=HintRegion;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("cell, icon or leading_center")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<HintRegion,E>{match v{"cell"=>Ok(HintRegion::Cell),"icon"=>Ok(HintRegion::Icon),"leading_center"=>Ok(HintRegion::LeadingCenter),_=>Err(E::custom("invalid hint region"))}}
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Hint {
    pub(crate) region:HintRegion,pub(crate) text:String,
    #[serde(default,deserialize_with="present",skip_serializing_if="Option::is_none")]pub(crate) width_dip:Option<f32>,
    #[serde(default,deserialize_with="present",skip_serializing_if="Option::is_none")]pub(crate) height_dip:Option<f32>,
}

/// Explicit source-authored action geometry, not a pointer report. The
/// runtime must independently attest its actual full clipped band and pick.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum RegionKind { LeadingBand }
impl<'de> Deserialize<'de> for RegionKind {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=RegionKind;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("leading_band")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<RegionKind,E>{if v=="leading_band"{Ok(RegionKind::LeadingBand)}else{Err(E::custom("invalid action region"))}}
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ActionRegion {pub(crate) kind:RegionKind,pub(crate) width_dip:f32,pub(crate) requires_art:bool}

/// Opaque source color role; no alpha/premultiplication or implicit blending.
/// Canonical wire is a six-digit, lower-case #RRGGBB string.
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub(crate) struct Rgb(u32);
impl Serialize for Rgb {
    fn serialize<S:Serializer>(&self,s:S)->Result<S::Ok,S::Error>{s.serialize_str(&format!("#{:06x}",self.0))}
}
impl<'de> Deserialize<'de> for Rgb {
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value=Rgb;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("opaque #RRGGBB color")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<Rgb,E>{
                let b=v.as_bytes();if b.len()!=7||b[0]!=b'#'||!b[1..].iter().all(u8::is_ascii_hexdigit){return Err(E::custom("invalid opaque cell color"))}
                u32::from_str_radix(&v[1..],16).map(Rgb).map_err(E::custom)
            }
        }
        d.deserialize_str(V)
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ColorRole {
    #[serde(default,deserialize_with="present",skip_serializing_if="Option::is_none")]pub(crate) background:Option<Rgb>,
    #[serde(default,deserialize_with="present",skip_serializing_if="Option::is_none")]pub(crate) foreground:Option<Rgb>,
}
impl ColorRole {fn empty(&self)->bool{self.background.is_none()&&self.foreground.is_none()}}
/// Color state can follow the exact active cell or an explicitly authored
/// active-row appearance. This never changes the semantic active cell.
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq,Serialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum ColorScope { #[default] ActiveCell,ActiveRow }
impl ColorScope{
    fn default_scope(&self)->bool{*self==Self::ActiveCell}
    pub(crate) fn selected(self,active_cell:bool,active_row:bool)->bool{
        match self{Self::ActiveCell=>active_cell,Self::ActiveRow=>active_row}
    }
}
impl<'de> Deserialize<'de> for ColorScope{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct V;
        impl<'de> Visitor<'de> for V{
            type Value=ColorScope;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("active_cell or active_row")}
            fn visit_str<E:de::Error>(self,v:&str)->Result<ColorScope,E>{match v{"active_cell"=>Ok(ColorScope::ActiveCell),"active_row"=>Ok(ColorScope::ActiveRow),_=>Err(E::custom("invalid color selected scope"))}}
        }
        d.deserialize_str(V)
    }
}
/// Normal and selected roles are independent source-authored final colors.
/// An omitted role falls back to the corresponding theme role, never to an
/// implicit blend with the source normal color.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct CellColors {
    #[serde(default,skip_serializing_if="ColorScope::default_scope")]pub(crate) selected_scope:ColorScope,
    #[serde(default,deserialize_with="present_named",skip_serializing_if="Option::is_none")]pub(crate) base:Option<ColorRole>,
    #[serde(default,deserialize_with="present_named",skip_serializing_if="Option::is_none")]pub(crate) selected:Option<ColorRole>,
}
impl CellColors {
    fn valid(&self)->bool{(self.base.is_some()||self.selected.is_some())&&self.base.as_ref().is_none_or(|r|!r.empty())&&self.selected.as_ref().is_none_or(|r|!r.empty())}
    pub(crate) fn resolved(&self,selected:bool,theme_background:u32,theme_foreground:u32)->(u32,u32){
        let role=if selected{self.selected.as_ref()}else{self.base.as_ref()};
        (role.and_then(|r|r.background).map_or(theme_background,|c|c.0),role.and_then(|r|r.foreground).map_or(theme_foreground,|c|c.0))
    }
}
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
    #[serde(default,deserialize_with="present_named")]action_region:Option<ActionRegion>,
    #[serde(default,deserialize_with="present_named")]colors:Option<CellColors>,
}
/// Complete optional presentation; omission from a replacement means plain
/// cells, explicit null and positional/nested alternative forms are invalid.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Input {
    #[serde(deserialize_with="assets")]assets:Vec<AssetInput>,
    #[serde(deserialize_with="heights")]row_heights:Vec<RowHeight>,
    #[serde(deserialize_with="cells")]cells:Vec<CellInput>,
    #[serde(default,deserialize_with="header_filters")]header_filters:Vec<HeaderFilter>,
    #[serde(default,deserialize_with="present_named")]grid_chrome_preview:Option<GridChromePreview>,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
struct Asset {key:String,icon:RibbonIcon}
#[derive(Clone, Debug, PartialEq, Serialize)]
pub(crate) struct Decoration {
    pub(crate) row:String,pub(crate) column:String,pub(crate) mode:Mode,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) icon:Option<String>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) icon_size:Option<u16>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) gap:Option<u16>,
    pub(crate) wrap:bool,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) accessible_name:Option<String>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) hint:Option<Hint>,
    pub(crate) icon_action:bool,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) action_region:Option<ActionRegion>,
    #[serde(skip_serializing_if="Option::is_none")]pub(crate) colors:Option<CellColors>,
}
/// Immutable resolved candidate, indexed by exact page order only after stable
/// key validation. Public readback serializes actual source keys, never these
/// indices or raster handles. The controller may compare by detached contents.
#[derive(Clone, Debug, PartialEq, Serialize)]
pub(crate) struct Presentation {
    assets:Vec<Asset>,row_heights:Vec<RowHeight>,cells:Vec<Decoration>,
    #[serde(skip_serializing_if="Vec::is_empty")]header_filters:Vec<HeaderFilter>,
    #[serde(skip_serializing_if="Option::is_none")]grid_chrome_preview:Option<GridChromePreview>,
    #[serde(skip)]header_filters_by_index:HashMap<usize,usize>,
    #[serde(skip)]assets_by_key:BTreeMap<String,usize>,
    #[serde(skip)]cells_by_index:HashMap<(usize,usize),usize>,
    #[serde(skip)]prefix:Vec<f64>,
}
fn plain(s:&str,max:usize)->bool{
    !s.trim().is_empty() && s.len()<=max && !s.chars().any(|c|c.is_control()||matches!(c,'\u{2028}'|'\u{2029}'))
}
// New visually blank and art-independent actionable regions require a
// meaningful explicit name with an actual Unicode letter or number. Retain
// previously accepted icon-only/plain accessibility contracts unchanged.
fn explicit_name(s:&str)->bool{plain(s,MAX_NAME_BYTES)&&s.chars().any(char::is_alphanumeric)}
fn bounded_region(v:f32,extent:f32)->bool{v.is_finite()&&extent.is_finite()&&(4. ..=128.).contains(&v)&&v<=extent}
// Preserve V4 caption/icon layout for existing modes. A required-art band
// may not rely on shrinking or moving an authored icon to fit. Validate
// the unshrunk extent; actual Drawn holder containment remains mandatory.
fn required_art_fits(mode:Mode,w:f32,h:f32,size:u16,gap:u16,band:f32)->bool{
    let art=f32::from(size);
    let px=5_f32.min(w*0.25);let py=5_f32.min(h*0.25);
    let aw=(w-2.*px).max(0.);let ah=(h-2.*py).max(0.);
    if art<1.||art>aw||art>ah{return false}
    match mode{
        Mode::IconOnly=>(w+art)*0.5<=band,
        Mode::IconText=>{
            let gap=f32::from(gap).min((aw-2.).max(0.)/3.);
            art<=(aw-gap).max(0.)/2.&&px+art<=band
        }
        _=>false
    }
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
        Self::prepare_at_heights(input,rows,columns,press,old,None,DEFAULT_ROW_HEIGHT)
    }
    /// Windowed source uses one exact uniform global row extent. A sparse
    /// page must not guess other row heights or carry per-page overrides.
    pub(crate) fn prepare_uniform(input:Input,rows:&[Row],columns:&[Column],press:bool,old:Option<&Self>,height_dip:u32)->Result<Self,Code>{
        if !(12..=512).contains(&height_dip){return Err(OUT_OF_RANGE)}
        if !input.row_heights.is_empty()||!input.header_filters.is_empty()||input.grid_chrome_preview.is_some(){return Err(UNSUPPORTED)}
        Self::prepare_at_heights(input,rows,columns,press,old,None,height_dip as f32)
    }
    /// Source-window global immutable extent index supplies the actual
    /// loaded row heights. A second local height declaration is rejected.
    pub(crate) fn prepare_measured(input:Input,rows:&[Row],columns:&[Column],press:bool,old:Option<&Self>,heights:&[f32])->Result<Self,Code>{
        if !input.row_heights.is_empty()||!input.header_filters.is_empty()||input.grid_chrome_preview.is_some(){return Err(UNSUPPORTED)}
        if heights.len()!=rows.len()||heights.iter().any(|h|!h.is_finite()||!(12. ..=512.).contains(h)){return Err(OUT_OF_RANGE)}
        Self::prepare_at_heights(input,rows,columns,press,old,Some(heights),DEFAULT_ROW_HEIGHT)
    }
    fn prepare_at_heights(input:Input, rows:&[Row], columns:&[Column], press:bool, old:Option<&Self>,measured:Option<&[f32]>,default_height:f32)->Result<Self,Code>{
        // Art-independent native source actions remain unsupported until the actual source oracle.

        if rows.len()>MAX_ROWS||columns.len()>MAX_COLUMNS||input.assets.len()>MAX_ASSETS||input.row_heights.len()>MAX_ROWS||input.cells.len()>MAX_DECORATIONS||input.header_filters.len()>MAX_COLUMNS{return Err(OUT_OF_RANGE)}
        let by_row:HashMap<_,_>=rows.iter().enumerate().map(|(i,r)|(r.key.as_str(),i)).collect();
        let by_col:HashMap<_,_>=columns.iter().enumerate().map(|(i,c)|(c.key.as_str(),i)).collect();
        if by_row.len()!=rows.len()||by_col.len()!=columns.len()||rows.iter().any(|r|r.cells.len()!=columns.len()){return Err(INVALID_SCHEMA)}
        let mut total=0usize;
        let grid_chrome_preview=input.grid_chrome_preview;
        if let Some(preview)=&grid_chrome_preview{
            // No mixed actionable legacy header or body-press profile in the
            // internal visual smoke. An omitted opt-in leaves old behavior intact.
            if press||!input.header_filters.is_empty(){return Err(UNSUPPORTED)}
            preview.validate(columns,&mut total)?;
        }
        let mut header_entries=BTreeMap::new();
        for h in input.header_filters{
            if !valid_key(&h.column)||!explicit_name(&h.accessible_name){return Err(INVALID_SCHEMA)}
            let index=*by_col.get(h.column.as_str()).ok_or(INVALID_SCHEMA)?;
            charge(&mut total,h.column.len()+h.accessible_name.len())?;
            if header_entries.insert(index,h).is_some(){return Err(INVALID_SCHEMA)}
        }
        let mut header_filters=Vec::with_capacity(header_entries.len());let mut header_filters_by_index=HashMap::with_capacity(header_entries.len());
        for(index,h)in header_entries{header_filters_by_index.insert(index,header_filters.len());header_filters.push(h)}
        let mut pending_assets=BTreeMap::new();
        for a in input.assets{
            if !valid_key(&a.key){return Err(INVALID_SCHEMA)}
            charge(&mut total,a.key.len())?;charge(&mut total,icon_metadata(&a.icon))?;
            if pending_assets.insert(a.key,a.icon).is_some(){return Err(INVALID_SCHEMA)}
        }
        let mut row_heights=BTreeMap::new();
        let mut actual=measured.map_or_else(||vec![default_height;rows.len()],|h|h.to_vec());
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
            let width=columns[index.1].width;
            let height=(prefix[index.0+1]-prefix[index.0]) as f32;
            if let Some(hint)=&c.hint{
                if !valid_hint(&hint.text){return Err(INVALID_SCHEMA)}charge(&mut total,hint.text.len())?;
                match hint.region{
                    HintRegion::Cell|HintRegion::Icon if hint.width_dip.is_some()||hint.height_dip.is_some()=>return Err(INVALID_SCHEMA),
                    HintRegion::LeadingCenter=>{
                        let (w,h)=hint.width_dip.zip(hint.height_dip).ok_or(INVALID_SCHEMA)?;
                        if !bounded_region(w,width)||!bounded_region(h,height){return Err(OUT_OF_RANGE)}
                        charge(&mut total,32)?;
                    }
                    _=>{}
                }
            }
            if let Some(colors)=&c.colors{if !colors.valid(){return Err(INVALID_SCHEMA)}charge(&mut total,96)?;}
            match c.mode {
                Mode::Text|Mode::Blank if c.icon.is_some()||c.icon_size.is_some()||c.gap.is_some()||c.icon_action||c.hint.as_ref().is_some_and(|h|h.region==HintRegion::Icon)=>return Err(INVALID_SCHEMA),
                Mode::Blank if c.wrap||!c.accessible_name.as_deref().is_some_and(explicit_name)=>return Err(INVALID_SCHEMA),
                Mode::IconOnly if c.accessible_name.is_none()||c.wrap||c.gap.is_some()=>return Err(INVALID_SCHEMA),
                Mode::IconText if rows[index.0].cells[index.1].trim().is_empty()&&c.accessible_name.is_none()=>return Err(INVALID_SCHEMA),
                _=>{}
            }
            let has_icon=matches!(c.mode,Mode::IconOnly|Mode::IconText);
            if let Some(region)=&c.action_region{
                if c.icon_action||!press||(region.requires_art&&!has_icon){return Err(INVALID_SCHEMA)}
                if !bounded_region(region.width_dip,width){return Err(OUT_OF_RANGE)}
                if region.requires_art&&!required_art_fits(c.mode,width,height,c.icon_size.unwrap_or(16),c.gap.unwrap_or(4),region.width_dip){return Err(OUT_OF_RANGE)}
                if !region.requires_art{
                    if !c.accessible_name.as_deref().is_some_and(explicit_name){return Err(INVALID_SCHEMA)}
                    return Err(UNSUPPORTED)
                }
                charge(&mut total,48)?;
            }
            if has_icon{
                let key=c.icon.as_ref().ok_or(INVALID_SCHEMA)?;
                if !valid_key(key)||!pending_assets.contains_key(key){return Err(INVALID_SCHEMA)}
                // A font text holder alone is not proof of nonempty glyph paint. Existing icon actions and passive font artwork remain unchanged.
                if c.action_region.is_some()&&matches!(pending_assets.get(key),Some(IconInput::Font{..})){return Err(UNSUPPORTED)}
                charge(&mut total,key.len())?;used.insert(key.clone());if c.icon_action||c.action_region.as_ref().is_some_and(|r|r.requires_art){actionable.insert(key.clone());}
                if !(4..=96).contains(&c.icon_size.unwrap_or(16))||c.gap.unwrap_or(4)>32{return Err(OUT_OF_RANGE)}
            }
            if c.icon_action&&(!has_icon||!press){return Err(INVALID_SCHEMA)}
            let decoration=Decoration{row:cell.row,column:cell.column,mode:c.mode,icon:c.icon,
                icon_size:has_icon.then_some(c.icon_size.unwrap_or(16)),
                gap:(c.mode==Mode::IconText).then_some(c.gap.unwrap_or(4)),wrap:c.wrap,accessible_name:c.accessible_name,hint:c.hint,icon_action:c.icon_action,action_region:c.action_region,colors:c.colors};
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
        Ok(Self{assets,row_heights:row_heights.into_values().collect(),cells,header_filters,grid_chrome_preview,header_filters_by_index,assets_by_key,cells_by_index,prefix})
    }
    pub(crate) fn asset(&self,key:&str)->Option<&RibbonIcon>{Some(&self.assets[*self.assets_by_key.get(key)?].icon)}
    pub(crate) fn cell(&self,row:usize,column:usize)->Option<&Decoration>{self.cells.get(*self.cells_by_index.get(&(row,column))?)}
    pub(crate) fn row_extent(&self,row:usize)->Option<(f64,f32)>{let start=*self.prefix.get(row)?;let end=*self.prefix.get(row.checked_add(1)?)?;Some((start,(end-start) as f32))}
    pub(crate) fn icon_actions(&self)->impl Iterator<Item=Cell>+'_ {self.cells.iter().filter(|c|c.icon_action).map(|c|Cell{row:c.row.clone(),column:c.column.clone()})}
    pub(crate) fn region_actions(&self)->impl Iterator<Item=Cell>+'_ {self.cells.iter().filter(|c|c.action_region.is_some()).map(|c|Cell{row:c.row.clone(),column:c.column.clone()})}
    pub(crate) fn header_filter(&self,column:usize)->Option<&HeaderFilter>{self.header_filters.get(*self.header_filters_by_index.get(&column)?)}
    pub(crate) fn header_filter_actions(&self)->impl Iterator<Item=String>+'_ {self.header_filters.iter().map(|h|h.column.clone())}
    pub(crate) fn has_header_filters(&self)->bool{!self.header_filters.is_empty()}
    pub(crate) fn grid_chrome_preview(&self)->Option<&GridChromePreview>{self.grid_chrome_preview.as_ref()}
}

#[cfg(test)]
#[path="owner_cell_presentation_tests.rs"] mod tests;
