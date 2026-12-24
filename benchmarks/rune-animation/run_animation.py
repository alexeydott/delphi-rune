"""Run or replay isolated Rune animation comparisons. Timing and visual witnesses ALWAYS use separate processes."""

import argparse
import hashlib
import json
import math
import os
import random
import re
import subprocess
import sys
import threading
import time
from pathlib import Path

from animation_evidence import (
    CORE,
    good_sha,
    process_identity,
    suite_identity,
    skia_runtime_valid,
    visible_identity,
)
from animation_grid import cases, checked_count, shape
from animation_trace import _validate_trace, inspect_trial, proven_controls, trial_trace

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent.parent
EXES = {
    "fmx": "RuneAnimationFmx.exe",
    "fmx_skia": "RuneAnimationFmxSkia.exe",
    "bridge": "RuneAnimationBridge.exe",
    "rune": "RuneAnimationNative.exe",
}
TITLES = {
    "fmx": "Rune Animation - FMX",
    "fmx_skia": "Rune Animation - FMX Skia",
    "bridge": "Rune Animation - Bridge",
    "rune": "Rune Animation - Rune",
}


BASE_MODES = ("fmx", "bridge", "rune")


def adapter_cohort(cls, api, adapter):
    value = adapter.casefold().strip()
    # NVIDIA WGL reports the same DXGI marketing name plus its transport suffix.
    # Retain the raw value in every trial and normalize only this exact suffix.
    if cls == "HardwareGpu" and api == "Skia OpenGL" and value.startswith("nvidia "):
        value = re.sub(r"/pcie/sse2$", "", value)
    return (cls, value if cls in ("HardwareGpu", "SoftwareGpu") else cls)


def write_new(path, value):
    with Path(path).open("x", encoding="utf-8", newline="\n") as f:
        json.dump(value, f, ensure_ascii=False, indent=2, allow_nan=False)


def matches(title, base):
    return title == base or title.startswith(base + " | ")


def offline(folder):
    from animation_pixels import verify_witness

    t, d = trial_trace(folder)
    if d["purpose"] == "timing":
        return inspect_trial(t, d)
    fmx_stage = "painted" if d["mode"] in ("fmx", "fmx_skia") else "encoded"
    r = d["run_id"]
    m = t["meta"]
    errors = _validate_trace(t)
    grid, total = shape(d)
    checked_count(d["count"], grid)
    try:
        if shape(m) != (grid, total):
            errors.append("driver/trace mismatch: grid/total")
    except ValueError:
        errors.append("invalid trace grid/total")
    for k, v in (
        ("mode", d["mode"]),
        ("qpc_frequency", str(d["qpc_frequency"])),
        ("count", str(d["count"])),
        ("requested", d["requested"]),
    ):
        if m.get(k) != v:
            errors.append("driver/trace mismatch: " + k)
    controls_proven = proven_controls(t, d)
    if ("grid" in m or t["control_origin"]) and not controls_proven:
        errors.append(
            "missing causal button Start/Stop, idle acknowledgement, or event at/after close"
        )
    result = verify_witness(
        folder,
        d["captures"],
        t,
        r,
        d["dpi"],
        d["count"],
        grid,
        wgc_client=(folder / "wgc.json").is_file(),
    )
    phases = [q for q in t["event"] if q[2] == r]
    if len(phases) != 2:
        errors.append("missing real active run")
    if len(phases) == 2:
        intervals = [q for q in d["captures"] if q["stage"] == "moving"]
        if any(q["end"] > phases[1][0] for q in intervals):
            errors.append("moving capture after actual Stop")
        frames = [x for x in t["frame"] if x[3] == r and x[1] == fmx_stage]
        if len(frames) < 4:
            errors.append("few completed stage frames")
        relevant = [x for x in t["backend"] if x[0] <= phases[0][0]][-1:] + [
            x for x in t["backend"] if phases[0][0] < x[0] <= phases[-1][0]
        ]
        actual = list(relevant[-1][1:]) if relevant else None
        if not actual or len(relevant) != 1 or actual[0] == "Unknown":
            errors.append("unknown/transitioning backend in witness")
        if actual and (
            (d["requested"] == "cpu" and actual[0] != "SoftwareCpu")
            or (d["requested"] == "gpu" and actual[0] != "HardwareGpu")
        ):
            errors.append("requested backend not active")
        result["actual_backend"] = actual
        geom = [v for v in t["geometry"] if v[0] <= phases[0][0]][-1:] + [
            v for v in t["geometry"] if phases[0][0] < v[0] <= phases[-1][0]
        ]
        if len(geom) != 1 or geom[0][1:] != tuple(d["client"]) + (d["dpi"],):
            errors.append("missing/changing geometry")
    if not d.get("modules_valid") or not skia_runtime_valid(d) or d.get("exit_code") != 0:
        errors.append("incorrect process/module identity")
    if [(w["way"], w["run_id"]) for w in d["clicks"]] != [
        (e[1], e[2]) for e in t["event"]
    ]:
        errors.append("actual start/stop mismatch")
    result["motion_fully_observed"] = bool(
        result["models_passing_every_image"]
        and any(
            result["actual_motion_witness"][k]["terminal_before_reverse"]
            for k in result["models_passing_every_image"]
        )
    )
    result["models_with_observed_terminal"] = [
        k
        for k in result["models_passing_every_image"]
        if result["actual_motion_witness"][k]["terminal_before_reverse"]
    ]
    result["visible_observer"] = visible_identity(folder, d)
    result["button_lifecycle_proven"] = controls_proven
    result.update(
        mode=d["mode"],
        requested=d["requested"],
        count=d["count"],
        grid=grid,
        total=total,
        purpose="witness",
        problems=errors,
        visual_and_protocol_ok=result["pixels_ok"] and not errors,
        performance_eligible=False,
    )
    return result


