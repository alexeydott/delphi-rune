# Hosted bridge CI and releases

GitHub Actions runs on `main` pushes, pull requests to `main`, and manual dispatch, independently on Windows Server 2022 x86_64 (MSVC) and Ubuntu 24.04 x86_64 (glibc). Each run validates all six ordered, reviewed patches at the pinned Rune revision, checks the registry lock after substituting the patched source, runs the Rust bridge library and private frame-meter tests, builds the release shared library, checks the exact native export table via a loading/headless-render smoke, and publishes 14-day complete licensed platform archives and integrity manifests. Win64 additionally validates the PE imports (static MSVC runtime) and version resource. Linux additionally builds and runs the actual Free Pascal notebook demo and extended ABI consumer tests and the Ribbon demo selftest. Both platforms check the Ribbon XML import, patch, read and headless render through the actual native ABI. Licensed Delphi/RAD Studio GUI builds are not run on GitHub-hosted runners; the local Windows project build remains the Delphi integration entry point.

## What Linux CI actually exercises

The [workflow](../.github/workflows/release-bridge.yml) runs distinct checks against the just-built `target/ci-release/out/librune_bridge.so`:

- Bare FPC consumers, typed ABI calls, headless PNG and Ribbon import do not require Lazarus.
- The [GTK2/X11 hybrid](../examples/pascal/RuneHybridLcl/README.md#gui-acceptance) uses real native GTK controls in Xvfb. It checks pixels, event round trips, hide/show, ancestor visibility during application updates, reparenting to a new top-level, and restoration. The separate LFM projection/layout tests run at 96 and 144 DPI. These tests do not qualify Wayland or a live per-monitor DPI change.
- The animation-meter fixture checks Rune-completed frames. The GStreamer fixture separately verifies local MP4 playback, pause/seek, resume and the CPU-only failure path, not physical scanout or audio playback.

On Ubuntu 24.04 the optional LCL build needs `lcl-units lcl-gtk2 fp-units-gtk2 fp-units-misc`. A failure to find `FastHTMLParser` while compiling `Clipbrd` means the FPC miscellaneous units must be installed for the active compiler. For a Pascal application consuming a prebuilt matched SDK instead, follow the [SDK quick start](../docs/PRIVATE-SDK.md).

## Release and local builds

To publish a release, first set the intended three-part package version in `Cargo.toml` and `Cargo.lock` using `set-bridge-version.ps1`, commit that change, then push the matching tag `vX.Y.Z`. The tag workflow verifies the match and publishes only after both matrix jobs pass. The publication step checks both downloaded archive manifests, validates their contents again, and checks their metadata against the exact tagged commit and version. If `docs/releases/vX.Y.Z.md` exists in the tag, it supplies the release notes; otherwise the workflow generates them. It never publishes an ordinary branch build. If the tag already has a release, the workflow validates and holds the replacement artifacts without changing existing assets or notes. Compiler-generated Delphi XML help is a local verification artifact: it is neither an input nor an output of this workflow or the private SDK packager. Authored Ribbon XML is application data, not generated help. Release assets are complete licensed Win64 ZIP and Linux x64 tar.gz bundles with the platform library, source/build metadata, project license documents, and component notices inside; platform-specific SHA-256 manifests cover the downloadable archives. Raw DLL/SO leaves are internal build/test inputs, not standalone downloadable release assets. Linux artifacts target the Ubuntu 24.04 glibc baseline; no older-distribution or musl compatibility is claimed.

For a deliberately authorized reissue of an existing tag, preserve the old release assets and checksums, notes and exact tag object. Do not overwrite them merely because the build starts. Once the replacement tag run succeeds, identify the exact run and its commit. Download both artifacts, rather than relying on a cached local DLL/SO:

```sh
# Set these to the repository and successful replacement tag run ID:
# REPOSITORY=owner/repository; RUN_ID=123456789
gh run view "$RUN_ID" --repo "$REPOSITORY" --json headSha,status,conclusion
gh run download "$RUN_ID" --repo "$REPOSITORY" --name rune-bridge-win64 --dir verified-release/win64
gh run download "$RUN_ID" --repo "$REPOSITORY" --name rune-bridge-linux-x64 --dir verified-release/linux-x64
```

Compare the run's head SHA and both archive metadata source fields with the authorized current tag target; verify the version, platform, complete notice inventory and both checksum manifests. Use only the canonical `rune-bridge-vX.Y.Z-win64.zip`, `rune-bridge-vX.Y.Z-linux-x64.tar.gz`, `SHA256SUMS-win64.txt`, and `SHA256SUMS-linux-x64.txt` names for the final downloads. A held run is not a published replacement. Asset replacement and final verification are separate explicit maintainer operations; the workflow never deletes or overwrites an existing release. A manual dispatch of this existing workflow against a tag builds without a publication step.

For a local bridge-only build, install the exact Rust toolchain from `Cargo.toml` and run `python ci/build_bridge_release.py` (Python 3.11+). Win64 needs PowerShell 7 and MSVC/Windows SDK; Linux needs the packages listed in the workflow. The output directory must not already exist. For a cached local upstream repository, use `--rune-repo <path>`. `--prepare-only` checks all pinned patch hashes, complete application and the staged Cargo registry lock without compiling. The original source tree and lock remain unchanged.

The source-checkout verifier also reads the complete platform archive and checks its member inventory, hashes, native metadata and required licensing material. Run from the repository root after compilation, using the produced version and output directory:

```powershell
python -B ci/distribution_notices.py verify-platform target/ci-release/out/rune-bridge-v0.5.0-win64.zip
```

```sh
python3 -B ci/distribution_notices.py verify-platform target/ci-release/out/rune-bridge-v0.5.0-linux-x64.tar.gz
```

Keep the original archives and the corresponding `SHA256SUMS-<platform>.txt` sidecars. Do not copy just the DLL/SO out as a download; the archive carries the complete per-platform notice inventory. For a retail demo directory, use `python -B ci/distribution_notices.py verify-retail --out build/win64` (or `build/linux-x64`) after staging and check the package's main integrity manifest as well. These commands do not publish anything.

The shipping DLL/SO must define exactly the complete application and diagnostic export sets in `sdk/rune_bridge_contract.json`. The current digest is computed independently of the generated constants. Its fixed-capacity bootstrap is checked before any host creation. Both build paths remap local source and cache roots in the compilation itself and reject private paths in the finished bytes.

For a paired private SDK build, run `python -B ci/verify_private_candidate.py --help` on each matching x64 host. After the complete Rust bridge suite, separate frame-meter suite and FMX oracle, run `python -B ci/seal_native_receipt.py <stage>/candidate.json --upstream <verified-Rune-tree>`. Supply its separate `candidate-complete.json` to the SDK packager; sealing rechecks the actual native files, upstream commit, ordered patch blobs and the linked media compiler record without relinking or replacing any file. The sealed pair can be reused by the local retail demo builders without repeating the native link; each builder still validates the current native input manifest and the exact binary bytes. If a native candidate was frozen but the test attestation was interrupted before any test leaves were frozen, use the verifier's `--resume-frozen` and independently recorded `--frozen-sha256` options with the original pin. It rechecks the full native input closure and the frozen leaf receipts before compiling only the test harnesses. The optional `--verify-frozen-only` performs that check without compiling.

The Linux CI also exercises the optional animation **session** with the mandatory diagnostic export on a real private X11 window. A deferred close repaints a reference tile; the GUI-owner counter must advance, its observed backend must be SoftwareCpu, and another thread must see no active meter. This checks drawn Rune frames, not monitor presentations.

The Ribbon gallery additionally verifies every packaged RibbonX example through the actual DLL/SO XML import and PNG render, tests the local MFC-to-RibbonX converter, and compiles/runs the gallery selftest on Linux FPC.

The Windows Field Atlas has a separate, authored Ribbon. Both hosted platforms validate its six stable gallery IDs, full PNGs and thumbnail pixels, then import its XML, bind and read back all six actual thumbnails by ID and render the illustration tab through the built library. This is not a Linux port of the Windows FMX application or a test of its live event routing. Run `python -B ci/atlas_assets.py --verify-stage build/win64/atlas-samples` to check a local Windows package.

The previous cumulative DateField intent patch remains only as a local-cache migration input. Fresh builds apply the stable-segment cumulative successor instead, after the separate DatePicker forwarding patch. This preserves the existing pinned revision and historical owned cache pathname. Caches still at the earlier optional-lens-only patchset must first be upgraded using the previous reviewed version. Existing SDK-owned caches are upgraded only after an independent whole-tree proof of the exact previous patchset; externally supplied patched source trees remain verify-only. The new SDK-owned source lease spans source preparation, compilation, testing and notice collection. Stop older SDK producers normally before the one-time migration; they predate this lease and cannot honor it. An explicit external checkout must stay unchanged for the entire read-only build. The offline migration regressions are `python -B tests/acceptance/test_rune_date_patch_cache.py` and, on Windows, `powershell -File tests/acceptance/test_win_date_source_lease.ps1`. The latter also exercises the real atomic marker replacement and a sharing-violation rollback.
