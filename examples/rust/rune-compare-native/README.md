# Native Rune comparison target (Win64)

`RuneCompareNative` is a standalone Cargo package using the pinned `rune` and `rune-kit-core` crates. Its only local dependency is the [shared drawn-frame observer](../../../crates/rune-frame-meter/Cargo.toml), not the bridge. It owns the state, native Rune elements, window, scroll viewport and input handler; it never constructs a FireMonkey form, serializes the scene or opens a foreign rendering DLL.

## Build and run

Use the repository's [Win64 comparison build](../../../build-rune-compare-win64.ps1) to build all three participants with the same Win64 toolchain and flags. The [comparison harness](../../../benchmarks/rune-compare/README.md) remains separate from this application. The standalone equivalent, from this package directory and with Rust 1.99.1 / the VS x64 build tools, is:

```powershell
$env:RUSTFLAGS = '-C target-feature=+crt-static'
cargo test --locked --target x86_64-pc-windows-msvc
cargo build --locked --release --target x86_64-pc-windows-msvc
.\target\x86_64-pc-windows-msvc\release\RuneCompareNative.exe --cpu --profile labels --trace D:\results\native-labels.csv
```

The trace directory must already exist and the filename must be new. Choose at most one of `--cpu`, `--gpu` and `--auto`. In `--auto`, use the *observed* tier and adapter, not startup policy, to determine the measurement cohort. A transition and any samples without an identified backend are not steady-state GPU samples. Invalid arguments and file-open errors return a nonzero process exit code. This is a Windows GUI PE; if a caller needs diagnostics it should capture stderr and the exit code.

`Cargo.lock` pins the normal build to the full Git SHA in the manifest. For a local modified-Rune experiment do **not** substitute a different implementation in just one contestant. Record the base commit, independently hash or check the exact patch and Rust feature list; build both Rune modes with the same checkout and compiler options. Keep locks, outputs and results of that experiment distinct from canonical `--locked` results. A paired cached-rlib build is not evidence that an unmodified release binary has the same performance.

## Scene and observation

- `labels` (default): 800 retained label models and 800 genuine Rune label elements across two pages. Font 11 DIP in 40×20 cells. Step and the visible `BenchSeq` marker use 13 DIP. No custom painting. `tiles`: 800 filled Rune rectangles, 44×24 DIP with no border, padding, rounding or gaps. Colors are `#294562` and `#39516C`.
- The 960×600 DIP client initially shows 20×20 cells. On the first page `single/dirty1/dirty10/dirty100` alter 1/4/40/400 items in row-major order. In the **tiles** scene these cover exactly 0.25/1/10/100% of the 880×480 DIP grid ROI; text glyphs do not occupy that area in the labels scene. The Step button and sequence marker are outside the ROI. Other layers and renderer damage tiles can cover different areas.
- Wheel and window resize use normal host input. The scroll area keeps margins of 20 DIP on the sides, 80 above and 40 below. Neither profile has a continuous workload-generating timer.
- `build` measures the first construction of the native element tree; `model` separately measures model creation. Neither is startup-to-display latency. `op` measures the actual native click handler's work, not paint/queue wait. First-frame/physical-display latency are distinct quantities.
- `frame,seq,encoded,qpc,w_px,h_px,dpi,scroll_y_dip,host_seq` joins the Rune `Drawn` notification to its actual drawable's geometry, scroll state and the *visible sequence built by the view*. Repeated `seq` numbers are legitimate; an input sequence can have no matching evidence of a frame. `attempt,host_seq,skipped|unchanged,qpc` is not a displayed image. On this path the `encoded` marker is not a physical display timestamp. Without an external compositor/display measurement there are no physical presentation-rate or dropped-scanout claims.
- Input/creation samples use Windows QPC; the encoder's source `Instant` timestamp is anchored to the midpoint of the narrowest of 32 QPC brackets. The trace is buffered and flushed on program exit, not during paint. Its initial/final capacity and element size are recorded so instrumentation can be considered when comparing process memory. Take CPU/memory, monotonic arrival times, deadline misses and run-order information from the *same* external driver as for the other two modes.
- The clock/CLI and workload invariants have direct unit tests. GUI acceptance should also compare client pixel dimensions, identify a real clicked button, check observed scroll/resize, verify unique unclipped labels and compare exported tile pixels around each declared update. Do not mix idle/redraw, startup/steady state, software/hardware, or paint-return/display events when ranking results.
