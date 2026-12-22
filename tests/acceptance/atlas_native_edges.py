"""Black-box Field Atlas: native owner, safety of failed loads/saves, all scroll axes and reopen.

Run: python tests/acceptance/atlas_native_edges.py build/win64/RuneGuiDemo.exe
Keys, clicks and scroll events go only to a child on a newly-created inactive desktop.
No global mouse/keyboard, desktop switch or packaged sample modifications.
"""

import base64
import ctypes as C
import ctypes.wintypes as W
import hashlib
import json
import shutil
import sys
import threading
import time
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import eq, new_run, pixel, png_bytes
from isolated_win32 import TestDesktop, api
from visual_probe import Frame, require

TITLE = "Rune FMX - Field Atlas"


class Session:
    def __init__(self, win, exe, out):
        self.out = out
        out.mkdir(parents=True, exist_ok=True)
        self.win = win
        self.d = ng.Demo(win, exe, TITLE, out / "window", [])
        self.d.start()
        self.d.watchdog.cancel()
        self.d.watchdog = threading.Timer(180, self.d.abort_if_own_process_alive)
        self.d.watchdog.daemon = True
        self.d.watchdog.start()
        u = C.WinDLL("user32", use_last_error=True)
        self.child_item = api(u, "GetDlgItem", W.HWND, W.HWND, C.c_int)
        self.client_screen = api(
            u, "ClientToScreen", W.BOOL, W.HWND, C.POINTER(W.POINT)
        )
        self.wnd_owner = api(u, "GetWindow", W.HWND, W.HWND, W.UINT)
        self.klass = api(u, "GetClassNameW", C.c_int, W.HWND, W.LPWSTR, C.c_int)

    def snap(self, name, box=None):
        return self.d.stable_frame(box or (1, 1, 18, 18), name)

    def pix(self, f, x, y):
        return f.pixel(*self.d.physical(x, y))

    def click(self, x, y):
        self.d.click(x, y)
        time.sleep(0.12)

    def text(self, x, y, s, erase=0):
        self.click(x, y)
        self.d.key(ng.VK_END)
        time.sleep(0.04)
        for _ in range(erase):
            self.d.key(ng.VK_BACK)
            time.sleep(0.012)
        self.d.text(s)
        time.sleep(0.15)

    def wheel(self, x, y, ticks, hw=False):
        xx, yy = self.d.physical(x, y)
        p = W.POINT(xx, yy)
        require(self.client_screen(self.d.hwnd, C.byref(p)), "ClientToScreen failed")
        screen_point = ((p.y & 0xFFFF) << 16) | (p.x & 0xFFFF)
        # Windows sends MouseLeave on an inactive desktop. Deliver each point and its wheel
        # together, before the next Leave, without moving the actual desktop pointer.
        for i in range(abs(ticks)):
            self.d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(xx + (i % 2), yy))
            self.d.post(
                0x20E if hw else 0x20A,
                ((120 if ticks > 0 else -120) & 0xFFFF) << 16,
                screen_point,
            )
            time.sleep(0.06)
        time.sleep(0.4)

    def modal(self):
        for h, title in self.win.windows(self.d.process.pid):
            v = C.create_unicode_buffer(256)
            self.klass(h, v, len(v))
            if v.value == "#32770":
                return h, title

    def dismiss(self, dlg, resource):
        h, _ = dlg
        require(self.win.owner(h) == self.d.process.pid, "foreign dialog")
        w = self.child_item(h, resource)
        require(w and self.win.owner(w) == self.d.process.pid, "no owned dialog button")
        require(self.win.post(h, 0x111, resource, w), "dialog click not posted")
        ng.await_observed("dialog dismissed", lambda: not self.win.is_window(h))

    def finished(self):
        if self.d.process.poll() is None:
            self.d.close()
        self.d.watchdog.cancel()
        self.d.process.close()

    def abort(self):
        self.d.watchdog.cancel()
        try:
            if self.d.process.poll() is None:
                self.d.process.kill()
                self.d.process.wait(4)
        finally:
            self.d.process.close()


