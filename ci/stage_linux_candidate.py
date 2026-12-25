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
import subprocess
import sys

import build_bridge_release as release
from build_fpc_native import verify_tree
from cargo_win64_artifacts import FEATURES
from package_private_sdk import read_native
import verify_native_contract as abi
import rune_date_patch_cache as date_cache


def stage(library: Path, cache: Path, notice_out: Path | None = None) -> None:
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

    # The receipt binds the active upstream source location. Replay the exact
    # patch set against that checkout before resolving candidate component texts.
    if notice_out is None:
        raise ValueError("A candidate retail build requires a new --notice-out directory")
    media = date_cache.ordinary_path(Path(report["engine"]["source_path"]))
    suffix = Path("crates/rune-media-av/src/video/linux/ffi/element.rs")
    upstream = media.parents[len(suffix.parts) - 1]
    with date_cache.owned_read_lease(upstream,[cache,release.ROOT/"target/linux"]):
        if media != upstream / suffix or release.digest(media) != release.MEDIA_SOURCE_SHA256:
            raise ValueError("The candidate media source does not identify the pinned patched Rune tree")
        with tempfile.TemporaryDirectory(prefix="native-notice-check-", dir=cache) as temporary:
            verify_tree(upstream, Path(temporary))
        toolchain = proof["toolchain"]
        command = [sys.executable, "-B", str(release.ROOT / "ci/distribution_notices.py"),
                   "candidate", "--receipt", str(receipt), "--toolchain", toolchain,
                   "--upstream", str(upstream), "--out", str(notice_out.resolve())]
        explicit_notice = os.environ.get("RUNE_RUST_STD_NOTICE")
        cached_notice = (cache / "rustup-home" / "toolchains" / toolchain /
                         "share/doc/rust/COPYRIGHT-library.html")
        if explicit_notice or cached_notice.is_file():
            command += ["--rust-std-notice", explicit_notice or str(cached_notice)]
        subprocess.run(command, check=True)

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
    ap.add_argument("--notice-out", required=True, type=Path,
                    help="New internal notice bundle directory for this exact ELF")
    args = ap.parse_args()
    try:
        stage(args.library, args.cache, args.notice_out)
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.CalledProcessError) as error:
        ap.exit(1, f"Could not use candidate library: {error}\n")
