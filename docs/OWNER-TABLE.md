# Source-owned table

A source-owned table displays a bounded snapshot produced by Pascal. Rune
presents the rows and sends selection, sort, column-width and single-cell edit
proposals. It does not sort the owner rows, observe a dataset, move a cursor,
execute SQL, enter edit mode, post, cancel or change source values. The owner
validates the proposed operation and explicitly publishes a replacement.

This is a finite snapshot API, not a virtual or paginated provider. Existing
legacy `kind:table` snapshots still work as before. An explicit owner install
switches the named live table to the new protocol once; a designer JSON flag
cannot enable this mode. Loading another tree requires a new attachment and
install.

For a distinct read-only, cell-addressed interaction mode on a trusted Win64 VCL binding, see [owner-controlled cell tables](OWNER-CELL.md). The ordinary owner-table API below retains its existing row, sort and edit proposal semantics.

For separate, owner-authoritative column settings and an optional collapsed toolbar alongside a finite body, see the [source-owned column companion](OWNER-HEADER.md). It does not change the existing table body proposal protocol.

## Minimal Delphi / Free Pascal example

[Run the catalog sample](../examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dpr).
It has two records with the same label and different stable keys. Select a row,
sort either column, resize columns and edit the first column using the table's
normal edit gesture. An empty title is rejected. The example keeps its
authoritative data in an ordinary Pascal record; it has no database dependency.
See the [example build instructions](../examples/pascal/RuneOwnerTableExample/README.md).
The `--selftest` mode exercises the actual installed native model and a
synthetic typed receipt without a desktop or database.

```pascal
Doc.LoadTree(
  '{"kind":"form","name":"Root","children":[' +
  '{"kind":"table","name":"Catalog","w":600,"h":350,' +
  '"data_nav":{"empty_view":true}}]}');
Table := TRuneTableController.Create(Self);
Table.Attach(Doc, 'Catalog', Self, HandleProposal);
Doc.OnControlEvent := HandleEvent;
Table.Install(InitialSnapshot);
```

The types are in `RuneTableModel` and `RuneTableController`. An attachment
borrows the document and a typed component-owned handler, not a dataset. It
does not replace any other event handler. Call the following from the
document's existing callback:

```pascal
procedure TEditor.HandleEvent(Sender: TObject; const Event: TRuneHostEvent);
begin
  if Table.HandleEvent(Event) = rpdUnclaimed then
    HandleOtherEvent(Event);
end;
```

A matching rejected event is consumed, not forwarded to an older handler.
For a typed deferred operation (such as one involving a native dialog), capture
the receipt in the callback, queue it once on the owning UI thread and invoke
`DispatchReceipt` outside native dispatch. Capture is inert; a handled capture
does **not** mean the business operation succeeded.

```pascal
case Table.CaptureEvent(Event, Receipt) of
  rpdUnclaimed: HandleOtherEvent(Event);
  rpdHandled: QueueReceipt(Receipt); // application's owner-thread FIFO
  rpdRejected: ; // consumed; never fall through
end;
// Later, outside the immediate callback, for each dequeued receipt:
Table.DispatchReceipt(Receipt);
```

### Native shell visibility and modality

Rune's eligibility interval covers its own tree, not every external VCL,
LCL or FMX parent or modal window. For embedded use, maintain the explicit
`Table.InputAllowed` gate from the actual native host. Set it false **before**
opening a modal dialog, hiding/disabling/deactivating the native owner, or
tearing down its surface; clear the application's pending receipt queue.
Setting false retires every earlier capture and blocks both capture and
dispatch, but permits owner-driven snapshots. Re-enable only after the
native owner is genuinely eligible again. Even when the native table
version does not change, those retired receipts remain rejected.
`InvalidateReceipts` also retires queued local work explicitly without
disabling future input, for example when the application changes its own
command context.

A VCL owner can check the real top-level and embedded child HWNDs immediately
before capturing a proposal and immediately before consuming a deferred
receipt (with `Winapi.Windows` in uses). On a native hide/deactivate/disable
notification or before a nested modal loop, set `Table.InputAllowed := False`
and clear the queue rather than deferring old user work until show/activation.

```pascal
Allowed := Form.HandleAllocated and RuneSlot.HandleAllocated and
  IsWindowVisible(Form.Handle) and IsWindowEnabled(Form.Handle) and
  not IsIconic(Form.Handle) and
  IsWindowVisible(RuneSlot.Handle) and IsWindowEnabled(RuneSlot.Handle);
// Also check application's active/modal/attachment policy.
Table.InputAllowed := Allowed;
if not Allowed then
  Pending.Clear;
```

