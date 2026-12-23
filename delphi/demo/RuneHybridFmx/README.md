# RuneHybridFmx (Win64)

One FireMonkey form owns a genuine Rune Ribbon child HWND and actual FMX controls: a platform TEdit, TMemo, TComboBox, TCheckBox, and document buttons. No FMX controls are exported or painted by Rune. A single Pascal model drives both sides.

- Click Ribbon **Apply**: the native title becomes **From Rune: ApplyNative**.
- Edit the native title or click **Apply from FMX**: the Rune Apply label changes immediately.
- Change the native category, open **Inspect**, and click **Report**: the FMX memo receives the current category and title.
- Use **Theme** on the Ribbon or the native theme selector. The demo styles its own document background and labels; the platform TEdit retains Windows edit chrome, and other FMX controls retain their toolkit style.

## Embedding recipe

Call `ConfigureRuneFmxHostCanvas` **before** `Application.Initialize` in an application that uses this host. This is an explicit opt-in for the application's FMX canvas: it selects GDI+ rather than the default parent HWND Direct2D swap chain. Rune's child still renders through its own GPU LayerHost. No component changes global canvas or style settings on construction. On the tested Windows/RAD 23 system the legacy default Direct2D parent submitted paints, but its scene-painted controls were absent beside the child's active GPU surface; the genuine native edit remained visible. The GDI+ parent passed the complete mixed-window capture. On this RAD 23 adapter, AttachHost reports the unsupported parent canvas and the required startup call rather than silently showing an empty document.

Give `TRuneFmxHost` a separate, opaque, rectangular band using normal FMX layout, then call `BindRuneFmx(Document, Slot)` from `RuneControllerFmx` with a loaded `TRuneHostController`. The slot owns the binding; the external model owns its document. Use `WatchErrors` to receive deferred callback errors on the FMX thread. The binding can be freed explicitly before closing the document. Do not free the control or HWND from a synchronous Ribbon callback; post such a request to the form. Because HWNDs occupy native airspace, do not overlap the host with regular FMX visuals, clip/rotate it inside a scrolling layout, or assume an unbounded popup can render outside the reserved child.

Build `RuneHybridFmx.dproj` for Win64 Release. Supply the matching project DLL next to the executable or use `RUNE_BRIDGE_LIB_PATH`. The normal executable has no UI automation bridge. For local acceptance only, build with `WithAutopilot=true` and `AUTOPILOT_BRIDGE` set to the Autopilot Pascal source directory.
Read the [isolated Autopilot scenario](../../../tests/acceptance/autopilot/hybrid_fmx.py) for a repeatable acceptance check. Pass the instrumented EXE, matching DLL, Autopilot MCP executable and an output JSON path using its four named arguments. It checks a real Unicode edit, native/Rune focus traversal, Ribbon menu and shortcuts, bidirectional commands, visibility, disabled input, resize and orderly shutdown without taking over the user's desktop.
