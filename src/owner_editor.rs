// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Ordinary nonsecret plain source-owned editor. This internal draft integrates
//! with the common source actor only; no authored wire or native activation yet.
use crate::{Code,INVALID_SCHEMA,OUT_OF_RANGE,STALE};
use rune::{Ime,InputBudget,TextEdit};
use serde::Serialize;
use std::{collections::HashSet,sync::Arc};

const MAX_UNITS:usize=4096;
const MAX_FIELDS:usize=32;

// Pascal/native source offsets are UTF-16. Retain direction, never clamp.
// First neutral port admits only forward selection; a future profile may opt
// into backward selection with a separately witnessed matching owner policy.
#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Selection{pub anchor:u32,pub focus:u32}

#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Field{
    pub name:String,pub occurrence:u64,pub editable:bool,pub max_units:u32,
    pub draft:String,pub raw:String,pub committed:String,pub display:String,
    pub selection:Option<Selection>,pub error:Option<String>,
}

#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Group{
    pub generation:u64,pub revision:u64,pub dirty:bool,pub fields:Vec<Field>,
}

#[derive(Clone,Debug)]
pub(crate) struct Link{pub group:Arc<Group>,pub index:usize,pub retired:bool}

#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Proposal{
    pub generation:u64,pub revision:u64,pub occurrence:u64,
    pub before:String,pub before_selection:Selection,pub text:String,pub selection:Selection,
}