An FMX or LCL owner uses the equivalent real toolkit visibility, enablement,
activation and modality checks. This gate does not claim automatic external
window observation or cancel a source operation already executing. Keep it
on the same UI thread and revalidate business permissions inside the owner
callback.

A receipt is tied to an attachment, captured version and input eligibility
interval. Dispatch checks that the same table is still attached, the version
and scope are current, the control is interactive, the row/column keys remain
valid and editable, and the previous cell text matches. Reconfiguring the
controller, hiding/re-showing its containing controls or changing the snapshot
can invalidate queued work. A copied receipt is single-use: consume captures in
FIFO order, never retry an old receipt. Separate genuine gestures may share
one version. A successful replacement always advances the revision, even for
identical visible text, because invisible source state may have changed.

## Stable keys and finite snapshots

Use `TRuneTableKey.Signed(Int64)`, `Unsigned(UInt64)`, or `Text(UnicodeString)`.
These are distinct, canonical namespaces, preserving integer values through
the full signed and unsigned 64-bit ranges without floating-point conversion.
Text uses unpadded base64url encoding of valid UTF-8; up to 190 source UTF-8
bytes fit the 256-byte wire identity. Empty text is a real key, distinct
from the invalid default key. `FromWire` preserves opaque identifiers from
another SDK client, with no locale folding or normalization. `TrySigned`,
`TryUnsigned` and `TryText` decode only canonical values in their namespaces.

Columns have an exact unique key, plain Unicode display caption, finite width
from 28 to 4096 DIP and an editability flag. Rows have exact unique keys and
one plain display string per column. Cell text is not an interpreted database
value; explicitly convert and validate in the owner. Null and empty are not
distinct cell types in this version. No multi-cell/paste transaction or
per-cell editability is promised.

A snapshot contains at most 64 columns and 4096 rows, with a 4096-byte UTF-8
limit per label or cell. Encoded snapshot bytes are independently bounded to
16 MiB minus 1024 bytes; complete requests are at most 16 MiB. Keys cannot be
blank or contain raw control characters. Invalid Unicode, malformed JSON,
duplicate keys, inconsistent row lengths, nonfinite widths, unknown selection
or sort keys and excess bytes are rejected rather than partially installed.
Zero rows may retain the column definitions; a snapshot with no columns
must also have no rows. Use a bounded explicit subset for larger data
sources; this controller does not fetch missing pages.

## Large sources: explicit owner pages and independent column settings

This is an application pattern with the existing APIs, not a new bridge
operation or a virtual scrollbar. An owner can display a genuinely bounded
page (for example, at most **512** records per page) in a finite table, with
ordinary Previous/Next or page controls outside its scrolling body. The
application supplies the detached slice, total ordered record count and page
position. Rune renders and navigates the loaded records only. Here 512 is a
conservative application page policy, not a change to the SDK's 4096-row,
64-column or encoded-byte limits. Smaller pages may be needed to fit the
complete text/artwork budget; do not truncate a row, column catalog or
authoritative criterion just to fit. Decline an unrepresentable page or ask
the owner for a different explicit view.

Retain the following owner state separately from the finite view:

- A genuine current source/query incarnation, exact data and order revision,
  layout/schema revision, and permission incarnation. The source/query
  identity is not the displayed table Version.
- Total ordered record count (UInt64), zero-based offset, exact requested
  count and the stable row IDs in owner-provided order. Check offset <= total
  before subtraction; the last page is the actual remainder. Never use a
  visual row index, caption, native pointer or an offset as the record key.
- Global selected row/cell identity in the owner, even when it is outside
  the loaded page. The finite view's selected row/active cell may be empty
  while this stable owner selection is retained. Explicitly clear according
  to the application's policy if the owner reports that the selected key
  was removed or is no longer permitted; do not infer removal from page
  absence.
- Exact current table Version and, for owner-cell mode, DataEpoch and
  SourceEpoch from ReadState. The body lease also carries the current
  owner page/request identity; a new permission incarnation or a stale
  query/order/layout/body version cannot authorize the old request.

