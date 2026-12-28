// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Strict, bounded opt-in owner-cell wire. Legacy owner-row and editable tables
//! keep their original contract. Every incoming object is a named record.
use crate::{Code,RuneHost,BAD_ARGUMENT,BUFFER_SHORT,INVALID_SCHEMA,OUT_OF_RANGE,HOST_ERROR,BUSY};
use crate::data_nav::{Column,Row,Spec,owner::{self,Version,Sort}};
use crate::owner_cell::{Cell,Capabilities,Stamp,View,Reply,RuneTableCellClaimV1,RuneTableCellReplyV1};
use crate::owner_cell_presentation::{self as presentation, Input as PresentationInput, Presentation};
use serde::{Deserialize,Deserializer,Serialize,de::{MapAccess,Visitor,value::MapAccessDeserializer}};
use std::{ffi::c_char,fmt,marker::PhantomData,mem::{size_of,align_of}};

pub(crate) struct Object<T>(pub(crate) T);
impl<'de,T:Deserialize<'de>> Deserialize<'de> for Object<T>{
    fn deserialize<D:Deserializer<'de>>(d:D)->Result<Self,D::Error>{
        struct Named<T>(PhantomData<T>);
        impl<'de,T:Deserialize<'de>> Visitor<'de> for Named<T>{
            type Value=Object<T>;
            fn expecting(&self,f:&mut fmt::Formatter<'_>)->fmt::Result{f.write_str("a named owner cell record")}
            fn visit_map<A:MapAccess<'de>>(self,map:A)->Result<Self::Value,A::Error>{T::deserialize(MapAccessDeserializer::new(map)).map(Object)}
        }
        d.deserialize_map(Named(PhantomData))
    }
}
fn present_object<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<Option<T>,D::Error>{Object::<T>::deserialize(d).map(|o|Some(o.0))}
fn required_object<'de,D:Deserializer<'de>,T:Deserialize<'de>>(d:D)->Result<T,D::Error>{Object::<T>::deserialize(d).map(|o|o.0)}
fn present_u64<'de,D:Deserializer<'de>>(d:D)->Result<Option<u64>,D::Error>{u64::deserialize(d).map(Some)}
fn optional_cell<'de,D:Deserializer<'de>>(d:D)->Result<Option<Cell>,D::Error>{Option::<Object<Cell>>::deserialize(d).map(|o|o.map(|x|x.0))}
fn present_cell<'de,D:Deserializer<'de>>(d:D)->Result<Option<Option<Cell>>,D::Error>{optional_cell(d).map(Some)}

