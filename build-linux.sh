#!/usr/bin/env bash
# Build the native Linux bridge and its Free Pascal demo; no WSL-specific API.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out="$root/build/linux-x64"
if [[ ${1-} == --help ]]; then
    printf 'Usage: bash build-linux.sh [--output-dir DIR | --verify-native-sources]\n'
    exit 0
fi
verify_sources=false
if [[ $# -eq 1 && $1 == --verify-native-sources ]]; then
    verify_sources=true
elif [[ $# -ne 0 ]]; then
    if [[ $# -ne 2 || $1 != --output-dir || -z $2 ]]; then
        printf 'Usage: bash build-linux.sh [--output-dir DIR | --verify-native-sources]\n' >&2
        exit 2
    fi
    out=$2
fi
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    printf 'The verified Linux build target is x86_64 (including WSL2).\n' >&2
    exit 1
fi
# WSL's non-login `wsl --exec` does not source $HOME/.cargo/env.
if ! command -v rustup >/dev/null 2>&1 && [[ -x ${HOME:-}/.cargo/bin/rustup ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi
tools=(rustup git python3)
if [[ $verify_sources == false ]]; then tools+=(fpc cc pkg-config); fi
for tool in "${tools[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'Missing %s; see Linux / Free Pascal prerequisites in README.md.\n' "$tool" >&2
        exit 1
    fi
done

python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' || {
    printf 'Python 3.11 or newer is required for locked native source verification.\n' >&2
    exit 1
}
cache="${RUNE_LINUX_CACHE:-$root/target/linux}"
mkdir -p -- "$cache"
cache=$(cd -- "$cache" && pwd)
if [[ $verify_sources == false ]]; then mkdir -p -- "$out"; out=$(cd -- "$out" && pwd); fi
export RUSTUP_HOME="$cache/rustup-home"
export CARGO_HOME="$cache/cargo-home"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$cache/cargo-target}"
export TMPDIR="$cache/tmp"
mkdir -p -- "$TMPDIR" "$CARGO_HOME"
if [[ $verify_sources == false ]]; then mkdir -p -- "$cache/fpc-stage/units"; fi

toolchain=1.99.1
if ! rustup run "$toolchain" cargo --version >/dev/null 2>&1; then
    rustup toolchain install "$toolchain" --profile minimal --no-self-update
fi
cd -- "$root"
# A raw Cargo invocation would select the original upstream MediaStream reader.
# Share CI's exact Git revision, reviewed patches, source-resolution and registry lock;
# use one dependency cache and accept only the library chosen by Cargo's JSON.
python3 -B "$root/tools/generate_sdk_contract.py" --check
python3 -B "$root/ci/atlas_assets.py"
args=(--cache "$cache")
if [[ $verify_sources == true ]]; then args+=(--resolve-only); fi
python3 -B "$root/ci/build_fpc_native.py" "${args[@]}"
if [[ $verify_sources == true ]]; then exit 0; fi

stage="$cache/fpc-stage"
# The default FPC build has no static link or rpath dependency on the bridge.
fpc -B -O2 "-Fu$root/delphi" "-Fu$root/delphi/demo/shared" "-FU$stage/units" "-FE$stage" \
    -orune-fpc-demo "$root/delphi/demo/RuneFpcDemo/RuneFpcDemo.lpr"

# Fresh output in a uniquely named file so a stale PNG cannot satisfy this run.
preview=$(mktemp "$stage/preview-XXXXXXXX")
abi_run=$(mktemp -d "$stage/abi-smoke-XXXXXXXX")
cleanup() {
    rm -f -- "$preview" "$abi_run/switch-before.png" "$abi_run/switch-after.png" "$abi_run/switch-after-rejected.png"
    rmdir -- "$abi_run" || true
}
trap cleanup EXIT
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-fpc-demo" --png "$preview"
test -s "$preview"

# Also call extended ABI entries from FPC rather than running only the notebook demo.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-fpc-extended-tests "$root/tests/acceptance/RuneFpcExtendedTests.lpr"
(
    cd -- "$abi_run"
    env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-fpc-extended-tests"
)

# Standalone controls are part of the one mandatory SDK contract.
# Compile the external Pascal consumer and exercise its exact default UTF-8 ABI.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-controls-consumer-tests "$root/tests/acceptance/RuneControlsConsumerTests.dpr"
env -u LD_LIBRARY_PATH "$stage/rune-controls-consumer-tests" --native "$stage/librune_bridge.so"
# Compile the external rich-control client, do not install it as a sixth demo.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-rich-controls-tests "$root/tests/acceptance/RuneRichControlsTests.dpr"
env -u LD_LIBRARY_PATH LC_ALL=C LANG=C "$stage/rune-rich-controls-tests" --native \
    "$stage/librune_bridge.so" "$root/delphi/demo/RuneGuiDemo/assets/observatory-transit.mp4"

# Exercise the cross-platform appearance API against this exact ELF.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-theme-demo "$root/delphi/demo/RuneThemeDemo/RuneThemeDemo.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-theme-demo" --selftest

# Exercise the Ribbon string/stream controller against the same staged ELF.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    "-Fu$root/delphi/demo/shared" -orune-ribbon-demo "$root/delphi/demo/RuneRibbonDemo/RuneRibbonDemo.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-ribbon-demo" --selftest
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    "-Fu$root/delphi/demo/shared" -orune-ribbon-gallery "$root/delphi/demo/RuneRibbonGallery/RuneRibbonGallery.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-ribbon-gallery" --samples-dir "$root/delphi/demo/RuneRibbonGallery/samples" --selftest
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_controls_wave1.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_editors_wave2.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_surfaces_wave3.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_studio_sample.py" --bridge "$stage/librune_bridge.so"
# The shipping MFC converter is Pascal, not the Python regression oracle.
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-ribbon-to-ribbonx "$root/delphi/demo/MfcRibbonToRibbonX/MfcRibbonToRibbonX.dpr"
python3 -B "$root/tests/acceptance/verify_mfc_ribbon_pascal.py" --converter "$stage/mfc-ribbon-to-ribbonx" --bridge "$stage/librune_bridge.so"
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-ribbon-api-tests "$root/tests/acceptance/RuneMfcRibbonApiTests.dpr"
"$stage/mfc-ribbon-api-tests"
fpc -B -O2 "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-parser-contract "$root/tests/acceptance/RuneMfcParserContract.dpr"
python3 -B "$root/tests/acceptance/verify_mfc_parser_contract.py" --probe "$stage/mfc-parser-contract" --check-linux-providers
install -m 755 -- "$stage/mfc-ribbon-to-ribbonx" "$out/mfc-ribbon-to-ribbonx.pending"
mv -f -- "$out/mfc-ribbon-to-ribbonx.pending" "$out/mfc-ribbon-to-ribbonx"
mkdir -p -- "$out/ribbon-samples" "$out/ru-signs-font"
install -m 644 -- "$root/tests/ru-signs-font/RuSignsFont-Regular.ttf" "$out/ru-signs-font/RuSignsFont-Regular.ttf"
for sample in "$root"/delphi/demo/RuneRibbonGallery/samples/ribbon-sample-*; do install -m 644 -- "$sample" "$out/ribbon-samples/"; done
install -m 755 -- "$stage/rune-ribbon-gallery" "$out/rune-ribbon-gallery.pending"
mv -f -- "$out/rune-ribbon-gallery.pending" "$out/rune-ribbon-gallery"
install -m 755 -- "$stage/rune-theme-demo" "$out/rune-theme-demo.pending"
mv -f -- "$out/rune-theme-demo.pending" "$out/rune-theme-demo"
install -m 755 -- "$stage/rune-ribbon-demo" "$out/rune-ribbon-demo.pending"
mv -f -- "$out/rune-ribbon-demo.pending" "$out/rune-ribbon-demo"
install -m 755 -- "$stage/librune_bridge.so" "$out/librune_bridge.so.pending"
install -m 755 -- "$stage/rune-fpc-demo" "$out/rune-fpc-demo.pending"
mv -f -- "$out/librune_bridge.so.pending" "$out/librune_bridge.so"
mv -f -- "$out/rune-fpc-demo.pending" "$out/rune-fpc-demo"
install -m 644 -- "$preview" "$out/fpc-preview.png"
mkdir -p -- "$out/licenses" "$out/docs"
install -m 644 -- "$root/docs/THEMES.md" "$out/docs/THEMES.md"
install -m 644 -- "$root/docs/RIBBON-UI.md" "$out/docs/RIBBON-UI.md"
install -m 644 -- "$root/docs/RIBBON-EDITORS.md" "$root/docs/RIBBON-EDITORS-PASCAL.md" \
  "$root/docs/RIBBON-SURFACES.md" "$root/docs/RIBBON-COMMANDS-PASCAL.md" "$root/docs/RIBBON-MFC-RESOURCES.md" \
  "$root/docs/CONTROLS-WAVE4.md" "$root/docs/CONTROLS-PASCAL.md" "$root/docs/CONTROLS-WAVE5.md" \
  "$root/docs/CONTROLS-RICH-PASCAL.md" "$root/docs/OBSERVATORY.md" "$out/docs/"
# The Linux distribution ships the same silent reference for Pascal consumers,
# not the Delphi/FMX Atlas executable. No FFmpeg is required for installation.
install -d -- "$out/media-samples"
install -m 644 -- "$root/delphi/demo/RuneGuiDemo/assets/observatory-transit.mp4" "$out/media-samples/observatory-transit.mp4"
for notice in "$root"/licenses/*.txt; do install -m 644 -- "$notice" "$out/licenses/"; done
printf 'Linux ELF and bridge: %s\nPreview: %s/fpc-preview.png\n' "$out" "$out"

