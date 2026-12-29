// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact actor-owned C2 private Pair/RawBook/Nav/Book, pre-effect reservation
//! and action-only compare. No direct root/raw admission or provider Apply.
use super::*;
use super::super::{LeafHold,LeafAction};
use crate::owner_header::{FilterCommitted,FilterOperator,FilterEditor,body::{BodyTarget,SelectionMode}};
use crate::owner_header_worker::c2_leaf_pair as pair_worker;
use crate::owner_cell_presentation::{Presentation,DEFAULT_ROW_HEIGHT};
use crate::{UNSUPPORTED,OUT_OF_RANGE as RANGE};
use wire::leaf_wire::{LeafReceiptV2,ProviderWitness,LeafViewV2,PolicyKind,ModeV2};

const READ_CAP:usize=8*1024*1024;const CATALOGUE_CAP:usize=2*1024*1024;
// Two simultaneously retained exact role buffers and one bounded transient
// canonical read; Tree additionally retains old mounted/sibling charges.
const CEILING:usize=3*READ_CAP+CATALOGUE_CAP+super::super::CONTROL_CHARGE;

#[derive(Clone,Debug,PartialEq,Eq,serde::Serialize)]
struct SelectionMeta{epoch:u64,target:Option<BodyTarget>}
#[derive(Clone,Debug,PartialEq,Eq)]
struct LeafMeta{kind:&'static str,selection_mode:SelectionMode,clear_selection:bool,selection:SelectionMeta}
impl serde::Serialize for LeafMeta{
    fn serialize<S:serde::Serializer>(&self,s:S)->Result<S::Ok,S::Error>{
        use serde::ser::SerializeStruct;
        let passive=self.kind=="passive";
        let mut v=s.serialize_struct("LeafMeta",if passive{1}else{4})?;
        v.serialize_field("kind",self.kind)?;
        if !passive{v.serialize_field("selection_mode",&self.selection_mode)?;v.serialize_field("clear_selection",&self.clear_selection)?;v.serialize_field("selection",&self.selection)?;}
        v.end()
    }
}
impl LeafMeta{
    fn from_wire(v:LeafViewV2)->Result<Self,Code>{
        match v.kind{
            PolicyKind::Passive=>Ok(Self{kind:"passive",selection_mode:SelectionMode::None,clear_selection:false,selection:SelectionMeta{epoch:1,target:None}}),
            PolicyKind::Interactive=>{
                let selection=v.selection.ok_or(INVALID_SCHEMA)?;
                let selection_mode=match v.selection_mode.ok_or(INVALID_SCHEMA)?{ModeV2::None=>SelectionMode::None,ModeV2::Row=>SelectionMode::Row,ModeV2::Cell=>SelectionMode::Cell};
                Ok(Self{kind:"interactive",selection_mode,clear_selection:v.clear_selection.ok_or(INVALID_SCHEMA)?,
                    selection:SelectionMeta{epoch:selection.epoch,target:selection.target}})
            },
        }
    }

