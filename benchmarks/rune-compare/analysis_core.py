"""Independent, offline validator of Rune Compare CSV and driver JSON. No Windows requirement."""

import csv
import itertools
import json
import math
import re
from collections import Counter, defaultdict
from pathlib import Path

KINDS = (("single", 1), ("dirty1", 4), ("dirty10", 40), ("dirty100", 400))


def pack_screen(x, y):
    if not (-32768 <= x < 32768 and -32768 <= y < 32768):
        raise ValueError("wheel coordinates outside signed LPARAM range")
    return (x & 65535) | ((y & 65535) << 16)


def quantiles(xs):
    """Empirical nearest rank. A p99 estimated from <100 observations is flagged."""
    v = sorted(xs)
    if not v:
        return {"n": 0, "p50": None, "p95": None, "p99": None, "small_n_for_p99": True}
    return {
        "n": len(v),
        **{f"p{q}": v[math.ceil(q * len(v) / 100) - 1] for q in (50, 95, 99)},
        "min": v[0],
        "max": v[-1],
        "small_n_for_p99": len(v) < 100,
    }


def _require(ok):
    if not ok:
        raise ValueError("CSV contract violation")


def read_trace(path):
    out = defaultdict(list)
    with Path(path).open(encoding="utf-8-sig", newline="") as f:
        for i, row in enumerate(csv.reader(f, strict=True), 1):
            if not row or not row[0].strip():
                continue
            row = [x.strip() for x in row]
            tag, a = row[0], row[1:]
            try:
                if tag == "meta":
                    _require(len(a) >= 2)
                    val = (a[0], ",".join(a[1:]))
                elif tag == "build":
                    val = tuple(map(int, a[:3]))
                    _require(len(val) == 3)
                elif tag in ("build_stage", "model"):
                    if tag == "build_stage":
                        val = (a[0], int(a[1]), int(a[2]))
                    else:
                        val = (int(a[0]), int(a[1]), int(a[2]))
                elif tag == "attempt":
                    val = (int(a[0]), a[1], int(a[2]))
                elif tag == "skipped":
                    val = tuple(map(int, a))
                    _require(len(val) == 2)
                elif tag == "op":
                    s, k, n, b, e, c = a[:6]
                    val = (int(s), k, int(n), int(b), int(e), int(c))
                elif tag == "frame":
                    s, k, t = a[:3]
                    dim = tuple(map(int, a[3:6])) if len(a) >= 6 else ()
                    offset = float(a[6]) if len(a) >= 7 and a[6] else None
                    if offset is not None and not math.isfinite(offset):
                        raise ValueError("nonfinite scroll")
                    val = (int(s), k, int(t), dim, offset)
                    if len(a) > 7:
                        out["frame_host"].append((int(s), int(a[7]), int(t)))
                elif tag == "backend":
                    val = (int(a[0]), ",".join(a[1:]))
                elif tag == "scroll":
                    val = (int(a[0]), float(a[1]))
                    _require(math.isfinite(val[1]))
                elif tag == "geometry":
                    val = tuple(map(int, a[:4]))
                    _require(len(val) == 4)
                elif tag == "redraw":
                    val = tuple(map(int, a))
                    _require(len(val) >= 3)
                else:
                    out["unknown"].append((tag, *a))
                    continue
                out[tag].append(val)
            except (ValueError, TypeError, IndexError, AssertionError) as err:
                raise ValueError(f"{path}:{i} invalid {tag}: {row}") from err
    return out


