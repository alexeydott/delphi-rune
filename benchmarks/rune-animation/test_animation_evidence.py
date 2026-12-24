"""Independent negative fixtures for suite identity, physical scene, Stop causality and measurement gates."""

import json
import tempfile
import unittest
from pathlib import Path

from PIL import Image

import test_animation as fixtures
from animation_evidence import (
    CORE,
    OBSERVER,
    SHARED,
    external_cpu,
    suite_identity,
    visible_identity,
)
from animation_pixels import BG, inspect_image, judge_pixels
from animation_trace import inspect_trial, proven_controls
from run_animation import aggregate
from test_animation import data


def source():
    return {
        "host": {"name": "SAME", "windows_build": 26100, "logical_cpus": 8},
        "harness_sha256": {k: "1" * 64 for k in CORE},
        "shared_driver_sha256": {k: "2" * 64 for k in SHARED},
    }


def new_rows():
    result = []
    for mode in ("fmx", "bridge", "rune"):
        base = {
            "mode": mode,
            "requested": "cpu",
            "count": 400,
            "grid": 20,
            "total": 400,
            "actual_backend": ("SoftwareCpu", mode, "CPU"),
            "client": [1440, 900],
            "dpi": 144,
            "suite_identity": suite_identity(source()),
            "exe_sha256": {"fmx": "3", "bridge": "4", "rune": "5"}[mode] * 64,
            "bridge_dll_sha256": "6" * 64 if mode == "bridge" else None,
            "actual_leg_period_ms": {"p50": 1000},
            "series": (8, 2.6, 0.4, 16.666, 1.6, 1.5),
        }
        result.append(
            dict(
                base,
                purpose="witness",
                repeat=1,
                visual_and_protocol_ok=True,
                button_lifecycle_proven=True,
                motion_fully_observed=True,
                models_passing_every_image=["srgb", "linear"],
                models_with_observed_terminal=["srgb"],
                visible_observer={"eligible": True, "identity": "7" * 64},
            )
        )
        for rep in (1, 2, 3):
            result.append(
                dict(
                    base,
                    purpose="timing",
                    repeat=rep,
                    process_identity=hex(rep)[2:] * 64,
                    performance_environment_ok=True,
                )
            )
    return result


