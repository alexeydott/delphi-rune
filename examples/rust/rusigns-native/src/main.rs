// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#![cfg_attr(not(test), windows_subsystem = "windows")]
mod appearance;
mod catalog;
mod meter;
mod oracle;
mod view;
use rune::{AppSpec, CpuFirst};
use std::{ffi::OsString, path::PathBuf};
struct Options {
    renderer: CpuFirst,
    verify: Option<PathBuf>,
    trace: Option<PathBuf>,
}
impl Options {
    fn parse(args: impl IntoIterator<Item = OsString>) -> Result<Self, String> {
        let mut o = Self {
            renderer: CpuFirst::Only,
            verify: None,
            trace: None,
        };
        let mut args = args.into_iter();
        let mut mode = false;
        while let Some(a) = args.next() {
            match a.to_str() {
                Some("--auto" | "--cpu" | "--gpu") if !mode => {
                    mode = true;
                    o.renderer = match a.to_str() {
                        Some("--auto") => CpuFirst::Auto,
                        Some("--gpu") => CpuFirst::Off,
                        _ => CpuFirst::Only,
                    };
                }
                Some("--verify-font") if o.verify.is_none() => {
                    o.verify = Some(PathBuf::from(
                        args.next()
                            .ok_or("--verify-font requires a NEW output directory")?,
                    ))
                }
                Some("--trace") if o.trace.is_none() => {
                    o.trace = Some(PathBuf::from(
                        args.next().ok_or("--trace requires a NEW CSV path")?,
                    ))
                }
                _ => return Err(format!("Unexpected or repeated argument: {a:?}")),
            }
        }
        if o.verify.is_some() && (o.trace.is_some() || mode) {
            return Err("Do not combine --verify-font with GUI options".into());
        }
        Ok(o)
    }
}
fn run() -> Result<(), String> {
    let opts = Options::parse(std::env::args_os().skip(1))?;
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let c = catalog::load(exe.parent().ok_or("Unknown executable directory")?)?;
    if let Some(dir) = opts.verify {
        return oracle::verify(&c, &dir);
    }
    let trace = opts
        .trace
        .map(|p| {
            std::fs::File::create_new(&p)
                .map_err(|e| format!("New trace path {} required: {e}", p.display()))
        })
        .transpose()?;
    let meter = meter::Meter::new(trace.is_some());
    let scene = view::Ui::new(c, meter.clone());
    let mut spec = AppSpec::without_init(meter::TITLE, (1040., 730.), view::view);
    spec.min_size = Some((640., 420.));
    spec.poll = Some(|s, _, tx| {
        s.meter.poll(tx);
        false
    });
    rune::orderly_exit();
    let app = spec
        .with_state(scene)
        .args([])
        .cpu_first(opts.renderer)
        .tab_visits_controls(true);
    let result = meter
        .attach(app)
        .try_run()
        .map_err(|e| format!("Rune: {e}"));
    if let Some(f) = trace {
        meter.finish(f).map_err(|e| e.to_string())?;
    }
    result
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        if std::env::args_os().len() == 1 {
            use windows_sys::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONERROR};
            let msg = e.encode_utf16().chain([0]).collect::<Vec<_>>();
            let title = "Road Signs - Native Rune"
                .encode_utf16()
                .chain([0])
                .collect::<Vec<_>>();
            unsafe {
                MessageBoxW(
                    std::ptr::null_mut(),
                    msg.as_ptr(),
                    title.as_ptr(),
                    MB_ICONERROR,
                );
            }
        }
        std::process::exit(1)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn no_silent_duplicate_or_mixed_cli() {
        let parse = |args: &[&str]| Options::parse(args.iter().map(OsString::from));
        assert!(parse(&["--auto", "--cpu"]).is_err());
        assert!(parse(&["--verify-font", "x", "--trace", "y"]).is_err());
        assert!(parse(&["--verify-font"]).is_err());
        assert!(parse(&["--cpu"]).is_ok());
        assert!(matches!(parse(&["--gpu"]).unwrap().renderer, CpuFirst::Off));
        assert!(parse(&["--gpu", "--auto"]).is_err());
    }
}
