"""Receipt-gate regressions; real frame capture is tested by LinuxRichMedia.py."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest

from verify_linux_media_receipts import sha, verify


class MediaReceiptTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.library = self.root / "library.so"
        self.library.write_bytes(b"test staged library")
        self.reports = {}
        for name, policy in (("play", "auto"), ("bad-cursor", "auto"), ("cpu", "only")):
            parent = self.root / name / "case"
            parent.mkdir(parents=True)
            self.reports[name] = dict(passed=True, library_sha256=sha(self.library),
                                      policy=policy, observations={}, status_count=2)
        self.image = self.root / "play/case/teal.png"
        self.image.write_bytes(b"test image evidence")
        self.play = self.reports["play"]["observations"]
        self.play.update(remap_without_replay=True, blue_roi_pixels_changed=9,
                         explicit_resume_phases=["amber", "amber"],
                         terminal_phase="teal", terminal_image_sha256=sha(self.image),
                         ended_ms=5000, final_status="ended", final_transport="stopped",
                         final_position_ms=5000, explicit_resume_ms=2500,
                         resumed_playing_ms=2510, ended_callback_ms=5010)
        self.reports["play"]["status_callbacks"] = [
            {"kind": "control_status", "t_ms": 2510, "detail": {"status": "playing"}},
            {"kind": "control_status", "t_ms": 5010, "detail": {"status": "ended"}}]
        self.reports["bad-cursor"]["observations"] = {
            "error": "past the end", "duration_ms": 5000, "position_ms": 5000}
        self.reports["cpu"]["observations"] = {"error": "GPU surface required"}

    def validate(self):
        for name, r in self.reports.items():
            (self.root / name / "case/result.json").write_text(json.dumps(r), encoding="utf-8")
        with redirect_stdout(StringIO()):
            verify(self.root, self.library)

    def test_amber_only_early_probe_with_later_teal(self):
        self.validate()

    def test_early_teal_is_accepted_too(self):
        self.play["explicit_resume_phases"] = ["amber", "teal"]
        self.validate()

    def test_replay_from_blue_is_rejected(self):
        self.play["explicit_resume_phases"] = ["blue", "amber"]
        with self.assertRaises(ValueError):
            self.validate()

    def test_missing_late_teal_is_rejected(self):
        self.play.pop("terminal_phase")
        with self.assertRaises(ValueError):
            self.validate()

    def test_missing_or_changed_image_is_rejected(self):
        self.image.write_bytes(b"wrong image")
        with self.assertRaises(ValueError):
            self.validate()
        self.image.unlink()
        with self.assertRaises(ValueError):
            self.validate()

    def test_eos_before_resume_is_rejected(self):
        self.play["ended_callback_ms"] = 2000
        with self.assertRaises(ValueError):
            self.validate()

    def test_callback_missing_is_rejected(self):
        self.reports["play"]["status_callbacks"].pop()
        with self.assertRaises(ValueError):
            self.validate()

    def test_wrong_distribution_or_cpu_substitution_is_rejected(self):
        self.reports["play"]["library_sha256"] = "wrong"
        with self.assertRaises(ValueError):
            self.validate()
        self.reports["play"] = self.reports["cpu"].copy()
        with self.assertRaises(ValueError):
            self.validate()


if __name__ == "__main__":
    unittest.main()
