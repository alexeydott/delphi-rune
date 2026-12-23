"""Small shared Xvfb driver for real, process-owned FPC Ribbon acceptance tests."""
import ctypes as C
import os
from pathlib import Path
import re
import subprocess as S
import sys
import tempfile
import time


def bind(library, name, returns, *args):
    f = getattr(library, name)
    f.restype, f.argtypes = returns, args
    return f


def private_x11(script, argc, test, usage):
    argv = sys.argv[1:]
    if len(argv) == argc + 1 and argv[0] == "--private" and os.environ.get("RUNE_RIBBON_PRIVATE") == "1":
        if not re.fullmatch(r":\d+(?:\.0)?", os.environ.get("DISPLAY", "")):
            raise RuntimeError("Missing private Xvfb display")
        args = [Path(p).resolve(strict=True) for p in argv[1:]]
        with tempfile.TemporaryDirectory(prefix="rune-ribbon-x11-", dir=Path.cwd()) as temp:
            test(*args, Path(temp))
        return 0
    if len(argv) != argc:
        raise SystemExit(usage)
    paths = [str(Path(p).resolve(strict=True)) for p in argv]
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SESSION_BUS_PID"):
        env.pop(key, None)
    env["RUNE_RIBBON_PRIVATE"] = "1"
    return S.run(["dbus-run-session", "--", "xvfb-run", "-a", "-s", "-screen 0 1280x720x24 -dpi 96",
                  sys.executable, "-B", str(Path(script).resolve()), "--private", *paths], env=env).returncode


