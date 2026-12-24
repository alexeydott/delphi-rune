"""Cross-platform offline verifier of QPC animation traces. No app data are trusted as pixels."""

import csv
import itertools
import json
import math
from collections import Counter
from pathlib import Path

from animation_evidence import external_cpu, skia_runtime_valid
from animation_grid import checked_count, shape

ALL = (
    "build",
    "backend",
    "event",
    "control_origin",
    "frame",
    "attempt",
    "geometry",
    "leg",
    "turn",
    "submission",
    "sample",
    "view",
    "reset",
    "visibility",
)
CLASSES = {"SoftwareCpu", "SoftwareGpu", "HardwareGpu", "Unknown"}
NAMES = {"fmx": "painted", "fmx_skia": "painted", "bridge": "encoded", "rune": "encoded"}


def percentile(values):
    v = sorted(values)
    return dict(
        n=len(v),
        small_n_for_p99=len(v) < 100,
        **{
            f"p{q}": (v[math.ceil(q * len(v) / 100) - 1] if v else None)
            for q in (50, 95, 99)
        },
        max=max(v) if v else None,
    )


def read_trace(path):
    out = {k: [] for k in ALL}
    out.update(meta={}, extra={})
    with open(path, encoding="utf-8-sig", newline="") as stream:
        for i, row in enumerate(csv.reader(stream, strict=True), 1):
            if not row:
                continue
            tag, *a = row
            try:
                if tag == "meta":
                    k, v = a
                    if k in out["meta"] and out["meta"][k] != v:
                        raise ValueError("conflicting metadata")
                    out["meta"][k] = v
                elif tag == "event":
                    t, s, r = a
                    out[tag].append((int(t), s, int(r)))
                elif tag == "control_origin":
                    rr, action, tick, origin = a
                    out[tag].append((int(tick), action, int(rr), origin))
                elif tag == "backend":
                    t, s, api, adapter = a
                    out[tag].append((int(t), s, api, adapter))
                elif tag == "frame" or tag == "attempt":
                    t, s, h, r = a
                    out[tag].append((int(t), s, int(h), int(r)))
                elif tag == "geometry":
                    t, w, h, d = a
                    out[tag].append(tuple(map(int, (t, w, h, d))))
                elif tag == "visibility":
                    tick, flag = map(int, a)
                    if flag not in (0, 1):
                        raise ValueError("invalid visibility")
                    out[tag].append((tick, flag))
                elif tag == "build":
                    o, e, c = a
                    out[tag].append(tuple(map(int, (o, e, c))))
                elif tag == "leg":
                    r, i_, s, b, e, c = a
                    out[tag].append((int(r), int(i_), s, int(b), int(e), int(c)))
                elif tag == "turn":
                    r, k, s, t = a
                    out[tag].append((int(r), int(k), s, int(t)))
                elif tag == "submission":
                    r, b, e, c, mode = a
                    out[tag].append((int(r), int(b), int(e), int(c), mode))
                elif tag in ("reset", "stop_submission"):
                    r, b, e, c = a
                    out["reset"].append((int(r), int(b), int(e), int(c)))
                elif tag == "view":
                    tick, r = a
                    out[tag].append((int(tick), int(r)))
                elif tag == "sample":
                    t, r, j, x, y = a
                    if not all(math.isfinite(float(z)) for z in (x, y)):
                        raise ValueError("nonfinite optional sample")
                    out[tag].append((int(t), int(r), int(j), float(x), float(y)))
                else:
                    out["extra"][tag] = out["extra"].get(tag, 0) + 1
            except (TypeError, ValueError, IndexError) as e:
                raise ValueError(f"{path}:{i}: invalid {tag}: {row}") from e
    return out


