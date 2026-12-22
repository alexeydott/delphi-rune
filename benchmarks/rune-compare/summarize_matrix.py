"""Write compact tabular copies of trial reports, preserving per-mode stages and missing measurements."""

import argparse
import csv
import json
from pathlib import Path


def summarize(path, dest, recompute=False):
    path = Path(path)
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=False)
    trials, operations, cadence = [], [], []
    for case in sorted(path.iterdir()):
        report = case / "report.json"
        if not case.is_dir() or not report.is_file():
            continue
        if recompute and (case / "driver.json").is_file():
            from analysis_core import from_dir

            r = from_dir(case)
            (dest / (case.name + ".reviewed.json")).write_text(
                json.dumps(r, indent=2), encoding="utf-8"
            )
        else:
            r = json.loads(report.read_text(encoding="utf-8-sig"))
        base = {
            "case": case.name,
            "profile": r.get("profile"),
            "mode": r.get("mode"),
            "request": r.get("requested"),
            "backend": " / ".join(r.get("actual_backend", [])),
            "stage": r.get("frame_stage"),
        }
        c = r.get("measured_counts", {})
        mem = r.get("phase_process_resources", {}).get("measured", {})
        cells = r.get("visible_work_witness") or {}
        trials.append(
            base
            | {
                "valid_cells": r.get("valid_cell_operations"),
                "rank_eligible": r.get("comparison_eligible"),
                "submitted": c.get("sent"),
                "handled": c.get("applied"),
                "marked": c.get("marked"),
                "coalesced": c.get("coalesced_applied_marker"),
                "after_phase": c.get("matched_only_after_phase"),
                "over_budget_after_release": c.get("over_budget_after_release"),
                "cpu_s": mem.get("process_cpu_s"),
                "cpu_counter_resolution_limited": mem.get(
                    "cpu_time_counter_resolution_limited"
                ),
                "process_cycle_delta": mem.get("process_cycle_delta"),
                "mean_cores": mem.get("mean_cores"),
                "private_peak_mib": (
                    mem["sampled_max_private_bytes"] / 1048576
                    if "sampled_max_private_bytes" in mem
                    else None
                ),
                "ws_peak_mib": (
                    mem["sampled_max_working_set_bytes"] / 1048576
                    if "sampled_max_working_set_bytes" in mem
                    else None
                ),
                "total_host_busy_pct": mem.get("os_total_busy_pct"),
                "estimated_background_cpu_pct": mem.get(
                    "os_estimated_nonfixture_busy_pct"
                ),
                "max_sampled_gpu_pct": r.get("max_sampled_gpu_load_pct"),
                "idle_frames": r.get("phase_renderer_cadence", {})
                .get("idle", {})
                .get("frame_count"),
                "tree_build_ms": r.get("build_ms"),
                "first_stage_ms": r.get("startup_to_first_stage_ms"),
                "visual_pass": cells.get("pass_"),
                "actual_roi_fractions": json.dumps(
                    [
                        s["measured_fraction"]
                        for s in cells.get("checks", [])
                        if "measured_fraction" in s
                    ]
                ),
                "scroll_pass": r.get("interaction_phases", {})
                .get("scroll", {})
                .get("verified"),
                "resize_pass": r.get("interaction_phases", {})
                .get("resize", {})
                .get("verified"),
                "errors": "; ".join(r.get("errors", [])),
                "qualifications": "; ".join(r.get("qualifications", [])),
            }
        )
        for kind, metrics in r.get("by_operation", {}).items():
            for name, q in metrics.items():
                operations.append(
                    base
                    | {
                        "work": kind,
                        "metric": name,
                        "n": q["n"],
                        "p50_ms": q["p50"],
                        "p95_ms": q["p95"],
                        "p99_ms": q["p99"],
                        "small_n_p99": q["small_n_for_p99"],
                    }
                )
        for phase, m in r.get("phase_renderer_cadence", {}).items():
            q = m["interval_ms"]
            cadence.append(
                base
                | {
                    "phase": phase,
                    "frames": m["frame_count"],
                    "instrumented_fps": m["observed_frames_per_second"],
                    "n_intervals": q["n"],
                    "interval_p50_ms": q["p50"],
                    "interval_p95_ms": q["p95"],
                    "interval_p99_ms": q["p99"],
                    "repeated_markers": m["repeated_markers"],
                    "non_drawn_attempts": json.dumps(m["nondrawn_attempts"]),
                    "physical_dropped": None,
                }
            )
    for name, rows in (
        ("trials", trials),
        ("operations", operations),
        ("cadence", cadence),
    ):
        with (dest / (name + ".csv")).open(
            "x", encoding="utf-8-sig", newline=""
        ) as stream:
            if rows:
                writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
                writer.writeheader()
                writer.writerows(rows)
    print(
        f"{len(trials)} trial summaries, {len(operations)} per-operation rows, {len(cadence)} cadence phases"
    )
    return trials


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("matrix", type=Path)
    parser.add_argument("new_output", type=Path)
    parser.add_argument(
        "--recompute",
        action="store_true",
        help="revalidate raw data using the current offline checker and write a separate reviewed JSON for every trial",
    )
    opt = parser.parse_args()
    summarize(opt.matrix, opt.new_output, opt.recompute)
