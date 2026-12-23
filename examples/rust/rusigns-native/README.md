# RuneSignsNative (Win64)

The independent Rust/Rune edition of the road-sign specimen does not import the Delphi bridge DLL, create FMX controls, or project a JSON interface. The small JSON catalog is **data only**: it binds each of the 332 specimen codes to its direct Unicode private-use code point.

## Build and run

For an installed set of all three Windows specimens, use the [signs build and asset packager](../../../build-ru-signs-win64.ps1). To build or test only the standalone crate, run these commands from the repository root with its pinned Rust toolchain:

```powershell
cargo build --manifest-path examples/rust/rusigns-native/Cargo.toml --locked --release --target x86_64-pc-windows-msvc
cargo test --manifest-path examples/rust/rusigns-native/Cargo.toml --locked --release --target x86_64-pc-windows-msvc
```

Package the following files together; no global font installation is used. Assets resolve relative to the **executable**, not the working directory.

```
RuneSignsNative.exe
Inter-Regular.ttf
ru-signs-font/RuSignsFont-Regular.ttf
ru-signs-font/signs-catalog.json
```

CPU is the default. Choose exactly one of `--cpu`, `--auto` (CPU-first with opportunistic GPU handoff) and `--gpu` (open on Rune's GPU path, `CpuFirst::Off`). A software adapter is not proof of hardware acceleration. Rune may honor its own environment overrides; the caption reports the actual renderer.

## Controls

**System / Light / Dark** at the top right changes only this window. System follows the Windows appearance; an explicit choice updates the catalog, scrollbar and native window chrome without rebuilding either editor or clearing the filter, scroll positions or selected glyph. The active choice is disabled. User-interface text uses Inter, while RuSigns glyphs keep their authored outlines/colors on small fixed white plates, including in Dark. No font or system theme is installed or modified.

Type exact dotted codes separated by whitespace. Each accepted code is sent to Rune text shaping **literally** with OpenType `liga` enabled; the parallel reference sends its PUA character with `liga` disabled. Invalid tokens are reported separately and do not leave a stale valid preview. Each strip scrolls independently. Filter by code substring, click a gallery card to select its exact code, and use minus/plus to change the requested sign size. The gallery wraps on resize. Its scroll reaches the final sign. The compact preview caps its glyph size at 80 DIP; the gallery honors the 16–256 DIP setting. Ordinary UI uses packaged **Inter**; sign glyphs use **RuSignsFont Hybrid**. The font snapshot and all canonical code bindings are verified before process-local registration.

## Verification and title

* `RuneSignsNative.exe --verify-font ABSOLUTE_NEW_DIRECTORY` writes two PNG sheets and `result.json` using this executable's Rune CPU text atlas/rasterizer. The fixture has 332 nonempty distinct glyphs, 332 pixel-identical GSUB/PUA pairs at the fixed 36 DIP test size, 255 strongly chromatic glyphs with a pinned per-code signature, and eight differing true ligature-off negative controls. These are output checks for this font and renderer, not a general claim of arbitrary SVG font support.
* `RuneSignsNative.exe --cpu --trace ABSOLUTE_NEW.csv` records successful encoded `Drawn` callbacks and actual title samples. FPS is the number of such callbacks in the trailing second, **not monitor refresh, display scanout, or a busy-loop/timer estimate**. Title updates do not increment the cumulative count; at rest FPS settles at zero. Backend is observed from the actual runtime/adapter.
* `python -B examples/rust/rusigns-native/tests/window.py --exe ABSOLUTE_EXE --out ABSOLUTE_NEW_DIRECTORY` drives addressed input on an inactive Windows desktop, captures the actual client, and recomputes title samples from the callback trace. Requires the repository's `tests/acceptance` Win32 helpers and Python with Pillow, numpy, and OpenCV. The visual test targets the Windows 144-DPI fixture; CPU is default, optional `--auto` / `--gpu`.
* `python -B examples/rust/rusigns-native/tests/assets.py --exe ABSOLUTE_EXE --out ABSOLUTE_NEW_DIRECTORY` checks missing/corrupt fonts and swapped valid catalog bindings against the actual executable, without changing its original assets.

Pinned Rune revision: `d2cf2fd99fc7b7307d5809ee8af0edaabce84461`. Inter SHA-256: `40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82`. Sign font SHA-256: `236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12`.
