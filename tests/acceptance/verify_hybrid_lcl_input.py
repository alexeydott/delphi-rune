"""X11 proof of the GTK2 adapter's wheel direction, edge fallback, and text/keyboard routing."""
import errno
import json
from pathlib import Path
import re
import sys
import time
from LinuxRibbonX11 import Window, private_x11
from verify_hybrid_lcl_x11 import child_window, capture, pulse


def verify(exe,lib,temp):
    with Window(exe, [], 'Rune Hybrid Input Fixture', lib, temp,
                {'RUNE_CPU_FIRST':'auto','GTK_IM_MODULE':'simple','LC_ALL':'C.UTF-8'}) as w:
        cached=""
        def tr():
            nonlocal cached
            try:
                s=w.trace.read_text(encoding="utf8",errors="replace")
                if len(s)>=len(cached): cached=s
            except OSError as e:
                if e.errno not in (errno.ENODATA,errno.EAGAIN): raise
            s=cached
            assert "error " not in s,s
            return s
        w.wait(lambda:bool(re.search(r"^draw [1-9]\d* gen",tr(),re.M)),"a completed surface frame")
        slot=child_window(w,520,214)
        def image():return capture(w,slot,(520,214))
        def color():return image().getpixel((35,35))
        def scroll(button,x=70,y=75):
            # GTK/Rune classify a sustained wheel gesture by its first axis. Start
            # a new discrete gesture rather than feeding a perpendicular notch into it.
            time.sleep(.35)
            w.move(x,y)
            assert w.button_os(w.d,button,1,0) and w.button_os(w.d,button,0,0)
            w.sync(w.d,0)
        # Red encodes tile column; green encodes row. A real forward movement reveals
        # larger indices in a fixed pixel, not just a frame count or a scrollbar twitch.
        wheel_before=tr().count("native-wheel");hwheel_before=tr().count("native-hwheel")
        base=color();scroll(5)
        down=w.wait(lambda:(q:=color()) and q[1]>base[1]+8 and q,"real GDK down -> larger row")
        scroll(4);w.wait(lambda:abs(color()[1]-base[1])<=3,"GDK up -> origin row")
        scroll(7);right=w.wait(lambda:(q:=color()) and q[0]>base[0]+5 and q,"GDK right -> larger column")
        scroll(6);w.wait(lambda:abs(color()[0]-base[0])<=3,"GDK left -> origin column")
        # After kinetic settling, the leading boundary and a non-scrollable area both
        # delegate to the native form; an in-range scroll above must actually consume.
        time.sleep(.3);n=tr().count("native-wheel")
        assert n==wheel_before and tr().count("native-hwheel")==hwheel_before,"claimed Rune wheel also hit LCL"
        scroll(4);w.wait(lambda:tr().count("native-wheel")==n+1,"one native fallback at leading vertical boundary")
        assert tr().split("native-wheel ")[-1].splitlines()[0]=="120"
        scroll(6);w.wait(lambda:tr().count("native-hwheel")==hwheel_before+1,"one native fallback at leading horizontal boundary")
        assert tr().split("native-hwheel ")[-1].splitlines()[0]=="-120"
        n=tr().count("native-wheel");scroll(5,500,196)
        w.wait(lambda:tr().count("native-wheel")==n+1,"one native fallback outside scrollable area")
        assert tr().split("native-wheel ")[-1].splitlines()[0]=="-120"
        # Actual Rune editor, not a native text widget. Unicode composition is not a
        # keypad/ASCII simulation; the GTK IM rules must deliver its final alpha once.
        w.click(300,39);w.key("q")
        def mod(name,state):
            code=w.code(w.d,w.symbol(name.encode("ascii")));w.key_os(w.d,code,state,0);w.sync(w.d,0)
        mod("Control_L",1);mod("Shift_L",1);w.key("u");mod("Shift_L",0);mod("Control_L",0)
        for k in ("0","3","b","1","Return"):w.key(k)
        w.click(290,95)
        def edits():
            prefix="event Editor change "
            return [json.loads(row[len(prefix):])["text"] for row in tr().splitlines()
                    if row.startswith(prefix) and row.endswith("}")]
        w.wait(lambda:bool(edits()) and edits()[-1]=="q\u03b1","Rune editor's exact committed text")
        values=edits()
        assert values.count("q\u03b1")==1 and all(v in ("q","q\u03b1") for v in values),values
        # Physical Tab in/out: verify there really is an intervening Rune button.
        w.click(295,39);w.key("Tab")
        acts=tr().count("event Action ");w.key("Return")
        w.wait(lambda:tr().count("event Action ")==acts+1,"single activation of the focused Rune button")
        before=tr().count("native-focus");w.key("Tab")
        w.wait(lambda:tr().count("native-focus")>before,"Tab at end leaves Rune for native sibling")
        w.close()
        print(json.dumps({'wheel_base':base,'down':down,'right':right,'edge_fallback':True,
                          'blank_fallback':True,'committed_text':'qα','keyboard_button':True},indent=2))


if __name__=="__main__":
    raise SystemExit(private_x11(__file__,2,verify,
                                "verify_hybrid_lcl_input.py RUNE_HYBRID_LCL_INPUT LIBRUNE_BRIDGE"))
