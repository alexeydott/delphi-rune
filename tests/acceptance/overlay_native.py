"""Real Win64/Delphi/Rune portal checks using an application-owned inactive desktop."""
import ctypes
from contextlib import contextmanager
import json
import sys
import time
from pathlib import Path
import native_gui_probe as ng
from isolated_win32 import TestDesktop
from visual_probe import require

@contextmanager
def dpi(win):
    prev=win.set_dpi(ctypes.c_void_p(-4))
    try: yield win
    finally:
        if prev: win.set_dpi(prev)

def check(exe, out):
    with TestDesktop() as desktop, dpi(ng.WindowSystem(desktop)) as win, ng.Demo(win, exe, "Rune FMX - popup interaction probe", out, []) as d:
        d.start()
        d.save_frame("frame-start")
        def stable(name):
            # Capture only the settled surface, not the first transparent animation frame.
            time.sleep(.42)
            return d.stable_frame((0,0,*d.logical_size()),name)
        def move(x,y):
            d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(*d.physical(x,y)))
            time.sleep(.20)
        def right(x,y):
            move(x,y)
            pt=ng.pack_pt(*d.physical(x,y));d.post(0x0204,2,pt);time.sleep(.07);d.post(0x0205,0,pt)
        def events():
            f=out/"overlay-events.jsonl"
            return [json.loads(l) for l in f.read_text(encoding="utf-8-sig").splitlines() if l.strip()] if f.is_file() else []
        def count(owner, name, key=None, value=None):
            return sum(e["name"]==owner and e["event"]==name and (key is None or e["payload"].get(key)==value) for e in events())
        def expect(owner, name, key=None, value=None, n=1):
            ng.await_observed(f"{owner}/{name} {key}={value} x{n}", lambda:count(owner,name,key,value)==n,3.8)
        move(100,145); expect("ovpHint","overlay_open"); expect("ovpHint","pointer_enter")
        move(600,150); expect("ovpHint","pointer_leave"); expect("ovpHint","overlay_close","reason","leave")
        # A posted WM_MOUSEMOVE on an inactive desktop does not actually move the user's cursor;
        # Windows can send WM_MOUSELEAVE by itself. Use actual keyboard focus for a sustained hint.
        d.click(100,101); time.sleep(.18); d.key(ng.VK_TAB); time.sleep(.28); stable("hover-tooltip")
        d.key(0x1B); expect("ovpHint","overlay_close","reason","dismiss")
        d.click(100,192);expect("ovpDetails","overlay_open");stable("popover");d.click(640,370);expect("ovpDetails","overlay_close")
        d.click(100,282);expect("ovpDialog","overlay_open");stable("modal")
        d.click(34,234); time.sleep(.15)
        require(not count("ovpDialog","overlay_close") and not count("ovpToast","overlay_open"),
                "modal backdrop dismissed or activated the background notification button")
        d.key(0x1B);expect("ovpDialog","overlay_close")
        d.key(ng.VK_RETURN);expect("ovpDialog","overlay_open",n=2);d.key(0x1B);expect("ovpDialog","overlay_close",n=2)
        right(100,101);expect("ovpMenu","overlay_open");stable("mouse-context")
        d.key(ng.VK_DOWN);time.sleep(.15);d.key(ng.VK_RETURN);expect("ovpMenu","overlay_action","id","pin")
        require(count("ovpMenu","overlay_close")==0,"select emitted duplicate close")
        d.key(0x5D);expect("ovpMenu","overlay_open",n=2);d.key(0x1B);expect("ovpMenu","overlay_close")
        d.click(100,234);expect("ovpToast","overlay_open");stable("toast")
        d.click(100,282);expect("ovpDialog","overlay_open",n=3)
        d.key(0x1B);expect("ovpDialog","overlay_close",n=3)
        ng.await_observed("toast timeout on idle UI",lambda:count("ovpToast","overlay_close","reason","timeout")==1,7)
        # Standard Dialog autofocus begins at Close. Tab reaches the first authored action.
        d.click(100,282); expect("ovpDialog","overlay_open",n=4)
        time.sleep(.32); d.key(ng.VK_TAB); time.sleep(.13); d.key(ng.VK_RETURN)
        expect("ovpDialog","overlay_action","id","publish")
        stable("publication-notice")
        require(count("ovpToast","overlay_open")==1,
                "a programmatic Delphi toast was reported as a second user press")
        ng.await_observed("dependent programmatic notification expired",
                          lambda:count("ovpToast","overlay_close","reason","timeout")==2,7)
        d.close()
        require(d.process.wait(6)==0,"Delphi callback failed")
    print("PASS: actual Win64 focus return, modal shield, notifications, menu action, keyboard, tooltip enter/leave, outside popover; "+str(out))
if __name__=="__main__":
    check(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())