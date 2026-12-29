// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! D1 detached body-action model and validation. No callback, pointer route
//! or ordinary cell-controller admission here; the paired root worker owns
//! transition and exact owner evidence.
use super::{bounded_named,named,Header,PairStamp,Scope};
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE,UNSUPPORTED,
    data_nav::{Column,Row},owner_cell::{Capabilities,valid_key},
    owner_cell_wire::{Object,Patch,decode_nested_patch},owner_cell_presentation::Presentation,ribbon::RibbonIcon};
use serde::{Deserialize,Deserializer,Serialize,de};
use std::{collections::{HashMap,HashSet},io::{self,Write}};

pub(crate) const MAX_BODY_COMMANDS:usize=64;
pub(crate) const MAX_BODY_BINDINGS:usize=8192;
const MAX_BODY_PROFILE_BYTES:usize=4*1024*1024;
// Existing passive font holder is not proof of drawn glyph ink; exact same
// first-slice predicate in production and detached test, no font resolver.
fn validate_icon_anchor(icon:&RibbonIcon)->Result<(),Code>{
    match icon{
        RibbonIcon::Png{raster,..}|RibbonIcon::Svg{raster,..} if raster.has_ink()=>Ok(()),
        RibbonIcon::Font{..}=>Err(UNSUPPORTED),
        _=>Err(INVALID_SCHEMA),
    }
}

