# delphi-rune capability and regression checklist

This matrix is scoped to the pinned Rune revision in `Cargo.toml`, Delphi
RAD Studio 23 Win64, and the bridge's documented Linux/FPC subset. "Mapped"
means there is a bridge contract, not that every feature of the upstream
widget or the stock FMX control is translated.

| Area | Mapped / exercised in the Win64 showcase | Scope boundary |
| --- | --- | --- |
| Original controls and layout | Atlas, Controls and Layout: native input, text, lists, images, three scroll modes, control anchors and docking, resize and relocated hit targets | An FMX form is a blueprint, not a second visible window or a complete FMX runtime. Generic FMX focus, `HitTest`, tab-order and clipping properties are not a full fidelity contract. |
| Text and typed inputs | Single-line and multiline editing, revisions, slider/range, radio/switch, searchable combo, numeric/date/RGB values | No password widget or secret-valued snapshot; protect such input outside the bridge. Single-line MaxLength uses UTF-16; memo MaxLength, FilterChar and CharCase are not translated. The stock date adapter represents a single calendar date. The separate typed widgets below support ranges and times. RGB is opaque. |
| Navigation and data | Tree, stable selection, table sorting and column resize, splitter and disclosure; native TabStrip with nested Designer-authored TTabItem contents and silent owner selection | In-cell text editing is opt-in for writable string columns; no formula or typed non-text editor. Page contents support Top/Bottom/None; FMX dot indicators and slide transitions are not reproduced. Legacy header-only strips remain supported. Empty space inherits the parent surface unless a fill is authored. |
| Ribbon | Import Ribbon XML from a string or stream; owner patches, snapshots and user events, editable inputs, galleries, palettes, QAT, Backstage and contextual tabs | A documented RibbonX subset, not Office automation. MFC markup does not include the original application resources. See [Ribbon](../docs/RIBBON-UI.md). |
| Ordinary widgets | Link, Badge, Divider, Card, Accordion, SegmentedControl, Spinner, Loader, Skeleton, ProgressCircle, DateRange, Time, DateTime, HoverCard, Drawer and Sheet | Sixteen typed widgets, not generic FMX mappings. See the [contracts](../docs/CONTROLS-WAVE4.md) and [Pascal API](../docs/CONTROLS-PASCAL.md). |
| Rich controls | Chart, Code Editor, Markdown, Media and Node Graph, with Delphi owner state and native events | The editor does not execute code; Markdown links go to the owner. Local video needs a capable GPU compositor and system decoder. The [rich control guide](../docs/CONTROLS-RICH-PASCAL.md) specifies supported operations and failure modes. |
| Accessibility | Windows UI Automation exposes named Rune elements and supports invoking the showcase navigation | A working UIA provider is not certification of every widget or screen reader; Linux/FPC keeps its existing feature set. |
| Overlays | Context menu, hint, popover, toast, modal with normal focus restoration | Authored overlay action content is not a general embedded form. Context/tooltip metadata currently targets the documented button adapter. Native file dialogs are Delphi/Win32. |
| Events and graphics | Internal drag, pointer observation, Windows external file paths, scoped shortcuts, pointer down/end on the marked background, vector paths, static SVG and spring movement | No system-wide hotkeys, arbitrary SVG animation or scripting, or automatic opening/execution of dropped files. File path delivery is not content ingestion. |
| Offscreen | Fixed-size static PNG and pixel/snapshot checks | No live focus, transient window overlays, physical input or animation clock in a static export. Win64 and Linux do not share the FMX Designer. |

This matrix does not imply full upstream coverage; for example, there is no
general timeline editor. For a proposed addition, require a Delphi authoring entry point,
a stable wire contract, a demo action with observable results, and a negative
or boundary case. A widget screenshot alone does not establish support.

## Projection is not native embedding

The Win64 showcase above exercises Rune controls; it is not the complete list of native VCL/LCL controls that the designer adapter can project. A trusted DFM/LFM projects only its [documented form, panel, label, button, plain edit and two-state checkbox subset](../docs/PROJECTION.md). Keep data-aware, owner-drawn or other unsupported controls native alongside a [Rune child surface](../docs/EMBEDDED-CONTROLS.md). A successful JSON import alone proves neither native event parity nor correct resizing.

For Linux GTK2/X11, CI checks real ancestor hide/show and reparenting separately from the LFM layout and interaction tests. See [CI coverage](../ci/README.md#what-linux-ci-actually-exercises) for the exact boundary.

## Reproduced limitation: SVG fidelity on expansion

SVG is rendered once at the authored size and fitted to the live layout. A very
small Designer geometry enlarged by alignment or DPI can visibly blur dense
vector detail. A Win64 test with ten alternating black/white strips produced
19 transitions at a 128 DIP design size, 11 at 8 DIP, and none at 1 DIP when
rendered into otherwise identical 600×300 client windows. The snapshot budget
is shared across the tree; do not address this by unconditionally increasing
every SVG bitmap. A future resize-aware cache must be bounded and must retain
fixed-geometry PNG output.

## Regression gates

1. Build the matching Win64 DLL and both Delphi executables. Run the normal Rust
   suite, Delphi contract tests, and the independent FMX layout oracle.
2. Launch the release executable with no arguments on a private desktop.
   Check the atlas, extended tabs, resize, shell window eligibility and close.
   The native shell eligibility test does not drive Explorer's actual taskbar
   preview or Alt+Tab UI.
3. Run all extended Autopilot profiles, with the exact loaded DLL verified
   in each process. Keep a separate extracted-archive check and Visual C++ import
   audit.
4. Rebuild the Linux shared library separately before claiming parity. Smoke-test
   the FPC notebook and an actual call to the extended ABI. Xvfb checks X11,
   not a Wayland compositor and not FireMonkey.

### Authored tab pages

On the data page choose the view settings tab, then press Reset. The second page and its button live inside the FMX tab item, not in a sibling layout. The outer feature categories likewise own their frames. Returning to the catalogue restores the tree and grid. The fixed PNG paints only the selected page, clips it to the FMX page bounds and honors ancestor scrolling.

`RuneDataProbe.dpr` (invoked by `data_nav_native.py` with its log path and `--designer`) checks an inactive page's owner patch, lookup, selection, real Delphi OnClick and stale-input rejection. The `data` Autopilot profile drives both levels using real header clicks, then invokes Reset from the inner page.
