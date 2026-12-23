// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Separate native executable; it exercises the same bridge ABI and FMX layout model.
#![cfg_attr(all(target_os = "windows", not(test)), windows_subsystem = "windows")]
use rune_bridge::*;
#[cfg(target_os = "windows")]
use std::ffi::c_void;
use std::ffi::CString;
use std::ffi::OsString;
use std::io::Write;
use std::path::PathBuf;

const WIDTH: u32 = 1080;
const HEIGHT: u32 = 680;
struct Host(*mut RuneHost);
impl Drop for Host {
    fn drop(&mut self) {
        // This private owner is destroyed only after its blocking window call returns.
        let status = unsafe { rune_host_destroy(self.0) };
        if status != OK { eprintln!("RuneRenderStress: host is still active (destroy status {status})"); }
    }
}

// Do not allocate a console on an Explorer launch. Preserve redirected pipes or
// files, but attach to an existing shell console when those handles are absent.
#[cfg(target_os = "windows")]
fn attach_parent_console() {
    #[link(name = "kernel32")]
    extern "system" {
        fn GetStdHandle(which: u32) -> *mut c_void;
        fn SetStdHandle(which: u32, handle: *mut c_void) -> i32;
        fn AttachConsole(pid: u32) -> i32;
    }
    const ATTACH_PARENT_PROCESS: u32 = u32::MAX;
    let which = [(-11_i32) as u32, (-12_i32) as u32]; // STD_OUTPUT_HANDLE, STD_ERROR_HANDLE
    let valid = |h: *mut c_void| !h.is_null() && h as usize != usize::MAX;
    // SAFETY: this runs before any worker or standard I/O. GetStdHandle returns
    // borrowed process handles. We neither allocate a console nor close them.
    unsafe {
        let original = which.map(|s| GetStdHandle(s));
        if original.iter().any(|h| !valid(*h)) && AttachConsole(ATTACH_PARENT_PROCESS) != 0 {
            for (slot, h) in which.into_iter().zip(original) {
                if valid(h) {
                    SetStdHandle(slot, h);
                }
            }
        }
    }
}

fn parse_args(args: impl IntoIterator<Item = OsString>) -> Result<Option<(StressOptions, rune::CpuFirst)>, String> {
    let mut args = args.into_iter();
    let mut renderer = None;
    let mut rows = StressGrid::default().rows();
    let mut cols = StressGrid::default().cols();
    let mut load = false;
    let mut trace: Option<PathBuf> = None;
    while let Some(a) = args.next() {
        match a.to_str() {
            Some("--cpu" | "--gpu" | "--auto") => {
                if renderer.is_some() {
                    return Err("choose exactly one of --cpu, --gpu, --auto".into());
                }
                renderer = Some(match a.to_str() {
                    Some("--gpu") => rune::CpuFirst::Off,
                    Some("--auto") => rune::CpuFirst::Auto,
                    _ => rune::CpuFirst::Only,
                });
            }
            Some("--trace") => {
                if trace.is_some() {
                    return Err("--trace may be specified once".into());
                }
                trace = Some(
                    args.next()
                        .filter(|p| !p.is_empty() && !p.as_encoded_bytes().starts_with(b"-"))
                        .map(PathBuf::from)
                        .ok_or("--trace requires a file path (use ./--name for a leading dash)")?,
                );
            }
            Some("--rows") => {
                rows = args
                    .next()
                    .and_then(|n| n.into_string().ok())
                    .and_then(|n| n.parse().ok())
                    .filter(|n| (StressGrid::MIN_ROWS..=StressGrid::MAX_ROWS).contains(n))
                    .ok_or("--rows must be a positive whole number (1..4294967295)")?;
            }
            Some("--cols") => {
                cols = args
                    .next()
                    .and_then(|n| n.into_string().ok())
                    .and_then(|n| n.parse().ok())
                    .filter(|n| (StressGrid::MIN_COLS..=StressGrid::MAX_COLS).contains(n))
                    .ok_or("--cols must be a positive whole number (1..4294967295)")?;
            }
            Some("--load") => load = true,
            Some("--help" | "-h") => return Ok(None),
            _ => return Err(format!("unknown argument: {a:?}")),
        }
    }
    let grid = StressGrid::new(rows, cols).ok_or("invalid grid dimensions")?;
    let renderer = renderer.unwrap_or(rune::CpuFirst::Auto);
    Ok(Some((StressOptions {
        grid,
        auto: renderer == rune::CpuFirst::Auto,
        load,
        trace,
    }, renderer)))
}

