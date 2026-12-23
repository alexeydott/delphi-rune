"""Exercise a real Rune Ribbon and FMX siblings through their PID on an inactive Win32 desktop.

Build RuneHybridFmx for Win64 with WithAutopilot=true first. This probe combines native
addressed HWND messages with the PID-scoped Autopilot MCP; it never drives the user's cursor.
Use WGC separately to qualify compositor output (PrintWindow is not an equivalent test).
"""
from __future__ import annotations

import argparse
import asyncio
import ctypes as C
import ctypes.wintypes as W
import json
import os
import time
from hashlib import file_digest
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

from autopilot_support import TestDesktop, WindowSystem, json_call
from isolated_win32 import api
from native_gui_probe import await_observed


def artifact(path):
    with path.open("rb") as stream:
        return {"name": path.name, "sha256": file_digest(stream, "sha256").hexdigest()}


class GuiThreadInfo(C.Structure):
    _fields_ = [("size", W.DWORD), ("flags", W.DWORD), ("active", W.HWND),
                ("focus", W.HWND), ("capture", W.HWND), ("menu", W.HWND),
                ("move", W.HWND), ("caret", W.HWND), ("rect", W.RECT)]


class Windows:
    def __init__(self, desktop, pid):
        self.sys = WindowSystem(desktop)
        self.u = C.WinDLL("user32", use_last_error=True)
        self.pid = pid
        self.enum_children = api(self.u, "EnumChildWindows", W.BOOL, W.HWND, self.sys.visit, W.LPARAM)
        self.get_parent = api(self.u, "GetParent", W.HWND, W.HWND)
        self.show = api(self.u, "ShowWindow", W.BOOL, W.HWND, C.c_int)
        self.get_info = api(self.u, "GetGUIThreadInfo", W.BOOL, W.DWORD, C.POINTER(GuiThreadInfo))
        self.send = api(self.u, "SendMessageTimeoutW", W.LPARAM, W.HWND, W.UINT, W.WPARAM, W.LPARAM,
                        W.UINT, W.UINT, C.POINTER(C.c_size_t))
        self.attach_input = api(self.u, "AttachThreadInput", W.BOOL, W.DWORD, W.DWORD, W.BOOL)
        self.get_keys = api(self.u, "GetKeyboardState", W.BOOL, C.POINTER(C.c_ubyte))
        self.set_keys = api(self.u, "SetKeyboardState", W.BOOL, C.POINTER(C.c_ubyte))
        self.thread = desktop.get_thread
        self.sys.set_dpi(C.c_void_p(-4))

    def class_name(self, hwnd):
        b = C.create_unicode_buffer(256)
        self.sys.get_class(hwnd, b, len(b))
        return b.value

    def form(self):
        for hwnd, _ in self.sys.windows(self.pid):
            if self.class_name(hwnd) == "FMTHybridFmxForm":
                return hwnd

    def child(self, parent, kind):
        matches = []

        @self.sys.visit
        def visit(hwnd, _):
            if self.sys.owner(hwnd) == self.pid and self.class_name(hwnd) == kind:
                matches.append(hwnd)
            return True

        self.enum_children(parent, visit, 0)
        if len(matches) == 1:
            return matches[0]

    def client(self, hwnd):
        r = W.RECT()
        assert self.sys.get_client(hwnd, C.byref(r))
        return r.right, r.bottom

    def focus(self, form):
        info = GuiThreadInfo()
        info.size = C.sizeof(info)
        assert self.get_info(self.sys.pid(form, None), C.byref(info))
        return info.focus

    def message(self, hwnd, kind, wp=0, lp=0):
        assert self.sys.owner(hwnd) == self.pid
        res = C.c_size_t()
        if not self.send(hwnd, kind, wp, lp, 2, 1500, C.byref(res)):
            raise OSError(C.get_last_error(), "SendMessageTimeoutW")
        return res.value

    def click(self, hwnd, x, y):
        dpi = self.sys.get_dpi(hwnd)
        x, y = round(x * dpi / 96), round(y * dpi / 96)
        wh = self.client(hwnd)
        assert 0 <= x < wh[0] and 0 <= y < wh[1]
        lp = y << 16 | x
        assert self.sys.post(hwnd, 0x200, 0, lp)
        assert self.sys.post(hwnd, 0x201, 1, lp)
        time.sleep(0.035)
        assert self.sys.post(hwnd, 0x200, 1, lp)
        assert self.sys.post(hwnd, 0x202, 0, lp)
        time.sleep(0.07)

    def key(self, hwnd, vk, shift=False):
        # Win32 derives Shift state from the GUI thread input queue, not from KEYDOWN's wParam.
        # The fixture runs on our private desktop, never on the user's input queue.
        ours, theirs = self.thread(), self.sys.pid(hwnd, None)
        assert self.attach_input(ours, theirs, True), C.get_last_error()
        before, active = (C.c_ubyte * 256)(), (C.c_ubyte * 256)()
        try:
            assert self.get_keys(before)
            C.memmove(active, before, len(before))
            active[0x10] = active[0xA0] = 0x80 if shift else 0
            alt_tap = vk == 0x12
            if alt_tap:
                active[0x12] = active[0xA4] = 0x80
            assert self.set_keys(active)
            lp = 1 | (self.sys.map_key(vk, 0) << 16)
            self.message(hwnd, 0x104 if alt_tap else 0x100, vk, lp | (0x20000000 if alt_tap else 0))
            if alt_tap:
                active[0x12] = active[0xA4] = 0
                assert self.set_keys(active)
            self.message(hwnd, 0x105 if alt_tap else 0x101, vk, lp | 0xC0000000)
        finally:
            self.set_keys(before)
            assert self.attach_input(ours, theirs, False)

    def edit_unicode(self, hwnd, value):
        self.click(hwnd, 10, 7)
        self.message(hwnd, 0xB1, 0, -1)  # EM_SETSEL on the real native Edit.
        data = value.encode("utf-16-le")
        for i in range(0, len(data), 2):
            self.message(hwnd, 0x102, int.from_bytes(data[i:i + 2], "little"), 1)


