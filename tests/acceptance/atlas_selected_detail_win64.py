"""Independent selected detail contrast: bare list PNG plus optional real Atlas HWND.

A title pixel cannot satisfy this subtitle test. The complete sample fixture
remains intact; the native leg selects only the fixture's Alpine/Copper cards.
"""
from __future__ import annotations

import argparse
from collections import Counter
import ctypes as C
from hashlib import sha256
import json
import os
from pathlib import Path
import time

from visual_probe import Bridge, require


CURRENT = "Alpine dusk"
OTHER = "Copper dunes"
DETAIL = "Print ready"
SELECTED = {"Dark": (0x23, 0x62, 0xBA), "Light": (0xD1, 0xE4, 0xFA)}
BASE = {"Dark": (0x26, 0x35, 0x4A), "Light": (255, 255, 255)}


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def contrast(a, b):
    def luminance(rgb):
        srgb = tuple(v / 255 for v in rgb)
        linear = [(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4) for v in srgb]
        return sum(weight * channel for weight, channel in zip((.2126, .7152, .0722), linear))
    low, high = sorted((luminance(a), luminance(b)))
    return (high + .05) / (low + .05)


def sample(box, rgb_stream, expected_background):
    left, top, right, bottom = box
    n = (right - left) * (bottom - top)
    counts = Counter(rgb_stream)
    require(n >= 100 and sum(counts.values()) == n, "invalid subtitle-only crop")
    bg, count = counts.most_common(1)[0]
    require(bg == expected_background and count >= .60 * n,
            f"unexpected card fill in subtitle {box}: #{bytes(bg).hex()}, {count}/{n}; "
            f"expected #{bytes(expected_background).hex()}")
    # Different antialias coverage can give every real stroke a different
    # RGB value. Require the 12th strongest actual foreground pixel, not the
    # most contrasting color with an accidentally identical coverage count.
    strength = sorted(((contrast(color, bg), pixels, color) for color, pixels in counts.items()
                       if color != bg), reverse=True)
    threshold = 12
    qualifying = sum(pixels for ratio, pixels, _ in strength if ratio >= 4.5)
    accumulated = 0
    for ratio, ink_rgb_pixels, ink in strength:
        accumulated += ink_rgb_pixels
        if accumulated >= threshold:
            break
    else:
        raise AssertionError("fewer than twelve subtitle glyph pixels")
    return {"rect": list(box), "background": "#" + bytes(bg).hex(), "ink": "#" + bytes(ink).hex(),
            "ink_rgb_pixels": ink_rgb_pixels, "qualifying_ink_pixels": qualifying,
            "max_measured_contrast": strength[0][0], "contrast": ratio, "passes": ratio >= 4.5}


def check(samples, expected_pass):
    require(all(s["passes"] is expected_pass for s in samples), f"unexpected contrast result: {samples!r}")


def bare(lib, out):
    out.mkdir()
    api = Bridge(lib, out)
    api.declare("rune_bridge_set_theme_v1", C.c_int, C.c_void_p, C.c_uint32)
    rows = [{"key": "first", "text": CURRENT, "detail": DETAIL},
            {"key": "second", "text": OTHER, "detail": "In progress"}]
    result = {}

    def image(h,tag):
        # The public renderer lays out this authored bare list; no screenshot
        # fixture or color values are passed as paint instructions.
        api.load(h, {"kind":"form", "name":"Root", "w":360, "h":170, "children":[
            {"kind":"list", "name":"Rows", "x":24, "y":20, "w":290, "h":100,
             "item_height":48, "items":rows},
        ]})
        return api.render(h, tag, size=(360, 170))

    box = (28, 44, 134, 64)  # row y=20; detail begins at y + 24
    def pixels(frame):
        ch = frame.channels
        return (tuple(frame.rows[y][x*ch:x*ch+3])
                for y in range(box[1], box[3]) for x in range(box[0], box[2]))

    def render(h):
        for theme, mode in (("Dark", 2), ("Light", 1)):
            require(api.dll.rune_bridge_set_theme_v1(h, mode) == 0, f"choose {theme}")
            for selected in (True, False):
                for i, row in enumerate(rows):
                    row["selected"] = ((i == 0) == selected)
                suffix = theme.lower() + ("-selected" if selected else "-unselected")
                result[suffix] = sample(box, pixels(image(h,suffix)), (SELECTED if selected else BASE)[theme])
            # A space retains the very same two-line layout and title, but
            # draws no detail glyph. Prove neither title, border nor a card
            # accent can make this crop pass.
            rows[0]["selected"], rows[1]["selected"] = True, False
            rows[0]["detail"] = " "
            blank = image(h,theme.lower()+"-empty-detail-control")
            blank_ink = sum(pixel != SELECTED[theme] for pixel in pixels(blank))
            require(blank_ink == 0, f"{theme} subtitle ROI overlaps another painted control")
            result[theme.lower()+"-selected"]["isolated_crop_nonbackground_control_pixels"] = blank_ink
            rows[0]["detail"] = DETAIL

    api.on_host(render)
    return result


