"""Exercise an actual FPC/Rune window on a private X11 server, never the active desktop."""
import ctypes as C
import json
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


def wait(check, description, timeout=12):
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        value = check()
        if value is not None and value is not False:
            return value
        time.sleep(0.03)
    raise RuntimeError(f"Timeout waiting for {description}")


def exercise(program, so, scratch):
    x, xt = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6")
    V, P, I, U, L = C.c_void_p, C.c_char_p, C.c_int, C.c_uint, C.c_ulong
    d = bind(x, "XOpenDisplay", V, P)(None)
    assert d, "Could not open private X server"
    close_display = bind(x, "XCloseDisplay", I, V)

    class ClientMessage(C.Structure):
        _fields_ = [("type", I), ("serial", L), ("send_event", I), ("display", V),
                    ("window", L), ("message_type", L), ("format", I), ("data", C.c_long * 5)]

    class Event(C.Union):
        _fields_ = [("message", ClientMessage), ("pad", C.c_long * 24)]

    root = bind(x, "XDefaultRootWindow", L, V)(d)
    translate = bind(x, "XTranslateCoordinates", I, V, L, L, I, I, C.POINTER(I), C.POINTER(I), C.POINTER(L))
    sync = bind(x, "XSync", I, V, I)
    image = bind(x, "XGetImage", V, V, L, I, I, U, U, L, I)
    pixel, drop_image = bind(x, "XGetPixel", L, V, I, I), bind(x, "XDestroyImage", I, V)
    move = bind(xt, "XTestFakeMotionEvent", I, V, I, I, I, L)
    button = bind(xt, "XTestFakeButtonEvent", I, V, U, I, L)
    atom = bind(x, "XInternAtom", L, V, P, I)
    send = bind(x, "XSendEvent", I, V, L, I, C.c_long, C.POINTER(Event))
    log = scratch / "events.log"
    try:
        with log.open("xb") as stream:
            proc = S.Popen([str(program), str(so)], stdout=stream, stderr=stream)
            try:
                def window():
                    if proc.poll() is not None:
                        raise RuntimeError(f"FPC exited ({proc.returncode}): {log.read_text()}")
                    output = S.run(["xwininfo", "-name", "Rune managed animation FPC X11"],
                                   capture_output=True, timeout=3, text=True).stdout
                    match = re.search(r"Window id:\s+(0x[0-9a-f]+)", output)
                    return int(match[1], 16) if match and "IsViewable" in output else None

                w = wait(window, "visible FPC/Rune window")
                bind(x, "XSetInputFocus", I, V, L, I, L)(d, w, 2, 0)
                sync(d, 0)

                def sample():
                    # Only the marker crosses this scanline. Find its actual composited color and x.
                    img = image(d, w, 0, 22, 180, 1, L(-1).value, 2)
                    assert img
                    try:
                        colors = [pixel(img, i, 0) & 0xFFFFFF for i in range(180)]
                    finally:
                        drop_image(img)
                    hot = [i for i, c in enumerate(colors)
                           if c >> 16 == 255 and (c >> 8 & 255) == (c & 255) and (c & 255) < 180]
                    return (hot[0], colors[hot[len(hot) // 2]]) if len(hot) >= 12 else None

                def expect(predicate, description):
                    def check():
                        s = sample()
                        return s if s and predicate(*s) else None
                    return wait(check, description)

                def click(cx, name):
                    ax, ay, child = I(), I(), L()
                    assert translate(d, w, root, cx, 77, C.byref(ax), C.byref(ay), C.byref(child))
                    assert move(d, 0, ax.value, ay.value, 0)
                    assert button(d, 1, 1, 0) and button(d, 1, 0, 0)
                    sync(d, 0)
                    wait(lambda: any(t.startswith(name + ":") for t in log.read_text().splitlines()),
                         "FPC callback " + name)

                origin = expect(lambda x, c: x == 10 and c == 0xFF0000, "red marker at origin")
                click(34, "Play")
                moving = expect(lambda x, c: 24 <= x < 85 and (c & 255) > 0, "animated movement")
                click(102, "Pause")
                time.sleep(0.12)
                paused = sample()
                assert paused
                time.sleep(0.15)
                assert sample() == paused, "Paused pixels drifted"
                click(172, "Seek")
                half = expect(lambda x, c: x == 70 and abs((c & 255) - 64) <= 1, "half position/opacity")
                click(242, "Resume")
                end = expect(lambda x, c: x == 130 and (c & 255) in (127, 128), "end position/opacity")
                click(310, "Stop")
                reset = expect(lambda x, c: (x, c) == origin, "reset to original pixels")
                e = Event()
                e.message.type, e.message.display, e.message.window = 33, d, w
                e.message.message_type, e.message.format = atom(d, b"WM_PROTOCOLS", 0), 32
                e.message.data[0] = atom(d, b"WM_DELETE_WINDOW", 0)
                assert send(d, w, 0, 0, C.byref(e))
                sync(d, 0)
                assert proc.wait(timeout=10) == 0, log.read_text()
                points = dict(origin=origin, moving=moving, paused=paused, half=half, end=end, reset=reset)
                return {k: {"x": v[0], "color": f"#{v[1]:06X}"} for k, v in points.items()}
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)
    finally:
        close_display(d)


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--isolated-xvfb" and os.environ.get("RUNE_ANIMATION_TEST_XVFB") == "1":
        with tempfile.TemporaryDirectory(prefix="rune-animation-x11-") as scratch:
            print(json.dumps(exercise(Path(sys.argv[2]), Path(sys.argv[3]), Path(scratch))))
    elif len(sys.argv) == 3:
        env = os.environ.copy()
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
            env.pop(key, None)
        env.update(RUNE_ANIMATION_TEST_XVFB="1", RUNE_UNIX_BACKEND="x11", RUNE_CPU_FIRST="only")
        paths = [str(Path(p).resolve(strict=True)) for p in sys.argv[1:]]
        sys.exit(S.run(["xvfb-run", "-a", "-s", "-screen 0 1024x768x24 -dpi 96",
                        sys.executable, __file__, "--isolated-xvfb", *paths], env=env).returncode)
    else:
        sys.exit("Usage: linux_x11.py <AnimationX11 executable> <native bridge SO>")
