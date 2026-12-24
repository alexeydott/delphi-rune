# Real typed-family projection acceptance

The test is an isolated synthetic VCL/LCL consumer. It registers an ordinary
custom slider/number family adapter and a compound keyed-combo family adapter.
The application owns their values and commands, while the actual visible Rune
surface handles the gestures. The hidden compound has an instrumented
protected native implementation child. Its getter must never be read.

This does not use a synthetic native event injection API or an application
production component. The Windows driver uses PID-scoped Autopilot for fixture
shell commands and state, device-independent input addressed to the real Rune
child HWND, and PrintWindow pixel witnesses on a private desktop. The Linux
driver uses a private GTK2/Xvfb XTest display and XGetImage pixel witnesses.
Run only against the matching compiled bridge; a failed or incomplete run is
not a pass. Captures and state receipts are local temporary artifacts.

## Reproduction

Compile RuneProjectionFamiliesGuiVcl.dproj using the matching RAD Studio
Win64 toolchain, Delphi compiler MCP and installed Autopilot bridge. Set
AUTOPILOT_BRIDGE to the Autopilot Source/Bridge directory. The default output
is .tmp/projection-family-gui/win64/RuneProjectionFamiliesGuiVcl.exe.
Then run:

    python -B tests/acceptance/mvvm/RuneProjectionFamiliesGui.py --exe .tmp/projection-family-gui/win64/RuneProjectionFamiliesGuiVcl.exe --lib PATH/TO/rune_bridge.dll --autopilot PATH/TO/Autopilot.Mcp.exe --out .tmp/projection-family-gui/win-evidence

For FPC 3.2.x and matching Lazarus GTK2 units, from the repository root:

    sdk=${LCL_SDK_ROOT:-"$PWD/target/linux/lcl-sdk"}
    target="$(fpc -iTP)-$(fpc -iTO)"
    laz="${LAZARUS_DIR:-$sdk/usr/lib/lazarus/4.4}"
    out="$PWD/.tmp/projection-family-gui/linux64"
    mkdir -p "$out/units"
    args=("-Fu$laz/lcl/units/$target/gtk2" "-Fu$laz/lcl/units/$target"
          "-Fu$laz/components/lazutils/lib/$target" "-Fu$laz/packager/units/$target")
    for dir in "$sdk"/usr/lib/*/fpc/"$(fpc -iV)"/units/"$target"/*; do
        [[ ! -d "$dir" ]] || args+=("-Fu$dir")
    done
    fpc -B -Mdelphi -O2 -dLCL -dLCLgtk2 "-Fu$PWD/delphi" "-FU$out/units" "-FE$out" "${args[@]}" tests/acceptance/mvvm/RuneProjectionFamiliesGuiLcl.lpr
    python3 -B tests/acceptance/mvvm/RuneProjectionFamiliesGui.py --exe "$out/RuneProjectionFamiliesGuiLcl" --lib PATH/TO/librune_bridge.so --out .tmp/projection-family-gui/linux-evidence --dpi 144

Use the actual installed or locally extracted matching Lazarus directory;
the cached path above is just the project's existing local SDK convention.

## Assertions

- Actual slider input invokes the original source once, then disable/reset,
  blocked click and re-enable preserve the source value and generation.
  A single held-pointer drag crosses multiple accepted steps without an
  unnecessary owner echo cancelling the native gesture.
- Number stepping deliberately canonicalizes odd native proposals to even
  source values. A second real step proves native display reconciliation:
  after the source accepted 12, the next proposal must be 13, not 12.
  A live source veto must leave source state unchanged and reconcile the
  view under psAfterSourceEvent; after clearing that veto (without an
  explicit refresh), the next real step must again propose the rejected 15.
  Hidden number clicks are inert, and subsequent visible input resumes.
- Duplicate combo captions select the distinct exact key. A source-updated
  caption and dynamic reordered options produce real rendering witnesses and
  preserve the accepted key. Disabled choices and an old popup draft cannot
  masquerade as a committed selection.
- A same-name replacement of the compound implementation child retires the
  old route; actual input is consumed without an authored callback or
  application fallback, and the real closed-caption glyph pixels must
  return to the last synchronized owner caption, not the unaccepted native
  selection. The test detaches the old surface, loads a new
  generation and rebinds the same host control. An old popup draft cannot
  replay, and fresh current-source interaction succeeds. Clearing selection
  draws the authored closed prompt before a new genuine choice.
- The protected child getter, wrong source sender, fallback and fault
  counters remain zero throughout. Visual evidence and the subsequent real
  numeric proposal establish display reconciliation; source telemetry alone
  is not a native framebuffer or ordinary-input-readback API.
