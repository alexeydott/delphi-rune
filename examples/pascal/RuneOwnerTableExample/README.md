# Source-owned catalog example

Run the program without arguments to display a small interactive Rune table
whose source and all business logic are in Pascal. Two rows have the same title
but distinct stable keys; another uses exactly `High(UInt64)`. Select, sort,
resize columns and edit a title in the first column. An empty title is rejected.
Nothing accesses a database or the filesystem as an application data source.

Use a native library from the same SDK. The example includes a deterministic
`--selftest` mode for checking installed views, exact keys, an inert synthetic
selection receipt, and an explicit owner snapshot replacement without opening
a desktop window or issuing database operations.

## Windows / Delphi

Open `RuneOwnerTableExample.dproj` in RAD Studio, select Win64 Release and build.
Set `RUNE_BRIDGE_LIB_PATH` to a trusted absolute path to the matching
`rune_bridge.dll` or stage that DLL beside the executable.

## Linux / Free Pascal

From the source checkout or SDK root, with the matching library and FPC installed:

```sh
mkdir -p build/owner-table-units build/owner-table-example
fpc -B -Mdelphiunicode -Fudelphi -Fidelphi -FUbuild/owner-table-units \
    -FEbuild/owner-table-example examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dpr
RUNE_BRIDGE_LIB_PATH=/absolute/path/librune_bridge.so \
    build/owner-table-example/RuneOwnerTableExample --selftest
```

Remove `--selftest` for the interactive window. The executable and compiler
output are local build artifacts, not SDK sources. For the transaction and
event semantics see [Source-owned table](../../../docs/OWNER-TABLE.md).

## Separate draft-and-save workflow

Run with `--workflow` to use the same three in-memory catalog records through
a typed MVC/MVVM flow: enter a search, reverse visible order, select a stable
record key, edit its title as a local draft, then explicitly Save or Cancel.
The two Notebook rows deliberately have different keys. The veto buttons
exercise original application permission checks rather than view-side effects.
A draft, a selection, filtering and reordering are not repository commits.
Only the validated Save writes the exact selected source occurrence, once.

The view model's query and command bindings use `TRuneBindings`; the typed
`TRuneTableController` owns the table and detached readback. The application
business method contains the only in-memory source write. Adapt that method
to the application's transaction; do not replay it after an uncertain result.

`--business-selftest` is a separate deterministic regression using the real
native button event route and the same existing decoded table-proposal test
seam as `--selftest`. It asserts exact stable row identity across search and
reorder, no source commits for veto/cancel/draft, and one explicit fresh Save.
It does not exercise physical GUI input, source-owned cell claims, a database,
or a native modal dialog. Run the original `--selftest` unchanged as a control.
