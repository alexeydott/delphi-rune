# Embedded Rune surfaces in native Pascal applications

The embedded API lets a Delphi or Free Pascal application retain its own native window, controls, application state and message loop while Rune renders a rectangular child surface. It is distinct from FMX form projection: it does not replace the native siblings, create another top-level Rune window, or reparent another application's window.

| Adapter | Supported combination | Surface |
| --- | --- | --- |
| `RuneEmbeddedVcl.TRuneVclHost` | Delphi Win64 / VCL | VCL child HWND |
| `RuneEmbeddedFmx` | Delphi Win64 / FMX (GDI+ parent canvas) | Native Windows presentation |
| `RuneEmbeddedLcl.TRuneEmbeddedLclControl` | FPC x86-64 / Lazarus GTK2 on X11 | Dedicated native GTK drawing area |
| `RuneEmbedded.TRuneEmbeddedSession` | Delphi/FPC on the respective x64 targets | Owner-provided Win32 HWND or Xlib Display + Window |

On Win64 FireMonkey, initialize the application's FMX parent canvas with GDI+ before `Application.Initialize` via `ConfigureRuneFmxHostCanvas` (`GlobalUseDirect2D := False; GlobalUseGPUCanvas := False`). Rune still uses its hardware GPU compositor in the child. The RAD Studio 23 Direct2D parent path produced a blank FMX body in real Windows compositor capture; do not claim D2D/GPU FMX parent support from this release. The component checks the actual FMX canvas at attachment and raises a descriptive unsupported-canvas error rather than silently changing an existing application's global canvas settings.

The embedded renderer requires a working GPU compositor; there is no automatic CPU fallback for this path. An unsupported or unavailable surface must report an error rather than silently create a top-level window. The independent Rune window and headless APIs retain their existing renderer modes. Wayland, GTK3, Qt, macOS, mobile and embedding arbitrary native controls over a Rune surface are not supported by these adapters.

## Start with the included native applications

The private SDK contains Pascal source for these three complete, small applications:

- [VCL starter](../examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dpr), for RAD Studio Win64.
- [FMX starter](../examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dpr), for RAD Studio Win64.
- [Lazarus GTK2 starter](../examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr), for Linux x86-64 FPC/LCL on X11.

