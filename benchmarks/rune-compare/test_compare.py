import tempfile
import unittest
from collections import defaultdict
from pathlib import Path

from analysis_core import KINDS, analyze, backend_class, quantiles, read_trace
from run_compare import comparison


def fixture():
    x = defaultdict(list)
    x["meta"] = [("mode", "rune"), ("profile", "labels"), ("qpc_frequency", "1000")]
    x["build"] = [(10, 11, 800)]
    x["backend"] = [(100, "SoftwareCpu")]
    x["geometry"] = [(100, 960, 600, 96), (3200, 1040, 660, 96), (4200, 960, 600, 96)]
    x["scroll"] = [(100, 0), (1200, 476), (2200, 0)]
    x["frame"] = [(0, "encoded", 100, (960, 600, 96), 0)]
    d = {
        "mode": "rune",
        "qpc_frequency": 1000,
        "requested": "cpu",
        "trial": 1,
        "desktop": "visible",
        "geometry": {"initial_px": [960, 600], "dpi": 96},
        "steps": [],
        "resources": {},
        "interactions": [],
        "period_ms": 50,
        "budget_ms": 16.667,
        "exit_code": 0,
        "modules_valid": True,
        "scroll_pixels": {"pass_": True},
        "visible_masks": {"pass_": True},
        "geometry_controls": {"pass_": True},
        "gpu_samples": [{"adapters": [{"gpu_util_pct": 2}]}],
    }
    for i, (k, n) in enumerate(KINDS, 1):
        a = 100 + 100 * i
        d["steps"].append(
            {
                "seq": i,
                "phase": "measured",
                "target": a,
                "before_down": a + 1,
                "before_up": a + 3,
            }
        )
        x["op"].append((i, k, n, a + 4, a + 6, 0))
        x["frame"].append((i, "encoded", a + 8, (960, 600, 96), 0))
    for k, target, t, dim, y in [
        ("scroll", 476, 1200, (960, 600, 96), 476),
        ("scroll", 0, 2200, (960, 600, 96), 0),
        ("resize", [1040, 660], 3200, (1040, 660, 96), 0),
        ("resize", [960, 600], 4200, (960, 600, 96), 0),
    ]:
        d["interactions"].append(
            {
                "kind": k,
                "target": target,
                "start": t - 20,
                "settled_by": t + 50,
                "observed_client_px": list(dim[:2]),
            }
        )
        x["frame"].append((4, "encoded", t + 1, dim, y))
    return x, d


