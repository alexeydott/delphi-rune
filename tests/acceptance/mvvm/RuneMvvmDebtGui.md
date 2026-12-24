# Interactive migration debt regression probes

These independent consumers exercise custom native projection adapters, keyed
searchable combo boxes, and responsive dock visibility. They instantiate
trusted source controls and run the actual Rune surface. They are tests, not
SDK components or application examples.

## Reproduction

Windows with RAD Studio 23 Win64, Delphi compiler MCP and Autopilot:

```powershell
python -B tests/acceptance/mvvm/RuneMvvmDebtGuiBuild.py --bridge PATH/TO/Autopilot/Source/Bridge
python -B tests/acceptance/mvvm/RuneMvvmDebtGuiWin.py `
  --exe .tmp/mvvm-debt/gui/win64/RuneMvvmDebtGuiVcl.exe `
  --lib build/win64/rune_bridge.dll `
  --autopilot PATH/TO/Autopilot.Mcp.exe `
  --out .tmp/mvvm-debt/gui/windows-evidence
```

Linux x86-64 with FPC, Lazarus GTK2 (same requirements as
[the original fixture](RuneMvvmGui.md)), Xvfb, XTest and Pillow:

```sh
bash tests/acceptance/mvvm/RuneMvvmDebtGuiBuildLinux.sh
python3 -B tests/acceptance/mvvm/RuneMvvmDebtGuiX11.py \
  .tmp/mvvm-debt/gui/linux64/RuneMvvmDebtGuiLcl \
  build/linux-x64/librune_bridge.so .tmp/mvvm-debt/gui/linux-evidence
```

The executable and matching bridge library are explicit inputs. Each run needs
a fresh receipt directory and can select one mode with `--mode custom`,
`--mode combo`, `--mode dock` or `--mode dockhidden`. With no mode, all four run. A skipped,
incomplete or failed run is not a pass. Record the exact source revision and the
returned executable/library hashes. Never distribute the resulting captures or
artifacts as part of the SDK.

## What the scenarios establish

- **Custom native projection**: unrelated TCustomControl subclasses map through
  explicit registered typed adapters to an ordinary Rune edit and button.
  A real editor change reaches the original native source, normalizes input,
  updates a sibling label and enables a custom button. The real button invokes
  business behavior once. Hidden and disabled actions cannot fire. A candidate
  containing an unregistered derived class may not replace the old generation.
  A released registry must not invalidate an installed projection.
  The button is a compound leaf with an explicitly recognized, terminal
  protected implementation child. The getter read counter stays zero
  throughout. Replacing that child by an otherwise identical new native
  component while keeping the old Rune action visible and enabled must
  consume a real click without giving it to the source or fallback.
  The old document generation remains unchanged.
- **Keyed searchable combo**: two combo boxes share a model collection. Choose
  the second identical label by its position and identity, reject one-way and
  vetoed changes, update the options while the popup is still open, preserve
  the selected key across rename/reorder, and remove the selected option.
  Search text belongs only to the popup; a filtered disabled option is not a
  new selection. Visual changes are checked on both trigger fields.
- **Responsive dock**: a hidden blueprint contains a top dock and client panel.
  An ordinary visible edit is focused, a real keyboard range selection is
  made, and a timer hides the *source* dock. The existing Rune layout shifts
  the client content, without replacing its generation or resetting the edit
  snapshot. Typing must replace the selected character. A second timer shows
  the dock; typing must continue at the existing caret. The second mode starts
  with the dock hidden and runs the reverse visibility cycle. Each stage
  measures all four actual text-field interior edges (3 DIP tolerance), and
  a host resize must widen the anchored field without accumulating drift.
  The Linux driver accepts `--dpi 144` for an independent real high-DPI
  run; it checks the actual native form/surface DPI against the requested one
  and scales XTest inputs from the reported value.
  This tests a supported stock layout, not arbitrary native align handlers,
  arbitrary object-to-object constraints or a hidden widget's focus.

On Windows the driver addresses the real Rune child HWND on an inactive
private desktop. Autopilot reads a published receipt property and activates
unrelated test-shell commands. On Linux XTest uses an isolated Xvfb, and a
read-only timer writes the same state to a fresh directory. Neither driver
injects business events through test-event APIs or hidden source controls.
PrintWindow/XGetImage screenshots are evidence of actual rendered widget
content, not physical monitor scanout or performance measurements. Neither
driver establishes Qt/Wayland support or models IME composition.
