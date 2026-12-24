"""Own an isolated Xvfb display and verify native GTK2 + Rune edits and labels using XTest."""
import argparse
import asyncio
import hashlib
import json
import os
import subprocess
import tempfile
import sys
import time
from pathlib import Path
from PIL import Image
from RuneMvvmGuiList import run_choices, row_palette

HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from LinuxRibbonX11 import Window


def run(args):
    if not args.private:
        env = {k:v for k,v in os.environ.items() if k not in
               ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SESSION_BUS_PID")}
        return subprocess.run(["dbus-run-session","--","xvfb-run","-a","-s","-screen 0 1024x768x24 -dpi 96",
                               sys.executable,"-B",str(Path(__file__).resolve()),"--private",
                               str(args.exe.resolve(strict=True)),str(args.lib.resolve(strict=True)),str(args.out.resolve()),
                               *[v for mode in args.mode or () for v in ("--mode",mode)]],
                              env=dict(env,RUNE_GUI_MVVM_PRIVATE="1")).returncode
    if os.environ.get("RUNE_GUI_MVVM_PRIVATE") != "1":
        raise RuntimeError("Only use the private Xvfb started by this script")
    args.out.mkdir(exist_ok=False,parents=True)
    def artifact(path):
        with path.open("rb") as stream:
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
        return {"name": path.name, "sha256": digest.hexdigest()}
    report = {"exe": artifact(args.exe), "library": artifact(args.lib),
              "evidence": "isolated GTK2/X11/XTest + XGetImage, not scanout"}
    for mode in args.mode or ("model","legacy","list"):
        case=args.out / mode
        case.mkdir()
        state_path=case / "state.json"
        # Only proof files belong in the evidence directory, not Mesa/font caches.
        with tempfile.TemporaryDirectory(prefix="rune-mvvm-gtk-") as scratch, Window(
                args.exe,["--"+mode,str(state_path)],"Rune MVVM GTK acceptance",args.lib,case,
                env={"XDG_CACHE_HOME":str(Path(scratch)/"cache"),"XDG_CONFIG_HOME":str(Path(scratch)/"config")}) as w:
            def state():
                return json.loads(state_path.read_text("utf-8")) if state_path.exists() else {}

            def expect(description,pred):
                def check():
                    s=state()
                    if s.get("errors"):
                        raise AssertionError((description,s))
                    return s if s and pred(s) else None
                try:
                    return w.wait(check,description)
                except AssertionError as err:
                    raise AssertionError((description,state(),str(err))) from err

            def click(x,y):
                w.move(x,y)
                time.sleep(.08)
                w.button(True)
                time.sleep(.07)
                w.button(False)
                time.sleep(.12)

            if mode=="list":
                async def read(): return state()
                async def tap(x,y): click(x,y)
                async def control(cmd):
                    click({"ReorderChoices":68,"RetireChoices":170,"RemoveSelected":290,"VetoNext":418}[cmd],258)
                async def move(): w.move(402,213)
                async def cap():
                    pixels=w.pixels(0,0,480,230,1)
                    def save(tag):
                        image=Image.new("RGB",(480,230))
                        image.putdata([((v>>16)&255,(v>>8)&255,v&255) for v in pixels])
                        image.save(case/(tag+".png"))
                    return row_palette(lambda x,y:pixels[y*480+x]),save
                report[mode]=asyncio.run(run_choices(read,tap,control,move,cap))
                report[mode].update(pid=w.proc.pid,xid=w.xid)
                w.close()
                (args.out/"report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
                continue
            start=expect("initial canonical value",lambda s:s["edit"]["text"] == s["title"] == "Z")
            if mode=="legacy":
                assert not start["source_visible"]
            else:
                assert start["invalid"]==start["collisions"]==1
            def capture(name):
                rgb=w.pixels(0,0,480,230,1)
                image=Image.new("RGB",(480,230))
                image.putdata([((v>>16)&255,(v>>8)&255,v&255) for v in rgb])
                image.save(case/(name+".png"))
            capture("initial")
            before=w.pixels(12,55,400,32,1)
            click(222,118)
            click(77,26)
            w.key("End")
            for ch,title in [("a","ZA"),("b","ZAB")]:
                n=state()["writes"]
                w.key(ch)
                expect("each keystroke",lambda s:s["edit"]["text"] == s["title"] == title and s["writes"]==n+1)
            # A literal exclamation uses Shift+1 on the isolated Xvfb keyboard.
            n=state()["writes"]
            shift=w.code(w.d,w.symbol(b"Shift_L"))
            assert shift and w.key_os(w.d,shift,1,0)
            try:
                w.key("1")
            finally:
                assert w.key_os(w.d,shift,0,0)
                w.sync(w.d,0)
            expect("rejected input restored without blur",lambda s:s["edit"]["text"]==s["title"]=="ZAB" and s["writes"]==n+1)
            w.key("Return")
            assert expect("Enter commits without blur or duplicate command",lambda s:s["title"]=="ZAB")["calls"]==0
            after=w.wait(lambda:(p if sum(x!=y for x,y in zip(before,p))>=12 else None)
                             if (p:=w.pixels(12,55,400,32,1)) else None,"rendered sibling label")
            count=sum(x!=y for x,y in zip(before,after))
            capture("edited")
            if mode=="legacy":
                assert state()["spare"]["text"]=="rune-local"
                mark=w.pixels(22,117,1,1,1)
                click(28,118);w.move(402,213)
                expect("authored checkbox veto fires once",lambda s:
                     s["toggles"]==1 and not s["allowed"] and s["spare"]["text"]=="rune-local")
                w.wait(lambda:w.pixels(22,117,1,1,1)==mark,"checkbox visibly restored")
                capture("checkbox-veto")
            click(28,118)
            expect("toggle",lambda s:s["allowed"] and s["summary"]=="Ready: ZAB")
            click(223,118)
            expect("exactly one correct command",lambda s:s["calls"]==1 and s["wrong_sender"]==0)
            w.wait(lambda:sum(x!=y for x,y in zip(after,w.pixels(12,55,400,32,1)))>=12,
                   "checked state rendered in an independent sibling")
            capture("allowed")
            if mode=="legacy":
                assert w.pixels(22,117,1,1,1)!=mark
                expect("next native toggle accepted exactly once",lambda s:s["toggles"]==2 and s["spare"]["text"]=="rune-local")
                click(418,258)
                expect("explicit reconcile restores unrelated native edit",lambda s:s["spare"]["text"]=="source-side")
                click(290,258)
                click(223,118)
                assert state()["calls"]==1
                click(64,258)
                expect("late password: explicit refresh refuses the changed source",lambda s:
                       s["refused"]==1 and s["protected_source"] and "title" not in s and not s["source_visible"])
            else:
                click(414,258)
                expect("computed guard",lambda s:s["allowed"] and not s["can_apply"] and s["edit"]["text"]=="")
                click(223,118);click(365,118)
                expect("computed guard blocks invoke",lambda s:s["calls"]==1 and s["unbound"]==1)
                click(70,258)
                expect("batch completed",lambda s:s["edit"]["text"]==s["title"]=="BATCH" and not s["allowed"])
                click(28,118); click(223,118); click(365,118)
                expect("disabled checkbox/command and fallback",lambda s:
                       not s["allowed"] and s["calls"]==1 and s["unbound"]==2)
                click(290,258)
                expect("valid replacement has a fresh generation and retains invalid/collision checks",lambda s:
                       s["generation"]>start["generation"] and s["title"]=="Z" and s["calls"]==0 and s["invalid"]==s["collisions"]==2)
                click(28,118); click(223,118)
                expect("new generation receives exactly one command",lambda s:s["calls"]==1 and s["wrong_sender"]==0)
                click(167,258); click(223,118); click(365,118)
                expect("retired model consumes enabled command but leaves unrelated route live",lambda s:
                       "title" not in s and s["unbound"]==3 and s["bound_fallback"]==0)
            report[mode]=dict(pid=w.proc.pid,xid=w.xid,label_changed_pixels=count,final=state())
            w.close()
        (args.out/"report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2)); return 0


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--mode", choices=["legacy","model","list"], action="append")
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    p.add_argument("exe",type=Path);p.add_argument("lib",type=Path);p.add_argument("out",type=Path)
    raise SystemExit(run(p.parse_args()))
