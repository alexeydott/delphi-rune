# Integrated owner grid: chooser, filters, distinct values and detail (development)

Use `TRuneIntegratedGridController` when Delphi owns the data and rules, but Rune should draw the grid, compact column chooser, inline filter row, distinct-value popup, calendar and read-only child table. The controller handles the native transport and paired publication; the application supplies detached data and one typed mutation. Rune does not query a database or persist application settings.

These are explicit Win64 development profiles, requiring the **matching** Rust library, Pascal SDK and generated contract. The canonical manifest declares 65 application and four diagnostic exports (69 raw); the semantic fingerprint can change without an export-name change. Do not mix earlier development versions or use the historical 0.5.0 binaries with these sources. The tagged release is unchanged. Previously qualified individual retained CPU/worker and detached controller scenarios are not qualification of the combined production library. Physical desktop input, native compilation, complete GUI acceptance and application migration remain separate gates.

| Opt-in | Behavior |
| --- | --- |
| `Attach` | Compact root column chooser, visibility/owner presets and sorting, passive body. |
| `AttachInlineFilters` (B1/B2a) | Same chooser plus typed inline filter operators, explicit Clear, and optional civil-date picker. |
| `AttachFacetFilters` (B2b) | Same features, plus at least one explicitly declared complete flat distinct-value facet. |
| `AttachPagedFacetFilters` | Explicit grouped/paged facet policy with detached token/cursor page reads; optional body actions on the same root owner. |
| `AttachCustodialPagedFacetFilters` | Same paged profile with separately opted-in exact local owner receipt custody from claimed receipt through terminal ACK and natural completion. |
| `AttachBodyActions` (D1) | Explicit typed owner selection, pressed-cell/copy witness, keyboard navigation and declared row/cell commands; optional inline filters. |
| `EnableDetails` (C1) | One read-only depth-one child table for an exact displayed master occurrence, independently declared child columns. |
| `EnableDetailTree` (C2 V1) | Separately enabled bounded passive family (depth at most two, at most four mounted branches), with exact occurrence/relation paths. |
| `EnableDetailTreeV2` (C2 V2) | Separate matched family contract; optional selection-only child leaf view and independent owner lifetime/revision proof. No fallback to V1. |

The old [separate owner header companion](OWNER-HEADER.md) remains a separate workflow; never attach both writers to one grid. The ordinary body remains passive unless D1 is explicitly enabled; D1 commands are owner actions, not stock editing or SDK clipboard writes. Grouped/paged facets require the exact declared profile and one delivered read token per posted page; they do not imply arbitrary grouped expressions or general remote table paging. C1 permits only one read-only depth-one child; root actions require an idle C1 catalogue, not mounted/pending/terminal debt. C2 V1/V2 instead hold one exclusive bounded family; even an enabled empty C2 registry excludes positive competing root source mutations. Disable and settle that family before returning to competing root actions. Stock cell editing, column moves, arbitrary filter expressions, date ranges/relative-date expressions, unbounded recursive detail and editable child tables remain outside these profiles. Individual controls and business logic outside this grid are unchanged.

## 1. Bind one owner

Use `RuneHostController`, `RuneTableModel`, `RuneTableCellModel`, `RuneTableHeaderModel`, `RuneTableHeaderController`, `RuneIntegratedHeaderModel` and `RuneIntegratedGridController`, plus your toolkit binding. Derive one `TRuneIntegratedGridProvider`:

| Provider method | What the application supplies |
| --- | --- |
| `Current`, `ReadState`, `ReadBody` | Current owner stamp and **detached** complete header/body data from the same revision. Read-only. |
| `CanApply` | Check the current owner state, stable key, permitted action and typed criterion. No mutation. |
| `SettleAndDisarm` | Settle any additional source-owned editor before dispatch. No second Apply. |
| `Apply` | Make the one authoritative owner change, report the real effect on `TRuneHeaderReply` immediately. |
| `ReadInlineFilterProfile` | Optional typed scalar/date/facet presentation for the exact current owner state; default denies. |
| `ReadFilterFacet` | Optional one detached, complete flat typed value catalogue for an exact delivered facet token. Read-only. |
| `ReadDetailRelations`, `ReadDetail` | Optional C1 relation catalogue and one detached read of the exact child; default denies. |
| `ReadFilterFacetPage` | Optional grouped/paged owner catalogue; one exact detached page for an actor-issued query/cursor, not a write. |
| `SupportsPagedReceiptCustody`, `BeginPagedReceiptCustody`, `CompletePagedReceiptCustody` | Optional paged local receipt custody, independent of native status; completion after exact terminal ACK and natural owner return. |
| `ReadDetailTreeRelations`, `ReadDetailTreeChild`, `DetailTreeBranchCurrent` | C2 V1 passive exact root/child detached reads and independent branch attestation. Default denies. |
| `SupportsDetailTreeV2`, `ReadDetailTreeV2Relations`, `ReadDetailTreeV2Child`, `ObserveDetailTreeV2LoadWitness`, `ObserveDetailTreeV2Witness` | C2 V2 separate opt-in and actual detached loads, independent live provider occurrence/lifetime/revision observation before publication and while mounted. |
| `CanApplyDetailTreeV2Selection`, `BeginDetailTreeV2SelectionBorrow`, `ApplyDetailTreeV2Selection`, `ReadDetailTreeV2SelectionAfter`, `EndDetailTreeV2SelectionBorrow` | C2 V2 one exact selected leaf action and full owner postread under one natural local borrow. Default denies; no replay. |

Keys are typed, not captions or array indices: `TRuneTableKey.Signed(1)` and `TRuneTableKey.Unsigned(1)` are different keys. Retain stable row/column identity through sort, filter and visibility changes. For each logical change advance its owner header facet (`Columns`, `Filters`, `Order`, `Choices`) as appropriate, with nonzero `Source`. The controller obtains the **actual** native body revision, lease and pair; never predict those numbers. `TRuneIntegratedBodyValue.ValidateFor(Header)` checks one finite result. Its rows are the complete bounded filtered result, not a page with a claimed global count. Keep a column's filter when zero rows match; zero visible columns uses a true 0×0 body and retained logical count/catalogue, only when the owner allows it.

### Column visibility and sorting

