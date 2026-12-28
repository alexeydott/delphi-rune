# A Rune document from Delphi or FPC

`RuneHostController` owns a native Rune host. The tree belongs to Rune; business logic stays in Pascal. No FMX, VCL, LCL, designer, application singleton, idle hook or JSON event trampoline is required for ordinary application code. Creating the component does not initialize the native library in the default lazy-link build. A program compiled with `RUNE_BRIDGE_STATIC` imports the shared library at process startup.

```pascal
Doc := TRuneHostController.Create(Owner);
Doc.LoadTree(TreeJson);                  // or Doc.LoadTree(Utf8Stream)
Doc.RegisterHandler('Increment', 'press', Counter.Click);
Doc.RunStandalone('Counter', 480, 160); // blocks until the native window closes
```

The complete [counter demo](../examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr) needs no native GUI framework. Its `--headless-out counter.png` path runs the same Pascal handler, then exports the same live tree with Rune's CPU PNG renderer. That export is not a screenshot of toolkit siblings, a GPU window or the desktop.

For application-owned runtime data, use the typed models and controllers:
[owner tables](OWNER-TABLE.md), [owner cells](OWNER-CELL.md),
[read-only paged windows](OWNER-WINDOW.md), [passive outlines](OWNER-TREE.md),
and [source-owned editors](OWNER-EDITOR.md). Keep business state in the
application's model/controller or view model, and the Rune view as its
presentation. A static layout file or explicit projection establishes
the view; detached typed data and source callbacks do not require
handwritten wire JSON.

## Build and run the example

On Windows, open `examples/pascal/RuneControllerDemo/RuneControllerDemo.dproj` in RAD Studio and build **Win64 / Release**. Set `RUNE_BRIDGE_LIB_PATH` to the absolute path of the matching DLL (or put the DLL beside the executable).

On Linux x86-64, copy the following **headless** check from the root of either an extracted SDK or a source checkout with an existing build. A complete SDK has `PROVENANCE.json` and keeps its library in `bin/`; the source checkout keeps it in `build/`. The block does not download a library, start a window or change the calling shell's environment. Compilation must succeed before the new executable runs.

```sh
(
  set -eu
  if [ -f PROVENANCE.json ]; then
    RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so"    # extracted SDK
  else
    RUNE_BRIDGE_LIB_PATH="$PWD/build/linux-x64/librune_bridge.so"  # source checkout
  fi
  export RUNE_BRIDGE_LIB_PATH
  [ -f "$RUNE_BRIDGE_LIB_PATH" ] || { printf 'Missing library: %s\n' "$RUNE_BRIDGE_LIB_PATH" >&2; exit 1; }
  mkdir -p out/units &&
  fpc -B -Fudelphi -Fidelphi -FUout/units -FEout examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr &&
  ./out/RuneControllerDemo --headless-out out/counter.png
)
```

To open the interactive window **instead**, run the compiled program on a working desktop: `RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" ./out/RuneControllerDemo` for the SDK, or `RUNE_BRIDGE_LIB_PATH="$PWD/build/linux-x64/librune_bridge.so" ./out/RuneControllerDemo` for the checkout.

Only a no-argument invocation opens a window. Use `--headless-out <PNG file>` to export, or `--help` for usage without loading the library. Unknown options, a missing filename and invalid POSIX UTF-8 filenames exit nonzero without opening a GUI. On Linux, paths to the SDK and PNG may contain spaces and non-ASCII characters, including under the C locale.

The headless run paints a 480 x 160 PNG whose label reads **Count: 1**. The interactive run starts fresh: click **Add one** to reach the same value. A working display is needed only for the interactive window. The regular example uses lazy linking. Pair Pascal sources and the native library from the same build and SDK contract.

## Event ownership

