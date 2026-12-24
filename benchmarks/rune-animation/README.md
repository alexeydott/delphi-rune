# Animation benchmark (Windows)

Source applications: [native Rune](../../examples/rust/rune-animation-native/), [Delphi bridge](../../examples/pascal/RuneAnimationBridge/) and [FMX](../../examples/pascal/RuneAnimationFmx/). This directory contains the measurement harness and methodology.

Three independently launched demos animate the same opaque-to-translucent rectangle grid: **RuneAnimationFmx** uses real FMX rectangles and TFloatAnimation (no Rune DLL); **RuneAnimationBridge** drives the exported bridge from Delphi and animates the properties inside Rune; **RuneAnimationNative** uses Rune transitions directly. All three expose Start/Stop and support `--grid N` (20..160), `--count M` (1..N²; default all), in-window Grid −/+ and 1/10/100% controls, `--cpu|--gpu|--auto` (default Auto), `--load` and `--trace <new absolute CSV>`.

The client is 960×600 DIP. All N² rectangles are visible; with F=20/N the first M in row-major order travel 20·F DIP and fade from 1 to 0.35 in one second, then reverse. These percentages describe **active objects**, not physical dirty area. CPU and hardware GPU are separate cohorts. Rune Auto prefers a hardware adapter with CPU fallback; FMX Auto preserves the toolkit's canvas policy. Use the observed backend; the requested Auto option is not proof of acceleration.

## Run

From this directory, using 64-bit Python 3.11+ with Pillow (and NumPy for dense pixel witnesses) and the packaged executables and DLL from the same build:

```powershell
python -B -m unittest -v test_animation.py test_animation_counter.py test_animation_evidence.py

# Visual correctness only; no timing claim. This can run on a private desktop.
python -B run_animation.py run --bin <exe-dir> --bridge-dll <absolute-dll> --out <new-witness-dir> --purpose witness --desktop private --counts 4 --backends cpu

# Complete comparison: distinct witness and timing processes, three repeats per timing case.
# Build optional window_capture.dll with build-wgc.cmd <helper-dir> in an x64 VS developer prompt.
# --capture-dll is used only in the separate compositor witness process. GPU preference is not proof.
python -B run_animation.py run --bin <exe-dir> --bridge-dll <absolute-dll> --out <new-suite-dir> --desktop visible --foreground --purpose both --grid 20 80 160 --counts 1% 10% 100% --capture-dll <absolute-helper-DLL> --require-comparable

# A short timing diagnostic (never ranks as an independent three-mode result).
python -B run_animation.py run --bin <exe-dir> --out <new-timing-dir> --modes rune --counts 400 --backends gpu --desktop visible --foreground --purpose timing --repeats 1 --seconds 4

# Recompute from original QPC, resources, and (for witness trials) original client PNGs.
python -B run_animation.py report <single-trial-dir>
python -B animation_summary.py <suite-dir> --out <new-summary.csv> --replay
python -B animation_counter.py <single-timing-dir>
```

The runner can accept separate `--fmx-exe`, `--bridge-exe` and `--rune-exe` paths. It refuses to overwrite an existing output directory. To stop a long suite without terminating an active fixture, place an empty `STOP_AFTER_TRIAL` file in that suite's output directory; remaining cases are marked not launched. No global pointer movement, typing, forced focus reacquisition, or pictures of other windows.

## What the numbers mean

- **Correctness first.** A separate process captures the client before Start, through both directions, near real reversals and twice after Stop. All N² positions, colors and unselected cells are checked. The actual maximum pose is marked **unobserved** unless pixels approach the full scaled travel and opacity 0.35 before the measured reversal. Earliest visible change is an upper bound from capture, not a physical frame ID. PrintWindow witnesses are functional only. Strict comparison uses a different, visible process with optionally-built WGC, the original timestamp from Windows, the same foreground HWND/PID and all nine visibility probes. This is not physical scanout.
- **Completed stage, not display FPS.** FMX counts committed PaintRects; Rune counts Drawn/encoded callbacks. Frequency is completions divided by the full wall interval, with start/end stalls retained. Report separately the steady, bidirectional leg interiors and their p50/p95/p99 intervals, boundaries, actual timed submission, and Stop/reset costs. A persistent native loop has one real submission; additional legs are not invented. The graphically rendered frame, GPU fence, DWM present and physical scanout are not interchangeable. No physical drops or coalesced semantic updates are inferred from a long interval.
- **Resources and eligibility.** QPC, process CPU time/cycles, sampled working set/private bytes, actual backend/adapter, host-baseline CPU/GPU, foreground and nine points of client visibility are recorded. Idle phases bracket real active runs. A zero-resolution CPU delta is unknown, not zero CPU. An idle caption reporting zero is checked independently of actual idle rendering; use `animation_counter.py` to compare sampled title FPS to raw stage events.
- **No unsupported ranking.** Missing/mixed renderer or GPU identity, wrong geometry, missing reverse phase, inadequate stable coverage, missing resources, failed visual/terminal witness, unmatched binaries, visible interference, heavy background load, or too few independent repeats exclude a three-way comparison. Failing a performance criterion does not erase raw measurements or a separately verified functional result.

See [full methodology and CSV contract](METHODOLOGY.md).

## Scaled trials and exclusions

