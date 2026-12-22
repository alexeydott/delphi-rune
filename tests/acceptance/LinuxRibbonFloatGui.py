"""Check both true FPC Ribbon windows on private Xvfb, not just headless startup.
Usage: LinuxRibbonFloatGui.py <gallery> <ribbon-demo> <bridge.so> <samples-dir>
"""
import sys

from LinuxRibbonX11 import Window, private_x11


def exercise(gallery, demo, lib, samples, scratch):
    fixture = scratch / "button.xml"
    fixture.write_text('<customUI><ribbon><tabs><tab id="home" label="Home"><group id="group" label="Test">'
                       '<button id="probe" label="Verify" onAction="Inspect"/></group></tab></tabs></ribbon></customUI>',
                       encoding="utf-8")
    cases = [
        (gallery, ["--samples-dir", str(samples), "--xml", str(fixture)],
         "Ribbon Gallery - Delphi / Rune", (34, 135), "probe | button | callback: Inspect"),
        (demo, [], "Ribbon UI - Delphi / Rune", (32, 63), "event=ribbon_action id=save callback=SaveDocument"),
    ]
    for exe, args, title, pos, wanted in cases:
        with Window(exe, args, title, lib, scratch) as window:
            window.click(*pos)
            window.wait(lambda: wanted in window.trace.read_text(encoding="utf-8"), "a callback from a real click")
            window.close()
            print(f"PASS: {title} XID {window.xid:#x}, real callback, regular close")


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 4, exercise, __doc__))
