#!/usr/bin/env bash
# Compile only the independent Linux x86-64 GTK2 GUI consumer.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../../.." && pwd -P)
fpc=${FPC:-fpc}
target=$("$fpc" -iTP)-$("$fpc" -iTO)
[[ $target == x86_64-linux ]] || { echo "Linux x86-64 is required" >&2; exit 2; }
sdk=${LCL_SDK_ROOT:-"${RUNE_LINUX_CACHE:-$root/target/linux}/lcl-sdk"}
laz=${LAZARUS_DIR:-}
if [[ -z $laz ]]; then
  for d in /usr/lib/lazarus/default /usr/lib/lazarus/* "$sdk"/usr/lib/lazarus/*; do
    [[ ! -f $d/lcl/units/$target/gtk2/interfaces.ppu ]] || { laz=$d; break; }
  done
fi
[[ -n $laz && -f $laz/lcl/units/$target/gtk2/interfaces.ppu ]] ||
  { echo "Set LAZARUS_DIR to the matching Lazarus GTK2 compiler SDK" >&2; exit 2; }
out="$root/.tmp/mvvm-debt/gui/linux64"
mkdir -p -- "$out/units"
args=("-Fu$laz/lcl/units/$target/gtk2" "-Fu$laz/lcl/units/$target"
      "-Fu$laz/components/lazutils/lib/$target" "-Fu$laz/packager/units/$target")
if [[ $laz == "$sdk"/* ]]; then
  for d in "$sdk"/usr/lib/*/fpc/"$("$fpc" -iV)"/units/"$target"/*; do
    [[ ! -d $d ]] || args+=("-Fu$d")
  done
fi
"$fpc" -B -Mdelphi -O2 -dLCL -dLCLgtk2 "-FE$out" "-FU$out/units" "${args[@]}" \
  "-Fu$root/delphi" "$here/RuneMvvmDebtGuiLcl.lpr"