class Window:
    """The one named window and XTest input on our new display. Discover it, do not assume an XID."""
    def __init__(self, exe, args, title, lib, scratch, env=None):
        self.exe, self.args, self.title, self.lib, self.scratch = exe, args, title, lib, scratch
        self.env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(lib), RUNE_CPU_FIRST="only", RUNE_UNIX_BACKEND="x11",
                        XDG_CONFIG_HOME=str(scratch / "config"), XDG_CACHE_HOME=str(scratch / "cache"))
        self.env.update(env or {})
        self.log, self.trace = scratch / f"{exe.name}.log", scratch / f"{exe.name}.trace"
        self.proc = self.stream = self.d = None

    def wait(self, observe, description, seconds=8):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if self.proc.poll() is not None:
                raise AssertionError(f"{self.title} exited {self.proc.returncode} before {description}: {self.log.read_text()}")
            value = observe()
            if value:
                return value
            time.sleep(.025)
        raise AssertionError(f"{self.title}: no {description}. Trace: {self.trace.read_text() if self.trace.exists() else ''}")

    def window(self):
        q = S.run(["xwininfo", "-name", self.title], capture_output=True, timeout=2, text=True).stdout
        m = re.search(r"Window id:\s+(0x[0-9a-f]+)", q)
        return int(m[1], 16) if m and "IsViewable" in q else None

    def __enter__(self):
        try:
            self.x, self.xt = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6")
            V, I, U, L, P = C.c_void_p, C.c_int, C.c_uint, C.c_ulong, C.c_char_p
            self.d = bind(self.x, "XOpenDisplay", V, P)(None)
            if not self.d:
                raise AssertionError("Cannot open private Xvfb")
            self.root = bind(self.x, "XDefaultRootWindow", L, V)(self.d)
            self.translate = bind(self.x, "XTranslateCoordinates", I, V, L, L, I, I, C.POINTER(I), C.POINTER(I), C.POINTER(L))
            self.sync = bind(self.x, "XSync", I, V, I)
            self.move_os = bind(self.xt, "XTestFakeMotionEvent", I, V, I, I, I, L)
            self.button_os = bind(self.xt, "XTestFakeButtonEvent", I, V, U, I, L)
            self.key_os = bind(self.xt, "XTestFakeKeyEvent", I, V, U, I, L)
            self.symbol = bind(self.x, "XStringToKeysym", L, P)
            self.code = bind(self.x, "XKeysymToKeycode", C.c_ubyte, V, L)
            self.get_image = bind(self.x, "XGetImage", V, V, L, I, I, U, U, L, I)
            self.pixel = bind(self.x, "XGetPixel", L, V, I, I)
            self.drop_image = bind(self.x, "XDestroyImage", I, V)
            self.stream = self.log.open("xb")
            self.proc = S.Popen([str(self.exe), *self.args, "--trace", str(self.trace)], cwd=self.scratch,
                                env=self.env, stdout=self.stream, stderr=self.stream)
            self.xid = self.wait(self.window, "a viewable XID", 20)
            rows = Path(f"/proc/{self.proc.pid}/maps").read_text().splitlines()
            mapped = {fields[5] for row in rows if len(fields := row.split(None, 5)) == 6}
            if str(self.lib).replace("\n", r"\012") not in mapped:
                raise AssertionError(f"Native ELF not mapped in real gallery: {self.lib}")
            self.wait(lambda: self.trace.is_file() and len(set(self.pixels(0, 0, 220, 145))) >= 3, "a presented frame")
            bind(self.x, "XSetInputFocus", I, V, L, I, L)(self.d, self.xid, 2, 0)
            self.sync(self.d, 0)
            return self
        except BaseException:
            self.__exit__(*sys.exc_info())
            raise

    def pixels(self, x, y, width, height, stride=5):
        image = self.get_image(self.d, self.xid, x, y, width, height, C.c_ulong(-1).value, 2)
        if not image:
            return ()
        try:
            return tuple(self.pixel(image, a, b) for b in range(0, height, stride) for a in range(0, width, stride))
        finally:
            self.drop_image(image)

    def pointer(self):
        """Query actual X server pointer position relative to this process-owned window."""
        I, U, L, V = C.c_int, C.c_uint, C.c_ulong, C.c_void_p
        root, child, rx, ry, x, y, mask = L(), L(), I(), I(), I(), I(), U()
        query = bind(self.x, "XQueryPointer", I, V, L, C.POINTER(L), C.POINTER(L),
                     C.POINTER(I), C.POINTER(I), C.POINTER(I), C.POINTER(I), C.POINTER(U))
        assert query(self.d, self.xid, *(C.byref(v) for v in (root, child, rx, ry, x, y, mask)))
        return x.value, y.value

    def move(self, x, y):
        ax, ay, child = C.c_int(), C.c_int(), C.c_ulong()
        assert self.translate(self.d, self.xid, self.root, x, y, C.byref(ax), C.byref(ay), C.byref(child))
        assert self.move_os(self.d, 0, ax.value, ay.value, 0)
        self.sync(self.d, 0)

    def button(self, down):
        assert self.button_os(self.d, 1, int(down), 0)
        self.sync(self.d, 0)

    def click(self, x, y):
        self.move(x, y)
        self.button(True)
        self.button(False)

    def key(self, key):
        code = self.code(self.d, self.symbol(key.encode("ascii")))
        assert code and self.key_os(self.d, code, 1, 0) and self.key_os(self.d, code, 0, 0)
        self.sync(self.d, 0)

    def request_close(self):
        """Send WM_DELETE to the one private XID; caller may accept or defer."""
        V, I, L = C.c_void_p, C.c_int, C.c_ulong
        class Message(C.Structure):
            _fields_ = [("type", I), ("serial", L), ("send_event", I), ("display", V),
                        ("window", L), ("message_type", L), ("format", I), ("data", C.c_long * 5)]
        class Event(C.Union):
            _fields_ = [("message", Message), ("pad", C.c_long * 24)]
        atom = bind(self.x, "XInternAtom", L, V, C.c_char_p, I)
        send = bind(self.x, "XSendEvent", I, V, L, I, C.c_long, C.POINTER(Event))
        assert self.window() == self.xid
        ev = Event()
        ev.message.type, ev.message.display, ev.message.window = 33, self.d, self.xid
        ev.message.message_type, ev.message.format = atom(self.d, b"WM_PROTOCOLS", 0), 32
        ev.message.data[0] = atom(self.d, b"WM_DELETE_WINDOW", 0)
        assert send(self.d, self.xid, 0, 0, C.byref(ev))
        self.sync(self.d, 0)

    def close(self):
        self.request_close()
        if self.proc.wait(timeout=10) != 0:
            raise AssertionError(f"{self.title} failed on close: {self.log.read_text()}")

    def __exit__(self, typ, val, tb):
        try:
            if self.proc and self.proc.poll() is None:
                self.proc.terminate()
                try:
                    self.proc.wait(4)
                except S.TimeoutExpired:
                    self.proc.kill()
                    self.proc.wait()
        finally:
            if self.stream:
                self.stream.close()
            if self.d:
                bind(self.x, "XCloseDisplay", C.c_int, C.c_void_p)(self.d)
