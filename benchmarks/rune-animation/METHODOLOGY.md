# Measuring animation: FMX, Rune Bridge and native Rune

Run three independent Windows processes, not three switches in one engine. The benchmark asks two different questions: **did the requested motion actually appear**, and **how many rendering stages completed per second**? A timer tick answers neither. The old 64-versus-49 FPS figures are not a baseline.

## One scene, three implementations

The client is 960 × 600 DIP; record its physical dimensions and DPI as measured by the driver. A grid of N² visible rectangles (N = 20…160) sits on a `#151A22` background. With f = 20/N, rectangle i starts at (30 + 44f × (i mod N), 90 + 24f × floor(i/N)); its size is 18f × 12f DIP and its fill is `#58B6C7`. The first M rectangles in row-major order travel horizontally by 20f DIP over one second as opacity changes from 1 to 0.35, then reverse. `--count M` accepts 1…N². The 1%, 10% and 100% presets select the proportion of **objects** moving, not the dirty pixel area. All three applications have Start, Stop and grid controls; measurement locks the configuration.

## Run a series

Use 64-bit Windows, Python 3.11+, Pillow, and NumPy for dense-grid pixel checks. Run the commands from `benchmarks/rune-animation`. The driver uses the Win32 helpers from `benchmarks/rune-compare/win_driver.py` and `tests/acceptance`. It sends mouse messages to its own new HWND, not global input. Choose a new output directory for each run. Supply the executable directory, or specify `--fmx-exe`, `--bridge-exe` and `--rune-exe` individually. For Bridge, supply the matching DLL built with the benchmark observer.

```powershell
python -B -m unittest -v test_animation.py test_animation_counter.py test_animation_evidence.py
python -B run_animation.py run --bin <exe-dir> --bridge-dll <absolute-dll> --out <new-suite-dir> --purpose both --desktop visible --foreground --grid 20 80 --counts 1% 10% 100% --capture-dll <absolute-window-capture-dll> --require-comparable
python -B run_animation.py report <trial-dir> --out <new-report.json>
```

The default suite runs CPU and GPU separately for all implementations and selected grid/load pairs, with one pixel-witness process and three timing processes per configuration. Use `--backends auto` to observe the backend Auto actually chose; Auto is not proof of a hardware GPU. A diagnostic run such as `--modes fmx --backends cpu --counts 4 --repeats 1 --seconds 3` does not qualify for a ranking. `--desktop private` without `--foreground` is for functional checks. In a visible run, `--foreground` requests focus for the new window once. If Windows denies it or the user switches away, the driver does not steal it back. Record the trial-order seed for replay. The apps also accept `--load`; the driver deliberately exercises the real Start and Stop controls.

## Verify movement separately from timing

1. Start a separate idle process. PrintWindow verifies the functional raster only. To qualify a comparison, capture that HWND with Windows Graphics Capture (WGC), preserving Windows' QPC timestamps, matching PID, foreground and nine-point visibility checks. The initial image must contain every rectangle at its defined position with the base fill and no extra pixels inside the scene region.
2. Activate Start through the window. Timestamp the beginning and end of raster acquisition; defer PNG compression until the run has finished. Collect early samples, at least three intervals per direction and a dense sequence around observed reversals. Check geometry, connected area, interior colour and baseline/displaced x for every moving **and** stationary object. Position and opacity must agree with the same phase; do not fit them independently.
3. Derive expected times from a real leg's submit-start/submit-end QPC interval, or an observed FMX `turn`. Use one bounded lag of up to 45 ms between raster work and capture, and a capture duration of at most 100 ms. Do not widen tolerances to rescue a slow renderer. A single blend model (sRGB code values or linear light) must explain every checked pixel during the entire trial, within raster tolerances. Strict comparison additionally requires a common model across modes.
4. Report two distinct intermediate positions on the first forward leg. Separately identify the closest confirmed frame to the actual reversal with x ≈ 20f and opacity ≈ 0.35 **before** the next submit/turn. Keep tolerances and the observed interval for every active cell. If capture missed the endpoint, record `terminal_before_reverse = null`: a scheduled pose is not a rendered one. The earliest independently captured change is an upper bound, not a physical first-frame timestamp. Two delayed samples after Stop must show all objects at their original positions.
5. Check for zero idle completions from delayed quiet intervals in the **timing process**. Equal static screenshots cannot rule out redundant draws; record them as idle completions if present.

At N = 20, 80 and 160, there are 400, 6,400 and 25,600 actual objects. For each cell the dense oracle checks fully covered scanlines, contour, total fill, adjacent interior pixels, displacement and opacity. A single missing active or static cell disqualifies the image. A 160 × 160 grid at 96 DPI is under-resolved; upscaling a screenshot does not replace real higher-DPI input. For WGC only, exclude the two lower 8 × 8 DIP rounded-window corners outside the object lanes. Report the excluded pixel count and retain the unmodified PNG.

