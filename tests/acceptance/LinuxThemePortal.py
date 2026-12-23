"""Verify live per-host System appearance via a private XDG portal and an actual X11 window.

Ubuntu: python3-dbus, python3-gi, dbus-run-session, xvfb, xauth, x11-utils, libxtst6.
Run: /usr/bin/python3 -B tests/acceptance/LinuxThemePortal.py /absolute/path/librune_bridge.so
No preferences are written, no global portal name is replaced and no real desktop is used.
"""
from __future__ import annotations

import ctypes as C
import json
import os
from pathlib import Path
import select
import subprocess as S
import sys
import tempfile
import threading
import time

NAME = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
SETTINGS = "org.freedesktop.portal.Settings"
APPEARANCE = "org.freedesktop.appearance"
TITLE = "Rune Private Theme Probe"


def child_guard():
    """Only subcommands inside the launched dbus-run-session and xvfb-run may act."""
    root = os.environ.get("RUNE_THEME_PRIVATE_DIR")
    bus = os.environ.get("DBUS_SESSION_BUS_ADDRESS")
    if (not root or not Path(root, "probe.marker").is_file() or not bus or
            bus == os.environ.get("RUNE_THEME_PARENT_BUS") or not os.environ.get("XAUTHORITY") or
            not os.environ.get("DISPLAY", "").startswith(":")):
        raise RuntimeError("Run the public command, not the test child directly")


def portal():
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib

    DBusGMainLoop(set_as_default=True)
    loop = GLib.MainLoop()

    class Settings(dbus.service.Object):
        scheme = 2

        @dbus.service.method(SETTINGS, in_signature="ss", out_signature="v")
        def ReadOne(self, namespace, key):
            if (namespace, key) != (APPEARANCE, "color-scheme") or self.scheme is None:
                raise dbus.exceptions.DBusException("No value", name="org.freedesktop.portal.Error.NotFound")
            return dbus.UInt32(self.scheme, variant_level=1)

        @dbus.service.method(SETTINGS, in_signature="ss", out_signature="v")
        def Read(self, namespace, key):
            return self.ReadOne(namespace, key)

        @dbus.service.signal(SETTINGS, signature="ssv")
        def SettingChanged(self, namespace, key, value):
            pass

    # do_not_queue: the probe can never replace somebody else's service.
    name = dbus.service.BusName(NAME, dbus.SessionBus(), allow_replacement=False,
                                replace_existing=False, do_not_queue=True)
    service = Settings(name, PATH)

    def update(value):
        if value == "quit":
            loop.quit()
        elif value == "unknown":
            service.scheme = None  # a fresh client must use the absent-desktop fallback
        else:
            service.scheme = int(value)
            service.SettingChanged(APPEARANCE, "color-scheme", dbus.UInt32(service.scheme))
        print("OK", flush=True)
        return False

    def commands():
        for line in sys.stdin:
            GLib.idle_add(update, line.strip())
        GLib.idle_add(loop.quit)

    threading.Thread(target=commands, daemon=True).start()
    print("READY", flush=True)
    loop.run()


def app(library, detached=False):
    lib = C.CDLL(str(library))
    P, Word, Raw = C.c_void_p, C.c_uint32, C.c_char_p
    def function(name, result, *args):
        f = getattr(lib, name)
        f.argtypes, f.restype = args, result
        return f

    host = function("rune_host_create", P, P, P)(None, None)
    if not host:
        raise RuntimeError("host creation failed")
    destroy = function("rune_host_destroy", C.c_int32, P)
    get = function("rune_bridge_get_theme_v1", C.c_int, P, *(C.POINTER(Word),) * 3)
    set_mode = function("rune_bridge_set_theme_v1", C.c_int, P, Word)
    def state():
        values = [Word() for _ in range(3)]
        assert get(host, *(C.byref(v) for v in values)) == 0
        return [v.value for v in values]

    try:
        if detached:
            assert state()[0] == 0
            time.sleep(0.9)  # allow the asynchronous portal/fallback answer to settle
            print(json.dumps(state()), flush=True)
            return
        tree = {"kind": "form", "name": "root", "w": 250, "h": 150, "children": [
            {"kind": "rect", "name": "fixed-marker", "x": 20, "y": 24, "w": 16, "h": 16,
             "fill": "#fe0012"}]}
        assert function("rune_bridge_load_tree", C.c_int, P, Raw)(host, json.dumps(tree).encode()) == 0
        def responses():
            for raw in sys.stdin:
                command = raw.strip()
                if command.startswith("set:"):
                    assert set_mode(host, int(command[4:])) == 0
                print(json.dumps(state()), flush=True)
        threading.Thread(target=responses, daemon=True).start()
        print("READY", flush=True)
        assert function("rune_bridge_run_window", C.c_int, P, Raw, Word, Word)(
            host, TITLE.encode(), 250, 150) == 0
    finally:
        if destroy(host) != 0: raise RuntimeError("idle host was not consumed")


def read_line(p, timeout=8):
    if not select.select([p.stdout], [], [], timeout)[0]:
        raise TimeoutError("child did not answer: " + str(p.args))
    line = p.stdout.readline()
    if not line:
        raise RuntimeError(f"child exited: {p.args} ({p.poll()})")
    return line.rstrip()