/// Read-only observation of the current actual retained focused field after
/// a successful Drawn. Not a receipt or permission; ephemeral.
#[derive(Clone,Debug,PartialEq,Eq,Serialize)]
pub(crate) struct Presented{
    pub session:u64,pub binding:u64,pub viewport:u64,pub frame:u64,
    pub generation:u64,pub revision:u64,pub occurrence:u64,pub focus_epoch:u64,
    pub text:String,pub selection:Selection,
}
fn valid_plain(s:&str,max:usize)->bool{
    s.len()<=max.saturating_mul(4)&&s.encode_utf16().count()<=max&&
        !s.chars().any(char::is_control)
}
fn byte_at(s:&str,units:u32)->Option<usize>{
    let mut n=0u32;
    for (i,c) in s.char_indices(){
        if units==n{return Some(i)}
        n=n.checked_add(c.len_utf16() as u32)?;
    }
    (units==n).then_some(s.len())
}
fn utf16_at(s:&str,byte:usize)->Option<u32>{
    let prefix=s.get(..byte)?;
    u32::try_from(prefix.encode_utf16().count()).ok()
}
pub(crate) fn actual_selection(e:&TextEdit)->Option<Selection>{
    Some(Selection{anchor:utf16_at(&e.text,e.anchor)?,focus:utf16_at(&e.text,e.focus)?})
}
fn checked_selection(s:&str,sel:Selection)->Option<(usize,usize)>{
    if sel.anchor>sel.focus{return None}
    Some((byte_at(s,sel.anchor)?,byte_at(s,sel.focus)?))
}
impl Field{
    fn valid(&self)->bool{
        let n=self.max_units as usize;
        self.occurrence!=0&&crate::owner_cell::valid_key(&self.name)&&
        (1..=MAX_UNITS).contains(&n)&&
        [&self.draft,&self.raw,&self.committed,&self.display].into_iter().all(|s|valid_plain(s,n))&&
        self.error.as_ref().is_none_or(|s|!s.trim().is_empty()&&valid_plain(s,MAX_UNITS))&&
        if self.editable{
            self.selection.is_some_and(|sel|checked_selection(&self.display,sel).is_some())
        }else{self.selection.is_none()}
    }
    pub(crate) fn editor(&self)->Result<TextEdit,Code>{
        if !self.valid(){return Err(INVALID_SCHEMA)}
        let mut e=TextEdit::new(&self.display);
        e.set_single_line(true);
        e.set_input_budget(Some(InputBudget::utf16_user(self.max_units as usize)));
        if let Some(sel)=self.selection{
            let (a,f)=checked_selection(&self.display,sel).ok_or(INVALID_SCHEMA)?;
            e.set_selection(a,f);
            if actual_selection(&e)!=Some(sel){return Err(INVALID_SCHEMA)}
        }
        Ok(e)
    }
    fn exact_editor(&self,e:&TextEdit,model_id:u64)->bool{
        self.editable&&model_id!=0&&e.model_id()==model_id&&
        !e.is_secure()&&e.is_single_line()&&!e.is_composing()&&
        e.secondary_carets().next().is_none()&&
        e.input_budget()==Some(InputBudget::utf16_user(self.max_units as usize))&&
        e.text==self.display&&actual_selection(e)==self.selection
    }
}
impl Group{
    pub(crate) fn unissued(&self)->bool{self.generation==0&&self.fields.len()<=MAX_FIELDS&&!self.fields.is_empty()&&self.fields.iter().all(|f|f.occurrence==0)}
    pub(crate) fn prepare(self)->Result<Arc<Self>,Code>{
        if self.generation==0||self.revision==0||self.revision==u64::MAX||
            self.fields.is_empty()||self.fields.len()>MAX_FIELDS||
            !self.fields.iter().any(|f|f.editable){return Err(INVALID_SCHEMA)}
        let mut names=HashSet::new();let mut occurrences=HashSet::new();
        if self.fields.iter().any(|f|!f.valid()||!names.insert(f.name.as_str())||!occurrences.insert(f.occurrence)){
            return Err(INVALID_SCHEMA)
        }
        // Preflight *actual pinned* TextEdit materialization and exact
        // selection before attaching any model link; scalar bounds alone
        // are not renderer acceptance. This bounded rehearsal is not input
        // or displayed state. The later actual Drawn must still reattest.
        for field in &self.fields{let _=field.editor()?;}
        // The complete bounded source cohort is validated before one Arc is
        // made visible. This is independent of later UI/event payload bounds.
        Ok(Arc::new(self))
    }
    pub(crate) fn successor(&self,next:&Group)->bool{
        self.generation==next.generation&&
        self.revision.checked_add(1)==Some(next.revision)&&
        self.fields.len()==next.fields.len()&&
        self.fields.iter().zip(&next.fields).all(|(a,b)|
            a.name==b.name&&a.occurrence==b.occurrence&&a.editable==b.editable&&a.max_units==b.max_units)
    }
}
impl Link{
    pub(crate) fn field(&self)->&Field{&self.group.fields[self.index]}
    pub(crate) fn same_source(&self,other:&Link)->bool{
        Arc::ptr_eq(&self.group,&other.group)&&self.index==other.index&&self.retired==other.retired
    }
    pub(crate) fn matches(&self,generation:u64,revision:u64,occurrence:u64)->bool{
        self.group.generation==generation&&self.group.revision==revision&&self.field().occurrence==occurrence
    }
    // Only computes a proposal using the exact retained editor snapshot. The
    // actual embedded V2 ingress, Drawn focus, source actor and owner claim
    // are separate mandatory authority; this helper doesn't mint receipts.
    pub(crate) fn candidate(&self,current:&TextEdit,model_id:u64,text:&str)->Result<Option<Proposal>,Code>{
        let f=self.field();
        if self.retired||!f.exact_editor(current,model_id){return Err(STALE)}
        let mut scalars=text.chars();
        if !scalars.next().is_some_and(|c|!c.is_control())||scalars.next().is_some(){return Err(INVALID_SCHEMA)}
        let mut candidate=current.clone();
        candidate.ime(&Ime::Commit(text.to_owned()));
        if candidate.text==current.text{return Ok(None)}
        if !valid_plain(&candidate.text,f.max_units as usize){return Err(OUT_OF_RANGE)}
        let selection=actual_selection(&candidate).ok_or(STALE)?;
        if checked_selection(&candidate.text,selection).is_none(){return Err(STALE)}
        let before_selection=actual_selection(current).ok_or(STALE)?;
        Ok(Some(Proposal{generation:self.group.generation,revision:self.group.revision,occurrence:f.occurrence,
            before:current.text.clone(),before_selection,text:candidate.text.clone(),selection}))
    }
    // Worker independently derives the one-scalar candidate from canonical
    // authoritative state/config. No untrusted proposed previous text/offset
    // can overwrite a source field even if the structure is well formed.
    pub(crate) fn validates(&self,actual_text:&str,proposal:&Proposal)->bool{
        let Ok(e)=self.field().editor()else{return false};
        self.candidate(&e,e.model_id(),actual_text).ok().flatten().as_ref()==Some(proposal)
    }
}

