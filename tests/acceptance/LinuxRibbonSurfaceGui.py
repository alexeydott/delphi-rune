"""Exercise real X11 input on the FPC Ribbon surface consumer, not injected ABI events.
Usage: LinuxRibbonSurfaceGui.py <gallery> <librune_bridge.so> <samples-dir>
The fixture and all window events are private/local; no preferences or documents are changed.
"""
import hashlib
import json
import os
from pathlib import Path
import sys
import time

from LinuxRibbonX11 import Window, private_x11


class MotionWitness:
    """Observe (not inject) real X pointer/crossing/geometry events during keyboard Undo."""
    def __init__(self, window):
        import ctypes as C
        from LinuxRibbonX11 import bind
        self.w, self.c = window, C

        class Event(C.Union):
            _fields_ = [("kind", C.c_int), ("pad", C.c_long * 24)]

        self.event = Event
        self.pending = bind(window.x, "XPending", C.c_int, C.c_void_p)
        self.next = bind(window.x, "XNextEvent", C.c_int, C.c_void_p, C.POINTER(Event))
        select = bind(window.x, "XSelectInput", C.c_int, C.c_void_p, C.c_ulong, C.c_long)
        # Separate X connection; independent of the application's own subscription.
        select(window.d, window.xid, (1 << 6) | (1 << 4) | (1 << 5) | (1 << 17))
        window.sync(window.d, 0)

    def geometry(self):
        c, w = self.c, self.w
        x, y, child = c.c_int(), c.c_int(), c.c_ulong()
        assert w.translate(w.d, w.xid, w.root, 0, 0, c.byref(x), c.byref(y), c.byref(child))
        return x.value, y.value, *w.pointer()

    def drain(self):
        w, out = self.w, []
        w.sync(w.d, 0)
        while self.pending(w.d):
            event = self.event()
            self.next(w.d, self.c.byref(event))
            out.append(event.kind)
        return out


def nested_focus(gallery, lib, samples, scratch, font):
    """First Escape closes the grid only; Return reopens it from the restored row."""
    import ctypes as C
    from LinuxRibbonX11 import bind
    from verify_ribbon_surfaces_wave3 import XML

    scratch.mkdir()
    source = scratch / "Narrow.xml"
    source.write_bytes(XML)  # same authored fixture as the Win64 accessibility gate
    args = ["--samples-dir", str(samples), "--font", str(font), "--xml", str(source)]
    with Window(gallery, args, "Ribbon Gallery - Delphi / Rune", lib, scratch) as w:
        wide = w.pixels(18, 160, 42, 30, 2)
        resize = bind(w.x, "XResizeWindow", C.c_int, C.c_void_p, C.c_ulong, C.c_uint, C.c_uint)
        assert resize(w.d, w.xid, 340, 500)
        w.sync(w.d, 0)
        w.wait(lambda: w.pixels(18, 160, 42, 30, 2) != wide, "real collapsed Format layout")

        def areas():
            # Small flat painted regions unique to the parent menu / child grid.
            return w.pixels(206, 361, 6, 6, 2), w.pixels(245, 298, 5, 5, 1)

        def settled(predicate, description):
            # Opening and dismissal animate; do not make a faded intermediate
            # colour the expected appearance of a fully open menu.
            state = [None, 0.0]
            def sample():
                a = areas()
                if not predicate(a):
                    state[0] = None
                elif a != state[0]:
                    state[:] = [a, time.monotonic()]
                elif time.monotonic() - state[1] >= .14:
                    return a
                return None
            return w.wait(sample, description)

        def rows():
            return [json.loads(data) for line in w.trace.read_bytes().split(b"\n")[:-1]
                    for kind, sep, data in [line.partition(b": ")] if sep and kind == b"RibbonEvent"]

        def phases(start):
            return [(r["phase"], r["revision"]) for r in rows()[start:]
                    if r["event"] == "ribbon_preview" and r["id"] == "preview"]

        base = settled(lambda a: True, "settled collapsed ribbon")
        w.click(36, 178)
        parent = settled(lambda a: a[0] != base[0], "visible, fully painted Format group")
        w.click(80, 298)
        settled(lambda a: a[1] != parent[1], "visible, fully painted Templates grid")
        start = len(rows())
        w.move(265, 129)
        first = w.wait(lambda: next((r for r in rows()[start:] if r.get("id") == "preview"
                                     and r.get("item_id") == "tile_red" and r.get("phase") == "preview"), None),
                       "tile hover before leaving nested grid")
        w.key("Escape")
        w.wait(lambda: ("cancel", first["revision"]) in phases(start), "nested preview rollback")
        w.wait(lambda: areas() == parent, "first Escape closes only child, not parent")
        assert phases(start) == [("preview", first["revision"]), ("cancel", first["revision"])]
        assert w.pointer() == (265, 129)
        w.key("Return")  # no pointer move or app-side focus injection
        w.wait(lambda: areas()[1] != parent[1], "restored row reopens same grid")
        w.key("Escape")
        w.wait(lambda: areas() == parent, "return to parent from reopened grid")
        mark = len(rows())
        w.key("Escape")
        w.wait(lambda: areas() == base, "outer popup dismissed independently")
        assert w.window() == w.xid
        w.close()
        assert not phases(mark), "parent close repeated an already completed rollback"
        assert not any(r["event"] in ("ribbon_change", "ribbon_action") for r in rows()[start:])
        print(json.dumps({"pass": True, "xid": hex(w.xid), "nested_two_escapes": True,
                          "enter_reopened_same_row": True, "extra_cancel_on_parent_close": 0}))