def native(lib, exe, out, expect_dpi):
    # These imports are local so the bare public-renderer leg can run on Linux.
    import demo_appearance_win64 as appearance
    import native_gui_probe as ng
    import theme_native_win64 as ui
    from atlas_content_theme_win64 import box_in_client, click, node
    from isolated_win32 import TestDesktop

    out.mkdir()
    helper = ui.build_client(out)
    result = {}
    saved = os.environ.get("RUNE_BRIDGE_LIB_PATH")
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(lib)
    try:
        with TestDesktop() as desktop:
            win = ng.WindowSystem(desktop)
            old_dpi = win.set_dpi(C.c_void_p(-4))
            try:
                with ng.Demo(win, exe, "Rune FMX - Field Atlas", out/"window", ["--cpu"]) as d:
                    d.start()
                    ng.await_observed("real Atlas paint", d.visible_frame, 8)
                    require(ui.witness(d.process.pid, lib)["sha256"] == digest(lib), "Atlas loaded another DLL")
                    dpi = round(d.scale()*96)
                    require(not expect_dpi or expect_dpi == dpi, f"wanted {expect_dpi} DPI; actual {dpi}")
                    automatic = appearance.os_mode() or appearance.counts(d)[0]
                    require(automatic in SELECTED, "cannot observe effective System palette")
                    result.update(dpi=dpi, effective_system=automatic, cases={})
                    seq = 0

                    def row(kind, label):
                        def lookup():
                            nonlocal seq
                            seq += 1
                            return node(ui.ui_snapshot(d, helper, f"element-{seq:03}"), kind, label)
                        return ng.await_observed(f"{kind} {label}", lookup, 5)

                    for policy in ("Dark","Light","System"):
                        click(d, row("Button", policy))
                        theme = automatic if policy == "System" else policy
                        appearance.require_state(d, theme)
                        for selected in (True, False):
                            click(d, row("ListItem", CURRENT if selected else OTHER))
                            d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(*d.physical(4,4)))
                            box = box_in_client(d, row("ListItem", CURRENT))
                            x, y, right, bottom = box
                            scale = d.scale()
                            height = bottom-y
                            # Take only the lower title-free line and its own fill.
                            left = x + round(scale*8)
                            top = y + int(height*.51)
                            right = min(right-round(scale*7), x+round(scale*125))
                            bottom -= round(scale*4)
                            bound = (left,top,right,bottom)
                            expected = (SELECTED if selected else BASE)[theme]
                            ng.await_observed("Alpine card fill after actual selection transfer",
                                              lambda: d.frame().pixel(left,top) == expected, 5)
                            tag = policy.lower()+("-selected" if selected else "-unselected")
                            frame = d.stable_frame((left/scale,top/scale,(right-left)/scale,
                                                    (bottom-top)/scale),tag)
                            raw = frame.region(left,top,right-left,bottom-top)
                            result["cases"][tag] = sample(bound, (tuple(raw[i:i+3]) for i in
                                                               range(0,len(raw),3)), expected)
                    d.close()
            finally:
                if old_dpi:
                    win.set_dpi(old_dpi)
    finally:
        if saved is None:
            del os.environ["RUNE_BRIDGE_LIB_PATH"]
        else:
            os.environ["RUNE_BRIDGE_LIB_PATH"] = saved
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,required=True)
    parser.add_argument("--bridge-sha256",required=True)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--exe",type=Path,help="paired staged RuneGuiDemo.exe for actual Atlas native window")
    parser.add_argument("--exe-sha256")
    parser.add_argument("--expect-dpi",type=int)
    args=parser.parse_args()
    require(bool(args.exe)==bool(args.exe_sha256), "supply both --exe and --exe-sha256 or run bare only")
    lib=args.bridge.resolve(strict=True)
    identity=digest(lib)
    require(identity==args.bridge_sha256.lower(),"wrong paired bridge digest")
    exe=args.exe.resolve(strict=True) if args.exe else None
    if exe:
        require(digest(exe)==args.exe_sha256.lower(),"wrong paired Atlas digest")
    out=args.out.resolve()
    out.mkdir(parents=False,exist_ok=False)
    report={"bridge_sha256":identity,"exe_sha256":digest(exe) if exe else None,"ok":False,
            "bare":None,"native":None}
    try:
        report["bare"]=bare(lib,out/"bare")
        check(report["bare"].values(),True)
        if exe:
            report["native"]=native(lib,exe,out/"atlas",args.expect_dpi)
            check(report["native"]["cases"].values(),True)
        require(digest(lib)==identity and (not exe or digest(exe)==report["exe_sha256"]),"staged inputs changed")
        report["ok"]=True
    except Exception as exc:
        report["error"]=str(exc)
        raise
    finally:
        (out/"report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report))


if __name__=="__main__":
    main()
