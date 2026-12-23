"""Narrow, offline guards for candidate test leaves and resumable source provenance."""
from __future__ import annotations

import copy
import os
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"ci"))
import verify_private_candidate as verifier


class CandidateInputs(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve()
        self.stage=self.root/"stage"
        self.helper=self.stage/"crates/rune-frame-meter"
        (self.helper/"src").mkdir(parents=True)
        for name in ("Cargo.toml","src/lib.rs"):
            (self.helper/name).write_text(name,encoding="utf-8")
        self.target="x86_64-pc-windows-msvc" if os.name=="nt" else "x86_64-unknown-linux-gnu"
        self.exe=self.root/"cache"/self.target/"release/deps"/("rune_frame_meter-0123456789abcdef"+(".exe" if os.name=="nt" else ""))
        self.exe.parent.mkdir(parents=True)
        self.exe.write_bytes(b"fixture")
        self.message={"package_id":"id#meter","target":{"name":"rune_frame_meter","kind":["lib"],
            "crate_types":["lib"],"src_path":str(self.helper/"src/lib.rs")},"manifest_path":str(self.helper/"Cargo.toml"),
            "executable":str(self.exe),"filenames":[str(self.exe)],"profile":{"test":True},"features":[],"fresh":False}

    def leaf(self,m):
        return verifier.checked_test_leaf(m,"rune_frame_meter","id#meter",self.helper/"Cargo.toml",
            set(),self.root/"final",self.root/"cache",self.target)

    def test_correct_fresh_harness(self):
        self.assertEqual(self.leaf(self.message),self.exe)

    def test_each_identity_field_remains_required(self):
        for updates in ({"fresh":True},{"profile":{"test":False}},{"package_id":"id#other"},
                        {"features":["unreviewed"]},{"manifest_path":str(self.helper/"src/lib.rs")},
                        {"executable":None},{"filenames":[]},
                        {"target":dict(self.message["target"],kind=["bin"])},
                        {"target":dict(self.message["target"],src_path=str(self.helper/"Cargo.toml"))}):
            with self.subTest(updates=updates),self.assertRaises(RuntimeError):
                self.leaf(dict(copy.deepcopy(self.message),**updates))

    def test_cache_name_and_directory_are_not_optional(self):
        for changed in (self.exe.with_name("wrong.exe"),self.root/self.exe.name):
            changed.write_bytes(b"fixture")
            with self.assertRaises(RuntimeError):
                self.leaf(dict(self.message,executable=str(changed),filenames=[str(changed)]))

    def test_frozen_inventory_detects_injected_changed_and_missing_source(self):
        cfg=self.stage/"rune-patch.toml"; cfg.write_bytes(b"[patch]")
        peer=self.root/"canon-patch.toml"; peer.write_bytes(cfg.read_bytes())
        sources={p.relative_to(self.stage).as_posix():verifier.inventory.sha(p)
                 for p in self.helper.rglob("*") if p.is_file()}
        verifier.resume_source_inventory(self.stage,sources,peer)
        extra=self.stage/".cargo-config"
        extra.write_bytes(b"extra")
        with self.assertRaisesRegex(RuntimeError,"closure changed"): verifier.resume_source_inventory(self.stage,sources,peer)
        extra.unlink()
        cfg.write_bytes(b"[other]")
        with self.assertRaisesRegex(RuntimeError,"patch configuration"): verifier.resume_source_inventory(self.stage,sources,peer)
        cfg.write_bytes(peer.read_bytes())
        lib=self.helper/"src/lib.rs"; lib.write_bytes(b"changed")
        with self.assertRaisesRegex(RuntimeError,"Changed frozen source"): verifier.resume_source_inventory(self.stage,sources,peer)
        lib.unlink()
        with self.assertRaisesRegex(RuntimeError,"closure changed"): verifier.resume_source_inventory(self.stage,sources,peer)


if __name__=="__main__":
    unittest.main()
