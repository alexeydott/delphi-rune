# Rune showcase: native interaction acceptance (Windows)

Prerequisites: matching 64-bit Delphi/Rune checkout and built package with its sample assets, Windows 10/11, Python 3.12 with the MCP client library, the project's configured RAD/Delphi compiler MCP and Delphi Autopilot bridge. The native-only test uses the same standard-library helpers as the existing gallery tests and does not depend on either MCP server.

From the repository root:

```powershell
py -3.12 -B tests/acceptance/features_native.py build/win64/RuneGuiDemo.exe
py -3.12 -B tests/acceptance/autopilot/features/run.py build/win64
# To repeat only genuine Shell input and shortcut checks:
py -3.12 -B tests/acceptance/autopilot/features/run.py build/win64 --profiles events
```

The first command launches the **unchanged release executable with no arguments** on an inactive private desktop, selects all four sections, resizes the real Win32 window to 640×420, 940×640, and 1120×700 DIP and captures its drawing, SVG and motion. The second stages an **instrumented copy** of the matching Delphi source in `target/feature-acceptance`; the original source and installed binaries are not modified. The staged executable runs the normal Delphi presenter and production Rune bridge. The recorder observes normal application events **only after real dispatch**; window-scoped input is delivered through the Autopilot MCP. Each run verifies the exact loaded DLL path in its own PID using Windows' module snapshot and records its SHA-256 separately from the release and instrumented executable hashes. Source drift at instrumentation points fails the test instead of silently substituting expected data.

- Inputs: Unicode multiline editing, two handles, radio and toggle semantics, external Delphi reset, hidden-field guards, and the popup/editable fields.
- Pointer: ordinary panel down/end, release outside the panel, and child input ownership without duplicate drag or button actions.
- Grid: live F2/Enter/Tab, discarded Escape drafts, Unicode accepted twice via Delphi and a read-only column.
- Data: selected stable row/tree keys, both sort directions, the real column grip without accidental sorting, splitter and section, nested tab and reset.
- Overlays: actual right click and menu action, hover/leave, outside dismissal, nonmodal timer, blocked background shortcuts, return of keyboard focus after closing the modal.
- OS events: actual Windows Shell multi-file `IDataObject` containing two disposable Unicode paths. The fixture obtains the **already-registered OLE IDropTarget** of its own Rune HWND on its own STA thread. It checks ordered paths in the normal Delphi handler, COPY over the zone, no delivery outside or after cancel/tab change; neither fixture file may change. It does not fake a callback, send `WM_DROPFILES`, install a global hook or move the user's cursor. It exercises the real Shell data format and drop interface, **not** a physical mouse drag in Explorer or IME input. The fixture checks its process/thread/target for every operation and fails closed if Windows does not publish an in-process OLE drop-target property.
- Graphics: a Delphi action changes real vector pixels but not the SVG; multiple separate visible marker positions distinguish animation from a jumped destination. 
- All contacts are private test processes; no global keyboard/mouse or desktop switch. Reports and PNG evidence are generated in ignored `target/feature-acceptance/evidence`. Do not commit generated files; remove the disposable test directory when its evidence is no longer needed. No claim is made about other monitor DPIs, a clean OS, Linux rendering or a literal Explorer drag.
