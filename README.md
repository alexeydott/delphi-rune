# delphi-rune

Build native windows with Delphi or Free Pascal and the [Rune UI engine](https://github.com/anomalyco/rune). Your Pascal code owns state and handles events; Rune handles layout and drawing. This is an alpha SDK: use the Pascal units and native library from the same build.

## What you can build

- **Ribbon interfaces.** Load the supported [Office RibbonX markup](docs/RIBBON-UI.md) from a string or stream, or convert an MFC Ribbon Designer resource. Delphi can activate tabs, change commands, populate galleries and update an undo history. User actions return to Pascal handlers. Office is not required.
- **FireMonkey forms rendered by Rune.** Design a form in RAD Studio as a `.fmx` resource. The [FMX adapter](delphi/FmxToRuneJson.pas) projects the loaded form's supported controls, alignment and anchors into the Rune window. It does not run a second FMX window or translate arbitrary FMX styles and resize handlers.
- **Desktop controls.** Use text editors, trees, editable tables, dialogs, charts, Markdown and node graphs. The bridge also supports animations, per-window themes and headless PNG export. The [control matrix](tests/RUNE-CAPABILITY-MATRIX.md) lists supported operations and limits.
- **Rendering.** Choose CPU, GPU or Auto. Auto starts on CPU and switches if a hardware adapter is available. Tested: hardware DX12 on Windows; Vulkan on a software adapter on Linux. The stress demo can switch renderers in place. PNG export uses CPU.

## Platforms and compilers

| Target | Tested Pascal compiler | Native library | UI authoring |
| --- | --- | --- | --- |
| Windows x64 | Delphi 12 (RAD Studio 23.0), `dcc64` | `rune_bridge.dll` | FireMonkey form projection or a control tree; Ribbon markup |
| Linux x86-64 (glibc), including WSL2 | Free Pascal 3.2.2 | `librune_bridge.so` | Control tree and Ribbon markup; no FireMonkey dependency |

The native library is built with Rust 1.99.1. To run a first client, follow the [SDK quick start](docs/PRIVATE-SDK.md). To build from source, see [Windows](docs/DEVELOPMENT.md#build-and-run-on-win64) or [Linux](docs/DEVELOPMENT.md#linux--free-pascal).

## Running applications

**Windows: Field Atlas.** The Ribbon and projected FireMonkey form share one Rune window.

![The Illustration Ribbon shows six samples above the Alpine dusk preview and its editable title and caption](docs/images/windows-ribbon.png)

**Linux: Ribbon Gallery.** Free Pascal on X11, showing an imported MFC Ribbon from [Tulip](delphi/demo/RuneRibbonGallery/samples/ribbon-sample-sources.md).

![The Tulip ribbon shows Quick Access icons and contextual tabs above the Clipboard, Action and Object groups](docs/images/linux-ribbon.png)

## Benchmarks and stress tests

- [Renderer comparison](benchmarks/rune-compare/README.md): FMX, Delphi through the bridge, and native Rune render the same scene.
- [Animation stress](benchmarks/rune-animation/README.md): three independent applications animate the same adjustable grid.
- [Render stress](benchmarks/render-stress/README.md): scrolling, resize and renderer switching on a virtualized grid.

These tests distinguish renderer-completed frames from monitor presentation. See the [development guide](docs/DEVELOPMENT.md) for build options, demo walkthroughs and acceptance tests.