Use [the source-owned column companion](OWNER-HEADER.md) in a dedicated
independent header document. Its TRuneHeaderSnapshot describes the complete
owner-authorized catalog (including hidden columns), committed visible order,
full priority sort vector and filter criteria. SourceTotal is the actual
ordered/filtered source count, not Length of the current body rows. A page-only
navigation may change the body Version/DataEpoch and page identity without
changing the same committed header snapshot. The body has at most 64 visible
columns in their owner order. A single table sort indicator is only metadata
for a supported visible source sort; do not substitute it for the complete
multi-column/hidden-column sort vector retained by the header. No body
columns means no body rows, even if SourceTotal is positive; keep the capable
header catalog independently available to restore visible columns. With
visible columns and total zero, the body is a truthful empty page.

### Owner publication and navigation

1. Capture an explicit owner Previous/Next page command from the supported
   local control route and queue it on the owner UI thread. The capture
   copies the exact current owner/query/page/permission lease; it is not a
   fabricated cell proposal, click or native Drawn event. Revalidate the
   exact lease outside the callback and spend this page request once. Stale,
   duplicate or canceled requests never fetch/publish a different page.
2. Disarm the affected body (InputAllowed := False, InvalidateReceipts) and
   settle exact existing source work before replacing it. The owner reads
   a detached exact bounded slice against its actual current order. Verify
   row/cell keys, membership, page count including a partial final page,
   full visible column order and the permitted byte budget. No implicit
   cursor selection, source mutation or native event replay.
3. Publish the complete candidate at the current version using
   TRuneTableController.ReplaceAt or, for a Win64 read-only owner-cell body,
   TRuneTableCellController.ReplaceAt / ReplacePresentedAt with a verified
   SourceEpoch and exact nullable TRuneTableActiveCell. The body snapshot
   includes only loaded stable keys. For a row view choose
   TRuneTableSelection.Select(GlobalKey) only when RowIndex(GlobalKey) >= 0,
   otherwise Clear. For a cell view choose TRuneTableActiveCell.Select only
   when both row and column are present, otherwise None. The owner retains
   its independent global identity. These are presentation selections, not
   source operations. Read back the committed Version/DataEpoch and exact
   page; only after the actual new native eligibility/Drawn proof re-enable
   body input. Old receipts cannot be refreshed by changing their version.
4. For a genuine source-changing header command, the header provider's
   CanApply and SettleAndDisarm reattest the actual source and independently
   disarm every affected body. Apply once, report known source commit
   immediately, then reread committed full header state and exact new
   source order/page. Retire the old query/page lease, not merely its
   displayed revision. Publish the actual source and body result (or
   explicitly retire/mark unavailable the body where coverage is absent).
   Publish may not invent a successful body, query result or current native
   receipt. The header may represent a genuinely known committed owner
   state with no eligible body if the owner explicitly settles or retires
   that unavailable body; if actual source truth or retirement is uncertain,
   fail closed rather than accepting another action. A failed projection
   after source commit never retries Apply.

The ordinary bounded owner table/cell controller already supplies the exact
version CAS, local/native receipt checks and complete snapshot validation.
The application's lease and global selection are not a new SDK authority or
data-fetch callback. For a distinct read-only bounded scrolling cache see
[owner windows](OWNER-WINDOW.md); that API does not grant body business
selection, filtering or sort actions. Do not equate this explicit page
profile with continuous virtual scrolling, arbitrary native grids or paging
of an unverified source.

### Value choices are a separate bound

TRuneHeaderOptionPage.Total and Offset describe the owner's actual typed
choice universe for the requested search. Page length is bounded to 512;
Complete is true only for the actual whole unsearched universe. CommittedKeys
is the complete **global** committed checked-key set (at most 4096), not the
checked subset of the currently displayed option page. The aggregate typed
criterion operand bound is also 4096. A large distinct option universe can
be paged while the global checked set fits; a global set or criterion
exceeding the bound must not be truncated or advertised as complete. If the
owner has a genuinely supported detached opaque criterion token, represent
it under its explicit typed policy; otherwise mark this choice action
unavailable and preserve actual source filter summary/known state. Do not
send a misleading empty or first-4096 set as the complete committed state.

The portable pure fixture
[OwnerExplicitPageModel.dpr](../tests/acceptance/OwnerExplicitPageModel.dpr)
exercises the composition using the existing typed model functions. It is
a synthetic owner-side model and serializer check, not a native Drawn,
source callback, database, physical navigation or virtual provider test.