def backend_class(desc):
    d = desc.lower()
    if (
        "software direct2d" in d
        or "softwaregpu" in d
        or "warp" in d
        or "llvmpipe" in d
        or "swiftshader" in d
    ):
        return "software-gpu"
    if "unknown" in d or "unavailable" in d:
        return "unknown"
    if any(
        x in d
        for x in (
            "softwarecpu",
            "software cpu",
            "gdi+",
            "gdiplus",
            "cpu software",
            "software d2d",
            "d2d software",
            "d2d:software",
        )
    ):
        return "cpu"
    if any(
        x in d
        for x in (
            "hardwaregpu",
            "gpu hardware",
            "d2d hardware",
            "hardware d2d",
            "direct3dhardware=true",
            "hardware=true",
            "d2d:hardware",
        )
    ):
        return "hardware-gpu"
    return "unknown"


def adapter_identity(desc):
    """Conservative exact adapter model from WGPU/DXGI strings. No guess from requested mode."""
    m = re.search(
        r"\b((?:nvidia|amd|intel(?:\(r\))?|qualcomm|apple)\b.*)$", desc, re.IGNORECASE
    )
    return " ".join(m.group(1).lower().split()) if m else None


def _meta(rows, errors, name):
    out = {}
    for k, v in rows:
        if k in out:
            errors.append(f"{name}: duplicate meta {k}")
        out[k] = v
    return out


def _rate_delta(a, b, frequency):
    wall = (b["tick"] - a["tick"]) / frequency
    cpu = (b["cpu_100ns"] - a["cpu_100ns"]) / 1e7
    if wall <= 0 or cpu < 0:
        raise ValueError("invalid resource interval")
    den = None
    sys_pct = None
    other_pct = None
    if "os_cpu" in a and "os_cpu" in b:
        idle, ker, user = [j - i for i, j in zip(a["os_cpu"], b["os_cpu"])]
        den = ker + user
        if den > 0:
            sys_pct = 100 * (1 - idle / den)
            other_pct = max(0, sys_pct - 100 * cpu * 1e7 / den)
    return {
        "os_total_busy_pct": sys_pct,
        "os_estimated_nonfixture_busy_pct": other_pct,
        "elapsed_s": wall,
        "process_cpu_s": cpu if cpu > 0 else None,
        "process_cpu_recorded_delta_100ns": b["cpu_100ns"] - a["cpu_100ns"],
        "cpu_time_counter_resolution_limited": cpu == 0,
        "process_cycle_delta": b["process_cycles"] - a["process_cycles"]
        if "process_cycles" in a and "process_cycles" in b
        else None,
        "mean_cores": cpu / wall if cpu > 0 else None,
        "private_start_bytes": a["private"],
        "private_end_bytes": b["private"],
        "working_set_start_bytes": a["working_set"],
        "working_set_end_bytes": b["working_set"],
        "lifetime_peak_working_set_bytes": b["peak_working_set"],
    }


