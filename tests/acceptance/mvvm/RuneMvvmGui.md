# Live MVVM and projection acceptance

These probes are test consumers, not a second implementation of binding. They exercise an actual embedded Rune surface. No hidden source control is driven by a test. Use the matching SDK library from this checkout. No upstream dependency update, GitHub publication or desktop-wide input is needed.

## Windows: Delphi VCL, Rune and Autopilot

Requires RAD Studio 23.0 / Win64, an installed Delphi compiler MCP profile, Autopilot's VCL bridge and MCP executable, and Python 3.11+ with the MCP package. Use fresh evidence directories:

```powershell
python -B tests/acceptance/mvvm/RuneMvvmGuiBuild.py --bridge PATH/TO/Autopilot/Source/Bridge
python -B tests/acceptance/mvvm/RuneMvvmGuiWin.py `
  --exe .tmp/mvvm-wave/gui/win64/RuneMvvmGuiVcl.exe `
  --lib build/win64/rune_bridge.dll `
  --autopilot PATH/TO/Autopilot.Mcp.exe `
  --out .tmp/mvvm-wave/gui/windows-evidence
```

The runner creates an inactive private desktop. It attaches Autopilot to each owned process and reads the live application state through a read-only form property. Pointer and character messages go only to the Rune child HWND, not to native source controls. Win32 client captures check the rendered sibling caption outside the editable/focus area. These are not physical monitor captures or performance measurements.

Both modes check an initially disabled command, immediate canonical readback after each letter, rejection without a model-change notification, Enter without blur, checkbox-to-command enablement, the command sender and exactly-once invocation. In model mode, a derived command guard combines the title and checkbox: clearing only the title must disable the command while the checkbox remains checked. This mode also tests a batched model change, disabled checkbox, failed candidate/route claims, replacement generation, model destruction and independent fallback. Legacy mode keeps the VCL source hidden and checks late disable and password protection. The legacy handler deliberately rejects the first real checkbox toggle. Its rendered check mark must return to its previous state and the next allowed click must work; an unrelated Rune-only edit must remain unchanged until an explicit full reconciliation. Both modes save before/after screenshots and write their results into a common JSON receipt. An incomplete or failed run is not a pass.

## Linux: FPC, Lazarus GTK2 and X11

Requires FPC for Linux x86-64, a matching installed Lazarus GTK2 SDK (or set `LAZARUS_DIR` / `LCL_SDK_ROOT`), the runtime libraries for the embedded bridge, `dbus-run-session`, `xvfb-run`, `xwininfo`, XTest, Python 3 and Pillow. The script uses an isolated Xvfb, not an existing user session:

```sh
bash tests/acceptance/mvvm/RuneMvvmGuiBuildLinux.sh
python3 -B tests/acceptance/mvvm/RuneMvvmGuiX11.py \
  .tmp/mvvm-wave/gui/linux64/RuneMvvmGuiLcl \
  build/linux-x64/librune_bridge.so .tmp/mvvm-wave/gui/linux-evidence
```

GTK and VCL use the same model and the same native source handlers. XTest clicks the actual Rune control; XGetImage checks that the displayed sibling caption changes and saves real PNG captures. A read-only test timer snapshots application state in a fresh local directory. The fixture never injects an application event by calling a view-model setter from the driver. An enabled host-side test button explicitly initiates the independent model-to-view batch. These tests do not establish support for Qt, Wayland or GUI automation on a physical monitor.


## Keyed list scenario

The separate list mode displays two stock Rune lists bound to one model collection: the left list is two-way; the right list is one-way. Two rows initially have the same caption. Separate checks select the second identity, exercise a one-way edit attempt and a model veto, rename/reorder that key, try a disabled row, remove the selected row, and free the model. The same cross-platform checks compare model keys and notification counts with the actual highlighted row of **both** widgets. It learns the selected background from each live widget rather than hard-coding a palette. This proves ordinary GUI behavior, not an unobservable gesture-generation guarantee. On either platform, pass `--mode list` to run only this scenario. Without `--mode`, the runner exercises all three modes and records the executable and bridge-library hashes.
