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
from typing import NamedTuple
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
    sequence = 0

    def log(kind, **row):
        nonlocal sequence
        with mutex, trace.open("a", encoding="utf-8") as f:
            sequence += 1
            print(compact({"seq": sequence, "t_ms": round((time.monotonic()-t0)*1000),
                           "kind": kind, **row}), file=f)
            return sequence

    class Client(Host):
        def snapshot(self):
            # The decoder publishes status concurrently. The size probe is advisory:
            # accept a shorter *successful* response and retry BUFFER_SHORT on growth.
            ident=b"Clip"; needed=c.c_uint32()
            need(self.get(self.h,ident,None,0,c.byref(needed))==0,"measure public media state")
            for _ in range(6):
                cap=needed.value
                need(1<cap<=16*1024*1024,"unreasonable media snapshot size")
                buf=c.create_string_buffer(cap+8)
                c.memset(c.addressof(buf)+cap,0xa5,8)
                rc=self.get(self.h,ident,buf,cap,c.byref(needed))
                need(c.string_at(c.addressof(buf)+cap,8)==b"\xa5"*8,"snapshot buffer guard overwritten")
                if rc==-8:
                    need(needed.value>cap,"BUFFER_SHORT without growth")
                    continue
                need(rc==0 and 1<needed.value<=cap,"invalid public media snapshot")
                payload=c.string_at(buf,needed.value)
                need(payload[-1:]==b"\0" and b"\0" not in payload[:-1],"invalid media snapshot terminator")
                value=json.loads(payload[:-1].decode("utf-8"))
                need(value.get("id")=="Clip" and value.get("widget",{}).get("type")=="media","wrong live media identity")
                return value
            raise AssertionError("live media size did not settle after bounded retries")

        def collect(self, ctx, name, kind, raw):
            k, ident = kind.decode(), name.decode()
            try:
                # The ordinary buttons go through real native input; this simulated
                # third-party owner responds using its documented get/patch API.
                if k == "press" and ident in ACTIONS:
                    press_seq = log("press", id=ident)
                    cmds.put((ident, press_seq))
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
                command = cmds.get()
                if command is None:
                    return
                ident, press_seq = command
                try:
                    for _ in range(6):
                        v = owner.snapshot()
                        patch = {"Run":{"transport":"playing"}, "Hold":{"transport":"paused"},
                                 "Seek":{"position_ms":2400}, "Reset":{"transport":"stopped","position_ms":0}}.get(ident)
                        if ident == "Run" and v["widget"]["status"]=="unloaded" and os.environ.get("RUNE_MEDIA_BAD_CURSOR")=="1":
                            # Duration is not yet known; the decoder must later reject this exact seek coherently.
                            patch["position_ms"]=90_000
                        if ident == "Run" and v["widget"]["status"]=="ended":
                            patch["position_ms"]=0
                        if patch is None:
                            break
                        packet={"generation":v["generation"],"revision":v["revision"],"set":patch}
                        rc=owner.update(owner.h,b"Clip",compact(packet).encode())
                        if rc==2:  # STALE: recompute an intent against the latest known target.
                            continue
                        need(rc==0,f"owner patch {ident}: {rc}")
                        break
                    else:
                        raise AssertionError(f"owner intent {ident} did not settle")
                    w=owner.snapshot()["widget"]
                    log("owner", id=ident, press_seq=press_seq, state={k:w.get(k) for k in ("status","transport","position_ms","duration_ms","error")})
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


class ActionReceipt(NamedTuple):
    press: dict
    owner: dict

    @property
    def state(self):
        return self.owner["state"]


def trace_cursor(trace):
    return trace[-1]["seq"] if trace else 0


def completed_action(trace, ident, after):
    """Match the first new physical press to its own eventual owner receipt."""
    press = next((r for r in trace if r["seq"] > after and r["kind"] == "press"
                  and r["id"] == ident), None)
    if press is not None:
        for r in trace:
            if (r["seq"] > press["seq"] and r["kind"] == "owner"
                    and r["id"] == ident and r["press_seq"] == press["seq"]):
                return ActionReceipt(press, r)
    return None


