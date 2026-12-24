# Review a draft with MVVM

[RuneMvvmExample.dpr](RuneMvvmExample.dpr) is a standalone Pascal application, not an FMX/VCL/LCL form. One `TDraft` class owns the title, review flag and reviewer choices shared by an ordinary list and a searchable dropdown. It derives the status and whether Apply is enabled. All painting and input happen in Rune. `BindDraft` connects the model properties and commands; the view model never calls the bridge.

**Try it:** the initial Apply button is disabled. Enter `Budget`, select Reviewed, then press Apply. The status becomes `Applied: Budget` and Apply is disabled again. Change one character or choose a different reviewer: the same command becomes available again. The two initial rows share the caption `Alex` but have different keys. Choose either in the list or dropdown and the other view follows the same model. Press **Rename / reorder** to change their captions and positions without changing the selected identity. Press **Clear list**, then **Rename / reorder** to refill: no reviewer is selected until you pick one.

In a display-less environment, `--selftest` checks the real native edit buffer, sends native button presses, and verifies that the model keeps or clears the selected key correctly, and probes the accepted native combo options after clearing and refilling. The old option must reject a native selection patch; a same-value diagnostic patch to the new key must succeed. These low-level probes belong only to the headless test; the application itself binds once and changes only the model. The headless check does not claim to verify the highlighted pixels, a physical key press or a pointer click.

## Build and run

The following commands start at the **extracted SDK root**, not inside this example. Use the Pascal units and native library from the same build. In a source checkout replace `bin/win64` with `build/win64` and `bin/linux-x64` with `build/linux-x64`. For the Linux runtime prerequisites, see the [SDK quick start](../../../docs/PRIVATE-SDK.md#start-without-an-ide-project).

**Delphi 12 / Win64:** open [RuneMvvmExample.dproj](RuneMvvmExample.dproj), choose Release and Win64, then Build. The project already references the SDK units. From PowerShell at the root:

```powershell
$env:RUNE_BRIDGE_LIB_PATH = (Resolve-Path .\bin\win64\rune_bridge.dll).Path
$exe = (Resolve-Path .\target\demo-mcp\RuneMvvmExample\Win64\Release\RuneMvvmExample.exe).Path
$p = Start-Process -FilePath $exe -ArgumentList '--selftest' -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "MVVM self-test failed: $($p.ExitCode)" }
& $exe
```

An IDE started earlier will not inherit variables set in this shell. Launch the EXE there, set its IDE run environment, or put the matching DLL next to the executable.

**Free Pascal 3.2.2 / Linux x86-64:** install FPC with the RTL and FCL packages. The example uses no Lazarus widgetset; its GUI needs a working graphical session. Keep generated units out of the SDK sources:

```sh
(
  set -eu
  test -f "$PWD/bin/linux-x64/librune_bridge.so" || { echo "Missing SDK library" >&2; exit 1; }
  mkdir -p target/mvvm-example/units
  fpc -B -O2 -Fudelphi -Fidelphi -FUtarget/mvvm-example/units -FEtarget/mvvm-example \
      -orune-mvvm-example examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr
  RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" ./target/mvvm-example/rune-mvvm-example --selftest
)
```

In a graphical session, run `RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" ./target/mvvm-example/rune-mvvm-example` without `--selftest` to open the editor.

See the [MVVM guide](../../../docs/MVVM.md) to bind a trusted VCL/LCL form layout instead of the sample's JSON tree.
