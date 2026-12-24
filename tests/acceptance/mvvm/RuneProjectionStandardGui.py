"""Independent stock progress acceptance through actual Rune rendering and native owner buttons."""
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
import time


def sha(path):
    with path.open("rb") as f: return hashlib.file_digest(f,"sha256").hexdigest()


async def scenario(ui):
    proof={"steps":[],"images":[],"fill_samples":{}}
    async def until(label,predicate,timeout=9):
        end=time.monotonic()+timeout
        while True:
            s=await ui.state()
            if s:
                assert s["errors"]==s["bound_fallback"]==s["wrong_sender"]==0,(label,s)
                assert not s["source_visible"] and not s["source_allocated"],(label,s)
                assert s["contract_checks"]>=16,(label,s)
                assert (s["progress"],s["minimum"],s["maximum"])==(s["mirror"],s["mirror_minimum"],s["mirror_maximum"]),(label,s)
                if predicate(s):
                    proof["steps"].append(label)
                    return s
            if time.monotonic()>=end: raise AssertionError((label,s))
            await asyncio.sleep(.075)

    def rgb(v):
        return ((v>>16)&255,(v>>8)&255,v&255) if isinstance(v,int) else tuple(v[:3])
    def distance(a,b):
        return sum(abs(x-y) for x,y in zip(a,b))

    async def shot(name,predicate=lambda _:True):
        end=time.monotonic()+7
        while True:
            f=await ui.frame()
            if predicate(f):
                f.save(name);proof["images"].append(name);return f
            if time.monotonic()>=end:
                f.save(name+"-unexpected");raise AssertionError("No rendered witness: "+name)
            await asyncio.sleep(.075)

    init=await until("exact opted-in standard source, adversarial contracts and native mirror",
        lambda s:s["generation"]==1 and s["owner_changes"]==0 and s["mirror_allocated"] and s["progress"]==-25 and s["minimum"]==-50 and s["maximum"]==50)
    gen=init["generation"]
    await ui.move_off()
    first=await shot("progress-quarter-initial",lambda f:distance(rgb(f.pixel(65,56)),rgb(f.pixel(350,56)))>40)
    accent=rgb(first.pixel(65,56));track=rgb(first.pixel(350,56));base=rgb(first.pixel(460,56))
    assert distance(accent,track)>40 and distance(accent,base)>40
    def fill(f):
        return sum(distance(rgb(f.pixel(x,56)),accent)<distance(rgb(f.pixel(x,56)),track) and distance(rgb(f.pixel(x,56)),accent)<60
                   for x in range(24,416))
    def near(f,expected):
        return abs(fill(f)-expected)<=5
    def record_fill(name,f):
        proof["fill_samples"][name]=fill(f)
    record_fill("initial",first);assert near(first,96),(fill(first),accent,track)

    # Real pointer and key input targeted to a passive Rune bar must not change
    # the source, trigger its native owner callback, or fall through to application code.
    await ui.click(330,56)
    await ui.drag([(70,56),(140,56),(240,56),(340,56)])
    await ui.key("Right")
    await asyncio.sleep(.2)
    passive=await until("passive real click, held drag and key cannot change source or execute callbacks",
        lambda s:s["progress"]==-25 and s["owner_changes"]==0 and s["generation"]==gen)
    await ui.move_off()
    same=await shot("progress-passive-inert",lambda f:near(f,96))
    record_fill("passive",same)

    await ui.host("Zero")
    zero=await until("owner sets actual native source minimum without creating a source HWND",
        lambda s:s["progress"]==-50 and s["generation"]==gen and s["owner_changes"]==(1 if s["has_owner_change"] else 0))
    f=await shot("progress-zero",lambda f:near(f,0));record_fill("zero",f)
    await ui.host("Half")
    half=await until("owner sets actual source midpoint and the visible native mirror follows",
        lambda s:s["progress"]==0 and s["minimum"]==-50 and s["generation"]==gen and s["owner_changes"]==(2 if s["has_owner_change"] else 0))
    f=await shot("progress-half",lambda f:near(f,196));record_fill("half",f)
    await ui.native_mirror("native-mirror-half")
    await ui.host("Full")
    full=await until("owner sets inclusive maximum",lambda s:s["progress"]==50 and s["generation"]==gen)
    f=await shot("progress-full",lambda f:near(f,392));record_fill("full",f)
    await ui.host("Half")
    await until("owner returns midpoint",lambda s:s["progress"]==0 and s["minimum"]==-50)
    before=await shot("progress-before-equal-fraction",lambda f:near(f,196))
    await ui.host("ShiftRange")
    shifted=await until("owner changes signed range while retaining the exact same normalized fraction and generation",
        lambda s:s["minimum"]==-100 and s["maximum"]==100 and s["progress"]==0 and s["generation"]==gen)
    after=await shot("progress-equal-fraction",lambda f:near(f,196))
    assert all(rgb(before.pixel(x,56))==rgb(after.pixel(x,56)) for x in range(24,416)),"Equal fraction changed actual fill pixels"
    record_fill("equal_fraction",after)

    await ui.host("ToggleEnabled")
    disabled=await until("disabled source progress remains owner-controlled",lambda s:not s["progress_enabled"] and s["generation"]==gen)
    await ui.click(330,56);await ui.key("Right");await asyncio.sleep(.15)
    await until("disabled passive input remains inert",lambda s:s["progress"]==0 and s["owner_changes"]==disabled["owner_changes"])
    await ui.host("Quarter")
    q=await until("owner updates disabled source and visible mirror",lambda s:not s["progress_enabled"] and s["progress"]==-50 and s["generation"]==gen)
    assert q["owner_changes"]==disabled["owner_changes"]+(1 if q["has_owner_change"] else 0)
    await ui.host("ToggleEnabled")
    await until("reenable does not fabricate owner event",lambda s:s["progress_enabled"] and s["owner_changes"]==q["owner_changes"])
    f=await shot("progress-reenabled-quarter",lambda f:near(f,96));record_fill("quarter",f)

    await ui.host("ToggleVisible")
    hidden=await until("source's own Visible false hides the projected passive bar",lambda s:not s["progress_visible"])
    await shot("progress-hidden",lambda f:all(distance(rgb(f.pixel(x,56)),base)<8 for x in range(35,410,15)))
    await ui.host("Full")
    hidden_full=await until("hidden owner update is retained without showing source or recreating document",
        lambda s:not s["progress_visible"] and s["progress"]==100 and s["generation"]==gen)
    assert hidden_full["owner_changes"]==hidden["owner_changes"]+(1 if hidden_full["has_owner_change"] else 0)
    await shot("progress-hidden-updated",lambda f:all(distance(rgb(f.pixel(x,56)),base)<8 for x in range(35,410,15)))
    await ui.host("ToggleVisible")
    visible=await until("shown projected bar reflects latest hidden update",lambda s:s["progress_visible"] and s["owner_changes"]==hidden_full["owner_changes"])
    f=await shot("progress-shown-full",lambda f:near(f,392));record_fill("shown_full",f)
    await ui.host("ResetRange")
    final=await until("signed range and fraction restored in original generation with no hidden HWND",
        lambda s:s["progress"]==-25 and s["minimum"]==-50 and s["maximum"]==50 and s["generation"]==gen)
    f=await shot("progress-final-quarter",lambda f:near(f,96));record_fill("final",f)
    assert final["owner_changes"]>=0 and final["progress_visible"] and final["progress_enabled"]
    proof["final"]=final;return proof


