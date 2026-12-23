"""Verify the document-pane splitter against the actual Field Atlas Ribbon on Windows.

python -B tests/acceptance/atlas_ribbon_workspace_win64.py --exe build/win64/RuneGuiDemo.exe --out <new-directory>

No Delphi callbacks are injected. UI Automation is read-only. Mouse input is
addressed only to the HWND created on the private, non-activated test desktop.
"""
from __future__ import annotations

import argparse
import ctypes as C
import json
from pathlib import Path
import time

import gui_atlas_ribbon_win64 as qa
import native_gui_probe as ng
import theme_native_win64 as ui
from atlas_content_theme_win64 import box_in_client
from isolated_win32 import TestDesktop
from visual_probe import require


OPTIONS = {"DataItem", "MenuItem", "ListItem", "RadioButton", "CheckBox", "Button"}


def verify(g):
    g.d.resize(940, 640)
    g.tab("atlas")

    def divider():
        return g.one("real outer workspace separator", name="Указатель и документ", kinds={"Thumb"})

    def position():
        row = divider()
        left, _, right, _ = box_in_client(g.d, row)
        physical = (left + right) / (2 * g.d.client()[0])
        logical = row["range_value"]
        require(logical is not None, "the native splitter must expose its live range value")
        return physical, logical

    def selected(key):
        return g.one("working area: " + key, name=g.labels["workingView"], kinds=qa.ACTIONS,
                     where=lambda row: row["value"] == g.labels[key])

    def pick(key):
        g.act("workingView")
        row = g.one("native workspace option: " + key, name=g.labels[key], kinds=OPTIONS, enabled=True)
        start = len(g.events())
        g.click(row)
        g.count_event(start, "workingView", item_id=key)
        selected(key)

    def picture(name):
        frame = ng.await_observed(name, g.d.visible_frame)
        frame.save(g.evidence / (name + ".png"))

    # Begin from a real, visible splitter rather than probing colours or using
    # a cached coordinate. The editor and document have their own split as well.
    selected("balanced")
    initial, initial_value = position()
    require(abs(initial_value - .18) < .001, "unexpected initial splitter value")
    picture("atlas-wide")
    l, t, r, b = box_in_client(g.d, divider())
    require(1 <= r-l < 32 and b-t > 30, f"invalid live splitter bounds: {(l, t, r, b)}")
    x, y = (l+r)//2, (t+b)//2
    distance = round(80 * g.d.scale())
    start = len(g.events())

    def mouse(msg, button, px):
        g.d.post(msg, button, ng.pack_pt(round(px), y))
        time.sleep(.065)

    mouse(ng.WM_MOUSEMOVE, 0, x)
    mouse(ng.WM_LBUTTONDOWN, 1, x)
    for step in range(1, 7):
        mouse(ng.WM_MOUSEMOVE, 1, x + distance * step / 6)
    mouse(ng.WM_LBUTTONUP, 0, x + distance)
    ng.await_observed("physical outer divider moved", lambda: position()[0] > initial + .05, 5)
    selected("custom")
    require(not any(e["id"] == "workingView" for e in g.events()[start:]),
            "the owner's reflection of the drag fabricated a Ribbon input event")
    manual, manual_value = position()
    picture("atlas-manual")

    g.d.resize(760, 495)
    ng.await_observed("manual width retained across resize", lambda: abs(position()[0] - manual) < .02, 6)
    g.d.resize(940, 640)
    selected("custom")
    pick("balanced")
    balanced, balanced_value = position()
    require(abs(balanced-initial) < .012 and abs(balanced_value-initial_value) < .001,
            "choosing All panes did not restore the opening geometry")

    pick("custom")
    restored, restored_value = position()
    require(abs(manual-restored) < .012 and abs(manual_value-restored_value) < .001,
            "choosing the saved manual width did not restore the actual split")
    return {"physical_width_fractions": {"initial": initial, "manual": manual,
                                         "balanced": balanced, "restored": restored},
            "native_range_values": {"initial": initial_value, "manual": manual_value,
                                    "balanced": balanced_value, "restored": restored_value},
            "manual_drag_ribbon_events": 0, "preset_actions": ["balanced", "custom"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--exe-sha")
    parser.add_argument("--dll-sha")
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    dll = exe.with_name("rune_bridge.dll").resolve(strict=True)
    out = args.out.resolve()
    require(exe.name.lower() == "runeguidemo.exe", "select the Atlas executable")
    exehash, dllhash = ui.sha(exe), ui.sha(dll)
    require(not args.exe_sha or exehash == args.exe_sha.lower(), "unexpected executable")
    require(not args.dll_sha or dllhash == args.dll_sha.lower(), "unexpected library")
    out.mkdir(parents=True, exist_ok=False)
    client = ui.build_client(out)
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        previous_dpi = win.set_dpi(C.c_void_p(-4))
        g = None
        try:
            g = qa.Atlas(win, exe, dll, client, out / "window")
            result = verify(g)
            g.d.close()
        finally:
            if g is not None:
                g.close()
            if previous_dpi:
                win.set_dpi(previous_dpi)
    require(exehash == ui.sha(exe) and dllhash == ui.sha(dll), "binaries changed during the scenario")
    result.update(exe_sha256=exehash, dll_sha256=dllhash)
    (out / "workspace.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print("PASS: native splitter, Ribbon selection, no echo, resize and restore")


if __name__ == "__main__":
    main()
