# Embedded Ribbon popup regions (Win64 VCL)

A normal embedded Rune host occupies a rectangular native child window. Native
siblings retain their native drawing, focus and events. A Ribbon menu drawn
inside a short child cannot extend outside that child's client area.

The opt-in bounded presenter keeps **one Rune runtime, one existing controller
and one native child**. A separate, empty VCL layout slot reserves the Ribbon
strip. A borderless sibling Rune window extends down to the shared client
boundary. Its Win32 region contains only the strip and the actual visible
rectangles of supported open menus. Outside that region the original native
siblings remain visible and interactive.

This is not a transparent/composited native-window layer. It supports ordinary
Ribbon menus, submenus, split-menu branches, drop-down lists and collapsed
groups of plain menu items. In this mode the menu surfaces are intentionally
opaque and square, with no exterior shadows. Compound editor/collection
popups, Backstage, auxiliary application popovers and menus outside the common
client require a different presenter or an explicit application fallback.
Do not advertise them as supported by this bounded mode. The feature is Win64
VCL/Windows only; the additional native calls are present but return
`RUNE_UNSUPPORTED` on other platforms.

## Starting a bounded Ribbon

Use `RuneVclRibbonOverlay` for a full-width top-aligned, noninteractive slot.
The slot and the controller remain owned by the application. The presenter
owns the separate sibling child and its controller lease. All methods are
called on the native GUI thread.

For example, in a form which already owns a loaded Window/host controller:

```pascal
uses
  RuneHostController, RuneRibbon, RuneVclRibbonOverlay;

const
  RibbonHeightDips = 132;

procedure TDocumentForm.CreateRibbon(const RibbonXml: string);
begin
  // RibbonSlot is an empty TPanel on the same client parent as the native view.
  RibbonSlot.Align := alTop;
  RibbonSlot.Height := MulDiv(RibbonHeightDips, CurrentPPI, 96);
  RibbonSlot.TabStop := False;

  FController.LoadTree(RuneRibbonOverlayTree('Ribbon', RibbonHeightDips));
  FController.Ribbon('Ribbon').LoadXml(RibbonXml);
  FRibbonOverlay := TRuneVclRibbonOverlay.Create(Self, RibbonSlot,
    FController, RibbonHeightDips);
  FRibbonOverlay.OnFallback := RibbonFallback;
  if FRibbonOverlay.Failed then
    RibbonFallback(FRibbonOverlay);
end;
```

`RuneRibbonOverlayTree` creates a client-sized root containing a fixed-height,
top-aligned Ribbon. Do not use a client-aligned Ribbon in this mode: its layout
would incorrectly expand to fill the native view. The slot must span the
parent's width and match the logical strip height at its current DPI. Menus can
use the client space below the slot origin; they cannot cover an independent
top-level window, ancestor nonclient area, or another desktop.

The host form must call `SyncLayout` after showing the form and after layout or
DPI changes. Before an owner-controlled layout transition call
`BeginLayoutChange`, which conceals any stale region, then `SyncLayout` once
the slot geometry is settled. Hidden and zero-sized slots stay concealed. The presenter keeps its native input disabled until the current surface has actually drawn and the exact binding, physical viewport and installed region agree. A successful no-draw callback alone does not authorize startup or resized input. Before disposing or reparenting, inspect `CallbackActive` on the owner GUI thread; if true, defer teardown until the current overlay/native/controller callback returns. A false result does not remain valid across message pumping. For a staged replacement, pass `False` as the optional `AInputAllowed` constructor argument. Set `InputAllowed := True` only after the owner has committed the replacement; it schedules another readiness check rather than enabling input synchronously. Disallowing input immediately retracts the strip mask and disables the child; the next safe frame dismisses any logical popup, even if permission is granted again before that frame.

The presenter owns the masked child, region and binding. Treat `Surface` as borrowed and do not free or reparent it. VCL also destroys child controls when their visual parent is destroyed. If the slot, parent, controller, surface, region or binding retires first, the presenter enters a terminal `Failed` state, discards its geometry witness and disallows input. Component-removal notifications do not call the renderer or owner fallback handler. A surviving child applies a terminal local input fence synchronously in the native subclass (before the VCL message handler), rejects already-targeted stale pointer, keyboard and text/IME messages without replay, and is concealed on a subsequent native message; check `Failed` after endpoint disposal and schedule owner teardown outside callbacks. The `Surface` property can be nil after parent-driven destruction.

