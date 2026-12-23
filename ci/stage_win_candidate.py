#!/usr/bin/env python3
"""Verify the sealed Win64 bridge and Rust stress EXE for build-win64.ps1. Do not copy or execute either leaf here."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import tomllib

import build_bridge_release as release
import cargo_win64_artifacts as cargo
from package_private_sdk import json_read, read_native
import verify_native_contract as abi
from verify_private_candidate import FMX


def require(condition, message):
    if not condition:
        raise ValueError(message)


def regular(path: Path, *, directory=False):
    """Check original spelling and each existing component before following any candidate-owned name."""
    require(path.is_absolute() and ".." not in path.parts and not path.drive.startswith("\\\\"),
            f"expected absolute local path without traversal: {path}")
    for item in (*reversed(path.parents), path):
        attrs = item.lstat()
        require(not stat.S_ISLNK(attrs.st_mode) and not
                (getattr(attrs, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400)),
                f"links and reparse points are not allowed: {item}")
    require(stat.S_ISDIR(attrs.st_mode) if directory else stat.S_ISREG(attrs.st_mode),
            f"unexpected filesystem entry: {path}")
    return path


def local_source_digest(work: Path):
    # Reject redirected recursive input directories before the shared builder traverses them.
    # The complete accepted filename inventory comes from the actual stager below, not this check.
    for rel in ("Cargo.toml", "Cargo.lock", "build.rs", ".cargo/config.toml", "crates/rune-frame-meter/Cargo.toml",
                "examples/rust/render-stress/main.rs", "examples/pascal/RuneGuiDemo/assets/alpine.png",
                "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"):
        regular(release.ROOT / rel)
    for rel in ("src", "crates/rune-frame-meter/src"):
        root = regular(release.ROOT / rel, directory=True)
        for directory, dirs, files in os.walk(root, followlinks=False):
            for name in dirs:
                regular(Path(directory) / name, directory=True)
            for name in files:
                regular(Path(directory) / name)
    with tempfile.TemporaryDirectory(prefix="native-source-check-", dir=work) as temporary:
        root = Path(temporary)
        stage, generated_config = release.stage_bridge(root, root)
        rows = []
        for p in stage.rglob("*"):
            if not p.is_file() or p == generated_config:
                continue
            name = p.relative_to(stage)
            source = regular(release.ROOT / name)
            digest = release.digest(p)
            require(release.digest(source) == digest, f"source changed while reconstructing candidate input: {name}")
            rows.append((name.as_posix(), digest))
        return hashlib.sha256(json.dumps(sorted(rows), separators=(",", ":")).encode()).hexdigest()


def inspect_suite(base: Path, report, key, logfile, binary=None, required_names=()):
    summary = report[key]
    m = re.fullmatch(r"test result: ok\. ([1-9]\d*) passed; 0 failed; (\d+) ignored; 0 measured; (\d+) filtered out; finished in [0-9]+(?:\.[0-9]+)?s", summary)
    require(m is not None, f"no passing {key} summary")
    passed, ignored, filtered = (int(v) for v in m.groups())
    if key == "oracle":
        require(passed == 1 and ignored == 0, "oracle must execute exactly one native FMX comparison")
    else:
        require(filtered == 0 and passed >= len(required_names), f"incomplete {key}")
    lines = regular(base / logfile).read_text(encoding="utf-8").splitlines()
    require([line for line in lines if line.startswith("test result:")] == [summary],
            f"{logfile} does not match the sealed {key} result")
    for test in required_names:
        require(lines.count(f"test {test} ... ok") == 1,
                f"{logfile} is missing the accepted test {test}")
    if binary:
        name, digest_key = binary
        require(release.digest(regular(base / name)) == report[digest_key], f"wrong {name} digest")


def checked_leaves(receipt: Path, fresh_oracle: Path):
    regular(receipt)
    require(receipt.name == "candidate-complete.json", "expected the sealed candidate-complete.json, not candidate.json")
    regular(fresh_oracle)
    base = receipt.parent
    report = json_read(receipt.read_bytes())
    require(isinstance(report,dict) and isinstance(report.get("engine"),dict), "invalid sealed candidate or engine")
    # read_native consumes these siblings by name. Check all of them before opening any.
    for name in ("native-contract.json", "normal-dependencies-portable.json", "normal-dependencies.json",
                 "candidate.json", "media-compiler.json"):
        regular(base / name)
    require(release.digest(base/"candidate.json") == report["native_guard_receipt_sha256"],
            "sealed receipt does not identify its original candidate")
    require(release.digest(base/"media-compiler.json") == report["compiled_media_sha256"],
            "sealed receipt does not identify its media compiler proof")
    original = json_read((base/"candidate.json").read_bytes())
    require(isinstance(original,dict), "invalid original native guard report")
    # seal_native_receipt only adds upstream attestations and hashes; it cannot change the producer's votes or leaves.
    plain = {k:v for k,v in report.items() if k not in ("native_guard_receipt_sha256","compiled_media_sha256","engine")}
    plain["engine"] = {k:v for k,v in report["engine"].items() if k not in ("engine_revision","patches","patch_order")}
    require(plain == original, "sealed candidate fields differ from the original native guard report")
    require(report["target"] == cargo.TARGET, "wrong target for the Win64 stage")
    toolchain = tomllib.loads(regular(release.ROOT/"Cargo.toml").read_text("utf-8"))["package"]["rust-version"]+"-"+cargo.TARGET
    require(report["toolchain"] == toolchain, "unexpected Rust toolchain for the current checkout")
    require(sorted(report["features"]) == sorted(cargo.FEATURES), "unexpected or repeated native feature")
    require(set(report["leaves"]) == set(cargo.LEAVES), "expected exactly the canonical DLL and Rust stress EXE")
    leaves = {}
    for key, (_, _, name) in cargo.LEAVES.items():
        leaf = report["leaves"][key]
        path = regular(Path(leaf["path"]))
        require(path == base/"bridge"/"verified-native"/name, f"unexpected frozen {name} location")
        digest = release.digest(path)
        require(digest == leaf["sha256"], f"frozen {name} digest mismatch")
        leaves[key] = {"path":str(path), "sha256":digest}
    # Require the entire recorded root suite, the separate ignored test run and the private workspace helper's tests.
    inspect_suite(base,report,"suite","full.log",("verified-tests.exe","test_sha256"))
    inspect_suite(base,report,"oracle","oracle.log",
                  required_names=("layout::fmx::tests::real_delphi_fmx_layout_oracle",))
    inspect_suite(base,report,"meter_suite","meter-suite.log",("verified-meter-tests.exe","meter_test_sha256"),
                  ("tests::actual_frame_completions_are_counted_and_drain_to_zero",
                   "tests::passive_meter_retains_total_when_idle"))
    require(release.digest(fresh_oracle) == report["oracle_sha256"] == FMX,
            "fresh Delphi FMX oracle differs from the native test fixture")
    rows, expected = abi.contract()
    lib = Path(leaves["rune_bridge"]["path"])
    _, proof, _, _ = read_native("win64", lib, receipt, expected.hex())
    require(proof["rune_revision"] == release.PIN and proof["rune_patches"] == release.PATCHES and
            proof["rune_patch_order"] == list(release.PATCHES), "unexpected Rune revision, patches or patch order")
    for name, digest in release.PATCHES.items():
        require(release.digest(regular(release.ROOT/"benchmarks/rune-compare"/name)) == digest, f"local Rune patch differs: {name}")
    checked = json_read((base/"native-contract.json").read_bytes())
    abi.require_exact_exports(rows,checked["exports"])
    require(local_source_digest(fresh_oracle.parent) == proof["native_source_manifest_sha256"],
            "native input manifest differs from the current checkout")
    return {"leaves":leaves,"oracle_sha256":report["oracle_sha256"],"native_source":proof["native_source"]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("receipt",type=Path)
    parser.add_argument("fresh_oracle",type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(checked_leaves(args.receipt,args.fresh_oracle)))
    except (OSError, ValueError, TypeError, KeyError, RuntimeError) as e:
        parser.exit(1,f"Cannot reuse native Win64 candidate: {e}\n")