async def run_win(args):
    from RuneMvvmDebtGuiWin import Ui
    from binding_probe_support import (ClientSession,StdioServerParameters,TestDesktop,Windows,await_observed,stdio_client)
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
    from feature_module_witness import witness
    class StandardUi(Ui):
        async def host(self,name):
            await self.op("click",path="StandardProbe."+name)
        async def state(self):
            return json.loads((await self.op("read_property",path="StandardProbe",propName="ProbeState"))["value"])
        async def drag(self,points):
            assert self.win.sys.owner(self.slot)==self.app.pid
            def lp(pt):return round(pt[1]*self.dpi)<<16|round(pt[0]*self.dpi)
            self.win.sys.post(self.slot,0x200,0,lp(points[0]));self.win.sys.post(self.slot,0x201,1,lp(points[0]))
            try:
                await asyncio.sleep(.08)
                for pt in points[1:]:
                    self.win.sys.post(self.slot,0x200,1,lp(pt));await asyncio.sleep(.08)
            finally:self.win.sys.post(self.slot,0x202,0,lp(points[-1]))
            await asyncio.sleep(.12)
        async def native_mirror(self,name):
            hwnd=await_observed("independent native progress child",lambda:self.win.child(self.hwnd,"TProgressBar"),5)
            assert self.win.sys.owner(hwnd)==self.app.pid
            # Print the actual stock child into a padded DIB (the shared
            # capture helper's minimum height is 64 pixels), then retain only
            # the real child client rectangle. Do not capture the Rune parent
            # or infer the native mirror's pixels from the source state.
            from native_gui_probe import ClientFrame
            w,h=self.win.client(hwnd);assert w>64 and 0<h<w
            deadline=time.monotonic()+7
            while True:
                pad=self.win.sys.capture(hwnd,w,max(64,h))
                f=ClientFrame(w,h,pad.region(0,0,w,h))
                a=f.pixel(w//10,h//2);b=f.pixel(w*9//10,h//2)
                def dist(x,y):return sum(abs(i-j) for i,j in zip(x,y))
                filled=sum(dist(f.pixel(x,h//2),a)<dist(f.pixel(x,h//2),b) for x in range(2,w-2))
                # Native smooth progress can still animate after Position has
                # committed. Wait for the actual visible half, not merely a
                # two-color transitional frame.
                if dist(a,b)>30 and abs(filled-(w-4)/2)<=max(5,w*.025):
                    f.save(self.case/(name+".png"));return
                if time.monotonic()>=deadline:
                    f.save(self.case/(name+"-unexpected.png"))
                    raise AssertionError(("Native mirror midpoint not settled",a,b,w,h,filled))
                await asyncio.sleep(.1)
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(args.lib)
    args.out.mkdir(parents=True,exist_ok=False)
    with TestDesktop() as desktop:
        app=desktop.spawn(args.exe,["--standard"],args.exe.parent)
        try:
            win=Windows(desktop,app.pid)
            hwnd=await_observed("standard progress test form",lambda:next((h for h,t in win.sys.windows(app.pid) if t=="Rune standard progress acceptance"),None),18)
            slot=await_observed("test Rune child",lambda:win.child(hwnd,"TRuneVclHost"),12)
            module=witness(app.pid,args.lib)
            async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rd,wr),ClientSession(rd,wr) as mcp:
                await mcp.initialize();ui=StandardUi(win,hwnd,slot,app,mcp,args.out);await ui.op("attach")
                await ui.host("FocusSurface")
                await_observed("Rune surface focused",lambda:win.focus(hwnd)==slot,5)
                proof=await scenario(ui)
                final=witness(app.pid,args.lib);assert module["sha256"]==final["sha256"]
                proof.update(dpi=round(ui.dpi*96),loaded_bridge_sha256=final["sha256"],loaded_bridge_witness=final["source"])
                await ui.host("Quit")
            assert app.wait(10)==0
            write_report(args,proof,"PID-scoped Autopilot and real child HWND/PrintWindow")
        finally:
            if app.poll() is None:app.kill()
            app.close()


def run_linux(args):
    from RuneMvvmDebtGuiX11 import Ui
    from LinuxRibbonX11 import Window
    class StandardUi(Ui):
        async def host(self,name):
            i=["Zero","Half","Full","ShiftRange","ToggleEnabled","ToggleVisible","FocusSurface","Quit","Quarter","ResetRange"].index(name)
            await self.click(55+(i%4)*118,self.height+21+(i//4)*40)
        async def drag(self,points):
            self.w.move(self.px(points[0][0]),self.px(points[0][1]));self.w.button(True)
            try:
                await asyncio.sleep(.08)
                for x,y in points[1:]:
                    self.w.move(self.px(x),self.px(y));await asyncio.sleep(.08)
            finally:self.w.button(False)
            await asyncio.sleep(.12)
        async def native_mirror(self,name):
            from PIL import Image
            x,y,w,h=map(self.px,(20,430,400,20));pixels=self.w.pixels(x,y,w,h,1)
            assert len(pixels)==w*h and len(set(pixels))>2
            im=Image.new("RGB",(w,h));im.putdata([((v>>16)&255,(v>>8)&255,v&255) for v in pixels]);im.save(self.case/(name+".png"))
    if not args.private:
        env=dict(os.environ)
        for name in ("DISPLAY","WAYLAND_DISPLAY","WAYLAND_SOCKET","DBUS_SESSION_BUS_ADDRESS","DBUS_SESSION_BUS_PID"):env.pop(name,None)
        env["RUNE_STANDARD_GUI_PRIVATE"]="yes";env["GDK_DPI_SCALE"]="1"
        return subprocess.run(["dbus-run-session","--","xvfb-run","-a","-s",f"-screen 0 1800x1050x24 -dpi {args.dpi}",
                     sys.executable,"-B",str(Path(__file__).resolve()),"--private","--exe",str(args.exe),"--lib",str(args.lib),"--out",str(args.out),"--dpi",str(args.dpi)],env=env).returncode
    if os.environ.get("RUNE_STANDARD_GUI_PRIVATE")!="yes" or not re.fullmatch(r":\d+(?:\.0)?",os.environ.get("DISPLAY","")):
        raise RuntimeError("Only private Xvfb supported")
    subprocess.run(["xrdb","-merge","-"],input=f"Xft.dpi: {args.dpi}\n",check=True,text=True)
    args.out.mkdir(parents=True,exist_ok=False);state=args.out/"state.json"
    with tempfile.TemporaryDirectory(prefix="rune-standard-gtk-") as scratch,Window(
        args.exe,["--standard",str(state)],"Rune standard progress acceptance",args.lib,args.out,
        env={"XDG_CACHE_HOME":str(Path(scratch)/"cache"),"XDG_CONFIG_HOME":str(Path(scratch)/"config")}) as w:
        ui=StandardUi(w,args.out,state,args.dpi);proof=asyncio.run(scenario(ui))
        assert str(args.lib) in Path(f"/proc/{w.proc.pid}/maps").read_text()
        proof.update(dpi=ui.dpi,loaded_bridge_sha256=sha(args.lib),loaded_bridge_witness="exact ELF mapped in /proc/PID/maps")
        asyncio.run(ui.host("Quit"));assert w.proc.wait(10)==0
        write_report(args,proof,"private GTK2 XTest/XGetImage native composited window")
    return 0


def write_report(args,proof,evidence):
    result={"exe":{"name":args.exe.name,"sha256":sha(args.exe)},"library":{"name":args.lib.name,"sha256":sha(args.lib)},"evidence":evidence,"scenario":proof}
    (args.out/"report.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    print(json.dumps(result,indent=2))


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--exe",type=Path,required=True);p.add_argument("--lib",type=Path,required=True);p.add_argument("--out",type=Path,required=True)
    p.add_argument("--autopilot",type=Path);p.add_argument("--dpi",type=int,choices=(96,144),default=144)
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    args=p.parse_args();args.exe=args.exe.resolve(strict=True);args.lib=args.lib.resolve(strict=True);args.out=args.out.resolve()
    if sys.platform=="win32":
        if args.autopilot is None:p.error("--autopilot required on Windows")
        args.autopilot=args.autopilot.resolve(strict=True);asyncio.run(run_win(args))
    else:raise SystemExit(run_linux(args))