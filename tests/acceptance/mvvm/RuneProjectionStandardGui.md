# Stock progress projection: real GUI acceptance

This independent fixture uses the exact public stock `TProgressBar` adapter registered explicitly through `RegisterRuneVclStandardScalarAdapters` / `RegisterRuneLclStandardScalarAdapters`. It does not subclass the source controls. The owner keeps a hidden ordinary form and the Rune view uses the same retained source through `LoadVclForm` / `LoadLclForm`. A separate visible native progress bar on the test form receives the same owner assignments. Its native visual style is not expected to match the Rune theme.

## Checks

- Exact opt-in registration, subclass failure and unsupported stock trackbar failure; no implicit class registration.
- Capture of an unparented exact progress bar without native handle allocation, then capture and refresh of a hidden blueprint without creating additional native peers. Ordinary VCL client geometry initialization may have already allocated the hidden form's root HWND; the test records its state before and after rather than claiming the root did not exist.
- A negative-only direct event check rejects hostile input to a passive progress bar. No positive source action is replayed by the fixture.
- Real pointer clicks, a held pointer gesture and key input on the Rune surface do not change passive source state, invoke callback code or pass a claimed event to application fallback. Disabled state is also inert.
- Actual visible native owner buttons change the stock source and visible native mirror's range and position. The renderer is checked at normalized 0, 1/4, 1/2 and 1, across negative signed ranges, equal normalized fractions, disabled owner updates, hide/update/show and a restored range. Pixel samples from the actual rendered surface verify the fill width, not just the source field. The unchanged fraction leaves the rendered fill row identical.
- VCL may fire its ordinary owner-side `OnChange` when the owner assigns Position; LCL stock progress has no corresponding event. The fixture does not manufacture either. The hidden source never becomes visible, its stock progress child is never allocated, and the tree generation remains unchanged.

Stock trackbar registration is deliberately excluded. Its native keyboard direction and trough-click behavior differ from the existing default Rune slider. This fixture does not assert equivalence of unsupported or custom control classes.

## Run

On Win64, build `RuneProjectionStandardGuiVcl.dproj` using the normal Delphi compiler, with `AUTOPILOT_BRIDGE` pointing to the installed Autopilot bridge source directory (as for the other controller GUI acceptance projects). Supply the exact verified compatible SDK DLL and the local Autopilot MCP executable:

```powershell
python -B tests/acceptance/mvvm/RuneProjectionStandardGui.py `
  --exe .tmp/projection-standard-gui/win64/RuneProjectionStandardGuiVcl.exe `
  --lib build/win64/rune_bridge.dll --autopilot "$env:AUTOPILOT_MCP" `
  --out .tmp/projection-standard-gui/win-evidence
```

The driver uses a new isolated Win32 desktop, identifies the exact process, sends input only to its own Rune child, uses PID-scoped Autopilot for the real native buttons/state witness, verifies the mapped library path and hashes, and captures actual rendered pixels. Its physical DPI is reported, never changed.

On Linux, compile `RuneProjectionStandardGuiLcl.lpr` with the usual installed Lazarus GTK2/LCL units and the SDK's `delphi` directory in the FPC unit paths, as in the existing `RuneProjectionFamiliesGui` fixture. Run independently at both actual virtual display DPIs:

```sh
for dpi in 96 144; do
  python3 -B tests/acceptance/mvvm/RuneProjectionStandardGui.py \
    --exe .tmp/projection-standard-gui/linux64/RuneProjectionStandardGuiLcl \
    --lib /absolute/path/to/librune_bridge.so --dpi "$dpi" \
    --out ".tmp/projection-standard-gui/linux-evidence-$dpi"
done
```

The driver starts its own private D-Bus/Xvfb display and validates the actual loaded ELF, geometry, DPI, state, and pixels. It does not use the caller's active X11 display. Both drivers require a new output directory and save report JSON, source-state proof and screenshots only there. Keep the concise receipt if needed, and delete disposable output directories after acceptance. No application data or external services are needed.