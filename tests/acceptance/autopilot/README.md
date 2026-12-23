# Autopilot acceptance: Field Atlas and the Controls tab

Build the ordinary Win64 app, then run these from the project root:

```powershell
.\build-win64.ps1 -Gui
py -3.12 -B tests\acceptance\autopilot\atlas.py --build
py -3.12 -B tests\acceptance\autopilot\gallery.py
```

The commands above use Windows x64 Python 3.12. Use an interpreter with the MCP SDK (`mcp`), Delphi compiler MCP
configured for RAD Studio 23.0 with the Win64 RTL, and Delphi Autopilot.
Either scenario accepts `--build` to compile the shared instrumented project
through Delphi MCP, or can reuse the fixture that the other run built.
If several compiler profiles are available, use
`--compiler-config <generated mcp_config.json>`. For a private candidate,
`--bundle <directory>` selects its exact DLL and `atlas-samples` instead
of the installed `build/win64` pair.

The test-only project uses the actual Field Atlas Delphi presenter and FMX
Designer resources in `examples/pascal/RuneGuiDemo/`, plus the Rune DLL. It builds in
`target/autopilot/`, outside the demo sources. The production executable does not start
an Autopilot bridge. The tests use Autopilot MCP `attach` and `call_method`
on the PID they started on an **inactive** desktop. The bounded fixture
posts validated messages only to that process's real Rune window; it does
not click Delphi components, call business logic directly or move the real
desktop pointer.

- **Field Atlas:** selection, a Unicode edit, checkbox, Apply, real PNG
  import, Save As, reopen, PNG export, each scroller, resize and normal close.
  The test checks the actual saved JSON and original PNG bytes.
- **Controls:** keyboard tab navigation, live caption, checkbox and progress,
  disabled controls and the PNG list. It checks all three viewport offsets
  across a tab switch, saves an Atlas change from the retained draft and path, tests 640×420-DIP resize, and verifies the saved document.
- **Adaptive layout:** opens the Layout tab through MCP, resizes the real
  Rune client to 640×420, 1120×700 and 940×640 DIP, and saves PNGs. The
  pixel oracle checks docking, anchors and text against the FMX design;
  the relocated button must change the accent after each relevant resize.

These scenarios use the typed-file-path route. For real native file dialogs
and production executable behavior, run the independent tests listed in
the root README. No test claims coverage of physical keyboard layout
switching, IME composition or accessibility.

The build uses `target/autopilot`. Each scenario prints the directory under
`target/autopilot/runs` that contains its JSON and any captures. Private
EXE/DLL copies are removed after the process exits.

