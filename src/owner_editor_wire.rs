// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! First-use owner-editor exchange: bounded exact owner cohort publication,
//! with actual embedded focus and native source receipt for editor action.
use crate::{Code,RuneHost,BAD_ARGUMENT,BUFFER_SHORT,INVALID_SCHEMA,OUT_OF_RANGE,HOST_ERROR};
use crate::owner_editor::{Group,Field,Selection};
use crate::owner_cell_wire::Object;
use crate::host::{RibbonSourceReceipt,RibbonSourceKind,RibbonSourceOp};
use serde::{Deserialize,Deserializer,Serialize,de::{SeqAccess,Visitor,Error}};
use std::{fmt,mem::{size_of,align_of}};

const MAX_BYTES:usize=1024*1024;
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SelectionWire{anchor:u32,focus:u32}
fn nullable_selection<'de,D:Deserializer<'de>>(d:D)->Result<Option<Selection>,D::Error>{
    Ok(Option::<Object<SelectionWire>>::deserialize(d)?.map(|Object(s)|Selection{anchor:s.anchor,focus:s.focus}))
}
fn nullable_string<'de,D:Deserializer<'de>>(d:D)->Result<Option<String>,D::Error>{Option::<String>::deserialize(d)}
fn present_epoch<'de,D:Deserializer<'de>>(d:D)->Result<Option<u64>,D::Error>{u64::deserialize(d).map(Some)}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct FieldWire{
    name:String,occurrence:u64,editable:bool,max_units:u32,
    draft:String,raw:String,committed:String,display:String,
    #[serde(deserialize_with="nullable_selection")]selection:Option<Selection>,
    #[serde(deserialize_with="nullable_string")]error:Option<String>,
}
impl From<FieldWire> for Field{
    fn from(f:FieldWire)->Self{Self{name:f.name,occurrence:f.occurrence,editable:f.editable,max_units:f.max_units,
        draft:f.draft,raw:f.raw,committed:f.committed,display:f.display,selection:f.selection,error:f.error}}
}
fn fields<'de,D:Deserializer<'de>>(d:D)->Result<Vec<Field>,D::Error>{
    struct Two;
    impl<'de> Visitor<'de> for Two{
        type Value=Vec<Field>;
        fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("one editable and one read-only dependent field")}
        fn visit_seq<A:SeqAccess<'de>>(self,mut a:A)->Result<Self::Value,A::Error>{
            let Object(first)=a.next_element::<Object<FieldWire>>()?.ok_or_else(||A::Error::custom("missing editable field"))?;
            let Object(second)=a.next_element::<Object<FieldWire>>()?.ok_or_else(||A::Error::custom("missing dependent field"))?;
            if a.next_element::<serde::de::IgnoredAny>()?.is_some(){return Err(A::Error::custom("extra field"));}
            if !first.editable||second.editable{return Err(A::Error::custom("field roles"));}
            Ok(vec![first.into(),second.into()])
        }
    }
    d.deserialize_seq(Two)
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GroupWire{
    generation:u64,revision:u64,dirty:bool,
    #[serde(deserialize_with="fields")]fields:Vec<Field>,
}
impl From<GroupWire> for Group{
    fn from(w:GroupWire)->Self{Self{generation:w.generation,revision:w.revision,dirty:w.dirty,fields:w.fields}}
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReceiptWire{receiver:u64,serial:u64,kind:String}
impl ReceiptWire{
    fn exact(self)->Result<RibbonSourceReceipt,Code>{
        if self.receiver==0||self.serial==0||self.kind!="editor_draft"{return Err(INVALID_SCHEMA);}
        Ok(RibbonSourceReceipt{receiver:self.receiver,serial:self.serial,kind:RibbonSourceKind::EditorDraft})
    }
}
#[derive(Deserialize)]
#[serde(tag="op",rename_all="snake_case",deny_unknown_fields)]
enum Request{
    Get{target:String,#[serde(default,deserialize_with="present_epoch")]expected_epoch:Option<u64>},
    InstallAt{target:String,expected_epoch:u64,group:Object<GroupWire>},
    Publish{receipt:Object<ReceiptWire>,group:Object<GroupWire>},
    ResolveNoPublication{receipt:Object<ReceiptWire>,outcome:String,
        #[serde(default,deserialize_with="present_group")]group:Option<GroupWire>},
}
fn present_group<'de,D:Deserializer<'de>>(d:D)->Result<Option<GroupWire>,D::Error>{
    Object::<GroupWire>::deserialize(d).map(|Object(g)|Some(g))
}
fn parse(bytes:&[u8])->Result<Request,Code>{
    if bytes.is_empty()||bytes.len()>MAX_BYTES{return Err(OUT_OF_RANGE);}
    let Object(r):Object<Request>=serde_json::from_slice(bytes).map_err(|_|INVALID_SCHEMA)?;
    match &r{
        Request::Get{target,expected_epoch} if !crate::owner_cell::valid_key(target)||*expected_epoch==Some(0)=>return Err(INVALID_SCHEMA),
        Request::InstallAt{target,expected_epoch,..} if !crate::owner_cell::valid_key(target)||*expected_epoch==0=>return Err(INVALID_SCHEMA),
        Request::ResolveNoPublication{outcome,group,..} if !(outcome=="known_no_effect"&&group.is_some()||outcome=="indeterminate"&&group.is_none())=>return Err(INVALID_SCHEMA),
        _=>{}
    }
    Ok(r)
}
pub(crate) fn first_group(target:&str,g:&Group)->bool{
    g.fields.len()==2&&g.fields[0].name==target&&g.fields[0].editable&&!g.fields[1].editable
}
/// Canonical owner model and optional separate actual focused Drawn observation.
/// Presented never grants source permission or implies model/source acceptance.
#[derive(Serialize)]
pub(crate) struct Snapshot{pub document_epoch:u64,pub retired:bool,pub group:Option<Group>,
    pub presented:Option<crate::owner_editor::Presented>}
fn dispatch(h:&RuneHost,r:Request)->Result<Option<Vec<u8>>,Code>{
    h.owner_editor_owner()?;
    match r{
        Request::Get{target,expected_epoch}=>{
            let mut snap=h.owner_editor_get(target.clone(),expected_epoch)?;
            #[cfg(any(windows,target_os="linux"))]
            if !snap.retired{
                if let Some(g)=&snap.group{
                    snap.presented=crate::gui::embedded::owner_editor_presented(h,&target,g);
                    if snap.presented.is_some(){
                        let again=h.owner_editor_get(target,Some(snap.document_epoch))?;
                        if again.retired!=snap.retired||again.group!=snap.group{return Err(crate::STALE);}
                    }
                }
            }
            let bytes=serde_json::to_vec(&snap).map_err(|_|HOST_ERROR)?;
            if bytes.len()>MAX_BYTES{return Err(OUT_OF_RANGE);}
            Ok(Some(bytes))
        }
        Request::InstallAt{target,expected_epoch,group:Object(g)}=>{
            let g:Group=g.into();h.owner_editor_install_at(target,expected_epoch,g)?;Ok(None)
        }
        Request::Publish{receipt:Object(r),group:Object(g)}=>{
            h.owner_editor_readback(r.exact()?,g.into())?;Ok(None)
        }
        Request::ResolveNoPublication{receipt:Object(r),outcome,group}=>{
            let exact=h.owner_editor_no_publication(r.exact()?,group.map(Into::into))?;
            if outcome=="known_no_effect"&&!exact{return Err(crate::STALE);}
            Ok(None)
        }
    }
}
type Range=(usize,usize);
fn range(p:usize,n:usize)->Result<Range,Code>{
    if p==0||n==0||n>isize::MAX as usize{return Err(BAD_ARGUMENT);}
    Ok((p,p.checked_add(n).ok_or(BAD_ARGUMENT)?))
}
fn overlap(a:Range,b:Range)->bool{a.0<b.1&&b.0<a.1}
fn all_disjoint(r:&[Range])->bool{
    r.iter().enumerate().all(|(i,a)|r[i+1..].iter().all(|b|!overlap(*a,*b)))
}
/// Exact public byte-length exchange implementation. Foreign caller contract:
/// live aligned host, readable request_len bytes, and separately writable
/// required/output storage where supplied. Mutations have no writable output.
/// A read returns byte count WITHOUT NUL; no output write until full fit.
pub(crate) unsafe fn exchange(host:*mut RuneHost,request:*const u8,request_len:u32,
    output:*mut u8,output_capacity:u32,required:*mut u32)->Code{
    crate::call(||{
        let len=request_len as usize;let cap=output_capacity as usize;
        if len==0||len>MAX_BYTES||cap>MAX_BYTES{return Err(OUT_OF_RANGE);}
        if host.is_null()||(host as usize)%align_of::<RuneHost>()!=0||
            output.is_null()!=(cap==0)||(!required.is_null()&&(required as usize)%align_of::<u32>()!=0){return Err(BAD_ARGUMENT);}
        let mut ranges=vec![range(host as usize,size_of::<RuneHost>())?,range(request as usize,len)?];
        if !required.is_null(){ranges.push(range(required as usize,size_of::<u32>())?);}
        if cap!=0{ranges.push(range(output as usize,cap)?);}
        if !all_disjoint(&ranges){return Err(BAD_ARGUMENT);}
        let r=parse(unsafe{std::slice::from_raw_parts(request,len)})?;
        let read=matches!(&r,Request::Get{..});
        if read!=!required.is_null()||!read&&cap!=0{return Err(BAD_ARGUMENT);}
        let h=unsafe{crate::host_ref(host)?};
        if read{unsafe{required.write(0)};}
        if let Some(data)=dispatch(h,r)?{
            unsafe{required.write(data.len() as u32);}
            if cap==0{return Ok(());}
            if cap<data.len(){return Err(BUFFER_SHORT);}
            unsafe{std::ptr::copy_nonoverlapping(data.as_ptr(),output,data.len());}
        }
        Ok(())
    })
}
/// Exact kind5 claim96 route. True Consume requires the actual current
/// embedded Session witness; the common actor settles all other operations.
pub(crate) fn claim_editor(h:&RuneHost,r:RibbonSourceReceipt,op:RibbonSourceOp,permission:bool)->Result<(),Code>{
    if r.kind!=RibbonSourceKind::EditorDraft||r.receiver==0||r.serial==0||
       permission&&op!=RibbonSourceOp::Consume{return Err(BAD_ARGUMENT);}
    if op==RibbonSourceOp::Consume&&permission{
        #[cfg(any(windows,target_os="linux"))]
        {crate::gui::embedded::owner_editor_consume(h,r)}
        #[cfg(not(any(windows,target_os="linux")))]
        {Err(crate::UNSUPPORTED)}
    }else{h.ribbon_source_claim_event(r,op,permission)}
}

/// Exact length-delimited UTF-8 owner editor exchange; Get outputs no NUL.
/// Other operations are status-only. No authority is granted by a caller-made token.
/// # Safety
/// Live host; readable request and optional distinct writable output/required
/// ranges valid for the call, no concurrent destruction or foreign unwind.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_owner_editor_v1(host:*mut RuneHost,request:*const u8,request_len:u32,output:*mut u8,capacity:u32,required:*mut u32)->Code{
    unsafe{exchange(host,request,request_len,output,capacity,required)}
}

#[cfg(test)]
mod tests{
    use super::*;
    use std::ffi::CStr;
    const TREE:&CStr=c"{\"kind\":\"form\",\"name\":\"Root\",\"w\":320,\"h\":180,\"children\":[{\"kind\":\"edit\",\"name\":\"Plain\",\"text\":\"seed\",\"max_length\":64,\"w\":150,\"h\":32},{\"kind\":\"edit\",\"name\":\"Derived\",\"text\":\"SEED\",\"max_length\":64,\"read_only\":true,\"w\":150,\"h\":32}]}";
    fn group()->Group{
        let make=|name:&str,value:&str,editable:bool|Field{name:name.into(),occurrence:0,editable,max_units:64,
            draft:value.into(),raw:value.into(),committed:value.into(),display:value.into(),
            selection:editable.then_some(Selection{anchor:0,focus:4}),error:None};
        Group{generation:0,revision:1,dirty:false,fields:vec![make("Plain","seed",true),make("Derived","SEED",false)]}
    }
    fn install(epoch:u64)->String{serde_json::json!({"op":"install_at","target":"Plain","expected_epoch":epoch,"group":group()}).to_string()}
    fn get(h:&RuneHost)->serde_json::Value{
        serde_json::from_slice(&dispatch(h,parse(br#"{"op":"get","target":"Plain"}"#).unwrap()).unwrap().unwrap()).unwrap()
    }
    #[test]fn canonical_model_get_install_cas_and_status_only_output(){
        let mut h=Box::new(RuneHost::start(None,std::ptr::null_mut()).unwrap());
        assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut*h,TREE.as_ptr())},crate::OK);
        let before=get(&h);assert!(before["group"].is_null());let epoch=before["document_epoch"].as_u64().unwrap();
        let text=install(epoch);let p=text.as_bytes();let mut sentinel=77u32;
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,p.as_ptr(),p.len() as u32,std::ptr::null_mut(),0,&mut sentinel)},BAD_ARGUMENT);
        assert_eq!(sentinel,77);assert_eq!(get(&h),before);
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,p.as_ptr(),p.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())},crate::OK);
        let after=get(&h);let g=&after["group"];assert_eq!(g["revision"],1);assert!(g["generation"].as_u64().unwrap()>0);
        assert_ne!(g["fields"][0]["occurrence"],g["fields"][1]["occurrence"]);
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,p.as_ptr(),p.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())},crate::BUSY);
        assert_eq!(get(&h),after);
        assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut*h,TREE.as_ptr())},crate::OK);
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,p.as_ptr(),p.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())},crate::STALE);
        assert!(get(&h)["group"].is_null());
    }
    #[test]fn named_exact_nested_records_duplicate_null_unknown_and_byte_pointer_gate(){
        let good=install(1);assert!(parse(good.as_bytes()).is_ok());
        for bad in [good.replace("\"dirty\":false","\"dirty\":false,\"dirty\":false"),
            good.replace("\"dirty\":false","\"dirty\":false,\"extra\":1"),
            good.replace(",\"selection\":null",""),good.replace("\"error\":null,",""),
            good.replace("\"revision\":1","\"revision\":1.0"),good.replace("\"group\":{","\"group\":[{"),
            r#"{"op":"get","target":"Plain","expected_epoch":null}"#.to_owned(),
            r#"{"op":"get","target":"Plain","target":"Other"}"#.to_owned()]{
            assert_ne!(bad,good);assert!(parse(bad.as_bytes()).is_err(),"{bad}");
        }
        let mut h=Box::new(RuneHost::start(None,std::ptr::null_mut()).unwrap());
        assert_eq!(unsafe{crate::rune_bridge_load_tree(&mut*h,TREE.as_ptr())},crate::OK);
        let mut b=[0u8;128];let req=br#"{"op":"get","target":"Plain"}"#;b[..req.len()].copy_from_slice(req);
        let ptr=b.as_mut_ptr();let mut required=99u32;
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,ptr,req.len() as u32,ptr,4,&mut required)},BAD_ARGUMENT);
        assert_eq!(required,99);assert_eq!(&b[..req.len()],req);
        let mut short=[0x55u8;2];
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,req.as_ptr(),req.len() as u32,short.as_mut_ptr(),2,&mut required)},BUFFER_SHORT);
        assert_eq!(short,[0x55;2]);let mut full=vec![0;required as usize];
        assert_eq!(unsafe{rune_bridge_owner_editor_v1(&mut*h,req.as_ptr(),req.len() as u32,full.as_mut_ptr(),full.len() as u32,&mut required)},crate::OK);
        assert_eq!(serde_json::from_slice::<serde_json::Value>(&full).unwrap(),get(&h));
    }
}
