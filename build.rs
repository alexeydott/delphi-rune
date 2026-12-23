// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use std::{env, fs, path::PathBuf, process::Command};

fn main() {
    // Make same-version staged checkouts distinct to Cargo. The input identity
    // stays in Cargo's OUT_DIR and is never part of DLL release metadata.
    println!("cargo:rerun-if-env-changed=RUNE_BRIDGE_BUILD_INPUT_ID");
    if let Ok(identity) = env::var("RUNE_BRIDGE_BUILD_INPUT_ID") {
        let out = PathBuf::from(env::var_os("OUT_DIR").expect("Cargo OUT_DIR"));
        fs::write(out.join("rune-bridge-build-input"), identity)
            .expect("write Cargo provenance receipt");
    }
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-changed=Cargo.toml");
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    assert_eq!(env::var("CARGO_CFG_TARGET_ENV").as_deref(), Ok("msvc"),
        "Windows bridge version resources require the MSVC target");
    let version = env::var("CARGO_PKG_VERSION").expect("Cargo version");
    let numbers: Vec<u16> = version.split('.').map(|s| s.parse()
        .expect("Use a three-part numeric bridge version (each part <= 65535)")).collect();
    assert_eq!(numbers.len(), 3, "Bridge version must have three numeric parts");
    let fixed = format!("{},{},{},0", numbers[0], numbers[1], numbers[2]);
    let rc = format!(r#"1 VERSIONINFO
FILEVERSION {fixed}
PRODUCTVERSION {fixed}
FILEFLAGSMASK 0x3fL
FILEFLAGS 0
FILEOS 0x40004L
FILETYPE 0x2L
FILESUBTYPE 0
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
      VALUE "FileDescription", "Rune FMX Bridge - Delphi and Free Pascal GUI bridge\0"
      VALUE "FileVersion", "{version}\0"
      VALUE "InternalName", "rune_bridge\0"
      VALUE "OriginalFilename", "rune_bridge.dll\0"
      VALUE "ProductName", "Rune FMX Bridge\0"
      VALUE "ProductVersion", "{version}\0"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x0409, 1200
  END
END
"#);
    let out = PathBuf::from(env::var_os("OUT_DIR").expect("Cargo OUT_DIR"));
    let input = out.join("rune_bridge.rc");
    let res = out.join("rune_bridge.res");
    fs::write(&input, rc).expect("Write generated DLL metadata");
    // The full path override avoids accidentally choosing unrelated tools in PATH.
    println!("cargo:rerun-if-env-changed=RUNE_RC");
    let compiler = env::var_os("RUNE_RC").unwrap_or_else(|| "rc.exe".into());
    let status = Command::new(compiler)
        .arg("/nologo").arg("/fo").arg(&res).arg(&input)
        .status().expect("Cannot launch Windows SDK resource compiler; set RUNE_RC to its full path");
    assert!(status.success(), "Windows DLL resource compilation failed: {status}");
    assert!(res.is_file(), "Missing compiled VERSIONINFO resource");
    println!("cargo:rustc-link-arg-cdylib={}", res.display());
}