fn main() -> Result<(), String> {
    #[cfg(target_os = "windows")]
    attach_parent_console();

    let Some((options, renderer)) = parse_args(std::env::args_os().skip(1))? else {
        println!("RuneRenderStress [--cpu | --gpu | --auto] [--rows N] [--cols N] [--load] [--trace NEW_FILE.csv]");
        println!("Default: Auto (GPU preferred), 240 rows x 48 columns; continuous load is off.");
        return Ok(());
    };
    let trace = options.trace.clone();
    // This is the standalone process's explicit startup choice, before it creates
    // threads. Runtime F6/F7 use the window-local queue, never the environment.
    std::env::set_var("RUNE_CPU_FIRST", match renderer {
        rune::CpuFirst::Off => "off",
        rune::CpuFirst::Auto => "auto",
        _ => "only",
    });
    if renderer == rune::CpuFirst::Only { std::env::remove_var("WGPU_ADAPTER_NAME"); }
    let host = Host(rune_host_create(None, std::ptr::null_mut()));
    if host.0.is_null() {
        return Err("could not create Rune host".into());
    }
    // Keep comparisons independent of the current desktop color scheme.
    let status = unsafe { rune_bridge_set_theme_v1(host.0, 2) };
    if status != OK {
        return Err(format!("set benchmark theme: {status}"));
    }
    let tree = CString::new(stress_blueprint(options.grid, WIDTH, HEIGHT).to_string())
        .map_err(|e| e.to_string())?;
    let status = unsafe { rune_bridge_load_tree(host.0, tree.as_ptr()) };
    if status != OK {
        return Err(format!("load tree: {status}"));
    }
    let status = unsafe { run_stress_window(host.0, STRESS_WINDOW_TITLE, WIDTH, HEIGHT, options) };
    if status != OK {
        return Err(format!("run window: {status}"));
    }
    if let Some(path) = trace {
        let mut file = std::fs::OpenOptions::new()
            .append(true)
            .open(path)
            .map_err(|e| e.to_string())?;
        for (name, _) in rune::marks::marks() {
            if name.starts_with("renderer.switch.")
                || matches!(
                    name,
                    "frame.first.cpu"
                        | "frame.first.gpu"
                        | "gpu.window.start"
                        | "gpu.window.failed"
                        | "gpu.window.handed"
                        | "gpu.window.software_deferred"
                        | "renderer.switch.cpu.presented"
                )
            {
                writeln!(file, "mark,{name}").map_err(|e| e.to_string())?;
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn trace_flag_never_consumes_the_next_flag_or_empty_path() {
        fn parse(args: &[&str]) -> Result<Option<(StressOptions, rune::CpuFirst)>, String> {
            parse_args(args.iter().map(OsString::from))
        }
        for args in [
            vec!["--trace"],
            vec!["--trace", ""],
            vec!["--trace", "--load"],
            vec!["--trace", "--help"],
            vec!["--trace", "one.csv", "--trace", "two.csv"],
        ] {
            assert!(
                parse(&args).err().unwrap().starts_with("--trace"),
                "{args:?}"
            );
        }
        let (cli, _) = parse(&["--trace", "./--load", "--load"]).unwrap().unwrap();
        assert_eq!(cli.trace.unwrap(), PathBuf::from("./--load"));
        assert!(cli.load);
    }

    #[test]
    fn renderer_flags_are_exclusive_and_gpu_is_direct() {
        let parse = |values: &[&str]| parse_args(values.iter().map(OsString::from));
        assert_eq!(parse(&[]).unwrap().unwrap().1, rune::CpuFirst::Auto);
        assert_eq!(parse(&["--gpu"]).unwrap().unwrap().1, rune::CpuFirst::Off);
        assert_eq!(parse(&["--auto"]).unwrap().unwrap().1, rune::CpuFirst::Auto);
        assert_eq!(parse(&["--cpu"]).unwrap().unwrap().1, rune::CpuFirst::Only);
        assert!(parse(&["--cpu", "--gpu"]).is_err());
    }
    #[test]
    fn both_bounds_load_through_bridge() {
        let h = Host(rune_host_create(None, std::ptr::null_mut()));
        assert!(!h.0.is_null());
        for grid in [
            StressGrid::new(1, 1).unwrap(),
            StressGrid::default(),
            StressGrid::new(4_800, 960).unwrap(),
            StressGrid::new(u32::MAX as usize, u32::MAX as usize).unwrap(),
        ] {
            let v = stress_blueprint(grid, WIDTH, HEIGHT);
            let grid_node = v["children"]
                .as_array()
                .unwrap()
                .iter()
                .find(|n| n["name"] == "Scroll")
                .unwrap();
            assert!(grid_node["children"].as_array().unwrap().is_empty());
            let tree = CString::new(v.to_string()).unwrap();
            assert_eq!(unsafe { rune_bridge_load_tree(h.0, tree.as_ptr()) }, OK);
        }
    }
}