Build the complete stable owner catalogue (at most 256 columns, 64 visible). Each column supplies caption, effective width, visibility, eligibility, mandatory status and declared capability. The header-corner button opens a compact scrolling checklist; All/None change eligible, visibility-capable, nonmandatory columns only, and presets are owner-defined. Sorting a checklist by caption is local presentation, not source sort. The actual sort action comes from the header and the owner orders the body and publishes its sort metadata; a caption or list position is never its key. No move/drag reorder or implicit stock body selection is implied. D1 selection is a separately declared owner projection. Keep the header/filter chrome available when the bounded body is empty, including actual 0-by-0 when all optional columns are hidden.

### Installation order (application integration fragment)

`Doc`, `Slot`, `Binding`, `Grid`, and `Owner` are the existing application document, toolkit surface, binding, integrated controller and provider. `Header`/`Body` are detached owner snapshots; `Version`, `Next`, `Raw`, and `Existing` use the SDK record types shown below. Use the normal toolkit attach path, not a second native host.

Before binding the surface, load a normal named `table` node (for example `Rows`), install the detached body and enable the passive raw owner-cell lane:

```pascal
Body.ValidateFor(Header);
Doc.PatchTableJson('Rows', RuneTableInstallJson(Body.Data),
  Version.Generation, Version.Revision);
Doc.PatchTableCellJson('Rows', RuneTableCellEnableJson(Version,
  Header.Stamp.Source, Default(TRuneTableCellCapabilities),
  TRuneTableActiveCell.None), Next.Generation, Next.Revision);
// Bind the toolkit surface normally. Wait for its real current frame and
// native interactivity, then POST the work to a later owner UI turn.
if RuneHostCallbackActive or Slot.CallbackActive or
  not Slot.HasDrawnCurrentSurface then Exit;
if not Owner.ReadState(Header) then Exit;
if not Owner.ReadBody(Header.Stamp, Body) then Exit;
Raw := ReadRuneTableCellState(Doc.ReadTableCellJson('Rows'));
if not Raw.Interactive then Exit; // await real current focus; no attach attempted
if not (Raw.Stamp.Version.Matches(Next) and Raw.Stamp.NativeValid and
  (Raw.Stamp.SourceEpoch = Header.Stamp.Source) and
  not Raw.Capabilities.Press and not Raw.Capabilities.DoubleClick and
  not Raw.Capabilities.Enter and not Raw.Capabilities.CopyCell and
  not Raw.Active.Present and not Raw.Busy and
  (Raw.PendingSerial = 0) and (Raw.AcceptedFirst = 0) and
  (Length(Raw.HeaderFilterPresented) = 0)) then Exit; // report mismatch
RawBody := Default(TRuneIntegratedBodyValue);
RawBody.Data := Raw.Data;
RawBody.Presentation := Raw.Presentation;
if not RawBody.SameContent(Body) then Exit; // report mismatched owner data
Existing := TRuneIntegratedBodyStamp.FromCell(Raw.Stamp);
if not Existing.Valid then Exit;
if not Grid.AttachInlineFilters(Doc, 'Rows', Owner, Existing) then
  Exit; // retain objects; inspect LastFailure/CleanupPending, no blind retry
// Choose exactly one alternative at initial registration:
// Grid.Attach(Doc, 'Rows', Owner, Existing) for chooser only.
// Grid.AttachFacetFilters(Doc, 'Rows', Owner, Existing) if the
// profile contains at least one explicit complete flat facet.
// Do not attach a second controller or switch this profile mid-lifetime.
Slot.RequestFrame;
```

`Version`/`Next` are `TRuneTableVersion`, `Raw` is `TRuneTableCellState`, `RawBody` is `TRuneIntegratedBodyValue`, and `Existing` is `TRuneIntegratedBodyStamp`. Awaiting interactivity is not a failed registration; never repeat an attempted install blindly. A mismatch is a preflight error. Do not attach an ordinary cell controller, separate header companion, preview writer or second provider to the same grid. `Grid.ReadNativeReadiness(Presented, Enabled)` observes actual frame/input readiness; adoption alone is not Drawn, and readback cannot mint input.

### Resize a root column and set its width from Delphi (pixel-width development contract)

This opt-in applies to the **root integrated owner grid** using the matching Win64 bridge and Pascal units. It does not make a passive C1 child editable, enable column reordering/auto-fit, or change an ordinary owner-cell binding. Older development contracts do not understand this option. The owner declares `rhcResize` separately for each resizable column; `MinWidth`, `MaxWidth` and `EffectiveWidth` are DIP (device-independent pixels, 96 per logical inch). The initial body width for each visible column must equal the header's effective width. No capability means no grip. A fixed interval has no changed width to admit.

At a real current header's trailing grip, a drag holds a local preview guideline; the owner model is not changed on every mouse move. A valid release admits at most one typed `rhaSetWidth` with the original stable column key and the canonical requested width. The renderer clamps a captured drag to its declared bounds. Capture/focus/attachment loss, stale geometry or pair, or crossing an incompatible operation cancels the proposal; a canceled gesture must not fall through into a sort, chooser or ordinary cell click. Only a genuine current Drawn frame/hit/native input lease can start that gesture. A successful pair adoption is not itself a Drawn or input-readiness proof.

**Declare the width policy.** A continuous DIP column has `PixelPPI = 0` (the default). Set a nonzero owner PPI only when the application actually stores integer pixel widths. The allowed PPI is 48..768 and the finite DIP bounds must be within 28..4096 with at least one canonical lattice value. `PixelPPI` is the **owner's storage scale**, not an automatic monitor or renderer DPI setting. For example, a stored width of 150 pixels at a fixed owner PPI of 144 is 100 DIP:

```pascal
// C: TRuneHeaderColumn for an existing stable source column.
Include(C.Capabilities, rhcResize);
C.MinWidth := 28;
C.MaxWidth := 4096;
C.PixelPPI := 144; // only if this is the owner's actual pixel policy
C.EffectiveWidth := RuneHeaderNormalizeColumnWidth(C, 100);
C.HasAssignedWidth := True;
C.AssignedWidth := C.EffectiveWidth;
C.Validate;
// During MakeBody, set the corresponding visible data column Width to C.EffectiveWidth.
```

