# Rune Compare (independent Win64 comparison)

Source applications: [native Rune](../../examples/rust/rune-compare-native/), [Delphi bridge](../../examples/pascal/RuneCompareBridge/) and [FMX](../../examples/pascal/RuneCompareFmx/). The harness stays in this directory.

This benchmark is deliberately separate from RuneRenderStress. The latter is
a virtualized renderer-switch/regression stand, not an independent comparison
of Delphi FMX, the ordinary Rune Bridge, and native Rune.

## Interactive startup

Double-click any of the three executables for the same Auto/labels scene. Rune Auto prefers a hardware adapter with CPU fallback; FMX Auto leaves the toolkit's canvas selection unchanged. Record the observed backend, not just the requested option.
Click Start load (or pass --load) to cycle the four update sizes continuously.
The title reports actual backend, completed FPS and p95 frame interval;
stop the load to return to idle. The values are frame completion cadence,
not GPU execution duration or physical monitor presentation. No trace
means interactive mode: no trace files are created. --cpu, --gpu and --auto
select the startup backend, and --profile tiles selects the equal-area scene.
Explicit --trace ABS_NEW.csv selects the strict externally driven benchmark:
the interactive load button and metric observer are disabled, and --load is
rejected because the driver supplies the workload.

## Implementations / invariant

* RuneCompareFmx.exe: Delphi owns 800 actual FMX labels plus the controls; no
  Rune module is loaded. It paints through an actual FMX canvas.
* RuneCompareBridge.exe: Delphi owns the same state and FMX-authored blueprint,
  uses the normal bridge DLL, serializes and loads the tree once, dispatches
  actual button events and pushes changed texts through the regular API.
  The test-enabled DLL only observes the ordinary window path; the animation
  or workload is not implemented inside the bridge.
* RuneCompareNative.exe: Rust app directly uses Rune AppSpec / El, no RuneHost,
  Delphi, FMX projection, JSON tree, or bridge crate.

Windows client: 960 × 600 logical units at the actual monitor DPI, dark
background, Step at (20,16,112,40), decimal BenchSeq marker at (150,16),
BenchScroll left20/top80/right20/bottom40, content 40 rows × 20 columns,
cells (10+44*c,24*r,40,20), initially 400 visible. Labels profile: private Inter-Regular at 11 DIP, text A0000..A0799,
toggle A/B for the first 1 / 4 / 40 / 400 cells cyclically. The Seq marker
is committed after the workload changes. This is the fraction of target
controls in the initial viewport, NOT the literal dirty pixel area.
Text rasterization and UI component implementation differ by backend;
compare actual shape/visibility/geometry and report any font mismatch.
Rune and the ordinary bridge use real overflow-only Rune Kit scrollbars, with the original viewport geometry preserved.
The separate visual oracle tests changed cells in settled client screenshots,
never inside a timed interval.

## Measurement boundaries

All clocks use Win32 QPC ticks, with explicit QPC frequency. Rune events with
an Instant clock are calibrated against QPC and converted in the same process.
App operations are recorded in causal order; a frame is tagged by the marker
in the state actually used for its view (not by the latest request).
An unmatched marker is not assigned the next arbitrary redraw. Intermediate
frames, skipped draws and coalesced requests are separate counters. The
instrumentation buffers records and writes after the run. A failed or
truncated trace is not a successful measurement.

* Build: record source model, actual control/tree creation, serialization,
  load/prepare separately when the path has those stages. First encoded or
  painted frame is another boundary and not a measure of display.
* Update: actual application work and transport/API calls; count calls and
  changed targets. Record request-to-apply and request-to-completed frame
  (stage named); not input-to-photon. Changes and events must really traverse
  the DLL in the bridge case. Pure Rune must not link the bridge.
* Frame timing: separate FMX painted and Rune encoded/drawn. Do not equate
  GPU command submission to GPU execution or display. Mark unsupported
  presented/displayed measurements unavailable.
* Resize and scroll: confirm actual physical sizes, DPI, and visible position/
  viewport in the trace. If scroll position differs by backend, do not rank
  it as an equal workload. Capture screenshots only in separate witness runs.
* Sample process private commit/working set and CPU time per phase; report
  p50/p95/p99 and samples per phase. Backend is an actual runtime observation,
  not a requested mode. FMX actual canvas and device, Rune actual CPU/GPU
  adapter plus driver. Do not equate FMX to software CPU merely because
  it never loads Rune.
* Repeated trials: warmup then fixed input pacing, separate idle and resizing/
  scrolling, independent processes, balanced order, no other benchmark
  simultaneously. A private/inactive desktop, fallback mode or concurrent
  GPU work must be reported; as functional evidence only if appropriate.

This intentionally avoids a single winner by FPS. A valid comparison requires
matched visible counts, client pixel area, DPI, actual backend class, operation
requests, causal frame acknowledgments and separate measurement boundaries.
Pure Rune's no-bridge and FMX's no-Rune paths must be proven, not inferred from
an EXE filename. Renderer-specific paint optimizations may legitimately differ:
the point is measuring the entire independent path under the same known input.

## Build inputs and evidence

Pinned Rune upstream d2cf2fd99fc7b7307d5809ee8af0edaabce84461, the same source
and feature set for the two Rune paths, Rust 1.99.1 and Win64 MSVC static
CRT. Delphi RAD Studio 23.0. The comparison uses the common installed rune_bridge.dll with opt-in telemetry. Include Rune
MIT and Inter OFL notices with any binary distribution. Keep the existing
Rune GUI and Headless demos unchanged.

The runtime CSV, report JSON and binary/source hashes belong to the same trial.
A comparison report must state which modes were actually executed and any
unsupported or non-equivalent phases. Do not reuse the obsolete 64/49 FPS.

## Area profile

The separate `--profile tiles` uses an 880 × 480 DIP controlled region
fully covered by 400 visible solid 44 × 24 DIP rectangles at the top,
with no gaps, strokes, rounding or glyphs. Toggle #294562 and #39516C.
The 1 / 4 / 40 / 400-tile updates represent 0.25 / 1 / 10 / 100% of
that region, not of all window pixels. FMX uses retained visible/hidden
rectangle pairs and the bridge changes both visibility flags through its
normal batched API, no whole tree reload. Pure Rune paints directly.
`tile_oracle.py` checks actual changed output area and color using separate
settled captures. The renderer-reported damage region may be larger or
smaller; it is a separate diagnostic, measured by union/clipping, not
inferred from the number of tiles.
## Exact renderer source variant

The locally measured Rune executables were linked against the same warmed
Rune rlib from the pinned upstream plus the retained renderer-policy patch,
not an unpatched upstream build. `rune-live-render.patch` SHA-256:
`e81306b910c536dbe907529943b5fb802d7d15fd512960d801df7a7c46b62555`.
The native/bridge dependency feature fingerprint is recorded separately.
To reproduce this source variant, prepare a checkout of the exact upstream
commit, apply the retained patch, then use the canonical Windows build. The standard build-win64.ps1
prepares and validates the patched source, builds the shared DLL, and
build-rune-compare-win64.ps1 builds the native comparison against that same
source. It does not create a separate bridge DLL. The current version 0.5.0
is not byte-identical to the historical measured bridge; remeasure before
interpreting the new binary's latency.
The measured binary hashes in each trial identify the actual artifacts;
compiler/linker and source changes require remeasurement.