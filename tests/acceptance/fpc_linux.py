"""Smoke test the real Free Pascal ELF example and, optionally, its private X11 window.

python -B tests/acceptance/fpc_linux.py build/linux-x64/rune-fpc-demo --native
"""

from __future__ import annotations

import argparse
import ctypes as C
import json
import os
import re
import subprocess as SP
import sys
import tempfile
import time
from pathlib import Path

from visual_probe import Frame, require

TITLE = "Rune FPC - Notebook"
SELECTED = 0x2362BA  # resolved Dark selected_row role


def poll(label, observe, seconds=8.0):
    stop = time.monotonic() + seconds
    while time.monotonic() < stop:
        value = observe()
        if value:
            return value
        time.sleep(0.055)
    raise AssertionError(f"did not observe {label}")


def elf_scope():
    env = os.environ.copy()
    env.pop("LD_LIBRARY_PATH", None)
    return env


def headless(exe, out):
    png = out / "fpc-preview.png"
    env = elf_scope()
    for name in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
        env.pop(name, None)
    completed = SP.run([exe, "--theme", "dark", "--png", png], env=env, cwd=out, check=True,
                       capture_output=True, text=True, timeout=30)
    require("headless PASS" in completed.stdout, "the FPC-owned checks did not pass")
    frame = Frame(png, (760, 440))
    # The footer shares the header role. Check the header's own corners instead of a whole-image bbox.
    dark_header = bytes.fromhex("192331")
    for x,y in [(27,22),(730,72),(500,45)]:
        require(frame.crop((x,y,x+1,y+1))[:3] == dark_header, "dark header did not reach actual pixels")
    for x,y in [(16,48),(747,48)]:
        require(frame.crop((x,y,x+1,y+1))[:3] != dark_header, "header extended beyond its authored bounds")
    light_png=out/"fpc-preview-light.png"
    SP.run([exe,"--png",light_png,"--theme","light"],env=env,cwd=out,check=True,capture_output=True,timeout=30)
    light=Frame(light_png,(760,440))
    require(light.crop((500,45,501,46))[:3]==bytes.fromhex("e7edf5"), "explicit light PNG palette not applied")
    require(light.crop((600,240,601,241))[:3]==bytes.fromhex("d1e4fa"), "leftover dark selected row in light output")
    # Selected note is the 3rd list row, away from text and rounded corners.
    require(frame.crop((600, 240, 601, 241))[:3] == bytes((35, 98, 186)),
            "FPC add/select dispatch did not paint the third row selected")
    require(frame.crop((30, 37, 300, 58)).count(bytes((243, 246, 250))) > 20,
            "Rune did not paint the Pascal-authored heading glyphs")
    return {"size": [760, 440], "header": True, "glyphs": True, "selected_row": 2}


def xinfo(window_name):
    result = SP.run(["xwininfo", "-name", window_name], check=False,
                    capture_output=True, text=True, timeout=3)
    if result.returncode:
        return None
    def field(pattern, base=10):
        return int(re.search(pattern, result.stdout).group(1), base)
    try:
        return (field(r"Window id: (0x[0-9a-f]+)", 16),
                field(r"Absolute upper-left X:\s*(-?\d+)"),
                field(r"Absolute upper-left Y:\s*(-?\d+)"),
                field(r"Width:\s*(\d+)"), field(r"Height:\s*(\d+)"))
    except AttributeError as ex:
        raise AssertionError("xwininfo did not report client geometry") from ex


def fn(dll, name, result, *args):
    func = getattr(dll, name)
    func.restype = result
    func.argtypes = args
    return func


D = C.c_void_p
Window = C.c_ulong
Atom = C.c_ulong
I = C.c_int
U = C.c_uint


class Payload(C.Union):
    _fields_ = [("bytes", C.c_char * 20), ("shorts", C.c_short * 10),
                ("longs", C.c_long * 5)]


class ClientMessage(C.Structure):
    _fields_ = [("type", I), ("serial", C.c_ulong), ("send_event", I),
                ("display", D), ("window", Window), ("message_type", Atom),
                ("format", I), ("data", Payload)]


class XEvent(C.Union):
    _fields_ = [("client", ClientMessage), ("pad", C.c_long * 24)]


