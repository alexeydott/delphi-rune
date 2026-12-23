"""Exercise wrong-leaf rejection; optional real two-manifest MSVC probe (no Rune build)."""
from __future__ import annotations

import argparse
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
import cargo_win64_artifacts as gate
import build_bridge_release as release
import native_release_paths as native_paths
from unittest.mock import patch


def exercise_media_resolution(base):
    """Merely having a patched checkout somewhere must not qualify a Git provider."""
    with tempfile.TemporaryDirectory(prefix="cargo-media-", dir=base) as tmp:
        tree = Path(tmp)
        media = tree / "crates/rune-media-av"
        manifest, rs = media / "Cargo.toml", tree / release.MEDIA_SOURCE
        rs.parent.mkdir(parents=True)
        rs.write_bytes(b"known patched provider")
        manifest.touch()
        decoy = tree / "original/Cargo.toml"
        decoy.parent.mkdir()
        decoy.touch()
        nodes = [{"id": "root", "deps": [{"pkg": "patched"}]},
                 {"id": "patched", "deps": []}, {"id": "cached", "deps": []}]
        meta = {"resolve": {"root": "root", "nodes": nodes},
                "packages": [{"id": "root", "name": "rune_bridge"},
                             {"id": "patched", "name": "rune-media-av", "source": None,
                              "manifest_path": str(manifest)},
                             {"id": "cached", "name": "rune-media-av", "source": "git+pinned",
                              "manifest_path": str(decoy)}]}
        check = unittest.TestCase().assertRaises
        with patch.object(release, "MEDIA_SOURCE_SHA256", release.digest(rs)):
            assert release.resolved_media(meta, tree)["package_id"] == "patched"
            for wrong in ([], [{"pkg": "cached"}], [{"pkg": "cached"}, {"pkg": "patched"}]):
                nodes[0]["deps"] = wrong
                with check(RuntimeError):
                    release.resolved_media(meta, tree)
            nodes[0]["deps"] = [{"pkg": "patched"}]
            rs.write_bytes(b"original provider")
            with check(RuntimeError):
                release.resolved_media(meta, tree)
    print("PASS reachable exact patched media; reject disconnected, original, ambiguous, or stale provider")


def exercise_bad_messages(base):
    with tempfile.TemporaryDirectory(prefix="cargo-msg-", dir=base) as tmp:
        stage = Path(tmp).resolve()
        src = stage / "src/lib.rs"
        src.parent.mkdir()
        src.touch()
        manifest = stage / "Cargo.toml"
        manifest.touch()
        final = stage / "final"
        dll = final / gate.TARGET / "release/rune_bridge.dll"
        dll.parent.mkdir(parents=True)
        dll.write_bytes(b"fixture")
        pkg = "path+" + stage.as_uri() + "#rune_bridge@0.4.8"
        good = dict(package_id=pkg, manifest_path=str(manifest), fresh=False,
                    features=sorted(gate.FEATURES), profile={"test": False}, filenames=[str(dll)],
                    target=dict(name="rune_bridge", src_path=str(src), kind=["cdylib", "rlib"],
                                crate_types=["cdylib", "rlib"]))
        assert gate.checked_leaf(good, pkg, manifest, final) == dll
        override = [
            {"fresh": True}, {"package_id": pkg + "other"}, {"features": ["render-stress"]},
            {"manifest_path": str(src)}, {"target": {**good["target"], "src_path": str(manifest)}},
            {"target": {**good["target"], "kind": ["bin"]}},
            {"target": {**good["target"], "crate_types": ["rlib"]}}, {"profile": {"test": True}},
            {"filenames": [str(stage / dll.name)]}, {"filenames": [str(dll), str(dll)]},
        ]
        for change in override:
            with unittest.TestCase().assertRaises(gate.ArtifactError):
                gate.checked_leaf({**good, **change}, pkg, manifest, final)
        report = {"out_dir": str(stage)}
        with unittest.TestCase().assertRaises(gate.ArtifactError):
            gate.checked_script(report, stage, "b" * 64)
        (stage/"rune-bridge-build-input").write_text("a" * 64)
        with unittest.TestCase().assertRaises(gate.ArtifactError):
            gate.checked_script(report, stage, "b" * 64)
        gate.checked_script(report, stage, "a" * 64)
        snap = stage / "frozen.dll"
        pinned = gate.freeze(dll, snap)
        dll.write_bytes(b"other build")
        assert gate.digest(snap) == pinned and gate.digest(dll) != pinned
        with unittest.TestCase().assertRaises(FileExistsError):
            gate.freeze(dll, snap)
    print(f"PASS rejected {len(override)} mismatched Cargo messages; missing/stale build-script receipts rejected, immutable copy and no overwrite")


