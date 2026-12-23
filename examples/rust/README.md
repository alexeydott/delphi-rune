# Rust examples

These four GUI applications are separate from the Python drivers, capture tools and measurement reports under [`benchmarks/`](../../benchmarks/). The comparison and animation participants use native Rune elements; the render-stress application deliberately uses the bridge.

| Application | What runs | Build and measurements |
| --- | --- | --- |
| [RuneSignsNative](rusigns-native/README.md) | Native Windows font specimen: enter road-sign codes, compare ligatures with private-use glyphs, filter the grid and change its theme. Loads its fonts privately. | [Build the three sign specimens](../../build-ru-signs-win64.ps1) |
| [RuneCompareNative](rune-compare-native/README.md) | Pure Rune participant in the FMX / bridge / native comparison. Updates labels or tiles and exercises scrolling and resize. | [Win64 build](../../build-rune-compare-win64.ps1) / [Comparison harness](../../benchmarks/rune-compare/README.md) |
| [RuneAnimationNative](rune-animation-native/README.md) | Pure Rune participant in the animation comparison. Changes the grid size and number of moving elements, with start/stop controls and frame telemetry. | [Win64 build](../../build-rune-animation-win64.ps1) / [Animation harness](../../benchmarks/rune-animation/README.md) |
| [RuneRenderStressRust](render-stress/README.md) | Rust consumer of `rune_bridge`: a virtualized grid, resize and renderer switching. Not the native comparison participant or the Delphi stress executable. | [Win64 build](../../build-win64.ps1) / [Render-stress harness](../../benchmarks/render-stress/README.md) |

The first three examples have independent Cargo manifests and lockfiles. Native compare and the bridge use the same [private frame observer](../../crates/rune-frame-meter/Cargo.toml); building the native example does not link the bridge. Render stress is a binary target of the [root Cargo package](../../Cargo.toml); it has no second manifest or lockfile. Use the repository build scripts for comparisons so the participants use the same patched Rune revision and release configuration. A title's drawn-frame count is not a display-present measurement.
