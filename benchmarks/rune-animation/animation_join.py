"""Join independent private visual and visible timing suites without copying data or double-counting a process."""

import argparse
import csv
import json
from collections import Counter, defaultdict
from pathlib import Path

from animation_counter import audit
from animation_grid import checked_count, shape
from animation_trace import trial_trace
from run_animation import aggregate, offline, write_new


def ident(d):
    host = d.get("host") or {}
    k = (
        host.get("name"),
        host.get("windows_build"),
        d.get("pid"),
        d.get("launch_tick"),
        d.get("qpc_frequency"),
        d.get("exe_sha256"),
    )
    return k if all(k) else None


def join(sources, output, replay=False):
    if not sources:
        raise ValueError("at least one source suite required")
    base = [Path(p).resolve(strict=True) for p in sources]
    if len(set(base)) != len(base):
        raise ValueError("same suite supplied twice")
    records = []
    seen = set()
    ordinal = Counter()
    versions = defaultdict(set)
    hosts = defaultdict(set)
    title_reports = []
    for src in base:
        matrix = json.loads((src / "matrix.json").read_text(encoding="utf-8-sig"))
        for e in matrix["trials"]:
            name = e["folder"]
            if Path(name).name != name:
                raise ValueError("invalid trial folder")
            folder = (src / name).resolve()
            if folder != src / name:
                raise ValueError("aliased/non-direct trial directory")
            out = dict(e, suite=str(src), source_repeat=e["repeat"])
            if (
                not (folder / "driver.json").is_file()
                or not (folder / "report.json").is_file()
            ):
                out["error"] = e.get("error", "missing driver or report")
                out["not_launched"] = "not launched:" in str(out["error"])
                records.append(out)
                continue
            d = json.loads((folder / "driver.json").read_text(encoding="utf-8-sig"))
            uid = ident(d)
            if uid is None or uid in seen:
                raise ValueError(f"unverified or duplicated process identity: {folder}")
            seen.add(uid)
            grid, total = shape(d)
            if shape(e) != (grid, total):
                raise ValueError(f"{folder}: grid differs")
            out.update(grid=grid, total=total)
            for k in (
                "mode",
                "requested",
                "count",
                "purpose",
                "exe_sha256",
                "bridge_dll_sha256",
                "skia_dll_sha256",
                "dpi",
                "client",
            ):
                if e.get(k) != d.get(k):
                    raise ValueError(f"{folder}: driver/matrix disagree on {k}")
            r = (
                offline(folder)
                if replay
                else json.loads(
                    (folder / "report.json").read_text(encoding="utf-8-sig")
                )
            )
            if any(r.get(k) != e[k] for k in ("mode", "requested", "count")):
                raise ValueError(f"{folder}: report belongs to another configuration")
            if ("grid" in r or "total" in r) and shape(r) != (grid, total):
                raise ValueError(f"{folder}: report belongs to another grid")
            for k in (
                "button_lifecycle_proven",
                "models_with_observed_terminal",
                "visible_observer",
                "suite_identity",
                "process_identity",
                "stage_ok",
                "actual_backend",
                "visual_and_protocol_ok",
                "motion_fully_observed",
                "models_passing_every_image",
                "performance_environment_ok",
                "completed_stage_fps",
                "actual_leg_period_ms",
            ):
                out[k] = r.get(k)
            if d.get("purpose") == "witness":
                wp = folder / "wgc.json"
                if wp.exists():
                    proof = json.loads(wp.read_text(encoding="utf-8-sig"))
                    samples = proof.get("samples", [])
                    if len(samples) != len(d.get("captures", [])) or any(
                        s.get("source_tick") != z.get("begin")
                        or not (0 <= s.get("unobscured_samples", -1) <= 9)
                        or s.get("pid") != d.get("pid")
                        for s, z in zip(samples, d.get("captures", []))
                    ):
                        raise ValueError(
                            f"{folder}: WGC and saved capture evidence disagree"
                        )
                    out["witness_provider"] = "Windows Graphics Capture own HWND"
                    out["witness_focused_all"] = all(
                        s.get("foreground_before") and s.get("foreground_after")
                        for s in samples
                    )
                    out["witness_provider_sha256"] = proof.get("sha256")
                    out["witness_source_hashes"] = proof.get("capture_source_sha256")
                    out["witness_exposed_all"] = all(
                        s.get("unobscured_samples") == 9 for s in samples
                    )
                else:
                    out["witness_provider"] = "PrintWindow owned HWND"
            if d.get("purpose") == "timing":
                out["foreground"] = r.get("foreground_samples_all_unobscured")
                out["gpu_background"] = r.get("gpu_baseline_percent")
                out["process_cpu_cores"] = (r.get("resource") or {}).get(
                    "mean_cpu_cores"
                )
                out["steady_fps"] = r.get("steady_fps")
                out["p50_ms"] = (r.get("steady_intervals_ms") or {}).get("p50")
                out["p95_ms"] = (r.get("steady_intervals_ms") or {}).get("p95")
                out["p99_ms"] = (r.get("steady_intervals_ms") or {}).get("p99")
                out["private_p95_bytes"] = (
                    (r.get("resource") or {}).get("private_bytes") or {}
                ).get("p95")
                out["reason"] = "; ".join(r.get("problems", []))
                if not r.get("stage_ok"):
                    out["completed_stage_fps"] = (
                        None  # unvalidated stage: not a zero frame rate
                    )
            cfg = e["requested"], grid, checked_count(e["count"], grid)
            versions[cfg].add(
                json.dumps(
                    [d.get("harness_sha256"), d.get("shared_driver_sha256")],
                    sort_keys=True,
                )
            )
            hosts[cfg].add(uid[:2])
            slot = (e["mode"], *cfg, e["purpose"])
            ordinal[slot] += 1
            out["repeat"] = ordinal[slot]
            out["process_key"] = uid
            if e["purpose"] == "timing":
                t, _ = trial_trace(folder)
                z = audit(t, d)
                z.update(
                    source_suite=str(src),
                    folder=name,
                    requested=e["requested"],
                    grid=grid,
                    total=total,
                    count=e["count"],
                )
                title_reports.append(z)
            records.append(out)
    # A suite requesting the fourth mode remains a four-mode experiment even if
    # all of its Skia processes were cancelled before launch.
    groups = aggregate(
        [r for r in records if not r.get("not_launched")],
        expected_modes={r["mode"] for r in records},
    )
    for (req, grid, count), sv in versions.items():
        key = f"{req}-{count}" if grid == 20 else f"{req}-g{grid}-n{count}"
        g = groups[key]
        g["same_host_and_acquisition_code"] = (
            len(sv) == 1 and len(hosts[(req, grid, count)]) == 1
        )
        for key in ("three_way_condition_matched", "four_way_condition_matched", "comparison_condition_matched"):
            g[key] &= g["same_host_and_acquisition_code"]
    output.mkdir(parents=True, exist_ok=False)
    write_new(
        output / "joined.json",
        {
            "sources": list(map(str, base)),
            "trials": records,
            "groups": groups,
            "note": "Unique process keys; numeric repeat labels are reindexed across sources only, original source_repeat retained. No raw files duplicated.",
        },
    )
    write_new(output / "fps-title-checks.json", title_reports)
    with (output / "trials.csv").open("x", encoding="utf-8-sig", newline="") as stream:
        fields = (
            "suite",
            "folder",
            "mode",
            "requested",
            "grid",
            "total",
            "count",
            "purpose",
            "source_repeat",
            "repeat",
            "completed_stage_fps",
            "stage_ok",
            "visual_and_protocol_ok",
            "motion_fully_observed",
            "performance_environment_ok",
            "foreground",
            "gpu_background",
            "process_cpu_cores",
            "steady_fps",
            "p50_ms",
            "p95_ms",
            "p99_ms",
            "private_p95_bytes",
            "witness_provider",
            "witness_focused_all",
            "reason",
            "not_launched",
            "error",
        )
        w = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        w.writeheader()
        w.writerows(records)
    return groups


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("suites", nargs="+", type=Path)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument(
        "--replay",
        action="store_true",
        help="recompute original pixel/trace data instead of using completed reports",
    )
    a = p.parse_args()
    print(json.dumps(join(a.suites, a.out, a.replay), indent=2))
