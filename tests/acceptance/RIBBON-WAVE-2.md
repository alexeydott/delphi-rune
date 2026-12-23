# Ribbon Wave 2 acceptance

Reference source `0848884d0220` and the accepted Wave 1 bridge are baselines,
not evidence for the Wave 2 build. For every run, record the source/tree,
actual native library and consumer SHA-256, platform, DPI, renderer and seed
fixture. Keep real native events, renderer screenshots and host data assertions
separate. No test below is marked complete by this plan.

## Exact licensed MFC inventory

| Resource | Source command(s) | Expected projection |
| --- | --- | --- |
| BIM | `ID_COMBO_SEL_LEVEL` (32800) / `ID_COMBO_FLOOR` (32837) | Empty read-only list and empty editable floor field; width 63/120; no fabricated choices. |
| FBX | `ID_MY_COMBO_ENV_MAP_EFFECT_TYPE` (32789) / `ID_MY_COMBO_ANIM_TRACK` (32775) | Two read-only combos; four choices in the original Japanese resource, with the first item (meaning "None") selected by ID, and an empty track list. Both widths 108. |
| Gadgets, Groups → Manual | 32888 | Third plain edit, nested in the original group, width 65 and value `Edit`. Not on the Edit and Combo tab. |
| Gadgets, Edit and Combo → Standard and With Icons and Labels | 32909/32913; 32910/32914; 32911/32915 | Two standard text editors (90 DIP), two 0…99 spinners at 0 (90 DIP), two editable 74-DIP combos (21 authored items each, initial selection `Combo Box`). |
| Gadgets, Edit and Combo → Font | 32916 | Font picker, 108 DIP, authored `Arial`, zero invented static items; explicitly report source font constraints not implemented. |
| Tulip | None | No Wave 2 delta, including when published context tabs are visible. |

That is five original Edit controls (three text, two spin), seven original
Combo controls (six regular, one font), and 46 authored static combo choices.
Counts do not include the two context-conversion modes a second time.

## Required evidence

| Gate | Exact exercise | Refuses a false positive |
| --- | --- | --- |
| MFC-1 | Compiled Delphi/FPC converter, four originals × both context modes, source path/ID/card identity, all fields and item order, tested previous-file preservation. Load the converter outputs and sidecars into each actual native library. | Only designated Wave 1 and Wave 2 occurrences/metadata may differ from frozen original projection. Keep historical Wave 1 semantics, ordered unrelated report/XML, and unrelated selected-item sidecar entries. No placeholder, invented item, hidden loss of unsupported author metadata, or new upstream corpus edits. |
| ABI-1 | Exact Win64/FPC ELF; typed readback and owner patch, valid transaction then invalid mixed transaction, no-op/stale generation and revision, signed spin Int32 and irregular max, text scalar limits and strict widths. | Rejection must preserve the entire snapshot, committed value, revision and sibling controls. JSON float, wrong-kind properties, out-of-range spin and contradictory selection must not be coerced. |
| ABI-2 | Editable combo with duplicate visible labels but distinct IDs, disabled/hidden options, empty options, text equal to an option label; edit, choose, then refresh while selected. Font picker with real packaged `RuSignsFont Hybrid`, unavailable authored family, and a known installed family where present. | Static choice ID is not matching text; a free entry clears selection. Font inventory is separate from static items, bounded, and reports private/system origin; no font install, invented OS family or input setting change. |
| HWND-1 | Exact staged Win64 Gallery, original Gadgets Edit/Spin/Combo and known FBX read-only sample. Real HWND keys, clicks, owner typed trace/after-snapshot; Enter/no-op, Escape, valid/invalid blur, min/max/step, Tab order, option search/no-results, duplicate IDs and read-only no-free-input. | No callback on draft/filter/cancel/owner patch/repeated same selection. Exactly one changed commit with new revision and before-callback publication. Cannot prove user delivery through `rune_bridge_emit_test_event` or UI Automation `SetValue`. |
| HWND-2 | Start live draft, show/hide/disable/reimport or reentrant owner patch, navigate; test actual same-click text commit then Save, unless callback invalidates old button/model. Test selection/Cancel after resize and inside keyboard-open collapsed popup. | No stale event, lost click, duplicate commit, focus leakage or transient query committed before an option. KeyTips focus real editor (not a command surrogate), do not collide with existing KeyTips; Tab, Escape, popup arrows and owner edits work in narrow mode. |
| IME | Runtime-level Start/Preedit/Update/Finish/Cancel and native HWND Unicode combining/supplementary controls are separate. If a genuine OS input method is available on an authorized fixture desktop, witness changed preedit, IME candidate commitment, and a single later Ribbon Enter/blur commit. | `WM_CHAR`, paste, `SendInput` Unicode, or a fabricated `WM_IME_COMPOSITION` message does not prove a real OS composition. Report absence or isolation limitations explicitly. Never change OS input profiles or use the user's desktop without a separate approved step. |
| THEME/P2 | Actual Atlas `lstCards`, `alpine` (`Alpine dusk`), **Print ready** detail at 11 DIP, and a bare authored list fixture. Check selected and then unselected same detail through a real selection transfer. Use a local detail-only physical-pixel crop with measured background and substantive glyph ink; all of Dark, Light, and effective System. | Selected Dark must reach 4.5:1 (old 3.43:1 was `#B9C6D6` on `#2362BA`), selected Light must stay ≥4.5:1 (old 5.31:1), no change to selected fills; no title foreground, palette token alone, whole-screen contrast average, or isolated fringe pixel as a witness. |
| VIS-1 | Actual new controls wide/narrow/collapsed, explicit Light/Dark and System, keyboard focus/UIA, normal/disabled/hidden; same owned window on resize and choice. | Headless at 96 logical DIP is not real screen DPI. Contrast and focus results are scoped to collected physical DPI/backend, no assumed all-monitor or Linux equivalence. |
| REG-1 | Wave 1 typed state, already supported menu/split/slider/toggle, strict native representative old RibbonDemo/Gallery, and unchanged Atlas adjacent navigation. FPC on Xvfb where available. | Prove affected regression on the final DLL/ELF; reused unchanged inputs must be keyed by hash. Earlier source-family receipts may be labeled as baseline only. |

Win32 composition reference: [WM_IME_COMPOSITION](https://learn.microsoft.com/en-us/windows/win32/intl/wm-ime-composition) and [ImmGetCompositionStringW](https://learn.microsoft.com/en-us/windows/win32/api/immdev/nf-immdev-immgetcompositionstringw).
On the inactive test desktop, standard keyboard/Unicode witnesses can be
automated without switching the user's active input desktop. A test platform
without a genuine IME fixture must not imply a native IME pass.
