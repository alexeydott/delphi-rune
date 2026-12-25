"""Build the shipped C11 example using ONLY an extracted SDK. Synthetic negatives are newly built.

python -B tests/acceptance/CExternalSdk.py SDK LIB NEW_WORK_DIR [--gui]
python -B tests/acceptance/CExternalSdk.py SDK --prepare-only NEW_WORK_DIR
For --gui, use Windows x64 Python or Linux x86-64 + Xvfb/XTest. No Cargo,
historical DLL, MSBuild/Delphi or graphics/media codec is involved.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess as S
import sys

WIN = os.name == "nt"
SOURCE = Path(__file__).resolve().parent
HEADERS = ("rune_bridge.h", "rune_bridge_contract.h", "rune_bridge_exports.inc")
FILES = ("rune_example.c", "rune_loader.h", "rune_loader.c")


def msvc_env(base, work):
    if base.get("VSCMD_ARG_TGT_ARCH", "").lower() == "x64" and shutil.which("cl", path=base.get("PATH")):
        return base
    locate = Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
    vs = S.check_output([locate, "-latest", "-products", "*", "-requires",
                         "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"],
                        encoding="utf-8").strip()
    if not vs:
        raise RuntimeError("Need x64 MSVC / Visual C++ build tools")
    setup = Path(vs) / "Common7/Tools/VsDevCmd.bat"
    # Let cmd parse the generated batch itself rather than applying POSIX or
    # CreateProcess argv rules to a quoted executable path with spaces.
    batch = work / "sdk-vs-env.cmd"
    batch.write_bytes((f'@echo off\r\ncall "{setup}" -no_logo -arch=x64 -host_arch=x64 >nul\r\n'
                       'if errorlevel 1 exit /b 1\r\nset\r\n').encode("mbcs"))
    raw = S.check_output([os.environ["COMSPEC"], "/d", "/u", "/c", batch.name],
                         cwd=work, env=base).decode("utf-16le")
    result = base.copy()
    for line in raw.splitlines():
        if line and "=" in line and not line.startswith("="):
            k, val = line.split("=", 1)
            result[k.upper()] = val
    if result.get("VSCMD_ARG_TGT_ARCH", "").lower() != "x64":
        raise RuntimeError("MSVC target is not x64")
    return result


# Every synthetic app symbol has its real calling convention and parameter
# types. Any premature application call aborts the fixture process: neither
# a fake host nor an actual historical library can make a negative pass.
STUB = r'''#include "rune_bridge.h"
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define EXPORT /* Export exactly the selected names via the fixture .def. */
#pragma warning(disable: 4100)
#else
#define EXPORT __attribute__((visibility("default")))
#endif
/* Generate correctly typed traps. Rename only the explicitly omitted symbols.
   The stamp itself is implemented separately below to control its response. */
#define rune_bridge_sdk_contract_v1 sentinel_not_the_stamp
#ifdef OMIT_FEATURE
#define rune_bridge_control_patch_v1 sentinel_not_the_feature
#endif
#define RUNE_SDK_APP(name, ret, args) EXPORT ret RUNE_BRIDGE_CALL name args { abort(); }
#define RUNE_SDK_DIAGNOSTIC(name, ret, args)
#include "rune_bridge_exports.inc"
#undef RUNE_SDK_APP
#undef RUNE_SDK_DIAGNOSTIC
#undef rune_bridge_sdk_contract_v1
#ifndef OMIT_STAMP
EXPORT int32_t RUNE_BRIDGE_CALL rune_bridge_sdk_contract_v1(uint8_t *out, uint32_t cap) {
    static const uint8_t bytes[] = RUNE_BRIDGE_CONTRACT_BYTES;
    if (!out) return -1;
    if (cap < sizeof bytes) return -8;
#ifdef PARTIAL_STAMP
    memcpy(out, bytes, sizeof bytes - 1); /* lies about the final output byte */
#else
    memcpy(out, bytes, sizeof bytes);
#endif
#ifdef WRONG_STAMP
    out[sizeof bytes - 1] ^= 0x80; /* catch prefix-only comparisons */
#endif
    return 0;
}
#endif
'''


def verify_trace(text, gui=False):
    lines = [row.split("\t") for row in text.splitlines()]
    assert lines[-1] == ["owner", "complete"], lines
    change = [json.loads(r[3]) for r in lines if r[:3] == ["event", "Editor", "change"]]
    state = [json.loads(r[2]) for r in lines if r[:2] == ["state", "Editor"]]
    stale = [json.loads(r[2]) for r in lines if r[:2] == ["stale", "unchanged"]]
    assert len(change) == len(state) == len(stale) == 1
    press_indices = [i for i, r in enumerate(lines) if r[:3] == ["event", "Apply", "press"]]
    assert len(press_indices) == (2 if gui and WIN else 1), lines
    assert state == stale and state[0]["text"] == change[0]["text"] == "\u03A9\u6F22\U0001F642"
    assert state[0]["caret"] == change[0]["caret"] == 3 and state[0]["rev"] == change[0]["rev"] == 1
    if gui:
        actions = [json.loads(r[3]) for r in lines if r[:3] == ["event", "Mode", "control_change"]]
        states = [json.loads(r[2]) for r in lines if r[:2] == ["state", "Mode"]]
        assert len(actions) == len(states) == 1
        ev, st = actions[0], states[0]
        assert ev["action"] == "select" and ev["key"] == st["widget"]["selected"] == "b"
        assert ev["generation"] == st["generation"] and ev["revision"] == st["revision"]
        assert [r for r in lines if r[0] == "close"] == [["close", "veto"], ["close", "allow"]]
        if WIN:
            # One physical trip through the same still-live window strictly
            # after the veto and before an eventual accepted close.
            assert lines.index(["close", "veto"]) < press_indices[-1] < lines.index(["close", "allow"]), lines
    return {"unicode_caret": 3, "edit_revision": state[0]["rev"], "stale_unchanged": True, "window": gui}


def run(args, cwd, env, code=0):
    p = S.run(list(map(str, args)), cwd=cwd, env=env, capture_output=True, timeout=90)
    merged = p.stdout + p.stderr
    if p.returncode != code:
        raise RuntimeError(f"{Path(args[0]).name}: expected {code}, got {p.returncode}\n{merged.decode('utf-8', 'replace')}")
    return merged.decode("utf-8", "replace")


def check_header_source(manifest):
    # Independent compiler oracle, not text matching or the header generator.
    ctype = dict(host="RuneHost *", context="void *", event_callback="RuneEventCallback",
                 close_query="RuneCloseQuery", utf8="const char *", utf8_out="char *",
                 bytes="const uint8_t *", bytes_out="uint8_t *", u32="uint32_t",
                 u32_out="uint32_t *", u64_out="uint64_t *", size="size_t", f32="float",
                 animation_info="RuneAnimationInfo *", code="int32_t", void="void",
                 u64="uint64_t", uintptr="uintptr_t", embed_surface="const RuneEmbedSurfaceV1 *",
                 embed_input="const RuneEmbedInputV1 *", embed_input_v2="const RuneEmbedInputV2 *",
                 embed_input_v1_value="RuneEmbedInputV1", embed_wake="RuneEmbedWakeV1", embed_popup_snapshot="RuneEmbedPopupSnapshotV1 *",
                 table_cell_claim="RuneTableCellClaimV1 *", table_cell_reply="RuneTableCellReplyV1 *")
    doc = json.loads(manifest.read_text(encoding="utf-8"))
    lines = ['#define RUNE_BRIDGE_ENABLE_DIAGNOSTICS 1', '#include "rune_bridge.h"',
             '#include "rune_bridge.h"', '_Static_assert(sizeof(void*) == 8 && sizeof(size_t) == 8, "SDK x64");']
    for name, value in doc["status"].items():
        lines.append(f'_Static_assert(RUNE_BRIDGE_{name} == {int(value)}, "{name}");')
    for struct, spec in doc["structs"].items():
        lines.append(f'_Static_assert(sizeof({struct}) == {spec["size"]} && _Alignof({struct}) == {spec["alignment"]}, "{struct}");')
        for field, t, offset in spec["fields"]:
            if t == "popup_rects33":
                lines.append(f'_Static_assert(offsetof({struct}, {field}) == {offset} && '
                             f'sizeof((({struct}*)0)->{field}) == 33 * sizeof(RuneEmbedPopupRectV1) && '
                             f'_Generic(&((({struct}*)0)->{field}[0]), RuneEmbedPopupRectV1*:1, default:0), "{field}");')
                continue
            if t == "bytes256":
                lines.append(f'_Static_assert(offsetof({struct}, {field}) == {offset} && '
                             f'sizeof((({struct}*)0)->{field}) == 256 && '
                             f'_Generic(&((({struct}*)0)->{field}[0]), uint8_t*:1, default:0), "{field}");')
                continue
            lines.append(f'_Static_assert(offsetof({struct}, {field}) == {offset} && '
                         f'_Generic((({struct}*)0)->{field}, {ctype[t]}:1, default:0), "{field}");')
    def assert_sig(expr, label, sig):
        ret = ctype[sig["result"]]
        args = ", ".join(ctype[t] for _, t in sig["args"]) or "void"
        lines.append(f'_Static_assert(_Generic({expr}, {ret} (RUNE_BRIDGE_CALL *)({args}):1, default:0), "{label}");')
    for name, sig in doc["callbacks"].items():
        assert_sig(f'({name})0', name, sig)
    for sig in doc["exports"]:
        name = sig["name"]
        assert_sig("&" + name, name, sig)
    lines.append("int main(void) { return 0; }")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk", type=Path)
    parser.add_argument("library", nargs="?", type=Path)
    parser.add_argument("work", type=Path)
    parser.add_argument("--prepare-only", action="store_true", help="compile and run all fresh negatives; no current lib needed")
    parser.add_argument("--gui", action="store_true", help="also drive a real window on a private display")
    args = parser.parse_args()
    sdk = args.sdk.resolve(strict=True)
    lib = args.library.resolve(strict=True) if args.library else None
    if (lib is None) != args.prepare_only or (lib is None and args.gui):
        parser.error("Provide the matching library, or choose --prepare-only without --gui.")
    if (sdk / ".git").exists() or (sdk / "src/lib.rs").exists():
        parser.error("SDK must be an extracted distribution, not the source checkout")
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=False)
    include, sources = sdk / "include", sdk / "examples/c"
    inputs = [*(include / f for f in HEADERS), *(sources / f for f in FILES)]
    for p in inputs:
        if not p.is_file(): raise FileNotFoundError(p)
    base = os.environ.copy()
    base.update(TMP=str(work), TEMP=str(work), TMPDIR=str(work))
    env = msvc_env(base, work) if WIN else base
    cc = shutil.which("cl.exe", path=env["PATH"]) if WIN else env.get("CC", "cc")
    if not cc: raise RuntimeError("Missing x64 C compiler")
    flags = (["/nologo", "/std:c11", "/utf-8", "/W4", "/WX", "/O2", "/I" + str(include)]
             if WIN else ["-std=c11", "-O2", "-Wall", "-Wextra", "-Wpedantic", "-Werror", "-I", str(include)])
    exe = work / ("rune-example.exe" if WIN else "rune-example")
    out = ["/Fe:" + str(exe)] if WIN else ["-ldl", "-o", str(exe)]
    run([cc, *flags, sources / "rune_example.c", sources / "rune_loader.c", *out], work, env)
    # Compile an independent oracle for every published prototype, status, callback and C layout.
    header_check = work / "public-header.c"
    manifest = sdk / "sdk/rune_bridge_contract.json"
    header_check.write_text(check_header_source(manifest), encoding="ascii")
    inputs.append(manifest)
    run([cc, *flags, "/c" if WIN else "-c", header_check], work, env)
    if "RuneTableCellClaimV1" in json.loads(manifest.read_text("utf-8"))["structs"]:
        run([cc, *flags, "/c" if WIN else "-c", SOURCE / "owner_cell_contract.c"], work, env)
    if any(row["name"] == "rune_bridge_embed_popup_dismiss_v2" for row in json.loads(manifest.read_text("utf-8"))["exports"]):
        run([cc, *flags, "/c" if WIN else "-c", SOURCE / "checked_popup_contract.c"], work, env)
    if any(row["name"] == "rune_bridge_patch_button_faces_v1" for row in json.loads(manifest.read_text("utf-8"))["exports"]):
        run([cc, *flags, "/c" if WIN else "-c", SOURCE / "button_face_contract.c"], work, env)
    stub = work / "synthetic.c"
    stub.write_text(STUB, encoding="ascii")
    checks = {}
    missing = (work / "no-such-library").resolve()
    for tag, flag, fragment in [
        ("missing-file", None, "Cannot load module"),
        ("no-stamp", "OMIT_STAMP", "Missing local SDK export: rune_bridge_sdk_contract_v1"),
        ("wrong-final-byte", "WRONG_STAMP", "SDK contract mismatch"),
        ("partial-success", "PARTIAL_STAMP", "SDK contract mismatch"),
        ("missing-required-feature", "OMIT_FEATURE", "Missing local SDK export: rune_bridge_control_patch_v1"),
    ]:
        fake = missing
        if flag:
            fake = work / (tag + (".dll" if WIN else ".so"))
            opts = (["/D" + flag, "/LD", str(stub), "/Fe:" + str(fake)] if WIN else
                    ["-D" + flag, "-fPIC", "-shared", "-Wno-unused-parameter", str(stub), "-o", str(fake)])
            if WIN:
                omit = {"OMIT_STAMP": "rune_bridge_sdk_contract_v1", "OMIT_FEATURE": "rune_bridge_control_patch_v1"}.get(flag)
                symbols = [row["name"] for row in json.loads(manifest.read_text("utf-8"))["exports"]
                           if row["group"] == "app" and row["name"] != omit]
                module_def = work / (tag + ".def")
                module_def.write_text("EXPORTS" + chr(10) + chr(10).join(symbols) + chr(10), encoding="ascii")
                opts.extend(["/link", "/DEF:" + str(module_def)])
            run([cc, *flags, *opts], work, env)
        error = run([exe, fake], work, env, 3)
        assert fragment in error, (tag, error)
        checks[tag] = fragment
    # Today's real digest need not contain zero. Prove a NOT-written zero in
    # a hypothetical future digest fails too. These tiny fabricated headers,
    # fixture and probe never build/use a product host or alter the actual SDK.
    alt = work / "synthetic-future"; alt.mkdir()
    for name in HEADERS:
        shutil.copyfile(include / name, alt / name)
    (alt / "rune_bridge_contract.h").write_text(
        "#define RUNE_BRIDGE_CONTRACT_SIZE 32u" + chr(10) +
        "#define RUNE_BRIDGE_CONTRACT_BYTES {" + ",".join(["0xa5"] * 31 + ["0x00"]) + "}" + chr(10),
        encoding="ascii")
    probe = alt / "probe.c"
    probe.write_text("""#include "rune_loader.h"