def _validate_trace(t):
    m = t["meta"]
    errors = []

    def ok(expr, msg):
        if not expr:
            errors.append(msg)

    ok("error" not in t.get("extra", {}), "application reported an error")
    ok(m.get("protocol") == "rune-animation-1", "unknown protocol")
    if m.get("mode") == "fmx_skia":
        ok(m.get("skia_pascal_api") == "7.3.0" and m.get("skia_gl_swap_interval_requested") == "0", "missing or wrong Skia API/swap policy")
    ok(
        m.get("mode") in NAMES and m.get("requested") in ("cpu", "gpu", "auto"),
        "bad mode/backend request",
    )
    try:
        f = int(m["qpc_frequency"])
        grid, total = shape(m)
        c = checked_count(m["count"], grid)
        ok(f > 0, "invalid frequency")
        ok(
            "grid" not in m or len(t["build"]) == 1,
            "new workload needs exactly one initial construction interval",
        )
        ok(
            all(bb >= 0 and ee >= bb and nn == total for bb, ee, nn in t["build"]),
            "invalid construction count/timestamp",
        )
    except (ValueError, KeyError):
        return errors + ["invalid frequency/grid/total/count metadata"]
    ok(
        all(x[0] >= 0 and x[1] in CLASSES for x in t["backend"]),
        "invalid backend event",
    )
    for tag in ("frame", "attempt", "backend", "geometry", "event"):
        times = [r[0] for r in t[tag]]
        ok(times == sorted(times), tag + " timestamps regress")
    ids = [r[2] for r in t["frame"]]
    ok(ids == sorted(set(ids)), "duplicate/regressing completed frame serial")
    ok(
        all(
            r[1] == NAMES.get(m.get("mode")) and r[0] >= 0 and r[2] >= 0 and r[3] >= 0
            for r in t["frame"]
        ),
        "bad completion stage/id",
    )
    ok(
        all(
            r[1] in ("skipped", "unchanged") and r[2] >= 0 and r[3] >= 0
            for r in t["attempt"]
        ),
        "bad frame attempt",
    )
    attempt_ids = [r[2] for r in t["attempt"]]
    ok(
        len(attempt_ids) == len(set(attempt_ids)) and not set(ids) & set(attempt_ids),
        "conflicting completed/attempt serial",
    )
    intervals = {}
    started = None
    for tick, way, r in t["event"]:
        if way == "start" and started is None and r > 0 and r not in intervals:
            started = r
            intervals[r] = [tick, None]
        elif way == "stop" and started == r and tick > intervals[r][0]:
            intervals[r][1] = tick
            started = None
        else:
            errors.append("invalid start/stop run ordering")
    ok(started is None and intervals, "missing run start/stop")
    origins = t["control_origin"]
    if origins or "grid" in m:
        ok(
            [(q[0], q[1], q[2]) for q in origins] == t["event"]
            and all(q[3] in ("button", "auto", "close") for q in origins),
            "missing, extraneous or mismatched control_origin/event tick",
        )
    if "grid" in m and t["build"] and t["event"]:
        ok(
            t["build"][0][1] <= t["event"][0][0],
            "initial construction ends after first event",
        )
    for tick, _, _, r in t["frame"] + t["attempt"]:
        if r:
            end = intervals.get(r, [None, None])
            ok(
                None not in end and end[0] <= tick <= end[1],
                f"frame outside active run {r}",
            )
    for r, (a, b) in intervals.items():
        legs = [x for x in t["leg"] if x[0] == r]
        subs = [x for x in t["submission"] if x[0] == r]
        turns = [x for x in t["turn"] if x[0] == r]
        ok(bool(legs) != bool(subs), f"expected one actual submission strategy run {r}")
        if b is None:
            continue
        if legs:
            ok(
                [x[1] for x in legs] == list(range(len(legs))),
                "missing or out-of-order leg",
            )
            ok(
                all(
                    x[2] == ("reverse" if x[1] % 2 else "forward")
                    and a <= x[3] <= x[4] <= b
                    and x[5] == c
                    for x in legs
                ),
                "invalid leg direction/count/timestamp",
            )
            ok(
                all(legs[k][4] <= legs[k + 1][3] for k in range(len(legs) - 1)),
                "overlapping submissions",
            )
        if subs:
            ok(
                len(subs) == 1
                and subs[0][4] == "loop"
                and subs[0][3] == c
                and a <= subs[0][1] <= subs[0][2] <= b,
                "invalid persistent loop submission",
            )
        if turns:
            first = turns[0][1]
            ok(
                first in (0, 1)
                and [z[1] for z in turns] == list(range(first, first + len(turns))),
                "invalid turn ordinals",
            )
            ok(
                all(
                    z[2] == ("reverse" if z[1] % 2 else "forward") and a <= z[3] <= b
                    for z in turns
                )
                and all(x[3] < y[3] for x, y in itertools.pairwise(turns)),
                "invalid real turn",
            )
    for rr, rb, re, rc in t["reset"]:
        ok(
            rr in intervals
            and rc == c
            and rb <= re
            and intervals.get(rr, [0, None])[1] is not None
            and rb >= intervals[rr][1],
            "invalid reset range/count",
        )
    for tag in ("leg", "submission", "turn"):
        ok(all(z[0] in intervals for z in t[tag]), "orphan " + tag)
    # No inferred timestamps for missing turns/stages.
    return list(dict.fromkeys(errors))


