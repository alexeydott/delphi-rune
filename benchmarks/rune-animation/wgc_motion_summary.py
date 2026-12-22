"""Independent offline *geometry* report for WGC, not an exemption from the timing gate.

Reads raw, unmodified client PNGs; Windows 11 can composite rounded lower
corners. Exclude only the two predeclared 8-DIP lower-corner squares, which are
well beyond the last grid row (cy 552) and all lanes. Report differences both
before and after that non-client-shaped exclusion. Never fits timing tolerances.
"""

import argparse
import csv
import json
from pathlib import Path
from statistics import median

from PIL import Image, ImageChops

from animation_grid import checked_count, shape
from animation_pixels import BG, MODELS, inspect_image, judge_pixels, phase_band
from animation_trace import real_anchors, trial_trace


def observations(folder):
    t, d = trial_trace(folder)
    proof = json.loads((folder / "wgc.json").read_text(encoding="utf-8-sig"))
    cap, samples = d["captures"], proof["samples"]
    if len(cap) != len(samples) or d["purpose"] != "witness":
        raise ValueError("not a registered WGC witness series")
    freq = d["qpc_frequency"]
    grid, total = shape(d)
    count = checked_count(d["count"], grid)
    dpi = d["dpi"]
    scale = 20 / grid
    travel = 20 * scale
    beg = [a[0] for a in t["event"] if a[1:] == ("start", 1)]
    end = [a[0] for a in t["event"] if a[1:] == ("stop", 1)]
    anchors = real_anchors(t, 1)
    if not beg or not anchors:
        raise ValueError("no real Start/anchors")
    records = []
    if grid != 20:
        from animation_dense import resolution

        if not resolution(grid, dpi)["available"]:
            raise ValueError(
                f"{grid}x{grid} @ {dpi} DPI lacks enough physical pixels for independent per-cell evidence"
            )
    for a, z in zip(cap, samples):
        if (
            z["pid"] != d["pid"]
            or a["begin"] != z["source_tick"]
            or a["end"] != z["source_tick"]
            or not (z["source_tick"] <= z["read_end"] + 2)
        ):
            raise ValueError("source timestamps or capture identity disagree")
        name = Path(a["name"])
        if len(name.parts) != 1:
            raise ValueError("unexpected PNG basename")
        with Image.open(folder / name) as image:
            im = image.convert("RGB")
        cr = max(1, round(8 * dpi / 96))
        delta = ImageChops.difference(im, Image.new("RGB", im.size, BG))
        diff_ch = delta.split()
        binary = ImageChops.lighter(
            ImageChops.lighter(diff_ch[0], diff_ch[1]), diff_ch[2]
        ).point([0 if n < 12 else 255 for n in range(256)])
        corners = (
            (0, im.height - cr, cr, im.height),
            (im.width - cr, im.height - cr, im.width, im.height),
        )
        corner_ink = sum(binary.crop(b).histogram()[255] for b in corners)
        for b in corners:
            im.paste(BG, b)
        cells = inspect_image(im, dpi, grid)
        source = z["source_tick"]
        ld = [k for k in anchors if k[1] <= source]
        leg = ld[-1][0] if ld else None
        for model in MODELS:
            full = a["stage"] == "moving"
            ideal = phase_band((source, source), anchors, freq) if full else (0.0, 0.0)
            physical = judge_pixels(
                cells, count, (0.0, 1.0) if full else (0.0, 0.0), model, grid
            )
            timed = judge_pixels(cells, count, ideal, model, grid)
            xr = physical.get("observed_x_DIP_range")
            ar = physical.get("observed_alpha_range")
            phase = median(xr) / travel if xr else None
            deviation = None
            if phase is not None and full:
                deviation = round(
                    1000 * max(ideal[0] - phase, 0.0, phase - ideal[1]), 2
                )
            records.append(
                {
                    "name": str(name),
                    "stage": a["stage"],
                    "leg": leg,
                    "model": model,
                    "source": source,
                    "new_WGC_source": z["new_frame_obtained"],
                    "all_shapes_and_color_path": physical["pass"],
                    "physical_errors": physical["fail_counts"],
                    "shape_examples": physical["examples"],
                    "ideal_time_gate": timed["pass"],
                    "time_errors": timed["fail_counts"],
                    "observed_x_min": xr[0] if xr else None,
                    "observed_x_max": xr[1] if xr else None,
                    "observed_alpha_min": ar[0] if ar else None,
                    "observed_alpha_max": ar[1] if ar else None,
                    "additional_progress_discrepancy_ms": deviation,
                    "corner_ink_pixels": corner_ink,
                    "nine_point_visible": z["unobscured_samples"],
                    "foreground": z["foreground_before"] and z["foreground_after"],
                }
            )
    result = {}
    for model in MODELS:
        vals = [x for x in records if x["model"] == model]
        if not vals:
            continue
        physical = all(x["all_shapes_and_color_path"] for x in vals)
        good = [v for v in vals if v["all_shapes_and_color_path"]]
        moving = [
            v
            for v in good
            if v["stage"] == "moving" and v["observed_x_min"] is not None
        ]
        sets = [
            v for v in good if v["stage"] == "stopped" and end and v["source"] >= end[0]
        ]
        changed = [
            v
            for v in moving
            if v["observed_x_min"] > max(0.62, 96 / dpi) + 0.1 * scale
            and v["observed_alpha_max"] < 0.98
        ]
        reverse = [v for v in moving if v["leg"] == 1]
        range_by_direction = {}
        for di in (0, 1):
            xs = [(v["source"], v["observed_x_min"]) for v in moving if v["leg"] == di]
            range_by_direction[str(di)] = (
                [round(min(x[1] for x in xs), 3), round(max(x[1] for x in xs), 3)]
                if xs
                else None
            )
        first_mid = []
        for v in moving:
            if (
                v["leg"] == 0
                and 0.10 * travel < v["observed_x_min"]
                and v["observed_x_max"] < 0.90 * travel
                and (
                    not first_mid
                    or v["observed_x_min"] > first_mid[-1]["x"] + 2.5 * scale
                )
            ):
                first_mid.append(
                    {
                        "image": v["name"],
                        "x": round(v["observed_x_min"], 3),
                        "alpha": round(v["observed_alpha_max"], 4),
                    }
                )
        apex = []
        for leg, rev, _ in anchors:
            if leg % 2 == 0:
                continue
            for v in moving:
                if (
                    0 <= rev - v["source"] <= 0.12 * freq
                    and v["observed_x_min"] >= travel - max(0.62, 96 / dpi)
                    and 0.315
                    <= v["observed_alpha_min"]
                    <= v["observed_alpha_max"]
                    <= 0.385
                ):
                    apex.append(
                        {
                            "image": v["name"],
                            "forward_leg": leg - 1,
                            "source_to_reverse_ms": round(
                                1000 * (rev - v["source"]) / freq, 2
                            ),
                            "x": [v["observed_x_min"], v["observed_x_max"]],
                            "alpha": [v["observed_alpha_min"], v["observed_alpha_max"]],
                        }
                    )
        result[model] = {
            "all_samples_shapes_blend": bool(physical),
            "valid_initial": any(v["stage"] == "initial" for v in good),
            "real_first_observed_change_after_start_ms": None
            if not changed
            else round(1000 * (changed[0]["source"] - beg[0]) / freq, 2),
            "first_forward_two_observed_intermediate": first_mid[:2],
            "range_first_two_legs": range_by_direction,
            "preturn_terminal": apex or None,
            "reverse_motion_observed": bool(
                len(reverse) >= 2
                and reverse[0]["observed_x_min"]
                > reverse[-1]["observed_x_max"] + 2 * scale
            ),
            "post_stop_restored": bool(len(sets) >= 2),
            "new_source_frames_stable_after_stop": len({v["source"] for v in sets}),
            "all_predeclared_temporal_samples_pass": physical
            and all(v["ideal_time_gate"] for v in vals),
            "temporal_fails": sum(not v["ideal_time_gate"] for v in vals),
            "maximum_additional_progress_discrepancy_ms": max(
                (v["additional_progress_discrepancy_ms"] or 0 for v in vals),
                default=None,
            ),
        }
    return {
        "mode": d["mode"],
        "requested": d["requested"],
        "actual_backend": t["backend"][-1][1:] if t["backend"] else None,
        "grid": grid,
        "total": total,
        "count": count,
        "process_id": d["pid"],
        "complete_start_stop": bool(len(beg) == len(end) == 1),
        "actual_WGC_samples": len(samples),
        "unique_source_QPCs": len({r["source"] for r in records}),
        "hashes": d["exe_sha256"],
        "per_cell_lanes_checked": total,
        "excluded_areas": "Two lower 8-DIP corner squares outside all lanes; raw PNG unchanged.",
        "all_samples_unobscured": bool(
            samples and all(s["unobscured_samples"] == 9 for s in samples)
        ),
        "all_focused": bool(
            samples
            and all(s["foreground_before"] and s["foreground_after"] for s in samples)
        ),
        "models": result,
        "performance_rank": None,
    }, records


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folders", nargs="+", type=Path)
    p.add_argument("--out", required=True, type=Path)
    a = p.parse_args()
    a.out.mkdir(parents=True, exist_ok=False)
    summaries = []
    rows = []
    for folder in a.folders:
        summary, data = observations(folder)
        summary["source"] = str(folder.resolve())
        summaries.append(summary)
        for v in data:
            rows.append(
                dict(
                    folder=folder.name,
                    requested=summary["requested"],
                    count=summary["count"],
                    **v,
                )
            )
    (a.out / "wgc-evidence.json").write_text(
        json.dumps(summaries, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    if rows:
        with (a.out / "wgc-pixels.csv").open(
            "x", encoding="utf-8-sig", newline=""
        ) as s:
            w = csv.DictWriter(s, fieldnames=rows[0])
            w.writeheader()
            w.writerows(rows)
    print(
        json.dumps(
            [
                {
                    k: r[k]
                    for k in (
                        "requested",
                        "grid",
                        "count",
                        "actual_WGC_samples",
                        "unique_source_QPCs",
                        "all_samples_unobscured",
                        "all_focused",
                        "models",
                    )
                }
                for r in summaries
            ],
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
