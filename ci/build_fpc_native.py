#!/usr/bin/env python3
"""Build the FPC package's Linux library from the same pinned, patched sources as CI."""
from __future__ import annotations

import argparse
from contextlib import contextmanager, ExitStack
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import stat
import subprocess
import sys
import tempfile
import tomllib

import build_bridge_release as release
import cargo_win64_artifacts as witness
import native_release_paths as native_paths
import verify_native_contract as sdk_contract
import rune_date_patch_cache as date_cache

TARGET = "x86_64-unknown-linux-gnu"
MEDIA = "rune-media-av"


@contextmanager
def source_stage(cache):
    # The fixed private stage serializes source population and package staging.
    # mkdir is exclusive: never reuse/remove an existing checkout, lock or user file.
    cache = date_cache.ordinary_path(cache)
    work = date_cache.ordinary_path(cache / "fpc-native-source", missing_leaf=True)
    try:
        work.mkdir(mode=0o700)
    except FileExistsError as e:
        raise RuntimeError(f"Native build workspace already exists: {work}. Do not disturb a live build; inspect an interrupted run before moving it aside.") from e
    owner = work.stat()
    try:
        yield work
    finally:
        now = date_cache.ordinary_path(work).lstat()
        if (now.st_dev, now.st_ino) != (owner.st_dev, owner.st_ino) or not stat.S_ISDIR(now.st_mode):
            raise RuntimeError(f"Native workspace replaced; refusing to remove {work}")
        shutil.rmtree(work)


def git_source(mirror, cargo_home):
    if mirror:
        return mirror
    # Cargo has often fetched this exact revision already. git fetch uses only
    # its committed object, never local modifications in a developer checkout.
    for p in sorted((cargo_home / "git/checkouts").glob("rune-*/" + release.PIN[:7])):
        cmd = [*date_cache.git_prefix(p), "rev-parse", "--verify", "HEAD"]
        v = subprocess.run(cmd, capture_output=True, text=True, env=date_cache.clean_git_environment())
        if v.returncode == 0 and v.stdout.strip() == release.PIN:
            return str(p.resolve())
    return release.UPSTREAM


def verified_upstream(cache, work, mirror):
    # An explicitly shared tree is verified but never patched by this script.
    explicit = os.environ.get("RUNE_LINUX_PATCHED_SOURCE")
    key = date_cache.patch_key(release.PIN, release.PATCHES)
    upstream = Path(explicit).absolute() if explicit else cache / ("rune-source-" + key)
    if upstream.is_symlink():
        raise RuntimeError(f"Refusing a symlink for the patched source: {upstream}")
    if not upstream.exists():
        if explicit:
            raise RuntimeError(f"The requested patched Rune source does not exist: {upstream}")
        # Preserve the original SDK-owned cache pathname and Cargo path-crate
        # identities when upgrading the single reviewed predecessor. The
        # content-addressed current path is preferred if it already exists.
        transition = date_cache.configured_transition(release.ROOT, release.PIN, release.PATCHES)
        previous = transition.previous_owned_path(cache) if transition else None
        if previous is not None:
            transition.migrate(previous, work, owned_cache=cache)
            upstream = previous
        else:
            ephemeral = work / "fresh-upstream"
            release.prepare_upstream(ephemeral, mirror)
            verify_tree(ephemeral,work)
            # Same cache volume; never publish partial input.
            ephemeral.rename(upstream)
    upstream = date_cache.ordinary_path(upstream)
    if not upstream.is_dir():
        raise RuntimeError(f"Not a patched Rune source directory: {upstream}")
    verify_tree(upstream, work)
    return upstream


def verify_tree(upstream, work):
    # Exact complete whole-tree verification, shared with the local reviewed
    # DateField migration. No writes to the supplied source or its Git index.
    transition=date_cache.configured_transition(release.ROOT,release.PIN,release.PATCHES)
    if transition is not None:
        result=transition.classify(upstream,work)
        if result["state"]!="new":
            raise RuntimeError("Patched upstream working tree is not the exact current cumulative DateField state")
        return result["tree"]
    return date_cache.verify_tree(upstream, work, release.PIN, release.ROOT, release.PATCHES)


