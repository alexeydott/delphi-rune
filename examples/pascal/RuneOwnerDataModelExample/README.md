# Owner model example (Delphi / FPC)

Build the adjacent RAD Studio Win64 project and run it with the absolute path
to `Layout.json` as its sole argument, using `RUNE_BRIDGE_LIB_PATH` to select
the matched SDK. The program installs and reads a passive two-occurrence
outline and an exact two-field editor model. It has no native input or source
effect. The model APIs are portable; the native focused editor provider is Win64 VCL only.

For FPC on Linux x86-64, from the SDK root, with an installed FPC and the
matching shared library:

```sh
mkdir -p .tmp/owner-data-model/dcu
fpc -Mdelphiunicode -Fu./delphi -FU.tmp/owner-data-model/dcu -FE.tmp/owner-data-model examples/pascal/RuneOwnerDataModelExample/RuneOwnerDataModelExample.dpr
RUNE_BRIDGE_LIB_PATH="$PWD/bin/linux-x64/librune_bridge.so" .tmp/owner-data-model/RuneOwnerDataModelExample "$PWD/examples/pascal/RuneOwnerDataModelExample/Layout.json"
```

Run only after a successful compile. See [Owner tree](../../../docs/OWNER-TREE.md)
and [Owner editor](../../../docs/OWNER-EDITOR.md).
