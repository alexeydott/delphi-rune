// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in bounded *passive* external owner-tree publication. No source action
//! receipt, callback, dataset or foreign pointer is submitted to the worker.
use crate::{Code, RuneHost, BAD_ARGUMENT, BAD_UTF8, BUFFER_SHORT, BUSY, HOST_ERROR,
    MAX_INPUT_BYTES, OUT_OF_RANGE};
use crate::host::BufferedTreePublication;
use std::{ffi::c_char, mem::{align_of, size_of}, ops::Range};

fn range(address: usize, len: usize) -> Result<Range<usize>, Code> {
    if address == 0 || len > isize::MAX as usize { return Err(BAD_ARGUMENT); }
    Ok(address..address.checked_add(len).ok_or(BAD_ARGUMENT)?)
}
fn overlaps(a: &Range<usize>, b: &Range<usize>) -> bool {
    a.start < a.end && b.start < b.end && a.start < b.end && b.start < a.end
}
fn disjoint(ranges: &[Range<usize>]) -> Result<(), Code> {
    for (i,a) in ranges.iter().enumerate() {
        if ranges[..i].iter().any(|b|overlaps(a,b)) { return Err(BAD_ARGUMENT); }
    }
    Ok(())
}

/// The C contract requires readable, bounded NUL-terminated input. Check
/// arithmetic before reading; never scan beyond the stated input limit.
unsafe fn input_range(p: *const c_char, forbidden:&[Range<usize>]) -> Result<Range<usize>, Code> {
    let start=p as usize;
    let scan=range(start, MAX_INPUT_BYTES + 1)?;
    // The caller promises readable input, but an input/output alias can
    // otherwise lead the scanner into uninitialized writable storage.
    // Stop BEFORE the nearest known forbidden byte, not after reading it.
    let mut end=scan.end;
    for r in forbidden {
        if r.start>=r.end {continue}
        if r.start<=start&&start<r.end{return Err(BAD_ARGUMENT)}
        if r.start>start&&r.start<end{end=r.start}
    }
    for n in 0..end-start {
        if unsafe { p.add(n).read() } == 0 { return range(p as usize, n + 1); }
    }
    Err(if end<scan.end{BAD_ARGUMENT}else{OUT_OF_RANGE})
}

struct Output {
    buffer: *mut c_char,
    capacity: usize,
    required: *mut u32,
}

