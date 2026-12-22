"""Verify live FPC/Rune entrypoints: a viewable XID, a real mouse event, normal WM_DELETE.
Always launch a private Xvfb. No dependency on Wave1 widgets or the user's desktop.
Usage: LinuxRibbonFloatGui.py <gallery> <ribbon-demo> <bridge.so> <samples-dir>
"""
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


def exercise(gallery, demo, lib, samples, scratch):
    assert re.fullmatch(r":\d+(?:\.0)?", os.environ["DISPLAY"])
    x, xt = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6")
    V, P, I, U, L = C.c_void_p, C.c_char_p, C.c_int, C.c_uint, C.c_ulong
    d = bind(x, "XOpenDisplay", V, P)(None)
    assert d, "Cannot open the private Xvfb"
    root = bind(x, "XDefaultRootWindow", L, V)(d)
    translate = bind(x, "XTranslateCoordinates", I, V, L, L, I, I, C.POINTER(I), C.POINTER(I), C.POINTER(L))
    sync = bind(x, "XSync", I, V, I)
    focus = bind(x, "XSetInputFocus", I, V, L, I, L)
    move = bind(xt, "XTestFakeMotionEvent", I, V, I, I, I, L)
    button = bind(xt, "XTestFakeButtonEvent", I, V, U, I, L)
    atom = bind(x, "XInternAtom", L, V, P, I)

    class ClientMessage(C.Structure):
        _fields_ = [("type", I), ("serial", L), ("send_event", I), ("display", V),
                    ("window", L), ("message_type", L), ("format", I), ("data", C.c_long * 5)]

    class Event(C.Union):
        _fields_ = [("message", ClientMessage), ("pad", C.c_long * 24)]

    send = bind(x, "XSendEvent", I, V, L, I, C.c_long, C.POINTER(Event))
    fixture = scratch / "button.xml"
    fixture.write_text('<customUI><ribbon><tabs><tab id="home" label="Home"><group id="group" label="Test">'
                       '<button id="probe" label="Verify" onAction="Inspect"/></group></tab></tabs></ribbon></customUI>',
                       encoding="utf-8")
    env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(lib), RUNE_CPU_FIRST="only", RUNE_UNIX_BACKEND="x11")
    try:
        cases = [
            (gallery, ["--samples-dir", str(samples), "--xml", str(fixture)],
             "Ribbon Gallery - Delphi / Rune", (34, 135), "probe | button | callback: Inspect"),
            (demo, [], "Ribbon UI - Delphi / Rune", (32, 63), "event=ribbon_action id=save callback=SaveDocument"),
        ]
        for number, (exe, args, title, pos, wanted) in enumerate(cases):
            trace, log = scratch / f"trace-{number}.txt", scratch / f"output-{number}.txt"
            with log.open("xb") as stream:
                proc = S.Popen([str(exe), *args, "--trace", str(trace)], cwd=scratch, env=env, stdout=stream, stderr=stream)
                try:
                    def wait(fn, wanted_stage, seconds=10):
                        end = time.monotonic() + seconds
                        while time.monotonic() < end:
                            if proc.poll() is not None:
                                raise AssertionError(f"{title} exited {proc.returncode} before {wanted_stage}: {log.read_text()}")
                            value = fn()
                            if value:
                                return value
                            time.sleep(.035)
                        raise AssertionError(f"{title} timed out waiting for {wanted_stage}: {log.read_text()}")

                    def window():
                        q = S.run(["xwininfo", "-name", title], capture_output=True, timeout=2, text=True).stdout
                        m = re.search(r"Window id:\s+(0x[0-9a-f]+)", q)
                        return int(m[1], 16) if m and "IsViewable" in q else None

                    w = wait(window, "a viewable XID", 20)
                    # Verify that this real process, not a local fallback, loaded the studied ELF.
                    maps = Path(f"/proc/{proc.pid}/maps").read_text()
                    mapped = {fields[5] for row in maps.splitlines() if len(fields := row.split(None, 5)) == 6}
                    assert str(lib).replace("\n", r"\012") in mapped, (title, lib)
                    wait(lambda: window() == w and trace.is_file(), "stable owned XID/trace")
                    focus(d, w, 2, 0)
                    sync(d, 0)
                    time.sleep(.24)
                    if proc.poll() is not None:
                        raise AssertionError(f"window disappeared before input: {log.read_text()}")
                    ax, ay, child = I(), I(), L()
                    assert translate(d, w, root, *pos, C.byref(ax), C.byref(ay), C.byref(child))
                    assert move(d, 0, ax.value, ay.value, 0)
                    sync(d, 0)
                    time.sleep(.035)
                    assert button(d, 1, 1, 0)
                    sync(d, 0)
                    time.sleep(.045)
                    assert button(d, 1, 0, 0)
                    sync(d, 0)
                    wait(lambda: wanted in trace.read_text(encoding="utf-8"), "a callback from a real click")
                    assert window() == w
                    event = Event()
                    event.message.type, event.message.display, event.message.window = 33, d, w
                    event.message.message_type, event.message.format = atom(d, b"WM_PROTOCOLS", 0), 32
                    event.message.data[0] = atom(d, b"WM_DELETE_WINDOW", 0)
                    assert send(d, w, 0, 0, C.byref(event))
                    sync(d, 0)
                    rc = proc.wait(timeout=10)
                    assert rc == 0, f"{title} failed on close ({rc}): {log.read_text()}"
                    print(f"PASS: {title} XID {w:#x}, real callback, regular close")
                finally:
                    if proc.poll() is None:
                        proc.terminate()
                        try:
                            proc.wait(timeout=4)
                        except S.TimeoutExpired:
                            proc.kill()
                            proc.wait()
    finally:
        bind(x, "XCloseDisplay", I, V)(d)


def main():
    if len(sys.argv) == 6 and sys.argv[1] == "--private" and os.environ.get("RUNE_FPC_FP_XVFB") == "1":
        paths = [Path(p).resolve(strict=True) for p in sys.argv[2:]]
        with tempfile.TemporaryDirectory(prefix="rune-ribbon-fpu-", dir=Path.cwd()) as temp:
            exercise(*paths, Path(temp))
        return 0
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    paths = [str(Path(p).resolve(strict=True)) for p in sys.argv[1:]]
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
        env.pop(key, None)
    env["RUNE_FPC_FP_XVFB"] = "1"
    return S.run(["xvfb-run", "-a", "-s", "-screen 0 1280x720x24 -dpi 96",
                  sys.executable, "-B", str(Path(__file__).resolve()), "--private", *paths], env=env).returncode


if __name__ == "__main__":
    sys.exit(main())
