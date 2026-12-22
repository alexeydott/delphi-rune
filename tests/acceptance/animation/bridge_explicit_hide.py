"""Private Win64 external visibility regression. Does not switch desktops or capture a monitor.

Run with --dll --renderer cpu|gpu --report NEW.json. All GUI input goes only to an
owned process on a disposable desktop. Encoded is a host receipt, not scanout.
"""

import argparse
import csv
import ctypes as C
import hashlib
import json
import os
import sys
import tempfile
import threading
import time
from ctypes import wintypes as W
from pathlib import Path

import bridge_minimize_restore as base

PROTOCOL = "rune-explicit-hide/1"
DURATION = 5200
WAIT = 2.45
SAMPLE = 0x8000 + 0x376
SAMPLES = {1: "before", 2: "middle", 3: "continued", 4: "end", 5: "reset"}


class AnimationInfo(C.Structure):
    _fields_ = [
        ("phase", C.c_uint32),
        ("position", C.c_float),
        ("target", C.c_float),
        ("remaining", C.c_uint32),
    ]


class WindowPos(C.Structure):
    _fields_ = [
        ("hwnd", W.HWND),
        ("after", W.HWND),
        ("x", C.c_int),
        ("y", C.c_int),
        ("cx", C.c_int),
        ("cy", C.c_int),
        ("flags", W.UINT),
    ]


def bind(dll, name, result, *args):
    f = getattr(dll, name)
    f.restype, f.argtypes = result, args
    return f


class Watch:
    """Observe committed native visibility on the HWND owner's GUI thread. No timers."""

    def __init__(self):
        self.data = {"edges": [], "samples": {}, "errors": []}
        self.hwnd = None

    def attach(self, host, animate, title, qpc):
        if self.hwnd:
            raise RuntimeError("unexpected second Start")
        u, k, com = (
            C.WinDLL(n, use_last_error=True) for n in ("user32", "kernel32", "comctl32")
        )
        get_text = bind(u, "GetWindowTextW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
        thread_id = bind(k, "GetCurrentThreadId", W.DWORD)
        pid_of = bind(
            u, "GetWindowThreadProcessId", W.DWORD, W.HWND, C.POINTER(W.DWORD)
        )
        enum_type = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
        enum = bind(u, "EnumThreadWindows", W.BOOL, W.DWORD, enum_type, W.LPARAM)
        visible = bind(u, "IsWindowVisible", W.BOOL, W.HWND)
        iconic = bind(u, "IsIconic", W.BOOL, W.HWND)
        candidates = []

        @enum_type
        def visit(hwnd, _):
            text, pid = C.create_unicode_buffer(256), W.DWORD()
            pid_of(hwnd, C.byref(pid))
            if (
                pid.value == os.getpid()
                and get_text(hwnd, text, len(text))
                and text.value == title
            ):
                candidates.append(hwnd)
            return True

        base.require(
            enum(thread_id(), visit, 0) and len(candidates) == 1,
            "own Rune HWND not unique",
        )
        self.hwnd = candidates[0]
        ptr = C.c_size_t
        proc = C.WINFUNCTYPE(C.c_ssize_t, W.HWND, W.UINT, W.WPARAM, W.LPARAM, ptr, ptr)
        sub = bind(com, "SetWindowSubclass", W.BOOL, W.HWND, proc, ptr, ptr)
        rem = bind(com, "RemoveWindowSubclass", W.BOOL, W.HWND, proc, ptr)
        nxt = bind(
            com, "DefSubclassProc", C.c_ssize_t, W.HWND, W.UINT, W.WPARAM, W.LPARAM
        )
        ident = 0x524E5653

        @proc
        def hook(hwnd, msg, wp, lp, _id, _data):
            # Handle no input except the private query; always forward normal messages exactly once.
            if msg == SAMPLE and wp in SAMPLES:
                try:
                    first = qpc()
                    states = []
                    for cell in (b"Cell0", b"Cell399"):
                        v = AnimationInfo()
                        if animate(host, cell, 0, 0, 0, C.byref(v)) != 0:
                            raise RuntimeError("ReadState failed")
                        states.append([v.phase, v.position, v.target, v.remaining])
                    self.data["samples"][SAMPLES[wp]] = [first, qpc(), states]
                    return 1
                except Exception as e:  # noqa: BLE001 - prevent unwinding across this native window callback.
                    self.data["errors"].append(str(e))
                    return 0
            flags = WindowPos.from_address(lp).flags if msg == 0x0047 and lp else 0
            record = flags & (0x0040 | 0x0080)
            enter = qpc() if record else None
            if (
                msg == 0x0082
            ):  # WM_NCDESTROY; no callback remains beyond the real window.
                rem(hwnd, self.callback, ident)
            result = nxt(hwnd, msg, wp, lp)
            if record:
                try:
                    self.data["edges"].append(
                        [enter, qpc(), flags, bool(visible(hwnd)), bool(iconic(hwnd))]
                    )
                except Exception as e:  # noqa: BLE001 - prevent unwinding across this native window callback.
                    self.data["errors"].append(str(e))
            return result

        self.callback = hook
        base.require(
            sub(self.hwnd, hook, ident, 0),
            "SetWindowSubclass: " + str(C.get_last_error()),
        )


def read_trace(path, frequency):
    with path.open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.reader(f))
    meta = {r[1]: r[2] for r in rows if r[0] == "meta"}
    base.require(
        not [r for r in rows if r[0] == "error"], "invalid/unpaired render trace"
    )
    base.require(
        int(meta["qpc_frequency"]) == frequency and meta["mode"] == "bridge-render",
        "wrong trace clock/mode",
    )
    frames = [
        (int(r[3]), int(r[8])) for r in rows if r[0] == "frame" and r[2] == "encoded"
    ]
    base.require(
        frames
        and len({i for _, i in frames}) == len(frames)
        and frames == sorted(frames),
        "missing/duplicated or unordered frame receipts",
    )
    backends = [(int(r[1]), r[2]) for r in rows if r[0] == "backend"]
    return meta, frames, backends