def make_stage(root, label, value):
    project = root / label
    src = project / "src"
    src.mkdir(parents=True)
    (project / "Cargo.toml").write_text(
        '[package]\nname="rune_bridge"\nversion="0.4.8"\nedition="2021"\n[lib]\n'
        'crate-type=["cdylib","rlib"]\n[features]\nlive-render-switch=["render-stress"]\n'
        'render-stress=[]\nbench-telemetry=[]\n[dependencies]\nshared_probe={path="../shared"}\n'
        '[[bin]]\nname="RuneRenderStress"\npath="examples/rust/render-stress/main.rs"\n',
        encoding="utf-8")
    # Exercise the actual production build script, including the version resource.
    shutil.copyfile(Path(__file__).resolve().parents[2] / "build.rs", project / "build.rs")
    (src / "lib.rs").write_text(f'#[no_mangle] pub extern "C" fn leaf_value()->i32'
                                f'{{ shared_probe::base() + {value} }}\n')
    bin_dir = project / "examples/rust/render-stress"
    bin_dir.mkdir(parents=True)
    (bin_dir / "main.rs").write_text('fn main(){println!("{}",rune_bridge::leaf_value());}\n')
    return project / "Cargo.toml"


def native_value(path):
    if path.suffix.lower() == ".exe":
        return int(subprocess.check_output([str(path)], text=True))
    # Never leave a Windows DLL mapped while the temporary stage is removed.
    return int(subprocess.check_output([sys.executable, "-c",
        "import ctypes,sys; print(ctypes.CDLL(sys.argv[1]).leaf_value())", str(path)], text=True))


def exercise_cargo(base, toolchain):
    if os.name != "nt":
        raise RuntimeError("actual probe requires Windows with the pinned MSVC Rust toolchain")
    with tempfile.TemporaryDirectory(prefix="cargo-leaf-", dir=base) as tmp:
        d = Path(tmp).resolve()
        dep = d / "shared"
        (dep / "src").mkdir(parents=True)
        (dep / "Cargo.toml").write_text('[package]\nname="shared_probe"\nversion="0.1.0"\nedition="2021"\n')
        (dep / "src/lib.rs").write_text("pub fn base()->i32{100}\n")
        manifests = [make_stage(d, name, n) for name, n in [("A", 11), ("B", 22), ("B-warm", 22)]]
        old_a, old_b = (make_stage(d, name, n) for name, n in [("legacy-A",7),("legacy-B",8)])
        for old in (old_a, old_b):
            (old.parent / "build.rs").write_text('fn main(){println!("cargo:rerun-if-changed=build.rs");}')
        for manifest in [old_a, old_b, *manifests]:
            subprocess.run(["rustup", "run", toolchain, "cargo", "generate-lockfile", "--offline",
                            "--manifest-path", str(manifest)], check=True)
            # Old checkouts can have timestamps older than the shared cache.
            for f in manifest.parent.rglob("*"):
                if f.is_file():
                    os.utime(f, (1580000000, 1580000000))
        cache = d / "shared-intermediate"
        cache.mkdir()
        old_env = {**os.environ, "CARGO_BUILD_BUILD_DIR":str(cache)}
        old_env.pop("RUNE_BRIDGE_BUILD_INPUT_ID",None)
        for old in (old_a, old_b):
            dest = old.parent / "legacy-final"
            gate_args = ["rustup","run",toolchain,"cargo","build","--locked","--release","--target",gate.TARGET,
                         "--target-dir",str(dest),"--manifest-path",str(old),"--features","live-render-switch,bench-telemetry",
                         "--lib","--bin","RuneRenderStress","--message-format=json"]
            old_env, _ = native_paths.release_environment(gate.TARGET, cache, env=old_env)
            output = subprocess.check_output(gate_args,text=True,env=old_env)
            artifacts = [m for m in map(json.loads,output.splitlines()) if m.get("reason")=="compiler-artifact"]
            shared = next(m for m in artifacts if m["target"]["name"] == "shared_probe")
            assert shared["fresh"] == (old == old_b)
            v = native_value(dest / gate.TARGET / "release/rune_bridge.dll")
            # A future Cargo version may fix old provenance on its own.
            assert v in ((107,) if old == old_a else (107,108))
            if old == old_b:
                print(f"legacy B returned {v} (source=108); now migrating the same warm cache")
        records = [gate.build(m, cache, toolchain) for m in manifests]
        for record, expected in zip(records, (111, 122, 122)):
            for leaf in record["leaves"].values():
                path = Path(leaf["path"])
                assert native_value(path) == expected, (path, expected)
                assert gate.digest(path) == leaf["sha256"]
        assert [r["dependencies_rebuilt"] for r in records] == [0, 0, 0]
        assert [r["dependencies"] for r in records] == [1, 1, 1]
        assert len(list(cache.rglob("libshared_probe*.rlib"))) == 1
        assert len({r["input_id"] for r in records}) == 3
        with unittest.TestCase().assertRaises(gate.ArtifactError):
            gate.build(manifests[-1], cache, toolchain)
    print("PASS real same-name/same-version Win64 DLL + EXE: 111/122/122 after migrating the previous warm cache; reused "
          "dependency (one rlib), earlier frozen artifacts unchanged, old stage rejected")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("run acceptance without Python optimization")
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--tmp-dir", required=True, type=Path, help="existing project-local scratch parent")
    p.add_argument("--cargo", action="store_true", help="also compile the small offline MSVC fixture")
    p.add_argument("--toolchain", default="1.99.1-" + gate.TARGET)
    args = p.parse_args()
    exercise_bad_messages(args.tmp_dir)
    exercise_media_resolution(args.tmp_dir)
    if args.cargo:
        exercise_cargo(args.tmp_dir, args.toolchain)
