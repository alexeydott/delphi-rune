# Owner-controlled cell tables (Win64 VCL)

An owner-controlled cell table is an opt-in, finite, read-only page over application-owned data. Use it when a row identity is not sufficient: a source operation needs an exact row **and** column, a genuine cell press distinct from navigation, or an explicitly authorized double-click, Enter or copy operation.

This mode does not read or traverse a Delphi dataset, move its cursor, invent a native event sender, write records, sort the source, or copy cached display strings. The source owns those effects. Ordinary owner-row tables and editable grids retain their existing APIs and behavior.

## Availability and limits

The initial interactive adapter is Delphi Win64 VCL. Configure the entire owner-cell mode before opening the native surface; use `BindRuneVcl` and its strict Win64 native input adapter. The raw C surface kind 4 explicitly declares that adapter contract and requires a live same-thread/process child HWND with `CS_DBLCLKS`. Normal kind 1 is unchanged. A strict-capable retained session may later host an ordinary tree, but it cannot grant owner-cell authority without a new exact mode and actual native V2 witness. The mode cannot be enabled on an active window. Linux, FMX, LCL, standalone and headless interactive/rendering routes are not supported for this mode; they return a diagnostic status instead of an inert imitation. This does not affect ordinary tables on those routes.

A page has at most 4096 rows and 64 columns; maximum stable opaque key size is 256 UTF-8 bytes. Use `TRuneTableKey.Signed`, `Unsigned`, or `Text` for distinct canonical typed namespaces. FromWire preserves an existing opaque key. Rows contain bounded display text. Columns are fixed-width and read-only. Use application-level paging/filter/sort and publish the next finite page with `ReplaceAt`; this is not an unbounded virtual source provider or an editable grid. For a large source, see the [explicit owner-page and independent header pattern](OWNER-TABLE.md#large-sources-explicit-owner-pages-and-independent-column-settings). The actual Rune renderer virtualizes the finite page, keeps a sticky header, and has real horizontal/vertical scrollbar tracks. The source snapshot carries its owner sort metadata; clicking the header does not silently sort the source.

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

The provider's `Accept` is a pure eligibility/authorization predicate: check the current source incarnation and exact stable row and column against source state, not visual ordinals. The framework reattests actual authority after the predicate. `Deliver` receives an exact scoped command outside the native callback. After an irreversible source effect, immediately call `MarkSourceCommitted`, before any further processing or legitimate modal loop. Call `AcceptSelection` only for the exact proposed select/press/icon-press/leading-band-press cell; `AcknowledgeCommand` for command-only behavior. If verified no source effect occurred, call `Reject` or simply return without an explicit acknowledgement. If a source operation was attempted and its outcome is not known (including a native focus callback that could have moved away and back), call `ReportIndeterminate` instead of inventing success, rejection or an exception. Its terminal intent is sticky: later acknowledgement/rejection and local input retirement cannot erase uncertainty, and a known irreversible effect already marked remains committed. No new source command is authorized from an uncertain page: even new Drawn, visibility and focus cannot restore it. Re-read the actual source independently, publish a complete authoritative `ReplaceAt` (or `ReplacePresentedAt` to preserve/re-author artwork and row metadata) at the exact current version with a strictly newer source epoch, and wait for actual Drawn. An old claim cannot retire an independently replaced page or tree. Keep the returned outcome in the owner state: `ReadState.Interactive=False` alone does not distinguish uncertainty from ordinary native focus or visibility retirement. Distinguish the outcome's source status (no effect, committed, indeterminate) from its view status (unchanged, synchronized, retired). Never retry a committed or indeterminate source operation because publication or transport failed.

Use the provider's own source state for business actions and copy; copying is explicit capability and application decision. A copy handler may write the clipboard itself only after validating the exact current legal source cell. The renderer never writes it by default.

## Typography

The existing table node fields `font_size` (logical DIP) and `font_family`
also apply to plain cells, decorated captions and sticky column headers in
the finite and uniform/measured pixel owner-cell renderer. For example, use
`"font_size":11,"font_family":"Arial"` on the table node. Omit them to keep
the 13-DIP default and normal font fallback. Body captions stay weight 400
and headers weight 600; the renderer applies the monitor scale once.
These fields change text styling, not row/column geometry, source data,
selection, or action authority. The intrinsic ordinal owner-window profile
continues to use its separately authored per-column font/wrap policy and
unchanged header; these node fields do not override that profile.

## Optional cell presentation

Use the separate `RuneTableCellPresentation` unit when the source page needs an icon
catalogue, explicit row heights, text wrapping, accessible names or passive hover
hints. Ordinary cells and existing `Enable` / `ReplaceAt` calls retain their plain
appearance and behavior. Presentation is not a second data source or an
automatic clone of a native grid's custom drawing.

Construct the metadata from the same finite stable row and column keys as the
owner data. Each asset has one key and a bounded `TRuneRibbonIcon` (font, SVG or
PNG source); sparse cells reference that key instead of carrying duplicate art.
The immutable presentation copies supplied arrays and PNG bytes. A complete
candidate is validated before page publication. Asset, row and column keys must
be unique in their respective collections, every reference must exist, and every
catalogue asset must be used.

For example, after installing the ordinary read-only owner page, with a
nonempty `Data` and press capability enabled, use:

```pascal
var
  ArtKey: TRuneTableKey;
  Art: TRuneTableCellAsset;
  Decoration: TRuneTableCellDecoration;
  View: TRuneTableCellPresentation;
begin
  ArtKey := TRuneTableKey.Text('check-mark');
  Art := TRuneTableCellAsset.Make(ArtKey, TRuneRibbonIcon.Svg(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">' +
    '<path d="M4 12 L9 17 L20 6" stroke="#008855" ' +
    'stroke-width="3" fill="none"/></svg>'));
  Decoration := TRuneTableCellDecoration.IconText(
    Data.Rows[0].Key, Data.Columns[0].Key, ArtKey, 20, 4)
    .WithHint('Ready', rtchrIcon).WithIconAction;
  View := TRuneTableCellPresentation.Make([Art],
    [TRuneTableCellRowHeight.Make(Data.Rows[0].Key, 44)], [Decoration]);
  View.ValidateFor(Data, True); // exact membership; press capability is enabled
  Version := Table.EnablePresented(Version, SourceEpoch, Capabilities,
    TRuneTableActiveCell.None, View);
end;
```

In a real provider, `Accept` must recognize `rtcPressIcon` separately from
`rtcPress` and authorize the exact current owner cell and action. `Deliver`
may acknowledge a command-only result or select that exact cell, but must use
the same source-commit and uncertainty rules as other owner commands. It must
not replay a body click or fabricate a native event. Artwork by itself never
creates an action; `WithIconAction` opts in explicitly.

Icon-only cells require a meaningful explicit accessible name.
Icon-text cells whose actual source display text is blank or whitespace require
one as well. The cell has one semantic accessibility identity; the optional
icon subregion is initially pointer-only, not an extra keyboard or accessibility
action. Do not place an essential keyboard-only workflow behind this subregion.
Enter and copy retain the explicit active-cell owner policies above. Passive
hints use the authored text (maximum sixteen lines) and do not call into the
owner. They may not be used as a hidden lookup or business action.

The genuine icon command uses an exclusive unmodified left release on the same,
fully visible, actually drawn icon holder. A partially clipped or retired
action region never falls through to a body press. The remaining valid body
region retains ordinary press behavior. The icon action does not arm or become
a body double-click. Entirely transparent decoded raster artwork cannot be an
actionable icon. The hit test uses the measured holder geometry, not the alpha
value of an individual pixel. This is not arbitrary native cell hit testing,
and passive tooltip presentation is bounded by the current embedded surface.

### Explicit blank, source colors and leading-band action

A blank visual is not an empty source record. Use
TRuneTableCellDecoration.Blank(Row, Column, AccessibleName) for an explicitly
visually suppressed value. It requires a meaningful explicit name containing
a Unicode letter or number, with the underlying source display string and
business identity unchanged. Source-authorized copy remains the owner's action;
the renderer does not infer copied text from blank pixels.

WithColors(Base, Selected, Scope) supplies independent final opaque RGB color
roles, via TRuneTableCellColorRole.Make. Each state may omit background or
foreground; an omitted role uses the corresponding theme role, not the other
source state and not a second blend. The default Scope is rtccsActiveCell
(canonical omission). Explicit rtccsActiveRow selects the authored color state
for every decorated cell in the exact stable active row; it does not select
other semantic cells, change focus or source selection. Ordinary cells without
this option retain their exact existing theme behavior.

WithCenteredHint(Text, WidthDIP, HeightDIP) authors an independent leading-edge,
vertically centered passive hotspot, including on a blank or artless cell.
Geometry is finite 4..128 DIP and must fit the actual column and authored row
height. The passive holder is not a command or semantic child, and cannot
authorize a source action. Hints are captured metadata, not hover queries.

WithLeadingBand(WidthDIP) authors a distinct full-height leading strip, not
the icon rectangle. Width is 4..128 DIP and within the column. In this initial
profile the band requires a validated nontransparent PNG or SVG raster; font
artwork remains supported by existing icon-action and passive paths, but is
not a proof of nonempty band artwork. The unshrunk declared art must fit the
actual authored layout inside the leading strip (centered icon-only art must
also be fully contained). Existing icon layout/position is unchanged. An
art-independent action region is unsupported, not a fake active region.

A region requires press capability and is mutually exclusive with
WithIconAction on that cell. The actual full drawn band and required artwork
holder must have exact current identity, geometry and full ancestor clipping;
a missing, partially clipped or retired region consumes a hit in its
reserved strip without falling through to a body action. Both holders must be actual descendants of the exact current semantic cell.
Actual foreign painted overlap across the band is conservatively denied, and
the actual unskipped visual top at the artwork and genuine unmodified left
Down/Up must belong to the same parent as the exact interactive pick. The
same region and retained scope are required; inert/transparent foreign layers
cannot be skipped to authorize an otherwise interactive parent. The strip uses half-open geometric bounds; this is
not a pixel-alpha hit mask or an assertion of vendor inclusive device-pixel
threshold parity. The measured native point determines the actual hit.

The provider sees rtcPressRegion (action code 7, press_region) separately from
rtcPressIcon (6) and ordinary rtcPress (2). It may accept exact source selection
or a command-only result using the same one-use receipt and verified source
effect/indeterminate/retirement rules. The region never arms or becomes a
double click; modifiers, art-independent source bands and any distinct secondary
keyboard/accessibility action remain unsupported. The remaining valid body
region retains ordinary press behavior. The single cell remains the semantic
identity; passive hint/image/band elements have no source command of their own.
Do not place essential keyboard-only behavior behind a pointer-only region.

Unspecified heights use 28 DIP. Explicit heights must be finite, 12..512 DIP,
with the complete page extent at most 1,048,576 DIP. Text wrapping stays within
the supplied height; there is no automatic native row measurement. Each page
allows at most 128 shared assets and 32,768 sparse decorations, with 4 MiB of
metadata, bounded 256-byte stable keys and the existing 16 MiB complete
readback limit. The native bridge also independently enforces the unique raster
source, decoded and expanded artwork budgets (512 KiB unique encoded raster
source, 1 MiB expanded source, 128 unique rasters, 1,179,648 raster pixels).
Malformed input or any exceeded budget rejects the complete candidate.

To publish a new verified source page, call `ReplacePresentedAt` with the exact
current revision, new data/source epoch, and its complete presentation. Old
drawn geometry and action receipts retire; no old art or hint can leak onto the
new stable keys. Omit presentation with ordinary `ReplaceAt`, or pass
`TRuneTableCellPresentation.None`; omission clears old decoration and artwork.
An explicitly empty `Make([], [], [])` is different from omission. It is never a
partial visual patch. In raw JSON a named `presentation` record is optional;
explicit null and positional records are invalid.

## Actual input and visibility

Initial pointer semantics are genuine left, unmodified, same-cell release. Presses are separate from keyboard selection; tabs/scrollbars/stock siblings never turn into cell commands. Double activation requires actual OS-classified double-click Down, native time/drag/capture continuity and the first exact source acceptance. When two genuine clicks occur before the first deferred owner callback, one bounded continuation may be held; it becomes a distinct double command only after the first accepted terminal response and fresh actual Drawn at the same cell with uninterrupted data/source/scope/native/focus identity. Unclaimed offers expire after two seconds. New unrelated command-bearing input invalidates an older unclaimed receipt. There is no timeout or automatic retry for a claimed source command.

Arrow navigation uses the finite page's stable identities. An offscreen target requests actual scoped XY scroll and must be witnessed at the expected viewport offset and exact stable target in a new Drawn; unrelated input or stale geometry/source cancels. Enter and Ctrl+C are opt-in, nonrepeated, and valid only for the actually presented active cell. No selection-to-activation conversion, synthetic click, or copy of stale offscreen display content.

Set `Table.InputAllowed := False` and call `InvalidateReceipts` when the native presentation is hidden, deactivated, modal/authorization changes or source is retired. Keep the local invalidation sticky even if the native parent later returns. Source code may legitimately pump modal UI, but must defer destroying the borrowed provider/controller/document until the claimed command completes. Update source epoch and publish a complete finite page only using exact version from the owner. `SelectAt` changes the authoritative cell only; equal selection is an idempotent no-op.

See the neutral VCL fixture (use its optional `--presentation` scenario for artwork, explicit heights, wrapping and passive hints) for full exact event wiring, deferred owner timer, synthetic source keys, native sibling/stock controls and diagnostic scenarios. Its copy action proves authorization only and never modifies the machine clipboard. It is designed to exercise ordinary press, OS double-click and third press, delayed first/second and latest pending receipt, true horizontal/vertical offscreen navigation, foreign capture and focus loss/reentry, stale source replacement, predicate mutation before delivery, committed versus indeterminate source outcomes, and no invented fallback.

## Integrated owner grid (development)

The optional integrated owner-header profile uses an exact paired owner body/header and reserves its own native receipt. It does not add a second writer to an ordinary owner-cell table. For the development-only paired profile, see [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md).
