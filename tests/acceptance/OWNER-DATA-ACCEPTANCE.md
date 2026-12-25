# Owner data acceptance checks

Use a native library built with the same SDK contract as the source and
headers. These checks use only disposable synthetic sources and do not open
the real application or perform business operations.

## External C11

From the SDK source root on Linux x86-64:

```sh
mkdir -p .tmp/owner-data-check
cc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude -Iexamples/c \
  tests/acceptance/owner_data68_external_c11.c examples/c/rune_loader.c \
  -ldl -o .tmp/owner-data-check/owner-data-c
.tmp/owner-data-check/owner-data-c "$PWD/bin/linux-x64/librune_bridge.so"
```

On Windows x64, build those same two C files with the x64 MSVC compiler,
`/std:c11 /W4 /WX /MT`, and the `include` and `examples/c` include paths;
pass the absolute matched `rune_bridge.dll` path as the sole argument. The
C fixture checks passive tree publication, portable owner editor model,
exact output boundaries and no source callbacks. Windows also checks
bounded read-only window staging; Linux requires the explicit unsupported
window response without mutation.

## Typed Pascal

Build the adjacent Win64 Delphi projects in Release and use the absolute
matched library through `RUNE_BRIDGE_LIB_PATH`:

- `RuneOwnerWindowHeadlessTests --linked`: exact read-only window admission,
  source permission and lifetime fences. This is headless, not physical input.
- `RuneTreeControllerTests`: current exact passive outline, page cancellation,
  generation-width boundary and no stale source work.
- `RuneOwnerEditorBindingCompileProbe`: actual VCL adapter types only; no form,
  native keyboard input or business operation is performed.
- `RuneTableCellModelTests`: structural Unicode/blank/accessibility model,
  no native host or GUI.

Build `examples/pascal/RuneOwnerDataModelExample` in Delphi or FPC, then
run it with the absolute `Layout.json` path as its sole argument. It should
report two passive outline occurrences and the dependent editor model `SEED`.
See its [portable build instructions](../../examples/pascal/RuneOwnerDataModelExample/README.md).
The [VCL owner window example](../../examples/pascal/RuneOwnerWindowExample/README.md)
can be compiled separately; an actual interactive run is a separate GUI check.

On FPC Linux the actual portable tree controller test can be built using
`fpc -B -uUSER_DEFINES_INC -O2 -Fu./delphi -Fi./delphi` with separate `-FU`
and `-FE` output directories. Run it with the matched Linux shared library.
Do not run the Windows-only VCL native provider cases on Linux.
