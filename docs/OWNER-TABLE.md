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
