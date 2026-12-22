"""Exercise the shipped Delphi/Rune Input gallery on an inactive Win32 desktop.
Default: Field Atlas > Возможности > Ввод. Compare a Delphi-owned status line,
not the native focus outline: only accepted, routed change events can alter it.
Run: python tests/acceptance/input_gallery_native.py build/win64/RuneGuiDemo.exe
"""
from __future__ import annotations
import argparse, ctypes as C, json, time
from pathlib import Path
import native_gui_probe as ng
from atlas_native_edges import Session
from atlas_image_modes import new_run
from isolated_win32 import TestDesktop
from visual_probe import require

def run(exe,tab_x,page_y):
    out=new_run("input-gallery-"); print(out,flush=True)
    records=[]; result={"ok":False,"steps":records}
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop); prev=win.set_dpi(C.c_void_p(-4)); s=None
        try:
            s=Session(win,exe,out/"native")
            height=800
            s.d.resize(940,height); s.d.stable_frame((10,6,550,25),'initial-navigation'); s.click(tab_x,16); time.sleep(.8);
            s.d.save_frame('input-page-selected')
            status=(16,page_y+42,540,26)
            def capture():
                frame=s.d.frame()
                return frame.region(*s.d.physical(*status[:2]),*s.d.physical(*status[2:]))
            def scrolled(down):
                # WM_MOUSELEAVE is asynchronous on an inactive desktop. Never type
                # into an unrelated control if Windows discarded an emulated wheel.
                def at_edge():
                    f=s.d.frame()
                    if down:
                        r,g,b=f.pixel(*s.d.physical(45,height-80))
                        return r>235 and 80<g<170 and b<12  # fixed orange on the HSV hue bar
                    r,g,b=f.pixel(*s.d.physical(34,page_y+84))
                    return b>130 and g>r+22 and r<100  # left padding of Delphi Reset
                for x,y in [(760,550),(630,620),(450,530),(710,560)]:
                    if at_edge():return
                    s.wheel(x,y,-28 if down else 28)
                    if at_edge():return
                raise AssertionError("wheel did not reach the bottom" if down else "wheel did not reach the top")
            def top():scrolled(False)
            def bottom():scrolled(True)
            def action(tag,fn,at_bottom=False):
                if at_bottom:top()
                s.d.stable_frame(status,tag+"-before")
                old=capture()
                if at_bottom:bottom()
                fn()
                if at_bottom:top()
                after=s.d.stable_frame(status,tag+"-after")
                current=after.region(*s.d.physical(*status[:2]),*s.d.physical(*status[2:]))
                require(current!=old,"Delphi status did not change: "+tag)
                records.append(tag);print("PASS",tag,flush=True)
            def memo():
                s.click(100,page_y+165);s.d.key(ng.VK_END);time.sleep(.08);s.d.key(ng.VK_RETURN);time.sleep(.10);s.d.text("Line two")
            action("memo-enter-and-text",memo)
            action("slider",lambda:s.click(305,page_y+318))
            action("range-low",lambda:s.click(100,page_y+404))
            action("range-high",lambda:s.click(510,page_y+404))
            action("radio",lambda:s.click(130,page_y+490))
            action("switch",lambda:s.click(36,page_y+584))
            # The document is 1190 DIP tall; after reaching the bottom the coordinates
            # depend on client height, not on the top toolbar or monitor scale.
            b=height-1190
            def choose():
                s.click(130,b+667);time.sleep(.25)
                s.d.text("Памир");time.sleep(.3);s.d.save_frame("combo-filter")
                s.d.key(ng.VK_DOWN);s.d.key(ng.VK_RETURN);time.sleep(.25)
            action("combo-filter-and-choose",choose,True)
            action("number-step",lambda:s.click(590,b+783),True)
            def date():
                s.click(585,b+900);time.sleep(.3);s.d.save_frame("calendar-open")
                s.d.key(0x27);s.d.key(ng.VK_RETURN);time.sleep(.25)
            action("calendar-and-date",date,True)
            action("color",lambda:s.click(130,b+1055),True)
            def typed_hex():
                s.text(120,b+1136,"#1e70d4",erase=7);s.d.key(ng.VK_RETURN);time.sleep(.2)
                s.d.save_frame("typed-hex")
            action("typed-hex-color",typed_hex,True)
            def typed_red():
                s.click(262,b+1136);time.sleep(.2);s.d.save_frame("rgb-channels")
                s.text(73,b+1136,"91",erase=3);s.d.key(ng.VK_RETURN);time.sleep(.2)
            action("typed-rgb-channel",typed_red,True)
            action("delphi-reset",lambda:s.click(105,page_y+94))
            s.d.resize(640,420);s.d.stable_frame(status,"narrow")
            action("narrow-slider",lambda:s.click(170,page_y+317))
            action("narrow-reset",lambda:s.click(105,page_y+94))
            s.d.resize(940,height)
            s.finished();s=None;result["ok"]=True
        except BaseException as e:
            result["error"]=repr(e)
            if s:s.d.save_frame("failure")
            raise
        finally:
            if s:s.abort()
            if prev:win.set_dpi(prev)
            (out/"report.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("exe",type=Path)
    p.add_argument("--tab-x",type=int,default=568);p.add_argument("--page-y",type=int,default=76)
    args=p.parse_args();run(args.exe.resolve(),args.tab_x,args.page_y)
