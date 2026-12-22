"""Own an inactive Win32 desktop and one fixture process; never switch user desktops."""

from __future__ import annotations

import ctypes as C
import ctypes.wintypes as W
import subprocess
import uuid

from visual_probe import require


def api(library, name, result, *args):
    fn = getattr(library, name)
    fn.restype = result
    fn.argtypes = args
    return fn


def check_os(ok, operation):
    if not ok:
        raise OSError(C.get_last_error(), operation)


class StartupInfo(C.Structure):
    _fields_ = [
        ("cb", W.DWORD),
        ("reserved", W.LPWSTR),
        ("desktop", W.LPWSTR),
        ("title", W.LPWSTR),
        ("x", W.DWORD),
        ("y", W.DWORD),
        ("width", W.DWORD),
        ("height", W.DWORD),
        ("cx_chars", W.DWORD),
        ("cy_chars", W.DWORD),
        ("fill", W.DWORD),
        ("flags", W.DWORD),
        ("show", W.WORD),
        ("reserved_bytes", W.WORD),
        ("reserved_ptr", C.c_void_p),
        ("stdin", W.HANDLE),
        ("stdout", W.HANDLE),
        ("stderr", W.HANDLE),
    ]


class ProcessInfo(C.Structure):
    _fields_ = [
        ("process", W.HANDLE),
        ("thread", W.HANDLE),
        ("pid", W.DWORD),
        ("tid", W.DWORD),
    ]


class NativeChild:
    def __init__(self, desktop, exe, arguments, cwd):
        k = desktop.kernel
        self.wait_event = api(k, "WaitForSingleObject", W.DWORD, W.HANDLE, W.DWORD)
        self.exit_code = api(
            k, "GetExitCodeProcess", W.BOOL, W.HANDLE, C.POINTER(W.DWORD)
        )
        self.terminate = api(k, "TerminateProcess", W.BOOL, W.HANDLE, W.UINT)
        self.close_handle = desktop.close_handle
        create = api(
            k,
            "CreateProcessW",
            W.BOOL,
            W.LPCWSTR,
            W.LPWSTR,
            C.c_void_p,
            C.c_void_p,
            W.BOOL,
            W.DWORD,
            C.c_void_p,
            W.LPCWSTR,
            C.POINTER(StartupInfo),
            C.POINTER(ProcessInfo),
        )
        app = str(exe)
        self.args = [app, *arguments]
        command = C.create_unicode_buffer(subprocess.list2cmdline(self.args))
        startup = StartupInfo(C.sizeof(StartupInfo), desktop=desktop.name)
        pi = ProcessInfo()
        check_os(
            create(
                app,
                command,
                None,
                None,
                False,
                subprocess.CREATE_NO_WINDOW,
                None,
                str(cwd),
                C.byref(startup),
                C.byref(pi),
            ),
            "CreateProcessW on independent test desktop",
        )
        self.handle, self.pid = pi.process, pi.pid
        self.close_handle(pi.thread)

    def poll(self):
        if self.wait_event(self.handle, 0) == 258:
            return None
        return self.wait(0.0)

    def wait(self, timeout):
        event = self.wait_event(self.handle, int(timeout * 1000))
        if event == 258:
            raise subprocess.TimeoutExpired(self.args, timeout)
        require(event == 0, "unexpected owned Win32 process wait result")
        rc = W.DWORD()
        check_os(
            self.exit_code(self.handle, C.byref(rc)),
            "GetExitCodeProcess for own fixture",
        )
        return rc.value

    def kill(self):
        check_os(
            self.terminate(self.handle, 124), "TerminateProcess for own hung fixture"
        )

    def close(self):
        if self.handle:
            self.close_handle(self.handle)
            self.handle = None


class TestDesktop:
    """A temporary inactive desktop solely for GUI fixtures; never SwitchDesktop."""

    def __init__(self):
        u = C.WinDLL("user32", use_last_error=True)
        self.kernel = C.WinDLL("kernel32", use_last_error=True)
        self.get_thread = api(self.kernel, "GetCurrentThreadId", W.DWORD)
        self.close_handle = api(self.kernel, "CloseHandle", W.BOOL, W.HANDLE)
        self.create = api(
            u,
            "CreateDesktopW",
            W.HANDLE,
            W.LPCWSTR,
            W.LPCWSTR,
            C.c_void_p,
            W.DWORD,
            W.DWORD,
            C.c_void_p,
        )
        self.get = api(u, "GetThreadDesktop", W.HANDLE, W.DWORD)
        self.set = api(u, "SetThreadDesktop", W.BOOL, W.HANDLE)
        self.close = api(u, "CloseDesktop", W.BOOL, W.HANDLE)
        self.name = "RuneAcceptance-" + uuid.uuid4().hex

    def __enter__(self):
        self.previous = self.get(self.get_thread())
        check_os(self.previous, "GetThreadDesktop")
        # DESKTOP_READOBJECTS | CREATEWINDOW | ENUMERATE | WRITEOBJECTS.
        self.handle = self.create(self.name, None, None, 0, 0xC3, None)
        check_os(self.handle, "CreateDesktopW for isolated fixture")
        try:
            check_os(self.set(self.handle), "SetThreadDesktop for the probe thread")
        except OSError:
            self.close(self.handle)
            raise
        return self

    def __exit__(self, *_):
        try:
            check_os(self.set(self.previous), "restore probe thread desktop")
        finally:
            self.close(self.handle)

    def spawn(self, exe, arguments, cwd):
        return NativeChild(self, exe, arguments, cwd)
