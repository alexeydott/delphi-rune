"""Real keyboard entry to wide and overflow fixed utility placements on a private X11 display.
Usage: LinuxRibbonUtilitiesGui.py <FPC Gallery> <absolute librune_bridge.so> <samples-dir>
"""
import ctypes as C
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

from LinuxRibbonX11 import Window, bind, private_x11


def exercise(gallery, lib, samples, scratch):
    tests = Path(__file__).resolve().parent
    fixture=tests/"RibbonUtilitiesConsumer.xml"
    font=tests.parent/"ru-signs-font/RuSignsFont-Regular.ttf"
    with Window(gallery,["--samples-dir",str(samples),"--font",str(font),"--xml",str(fixture)],
                "Ribbon Gallery - Delphi / Rune",lib,scratch) as w:
        def events():
            data=w.trace.read_bytes()
            assert b"Error: " not in data, data[-1500:]
            return [json.loads(payload) for line in data.split(b"\n")[:-1]
                    for tag,sep,payload in [line.partition(b": ")] if tag==b"RibbonEvent" and sep]

        def actions():
            return [e for e in events() if e["event"]=="ribbon_action"]

        def key_frame(k,width):
            def pixels():return w.pixels(4,84,width-8,161,4)
            before=pixels();w.key(k)
            w.wait(lambda: pixels()!=before,"visible keyboard route "+k)

        resize=bind(w.x,"XResizeWindow",C.c_int,C.c_void_p,C.c_ulong,C.c_uint,C.c_uint)
        def set_width(width):
            assert resize(w.d,w.xid,width,630)
            w.sync(w.d,0)
            def confirmed():
                p=subprocess.run(["xwininfo","-id",hex(w.xid)],text=True,capture_output=True,timeout=2)
                return re.search(r"^\s*Width:\s*"+str(width)+r"\s*$",p.stdout,re.MULTILINE) and bool(w.pixels(width-8,124,4,4,1))
            w.wait(confirmed,"actual client width "+str(width))
            # Wait out the first resize/present before comparing keyboard pixels.
            previous=None;since=time.monotonic()
            def settled():
                nonlocal previous,since
                row=w.pixels(4,85,width-8,125,5)
                if row!=previous: previous=row;since=time.monotonic()
                return time.monotonic()-since>.12
            w.wait(settled,"settled ribbon after resizing")

        def command(width,keys,target,source_id,source="utilities"):
            n=len(actions())
            key_frame("F10",width)
            if source=="utilities":
                key_frame("u",width)
            for key in keys:w.key(key)
            e=w.wait(lambda: next((x for x in actions()[n:] if x["source"]==source),None),"typed "+target)
            callback="ShowGuide" if target=="guide" else "ChoosePolicy"
            assert (e["id"],e["source_id"],e["phase"],e["callback"])==(target,source_id,"commit",callback),e
            if target=="guide": assert e["href"]=="app:guide",e
            assert len(actions())==n+1,e
            return [width,e["source"],e["source_id"],e["id"],e["revision"]]

        results=[]
        w.move(10,480)
        set_width(340)
        n=len(actions()); key_frame("F10",340);key_frame("u",340);key_frame("Escape",340)
        assert len(actions())==n,"dismissing the overflow menu invoked a command"
        results.append(command(340,["Home","Return"],"systemPolicy","useSystem"))
        results.append(command(340,["Home","Down","Return"],"lightPolicy","useLight"))
        set_width(990)
        results.append(command(990,["Home","Right","Return"],"lightPolicy","useLight"))
        # Hidden and disabled trailing targets must not consume End/Enter.
        # The last eligible target only passes its inert URI back to this app.
        results.append(command(990,["End","Return"],"guide","seeGuide"))
        results.append(command(990,["1"],"systemPolicy","pinSystem","qat"))
        assert w.window()==w.xid and len(actions())==5
        w.close()
        assert len(actions())==5,"teardown invoked an extra command"
        print(json.dumps({"pass":True,"xid":hex(w.xid),"gallery":hashlib.sha256(gallery.read_bytes()).hexdigest(),
                          "library":hashlib.sha256(lib.read_bytes()).hexdigest(),"routes":results,"cleanup":True}))


if __name__=="__main__":
    sys.exit(private_x11(__file__,3,exercise,__doc__))
