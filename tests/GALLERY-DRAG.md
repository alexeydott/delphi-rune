# Field Atlas: internal drag and mouse input

On **Controls**, find the drag-and-drop and mouse section. It is at the
bottom; scroll the page if the window is short. Hold the card and drag it
to either zone. Rune paints a floating preview and the accepting zone is
highlighted. The gold marker records the last placement. An unsuccessful drag
does not move the marker. Esc cancels; the reset action clears both zones. The
two buttons for moving the card to zone A or B also work with Tab and Enter. No files are transferred
or written. This sandbox does not change the Atlas document.

The position readout shows the last observed client coordinates in device-
independent pixels (DIP), measured from the top left of the Rune client area.
The event line separately reports entry and leaving, press ownership, click,
hold and completion. At 150% display scaling, 300 physical client pixels are
200 DIP.

## Bridge contract

The Delphi Designer owns the frame geometry in `examples/pascal/RuneGuiDemo/RuneControlsView.fmx`.
Its class opts specific FMX controls into the exporter using exact
`TagString` values: `rune-fmx/pointer`, `rune-fmx/drag/<group>`,
`rune-fmx/drop/<group>`, and `rune-fmx/scroll-width` on a vertical
cross-axis-responsive scroll viewport. The corresponding optional wire keys are
`track_pointer`, `drag_group`, `drop_group`, and `stretch_scroll_width`.
Groups are case-sensitive 1–64 character ASCII identifiers (letters, digits,
dash, underscore, dot). Unmarked controls retain their old behavior. The
new options do not change any C exports.

All events go through the existing Rune callback, using the receiving control
ID and a UTF-8 JSON object. Coordinates are numbers in DIP: `x,y` are local to
that control and `window_x,window_y` are client-relative. `pressing` records
whether the pointer is pressed. A movement observer queues its latest point,
coalesced across frame ticks (32 ms interval), and flushes its last point before
leaving. The preview itself is Rune's non-interactive native overlay.

- Pointer monitor: `pointer_enter`, `pointer_move`, `pointer_leave`, and paired
  `pointer_down`/`pointer_end` for its own primary press. Try pressing the empty
  background of the drag card, then releasing outside it. A press on a nested
  button belongs to the button, not also to the card. A marked background is
  not a button or a keyboard Tab stop. See the press-ownership note below.
- Source: `pointer_down`, `pointer_end`, `drag_start`, `drag_end`.
  `pointer_end` means press ownership ended, not necessarily a button-up: it
  also fires when the drag takes over. `drag_end` reports `dropped`, `outside`,
  `escaped` or `cancelled`.
- Receiver: `drag_enter`, `drag_leave`, `drop`. Payloads identify the
  `source`; `point` contains coordinates when available. `drag_leave` has no
  point. Only matching groups in the same window and tree epoch may drop.

## Verification

```powershell
python -B tests/acceptance/gallery_drag_native.py build/win64/RuneGuiDemo.exe
```

The Win32 test sends mouse messages only to the new process's verified Rune HWND
on an inactive desktop. It covers negative branches without moving the system
cursor. Windows can send a real leave to that inactive window; the Rust
`actual_rune_drag_paints_preview_routes_coordinates_and_cleans_up` test exercises
the same Rust view and callbacks with Rune's runtime, including painted preview
movement, allowed/mismatched scopes, precise local/client coordinates, and Escape.
Neither test simulates external OS/file drag-and-drop.
