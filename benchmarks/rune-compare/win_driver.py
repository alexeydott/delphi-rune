"""Win64 fixture driver. Targets only the newly launched PID and exact titled HWND."""

import csv
import ctypes as C
import hashlib
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from ctypes import wintypes as W
from pathlib import Path

from isolated_win32 import TestDesktop, api, check_os
from native_gui_probe import WindowSystem, pack_pt

from analysis_core import pack_screen

U = C.WinDLL("user32", use_last_error=True)
K = C.WinDLL("kernel32", use_last_error=True)
qcount = api(K, "QueryPerformanceCounter", W.BOOL, C.POINTER(C.c_longlong))
qfreq = api(K, "QueryPerformanceFrequency", W.BOOL, C.POINTER(C.c_longlong))


def qpc(fn=qcount):
    t = C.c_longlong()
    check_os(fn(C.byref(t)), fn.__name__)
    return t.value


F = qpc(qfreq)
cts = api(U, "ClientToScreen", W.BOOL, W.HWND, C.POINTER(W.POINT))


class VisibleChild:
    # First ShowWindow must not activate; no real user input, focus or z-order changes from the controller.
    def __init__(self, exe, args, cwd):
        si = subprocess.STARTUPINFO()
        si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        si.wShowWindow = 4  # SW_SHOWNOACTIVATE
        self.proc = subprocess.Popen(
            [str(exe), *args],
            cwd=str(cwd),
            startupinfo=si,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        self.pid = self.proc.pid
        self.handle = api(K, "OpenProcess", W.HANDLE, W.DWORD, W.BOOL, W.DWORD)(
            0x0410, False, self.pid
        )
        if not self.handle:
            self.proc.terminate()
            self.proc.wait(timeout=5)
            check_os(False, "OpenProcess own child for telemetry")

    def poll(self):
        return self.proc.poll()

    def wait(self, n):
        return self.proc.wait(timeout=n)

    def kill(self):
        self.proc.kill()

    def close(self):
        if self.handle:
            api(K, "CloseHandle", W.BOOL, W.HANDLE)(self.handle)
            self.handle = None


class Current:
    """Borrow current desktop. No SwitchDesktop, SetCursorPos, focus or foreground operations."""

    def __init__(self):
        self.name = None
        self.kernel = K

    def __enter__(self):
        tid = api(K, "GetCurrentThreadId", W.DWORD)()
        self.handle = api(U, "GetThreadDesktop", W.HANDLE, W.DWORD)(tid)
        check_os(self.handle, "GetThreadDesktop")
        return self

    def spawn(self, exe, args, cwd):
        return VisibleChild(exe, args, cwd)

    def __exit__(self, *_):
        pass


class Mem(C.Structure):
    _fields_ = [("cb", W.DWORD), ("faults", W.DWORD)] + [
        (s, C.c_size_t)
        for s in (
            "peak_ws",
            "ws",
            "quota_peak_paged",
            "quota_paged",
            "quota_peak_nonpaged",
            "quota_nonpaged",
            "pagefile",
            "peak_pagefile",
            "private",
        )
    ]


getmem = api(K, "K32GetProcessMemoryInfo", W.BOOL, W.HANDLE, C.POINTER(Mem), W.DWORD)
times = api(K, "GetProcessTimes", W.BOOL, W.HANDLE, *([C.POINTER(W.FILETIME)] * 4))
mods = api(
    K,
    "K32EnumProcessModulesEx",
    W.BOOL,
    W.HANDLE,
    C.POINTER(W.HMODULE),
    W.DWORD,
    C.POINTER(W.DWORD),
    W.DWORD,
)
modname = api(
    K, "K32GetModuleFileNameExW", W.DWORD, W.HANDLE, W.HMODULE, W.LPWSTR, W.DWORD
)
system_times = api(K, "GetSystemTimes", W.BOOL, *([C.POINTER(W.FILETIME)] * 3))


def os_cpu():
    v = [W.FILETIME() for _ in range(3)]
    check_os(system_times(*(C.byref(t) for t in v)), "GetSystemTimes")
    return [int((t.dwHighDateTime << 32) | t.dwLowDateTime) for t in v]


def idle_host_sample():
    a = os_cpu()
    time.sleep(0.35)
    b = os_cpu()
    den = (b[1] - a[1]) + (b[2] - a[2])
    return None if den <= 0 else 100 * (1 - (b[0] - a[0]) / den)


process_cycles = api(
    K, "QueryProcessCycleTime", W.BOOL, W.HANDLE, C.POINTER(C.c_ulonglong)
)


def snap(p):
    ts = [W.FILETIME() for _ in range(4)]
    m = Mem(C.sizeof(Mem))
    check_os(times(p.handle, *(C.byref(t) for t in ts)), "GetProcessTimes")
    check_os(getmem(p.handle, C.byref(m), m.cb), "GetProcessMemoryInfo")
    cpu = sum((t.dwHighDateTime << 32) | t.dwLowDateTime for t in ts[2:])
    cycles = C.c_ulonglong()
    check_os(
        process_cycles(p.handle, C.byref(cycles)),
        "QueryProcessCycleTime for owned fixture",
    )
    return {
        "tick": qpc(),
        "os_cpu": os_cpu(),
        "cpu_100ns": cpu,
        "process_cycles": cycles.value,
        "private": m.private,
        "working_set": m.ws,
        "peak_working_set": m.peak_ws,
    }


def get_modules(p):
    cap = 1024
    while cap <= 65536:
        a = (W.HMODULE * cap)()
        needed = W.DWORD()
        check_os(
            mods(p.handle, a, C.sizeof(a), C.byref(needed), 3), "EnumProcessModulesEx"
        )
        if needed.value <= C.sizeof(a):
            break
        cap = (needed.value + C.sizeof(W.HMODULE) - 1) // C.sizeof(W.HMODULE) + 128
    else:
        raise RuntimeError("implausible module list")
    result = []
    for h in a[: needed.value // C.sizeof(W.HMODULE)]:
        path = C.create_unicode_buffer(32768)
        check_os(modname(p.handle, h, path, len(path)), "GetModuleFileNameExW")
        result.append(Path(path.value))
    return result


def filehash(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def gpu_load():
    path = shutil.which("nvidia-smi")
    if not path:
        return {"tick": qpc(), "adapters": [], "note": "nvidia-smi unavailable"}
    try:
        fields = "index,name,driver_version,utilization.gpu,memory.used"
        r = subprocess.run(
            [path, "--query-gpu=" + fields, "--format=csv,noheader,nounits"],
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            check=True,
            timeout=4,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        return {
            "tick": qpc(),
            "adapters": [
                {
                    "index": int(i),
                    "name": n.strip(),
                    "driver": v.strip(),
                    "gpu_util_pct": float(u) if u.strip().isdigit() else None,
                    "vram_mib": m.strip(),
                }
                for i, n, v, u, m in csv.reader(r.stdout.splitlines())
            ],
        }
    except (ValueError, subprocess.SubprocessError, OSError) as exc:
        return {"tick": qpc(), "adapters": [], "note": str(exc)}


def wait_until(t):
    while True:
        remain = (t - qpc()) / F
        if remain <= 0:
            return
        time.sleep(remain)


def px(n, dpi):
    return round(n * dpi / 96)


def require_per_monitor_v2(hwnd):
    context = api(U, "GetWindowDpiAwarenessContext", C.c_void_p, W.HWND)(hwnd)
    equal = api(U, "AreDpiAwarenessContextsEqual", W.BOOL, C.c_void_p, C.c_void_p)
    if not context or not equal(context, C.c_void_p(-4)):
        raise RuntimeError("fixture window is not PerMonitorV2 DPI aware")
    return True


class Target:
    def __init__(self, desk, process, title):
        self.p = process
        self.win = WindowSystem(desk)
        self.dpi_context = self.win.set_dpi(C.c_void_p(-4))
        self.title = title
        if not self.dpi_context:
            raise OSError("per-monitor DPI-aware driver required")
        self.h = None
        end = time.monotonic() + 22
        while time.monotonic() < end:
            if self.p.poll() is not None:
                raise RuntimeError(f"fixture exited {self.p.poll()} before window")
            candidates = [h for h, t in self.win.windows(self.p.pid) if t == title]
            if len(candidates) > 1:
                raise RuntimeError("ambiguous fixture HWND")
            if candidates:
                self.h = candidates[0]
                break
            time.sleep(0.025)
        if not self.h:
            raise RuntimeError("owned exact-title HWND did not appear")
        self.per_monitor_v2 = require_per_monitor_v2(self.h)
        self.dpi = int(self.win.get_dpi(self.h))
        check_os(self.dpi, "window DPI")

    def check(self):
        if (
            self.p.poll() is not None
            or not self.win.is_window(self.h)
            or self.win.owner(self.h) != self.p.pid
            or self.win.title(self.h) != self.title
        ):
            raise RuntimeError("expected fixture HWND/PID/title changed")

    def post(self, msg, wp, lp):
        self.check()
        check_os(self.win.post(self.h, msg, wp, lp), "PostMessageW to owned fixture")

    def size(self):
        self.check()
        r = W.RECT()
        check_os(self.win.get_client(self.h, C.byref(r)), "GetClientRect")
        return r.right - r.left, r.bottom - r.top

    def capture(self, path):
        self.check()
        # PrintWindow is synchronous and may block indefinitely on a failed renderer.
        # A bounded watchdog may terminate only this newly launched, still-owned child, never a PID name search.
        fired = threading.Event()

        def abort():
            if self.p.poll() is None:
                fired.set()
                try:
                    self.p.kill()
                except OSError:
                    pass

        timer = threading.Timer(12, abort)
        timer.daemon = True
        timer.start()
        try:
            self.win.capture(self.h, *self.size()).save(path)
        finally:
            timer.cancel()
            timer.join()
        if fired.is_set():
            raise TimeoutError(
                "owned benchmark window stopped responding to PrintWindow"
            )

    def visibility(self):
        # Nine HWND-only checks, without titles, screenshots or content from other windows.
        self.check()
        w, h = self.size()
        pts = []
        window_at = api(U, "WindowFromPoint", W.HWND, W.POINT)
        root = api(U, "GetAncestor", W.HWND, W.HWND, W.UINT)
        iconic = api(U, "IsIconic", W.BOOL, W.HWND)(self.h)
        for y in (0.05, 0.5, 0.95):
            for x in (0.05, 0.5, 0.95):
                p = W.POINT(round(w * x), round(h * y))
                check_os(cts(self.h, C.byref(p)), "map client for occlusion sample")
                hit = window_at(p)
                pts.append(bool(hit and root(hit, 2) == self.h))
        return {
            "tick": qpc(),
            "minimized": bool(iconic),
            "samples_owned": sum(pts),
            "sample_count": len(pts),
        }

    def click(self, seq, phase, target, hold):
        x, y = px(76, self.dpi), px(36, self.dpi)
        pt = pack_pt(x, y)
        self.check()
        # Stable hover; message coordinates are physical. Semantics are addressed WndProc, not physical hardware.
        self.post(0x200, 0, pt)
        wait_until(target)
        before = qpc()
        self.post(0x201, 1, pt)
        wait_until(before + round(hold * F / 1000))
        up = qpc()
        self.post(0x202, 0, pt)
        return {
            "seq": seq,
            "phase": phase,
            "target": target,
            "before_down": before,
            "before_up": up,
            "after_up": qpc(),
        }

    def wheel(self, delta):
        # A signed series of identical physical wheel detents, not a single nonphysical huge delta.
        # Move and wheel are adjacent in the queue; an inactive desktop may send synthetic leave in between.
        first = None
        for k in range(12):
            x, y = px(465, self.dpi) + (k % 2), px(280, self.dpi)
            pos = W.POINT(x, y)
            check_os(cts(self.h, C.byref(pos)), "ClientToScreen")
            self.post(0x200, 0, pack_pt(x, y))
            ts = qpc()
            if first is None:
                first = ts
            self.post(
                0x20A,
                ((120 if delta > 0 else -120) & 65535) << 16,
                pack_screen(pos.x, pos.y),
            )
            time.sleep(0.075)
        return first

    def resize(self, target):
        cur = self.size()
        r = W.RECT()
        check_os(self.win.get_outer(self.h, C.byref(r)), "GetWindowRect")
        self.check()
        ts = qpc()
        check_os(
            self.win.set_pos(
                self.h,
                None,
                0,
                0,
                target[0] + r.right - r.left - cur[0],
                target[1] + r.bottom - r.top - cur[1],
                0x4016,
            ),
            "SetWindowPos only own fixture",
        )
        return ts


def visual(d, paths, dpi):
    import visual_oracle as oracle

    ims = [oracle.read(p) for p in paths]
    if d["profile"] == "tiles":
        from tile_oracle import check_images

        d["visible_masks"] = check_images(ims, dpi)
        return
    from scroll_images import label_fit

    fit = label_fit(ims[0], dpi)
    checked = [
        oracle.check_pair(a, b, dpi, k)
        for a, b, k in zip(ims, ims[1:], (1, 4, 40, 400))
    ]
    for result in checked:
        pixels = sum(result["changed_pixels"].values())
        result["changed_grid_pixels_at_threshold"] = pixels
        result["changed_grid_fraction_client"] = pixels / (ims[0].width * ims[0].height)
    d["visible_masks"] = {
        "pass_": all(x["pass_"] for x in checked) and fit["pass_"],
        "initial_label_fit": fit,
        "pairs": [
            {k: v for k, v in x.items() if k != "changed_pixels"} for x in checked
        ],
    }


def geometry_witness(paths, dpi, profile):
    # On a taller viewport rows 20 and 21 become visible; on restoration their former strip is below the clipped viewport.
    # Inspect central 16 cells to avoid the scroll bar/decorations. Raster comparisons only within one implementation.
    from PIL import Image

    def ink(p, rows):
        with Image.open(p) as im:
            im = im.convert("RGB")
            out = []
            for row in rows:
                cells = []
                for col in range(2, 18):
                    x = 30 + 44 * col
                    y = 80 + 24 * row
                    box = tuple(px(v, dpi) for v in (x, y, x + 40, y + 20))
                    if box[3] > im.height:
                        cells.append(0)
                        continue
                    if profile == "tiles":
                        cells.append(
                            sum(
                                1
                                for r, g, b in im.crop(box).getdata()
                                if (r, g, b) in ((41, 69, 98), (57, 81, 108))
                            )
                        )
                    else:
                        cells.append(
                            sum(
                                1
                                for r, g, b in im.crop(box).getdata()
                                if min(r, g, b) > 135
                            )
                        )
                out.append(sum(v > 3 for v in cells))
            return out

    before = ink(paths[0], [19, 20, 21])
    large = ink(paths[1], [19, 20, 21])
    restored = ink(paths[2], [19, 20, 21])
    return {
        "pass_": before[0] >= 15
        and before[1:] == [0, 0]
        and min(large) >= 15
        and restored == before,
        "witness": "bright glyph cells in 16 middle columns of visible rows 19,20,21; verifies vertical anchoring",
        "before": before,
        "large": large,
        "restored": restored,
    }


def trial(args, mode, requested, number, folder, exe, dll, profile):
    folder.mkdir()
    trace = (folder / "app.csv").resolve()
    cli = [] if mode == "rune" else ["--" + mode]
    if requested != "default":
        cli += ["--" + requested]
    cli += ["--profile", profile, "--trace", str(trace)]
    if mode == "fmx" and args.posted_wheel:
        cli += ["--posted-wheel"]
    if mode == "bridge":
        cli += ["--bridge-dll", str(dll)]
    title = "Rune Compare - " + {"rune": "Rune", "bridge": "Bridge", "fmx": "FMX"}[mode]
    d = {
        "mode": mode,
        "profile": profile,
        "requested": requested,
        "trial": number,
        "desktop": args.desktop,
        "qpc_frequency": F,
        "steps": [],
        "resources": {},
        "interactions": [],
        "period_ms": args.period_ms,
        "budget_ms": args.budget_ms,
        "hold_ms": args.hold_ms,
        "scroll_input": "12 signed detents at 75ms, first detent to evidenced endpoint",
        "exe": str(exe),
        "exe_sha256": filehash(exe),
        "gpu_samples": [gpu_load()],
        "command": [str(exe), *cli],
    }
    font = exe.parent / "Inter-Regular.ttf"
    d["font_sha256"] = filehash(font) if font.exists() else None
    d["host"] = {
        "computer": os.environ.get("COMPUTERNAME"),
        "logical_processors": os.cpu_count(),
        "os": sys.getwindowsversion().build,
        "python": sys.version.split()[0],
    }
    d["host_cpu_samples"] = [idle_host_sample()]
    ctx = (TestDesktop if args.desktop == "private" else Current)()
    with ctx as desk:
        d["launch_tick"] = qpc()
        p = desk.spawn(exe, cli, exe.parent)
        d["pid"] = p.pid
        t = None
        sampler = None
        stop = threading.Event()
        d["memory_samples"] = []

        def sample_memory():
            while not stop.wait(0.200):
                try:
                    d["memory_samples"].append(snap(p))
                except OSError as exc:
                    d["memory_sampling_error"] = str(exc)
                    return

        try:
            t = Target(desk, p, title)
            d["ready_hwnd_tick"] = qpc()
            initial = t.size()
            dpi = t.dpi
            d["geometry"] = {"initial_px": initial, "dpi": dpi, "per_monitor_v2": t.per_monitor_v2}
            expected = tuple(px(x, dpi) for x in (960, 600))
            if initial != expected:
                raise ValueError(f"initial client {initial} vs {expected} at {dpi} DPI")
            time.sleep(args.startup_ms / 1000)
            seq = 0
            paths = [folder / "witness-0.png"]
            t.capture(paths[0])

            def step(phase, at):
                nonlocal seq
                seq += 1
                d["steps"].append(
                    t.click(
                        seq,
                        phase,
                        at,
                        args.hold_ms if phase == "measured" else max(45, args.hold_ms),
                    )
                )

            d["witness_snapshot_ticks"] = {}
            for i in range(1, 5):
                step("witness", qpc() + round(0.07 * F))
                time.sleep(args.settle_ms / 1000)
                path = folder / f"witness-{i}.png"
                paths.append(path)
                d["witness_snapshot_ticks"][str(i)] = qpc()
                t.capture(path)
            visual(d, paths, dpi)
            listmod = get_modules(p)
            active = [
                m
                for m in listmod
                if m.name.lower() in ("rune_bridge.dll", "rune_compare_bridge.dll", "rune_stress_bridge.dll")
                or dll
                and m.name.lower() == dll.name.lower()
            ]
            d["bridge_modules"] = [
                {"path": str(q), "sha256": filehash(q)} for q in active
            ]
            d["modules_valid"] = (
                (len(active) == 1 and active[0].samefile(dll))
                if mode == "bridge"
                else not active
            )
            sampler = threading.Thread(target=sample_memory, daemon=True)
            sampler.start()
            d["visibility"] = []
            if args.desktop == "visible":
                d["visibility"].append(t.visibility())
            for phase, cycles in (
                ("warmup", args.warmup_cycles),
                ("measured", args.cycles),
            ):
                start = snap(p)
                base = qpc() + round(0.07 * F)
                period = round(
                    (
                        args.period_ms
                        if phase == "measured"
                        else max(125, args.period_ms)
                    )
                    * F
                    / 1000
                )
                for i in range(4 * cycles):
                    step(phase, base + i * period)
                wait_until(base + 4 * cycles * period)
                finish = snap(p)
                d["resources"][phase] = [start, finish]
                time.sleep(args.settle_ms / 1000)
            if args.desktop == "visible":
                d["visibility"].append(t.visibility())
            idle = snap(p)
            time.sleep(args.idle_ms / 1000)
            d["resources"]["idle"] = [idle, snap(p)]
            rep = args.interaction_repeats
            for kind in ("scroll", "resize"):
                start = snap(p)
                records = []
                for i in range(2 * rep):
                    alt = i % 2 == 0
                    if kind == "scroll":
                        target = (480 if profile == "tiles" else 476) if alt else 0
                        ts = t.wheel(-120 * 50 if alt else 120 * 50)
                    else:
                        target = [
                            px(v, dpi) for v in ((1040, 660) if alt else (960, 600))
                        ]
                        ts = t.resize(target)
                    time.sleep(args.interaction_ms / 1000)
                    records.append(
                        {
                            "kind": kind,
                            "start": ts,
                            "settled_by": qpc(),
                            "target": target,
                            "observed_client_px": t.size(),
                        }
                    )
                d["resources"][kind] = [start, snap(p)]
                d["interactions"] += records
            # Pixel evidence after settled independent interactions (outside resource/timing windows).
            from scroll_images import check as check_scroll_images
            from scroll_images import top_values

            if profile == "tiles":
                until = next(
                    (k for k in range(9) if sum(top_values(seq + k)) >= 300), None
                )
                if until is None:
                    raise RuntimeError("no diagnostic tile pattern")
                for _ in range(until):
                    step("scroll-witness", qpc() + round(0.07 * F))
                    time.sleep(args.settle_ms / 1000)
            d["scroll_witness_seq"] = seq
            t.capture(folder / "witness-scroll-top.png")
            t.wheel(-120 * 50)
            time.sleep(args.interaction_ms / 1000)
            t.capture(folder / "witness-scrolled.png")
            t.wheel(120 * 50)
            time.sleep(args.interaction_ms / 1000)
            t.capture(folder / "witness-resize0.png")
            t.resize([px(v, dpi) for v in (1040, 660)])
            time.sleep(args.interaction_ms / 1000)
            t.capture(folder / "witness-resize1.png")
            t.resize(list(expected))
            time.sleep(args.interaction_ms / 1000)
            t.capture(folder / "witness-resize2.png")
            d["scroll_pixels"] = check_scroll_images(folder, profile, dpi, seq)
            d["geometry_controls"] = geometry_witness(
                [folder / f"witness-resize{i}.png" for i in range(3)], dpi, profile
            )
        finally:
            stop.set()
            if sampler:
                sampler.join()
            if p.poll() is None and t and t.win.owner(t.h) == p.pid:
                try:
                    t.post(0x10, 0, 0)
                    p.wait(12)
                except (RuntimeError, OSError, subprocess.TimeoutExpired):
                    pass
            if p.poll() is None:
                p.kill()
                p.wait(4)
                d["fixture_terminated"] = True
            d["exit_code"] = p.poll()
            p.close()
            if t:
                t.win.set_dpi(t.dpi_context)
            d["gpu_samples"].append(gpu_load())
            d["host_cpu_samples"].append(idle_host_sample())
            (folder / "driver.json").write_text(
                json.dumps(d, indent=2), encoding="utf-8"
            )
    return d
