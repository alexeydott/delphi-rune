"""Verify that Signs zoom changes geometry without remounting the visible scene.

The test drives a real Win64 EXE on an isolated Win32 desktop and samples its
client pixels through PrintWindow. It does not sample the physical monitor.
Run against the prior build to reproduce the fade, then against the candidate.
"""
from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
import hashlib
import json
import time
from pathlib import Path
from statistics import median

from PIL import Image, ImageChops

import native_gui_probe as ng
from isolated_win32 import TestDesktop
from visual_probe import require

WINDOW_COLORS = {(247, 248, 251), (21, 26, 34)}  # Light and Dark host role
POINTS = [(6, 12), (6, 70), (6, 125), (500, 10), (650, 10)]


def run_trial(exe: Path, mode: str, renderer: str, out: Path) -> dict:
    title = "Road Signs - Rune Bridge" if mode == "bridge" else "Road Signs - Native Rune"
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        prev = win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win, exe, title, out / f"{mode}-{renderer}", [f"--{renderer}"], metric_suffix=True) as d:
                d.start()
                time.sleep(1.0)
                scale = d.scale()
                title_before = win.title(d.hwnd)
                backend = title_before.split(" | ")[1] if " | " in title_before else ""
                require(backend == "CPU" if renderer == "cpu" else backend.startswith("GPU Dx12"),
                        f"Requested renderer not observed: {title_before}")

                def shot():
                    frame = win.capture(d.hwnd, *d.client())
                    colors = [frame.pixel(round(x * scale), round(y * scale)) for x, y in POINTS]
                    return Image.frombytes("RGB", (frame.width, frame.height), frame.rgb), colors

                def crop(im, bounds):
                    return im.crop(tuple(round(a * scale) for a in bounds))

                def label(im):
                    return crop(im, (958, 99, 1028, 127)).convert("L").point(lambda p: 255 if p < 150 else 0).tobytes()

                def label_distance(a, b):
                    return sum(x != y for x, y in zip(a, b))

                def gallery(im):
                    return crop(im, (28, 310, 840, 675))

                def equal(a, b):
                    return ImageChops.difference(a, b).getbbox() is None

                def move_out():
                    x, y = d.physical(7, 7)
                    d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(x, y))
                    time.sleep(.25)

                def sample_action(action, previous_label, must_change=True):
                    action()
                    start = time.perf_counter()
                    samples = []
                    worst = None
                    while time.perf_counter() - start < .72:
                        im, colors = shot()
                        ms = round(1000 * (time.perf_counter() - start), 1)
                        loss = median(sum(background) - sum(c) for c in colors) / 3
                        max_delta = max(abs(a - b) for c in colors for a, b in zip(background, c))
                        samples.append({"ms_after_up": ms, "colors": colors, "brightness_loss": loss,
                                        "max_channel_delta": max_delta})
                        if worst is None or max_delta > worst[0]:
                            worst = (max_delta, im)
                        time.sleep(.008)
                    last, colors = shot()
                    require(colors == [background] * len(POINTS), "Background did not recover")
                    changed = label_distance(label(last), previous_label) >= 20
                    if must_change:
                        require(changed, "Size label did not change")
                    times = [point["ms_after_up"] for point in samples]
                    max_gap = max([times[0]] + [b-a for a,b in zip(times,times[1:])])
                    require(len(samples) >= 8 and max_gap <= 150, "Insufficient temporal sampling")
                    return last, {"samples": samples, "max_channel_delta": worst[0],
                                  "first_capture_ms": times[0], "max_gap_ms": round(max_gap,1), "label_changed": changed}, worst[1]

                def sample_click(x, previous_label):
                    return sample_action(lambda: d.click(x, 111), previous_label)

                initial, colors = shot()
                background = colors[0]
                require(background in WINDOW_COLORS and colors == [background] * len(POINTS),
                        f"Expected uniform Light or Dark chrome, got {colors}")
                orig_label = label(initial)
                trials = []
                for i in range(3):
                    a, plus, dark = sample_click(925, orig_label)
                    b, minus, _ = sample_click(872, label(a))
                    roundtrip_label_distance = label_distance(label(b), orig_label)
                    trials.append({"plus": plus, "minus": minus, "roundtrip_label_distance": roundtrip_label_distance})
                    if i == 0:
                        initial.save(out / f"{mode}-{renderer}-before.png")
                        dark.save(out / f"{mode}-{renderer}-worst.png")
                        a.save(out / f"{mode}-{renderer}-after.png")
                        b.save(out / f"{mode}-{renderer}-minus.png")

                # The last Minus retains its Rune focus/key: Return must activate it again.
                a, keyboard, _ = sample_action(lambda: d.key(ng.VK_RETURN), orig_label, must_change=False)
                focus_retained = keyboard["label_changed"]
                restore_keyboard = {"max_channel_delta": 0}
                if focus_retained:
                    b, restore_keyboard, _ = sample_click(925, label(a))
                    require(label_distance(label(b), orig_label) <= 16, "Keyboard zoom did not round-trip")
                # Then test rapid alternating clicks without waiting for the first reflow.
                d.click(925, 111)
                d.click(872, 111)
                rapid_max_delta = 0
                end = time.perf_counter() + .72
                while time.perf_counter() < end:
                    r, colors = shot()
                    rapid_max_delta = max(rapid_max_delta, max(abs(x-y) for c in colors for x,y in zip(c,background)))
                    time.sleep(.008)
                rapid_roundtrip = label_distance(label(r), orig_label) <= 16
                require(rapid_roundtrip, "Rapid +/- did not restore original font size")

                # Scroll to a non-top location and return to exactly the same geometry after +/-.
                c2s = C.windll.user32.ClientToScreen
                c2s.argtypes = [W.HWND, C.POINTER(W.POINT)]
                for k in range(6):
                    x, y = d.physical(465 + k % 2, 410)
                    pt = W.POINT(x, y)
                    require(c2s(d.hwnd, C.byref(pt)), "ClientToScreen failed")
                    d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(x, y))
                    d.post(0x20A, ((-120) & 65535) << 16, ng.pack_pt(pt.x, pt.y))
                    time.sleep(.1)
                move_out()
                time.sleep(.6)
                scrolled, _ = shot()
                require(not equal(gallery(initial), gallery(scrolled)), "Wheel did not move grid")
                a, plus, _ = sample_click(925, label(scrolled))
                _, scroll_minus, _ = sample_click(872, label(a))
                move_out()
                time.sleep(.6)
                returned, _ = shot()
                # Exact image comparison avoids treating a top-of-grid reset as successful.
                scroll_preserved = equal(gallery(scrolled), gallery(returned))

                # Header input text and filter count must survive a round-trip size update.
                d.click(65, 110)
                d.key(ng.VK_END)
                d.text(" BAD")
                d.click(740, 110)
                d.text("8.4")
                move_out()
                time.sleep(.7)
                authored, _ = shot()
                a, header_plus, _ = sample_click(925, label(authored))
                _, header_minus, _ = sample_click(872, label(a))
                move_out()
                time.sleep(.7)
                restored, _ = shot()
                authored.save(out / f"{mode}-{renderer}-header-before.png")
                restored.save(out / f"{mode}-{renderer}-header-after.png")
                header_details = []
                for bounds, caret in [((28, 100, 640, 125), True), ((690, 100, 815, 125), True),
                                      ((844, 73, 1033, 95), False), ((20, 244, 650, 269), False)]:
                    a = crop(authored, bounds).convert("L").point(lambda p: 255 if p < 150 else 0)
                    b = crop(restored, bounds).convert("L").point(lambda p: 255 if p < 150 else 0)
                    diff = ImageChops.difference(a, b)
                    box = diff.getbbox()
                    count = diff.histogram()[255]
                    # The focused filter's caret may blink; allow a narrow vertical change only.
                    ok = count <= 8 or (caret and box is not None and
                                        box[2]-box[0] <= round(4*scale) and count <= round(70*scale))
                    header_details.append({"bounds": bounds, "changed_ink": count, "bbox": box, "ok": ok})
                header_preserved = all(x["ok"] for x in header_details)
                max_delta = max([trial[k]["max_channel_delta"] for trial in trials for k in ("plus", "minus")] +
                                [plus["max_channel_delta"], scroll_minus["max_channel_delta"],
                                 header_plus["max_channel_delta"], header_minus["max_channel_delta"],
                                 keyboard["max_channel_delta"], restore_keyboard["max_channel_delta"], rapid_max_delta])
                roundtrip_ok = all(t["roundtrip_label_distance"] <= 16 for t in trials)
                title_after = win.title(d.hwnd)
                require(title_after.split(" | ")[1] == backend, "Actual renderer changed during trial")
                return {"mode": mode, "renderer": renderer, "observed_backend": backend,
                        "title_before": title_before, "title_after": title_after, "scale": scale,
                        "exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
                        "trials": trials, "max_channel_delta": max_delta,
                        "scroll_preserved": scroll_preserved, "header_preserved": header_preserved,
                        "header_details": header_details,
                        "roundtrip_label_ok": roundtrip_ok, "focus_retained": focus_retained,
                        "rapid_roundtrip": rapid_roundtrip,
                        "pass": max_delta <= 2 and scroll_preserved and header_preserved and roundtrip_ok and rapid_roundtrip}
        finally:
            win.set_dpi(prev)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--modes", choices=("bridge", "native"), nargs="+", default=["bridge", "native"])
    parser.add_argument("--renderers", choices=("cpu", "gpu"), nargs="+", default=["cpu"])
    parser.add_argument("--require-keyboard", action="store_true", help="add pointer-focus Return as a separate strict condition")
    parser.add_argument("--diagnostic", action="store_true", help="report failures without asserting no-fade")
    args = parser.parse_args()
    base = args.bin.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    results = []
    for mode in args.modes:
        for renderer in args.renderers:
            exe = base / ("RuneSignsBridge.exe" if mode == "bridge" else "RuneSignsNative.exe")
            result = run_trial(exe, mode, renderer, out)
            results.append(result)
            print(mode, renderer, {k: result[k] for k in
                ("max_channel_delta", "scroll_preserved", "header_preserved", "pass")}, flush=True)
    report = {"method": "private Win32 PrintWindow static background sampling; not physical scanout",
              "dll_sha256": hashlib.sha256((base / "rune_bridge.dll").read_bytes()).hexdigest(),
              "results": results}
    (out / "result.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    if not args.diagnostic:
        require(all(r["pass"] for r in results), "Zoom fade or state-loss regression")
        if args.require_keyboard:
            require(all(r["focus_retained"] for r in results), "Pointer-focus Return did not activate last size button")


if __name__ == "__main__":
    main()

