"""Independent Win64 resize acceptance for the FMX-designed Rune Layout tab.

From the repo root: python -B tests/acceptance/gallery_adaptive_native.py <RuneGuiDemo.exe>
Only the spawned executable on an inactive private desktop receives messages.
Requires the actual matching rune_bridge.dll next to the executable. No test
bridge, FMX object access, global input, or hard-coded renderer internals.
"""

from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import json
import time
from dataclasses import dataclass
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import new_run
from atlas_native_edges import Session
from isolated_win32 import TestDesktop
from visual_probe import require

BASE = (940, 640)
LARGE = (1120, 700)
MINIMUM = (640, 420)
LAYOUT_TAB = (468, 16)
CONTROLS_TAB = (354, 16)
ATLAS_TAB = (240, 16)
TAB_INK = (0x75, 0xD9, 0xC9)
TAB_PROBES = ((240, 32), (354, 32), (468, 32))
TAPE = ((0x37, 0x7B, 0x71), (0x71, 0x60, 0xA1))


def rgb(hex_value):
    return tuple(bytes.fromhex(hex_value))


@dataclass(frozen=True)
class Rect:
    x: int
    y: int
    w: int
    h: int

    @property
    def edges(self):
        return self.x, self.y, self.x + self.w, self.y + self.h

    @property
    def center(self):
        return self.x + self.w // 2, self.y + self.h // 2

    def inside(self, width, height):
        return (
            self.x >= 0
            and self.y >= 0
            and self.w > 0
            and self.h > 0
            and self.x + self.w <= width
            and self.y + self.h <= height
        )