def summarize(trace, run):
    f = run["frequency"]
    meta, frames, backends = read_trace(trace, f)
    d = run["child"]
    base.require(
        d["result"] == 0 and not d["native_witness"]["errors"], "invalid child"
    )
    base.require(
        [v[0] for v in d["receipts"]] == ["StartBtn", "StopBtn"],
        "actual Start/Stop not received",
    )
    base.require(
        meta["requested_backend"] == run["requested"], "renderer request trace mismatch"
    )
    _, start_a, start_b = d["receipts"][0]
    _, stop_a, stop_b = d["receipts"][1]
    good = {}
    actual = [v for t, v in backends if t <= start_a][-1:] + [
        v for t, v in backends if start_a < t < stop_b
    ]
    good["same_actual_backend"] = (
        bool(actual)
        and len(set(actual)) == 1
        and (
            actual[0] == "SoftwareCpu"
            if run["requested"] == "cpu"
            else actual[0].startswith("HardwareGpu Dx12 ")
            and bool(actual[0].split(" ", 2)[2].strip())
        )
    )
    run["actual_during_test"] = actual
    run["clock_bracket_ticks"] = int(meta["qpc_bracket_ticks"])
    rows = d["native_witness"]["edges"]
    windows = []
    # Match the real thread's committed flags to that exact process's native call.
    # No grace period: if encoded inside the commit callback, keep it ambiguous and fail closed.
    for index, name in enumerate(("ShowWindow", "SetWindowPos")):
        hide, show = run["requests"][2 * index : 2 * index + 2]

        def match(req, flag, method=name):
            own = [
                r
                for r in rows
                if req["begin"] <= r[0] <= r[1] <= req["end"] and r[2] & flag
            ]
            base.require(
                len(own) == 1,
                f"{method}: require one committed edge for request, got {len(own)}",
            )
            return own[0]

        h, s = match(hide, 0x80), match(show, 0x40)
        base.require(
            h[3:] == [False, False] and s[3:] == [True, False],
            "not hidden/non-iconic and visible/non-iconic",
        )
        base.require(
            hide["visible"] is False
            and hide["iconic"] is False
            and show["visible"] is True
            and show["iconic"] is False,
            "caller native verification failed",
        )
        after = [(t, i) for t, i in frames if h[1] <= t < s[0]]
        boundary = [(t, i) for t, i in frames if h[0] <= t < h[1]]
        # Do not silently drop pre-hide or show/restore boundary receipts.
        before = [(t, i) for t, i in frames if start_b <= t < h[0]]
        next_limit = run["requests"][2 * index + 2]["begin"] if index == 0 else stop_a
        restored = [(t, i) for t, i in frames if s[1] <= t < next_limit]
        guard = run["clock_bracket_ticks"] + 1
        near = [
            (t, i)
            for t, i in frames
            if h[0] - guard <= t < h[0] or s[0] <= t <= s[0] + guard
        ]
        good[name + "_suspended"] = (
            (s[0] - h[1]) / f >= 2.4 and not after and not boundary and not near
        )
        # A forced PrintWindow can itself request a frame. Require an encoded frame BEFORE
        # any external pixel capture or private query in the new visible interval.
        manual = run["rasters"]["middle" if index == 0 else "end"]["begin"]
        query = d["native_witness"]["samples"]["middle" if index == 0 else "end"][0]
        good[name + "_restored_draws"] = bool(
            before and restored and restored[0][0] < min(manual, query)
        )
        windows.append(
            {
                "method": name,
                "hidden_ms": round((s[0] - h[1]) * 1000 / f, 3),
                "committed_span_ticks": [h[1], s[0]],
                "drawn": len(after),
                "hidden_frame_offsets_ms": [
                    [i, round((t - h[1]) * 1000 / f, 4)] for t, i in after
                ][:24],
                "in_hide_callback": boundary,
                "clock_boundary_ambiguous": near,
                "after_show_drawn": len(restored),
                "first_restored_draw_ms": round((restored[0][0] - s[1]) * 1000 / f, 3)
                if restored
                else None,
            }
        )
    samples = d["native_witness"]["samples"]
    for key in ("before", "middle", "continued", "end", "reset"):
        a, b, v = samples[key]
        lo = max(0, min(1, (a - start_b) / (f * DURATION / 1000)))
        hi = max(0, min(1, (b - start_a) / (f * DURATION / 1000)))
        if key == "reset":
            good[key + "_logical"] = a >= stop_b and all(
                p[0] == 4 and p[1] == 0 and p[2] == 0 for p in v
            )
        else:
            good[key + "_logical"] = all(
                lo - 0.003 <= p[1] <= hi + 0.003
                and p[2] == 1
                and p[0] == (3 if key == "end" else 1)
                for p in v
            )
    good["motion_continued_after_show"] = (
        samples["continued"][2][0][1] > samples["middle"][2][0][1] + 0.015
    )
    run["intervals"], run["checks"], run["frame_count"] = windows, good, len(frames)
    return run