    fn target_present(&self,p:&Pair,t:&BodyTarget)->bool{
        let mode=matches!((self.selection_mode,t),(SelectionMode::Row,BodyTarget::Row{..})|(SelectionMode::Cell,BodyTarget::Cell{..}));
        mode&&p.spec.rows.iter().any(|r|r.key==t.row())&&t.column().is_none_or(|c|p.header.visible_order.iter().any(|k|k==c))
    }
    fn validate(&self,p:&Pair)->Result<(),Code>{
        p.validate()?;
        if self.kind=="passive"{return if self.selection_mode==SelectionMode::None&&!self.clear_selection&&self.selection.epoch==1&&self.selection.target.is_none()&&h::detail::passive_header(&p.header)&&p.body_profile().is_none(){Ok(())}else{Err(INVALID_SCHEMA)}}
        if self.kind!="interactive"||p.body_profile().is_some()||self.selection.epoch==0||
            self.selection_mode==SelectionMode::None&&self.clear_selection||
            self.selection.target.as_ref().is_some_and(|t|!self.target_present(p,t))||
            p.header.columns.iter().any(|c|c.eligible||c.visibility||c.movable||c.sort||c.resize.is_some()||
                c.inline_filter.as_ref().is_some_and(|f|f.distinct_values.is_some()||f.paged_values.is_some()||
                    f.policy.as_ref().is_some_and(|p|matches!(p.editor,FilterEditor::Facet|FilterEditor::OwnerRaw))||
                    matches!(&f.committed,FilterCommitted::Exact{criterion} if matches!(criterion.operator,FilterOperator::FacetSet|FilterOperator::OwnerRaw))))||
            !p.header.presets.is_empty()||p.header.allow_multi_sort!=(p.header.sort.len()>1){return Err(INVALID_SCHEMA)}
        Ok(())
    }
    fn same_policy(&self,n:&Self)->bool{self.kind==n.kind&&self.selection_mode==n.selection_mode&&self.clear_selection==n.clear_selection}
}
fn actual_catalogue(p:&Pair,r:Vec<h::detail::Relation>)->Result<Catalogue,Code>{
    let rows=p.spec.rows.iter().map(|x|x.key.clone()).collect::<Vec<_>>();
    let c=Catalogue::new(&rows,r)?;
    if c.charge>CATALOGUE_CAP{return Err(RANGE)}Ok(c)
}
#[derive(serde::Serialize)]
struct ActualLeafRead<'a>{
    version:u16,token:&'a Token,publication:&'a Publication,role:&'static str,pair:PairStamp,
    header:&'a Header,snapshot:h::SnapshotView<'a>,relations:&'a [h::detail::Relation],leaf_view:&'a LeafMeta,
}
struct BoundedRead{bytes:Vec<u8>,limit:bool}
impl std::io::Write for BoundedRead{
    fn write(&mut self,src:&[u8])->std::io::Result<usize>{
        let Some(needed)=self.bytes.len().checked_add(src.len())else{
            self.limit=true;return Err(std::io::Error::other("bounded leaf read overflow"))};
        if needed>READ_CAP{self.limit=true;return Err(std::io::Error::other("bounded leaf read limit"))}
        if needed>self.bytes.capacity(){
            let cap=(self.bytes.capacity().max(256)*2).max(needed).min(READ_CAP);
            if self.bytes.try_reserve_exact(cap-self.bytes.len()).is_err()||self.bytes.capacity()>READ_CAP{
                self.limit=true;return Err(std::io::Error::other("bounded leaf read reserve"))
            }
        }
        self.bytes.extend_from_slice(src);Ok(src.len())
    }
    fn flush(&mut self)->std::io::Result<()>{Ok(())}
}
fn buffers_charge(next:&Vec<u8>,adopted:&Vec<u8>,transient:usize,cat:&Catalogue)->Result<usize,Code>{
    if next.is_empty()||adopted.is_empty()||next.capacity()>READ_CAP||adopted.capacity()>READ_CAP||
        transient>READ_CAP||cat.charge>CATALOGUE_CAP{return Err(RANGE)}
    let charge=next.capacity().checked_add(adopted.capacity()).and_then(|n|n.checked_add(transient))
        .and_then(|n|n.checked_add(cat.charge)).and_then(|n|n.checked_add(super::super::CONTROL_CHARGE)).ok_or(RANGE)?;
    if charge>CEILING{return Err(RANGE)}Ok(charge)
}
#[derive(serde::Serialize)]
struct ActualReceiptRead<'a>{
    version:u16,receipt:&'a LeafReceiptV2,role:&'static str,pair:PairStamp,header:&'a Header,
    snapshot:h::SnapshotView<'a>,relations:&'a [h::detail::Relation],leaf_view:&'a LeafMeta,
}
fn projected(m:&Publication,p:&Pair,c:&Catalogue,meta:&LeafMeta,role:&'static str)->Result<Vec<u8>,Code>{
    projected_role(m,p,c,meta,role,None)
}
#[derive(serde::Serialize)]
struct ActualLiveChildRead<'a>{
    version:u16,token:&'a Token,publication:&'a Publication,role:&'static str,pair:PairStamp,
    header:&'a Header,snapshot:h::SnapshotView<'a>,relations:&'a[h::detail::Relation],leaf_view:&'a LeafMeta,witness:ProviderWitness,
}
fn projected_live(m:&Publication,p:&Pair,c:&Catalogue,meta:&LeafMeta,role:&'static str,witness:ProviderWitness)->Result<Vec<u8>,Code>{
    meta.validate(p)?;
    if !witness.valid()||actual_catalogue(p,c.relations.clone())?!=*c{return Err(STALE)}
    let mut out=BoundedRead{bytes:Vec::new(),limit:false};
    let v=ActualLiveChildRead{version:2,token:&m.token,publication:m,role,pair:p.stamp(),header:&p.header,snapshot:h::body_value(p).snapshot,
        relations:&c.relations,leaf_view:meta,witness};
    if serde_json::to_writer(&mut out,&v).is_err(){return Err(if out.limit{RANGE}else{INVALID_SCHEMA})}
    let b=out.bytes;if b.is_empty()||b.capacity()>READ_CAP{return Err(RANGE)}
    wire::leaf_wire::verify_live_child(&b,m,p.stamp(),role,witness)?;Ok(b)
}
fn projected_role(m:&Publication,p:&Pair,c:&Catalogue,meta:&LeafMeta,role:&'static str,receipt:Option<&LeafReceiptV2>)->Result<Vec<u8>,Code>{
    meta.validate(p)?;
    if actual_catalogue(p,c.relations.clone())?!=*c{return Err(STALE)}
    let v=ActualLeafRead{version:2,token:&m.token,publication:m,role,pair:p.stamp(),header:&p.header,
        snapshot:h::body_value(p).snapshot,relations:&c.relations,leaf_view:meta};
    let mut out=BoundedRead{bytes:Vec::new(),limit:false};
    let receipt=receipt.filter(|_|matches!(role,"previous_passive"|"staged"|"adopted_await_ack"));
    let result=if let Some(r)=receipt{
        if &r.mount!=m{return Err(STALE)}
        serde_json::to_writer(&mut out,&ActualReceiptRead{version:2,receipt:r,role,pair:p.stamp(),header:&p.header,
            snapshot:h::body_value(p).snapshot,relations:&c.relations,leaf_view:meta})
    }else{serde_json::to_writer(&mut out,&v)};
    if result.is_err(){return Err(if out.limit{RANGE}else{INVALID_SCHEMA})}
    let b=out.bytes;if b.is_empty()||b.capacity()>READ_CAP{return Err(RANGE)}
    if let Some(r)=receipt{wire::leaf_wire::verify_core_child(&b,r,p.stamp(),role)?;}
    else{wire::leaf_wire::verify_private_read(&b,m,p.stamp(),role)?;}
    Ok(b)
}
// Exact actual pair proof for this held interactive child. Do not loosen
// PrivateChild::checked/current (v1 remains passive).
fn actual_private<'a>(book:&'a Book,raw:&RawBook,node:&UiNode,scope:&Scope,id:&PublicationId,phase:PublicationPhase)->Result<&'a Pair,Code>{
    book.check_bound_native(scope,raw.lease(&node.name),scope.document_generation)?;
    let e=book.entry(scope)?;let pair=e.pair.as_ref().ok_or(STALE)?;let view=raw.view(&node.name)?;
    if e.retired||e.source_uncertain||e.unacknowledged()!=0||e.transaction.is_some()||e.resize_capture.is_some()||
        e.facet.debt()||e.facet.has_page()||e.facet.mutation_held()||e.paged.active()||e.paged.debt()||e.paged.mutation_held()||
        book.detail_registry.is_some()||book.scope().as_ref()!=Some(scope)||
        e.publication.as_ref().is_none_or(|p|p.identity!=*id||p.phase!=phase)||book.serial!=id.serial||
        id.scope!=*scope||pair.stamp()!=id.actual||scope.instance.root!=node.name||
        raw.has_active_claims()||raw.has_pending()||!raw.header_only(&node.name)||!raw.window_source_certain(&node.name)||
        pair.spec.owner_cell.as_deref()!=Some(&view)||BodyStamp::from(view.stamp)!=pair.stamp().body||
        node.data_nav.as_ref().is_none_or(|x|!Arc::ptr_eq(&x.0,&pair.spec))||
        pair.spec.owner_header.as_ref().is_none_or(|r|r.scope!=*scope)||pair.body_profile().is_some(){return Err(STALE)}
    pair.validate()?;Ok(pair)
}
fn admits(meta:&LeafMeta,p:&Pair,a:&LeafAction)->Result<bool,Code>{
    meta.validate(p)?;
    if meta.kind!="interactive"{return Err(UNSUPPORTED)}
    match a{
        LeafAction::ApplyFilter{column,criterion}=>{
            if matches!(criterion.operator,FilterOperator::FacetSet|FilterOperator::OwnerRaw)||criterion.selection.is_some()||
                criterion.paged_selection.is_some(){return Err(UNSUPPORTED)}
            a.header_action().ok_or(INVALID_SCHEMA)?.validate(&p.header)?;
            let c=p.header.column(column).and_then(|c|c.inline_filter.as_ref()).ok_or(INVALID_SCHEMA)?;
            Ok(!matches!(&c.committed,FilterCommitted::Exact{criterion:old}if old==criterion))
        },
        LeafAction::ClearFilter{column}=>{
            let f=p.header.column(column).filter(|c|c.visible).and_then(|c|c.inline_filter.as_ref()).ok_or(UNSUPPORTED)?;
            if !f.clear_allowed{return Err(UNSUPPORTED)}
            if matches!(&f.committed,FilterCommitted::Absent){return Ok(false)}
            a.header_action().ok_or(INVALID_SCHEMA)?.validate(&p.header)?;Ok(true)
        },
        LeafAction::Select{target}=>{
            if !meta.target_present(p,target){return Err(INVALID_SCHEMA)}
            Ok(meta.selection.target.as_ref()!=Some(target))
        },
        LeafAction::ClearSelection=>{
            if !meta.clear_selection||meta.selection_mode==SelectionMode::None{return Err(UNSUPPORTED)}
            Ok(meta.selection.target.is_some())
        },
    }
}
fn headroom(book:&Book,p:&Pair,meta:&LeafMeta,a:&LeafAction)->Result<(),Code>{
    // Current actual Book retire_at/retire_publication/detach_retired
    // allocate no new private serial. Refresh requires one next private
    // publication serial. External Tree reserves separate collapse serials.
    book.serial.checked_add(1).ok_or(RANGE)?;
    if p.body.version.revision==u64::MAX||p.body.data_epoch==u64::MAX{return Err(RANGE)}
    let may=match a{
        LeafAction::ApplyFilter{..}|LeafAction::ClearFilter{..}=>{
            if p.header.stamp.filters==u64::MAX{return Err(RANGE)}
            meta.selection.target.is_some()
        },
        LeafAction::Select{..}|LeafAction::ClearSelection=>true,
    };
    if may&&meta.selection.epoch==u64::MAX{return Err(RANGE)}Ok(())
}
fn row_height(p:Option<&Presentation>,row:usize)->Result<f32,Code>{
    p.map_or(Ok(DEFAULT_ROW_HEIGHT),|p|p.row_extent(row).map(|(_,h)|h).ok_or(INVALID_SCHEMA))
}
fn same_effective_row(old:&Pair,new:&Pair,oi:usize,ni:usize)->Result<bool,Code>{
    let a=&old.spec;let b=&new.spec;let ap=a.owner_cell_presentation.as_deref();let bp=b.owner_cell_presentation.as_deref();
    if a.rows[oi].key!=b.rows[ni].key||a.rows[oi].cells!=b.rows[ni].cells||row_height(ap,oi)?.to_bits()!=row_height(bp,ni)?.to_bits(){return Ok(false)}
    for(ci,col)in a.columns.iter().enumerate(){
        let Some(j)=b.columns.iter().position(|c|c.key==col.key)else{return Ok(false)};
        let ad=ap.and_then(|p|p.cell(oi,ci));let bd=bp.and_then(|p|p.cell(ni,j));
        if ad!=bd{return Ok(false)}
        if let Some(icon)=ad.and_then(|d|d.icon.as_deref()){
            let (Some(ai),Some(bi))=(ap.unwrap().asset(icon),bp.unwrap().asset(icon))else{return Ok(false)};
            if serde_json::to_vec(ai).map_err(|_|INVALID_SCHEMA)?!=serde_json::to_vec(bi).map_err(|_|INVALID_SCHEMA)?{return Ok(false)}
        }
    }
    Ok(true)
}
fn action_only(old:&Pair,om:&LeafMeta,oc:&Catalogue,new:&Pair,nm:&LeafMeta,nc:&Catalogue,a:&LeafAction)->Result<(),Code>{
    if !admits(om,old,a)?||!om.same_policy(nm)||!super::super::successor(old.stamp(),new.stamp()){return Err(STALE)}
    nm.validate(new)?;
    if actual_catalogue(old,oc.relations.clone())?!=*oc||actual_catalogue(new,nc.relations.clone())?!=*nc{return Err(STALE)}
    let expected_selection=match a{
        LeafAction::Select{target}=>{
            if !new.same_content(old)?||oc!=nc{return Err(INVALID_SCHEMA)}
            Some(target.clone())
        },
        LeafAction::ClearSelection=>{
            if !new.same_content(old)?||oc!=nc{return Err(INVALID_SCHEMA)}
            None
        },
        LeafAction::ApplyFilter{column,..}|LeafAction::ClearFilter{column}=>{
            let action=a.header_action().ok_or(INVALID_SCHEMA)?;
            let changes=new.header.changes_from(&old.header)?;
            if !action.matches_committed(&old.header,&new.header,changes)||new.header.stamp.choices!=old.header.stamp.choices{return Err(INVALID_SCHEMA)}
            let mut expected=old.header.clone();expected.stamp.filters=new.header.stamp.filters;expected.source_total=new.header.source_total;
            let c=expected.columns.iter_mut().find(|c|&c.key==column).ok_or(INVALID_SCHEMA)?;
            let n=new.header.column(column).ok_or(INVALID_SCHEMA)?;
            c.filter_active=n.filter_active;c.filter_summary=n.filter_summary.clone();
            c.inline_filter.as_mut().ok_or(INVALID_SCHEMA)?.committed=n.inline_filter.as_ref().ok_or(INVALID_SCHEMA)?.committed.clone();
            if expected!=new.header||old.spec.sort!=new.spec.sort||old.spec.descending!=new.spec.descending{return Err(INVALID_SCHEMA)}
            let ar=&old.spec.rows;let br=&new.spec.rows;
            let overlap_old=ar.iter().filter(|r|br.iter().any(|n|n.key==r.key)).map(|r|&r.key).collect::<Vec<_>>();
            let overlap_new=br.iter().filter(|r|ar.iter().any(|n|n.key==r.key)).map(|r|&r.key).collect::<Vec<_>>();
            if overlap_old!=overlap_new{return Err(INVALID_SCHEMA)}
            for(i,r)in ar.iter().enumerate(){
                if let Some(j)=br.iter().position(|n|n.key==r.key){
                    if !same_effective_row(old,new,i,j)?||oc.relations.iter().find(|x|x.occurrence==r.key)!=nc.relations.iter().find(|x|x.occurrence==r.key){
                        return Err(INVALID_SCHEMA)
                    }
                }
            }
            om.selection.target.as_ref().filter(|t|nm.target_present(new,t)).cloned()
        },
    };
    let expected_epoch=if expected_selection==om.selection.target{Some(om.selection.epoch)}else{om.selection.epoch.checked_add(1)};
    if nm.selection.target!=expected_selection||Some(nm.selection.epoch)!=expected_epoch{return Err(INVALID_SCHEMA)}
    Ok(())
}
// Actual actor-only permit for the held first slice. Private fields, no
// deserializer and no constructor outside this actual child fixture. It binds
// the one logical Tree reservation to the real current private publication;
// actual root native ingress and external typed receipt/ACK come later.
pub(crate) struct WorkerPermit{
    hold:Arc<LeafHold>,standalone_mount:Option<Publication>,action:LeafAction,old:Pair,meta:LeafMeta,catalogue:Catalogue,old_read_bytes:usize,
    internal_scope:Scope,internal_publication:PublicationId,private_serial:u64,receipt:Option<Arc<LeafReceiptV2>>,
}
fn exact_action(a:&LeafAction,r:&wire::leaf_wire::ActionV2)->bool{
    use wire::leaf_wire::ActionKind;
    match a{
        LeafAction::ApplyFilter{column,criterion}=>r.kind==ActionKind::ApplyFilter&&r.column.as_ref()==Some(column)&&r.criterion.as_ref()==Some(criterion)&&r.target.is_none(),
        LeafAction::ClearFilter{column}=>r.kind==ActionKind::ClearFilter&&r.column.as_ref()==Some(column)&&r.criterion.is_none()&&r.target.is_none(),
        LeafAction::Select{target}=>r.kind==ActionKind::Select&&r.column.is_none()&&r.criterion.is_none()&&r.target.as_ref()==Some(target),
        LeafAction::ClearSelection=>r.kind==ActionKind::ClearSelection&&r.column.is_none()&&r.criterion.is_none()&&r.target.is_none(),
    }
}
impl WorkerPermit{
    // Exact shared receipt owns its immutable mount, or a standalone
    // private-test permit owns its mount. No fallback on mixed custody.
    fn mount(&self)->Result<&Publication,Code>{
        match (&self.receipt,&self.standalone_mount){
            (Some(r),None)if exact_action(&self.action,&r.action)=>Ok(&r.mount),
            (None,Some(m))=>Ok(m),
            _=>Err(STALE),
        }
    }
    pub(crate) fn private_scope(&self)->&Scope{&self.internal_scope}
    pub(crate) fn private_publication(&self)->&PublicationId{&self.internal_publication}
    pub(crate) fn expected(&self)->PairStamp{self.hold.expected}
    pub(crate) fn check_private(&self,book:&Book,raw:&RawBook,node:&UiNode,document:u64)->Result<(),Code>{
        if document!=self.internal_scope.document_generation||book.serial!=self.private_serial{return Err(STALE)}
        let p=actual_private(book,raw,node,&self.internal_scope,&self.internal_publication,PublicationPhase::Adopted)?;
        if p.stamp()!=self.hold.expected||!Arc::ptr_eq(&p.spec,&self.old.spec)||!p.same_content(&self.old)?{return Err(STALE)}
        headroom(book,p,&self.meta,&self.action)
    }
}
struct PostRead{header:Header,snapshot:Snapshot,relations:Vec<h::detail::Relation>,meta:LeafMeta}
struct StagedLeaf{
    id:PublicationId,pair:Pair,next_meta:LeafMeta,next_cat:Catalogue,next_read:Vec<u8>,
    old_pair:Pair,old_meta:LeafMeta,old_cat:Catalogue,next_stable_bytes:usize,next_capture:Option<ProviderWitness>,
    // Both role buffers preprepared before actual stage; exact capacity
    // plus worst one bounded transient was included in reservation.
    adopted_read:Vec<u8>,
}
struct HeldPrivate{
    child:PrivateChild,meta:LeafMeta,catalogue:Catalogue,read_bytes:usize,
    active:Option<WorkerPermit>,staged:Option<StagedLeaf>,adopted_pending:bool,
    negative:bool,unknown:bool,
}
impl HeldPrivate{
    // Held test-only initial v2 interactive private node. Same real v1
    // construction APIs and atomic install, not a second external Book.
    fn prepare(token:Token,header:Header,snapshot:Snapshot,lease:NativeLease,document:u64,generation:u64,source:u64,name:String,private_seed:u64)
        ->Result<PrivateChild,(Code,Option<PrivateChild>)>{
        let base=(||{
            let mut node:UiNode=serde_json::from_value(serde_json::json!({"kind":"table","name":name,"w":300,"h":184,"data_nav":{"empty_view":true}})).map_err(|_|INVALID_SCHEMA)?;
            node.prepare(&mut Default::default())?;
            let initial=owner::Snapshot{columns:vec![],rows:vec![],selection:Selection::Clear,sort:None}.install(&mut node,generation)?;
            let next=Version{generation:initial.generation,revision:initial.revision.checked_add(1).ok_or(RANGE)?};
            let mut raw=RawBook::default();let page=Page::new(std::iter::empty::<&str>(),std::iter::empty::<&str>())?;
            let v=raw.install_with_lease(&node.name,next,source,page,Capabilities::default(),None,Some(lease))?;
            let spec=Arc::make_mut(&mut node.data_nav.as_mut().ok_or(INVALID_SCHEMA)?.0);
            spec.owner_version=Some(v.stamp.version());spec.owner_cell=Some(Arc::new(v.clone()));
            let body=BodyStamp::from(v.stamp);let mut headers=Book::default();headers.serial=private_seed;
            let scope=headers.attach(Instance{root:node.name.clone(),path:vec![]},body,lease,document,false)?;
            Ok((node,raw,headers,scope,body))
        })();
        let(node,raw,headers,internal_scope,body)=base.map_err(|code|(code,None))?;
        let mut c=PrivateChild{token,external:None,node,raw,headers,internal_scope,internal_publication:None,poisoned:false};
        let patch=Patch::ReplaceData{expected:body.version,source_epoch:body.source_epoch,snapshot,caps:Some(Capabilities::default())};
        let req=PairRequest::Install{scope:c.internal_scope.clone(),expected:body,header,body:patch};
        match crate::owner_header_worker::commit(&mut c.raw,&mut c.headers,&mut c.node,document,req){
            Ok(_)=>{
                let Some(id)=c.headers.entry(&c.internal_scope).ok().and_then(|e|e.publication.as_ref().map(|p|p.identity.clone()))else{
                    c.poisoned=true;return Err((HOST_ERROR,Some(c)))
                };
                c.internal_publication=Some(id);
                if let Err(code)=Self::checked_child(&c,PublicationPhase::PendingAdoption){
                    c.poisoned=true;return Err((code,Some(c)))
                }
                Ok(c)
            },
            Err(code)=>{
                if c.headers.abort_attach(&c.internal_scope).is_ok(){c.raw.retire_all();Err((code,None))}
                else{c.poisoned=true;Err((code,Some(c)))}
            },
        }
    }
    fn checked_child(c:&PrivateChild,phase:PublicationPhase)->Result<&Pair,Code>{
        if c.poisoned{return Err(BUSY)}
        actual_private(&c.headers,&c.raw,&c.node,&c.internal_scope,c.internal_publication.as_ref().ok_or(STALE)?,phase)
    }
    // Initial lazy-read test fixture: actual private pending/adopted Book
    // and exact logical external publication. Not public version2 Enable.
    #[cfg(test)]
    fn attach_for_test(t:&mut Tree<'_>,k:&Token,c:PrivateChild,meta:LeafMeta,relations:Vec<h::detail::Relation>)
        ->Result<Self,(Code,PrivateChild)>{
        let mut c=c;
        let prep=(||{
            let p=Self::checked_child(&c,PublicationPhase::PendingAdoption)?;
            meta.validate(p)?;let cat=actual_catalogue(p,relations)?;
            let(id,_)=t.plan_stage(k,p.stamp(),&cat,1)?;
            let b=projected(&id,p,&cat,&meta,"load_staged")?;
            let(exact,_)=t.plan_stage(k,p.stamp(),&cat,b.len())?;
            if exact!=id{return Err(STALE)}Ok((id,cat,b.len()))
        })();
        let(id,cat,n)=match prep{Ok(x)=>x,Err(code)=>return Err((code,c))};
        let actual=match t.stage(k,id.pair,cat.clone(),n){Ok(x)if x==id=>x,_=>return Err((HOST_ERROR,c))};
        c.external=Some(actual);
        let adopt=c.headers.adopt_at(c.internal_publication.as_ref().expect("checked initial identity"));
        if let Err(code)=adopt{return Err((code,c))}
        if Self::checked_child(&c,PublicationPhase::Adopted).is_err()||t.adopt(&id).is_err(){c.poisoned=true;return Err((HOST_ERROR,c))}
        let Some(terminal)=t.terminal.clone()else{c.poisoned=true;return Err((HOST_ERROR,c))};
        if t.ack(&terminal).is_err(){c.poisoned=true;return Err((HOST_ERROR,c))}
        Ok(Self{child:c,meta,catalogue:cat,read_bytes:n,active:None,staged:None,adopted_pending:false,negative:false,unknown:false})
    }
    fn mount(&self)->&Publication{self.child.external.as_ref().expect("held initial actual publication")}
    #[cfg(test)]
    fn reserve(&mut self,t:&mut Tree<'_>,a:LeafAction)->Result<Option<u64>,Code>{
        self.reserve_with_receipt(t,a,None)
    }
    fn reserve_with_receipt(&mut self,t:&mut Tree<'_>,a:LeafAction,receipt:Option<Arc<LeafReceiptV2>>)->Result<Option<u64>,Code>{
        if self.active.is_some()||self.staged.is_some()||self.unknown||self.negative||self.adopted_pending{return Err(BUSY)}
        let m=self.child.external.as_ref().ok_or(STALE)?;let p=Self::checked_child(&self.child,PublicationPhase::Adopted)?;
        let branch=t.branch(&m.scope)?;
        if branch.publication!=*m||branch.pair!=p.stamp()||branch.catalogue!=self.catalogue||
            super::super::charged(self.read_bytes,&self.catalogue)?!=branch.charge{return Err(STALE)}
        if !admits(&self.meta,p,&a)?{return Ok(None)}
        headroom(&self.child.headers,p,&self.meta,&a)?;
        let standalone_mount=if let Some(r)=receipt.as_ref(){
            if &r.mount!=m||r.branch!=m.scope||r.expected!=p.stamp()||r.serial!=t.next()?||r.root!=t.root||Some(r.registry)!=t.registry||!exact_action(&a,&r.action){return Err(STALE)}
            None
        }else{Some(m.clone())};
        let old=p.clone();let meta=self.meta.clone();let catalogue=self.catalogue.clone();
        let internal_scope=self.child.internal_scope.clone();
        let internal_publication=self.child.internal_publication.as_ref().ok_or(STALE)?.clone();
        let private_serial=self.child.headers.serial;
        // All above before logical hold/serial; no source effect. Existing
        // root Tree separately reserves full replacement+all collapse serials.
        let hold=t.reserve_leaf(&m.scope,p.stamp(),CEILING)?;
        let serial=hold.serial;
        self.active=Some(WorkerPermit{hold,standalone_mount,action:a,old,meta,catalogue,old_read_bytes:self.read_bytes,internal_scope,internal_publication,private_serial,receipt});Ok(Some(serial))
    }
    fn exact(&mut self,t:&Tree<'_>,serial:u64)->Result<&WorkerPermit,Code>{
        let x=self.active.as_ref().filter(|p|p.hold.serial==serial).ok_or(STALE)?;
        let mount=match x.mount(){Ok(m)=>m,Err(_)=>{self.unknown=true;return Err(BUSY)}};
        if t.leaf_hold.as_ref().is_none_or(|h|!Arc::ptr_eq(h,&x.hold)||h.as_ref()!=x.hold.as_ref())||t.clock.serial!=x.hold.serial||self.child.external.as_ref()!=Some(mount)||
            self.catalogue!=x.catalogue||self.meta!=x.meta||self.read_bytes!=x.old_read_bytes||
            t.branch(&x.hold.scope).map_or(true,|m|&m.publication!=mount||m.pair!=x.hold.expected||m.catalogue!=x.catalogue||
                super::super::charged(x.old_read_bytes,&x.catalogue)!=Ok(m.charge)){
            self.unknown=true;return Err(BUSY)
        }
        Ok(x)
    }
    #[cfg(test)]
    fn record_committed(&mut self,t:&Tree<'_>,serial:u64,post:PostRead)->Result<(),Code>{self.record_committed_with_capture(t,serial,post,None)}
    fn record_committed_with_capture(&mut self,t:&Tree<'_>,serial:u64,post:PostRead,next_capture:Option<ProviderWitness>)->Result<(),Code>{
        self.exact(t,serial)?;
        if self.unknown||self.negative||self.staged.is_some()||self.adopted_pending{return Err(BUSY)}
        let permit=self.active.as_ref().expect("checked held actor permit");
        let m=permit.mount()?;
        let child=&mut self.child;
        let doc=child.internal_scope.document_generation;
        // Synthetic committed provider result, no actual owner ingress here.
        // All metadata and actual prepared/readback bytes formed before commit.
        let PostRead{header,snapshot,relations,meta}=post;
        let result=pair_worker::refresh_atomic(&mut child.raw,&mut child.headers,&mut child.node,doc,permit,header,snapshot,
            &mut child.internal_publication,&mut self.staged,|candidate,id|{
                let cat=actual_catalogue(candidate,relations)?;
                action_only(&permit.old,&permit.meta,&permit.catalogue,candidate,&meta,&cat,&permit.action)?;
                let bytes=projected_role(m,candidate,&cat,&meta,"staged",permit.receipt.as_deref())?;
                let adopted=projected_role(m,candidate,&cat,&meta,"adopted_await_ack",permit.receipt.as_deref())?;
                let charge=buffers_charge(&bytes,&adopted,READ_CAP,&cat)?;
                if charge>permit.hold.replacement_ceiling{return Err(RANGE)}
                t.reserve_charge(charge)?;
                let stable=match next_capture{Some(w)=>projected_live(m,candidate,&cat,&meta,"stable",w)?,None=>projected(m,candidate,&cat,&meta,"stable")?};
                t.reserve_charge(buffers_charge(&bytes,&adopted,stable.capacity(),&cat)?)?;
                let next_stable_bytes=stable.len();drop(stable);
                Ok(StagedLeaf{id:id.clone(),pair:candidate.clone(),next_meta:meta,next_cat:cat,next_read:bytes,
                    old_pair:permit.old.clone(),old_meta:permit.meta.clone(),old_cat:permit.catalogue.clone(),next_stable_bytes,next_capture,adopted_read:adopted})
            });
        if result.is_err(){self.unknown=true}
        result
    }
    fn record_no_effect(&mut self,t:&Tree<'_>,serial:u64,post:PostRead)->Result<(),Code>{
        self.exact(t,serial)?;
        if self.unknown||self.negative||self.staged.is_some()||self.adopted_pending{return Err(BUSY)}
        let result=self.same_current_post(serial,post);
        match result{Ok(())=>{self.negative=true;Ok(())},Err(code)=>{self.unknown=true;Err(code)}}
    }
    fn same_current_post(&self,serial:u64,post:PostRead)->Result<(),Code>{
        let permit=self.active.as_ref().filter(|x|x.hold.serial==serial).ok_or(STALE)?;
        let actual=pair_worker::same_current(&self.child.raw,&self.child.headers,&self.child.node,
                self.child.internal_scope.document_generation,permit,post.header,post.snapshot)?;
            let cat=actual_catalogue(&actual,post.relations)?;
            post.meta.validate(&actual)?;
            if actual.stamp()!=permit.old.stamp()||!actual.same_content(&permit.old)?||post.meta!=permit.meta||cat!=permit.catalogue{return Err(STALE)}
            permit.check_private(&self.child.headers,&self.child.raw,&self.child.node,self.child.internal_scope.document_generation)?;
        Ok(())
    }
    fn staged_read(&mut self,t:&Tree<'_>,serial:u64)->Result<Vec<u8>,Code>{
        self.exact(t,serial)?;if self.unknown||self.adopted_pending{return Err(BUSY)}
        let result=(||{
            let s=self.staged.as_ref().ok_or(STALE)?;let p=Self::checked_child(&self.child,PublicationPhase::PendingAdoption)?;
            if self.child.internal_publication.as_ref()!=Some(&s.id)||!Arc::ptr_eq(&p.spec,&s.pair.spec)||!p.same_content(&s.pair)?{return Err(STALE)}
            let b=projected_role(self.mount(),p,&s.next_cat,&s.next_meta,"staged",self.active.as_ref().and_then(|x|x.receipt.as_deref()))?;
            t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,b.capacity(),&s.next_cat)?)?;
            if b!=s.next_read{return Err(STALE)}Ok(b)
        })();
        if result.is_err()&&self.staged.is_some(){self.unknown=true}
        result
    }
    fn adopt(&mut self,t:&Tree<'_>,serial:u64,exact_pair:PairStamp)->Result<(),Code>{
        self.exact(t,serial)?;if self.unknown||self.adopted_pending||self.negative{return Err(BUSY)}
        let s=self.staged.as_ref().ok_or(STALE)?;
        if s.pair.stamp()!=exact_pair{return Err(STALE)}
        let check=(||{
            let p=Self::checked_child(&self.child,PublicationPhase::PendingAdoption)?;
            if self.child.internal_publication.as_ref()!=Some(&s.id)||!Arc::ptr_eq(&p.spec,&s.pair.spec)||!p.same_content(&s.pair)?{return Err(STALE)}
            {
                let b=projected_role(self.mount(),p,&s.next_cat,&s.next_meta,"staged",self.active.as_ref().and_then(|x|x.receipt.as_deref()))?;
                t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,b.capacity(),&s.next_cat)?)?;
                if b!=s.next_read{return Err(STALE)}
            }
            {
                let b=projected_role(self.mount(),p,&s.next_cat,&s.next_meta,"adopted_await_ack",self.active.as_ref().and_then(|x|x.receipt.as_deref()))?;
                t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,b.capacity(),&s.next_cat)?)?;
                if b!=s.adopted_read{return Err(STALE)}
            }
            Ok(())
        })();
        if let Err(code)=check{self.unknown=true;return Err(code)}
        let prepared_slot=self.staged.as_ref().expect("checked actual pending slot");
        // Both output buffers already prepared and bounded. No allocation
        // or fallible metadata install after actual Adopt.
        match self.child.headers.adopt_at(&prepared_slot.id){
            Ok(())=>{self.adopted_pending=true;Ok(())},
            Err(code)=>{self.unknown=true;Err(code)},
        }
    }
    fn adopted_read(&mut self,t:&Tree<'_>,serial:u64)->Result<Vec<u8>,Code>{
        self.exact(t,serial)?;if self.unknown||!self.adopted_pending{return Err(BUSY)}
        let result=(||{
            let s=self.staged.as_ref().ok_or(STALE)?;let p=Self::checked_child(&self.child,PublicationPhase::Adopted)?;
            if self.child.internal_publication.as_ref()!=Some(&s.id)||!Arc::ptr_eq(&p.spec,&s.pair.spec)||!p.same_content(&s.pair)?{return Err(STALE)}
            let b=projected_role(self.mount(),p,&s.next_cat,&s.next_meta,"adopted_await_ack",self.active.as_ref().and_then(|x|x.receipt.as_deref()))?;
            t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,b.capacity(),&s.next_cat)?)?;
            if s.adopted_read!=b{return Err(STALE)}Ok(b)
        })();
        if result.is_err(){self.unknown=true}
        result
    }
    // Held root core only. All actual current proofs and replacement storage
    // are prepared before the Tree mutation; subsequent moves are infallible.
    // Only the actual host's proven pre-arm no-fire boundary may use this
    // cleanup. No provider call, synthetic terminal or external ACK exists.
    fn root_abort_unfired(&mut self,t:&mut Tree<'_>,serial:u64)->Result<(),Code>{
        self.exact(t,serial)?;
        if self.unknown||self.negative||self.staged.is_some()||self.adopted_pending{return Err(BUSY)}
        let result=(||{
            let x=self.active.as_ref().ok_or(STALE)?;
            x.check_private(&self.child.headers,&self.child.raw,&self.child.node,self.child.internal_scope.document_generation)?;
            let hold=x.hold.clone();
            t.settle_leaf(&hold,super::super::LeafSettlement::NoEffect)?;
            self.active=None;Ok(())
        })();
        if result.is_err(){self.unknown=true}
        result
    }
    fn root_ack(&mut self,t:&mut Tree<'_>,serial:u64,positive:bool)->Result<(),Code>{
        self.exact(t,serial)?;
        if self.unknown{return Err(BUSY)}
        let result=(||{
            let hold=self.active.as_ref().ok_or(STALE)?.hold.clone();
            if positive{
                if self.negative||!self.adopted_pending{return Err(STALE)}
                let s=self.staged.as_ref().ok_or(STALE)?;
                let p=Self::checked_child(&self.child,PublicationPhase::Adopted)?;
                if self.child.internal_publication.as_ref()!=Some(&s.id)||!Arc::ptr_eq(&p.spec,&s.pair.spec)||!p.same_content(&s.pair)?{return Err(STALE)}
                {
                    let b=projected_role(self.mount(),p,&s.next_cat,&s.next_meta,"adopted_await_ack",self.active.as_ref().and_then(|x|x.receipt.as_deref()))?;
                    t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,b.capacity(),&s.next_cat)?)?;
                    if b!=s.adopted_read{return Err(STALE)}
                }
                let stable=match s.next_capture{Some(w)=>projected_live(self.mount(),p,&s.next_cat,&s.next_meta,"stable",w)?,None=>projected(self.mount(),p,&s.next_cat,&s.next_meta,"stable")?};
                t.reserve_charge(buffers_charge(&s.next_read,&s.adopted_read,stable.capacity(),&s.next_cat)?)?;
                if stable.len()!=s.next_stable_bytes{return Err(STALE)}
                let pair=p.stamp();let n=stable.len();
                let cat=s.next_cat.clone();let local_cat=s.next_cat.clone();let local_meta=s.next_meta.clone();
                drop(stable);
                t.settle_leaf(&hold,super::super::LeafSettlement::Adopted{pair,catalogue:cat,prepared_read_bytes:n})?;
                self.catalogue=local_cat;self.meta=local_meta;self.read_bytes=n;
            }else{
                if !self.negative||self.staged.is_some()||self.adopted_pending{return Err(STALE)}
                self.active.as_ref().ok_or(STALE)?.check_private(&self.child.headers,&self.child.raw,&self.child.node,self.child.internal_scope.document_generation)?;
                t.settle_leaf(&hold,super::super::LeafSettlement::NoEffect)?;
            }
            self.active=None;self.staged=None;self.adopted_pending=false;self.negative=false;
            Ok(())
        })();
        if result.is_err(){self.unknown=true}result
    }

}
#[cfg(test)]
mod tests{
    use super::*;
    use h::{HeaderStamp,HeaderColumn,FilterProfile,FilterProjection,FilterCriterion,FilterPolicy,FilterValueKind,FilterScalar,FilterEntry,FilterEmpty};
    use serde_json::{Value,json};
    pub(super) fn root()->Scope{Scope{instance:Instance{root:"grid".into(),path:vec![]},lease:10,owner_incarnation:10,attachment:2,document_generation:3}}
    fn stamp(source:u64)->HeaderStamp{HeaderStamp{source,columns:1,filters:1,order:1,choices:1}}
    pub(super) fn root_pair()->PairStamp{PairStamp{header:stamp(10),body:BodyStamp{version:Version{generation:10,revision:1},data_epoch:1,source_epoch:10}}}
    pub(super) fn rel(row:&str)->h::detail::Relation{h::detail::Relation{occurrence:row.into(),slot:"detail".into(),revision:1}}
    pub(super) fn root_clock()->RootLifetime{RootLifetime::new(root(),root_pair(),10,10).unwrap()}
    pub(super) fn root_tree(c:&mut RootLifetime)->Tree<'_>{let mut t=Tree::new(c).unwrap();t.enable(Catalogue::new(&["a".into(),"b".into(),"c".into()],vec![rel("a"),rel("b"),rel("c")]).unwrap()).unwrap();t}
    pub(super) fn lease()->NativeLease{NativeLease{session:1,attachment:2,scope_epoch:1,geometry_epoch:1,focus_epoch:1,thread:std::thread::current().id(),interactive:true}}
    fn criterion(s:&str)->FilterCriterion{FilterCriterion{column:"child".into(),operator:FilterOperator::Equal,values:vec![FilterScalar::Text{value:s.into()}],selection:None,paged_selection:None}}
    pub(super) fn hdr(source:u64,n:usize,filter:Option<&str>)->Header{
        let committed=filter.map_or(FilterCommitted::Absent,|s|FilterCommitted::Exact{criterion:criterion(s)});
        Header{stamp:stamp(source),columns:vec![HeaderColumn{key:"child".into(),caption:"Child".into(),visible:true,mandatory:false,eligible:false,visibility:false,movable:false,sort:false,
            filter_active:filter.is_some(),filter_summary:filter.unwrap_or("").into(),width_dip:120.,resize:None,
            inline_filter:Some(FilterProjection{clear_allowed:true,committed,policy:Some(FilterPolicy{editor:FilterEditor::Text,operators:vec![FilterOperator::Equal,FilterOperator::NotEqual],
                value_kinds:vec![FilterValueKind::Null,FilterValueKind::Text],entry_mode:FilterEntry::OwnerDelayed,delay_ms:200,empty_policy:FilterEmpty::Literal}),
                date_picker:None,distinct_values:None,paged_values:None})}],
            visible_order:vec!["child".into()],sort:vec![],presets:vec![],source_total:n as u64,allow_zero_visible:true,allow_multi_sort:false,owner_summary:String::new(),inline_filter_profile:Some(FilterProfile::B1)}
    }
    pub(super) fn target(row:&str)->BodyTarget{BodyTarget::Cell{row:row.into(),column:"child".into()}}
    pub(super) fn meta(selected:Option<BodyTarget>)->LeafMeta{LeafMeta{kind:"interactive",selection_mode:SelectionMode::Cell,clear_selection:true,selection:SelectionMeta{epoch:1,target:selected}}}
    pub(super) fn snapshot(rows:&[&str],presentation:Option<Value>)->Snapshot{
        let mut v=json!({"columns":[{"key":"child","label":"Child","width":120.0,"editable":false}],
            "rows":rows.iter().map(|r|json!({"key":r,"cells":[r]})).collect::<Vec<_>>(),"sort":null,"active":null});
        if let Some(p)=presentation{v["presentation"]=p}serde_json::from_value(v).unwrap()
    }
    fn styled(height:f32,color:&str)->Value{
        let svg=format!("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><rect x='1' y='1' width='22' height='22' fill='{color}'/></svg>");
        json!({"assets":[{"key":"mark","icon":{"kind":"svg","svg":svg}}],"row_heights":[{"row":"same","height_dip":height}],
            "cells":[{"row":"same","column":"child","mode":"icon_text","icon":"mark","icon_action":false}]})
    }
    fn plain_extent()->Value{json!({"assets":[],"row_heights":[],"cells":[]})}
    pub(super) fn relations(rows:&[&str])->Vec<h::detail::Relation>{rows.iter().map(|r|rel(r)).collect()}
    fn child(t:&mut Tree<'_>,row:&str,source:u64,rows:&[&str],present:Option<Value>,selected:Option<BodyTarget>,filter:Option<&str>,seed:u64)->HeldPrivate{
        let k=t.load(Parent::Root(root()),root_pair(),row,"detail").unwrap();t.delivery(&k,super::super::super::Delivery::Delivered).unwrap();
        t.begin_read(&k).unwrap();t.end_read(&k).unwrap();
        let c=match HeldPrivate::prepare(k.clone(),hdr(source,rows.len(),filter),snapshot(rows,present),lease(),3,source,source,format!("held_private_{source}"),seed){
            Ok(x)=>x,Err((code,orphan))=>panic!("actual held initial prepare {code}, retained={}",orphan.is_some()),
        };
        match HeldPrivate::attach_for_test(t,&k,c,meta(selected),relations(rows)){
            Ok(x)=>x,Err((code,retained))=>panic!("actual held initial adoption {code}, retained={}",retained.node.name),
        }
    }
    fn current(c:&HeldPrivate)->Pair{HeldPrivate::checked_child(&c.child,PublicationPhase::Adopted).unwrap().clone()}
    pub(super) fn select(row:&str)->LeafAction{LeafAction::Select{target:target(row)}}
    pub(super) fn filter(s:&str)->LeafAction{LeafAction::ApplyFilter{column:"child".into(),criterion:criterion(s)}}
    pub(super) fn post_select(old:&Pair,rows:&[&str],present:Option<Value>,old_meta:&LeafMeta,target:Option<BodyTarget>)->PostRead{
        let mut m=old_meta.clone();if m.selection.target!=target{m.selection.target=target;m.selection.epoch+=1}
        PostRead{header:old.header.clone(),snapshot:snapshot(rows,present),relations:relations(rows),meta:m}
    }
    pub(super) fn post_filter(old:&Pair,rows:&[&str],present:Option<Value>,old_meta:&LeafMeta,value:Option<&str>,target:Option<BodyTarget>)->PostRead{
        let mut h=old.header.clone();h.stamp.filters+=1;h.source_total=rows.len()as u64;
        let c=&mut h.columns[0];c.filter_active=value.is_some();c.filter_summary=value.unwrap_or("").into();
        c.inline_filter.as_mut().unwrap().committed=value.map_or(FilterCommitted::Absent,|s|FilterCommitted::Exact{criterion:criterion(s)});
        let mut m=old_meta.clone();if m.selection.target!=target{m.selection.target=target;m.selection.epoch+=1}
        PostRead{header:h,snapshot:snapshot(rows,present),relations:relations(rows),meta:m}
    }
    #[test]
    fn c2_leaf_private_actual_selection_pair_stage_adopt_and_held_previous(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same","other"],None,None,None,0);
        let b=child(&mut t,"b",12,&["same","other"],None,None,None,0);
        let old=current(&a);let sib=current(&b);let old_mount=a.mount().clone();let old_id=a.child.internal_publication.clone().unwrap();
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        assert!(t.leaf_hold.is_some());let old_private_serial=a.child.headers.serial;
        a.record_committed(&t,serial,post_select(&old,&["same","other"],None,&a.meta,Some(target("same")))).unwrap();
        let new=a.staged.as_ref().unwrap().pair.clone();
        assert!(new.body.successor(old.body)&&new.same_content(&old).unwrap());
        assert_eq!(a.child.headers.serial,old_private_serial+1);assert_ne!(a.child.internal_publication.as_ref(),Some(&old_id));
        let s=a.staged.as_ref().unwrap();assert!(Arc::ptr_eq(&s.old_pair.spec,&old.spec)&&s.old_meta==a.meta&&s.old_cat==a.catalogue);
        assert_eq!(s.next_meta.selection.target,Some(target("same")));assert_eq!(s.next_meta.selection.epoch,2);
        assert_eq!(t.branch(&old_mount.scope).unwrap().pair,old.stamp());assert_eq!(a.mount(),&old_mount);
        assert_eq!(a.staged_read(&t,serial).unwrap(),a.staged.as_ref().unwrap().next_read);
        assert_eq!(a.adopt(&t,serial,old.stamp()),Err(STALE));
        a.adopt(&t,serial,new.stamp()).unwrap();let adopted=a.adopted_read(&t,serial).unwrap();
        assert!(wire::leaf_wire::verify_private_read(&adopted,&old_mount,new.stamp(),"adopted_await_ack").is_ok());
        assert!(Arc::ptr_eq(&current(&a).spec,&new.spec)&&Arc::ptr_eq(&current(&b).spec,&sib.spec));
        assert!(t.leaf_hold.is_some()&&a.active.is_some()&&a.staged.is_some());assert_eq!(t.branch(&old_mount.scope).unwrap().pair,old.stamp());
        assert_eq!(a.adopt(&t,serial,new.stamp()),Err(BUSY));
    }
    #[test]
    fn c2_leaf_private_actual_mixed_disjoint_and_zero_clear_source_rows(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["old","same","gone"],Some(styled(36.25,"#11cc77")),Some(target("same")),Some("old"),0);
        let b=child(&mut t,"b",12,&["same","other"],None,None,None,0);let sibling=current(&b);let old=current(&a);let serial=a.reserve(&mut t,filter("new")).unwrap().unwrap();
        let next=post_filter(&old,&["new","same","more"],Some(styled(36.25,"#11cc77")),&a.meta,Some("new"),Some(target("same")));
        a.record_committed(&t,serial,next).unwrap();let s=a.staged.as_ref().unwrap();
        assert_eq!(s.next_meta.selection,a.meta.selection);assert_eq!(s.pair.spec.rows.iter().map(|r|r.key.as_str()).collect::<Vec<_>>(),vec!["new","same","more"]);
        let pair=s.pair.stamp();a.adopt(&t,serial,pair).unwrap();a.adopted_read(&t,serial).unwrap();
        assert!(Arc::ptr_eq(&current(&b).spec,&sibling.spec));
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["old","same"],None,Some(target("old")),Some("old"),0);let old=current(&a);
        let serial=a.reserve(&mut t,filter("new")).unwrap().unwrap();let post=post_filter(&old,&["new","more"],None,&a.meta,Some("new"),None);
        a.record_committed(&t,serial,post).unwrap();assert_eq!(a.staged.as_ref().unwrap().next_meta.selection,SelectionMeta{epoch:2,target:None});
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,Some(target("same")),None,0);let old=current(&a);
        let serial=a.reserve(&mut t,filter("absent")).unwrap().unwrap();let post=post_filter(&old,&[],None,&a.meta,Some("absent"),None);
        a.record_committed(&t,serial,post).unwrap();let x=a.staged.as_ref().unwrap();assert!(x.pair.spec.rows.is_empty());assert_eq!(x.pair.header.visible_order,old.header.visible_order);
        assert!(x.next_cat.relations.is_empty()&&x.next_meta.selection.target.is_none());
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&[],None,None,Some("absent"),0);let old=current(&a);
        let serial=a.reserve(&mut t,LeafAction::ClearFilter{column:"child".into()}).unwrap().unwrap();
        let post=post_filter(&old,&["same","other"],None,&a.meta,None,None);
        a.record_committed(&t,serial,post).unwrap();let x=a.staged.as_ref().unwrap();
        assert_eq!(x.pair.spec.rows.len(),2);assert_eq!(x.pair.header.visible_order,old.header.visible_order);assert_eq!(x.next_meta.selection,a.meta.selection);
    }
    #[test]
    fn c2_leaf_private_actual_survivor_presentation_asset_height_and_default(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same","old"],None,None,Some("x"),0);let old=current(&a);
        let serial=a.reserve(&mut t,filter("new")).unwrap().unwrap();let post=post_filter(&old,&["new","same"],Some(plain_extent()),&a.meta,Some("new"),None);
        a.record_committed(&t,serial,post).unwrap();let s=a.staged.as_ref().unwrap();
        assert_eq!(row_height(old.spec.owner_cell_presentation.as_deref(),0).unwrap().to_bits(),DEFAULT_ROW_HEIGHT.to_bits());
        assert_eq!(row_height(s.pair.spec.owner_cell_presentation.as_deref(),1).unwrap().to_bits(),DEFAULT_ROW_HEIGHT.to_bits());
        for presentation in [styled(38.25,"#11cc77"),styled(36.25,"#cc1177"),plain_extent()]{
            let mut c=root_clock();let mut t=root_tree(&mut c);
            let mut a=child(&mut t,"a",11,&["same","old"],Some(styled(36.25,"#11cc77")),None,Some("x"),0);
            let old=current(&a);let old_id=a.child.internal_publication.clone();let serial=a.reserve(&mut t,filter("new")).unwrap().unwrap();
            let post=post_filter(&old,&["new","same"],Some(presentation),&a.meta,Some("new"),None);
            assert!(a.record_committed(&t,serial,post).is_err());assert!(a.unknown&&a.staged.is_none()&&t.leaf_hold.is_some());
            assert_eq!(a.child.internal_publication,old_id);assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
        }
    }
    #[test]
    fn c2_leaf_private_actual_negative_same_current_no_mutation_and_unknown(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same","other"],Some(styled(36.25,"#11cc77")),None,None,0);
        let old=current(&a);let id=a.child.internal_publication.clone();let private_serial=a.child.headers.serial;let root_serial=t.clock.serial;
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let post=post_select(&old,&["same","other"],Some(styled(36.25,"#11cc77")),&a.meta,None);
        a.record_no_effect(&t,serial,post).unwrap();
        assert!(a.negative&&!a.unknown&&a.staged.is_none()&&t.leaf_hold.is_some());
        assert_eq!(a.child.internal_publication,id);assert_eq!(a.child.headers.serial,private_serial);
        assert_eq!(t.clock.serial,root_serial+1);assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
        let post=post_select(&old,&["same","other"],Some(styled(36.25,"#11cc77")),&a.meta,Some(target("same")));
        assert_eq!(a.record_committed(&t,serial,post),Err(BUSY));
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same","other"],None,None,None,0);
        let old=current(&a);let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let bad=post_select(&old,&["same","foreign"],None,&a.meta,None);
        assert!(a.record_no_effect(&t,serial,bad).is_err());assert!(a.unknown&&!a.negative&&t.leaf_hold.is_some()&&a.staged.is_none());
        assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
    }
    #[test]
    fn c2_leaf_private_actual_private_headroom_and_invalid_candidate_no_commit(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,u64::MAX-2);
        let old=current(&a);let id=a.child.internal_publication.clone().unwrap();assert_eq!(id.serial,u64::MAX);
        let root_serial=t.clock.serial;
        assert_eq!(a.reserve(&mut t,LeafAction::ClearSelection),Ok(None));assert_eq!(t.clock.serial,root_serial);
        assert_eq!(a.reserve(&mut t,select("same")),Err(RANGE));assert_eq!(t.clock.serial,root_serial);assert!(t.leaf_hold.is_none());
        // Actual private retirement itself allocates no serial; no fictitious
        // extra private publication headroom needed for this exact cleanup.
        a.child.headers.retire_at(&id.scope,old.stamp()).unwrap();a.child.headers.detach_retired(&id.scope).unwrap();
        a.child.raw.retire_all();assert!(!a.child.headers.has_mode());
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,u64::MAX-3);
        let old=current(&a);assert_eq!(a.child.headers.serial,u64::MAX-1);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let post=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        a.record_committed(&t,serial,post).unwrap();let p=a.staged.as_ref().unwrap().pair.stamp();
        assert_eq!(a.child.internal_publication.as_ref().unwrap().serial,u64::MAX);
        a.adopt(&t,serial,p).unwrap();a.adopted_read(&t,serial).unwrap();assert!(t.leaf_hold.is_some());
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let mut bad=post_select(&old,&["same"],None,&a.meta,Some(target("same")));bad.header.columns[0].width_dip=180.;
        let id=a.child.internal_publication.clone();let before=a.child.headers.serial;
        assert!(a.record_committed(&t,serial,bad).is_err());assert!(a.unknown&&a.staged.is_none()&&t.leaf_hold.is_some());
        assert_eq!(a.child.internal_publication,id);assert_eq!(a.child.headers.serial,before);
        assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
    }
    #[test]
    fn c2_leaf_private_actual_adopt_readback_drift_sticky_custody(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let post=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        a.record_committed(&t,serial,post).unwrap();let p=a.staged.as_ref().unwrap().pair.stamp();
        a.adopt(&t,serial,p).unwrap();
        // Held fault injection: same stamp but actual Nav allocation/body
        // drifts after actual private Book Adopt. No source replay or guess.
        let nav=&mut a.child.node.data_nav.as_mut().unwrap().0;
        Arc::make_mut(nav).rows[0].cells[0]="drift".into();
        assert!(a.adopted_read(&t,serial).is_err());assert!(a.unknown&&a.adopted_pending&&a.staged.is_some()&&t.leaf_hold.is_some());
        assert!(Arc::ptr_eq(&a.staged.as_ref().unwrap().old_pair.spec,&old.spec));
        assert_eq!(a.adopt(&t,serial,p),Err(BUSY));
    }
    // Actual RawBook scope drift, deliberately retaining a matching
    // canonical private Pair/Nav raw projection to isolate bound Book lease.
    fn drift_private_native_scope(a:&mut HeldPrivate){
        let mut l=a.child.raw.lease(&a.child.node.name).unwrap();l.scope_epoch+=1;
        let(view,changed)=a.child.raw.native_scope(&a.child.node.name,l).unwrap();assert!(changed);
        let e=a.child.headers.entry_mut(&a.child.internal_scope).unwrap();let actual=e.pair.as_mut().unwrap();
        Arc::make_mut(&mut actual.spec).owner_cell=Some(Arc::new(view));
        a.child.node.data_nav.as_mut().unwrap().0=actual.spec.clone();
    }
    #[test]
    fn c2_leaf_private_v2_actual_bound_native_lease_stale_before_mint_and_adopt(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);
        let serial=t.clock.serial;let id=a.child.internal_publication.clone();
        drift_private_native_scope(&mut a);
        assert_eq!(a.reserve(&mut t,select("same")),Err(STALE));assert_eq!(t.clock.serial,serial);
        assert_eq!(a.child.internal_publication,id);assert!(t.leaf_hold.is_none());
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();let post=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        a.record_committed(&t,serial,post).unwrap();let expected=a.staged.as_ref().unwrap().pair.stamp();
        drift_private_native_scope(&mut a);assert_eq!(a.adopt(&t,serial,expected),Err(STALE));
        assert!(a.unknown&&!a.adopted_pending&&a.staged.is_some()&&t.leaf_hold.is_some());
        assert_eq!(a.adopt(&t,serial,expected),Err(BUSY));
    }
    #[test]
    fn c2_leaf_private_v2_exact_held_tree_custody_mismatch_sticky_no_corrected_retry(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        let foreign=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        assert_eq!(a.record_committed(&t,serial+1,foreign),Err(STALE));assert!(!a.unknown);
        let logical=t.leaf_hold.take().unwrap();
        let actual=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        assert_eq!(a.record_committed(&t,serial,actual),Err(BUSY));assert!(a.unknown&&a.active.is_some()&&a.staged.is_none());
        // Test-only restored corrupted logical ledger cannot authorize replay.
        t.leaf_hold=Some(logical);
        let retry=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        assert_eq!(a.record_committed(&t,serial,retry),Err(BUSY));assert!(t.leaf_hold.is_some());
        assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
    }
    #[test]
    fn c2_leaf_private_v2_three_buffer_budget_before_effect_and_exact_actual_cap(){
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);
        let old=current(&a);
        // Logical retained passive sibling inventory fixture, not an
        // actual child data/memory/renderer acceptance. Worst three-buffer
        // reservation must be denied before private publication/source.
        let k=t.load(Parent::Root(root()),root_pair(),"b","detail").unwrap();t.delivery(&k,super::super::super::Delivery::Delivered).unwrap();
        t.begin_read(&k).unwrap();t.end_read(&k).unwrap();
        let p=PairStamp{header:stamp(12),body:BodyStamp{version:Version{generation:12,revision:1},data_epoch:1,source_epoch:12}};
        let q=t.stage(&k,p,Catalogue::new(&[],vec![]).unwrap(),7*1024*1024).unwrap();t.adopt(&q).unwrap();let term=t.terminal.clone().unwrap();t.ack(&term).unwrap();
        let serial=t.clock.serial;
        assert_eq!(a.reserve(&mut t,select("same")),Err(RANGE));assert_eq!(t.clock.serial,serial);assert!(t.leaf_hold.is_none());
        assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
        let mut c=root_clock();let mut t=root_tree(&mut c);
        let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
        let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
        assert_eq!(t.leaf_hold.as_ref().unwrap().replacement_ceiling,CEILING);
        let post=post_select(&old,&["same"],None,&a.meta,Some(target("same")));
        a.record_committed(&t,serial,post).unwrap();
        let s=a.staged.as_ref().unwrap();let charge=buffers_charge(&s.next_read,&s.adopted_read,READ_CAP,&s.next_cat).unwrap();
        assert_eq!(charge,s.next_read.capacity()+s.adopted_read.capacity()+READ_CAP+s.next_cat.charge+super::super::super::CONTROL_CHARGE);
        assert!(charge<=CEILING&&t.reserve_charge(charge).is_ok());
        assert_eq!(buffers_charge(&s.next_read,&s.adopted_read,READ_CAP+1,&s.next_cat),Err(RANGE));
        let expected=s.pair.stamp();a.adopt(&t,serial,expected).unwrap();
        assert_eq!(a.adopted_read(&t,serial).unwrap(),a.staged.as_ref().unwrap().adopted_read);
    }
    #[test]
    fn c2_leaf_private_v3_exact_old_local_meta_same_charge_catalogue_clock_drift_sticky(){
        for drift in 0..4{
            let mut c=root_clock();let mut t=root_tree(&mut c);
            let mut a=child(&mut t,"a",11,&["same"],None,None,None,0);let old=current(&a);
            let serial=a.reserve(&mut t,select("same")).unwrap().unwrap();
            let old_meta=a.meta.clone();let old_cat=a.catalogue.clone();let old_bytes=a.read_bytes;let old_clock=t.clock.serial;
            match drift{
                0=>{
                    let mut relations=old_cat.relations.clone();relations[0].revision+=1;
                    let other=actual_catalogue(&old,relations).unwrap();
                    assert_eq!(other.charge,old_cat.charge);assert_ne!(other,old_cat);a.catalogue=other;
                },
                1=>{a.meta.selection.target=Some(target("same"));a.meta.selection.epoch+=1;},
                2=>a.read_bytes+=1,
                _=>t.clock.serial+=1,
            }
            let post=post_select(&old,&["same"],None,&old_meta,Some(target("same")));
            assert_eq!(a.record_committed(&t,serial,post),Err(BUSY));assert!(a.unknown&&a.staged.is_none()&&a.active.is_some());
            // Test-only repair of the deliberately corrupted local mirror
            // must not reopen either mutation or adopted read authority.
            a.meta=old_meta.clone();a.catalogue=old_cat;a.read_bytes=old_bytes;t.clock.serial=old_clock;
            let retry=post_select(&old,&["same"],None,&old_meta,Some(target("same")));
            assert_eq!(a.record_committed(&t,serial,retry),Err(BUSY));assert!(t.leaf_hold.is_some());
            assert!(Arc::ptr_eq(&current(&a).spec,&old.spec));
        }
    }
}

#[path="owner_header_detail_tree_leaf_root_core.rs"]
pub(super) mod root_core;
pub(crate) use root_core::{HostLeafReceipt,HostLeafProof,NativeLeafUp,NativeLeafEdge};
#[cfg(test)]pub(crate) use root_core::{HostLeafIntent,HostLeafObservation,HostLeafReceiver,HostLeafScenario,run_actual_host_scenario};
