# Project a Lazarus form into Rune

`RuneProjectionLcl` displays a standalone Rune window, not a native GTK child surface. The normally compiled LFM stays hidden. Its Lazarus `TEdit.OnChange`, `TCheckBox.OnChange`, and `TButton.OnClick` remain the application logic. Native form and control instances remain owned by the application.

The default **responsive** layout stretches the editor and retains the Apply button against the right edge. Pass `--responsive` explicitly if desired. Applications that need a fixed snapshot can pass `rpmFixed` to the same SDK helper. Without other arguments the program launches without writing a report.

```pascal
LoadLclForm(Host, Blueprint, '', rpmResponsive);
Host.RunStandalone('LCL LFM projected by Rune', 510, 300);
```

`LoadLclForm` validates before replacing the controller's current document. It binds supported events to the current source generation; no manual event forwarding or string dispatch is needed. The compiled source's application-level change notification calls `Host.SetText` to update the visible status label. Protected edits and unsupported layouts fail with structured diagnostics instead of silently changing behavior.

The Linux x86-64 FPC entry point uses `EnterRuneFpcFloatEnvironment` and restores the complete prior floating-point state in the matching `finally`, after the host and hidden source form have been disposed. The older mask-only scope is not equivalent: it does not restore the caller's sticky exception flags or enter native code in round-to-nearest mode. The normal application still owns its event loop and form.

### Build and run the included Linux example

The private SDK contains this complete LPR and compiled-form sources; no
Lazarus project file or repository build script is needed. Use Linux x86-64
with Free Pascal 3.2.2, Lazarus and its GTK2/X11 units. Install the matching
[compiler and X11 prerequisites](../../../docs/HOST-CONTROLLER.md#minimal-native-application-examples),
and set `LAZARUS_DIR` to the installed Lazarus root (the directory containing
`lcl/`, `components/` and `packager/`). If you use an isolated FPC installation,
optionally set `FPC_UNITS_DIR` to its additional `units/x86_64-linux` directory;
otherwise leave it unset.

From the extracted SDK root, in Bash:

```bash
(
  set -e
  : "${LAZARUS_DIR:?Set LAZARUS_DIR to your Lazarus installation}"
  arch=x86_64-linux
  extra=()
  if [ -n "${FPC_UNITS_DIR:-}" ]; then
    [ -d "$FPC_UNITS_DIR" ]
    for d in "$FPC_UNITS_DIR"/*; do
      [ ! -d "$d" ] || extra+=("-Fu$d")
    done
  fi
  mkdir -p out/projection-lcl/units
  fpc -B -Mobjfpc -dLCL -dLCLgtk2 -Fudelphi -Fidelphi \
      -FUout/projection-lcl/units -FEout/projection-lcl \
      -Fu"$LAZARUS_DIR/lcl/units/$arch/gtk2" \
      -Fu"$LAZARUS_DIR/lcl/units/$arch" \
      -Fu"$LAZARUS_DIR/components/lazutils/lib/$arch" \
      -Fu"$LAZARUS_DIR/packager/units/$arch" \
      "${extra[@]}" examples/pascal/RuneProjectionLcl/RuneProjectionLcl.lpr
)
```

Only after successful compilation, launch on an X11 desktop:

```sh
RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" out/projection-lcl/RuneProjectionLcl
```

For a full source checkout, use the same commands from the repository root
with `build/linux-x64/librune_bridge.so` instead. The full checkout's optional
LCL demo builder is a separate convenience, not part of the SDK.

For automated checks, start a new X11 display (or a private Xvfb) and pass
`--self-test OUT` to the executable; this runs negative and CPU-render checks.
`--gui OUT` opens the same real Rune window with opt-in evidence output. This
is an LCL GTK2/X11 example, not Qt or Wayland support. See
[projection support](../../../docs/PROJECTION.md) for the exact control and layout subset.


### Native input and close behavior

Supported controls use the same keyboard traversal order as their projected tree. A button or checkbox uses its caption as plain display text: write `Save && send` for a literal ampersand. A label with `ShowAccelChar=False` keeps its caption verbatim. Authored mnemonics (such as `&Save`), label `FocusControl`, keyboard filters (including UTF-8 input), enter/exit handlers, and attached main or popup menus are rejected rather than silently ignored. An unused menu component does not affect the form.

A user closing the standalone window asks the live source form's `CloseQuery`, followed by the document's own close policy. Either may veto. The adapter does not invoke `Form.Close`, synthesize `OnClose`, or destroy the blueprint. If the application has already destroyed the blueprint, only the document policy applies; destruction during a query vetoes that attempt. Rebuild the projection after changing names, parents, traversal, or projected properties. Events addressed to a removed or reparented control cannot call a replacement at the same tree position.

Rejected input reports a component class, name when known, structural path and property. The diagnostic does not include field contents. Inspect `TLclRuneProjection.Diagnostics` for the full list.