The low-level owner patch wire is canonical named JSON records only.
The top-level patch and its snapshot, column, row, sort, selection-key and
expected-version records use JSON objects, never positional arrays. Collection
fields (`columns`, `rows`, and each row's `cells`) are arrays. The `op`
field is exactly the string `"install"` or `"replace"`; install must omit
`expected` entirely, while replace requires the complete object
`{"generation":<u64>,"revision":<u64>}` with exact decimal integers.
Selection is exactly the string `"keep"`, the string `"clear"`, or
`{"key":"<existing row key>"}`. Sort is an object with `key` and
`descending`, null, or omitted. Unknown and duplicate record fields,
malformed selection, and positional record encodings are rejected.

The ABI checks the complete 16 MiB UTF-8 input ceiling before parsing.
The owner parser streams named records and caps collection allocation while
decoding: at most 64 columns, 4096 rows, and 64 cell strings per row. An
excess array element is rejected before that element is decoded. The
validated candidate then checks its precise row/column shape, key and text
limits, finite widths and selection/sort invariants; the canonical encoded
snapshot is counted without allocating another JSON buffer and must fit
the snapshot byte budget. This bounded owner-only parser does not change
the legacy table snapshot format or behavior.

```pascal
SetLength(S.Columns, 1);
S.Columns[0] := TRuneTableColumn.Make(TRuneTableKey.Text('title'),
  'Title', 160, True);
SetLength(S.Rows, 2);
S.Rows[0] := TRuneTableRow.Make(TRuneTableKey.Signed(42), ['Same label']);
S.Rows[1] := TRuneTableRow.Make(TRuneTableKey.Unsigned(High(UInt64)), ['Same label']);
S.Selection := TRuneTableSelection.Clear;
Table.Install(S);
```

After installation, use `ReadState` to obtain the version for a subsequent
source-driven update. Use `ReplaceAt(State.Version, NewSnapshot)` for an
explicit compare-and-swap, which returns the exact version from the mutation
itself. No readback is needed to determine whether a successful patch
committed. The view may be updated while hidden or disabled; it cannot accept
user proposals in that state.

To preserve the selected stable identity across replacement, set
`Selection := TRuneTableSelection.Keep`. To remove selection, use `Clear`,
or use `Select(Key)` for an explicit existing row. Declare sort metadata
with `TRuneTableSort.ByColumn` only after the owner has ordered its rows. The
native table does not choose a business collation for you. Pascal dynamic
arrays share storage when assigned; use `Snapshot.Clone` before independent
editing of rows and cells.

## Commit the source exactly once

The handler receives the copied proposal, current published state, and an
initially empty reply. Do nothing in the reply to reject a proposal. To accept
it, pass the full authoritative replacement with `Reply.PublishSnapshot`.
The controller validates and publishes against the captured version; it does
not invent source changes or replay callbacks.

For a real data source, check business authorization and record identity
again, then use the application's explicit transaction. If that source
transaction succeeds, call `Reply.MarkSourceCommitted` **immediately**,
before requesting new rows or forming the view snapshot. Do not mark an
unsuccessful operation committed. The marker permits a separate outcome if
the snapshot capture or subsequent native publication fails.

- Rejected proposal: no publication or automatic source change.
- Owner callback raises before success was marked: `ERuneTableOwnerError`.
  Source effects are unknown; do not automatically retry.
- Source success marked, then capture or publication fails:
  `ERuneTableViewSyncError`. The source may already be committed. Read the
  authoritative data and issue a new explicit view-only replacement against
  the current version. Never resubmit the original business action.
- A stale explicit `ReplaceAt`: `ERuneTableStaleError`, no native partial patch.
  Read the current version before choosing a new replacement.

The controller and its owner thread must remain alive during dispatch.
Component notifications retire destroyed receivers or documents. A destroyed
receiver's event remains claimed until explicit detach. Detach does not delete
the native table. Use `AttachExisting` to bind another owner to the already
installed table deliberately. To publish a different document, detach, bind
to its table and install once there. All calls run on the creating UI thread.

The source-checkout acceptance tests
`tests/acceptance/mvvm/RuneTableModelTests.dpr` and
`tests/acceptance/mvvm/RuneTableControllerTests.dpr` validate exact values,
strict wire envelopes, real native compare-and-swap, stale receipts and source
failure semantics on Delphi Win64 and Free Pascal.

## Integrated owner grid (development)

For a finite read-only owner body with native header controls and optional inline filtering / master-detail, see [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md). This is an explicit development attachment mode, not a replacement for the ordinary editable table or virtual owner-table default. The [integrated width contract](INTEGRATED-OWNER-HEADER-DEV.md#resize-a-root-column-and-set-its-width-from-delphi-pixel-width-development-contract) uses its own one-owner paired publication; do not send a second ordinary resize action to an integrated grid.
