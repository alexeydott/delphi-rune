# Wave4 independent acceptance: ordinary Rune controls in Field Atlas

## Verified starting points

- Bridge baseline: a9efad6c8411403c164d87672855afff34507447 (accepted Atlas).
- Exact on-disk Rune dependency: d2cf2fd99fc7b7307d5809ee8af0edaabce84461. The
  Cargo manifest enables Kit extra widgets, table, shell layout and menus. That
  exposes possible building blocks, **not** Bridge/Delphi support or GUI passes.
- The previous Atlas receipts in build/bridge-audit/atlas-redesign-0571-native
  prove the old exact release only. Keep the existing independent data/PNG,
  keyboard, resize, OLE, view and clear/rollback oracles.
- Retail entry: real packaged RuneGuiDemo.exe, top «Возможности» → «Рабочий
  лист» → «Экспедиция» (TabFieldLab). Lab IDs start with lab; use authored IDs
  and exact labels, not guessed legacy coordinates. Tests must not change its
  packaged assets. Instrumented Delphi/FPC and X11 receipts are distinct.

## Pinned implementation inventory

Paths in this table are under the pinned Rune crates directory. A native Kit
component does not by itself establish the Bridge's validation, ownership,
timing or lifecycle policy.

| Control | Specific Kit foundation | Independent requirement |
| --- | --- | --- |
| Link | rune-kit-core/src/controls/link.rs | Real hyperlink role, visible underline/focus; one owner activation via real click and keyboard. Kit href alone can launch a URL: Bridge href is inert callback metadata, no shell/browser/network or stale activation. Disabled/hidden controls do not act. |
| Badge, Divider | rune-kit-core/src/containers/badge.rs | Actual status/symbol and thin horizontal/vertical separator. Static, not focusable/pressable; no duplicate caption or hotkey. Dark, Light, System and parent disabled states must not double-dim. Preserve primary text contrast. |
| Card | rune-kit-core/src/containers/card.rs | Actual grouped content, padding and state; a child action or edit is still usable in the right owner scope after resize/theme. Do not substitute a border or a static screenshot. Hide/disable card blocks descendants but not siblings. |
| Accordion | rune-kit-core/src/containers/accordion.rs | Native expandable header and real body child. Keyboard commitment, truthful expanded state, collapsed child not focusable/dispatchable. Owner reorder/replace must not route an old pending action to another section. |
| SegmentedControl | rune-kit-core/src/controls/segmented.rs | Real roving radio or tab semantics as declared. Stable authored keys even with same labels, not array index identity. Arrow follows focus per frozen contract; disabled/hidden targets skipped, no event when unchanged. |
| Spinner, Loader, Skeleton | rune-kit-core/src/feedback.rs | Distinct dot/ring/skeleton visuals and applicable status semantics, not faux percent or identical placeholders. Normal motion progresses; hidden, collapsed, inactive, minimized and nonessential reduced-motion cases do not sustain animation wakes. |
| ProgressCircle | rune-kit-core/src/feedback.rs | Actual circular determinate arc at zero/quarter/half/full and consistent accessible value; passive. Reject non-finite/out-of-domain data before display; no indeterminate activity mislabeled as percent. |
| DateRange | rune-kit-core/src/controls/date_picker/mod.rs + rune-headless/src/date_time/range.rs | Native CalendarRangeState: first anchor and hover/focus remain transient; second actual day emits one inclusive ordered range. The Kit normalizes reversed UI picks, but owner reversed input is rejected. Same-day, leap, inclusive bound, cancel, clear and individual invalid/partial fields covered. |
| Time, DateTime | rune-kit-core/src/controls/time_field/{mod.rs,date_time.rs} + rune-headless/src/date_time/value.rs | Real segmented fields, explicit optional clear; canonical seconds precision and complete date-time. Draft vs committed values remain distinct. No hidden locale/zone/DST conversion or permissive parsing into a different value. |
| HoverCard | rune-kit-core/src/overlays/hover_card.rs and rune-headless/src/tooltip.rs | Rich anchored child content, timed actual pointer/focus appearance and departure. Brief enter/leave before delay never opens. Hidden/deleted/rebound trigger or modal entry cancels delayed work. Near viewport edges stays in bounds, Escape does not leave a ghost card. |
| Drawer | rune-kit-core/src/overlays/drawer.rs | Real side-mounted modal panel and native content/focus, not a notification. First Escape/explicit close restores original trigger, outside policy prevents background interactions. |
| Sheet | rune-kit-core/src/overlays/sheet.rs | Real bottom panel including desktop (Kit default Desktop Dialog is not sufficient). Meaningful frame/geometry, actual children and overlay state. Same modal/focus and owner closure protections as Drawer. |

## Gates prior to GO

