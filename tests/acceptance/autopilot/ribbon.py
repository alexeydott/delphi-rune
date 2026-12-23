"""Instrumented Atlas Ribbon acceptance through Autopilot MCP.

Separate proof from the exact packaged RuneGuiDemo.exe. Only virtual input to
our own RuneWindow goes through the test command. Obtain geometry from current
read-only UIA, never from the former Atlas coordinate tables or owner injection.
"""
from __future__ import annotations

import argparse
import asyncio
import ctypes as C
import json
import os
from pathlib import Path
import tempfile
import xml.etree.ElementTree as ET

from atlas import until
from autopilot_support import TestDesktop, WindowSystem, check, json_call
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

import demo_appearance_win64 as appearance
import gui_atlas_ribbon_win64 as ribbon
import native_gui_probe as ng
import theme_native_win64 as ui
from atlas_content_theme_win64 import box_in_client
from feature_module_witness import witness


class ReadOnlyWindow(ng.Demo):
    def __init__(self, win, child, hwnd, evidence):
        self.win, self.process, self.hwnd, self.evidence = win, child, hwnd, evidence
        self.title, self.metric_suffix = ribbon.TITLE, False
        # The caller owns cleanup. Do not start a second process.
        self.check_target()


async def run(args):
    exe, bridge, server = [p.resolve(strict=True) for p in (args.exe,args.bridge,args.autopilot)]
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    tmp = out / "temp"
    tmp.mkdir()
    assets = args.assets.resolve(strict=True)
    labels = {n.get("id"):n.get("label") for n in ET.parse(assets / "atlas-ribbon.xml").iter()
              if n.get("id") and n.get("label")}
    report = {"scope":"Instrumented test-only Atlas Presenter via Autopilot MCP, not retail",
              "exe_sha256":ui.sha(exe),"dll_sha256":ui.sha(bridge),
              "ribbon_sha256":ui.sha(assets / "atlas-ribbon.xml"),"checks":[]}
    check(exe.name.casefold()=="runeautopilotdemo.exe","expected the instrumented fixture")
    check(report["exe_sha256"]==args.exe_sha.lower() and report["dll_sha256"]==args.dll_sha.lower(),
          "refusing to test another fixture or native bridge")
    env_before={v:os.environ.get(v) for v in ("TEMP","TMP","RUNE_BRIDGE_LIB_PATH")}
    os.environ.update({"TEMP":str(tmp),"TMP":str(tmp),"RUNE_BRIDGE_LIB_PATH":str(bridge)})
    try:
        # Keep even compiler/snapshot temporaries in this project's bounded run.
        helper=ui.build_client(out)
        with TestDesktop() as desktop:
            win=WindowSystem(desktop)
            old=win.set_dpi(C.c_void_p(-4))
            child=desktop.spawn(exe,["--atlas",str(assets)],out)
            try:
                def locate():
                    for hwnd,name in win.windows(child.pid):
                        cl=C.create_unicode_buffer(256)
                        win.get_class(hwnd,cl,len(cl))
                        if name==ribbon.TITLE and cl.value=="RuneWindow":
                            return hwnd
                    return None
                await until(locate,"No real Ribbon Atlas RuneWindow on the private desktop",12)
                view=ReadOnlyWindow(win,child,locate(),out)
                pipe=tmp / "Autopilot/active" / f"{child.pid}.pipe"
                await until(pipe.is_file,"No Autopilot discovery for our PID in project temp",12)
                report["loaded_module"]=witness(child.pid,bridge)
                params=StdioServerParameters(command=str(server),env=dict(TEMP=str(tmp),TMP=str(tmp)))
                async with (stdio_client(params) as (read,write), ClientSession(read,write) as mcp):
                    await mcp.initialize()
                    attached=json_call(await mcp.call_tool("attach",{"pid":child.pid}))
                    check(any(x["pid"]==child.pid for x in attached["targets"]),"wrong AutoPilot PID")
                    sequence=0

                    async def op(command,**extra):
                        data=json_call(await mcp.call_tool("call_method",{
                            "pid":child.pid,"name":"RuneFixture",
                            "args":dict(op=command,**extra),"timeoutms":3500,
                        }))
                        check(data.get("ok") is True,f"real Autopilot rejected {command}: {data}")
                        state=data["result"]["result"]
                        check(state["pid"]==child.pid and state["window_class"]=="RuneWindow",
                              "Autopilot response not from our real RuneWindow")
                        return state

                    def nodes():
                        nonlocal sequence
                        sequence+=1
                        return ui.ui_snapshot(view,helper,f"atlas-auto-{sequence:03}",tree=True)

                    def one(hint,kinds,caption,*,under=None,extra=lambda r:True):
                        def match():
                            rows=nodes()
                            by_id={ribbon.rowid(r):r for r in rows}
                            hit=[r for r in rows if ribbon.shown(r) and ribbon.roles(r) in kinds
                                 and r["name"]==caption and extra(r)
                                 and (under is None or ribbon.descendant(r,under,by_id))]
                            return hit[0] if len(hit)==1 else None
                        return ng.await_observed(hint,match,5)

                    async def click(action,row):
                        a,b,c,d=box_in_client(view,row)
                        x,y=(a+c)//2,(b+d)//2
                        w,h=view.client()
                        check(row["enabled"] and 0<=x<w and 0<=y<h,"ineligible live UIA geometry")
                        await op("ribbon_click",control=action,x=x,y=y,
                                 client_width=w,client_height=h,dpi=round(view.scale()*96))

                    report["window"]=await op("state")
                    tab=one("actual Controls tab",ribbon.TABS,labels["controls"])
                    await click("tab",tab)
                    one("Controls selected by Autopilot",ribbon.TABS,labels["controls"],
                        extra=lambda r:r["selected"] is True)
                    one("actual Controls command body",ribbon.ACTIONS,labels["galleryCaption"])
                    report["checks"].append("actual Controls tab selected")
                    mode=one("real Light Theme",ribbon.ACTIONS,labels["ThemeLight"])
                    await click("theme",mode)
                    one("Light checked",ribbon.ACTIONS,labels["ThemeLight"],extra=ribbon.checked)
                    appearance.require_state(view,"Light")
                    report["checks"].append("Light owner state and pixels changed")
                    await click("file",one("actual File trigger",ribbon.ACTIONS,labels["atlas_file"]))
                    f=one("actual full File pane",{"Window","Pane"},labels["atlas_file"])
                    p=one("real Images File page",ribbon.TABS,labels["atlas_media"],under=f)
                    await click("page",p)
                    one("Images selected inside File",ribbon.TABS,labels["atlas_media"],under=f,
                        extra=lambda r:r["selected"] is True)
                    one("real PNG export command",ribbon.ACTIONS,labels["btnExport"],under=f)
                    report["checks"].append("native File Images Page selected")
                    await op("key",key="escape")
                    overlay=one("document tab after one Escape",ribbon.TABS,labels["controls"],
                                extra=lambda r:r["selected"] is True)
                    check(ribbon.shown(overlay),"document focus scope not restored")
                    check(not any(ribbon.shown(r) and ribbon.roles(r) in {"Window","Pane"}
                                  and r["name"]==labels["atlas_file"] for r in nodes()),
                          "Backstage did not close on one genuine input")
                    report["checks"].append("one Escape restored selected document tab")
                    await op("close")
                    check(child.wait(8)==0,"normal test application close failed")
            finally:
                if child.poll() is None:
                    child.kill()
                    child.wait(5)
                child.close()
                if old:
                    win.set_dpi(old)
    finally:
        for v,old in env_before.items():
            if old is None:
                os.environ.pop(v,None)
            else:
                os.environ[v]=old
        (out/"autopilot-receipt.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("exe","bridge","autopilot","out","assets"):
        parser.add_argument("--"+name,type=Path,required=True)
    for name in ("exe-sha","dll-sha"):
        parser.add_argument("--"+name,required=True)
    asyncio.run(run(parser.parse_args()))


if __name__=="__main__":
    main()
