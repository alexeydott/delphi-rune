"""Build the canonical Win64 leaves from one exact staged manifest, never the shared DLL filename."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import native_release_paths as native_paths


class ArtifactError(RuntimeError):
    """Cargo did not prove which canonical leaves it built."""


TARGET = "x86_64-pc-windows-msvc"
FEATURES = {"live-render-switch", "bench-telemetry", "render-stress"}
LEAVES = {
    "rune_bridge": ("src/lib.rs", "cdylib", "rune_bridge.dll"),
    "RuneRenderStress": ("examples/rust/render-stress/main.rs", "bin", "RuneRenderStress.exe"),
}


def digest(path):
    with path.open("rb") as file:
        h = hashlib.sha256()
        for block in iter(lambda: file.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def build_input_id(manifest, files):
    # The stage's own identity forces just this package's build.rs (and therefore
    # both rustc leaves) to run even when another checkout has the same pkg/version
    # and older file mtimes. This is a Cargo fingerprint input, not DLL metadata.
    h = hashlib.sha256(os.fsencode(str(manifest)) + b"\0")
    for path in sorted(files):
        h.update(path.relative_to(manifest.parent).as_posix().encode() + b"\0")
        h.update(bytes.fromhex(digest(path)))
    return h.hexdigest()


def checked_script(message, shared, fingerprint):
    out = Path(message["out_dir"]).resolve(strict=True)
    receipt = out / "rune-bridge-build-input"
    if (not out.is_relative_to(shared) or not receipt.is_file()
            or receipt.read_text(encoding="ascii") != fingerprint):
        raise ArtifactError("the primary package build script belongs to another staged input")


def checked_leaf(msg, package, manifest, final):
    target = msg["target"]
    src, kind, filename = LEAVES[target["name"]]
    artifact = final / TARGET / "release" / filename
    if (msg.get("package_id") != package
            or Path(msg["manifest_path"]).resolve(strict=True) != manifest
            or Path(target["src_path"]).resolve(strict=True) != manifest.parent / src
            or kind not in target["kind"] or kind not in target["crate_types"]
            or msg.get("fresh") is not False or msg["profile"]["test"] is not False
            or set(msg["features"]) != FEATURES
            or sum(Path(f).resolve() == artifact for f in msg["filenames"]) != 1
            or (kind == "bin" and Path(msg.get("executable") or "").resolve() != artifact)
            or not artifact.is_file() or artifact.resolve() != artifact):
        raise ArtifactError(f"unverified {filename} from Cargo (fresh={msg.get('fresh')}, "
                            f"manifest={msg.get('manifest_path')}, features={msg.get('features')})")
    return artifact


def freeze(path, dest):
    # Cargo may hardlink files into target-dir; a separate regular file is an
    # immutable candidate with respect to later builds in the shared build-dir.
    with path.open("rb") as source, dest.open("xb") as frozen:
        shutil.copyfileobj(source, frozen, length=1 << 20)
    value = digest(dest)
    if value != digest(path):
        raise ArtifactError(f"{path.name} changed while copying the Cargo artifact")
    return value


def build(manifest, shared, toolchain, config=None):
    manifest = manifest.resolve(strict=True)
    stage = manifest.parent
    shared = shared.resolve(strict=True)
    if shared == stage or shared.is_relative_to(stage):
        raise ArtifactError("the shared dependency cache must not be inside the stage")
    final, frozen = stage / "cargo-finals", stage / "verified-native"
    if final.exists() or frozen.exists():
        raise ArtifactError("use a new project build stage; refusing to reuse a final-output directory")
    sources = [p for p in stage.rglob("*") if p.is_file()]
    fingerprint = build_input_id(manifest, sources)
    final.mkdir()
    frozen.mkdir()
    env, roots = native_paths.release_environment(TARGET, shared, native_paths.upstream_from_config(config))
    env.update(CARGO_BUILD_BUILD_DIR=str(shared), RUNE_BRIDGE_BUILD_INPUT_ID=fingerprint)
    # Keep the caller's working directory so the repository .cargo/config.toml,
    # including +crt-static, is active exactly as in the other build steps.
    cargo = ["rustup", "run", toolchain, "cargo"]
    if config is not None:
        cargo += ["--config", str(config.resolve(strict=True))]
    package = subprocess.check_output(
        [*cargo, "pkgid", "--locked", "--manifest-path", str(manifest)], env=env, text=True
    ).strip()
    if not package.startswith("path+file:"):
        raise ArtifactError(f"expected a local manifest, got {package}")
    # A previous installation may have cached an older build-script executable
    # which never subscribed to our env fingerprint. Touch only the private copy.
    # No source bytes (or release metadata) change. The OUT_DIR receipt below
    # still fails closed if a competing old build won the shared Cargo lock.
    os.utime(stage / "build.rs", None)
    command = [*cargo, "build", "--locked", "--release", "--target", TARGET,
               "--manifest-path", str(manifest), "--target-dir", str(final),
               "--features", "live-render-switch,bench-telemetry", "--lib", "--bin",
               "RuneRenderStress", "--message-format=json"]
    leaves, dependency_count, dependencies_rebuilt, finished = {}, 0, 0, False
    script_seen = False
    messages = []
    process = subprocess.Popen(command, stdout=subprocess.PIPE, text=True, encoding="utf-8", env=env)
    try:
        for line in process.stdout:
            m = json.loads(line)
            if m["reason"] == "compiler-message":
                sys.stderr.write(m["message"].get("rendered") or m["message"]["message"])
            elif m["reason"] == "build-finished":
                finished = m["success"] is True
            elif m["reason"] == "build-script-executed" and m["package_id"] == package:
                checked_script(m, shared, fingerprint)
                script_seen = True
            elif m["reason"] == "compiler-artifact":
                messages.append(m)
                name = m["target"]["name"]
                if m["package_id"] != package:
                    dependency_count += 1
                    dependencies_rebuilt += not m["fresh"]
                    continue
                if name not in LEAVES:  # e.g. this package's build.rs
                    continue
                if name in leaves:
                    raise ArtifactError(f"duplicate artifact for {name}")
                path = checked_leaf(m, package, manifest, final)
                dest = frozen / path.name
                leaves[name] = {"path": str(dest), "sha256": freeze(path, dest)}
        code = process.wait()
        if code or not finished or not script_seen or set(leaves) != set(LEAVES):
            raise ArtifactError(f"build incomplete (exit={code}, finished={finished}, "
                                f"script={script_seen}, leaves={sorted(leaves)})")
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
        process.stdout.close()
    (stage / "release-artifacts.jsonl").write_text("".join(json.dumps(m)+"\n" for m in messages), encoding="utf-8")
    privacy = {name: native_paths.verify_binary(leaf["path"], roots) for name, leaf in leaves.items()}
    return {"package": package, "manifest": str(manifest), "features": sorted(FEATURES), "privacy": privacy,
            "input_id": fingerprint, "leaves": leaves, "dependencies": dependency_count,
            "dependencies_rebuilt": dependencies_rebuilt}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--shared-build-dir", type=Path, required=True)
    parser.add_argument("--toolchain", required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.manifest, args.shared_build_dir, args.toolchain, args.config)))


if __name__ == "__main__":
    main()
