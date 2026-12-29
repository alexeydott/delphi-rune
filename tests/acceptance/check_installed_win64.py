"""Launch every installed demo from an unrelated CWD; observe the actual DLL mapping."""
import argparse
import ctypes as C
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from isolated_win32 import TestDesktop
import native_gui_probe as ng

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"benchmarks"/"rune-compare"))
from win_driver import get_modules

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin",type=Path,required=True)
    parser.add_argument("--out",type=Path,required=True)
    opt=parser.parse_args()
    base=opt.bin.resolve(strict=True)
    out=opt.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    for var in ("RUNE_BRIDGE_LIB_PATH","RUNE_COMPARE_TRACE","RUNE_COMPARE_RENDERER","RUNE_FMX_STRESS_TRACE"):
        os.environ.pop(var,None)
    expected=base/"rune_bridge.dll"
    sha=hashlib.sha256(expected.read_bytes()).hexdigest()
    cases=[
        ("atlas","RuneGuiDemo.exe","Rune FMX - Field Atlas",[],True),
        ("theme","RuneThemeDemo.exe","Theme Lab - Delphi / Rune",[],True),
        ("control-gallery","RuneControlGallery.exe","Rune control gallery - Pascal / Rune",[],True),
        ("mvvm-draft","RuneMvvmExample.exe","Rune MVVM - Review a draft",[],True),
        ("standalone-controller","RuneControllerDemo.exe","Rune counter",[],True),
        ("projected-vcl","RuneProjectionVcl.exe","VCL DFM projected by Rune",[],True),
        ("hybrid-vcl","RuneHybridVcl.exe","delphi-rune | Hybrid VCL",[],True),
        ("hybrid-fmx","RuneHybridFmx.exe","Delphi / Rune | FMX hybrid document",[],True),
        ("grid","RuneGridDemo.exe","Rune Grid Demo - owner-backed inventory",[],True),
        ("ribbon","RuneRibbonDemo.exe","Ribbon UI - Delphi / Rune",[],True),
        ("ribbon-gallery","RuneRibbonGallery.exe","Ribbon Gallery - Delphi / Rune",[],True),
        ("font-rune","RuneSignsBridge.exe","Road Signs - Rune Bridge",[],True),
        ("font-fmx","RuneSignsFmx.exe","Road Signs - FMX",[],False),
        ("font-native","RuneSignsNative.exe","Road Signs - Native Rune",[],False),
        ("animation-fmx","RuneAnimationFmx.exe","Rune Animation - FMX",["--cpu"],False),
        ("animation-bridge","RuneAnimationBridge.exe","Rune Animation - Bridge",["--cpu"],True),
        ("animation-native","RuneAnimationNative.exe","Rune Animation - Rune",["--cpu"],False),
        ("stress-bridge","RuneRenderStress.exe","Rune Render Stress - Rune",["--rune","--cpu"],True),
        ("stress-fmx","RuneRenderStress.exe","Rune Render Stress - FMX",["--fmx"],False),
        ("stress-native","RuneRenderStressRust.exe","Rune Render Stress",["--cpu"],False),
        ("compare-bridge","RuneCompareBridge.exe","Rune Compare - Bridge",["--bridge","--cpu"],True),
        ("compare-fmx","RuneCompareFmx.exe","Rune Compare - FMX",["--fmx","--cpu"],False),
        ("compare-native","RuneCompareNative.exe","Rune Compare - Rune",["--cpu"],False),
        ("compare-manual-bridge","RuneCompareBridge.exe","Rune Compare - Bridge",[],True),
        ("compare-manual-fmx","RuneCompareFmx.exe","Rune Compare - FMX",[],False),
        ("compare-manual-native","RuneCompareNative.exe","Rune Compare - Rune",[],False),
    ]
    u=C.WinDLL("user32",use_last_error=True)
    u.GetWindowDpiAwarenessContext.argtypes=[C.c_void_p];u.GetWindowDpiAwarenessContext.restype=C.c_void_p
    u.AreDpiAwarenessContextsEqual.argtypes=[C.c_void_p,C.c_void_p];u.AreDpiAwarenessContextsEqual.restype=C.c_int
    u.GetDpiForWindow.argtypes=[C.c_void_p];u.GetDpiForWindow.restype=C.c_uint
    rows=[]
    for name,file,title,args,needs_bridge in cases:
        cwd=out/name;cwd.mkdir()
        if name.startswith("compare-") and not name.startswith("compare-manual-"): args=[*args,"--profile","labels","--trace",str(cwd/"trace.csv")]
        with TestDesktop() as desktop:
            win=ng.WindowSystem(desktop)
            ctx=win.set_dpi(C.c_void_p(-4))
            child=desktop.spawn(base/file,args,cwd)
            try:
                def get_window():
                    if child.poll() is not None:
                        raise RuntimeError(f"{name} exited prematurely: {child.poll()}")
                    matches=[]
                    for hwnd,caption in win.windows(child.pid):
                        if not caption.startswith(title): continue
                        cls=C.create_unicode_buffer(256);win.get_class(hwnd,cls,len(cls))
                        if cls.value=="#32770":continue
                        matches.append(hwnd)
                    if len(matches)==1:return matches[0]
                    return None
                hwnd=ng.await_observed(f"{name} own window",get_window,12)
                time.sleep(.25)
                mods=[p for p in get_modules(child) if p.name.lower() in ("rune_bridge.dll","rune_compare_bridge.dll","rune_stress_bridge.dll")]
                if needs_bridge:
                    if len(mods)!=1 or not mods[0].samefile(expected) or hashlib.sha256(mods[0].read_bytes()).hexdigest()!=sha:
                        raise RuntimeError(f"{name} wrong module: {mods}")
                elif mods:
                    raise RuntimeError(f"{name} unexpectedly loaded bridge: {mods}")
                awareness=u.GetWindowDpiAwarenessContext(hwnd)
                pmv2=bool(u.AreDpiAwarenessContextsEqual(awareness,C.c_void_p(-4)))
                dpi=u.GetDpiForWindow(hwnd)
                if not pmv2 or not dpi: raise RuntimeError(f"{name} unexpected window DPI context: {awareness}, dpi={dpi}")
                if win.owner(hwnd)!=child.pid or not win.post(hwnd,ng.WM_CLOSE,0,0):
                    raise RuntimeError(f"{name} invalid close target")
                if child.wait(timeout=12)!=0:raise RuntimeError(f"{name} nonzero close")
                rows.append(dict(case=name,dll=[str(p) for p in mods],per_monitor_v2=pmv2,dpi=dpi,ok=True))
                print("PASS",name, flush=True)
            finally:
                if child.poll() is None:child.kill()
                child.close()
                if ctx:win.set_dpi(ctx)
    cwd=out/"headless";cwd.mkdir()
    proc=subprocess.run([str(base/"RuneHeadlessDemo.exe")],cwd=cwd,capture_output=True,timeout=25)
    if proc.returncode or not (cwd/"headless_preview.png").read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):raise RuntimeError("headless preview failed")
    rows.append(dict(case="headless",ok=True))
    subprocess.run([sys.executable,"-B",str(Path(__file__).parent/"controller/verify_win64_stage.py"),
                    "--bin",str(base),"--out",str(out/"controller-selftests")],check=True,timeout=120)
    rows.append(dict(case="controller-headless-and-vcl-projection",ok=True))
    (out/"report.json").write_text(json.dumps(dict(dll_sha256=sha,checks=rows),indent=2),encoding="utf-8")
    print("PASS: every installed demo, no alternative bridge paths")
if __name__=="__main__":main()
