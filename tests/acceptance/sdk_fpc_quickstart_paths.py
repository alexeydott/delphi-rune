"""Exercise the quick start with exact POSIX filename bytes and no installed Rune library."""
import argparse
import errno
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from fpc_path_consumers import check_controller_paths


def link_or_copy(source, destination):
    try:
        os.link(source, destination)
    except OSError as exc:
        if exc.errno not in (errno.EXDEV, errno.EPERM, errno.EOPNOTSUPP):
            raise
        shutil.copyfile(source, destination)


def run(sdk, lib, out):
    if not sys.platform.startswith("linux"):
        raise ValueError("This test targets the Linux FPC quick start")
    sdk, lib, out = sdk.resolve(strict=True), lib.resolve(strict=True), out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    example = sdk / "examples/pascal/RuneSdkExample.dpr"
    with tempfile.TemporaryDirectory(dir=out, prefix="consumer-") as scratch:
        work = Path(scratch)
        units = work / "units"
        units.mkdir()
        build = subprocess.run(["fpc", "-B", "-O2", "-Xs", "-Fu" + str(sdk / "delphi"),
                                "-Fi" + str(sdk / "delphi"), "-FU" + str(units), "-FE" + str(work),
                                str(example)], cwd=work, text=True, capture_output=True, timeout=90)
        log = build.stdout + build.stderr
        (out / "compile.log").write_text(log, encoding="utf-8")
        if build.returncode or any("RuneSdkExample.dpr(" in row and "warning:" in row.lower()
                                   for row in log.splitlines()):
            raise RuntimeError(log)
        exe = os.fsencode(work / "RuneSdkExample")
        ascii_file = work / "ascii" / "librune_bridge.so"
        ascii_file.parent.mkdir()
        link_or_copy(lib, ascii_file)
        multibyte = os.fsencode(work) + b"/font-\xe5\xb7\xa5-\xd0\x96.so"
        invalid = os.fsencode(work) + b"/invalid-\xff.so"
        os.link(ascii_file, multibyte)
        os.link(ascii_file, invalid)
        cases = {
            "absolute-ascii": (os.fsencode(ascii_file), None),
            "absolute-utf8": (multibyte, None),
            "invalid-utf8": (invalid, "An absolute UTF-8 library filename is required"),
            "empty": (b"", "An existing absolute SDK library filename is required"),
            "directory": (os.fsencode(ascii_file.parent), "An existing absolute SDK library filename is required"),
            "missing": (os.fsencode(work / "missing.so"), "An existing absolute SDK library filename is required"),
            "relative": (b"ascii/librune_bridge.so", "An existing absolute SDK library filename is required"),
        }
        observations = {}
        for locale in ("C", "C.UTF-8"):
            # This existing fallback must never turn a failed explicit filename into a successful test.
            env = dict(os.environ, LC_ALL=locale, LANG=locale, RUNE_BRIDGE_LIB_PATH=str(lib))
            env.pop("LD_LIBRARY_PATH", None)
            for name, (arg, error) in cases.items():
                execution = subprocess.run([exe, arg], cwd=work, env=env, stdout=subprocess.PIPE,
                                           stderr=subprocess.STDOUT, timeout=20)
                message = execution.stdout.decode("utf-8", "replace").strip()
                if error is None:
                    valid = execution.returncode == 0 and message == "OK: one Accept/press callback, light theme"
                else:
                    valid = execution.returncode != 0 and error in message
                if not valid:
                    raise RuntimeError(f"{locale}/{name}: rc={execution.returncode}: {message}")
                observations[f"{locale}/{name}"] = execution.returncode
        observations.update(check_controller_paths(sdk, ascii_file, work))
        with lib.open("rb") as stream:
            digest = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
    result = {"status": "PASS", "cases": observations, "library_sha256": digest.hexdigest()}
    (out / "result.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"PASS: {len(observations)} Linux SDK argument, environment and controller path cases, no quick-start compiler warning")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk-root", type=Path, default=Path(__file__).resolve().parents[2],
                        help="repository or freshly extracted SDK root (default: repository)")
    parser.add_argument("--lib", type=Path, required=True, help="known matching Linux bridge library")
    parser.add_argument("--out", type=Path, required=True, help="new directory for compact receipts")
    args = parser.parse_args()
    run(args.sdk_root, args.lib, args.out)
