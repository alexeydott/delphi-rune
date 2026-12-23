#!/usr/bin/env python3
"""Public-ABI MP4 playback on a real, private Linux X11 window; no audio, network or ffmpeg.

    python3 -B tests/acceptance/LinuxRichMedia.py bridge.so observatory-transit.mp4 evidence-dir
Use RUNE_MEDIA_ACCEPTANCE=only for explicit-CpuPainter refusal. Default "auto" must
really present decoded frames. "off" exercises a directly selected GPU compositor.
With RUNE_MEDIA_EXPECT_ERROR=1, verify an actual provider failure in a fresh process.
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
from pathlib import Path
import queue
import struct
import sys
import tempfile
import threading
import time
import zlib

from LinuxRibbonX11 import Window, private_x11
from verify_controls_wave4 import Host

TITLE = "Rune Wave5 public media"
CLIP_SHA = "8968f5079fc9869c932c2085caccfabd5ca0640b44f11fcd3508298aaa719789"
ACTIONS = ("Run", "Hold", "Seek", "Reset", "Check")
PAYLOAD = {"action", "id", "type", "version", "generation", "revision", "phase",
           "status", "position_ms", "duration_ms", "error"}


def need(value, message):
    if not value:
        raise AssertionError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def compact(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"))


def app(library, clip, trace):
    import ctypes as c
    trace.touch(exist_ok=False)
    t0 = time.monotonic()
    mutex = threading.Lock()
    cmds = queue.Queue()

    def log(kind, **row):
        with mutex, trace.open("a", encoding="utf-8") as f:
            print(compact({"t_ms": round((time.monotonic()-t0)*1000), "kind": kind, **row}), file=f)

    class Client(Host):
        def collect(self, ctx, name, kind, raw):
            k, ident = kind.decode(), name.decode()
            try:
                # The ordinary buttons go through real native input; this simulated
                # third-party owner responds using its documented get/patch API.
                if k == "press" and ident in ACTIONS:
                    log("press", id=ident)
                    cmds.put(ident)
                elif ident == "Clip" and k.startswith("control_"):
                    d = json.loads(raw)
                    log(k, raw_bytes=len(raw), keys=sorted(d), detail=d)
            except Exception as ex:
                log("error", message=repr(ex))

    def ctl(n, kind, x, y, w, h, **extra):
        return dict(name=n, kind=kind, x=x, y=y, w=w, h=h, **extra)
    widget = {"type":"media","label":"Transport",
              "source":{"mime":"video/mp4","data_base64":base64.b64encode(clip.read_bytes()).decode()}}
    tree = {"name":"Fixture","kind":"form","w":740,"h":460,"children":[
        ctl("Title", "label", 12, 4, 650, 28, text="Private video. No audio device."),
        ctl("Anchor", "rect", 4, 9, 4, 18, fill="#36c8a9"),
        ctl("Clip", "widget", 12, 40, 710, 320, widget=widget),
        *[ctl(n,"button",12+i*136,382,124,44,text=n) for i,n in enumerate(ACTIONS)]]}
    with Client(library, {}) as owner:
        need(owner.load(owner.h, compact(tree).encode()) == 0, "load local movie widget")
        def commands():
            while True:
                ident = cmds.get()
                if ident is None:
                    return
                try:
                    v = owner.state("Clip")
                    patch = {"Run":{"transport":"playing"}, "Hold":{"transport":"paused"},
                             "Seek":{"position_ms":2400}, "Reset":{"transport":"stopped","position_ms":0}}.get(ident)
                    if ident == "Run" and v["widget"]["status"] in ("ended","error"):
                        patch["position_ms"] = 0
                    if patch is not None:
                        packet = {"generation":v["generation"],"revision":v["revision"],"set":patch}
                        rc = owner.update(owner.h,b"Clip",compact(packet).encode())
                        need(rc == 0,f"owner patch {ident}: {rc}")
                    w = owner.state("Clip")["widget"]
                    log("owner", id=ident, state={k:w.get(k) for k in ("status","transport","position_ms","duration_ms","error")})
                except Exception as ex:
                    log("error", message=repr(ex))
        worker = threading.Thread(target=commands,name="public-media-owner",daemon=False)
        worker.start()
        try:
            fn=owner.bind("rune_bridge_run_window",c.c_int,c.c_void_p,c.c_char_p,c.c_uint32,c.c_uint32)
            need(fn(owner.h,TITLE.encode(),740,460) == 0,"native X11 run failed")
        finally:
            cmds.put(None)
            worker.join(timeout=3)
            need(not worker.is_alive(),"owner did not shut down")


def color(p):
    return ((p>>16)&255,(p>>8)&255,p&255)


# This ROI contains only the authored movie, not controls, title, clock or cursor.
REGION = (145,63,450,180)
def capture(win, stride=4):
    return win.pixels(*REGION, stride=stride)


def png(path, pix, step=4):
    width, height = (REGION[2]+step-1)//step, (REGION[3]+step-1)//step
    need(len(pix)==width*height,"missing displayed pixels")
    b=b"".join(b"\0"+b"".join(bytes(color(v)) for v in pix[y*width:(y+1)*width]) for y in range(height))
    def chunk(t,x):
        return struct.pack(">I",len(x))+t+x+struct.pack(">I",zlib.crc32(t+x)&0xffffffff)
    path.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",width,height,8,2,0,0,0))+
                     chunk(b"IDAT",zlib.compress(b,6))+chunk(b"IEND",b""))


def phase(pix):
    # Source pixels: cold blue / amber / teal. Require an area, not one
    # colored pixel; for movement we independently compare the same ROI.
    samples=[color(p) for p in pix]
    counts=[sum(b-r>39 and b-g>19 for r,g,b in samples),
            sum(r-g>40 and g-b>12 and r>90 for r,g,b in samples),
            sum(g-r>25 and -2<=b-g<=15 and g>58 for r,g,b in samples)]
    i=max(range(3),key=counts.__getitem__)
    return ("blue","amber","teal")[i] if counts[i]>len(pix)*.18 else None


def rows(win):
    return [json.loads(l) for l in win.trace.read_text(encoding="utf-8").splitlines() if l]


def test(library,clip,out,temp):
    mode=os.environ.get("RUNE_MEDIA_ACCEPTANCE","auto")
    need(mode in ("auto","off","only"),"RUNE_MEDIA_ACCEPTANCE: auto/off/only")
    need(sha(clip)==CLIP_SHA,"wrong video oracle")
    report=Path(tempfile.mkdtemp(prefix=f"video-{mode}-",dir=out))
    env={"RUNE_CPU_FIRST":mode, "RUNE_GPU_LOG":"1", "PYTHONDONTWRITEBYTECODE":"1"}
    win=Window(Path(sys.executable),["-B",str(Path(__file__).resolve()),"--app",str(library),str(clip)],
               TITLE,library,temp,env)
    def oklog():
        r=rows(win)
        need(not any(x["kind"]=="error" for x in r),f"owner diagnostic: {r[-3:]}")
        return r
    def act(n):
        old=sum(x["kind"]=="owner" and x["id"]==n for x in oklog())
        win.click(70+ACTIONS.index(n)*136,402)
        def new():
            matches=[x for x in oklog() if x["kind"]=="owner" and x["id"]==n]
            return matches[-1] if len(matches)>old else None
        return win.wait(new,f"real click and owner receipt {n}",5)
    def state(expected, after=0):
        def new():
            for x in reversed(oklog()):
                if x["kind"]!="control_status" or x["t_ms"]<after:
                    continue
                actual=x["detail"]["status"]
                if actual=="error" and expected!="error":
                    raise AssertionError(f"real native player error: {x['detail']['error']}")
                if actual==expected:
                    return x
        return win.wait(new,f"native {expected}",14)
    def image(expected):
        return win.wait(lambda:(p if phase(p:=capture(win))==expected else None),f"physical {expected} movie",7)

    receipt={"library_sha256":sha(library),"clip_sha256":sha(clip),"policy":mode,"observations":{}}
    try:
        with win:
            need(act("Check")["state"]["status"]=="unloaded","opened by mount")
            need(not any(x["kind"]=="control_status" for x in oklog()),"unsolicited media backend")
            act("Run")
            if mode=="only" or os.environ.get("RUNE_MEDIA_EXPECT_ERROR")=="1":
                err=state("error")["detail"]
                if mode=="only":
                    need("GPU" in err["error"],"CPU failure must name surface policy")
                else:
                    need(err["error"] and "renderer" not in err["error"].lower(),"expected decoder diagnostic, not renderer rejection")
                check=act("Check")["state"]
                need(check["transport"]=="stopped" and check["status"]=="error","sibling failed after playback rejection")
                receipt["observations"]["error"]=err["error"]
            else:
                start=state("playing")
                need(start["detail"]["duration_ms"] in range(4850,5201),"expected actual five-second stream")
                first=image("blue"); png(report/"blue.png", first)
                time.sleep(.31)
                moved=image("blue")
                n=sum(a!=b for a,b in zip(first,moved))
                need(n>=7,f"same spatial blue picture, count changed={n}")
                act("Hold")
                paused=state("paused")
                need(0<paused["detail"]["position_ms"]<2100,"pause did not freeze actual native progress")
                time.sleep(.25); held=capture(win)
                time.sleep(.32); need(capture(win)==held,"video changed after confirmed pause")
                act("Seek"); amber=image("amber"); png(report/"amber-paused-seek.png",amber)
                time.sleep(.24); need(amber==capture(win),"paused seek still playing")
                after=paused["t_ms"]+1
                act("Run"); state("playing",after)
                green=image("teal"); png(report/"teal.png",green)
                ended=state("ended",after)
                final=act("Check")["state"]
                need(final["status"]=="ended" and final["transport"]=="stopped" and final["position_ms"]>=4800,
                     f"no actual EOS readback: {final}")
                receipt["observations"].update(blue_roi_pixels_changed=n, paused_ms=paused["detail"]["position_ms"],
                   ended_ms=ended["detail"]["position_ms"], elapsed_play_to_end_ms=ended["t_ms"]-start["t_ms"])
                act("Reset")
            notices=[x for x in oklog() if x["kind"]=="control_status"]
            for x in notices:
                need(set(x["keys"])==PAYLOAD and x["raw_bytes"]<1024, f"noncompact status: {x['keys']} {x['raw_bytes']}")
            series=[(x["detail"]["status"],x["detail"]["duration_ms"],x["detail"]["error"]) for x in notices]
            need(all(a!=b for a,b in zip(series,series[1:])),f"repeated per-frame observations: {series}")
            need(1<=len(notices)<=16,"unexpected continuous/no callbacks")
            receipt["status_callbacks"]=notices
            receipt["max_status_json_bytes"]=max(x["raw_bytes"] for x in notices)
            receipt["status_count"]=len(notices)
            win.close()
        receipt["passed"]=True
    finally:
        if win.log.exists():
            (report/"app.log").write_bytes(win.log.read_bytes())
        if win.trace.exists():
            (report/"owner.jsonl").write_bytes(win.trace.read_bytes())
        receipt["backend_evidence"]=[l for l in (win.log.read_text(errors="replace").splitlines() if win.log.exists() else []) if "surface draws with" in l or "window is the GPU" in l]
        (report/"result.json").write_text(json.dumps(receipt,indent=2),encoding="utf-8")
        print(report,flush=True)


if __name__=="__main__":
    if len(sys.argv)==6 and sys.argv[1]=="--app" and sys.argv[4]=="--trace":
        app(Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[5]))
    else:
        sys.exit(private_x11(__file__,3,test,"usage: LinuxRichMedia.py exact.so observatory-transit.mp4 existing-evidence-dir"))