#include <stdio.h>
#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
    RuneLibrary api = {0}; char msg[512];
    if (argc != 2) return 2;
    if (rune_example_open(&api, argv[1], msg, sizeof msg)) { rune_example_close(&api); return 6; }
    puts(msg); return 3;
}
""", encoding="ascii")
    flags_alt = ([*flags[:-1], "/I" + str(alt), "/I" + str(sources)] if WIN
                 else [*flags[:-1], str(alt), "-I", str(sources)])
    probe_exe = alt / ("probe.exe" if WIN else "probe")
    probe_lib = alt / ("partial.dll" if WIN else "partial.so")
    opts = (["/DPARTIAL_STAMP", "/LD", str(stub), "/Fe:" + str(probe_lib),
             "/link", "/DEF:" + str(work / "partial-success.def")] if WIN else
            ["-DPARTIAL_STAMP", "-fPIC", "-shared", "-Wno-unused-parameter",
             str(stub), "-o", str(probe_lib)])
    run([cc, *flags_alt, *opts], alt, env)
    out = ["/Fe:" + str(probe_exe)] if WIN else ["-ldl", "-o", str(probe_exe)]
    run([cc, *flags_alt, probe, sources / "rune_loader.c", *out], alt, env)
    expected_error = "SDK contract mismatch"
    assert expected_error in run([probe_exe, probe_lib], alt, env, 3)
    checks["incomplete-future-zero-byte"] = expected_error
    assert "absolute library path" in run([exe, "rune_bridge.dll"], work, env, 3)
    result = {"compiler": cc, "negative_cases": checks, "relative_path_rejected": True,
              "inputs": {p.relative_to(sdk).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}}
    if lib:
        result["library_sha256"] = hashlib.sha256(lib.read_bytes()).hexdigest()
        positive = run([exe, lib], work, env)
        result["headless"] = verify_trace(positive)
        (work / "headless.trace").write_text(positive, encoding="utf-8")
        if WIN:
            # Never provoke a malformed-image dialog on the user's input desktop.
            from windows_loader_dialog import quiet_child
            bad = work / "invalid-test-library.dll"
            bad.write_bytes(b"non-PE fixture")
            scoped = work / "loader-error-mode.exe"
            run([cc, *flags, "/I" + str(sources), SOURCE / "CExternalLoaderErrorMode.c",
                 sources / "rune_loader.c", "/Fe:" + str(scoped)], work, env)
            observations = []
            for mode in (0, 0x8000):
                report = work / f"error-mode-{mode}.txt"
                witness = quiet_child(scoped, [bad, work / "wrong-final-byte.dll", lib, report, mode], work)
                lines = report.read_text(encoding="ascii").splitlines()
                expected = [f"before={mode},0", "bad_image=193", f"after_bad={mode},0",
                            f"after_wrong_stamp={mode},0", f"after_good={mode},0",
                            f"after_close={mode},0", "PASS"]
                assert lines == expected, lines
                observations.append(dict(witness, mode=mode, trace=lines))
            result["windows_error_mode"] = observations
        if args.gui:
            script = SOURCE / "CExternalWindow.py"
            run([sys.executable, "-B", script, exe, lib, work], work, env)
            result["gui"] = verify_trace((work / "window.trace").read_text(encoding="utf-8"), gui=True)
    (work / "c-consumer.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, ensure_ascii=True))


if __name__ == "__main__":
    main()