For a pixel-backed column the normalizer computes the positive half-up integer `floor(Double(rawDIP) * PixelPPI / 96 + 0.5)`, constrained to the integer values whose **canonical Single** DIP representations (`Single(Double(pixels) * 96 / PixelPPI)`) are within the declared bounds. Do not use Delphi's default `Round` tie rule, scale the resulting DIP a second time, or independently round header/body. For example, 101 DIP at 144 PPI becomes 152 owner pixels, approximately 101.333336 DIP, not 101 DIP. `RuneHeaderColumnWidthPixels(C, CanonicalDIP)` (or `RuneIntegratedColumnWidthPixels`) returns the exact integer only for a valid opted-in canonical width; it is not a lossy conversion for arbitrary input. The detached normalization helper is not authorization, and in continuous mode it preserves the requested valid DIP (it does not enforce every per-column admission rule). For an external input, validate the **raw** DIP against the owner's bounds before normalizing; rounding must not smuggle an out-of-range request through. If the application changes its actual pixel storage policy, publish a fresh authoritative snapshot with the changed policy and canonical widths; never infer a source-policy change from a monitor move.

**One existing provider Apply.** Native drag and `SetColumnWidth` reach the same `TRuneIntegratedGridProvider.Apply` as `rhaSetWidth`. The owner must accept the canonical requested value exactly or reject it without any mutation; do not persist a different rounded value and claim success. `CanApply` remains observational. For a simple in-memory owner with header `FState` and body/profile derived by application functions `MakeBody`/`MakeProfile`, the width branch of its existing Apply can be written as follows (the variables are detached records declared in Apply; the other action branches remain unchanged):

```pascal
// Action: TRuneHeaderAction; BeforeState: TRuneHeaderSnapshot;
// Reply: TRuneHeaderReply; Next: TRuneHeaderSnapshot;
// OldBody, NewBody: TRuneIntegratedBodyValue; K: Integer.
if Action.Kind = rhaSetWidth then begin
  if not FState.SameState(BeforeState) or
     not CanApply(Action, BeforeState) then begin
    Reply.MarkRejected;
    Exit;
  end;
  Next := FState.Clone;
  K := Next.ColumnIndex(Action.Column);
  if (K < 0) or (Next.Stamp.Columns = High(UInt64)) then begin
    Reply.MarkRejected;
    Exit;
  end;
  // Do not round again. If using a pixel store, validate Action.Width
  // and obtain its exact integer via RuneHeaderColumnWidthPixels first.
  OldBody := MakeBody(FState);
  Next.Columns[K].EffectiveWidth := Action.Width;
  Next.Columns[K].HasAssignedWidth := True;
  Next.Columns[K].AssignedWidth := Action.Width;
  Inc(Next.Stamp.Columns);
  NewBody := MakeBody(Next); // same rows/order/other widths; only this width changes
  ValidateRuneIntegratedWidthCommitContent(Action, FState, Next,
    MakeProfile(FState), MakeProfile(Next), OldBody, NewBody);
  // Exactly one authoritative in-memory commit in this example.
  FState := Next;
  Reply.MarkSourceCommitted; // immediate, before fallible follow-up work
  Exit;
end;
```

`MakeProfile` returns the existing detached filter profile (default disabled for the chooser-only path). With an opted-in body-action profile, also retain its exact policy, selection and copy-source witness; a width action is not a selection mutation. An application with a persistent pixel store must prepare and commit its own real width atomically and expose the same canonical DIP in both subsequent owner reads. Advance only `Columns`; `Source`, `Filters`, `Order`, `Choices`, other columns and body data stay exact. A hidden column's new width is retained by the owner; there is no fabricated visible body column. The controller checks the complete fresh header/body/profile before the effect and the exact post-effect content, then publishes/adopts the actual native successor and settles its receipt. It does not let a second writer patch the raw table. Do not predict the native successor or manually publish the pair from Apply.

**Programmatic resize.** Call the same typed controller from an ordinary idle owner UI turn (not in `OnWake`, a native callback, or an active provider call). This is a distinct owner-origin reservation on the *existing* root transaction lane; it does not fabricate a drag, a current hit or even focus. Use a stable key, not the column position or caption:

```pascal
// Grid is the installed TRuneIntegratedGridController; Slot is its toolkit slot.
if not RuneHostCallbackActive and not Slot.CallbackActive and Grid.Active then begin
  if Grid.SetColumnWidth(TRuneTableKey.Unsigned(2), 101) then begin
    // LastResult.Effect = rheCommitted, or rheUnchanged for exact normalized no-op.
    Header := Grid.HeaderSnapshot;
    Body := Grid.BodySnapshot;
    Slot.RequestFrame;
  end else begin
    // Keep the owner/controller alive. Inspect LastResult, LastStatus,
    // LastFailure and CleanupPending; do not immediately retry the setter.
    ReportWidthStatus; // application reporting, no mutation
  end;
end;
```

The Boolean is **true** only for a positively complete committed/published active pair or a positively read back exact normalized no-op (`rheUnchanged`). The latter reserves no receipt and calls no Apply, even if the original raw DIP differs from the stored canonical DIP. `False` may mean a denied/stale/busy request, an unsupported/invalid width, a lost reservation, or a known/unknown effect with publication/cleanup not complete; it is **not** proof that no business change occurred. The function resets `LastResult` to rejected/current only after entering its admitted owner turn; an early busy/callback denial can leave an earlier result, so don't attribute a stale result to a new call. Examine actual current owner/native evidence and outstanding cleanup; reconcile with `RetryCleanup` only (no new Apply or blind setter replay). If the initial reservation's reply is lost, recovery is cleanup-only, not a later execution of the unobserved request. Never treat a missing receipt or a guessed pair as success.

**External authoritative change.** `SetColumnWidth` is the easy path for a request that has *not* changed the owner yet. `RefreshFromOwner` is different: an application-owned setting, storage policy, or other lawful external action has already changed the authoritative detached owner state. After that action, on an idle owner turn, call `Grid.RefreshFromOwner` once. It reads the full fresh header/body/profiles, verifies the same exact source and nondecreasing header facets, performs one paired compare-and-publish and adopts actual readback. No provider Apply and no synthetic input. If all source content and native projection already match, it is a no-op. An unchanged full header stamp with changed header content is invalid; advance the actual appropriate owner facet revision while retaining the same source identity before attempting refresh. Never use Refresh to repair an unresolved Apply by replaying its effect. `False` can retain publication debt: preserve the owner, inspect `CleanupPending`, and use exact cleanup rather than repeating the external setter or the publish. A successful return permits reading the new adopted `HeaderSnapshot`, `BodySnapshot` and `PairStamp`; ask the toolkit for a fresh frame and use `Grid.ReadNativeReadiness(Presented, Enabled)` separately for actual native presentation/interactivity.

