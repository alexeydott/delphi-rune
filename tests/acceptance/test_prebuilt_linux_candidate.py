"""A Pascal-only rebuild must not replace an accepted ELF on unverified input."""
from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
from stage_linux_candidate import stage


class CandidateFailureTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.lib = self.root / "verified-native/librune_bridge.so"
        self.lib.parent.mkdir()
        self.lib.write_bytes(b"\x7fELF\x02\x01" + bytes(2048))
        self.cache = self.root / "cache"
        self.current = self.cache / "fpc-stage/librune_bridge.so"
        self.current.parent.mkdir(parents=True)
        self.current.write_bytes(b"previous local bridge")
        self.receipt = self.root / "candidate-complete.json"
        self.report = dict(suite="test result: ok. 2 passed; 0 failed; 0 ignored",
                           oracle="test result: ok. 1 passed; 0 failed; 0 ignored",
                           leaves={"rune_bridge":{"path":str(self.lib),"sha256":"0"*64}})

    def tearDown(self):
        self.assertEqual(self.current.read_bytes(), b"previous local bridge")

    def test_missing_file(self):
        with self.assertRaises(FileNotFoundError):
            stage(self.root/"absent.so", self.cache)

    def test_final_unsealed_receipt_is_not_enough(self):
        (self.root/"candidate.json").write_text(json.dumps(self.report), encoding="utf-8")
        with self.assertRaises(FileNotFoundError):
            stage(self.lib, self.cache)

    def test_wrong_leaf_hash(self):
        self.receipt.write_text(json.dumps(self.report), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "do not match build receipt"):
            stage(self.lib, self.cache)

    def test_rejected_native_tests(self):
        self.report["oracle"] = "test result: FAILED. 0 passed; 1 failed"
        self.receipt.write_text(json.dumps(self.report), encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"no passing oracle"):
            stage(self.lib, self.cache)


if __name__ == "__main__":
    unittest.main()
