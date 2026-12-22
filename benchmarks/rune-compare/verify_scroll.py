"""Untimed, isolated follow-up for a missing scroll witness. No performance numbers.
Exercises four real Step actions, wheel and resize on the final binaries; preserves retries as evidence.
"""

import argparse
import ctypes as C
import json
import subprocess
import sys
import time
from ctypes import wintypes as W
from pathlib import Path

from analysis_core import KINDS, backend_class, pack_screen, read_trace
from scroll_images import check as view_check
from scroll_images import get_img, top_values


def follow(cli, case, profile, directory):
    import visual_oracle

    from win_driver import (
        F,
        Target,
        TestDesktop,
        check_os,
        cts,
        filehash,
        geometry_witness,
        get_modules,
        pack_pt,
        px,
        qpc,
        visual,
    )

    mode, req = case.split("-")
    exe = (
        cli.bin
        / {
            "rune": "RuneCompareNative.exe",
            "fmx": "RuneCompareFmx.exe",
            "bridge": "RuneCompareBridge.exe",
        }[mode]
    )
    dll = cli.bin / "rune_bridge.dll"
    file = (directory / "app.csv").resolve()
    directory.mkdir()
    args = [] if mode == "rune" else ["--" + mode]
    if req != "default":
        args += ["--" + req]
    if mode == "fmx":
        args += ["--posted-wheel"]
    if mode == "bridge":
        args += ["--bridge-dll", str(dll.resolve())]
    args += ["--profile", profile, "--trace", str(file)]
    result = {
        "scope": "separate private-desktop functional witness; no performance/latency claim",
        "mode": mode,
        "tier": req,
        "profile": profile,
        "attempts": [],
        "exe_sha256": filehash(exe),
        "bridge_sha256": filehash(dll) if mode == "bridge" else None,
    }
    title = "Rune Compare - " + {"rune": "Rune", "bridge": "Bridge", "fmx": "FMX"}[mode]
    with TestDesktop() as desk:
        p = desk.spawn(exe.resolve(), args, exe.parent.resolve())
        t = None
        try:
            t = Target(desk, p, title)
            dpi = t.dpi
            time.sleep(2)
            base = t.size()
            if base != tuple(px(i, dpi) for i in (960, 600)):
                raise RuntimeError("initial size mismatch")
            files = [directory / "witness-0.png"]
            t.capture(files[0])
            for seq in range(1, 5):
                t.click(seq, "witness", qpc() + round(0.07 * F), 45)
                time.sleep(0.65)
                files.append(directory / f"witness-{seq}.png")
                t.capture(files[-1])
            visual(result, files, dpi)
            active = [
                m
                for m in get_modules(p)
                if m.name.lower() in ("rune_bridge.dll", "rune_compare_bridge.dll", "rune_stress_bridge.dll")
            ]
            result["modules_valid"] = (
                (len(active) == 1 and active[0].samefile(dll))
                if mode == "bridge"
                else not active
            )
            t.capture(directory / "witness-scroll-top.png")
            before = get_img(directory / "witness-scroll-top.png")
            start = qpc()
            for sign in (-1, 1):
                label = "bottom" if sign < 0 else "top"
                path = directory / (
                    "witness-scrolled.png" if sign < 0 else "witness-resize0.png"
                )
                reached = False
                for attempt in range(1, 4):
                    # On the second gesture, use the empty margin *inside* the scroll body, away from child or scrollbar hit tests.
                    dx = (465, 914, 230)[attempt - 1]
                    dy = (280, 200, 112)[attempt - 1]
                    for j in range(12):
                        x, y = px(dx, dpi) + j % 2, px(dy, dpi)
                        pos = W.POINT(x, y)
                        check_os(cts(t.h, C.byref(pos)), "ClientToScreen")
                        t.post(0x200, 0, pack_pt(x, y))
                        t.post(
                            0x20A,
                            ((sign * 120) & 65535) << 16,
                            pack_screen(pos.x, pos.y),
                        )
                        time.sleep(0.075)
                    time.sleep(cli.settle_s)
                    t.capture(path)
                    now = get_img(path)
                    mask = visual_oracle.check_pair(
                        before, now, dpi, 400 if sign < 0 else 0
                    )
                    if sign < 0 and profile == "labels":
                        reached = mask["actual_count"] >= 380
                    elif sign < 0:
                        bits = top_values(4)
                        reached = sum(bits) >= 300 and all(
                            now.getpixel(
                                (
                                    px(52 + 44 * (i % 20), dpi),
                                    px(92 + 24 * (i // 20), dpi),
                                )
                            )
                            == (41, 69, 98)
                            for i in range(400)
                        )
                    else:
                        reached = mask["actual_count"] == 0
                    result["attempts"].append(
                        {
                            "direction": label,
                            "number": attempt,
                            "x_DIP": dx,
                            "y_DIP": dy,
                            "changed_cells_vs_top": mask["actual_count"],
                            "visual_reached": reached,
                            "snapshot_tick": qpc(),
                        }
                    )
                    if reached:
                        break
                if sign < 0:
                    result["bottom_finished_tick"] = qpc()
            result["wheel_start_tick"] = start
            result["wheel_end_tick"] = qpc()
            result["scroll_pixels"] = view_check(directory, profile, dpi, 4)
            for i, coords in enumerate(((1040, 660), (960, 600)), 1):
                t.resize([px(v, dpi) for v in coords])
                time.sleep(0.45)
                t.capture(directory / f"witness-resize{i}.png")
            result["geometry_pixels"] = geometry_witness(
                [directory / f"witness-resize{i}.png" for i in range(3)], dpi, profile
            )
        finally:
            if p.poll() is None and t and t.win.owner(t.h) == p.pid:
                try:
                    t.post(0x10, 0, 0)
                    p.wait(8)
                except (OSError, RuntimeError, subprocess.TimeoutExpired):
                    pass
            if p.poll() is None:
                p.kill()
                p.wait(4)
            result["exit_code"] = p.poll()
            p.close()
            if t:
                t.win.set_dpi(t.dpi_context)
    app = read_trace(file)
    rend = read_trace(str(file) + ".render.csv") if mode == "bridge" else app
    ops = app["op"]
    result["operations"] = ops
    result["observed_backends"] = list(dict.fromkeys(v for _, v in rend["backend"]))
    result["mode_profile_qpc_valid"] = (
        dict(app["meta"]).get("profile") == profile
        and dict(app["meta"]).get("mode") == mode
        and dict(app["meta"]).get("qpc_frequency") == str(F)
        and dict(rend["meta"]).get("qpc_frequency") == str(F)
    )
    result["actual_render_class"] = (
        backend_class(result["observed_backends"][-1])
        if result["observed_backends"]
        else "unknown"
    )
    result["events_valid"] = [(s, k, n, c) for s, k, n, b, e, c in ops] == [
        (
            i,
            k,
            n,
            (
                (n + 1 if profile == "labels" else (n + 255) // 256 + 1)
                if mode == "bridge"
                else 0
            ),
        )
        for i, (k, n) in enumerate(KINDS, 1)
    ]
    max_y = 480 if profile == "tiles" else 476
    windows = [
        (result["wheel_start_tick"], result["bottom_finished_tick"], max_y),
        (result["bottom_finished_tick"], result["wheel_end_tick"], 0),
    ]
    result["frame_endpoints"] = [
        {
            "target": y,
            "match": any(
                a <= f[2] <= b and f[4] is not None and abs(f[4] - y) <= 0.25
                for f in rend["frame"]
            ),
        }
        for a, b, y in windows
    ]
    result["pass"] = all(
        [
            result["exit_code"] == 0,
            result["events_valid"],
            result["mode_profile_qpc_valid"],
            result["actual_render_class"] in ("cpu", "hardware-gpu", "software-gpu"),
            result["modules_valid"],
            result["visible_masks"]["pass_"],
            result["geometry_pixels"]["pass_"],
            result["scroll_pixels"]["pass_"],
            all(r["match"] for r in result["frame_endpoints"]),
        ]
    )
    return result


def main():
    pa = argparse.ArgumentParser(description=__doc__)
    pa.add_argument("--project-root", type=Path, required=True)
    pa.add_argument("--oracle-dir", type=Path, required=True)
    pa.add_argument("--bin", type=Path, required=True)
    pa.add_argument("--out", type=Path, required=True)
    pa.add_argument(
        "--cases",
        nargs="+",
        required=True,
        help="e.g. bridge-auto:tiles rune-auto:labels",
    )
    pa.add_argument("--settle-s", type=float, default=1.8)
    cli = pa.parse_args()
    if not 0 < cli.settle_s <= 10:
        pa.error("settle must be in (0,10] seconds")
    import os

    if os.name != "nt":
        pa.error("Win64 only")
    for value in cli.cases:
        if value not in {
            m + ":" + p
            for m in (
                "bridge-gpu", "rune-gpu", "fmx-gpu", "fmx-auto",
                "bridge-auto",
                "rune-auto",
                "fmx-default",
                "bridge-cpu",
                "rune-cpu",
                "fmx-cpu",
            )
            for p in ("labels", "tiles")
        }:
            pa.error("invalid case: " + value)
    cli.out = cli.out.resolve()
    cli.out.mkdir(parents=True, exist_ok=False)
    sys.path.insert(0, str(cli.project_root / "tests" / "acceptance"))
    sys.path.insert(0, str(cli.oracle_dir))
    all_ok = True
    results = []
    for case in cli.cases:
        key, profile = case.split(":")
        d = cli.out / (key + "-" + profile)
        try:
            r = follow(cli, key, profile, d)
        except Exception as exc:  # noqa: BLE001 -- preserve diagnostic matrix, never infer success from a missing capture
            r = {"pass": False, "error": str(exc)}
        (d / "acceptance.json").write_text(json.dumps(r, indent=2), encoding="utf-8")
        print(case, r["pass"], r.get("attempts"), flush=True)
        all_ok &= r["pass"]
        results.append(r)
    (cli.out / "results.json").write_text(
        json.dumps(results, indent=2), encoding="utf-8"
    )
    return 0 if all_ok else 2


if __name__ == "__main__":
    raise SystemExit(main())