#[derive(Debug,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Snapshot {
    #[serde(deserialize_with="owner::decode_columns")]pub columns:Vec<Column>,
    #[serde(deserialize_with="owner::decode_rows")]pub rows:Vec<Row>,
    #[serde(deserialize_with="owner::decode_sort")]pub sort:Option<Sort>,
    #[serde(deserialize_with="optional_cell")]pub active:Option<Cell>,
    #[serde(default,deserialize_with="present_object")]pub presentation:Option<PresentationInput>,
}
#[derive(Debug)]
pub(crate) enum Patch {
    Enable{expected:Version,source_epoch:u64,caps:Capabilities,active:Option<Cell>,presentation:Option<PresentationInput>},
    ReplaceData{expected:Version,source_epoch:u64,snapshot:Snapshot,caps:Option<Capabilities>},
    Select{expected:Version,active:Option<Cell>},
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PatchWire {
    op:String,
    #[serde(deserialize_with="required_object")]expected:Version,
    #[serde(default,deserialize_with="present_u64")]source_epoch:Option<u64>,
    #[serde(default,deserialize_with="present_object")]capabilities:Option<Capabilities>,
    #[serde(default,deserialize_with="present_cell")]active:Option<Option<Cell>>,
    #[serde(default,deserialize_with="present_object")]snapshot:Option<Snapshot>,
    #[serde(default,deserialize_with="present_object")]presentation:Option<PresentationInput>,
}
fn schema_error(e:serde_json::Error)->Code{
    if e.is_data()&&(e.to_string().starts_with(owner::OWNER_SEQUENCE_LIMIT)||e.to_string().starts_with(presentation::SEQUENCE_LIMIT)){OUT_OF_RANGE}else{INVALID_SCHEMA}
}
fn version_ok(v:Version)->bool{v.generation!=0&&v.revision!=0}
fn cell_ok(c:&Option<Cell>)->bool{c.as_ref().is_none_or(Cell::valid)}
pub(crate) fn parse_patch(text:&str)->Result<Patch,Code>{
    let Object(w):Object<PatchWire>=serde_json::from_str(text).map_err(schema_error)?;
    validate_patch(w)
}
pub(crate) fn decode_nested_patch<'de,D:Deserializer<'de>>(d:D)->Result<Patch,D::Error>{
    let Object(w)=Object::<PatchWire>::deserialize(d)?;
    validate_patch(w).map_err(|_|serde::de::Error::custom("invalid owner cell patch"))
}
fn validate_patch(w:PatchWire)->Result<Patch,Code>{
    if !version_ok(w.expected){return Err(INVALID_SCHEMA)}
    match(w.op.as_str(),w.source_epoch,w.capabilities,w.active,w.snapshot,w.presentation){
        ("enable",Some(source_epoch),Some(caps),Some(active),None,presentation) if source_epoch!=0&&cell_ok(&active)&&(!caps.double||caps.press)=>Ok(Patch::Enable{expected:w.expected,source_epoch,caps,active,presentation}),
        ("replace_data",Some(source_epoch),caps,None,Some(snapshot),None) if source_epoch!=0&&cell_ok(&snapshot.active)&&snapshot.columns.iter().all(|c|!c.editable)&&caps.is_none_or(|c|!c.double||c.press)=>Ok(Patch::ReplaceData{expected:w.expected,source_epoch,snapshot,caps}),
        ("select",None,None,Some(active),None,None) if cell_ok(&active)=>Ok(Patch::Select{expected:w.expected,active}),
        _=>Err(INVALID_SCHEMA)
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReplyWire {
    op:String,
    #[serde(default,deserialize_with="present_object")]expected:Option<Version>,
    #[serde(default,deserialize_with="present_object")]active:Option<Cell>,
}
pub(crate) fn parse_reply(text:&str)->Result<Reply,Code>{
    let Object(w):Object<ReplyWire>=serde_json::from_str(text).map_err(|_|INVALID_SCHEMA)?;
    match(w.op.as_str(),w.expected,w.active){
        ("mark_committed",None,None)=>Ok(Reply::MarkCommitted),
        ("accept_selection",Some(expected),Some(active)) if version_ok(expected)&&active.valid()=>Ok(Reply::Selection{expected,active}),
        ("command",None,None)=>Ok(Reply::Command),
        ("header_view",None,None)=>Ok(Reply::HeaderView),
        ("reject",None,None)=>Ok(Reply::Reject),
        ("abandon",None,None)=>Ok(Reply::Abandon),
        _=>Err(INVALID_SCHEMA)
    }
}
#[derive(Serialize)]
pub(crate) struct Readback<'a> {
    #[serde(flatten)]pub view:View,pub columns:&'a[Column],pub rows:&'a[Row],pub sort:Option<Sort>,
    #[serde(skip_serializing_if="Option::is_none")]pub presentation:Option<&'a Presentation>,
}

/// Check the largest possible subsequent readback before installing a page.
/// Quotes/backslashes may double each 256-byte stable key on the JSON wire.
/// This is independent of the earlier owner-row snapshot's 1024-byte reserve.
pub(crate) fn check_readback_capacity(spec:&Spec)->Result<(),Code>{
    check_readback_capacity_with(spec,spec.owner_cell_presentation.as_deref())
}
pub(crate) fn check_readback_capacity_with(spec:&Spec,presentation:Option<&Presentation>)->Result<(),Code>{
    check_window_readback_capacity(spec,presentation,None)
}
pub(crate) fn check_window_readback_capacity(spec:&Spec,presentation:Option<&Presentation>,window:Option<&crate::host::WindowView>)->Result<(),Code>{
    struct Count(usize);
    impl std::io::Write for Count{
        fn write(&mut self,b:&[u8])->std::io::Result<usize>{
            self.0=self.0.checked_add(b.len()).filter(|&n|n<crate::MAX_INPUT_BYTES)
                .ok_or_else(||std::io::Error::other("owner cell readback limit"))?;Ok(b.len())
        }
        fn flush(&mut self)->std::io::Result<()>{Ok(())}
    }
    let mut count=Count(0);let n=u64::MAX;
    let worst=View{stamp:Stamp{generation:n,revision:n,data_epoch:n,scope_epoch:n,geometry_epoch:n,attachment:n,focus_epoch:n,source_epoch:n},
        active:Some(Cell{row:String::from(char::from(92)).repeat(256),column:String::from(char::from(92)).repeat(256)}),capabilities:Capabilities::default(),interactive:false,presented:false,accepted_first:Some(n),pending:Some(n),busy:false,
        header_filter_presented:presentation.map(|p|p.header_filter_actions().collect()).unwrap_or_default()};
    let read=Readback{view:worst,columns:&spec.columns,rows:&spec.rows,sort:(!spec.sort.is_empty()).then(||Sort{key:spec.sort.clone(),descending:spec.descending}),presentation};
    if let Some(window)=window{
        #[derive(Serialize)]
        struct Full<'a>{#[serde(flatten)]cell:Readback<'a>,window:crate::host::WindowView}
        serde_json::to_writer(&mut count,&Full{cell:read,window:window.worst_readback()}).map_err(|_|OUT_OF_RANGE)
    }else{serde_json::to_writer(&mut count,&read).map_err(|_|OUT_OF_RANGE)}
}

// Pointer checks precede publishing a claim, even on malformed or short output.
fn range(p:usize,len:usize)->Result<(usize,usize),Code>{Ok((p,p.checked_add(len).ok_or(BAD_ARGUMENT)?))}
fn overlaps(a:(usize,usize),b:(usize,usize))->bool{a.0<b.1&&b.0<a.1}
fn aligned<T>(p:*mut T)->bool{!p.is_null()&&(p as usize)%align_of::<T>()==0}
unsafe fn input_range(p:*const c_char)->Result<Option<(usize,usize)>,Code>{
    if p.is_null(){return Ok(None)}
    // The documented C caller supplies a readable NUL-terminated string.
    // Never scan beyond the ABI input budget before checking output aliases.
    for n in 0..=crate::MAX_INPUT_BYTES{
        if unsafe{p.add(n).read()}==0{return range(p as usize,n+1).map(Some)}
    }
    Err(OUT_OF_RANGE)
}
unsafe fn disjoint_input(out:(usize,usize),p:*const c_char)->Result<(),Code>{
    if unsafe{input_range(p)?}.is_some_and(|r|overlaps(out,r)){Err(BAD_ARGUMENT)}else{Ok(())}
}
fn fixed<T>(out:*mut T,out_size:u32)->Result<(usize,usize),Code>{
    if !aligned(out){return Err(BAD_ARGUMENT)}
    if (out_size as usize)<size_of::<T>(){return Err(BUFFER_SHORT)}
    if out_size as usize!=size_of::<T>(){return Err(BAD_ARGUMENT)}
    range(out as usize,size_of::<T>())
}

/// Read a detached exact source-owned cell snapshot. Query with nil/zero;
/// required includes the NUL. No output aliasing is permitted.
/// # Safety
/// Live host, readable NUL-terminated name, writable distinct output storage.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_cell_get_v1(host:*mut RuneHost,name:*const c_char,buffer:*mut c_char,capacity:u32,required:*mut u32)->Code{
    crate::call(||{
        if !aligned(required)||(buffer.is_null()&&capacity!=0){return Err(BAD_ARGUMENT)}
        let count=range(required as usize,size_of::<u32>())?;
        unsafe{disjoint_input(count,name)?};
        if !buffer.is_null(){let out=range(buffer as usize,capacity as usize)?;if overlaps(count,out){return Err(BAD_ARGUMENT)}unsafe{disjoint_input(out,name)?};}
        unsafe{required.write(0)};
        let h=unsafe{crate::host_ref(host)?};let id=unsafe{crate::string(name)?};
        let (view,spec)=h.owner_cell_read(id)?;
        let read=Readback{view,columns:&spec.columns,rows:&spec.rows,sort:(!spec.sort.is_empty()).then(||Sort{key:spec.sort.clone(),descending:spec.descending}),presentation:spec.owner_cell_presentation.as_deref()};
        let data=serde_json::to_vec(&read).map_err(|_|HOST_ERROR)?;
        let len=u32::try_from(data.len()+1).map_err(|_|OUT_OF_RANGE)?;
        if len as usize>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}unsafe{required.write(len)};
        if buffer.is_null(){return Ok(())}if capacity<len{return Err(BUFFER_SHORT)}
        unsafe{std::ptr::copy_nonoverlapping(data.as_ptr(),buffer.cast(),data.len());buffer.add(data.len()).write(0)};Ok(())
    })
}
/// Enable, atomically replace data, or select only at an exact version.
/// # Safety
/// Live host, readable non-overlapping name/patch and two aligned u64 outputs.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_cell_patch_v1(host:*mut RuneHost,name:*const c_char,patch:*const c_char,generation:*mut u64,revision:*mut u64)->Code{
    crate::call(||{
        if !aligned(generation)||!aligned(revision){return Err(BAD_ARGUMENT)}
        let g=range(generation as usize,8)?;let r=range(revision as usize,8)?;
        if overlaps(g,r){return Err(BAD_ARGUMENT)}
        unsafe{disjoint_input(g,name)?;disjoint_input(r,name)?;disjoint_input(g,patch)?;disjoint_input(r,patch)?;generation.write(0);revision.write(0);}
        let h=unsafe{crate::host_ref(host)?};let id=unsafe{crate::string(name)?};let patch=parse_patch(&unsafe{crate::string(patch)?})?;
        let v=h.owner_cell_patch(id,patch)?;unsafe{generation.write(v.generation);revision.write(v.revision)};Ok(())
    })
}
/// Claim one exact pending native receipt outside all native callback stacks.
/// Null/short/misaligned/aliased output is rejected before any consumption.
/// # Safety
/// Live host, readable name and writable exact fixed record, disjoint from name.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_cell_claim_v1(host:*mut RuneHost,name:*const c_char,serial:u64,expected_generation:u64,expected_revision:u64,expected_source:u64,out:*mut RuneTableCellClaimV1,out_size:u32)->Code{
    crate::call(||{
        let r=fixed(out,out_size)?;unsafe{disjoint_input(r,name)?;out.write(RuneTableCellClaimV1::default())};
        if crate::host::in_callback(){return Err(BUSY)}
        let h=unsafe{crate::host_ref(host)?};let id=unsafe{crate::string(name)?};
        let claim=h.owner_cell_claim(id,serial,Version{generation:expected_generation,revision:expected_revision},expected_source,std::thread::current().id())?;
        unsafe{out.write(claim)};Ok(())
    })
}
/// Mark an irreversible source effect or finish one exact claimed command.
/// # Safety
/// Live host, readable NUL-terminated name/reply, writable exact result record.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_table_cell_reply_v1(host:*mut RuneHost,name:*const c_char,claim_id:u64,reply:*const c_char,out:*mut RuneTableCellReplyV1,out_size:u32)->Code{
    crate::call(||{
        let r=fixed(out,out_size)?;unsafe{disjoint_input(r,name)?;disjoint_input(r,reply)?;out.write(RuneTableCellReplyV1::default())};
        if crate::host::in_callback(){return Err(BUSY)}
        let h=unsafe{crate::host_ref(host)?};let id=unsafe{crate::string(name)?};let reply=parse_reply(&unsafe{crate::string(reply)?})?;
        let result=h.owner_cell_reply(id,claim_id,reply,std::thread::current().id())?;unsafe{out.write(result)};Ok(())
    })
}

