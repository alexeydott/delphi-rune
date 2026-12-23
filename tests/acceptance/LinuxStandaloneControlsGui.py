"""Actual FPC callback + X11 input on a disposable Xvfb, not a headless/injected event probe."""
from pathlib import Path
import sys
import time

from LinuxRibbonX11 import Window, private_x11


def exercise(exe, lib, scratch):
    with Window(exe, [], "Standalone Fields - SDK Probe", lib, scratch) as win:
        def rows():
            result = win.trace.read_text(encoding="utf-8").splitlines()
            assert not any(line.startswith("ERROR:") for line in result), result
            return result

        def expect(prefix, count=1):
            return win.wait(lambda: len([r for r in rows() if r.startswith(prefix)]) == count, prefix)

        def stable(expected, seconds=.55):
            start = time.monotonic()
            while time.monotonic() - start < seconds:
                assert rows() == expected, (expected, rows())
                assert win.proc.poll() is None and win.window() == win.xid
                time.sleep(.025)

        # Real link callback re-enters Pascal and updates a different genuine node quietly.
        win.click(53, 38)
        expect("action link activate app:offline ")
        win.click(192, 91)
        expect("select mode two ")
        # Disabled final segment is inert. An unchanged choice also must not fire.
        recorded = rows()
        win.click(319, 91)
        win.click(192, 91)
        stable(recorded, .25)

        # XQueryPointer proves the cursor actually remained over the target as the immutable
        # FPC callback+readback trace stayed stable. Leave by real pointer traversal, not WM posting.
        win.move(80, 161)
        expect("panel hover open ")
        recorded = rows()
        assert win.pointer() == (80, 161), win.pointer()
        stable(recorded, .65)
        assert win.pointer() == (80, 161)
        win.move(630, 405)
        expect("panel hover close ")
        assert len([r for r in rows() if r.startswith("panel hover ")]) == 2

        # Rune Kit gives modal close handlers one dismissal reason: a physical Esc
        # must report "close", not a fabricated inferred source (HoverCard is distinct).
        for target, x in (("drawer", 315), ("sheet", 521)):
            win.click(x, 165)
            expect(f"panel {target} open trigger ")
            win.key("Escape")
            expect(f"panel {target} close close ")
            # The trigger, not a removed modal surface, regained focus after dismissal.
            win.key("Return")
            expect(f"panel {target} open trigger ", 2)
            win.key("Escape")
            expect(f"panel {target} close close ", 2)
        evidence = rows()
        assert len([r for r in evidence if r.startswith("action link ")]) == 1
        assert len([r for r in evidence if r.startswith("select mode ")]) == 1
        win.close()
        assert rows() == evidence + ["closed"]
        print("PASS real X11", hex(win.xid), "; ".join(evidence), "clean close", flush=True)


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 2, exercise, "LinuxStandaloneControlsGui.py FPC_EXE LIB"))
