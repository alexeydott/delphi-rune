"""Private-display acceptance fixture: real intermediate LCL panel and current native toplevel."""
import argparse
from contextlib import ExitStack
import ctypes as C
import json
import os
from pathlib import Path
import re
import subprocess as S
import sys
import tempfile
import time
import verify_hybrid_lcl_x11 as h
def named(title):
    q=S.run(["xwininfo","-name",title],capture_output=True,timeout=2,text=True)
    m=re.search(r"Window id: (0x[0-9a-f]+)",q.stdout)
    return int(m[1],16) if m and "IsViewable" in q.stdout else None
def map_state(xid):
    q=S.run(["xwininfo","-id",str(xid)],capture_output=True,timeout=2,text=True)
    m=re.search(r"Map State: (\w+)",q.stdout)
    return m[1] if m else "destroyed"
def rune_child(parent):
    q=S.run(["xwininfo","-tree","-id",str(parent)],capture_output=True,timeout=2,text=True)
    opts=[]
    for line in q.stdout.splitlines():
        m=re.match(r"^(\s*)(0x[0-9a-f]+)\s+.*?\b640x240[+-]\d+[+-]\d+",line)
        if m:opts.append((len(m[1]),int(m[2],16)))
    if not opts:return None
    d=max(z[0] for z in opts); deepest=[x for n,x in opts if n==d]
    assert len(deepest)==1,opts
    return deepest[0]
