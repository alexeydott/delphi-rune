"""Package the empirical, private-desktop, scalable animation trials; never rank physical FPS.

If an overloaded test ignores Stop, retain its failed UI trial. An explicitly
secondary, predeclared six-second diagnostic may be extracted from first-button
run start+2.4s; close is never a successful button event or an endpoint for that
window. This is not a replacement measurement or a strict comparative sample.
"""

import argparse
import csv
import hashlib
import itertools
import json
import zipfile
from pathlib import Path

from animation_evidence import CORE, SHARED
from animation_grid import shape
from animation_trace import NAMES, _resources, percentile, trial_trace


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def dump(path, obj):
    with path.open("x", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2, allow_nan=False)


def first_run_diagnostic(t, d, means):
    freq = int(t["meta"]["qpc_frequency"])
    rid = 2 if d.get("measurement") else 1
    real_start = [
        tick
        for tick, action, run, origin in t["control_origin"]
        if action == "start" and run == rid and origin == "button"
    ]
    actual_stop = [
        tick for tick, action, run in t["event"] if action == "stop" and run == rid
    ]
    if (
        len(real_start) != 1
        or len(actual_stop) != 1
        or not d.get("modules_valid")
        or not d.get("close_post_tick")
    ):
        return None
    delay, duration = means
    if rid == 2:
        a, b = d["measurement"]
        basis = "Original controller's measured second-run window; final Stop/button did not complete. Not a validated lifecycle."
    else:
        a = real_start[0] + round(delay * freq)
        b = a + round(duration * freq)
        basis = "First button run only; fixed [Start+2.4s,Start+8.4s), may include waiting for failed Stop; not second-run or steady."
    if not real_start[0] < a < b < min(actual_stop[0], d["close_post_tick"]):
        return None
    stage = NAMES[d["mode"]]
    allframes = [r for r in t["frame"] if a <= r[0] < b]
    if not allframes or any(s != stage or r != rid for _, s, _, r in allframes):
        return None
    ticks = [row[0] for row in allframes]
    if ticks != sorted(set(ticks)):
        return None
    back = [z[1:] for z in t["backend"] if z[0] <= a][-1:] + [
        z[1:] for z in t["backend"] if a < z[0] < b
    ]
    geom = [z[1:] for z in t["geometry"] if z[0] <= a][-1:] + [
        z[1:] for z in t["geometry"] if a < z[0] < b
    ]
    if (
        len(back) != 1
        or back[0][0] == "Unknown"
        or geom != [tuple(d["client"]) + (d["dpi"],)]
    ):
        return None
    if back[0][0] != {"cpu": "SoftwareCpu", "gpu": "HardwareGpu"}.get(d["requested"]):
        return None
    res = _resources(d["memory"], a, b, freq)
    return {
        "basis": basis,
        "source_run": rid,
        "source_qpc": [a, b],
        "backend": list(back[0]),
        "elapsed_s": (b - a) / freq,
        "frame_count": len(ticks),
        "hz": len(ticks) * freq / (b - a),
        "stage": stage,
        "intervals_ms": percentile(
            [1000 * (y - x) / freq for x, y in itertools.pairwise(ticks)]
        ),
        "first_offset_ms": (ticks[0] - a) * 1000 / freq,
        "last_gap_ms": (b - ticks[-1]) * 1000 / freq,
        "resource": res,
    }


