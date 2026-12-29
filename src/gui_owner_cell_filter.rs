// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! One retained local B1 draft. No source callback or data evaluation lives in this model.
use crate::owner_cell::NativeLease;
use crate::owner_header::{Action,FilterCommitted,FilterCriterion,FilterEditor,FilterEmpty,FilterEntry,
    FilterOperator,FilterProfile,FilterProjection,FilterScalar,Header,PairStamp,Scope};
use rune::{TextEdit,Key,KeyEvent,Mods,Ime,Tx};
use std::time::{Duration,Instant};

pub(super) fn editable<'a>(h:&'a Header,column:&str)->Option<&'a FilterProjection>{
    if h.inline_filter_profile!=Some(FilterProfile::B1){return None}
    let p=h.column(column).filter(|c|c.visible)?.inline_filter.as_ref()?;
    if p.policy.as_ref()?.editor==FilterEditor::Facet||p.distinct_values.is_some(){return None}
    // Opaque server predicates and an exact Null are never converted to an
    // arbitrary displayed token. This first scalar editor exposes clear only.
    if matches!(&p.committed,FilterCommitted::Opaque)||
        matches!(&p.committed,FilterCommitted::Exact{criterion} if match criterion.values.as_slice(){
            [FilterScalar::Null]=>true,
            [FilterScalar::Text{value}]=>value.chars().any(char::is_control),
            _=>false,
        }){return None}
    Some(p)
}
fn scalar_text(v:&FilterScalar)->Option<String>{Some(match v{
    FilterScalar::Text{value}|FilterScalar::Decimal{value}|FilterScalar::Date{value}=>value.clone(),
    FilterScalar::Signed{value}=>value.to_string(),FilterScalar::Unsigned{value}=>value.to_string(),
    FilterScalar::Boolean{value}=>value.to_string(),FilterScalar::Null=>return None,
})}
pub(super) fn initial(p:&FilterProjection)->Option<(FilterOperator,String)>{
    let policy=p.policy.as_ref()?;
    match &p.committed{
        FilterCommitted::Absent=>Some((*policy.operators.first()?,String::new())),
        FilterCommitted::Exact{criterion}=>Some((criterion.operator,match criterion.values.as_slice(){
            []=>String::new(),[v]=>scalar_text(v)?,_=>return None,
        })),
        FilterCommitted::Opaque=>None,
    }
}
pub(super) fn op_label(op:FilterOperator)->&'static str{
    use FilterOperator::*;
    match op{Equal=>"Equal",NotEqual=>"Not equal",Less=>"Less than",LessEqual=>"Less than or equal",
        Greater=>"Greater than",GreaterEqual=>"Greater than or equal",Starts=>"Starts with",Contains=>"Contains",
        Like=>"Matches pattern",Blanks=>"Blank",NonBlanks=>"Nonblank",OwnerRaw=>"Owner expression",FacetSet=>"Selected values"}
}
fn operand(op:FilterOperator)->bool{!matches!(op,FilterOperator::Blanks|FilterOperator::NonBlanks)}
pub(super) fn action(h:&Header,column:&str,op:FilterOperator,text:&str)->Option<Action>{
    let p=editable(h,column)?;let policy=p.policy.as_ref()?;
    if !policy.operators.contains(&op){return None}
    let a=if !operand(op){Action::ApplyFilter{column:column.into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:column.into(),operator:op,values:vec![]}}}
    else if text.is_empty()&&policy.empty_policy==FilterEmpty::Clear{
        Action::ClearFilter{column:column.into()}
    }else{
        if text.is_empty()&&policy.empty_policy==FilterEmpty::Reject{return None}
        if text.chars().any(char::is_control)||text.encode_utf16().count()>4096{return None}
        let value=match policy.editor{
            FilterEditor::Text|FilterEditor::OwnerRaw=>FilterScalar::Text{value:text.into()},
            FilterEditor::Signed=>FilterScalar::Signed{value:text.parse::<i64>().ok().filter(|v|v.to_string()==text)?},
            FilterEditor::Unsigned=>FilterScalar::Unsigned{value:text.parse::<u64>().ok().filter(|v|v.to_string()==text)?},
            FilterEditor::Decimal=>FilterScalar::Decimal{value:text.into()},
            FilterEditor::Date=>FilterScalar::Date{value:text.into()},
            FilterEditor::Facet=>return None,
            FilterEditor::Boolean=>FilterScalar::Boolean{value:match text{"true"=>true,"false"=>false,_=>return None}},
        };
        Action::ApplyFilter{column:column.into(),criterion:FilterCriterion{paged_selection:None,selection:None,column:column.into(),operator:op,values:vec![value]}}
    };
    a.validate(h).is_ok().then_some(a)
}
#[derive(Clone,Debug,PartialEq)]
pub(super) struct Identity{
    pub scope:Scope,pub pair:PairStamp,pub column:String,pub key:String,
    pub lease:NativeLease,pub rect:[f32;4],
}
struct Pending{revision:u64,at:Instant,woken:bool}
#[derive(Debug)]
struct HeldKey{code:u32,text:String,repeat_blocked:bool,positive_down:bool}
impl HeldKey{
    fn physical(&self,code:u32,text:&str)->bool{
        if self.code==0||code==0{self.code==0&&code==0&&self.text==text}
        else{self.code&0x1ffff==code&0x1ffff}
    }
    fn exact(&self,code:u32,text:&str)->bool{self.code==code&&self.text==text}
}
#[derive(Default)]
pub(super) struct RetiredTail{keys:Vec<HeldKey>,ime:bool}
impl RetiredTail{
    pub fn blocked(&self)->bool{!self.keys.is_empty()||self.ime}
    pub fn consumes(&mut self,kind:u32,code:u32,origin:u32,text:&str)->bool{
        if matches!(kind,7|8){
            if let Some(i)=self.keys.iter().position(|k|k.physical(code,text)){
                if kind==8&&self.keys[i].exact(code,text){self.keys.remove(i);}
                return true
            }
        }
        if self.ime&&matches!(kind,9..=11)&&origin==5{
            if kind==11{self.ime=false;}return true
        }
        false
    }
}
pub(super) struct Draft{
    pub id:Identity,pub edit:TextEdit,pub operator:FilterOperator,
    revision:u64,last_tag:u64,pending:Option<Pending>,
    held_keys:Vec<HeldKey>,printable_lane:Option<bool>,enter_down:bool,ime_wait:bool,ime_result:bool,ime_cancelled:bool,
}
impl Draft{
    pub fn new(id:Identity,p:&FilterProjection,tag:u64)->Option<Self>{
        let (operator,text)=initial(p)?;
        if tag==0{return None}
        let mut edit=TextEdit::new(&text).with_input_budget(rune::InputBudget::chars(4096).user_input_only());
        edit.set_single_line(true);edit.focused=true;edit.set_selection(0,text.len());
        Some(Self{id,edit,operator,revision:0,last_tag:tag,pending:None,held_keys:vec![],printable_lane:None,enter_down:false,
            ime_wait:false,ime_result:false,ime_cancelled:false})
    }
    // Continuation starts from the newly committed owner projection, never
    // from the spent draft value/selection/pending work. The old native tag
    // is only a monotone lower bound; the next actual key must advance it.
    pub fn continued(id:Identity,p:&FilterProjection,spent_tag:u64)->Option<Self>{
        let mut d=Self::new(id,p,spent_tag)?;let end=d.edit.text.len();d.edit.set_selection(end,end);Some(d)
    }
    pub fn spent_tag(&self)->u64{self.last_tag}
    pub fn same(&self,id:&Identity)->bool{&self.id==id}
    pub fn invalid(&self,h:&Header)->bool{
        if self.revision==0{return false}
        let no_effect_clear=self.edit.text.is_empty()&&editable(h,&self.id.column).is_some_and(|p|
            matches!(&p.committed,FilterCommitted::Absent)&&p.policy.as_ref().is_some_and(|v|v.empty_policy==FilterEmpty::Clear));
        !no_effect_clear&&action(h,&self.id.column,self.operator,&self.edit.text).is_none()
    }
    pub fn admit(&mut self,tag:u64)->bool{
        if tag<=self.last_tag||tag==0{return false}
        self.last_tag=tag;true
    }
    fn advance(&mut self)->bool{
        self.pending=None;
        let Some(n)=self.revision.checked_add(1)else{return false};self.revision=n;true
    }
    fn arm(&mut self,h:&Header,at:Instant,explicit:bool){
        self.pending=None;
        if self.edit.is_composing()||action(h,&self.id.column,self.operator,&self.edit.text).is_none(){return}
        let Some(policy)=editable(h,&self.id.column).and_then(|p|p.policy.as_ref())else{return};
        let delay=if explicit{Duration::ZERO}else{match policy.entry_mode{
            FilterEntry::Explicit=>return,FilterEntry::Immediate=>Duration::ZERO,
            FilterEntry::OwnerDelayed=>Duration::from_millis(u64::from(policy.delay_ms)),
        }};
        if let Some(due)=at.checked_add(delay){self.pending=Some(Pending{revision:self.revision,at:due,woken:false})}
    }
    pub fn cancel_pending(&mut self){self.pending=None;self.enter_down=false;}
    pub fn retire(self,tail:&mut RetiredTail){
        // New local activation is blocked while a prior exact physical or
        // composition tail is still owed; no two independent drafts merge.
        debug_assert!(!tail.blocked());
        tail.keys=self.held_keys;tail.ime=self.ime_wait;
    }
    pub fn cycle(&mut self,h:&Header){
        // A local operator click cannot repurpose an already held physical
        // key or an acknowledged composition. The old exact tail remains
        // owed to its old operator; the pending deadline is denied.
        if !self.held_keys.is_empty()||self.ime_wait||self.edit.is_composing(){
            self.cancel_pending();return
        }
        let Some(p)=editable(h,&self.id.column).and_then(|p|p.policy.as_ref())else{return};
        let Some(i)=p.operators.iter().position(|o|*o==self.operator)else{return};
        self.edit.cancel_composition();self.ime_cancelled=true;self.ime_wait=false;self.ime_result=false;self.enter_down=false;
        if !self.advance(){return}
        self.operator=p.operators[(i+1)%p.operators.len()];
        if !operand(self.operator){self.edit.replace_text("");}
        // Operator selection is local, never an implicit Apply. Enter or a
        // later committed value edit is a distinct actual input.
    }
    /// Native input has already spent its monotone ingress tag. Preserve
    /// the exact logical or scoped packed physical Down/Up tail in this
    /// opted B1 profile, never in the ordinary strict owner-cell route.
    /// No proposal can race the existing actor's matching key-up boundary.
    pub fn key_down_receipt(&mut self,h:&Header,code:u32,text:&str,mods:u32,at:Instant)->(bool,bool){
        // The actual operation admission is not its native handled polarity.
        // Only a fresh represented key that can act on this exact draft
        // (including real native printable fallback) can prove a boundary.
        let represented=code==0||matches!((code>>17)&3,1|2);
        let fresh=mods&16==0&&represented&&self.revision<u64::MAX;
        let editable=!self.edit.is_composing()&&!self.ime_wait;
        let printable=if code==0{(text=="Space"||text.chars().count()==1)&&mods&8==0&&(mods&2==0||mods&4!=0)}
            else{(code>>17)&3==1};
        let supported=text=="Enter"&&mods&15==0||
            operand(self.operator)&&(printable||
                mods&12==0&&matches!(text,"ArrowLeft"|"ArrowRight"|"Home"|"End"|"Backspace"|"Delete")||
                mods&2!=0&&mods&12==0&&matches!(text,"a"|"A"|"z"|"Z"|"y"|"Y"));
        let accepted=self.key_down(h,code,text,mods,at);
        let positive=accepted&&fresh&&editable&&supported;
        let admitted=if positive{
            // Mark only the newly admitted exact original Down, never a
            // consumed unsupported key or a repeat. Every exact Up still
            // retires its owed tail but only this origin can admit.
            self.held_keys.iter_mut().find(|k|k.exact(code,text)).is_some_and(|k|{k.positive_down=true;true})
        }else{false};
        (accepted,admitted)
    }
    fn key_down(&mut self,h:&Header,code:u32,text:&str,mods:u32,at:Instant)->bool{
        let repeat=mods&16!=0;
        let printable=code!=0||text.chars().count()==1&&text!=" ";
        if printable{
            let lane=code!=0;
            if self.printable_lane.is_some_and(|old|old!=lane){self.cancel_pending();return false}
            self.printable_lane=Some(lane);
        }
        let existing=self.held_keys.iter().position(|k|k.physical(code,text));
        if code!=0&&existing.is_none()&&self.held_keys.iter().any(|k|k.code!=0&&(k.code&0xff)==(code&0xff)){
            self.cancel_pending();return false
        }
        if repeat!=existing.is_some()||self.held_keys.len()>=16&&existing.is_none(){
            self.cancel_pending();return false
        }
        if let Some(i)=existing{
            let held=&mut self.held_keys[i];
            if code!=0&&(code>>17)&3==3{
                held.repeat_blocked=true;return (held.code>>17)&3!=2 // actual OS dead/IME fallback, never a new logical edit
            }
            if !held.exact(code,text)||held.repeat_blocked{
                self.cancel_pending();return false
            }
        }else{self.held_keys.push(HeldKey{code,text:text.to_owned(),repeat_blocked:false,positive_down:false});}
        if text=="Enter"{
            if mods&15==0&&!repeat&&!self.edit.is_composing()&&!self.ime_wait{self.enter_down=true;}
            return true
        }
        if self.edit.is_composing()||self.ime_wait||!operand(self.operator){return true}
        let key=match text{
            "ArrowLeft"=>Key::Left,"ArrowRight"=>Key::Right,"Home"=>Key::Home,"End"=>Key::End,
            "Backspace"=>Key::Backspace,"Delete"=>Key::Delete,
            c if mods&2!=0&&mods&12==0&&matches!(c,"a"|"A"|"z"|"Z"|"y"|"Y")=>Key::Command(c.to_ascii_lowercase().chars().next().unwrap()),
            _=>return true,
        };
        if mods&12!=0{return true}
        let before=self.edit.text.clone();let ev=KeyEvent{key,mods:Mods{shift:mods&1!=0,ctrl:mods&2!=0,cmd:mods&2!=0,alt:false,logo:false}};
        self.edit.key(&ev,None);
        if self.edit.text!=before&&self.advance(){self.arm(h,at,false)}
        true
    }
    pub fn key_up(&mut self,h:&Header,code:u32,text:&str,mods:u32,at:Instant)->bool{
        let Some(i)=self.held_keys.iter().position(|k|k.exact(code,text))else{self.cancel_pending();return false};
        let held=self.held_keys.remove(i);
        if text=="Enter"{
            let explicit=std::mem::take(&mut self.enter_down);
            if explicit&&mods&15==0&&!self.ime_wait&&!self.edit.is_composing(){self.arm(h,at,true);}
        }
        held.positive_down
    }
    pub fn release_safe(&self)->bool{self.held_keys.is_empty()&&!self.ime_wait&&self.pending.is_none()&&!self.enter_down}
    pub fn fresh_cancel_boundary(&self)->bool{self.held_keys.is_empty()&&!self.ime_wait&&!self.edit.is_composing()}
    #[cfg(test)]pub(super) fn pending_for_test(&self)->bool{self.pending.is_some()}
    pub fn can_start_ime(&self)->bool{operand(self.operator)&&!self.ime_wait}
    pub fn ime_start(&mut self)->bool{
        if !self.can_start_ime(){return false}
        self.edit.cancel_composition();self.cancel_pending();self.ime_wait=true;
        self.ime_result=false;self.ime_cancelled=false;true
    }
    pub fn ime(&mut self,h:&Header,kind:u32,origin:u32,text:&str,code:u32,at:Instant)->bool{
        if !operand(self.operator){return false}
        if text.chars().any(char::is_control)||text.encode_utf16().count()>4096{self.pending=None;return false}
        match(kind,origin){
            (10,5) if self.ime_wait=>{
                if text.is_empty()&&self.ime_result{
                    // The empty COMPSTR after RESULT is an actual accepted
                    // tail, never a new segment or a duplicate result.
                    self.edit.cancel_composition();return !self.edit.is_composing()
                }
                self.ime_result=false;self.cancel_pending();
                let cursor=code.checked_sub(1).map(|n|(n as usize,n as usize));
                self.edit.ime(&Ime::Preedit(text.into(),cursor,Vec::new()));
                let exact=if text.is_empty(){!self.edit.is_composing()}
                    else{self.edit.preedit()==Some((text,cursor))};
                if !exact{self.edit.cancel_composition();self.ime_cancelled=true;}
                exact
            },
            (11,5)=>{
                let was_wait=self.ime_wait;
                self.edit.cancel_composition();
                let result=was_wait&&self.ime_result;
                if !result{self.cancel_pending();self.ime_cancelled=true;}
                else{self.ime_cancelled=false;}
                self.ime_wait=false;self.ime_result=false;
                was_wait&&!self.edit.is_composing()
            },
            (9,4|5)=>{
                if text.is_empty()||self.revision==u64::MAX||
                    origin==4&&(self.edit.is_composing()||self.ime_wait)||
                    origin==5&&(!self.ime_wait||self.ime_result||self.ime_cancelled){return false}
                let anchor=self.edit.anchor;let focus=self.edit.focus;
                let a=anchor.min(focus);let b=anchor.max(focus);
                let Some(selected)=self.edit.text.get(a..b)else{return false};
                let count=self.edit.text.encode_utf16().count()-selected.encode_utf16().count();
                if count+text.encode_utf16().count()>4096{self.pending=None;return false}
                let before=self.edit.text.clone();let mut expected=before.clone();expected.replace_range(a..b,text);
                let Some(caret)=a.checked_add(text.len())else{return false};
                self.edit.ime(&Ime::Commit(text.into()));
                // No positive sideband or future owner effect from a
                // suppressed/truncated/normalized/otherwise nonexact commit.
                if self.edit.text!=expected||self.edit.anchor!=caret||self.edit.focus!=caret||self.edit.is_composing(){
                    self.edit.cancel_composition();self.edit.replace_text(before);self.edit.clear_history();
                    self.edit.set_selection(anchor,focus);
                    self.cancel_pending();self.ime_result=false;self.ime_cancelled=true;return false
                }
                if origin==5{self.ime_wait=true;self.ime_result=true;self.enter_down=false;}
                if self.edit.text!=before&&self.advance(){self.arm(h,at,false)}
                true
            },
            _=>false,
        }
    }
    pub fn wake_due(&mut self,now:Instant,tx:&mut Tx)->bool{
        if !self.held_keys.is_empty()||self.ime_wait{return false}
        let Some(p)=self.pending.as_mut()else{return false};
        if p.revision!=self.revision||self.edit.is_composing(){self.pending=None;return false}
        if now<p.at{tx.wake_after(p.at.saturating_duration_since(now));return false}
        if p.woken{return false}p.woken=true;true
    }
    pub fn take_due(&mut self,h:&Header,now:Instant)->Option<Action>{
        if !self.held_keys.is_empty()||self.ime_wait{return None}
        let p=self.pending.as_ref()?;
        if now<p.at{return None}
        let p=self.pending.take()?;
        if p.revision!=self.revision||self.edit.is_composing()||now.saturating_duration_since(p.at)>Duration::from_secs(2){return None}
        action(h,&self.id.column,self.operator,&self.edit.text)
    }
}

