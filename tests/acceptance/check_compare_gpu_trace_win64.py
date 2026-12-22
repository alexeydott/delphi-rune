"""Verify explicit GPU measurement trace through actual Step input.
Private desktop pixels may not reflect a hardware compositor; this is a trace
and actual backend check, never a pixel or physical presentation oracle.
"""
import argparse,json,os,sys,time,csv
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"benchmarks"/"rune-compare"))
from win_driver import Target,TestDesktop,F,qpc,get_modules

def main():
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument("--bin",type=Path,required=True);a.add_argument("--out",type=Path,required=True)
    opt=a.parse_args();base=opt.bin.resolve(strict=True);out=opt.out.resolve();out.mkdir(parents=True,exist_ok=False)
    for k in ("RUNE_CPU_FIRST","RUNE_COMPARE_TRACE","RUNE_COMPARE_INTERACTIVE","RUNE_BRIDGE_LIB_PATH","WGPU_ADAPTER_NAME"):
        os.environ.pop(k,None)
    res=[]
    for mode,name,title in (("fmx","RuneCompareFmx.exe","Rune Compare - FMX"),("bridge","RuneCompareBridge.exe","Rune Compare - Bridge"),("rune","RuneCompareNative.exe","Rune Compare - Rune")):
        cwd=out/mode;cwd.mkdir();trace=cwd/"app.csv"
        with TestDesktop() as desktop:
            child=desktop.spawn(base/name,["--gpu","--profile","labels","--trace",str(trace)],cwd)
            target=None
            try:
                target=Target(desktop,child,title);time.sleep(1.0)
                for i in range(1,5):
                    target.click(i,("single","dirty1","dirty10","dirty100")[i-1],qpc()+round(.1*F),80)
                    time.sleep(.65)
                target.post(0x10,0,0)
                assert child.wait(timeout=12)==0
            finally:
                if child.poll() is None:child.kill()
                child.close()
                if target:target.win.set_dpi(target.dpi_context)
        with trace.open(encoding="utf-8-sig",newline="") as f: rows=list(csv.reader(f))
        operations=[r for r in rows if r and r[0]=="op"]
        if mode=="bridge":
            with (cwd/"app.csv.render.csv").open(encoding="utf-8-sig",newline="") as f: renderer=list(csv.reader(f))
        else:renderer=rows
        backends=[r for r in renderer if r and r[0]=="backend"]
        policy=[r for r in renderer if len(r)>2 and r[0]=="meta" and r[1] in ("policy","requested","requested_backend")]
        # Input may be lost on the private desktop, but at least one actual
        # operation must reach the measurement log, and backend must be hardware.
        assert operations and backends and any("hardware" in str(r).lower() for r in backends), (mode,operations,backends)
        if mode!="fmx":assert any("gpu" in r for r in policy), (mode,policy)
        res.append(dict(mode=mode,operations=len(operations),backends=backends,policy=policy))
        print("PASS",mode,"GPU recorded",len(operations),"Step operations",flush=True)
    (out/"report.json").write_text(json.dumps(res,indent=2),encoding="utf-8")
if __name__=="__main__":main()
