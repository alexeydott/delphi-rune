"""Independent native Win64 Controls-gallery and Atlas state acceptance.

Run: python tests/acceptance/gallery_native.py build/win64/RuneGuiDemo.exe
Uses only local fixtures and a disposable inactive desktop. No global input or
instrumentation is used; pixel checks exercise the released Rune window.
"""

import ctypes as C
import hashlib
import json
import shutil
import struct
import sys
import time
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import eq, new_run, pixel
from atlas_native_edges import Session, doc, record
from isolated_win32 import TestDesktop
from visual_probe import Frame, require

ATLAS, CONTROLS = (235, 16), (350, 16)
TAB_MARKS = ((235, 32), (350, 32))
ACTIVE_MARK = (0x75, 0xD9, 0xC9)
GALLERY_PAGE = (8, 41, 609, 347)
CANVAS = (183, 166, 510, 336)
ATLAS_IMAGE_AREA = (185, 198, 480, 281)
PATH, OPEN, SAVE = (180, 75), (145, 111), (233, 111)
TITLE, CAPTION, ATLAS_CHECK = (825, 215), (826, 291), (765, 340)
CHECK = (88, 229)
PROGRESS_BOX, LABEL_BOX = (30, 252, 205, 15), (176, 359, 131, 18)
PROGRESS_INK = (0x62, 0xC8, 0xAA)
SELECTED_ROW_INK = (0x27, 0x5C, 0xAD)
IMAGE_RECT = (175, 276, 133, 78)
IMAGE_BOX = (179, 281, 125, 69)
SCROLLS = (
    ("horizontal", (405, 208), False, -5, (350, 195, 510, 37)),
    ("vertical", (391, 320), False, -5, (350, 278, 98, 94)),
    ("two-axis-vertical", (523, 319), False, -5, (480, 278, 399, 94)),
    ("two-axis-horizontal", (523, 319), True, 5, (480, 278, 399, 94)),
)


def region(s, frame, box):
    return frame.region(*s.d.physical(*box[:2]), *s.d.physical(*box[2:]))


def select_tab(s, controls, *, keyboard=False):
    before = s.d.frame()
    if keyboard:
        s.click(*ATLAS)
        s.d.key(ng.VK_TAB)
        time.sleep(0.1)
        s.d.key(ng.VK_RETURN)
    else:
        s.click(*(CONTROLS if controls else ATLAS))
    tag = "controls" if controls else "atlas"
    f = s.d.changed_region(before, GALLERY_PAGE, tag, True)
    tracks = tuple(eq(s.pix(f, *xy), ACTIVE_MARK) for xy in TAB_MARKS)
    require(tracks == (not controls, controls), f"wrong active tab: {tracks}")
    return f


def compare_image(s, directory, name):
    """Match three interior pixels to the scaled, letterboxed source PNG."""
    filename = directory / (name + ".png")
    w, h = struct.unpack_from(">II", filename.read_bytes(), 16)
    source = Frame(filename, (w, h))
    x0, y0, iw, ih = IMAGE_RECT
    z = min(iw / w, ih / h)
    x0 += (iw - z * w) / 2
    y0 += (ih - z * h) / 2

    def matches():
        frame = s.d.frame()
        for x, y in ((80, 40), (410, 60), (20, 110)):
            if not eq(pixel(source, x, y), s.pix(frame, x0 + x * z, y0 + y * z), 6):
                return None
        return frame

    return ng.await_observed(f"rendered {name} PNG", matches)


def close_query(s, button):
    s.d.post(ng.WM_CLOSE)
    modal = ng.await_observed("dirty Atlas queried while Controls are visible", s.modal)
    require(s.wnd_owner(modal[0], 4) == s.d.hwnd, "discard dialog not owned by Rune")
    s.dismiss(modal, button)


def atlas_lifetime(s, step):
    s.d.resize(940, 640)
    cwd = s.out / "window"
    fixture = doc(
        [
            record("First", "first"),
            record("Second", "second", "", False),
            record("Third", "third", "", True),
        ]
    )
    source, dest = cwd / "source.atlas.json", cwd / "changed.atlas.json"
    original = json.dumps(fixture).encode("utf-8")
    source.write_bytes(original)
    s.text(*PATH, source.name)
    s.click(*OPEN)
    first = s.snap("source-loaded")
    s.click(80, 218)
    # Let the posted pointer action reach Rune's focus update before posting the key.
    s.d.stable_frame((10, 198, 143, 45), "first-row-focused")
    s.d.key(ng.VK_DOWN)
    s.d.changed_region(first, ATLAS_IMAGE_AREA, "selected-second-with-keyboard", True)
    title_suffix = " Quartz \u0416\u5149\U0001f9ed"
    caption_suffix = " / revised \u00e9"
    s.text(*TITLE, title_suffix)
    s.text(*CAPTION, caption_suffix)
    s.click(*ATLAS_CHECK)
    s.text(*PATH, dest.name)
    old = s.snap("edited-before-scroll")
    s.wheel(420, 300, -5)
    scrolled = s.d.changed_region(old, CANVAS, "atlas-page-scrolled", True)
    select_tab(s, True, keyboard=True)
    s.click(*SAVE)  # Deliberately target the former location of the hidden Atlas Save.
    require(s.modal() is None and not dest.exists(), "hidden Atlas accepted mouse hit")
    close_query(s, 7)  # IDNO
    require(
        s.d.process.poll() is None and not dest.exists(), "Close/No destroyed draft"
    )
    step(
        "Tab/Return, active marker, hidden Atlas hit rejected; dirty Close/No retained draft"
    )
    select_tab(s, False)
    wanted = region(s, scrolled, CANVAS)
    ng.await_observed(
        "Atlas canvas position on return",
        lambda: region(s, s.d.frame(), CANVAS) == wanted,
    )
    step("Atlas canvas preserved the actual scrolled position")

    s.click(*SAVE)
    ng.await_observed("Save used the preserved path", dest.is_file)
    result = dest.read_bytes()
    actual = json.loads(result.decode("utf-8-sig"))
    expected = fixture["cards"][1] | {
        "title": "Second" + title_suffix,
        "caption": "Paper proof" + caption_suffix,
        "ready": True,
    }
    require(source.read_bytes() == original, "Save overwrote source")
    require(
        actual["cards"] == [fixture["cards"][0], expected, fixture["cards"][2]],
        "Atlas lost selected row, text or checkbox during tab switch",
    )
    step("Atlas preserved row identity, Unicode title/caption, checkbox and typed path")
    s.text(*TITLE, " discard")
    select_tab(s, True)
    close_query(s, 6)  # IDYES
    require(
        s.d.process.wait(8) == 0 and dest.read_bytes() == result,
        "Close/Yes modified saved file",
    )
    step(
        "dirty Close/Yes discarded only the new draft, leaving the saved file unchanged"
    )


