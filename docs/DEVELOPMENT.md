# delphi-rune development guide

All runnable demos and examples are grouped by language in [examples/](../examples/README.md). Reusable Pascal SDK units are in `delphi/`, Rust bridge implementation in `src/`, ABI headers in `include/`, and benchmark/acceptance harnesses in `benchmarks/` and `tests/`.

Build commands and source paths below are relative to the repository root unless otherwise noted. For a project overview, see the [README](../README.md).

A Rust bridge that renders a JSON control tree in Rune. On Win64 it can also map Delphi FireMonkey forms to that tree.
Start with **RuneGuiDemo** (the interactive Field Atlas) or **RuneHeadlessDemo**
(PNG export). Both use the same Rust bridge. The Atlas interface is designed
in Delphi and rendered by [Rune](https://github.com/anomalyco/rune); Delphi
owns the document and handles events. The repository also contains Ribbon,
appearance, font and benchmark projects; see the [demo directory](../examples/pascal) or [Windows demo guide](../WIN64-DEMOS.md).

For a private SDK with both native libraries, C headers, annotated Delphi/FPC sources,
English guides and minimal C and Pascal clients, see the [private SDK guide](PRIVATE-SDK.md).
Compiler-generated XML help is a local check, not part of the SDK.

For x86_64 Linux and WSL2, see [Linux / Free Pascal](#linux--free-pascal).

For Office Ribbon XML import, bidirectional Delphi control and the native-inspired Ribbon Gallery, see [Ribbon UI](RIBBON-UI.md) and [gallery source provenance](../examples/pascal/RuneRibbonGallery/samples/ribbon-sample-sources.md) (in built packages: `ribbon-samples/ribbon-sample-sources.md`). For galleries, palettes, undo history, File, Quick Access and contextual tabs, see [Ribbon surfaces](RIBBON-SURFACES.md), the [typed Delphi/FPC API](RIBBON-COMMANDS-PASCAL.md) and [MFC resource ownership](RIBBON-MFC-RESOURCES.md). Try `RuneRibbonGallery.exe --sample surfaces` for a working example with real local artwork and a Delphi-owned undo history.

For Chart, Code Editor, Markdown, local video and Node Graph, see the [native widget contract](CONTROLS-WAVE5.md), [Delphi/FPC SDK](CONTROLS-RICH-PASCAL.md), and the [interactive Field Atlas observatory](OBSERVATORY.md).

For a portable interactive tour of non-Ribbon controls, use **RuneControlGallery** (Windows) or **rune-control-gallery** (Linux). Both build the same Pascal program in [RuneControlGallery](../examples/pascal/RuneControlGallery) and use the normal bridge. Its six pages cover form inputs, tree/table/list/tab navigation, extended widgets, code and Markdown, charts and node graph, and the local video transport. Select a page or theme without reloading the control tree; the footer shows actual owner callbacks. The optional local MP4 uses the packaged sample automatically, or specify a file with --media. Auto is the default renderer if no environment policy is set; use --cpu, --gpu or --auto explicitly. Video requires a GPU-capable surface and a working platform decoder; no network or audio output is used. When the video page is hidden the Pascal owner pauses its requested transport. The --selftest option checks page/theme changes and that an owner-edited code buffer survives navigation.

See the [paired Windows/Linux screenshots](SCREENSHOTS.md#ordinary-and-rich-control-gallery).

For mixed native VCL, FMX or Lazarus controls with a Rune Ribbon, see [embedded controls](EMBEDDED-CONTROLS.md), including the optional Linux GTK2 demo.

For per-host System, Light and Dark palettes, runtime switching and the Delphi/FPC Theme Lab, see [Themes](THEMES.md).
Normal GUI examples expose real **System / Light / Dark** controls: the Atlas
Ribbon’s permanent **Theme** group at the top, the document Ribbon, the Ribbon
Gallery heading, the FPC Notebook heading and all three road-sign specimens.
At narrow widths open **Theme** for the three Atlas policies.
Choosing a palette does not rebuild the document or change Windows/Linux settings.
The native, Delphi Bridge and standalone FMX sign catalogues use the same shell colours,
private fonts, and unchanged sign-glyph colours. The FMX specimen does not load the Rune DLL.

`RuneHeadlessDemo.exe [--fmx] --theme light` writes the selected PNG in the working directory;
`--fmx` uses an off-screen FMX blueprint, not a second interactive application.
On Linux, use `rune-fpc-demo --theme dark --gui` or
`rune-fpc-demo --theme light --png preview.png`. Both accept `system|light|dark`
and default to the system preference. The animation/comparison/render-stress scenes are
deliberately fixed Dark on every renderer, with no mid-run selector, to keep frame measurements comparable.

### Import an MFC Ribbon Designer resource

Use `build/win64/MfcRibbonToRibbonX.exe input.mfcribbon-ms -o ribbon.xml --report ribbon.json`, or the Linux `mfc-ribbon-to-ribbonx` binary. Python is not a runtime dependency. Application code can call the same Delphi/FPC unit with Unicode strings, exact bytes or non-seekable streams. See [MFC conversion and ownership](RIBBON-UI.md#mfc-ribbon-designer-import) for platform dependencies, limits, and applying optional initial state.

To build just this utility with RAD Studio 23, run `.\build-mfc-converter-win64.ps1` (add `-Test` to run the parser, stream API and compiled CLI regressions). The full Win64 package and Linux build also include it. The Ribbon Gallery presents the FbxModelViewer conversion with English labels; the original-language resource and raw converter regression data are preserved. Linux binary-only users need Expat and libcrypto, not a Pascal compiler; GitHub's main bridge asset is a separate DLL/.so distribution. The hosted Linux CI builds and tests the actual FPC program; the proprietary Win64 compiler is verified locally.

### Optional live appearance checks (Win64)

For the installed Field Atlas, use the [production Ribbon acceptance](#test-the-installed-atlas).
For the two standalone Ribbon examples and three sign catalogues:

```powershell
python -B tests/acceptance/demo_appearance_win64.py --bin build/win64 --out target/appearance-other-demos --apps RuneRibbonDemo RuneRibbonGallery RuneSignsBridge RuneSignsNative RuneSignsFmx
```

For the Theme Lab, use `python -B tests/acceptance/theme_native_win64.py --exe build/win64/RuneThemeDemo.exe --exe-sha <frozen-exe-sha256> --dll-sha <frozen-dll-sha256> --out <new-directory>`. This opt-in test uses Python 3.11+, .NET Framework 4 x64 with WPF UI Automation and its own private desktop. No test changes the system appearance. The two PNG paths can be checked without showing a window: `python -B tests/acceptance/demo_headless_appearance_win64.py --bin build/win64 --out <new-directory>` (Pillow required).

## Bridge version and Windows distribution

The package version in Cargo.toml is the single source of truth.
Cargo.lock records the same version. Cargo's build.rs generates
Win32 VERSIONINFO with FileVersion, ProductVersion, FileDescription,
ProductName, InternalName and OriginalFilename. For example, Explorer shows 0.5.0 and the numeric resource 0.5.0.0. Normal builds **never** bump it.

Run `./set-bridge-version.ps1 -Increment` only when a patch version increase
is requested, or `./set-bridge-version.ps1 -Version 0.5.0` for an explicit
higher version. Rebuild afterwards. RUNE_RC can override the Windows SDK
resource compiler path; the standard build locates the SDK automatically.

For a complete clean demo rebuild and verified installation, run
    .\build-all-win64.ps1
This rebuilds the demo and utility executables into a fresh staging directory, checks
the DLL metadata and file hashes, archives previous EXEs under build/win64/.old,
replaces the payload, and removes known obsolete DLL variants, ZIPs, DCUs and
separate checksum lists. It does not increment the version.

The Win64 distribution has just one bridge DLL: `build/win64/rune_bridge.dll`.
GUI, headless, RuSignsFont, Delphi stress and the comparison bridge use this
same ABI and binary. The standard build uses the pinned upstream Rune revision and the verified renderer-switch, Win32 visibility, Linux media, native owner-tag, DatePicker and stable-segment cumulative DateField patches. It enables the stress export and
opt-in benchmark observer in that one DLL. The generic bridge remains CPU-only by
default. Field Atlas requests Auto to support video, while stress and comparison
demos keep their own renderer policies. The
native comparison and native stress EXEs do not load a second DLL.
The patch and prepared locked source are validated by build-win64-common.ps1.
Historical timing reports retain their original binary hashes and must not
be treated as measurements of the new version.

## Build and run on Win64

Prerequisites: Windows x64, [rustup](https://rustup.rs/), the MSVC C++ build
tools and Windows SDK, and Delphi 12 / RAD Studio 23.0 with the Win64 FMX RTL.
The first run installs pinned Rust 1.99.1 under `target\rustup-home` and
fetches Cargo dependencies under `target\cargo-home`. It does not change the
system Rust version or install a separate Rune binary. `Cargo.lock` and the
Rune revision pinned in `Cargo.toml` define the build. The headless CPU renderer
does not require a GPU. Clearing `target` also clears these local caches.

From the repository root in PowerShell, with the RAD Studio 23.0 command-prompt environment loaded:

```powershell
.\build-win64.ps1
```

All Win64 build scripts prefer an explicit `-DelphiRoot`, otherwise the active RAD command prompt's `BDS`. If neither is set they look only for a registered RAD Studio 23.0 Win64 installation, not the newest compiler on PATH. An invalid or untested active environment is rejected instead of silently switching installations. The tested compiler reports 36.x. To deliberately try a different installed Win64 compiler, pass its installation root explicitly; the build warns that it is outside the tested matrix. A valid installation must contain the Win64 compiler, Delphi MSBuild targets and Win64 RTL (including FMX for the full demo suite).

The script runs the Rust tests, builds the Win64 release DLL and the Delphi
console demo, then runs the demo twice with fresh output files. Look in
`build\win64` for `RuneHeadlessDemo.exe`, `rune_bridge.dll`,
`headless_preview.png` (direct JSON) and `fmx_preview.png` (runtime FMX form).
The DLL and EXE must stay together when running the demo. Keep the root license and notice documents and the complete `notices/` directory with the package. For commercial use, contact the copyright holder as described in [COMMERCIAL-LICENSE.md](../COMMERCIAL-LICENSE.md); bundled third-party components keep their own terms.

The canonical Win64 source build checks for Python 3.11+ on PATH before native compilation and never installs a DLL by looking
up a shared Cargo filename. It compiles the staged bridge and native stress EXE
into private final outputs, while reusing the dependency cache. It verifies
Cargo's package, source, features and fresh link, freezes both files, and checks
the actual bridge ABI and hashes before copying them. The staging identity is a
build-cache input only; it is not embedded in VERSIONINFO. To exercise the
same-name checkout collision without rebuilding Rune, run
`python -B tests/acceptance/test_cargo_artifact_provenance.py --tmp-dir .tmp --cargo`
after setting `CARGO_HOME` and `RUSTUP_HOME` to the project-local toolchain paths
above (use an existing project-local temporary directory).

To avoid a second native link when preparing the private SDK and the local demo package from the same sources, first build and seal the native candidate as described in the [native build guide](../ci/README.md). Then pass its absolute sealed receipt:

```powershell
.\build-all-win64.ps1 -StageOnly -NativeCandidate 'D:\path\to\candidate-complete.json'
```

The Win64 builder verifies the candidate's two frozen PE files, source manifest, native contract, Rust test evidence and the fresh FMX layout oracle before staging the native leaves; the Delphi builds and their tests still run. Omit the option for a complete fresh native build. No unsealed or stale candidate is accepted.

The Win64 Rust DLL links the Visual C++ runtime statically. The package does
not need a separate Visual C++ Redistributable on Windows 10/11; Windows
system and Universal CRT components are still required. The build rejects both
ordinary and delay imports of external Visual C++ runtime DLLs from the staged
bridge and demo executables. If overriding Cargo Rust flags, retain
`-C target-feature=+crt-static` for `x86_64-pc-windows-msvc`.

To build Delphi via **delphi-compiler-mcp**, select Delphi 23.0 and run
`build` on `examples\pascal\RuneHeadlessDemo\RuneHeadlessDemo.dproj` with `platform: Win64` and
`config: Release`. The project writes the EXE under `target`, not beside the
sources. Pass it to the same staging script:

```powershell
.\build-win64.ps1 -DemoExe '.\target\demo-mcp\RuneHeadlessDemo\Win64\Release\RuneHeadlessDemo.exe'
```

To run the completed demo without rebuilding, open PowerShell in
`build\win64` and use either `.\RuneHeadlessDemo.exe` or
`.\RuneHeadlessDemo.exe --fmx`. PNGs are written to the current directory.
With an explicit Cargo target, the unpackaged DLL is at
`target\x86_64-pc-windows-msvc\release\rune_bridge.dll`, not at
`target\release\rune_bridge.dll`.

## Interactive Windows demo

```powershell
.\build-win64.ps1 -Gui
.\build\win64\RuneGuiDemo.exe
```

The build still runs both offscreen smoke cases. It does not open a window
automatically; the second command opens the interactive demo. Building with
`-Gui` also runs the Delphi atlas-model tests. Keep `rune_bridge.dll` next to
the executable. Field Atlas defaults to `--auto` (start on CPU and use a GPU
when available), unless the caller has set `RUNE_CPU_FIRST`. An explicit
`--cpu`, `--gpu` (direct GPU) or `--auto` switch takes precedence. The CPU
painter can show the rest of the worksheet but cannot display live video.
For diagnostics, add `--trace <new absolute .jsonl path>`: the optional log
records Ribbon command, source, item ID and model revision, not the document’s
text or user-entered file paths. Unknown or conflicting switches return code 2.

The design and behavior are authored in Delphi. Open `examples/pascal/RuneGuiDemo/RuneGuiDemo.dproj`
in RAD Studio, then open `RuneAtlasView.pas` for the Atlas form or
`RuneControlsView.pas` for the Controls Designer frame. Delphi exports the FMX
content layout and loads the top command surface from `examples/pascal/RuneGuiDemo/assets/atlas-ribbon.xml`.
These are real Ribbon commands, not FMX buttons styled to look like tabs.
Delphi owns state and routes events; Rune draws and lays out the visible window.
The FMX form itself is not displayed.

### Adaptive layout

Open the **Layout** Ribbon tab and resize the window in both directions. The edge
bands demonstrate docking and the client panel takes the space left over. The
alignment badge stays centered and the color strip stretches between its
anchors. Use **Strip color** to test the resized page.

The demo layout is authored in `examples/pascal/RuneGuiDemo/RuneAtlasView.fmx`. In the FMX
Object Inspector set a docked control's `Align` and spacing, or set
`Align = None` and choose its `Anchors` relative to the parent. Call
`SerializeFormToRuneJson(Form, True)` to export the responsive layout
from a loaded and laid-out form. Rune uses the client size in logical
points; it does not open or resize the source form, replace the control
snapshot, or reset editor state when the window changes size.

The headless PNG path still uses the design geometry. Legacy JSON without the
FMX layout opt-in keeps its earlier behavior. A scroll viewport and its content
are separate: an ordinary scroll surface keeps its authored dimensions; use
the existing `rune-fmx/scroll-width` opt-in for content that should fit the
width of a vertical viewport. FMX flow/grid layout, style effects, and
arbitrary Delphi resize handlers are not translated into Rune.

Test the redesigned window through the production entry point below. Older
positional resize and navigation probes describe the pre-Ribbon layout; their
coordinates are not evidence that the new tabs or commands work.

### Test the installed Atlas

In an interactive 64-bit Windows session with the acceptance prerequisites,
pin the executable and its adjacent DLL and use a **new** output directory:

```powershell
$exe = (Resolve-Path build/win64/RuneGuiDemo.exe).Path
$dll = (Resolve-Path build/win64/rune_bridge.dll).Path
python -B tests/acceptance/gui_atlas_ribbon_win64.py --exe $exe --exe-sha (Get-FileHash $exe).Hash --dll-sha (Get-FileHash $dll).Hash --out target/atlas-exact-qa --only shell document gallery features
```

The test drives a real window of the pinned production EXE on a private
desktop. For independent reproduction, compare the two digests with the
package under test. The [acceptance matrix](../tests/acceptance/ATLAS-RIBBON-REDESIGN.md)
distinguishes production checks from the separate, instrumented Autopilot
fixture; success on one is not evidence that the other passed.

### Field Atlas

Double-click `build/win64/RuneGuiDemo.exe` with `rune_bridge.dll` and
`atlas-samples/` beside it. The bundled atlas opens as a working copy.

1. Select **Copper dunes** in the **Atlas** index. The print proof and editor
   follow the selected card. **End of index** is intentionally disabled.
2. Edit the title or caption, mark the card ready and choose **Apply**.
   The ready count and progress bar update. **Revert edits** discards the draft.
3. For an image on disk choose **File → Images → Import PNG…**. For a
   bundled illustration choose **Atlas → Browse samples → Illustration → Samples**.
   Hovering over a 240×125 thumbnail does not edit the card. Choosing a study
   loads its 480×250 original into the draft; the proof and inspector display
   that original. You can apply or revert the draft as usual.
4. **File → Document → Save As…** writes a self-contained `*.atlas.json`,
   including the current draft, Unicode text, stable card IDs, ready state and
   original image bytes. Reopen it with **Open…**. Imported files need not
   remain on disk. The add-card command appends to the current document.
5. **File → Images → Export snapshot as PNG…** writes an offscreen render at
   the design size, not a screenshot of native focus, current scroll or a resized window.

When the path field is empty, the file command opens a Windows chooser. A typed
local path uses the same operation directly. A successful command clears the field.
An invalid/cancelled open or import doesn't replace the document or draft.
File errors appear on the active File page, where you can retry.
Apply or revert before navigating away from a pending card. New, open and close
ask before discarding a changed document. Save uses a temporary sibling and
atomic replacement. Source images and bundled samples are never overwritten by default.

The UTF-8 document has `format: "rune-field-atlas"`, `version: 1` and `cards`.
Each card has a unique `key`, `title`, `caption`, Boolean `ready` and `png`
(base64 of a static PNG, or empty). Limits: 12 MiB and 1–128 cards per file,
2 MiB / 2,097,152 pixels and maximum side 4096 per PNG. No APNG or network images.
The illustrations are original project artwork generated by
`examples/pascal/RuneGuiDemo/assets/make_samples.py`, not images extracted from Office or an MFC
project. The six stable keys are `alpine`, `dunes`, `tidal`, `midnight`,
`mesa` and `polar`. In `atlas-samples/`, `thumbs/<key>.png` previews
`<key>.png`. The Delphi demo loads the local thumbnails as Ribbon PNG data,
not machine-specific paths. The original PNGs and three-card starter are
unchanged and remain usable independently.

From the checkout, `python -B examples/pascal/RuneGuiDemo/assets/make_samples.py --thumbs-only`
regenerates just the previews. The Win64 build stages the six original PNGs, six thumbnails,
the starter JSON, the Ribbon XML and the local Observatory video. Run
`python -B ci/atlas_assets.py --verify-stage build/win64/atlas-samples`
to check all six ID mappings, file bytes and every thumbnail pixel.

| On the designer form | What the live example demonstrates |
| --- | --- |
| Form, layout, rectangles, labels | Docking, anchors, style, sections, status, resize |
| Buttons and edits | Commands, single-line Unicode editing, focus |
| List box and items | Stable keys, details, selection, disabled row |
| Horizontal, vertical and two-axis scroll boxes | Control gallery, inspector and oversized proof board |
| Images | Real bitmaps in native Rune and CPU snapshots |
| Check box and horizontal progress bar | Per-card state and collection completion |

This is the set mapped by **this bridge**, not every widget in upstream Rune or FMX.
Edit the layout in `examples/pascal/RuneGuiDemo/RuneAtlasView.fmx`. File dialogs, document rules,
saving and event handling are Delphi code; Rust doesn't interpret atlas documents.

### Controls gallery

Select the **Controls** Ribbon tab with the pointer or keyboard.
The underline marks the active page. **Atlas** returns to the same open document
and card, including a pending draft and any typed file path.

The gallery collects the original control families on one page. For the
additional input, data, overlay and graphics controls, open **Features**.
Type a caption and apply it, mark the sketch ready to fill
the progress bar, or pick a landscape in the list to replace the real sample
PNG. The disabled button and row show the noninteractive state. The adjacent
ribbon, column and canvas scroll independently along X, Y, and X/Y; use the
wheel over each viewport, and a horizontal wheel or Shift+wheel for the
canvas's horizontal axis. These controls do not write files or modify the atlas.

At the bottom of the gallery, drag the card to A or B. The live readout
shows mouse coordinates in client DIP and mouse/drag events. Escape cancels,
and the keyboard buttons can place or reset the card without dragging. See
[Drag and mouse input](../tests/GALLERY-DRAG.md) for the bridge contract and tests.

The gallery's layout is a separate Delphi Designer frame,
`examples/pascal/RuneGuiDemo/RuneControlsView.fmx`; its actions are in the adjacent
`RuneControlsGallery.pas`.
The tab switches without replacing the control snapshot, keeping each page's
scroll positions and separating navigation from any document load or save.

### Extended controls

The six category tabs are a native Rune Kit TabStrip, populated by the FMX
Designer’s `TTabControl` and named `TTabItem`s. **Features → Worksheet**
also chooses those pages. Each item owns its page in the
FMX hierarchy. Rune switches its contents by key; Delphi receives the selection
and handles the controls. The page frames are in `examples/pascal/RuneGuiDemo`.
The original Atlas, Controls and Layout pages are still available.

| Page | Try it in the Win64 GUI |
| --- | --- |
| Input | Enter several lines in the memo, adjust one value or a range, choose a radio option, toggle the switch and filter the combo. The number, date and RGB editors report typed values; Reset updates the controls from Delphi. |
| Data | Expand a branch, select an item or row, sort by a column heading, resize a column, drag or keyboard-adjust the pane divider, collapse and reopen the details, and edit text cells with F2. |
| Dialogs | Open the context menu with a secondary click or Shift+F10, check the tooltip on hover/focus, open the popover and modal, and trigger a toast. The demo reports named actions in Delphi. |
| Observatory | Select a light reading, edit a session note, follow an owner-handled Markdown link, play a short silent local recording, and move or reconnect a telemetry graph. See the [walkthrough and source of the clip](OBSERVATORY.md). |
| Expedition | Plan a field visit with route options, a date range, time, checklist, live progress and two review panels. The steps below describe the interaction. |
| Events | Drop files from Explorer onto the drop zone. Use F7 or Ctrl+Shift+J with focus outside an editor, or the matching button; Delphi changes the vector scene and the Rune motion destination. The compass uses SVG. |

#### Expedition: ordinary widgets

Open **Features → Worksheet → Expedition** in `RuneGuiDemo.exe`.
These are ordinary, two-way Rune widgets in a Delphi-designed, vertically
scrollable workspace. The Ribbon issues three worksheet commands; it does not
simulate the controls. The status line above the scroll viewport shows what
Delphi accepted, independently of scroll position. This is a local exercise:
it never launches the guide URI or changes the real Atlas document.

1. Open **Team checklist** in the route card. Expand the two checklist
   sections to check the map and equipment. Choose to travel on foot or by bicycle;
   the archive segment is intentionally disabled.
2. Set the inclusive field dates, departure time, and contact date/time.
   The sample runs in 2028 and includes leap day. Calendar bounds and times
   are local civil data, not machine clock or time-zone settings.
3. **Next waypoint** advances a genuine circular indicator through four points
   and changes the badge. The spinner, loader and skeleton demonstrate three
   distinct kinds of activity; they stop when all points are checked or
   **Read only** is on. The locked worksheet still scrolls. No real data
   is being loaded. **Reset plan** restores its original, editable state.
4. Focus or hover **Info** for packing advice. Use the **Duty roster** side drawer
   to assign a contact. **Trip plan** opens a bottom sheet with a
   button that reports missing checks or confirms the plan. These are native
   surfaces with real child controls, not three variants of the same menu.

The FMX layout and Delphi owner are in `examples/pascal/RuneGuiDemo/RuneFieldLab.{fmx,pas}`.
`RuneGuiDemo.exe --selftest` loads the installed Atlas XML/assets and sibling
bridge, reads all 16 expedition and five observatory widget kinds, and exercises silent owner updates, unlock
and reset without opening a Rune window. On success it exits 0; a failing
preflight exits nonzero. It does not test mouse gestures, placement or pixels.
When separately using `--trace`, true widget gestures add stable IDs, action
and revision to JSONL; typed dates, URI, document text and paths are excluded.
The Windows FMX Atlas is not a Linux binary. Free Pascal applications can
use the [same ordinary control API](CONTROLS-PASCAL.md) without FMX.

#### Using the extended bridge from Delphi

- [Ordinary control contract](CONTROLS-WAVE4.md) and
  [typed Delphi/FPC guide](CONTROLS-PASCAL.md): `RuneControls` provides
  sixteen widget descriptors, typed state/events and checked owner patches;
  `RuneControlsFmx` attaches a descriptor to a real FMX blueprint. The matching
  native library implements the entire current SDK, including these calls.

- `RuneInputs.pas`: `TMemo` shares the edit revision and Unicode scalar
  caret protocol with `TEdit`. Use the typed input setters for number, range,
  check, choice, date and color; programmatic writes do not echo user events.
  `change` carries a typed value or a stable option key in JSON. Dates use
  YYYY-MM-DD and colors opaque RGB. A tagged layout groups native FMX
  radio buttons or the two ends of a range.
- `RuneDataNavigation.pas`: tree nodes, grid rows and tabs use stable keys,
  not visible captions. `select`, `expand`, `sort`, `columns`, `split` and
  `disclosure` report interactions. Typed setters allow silent updates.
  Opt in using `ConfigureRuneTabStrip(Tabs)` before serializing.
  Place controls directly inside the FMX tab items; no sibling panel is needed.
  Only the selected, enabled page can receive input. Owner patches can update an
  inactive page without losing its state. `SetRuneActiveTab(Host, Tabs.Name,
  TabItem.Name)` switches silently; selecting a header in Rune emits `select`.
  Top, bottom and hidden headers support page contents. FMX dot indicators and
  slide transitions are not translated. Legacy header-only strips still work.
- For a stock `TStringGrid`, call `ConfigureRuneEditableGrid(Grid)` before serializing
  to opt in to the native Rune in-cell editor. Double-click a writable cell or use
  **F2 / Enter**. **Enter / Tab** accepts the text and moves. **Esc** or leaving the editor without confirming abandons the draft.
  `Grid.ReadOnly`, a hidden/disabled/read-only column, and non-`TStringColumn`
  column types cannot be edited. The demo makes **Name** and **Section** editable;
  **Sheets** is deliberately read-only. Legacy snapshots stay read-only.
  Register `edit_cells` on the grid and call
  `ApplyRuneGridEdits(Host, Grid, 'DataGrid', Payload)` **only to accept**.
  The event carries source row and column keys, previous values and proposed values;
  it does not mutate the application or Rune snapshot by itself. A no-op handler
  declines. The helper validates the whole group, updates FMX, then acknowledges
  by compare-and-set; on a stale bridge value it restores the prior source values.
  GUI, silent patches and key/size limits: [grid contract](../tests/GRID-EDITING.md).
- `RuneOverlayControls.pas`: add an overlay to a stock FMX button or enable
  the ordinary button Hint for a tooltip. `overlay_open`,
  `overlay_action {"id":"…"}` and `overlay_close {"reason":"…"}`
  describe user interactions. `rune_bridge_set_overlay_open` is silent
  and can be called from Delphi. Atlas Open/Save still uses Win32.
- `RuneEventGraphics.pas`: opt in to file-drop and window-local shortcut
  events, with names and UTF-8 JSON sent to the dispatcher. Shortcuts are
  not system hotkeys; editing and modal input take priority. A drop provides
  paths only; the bridge does not open or execute the files. Delphi may
  patch vector paths and set a motion destination. The SVG pipeline handles
  static content; animation is the Rune element’s movement, not an SVG
  animation engine.

### Animation playback from Delphi

On the **Events** worksheet, test the spring with the move command or F7. The playback controls on the same page let Delphi start, pause, resume, seek to the midpoint, stop and query the marker. The reported position belongs to the logical timeline, not to a displayed frame.

Use `TRuneAnimation` (unit `RuneBridge`) with any named control whose `event_graphics` declares a translation in logical units (`motion:[dx,dy]`), opacity multiplier endpoints (`opacity_motion:[from,to]`, each in 0..1), or both. The layout, focus, control identity, and other model properties stay intact. A managed translation updates Rune's visual and hit coordinates together.

```pascal
// Configure the FMX control before serializing/loading its tree.
ConfigureRuneEventGraphics(Marker, '{"motion":[160,0],"opacity_motion":[1,0.5]}');
// After that tree has loaded, in the Delphi presenter:
Motion := TRuneAnimation.Bind(Host, Marker.Name);
Motion.PlayTo(1, 1500);     // linear; zero duration lands immediately
// Later UI actions: Motion.Pause; Motion.Seek(0.5); Motion.Resume;
// Motion.ReadState reports logical position, target, phase and remaining ms.
// Motion.Stop cancels and returns to zero.
```

A new `PlayTo` retargets from the current logical pose. Seeking within an unfinished run preserves its rate, target and playing/paused state; when there is no unfinished run it simply holds the requested pose until the next `PlayTo`. Only explicitly playing tracks in presented control subtrees drive frame wakes. Time still advances logically while a tab or ancestor is hidden, so remounting picks up the current pose. `AtTarget` is not a promise that a frame appeared on a hidden display, and no completion callback is emitted. A new tree resets playback; a deleted ID returns `ERuneAnimationError`, not a stale completion. A static PNG freezes all managed tracks at one instant. The renderer samples Rune live properties, without per-frame Delphi timers, FFI writes, or layout invalidation. This is not a general importer for FMX animation objects, keyframes, SVG/SMIL or media playback.

Managed animation is part of the current private SDK contract. `rune_bridge_set_value` remains a separate operation: it cancels managed control and restores the authored spring behavior.

Verification: unit/runtime tests plus the portable [`AnimationProbe`](../tests/acceptance/animation/README.md) and the dedicated Autopilot `animation` profile.

Unknown or inapplicable actions must be handled through the bridge status or
typed Delphi exception. Do not retain borrowed C callback pointers. Load the
matching Rune library beside the new EXE, or explicitly choose its full path.

The showcase tests real examples of the listed mappings, not every upstream
Rune Kit or FMX widget. For example, the table can sort, resize and edit text cells,
not evaluate formulas. The canvas supports the declared vector operations and static SVG, not SVG scripting
or animation. File drop delivers paths to Delphi, not file contents.
Keep GUI, fixed-size PNG, and Linux FPC support separate when evaluating a feature.
See the [capability matrix and verification gates](../tests/RUNE-CAPABILITY-MATRIX.md).

### Building and testing the GUI

The Designer's control names are the event IDs; if you rename a control, adapt
its Delphi handler binding. Rebuild to use design changes.

For the compiler MCP route, use `build` with
`examples\pascal\RuneGuiDemo\RuneGuiDemo.dproj`, `Win64`, and `Release`, then stage its output:

```powershell
.\build-win64.ps1 -GuiExe '.\target\demo-mcp\RuneGuiDemo\Win64\Release\RuneGuiDemo.exe'
```

`-DemoExe` optionally accepts the separately compiled headless demo. To build
or stage a candidate without replacing `build\win64`, pass `-OutputDir` (for
example, `-OutputDir 'target\win64-check'`). Build projects use `target/`
for compiler caches; `examples/pascal/` contains only source files and source assets.

This native-window probe drove the previous navigation. In an interactive Windows
session with x64 Python 3, follow the [current Ribbon acceptance plan](../tests/acceptance/ATLAS-RIBBON-REDESIGN.md)
as well; the old positional probes alone do not establish that the redesigned GUI works:

```powershell
py -3-64 tests\acceptance\native_gui_probe.py build\win64\RuneGuiDemo.exe --headless-exe build\win64\RuneHeadlessDemo.exe
```

The test checks that retired command-line modes do not open a window, drives
only the Field Atlas HWND it launched, and leaves screenshots and checks under
`target\review-results\gui`. For the independent designer fixture,
build `tests/acceptance/RuneGuiBlueprintProbe.dpr` with Delphi MCP for
Win64 Release and pass its compiled EXE with `--blueprint-exe`, beside
a byte-identical DLL.

## Render stress demos

Open the [RuneRenderStress project](../examples/pascal/RuneRenderStress/RuneRenderStress.dproj) in RAD Studio 23 for Win64. In build/win64,
RuneRenderStress.exe is the Delphi application. Double-click to choose a mode,
or invoke it with --fmx or --rune.

- FMX uses native FireMonkey controls and paint instrumentation. It does not
  load any Rune DLL.
- Rune opens its own native window. Delphi provides the initial scene and
  configuration; the common rune_bridge.dll renders it, updates the
  grid and reports Rune Drawn FPS. Keep the same rune_bridge.dll next to the EXE.

Both modes support an exact positive row/column count, for example
--rows 4800 --cols 960, or the numeric fields in the window. Defaults stay
240 × 48. There is no application-set upper limit: both dimensions use
unsigned 32-bit integers (1 through 4,294,967,295) and the configured cell
total is calculated in unsigned 64-bit arithmetic. Large grids are virtual:
only visible rows and at most one column sample per horizontal pixel are
drawn. The logical count is not the number of submitted rectangles.

Use --load to start sustained animation. Both modes accept --cpu, --gpu and
--auto; the default is Auto (GPU preferred with CPU fallback). Compare only the same viewport, DPI and workload. FMX counts Paint
callbacks; Rune counts Drawn frames. These are frame-completion observations,
not GPU execution time or monitor scanout, and native timer scheduling may
differ. A bigger off-screen model alone does not impose more drawing per frame.

Both modes accept --trace NEW_FILE.csv. To independently check the displayed
trailing-second FPS count and return to idle, run:

    python -B benchmarks/render-stress/check_fps_trace.py path/to/trace.csv --require-idle

The Rust compare.py workflow is for RuneRenderStressRust.exe, not the
Delphi/FMX CSV. Record without captures or synthetic extra paints inside the
measurement window.

Rebuild the Delphi stress EXE with build-render-stress-win64.ps1. By default
the script uses the current rune_bridge.dll already in build/win64; use
-BridgeDll to pass the same current binary from another location or -FmxOnly
to build without Rune. It never creates or overwrites a different bridge variant.

The native Rust comparison stand is retained separately as
build/win64/RuneRenderStressRust.exe. Its current sources are in benchmarks/render-stress and the pinned Rune
patch is in benchmarks/rune-compare. Historical evidence is retained in
build/render-switch. The current native stress build is documented
[here](../benchmarks/render-stress/README.md).

## Linux / Free Pascal

On x86_64 Linux (including Ubuntu under WSL2), the same Rust bridge builds
as `librune_bridge.so`. `RuneBridge.pas` and `RuneErrors.pas` are shared
by Delphi and Free Pascal. FPC supplies a JSON control tree directly; it does
not compile FireMonkey forms or the Windows Atlas application. The FPC demo
has its own interactive Rune window and a headless PNG test.

Prerequisites: `rustup`, a C compiler and linker, Git, `pkg-config`,
Python 3.11 or newer, Free Pascal (tested with 3.2.2) and matching FCL units. On Ubuntu, the compiler packages
are `build-essential binutils git ca-certificates pkg-config fp-compiler
fp-units-fcl python3 libx11-dev libxcb1-dev libx11-xcb1`. The MFC converter also uses the system Expat and OpenSSL runtime libraries (Ubuntu 24.04: `libexpat1 libssl3t64`). The script installs pinned Rust 1.99.1 into the project's
Linux cache when missing; it does not change the default toolchain or
install system packages.

From the checkout root in a Linux shell:

```bash
bash build-linux.sh
./build/linux-x64/rune-fpc-demo --gui
```

The optional real Lazarus GTK2/X11 hybrid uses matching LCL and FPC units. On Ubuntu install `lcl-units lcl-gtk2 fp-units-gtk2 fp-units-misc`; `fp-units-misc` supplies `FastHTMLParser` for LCL's `Clipbrd` unit. The ordinary headless SDK client does not require Lazarus. Include this optional demo and its hash in the complete Linux package with:

```bash
bash build-linux.sh --lcl
./build/linux-x64/RuneHybridLcl
```

For an isolated compiler installation, set `LAZARUS_DIR` and, if needed, `FPC_UNITS_DIR`. For a standalone LCL-only rebuild against a matching installed library, run `bash build-hybrid-lcl.sh` with a separate `OUT_DIR` (add `--projection` for the LFM projection example). That script does not download or rebuild the Rust library. See [embedded controls](EMBEDDED-CONTROLS.md) for the supported native surface and event contract.

Use the script rather than a raw `cargo build` for a distributable Linux library. It verifies the upstream Git revision and patch files, rejects a changed registry lock, and checks that Cargo actually resolved the patched Linux video reader. To check that selection without compiling anything, run `bash build-linux.sh --verify-native-sources`. An existing exact Git checkout under the Cargo home is reused as a mirror; `RUNE_LINUX_RUNE_REPO` can name another local mirror. The mirror is never patched in place. The script reuses a content-addressed, verified Rune working tree without changing source timestamps on repeated builds. The one reviewed DateField patch migration reuses the previous SDK-owned cache path (including the reviewed historical path already upgraded in place) after an independent exact old-tree proof and transactional upgrade; it does not fetch another Rune checkout. New SDK-owned producers/consumers hold one exclusive source lease through their source reads, including Cargo and notice collection. Stop older SDK builds normally before this one-time migration because they cannot honor the new lease. Externally supplied source must remain stable throughout the read-only build. To use an already patched checkout instead, set `RUNE_LINUX_PATCHED_SOURCE` to its path; that supplied tree is verify-only and a mismatched or dirty tree is rejected. Compiled dependencies reuse `CARGO_TARGET_DIR` under `RUNE_LINUX_CACHE` unless one is already set.

For a local demo-only rebuild, use `bash build-linux.sh --output-dir DIR --prebuilt-bridge /absolute/path/to/verified-native/librune_bridge.so`. Create and seal the local candidate with `ci/verify_private_candidate.py` and `ci/seal_native_receipt.py`, as described in the [native build guide](../ci/README.md). The staging step verifies the ELF hash, bridge contract and current native sources and still compiles and tests the FPC demos. Release CI uses the full native build.

In its default mode, the build runs the locked Rust tests, builds the shared library and the FPC
demo, and runs the notebook PNG plus a separate typed-input ABI smoke.
`build/linux-x64/` contains the ELF, `.so`,
`fpc-preview.png`, the sample recording under `media-samples/`, and component notices. Only live video needs a working GStreamer MP4/H.264 decoder and a GPU compositor; the SDK and the headless PNG test do not depend on FFmpeg. The external rich Pascal client checks all five descriptors against this exact ELF without playing the recording. Keep each executable and the library together.
The executable can load the library beside itself without `LD_LIBRARY_PATH`;
see [Loading the native bridge](#loading-the-native-bridge) for precedence. Run
`./build/linux-x64/rune-fpc-demo --png /path/to/preview.png`
to render to another location without a display.

On Linux x86-64, wrap the whole FPC host lifetime, including callbacks,
the blocking window call and destruction, on its owning thread. For a new
application use `RuneFpcFloatEnv`:

```pascal
var Saved: TRuneFpcFloatEnvironment;
begin
  Saved := EnterRuneFpcFloatEnvironment;
  try
    RunApplication;  // create the host, process the window, destroy the host
  finally
    LeaveRuneFpcFloatEnvironment(Saved);
  end;
end;
```

This selects nontrapping round-to-nearest arithmetic **only on that thread**
and restores its original x87 environment and complete MXCSR, including
sticky flags, individual exception masks, rounding, DAZ and FTZ, even on an
exception. Use a fresh variable for each nested entry; leaving twice, out of
order or on a different thread raises `ERuneFloatEnvironmentError` without
changing the current hardware state. This helper is specific to Linux x86-64.
The older `RuneBridge.EnterRuneFpcFloatScope` / `LeaveRuneFpcFloatScope`
remain available on FPC/Linux for compatibility: they save the trap mask,
**not** the prior sticky flags. An XML import or `--selftest` succeeding is
not a live-window check: the regression opens both Ribbon programs on a
private X server, clicks a real command and closes each normally.

On Linux x86-64, decoding an inline SVG (including a Ribbon icon) now
isolates just the numeric rasterizer on whichever thread runs it. It restores
that thread's x87 status/control and MXCSR, including rounding and pre-existing
sticky flags, on success or error. This narrow guarantee does not change the
FP mode inside Delphi/FPC callbacks or promise protection for other renderers.

`--gui` needs a running Wayland or X11 display (for a normal WSL graphical
session, use WSLg). Headless rendering requires no display. The Windows FMX
designer, Delphi-specific RTTI dispatch, and Win32 Autopilot are not part of
the FPC demo. Local Ubuntu 26.04 WSL2 test builds and release archives do
not necessarily have the same libc baseline. For example, the local WSL2
build referenced GLIBC_2.43; the Ubuntu 24.04 v0.5.0 release library's
highest referenced GLIBC version was 2.39. A symbol-version scan is not a
guarantee of compatibility with every distribution. Check the exact
combined private SDK's `native_binaries.linux-x64.glibc_required` and
`needed_libraries` in `PROVENANCE.json` (see the [SDK runtime guide](PRIVATE-SDK.md)).
A native-only release tarball contains `build-metadata.json` instead. Inspect
its actual ELF with `readelf --version-info librune_bridge.so` for symbol
versions and `readelf -d librune_bridge.so` for its direct libraries. Build on
the intended baseline if you need to support an older target. The native Linux acceptance uses a private X11/Xvfb
display; this does not verify a particular Wayland or WSLg compositor.

To repeat acceptance with Python 3, Xvfb, xauth, X11 utilities, libX11 and
libXtst installed:

```bash
python3 -B tests/acceptance/fpc_linux.py build/linux-x64/rune-fpc-demo --native
```

If choosing a display backend manually, use `RUNE_UNIX_BACKEND=x11` or
`RUNE_UNIX_BACKEND=wayland`; leave it unset for automatic selection.

`--output-dir DIR` overrides `build/linux-x64`. Set `RUNE_LINUX_CACHE` to
override `target/linux` (for example to use a Linux-native filesystem
instead of `/mnt/d`). Linux and Win64 build outputs are separate.

## Delphi API documentation

The public Delphi units contain English XMLDoc comments in the source. To
compile them into XML and check their documented declarations locally, run:

```powershell
.\build-delphi-docs.ps1
```

The check uses the RAD Studio 23.0 Win64 compiler and writes the generated XML
under `build/local/xmldoc/` by default. The generated contract is checked before and after the fresh compilation; the local `dcc-inputs.json` records the semantic fingerprint, canonical manifest/checker and generated-file hashes, Pascal inputs and XML output hashes. No successful receipt can be published if the contract or sources drift. Keep this directory on the development
machine. It is ignored by Git and must not appear in demo packages, releases
or the private SDK. This restriction does **not** apply to authored Ribbon XML
or to test inputs. The Pascal source comments and the Markdown guides are
the distributed documentation. Run `python -B ci/check_english_sources.py` from
the repository root to check the project's English-only text policy; the road
sign font specimens are deliberately exempt.

`RuneBridge.pas` is the single Delphi entry point for the DLL bindings,
including native window startup, close callbacks and `CheckRuneWindow`. If
existing code uses `RuneWindowBridge`, replace it with `RuneBridge` in the
`uses` list (or remove the old name if `RuneBridge` is already there). Use the native library paired with the current bindings.

## Loading the native bridge

By default, the Pascal unit does not import the Rune library at process startup.
The first native call loads it. Consuming constants, querying the path, and
calling `rune_host_destroy(nil)` do not load it. To select a trusted library
before the first native call:

```pascal
uses RuneBridge;

begin
  LoadBridgeLib('D:\Program Files\Rune\rune_bridge.dll'); // returns 0 or raises
  // Existing rune_host_create, rune_bridge_* and rune_host_destroy calls are unchanged.
end;
```

On Linux/Free Pascal use an absolute path to `librune_bridge.so` instead.
The search order on both platforms is:

1. The absolute filename or directory passed to `LoadBridgeLib`.
2. The absolute filename or directory in `RUNE_BRIDGE_LIB_PATH`.
3. Absolute directories in the process `PATH`, in order.
4. The actual executable's directory (portable demos).
5. The Windows system directory or standard Linux shared-library directories
   (`/usr/local/lib`, `/lib`, `/usr/lib`, `/lib64`, `/usr/lib64`, and the x86-64
   multiarch directories on that architecture).

Standard Windows extended drive/UNC paths are accepted; device namespaces
are not. A missing or nonabsolute configured entry is skipped. An existing
candidate that cannot be loaded or lacks even one required export is an
error, not a reason to use another installation. The bridge search ignores the current
directory and empty or relative PATH entries. On Windows dependencies are
resolved with restricted OS search flags. Linux opens the selected absolute
path with immediate resolution and leaves dependency lookup to the system
loader (the Linux build targets glibc). Configure only trusted directories
and native binaries.

`RuneBridgeLoadedPath` reports the selected absolute filename. A subsequent
explicit load of the same file is idempotent; selecting a different file
fails without replacing it. The bridge remains loaded for the life of the
process. Finish all application calls and workers before finalizing their
Pascal owner. Initialization is synchronized; application calls and
callbacks do not hold the loader lock. The loader checks the exact SDK contract fingerprint and the complete required
application export table before publishing it. Matching the contract prevents
accidental API mismatches; it does not authenticate a third-party binary.

`EBridgeLoadError` exposes `Message` and `ErrorCode`. The
`TryLoadRuneBridge(Path, ErrorText, ErrorCode)` overload reports the same
failure without an exception. Common codes: 2 not found, 127 missing export,
183 a different bridge is already initialized, 50 an unsupported operation.
Windows reports the original loader code when available (for example 193
for an invalid binary or architecture). Linux native-open failures use
126 plus the loader's diagnostic.

To preserve the former **static OS import** behavior, set the project-wide
conditional define `RUNE_BRIDGE_STATIC` in Delphi (requires the DLL at process
startup), or pass `-dRUNE_BRIDGE_STATIC` to FPC (and link with
`-Fl<library-directory>` and a runtime lookup path if required).
Rebuild the units when changing that define. Static mode checks the SDK fingerprint during Pascal unit initialization, before application code.
A missing native import can prevent the OS from starting the process. A subsequent
`LoadBridgeLib()` confirms the already validated binding; a nonempty path is unsupported
and `RuneBridgeLoadedPath` is empty. Error 1306 means the native SDK contract does not match.

See [native loader acceptance](../tests/acceptance/dynamic_bridge/README.md) for
compiled Windows and Linux regression tests for both binding modes.

## Windows UI Automation

The Win64 bridge exposes Rune controls to native Windows accessibility clients; it does not
expose the hidden FMX designer window. To check the actual provider (not a headless snapshot),
run `python -B tests/acceptance/uia_native.py build/win64/RuneGuiDemo.exe` on 64-bit Windows
with .NET Framework 4.x/WPF. On a private desktop this uses the Microsoft UI Automation client
to inspect the native provider. For the redesigned top-level Ribbon, use
[Atlas acceptance](../tests/acceptance/ATLAS-RIBBON-REDESIGN.md); the former **More**
button locators are not valid for this layout. A provider smoke test is not a
full Narrator or keyboard accessibility certification. Linux AT-SPI is not enabled by this change.

## Autopilot acceptance

With Delphi compiler MCP 23.0, Delphi Autopilot, and Windows x64 Python 3.11+
with the Python `mcp` SDK, run the following from the project root after
building the regular GUI. The first command builds the separate instrumented
fixture in `target\autopilot`; the ordinary GUI has no Autopilot integration.
Reports are under `target\autopilot\runs`.

```powershell
python -B tests/acceptance/autopilot/atlas.py --build
python -B tests/acceptance/autopilot/gallery.py
python -B tests/acceptance/atlas_image_modes.py build/win64/rune_bridge.dll
python -B tests/acceptance/atlas_native_edges.py build/win64/RuneGuiDemo.exe
python -B tests/acceptance/atlas_index_resize.py build/win64/RuneGuiDemo.exe
python -B tests/acceptance/atlas_draft_transitions.py build/win64/RuneGuiDemo.exe
python -B tests/acceptance/gallery_native.py build/win64/RuneGuiDemo.exe
```

The two Autopilot scenarios cover the interactive atlas and the Controls tab: keyboard tab navigation, all three scrolling areas, Unicode input, image and progress changes, and preserving the atlas draft behind the gallery. The independent probes check image fit/alpha and exercise the uninstrumented production executable on an isolated desktop, including its Windows dialogs. None moves the real desktop pointer.

## Event identity

Register the control ID actually emitted by the bridge. Delphi keeps legacy ASCII case aliases (for example `Save`/`SAVE` and `press`/`PRESS`); non-ASCII code units are exact. A callback registered for one Unicode spelling cannot capture a distinct control, even if it is the only registered handler. No accent normalization or OS-locale case mapping is used for control dispatch, RTTI fallback or lookups in the source form. The native importer remains the final authority on Unicode uniqueness; low-level C operations take the original, exact ID.

## Typed errors in Delphi

Use `RuneErrors` to catch the shared `ERuneError` base, or a more specific
class. The native C ABI still returns the same integer codes.

| Delphi class | Scope |
| --- | --- |
| `ERuneBridgeError` | Native status; carries `Operation` and `Status`. |
| `ERuneBridgeInputError`, `ERuneBridgeIOError`, `ERuneBridgeBufferError` | Input, I/O, and output-buffer status respectively. |
| `ERuneWindowError` | Failure reported by the native window run. |
| `ERuneProtocolError`, `ERuneSerializationError` | Inconsistent bridge response and failed FMX serialization respectively. |
| `ERuneDispatchError` | Callback or routing failure with control, event, and cause. An underlying bridge operation and status are kept when present. |

Do not propagate Delphi exceptions across the DLL's C callback boundary. The
trampoline captures a failure; the Delphi owner calls `CheckCallbackError`
after returning from the bridge to surface it in Delphi.

## Robustness tests

Run the Rust tests, both Win64 demo builds, and the Delphi bridge robustness
runner in one pass:

```powershell
.\build-win64.ps1 -Gui -Robustness
```

The seeded tests are bounded and reproducible. To use a nondefault Delphi
seed, pass `-RobustnessSeed` with an unsigned decimal number or a single-quoted
Delphi hexadecimal literal (for example `-RobustnessSeed '$6C1D2026'`).
The Delphi runner prints its seed and case count. Rust's seeded tests run
as part of the ordinary locked Cargo test suite in `src/bridge_properties.rs`;
see [the Rust audit](../tests/RUST-AUDIT.md) for seeds and boundaries. These tests are regression
coverage, not a proof of safety for arbitrary memory addresses passed to a C ABI.

On Win64, the robustness run also exports geometry from a real hidden RAD
Studio FMX form and compares it against Rune at multiple viewport sizes and
with a dock hidden. This checks the layout arithmetic against FMX; the
independent native probe above tests the rendered results and real hit targets.

## Independent acceptance checks

With Windows x64 Python 3, run the standard-library-only probe against the
built DLL:

```powershell
py -3-64 tests\acceptance\visual_probe.py build\win64\rune_bridge.dll --demo-exe build\win64\RuneHeadlessDemo.exe --out target\review-results\candidate
```

The probe decodes the rendered PNG pixels. It checks that actual glyphs
change for a text edit, Cyrillic reaches the renderer, stale revisions do
not overwrite text, queued mutations are visible, and nested scroll children
are clipped. With `--demo-exe`, it also runs both console modes and compares
the actual demo text to independent reference images.

## Local Pascal compiler configuration

The optional `USER_DEFINES_INC` symbol allows a consumer to include local `user_defines.inc` after the interface of the project's Pascal units. It is not enabled by the standard build. For an example, IDE and command-line options, and a clean-rebuild procedure, see [Optional Pascal compiler definitions](PRIVATE-SDK.md#optional-pascal-compiler-definitions). The same procedure works in a source checkout: use the checkout's `delphi/` source directory and matched library in `build/win64/` or `build/linux-x64/`. An enabled include with no file must fail at compile time. The local file is ignored by Git and omitted from archives and XMLDoc verification inputs. Keep any ABI-sensitive choices consistent with the matched native library; generated contract files must not be edited manually.

## Source layout

- `src/`: Rust C ABI, command worker, control tree, edit/list state, and
  offscreen Rune renderer.
- `delphi/`: `RuneBridge.pas` (DLL bindings and native window),
  `FmxToRuneJson.pas` (FMX snapshots), `RuneEventDispatch.pas` (routing),
  `RuneIdentity.pas` (control IDs), `RuneErrors.pas` (typed exceptions),
  and the control-specific units listed under [Extended controls](#extended-controls).
- [examples/pascal/](../examples/pascal): one directory per Delphi project, including its DPR/DPROJ and project-specific units and FMX forms. The FPC Notebook has its own LPR. Shared demo-only units live in `examples/pascal/shared/`; reusable bridge units stay in `delphi/`.
- [RuneGuiDemo](../examples/pascal/RuneGuiDemo) contains the Field Atlas and its six extended worksheets. Its `assets/` directory contains the authored Ribbon, starter document, illustrations, thumbnails and sample video. [RuneRibbonGallery](../examples/pascal/RuneRibbonGallery) keeps its Ribbon definitions and provenance in `samples/`.
- [RuneHeadlessDemo](../examples/pascal/RuneHeadlessDemo) renders the direct-tree and FMX snapshots. [examples/pascal](../examples/pascal) contains the standalone SDK consumer.
- `tests/acceptance/`: Delphi Atlas/bridge tests and the independent GUI/Autopilot fixtures.
- `build-win64.ps1`: build, staging and smoke tests.
- `LICENSE`, `NOTICE`, `COMMERCIAL-LICENSE.md`, `THIRD_PARTY_NOTICES.md`: project terms, commercial contact and third-party scope. `licenses/` retains verified upstream notice texts; distributions contain component-specific notices under `notices/`.

## What the bridge does

- A snapshot includes form geometry; labels, buttons, edits, rectangles, images, checkboxes and horizontal progress;
  horizontal, vertical and two-axis scroll containers; and list rows with
  keys, text, detail, selection and enabled state. The [extended mapping](#extended-controls)
  adds typed inputs, data and navigation, overlays, events and graphics.
  Unmapped FMX controls may become generic layout nodes, not working widgets. Internal presentation controls are not exported.
- Named controls use exact, unique IDs; the native importer rejects duplicate
  Unicode lowercase keys. Delphi event routing preserves non-ASCII spelling rather
  than trying to emulate that normalization with the Windows locale. An unnamed root uses `@`; unnamed children use logical paths such
  as `@/0/1`. Re-export the tree after structural edits. Give controls and list
  rows explicit names/keys when an ID must survive reordering.
- Commands complete in queue order. `rune_bridge_edit_input` applies local
  text and emits `change`; `rune_bridge_patch_edit` applies a Delphi-side
  revision and ignores stale echoes, unless explicitly forced.
  `rune_bridge_get_edit` reads the current JSON state: first query for the
  required UTF-8 byte count including the terminating NUL, then pass a caller
  buffer of that size. A too-small buffer is not modified. A tree reload
  resets edit state. Caret indices count Unicode scalar values, not UTF-16
  code units; the first character is index zero.
- `rune_bridge_patch_list_items` replaces the rows of one list; the first
  selected flag defines the primary selection. `rune_bridge_select_item`
  selects one row and emits `select {index, key, text}`. Both this index and
  wire `selected_index` count zero-based positions in the **current `items`
  array**, not positions in the authored FMX list. Use `-1` for no primary
  selection; if omitted in raw JSON, the first flagged row is primary. FMX
  omits explicitly hidden rows. For example, with source rows
  `[shown A, hidden B, shown C]`, choosing C emits index `1`, while its
  FMX `ItemIndex` is `2`. Resolve the **key** with
  `FindRuneListItemIndex(List, Key)` and ignore an unknown/hidden key;
  never assign the callback index directly to `ItemIndex`. Domains that
  supply their own rows via a patch should map their own stable keys.
  `rune_bridge_press` emits `press` on an available control.
- The Delphi dispatcher tries a registered handler first, then a public or
  published instance procedure named `<control>_<event>` with extended RTTI
  and either no arguments or a `string` payload (value or `const`, not `var`
  or `out`), then the control's `OnClick` for `press`.
  Callbacks are synchronous on the calling thread, after the mutation and
  outside the worker lock. Invoke FMX-facing commands from the owning
  thread and check `CheckCallbackError` on return. Callback strings are valid
  only during the call. Keep the dispatcher alive until after host teardown,
  and never destroy the host while a call or callback is in flight.

A tree can hold at most 8,388,608 decoded image pixels across all image controls. A static FMX `TImage` can carry a bounded PNG as `image_png_hex` in a snapshot. Later `rune_bridge_set_image_png` accepts borrowed binary PNG data and only publishes successfully decoded pixels. `rune_bridge_validate_png` uses that decoder without publishing. `rune_bridge_set_value` updates a checkbox (0/1) or progress (0..1). Native checkbox input emits `change` with `checked`. `rune_bridge_run_window_checked` lets Delphi veto window closure.

`rune_bridge_patch_visibility` accepts an array such as `[{"name":"AtlasPage","visible":false},{"name":"ControlsPage","visible":true}]`. It checks every name before applying up to 32,768 unique flags as one transaction, without callbacks or resetting the tree. Fixed snapshots keep their rendered coordinates. In an opted-in FMX window, hiding a space-reserving dock releases its space and showing it restores the live layout. A visibility patch does not change headless geometry; hidden descendants cannot receive user input but retain their data and edit revisions.

A stock tree `edit`, including `"multiline":true`, may specify
`max_length` from 0 (no limit) to 2,147,483,647. The limit is measured
in UTF-16 code units, not UTF-8 bytes or Unicode scalar caret offsets.
Non-BMP characters use two units. LF is one unit; CRLF is two, with no
implicit line-ending conversion on owner writes. The retained multiline
editor inserts LF on Return; typing, newline insertion, paste and IME
commit use the user-input budget without splitting graphemes. Initial
tree text, direct edit calls, and owner text/patch updates reject
over-limit complete values atomically instead of silently truncating
them. IME preedit itself is not a committed value. This is the stock
tree edit contract, not a promise of a multiline MVVM binding or an
automatic line-ending adapter for a legacy native control.

See `RuneBridge.pas` for the ABI and status constants. In particular,
`0` means applied, `1` means no callback was registered, and `2` means a
stale edit was ignored; negative values are failures.

## Scope

This bridge implements a subset of FireMonkey, not a replacement for the
FireMonkey renderer. The snapshot uses the already resolved FMX coordinates;
changing PNG size does not run FMX alignment again. Labels and `TEdit` are
single-line; `TMemo` is multiline. Text uses bundled Inter, with no promise
of glyph coverage for every script. Offscreen PNGs are static: they do not
simulate focus, an open transient popup, an edit caret, or a playing timeline.
The GUI uses native Rune input. The bridge does not reproduce FMX gradients,
styles or animations. Native
Rune supports one window event-loop lifetime per process in this integration;
restart the demo to open another window after closing it.

## Independent renderer comparison (Win64)

Open any of the three RuneCompare EXEs directly for an interactive stress
test. All stress applications default to Auto (hardware GPU preferred;
CPU fallback), including when no renderer flag is given. Click Start load (or launch with --load) to cycle 1, 4, 40 and 400
changed controls continuously using the same Step operation. The title shows
the actual backend, load/idle, completed FPS (FMX painted, Rune drawn), and
p95 interval between completed frames over the trailing second. Neither
quantity is monitor scanout or GPU execution time. Stop load returns to
idle without deliberately repainting. The explicit --trace ABS_NEW.csv
mode retains the original externally paced measurement scene without the
interactive meter or timer. --profile tiles selects the equal-area variant.

On Windows, `RuneGuiDemo`, the `RuneCompare*`, `RuneAnimation*` and
`RuneSigns*` variants, and both `RuneRenderStress` and `RuneRenderStressRust`
accept `--cpu`, `--gpu` or `--auto` for their window renderer. The Ribbon and
Theme demos do not expose these renderer switches. The headless PNG demo and
the MFC converter do not open a rendering window. Rune CPU uses CpuPainter;
GPU starts on the GPU path directly (no CpuPainter fallback; an available
software GPU may still be selected), Auto opens on CPU and hands over to
a hardware adapter when available. FMX CPU selects GDI+; GPU enables
hardware Direct2D with the framework's own fallback, Auto uses FMX's
platform policy. Actual backend determines whether a result is hardware
GPU. The two stress modes can be combined explicitly, for example
RuneRenderStress.exe --fmx --gpu or RuneRenderStress.exe --rune --auto.
PNG export and private-font headless verification are unaffected.

The old virtualized RuneRenderStress remains a functional renderer-switch
and virtualization stand. The separate comparison is built with
`build-rune-compare-win64.ps1`. Its three independent executables
(`RuneCompareFmx.exe`, `RuneCompareBridge.exe`, `RuneCompareNative.exe`)
live next to the existing demos. The bridge program uses the single
rune_bridge.dll with opt-in tracing; pure Rune still links Rune directly.
The private Inter file is shared by the comparison programs. The labels and solid-tiles profiles have equal visible work,
real application events and causal markers; the driver reports paint/encoded
stages separately from physical presentation. See
the [comparison scene](../benchmarks/rune-compare/README.md) and
[measurement protocol](../benchmarks/rune-compare/HARNESS.md). Locally generated
latency reports are diagnostic, not rankings of physical screen FPS.

## Scrollbar chrome
The bridge projects list and scroll controls using actual Rune scroll viewports
and visible Rune Kit tracks, arrow buttons and draggable thumbs. The authored
viewport geometry and key remain unchanged; only overflowing axes receive bars.
The two-axis controls reserve the corner between tracks. A disabled viewport or a
viewport under a disabled parent is drawn but cannot be scrolled with user
input. Its position is retained for re-enabling. Overlay chrome remains
visible even with the platform's auto-hide preference; wheel, thumb drag, page
clicks, keyboard navigation and retained offsets use the same underlying
viewport. Headless PNG export is a static content preview.

## Independent animation stress (Win64)

The three standalone demos use the same 960 x 600 DIP scene with 400 visible
rectangles and the same linear 20-DIP displacement and 1.0 to 0.35 opacity
range, alternating forward/reverse legs of one second nominal duration.
Use `--grid N` (20 through 160, default 20), which renders N² visible
rectangles; `--count M` selects 1 through N² active objects (defaults to all).
For the baseline grid this reproduces 4, 40 or 400 animated controls. The
remaining controls are stationary. All three applications also offer matching
Grid−/Grid+ presets (20, 40, 80, 160) and 1% / 10% / 100% buttons while
stopped; fixed `--trace` runs lock configuration. The geometry scales within
the same physical client viewport, rather than adding offscreen controls. `--cpu`, `--gpu`, and `--auto` choose
renderer policy; Auto prefers hardware GPU. Use Start/Stop or `--load`.
The title reports actual backend and measured completed frame cadence.

* RuneAnimationFmx: real FMX rectangles and TFloatAnimation; no Rune library.
* RuneAnimationBridge: Delphi owns the state and submits real TRuneAnimation
  commands to the ordinary rune_bridge.dll, not per-frame JSON patches.
* RuneAnimationNative: native Rune retained live properties, no bridge or Delphi.

Build with `build-rune-animation-win64.ps1`. Reproducible timing and
independent image checks: `benchmarks/rune-animation/run_animation.py`.
CPU and GPU runs remain separate; submit latency, stable active-leg frame
intervals, resource use and visual motion/opacity are recorded separately.
Rune encoded and FMX painted are named completion stages; neither is physical
display presentation or input-to-photon latency.

Managed bridge animations do not publish invisible samples or re-arm frame wakes
while their native window is hidden or covered/minimized. Monotonic time is
retained; on reveal the first sample catches up to the correct phase. Ordinary
application messages and explicitly authored state changes remain serviceable.
Visible disabled elements still render and may explicitly animate under owner control,
but do not accept user input. Drop finalization rechecks both source and target.
Managed owner animation lookup uses a validated structural index, invalidated on
tree changes, without changing user input lookup semantics.

## Private RuSignsFont specimens (Win64)

Build the current ordinary bridge first, then run
`build-ru-signs-win64.ps1`. Launch `RuneSignsFmx.exe` (pure FireMonkey)
`RuneSignsBridge.exe` (Delphi state and genuine Rune text), or
`RuneSignsNative.exe` (direct Rune; no DLL or Delphi).
All resolve `ru-signs-font/RuSignsFont-Regular.ttf` and the compact
`signs-catalog.json` relative to the executable. No system font installation
or embedded glyph images are required. The actual font family is
`RuSignsFont Hybrid`; all paths verify the exact bytes against the catalog. UI text uses the same pinned Inter family (the matching Inter-Regular.ttf is bundled for FMX and native).

The applications share the same light layout, input and filter, plus/minus size controls, paired GSUB and PUA previews and paired gallery cards. The title reports completed-frame FPS and a cumulative count (zero cadence at idle).
The applications show the 332 mapped sign codes and direct PUA codepoints,
with number validation, literal code-to-GSUB ligatures, filtering and
size/layout controls. The verified source fixture and tests are under
`tests/ru-signs-font`. Positive and negative ligature tests and color
witnesses are backend-specific; they do not imply that every renderer
supports every font color table or that color pixels are identical between
different rasterizers. Use `--font` / `--catalog` for explicitly selected
matching assets when supported by the respective CLI.
The pinned TTF contains COLR v0/CPAL, SVG and 332 `liga` mappings.
FMX can select an explicit process-private DirectWrite collection if the same
family exists in the system collection; the Rune registration API instead
rejects a conflicting installed family or changed bytes, rather than silently
replacing the normal UI font. Register new faces before the first native or
headless renderer; identical repeat bytes are idempotent. Static linkage
requires the matching current full bridge DLL. `rune_bridge_patch_fill` applies
validated batches of up to 256 named rectangle colors atomically, distinct
from geometry/layout work.
`rune_bridge_patch_layout_v1` is the required current C ABI operation for atomic in-place layout updates. It accepts a UTF-8 JSON array of named existing nodes with optional `x`, `y`, `w`, `h`, `font_size` and display-label `text`. The whole batch is validated before publication (up to 32,768 entries, 16 MiB), unchanged values are a no-op, duplicate names are rejected and no edit/history epoch is reset. It does not create, remove, reorder or rename nodes. The Signs Bridge demo uses one such batch for glyph/preview geometry and its size label, so zoom no longer remounts the entire form or triggers Rune's default presence fade. Scroll offsets, input buffers and identities of still-present nodes are retained; offsets may be clamped if the new content is shorter. If a node or an ancestor is projected to zero width/height, Rune can unmount that visual subtree; scroll offsets are restored on its next actual mount rather than resetting the entire tree. The Signs demo requires the same exact contract as every other SDK consumer.

The optional scroll `layout_children: flow` places direct content children in rows responsive to the viewport width; this is a one-level opt-in, not nested/general FMX FlowLayout support. Fixed layouts keep their original behavior.
Authored `kind: "button"` nodes accept optional `button_feedback: false` to omit the hover and pressed brightness effects. The default is `true` (the established visual feedback); the flag does not change hit testing, cursor, focus ring, accessibility role, Enter/Space activation or pointer event subscriptions. It is not a disabled-state flag. The RuSigns Bridge catalog uses it on sign cards only, matching the native gallery; the +/− toolbar buttons retain normal hover feedback. The physical-pointer regression can be run with `python tests/acceptance/gui_ru_signs_hover_visible.py --bin build/win64 --out <new-directory> --operator-approved --cross-repeats 5` when the operator allows temporary cursor movement. It checks actual Drawn counters with ordinary-button hover as a positive control, rather than assuming a private posted mouse event reaches native hover.

### Windows Delphi application manifests

All Delphi application projects (including probes and stress demos) use RAD Studio's auto-generated `default_app.manifest`, Common Controls v6 runtime themes and `PerMonitorV2` DPI awareness on Windows. Project builds link `RT_MANIFEST` resource 1; the Win64 packaging scripts build the `.dproj` with MSBuild and verify the actual executable resource. Direct compiler-only FPC/Delphi probes without the project define remain supported but are not the packaged manifest-enabled executables. Benchmark comparisons must use the same physical client dimensions, window DPI context and backend.

## Integrated owner grid (development)

The opt-in paired grid development profile and neutral local validation entry point are documented in [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md).
