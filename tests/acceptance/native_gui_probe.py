"""Exercise the actual Win64 Rune demo through its own native window.

Uses only the Python standard library. The probe launches a fresh local demo and
targets only that process's HWND; it does not move the real cursor, type into
the foreground application, use the clipboard, or edit the application's state
through a test API. The demo runs on an inactive, disposable desktop to isolate it
from physical keyboard and mouse input. Native window messages deliberately test the WndProc path,
not physical devices, OS keyboard layout switching, or accessibility.
"""

from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
import itertools
import json
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib
from pathlib import Path

from isolated_win32 import TestDesktop, api, check_os
from visual_probe import require

WM_CLOSE = 0x0010
WM_KEYDOWN, WM_KEYUP, WM_CHAR = 0x0100, 0x0101, 0x0102
WM_MOUSEMOVE, WM_LBUTTONDOWN, WM_LBUTTONUP = 0x0200, 0x0201, 0x0202
VK_BACK, VK_TAB, VK_RETURN, VK_END, VK_UP, VK_DOWN = 0x08, 0x09, 0x0D, 0x23, 0x26, 0x28
PW_CLIENTONLY, PW_RENDERFULLCONTENT = 1, 2
SWP_NOMOVE, SWP_NOZORDER, SWP_NOACTIVATE, SWP_ASYNCWINDOWPOS = 2, 4, 16, 0x4000
ATLAS_TITLE = "Rune FMX - Field Atlas"
BLUEPRINT_TITLE = "Rune FMX - independent blueprint"


class BitmapHeader(C.Structure):
    _fields_ = [
        ("size", W.DWORD),
        ("width", W.LONG),
        ("height", W.LONG),
        ("planes", W.WORD),
        ("bits", W.WORD),
        ("compression", W.DWORD),
        ("image_size", W.DWORD),
        ("x_per_meter", W.LONG),
        ("y_per_meter", W.LONG),
        ("colors_used", W.DWORD),
        ("colors_important", W.DWORD),
    ]


