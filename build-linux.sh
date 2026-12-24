#!/usr/bin/env bash
# Build the native Linux bridge and its Free Pascal demo; no WSL-specific API.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out="$root/build/linux-x64"
usage() {
    printf '%s\n' 'Usage: bash build-linux.sh [--output-dir DIR] [--lcl] [--prebuilt-bridge /ABS/verified-native/librune_bridge.so]' \
      '       bash build-linux.sh --verify-native-sources'
}
verify_sources=false
with_lcl=false
prebuilt=''
output_set=false
while [[ $# -gt 0 ]]; do
    case $1 in
        --help) usage; exit 0 ;;
        --output-dir)
            [[ $# -ge 2 && -n $2 && $2 != --* && $output_set == false ]] || { usage >&2; exit 2; }
            out=$2; output_set=true; shift 2 ;;
        --prebuilt-bridge)
            [[ $# -ge 2 && $2 == /* && -z $prebuilt ]] || { usage >&2; exit 2; }
            prebuilt=$2; shift 2 ;;
        --lcl)
            [[ $with_lcl == false ]] || { usage >&2; exit 2; }
            with_lcl=true; shift ;;
        --verify-native-sources)
            [[ $verify_sources == false ]] || { usage >&2; exit 2; }
            verify_sources=true; shift ;;
        *) usage >&2; exit 2 ;;
    esac
done
if [[ $verify_sources == true && ( $output_set == true || -n $prebuilt || $with_lcl == true ) ]]; then usage >&2; exit 2; fi
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    printf 'The verified Linux build target is x86_64 (including WSL2).\n' >&2
    exit 1
