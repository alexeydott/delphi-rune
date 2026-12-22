# Rune bridge loader acceptance

These checks exercise the Pascal API at process level. A successful load must create a real Rust host, load a form with an edit, change its text and read it back. The stock executable and the installed library are never modified. The runner builds both the default lazy binding and the legacy `RUNE_BRIDGE_STATIC` binding using separate unit caches.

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
* Missing exports, including failure **at the last** of the established 23 baseline symbols; missing native dependency and on Windows wrong bitness. A failed initialization must not publish the table, and a valid retry in the same process must still work.
* A baseline-only fixture without optional exports still loads. The retained-layout query reports unsupported, the raw call returns -11 and CheckRune raises ERuneLayoutUnavailableError. The current library also has to preserve the live edit text, caret and revision across a geometry change through both dynamic and static bindings.
* Barrier-synchronized 16-thread loads, including mixed implicit/explicit first calls and conflicting physical libraries. On Windows, casing is tested against filesystem identity, not assumed to be equivalent. Normal and >260-character extended filenames are checked separately from an unsupported device namespace.
* On Linux, a benign client DSO actually linked to the genuine bridge must not be accepted as the renderer itself. A `symlink/../` fixture verifies native filesystem traversal rather than lexical path folding.

By default, the two retained outputs are `target/loader-acceptance/{win64,linux64}/results.json` and `commands.log`. Specify `--output <directory>` to place them elsewhere. The JSON includes SHA-256 of the native library and of the five Pascal inputs both before and after the run. A changed input, failed build or failed case produces a nonzero exit. Generated objects, fixtures, DLLs and executables live only in a unique temporary child of the output directory and are removed after the run. Run separate jobs with separate output directories if you want to retain each report.

On Linux the matrix also atomically replaces a private copy at a loaded path.
A request for that path is rejected with code 183; ordinary calls still use the original bridge.

Ribbon v1 is an atomic optional group. The legacy and a deliberately partial DLL must return -12 consistently for load, patch and get, and CheckRune must raise ERuneRibbonUnavailableError. The complete current DLL/SO must load XML, apply a patch and return a snapshot via both dynamic and static bindings.
