#!/usr/bin/env python3
"""Stage an individually accepted Linux library for a Pascal-only demonstration rebuild."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

import build_bridge_release as release
from cargo_win64_artifacts import FEATURES
from package_private_sdk import read_native
import verify_native_contract as abi


def stage(library: Path, cache: Path) -> None:
    if not library.is_absolute() or library.is_symlink():
        raise ValueError("--prebuilt-bridge requires the absolute regular ELF from a local candidate")
    library = library.resolve(strict=True)
    if library.name != "librune_bridge.so" or library.parent.name != "verified-native":
        raise ValueError("expected verified-native/librune_bridge.so from verify_private_candidate.py")
    receipt = library.parent.parent / "candidate-complete.json"
    report = json.loads(receipt.read_bytes())
    for field in ("suite", "oracle"):
        if not re.fullmatch(r"test result: ok\. [1-9]\d* passed; 0 failed;.*", report[field]):
            raise ValueError(f"no passing {field} result in the native candidate")
    if Path(report["leaves"]["rune_bridge"]["path"]).resolve(strict=True) != library:
        raise ValueError("the receipt was issued for a different library")
    _, expected = abi.contract()
    data, proof, _, _ = read_native("linux-x64", library, receipt, expected.hex())
    if (release.ROOT / "crates/rune-frame-meter/Cargo.toml").is_file():
        meter = receipt.parent / "verified-meter-tests"
        if (not re.fullmatch(r"test result: ok\. [1-9]\d* passed; 0 failed;.*", report.get("meter_suite", ""))
                or not meter.is_file() or release.digest(meter) != report.get("meter_test_sha256")):
            raise ValueError("no verified private frame-meter test leaf")
    if (set(proof["features"]) != FEATURES or proof["rune_revision"] != release.PIN or
            proof["rune_patches"] != release.PATCHES or proof["rune_patch_order"] != list(release.PATCHES)):
        raise ValueError("the candidate was not built with the required Rune features and patches")
    if any(release.digest(release.ROOT / "benchmarks/rune-compare" / name) != h
           for name, h in release.PATCHES.items()):
        raise ValueError("a reviewed Rune patch changed in the checkout")

    # Use the native builder's input inventory, not a separately maintained list.
    # The generated dependency override is deliberately excluded from both hashes.
    with tempfile.TemporaryDirectory(prefix="native-input-check-", dir=cache) as temporary:
        work = Path(temporary)
        inputs, cfg = release.stage_bridge(work, work)
        files = sorted((p.relative_to(inputs).as_posix(), release.digest(p))
                       for p in inputs.rglob("*") if p.is_file() and p != cfg)
        digest = hashlib.sha256(json.dumps(files, separators=(",", ":")).encode()).hexdigest()
    if digest != proof["native_source_manifest_sha256"]:
        raise ValueError("native source inputs changed since candidate acceptance")

    # Check the exact bytes that will be used by all subsequent Pascal runs.
    dest = cache / "fpc-stage" / library.name
    with tempfile.NamedTemporaryFile(prefix=".verified-", suffix=".so", dir=dest.parent, delete=False) as out:
        pending = Path(out.name)
        try:
            out.write(data)
            out.close()
            current = abi.verify(pending, source_check=False)
            if current["binary_sha256"] != proof["sha256"] or current["abi_sha256"] != expected.hex():
                raise ValueError("the staged ELF or its live ABI differs from the candidate")
            pending.chmod(0o755)
            os.replace(pending, dest)
        finally:
            pending.unlink(missing_ok=True)
    print(f"Reusing accepted Linux ELF {proof['sha256']} from {proof['native_source']}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("library", type=Path)
    ap.add_argument("cache", type=Path)
    args = ap.parse_args()
    try:
        stage(args.library, args.cache)
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        ap.exit(1, f"Could not use candidate library: {error}\n")