def proven_controls(t, d):
    close = d.get("close_post_tick")
    if type(close) is not int or close <= 0:
        return False
    clicks = d.get("clicks", [])
    origins = t["control_origin"]
    if not clicks or len(origins) != len(clicks) or len(t["event"]) != len(clicks):
        return False
    for control, event, origin in zip(clicks, t["event"], origins):
        if (
            tuple(origin[:3]) != tuple(event)
            or origin[3] != "button"
            or event[1:] != (control["way"], control["run_id"])
            or not control["before_down"] <= event[0] < close
        ):
            return False
        # Independently observed caption after the request, never just N=0 FPS.
        if (
            control["way"] == "stop"
            and not event[0] <= control.get("observed_idle_tick", -1) < close
        ):
            return False
    return True


def real_anchors(t, run):
    legs = [(k, b, e) for r, k, s, b, e, c in t["leg"] if r == run]
    if legs:
        return legs
    subs = [(0, b, e) for r, b, e, c, kind in t["submission"] if run == r]
    turns = [(k, tick, tick) for r, k, way, tick in t["turn"] if run == r]
    if turns and turns[0][0] == 0:
        return turns
    return subs[:1] + turns


def _resources(samples, a, b, f):
    rows = sorted((r for r in samples if a <= r["tick"] <= b), key=lambda r: r["tick"])
    result = {
        "samples": len(rows),
        "available": False,
        "mean_cpu_cores": None,
        "process_cycles": None,
    }
    if len(rows) < 2:
        return result
    u, v = rows[0], rows[-1]
    delta = v["tick"] - u["tick"]
    if delta <= 0:
        return result
    coverage = delta / (b - a)
    cpu = v["cpu_100ns"] - u["cpu_100ns"]
    cyc = v.get("process_cycles", 0) - u.get("process_cycles", 0)
    if cpu < 0 or cyc < 0:
        return result
    os_percent = None
    if "os_cpu" in u and "os_cpu" in v:
        idle, k, user = (right - left for left, right in zip(u["os_cpu"], v["os_cpu"]))
        if k + user > 0:
            os_percent = 100 * (1 - idle / (k + user))
    max_gap = (
        max((y["tick"] - x["tick"] for x, y in itertools.pairwise(rows)), default=delta)
        / f
    )
    result.update(
        available=(coverage >= 0.85 and max_gap <= 0.55),
        longest_sample_gap_s=max_gap,
        coverage=coverage,
        observed_start=u["tick"],
        observed_end=v["tick"],
        raw_cpu_100ns=cpu,
        mean_cpu_cores=(cpu * f / (1e7 * delta) if cpu else None),
        process_cycles=cyc or None,
        working_set_bytes=percentile([z["working_set"] for z in rows]),
        private_bytes=percentile([z["private"] for z in rows]),
        host_cpu_percent=os_percent,
        note="Zero-resolution GetProcessTimes delta gives null, not zero CPU. Cycles never converted to time.",
    )
    return result


