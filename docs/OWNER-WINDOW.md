# Owner windows: bounded, read-only record views

Use a finite [owner table](OWNER-TABLE.md) for a small complete snapshot and
[owner cells](OWNER-CELL.md) for its explicit source-owned actions. Use a
window when the source has a larger ordered set and must load only a bounded
page. This first window API is a read-only cache, not an editing, selection,
filter, sorting or business-action controller.

## First use (Delphi Win64 VCL)

See the [complete owner-window example](../examples/pascal/RuneOwnerWindowExample/README.md).
Its layout is a normal static JSON view; the provider and source values are
typed Pascal rather than handwritten protocol JSON.

1. Load a view with a named empty table using `TRuneHostController.LoadTree`.
2. Create a `TRuneOwnerWindowProvider` subclass. Keep stable row/column keys,
   source order and revisions in the application's model. Return detached
   `TRuneTableSnapshot` arrays from `ReadPage`; `Accept` is a pure exact
   permission and source-version check. Neither callback moves a dataset
   cursor, pumps messages, changes source state or performs a business action.
3. Author `TRuneWindowOrder` including total count, bounded capacity, columns,
   sort, source/order/content/extent stamps and exact geometry profile.
   Call `TRuneOwnerWindowController.StageNew` on a fresh unattached document
   with the first page, range and optional exact source anchor. Selection is
   clear in page data; the anchor represents a distinct owner occurrence.
   On any setup failure discard that unattached document.
4. Explicitly enable the provider with `SetAllowed(True)`, then bind the VCL
   host with `BindRuneVcl`. The existing controller/queue owns the actual
   native draw receipt, one-use claim, detached publication and Finish.
   Never synthesize or call raw claim/publish methods from the provider.
5. Before any source mutation call `RetireBeforeSourceMutation`. An old
   controller cannot reattach or replay an old source read. Disarm on close;
   do not destroy during a callback. If cleanup is owed, settle only the
   exact prior Finish with `RetryCleanup` when idle.

### Geometry profiles

- Uniform pixel extent: an explicit constant extent for all ordered records.
- Measured pixel extent: exact complete rational extent runs owned by the
  source, not guessed heights from visible rows.
- Intrinsic ordinal: local Rune font and wrapping policy, known loaded rows,
  actual full/partial visible geometry, record/page controls, no fabricated
  global pixel scrollbar. The last partial row is not a fully visible row.

The portable model unit holds the typed records. Real provider delivery in
this version is Win64 VCL FullChild only; the Linux window exchange returns
`RUNE_UNSUPPORTED` without a source effect. Plain read-only cells are
supported; decorative image/action bands and general virtualization are not
implied.

Disarming the provider also revokes a previously captured permission.
Re-enabling allows fresh read work, never the old receipt. The source model
remains authoritative for filter, sort, selection and business operations.
The headless wire/typed acceptance checks and the compilable VCL example
do not establish physical pointer or application-specific migration parity.
