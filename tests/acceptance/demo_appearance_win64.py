"""Visible System/Light/Dark acceptance for the real demos; never changes the OS or uses the user's mouse.

python -B tests/acceptance/demo_appearance_win64.py --bin build/win64 --out <new-directory>
Default: Atlas, both ribbon examples and all available Signs modes (pass --apps to limit).
The native-window test uses a private Win32 desktop and PrintWindow on owned HWNDs, not scanout.
"""
import argparse
import ctypes as C
import hashlib
import json
import os
from pathlib import Path
import time
import winreg

from PIL import Image
from isolated_win32 import TestDesktop
import native_gui_probe as ng

APPS = {
    "RuneGuiDemo": ("Rune FMX - Field Atlas", ["--cpu"], False),
    "RuneRibbonDemo": ("Ribbon UI - Delphi / Rune", [], False),
    "RuneRibbonGallery": ("Ribbon Gallery - Delphi / Rune", [], False),
    "RuneSignsBridge": ("Road Signs - Rune Bridge", ["--cpu"], True),
    "RuneSignsNative": ("Road Signs - Native Rune", ["--cpu"], True),
    "RuneSignsFmx": ("Road Signs - FMX", ["--cpu"], True),
}
COLORS = {
    "Light": [(247,248,251),(240,243,248),(231,237,245),(255,255,255)],
    "Dark": [(21,26,34),(32,41,54),(25,35,49),(38,53,74)],
}

def digest(p):
    with p.open("rb") as f: return hashlib.file_digest(f, "sha256").hexdigest()

def os_mode():
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize") as key:
            value, typ=winreg.QueryValueEx(key,"AppsUseLightTheme")
        if typ == winreg.REG_DWORD: return "Light" if value else "Dark"
    except FileNotFoundError:
        pass
    return None

class FormDemo(ng.Demo):
    def start(self):
        def found():
            assert self.process.poll() is None, "owned FMX process exited"
            for hwnd,title in self.win.windows(self.process.pid):
                name=C.create_unicode_buffer(256)
                self.win.get_class(hwnd,name,len(name))
                if self.title_matches(title) and name.value=="FMTRuSignsFmxForm":
                    return hwnd
            return None
        self.hwnd=ng.await_observed("the named owned FMX form",found,12)

def counts(d):
    f=d.frame()
    im=Image.frombytes("RGB",(f.width,f.height),f.rgb)
    colors={rgb:n for n,rgb in im.getcolors(im.width*im.height)}
    # Whites also occur in glyph artwork; always require a separate non-white chrome role.
    proof={s:{"shell_pixels":sum(colors.get(c,0) for c in p[:3]), "roles":[colors.get(c,0) for c in p]} for s,p in COLORS.items()}
    for mode,c in proof.items():
        total=im.width*im.height
        if c["shell_pixels"]>.055*total and c["shell_pixels"]>4*proof["Dark" if mode=="Light" else "Light"]["shell_pixels"]:
            return mode,proof,im
    return None,proof,im

def require_state(d,expected):
    last=None
    for _ in range(32):
        m,counts_,im=counts(d);last=(m,counts_,im)
        if m==expected: return last
        time.sleep(.095)
    last[2].save(d.evidence/("unexpected-"+expected+".png"))
    raise AssertionError(f"Expected {expected}; observed {last[:2]}")

def pos(name,d,mode):
    w,h=d.logical_size()
    ix=["System","Light","Dark"].index(mode)
    if name=="RuneRibbonDemo": return ([57,130,202][ix],297)
    return (w-[194,120,51][ix],20 if name=="RuneRibbonGallery" else 25)

