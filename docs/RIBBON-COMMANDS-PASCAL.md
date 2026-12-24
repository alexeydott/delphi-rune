# Ribbon command surfaces from Delphi / Free Pascal

Use `RuneBridge`, `RuneRibbon` and `RuneErrors` with the matching native library.
`RuneRibbon.SurfaceTypes.inc` and `RuneRibbon.SurfaceWire.inc` belong **beside**
`RuneRibbon.pas` in a source distribution; neither is a runtime dependency.
No new DLL entry point is needed: the typed API uses the same XML import,
snapshot and atomic patch functions. The current Pascal bindings require the matching native contract before importing any document. A Ribbon that uses only supported markup does not make an older DLL or shared library compatible.

## Safe starting point

For a controller-managed tree, load the ordinary tree with a named Ribbon
leaf, then call `Doc.Ribbon('Tools').LoadXml(XmlText)`. Use the
[included starter applications](HOST-CONTROLLER.md#minimal-native-application-examples)
for event registration and lifetime management.

For a borrowed native host, create a `TRuneRibbon` bound to its existing Ribbon
node. `TRuneRibbon.PrepareStandalone(Host,'Tools')` is only for a fresh ribbon-only
host or an intentional whole-tree replacement; it discards all other controls.
Assign the wrapper's
`OnAction`, `OnPreview`, `OnChange`, and `OnNavigation` handlers. Forward actual
host events through `Ribbon.HandleEvent(NodeName,EventKind,Payload)` on your
application's dispatch route; don't call handlers from names read out of XML.
`HandleEvent` returns false for a different node or unrelated event. The
raw Ribbon wrapper **borrows** the host. Unregister/stop your native callback before
freeing the wrapper, then destroy the host. Never let a Pascal exception
cross a C callback; report it to your event loop.

`Ribbon.LoadXml(XmlText)` and `Ribbon.LoadXml(Stream)` consume UTF-8 markup.
The stream is read from its current position; it need not seek and is not freed.
`ReadState` returns an owned snapshot: local edits to it do not change the host.
Pascal dynamic-array assignment shares its storage; use `Copy` for snapshots
you intend to retain and modify independently. See
`tests/acceptance/RuneRibbonSurfaceTests.dpr` (source checkout)
for a complete Delphi and FPC acceptance client, and
`tests/acceptance/RibbonSurfaceConsumer.xml` for all six surfaces.
Both files belong to the full source checkout, not the SDK archive.

| Surface | Read | Owner writes (quiet; no echo) | Actual user event |
|---|---|---|---|
| Color palette | `Collection.SelectedId, Color, Automatic, NoColor`; group/row IDs and captions | `SelectCollectionEntry`, `SetPaletteColor`, `SetPaletteAutomatic`, `SetNoColor` | `OnPreview` preview/cancel if declared; `OnChange` committed choice; `OnAction` explicit Other request |
| Gallery | `Collection.Groups, Entries, SelectedId`; row tag, visibility, enabled, local icon | Replace groups, rows and selection together with `UpdateCollection`; update columns/size/inline independently | Preview/cancel and one commit identified by stable item ID, not caption or index |
| Undo | `Collection.Entries` in newest-first order | Replace history through `UpdateCollection` **after the document owner decides what happened** | Preview carries `UndoIds, Count`; `OnAction` commit requests exactly that prefix. Rune never undoes or removes a document action |
| Quick Access Toolbar (QAT) | `State.Qat.Present, Visible, Position, Items`; each placement has its own `Id` and target `CommandId` | `SetQuickAccess`, `SetQuickAccessPinned`, `MoveQuickAccess` (zero-based over **all** placements), or a root batch | Invoking a pin emits one committed target action (`Phase=repCommit`) with `Source=rsoQuickAccess, SourceId=placement`. Pin/move/position emits `OnNavigation`, not another invocation |
| Backstage | `State.Backstage.Present, Open, ActivePage, Pages` and actual page controls | `NavigateBackstage`, `SetBackstageOpen`; replace a recent page's real entries as an ordered collection | Open/page changes emit `OnNavigation`; recent action includes page ID, `ItemId, ItemTag` but never opens a file |
| Context tabs | `State.ContextGroups`; use `Control(GroupId)` for `Visible, Accent, Children`; `State.ActiveTab` is authoritative | `SetContextVisible(GroupId,True,TabId)` reveals and selects in one revision; `SetContextAccent` independent | Normal tab notification; hiding the active context makes the model choose an available tab. Read the resulting state instead of guessing |

A structural event may identify a **toolbar**, which is not an ordinary button.
Use `State.TryControl(E.Id,C)`, `State.Qat` and `State.Backstage`, rather than calling
`State.Control(E.Id)` unconditionally. Root `Commands` lists independently
declared commands, including QAT targets. An event's `Callback` is the routed,
symbolic name for that occurrence; `DeclaredAction` / `DeclaredPreview` preserve
the wire metadata when supplied. Missing event fields are not inferred from captions.
`SourceName` / `Action` retain the raw future-compatible names alongside typed values.

### Palette: five meanings, not two

* A swatch has a stable selected ID. Two labels or colors may be identical.
* A custom RGB has `Color.HasValue=True` and no selected ID. `#000000` and
  `#FFFFFF` are actual colors; RGB is always `#RRGGBB`, never Delphi's BGR TColor.
* Automatic is a distinct bound choice (`Automatic=True`); its authored fallback
  may itself be black. Check both the flag and optional color.
* Explicit No Color is available only when declared (`noneLabel`); its commit
  carries `NoColor=True, Color.HasValue=False, SurfaceAction=rsaNoColor`.
* No selection has no ID, RGB, Automatic or NoColor. Use
  `SetPaletteColor(Id,TRuneRibbonOptionalColor.None)` to clear. Setting
  `SetNoColor(Id, False)` clears only an existing No Color selection; it does not
  turn a white swatch into an empty selection. “Other” is an explicit **request**;
  returned color data is independent from whether the application supplies a picker.
  Setting an optional label to an empty string in a selected delta clears it.

With `defaultCommand="true"` the primary part invokes the current choice (`OnAction`, `SurfaceAction=rsaApplyCurrent`, `repCommit`) while its arrow opens the list. Repeating the primary action is meaningful even if the selection has not changed. Undo requests the newest eligible prefix of one; it does not consume it. A missing current selection does not invent a default. In an owner patch select `rcfDefaultCommand` and set `Data.DefaultCommand`.

### Run Studio surfaces from the complete demo package

Studio surfaces is not included in the private SDK archive. Open
**Studio surfaces** in `RuneRibbonGallery` from the complete demo build
(or use `--sample surfaces`). The demo reads `ribbon-samples/ribbon-sample-surfaces.xml`. In the source checkout, see `examples/pascal/RuneRibbonGallery/samples/ribbon-sample-surfaces.xml` for the authored layout and `examples/pascal/RuneRibbonGallery/RuneDemoSurfaceDocument.pas` for its independent Pascal document journal.
The document starts as “Cover proof” at (24, 12). Undoing Move and Rename in
one request restores “Untitled” at the origin and leaves one real undo operation,
Create. Delphi first validates the exact newest-first prefix against its own
before-states, proposes a result, patches the Ribbon rows and document label with
the event version, then publishes the new document state. Selecting Picture Tools
reveals and activates its actual tab. “Use studio ink #8E3B63” demonstrates
an explicit owner choice for Other, not a system dialog. The sample never opens
recent files; arbitrary `--xml` inputs do not receive the Studio bindings.

### A guarded, atomic update

For an event handler, pass the **event's version**, not a newly read version that
would accidentally make stale work valid:

```pascal
procedure TController.ChooseStyle(const E: TRuneRibbonEvent);
var D: TRuneRibbonModelDelta;
begin
  if (E.SurfaceKind <> rskGallery) or (E.Phase <> repCommit) then Exit;
  D := Default(TRuneRibbonModelDelta);
  D.Fields := [rmfControls, rmfQatPosition];
  D.QatPosition := rqpBelow;
  SetLength(D.Controls, 1);
  D.Controls[0].Id := 'sharedSave';
  D.Controls[0].Delta.Fields := [rrLabel];
  D.Controls[0].Delta.LabelText := 'Save style ' + E.ItemId;
  try
    Ribbon.ApplyModelAt(D, E.Version);
  except
    on ERuneRibbonStaleError do Exit; // document changed; don't retry blindly
  end;
end;
```

Get the expected version from this Ribbon's snapshot or callback. It addresses the **whole imported Ribbon**, not one command and not the controller's `Generation`. Identical XML imported a second time is a new document. After reimport, tree replacement, or closing and recreating the host, a guarded update with the old version is stale even if all command IDs and the new revision look the same. In the replacement tree, obtain a new wrapper with `Doc.Ribbon(NodeName)`; do not call the old wrapper. An invalid import keeps the active Ribbon. Never store versions in files or carry them across processes. Unconditional setters do not supply this stale-write protection; use `UpdateAt` or `ApplyModelAt` for a delayed edit derived from a snapshot.

With a matching token all fields succeed in **one** revision or all roll back.
An identical owner patch does not advance the revision. Reordering entries/pins
must use stable IDs; never infer identity from labels or array position.
`OnPreview` is transient; do not make a document change on `repPreview` or
`repCancel`. A successful user change has already reached the committed snapshot
when the handler runs. A pending interaction can become stale after an owner edit
or reload. `UpdateAt` and `ApplyModelAt` raise `ERuneRibbonStaleError` on stale
versions, `ERuneRibbonError` on a rejected patch, `ERuneProtocolError` for a malformed
native reply. Register handlers only while the host and their owner are alive.

For a native collection replacement use `TRuneRibbonCollectionEntry.Make` (new rows
default visible and enabled); use `TRuneRibbonCollectionGroup.Make` for groups.
Select the exact `rcf*` fields. Omitting `rcfEntries` retains rows; including it
with an empty array clears them. Only one of `rcfSelectedId, rcfColor, rcfAutomatic,
rcfNoColor` may be present in a collection patch. Use a single root batch when
moving placements or updating related command and navigation state together.

### Private assets and testing

A row or command may carry `TRuneRibbonIcon.Font(Family,Glyph)`,
`Svg(MarkupOrStream)`, or `Png(BytesOrStream)`. Font-family registration belongs
to the existing host API; an imported filename or URL never implicitly registers
a font. Private PNG bytes are copied by the factory and validated by the native
decoder (64 KiB per encoded PNG; at most 256×256 px). `ResourceRef` is inert
metadata, not a path: the SDK doesn't search a source tree, fetch a remote resource,
launch a document, or replace missing art with arbitrary content. A standalone
asset factory checks bounds/encoding; full renderer validation happens at
successful import/patch. The native document enforces aggregate asset budgets.

The following tests belong to the full source checkout. Build
`tests/acceptance/RuneRibbonSurfaceTests.dproj` on Win64, or compile
`tests/acceptance/RuneRibbonSurfaceTests.dpr` with `fpc -Mdelphiunicode -Fudelphi -Fidelphi`
on Linux x86-64 using a separate unit/output directory. Pass the exact native
library through an absolute `RUNE_BRIDGE_LIB_PATH` and the explicit fixture path.
A single-threaded FPC client on GNU/Linux x86-64 needs no application-wide linker
flag or wide-string manager to load the library and round-trip Ribbon Unicode.
The lazy loader links the OS dynamic-loader symbols (libdl on older glibc, libc
on glibc 2.34+). This is not a musl compatibility claim. Applications creating
Pascal threads should still initialize their thread manager as usual.
For instance, from the checkout run the built executable with
`tests/acceptance/RibbonSurfaceConsumer.xml`. `--routes-only` deliberately tests
Pascal decoding and compatibility only; it is **not** evidence a GUI interaction
occurred. Use `RuneRibbonGallery --xml file.xml --trace path` for actual
native actions; the diagnostic trace is opt-in. With that source-checkout fixture add
`--toggle-context ctx format` to connect only its explicit `ToggleContext` button to a
version-checked, in-memory owner update and log the actual active-tab fallback.
This demonstration hook requires an explicitly provided XML file and trace. The test fixture never opens
an external application.

## Fixed utilities: one command, multiple placements

Use `<utilities>` when the author owns the order and membership of a top-level
command menu. Use the QAT when the **user** should be able to pin, unpin or move
commands. A utility is not a second button. A toggle referenced from both
surfaces has one canonical caption, icon, enabled/visible flag and pressed value.

```xml
<commands>
  <toggleButton id="systemPolicy" label="Follow system" pressed="true" onAction="ChoosePolicy"/>
  <toggleButton id="lightPolicy" label="Light" onAction="ChoosePolicy"/>
  <toggleButton id="darkPolicy" label="Dark" onAction="ChoosePolicy"/>
</commands>
<utilities id="policyMenu" label="Appearance" keytip="U">
  <item id="useSystem" ref="systemPolicy"/>
  <item id="useLight" ref="lightPolicy"/>
  <item id="useDark" ref="darkPolicy"/>
</utilities>
```

These are children of `<ribbon>`. Each of the 1–256 items needs a unique
placement ID and a distinct, existing button, toggle or hyperlink target.
A hyperlink carries data to the owner; the bridge does not open it. Unknown
references, unsupported targets, duplicate IDs and attempts to patch item order
are rejected without changing the last good model. Reload markup to change
membership. Documents without this section return `State.Utilities.Present=False`.
A different native SDK contract is rejected before the first host, not treated as an absent toolbar.

`State.Utilities.Items[i].Id` identifies where the command appeared;
`CommandId` identifies what the application does. Resolve a placement without a
second bridge call: `State.TryUtilityTarget('useLight', Command)`. Hidden and
disabled targets remain in the authored array; inspect `Command.Visible` and
`Command.Enabled`. Use `Ribbon.SetUtilitiesVisible(False)` for the whole menu,
or combine `rmfUtilitiesLabel`, `rmfUtilitiesKeytip`, `rmfUtilitiesVisible`
and `rmfControls` in one `ApplyModelAt` transaction. An empty explicit keytip
suppresses it; changing a label only recomputes an *inferred* keytip.

For a real click, handle `OnAction` once. `E.Source=rsoUtilities`,
`E.SourceId='useDark'`, `E.Id='darkPolicy'`, `E.Callback='ChoosePolicy'` and
`E.Phase=repCommit` describe one occurrence. A toggle also sets `HasPressed`;
a QAT occurrence keeps its distinct `rsoQuickAccess` source. The owner selects
an application action using a known ID/callback, not executable text from the XML.

### Theme example: requested policy is not the effective palette

The Ribbon does not interpret theme IDs or impose a radio group. Call
`SetRuneTheme(Host, rtmSystem|rtmLight|rtmDark)` in your handler, then read
`GetRuneTheme(Host)`. Use **Requested** to check exactly one command. With
System requested, **Effective** can be Light or Dark and **Source** tells you
whether that value was observed from the platform or is the documented dark
fallback. Choosing Light/Dark explicitly yields `rtsExplicit`.

```pascal
Theme := GetRuneTheme(Host);
Delta := Default(TRuneRibbonModelDelta);
Delta.Fields := [rmfControls];
SetLength(Delta.Controls, 3);
for Mode := Low(TRuneThemeMode) to High(TRuneThemeMode) do begin
  // PolicyIds is an application-owned array[TRuneThemeMode] of string.
  Delta.Controls[Ord(Mode)].Id := PolicyIds[Mode];
  Delta.Controls[Ord(Mode)].Delta.Fields := [rrPressed];
  Delta.Controls[Ord(Mode)].Delta.Pressed := Mode = Theme.Requested;
end;
Ribbon.ApplyModelAt(Delta, E.Version);
```

Use the requested command's ID even when a click on the already selected toggle
reports `Pressed=False`: refresh the three check marks from Requested instead of
accidentally turning off the active policy. Neither the host theme setter nor
this owner patch emits a user action. A theme transition and a Ribbon transaction
are separate APIs, not a distributed transaction. If a reentrant update changed
the Ribbon version, catch `ERuneRibbonStaleError`, reread the current model and
theme, and reconcile only bindings still present; do not replay a stale click.
Changing the OS, rebuilding the view, or installing a font is unnecessary.

In the source checkout, `tests/acceptance/RuneRibbonUtilitiesTests.dpr` is the portable Delphi/FPC client and `tests/acceptance/RibbonUtilitiesConsumer.xml` is its working markup.

### Snapshot fields and event payloads

`ReadState` expects the current complete snapshot. A toolbar or other optional surface not declared in XML is reported as an explicit JSON `null`; an empty font catalog is `[]` with an empty source map. A missing required field, contradictory type or invalid counter raises `ERuneProtocolError` rather than producing a fabricated default. Event payloads are intentionally sparse and keep their own per-action rules; an ordinary button does not need a made-up phase.

## Reuse existing Pascal commands

`RuneRibbonCommandBindings` is a toolkit-neutral helper for ordinary Ribbon
buttons and toggle buttons. It does not discover arbitrary methods or replace
an existing callback. A receiver can implement the same typed command for
several exact, case-sensitive ordinary XML control IDs. QAT and fixed utility
references preserve the canonical ID and particular placement in
`Event.SourceId`; they share the canonical command's state. For distinct
availability at two ordinary positions, declare two IDs.

```pascal
// Within the owner of these methods, after importing the markup:
Bindings := TRuneRibbonCommandBindings.Create(Self);
Bindings.Bind('save', Self, QueryCommand, ExecuteCommand);
Bindings.Bind('saveCopy', Self, QueryCommand, ExecuteCommand);
Bindings.Attach(Doc, 'Tools');
Doc.SetRibbonHandler('Tools', rhAction, RibbonAction);
Bindings.Refresh;
```

```pascal
procedure TEditor.QueryCommand(const Id: string;
  var State: TRuneRibbonCommandState);
begin
  State.Enabled := DocumentCanSave;
  State.Visible := DocumentIsOpen;
  // For a toggle button, also return the authoritative owner Checked value.
end;

procedure TEditor.ExecuteCommand(const Event: TRuneRibbonEvent);
begin
  // Route to real application operations. For toggles, adopt Event.Pressed,
  // never invert the native committed state a second time.
  if Event.Id = 'save' then
    SaveDocument
  else if Event.Id = 'saveCopy' then
    SaveDocumentCopy;
end;

procedure TEditor.RibbonAction(const Event: TRuneRibbonEvent);
begin
  case Bindings.Dispatch(Event) of
    rbrUnclaimed: HandleOtherRibbonActions(Event);
    rbrHandled, rbrRejected: Bindings.Refresh;
  end;
end;
```

This example assumes the command does not close or replace the document; for
commands that do, defer lifecycle changes and refresh only a current explicit
attachment. If either the command or a later refresh fails, never retry the
command automatically. Correct the owner or attachment and refresh separately.

The helper accepts ordinary direct button/toggle actions and committed QAT or
fixed-utility invocations. It verifies the current version, the exact source
occurrence, parent availability and the receiver's live state.
Two real direct clicks may have the same revision and both must be dispatched.
Call Dispatch exactly once per received callback. Preview, navigation, tab
selection and editor changes belong to their existing event routes; Backstage
page command routing is outside this helper. Never fall through for a claimed
rejected command. Defer work such as native modal dialog display outside the
callback and independently revalidate the current application action before
executing it.

The controller and receivers are borrowed through component notifications.
A destroyed receiver remains a claimed, disabled command after Refresh. Detach
before changing declarations or reimporting the Ribbon; explicitly attach to
the replacement generation. All operations run on the owning UI thread.
Queries are side-effect free and receive current appearance as a starting
point; no message pumping, object destruction or bridge mutation in queries.
Refresh reads one snapshot, compares bound appearance fields and applies a
single version-checked patch only when necessary. Keep command bodies and
application-specific adapters in application code, not in the SDK.

The source-checkout regression program
`tests/acceptance/mvvm/RuneRibbonCommandBindingsTests.dpr` uses a real bridge
model and synthetic typed receipts to check routing, stale versions, lifetime
and atomic updates on Delphi Win64 and Linux Free Pascal.