For an already committed external owner change, the posted notification is deliberately simple:

```pascal
// The owner change is already committed, not executed in this notification.
if not RuneHostCallbackActive and not Slot.CallbackActive and Grid.Active then begin
  if Grid.RefreshFromOwner then begin
    Header := Grid.HeaderSnapshot;
    Body := Grid.BodySnapshot;
    Slot.RequestFrame;
  end else
    ReportWidthStatus; // inspect state/debt; no second external owner change
end;
```

**Lanes and lifecycle.** Both operations require the current adopted root pair and a clean root mutation lane, with no unresolved ordinary/header/body receipt, facet read/page/terminal, child load, mounted child or child terminal debt. `Grid.Active` is necessary but not sufficient; the controller checks actual idle/native/owner state. Preserve an enabled-idle C1 registry and let `OnWake` post the normal `Pump`/`PumpDetails` rebind for the actual new parent pair. Do not disable/recreate the registry just to change width. If a child is mounted, collapse via normal `CollapseDetail`, observe its terminal/ACK and wait for clean current state; never force-collapse from the width setter. `ReadNativeReadiness` is observational, not a command permit. Follow the close/owner lifetime order below; a false close/cleanup holds the existing controller/provider/surface, not a license to Free or reattach.

**Width-specific acceptance.** On the matched Win64 development candidate (69 exports), the isolated actual Rust list had 956 tests and the 13 selected width/adjacent cases passed. The actual detached Delphi focused width/model/owner suite passed 93 checks. In a separate neutral VCL physical test with synthetic rows and owner PPI 144, a real grip drag changed 150 to 205 pixels with exactly one owner Apply; a programmatic 101-DIP request became 152 pixels with one further Apply; repeating it did not increment Apply; an external owner update followed by `RefreshFromOwner` changed 152 to 176 pixels with no additional Apply. The visible column boundary tracked these commits; ordinary scenario and host close completed normally. These observations qualify the demonstrated width route only. Separate filter typing and chooser checkbox attempts in that launcher were adverse, so this is **not** complete grid GUI, product integration, Linux GUI or a release claim. No assertion about those gestures follows from the width result.

## 2. Declare scalar inline filters

The header column declares `rhcFilter` in `Capabilities`, permitted `Operators`, `ValueKinds`, `EntryMode`, and `DelayMs`. The optional B1 profile is a subset of these owner permissions. Example fragment for a stable text column already declared with `rhoEqual`/`rhoContains`, `rhsText`, and `rheOwnerDelayed` with `DelayMs = 200`:

```pascal
function TLocalOwner.ReadInlineFilterProfile(const State: TRuneHeaderSnapshot;
  out Profile: TRuneIntegratedFilterProfile): Boolean;
var I: Integer;
begin
  Profile := Default(TRuneIntegratedFilterProfile);
  Result := FState.SameState(State);
  if not Result then Exit;
  I := State.ColumnIndex(TRuneTableKey.Unsigned(2));
  if I < 0 then Exit(False);
  Profile.Enabled := True;
  SetLength(Profile.Columns, 1);
  Profile.Columns[0].Column := State.Columns[I].Key;
  Profile.Columns[0].HasPolicy := True;
  Profile.Columns[0].ClearAllowed := True;
  Profile.Columns[0].Policy.Editor := rifeText;
  Profile.Columns[0].Policy.Operators := State.Columns[I].Operators;
  Profile.Columns[0].Policy.ValueKinds := State.Columns[I].ValueKinds;
  Profile.Columns[0].Policy.EntryMode := State.Columns[I].EntryMode;
  Profile.Columns[0].Policy.DelayMs := State.Columns[I].DelayMs;
  Profile.Columns[0].Policy.EmptyPolicy := rifepClear;
  Profile.ValidateFor(State);
end;
```

Use one supported scalar editor (text/owner-raw, signed/unsigned, decimal, date or Boolean), with operator/type permissions matching that editor. `rheExplicit` submits on Enter; `rheOwnerDelayed` uses the owner delay; `rheImmediate` submits an admitted changed value. Empty policy is literal, clear or reject; clearing is independently permissioned. No blur-as-commit. During actual composition, an unfinished IME segment is not an owner action. Explicit null, multiline/control-containing committed values and opaque criteria are not editable by the B1 scalar field; clear only if the owner permits. The opaque summary is display text, never parse it into a criterion or executable query.

The inline field displays the admitted operator with a compact symbol and full accessible label/help; changing the operator is a local draft action. A column with no declared policy is not a hidden editable input. The owner handles `rhaApplyFilter` / `rhaClearFilter` in its **existing** `Apply`. Use `ValidateRuneIntegratedFilterAction` in the current-state preflight; use `ValidateRuneIntegratedFilterCommitContent` or `ValidateRuneIntegratedFilterUnchangedContent` before publishing the prepared owner result. Other chooser actions use the existing typed action path. If the exact requested Apply criterion is already active and complete owner/body content unchanged, `Reply.MarkUnchanged` (the native body publication can still advance its version); an already-clear/invalid Clear is not this unchanged path. For a permitted change, prepare the new filtered rows/header, advance `Filters` strictly while keeping `Columns` and `Order` unchanged (`Choices` may advance if owner choices changed); update the actual logical result count, validate the pair and commit the owner state once. Immediately call `Reply.MarkSourceCommitted` after the sole change, before fallible follow-up work. If rejected without effect, `Reply.MarkRejected`. No delayed application-side second timer or second SDK action for the same offer.

## 3. Opt in to a civil-date picker

Use the same owner provider and inline profile on a stable date column. Its header declares a filter capability, date comparison operators and rhsDate. The following fragment fills one entry of the profile (not a second profile or calendar owner). C is a TRuneHeaderColumn, P a TRuneIntegratedFilterColumnProfile, and TodayISO is the application's authoritative civil date; it is not inferred by Rune.

