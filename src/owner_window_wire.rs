// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Bounded external owner-window transport. Read-only source pages; no business action authority.
//! The only source authority is the existing worker-owned live receipt;
//! serial is a discriminator, never a fabricated geometry or claim ID.
use crate::{Code,RuneHost,BAD_ARGUMENT,BUFFER_SHORT,INVALID_SCHEMA,OUT_OF_RANGE,HOST_ERROR,UNSUPPORTED,STALE,BUSY,WRONG_THREAD};
use crate::data_nav::{Column,Row,owner::{self,Version,Sort}};
use crate::owner_cell::Cell;
use crate::owner_cell_wire::{Object,Readback};
use crate::owner_cell_presentation::Input;
use crate::owner_cell_window::{Order,OrderStamp,PageVersion,Range,Anchor,extent::{Extents,ExtentIndex,ExtentRun,Quantum},ordinal::{IntrinsicLayout,IntrinsicStyle,IntrinsicFamily}};
use serde::{Deserialize,Deserializer,Serialize};
use std::{mem::{size_of,align_of},sync::Arc};

#[derive(Clone,Copy,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(rename_all="snake_case")]
pub(crate) enum Mode{Pixel,IntrinsicOrdinal}
/// Exact detached *read-only* token. Geometry/evidence remains in State.
#[derive(Clone,Debug,PartialEq,Eq,Serialize,Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Receipt{
    pub serial:u64,pub mode:Mode,pub source_epoch:u64,pub order_epoch:u64,pub content_revision:u64,pub extent_epoch:u64,
    pub generation:u64,pub revision:u64,pub data_epoch:u64,pub start:u64,pub count:u32,
    pub session:u64,pub attachment:u64,pub activation:u64,pub viewport_epoch:u64,pub input_epoch:u64,pub focus_epoch:u64,pub frame:u64,
}
impl Receipt{
    fn valid(&self)->bool{[self.serial,self.source_epoch,self.order_epoch,self.content_revision,self.extent_epoch,self.generation,self.revision,self.data_epoch,
        self.session,self.attachment,self.activation,self.viewport_epoch,self.focus_epoch,self.frame].into_iter().all(|n|n!=0)&&self.count!=0&&self.count<=4096&&
        self.start.checked_add(u64::from(self.count)).is_some()&&(self.mode==Mode::Pixel||self.input_epoch!=0)}
}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct Stamp{source_epoch:u64,order_epoch:u64,content_revision:u64,extent_epoch:u64}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct Page{generation:u64,revision:u64,data_epoch:u64}
impl Page{fn exact(self)->Result<PageVersion,Code>{if self.generation==0||self.revision==0||self.data_epoch==0{return Err(INVALID_SCHEMA)}Ok(PageVersion{version:Version{generation:self.generation,revision:self.revision},data_epoch:self.data_epoch})}}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct Span{start:u64,count:u32}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct AnchorWire{row:String,column:String,index:u64,order_epoch:u64}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct RunWire{count:u32,height_units:u32}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct StyleWire{size:f32,bold:bool,italic:bool,wrap:bool,family:String,#[serde(default,deserialize_with="present_string")]name:Option<String>}
fn present_string<'de,D:Deserializer<'de>>(d:D)->Result<Option<String>,D::Error>{String::deserialize(d).map(Some)}
#[derive(Deserialize)]
#[serde(tag="kind",rename_all="snake_case",deny_unknown_fields)]
enum Profile{
    Uniform{height:u32},
    Measured{layout_epoch:u64,numerator:u32,denominator:u32,runs:Vec<Object<RunWire>>},
    IntrinsicOrdinal{layout_epoch:u64,styles:Vec<Object<StyleWire>>},
}
#[derive(Deserialize)]#[serde(deny_unknown_fields)]
struct OrderWire{
    stamp:Object<Stamp>,total:u64,capacity:u32,profile:Object<Profile>,
    #[serde(deserialize_with="owner::decode_columns")]columns:Vec<Column>,
    #[serde(deserialize_with="owner::decode_sort")]sort:Option<Sort>,
}
impl OrderWire{
    fn exact(self)->Result<Order,Code>{
        let Stamp{source_epoch,order_epoch,content_revision,extent_epoch}=self.stamp.0;let stamp=OrderStamp{source_epoch,order_epoch,content_revision,extent_epoch};
        let extents=match self.profile.0{
            Profile::Uniform{height}=>Extents::Uniform(height),
            Profile::Measured{layout_epoch,numerator,denominator,runs}=>{
                if runs.len()>((crate::model::MAX_GEOMETRY as usize-28)/12){return Err(OUT_OF_RANGE)}
                let runs=runs.into_iter().map(|Object(r)|ExtentRun{count:r.count,height_units:r.height_units}).collect::<Vec<_>>();
                Extents::Measured(Arc::new(ExtentIndex::prepare(stamp,layout_epoch,Quantum{numerator,denominator},self.total,&runs)?))
            }
            Profile::IntrinsicOrdinal{layout_epoch,styles}=>{
                if styles.len()>64{return Err(OUT_OF_RANGE)}
                let columns=styles.into_iter().map(|Object(s)|{
                    let family=match(s.family.as_str(),s.name){("rune_sans",None)=>IntrinsicFamily::RuneSans,("rune_mono",None)=>IntrinsicFamily::RuneMono,
                        ("named_rune_fallback",Some(n))=>IntrinsicFamily::NamedRuneFallback(n),_=>return Err(INVALID_SCHEMA)};
                    Ok(IntrinsicStyle{size:s.size,bold:s.bold,italic:s.italic,wrap:s.wrap,family})
                }).collect::<Result<Vec<_>,Code>>()?;
                Extents::IntrinsicOrdinal(Arc::new(IntrinsicLayout{layout_epoch,columns}))
            }
        };let order=Order{stamp,total:self.total,capacity:self.capacity,extents,columns:self.columns,sort:self.sort.map(|s|(s.key,s.descending))};order.validate()?;Ok(order)
    }
}
fn required_anchor<'de,D:Deserializer<'de>>(d:D)->Result<Option<AnchorWire>,D::Error>{Option::<Object<AnchorWire>>::deserialize(d).map(|v|v.map(|a|a.0))}
fn present_input<'de,D:Deserializer<'de>>(d:D)->Result<Option<Input>,D::Error>{Object::<Input>::deserialize(d).map(|o|Some(o.0))}
#[derive(Deserialize)]
#[serde(tag="op",rename_all="snake_case",deny_unknown_fields)]
enum Request{
    Get{name:String},
    InstallAt{name:String,expected:Object<Page>,order:Object<OrderWire>,range:Object<Span>,#[serde(deserialize_with="required_anchor")]anchor:Option<AnchorWire>},
    Claim{name:String,receipt:Object<Receipt>},
    Decline{name:String,receipt:Object<Receipt>},
    Publish{name:String,receipt:Object<Receipt>,#[serde(deserialize_with="owner::decode_rows")]rows:Vec<Row>,#[serde(default,deserialize_with="present_input")]presentation:Option<Input>},
    FinishWithoutPublish{name:String,receipt:Object<Receipt>},
    RetireAt{name:String,expected:Object<Page>},
}
fn parse(bytes:&[u8])->Result<Request,Code>{
    if bytes.is_empty()||bytes.len()>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
    let Object(r):Object<Request>=serde_json::from_slice(bytes).map_err(|_|INVALID_SCHEMA)?;
    let (name,token)=match &r{
        Request::Get{name}|Request::InstallAt{name,..}|Request::RetireAt{name,..}=>(name,None),
        Request::Claim{name,receipt}|Request::Decline{name,receipt}|Request::Publish{name,receipt,..}|Request::FinishWithoutPublish{name,receipt}=>(name,Some(&receipt.0)),
    };
    if !crate::owner_cell::valid_key(name)||token.is_some_and(|r|!r.valid()){return Err(INVALID_SCHEMA)}Ok(r)
}
#[derive(Serialize)]
struct Full<'a>{#[serde(flatten)]cell:Readback<'a>,window:&'a crate::host::WindowView}
fn dispatch(h:&RuneHost,r:Request)->Result<Option<Vec<u8>>,Code>{
    if crate::host::in_callback(){return Err(BUSY)}
    let thread=std::thread::current().id();if h.owner_source_thread!=thread{return Err(WRONG_THREAD)}
    if !cfg!(all(windows,target_pointer_width="64")){return Err(UNSUPPORTED)}
    match r{
        Request::Get{name}=>{
            let (spec,view,window)=h.run(move|s|s.window_external_read(&name))?;
            let cell=Readback{view,columns:&spec.columns,rows:&spec.rows,sort:(!spec.sort.is_empty()).then(||Sort{key:spec.sort.clone(),descending:spec.descending}),presentation:spec.owner_cell_presentation.as_deref()};
            let bytes=serde_json::to_vec(&Full{cell,window:&window}).map_err(|_|HOST_ERROR)?;
            if bytes.len()>=crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}Ok(Some(bytes))
        }
        Request::InstallAt{name,expected:Object(expected),order:Object(order),range:Object(range),anchor}=>{
            if !h.owner_source_callback_available(){return Err(crate::NO_CALLBACK)}
            let expected=expected.exact()?;let order=order.exact()?;let range=Range{start:range.start,count:range.count};
            let anchor=anchor.map(|a|Anchor{cell:Cell{row:a.row,column:a.column},index:a.index,order_epoch:a.order_epoch});
            h.change_content(move|s|s.window_install_external(&name,expected,order,range,anchor))?;Ok(None)
        }
        Request::Claim{name,receipt:Object(r)}=>{
            #[cfg(windows)]{h.run(move|s|s.window_external_claim(&name,&r,thread))?;Ok(None)}
            #[cfg(not(windows))]{let _=(name,r);Err(UNSUPPORTED)}
        }
        Request::Decline{name,receipt:Object(r)}=>{h.run(move|s|s.window_external_decline(&name,&r,thread))?;Ok(None)}
        Request::Publish{name,receipt:Object(r),rows,presentation}=>{
            #[cfg(windows)]{h.change_content(move|s|s.window_external_publish(&name,&r,thread,rows,presentation))?;Ok(None)}
            #[cfg(not(windows))]{let _=(name,r,rows,presentation);Err(UNSUPPORTED)}
        }
        Request::FinishWithoutPublish{name,receipt:Object(r)}=>{h.run(move|s|s.window_external_finish(&name,&r,thread))?;Ok(None)}
        Request::RetireAt{name,expected:Object(expected)}=>{let expected=expected.exact()?;h.change_content(move|s|s.window_external_retire(&name,expected))?;Ok(None)}
    }
}
type Address=(usize,usize);
fn range(p:usize,n:usize)->Result<Address,Code>{if p==0||n==0||n>isize::MAX as usize{return Err(BAD_ARGUMENT)}Ok((p,p.checked_add(n).ok_or(BAD_ARGUMENT)?))}
fn overlap(a:Address,b:Address)->bool{a.0<b.1&&b.0<a.1}
/// Exact byte length, no NUL scanning. Get only has
/// writable required/output, with no writes until accepted complete fit.
/// Claim/publish/retire/decline/Finish are status-only; no short mutation.
pub(crate) unsafe fn exchange(host:*mut RuneHost,request:*const u8,request_len:u32,output:*mut u8,capacity:u32,required:*mut u32)->Code{
    crate::call(||{
        let len=request_len as usize;let cap=capacity as usize;
        if len==0||len>crate::MAX_INPUT_BYTES||cap>crate::MAX_INPUT_BYTES{return Err(OUT_OF_RANGE)}
        if host.is_null()||(host as usize)%align_of::<RuneHost>()!=0||output.is_null()!=(cap==0)||
            (!required.is_null()&&(required as usize)%align_of::<u32>()!=0){return Err(BAD_ARGUMENT)}
        let mut ranges=vec![range(host as usize,size_of::<RuneHost>())?,range(request as usize,len)?];
        if !required.is_null(){ranges.push(range(required as usize,size_of::<u32>())?)}
        if cap!=0{ranges.push(range(output as usize,cap)?)}
        if ranges.iter().enumerate().any(|(i,a)|ranges[i+1..].iter().any(|b|overlap(*a,*b))){return Err(BAD_ARGUMENT)}
        let r=parse(unsafe{std::slice::from_raw_parts(request,len)})?;let read=matches!(&r,Request::Get{..});
        if read!=!required.is_null()||!read&&cap!=0{return Err(BAD_ARGUMENT)}
        let h=unsafe{crate::host_ref(host)?};
        if let Some(data)=dispatch(h,r)?{
            unsafe{required.write(data.len() as u32)};if cap==0{return Ok(())}if cap<data.len(){return Err(BUFFER_SHORT)}
            unsafe{std::ptr::copy_nonoverlapping(data.as_ptr(),output,data.len())}
        }Ok(())
    })
}

/// Exact length-delimited UTF-8 owner window exchange; Get outputs no NUL.
/// Other operations are status-only. No authority is granted by a caller-made token.
/// # Safety
/// Live host; readable request and optional distinct writable output/required
/// ranges valid for the call, no concurrent destruction or foreign unwind.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_owner_window_v1(host:*mut RuneHost,request:*const u8,request_len:u32,output:*mut u8,capacity:u32,required:*mut u32)->Code{
    unsafe{exchange(host,request,request_len,output,capacity,required)}
}

#[cfg(test)]
mod tests{
    use super::*;
    #[test]
    fn window_wire_strict_map_receipt_and_no_mutation_output(){
        let receipt=Receipt{serial:u64::MAX,mode:Mode::IntrinsicOrdinal,source_epoch:1,order_epoch:2,content_revision:3,extent_epoch:4,generation:9_007_199_254_740_993,revision:2,data_epoch:3,start:10,count:16,session:1,attachment:2,activation:3,viewport_epoch:4,input_epoch:5,focus_epoch:6,frame:7};
        let r=serde_json::json!({"op":"claim","name":"Grid","receipt":receipt}).to_string();
        assert!(matches!(parse(r.as_bytes()),Ok(Request::Claim{..})));
        for bad in [r.replace("\"count\":16","\"count\":16.0"),r.replace("\"input_epoch\":5","\"input_epoch\":0"),r.replace("\"start\":10","\"start\":10,\"start\":11"),r.replace("\"serial\":18446744073709551615","\"serial\":null")]{assert_ne!(bad,r);assert!(parse(bad.as_bytes()).is_err(),"{bad}");}
        let mut h=Box::new(RuneHost::start(None,std::ptr::null_mut()).unwrap());let bytes=r.as_bytes();let mut required=77u32;
        assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,bytes.as_ptr(),bytes.len() as u32,std::ptr::null_mut(),0,&mut required)},BAD_ARGUMENT);assert_eq!(required,77);
        let mut buffer=[0x55u8;128];let query=br#"{"op":"get","name":"Grid"}"#;buffer[..query.len()].copy_from_slice(query);
        let ptr=buffer.as_mut_ptr();assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,ptr,query.len() as u32,ptr,4,&mut required)},BAD_ARGUMENT);assert_eq!(required,77);
        assert_eq!(&buffer[..query.len()],query);
    }
    #[cfg(windows)]
    #[test]
    fn window_wire_actual_headless_install_get_stale_claim_and_retire(){
        use crate::{UiNode,owner_cell::{Capabilities},owner_cell_wire::Patch};
        let calls=std::sync::atomic::AtomicUsize::new(0);
        extern "C" fn no_source(p:*mut std::ffi::c_void,_:*const std::ffi::c_char,_:*const std::ffi::c_char,_:*const std::ffi::c_char){unsafe{(&*p.cast::<std::sync::atomic::AtomicUsize>()).fetch_add(1,std::sync::atomic::Ordering::Relaxed);}}
        let mut h=Box::new(RuneHost::start(Some(no_source),(&calls as *const std::sync::atomic::AtomicUsize).cast_mut().cast()).unwrap());
        let mut tree:UiNode=serde_json::from_str(r#"{"kind":"form","name":"Root","w":280,"h":240,"children":[{"kind":"table","name":"Grid","x":12,"y":12,"w":240,"h":204,"data_nav":{"empty_view":true}}]}"#).unwrap();
        tree.prepare(&mut Default::default()).unwrap();let columns=vec![Column{key:"one".into(),label:"Name".into(),width:240.,editable:false}];
        let rows=(0..16).map(|i|Row{key:format!("row.{i}"),cells:vec!["same label".into()]}).collect::<Vec<_>>();
        let v=h.change(move|s|{s.replace_tree(tree);s.owner_table_patch("Grid",owner::Patch::Install{snapshot:owner::Snapshot{columns,rows,selection:owner::Selection::Clear,sort:None}})}).unwrap();
        h.owner_cell_patch("Grid".into(),Patch::Enable{expected:v,source_epoch:1,caps:Capabilities::default(),active:None,presentation:None}).unwrap();
        let (view,_)=h.owner_cell_read("Grid".into()).unwrap();
        let expected=serde_json::json!({"generation":view.stamp.generation,"revision":view.stamp.revision,"data_epoch":view.stamp.data_epoch});
        let install=serde_json::json!({"op":"install_at","name":"Grid","expected":expected,"order":{"stamp":{"source_epoch":1,"order_epoch":1,"content_revision":1,"extent_epoch":1},"total":513,"capacity":16,"profile":{"kind":"intrinsic_ordinal","layout_epoch":1,"styles":[{"size":13.0,"bold":false,"italic":false,"wrap":true,"family":"rune_sans"}]},"columns":[{"key":"one","label":"Name","width":240.0,"editable":false}],"sort":null},"range":{"start":0,"count":16},"anchor":{"row":"row.500","column":"one","index":500,"order_epoch":1}}).to_string();
        let invoke=|h:&mut RuneHost,s:&str|unsafe{rune_bridge_owner_window_v1(h,s.as_ptr(),s.len() as u32,std::ptr::null_mut(),0,std::ptr::null_mut())};
        assert_eq!(invoke(&mut h,&install),crate::OK);assert!(h.owner_cell_read("Grid".into()).is_err());
        let query=br#"{"op":"get","name":"Grid"}"#;let mut required=0u32;
        assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,query.as_ptr(),query.len() as u32,std::ptr::null_mut(),0,&mut required)},crate::OK);
        let mut bytes=vec![0u8;required as usize];assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,query.as_ptr(),query.len() as u32,bytes.as_mut_ptr(),required,&mut required)},crate::OK);
        let v:serde_json::Value=serde_json::from_slice(&bytes).unwrap();assert_eq!(v["window"]["order"]["total"],513);assert_eq!(v["window"]["range"]["count"],16);assert_eq!(v["window"]["anchor"]["index"],500);assert!(v["active"].is_null());
        let forged=serde_json::json!({"op":"claim","name":"Grid","receipt":{"serial":1,"mode":"intrinsic_ordinal","source_epoch":1,"order_epoch":1,"content_revision":1,"extent_epoch":1,"generation":view.stamp.generation,"revision":view.stamp.revision,"data_epoch":view.stamp.data_epoch,"start":1,"count":16,"session":1,"attachment":1,"activation":1,"viewport_epoch":1,"input_epoch":2,"focus_epoch":1,"frame":2}}).to_string();
        assert_eq!(invoke(&mut h,&forged),STALE);let retire=serde_json::json!({"op":"retire_at","name":"Grid","expected":expected}).to_string();assert_eq!(invoke(&mut h,&retire),crate::OK);
        assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,query.as_ptr(),query.len() as u32,std::ptr::null_mut(),0,&mut required)},STALE);
        assert_eq!(calls.load(std::sync::atomic::Ordering::Relaxed),0,"no headless source event");
    }
    #[cfg(not(all(windows,target_pointer_width="64")))]
    #[test]
    fn public_owner_window_unsupported_platform_is_inert(){
        let mut h=Box::new(RuneHost::start(None,std::ptr::null_mut()).unwrap());
        let q=br#"{"op":"get","name":"Grid"}"#;let mut n=55u32;
        assert_eq!(unsafe{rune_bridge_owner_window_v1(&mut*h,q.as_ptr(),q.len() as u32,std::ptr::null_mut(),0,&mut n)},UNSUPPORTED);
        assert_eq!(n,55); // dispatch refusal does not write Get size
    }

}
