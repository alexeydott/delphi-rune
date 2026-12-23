# Screenshot gallery

Actual Rune windows from the same Delphi and Free Pascal demo sources. Each pair shows the same logical client size, selected controls and requested theme. Windows captures use the host's 150% display scaling; Linux captures use X11 at 100%. The PNGs retain the captured pixels, so their dimensions differ. Select an image to view it at full resolution.

## How the events flow

1. Rune draws the control tree and dispatches input events to the registered Pascal callback.
2. The Delphi or FPC application handles the event, changes its own state, and calls the bridge API.
3. Rune updates the affected UI, including theme, labels, controls and Ribbon command state.

The screenshots below show the actual event receipts: **Recent events** in Ribbon Gallery and **Last event / Callbacks** in Theme Lab. The same source owns this logic on both platforms. See [Ribbon Gallery's action handler](../delphi/demo/RuneRibbonGallery/RuneRibbonGallery.dpr) and [Theme Lab's callback and Route handler](../delphi/demo/RuneThemeDemo/RuneThemeDemo.dpr).

## Ribbon Gallery

### Pascal-owned document and Ribbon actions

The Studio surfaces sample illustrates the two-way bridge. In both applications, a real Undo command removes two Pascal journal entries, restoring **Untitled at (0, 0)** with one remaining undo item. The Orbit cover option and custom studio ink (#8E3B63) are then selected. Rune displays the current controls and the owner-updated document; the recent event history shows all three commands.

| Windows x64 — Delphi 12 | Linux x86-64 — FPC 3.2.2 |
| --- | --- |
| ![Windows Studio document state and callbacks](images/windows-ribbon-studio-light.png) | ![Linux Studio document state and callbacks](images/linux-ribbon-studio-light.png) |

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

[Supported Ribbon features](RIBBON-UI.md) · [Demo source and sample resources](../delphi/demo/RuneRibbonGallery)

## Theme Lab

The same edited text, selected Third row, checked flag and disabled button in both themes. The last event is Choice / select; Pascal reports callback counts 26 (Light) and 27 (Dark) on both platforms. Switching themes preserves the draft and selected row. This demo uses the portable Pascal control tree, not an FMX form.

| Theme | Windows x64 — Delphi 12 | Linux x86-64 — FPC 3.2.2 |
| --- | --- | --- |
| Light | ![Windows Theme Lab, light](images/windows-controls-light.png) | ![Linux Theme Lab, light](images/linux-controls-light.png) |
| Dark | ![Windows Theme Lab, dark](images/windows-controls-dark.png) | ![Linux Theme Lab, dark](images/linux-controls-dark.png) |

[Control API](CONTROLS-PASCAL.md) · [Complete capability matrix](../tests/RUNE-CAPABILITY-MATRIX.md)

## FireMonkey Field Atlas on Windows

This separate Windows-only example shows the Ribbon above a projected FMX form with a sample image gallery.

![Field Atlas Illustration Ribbon and editable document](images/windows-ribbon.png)

[Field Atlas source](../delphi/demo/RuneGuiDemo) · [FMX adapter](../delphi/FmxToRuneJson.pas)

## Additional Ribbon example

The Linux Ribbon Gallery with the imported Tulip sample, Quick Access and contextual tabs.

![Tulip Ribbon on Linux](images/linux-ribbon.png)

[Sample provenance](../delphi/demo/RuneRibbonGallery/samples/ribbon-sample-sources.md)
