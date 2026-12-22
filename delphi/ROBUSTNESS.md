# Delphi bridge robustness notes

The Win64 ABI continues to return integer codes. These notes describe the
Delphi wrappers and the reproducible local tests, not changes to that ABI.

- `CheckRune` makes native failure categories catchable and retains the exact
  operation and status. Delphi/Rust buffer contract errors are separate. The
  edit helper bounds retries and allocation and checks the byte count, NUL
  terminator and UTF-8 before decoding. Status 1 and status 2 are normal
  informational results when the caller uses the raw ABI.
- `TRuneDispatcher.Dispatch` reports a routed-handler failure as
  `ERuneDispatchError`, with the original exception class and message, and
  bridge operation/status when applicable. The C callback captures the first
  failure for `CheckCallbackError`; it does not retain an exception from the
  foreign call or permit unwinding into Rust, even if recording details fails.
- Registry pairs use case-folded components and exact equality, not the user
  locale's Delphi linguistic comparer. This is an alias policy in Delphi. The
  JSON and C ABI retain the original spelling, and Rust target lookup remains
  exact. No identical Unicode folding behavior across runtimes is asserted.
- A live control lookup fails closed on duplicate IDs. Extended RTTI is
  selected on the nearest declaring type; ambiguous eligible overloads are
  rejected rather than invoked arbitrarily. Ineligible parameter lists fall
  back to OnClick when applicable. The fallback rechecks the control and its
  authored parents, so a delayed native press cannot click something that
  Delphi has already hidden or disabled. A hidden blueprint form and the
  non-persisted FMX content wrapper of an inactive tab do not suppress a
  click from the active native Rune page.
- A lazy-loaded bridge is pinned to the physical loaded file for the life of
  the process. Replacing a shared library at the same path does not change
  an existing mapping. An explicit load of the replacement is rejected;
  restart to use it. The native loader acceptance matrix checks the normal
  Windows deployment paths and atomic same-path replacement on Linux.
- Native event and close-query callbacks use the same synchronous guard.
  Destroy the native host only after its window returns and callbacks are
  complete. The model queue wakes the GUI on terminal worker failure; unchanged
  idempotent text/visibility/availability updates avoid redundant view refreshes.
- FMX snapshots reject depth beyond the supported JSON nesting budget and
  non-finite layout values. Blank list items and UTF-8 text are supported and
  covered by the real serializer/bridge round-trip.

## Reproduce

From the repository root run `./build-win64.ps1 -Gui -Robustness`. To replay
another seed, add `-RobustnessSeed '$DECADE21'` or pass an unsigned decimal
32-bit value. The default is `$6C1D2026`.

[`tests/acceptance/RuneRobustnessTests.dpr`](../tests/acceptance/RuneRobustnessTests.dpr)
covers 64 status, 384 dispatcher, 512 ABI, and 128 real
FMX snapshot cases per seed, plus fixed contract regressions. Win64 Release built
by Delphi compiler MCP (RAD Studio 23.0) passed seeds `$6C1D2026`, `$00000000`,
and `$DECADE21` against the release DLL: 3,264 seeded cases in total. Tests use
valid in-process objects and buffers, malformed text/JSON, and no external
targets. They do not prove safety of arbitrary pointer misuse, allocation failure,
or concurrent destruction; the published ownership rules still apply. Native GUI
interaction and Autopilot are verified separately.
