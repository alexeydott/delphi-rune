"""Bounded, inactive-desktop witness for malformed native loader fixtures."""
import ctypes as C
import ctypes.wintypes as W
from pathlib import Path
import time

from isolated_win32 import TestDesktop, api, check_os


def quiet_child(exe, arguments, cwd, timeout=15):
    u = C.WinDLL("user32", use_last_error=True)
    callback_type = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
    enum = api(u, "EnumDesktopWindows", W.BOOL, W.HANDLE, callback_type, W.LPARAM)
    visible = api(u, "IsWindowVisible", W.BOOL, W.HWND)
    text = api(u, "GetWindowTextW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
    cls = api(u, "GetClassNameW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
    owner = api(u, "GetWindowThreadProcessId", W.DWORD, W.HWND, C.POINTER(W.DWORD))
    create = api(u, "CreateWindowExW", W.HWND, W.DWORD, W.LPCWSTR, W.LPCWSTR,
                 W.DWORD, C.c_int, C.c_int, C.c_int, C.c_int, W.HWND,
                 W.HMENU, W.HINSTANCE, C.c_void_p)
    destroy = api(u, "DestroyWindow", W.BOOL, W.HWND)
    windows = []
    seen = []
    @callback_type
    def observe(hwnd, _):
        seen.append(hwnd)
        if visible(hwnd):
            pid = W.DWORD(); owner(hwnd, C.byref(pid))
            title = C.create_unicode_buffer(512); kind = C.create_unicode_buffer(128)
            text(hwnd, title, len(title)); cls(hwnd, kind, len(kind))
            windows.append({"pid": pid.value, "title": title.value, "class": kind.value})
        return True
    with TestDesktop() as desktop:
        # An empty desktop may legitimately return zero from EnumDesktopWindows.
        # An invisible sentinel on the private desktop proves enumeration works.
        marker = create(0, "STATIC", "Rune loader observer", 0x80000000,
                        0, 0, 1, 1, None, None, None, None)
        check_os(marker, "create hidden private-desktop observer")
        try:
            child = desktop.spawn(Path(exe).resolve(strict=True), [str(a) for a in arguments], Path(cwd))
            deadline = time.monotonic() + timeout
            scans = 0
            try:
                while True:
                    seen.clear()
                    check_os(enum(desktop.handle, observe, 0), "enumerate private loader desktop")
                    if marker not in seen:
                        raise AssertionError("Hidden private-desktop sentinel was not enumerated")
                    scans += 1
                    if windows:
                        raise AssertionError(f"Loader presented a window: {windows!r}")
                    rc = child.poll()
                    if rc is not None:
                        if rc != 0: raise AssertionError(f"Loader fixture exit {rc}")
                        return {"exit": rc, "visible_windows": windows, "desktop": desktop.name,
                                "enumerations_with_sentinel": scans}
                    if time.monotonic() >= deadline:
                        raise TimeoutError("Loader fixture did not return on its private desktop")
                    time.sleep(.025)
            finally:
                if child.poll() is None:
                    child.kill(); child.wait(3)
                child.close()
        finally:
            check_os(destroy(marker), "destroy hidden private-desktop observer")