class Methodology(unittest.TestCase):
    def test_four_modes_require_independent_skia_witness_and_runtime(self):
        rows = new_rows()
        skia = [dict(r, mode="fmx_skia", exe_sha256="a" * 64,
                     skia_dll_sha256="b" * 64) for r in rows if r["mode"] == "fmx"]
        result = aggregate(rows + skia)["cpu-400"]
        self.assertTrue(result["four_way_condition_matched"])
        self.assertFalse(result["three_way_condition_matched"])
        skia[0]["skia_dll_sha256"] = "c" * 64
        self.assertFalse(aggregate(rows + skia)["cpu-400"]["four_way_condition_matched"])
        self.assertFalse(aggregate(rows, ["fmx", "fmx_skia", "bridge", "rune"])["cpu-400"]["comparison_condition_matched"])

    def test_skia_module_identity_is_required(self):
        from animation_evidence import skia_runtime_valid
        row = {"mode": "fmx_skia", "skia_dll_sha256": "a" * 64,
               "skia_modules": [{"name": r"D:\bench\sk4d.dll", "sha256": "a" * 64}], "modules": []}
        self.assertTrue(skia_runtime_valid(row))
        self.assertFalse(skia_runtime_valid(dict(row, skia_modules=[])))
        self.assertFalse(skia_runtime_valid(dict(row, skia_dll_sha256="b" * 64)))
        self.assertFalse(skia_runtime_valid(dict(row, mode="fmx")))
        self.assertTrue(skia_runtime_valid({"mode": "fmx"}))

    def test_skia_adapter_normalization_is_not_generic(self):
        from run_animation import adapter_cohort
        dx = adapter_cohort("HardwareGpu", "Direct2D", "NVIDIA GeForce RTX 4060 Ti")
        self.assertEqual(dx, adapter_cohort("HardwareGpu", "Skia OpenGL", "NVIDIA GeForce RTX 4060 Ti/PCIe/SSE2"))
        self.assertNotEqual(dx, adapter_cohort("HardwareGpu", "Skia OpenGL", "NVIDIA GeForce RTX 4060/PCIe/SSE2"))
        self.assertNotEqual(dx, adapter_cohort("SoftwareGpu", "Skia OpenGL", "NVIDIA GeForce RTX 4060 Ti/PCIe/SSE2"))

    def test_quiet_baseline_but_noisy_measured_phase(self):
        t, d = data()
        d["host_cpu_samples"] = [4, 5]
        for s in d["memory"]:
            scale = s["tick"] + 2000
            s["os_cpu"] = (scale * 2000, scale * 70000, scale * 10000)
        q = inspect_trial(t, d)
        self.assertTrue(q["host_baseline_ok"])
        self.assertTrue(q["external_cpu_active"]["available"])
        self.assertGreater(q["external_cpu_active"]["p95_percent"], 90)
        self.assertFalse(q["performance_environment_ok"])

    def test_heavy_measured_process_is_not_its_own_background_load(self):
        t, d = data()
        d["host_cpu_samples"] = [4, 5]
        for s in d["memory"]:
            n = s["tick"] + 2000
            s["os_cpu"] = (n * 4000, n * 70000, n * 10000)
            s["cpu_100ns"] = n * 70000
        q = inspect_trial(t, d)
        self.assertTrue(q["performance_environment_ok"])
        self.assertAlmostEqual(q["external_cpu_active"]["mean_percent"], 7.5)
        self.assertIsNone(q["gpu_interference_during_active"])
        self.assertFalse(external_cpu(d["memory"], 1000, 5000, 1000, 128)["available"])

    def test_close_cannot_impersonate_stop_or_unacknowledged_stop(self):
        for origin, close, ack in (
            ("close", 7000, 5150),
            ("button", 5100, 5150),
            ("button", 7000, 5050),
        ):
            t, d = data()
            d["host_cpu_samples"] = [4, 5]
            t["control_origin"][-1] = (5100, "stop", 1, origin)
            d["close_post_tick"] = close
            d["clicks"][-1]["observed_idle_tick"] = ack
            self.assertFalse(proven_controls(t, d))
            self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_commands_after_frozen_renderer_do_not_certify_timed_tail(self):
        t, d = data()
        d["host_cpu_samples"] = [4, 5]
        t["frame"] = [v for v in t["frame"] if v[0] <= 3700]
        q = inspect_trial(t, d)
        self.assertGreater(q["completed_stage_fps"], 0)
        self.assertFalse(q["frame_edges_covered"])
        self.assertFalse(q["performance_environment_ok"])

    def test_missing_origin_never_certifies_buttons(self):
        t, d = data()
        t["control_origin"] = []
        d["host_cpu_samples"] = [4, 5]
        self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_mismatch_and_absent_provenance(self):
        d = source()
        old = suite_identity(d)
        self.assertIsNotNone(old)
        d["host"]["name"] = "OTHER"
        self.assertNotEqual(old, suite_identity(d))
        d["host"]["name"] = "SAME"
        d["shared_driver_sha256"]["win_driver.py"] = "a" * 64
        self.assertNotEqual(old, suite_identity(d))
        d["harness_sha256"].pop("animation_pixels.py")
        self.assertIsNone(suite_identity(d))

    def test_aggregate_requires_common_terminal_colour_and_measurement_identity(self):
        for change in (
            "none",
            "weaker_model",
            "reader",
            "host",
            "capture",
            "private",
            "wrong_app",
            "wrong_dll",
            "origin",
            "same_process",
            "different_speed",
        ):
            with self.subTest(change):
                rows = new_rows()
                if change == "weaker_model":
                    rows[0]["models_with_observed_terminal"] = ["linear"]
                elif change in ("reader", "host"):
                    for r in rows[:4]:
                        r["suite_identity"] = "8" * 64
                elif change == "capture":
                    rows[0]["visible_observer"]["identity"] = "8" * 64
                elif change == "private":
                    rows[0]["visible_observer"]["eligible"] = False
                elif change == "wrong_app":
                    rows[1]["exe_sha256"] = "9" * 64
                elif change == "wrong_dll":
                    rows[5]["bridge_dll_sha256"] = "8" * 64
                elif change == "origin":
                    rows[0]["button_lifecycle_proven"] = False
                elif change == "different_speed":
                    rows[1]["actual_leg_period_ms"] = {"p50": 1040}
                elif change == "same_process":
                    rows[2]["process_identity"] = rows[1]["process_identity"]
                self.assertEqual(
                    aggregate(rows)["cpu-400"]["three_way_condition_matched"],
                    change == "none",
                )

    def test_shrunken_two_instead_of_three_pixels_tall(self):
        g, c, t = 80, 641, 0.55
        im = fixtures.Scalable.raster(g, 96, t, c)
        # Exact known fixed vertical geometry: every one of these rows should be full.
        for r in range(g):
            y = 90 + 6 * r + 2
            im.paste(BG, (0, y, im.width, y + 1))
        obs = inspect_image(im, 96, g)
        self.assertFalse(judge_pixels(obs, c, (t, t), "srgb", g)["pass"])
        self.assertTrue(all(not cell["shape"] for cell in obs))
        # One shorter unanimated rectangle is enough to fail an otherwise complete scene.
        im = fixtures.Scalable.raster(g, 96, t, c)
        x = 30 + 11 * (g - 1)
        y = 90 + 6 * (g - 1) + 2
        im.paste(BG, (x, y, x + 5, y + 1))
        self.assertFalse(
            judge_pixels(inspect_image(im, 96, g), c, (t, t), "srgb", g)["pass"]
        )

    def test_legacy_400_shape_accepts_weak_fringe_but_not_missing_or_bright_row(self):
        from animation_pixels import FG
        im = fixtures.Scalable.raster(20, 144, 0.0, 400)
        im.putpixel((70,134), (42,75,87))
        self.assertTrue(judge_pixels(inspect_image(im,144,20),400,(0,0),"srgb",20)["pass"])
        for rect, colour in (((55,141,57,142), BG), ((70,134,71,135), FG),
                             ((70,141,71,142),(100,206,226))):
            broken=im.copy();broken.paste(colour,rect)
            self.assertFalse(judge_pixels(inspect_image(broken,144,20),400,(0,0),"srgb",20)["pass"])

    def test_sparse_aa_fringe_does_not_expand_required_silhouette(self):
        from animation_pixels import FG
        g, dpi = 40, 144
        im = fixtures.Scalable.raster(g, dpi, 0.0, g*g)
        # Exact 13.5x9 physical-pixel cell. A weak corner fringe one row above
        # must not imply that the whole outside row is intended to be filled.
        im.putpixel((58, 134), (42, 75, 87))
        self.assertTrue(judge_pixels(inspect_image(im, dpi, g), g*g, (0,0), "srgb", g)["pass"])
        # But an interior hole, one truncated row, or bright outside spill is wrong.
        for rect, colour in (((49, 138, 51, 139), BG),
                             ((45, 138, 48, 139), BG),
                             ((58, 134, 59, 135), FG),
                             ((58, 138, 60, 139), FG)):
            broken = im.copy()
            broken.paste(colour, rect)
            self.assertFalse(judge_pixels(inspect_image(broken, dpi, g), g*g, (0,0), "srgb", g)["pass"])

    def test_bright_edge_cannot_replace_dense_solid_core(self):
        g, dpi = 80, 144
        im = fixtures.Scalable.raster(g, dpi, 0.0, g*g)
        # Emulate an overbright OpenGL AA boundary. The adjacent interior
        # pixels still have the genuine fill, not an overbright full core.
        im.paste((100,206,226), (67,135,68,139))
        self.assertFalse(judge_pixels(inspect_image(im,dpi,g), g*g, (0,0), "srgb",g)["pass"])

    def test_blank_dense_input_fails_without_cast_exception(self):
        obs = inspect_image(Image.new("RGB", (960, 600), BG), 96, 80)
        self.assertTrue(all(not q["shape"] for q in obs))

    def test_wgc_evidence_records_ownership_sampling_and_true_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            td = Path(tmp)
            captures = []
            rows = []
            for i, stage in enumerate(("initial", "moving", "stopped", "stopped")):
                tick = 100 + i * 200
                name = f"{i}.png"
                (td / name).write_bytes(b"fixture")
                captures.append(
                    {"stage": stage, "name": name, "begin": tick, "end": tick}
                )
                rows.append(
                    {
                        "sample": i,
                        "pid": 90,
                        "hwnd": 10,
                        "width": 960,
                        "height": 600,
                        "source_time_100ns": tick * 10000,
                        "source_tick": tick,
                        "new_frame_obtained": True,
                        "read_begin": tick,
                        "read_end": tick + 2,
                        "foreground_before": True,
                        "foreground_after": True,
                        "sample_count": 9,
                        "unobscured_before": 9,
                        "unobscured_after": 9,
                    }
                )
            d = {
                "captures": captures,
                "desktop": "visible",
                "foreground_requested": True,
                "pid": 90,
                "hwnd": 10,
                "qpc_frequency": 1000,
                "client": [960, 600],
            }

            def wr():
                (td / "wgc.json").write_text(
                    json.dumps(
                        {
                            "samples": rows,
                            "sha256": "8" * 64,
                            "capture_source_sha256": {k: "7" * 64 for k in OBSERVER},
                        }
                    )
                )

            self.assertFalse(visible_identity(td, d)["eligible"])
            wr()
            self.assertTrue(visible_identity(td, d)["eligible"])
            for key, bad in (
                ("foreground_after", False),
                ("hwnd", 11),
                ("unobscured_before", 8),
                ("source_tick", 301),
            ):
                old = rows[1][key]
                rows[1][key] = bad
                wr()
                self.assertFalse(visible_identity(td, d)["eligible"])
                rows[1][key] = old
            rows[-1].update(
                source_tick=500, source_time_100ns=5000000, new_frame_obtained=False
            )
            captures[-1].update(begin=500, end=500)
            wr()
            self.assertTrue(visible_identity(td, d)["eligible"])
            (td / "3.png").write_bytes(b"wrong")
            self.assertFalse(visible_identity(td, d)["eligible"])


if __name__ == "__main__":
    unittest.main()
