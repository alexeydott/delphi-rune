"""Use actual X11 input on an isolated FPC Ribbon Gallery. No system font installation,
external program launch, user display or IME profile. XTest keyboard input is not an OS IME test.
Usage: LinuxRibbonEditorGui.py <gallery> <bridge.so> <samples-dir>
"""
import hashlib
import json
import os
from pathlib import Path
import sys

from LinuxRibbonX11 import Window, private_x11


XML = """<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H">
<group id="one" label="Document">
<editBox id="source" width="146" maxLength="32" onChange="Edit"/>
<editBox id="mirror" width="146" text="old" onChange="ChangedMirror"/>
<button id="save" label="Confirm" onAction="Confirm"/>
</group><group id="two" label="Options">
<editBox id="blur" width="146" onChange="EditBlur"/>
<comboBox id="pick" width="146" onChange="Pick"><item id="a" label="Alpha"/><item id="b" label="Beta"/></comboBox>
<fontComboBox id="face" width="146" text="Rune Fixture Missing 749A" onChange="Font"/>
</group><group id="three" label="Amount">
<spinBox id="spin" width="110" min="0" max="9" step="2" value="0" onChange="Amount"/>
</group></tab></tabs></ribbon></customUI>
"""


def geometry(w):
    # Derive click points from the actual three rendered field borders. Rune adds
    # ID labels when XML has no explicit label, so a group-relative x can hit a
    # label instead of its input. Do not rely on a system theme's color values.
    left, top, width, height = 0, 115, 680, 66

    def scan():
        p = w.pixels(left, top, width, height, 1)
        if len(p) != width * height:
            return None

        def spans(y):
            off = y * width
            out, start = [], None
            for x in range(width):
                pixel = p[off + x]
                border = pixel != p[off - 2 * width + x] and pixel != p[off + 3 * width + x]
                if border and start is None:
                    start = x
                if not border and start is not None:
                    if x - start >= 54:
                        out.append((start, x))
                    start = None
            return out

        for y in range(2, 20):
            first = spans(y)
            if len(first) != 3 or min(b-a for a,b in first[:2]) < 100:
                continue
            for pitch in range(24, 31):
                second = spans(y + pitch)
                if len(second) == 2 and all(abs(a-c) <= 5 for (a,_),(c,_) in zip(first, second)):
                    return top+y, pitch, first
        return None

    return w.wait(scan, "three actual input borders and second editor row")


