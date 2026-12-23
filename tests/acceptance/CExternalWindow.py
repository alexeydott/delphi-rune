"""Actual event/close witness for the *compiled external C consumer*, not a GUI simulator."""
import ctypes as C
import json
import os
from pathlib import Path
import sys


def has(path, value):
    return path.is_file() and value in path.read_bytes()


def windows(exe, lib, work):
    from feature_module_witness import witness
    from isolated_win32 import TestDesktop
    import native_gui_probe as ng
    trace = work / "window.trace"
    os.environ["RUNE_CPU_FIRST"] = "only"
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        old = win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win, exe, "Rune SDK C11", work / "hwnd",
                         [str(lib), "--verify-window", "--trace", str(trace)]) as app:
                app.start()
                log = witness(app.process.pid, lib)
                frame = ng.await_observed("first presented C client", app.visible_frame)
                app.click(330, 130)
                chosen = app.changed_region(frame, (16, 110, 415, 40), "segment-selected", stable=True)
                # MSVC exclusively owns the open wb/x CRT stream. Do NOT
                # change its sharing policy for a test: prove the same HWND
                # remains interactive and validate the event order after exit.
                app.post(ng.WM_CLOSE)
                app.check_target()
                app.click(80, 194)
                app.changed_region(chosen, (16, 174, 122, 36), "alive-after-veto", stable=True)
                app.close()
        finally:
            win.set_dpi(old)
    (work / "window-witness.json").write_text(json.dumps(log) + "\n", encoding="utf-8")


def linux(exe, lib, work, scratch):
    from LinuxRibbonX11 import Window, bind
    with Window(exe, [str(lib), "--verify-window"], "Rune SDK C11", lib, scratch) as app:
        initial = app.pixels(16, 110, 415, 40)
        app.click(330, 130)
        app.wait(lambda: has(app.trace, b"event\tMode\tcontrol_change\t"), "typed select callback")
        app.wait(lambda: sum(x != y for x, y in zip(initial, app.pixels(16, 110, 415, 40))) > 20,
                 "new visible selected segment")
        # Send the real WM_DELETE_WINDOW ClientMessage twice; the first must
        # veto without unmapping this exact visible native window.
        V, I, L = C.c_void_p, C.c_int, C.c_ulong
        class Message(C.Structure):
            _fields_ = [("type", I), ("serial", L), ("send_event", I), ("display", V),
                        ("window", L), ("message_type", L), ("format", I), ("data", C.c_long * 5)]
        class Event(C.Union):
            _fields_ = [("message", Message), ("slots", C.c_long * 24)]
        atom = bind(app.x, "XInternAtom", L, V, C.c_char_p, I)
        send = bind(app.x, "XSendEvent", I, V, L, I, C.c_long, C.POINTER(Event))
        ev = Event()
        ev.message.type, ev.message.display, ev.message.window = 33, app.d, app.xid
        ev.message.message_type, ev.message.format = atom(app.d, b"WM_PROTOCOLS", 0), 32
        ev.message.data[0] = atom(app.d, b"WM_DELETE_WINDOW", 0)
        assert app.window() == app.xid and send(app.d, app.xid, 0, 0, C.byref(ev))
        app.sync(app.d, 0)
        app.wait(lambda: has(app.trace, b"close\tveto") and app.window() == app.xid, "vetoed same XID")
        app.close()
        (work / "window.trace").write_bytes(app.trace.read_bytes())
        log = {"pid": app.proc.pid, "module": str(lib), "xid": app.xid, "source": "proc/maps + XGetImage + XTest"}
        (work / "window-witness.json").write_text(json.dumps(log) + "\n", encoding="utf-8")


if __name__ == "__main__":
    if os.name == "nt":
        if len(sys.argv) != 4:
            sys.exit("CExternalWindow.py COMPILED_EXE LIB WORK")
        windows(*(Path(arg).resolve(strict=True) for arg in sys.argv[1:]))
    else:
        from LinuxRibbonX11 import private_x11
        sys.exit(private_x11(__file__, 3, linux, "CExternalWindow.py COMPILED_EXE LIB WORK"))