Keep your existing application event handlers. For example, if the application
already observes the VCL message loop:

```pascal
procedure TDocumentForm.ApplicationMessage(var Msg: TMsg; var Handled: Boolean);
begin
  // Existing application observation remains in this handler.
  if FRibbonOverlay <> nil then
    FRibbonOverlay.ObserveMessage(Msg);
  // Do not set Handled merely because a popup was dismissed.
end;

procedure TDocumentForm.FormDeactivate(Sender: TObject);
begin
  if FRibbonOverlay <> nil then
    FRibbonOverlay.NotifyDeactivate;
end;
```

Also call `NotifyDeactivate` before displaying an unrelated modal surface or
explicitly moving focus to another native destination. The owner resolves any
close/error notifications and releases the overlay before destroying the
borrowed controller or slot. Free it on the owner thread after callbacks have
returned.

An outside mouse-down delivered to a native sibling dismisses the current
supported popup once. The original down/up and application behavior are not
consumed, replayed or converted to a synthetic Rune command. A drag in progress
with capture held by the Rune child is not stolen. A stale/broken HWND region is
concealed rather than exposing a full-client input interceptor. On unsupported
geometry or an unsupported popup `Failed` and `Failure` describe the problem.
`OnFallback` notifies the owner after concealing the masked child; defer
switching the presentation, showing a modal UI or destroying components to a
later owner-thread message. The SDK does not invent an implementation of an
unsupported control.

## Low-level APIs

`TRuneEmbeddedSession.EnablePopupGeometry(True)` explicitly enables this
presentation geometry; default embedded and standalone windows do not use it.
`ReadPopupGeometry` copies a validated `TRuneEmbedPopupSnapshotV1`. It is an
atomic, bounded record (592 bytes, 33 physical rectangles maximum).

- `Session` and `Generation` identify the native session and current binding.
- `Viewport` changes on binding, physical resize or visibility transitions.
- `Frame` increases for actual successful draws (including the synchronous
  internal keyboard path); it is not monitor scanout or a frame-call counter.
- `Popup` identifies one open logical menu gesture. It is not a stable command
  ID. The current nested branch and model revision must actually be presented
  before the bridge advertises geometry.
- `WidthPx`, `HeightPx` and `Scale` identify the physical client viewport.
- `Rects` are clipped physical client pixels with exclusive right/bottom.
  `RectCount` is zero unless status is Presented. Reserved and unused fields
  are zero. Rectangles are not mouse-action authorization tokens.

The four status constants in `RuneBridge` are:

| Status | Meaning and native owner behavior |
| --- | --- |
| `RUNE_EMBED_POPUP_CLOSED` | No visible supported popup, disabled or hidden: keep only the strip. |
| `RUNE_EMBED_POPUP_PENDING` | A supported logical gesture exists, but no matching presented geometry is available: keep only the strip. |
| `RUNE_EMBED_POPUP_PRESENTED` | All current plain-menu surfaces have actual current-frame clipped rectangles: union the strip and these rectangles. |
| `RUNE_EMBED_POPUP_UNSUPPORTED` | A different kind of popup/presentation is required: conceal the bounded presenter and apply the owner's fallback policy. |

`DismissPopup(Witness)` only closes the expected **whole** logical supported
menu. It never invokes a command or replays a pointer. An older or replaced
popup token cannot dismiss a newer gesture. A binding/viewport mismatch or a
future frame is rejected as stale; an earlier frame of the same still-open
root is intentionally permitted for whole-menu outside dismissal. This
permission does not extend to selecting rows or dispatching pointer hits.

The equivalent C ABI is
`rune_bridge_embed_popup_mode_v1`, `rune_bridge_embed_popup_snapshot_v1`,
and `rune_bridge_embed_popup_dismiss_v1`. The snapshot call checks the exact
output size and non-null pointer before writing anything. With the correct
size, the output is zeroed before session validation and then fully populated
on success.



### Observed native dismissal

`DismissPopup` and the original `rune_bridge_embed_popup_dismiss_v1` are
invalidation-only operations for owner-controlled persistent checked menus.
Do not use an invalidation to commit source changes. The exact paired contract
also exposes `TRuneEmbeddedSession.DismissPopupObserved` and
`rune_bridge_embed_popup_dismiss_v2`. The latter carries the actual session,
binding generation, viewport, applied frame and popup token, plus a cause:
`rpcInvalidated`, `rpcOutsideObserved`, or `rpcOwnerDeactivated` in Pascal.
Use the observed causes only for a real, trusted native gesture or actual
owner deactivation with the corresponding current applied witness. A generic
permission change, hidden/disabled surface, rebind, resize, fault, or stale
mask is invalidation, not a business-level close.

