"""Cross-run identity, interval background load, and independent visible-window evidence."""

import hashlib
import json
import re
from pathlib import Path

SHA = re.compile(r"[a-fA-F0-9]{64}\Z")
CORE = (
    "run_animation.py",
    "animation_trace.py",
    "animation_pixels.py",
    "animation_grid.py",
    "animation_dense.py",
    "animation_evidence.py",
)
SHARED = (
    "win_driver.py",
    "analysis_core.py",
    "native_gui_probe.py",
    "isolated_win32.py",
    "visual_probe.py",
)
OBSERVER = ("visible_witness.py", "window_capture.cpp")


def digest(value):
    return hashlib.sha256(
        json.dumps(
            value,
            ensure_ascii=True,
            sort_keys=True,
            separators=(",", ":"),
            allow_nan=False,
        ).encode("ascii")
    ).hexdigest()


def good_sha(s):
    return isinstance(s, str) and bool(SHA.fullmatch(s))



def skia_runtime_valid(d):
    """New Skia trials require the exact runtime identity, not merely a mode flag."""
    modules = d.get("skia_modules", [])
    if d.get("mode") != "fmx_skia":
        return not modules and not d.get("skia_dll_sha256")
    expected = d.get("skia_dll_sha256")
    return (good_sha(expected) and isinstance(modules, list) and len(modules) == 1
            and isinstance(modules[0], dict)
            and str(modules[0].get("name", "")).replace("\\", "/").rsplit("/", 1)[-1].casefold() == "sk4d.dll"
            and modules[0].get("sha256") == expected and not d.get("modules"))

def exact_hashes(d, keys):
    return (
        isinstance(d, dict)
        and set(d) == set(keys)
        and all(good_sha(d[k]) for k in keys)
    )


def suite_identity(d):
    """Only subject-independent data: do not compare the three *different* app hashes to each other."""
    host = d.get("host") or {}
    fields = ("name", "windows_build", "logical_cpus")
    if (
        not isinstance(host.get("name"), str)
        or not host["name"].strip()
        or any(type(host.get(k)) is not int or host[k] <= 0 for k in fields[1:])
        or not exact_hashes(d.get("harness_sha256"), CORE)
        or not exact_hashes(d.get("shared_driver_sha256"), SHARED)
    ):
        return None
    return digest(
        [tuple(host[k] for k in fields), d["harness_sha256"], d["shared_driver_sha256"]]
    )


def process_identity(d):
    suite = suite_identity(d)
    if suite is None or any(
        type(d.get(k)) is not int or d[k] <= 0 for k in ("launch_tick", "pid")
    ):
        return None
    return digest([suite, d["launch_tick"], d["pid"], d.get("exe_sha256")])


def external_cpu(samples, start, end, f, cores):
    """Kernel includes idle. Subtract the measured process from all busy time; fit no timings."""
    out = {
        "available": False,
        "quiet": False,
        "p95_percent": None,
        "max_percent": None,
        "sustained_high_ms": None,
        "mean_percent": None,
        "logical_cpus": cores,
        "gate": "duration-weighted p95 <=30% and no >=500 ms continuous external busy above 30%",
    }
    if type(cores) is not int or not 1 <= cores <= 64 or f <= 0 or end <= start:
        return out
    # GetSystemTimes uses one primary processor group, fail closed for machines spanning >64 CPUs.
    rows = sorted(
        (r for r in samples if start <= r["tick"] <= end), key=lambda r: r["tick"]
    )
    if len(rows) < 2 or any("os_cpu" not in r or len(r["os_cpu"]) != 3 for r in rows):
        return out
    buckets = []
    previous = rows[0]
    longest = current = 0
    for i, r in enumerate(rows[1:], 1):
        dt = r["tick"] - previous["tick"]
        if dt < 0.1 * f:
            continue  # do not confuse two near-simultaneous samples with CPU spikes
        idle, k, u = (y - x for x, y in zip(previous["os_cpu"], r["os_cpu"]))
        total = k + u
        owned = r["cpu_100ns"] - previous["cpu_100ns"]
        if dt > 0.55 * f or min(idle, k, u, owned) < 0 or not total or idle > total:
            return out
        # Reject counters that belong to a different CPU group or time base.
        if not 0.65 <= total * f / (1e7 * dt * cores) <= 1.35:
            return out
        ext = 100 * max(0, total - idle - owned) / total
        buckets.append((ext, dt))
        current = current + dt if ext > 30 else 0
        longest = max(longest, current)
        previous = r
    covered = sum(dt for _, dt in buckets)
    if not covered or covered / (end - start) < 0.85:
        return out
    quota = 0.95 * covered
    elapsed = 0
    for value, dt in sorted(buckets):
        elapsed += dt
        if elapsed >= quota:
            p95 = value
            break
    else:
        p95 = max(x for x, _ in buckets)
    return dict(
        out,
        available=True,
        quiet=p95 <= 30 and longest < 0.50 * f,
        p95_percent=p95,
        max_percent=max(x for x, _ in buckets),
        sustained_high_ms=1000 * longest / f,
        mean_percent=sum(x * dt for x, dt in buckets) / covered,
        coverage=covered / (end - start),
        samples=len(buckets),
    )