def collect(suites, out):
    if len(set(suites)) != len(suites):
        raise ValueError("duplicate suites")
    out.mkdir(parents=True, exist_ok=False)
    rows = []
    details = []
    files = {}
    readonly = set()
    binaries = {}
    expected = {}

    def pack(z, arc, path):
        if arc in files or not path.is_file() or path.is_symlink():
            raise ValueError(f"unsafe or duplicate entry {path}")
        data = path.read_bytes()
        files[arc] = {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}
        z.writestr(arc, data)

    with zipfile.ZipFile(
        out / "raw-traces.zip", "x", zipfile.ZIP_DEFLATED, compresslevel=5
    ) as z:
        for folder in suites:
            folder = folder.resolve(strict=True)
            spec = read(folder / "matrix.json")
            for n in ("plan.json", "matrix.json"):
                pack(z, folder.name + "/" + n, folder / n)
            for e in spec["trials"]:
                rd = folder / e["folder"]
                if rd.resolve() != folder / Path(e["folder"]).name:
                    raise ValueError("indirect trial folder")
                for n in (
                    "driver.json",
                    "app.csv",
                    "app.csv.render.csv",
                    "report.json",
                ):
                    if (rd / n).is_file():
                        pack(z, folder.name + "/" + rd.name + "/" + n, rd / n)
                r = read(rd / "report.json") if (rd / "report.json").is_file() else {}
                d = read(rd / "driver.json") if (rd / "driver.json").is_file() else {}
                t, d = trial_trace(rd) if (rd / "app.csv").is_file() and d else ({}, d)
                grid, total = shape(e)
                if (
                    d.get("desktop") != "private"
                    or d.get("captures")
                    or shape(d) != (grid, total)
                ):
                    raise ValueError("contaminated trial or inconsistent geometry")
                key = d["pid"], d["launch_tick"], d["exe_sha256"]
                if key in readonly:
                    raise ValueError("duplicate process")
                readonly.add(key)
                for n, digest in {
                    **d["harness_sha256"],
                    **d["shared_driver_sha256"],
                }.items():
                    if n in expected and digest != expected[n]:
                        raise ValueError(
                            f"workload driver version changed during trials: {n}"
                        )
                    expected[n] = digest
                binaries.setdefault(d["mode"], set()).add(d["exe_sha256"])
                if d.get("bridge_dll_sha256"):
                    binaries.setdefault("bridge DLL", set()).add(d["bridge_dll_sha256"])
                if d.get("skia_dll_sha256"):
                    binaries.setdefault("Skia DLL", set()).add(d["skia_dll_sha256"])
                if t.get("meta") and (
                    shape(t["meta"]) != (grid, total)
                    or int(t["meta"]["count"]) != e["count"]
                ):
                    raise ValueError("trace workload disagrees")
                fallback = (
                    first_run_diagnostic(t, d, (2.4, 6.0))
                    if t.get("frame") and not r.get("stage_ok")
                    else None
                )
                dd = {
                    "suite": folder.name,
                    "trial": rd.name,
                    "source_error": e.get("error"),
                    "report": r,
                    "unqualified_but_anchored_diagnostic": fallback,
                    "actual_control_origins": t.get("control_origin", []),
                    "true_build_intervals": t.get("build", []),
                    "driver_clicks": d.get("clicks", []),
                    "close_post_tick": d.get("close_post_tick"),
                }
                details.append(dd)
                src = r if r.get("stage_ok") else {}
                res = src.get("resource", {})
                base = {
                    "suite": folder.name,
                    "trial": rd.name,
                    "mode": d["mode"],
                    "requested": d["requested"],
                    "grid": grid,
                    "total": total,
                    "active": d["count"],
                    "desktop": d["desktop"],
                    "dpi": d["dpi"],
                    "client": "x".join(map(str, d["client"])),
                    "lifecycle_steady_verified": bool(src),
                    "stage": NAMES[d["mode"]],
                    "actual_backend": "/".join(
                        v
                        for v in (
                            r.get("actual_backend")
                            or (fallback or {}).get("backend")
                            or (t.get("backend") or [[0]])[-1][1:]
                        )
                        if v
                    ),
                    "stage_frames": src.get("completed_stage_frames"),
                    "stage_hz": src.get("completed_stage_fps"),
                    "steady_hz": src.get("steady_fps"),
                    "steady_coverage": src.get("steady_observed_fraction"),
                    "full_window_p50_ms": (src.get("intervals_ms") or {}).get("p50"),
                    "full_window_p95_ms": (src.get("intervals_ms") or {}).get("p95"),
                    "full_window_p99_ms": (src.get("intervals_ms") or {}).get("p99"),
                    "steady_p50_ms": (src.get("steady_intervals_ms") or {}).get("p50"),
                    "steady_p95_ms": (src.get("steady_intervals_ms") or {}).get("p95"),
                    "steady_p99_ms": (src.get("steady_intervals_ms") or {}).get("p99"),
                    "steady_interval_count": (src.get("steady_intervals_ms") or {}).get(
                        "n"
                    ),
                    "cpu_cores": res.get("mean_cpu_cores"),
                    "private_p95_bytes": (res.get("private_bytes") or {}).get("p95"),
                    "working_set_peak_sample_bytes": (
                        res.get("working_set_bytes") or {}
                    ).get("max"),
                    "submit_median_ms": (src.get("actual_submit_ms") or {}).get("p50"),
                    "leg_median_ms": (src.get("actual_leg_period_ms") or {}).get("p50"),
                    "construction_observed_ms": r.get("initial_construction_ms"),
                    "quiet_after_stop": (src.get("idle", {}).get("after") or {}).get(
                        "quiet"
                    ),
                    "external_cpu_p95": (src.get("external_cpu_active") or {}).get(
                        "p95_percent"
                    ),
                    "gpu_before_after": r.get("gpu_baseline_percent"),
                    "secondary_source": (fallback or {}).get("basis"),
                    "secondary_source_run": (fallback or {}).get("source_run"),
                    "secondary_observed_frames": (fallback or {}).get("frame_count"),
                    "secondary_observed_hz": (fallback or {}).get("hz"),
                    "secondary_observed_interval_p95": (
                        (fallback or {}).get("intervals_ms") or {}
                    ).get("p95"),
                    "source_error": e.get("error") or "; ".join(r.get("problems", [])),
                    "ranking": False,
                    "display_hz": None,
                }
                if base["construction_observed_ms"] is None and t.get("build"):
                    b0, b1, _ = t["build"][0]
                    base["construction_observed_ms"] = (
                        1000 * (b1 - b0) / d["qpc_frequency"]
                    )
                rows.append(base)
        here = Path(__file__).absolute().parent
        for n in [
            *CORE,
            "animation_counter.py",
            "animation_summary.py",
            "test_scale_report.py",
            Path(__file__).name,
        ]:
            pack(z, "frozen/benchmarks/rune-animation/" + n, here / n)
        for group in ("benchmarks/rune-compare", "tests/acceptance"):
            for n in SHARED:
                path = here.parents[1] / group / n
                if path.is_file():
                    pack(z, "frozen/" + group + "/" + n, path)
    for n, digest in expected.items():
        candidates = [
            ck
            for name, ck in files.items()
            if name.startswith("frozen/") and name.endswith("/" + n)
        ]
        if len(candidates) != 1 or candidates[0]["sha256"] != digest:
            raise ValueError(f"could not preserve exact driver code for {n}")
    if not rows:
        raise ValueError("no trials")
    if any(len(x) != 1 for x in binaries.values()):
        raise ValueError("unmatched subject binaries across series")
    rows.sort(key=lambda r: (r["grid"], r["requested"], r["mode"]))
    with (out / "trials.csv").open("x", encoding="utf-8-sig", newline="") as stream:
        w = csv.DictWriter(stream, fieldnames=rows[0])
        w.writeheader()
        w.writerows(rows)
    dump(out / "details.json", details)
    dump(
        out / "manifest.json",
        {
            "files": files,
            "apps": {k: next(iter(v)) for k, v in binaries.items()},
            "actual_private_trials": len(rows),
            "separate_process_count": len(readonly),
            "strict_display_ranking": None,
        },
    )
    with zipfile.ZipFile(out / "raw-traces.zip") as z:
        for name, ck in files.items():
            if hashlib.sha256(z.read(name)).hexdigest() != ck["sha256"]:
                raise ValueError(name)
    return rows


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("suites", type=Path, nargs="+")
    p.add_argument("--out", required=True, type=Path)
    a = p.parse_args()
    for x in collect(a.suites, a.out):
        print(
            x["grid"],
            x["mode"],
            x["requested"],
            x["lifecycle_steady_verified"],
            x["stage_hz"],
            x["secondary_observed_hz"],
            x["source_error"],
        )
