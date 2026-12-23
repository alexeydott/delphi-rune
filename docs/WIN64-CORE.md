# Delphi Rune: Windows core build

This directory is the output of the core Windows build, not the complete demo collection. Keep `RuneHeadlessDemo.exe`, its matching `rune_bridge.dll`, and the accompanying notices together. The build runs both headless smoke cases and writes the direct-tree and FireMonkey preview PNGs.

To repeat a smoke case, open a shell in a writable directory and run the executable by full path, with or without `--fmx`. No window opens. With `--theme light` or `--theme dark`, the exported PNG uses that palette.

If the build included the GUI, start `RuneGuiDemo.exe` with its adjacent `atlas-samples/` directory intact. Edit a Field Atlas card or choose a **Features → Worksheet** page. The theme selector is in the top Ribbon. Observatory's silent video requires a GPU-capable compositor and a working system H.264 decoder.

To build the full collection (Ribbon Gallery, Theme Lab, font specimens and stress tests), run `build-all-win64.ps1` in the source checkout. A generated XML API reference is a local development check, not a runtime asset.