def exercise(gallery, lib, samples, scratch):
    source = Path(__file__).with_name("RibbonSurfaceConsumer.xml").resolve(strict=True)
    envfont = os.environ.get("RUNE_RIBBON_TEST_FONT")
    roots = [source.parents[1] / "ru-signs-font" / "RuSignsFont-Regular.ttf",
             samples.parent / "ru-signs-font" / "RuSignsFont-Regular.ttf"]
    font = (Path(envfont).resolve(strict=True) if envfont else next(f for f in roots if f.is_file()))
    args = ["--samples-dir", str(samples), "--font", str(font),
            "--xml", str(source), "--toggle-context", "ctx", "format"]
    with Window(gallery, args, "Ribbon Gallery - Delphi / Rune", lib, scratch) as w:
        def events():
            data = w.trace.read_bytes().split(b"\n")[:-1]
            return [json.loads(body) for line in data for name, sep, body in [line.partition(b": ")]
                    if sep and name in (b"RibbonEvent", b"RibbonOwner")]

        def mark():
            return len(events())

        def find(start, event, ident=None, **fields):
            for row in events()[start:]:
                if row["event"] == event and (ident is None or row.get("id") == ident) and all(
                        row.get(k) == v for k, v in fields.items()):
                    return row
            return None

        def seen(start, event, ident=None, **fields):
            return w.wait(lambda: find(start, event, ident, **fields),
                          f"{event}/{ident}/{fields}; trace at {start}")

        def sample():
            return w.pixels(0, 90, 560, 165, 3)

        def key_frame(key, stage):
            before = sample()
            w.key(key)
            w.wait(lambda: sample() != before, stage)

        def root_tips():
            key_frame("F10", "shown keyboard badges on actual ribbon pixels")

        def command(key, tab="h", tabid="home", opens=True):
            root_tips()
            n = mark()
            w.key(tab)
            seen(n, "ribbon_select_tab", tabid)
            if opens:
                key_frame(key, "shown control overlay " + key)
            else:
                w.key(key)

        # Physical split-button coordinates of the authored fixture at 96 DPI.
        # Witness the popup on screen before entering a row. A posted synthetic
        # mouse move alone cannot prove that the system pointer stayed there.
        held_ms = {}
        for ident, arrow, hover, probe, item in [
                ("ink", (60, 164), (120, 237), (116, 233), "blue"),
                ("undo", (122, 164), (152, 226), (351, 222), "older")]:
            w.move(920, 460)
            before = w.pixels(*probe, 6, 8, 1)
            w.click(*arrow)
            w.wait(lambda: w.pixels(*probe, 6, 8, 1) != before, ident + " popup presented")
            n = mark()
            w.move(*hover)
            preview = seen(n, "ribbon_preview", ident, phase="preview", item_id=item)
            t = time.monotonic()
            while time.monotonic() - t < .65:
                assert w.pointer() == hover and not find(n, "ribbon_preview", ident, phase="cancel"), ident
                time.sleep(.025)
            held_ms[ident] = round((time.monotonic()-t)*1000)
            w.key("Escape")
            cancel = seen(n, "ribbon_preview", ident, phase="cancel")
            row_events = [r for r in events()[n:] if r.get("id") == ident]
            assert [r["phase"] for r in row_events] == ["preview", "cancel"], row_events
            assert cancel["revision"] == preview["revision"] and cancel["item_id"] is None
            w.wait(lambda: w.pixels(*probe, 6, 8, 1) == before, ident + " popup dismissed")

        # The target from <commands> is invoked precisely once. Its pin is not a second command.
        n = mark()
        root_tips()
        w.key("1")
        q = seen(n, "ribbon_action", "sharedSave", source="qat", source_id="pinSave")
        assert q["callback"] == "SaveDocument" and q["snapshot_qat_pinned"] == ["pinSave"], q
        assert q["snapshot_qat_ids"] == ["pinSave", "pinCopy"] and q["snapshot_qat_position"] == "above", q

        # A navigated state and a read-only preview use different callbacks and revisions.
        command("g")
        n = mark()
        w.key("End")
        prev = seen(n, "ribbon_preview", "look", phase="preview", item_id="flat")
        assert prev["snapshot_selected_id"] == "facet" and prev["snapshot_revision"] == prev["revision"], prev
        w.key("Escape")
        canceled = seen(n, "ribbon_preview", "look", phase="cancel")
        assert canceled["item_id"] is None and canceled["snapshot_selected_id"] == "facet", canceled
        assert canceled["revision"] == prev["revision"] and not find(n, "ribbon_change", "look"), canceled
        command("g")
        n = mark()
        w.key("End")
        seen(n, "ribbon_preview", "look", phase="preview", item_id="flat")
        w.key("Return")
        g = seen(n, "ribbon_change", "look", phase="commit", item_id="flat")
        assert g["callback"] == "ChooseStyle" and g["snapshot_selected_id"] == "flat", g
        assert g["snapshot_revision"] == g["revision"] == prev["revision"] + 1, g

        # Ink/Undo pointer tests parked the real pointer on the middle row of
        # this future popup. Never move it to make End choose the correct row.
        motion = MotionWitness(w)
        command("u")
        n = mark()
        pos = motion.geometry()
        assert pos[2:] == (152, 226)
        motion.drain()
        w.key("End")
        up = seen(n, "ribbon_preview", "undo", phase="preview", count=3)
        until_enter = motion.drain()
        w.key("Return")
        undo = seen(n, "ribbon_action", "undo", phase="commit")
        physical = until_enter + motion.drain()
        actual = [(r["phase"], r.get("item_id"), r.get("count")) for r in events()[n:]
                  if r.get("id") == "undo" and r["event"] in ("ribbon_preview", "ribbon_action")]
        assert pos == motion.geometry() and not physical, (pos, motion.geometry(), physical, actual)
        from_end = actual.index(("preview", "oldest", 3))
        assert actual[from_end:] == [("preview", "oldest", 3), ("commit", "oldest", 3)], (
            "stationary pointer stole keyboard Undo", actual, pos, physical)
        assert up["undo_ids"] == undo["undo_ids"] == ["newest", "older", "oldest"], undo
        assert undo["item_id"] == "oldest" and undo["callback"] == "UndoDocument", undo
        command("u")
        n = mark()
        w.key("End")
        still = seen(n, "ribbon_preview", "undo", phase="preview", count=3)
        assert still["undo_ids"] == undo["undo_ids"], "The renderer consumed application history"
        w.key("Escape")
        seen(n, "ribbon_preview", "undo", phase="cancel")

        # No Color must differ from transparent-looking white, Automatic, and unset.
        command("c")
        n = mark()
        w.key("Right")
        blue = seen(n, "ribbon_preview", "ink", phase="preview", item_id="blue")
        assert blue["color"] == "#0044EE" and blue["snapshot_color"] == "#E00000", blue
        w.key("Right")
        none = seen(n, "ribbon_preview", "ink", phase="preview", no_color=True)
        assert none["color"] is None and not none["automatic"] and not none["snapshot_no_color"], none
        w.key("Return")
        ink = seen(n, "ribbon_change", "ink", no_color=True, action="no_color")
        assert ink["snapshot_no_color"] and ink["color"] is None and ink["snapshot_color"] is None, ink
        assert not ink["snapshot_automatic"] and ink["revision"] == ink["snapshot_revision"], ink

        # Only the caller-authorized in-memory action changes the contextual tab.
        n = mark()
        command("s", opens=False)
        show = seen(n, "context_toggle", source_id="showCtx", context_visible=True, active_tab="format")
        assert show["revision"] == show["source_revision"] + 1, show
        n = mark()
        command("x", tab="p", tabid="format", opens=False)
        hide = seen(n, "context_toggle", source_id="hideCtx", context_visible=False, active_tab="home")
        assert hide["revision"] == hide["source_revision"] + 1, hide
        assert not find(n, "ribbon_select_tab", "home"), "Owner's fallback echoed as a user selection"

        n = mark()
        root_tips()
        w.key("f")
        opened = seen(n, "ribbon_navigation", "file", source="backstage", open=True, action="open")
        assert opened["active_page"] == opened["snapshot_backstage_page"] == "info" and opened["snapshot_backstage_open"], opened
        w.key("Escape")
        closed = seen(n, "ribbon_navigation", "file", source="backstage", open=False)
        assert not closed["snapshot_backstage_open"] and closed["revision"] == opened["revision"] + 1, closed

        assert w.window() == w.xid, "Native XID was replaced"
        def cancels():
            return [r for r in events() if r["event"] == "ribbon_preview" and r["phase"] == "cancel"]
        before_close = cancels()
        w.close()
        assert cancels() == before_close, "Closing a settled popup emitted another cancellation"
        all_rows = events()
        for kind, id_, count in [("ribbon_change", "look", 1), ("ribbon_change", "ink", 1),
                                 ("ribbon_action", "undo", 1), ("ribbon_action", "sharedSave", 1)]:
            assert len([r for r in all_rows if r["event"] == kind and r.get("id") == id_]) == count, (kind, id_)
        print(json.dumps({"pass": True, "xid": hex(w.xid), "gallery_sha256": hashlib.sha256(gallery.read_bytes()).hexdigest(),
                          "bridge_sha256": hashlib.sha256(lib.read_bytes()).hexdigest(), "gallery": ["facet", "flat"],
                          "undo": undo["undo_ids"], "no_color": ink["snapshot_no_color"],
                          "context": [show["active_tab"], hide["active_tab"]], "qat": q["source_id"],
                          "pointer_hold_ms": held_ms, "file_open_close": [opened["open"], closed["open"]], "clean_close": True}, separators=(",", ":")))

    nested_focus(gallery, lib, samples, scratch / "nested", font)


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 3, exercise, __doc__))