```pascal
// In the owner header snapshot, before building the body/profile:
Include(C.Capabilities, rhcFilter);
C.Operators := [rhoEqual, rhoGreaterEqual];
C.ValueKinds := [rhsDate];
C.EntryMode := rheExplicit;
C.DelayMs := 0;

// In ReadInlineFilterProfile, for that same current column:
P := Default(TRuneIntegratedFilterColumnProfile);
P.Column := C.Key;
P.HasPolicy := True;
P.ClearAllowed := True;
P.Policy.Editor := rifeDate;
P.Policy.Operators := C.Operators;
P.Policy.ValueKinds := C.ValueKinds;
P.Policy.EntryMode := C.EntryMode;
P.Policy.DelayMs := C.DelayMs;
P.Policy.EmptyPolicy := rifepReject;
P.DatePicker.Present := True;
P.DatePicker.LocaleTag := 'en-US';
P.DatePicker.MinISO := '2026-01-01';
P.DatePicker.MaxISO := '2026-12-31';
P.DatePicker.ShowToday := True;
P.DatePicker.TodayISO := TodayISO;
P.ValidateFor(C);
```

Put P in Profile.Columns and call Profile.ValidateFor(State) on the full profile before returning it. Without DatePicker.Present the previous typed date field remains. A calendar day selection is an explicit single typed date Apply through the existing owner, not an alternate writer or delayed scalar timer. Calendar navigation and operator selection are local. The optional locale and Gregorian min/max/Today values belong to the owner; out-of-bounds dates and Today are not selectable. An old committed out-of-bounds date remains exact readback; do not silently clamp/reapply it. Opaque, null and blank committed predicates are clear-only when permitted. This profile is a civil date, not a timestamp, date range or relative period query.

## 4. Opt in to a complete flat facet

A facet is the owner-authorized complete bounded domain, not distinct captions in visible rows. Use `AttachFacetFilters` at registration; the older `AttachInlineFilters` rejects facet metadata. Both filter and read-choice permissions are required, with no immediate choice mutation. For a status column, use the same C/P types above and an owner-issued stable grouping identity, positive revision and 64-lowercase-hex fingerprint:

```pascal
Include(C.Capabilities, rhcFilter);
Include(C.Capabilities, rhcReadChoices);
C.ChoiceImmediate := False;
C.Operators := [rhoFacetSet];
C.ValueKinds := [rhsNull, rhsText];
C.EntryMode := rheExplicit;
C.DelayMs := 0;

P := Default(TRuneIntegratedFilterColumnProfile);
P.Column := C.Key;
P.HasPolicy := True;
P.ClearAllowed := True;
P.Policy.Editor := rifeFacet;
P.Policy.Operators := C.Operators;
P.Policy.ValueKinds := C.ValueKinds;
P.Policy.EntryMode := C.EntryMode;
P.Policy.EmptyPolicy := rifepReject;
P.DistinctValues.Present := True;
P.DistinctValues.GroupingId := TRuneTableKey.Text('status-domain');
P.DistinctValues.CatalogRevision := CatalogueRevision;       // UInt64 > 0
P.DistinctValues.CatalogFingerprint := CatalogueFingerprint; // owner-issued
P.DistinctValues.AllowInclude := True;
P.DistinctValues.AllowExclude := True;
P.DistinctValues.AllowMatchNone := True;
P.DistinctValues.MaxRules := 512;
P.ValidateFor(C);
```

Put this entry alongside scalar/date profiles for their own columns and validate the assembled complete profile. Facet editor and DistinctValues metadata are a symmetric opt-in, and cannot be combined with DatePicker metadata for the same column. First-slice values are one supported scalar kind with optional explicit Null (text, Boolean, signed/unsigned, decimal, or civil date); no opaque token/raw or Binary64 facet. GroupingId is stable across catalogue revisions. Advance the revision and fingerprint when the exact catalogue changes, and advance the header Choices stamp independently of Filters. Do not reuse a revision with different content/fingerprint. A grouping/policy change is also a Columns change. The fingerprint binds the owner's catalogue identity, not a proof of a complete database query.

### The posted read-only provider

Implement the SDK's one read-only method. Here TryReadCompleteStatusDomain is application code: it returns True and detached TRuneIntegratedFacetNodes only when the *whole* authorized domain is available; otherwise False. It is not a Rune method or a sample of displayed rows. FState is the current owner snapshot.

```pascal
function TLocalOwner.ReadFilterFacet(const Token: TRuneIntegratedFacetToken;
  const Parent: TRuneHeaderSnapshot; const Body: TRuneIntegratedBodyValue;
  out Page: TRuneIntegratedFacetPage): Boolean;
var Profile: TRuneIntegratedFilterProfile;
    Actual: TRuneIntegratedBodyValue;
    P: TRuneIntegratedFilterColumnProfile;
begin
  Page := Default(TRuneIntegratedFacetPage);
  Result := False;
  if not Token.Valid or not Token.Pair.Header.Matches(Parent.Stamp) or
    not FState.SameState(Parent) then Exit;
  if not ReadBody(Parent.Stamp, Actual) or not Actual.SameContent(Body) then Exit;
  if not ReadInlineFilterProfile(Parent, Profile) then Exit;
  P := Profile.ForColumn(Token.Column);
  if not P.DistinctValues.Present then Exit;
  if not P.DistinctValues.GroupingId.Matches(Token.GroupingId) or
    (P.DistinctValues.CatalogRevision <> Token.CatalogRevision) or
    (P.DistinctValues.CatalogFingerprint <> Token.CatalogFingerprint) then Exit;
  if not TryReadCompleteStatusDomain(Token.Column, Page.Nodes) then Exit;
  Page.Complete := True; // owner has established the full domain
  Page.Total := Length(Page.Nodes);
  Page.CatalogFingerprint := Token.CatalogFingerprint;
  Page.ValidateFor(Token, Parent, Profile);
  Result := True;
end;
```

If the entire domain cannot be obtained within the bounds, return False; never claim completeness for a prefix. Each node has a unique stable Key, typed Value, nonempty Caption, Enabled flag and optional HasRowCount/RowCount. Example value construction: TRuneHeaderScalar.Null and TRuneHeaderScalar.Text('') are distinct values, with distinct stable keys even when the display is similar. Count zero is an explicit count, different from HasRowCount=False. Counts are the owner's defined counts for this catalogue (document the meaning); do not infer them from filtered visible rows. The complete page has at most 512 distinct typed selectors, each unique, and at most 512 rules (or smaller MaxRules); each page/draft is also bounded to 262144 UTF-16 units and 4 MiB encoded JSON, the combined page/witness/action reservation to 1 Mi UTF-16 units and 8 MiB JSON, as well as the independent full pair bound.

