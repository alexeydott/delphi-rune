"""Linux candidate notice wiring must succeed before staging replacement bytes."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
import stage_linux_candidate as candidate


def digest(data):
    return hashlib.sha256(data).hexdigest()


class LicenseBeforeLeaf(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.cache = self.root / "cache"
        self.current = self.cache / "fpc-stage/librune_bridge.so"
        self.current.parent.mkdir(parents=True)
        self.current.write_bytes(b"old")
        self.lib = self.root / "candidate/verified-native/librune_bridge.so"
        self.lib.parent.mkdir(parents=True)
        self.data = b"new verified ELF"
        self.lib.write_bytes(self.data)
        self.receipt = self.lib.parent.parent / "candidate-complete.json"
        self.upstream = self.root / "upstream"
        media = self.upstream / "crates/rune-media-av/src/video/linux/ffi/element.rs"
        media.parent.mkdir(parents=True)
        media.write_bytes(b"reviewed patch postimage")
        toolchain = "1.99.1-x86_64-unknown-linux-gnu"
        self.std = (self.cache / "rustup-home/toolchains" / toolchain /
                    "share/doc/rust/COPYRIGHT-library.html")
        self.std.parent.mkdir(parents=True)
        self.std.write_bytes(b"placeholder for the shared notice verifier")
        self.notice_out = self.cache / "notice-bundle"
        passed = "test result: ok. 1 passed; 0 failed; 0 ignored"
        self.receipt.write_text(json.dumps({
            "suite": passed, "oracle": passed,
            "leaves": {"rune_bridge": {"path": str(self.lib)}},
            "engine": {"source_path": str(media)},
        }), encoding="utf-8")
        proof = {
            "features": sorted(candidate.FEATURES), "rune_revision": "a" * 40,
            "rune_patches": {}, "rune_patch_order": [], "sha256": digest(self.data),
            "native_source_manifest_sha256": digest(b"[]"), "native_source": "a" * 40,
            "toolchain": toolchain,
        }

        def stage_empty(work, upstream):
            stage = work / "bridge"
            stage.mkdir()
            cfg = stage / "rune-patch.toml"
            cfg.write_bytes(b"local path override")
            return stage, cfg

        patches = (
            patch.object(candidate.release, "ROOT", self.root),
            patch.object(candidate.release, "PIN", "a" * 40),
            patch.object(candidate.release, "PATCHES", {}),
            patch.object(candidate.release, "MEDIA_SOURCE_SHA256", digest(media.read_bytes())),
            patch.object(candidate.release, "stage_bridge", side_effect=stage_empty),
            patch.object(candidate.abi, "contract", return_value=(None, b"abi")),
            patch.object(candidate, "read_native", return_value=(self.data, proof, None, None)),
            patch.object(candidate.abi, "verify", return_value={
                "binary_sha256": digest(self.data), "abi_sha256": b"abi".hex(),
            }),
            patch.object(candidate, "verify_tree"),
            patch.dict(candidate.os.environ),
        )
        for p in patches:
            p.start()
            self.addCleanup(p.stop)
        candidate.os.environ.pop("RUNE_RUST_STD_NOTICE", None)

    def test_notice_failure_preserves_previous_native_leaf(self):
        def reject(command, *, check):
            self.assertTrue(check)
            self.assertEqual(self.current.read_bytes(), b"old")
            self.assertEqual(command[3], "candidate")
            self.assertEqual(Path(command[command.index("--receipt")+1]), self.receipt)
            self.assertEqual(Path(command[command.index("--upstream")+1]), self.upstream)
            self.assertEqual(Path(command[command.index("--rust-std-notice")+1]), self.std)
            self.assertEqual(Path(command[command.index("--out")+1]), self.notice_out)
            raise subprocess.CalledProcessError(1, command)

        with patch.object(candidate.subprocess, "run", side_effect=reject):
            with self.assertRaises(subprocess.CalledProcessError):
                candidate.stage(self.lib, self.cache, self.notice_out)
        self.assertEqual(self.current.read_bytes(), b"old")

    def test_no_notice_directory_is_rejected(self):
        with patch.object(candidate.subprocess, "run") as invoke:
            with self.assertRaisesRegex(ValueError, "requires a new --notice-out"):
                candidate.stage(self.lib, self.cache)
            invoke.assert_not_called()
        self.assertEqual(self.current.read_bytes(), b"old")

    def test_successful_notice_precedes_elf_replacement(self):
        def collect(command, *, check):
            self.assertTrue(check)
            self.assertEqual(self.current.read_bytes(), b"old")

        with patch.object(candidate.subprocess, "run", side_effect=collect) as invoke:
            candidate.stage(self.lib, self.cache, self.notice_out)
            invoke.assert_called_once()
        self.assertEqual(self.current.read_bytes(), self.data)


if __name__ == "__main__":
    unittest.main()
