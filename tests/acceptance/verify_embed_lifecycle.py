#!/usr/bin/env python3
"""Real-library embedding lifecycle acceptance on private, never-shown Win32/X11 windows.

    python -B tests/acceptance/verify_embed_lifecycle.py --library <absolute-rune_bridge.dll>
    xvfb-run -a python3 -B tests/acceptance/verify_embed_lifecycle.py --library /absolute/librune_bridge.so

No GUI automation framework or external Python packages are required.
This tests native session semantics, not physical input, frame rate, appearance or hardware acceleration.
An unavailable GPU/surface is a test failure, not a pass under an alternative renderer.
"""
import argparse
import ctypes as C
import ctypes.util
import hashlib
import json
import os
from pathlib import Path
import sys
import threading
import time


PTR, CHARP, U32, U64, STATUS = C.c_void_p, C.c_char_p, C.c_uint32, C.c_uint64, C.c_int32
IDLE, STALE, BUSY, WRONG_THREAD = 0xFFFFFFFF, 2, -9, -10
BAD_ARGUMENT, BAD_UTF8, OUT_OF_RANGE, UNSUPPORTED = -1, -2, -6, -11
WIDTH, HEIGHT = 300, 175
WAKE = C.CFUNCTYPE(None, PTR, U64, U32)
EVENT = C.CFUNCTYPE(None, PTR, CHARP, CHARP, CHARP)
TREE = b'{"name":"Root","kind":"form","w":300,"h":175,"children":[{"kind":"button","name":"Save","w":80,"h":23,"text":"Save"}]}'


class Surface(C.Structure):
    _fields_ = [("size", U32), ("kind", U32), ("display", C.c_size_t), ("window", C.c_size_t),
                ("width", U32), ("height", U32), ("scale", C.c_float), ("reserved", U32)]


class Input(C.Structure):
    _fields_ = [("size", U32), ("kind", U32), ("mods", U32), ("code", U32),
                ("x", C.c_float), ("y", C.c_float), ("dx", C.c_float), ("dy", C.c_float),
                ("text", CHARP), ("length", U32), ("reserved", U32)]


def function(lib, name, result, *args):
    f = getattr(lib, name)
    f.argtypes, f.restype = args, result
    return f


def equal(where, observed, expected):
    if observed != expected:
        raise AssertionError(f"{where}: got {observed!r}, expected {expected!r}")
    return observed


