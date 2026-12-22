# Delphi / Rune Bridge animation lane (Windows)

This is the Bridge lane of the independent animation comparison. It is not the Field Atlas, the fill/scroll benchmark, an FMX control projection or a native Rune process. Delphi owns the scene, Start/Stop, the selected objects and the timing of each new leg. It makes one real `TRuneAnimation.PlayTo(target, 1000)` call per active rectangle per leg. Rune samples each tween, paints the offset and opacity, and supplies frame outcomes. A four-hertz **read-only** timer samples the title counter; it does not drive positions or produce frame receipts.

```powershell
.\RuneAnimationBridge.exe --cpu --count 40
.\RuneAnimationBridge.exe --gpu --count 400 --load --trace D:\measurements\bridge-400.csv --bridge-dll D:\path\to\rune_bridge.dll
```

The trace filename must be absolute, in an existing directory, and new (including its `.render.csv` sidecar). Otherwise the app refuses to overwrite anything. Use the paired Win64 DLL built with the private `bench-telemetry` observer. In the absence of `--bridge-dll` it uses the sibling DLL. `--auto` is default and can start on CPU. `--gpu` requests a GPU but is not evidence that the hardware adapter was selected. Use the observed class/API/adapter. Use `--grid N` (20..160, default 20) and `--count M` (1..N², default all). The animated objects are the first M in row-major order. Grid and count flags may appear in either order; invalid or repeated values are rejected.

While idle, use Grid −/+ to move between 20, 40, 80 and 160 per side, or 1% / 10% / 100% to choose the animated share. Changing grid preserves the exact intended share, not the previously rounded count. Controls are locked while running, during a grid transition and in a recorded trial. A new scene is announced as ready only after the actual rendering receipts for the rebuilt scene and its enabled toolbar. The non-client title identifies the selected M/N² and the live running/idle state. It does not force repainting of the client.

## What is compared

Every grid fits the same 960 × 600 DIP client. For F = 20/N, a cell at column c, row r starts at (30+44Fc, 90+24Fr), measures 18F × 12F DIP, and moves horizontally by 20F DIP. All N² rectangles are genuine objects, including 25,600 at N=160; 20×20 reproduces the baseline exactly. In one second each selected shape fades linearly from 1.0 to 0.35 as it moves. The next leg reverses both. Stop resets the first M shapes; the rest never leave their initial pose. There are no per-frame Delphi position updates or JSON submissions. Encoded/drawn is a Rune render receipt, **not** display scanout. Renderer warmup, monitor refresh, DWM compositing and OS event delays are separate quantities.

## Read the evidence

- `meta,qpc_frequency`: integer Windows QPC ticks per second. Native frame timestamps are converted from Rune's event timestamp to the same QPC domain. Raw sidecar preserves the calibrated clock bracket, original host sequence numbers and tier transitions.
- `leg,run,id,direction,begin,end,count`: full dispatch interval of real synchronous per-object commands. Individual calls are not atomic as a group. `submit_bounds,run,id,begin,first_done,last_start,end` further bounds first and last command.
- **Steady state:** at most `[end, begin+qpc_frequency)`, intersect with Stop/next leg and trials' guard intervals. Exclude both transition edges, any unknown/backend transition, and runs without a positive stable window. `end-begin` is dispatch cost, not frame time. Actual next leg is dispatched no earlier than the previous last command could have reached its target. OS timer lateness is visible; no synthetic endpoint frames are inserted.
- `frame,tick,encoded,host_seq,run_id` and `attempt,tick,skipped|unchanged,host_seq,run_id` are formed after close. The run is looked up against actual producer Start/Stop times; zero means idle. A run tag alone does not mean all M active objects were in their steady part. `backend` and `geometry` rows separate observed tier/size/DPI transitions. A nonzero process exit or `error` row invalidates the run.
- `meta,grid`, `meta,total` and `meta,count` distinguish scene size from the active subset. The build record counts all N² objects; each leg and reset count M.
- `control_origin,run_id,start|stop,event_qpc,button|auto|close` uses the very same QPC tick as the corresponding producer event. An implicit Stop while closing is **not** an accepted Stop-button click. On a user Stop, the title no longer advertises running during the reset; it returns to idle only after a real completed frame.
- `reset` separately records Stop's real per-item calls. Screenshots, PrintWindow and functional assertions are suitable for correctness only, never for publishing FPS. Title figures are convenient diagnostics; use the raw traces for timings.
- Horizontal movement/opacity require no morphing or per-frame Delphi callback. The ordinary production transport also supports pause/resume/seek; these are intentionally outside this particular workload. The trace does not count internal full-tree rebuilds; that metric is unavailable instead of reported as zero.

## Hidden and minimized windows

The Delphi lane subscribes to Win32 visibility/minimize/restore messages on its own Rune HWND. When hidden or iconic it disarms both the leg-boundary and title timers; it does not poll for restoration. On the show/restore notification it re-arms only needed timers. An elapsed current leg can finish by logical time, but the scheduler never replays missed legs in a burst. `--load` waits for a visible window with a real frame. `visibility,tick,0|1` records transitions after the observer attaches; exclude hidden intervals from performance comparisons. Stop still resets the pose. This behavior applies to the demo producer and is separate from the renderer’s own hidden-surface pacing.

## Reproduce the large-grid checks

`tests/acceptance/probe_managed_animation_submit.py` times only the synchronous sequence of real PlayTo and Stop operations in a private CPU window. `tests/acceptance/verify_indexed_animation_motion.py` instead checks the rendered movement, integrated foreground opacity and return to the baseline of the first, central and last cells at 400 and 25,600 active objects. Its pixel capture is functional evidence, not performance data. `tests/acceptance/verify_animation_bridge_grid.py` separately checks CLI validation, interactive counts, grid readiness, geometry and actual event origin. The preserved before/after command spans and exact EXE/DLL hashes are in `build/rune-animation/index-20261222/comparison.json`.
