#!/usr/bin/env bash
# Build the optional real Lazarus/GTK2 X11 demo. Never downloads or builds Rust.
set -euo pipefail
usage() {
  cat <<'HELP'
Usage: bash build-hybrid-lcl.sh [--with-input-test] [--projection]
  --projection also builds the compatible LFM projection demo.
  --with-input-test builds acceptance-only X11 input, visibility and controller fixtures under UNIT_DIR/input-test.
Optional environment:
  FPC             Free Pascal compiler executable (default: fpc).
  LAZARUS_DIR     Lazarus tree with lcl/units/x86_64-linux/gtk2/interfaces.ppu.
  FPC_UNITS_DIR   Additional x86_64-linux unit root (for an isolated FPC install).
  LCL_SDK_ROOT    Optional extracted SDK; defaults to the Linux cache subdirectory lcl-sdk.
  OUT_DIR         Destination for RuneHybridLcl (default: build/linux-x64).
  UNIT_DIR        Intermediate .ppu/.o directory (default: target/hybrid-lcl/<FPC version>).
  RUNE_BRIDGE_LIB_PATH  Absolute path to the matching SDK .so when starting the program.
Requires LCL base and GTK2 widgetset units built by the same FPC version, native GTK2
libraries, X11, and a graphics adapter compatible with Rune's embedded desktop layer
at runtime. This does not add GTK2 as a dependency of build-linux.sh.
HELP
}
if [[ ${1:-} == --help && $# -eq 1 ]]; then usage; exit; fi
with_input=false
with_projection=false
for arg in "$@"; do
  case $arg in
    --with-input-test) $with_input && { usage >&2; exit 2; }; with_input=true ;;
    --projection) $with_projection && { usage >&2; exit 2; }; with_projection=true ;;
    *) usage >&2; exit 2 ;;
  esac
done
r=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
fpc=${FPC:-fpc}
command -v -- "$fpc" >/dev/null || { echo "Free Pascal compiler not found: $fpc" >&2; exit 2; }
target=$("$fpc" -iTP)-$("$fpc" -iTO)
[[ $target == x86_64-linux ]] || { echo "Supported target: x86_64-linux (got $target)" >&2; exit 2; }
version=$("$fpc" -iV)
laz=${LAZARUS_DIR:-}
sdk=${LCL_SDK_ROOT:-"${RUNE_LINUX_CACHE:-$r/target/linux}/lcl-sdk"}
sdk_found=false
if [[ -z $laz ]]; then
  candidates=(/usr/lib/lazarus/default)
  if command -v lazbuild >/dev/null; then candidates+=("$(dirname "$(realpath "$(command -v lazbuild)")")"); fi
  for candidate in /usr/lib/lazarus/* /usr/local/lib/lazarus/*; do candidates+=("$candidate"); done
  for candidate in "$sdk"/usr/lib/lazarus/*; do candidates+=("$candidate"); done
  for candidate in "${candidates[@]}"; do
    if [[ -f $candidate/lcl/units/$target/gtk2/interfaces.ppu ]]; then
      laz=$candidate
      if [[ $candidate == "$sdk"/usr/lib/lazarus/* ]]; then sdk_found=true; fi
      break
    fi
  done
fi
[[ -n $laz && -f $laz/lcl/units/$target/gtk2/interfaces.ppu && -f $laz/lcl/units/$target/forms.ppu ]] || {
  echo "Missing Lazarus LCL GTK2 compiler units: install matching units or set LAZARUS_DIR." >&2; exit 2; }
laz=$(cd -- "$laz" && pwd -P)
out=${OUT_DIR:-"$r/build/linux-x64"}; obj=${UNIT_DIR:-"$r/target/hybrid-lcl/$version"}
mkdir -p -- "$out" "$obj"
out=$(cd "$out" && pwd -P); obj=$(cd "$obj" && pwd -P)
args=("-Fu$laz/lcl/units/$target/gtk2" "-Fu$laz/lcl/units/$target" "-Fu$laz/components/lazutils/lib/$target")
[[ ! -d "$laz/packager/units/$target" ]] || args+=("-Fu$laz/packager/units/$target")
# Units from an extracted SDK must match the installed FPC version.
if "$sdk_found" && [[ -z ${FPC_UNITS_DIR:-} ]]; then
  for units in "$sdk"/usr/lib/*/fpc/"$version"/units/"$target"; do
    [[ ! -d $units ]] || { FPC_UNITS_DIR=$units; break; }
  done
fi
if [[ -n ${FPC_UNITS_DIR:-} ]]; then
  [[ -d $FPC_UNITS_DIR ]] || { echo "Invalid FPC_UNITS_DIR: $FPC_UNITS_DIR" >&2; exit 2; }
  for d in "$FPC_UNITS_DIR"/*; do [[ ! -d $d ]] || args+=("-Fu$d"); done
fi
"$fpc" -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$out" "${args[@]}" \
  "-Fu$r/delphi" "-Fu$r/examples/pascal/shared" "$r/examples/pascal/RuneHybridLcl/RuneHybridLcl.lpr"
echo "Built $out/RuneHybridLcl. Run under X11 with the matching librune_bridge.so."

if "$with_projection"; then
  "$fpc" -B -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$out" "${args[@]}" \
    "-Fu$r/delphi" "$r/examples/pascal/RuneProjectionLcl/RuneProjectionLcl.lpr"
  echo "Built $out/RuneProjectionLcl."
fi

if "$with_input"; then
  mkdir -p -- "$obj/input-test"
  "$fpc" -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "$r/tests/acceptance/RuneHybridLclInput.lpr"
  "$fpc" -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "-Fu$r/examples/pascal/shared" "$r/tests/acceptance/RuneHybridLclVisibility.lpr"
  echo "Built acceptance-only fixture: $obj/input-test/RuneHybridLclInput"
  "$fpc" -B -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "$r/tests/acceptance/controller/lcl/RuneControllerLclProbe.lpr"
  "$fpc" -B -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "$r/examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr"
  "$fpc" -B -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "$r/tests/acceptance/projection/lcl/ProjectionLclLayout.lpr"
  "$fpc" -B -Mobjfpc -dLCL -dLCLgtk2 -O2 -Xs "-FU$obj" "-FE$obj/input-test" "${args[@]}" \
    "-Fu$r/delphi" "$r/tests/acceptance/projection/lcl/ProjectionLclInteractions.lpr"
fi