class PrivateWindows:
    """No shared capture/display handles and no user-owned windows; retire only our allocations."""
    def __init__(self):
        self.pairs = []
        self.display = 0
        if sys.platform == "win32":
            self.kind = 1
            lib = C.WinDLL("user32", use_last_error=True)
            self.create_win = function(lib, "CreateWindowExW", PTR, U32, C.c_wchar_p, C.c_wchar_p,
                                       U32, C.c_int, C.c_int, C.c_int, C.c_int, PTR, PTR, PTR, PTR)
            self.destroy_win = function(lib, "DestroyWindow", C.c_int, PTR)
            self.parent_win = function(lib, "GetParent", PTR, PTR)
            self.visible_win = function(lib, "IsWindowVisible", C.c_int, PTR)
        elif sys.platform.startswith("linux"):
            self.kind = 2
            if not os.environ.get("DISPLAY"):
                raise RuntimeError("X11 DISPLAY required; use xvfb-run -a for a noninteractive test")
            x11 = C.CDLL(ctypes_x11 := (C.util.find_library("X11") or "libX11.so.6"))
            if not function(x11, "XInitThreads", C.c_int)():
                raise RuntimeError(f"{ctypes_x11}: XInitThreads failed")
            self.display = function(x11, "XOpenDisplay", PTR, CHARP)(None)
            if not self.display:
                raise RuntimeError("XOpenDisplay rejected the selected DISPLAY")
            self.close_display = function(x11, "XCloseDisplay", C.c_int, PTR)
            XID = C.c_ulong
            self.root = function(x11, "XDefaultRootWindow", XID, PTR)(self.display)
            self.create_x = function(x11, "XCreateSimpleWindow", XID, PTR, XID, C.c_int, C.c_int,
                                     U32, U32, U32, C.c_ulong, C.c_ulong)
            self.sync = function(x11, "XSync", C.c_int, PTR, C.c_int)
            self.destroy_x = function(x11, "XDestroyWindow", C.c_int, PTR, XID)
            self.qtree = function(x11, "XQueryTree", C.c_int, PTR, XID, C.POINTER(XID),
                                  C.POINTER(XID), C.POINTER(C.POINTER(XID)), C.POINTER(U32))
            self.x_free = function(x11, "XFree", C.c_int, PTR)
        else:
            raise RuntimeError("this harness supports Win64 or Linux x86-64/X11 only")

    def new(self):
        if self.kind == 1:
            # The parent has neither a visibility style nor a message loop; input and focus are untouched.
            parent = self.create_win(0, "STATIC", "", 0, 0, 0, WIDTH, HEIGHT, None, None, None, None)
        else:
            parent = self.create_x(self.display, self.root, 0, 0, WIDTH, HEIGHT, 0, 0, 0)
        if not parent:
            raise RuntimeError("could not allocate an invisible test parent")
        pair = [parent, None]
        self.pairs.append(pair)
        if self.kind == 1:
            pair[1] = self.create_win(0, "STATIC", "", 0x46000000, 0, 0, WIDTH, HEIGHT,
                                      parent, None, None, None)  # WS_CHILD | WS_CLIP*
        else:
            pair[1] = self.create_x(self.display, parent, 0, 0, WIDTH, HEIGHT, 0, 0, 0)
            self.sync(self.display, False)
        if not pair[1]:
            raise RuntimeError("could not allocate an invisible test child")
        self.check_child(pair)
        return pair

    def check_child(self, pair):
        parent, child = pair
        if self.kind == 1:
            equal("borrowed HWND parent", self.parent_win(child), parent)
            equal("test HWND must stay invisible", self.visible_win(child), 0)
        else:
            r, p, count = C.c_ulong(), C.c_ulong(), U32()
            kids = C.POINTER(C.c_ulong)()
            try:
                equal("XQueryTree for owned drawable", self.qtree(self.display, child, C.byref(r),
                      C.byref(p), C.byref(kids), C.byref(count)), 1)
                equal("borrowed X11 parent", p.value, parent)
            finally:
                if kids:
                    self.x_free(C.cast(kids, PTR))

    def surface(self, pair):
        return Surface(C.sizeof(Surface), self.kind, self.display, pair[1], WIDTH, HEIGHT, 1.0, 0)

    def remove(self, pair):
        for i in (1, 0):
            if pair[i] is not None:
                if self.kind == 1:
                    equal("caller can destroy its HWND", self.destroy_win(pair[i]), 1)
                else:
                    self.destroy_x(self.display, pair[i])
                pair[i] = None
        if self.kind == 2:
            self.sync(self.display, False)

    def close(self):
        for pair in reversed(self.pairs):
            self.remove(pair)
        if self.kind == 2:
            self.close_display(self.display)


class Api:
    def __init__(self, path):
        self.library = C.CDLL(str(path))
        f = lambda n, r, *a: function(self.library, n, r, *a)
        self.create_host = f("rune_host_create", PTR, EVENT, PTR)
        self.destroy_host = f("rune_host_destroy", C.c_int32, PTR)
        self.load = f("rune_bridge_load_tree", STATUS, PTR, CHARP)
        self.press = f("rune_bridge_press", STATUS, PTR, CHARP)
        self.set_theme = f("rune_bridge_set_theme_v1", STATUS, PTR, U32)
        self._theme = f("rune_bridge_get_theme_v1", STATUS, PTR, C.POINTER(U32), C.POINTER(U32), C.POINTER(U32))
        self.enable = f("rune_bridge_set_enabled", STATUS, PTR, CHARP, U32)
        emb = lambda n, *a: f("rune_bridge_embed_" + n + "_v1", STATUS, *a)
        self._open = emb("open", PTR, C.POINTER(Surface), WAKE, PTR, C.POINTER(U64), C.POINTER(U32))
        self._bind = emb("bind", U64, C.POINTER(Surface), WAKE, PTR, C.POINTER(U32))
        self.unbind = emb("unbind", U64)
        self.close = emb("close", U64)
        self.resize = emb("resize", U64, U32, U32, C.c_float)
        self._frame = emb("frame", U64, C.POINTER(U32), C.POINTER(U32))
        self._input = emb("input", U64, C.POINTER(Input), C.POINTER(U32))

    def open(self, h, surface, wake, ctx):
        sid, generation = U64(111), U32(222)
        rc = self._open(h, C.byref(surface), wake, ctx, C.byref(sid), C.byref(generation))
        return rc, sid.value, generation.value

    def bind(self, sid, surface, wake, ctx):
        generation = U32(222)
        rc = self._bind(sid, C.byref(surface), wake, ctx, C.byref(generation))
        return rc, generation.value

    def frame(self, sid):
        flags, deadline = U32(111), U32(222)
        rc = self._frame(sid, C.byref(flags), C.byref(deadline))
        return rc, flags.value, deadline.value

    def theme(self, host):
        requested, effective, source = U32(111), U32(222), U32(333)
        equal("get theme", self._theme(host, C.byref(requested), C.byref(effective), C.byref(source)), 0)
        return requested.value, effective.value, source.value

    def flag(self, sid, kind, enabled):
        e, handled = Input(), U32(222)
        e.size, e.kind, e.code = C.sizeof(e), kind, int(enabled)
        rc = self._input(sid, C.byref(e), C.byref(handled))
        return rc, handled.value

    def visible(self, sid, shown):
        return self.flag(sid, 13, shown)


