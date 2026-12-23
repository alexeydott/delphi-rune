# Win64 toolkit controller acceptance

These are development fixtures, not retail demos. The FMX and VCL probes each create two real forms, a Rune-rendered child and genuine toolkit controls under the process's ordinary message loop. The Python runners send Win32 events to controls on a private desktop and address Autopilot by process ID. These checks do not use the interactive cursor or claim to measure what the monitor presents.

## Build

Requirements: RAD Studio 23 with the Win64 RTL and the relevant frameworks, the matching SDK DLL, the official Autopilot bridge source and its MCP server, Python with `mcp`. From a RAD command prompt in the repository root:

```cmd
msbuild tests\acceptance\controller\fmx\RuneControllerFmxProbe.dproj /t:Build /p:Platform=Win64 /p:Config=Release /p:AUTOPILOT_BRIDGE="C:\path\to\autopilot\Source\Bridge"
msbuild tests\acceptance\controller\vcl\RuneControllerVclProbe.dproj /t:Build /p:Platform=Win64 /p:Config=Release /p:AUTOPILOT_BRIDGE="C:\path\to\autopilot\Source\Bridge"
```

The Delphi Compiler MCP can compile those same projects and MSBuild properties. By default EXEs and DCUs go under `target/controller-qa/<project>/Win64/Release`. The fixtures never go into a published package.

## Run

```powershell
$env:RUNE_BRIDGE_LIB_PATH = (Resolve-Path 'build/win64/rune_bridge.dll').Path
$env:AUTOPILOT_MCP = 'C:\path\to\Autopilot.Mcp.exe'
$qa = 'tests/acceptance/controller'
$bin = 'target/controller-qa'
python -B "$qa/fmx/acceptance.py" --exe "$bin/RuneControllerFmxProbe/Win64/Release/RuneControllerFmxProbe.exe" --out target/fmx-binding-check
python -B "$qa/vcl/acceptance.py" --exe "$bin/RuneControllerVclProbe/Win64/Release/RuneControllerVclProbe.exe" --out target/vcl-binding-check
python -B "$qa/fmx/canvas_rejection.py" --exe "$bin/RuneControllerFmxProbe/Win64/Release/RuneControllerFmxProbe.exe" --out target/fmx-canvas-check
```

`--lib` and `--autopilot` may replace the respective environment variables. Each receipt directory must be new. The negative FMX test deliberately runs a separate process with the unsupported default Direct2D parent rather than changing the caller's global setup. To exercise the noninstrumented source example, compile `examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dproj` and run `fmx/example_smoke.py --exe <example.exe> --lib <rune_bridge.dll> --out <new-directory>`.

For a matching smoke of the noninstrumented VCL binding, run `vcl/example_smoke.py --exe <RuneControllerVclExample.exe> --lib <rune_bridge.dll> --out <new-directory>`. Pass `--kind projection` with `RuneProjectionVcl.exe` to verify a standalone projected DFM window with no visible source form.

### Surface diagnostics and retry in the Win64 starters

From the checkout on a Windows desktop with RAD Studio 23, a working embedded GPU backend and Python's `mcp` module, run:

```powershell
.\build-all-win64.ps1 -StageOnly -EmbeddedGuiAcceptance
```

This optional local gate builds the two ordinary starter DPROJs into the temporary QA directory against the same staged DLL. It runs each starter's healthy smoke and `surface_recovery_win64.py`; it does not add either starter EXE to the retail package. Hosted CI does not supply Delphi or verify these native windows.

To test a freshly built example without a full native rebuild, run the following from the repository root, replacing the EXE paths with those built for this DLL:

```powershell
$qa = 'tests/acceptance/controller'
$lib = (Resolve-Path 'build/win64/rune_bridge.dll').Path
python -B "$qa/surface_recovery_win64.py" --toolkit fmx --exe 'target/demo-mcp/RuneControllerFmxExample/Win64/Release/RuneControllerFmxExample.exe' --lib $lib --out target/fmx-surface-recovery
python -B "$qa/surface_recovery_win64.py" --toolkit vcl --exe 'target/demo-mcp/RuneControllerVclExample/Win64/Release/RuneControllerVclExample.exe' --lib $lib --out target/vcl-surface-recovery
```

The test uses the real Ribbon button and native edit without instrumentation or global mouse input. Twice in each ordinary process it asks only the test's child window for a 40,000 x 16 pixel surface, beyond the bridge's 32,768-pixel limit. It checks the nonmodal error, edits the native draft, restores the normal size, presses the actual native **Retry Rune view** button, and checks that the original Ribbon action reaches the owner again. This is a reproducible resize rejection, not a graphics driver loss or an automatic CPU fallback test.

The controller matrix covers message/delegate preservation, isolation of two forms, per-binding and application fallback error handling, retired receivers, rejection of disposal during callbacks, one deferred delivery during another controller's nested dispatch, raw same-address adapter replacement, hide/restore, handle recreation and closure from either owner order. A pass demonstrates the behavior tested on that installed DLL; it does not replace physical-input or compositor qualification.
