# Ribbon editors

Place `editBox`, `comboBox`, `spinBox` and `fontComboBox` directly in a Ribbon group. They are fields, not commands disguised as menus. These are bridge extensions, not a promise of full Office RibbonX compatibility. See [the Ribbon contract](RIBBON-UI.md) and [the typed Delphi/FPC editor API](RIBBON-EDITORS-PASCAL.md).

```xml
<group id="format" label="Format">
  <editBox id="caption" label="Caption" text="Draft" maxLength="160"
           width="160" keytip="C" onChange="CaptionChanged"/>
  <comboBox id="align" label="Alignment" editable="false" selectedId="centre"
            onChange="AlignmentChanged">
    <item id="left" label="Left"/>
    <item id="centre" label="Centre"/>
  </comboBox>
  <spinBox id="copies" label="Copies" min="1" max="10" step="4" value="1"
           onChange="CopiesChanged"/>
  <fontComboBox id="face" label="Font" text="Arial" onChange="FaceChanged"/>
</group>
```

| Kind | XML input | Committed value |
| --- | --- | --- |
| `editBox` | `text`, `maxLength`, `getText` | Single-line Unicode text; can be empty. |
| `comboBox` | `editable` (default true), `text` **or** `selectedId`, `maxLength`, `getText`, static or owner-supplied items | Free text is unbound, even if it equals an item label. Only choosing an actual item binds its stable ID. A list-only Combo accepts choices, never arbitrary text. Empty runtime lists do not select a phantom first item. |
| `spinBox` | `min`, `max`, `step`, `value`, `getValue` | Signed 32-bit integer, in range and on the grid starting at `min`. The exact `max` is also allowed if the last interval is short. For the example: 1, 5, 9, 10. |
| `fontComboBox` | `text`, `maxLength`, `getText` | Canonical name of a locally registered private or installed system family; no installation or OS setting changes. |

All four accept `width` (24–2048 DIP, default 120), `onChange` and the shared control metadata. A text field's `maxLength` is 1–4096 Unicode scalar values (default 256), not UTF-8 bytes or UTF-16 code units. Line breaks, Unicode line/paragraph separators and control characters are rejected. The whole model is limited to 1 MiB of committed editor text in UTF-8. Spin accepts an optional ASCII sign and ASCII decimal digits; no thousands separators, locale-dependent decimal point, exponential notation, rounding or clamping. A partial minus sign is a draft, not a value.

## Owner updates and user events

Use the existing atomic Ribbon patch API. XML uses camelCase; JSON patches and snapshots use snake_case. For example:

```json
{"controls":[{"id":"caption","text":"New caption","max_length":80},
             {"id":"align","selected_id":"left"},
             {"id":"copies","min":1,"max":20,"step":1,"value":7}]}
```

Every enabled, visible Combo item must be a legal single-line value for that field's `max_length`, even when no item is selected. XML import and owner updates validate the final list and limit together: impossible choices reject the whole transaction, never truncate a label. Hidden or disabled rows may retain longer labels under the ordinary item metadata limits. Making such a row both visible and enabled must also supply a suitable limit or shorter label. This rule is specific to Combo items, not the shared font inventory.

Changing Combo items retains an existing selection by **ID**, not label or index. A bound label rename updates the displayed text; removing, disabling or hiding its item clears selection and text. An unbound editable value survives a list refresh. Specifying a missing, hidden or disabled item fails the whole patch. `selected_id:null` or `selected_index:null` clears the binding. Use at most one of `text`, `selected_id` and `selected_index` per control update. Clear or bind a nonempty free value in the same patch when changing the Combo to list-only. In a snapshot, read the stable ID via `items[selected_index].id` when `selected_index` is non-null.

Draft text, undo/caret, filter queries and IME preedit are local to the window. An IME candidate Enter is not a Ribbon commit. Enter on a completed valid draft, selecting a choice, spin stepping, or leaving a valid changed field produces one `ribbon_change` with `phase:"commit"`. Invalid Enter does not publish; invalid blur restores the committed value. Escape dismisses composition/options before cancelling an outstanding draft. KeyTips focus the editor instead of executing a command. An owner update that supersedes the captured revision, a reimport, or a now-inactive editor cannot publish a stale draft.

Each changed event contains the committed `generation`, `revision`, `id`, `kind`, `tag`, `callback` and `on_change`. String kinds supply `text`; a Combo also supplies `item_id` and `selected_index` (null when unbound); a font supplies `font_source`; a spin supplies the numeric `value`. Owner patches, duplicate commits, cancelled drafts and invalid values do not echo user events. Invoke owner handlers on the normal callback route, not from rendering. A valid blur followed by a click on a command is ordered change, then action. If the change handler reloads the document, opens a modal, or invalidates the target, the stale action is not executed.

## Font discovery and limits

A Ribbon containing a Font Combo takes one immutable snapshot of Rune's available family names. Register private fonts **before** import. The root `font_families` list is sorted case-insensitively; `font_sources` maps each canonical name to `"private"` or `"system"`. A registered private family wins a name collision. The selected control supplies `font_available` and `font_source`. A given field can choose only names within its own scalar limit; this does not remove families from the shared catalogue. Reducing the limit below the current name requires clearing or replacing the value in the same patch. If an imported file specifies a family absent on this computer, its original name is retained, flagged unavailable and never silently substituted. New nonempty choices or owner assignments must resolve locally; an empty string explicitly clears the field.

This version does not paginate font families. More than **4096** distinct selectable family names, or more than **1 MiB** of canonical name bytes, rejects the whole *new* Font Combo import with `OUT_OF_RANGE`; it does not truncate choices or replace a previously published Ribbon. A Ribbon with no Font Combo never enumerates system fonts. Reimport to take a new inventory after changing available private fonts.
