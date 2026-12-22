"""Regression: the *content* of Atlas > Ещё > Данные must follow its window theme.

python -B tests/acceptance/atlas_content_theme_win64.py --bin build/win64 --out <new-directory>

Real owned Win32 HWND, AccessKit/UIA, physical client pixels via PrintWindow. No
interaction with the user's desktop. Checks both tab pages, not the global chrome.
"""
from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
import json
from pathlib import Path
import time

from PIL import Image

import demo_appearance_win64 as appearance
import native_gui_probe as ng
import theme_native_win64 as ui
from isolated_win32 import TestDesktop, api


def luminance(rgb):
    def linear(channel):
        v = channel / 255.0
        return v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
    return sum(k * linear(v) for k, v in zip((.2126, .7152, .0722), rgb))


def ratio(a, b):
    lo, hi = sorted((luminance(a), luminance(b)))
    return (hi + .05) / (lo + .05)


def node(rows, role, name):
    hits = [r for r in rows if r["role"].endswith("." + role) and r["name"] == name
            and r["box"] and not r["offscreen"]]
    if len(hits) > 1:
        raise AssertionError(f"Ambiguous {role}/{name!r}: {len(hits)}")
    return hits[0] if hits else None


def box_in_client(d, row):
    x, y, width, height = row["box"]  # UIA screen coords in physical pixels
    pt = W.POINT(round(x), round(y))
    convert = api(C.WinDLL("user32", use_last_error=True), "ScreenToClient",
                  W.BOOL, W.HWND, C.POINTER(W.POINT))
    if not convert(d.hwnd, C.byref(pt)):
        raise C.WinError(C.get_last_error())
    return pt.x, pt.y, pt.x + round(width), pt.y + round(height)


def click(d, row):
    x, y, right, bottom = box_in_client(d, row)
    cx, cy = (x + right) / 2, (y + bottom) / 2
    w, h = d.client()
    if not (0 <= cx < w and 0 <= cy < h):
        raise AssertionError(f"UIA target outside owned client: {row['name']!r}")
    d.click(round(cx / d.scale()), round(cy / d.scale()))


def sample_label(d, row, effective, tag):
    frame = d.stable_frame((1, 1, 16, 16), tag)
    im = Image.frombytes("RGB", (frame.width, frame.height), frame.rgb)
    x, y, right, bottom = box_in_client(d, row)
    if not (0 <= x < right <= im.width and 0 <= y < bottom <= im.height):
        raise AssertionError(f"Untrustworthy position of label: {row['box']}")
    area = im.crop((x, y, right, bottom))
    colors = sorted(area.getcolors(area.width * area.height), reverse=True)
    bg_count, actual_bg = colors[0]
    expected_bg = tuple(appearance.COLORS[effective][0])
    # Isolated label, not a parent/group containing different widgets. Require
    # non-antialiased durable glyph pixels, not one stray high-contrast pixel.
    text = [(n, rgb, ratio(rgb, actual_bg)) for n, rgb in colors[1:] if n >= 8]
    ink = max(text, key=lambda a: a[2], default=(0, actual_bg, 1.0))
    if actual_bg != expected_bg or bg_count < area.width * area.height * .6 or ink[2] < 4.5:
        raise AssertionError(f"{effective} {row['name']!r}: actual background #{bytes(actual_bg).hex()}, "
                             f"expected #{bytes(expected_bg).hex()}; highest substantive text contrast "
                             f"{ink[2]:.2f}:1 (ink #{bytes(ink[1]).hex()}, {ink[0]} pixels)")
    return {"label": row["name"], "rect": [x, y, right, bottom], "background": bytes(actual_bg).hex(),
            "ink": bytes(ink[1]).hex(), "ink_pixels": ink[0], "contrast": round(ink[2], 2)}


def run(base, out):
    base = base.resolve()
    out.mkdir(parents=True, exist_ok=False)
    exe, dll = base / "RuneGuiDemo.exe", base / "rune_bridge.dll"
    result = {"exe_sha256": ui.sha(exe), "dll_sha256": ui.sha(dll), "cases": {}, "ok": False}
    helper = ui.build_client(out)
    try:
        with TestDesktop() as desktop:
            win = ng.WindowSystem(desktop)
            old_dpi = win.set_dpi(C.c_void_p(-4))
            try:
                with ng.Demo(win, exe, "Rune FMX - Field Atlas", out / "window", ["--cpu"]) as d:
                    d.start()
                    ng.await_observed("real Atlas paint", d.visible_frame, 8)
                    if ui.witness(d.process.pid, dll)["sha256"] != result["dll_sha256"]:
                        raise AssertionError("Atlas loaded an unexpected bridge")
                    seq = 0

                    def wait_node(role, name, selected=False):
                        def lookup():
                            nonlocal seq
                            seq += 1
                            found = node(ui.ui_snapshot(d, helper, f"node-{seq}"), role, name)
                            return found if found and (not selected or found["selected"]) else None
                        return ng.await_observed(f"{role} {name} selected={selected}", lookup, 5)

                    click(d, wait_node("Button", "Ещё"))
                    # There is also a radio button named Данные. Do not select by name alone.
                    click(d, wait_node("TabItem", "Данные"))
                    wait_node("TabItem", "Данные", selected=True)
                    for requested in ("Light", "Dark", "System"):
                        click(d, wait_node("Button", requested))
                        effective = (appearance.os_mode() or "Dark") if requested == "System" else requested
                        appearance.require_state(d, effective)
                        samples = []
                        for tab, heading, tag in [
                                ("Каталог", "Каталог иллюстраций", "catalog"),
                                ("Настройка вида", "Настройка вида каталога", "notes")]:
                            click(d, wait_node("TabItem", tab))
                            wait_node("TabItem", tab, selected=True)
                            label = wait_node("Text", heading)
                            time.sleep(.15)  # let the GPU/CPU frame follow the accessibility transition
                            samples.append(sample_label(d, label, effective, requested + "-" + tag))
                        result["cases"][requested] = samples
                    d.close()
            finally:
                if old_dpi:
                    win.set_dpi(old_dpi)
        result["ok"] = True
    except Exception as exc:
        result["error"] = str(exc)
        raise
    finally:
        (out / "report.json").write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    print("PASS: real Atlas body, 6 local heading/surface samples; report:", out / "report.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    run(args.bin, args.out)
