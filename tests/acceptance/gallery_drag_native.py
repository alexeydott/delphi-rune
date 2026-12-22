"""Run native Win64 Drag & Drop through owned HWND messages on an inactive desktop.

Run: python tests/acceptance/gallery_drag_native.py build/win64/RuneGuiDemo.exe
The unchanged system cursor on the separate desktop may cause a real
WM_MOUSELEAVE. The matching Rust runtime test checks the transient ghost and
enter/leave before Win32 applies that desktop-specific behavior.
"""

import ctypes as C
import hashlib
import json
import sys
import time
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import eq, new_run
from atlas_native_edges import Session
from isolated_win32 import TestDesktop
from visual_probe import require

SOURCE = (100, 486)
DROP_A, DROP_B = (235, 489), (391, 488)
PLACED_A, PLACED_B = (292, 489), (438, 489)
PLACED_INK = (0xFF, 0xCA, 0x70)
COORD_BOX = (30, 527, 219, 19)
MOUSE_BOX = (264, 527, 310, 19)
STATUS_BOX = (30, 556, 555, 19)
ZONE_A_FOCUS, ZONE_B_FOCUS = (481, 462, 115, 27), (481, 489, 115, 28)
MK_LBUTTON = 1
WM_CAPTURECHANGED = 0x0215
VK_ESCAPE = 0x1B


def pointer(s, message, point, left=False):
    x, y = s.d.physical(*point)
    s.d.post(message, MK_LBUTTON if left else 0, ng.pack_pt(x, y))


def move(s, point, left=False):
    pointer(s, ng.WM_MOUSEMOVE, point, left)


def begin(s, source=SOURCE):
    move(s, source)
    time.sleep(0.055)
    pointer(s, ng.WM_LBUTTONDOWN, source, True)
    time.sleep(0.095)


def release(s, at):
    pointer(s, ng.WM_LBUTTONUP, at)
    time.sleep(0.16)


def drag_to(s, at, source=SOURCE):
    begin(s, source)
    for i in range(1, 7):
        x = source[0] + (at[0] - source[0]) * i / 6
        y = source[1] + (at[1] - source[1]) * i / 6
        move(s, (x, y), True)
        time.sleep(0.04)


def marker_flags(s, frame, shift=0):
    return tuple(
        eq(s.pix(frame, x, y + shift), PLACED_INK, 4) for x, y in (PLACED_A, PLACED_B)
    )


def placed(s, expected, shift=0):
    def observed():
        f = s.d.frame()
        return f if marker_flags(s, f, shift) == expected else None

    return ng.await_observed(f"drop markers {expected}", observed)


def tab_to_zone(s, before, box, label):
    """Observe the named button's rendered focus before sending Enter.

    On the inactive desktop the rounded clip leaves only a thin highlight
    at parts of the button's perimeter. The control hasn't been pointed at
    or pressed, so require a stable positive change there, not a bulk
    screenshot change from mouse feedback or from some other tab stop.
    """
    x, y = s.d.physical(*box[:2])
    w, h = s.d.physical(*box[2:])
    old = before.region(x, y, w, h)
    last = None
    since = 0.0
    s.d.key(ng.VK_TAB)

    def focused():
        nonlocal last, since
        frame = s.d.frame()
        current = frame.region(x, y, w, h)
        bright_pixels = sum(
            current[i] > old[i] + 8
            and current[i + 1] > old[i + 1] + 8
            and current[i + 2] > old[i + 2] + 5
            for i in range(0, len(old), 3)
        )
        if bright_pixels < 10:
            last = None
            return None
        now = time.monotonic()
        if current != last:
            last, since = current, now
        return frame if now - since >= 0.12 else None

    frame = ng.await_observed(f"{label} visible keyboard focus after one Tab", focused)
    frame.save(s.out / (f"keyboard-{label}-focused.png"))
    return frame


