# Managed Delphi animation acceptance

`AnimationProbe.dpr` is a console check of the public, typed Delphi/FPC API against a real bridge. Pass an absolute DLL or SO in dynamic mode. The probe verifies advancing/paused logical time, seek/resume, instant and rejected targets, no drift while paused, release to the legacy setter, and target removal. An optional second argument saves a PNG at exactly half progress. Use `legacy` instead with an original library without `rune_bridge_animation_v1`; existing imports and the old spring must work and the managed call must raise the typed unsupported error. Static mode uses the native library selected by the OS.

Example from the repository root in an environment configured for Delphi 23 Win64:

```powershell
$job = New-Item -ItemType Directory -Force target\animation-probe
$dcu = New-Item -ItemType Directory -Force (Join-Path $job.FullName 'dcu')
& dcc64 '-B' "-U$PWD\delphi" "-E$($job.FullName)" "-N0$($dcu.FullName)" "$PWD\tests\acceptance\animation\AnimationProbe.dpr"
& (Join-Path $job.FullName 'AnimationProbe.exe') (Resolve-Path build\win64\rune_bridge.dll).Path (Join-Path $job.FullName 'half.png')
```

Linux x86-64 (FPC 3.2.2+, glibc). The native client uses the same Unix thread/Unicode units and scoped IEEE trap mask as the standard FPC demo. The GUI check below starts its own Xvfb, sends real X11 pointer events, checks actual marker pixels/opacity and closes only its own window. It needs Python 3, `xvfb-run`, `xauth`, `xwininfo`, libX11 and libXtst; it does not exercise Wayland or a physical GPU.

```sh
out=$(mktemp -d)
mkdir -p "$out/units"
so=$(realpath build/linux-x64/librune_bridge.so)
fpc -B -Fudelphi -FU"$out/units" -FE"$out" tests/acceptance/animation/AnimationProbe.dpr
"$out/AnimationProbe" "$so" "$out/half.png"
fpc -B -Fudelphi -FU"$out/units" -FE"$out" tests/acceptance/animation/AnimationX11.lpr
python3 tests/acceptance/animation/linux_x11.py "$out/AnimationX11" "$so"
```

The `animation` Autopilot profile drives actual button presses in the ordinary presenter on a private Windows desktop. It verifies movement and no movement using independent client pixel samples, not the status line alone:

```powershell
py -3.12 -B tests/acceptance/autopilot/features/run.py build/win64 --profiles animation
```

Rust unit tests additionally advance a retained Rune runtime at deterministic instants, check the hit target really moved, test hidden/replaced controls, prove ticks do not mutate the bridge revision, and verify optional-ABI validation plus the idle fast path. Running them is not equivalent to a platform GUI acceptance test.

## Explicitly hidden Win64 HWND

This is a renderer regression, not a performance comparison. The probe creates only its own window on a private desktop, runs one 5.2-second motion/opacity command on each of 400 rectangles, and hides/shows that same window twice: once with ShowWindow, once with SetWindowPos. It distinguishes a hidden non-iconic HWND from minimize. Use a current Win64 DLL built with the private bench-telemetry frame observer; the trace, logical-state and pixel observations are distinct.

    python -B tests/acceptance/animation/bridge_explicit_hide.py --dll build/win64/rune_bridge.dll --renderer cpu --report target/explicit-hide-cpu.json
    python -B tests/acceptance/animation/bridge_explicit_hide.py --dll build/win64/rune_bridge.dll --renderer gpu --report target/explicit-hide-dx12.json

Use a new report path each time. The GPU run requires an identified hardware DX12 adapter; it will not silently accept fallback. Intersect process QPC frame receipts with the actual GUI-thread WM_WINDOWPOSCHANGED hide and show. Do not ignore a fixed grace period: a receipt in the hide callback or indistinguishable from an edge fails the run. The first restored encoded receipt must precede any manual sample. Then verify all 400 rectangles' visible offset and opacity, continued logical progress and final reset. An unobservable raster is not a pass. These are host encoded receipts and captured client pixels, not verified monitor scanout. Temporary app data is removed when the process exits.
