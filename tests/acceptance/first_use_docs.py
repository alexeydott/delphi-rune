"""Execute the copyable first-use Markdown recipes, including stale-output negative controls."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile

from CExternalSdk import msvc_env, verify_trace

ROOT = Path(__file__).resolve().parents[2]


def block(root, file, lang, marker):
    text = (root / file).read_text(encoding="utf-8-sig")
    parts = [m[2] for m in re.finditer(r"^(\x60{3}|~{3})" + lang + r"\n(.*?)^\1[ \t]*$", text, re.S | re.M)
             if marker in m[2]]
    if len(parts) != 1:
        raise RuntimeError(f"Expected one executable {lang} recipe for {marker} in {file}")
    return parts[0]


def run(root, lib, out):
    root, lib, out = root.resolve(strict=True), lib.resolve(strict=True), out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    win = os.name == "nt"
    cases = {}
    raw = root / "examples"
    env = os.environ.copy()
    for key in ("LD_PRELOAD", "LD_LIBRARY_PATH", "DISPLAY", "WAYLAND_DISPLAY", "RUNE_BRIDGE_LIB_PATH"):
        env.pop(key, None)
    with tempfile.TemporaryDirectory(prefix="first-use-", dir=out) as name:
        work = Path(name)
        env.update(TEMP=str(work), TMP=str(work), TMPDIR=str(work))
        if win:
            env = msvc_env(env, work)
        def execute(key, cwd, script, success, error=None):
            if win:
                cmd = cwd / "run-doc.cmd"
                cmd.write_bytes(("@echo off\r\n" + script.replace("\n", "\r\n")).encode("ascii"))
                args = [env["COMSPEC"], "/d", "/c", cmd.name]
            else:
                args = ["/bin/sh", "-c", script]
            result = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, timeout=60)
            text = result.stdout.decode("utf-8", "replace")
            if (result.returncode == 0) != success or (error and error not in text):
                raise RuntimeError(f"{key}: {result.returncode}\n{text}")
            cases[key] = result.returncode
            return text

        for layout in (("sdk",) if win else ("sdk", "checkout")):
            cwd = work / (layout + " path \u0416")
            cwd.mkdir()
            where = "bin" if layout == "sdk" else "build"
            leaf = cwd / where / ("win64" if win else "linux-x64") / lib.name
            leaf.parent.mkdir(parents=True)
            if win:
                try:
                    os.link(lib, leaf)
                except OSError:
                    shutil.copyfile(lib, leaf)
            else:
                leaf.symlink_to(lib)
            if layout == "sdk":
                # Only a layout marker in this test, not a release attestation.
                (cwd / "PROVENANCE.json").write_text("{}\n", encoding="ascii")
                shutil.copytree(root / "include", cwd / "include")
                shutil.copytree(raw / "c", cwd / "examples/c")
                recipe = block(root, "examples/c/README.md", "bat" if win else "sh", "rune_loader.c")
                verify_trace(execute("C successful headless example", cwd, recipe, True))
                csrc = cwd / "examples/c/rune_example.c"
                csrc.write_bytes(b"#error RUNE_DOC_STALE\n" + csrc.read_bytes())
                bad = execute("C compiler failure with existing executable", cwd, recipe, False, "RUNE_DOC_STALE")
                if "owner\tcomplete" in bad:
                    raise RuntimeError("The stale C executable ran")
            if win:
                continue
            (cwd / "delphi").mkdir()
            for item in (root / "delphi").iterdir():
                if item.is_file() and item.suffix.lower() in (".pas", ".inc"):
                    shutil.copyfile(item, cwd / "delphi" / item.name)
            for entry in ("RuneSdkExample.dpr", "RuneControllerDemo/RuneControllerDemo.dpr", "RuneMvvmExample/RuneMvvmExample.dpr"):
                dest = cwd / "examples/pascal" / entry
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(raw / "pascal" / entry, dest)
            if layout == "sdk":
                quick = block(root, "docs/PRIVATE-SDK.md", "sh", "RuneSdkExample.dpr")
                msg = "OK: one Accept/press callback, light theme"
                execute("Pascal successful headless example", cwd, quick, True, msg)
                dpr = cwd / "examples/pascal/RuneSdkExample.dpr"
                dpr.write_bytes(b"{$fatal RUNE_DOC_STALE}\n" + dpr.read_bytes())
                if msg in execute("Pascal compiler failure with existing executable", cwd, quick, False, "RUNE_DOC_STALE"):
                    raise RuntimeError("The stale Pascal executable ran")
            mvvm = block(root, "examples/pascal/RuneMvvmExample/README.md", "sh", "RuneMvvmExample.dpr")
            if layout == "checkout":
                mvvm = mvvm.replace("$PWD/bin/linux-x64/", "$PWD/build/linux-x64/")
            witness = "PASS: draft model, native edit readback and native Apply command"
            execute(layout + " MVVM source-only starter", cwd, mvvm, True, witness)
            mvvm_dpr = cwd / "examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr"
            mvvm_dpr.write_bytes(b"{$fatal RUNE_DOC_MVVM_STALE}\n" + mvvm_dpr.read_bytes())
            if witness in execute(layout + " MVVM compiler failure", cwd, mvvm, False, "RUNE_DOC_MVVM_STALE"):
                raise RuntimeError("Stale MVVM binary ran after a failed compilation")
            counter = block(root, "docs/HOST-CONTROLLER.md", "sh", "RuneControllerDemo.dpr")
            execute(layout + " headless counter", cwd, counter, True)
            png = cwd / "out/counter.png"
            data = png.read_bytes()
            if data[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", data[16:24]) != (480, 160):
                raise RuntimeError("Missing or invalid fresh counter image")
            png.unlink()
            dpr = cwd / "examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr"
            dpr.write_bytes(b"{$fatal RUNE_DOC_STALE}\n" + dpr.read_bytes())
            execute(layout + " counter compiler failure", cwd, counter, False, "RUNE_DOC_STALE")
            if png.exists():
                raise RuntimeError("A stale counter produced output after compiler failure")
            leaf.unlink()
            shell = counter + '\nrc=$?; printf "caller still running\\n"; exit "$rc"\n'
            result = execute(layout + " missing library leaves caller running", cwd, shell, False, "Missing library:")
            if "caller still running" not in result:
                raise RuntimeError("The documentation closed the calling shell")
    report = {"status": "PASS", "cases": cases, "native_sha256": hashlib.sha256(lib.read_bytes()).hexdigest()}
    (out / "result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"PASS: {len(cases)} literal first-use documentation cases")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk-root", type=Path, default=ROOT)
    parser.add_argument("--lib", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    run(args.sdk_root, args.lib, args.out)