def command(p, value):
    p.stdin.write(value + "\n")
    p.stdin.flush()
    return read_line(p)


def exercise(library):
    from fpc_linux import PrivateX, poll, xinfo

    py = [sys.executable, "-B", str(Path(__file__).resolve())]
    kw = dict(stdin=S.PIPE, stdout=S.PIPE, text=True, bufsize=1)
    daemon = S.Popen(py + ["--portal"], **kw)
    window = None
    try:
        assert read_line(daemon) == "READY"
        window = S.Popen(py + ["--window", str(library)], **kw)
        assert read_line(window) == "READY"
        xid, *_ = poll(TITLE, lambda: xinfo(TITLE), 12)
        x = PrivateX()
        x.verify_window(xid, window)
        first_xid = xid
        witnesses = []

        def observe(expected, triple):
            # Capture before the ABI read: a getter must not rescue an otherwise
            # stale native window. A fixed authored marker proves the scene is visible.
            poll(f"visible pixels {expected:06x}", lambda:
                 x.pixel(xid, 100, 80) == expected and x.pixel(xid, 27, 31) == 0xfe0012, 8)
            assert xinfo(TITLE)[0] == first_xid
            assert json.loads(command(window, "get")) == triple
            witnesses.append([hex(xid), f"#{expected:06x}", *triple])

        light, dark = 0xf7f8fb, 0x151a22
        observe(light, [0, 1, 1])
        assert command(daemon, "1") == "OK"
        observe(dark, [0, 2, 1])
        assert command(daemon, "2") == "OK"
        observe(light, [0, 1, 1])
        assert json.loads(command(window, "set:2")) == [2, 2, 0]
        observe(dark, [2, 2, 0])
        assert command(daemon, "1") == "OK" and command(daemon, "2") == "OK"
        time.sleep(0.3)
        observe(dark, [2, 2, 0])
        command(window, "set:0")
        observe(light, [0, 1, 1])
        x.close(xid)
        assert window.wait(timeout=10) == 0
        assert command(daemon, "unknown") == "OK"
        # Empty private GTK/KDE configs + an explicit unsupported portal key.
        missing = S.run(py + ["--detached", str(library)], capture_output=True,
                        text=True, timeout=7, check=True)
        assert json.loads(missing.stdout) == [0, 2, 2], missing.stdout
        print(json.dumps({"same_xid": hex(xid), "states": witnesses,
                          "unknown_fallback": [0, 2, 2]}), flush=True)
    finally:
        for p in (window, daemon):
            if p is not None and p.poll() is None:
                p.terminate()
                try:
                    p.wait(timeout=4)
                except S.TimeoutExpired:
                    p.kill()
                    p.wait()


def main():
    if len(sys.argv) > 1 and sys.argv[1].startswith("--"):
        child_guard()
        action = sys.argv[1]
        if action == "--portal" and len(sys.argv) == 2:
            portal()
        elif action in ("--window", "--detached") and len(sys.argv) == 3:
            app(Path(sys.argv[2]), action == "--detached")
        elif action == "--exercise" and len(sys.argv) == 3:
            exercise(Path(sys.argv[2]))
        else:
            raise SystemExit("Unknown private child command")
        return
    if len(sys.argv) != 2 or sys.platform != "linux":
        raise SystemExit("Usage: /usr/bin/python3 -B LinuxThemePortal.py <librune_bridge.so>")
    library = Path(sys.argv[1]).resolve(strict=True)
    env = os.environ.copy()
    parent = env.pop("DBUS_SESSION_BUS_ADDRESS", "")
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "GTK_THEME",
                "RUNE_COLOR_SCHEME", "RUNE_UNIX_BACKEND", "DBUS_STARTER_ADDRESS"):
        env.pop(key, None)
    # Socket permissions are meaningful only on a native Unix filesystem. WSL's
    # /mnt/d may advertise mode 0777 even for an exclusively created directory.
    runtime = Path("/run/user") / str(os.getuid())
    runtime = runtime if runtime.is_dir() and runtime.stat().st_uid == os.getuid() else Path("/tmp")
    with tempfile.TemporaryDirectory(prefix="rune-portal-", dir=runtime) as scratch:
        if Path(scratch).stat().st_mode & 0o077:
            raise RuntimeError("Private XDG_RUNTIME_DIR must have 0700 permissions")
        Path(scratch, "probe.marker").touch()
        env.update(RUNE_THEME_PRIVATE_DIR=scratch, RUNE_THEME_PARENT_BUS=parent,
                   RUNE_FPC_XVFB_CHILD="1", RUNE_CPU_FIRST="only", RUNE_UNIX_BACKEND="x11",
                   XDG_CONFIG_HOME=scratch, XDG_CONFIG_DIRS=scratch, XDG_CURRENT_DESKTOP="KDE",
                   GSETTINGS_BACKEND="memory", XDG_RUNTIME_DIR=scratch)
        args = ["dbus-run-session", "--", "xvfb-run", "-a", "-s", "-screen 0 640x480x24 -dpi 96",
                sys.executable, "-B", str(Path(__file__).resolve()), "--exercise", str(library)]
        S.run(args, env=env, check=True, timeout=70)


if __name__ == "__main__":
    main()
