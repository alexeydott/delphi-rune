"""Drive the tagged Rune HWND through Autopilot. Public callbacks observed only after normal Delphi dispatch."""
from __future__ import annotations
import argparse,asyncio,hashlib,json,math,shutil,sys,tempfile,time,uuid
from pathlib import Path
from mcp import ClientSession,StdioServerParameters
from mcp.client.stdio import stdio_client
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parents[1]))
from feature_test_paths import PROJECT as ROOT, WORK as QA
sys.path.insert(0,str(ROOT/"tests/acceptance"))
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("--stage",required=True);parser.add_argument("--plan",type=Path,required=True)
parser.add_argument("--bundle",type=Path,required=True);parser.add_argument("--build",action="store_true")
def digest(p):
    with p.open("rb") as f: return hashlib.file_digest(f,"sha256").hexdigest()
def match_item(actual, expected):
    if isinstance(expected,dict):
        if not isinstance(actual,dict): return False
        return all(k in actual and match_item(actual[k],v) for k,v in expected.items())
    if isinstance(expected,list):
        return isinstance(actual,list) and len(actual)==len(expected) and all(match_item(a,e) for a,e in zip(actual,expected))
    if isinstance(expected,str) and expected.startswith("$contains:"):
        return isinstance(actual,str) and expected[10:] in actual
    return actual==expected
def unpack(e):
    e=dict(e)
    try:e["data"]=json.loads(e["payload"])
    except (ValueError,TypeError):e["data"]=e.get("payload")
    return e
def subst(v,paths):
    if isinstance(v,str):return paths.get(v,v)
    if isinstance(v,list):return [subst(x,paths) for x in v]
    if isinstance(v,dict):return {k:subst(x,paths) for k,x in v.items()}
    return v