The native observation is bounded to its original time and exact scope; do
not renew it when deferred work is delivered. The current applied frame
compatibility is reset when layout, popup path, region or source lineage
changes. A successful physical dismissal only schedules the managed owner
receipt. The original sibling pointer/focus remains independent. Only a
claimed, current persistent `rmmClosed` with `Commit=True` authorizes the
owner to commit an accepted dirty selection; a generic dismissal is never a
replacement source action.

For a custom Win64 VCL owner, `TRuneVclHost.OnFrameReady` is an optional,
coalesced, generation-tagged notification after the native frame call and
scheduler return. It includes successful no-draw calls because an earlier
synchronous keyboard frame may already have drawn. It is safe to read the
session's popup witness, check `HasDrawnCurrentSurface` and apply a native HWND region here. It is not safe
to rebind/destroy the host or pump messages in this callback.

`TRuneVclPopupRegion` is the low-level region-only guard; it does not attach
Rune or own either the native child or its parent. Use it when the application
already manages a bounded sibling HWND:

```pascal
if Surface.HasDrawnCurrentSurface and Region.ReadExtent(Extent) then
begin
  Witness := Surface.Session.ReadPopupGeometry;
  if (Witness.WidthPx = Cardinal(Extent.Width)) and
     (Witness.HeightPx = Cardinal(Extent.Height)) and
     (Abs(Witness.Scale - Extent.Dpi / 96.0) < 0.0001) then
  begin
    // Build physical TRect entries from Witness.Rects only if Presented.
    // Otherwise the list is empty; the strip stays masked.
    if not Region.Apply(Extent, StripRect, PopupRects, Witness.Popup <> 0) then
      { defer a layout/handle recovery };
  end;
end;
```

The low-level region guard cannot determine which Rune tree was authored. It
expects a borderless, nonmirrored child whose HWND and direct parent belong to
the same thread/process, correctly sized in physical pixels. It retains an
independent HRGN proof to avoid using an altered/recreated HWND's stale region.
Install the strip before displaying or expanding a child, and keep input disabled until a current draw and region proof agree. Never clear the
mask of a visible full-client HWND. Call `Conceal` before an owner-controlled
layout transition, reapply a valid strip and then show. `ObserveOutsideDown`
only classifies actual queued messages; your owner performs the separate
session-fenced dismissal and preserves the original native event.

## Local tests

`tests/acceptance/RuneVclPopupRegionTests.dproj` uses runtime themes and
PerMonitorV2. It contains generic native controls and a separate real Rune
Ribbon fixture. Build with RAD Studio and run:

- `RuneVclPopupRegionTests.exe --self-test`: deterministic native region,
  extent, focus, capture, handle recreation and outside-click routing checks;
  this mode does not load a renderer.
- `RuneVclPopupRegionTests.exe --actual-rune --self-test`: actual masked Rune
  host/controller, root and nested menu rectangles over a native sibling,
  owner permission/current-draw input gating, immediate disarm/reallow with a
  live menu, native hit route, action/dismiss and resize proofs.
- `RuneVclPopupRegionTests.exe --callback-guard`: actual staged surface, deliberate
  invalid slot fallback, callback-active observation and synchronous destruction refusal.
- `RuneVclPopupRegionTests.exe --lifecycle=surface|parent|slot|region|binding|observer|controller` (choose one value per run): actual open menu, independent endpoint removal, terminal failure, synchronous stale input rejection before the posted conceal (including dialog key and Unicode/IME routing), native hit and concealment, no callback during component destruction, and ordinary final disposal.

Supply the matching DLL via `RUNE_BRIDGE_LIB_PATH` for either actual Rune mode.
All modes return a nonzero process exit code on failure. Build with
`AutopilotBridgePath` and omit `--self-test` to use the corresponding native
or actual Rune Run checks button through Autopilot. Run on a private desktop
when the user's foreground desktop is busy; neither fixture requires global
pointer injection. The inactive-desktop tests observe native region/hit routing
and target already hit-tested HWNDs, not physical foreground pointer or WGC
compositor presentation. Those remain separate visual acceptance checks on an
available Windows desktop.