def run(dll, renderer):
    sys.path.insert(0, str(base.PROJECT / "benchmarks" / "rune-animation"))
    import run_animation as ra
    from animation_pixels import inspect_image, judge_pixels
    from PIL import Image

    w = ra.import_driver()
    from isolated_win32 import api

    show = api(w.U, "ShowWindow", W.BOOL, W.HWND, C.c_int)
    set_pos = api(
        w.U,
        "SetWindowPos",
        W.BOOL,
        W.HWND,
        W.HWND,
        C.c_int,
        C.c_int,
        C.c_int,
        C.c_int,
        W.UINT,
    )
    vis = api(w.U, "IsWindowVisible", W.BOOL, W.HWND)
    ico = api(w.U, "IsIconic", W.BOOL, W.HWND)
    send = api(
        w.U,
        "SendMessageTimeoutW",
        C.c_ssize_t,
        W.HWND,
        W.UINT,
        W.WPARAM,
        W.LPARAM,
        W.UINT,
        W.UINT,
        C.POINTER(C.c_size_t),
    )
    result = {
        "protocol": PROTOCOL,
        "dll": str(dll),
        "dll_sha256": hashlib.sha256(dll.read_bytes()).hexdigest(),
        "requested": renderer,
        "frequency": w.F,
        "duration_ms": DURATION,
        "desktop": "private, never switched",
        "requests": [],
        "rasters": {},
    }
    pixel_rows = {}
    parent = base.PROJECT / "target"
    if not parent.is_dir():
        raise ValueError("project-local target directory missing")
    with (
        tempfile.TemporaryDirectory(
            dir=parent, prefix="external-hide-private-"
        ) as work,
        w.TestDesktop() as desk,
    ):
        state, trace = Path(work) / "child.json", Path(work) / "render.csv"
        exe = Path(sys.executable).with_name("pythonw.exe").resolve(strict=True)
        p = desk.spawn(
            exe,
            [
                "-B",
                str(Path(__file__).resolve()),
                "--child",
                str(state),
                "--trace",
                str(trace),
                "--renderer",
                renderer,
                "--dll",
                str(dll),
            ],
            Path(work),
        )
        win = None
        try:
            win = ra.make_target(w, desk, p, base.NAME)

            def message(msg, wp=0):
                out = C.c_size_t()
                win.check()
                if not send(win.h, msg, wp, 0, 2, 2000, C.byref(out)):
                    raise TimeoutError("owned window message timeout")
                return out.value

            def sample(key):
                base.require(
                    message(SAMPLE, key) == 1,
                    "private query callback not installed/failed",
                )

            def picture(key):
                a, b, raw = ra.capture(w, win)
                rows = inspect_image(
                    Image.frombytes("RGB", (raw.width, raw.height), raw.rgb), win.dpi
                )
                good = [z for z in rows if z.get("shape")]
                result["rasters"][key] = {
                    "begin": a,
                    "end": b,
                    "count": len(good),
                    "x_range": [min(z["x"] for z in good), max(z["x"] for z in good)]
                    if good
                    else None,
                    "first_rgb": good[0]["rgb"] if good else None,
                }
                pixel_rows[key] = rows

            def toggle(kind, shown):
                win.check()
                base.require(
                    bool(vis(win.h)) != shown and not ico(win.h),
                    "unexpected owned HWND state",
                )
                hung = threading.Event()

                def abort():
                    if p.poll() is None:
                        hung.set()
                        p.kill()

                guard = threading.Timer(6, abort)
                guard.daemon = True
                guard.start()
                try:
                    a = w.qpc()
                    if kind == "ShowWindow":
                        # Return is previous visibility; a zero return after a show is NORMAL.
                        show(win.h, 4 if shown else 0)  # SW_SHOWNOACTIVATE / SW_HIDE
                    else:
                        base.require(
                            set_pos(
                                win.h,
                                None,
                                0,
                                0,
                                0,
                                0,
                                0x0017 | (0x0040 if shown else 0x0080),
                            ),
                            "SetWindowPos failed",
                        )
                    message(
                        0
                    )  # queue synchronization, not permission to ignore late frames
                    v, i = bool(vis(win.h)), bool(ico(win.h))
                    b = w.qpc()
                    base.require(
                        not hung.is_set() and v == shown and not i,
                        "external hide/restore failed",
                    )
                finally:
                    guard.cancel()
                    guard.join()
                result["requests"].append(
                    {
                        "method": kind,
                        "operation": "show" if shown else "hide",
                        "begin": a,
                        "end": b,
                        "visible": v,
                        "iconic": i,
                    }
                )

            time.sleep(0.65 if renderer == "cpu" else 1.0)
            picture("initial")
            win.action("start", 1)
            time.sleep(0.23)
            sample(1)
            toggle("ShowWindow", False)
            time.sleep(WAIT)
            toggle("ShowWindow", True)
            time.sleep(0.14)
            sample(2)
            picture("middle")
            time.sleep(0.17)
            sample(3)
            toggle("SetWindowPos", False)
            time.sleep(WAIT)
            toggle("SetWindowPos", True)
            time.sleep(0.14)
            sample(4)
            picture("end")
            win.action("stop", 1)
            time.sleep(0.20)
            sample(5)
            picture("reset")
            win.post(0x10, 0, 0)
            p.wait(7)
        finally:
            if p.poll() is None:
                p.kill()
                p.wait(4)
            result["exit_code"] = p.poll()
            p.close()
            if win is not None:
                win.win.set_dpi(win.dpi_context)
        base.require(
            result["exit_code"] == 0 and state.is_file() and trace.is_file(),
            "child failed to produce its receipts",
        )
        result["child"] = json.loads(state.read_text("utf8"))
        summarize(trace, result)
        result["trace_sha256"] = hashlib.sha256(trace.read_bytes()).hexdigest()
    start_a, start_b = result["child"]["receipts"][0][1:]
    bands = {"initial": (0, 0), "end": (1, 1), "reset": (0, 0)}
    m = result["rasters"]["middle"]
    bands["middle"] = (
        max(0, (m["begin"] - start_b) / w.F * 1000 / DURATION - 0.025),
        min(1, (m["end"] - start_a) / w.F * 1000 / DURATION),
    )
    tried = {}
    for model in ("srgb", "linear"):
        tried[model] = {}
        for key, band in bands.items():
            judged = judge_pixels(pixel_rows[key], 400, band, model)
            tried[model][key] = {
                "pass": judged["pass"],
                "errors": dict(judged["fail_counts"]),
            }
    result["raster_models"] = tried
    observed = all(z["count"] == 400 for z in result["rasters"].values())
    result["raster_status"] = (
        "verified"
        if any(all(v["pass"] for v in group.values()) for group in tried.values())
        else ("wrong" if observed else "unobservable")
    )
    result["checks"]["raster"] = result["raster_status"] == "verified"
    return result


