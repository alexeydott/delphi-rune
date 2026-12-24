"""Condense completed trials, without pooling different frame endpoints or creating an FPS league table."""

import argparse
import csv
import json
from pathlib import Path


def summarize(indir, output, replay=False):
    from run_animation import offline

    records = json.loads((indir / "matrix.json").read_text(encoding="utf-8-sig"))[
        "trials"
    ]
    rows = []
    seen = set()
    for trial in records:
        name = trial["folder"]
        if Path(name).name != name or name in seen:
            raise ValueError("unexpected/duplicate trial folder")
        seen.add(name)
        path = indir / name
        # Reject outside-folder reparse link or moved data.
        if path.resolve() != indir.resolve() / name:
            raise ValueError("aliased trial folder is not an independent direct child")
        r = (
            offline(path)
            if replay
            and (path / "driver.json").exists()
            and (path / "app.csv").exists()
            else {"problems": ["replay unavailable: missing driver.json or app.csv"]}
            if replay
            else json.loads((path / "report.json").read_text(encoding="utf-8-sig"))
            if (path / "report.json").exists()
            else {}
        )
        item = {
            key: trial.get(key)
            for key in (
                "folder",
                "repeat",
                "purpose",
                "mode",
                "requested",
                "count",
                "exe_sha256",
                "bridge_dll_sha256",
                "skia_dll_sha256",
            )
        }
        item["grid"] = trial.get("grid", 20)
        item["total"] = trial.get("total", 400)
        item["visual_status"] = r.get("visual_status")
        item["actual_backend"] = " / ".join(
            q for q in (r.get("actual_backend") or []) if q
        )
        item["issue"] = trial.get("error") or "; ".join(r.get("problems", []))
        if trial["purpose"] == "timing":
            item.update(
                completed_stage=r.get("stage"),
                stage_ok=r.get("stage_ok"),
                initial_construction_ms=r.get("initial_construction_ms"),
                environment_ok=r.get("performance_environment_ok"),
                completed=r.get("completed_stage_frames"),
                completion_hz=r.get("completed_stage_fps"),
                steady_hz=r.get("steady_fps"),
                steady_coverage=r.get("steady_observed_fraction"),
                over_16_67ms=r.get("over_budget_intervals"),
                displayed_fps=None,
                display_drops=None,
                active_cpu_cores=r.get("resource", {}).get("mean_cpu_cores"),
                external_cpu_p95_percent=(r.get("external_cpu_active") or {}).get(
                    "p95_percent"
                ),
                private_p95_bytes=r.get("resource", {})
                .get("private_bytes", {})
                .get("p95"),
                private_max_sample_bytes=r.get("resource", {})
                .get("private_bytes", {})
                .get("max"),
                ws_max_sample_bytes=r.get("resource", {})
                .get("working_set_bytes", {})
                .get("max"),
                active_process_cycles=r.get("resource", {}).get("process_cycles"),
                idle_before=r.get("idle", {}).get("before", {}).get("completed"),
                idle_after=r.get("idle", {}).get("after", {}).get("completed"),
                recorded_unchanged=(r.get("observed_attempts") or {}).get("unchanged"),
                recorded_skipped=(r.get("observed_attempts") or {}).get("skipped"),
            )
            for k in (
                "intervals_ms",
                "steady_intervals_ms",
                "actual_leg_period_ms",
                "actual_submit_ms",
                "one_time_loop_submission_ms",
                "actual_reset_submission_ms",
            ):
                for p in ("n", "p50", "p95", "p99"):
                    item[k + "_" + p] = r.get(k, {}).get(p)
        else:
            good = r.get("models_passing_every_image", [])
            points = next(
                (
                    r["actual_motion_witness"][k]
                    for k in good
                    if r["actual_motion_witness"][k].get("terminal_before_reverse")
                ),
                r.get("actual_motion_witness", {}).get(good[0], {}) if good else {},
            )
            item.update(
                pixels_ok=r.get("visual_and_protocol_ok"),
                visible_pixel_witness=(r.get("visible_observer") or {}).get("eligible"),
                terminal_models="/".join(r.get("models_with_observed_terminal", [])),
                button_lifecycle_proven=r.get("button_lifecycle_proven"),
                terminal_observed=(
                    bool(points.get("terminal_before_reverse")) if good else None
                ),
                blend="/".join(good),
                first_changed_capture_upper_bound_ms=(
                    points.get("earliest_captured_change") or {}
                ).get("end_after_Start_ms_upper_bound"),
                max_observed_min_x_across_active_DIP=points.get(
                    "max_observed_min_x_across_active_DIP"
                ),
            )
        rows.append(item)
    keys = list(dict.fromkeys(k for row in rows for k in row))
    with output.open("x", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=keys)
        writer.writeheader()
        writer.writerows(rows)
    return rows


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("indir", type=Path)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument(
        "--replay",
        action="store_true",
        help="recompute original raw traces, resource snapshots, pixels",
    )
    a = p.parse_args()
    print(len(summarize(a.indir, a.out, a.replay)), "trials")
