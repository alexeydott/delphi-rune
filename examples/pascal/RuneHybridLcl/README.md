# RuneHybridLcl

A **Lazarus form**, not a separate Rune window. The top of the form is a GPU-backed Rune Ribbon rendered into its own native GTK2 drawing-area child. The title, notes, category list, checkbox, theme selector and buttons underneath are real LCL controls. Pascal owns the form, event loop and shared document model.

* Edit the native **Document title** and watch the label of the large Ribbon command change. Click that command and the title in the real native editor changes back.
* Use **Options → Mark document** to append to the native memo. **Include document** controls whether the **Mark document** command is available. **Inspect → Report** uses the selected native category and title.
* Choose **System**, **Light** or **Dark** in either interface. **Hide Ribbon** tests mapped visibility. **Recreate surface** asks LCL to recreate the native widget; the Rune session and document survive.
* The embedded dropdown is clipped to the allocated child surface. This is not an overlay above other toolkit windows.

The model owns a portable `TRuneHostController` and routes typed Ribbon handlers in Pascal. `BindRuneLcl(Model.Document, Surface)` connects the drawing area to the loaded document. The surface owns the binding; `WatchErrors` receives retained event exceptions on the GTK thread outside native callbacks. No LCL application hooks or idle poll are required.

## Build

Use FPC and matching Lazarus LCL base + GTK2 widgetset units on x86-64 Linux. The IDE is not required. From the repository root:

```bash
bash build-hybrid-lcl.sh
RUNE_BRIDGE_LIB_PATH="$PWD/build/linux-x64/librune_bridge.so" "$PWD/build/linux-x64/RuneHybridLcl"
```

If Lazarus is not in the default locations, pass `LAZARUS_DIR` pointing to a tree containing `lcl/units/x86_64-linux/gtk2/interfaces.ppu`; for an isolated FPC installation use `FPC_UNITS_DIR` for its architecture-specific unit root. `FPC`, `OUT_DIR` and `UNIT_DIR` are also configurable. Alternatively, point `LCL_SDK_ROOT` at an already extracted Linux SDK; an existing `target/linux/lcl-sdk` is discovered automatically after system locations. The script compiles only the Pascal example, does not install anything and does not rebuild Rust. To build the complete Linux output including this optional demo, use `bash build-linux.sh --lcl`. The shared library must implement the same ABI as the checked-out Pascal SDK. X11, GTK2 and an adapter supported by the embedded graphics layer are required when running.

## GUI acceptance

```bash
python3 tests/acceptance/verify_hybrid_lcl_x11.py \
  build/linux-x64/RuneHybridLcl build/linux-x64/librune_bridge.so \
  --dpi 96 --evidence /path/to/test-evidence
```

The verifier creates a private Xvfb display and checks actual child pixels, native edit text through GTK's clipboard, themes, resize, visibility and handle recreation. Repeat with `--dpi 144`. GTK2's committed text and Rune's physical key events use separate paths. The input fixture checks a composed Unicode character inside the actual Rune editor, single activation, and exactly one native fallback for an unclaimed wheel. Candidate windows and placement for desktop-specific IM engines are not qualified. Native Wayland and Qt widgetsets are not claimed; testing two display starts at different DPI is not proof of a live per-monitor DPI transition.

To test scrolling and editing independently of the Ribbon scene, build the optional fixture with `UNIT_DIR="$PWD/target/lcl-input-check" bash build-hybrid-lcl.sh --with-input-test`; then run `python3 tests/acceptance/verify_hybrid_lcl_input.py target/lcl-input-check/input-test/RuneHybridLclInput build/linux-x64/librune_bridge.so`. The fixture is not a distributed demo.

The same `--with-input-test` build also produces a two-form ancestor-visibility fixture. Verify its observable behavior against the **same library**:

```sh
/usr/bin/python3 -B tests/acceptance/verify_hybrid_lcl_visibility.py \
  target/lcl-input-check/input-test/RuneHybridLclVisibility \
  build/linux-x64/librune_bridge.so --evidence target/lcl-input-check/visibility
```

It hides an intermediate LCL panel while Pascal is still changing the document, reparents the slot into another form, and unmaps each top-level in turn. It requires zero frame callbacks during the confirmed hidden intervals and verifies a real Ribbon action still updates the current native edit after restoration. This does **not** establish zero process CPU usage or desktop-compositor presentation timing.