def analyze(main, side, d):
    errors = []
    notices = []
    mode = d["mode"]
    freq = d["qpc_frequency"]
    if not isinstance(freq, int) or freq <= 0:
        raise ValueError("driver QPC frequency is invalid")
    observed = side if mode == "bridge" else main
    m = _meta(main["meta"], errors, "application")
    profile = d.get("profile", "labels")
    if profile not in ("labels", "tiles"):
        errors.append("invalid scene profile")
    if m.get("profile") != profile:
        errors.append("application scene profile missing/mismatched")
    if m.get("diagnostic_damage") == "1":
        errors.append("diagnostic damage trace is not a timing trial")
    if m.get("mode") != mode:
        errors.append("application trace mode mismatch")
    if any(w in m for w in ("trace_final_capacity", "trace_initial_capacity")):
        try:
            if int(m["trace_final_capacity"]) > int(m["trace_initial_capacity"]):
                notices.append(
                    "native trace buffer grew; observer overhead may affect measured work"
                )
        except (KeyError, ValueError):
            errors.append("invalid native trace capacity")
    if str(freq) != m.get("qpc_frequency"):
        errors.append("application/driver clocks differ")
    if mode == "bridge":
        if not side:
            errors.append("missing bridge renderer sidecar")
            observed = defaultdict(list)
        else:
            r = _meta(side["meta"], errors, "renderer")
            if r.get("diagnostic_damage") == "1":
                errors.append("diagnostic bridge damage trace is not a timing trial")
            if r.get("mode") != "bridge-render" or r.get("qpc_frequency") != str(freq):
                errors.append("bridge-render mode or QPC domain mismatch")
    if len(main["build"]) != 1:
        errors.append("expected exactly one build interval")
    build_ms = None
    for b, e, n in main["build"]:
        if n != 800 or not 0 < b <= e:
            errors.append("invalid build size/time")
        else:
            build_ms = (e - b) * 1000 / freq
    sent = d["steps"]
    expected_seqs = list(range(1, len(sent) + 1))
    if [q["seq"] for q in sent] != expected_seqs:
        errors.append("non-contiguous driver sequence")
    ops = main["op"]
    opids = [x[0] for x in ops]
    if opids != expected_seqs:
        errors.append(
            "missing, duplicate, reordered or extra application operations; no inferred attribution"
        )
    opmap = {x[0]: x for x in ops}
    requests = {q["seq"]: q for q in sent}
    before = -1
    for seq, k, n, b, e, c in ops:
        if seq not in requests:
            continue
        if not (b >= requests[seq]["before_down"] and e >= b and e >= before):
            errors.append(f"op {seq} outside causal QPC/order")
        if (k, n) != KINDS[(seq - 1) % 4]:
            errors.append(f"op {seq} wrong kind/count")
        expected_abi = (
            (n + 1 if profile == "labels" else (n + 255) // 256 + 1)
            if mode == "bridge"
            else 0
        )
        if c != expected_abi:
            errors.append(f"op {seq} unexpected ABI call count {c}")
        before = e
    frames = observed["frame"]
    stage = "painted" if mode == "fmx" else "encoded"
    fm = defaultdict(list)
    last_id = -1
    prev_frame_tick = -1
    for s, k, t, dim, y in frames:
        if k != stage:
            errors.append(f"unexpected frame stage: {k}")
            continue
        if s < last_id or t < prev_frame_tick:
            errors.append("frame marker/time regressed")
        if s > len(sent) or s < 0:
            errors.append(f"unknown frame marker {s}")
        if dim and (len(dim) != 3 or min(dim) <= 0):
            errors.append("invalid frame geometry")
        last_id, prev_frame_tick = s, t
        fm[s].append((t, dim, y))
    back = sorted(observed["backend"])
    if not back:
        errors.append("actual renderer/backend absent")
    if "measured" in d["resources"]:
        b, e = (v["tick"] for v in d["resources"]["measured"])
        if any(b <= t <= e for t, v in back):
            notices.append(
                "actual renderer/device changed or was reset in measured interval"
            )
    for row in main["unknown"] + observed["unknown"]:
        if row[0] in ("error", "invalid", "overflow"):
            errors.append("application/renderer signaled " + str(row))
    ids = observed["frame_host"]
    if ids:
        hids = [h for s, h, t in ids]
        if len(set(hids)) != len(hids) or sorted(hids) != hids:
            errors.append("duplicate/out-of-order Rune host frame identifiers")
        if mode == "bridge":
            rd = {row[3]: row for row in observed["redraw"] if len(row) > 3}
            for s, h, t in ids:
                if h not in rd:
                    errors.append("drawn bridge frame missing redraw observer bracket")
                    break
                ss, begin, end, *_ = rd[h]
                if ss != s or not begin <= t <= end:
                    errors.append(
                        "bridge frame marker/time outside matching redraw bracket"
                    )
                    break
    if not fm.get(0):
        errors.append("no initial frame marker")
    if m.get("overflow", "0") != "0" or any(
        x[0] == "overflow" for x in main["unknown"] + observed["unknown"]
    ):
        errors.append("trace overflow")
    coverage = Counter()
    samples = defaultdict(lambda: defaultdict(list))
    backend_seen = set()
    dims_seen = set()
    raw = []
    ms = 1000 / freq
    geometry = d["geometry"]
    expect_dim = tuple(geometry["initial_px"]) + (geometry["dpi"],)
    if expect_dim[:2] != tuple(round(a * expect_dim[2] / 96) for a in (960, 600)):
        errors.append("default physical client/DPI differs from 960x600 DIP contract")
    phase_cutoff = (
        d.get("resources", {}).get("measured", [{}, {}])[1].get("tick", float("inf"))
    )
    highest_measured_marker = max(
        (z[0] for z in frames if z[2] <= phase_cutoff), default=-1
    )
    for q in sent:
        s = q["seq"]
        row = opmap.get(s)
        marked = fm.get(s, ())
        any_before_cutoff = (
            highest_measured_marker if q["phase"] == "measured" else last_id
        )
        later = bool(marked)
        if q["phase"] == "measured":
            marked = [f for f in marked if f[0] <= phase_cutoff]
            if not marked and later:
                coverage["matched_only_after_phase"] += 1
        if row and marked and marked[0][0] < row[4]:
            errors.append(
                f"frame {s} predates operation return; its measured completion order is ambiguous"
            )
        if row and marked and marked[0][0] < row[3]:
            errors.append(f"renderer semantic marker predates op {s}")
        if q["phase"] != "measured":
            continue
        coverage["sent"] += 1
        if not row:
            coverage["unhandled"] += 1
            continue
        _, kind, n, begin, end, abi = row
        coverage["applied"] += 1
        batch = samples[kind]
        batch["mutation_ms"].append((end - begin) * ms)
        batch["input_to_apply_ms"].append((end - q["before_down"]) * ms)
        batch["driver_late_ms"].append((q["before_down"] - q["target"]) * ms)
        if q["before_down"] - q["target"] > freq * d["period_ms"] / 1000:
            coverage["injector_late_periods"] += 1
        rec = {"seq": s, "kind": kind, "abi_calls": abi, "begin": begin, "end": end}
        if marked:
            t, dim, y = marked[0]
            status = "marked"
            coverage[status] += 1
            if not dim or dim != expect_dim or y is None or abs(y) > 0.1:
                errors.append(
                    f"measured frame {s} has wrong/unverified viewport {dim},{y}"
                )
            if dim:
                dims_seen.add(dim)
            elapsed = (t - q["before_down"]) * ms
            rec.update(frame_tick=t, stage=stage, input_to_renderer_stage_ms=elapsed)
            batch["input_to_" + stage + "_ms"].append(elapsed)
            batch["state_begin_to_" + stage + "_ms"].append((t - begin) * ms)
            if begin >= q["before_up"]:
                after_up = (t - q["before_up"]) * ms
                batch["release_to_" + stage + "_ms"].append(after_up)
                if after_up > d["budget_ms"]:
                    coverage["over_budget_after_release"] += 1
            if (t - begin) * ms > d["budget_ms"]:
                coverage["over_budget_state_to_stage"] += 1
            actual = next((v for at, v in reversed(back) if at <= t), None)
            if actual:
                backend_seen.add(actual)
            else:
                errors.append(f"frame {s} has no prior backend witness")
        else:
            status = (
                "coalesced_applied_marker"
                if any_before_cutoff > s
                else "trailing_unobserved_marker"
            )
            coverage[status] += 1
        rec["status"] = status
        raw.append(rec)
    if coverage["injector_late_periods"]:
        notices.append(
            "driver missed one or more requested issue intervals; fixed-rate comparison invalid"
        )
    if (
        len(ops) == len(sent)
        and coverage["applied"]
        and coverage["marked"] / coverage["applied"] < 0.95
    ):
        notices.append(
            "less than 95% of applied measured marks reached observed stage; percentiles omit missing marks"
        )
    if opids != expected_seqs:
        # Without a remote input token, a missing click can shift EVERY subsequent ordinal association.
        # Withhold all click-to-frame attribution, not just the seemingly last missing sequence.
        samples.clear()
        raw.clear()
        coverage = Counter(
            sent=sum(q["phase"] == "measured" for q in sent),
            total_sent_all_phases=len(sent),
            total_observed_ops_all_phases=len(ops),
            unassigned_input_deficit_all_phases=max(0, len(sent) - len(ops)),
        )
        notices.append(
            "withheld per-request timings: ordinal sequence coverage ambiguous after an input/operation mismatch"
        )
    if not coverage["marked"]:
        errors.append("no matched measured frames")
    measured_req = [q for q in sent if q["phase"] == "measured"]
    if "measured" in d["resources"]:
        span = tuple(r["tick"] for r in d["resources"]["measured"])
    elif measured_req:
        span = (
            min(q["before_down"] for q in measured_req),
            max(
                [q["before_up"] for q in measured_req]
                + [
                    v[0][0]
                    for k, v in fm.items()
                    if k in {q["seq"] for q in measured_req}
                ]
            ),
        )
    else:
        span = None
    if span:
        prior = next((v for t, v in reversed(back) if t <= span[0]), None)
        if prior:
            backend_seen.add(prior)
        backend_seen.update(v for t, v in back if span[0] < t <= span[1])
    if len(backend_seen) != 1:
        errors.append(f"missing or mixed measured backend: {sorted(backend_seen)}")
    engine_class = backend_class(next(iter(backend_seen), ""))
    adapter = adapter_identity(next(iter(backend_seen), ""))
    if engine_class == "hardware-gpu" and not adapter:
        notices.append(
            "actual hardware adapter identity unknown; no cross-stack GPU ranking"
        )
    if engine_class == "unknown":
        errors.append("unclassified actual backend; do not aggregate")
    if d["requested"] == "cpu" and engine_class != "cpu":
        errors.append("CPU trial was not on a CPU renderer")
    if d["requested"] == "gpu" and engine_class != "hardware-gpu":
        errors.append("GPU trial did not use a verified hardware GPU")
    if d["requested"] in ("auto", "default") and engine_class == "cpu":
        notices.append("auto/default ran on CPU; not a GPU result")
    if not d.get("modules_valid", False):
        errors.append(
            "process module isolation or exact loaded bridge DLL not verified"
        )
    if not d.get("visible_masks", {}).get("pass_", False):
        errors.append("per-cell visual witness missing/failed")
    if d.get("exit_code") != 0:
        errors.append(f"application exit {d.get('exit_code')}")
    if d["desktop"] == "visible":
        vis = d.get("visibility", [])
        if len(vis) != 2 or any(
            v["minimized"] or v["samples_owned"] != v["sample_count"] for v in vis
        ):
            notices.append(
                "visible desktop trial obscured/minimized/not sampled; compositor/display comparison invalid"
            )
    if d["desktop"] != "visible":
        notices.append(
            "inactive desktop smoke; presentation performance is not representative"
        )
    loads = [
        float(v["gpu_util_pct"])
        for snap in d.get("gpu_samples", [])
        for v in snap.get("adapters", [])
        if v.get("gpu_util_pct") is not None
    ]
    if not loads:
        notices.append("background GPU load not sampled")
    elif max(loads) >= 20 or max(loads) - min(loads) >= 15:
        notices.append(
            "GPU pre/post load high or unstable; diagnostic trial, not an isolated comparison"
        )
    measurements = {
        k: {n: quantiles(v) for n, v in groups.items()} for k, groups in samples.items()
    }
    phases = {}
    cadences = {}
    required = {"warmup", "measured", "idle", "scroll", "resize"}
    if not required <= d["resources"].keys():
        notices.append("incomplete resource/phase windows; not a comparative run")
    for name, p in d["resources"].items():
        if len(p) != 2:
            raise ValueError("each resource interval requires two brackets")
        phases[name] = _rate_delta(p[0], p[1], freq)
        phase_back = [v for ts, v in back if p[0]["tick"] < ts <= p[1]["tick"]]
        init_back = next((v for ts, v in reversed(back) if ts <= p[0]["tick"]), None)
        phases[name]["actual_backends"] = list(
            dict.fromkeys(([init_back] if init_back else []) + phase_back)
        )
        phases[name]["device_transition_count"] = len(phase_back)
        a, b = p[0]["tick"], p[1]["tick"]
        ff = [f for f in frames if a <= f[2] <= b]
        skipped = (
            [q for _, q in observed["skipped"] if a <= q <= b]
            if mode == "rune"
            else None
        )
        (
            Counter(k for _, k, t in observed["attempt"] if a <= t <= b)
            if mode == "bridge"
            else None
        )
        phasesamples = [
            snap for snap in d.get("memory_samples", []) if a <= snap["tick"] <= b
        ]
        phases[name]["sampled_max_private_bytes"] = max(
            [p[0]["private"], p[1]["private"]] + [u["private"] for u in phasesamples]
        )
        phases[name]["sampled_max_working_set_bytes"] = max(
            [p[0]["working_set"], p[1]["working_set"]]
            + [u["working_set"] for u in phasesamples]
        )
        phases[name]["periodic_memory_samples"] = len(phasesamples)
        redraw = [
            (end - beg) * ms
            for _, beg, end, *_ in observed["redraw"]
            if a <= beg <= end <= b
        ]
        cadences[name] = {
            "stage": stage,
            "frame_count": len(ff),
            "observed_frames_per_second": len(ff) * freq / (b - a),
            "repeated_markers": sum(x[0] == y[0] for x, y in itertools.pairwise(ff)),
            "interval_ms": quantiles(
                [(y[2] - x[2]) * ms for x, y in itertools.pairwise(ff)]
            ),
            "native_skipped_attempts": len(skipped) if skipped is not None else None,
            "nondrawn_attempts": dict(
                Counter(k for _, k, t in observed["attempt"] if a <= t <= b)
            )
            if mode in ("bridge", "rune")
            else None,
            "bridge_redraw_cpu_bracket_ms": quantiles(redraw)
            if mode == "bridge"
            else None,
            "note": "paced instrumented frames including repeated semantic mark/animation; not max FPS or physical presentation",
        }
    phase_results = {}
    for name in ("scroll", "resize"):
        items = [x for x in d["interactions"] if x["kind"] == name]
        transitions = []
        sl = []
        endstages = []
        ftype = stage
        telemetry = observed["scroll" if name == "scroll" else "geometry"]
        for item in items:
            t0, t1 = item["start"], item["settled_by"]
            expected = item["target"]
            data = [v for v in telemetry if t0 <= v[0] <= t1]
            prior = next((v for v in reversed(telemetry) if v[0] < t0), None)

            def hits(v, expected=expected, name=name):
                return (
                    abs(v[1] - expected) <= 0.25
                    if name == "scroll"
                    else tuple(v[1:]) == (*expected, geometry["dpi"])
                )

            # Positive-value changes cannot be attributed if old state already equals target.
            target_changed = (prior is not None and not hits(prior)) or (
                prior is None
                and name == "scroll"
                and expected != 0
                and any(f[4] == 0 for f in frames if f[2] < t0)
            )
            matched = (
                next((v for v in data if hits(v)), None) if target_changed else None
            )
            if data and not hits(data[-1]):
                matched = None
            if matched is not None:
                sl.append((matched[0] - t0) * ms)

            def frame_hits(f, expected=expected, name=name):
                return (
                    (f[4] is not None and abs(f[4] - expected) <= 0.25)
                    if name == "scroll"
                    else f[3] == (*expected, geometry["dpi"])
                )

            first = (
                next((f for f in frames if t0 <= f[2] <= t1 and frame_hits(f)), None)
                if target_changed
                else None
            )
            if not matched or (
                name == "resize"
                and tuple(item.get("observed_client_px", [])) != tuple(expected)
            ):
                first = None
            if first:
                endstages.append((first[2] - t0) * ms)
            transitions.append(
                {
                    "target": expected,
                    "matched_state": matched is not None,
                    "matched_stage": first is not None,
                    "changes": [list(v[1:]) for v in data],
                }
            )
        good = bool(items) and all(
            t["matched_state"] and t["matched_stage"] for t in transitions
        )
        phase_results[name] = {
            "verified": good,
            "matched_state_ms": quantiles(sl),
            "matched_" + ftype + "_ms": quantiles(endstages),
            "transitions": transitions,
            "unit": "request to matching changed state or instrumented stage; not presentation",
        }
        if not good:
            notices.append(
                name
                + " offset/client transition not independently verified; no cross-stack comparison"
            )

    if not d.get("scroll_pixels", {}).get("pass_", False):
        phase_results["scroll"]["verified"] = False
        notices.append(
            "independent scroll viewport pixel witness missing/failed; no scroll comparison"
        )
    if not d.get("geometry_controls", {}).get("pass_", False):
        notices.append(
            "anchored viewport pixel witness is absent; geometry phase not comparable"
        )
    quality_by_kind = {}
    for kind, _ in KINDS:
        traced = [r for r in raw if r["kind"] == kind]
        marked_n = sum(r["status"] == "marked" for r in traced)
        n = len(traced)
        quality_by_kind[kind] = {
            "applied": n,
            "marked": marked_n,
            "coverage": marked_n / n if n else None,
            "response_percentiles_comparable": not errors
            and not notices
            and n >= 100
            and marked_n >= 100
            and marked_n / n >= 0.95,
        }
    rank_eligible = (
        not errors
        and not notices
        and all(k["response_percentiles_comparable"] for k in quality_by_kind.values())
        and all(x["verified"] for x in phase_results.values())
    )
    # Stage-specific qualifiers: never conflate independent correct mutation traces with display eligibility.
    cpu_before_after = [x for x in d.get("host_cpu_samples", []) if x is not None]
    host_other = phases.get("measured", {}).get("os_estimated_nonfixture_busy_pct")
    cpu_stable = (
        len(cpu_before_after) >= 2
        and max(cpu_before_after) < 20
        and max(cpu_before_after) - min(cpu_before_after) < 12
        and host_other is not None
        and host_other < 20
    )
    enough = all(sum(r["kind"] == k for r in raw) >= 100 for k, _ in KINDS)
    full_mapping = opids == expected_seqs and coverage["applied"] > 0
    mutation_evidence = not errors and full_mapping
    count_stable = coverage["injector_late_periods"] == 0 and {
        "measured",
        "warmup",
    } <= set(phases)
    renderer_stable = (
        not errors
        and not notices
        and len(backend_seen) == 1
        and coverage["applied"] > 0
        and coverage["marked"] / coverage["applied"] >= 0.95
    )
    stage_eligibility = {
        "mutation_observations_valid": mutation_evidence,
        "mutation_comparison_candidate": mutation_evidence
        and cpu_stable
        and count_stable
        and enough,
        "queue_release_to_stage_diagnostic": full_mapping and coverage["marked"] > 0,
        "renderer_latency_comparison_candidate": renderer_stable
        and cpu_stable
        and count_stable
        and enough,
        "presentation_measured": False,
        "host_cpu_stable": cpu_stable,
        "host_cpu_pre_post_pct": cpu_before_after,
        "measured_os_estimated_nonfixture_busy_pct": host_other,
    }
    if opids == expected_seqs and coverage["applied"]:
        for name in (
            "sent",
            "applied",
            "marked",
            "unhandled",
            "coalesced_applied_marker",
            "trailing_unobserved_marker",
            "matched_only_after_phase",
            "over_budget_after_release",
            "over_budget_state_to_stage",
            "injector_late_periods",
        ):
            coverage.setdefault(name, 0)
    return {
        "mode": mode,
        "profile": profile,
        "requested": d["requested"],
        "trial": d["trial"],
        "actual_backend": sorted(backend_seen),
        "backend_class": engine_class,
        "adapter_identity": adapter,
        "exe_sha256": d.get("exe_sha256"),
        "bridge_sha256": [q["sha256"] for q in d.get("bridge_modules", [])],
        "driver_contract": {
            k: d.get(k)
            for k in (
                "profile",
                "desktop",
                "period_ms",
                "hold_ms",
                "budget_ms",
                "scroll_input",
                "font_sha256",
            )
        },
        "valid_cell_operations": not errors,
        "all_required_workloads_verified": not errors
        and all(pr["verified"] for pr in phase_results.values())
        and bool(d.get("geometry_controls", {}).get("pass_", False)),
        "comparison_eligible": rank_eligible,
        "errors": list(dict.fromkeys(errors)),
        "qualifications": list(dict.fromkeys(notices)),
        "build_ms": build_ms,
        "frame_stage": stage,
        "build_stage": "application model/tree construction (see per-mode startup stages)",
        "build_scope_meta": m.get("build_scope"),
        "phase_geometry_pixel_witness": d.get("geometry_controls"),
        "scroll_pixel_witness": d.get("scroll_pixels"),
        "visible_work_witness": d.get("visible_masks"),
        "application_build_stages_ms": {
            k: (b - a) * ms for k, a, b in main["build_stage"]
        },
        "model_creation_ms": [(b - a) * ms for a, b, n in main["model"]],
        "measured_counts": dict(coverage),
        "measured_geometry": [list(x) for x in dims_seen],
        "stage_eligibility": stage_eligibility,
        "by_operation": measurements,
        "per_operation_quality": quality_by_kind,
        "phase_renderer_cadence": cadences,
        "interaction_phases": phase_results,
        "phase_process_resources": phases,
        "cold_first_witness_release_to_stage_ms": (
            (fm[1][0][0] - requests[1]["before_up"]) * ms
            if fm.get(1)
            and 1 in requests
            and requests[1]["before_up"]
            <= fm[1][0][0]
            < d.get("witness_snapshot_ticks", {}).get("1", 0)
            else None
        ),
        "startup_to_hwnd_ms": (
            (d["ready_hwnd_tick"] - d["launch_tick"]) * ms
            if "ready_hwnd_tick" in d and "launch_tick" in d
            else None
        ),
        "startup_to_first_stage_ms": (
            (frames[0][2] - d["launch_tick"]) * ms
            if frames and "launch_tick" in d
            else None
        ),
        "physical_frames_displayed": None,
        "physical_frames_dropped": None,
        "max_sampled_gpu_load_pct": max(loads, default=None),
        "semantic_rows": raw,
        "qpc_frequency": freq,
    }


def from_dir(path):
    p = Path(path)
    d = json.loads((p / "driver.json").read_text(encoding="utf-8-sig"))
    if "scroll_pixels" not in d and all(
        (p / q).is_file()
        for q in ("witness-scrolled.png", "witness-resize0.png", "witness-0.png")
    ):
        try:
            from scroll_images import check

            d["scroll_pixels"] = check(
                p,
                d.get("profile", "labels"),
                d["geometry"]["dpi"],
                d.get("scroll_witness_seq", len(d["steps"])),
            )
        except (ValueError, OSError) as exc:
            d["scroll_pixels"] = {"pass_": False, "reason": str(exc)}
    side = p / "app.csv.render.csv"
    return analyze(
        read_trace(p / "app.csv"), read_trace(side) if side.exists() else None, d
    )