def validate(dll):
    equal("64-bit ABI", (C.sizeof(PTR), C.sizeof(Surface), C.sizeof(Input)), (8, 40, 48))
    windows = PrivateWindows()
    hosts, live, ids, pairs, wakes, nested, checks = {}, set(), {}, {}, [], [], {}
    try:
        api = Api(dll)
    except Exception:
        windows.close()
        raise

    @WAKE
    def wake(ctx, sid, gen):
        # This append is a post-only mailbox. It never calls the DLL or a GUI toolkit.
        wakes.append((ctx, sid, gen))

    @EVENT
    def event(ctx, name, kind, payload):
        if name == b"Save" and kind == b"press":
            # Query documented rejection inside a regular host callback, not inside the wake callback.
            sid = ids[ctx]
            nested.append((api.unbind(sid), api.close(sid), api.enable(hosts[ctx], b"Save", 1)))

    def fresh_host(tag):
        h = api.create_host(event, tag)
        if not h:
            raise RuntimeError("rune_host_create returned null")
        hosts[tag] = h
        equal("load live tree", api.load(h, TREE), 0)
        pairs[tag] = windows.new()
        result, sid, gen = api.open(h, windows.surface(pairs[tag]), wake, tag)
        equal("open live surface", result, 0)
        live.add(sid)
        ids[tag] = sid
        equal("first generation", gen, 1)
        return sid

    def retire(sid):
        equal("close session", api.close(sid), 0)
        live.remove(sid)

    try:
        a, b = fresh_host(1), fresh_host(2)
        equal("distinct session handles", a != b, True)
        checks["simultaneous_hosts"] = [a, b]
        checks["one_surface_per_host"] = equal("second open on same host",
            api.open(hosts[1], windows.surface(pairs[1]), wake, 1), (BUSY, 0, 0))

        # The toolkit may report different appearances for different hosts in the same process.
        # A later GetTheme must not overwrite one with the process/OS setting.
        equal("report dark on first host", api.flag(a, 14, True), (0, 1))
        equal("report light on second host", api.flag(b, 14, False), (0, 1))
        equal("first system theme", api.theme(hosts[1]), (0, 2, 1))
        equal("second system theme", api.theme(hosts[2]), (0, 1, 1))
        equal("explicit light has priority", api.set_theme(hosts[1], 1), 0)
        equal("explicit light details", api.theme(hosts[1]), (1, 1, 0))
        equal("return to system", api.set_theme(hosts[1], 0), 0)
        checks["isolated_system_themes_after_explicit_override"] = equal("independent native themes",
            [api.theme(hosts[1]), api.theme(hosts[2])], [(0, 2, 1), (0, 1, 1)])

        # All descriptors and data here occupy valid, owned and aligned storage.
        # The embedding contract requires nonoverlapping outputs; do not violate that precondition.
        # GetTheme, unlike the embedding operations, explicitly checks for aliased outputs before writing.
        alias, independent = U32(123), U32(456)
        equal("GetTheme rejects duplicate outputs before writing",
              (api._theme(hosts[1], C.byref(alias), C.byref(alias), C.byref(independent)), alias.value, independent.value),
              (BAD_ARGUMENT, 123, 456))
        isolated = api.create_host(event, 3)
        if not isolated:
            raise RuntimeError("cannot create the descriptor-validation host")
        hosts[3] = isolated
        equal("load descriptor-validation host", api.load(isolated, TREE), 0)
        for key, value, want in [
            ("size", 4, BAD_ARGUMENT), ("reserved", 1, BAD_ARGUMENT), ("kind", 3, UNSUPPORTED),
            ("width", 0, BAD_ARGUMENT), ("height", 32769, OUT_OF_RANGE),
            ("scale", .5, BAD_ARGUMENT), ("scale", float("nan"), BAD_ARGUMENT),
        ]:
            descriptor = windows.surface(pairs[1])
            setattr(descriptor, key, value)
            equal(f"reject surface {key}={value}", api.open(isolated, descriptor, wake, 3), (want, 0, 0))
        for label, kind, field, value, payload, want in [
            ("short header", 1, "size", 4, b"", BAD_ARGUMENT),
            ("reserved", 1, "reserved", 1, b"", BAD_ARGUMENT),
            ("unknown kind", 99, "code", 0, b"", BAD_ARGUMENT),
            ("unknown modifier", 1, "mods", 32, b"", BAD_ARGUMENT),
            ("nonfinite point", 1, "x", float("nan"), b"", BAD_ARGUMENT),
            ("nonboolean focus", 12, "code", 2, b"", BAD_ARGUMENT),
            ("invalid UTF-8", 9, "code", 0, bytes([255]), BAD_UTF8),
            ("midcodepoint IME offset", 10, "code", 2, bytes([0xc3, 0xa9]), BAD_ARGUMENT),
        ]:
            desc, handled = Input(), U32(123)
            desc.size, desc.kind = C.sizeof(desc), kind
            desc.text, desc.length = payload or None, len(payload)
            setattr(desc, field, value)
            equal(f"reject {label}", (api._input(a, C.byref(desc), C.byref(handled)), handled.value), (want, 0))
        checks["rejected_arguments"] = {"surface_records": 7, "input_records": 8, "theme_output_alias": 1}

        wrong = []
        def foreign_thread():
            wrong.extend((api.unbind(a), api.close(a), api.resize(a, 25, 25, 1), api.frame(a)))
        thread = threading.Thread(target=foreign_thread, daemon=True)
        thread.start()
        thread.join(5)
        if thread.is_alive():
            # Never destroy resources concurrently with an unexpected stuck foreign entry.
            print('Wrong-thread probe deadlocked; abandoning only the private test process.', file=sys.stderr, flush=True)
            os._exit(2)
        checks["wrong_thread"] = equal("reject calls without touching session", wrong,
                                         [WRONG_THREAD] * 3 + [(WRONG_THREAD, 0, IDLE)])
        equal("invoke application handler", api.press(hosts[1], b"Save"), 0)
        checks["callback_unbind_close_owner_mutation"] = equal("reentrant lifecycle is busy; mutation remains legal",
                                                                nested, [(BUSY, BUSY, 0)])
        for sid in (a, b):
            equal("hide session", api.visible(sid, False), (0, 1))
            equal("hidden frame", api.frame(sid), (0, 0, IDLE))
        before = len(wakes)
        equal("mutate while hidden", api.enable(hosts[1], b"Save", 0), 0)
        time.sleep(0.05)  # Give any erroneously queued worker notification a chance to arrive.
        equal("hidden mutation does not notify", len(wakes), before)
        checks["hidden_idle"] = True

        equal("unbind", api.unbind(a), 0)
        equal("detached frame has initialized outputs", api.frame(a), (STALE, 0, IDLE))
        # An unbound session still retains its host even though no native surface is attached.
        rc = api.destroy_host(hosts[1])
        if rc == 0:
            del hosts[1]  # On unexpected consumption never re-use a dangling pointer.
        checks["retained_detached_host"] = equal("detached session is still a lease", rc, BUSY)
        equal("duplicate unbind", api.unbind(a), STALE)
        windows.check_child(pairs[1])
        windows.remove(pairs[1])  # caller destroys the retired child only after successful unbind.
        pairs[1] = windows.new()
        checks["rebound_generation"] = equal("rebind after toolkit recreation",
            api.bind(a, windows.surface(pairs[1]), wake, 11), (0, 2))
        equal("resume rebound session", api.visible(a, True), (0, 1))
        equal("fresh wake generation and context", (11, a, 2) in wakes, True)
        retire(a)
        windows.check_child(pairs[1])
        equal("retired id remains stale", api.frame(a), (STALE, 0, IDLE))
        equal("retired close remains stale", api.close(a), STALE)
        checks["other_host_still_live"] = equal("untouched sibling remains valid", api.frame(b), (0, 0, IDLE))

        rc, new, gen = api.open(hosts[1], windows.surface(pairs[1]), wake, 12)
        equal("reopen same RuneHost", rc, 0)
        live.add(new)
        equal("session ids are not reused", new not in (a, b), True)
        equal("new session starts fresh", gen, 1)
        checks["reopened_id"] = new
        return checks
    finally:
        for sid in list(live):
            equal("cleanup session before its native window/host", api.close(sid), 0)
        for h in hosts.values():
            equal("idle host consumption", api.destroy_host(h), 0)
        windows.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--library", required=True, type=Path, help="absolute path to the exact production .dll or .so")
    args = parser.parse_args()
    if not args.library.is_absolute():
        parser.error("--library must be an absolute path")
    dll = args.library.resolve(strict=True)
    digest = hashlib.sha256()
    with dll.open("rb") as fp:
        for block in iter(lambda: fp.read(1024 * 1024), b""):
            digest.update(block)
    report = {"library": str(dll), "sha256": digest.hexdigest(), "platform": sys.platform}
    report["checks"] = validate(dll)
    print(json.dumps(report, indent=2), flush=True)


if __name__ == "__main__":
    main()