def compile_leaf(cargo, options, stage, shared, package, env):
    final = stage.parent / "cargo-final"
    manifest = (stage / "Cargo.toml").resolve(strict=True)
    expected = final / TARGET / "release/librune_bridge.so"
    # Cargo's dependency build-dir is shared, but its final-output directory
    # is private to this invocation. Never copy a best-guess file from that cache.
    cmd = [*cargo, "build", "--lib", *options, "--target-dir", str(final), "--message-format=json"]
    complete = script = False
    leaves, messages = [], []
    with subprocess.Popen(cmd, cwd=stage, env=env, stdout=subprocess.PIPE, text=True) as p:
        assert p.stdout is not None
        try:
            for line in p.stdout:
                m = json.loads(line); why = m.get("reason")
                if why == "compiler-message" and m["message"].get("rendered"):
                    print(m["message"]["rendered"], file=sys.stderr, end="")
                if why == "build-finished":
                    complete = m.get("success") is True
                if why == "compiler-artifact":
                    messages.append(m)
                if m.get("package_id") != package:
                    continue
                if why == "build-script-executed":
                    witness.checked_script(m, shared, env["RUNE_BRIDGE_BUILD_INPUT_ID"]); script = True
                if why == "compiler-artifact" and m["target"]["name"] == "rune_bridge":
                    if (Path(m["manifest_path"]).resolve(strict=True) != manifest or
                        Path(m["target"]["src_path"]).resolve(strict=True) != stage / "src/lib.rs" or
                        "cdylib" not in m["target"]["crate_types"] or m["fresh"] is not False or
                        m["profile"]["test"] is not False or set(m["features"]) != witness.FEATURES):
                        raise RuntimeError("Cargo produced a different or stale Linux bridge")
                    leaves += [Path(name).resolve(strict=True) for name in m["filenames"] if name.endswith(".so")]
        except BaseException:
            p.kill(); p.wait()
            raise
        rc = p.wait()
    if rc or not complete or not script or leaves != [expected] or expected.is_symlink() or not expected.is_file():
        raise RuntimeError(f"Cargo did not verify a unique fresh Linux bridge (exit {rc})")
    (stage / "release-artifacts.jsonl").write_text("".join(json.dumps(m)+"\n" for m in messages), encoding="utf-8")
    with expected.open("rb") as f:
        ident = f.read(20)
    if ident[:6] != b"\x7fELF\x02\x01" or ident[16:20] != b"\x03\x00\x3e\x00":
        raise RuntimeError("The chosen library is not an x86-64 little-endian ELF shared object")
    return expected


