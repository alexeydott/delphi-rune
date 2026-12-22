"""ABBA native Win64 benchmark; runs all input in a private, inactive desktop."""
import argparse
from bisect import bisect_left
from collections import Counter
import csv
import ctypes as C
from ctypes import wintypes as W
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import sys
import time
import uuid

MIB = 2 ** 20
TITLE = "Rune Render Stress - "

class Memory(C.Structure):
    _fields_ = [("size", W.DWORD), ("faults", W.DWORD)] + [
        (key, C.c_size_t) for key in ("peak_ws", "ws", "peak_paged", "paged",
                                      "peak_nonpaged", "nonpaged", "page", "peak_page", "private")
    ]


def sample_memory(process):
    from isolated_win32 import api, check_os
    m = Memory()
    m.size = C.sizeof(m)
    fn = api(C.WinDLL("psapi", use_last_error=True), "GetProcessMemoryInfo", W.BOOL,
             W.HANDLE, C.POINTER(Memory), W.DWORD)
    check_os(fn(process.handle, C.byref(m), m.size), "GetProcessMemoryInfo")
    return {key + "_mib": round(getattr(m, key) / MIB, 2) for key in ("private", "ws", "peak_ws")}


def stats(samples_us):
    x = sorted(samples_us)
    if not x:
        return {"n": 0}
    return {"n": len(x), "median_ms": round(statistics.median(x) / 1000, 3),
            "p95_ms": round(x[math.ceil(0.95 * len(x)) - 1] / 1000, 3),
            "max_ms": round(x[-1] / 1000, 3)}


