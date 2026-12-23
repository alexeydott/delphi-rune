# A Rune document from Delphi or FPC

`RuneHostController` owns a native Rune host. The tree belongs to Rune; business logic stays in Pascal. No FMX, VCL, LCL, designer, application singleton, idle hook or JSON event trampoline is required for ordinary application code. Creating the component does not initialize the native library in the default lazy-link build. A program compiled with `RUNE_BRIDGE_STATIC` imports the shared library at process startup.

```pascal
Doc := TRuneHostController.Create(Owner);
Doc.LoadTree(TreeJson);                  // or Doc.LoadTree(Utf8Stream)
Doc.RegisterHandler('Increment', 'press', Counter.Click);
Doc.RunStandalone('Counter', 480, 160); // blocks until the native window closes
```

The complete [counter demo](../delphi/demo/RuneControllerDemo/RuneControllerDemo.dpr) needs no native GUI framework. Its `--headless-out counter.png` path runs the same Pascal handler, then exports the same live tree with Rune's CPU PNG renderer. That export is not a screenshot of toolkit siblings, a GPU window or the desktop.

## Build and run the example

On Windows, open `delphi/demo/RuneControllerDemo/RuneControllerDemo.dproj` in RAD Studio and build **Win64 / Release**. Set `RUNE_BRIDGE_LIB_PATH` to the absolute path of the matching DLL (or put the DLL beside the executable).

On Linux x86-64, from the repository root with FPC and the built shared library:

```sh
mkdir -p target/controller-demo/bin target/controller-demo/units
fpc -Fu"$PWD/delphi" -Fi"$PWD/delphi" -FU"$PWD/target/controller-demo/units" \
    -FE"$PWD/target/controller-demo/bin" delphi/demo/RuneControllerDemo/RuneControllerDemo.dpr
RUNE_BRIDGE_LIB_PATH="$PWD/build/linux-x64/librune_bridge.so" \
    ./target/controller-demo/bin/RuneControllerDemo
```

A working display is needed for the normal standalone GUI; `--headless-out` does not need a visible window. The regular example uses lazy linking. The SDK is alpha: pair Pascal sources and the native library from the same contract.

## Event ownership

* Node IDs and event kinds match **exactly**; they are not captions. Registering the same pair replaces the previous route. Nil or `Unregister` removes it. `RegisterOrdinary` and `RegisterRich` validate existing typed SDK payloads instead of requiring application code to parse JSON. Do not register click and generic callbacks for the same logical action expecting both to fire.
* A matching installed Ribbon handler owns its event first. Otherwise the exact raw/ordinary/rich route runs, otherwise `OnControlEvent` runs. A claimed malformed typed event raises an error, not a second fallback event. `SetRibbonHandler('Tools', rhAction, Receiver.Action)` and `SetRibbonProvider` watch receiving components; use `RefreshRibbon` to run a managed provider. Direct raw `Ribbon(...).On…` assignments and non-component method receivers are borrowed and must outlive their subscriptions.
* `Ribbon('Tools')` reuses `TRuneRibbon` rather than maintaining another Ribbon model. Never free or use the borrowed instance after a successful tree replacement, native host close or component destruction. Re-fetch it and reinstall its handlers for a replacement tree. A **failed** replacement preserves the old object, tree and `Generation`. Ordinary named event registrations survive a replacement. Ordinary and rich controls use native `Generation`/`Revision` receipts of their own: re-read stale snapshots before reapplying an edit.
* The registered handler may patch ordinary state, including labels, theme or enabled status. Exceptions, including non-`Exception` raises, do not unwind through C; `Press` and the checked standalone loop report the first pending failure after returning to normal Pascal code. Check `CheckCallbackError` after an operation made through a borrowed SDK wrapper or the raw ABI. A close-query exception vetoes *that* close attempt. There is no standalone programmatic close operation in this API.
* Treat every controller and its component owner as thread-affine. Do not free an owner, close a host, recursively press a control, or replace a tree from a native callback (this also applies to foreign, hand-written C callbacks). Post the operation to the normal framework loop. Checked native destruction also refuses shutdown inside an unrelated raw callback: the owning controller and Ribbon references remain live on BUSY. No library can reverse an already running external component owner's destructor.

## Toolkit binding contract

Prefer a packaged toolkit binding where available. Authors of new native shell adapters should:

1. Call `BeginAttach(out Lease)` after loading a tree. One host may not present two embedded views simultaneously. Reserve one token variable per binding. The returned pointer remains borrowed, not transferred.
2. Use the existing embedding API to attach the real surface. On failure, close any created native session before ending the lease. Do not use a lease as permission to free the host itself.
3. With `SetDeferredErrorSignal`, install a **post-only** transport tagged to the live binding. It must not invoke application logic or destroy objects inside C. A queued owner-thread delivery calls `CheckCallbackError`; if `CallbackActive` is true inside a nested native/UI loop, call `DeferErrorSignal` and return. The signal will be rearmed after the outer callback unwinds. A raw, incorrectly off-thread event is retained without calling any UI transport on the wrong thread. `CallbackActive` tracks controller-managed callbacks. Foreign raw ABI callbacks must not pump nested toolkit messages or dispatch queued work; checked destruction refuses such a callback independently. A custom post transport must not synchronously drain the queue; after violating that contract, use `CheckCallbackError` on a normal owner-thread turn.
4. Optionally register `SetDetachHandler` so ordinary destruction of sibling components works in either creation order. Remove or invalidate queued deliveries as the binding shuts down. Close the real native session, **then** call `EndAttach`. A failed native detach retains the host/lease; report and retry before freeing either side. Explicit `Close` refuses an outstanding lease. Embedded forms run with their normal toolkit `Application.Run`, never a second standalone loop.

## Minimal native application examples

- [VCL](../delphi/demo/RuneControllerVclExample/RuneControllerVclExample.dpr): `BindRuneVcl` attaches an ordinary controller to a `TRuneVclHost` owned by the real form.
- [FMX](../delphi/demo/RuneControllerFmxExample/RuneControllerFmxExample.dpr): call `ConfigureRuneFmxHostCanvas` before `Application.Initialize` for the documented GDI+ parent requirement, then use `BindRuneFmx`.
- [LCL](../delphi/demo/RuneControllerLclExample/RuneControllerLclExample.lpr): use `BindRuneLcl` with GTK2/X11. Compile with `-dLCL -dLCLgtk2` and the matching Lazarus units.

The examples demonstrate a real Rune Ribbon and native edit/button in a single form. Logic is Pascal; no example implements its own C event trampoline. `WatchErrors` lets a binding deliver an application exception to a local component, or fall back to the existing toolkit exception policy. The binding and controller do not install or override `Application.OnIdle`, `OnException`, global message hooks or accelerators.

## Optional document owner

`TRuneApplication` is an ordinary component, not a replacement for the toolkit application. `NewDocument` creates a lazy child. `NewDocument(TreeJson)` removes the incomplete child if its load fails. `Run(Doc, Title, W, H)` accepts a document this instance owns and delegates to its checked, blocking standalone run. Multiple documents can coexist and keep independent state; that is not a promise of concurrent nonblocking standalone windows. Detach all views before destroying the application.

The [dual-link acceptance consumer](../tests/acceptance/controller/RuneHostControllerTests.dpr) runs without a GUI toolkit. The real DLL/SO tests and the small close-query scheduling fixture have separate receipts. Neither substitutes for actual toolkit input and paint acceptance.
