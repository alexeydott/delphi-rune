"""Private Win64 CPU regression for covered Rune animation controls (no GPU or global input).

    python -B bridge_minimize_restore.py --dll <new-rune_bridge.dll> --report <new.json>
    python -B bridge_minimize_restore.py --replay <result.json> --max-extra-mcycles 20

The optional local noise budget is millions of child process cycles/second above its
own stopped baselines, not MHz, % CPU, frames or a portable release threshold.
Comparing two known DLLs on the same machine is more informative than a hard limit.
"""

import argparse
import ctypes as C
import hashlib
import json
import math
import os
import sys
import tempfile
import time
from ctypes import wintypes as W
from pathlib import Path

NAME = "RunePrivateAnimationMinimize"
PROJECT = Path(__file__).resolve().parents[3]
N = 400
DURATION_MS = 6000


def dump_new(path, value):
    with path.open("x", encoding="utf-8") as f:
        json.dump(value, f, ensure_ascii=False, indent=2, allow_nan=False)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def child(
    dll, state, *, trace=None, renderer="cpu", watch=None, duration_ms=DURATION_MS
):
    # Optional observation only for the separate external-HWND flow; the minimize test
    # retains its original uninstrumented policy and uses no benchmark observer.
    os.environ["RUNE_CPU_FIRST"] = "only"
    for key in (
        "RUNE_COMPARE_TRACE",
        "RUNE_COMPARE_INTERACTIVE",
        "RUNE_ANIMATION_BENCH_V1",
        "RUNE_COMPARE_RENDERER",
        "RUNE_FMX_STRESS_TRACE",
    ):
        os.environ.pop(key, None)
    if trace is not None:
        require(
            trace.is_absolute() and not trace.exists(), "new absolute trace required"
        )
        require(renderer in ("cpu", "gpu"), "explicit backend required")
        os.environ.pop(
            "RUNE_CPU_FIRST", None
        )  # trace policy supplies the requested CPU/GPU mode
        os.environ["RUNE_COMPARE_CAPTURE_DAMAGE"] = "0"
        os.environ["RUNE_ANIMATION_BENCH_V1"] = "1"
        os.environ["RUNE_COMPARE_TRACE"] = str(trace)
        os.environ["RUNE_COMPARE_RENDERER"] = renderer
    lib = C.CDLL(str(dll))
    P, S, U, I = C.c_void_p, C.c_char_p, C.c_uint32, C.c_int32
    callback_type = C.CFUNCTYPE(None, P, S, S, S)

    def bind(name, result, *args):
        f = getattr(lib, name)
        f.restype, f.argtypes = result, args
        return f

    create = bind("rune_host_create", P, callback_type, P)
    destroy = bind("rune_host_destroy", C.c_int32, P)
    load = bind("rune_bridge_load_tree", I, P, S)
    run = bind("rune_bridge_run_window", I, P, S, U, U)
    animate = bind("rune_bridge_animation_v1", I, P, S, U, C.c_float, U, P)
    counter = C.WinDLL("kernel32").QueryPerformanceCounter

    def qpc():
        t = C.c_longlong()
        require(counter(C.byref(t)), "QueryPerformanceCounter")
        return t.value

    names = [f"Cell{i}".encode() for i in range(N)]
    logs = []

    @callback_type
    def callback(_context, name, kind, _payload):
        if kind != b"press" or name not in (b"StartBtn", b"StopBtn"):
            return
        try:
            op = 1 if name == b"StartBtn" else 5
            if watch is not None and op == 1:
                watch.attach(host, animate, NAME, qpc)
            first = qpc()
            for cell in names:
                code = animate(
                    host,
                    cell,
                    op,
                    1.0 if op == 1 else 0.0,
                    duration_ms if op == 1 else 0,
                    None,
                )
                require(code == 0, f"animation command: {code} at {cell!r}")
            logs.append([name.decode(), first, qpc()])
        except Exception as error:  # noqa: BLE001 - never unwind through the native callback.
            logs.append(["error", str(error)])

    host = create(callback, None)
    require(host, "no Rune host")
    controls = [
        {"kind": "button", "name": n, "text": t, "x": x, "y": 16, "w": 112, "h": 40}
        for n, t, x in (("StartBtn", "Start", 20), ("StopBtn", "Stop", 148))
    ]
    for i, name in enumerate(names):
        controls.append(
            {
                "kind": "rect",
                "name": name.decode(),
                "x": 30 + 44 * (i % 20),
                "y": 90 + 24 * (i // 20),
                "w": 18,
                "h": 12,
                "radius": 0,
                "fill": "#58B6C7",
                "event_graphics": {"motion": [20, 0], "opacity_motion": [1, 0.35]},
            }
        )
    scene = {
        "kind": "form",
        "name": "RuneAnimationBridge" if trace is not None else "RegressionWindow",
        "w": 960,
        "h": 600,
        "fill": "#151A22",
        "children": controls,
    }
    try:
        require(load(host, json.dumps(scene).encode()) == 0, "could not load scene")
        status = run(host, NAME.encode(), 960, 600)
    finally:
        if destroy(host) != 0: raise RuntimeError("idle host was not consumed")
    detail = {} if watch is None else {"native_witness": watch.data}
    dump_new(state, {"result": status, "receipts": logs, **detail})
    return status


def evaluate(result):
    obs = result["observations"]
    (start,) = (r for r in result["child"]["receipts"] if r[0] == "StartBtn")
    require(
        result["child"]["result"] == 0 and result["exit_code"] == 0,
        "failed child process",
    )
    require(
        [r[0] for r in result["child"]["receipts"]] == ["StartBtn", "StopBtn"],
        "failed or duplicate control event",
    )
    f = result["frequency"]
    mid = obs["restored_mid_leg"]
    lo = (mid["begin"] - start[2]) * 20 / (f * DURATION_MS / 1000)
    hi = (mid["end"] - start[1]) * 20 / (f * DURATION_MS / 1000)
    mid["expected_offset_range"] = [lo, hi]

    def positions(o):
        return o.get("x_min", o["x_earliest"]), o.get("x_max", o["x_latest"])

    def within(key, low, high):
        o = obs[key]
        return o["count"] == N and all(
            v is not None and low <= v <= high for v in positions(o)
        )

    result["correctness"] = {
        "initial400": within("initial", -1.1, 1.1),
        "mid400": (
            2 < lo <= hi < 18 and within("restored_mid_leg", lo - 1.5, hi + 1.5)
        ),
        "ended400": within("restored_after_end", 18.9, 21.1),
        "stopped400": within("stopped", -1.1, 1.1),
    }
    # Pixel colors are separate witnesses for real opacity and base restoration; never infer
    # a phase or a redraw from a timestamp alone. Accept either sRGB or linear blending.
    rgb0 = obs["initial"]["rgb_first"]
    rgbm = mid["rgb_first"]
    rgbe = obs["restored_after_end"]["rgb_first"]
    result["correctness"]["opacity_witness"] = bool(
        rgb0
        and rgbm
        and rgbe
        and all(a > b > c for a, b, c in zip(rgb0, rgbm, rgbe))
        and obs["stopped"]["rgb_first"] == rgb0
    )
    baseline = max(
        obs[k]["cycles_per_second"] for k in ("min_stopped_before", "min_stopped_after")
    )
    result["max_extra_minimized_mcycles_per_sec"] = (
        max(
            0.0,
            max(obs[k]["cycles_per_second"] for k in ("min_active_a", "min_active_b"))
            - baseline,
        )
        / 1e6
    )
    result["time_resolution_note"] = (
        "A zero GetProcessTimes delta is unresolved, not proof of zero work. Compare process cycles separately."
    )
    return result


def run_probe(dll):
    # Load only the repository's private-desktop controller and independent pixel oracle.
    sys.path.insert(0, str(PROJECT / "benchmarks" / "rune-animation"))
    import run_animation as ra
    from animation_pixels import inspect_image
    from PIL import Image

    w = ra.import_driver()
    from isolated_win32 import api

    iconic = api(w.U, "IsIconic", W.BOOL, W.HWND)
    exe = Path(sys.executable).with_name("pythonw.exe")
    require(exe.is_file(), "Win64 Python GUI runtime unavailable")
    result = {
        "dll": str(dll),
        "dll_sha256": hashlib.sha256(dll.read_bytes()).hexdigest(),
        "N": N,
        "duration_ms": DURATION_MS,
        "frequency": w.F,
        "observations": {},
    }
    output = result["observations"]
    with (
        tempfile.TemporaryDirectory(prefix="rune-anim-covered-") as work,
        w.TestDesktop() as desk,
    ):
        state = Path(work) / "child.json"
        p = desk.spawn(
            exe,
            [
                "-B",
                str(Path(__file__).resolve()),
                "--child",
                str(state),
                "--dll",
                str(dll),
            ],
            Path(work),
        )
        win = None
        try:
            win = ra.make_target(w, desk, p, NAME)
            result["dpi"] = win.dpi

            def change_visibility(minimized):
                # Private desktop + HWND owner checked by Target.post; no global window/focus mutation.
                win.check()
                win.post(0x112, 0xF020 if minimized else 0xF120, 0)
                end = time.monotonic() + 1.8
                while bool(iconic(win.h)) != minimized and time.monotonic() < end:
                    time.sleep(0.02)
                require(
                    bool(iconic(win.h)) == minimized,
                    "owned window did not minimize/restore",
                )
                time.sleep(0.12)

            def sample(key, seconds):
                x = w.snap(p)
                time.sleep(seconds)
                y = w.snap(p)
                secs = (y["tick"] - x["tick"]) / w.F
                cpu_delta = y["cpu_100ns"] - x["cpu_100ns"]
                output[key] = {
                    "begin": x["tick"],
                    "end": y["tick"],
                    "sec": secs,
                    "raw_cpu_100ns": cpu_delta,
                    "process_cores": cpu_delta / (secs * 1e7) if cpu_delta else None,
                    "cycles_per_second": (y["process_cycles"] - x["process_cycles"])
                    / secs,
                }

            def picture(key):
                a, b, raw = ra.capture(w, win)
                rows = inspect_image(
                    Image.frombytes("RGB", (raw.width, raw.height), raw.rgb), win.dpi
                )
                good = [z for z in rows if z.get("shape")]
                output[key] = {
                    "begin": a,
                    "end": b,
                    "count": len(good),
                    "x_earliest": good[0]["x"] if good else None,
                    "x_latest": good[-1]["x"] if good else None,
                    "x_min": min((z["x"] for z in good), default=None),
                    "x_max": max((z["x"] for z in good), default=None),
                    "rgb_first": good[0]["rgb"] if good else None,
                }

            time.sleep(0.35)
            picture("initial")
            change_visibility(True)
            sample("min_stopped_before", 0.75)
            change_visibility(False)
            win.action("start", 1)
            time.sleep(0.28)
            change_visibility(True)
            sample("min_active_a", 0.55)
            sample("min_active_b", 0.55)
            change_visibility(False)
            picture("restored_mid_leg")
            change_visibility(True)
            time.sleep(4.65)
            sample("min_complete", 0.65)
            change_visibility(False)
            picture("restored_after_end")
            win.action("stop", 1)
            time.sleep(0.22)
            picture("stopped")
            change_visibility(True)
            sample("min_stopped_after", 0.75)
            change_visibility(False)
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
        result["child"] = json.loads(state.read_text(encoding="utf-8"))
    return result


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--dll", type=Path, default=PROJECT / "build" / "win64" / "rune_bridge.dll"
    )
    parser.add_argument(
        "--report", type=Path, help="new output JSON; existing files are never replaced"
    )
    parser.add_argument(
        "--replay",
        type=Path,
        help="evaluate an existing report offline, without opening any window",
    )
    parser.add_argument(
        "--max-extra-mcycles",
        type=float,
        help="optional machine-specific noise budget; never used by default",
    )
    parser.add_argument("--child", type=Path, help=argparse.SUPPRESS)
    a = parser.parse_args()
    if a.max_extra_mcycles is not None and (
        not math.isfinite(a.max_extra_mcycles) or a.max_extra_mcycles < 0
    ):
        parser.error("--max-extra-mcycles must be finite and nonnegative")
    if a.child:
        return child(a.dll.resolve(strict=True), a.child)
    if a.report and (a.report.exists() or not a.report.parent.is_dir()):
        parser.error("--report must be a NEW file in an existing directory")
    result = evaluate(
        json.loads(a.replay.read_text(encoding="utf-8"))
        if a.replay
        else run_probe(a.dll.resolve(strict=True))
    )
    if a.max_extra_mcycles is not None:
        result["within_local_noise_budget"] = (
            result["max_extra_minimized_mcycles_per_sec"] <= a.max_extra_mcycles
        )
    if a.report:
        dump_new(a.report, result)
    print(
        json.dumps(
            {
                k: result[k]
                for k in (
                    "dll_sha256",
                    "correctness",
                    "max_extra_minimized_mcycles_per_sec",
                )
            },
            ensure_ascii=False,
        )
    )
    return (
        0
        if all(result["correctness"].values())
        and result.get("within_local_noise_budget", True)
        else 1
    )


if __name__ == "__main__":
    raise SystemExit(main())
