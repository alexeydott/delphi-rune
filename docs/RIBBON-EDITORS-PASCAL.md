# Using Ribbon editors from Delphi and Free Pascal

For a retained source-owned Ribbon search, see the [SearchBox contract and typed Delphi integration](RIBBON-SEARCH-PASCAL.md). It is distinct from ordinary Ribbon editBox and does not submit on draft, Clear or blur.

Use `RuneBridge`, `RuneRibbon` and `RuneErrors`. The same controller works with the Win64 DLL and Linux shared library. These controls extend the existing Ribbon XML/patch/snapshot ABI: there are no new imports. All these editor kinds are present in the paired private SDK library. Check the result of each import for invalid documents or data.

## Read and write committed values

| Ribbon XML | Read on `TRuneRibbonControl` | Owner operations |
| --- | --- | --- |
| `editBox` | `Text`, `MaxLength`, `Width` | `SetEditorText`, `SetMaxLength`, `SetEditorWidth` |
| `comboBox` | `Editable`, `Text`, `Items`, `SelectedIndex`, `SelectedItemId` | `SetComboEditable`, `SetItems`, `SelectItem`; `SetEditorText` only in editable mode |
| `spinBox` | signed 32-bit `Min`, `Max`, `Step`, `Value`, plus `Width` | `SetSpinRange`, `SetValue`, `SetEditorWidth` |
| `fontComboBox` | `Text`, `FontAvailable`, `FontSource` and the snapshot’s `FontFamilies` | `SetFontFamily`; empty clears; no font is installed |

Use `EditorKind` and the `Has…` fields before reading properties shared by different kinds. An empty committed string and numeric zero are valid values. Widths are logical DIP (24–2048); text limits count Unicode scalar values (1–4096, default 256), not UTF-8 bytes or UTF-16 code units. The spin editor accepts values aligned to `Min + n * Step` and the exact `Max`, even if it is off that lattice.

Two items can have the same visible label. `SelectItem('type','stable-id')` chooses by ID; `SetEditorText('type','same label')` explicitly writes *free text* and clears selection. The unselected index is `-1` and the unselected ID is empty. A selection-only combo must be assigned through `SelectItem`, not by label. Use a single delta to change editability, items, selection or limits together; do not send both `rrText` and `rrSelection` in one delta.

On a combo, every visible **and** enabled item's label must fit the field's scalar limit, even if it is not selected. A hidden or disabled option may be longer; making it selectable validates it again. When reducing a Font Combo limit, clear or replace a too-long current name in the **same delta**. The limit belongs to the field, not the shared font catalog: other controls still see the complete inventory.

The font catalog is captured at Ribbon XML import. Register private fonts **before** import; reload the document to rebuild the catalog. Each `FontFamilies[I]` contains a canonical `Name` and a typed `Source` (`rfsPrivate` or `rfsSystem`). When a document imports a family unavailable on the current system, its authored text remains visible and `FontAvailable=False`, `FontSource=rfsUnavailable`. Owner/user assignments must name an available family or clear the field. Read back the canonical spelling. The bridge does not install a missing font or promise that it can render every glyph in a covered family.

## Two-way changes without echo

Pascal's `OnChange` receives **one accepted user commit**. An edit field's initial typing, candidate list search, IME preedit, Escape, and an unchanged value do not emit this event. Typing or cancelling in an editor does not call `OnPreview`. That handler is used for transient slider values and for [collection previews or cancellations](RIBBON-COMMANDS-PASCAL.md) from a color palette, gallery or Undo history. `ribbon_action` remains the route for existing command buttons. Programmatic setters never emulate these user events.

For example, let the application copy a confirmed title into a second edit box. Assume the two controls have these declarations in the same Ribbon:

```xml
<editBox id="title" label="Title" maxLength="80" onChange="TitleChanged"/>
<editBox id="summary" label="Summary" maxLength="80"/>
```

```pascal
procedure TController.EditorChanged(const E: TRuneRibbonEvent);
var D: TRuneRibbonDelta;
begin
  if (E.Id <> 'title') or (E.Callback <> 'TitleChanged') or
     (E.Phase <> repCommit) or not E.HasText then Exit;
  D := Default(TRuneRibbonDelta);
  D.Fields := [rrText];
  D.Text := E.Text;
  try
    Ribbon.UpdateAt('summary', D, E.Version);
  except
    on ERuneRibbonStaleError do Exit; // another change already won; do not overwrite it
  end;
end;
```

Assign `Ribbon.OnChange := EditorChanged`. In the borrowed host callback, copy the incoming UTF-8 strings and route them using `Ribbon.HandleEvent(NodeName, EventKind, Payload)` as in the extended Gallery example in the full source checkout (`examples/pascal/RuneRibbonGallery/RuneRibbonGallery.dpr`). In the SDK, prefer the [included controller starters](HOST-CONTROLLER.md#minimal-native-application-examples) for application-level routing. Keep the host/controller alive throughout dispatch. Do not retain raw ABI pointers or let Pascal exceptions escape a C callback.

Read a versioned snapshot with `S := Ribbon.ReadState`. Its `S.Version` and the event's `E.Version` contain both generation and revision. A stale `UpdateAt` raises `ERuneRibbonStaleError` without partially applying or echoing the delta. Read current state and reconcile deliberately instead of blindly retrying. `ReadControl` is convenient but copies the whole snapshot; read once for a group of controls. Symbolic XML `getText` is evaluated **only** by your `OnResolve` handler during explicit `Ribbon.Refresh`; the bridge does not reflectively call methods named in markup.

To inspect the sample without normal runtime logging, start Gallery with `--xml <file> --trace <new absolute path> --mirror-edit title summary`. `RibbonEvent` records the original commit and the matching owner snapshot. The single `RibbonOwner` line records the guarded application update, not a second user action. The mirror is disabled unless requested and is allowed only for an explicitly loaded custom document with a separate trace.

For the wire contract see [Ribbon editors](RIBBON-EDITORS.md). The source-checkout acceptance client `tests/acceptance/RuneRibbonWaveTests.dpr` exercises the API on both compilers. The test executable, source and RuSigns font are not included in the SDK archive. Its default run uses the checked-in private RuSigns font; if you run that test elsewhere, set `RUNE_RIBBON_TEST_FONT` to the actual fixture.