PNG = png_bytes()
P64 = base64.b64encode(PNG).decode()
TESTTITLE = "Atlas " + chr(0x417) + chr(0x5149) + chr(0x1F3A8)
BG = (0x24, 0x37, 0x4B)


def record(title="Start", key="k0", png=P64, ready=False):
    return {
        "key": key,
        "title": title,
        "caption": "Paper proof",
        "ready": ready,
        "png": png,
    }


def doc(cards):
    return {"format": "rune-field-atlas", "version": 1, "cards": cards}


def check_pixels(s, tag):
    def seen():
        f = s.d.frame()
        a = [s.pix(f, x, 260) for x in (216, 345, 479, 602)]
        r, b, mix, clear = a
        if (
            max(abs(x - y) for x, y in zip(r, (234, 18, 47))) < 4
            and max(abs(x - y) for x, y in zip(b, (22, 49, 224))) < 4
            and max(abs(x - y) for x, y in zip(clear, BG)) < 4
            and mix[0] < 66
            and BG[1] + 35 < mix[1] < 225
            and abs(mix[2] - BG[2]) < 30
        ):
            return f, a

    f, p = ng.await_observed(tag, seen)
    f.save(s.out / (tag + ".png"))
    return p


def run(exe):
    out = new_run("native-")
    evidence = {
        "ok": False,
        "exe_hash": hashlib.sha256(exe.read_bytes()).hexdigest(),
        "dll_hash": hashlib.sha256(
            exe.with_name("rune_bridge.dll").read_bytes()
        ).hexdigest(),
        "steps": [],
    }
    steps = evidence["steps"]
    print(out, flush=True)

    def step(v):
        steps.append(v)
        print(v, flush=True)

    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        prev = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "first")
            evidence["private_desktop"] = desktop.name
            evidence["window_dpi"] = round(s.d.scale() * 96)
            cwd = s.out / "window"
            s.d.resize(940, 640)
            s.snap("00-default")
            step("opened retail entry from unrelated current directory")
            fixture = doc(
                [record(key="::atlas-index-footer"), record("Second", "k1", "", True)]
            )
            (cwd / "in.atlas.json").write_text(
                json.dumps(fixture, ensure_ascii=False), encoding="utf-8"
            )
            (cwd / "bad.atlas.json").write_text("{ nope", encoding="utf-8")
            (cwd / "art.png").write_bytes(PNG)
            (cwd / "bad.png").write_bytes(b"Not a PNG.")
            (cwd / "empty.atlas.json").write_text(json.dumps(doc([])), encoding="utf-8")
            # An empty path should open a genuine, owner-scoped chooser. No GUI edits from the test API.
            s.click(145, 111)
            dlg = ng.await_observed("actual native Open dialog", s.modal, 9)
            evidence["open_dialog_owner_correct"] = s.wnd_owner(dlg[0], 4) == s.d.hwnd
            require(evidence["open_dialog_owner_correct"], "Open not owned by Rune")
            s.dismiss(dlg, 2)
            require(s.d.process.poll() is None, "cancel closed application")
            step("cancelled actual native Open dialog")

            def path(v):
                s.text(190, 75, v, erase=38)

            path("in.atlas.json")
            s.click(145, 111)
            evidence["initial_pixels"] = check_pixels(s, "01-source")
            step("read real document; decoded opaque, half-alpha and transparent bars")
            s.text(826, 216, TESTTITLE, erase=7)
            s.click(761, 390)
            s.click(765, 338)
            s.click(761, 390)
            step("edited Unicode and checked ready")
            filename = "save-" + chr(0x417) + ".atlas.json"
            path(filename)
            s.click(233, 111)
            ng.await_observed(
                "new Unicode output file", lambda: (cwd / filename).is_file()
            )
            good = json.loads((cwd / filename).read_text(encoding="utf-8-sig"))
            assert good["cards"][0]["title"] == TESTTITLE, good
            assert good["cards"][0]["ready"] is True, good
            assert (
                base64.b64decode(good["cards"][0]["png"]) == PNG
                and good["cards"][1] == fixture["cards"][1]
            )
            step("saved real Unicode path, edited first card; second card untouched")
            for path2, x, why in [
                ("bad.atlas.json", 145, "invalid JSON"),
                ("missing.atlas.json", 145, "missing document"),
                ("empty.atlas.json", 145, "empty data"),
                ("bad.png", 335, "invalid bitmap"),
                ("missing\\none.atlas.json", 233, "failed save"),
            ]:
                path(path2)
                s.click(x, 111)
                check_pixels(s, "review-" + why.replace(" ", "-"))
                assert (
                    json.loads((cwd / filename).read_text(encoding="utf-8-sig")) == good
                )
                step(why + " preserved state/file/visible image")
            # Actual bitmap replacement after another visible artwork, same slot reused.
            s.click(300, 608)
            old = s.snap("different-card-art")
            require(
                s.pix(old, 216, 260) != (234, 18, 47), "study button left old bitmap"
            )
            path("art.png")
            s.click(335, 111)
            check_pixels(s, "02-import")
            step("replaced existing visible bitmap at same slot")
            path("proof.png")
            s.click(438, 111)
            ng.await_observed("PNG export", lambda: (cwd / "proof.png").is_file())
            proof = Frame(cwd / "proof.png", (940, 640))
            for x, visible in zip(
                (216, 345, 479, 602), evidence["initial_pixels"], strict=True
            ):
                require(
                    eq(pixel(proof, x, 260), visible),
                    "export omitted or changed the visible illustration",
                )
            step(
                "exported design-size PNG; opaque, transparent and blended image pixels match the live view"
            )
            # Scroll each FMX container and check actual changed pixels. No global pointer or keyboard.
            for name, (x, y, hw, delta), box in [
                ("ribbon", (450, 608, False, -5), (24, 594, 700, 31)),
                ("inspector", (810, 410, False, -6), (740, 185, 158, 285)),
                ("canvas-y", (420, 300, False, -5), (200, 180, 360, 245)),
                ("canvas-x", (420, 300, True, 6), (200, 160, 360, 245)),
            ]:
                before = s.d.frame()
                s.wheel(x, y, delta, hw)
                s.d.changed_region(before, box, name, True)
                step(name + " actual scroll and clip")
            # At minimum/narrow layout, toolbar stays reachable. Test once per real geometry.
            s.d.resize(775, 540)
            s.snap("after-resize")
            path("after.atlas.json")
            s.click(233, 111)
            ng.await_observed(
                "saved after shrink", lambda: (cwd / "after.atlas.json").is_file()
            )
            step("saved after live resize; anchored controls remain actionable")
            s.finished()
            s = None
            # Relocate the actual bytes and re-open in a fresh process with a different CWD.
            s = Session(win, exe, out / "second")
            s.d.resize(940, 640)
            wc = s.out / "window"
            shutil.copyfile(cwd / filename, wc / "moved.atlas.json")
            s.text(190, 75, "moved.atlas.json")
            s.click(145, 111)
            check_pixels(s, "03-independent-reopen")
            s.text(190, 75, "r.atlas.json", 38)
            s.click(233, 111)
            ng.await_observed("second output", lambda: (wc / "r.atlas.json").is_file())
            require(
                json.loads((wc / "r.atlas.json").read_text(encoding="utf-8-sig"))
                == good,
                "portable document changed",
            )
            step(
                "fresh process reopened moved document and round-tripped all fields and image"
            )
            s.text(826, 216, "!", 0)
            s.d.post(ng.WM_CLOSE)
            d = ng.await_observed("unsaved draft close query", s.modal)
            s.dismiss(d, 7)
            require(s.d.process.poll() is None, "no dropped draft")
            s.d.post(ng.WM_CLOSE)
            d = ng.await_observed("second close query", s.modal)
            s.dismiss(d, 6)
            require(s.d.process.wait(8) == 0, "clean exit after discard")
            s.finished()
            s = None
            step("dirty-close No preserved draft, Yes closed only owned app")
            evidence["ok"] = True
        except BaseException as e:
            evidence["failure"] = repr(e)
            raise
        finally:
            if s:
                s.abort()
            if prev:
                win.set_dpi(prev)
            (out / "acceptance.json").write_text(
                json.dumps(evidence, indent=2, ensure_ascii=False), encoding="utf-8"
            )


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve())
