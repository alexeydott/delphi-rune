# Source-owned column settings example

This finite Win64 VCL example has a separate header document and a body
table. Four in-memory columns are eligible; two are initially visible.
The source owns three rows, stable column/row keys, actual typed criteria,
option selections, sorting and default settings. Two captions deliberately
match. No database or application data is needed.

The ordinary settings companion is unchanged by default. This sample opts
into its collapsed toolbar: Columns 2/4 is the only initial header action;
the full-width table occupies the remaining area. Expand to inspect the real
stock checkbox/edit/button controls, then collapse without applying a source
action. The owner adapter is responsible for real native input, current Drawn
and independent body/header readiness, not Rune-invented authority.

## Build on Windows

Open `RuneHeaderCompanionExample.dproj` in RAD Studio, select Win64 Release,
and build. Use the native library from exactly the same SDK as the Pascal
units and includes (the product version alone does not identify the ABI).
The project writes local output to `.tmp/owner-header-example/win64` under
the source/SDK root by default. Pass the **absolute** matching DLL filename:

```powershell
& .\.tmp\owner-header-example\win64\RuneHeaderCompanionExample.exe 'C:\path\to\matched\sdk\bin\win64\rune_bridge.dll'
```

The example never falls back to a different installed DLL. The source root
can use its matching local development build instead. The native body is
read-only; column criteria and presentation operations are routed to the
actual in-memory owner. No source SQL, cursor movement, database changes or
legacy hidden control is used.

The sample includes a deliberately test-only configuration and a shared
assertion unit. For ordinary application integration you do not enable
`RUNE_HEADER_COMPANION_SELFTEST` or expose a test-mode witness. Implement
your actual provider and same-authority owner callbacks as described in
[the column companion guide](../../../docs/OWNER-HEADER.md). Keep the body
input disarmed across pane placement until actual new header and body Drawn
are independently verified. Do not reuse a test fixture's data, fixed
window size or authority policy as production permissions.

## Pure regression mode

For an independent pure check of the same neutral fixture, pass a fresh
absolute report filename in a directory that already exists:

```powershell
& .\.tmp\owner-header-example\win64\RuneHeaderCompanionExample.exe --pure-selftest 'C:\path\to\new-test-report.txt'
```

This mode runs the 75 model, 24 pane and 17 edit-decoder assertions without
loading a native bridge or creating a form. It rejects an existing report
filename. The regular visible startup also checks its fixture assertions;
that is not another physical layout test.

The original model tests and pane/decoder tests are available in the source
checkout as separate console projects:

- [Model checks](../../../tests/acceptance/RuneTableHeaderModelTests.dpr), using
  the same shared fixture assertion unit.
- [Pane and decoder checks](../../../tests/acceptance/RuneHeaderPaneTests.dpr).

The development Win64 pure run passed the exact tests. The visible neutral
fixture compiled, but a real accepted physical expand/collapse sequence is
not yet established. The source/model and test-only programmatic semantics
must not be treated as physical desktop parity. On Linux the stock model
and controller are written using portable Pascal; actual native companion
and current full pure test validation remain separate toolkit/compiler
gates, not asserted by this Windows example.
