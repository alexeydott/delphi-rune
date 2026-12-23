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
import shutil
from pathlib import Path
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
    fixtures={}
    if args.extended:
        # The existing IDropTarget probe can read only its two fixed filenames
        # beside its own copied fixture. Never place test inputs near retail.
        local=out/"fixture"
        local.mkdir()
        private_exe=local/exe.name
        shutil.copyfile(exe,private_exe)
        check(ui.sha(private_exe)==args.exe_sha.lower(),"fixture copy changed")
        exe=private_exe
        fixed=local/"shell-drop-fixtures"
        fixed.mkdir()
        for name,colors in (("drop first-ЖΩ.png", ribbon.IMPORT_INK),
                            ("drop second-二.png", ribbon.OTHER_INK)):
            file=fixed/name
            file.write_bytes(ribbon.marker_png(colors))
            fixtures[file]=ui.sha(file)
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
                    if args.extended:
                        ext=report["extended"]={}
                        await click("tab",one("real Features Ribbon tab",ribbon.TABS,labels["features"]))
                        one("selected Features",ribbon.TABS,labels["features"],
                            extra=lambda r:r["selected"] is True)
                        await click("tab",one("actual Events worksheet tab",ribbon.TABS,labels["TabEvents"],
                                              extra=lambda r:r["id"]=="t-TabEvents"))
                        one("selected Events worksheet",ribbon.TABS,labels["TabEvents"],
                            extra=lambda r:r["selected"] is True and r["id"]=="t-TabEvents")

                        def label(ident,prefix=None):
                            def located():
                                rows=nodes()
                                idx={ribbon.rowid(r):r for r in rows}
                                ancestor=[r for r in rows if ribbon.body_id(r,ident) and ribbon.shown(r)]
                                if len(ancestor)!=1:
                                    return None
                                hits=[r for r in rows if ribbon.shown(r) and (r["name"] or r["value"])
                                      and ribbon.descendant(r,ancestor[0],idx)
                                      and (prefix is None or (r["name"] or r["value"]).startswith(prefix))]
                                return (hits[0]["name"] or hits[0]["value"]) if len(hits)==1 else None
                            return ng.await_observed(f"actual Delphi status {ident} {prefix}",located,5)

                        def pixels(ident):
                            n=one(f"native {ident} rect",{"Group","Image","Pane"},"",
                                  extra=lambda r:ribbon.body_id(r,ident))
                            x,y,r,b=box_in_client(view,n)
                            w,h=view.client()
                            check(0<=x<r<=w and 0<=y<b<=h,f"owned graphic ROI is clipped: {n}")
                            return view.frame().region(x,y,r-x,b-y)

                        prior=label("egActionResult")
                        old_canvas=pixels("egCanvas")
                        old_svg=pixels("egSvg")
                        await click("control",one("actual Ribbon redraw",ribbon.ACTIONS,labels["eventDraw"]))
                        ext["draw_status"]=label("egActionResult","Контур: закат")
                        check(ext["draw_status"]!=prior,"vector redraw did not reach Delphi")
                        def vector_repaint():
                            n=pixels("egCanvas")
                            diff=sum(old_canvas[i:i+3]!=n[i:i+3] for i in range(0,len(n),3))
                            return diff if diff>100 else None
                        ext["changed_canvas_pixels"]=ng.await_observed("real distinct vector frame",vector_repaint,5)
                        check(old_svg==pixels("egSvg"),"independent SVG changed with the canvas")
                        ext["svg_unchanged"]=True
                        for ident,prefix in (("egPlay","Движение:"),("egPause","Пауза:"),
                                             ("egSeek","Пауза: 50%"),("egStop","Остановлена:")):
                            await click("control",one(f"actual Ribbon animation {ident}",ribbon.ACTIONS,
                                labels[ident],extra=lambda r:("-rib-" in r["id"]
                                      and r["id"].endswith("-command-"+ident.encode().hex()))))
                            ext[ident]=label("egActionResult",prefix)

                        region=one("live file drop target",{"Group","Pane"},"",
                                   extra=lambda r:ribbon.body_id(r,"egDrop"))
                        x,y,r,b=box_in_client(view,region)
                        w,h=view.client()
                        drop=dict(control="event-drop",dpi=round(view.scale()*96),client_width=w,
                                  client_height=h,x=(x+r)//2,y=(y+b)//2)
                        check(0<=drop["x"]<w and 0<=drop["y"]<h,"owned drop zone is not visible")
                        prior=label("egDropResult")
                        for phase in ("enter","over","leave"):
                            await op("ribbon_file_drop",phase=phase,**drop)
                        check(label("egDropResult")==prior,"OLE leave changed the document status")
                        ext["ole_leave_unchanged"]=True
                        for phase in ("enter","over","drop"):
                            drop_ack=await op("ribbon_file_drop",phase=phase,**drop)
                        check(drop_ack["drop_effect"]==1 and drop_ack["drop_format"]==
                              "Shell IDataObject / CF_HDROP","actual Windows target rejected the shell copy")
                        ext["ole_owner_status"]=label("egDropResult","Получено: 2. Первый файл: ")
                        check(any(file.name in ext["ole_owner_status"] for file in fixtures),
                              "Delphi did not report a real fixed shell file")
                        check(all(ui.sha(file)==digest for file,digest in fixtures.items()),
                              "shell copy changed the fixture inputs")
                        report["checks"].append("vector and SVG; retained animation commands; real two-file OLE copy/leave")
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
    parser.add_argument("--extended",action="store_true",help="also run native owned Events/OLE checks")
    asyncio.run(run(parser.parse_args()))


if __name__=="__main__":
    main()
