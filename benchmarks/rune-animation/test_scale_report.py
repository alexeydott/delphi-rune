"""Adversarial tests for diagnostic evidence when the normal Stop gate has failed."""

import unittest

from scale_report import first_run_diagnostic as extract


def case(second=False):
    rid = 2 if second else 1
    d = {
        "mode": "fmx",
        "requested": "cpu",
        "client": [960, 600],
        "dpi": 96,
        "modules_valid": True,
        "close_post_tick": 130,
        "memory": [],
    }
    if second:
        d["measurement"] = [40, 100]
    t = {
        "meta": {"qpc_frequency": "10"},
        "control_origin": [(10, "start", rid, "button")],
        "event": [(10, "start", rid), (135, "stop", rid)],
        "frame": [(42, "painted", 1, rid), (72, "painted", 2, rid)],
        "backend": [(2, "SoftwareCpu", "GDI+", "")],
        "geometry": [(3, 960, 600, 96)],
    }
    return t, d


class SalvageTests(unittest.TestCase):
    def test_fixed_warm_not_a_ui_pass(self):
        t, d = case()
        r = extract(t, d, (2.4, 6))
        self.assertEqual(
            (r["source_qpc"], r["source_run"], r["hz"]), ([34, 94], 1, 2 / 6)
        )

    def test_measurement_phase_wins_when_available(self):
        t, d = case(True)
        r = extract(t, d, (2.4, 6))
        self.assertEqual((r["source_qpc"], r["source_run"]), ([40, 100], 2))

    def test_unrelated_frames_never_substitute(self):
        t, d = case()
        t["frame"].append((60, "painted", 3, 2))
        self.assertIsNone(extract(t, d, (2.4, 6)))

    def test_backend_change_never_salvaged(self):
        t, d = case()
        t["backend"].append((66, "HardwareGpu", "D2D", "NVIDIA"))
        self.assertIsNone(extract(t, d, (2.4, 6)))

    def test_auto_start_or_closed_window_never_salvaged(self):
        t, d = case()
        t["control_origin"][0] = (10, "start", 1, "auto")
        self.assertIsNone(extract(t, d, (2.4, 6)))
        t, d = case()
        d["close_post_tick"] = 90
        self.assertIsNone(extract(t, d, (2.4, 6)))

    def test_zero_frame_not_reported_as_real_zero_fps(self):
        t, d = case()
        t["frame"].clear()
        self.assertIsNone(extract(t, d, (2.4, 6)))