// Stable existing owner TableKey wire token, never parsed as caption, ordinal,
// or Number. Discriminated row/cell shapes cannot alias each other.
#[derive(Clone,Debug,PartialEq,Eq,PartialOrd,Ord,Hash,Serialize)]
#[serde(tag="kind",rename_all="snake_case")]
pub(crate) enum BodyTarget{Row{row:String},Cell{row:String,column:String}}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct TargetWire{kind:String,row:String,#[serde(default,deserialize_with="present")]column:Option<String>}
fn present<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{T::deserialize(d).map(Some)}
impl<'de> Deserialize<'de> for BodyTarget{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        let Object(w)=Object::<TargetWire>::deserialize(d)?;
        match(w.kind.as_str(),w.column){
            ("row",None) if valid_key(&w.row)=>Ok(Self::Row{row:w.row}),
            ("cell",Some(column)) if valid_key(&w.row)&&valid_key(&column)=>Ok(Self::Cell{row:w.row,column}),
            _=>Err(de::Error::custom("invalid D1 exact target")),
        }
    }
}
impl BodyTarget{
    pub(crate) fn row(&self)->&str{match self{Self::Row{row}|Self::Cell{row,..}=>row}}
    pub(crate) fn column(&self)->Option<&str>{match self{Self::Row{..}=>None,Self::Cell{column,..}=>Some(column)}}
    pub(crate) fn valid(&self)->bool{valid_key(self.row())&&self.column().is_none_or(valid_key)}
    fn as_row(&self)->Self{Self::Row{row:self.row().into()}}
    fn displayed(&self,columns:&[Column],rows:&[Row])->bool{
        rows.iter().any(|r|r.key==self.row())&&self.column().is_none_or(|k|columns.iter().any(|c|c.key==k))
    }
}

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) enum BodyProfileKind{#[serde(rename="d1")]D1}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum SelectionMode{None,Row,Cell}
impl SelectionMode{
    fn permits(self,target:&BodyTarget)->bool{match(self,target){(Self::Row,BodyTarget::Row{..})|(Self::Cell,BodyTarget::Cell{..})=>true,_=>false}}
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodySelection{
    #[serde(deserialize_with="named")]pub target:BodyTarget,
    // Exact shown membership, not native focus and not stock active. Hidden
    // cells/zero-visible root can retain real owner selection, but no hit.
    pub presented:bool,
}
fn selection<'de,D:Deserializer<'de>>(d:D)->Result<Option<BodySelection>,D::Error>{Option::<Object<BodySelection>>::deserialize(d).map(|v|v.map(|o|o.0))}
/// Owner-retained last valid physical data-cell press, not focused W or
/// clipboard text. Exact current pair additionally binds this witness.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyCopySource{#[serde(deserialize_with="named")]pub target:BodyTarget,pub epoch:u64}
fn copy_source<'de,D:Deserializer<'de>>(d:D)->Result<Option<BodyCopySource>,D::Error>{Object::<BodyCopySource>::deserialize(d).map(|v|Some(v.0))}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyDirection{Up,Down,Left,Right}

#[derive(Clone,Copy,Debug,PartialEq,Eq,PartialOrd,Ord,Hash,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyGesture{Primary,Double,CopyChord}
#[derive(Clone,Copy,Debug,PartialEq,Eq,PartialOrd,Ord,Hash,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyAnchor{Row,Cell,Icon,FocusedCell}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyCommandKind{Copy,Activate,OwnerCommand}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum SelectionEffect{Preserve,TargetRow,TargetCell}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyCommand{
    pub key:String,pub kind:BodyCommandKind,pub gesture:BodyGesture,pub selection_effect:SelectionEffect,
}
impl BodyCommand{
    fn valid(&self)->bool{
        valid_key(&self.key)&&match self.kind{
            BodyCommandKind::Copy=>self.gesture==BodyGesture::CopyChord&&self.selection_effect==SelectionEffect::Preserve,
            BodyCommandKind::Activate=>self.gesture==BodyGesture::Double,
            BodyCommandKind::OwnerCommand=>matches!(self.gesture,BodyGesture::Primary|BodyGesture::Double),
        }
    }
    fn selection_after(&self,old:Option<&BodySelection>,target:&BodyTarget)->Option<BodySelection>{
        match self.selection_effect{
            SelectionEffect::Preserve=>old.cloned(),
            SelectionEffect::TargetRow=>Some(BodySelection{target:target.as_row(),presented:true}),
            SelectionEffect::TargetCell=>Some(BodySelection{target:target.clone(),presented:true}),
        }
    }
}
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyBinding{
    pub command:String,#[serde(deserialize_with="named")]pub target:BodyTarget,pub anchor:BodyAnchor,
}
impl BodyBinding{
    fn order(&self)->(&str,&BodyTarget){(&self.command,&self.target)}
    fn anchor_valid(&self,command:&BodyCommand)->bool{
        match (&self.target,self.anchor,command.kind){
            (BodyTarget::Cell{..},BodyAnchor::FocusedCell,BodyCommandKind::Copy)=>true,
            (_,_,BodyCommandKind::Copy)=>false,
            (BodyTarget::Row{..},BodyAnchor::Row,_)=>true,
            (BodyTarget::Cell{..},BodyAnchor::Cell|BodyAnchor::Icon,_)=>true,
            _=>false,
        }
    }
}
fn commands<'de,D:Deserializer<'de>>(d:D)->Result<Vec<BodyCommand>,D::Error>{bounded_named::<D,BodyCommand,MAX_BODY_COMMANDS>(d)}
fn bindings<'de,D:Deserializer<'de>>(d:D)->Result<Vec<BodyBinding>,D::Error>{bounded_named::<D,BodyBinding,MAX_BODY_BINDINGS>(d)}

/// Separate optional integrated pair projection, never part of the raw owner
/// cell snapshot/capabilities. No profile at all is the legacy passive path.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyProjection{
    pub profile:BodyProfileKind,pub policy_epoch:u64,pub selection_epoch:u64,
    pub selection_mode:SelectionMode,#[serde(deserialize_with="selection")]pub selection:Option<BodySelection>,
    #[serde(default,skip_serializing_if="Option::is_none",deserialize_with="copy_source")]pub copy_source:Option<BodyCopySource>,
    #[serde(deserialize_with="commands")]pub commands:Vec<BodyCommand>,
    #[serde(deserialize_with="bindings")]pub bindings:Vec<BodyBinding>,
}
impl BodyProjection{
    pub(crate) fn command(&self,key:&str)->Option<&BodyCommand>{self.commands.iter().find(|c|c.key==key)}
    pub(crate) fn has_copy(&self)->bool{self.commands.iter().any(|c|c.kind==BodyCommandKind::Copy)}
    pub(crate) fn binding(&self,key:&str,target:&BodyTarget)->Option<&BodyBinding>{self.bindings.iter().find(|b|b.command==key&&b.target==*target)}
    /// Local structural proof; real root scope/pair/display and actual icon
    /// geometry are independently revalidated by the live worker later.
    pub(crate) fn validate_for(&self,scope:&Scope,header:&Header,columns:&[Column],rows:&[Row],presentation:Option<&Presentation>)->Result<(),Code>{
        self.validate_core(scope,header,columns,rows,presentation,true)
    }
    fn validate_core(&self,scope:&Scope,header:&Header,columns:&[Column],rows:&[Row],presentation:Option<&Presentation>,resolved_art:bool)->Result<(),Code>{
        if !scope.instance.path.is_empty(){return Err(UNSUPPORTED)} // D1 root only; no child action profile
        if !scope.valid(){return Err(INVALID_SCHEMA)}
        if self.policy_epoch==0||self.selection_epoch==0{return Err(INVALID_SCHEMA)}
        if self.commands.len()>MAX_BODY_COMMANDS||self.bindings.len()>MAX_BODY_BINDINGS{return Err(OUT_OF_RANGE)}
        if presentation.is_some_and(|p|p.icon_actions().next().is_some()||p.region_actions().next().is_some()||p.has_header_filters()||p.grid_chrome_preview().is_some()){return Err(INVALID_SCHEMA)}
        header.validate()?;
        if columns.len()!=header.visible_order.len()||columns.iter().zip(&header.visible_order).any(|(c,k)|c.key!=*k||c.editable)||
            (columns.is_empty()&&!rows.is_empty())||(!columns.is_empty()&&header.source_total!=rows.len()as u64){return Err(INVALID_SCHEMA)}
        let row_keys:HashMap<&str,usize>=rows.iter().enumerate().map(|(i,r)|(r.key.as_str(),i)).collect();
        let column_keys:HashMap<&str,usize>=columns.iter().enumerate().map(|(i,c)|(c.key.as_str(),i)).collect();
        let displayed=|t:&BodyTarget|row_keys.contains_key(t.row())&&t.column().is_none_or(|k|column_keys.contains_key(k));
        if row_keys.len()!=rows.len()||column_keys.len()!=columns.len()||rows.iter().any(|r|!valid_key(&r.key)||r.cells.len()!=columns.len()){return Err(INVALID_SCHEMA)}
        if let Some(s)=&self.selection{
            let exists=row_keys.contains_key(s.target.row());
            // Complete finite body: a non-presented owner selection is only
            // possible for a real hidden column of an existing row, or when
            // zero columns hide *all* rows but logical count is nonzero. The
            // latter key is owner-authenticated readback only; the structural
            // pair has no row membership witness and cannot prove existence.
            if !s.target.valid()||!self.selection_mode.permits(&s.target)||
                s.target.column().is_some_and(|k|header.column(k).is_none())||
                (!exists&&!(columns.is_empty()&&header.source_total>0))||
                s.presented!=displayed(&s.target){return Err(INVALID_SCHEMA)}
        }
        if self.copy_source.as_ref().is_some_and(|w|!self.has_copy()||w.epoch==0||!w.target.valid()||w.target.column().is_none()||!displayed(&w.target)){return Err(INVALID_SCHEMA)}
        if self.commands.windows(2).any(|a|a[0].key>=a[1].key)||self.commands.iter().any(|c|!c.valid())||
            self.bindings.windows(2).any(|a|a[0].order()>=a[1].order()){return Err(INVALID_SCHEMA)}
        // Same gesture on intersecting row/cell targets is ambiguous. A
        // physical icon hit consumes stock/select routing; no two owner
        // commands may compete for its same row/cell + gesture.
        let mut row_routes=HashSet::new();let mut cell_rows=HashSet::new();let mut cells=HashSet::new();
        for b in &self.bindings{
            let c=self.command(&b.command).ok_or(INVALID_SCHEMA)?;
            if !b.target.valid()||!displayed(&b.target)||!b.anchor_valid(c)||
                !self.command_selection_valid(c,&b.target)||(c.kind==BodyCommandKind::Copy&&self.selection_mode==SelectionMode::None){return Err(INVALID_SCHEMA)}
            let row_route=(b.target.row(),c.gesture);
            match b.target.column(){
                None=>{if cell_rows.contains(&row_route)||!row_routes.insert(row_route){return Err(INVALID_SCHEMA)}},
                Some(col)=>{if row_routes.contains(&row_route)||!cells.insert((b.target.row(),col,c.gesture)){return Err(INVALID_SCHEMA)}cell_rows.insert(row_route);},
            }
            if b.anchor==BodyAnchor::Icon&&resolved_art{
                let i=*row_keys.get(b.target.row()).ok_or(INVALID_SCHEMA)?;
                let j=*column_keys.get(b.target.column().ok_or(INVALID_SCHEMA)?).ok_or(INVALID_SCHEMA)?;
                let p=presentation.ok_or(INVALID_SCHEMA)?;let d=p.cell(i,j).ok_or(INVALID_SCHEMA)?;
                // Existing passive decoration is artwork, not old raw action
                // authority. Actual rendered ink/hit still needs native proof.
                if d.row!=b.target.row()||Some(d.column.as_str())!=b.target.column()||d.icon_action||d.action_region.is_some(){return Err(INVALID_SCHEMA)}
                let icon=d.icon.as_ref().and_then(|k|p.asset(k)).ok_or(INVALID_SCHEMA)?;
                validate_icon_anchor(icon)?;
            }
        }
        // Bound actual escaped JSON without allocating another output buffer.
        // Full read including body/header/receipts must still be reserved by Book.
        struct Count(usize);
        impl Write for Count{
            fn write(&mut self,b:&[u8])->io::Result<usize>{self.0=self.0.checked_add(b.len()).filter(|&n|n<=MAX_BODY_PROFILE_BYTES).ok_or_else(||io::Error::other("D1 profile limit"))?;Ok(b.len())}
            fn flush(&mut self)->io::Result<()>{Ok(())}
        }
        serde_json::to_writer(Count(0),self).map_err(|_|OUT_OF_RANGE)
    }
    fn command_selection_valid(&self,c:&BodyCommand,target:&BodyTarget)->bool{match c.selection_effect{
        SelectionEffect::Preserve=>true,SelectionEffect::TargetRow=>self.selection_mode==SelectionMode::Row,
        SelectionEffect::TargetCell=>self.selection_mode==SelectionMode::Cell&&target.column().is_some()}}
    fn same_policy(&self,old:&Self)->bool{self.profile==old.profile&&self.selection_mode==old.selection_mode&&self.commands==old.commands&&self.bindings==old.bindings}
    /// Independent exact content/epoch proof; a profile/mode switch needs
    /// retirement. No epoch alone is proof of a changed selection/policy.
    pub(crate) fn validate_transition(&self,old:&Self)->Result<(),Code>{
        if self.profile!=old.profile||self.selection_mode!=old.selection_mode{return Err(STALE)}
        let check=|same,new,prev|if same{new==prev}else{new>prev};
        if !check(self.same_policy(old),self.policy_epoch,old.policy_epoch)||
            !check(self.selection.as_ref().map(|s|&s.target)==old.selection.as_ref().map(|s|&s.target),self.selection_epoch,old.selection_epoch)||
            matches!((&old.copy_source,&self.copy_source),(Some(a),Some(b)) if a!=b&&b.epoch<=a.epoch){return Err(STALE)}
        Ok(())
    }
    /// Does not admit a pointer/key or mint a receipt. The actual worker must
    /// also verify current Drawn, scope, pair, native focus, and single lane.
    pub(crate) fn navigation_target(&self,from:&BodyTarget,direction:BodyDirection,columns:&[Column],rows:&[Row])->Option<BodyTarget>{
        if self.selection_mode!=SelectionMode::Cell||self.selection.as_ref().is_none_or(|s|!s.presented||s.target!=*from){return None}
        let r=rows.iter().position(|r|r.key==from.row())?;let c=columns.iter().position(|c|Some(c.key.as_str())==from.column())?;
        let (r,c)=match direction{BodyDirection::Up=>(r.checked_sub(1)?,c),BodyDirection::Down=>(r.checked_add(1)?,c),BodyDirection::Left=>(r,c.checked_sub(1)?),BodyDirection::Right=>(r,c.checked_add(1)?)};
        Some(BodyTarget::Cell{row:rows.get(r)?.key.clone(),column:columns.get(c)?.key.clone()})
    }
    fn press_matches(target:&BodyTarget,cell:&BodyTarget)->bool{cell.column().is_some()&&target.row()==cell.row()&&target.column().is_none_or(|c|Some(c)==cell.column())}
    pub(crate) fn validate_action(&self,action:&BodyAction,columns:&[Column],rows:&[Row])->Result<(),Code>{
        let target=action.target();if !target.valid()||!target.displayed(columns,rows){return Err(STALE)}
        match action{
            BodyAction::Select{target}=>{
                if self.has_copy()||!self.selection_mode.permits(target)||self.selection.as_ref().is_some_and(|s|s.presented&&s.target==*target){return Err(INVALID_SCHEMA)}
            },
            BodyAction::Press{target,cell}=>{
                if !self.has_copy()||!self.selection_mode.permits(target)||!Self::press_matches(target,cell)||!cell.displayed(columns,rows){return Err(INVALID_SCHEMA)}
            },
            BodyAction::Navigate{from,target,direction}=>{
                if self.navigation_target(from,*direction,columns,rows).as_ref()!=Some(target){return Err(STALE)}
            },
            BodyAction::Invoke{command,target,gesture,anchor,pressed_cell}=>{
                let c=self.command(command).ok_or(UNSUPPORTED)?;let b=self.binding(command,target).ok_or(UNSUPPORTED)?;
                if !c.valid()||c.gesture!=*gesture||b.anchor!=*anchor||!b.anchor_valid(c)||!self.command_selection_valid(c,target){return Err(STALE)}
                let records_press=self.has_copy()&&matches!(gesture,BodyGesture::Primary|BodyGesture::Double);
                if records_press!=pressed_cell.is_some()||pressed_cell.as_ref().is_some_and(|cell|!Self::press_matches(target,cell)||!cell.displayed(columns,rows)){return Err(STALE)}
                if c.kind==BodyCommandKind::Copy{
                    if self.copy_source.as_ref().is_none_or(|w|w.epoch==0||w.target.column().is_none()||!w.target.displayed(columns,rows)){return Err(STALE)}
                    // Current actual owner selection must include this trigger W;
                    // focused-cell gesture proof is independent native evidence.
                    let s=self.selection.as_ref().filter(|s|s.presented&&s.target.row()==target.row()).ok_or(STALE)?;
                    if s.target.column().is_some()&&s.target!=*target{return Err(STALE)}
                }
            }
        }
        Ok(())
    }
    fn selection_after(&self,action:&BodyAction)->Result<Option<BodySelection>,Code>{
        match action{
            BodyAction::Select{target}|BodyAction::Press{target,..}|BodyAction::Navigate{target,..}=>Ok(Some(BodySelection{target:target.clone(),presented:true})),
            BodyAction::Invoke{command,target,..}=>Ok(self.command(command).ok_or(STALE)?.selection_after(self.selection.as_ref(),target)),
        }
    }
    /// Called only with fully validated old/new projections plus exact live
    /// worker body/header equality (outside selection and declared policy).
    /// An owner command may publish only its declared target selection here;
    /// no arbitrary source/row/filter edit authority is added.
    pub(crate) fn matches_selection_commit(&self,action:&BodyAction,next:&Self,columns:&[Column],rows:&[Row])->Result<(),Code>{
        self.validate_action(action,columns,rows)?;next.validate_transition(self)?;
        let after=self.selection_after(action)?;
        if next.selection!=after{return Err(STALE)}
        match action.pressed_cell(){
            Some(cell)=>{let w=next.copy_source.as_ref().filter(|w|w.target==*cell).ok_or(STALE)?;
                if w.epoch==0||self.copy_source.as_ref().is_some_and(|p|w.epoch<=p.epoch){return Err(STALE)}},
            None=>if next.copy_source!=self.copy_source||after==self.selection{return Err(STALE)},
        }
        Ok(())
    }
    /// A known external effect may finish with precisely unchanged selection
    /// and policy; a committed select must publish, never complete-current.
    /// No effect is inferred from unchanged content: owner mark and exact full
    /// live pair readback are mandatory separate actor gates.
    pub(crate) fn permits_current(&self,action:&BodyAction,effect:BodyCurrentEffect,columns:&[Column],rows:&[Row])->Result<(),Code>{
        self.validate_action(action,columns,rows)?;
        if effect==BodyCurrentEffect::Committed&&(!matches!(action,BodyAction::Invoke{pressed_cell:None,..})||self.selection_after(action)?!=self.selection){return Err(STALE)}
        Ok(())
    }
}