async def run(args):
    proof = {"exe": artifact(args.exe), "dll": artifact(args.dll), "inactive_desktop": True}
    old = os.environ.get("RUNE_BRIDGE_LIB_PATH")
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(args.dll)
    try:
        with TestDesktop() as d:
            app = d.spawn(args.exe, [], args.exe.parent)
            try:
                win = Windows(d, app.pid)
                form = await_observed("one real FMX form", win.form, 15)
                slot = await_observed("native Rune presentation", lambda: win.child(form, "TRuneFmxPresentation"))
                edit_hwnd = await_observed("native FMX Edit", lambda: win.child(form, "TWinNativeEdit"))
                assert win.get_parent(slot) == win.get_parent(edit_hwnd) == form
                proof["dpi"] = win.sys.get_dpi(slot)
                name = "HybridFmxForm"
                async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rx, tx):
                    async with ClientSession(rx, tx) as m:
                        await m.initialize()

                        async def op(method, **kwargs):
                            ans = json_call(await m.call_tool(method, dict(pid=app.pid, **kwargs)))
                            assert ans.get("ok", True), ans
                            return ans.get("result", ans)

                        async def prop(key, component=""):
                            return (await op("read_property", path=name + component, propName=key))["value"]

                        async def until(key, predicate, component="", limit=8):
                            deadline = time.monotonic() + limit
                            while time.monotonic() < deadline:
                                current = await prop(key, component)
                                if predicate(current):
                                    return current
                                await asyncio.sleep(0.08)
                            raise AssertionError(f"{component}.{key}: {current!r}; title: {win.sys.title(form)}")

                        def status(text):
                            return await_observed(text, lambda: text in win.sys.title(form))

                        connected = await op("attach")
                        assert any(x["pid"] == app.pid for x in connected["targets"])
                        await until("ProbeFrameCalls", lambda s: int(s) > 0)
                        assert await prop("ProbeCanvasName") == "TCanvasGdiPlus"
                        win.click(slot, 32, 62)
                        status("Ribbon Apply -> native edit")
                        assert await prop("Text", ".DocumentTitle") == "From Rune: ApplyNative"
                        sample = "FMX \u03a9 \u4e2d \U0001F6A6"
                        win.edit_unicode(edit_hwnd, sample)
                        assert await until("Text", lambda s: s == sample, ".DocumentTitle") == sample
                        assert await until("ProbeApplyLabel", lambda s: s == "Apply " + sample) == "Apply " + sample
                        proof["unicode_native_to_ribbon"] = sample
                        assert win.focus(form) == edit_hwnd
                        win.key(edit_hwnd, 9, shift=True)
                        await until("ProbeFmxFocus", lambda s: s == "RibbonHost")
                        assert win.focus(form) == slot
                        win.click(slot, 25, 13)
                        await asyncio.sleep(0.25)

                        def submenu_pixels():
                            frame = win.sys.capture(form, *win.client(form))
                            scale = proof["dpi"] / 96
                            return frame.region(*[round(k * scale) for k in (150, 90, 235, 50)])

                        async def sequence(keys):
                            for vk in keys:
                                win.key(slot, vk)
                                await asyncio.sleep(0.09)

                        # Submenu pixels are observed in the real client area, away from home-tab badges and focus outlines.
                        closed = submenu_pixels()
                        await sequence((0x12, ord("H"), ord("O")))
                        opened = await_observed("rendered Options submenu", lambda:
                            (v if (v := sum(a != b for a, b in zip(closed, submenu_pixels()))) > 900 else None))
                        win.key(slot, 0x1B)
                        # Rune animates the popup close. Compare the settled output, not a fixed 150-ms snapshot.
                        delta = lambda: sum(a != b for a, b in zip(closed, submenu_pixels()))
                        after_escape = await_observed("menu gone after one Escape", lambda:
                            (v if (v := delta()) < opened * 0.2 else None))
                        proof["keyboard_menu_changed_channels"] = {"activation": "bare Alt, H, O", "open": opened, "escape": after_escape}

                        await sequence((0x79, ord("I")))
                        await until("ProbeActiveTab", lambda s: s == "inspect")
                        before_event = int(win.sys.title(form).rsplit(": ", 1)[1])
                        win.key(slot, ord("R"))
                        status("Ribbon Report -> native memo")
                        assert int(win.sys.title(form).rsplit(": ", 1)[1]) == before_event + 1
                        assert sample in await prop("Text", ".Notes")
                        win.click(slot, 25, 13)
                        await until("ProbeActiveTab", lambda s: s == "home")
                        for steps in range(1, 21):
                            win.key(slot, 9)
                            await asyncio.sleep(0.07)
                            if win.focus(form) != slot:
                                break
                        assert win.focus(form) == edit_hwnd and await prop("ProbeFmxFocus") == "DocumentTitle"
                        win.key(edit_hwnd, 9, shift=True)
                        await until("ProbeFmxFocus", lambda s: s == "RibbonHost")
                        assert win.focus(form) == slot
                        proof["keyboard"] = {"tabs_to_first_native_edit": steps, "reverse_enters_ribbon": True,
                                             "inspect_report_callback_count_delta": 1}

                        await op("click", path=name + ".ApplyNative")
                        assert await prop("Text", ".DocumentTitle") == "From native button"
                        assert await prop("ProbeApplyLabel") == "Apply From native button"
                        win.click(slot, 101, 13)
                        await until("ProbeActiveTab", lambda s: s == "inspect")
                        await asyncio.sleep(0.75)
                        win.click(slot, 34, 49)
                        status("Ribbon Report -> native memo")
                        report = await prop("Text", ".Notes")
                        assert "From native button" in report and "Review" in report
                        proof["report"] = report
                        win.click(slot, 25, 13)
                        await until("ProbeActiveTab", lambda s: s == "home")
                        for mode in (2, 1):
                            await op("set_property", path=name + ".Theme", propName="ItemIndex", value=str(mode))
                            assert await prop("ItemIndex", ".Theme") == str(mode)
                        proof["native_theme_indices"] = [2, 1]
                        before = win.client(slot)
                        assert win.sys.set_pos(form, None, 0, 0, 1175, 850, 0x16)
                        after = await_observed("resize actual child", lambda: win.client(slot)
                                               if win.client(slot)[0] != before[0] else None)
                        assert after[0] == win.client(form)[0] and after[1] == round(240 * proof["dpi"] / 96)
                        proof["surface_size_px"] = [before, after]
                        win.show(form, 0)
                        await_observed("hidden presentation", lambda: not win.sys.visible(slot))
                        await asyncio.sleep(0.25)
                        old_frames = int(await prop("ProbeFrameCalls"))
                        timer = await prop("ProbeTimerArmed")
                        await asyncio.sleep(0.65)
                        assert old_frames == int(await prop("ProbeFrameCalls")) and timer.lower() == "false"
                        win.show(form, 5)
                        await_observed("visible presentation", lambda: bool(win.sys.visible(slot)))
                        await asyncio.sleep(0.25)
                        win.click(slot, 32, 62)
                        status("Ribbon Apply -> native edit")
                        assert await prop("Text", ".DocumentTitle") == "From Rune: ApplyNative"
                        proof["hidden"] = {"frame_calls_both_samples": old_frames, "timer_armed": False}
                        await op("set_property", path=name + ".RibbonHost", propName="Enabled", value="false")
                        original_status = win.sys.title(form)
                        win.click(slot, 32, 62)
                        await asyncio.sleep(0.16)
                        assert win.sys.title(form) == original_status
                        await op("set_property", path=name + ".RibbonHost", propName="Enabled", value="true")
                        proof["disabled_no_event"] = True
                win.sys.post(form, 0x10, 0, 0)
                assert app.wait(12) == 0
                proof["clean_exit"] = True
            finally:
                if app.poll() is None:
                    app.kill()
                app.close()
    finally:
        if old is None:
            os.environ.pop("RUNE_BRIDGE_LIB_PATH", None)
        else:
            os.environ["RUNE_BRIDGE_LIB_PATH"] = old
    return proof


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ("exe", "dll", "autopilot", "report"):
        parser.add_argument("--" + flag, type=Path, required=True)
    args = parser.parse_args()
    for field in ("exe", "dll", "autopilot"):
        path = getattr(args, field).resolve(strict=True)
        setattr(args, field, path)
    data = asyncio.run(run(args))
    args.report.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"PASS: {args.report}")


if __name__ == "__main__":
    main()
