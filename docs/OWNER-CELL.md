# Owner-controlled cell tables (Win64 VCL)

An owner-controlled cell table is an opt-in, finite, read-only page over application-owned data. Use it when a row identity is not sufficient: a source operation needs an exact row **and** column, a genuine cell press distinct from navigation, or an explicitly authorized double-click, Enter or copy operation.

This mode does not read or traverse a Delphi dataset, move its cursor, invent a native event sender, write records, sort the source, or copy cached display strings. The source owns those effects. Ordinary owner-row tables and editable grids retain their existing APIs and behavior.

## Availability and limits

The initial interactive adapter is Delphi Win64 VCL. Configure the entire owner-cell mode before opening the native surface; use `BindRuneVcl` and its strict Win64 native input adapter. The raw C surface kind 4 explicitly declares that adapter contract and requires a live same-thread/process child HWND with `CS_DBLCLKS`. Normal kind 1 is unchanged. A strict-capable retained session may later host an ordinary tree, but it cannot grant owner-cell authority without a new exact mode and actual native V2 witness. The mode cannot be enabled on an active window. Linux, FMX, LCL, standalone and headless interactive/rendering routes are not supported for this mode; they return a diagnostic status instead of an inert imitation. This does not affect ordinary tables on those routes.

A page has at most 4096 rows and 64 columns; maximum stable opaque key size is 256 UTF-8 bytes. Use `TRuneTableKey.Signed`, `Unsigned`, or `Text` for distinct canonical typed namespaces. FromWire preserves an existing opaque key. Rows contain bounded display text. Columns are fixed-width and read-only. Use application-level paging/filter/sort and publish the next finite page with `ReplaceAt`; this is not an unbounded virtual source provider or an editable grid. The actual Rune renderer virtualizes the finite page, keeps a sticky header, and has real horizontal/vertical scrollbar tracks. The source snapshot carries its owner sort metadata; clicking the header does not silently sort the source.

## Setup

1. Create a document `TRuneHostController` and load a tree containing an ordinary table with `"data_nav":{"empty_view":true}`.
2. Build a `TRuneTableSnapshot` with read-only columns and finite row display strings. Install it using `Doc.PatchTableJson(Id, RuneTableInstallJson(Data), Version.Generation, Version.Revision)`.
3. Subclass `TRuneTableCellProvider`, implement `Accept` and `Deliver`, and retain a `TRuneTableCellController` owned by the form. Attach it to the exact document/table and provider. Call `Enable(Version, SourceEpoch, Capabilities, ActiveCell)` before binding.
4. Register the exact route `Doc.RegisterHandler(Id, 'table_cell_proposal', CellEvent)`. Do not replace unrelated application event handlers; this exact handler owns the route. In the handler call `Table.CaptureEvent(Event)`. Both handled and rejected are consumed; never forward a recognized receipt to a legacy handler. Capture copies at most one newer exact native callback, not arbitrary manually supplied events.
5. Post a deferred owner-loop notification or enable a short owner timer. In that turn call `DispatchPending(Outcome)`. Never call it from the synchronous native event callback. The controller is nonreentrant; allow a later notification to drain a newer pending receipt after a prior source command's terminal cleanup. Disable the timer, detach the table and close the native binding before disposing the document/provider.

Example exact handler:

```pascal
procedure TForm1.CellEvent(Sender: TObject; const Event: TRuneHostEvent);
begin
  case Table.CaptureEvent(Event) of
    rpdHandled: QueueOwnerDrain; // post to the UI loop, no business here
    rpdRejected: ;             // claimed, do not replay
  else
    raise EInvalidOperation.Create('Unexpected event route');
  end;
end;
```

The provider's `Accept` is a pure eligibility/authorization predicate: check the current source incarnation and exact stable row and column against source state, not visual ordinals. The framework reattests actual authority after the predicate. `Deliver` receives an exact scoped command outside the native callback. After an irreversible source effect, immediately call `MarkSourceCommitted`, before any further processing or legitimate modal loop. Call `AcceptSelection` only for the exact proposed select/press cell; `AcknowledgeCommand` for command-only behavior. If declined, call `Reject` or simply return without an explicit acknowledgement. Distinguish the outcome's source status (no effect, committed, indeterminate) from its view status (unchanged, synchronized, retired). Never retry a committed or indeterminate source operation because publication or transport failed.

Use the provider's own source state for business actions and copy; copying is explicit capability and application decision. A copy handler may write the clipboard itself only after validating the exact current legal source cell. The renderer never writes it by default.

## Actual input and visibility

Initial pointer semantics are genuine left, unmodified, same-cell release. Presses are separate from keyboard selection; tabs/scrollbars/stock siblings never turn into cell commands. Double activation requires actual OS-classified double-click Down, native time/drag/capture continuity and the first exact source acceptance. When two genuine clicks occur before the first deferred owner callback, one bounded continuation may be held; it becomes a distinct double command only after the first accepted terminal response and fresh actual Drawn at the same cell with uninterrupted data/source/scope/native/focus identity. Unclaimed offers expire after two seconds. New unrelated command-bearing input invalidates an older unclaimed receipt. There is no timeout or automatic retry for a claimed source command.

Arrow navigation uses the finite page's stable identities. An offscreen target requests actual scoped XY scroll and must be witnessed at the expected viewport offset and exact stable target in a new Drawn; unrelated input or stale geometry/source cancels. Enter and Ctrl+C are opt-in, nonrepeated, and valid only for the actually presented active cell. No selection-to-activation conversion, synthetic click, or copy of stale offscreen display content.

Set `Table.InputAllowed := False` and call `InvalidateReceipts` when the native presentation is hidden, deactivated, modal/authorization changes or source is retired. Keep the local invalidation sticky even if the native parent later returns. Source code may legitimately pump modal UI, but must defer destroying the borrowed provider/controller/document until the claimed command completes. Update source epoch and publish a complete finite page only using exact version from the owner. `SelectAt` changes the authoritative cell only; equal selection is an idempotent no-op.

See the neutral VCL fixture for full exact event wiring, deferred owner timer, synthetic source keys, native sibling/stock controls and diagnostic scenarios. Its copy action proves authorization only and never modifies the machine clipboard. It is designed to exercise ordinary press, OS double-click and third press, delayed first/second and latest pending receipt, true horizontal/vertical offscreen navigation, foreign capture and focus loss/reentry, stale source replacement, predicate mutation before delivery, committed versus indeterminate source outcomes, and no invented fallback.