"""Separate accuracy-only Win64 diagnostics. No global pointer, physical display changes, instrumentation of timed passes, or pixel-capture calls."""
import argparse, csv, ctypes as C, ctypes.wintypes as W, hashlib, json, os, sys, time
from pathlib import Path


def sha256_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    if not __debug__:
        raise RuntimeError("Safety checks are required; do not run the diagnostic with python -O.")
    parser=argparse.ArgumentParser()
    for arg in ("project","exe","dll","out"):
        parser.add_argument("--"+arg,type=Path,required=True)
    parser.add_argument("--renderer",choices=("cpu","gpu","auto"),required=True)
    parser.add_argument("--tools",type=Path,required=True,help="directory containing damage_geometry.py")
    a=parser.parse_args()
    exe=a.exe.resolve(strict=True); dll=a.dll.resolve(strict=True)
    a.out.mkdir(parents=True,exist_ok=False)
    sys.path.insert(0,str(a.project.resolve()/"tests"/"acceptance"))
    sys.path.insert(0,str(a.tools.resolve()))
    from isolated_win32 import TestDesktop
    from native_gui_probe import WindowSystem, pack_pt
    from damage_geometry import analyze, bounds_px, union
    tr=a.out.resolve()/"operations.csv";os.environ["RUNE_COMPARE_CAPTURE_DAMAGE"]="1"
    with TestDesktop() as desktop:
        w=WindowSystem(desktop);w.set_dpi(C.c_void_p(-4))
        proc=desktop.spawn(exe,["--bridge","--"+a.renderer,"--trace",str(tr),"--profile","tiles","--bridge-dll",str(dll)],exe.parent)
        try:
            until=time.monotonic()+15
            while time.monotonic()<until:
                if proc.poll() is not None: raise RuntimeError(f"exited before window: {proc.poll()}")
                hw=next((x for x,title in w.windows(proc.pid) if title=="Rune Compare - Bridge"),None)
                if hw:break
                time.sleep(.04)
            else: raise RuntimeError("no bridge window")
            scale=w.get_dpi(hw)/96
            client=W.RECT();assert w.get_client(hw,C.byref(client))
            assert (client.right,client.bottom)==(round(960*scale),round(600*scale))
            # The Auto thread may need time to select the adapter; require a proven
            # named HardwareGpu and stable backend before all measured operations below.
            time.sleep(3 if a.renderer=="auto" else 1.0)
            pt=pack_pt(round(62*scale),round(32*scale))
            w.post(hw,0x200,0,pt);time.sleep(.6) # warm hover
            for _ in range(4):
                w.post(hw,0x201,1,pt);time.sleep(.015);w.post(hw,0x202,0,pt)
                time.sleep(.4) # frames from disjoint interactions cannot overlap
            w.post(hw,0x10,0,0); assert proc.wait(12)==0
        finally:
            if proc.poll() is None:proc.kill();proc.wait(3)
            proc.close()
    with tr.open(encoding="utf-8-sig",newline="") as f: actions=list(csv.reader(f))
    with Path(str(tr)+".render.csv").open(encoding="utf-8-sig",newline="") as f: side=list(csv.reader(f))
    ops=[z for z in actions if z[0]=="op"]
    assert not any(z[0] in ("error","invalid","overflow") for z in actions+side)
    assert [(int(z[1]),int(z[3]),int(z[6])) for z in ops]==[(1,1,2),(2,4,2),(3,40,2),(4,400,3)]
    timings=analyze(side,[30,80,880,480])
    with (a.out/"per-frame.csv").open("x",encoding="utf-8",newline="") as f:
        writer=csv.DictWriter(f,list(timings[0]));writer.writeheader();writer.writerows(timings)
    backends=[(int(z[1]),z[2]) for z in side if z[0]=="backend"]
    rects={}
    for z in side:
        if z[0]=="damage_rect":rects.setdefault((int(z[1]),int(z[2])),[]).append(tuple(map(float,z[3:])))
    totals=[]
    for op in ops:
        seq=int(op[1]); first=next(z for z in timings if z["seq"]==seq)
        t0,t1=int(op[4]),first["encoded_qpc"]; assert t1>=t0
        backend=next((b for t,b in reversed(backends) if t<=t0),"Unknown")
        assert (backend=="SoftwareCpu" if a.renderer=="cpu" else backend.startswith("HardwareGpu Dx12 ") and len(backend.split())>=3),(seq,backend)
        group=[z for z in timings if t0<=z["encoded_qpc"]<=t1]
        assert group[-1]==first
        roi=bounds_px(30,80,880,480,first["dpi"]/96)
        client=(0,0,first["width_px"],first["height_px"])
        raw=[]
        for z in group:
            assert (z["width_px"],z["height_px"],z["dpi"])==(client[2],client[3],first["dpi"])
            if z["plan"]=="whole":raw.append(client)
            elif z["plan"]=="rects":raw.extend(bounds_px(*r,z["dpi"]/96) for r in rects.get((z["seq"],z["host_frame"]),[]))
            else:break
        else:
            den=(roi[2]-roi[0])*(roi[3]-roi[1]);covered=union(raw,roi)
            totals.append(dict(seq=seq,cells=int(op[3]),target_roi_pct=100*int(op[3])/400,backend=backend,
                first_frame_roi_pct=first["roi_redrawn_pct"],first_frame_client_pct=first["client_redrawn_pct"],first_frame_plan=first["plan"],
                host_frames_to_first_committed_marker=len(group),cumulative_unique_roi_pct=100*covered/den,
                cumulative_unique_client_pct=100*union(raw,client)/(client[2]*client[3]),
                roi_repainted_pixel_sum=sum(z["roi_redrawn_px"] for z in group),roi_px=den))
            continue
        raise RuntimeError(f"drawn frame has no measured damage before marker {seq}")
    report=dict(counting="Union of clipped renderer-reported logical dirty rectangles converted to integer physical pixels or explicit whole redraw; no scanout or timing claim.",
                dpi=timings[0]["dpi"], backend_transitions=backends,control_roi_dip=[30,80,880,480],
                exe_sha256=sha256_file(exe),
                dll_sha256=sha256_file(dll),measurements=totals)
    (a.out/"damage-report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report))

if __name__=="__main__":main()
