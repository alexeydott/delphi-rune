# Rune Render Stress (Win64)

Source applications: [Rust stress application](../../examples/rust/render-stress/) and [Pascal stress application](../../examples/pascal/RuneRenderStress/). The comparison harness stays here.

The commands below exercise **RuneRenderStressRust**, the Rust virtualized-grid application. It shares the bridge's layout and renderer-switch path but does not execute Delphi, load Atlas data or represent the independent native Rune benchmark. The separate **RuneRenderStress** Delphi executable can select FMX or Rune. Use [Rune Compare](../rune-compare/README.md) for a matched FMX/Bridge/Native workload. One Rust executable is used
for all renderer policies; it statically links the bridge and MSVC runtime. The
Win64 build includes precompiled Rune shaders. Headless PNG export remains on CPU. Field Atlas independently requests Auto for its video demo.

```powershell
./build-win64.ps1 -Gui
./build-render-stress-win64.ps1
.\build\win64\RuneRenderStressRust.exe --cpu
.\build\win64\RuneRenderStressRust.exe --auto --rows 120 --trace .\target\render-auto.csv
py -3.12 -B benchmarks\render-stress\compare.py --exe .\build\win64\RuneRenderStressRust.exe --out .\target\render-stress-runs --check-fallback
```

Run these commands from the repository root; the toolchain and build prerequisites are in the [Win64 development guide](../../docs/DEVELOPMENT.md#build-and-run-on-win64).
Auto (GPU preferred) is the default. Auto starts on CPU and prefers hardware DX12 when
available. The window title shows the requested mode; the trace shows the
actual renderer and GPU identity, including handovers. Trace paths must not
exist yet; closing the window flushes the trace. Spin the wheel over the rows
and resize the window. Use `--load` for sustained drawing or leave the scene idle, scroll and resize.
Set `--rows N` and `--cols N` independently to positive unsigned 32-bit
values. Defaults are 240 × 48. The logical grid is virtualized; only visible
rows and available horizontal pixel slots create work. Use `--cpu`, `--gpu`
or `--auto` to select a startup policy. The live switching shortcuts are
F6/F7; inspect the recorded tier/adapter rather than inferring it from the request.

The driver runs CPU/Auto/Auto/CPU on a private Win32 desktop without moving the
user's mouse or switching desktop. It confirms the DX12 backend when available
and checks that the viewport actually scrolls. A short run uses --short.
`--check-fallback` adds a separate unavailable-adapter smoke test; it is
not included in CPU/Auto timing. The comparison driver deliberately uses 120–240 rows; this is not an application limit. On fallback, an unset render tier is not evidence by itself: the test also requires the Rune first CPU-frame mark and no GPU handover or GPU frame.

- **Redraw p95** is Rune's UI-thread `Redraw` stage on `Drawn` frames.
  It is neither GPU execution time nor refresh interval.
- **Input response** is from a synthetic Win32 message to the next
  drawn completion, matched once and only before the next stimulus.
  Timing includes queueing and is not input-to-photon. The trace also
  records eligible platform presentation timestamps if reported; Windows
  CPU blits don't provide that clock.
- **Cadence** is the interval between consecutive drawn completions in
  the phase, including pauses between stimuli; do not convert it to FPS.
- **Memory** is per-process working set, peak working set and private
  committed bytes sampled outside timed phases. These are not VRAM.
- Synthetic resize uses real window size changes, not a held border drag.
  The standby interval is counted separately; unreported timer wakeups
  are not drawn frames. Compare only equivalent DPI, size and driver.
  Repeat on a visible desktop with scanout instrumentation if the
  actual presentation latency is a shipping requirement.

`frames.csv`, PNG witnesses, per-trial JSON and aggregate `report.json`
are kept under the selected output directory. To check the parser alone:
`py -3.12 -B benchmarks\render-stress\test_compare.py`.

