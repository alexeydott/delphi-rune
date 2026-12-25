// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Exact public-shaped raw pointer/output and internal worker CAS tests. No
//! native GUI claim, data source, application or external work provider.
use super::*;
use crate::{UiNode,OK,STALE};
use std::{ffi::CString,ptr::{null_mut,null}};
use serde_json::{json,Value};

fn authored()->UiNode{
    let mut root:UiNode=serde_json::from_value(json!({"kind":"form","name":"Form","w":320,"h":240,"children":[
        {"kind":"tree","name":"Tree","x":4,"y":4,"w":280,"h":200,"data_nav":{"title":"Passive outline"}}]})).unwrap();
    root.prepare(&mut Default::default()).unwrap();root
}
fn host()->RuneHost{let h=RuneHost::start(None,null_mut()).unwrap();h.change(|s|s.try_replace_tree(authored())).unwrap();h}
fn snapshot(b:&str,a:&str)->Value{json!({"nodes":[
        {"key":"branch.b","parent":null,"label":"B","enabled":true,"has_children":true,"expanded":false,"children":{"state":"loading","request":b,"continuation":null}},
        {"key":"branch.a","parent":null,"label":"A","enabled":true,"has_children":true,"expanded":false,"children":{"state":"loading","request":a,"continuation":null}}
    ],"selection":"clear"})}
fn install()->CString{CString::new(json!({"op":"install","snapshot":snapshot("old.b","old.a")}).to_string()).unwrap()}
fn read(bytes:&[u8])->Value{assert_eq!(bytes.last(),Some(&0));serde_json::from_slice(&bytes[..bytes.len()-1]).unwrap()}
fn patch_raw(h:&mut RuneHost,p:&CString,bytes:&mut[u8],need:&mut u32)->Code{
    let name=CString::new("Tree").unwrap();
    let buffer=if bytes.is_empty(){null_mut()}else{bytes.as_mut_ptr().cast()};
    unsafe{rune_bridge_owner_tree_patch_v1(h,name.as_ptr(),p.as_ptr(),buffer,bytes.len() as u32,need)}
}
fn get_raw(h:&mut RuneHost,bytes:&mut[u8],need:&mut u32)->Code{
    let name=CString::new("Tree").unwrap();
    let buffer=if bytes.is_empty(){null_mut()}else{bytes.as_mut_ptr().cast()};
    unsafe{rune_bridge_owner_tree_get_v1(h,name.as_ptr(),buffer,bytes.len() as u32,need)}
}

#[test]
fn raw_alias_alignment_and_capacity_fail_before_install(){
    let mut h=host();let name=CString::new("Tree").unwrap();let p=install();
    let mut sentinel=0xAA55_F00Du32;let mut words=[0xA5A5_A5A5u32;16];
    let out=words.as_mut_ptr().cast::<c_char>();
    let cap=(words.len()*size_of::<u32>()) as u32;
    unsafe{
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),p.as_ptr(),out,cap,words.as_mut_ptr().add(2)),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_get_v1(&mut h,name.as_ptr(),out,cap,out.add(1).cast()),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),p.as_ptr(),null_mut(),1,&mut sentinel),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),p.as_ptr(),out,MAX_INPUT_BYTES as u32+1,&mut sentinel),OUT_OF_RANGE);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),p.as_ptr(),out,cap,null_mut()),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_get_v1(&mut h,null(),out,cap,&mut sentinel),BAD_ARGUMENT);
        // Deliberately overlapping exact input/output, with writable source
        // memory so the test is valid even if a regression writes it.
        let mut raw=p.as_bytes_with_nul().to_vec();let prior=raw.clone();let q=raw.as_mut_ptr().cast::<c_char>();
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),q,q,raw.len() as u32,&mut sentinel),BAD_ARGUMENT);
        assert_eq!(raw,prior);
        let mut name_words=[0u32;3];
        let nbytes=std::slice::from_raw_parts_mut(name_words.as_mut_ptr().cast::<u8>(),12);nbytes[..5].copy_from_slice(b"Tree\0");
        let original=name_words;
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name_words.as_ptr().cast(),p.as_ptr(),null_mut(),0,name_words.as_mut_ptr()),BAD_ARGUMENT);
        assert_eq!(name_words,original);
        let hp=&mut h as *mut RuneHost;
        assert_eq!(rune_bridge_owner_tree_patch_v1(hp,name.as_ptr(),p.as_ptr(),null_mut(),0,hp.cast()),BAD_ARGUMENT);
    }
    assert_eq!(sentinel,0xAA55_F00D);assert_eq!(words,[0xA5A5_A5A5;16]);
    assert!(h.owner_tree_get_bytes("Tree".into()).is_err());
    // Actual subsequent valid query proves the prior pointer faults did not
    // consume install or mutate the authored tree.
    assert_eq!(patch_raw(&mut h,&p,&mut[],&mut sentinel),BUFFER_SHORT);
    assert!(sentinel>1&&sentinel<=MAX_INPUT_BYTES as u32);
}

