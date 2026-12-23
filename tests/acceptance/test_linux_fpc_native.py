#!/usr/bin/env python3
"""Prove the local FPC release reuses a pristine, correctly patched Rune tree."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"ci"))
import build_fpc_native as native


class TestLinuxNativeSource(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.repo = self.root / "mirror"; self.repo.mkdir()
        self.cache = self.root / "cache"; self.cache.mkdir()
        self.patchfile = self.root / "benchmarks/rune-compare/media.patch"
        self.patchfile.parent.mkdir(parents=True)
        self.git("init","--quiet")
        self.git("config","core.autocrlf","false")
        a = self.repo / "element.rs"; a.write_bytes(b"before\n")
        b = self.repo / "untouched.rs"; b.write_bytes(b"other\n")
        (self.repo/".gitignore").write_bytes(b"*.local\n")
        self.git("add","element.rs","untouched.rs",".gitignore")
        self.git("-c","user.name=FPC build test","-c","user.email=test@example.invalid","commit","-qm","fixture")
        pin = self.git("rev-parse","HEAD").decode("ascii").strip()
        a.write_bytes(b"after\n"); self.patchfile.write_bytes(self.git("diff","--no-color","--","element.rs"))
        self.git("restore","element.rs")
        for p in (patch.object(native.release,"ROOT",self.root),
                  patch.object(native.release,"PIN",pin),
                  patch.object(native.release,"PATCHES",{"media.patch":hashlib.sha256(self.patchfile.read_bytes()).hexdigest()}),
                  patch.dict(os.environ)):
            p.start(); self.addCleanup(p.stop)
        os.environ.pop("RUNE_LINUX_PATCHED_SOURCE",None)

    def git(self,*args):
        return subprocess.check_output(["git","-C",str(self.repo),*args])

    def source(self):
        with native.source_stage(self.cache) as work:
            return native.verified_upstream(self.cache,work,str(self.repo))

    def test_patch_same_bytes_stable_mtimes_no_mutation_to_mirror(self):
        source = self.source(); elem = source / "element.rs"; stamp = elem.stat().st_mtime_ns
        self.assertEqual(elem.read_bytes(),b"after\n")
        self.assertEqual((self.repo / "element.rs").read_bytes(),b"before\n")
        self.assertEqual(self.source(),source); self.assertEqual(elem.stat().st_mtime_ns,stamp)

    def test_changed_unrelated_source_and_untracked_are_rejected(self):
        source = self.source()
        side = source / "untouched.rs"; side.write_bytes(b"wrong\n")
        with self.assertRaisesRegex(RuntimeError,"working tree"): self.source()
        side.write_bytes(b"other\n")
        extra = source / "undeclared.local"; extra.write_bytes(b"extra\n")
        with self.assertRaisesRegex(RuntimeError,"extra files"): self.source()
        self.assertEqual(extra.read_bytes(),b"extra\n")

    def test_explicit_unpatched_or_bad_hash_is_not_fixed_in_place(self):
        os.environ["RUNE_LINUX_PATCHED_SOURCE"] = str(self.repo)
        with self.assertRaisesRegex(RuntimeError,"working tree"): self.source()
        self.assertEqual((self.repo / "element.rs").read_bytes(),b"before\n")
        self.patchfile.write_bytes(self.patchfile.read_bytes()+b"\n")
        with self.assertRaisesRegex(RuntimeError,"hash mismatch"): self.source()

    def test_existing_or_aborted_stage_is_not_deleted(self):
        stage = self.cache/"fpc-native-source"; stage.mkdir(); note = stage/"user-note"; note.write_bytes(b"keep")
        with self.assertRaisesRegex(RuntimeError,"already exists"): self.source()
        self.assertEqual(note.read_bytes(),b"keep")


if __name__ == "__main__":
    unittest.main()