def analyze(trace, phases, posted):
    anchor = None
    begins, spans, frames, inputs, tiers, presents = {}, {}, {}, [], [], {}
    marks = []
    with trace.open(encoding="utf-8", newline="") as f:
        for cols in csv.reader(f):
            kind, *s = cols
            if kind == "wall_ns":
                anchor = int(s[0])
            elif kind == "mark":
                marks.append(s[0])
            elif kind == "tier":
                tiers.append((int(s[0]), s[1], s[2], ",".join(s[3:])))
            elif kind == "stage":
                seq, boundary, at = int(s[0]), s[1], int(s[2])
                if boundary == "Begin":
                    begins[seq] = at
                    spans.pop(seq, None)
                elif seq in begins:
                    spans[seq] = (begins.pop(seq), at)
            elif kind == "frame":
                seq = int(s[0])
                # Unreported timer attempts can reuse the next frame sequence.
                # Match in callback order; a later Redraw must never replace a completed frame.
                span = spans.pop(seq, None)
                at = int(s[2])
                frames[seq] = (s[1], span[1] if span else at,
                               span[1]-span[0] if span else None)
            elif kind in ("wheel", "key"):
                inputs.append((kind, int(s[0]), int(s[1])))
            elif kind == "present" and int(s[1]):
                presents[int(s[0])] = int(s[1])
    if anchor is None or not tiers:
        raise ValueError(f"bad trace (missing clock or renderer): {trace}")
    report = {}
    for name, start_ns, end_ns in phases:
        lo, hi = (start_ns - anchor) // 1000, (end_ns - anchor) // 1000
        attempts = [(seq, kind, at, duration) for seq, (kind, at, duration) in frames.items()
                    if lo <= at < hi]
        drawn = sorted((t, seq) for seq, kind, t, _ in attempts if kind == "Drawn")
        times = [t for t, _ in drawn]
        ev = [(kind, received, sent) for kind, received, sent in inputs if lo <= received < hi]
        response, scanout = [], []
        matched = set()
        injections = [(at-anchor)//1000 for event, at in posted if event == name]
        for i, sent in enumerate(injections):
            # Draw completion is the common clocked proxy. Never attach a later
            # stimulus's frame to an earlier one, or reuse a coalesced frame.
            stop = min(sent + 150_000, injections[i+1]) if i+1 < len(injections) else sent + 150_000
            j = bisect_left(times, sent)
            if j < len(times) and times[j] < stop and j not in matched:
                matched.add(j)
                response.append(times[j] - sent)
                shown = presents.get(drawn[j][1], 0)
                if shown > sent:
                    scanout.append(shown - sent)
        report[name] = {
            "attempts": dict(Counter(kind for _, kind, _, _ in attempts)),
            "stages_for_drawn": sum(frames[seq][2] is not None for _, seq in drawn),
            "redraw": [frames[seq][2] for _, seq in drawn if frames[seq][2] is not None],
            "cadence": [b-a for a,b in zip(times,times[1:])],
            "input_response": response,
            "input_scanout": scanout,
            "sent": len(injections),
            "native_hook_events": dict(Counter(kind for kind, _, _ in ev)),
            "scanout_frames": sum(seq in presents for _, seq in drawn),
            "tiers": [s[1] for s in tiers if lo <= s[0] < hi]
        }
    return {"renderer_history": tiers, "startup_marks": marks, "phases": report}


def trial(win, exe, out, mode, rows, short=False, fallback=False):
    import native_gui_probe as ng
    from isolated_win32 import api, check_os
    from visual_probe import require

    trace = out / "frames.csv"
    screen = api(C.WinDLL("user32", use_last_error=True), "ClientToScreen", W.BOOL, W.HWND, C.POINTER(W.POINT))
    phases, memory, posted = [], {}, []

    def wheel(d, tick, step):
        x, y = d.physical(465, 280)
        x += step % 2   # same point gets coalesced by the native pointer tracker
        p = W.POINT(x, y)
        check_os(screen(d.hwnd, C.byref(p)), "ClientToScreen (stress)")
        d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(x, y))
        posted.append(("scroll", time.time_ns()))
        d.post(0x20A, (tick & 65535) << 16, ((p.y & 65535) << 16) | (p.x & 65535))

    def phase(name, f):
        start = time.time_ns()
        f()
        phases.append((name, start, time.time_ns()))

    with ng.Demo(win, exe, TITLE + mode.upper().replace("AUTO", "Auto"), out,
                 ["--" + mode, "--rows", str(rows), "--trace", str(trace)]) as d:
        d.start()
        time.sleep(2.2)
        d.resize(1080, 680)
        time.sleep(0.4)
        d.frame().save(out / "ready.png")
        memory["ready"] = sample_memory(d.process)
        phase("idle", lambda: time.sleep(1.0 if short else 2.0))

        region = (*d.physical(18, 131), *d.physical(750, 280))
        before = d.frame()
        def wheel_series():
            for i in range(14 if short else 38):
                # Reverse before touching either edge: clamped wheel ticks
                # intentionally produce no movement and must not enter p95.
                wheel(d, -120 if i % 16 < 10 else 120, i)
                time.sleep(0.065)
            time.sleep(0.35)
        phase("scroll", wheel_series)
        after = d.frame()
        after.save(out / "scrolled.png")
        require(before.region(*region) != after.region(*region), "wheel did not change scroll pixels")
        memory["scrolled"] = sample_memory(d.process)

        def sizes():
            for i in range(9 if short else 22):
                d.resize(900 + (i*37) % 310, 540 + (i*29) % 205)
                time.sleep(0.085)
            d.resize(1080,680)
            time.sleep(0.2)
        phase("resize", sizes)
        require(d.logical_size() == (1080,680), "resize did not restore the viewport")
        memory["final"] = sample_memory(d.process)
        actual_size, dpi = list(d.client()), round(d.scale()*96)
        d.close()
    report = analyze(trace, phases, posted)
    report.update(mode=mode, viewport_px=actual_size, dpi=dpi, memory=memory, phase_epoch_ns=phases)
    (out / "trial.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    if mode == "auto" and not fallback:
        require(tuple(report["renderer_history"][-1][1:3]) == ("Some(HardwareGpu)", "Some(Dx12)"),
                f"Auto did not settle on hardware DX12: {report['renderer_history']}")
    elif fallback:
        # A missing explicit adapter can leave RenderTier unset. Prove what
        # actually rendered with native host marks, not the policy enum.
        marks = set(report["startup_marks"])
        require("frame.first.cpu" in marks and
                not {"frame.first.gpu", "gpu.window.handed"} & marks and
                not any(tier in ("Some(HardwareGpu)", "Some(SoftwareGpu)")
                        for _, tier, _, _ in report["renderer_history"]),
                f"CPU fallback not proved: {report['renderer_history']}, {sorted(marks)}")
    else:
        require(report["renderer_history"][-1][1] == "Some(SoftwareCpu)", "CPU trial is not software CPU")
    require(bool(report["phases"]["resize"]["redraw"]), "missing resize frame instrumentation")
    scroll = report["phases"]["scroll"]
    require(len(scroll["input_response"]) >= math.ceil(0.75 * scroll["sent"]),
            f"not enough redraws matched to scroll: {len(scroll['input_response'])}/{scroll['sent']}")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--rows", type=int, default=120, choices=range(120,241), metavar="120..240")
    parser.add_argument("--short", action="store_true", help="one short CPU/Auto round")
    parser.add_argument("--check-fallback", action="store_true", help="also test Auto with an unavailable adapter")
    parser.add_argument("--acceptance", type=Path,
                        default=Path(__file__).resolve().parents[2] / "tests" / "acceptance")
    args = parser.parse_args()
    args.exe, args.out = args.exe.resolve(strict=True), args.out.resolve()
    sys.path.insert(0, str(args.acceptance.resolve(strict=True)))
    import native_gui_probe as ng
    from isolated_win32 import TestDesktop

    run = args.out / ("run-" + uuid.uuid4().hex[:12])
    run.mkdir(parents=True)
    print(run, flush=True)
    # No inherited tuning or adapter forces may skew the two modes.
    for key in list(os.environ):
        if key.upper().startswith(("RUNE_", "WGPU_", "VK_", "DXVK_")):
            del os.environ[key]
    results, fallback = [], None
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        old = win.set_dpi(C.c_void_p(-4))
        try:
            for n, mode in enumerate(("cpu", "auto") if args.short else ("cpu", "auto", "auto", "cpu"), 1):
                print(f"{n}: {mode}", flush=True)
                results.append(trial(win, args.exe, run / f"{n:02}-{mode}", mode, args.rows, args.short))
            if args.check_fallback:
                os.environ["WGPU_ADAPTER_NAME"] = "Rune bench deliberately unavailable adapter"
                try:
                    fallback = trial(win, args.exe, run / "fallback", "auto", args.rows, True, fallback=True)
                finally:
                    del os.environ["WGPU_ADAPTER_NAME"]
        finally:
            if old:
                win.set_dpi(old)
    assert len({tuple(r["viewport_px"]) for r in results}) == 1, "mismatched physical size"
    summary = {}
    for mode in ("cpu", "auto"):
        group = [r for r in results if r["mode"] == mode]
        summary[mode] = {}
        for phase in group[0]["phases"]:
            samples = [r["phases"][phase] for r in group]
            stats_by_metric = {metric: stats([value for x in samples for value in x[metric]])
                               for metric in ("redraw", "cadence", "input_response", "input_scanout")}
            summary[mode][phase] = {
                "attempts": dict(sum((Counter(s["attempts"]) for s in samples), Counter())),
                "sent": sum(s["sent"] for s in samples),
                "native_hook_events": dict(sum((Counter(s["native_hook_events"]) for s in samples), Counter())),
                **stats_by_metric
            }
    report = {"exe_sha256": hashlib.sha256(args.exe.read_bytes()).hexdigest(),
              "rows": args.rows, "cells": args.rows * 24,
              "viewport_px": results[0]["viewport_px"], "dpi": results[0]["dpi"],
              "metrics": summary, "trials": results, "fallback": fallback}
    (run / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2), flush=True)


if __name__ == "__main__":
    main()

