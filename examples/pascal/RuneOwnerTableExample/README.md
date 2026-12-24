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