fi
# WSL's non-login `wsl --exec` does not source $HOME/.cargo/env.
if ! command -v rustup >/dev/null 2>&1 && [[ -x ${HOME:-}/.cargo/bin/rustup ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi
tools=(python3)
if [[ -z $prebuilt ]]; then tools+=(rustup git); fi
if [[ $verify_sources == false ]]; then tools+=(fpc readelf); fi
if [[ $verify_sources == false && -z $prebuilt ]]; then tools+=(cc pkg-config); fi
for tool in "${tools[@]}"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf 'Missing %s; see Linux / Free Pascal prerequisites in docs/DEVELOPMENT.md.\n' "$tool" >&2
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
export TMPDIR="$cache/tmp"
mkdir -p -- "$TMPDIR"
if [[ $verify_sources == false ]]; then
    mkdir -p -- "$cache/fpc-stage/units"
    notice_work=$(mktemp -d "$cache/retail-notices-XXXXXXXX")
    notice_bundle="$notice_work/bundle"
fi
cd -- "$root"
python3 -B "$root/tools/generate_sdk_contract.py" --check
python3 -B "$root/ci/atlas_assets.py"
if [[ -n $prebuilt ]]; then
    # Deliberately skip Cargo only for a local, byte- and source-attested native leaf.
    python3 -B "$root/ci/stage_linux_candidate.py" "$prebuilt" "$cache" --notice-out "$notice_bundle"
else
    export RUSTUP_HOME="$cache/rustup-home"
    export CARGO_HOME="$cache/cargo-home"
    export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$cache/cargo-target}"
    mkdir -p -- "$CARGO_HOME"
    toolchain=1.99.1
    if ! rustup run "$toolchain" cargo --version >/dev/null 2>&1; then
        rustup toolchain install "$toolchain" --profile minimal --no-self-update
    fi
    # The ordinary path verifies CI's revision, patchset, registry lock and Cargo's chosen leaf.
    args=(--cache "$cache")
    if [[ $verify_sources == true ]]; then args+=(--resolve-only); else args+=(--notice-out "$notice_bundle"); fi
    python3 -B "$root/ci/build_fpc_native.py" "${args[@]}"
    if [[ $verify_sources == true ]]; then exit 0; fi
fi

stage="$cache/fpc-stage"
if [[ $with_lcl == true ]]; then
    OUT_DIR="$stage" UNIT_DIR="$stage/lcl-units" bash "$root/build-hybrid-lcl.sh" --build-only --projection
elif [[ -e $out/RuneHybridLcl || -L $out/RuneHybridLcl || -e $out/RuneProjectionLcl || -L $out/RuneProjectionLcl ]]; then
    printf 'Existing optional LCL demo needs a matching rebuild; use --lcl.\n' >&2
    exit 1
fi
python3 -B "$root/ci/ribbon_demo_assets.py" --stage "$stage/ribbon-samples"
# The default FPC build has no static link or rpath dependency on the bridge.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-Fu$root/examples/pascal/shared" "-FU$stage/units" "-FE$stage" \
    -orune-fpc-demo "$root/examples/pascal/RuneFpcDemo/RuneFpcDemo.lpr"

# Fresh output in a uniquely named file so a stale PNG cannot satisfy this run.
preview=$(mktemp "$stage/preview-XXXXXXXX")
abi_run=$(mktemp -d "$stage/abi-smoke-XXXXXXXX")
cleanup() {
    rm -f -- "$abi_run/controller.png" "$preview" "$abi_run/switch-before.png" "$abi_run/switch-after.png" "$abi_run/switch-after-rejected.png"
    rmdir -- "$abi_run" || true
}
trap cleanup EXIT
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-fpc-demo" --png "$preview"
test -s "$preview"

# Compile the portable application controller and the projection contract against this ELF.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-controller-demo "$root/examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-controller-demo" --headless-out "$abi_run/controller.png"
test -s "$abi_run/controller.png"
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-mvvm-example "$root/examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-mvvm-example" --selftest
for probe in RuneViewModelTests RuneClaimedHostTests RuneBindingsTests RuneRibbonCommandBindingsTests RuneTableModelTests RuneTableControllerTests; do
    fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-Fi$root/delphi" "-FU$stage/units" "-FE$stage" \
        "$root/tests/acceptance/mvvm/$probe.dpr"
    env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/$probe"
done
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-owner-table-example "$root/examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-owner-table-example" --selftest
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-projection-tests "$root/tests/acceptance/RuneProjectionTests.dpr"
"$stage/rune-projection-tests"
python3 -B "$root/tests/acceptance/verify_projection.py" "$stage/rune-projection-tests" "$stage/librune_bridge.so"
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-projection-layout-tests "$root/tests/acceptance/RuneProjectionLayoutTests.dpr"
"$stage/rune-projection-layout-tests"
python3 -B "$root/tests/acceptance/verify_projection_layout.py" "$stage/rune-projection-layout-tests" "$stage/rune-projection-tests" "$stage/librune_bridge.so"
python3 -B "$root/tests/acceptance/controller/run_controller.py" "$stage/librune_bridge.so" --output "$cache/controller-acceptance"

# Also call extended ABI entries from FPC rather than running only the notebook demo.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-fpc-extended-tests "$root/tests/acceptance/RuneFpcExtendedTests.lpr"
(
    cd -- "$abi_run"
    env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-fpc-extended-tests"
)

# Standalone controls are part of the one mandatory SDK contract.
# Compile the external Pascal consumer and exercise its exact default UTF-8 ABI.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-controls-consumer-tests "$root/tests/acceptance/RuneControlsConsumerTests.dpr"
env -u LD_LIBRARY_PATH "$stage/rune-controls-consumer-tests" --native "$stage/librune_bridge.so"
# Compile the external rich-control client, do not install it as a sixth demo.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-rich-controls-tests "$root/tests/acceptance/RuneRichControlsTests.dpr"
env -u LD_LIBRARY_PATH LC_ALL=C LANG=C "$stage/rune-rich-controls-tests" --native \
    "$stage/librune_bridge.so" "$root/examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"

# Exercise the cross-platform appearance API against this exact ELF.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -orune-theme-demo "$root/examples/pascal/RuneThemeDemo/RuneThemeDemo.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-theme-demo" --selftest
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-Fu$root/examples/pascal/RuneControlGallery" "-FU$stage/units" "-FE$stage" \
    -orune-control-gallery "$root/examples/pascal/RuneControlGallery/RuneControlGallery.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-control-gallery" --selftest \
    --media "$root/examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"

# Exercise the Ribbon string/stream controller against the same staged ELF.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    "-Fu$root/examples/pascal/shared" -orune-ribbon-demo "$root/examples/pascal/RuneRibbonDemo/RuneRibbonDemo.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-ribbon-demo" --selftest
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    "-Fu$root/examples/pascal/shared" -orune-ribbon-gallery "$root/examples/pascal/RuneRibbonGallery/RuneRibbonGallery.dpr"
env -u LD_LIBRARY_PATH RUNE_BRIDGE_LIB_PATH="$stage/librune_bridge.so" "$stage/rune-ribbon-gallery" --samples-dir "$stage/ribbon-samples" --font "$root/tests/ru-signs-font/RuSignsFont-Regular.ttf" --selftest
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_controls_wave1.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_editors_wave2.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_surfaces_wave3.py" --bridge "$stage/librune_bridge.so"
env -u LD_LIBRARY_PATH python3 -B "$root/tests/acceptance/verify_ribbon_studio_sample.py" --bridge "$stage/librune_bridge.so" --samples-dir "$stage/ribbon-samples"
# The shipping MFC converter is Pascal, not the Python regression oracle.
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-ribbon-to-ribbonx "$root/examples/pascal/MfcRibbonToRibbonX/MfcRibbonToRibbonX.dpr"
python3 -B "$root/tests/acceptance/verify_mfc_ribbon_pascal.py" --converter "$stage/mfc-ribbon-to-ribbonx" --bridge "$stage/librune_bridge.so"
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-ribbon-api-tests "$root/tests/acceptance/RuneMfcRibbonApiTests.dpr"
"$stage/mfc-ribbon-api-tests"
fpc -B -O2 -uUSER_DEFINES_INC "-Fu$root/delphi" "-FU$stage/units" "-FE$stage" \
    -omfc-parser-contract "$root/tests/acceptance/RuneMfcParserContract.dpr"
python3 -B "$root/tests/acceptance/verify_mfc_parser_contract.py" --probe "$stage/mfc-parser-contract" --check-linux-providers
runtime_args=(--compiler-version "$(fpc -iV)")
if [[ $with_lcl == true ]]; then
    [[ $(cat "$stage/lcl-units/licensing-fpc-version.txt") == "$(fpc -iV)" ]] || { echo "LCL compiler version differs from the Linux Pascal compiler." >&2; exit 1; }
    runtime_args+=(--lcl-version "$(cat "$stage/lcl-units/licensing-lcl-version.txt")")
fi
# Validate a prospective package, including every previous legal file or unmanaged
# conflict, before replacing any installed executable or the ELF. A failed
# notice collection, malformed old receipt, or missing text leaves the old
# distribution in place. The final install below repeats the same checks.
notice_preflight="$notice_work/preflight"
mkdir -- "$notice_preflight"
for name in LICENSE NOTICE COMMERCIAL-LICENSE.md THIRD_PARTY_NOTICES.md notices; do
    existing="$out/$name"
    if [[ -L $existing ]]; then
        printf 'Redirected retail notice path: %s\n' "$existing" >&2
        exit 1
    fi
    if [[ -e $existing ]]; then
        if [[ -d $existing && -n $(find "$existing" -type l -print -quit) ]]; then
            printf 'Redirected retail notice path under: %s\n' "$existing" >&2
            exit 1
        fi
        cp -a -- "$existing" "$notice_preflight/"
    fi
done
# This Linux output cannot retain a native Windows binary subject without its own
# exact compiler inventory. Never let a mixed prior directory bypass preflight.
for name in rune_bridge.dll RuneRenderStressRust.exe RuneAnimationNative.exe RuneCompareNative.exe RuneSignsNative.exe; do
    if [[ -e $out/$name || -L $out/$name ]]; then
        printf 'Unexpected Windows native subject in Linux output: %s\n' "$name" >&2
        exit 1
    fi
done
prospective=(librune_bridge.so rune-fpc-demo rune-controller-demo rune-mvvm-example rune-theme-demo
             rune-control-gallery rune-ribbon-demo rune-ribbon-gallery mfc-ribbon-to-ribbonx)
if [[ $with_lcl == true ]]; then prospective+=(RuneHybridLcl RuneProjectionLcl); fi
for name in "${prospective[@]}"; do
    install -m 755 -- "$stage/$name" "$notice_preflight/$name"
done
python3 -B "$root/ci/distribution_notices.py" retail --out "$notice_preflight" --bundle "$notice_bundle" "${runtime_args[@]}" >/dev/null
python3 -B "$root/ci/distribution_notices.py" verify-retail --out "$notice_preflight" >/dev/null

install -m 755 -- "$stage/mfc-ribbon-to-ribbonx" "$out/mfc-ribbon-to-ribbonx.pending"
mv -f -- "$out/mfc-ribbon-to-ribbonx.pending" "$out/mfc-ribbon-to-ribbonx"
mkdir -p -- "$out/ribbon-samples" "$out/ru-signs-font"
install -m 644 -- "$root/tests/ru-signs-font/RuSignsFont-Regular.ttf" "$out/ru-signs-font/RuSignsFont-Regular.ttf"
# The original conversion report moved to test fixtures; it is not part of the English gallery.
obsolete="$out/ribbon-samples/ribbon-sample-mfc-fbx.json"
if [[ -e $obsolete || -L $obsolete ]]; then
    raw="$root/tests/fixtures/mfc-ribbon-fbx/converted.json"
    if [[ ! -f $obsolete || -L $obsolete || ! -f $raw || -L $raw ]] ||
       [[ $(sha256sum "$raw" | cut -d' ' -f1) != a9afe1c3c24cab4c5ebed03958dc7b47dcc5cfbd1656a22ecee48e8f52d9740f ]] ||
       ! cmp -s -- "$obsolete" "$raw"; then
        printf 'Unexpected legacy gallery report; retained: %s\n' "$obsolete" >&2
        exit 1
    fi
    rm -- "$obsolete"
fi
python3 -B "$root/ci/ribbon_demo_assets.py" --stage "$out/ribbon-samples"
install -m 755 -- "$stage/rune-ribbon-gallery" "$out/rune-ribbon-gallery.pending"
mv -f -- "$out/rune-ribbon-gallery.pending" "$out/rune-ribbon-gallery"
install -m 755 -- "$stage/rune-theme-demo" "$out/rune-theme-demo.pending"
mv -f -- "$out/rune-theme-demo.pending" "$out/rune-theme-demo"
install -m 755 -- "$stage/rune-control-gallery" "$out/rune-control-gallery.pending"
mv -f -- "$out/rune-control-gallery.pending" "$out/rune-control-gallery"
install -m 755 -- "$stage/rune-ribbon-demo" "$out/rune-ribbon-demo.pending"
mv -f -- "$out/rune-ribbon-demo.pending" "$out/rune-ribbon-demo"
install -m 755 -- "$stage/librune_bridge.so" "$out/librune_bridge.so.pending"
install -m 755 -- "$stage/rune-fpc-demo" "$out/rune-fpc-demo.pending"
mv -f -- "$out/librune_bridge.so.pending" "$out/librune_bridge.so"
mv -f -- "$out/rune-fpc-demo.pending" "$out/rune-fpc-demo"
install -m 644 -- "$preview" "$out/fpc-preview.png"
install -m 755 -- "$stage/rune-controller-demo" "$out/rune-controller-demo.pending"
mv -f -- "$out/rune-controller-demo.pending" "$out/rune-controller-demo"
install -m 755 -- "$stage/rune-mvvm-example" "$out/rune-mvvm-example.pending"
mv -f -- "$out/rune-mvvm-example.pending" "$out/rune-mvvm-example"
mkdir -p -- "$out/licenses" "$out/docs"
# Keep runtime cross-links local and source-only references pinned to the source revision.
guide_names=$(python3 -B "$root/ci/stage_retail_guides.py" "$out/docs")
mapfile -t guides <<< "$guide_names"
# The Linux distribution ships the same silent reference for Pascal consumers,
# not the Delphi/FMX Atlas executable. No FFmpeg is required for installation.
install -d -- "$out/media-samples"
install -m 644 -- "$root/examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4" "$out/media-samples/observatory-transit.mp4"
legacy_notices=(Rune-MIT.txt Rune-SVG-BSD-3-Clause.txt RuneHighlights-Apache-2.0.txt
                RuneHighlights-Attribution.txt Inter-OFL.txt roxmltree-MIT.txt roxmltree-APACHE-2.0.txt)
for notice in "${legacy_notices[@]}"; do install -m 644 -- "$root/licenses/$notice" "$out/licenses/"; done
# Hash only the installed payload, never a wildcard walk of an existing package.
payload=(fpc-preview.png librune_bridge.so rune-fpc-demo rune-theme-demo rune-control-gallery rune-ribbon-demo
         rune-ribbon-gallery mfc-ribbon-to-ribbonx media-samples/observatory-transit.mp4
         ru-signs-font/RuSignsFont-Regular.ttf rune-controller-demo rune-mvvm-example)
if [[ $with_lcl == true ]]; then
    install -m 755 -- "$stage/RuneHybridLcl" "$out/RuneHybridLcl.pending"
    mv -f -- "$out/RuneHybridLcl.pending" "$out/RuneHybridLcl"
    install -m 755 -- "$stage/RuneProjectionLcl" "$out/RuneProjectionLcl.pending"
    mv -f -- "$out/RuneProjectionLcl.pending" "$out/RuneProjectionLcl"
    payload+=(RuneHybridLcl RuneProjectionLcl)
fi
for guide in "${guides[@]}"; do payload+=("docs/$guide"); done
for notice in "${legacy_notices[@]}"; do payload+=("licenses/$notice"); done
# The bundle is unique to this invocation and bound to the exact installed ELF.
# Hash only the paths emitted by the common retail notice writer.
legal_names=$(python3 -B "$root/ci/distribution_notices.py" retail --out "$out" --bundle "$notice_bundle" "${runtime_args[@]}")
mapfile -t legal_members <<< "$legal_names"
[[ -n $legal_names ]] || { printf 'Missing retail notice payload.\n' >&2; exit 1; }
python3 -B "$root/ci/distribution_notices.py" verify-retail --out "$out"
payload+=("${legal_members[@]}")
while IFS= read -r sample; do payload+=("ribbon-samples/$sample"); done < "$root/ci/ribbon-demo-files.txt"
(
    cd -- "$out"
    printf '%s\0' "${payload[@]}" | LC_ALL=C sort -z | xargs -0 sha256sum -- >RuneCurrent-SHA256SUMS.txt.pending
    sha256sum --check --quiet RuneCurrent-SHA256SUMS.txt.pending
    mv -f -- RuneCurrent-SHA256SUMS.txt.pending RuneCurrent-SHA256SUMS.txt
)
printf 'Linux ELF and bridge: %s\nPreview: %s/fpc-preview.png\n' "$out" "$out"

