# delphi-rune

Build native windows with Delphi or Free Pascal and the [Rune UI engine](https://github.com/anomalyco/rune). Your Pascal code owns state and handles events; Rune handles layout and drawing. This is an alpha SDK: use the Pascal units and native library from the same build.

## What you can build

- **Ribbon interfaces.** Load the supported [Office RibbonX markup](docs/RIBBON-UI.md) from a string or stream, or convert an MFC Ribbon Designer resource. Delphi can activate tabs, change commands, populate galleries and update an undo history. User actions return to Pascal handlers. Office is not required.
- **FireMonkey forms rendered by Rune.** Design a form in RAD Studio as a `.fmx` resource. The [FMX adapter](delphi/FmxToRuneJson.pas) projects the loaded form's supported controls, alignment and anchors into the Rune window. It does not run a second FMX window or translate arbitrary FMX styles and resize handlers.
- **VCL and Lazarus form projection.** Load trusted compiled `.dfm` or `.lfm` forms and project a supported control tree into a Rune window. Existing Pascal handlers receive typed control events. See [form projection](docs/PROJECTION.md) for the supported subset and layout limitations.
- **Pascal application controllers.** A `TRuneHostController` owns one native host, loads a tree, manages Ribbon and control events, and keeps exceptions on the Pascal side. `TRuneApplication` optionally owns document controllers; VCL, FMX and LCL bindings use their existing application loops without replacing global handlers. See the [controller guide](docs/HOST-CONTROLLER.md).
- **Mixed native and Rune interfaces.** Embed a Rune-rendered Ribbon or control tree in a real VCL, FMX (Windows native presentation, GDI+ parent canvas), or Lazarus GTK2/X11 child surface. Native editors and controls continue to use their own toolkit; the same Pascal model handles both sets of events. See [embedded controls](docs/EMBEDDED-CONTROLS.md) for scope and GPU requirements.
- **Desktop controls.** Use text editors, trees, editable tables, dialogs, charts, Markdown and node graphs. The bridge also supports animations, per-window themes and headless PNG export. The [control matrix](tests/RUNE-CAPABILITY-MATRIX.md) lists supported operations and limits.
- **Rendering.** Choose CPU, GPU or Auto. Auto starts on CPU and switches if a hardware adapter is available. Tested: hardware DX12 on Windows; Vulkan on a software adapter on Linux. The stress demo can switch renderers in place. PNG export uses CPU.

## Platforms and compilers

| Target | Tested Pascal compiler | Native library | UI authoring |
| --- | --- | --- | --- |
| Windows x64 | Delphi 12 (RAD Studio 23.0), `dcc64` | `rune_bridge.dll` | FireMonkey/VCL projection or a control tree; Ribbon markup; VCL/FMX native embedding |
| Linux x86-64 (glibc), including WSL2 | Free Pascal 3.2.2 | `librune_bridge.so` | LCL projection, control tree and Ribbon markup; Lazarus GTK2/X11 native embedding; no FireMonkey dependency |

The native library is built with Rust 1.99.1. To run a first client, follow the [SDK quick start](docs/PRIVATE-SDK.md). To build from source, see [Windows](docs/DEVELOPMENT.md#build-and-run-on-win64) or [Linux](docs/DEVELOPMENT.md#linux--free-pascal).

## Examples

Migrating an existing application? Start with [VCL migration](docs/VCL-MIGRATION.md) to choose between native embedding and form projection.

Browse the [examples directory](examples/README.md): all runnable Pascal, C and Rust sample applications are grouped by language. The [development guide](docs/DEVELOPMENT.md) explains how to build and run them.

## Windows and Linux screenshots

The [full screenshot gallery](docs/SCREENSHOTS.md) includes paired DFM/LFM projection and native embedding captures. The same Pascal demos, with the same controls and application state on both platforms. Rune renders the windows; Pascal receives the callbacks and decides what to update.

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

[Full screenshot gallery: Ribbon, input controls, rich editors, data, and themes](docs/SCREENSHOTS.md). See the [FMX Field Atlas example](docs/SCREENSHOTS.md#firemonkey-field-atlas-on-windows) for form projection.

**Ordinary and rich controls.** The portable RuneControlGallery runs the same Pascal UI owner on both platforms. See the [inputs, data navigation, code, Markdown, charts and graph screenshots](docs/SCREENSHOTS.md#ordinary-and-rich-control-gallery).

## Benchmarks and stress tests

- [Renderer comparison](benchmarks/rune-compare/README.md): FMX, Delphi through the bridge, and native Rune render the same scene.
- [Animation stress](benchmarks/rune-animation/README.md): three independent applications animate the same adjustable grid.
- [Render stress](benchmarks/render-stress/README.md): scrolling, resize and renderer switching on a virtualized grid.

These tests distinguish renderer-completed frames from monitor presentation. See the [development guide](docs/DEVELOPMENT.md) for build options, demo walkthroughs and acceptance tests.