def design_oracle(viewport):
    """Public .fmx design measurements; never derive expected positions from the DLL."""
    w, h = viewport
    return {
        "Top": Rect(18, 48, w - 36, 76),
        "Bottom": Rect(18, h - 54, w - 36, 40),
        "Left": Rect(18, 134, 108, h - 198),
        "Right": Rect(w - 126, 134, 108, h - 198),
        "Client": Rect(134, 134, w - 268, h - 198),
        "Left+Right": Rect(149, 186, w - 298, 28),
        "All four": Rect(149, 230, w - 298, h - 350),
        "Center": Rect((w - 88) // 2, (h + 86) // 2, 88, 24),
        "Right+Bottom": Rect(w - 312, h - 106, 160, 27),
    }


def panel_colours(alternate):
    return {
        "Top": rgb("22374D"),
        "Bottom": rgb("263548"),
        "Left": rgb("2D5363"),
        "Right": rgb("40506D"),
        "Client": rgb("1D2D40"),
        "Left+Right": TAPE[int(alternate)],
        "All four": rgb("293D54"),
        "Center": rgb("9CCDCB"),
    }


def color_extent(frame, color):
    """Find solid runs to ignore an isolated antialiased pixel of the same colour."""
    needle = bytes(color) * 3
    xlo, ylo, xhi, yhi = frame.width, frame.height, -1, -1
    stride = frame.width * 3
    for y in range(frame.height):
        row = frame.rgb[y * stride : (y + 1) * stride]
        a = row.find(needle)
        while a >= 0 and a % 3:
            a = row.find(needle, a + 1)
        if a < 0:
            continue
        z = row.rfind(needle)
        while z >= a and z % 3:
            z = row.rfind(needle, a, z + len(needle) - 1)
        xlo, ylo = min(xlo, a // 3), min(ylo, y)
        xhi, yhi = max(xhi, z // 3 + 3), y + 1
    return (xlo, ylo, xhi, yhi) if xhi >= 0 else None


def linear(c):
    s = c / 255.0
    return s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4


def luminance(color):
    return sum(
        k * linear(c) for k, c in zip((0.2126, 0.7152, 0.0722), color, strict=True)
    )


def text_ink(session, frame, label, box, ink, background):
    """Measure the solid glyph core of a known caption, not the panel fill."""
    x0, y0 = session.d.physical(box.x, box.y)
    x1, y1 = session.d.physical(box.x + box.w, box.y + box.h)
    ww, hh = x1 - x0, y1 - y0
    buf = frame.region(x0, y0, ww, hh)
    xs, ys, ink_seen = [], [], set()
    for y in range(hh):
        for x in range(ww):
            at = (y * ww + x) * 3
            pix = tuple(buf[at : at + 3])
            if all(abs(a - b) <= 10 for a, b in zip(pix, ink, strict=True)):
                xs.append(x)
                ys.append(y)
                ink_seen.add(pix)
    require(len(xs) >= 16, f"{label} glyph cores are missing ({len(xs)} pixels)")
    bbox = (min(xs), min(ys), max(xs) + 1, max(ys) + 1)
    # Insets are part of the proof: not one surviving clipped horizontal line.
    require(
        1 <= bbox[0] and bbox[2] <= ww - 2 and 1 <= bbox[1] and bbox[3] <= hh - 2,
        f"{label} glyphs touch the visible text region: {bbox} of {ww}x{hh}",
    )
    lb = luminance(background)
    contrasts = ((luminance(c) + 0.05) / (lb + 0.05) for c in ink_seen)
    contrast = min(max(ratio, 1 / ratio) for ratio in contrasts)
    require(contrast >= 4.5, f"{label} measured contrast is only {contrast:.2f}")
    return {
        "relative_ink_box_px": bbox,
        "ink_count": len(xs),
        "min_contrast": round(contrast, 2),
    }


def tab_state(session, frame):
    return tuple(session.pix(frame, *xy) == TAB_INK for xy in TAB_PROBES)


def switch(session, index):
    point = (ATLAS_TAB, CONTROLS_TAB, LAYOUT_TAB)[index]
    session.click(*point)
    expected = tuple(i == index for i in range(3))

    def observe():
        image = session.d.frame()
        return image if tab_state(session, image) == expected else None

    return ng.await_observed(f"exclusive active tab at index {index}", observe)


def read_tape(session, frame):
    # Four DIP inside the full-width tape, well above the centre text.
    return session.pix(frame, 170, 190)


def confirm_tape(session, alternate, label):
    def observe():
        image = session.d.frame()
        return image if read_tape(session, image) == TAPE[int(alternate)] else None

    return ng.await_observed(label, observe)


def verify_geometry(session, tag, size, alternate):
    expected = design_oracle(size)
    colours = panel_colours(alternate)
    require(
        all(r.inside(*size) for r in expected.values()),
        "the acceptance oracle itself predicts a clipped element",
    )
    expected_pixels = {}
    for key, rect in expected.items():
        x0, y0, x1, y1 = rect.edges
        expected_pixels[key] = session.d.physical(x0, y0) + session.d.physical(x1, y1)

    last_frame = last = None

    def observe():
        nonlocal last_frame, last
        last_frame = frame = session.d.frame()
        last = {key: color_extent(frame, color) for key, color in colours.items()}
        for name, actual in last.items():
            wanted = expected_pixels[name]
            if actual is None or any(
                abs(a - b) > 2 for a, b in zip(actual, wanted, strict=True)
            ):
                return None
        return frame

    try:
        image = ng.await_observed(
            f"{tag}: aligned/anchored DIP rects", observe, timeout=5
        )
    except AssertionError as exc:
        if last_frame is not None:
            last_frame.save(session.out / (tag + "-unexpected.png"))
        raise AssertionError(
            f"{exc}; actual px={last}; required px={expected_pixels}"
        ) from exc
    image.save(session.out / (tag + ".png"))
    # Select text inside the relevant .fmx nodes, including the anchor-dependent
    # hint and the button's label. Clip/truncate bugs must not pass from colour
    # rectangles and click handlers alone.
    center, button = expected["Center"], expected["Right+Bottom"]
    button_background = session.pix(image, button.x + 8, button.center[1])
    text_specs = (
        ("title", Rect(31, 52, size[0] - 63, 34), "F5F8FC", colours["Top"]),
        ("guide", Rect(31, 85, size[0] - 63, 31), "C2D3E0", colours["Top"]),
        (
            "footer",
            Rect(31, size[1] - 49, size[0] - 63, 30),
            "D5E4F0",
            colours["Bottom"],
        ),
        ("centre_mark", center, "172A39", colours["Center"]),
        (
            "anchor_hint",
            Rect(148, size[1] - 108, size[0] - 476, 31),
            "ACC2D2",
            colours["Client"],
        ),
        ("accent_button", button, "E9EFF8", button_background),
    )
    text = {
        name: text_ink(session, image, name, box, rgb(ink), bg)
        for name, box, ink, bg in text_specs
    }
    require(
        session.d.logical_size() == size,
        f"requested {size}, got {session.d.logical_size()}",
    )
    return {
        "logical_size": size,
        "client_pixels": (image.width, image.height),
        "rects_px": last,
        "text": text,
    }


def unchanged_after_click(session, point, alternate):
    confirm_tape(session, alternate, "pre-action accent state")
    session.click(*point)
    # No effect must remain true across paint frames; no late "success" from a stale position.
    stop = time.monotonic() + 0.35
    while True:
        require(
            read_tape(session, session.d.frame()) == TAPE[int(alternate)],
            f"stale hit target triggered the accent at {point}",
        )
        if time.monotonic() >= stop:
            return
        time.sleep(0.055)


def scenario(session, evidence, step):
    geometry = evidence["geometry"]

    def measured(label, size, alternate):
        session.d.resize(*size)
        geometry[label] = verify_geometry(session, label, size, alternate)
        step(
            f"{label}: Top/Bottom/Left/Right/Client, three anchor combinations, Center and readable text"
        )
        return design_oracle(size)["Right+Bottom"].center

    session.d.resize(*BASE)
    switch(session, 2)
    base_button = measured("01-reference", BASE, False)
    session.click(*base_button)
    confirm_tape(session, True, "reference accent toggles")

    large_button = measured("02-expanded", LARGE, True)
    unchanged_after_click(session, base_button, True)
    session.click(*large_button)
    confirm_tape(session, False, "expanded accent toggles only at reflowed target")
    step(
        "large: prior button coordinate inert; new coordinates mutate the rendered tape"
    )

    small_button = measured("03-minimum", MINIMUM, False)
    session.click(*small_button)
    confirm_tape(
        session, True, "minimum accent is reachable without scrolling or clipping"
    )
    step(
        "minimum: moved button visible, clickable and changes the tape without scrolling"
    )

    hidden = switch(session, 1)
    require(
        read_tape(session, hidden) not in TAPE,
        "layout paint remained visible on Controls",
    )
    switch(session, 0)
    switch(session, 2)
    confirm_tape(
        session, True, "alternate accent preserved after leaving and returning"
    )
    step("exclusive tab selection and state persistence across both other tabs")

    returned = measured("04-expanded-again", LARGE, True)
    require(large_button == returned, "window projection drifted from the design")
    unchanged_after_click(session, small_button, True)
    # The same element can be operated a second time at the same coordinates.
    session.click(*returned)
    confirm_tape(
        session, False, "expanded accent still responds after shrink and tab switch"
    )
    step("restore: minimum-size coordinates inert; returned button still works")

    measured("05-reference-again", BASE, False)
    for name in geometry["01-reference"]["text"]:
        samples = [stage["text"][name] for stage in geometry.values()]
        first = samples[0]["relative_ink_box_px"]
        require(
            all(
                all(
                    abs(a - b) <= 2
                    for a, b in zip(first, m["relative_ink_box_px"], strict=True)
                )
                for m in samples
            ),
            f"{name} ink changed size or is clipped across resizes: {samples}",
        )
        # Hover changes the button's background before the next layout frame.
        # Antialias pixels can then cross our ink threshold without any glyph
        # moving. Keep exact bbox/contrast checks and bound this count separately.
        first_count = samples[0]["ink_count"]
        threshold = (
            max(15, round(first_count * 0.12)) if name == "accent_button" else 15
        )
        require(
            all(abs(first_count - m["ink_count"]) <= threshold for m in samples),
            f"{name} ink count changed across resizes: {samples}",
        )
    step(
        "six text elements retain glyph footprint and contrast at every size (no clipping)"
    )


def main(exe):
    bridge = exe.with_name("rune_bridge.dll")
    require(
        exe.is_file() and bridge.is_file(),
        f"expected executable and matching DLL beside it: {exe}",
    )
    out = new_run("layout-adaptive-")
    evidence = {
        "ok": False,
        "exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
        "dll_sha256": hashlib.sha256(bridge.read_bytes()).hexdigest(),
        "geometry": {},
        "steps": [],
    }
    print(out, flush=True)

    def step(v):
        evidence["steps"].append(v)
        print(v, flush=True)

    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        previous = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "window-test")
            evidence["dpi"] = round(s.d.scale() * 96)
            evidence["private_desktop"] = desktop.name
            scenario(s, evidence, step)
            s.finished()
            s = None
            evidence["ok"] = True
        except BaseException as e:
            evidence["failure"] = repr(e)
            raise
        finally:
            if s:
                s.abort()
            if previous:
                win.set_dpi(previous)
            (out / "report.json").write_text(
                json.dumps(evidence, indent=2), encoding="utf-8"
            )


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("exe", type=Path)
    main(cli.parse_args().exe.resolve())
