"""Exercise an actual native FPC Rune window from XTest on a disposable Xvfb.
This checks user input and pixels, not an OS IME, video-decoder or performance gate.
"""
import sys
import time
from LinuxRibbonX11 import Window, private_x11


def exercise(exe, lib, scratch):
    with Window(exe, [], "Rich controls - SDK probe", lib, scratch) as w:
        def rows():
            out = w.trace.read_text(encoding="utf-8").splitlines()
            assert not any(s.startswith("ERROR:") for s in out), out
            return out

        def expect(prefix, n=1):
            w.wait(lambda: sum(s.startswith(prefix) for s in rows()) == n, prefix)

        def chord(modifier, key):
            c = w.code(w.d, w.symbol(modifier.encode("ascii")))
            assert c and w.key_os(w.d, c, 1, 0)
            try:
                w.key(key)
            finally:
                assert w.key_os(w.d, c, 0, 0)
                w.sync(w.d, 0)

        def stable(lines, seconds=.28):
            end = time.monotonic() + seconds
            while time.monotonic() < end:
                assert w.proc.poll() is None and rows() == lines, rows()
                time.sleep(.025)

        # First focus is the author-declared native editor. Ordinary Enter inserts text;
        # Ctrl+Enter publishes one complete Unicode/selection snapshot. Draft stays local.
        w.key("Tab")
        w.key("End")
        w.key("Return")
        w.key("x")
        stable(["ready"])
        chord("Control_L", "Return")
        expect("code base<LF>x 2")
        w.key("z")
        w.key("Escape")
        w.click(81, 190)
        expect("check base<LF>x")
        assert sum(s.startswith("code ") for s in rows()) == 1
        # A following real button sees the committed text, not an earlier draft.
        w.click(118, 49)
        chord("Control_L", "End")
        w.key("b")
        w.click(81, 190)
        expect("check base<LF>xb")
        out = rows()
        assert out.index("code base<LF>xb 3") < out.index("check base<LF>xb"), out

        # A Markdown link is discovered from the actual first text row, not a document
        # helper that produces artificial activation. It changes a different chart quietly.
        hits = []
        for y in range(230, 290):
            p = w.pixels(14, y, 150, 1, 1)
            if p and len(set(p[:140])) > 5:
                hits.append(y)
        assert hits, "No rendered Markdown text"
        w.click(54, hits[len(hits)//2])
        expect("link app:sample/x 1")
        # Real pointer and small pixels-only readout above the plot; the owner's
        # two category labels are identical ("same"). Only its displayed number
        # changes there: first has value 2 and last has value 4. Capture both,
        # replay the path, and prove that neither hover publishes a selection.
        w.click(458, 290)
        expect("chart first ")
        w.move(460, 290)
        # The Kit places a caption and numeral on this row with a gap.
        # Locate the rightmost glyph from presented ink, not a hardcoded
        # system-font advance for "same"; ignore transient caption opacity.
        def readout():
            width, height = 112, 18
            colors = w.pixels(372, 180, width, height, 1)
            if len(colors) != width*height:
                return ()
            def contrast(v, bg):
                return max(abs(((v >> c) & 255) - ((bg >> c) & 255)) for c in (0, 8, 16))
            ink = [contrast(v, colors[i//width*width+width-1]) >= 45 for i, v in enumerate(colors)]
            columns = [x for x in range(width) if any(ink[x::width])]
            cuts = [right for left, right in zip(columns, columns[1:]) if right-left >= 5]
            if not cuts or columns[-1]-cuts[-1] >= 16:
                return ()
            start = cuts[-1]
            return tuple(ink[y*width+start+x] if start+x < width else False
                         for y in range(height) for x in range(18))
        def settled(description, excluded=None):
            previous, since = None, 0
            def scan():
                nonlocal previous, since
                frame = readout()
                if previous != frame:
                    previous, since = frame, time.monotonic()
                return frame if sum(frame) >= 6 and frame != excluded and time.monotonic() - since >= .10 else None
            return w.wait(scan, description)
        first = settled("first numeric readout")
        before_hover = rows()
        w.move(606, 290)
        assert w.pointer() == (606, 290)
        last = settled("different plotted numeral under actual pointer", first)
        changed = [i for i, (a, b) in enumerate(zip(first, last)) if a != b]
        assert len(changed) >= 5
        for value, mask in ((2, first), (4, last)):
            # An independently inspectable signature, not just an ROI hash.
            print("readout", value, "/".join("".join("#" if p else "." for p in mask[y:y+18]).strip(".")
                  for y in range(0, 324, 18) if any(mask[y:y+18])), flush=True)
        stable(before_hover)
        w.move(459, 290)
        w.wait(lambda: readout() == first, "first numeric glyph returns under real pointer")
        w.move(608, 290)
        w.wait(lambda: readout() == last, "last numeric glyph returns under real pointer")
        assert rows() == before_hover and w.pointer() == (608, 290)
        # Direct button press at the already-established pointer (no synthetic
        # command, no move): one owning commit of the same stable last category.
        w.button(True)
        w.button(False)
        expect("chart last ")
        w.key("Home")
        w.key("Return")
        expect("chart first ", 2)
        w.key("End")
        w.key("Return")
        expect("chart last ", 2)
        print("PASS physical chart hover", len(changed), "numeric-glyph pixels,",
              "2→4→2→4 with zero owner events before direct click", flush=True)
        before = rows()
        assert sum(row.startswith("link ") for row in before) == 1
        w.key("Return")
        stable(before)
        w.close()
        assert rows() == before + ["closed"]
        print("PASS actual X11", hex(w.xid), "; ".join(before), "clean close", flush=True)


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 2, exercise, "LinuxRichControlsGui.py FPC_EXE LIB"))