#[cfg(test)]
pub(super) fn fixture_for_reject_start(entry:FilterEntry)->(Header,Draft){
    let (h,id)=tests::setup(entry,FilterEmpty::Clear,FilterEditor::Text,crate::owner_header::FilterValueKind::Text);
    let d=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
    (h,d)
}
#[cfg(test)]
mod tests{
    use super::*;
    use crate::owner_header::{BodyStamp,FilterPolicy,FilterValueKind,HeaderColumn,HeaderStamp,Instance};
    use crate::data_nav::owner::Version;
    pub(super) fn setup(entry:FilterEntry,empty:FilterEmpty,editor:FilterEditor,kind:FilterValueKind)->(Header,Identity){
        let stamp=HeaderStamp{source:1,columns:1,filters:1,order:1,choices:1};
        let h=Header{stamp,columns:vec![HeaderColumn{key:"i:7".into(),caption:"Duplicate".into(),visible:true,mandatory:false,eligible:true,
            visibility:true,movable:false,sort:true,filter_active:false,filter_summary:String::new(),width_dip:120.,resize:None,
            inline_filter:Some(FilterProjection{paged_values:None,distinct_values:None,date_picker:None,clear_allowed:true,committed:FilterCommitted::Absent,
            policy:Some(FilterPolicy{editor,operators:vec![FilterOperator::Equal],value_kinds:vec![kind],entry_mode:entry,
                delay_ms:if entry==FilterEntry::OwnerDelayed{200}else{0},empty_policy:empty})})}],
            visible_order:vec!["i:7".into()],sort:vec![],presets:vec![],source_total:0,allow_zero_visible:true,
            allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:Some(FilterProfile::B1)};
        let id=Identity{scope:Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:1,owner_incarnation:1,attachment:1,document_generation:1},
            pair:PairStamp{header:stamp,body:BodyStamp{version:Version{generation:1,revision:1},data_epoch:1,source_epoch:1}},
            column:"i:7".into(),key:"filter".into(),lease:NativeLease{session:1,attachment:1,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true},
            rect:[1.,2.,120.,20.]};
        assert!(h.validate().is_ok());(h,id)
    }
    #[test]
    fn inline_filter_typed_delay_ime_cancel_and_single_take(){
        let (h,id)=setup(FilterEntry::OwnerDelayed,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        let at=Instant::now();let mut d=Draft::new(id.clone(),editable(&h,"i:7").unwrap(),1).unwrap();
        assert!(d.admit(2));assert!(!d.admit(2));
        d.ime(&h,9,4,"a",0,at);assert!(d.take_due(&h,at+Duration::from_millis(199)).is_none());
        assert!(d.ime_start());assert!(!d.ime_start());
        d.ime(&h,10,5,"ж",1,at+Duration::from_millis(199));
        assert!(d.take_due(&h,at+Duration::from_secs(1)).is_none());
        d.ime(&h,11,5,"",0,at+Duration::from_millis(201));
        assert!(d.take_due(&h,at+Duration::from_secs(1)).is_none());
        d.ime(&h,9,5,"late",0,at+Duration::from_millis(205));assert_eq!(d.edit.text,"a");
        assert!(d.ime_start());
        d.ime(&h,10,5,"я",1,at+Duration::from_millis(299));
        d.ime(&h,9,5,"я",0,at+Duration::from_millis(300));
        d.ime(&h,9,5,"я",0,at+Duration::from_millis(300)); // duplicate result
        d.ime(&h,9,4,"я",0,at+Duration::from_millis(300)); // converted duplicate WM_CHAR during exact owned tail
        d.ime(&h,10,5,"",0,at+Duration::from_millis(301));
        assert!(d.take_due(&h,at+Duration::from_millis(499)).is_none());
        assert!(d.take_due(&h,at+Duration::from_millis(500)).is_none());
        d.ime(&h,11,5,"",0,at+Duration::from_millis(501));
        assert!(matches!(d.take_due(&h,at+Duration::from_millis(501)),Some(Action::ApplyFilter{criterion,..})if criterion.values==vec![FilterScalar::Text{value:"aя".into()}]));
        assert!(d.take_due(&h,at+Duration::from_secs(2)).is_none());
        let mut changed=id.clone();changed.rect[0]+=1.;assert!(d.same(&id)&&!d.same(&changed));
    }
    #[test]
    fn inline_filter_ime_multisegment_whole_result_after_end_or_no_partial(){
        let (h,id)=setup(FilterEntry::Immediate,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        let at=Instant::now();let mut d=Draft::new(id.clone(),editable(&h,"i:7").unwrap(),1).unwrap();
        assert!(d.ime_start());d.ime(&h,10,5,"你",1,at);d.ime(&h,9,5,"你",0,at);
        d.ime(&h,10,5,"",0,at);assert!(d.take_due(&h,at).is_none());
        d.ime(&h,10,5,"好",1,at);d.ime(&h,9,5,"好",0,at);d.ime(&h,9,5,"好",0,at);
        assert!(d.take_due(&h,at).is_none());
        d.ime(&h,11,5,"",0,at);
        assert!(matches!(d.take_due(&h,at),Some(Action::ApplyFilter{criterion,..})if criterion.values==vec![FilterScalar::Text{value:"你好".into()}]));
        assert!(d.take_due(&h,at).is_none());
        let mut canceled=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
        assert!(canceled.ime_start());canceled.ime(&h,9,5,"你",0,at);canceled.ime(&h,10,5,"好",1,at);
        canceled.ime(&h,11,5,"",0,at);assert!(canceled.take_due(&h,at).is_none());
        assert_eq!(canceled.edit.text,"你"); // local partial is not owner mutation
    }
    #[test]
    fn inline_filter_explicit_signed_and_empty_policy_not_caption(){
        let (h,id)=setup(FilterEntry::Explicit,FilterEmpty::Reject,FilterEditor::Signed,FilterValueKind::Signed);
        let at=Instant::now();let mut d=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
        d.ime(&h,9,4,"+1",0,at);d.key_down(&h,0,"Enter",0,at);d.key_up(&h,0,"Enter",0,at);assert!(d.take_due(&h,at).is_none());
        d.key_down(&h,0,"a",2,at);d.key_up(&h,0,"a",2,at);d.ime(&h,9,4,"-9223372036854775808",0,at);
        assert!(d.take_due(&h,at+Duration::from_secs(2)).is_none());
        d.key_down(&h,0,"Enter",16,at);assert!(d.take_due(&h,at).is_none());d.key_down(&h,0,"Enter",0,at);
        assert!(d.take_due(&h,at).is_none());d.key_down(&h,0,"Enter",16,at);d.key_up(&h,0,"Enter",0,at);
        assert!(matches!(d.take_due(&h,at),Some(Action::ApplyFilter{criterion,..})if criterion.values==vec![FilterScalar::Signed{value:i64::MIN}]));
        assert!(action(&h,"Duplicate",FilterOperator::Equal,"1").is_none());
    }
    #[test]
    fn inline_filter_immediate_waits_exact_key_up_and_rejects_mismatch(){
        let (h,id)=setup(FilterEntry::Immediate,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        let at=Instant::now();let mut d=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
        d.key_down(&h,0,"a",0,at);d.ime(&h,9,4,"a",0,at);
        assert!(d.take_due(&h,at).is_none());
        d.key_up(&h,0,"b",0,at);d.key_up(&h,0,"a",0,at);
        assert!(d.take_due(&h,at).is_none());
        d.key_down(&h,0,"c",0,at);d.ime(&h,9,4,"c",0,at);
        d.key_down(&h,0,"c",16,at);assert!(d.take_due(&h,at).is_none());
        d.key_up(&h,0,"c",0,at);
        assert!(matches!(d.take_due(&h,at),Some(Action::ApplyFilter{criterion,..})if criterion.values==vec![FilterScalar::Text{value:"ac".into()}]));
        assert!(d.take_due(&h,at).is_none());
        d.key_down(&h,0,"d",0,at);d.ime(&h,9,4,"d",0,at);
        d.key_down(&h,0,"d",0,at);d.key_up(&h,0,"d",0,at);
        assert!(d.take_due(&h,at).is_none());
        let code=0x8000_0000|0x41|(0x1e<<8)|(1<<17);
        assert!(!d.key_down(&h,code,"a",0,at)); // no mixed legacy/packed printable lane
        let id=d.id.clone();let mut d=Draft::new(id,editable(&h,"i:7").unwrap(),10).unwrap();
        let blocked_repeat=0x8000_0000|0x41|(0x1e<<8)|(3<<17);
        assert!(d.key_down(&h,code,"a",0,at));d.ime(&h,9,4,"a",0,at);
        assert!(d.key_down(&h,blocked_repeat,"",16,at));assert!(d.take_due(&h,at).is_none());
        d.key_up(&h,code,"a",0,at);assert!(d.take_due(&h,at).is_some());
        assert!(d.key_down(&h,code,"a",0,at));
        assert!(!d.key_down(&h,code+(1<<8),"a",0,at)); // duplicate held VK, different scan
        let mut retired=RetiredTail::default();d.retire(&mut retired);
        assert!(retired.blocked()&&retired.consumes(7,blocked_repeat,3,"")&&retired.consumes(8,code,3,"a")&&!retired.blocked());
    }
    #[test]
    fn b1_admission_receipt_separates_exact_key_unicode_and_ime_from_consumed_denial(){
        let (h,id)=setup(FilterEntry::Immediate,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        let at=Instant::now();let mut d=Draft::new(id.clone(),editable(&h,"i:7").unwrap(),1).unwrap();
        assert_eq!(d.key_down_receipt(&h,0,"F1",0,at),(true,false));
        assert!(!d.key_up(&h,0,"F1",0,at)); // exact unsupported tail spent, never positive
        assert_eq!(d.key_down_receipt(&h,0,"a",0,at),(true,true));
        assert_eq!(d.key_down_receipt(&h,0,"a",16,at),(true,false));
        assert_eq!(d.key_down_receipt(&h,0,"a",0,at),(false,false));
        assert!(!d.key_up(&h,0,"b",0,at));assert!(d.key_up(&h,0,"a",0,at));
        assert!(d.ime(&h,9,4,"я",0,at));assert_eq!(d.edit.text,"я");
        d.edit.set_selection(0,d.edit.text.len());
        assert!(d.ime(&h,9,4,"я",0,at)); // exact same replacement plus actual caret is admission
        assert!(!d.ime(&h,9,4,"\n",0,at));
        assert!(!d.ime(&h,9,5,"orphan",0,at));assert!(!d.ime(&h,10,5,"orphan",0,at));assert!(!d.ime(&h,11,5,"",0,at));
        assert!(d.ime_start());assert!(!d.ime_start());
        assert!(d.ime(&h,10,5,"你",1,at));assert!(!d.ime(&h,9,4,"duplicate",0,at));
        assert!(d.ime(&h,9,5,"你",0,at));assert!(!d.ime(&h,9,5,"你",0,at));
        assert!(d.ime(&h,10,5,"",0,at));assert!(d.ime(&h,11,5,"",0,at));assert!(!d.ime(&h,11,5,"",0,at));
        let mut dead=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
        let no_logical=0x8000_0000|0x41|(0x1e<<8)|(3<<17);
        assert_eq!(dead.key_down_receipt(&h,no_logical,"",0,at),(true,false));
    }
    #[test]
    fn inline_filter_operator_cycle_denied_while_key_or_ime_tail_owed(){
        let (mut h,id)=setup(FilterEntry::Immediate,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        h.columns[0].inline_filter.as_mut().unwrap().policy.as_mut().unwrap().operators.push(FilterOperator::Contains);
        assert!(h.validate().is_ok());
        let at=Instant::now();let mut d=Draft::new(id,editable(&h,"i:7").unwrap(),1).unwrap();
        d.key_down(&h,0,"a",0,at);d.ime(&h,9,4,"a",0,at);
        assert!(d.pending_for_test());d.cycle(&h);
        assert_eq!(d.operator,FilterOperator::Equal);assert!(!d.pending_for_test());
        d.ime(&h,9,4,"b",0,at);assert!(d.take_due(&h,at).is_none()); // old key tail, still Equal
        d.key_up(&h,0,"a",0,at);
        assert!(matches!(d.take_due(&h,at),Some(Action::ApplyFilter{criterion,..})if criterion.operator==FilterOperator::Equal));
        assert!(d.ime_start());d.ime(&h,10,5,"x",1,at);d.ime(&h,9,5,"x",0,at);
        assert!(d.pending_for_test());d.cycle(&h);
        assert_eq!(d.operator,FilterOperator::Equal);assert!(!d.pending_for_test());
        d.ime(&h,9,5,"x",0,at);assert_eq!(d.edit.text,"abx");d.ime(&h,11,5,"",0,at);
        assert!(d.take_due(&h,at).is_none());d.cycle(&h);
        assert_eq!(d.operator,FilterOperator::Contains);
        assert!(d.take_due(&h,at).is_none()); // operator change itself never offers
    }
    #[test]
    fn inline_filter_opaque_clear_only_and_committed_empty_exact(){
        let (mut h,_)=setup(FilterEntry::Immediate,FilterEmpty::Clear,FilterEditor::Text,FilterValueKind::Text);
        let c=&mut h.columns[0];c.filter_active=true;c.filter_summary="opaque".into();
        c.inline_filter.as_mut().unwrap().committed=FilterCommitted::Opaque;
        assert!(editable(&h,"i:7").is_none()&&action(&h,"i:7",FilterOperator::Equal,"x").is_none());
        assert!(Action::ClearFilter{column:"i:7".into()}.validate(&h).is_ok());
        h.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:"i:7".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:"x".into()}]}};
        assert!(matches!(action(&h,"i:7",FilterOperator::Equal,""),Some(Action::ClearFilter{..})));
        h.columns[0].inline_filter.as_mut().unwrap().committed=FilterCommitted::Exact{criterion:FilterCriterion{paged_selection:None,selection:None,column:"i:7".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:"x\ny".into()}]}};
        assert!(editable(&h,"i:7").is_none()&&Action::ClearFilter{column:"i:7".into()}.validate(&h).is_ok());
        h.inline_filter_profile=None;assert!(action(&h,"i:7",FilterOperator::Equal,"x").is_none());
    }
}