def build(cache, mirror, resolve_only=False, notice_out=None):
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise RuntimeError("The local FPC package requires x86_64 Linux")
    if not resolve_only and notice_out is None:
        raise ValueError("A native retail build requires a new --notice-out directory")
    cache = date_cache.ordinary_path(cache)
    shared = Path(os.environ["CARGO_TARGET_DIR"]).resolve()
    shared.mkdir(parents=True, exist_ok=True)
    toolchain = tomllib.loads((release.ROOT/"Cargo.toml").read_text("utf-8"))["package"]["rust-version"]
    original = release.digest(release.ROOT/"Cargo.lock")
    mirror = git_source(mirror, Path(os.environ["CARGO_HOME"]))
    with ExitStack() as leases:
        work = leases.enter_context(source_stage(cache))
        explicit=os.environ.get("RUNE_LINUX_PATCHED_SOURCE")
        if explicit:
            external=date_cache.ordinary_path(Path(explicit))
            if external.parent!=cache:
                candidates=[release.ROOT/"target/linux",shared,shared.parent]
                leases.enter_context(date_cache.owned_read_lease(external,candidates))
        upstream = verified_upstream(cache, work, mirror)
        stage, cfg = release.stage_bridge(work, upstream)
        cargo = ["rustup", "run", toolchain, "cargo", "--config", str(cfg)]
        meta = ["metadata","--format-version","1","--filter-platform",TARGET,"--features",release.FEATURES]
        release.run(*cargo, *meta, cwd=stage, capture=True)
        if release.registry_entries(stage/"Cargo.lock") != release.registry_entries(release.ROOT/"Cargo.lock"):
            raise RuntimeError("The staged registry versions/checksums differ from the project Cargo.lock")
        md = json.loads(release.run(*cargo, *meta, "--locked", cwd=stage, capture=True))
        proof = release.resolved_media(md, upstream)
        package = md["resolve"]["root"]
        print(f"Verified {MEDIA} from {release.PIN}: {proof['source_sha256']} "
              f"(patch {proof['patch_sha256']}; {len(release.PATCHES)} pinned patches).", flush=True)
        if not resolve_only:
            files = [p for p in stage.rglob("*") if p.is_file()]
            source_id = witness.build_input_id(stage/"Cargo.toml", files)
            # The nonce affects only the OUT_DIR witness, never ELF metadata. It
            # forces this root (not all dependencies) to relink on repeated runs.
            fingerprint = hashlib.sha256(source_id.encode("ascii") + os.urandom(16)).hexdigest()
            env, roots = native_paths.release_environment(TARGET, shared, upstream)
            env.update(CARGO_BUILD_BUILD_DIR=str(shared), RUNE_BRIDGE_BUILD_INPUT_ID=fingerprint)
            options = ["--locked","--release","--target",TARGET,"--features",release.FEATURES]
            release.run(*cargo, "test", "--lib", *options, "--target-dir", str(work/"cargo-final"), cwd=stage, env=env)
            lib = compile_leaf(cargo, options, stage, shared, package, env)
            native_paths.verify_binary(lib, roots)
            sdk = sdk_contract.verify(lib)
            # Collect while the exact staged manifest, locked graph and successful
            # compiler-artifact records still exist. Fail before publishing an ELF.
            metadata = work / "locked-retail-metadata.json"
            metadata.write_text(json.dumps(md) + "\n", encoding="utf-8")
            release.run(sys.executable, "-B", release.ROOT / "ci/distribution_notices.py",
                        "collect", "--stage", stage, "--project-root", stage,
                        "--upstream", upstream, "--target", TARGET, "--toolchain", toolchain,
                        "--subject", "rune_bridge", "--metadata", metadata,
                        "--records", stage / "release-artifacts.jsonl", "--leaf", lib,
                        "--out", notice_out.resolve())
            dest = cache/"fpc-stage/librune_bridge.so"
            dest.parent.mkdir(parents=True,exist_ok=True)
            if dest.is_symlink() or (dest.exists() and not dest.is_file()):
                raise RuntimeError(f"Output is not a regular FPC-stage file: {dest}")
            with tempfile.TemporaryDirectory(prefix="fpc-native-",dir=dest.parent) as tmp:
                frozen = Path(tmp)/lib.name
                digest = witness.freeze(lib, frozen)
                frozen.chmod(0o755)
                os.replace(frozen, dest)
            print(f"Verified Linux library: {dest} ({digest}); SDK {sdk['abi_sha256']}", flush=True)
    if release.digest(release.ROOT/"Cargo.lock") != original:
        raise RuntimeError("The original Cargo.lock changed during the separate build")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--cache",type=Path,required=True,help="Existing project-local RUNE_LINUX_CACHE")
    ap.add_argument("--rune-repo",default=os.environ.get("RUNE_LINUX_RUNE_REPO"),help="Optional existing Git mirror; the exact revision and patches are always verified")
    ap.add_argument("--resolve-only",action="store_true",help="Verify actual locked dependency selection; do not compile or publish a library")
    ap.add_argument("--notice-out", type=Path, help="New internal notice bundle directory for this exact ELF")
    v = ap.parse_args()
    if not v.resolve_only and v.notice_out is None:
        ap.error("--notice-out is required for a native retail build")
    build(v.cache, v.rune_repo, v.resolve_only, v.notice_out)
