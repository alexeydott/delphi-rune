# Windows FireMonkey RuSignsFont specimen

Run **build\win64\RuneSignsFmx.exe**. This standalone application uses real FireMonkey widgets and the Windows text renderer. It does not use a browser, a Rune DLL, a network connection or a system font installation.

## Use

The default 1040 × 730 client is shared with the Delphi/Rune bridge and native Rune specimens. Type one or more sign codes separated by whitespace, e.g. **1.1 1.10 8.4.3.1**. The GSUB strip shapes the original dotted codes; PUA independently addresses the mapped Unicode scalars. Both show exactly the valid signs in source order, including duplicates. Invalid tokens are named and ignored; changing to an entirely invalid or blank input clears both strips. Up to 512 UTF-16 code units fit in the editor.

The two strips have independent horizontal positions. With a strip focused, use Left/Right or Home/End; a mouse wheel and the visible scrollbars are also available. Filter the numeric-order gallery by a code substring; click a card to put that exact code in the input. The gallery supports arrows, PageUp/Down, Home/End, and Enter. Both renderings, code, and Unicode position appear on each card. Card columns reflow on window resize (6 at 1040 DIP, 5 at 900, 3 at 640 for the default 64 px). The −/+ buttons resize glyphs from 16 to 256 px in steps of 8. The preview strips cap their glyph size at 80; the gallery uses the full size. The 332 entries are individually addressable traffic signs, not all the internal outline/component glyphs in the TTF.

The title shows the actual FMX canvas backend, **FPS (painted)** in the trailing second, and cumulative completed **frames**. The sampler does not request rendering. Only a successful onscreen canvas paint completing EndScene counts; invalidations, timer ticks and offscreen screenshots do not. Idle without a blinking edit caret should settle at zero. These counters do not measure display scanout, presentation time or GPU latency. The FMX backend label **Direct2D** does not by itself prove a hardware GPU. Use **--cpu**, **--gpu** or **--auto** to request a startup policy; do not combine switches.

## Fonts and portability

Paths are relative to the **executable**, not the current directory:

- **Inter-Regular.ttf** beside the EXE supplies UI text including labels, input fields, buttons and card captions. SHA-256: **40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82**.
- **ru-signs-font\RuSignsFont-Regular.ttf** supplies the actual signs. Its declared family is **RuSignsFont Hybrid**; SHA-256: **236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12**.
- **ru-signs-font\signs-catalog.json** supplies the verified numeric-code/PUA bindings. **--assets DIR** or **--font FILE --catalog FILE** can select a matching specimen, but do not override the pinned Inter version.

Each font is checked against the exact bytes that are registered locally from memory. On a PC with another installed Inter, a process-private alias of the bundled Inter prevents the stock FMX system-first family lookup from choosing that other copy. The alias touches internal family identifiers and their checksums only; outlines, glyph maps, metrics and layout tables are unchanged, and the original file is not modified. A collision with RuSignsFont Hybrid instead uses an explicit private DirectWrite collection. Missing or incorrect fonts are errors, never replacements silently drawn with an installed family.

The TTF has COLR v0/CPAL and SVG. On the reference Windows machine, 255 of 332 signs meet the colour-pixel threshold; valid monochrome signs are allowed. Colour evidence does not, on its own, identify which font table Windows rendered. The browser specimen's optional WOFF2 exports are not used in this application.

## Build and verification

1. Build **examples\pascal\RuneSignsFmx\RuneSignsFmx.dproj** with RAD Studio 23 Win64. The project's **SignDemoBin** and **SignDemoObj** MSBuild properties can override output directories. Stage the three named runtime assets. Build an independent binary with the **AUTOPILOT** define and the installed FMX Autopilot bridge unit path for UI acceptance; the normal Release EXE has no Autopilot dependency.
2. **RuneSignsFmx.exe --verify-render report.csv --error-log error.txt** verifies all 332 original strings against actual direct-PUA rasters and checks the negative OpenType control: **liga=1** gives one cluster whereas **liga=0** gives the source-character count. Repeat with **--explicit-private** to cover the collision route and Inter alias. Exit codes: **0** pass, **1** setup/asset error, **2** raster mismatch. The report uses an offscreen canvas; do not use it as a benchmark.
3. **check_rusigns_fmx_assets.py --exe ... --out NEW_DIR** exercises the Release using System32 as its working directory and checks absent, corrupted or mismatched assets. Use **--expect-color-count 255** on the certified Windows workstation; omit the strict count on another platform.
4. **check_rusigns_fmx_ui.py --exe AUTOPILOT_EXE --project ROOT --autopilot-exe AUTOPILOT_MCP_EXE --out REPORT_DIR** tests native inputs, rendered strips/cards, per-control Inter settings, resize, independent horizontal navigation, and the actual title/paint counts. Additional flags are **--renderer cpu|gpu|auto** and **--explicit-private**. The test operates on a separate inactive Windows desktop and uses Windows x64 Python, MCP, Pillow, NumPy and OpenCV, not runtime dependencies.

FMX and Rune share control positions, colours, Inter and the same underlying sign font. Native text antialiasing, focus indication, scrollbar appearance and exact glyph baseline can differ between these rendering engines.