def import_driver():
    if os.name != "nt" or sys.maxsize < 2**32:
        raise OSError("GUI run requires Win64 Python")
    sys.path.insert(0, str(PROJECT / "tests" / "acceptance"))
    sys.path.insert(0, str(PROJECT / "benchmarks" / "rune-compare"))
    import win_driver as w

    return w


def capture(w, win):
    # Bound PrintWindow itself, excluding PNG encoding from the QPC capture interval.
    event = threading.Event()

    def abort():
        if win.p.poll() is None:
            event.set()
            win.p.kill()

    timer = threading.Timer(12, abort)
    timer.daemon = True
    timer.start()
    try:
        win.check()
        t = w.qpc()
        img = win.win.capture(win.h, *win.size())
        e = w.qpc()
    finally:
        timer.cancel()
        timer.join()
    if event.is_set():
        raise TimeoutError("owned capture blocked; own fixture terminated")
    return t, e, img


def make_target(w, desk, p, base, timeout=90.0):
    from isolated_win32 import api, check_os
    from native_gui_probe import WindowSystem

    class AnimationWindow(w.Target):
        def __init__(self):
            self.p = p
            self.win = WindowSystem(desk)
            self.dpi_context = self.win.set_dpi(w.C.c_void_p(-4))
            self.h = None
            deadline = time.monotonic() + timeout
            if not self.dpi_context:
                raise RuntimeError("no per-monitor DPI awareness")
            while time.monotonic() < deadline:
                if p.poll() is not None:
                    raise RuntimeError(f"fixture exited {p.poll()} before window")
                cs = [h for h, title in self.win.windows(p.pid) if matches(title, base)]
                if len(cs) > 1:
                    raise RuntimeError("ambiguous app HWND")
                if cs:
                    self.h = cs[0]
                    break
                time.sleep(0.025)
            if not self.h:
                raise RuntimeError("fixture window unavailable")
            self.per_monitor_v2 = w.require_per_monitor_v2(self.h)
            self.dpi = int(self.win.get_dpi(self.h))
            check_os(self.dpi, "window DPI")

        def check(self):
            if (
                p.poll() is not None
                or not self.win.is_window(self.h)
                or self.win.owner(self.h) != p.pid
                or not matches((checked_title := self.win.title(self.h)), base)
            ):
                raise RuntimeError("fixture HWND ownership/title changed")
            self.checked_title = checked_title

        def focused(self):
            return api(w.U, "GetForegroundWindow", w.W.HWND)() == self.h

        def ask_foreground(self):
            self.check()
            return bool(api(w.U, "SetForegroundWindow", w.W.BOOL, w.W.HWND)(self.h))

        def action(self, way, run_id):
            pt = w.pack_pt(
                w.px(76 if way == "start" else 204, self.dpi), w.px(36, self.dpi)
            )
            self.post(0x200, 0, pt)
            time.sleep(0.065)
            down = w.qpc()
            self.post(0x201, 1, pt)
            time.sleep(0.050)
            up = w.qpc()
            self.post(0x202, 0, pt)
            return {
                "way": way,
                "run_id": run_id,
                "before_down": down,
                "before_up": up,
                "after_up": w.qpc(),
            }

    return AnimationWindow()