The controller calls this method at most once for a genuine delivered token, outside the native callback. No message pump, Apply, rebind, destruction or second provider read. The borrowed lifetime survives native cancellation until natural return. Exact resolve/adopt/terminal ACK publishes a scrollable local list; never manufacture the event or page authority.

### Apply a canonical selection once

Click the column-header funnel or the facet filter-row cell to open the same owner catalogue. The list displays typed values with optional counts. Checkboxes change a **local draft** only, and disabled nodes cannot be toggled. Apply sends one canonical typed rhaApplyFilter / rhoFacetSet, with empty ordinary Values and the typed Criterion.Facet selection.

- Absent filter: all values match; unchecking creates Exclude with false rules. After explicit MatchNone, checking creates Include with true rules. Include/Exclude preserve their mode while editing. A mode flip cannot invert unseen or disabled membership.
- Include: only typed values in the rules match; Exclude: every other value matches. Rules have unique canonical typed values in the SDK's order (RuneHeaderFacetScalarCompare), with uniform sign.
- The explicit None operation applies MatchNone with no rules and an actual zero-row result; it is not a draft waiting for a second Apply. Clear removes the column criterion via rhaClearFilter and restores unrestricted matching for that column, keeping other criteria.
- Global actions are admitted only if owner permissions AND disabled membership permit them. A disabled currently selected value may therefore make None unavailable. Cancel, scroll, keyboard navigation, local toggles and Escape do not execute Apply. The bounded visible list is virtualized locally; no arbitrary grouping, remote paging or text search is promised.

In CanApply validate the current owner state and ValidateRuneIntegratedFilterAction. Verify the exact domain membership, disabled rules, source/key permissions and the owner predicate again; do not parse captions. In the existing Apply, evaluate the typed durable selection, never the renderer's checklist or witness. This simple finite application helper assumes the SDK/current-owner predicate was already validated.

```pascal
function MatchesFacet(const Sel: TRuneHeaderFacetSelection;
  const V: TRuneHeaderScalar): Boolean;
var R: TRuneHeaderFacetRule;
begin
  case Sel.Mode of
    rhfmInclude: Result := False;
    rhfmExclude: Result := True;
    rhfmMatchNone: Exit(False);
  else raise Exception.Create('Unexpected facet mode');
  end;
  for R in Sel.Rules do
    if R.Value.Matches(V) then Exit(R.Include);
end;
```

Use this only for a present, exact validated criterion. Absence matches all for that column. Combine other source criteria according to application semantics; the renderer never evaluates source data. Preserve unsupported historic predicates as opaque/clear-only instead of rewriting them. Prepare the true complete filtered body, keep schema when zero rows match, advance Filters and any changed owner choices according to the actual transition, validate the prospective pair and mark the sole owner effect immediately. As for scalar Apply, a known commit is never repeated to repair a lost publication reply.

### Opt in to a complete finite grouped civil-date domain

civil_date_ymd_finite is a distinct matched semantic contract capability, not a reinterpretation of civil_date_ymd or paged_flat. Rebuild the bridge and Pascal units/examples from the same contract. The C export roster and schema format remain unchanged, but an older semantic digest is not interchangeable. Do not fall back to the old loader or grouping.

An owner must establish the complete selectable typed date-only domain under its protected baseline, independent of the current target filter, displayed page, row counts or search. Null is a separate typed leaf. If completeness, membership or eligibility cannot be established, do not advertise finite mode. A finite profile adds exactly one required field to the existing nine-field paged policy. For example (fingerprint here is illustrative, not an owner proof):

    {"grouping":"civil_date_ymd_finite","grouping_id":"s:ZGF0ZS1maW5pdGU","catalog_revision":1,"catalog_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","allow_include":true,"allow_exclude":false,"allow_match_none":true,"max_rules":256,"value_kinds":["null","date"],"finite_universe":[{"kind":"value","value":{"kind":"null"}},{"kind":"day","year":2024,"month":2,"day":28},{"kind":"day","year":2024,"month":2,"day":29},{"kind":"day","year":2024,"month":3,"day":1}]}

In Delphi set Grouping := rhpgCivilDateYmdFinite, HasFiniteUniverse := True, and fill FiniteUniverse with canonical typed leaf selectors (Null first if permitted, then unique ascending Gregorian days). The bound is at most 256 and no greater than MaxRules; the full wire, retained copies, page and replay budgets still apply and may reject a smaller domain. A present empty array is explicitly known empty, with no positive Apply; Clear is still available for an existing exact criterion. Old groupings omit the field, even when empty. Date/time timestamps and text aliases are not civil-date selector keys.

Provide exact stable selector/key identities. Root children are Null and distinct years, year children are months, and month children are days. An unsearched query page must be the exact ordered slice of all derived immediate children and give an explicit total. A searched query may return an ordered subset of those children; semantic search results remain the owner's responsibility. Search and offscreen continuation do not redefine a branch. An enabled branch with WholeSubtree=True authorizes changing all *enumerated current* descendants, not a wildcard for future dates. The UI reads a tri-state from the finite universe, not from the visible page; expand-only branches cannot authorize that change. Exact positive page acknowledgement is mandatory before any finite mutation witness, including Clear. A successfully acknowledged empty page allows Clear of an existing historical criterion; a rejected or cancelled page acknowledgement does not.

Durable selections use Include of one or more exact typed leaf keys (all Include flags true), or an explicitly permitted MatchNone with no rules. A branch does not become a durable ancestor rule. Starting from absence means all current leaves are selected in the local draft, but no criterion has yet been applied. The separate **All current** action (all_current, rifiAllCurrent) commits the entire nonempty current universe with an exact current paged witness and no invented leaf gestures. It differs from Clear, which removes the target predicate; new unselected sibling dates do not enter a previously committed finite Include. The old wildcard civil grouping retains its existing ancestor semantics. MatchNone is an explicit zero-result predicate, not an empty Include or Clear. The controller verifies the complete exact replay and current acknowledgement before one owner action; this does not authorize an additional writer.

