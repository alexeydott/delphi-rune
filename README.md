# delphi-rune

Build desktop interfaces in Delphi or Free Pascal with the [Rune UI engine](https://github.com/anomalyco/rune). Pascal owns the application state and event handlers. Rune draws either a standalone window or a child surface inside an existing toolkit form. The current version is **0.5.0** ([release notes](docs/releases/v0.5.0.md)). Use the Pascal units and native library from the **same build**.

The tagged 0.5.0 reissue adds model binding and projection protocols that the initial 0.5.0 binaries did not support. Its historical identifiers are in the [release notes](docs/releases/v0.5.0.md#compatibility). The development checkout evolves separately: use the matching native library, generated C declarations and Pascal SDK/includes from one validated build. The canonical [SDK contract](sdk/rune_bridge_contract.json) determines compatibility even when the product version and raw export roster are unchanged. Recompile dependent clients; no earlier native library is a feature fallback.

## Licensing

The project's own Rust and Pascal source, including the bridge, SDK wrappers, tests and examples, is available under [PolyForm Noncommercial 1.0.0](LICENSE). Commercial use requires a separate agreement with the copyright holder: [contact alexeydott](COMMERCIAL-LICENSE.md). The same terms apply to the corresponding compiled project code. This is not a blanket license for the repository or its dependencies. See [NOTICE](NOTICE) for scope and [third-party notices](THIRD_PARTY_NOTICES.md) for preserved upstream terms and resources.

PolyForm permits noncommercial use and changes, personal projects without an anticipated commercial application, and use by the specified categories of nonprofit or public institutions. Its distribution and notice conditions still apply. Read the actual license for the precise permissions and obligations. For other use, request a separate agreement rather than assuming that a downloaded DLL or SDK grants commercial rights.

## What you can build

- **Ribbon interfaces.** Load the supported [Office RibbonX markup](docs/RIBBON-UI.md) from a string or stream, or convert an MFC Ribbon Designer resource. Delphi can activate tabs, change commands, populate galleries and update an undo history. User actions return to Pascal handlers. Office is not required. See the [civil-date field contract](docs/RIBBON-DATE.md) and [source-owned date integration and acceptance scope](docs/RIBBON-SOURCE-DATES-PASCAL.md) and the [source-owned SearchBox contract](docs/RIBBON-SEARCH-PASCAL.md).
- **FireMonkey forms rendered by Rune.** Design a form in RAD Studio as a `.fmx` resource. The [FMX adapter](delphi/FmxToRuneJson.pas) projects the loaded form's supported controls, alignment and anchors into the Rune window. It does not run a second FMX window or translate arbitrary FMX styles and resize handlers.
- **VCL and Lazarus form projection.** Load trusted compiled `.dfm` or `.lfm` forms and project a supported control tree into a Rune window. Existing Pascal handlers receive typed control events, and explicitly registered adapters can map selected custom leaves. See [form projection](docs/PROJECTION.md) for the supported subset and layout limitations.
- **Pascal view models.** Bind edits, checkboxes, captions, keyed lists, searchable dropdowns and buttons to published model properties and typed commands. Validators and computed state live in Delphi/FPC rather than in widget callbacks. See [MVVM](docs/MVVM.md) and the [draft editor](examples/pascal/RuneMvvmExample/README.md).
- **Pascal application controllers.** A `TRuneHostController` owns one native host, loads a tree, manages Ribbon and control events, and keeps exceptions on the Pascal side. `TRuneApplication` optionally owns document controllers; VCL, FMX and LCL bindings use their existing application loops without replacing global handlers. See the [controller guide](docs/HOST-CONTROLLER.md).
- **Mixed native and Rune interfaces.** Embed a Rune-rendered Ribbon or control tree in a real VCL, FMX (Windows native presentation, GDI+ parent canvas), or Lazarus GTK2/X11 child surface. Native editors and controls continue to use their own toolkit; the same Pascal model handles both sets of events. See [embedded controls](docs/EMBEDDED-CONTROLS.md) for scope and GPU requirements, and [bounded Ribbon menus](docs/EMBEDDED-POPUPS.md) for the opt-in Win64 VCL presenter, including owner-managed persistent checked menus.
- **Owner-controlled tables.** Pascal owns a bounded, versioned snapshot and accepts typed proposals for selection, sort, column sizing and edits. No automatic dataset navigation or writes. See [owner-controlled tables](docs/OWNER-TABLE.md) and the opt-in [Win64 VCL owner-cell mode](docs/OWNER-CELL.md) with sparse caller-owned artwork and explicit row heights. The [finite column companion](docs/OWNER-HEADER.md) is a separate owner-authoritative settings document with an opt-in compact local toolbar.
- **Typed owner data views.** Use [read-only bounded windows](docs/OWNER-WINDOW.md) for a Win64 VCL page provider, [passive owner trees](docs/OWNER-TREE.md) for stable occurrence outlines, and [owner editor models](docs/OWNER-EDITOR.md) for two related fields. Tree and editor model APIs are portable; native application actions remain explicitly owner-authorized.
- **Desktop controls.** Use text editors, trees, editable tables, dialogs, charts, Markdown and node graphs. The bridge also supports animations, per-window themes and headless PNG export. The [control matrix](tests/RUNE-CAPABILITY-MATRIX.md) lists supported operations and limits.
- **Rendering.** Choose CPU, GPU or Auto. Auto starts on CPU and switches if a hardware adapter is available. Tested: hardware DX12 on Windows; Vulkan on a software adapter on Linux. The stress demo can switch renderers in place. PNG export uses CPU.

## Platforms and compilers

| Target | Tested Pascal compiler | Native library | UI authoring |
| --- | --- | --- | --- |
| Windows x64 | Delphi 12 (RAD Studio 23.0), `dcc64` | `rune_bridge.dll` | FireMonkey/VCL projection or a control tree; Ribbon markup; VCL/FMX native embedding |
| Linux x86-64 (glibc), including WSL2 | Free Pascal 3.2.2 | `librune_bridge.so` | LCL projection, control tree and Ribbon markup; Lazarus GTK2/X11 native embedding; no FireMonkey dependency |

The native library is built with Rust 1.99.1; Pascal consumers of a prebuilt library do not need Rust. For Linux, check the exact ELF's glibc requirement in the SDK provenance. GTK2/X11 is the supported **native embedding** path; this is not a Wayland or Qt embedding SDK.

## Start here

| What you have | First step |
| --- | --- |
| Extracted private SDK | Compile the [headless first client](docs/PRIVATE-SDK.md#start-without-an-ide-project). A successful run verifies the exact library, one Pascal callback and the light theme. |
| Source checkout | Build for [Win64](docs/DEVELOPMENT.md#build-and-run-on-win64) or [Linux x86-64](docs/DEVELOPMENT.md#linux--free-pascal), then run the [Pascal counter](docs/HOST-CONTROLLER.md#build-and-run-the-example). |
| Shared screen state with several controls | Run the [draft editor](examples/pascal/RuneMvvmExample/README.md) and follow the [model-binding guide](docs/MVVM.md). |
| Existing VCL application | Follow the [migration guide](docs/VCL-MIGRATION.md): keep native controls with an embedded Rune surface, or project a supported DFM into a separate Rune window. |

## Examples

Browse the [examples directory](examples/README.md): all runnable Pascal, C and Rust sample applications are grouped by language. The [development guide](docs/DEVELOPMENT.md) explains how to build and run them.

## Windows and Linux screenshots

The paired screenshots below show the same Pascal demo and application state on Windows and Linux. Rune draws the controls; Delphi or FPC handles the events. In the [full gallery](docs/SCREENSHOTS.md), the **hybrid** screenshots are different: VCL, FMX or LCL draws the native siblings, and Rune draws only the embedded Ribbon.

**Ribbon Gallery — light theme:** after undoing two edits, choosing the Orbit cover and selecting an ink color. The document state and callback history are updated by Delphi/FPC.

| Windows • Delphi | Linux • Free Pascal |
| --- | --- |
| ![Ribbon Gallery Studio on Windows, light theme](docs/images/windows-ribbon-studio-light.png) | ![Ribbon Gallery Studio on Linux, light theme](docs/images/linux-ribbon-studio-light.png) |

**Control Gallery — dark theme:** actual syntax-highlighted code editor, multiline notes and rendered Markdown, using a shared Pascal program.

| Windows / Delphi | Linux / Free Pascal |
| --- | --- |
| ![Windows code and Markdown editors](docs/images/windows-gallery-editors-dark.png) | ![Linux code and Markdown editors](docs/images/linux-gallery-editors-dark.png) |

**Control Gallery — light theme:** interactive line and bar charts, and the node graph with real ports and connections.

| Windows / Delphi | Linux / Free Pascal |
| --- | --- |
| ![Windows charts and node graph](docs/images/windows-gallery-data-light.png) | ![Linux charts and node graph](docs/images/linux-gallery-data-light.png) |

**Theme Lab — dark theme:** editable draft, selected list row, checkbox and disabled button. The callback count and last event are updated by Pascal.

| Windows • Delphi | Linux • Free Pascal |
| --- | --- |
| ![Theme Lab on Windows, dark theme](docs/images/windows-controls-dark.png) | ![Theme Lab on Linux, dark theme](docs/images/linux-controls-dark.png) |

**Hybrid native forms.** The same Pascal document model drives real native VCL/FMX/LCL controls and a Rune Ribbon in one window. [See the embedded-control gallery](docs/SCREENSHOTS.md#embedded-rune-ribbon-with-native-pascal-controls).

See [Ribbon icons from a private font and SVG](docs/SCREENSHOTS.md#private-font-and-svg-ribbon-icons), [a Markdown link handled by Pascal](docs/SCREENSHOTS.md#from-markdown-to-a-pascal-handler), and the [Windows FMX Field Atlas](docs/SCREENSHOTS.md#firemonkey-field-atlas-on-windows) in the gallery.

## Benchmarks and stress tests

- [Renderer comparison](benchmarks/rune-compare/README.md): FMX, Delphi through the bridge, and native Rune render the same scene.
- [Animation stress](benchmarks/rune-animation/README.md): three independent applications animate the same adjustable grid.
- [Render stress](benchmarks/render-stress/README.md): scrolling, resize and renderer switching on a virtualized grid.

These tests distinguish renderer-completed frames from monitor presentation. See the [development guide](docs/DEVELOPMENT.md) for build options, demo walkthroughs and acceptance tests.

### Integrated owner grid (development)

The [integrated owner-header development guide](docs/INTEGRATED-OWNER-HEADER-DEV.md) covers the opt-in finite paired grid, native filter row, optional date and flat/paged facets, body actions, width policy, C1 passive child and the separately versioned bounded C2 detail-family contracts. The Windows development demo `RuneGridDemo.exe` presents a synthetic owner-backed grid using the matching Rune bridge. See the [demo guide](WIN64-DEMOS.md). Detached tests do not establish physical toolkit or production migration acceptance.
