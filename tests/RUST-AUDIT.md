# Rust bridge audit, Windows x64

Reviewed the bridge ABI, state/worker, model, layout and both Rune rendering paths
with Serena 2.1 using the repository-pinned Rust 1.99.1 toolchain.

## Corrected

- All edit paths reserve revision `u64::MAX`. At `MAX-1` an operation that needs a
  newer revision returns `-6` without changing the draft; a same-revision reply and
  a fresh tree are still accepted. A local change is serialized before commit.
- Headless list previews clamp a retained scroll position after a list shrinks,
  so existing rows cannot disappear beyond the old viewport. Both axes have a
  pixel-output regression check.
- GUI and PNG now share exactly the same RGB/RGBA parser. Only `#RRGGBB` and
  `#RRGGBBAA` are accepted; a malformed optional value uses its default color.

The C ABI symbols, signatures, status numbers and existing JSON fields did not
change. Older ordinary inputs retain their behavior.

## Reproduce

With the project-local Rust toolchain installed by the Win64 build script:

```powershell
$env:RUSTUP_HOME = (Resolve-Path .\target\rustup-home).Path
$env:CARGO_HOME = (Resolve-Path .\target\cargo-home).Path
rustup run 1.99.1 cargo test --offline --locked --target x86_64-pc-windows-msvc
rustup run 1.99.1 cargo clippy --offline --locked --all-targets --target x86_64-pc-windows-msvc -- -D warnings
rustup run 1.99.1 cargo fmt --all -- --check
```

All 28 tests passed; Clippy and format checks passed. Fixed seeds
`273baf417c192e01`, `07d48a66e530f92b`, `b5c8620a3118ead7` exercise 288
rejected documents with same-host recovery, 768 edit/list/availability actions
checked against a reference machine, and 72 output-buffer cases. Assertions
include seed, step and mode. Separate checks cover worker error cleanup,
unchanged files after failed rendering, bounded dimensions, and actual PNG
decoding. All ABI pointers name valid accessible objects; this is not unsafe-
pointer testing, coverage-guided fuzzing, or proof of arbitrary upstream
Rune/Win32 behavior. The GUI acceptance probe is a separate check; this suite
does not exercise physical keyboard layouts, IME or the system clipboard.
