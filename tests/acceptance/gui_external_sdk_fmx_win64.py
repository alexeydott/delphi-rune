"""A real Win64 window from an FMX consumer built entirely from the unzipped SDK."""
from __future__ import annotations

import argparse
import ctypes as C
import json
from pathlib import Path
import time

from atlas_content_theme_win64 import box_in_client
from feature_module_witness import witness
from isolated_win32 import TestDesktop
import native_gui_probe as ng
import theme_native_win64 as ui
from visual_probe import require

TITLE="External SDK FMX Proof"


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--exe",type=Path,required=True)
    p.add_argument("--exe-sha",required=True)
    p.add_argument("--dll",type=Path,required=True)
    p.add_argument("--dll-sha",required=True)
    p.add_argument("--out",type=Path,required=True)
    args=p.parse_args()
    exe,dll=args.exe.resolve(strict=True),args.dll.resolve(strict=True)
    exe_sha,dll_sha=ui.sha(exe),ui.sha(dll)
    require((exe_sha,dll_sha)==(args.exe_sha.lower(),args.dll_sha.lower()),"unverified external FMX inputs")
    out=args.out.resolve()
    out.mkdir(exist_ok=False)
    helper=ui.build_client(out)
    trace=out/"owner.txt"
    report={"scope":"Actual read-only UIA and input to only the test-owned HWND. FMX authors the native Rune tree; no instrumented retail build.",
            "exe_sha256":exe_sha,"dll_sha256":dll_sha,"complete":False}
    try:
        with TestDesktop() as desktop:
            win=ng.WindowSystem(desktop)
            old=win.set_dpi(C.c_void_p(-4))
            try:
                with ng.Demo(win,exe,TITLE,out/"window",[str(dll),str(trace)]) as d:
                    report["module"]=witness(d.process.pid,dll)
                    report["actual_dpi"]=d.scale()*96
                    tick=0
                    def one(name, expected):
                        nonlocal tick
                        def look():
                            nonlocal tick
                            tick+=1
                            tree=ui.ui_snapshot(d,helper,f"clean-fmx-{tick:03}",tree=True)
                            matches=[r for r in tree if r["name"]==name and
                                     r["role"]==expected and r["box"] and not r["offscreen"]]
                            return matches[0] if len(matches)==1 else None
                        return ng.await_observed(f"unique actual UIA {name!r}",look,4)
                    before=one("FMX owner waiting","ControlType.Text")
                    press=one("Apply SDK example","ControlType.Button")
                    require(press["enabled"],"external sample button not enabled")
                    d.save_frame("01-fmx-projected")
                    x,y,r,b=box_in_client(d,press)
                    cx,cy=round((x+r)/2),round((y+b)/2)
                    w,h=d.client()
                    require(0<=cx<w and 0<=cy<h,"native proof control is outside the actual HWND")
                    d.click(cx/d.scale(),cy/d.scale())
                    one("Owner accepted \U0001f642","ControlType.Text")
                    time.sleep(.16)
                    lines=trace.read_text(encoding="utf-8").splitlines()
                    require(lines==["ready: authored FMX presenter; native Rune visible viewport",
                                    "press=1; source UTF16=17; live Rune owner patch completed"],
                            "real owner action or no-echo check failed")
                    report["before_label"]=before["name"]
                    report["after_label"]="Owner accepted \U0001f642"
                    d.save_frame("02-fmx-owner-accepted")
                    d.post(ng.WM_CLOSE,0,0)
                    require(d.process.wait(6)==0,"clean external window did not close normally")
                    require(trace.read_text(encoding="utf-8").splitlines()==[
                        *lines,"close accepted after real owner action"],"unexpected close callback count")
                    report["owner_trace"]=trace.read_text(encoding="utf-8").splitlines()
                    report["complete"]=True
            finally:
                win.set_dpi(old)
    except (AssertionError,OSError,RuntimeError,ValueError) as err:
        report["failure"]=str(err)
        raise
    finally:
        (out/"receipt.json").write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",
                                        encoding="utf-8",newline="\n")
    print("PASS external FMX minimal clean SDK: actual native click, Emoji owner update, one close")


if __name__=="__main__":
    main()
