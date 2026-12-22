"""Offline contracts. No desktop, no process launches and no hardware required."""

import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

from animation_pixels import (
    BG,
    FG,
    alpha_rgb,
    inspect_image,
    judge_pixels,
    phase_band,
    verify_witness,
)
from animation_trace import inspect_trial, percentile, read_trace


def data():
    entries = [
        "meta,protocol,rune-animation-1",
        "meta,mode,rune",
        "meta,qpc_frequency,1000",
        "meta,count,4",
        "meta,requested,cpu",
        "geometry,1,960,600,96",
        "backend,2,SoftwareCpu,Rune CPU,CPU",
        "event,100,start,1",
        "event,5100,stop,1",
        "control_origin,1,start,100,button",
        "control_origin,1,stop,5100,button",
    ]
    entries += [
        f"leg,1,{k},{'reverse' if k % 2 else 'forward'},{100 + k * 1000},{102 + k * 1000},4"
        for k in range(5)
    ]
    entries += [
        f"frame,{t},encoded,{n},1" for n, t in enumerate(range(120, 5100, 20), 1)
    ]
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "app.csv"
        path.write_text("\n".join(entries), encoding="utf-8")
        trace = read_trace(path)
    driver = {
        "mode": "rune",
        "count": 4,
        "requested": "cpu",
        "qpc_frequency": 1000,
        "dpi": 96,
        "client": [960, 600],
        "run_id": 1,
        "close_post_tick": 7000,
        "clicks": [
            {"way": "start", "run_id": 1, "before_down": 90, "before_up": 95},
            {
                "way": "stop",
                "run_id": 1,
                "before_down": 5080,
                "before_up": 5090,
                "observed_idle_tick": 5150,
            },
        ],
        "purpose": "timing",
        "desktop": "visible",
        "host": {"logical_cpus": 8},
        "modules_valid": True,
        "exit_code": 0,
        "foreground": [
            {
                "tick": t,
                "owned": True,
                "samples_owned": 9,
                "sample_count": 9,
                "minimized": False,
            }
            for t in range(1000, 5010, 250)
        ],
        "measurement": [1000, 5000],
        "memory": [
            {
                "tick": t,
                "cpu_100ns": (t + 2000) * 10,
                "os_cpu": ((t + 2000) * 60000, (t + 2000) * 70000, (t + 2000) * 10000),
                "working_set": 999,
                "private": 888,
                "process_cycles": 3 * (t + 2000),
            }
            for t in list(range(-1500, -499, 100))
            + list(range(1000, 5100, 100))
            + list(range(5500, 6501, 100))
        ],
        "idle": {"before": [-1500, -500], "after": [5500, 6500]},
        "budget_ms": 16.667,
    }
    return trace, driver


