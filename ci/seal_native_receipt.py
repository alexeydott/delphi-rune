#!/usr/bin/env python3
"""Bind a finished native candidate to its verified upstream checkout and patch blobs."""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import os
import re
from pathlib import Path
import subprocess

import rune_date_patch_cache as date_cache
from native_inventory import sha
from verify_private_candidate import repo_git, require_pinned_input_paths, LICENSE_AWARE_PRODUCER_SCRIPTS


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def seal(candidate, upstream):
    upstream=date_cache.ordinary_path(upstream)
    root=Path(__file__).resolve().parents[1]
    caches=[root/"target",root/"target/linux"]
    for name in ("RUNE_LINUX_CACHE","CARGO_TARGET_DIR"):
        if os.environ.get(name):
            path=Path(os.environ[name])
            caches.extend((path,path.parent))
    with date_cache.owned_read_lease(upstream,caches):
        return _seal_unleased(candidate,upstream)


def _seal_unleased(candidate, upstream):
    candidate = candidate.resolve(strict=True)
    stage = candidate.parent
    upstream = upstream.resolve(strict=True)
    rec = json.loads(candidate.read_bytes())
    native_pin = rec["source"]
    repo = repo_git()
    # Licensed candidates pin the producer modules that the sealer imports.
    # Receipts from before the distribution-notice producer was introduced
    # keep their historical sealing contract. A committed verifier-only resume
    # repair remains allowed, just as on the original native build path.
    licensed = subprocess.run([*repo, "cat-file", "-e", native_pin + ":ci/distribution_notices.py"],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if licensed:
        date_cache_producer = ("ci/rune_date_patch_cache.py",) if subprocess.run(
            [*repo, "cat-file", "-e", native_pin + ":ci/rune_date_patch_cache.py"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0 else ()
        require_pinned_input_paths(native_pin, (
            *date_cache_producer,
            *LICENSE_AWARE_PRODUCER_SCRIPTS, "ci/verify_private_candidate.py",
            "ci/build_bridge_release.py", "ci/native_inventory.py", "ci/native_release_paths.py",
            "ci/build_fpc_native.py", "ci/cargo_win64_artifacts.py", "ci/verify_native_contract.py",
        ), allow_changed_verifier=True)
    # Read the expected build manifest and patch bytes from that COMMIT rather
    # than a later packaging checkout or a declared version in the artifact.
    program = subprocess.check_output([*repo, "show", native_pin + ":ci/build_bridge_release.py"])
    values = {}
    for statement in ast.parse(program).body:
        if isinstance(statement, ast.Assign) and len(statement.targets) == 1:
            name = statement.targets[0]
            if isinstance(name, ast.Name) and name.id in {"PIN", "PATCHES", "MEDIA_SOURCE_SHA256"}:
                values[name.id] = ast.literal_eval(statement.value)
    require(set(values) == {"PIN", "PATCHES", "MEDIA_SOURCE_SHA256"}, "Missing upstream pin or patches")
    observed = subprocess.check_output(["git", "-C", str(upstream), "rev-parse", "HEAD"], text=True).strip()
    require(observed == values["PIN"], "Wrong actual Rune HEAD")
    for p, expected in values["PATCHES"].items():
        obj = subprocess.check_output([*repo, "show", f"{native_pin}:benchmarks/rune-compare/{p}"])
        require(hashlib.sha256(obj).hexdigest() == expected, "Pinned Rune patch mismatch: " + p)
    engine = rec["engine"]
    projection = json.loads((stage / "media-resolution.json").read_bytes())
    require(all(engine[k] == projection[k] for k in ("manifest", "package_id", "source_path",
                                                      "source_sha256", "patch_sha256")),
            "Resolved media and candidate differ")
    source = Path(engine["source_path"]).resolve(strict=True)
    require(source == upstream / "crates/rune-media-av/src/video/linux/ffi/element.rs" and
            sha(source) == values["MEDIA_SOURCE_SHA256"] == engine["source_sha256"], "Wrong actual media source")
    compiler = json.loads((stage / "media-compiler.json").read_bytes())
    require(compiler["source_sha256"] == engine["source_sha256"] and
            any(a["name"].endswith(".rlib") for a in compiler["artifacts"]), "No compiler receipt for selected media")
    own = json.loads((stage / "native-contract.json").read_bytes())
    require(rec["native_contract_sha256"] == sha(stage / "native-contract.json") and
            rec["sdk_contract_sha256"] == own["abi_sha256"] and
            rec["leaves"]["rune_bridge"]["sha256"] == own["binary_sha256"], "Stale native ABI witness")
    require(rec["normal_dependencies_sha256"] == sha(stage / "normal-dependencies-portable.json"),
            "Stale resolved release-component inventory")
    for leaf in rec["leaves"].values():
        require(sha(leaf["path"]) == leaf["sha256"], "Native leaf differs from verified release")
    require("0 failed" in rec["suite"] and "1 passed; 0 failed" in rec["oracle"], "Missing final tests")
    # The current workspace has a separate private frame-meter test leaf.
    # Historical receipts from before that crate existed retain their old contract.
    meter_present = subprocess.run([*repo, "cat-file", "-e",
        native_pin + ":crates/rune-frame-meter/Cargo.toml"], stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL).returncode == 0
    if meter_present:
        suffix = ".exe" if rec["target"].endswith("-msvc") else ""
        meter = stage / ("verified-meter-tests" + suffix)
        summary = rec.get("meter_suite", "")
        require(re.fullmatch(r"test result: ok\. [1-9]\d* passed; 0 failed;.*", summary) is not None
                and meter.is_file() and sha(meter) == rec.get("meter_test_sha256")
                and summary in (stage/"meter-suite.log").read_text(encoding="utf-8"),
                "Missing or stale private frame-meter tests")
    rec["engine"] = {**engine, "engine_revision": observed, "patches": values["PATCHES"],
                     "patch_order": list(values["PATCHES"])}
    rec["compiled_media_sha256"] = sha(stage / "media-compiler.json")
    rec["native_guard_receipt_sha256"] = sha(candidate)
    # Keep the original result intact. Sealing the same bytes is idempotent.
    final = stage / "candidate-complete.json"
    payload = (json.dumps(rec, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")
    if final.exists():
        require(final.read_bytes() == payload, "Refusing to overwrite an existing different receipt")
    else:
        with final.open("xb") as f:
            f.write(payload)
    return final


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--upstream", required=True, type=Path)
    args = parser.parse_args()
    final = seal(args.candidate, args.upstream)
    print(sha(final), final)
