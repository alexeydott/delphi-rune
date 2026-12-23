// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Opt-in desktop benchmark meter. Ordinary Rune windows do not attach an observer.
//! Reports Rune-completed Drawn frames and witnessed render tier, not physical scanout.
use super::bench_backend::BackendTracker;
use super::WindowState;
use rune::App;
use std::cell::{Cell, RefCell};
use std::rc::Rc;

#[derive(Default)]
pub(super) struct Meter { drawn: Cell<u64>, physical_backend: RefCell<String> }
thread_local! { static ACTIVE: RefCell<Option<Rc<Meter>>> = const { RefCell::new(None) }; }

pub(super) struct Session(pub(super) Rc<Meter>);
impl Session {
    pub(super) fn begin(root_name: &str) -> Option<Self> {
        (root_name == "RuneAnimationBridge"
            && std::env::var_os("RUNE_ANIMATION_BENCH_V1").as_deref()==Some(std::ffi::OsStr::new("1")))
            .then(|| {
                let v=Rc::new(Meter::default());
                ACTIVE.with(|a| *a.borrow_mut()=Some(v.clone()));
                Self(v)
            })
    }
}
impl Drop for Session {
    fn drop(&mut self) { ACTIVE.with(|a| {a.borrow_mut().take();}); }
}
impl Meter {
    pub(super) fn backend(&self, value: &str) { self.physical_backend.replace(value.to_owned()); }
    pub(super) fn draw(&self) { self.drawn.set(self.drawn.get().saturating_add(1)); }
    pub(super) fn observe(self: &Rc<Self>, app:App<WindowState>) -> App<WindowState> {
        let v=self.clone();
        let h=app.handle();
        let mut b=BackendTracker::default();
        app.on_frame_drawn(move |rt| {
            if let Some(desc)=b.observe(rt.render_tier(), ||h.gpu_adapter_info()
                .filter(|a|!a.name.trim().is_empty()).map(|a|format!("{:?} {}",a.backend,a.name))) {
                v.backend(&desc);
            }
            v.draw();
        })
    }
}

/// Read the active benchmark meter on the window's owning thread only.
/// Inputs must designate writable, non-aliasing C objects and `cap` writable bytes.
/// Returns 0 on success; 1 before/after the session or on a foreign thread; -1 invalid
/// pointer, -8 buffer too small (`needed` includes the NUL; retry is safe).
/// Drawn is a Rune render receipt, not a physical display-present counter.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_animation_bench_stats_v1(
    drawn:*mut u64, backend:*mut u8, cap:u32, needed:*mut u32,
) -> i32 {
    if drawn.is_null() || needed.is_null() || (cap>0 && backend.is_null()) {return -1}
    ACTIVE.with(|a| {
        let v=a.borrow();
        let Some(m)=v.as_ref() else { return 1 };
        let s=m.physical_backend.borrow();
        let name=if s.is_empty() {"Unknown"} else {s.as_str()};
        let Some(n)=name.len().checked_add(1).and_then(|n|u32::try_from(n).ok()) else {return -8};
        // SAFETY: validated non-null; fixed-size outputs are caller-owned by contract.
        unsafe {*drawn=m.drawn.get(); *needed=n;}
        if cap<n {return -8}
        // SAFETY: buffer capacity includes all UTF-8 bytes and the trailing NUL.
        unsafe {std::ptr::copy_nonoverlapping(name.as_ptr(),backend,name.len());*backend.add(name.len())=0;}
        0
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn foreign_thread_and_after_close_never_fabricate_stats() {
        fn inactive() {
            let (mut drawn, mut needed, mut bytes) = (987u64, 678u32, [0x55u8; 64]);
            let result = unsafe {
                rune_bridge_animation_bench_stats_v1(&mut drawn, bytes.as_mut_ptr(), 64, &mut needed)
            };
            assert_eq!(result, crate::NO_CALLBACK);
            assert_eq!((drawn, needed, bytes), (987, 678, [0x55; 64]));
        }
        let m = Rc::new(Meter::default());
        let session = Session(m.clone());
        ACTIVE.with(|a| *a.borrow_mut() = Some(m));
        std::thread::spawn(inactive).join().unwrap();
        drop(session);
        inactive();
    }
    #[test] fn observed_only_and_size_is_bytes() {
        let mut n=0;let mut total=0;let mut b=[0_u8;64];
        unsafe {assert_eq!(rune_bridge_animation_bench_stats_v1(&mut total,b.as_mut_ptr(),64,&mut n),1);}
        let m=Rc::new(Meter::default());let _scope=Session(m.clone());
        ACTIVE.with(|a| *a.borrow_mut()=Some(m.clone()));m.backend("HardwareGpu Dx12 Тест");m.draw();m.draw();
        unsafe {
            assert_eq!(rune_bridge_animation_bench_stats_v1(&mut total,std::ptr::null_mut(),0,&mut n),-8);
            assert_eq!(n as usize,"HardwareGpu Dx12 Тест".len()+1);
            assert_eq!(rune_bridge_animation_bench_stats_v1(&mut total,b.as_mut_ptr(),64,&mut n),0);
        }
        assert_eq!(total,2);assert_eq!(&b[..n as usize-1],"HardwareGpu Dx12 Тест".as_bytes());assert_eq!(b[n as usize-1],0);
    }
}