def _events(rows, a, b):
    prior = [row for row in rows if row[0] <= a]
    return (prior[-1:] if prior else []) + [row for row in rows if a < row[0] < b]


def inspect_trial(t, d):
    problems = _validate_trace(t)
    m = t["meta"]
    r = int(d["run_id"])
    a, b = map(int, d["measurement"])
    f = int(d["qpc_frequency"])
    mode = d["mode"]
    grid, total = shape(d)
    count = checked_count(d["count"], grid)
    try:
        if shape(m) != (grid, total):
            problems.append("driver/trace mismatch: grid/total")
    except ValueError:
        problems.append("invalid trace grid/total")
    if b <= a or f <= 0:
        raise ValueError("invalid driver interval or clock")
    for k, v in (
        ("mode", mode),
        ("count", str(count)),
        ("requested", d["requested"]),
        ("qpc_frequency", str(f)),
    ):
        if m.get(k) != v:
            problems.append("driver/trace mismatch: " + k)
    interval = [v for v in t["event"] if v[2] == r]
    if len(interval) != 2 or not (interval[0][0] <= a < b <= interval[1][0]):
        problems.append("metrics not bounded by same real Start/Stop run")
    if len(d.get("clicks", [])) and not d.get("auto_start"):
        expected = [(k["way"], k["run_id"]) for k in d["clicks"]]
        actual = [(k, rid) for _, k, rid in t["event"]]
        if expected != actual:
            problems.append(
                "started/stopped runs do not match actual posted GUI actions"
            )
    dims = _events(t["geometry"], a, b)
    size = tuple(d["client"]) + (d["dpi"],)
    geo_ok = bool(
        dims
        and dims[0][0] <= a
        and len(dims) == 1
        and dims[0][1:] == size
        and size[:2] == tuple(round(v * size[2] / 96) for v in (960, 600))
    )
    if not geo_ok:
        problems.append("unknown/changed physical client or DPI")
    be = _events(t["backend"], a, b)
    stable = bool(len(be) == 1 and be[0][0] <= a and be[0][1] != "Unknown")
    desc = be[0][1:] if stable else ("Unknown", "", "")
    identity_known = desc[0] != "HardwareGpu" or desc[2].strip().lower() not in (
        "",
        "unknown",
        "unavailable",
        "pending",
        "default",
    )
    wanted = d["requested"]
    req_ok = (
        stable
        and identity_known
        and (
            wanted == "auto"
            or (wanted == "cpu" and desc[0] == "SoftwareCpu")
            or (wanted == "gpu" and desc[0] == "HardwareGpu")
        )
    )
    frames = [row for row in t["frame"] if a <= row[0] < b]
    if any(row[3] != r for row in frames):
        problems.append("idle/wrong run marker during active window")
    draws = [v[0] for v in frames if v[3] == r]
    if len(draws) < 2:
        problems.append("no usable completed drawing sequence")
    attempts = Counter(v[1] for v in t["attempt"] if a <= v[0] < b and v[3] == r)
    anchors = real_anchors(t, r)
    stable_intervals = []
    stable_frames = 0
    stable_ticks = 0
    legs_observed = []
    stable_views = 0
    padding = round(0.10 * f)
    for (k, bb, ee), nxt in itertools.pairwise(anchors):
        left = max(a, ee + padding)
        right = min(b, nxt[1] - padding)
        if right <= left:
            continue
        times = [v for v in draws if left <= v < right]
        stable_intervals.extend(
            1000 * (y - x) / f for x, y in itertools.pairwise(times)
        )
        stable_frames += len(times)
        stable_ticks += right - left
        stable_views += sum(
            left <= tick < right and run == r for tick, run in t["view"]
        )
        legs_observed.append(
            {
                "id": k,
                "begin": bb,
                "end": nxt[1],
                "chosen": [left, right],
                "drawn": len(times),
                "observed_frame_span_ticks": times[-1] - times[0]
                if len(times) >= 2
                else 0,
            }
        )
    gap = [1000 * (y - x) / f for x, y in itertools.pairwise(draws)]
    boundary = [
        1000 * (q[1] - p[1]) / f
        for p, q in itertools.pairwise(anchors)
        if max(a, p[1]) < min(b, q[1])
    ]
    submits = [
        (bb, ee)
        for run, k, way, bb, ee, n in t["leg"]
        if run == r and a <= bb and ee <= b
    ]
    persistent = [(bb, ee) for run, bb, ee, n, kind in t["submission"] if run == r]
    vis = sorted(d.get("foreground", []), key=lambda x: x["tick"])
    nearby = [v for v in vis if a - 0.5 * f <= v["tick"] <= b + 0.5 * f]
    fg_ok = bool(
        nearby
        and nearby[0]["tick"] <= a + 0.5 * f
        and nearby[-1]["tick"] >= b - 0.5 * f
        and all(y["tick"] - x["tick"] <= 0.6 * f for x, y in itertools.pairwise(nearby))
        and all(
            v.get("owned")
            and v.get("samples_owned") == v.get("sample_count") == 9
            and not v.get("minimized")
            for v in nearby
        )
    )
    res = _resources(d.get("memory", []), a, b, f)
    external = external_cpu(
        d.get("memory", []), a, b, f, d.get("host", {}).get("logical_cpus")
    )
    idle = {}
    for name, pair in d.get("idle", {}).items():
        ia, ib = pair
        if ib > ia:
            vals = [run for tick, _, _, run in t["frame"] if ia <= tick < ib]
            idle[name] = {
                "completed": len(vals),
                "true_active_frames": sum(run != 0 for run in vals),
                "quiet": not vals,
                "interval": [ia, ib],
                "elapsed_s": (ib - ia) / f,
                "resources": _resources(d.get("memory", []), ia, ib, f),
            }
    controls = []
    for req in d.get("clicks", []):
        matches = [
            tick
            for tick, way, n in t["event"]
            if way == req["way"] and n == req["run_id"]
        ]
        if len(matches) != 1:
            continue
        tick = matches[0]
        if tick < req["before_down"]:
            problems.append("event predates corresponding control press")
            continue
        obj = {
            "action": req["way"],
            "run_id": req["run_id"],
            "button_down_to_event_ms": 1000 * (tick - req["before_down"]) / f,
            "button_release_to_event_ms": 1000 * (tick - req["before_up"]) / f
            if tick >= req["before_up"]
            else None,
        }
        if req["way"] == "start":
            real = [
                row[0]
                for row in t["frame"]
                if row[3] == req["run_id"] and row[0] >= tick
            ]
            nonempty = real_anchors(t, req["run_id"])
            obj["event_to_first_completed_stage_ms"] = (
                1000 * (real[0] - tick) / f if real else None
            )
            obj["event_to_first_real_submit_ms"] = (
                1000 * (nonempty[0][1] - tick) / f if nonempty else None
            )
        controls.append(obj)
    controls_proven = proven_controls(t, d)
    if ("grid" in m or t["control_origin"]) and not controls_proven:
        problems.append(
            "missing causal button Start/Stop, idle acknowledgement, or Stop occurred at/after close"
        )
    if not d.get("modules_valid") or not skia_runtime_valid(d) or d.get("exit_code") != 0:
        problems.append("wrong module identity or failed child process")
    if d.get("purpose") == "timing" and d.get("captures"):
        problems.append("capture contaminated timing")
    gpu_vals = [
        p.get("gpu_util_pct")
        for g in d.get("gpu_samples", [])
        for p in g.get("adapters", [])
        if p.get("gpu_util_pct") is not None
        and (
            desc[0] != "HardwareGpu"
            or p.get("name", "").casefold() in desc[2].casefold()
            or desc[2].casefold() in p.get("name", "").casefold()
        )
    ]
    baseline_known = desc[0] != "HardwareGpu" or len(gpu_vals) >= 2
    gpu_quiet = desc[0] != "HardwareGpu" or (baseline_known and max(gpu_vals) <= 20)
    osvals = [v for v in d.get("host_cpu_samples", []) if v is not None]
    host_quiet = len(osvals) >= 2 and max(osvals) <= 30
    # A clock/scheduler or one solitary first leg must not authenticate a bidirectional workload.
    strong = [
        q
        for q in legs_observed
        if q["drawn"] >= 2 and q["chosen"][1] - q["chosen"][0] >= 0.12 * f
    ]
    steady_coverage = sum(q["observed_frame_span_ticks"] for q in strong) / (b - a)
    sides = {q["id"] % 2 for q in strong}
    period_ok = bool(boundary and all(800 <= ms <= 1250 for ms in boundary))

    def recent_anchor(tick):
        before = [v[1] for v in anchors if v[1] <= tick]
        return bool(before and tick - before[-1] <= 1.25 * f)

    # Keep raw rate/long stalls as measured. With >500 ms of unseen motion at
    # either endpoint do not certify uninterrupted, one-second bidirectional animation.
    frame_edges_covered = bool(
        draws and draws[0] - a <= 0.5 * f and b - draws[-1] <= 0.5 * f
    )
    endpoint_covered = recent_anchor(a) and recent_anchor(b) and frame_edges_covered
    steady_ok = (
        len(sides) == 2
        and steady_coverage >= 0.48
        and period_ok
        and endpoint_covered
        and len(stable_intervals) >= 4
    )
    if t["frame"] and not steady_ok:
        problems.append(
            "insufficient real bidirectional legs, steady frame coverage, or 1 s leg periods"
        )
    if len(d.get("gpu_samples", [])) and desc[0] == "HardwareGpu":
        matches = [
            [
                p
                for p in g.get("adapters", [])
                if p.get("name", "").casefold() in desc[2].casefold()
                or desc[2].casefold() in p.get("name", "").casefold()
            ]
            for g in d["gpu_samples"]
        ]
        identity_known = identity_known and all(len(z) == 1 for z in matches)
        req_ok = req_ok and identity_known
    starts = [tick for tick, way, rr in t["event"] if way == "start"]
    stops = [tick for tick, way, rr in t["event"] if way == "stop"]
    idle_ok = bool(
        starts
        and stops
        and all(
            name in idle
            and idle[name]["elapsed_s"] >= 0.5
            and not idle[name]["true_active_frames"]
            and idle[name]["resources"]["available"]
            for name in ("before", "after")
        )
        and idle["before"]["interval"][1] <= min(starts)
        and idle["after"]["interval"][0] >= max(stops)
    )
    quiet = idle_ok and all(idle[name]["quiet"] for name in ("before", "after"))
    vv = _events(t["visibility"], a, b)
    # This producer may only emit visibility on transitions; any transition INSIDE a timed phase disqualifies it.
    app_visibility_ok = not any(flag == 0 for _, flag in vv) and not any(
        a < tick < b for tick, _ in vv
    )
    gate = (
        app_visibility_ok
        and not problems
        and idle_ok
        and quiet
        and req_ok
        and d.get("desktop") == "visible"
        and fg_ok
        and res["available"]
        and gpu_quiet
        and external["quiet"]
        and controls_proven
        and host_quiet
        and d.get("purpose") == "timing"
    )
    return {
        "mode": mode,
        "requested": wanted,
        "grid": grid,
        "total": total,
        "count": count,
        "protocol": m.get("protocol"),
        "stage": NAMES.get(mode),
        "stage_ok": not problems,
        "app_visibility_stable": app_visibility_ok,
        "problems": list(dict.fromkeys(problems)),
        "performance_environment_ok": gate,
        "backend_stable": stable,
        "actual_backend": desc,
        "backend_events": be,
        "backend_matches_request": req_ok,
        "foreground_samples_all_unobscured": fg_ok,
        "gpu_baseline_percent": gpu_vals,
        "background_gpu_ok": gpu_quiet,
        "gpu_interference_during_active": None,
        "gpu_sampling_scope": "before/after baseline only; no independent attribution to other GPU processes inside the run",
        "external_cpu_active": external,
        "host_cpu_percent_before_after": osvals,
        "host_baseline_ok": host_quiet,
        "completed_stage_frames": len(draws),
        "completed_stage_fps": len(draws) * f / (b - a),
        "intervals_ms": percentile(gap),
        "tail_gaps_ms": {
            "to_first": (1000 * (draws[0] - a) / f if draws else None),
            "from_last": (1000 * (b - draws[-1]) / f if draws else None),
        },
        "steady_fps": (stable_frames * f / stable_ticks if stable_ticks else None),
        "steady_intervals_ms": percentile(stable_intervals),
        "steady_workload_ok": steady_ok,
        "active_window_covered_to_end": endpoint_covered,
        "frame_edges_covered": frame_edges_covered,
        "steady_both_directions": (len(sides) == 2),
        "steady_observed_fraction": steady_coverage,
        "idle_windows_present": idle_ok,
        "quiet_when_stopped": quiet,
        "stable_windows": legs_observed,
        "actual_leg_period_ms": percentile(boundary),
        "full_tree_view_runs_stable": (stable_views if t["view"] else None),
        "control_path": controls,
        "button_lifecycle_proven": controls_proven,
        "initial_construction_ms": (
            1000 * (t["build"][0][1] - t["build"][0][0]) / f
            if len(t["build"]) == 1
            else None
        ),
        "construction_endpoint": "instrumented per-app construction (not a presentation or framework-neutral paint)",
        "actual_submit_ms": percentile([1000 * (y - x) / f for x, y in submits]),
        "actual_reset_submission_ms": percentile(
            [1000 * (ee - bb) / f for rr, bb, ee, _ in t["reset"] if rr == r]
        ),
        "one_time_loop_submission_ms": percentile(
            [1000 * (y - x) / f for x, y in persistent]
        ),
        "over_budget_intervals": sum(dt > d.get("budget_ms", 16.667) for dt in gap),
        "observed_attempts": (
            dict(attempts)
            if t["attempt"] or m.get("attempts_supported") == "true"
            else None
        ),
        "resource": res,
        "idle": idle,
        "physical_display_fps": None,
        "physical_display_drops": None,
        "coalesced_app_updates": None,
        "note": "Window-normalized completed-stage rate incl invisible stalls; intervals only within phase. Paint/encode are not scanout. No-vsync evidence means no display-drop or coalescence count.",
    }


def trial_trace(directory):
    folder = Path(directory)
    d = json.loads((folder / "driver.json").read_text(encoding="utf-8-sig"))
    t = read_trace(folder / "app.csv")
    if not t["frame"] and (folder / "app.csv.render.csv").exists():
        s = read_trace(folder / "app.csv.render.csv")
        if s["meta"].get("qpc_frequency") != t["meta"].get("qpc_frequency"):
            raise ValueError("sidecar QPC domain mismatch")
        for key in ("frame", "attempt", "backend", "geometry"):
            if t[key] and s[key] and t[key] != s[key]:
                raise ValueError("conflicting render sidecar: " + key)
            if not t[key]:
                t[key] = s[key]
    return t, d