class PrivateX:
    def __init__(self):
        # This is intentionally limited to xvfb-run, never the WSLg/user desktop.
        require(os.environ.get("RUNE_FPC_XVFB_CHILD") == "1"
                and re.fullmatch(r":[1-9]\d+(?:\.0)?", os.environ.get("DISPLAY", ""))
                and os.environ.get("XAUTHORITY"), "run this test through xvfb-run")
        x = C.CDLL("libX11.so.6")
        xtst = C.CDLL("libXtst.so.6")
        self.d = fn(x, "XOpenDisplay", D, C.c_char_p)(None)
        require(self.d, "private X11 server did not start")
        self.close_display = fn(x, "XCloseDisplay", I, D)
        self.sync = fn(x, "XSync", I, D, I)
        self.focus = fn(x, "XSetInputFocus", I, D, Window, I, C.c_ulong)
        self.resize = fn(x, "XResizeWindow", I, D, Window, U, U)
        self.get_image = fn(x, "XGetImage", D, D, Window, I, I, U, U, C.c_ulong, I)
        self.get_pixel = fn(x, "XGetPixel", C.c_ulong, D, I, I)
        self.destroy_image = fn(x, "XDestroyImage", I, D)
        self.keysym = fn(x, "XStringToKeysym", C.c_ulong, C.c_char_p)
        self.keycode = fn(x, "XKeysymToKeycode", C.c_ubyte, D, C.c_ulong)
        self.intern = fn(x, "XInternAtom", Atom, D, C.c_char_p, I)
        self.send = fn(x, "XSendEvent", I, D, Window, I, C.c_long, C.POINTER(XEvent))
        self.motion = fn(xtst, "XTestFakeMotionEvent", I, D, I, I, I, C.c_ulong)
        self.button = fn(xtst, "XTestFakeButtonEvent", I, D, U, I, C.c_ulong)
        self.key = fn(xtst, "XTestFakeKeyEvent", I, D, U, I, C.c_ulong)

    def verify_window(self, win, proc):
        pid = SP.check_output(["xprop", "-id", hex(win), "_NET_WM_PID"], text=True, timeout=3)
        require(re.search(rf"=\s*{proc.pid}\s*$", pid), "the window does not belong to the test process")

    def move(self, win, x, y):
        current = xinfo(TITLE)
        require(current and current[0] == win, "window changed before input")
        _, ox, oy, w, h = current
        require(0 <= x < w and 0 <= y < h, "point outside client bounds")
        self.motion(self.d, -1, ox + x, oy + y, 0)
        self.sync(self.d, 0)

    def click(self, win, x, y):
        self.focus(self.d, win, 2, 0)
        self.move(win, x, y)
        self.button(self.d, 1, 1, 0)
        self.sync(self.d, 0)
        time.sleep(0.065)
        self.button(self.d, 1, 0, 0)
        self.sync(self.d, 0)
        time.sleep(0.085)

    def type_ascii(self, text):
        for char in text:
            keysym = self.keysym((b"space" if char == " " else char.encode("ascii")))
            key = self.keycode(self.d, keysym)
            require(key, f"unknown private X11 key: {char!r}")
            self.key(self.d, key, 1, 0)
            self.key(self.d, key, 0, 0)
            self.sync(self.d, 0)
            time.sleep(0.04)

    def pixel(self, win, x, y):
        image = self.get_image(self.d, win, x, y, 1, 1, C.c_ulong(-1).value, 2)
        require(image, "could not capture the native Rune drawable")
        try:
            return self.get_pixel(image, 0, 0) & 0xFFFFFF
        finally:
            self.destroy_image(image)

    def close(self, win):
        event = XEvent()
        event.client.type = 33
        event.client.display = self.d
        event.client.window = win
        event.client.format = 32
        event.client.message_type = self.intern(self.d, b"WM_PROTOCOLS", 0)
        event.client.data.longs[0] = self.intern(self.d, b"WM_DELETE_WINDOW", 0)
        require(self.send(self.d, win, 0, 0, C.byref(event)), "could not request normal close")
        self.sync(self.d, 0)


