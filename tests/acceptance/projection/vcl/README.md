# VCL → Rune responsive geometry acceptance (Windows)

The two oracles are independent. A compiled hidden VCL form reports actual stock control bounds in native pixels. A separate process loads the same trusted DFM through `LoadVclForm`, never shows it, and draws a standalone window using the real bridge. Windows Graphics Capture reads only that process's client area, not a desktop screenshot or the bridge's reference JSON. The harness compares each inferred connected fill region with its native counterpart; controls must use distinct components.

The scene contains two top panels, bottom/left/right/client panels, a nested client area, nonzero padding and docked margins, all nine supported undocked anchor combinations, and a real stretched edit. The edit receives Unicode before resize and after restore without refocusing; the authored VCL handler must receive exactly two edits. Cases: 840×560 → 960×494 → 764×640 → 840×560 DIP, at source layout DPI 96, 144 and 192. The actual monitor DPI is recorded separately. These are not physical monitor-change tests.

## Reproduce

1. Build `ResponsiveVcl.dproj` in Release/Win64 with Delphi RAD Studio 23.0 and the matching SDK. Default build path: `target/projection-qa/ResponsiveVcl/Win64/Release`. Use `RuneProjectionQaOutput` to choose a fresh output directory.
2. From an x64 Visual Studio developer prompt, build the ordinary comparison observer into a separate scratch directory: `benchmarks\rune-animation\build-wgc.cmd PATH_TO_CAPTURE_BUILD`.
3. Supply a current Python 3.11+ environment with Pillow, NumPy and SciPy and an interactive Windows desktop. Run:

```powershell
python -B tests/acceptance/projection/vcl/responsive-proof.py `
  --exe TARGET/ResponsiveVcl.exe --lib BUILD/rune_bridge.dll `
  --capture-dll CAPTURE/window_capture.dll --out FRESH_EVIDENCE_DIR
```

The source, library and capture must all be the intended x64 builds. The output directory must be new. No global keyboard input, physical cursor repositioning, focus bypass or monitor capture is used. Native geometry is queried via VCL client origins; screenshot segmentation is independent of the transported JSON. The capture helper starts a new WGC session in a short-lived observer for each image. The JSON receipt records hashes, actual physical extents, per-edge errors, unique component checks, focus persistence and normal closure.

A reference region must lie within two physical pixels of its native bounds at the tested 144-DPI monitor (one-pixel edit stroke and DIP rounding are expected); cross-size delta discrepancy must be ≤1 physical pixel. Exclusive controls must remain distinguishable. The native executable additionally rejects a stale unprepared layout, custom geometry callbacks, unsupported anchors/constraints and malformed, retired or disabled event targets; it checks successful and failed replacement plus explicit/fallback routing against the real bridge. Image results do not claim parity for over-constrained windows, toolkit-defined styles, or external subclass layout logic.

To check the shipped consumer as well, run `retail-layout.py` from this directory with the same `--lib`, `--capture-dll` and a fresh `--out`, and pass the built `RuneProjectionVcl.exe` as `--exe`. It captures the design-size frames in reference and default-responsive mode, measures the real edit and Apply button through resize and restore, then performs a genuine edit and Apply action. The default mode does not require any flags when running the app normally.

## Native behavior and document ownership

Build `ProjectionVclBehavior.dproj` (RAD Studio 23, Release/Win64), then run:

```powershell
python -B tests/acceptance/projection/vcl/verify-behavior.py `
  --exe TARGET/ProjectionVclBehavior.exe --lib BUILD/rune_bridge.dll `
  --out FRESH_EVIDENCE_DIR
```

This separate test does not need the WGC helper or use the real desktop. It checks VCL pre-input filters, focus and tab semantics, menus, source identity after same-name ancestor replacement, and diagnostics for unsupported controls without revealing text. Using an inactive test desktop and the exact installed bridge, it posts user close requests to its own Rune window. Native and controller vetoes must hold independently; a source destroyed inside its close query must veto that attempt but must not keep the next attempt open. The late-action case attaches `OnClose` after loading. The same live window must survive the first request and close normally after the unsupported action is removed, without invoking it. The stored JSON receipt distinguishes the hidden VCL source from the visible Rune window.
