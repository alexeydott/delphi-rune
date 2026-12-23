"""Synthetic LCL retail installation/preservation; no native compilation required."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys
import json

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
import stage_lcl_retail as lcl


class LclRetail(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.out = self.root / "out"
        self.out.mkdir()
        self.scratch = self.root / "scratch"
        self.scratch.mkdir()
        self.legal = {"LICENSE", "notices/RETAIL.json"}
        self.reused = []
        mockers = (patch.object(lcl.licensing, "install_retail", side_effect=self.install_notice),
                   patch.object(lcl.licensing, "verify_retail", side_effect=self.verify_notice))
        for mocker in mockers:
            mocker.start()
            self.addCleanup(mocker.stop)

    def verify_notice(self, out, **kwargs):
        self.assertTrue(all((out / p).is_file() for p in self.legal))
        return sorted(self.legal)

    def install_notice(self, args):
        self.assertEqual(args.compiler_version, "3.2.2")
        self.assertEqual(args.lcl_version, "4.4")
        self.reused.append(args.reuse_existing)
        (args.out / "LICENSE").write_text("Legal material")
        (args.out / "notices").mkdir(exist_ok=True)
        (args.out / "notices/RETAIL.json").write_text(json.dumps(sorted(
            p.name for p in args.out.iterdir() if p.name in lcl.licensing.PASCAL_RETAIL)))

    def prior(self):
        (self.out / "LICENSE").write_text("Legal material")
        (self.out / "notices").mkdir()
        (self.out / "notices/RETAIL.json").write_text("[]")
        (self.out / "librune_bridge.so").write_bytes(b"existing linked leaf")
        members = self.legal | {"librune_bridge.so"}
        (self.out / lcl.MANIFEST).write_text("".join(
            f"{lcl.digest(self.out / p)}  {p}\n" for p in sorted(members)),
            encoding="ascii", newline="\n")

    def build(self):
        lcl.prepare(self.out, self.scratch)
        compiled = self.scratch / "compiled"
        compiled.mkdir()
        (compiled / "RuneHybridLcl").write_bytes(b"new demo")

    def publish(self):
        lcl.publish(self.out, self.scratch, ["RuneHybridLcl"], "3.2.2", "4.4")

    def test_fresh_results_have_notice_and_manifest(self):
        self.build()
        self.publish()
        self.assertEqual(self.reused, [False])
        self.assertEqual(set(lcl.current(self.out)), self.legal | {"RuneHybridLcl"})

    def test_prior_native_leaf_preserved_and_proof_reused(self):
        self.prior()
        self.build()
        self.publish()
        self.assertEqual(self.reused, [True])
        self.assertEqual((self.out / "librune_bridge.so").read_bytes(), b"existing linked leaf")
        self.assertEqual(set(lcl.current(self.out)), self.legal | {"RuneHybridLcl", "librune_bridge.so"})

    def test_unlicensed_prior_rejected_before_demo(self):
        (self.out / "librune_bridge.so").write_bytes(b"old bare")
        with self.assertRaisesRegex(ValueError, "no verified retail"):
            lcl.prepare(self.out, self.scratch)
        self.assertFalse((self.out / "RuneHybridLcl").exists())

    def test_failed_notice_preflight_preserves_prior(self):
        self.prior()
        self.build()
        before = (self.out / lcl.MANIFEST).read_bytes()
        with patch.object(lcl.licensing, "install_retail", side_effect=ValueError("notice failure")):
            with self.assertRaisesRegex(ValueError, "notice failure"):
                self.publish()
        self.assertEqual((self.out / lcl.MANIFEST).read_bytes(), before)
        self.assertFalse((self.out / "RuneHybridLcl").exists())

    def test_write_failure_rolls_back_old_files(self):
        self.prior()
        self.build()
        before = (self.out / lcl.MANIFEST).read_bytes()
        replace = lcl.replace_member
        def fail(source, dest):
            if dest.name == lcl.MANIFEST and source.parent.name == "prospective":
                raise OSError("simulated installation failure")
            return replace(source, dest)
        with patch.object(lcl, "replace_member", side_effect=fail):
            with self.assertRaisesRegex(OSError, "simulated installation failure"):
                self.publish()
        self.assertEqual((self.out / lcl.MANIFEST).read_bytes(), before)
        self.assertEqual((self.out / "notices/RETAIL.json").read_text(), "[]")
        self.assertFalse((self.out / "RuneHybridLcl").exists())


if __name__ == "__main__":
    unittest.main()
