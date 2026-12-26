# Pascal examples

Start with the [controller counter](RuneControllerDemo/RuneControllerDemo.dpr) to create a window and handle a button in Pascal. It runs with Delphi on Windows or Free Pascal on Linux. Pass `--headless-out counter.png` to render the same scene without opening a window. For direct C ABI calls from Pascal, see [RuneSdkExample.dpr](RuneSdkExample.dpr).

For a stateful screen, start with the [MVVM draft editor](RuneMvvmExample/README.md). The same model, edit, checkbox, status and guarded Apply command run on Delphi/Win64 and FPC/Linux; `--selftest` exercises the native document without opening a window.

For finite owner tables with independently typed column settings, see the
[Win64 VCL column companion](RuneHeaderCompanionExample/README.md). Its pure
mode checks model and local pane contracts without loading the bridge;
physical compact expansion and collapse require separate actual native
verification.

## Forms and native controls

| Task | Windows (Delphi) | Linux (Free Pascal) |
| --- | --- | --- |
| Put a Rune Ribbon next to a native edit and button in one window | [VCL](RuneControllerVclExample/) or [FireMonkey](RuneControllerFmxExample/) | [Lazarus GTK2/X11](RuneControllerLclExample/) |
| Use a shared document model with a native form and a Rune Ribbon | [VCL](RuneHybridVcl/) or [FireMonkey](RuneHybridFmx/) | [Lazarus GTK2/X11](RuneHybridLcl/) |
| Reuse a compiled form and its Pascal event handlers, but let Rune render the controls | [VCL DFM](RuneProjectionVcl/) | [Lazarus LFM](RuneProjectionLcl/) |
| Project a FireMonkey form into Rune | [Field Atlas](RuneGuiDemo/) or [headless PNG](RuneHeadlessDemo/) | Not an FMX target |

The first two rows keep real toolkit controls. In the projection examples the source form stays hidden; the visible controls are Rune's. See [native embedding](../../docs/EMBEDDED-CONTROLS.md) and [supported form projection](../../docs/PROJECTION.md) for the different layout and event contracts.

## Ribbon and controls

| Example | What to inspect |
| --- | --- |
| [Ribbon demo](RuneRibbonDemo/) | Load RibbonX markup and update the Ribbon from a Pascal handler. |
| [Ribbon gallery](RuneRibbonGallery/) | Switch between authored and converted layouts. [Sample provenance and notices](RuneRibbonGallery/samples/ribbon-sample-sources.md). |
| [MFC converter](MfcRibbonToRibbonX/) | Convert an MFC Ribbon resource to the supported RibbonX dialect and inspect its conversion report. |
| [Control gallery](RuneControlGallery/) | Ordinary and rich controls, including charts, a code editor and a Markdown view. |
| [Theme demo](RuneThemeDemo/) | Switch between System, Light and Dark and observe control states. |
| [FPC demo](RuneFpcDemo/) | A small Linux application with `--gui` and `--png FILE` modes. |
| [RuSigns Bridge](RuneSignsBridge/) and [RuSigns FMX](RuneSignsFmx/) | Windows glyph catalogues using a private RuSignsFont. |

## Performance examples

- [Render stress](RuneRenderStress/): Delphi application with separate FMX and Rune modes.
- Scene comparison: [Delphi bridge](RuneCompareBridge/) and [FMX](RuneCompareFmx/). The [benchmark harness](../../benchmarks/rune-compare/) also covers native Rune.
- Animation comparison: [Delphi bridge](RuneAnimationBridge/) and [FMX](RuneAnimationFmx/). Use the [animation harness](../../benchmarks/rune-animation/) for the comparable workload and measurements.

[Shared units](shared/) are private to the examples; the SDK units live in [`delphi/`](../../delphi/). The [SDK quick start](../../docs/PRIVATE-SDK.md) covers the packaged subset; the [build guide](../../docs/DEVELOPMENT.md) covers the complete source checkout. C examples are in [`examples/c/`](../c/).