#[test]
fn scan_never_reads_first_known_forbidden_byte(){
    let mut h=host();let p=install();let name=CString::new("Tree").unwrap();
    let mut need=0xDEADBEEFu32;
    // Only prefix bytes are initialized. The writable output region is
    // deliberately NOT readable input, and must never be scanned for NUL.
    let mut memory=std::mem::MaybeUninit::<[u8;16]>::uninit();
    let ptr=memory.as_mut_ptr().cast::<u8>();
    unsafe{
        std::ptr::copy_nonoverlapping(b"Tre".as_ptr(),ptr,3);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,ptr.cast(),p.as_ptr(),ptr.add(3).cast(),13,&mut need),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,name.as_ptr(),ptr.cast(),ptr.add(3).cast(),13,&mut need),BAD_ARGUMENT);
        // No NUL before the other input's start. Both input orders reject
        // before stepping into the known conflicting range.
        let mut prefix=*b"TreX\0";let pp=prefix.as_mut_ptr().cast::<c_char>();
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,pp,pp.add(3),null_mut(),0,&mut need),BAD_ARGUMENT);
        assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,pp.add(3),pp,null_mut(),0,&mut need),BAD_ARGUMENT);
    }
    assert_eq!(need,0xDEADBEEF);
    // Required is aligned and initialized, but cannot be scanned as input.
    let mut count=[u32::from_ne_bytes(*b"Tree"),0x11223344];let q=count.as_mut_ptr();
    unsafe{assert_eq!(rune_bridge_owner_tree_patch_v1(&mut h,q.cast(),p.as_ptr(),null_mut(),0,q.add(1)),BAD_ARGUMENT)};
    assert_eq!(count[1],0x11223344);
    // The live opaque host range also terminates a name scan that begins
    // immediately before its storage, independently of host byte contents.
    #[repr(C)] struct PrefixHost{prefix:[u8;align_of::<RuneHost>()],host:RuneHost}
    let mut pair=PrefixHost{prefix:[b'X';align_of::<RuneHost>()],host:h};
    let hp=std::ptr::addr_of_mut!(pair.host);let np=std::ptr::addr_of!(pair.prefix).cast::<c_char>();
    assert_eq!(hp as usize-np as usize,pair.prefix.len());
    unsafe{assert_eq!(rune_bridge_owner_tree_patch_v1(hp,np,p.as_ptr(),null_mut(),0,&mut need),BAD_ARGUMENT)};
    assert_eq!(need,0xDEADBEEF);assert!(pair.host.owner_tree_get_bytes("Tree".into()).is_err());
}

#[test]
fn raw_short_is_known_no_effect_and_reads_full_ordered_publication(){
    let mut h=host();let p=install();let mut need=0;
    assert_eq!(patch_raw(&mut h,&p,&mut[],&mut need),BUFFER_SHORT);
    assert!(h.owner_tree_get_bytes("Tree".into()).is_err());
    let mut short=vec![0xCC;need as usize-1];
    let mut required2=0;
    // Generation reservations are allowed nonreused gaps; an Install probe
    // may cross a decimal width, so never assume identical exact size.
    assert_eq!(patch_raw(&mut h,&p,&mut short,&mut required2),BUFFER_SHORT);
    assert!(short.iter().all(|b|*b==0xCC));assert!(required2>=need);
    let mut out=vec![0xCC;MAX_INPUT_BYTES];
    assert_eq!(patch_raw(&mut h,&p,&mut out,&mut need),OK);
    let installed=read(&out[..need as usize]);
    assert_eq!(installed["version"]["revision"],1);assert_eq!(installed["current"].as_array().unwrap().len(),2);
    assert!(out[need as usize..].iter().all(|b|*b==0xCC));
    let mut state_need=0;assert_eq!(get_raw(&mut h,&mut[],&mut state_need),OK);
    let mut short_read=vec![0x69;state_need as usize-1];
    assert_eq!(get_raw(&mut h,&mut short_read,&mut state_need),BUFFER_SHORT);
    assert!(short_read.iter().all(|b|*b==0x69));
    let mut state=vec![0;state_need as usize];assert_eq!(get_raw(&mut h,&mut state,&mut state_need),OK);
    let state=read(&state[..state_need as usize]);
    assert_eq!(state["version"],installed["version"]);assert_eq!(state["pending"],installed["current"]);
    assert_eq!(state["scope"]["interactive"],false);
    let version=installed["version"].clone();
    let replace=CString::new(json!({"op":"replace","expected":version,"snapshot":snapshot("new.b","new.a")}).to_string()).unwrap();
    let before=h.owner_tree_get_bytes("Tree".into()).unwrap();
    assert_eq!(patch_raw(&mut h,&replace,&mut[],&mut need),BUFFER_SHORT);
    let mut short=vec![0x32;need as usize-1];assert_eq!(patch_raw(&mut h,&replace,&mut short,&mut need),BUFFER_SHORT);
    assert!(short.iter().all(|b|*b==0x32));assert_eq!(h.owner_tree_get_bytes("Tree".into()).unwrap(),before);
    let mut exact=vec![0;need as usize];assert_eq!(patch_raw(&mut h,&replace,&mut exact,&mut need),OK);
    let replaced=read(&exact);assert_eq!(replaced["retired"],installed["current"]);
    assert_eq!(replaced["current"][0]["parent"],"branch.b");assert_eq!(replaced["version"]["revision"],2);
    let mut unchanged=[0x41u8;128];need=123;
    assert_eq!(patch_raw(&mut h,&replace,&mut unchanged,&mut need),STALE);
    assert_eq!(need,0);assert!(unchanged.iter().all(|b|*b==0x41));
}
