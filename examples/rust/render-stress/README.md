# RuneRenderStressRust

This Rust application exercises `rune_bridge` directly on a virtualized grid. It does not instantiate Delphi controls and it is not the pure Rune participant of the renderer comparison.

From the repository root, [build the verified Win64 package](../../../build-win64.ps1) with `./build-win64.ps1 -Gui`, then run `./build/win64/RuneRenderStressRust.exe --cpu` or `--auto`. The [root Cargo manifest](../../../Cargo.toml) declares its binary as `RuneRenderStress`, gated by `live-render-switch`; the Win64 packager renames it to `RuneRenderStressRust.exe` to distinguish it from the [Delphi stress application](../../pascal/RuneRenderStress/).

See [render-stress measurement and validation](../../../benchmarks/render-stress/README.md) for command-line examples, capture and trace interpretation.
