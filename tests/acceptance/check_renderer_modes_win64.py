"""Verify startup policies of the installed Win64 demos on isolated windows.
The observed renderer is recorded, never interpreted as a performance ranking.
"""
import argparse, ctypes as C, csv, hashlib, json, os, re, sys, time
from pathlib import Path
from isolated_win32 import TestDesktop
import native_gui_probe as ng
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"benchmarks"/"rune-compare"))
from win_driver import get_modules

CASES=[
    ("compare-fmx","RuneCompareFmx.exe","Rune Compare - FMX",["--load"],False,"compare"),
    ("compare-bridge","RuneCompareBridge.exe","Rune Compare - Bridge",["--load"],True,"compare"),
    ("compare-native","RuneCompareNative.exe","Rune Compare - Rune",["--load"],False,"compare"),
    ("stress-fmx","RuneRenderStress.exe","Rune Render Stress - FMX",["--fmx","--load"],False,"stress"),
    ("stress-bridge","RuneRenderStress.exe","Rune Render Stress - Rune",["--rune","--load"],True,"stress"),
    ("stress-native","RuneRenderStressRust.exe","Rune Render Stress",["--load"],False,"stress"),
    ("atlas","RuneGuiDemo.exe","Rune FMX - Field Atlas",[],True,"trace"),
    ("font-rune","RuneSignsBridge.exe","Road Signs - Rune Bridge",[],True,"viewer"),
    ("font-native","RuneSignsNative.exe","Road Signs - Native Rune",[],False,"viewer"),
    ("font-fmx","RuneSignsFmx.exe","Road Signs - FMX",[],False,"window"),
    ("animation-fmx","RuneAnimationFmx.exe","Rune Animation - FMX",["--load"],False,"animation"),
    ("animation-bridge","RuneAnimationBridge.exe","Rune Animation - Bridge",["--load"],True,"animation"),
    ("animation-native","RuneAnimationNative.exe","Rune Animation - Rune",["--load"],False,"animation"),
]
VARS=("RUNE_BRIDGE_LIB_PATH","RUNE_COMPARE_TRACE","RUNE_COMPARE_RENDERER","RUNE_COMPARE_INTERACTIVE","RUNE_CPU_FIRST","RUNE_FMX_STRESS_TRACE","WGPU_ADAPTER_NAME")

def observed(title):
    if re.search(r"Software GPU|WARP|SoftwareGpu",title,re.I):return "software-gpu"
    if re.search(r"GPU (D2D|DX12|Vulkan|Metal)|Hardware GPU|HardwareGpu",title,re.I):return "hardware-gpu"
    if re.search(r"CPU|SoftwareCpu",title,re.I):return "cpu"
    return "unknown"

def test(base, out, case, request):
    name,file,title,args,uses_bridge,kind=case
    cwd=out/f"{name}-{request}";cwd.mkdir()
    trace=cwd/"actual-renderer.csv"
    for var in VARS:os.environ.pop(var,None)
    if kind=="trace":os.environ["RUNE_FMX_STRESS_TRACE"]=str(trace)
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop);ctx=win.set_dpi(C.c_void_p(-4))
        proc=desktop.spawn(base/file,args if request=="default" else [*args,"--"+request],cwd)
        try:
            def window():
                if proc.poll() is not None:raise RuntimeError(f"early exit {case[0]} {request}: {proc.poll()}")
                for h,caption in win.windows(proc.pid):
                    if caption.startswith(title):
                        cls=C.create_unicode_buffer(256);win.get_class(h,cls,len(cls))
                        if cls.value!="#32770":return h
                return None
            hwnd=ng.await_observed(f"{name} {request} window",window,12)
            evidence=[]
            def current():
                caption=win.title(hwnd)
                if kind=="trace":
                    try:
                        lines=trace.read_text(encoding="utf-8").splitlines()
                        evidence.extend(l for l in lines if l.startswith("tier,") and l not in evidence)
                    except (FileNotFoundError,PermissionError): pass
                    return observed(evidence[-1]) if evidence else "unknown",caption
                if kind=="window":return "window",caption
                evidence.append(caption) if caption not in evidence else None
                return observed(caption),caption
            end=time.monotonic()+ (10 if request in ("gpu","auto","default") else 6)
            while True:
                backend,caption=current()
                loaded=kind in ("trace","window","viewer") or bool(re.search(r"(?:[1-9]\d* FPS|FPS \((?:painted|drawn)\): [1-9]\d*)",caption))
                if kind=="compare": loaded=loaded and bool(re.search(r"p95 gap [0-9.]+ ms",caption))
                accepted=backend=="window" or (request=="cpu" and backend=="cpu") or (request=="gpu" and backend in ("hardware-gpu","software-gpu")) or (request in ("auto","default") and backend=="hardware-gpu") or (request=="default" and kind=="viewer" and backend=="cpu")
                if loaded and accepted:break
                if time.monotonic()>end:
                    if request in ("auto","default") and loaded and backend in ("cpu","software-gpu"):break
                    raise RuntimeError(f"{name}/{request}: no matching actual backend and workload: {caption}, {backend}")
                time.sleep(.15)
            mods=[p for p in get_modules(proc) if p.name.lower() in ("rune_bridge.dll","rune_compare_bridge.dll","rune_stress_bridge.dll")]
            if uses_bridge:
                assert len(mods)==1 and mods[0].samefile(base/"rune_bridge.dll"),mods
            else:assert not mods,mods
            assert win.owner(hwnd)==proc.pid
            assert win.post(hwnd,0x10,0,0)
            assert proc.wait(timeout=12)==0
            result=dict(case=name,requested=request,observed=backend,title=caption,module=[str(p) for p in mods],evidence=evidence[-5:])
            print("PASS",name,request,backend,flush=True)
            return result
        finally:
            if proc.poll() is None:proc.kill()
            proc.close()
            if ctx:win.set_dpi(ctx)

def main():
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument("--bin",type=Path,required=True)
    a.add_argument("--out",type=Path,required=True)
    a.add_argument("--modes",nargs="+",choices=("cpu","gpu","auto","default"),default=["cpu","gpu","auto"])
    a.add_argument("--cases",nargs="+",choices=[c[0] for c in CASES],default=[c[0] for c in CASES])
    opt=a.parse_args();base=opt.bin.resolve(strict=True);out=opt.out.resolve();out.mkdir(parents=True,exist_ok=False)
    saved={v:os.environ.get(v) for v in VARS};results=[];failures=[]
    try:
        for case in CASES:
            if case[0] not in opt.cases:continue
            for mode in opt.modes:
                try:results.append(test(base,out,case,mode))
                except Exception as e:
                    failures.append(dict(case=case[0],mode=mode,error=str(e)))
                    print("FAIL",case[0],mode,str(e),flush=True)
    finally:
        for k,v in saved.items():
            if v is None:os.environ.pop(k,None)
            else:os.environ[k]=v
        report={"results":results,"failures":failures,"dll_sha256":hashlib.sha256((base/"rune_bridge.dll").read_bytes()).hexdigest()}
        (out/"report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    return int(bool(failures))
if __name__=="__main__":raise SystemExit(main())
