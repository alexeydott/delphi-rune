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
        # Pointer onto the second bar's band then keyboard End/Enter selects by key,
        # not by display label (both labels deliberately identical).
        w.click(458, 290)
        w.key("End")
        w.key("Return")
        expect("chart last ")
        before = rows()
        assert sum(row.startswith("link ") for row in before) == 1
        w.key("Return")
        stable(before)
        w.close()
        assert rows() == before + ["closed"]
        print("PASS actual X11", hex(w.xid), "; ".join(before), "clean close", flush=True)


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 2, exercise, "LinuxRichControlsGui.py FPC_EXE LIB"))
