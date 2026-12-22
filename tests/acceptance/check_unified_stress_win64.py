"""Verify the Delphi stress executable uses only the canonical DLL, with actual drawn FPS."""
import argparse
import ctypes as C
import json
import re
import sys
import time
from pathlib import Path
import native_gui_probe as ng
from feature_module_witness import witness
from isolated_win32 import TestDesktop

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    trace = out / "stress.csv"
    result = {}
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        dpi_ctx = win.set_dpi(C.c_void_p(-4))
        proc = desktop.spawn(exe, ["--rune", "--cpu", "--rows", "80", "--cols", "40", "--trace", str(trace)], out)
        try:
            def window():
                if proc.poll() is not None:
                    raise RuntimeError(f"Early stress exit {proc.poll()}")
                for h, title in win.windows(proc.pid):
                    if title.startswith("Rune Render Stress - Rune") and "FPS (drawn)" in title:
                        kind = C.create_unicode_buffer(256)
                        win.get_class(h, kind, len(kind))
                        if kind.value == "RuneWindow":
                            return h
                return None
            hwnd = ng.await_observed("the owned native stress window", window, 12)
            result["module"] = witness(proc.pid, exe.parent / "rune_bridge.dll")
            def fps():
                if win.owner(hwnd) != proc.pid:
                    raise RuntimeError("Stress HWND no longer belongs to child")
                v = re.search(r"FPS \(drawn\): (\d+)", win.title(hwnd))
                return int(v.group(1)) if v else None
            def click(x, y):
                if win.owner(hwnd) != proc.pid:
                    raise RuntimeError("Wrong child HWND")
                scale = win.get_dpi(hwnd) / 96.0
                pt = ng.pack_pt(round(x*scale), round(y*scale))
                for msg, wp in [(ng.WM_MOUSEMOVE, 0), (ng.WM_LBUTTONDOWN, 1), (ng.WM_LBUTTONUP, 0)]:
                    if not win.post(hwnd, msg, wp, pt):
                        raise C.WinError()
                    time.sleep(.075)
            ng.await_observed("idle FPS=0", lambda: fps() == 0, 5)
            click(397, 28)
            result["positive_fps"] = ng.await_observed("positive drawn FPS", lambda: (fps() or 0) > 0, 8)
            time.sleep(1.0)
            click(397, 28)
            ng.await_observed("idle FPS=0 after load", lambda: fps() == 0, 8)
            # Verify density edits still traverse the integrated stress fixture.
            click(134, 28)
            time.sleep(.6)
            if not win.post(hwnd, ng.WM_CLOSE, 0, 0):
                raise C.WinError()
            if proc.wait(timeout=10) != 0:
                raise RuntimeError("Stress failed on close")
        finally:
            if proc.poll() is None: proc.kill()
            proc.close()
            if dpi_ctx: win.set_dpi(dpi_ctx)
    sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"benchmarks"/"render-stress"))
    from check_fps_trace import inspect_trace
    result["fps"]=inspect_trace(trace, True)
    if not result["fps"]["pass"]:
        raise RuntimeError(result["fps"])
    rows=trace.read_text(encoding="utf-8").splitlines()
    result["density_changed"]=any(line.startswith("scene,") and ",120,40," in line for line in rows)
    if not result["density_changed"]:
        raise RuntimeError("Rows + did not update the actual trace")
    (out/"result.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    print("PASS: actual canonical DLL, positive and idle FPS, density change, clean close")

if __name__ == "__main__":
    main()
