# RFC: application controllers and form projection

Status: historical design rationale, not the current SDK contract. The portable document controller, VCL/FMX/LCL bindings and supported fixed/responsive VCL/LCL projections are implemented. Start with the [controller guide](HOST-CONTROLLER.md), [form projection contract](PROJECTION.md) and [VCL migration guide](VCL-MIGRATION.md). The design goals and staged plan below do not imply support for arbitrary designer controls or toolkits.

## Goals

- A third-party Delphi or Free Pascal developer should not need to implement a C callback trampoline, manual session bookkeeping, repeated UTF-8 conversions, or their own error-capture and owner-thread guards.
- Preserve the existing typed RuneRibbon, RuneControls, RuneRichControls and RuneTheme contracts. A façade delegates to these APIs; it does not recreate their wire schemas.
- Support two distinct usage models: a standalone Rune window (including a projected hidden design form) and a real toolkit-owned window with a Rune child.
- Provide a trusted-form projection equivalent in purpose to FmxToRuneJson for Delphi VCL and Lazarus LCL.
- Keep the ordinary Pascal core independent of any GUI toolkit. Never force FMX or LCL as dependencies of the portable SDK.

## Actual toolkit integration points

RAD Studio 23 VCL: the Vcl.AppEvnts unit initializes a TMultiCaster and installs its own global handlers for OnIdle, OnMessage, OnException and others; destruction clears them. This is not an innocuous automatic dependency for other people's applications. HookMainWindow observes the Application.Handle window, not the whole native input stream. Do not import Vcl.AppEvnts automatically, mutate single global delegates, or install input capture around the application loop.

RAD Studio 23 FMX: TMessageManager multicasts TFormActivateMessage, TFormDeactivateMessage, TFormReleasedMessage and TStyleChangedMessage; optional subscriptions must be filtered by the exact form, retain the subscription ID and unregister on teardown. TIdleMessage is a notification, not a continuous renderer tick. Do not replace the single platform application-event service handler. The existing native presentation and child/ancestor HWND hooks already own visibility, resize, focus, input and renderer wake.

Lazarus LCL 4.4: additive AddOn...Handler/RemoveOn...Handler APIs are suitable for narrowly scoped observers, but adding an application exception handler can suppress the framework's ordinary error presentation. Leave existing application policy alone. Use the component's native GTK child notifications and posted wake; remove only the handler/call installed by this package. Never poll on Application.OnIdle.

Verify against the actual SDK versions. Useful primary source references: RAD23 Vcl.AppEvnts.pas (TMultiCaster constructor/destructor), Vcl.Forms.pas (HookMainWindow and message processing), FMX.Forms.pas (idle/activate/deactivate/release messages), System.Messaging.pas (subscription tokens), Lazarus 4.4 lcl/include/application.inc (additive handler pairs and QueueAsyncCall).

## Portable controller

Proposed public surface (exact names and signatures are subject to prototype acceptance):

```pascal
Host := TRuneHostController.Create(Owner);  // lazy module/host lifecycle
Host.LoadTree(TreeJsonOrStream);             // validate before replacement
Host.Ribbon('Tools').LoadXml(RibbonXml);
Host.Ribbon('Tools').OnAction := HandleCommand;
Host.OnControlEvent := HandleControl;
Host.OnError := HandleControllerError;
Host.SetTheme(rtmSystem);
```

Standalone: `Host.RunStandalone(Title, Width, Height, CloseQuery)` is deliberately blocking. The existing bridge has a process-global standalone-window guard and a per-host session guard; it does not support an arbitrary number of nonblocking standalone windows or a public programmatic close command. Expose no fake `Show` or `Close` behavior. A pure Rune application may explicitly allocate a `TRuneApplication` convenience façade for creating document controllers and running one window; it must not replace a toolkit's global Application variable.

Hybrid: an ordinary Delphi/Lazarus application keeps exactly its own Application.Run. A per-slot binding attaches the borrowed controller host to an existing TRuneVclHost, TRuneFmxHost or TRuneEmbeddedLclControl. Existing child-surface wake/timer machinery remains authoritative. The framework or controller owns the binding token and uses FreeNotification to detach before freeing either component. A checked close during an active callback cannot free the C host; defer teardown and preserve the ID on failure. No duplicate ownership of the drawable, model or event loop.