def one(desktop,bin_dir,out,name,system):
    win=ng.WindowSystem(desktop);ctx=win.set_dpi(C.c_void_p(-4))
    try:
        title,args,stats=APPS[name]; exe=bin_dir/(name+".exe")
        if name=="RuneGuiDemo":
            # Atlas has a Ribbon utility strip (or compact menu), never a theme footer.
            import gui_atlas_ribbon_win64 as ribbon
            import theme_native_win64 as ui
            g=ribbon.Atlas(win,exe,bin_dir/"rune_bridge.dll",ui.build_client(out),out/name)
            try:
                g.d.resize(940,640)
                initial=system or counts(g.d)[0]
                if initial not in COLORS:
                    raise AssertionError("Cannot identify initial Atlas palette")
                hwnd=g.d.hwnd
                modes=(["Dark","Light"] if initial=="Light" else ["Light","Dark"])+["System"]
                checks=[ribbon.change_theme(g,mode,initial,screenshot=mode) for mode in modes]
                if g.d.hwnd!=hwnd or g.d.win.owner(hwnd)!=g.d.process.pid:
                    raise AssertionError("Theme switch changed the Atlas HWND")
                result={"sha256":digest(exe),"hwnd":int(hwnd),"system":initial,"checks":checks}
                g.safe_close()
                return result
            finally:
                g.close()
        Cls=FormDemo if name=="RuneSignsFmx" else ng.Demo
        with Cls(win,exe,title,out/name,args,metric_suffix=stats) as d:
            try: d.start()
            except Exception:
                for hwnd,text in win.windows(d.process.pid):
                    k=C.create_unicode_buffer(256);win.get_class(hwnd,k,256);print("Owned",name,k.value,text)
                raise
            time.sleep(.35)
            initial=system or counts(d)[0]
            assert initial in COLORS, "Cannot identify active initial palette"
            require_state(d,initial);hwnd=d.hwnd
            result={"sha256":digest(exe),"hwnd":int(hwnd),"system":initial,"checks":[]}
            # Go to the opposite of the startup theme first, never miscount a disabled no-op.
            modes=(["Dark","Light"] if initial=="Light" else ["Light","Dark"])+["System"]
            for mode in modes:
                if mode=="System":
                    alt="Light" if initial=="Dark" else "Dark"
                    d.click(*pos(name,d,alt));require_state(d,alt)
                d.click(*pos(name,d,mode));m,proof,image=require_state(d,initial if mode=="System" else mode)
                assert hwnd==d.hwnd and d.win.owner(hwnd)==d.process.pid
                image.save(d.evidence/(mode+".png"))
                if name.startswith("RuneSigns"):
                    f=d.scale()
                    crop=image.crop(tuple(round(a*f) for a in (77,135,140,237)))
                    red=sum(n for n,px in crop.getcolors(crop.width*crop.height) if px[0]>165 and px[0]>px[1]*1.8 and px[0]>px[2]*1.8)
                    white=sum(n for n,px in crop.getcolors(crop.width*crop.height) if px==(255,255,255))
                    assert red>=20 and white>=100, f"Real coloured glyph and fixed white backing disappeared: {red}, {white}"
                result["checks"].append({"policy":mode,"observed":m,**proof[m]})
            return result
    finally:
        if ctx: win.set_dpi(ctx)

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--bin",type=Path,required=True)
    parser.add_argument("--out",type=Path,required=True);parser.add_argument("--apps",nargs="+",choices=APPS)
    args=parser.parse_args();bin_dir=args.bin.resolve(strict=True);out=args.out.resolve();out.mkdir(parents=True,exist_ok=False)
    mode=os_mode();dll=bin_dir/"rune_bridge.dll";summary={"dll_sha256":digest(dll),"os_preference":mode,"demos":{}}
    with TestDesktop() as desktop:
        for name in args.apps or list(APPS):
            if not (bin_dir/(name+".exe")).exists(): raise FileNotFoundError(name+".exe")
            summary["demos"][name]=one(desktop,bin_dir,out,name,mode)
            (out/"report.json").write_text(json.dumps(summary,indent=2),encoding="utf-8")
            print("PASS",name,mode,flush=True)
if __name__=="__main__": main()