#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
#[serde(tag="kind")]
pub(crate) enum BodyAction{
    #[serde(rename="body_select")]Select{target:BodyTarget},
    #[serde(rename="body_press")]Press{target:BodyTarget,cell:BodyTarget},
    #[serde(rename="body_navigate")]Navigate{from:BodyTarget,target:BodyTarget,direction:BodyDirection},
    #[serde(rename="body_invoke")]Invoke{command:String,target:BodyTarget,gesture:BodyGesture,anchor:BodyAnchor,#[serde(skip_serializing_if="Option::is_none")]pressed_cell:Option<BodyTarget>},
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ActionWire{kind:String,#[serde(deserialize_with="named")]target:BodyTarget,
    #[serde(default,deserialize_with="present")]command:Option<String>,#[serde(default,deserialize_with="present")]gesture:Option<BodyGesture>,#[serde(default,deserialize_with="present")]anchor:Option<BodyAnchor>,
    #[serde(default,deserialize_with="present")]cell:Option<BodyTarget>,#[serde(default,deserialize_with="present")]from:Option<BodyTarget>,#[serde(default,deserialize_with="present")]direction:Option<BodyDirection>,#[serde(default,deserialize_with="present")]pressed_cell:Option<BodyTarget>}
impl<'de> Deserialize<'de> for BodyAction{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{let Object(w)=Object::<ActionWire>::deserialize(d)?;
        match(w.kind.as_str(),w.command,w.gesture,w.anchor,w.cell,w.from,w.direction,w.pressed_cell){
            ("body_select",None,None,None,None,None,None,None)=>Ok(Self::Select{target:w.target}),
            ("body_press",None,None,None,Some(cell),None,None,None) if BodyProjection::press_matches(&w.target,&cell)=>Ok(Self::Press{target:w.target,cell}),
            ("body_navigate",None,None,None,None,Some(from),Some(direction),None) if from.column().is_some()&&w.target.column().is_some()&&from!=w.target=>Ok(Self::Navigate{from,target:w.target,direction}),
            ("body_invoke",Some(command),Some(gesture),Some(anchor),None,None,None,pressed_cell) if valid_key(&command)&&Self::valid_invoke(&w.target,gesture,anchor)&&
                pressed_cell.as_ref().is_none_or(|c|gesture!=BodyGesture::CopyChord&&BodyProjection::press_matches(&w.target,c))=>Ok(Self::Invoke{command,target:w.target,gesture,anchor,pressed_cell}),
            _=>Err(de::Error::custom("invalid D1 body action")),
        }
    }
}
impl BodyAction{
    pub(crate) fn target(&self)->&BodyTarget{match self{Self::Select{target}|Self::Press{target,..}|Self::Navigate{target,..}|Self::Invoke{target,..}=>target}}
    pub(crate) fn pressed_cell(&self)->Option<&BodyTarget>{match self{Self::Press{cell,..}=>Some(cell),Self::Invoke{pressed_cell,..}=>pressed_cell.as_ref(),_=>None}}
    fn valid_invoke(target:&BodyTarget,gesture:BodyGesture,anchor:BodyAnchor)->bool{
        match(target,gesture,anchor){(BodyTarget::Cell{..},BodyGesture::CopyChord,BodyAnchor::FocusedCell)=>true,
            (_,BodyGesture::CopyChord,_)|(_,_,BodyAnchor::FocusedCell)=>false,
            (BodyTarget::Row{..},_,BodyAnchor::Row)|(BodyTarget::Cell{..},_,BodyAnchor::Cell|BodyAnchor::Icon)=>true,_=>false}
    }
    fn valid(&self)->bool{self.target().valid()&&match self{
        Self::Select{..}=>true,Self::Press{target,cell}=>cell.valid()&&BodyProjection::press_matches(target,cell),
        Self::Navigate{from,target,..}=>from.valid()&&from.column().is_some()&&target.column().is_some()&&from!=target,
        Self::Invoke{command,target,gesture,anchor,pressed_cell}=>valid_key(command)&&Self::valid_invoke(target,*gesture,*anchor)&&pressed_cell.as_ref().is_none_or(|c|c.valid()&&*gesture!=BodyGesture::CopyChord&&BodyProjection::press_matches(target,c))}}
}
/// Exact branch of the future one integrated Receipt union (not new lane).
/// No facet witness, raw cell claim, optional unknown or forged event fields.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct BodyReceipt{
    pub serial:u64,#[serde(deserialize_with="named")]pub scope:Scope,
    #[serde(deserialize_with="named")]pub expected:PairStamp,#[serde(deserialize_with="named")]pub action:BodyAction,
}
impl BodyReceipt{
    pub(crate) fn valid(&self)->bool{self.serial!=0&&self.scope.valid()&&self.expected.valid()&&self.expected.body.source_epoch==self.scope.owner_incarnation&&self.action.valid()}
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum BodyCurrentEffect{Committed,Rejected}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) enum BodyCurrentView{#[serde(rename="completed_current")]CompletedCurrent}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) enum BodyCurrentOp{#[serde(rename="complete_body_current")]CompleteBodyCurrent}
/// Detached current-completion request, not a terminal creator. The actor
/// will require Executing, actual mark, same live native lease/current pair,
/// complete canonical equality and exact owner proof; never commit this Patch.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct CompleteBodyCurrent{
    pub op:BodyCurrentOp,#[serde(deserialize_with="named")]pub receipt:BodyReceipt,pub effect:BodyCurrentEffect,
    #[serde(deserialize_with="named")]pub header:Header,
    #[serde(deserialize_with="named")]pub body_action_profile:BodyProjection,
    #[serde(deserialize_with="decode_nested_patch")]pub body:Patch,
}
impl CompleteBodyCurrent{
    /// Raw structural bounds + exact old CAS/zero ordinary caps only. Full
    /// detached normalization against actual presentation/Spec is worker work.
    pub(crate) fn validate_shape(&self)->Result<(),Code>{
        match self.op{BodyCurrentOp::CompleteBodyCurrent=>{}}
        if !self.receipt.valid()||self.header.stamp!=self.receipt.expected.header{return Err(STALE)}
        self.header.validate()?;
        let Patch::ReplaceData{expected,source_epoch,snapshot,caps:Some(caps)}=&self.body else{return Err(INVALID_SCHEMA)};
        if *expected!=self.receipt.expected.body.version||*source_epoch!=self.receipt.expected.body.source_epoch||*caps!=Capabilities::default()||snapshot.active.is_some(){return Err(INVALID_SCHEMA)}
        // Raw detached decoration validation/normalization is not available
        // until the worker prepares it; all other profile shape and membership
        // is checked here, with actual icon authority deferred, not granted.
        self.body_action_profile.validate_core(&self.receipt.scope,&self.header,&snapshot.columns,&snapshot.rows,None,false)?;
        self.body_action_profile.permits_current(&self.receipt.action,self.effect,&snapshot.columns,&snapshot.rows)
    }
}
#[cfg(test)]pub(crate) fn parse_complete_body_current(bytes:&[u8])->Result<CompleteBodyCurrent,Code>{
    if bytes.is_empty()||bytes.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    let Object(r):Object<CompleteBodyCurrent>=serde_json::from_slice(bytes).map_err(|e|if e.to_string().contains("sequence limit"){OUT_OF_RANGE}else{INVALID_SCHEMA})?;
    match r.op{BodyCurrentOp::CompleteBodyCurrent=>r.validate_shape()?}Ok(r)
}
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) enum BodyCurrentPhase{#[serde(rename="terminal")]Terminal}
/// Exact terminal identity predicate only. Book owns the terminal transition
/// and retained acknowledgement/tombstone; this value cannot mint either.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct CompletedBodyCurrent{
    #[serde(deserialize_with="named")]pub receipt:BodyReceipt,pub phase:BodyCurrentPhase,pub effect:BodyCurrentEffect,pub view:BodyCurrentView,
    #[serde(deserialize_with="named")]pub actual:PairStamp,
}
impl CompletedBodyCurrent{
    pub(crate) fn valid_shape(&self)->bool{self.receipt.valid()&&self.actual==self.receipt.expected&&
        (self.effect!=BodyCurrentEffect::Committed||matches!(&self.receipt.action,BodyAction::Invoke{pressed_cell:None,..}))}
    /// Exact receipt, effect and view only. No effect, publication or claimant
    /// inferred; actual retained terminal and ACK ownership required by Book.
    #[cfg(test)]pub(crate) fn ack_matches(&self,r:&BodyReceipt,effect:BodyCurrentEffect,view:BodyCurrentView)->bool{
        self.valid_shape()&&self.receipt==*r&&self.effect==effect&&self.view==view
    }
}

#[cfg(test)]
#[path="owner_header_body_tests.rs"]mod tests;