def trial(a, w, folder, mode, req, grid, count, purpose, repeat):
    exe = (getattr(a, mode + "_exe") or a.bin / EXES[mode]).resolve(strict=True)
    dll = (
        (a.bridge_dll or a.bin / "rune_bridge.dll").resolve()
        if mode == "bridge"
        else None
    )
    if dll and not dll.is_file():
        raise FileNotFoundError(dll)
    skia = (exe.parent / "sk4d.dll").resolve(strict=True) if mode == "fmx_skia" else None
    folder.mkdir()
    trace = folder / "app.csv"
    command = ["--" + req, "--count", str(count), "--trace", str(trace.resolve())]
    if grid != 20:
        # Legacy executables did not accept --grid, but correctly default to 20.
        command += ["--grid", str(grid)]
    if dll:
        command += ["--bridge-dll", str(dll)]
    d = {
        "purpose": purpose,
        "desktop": a.desktop,
        "repeat": repeat,
        "mode": mode,
        "requested": req,
        "grid": grid,
        "total": grid * grid,
        "count": count,
        "qpc_frequency": w.F,
        "budget_ms": a.budget_ms,
        "run_id": 2 if purpose == "timing" else 1,
        "clicks": [],
        "captures": [],
        "memory": [],
        "idle": {},
        "foreground": [],
        "gpu_samples": [w.gpu_load()],
        "host_cpu_samples": [w.idle_host_sample()],
        "exe": str(exe),
        "exe_sha256": w.filehash(exe),
        "bridge_dll_sha256": w.filehash(dll) if dll else None,
        "skia_dll_sha256": w.filehash(skia) if skia else None,
        "command": [str(exe), *command],
        "host": {
            "name": os.environ.get("COMPUTERNAME"),
            "windows_build": sys.getwindowsversion().build,
            "logical_cpus": os.cpu_count(),
        },
        "harness_sha256": {
            n: hashlib.sha256((HERE / n).read_bytes()).hexdigest() for n in CORE
        },
        "shared_driver_sha256": {
            p.name: w.filehash(p)
            for p in (
                PROJECT / "benchmarks/rune-compare/win_driver.py",
                PROJECT / "benchmarks/rune-compare/analysis_core.py",
                PROJECT / "tests/acceptance/native_gui_probe.py",
                PROJECT / "tests/acceptance/isolated_win32.py",
                PROJECT / "tests/acceptance/visual_probe.py",
            )
        },
        "foreground_requested": a.foreground,
    }
    observer = None
    if purpose == "witness" and a.capture_dll:
        from visible_witness import WindowPixels

        observer = WindowPixels(a.capture_dll, a.require_focus)
    ctx = (w.Current if a.desktop == "visible" else w.TestDesktop)()
    with ctx as desk:
        before = {
            k: os.environ.get(k)
            for k in (
                "RUNE_BRIDGE_LIB_PATH",
                "RUNE_COMPARE_CAPTURE_DAMAGE",
                "RUNE_COMPARE_TRACE",
                "RUNE_COMPARE_RENDERER",
            )
        }
        try:
            if dll:
                os.environ["RUNE_BRIDGE_LIB_PATH"] = str(dll)
            for k in (
                "RUNE_COMPARE_CAPTURE_DAMAGE",
                "RUNE_COMPARE_TRACE",
                "RUNE_COMPARE_RENDERER",
            ):
                os.environ.pop(k, None)
            d["launch_tick"] = w.qpc()
            p = desk.spawn(exe, command, exe.parent)
            d["pid"] = p.pid
        finally:
            for k, v in before.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        target = None
        watch = None
        stop = threading.Event()
        images = []
        try:
            target = make_target(w, desk, p, TITLES[mode], a.gui_timeout)
            d["hwnd_ready_tick"] = w.qpc()
            d["hwnd"] = int(getattr(target.h, "value", target.h))
            d["client"] = list(target.size())
            d["dpi"] = target.dpi
            d["per_monitor_v2"] = target.per_monitor_v2
            if tuple(d["client"]) != tuple(w.px(n, target.dpi) for n in (960, 600)):
                raise RuntimeError("incorrect initial client size/DPI")
            if a.desktop == "visible" and a.foreground:
                d["foreground_granted_on_request"] = (
                    target.focused() or target.ask_foreground()
                )
            time.sleep(a.settle)
            modules = w.get_modules(p)
            loaded = [
                m
                for m in modules
                if "bridge" in m.name.casefold()
                and m.suffix.lower() == ".dll"
                and (
                    m.name.lower()
                    in (
                        "rune_bridge.dll",
                        "rune_compare_bridge.dll",
                        "rune_stress_bridge.dll",
                        "rune_animation_bridge.dll",
                    )
                    or dll
                    and m.name.casefold() == dll.name.casefold()
                )
            ]
            d["modules"] = [{"name": str(m), "sha256": w.filehash(m)} for m in loaded]
            d["modules_valid"] = (
                bool(len(loaded) == 1 and loaded[0].samefile(dll))
                if dll
                else not loaded
            )

            skia_loaded = [m for m in modules if m.name.casefold() == "sk4d.dll"]
            d["skia_modules"] = [{"name": str(m), "sha256": w.filehash(m)} for m in skia_loaded]
            d["modules_valid"] &= (
                len(skia_loaded) == 1 and skia_loaded[0].samefile(skia)
                and d["skia_modules"][0]["sha256"] == d["skia_dll_sha256"]
                if skia else not skia_loaded
            )

            def snapshot():
                d["memory"].append(w.snap(p))
                if a.desktop == "visible":
                    read_begin = w.qpc()
                    v = target.visibility()
                    v["title"] = target.checked_title
                    v["title_read_begin"] = read_begin
                    v["owned"] = target.focused()
                    d["foreground"].append(v)

            def monitoring():
                prev = target.win.set_dpi(w.C.c_void_p(-4))
                try:
                    while not stop.wait(0.200):
                        snapshot()
                except (RuntimeError, OSError, ValueError) as exc:
                    d["monitoring_error"] = f"{type(exc).__name__}: {exc}"
                finally:
                    if prev:
                        target.win.set_dpi(prev)

            def action(way, r):
                q = target.action(way, r)
                d["clicks"].append(q)
                # The Stop event can be delayed; WM_CLOSE must not implement it for us.
                # Wait outside the measured interval and never post a duplicate click.
                if way == "stop" or purpose == "timing":
                    wanted = "idle" if way == "stop" else "running"
                    limit = time.monotonic() + a.gui_timeout
                    while time.monotonic() < limit:
                        target.check()
                        if wanted in (
                            s.strip().lower() for s in target.checked_title.split("|")
                        ):
                            q["observed_" + wanted + "_tick"] = w.qpc()
                            break
                        time.sleep(0.025)
                    else:
                        raise TimeoutError(
                            "posted "
                            + way
                            + " received no "
                            + wanted
                            + " state in owned HWND"
                        )
                return q["after_up"]

            def picture(stage, min_source=0):
                t, e, img = (
                    observer.capture(w, target, min_source)
                    if observer is not None
                    else capture(w, target)
                )
                name = f"view-{len(images):02}.png"
                images.append((name, img))
                d["captures"].append(
                    {"name": name, "begin": t, "end": e, "stage": stage}
                )

            if purpose == "witness":
                picture("initial")
                base = action("start", 1)
                for offset in (
                    0.012,
                    0.035,
                    0.07,
                    0.13,
                    0.25,
                    0.46,
                    0.60,
                    0.77,
                    0.89,
                    0.94,
                    0.96,
                    0.978,
                    0.993,
                    1.013,
                    1.033,
                    1.055,
                    1.085,
                    1.18,
                    1.29,
                    1.48,
                    1.59,
                    1.78,
                    1.89,
                    1.98,
                    2.14,
                    2.28,
                    2.52,
                    2.8,
                    2.92,
                    2.955,
                    2.98,
                    3.00,
                    3.025,
                    3.055,
                    3.10,
                    3.16,
                    3.47,
                    3.76,
                ):
                    w.wait_until(base + int(offset * w.F))
                    picture("moving")
                stop_posted = action("stop", 1)
                time.sleep(0.35)
                picture("stopped", stop_posted)
                time.sleep(0.35)
                picture("stopped", stop_posted)
            else:
                watch = threading.Thread(target=monitoring, daemon=True)
                watch.start()

                def idle(name):
                    s0 = w.snap(p)
                    d["memory"].append(s0)
                    time.sleep(a.idle)
                    s1 = w.snap(p)
                    d["memory"].append(s1)
                    d["idle"][name] = [s0["tick"], s1["tick"]]

                idle("before")
                action("start", 1)
                time.sleep(a.warmup)
                action("stop", 1)
                time.sleep(a.settle)
                action("start", 2)
                time.sleep(a.lead)
                snap1 = w.snap(p)
                d["memory"].append(snap1)
                w.wait_until(snap1["tick"] + round(a.seconds * w.F))
                snap2 = w.snap(p)
                d["memory"].append(snap2)
                d["measurement"] = [snap1["tick"], snap2["tick"]]
                action("stop", 2)
                time.sleep(a.settle)
                idle("after")
            d["last_title"] = target.win.title(target.h)
        finally:
            stop.set()
            if watch:
                watch.join(3)
            if p.poll() is None and target and target.win.owner(target.h) == p.pid:
                try:
                    d["close_post_tick"] = w.qpc()
                    target.post(0x10, 0, 0)
                    p.wait(12)
                except (RuntimeError, OSError, subprocess.TimeoutExpired):
                    pass
            if p.poll() is None:
                p.kill()
                p.wait(4)
                d["fixture_terminated"] = True
            d["exit_code"] = p.poll()
            p.close()
            if target:
                target.win.set_dpi(target.dpi_context)
            d["host_cpu_samples"].append(w.idle_host_sample())
            d["gpu_samples"].append(w.gpu_load())
            for name, img in images:
                img.save(folder / name)
            if observer is not None:
                try:
                    write_new(folder / "wgc.json", observer.evidence())
                finally:
                    observer.close()
            write_new(folder / "driver.json", d)
    result = offline(folder)
    write_new(folder / "report.json", result)
    return result



