# Rune bridge loader acceptance

These checks exercise the Pascal API at process level. A successful load must create a real Rust host, load a form with an edit, change its text and read it back. The stock executable and the installed library are never modified. The runner builds both the default lazy binding and the direct OS-import `RUNE_BRIDGE_STATIC` binding using separate unit caches.

Run from the repository root (or pass paths explicitly):

```powershell
py -3 tests/acceptance/dynamic_bridge/run_native.py --root . --delphi-root "$env:BDS"
```

```sh
python3 tests/acceptance/dynamic_bridge/run_native.py --root .
```

Windows: RAD Studio with Win64 release RTL, Python 3.9+, and MSVC with the x64 **and x86** compiler components. Supply `--delphi-root` or `BDS`. Visual Studio is discovered via `VCToolsInstallDir`, `VSINSTALLDIR` or `vswhere`; if needed, pass `--msvc-bin "<VC Tools version>/bin/Hostx64"`. This directory must contain `x64/cl.exe`, `x86/cl.exe`, their linkers, and `x64/dumpbin.exe`. No interactive GUI is used.

Linux: x86-64 glibc, FPC (including `cthreads`, `cwstring`, `SyncObjs`), GCC, binutils (`nm`, `readelf`), and Python 3.9+. On WSL run with Linux Python, not python.exe. A filesystem with symbolic links is required for the `symlink/../` test.

The default fixture is `build/win64/rune_bridge.dll` or `build/linux-x64/librune_bridge.so`. Use `--library <absolute-file>` for another **real, complete** native build and `--units <directory>` for another Pascal version. Absence tests require no globally installed rune bridge in the operating system library directories. No download or global path change is performed.

The matrix covers:

* Lazy startup without the native library; nil destruction, explicit and first-use errors, recoverable `TryLoadRuneBridge` and precise diagnostics.
* Explicit absolute paths (including non-ASCII), environment, system PATH and portable executable directory; missing candidates continue while existing incompatible candidates stop. Implicit CWD and relative PATH entries are excluded.
* Real PE/ELF import inspection: absent from the default probe, present in the static build. Positive scenarios call the ABI, not just `LoadLibrary`.
* Missing exports, including failure at the final mandatory control readback symbol; missing native dependency and on Windows wrong bitness. A failed initialization must not publish the table, and a valid retry in the same process must still work.
* Synthetic missing-bootstrap, wrong-stamp, failed-bootstrap and missing-final-export fixtures must be rejected before the first host call. The matched library must preserve live edit text, caret and revision across a geometry change in both dynamic and direct modes.
* Windows dynamic loading of the same 14-byte non-PE fixture that can trigger Bad Image. Two isolated child processes explicitly start with caller thread modes 0 and SEM_NOOPENFILEERRORBOX and process mode 0. Both TryLoadRuneBridge and LoadBridgeLib must report Win32 status 193 without publishing a table, then load the genuine library successfully. The observer enumerates the private inactive desktop with a hidden sentinel and bounds only the owned child; it never switches the input desktop or dismisses a user dialog. Worker threads in the concurrent load test also verify mode restoration.
* Barrier-synchronized 16-thread loads, including mixed implicit/explicit first calls and conflicting physical libraries. On Windows, casing is tested against filesystem identity, not assumed to be equivalent. Normal and >260-character extended filenames are checked separately from an unsupported device namespace.
* On Linux, a benign client DSO actually linked to the genuine bridge must not be accepted as the renderer itself. A `symlink/../` fixture verifies native filesystem traversal rather than lexical path folding.

By default, the two retained outputs are `target/loader-acceptance/{win64,linux64}/results.json` and `commands.log`. Specify `--output <directory>` to place them elsewhere. The JSON includes SHA-256 of the native library and of all Pascal binding inputs (including the generated contract), both before and after the run. A changed input, failed build or failed case produces a nonzero exit. Generated objects, fixtures, DLLs and executables live only in a unique temporary child of the output directory and are removed after the run. Run separate jobs with separate output directories if you want to retain each report.

On Linux the matrix also atomically replaces a private copy at a loaded path.
A request for that path is rejected with code 183; ordinary calls still use the original bridge.

Both import modes must load current Ribbon XML, apply a patch, and return a real versioned snapshot. Constituent Ribbon/theme/control functions are not separate optional groups.

## Alpha SDK contract (required)

The bootstrap `rune_bridge_sdk_contract_v1` must return the exact 32-byte SDK identity. Every required application export must then resolve to the selected module. An incompatible module, an absent required name, or a malformed bootstrap result is rejected before a host is created. There is no older-library feature fallback. New tests generate local non-rendering synthetic fixtures for these paths; the test-local host counter must remain zero. `RUNE_BRIDGE_STATIC` validates the process-bound image during unit initialization; the OS may itself reject missing imports before Pascal runs. On Windows, a mismatch detected by Pascal during initialization also writes its exact reason to an existing standard-error handle and debugger output (no new window or dialog); the application cannot catch a pre-main failure in its main block. A correctly stamped library can still return a protocol-domain error, e.g. inconsistent theme metadata. A separate readback fixture starts from a real current Ribbon snapshot, removes serialized keys and corrupts required scalar fields. Delphi and FPC must reject each malformed snapshot while accepting both the real response and explicit JSON null for unauthored surfaces. These rules do not change sparse user event payloads.

## Native child embedding contract

The runner also compiles and runs `RuneEmbeddedSdkTests` in lazy and direct-import modes against an isolated non-rendering C fixture. It checks x64 layouts, session/generation widths, handled flags, physical dimensions vs. logical input, Unicode/IME, hidden deadlines, wrong-thread and reentrant Close/Free, detach/rebind and failure-preserving close. The strict fixture is **not** a renderer; use the separate VCL, FMX and GTK2 demos for real native-window acceptance. The runner also uses a distinct --native-invalid invocation with the genuine library to check all seven exports, unsupported surfaces and stale-session outputs without creating a window. Never use an arbitrary native handle for a positive test.