The apps' double-click default is a 20×20 grid; the driver accepts explicit
`--grid 20 80 160 --counts 1% 10% 100%` (or per-grid pairs, e.g.
`--grid 20 80 --counts 20:4 80:6400`). Dimensions and travel scale with 20/N,
not the client. A 160 grid contains 25,600 genuinely independent objects.
For every object the offline oracle checks the expected fully covered scanlines,
physical bounding box, fill/area, adjacent full-colour samples, motion and alpha.
At 160×160/96 DPI there are too few physical pixels and the verdict is unavailable,
not a pass. At 144 DPI all 25,600 actual cells still have to pass. Synthetic data
tests the oracle, not the apps. For WGC only, two fixed lower 8-DIP rounded
window corners are excluded outside all object lanes; raw PNGs and ink counts are preserved.

Timing requires real button Start and Stop matching their trace QPC and an idle
acknowledgement **before** WM_CLOSE. `--gui-timeout` bounds setup/acknowledgement
outside timing. During sampling, the driver subtracts the measured process's
CPU from whole-machine busy CPU. A duration-weighted p95 >30% or a continuous
500 ms above 30% excludes comparison; processor-group or missing counters
also fail closed. GPU utilisation is only a before/after baseline, not proof
that no competing GPU process ran during the measurement.

Three-way eligibility requires the same measured host and harness/driver hashes,
three independent process instances per mode, matching scene and physical DPI,
stable real backend/adapter, and a common blend model with a real pre-reversal
terminal pixel witness for **every** mode. A partial/private/unfocused witness,
or a stalled final half-second with continuing commands but no completions,
is diagnostic only. All raw aggregate FPS still include stalls.

## Optional fourth mode: FMX with Skia (Win64)

`RuneAnimationFmxSkia.exe` compiles the same Delphi scene and native `TFloatAnimation` tracks as `RuneAnimationFmx.exe`. It uses the genuine FMX Skia canvas; it is not a Rune renderer or a separately painted simulation. The ordinary FMX build does not reference Skia. Both applications use the same per-monitor V2 manifest, window size, controls and timings.

Use the Skia4Delphi Pascal API 7.3.0 source at revision `fce5db2ffcf547f597f5f0a6b2125d779d5598e3` (checkout with `core.autocrlf=false`) and independently obtain/build a compatible Skia4DelphiCanvas m151.0.1 Win64 runtime (`sk4d.dll` plus `build-info.json`; neither is shipped here). The build checks the six pinned Pascal source hashes, the runtime receipt fields `platform=win64`, `pascal_api=7.3.0`, `native_version=151.0.1`, `source_revision=e5e4933ea025f5e1b8a07d038e38869e205deb06`, and the DLL SHA-256. A compatible external source/runtime and a licensed RAD Studio 23.0 (Delphi 12) source installation are prerequisites; the optional script does not download them. Do not mix the older Delphi-bundled Skia DCUs with the newer native library. The optional build recompiles the relevant Delphi 12 support units in an isolated generated stage; it does not modify RAD Studio or redistribute those units. The external runtime is local-only and is not included in SDK releases. The optional build is not a hosted-CI dependency. Outputs stay under the dedicated ignored build directory or an explicitly requested independent directory outside this checkout.

```powershell
.\build-rune-animation-skia-win64.ps1 -SkiaSourceRoot '<pinned checkout>\Source' `
  -RuntimeDirectory '<Skia4DelphiCanvas>\runtime\win64'
```

`--cpu` selects Skia Raster. `--gpu` and `--auto` prefer native OpenGL; requested GPU is not proof that hardware was selected. The trace records the actual canvas and WGL adapter observed during painting, rejects mixed contexts and records the requested swap interval (0). The standalone executable and local `sk4d.dll` are placed in `build/animation-skia`, separate from the release package. Deliberately do not claim Linux FMX results from the Linux FPC/LCL runtime.

Build the WGC observer with `build-wgc.cmd` from an x64 Visual Studio developer command prompt. The current animation observer exposes an explicit ABI version; older same-name capture helpers are rejected before native calls. Each WGC witness runs in its own process, and stale pre-Stop or future-timestamp images are rejected without altering the compositor clock.

```powershell
python -B benchmarks/rune-animation/run_animation.py run --bin build/win64 `
  --fmx-skia-exe build/animation-skia/RuneAnimationFmxSkia.exe `
  --out build/animation-skia-comparison --modes fmx fmx_skia bridge rune `
  --backends cpu gpu --grid 40 80 --repeats 3 --foreground `
  --capture-dll '<absolute path to current window_capture.dll>'
```

The same strict four-mode qualification applies, including exact runtime hashes and independent visual witnesses. The original three-mode default is unchanged. Native WGL renderer names retain their raw suffix in trial evidence; the NVIDIA `/PCIe/SSE2` suffix alone is normalized for comparison with the same DXGI adapter. A failed foreground, visibility, load or pixel gate must be disclosed rather than treated as a valid ranking. The harness preserves raw local paths, host identifiers, screenshots and measurement metadata for provenance; keep the generated output private and do not commit it. Adapter name normalization matches marketing names, not a physical adapter identifier.

### Observed GPU visual limitation

With the tested m151/Win64 runtime and RTX 4060 Ti, FMX Skia OpenGL can produce overbright antialiased edge pixels on fractional-coordinate, small rectangles. The same pixels were observable before the window swap, not only in WGC. A standalone Skia draw on raster and native GL did not reproduce that artifact; the exact cause in the FMX/Skia integration is still open. Do not treat its GPU timing as proof of matching visual output until the independent visual gate passes. Skia Raster passed the functional witnesses at both 1,600 and 6,400 objects on that stand. **No fully qualified strict four-mode performance comparison has been established.** Published code is an experimental harness, not a validated speed ranking. A completed drawing stage is not physical display frequency; failed visual/environment gates must remain excluded. The underlying Skia GPU integration issue is unresolved, and no runtime binaries or private trial reports are included.