def status_after(trace, expected, after):
    """A native callback can precede its owner readback; use trace order, not elapsed ms."""
    for r in reversed(trace):
        if r["seq"] <= after:
            break
        if r["kind"] != "control_status":
            continue
        actual = r["detail"]["status"]
        if actual == "error" and expected != "error":
            raise AssertionError(f"real native player error: {r['detail']['error']}")
        if actual == expected:
            return r
    return None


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
        before = trace_cursor(oklog())
        win.click(70+ACTIONS.index(n)*136,402)
        return win.wait(lambda: completed_action(oklog(), n, before), f"real click and owner receipt {n}", 5)
    def state(expected, after):
        return win.wait(lambda: status_after(oklog(), expected, after), f"native {expected}", 14)
    def image(expected):
        return win.wait(lambda:(p if phase(p:=capture(win))==expected else None),f"physical {expected} movie",7)

    receipt={"library_sha256":sha(library),"clip_sha256":sha(clip),"policy":mode,"observations":{}}
    try:
        with win:
            need(act("Check").state["status"]=="unloaded","opened by mount")
            need(not any(x["kind"]=="control_status" for x in oklog()),"unsolicited media backend")
            initial = act("Run")
            bad_cursor=os.environ.get("RUNE_MEDIA_BAD_CURSOR")=="1"
            if mode=="only" or bad_cursor or os.environ.get("RUNE_MEDIA_EXPECT_ERROR")=="1":
                err=state("error", initial.press["seq"])["detail"]
                if mode=="only":
                    need("GPU" in err["error"],"CPU failure must name surface policy")
                else:
                    need(err["error"] and "renderer" not in err["error"].lower(),"expected decoder diagnostic, not renderer rejection")
                check=act("Check").state
                need(check["transport"]=="stopped" and check["status"]=="error","sibling failed after playback rejection")
                if bad_cursor:
                    need("past the end" in err["error"] and check["duration_ms"]==5000 and check["position_ms"]==5000,
                         f"bad before-metadata cursor did not yield a canonical bounded terminal receipt: {check}")
                    need(not any(x["kind"]=="control_status" and x["detail"]["status"]=="playing" for x in oklog()),"invalid resume briefly started playing")
                receipt["observations"].update(error=err["error"],position_ms=check["position_ms"],duration_ms=check["duration_ms"])
            else:
                start=state("playing", initial.press["seq"])
                need(start["detail"]["duration_ms"] in range(4850,5201),"expected actual five-second stream")
                first=image("blue"); png(report/"blue.png", first)
                time.sleep(.31)
                moved=image("blue")
                n=sum(a!=b for a,b in zip(first,moved))
                need(n>=7,f"same spatial blue picture, count changed={n}")
                hold=act("Hold")
                paused=state("paused", hold.press["seq"])
                need(0<paused["detail"]["position_ms"]<2100,"pause did not freeze actual native progress")
                paused_view=act("Check").state
                need(paused_view["status"]=="paused" and paused_view["transport"]=="paused"
                     and paused_view["position_ms"]==paused["detail"]["position_ms"],f"stable paused readback diverged {paused_view}")
                time.sleep(.25); held=capture(win)
                time.sleep(.32); need(capture(win)==held,"video changed after confirmed pause")
                act("Seek"); amber=image("amber"); png(report/"amber-paused-seek.png",amber)
                time.sleep(.24); need(amber==capture(win),"paused seek still playing")
                at_seek=act("Check").state
                need(at_seek["status"]=="paused" and at_seek["transport"]=="paused" and abs(at_seek["position_ms"]-2400)<=85,
                     f"stable paused seek readback diverged {at_seek}")
                resumed=act("Run"); state("playing", resumed.press["seq"])
                # Unmap this test-owned XID on its private display, not a Delphi stub.
                import ctypes as c
                unmap=win.x.XUnmapWindow; unmap.argtypes=[c.c_void_p,c.c_ulong];unmap.restype=c.c_int
                remap=win.x.XMapRaised; remap.argtypes=[c.c_void_p,c.c_ulong];remap.restype=c.c_int
                image("amber");time.sleep(.12)
                before_hide = trace_cursor(oklog())
                need(unmap(win.d,win.xid),"XUnmapWindow");win.sync(win.d,0)
                hidden=state("paused", before_hide)
                hp=hidden["detail"]["position_ms"]
                need(2100<=hp<4400,f"hide lost actual playback position {hp}")
                time.sleep(.36)
                need(remap(win.d,win.xid),"XMapRaised"); win.sync(win.d,0)
                win.wait(lambda:win.window()==win.xid,"same visible native XID")
                time.sleep(.38)
                view=act("Check").state
                need(view["status"]=="paused" and view["transport"]=="paused" and abs(view["position_ms"]-hp)<=120,
                     f"unmap/remap implicitly restarted or lost checkpoint: {view} after {hp}")
                need(not any(x["kind"]=="control_status" and x["seq"]>hidden["seq"] and x["detail"]["status"]=="playing" for x in oklog()),"reopened automatically after mapping")
                restart=act("Run").press
                resumed_state=state("playing", restart["seq"])
                sampled=[]
                end_of_probe=time.monotonic()+.80
                while time.monotonic()<end_of_probe:
                    actual_pixels=capture(win);actual_phase=phase(actual_pixels)
                    if actual_phase:
                        if not sampled: png(report/"resume-first.png",actual_pixels)
                        sampled.append(actual_phase)
                    time.sleep(.075)
                png(report/"resume-last.png",actual_pixels)
                receipt["observations"].update(hidden_paused_ms=hp,remap_without_replay=True,
                    paused_seek_ms=at_seek["position_ms"],explicit_resume_phases=sampled)
                need(sampled and "blue" not in sampled and set(sampled)<={"amber","teal"} and any(i in sampled for i in ("amber","teal")),
                     f"explicit resume after map returned to a different source time {sampled} from {hp}ms")
                green=image("teal"); terminal_image=report/"teal.png"; png(terminal_image,green)
                ended=state("ended", resumed_state["seq"])
                final=act("Check").state
                need(final["status"]=="ended" and final["transport"]=="stopped" and final["position_ms"]>=4800,
                     f"no actual EOS readback: {final}")
                receipt["observations"].update(blue_roi_pixels_changed=n, paused_ms=paused["detail"]["position_ms"],
                   ended_ms=ended["detail"]["position_ms"], elapsed_play_to_end_ms=ended["t_ms"]-start["t_ms"],
                   terminal_phase=phase(green), terminal_image_sha256=sha(terminal_image),
                   explicit_resume_ms=restart["t_ms"], resumed_playing_ms=resumed_state["t_ms"],
                   ended_callback_ms=ended["t_ms"], final_status=final["status"],
                   final_transport=final["transport"], final_position_ms=final["position_ms"])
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
    except BaseException as ex:
        receipt["passed"]=False
        receipt["failure"]=str(ex)[:4096]
        raise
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
