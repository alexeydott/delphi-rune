# Finite source-owned column companion

Use this Pascal companion when a source-owned table needs explicit column
visibility, filter, typed value choices, sort order or width settings. It is
a **separate stock-control document** alongside the table, not a new table
body, direct header popup, dataset adapter or virtual provider. The source
owner remains authoritative.

The model and controller are in `RuneTableHeaderModel` and
`RuneTableHeaderController`; `RuneTableHeaderCompanion` builds the visible
stock controls. Keep the [ordinary owner table](OWNER-TABLE.md) or
[owner-cell table](OWNER-CELL.md) in its own document and native slot.

## Try the neutral Win64 example

Open the [finite header companion example](../examples/pascal/RuneHeaderCompanionExample/README.md)
with a matched SDK. It uses an ordinary in-memory typed source and two real
VCL slots; the fixture also has a bridge-free pure test mode. Its native
physical layout sequence remains a separate verification boundary.

## Configure the view

A dedicated, initially unattached header document and an independently live
owner component are required. The existing permanently visible settings companion remains the
default. Its optional `Compact` property chooses the one-column
Settings/Back presentation. Neither property changes an owner's data
semantics.

To start with a small toolbar and make the settings pane collapsible, opt in
before attaching. Here `Authority` is the owner adapter, implementing the
native witness, exact pane validation, monotone clock and caption comparator.
These are application callbacks, not Rune defaults.

```pascal
// Provider supplies the detached, typed source-owned header model.
Header.Attach(Provider);
Companion.Compact := True; // optional, for narrow expanded settings
Companion.ConfigureCollapsibleToolbar(
  Authority, Authority.PaneWitness, Authority.ValidatePane);
Companion.Attach(HeaderDoc, Header, Authority,
  Authority.Witness, Authority.Clock, Authority.CompareCaptions);
Companion.InstallDetached;
// Bind HeaderDoc into its dedicated native header slot.
HeaderBinding := BindRuneVcl(HeaderDoc, HeaderHost);
```

Use an actual top-aligned header slot and a client-aligned body, not
overlapping child surfaces. The initial `Columns visible/eligible` button
uses the actual owner catalog and remains available with no visible columns.
A suggested collapsed height is 34 logical DIPs; an expanded height may be
bounded by 40% of the available pane. The host chooses the height and must
verify the current physical size and DPI, converting units only once. If
the toolbar or minimum expanded extent cannot fit, decline expansion. The
expanded pane uses real scrollable controls with a fixed Collapse button,
not an overlay outside the native slot.

Turning `CollapsibleToolbar` off while explicitly closed clears its
configuration. `PaneMode` reports the local mode; it is **not** a native
readiness or input receipt.

## Native owner callbacks and local layout

The companion routes a captured stock button press to the dedicated pane
witness; no provider action is generated. The exact live owner authorizes a
`rhoPresentedNative` gesture bound to the current claimed callback, document
generation and header attachment. Use one nonrecycled native gesture serial
namespace for the local and business captures. Do not manufacture a native
witness from a programmatic command, a cached caption, a pointer coordinate
alone, or a delayed application callback. The controller spends that serial
without invoking the provider.

The native callback must not resize, detach or destroy a surface. If the
toolkit forbids querying Drawn during ordinary native dispatch, use the
previous exact native frame witness recorded by the frame observer and the
same current callback scope. Revalidate outside dispatch before acting.
The pane validator is source-read-only and must prove all three phases:

- `rhppBeforeDetach`: exact old live header and body attachment, source stamp
  and model, native root/child/geometry/DPI and current input eligibility;
  no conflicting owner action, outstanding terminal debt or modal/capture.
- `rhppFreshDrawn`: after the header is genuinely rebuilt and rebound,
  verify the exact new header generation and current body attachment,
  actual non-overlapping geometry, unchanged intended source/model and a
  newer, successful current Drawn on **both** surfaces. The body's attachment
  proof is independent of the header ticket. Keep the exact body table
  Version unchanged; in owner-cell mode also keep its DataEpoch and
  SourceEpoch unchanged, with the same data and active cell. Native geometry,
  scope and focus epochs may advance during placement; do not compare the
  whole old stamp as if that scope were still eligible. Prove the fresh
  current stamp and independently reacquire body input eligibility.
- `rhppCancelFreshOld`: before any detachment or placement effect, prove the
  exact old binding and placement plus independently fresh old-mode scope
  and Drawn. Unchanged coordinates alone do not revive retired input.

Track the exact pending `TRuneHeaderPaneRequest` on the owner UI thread; it
is a single-use local layout request, not a business receipt. The host's
later-turn workflow is:

1. Call `Companion.Pump` outside every native callback. A
   `rhctPaneDetached` result is a local layout offer, not a mutation.
   `TryTakePaneRequest` reattests the exact current old scope and takes the
   offer once. If it temporarily fails, keep the exact outstanding token and
   retry only that same take on a later valid owner turn.
   `TryReadPaneRequest` merely exposes the identity; it does not authorize
   layout and must not be treated as a second offer.
2. Independently disarm the body input, retire old receipts, and hold a
   distinct layout-pending gate. For an ordinary body controller, use
   `InputAllowed := False` and `InvalidateReceipts`. The existing
   source/provider attachment stays alive; do not run a source-settlement
   action or requery simply to change pane height. Decline before layout if
   pending source work cannot settle safely.
3. Close the **owned header binding** and release its attachment. Change
   the actual native header/body placement at the verified owner DPI, and
   verify the final geometry. The following is the owner-side sequence;
   the layout checks and the independent body gate belong to your host.

   ```pascal
   HeaderBinding.Close;
   FreeAndNil(HeaderBinding);
   // Owner changes its own native slot height and verifies actual bounds.
   Companion.CommitPaneDetached(Request);
   Companion.InstallDetached;
   HeaderBinding := BindRuneVcl(HeaderDoc, HeaderHost);
   HeaderHost.RequestFrame;
   BodyHost.RequestFrame;
   ```

4. On later actual frames, call `ConfirmPaneDrawn(Request)`. A false result
   leaves the local routes disarmed; no replay or synthetic permission.
   Only exact success releases the independent layout-pending gate. The
   body must still reacquire its own strict native input eligibility before
   enabling its input. Passive zero-row/zero-column readiness is not a
   selection, hit, or business-action authorization.

If the owner cancels before placement, `CancelPaneRequest` needs a fresh
old-mode proof, even when the old geometry did not change. A partially
changed or uncertain placement, a failed rebuild, losing the owner, or
an unresolved terminal operation must stay disarmed. Settle the exact
owned layout terminally, detach the header, and call
`RetirePaneDetached(Request)` for that outstanding token. It never reopens
the routes. Do not free a companion while it holds an outstanding request.

Close the companion, settle the header controller, return native bindings,
and close their documents while the enclosing owner is still alive. See
[explicit owner shutdown](HOST-CONTROLLER.md#closing-an-enclosing-application-owner).
A close-query is a readiness check, not permission to dismantle an owner
before the native toolkit has accepted terminal closure.

## Source model and settings

Build the complete owner-authorized column catalog with stable typed
identities, capabilities, visibility and order; captions are for display.
The owner's committed snapshot and source stamp are the authority. A filter
draft, value choice delta, sort vector, visibility change, preset or requested
width is not applied by Rune. For a large source the separate header catalog
and committed settings can describe the whole source independently of the
loaded finite body page; see the
[explicit owner-page pattern](OWNER-TABLE.md#large-sources-explicit-owner-pages-and-independent-column-settings).
The owner admits, settles, applies and publishes the actual source result, or rejects/retires it.

The collapsed tree reads no detached option page. The expanded view may
request current typed values from the owner. Preserve unsubmitted explicit
drafts across layout-only changes with the same exact source stamp; never
silently apply them. A pending delayed filter or business receipt blocks
another layout gesture until normal settlement. This local setting pane
does not implement arbitrary native popup parity, hidden catalog reorder,
persistent native checklist sort, virtual/paged table bodies or direct
physical column-header resizing.

## Verification boundary

The development fixture was compiled strictly for Delphi Win64. Its
isolated pure mode checked 75 model, 24 pane and 17 edit-decoder assertions
without loading the bridge, creating a form or delivering native input.
That proves the tested local contracts, **not physical expansion/collapse**.
The separate actual visible fixture has not completed a real accepted
expand/collapse sequence. Do not claim equivalent desktop interaction or
cross-toolkit native parity from a source or compiler pass. Validate the
host layout, native callbacks, current Drawn and owner results on the
intended toolkit before enabling the opt-in in production.

## Integrated owner grid (development)

The existing external header companion and the integrated native header are distinct attachment modes. The integrated development profiles add compact visibility/sort/filter presentation, inline scalars, an optional date picker, complete flat or explicit paged facets, owner body actions, C1 passive detail and separate bounded C2 V1/V2 family modes. C2 is exclusive; V2 permits only expressly opted-in typed child selection, never stock child editing. The separate header companion remains a different attachment mode. Every integrated profile requires the matching generated semantic contract and one owner. See [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md). For the separately matched development width contract, see [integrated column resize and external owner width](INTEGRATED-OWNER-HEADER-DEV.md#resize-a-root-column-and-set-its-width-from-delphi-pixel-width-development-contract).