Follow [build and run instructions](HOST-CONTROLLER.md#minimal-native-application-examples) using the matching SDK units and library. Each starter has a native edit and one Rune Ribbon; the owner receives the Ribbon action and changes the native document, and native editing updates a Ribbon command. See the [GTK2 starter's README](../examples/pascal/RuneControllerLclExample/README.md) for surface errors and native resource ownership.

### Extended demos (full source checkout or separate demo package)

These are additional demonstrations, not files included in the private SDK archive. Open `RuneHybridVcl.exe` or `RuneHybridFmx.exe` from the complete Win64 demo build. The full source checkout has [RuneHybridLcl](../examples/pascal/RuneHybridLcl/README.md); run `bash build-linux.sh --lcl` there with compatible Lazarus GTK2 units to build it against the same native library.

The three extended demos use the shared [`THybridDemoModel`](../examples/pascal/shared/RuneHybridDemoShared.pas). Edit the native document title and notes, select a category and toggle inclusion, then use the Ribbon commands. The Pascal model updates the Ribbon and the native controls in both directions. Switch themes in either UI; use the native surface hide/show and recreation controls to exercise lifetime management.

### GTK2 visibility and reparenting

Hiding the Rune slot is not the only reason it stops drawing. A hidden containing LCL panel or an unmapped native top-level window also suspends frame callbacks, even when the child still reports `Visible = True`. Application code can keep changing its Pascal model. Showing the ancestor resumes the same document without polling or recreating a controller. Iconification is tracked through GTK window state; this is not a general occlusion test for a window covered by another application.

To move the slot to another container on the same GUI thread, use the normal LCL `Parent` property. The adapter tracks the **current** top-level and rebinds a recreated X11 drawable using a new generation of the same session. Hiding the old form must not suspend the new one. Detach first if you intend to move the **document** to a different slot; that is a different operation. For the extended demo and source-checkout acceptance tests, see the [GTK2 example and regression commands](../examples/pascal/RuneHybridLcl/README.md#gui-acceptance).

## Ownership and events

For normal Pascal applications, prefer the [application controller](HOST-CONTROLLER.md) and toolkit binding. Create the controller and the Rune slot as children of the form. No global application hook, idle poll or C callback is needed.

```pascal
// Uses Vcl.Controls, RuneHostController, RuneEmbeddedVcl, RuneControllerVcl.
Doc := TRuneHostController.Create(Self);
Doc.LoadTree(TreeJson);
Doc.Ribbon('Tools').LoadXml(RibbonXml);
Doc.SetRibbonHandler('Tools', rhAction, HandleRibbonAction);
RibbonHost := TRuneVclHost.Create(Self);
RibbonHost.Parent := Self;
RibbonHost.Align := alTop;
RibbonHost.Height := 240;
Binding := BindRuneVcl(Doc, RibbonHost);
```

Use `BindRuneFmx` or `BindRuneLcl` for the other toolkits. Keep the ordinary toolkit `Application.Run`. The slot owns its binding and the controller owns the native host. Explicit close and normal component destruction respect the native attachment lease. Defer destructive work until outside callbacks. When an enclosing application owner also holds queued source work, use the [explicit owner shutdown sequence](HOST-CONTROLLER.md#closing-an-enclosing-application-owner): return the attachment with `Binding.Close` before `Doc.Close` and before dismantling the enclosing owner.

### When is the replacement view ready?

Attaching a host or receiving a paint message does **not** mean Rune has drawn.
Read `DrawnFrames` on the UI thread (`TRuneVclHost`, `TRuneFmxHost`, or
`TRuneEmbeddedLclControl`). It counts successful explicit frame calls that
returned `RUNE_EMBED_DREW`, not attempted calls, timer ticks or monitor
presentations. A drawn frame can legitimately request no next timer. A failed
call or a successful call without the flag does not advance the counter.

The Windows adapter and controls also expose
`HasDrawnCurrentSurface`. Use this readiness property before hiding an older
native view or accepting input in a replacement view. It checks that the
current native surface has completed a successful explicit draw for its bound
session and generation, synchronized physical client size and DPI. It is false
as soon as the actual native client geometry is different, even before the
adapter processes its queued layout update. A successfully applied size or DPI
change retires the previous witness until another frame draws. Pure position
changes do not retire the witness.

Hiding, minimizing or detaching the child makes readiness false. If the
renderer was suspended, resuming requires another drawn frame; transient
visibility/geometry changes that coalesce without changing the renderer's
surface need not discard its still-valid pixels. Native HWND recreation,
rebind and a surface fault also retire the witness. This is neither a monitor
visibility query nor a test of the rendered content. A positive result does
not promise that a later draw, mutation or resize will succeed.

Before attaching a replacement, keep the Rune slot visible and nonzero, and
keep the existing native UI usable. On Win64, keep the expected
`AttachmentSerial` and verify it still matches and that
`HasDrawnCurrentSurface` is true after all layout changes. In toolkit code
where only the cumulative `DrawnFrames` count is available, capture its value
before binding or recreating and wait for a larger value. This count survives
hiding, native handle recreation, detach and reattach; it alone cannot certify
the current geometry or generation.

Subscribe to `OnSurfaceError` (VCL/LCL) or `OnHostError` (FMX) **before**
binding; on a synchronous exception, deferred surface failure or readiness
timeout, keep the existing view. Let the toolkit process messages normally:
do not spin, pump nested messages or force redraws in a waiting loop.

For custom low-level integrations, the corresponding VCL example after creating and loading a raw `PRuneHost` is:

```pascal
// Uses Vcl.Controls, RuneBridge, RuneEmbeddedVcl.
RibbonHost := TRuneVclHost.Create(Self);
RibbonHost.Parent := Self;
RibbonHost.Align := alTop;
RibbonHost.Height := 240; // Logical size; adapter obtains actual HWND pixels/DPI.
RibbonHost.AttachHost(RuneHost);

// Later, outside an immediate Rune event callback, before destroying RuneHost:
RibbonHost.DetachHost;
FreeAndNil(RibbonHost);
CheckRune('destroy host', rune_host_destroy(RuneHost));
RuneHost := nil;
```

The corresponding FMX and LCL adapter classes expose the same `AttachHost`,
`DetachHost` and `RequestFrame` methods. The native framework provides the
component ownership, alignment/layout and window lifecycle. When handling
a callback, update your Pascal model and use its existing Rune/Ribbon
methods; the native callback must not free the adapter. The complete examples
use one shared document/controller and real toolkit-specific controls.

1. Create the ordinary Rune host and load the control tree, including any Ribbon markup, using the existing bridge API. The Pascal application retains ownership of the host. The toolkit adapter borrows it.
2. Create the native child control, parent and size it using the toolkit. Call `AttachHost` on its UI thread. Do not try to use the same host with both a stand-alone Rune window and an embedded session.
3. Route the normal Rune callback through the existing typed Ribbon/controller handler. Keep application state in Pascal. Post operations that change the embedded session or destroy the control until the callback returns.
4. Close/detach the adapter before destroying the borrowed host. The native parent owns the child drawable; Rune never destroys that handle. A failed close is not permission to release the host or callback context.

The low-level `TRuneEmbeddedSession` implements the same lifecycle for custom toolkit integrations. Supply the real native drawable (not a GTK widget pointer), its physical pixel dimensions, DPI scale, and a wake callback.

- Open, bind, unbind, resize, input, frame and close run on the thread opening the session. The asynchronous wake callback may be called from a worker. It must only post a notification to the UI loop, without calling Rune or touching toolkit objects.
- The wake carries the session ID and generation. Coalesce notifications, ignore stale generations, and schedule at most one frame/timer on the UI thread. `RUNE_EMBED_IDLE` means no timer. Stop frame scheduling when hidden or minimized; send visibility and resume on show. The frame flags are renderer outcomes, not monitor scanout.
- Resize sends physical dimensions and physical pixels per DIP (finite scale >= 1.0, each dimension <= 32768; zero dimension suspends drawing). Pointer/wheel coordinates are local DIPs. Send physical keys separately from committed Unicode; do not commit the same text through both paths. Forward focus, capture loss and native theme notifications. Return unhandled Tab/navigation keys to the toolkit.
- The native Win64 Ribbon overlay opts in to physically paired printable logical keys. Plain actual Windows keys use the current keyboard layout, real native scan, Shift/Caps and `ToUnicodeEx` no-state-change on Windows 10 build 14393 or newer. Ctrl/Alt/Meta/AltGr shortcuts, named/manual navigation, and toolkit `WM_CHAR`/IME commits retain their distinct routes. Dead, ambiguous or composing input does not synthesize a mnemonic. The exact original logical family is retained across actual release with truthful current modifiers; a bypassed press cannot create an unrelated release. A fresh nonrepeat Down while its VK is already held, unknown repeat, absent/mismatched scan or unmatched Up retires local/source authority and uses the existing deferred native cancellation before subsequent input. Literal ASCII space and C0/C1 controls are not paired scalars (named Space and actual text commits are separate). Code-zero printable and paired input never coexist within one native focus/cancel scope; literal ASCII space (not an admissible paired scalar) and named/manual navigation remain ordinary. A mixed or discontinuous raw key scope rejects further keys until actual native cancellation/focus loss; never replay or manufacture Up. This is not global Alt activation from another native sibling or general IME parity. Other adapters retain code-zero V2 input. Custom toolkit integrations may use `TRuneEmbeddedSession.NativePairedKeyEvent` only for exact actual matched native edges; see the canonical V2 descriptor semantics and use matching Pascal/native library identity.
- Pascal `CommitText` is a character-message convenience. It strips C0 characters (including LF and Tab) and DEL to prevent duplicate Enter/Tab handling. It is not a multiline paste API: use normal toolkit/renderer clipboard handling. For a genuine multiline IME commit, a custom adapter can use raw `rune_bridge_embed_input_v1` (text commit, explicit UTF-8 byte length); the raw ABI accepts LF and Tab.
- Before the toolkit releases a child drawable, unbind the session. After recreation, bind it to the replacement drawable with a new generation. The host and its Rune tree remain in place. Close the session on its owner thread when finished.
- The `System`, `Light`, and `Dark` Rune theme policies are independent of native toolkit style ownership. The application is responsible for matching its native sibling palette to the selected policy. No DLL call changes global toolkit or OS settings. In the extended RuneHybridLcl demo the operating-system-painted GTK2 buttons and combo retain their native chrome and text colors; the document panel and Rune Ribbon follow the selected theme.
- The embedded child occupies a native rectangular surface. Keep its region reserved and axis-aligned; don't overlap it with ordinary FMX visuals or expect the toolkit to apply arbitrary opacity/transforms. Rune popups are drawn within this surface, so allow enough room when designing a Ribbon or popup region.

The seven new C exports, numeric statuses, input kinds and descriptor layouts are in `include/rune_bridge.h` and the canonical SDK contract. Use the matching native library and Pascal units from one build. The SDK does not support mixing earlier binaries or obsolete Pascal import tables.

Platform input methods and compositor support vary. Do not infer full IME, accessibility-provider, clipboard, global popup, or non-X11 support from a working basic keyboard and pointer demonstration.

## Lifecycle acceptance

From a full source checkout (the acceptance runner is not included in the private SDK), run [the lifecycle test](../tests/acceptance/verify_embed_lifecycle.py) from the repository root against the exact library you intend to ship. It uses Python's standard library and creates its own native child windows; it does not interact with an open demo.

**Windows x64 (PowerShell)**

```powershell
$lib = (Resolve-Path './build/win64/rune_bridge.dll').Path
python -B tests/acceptance/verify_embed_lifecycle.py --library $lib
```

**Linux x86-64 (X11)**

```sh
xvfb-run -a python3 -B tests/acceptance/verify_embed_lifecycle.py --library "$PWD/build/linux-x64/librune_bridge.so"
```

The test reports the library SHA-256 and exits nonzero on failure. It checks two simultaneous hosts with independent themes, rejection of invalid records and wrong-thread calls, deferred lifecycle changes during an application callback, no wake after a hidden mutation, and replacement of the child drawable without replacing the session. It verifies the toolkit still owns the old drawable, obsolete IDs stay invalid, and the other host remains usable.

The [Win64 readiness probe](../tests/acceptance/controller/surface_readiness_win64.py)
uses the existing Controller VCL/FMX test projects and PID-scoped Autopilot on
a private test desktop. It measures readiness separately from native click
acceptance; see the [Win64 test build instructions](../tests/acceptance/controller/README-WIN-BINDINGS.md).

This is a lifecycle test, not a screenshot, input-method or performance test. A key-down can present a frame while Rune decides whether to consume the key. Do not use the number of explicit `Frame` calls as a total presentation count or as FPS.