State transitions: Created -> Ready after successful LoadTree -> RunningStandalone or Bound -> Ready after close/detach -> Closed. Failed loads or rejected lifecycle changes leave the prior state usable. A legacy raw callback can cause the old void host-destroy function to silently refuse a release without the new controller knowing; this is not safe enough for a third-party façade. Change the existing host-destroy result to an explicit status in the next ABI wave: BUSY preserves ownership, OK consumes it, and a null handle is an idempotent no-op. Update the native, C and Pascal declarations and actual loader tests together; do not mix the old library stamp with the new API. A successful tree replacement retires prior view/binding generations. A bound toolkit may optionally install a lease-specific synchronous detach handler to make normal owner destruction safe in either creation order; callback-time teardown is always refused. Borrowed typed Ribbon/control views are valid only while their owning controller and generation are alive. The portable router copies UTF-8 fields while borrowed C storage is live, dispatches exactly one registered consumer per event, catches all Pascal exceptions at the C boundary, and surfaces the first failure on its owner thread after unwinding. Do not trigger UI error dialogs from C callbacks or allow recursive destruction.

The portable event registry uses the bridge's ordinal, case-sensitive lookup. A native tree also rejects two names whose lowercase keys collide; projection emits canonical ASCII wire IDs and rejects their folded duplicates. Optional FMX blueprint aliases retain their separate ASCII-case rules and must reject ambiguous matches. Do not use native RTTI method name guessing as the default dispatcher. Existing FMX-specific RTTI fallback remains a deliberate toolkit adapter. Use object-method subscriptions for Delphi/FPC compatibility. Prevent duplicate user actions/owner echo; a native setter may itself invoke a handler (e.g. VCL TCustomCheckBox.SetState calls Click).

## Separate form projection

Use normally created, project-owned form instances from trusted compiled DFM/LFM resources. Walk visual Controls[], not Components[] or child HWNDs, skip internal nonauthored children under known composite controls. Do not show the source form as a second window. Scoped owner/frame names and deterministic structural paths avoid duplicate names across frames; collisions are errors. Password/protected text must be rejected before accessing a value.

A portable RuneProjection IR owns the validated node tree and structured diagnostics. VclToRuneJson and LclToRuneJson read toolkit-specific live objects and call the shared IR/writer. Initial supported family: TForm/TFrame, simple panels, labels, buttons, edits with read-only/max length, two-state checkboxes; reference client geometry converted once to DIP, exact IDs, inherited effective state, owner events. Unknown/custom/DB/owner-drawn/ActiveX/native video, complex containers or unsupported visual states raise explicit diagnostics instead of becoming generic blank layouts. Use genuine native embedding for those controls.

Initial reference snapshots do not claim full designer auto-layout. VCL alignment ordering, AlignWithMargins, constraints and client insets are not identical to FMX; LCL AnchorSide can link to siblings and ChildSizing can form grids. Follow-up wave uses actual 96/144 DPI geometry oracle on nested containers and resize/restore. Implement supported responsive subset only where differential evidence matches. Reuse the existing wire schema for reference geometry; if a new layout dialect or tab order is needed, update Rust, C/Pascal contract, tests and demos synchronously. No arbitrary textual/binary DFM or LFM stream instantiation: TReader/ClassRegistry and method resolution can instantiate components and execute code. A future data-only bounded parser is a separate feature.

## Acceptance waves

1. Portable controller/router: compile Delphi and bare FPC without toolkit units; lazy and direct bridge; transactional malformed tree rollback, event identity/exact-once, receiver removal, exception capture, reentry/thread checks, two independent hosts, stale views and failed detach.
2. Separate standalone and toolkit binding demos; actual close veto then accepted close, no extra native or Rune window; existing application handlers, timer/action/shortcut behavior unchanged; hide/resize/recreate, typed Ribbon event both directions, focus traversal and teardown. No polling or frame counts used as presentation rate.
3. DFM/LFM fixed-reference projection prototypes: actual trusted resources, common scene, nested visibility and identity, no local password data in snapshots, real callback changes hidden Pascal control once; FPC and Delphi build independently. Migrate common demo code instead of duplicating it.
4. Responsive layout and richer compatible controls/menus as verified; real toolkit geometry oracles and independent appearance, interaction, keyboard/IME, theme tests. Reject unsupported semantics visibly. No false claim of full native designer equivalence.
5. Fresh external SDK consumer tests, XMLDoc generated locally only, English documentation and complete rebuild; independent review and cleanup of owned temporary outputs after gate passes.

Keep all source and contract changes in the private repository. Run one native build per required target when native sources change; reuse verified libraries for Pascal-only waves.