* Node IDs and event kinds match **exactly**; they are not captions. Registering the same pair replaces the previous **explicit** route. Nil or `Unregister` removes that explicit slot. A [model-owned tree](MVVM.md) reserves its exact input pairs for the current generation. Loading it with a conflicting explicit registration, or installing an explicit route over its claim later, is rejected; another node or event kind on the same node remains available. `RegisterOrdinary` and `RegisterRich` validate existing typed SDK payloads instead of requiring application code to parse JSON. Do not register click and generic callbacks for the same logical action expecting both to fire.
* A matching installed Ribbon handler owns its event first. Otherwise the exact raw/ordinary/rich route runs, then the current projected-form or model-binding adapter. A model-owned pair cannot also own an explicit slot. Only an unclaimed event reaches `OnControlEvent`. A claimed malformed typed event raises an error, not a second fallback event. `SetRibbonHandler('Tools', rhAction, Receiver.Action)` and `SetRibbonProvider` watch receiving components; use `RefreshRibbon` to run a managed provider. Direct raw `Ribbon(...).On…` assignments and non-component method receivers are borrowed and must outlive their subscriptions.
* `Ribbon('Tools')` reuses `TRuneRibbon` rather than maintaining another Ribbon model. Never free or use the borrowed instance after a successful tree replacement, native host close or component destruction. Re-fetch it and reinstall its handlers for a replacement tree. A **failed** replacement preserves the old object, tree and `Generation`. Ordinary named event registrations survive a replacement. `Doc.Generation` is a local Pascal lifecycle serial, not the version required by a control or Ribbon patch. A version from a closed host cannot authorize a guarded edit to an identically named node on a replacement host. Read the current snapshot and decide whether the edit still applies; see [receipt lifetime](CONTROLS-PASCAL.md#receipt-lifetime).
* The registered handler may patch ordinary state, including labels, theme or enabled status. Exceptions, including non-`Exception` raises, do not unwind through C; `Press` and the checked standalone loop report the first pending failure after returning to normal Pascal code. Check `CheckCallbackError` after an operation made through a borrowed SDK wrapper or the raw ABI. A close-query exception vetoes *that* close attempt. There is no standalone programmatic close operation in this API.
* Treat every controller and its component owner as thread-affine. Do not free an owner, close a host, recursively press a control, or replace a tree from a native callback (this also applies to foreign, hand-written C callbacks). Post the operation to the normal framework loop. Checked native destruction also refuses shutdown inside an unrelated raw callback: the owning controller and Ribbon references remain live on BUSY. No library can reverse an already running external component owner's destructor.

## Ordinary button artwork

Plain buttons keep their current behavior. Use the portable `RuneButtonFaces` unit for explicit caller-owned art on an ordinary button leaf. For example, given an existing exact button ID `Save` and actual PNG bytes:

```pascal
Face := TRuneButtonFace.Make(TRuneRibbonIcon.Png(OriginalPngBytes), 20, 6);
Doc.SetButtonFace('Save', Face);
```

Use `WithDisabledIcon` for a separately supplied disabled icon, or `None` to clear the face. Font glyphs and bounded inline SVG are also supported; no file or URI is opened. Physical positions are left, right, top and bottom. Icon-only controls still need a meaningful caption or explicit accessible name. Visual children do not create extra semantic buttons, focus or callbacks. This is not a new native dialog default/cancel, mnemonic or tooltip policy.

For a simultaneous caption and artwork change use `TRuneButtonFacePatch.SetFaceAndText` in a `PatchButtonFaces` batch. The bridge validates the complete final artwork and caption cohort before any mutation, preserves the tree and routes, and does not emit an application callback. Identical writes are quiet. For a retained source projection use `PatchButtonFacesAt(ExpectedGeneration, Patches)` with the exact controller generation captured with those source values; the raw native write is synchronous current-tree FIFO, not a queued compare-and-swap. Do not compete with an automatically synchronized owner facet. See [projection adapters](PROJECTION.md#register-a-custom-leaf-adapter).

## Toolkit binding contract

Prefer a packaged toolkit binding where available. Authors of new native shell adapters should:

1. Call `BeginAttach(out Lease)` after loading a tree. One host may not present two embedded views simultaneously. Reserve one token variable per binding. The returned pointer remains borrowed, not transferred.
2. Use the existing embedding API to attach the real surface. On failure, close any created native session before ending the lease. Do not use a lease as permission to free the host itself.
3. With `SetDeferredErrorSignal`, install a **post-only** transport tagged to the live binding. It must not invoke application logic or destroy objects inside C. A queued owner-thread delivery calls `CheckCallbackError`; if `CallbackActive` is true inside a nested native/UI loop, call `DeferErrorSignal` and return. The signal will be rearmed after the outer callback unwinds. A raw, incorrectly off-thread event is retained without calling any UI transport on the wrong thread. `CallbackActive` tracks controller-managed callbacks. Foreign raw ABI callbacks must not pump nested toolkit messages or dispatch queued work; checked destruction refuses such a callback independently. A custom post transport must not synchronously drain the queue; after violating that contract, use `CheckCallbackError` on a normal owner-thread turn.
4. Optionally register `SetDetachHandler` so ordinary destruction of sibling components works in either creation order. Remove or invalidate queued deliveries as the binding shuts down. Close the real native session, **then** call `EndAttach`. A failed native detach retains the host/lease; report and retry before freeing either side. Explicit `Close` refuses an outstanding lease. Embedded forms run with their normal toolkit `Application.Run`, never a second standalone loop.

### Closing an enclosing application owner

`CheckCanClose` is a check for an **unborrowed controller**, not an attached
surface preflight. It rejects an outstanding toolkit lease even if the child
is hidden. A caller-owned controller and its slot-owned binding have different
lifetimes. Calling `Doc.CheckCanClose` before releasing the binding can reject
an otherwise safe shutdown.

If an application component owns a controller, a binding and its own queued
source work, arrange explicit shutdown on the creator thread **before the
component begins its destructor**:

1. Finish the normal application close decision outside native and owner
   callbacks. Veto or defer while a source operation or a pending draft must
   still settle. Reject nested teardown first; a refused attempt does not
   disable the active view or discard its valid pending work.
2. Once the owner accepts teardown, disarm its own producers and cancel its
   queued deliveries. Keep a distinct cleanup-only lifecycle flag. No new
   application callbacks, source readback or reopening of the view belong
   to this state.
3. Call `Binding.Close` to detach that exact toolkit presentation and return
   its controller attachment lease. Only then use `Doc.CheckCanClose` if a
   local check is useful, and call `Doc.Close` for the actual native host
   shutdown. `CheckCanClose` is optional here; `Close` performs it internally.
4. Only after both closes succeed, allow normal component destruction.
   The slot still owns the binding; do not separately free the same binding
   twice. The application retains its ordinary controller and slot ownership.

For example, in the application's accepted, guarded pre-destruction method:

```pascal
// The application has already checked its owner-thread and callback/pending
// work guards, accepted teardown, disarmed producers and cancelled its posts.
Binding.Close; // exact native session and attachment lease first
Doc.Close;     // actual host release, now without the toolkit borrow
// Return successfully, then allow the enclosing owner to be destroyed.
```

A close can fail, including during an actual native release. Keep the enclosing
owner alive and disarmed with its exact remaining binding/controller cleanup;
retry only that cleanup when safe. Do not assume a partially failed close
left every resource unchanged. Never repeat an already admitted source action,
validation/save/close vote, or synthesize a callback to "repair" a failed
release. The normal pre-teardown close veto remains a separate application
operation. Neither `CheckCanClose` nor component destruction replaces this
application-specific lifecycle gate.

## Minimal native application examples

- [VCL source](../examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dpr), [Delphi project](../examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dproj): `BindRuneVcl` attaches an ordinary controller to a `TRuneVclHost` owned by the real form.
- [FMX source](../examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dpr), [Delphi project](../examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dproj): call `ConfigureRuneFmxHostCanvas` before `Application.Initialize` for the documented GDI+ parent requirement, then use `BindRuneFmx`.
- [LCL source](../examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr): use `BindRuneLcl` with GTK2/X11. Compile with `-dLCL -dLCLgtk2` and the matching Lazarus units.

On Win64, open either Delphi project above and build **Win64 / Release**.
Before running the example, select the paired DLL from the extracted SDK's
`bin/win64/` directory, or from the checkout's `build/win64/` directory, by
using the [Delphi launch instructions](VCL-MIGRATION.md#2-add-the-sdk-to-a-delphi-project)
in the actual launch environment. The two projects create their EXEs in
`target/demo-mcp/<project>/Win64/Release/`; they do not copy the library there.

For the extracted SDK on Linux, set `LAZARUS_DIR` to the installed Lazarus
root containing matching GTK2 units and `lazutils`. If you use an isolated
FPC installation, optionally set `FPC_UNITS_DIR` to its additional
`units/x86_64-linux` directory; otherwise leave it unset. Both variables
refer to installed compiler units, not the SDK's Pascal source directory.

The following command uses only the bundled example and sources (FPC 3.2.2,
x86-64). Run it from the extracted SDK root in Bash:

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
  mkdir -p out/units
  fpc -B -Mobjfpc -dLCL -dLCLgtk2 -Fudelphi -Fidelphi -FUout/units -FEout \
      -Fu"$LAZARUS_DIR/lcl/units/$arch/gtk2" \
      -Fu"$LAZARUS_DIR/lcl/units/$arch" \
      -Fu"$LAZARUS_DIR/components/lazutils/lib/$arch" \
      -Fu"$LAZARUS_DIR/packager/units/$arch" \
      "${extra[@]}" examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr
  RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" ./out/RuneControllerLclExample
)
```

On Ubuntu, the optional GUI compiler dependencies include `lcl-units`, `lcl-gtk2`, `fp-units-gtk2` and `fp-units-misc`. Start under a supported X11 desktop. If FPC stops with `Can't find unit FastHTMLParser used by Clipbrd`, install the matching `fp-units-misc` for that compiler; this is a build-time Lazarus dependency, not a Rune library search failure. The non-GUI controller itself does not require Lazarus.

The examples put a Rune Ribbon and ordinary toolkit controls on one form. Pascal owns the application logic. No example installs a C trampoline or replaces `Application.OnIdle`, `OnException`, global message hooks or accelerators.

Two kinds of error need different handlers:

- **Pascal dispatch:** use the binding's `WatchErrors` to deliver an exception to a local component, or retain the toolkit's existing exception policy.
- **Embedded surface:** set `TRuneFmxHost.OnHostError` (Win64 FMX) or `OnSurfaceError` on the VCL or GTK2 slot **before binding**. A bind may return before the first frame; a later resize can also fail. Show the reported operation and reason on the native form, which remains usable without the Rune view.

The Windows starters leave the native edit available and offer **Retry Rune view**. Correct the cause first. The native button closes and frees the previous binding, then binds the *same* controller to the slot, outside the error callback. A new frame request alone does not clear a fault, and there is no embedded CPU fallback. The [LCL starter](../examples/pascal/RuneControllerLclExample/README.md) shows the error in a native panel.

## Optional document owner

`TRuneApplication` is an ordinary component, not a replacement for the toolkit application. `NewDocument` creates a lazy child. `NewDocument(TreeJson)` removes the incomplete child if its load fails. `Run(Doc, Title, W, H)` accepts a document this instance owns and delegates to its checked, blocking standalone run. Multiple documents can coexist and keep independent state; that is not a promise of concurrent nonblocking standalone windows. Detach all views before destroying the application. Closing several documents is not one atomic transaction: if a later custom projection refuses disposal, an earlier document may already be closed. Resolve the veto and retry on the owner thread.

In a full source checkout (not the SDK archive), the [dual-link acceptance consumer](../tests/acceptance/controller/RuneHostControllerTests.dpr) runs without a GUI toolkit. The real DLL/SO tests and the small close-query scheduling fixture have separate receipts. Neither substitutes for actual toolkit input and paint acceptance. To deliver actual
OS close requests, run `python tests/acceptance/controller/verify_projection_close_window.py TEST_EXE LIBRARY REPORT_DIR`
with the compiled controller test executable, matching DLL/SO and an existing report
directory. It uses an inactive desktop on Windows or a private Xvfb server on Linux,
and checks the original HWND/XID survives each veto before the normal final exit.

## Project a compiled VCL or LCL form without replacing your event handler

Use a normally instantiated, trusted form. The caller owns the native form;
the controller owns its generation-specific event adapter. No event trampoline,
global application hook, DFM/LFM interpreter, or manual JSON serialization is needed.

```pascal
Doc := App.NewDocument;
LoadVclForm(Doc, Blueprint);  // Lazarus/GTK2: LoadLclForm(Doc, Blueprint)
Doc.RunStandalone('Projected form', 640, 360);
```

The controller first tries its installed Ribbon handler, then an explicitly
registered exact ID/kind route, then the projected form's typed event adapter.
Only an **unclaimed** event reaches your existing `OnControlEvent`.
A **handled** event runs the native control's normal Pascal handler once.
A **rejected** event (for example, an edit on a known protected, retired, or
disabled projected target) is consumed; it never falls through as an alternative
way to invoke that action. Explicit routes remain an intentional application
override. Use the Pascal handler and ordinary document setters to update
dependent labels; raw fallback is not an after-event observer.

An unsuccessful native tree load preserves the original form mapping, handlers,
and generation. A successful replacement, even by `LoadTree(Stream)`, or a
successful checked close retires the previous form mapping. Later edits or
component recreation are not silently mapped to an old name. Source controls
and the form are weakly observed. For a fixed snapshot after a structural
change, create a fresh projection. The short helpers are different from a
real native child hosted alongside a Rune Ribbon.

**Custom toolkit adapters:** `LoadProjectedTree(Json, Receiver, Handler, ProjectionCloseQuery, ProjectionRefresh)` (the close vote and refresh hook are optional)
accepts a live previously unowned `TComponent` and a method of that exact
component returning `rpdUnclaimed`, `rpdHandled` or `rpdRejected`.
Pass the component only once. A failed load leaves it with the caller; success
transfers its entire lifetime to the document. Do not free or reparent it. If
it is explicitly removed anyway, non-explicit events fail closed until reload.
Do not invoke application behavior in component-container notifications or a
destructor. As with ordinary Rune events, defer document lifecycle changes
out of callbacks and keep application-owned source controls on their UI thread.

Call `Doc.RefreshProjection` to invoke the active generation's registered refresh hook (no live hook is an `ERuneProtocolError`); it does not poll, run an ordinary application event or reconstruct the tree. A custom adapter that needs **exclusive** ID/event pairs should use `LoadClaimedTree(Json, Receiver, Handler, Claims)` instead. Supply exact `TRuneRouteKey` pairs; duplicates, Ribbon-owned kinds and conflicts with explicit routes are errors. Unrelated pairs continue to use normal routing. A claimed pair cannot fall through merely because its receiver was lost or did not accept the payload.

### Close requests and source state

On an OS close request for **RunStandalone**, the controller asks the live
projection first, then its ordinary `OnCloseQuery`. Both receive the controller
as sender and their own initially true `AllowClose` vote. Both must approve;
setting your vote to true cannot cancel someone else's veto. A callback
exception vetoes that attempt. Both policies are still consulted, and the
first error is reported when the native loop eventually returns. The same
bound method registered in both positions runs once. A nested request does not
recursively open a second confirmation dialog. If the projection removes or
replaces an existing ordinary handler during a request, that attempt is vetoed
rather than implicitly receiving the old handler's consent. The same applies
if the ordinary handler removes or replaces itself while voting: the current
attempt is vetoed. The next OS request reads the current policy; assigning the
same bound method again is not a change.

Pass a close-query method **of the same adopted receiver**. A failed tree
replacement leaves the old close policy intact; a successful plain reload
removes it. Two different lifetimes matter:

* **The adopted adapter** is owned by the controller. Never free or reparent
  it yourself. If a required adapter disappears unexpectedly, its lost policy
  cannot silently grant consent, even if it disappears inside another close voter. Its veto persists for that generation; there
  is no reload or forced-close escape hatch within the blocking standalone loop.
* **The native blueprint** is weakly observed by the live adapter. For a live
  source the adapter asks its `CloseQuery`, never `Close`. If the source is
  destroying, or goes away while answering, that attempt is vetoed. On a
  **later** request after the weak removal notification, there is no source
  to protect: the adapter may consent without touching it. The ordinary
  controller handler still gets its vote. Events for retired source controls
  remain rejected; a close request is not a way to invoke a stale control.

A projection without a close policy does not impose a new veto.
Programmatic controller `Close`, replacement, detach and component destruction
never invoke either policy. In a real embedded form the toolkit owns the
top-level window and applies its own close lifecycle.

Use the [exact-class adapter recipe](PROJECTION.md#register-a-custom-leaf-adapter) to extend trusted VCL/LCL leaves without creating a raw projection receiver or intercepting events. A live projection is **not** a general property observer. With `psExplicit`, publish compatible source changes by calling `Doc.RefreshProjection`, or deliberately patch one view value with `Doc.SetChecked('Pinned', Pinned.Checked)`. With `psAfterSourceEvent`, the adapter reconciles supported source changes after a handled authored input; do not duplicate that work in the handler. Timer or service updates still need an explicit refresh. See [form projection](PROJECTION.md#refresh-the-existing-form-or-replace-its-event-logic) for scope and failure recovery.

For an independent Rune control outside projected source state, a direct setter such as `Doc.SetValue('Completion', 0.5)` updates the view without changing a source property. These setters are owner-thread writes and emit no user event. Use the
untranslated wire ID of an actual checkbox with `SetChecked`: it is a
Boolean convenience that writes 0/1, not a second type checker. The native
numeric API accepts finite values in [0,1] for progress and authored motion;
a checkbox accepts exactly 0 or 1. Directly setting a motion value takes
control back from its managed animation. These calls do not assign any
property on the source VCL/LCL/FMX component.

A custom receiver that explicitly vetoes `BeforeDestruction` remains owned by
one retired slot. Use `CheckCallbackError` for the original disposal diagnostic,
allow the receiver to retire, and retry the next load/close. A replacement
already accepted by Rune stays active. Another replacement cannot accumulate a
second retired component. If the veto first happened during `Close`, the native
host is already closed, but the Pascal owner is retained until teardown succeeds.
A normal component destructor must call its inherited implementation.

## Integrated owner grid (development)

For paired owner-header/body transactions, independent facet/detail read tokens, posted pump and the ordered close protocol, see [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md).
