"""Run the hosted Windows verification/packaging path against an existing Win64 DLL, without Cargo."""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import tomllib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import build_bridge_release as release
import native_release_paths


def exercise(library, scratch, *, fail_after_contract):
    with tempfile.TemporaryDirectory(prefix="source-", dir=scratch) as name:
        work = Path(name)
        lib = work / "bridge" / "verified-native" / "rune_bridge.dll"
        lib.parent.mkdir(parents=True)
        shutil.copyfile(library, lib)
        fingerprint = release.digest(lib)
        if fail_after_contract:
            # Let the first real render succeed, then make the second PNG
            # destination unwritable. A pre-render verifier failure must NOT
            # count as the expected post-load error.
            (work / "ribbon-smoke.png").mkdir()
            try:
                release.check_payload(lib, work, True)
            except subprocess.CalledProcessError:
                report = json.loads((work / "sdk-contract-check.json").read_bytes())
                if report["binary_sha256"] != fingerprint:
                    raise RuntimeError("Failure did not follow successful ABI verification")
                if not (work / "smoke.png").read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
                    raise RuntimeError("Failure did not follow a real native render")
            else:
                raise RuntimeError("A failed native smoke was accepted using its SDK receipt")
        else:
            report = release.check_payload(lib, work, True)
            if report["binary_sha256"] != fingerprint:
                raise RuntimeError("Verification did not bind the staged library")
            if not (work / "ribbon-smoke.png").is_file() or not (work / "atlas-ribbon.png").is_file():
                raise RuntimeError("Native smoke outputs are missing")
            manifest = tomllib.loads((ROOT / "Cargo.toml").read_text("utf-8"))["package"]
            privacy = native_release_paths.verify_binary(lib, [(str(scratch), "/rune-build/test")])
            release.package(scratch / "out", lib, manifest["version"], "x86_64-pc-windows-msvc",
                            manifest["rust-version"], report, privacy)
    if work.exists():
        raise RuntimeError(f"Staged library survived normal TemporaryDirectory cleanup: {work}")
    if not fail_after_contract:
        with zipfile.ZipFile(scratch / "out" / f"rune-bridge-v{manifest['version']}-win64.zip") as archive:
            with archive.open("rune_bridge.dll") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != fingerprint:
                    raise RuntimeError("The published archive did not retain the verified library")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    parser.add_argument("--failure-only", action="store_true",
                        help="Hosted CI already exercises successful packaging and cleanup")
    args = parser.parse_args()
    if sys.platform != "win32":
        parser.error("requires native Win64 Python")
    target = ROOT / "target" / "cleanup-regression"
    target.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target) as scratch:
        if not args.failure_only:
            exercise(args.library.resolve(strict=True), Path(scratch), fail_after_contract=False)
            print("Verified package; source directory removed while the release parent is alive", flush=True)
        exercise(args.library.resolve(strict=True), Path(scratch), fail_after_contract=True)
        print("Native smoke failure propagated; its source directory was removed too", flush=True)


if __name__ == "__main__":
    main()
