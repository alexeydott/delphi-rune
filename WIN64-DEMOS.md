# Delphi Rune demos for Windows x64

**Start with `RuneGuiDemo.exe`.** It opens Field Atlas. Select a card, edit its title, then choose Apply to update the preview. Open **Features → Worksheet** to try the extended controls; **Theme** at the top switches this window between System, Light and Dark. Keep the package intact: Bridge clients use the adjacent `rune_bridge.dll`, and the demos load fonts, sample images, Ribbon files and the video from the bundled asset folders. The Signs Font specimens intentionally retain their own language.

| Program | What to try |
| --- | --- |
| `RuneGuiDemo.exe` | Edit an Atlas card; open its File menu to save or export. In Expedition, change the route or date range. In Observatory, select a chart point, edit a note or play the silent local clip. See [Observatory](docs/OBSERVATORY.md) and [themes](docs/THEMES.md). |
| `RuneControllerDemo.exe` | Click **Add one**: a Pascal handler updates the label in a standalone Rune window. Use `--headless-out counter.png` to run the same handler and export the document without opening a window. See [document controllers](docs/HOST-CONTROLLER.md). |
| `RuneProjectionVcl.exe` | Edit the draft, toggle inclusion and apply. Rune renders this UI from a trusted Delphi DFM. The source VCL form stays hidden; its event handlers receive the changes. Compare with the two embedded demos below. See [form projection](docs/PROJECTION.md). |
| `RuneHeadlessDemo.exe` | From a writable working directory, run the executable to create a PNG. Add `--fmx` to project the Delphi form instead of using the direct tree. Neither run opens a window. |
| `RuneRibbonDemo.exe`, `RuneRibbonGallery.exe` | Try commands that change the document, then see the Ribbon reflect owner state. Use `RuneRibbonGallery.exe --sample surfaces` for palettes, galleries, Undo and File. See [Ribbon import](docs/RIBBON-UI.md) and [command surfaces](docs/RIBBON-SURFACES.md). |
| `MfcRibbonToRibbonX.exe` | Convert an MFC Ribbon Designer resource you own. From a writable directory, pass `input.mfcribbon-ms -o output.xml --report output.json`. Open the result with `RuneRibbonGallery.exe --xml output.xml`. See [MFC resources and limits](docs/RIBBON-MFC-RESOURCES.md). |
| `RuneThemeDemo.exe` | Change a live theme while an editable draft and a Ribbon selection remain in place. |
| `RuneControlGallery.exe` | Portable Pascal control gallery: six pages including rich editors, charts, graph and local video, with live owner callback logging. |
| `RuneSignsFmx.exe`, `RuneSignsBridge.exe`, `RuneSignsNative.exe` | Compare the same private RuSignsFont catalog in FMX, the Delphi Bridge and native Rune. Enter a sign code such as `1.1`; none of these demos installs a system font. |
| `RuneRenderStress.exe`, `RuneRenderStressRust.exe` | Scroll or resize a virtual grid. The former offers Delphi FMX or Bridge; the latter is a standalone Rust executable with the bridge linked in. A large logical grid does not mean every cell was drawn. |
| `RuneCompareFmx.exe`, `RuneCompareBridge.exe`, `RuneCompareNative.exe` | Run the same update workload through three different implementations. Record the actual renderer; requested Auto does not prove hardware GPU use. |
| `RuneAnimationFmx.exe`, `RuneAnimationBridge.exe`, `RuneAnimationNative.exe` | Set the grid and active object count while stopped, then choose Start. The title counts completed engine work, not frames scanned out by the monitor. |

**Mixed native controls.** Open `RuneHybridVcl.exe` or `RuneHybridFmx.exe`. Both use the same document model and Ribbon markup, with genuine native editors, buttons, selection controls and an embedded Rune-rendered region. See [embedded controls](docs/EMBEDDED-CONTROLS.md); these demos require a supported GPU compositor.

The source tree also contains minimal VCL and FMX controller-binding examples. They are not extra executables in this package.

The Atlas requests **Auto** by default. On a machine without a suitable GPU compositor and system H.264 decoder the rest of the Atlas still works, but live video cannot play. Do not replace the DLL with one from a different SDK; the alpha contract is checked before a host is created. Keep the root license documents and the complete accompanying notices with the package. The project's own compiled Rust/Pascal code follows the terms in LICENSE and NOTICE; commercial use requires a separate agreement (COMMERCIAL-LICENSE.md). Imported resources keep their existing terms.

For Delphi integration, see the [ordinary widget API](docs/CONTROLS-PASCAL.md), [rich widget API](docs/CONTROLS-RICH-PASCAL.md) and [typed Ribbon API](docs/RIBBON-COMMANDS-PASCAL.md). The native libraries and annotated Pascal sources for developing your own application are supplied in the separate private SDK. Compiler-generated XML help is deliberately not distributed.