def isolated_witness(a, folder, mode, req, grid, count, purpose, repeat):
    # Graphics Capture/WinRT teardown can leave process-global native state.
    # Each WGC witness gets its very own Python/COM lifetime in addition to
    # the already independent application process; timing never loads WGC.
    payload = {"args": {k: str(v) if isinstance(v, Path) else v for k, v in vars(a).items()},
               "trial": [str(folder), mode, req, grid, count, purpose, repeat]}
    worker = subprocess.run([sys.executable, "-B", str(Path(__file__).resolve()), "_witness_worker"],
                            input=json.dumps(payload), text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, encoding="utf-8", errors="replace")
    if worker.returncode:
        raise RuntimeError("isolated WGC witness failed: " + (worker.stderr.strip() or worker.stdout.strip() or str(worker.returncode))[-2000:])
    return json.loads((folder / "report.json").read_text(encoding="utf-8"))


def witness_worker():
    payload = json.load(sys.stdin)
    opts = payload["args"]
    for key in ("bin", "out", "bridge_dll", "capture_dll", *(m + "_exe" for m in EXES)):
        if opts.get(key) is not None:
            opts[key] = Path(opts[key])
    folder, mode, req, grid, count, purpose, repeat = payload["trial"]
    if purpose != "witness" or not opts.get("capture_dll"):
        raise ValueError("worker is exclusively for WGC witnesses")
    trial(argparse.Namespace(**opts), import_driver(), Path(folder), mode, req, grid, count, purpose, repeat)
    return 0

