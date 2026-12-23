"""Exercise the installed gallery on an owned Win32 desktop without physical input."""
import argparse
import ctypes as C
import hashlib
import json
from pathlib import Path
import time

import native_gui_probe as ng
from isolated_win32 import TestDesktop


SAMPLES = {
    "inspection": "Microlight", "publication": "Folio Desk",
    "drafting": "Contour Desk", "records": "Ledger Bench",
    "mfc-bim": "BIM Viewer", "mfc-fbx": "FbxModelViewer",
    "mfc-gadgets": "RibbonGadgets", "mfc-tulip": "Tulip",
    "icons": "Icon Studio", "surfaces": "Studio surfaces",
}
TITLE = "Ribbon Gallery - Delphi / Rune"


def history(path):
    if not path.exists():
        return []
    return [s.decode("utf-8").rstrip("\r") for s in path.read_bytes().split(b"\n")[:-1]]


def opened(demo, trace, label):
    wanted = "Opened: " + label
    return ng.await_observed(wanted, lambda: any(wanted in line for line in history(trace)), 5)


def render_set(base, out):
    rows = []
    for key, label in SAMPLES.items():
        evidence = out / key
        trace = evidence / "events.txt"
        with TestDesktop() as desktop:
            win = ng.WindowSystem(desktop)
            ctx = win.set_dpi(C.c_void_p(-4))
            try:
                with ng.Demo(win, base / "RuneRibbonGallery.exe", TITLE, evidence,
                             ["--sample", key, "--trace", str(trace)]) as demo:
                    demo.start()
                    opened(demo, trace, label)
                    time.sleep(.45)
                    demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "wide")
                    demo.resize(520, 500)
                    time.sleep(.45)
                    demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "narrow")
                    demo.resize(1080, 500)
                    time.sleep(.45)
                    demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "restored")
                    # Original examples: real mouse switches to another document,
                    # then back to the original. The same window/PID must survive.
                    if key == "inspection":
                        old_pid, old_hwnd = demo.process.pid, demo.hwnd
                        first = len(history(trace))
                        demo.click(210, 56)  # second selector card
                        ng.await_observed("second sample", lambda: any("Opened: Folio Desk" in x for x in history(trace)[first:]), 5)
                        demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "switched")
                        first = len(history(trace))
                        demo.click(100, 56)
                        ng.await_observed("first sample restored", lambda: any("Opened: Microlight" in x for x in history(trace)[first:]), 5)
                        # Four built-ins, four original MFC documents, Studio,
                        # then the terminal optional private-font example. This
                        # additionally exercises the actual shipped selector, not
                        # only opening Studio by an executable argument.
                        first = len(history(trace))
                        demo.click(995, 56)
                        ng.await_observed("Studio visible selector card", lambda: any(
                            "Opened: Studio surfaces" in x for x in history(trace)[first:]), 5)
                        demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "studio-via-selector")
                        first = len(history(trace))
                        demo.key(0x23)  # End: native list navigation to the partly clipped last card
                        ng.await_observed("last private-font sample through the selector", lambda: any(
                            "Opened: Icon Studio" in x for x in history(trace)[first:]), 5)
                        demo.stable_frame((0, 90, demo.logical_size()[0] - 2, 136), "icons-via-selector-end")
                        first = len(history(trace))
                        demo.key(0x24)  # Home: original sample and scroll origin
                        ng.await_observed("original sample after Studio and Icons", lambda: any(
                            "Opened: Microlight" in x for x in history(trace)[first:]), 5)
                        assert (demo.process.pid, demo.hwnd) == (old_pid, old_hwnd)
                    rows.append({"key": key, "title": label, "events": history(trace), "dpi": round(demo.scale() * 96), "ok": True})
                    demo.close()
            finally:
                if ctx:
                    win.set_dpi(ctx)
        print("PASS", key, flush=True)
    return rows


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bin", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    op = ap.parse_args()
    base, out = op.bin.resolve(strict=True), op.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    rows = render_set(base, out)
    (out / "report.json").write_text(json.dumps({
        "examples": rows, "dll_sha256": hashlib.sha256((base / "rune_bridge.dll").read_bytes()).hexdigest(),
        "exe_sha256": hashlib.sha256((base / "RuneRibbonGallery.exe").read_bytes()).hexdigest(),
        "no_physical_input": True, "ok": True,
    }, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