class T(unittest.TestCase):
    def test_exact(self):
        x, d = fixture()
        r = analyze(x, None, d)
        self.assertEqual(r["errors"], [])
        self.assertEqual(r["measured_counts"]["marked"], 4)
        self.assertEqual(r["by_operation"]["single"]["input_to_encoded_ms"]["p99"], 7)
        self.assertTrue(r["interaction_phases"]["scroll"]["verified"])
        self.assertTrue(r["interaction_phases"]["resize"]["verified"])
        self.assertIsNone(r["physical_frames_dropped"])
        self.assertFalse(r["comparison_eligible"])

    def test_no_time_only_match(self):
        x, d = fixture()
        del x["frame"][1]
        r = analyze(x, None, d)
        self.assertEqual(r["measured_counts"]["coalesced_applied_marker"], 1)
        self.assertNotIn("input_to_encoded_ms", r["by_operation"]["single"])

    def test_reject_bad_ops(self):
        for bad in ["missing", "extra", "bad_count", "bad_abi", "bad_time"]:
            with self.subTest(bad=bad):
                x, d = fixture()
                if bad == "missing":
                    del x["op"][0]
                elif bad == "extra":
                    x["op"].append(x["op"][-1])
                else:
                    a = list(x["op"][0])
                    a[{"bad_count": 2, "bad_abi": 5, "bad_time": 4}[bad]] = -1
                    x["op"][0] = tuple(a)
                self.assertFalse(analyze(x, None, d)["valid_cell_operations"])

    def test_no_stale_scroll(self):
        x, d = fixture()
        x["scroll"].insert(1, (1100, 476))
        r = analyze(x, None, d)
        self.assertFalse(r["interaction_phases"]["scroll"]["verified"])

    def test_gate(self):
        x, d = fixture()
        x["backend"] = [(100, "Unknown")]
        d["visible_masks"] = {}
        r = analyze(x, None, d)
        self.assertFalse(r["comparison_eligible"])
        self.assertGreaterEqual(len(r["errors"]), 2)

    def test_wrong_window_and_stage(self):
        x, d = fixture()
        x["frame"][2] = (2, "painted", 309, (850, 523, 96), 8)
        self.assertFalse(analyze(x, None, d)["valid_cell_operations"])

    def test_qpc_and_renderer(self):
        x, d = fixture()
        d["qpc_frequency"] += 1
        self.assertFalse(analyze(x, None, d)["valid_cell_operations"])
        self.assertEqual(backend_class("HardwareGpu DX12 RTX"), "hardware-gpu")
        self.assertEqual(
            backend_class("GPU hardware Direct2D TCanvasD2D"), "hardware-gpu"
        )
        self.assertEqual(backend_class("Auto"), "unknown")
        self.assertEqual(backend_class("SoftwareGpu Vulkan llvmpipe"), "software-gpu")

    def test_aggregate(self):
        x, d = fixture()
        r = analyze(x, None, d)
        self.assertFalse(
            comparison([r])["groups"]["labels-cpu"]["three_mode_measurement_eligible"]
        )

    def test_ambiguous_frames_and_resources(self):
        x, d = fixture()
        x["frame"][1] = (1, "encoded", 205, (960, 600, 96), 0)
        self.assertFalse(analyze(x, None, d)["valid_cell_operations"])
        x, d = fixture()
        r = analyze(x, None, d)
        self.assertFalse(r["comparison_eligible"])
        self.assertTrue(any("incomplete resource" in v for v in r["qualifications"]))

    def test_bad_profile(self):
        x, d = fixture()
        d["profile"] = "tiles"
        self.assertFalse(analyze(x, None, d)["valid_cell_operations"])

    def test_empty_quantiles(self):
        self.assertEqual(quantiles([])["p99"], None)
        self.assertEqual(quantiles([1, 2, 3, 4])["p50"], 2)

    def test_mismatch_withholds_all_request_attribution(self):
        x, d = fixture()
        x["op"].pop(0)
        r = analyze(x, None, d)
        self.assertEqual(r["by_operation"], {})
        self.assertEqual(r["semantic_rows"], [])

    def test_coalescence_across_cutoff_not_misclassified(self):
        x, d = fixture()
        x["frame"] = [f for f in x["frame"] if f[0] != 3]
        # All frames for 4 end beyond 499. They cannot establish coalescence before cutoff.
        printless = lambda t: {
            "tick": t,
            "cpu_100ns": 10,
            "private": 2,
            "working_set": 3,
            "peak_working_set": 4,
        }
        d["resources"]["measured"] = [printless(110), printless(499)]
        r = analyze(x, None, d)
        self.assertEqual(r["measured_counts"]["coalesced_applied_marker"], 0)
        self.assertEqual(r["measured_counts"]["trailing_unobserved_marker"], 2)

    def test_diagnostic_damage_excluded(self):
        x, d = fixture()
        x["meta"].append(("diagnostic_damage", "1"))
        self.assertFalse(analyze(x, None, d)["valid_cell_operations"])

    def test_400_only_one_observed_frame_never_ranks(self):
        x, d = fixture()
        x["op"] = []
        x["frame"] = x["frame"][:1]
        d["steps"] = []
        for i in range(1, 401):
            k, n = KINDS[(i - 1) % 4]
            t = 200 + i * 50
            d["steps"].append(
                {
                    "phase": "measured",
                    "seq": i,
                    "target": t,
                    "before_down": t + 1,
                    "before_up": t + 3,
                }
            )
            x["op"].append((i, k, n, t + 4, t + 6, 0))
        x["frame"].append((400, "encoded", 20300, (960, 600, 96), 0))
        r = analyze(x, None, d)
        self.assertEqual(r["measured_counts"]["marked"], 1)
        self.assertFalse(r["comparison_eligible"])

    def test_repeated_marker_during_different_backend(self):
        x, d = fixture()
        x["backend"] += [
            (230, "HardwareGpu Dx12 NVIDIA GeForce RTX 4060 Ti"),
            (250, "SoftwareCpu"),
        ]
        x["frame"].insert(2, (1, "encoded", 240, (960, 600, 96), 0))
        r = analyze(x, None, d)
        self.assertFalse(r["valid_cell_operations"])
        self.assertEqual(len(r["actual_backend"]), 2)

    def test_signed_nonprimary_monitor(self):
        from analysis_core import pack_screen

        self.assertEqual(pack_screen(-120, -30), 0xFFE2FF88)
        self.assertRaises(ValueError, pack_screen, 32768, 0)

    def test_mixed_gpu_and_reused_trial(self):
        from copy import deepcopy

        x, d = fixture()
        base = analyze(x, None, d)
        rows = []
        for mode in ("fmx", "bridge", "rune"):
            for i in range(1, 4):
                t = deepcopy(base)
                t.update(
                    mode=mode,
                    trial=i,
                    backend_class="hardware-gpu",
                    exe_sha256=mode,
                    adapter_identity="nvidia test one",
                    comparison_eligible=True,
                )
                rows.append(t)
        k = "labels-hardware-gpu"
        self.assertTrue(
            comparison(rows)["groups"][k]["three_mode_measurement_eligible"]
        )
        rows[0]["adapter_identity"] = "intel test two"
        self.assertFalse(
            comparison(rows)["groups"][k]["three_mode_measurement_eligible"]
        )
        rows[0]["adapter_identity"] = "nvidia test one"
        rows[0]["trial"] = 2
        self.assertFalse(
            comparison(rows)["groups"][k]["three_mode_measurement_eligible"]
        )

    def test_tiles_viewport_pixels(self):
        from PIL import Image, ImageDraw

        from scroll_images import check, top_values

        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp)
            bg = (21, 26, 34)
            off = (41, 69, 98)
            on = (57, 81, 108)
            top = Image.new("RGB", (960, 600), bg)
            bot = top.copy()
            dt, db = ImageDraw.Draw(top), ImageDraw.Draw(bot)
            seq = 4
            for i, bit in enumerate(top_values(seq)):
                y, x = divmod(i, 20)
                r = (30 + x * 44, 80 + y * 24, 73 + x * 44, 103 + y * 24)
                dt.rectangle(r, fill=on if bit else off)
                db.rectangle(r, fill=off)
            top.save(p / "witness-scroll-top.png")
            top.save(p / "witness-resize0.png")
            bot.save(p / "witness-scrolled.png")
            self.assertTrue(check(p, "tiles", 96, seq)["pass_"])
            top.save(p / "witness-scrolled.png")
            self.assertFalse(check(p, "tiles", 96, seq)["pass_"])

    def test_unresolved_cpu_time_is_not_zero_usage(self):
        from analysis_core import _rate_delta

        a = {
            "tick": 100,
            "cpu_100ns": 10,
            "private": 2,
            "working_set": 3,
            "peak_working_set": 3,
            "process_cycles": 1050,
        }
        b = a | {"tick": 200, "process_cycles": 5050}
        m = _rate_delta(a, b, 1000)
        self.assertIsNone(m["mean_cores"])
        self.assertIsNone(m["process_cpu_s"])
        self.assertTrue(m["cpu_time_counter_resolution_limited"])
        self.assertEqual(m["process_cycle_delta"], 4000)

    def test_csv_strict(self):
        with tempfile.TemporaryDirectory() as t:
            p = Path(t) / "sample.csv"
            p.write_text("frame,x,encoded,0\n")
            self.assertRaises(ValueError, read_trace, p)


if __name__ == "__main__":
    unittest.main()