def main():
    a = argparse.ArgumentParser(description=__doc__)
    a.add_argument("--dll", type=Path, required=True)
    a.add_argument("--renderer", choices=("cpu", "gpu"), required=True)
    a.add_argument("--report", type=Path)
    a.add_argument("--child", type=Path, help=argparse.SUPPRESS)
    a.add_argument("--trace", type=Path, help=argparse.SUPPRESS)
    ns = a.parse_args()
    dll = ns.dll.resolve(strict=True)
    if ns.child:
        if not ns.trace:
            a.error("--child requires --trace")
        return base.child(
            dll,
            ns.child,
            trace=ns.trace,
            renderer=ns.renderer,
            watch=Watch(),
            duration_ms=DURATION,
        )
    if not ns.report or ns.report.exists() or not ns.report.parent.is_dir():
        a.error("--report must be a new file in an existing directory")
    try:
        r = run(dll, ns.renderer)
    except (OSError, ValueError, RuntimeError, KeyError) as exc:
        r = {
            "protocol": PROTOCOL,
            "requested": ns.renderer,
            "dll": str(dll),
            "dll_sha256": hashlib.sha256(dll.read_bytes()).hexdigest(),
            "error": repr(exc),
            "checks": {"completed": False},
        }
    base.dump_new(ns.report, r)
    print(
        json.dumps(
            {
                k: r.get(k)
                for k in ("actual_during_test", "checks", "raster_status", "error")
            }
        )
    )
    return 0 if all(r["checks"].values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
