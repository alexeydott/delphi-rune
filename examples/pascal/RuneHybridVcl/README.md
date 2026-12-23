# Hybrid VCL + Rune Ribbon

`RuneHybridVcl.exe` is a Delphi VCL application. Its top strip is a real Rune Ribbon drawn in a `TRuneVclHost` child window. The title editor, notes memo, category list, checkbox and push buttons are actual VCL controls. They are not translated into Rune nodes. Both use the same Pascal-owned document as the FMX and Lazarus examples.

* Edit **Title**: the caption of the Ribbon's **Apply** command changes. Click that command to write back to the VCL edit.
* With keyboard focus in the Ribbon, tap **Alt** (or **F10**), then **H, O** to open Options. **Esc** closes it. Tab past the last Ribbon control to return to the native editor; **Shift+Tab** goes back. **Ctrl+Shift+Enter** runs the native Apply command from inside or outside the Ribbon.
* In the Ribbon, choose **Options → Mark document**, or **Inspect → Report**. The command updates the native memo. The native **Include in report** checkbox controls whether Mark is enabled.
* Switch **System / Light / Dark** in **Home → Theme**. The Rune host policy applies to the embedded surface; this demo explicitly recolors its native text fields. Native OS buttons keep their Windows rendering.
* **Recreate surface** replaces the child HWND, not the application, document or Rune session. Resizing, hiding or minimizing is managed by the Win32 adapter.

## Build and host

Open `RuneHybridVcl.dproj` in Delphi and build **Win64**. Use the same revision of the Pascal SDK and `rune_bridge.dll`. Put the canonical DLL beside the executable, or set `RUNE_BRIDGE_LIB_PATH` to its absolute pathname. The embedded Rune layer needs a working graphics adapter; a top-level Rune window is not substituted on failure.

For a new VCL application, create a `TRuneHostController` and load its tree. Parent a `TRuneVclHost` in your form, set `Align` or `Anchors`, then call `BindRuneVcl(Document, Slot)` from `RuneControllerVcl`. The slot owns the binding; the model owns the document. Use `WatchErrors` for deferred local callback errors. The binding can be freed explicitly before closing the document. Use the form's existing GUI thread and message loop. Do not destroy the component synchronously in an event callback. The native child window occupies a rectangular region: do not overlap it with non-windowed VCL graphics expecting compositing.

## GUI acceptance

Build with the optional MSBuild property `AutopilotBridgePath` pointing to an installed Delphi Autopilot bridge source directory to enable test instrumentation. Retail builds do not depend on Autopilot. The test in [hybrid_vcl_win64.py](../../../tests/acceptance/hybrid_vcl_win64.py) runs on an idle visible Windows desktop and verifies native and Rune effects with actual input, read-only instrumentation, and Windows Graphics Capture. It never reads the system clipboard or captures the whole monitor.

For a full end-to-end run, supply the instrumented Win64 executable, its matching production DLL, the benchmark's WGC capture DLL, the local `Autopilot.Mcp.exe`, and a new output directory. Run from the repository root on an idle, unlocked Windows desktop:

```powershell
python tests/acceptance/hybrid_vcl_win64.py --exe <RuneHybridVcl.exe> --bridge <rune_bridge.dll> --capture-dll <window_capture.dll> --autopilot <Autopilot.Mcp.exe> --out <new-output-dir> --operator-approved --alt-keytips
```

The script checks the DLL actually mapped in the process, the physical input target, both color transitions, modifier shortcuts, Tab handoff, resize, 20 child-handle recreations, and hidden/disabled ancestors. The receipt distinguishes calls to the embedded frame API from WGC frames; neither is monitor scanout.