def exercise(gallery, lib, samples, scratch):
    # The scene is 1080x500 DIPs on this private 96 DPI Xvfb; 3 normal rows per group.
    # Columns below are inside the fields, not application-global screen coordinates.
    fixture = scratch / "editor.xml"
    fixture.write_text(XML, encoding="utf-8")
    provided = os.environ.get("RUNE_RIBBON_TEST_FONT")
    candidates = ([Path(provided)] if provided else
                  [Path(__file__).resolve().parents[1] / "ru-signs-font" / "RuSignsFont-Regular.ttf",
                   samples.parent / "ru-signs-font" / "RuSignsFont-Regular.ttf"])
    font = next((f.resolve() for f in candidates if f.is_file()), None)
    if font is None:
        raise AssertionError("Private font fixture missing; set RUNE_RIBBON_TEST_FONT")
    with Window(gallery, ["--samples-dir", str(samples), "--font", str(font),
                          "--xml", str(fixture), "--mirror-edit", "source", "mirror"],
                "Ribbon Gallery - Delphi / Rune", lib, scratch) as w:
        row, pitch, fields = geometry(w)
        y1 = row + pitch // 2
        y2, y3 = y1 + pitch, y1 + 2*pitch
        source, options, spin = [a + (b-a)//3 for a,b in fields]
        save = max(10, fields[0][0]-23)
        sample = (fields[0][0]+2, y1-8, min(112, fields[0][1]-fields[0][0]-6), 16)

        def rows():
            out = []
            for line in w.trace.read_bytes().split(b"\n")[:-1]:
                head, sep, body = line.partition(b": ")
                if sep and head in (b"RibbonEvent", b"RibbonOwner"):
                    out.append(json.loads(body))
            return out

        def mark():
            return len(rows())

        def until(at, kind, id_):
            return w.wait(lambda: next((r for r in rows()[at:] if r["event"] == kind and r["id"] == id_), None),
                          f"{kind}({id_})")

        def signatures(at):
            return [(r["event"], r["id"]) for r in rows()[at:]]

        def type_text(text):
            for char in text:
                w.key("space" if char == " " else char)

        def select_all():
            ctrl = w.code(w.d, w.symbol(b"Control_L"))
            assert ctrl and w.key_os(w.d, ctrl, 1, 0)
            try:
                w.key("a")
            finally:
                assert w.key_os(w.d, ctrl, 0, 0)
                w.sync(w.d, 0)

        def changed(before, x, y, width, height, least=12):
            def delta():
                current = w.pixels(x, y, width, height, 1)
                return len(current) == len(before) and sum(a != b for a, b in zip(before, current)) >= least
            w.wait(delta, "actual field or popup pixels changed")

        def valid_commit(r, text=None):
            assert r["phase"] == "commit" and r["revision"] == r["snapshot_revision"], r
            if text is not None:
                assert r["text"] == r["snapshot_text"] == text and r["value"] is None, r

        # A visible draft proves keyboard delivery. It is not owner state until Enter.
        at = mark()
        w.click(source, y1)
        before = w.pixels(*sample, 1)
        type_text("alpha"); changed(before, *sample, least=28)
        assert not rows()[at:], "Typing produced a premature user change"
        w.key("Return")
        first = until(at, "ribbon_change", "source")
        mirror = until(at, "editor_mirror", "mirror")
        valid_commit(first, "alpha")
        assert first["callback"] == "Edit" and mirror["source_id"] == "source" and mirror["text"] == "alpha"
        assert mirror["source_revision"] == first["revision"] and mirror["revision"] == first["revision"] + 1
        assert signatures(at) == [("ribbon_change", "source"), ("editor_mirror", "mirror")], rows()[at:]

        at = mark()
        w.click(source, y1); w.key("End")
        before = w.pixels(*sample, 1)
        type_text("discard"); changed(before, *sample, least=24)
        w.key("Escape"); w.click(save, y3)
        fence = until(at, "ribbon_action", "save")
        assert signatures(at) == [("ribbon_action", "save")] and fence["revision"] == mirror["revision"], rows()[at:]

        # Focus leaves a different editor via an ordinary pointer command. Exactly one
        # commit precedes its original action; the nested mirror is intentionally not invoked.
        at = mark()
        w.click(options, y1); type_text("blur"); w.click(save, y3)
        action = until(at, "ribbon_action", "save"); blur = until(at, "ribbon_change", "blur")
        valid_commit(blur, "blur")
        assert signatures(at) == [("ribbon_change", "blur"), ("ribbon_action", "save")], rows()[at:]
        assert action["generation"] == blur["generation"] == first["generation"]
        assert action["revision"] == blur["revision"] == mirror["revision"] + 1

        # Editable combo: independently commit free text, then an actual popup item.
        at = mark()
        w.click(options, y2); type_text("free"); w.key("Return")
        free = until(at, "ribbon_change", "pick"); valid_commit(free, "free")
        assert free["selected_index"] is None and free["item_id"] is None and free["snapshot_selected_id"] is None
        at = mark()
        w.click(options, y2)
        popup_region = (fields[1][0]-10, y2+16, 350, 110)
        old = w.pixels(*popup_region, 1)
        w.key("Down"); changed(old, *popup_region, least=55)
        type_text("beta"); w.key("Down"); w.key("Return")
        chosen = until(at, "ribbon_change", "pick"); valid_commit(chosen, "Beta")
        assert chosen["callback"] == "Pick" and chosen["item_id"] == chosen["snapshot_selected_id"] == "b"
        assert chosen["selected_index"] == chosen["snapshot_selected_index"] == 1
        w.click(save, y3); until(at, "ribbon_action", "save")
        assert signatures(at) == [("ribbon_change", "pick"), ("ribbon_action", "save")], rows()[at:]

        # Seed is an unavailable authored family. It must not be silently substituted,
        # and a new available private choice must retain provenance and canonical spelling.
        at = mark()
        w.click(options, y3); select_all(); type_text("rusignsfont hybrid"); w.key("Return")
        family = until(at, "ribbon_change", "face"); valid_commit(family, "RuSignsFont Hybrid")
        assert family["callback"] == "Font" and family["font_source"] == family["snapshot_font_source"] == "private"
        at = mark()
        w.click(options, y3); select_all(); type_text("not a registered face"); w.key("Return"); w.key("Escape")
        w.click(save, y3); fence = until(at, "ribbon_action", "save")
        assert signatures(at) == [("ribbon_action", "save")] and fence["revision"] == family["revision"], rows()[at:]

        # A true spin-key change reports the typed integer. Unchanged Enter is a no-op.
        at = mark()
        w.click(spin, y1); w.key("Up"); amount = until(at, "ribbon_change", "spin")
        valid_commit(amount)
        assert amount["value"] == amount["snapshot_value"] == 2 and amount["text"] is None and amount["callback"] == "Amount"
        w.key("Return"); w.click(save, y3); until(at, "ribbon_action", "save")
        assert signatures(at) == [("ribbon_change", "spin"), ("ribbon_action", "save")], rows()[at:]
        w.close()
        result = {"pass": True, "actual_xid": hex(w.xid), "fixture_sha256": hashlib.sha256(fixture.read_bytes()).hexdigest(),
                  "commit": first["text"], "mirror": mirror["text"], "cancel_fenced": True,
                  "blur_before_action": True, "combo_free": free["text"], "combo_item_id": chosen["item_id"],
                  "font_family": family["text"], "font_source": family["font_source"], "spin_value": amount["value"],
                  "owner_mirrors": sum(r["event"] == "editor_mirror" for r in rows()), "clean_exit": True,
                  "input": "XTest keyboard and pointer; no real OS IME asserted"}
        print(json.dumps(result, separators=(",", ":")))


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 3, exercise, __doc__))