impl Output {
    // Validate ALL alias/range contracts before touching any output, including
    // a caller-supplied aligned `required` that aliases an input or host.
    unsafe fn preflight(host:*mut RuneHost, name:*const c_char,
        patch:Option<*const c_char>, buffer:*mut c_char, capacity:u32, required:*mut u32)
        -> Result<(Self,String,Option<String>),Code>
    {
        if host.is_null() || (host as usize)%align_of::<RuneHost>()!=0 || required.is_null() ||
            (required as usize)%align_of::<u32>()!=0 || (buffer.is_null()&&capacity!=0) {
            return Err(BAD_ARGUMENT);
        }
        let capacity=capacity as usize;
        if capacity>MAX_INPUT_BYTES { return Err(OUT_OF_RANGE); }
        let host_range=range(host as usize,size_of::<RuneHost>())?;
        let required_range=range(required as usize,size_of::<u32>())?;
        let mut ranges=vec![host_range,required_range];
        if !buffer.is_null() { ranges.push(range(buffer as usize,capacity)?); }
        // Check output vs host and each other BEFORE reading input ranges.
        disjoint(&ranges)?;
        // Name scan must also stop at the other input's known start. Then
        // scan patch with the full exact name range forbidden, covering both
        // input orders without reading any known conflicting byte.
        let patch_start=match patch{Some(p)=>Some(range(p as usize,1)?),None=>None};
        if let Some(r)=patch_start.as_ref(){ranges.push(r.clone());disjoint(&ranges)?;}
        let nr=unsafe{input_range(name,&ranges)?};
        if patch_start.is_some(){ranges.pop();}
        ranges.push(nr.clone());
        let pr=match patch { Some(p)=>{let r=unsafe{input_range(p,&ranges)?};ranges.push(r.clone());Some(r)}, None=>None };
        disjoint(&ranges)?;
        // All ranges exact and disjoint. Copy owned strings before the worker;
        // no borrowed C memory, output buffers or raw pointer crosses FIFO.
        unsafe{required.write(0)};
        let id=unsafe{owned(name,&nr)?};
        if id.is_empty(){return Err(BAD_ARGUMENT)}
        let wire=match (patch,pr){(Some(p),Some(r))=>Some(unsafe{owned(p,&r)?}),_=>None};
        Ok((Self{buffer,capacity,required},id,wire))
    }
    fn need(&self,n:usize)->Result<(),Code>{
        // Worker bounded encoding includes NUL. A violation is an internal
        // unknown-effect error, NOT a known-no-effect buffer short.
        if n==0||n>MAX_INPUT_BYTES{return Err(HOST_ERROR)}
        unsafe{self.required.write(n as u32)};
        Ok(())
    }
    fn get(&self,bytes:Vec<u8>)->Result<(),Code>{
        if bytes.last()!=Some(&0){return Err(HOST_ERROR)}
        self.need(bytes.len())?;
        if self.buffer.is_null(){return Ok(())}
        if self.capacity<bytes.len(){return Err(BUFFER_SHORT)}
        unsafe{std::ptr::copy_nonoverlapping(bytes.as_ptr(),self.buffer.cast(),bytes.len())};
        Ok(())
    }
    fn patch(&self,result:BufferedTreePublication)->Result<(),Code>{
        match result {
            BufferedTreePublication::Short{required}=>{self.need(required)?;Err(BUFFER_SHORT)}
            BufferedTreePublication::Accepted{bytes}=>{
                // Worker accepted only after exact pre-encoding/capacity
                // proof. No new allocation, source call or serialization.
                if self.buffer.is_null()||bytes.last()!=Some(&0)||self.capacity<bytes.len(){return Err(HOST_ERROR)}
                self.need(bytes.len())?;
                unsafe{std::ptr::copy_nonoverlapping(bytes.as_ptr(),self.buffer.cast(),bytes.len())};Ok(())
            }
        }
    }
}
unsafe fn owned(p:*const c_char,r:&Range<usize>)->Result<String,Code>{
    let bytes=unsafe{std::slice::from_raw_parts(p.cast::<u8>(),r.end-r.start-1)};
    std::str::from_utf8(bytes).map(str::to_owned).map_err(|_|BAD_UTF8)
}

/// Read one exact external passive tree. A nil/zero query returns the
/// NUL-inclusive required size, no source action or model mutation.
/// # Safety
/// Live host, immutable readable NUL-terminated name (at most 16 MiB bytes),
/// aligned writable required, optional distinct writable output <=16 MiB;
/// all ranges including opaque host memory must be disjoint and valid for call.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_owner_tree_get_v1(host:*mut RuneHost,name:*const c_char,
    buffer:*mut c_char,capacity:u32,required:*mut u32)->Code {
    crate::call(||{
        let (out,id,_)=unsafe{Output::preflight(host,name,None,buffer,capacity,required)?};
        let h=unsafe{crate::host_ref(host)?};
        out.get(h.owner_tree_get_bytes(id)?)
    })
}

/// Install, exact CAS replace or complete one issued page. Nil/zero or short
/// returns BUFFER_SHORT without mutation, even for Install. Required is
/// NUL-inclusive. OK returns committed version and the full ordered current
/// and retired page receipt arrays from the exact worker transaction.
/// # Safety
/// Same live/disjoint caller memory contract as get, plus immutable readable
/// NUL-terminated patch <=16 MiB. No source publication from native callback.
/// The caller owns an exact registry of issued jobs and retires that registry
/// on accepted/unknown response failure, tree replacement, detach or destroy.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_owner_tree_patch_v1(host:*mut RuneHost,name:*const c_char,
    patch:*const c_char,buffer:*mut c_char,capacity:u32,required:*mut u32)->Code {
    crate::call(||{
        let (out,id,wire)=unsafe{Output::preflight(host,name,Some(patch),buffer,capacity,required)?};
        if crate::host::in_callback(){return Err(BUSY)}
        let h=unsafe{crate::host_ref(host)?};
        out.patch(h.owner_tree_patch_bytes(id,wire.ok_or(BAD_ARGUMENT)?,out.capacity)?)
    })
}

#[cfg(test)]
#[path="owner_tree_wire_tests.rs"]
mod tests;