async def run(options):
    stage=(QA/"stages"/options.stage).resolve(strict=True)
    if stage.parent!=QA/"stages": raise ValueError("Invalid fixture stage")
    sys.path.insert(0,str(stage/"tests/acceptance/autopilot"))
    from autopilot_support import APP,TARGET,PaintObserver,TestDesktop,WindowSystem,build,check,compiler_config,json_call
    from atlas import TITLE,until
    from atlas_image_modes import png_bytes
    conf=compiler_config(None);args=conf["args"];server=Path(args[args.index("--autopilot-exe")+1])
    if options.build: await build(conf,server.parents[2]/"Bridge")
    plan=json.loads(options.plan.read_text(encoding="utf-8-sig"))
    bundle=options.bundle.resolve(strict=True); out=QA/"evidence"/(plan["id"]+"-"+uuid.uuid4().hex)
    out.mkdir(parents=True,exist_ok=False)
    exe=out/APP;dll=out/"rune_bridge.dll"; samples=bundle/"atlas-samples"
    shutil.copyfile(TARGET/APP,exe);shutil.copyfile(bundle/dll.name,dll)
    fixtures=out/"shell-drop-fixtures";fixtures.mkdir()
    files=[fixtures/"drop first-\u0416\u03A9.png",fixtures/"drop second-\u4E8C.png"]
    for f in files:f.write_bytes(png_bytes())
    original_hashes=[digest(f) for f in files]
    plans=subst(plan["steps"],{"$file0":str(files[0]),"$file1":str(files[1])})
    report={"id":plan["id"],"result":"running","steps":[],"source":str(stage),"plan_sha256":digest(options.plan),
            "candidate_exe_sha256":digest(bundle/"RuneGuiDemo.exe"),"instrumented_exe_sha256":digest(exe),
            "dll_sha256":digest(dll),"files":[f.name for f in files],"limits":"PID-scoped inactive desktop, instrumented source presenter; physical input/IME and Explorer UI are not implied"}
    stamp=stage/"qa-source-manifest.json"
    if stamp.is_file():report["stage_source_digest"]=json.loads(stamp.read_text(encoding="utf-8"))["sha256"]
    print(out,flush=True)
    try:
        with TestDesktop() as desktop:
            child=desktop.spawn(exe,["--atlas",str(samples)],out)
            report.update(pid=child.pid,desktop=desktop.name)
            try:
                win=WindowSystem(desktop)
                pipe=Path(tempfile.gettempdir())/"Autopilot/active"/f"{child.pid}.pipe"
                def visible_target():
                    rc=child.poll()
                    if rc is not None:
                        problem=out/"atlas-fixture.error.txt"
                        note=problem.read_text(encoding="utf-8-sig",errors="replace")[:2000] if problem.is_file() else ""
                        raise AssertionError(f"Rune fixture exited before showing window (exit {rc}): {note}")
                    return any(t==TITLE for _,t in win.windows(child.pid))
                await until(visible_target,"No Rune HWND",22)
                await until(pipe.exists,"No Autopilot pipe",15)
                async with stdio_client(StdioServerParameters(command=str(server))) as (r,w), ClientSession(r,w) as c:
                    await c.initialize()
                    at=json_call(await c.call_tool("attach",{"pid":child.pid}))
                    check(any(x["pid"]==child.pid for x in at["targets"]),"Wrong PID")
                    async def op(command,**kw):
                        raw=json_call(await c.call_tool("call_method",{"pid":child.pid,"name":"RuneFixture","args":{"op":command}|kw,"timeoutms":3500}))
                        check(raw.get("ok") is True,f"autopilot rejected {command}: {raw}")
                        v=raw["result"]["result"];check(v["pid"]==child.pid,"wrong PID in reply");return v
                    state=await op("state");report["initial"]=state;check(state["window_class"]=="RuneWindow","wrong window class")
                    from feature_module_witness import witness
                    report["loaded_bridge"]=witness(child.pid,dll)
                    check(report["loaded_bridge"]["sha256"]==report["dll_sha256"],"Loaded DLL hash mismatch")
                    observer=PaintObserver(desktop,child,state,TITLE);await observer.stable((0,0,80,30))
                    def region(box):
                        frame=observer.capture()
                        b=tuple(round(x*observer.dpi/96) for x in box)
                        if not (b[0]>=0 and b[1]>=0 and b[2]>0 and b[3]>0 and b[0]+b[2]<=frame.width and b[1]+b[3]<=frame.height):
                            raise RuntimeError(f"Bad region {box} at {frame.width}x{frame.height}")
                        return frame.region(*b)
                    references={}
                    for n,s in enumerate(plans):
                        step={"name":s["name"],"ok":False,"observed":[]};report["steps"].append(step)
                        before=(await op("qa_events",since=0))["last"]
                        baselines={k:region(s[k]) for k in ("change","same") if k in s}
                        for a in s.get("actions",[]):
                            if "site" in a: await op("qa_site",site=a["site"],phase=a.get("phase","click"))
                            elif "old" in a:await op("click",control=a["old"])
                            elif "chars" in a:await op("type",text=a["chars"])
                            elif "key" in a:
                                m=a.get("mods","");await op("qa_key",key=a["key"],mods=m)
                                try:await asyncio.sleep(.075)
                                finally:await op("qa_key_end",mods=m)
                            elif "ole" in a:
                                value=await op("qa_ole",site=a["ole"],phase=a["phase"])
                                step.setdefault("ole",[]).append(value)
                                if "effect" in a:check(value["effect"]==a["effect"],f"Wrong OLE effect for {a}: {value}")
                            elif "resize" in a:
                                k={"small":"resize_min","reference":"resize_layout_reference","large":"resize_layout_large"}[a["resize"]]
                                await op(k);await asyncio.sleep(.14);observer.set_geometry(await op("state"))
                            elif "wheel_until" in a:
                                # WM_MOUSELEAVE timing differs on an inactive desktop.
                                # Do not type into the next control until the rendered
                                # viewport positively shows the requested bottom edge.
                                scroll=a["wheel_until"]
                                sites=scroll["sites"]
                                x,y=scroll["pixel"]
                                expected=scroll["rgb"]
                                def at_marker():
                                    actual=region((x,y,1,1))[:3]
                                    return all(abs(v-e)<=24 for v,e in zip(actual,expected))
                                for group in range(4):
                                    if at_marker(): break
                                    for tick in range(24):
                                        site=sites[(group+tick)%len(sites)]
                                        await op("qa_site",site=site,phase="wheel_down")
                                        await asyncio.sleep(.06)
                                    await asyncio.sleep(.25)
                                check(at_marker(),f"Scroll marker {expected} did not appear at ({x},{y}) before the scroll deadline")
                            elif "ms" in a: await asyncio.sleep(min(4,max(0,int(a["ms"])/1000)))
                            else:raise ValueError(a)
                        cutoff=time.monotonic()+float(s.get("timeout",4))
                        elapsed=time.monotonic()
                        while True:
                            result=await op("qa_events",since=before);check(not result["gap"],"trace gap")
                            events=[unpack(e) for e in result["events"]];step["observed"]=events
                            if any(e["truncated"] for e in events):raise AssertionError("Unexpected truncated event")
                            for veto in s.get("forbid",[]):
                                check(not any(match_item(e,veto) for e in events),f"Unexpected event {veto}: {events}")
                            exp=all(any(match_item(e,q) for e in events) for q in s.get("expect",[]))
                            if exp and time.monotonic()-elapsed>=float(s.get("settle_ms",130))/1000:break
                            if time.monotonic()>cutoff:raise AssertionError(f"Missing event {s.get('expect')}: {events[-8:]}")
                            await asyncio.sleep(.06)
                        for q in s.get("unique_changes",[]):
                            data=[e.get("data") for e in events if match_item(e,q)]
                            check(all(x!=y for x,y in zip(data,data[1:])),f"Duplicate unchanged Delphi change for {q}: {data}")
                        for q in s.get("exactly_once",[]):
                            check(sum(match_item(e,q) for e in events)==1,f"Wrong event count for {q}: {events}")
                        for ref in s.get("compare",[]):
                            old,box=references[ref["id"]];now=region(box)
                            check(len(old)==len(now),"cannot compare unlike reference sizes")
                            count=sum(old[i:i+3]!=now[i:i+3] for i in range(0,len(now),3))
                            step.setdefault("references",{})[ref["id"]]=count
                            check(ref.get("min",0)<=count<=ref.get("max",len(old)//3),f"Saved region {ref['id']}: {count} pixels outside {ref}")
                        for ref in s.get("save",[]):references[ref["id"]]=(region(ref["rect"]),ref["rect"])
                        for k,raw in baselines.items():
                            now=region(s[k]);check(len(raw)==len(now),"cannot compare unlike region sizes")
                            count=sum(raw[i:i+3]!=now[i:i+3] for i in range(0,len(now),3));step[k+"_pixels"]=count
                            check((k=="change" and count>=s.get("min_pixels",35)) or (k=="same" and count<=s.get("max_pixels",0)),f"{k} violated at {s[k]}: {count} pixels")
                        if "screenshot" in s:
                            file=out/(f"{n+1:02d}-"+s["screenshot"]+".png");observer.capture().save(file)
                            step["screenshot"]=file.name
                        step["ok"]=True;print(f"{n+1}: {s['name']}",flush=True)
                    await op("close")
                rc=child.wait(8);check(rc==0,f"target exit {rc}")
                check([digest(f) for f in files]==original_hashes,"Shell fixtures modified by the application")
                report["drop_fixtures_unchanged"]=True;report["result"]="pass"
            except BaseException as e:
                report["error"]=repr(e)
                if child.poll() is None and "observer" in locals():
                    try:observer.capture().save(out/"failure.png")
                    except Exception:pass
                raise
            finally:
                if child.poll() is None:child.kill();child.wait(4)
                child.close()
    finally:
        if report["result"]!="pass":report["result"]="failed"
        (out/"report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
        exe.unlink(missing_ok=True);dll.unlink(missing_ok=True)
    print("PASS",len(plans),"steps",flush=True)
if __name__=="__main__":asyncio.run(run(parser.parse_args()))
