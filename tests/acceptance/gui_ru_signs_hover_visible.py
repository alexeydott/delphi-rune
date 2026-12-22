"""Physical-pointer hover parity on an owned visible window.

Only use when the operator explicitly allows temporarily moving the mouse.
No clicks or keys; abort rather than moving through another program. Restore
the original screen pointer after closing the fixture windows.
"""
import argparse
import ctypes as C
import ctypes.wintypes as W
import hashlib
import json
import re
import sys
import time
from pathlib import Path

import native_gui_probe as ng
from isolated_win32 import api, check_os
from visual_probe import require

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "benchmarks" / "rune-compare"))
from win_driver import Current  # noqa: E402

U = C.WinDLL("user32", use_last_error=True)
getpos = api(U, "GetCursorPos", W.BOOL, C.POINTER(W.POINT))
setpos = api(U, "SetCursorPos", W.BOOL, C.c_int, C.c_int)
c2s = api(U, "ClientToScreen", W.BOOL, W.HWND, C.POINTER(W.POINT))
wfp = api(U, "WindowFromPoint", W.HWND, W.POINT)
ancestor = api(U, "GetAncestor", W.HWND, W.HWND, W.UINT)
getfg = api(U, "GetForegroundWindow", W.HWND)
setfg = api(U, "SetForegroundWindow", W.BOOL, W.HWND)
setwnd = api(U, "SetWindowPos", W.BOOL, W.HWND, W.HWND, C.c_int, C.c_int, C.c_int, C.c_int, W.UINT)
counter = re.compile(r"FPS \(drawn\): (\d+) \| frames: (\d+)")


def pos():
    p = W.POINT()
    check_os(getpos(C.byref(p)), "GetCursorPos")
    return p.x, p.y


class VisibleDesktop(Current):
    def spawn(self, exe, args, cwd):
        child = super().spawn(exe, args, cwd)
        # Native Demo accepts the subprocess-style timeout keyword.
        child.wait = lambda timeout=None: child.proc.wait(timeout=timeout)
        return child


def trial(base, out, mode, renderer, orig, cross_repeats):
    exe = base / ("RuneSignsBridge.exe" if mode == "bridge" else "RuneSignsNative.exe")
    title = "Road Signs - Rune Bridge" if mode == "bridge" else "Road Signs - Native Rune"
    with VisibleDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        dpi = win.set_dpi(C.c_void_p(-4))
        last = None
        try:
            with ng.Demo(win, exe, title, out / f"{mode}-{renderer}", [f"--{renderer}"], metric_suffix=True) as d:
                d.start()
                check_os(setwnd(d.hwnd, None, 18, 30, 0, 0, 0x0001 | 0x0040), "position own window")
                setfg(d.hwnd)
                time.sleep(.25)

                def meter():
                    t = win.title(d.hwnd)
                    m = counter.search(t)
                    if m is None:
                        return None
                    return int(m[1]), int(m[2]), t.split(" | ")[1]

                def idle():
                    time.sleep(1.15)
                    def observation():
                        m = meter()
                        return m if m and m[0] == 0 else None
                    first = ng.await_observed("passive idle counter", observation, 4)
                    time.sleep(.28)
                    second = meter()
                    require(first == second, f"Idle counter unstable: {first} -> {second}")
                    return second

                def move(x, y):
                    nonlocal last
                    d.check_target()
                    if last is not None and pos() != last:
                        raise RuntimeError("Physical cursor moved independently; aborting")
                    px, py = d.physical(x, y)
                    p = W.POINT(px, py)
                    check_os(c2s(d.hwnd, C.byref(p)), "ClientToScreen")
                    top = wfp(p)
                    require(top and ancestor(top, 2) == d.hwnd, "Target fixture not unobscured; not moving mouse")
                    check_os(setpos(p.x, p.y), "SetCursorPos")
                    require(pos() == (p.x, p.y), "Cursor did not reach fixture")
                    last = p.x, p.y
                    time.sleep(.055)

                def phase(points):
                    nonlocal last_meter
                    before = last_meter
                    for x, y in points:
                        move(x, y)
                    after = idle()
                    require(before[2] == after[2], "Renderer changed")
                    last_meter = after
                    return after[1] - before[1], after[2]

                move(7, 7)
                base_count = idle()
                require(base_count[2] == "CPU" if renderer == "cpu" else base_count[2].startswith("GPU Dx12"),
                        f"Requested renderer not observed: {base_count[2]}")
                last_meter = base_count
                entering, _ = phase([(95,360)])
                within, _ = phase([(82+(i%7)*4, 350+(i%5)*6) for i in range(12)])
                cross_points=[(x, y) for _ in range(cross_repeats) for y in (350, 510) for x in (100,261,425,590,749,913)]
                cross, backend = phase(cross_points)
                leaving, _ = phase([(7,7)])
                header, _ = phase([(925,112),(7,7)]*3)
                return {"mode":mode,"renderer":renderer,"observed_backend":backend,
                        "dpi":round(d.scale()*96),"exe_sha256":hashlib.sha256(exe.read_bytes()).hexdigest(),
                        "enter_card_drawn":entering,"within_card_drawn":within,"cross_moves":len(cross_points),"cross_cards_drawn":cross,"leave_card_drawn":leaving,"header_hover_drawn":header,
                        "pass":cross==0 and entering+within+leaving<=1 and header>0}
        finally:
            if last is not None and pos() == last:
                setpos(*orig)
            win.set_dpi(dpi)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--modes", choices=("bridge","native"), nargs="+", default=["bridge","native"])
    parser.add_argument("--renderers", choices=("cpu","gpu"), nargs="+", default=["cpu"])
    parser.add_argument("--cross-repeats", type=int, choices=range(1,11), default=1)
    parser.add_argument("--diagnostic", action="store_true")
    parser.add_argument("--operator-approved", action="store_true", required=True)
    a = parser.parse_args()
    base = a.bin.resolve(strict=True)
    out = a.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    initial = pos()
    previous = getfg()
    results = []
    try:
        for mode in a.modes:
            for renderer in a.renderers:
                r = trial(base, out, mode, renderer, initial, a.cross_repeats)
                results.append(r)
                print(r, flush=True)
    finally:
        if previous:
            setfg(previous)
    report = {"method":"physical SetCursorPos, owned and unobscured Win32 fixture; passive drawn counter",
              "pass_rule":"zero cross-card frames, at most one isolated enter/within/leave frame as observed in the native reference, and a positive ordinary-button hover control",
              "dll_sha256":hashlib.sha256((base/"rune_bridge.dll").read_bytes()).hexdigest(),"results":results}
    (out/"result.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    if not a.diagnostic:
        require(all(r["pass"] for r in results),"Physical hover regression")


if __name__=="__main__":
    main()

