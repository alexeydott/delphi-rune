"""Independent raster oracle. Reads only captured client pixels, never controller/scene objects."""

import itertools
import math
from collections import Counter

from PIL import Image, ImageChops, ImageStat

BG = (21, 26, 34)
FG = (88, 182, 199)
MODELS = ("srgb", "linear")


def _lin(v):
    v = v / 255.0
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def _enc(v):
    return round(
        255 * (12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055)
    )


def alpha_rgb(alpha, model):
    if model == "srgb":
        return tuple(round(b + (f - b) * alpha) for b, f in zip(BG, FG))
    if model == "linear":
        return tuple(
            _enc(_lin(b) + (_lin(f) - _lin(b)) * alpha) for b, f in zip(BG, FG)
        )
    raise ValueError(model)


def _estimate(rgb, model):
    conv = _lin if model == "linear" else float
    ratios = [(conv(k) - conv(b)) / (conv(f) - conv(b)) for k, b, f in zip(rgb, BG, FG)]
    return sorted(ratios)[1], max(ratios) - min(ratios)


def inspect_image(im, dpi, grid=20):
    from animation_grid import checked_grid

    grid = checked_grid(grid)
    s = dpi / 96.0
    if s <= 0 or im.size != (round(960 * s), round(600 * s)):
        raise ValueError(f"unexpected client geometry {im.size} @ {dpi}")
    if grid != 20:
        from animation_dense import inspect_dense

        return inspect_dense(im, dpi, grid, BG)
    im = im.convert("RGB")
    # The scene below the toolbar must not contain unrelated ink.
    arena = im.crop((0, round(75 * s), im.width, im.height))
    delta = ImageChops.difference(arena, Image.new("RGB", arena.size, BG))
    channels = delta.split()
    mask = ImageChops.lighter(
        ImageChops.lighter(channels[0], channels[1]), channels[2]
    ).point([0 if n < 12 else 255 for n in range(256)])
    total = mask.histogram()[255]
    inside = 0
    cells = []
    for i in range(400):
        bx = 30 + 44 * (i % 20)
        by = 90 + 24 * (i // 20)
        x0 = math.floor((bx - 2) * s)
        y0 = math.floor((by - 2) * s)
        roi = (x0, y0, math.ceil((bx + 41) * s), math.ceil((by + 15) * s))
        cut = mask.crop(
            (roi[0], roi[1] - round(75 * s), roi[2], roi[3] - round(75 * s))
        )
        box = cut.getbbox()
        if box is None:
            cells.append({"shape": False, "reason": "absent"})
            continue
        l, t, r, b = box
        w, h = r - l, b - t
        n = cut.histogram()[255]
        inside += n
        cx = (roi[0] + (l + r) / 2) / s - (bx + 9)
        cy = (roi[1] + (t + b) / 2) / s - (by + 6)
        inner = (roi[0] + l + 2, roi[1] + t + 2, roi[0] + r - 2, roi[1] + b - 2)
        if inner[2] <= inner[0] or inner[3] <= inner[1]:
            cells.append({"shape": False, "reason": "too small"})
            continue
        mid = im.crop(inner)
        st = ImageStat.Stat(mid)
        rgb = tuple(st.median)
        # Check the expected wholly covered scanlines instead of filling an
        # AA-expanded bounding rectangle, which can include a weak corner on
        # a row outside the geometric shape. Require a contiguous full-width
        # run on each interior row, no bright vertical spill or overbright
        # edges. All modes use the same bounds and genuinely observed fill.
        full_y0 = math.ceil(by * s - 1e-7) - roi[1]
        full_y1 = math.floor((by + 12) * s + 1e-7) - roi[1]
        peak = rgb[2] - BG[2]
        lo_w, hi_w = math.floor(18 * s + 1e-7) - 0.35, math.ceil(18 * s - 1e-7) + 0.35
        tile = im.crop(roi)
        pix = tile.load()
        rows_ok = peak > 0 and full_y1 > full_y0
        if rows_ok:
            for yy in range(t, b):
                weights = [max(0, pix[xx, yy][2] - BG[2]) for xx in range(l, r)]
                if max(weights) > peak + 3:
                    rows_ok = False
                    break
                if full_y0 <= yy < full_y1:
                    ink = [idx for idx, q in enumerate(weights) if q >= 12]
                    if (not ink or ink[-1] - ink[0] + 1 != len(ink)
                            or not lo_w <= sum(weights) / peak <= hi_w):
                        rows_ok = False
                        break
                elif ((roi[1] + yy + 1 <= by * s + 1e-7 or
                       roi[1] + yy >= (by + 12) * s - 1e-7)
                      and max(weights) > 0.55 * peak):
                    rows_ok = False
                    break
        shape = (
            abs(w - 18 * s) <= 1.8
            and abs(h - 12 * s) <= 1.8
            and abs(cy) <= max(0.6, 1 / s)
            and t <= full_y0 < full_y1 <= b
            and rows_ok
            and max(st.stddev) < 3
        )
        cells.append({"shape": shape, "x": cx, "cy": cy, "rgb": rgb})
    if inside != total:
        cells[0] = {
            "shape": False,
            "reason": f"unexpected ink outside cell lanes ({total - inside}px)",
        }
    return cells


def judge_pixels(cells, count, fraction_band, model, grid=20):
    from animation_grid import checked_count

    checked_count(count, grid)
    motion = 20 * (20 / grid)
    lo, hi = fraction_band
    if not (0 <= lo <= hi <= 1 and len(cells) == grid * grid):
        raise ValueError("invalid pixel-oracle contract")
    fail = Counter()
    examples = []
    observed = []
    alphas = []
    for i, c in enumerate(cells):
        reason = None
        if not c["shape"]:
            reason = (
                "unresolved colour core"
                if c.get("reason") == "no adjacent full-colour core"
                else "shape/geometry"
            )
        else:
            active = i < count
            low, high = (lo, hi) if active else (0.0, 0.0)
            x = c["x"]
            rgb = tuple(c["rgb"])
            alpha, color_error = _estimate(rgb, model)
            if active:
                observed.append(x)
                alphas.append(alpha)
            pos_error = c.get("px_tol_DIP", 1.05)
            if not motion * low - pos_error <= x <= motion * high + pos_error:
                reason = "position/timing"
            elif not 1 - 0.65 * high - 0.040 <= alpha <= 1 - 0.65 * low + 0.040:
                reason = "alpha/timing"
            # Couple observed color and position without fitting an independent phase.
            elif (
                abs(alpha - (1 - 0.65 * x / motion))
                > (0.055 if grid == 20 else (0.033 + 0.65 * pos_error / motion))
                or color_error > 0.070
            ):
                reason = "color/path"
            elif not active and max(abs(a - b) for a, b in zip(rgb, FG)) > 3:
                reason = "static fill"
        if reason:
            fail[reason] += 1
            if len(examples) < 8:
                examples.append(
                    {
                        "index": i,
                        **c,
                        "failure": reason,
                        "reason": c.get("reason") or reason,
                    }
                )
    return {
        "pass": not fail,
        "fail_counts": dict(fail),
        "examples": examples,
        "n_cells": len(cells),
        "active": count,
        "model": model,
        "expected_progress": list(fraction_band),
        "observed_x_DIP_range": ([min(observed), max(observed)] if observed else None),
        "observed_alpha_range": ([min(alphas), max(alphas)] if alphas else None),
    }


def phase_band(capture, anchors, freq, lag_ms=45):
    """Bound phase with one predeclared capture lag, *real* submission/turn boundaries and measured QPC bracket."""
    a, b = capture
    if b < a or (b - a) * 1000 / freq > 100:
        raise ValueError("capture bracket exceeds 100 ms; time not observable")
    l = a - round(freq * lag_ms / 1000)
    h = b
    if not anchors:
        raise ValueError("no actual animation anchor")
    if h < anchors[0][1]:
        return (0.0, 0.0)  # posted Start may not yet be applied
    l = max(l, anchors[0][1])
    pts = []
    for idx, (leg, begin, end) in enumerate(anchors):
        finish = anchors[idx + 1][1] if idx + 1 < len(anchors) else h + 1
        left, right = max(begin, l), min(finish, h)
        if right >= left:
            for t in (left, right):
                for anchor in (begin, end):
                    p = min(1.0, max(0.0, (t - anchor) / freq))
                    pts.append(1 - p if leg % 2 else p)
    if not pts:
        raise ValueError("no anchored temporal interval")
    return min(pts), max(pts)


def verify_witness(
    folder, captures, trace, run_id, dpi, count, grid=20, *, wgc_client=False
):
    from animation_grid import checked_count

    checked_count(count, grid)
    scale = 20 / grid
    motion = 20 * scale
    if grid != 20:
        import importlib.util

        from animation_dense import resolution

        spatial = resolution(grid, dpi)
        dependency_ok = importlib.util.find_spec("numpy") is not None
        if not dependency_ok:
            return {
                "pixels_ok": False,
                "visual_status": "unavailable_offline_dependency",
                "models_passing_every_image": [],
                "actual_motion_witness": {},
                "interior_time_coverage_both_directions": False,
                "stages": {},
                "observations": {},
                "spatial_resolution": spatial,
                "note": "NumPy required to analyze dense captured rasters",
            }
        if not spatial["available"]:
            return {
                "pixels_ok": False,
                "visual_status": "unavailable_spatial_resolution",
                "models_passing_every_image": [],
                "actual_motion_witness": {},
                "interior_time_coverage_both_directions": False,
                "stages": {},
                "observations": {},
                "spatial_resolution": spatial,
                "note": "Actual capture lacks independent pixels; no motion/geometry claim. "
                "Rerun all compared modes at the same higher physical DPI, not an upscaled image.",
            }
    else:
        spatial = {"available": True, "method": "legacy fixed full-size rectangle core"}
    from pathlib import Path

    from animation_trace import real_anchors

    anchors = real_anchors(trace, run_id)
    freq = int(trace["meta"]["qpc_frequency"])
    names = [c["name"] for c in captures]
    if len(set(names)) != len(names) or any(
        c["stage"] not in ("initial", "moving", "stopped") or c["begin"] > c["end"]
        for c in captures
    ):
        raise ValueError("duplicate or misordered capture interval/stage")
    if any(
        (l["begin"], l["end"]) > (r["begin"], r["end"])
        for l, r in itertools.pairwise(captures)
    ):
        raise ValueError("capture source timestamps regress")
    stages = [("initial", "moving", "stopped").index(c["stage"]) for c in captures]
    if stages != sorted(stages):
        raise ValueError("noncausal capture phase sequence")
    starts0 = [q[0] for q in trace["event"] if q[1] == "start" and q[2] == run_id]
    stops0 = [q[0] for q in trace["event"] if q[1] == "stop" and q[2] == run_id]
    if (
        len(starts0) != 1
        or len(stops0) != 1
        or any(c["end"] > starts0[0] for c in captures if c["stage"] == "initial")
    ):
        raise ValueError("initial capture not independently before Start")
    bymodel = {k: [] for k in MODELS}
    progress = []
    clipped_corner_ink = []
    for row in captures:
        # Fixed file names local to this run (not paths supplied by the trace).
        name = row["name"]
        if not name or Path(name).name != name:
            raise ValueError("unsafe capture basename")
        with Image.open(Path(folder) / name) as im:
            if wgc_client:
                # A Windows 11 compositor surface includes the two rounded window
                # corners. Their fixed 8 DIP squares never intersect any test lane.
                # Preserve raw PNG and count all excluded non-background pixels.
                im = im.convert("RGB")
                cr = max(1, round(8 * dpi / 96))
                ink = 0
                for box in (
                    (0, im.height - cr, cr, im.height),
                    (im.width - cr, im.height - cr, im.width, im.height),
                ):
                    channels = ImageChops.difference(
                        im.crop(box), Image.new("RGB", (cr, cr), BG)
                    ).split()
                    levels = ImageChops.lighter(
                        ImageChops.lighter(channels[0], channels[1]), channels[2]
                    )
                    ink += sum(levels.histogram()[12:])
                    im.paste(BG, box)
                clipped_corner_ink.append(ink)
            cells = inspect_image(im, dpi, grid)
        if row["stage"] == "moving":
            band = phase_band((row["begin"], row["end"]), anchors, freq)
            mid = (row["begin"] + row["end"]) // 2
            prior = [leg for leg, b, _ in anchors if b <= mid]
            progress.append(
                [prior[-1] % 2, (band[0] + band[1]) / 2] if prior else [-1, 0]
            )
        else:
            band = (0, 0)
        for k in MODELS:
            bymodel[k].append(
                dict(
                    name=name,
                    begin=row["begin"],
                    end=row["end"],
                    stage=row["stage"],
                    **judge_pixels(cells, count, band, k, grid),
                )
            )
    # Check three distinct interior portions of EACH direction and independently static samples.
    spread = all(
        all(
            any(d == direction and lo <= p <= hi for d, p in progress)
            for lo, hi in ((0.05, 0.32), (0.34, 0.66), (0.68, 0.95))
        )
        for direction in (0, 1)
    )
    phases = Counter(r["stage"] for r in captures)
    full = spread and phases["initial"] >= 1 and phases["stopped"] >= 2
    passing = [k for k in MODELS if full and all(r["pass"] for r in bymodel[k])]
    # Exactness is bounded by the pixel grid, measured client pixels and a real following turn.
    pixel_tol = max(0.62, 96 / dpi)
    witnesses = {}
    starts = [
        tick for tick, way, rr in trace["event"] if rr == run_id and way == "start"
    ]
    stops = [tick for tick, way, rr in trace["event"] if rr == run_id and way == "stop"]
    for k in MODELS:
        moving = [
            z
            for z in bymodel[k]
            if z["stage"] == "moving"
            and z["pass"]
            and z["observed_x_DIP_range"]
            and z["observed_alpha_range"]
        ]
        terminal = []
        for (leg, _, _), (next_leg, reverse, _) in itertools.pairwise(anchors):
            if leg % 2 or next_leg != leg + 1:
                continue
            for z in moving:
                x, y = z["observed_x_DIP_range"]
                al, ah = z["observed_alpha_range"]
                if (
                    0 <= reverse - z["end"] <= 0.12 * freq
                    and z["begin"] <= z["end"] <= reverse
                    and motion - pixel_tol <= x <= y <= motion + pixel_tol
                    and 0.315 <= al <= ah <= 0.385
                ):
                    terminal.append(
                        {
                            "leg": leg,
                            "name": z["name"],
                            "range_x_DIP": [x, y],
                            "range_alpha": [al, ah],
                            "captured_before_actual_reverse_ms": 1000
                            * (reverse - z["end"])
                            / freq,
                        }
                    )
        changed = [
            z
            for z in moving
            if z["observed_x_DIP_range"][0] > pixel_tol + 0.1 * scale
            and z["observed_alpha_range"][1] < 0.982
        ]
        first = changed[0] if changed else None
        stopped = [z for z in bymodel[k] if z["stage"] == "stopped"]
        mid = [
            z
            for z in moving
            if anchors
            and anchors[0][1] <= z["begin"]
            and len(anchors) > 1
            and z["end"] <= anchors[1][1]
            and 2 * scale < min(z["observed_x_DIP_range"])
            and max(z["observed_x_DIP_range"]) < 18 * scale
        ]
        mids = []
        for z in mid:
            if not mids or min(z["observed_x_DIP_range"]) > mids[-1]["range_x_DIP"][
                1
            ] + max(2.5 * scale, 0.5 * 96 / dpi):
                mids.append(
                    {
                        "name": z["name"],
                        "range_x_DIP": z["observed_x_DIP_range"],
                        "range_alpha": z["observed_alpha_range"],
                    }
                )
        witnesses[k] = {
            "terminal_before_reverse": terminal or None,
            "terminal_status": "observed within stated tolerances"
            if terminal
            else "unavailable (not inferred from schedule)",
            "terminal_tolerance_DIP": pixel_tol,
            "alpha_interval_for_terminal": [0.315, 0.385],
            "two_distinct_midpoints_first_forward": mids[:2],
            "earliest_captured_change": None
            if not first or not starts
            else {
                "name": first["name"],
                "end_after_Start_ms_upper_bound": 1000
                * (first["end"] - starts[0])
                / freq,
                "range_x_DIP": first["observed_x_DIP_range"],
                "range_alpha": first["observed_alpha_range"],
            },
            "first_physically_changed_frame_serial": None,
            "stopped_rasters_restored": len(stopped) >= 2
            and all(z["pass"] and stops and z["begin"] >= stops[0] for z in stopped),
            "max_observed_min_x_across_active_DIP": max(
                (z["observed_x_DIP_range"][0] for z in moving), default=None
            ),
        }
    passing = [
        k
        for k in passing
        if len(witnesses[k]["two_distinct_midpoints_first_forward"]) == 2
        and witnesses[k]["earliest_captured_change"]
        and witnesses[k]["stopped_rasters_restored"]
    ]
    return {
        "actual_motion_witness": witnesses,
        "pixels_ok": bool(passing),
        "visual_status": (
            "verified"
            if passing
            else "unavailable_ambiguous_colour_core"
            if full
            and any(
                set().union(*(set(row["fail_counts"]) for row in bymodel[k]))
                == {"unresolved colour core"}
                for k in MODELS
            )
            else "failed"
        ),
        "spatial_resolution": spatial,
        "wgc_lower_8dip_corners_excluded_ink_by_capture": clipped_corner_ink,
        "grid": grid,
        "total": grid * grid,
        "models_passing_every_image": passing,
        "interior_time_coverage_both_directions": spread,
        "stages": dict(phases),
        "observations": bymodel,
        "qpc_lag_allowance_ms": 45,
        "note": "One model for every sample; .35 vs 1 endpoints and motion checked from actual raster; PrintWindow is not physical present.",
    }
