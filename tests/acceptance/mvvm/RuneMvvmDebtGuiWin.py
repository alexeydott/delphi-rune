"""Win64 acceptance in an exclusive private desktop; input goes to the Rune HWND."""
import asyncio
import json
import os
from pathlib import Path
import sys
import time
from RuneMvvmDebtGuiScenarios import run

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"controller"))
from binding_probe_support import (ClientSession,StdioServerParameters,TestDesktop,Windows,
                                   artifact,await_observed,json_call,parse_args,stdio_client)


class Ui:
    def __init__(self,win,hwnd,slot,app,mcp,case):
        self.win,self.hwnd,self.slot,self.app,self.mcp,self.case=win,hwnd,slot,app,mcp,case
        self.dpi=win.sys.get_dpi(slot)/96
        assert self.dpi>0

    async def op(self,method,**kw):
        value=json_call(await self.mcp.call_tool(method,dict(pid=self.app.pid,**kw)))
        if not value.get("ok",True): raise AssertionError(value)
        return value.get("result",value)

    async def host(self,name):
        await self.op("click",path="DebtProbe."+name)

    async def state(self):
        return json.loads((await self.op("read_property",path="DebtProbe",propName="ProbeState"))["value"])

    async def click(self,x,y):
        assert self.win.sys.owner(self.slot)==self.app.pid
        self.win.click(self.slot,x,y);await asyncio.sleep(.12)

    async def key(self,name,shift=False):
        self.win.key(self.slot,{"Down":0x28,"Up":0x26,"Return":0x0d,"Escape":0x1b,
                    "Home":0x24,"End":0x23,"Right":0x27}[name],shift)
        await asyncio.sleep(.065)

    async def char(self,s):
        assert len(s)==1
        self.win.message(self.slot,0x102,ord(s),1);await asyncio.sleep(.065)

    async def move_off(self):
        lp=round(291*self.dpi)<<16|round(469*self.dpi)
        self.win.message(self.slot,0x200,0,lp)
        await asyncio.sleep(.1)

    async def surface_focused(self):
        return self.win.focus(self.hwnd)==self.slot

    async def frame(self):
        width,height=self.win.client(self.slot)
        pw,ph=self.win.client(self.hwnd)
        assert width<=pw and height<=ph and width>=round(480*self.dpi) and height>=round(300*self.dpi)
        f=await_observed("nonblank Rune capture",lambda:(v if (v:=self.win.sys.capture(self.slot,width,height)).is_nonblank() else None),5)
        scale=self.dpi;case=self.case
        class Frame:
            def pixel(self,x,y):
                return f.pixel(round(x*scale),round(y*scale))
            def save(self,name):
                f.save(case/(name+".png"))
        return Frame()


async def scenario(mode,args,desktop):
    case=args.out/mode;case.mkdir()
    app=desktop.spawn(args.exe,["--"+mode],args.exe.parent)
    try:
        win=Windows(desktop,app.pid)
        hwnd=await_observed("test form",lambda:next((h for h,t in win.sys.windows(app.pid)
                            if t=="Rune MVVM debt acceptance" and win.class_name(h)=="TRuneMvvmDebtForm"),None),18)
        slot=await_observed("test Rune child",lambda:win.child(hwnd,"TRuneVclHost"),12)
        async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rd,wr),ClientSession(rd,wr) as mcp:
            await mcp.initialize();ui=Ui(win,hwnd,slot,app,mcp,case);await ui.op("attach")
            await ui.host("FocusSurface")
            await_observed("Rune surface focused",lambda:win.focus(hwnd)==slot,5)
            proof=await run(mode,ui)
            proof.update(pid=app.pid,surface=slot,dpi=round(ui.dpi*96))
            await ui.host("Quit")
        assert app.wait(10)==0
        return proof
    finally:
        if app.poll() is None: app.kill()
        app.close()


async def main(args):
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(args.lib)
    with TestDesktop() as desktop:
        receipt=dict(exe=artifact(args.exe),library=artifact(args.lib),evidence="PID-scoped Autopilot + actual Rune HWND + PrintWindow")
        for mode in args.mode or ("custom","combo","dock","dockhidden"):
            receipt[mode]=await scenario(mode,args,desktop)
            (args.out/"report.json").write_text(json.dumps(receipt,indent=2),encoding="utf-8")
    print(json.dumps(receipt,indent=2))


if __name__=="__main__":
    asyncio.run(main(parse_args(__doc__,configure=lambda p:p.add_argument("--mode",choices=["custom","combo","dock","dockhidden"],action="append"))))
