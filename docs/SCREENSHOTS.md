# Screenshot gallery

The Ribbon Gallery, Theme Lab and Control Gallery pairs show the **same Pascal program and interaction** compiled with Delphi on Windows and FPC on Linux. Windows was captured at 150% display scaling; Linux used X11 at 100%. The PNGs retain their original pixels. Select an image for full resolution.

The [embedded examples](#embedded-rune-ribbon-with-native-pascal-controls) and [DFM/LFM projection](#trusted-dfmlfm-form-projection) are different: they run framework-specific programs and are labeled separately. The Windows-only Field Atlas is not a Linux comparison.

## How the events flow

1. Rune draws the control tree and dispatches input events to the registered Pascal callback.
2. The Delphi or FPC application handles the event, changes its own state, and calls the bridge API.
3. Rune updates the affected UI, including theme, labels, controls and Ribbon command state.

The screenshots below show the actual event receipts: **Recent events** in Ribbon Gallery and **Last event / Callbacks** in Theme Lab. The same source owns this logic on both platforms. See [Ribbon Gallery's action handler](../examples/pascal/RuneRibbonGallery/RuneRibbonGallery.dpr) and [Theme Lab's callback and Route handler](../examples/pascal/RuneThemeDemo/RuneThemeDemo.dpr).

## Ribbon Gallery

### Pascal-owned document and Ribbon actions

The Studio surfaces sample illustrates the two-way bridge. In both applications, a real Undo command removes two Pascal journal entries, restoring **Untitled at (0, 0)** with one remaining undo item. The Orbit cover option and custom studio ink (#8E3B63) are then selected. Rune displays the current controls and the owner-updated document; the recent event history shows all three commands.

| Windows x64 — Delphi 12 | Linux x86-64 — FPC 3.2.2 |
| --- | --- |
| ![Windows Studio document state and callbacks](images/windows-ribbon-studio-light.png) | ![Linux Studio document state and callbacks](images/linux-ribbon-studio-light.png) |

### Private font and SVG Ribbon icons

Start **Icon Studio**, choose **Light** and select **Preview**. The large rail-crossing icon is glyph U+E000 in the bundled private RuSignsFont; the cyan diamond comes from inline SVG. No system font installation or Windows-specific symbol face is required. The same pressed command and `ReportIcon` callback appear under **Recent events** on both platforms.

| Windows / Delphi (Light) | Linux / FPC (Light) |
| --- | --- |
| ![Windows Icon Studio showing a private sign glyph, inline vector and Preview event](images/windows-ribbon-private-icons.png) | ![Linux Icon Studio showing the same glyph, vector and Preview event](images/linux-ribbon-private-icons.png) |

[Source Ribbon markup](../examples/pascal/RuneRibbonGallery/samples/ribbon-sample-icons.xml)

### Imported Ribbon controls

The same imported MFC RibbonGadgets sample and **Edit and Combo** tab, with its edit and combo controls. The gallery is implemented in Pascal and renders through the Rune bridge on both platforms. The selected tab generates a Pascal navigation event (mfc_c5 | tab), which appears in the event history. The default Arial value is identical; its validation outline differs on the tested Linux installation.

| Theme | Windows x64 — Delphi 12 | Linux x86-64 — FPC 3.2.2 |
| --- | --- | --- |
| Light | ![Windows Ribbon Gallery, light](images/windows-ribbon-controls-light.png) | ![Linux Ribbon Gallery, light](images/linux-ribbon-controls-light.png) |
| Dark | ![Windows Ribbon Gallery, dark](images/windows-ribbon-controls-dark.png) | ![Linux Ribbon Gallery, dark](images/linux-ribbon-controls-dark.png) |

### More Ribbon controls

The **Other** tab shows labels, hyperlinks, simple and stepped sliders, and the expanded Progress Bars group with determinate and indeterminate indicators. Both captures are from the dark theme; the moving indicator is at a different animation phase.

| Windows | Linux |
| --- | --- |
| ![Windows Ribbon sliders and progress bars](images/windows-ribbon-other-dark.png) | ![Linux Ribbon sliders and progress bars](images/linux-ribbon-other-dark.png) |

[Supported Ribbon features](RIBBON-UI.md) · [Demo source and sample resources](../examples/pascal/RuneRibbonGallery)

## Theme Lab

The same edited text, selected Third row, checked flag and disabled button in both themes. The last event is Choice / select; Pascal reports callback counts 26 (Light) and 27 (Dark) on both platforms. Switching themes preserves the draft and selected row. This demo uses the portable Pascal control tree, not an FMX form.

| Theme | Windows x64 — Delphi 12 | Linux x86-64 — FPC 3.2.2 |
| --- | --- | --- |
| Light | ![Windows Theme Lab, light](images/windows-controls-light.png) | ![Linux Theme Lab, light](images/linux-controls-light.png) |
| Dark | ![Windows Theme Lab, dark](images/windows-controls-dark.png) | ![Linux Theme Lab, dark](images/linux-controls-dark.png) |

[Control API](CONTROLS-PASCAL.md) · [Complete capability matrix](../tests/RUNE-CAPABILITY-MATRIX.md)

## Ordinary and rich control gallery

The same [portable Pascal gallery application](../examples/pascal/RuneControlGallery) builds on Delphi 12 and FPC 3.2.2 without FMX. Its six pages use the normal bridge and real Rune widgets, not screenshots embedded as controls. Use the top row to change pages or switch System, Light and Dark; the footer reports the last received Pascal callback. Page switches preserve the mounted editor state.

### Form inputs

Text and multiline editors, searchable combo, checkbox, radio buttons, toggle, slider and range, numeric edit, color and date.

| Windows / Delphi (Light) | Linux / FPC (Light) |
| --- | --- |
| ![Windows form input controls](images/windows-gallery-inputs-light.png) | ![Linux form input controls](images/linux-gallery-inputs-light.png) |

### Data and navigation

A resizable split view with a tree and editable table, sortable/resizable columns, a production list and native tabs with owned pages.

| Windows / Delphi (Dark) | Linux / FPC (Dark) |
| --- | --- |
| ![Windows tree and editable table](images/windows-gallery-navigation-dark.png) | ![Linux tree and editable table](images/linux-gallery-navigation-dark.png) |

### Extended widgets

Civil date/time inputs, segmented choice, badges, progress circle, spinner, loader, skeleton, accordion, hover card, drawer, sheet and application-owned link.

| Windows / Delphi (Light) | Linux / FPC (Light) |
| --- | --- |
| ![Windows extended widgets](images/windows-gallery-widgets-light.png) | ![Linux extended widgets](images/linux-gallery-widgets-light.png) |

**Open drawer.** The Paper stock inspector opens a real contextual surface with the background dimmed and a close control; the Pascal footer records its open-state callback.

| Windows / Delphi (Dark) | Linux / FPC (Dark) |
| --- | --- |
| ![Windows open stock drawer](images/windows-gallery-overlay-dark.png) | ![Linux open stock drawer](images/linux-gallery-overlay-dark.png) |

### Editors and Markdown

Actual syntax-highlighted, editable Rust code, a multiline notebook and rendered Markdown with heading, emphasis, table, list, fenced code and an application-owned link. Code is not executed. The local link navigates to the data page through a Pascal handler, not a website. The screenshots show a real code commit of 230 UTF-16 units after adding the proof comment.

| Theme | Windows / Delphi | Linux / FPC |
| --- | --- | --- |
| Dark | ![Windows rich editors, dark](images/windows-gallery-editors-dark.png) | ![Linux rich editors, dark](images/linux-gallery-editors-dark.png) |
| Light | ![Windows rich editors, light](images/windows-gallery-editors-light.png) | ![Linux rich editors, light](images/linux-gallery-editors-light.png) |

### From Markdown to a Pascal handler

On the **Editors** page, select **View station data** in the rendered Markdown. Rune sends the link event. The [Pascal handler](../examples/pascal/RuneControlGallery/RuneControlGallery.dpr) recognizes `app:gallery/data`, updates the chart's label and switches to **Charts / graph** without opening a browser. The footer records exactly one callback: `GalleryMarkdown / link | app:gallery/data`.

| Windows / Delphi (Light) | Linux / FPC (Light) |
| --- | --- |
| ![Windows chart page opened by the Markdown link, with the Pascal callback in the footer](images/windows-gallery-document-link.png) | ![Linux chart page with the same document link callback in the footer](images/linux-gallery-document-link.png) |

### Charts and node graph

A two-series line chart, bar chart with stable selection keys, and editable graph with typed ports and edges. Selecting Noon produces the stable key noon in the owner callback.

| Theme | Windows / Delphi | Linux / FPC |
| --- | --- | --- |
| Light | ![Windows charts and graph, light](images/windows-gallery-data-light.png) | ![Linux charts and graph, light](images/linux-gallery-data-light.png) |
| Dark | ![Windows charts and graph, dark](images/windows-gallery-data-dark.png) | ![Linux charts and graph, dark](images/linux-gallery-data-dark.png) |

### Local video

The same bundled silent H.264 MP4 is decoded in a GPU-capable Rune window, paused and moved to the amber phase near 2.5 seconds using the seek control. The playback clock, transport and Pascal status callback are visible. Windows uses Media Foundation, Linux uses GStreamer; the Linux software Vulkan adapter is not a hardware performance claim.

| Windows / Delphi (Dark) | Linux / FPC (Dark) |
| --- | --- |
| ![Windows local video paused after seek](images/windows-gallery-media-dark.png) | ![Linux local video paused after seek](images/linux-gallery-media-dark.png) |

Playback requires a negotiated GPU-capable renderer and system H.264 decoding. See the [rich widget contract](CONTROLS-WAVE5.md) for platform requirements and [ordinary and rich control APIs](CONTROLS-RICH-PASCAL.md).

## FireMonkey Field Atlas on Windows

This separate Windows-only example shows the Ribbon above a projected FMX form with a sample image gallery.

![Field Atlas Illustration Ribbon and editable document](images/windows-ribbon.png)

[Field Atlas source](../examples/pascal/RuneGuiDemo) · [FMX adapter](../delphi/FmxToRuneJson.pas)

## Additional Ribbon example

The Linux Ribbon Gallery with the imported Tulip sample, Quick Access and contextual tabs.

![Tulip Ribbon on Linux](images/linux-ribbon.png)

[Sample provenance](../examples/pascal/RuneRibbonGallery/samples/ribbon-sample-sources.md)


## Embedded Rune Ribbon with native Pascal controls

These are genuine mixed-toolkit windows, not projected copies of native forms.
The top region is a Rune GPU child surface. The remaining labels, editors, list or
combo box, checkbox and buttons are real VCL, FireMonkey or LCL controls.
The same `THybridDemoModel` owns document state and Ribbon callbacks. Each
light capture shows the result of a real Rune Apply command in the native edit.

| Windows / Delphi VCL | Windows / Delphi FMX | Linux / Free Pascal LCL |
| --- | --- | --- |
| ![Rune Ribbon with real VCL controls](images/windows-hybrid-vcl-light.png) | ![Rune Ribbon with real FMX controls](images/windows-hybrid-fmx-light.png) | ![Rune Ribbon with real GTK2 LCL controls](images/linux-hybrid-lcl-light.png) |

The Windows images use 144 DPI hardware DX12 in the Rune region. The FMX
parent uses GDI+; the Linux capture is an actual X11 client at 96 DPI.
The Pascal application owns the UI thread and message loop; the Rune child does not start a second application loop. The GTK2 acceptance test also hides and restores an ancestor: while it is hidden the child draws no frames and receives no commands, and restoring it keeps the same session. Those checks use counters and real input, not a visual inference from the PNGs.

| VCL dark theme | FMX dark theme | LCL dark theme |
| --- | --- | --- |
| ![Hybrid VCL dark theme](images/windows-hybrid-vcl-dark.png) | ![Hybrid FMX dark theme](images/windows-hybrid-fmx-dark.png) | ![Hybrid LCL dark theme](images/linux-hybrid-lcl-dark.png) |

See [embedded controls](EMBEDDED-CONTROLS.md) for the implementation, supported
combinations, and documented native-surface restrictions.

## Trusted DFM/LFM form projection

Two equivalent forms are authored separately as a VCL DFM and a Lazarus LFM. Rune draws the standalone window; the native blueprint never appears. In both tests, editing the title, checking **Include in report** and pressing **Apply** call each source handler exactly once. The result label changes in the rendered window.

These are not a matched-theme pair. The Windows test entered `Ω` (144 DPI, dark); the Linux test entered `x` (X11 at 96 DPI, light). Both were captured from the running window, not a headless render.

| Windows / VCL DFM | Linux / LCL LFM |
| --- | --- |
| ![A VCL DFM rendered by Rune](images/windows-dfm-projection.png) | ![An LCL LFM rendered by Rune](images/linux-lfm-projection.png) |

See the [projection guide](PROJECTION.md) for the supported subset. For native
widgets that must retain toolkit-specific behavior, use [embedding](EMBEDDED-CONTROLS.md).

## Reproduce the two shared-source interactions

From the repository root, run the program for your platform, then perform the click described above:

| State | Windows (PowerShell) | Linux (X11) |
| --- | --- | --- |
| [Icon Studio](#private-font-and-svg-ribbon-icons) | `.\build\win64\RuneRibbonGallery.exe --sample icons` | `./build/linux-x64/rune-ribbon-gallery --sample icons` |
| [Markdown link](#from-markdown-to-a-pascal-handler) | `.\build\win64\RuneControlGallery.exe --cpu --page editors --theme light` | `./build/linux-x64/rune-control-gallery --cpu --page editors --theme light` |

The Icon Studio and Markdown link pairs were captured from the then-current 0.4.8 installed build using the CPU renderer (set `RUNE_CPU_FIRST=only` for Icon Studio to reproduce that choice): an addressed window on a private Win32 desktop and an X11 window on a private Xvfb display. They are UI examples, not renderer benchmarks. Icon Studio needs the [private font and Ribbon samples](../examples/pascal/RuneRibbonGallery) shipped beside the executable. The other gallery sections retain earlier genuine captures. The 0.5.0 documentation review verified the image files and found no material change in these demonstrated interfaces; the images are not claimed as new 0.5.0 captures. In particular, the media images above document a GPU-capable **decoded** frame; the CPU rerun does not test video playback.

For the toolkit-specific checks, see the [VCL projection test](../tests/acceptance/verify_projection_vcl_win64.py), [LCL projection test](../tests/acceptance/verify_projection_lcl_x11.py) and [GTK2 embedding test](../tests/acceptance/verify_hybrid_lcl_x11.py). The projection test captures only its own Rune window; the Linux tests isolate input on private Xvfb displays.