## Measure completed work

Start a fresh process **without** captures. Warm both directions, stop, let the UI settle, and start again. Use a fixed QPC measurement window bracketed by the real Start and Stop.

- **Stage rate:** FMX counts successful scene paints at PaintRects completion; Rune/Bridge count completed Drawn/encoded stages. Compute `completed_stage_fps = completions in [a,b) / (b-a in seconds)`. Include stalls at both ends. Report pre-first/post-last gaps, sample count and nearest-rank p50/p95/p99 inter-completion intervals. The rate is not the inverse median interval; a p99 with fewer than 100 intervals is weak evidence. PaintRects, GPU completion, DWM present, VSync and physical scanout are different endpoints.
- **Steady legs:** exclude 100 ms on both sides of each **observed** submit/turn boundary in `stable_windows`; never join samples across a reversal. If AutoReverse does not expose turns, omit the stable metric. Report observed leg periods/drift, submission latency (or one persistent native-loop creation), explicit reset, skipped/unchanged attempts, view rebuilds, button-to-command and button-to-first-completion separately. A delay above 16.67 ms is diagnostic, not a count of physically missed frames. Leave physical drops and coalesced updates unknown without independent marker evidence.
- **Resources:** sample process times, cycle count, private bytes, working set and host CPU at about 5 Hz. Express CPU as average busy cores. An unresolved zero CPU-time delta is unknown, not 0% CPU; never turn cycles into seconds. Save pre/post CPU and GPU baselines outside timing. Subtract the measured process from host CPU during the interval. Duration-weighted p95 above 30%, or 500 consecutive ms above 30%, disqualifies comparison. Require suitable mean host CPU (≤30%) and pre/post GPU load (≤20%); GPU baselines do not prove absence of other GPU work during the interval.
- **Eligibility:** record one actual backend/adapter, physical client size and DPI throughout. Unknown or changing backends (including software-to-hardware promotion), device/surface recreation, a lost/obscured/minimized window, interfering background load, a different DLL, or missing phases exclude a ranking. Match the same host, driver/harness hashes, binaries, viewport, DPI, real adapter class **and identity**, blend model, visual endpoint witness, and equal timing durations. Require at least three independent timing processes per mode. An ambiguous identifier on a multi-GPU host is not an identity match. A final half-second without completions while commands continue is a stall, not movement. Even eligible results compare named engine stages, not physical screen FPS.

## Traces and replay

Use UTF-8, comma-separated CSV with standard quoting. Records are tagged:

```text
meta,protocol,rune-animation-1
meta,mode,fmx|bridge|rune
meta,requested,cpu|gpu|auto
meta,qpc_frequency,N
meta,grid,N
meta,total,N²
meta,count,M
backend,tick,SoftwareCpu|SoftwareGpu|HardwareGpu|Unknown,api,adapter
geometry,tick,width_px,height_px,dpi
event,tick,start|stop,run_id
control_origin,run_id,start|stop,tick,button|auto|close
leg,run_id,zero_based_leg,forward|reverse,submit_begin,submit_end,count
submission,run_id,begin,end,count,loop
turn,run_id,leg_id,forward|reverse,tick
reset,run_id,begin,end,count
frame,tick,painted|encoded,host_seq,run_id_or_0_idle
attempt,tick,skipped|unchanged,host_seq,run_id_or_0_idle
view,tick,run_id
```

`leg` and `submission` are alternatives. `turn`, `reset`, `view` and `attempt` are optional; never synthesize them from timer ticks. Prefer the final `app.csv`. A sidecar is valid only in the same QPC clock domain without double-counting events. Each trial retains `driver.json` with exact inputs, hashes, resource observations, geometry and visibility checks, plus the raw CSV. PNGs come only from the separate witness. The saved evidence supports offline replay without opening a window.

```powershell
python -B animation_summary.py <suite-dir> --out <new-summary.csv> --replay
python -B animation_counter.py <timing-trial-dir>
```

The summary has one row per process; blank does not mean zero. `--require-comparable` checks comparison eligibility separately from functional success. The title check uses observed non-client text and its QPC read interval without scheduling a redraw. For FMX/native, compare the rolling count against all possible raw completions in (T−1s,T] over the plausible publication interval. For Bridge, verify the consecutive cumulative Drawn counts and rounded ΔDrawn/Δt instead. Sparse sampling or a missed title transition is not proof of agreement. After Stop, verify both a zero title rate and silence in the raw trace. Require causal button events (not auto-start or close) and acknowledged idle **before** sending WM_CLOSE. Missing evidence remains unknown.
