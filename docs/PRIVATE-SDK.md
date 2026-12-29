# Private Delphi Rune desktop SDK

Use the C header, Pascal sources and native library **from the same SDK archive**. Native libraries built from this version report product version **0.5.0**; that number alone does not identify a compatible API. The 32-byte SDK contract fingerprint covers native signatures, the model and event protocols. The loader rejects an incorrect stamp or missing required application export before it creates a host. The current development contract declares 65 application entries including the bootstrap and four diagnostic entries (69 raw exports in the complete native distribution). Its interface identity is derived from the canonical [manifest](../sdk/rune_bridge_contract.json); the generated C header and Pascal include carry the same 32-byte fingerprint. Source-owned tables, integrated owner headers, scalar/date and flat/paged facets, body actions, and the separately opted-in bounded C2 detail family are covered by the matched wire contract. Earlier development builds with the same export names are still incompatible when their semantic fingerprint differs. This describes the source contract, not an accepted native build or physical GUI result. The released 0.5.0 reissue remains identifiable by fingerprint `fd7b71c53250e9a024c614919791936cacae79dd4c7398849a59fbf6677ee5c8`; it is not interchangeable with a build from the current checkout. Use the matching generated contract and native binary, not an earlier DLL or a copied Pascal unit. Replace both the Pascal sources/includes and the native library; replacing only the Pascal units is not an upgrade.

## License and redistribution

Keep the root `LICENSE`, `NOTICE`, `COMMERCIAL-LICENSE.md`, `THIRD_PARTY_NOTICES.md` and the complete `notices/` directory with the SDK or a redistributed copy of its licensed components. The project's own Rust/Pascal code and corresponding binaries follow PolyForm Noncommercial 1.0.0 unless a separate commercial agreement is concluded with the copyright holder. Third-party components retain their original terms. Read the notices; a native library's availability is not a commercial license. No change in repository visibility or public release status is implied. For redistribution under PolyForm, carry the license terms and all licensor-supplied Required Notice lines; the official packages include the full texts. Do not remove the notices for linked upstream code.

## Start without an IDE project

Extract the complete archive to a trusted directory. The commands below start in its root, beside `bin/`, `delphi/` and `examples/`. They compile a headless client, call its Pascal handler via the actual library, and read back the selected theme. It does not open a window or request a GPU adapter. You do not need Rust or Lazarus for this check.

