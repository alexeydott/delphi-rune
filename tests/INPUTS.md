# Input gallery: FMX designer, Rune view

The **Field Atlas → Features → Worksheet → Input** page is made of stock FMX components. Open `examples/pascal/RuneGuiDemo/RuneInputGallery.fmx` in the Delphi designer. The window you interact with is a Rune window, not the hidden FMX blueprint. The separate status line is written by Delphi on accepted user changes. Reset writes the values back through the bridge without raising synthetic change events.

| FMX source | Rune control | Committed `change` payload |
| --- | --- | --- |
| `TMemo` | TextArea, Return inserts a newline; read-only memos still allow selection | existing edit protocol: text, caret, revision |
| horizontal `TTrackBar` | slider | `{"value":42}` |
| `TLayout` + two horizontal `TTrackBar`, then `ConfigureRuneRange` | two-handle range slider | `{"low":20,"high":75}` |
| `TLayout` + `TRadioButton`, then `ConfigureRuneRadio` | one radio group | `{"selected":"stable-key"}` |
| `TSwitch` | binary switch | `{"checked":true}` |
| `TComboBox` | dropdown with a search field and keyboard selection | `{"selected":"stable-key"}` |
| `TNumberBox` | editable number and stepper | `{"value":3}` |
| `TDateEdit` | segmented date input and calendar | `{"value":"2026-12-21"}` or `{"value":null}` |
| `TColorPanel` | HSV picker and exact Hex/RGB input | `{"value":"#4c9ca6"}` |

A single-line FMX TEdit.MaxLength is a limit in UTF-16 code units (an emoji such as 😀 uses two); 0 or an omitted max_length means unlimited. Rune fits keyboard input, paste and IME commits without splitting a grapheme. Caret offsets in bridge events remain Unicode scalars, not UTF-16 offsets. For a direct snapshot, local edit injection or exact programmatic write, over-budget text is rejected atomically with RUNE_BAD_RANGE (-6), not silently shortened. A stale non-forced correction remains stale before content validation.

Limits are not exported for TMemo: its Windows line and paste paths count CRLF differently from Rune's LF text. For example, with MaxLength=3, validate a pasted two-line value such as a newline followed by abc in the authoritative Delphi model instead of relying on Rune. FMX FilterChar and CharCase are not ported; apply application-specific validation in Delphi.

A protected/password input is not supported. The Delphi exporter rejects an FMX edit with `Password=True` before serializing its content; direct JSON with `password:true` is rejected too. Do not send secrets as ordinary edit text. For `TNumberBox` and `TDateEdit`, `ReadOnly=True` still allows Delphi to set the value but prevents user changes through the editor, stepper, or calendar.

A stock FMX `TNumberBox` defaults to whole numbers. For `ValueType=Integer` the adapter emits `integer:true`, requires a whole initial value and horizontal increment, and restricts user commits and patches to integers within the configured range. The lower and upper selectable integers are the ceiling and floor of the bounds. A fractional integer-field draft (such as 2.5), an invalid spelling or an out-of-range value is marked invalid on Enter or on leaving the field; the draft remains visible and the previous integer stays active in Delphi. Correct the text and commit a valid whole number. Escape abandons the invalid spelling without publishing a change; while focused Rune may show the last valid numeric prefix typed, not the previously accepted Delphi value. This intentionally rejects fractional commits rather than choosing a Rune or Delphi tie-rounding rule; the bridge does not mimic FMX's per-keystroke filter. Set `ValueType=Float` to allow decimal input. Existing direct JSON with no `integer` flag remains decimal; step is an increment, not a requirement that every typed value lie on the step grid. This does not claim locale-specific digit or decimal-format parity with FMX.

Range endpoints must use the same domain and frequency; low precedes high amongst the layout's stored children. A choice item may have a duplicate visible caption but must have a unique stable key. Set the FMX component name for a durable key; unnamed options use their zero-based index and should not be reordered without reloading. Hidden options are omitted. A hidden selection becomes empty; keys of other options do not change when items are hidden. A user cannot select a disabled option. A repeated pointer-release sample with the same normalized value is not a second change event. `ConfigureRuneSearch` supplies optional translatable empty, search, and no-match prompts without replacing `TagString`. For accessible field names, use the FMX control’s `Hint`. Dates are calendar dates, not timestamps; RGB does not carry an alpha channel.

`RuneInputs.pas` provides typed `SetRuneInputNumber/Range/Choice/Checked/Date/Color` procedures. Non-Delphi clients can use `rune_bridge_patch_input` with the same value-object schema. Invalid shapes, choices, ranges, and dates are rejected before applying a change. Ordinary text edits (including the memo) continue to use `patch_edit`. Build the Delphi executable and the matching DLL together: the additional ABI export is required.

## Reproduce the Win64 window check

From this checkout, with a matching `rune_bridge.dll` next to the executable:

```powershell
py -3.12 -B tests/acceptance/input_gallery_native.py build/win64/RuneGuiDemo.exe
```

This opens the actual executable on a private Windows desktop. It drives the widgets with mouse and keyboard messages and checks a change to the **Delphi status line**, not just a focus outline. Screenshots and `report.json` are written below `target/atlas-acceptance`. The two optional coordinate arguments support isolated presenter builds; the default is the shipped navigation. Rust tests separately exercise typed payload validation, atomic range replacement, stale events, hidden/disabled inputs, and read-only text. Neither procedure installs a package or moves the user's cursor.