def gallery_controls(s, assets, step):
    s.d.resize(940, 640)
    select_tab(s, True)
    compare_image(s, assets, "alpine")
    # From Controls, Tab passes Layout and More before reaching the Gallery edit.
    # Hidden Atlas, Layout and More fields must not intercept keyboard input.
    for _ in range(3):
        s.d.key(ng.VK_TAB)
        time.sleep(0.1)
    s.d.text("\u0416\u5149 \u00e9")
    time.sleep(0.15)
    before = s.d.frame()
    s.d.key(ng.VK_TAB)
    time.sleep(0.15)
    s.d.key(ng.VK_RETURN)
    label = s.d.changed_region(before, LABEL_BOX, "keyboard-caption", True)
    s.click(253, 195)  # Within the disabled example button.
    require(
        region(s, label, LABEL_BOX) == region(s, s.d.frame(), LABEL_BOX),
        "disabled button changed caption",
    )
    s.click(*CHECK)
    ng.await_observed(
        "progress checked fill at 100%",
        lambda: eq(s.pix(s.d.frame(), 150, 259), PROGRESS_INK),
    )
    step(
        "Unicode edit and keyboard action, disabled button inert, checkbox/progress changed"
    )
    s.click(94, 315)
    compare_image(s, assets, "dunes")
    s.click(94, 365)
    result = compare_image(s, assets, "dunes")
    require(
        eq(s.pix(result, 148, 314), SELECTED_ROW_INK),
        "disabled row stole selection",
    )
    step("List selection changes real image pixels; disabled row is inert")

    scrolled_regions = {}
    for name, pos, hw, delta, box in SCROLLS:
        before = s.d.frame()
        s.wheel(*pos, delta, hw)
        f = s.d.changed_region(before, box, name, True)
        require(
            region(s, f, IMAGE_BOX) == region(s, before, IMAGE_BOX),
            "scroll bled into static image",
        )
        scrolled_regions[box] = region(s, f, box)
    select_tab(s, False)
    select_tab(s, True)

    def resumed():
        f = s.d.frame()
        return all(
            region(s, f, box) == image for box, image in scrolled_regions.items()
        )

    ng.await_observed("each gallery scroll position on return", resumed)
    compare_image(s, assets, "dunes")
    step("X, Y, and X+Y scroll and stay put across tabs; gallery image retained")

    s.d.resize(640, 420)
    require(s.d.logical_size() == (640, 420), "unexpected minimum viewport size")
    s.snap("controls-640", GALLERY_PAGE)
    before = s.d.frame()
    s.click(*CHECK)
    f = s.d.changed_region(before, PROGRESS_BOX, "progress-25-at-min-size", True)
    require(not eq(s.pix(f, 150, 259), PROGRESS_INK), "resized checkbox has no effect")
    s.d.post(ng.WM_CLOSE)
    require(s.d.process.wait(8) == 0, "gallery-only edits caused a dirty close")
    step(
        "640 x 420 resize and checkbox work; gallery-only edits don't mark Atlas dirty"
    )


def no_packaged_samples(win, exe, out, step):
    runtime = out / "no-assets-bin"
    runtime.mkdir()
    dest = runtime / exe.name
    shutil.copyfile(exe, dest)
    shutil.copyfile(exe.with_name("rune_bridge.dll"), runtime / "rune_bridge.dll")
    s = Session(win, dest, out / "missing-assets")
    try:
        s.d.resize(940, 640)
        select_tab(s, True)
        before = s.d.frame()
        s.click(*CHECK)
        s.d.changed_region(
            before, PROGRESS_BOX, "missing-art-kept-controls-usable", True
        )
        require(s.modal() is None, "optional resource failure blocked the app")
        s.finished()
    except BaseException:
        s.abort()
        raise
    step("A copied EXE/DLL without the optional sample folder still starts and works")


def run(exe):
    out = new_run("gallery-native-")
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
        previous = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "atlas-draft")
            evidence["dpi"] = round(s.d.scale() * 96)
            atlas_lifetime(s, step)
            s.finished()
            s = None
            s = Session(win, exe, out / "gallery")
            gallery_controls(s, exe.parent / "atlas-samples", step)
            s.finished()
            s = None
            no_packaged_samples(win, exe, out, step)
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
    run(Path(sys.argv[1]).resolve())