def visible_identity(folder, d):
    """Only a window-specific compositor sample with real absolute timestamps may qualify visible pixels."""
    fallback = {
        "eligible": False,
        "method": "PrintWindow or unverified capture",
        "identity": None,
    }
    path = Path(folder) / "wgc.json"
    if not path.is_file():
        return fallback
    fallback["method"] = (
        "WGC direct surface, strict provenance/visibility not established"
    )
    g = json.loads(path.read_text(encoding="utf-8-sig"))
    cap = d.get("captures", [])
    logs = g.get("samples", [])
    if (
        not cap
        or len(cap) != len(logs)
        or d.get("desktop") != "visible"
        or not d.get("foreground_requested")
    ):
        return fallback
    if not exact_hashes(g.get("capture_source_sha256"), OBSERVER) or not good_sha(
        g.get("sha256")
    ):
        return fallback
    f = d["qpc_frequency"]
    pid = d.get("pid")
    hwnd = d.get("hwnd")
    if (
        type(pid) is not int
        or pid <= 0
        or type(hwnd) is not int
        or hwnd <= 0
        or type(f) is not int
        or f <= 0
    ):
        return fallback
    last_source = last_receipt = 0
    last_png = None
    stopped = []
    for i, (c, s) in enumerate(zip(cap, logs)):
        try:
            actual = (s["source_time_100ns"] * f + 5_000_000) // 10_000_000
            src = s["source_tick"]
            begin = s["read_begin"]
            end = s["read_end"]
            if not (
                s["pid"] == pid
                and s["hwnd"] == hwnd
                and s["sample"] == i
                and [s["width"], s["height"]] == d["client"]
                and src == actual == c["begin"] == c["end"]
                and 0 < src <= end + 2
                and src >= last_source
                and 0 <= last_receipt <= begin <= end
                and s["foreground_before"] is True
                and s["foreground_after"] is True
                and s["unobscured_before"] == s["unobscured_after"] == 9
                and s["sample_count"] == 9
            ):
                return fallback
            if (not s["new_frame_obtained"]) and (
                not last_source or src != last_source
            ):
                return fallback
            # A repeated WGC surface is evidence only of an unchanged buffer, never a new presented frame.
            if last_source == src and last_png is not None:
                a = Path(c["name"])
                b = Path(last_png)
                if a.name != str(a) or b.name != str(b):
                    return fallback
                if (Path(folder) / a).read_bytes() != (Path(folder) / b).read_bytes():
                    return fallback
            if c["stage"] == "stopped":
                stopped.append((src, end))
            last_source = src
            last_receipt = end
            last_png = c["name"]
        except (KeyError, TypeError, ArithmeticError):
            return fallback
    if len(stopped) < 2 or stopped[-1][1] - stopped[0][1] < f * 0.1:
        return fallback
    return {
        "eligible": True,
        "method": "WGC owned HWND + absolute compositor QPC (not physical scanout)",
        "identity": digest([g["sha256"], g["capture_source_sha256"]]),
    }