def verify(exe,lib,evidence):
    receipt={}
    assert os.environ.get("RUNE_HYBRID_PRIVATE")=="1" and re.fullmatch(r":\d+(?:\.0)?",os.environ["DISPLAY"])
    with tempfile.TemporaryDirectory(prefix="rune-lcl-parent-") as td, ExitStack() as stack:
      w=h.Window(exe,[],"Rune ancestor fixture A",lib,Path(td),{"RUNE_CPU_FIRST":"auto","LC_ALL":"C.UTF-8"})
      def keep_trace():
          if evidence:
              for file in (w.trace,w.log):
                  if file.is_file():(evidence/file.name).write_bytes(file.read_bytes())
      stack.callback(keep_trace)  # Preserve early launch errors as well as failures during interaction.
      with w:
        def trace():
            t=w.trace.read_text(encoding="utf-8",errors="replace")
            assert not re.search(r"^error ",t,re.M),t[-1300:]
            return t
        def frames():
            return [(s,int(i),int(g),int(d)) for s,i,g,d in re.findall(r"^frame ([AB]) id=(\d+) gen=(\d+) drawn=(\d+)$",trace(),re.M)]
        def input_at(xid,op,x,y):
            prev=w.xid;w.xid=xid
            try:getattr(w,op)(x,y)
            finally:w.xid=prev
        def click(xid,x,y):input_at(xid,"click",x,y)
        focus=h.bind(w.x,"XSetInputFocus",C.c_int,C.c_void_p,C.c_ulong,C.c_int,C.c_ulong)
        unmap=h.bind(w.x,"XUnmapWindow",C.c_int,C.c_void_p,C.c_ulong)
        remap=h.bind(w.x,"XMapWindow",C.c_int,C.c_void_p,C.c_ulong)
        def selected(xid):focus(w.d,xid,2,0);w.sync(w.d,0)
        def activity(xid):
            start=trace().count('activity start');before=frames()[-1][-1]; click(xid,605,282)
            w.wait(lambda:trace().count('activity start')==start+1,"native test workload started")
            return w.wait(lambda:frames()[-1][-1]-before if frames()[-1][-1]>=before+2 else 0,
                          "two genuinely drawn frames under the changing Pascal document",4)
        def done(): w.wait(lambda:trace().count('activity done')==trace().count('activity start'),"finite test workload ended",4)
        def freeze(child,marker=None):
            w.wait(lambda:map_state(child) in ("IsUnMapped","IsUnviewable"),"X11 confirms invisibility")
            started=time.monotonic(); reference=frames(); initial_updates=trace().count('title=Test model update '); samples=[]
            while True:
                val=map_state(child); new=frames()
                assert val in ("IsUnMapped","IsUnviewable") and new==reference,(val,reference[-2:],new[-5:])
                if marker is not None:
                    assert "\nframe " not in trace().rsplit(marker,1)[-1],trace()[-1000:]
                samples.append(round((time.monotonic()-started)*1000))
                if samples[-1]>=500:break
                time.sleep(.025)
            updates=trace().count('title=Test model update ')-initial_updates
            assert updates>=2,updates
            return {"state":val,"samples":len(samples),"observation_ms":samples[-1],"callbacks":0,"drawn":0,"real_pascal_model_updates_while_hidden":updates}
        try:
            a=w.xid;b=w.wait(lambda:named("Rune ancestor fixture B"),"second real native window")
            w.wait(lambda:frames() and frames()[-1][0]=="A","original active mounted Rune surface")
            child=w.wait(lambda:rune_child(a),"dedicated drawable under A");assert map_state(child)=="IsViewable"
            f_initial=frames()[-1];selected(a)
            receipt["source_drew_before_panel_hide"]=activity(a)
            click(a,82,282)
            marker="panel A visible=0 child_own_visible=1"
            w.wait(lambda:marker in trace(),"only the intermediate TPanel becomes invisible")
            receipt["intermediate_panel"]=freeze(child,marker)
            at=len(frames());click(a,82,282)
            w.wait(lambda:"panel A visible=1 child_own_visible=1" in trace() and map_state(child)=="IsViewable" and len(frames())>at,"panel shows again and renders")
            assert frames()[-1][1:3]==f_initial[1:3]
            done();click(a,245,282)
            w.wait(lambda:"move B " in trace() and frames()[-1][0]=="B" and frames()[-1][2]>f_initial[2],"live control reparents under second form")
            child_b=w.wait(lambda:rune_child(b),"new drawable under native form B"); f_new=frames()[-1]
            assert child_b!=child and map_state(child_b)=="IsViewable" and f_initial[1]==f_new[1]
            receipt["reparent"]={"original_top":hex(a),"new_top":hex(b),"original_child":hex(child),"new_child":hex(child_b),"same_session":f_new[1],"generations":[f_initial[2],f_new[2]]}
            def apply_native():
                click(b,447,282)
                def clipboard(expected):h.fresh_native_copy(w,expected,lambda:click(b,200,342),lambda:trace().splitlines()[-4:],lambda:None)
                clipboard("Native reset before actual Ribbon click")
                before=trace().count("status=Ribbon Apply -> native edit")
                click(b,44,79)
                w.wait(lambda:trace().count("status=Ribbon Apply -> native edit")==before+1,"one real Rune Apply callback")
                clipboard("From Rune: ApplyNative")
                assert trace().count("status=Ribbon Apply -> native edit")==before+1
            selected(b)
            apply_native()
            unmap(w.d,a);w.sync(w.d,0);assert map_state(a)=="IsUnMapped" and map_state(child_b)=="IsViewable"
            selected(b); base_drawn=frames()[-1][-1]; apply_native()
            receipt["drew_while_old_top_unmapped"]=w.wait(lambda:frames()[-1][-1]-base_drawn if frames()[-1][-1]>=base_drawn+2 else 0,"drawn during real input while old parent is unmapped")
            remap(w.d,a);w.sync(w.d,0);w.wait(lambda:map_state(a)=="IsViewable","old parent recovers");selected(b)
            receipt["drew_before_current_top_hide"]=activity(b)
            unmap(w.d,b);w.sync(w.d,0);assert map_state(b)=="IsUnMapped"
            receipt["current_top"]=freeze(child_b);at=len(frames());remap(w.d,b);w.sync(w.d,0)
            w.wait(lambda:map_state(child_b)=="IsViewable" and len(frames())>at,"same current ancestor resumes")
            assert frames()[-1][1:3]==f_new[1:3] and rune_child(b)==child_b
            done();selected(b);apply_native()
            receipt.update(actual_ribbon_to_native_during_old_hide=True,actual_ribbon_to_native_after_new_restore=True,default_loop="one LCL Application.Run")
            w.close();assert "closed" in trace()
            return receipt
        except BaseException:
            if w.trace.is_file():
                sys.stderr.write("TRACE-END "+w.trace.read_text(encoding="utf-8",errors="replace")[-1600:]+"\n")
            raise


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("exe",type=Path);p.add_argument("library",type=Path)
    p.add_argument("--evidence",type=Path)
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    args=p.parse_args()
    exe,lib=args.exe.resolve(strict=True),args.library.resolve(strict=True)
    evidence=args.evidence.resolve() if args.evidence else None
    if not args.private:
        env=dict(os.environ,RUNE_HYBRID_PRIVATE="1",PYTHONDONTWRITEBYTECODE="1")
        for name in ("DISPLAY","WAYLAND_DISPLAY","WAYLAND_SOCKET","DBUS_SESSION_BUS_ADDRESS","DBUS_SESSION_BUS_PID"):
            env.pop(name,None)
        cmd=["dbus-run-session","--","xvfb-run","-a","-s","-screen 0 1600x1100x24 -dpi 96",
             sys.executable,"-B",str(Path(__file__).resolve()),str(exe),str(lib),"--private"]
        if evidence:cmd+=["--evidence",str(evidence)]
        return S.run(cmd,env=env).returncode
    if evidence:evidence.mkdir(parents=True,exist_ok=True)
    result=json.dumps(verify(exe,lib,evidence),indent=2)
    print(result)
    if evidence:(evidence/"result.json").write_text(result+"\n",encoding="utf-8")
    return 0


if __name__=="__main__":raise SystemExit(main())
