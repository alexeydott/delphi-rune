"""Native Field Atlas regression: target only the retail EXE on an inactive private desktop.

Usage: python -B tests/acceptance/atlas_index_resize.py <RuneGuiDemo.exe> [fresh-artifact-dir]
A known-good third card is identified by actual rendered pixels, not the current selection event.
"""

import ctypes as C
import hashlib
import json
import sys
import time
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import new_run
from atlas_native_edges import Session
from feature_module_witness import witness
from isolated_win32 import TestDesktop


def check(exe, out):
    out.mkdir(parents=True, exist_ok=True)
    rep = {
        "exe": str(exe),
        "exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
        "checks": [],
    }

    def record(label, ok):
        rep["checks"].append({"step": label, "pass": bool(ok)})
        print(("PASS" if ok else "FAIL") + ": " + label, flush=True)

    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        prev = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "session")
            rep["module"] = witness(s.d.process.pid, exe.with_name("rune_bridge.dll"))
            rep["dpi"] = round(96 * s.d.scale())

            def proof():
                x, y = s.d.physical(195, 202)
                w, h = s.d.physical(125, 75)
                return s.d.frame().region(x, y, w, h)

            def same(wanted):
                try:
                    ng.await_observed(
                        "expected selected-card image", lambda: proof() == wanted, 2
                    )
                    return True
                except AssertionError:
                    return False

            def size(w, h):
                s.d.resize(w, h)

                def laid_out():
                    f = s.d.frame()
                    return (
                        s.pix(f, 3, h - 104) == (0x22, 0x32, 0x47)
                        and s.pix(f, 3, h - 108) == (0x23, 0x32, 0x47)
                        and s.pix(f, 3, h - 58) != (0x22, 0x32, 0x47)
                    )

                ng.await_observed(
                    "correct painted geometry following WM_SIZE", laid_out, 4
                )
                s.d.stable_frame((10, 196, 142, min(h - 361, 100)), f"layout-{w}-{h}")

            def list_top():
                # Explicitly reset the viewport between independent paths.
                s.wheel(79, 222, 6)

            size(940, 640)
            # Establish the expected image independently from the renderer: select visible
            # first/third cards at design size and capture the same interior patch once.
            s.click(67, 218)
            s.d.stable_frame((195, 202, 125, 75), "first-card")
            a = proof()
            s.click(67, 315)
            ng.await_observed("third baseline card visible", lambda: proof() != a, 3)
            s.d.stable_frame((195, 202, 125, 75), "third-card")
            b = proof()
            assert a != b, "Sample atlas must contain distinguishable images."
            for ww, hh in [(640, 420), (782, 455)]:
                # After growing, all four rows fit, clamping offsets to zero.
                size(940, 640)
                s.click(65, 216)
                assert same(a)
                size(ww, hh)
                list_top()
                assert same(a)
                height = hh - 361
                s.wheel(79, 222, -5)
                s.wheel(45, 235, -4)
                # Full scroll to bottom: with 3 cards and disabled final row, the first
                # visible pixels now belong to the third card, not the first.
                s.click(80, 202)
                record(f"{ww}x{hh}: wheel reaches third row and hits it", same(b))
                s.d.frame().save(out / f"{ww}x{hh}-wheel.png")
                size(940, 640)
                s.click(62, 217)
                assert same(a)
                size(ww, hh)
                list_top()
                s.click(62, 217)
                s.d.key(ng.VK_END)
                record(f"{ww}x{hh}: End selects last enabled item", same(b))
                # Verify the relocated row by a real click near the bottom, not a
                # particular hover/focus colour. Before the fix this selects card 2.
                time.sleep(0.4)
                s.d.frame().save(out / f"{ww}x{hh}-end.png")
                s.click(82, 196 + height - 5)
                record(f"{ww}x{hh}: keyboard-revealed row receives click", same(b))
            s.finished()
            s = None
            rep["ok"] = all(r["pass"] for r in rep["checks"])
        finally:
            if s:
                s.abort()
            if prev:
                win.set_dpi(prev)
            (out / "report.json").write_text(json.dumps(rep, indent=2), "utf-8")
    return rep["ok"]


if __name__ == "__main__":
    exe = Path(sys.argv[1]).resolve(strict=True)
    d = Path(sys.argv[2]) if len(sys.argv) > 2 else new_run("atlas-index-")
    sys.exit(0 if check(exe, d) else 1)