class WindowSystem:
    def __init__(self, desktop):
        if not hasattr(C, "windll") or C.sizeof(C.c_void_p) != 8:
            raise OSError("the GUI probe requires Windows x64 Python")
        self.desktop = desktop
        u = C.WinDLL("user32", use_last_error=True)
        g = C.WinDLL("gdi32", use_last_error=True)
        handle = W.HANDLE
        obj = C.c_void_p
        self.visit = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
        self.enum = api(u, "EnumDesktopWindows", W.BOOL, W.HANDLE, self.visit, W.LPARAM)
        self.get_class = api(u, "GetClassNameW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
        self.pid = api(
            u, "GetWindowThreadProcessId", W.DWORD, W.HWND, C.POINTER(W.DWORD)
        )
        self.visible = api(u, "IsWindowVisible", W.BOOL, W.HWND)
        self.is_window = api(u, "IsWindow", W.BOOL, W.HWND)
        self.get_title = api(u, "GetWindowTextW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
        self.get_client = api(u, "GetClientRect", W.BOOL, W.HWND, C.POINTER(W.RECT))
        self.get_outer = api(u, "GetWindowRect", W.BOOL, W.HWND, C.POINTER(W.RECT))
        self.get_dpi = api(u, "GetDpiForWindow", W.UINT, W.HWND)
        self.set_dpi = api(u, "SetThreadDpiAwarenessContext", obj, obj)
        self.set_pos = api(
            u,
            "SetWindowPos",
            W.BOOL,
            W.HWND,
            W.HWND,
            C.c_int,
            C.c_int,
            C.c_int,
            C.c_int,
            W.UINT,
        )
        self.post = api(u, "PostMessageW", W.BOOL, W.HWND, W.UINT, W.WPARAM, W.LPARAM)
        self.map_key = api(u, "MapVirtualKeyW", W.UINT, W.UINT, W.UINT)
        self.print_window = api(u, "PrintWindow", W.BOOL, W.HWND, handle, W.UINT)
        self.create_dc = api(g, "CreateCompatibleDC", handle, handle)
        self.delete_dc = api(g, "DeleteDC", W.BOOL, handle)
        self.create_dib = api(
            g,
            "CreateDIBSection",
            handle,
            handle,
            C.POINTER(BitmapHeader),
            W.UINT,
            C.POINTER(obj),
            handle,
            W.DWORD,
        )
        self.select_obj = api(g, "SelectObject", handle, handle, handle)
        self.delete_obj = api(g, "DeleteObject", W.BOOL, handle)

    def title(self, hwnd):
        text = C.create_unicode_buffer(512)
        self.get_title(hwnd, text, len(text))
        return text.value

    def owner(self, hwnd):
        pid = W.DWORD()
        self.pid(hwnd, C.byref(pid))
        return pid.value

    def windows(self, pid):
        visible = []

        @self.visit
        def visit(hwnd, _):
            if self.visible(hwnd) and self.owner(hwnd) == pid:
                client = W.RECT()
                if not self.get_client(hwnd, C.byref(client)):
                    return True
                # Rune's global event target advertises WS_VISIBLE despite
                # being a zero-area message helper.
                if client.right <= client.left or client.bottom <= client.top:
                    return True
                title = self.title(hwnd)
                if not title:
                    # Windows creates input-indicator companions in the owner
                    # process on an inactive desktop. Never target these.
                    klass = C.create_unicode_buffer(256)
                    self.get_class(hwnd, klass, len(klass))
                    if klass.value in (
                        "UAC_InputIndicatorOverlayWnd",
                        "UAC Input Indicator",
                    ):
                        return True
                visible.append((hwnd, title))
            return True

        C.set_last_error(0)
        enumerated = self.enum(self.desktop.handle, visit, 0)
        if not enumerated and C.get_last_error() != 0:
            check_os(False, "EnumDesktopWindows on isolated test desktop")
        return visible

    def capture(self, hwnd, width, height):
        require(64 <= width <= 5000 and 64 <= height <= 4000, "unexpected client area")
        # A top-down DIB selected into a private DC; PrintWindow knows only our HWND.
        header = BitmapHeader(C.sizeof(BitmapHeader), width, -height, 1, 32)
        pixels = C.c_void_p()
        dc = self.create_dc(None)
        check_os(dc, "CreateCompatibleDC")
        bitmap = None
        old = None
        try:
            bitmap = self.create_dib(dc, C.byref(header), 0, C.byref(pixels), None, 0)
            check_os(bitmap and pixels.value, "CreateDIBSection")
            old = self.select_obj(dc, bitmap)
            check_os(old and old != C.c_void_p(-1).value, "SelectObject")
            check_os(
                self.print_window(hwnd, dc, PW_CLIENTONLY | PW_RENDERFULLCONTENT),
                "PrintWindow client capture",
            )
            raw = C.string_at(pixels, width * height * 4)
        finally:
            if old and old != C.c_void_p(-1).value:
                self.select_obj(dc, old)
            if bitmap:
                self.delete_obj(bitmap)
            self.delete_dc(dc)
        rgb = bytearray(width * height * 3)
        rgb[0::3] = raw[2::4]
        rgb[1::3] = raw[1::4]
        rgb[2::3] = raw[0::4]
        return ClientFrame(width, height, bytes(rgb))


class ClientFrame:
    def __init__(self, width, height, rgb):
        self.width, self.height, self.rgb = width, height, rgb

    def pixel(self, x, y):
        require(
            0 <= x < self.width and 0 <= y < self.height, "pixel outside current client"
        )
        q = (y * self.width + x) * 3
        return tuple(self.rgb[q : q + 3])

    def region(self, x, y, width, height):
        require(
            0 <= x <= self.width - width and 0 <= y <= self.height - height,
            "region outside current client",
        )
        return b"".join(
            self.rgb[(j * self.width + x) * 3 : (j * self.width + x + width) * 3]
            for j in range(y, y + height)
        )

    def bounds(self, color):
        mark = bytes(color)
        x0, y0, x1, y1 = self.width, self.height, -1, -1
        for y in range(self.height):
            row = self.rgb[y * self.width * 3 : (y + 1) * self.width * 3]
            for x in range(self.width):
                if row[x * 3 : x * 3 + 3] == mark:
                    x0, y0 = min(x0, x), min(y0, y)
                    x1, y1 = max(x1, x), max(y1, y)
        return (x0, y0, x1 + 1, y1 + 1) if x1 >= 0 else None

    def is_nonblank(self):
        step = max(1, min(self.width, self.height) // 40)
        sample = {
            self.pixel(x, y)
            for y in range(0, self.height, step)
            for x in range(0, self.width, step)
        }
        return len(sample) >= 4

    def save(self, path):
        def chunk(name, body):
            return (
                struct.pack(">I", len(body))
                + name
                + body
                + struct.pack(">I", zlib.crc32(name + body))
            )

        stride = self.width * 3
        rows = b"".join(
            b"\x00" + self.rgb[i : i + stride] for i in range(0, len(self.rgb), stride)
        )
        hdr = struct.pack(">IIBBBBB", self.width, self.height, 8, 2, 0, 0, 0)
        path.write_bytes(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", hdr)
            + chunk(b"IDAT", zlib.compress(rows))
            + chunk(b"IEND", b"")
        )


def await_observed(label, observation, timeout=6.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        result = observation()
        if result is not None and result is not False:
            return result
        time.sleep(0.06)
    raise AssertionError(f"did not observe {label} within {timeout:g}s")


def pack_pt(x, y):
    require(0 <= x < 32768 and 0 <= y < 32768, "invalid client input coordinates")
    return x | (y << 16)


class Demo:
    def __init__(self, win, exe, title, evidence, arguments, *, metric_suffix=False):
        self.win, self.title, self.evidence = win, title, evidence
        self.metric_suffix = metric_suffix
        evidence.mkdir()
        self.process = win.desktop.spawn(exe, arguments, evidence)
        self.input_units = []
        self.hwnd = None
        # If the owned app hangs during PrintWindow, close only that child, no other process.
        self.watchdog = threading.Timer(45.0, self.abort_if_own_process_alive)
        self.watchdog.daemon = True
        self.watchdog.start()

    def abort_if_own_process_alive(self):
        if self.process.poll() is None:
            self.process.kill()

    def title_matches(self, title):
        return title == self.title or (self.metric_suffix and title.startswith(self.title + " | "))

    def start(self):
        def known_window():
            require(
                self.process.poll() is None,
                f"isolated GUI exited too early: {self.process.poll()}",
            )
            found = self.win.windows(self.process.pid)
            if not found:
                return None
            require(
                not any(title.endswith(" - error") for _, title in found),
                f"isolated GUI opened an error dialog for {self.title}",
            )
            expected = []
            for hwnd, title in found:
                if not self.title_matches(title):
                    continue
                klass = C.create_unicode_buffer(256)
                self.win.get_class(hwnd, klass, len(klass))
                if klass.value == "RuneWindow":
                    expected.append(hwnd)
            if not expected:
                return None
            # The OS can add an owner-PID input flyout. Require the exact
            # Rune class and title, never target the flyout or a second window.
            require(len(expected) == 1, f"ambiguous visible Rune window: {found}")
            return expected[0]

        self.hwnd = await_observed(
            f"the named window of launched PID {self.process.pid}", known_window, 10.0
        )

    def check_target(self):
        require(
            self.process.poll() is None
            and self.hwnd
            and self.win.is_window(self.hwnd)
            and self.win.owner(self.hwnd) == self.process.pid
            and self.title_matches(self.win.title(self.hwnd)),
            "owned Rune window vanished or changed",
        )

    def client(self):
        self.check_target()
        rect = W.RECT()
        check_os(self.win.get_client(self.hwnd, C.byref(rect)), "GetClientRect")
        return rect.right - rect.left, rect.bottom - rect.top

    def scale(self):
        self.check_target()
        dpi = self.win.get_dpi(self.hwnd)
        check_os(dpi, "GetDpiForWindow")
        return dpi / 96.0

    def physical(self, x, y):
        scale = self.scale()
        return round(x * scale), round(y * scale)

    def logical_size(self):
        width, height = self.client()
        scale = self.scale()
        return round(width / scale), round(height / scale)

    def resize(self, width, height):
        self.check_target()
        current = self.client()
        outer = W.RECT()
        check_os(self.win.get_outer(self.hwnd, C.byref(outer)), "GetWindowRect")
        dest = self.physical(width, height)
        w = dest[0] + (outer.right - outer.left) - current[0]
        h = dest[1] + (outer.bottom - outer.top) - current[1]
        flags = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS
        check_os(
            self.win.set_pos(self.hwnd, None, 0, 0, w, h, flags),
            "SetWindowPos owned demo",
        )
        await_observed(
            f"resize to logical {width} x {height}",
            lambda: all(
                abs(a - b) <= 2
                for a, b in zip(self.logical_size(), (width, height), strict=True)
            ),
        )

    def post(self, msg, wparam=0, lparam=0):
        self.check_target()
        check_os(
            self.win.post(self.hwnd, msg, wparam, lparam),
            f"PostMessage({msg:#x}) to owned demo",
        )

    def click(self, x, y):
        x, y = self.physical(x, y)
        w, h = self.client()
        require(x < w and y < h, "input target is beyond current client area")
        pt = pack_pt(x, y)
        # Deliver separately paced motion, down, and up like an ordinary click.
        # Posted messages bypass the real cursor queue; do not pile three clicks
        # and a focus change into one native input batch.
        self.post(WM_MOUSEMOVE, 0, pt)
        time.sleep(0.055)
        self.post(WM_LBUTTONDOWN, 1, pt)
        time.sleep(0.045)
        self.post(WM_LBUTTONUP, 0, pt)

    def key(self, vk):
        self.check_target()
        scan = (self.win.map_key(vk, 0) & 0xFF) << 16
        extended = 1 << 24 if vk in (VK_END, VK_UP, VK_DOWN) else 0
        self.post(WM_KEYDOWN, vk, scan | extended | 1)
        self.post(WM_KEYUP, vk, scan | extended | (3 << 30) | 1)

    def text(self, text):
        # Keep a supplementary character's UTF-16 pair contiguous. Separate
        # logical keystrokes, as with human typing, without using the clipboard.
        for scalar in text:
            for (u,) in struct.iter_unpack("<H", scalar.encode("utf-16-le")):
                self.post(WM_CHAR, u, 1)
                self.input_units.append(u)
            time.sleep(0.018)

    def frame(self):
        self.check_target()
        w, h = self.client()
        return self.win.capture(self.hwnd, w, h)

    def save_frame(self, name):
        frame = await_observed("colored client rendering", self.visible_frame)
        frame.save(self.evidence / (name + ".png"))
        return frame

    def visible_frame(self):
        frame = self.frame()
        return frame if frame.is_nonblank() else None

    def changed_region(self, before, box, name, stable=False):
        x, y = self.physical(*box[:2])
        w, h = self.physical(*box[2:])
        old = before.region(x, y, w, h)
        last = None
        since = 0.0

        def new_snapshot():
            nonlocal last, since
            frame = self.visible_frame()
            if frame is not None:
                current = frame.region(x, y, w, h)
                # A blinking one-pixel caret is not proof that the words changed.
                pixels = sum(
                    old[i : i + 3] != current[i : i + 3] for i in range(0, len(old), 3)
                )
                if pixels > 32:
                    if current != last:
                        last, since = current, time.monotonic()
                    if not stable or time.monotonic() - since > 0.15:
                        return frame
            return None

        after = await_observed(name, new_snapshot)
        after.save(self.evidence / (name + ".png"))
        return after

    def stable_frame(self, box, name):
        x, y = self.physical(*box[:2])
        w, h = self.physical(*box[2:])
        last = None
        since = 0.0

        def observed():
            nonlocal last, since
            frame = self.visible_frame()
            if frame is None:
                return None
            region = frame.region(x, y, w, h)
            if region != last:
                last, since = region, time.monotonic()
            return frame if time.monotonic() - since > 0.15 else None

        frame = await_observed(name, observed)
        frame.save(self.evidence / (name + ".png"))
        return frame

    def restored_region(self, reference, box, name):
        x, y = self.physical(*box[:2])
        w, h = self.physical(*box[2:])
        expected = reference.region(x, y, w, h)

        def same_snapshot():
            frame = self.visible_frame()
            if frame is not None and frame.region(x, y, w, h) == expected:
                return frame
            return None

        after = await_observed(name, same_snapshot)
        after.save(self.evidence / (name + ".png"))
        return after

    def close(self):
        self.post(WM_CLOSE)
        code = self.process.wait(timeout=10)
        require(
            code == 0,
            f"isolated window close returned {code}",
        )
        require(
            not self.win.is_window(self.hwnd)
            or self.win.owner(self.hwnd) != self.process.pid,
            "owned HWND still exists after the application exited",
        )

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.watchdog.cancel()
        self.watchdog.join(timeout=2.0)
        try:
            if self.process.poll() is None and self.hwnd:
                try:
                    self.close()
                except (AssertionError, OSError, subprocess.TimeoutExpired):
                    pass
        finally:
            try:
                self.abort_if_own_process_alive()
                self.process.wait(timeout=5)
                trace = {"utf16_units_posted": self.input_units}
                (self.evidence / "native-input.json").write_text(
                    json.dumps(trace, indent=2), encoding="utf-8"
                )
            finally:
                self.process.close()


def load_report(path):
    require(path.is_file(), "normal close produced no Delphi report")
    return json.loads(path.read_text(encoding="utf-8-sig"))


def wave_retired_arguments(win, exe, result):
    evidence = result / "retired-arguments"
    evidence.mkdir()
    report = evidence / "should-not-exist.json"
    codes = {}
    for arguments in (["--contacts"], ["--report", str(report)], ["--unknown"]):
        child = win.desktop.spawn(exe, arguments, evidence)
        try:

            def exit_without_window(child=child, switch=arguments[0]):
                visible = win.windows(child.pid)
                require(not visible, f"{switch} opened a GUI: {visible}")
                return child.poll()

            code = await_observed(
                f"argument rejection for {arguments[0]}", exit_without_window, 5.0
            )
            require(code == 2, f"{arguments[0]} returned {code} instead of 2")
            codes[arguments[0]] = code
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(5)
            child.close()
    require(not report.exists(), "retired report mode wrote a file")
    # Also verify that rejecting the switches is not just hiding the old GUI.
    binary = exe.read_bytes()
    for name in ("Delphi contacts", "ContactLayoutForm", "Grace Hopper"):
        require(
            all(name.encode(codec) not in binary for codec in ("utf-8", "utf-16-le")),
            f"old demo resource is still linked: {name}",
        )
    return {"exit_codes": codes, "no_report": True, "old_resources_absent": True}


def wave_smoke(win, exe, result):
    with Demo(win, exe, ATLAS_TITLE, result / "smoke", []) as d:
        d.start()
        initial = d.logical_size()
        initial_frame = d.save_frame("01-atlas")
        dpi = round(d.scale() * 96)
        require(
            initial[0] >= 800 and initial[1] >= 500,
            f"unexpected startup client size {initial}",
        )
        d.resize(640, 420)
        narrow = d.save_frame("02-narrow")
        require(
            narrow.width < initial_frame.width and narrow.height < initial_frame.height,
            "native client capture did not resize in both directions",
        )
        d.resize(*initial)
        reopened = d.save_frame("03-restored")
        require(
            (reopened.width, reopened.height)
            == (initial_frame.width, initial_frame.height),
            "restored client did not recapture at initial size",
        )
        d.close()
    return {
        "mode": "atlas",
        "startup_client": initial,
        "narrow_client": (640, 420),
        "dpi": dpi,
    }


def wave_blueprint(win, exe, result):
    final = {}
    for variant, offset in (("base", 0), ("moved", 135)):
        evidence = result / f"blueprint-{variant}"
        report = evidence / "blueprint.json"
        with Demo(win, exe, BLUEPRINT_TITLE, evidence, [variant, str(report)]) as d:
            d.start()
            first = d.save_frame("01-painted")
            actual = first.bounds((200, 36, 110))
            expected = (*d.physical(30 + offset, 25), *d.physical(60 + offset, 45))
            require(
                actual is not None
                and all(abs(a - b) <= 2 for a, b in zip(actual, expected, strict=True)),
                f"Delphi [{variant}] marker at {actual}, expected {expected}",
            )
            if offset:
                # The original button location should now be empty. This click
                # verifies hit-test geometry, not only the pixels that moved.
                d.click(44, 160)
            d.click(60 + offset, 106)
            focused = d.save_frame("01b-edit-focused")
            d.text("Тест 😃")
            typed = d.changed_region(
                focused, (38 + offset, 96, 178, 24), "02-typed", stable=True
            )
            d.click(52 + offset, 160)
            d.changed_region(
                typed, (30 + offset, 57, 205, 20), "03-delphi-changed-label"
            )
            d.close()
        summary = load_report(report)
        require(
            summary["blueprint_offset"] == offset and summary["button_presses"] == 1,
            f"generic Delphi blueprint click moved incorrectly: {summary}",
        )
        expected = "Тест 😃"
        observed = summary["observed_edits"]
        units = [u for (u,) in struct.iter_unpack("<H", expected.encode("utf-16-le"))]
        sent = load_report(evidence / "native-input.json")["utf16_units_posted"]
        require(sent == units, "probe did not post the exact intended UTF-16 units")
        require(
            summary["edit_text"] == expected
            and observed
            and observed[-1] == expected
            and all(expected.startswith(value) for value in observed)
            and all(len(a) < len(b) for a, b in itertools.pairwise(observed)),
            f"arbitrary FMX edit had incorrect callbacks: {summary}",
        )
        require(
            summary["label"] == "Handled by Delphi 1",
            "generic OnClick did not change Delphi-owned label",
        )
        final[variant] = {"native_marker": actual, **summary}
    return final


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "exe", type=Path, help="paired RuneGuiDemo.exe from the Win64 build"
    )
    parser.add_argument("--out", type=Path, default=Path("target/review-results/gui"))
    parser.add_argument("--wave", choices=("smoke", "blueprint", "all"), default="all")
    parser.add_argument(
        "--blueprint-exe",
        type=Path,
        help="independent compiled RuneGuiBlueprintProbe.exe beside matching DLL",
    )
    parser.add_argument(
        "--headless-exe", type=Path, help="run full headless regression as well"
    )
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    require(
        exe.name.lower() == "runeguidemo.exe"
        and exe.with_name("rune_bridge.dll").is_file(),
        "select RuneGuiDemo.exe beside its paired rune_bridge.dll",
    )
    args.out.mkdir(parents=True, exist_ok=True)
    result = Path(tempfile.mkdtemp(prefix="run-", dir=args.out)).resolve()
    with TestDesktop() as desktop:
        win = WindowSystem(desktop)
        previous = win.set_dpi(C.c_void_p(-4))  # DPI-aware only in this test thread.
        try:
            return main_on_desktop(args, exe, result, win)
        finally:
            if previous:
                win.set_dpi(previous)


def main_on_desktop(args, exe, result, win):
    try:
        confirmations = {}
        if args.wave in ("smoke", "all"):
            confirmations["retired_arguments"] = wave_retired_arguments(
                win, exe, result
            )
            confirmations["smoke"] = wave_smoke(win, exe, result)
        if args.wave == "blueprint" or args.wave == "all" and args.blueprint_exe:
            require(
                args.blueprint_exe is not None,
                "--blueprint-exe is required for the blueprint wave",
            )
            blueprint = args.blueprint_exe.resolve(strict=True)
            require(
                blueprint.name.lower() == "runeguiblueprintprobe.exe"
                and blueprint.with_name("rune_bridge.dll").read_bytes()
                == exe.with_name("rune_bridge.dll").read_bytes(),
                "fixture must be beside the byte-identical tested DLL",
            )
            confirmations["blueprint"] = wave_blueprint(win, blueprint, result)
        if args.headless_exe:
            check = subprocess.run(
                [
                    sys.executable,
                    str(Path(__file__).with_name("visual_probe.py")),
                    str(exe.with_name("rune_bridge.dll")),
                    "--demo-exe",
                    str(args.headless_exe.resolve(strict=True)),
                    "--out",
                    str(result / "headless"),
                ],
                capture_output=True,
                timeout=60,
                check=False,
            )
            (result / "headless.log").write_bytes(check.stdout + check.stderr)
            require(
                check.returncode == 0,
                "headless regression failed; see headless.log",
            )
            confirmations["headless"] = True
    except (
        AssertionError,
        OSError,
        ValueError,
        subprocess.TimeoutExpired,
    ) as error:
        (result / "failure.txt").write_text(str(error), encoding="utf-8")
        print("FAIL:", error, "\nEvidence:", result)
        return 1
    (result / "report.json").write_text(
        json.dumps(confirmations, indent=2), encoding="utf-8"
    )
    # The blueprint fixture contains non-BMP text; Windows consoles may use cp1251.
    # The saved UTF-8 evidence remains exact, and a passing test must not fail while reporting.
    print(
        "PASS:",
        args.wave,
        json.dumps(confirmations, ensure_ascii=True),
        "\nEvidence:",
        result,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