def native(exe, out):
    x = PrivateX()
    report, log = out / "native-report.json", out / "native.log"
    proc = None
    win = None
    try:
        with log.open("wb") as stream:
            proc = SP.Popen([exe, "--gui", "--theme", "dark", "--report", report], cwd=out,
                            env=elf_scope(), stdout=stream, stderr=stream)
            win = poll("the real Rune FPC X11 window", lambda: xinfo(TITLE))[0]
            x.verify_window(win, proc)
            require(xinfo(TITLE)[3:] == (760, 440), "native initial logical size differs")
            poll("the native dark header", lambda: x.pixel(win,460,48)==0x192331)
            x.click(win,618,48)
            poll("the native light button",lambda:x.pixel(win,460,48)==0xe7edf5)
            x.click(win,684,48)
            poll("the native dark button",lambda:x.pixel(win,460,48)==0x192331)
            x.verify_window(win,proc)
            x.resize(x.d, win, 680, 430)
            x.sync(x.d, 0)
            poll("a real native resize", lambda: xinfo(TITLE)[3:] == (680, 430))
            # The header stretches to keep the 18-pixel right margin.
            poll("resized Rune header", lambda: x.pixel(win, 659, 48) == 0x192331
                 and x.pixel(win, 666, 48) != 0x192331)
            # Edit through actual XTest input; unlike the headless smoke, no ABI
            # test-event shortcut is involved.
            x.click(win, 115, 167)
            x.type_ascii("native smoke")
            x.click(win, 65, 216)
            poll("native save selecting row three", lambda: x.pixel(win, 560, 242) == SELECTED)
            x.click(win, 440, 158)
            x.move(win, 30, 48)  # test canonical selection color, not hover
            poll("click selecting row one", lambda: x.pixel(win, 560, 158) == SELECTED)
            x.click(win, 213, 216)
            poll("native delete removing third row", lambda: x.pixel(win, 560, 158) == 0x26354A
                 and x.pixel(win, 560, 242) == 0x202936)
            x.click(win, 440, 199)
            x.move(win, 30, 48)
            poll("click selecting moved row two", lambda: x.pixel(win, 560, 199) == SELECTED)
            x.close(win)
            require(proc.wait(timeout=12) == 0, "FPC did not return normally from Rune window")
        model = json.loads(report.read_text(encoding="utf-8"))
        require(model["theme"]=="Dark", "unrelated input changed selected theme")
        require(model["notes"] == [{"id": 2, "text": "Second note"},
                                   {"id": 3, "text": "native smoke"}],
                f"the Pascal model did not receive user actions: {model}")
        require(model["draft"] == "native smoke" and model["change_count"] > 0
                and model["save_count"] == 1 and model["delete_count"] == 1
                and model["selection_count"] == 2,
                f"unexpected native event or round-trip evidence: {model}")
        return {"resize": [680, 430], "model": model}
    except Exception as error:
        details = ""
        if win and proc is not None and proc.poll() is None:
            current = xinfo(TITLE)
            if current and current[0] == win:
                try:
                    details = " row colors=" + str([
                        hex(x.pixel(win, 560, y)) for y in (158, 199, 242)
                    ])
                    x.close(win)
                    proc.wait(timeout=5)
                except (AssertionError, SP.TimeoutExpired):
                    pass
        if report.is_file():
            details += f" model={report.read_text(encoding='utf-8')}"
        if log.is_file():
            details += f" Rune log={log.read_text(errors='replace')}"
        raise AssertionError(f"{error};{details}") from error
    finally:
        if proc is not None and proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except SP.TimeoutExpired:
                proc.kill()
                proc.wait()
        x.close_display(x.d)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--out", type=Path, default=Path("target/linux/acceptance"))
    parser.add_argument("--native", action="store_true", help="also open an isolated Xvfb window")
    parser.add_argument("--_xvfb_child", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    if args._xvfb_child:
        print(json.dumps(native(exe, args.out.resolve(strict=True)), ensure_ascii=True))
        return
    args.out.mkdir(exist_ok=True, parents=True)
    out = Path(tempfile.mkdtemp(prefix="run-", dir=args.out)).resolve()
    summary = {"headless": headless(exe, out)}
    if args.native:
        env = elf_scope()
        for key in ("WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
            env.pop(key, None)
        env["RUNE_UNIX_BACKEND"] = "x11"
        env["RUNE_FPC_XVFB_CHILD"] = "1"
        result = SP.run(["xvfb-run", "-a", "-s", "-screen 0 1280x800x24 -nolisten tcp",
                         sys.executable, "-B", str(Path(__file__).resolve()), str(exe),
                         "--out", str(out), "--_xvfb_child"],
                        env=env, capture_output=True, text=True, timeout=60)
        require(result.returncode == 0, f"isolated native probe failed: {result.stderr}")
        summary["native"] = json.loads(result.stdout)
    (out / "report.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"FPC/Linux acceptance: {out / 'report.json'}")


if __name__ == "__main__":
    main()