#[cfg(test)]mod tests {
    use super::*;
    #[test]fn strict_patch_and_reply_records(){
        let good=r#"{"op":"enable","expected":{"generation":9007199254740993,"revision":1},"source_epoch":18446744073709551615,"capabilities":{"press":true,"double":true,"enter":false,"copy":true},"active":null}"#;
        assert!(matches!(parse_patch(good),Ok(Patch::Enable{source_epoch:u64::MAX,..})));
        for bad in [good.replace("\"active\":null", "\"active\":[\"a\",\"b\"]"),good.replace("\"revision\":1","\"revision\":1.0"),good.replace("\"active\":null","\"active\":null,\"active\":null"),good.replace("\"press\":true","\"press\":false"),good.replace("\"active\":null","\"snapshot\":null,\"active\":null")]{assert_eq!(parse_patch(&bad).err(),Some(INVALID_SCHEMA),"{bad}")}
        assert!(matches!(parse_reply(r#"{"op":"mark_committed"}"#),Ok(Reply::MarkCommitted)));
        assert_eq!(parse_reply(r#"{"op":"header_view"}"#).unwrap(),Reply::HeaderView);
        assert_eq!(parse_reply(r#"{"op":"header_view","active":{"row":"r","column":"c"}}"#).err(),Some(INVALID_SCHEMA));
        assert!(matches!(parse_reply(r#"{"op":"accept_selection","expected":{"generation":1,"revision":1},"active":{"row":"a","column":"b"}}"#),Ok(Reply::Selection{..})));
        for bad in [r#"["mark_committed"]"#,r#"{"op":{"reject":null}}"#,r#"{"op":"command","active":null}"#,r#"{"op":"accept_selection","expected":[1,1],"active":{"row":"a","column":"b"}}"#,r#"{"op":"accept_selection","expected":{"generation":1,"revision":1},"active":{"row":"a","column":" "}}"#]{assert_eq!(parse_reply(bad).err(),Some(INVALID_SCHEMA),"{bad}")}
    }
    #[test]fn worst_readback_and_bounded_input_preflight(){
        let escaped=String::from(char::from(92));
        let mut spec=Spec::default();
        spec.columns=(0..64).map(|i|Column{key:format!("{i:02}{}",escaped.repeat(254)),label:format!("Column {i}"),width:80.,editable:false}).collect();
        spec.rows=(0..64).map(|i|Row{key:format!("{i:02}{}",escaped.repeat(254)),cells:vec!["x".repeat(4000);64]}).collect();
        spec.sort=spec.columns[0].key.clone();
        assert!(check_readback_capacity(&spec).is_ok(),"near-limit worst readback must fit");
        // Two rows with escaped text exceed the exact read budget even though
        // every individual displayed cell remains within its text bound.
        for row in &mut spec.rows[..2]{for text in &mut row.cells{*text=escaped.repeat(4000);}}
        assert_eq!(check_readback_capacity(&spec),Err(OUT_OF_RANGE));
        let mut bytes=vec![b'x';crate::MAX_INPUT_BYTES+2];
        *bytes.last_mut().unwrap()=0;
        assert_eq!(unsafe{input_range(bytes.as_ptr().cast())},Err(OUT_OF_RANGE));
    }
    #[test]fn raw_reserved_injection_and_platform_mode_are_explicit(){
        use std::{ffi::CString,ptr::null_mut};
        let c=|s:&str|CString::new(s).unwrap();
        let host=crate::rune_host_create(None,null_mut());assert!(!host.is_null());
        let target=c("cells");let ordinary=c("ordinary");let reserved=c("table_cell_proposal");
        unsafe{
            assert_eq!(crate::rune_bridge_emit_test_event(host,target.as_ptr(),ordinary.as_ptr(),std::ptr::null()),crate::NO_CALLBACK);
            assert_eq!(crate::rune_bridge_emit_test_event(host,target.as_ptr(),reserved.as_ptr(),std::ptr::null()),crate::STALE);
            let tree=c(r#"{"kind":"form","name":"root","w":200,"h":100,"children":[{"kind":"table","name":"cells","w":200,"h":100,"data_nav":{"empty_view":true}}]}"#);
            assert_eq!(crate::rune_bridge_load_tree(host,tree.as_ptr()),crate::OK);
            let install=c(r#"{"op":"install","snapshot":{"columns":[{"key":"a","label":"A","width":80,"editable":false}],"rows":[{"key":"r","cells":["one"]}],"selection":"clear","sort":null}}"#);
            let(mut generation,mut revision)=(0u64,0u64);
            assert_eq!(crate::data_nav::rune_bridge_table_patch_v1(host,target.as_ptr(),install.as_ptr(),&mut generation,&mut revision),crate::OK);
            let enable=c(&format!(r#"{{"op":"enable","expected":{{"generation":{generation},"revision":{revision}}},"source_epoch":1,"capabilities":{{"press":true,"double":true,"enter":true,"copy":true}},"active":null}}"#));
            let(mut g,mut v)=(55u64,66u64);
            let rc=rune_bridge_table_cell_patch_v1(host,target.as_ptr(),enable.as_ptr(),&mut g,&mut v);
            if cfg!(all(windows,target_pointer_width="64")){
                assert_eq!(rc,crate::OK);assert_eq!((g,v),(generation,revision+1));
                let mut required=0;
                assert_eq!(rune_bridge_table_cell_get_v1(host,target.as_ptr(),null_mut(),0,&mut required),crate::OK);assert!(required>0);
                let dir=tempfile::tempdir().unwrap();let image=dir.path().join("unsupported.png");let path=c(image.to_str().unwrap());
                assert_eq!(crate::rune_bridge_render_headless_png(host,10,10,path.as_ptr()),crate::UNSUPPORTED);assert!(!image.exists());
                #[cfg(any(windows,target_os="linux"))]{
                    let _guard=crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e|e.into_inner());
                    assert_eq!(crate::rune_bridge_run_window(host,c("Unsupported owner-cell standalone").as_ptr(),200,100),crate::UNSUPPORTED);
                }
            }else{assert_eq!(rc,crate::UNSUPPORTED);assert_eq!((g,v),(0,0));}
            assert_eq!(crate::rune_host_destroy(host),crate::OK)
        }
    }
    #[test]fn fixed_output_preflight_never_takes_short_or_alias(){
        let mut claim=RuneTableCellClaimV1::default();assert_eq!(fixed(&mut claim,607),Err(BUFFER_SHORT));assert_eq!(fixed(&mut claim,609),Err(BAD_ARGUMENT));assert!(fixed(&mut claim,608).is_ok());
        assert_eq!(fixed::<RuneTableCellClaimV1>(std::ptr::null_mut(),608),Err(BAD_ARGUMENT));
        let mut reply=RuneTableCellReplyV1::default();assert!(fixed(&mut reply,40).is_ok());assert_eq!(fixed(&mut reply,39),Err(BUFFER_SHORT));
        let bytes=b"test\0";let r=range(bytes.as_ptr() as usize,4).unwrap();assert_eq!(unsafe{disjoint_input(r,bytes.as_ptr().cast())},Err(BAD_ARGUMENT));
    }

    #[test] fn presentation_optional_only_at_enable_or_complete_snapshot(){
        let plain=r#"{"op":"enable","expected":{"generation":1,"revision":1},"source_epoch":1,"capabilities":{"press":true,"double":true,"enter":false,"copy":true},"active":null}"#;
        assert!(matches!(parse_patch(plain),Ok(Patch::Enable{presentation:None,..})));
        let visual=plain.trim_end_matches('}').to_owned()+r#", "presentation":{"assets":[],"row_heights":[],"cells":[]}}"#;
        assert!(matches!(parse_patch(&visual),Ok(Patch::Enable{presentation:Some(_),..})));
        let null=plain.trim_end_matches('}').to_owned()+r#", "presentation":null}"#;
        assert_eq!(parse_patch(&null).err(),Some(INVALID_SCHEMA));
        let replacement=r#"{"op":"replace_data","expected":{"generation":1,"revision":2},"source_epoch":2,"snapshot":{"columns":[],"rows":[],"sort":null,"active":null}}"#;
        assert!(matches!(parse_patch(replacement),Ok(Patch::ReplaceData{snapshot:Snapshot{presentation:None,..},caps:None,..})));
        let visual=replacement.replace(r#""active":null"#,r#""active":null,"presentation":{"assets":[],"row_heights":[],"cells":[]}"#);
        assert!(matches!(parse_patch(&visual),Ok(Patch::ReplaceData{snapshot:Snapshot{presentation:Some(_),..},..})));
        assert_eq!(parse_patch(&replacement.replace(r#""active":null"#,r#""active":null,"presentation":null"#)).err(),Some(INVALID_SCHEMA));
        assert_eq!(parse_patch(r#"{"op":"select","expected":{"generation":1,"revision":1},"active":null,"presentation":{"assets":[],"row_heights":[],"cells":[]}}"#).err(),Some(INVALID_SCHEMA));
    }
    #[test] fn presentation_legacy_omission_and_combined_readback_limit(){
        let escaped=String::from(char::from(92));let mut spec=Spec::default();
        spec.columns=(0..64).map(|i|Column{key:format!("{i:02}{}",escaped.repeat(254)),label:format!("Column {i}"),width:80.,editable:false}).collect();
        spec.rows=(0..64).map(|i|Row{key:format!("{i:02}{}",escaped.repeat(254)),cells:vec!["x".repeat(4000);64]}).collect();
        assert!(check_readback_capacity(&spec).is_ok());
        let plain=serde_json::json!({"assets":[],"row_heights":[],"cells":[]});
        let Object(input)=serde_json::from_value::<Object<PresentationInput>>(plain).unwrap();
        let p=Presentation::prepare(input,&spec.rows,&spec.columns,true,None).unwrap();assert!(check_readback_capacity_with(&spec,Some(&p)).is_ok());
        // Exact combined encoded limit, not just separate model and visual sizes.
        let cells=(0..128).map(|n|serde_json::json!({"row":spec.rows[n/64].key,"column":spec.columns[n%64].key,"mode":"text","hint":{"region":"cell","text":escaped.repeat(4096)}})).collect::<Vec<_>>();
        let data=serde_json::json!({"assets":[],"row_heights":[],"cells":cells});let Object(input)=serde_json::from_value::<Object<PresentationInput>>(data).unwrap();
        let p=Presentation::prepare(input,&spec.rows,&spec.columns,true,None).unwrap();
        assert_eq!(check_readback_capacity_with(&spec,Some(&p)),Err(OUT_OF_RANGE));
        assert!(check_readback_capacity(&spec).is_ok());
    }

    #[test]fn replace_optional_capability_mask_exact_shape(){
        let base=r#"{"op":"replace_data","expected":{"generation":1,"revision":1},"source_epoch":2,"snapshot":{"columns":[],"rows":[],"sort":null,"active":null}}"#;
        assert!(matches!(parse_patch(base),Ok(Patch::ReplaceData{caps:None,..})));
        let valid=base.replace("\"snapshot\":","\"capabilities\":{\"press\":false,\"double\":false,\"enter\":false,\"copy\":false},\"snapshot\":");
        assert!(matches!(parse_patch(&valid),Ok(Patch::ReplaceData{caps:Some(c),..}) if c==Capabilities::default()));
        let null=base.replace("\"snapshot\":","\"capabilities\":null,\"snapshot\":");assert_eq!(parse_patch(&null).err(),Some(INVALID_SCHEMA));
        let partial=base.replace("\"snapshot\":","\"capabilities\":{\"press\":false},\"snapshot\":");assert_eq!(parse_patch(&partial).err(),Some(INVALID_SCHEMA));
        assert_eq!(parse_patch(&valid.replace("\"double\":false","\"double\":true")).err(),Some(INVALID_SCHEMA));
    }

}