If you have the **source checkout** instead, first build [Win64](DEVELOPMENT.md#build-and-run-on-win64) or [Linux](DEVELOPMENT.md#linux--free-pascal). The example source and `delphi/` paths are the same; the library is in `build/win64/` or `build/linux-x64/`, not `bin/`. Native-only CI archives are not Pascal SDKs.

**Linux x86-64, Free Pascal 3.2.2** with its RTL and FCL. Headless means no display server or GPU is required; the ELF still links the X11 **client libraries**. For the supplied Linux build, the Ubuntu runtime packages are `libx11-6`, `libx11-xcb1`, `libxcb1`, `libgcc-s1` and a compatible `libc6`. They are OS dependencies, not files to copy from another SDK. Read `glibc_required` and `needed_libraries` under `native_binaries.linux-x64` in `PROVENANCE.json` for the exact artifact. The latter is the ELF's direct dependency list, not a list of optional plugins. A loader error naming `libX11-xcb.so.1` means the X11/XCB runtime is missing; installing Vulkan or starting X11 will not supply it. If the system's glibc is older than the recorded minimum, use a matching SDK built for that distribution instead of replacing system glibc.

From the extracted SDK root:

```sh
mkdir -p out/units &&
fpc -B -O2 -Fudelphi -Fidelphi -FUout/units -FEout examples/pascal/RuneSdkExample.dpr &&
./out/RuneSdkExample "$PWD/bin/linux-x64/librune_bridge.so"
```

**Windows x64, Delphi**: open an installed RAD Studio **Win64** command prompt. Run the following in PowerShell in the extracted SDK directory. Set `BDS` through the RAD installation, not to the location of the SDK.

```powershell
New-Item -ItemType Directory -Force out, out/units | Out-Null
& "$env:BDS/bin/dcc64.exe" -B "-Udelphi;$env:BDS/lib/win64/release" -Idelphi -N0out/units -Eout examples/pascal/RuneSdkExample.dpr
if ($LASTEXITCODE -ne 0) { throw 'Delphi compilation failed' }
& ./out/RuneSdkExample.exe (Resolve-Path ./bin/win64/rune_bridge.dll).Path
if ($LASTEXITCODE -ne 0) { throw 'SDK smoke test failed' }
```

On Linux, pass an absolute UTF-8 filename. The quick start reads the original POSIX argument bytes and accepts non-ASCII paths even under `LC_ALL=C`; it rejects invalid UTF-8 rather than trying another library. The Linux lazy loader reads `RUNE_BRIDGE_LIB_PATH` and individual absolute `PATH` entries from the original POSIX UTF-8 bytes; it does not depend on `cwstring` or the locale. A malformed `RUNE_BRIDGE_LIB_PATH` is rejected rather than loading an unintended fallback. An unusable `PATH` entry is skipped without suppressing subsequent valid entries.

On either system the expected output is `OK: one Accept/press callback, light theme`. A mismatch is an error, not a feature probe. The public C headers live under `include/` and must remain together. For MSVC and GCC compile/run commands see [the standalone C example](../examples/c/README.md).

## Use a Pascal controller for application code

To keep edits, checkbox state, lists and searchable dropdowns with stable selection keys, derived captions and command availability in a Pascal view model, build the [draft editor](../examples/pascal/RuneMvvmExample/README.md). Its `--selftest` uses the actual native library and needs neither VCL nor Lazarus. The [MVVM guide](MVVM.md) separates model-owned screens from form-owned event handling. Older SDK archives that do not contain `RuneBindings.pas` do not include this starter. An earlier MVVM build containing that unit can still have the preceding native contract, so check the matching native build as well. A local source example can be tested with a verified compatible native pair, but the two downloadable native archives alone are not inputs for issuing a combined SDK. Packaging also requires matching build receipts, a shared native-source manifest and dependency inventories for both targets.

The minimal [counter](../examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr) uses `TRuneApplication` and `TRuneHostController`, without C callbacks, native toolkit dependencies or a global idle event. See [host controller](HOST-CONTROLLER.md) for registered control and Ribbon events, error handling, and the native application bindings. The SDK includes small VCL, FMX and LCL binding examples and trusted compiled DFM/LFM projection examples. For adapting an existing VCL application, start with the [migration guide](VCL-MIGRATION.md). Use [projection](PROJECTION.md) when Rune should draw the compatible form tree, and [embedded controls](EMBEDDED-CONTROLS.md) when real toolkit controls should remain visible alongside Rune.

For explicit ordinary button artwork see [host controller](HOST-CONTROLLER.md#ordinary-button-artwork). For source-owned, read-only cell selection and activation, sparse artwork, row heights and passive hints with real Win64 VCL input, see [owner-controlled cell tables](OWNER-CELL.md). The portable owner-table API remains described in [owner-controlled tables](OWNER-TABLE.md). For a separate owner-authoritative settings document and optional compact local toolbar, see [owner header companion](OWNER-HEADER.md). For larger read-only ordered data use [owner windows](OWNER-WINDOW.md) (Win64 VCL provider). For a portable model use [owner trees](OWNER-TREE.md) and [owner editors](OWNER-EDITOR.md); the focused editor transport is Win64 VCL only. Both use typed Pascal records and the existing controller lifetime rather than handwritten protocol JSON.

The Windows lazy Pascal loader and the shipped C runtime-loader example suppress OS critical-error dialogs only while opening the selected native library. An invalid image is reported as an ordinary loader error (for example Win32 error 193); the calling thread's previous error policy is restored and the process policy is not changed. Direct OS imports at process startup run before this scoped loader and remain subject to Windows startup error handling.

## Which files to keep

| Directory | Purpose |
|---|---|
| `bin/win64/` or `bin/linux-x64/` | Exactly one platform library for your process. Windows uses a statically linked VC runtime; no separate VC Redistributable is needed. The supplied Linux ELF requires x86-64 glibc; check `native_binaries.linux-x64.glibc_required` in `PROVENANCE.json` before deploying. It is measured from that ELF; a local SDK built on a newer distribution can require a newer glibc than the Ubuntu 24.04 CI build. Not a musl build. |
| `include/`, `sdk/rune_bridge_contract.json` | C declarations, exact identity and machine-readable contract. Diagnostic exports used by source-checkout benchmark tools are distinguished from the application API. |
| `delphi/` | Reusable source units and all required includes in one directory. Set both the unit and include search paths to this directory. Do not take similarly named DCUs/PPUs from another SDK. |
| `docs/` | English guides. The Pascal units contain their API comments; compiler-generated XML is intentionally not included. |
| `notices/` | Third-party component inventory and accompanying notices for the included binaries. OS libraries, local codecs, Delphi/FPC compilers and RTL source are not bundled. The standard library linked by Rust is covered by the toolchain's own notice. |
| `PROVENANCE.json`, `SHA256SUMS.txt` | Exact source revisions, contract ID and platform binaries; integrity checks for every other archive member. Hashes identify bytes; they are not publisher signatures. |

`RuneBridge`, `RuneErrors`, `RuneTheme`, `RuneIdentity`, `RuneWireUtf8`, `RuneControls`, `RuneRichControls`, `RuneRibbon` and the MFC import units can be consumed without FireMonkey. `RuneFpcFloatEnv` provides a full restorable calling-thread FP environment on Linux x86-64; establish it for a native session and restore it in a finally block after native work has finished. The sample does so without changing global OS settings. `FmxToRuneJson`, `RuneControlsFmx`, `RuneEventDispatch`, `RuneInputs`, `RuneEventGraphics`, `RuneDataNavigation`, `RuneOverlayControls` and `RuneRibbonFmx` require Delphi FireMonkey. Do not try to compile those adapters with plain FPC.

## Optional Pascal compiler definitions

The SDK units accept the conditional symbol `USER_DEFINES_INC`, evaluated immediately after `interface`. It is off by default; no local file is needed for official builds. Official Win64 package builds reject an inherited `USER_DEFINES_INC`; remove that symbol from the build environment. Official Linux package builds explicitly undefine it. Your own consumer project may enable the symbol as described below. To opt in, create your own `user_defines.inc` in a consumer-owned include directory outside the SDK source tree. For example, a diagnostic build can contain:

```pascal
{$R+}
{$MESSAGE WARN 'Local Rune compiler options are active'}
```

This enables range checks from the inclusion point and emits a compilation message. It does not change settings in the unit before `interface` or in other files that do not include it. Keep different build configurations in separate output directories.

- **Delphi IDE:** in Project > Options > Building > Delphi Compiler, select the intended Win64 configuration. Add `USER_DEFINES_INC` to Conditional defines and the directory containing the include to the compiler search path. For a separate include path use compiler additional options `-I"C:\MyProject\local-include"`. Build the project, not just Compile. See [Delphi Compiler options](https://docwiki.embarcadero.com/RADStudio/Athens/en/Delphi_Compiler).
- **Lazarus:** in Project > Project Options > Compiler Options, add the include directory under Paths > Include files and add `-dUSER_DEFINES_INC` under Custom Options for the selected build mode. Clean up and build. See [Lazarus project options](https://wiki.freepascal.org/IDE_Window%3A_Project_Options).
- **Delphi command line:** add `-DUSER_DEFINES_INC -I"C:\MyProject\local-include" -B` to the Win64 command above, preserving the existing SDK unit and include paths (semicolon-separated include directories in one `-I` argument are also supported).
- **FPC command line:** add `-dUSER_DEFINES_INC -Fi/path/to/local-include -B` to the FPC command above, preserving the existing SDK paths.

Rebuild all affected units after changing the local settings; do not reuse old DCUs or PPUs. Defining the symbol without a discoverable file is a compile-time error. The local include is neither versioned nor distributed. Do not use it to create a Pascal/native contract mismatch; custom compiler settings are your build's responsibility.

## Initialize, use and close

* The default Pascal loader is **lazy**. To select a known installation, call `LoadBridgeLib(absoluteFileName)` before any native call. Other choices are an absolute directory/filename in `RUNE_BRIDGE_LIB_PATH`, then absolute entries of PATH and the platform’s supported fallback locations. An existing incompatible candidate is a hard failure, not a reason to run a different library. If an explicit file is missing, the general loader can continue searching. For a strict pin, require the named file to exist and compare its normalized full name with RuneBridgeLoadedPath, as the example does. Use a trusted directory and never call lazy loading from DllMain or under the OS loader lock. Static OS imports (`RUNE_BRIDGE_STATIC`) require the correct library at process startup; contract verification runs during Pascal unit initialization. Direct linking assumes one intended native module and no symbol interposition. In multithreaded FPC programs put cthreads first in the main program uses list; single-threaded headless FPC clients need not start a thread manager just to load the library.
* The three event strings are borrowed, NUL-terminated UTF-8; copy any callback data you need to keep. Most input strings use the same encoding and terminator, but `RuneEmbedInputV1.text` has an explicit UTF-8 byte length. Binary buffers such as the contract fingerprint are not strings. Follow the [C header](../include/rune_bridge.h) for each argument. Never unwind a Pascal or C++ exception through C. Keep both the host and the callback context alive until the synchronous window call and callbacks have finished. Call `rune_host_destroy` on an idle host before freeing its owner. Check the returned status: `RUNE_OK` consumes the host; `RUNE_BUSY` preserves the live host and callback context so shutdown can be retried after the native callback or retained window ends. Prefer `TRuneHostController.Close` for Pascal ownership. Do not free the owner on a failed native close.
* [Ordinary controls](CONTROLS-PASCAL.md), [rich controls](CONTROLS-RICH-PASCAL.md), [Ribbon import and events](RIBBON-UI.md), [per-host themes](THEMES.md), [embedded controls](EMBEDDED-CONTROLS.md). These guides identify the additional demos, benchmark tools, media and other regression fixtures in the full source checkout or separately built demo package. The private SDK includes only its named application, MVVM, projection and owner-controlled example sources; the extended demonstrations, build scripts and acceptance tests are not part of the archive or runtime dependencies.
* A registered **Media** control is not proof of working video. Playback requires an Auto/GPU compositor and an OS video decoder (Windows Media Foundation, or GStreamer on Linux). For the local H.264 example on Ubuntu the tested provider used the GStreamer base/good plugins and libav. CPU-only rendering still works for the rest of the interface. Supply your own local MP4 bytes, handle platform error status, and start/resume explicitly. No autoplay, URL fetching, audio output, bundled FFmpeg or codecs.

## Benchmark diagnostics

Applications do not need the four benchmark exports. On both desktop targets, `rune_bridge_animation_bench_stats_v1` is active only on the owning thread of a `RuneAnimationBridge` benchmark window opened with `RUNE_ANIMATION_BENCH_V1=1`. It returns 0 with the number of Rune-completed Drawn frames and the observed UTF-8 backend, 1 when no such session is active on that thread, or −8 for a short buffer (size includes the terminating NUL). These are renderer completions, not physical monitor frames or an FPS measurement by themselves.

## Reproduce the private ZIP

A maintainer can run `python ci/package_private_sdk.py --help` in the source checkout. Use the two native leaf files, their verified build receipts/normal-dependency inventories, and the matching toolchain's `COPYRIGHT-library.html`. The packager neither needs nor ships generated XML. Check the Pascal XMLDoc comments separately in a source checkout with RAD Studio 23.0: run `.\build-delphi-docs.ps1`. Its default `build/local/xmldoc/` directory is for local verification only; its validation receipt binds the exact generated semantic identity and Pascal/input/output hashes from the fresh documentation build. See the [integrated owner grid](INTEGRATED-OWNER-HEADER-DEV.md) for the bounded development profiles. Build twice from the same exact files, checking the two external ZIP SHA-256 values before distribution. Entry order, timestamps, Unix modes and text-source provenance are fixed; the archive uses stored ZIP entries so results do not depend on the machine’s compression library. This is archive reproducibility, not a claim that recompiling two Rust toolchains yields identical machine code.

This is a private SDK distribution, separate from the tagged native platform releases. The applicable terms are in the included LICENSE and NOTICE; for commercial licensing, see COMMERCIAL-LICENSE.md.
