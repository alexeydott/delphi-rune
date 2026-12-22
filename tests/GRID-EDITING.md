# Author-controlled inline grid editing

**Enable:** call `ConfigureRuneEditableGrid(Grid)` on a stock, designer-authored
`TStringGrid` before serialization. Rune still owns the window and editor; FMX owns
the data. The old row-oriented table is untouched when no eligible columns opt in.
Editable columns must be visible, enabled, writable `TStringColumn`s in a writable
grid. Non-text columns still render their snapshot; they do not get fake editors.
This is not a formula engine, data-binding layer, or arbitrary owner-drawn editor.

**Use:** double-click, F2 or Enter opens a single-line native editor. Enter accepts
and moves vertically; Tab accepts and advances to the next cell; Escape cancels.
Clicking another cell or switching tabs discards an unconfirmed draft.
Range paste is atomic. Delete/Backspace in navigation never clear a selection; clear a cell in its editor and confirm. The client may decline any proposal.
Both edit and navigation use the normal Rune input pipeline; an uncommitted draft
is not part of offline PNG export. Sorting a column preserves its association with
the source row, including when a committed sort-key edit immediately moves it.
Configure data before loading; rebuild the tree after inserting/reordering source rows
or columns in FMX. A row key is stable across *presentation* sorts, not external
model replacement.

**Proposal/acknowledgement:** the `edit_cells` event (UTF-8) carries
`{"op":"edit_cells","edits":[{"row":"row.0","column":"NameCol","previous":"Old","value":"New"}]}`.
Source columns use Name or `col.N`; hidden columns never shift keys. Delphi may
decline without changing anything or pass the complete payload to
`ApplyRuneGridEdits(Host, Grid, ControlName, Payload)` on its UI thread (the showcase
does so in its registered handler). If application validation throws before acceptance,
the unaccepted Rune snapshot does not change. On success both FMX and Rune hold
the exact string. Publication is the commit boundary; an exception thrown by
application code *after* deliberately confirming does not undo that commit.
The C ABI stays unchanged: `rune_bridge_data_nav` accepts this operation as a
silent compare-and-set; `SetRuneGridCell` wraps a single update to the Rune model only.
Direct JSON omits `editable` by default; enable it per entry in `data_nav.columns`.
A stale prior value, wrong/hidden/read-only target or duplicate coordinate rejects
the entire batch. Limits: 4,096 edits per batch, 4,096 UTF-8 bytes per new cell,
1 MiB combined raw text and keys per batch. New values must fit on one line and
cannot contain NUL. For TSV paste, the native editor proposes one group
for editable destinations. No system clipboard is required to run the regression tests.

**Checks:** Rust validates snapshots, atomicity, callback veto and missing handlers.
`RuneGridEditFixture.pas` verifies real hidden/view-to-source mapping, stock read-only
and rollback against a stale DLL value. `grid_profile.json` exercises the running
normal Delphi presenter via Autopilot and its actual Rune HWND. The ordinary data
profile separately checks both sort directions and column dragging. Releases must
test the **packaged** binary, not just public schema parsing.