def aggregate(rows, expected_modes=None):
    rows = list(rows)
    required = tuple(EXES) if (expected_modes and "fmx_skia" in expected_modes) or any(q["mode"] == "fmx_skia" for q in rows) else BASE_MODES
    groups = {}
    for q in rows:
        grid, _total = shape(q)
        rec = groups.setdefault(
            (q["requested"], grid, checked_count(q["count"], grid)), {}
        )
        rec.setdefault(q["mode"], []).append(q)
    out = {}
    for key, modes in groups.items():
        cohort = {}
        adapters = set()
        dimensions = set()
        series = set()
        blends = []
        periods_ms = []
        suite_ids = set()
        observers = set()
        qualified = set()
        all_forms = all(m in modes for m in required)
        for m in required:
            cases = modes.get(m, [])
            witness = [
                q
                for q in cases
                if q.get("purpose") == "witness"
                and q.get("visual_and_protocol_ok")
                and q.get("motion_fully_observed")
                and q.get("button_lifecycle_proven")
                and good_sha(q.get("suite_identity"))
                and q.get("models_with_observed_terminal")
                and (q.get("visible_observer") or {}).get("eligible") is True
                and good_sha((q.get("visible_observer") or {}).get("identity"))
            ]
            timed = [q for q in cases if q.get("purpose") == "timing"]
            accepted = []
            for q in timed:

                def sig(it):
                    return (
                        shape(it),
                        it.get("suite_identity"),
                        it.get("exe_sha256"),
                        it.get("bridge_dll_sha256"),
                        it.get("skia_dll_sha256"),
                        it.get("client"),
                        it.get("dpi"),
                        tuple(it.get("actual_backend") or []),
                    )

                links = [w for w in witness if sig(w) == sig(q)]
                if (
                    q.get("performance_environment_ok")
                    and good_sha(q.get("suite_identity"))
                    and good_sha(q.get("exe_sha256"))
                    and (m != "bridge" or good_sha(q.get("bridge_dll_sha256")))
                    and (m != "fmx_skia" or good_sha(q.get("skia_dll_sha256")))
                    and links
                ):
                    observers.update(v["visible_observer"]["identity"] for v in links)
                    suite_ids.add(q["suite_identity"])
                    periods_ms.append((q.get("actual_leg_period_ms") or {}).get("p50"))
                    accepted.append(q)
                    blends.append(
                        set.intersection(
                            *(set(w["models_with_observed_terminal"]) for w in links)
                        )
                    )
            for q in accepted:
                cls, api, adapter = q["actual_backend"]
                adapters.add(adapter_cohort(cls, api, adapter))
                dimensions.add((tuple(q["client"]), q["dpi"]))
                series.add(tuple(q["series"]))
            signatures = {
                (q.get("exe_sha256"), q.get("bridge_dll_sha256"), q.get("skia_dll_sha256")) for q in timed
            }
            if (
                len(accepted) == len(timed) >= 3
                and len(signatures) == 1
                and all(q.get("exe_sha256") for q in timed)
                and len({q["repeat"] for q in timed}) == len(timed)
                and all(good_sha(q.get("process_identity")) for q in timed)
                and len({q["process_identity"] for q in timed}) == len(timed)
            ):
                qualified.add(m)
            cohort[m] = {
                "witnesses_passed": len(witness),
                "timing_trials": len(timed),
                "qualified_timings": len(accepted),
                "stage": ("painted" if m in ("fmx", "fmx_skia") else "encoded"),
                "completed_rates_hz_per_process": [
                    q.get("completed_stage_fps") for q in timed
                ],
            }
        valid_periods = [
            v for v in periods_ms if isinstance(v, (int, float)) and math.isfinite(v)
        ]
        matched_speed = (
            bool(valid_periods)
            and len(valid_periods) == len(periods_ms)
            and min(valid_periods) >= 970
            and max(valid_periods) <= 1050
            and max(valid_periods) - min(valid_periods) <= 30
        )
        req, grid, count = key
        group_key = f"{req}-{count}" if grid == 20 else f"{req}-g{grid}-n{count}"
        out[group_key] = {
            "grid": grid,
            "total": grid * grid,
            "count": count,
            "matched_motion_speed": matched_speed,
            "observed_median_leg_range_ms": [min(valid_periods), max(valid_periods)]
            if valid_periods
            else None,
            "comparison_condition_matched": all_forms
            and matched_speed
            and len(qualified) == len(required)
            and bool(blends and set.intersection(*blends))
            and len(dimensions)
            == len(adapters)
            == len(series)
            == len(suite_ids)
            == len(observers)
            == 1
            and len({cohort[m]["timing_trials"] for m in required}) == 1,
            "same_verified_pixel_compositing": sorted(set.intersection(*blends))
            if blends
            else [],
            "actual_class_adapters": sorted(adapters),
            "suite_identities": sorted(suite_ids),
            "visible_observer_identities": sorted(observers),
            "modes": cohort,
            "display_ranking": None,
        }
        group = out[group_key]
        group["three_way_condition_matched"] = len(required) == 3 and group["comparison_condition_matched"]
        group["four_way_condition_matched"] = len(required) == 4 and group["comparison_condition_matched"]
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="cmd", required=True)
    rep = subs.add_parser("report")
    rep.add_argument("folder", type=Path)
    rep.add_argument("--out", type=Path)
    q = subs.add_parser("run")
    q.add_argument("--bin", type=Path, required=True)
    q.add_argument("--out", type=Path, required=True)
    q.add_argument("--bridge-dll", type=Path)
    q.add_argument(
        "--require-focus",
        action="store_true",
        help="also abort functional capture if focus is not granted; ranking always requires focus",
    )
    q.add_argument(
        "--capture-dll",
        type=Path,
        help="absolute WGC observer for separate visible witness(es); NEVER loaded for timing",
    )
    for m in EXES:
        flags = ["--" + m + "-exe"]
        if m == "fmx_skia":
            flags.append("--fmx-skia-exe")
        q.add_argument(*flags, type=Path)
    q.add_argument("--modes", nargs="+", choices=list(EXES), default=list(BASE_MODES))
    q.add_argument(
        "--backends", nargs="+", choices=["cpu", "gpu", "auto"], default=["cpu", "gpu"]
    )
    q.add_argument(
        "--grid",
        "--grids",
        dest="grids",
        nargs="+",
        type=int,
        default=[20],
        help="grid side length(s) 20..160; does not change window size",
    )
    q.add_argument(
        "--count",
        "--counts",
        dest="counts",
        nargs="+",
        help="active counts: M, P%%, G:M or G:P%%; default all objects per selected grid",
    )
    q.add_argument("--purpose", choices=["both", "timing", "witness"], default="both")
    q.add_argument("--desktop", choices=["visible", "private"], default="visible")
    q.add_argument(
        "--foreground",
        action="store_true",
        help="request foreground ONCE for each own window (no desktop-wide mouse/keyboard, no reclaim after user moves focus)",
    )
    q.add_argument(
        "--require-comparable",
        action="store_true",
        help="exit 2 unless every required-mode group meets full comparison criteria",
    )
    q.add_argument("--repeats", type=int, default=3)
    q.add_argument("--seconds", type=float, default=8)
    q.add_argument("--warmup", type=float, default=2.6)
    q.add_argument("--lead", type=float, default=0.4)
    q.add_argument("--idle", type=float, default=1.5)
    q.add_argument("--settle", type=float, default=1.6)
    q.add_argument(
        "--gui-timeout",
        type=float,
        default=90,
        help="bounded wait for window/real state transition outside timing",
    )
    q.add_argument("--budget-ms", type=float, default=1000 / 60)
    q.add_argument("--seed", type=int, default=38601)
    a = parser.parse_args()
    if a.cmd == "report":
        res = offline(a.folder)
        if a.out:
            write_new(a.out, res)
        else:
            print(json.dumps(res, ensure_ascii=False, indent=2, allow_nan=False))
        return 0 if res.get("visual_and_protocol_ok", res.get("stage_ok")) else 2
    if a.capture_dll and (
        not a.capture_dll.is_absolute()
        or not a.capture_dll.is_file()
        or a.desktop != "visible"
        or not a.foreground
    ):
        parser.error(
            "--capture-dll requires absolute existing helper, --desktop visible --foreground"
        )
    if a.require_comparable and (a.purpose != "both" or not a.capture_dll):
        parser.error(
            "--require-comparable requires --purpose both plus the window-only --capture-dll"
        )
    if a.foreground and a.desktop != "visible":
        parser.error("--foreground requires --desktop visible")
    for flag in (
        "seconds",
        "warmup",
        "lead",
        "idle",
        "settle",
        "budget_ms",
        "gui_timeout",
    ):
        if not math.isfinite(getattr(a, flag)) or getattr(a, flag) <= 0:
            parser.error(flag + " must be finite and positive")
    if a.seconds < 3 or a.warmup < 2 or a.repeats < 1:
        parser.error("--seconds>=3, --warmup>=2, --repeats>=1")
    try:
        selected = cases(a.grids, a.counts)
    except ValueError as exc:
        parser.error(str(exc))
    if a.purpose != "timing" and any(grid != 20 for grid, _ in selected):
        import importlib.util

        if importlib.util.find_spec("numpy") is None:
            parser.error("dense visual witness requires NumPy")
    if any(len(v) != len(set(v)) for v in (a.modes, a.backends)):
        parser.error("duplicate selection")
    w = import_driver()
    a.out = a.out.resolve()
    a.out.mkdir(parents=True, exist_ok=False)
    order = [(m, r, g, c) for m in a.modes for r in a.backends for g, c in selected]
    random.Random(a.seed).shuffle(order)
    schedule = []
    if a.purpose != "timing":
        schedule += [(m, r, g, c, "witness", 1) for m, r, g, c in order]
    if a.purpose != "witness":
        for i in range(a.repeats):
            k = i % len(order)
            cycle = order[k:] + order[:k]
            if i % 2:
                cycle.reverse()
            schedule.extend((m, r, g, c, "timing", i + 1) for m, r, g, c in cycle)
    write_new(
        a.out / "plan.json",
        {
            "schedule": schedule,
            "seed": a.seed,
            "os_input": "posted to verified owned HWND only; no globally addressed messages",
            "physical_presentation_measured": False,
        },
    )
    records = []
    for num, (m, r, g, c, p, k) in enumerate(schedule, 1):
        f = a.out / f"{num:03}-{p}-{m}-{r}-g{g}-n{c}-r{k}"
        try:
            if (a.out / "STOP_AFTER_TRIAL").is_file():
                raise RuntimeError(
                    "not launched: graceful stop file found at trial boundary"
                )
            rep = isolated_witness(a, f, m, r, g, c, p, k) if p == "witness" and a.capture_dll else trial(a, w, f, m, r, g, c, p, k)
            d = json.loads((f / "driver.json").read_text(encoding="utf-8"))
            one = {
                key: rep.get(key)
                for key in (
                    "stage_ok",
                    "actual_backend",
                    "visual_and_protocol_ok",
                    "motion_fully_observed",
                    "models_passing_every_image",
                    "models_with_observed_terminal",
                    "button_lifecycle_proven",
                    "visible_observer",
                    "performance_environment_ok",
                    "completed_stage_fps",
                    "actual_leg_period_ms",
                )
            }
            one["suite_identity"] = suite_identity(d)
            one["process_identity"] = process_identity(d)
            one.update(
                {
                    key: d.get(key)
                    for key in ("exe_sha256", "bridge_dll_sha256", "skia_dll_sha256", "dpi", "client")
                }
            )
        except (
            RuntimeError,
            OSError,
            ValueError,
            TypeError,
            KeyError,
            subprocess.SubprocessError,
        ) as err:
            one = {"error": f"{type(err).__name__}: {err}"}
        one.update(
            mode=m,
            requested=r,
            count=c,
            grid=g,
            total=g * g,
            purpose=p,
            repeat=k,
            folder=f.name,
            series=[a.seconds, a.warmup, a.lead, a.budget_ms, a.settle, a.idle],
        )
        records.append(one)
        print(
            f.name,
            one.get(
                "error",
                one.get("stage_ok")
                if p == "timing"
                else one.get("visual_and_protocol_ok"),
            ),
            flush=True,
        )
    groups = aggregate(records, a.modes)
    write_new(a.out / "matrix.json", {"trials": records, "groups": groups})
    if a.require_comparable and not all(
        item["comparison_condition_matched"] for item in groups.values()
    ):
        return 2
    return (
        0
        if all(
            q.get("stage_ok")
            if q["purpose"] == "timing"
            else q.get("visual_and_protocol_ok")
            for q in records
        )
        else 2
    )


if __name__ == "__main__":
    raise SystemExit(witness_worker() if sys.argv[1:] == ["_witness_worker"] else main())