An old exact finite selection remains readable if a selected leaf disappears, the current rule limit decreases, or MatchNone permission is withdrawn. It is then clear-only, without silent trimming or mode conversion. Advance the same grouping's catalogue revision for changes and use a different owner fingerprint when the universe differs. The fingerprint attests the full owner domain and permissions, not a visible page. Detach mutable arrays on owner read, projected snapshots, receipt proof and retained chain; do not mutate current policy by alias. A missing historical leaf is not removed merely to render the current branch state. The integrated decoder bounds the named complete universe before visiting an additional leaf and counts actual parsed storage, typed copies, prior/current profiles and the retained receipt budget; ordinary parser callers are unchanged. Keep the scalar date picker and facet mutually exclusive on one column. The existing GridDemo adds a hidden-by-default synthetic Grouped date column to demonstrate provider behavior separately from the scalar Start date and flat Category. Detached checks do not prove mounted control interaction or an application-specific owner.

## 5. Add one C1 child grid

After the root pair is adopted, call `Grid.EnableDetails` to explicitly register the relation catalogue for that same owner. Catalogue membership is per **displayed occurrence key** and relation slot, not a source row number. Each nonzero relation revision belongs to the owner and changes when that relation's authoritative contents/meaning change. Different master occurrences may have identical child keys without sharing an instance.

Example of a complete detached catalogue (the application supplies `FRelationRevision`, a nonzero owner revision; the sample declares one `related` relation per currently displayed row):

```pascal
function TLocalOwner.ReadDetailRelations(const Parent: TRuneHeaderSnapshot;
  out Relations: TRuneIntegratedDetailRelations): Boolean;
var I: Integer; Body: TRuneIntegratedBodyValue;
begin
  Relations := nil;
  Result := FState.SameState(Parent) and ReadBody(Parent.Stamp, Body);
  if not Result then Exit;
  SetLength(Relations, Length(Body.Data.Rows));
  for I := 0 to High(Relations) do begin
    Relations[I].Occurrence := Body.Data.Rows[I].Key.Wire;
    Relations[I].Slot := 'related';
    Relations[I].Revision := FRelationRevision;
  end;
  ValidateRuneIntegratedDetailRelations(Relations, Body);
end;
```

`ReadDetail(const Token: TRuneIntegratedDetailLoadToken; const Parent: TRuneHeaderSnapshot; out ChildHeader: TRuneHeaderSnapshot; out ChildBody: TRuneIntegratedBodyValue): Boolean` runs only on a later owner turn for an exact current delivered token, at most once. Resolve by `Token.Instance.MasterOccurrence`, `.Relation` and `Token.RelationRevision` in the retained authoritative parent; return a fresh detached finite child snapshot, not a reused row index or parent body. Use `ValidateRuneIntegratedDetailBody(ChildHeader, ChildBody)` before returning success. The child uses its own typed keys/columns, width and committed sort/display state. Columns are passive (`Eligible=False`, `Capabilities=[]`), no presets or B1 editor, and `AllowMultiSort` describes existing committed multiple sort terms only. Body selection is `TRuneTableSelection.Clear`, columns noneditable, and the child has no input capabilities. It can have zero rows; loading is not a fabricated row. The renderer owns only one bounded expanded child and its scroll, not application mutations.

The controller rechecks the complete parent around the read, adopts the exact child publication and retires it on collapse. It rebinds idle catalogue after a root change. Late results cannot attach to a different occurrence/parent. No child `Apply`, write or read replay. Use `Grid.DetailMounted` before `DetailChildHeader` or `DetailChildBody`.

### Separate C2 passive and selection-only family modes

After the root is actually adopted and current on the posted owner UI turn, choose exactly one detail mode. C1 is unchanged. For C2 use `EnableDetailTree` (V1 passive) or `EnableDetailTreeV2` (V2 selection-only opt-in), never both, and only without C1, flat/paged registration or competing root custody. The canonical V2 contract specifies a maximum depth of two and at most four mounted branches; root-to-branch occurrence paths use stable typed row/relation keys. The whole bounded detached child payload and root/parent identities must match the exact actual token. A callback captures the delivered token, never queries a source or manufactures a load. Post the ordinary `PumpDetailTree`/controller `Pump` to the creating owner thread. Only the actual native readback, exact Adopt and Mounted ACK establish the stable mounted state. V1 child has no owner mutation.

V2 uses the separate `detail_tree_v2` envelope and separate versioned native load event; applications should use the typed controller/provider, not raw JSON or an unversioned callback fallback. The complete `TRuneDetailTreeV2Snapshot` contains read-only Header/Body/Relations and a typed leaf View plus `TRuneDetailTreeV2Witness`. The witness is actual independent nonzero provider instance/lifetime/revision, not a native pair or a guessed increment. Observe the actual same authority before Resolve/Adopt/Mounted ACK, and before subsequent new leaf actions. A passive leaf cannot offer selection. Interactive row/cell Select or explicitly allowed ClearSelection is the only supported leaf action; no child filter, sort, resize, copy, stock edit or arbitrary child command.

For an admitted exact V2 receipt, authorize without mutation, acquire one real synchronous owner-local borrow (non-reused positive ID across that root, including registry reopen), and call the existing typed selection setter at most once. Report its actual effect before the fallible complete postread. A committed selection has the same source instance/lifetime and exactly next provider revision; preflight overflow is denied. The reported complete postread belongs to the same borrow. Natural EndBorrow precedes native Returned; do not reread the source or execute the setter in publication/ACK cleanup. Definite rejection/no-call is distinct from uncertainty, which holds custody. Positive Adopt uses actual private pair/readback and independent current source witness. A matching definite terminal ACK and fresh measured native Drawn are required before new action authority. Old/staged/covered pixels and duplicate earlier ACKs cannot mint or free newer authority.

Use `DetailTreeTracking`, `DetailTreeMountedCount` and `DetailTreeCleanupPending` only as observations. The portable controller does not publish a root successor or expose a public active family-rebind writer: allow exact deepest-first collapse, then exact terminal ACK, disable the family, and enable again on a separately authoritative adopted root if desired. `DisableDetailTree` / `Close` returning False retains endpoints and unresolved exact debt; neither force release, source replay nor freeing the provider is a recovery method. Existing C1/D1/filter/width routes recover their ordinary policy only after the C2 registry and debt are actually retired.

This is a development contract and implementation description, not a claim that the current combined DLL, physical master-detail test or product has already passed.

## 6. Post, pump, and close in the correct order

