// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Optional native window entry point for the standalone Delphi stress demo.
use crate::{
    call, run_stress_window, string, Code, RuneHost, StressGrid, StressOptions, BAD_ARGUMENT,
    OUT_OF_RANGE,
};
use std::{ffi::c_char, path::PathBuf};

const AUTO: u32 = 1;
const LOAD: u32 = 2;

/// Protocol 2 uses an empty Scroll placeholder and viewport-only rendering.
#[no_mangle]
pub extern "C" fn rune_bridge_stress_protocol_version() -> u32 {
    2
}

fn options(rows: u32, cols: u32, flags: u32) -> Result<StressOptions, Code> {
    if flags & !(AUTO | LOAD) != 0 {
        return Err(BAD_ARGUMENT);
    }
    let grid = StressGrid::new(rows as usize, cols as usize).ok_or(OUT_OF_RANGE)?;
    Ok(StressOptions {
        grid,
        auto: flags & AUTO != 0,
        load: flags & LOAD != 0,
        trace: None,
    })
}

/// Run one stress-bridge native Rune window, blocking until it closes.
///
/// This optional symbol is exported only by builds with live-render-switch. The
/// caller loads the authored stress tree before opening the window. The declared
/// dimensions must agree with the tree; flags bit 0 selects Auto, bit 1 enables
/// continuous load. All other bits are rejected. The standard bridge API and
/// imports are unchanged.
///
/// # Safety
/// Same ownership and thread requirements as [crate::rune_bridge_run_window].
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_run_stress(
    host: *mut RuneHost,
    title_utf8: *const c_char,
    width: u32,
    height: u32,
    rows: u32,
    cols: u32,
    flags: u32,
) -> Code {
    unsafe {
        rune_bridge_run_stress_with_trace(
            host,
            title_utf8,
            width,
            height,
            rows,
            cols,
            flags,
            std::ptr::null(),
        )
    }
}

/// Run the native stress window and optionally write an exclusive UTF-8 CSV trace.
///
/// A null trace path disables collection. An empty trace path fails; a present
/// path names a new file, never overwriting an existing file or link. Relative
/// paths are interpreted relative to the launching process's current directory.
/// Opening an unavailable or existing trace path returns IO_ERROR.
///
/// # Safety
/// Same ownership and thread requirements as [crate::rune_bridge_run_window].
/// When non-null, the caller must keep the NUL-terminated trace path readable
/// for the call.
#[no_mangle]
pub unsafe extern "C" fn rune_bridge_run_stress_with_trace(
    host: *mut RuneHost,
    title_utf8: *const c_char,
    width: u32,
    height: u32,
    rows: u32,
    cols: u32,
    flags: u32,
    trace_utf8: *const c_char,
) -> Code {
    call(|| {
        if host.is_null() || title_utf8.is_null() {
            return Err(BAD_ARGUMENT);
        }
        let title = unsafe { string(title_utf8)? };
        let mut opts = options(rows, cols, flags)?;
        if !trace_utf8.is_null() {
            let path = unsafe { string(trace_utf8)? };
            if path.is_empty() {
                return Err(BAD_ARGUMENT);
            }
            opts.trace = Some(PathBuf::from(path));
        }
        let result = unsafe { run_stress_window(host, &title, width, height, opts) };
        if result == crate::OK {
            Ok(())
        } else {
            Err(result)
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ptr;

    #[test]
    fn rejects_inconsistent_v2_blueprints_without_starting_window_or_trace() {
        let _serial = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        use std::{ffi::CString, fs};

        let grid = StressGrid::default();
        let authored = crate::stress_fixture::stress_blueprint(grid, 1080, 680);
        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("not-created.csv");
        let trace = CString::new(path.to_str().unwrap()).unwrap();
        let trial = |tree: serde_json::Value, rows| {
            let host = crate::rune_host_create(None, ptr::null_mut());
            assert!(!host.is_null());
            let json = CString::new(tree.to_string()).unwrap();
            let load = unsafe { crate::rune_bridge_load_tree(host, json.as_ptr()) };
            let run = if load == crate::OK {
                unsafe {
                    rune_bridge_run_stress_with_trace(
                        host, c"Audit".as_ptr(), 1080, 680, rows, 48, 0, trace.as_ptr()
                    )
                }
            } else {
                load
            };
            assert_eq!(unsafe { crate::rune_host_destroy(host) }, crate::OK);
            assert_eq!(load, crate::OK);
            assert_eq!(run, crate::INVALID_SCHEMA);
            assert!(fs::symlink_metadata(&path).is_err());
        };

        trial(authored.clone(), 241);
        for id in ["StressLoad", "StressRendererAuto", "StressRowsMinus"] {
            let mut broken = authored.clone();
            broken["children"].as_array_mut().unwrap().retain(|child| child["name"] != id);
            trial(broken, 240);
        }
        let mut read_only = authored.clone();
        let field = read_only["children"].as_array_mut().unwrap().iter_mut()
            .find(|child| child["name"] == "StressRowsValue").unwrap();
        field["read_only"] = serde_json::json!(true);
        trial(read_only, 240);
    }

    #[test]
    fn trace_destination_error_reports_io_and_does_not_replace_contents() {
        let _serial = crate::host::WINDOW_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        use std::{ffi::CString, fs};

        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("existing.csv");
        fs::write(&path, "original trace").unwrap();
        let trace = CString::new(path.to_str().unwrap()).unwrap();
        let authored = crate::stress_fixture::stress_blueprint(StressGrid::default(), 1080, 680);
        let json = CString::new(authored.to_string()).unwrap();
        let host = crate::rune_host_create(None, ptr::null_mut());
        assert!(!host.is_null());
        let load = unsafe { crate::rune_bridge_load_tree(host, json.as_ptr()) };
        let run = if load == crate::OK {
            unsafe {
                rune_bridge_run_stress_with_trace(
                    host, c"Audit".as_ptr(), 1080, 680, 240, 48, 0, trace.as_ptr()
                )
            }
        } else {
            load
        };
        assert_eq!(unsafe { crate::rune_host_destroy(host) }, crate::OK);
        assert_eq!(load, crate::OK);
        assert_eq!(run, crate::IO_ERROR);
        assert_eq!(fs::read_to_string(path).unwrap(), "original trace");
    }

    #[test]
    fn validates_optional_stress_abi_before_window_creation() {
        let o = options(240, 48, AUTO | LOAD).unwrap();
        assert_eq!(o.grid.cells(), 11_520);
        assert!(o.auto && o.load && o.trace.is_none());
        assert_eq!(
            options(u32::MAX, u32::MAX, 0).unwrap().grid.cells(),
            18_446_744_065_119_617_025
        );
        assert_eq!(options(0, 48, 0).err(), Some(OUT_OF_RANGE));
        assert_eq!(options(240, 0, 0).err(), Some(OUT_OF_RANGE));
        assert_eq!(options(240, 48, 4).err(), Some(BAD_ARGUMENT));
        assert_eq!(
            unsafe {
                rune_bridge_run_stress(ptr::null_mut(), c"Stress".as_ptr(), 1080, 680, 240, 48, 0)
            },
            BAD_ARGUMENT,
        );
        let host = crate::rune_host_create(None, ptr::null_mut());
        assert!(!host.is_null());
        let res = unsafe { rune_bridge_run_stress(host, c"Stress".as_ptr(), 0, 680, 240, 48, 0) };
        assert_eq!(unsafe { crate::rune_host_destroy(host) }, crate::OK);
        assert_eq!(res, OUT_OF_RANGE);
    }
}
