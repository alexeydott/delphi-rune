"""Run real B1 custom family projection on an isolated Win32 desktop or private GTK2 Xvfb."""
import argparse
import asyncio
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from RuneProjectionFamiliesGuiScenario import run


def artifact(path):
    h=hashlib.sha256()
    with path.open("rb") as f:
        for b in iter(lambda:f.read(1048576),b""): h.update(b)
    return {"name":path.name,"sha256":h.hexdigest()}


def write_report(args, proof, evidence):
    report={"exe":artifact(args.exe),"library":artifact(args.lib),
            "evidence":evidence,"scenario":proof}
    (args.out/"report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2))


async def run_win(args):
    from RuneMvvmDebtGuiWin import Ui
    from binding_probe_support import (ClientSession, StdioServerParameters, TestDesktop, Windows,
                                       await_observed, stdio_client)
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
    from feature_module_witness import witness

    class FamilyUi(Ui):
        async def host(self,name):
            await self.op("click",path="FamilyProbe."+name)
        async def state(self):
            return json.loads((await self.op("read_property",path="FamilyProbe",propName="ProbeState"))["value"])
        async def drag(self, points):
            assert self.win.sys.owner(self.slot)==self.app.pid
            def pos(pt):
                x,y=(round(v*self.dpi) for v in pt)
                return y<<16|x
            p=pos(points[0])
            assert self.win.sys.post(self.slot,0x200,0,p)
            assert self.win.sys.post(self.slot,0x201,1,p)
            try:
                await asyncio.sleep(.08)
                for pt in points[1:]:
                    p=pos(pt)
                    assert self.win.sys.post(self.slot,0x200,1,p)
                    await asyncio.sleep(.08)
            finally:
                assert self.win.sys.post(self.slot,0x202,0,p)
            await asyncio.sleep(.15)

    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(args.lib)
    args.out.mkdir(parents=True,exist_ok=False)
    with TestDesktop() as desktop:
        app=desktop.spawn(args.exe,["--families"],args.exe.parent)
        try:
            win=Windows(desktop,app.pid)
            hwnd=await_observed("family test form",lambda:next((h for h,t in win.sys.windows(app.pid)
                       if t=="Rune typed family acceptance" and win.class_name(h)=="TRuneFamilyGuiForm"),None),18)
            slot=await_observed("test Rune child",lambda:win.child(hwnd,"TRuneVclHost"),12)
            module=witness(app.pid,args.lib)
            async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rd,wr),ClientSession(rd,wr) as mcp:
                await mcp.initialize()
                ui=FamilyUi(win,hwnd,slot,app,mcp,args.out);await ui.op("attach")
                await ui.host("FocusSurface")
                await_observed("Rune surface focused",lambda:win.focus(hwnd)==slot,5)
                proof=await run(ui)
                final_module=witness(app.pid,args.lib)
                assert module["sha256"]==final_module["sha256"]
                proof.update(pid=app.pid,surface=slot,dpi=round(ui.dpi*96),
                             loaded_bridge_sha256=final_module["sha256"],
                             loaded_bridge_witness=module["source"])
                await ui.host("Quit")
            assert app.wait(10)==0
            write_report(args,proof,"PID-scoped Autopilot + actual Rune child HWND + PrintWindow")
        finally:
            if app.poll() is None: app.kill()
            app.close()


def run_linux(args):
    from RuneMvvmDebtGuiX11 import Ui
    from LinuxRibbonX11 import Window

    class FamilyUi(Ui):
        async def host(self,name):
            i=["ScheduleChoices","ToggleNumber","ToggleVeto","ToggleSlider","FocusSurface","Quit","ScheduleReload","ReplaceChild"].index(name)
            await self.click(55+(i%4)*118,self.height+21+(i//4)*40)
        async def drag(self,points):
            self.w.move(self.px(points[0][0]),self.px(points[0][1]))
            await asyncio.sleep(.06)
            self.w.button(True)
            try:
                await asyncio.sleep(.08)
                for x,y in points[1:]:
                    self.w.move(self.px(x),self.px(y))
                    await asyncio.sleep(.08)
            finally:
                self.w.button(False)
            await asyncio.sleep(.15)

    if not args.private:
        env=dict(os.environ)
        for name in ("DISPLAY","WAYLAND_DISPLAY","WAYLAND_SOCKET","DBUS_SESSION_BUS_ADDRESS","DBUS_SESSION_BUS_PID"):
            env.pop(name,None)
        env["RUNE_FAMILY_GUI_PRIVATE"]="yes"
        env["GDK_DPI_SCALE"]="1"
        return subprocess.run(["dbus-run-session","--","xvfb-run","-a","-s",f"-screen 0 1800x1050x24 -dpi {args.dpi}",
                   sys.executable,"-B",str(Path(__file__).resolve()),"--private",
                   "--exe",str(args.exe),"--lib",str(args.lib),"--out",str(args.out),"--dpi",str(args.dpi)],env=env).returncode
    if os.environ.get("RUNE_FAMILY_GUI_PRIVATE")!="yes" or not re.fullmatch(r":\d+(?:\.0)?",os.environ.get("DISPLAY","")):
        raise RuntimeError("Only private Xvfb is supported")
    subprocess.run(["xrdb","-merge","-"],input=f"Xft.dpi: {args.dpi}\n",check=True,text=True)
    args.out.mkdir(parents=True,exist_ok=False)
    state=args.out/"state.json"
    with tempfile.TemporaryDirectory(prefix="rune-family-gtk-") as scratch,Window(
          args.exe,["--families",str(state)],"Rune typed family acceptance",args.lib,args.out,
          env={"XDG_CACHE_HOME":str(Path(scratch)/"cache"),"XDG_CONFIG_HOME":str(Path(scratch)/"config")}) as w:
        ui=FamilyUi(w,args.out,state,args.dpi)
        proof=asyncio.run(run(ui))
        proof.update(pid=w.proc.pid,xid=w.xid,dpi=ui.dpi,
                     loaded_bridge_sha256=artifact(args.lib)["sha256"],
                     loaded_bridge_witness="exact ELF path verified in child /proc/maps by Window")
        asyncio.run(ui.host("Quit"))
        assert w.proc.wait(10)==0
        write_report(args,proof,"private GTK2 X11/XTest + XGetImage; native ELF mapped")
    return 0


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--exe",type=Path,required=True)
    p.add_argument("--lib",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True,help="fresh receipt directory")
    p.add_argument("--autopilot",type=Path)
    p.add_argument("--dpi",type=int,choices=[96,144],default=144)
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    args=p.parse_args()
    args.exe=args.exe.resolve(strict=True)
    args.lib=args.lib.resolve(strict=True)
    args.out=args.out.resolve()
    if sys.platform=="win32":
        if args.autopilot is None: p.error("--autopilot required on Windows")
        args.autopilot=args.autopilot.resolve(strict=True)
        asyncio.run(run_win(args))
    else:
        raise SystemExit(run_linux(args))
