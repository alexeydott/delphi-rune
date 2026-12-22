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

        command("u")
        n = mark()
        w.key("End")
        up = seen(n, "ribbon_preview", "undo", phase="preview", count=3)
        w.key("Return")
        undo = seen(n, "ribbon_action", "undo", phase="commit", count=3)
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


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 3, exercise, __doc__))