Assign `Grid.OnWake` before attaching. In the callback do **only** a coalesced post to the owner UI loop (for VCL, a private `PostMessage`; for LCL, an equivalent queued owner callback). Do not call `Pump`, run provider code, or pump messages in that callback. On the posted turn, check *actual* `RuneHostCallbackActive` and the toolkit slot's `CallbackActive`. Do not use the document-wide `Doc.CallbackActive` to suppress the posted pump: a retained owner receipt is exactly what the pump must process.

```pascal
// Later owner UI turn, not the native callback:
Drain := Grid.Pump(Outcome); // TRuneIntegratedGridDrain / TRuneHeaderResult
case Drain of
  rigDelivered, rigRejected: UpdateFromOwner(Outcome); // application code
  rigDetailChanged: UpdateDetailReadback;               // application code
  rigFacetChanged: UpdateFacetReadback;                 // read-only result
  rigCleanupPending: HoldForExactCleanup;               // application code
end;
Slot.RequestFrame;
```

`Pump` handles one root receipt or, when no root receipt exists, advances facet/detail work. For `rigIdle`, `rigDetailChanged` or `rigFacetChanged`, do not classify `Outcome.Effect` as a root source result. A facet read terminal may use the indeterminate sentinel because it is not a business action; only true root indeterminate/cleanup is a held business effect. `PumpFacets` may also advance the exact outstanding read from a posted owner turn, returning `rifdWaiting`, `rifdTerminal` or `rifdCleanupPending`; it is not a second provider call. Do not run competing root or detail mutations over outstanding facet debt; controller gives priority to exact cleanup. While `Grid.DetailTracking` is true, also call `PumpDetails` on ordinary idle/posted owner turns (including a mounted child): a native collapse may not emit a second load callback. `riddWaiting` is not permission to read again; `riddTerminal` is exact settled detail work; `riddCleanupPending` retains cleanup. This periodic pump reads state, not the application data repeatedly. Never infer owner success from view geometry or an empty readback.

Close from an ordinary owner turn. When the root is idle, explicitly `CollapseDetail` if requested and `DisableDetails` if leaving the detail profile. With a retained root receipt, `DisableDetails` returns false rather than interrupting that receipt; do not require it to succeed first. Use the ordered `Grid.Close`: it settles exact outstanding facet read/root receipt debt, closes/disables facet and detail transports, then retires the root. Only after `Grid.Close` succeeds may you call `Binding.Close`, close the surface/document and free provider/controller. If the requested close or disable returns false, veto that operation and retain the objects; inspect `LastFailure`, `LastStatus`, `CleanupPending` and retry **only exact cleanup** via `RetryCleanup`/the applicable close or disable path. The controller acknowledges exact native terminal identities, including positively observed cancel/reject/discard/collapse, and never interprets an absent token as proof. A wrong-order toolkit close is blocked deliberately. No forced release or repeated business Apply.

## 7. What the controller guarantees (and what it does not)

One exact `table_header_offer` root receipt is claimed/begun, one possible owner effect is marked, the header/body pair is atomically published and adopted, then the exact terminal result is acknowledged. The separate `table_detail_load` (child) and `table_filter_choices_load` (facet) tokens are read-only work, not a root header serial. These transports are reserved genuine native events; do not inject them through the test-event API or use raw JSON to mint authority. For advanced diagnostics, the same length-delimited `rune_bridge_owner_table_header_v1` exchange supports nested detail and facet operations with separate small state and exact child/page read; prefer the typed Pascal provider/controller, not handwritten transport calls.

Root install/refresh publication phases are `pending_adoption`, `adopted`, `retired`. Transaction `cleanup_pending` remains a distinct reachable state. A lost reply calls for exact native publication/terminal readback, not reinstall or re-Apply; no missing-target inference. Indeterminate source effect still requires authoritative correlated recovery; the development SDK does not provide general public recovery for that condition. Therefore do not enable this profile as a released production replacement by default.

## Validation

Use the generic SDK acceptance fixtures RuneIntegratedHeaderB1DispatchTests, RuneIntegratedDetailTests, RuneNativeImeFenceTests, RuneIntegratedDatePickerPresentationTests, RuneIntegratedFlatFacetFoundationTests, RuneIntegratedFlatFacetWireTests and RuneIntegratedFlatFacetOwnerGateTests (Pascal DPR under tests/acceptance/controller), and corresponding Rust owner-header/native/render tests with the matching generated manifest. The earlier B2b development candidate passed 127 selected Rust cases; 140 Delphi detached checks (71 foundation, 46 wire, 23 owner gate, with independently admitted functional evidence distinguished from earlier strict adverse wrappers); a fresh reusable four-scenario host passed 168 detached model checks and its four-item listing. These results do not qualify physical GUI, Linux GUI or product deployment. Run the generated contract check before any development build. Neutral cases should include typed keys, filter commit/reject/zero/clear, owner-only delayed dispatch, one child per occurrence, same child key in another occurrence, stale child results, independent root/child scroll, and wrong-order close. For the facet, verify complete/unique typed values, disabled members, local draft-only toggling, real Include/Exclude and MatchNone/Clear owner changes, and ACK/cancel/lost-reply handling. Verify date bounds, actual calendar day selection, and zero-row recovery. Tests of typed records and CPU raster do not constitute physical mouse/keyboard/IME or application acceptance. Verify real visible focus/hit/Drawn independently in the intended toolkit/OS. A background AP read may be unavailable with an unfocused strict owner; do not fake focus or activate the user's desktop solely to pass a read-only check.

For one reproducible Win64 detached run from the source checkout, use the explicit RAD Studio installation and a fresh output directory:

```powershell
python -B tests/acceptance/controller/run_integrated_pure.py --check
python -B tests/acceptance/controller/run_integrated_pure.py --rad <RAD-Studio-root> --output <new-local-output-directory>
```

The earlier runner targeted fourteen fixed synthetic programs (including the prior eight, the paged owner/provider/mutation proofs, D1 owner proof, column width and external owner refresh): 630 exact Check labels and terminal summaries, with no bridge DLL argument or GUI. This is the earlier prospective gate for that matched source; a source plan is not evidence of an actual pass. The width-specific 93-check and physical neutral evidence above is separate. It retains the first adverse compiler/runtime result. That historical gate is not the complete combined source roster. The current acceptance must additionally cover custodial paging, C2 V1/V2 exact witness/borrow/terminal custody, stale peer and nested close cases, generated contract check and a real production cdylib build without test-only features. Independently qualify native rendering and toolkit interaction before deployment.