**W4-01 transport, Win64 and Linux.** Verify the shipped module actually
implements the paired control v1 GET/PATCH. A widget is a node whose kind is
widget, with a typed widget member. GET returns id, type, generation and
revision; PATCH CAS includes *both* values. Successful changed update,
same-value no-op, unknown reference, stale revision, replaced generation,
malformed JSON, wrong kind/field, and overflow all receive their precise
documented statuses. Rejection leaves an exact before-value across targets
and in a first subsequent legitimate update. On failure verify bytes/witness
where relevant; negative count is not total cases. Owner changes have zero
callbacks. Never simulate a user callback using an owner patch.

**W4-02 typed consumers.** Real Delphi RAD Win64 and FPC Win64/Linux against
exact package pair, including the stock linked API shape, optional export
detection if unsupported, strict Unicode/ISO round trips, version scope, and
reentrant observation/optional approved owner patch. Record actual changed
state before callback, one callback per user commit and no echo/event from
clear of already empty state. A legacy DLL failure cannot satisfy new tests.

**W4-03 stock Win64 visuals and interaction.** Target only spawned,
PID-verified native Rune HWND on its own private desktop. Use authored IDs,
actual accessibility roles/values/bounds, and settled input geometry. Check
one readable event/state after a single click/keydown, not repeated input.
Compare actual cropped paint/control geometry in wide and compact layouts,
plus all requested themes. Date/time keyboard proves Rune routing, not OS IME
unless separately exercised. Some background UIA providers omit focus; use
the actual follow-up Enter action to distinguish focus restoration.

**W4-04 timer and X11 behaviour.** Real pointer trajectories and stationary
timing (not inactive Win32 PostMessage). Check short enter+leave, visible
dwell, child traverse, Escape, resize, switching anchor, modal competition,
and owner deleting/hiding while timer armed. Runtime next_wake/animation
deadlines or exact traced/native draw samples must accompany quiescence:
identical screenshots alone cannot show work stopped. Use a matched ordinary
window/minimized control. Theme change may trigger one paint; distinguish
settling from sustained idle. Prefer logical component timing plus one actual
native window probe, not broad throughput claims.

**W4-05 dates as data, not text.** Use 2024-02-29 and non-leap 2023-02-29,
1900 and 2000, same-day and actual reverse UI pick, inclusive limits and
one-day-outside failures, partial-null rejection; both-null explicit clear.
Canonical HH:mm:ss and YYYY-MM-DDTHH:mm:ss only at the API boundary, no UTC
suffix or offset. Reject 24:00:00 and leap seconds. Include 00:00:00,
23:59:59 and a datetime during a local DST-gap to prove it is simply civil
time, not a host_timezone operation. A draft hidden/superseded before commit
never overwrites current owner state.

**W4-06 modal safety.** Test actual side vs bottom geometry, inside controls,
outside blocked pointer/key/scroll/shortcut, one close with precise reason,
return to trigger and Tab/Enter routing. Owner hide/page exit or reload
prunes silently and cannot resurrect the overlay behind Backstage. At small
sizes all relevant close/actions remain reachable. Verify existing Tooltip,
Popover/Toast/Modal and File still use their own scopes.

**W4-07 retained Atlas regression.** Brief actual prior document dialog
cancel with unchanged selection/draft, old worksheet links, section navigation
and real legacy view. New controls must be user-visible in the executable
with actual state, not just ABI fixture controls. Preserve detailed previous
receipt (six image sources, native date input, file failures and roundtrip,
layout at 640×420, selected-card contrast and true OLE) and selectively rerun
affected gates, not count those historical receipts as current passes.

Record exact native hashes and geometry/DPI, source revision, UI entry,
callback/returned state, compact receipt and notable before/after screenshots.
Record missing platform capabilities or untested optional paths explicitly;
no fabricated pass from a build, tool connection, fixture, label, repaint
estimate or a test-double callback.

## Reproduce the independent checks

Use a fresh project-local output directory for each run. Both scripts fail
on a binary hash mismatch before invoking the relevant app/API.

```text
python -B tests/acceptance/verify_controls_wave4.py --bridge <exact-DLL-or-SO> --bridge-sha <sha256> --out <new-directory>
python -B tests/acceptance/gui_controls_wave4_win64.py --exe <packaged-RuneGuiDemo.exe> --exe-sha <sha256> --dll-sha <sha256> --xml-sha <sha256> --out <new-directory> --expect-dpi 144
```

The portable validator exercises a shared Ribbon + standalone-control FIFO,
zero echo, and actual headless three-theme paint without claiming native
input. CI runs it against the release library without an extra build.
On Windows `--only` separates `controls`, `civil`, `hover`, `modal` and
`legacy`; `modal-smoke` rechecks Drawer without repeating the full plan
and Sheet interaction. Raw UIA and actual PrintWindow pixels are from the
same owned HWND. The native script scrolls the authored row into the live
viewport, waits for modal entry to settle, and does not send an extra
gesture to make a pending popup repaint. Programmatic HWND keyboard
routing is not system IME or proof of a physical stationary pointer.