#[cfg(test)]
mod tests{
    use super::*;
    fn fixture()->Link{
        let field=Field{name:"source".into(),occurrence:8,editable:true,max_units:64,
            draft:"seed".into(),raw:"seed".into(),committed:"seed".into(),display:"seed".into(),
            selection:Some(Selection{anchor:0,focus:4}),error:None};
        Link{group:Group{generation:3,revision:1,dirty:false,fields:vec![field]}.prepare().unwrap(),index:0,retired:false}
    }
    #[test]fn real_rune_candidate_does_not_mutate_current(){
        let f=fixture();let e=f.field().editor().unwrap();let id=e.model_id();
        let p=f.candidate(&e,id,"a").unwrap().unwrap();
        assert_eq!(p.text,"a");assert_eq!(p.selection,Selection{anchor:1,focus:1});
        assert_eq!(e.text,"seed");assert_eq!(actual_selection(&e),Some(Selection{anchor:0,focus:4}));
        assert!(f.validates("a",&p));assert!(!f.validates("b",&p));
        assert!(f.candidate(&e,id+1,"a").is_err());
    }
    #[test]fn actual_retained_plain_focus_and_candidate_match_ordinary_rune_commit(){
        // Actual Rune retained runtime (not a native V2 receipt or source
        // callback). Compare the guarded clone to the normal edit lens path.
        struct Scene{edit:TextEdit,owned:bool,focused:bool}
        fn view(s:&Scene,_:&mut rune::Cx<Scene>)->rune::El{
            let e=rune::text_input(&s.edit,rune::TextStyle::new(15.,400.))
                .key("editor").size(240.,34.).single_line().focusable(true)
                .input_budget(InputBudget::utf16_user(64))
                .drag_selection(false).accepts_text_drop(false)
                .on_focus_change(|s:&mut Scene,focused,_|{s.focused=focused;s.edit.focused=focused;});
            let e=if s.owned{e}else{e.on_edit(|s:&mut Scene|&mut s.edit)};
            rune::col().size(260.,70.).child(e)
        }
        let _g=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
        let link=fixture();
        let app=|owned|{
            let mut rt=rune::AppSpec::without_init("plain retained comparison",(260.,70.),view)
                .with_state(Scene{edit:link.field().editor().unwrap(),owned,focused:false})
                .headless_runtime((260.,70.),rune::Env::new(false,1.));
            rune::render::cpu_boot::attach_text(&mut rt.text.atlas);
            for _ in 0..4{rt.frame(1./60.);}
            // Controlled initial headless focus requested exactly once through
            // real Rune focus API; no physical/owner input authority claimed.
            rt.update(|_,tx|{tx.focus("editor",true);});
            for _ in 0..4{rt.frame(1./60.);}
            assert_eq!(rt.presented_focus_key(),Some("editor"));
            assert!(rt.state.focused);
            rt
        };
        let owned=app(true);
        let current=owned.core().focused_input().unwrap();
        assert_eq!(current.edit.model_id(),owned.state.edit.model_id());
        assert_eq!(current.edit.text,"seed");
        assert_eq!((current.edit.anchor,current.edit.focus),(0,4));
        let i=owned.ime_text().unwrap();assert_eq!((i.start,i.text.as_str(),i.selection),(0,"seed",0..4));
        let candidate=link.candidate(&owned.state.edit,owned.state.edit.model_id(),"a").unwrap().unwrap();
        let mut ordinary=app(false);
        ordinary.ime(Ime::Commit("a".into()));
        for _ in 0..4{ordinary.frame(1./60.);}
        assert_eq!(ordinary.state.edit.text,candidate.text);
        assert_eq!(actual_selection(&ordinary.state.edit),Some(candidate.selection));
        assert_eq!(owned.state.edit.text,"seed");
    }
    #[test]fn actual_pinned_materialization_preflight_for_unicode_selection(){
        let l=fixture();let mut g=(*l.group).clone();
        // UTF-16 scalar boundary between a base and combining mark. Pinned
        // TextEdit (plain, no pills/transforms) retains exact scalar offset.
        g.fields[0].display="e\u{301}".into();
        g.fields[0].selection=Some(Selection{anchor:1,focus:2});
        let exact=g.clone().prepare().unwrap();
        let e=exact.fields[0].editor().unwrap();
        assert_eq!((e.anchor,e.focus),(1,3));
        assert_eq!(actual_selection(&e),g.fields[0].selection);
        g.fields[0].display="\u{1f642}".into();
        g.fields[0].selection=Some(Selection{anchor:1,focus:2});
        assert!(g.clone().prepare().is_err()); // never split surrogate pair
        g.fields[0].selection=Some(Selection{anchor:0,focus:2});
        let exact=g.prepare().unwrap();assert_eq!(actual_selection(&exact.fields[0].editor().unwrap()),exact.fields[0].selection);
    }
    #[test]fn stale_selection_budget_and_utf16_boundaries(){
        let f=fixture();let mut e=f.field().editor().unwrap();e.set_caret(4);
        assert_eq!(f.candidate(&e,e.model_id(),"a"),Err(STALE));
        let mut g=(*f.group).clone();let f0=&mut g.fields[0];
        f0.display=String::from("\u{1f642}");f0.selection=Some(Selection{anchor:1,focus:2});
        assert!(g.clone().prepare().is_err());
        g.fields[0].selection=Some(Selection{anchor:0,focus:2});
        let f=Link{group:g.prepare().unwrap(),index:0,retired:false};let e=f.field().editor().unwrap();
        assert_eq!(f.candidate(&e,e.model_id(),"a").unwrap().unwrap().before_selection,Selection{anchor:0,focus:2});
        assert!(f.candidate(&e,e.model_id(),"\n").is_err());assert!(f.candidate(&e,e.model_id(),"ab").is_err());
    }
}