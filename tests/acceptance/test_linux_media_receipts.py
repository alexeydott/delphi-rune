"""Receipt-gate regressions; real frame capture is tested by LinuxRichMedia.py."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest

from LinuxRichMedia import completed_action, status_after, trace_cursor
from verify_linux_media_receipts import sha, verify


class TraceCursorTests(unittest.TestCase):
    @staticmethod
    def status(seq, ms, status):
        return {"seq": seq, "t_ms": ms, "kind": "control_status", "detail": {"status": status}}

    def test_native_playing_before_owner_receipt_is_not_lost(self):
        # CI 51372040267: the genuine native callback and press share a tick,
        # but the owner thread logs its successful readback one millisecond later.
        trace = [
            self.status(1, 4136, "playing"),
            {"seq": 2, "t_ms": 4136, "kind": "press", "id": "Run"},
            self.status(3, 4136, "playing"),
            {"seq": 4, "t_ms": 4137, "kind": "owner", "id": "Run", "press_seq": 2, "state": {}},
            self.status(5, 6824, "ended"),
        ]
        run = completed_action(trace, "Run", trace_cursor(trace[:1]))
        self.assertIs(run.press, trace[1])
        self.assertIs(run.owner, trace[3])
        self.assertIs(status_after(trace, "playing", run.press["seq"]), trace[2])
        self.assertIsNone(status_after(trace, "playing", run.owner["seq"]))
        self.assertIsNone(status_after(trace[:2], "playing", run.press["seq"]))
        self.assertIs(status_after(trace, "ended", trace[2]["seq"]), trace[-1])

    def test_prior_receipt_or_later_press_cannot_complete_this_action(self):
        trace = [
            {"seq": 1, "kind": "press", "id": "Run"},
            {"seq": 2, "kind": "press", "id": "Run"},
            {"seq": 3, "kind": "owner", "id": "Run", "press_seq": 1},
            {"seq": 4, "kind": "press", "id": "Run"},
            {"seq": 5, "kind": "owner", "id": "Run", "press_seq": 4},
        ]
        self.assertIsNone(completed_action(trace, "Run", after=1))
        trace.append({"seq": 6, "kind": "owner", "id": "Run", "press_seq": 2})
        self.assertIs(completed_action(trace, "Run", after=1).owner, trace[-1])

    def test_hide_requires_a_new_pause_even_with_identical_clock_values(self):
        trace = [self.status(1, 4400, "paused"), self.status(2, 4400, "playing")]
        before_hide = trace_cursor(trace)
        self.assertIsNone(status_after(trace, "paused", before_hide))
        trace.append(self.status(3, 4400, "paused"))
        self.assertIs(status_after(trace, "paused", before_hide), trace[-1])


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