def paint(frac, count=4, model="srgb", shift=0, ghost=False):
    image = Image.new("RGB", (960, 600), BG)
    dr = ImageDraw.Draw(image)
    for i in range(400):
        f = frac if i < count else 0
        x = 30 + 44 * (i % 20) + round(20 * f) + (shift if i == 0 else 0)
        y = 90 + 24 * (i // 20)
        dr.rectangle((x, y, x + 17, y + 11), fill=alpha_rgb(1 - 0.65 * f, model))
        if ghost and i == 0:
            dr.point((x + 22, y + 6), fill=FG)
    return image


class Protocol(unittest.TestCase):
    def test_percentile_small(self):
        self.assertEqual(percentile([3, 5, 7])["p99"], 7)
        self.assertTrue(percentile([3])["small_n_for_p99"])

    def test_steady(self):
        t, d = data()
        r = inspect_trial(t, d)
        self.assertTrue(r["stage_ok"], r)
        self.assertEqual(r["completed_stage_fps"], 50)
        self.assertEqual(r["steady_intervals_ms"]["p95"], 20)
        self.assertIsNone(r["physical_display_drops"])
        self.assertIsNone(r["coalesced_app_updates"])
        self.assertEqual(r["actual_submit_ms"]["p50"], 2)

    def test_duplicate_frame(self):
        t, d = data()
        t["frame"].append(t["frame"][-1])
        self.assertFalse(inspect_trial(t, d)["stage_ok"])

    def test_backend_change_between_draws(self):
        t, d = data()
        t["backend"] += [
            (2591, "HardwareGpu", "DX12", "NVIDIA"),
            (2592, "SoftwareCpu", "Raster", "CPU"),
        ]
        r = inspect_trial(t, d)
        self.assertFalse(r["backend_stable"])

    def test_actual_gpu_requested(self):
        t, d = data()
        t["meta"]["requested"] = "gpu"
        d["requested"] = "gpu"
        self.assertFalse(inspect_trial(t, d)["backend_matches_request"])

    def test_wrong_sign(self):
        t, d = data()
        row = list(t["leg"][1])
        row[2] = "forward"
        t["leg"][1] = tuple(row)
        self.assertFalse(inspect_trial(t, d)["stage_ok"])

    def test_does_not_count_timer(self):
        t, d = data()
        t["frame"] = []
        t["attempt"] = [(450, "unchanged", 3, 1)]
        r = inspect_trial(t, d)
        self.assertFalse(r["stage_ok"])
        self.assertEqual(r["completed_stage_fps"], 0)

    def test_zero_counter_not_zero_cpu(self):
        t, d = data()
        for row in d["memory"]:
            row["cpu_100ns"] = 0
        self.assertIsNone(inspect_trial(t, d)["resource"]["mean_cpu_cores"])

    def test_phase_frame_outside_actual_start_ignored(self):
        t, d = data()
        t["frame"].insert(0, (50, "encoded", 0, 1))
        self.assertFalse(inspect_trial(t, d)["stage_ok"])

    def test_no_foreground(self):
        t, d = data()
        d["foreground"][4]["owned"] = False
        self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_no_resources(self):
        t, d = data()
        d["memory"] = []
        self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_no_implicit_loop_turns(self):
        t, d = data()
        t["leg"] = []
        t["submission"] = [(1, 100, 102, 4, "loop")]
        r = inspect_trial(t, d)
        self.assertEqual(r["steady_intervals_ms"]["n"], 0)

    def test_persistent_real_turns(self):
        t, d = data()
        t["leg"] = []
        t["submission"] = [(1, 100, 102, 4, "loop")]
        t["turn"] = [
            (1, i, "reverse" if i % 2 else "forward", 100 + 1000 * i)
            for i in range(1, 5)
        ]
        r = inspect_trial(t, d)
        self.assertTrue(r["stage_ok"], r)
        self.assertEqual(r["steady_intervals_ms"]["p50"], 20)

    def test_missing_leg(self):
        t, d = data()
        del t["leg"][2]
        self.assertFalse(inspect_trial(t, d)["stage_ok"])

    def test_live_positive_environment_gate(self):
        t, d = data()
        d["host_cpu_samples"] = [4, 5]
        self.assertTrue(inspect_trial(t, d)["performance_environment_ok"])

    def test_first_leg_plus_spurious_frames_not_qualification(self):
        t, d = data()
        t["leg"] = t["leg"][:1]
        d["host_cpu_samples"] = [4, 5]
        r = inspect_trial(t, d)
        self.assertFalse(r["steady_workload_ok"])
        self.assertFalse(r["performance_environment_ok"])

    def test_hidden_and_restored_between_samples(self):
        t, d = data()
        t["visibility"] = [(2345, 0), (2346, 1)]
        d["host_cpu_samples"] = [4, 5]
        r = inspect_trial(t, d)
        self.assertFalse(r["app_visibility_stable"])
        self.assertFalse(r["performance_environment_ok"])

    def test_idle_may_not_overlap_active(self):
        t, d = data()
        d["idle"]["before"] = [1000, 2000]
        d["host_cpu_samples"] = [4, 5]
        result = inspect_trial(t, d)
        self.assertFalse(result["idle_windows_present"])
        self.assertFalse(result["performance_environment_ok"])

    def test_idle_resources_must_be_measured(self):
        t, d = data()
        d["memory"] = [row for row in d["memory"] if row["tick"] < 5400]
        self.assertFalse(inspect_trial(t, d)["idle_windows_present"])

    def test_freeze_last_part_fails_despite_plenty_first_legs(self):
        t, d = data()
        t["leg"] = t["leg"][:-1]
        r = inspect_trial(t, d)
        self.assertFalse(r["active_window_covered_to_end"])
        self.assertFalse(r["steady_workload_ok"])

    def test_missing_resource_samples_never_high_quality(self):
        t, d = data()
        d["memory"] = [d["memory"][0], d["memory"][-1]]
        d["host_cpu_samples"] = [4, 5]
        self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_error_case_matrix_kept(self):
        from run_animation import aggregate

        x = aggregate(
            [
                {
                    "mode": "rune",
                    "requested": "cpu",
                    "count": 4,
                    "purpose": "timing",
                    "repeat": 1,
                    "error": "no fixture",
                }
            ]
        )
        self.assertFalse(x["cpu-4"]["three_way_condition_matched"])

    def test_sparse_one_side_cannot_qualify(self):
        t, d = data()
        t["frame"] = [row for row in t["frame"] if ((row[0] - 100) // 1000) % 2 == 0]
        self.assertFalse(inspect_trial(t, d)["steady_workload_ok"])

    def test_huge_delay_before_real_turn_not_qualified(self):
        t, d = data()
        row = list(t["leg"][3])
        row[3] += 350
        row[4] += 350
        t["leg"][3] = tuple(row)
        self.assertFalse(inspect_trial(t, d)["steady_workload_ok"])

    def test_missing_idle_counter_window_not_qualified(self):
        t, d = data()
        d.pop("idle")
        d["host_cpu_samples"] = [5, 6]
        self.assertFalse(inspect_trial(t, d)["performance_environment_ok"])

    def test_stop_reset_cost_not_lost(self):
        t, d = data()
        t["reset"] = [(1, 5100, 5120, 4)]
        self.assertEqual(inspect_trial(t, d)["actual_reset_submission_ms"]["p50"], 20)

    def test_idle_observer_does_not_count_deadline_as_drop(self):
        t, d = data()
        r = inspect_trial(t, d)
        self.assertIsNone(r["physical_display_drops"])
        self.assertGreater(r["over_budget_intervals"], 0)

    def test_early_pending_frame_band(self):
        self.assertEqual(
            phase_band((10, 20), [(0, 40, 45), (1, 1040, 1050)], 1000), (0, 0)
        )

    def test_contaminated_timing_fails(self):
        t, d = data()
        d["captures"] = [{"name": "bad.png"}]
        self.assertFalse(inspect_trial(t, d)["stage_ok"])

    def test_actual_late_leg_anchor_not_nominal(self):
        p = phase_band(
            (1120, 1130), [(0, 0, 0), (1, 1100, 1100), (2, 2100, 2100)], 1000, 0
        )
        self.assertAlmostEqual(p[0], 0.97)
        self.assertAlmostEqual(p[1], 0.98)

    def test_bad_trace(self):
        with tempfile.TemporaryDirectory() as dr:
            p = Path(dr) / "x"
            p.write_text("frame,3,painted,nan,4")
            with self.assertRaises(ValueError):
                read_trace(p)


class Pixels(unittest.TestCase):
    def test_known_compositing_models(self):
        for model in ("srgb", "linear"):
            obs = inspect_image(paint(0.55, model=model), 96)
            self.assertEqual(len(obs), 400)
            x = judge_pixels(obs, 4, (0.55, 0.55), model)
            self.assertTrue(x["pass"], x)

    def test_static_does_not_match_moving(self):
        self.assertFalse(
            judge_pixels(inspect_image(paint(0), 96), 4, (0.65, 0.70), "srgb")["pass"]
        )

    def test_missing_inactive_shape(self):
        im = paint(0.5)
        ImageDraw.Draw(im).rectangle((866, 546, 884, 559), fill=BG)
        self.assertFalse(
            judge_pixels(inspect_image(im, 96), 4, (0.48, 0.52), "srgb")["pass"]
        )

    def test_wrong_active_shape(self):
        self.assertFalse(
            judge_pixels(
                inspect_image(paint(0.5, count=40), 96), 4, (0.5, 0.5), "srgb"
            )["pass"]
        )

    def test_unrelated_rect_does_not_pass(self):
        self.assertFalse(
            judge_pixels(inspect_image(paint(0.5, shift=5), 96), 4, (0.5, 0.5), "srgb")[
                "pass"
            ]
        )

    def test_ghost_mark_rejected(self):
        self.assertFalse(
            judge_pixels(
                inspect_image(paint(0.5, ghost=True), 96), 4, (0.5, 0.5), "srgb"
            )["pass"]
        )

    def test_alpha_follows_x(self):
        im = paint(0.5)
        ImageDraw.Draw(im).rectangle((40, 90, 57, 101), fill=FG)
        self.assertFalse(
            judge_pixels(inspect_image(im, 96), 4, (0.5, 0.5), "srgb")["pass"]
        )

    def test_endpoint_requires_actual_pixels_before_turn(self):
        trace, _d = data()
        with tempfile.TemporaryDirectory() as root:
            stages = [
                ("initial", 0, 10),
                ("moving", 0.18, 280),
                ("moving", 0.5, 600),
                ("moving", 0.8, 900),
                ("moving", 0.995, 1096),
                ("moving", 0.8, 1300),
                ("moving", 0.5, 1600),
                ("moving", 0.18, 1920),
                ("stopped", 0, 5150),
                ("stopped", 0, 5350),
            ]
            caps = []
            for n, (stage, f, tick) in enumerate(stages):
                name = f"{n}.png"
                paint(f).save(Path(root) / name)
                caps.append(
                    {"stage": stage, "begin": tick, "end": tick + 1, "name": name}
                )
            res = verify_witness(root, caps, trace, 1, 96, 4)
            self.assertTrue(res["pixels_ok"], res["models_passing_every_image"])
            z = res["actual_motion_witness"]["srgb"]
            self.assertTrue(z["terminal_before_reverse"])
            self.assertEqual(len(z["two_distinct_midpoints_first_forward"]), 2)
            caps.pop(4)
            res = verify_witness(root, caps, trace, 1, 96, 4)
            self.assertIsNone(
                res["actual_motion_witness"]["srgb"]["terminal_before_reverse"]
            )

    def test_dimensions(self):
        with self.assertRaises(ValueError):
            inspect_image(Image.new("RGB", (960, 599)), 96)


class Scalable(unittest.TestCase):
    def test_strict_grid_contract_and_workload_identity(self):
        from animation_grid import cases, shape

        self.assertEqual(shape({}), (20, 400))
        self.assertEqual(shape({"grid": "80", "total": "6400"}), (80, 6400))
        for bad in (
            {"grid": "80"},
            {"total": 400},
            {"grid": "19", "total": "361"},
            {"grid": 161, "total": 25921},
            {"grid": 80, "total": 400},
        ):
            with self.assertRaises(ValueError):
                shape(bad)
        self.assertEqual(
            cases([20, 80, 160], None), [(20, 400), (80, 6400), (160, 25600)]
        )
        self.assertEqual(
            cases([20, 80], ["20:4", "80:10%", "80:100%"]),
            [(20, 4), (80, 640), (80, 6400)],
        )
        for xs in (["20:400"], ["1", "0"], ["80:6401"], ["1%", "20:4"]):
            with self.assertRaises(ValueError):
                cases([20, 80], xs)

    def test_trace_rejects_mismatched_known_and_legacy_grids(self):
        t, d = data()
        d.update(grid=80, total=6400)
        self.assertFalse(inspect_trial(t, d)["stage_ok"])
        t["meta"].update(grid="80", total="6400")
        self.assertFalse(inspect_trial(t, d)["stage_ok"])
        t["build"] = [(5, 10, 6400)]
        self.assertTrue(inspect_trial(t, d)["stage_ok"])
        t["build"][0] = (5, 10, 400)
        self.assertFalse(inspect_trial(t, d)["stage_ok"])
        t["build"][0] = (5, 10, 6400)
        self.assertTrue(inspect_trial(t, d)["stage_ok"])

    def test_count_is_not_cohort_identity(self):
        from run_animation import aggregate

        rows = [
            {
                "mode": "rune",
                "requested": "cpu",
                "count": 400,
                "purpose": "timing",
                "repeat": 1,
                "error": "example",
                "grid": g,
                "total": g * g,
            }
            for g in (20, 80)
        ]
        result = aggregate(rows)
        self.assertEqual(
            {(v["grid"], v["total"], v["count"]) for v in result.values()},
            {(20, 400, 400), (80, 6400, 400)},
        )

    @staticmethod
    def raster(g, dpi, progress, count, hide=None, wrong_opacity=False):
        """Analytic coverage fixture; independent of the oracle's measured-ink centre/bbox approach."""
        import numpy as np

        factor = 20 / g
        s = dpi / 96
        W, H = round(960 * s), round(600 * s)
        w, h, motion = 18 * factor * s, 12 * factor * s, 20 * factor * s
        # There is enough separation between lanes for every registered workload.
        X = np.arange(W, dtype=np.float32)
        Y = np.arange(H, dtype=np.float32)
        col = np.floor(((X + 0.5) / s - 30 + 3 * factor) / (44 * factor)).astype(
            np.int32
        )
        row = np.floor(((Y + 0.5) / s - 90 + 6 * factor) / (24 * factor)).astype(
            np.int32
        )
        lane = row[:, None] * g + col
        valid = (row[:, None] >= 0) & (row[:, None] < g) & (col >= 0) & (col < g)
        active = lane < count
        bx = (30 + 44 * factor * col) * s
        by = (90 + 24 * factor * row) * s

        def cover(coord, start, size):
            return np.clip(
                np.minimum(coord + 1, start + size) - np.maximum(coord, start), 0, 1
            )

        yc = cover(Y, by, h)
        xs = cover(X, bx, w)
        xm = cover(X, bx + motion * progress, w)
        alpha = np.where(
            active,
            xm[None, :] * (1 if wrong_opacity else (1 - 0.65 * progress)),
            xs[None, :],
        )
        alpha = (alpha * yc[:, None] * valid).astype(np.float32)
        if hide is not None:
            alpha[lane == hide] = 0
        out = np.empty((H, W, 3), dtype=np.uint8)
        for k in range(3):
            out[:, :, k] = np.rint(BG[k] + (FG[k] - BG[k]) * alpha).astype(np.uint8)
        return Image.fromarray(out)

    def test_nonintegral_grid_every_cell_plus_active_prefix(self):
        g, c = 37, 511
        t = 0.62
        p = self.raster(g, 96, t, c)
        result = judge_pixels(inspect_image(p, 96, g), c, (t, t), "srgb", g)
        self.assertTrue(result["pass"], result["examples"])
        self.assertEqual(result["n_cells"], g * g)

    def test_80x80_physical_cores_and_missing_last_static(self):
        g, c, t = 80, 641, 0.55
        im = self.raster(g, 96, t, c)
        obs = inspect_image(im, 96, g)
        self.assertTrue(judge_pixels(obs, c, (t, t), "srgb", g)["pass"])
        self.assertFalse(judge_pixels(obs, c - 1, (t, t), "srgb", g)["pass"])
        self.assertFalse(judge_pixels(obs, c, (0.02, 0.08), "srgb", g)["pass"])
        wrong = self.raster(g, 96, t, c, hide=g * g - 1)
        self.assertFalse(
            judge_pixels(inspect_image(wrong, 96, g), c, (t, t), "srgb", g)["pass"]
        )

    def test_160x160_reference_and_unobservable_native_resolution(self):
        g, c, t = 160, 25600, 0.63
        trace, _ = data()
        # At 96 DPI, no independently reliable fully covered row for every cell.
        missing = verify_witness(".", [], trace, 1, 96, c, g)
        self.assertFalse(missing["pixels_ok"])
        self.assertEqual(missing["visual_status"], "unavailable_spatial_resolution")
        im = self.raster(g, 144, t, c)
        obs = inspect_image(im, 144, g)
        result = judge_pixels(obs, c, (t, t), "srgb", g)
        self.assertTrue(result["pass"], result["examples"])
        self.assertTrue(all(c["core"] >= 1 for c in obs))
        # One changed live object and a wrong alpha cannot hide in aggregate mass.
        wrong = self.raster(g, 144, t, c, hide=g * g - 1)
        self.assertFalse(
            judge_pixels(inspect_image(wrong, 144, g), c, (t, t), "srgb", g)["pass"]
        )
        wrong = self.raster(g, 144, t, c, wrong_opacity=True)
        self.assertFalse(
            judge_pixels(inspect_image(wrong, 144, g), c, (t, t), "srgb", g)["pass"]
        )


if __name__ == "__main__":
    unittest.main()