def scenario(s, step):
    s.d.resize(940, 640)
    s.click(351, 16)
    initial = s.snap("drag-demo", STATUS_BOX)
    placed(s, (False, False))
    move(s, (156, 442))
    point = s.d.changed_region(initial, COORD_BOX, "coordinates-first", True)
    move(s, (535, 512))
    s.d.changed_region(point, COORD_BOX, "coordinates-updated", True)
    step("real mouse movement updates the client-DIP readout")

    before = s.d.frame()
    begin(s, (156, 442))
    pressed = s.d.changed_region(before, MOUSE_BOX, "plain-background-pressed", True)
    release(s, (156, 442))
    s.d.changed_region(pressed, MOUSE_BOX, "plain-background-released", True)
    placed(s, (False, False))
    step("plain FMX panel shows primary down and release without moving either marker")

    rest = s.d.frame()
    begin(s)
    s.d.changed_region(rest, MOUSE_BOX, "primary-button-down", True)
    release(s, SOURCE)
    placed(s, (False, False))
    step("primary press/release without a drag does not place anything")

    first = s.d.frame()
    drag_to(s, DROP_A)
    s.d.changed_region(first, STATUS_BOX, "drag-started", True)
    release(s, DROP_A)
    placed(s, (True, False)).save(s.out / "dropped-A.png")
    drag_to(s, DROP_B)
    release(s, DROP_B)
    placed(s, (False, True)).save(s.out / "dropped-B.png")
    step("held mouse and release place the card in A then move it to B")

    for name, at in (("blank", (660, 485)), ("outside-window", (961, 489))):
        before = s.d.frame()
        drag_to(s, at)
        release(s, at)
        s.d.changed_region(before, STATUS_BOX, name, True)
        placed(s, (False, True))
    step("release outside the target or client leaves an existing placement unchanged")

    for signal, name in ((VK_ESCAPE, "escape"), (WM_CAPTURECHANGED, "capture-loss")):
        drag_to(s, DROP_A)
        during = s.d.frame()
        if signal == VK_ESCAPE:
            s.d.key(VK_ESCAPE)
        else:
            s.d.post(WM_CAPTURECHANGED)
        s.d.changed_region(during, STATUS_BOX, name, True)
        release(s, DROP_A)
        placed(s, (False, True))
    step("Escape and capture loss abort; later mouse-up cannot commit")

    s.click(854, 426)
    cleared = placed(s, (False, False))
    s.click(*SOURCE)
    source_clicked = s.d.changed_region(
        cleared, MOUSE_BOX, "keyboard-source-click", True
    )
    focus_a = tab_to_zone(s, source_clicked, ZONE_A_FOCUS, "A")
    require(
        marker_flags(s, focus_a) == (False, False), "Tab placed the card without Enter"
    )
    s.d.key(ng.VK_RETURN)
    placed(s, (True, False)).save(s.out / "keyboard-A-placed.png")
    after_a = s.d.stable_frame(STATUS_BOX, "keyboard-A-committed")
    focus_b = tab_to_zone(s, after_a, ZONE_B_FOCUS, "B")
    require(
        marker_flags(s, focus_b) == (True, False), "Tab moved the card before Enter"
    )
    s.d.key(ng.VK_RETURN)
    placed(s, (False, True)).save(s.out / "keyboard-B-placed.png")
    step("Reset clears; Tab focuses A then B; Enter places the card in each zone")

    s.d.resize(640, 420)
    require(s.d.logical_size() == (640, 420), "unexpected minimum viewport size")
    s.wheel(349, 110, -14)
    s.snap("drag-demo-at-minimum")
    # At minimum, the 606-point content has scrolled to its 220-point limit.
    s.click(550, 206)
    placed(s, (False, False), shift=-220)
    drag_to(s, (DROP_B[0], DROP_B[1] - 220), (SOURCE[0], SOURCE[1] - 220))
    release(s, (DROP_B[0], DROP_B[1] - 220))
    placed(s, (False, True), shift=-220)
    step("resize then scroll to the demonstration; drag still works at 640 x 420")


def main(exe):
    out = new_run("gallery-drag-")
    evidence = {
        "ok": False,
        "exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
        "dll_sha256": hashlib.sha256(
            exe.with_name("rune_bridge.dll").read_bytes()
        ).hexdigest(),
        "steps": [],
    }
    print(out, flush=True)

    def step(v):
        evidence["steps"].append(v)
        print(v, flush=True)

    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        old_dpi = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "window-test")
            evidence["dpi"] = round(s.d.scale() * 96)
            scenario(s, step)
            s.finished()
            s = None
            evidence["ok"] = True
        except BaseException as e:
            evidence["failure"] = repr(e)
            raise
        finally:
            if s:
                s.abort()
            if old_dpi:
                win.set_dpi(old_dpi)
            (out / "report.json").write_text(
                json.dumps(evidence, indent=2), encoding="utf-8"
            )


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
