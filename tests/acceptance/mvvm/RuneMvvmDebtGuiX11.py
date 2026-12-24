"""Isolated GTK2 XTest/XGetImage acceptance, without touching a user's X11 session."""
import argparse
import asyncio
import ctypes as C
import hashlib
import json
import os
from pathlib import Path
from PIL import Image
import re
import subprocess
import sys
import tempfile
import time
from RuneMvvmDebtGuiScenarios import run

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from LinuxRibbonX11 import Window,bind


class Ui:
    def __init__(self,w,case,state_path,expected_dpi):
        self.w,self.case,self.state_path=w,case,state_path
        self.width,self.height=480,300
        got=w.wait(lambda:json.loads(state_path.read_text("utf-8")) if state_path.exists() else None,"real host DPI receipt")
        self.dpi=got["dpi"]
        if self.dpi!=expected_dpi or got.get("source_dpi",self.dpi)!=expected_dpi:
            raise AssertionError(("LCL did not obtain requested real DPI",expected_dpi,got))
        self.scale=self.dpi/96
        assert (got["surface_width"],got["surface_height"])==(round(480*self.scale),round(300*self.scale)),got
        assert self.geometry()>=got["surface_width"]

    def px(self,value):
        return round(value*self.scale)

    async def state(self):
        return json.loads(self.state_path.read_text("utf-8")) if self.state_path.exists() else {}

    async def click(self,x,y):
        self.w.move(self.px(x),self.px(y));await asyncio.sleep(.08)
        self.w.button(True);await asyncio.sleep(.06)
        self.w.button(False);await asyncio.sleep(.12)

    async def host(self,name):
        i=["Schedule","Remove","Veto","Unknown","FocusSurface","Quit","ResizeSurface","ReplaceChild"].index(name)
        await self.click(55+(i%4)*118,self.height+21+(i//4)*40)
        if name=="ResizeSurface":
            self.width,self.height=600,330
            self.w.wait(lambda:self.geometry()>=self.px(self.width),"host resize")

    def geometry(self):
        info=subprocess.run(["xwininfo","-id",str(self.w.xid)],check=True,capture_output=True,text=True).stdout
        return int(re.search(r"Width:\s+(\d+)",info)[1])

    async def key(self,name,shift=False):
        w=self.w
        if not shift:
            w.key(name)
        else:
            code=w.code(w.d,w.symbol(b"Shift_L"));assert code and w.key_os(w.d,code,1,0)
            try: w.key(name)
            finally: assert w.key_os(w.d,code,0,0);w.sync(w.d,0)
        await asyncio.sleep(.07)

    async def char(self,s):
        if s=="!":
            await self.key("1",shift=True)
        elif s.isupper():
            await self.key(s.lower(),shift=True)
        else: await self.key(s)

    async def move_off(self):
        self.w.move(self.px(469),self.px(291));await asyncio.sleep(.1)

    async def surface_focused(self):
        # Check focus remains within this one test host; retained text selection and
        # the next actual Rune character are the stronger field-level oracle.
        w=self.w;V,I,L=C.c_void_p,C.c_int,C.c_ulong
        focus=L();mode=I()
        bind(w.x,"XGetInputFocus",I,V,C.POINTER(L),C.POINTER(I))(w.d,C.byref(focus),C.byref(mode))
        node=focus.value
        q=bind(w.x,"XQueryTree",I,V,L,C.POINTER(L),C.POINTER(L),C.POINTER(C.POINTER(L)),C.POINTER(C.c_uint))
        free=bind(w.x,"XFree",I,V)
        for _ in range(30):
            if node==w.xid: return True
            if node in (0,1,w.root): return False
            root,parent,children,n=L(),L(),C.POINTER(L)(),C.c_uint()
            if not q(w.d,node,C.byref(root),C.byref(parent),C.byref(children),C.byref(n)): return False
            if children: free(children)
            node=parent.value
        return False

    async def frame(self):
        w,h=self.px(self.width),self.px(self.height)
        assert self.geometry()>=w
        # Full client crop is actual GTK2 composite content, including Rune child.
        pixels=self.w.pixels(0,0,w,h,1)
        assert len(pixels)==w*h and len(set(pixels))>2
        case=self.case;px=self.px
        class Frame:
            def pixel(self,x,y): return pixels[px(y)*w+px(x)]
            def save(self,name):
                image=Image.new("RGB",(w,h))
                image.putdata([((v>>16)&255,(v>>8)&255,v&255) for v in pixels]);image.save(case/(name+".png"))
        return Frame()


def artifact(p):
    h=hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda:f.read(1048576),b""): h.update(b)
    return dict(name=p.name,sha256=h.hexdigest())


def main(args):
    if not args.private:
        env=dict(os.environ)
        for name in ("DISPLAY","WAYLAND_DISPLAY","WAYLAND_SOCKET","DBUS_SESSION_BUS_ADDRESS","DBUS_SESSION_BUS_PID"):
            env.pop(name,None)
        env["RUNE_MVVM_DEBT_PRIVATE"]="yes";env["GDK_DPI_SCALE"]="1"
        return subprocess.run(["dbus-run-session","--","xvfb-run","-a","-s",f"-screen 0 1800x1050x24 -dpi {args.dpi}",
                               sys.executable,"-B",str(Path(__file__).resolve()),"--private",
                               str(args.exe.resolve(strict=True)),str(args.lib.resolve(strict=True)),str(args.out.resolve()),"--dpi",str(args.dpi),
                               *[v for mode in args.mode or () for v in ("--mode",mode)]],env=env).returncode
    if os.environ.get("RUNE_MVVM_DEBT_PRIVATE")!="yes": raise RuntimeError("Only the private Xvfb is supported")
    if not re.fullmatch(r":\d+(?:\.0)?",os.environ.get("DISPLAY","")): raise RuntimeError("Missing private display")
    subprocess.run(["xrdb","-merge","-"],input=f"Xft.dpi: {args.dpi}\n",check=True,text=True)
    args.out.mkdir(parents=True,exist_ok=False)
    receipt=dict(exe=artifact(args.exe),library=artifact(args.lib),evidence="private GTK2 X11/XTest+XGetImage")
    for mode in args.mode or ("custom","combo","dock","dockhidden"):
        case=args.out/mode;case.mkdir();state=case/"state.json"
        with tempfile.TemporaryDirectory(prefix="rune-debt-gtk-") as scratch,Window(
                args.exe,["--"+mode,str(state)],"Rune MVVM debt acceptance",args.lib,case,
                env={"XDG_CACHE_HOME":str(Path(scratch)/"cache"),"XDG_CONFIG_HOME":str(Path(scratch)/"config")}) as w:
            ui=Ui(w,case,state,args.dpi)
            receipt[mode]=asyncio.run(run(mode,ui))
            receipt[mode].update(pid=w.proc.pid,xid=w.xid,dpi=ui.dpi)
            # Quit by the app's real native button, not by signalling another process.
            asyncio.run(ui.host("Quit"))
            assert w.proc.wait(10)==0
            (args.out/"report.json").write_text(json.dumps(receipt,indent=2),encoding="utf-8")
    print(json.dumps(receipt,indent=2));return 0


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("exe",type=Path);p.add_argument("lib",type=Path);p.add_argument("out",type=Path)
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    p.add_argument("--dpi",type=int,choices=[96,144],default=96)
    p.add_argument("--mode",choices=["custom","combo","dock","dockhidden"],action="append")
    raise SystemExit(main(p.parse_args()))
