"""Verify VCL/Delphi MVVM and classic migration on a real Rune child using PID-scoped Autopilot."""
import asyncio
import json
import os
import sys
import time
from RuneMvvmGuiList import run_choices, row_palette
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "controller"))
from binding_probe_support import (ClientSession, StdioServerParameters, TestDesktop, Windows,
                                   artifact, await_observed, json_call, parse_args, stdio_client)


async def scenario(args, mode, desktop):
    app = desktop.spawn(args.exe, ["--" + mode], args.exe.parent)
    case = args.out / mode
    case.mkdir()
    try:
        win = Windows(desktop, app.pid)
        title = "Delphi Rune MVVM acceptance"
        hwnd = await_observed(title, lambda: next((h for h, t in win.sys.windows(app.pid)
                              if t == title and win.class_name(h) == "TRuneMvvmGuiForm"), None), 18)
        slot = await_observed("one real Rune leaf", lambda: win.child(hwnd, "TRuneVclHost"), 6)
        assert win.sys.windows(app.pid) == [(hwnd, title)]
        dims = win.client(slot)
        dpi = win.sys.get_dpi(slot) / 96.0
        assert all(a <= b for a,b in zip(dims,win.client(hwnd))), ("surface clips at form edge",dims,win.client(hwnd))
        rect = tuple(round(v * dpi) for v in (11, 55, 404, 32))
        proof = {"pid": app.pid, "surface": slot, "dpi": round(dpi * 96), "steps": []}
        async with stdio_client(StdioServerParameters(command=str(args.autopilot))) as (rd, wr), ClientSession(rd, wr) as mcp:
            await mcp.initialize()

            async def op(method, **kw):
                value = json_call(await mcp.call_tool(method, dict(pid=app.pid, **kw)))
                if not value.get("ok", True):
                    raise AssertionError(value)
                return value.get("result", value)

            await op("attach")

            async def ctl(name):
                await op("click", path="MvvmProbe." + name)

            async def state():
                return json.loads((await op("read_property", path="MvvmProbe",
                                            propName="ProbeState"))["value"])

            async def expect(label, pred):
                end = time.monotonic() + 7
                while True:
                    s = await state()
                    assert s["errors"] == 0, (label, s)
                    if pred(s):
                        proof["steps"].append(label)
                        return s
                    if time.monotonic() >= end:
                        raise AssertionError((label, s))
                    await asyncio.sleep(.08)

            def shot(tag, previous=None):
                def frame():
                    assert win.sys.owner(slot) == app.pid and app.poll() is None
                    f = win.sys.capture(slot, *dims)
                    if not f.is_nonblank():
                        return None
                    if previous is not None:
                        a, b = previous.region(*rect), f.region(*rect)
                        changed = sum(a[k:k+3] != b[k:k+3] for k in range(0,len(a),3))
                        if changed < 12:
                            return None
                        proof.setdefault("label_changed_pixels", {})[tag] = changed
                    return f
                f = await_observed("nonblank rendered label:" + tag, frame, 6)
                f.save(case / (tag + ".png"))
                return f

            await ctl("FocusSurface")
            await_observed("Rune host owns keyboard focus", lambda: win.focus(hwnd) == slot, 5)
            def click(x,y):
                assert win.sys.owner(slot) == app.pid and app.poll() is None
                win.click(slot,x,y)

            def move_away():
                lp=(round(213*dpi)<<16)|round(401*dpi)
                win.message(slot,0x200,0,lp)

            if mode=="list":
                async def list_click(x,y): click(x,y)
                async def list_move(): move_away()
                async def list_capture():
                    f=win.sys.capture(slot,*dims)
                    def pixel(x,y):
                        r,g,b=f.pixel(round(x*dpi),round(y*dpi))
                        return (r<<16)|(g<<8)|b
                    return row_palette(pixel), lambda tag:f.save(case/(tag+".png"))
                await expect("list surface produced a frame",lambda s:s["frames"]>0)
                proof["list"]=await run_choices(state,list_click,ctl,list_move,list_capture)
                await ctl("Quit")
                assert app.wait(10)==0
                return proof

            initial = await expect("initial canonical state", lambda s:
                s["frames"] > 0 and s["edit"]["text"] == s["title"] == "Z" and not s["allowed"])
            g0 = initial["generation"]
            if mode == "legacy":
                assert not initial["source_visible"]
            else:
                assert initial["collisions"] == initial["invalid"] == 1
            before = shot("initial")

            click(230,119)
            click(74,25)
            win.key(slot,0x23)  # End within the actual Rune edit.
            for ch, text in [("a","ZA"), ("b","ZAB"), ("!","ZAB")]:
                before_state = await state()
                win.message(slot,0x102,ord(ch),1)
                await expect("immediate canonical input " + ch, lambda s:
                    s["title"] == s["edit"]["text"] == text and s["writes"] == before_state["writes"] + 1)
            win.key(slot,0x0d)  # Enter must not fire a disabled/default command.
            edited = await expect("Enter without blur or duplicate input", lambda s:
                s["edit"]["text"] == "ZAB" and s["calls"] == 0 and s["writes"] == 3)
            assert win.focus(hwnd) == slot and edited["summary"] == "Draft: ZAB"
            edited_frame = shot("edited", before)
            def checkmark(f):
                return f.pixel(round(22*dpi),round(117*dpi))
            if mode=="legacy":
                assert edited["spare"]["text"]=="rune-local"
                click(28,118); move_away()
                await expect("authored checkbox rejection fires once",lambda s:
                        s["toggles"]==1 and not s["allowed"] and s["spare"]["text"]=="rune-local")
                def reverted():
                    f=win.sys.capture(slot,*dims)
                    return f if f.is_nonblank() and checkmark(f)==checkmark(edited_frame) else None
                denied=await_observed("optimistic checkbox visibly returned to unchecked",reverted,6)
                denied.save(case/"checkbox-veto.png")
            click(28,118)
            await expect("checkbox enables command", lambda s:s["allowed"] and s["summary"] == "Ready: ZAB")
            click(222,120)
            await expect("command exactly once and correct sender", lambda s:s["calls"] == 1 and s["wrong_sender"] == 0)
            allowed_frame=shot("allowed", edited_frame)
            if mode == "legacy":
                assert checkmark(allowed_frame)!=checkmark(edited_frame)
                await expect("second checkbox toggle is visibly accepted",lambda s:
                    s["toggles"]==2 and s["spare"]["text"]=="rune-local")
                await ctl("RefreshSource")
                await expect("explicit full reconcile restores the unrelated edit",lambda s:s["spare"]["text"]=="source-side")
                await ctl("LateDisable")
                await ctl("FocusSurface")
                click(224,118)
                await asyncio.sleep(.22)
                s = await expect("late-disabled source rejected", lambda s:s["calls"] == 1)
                assert not s["source_visible"] and s["bound_fallback"] == 0
                await ctl("LatePassword")
                await expect("late password: explicit refresh fails closed", lambda s:s["refused"] == 1 and s["protected_source"] and "title" not in s)
            else:
                await ctl("ClearTitle")
                await expect("derived guard false with checkbox still checked", lambda s:
                      s["allowed"] and not s["can_apply"] and s["edit"]["text"] == "")
                await ctl("FocusSurface")
                click(222,120)
                click(369,120)
                await expect("derived guard prevents invoke after title change", lambda s:s["calls"] == 1 and s["fallback"] == 1)
                await ctl("BatchModel")
                batched = await expect("model batch reaches native edit and computed caption", lambda s:
                   s["edit"]["text"] == s["title"] == "BATCH" and not s["can_toggle"] and not s["allowed"])
                await ctl("FocusSurface")
                click(25,118)
                click(222,120)
                click(369,120)
                await expect("disabled checkbox/command never execute; unrelated route still works", lambda s:
                   not s["allowed"] and s["calls"] == 1 and s["fallback"] == 2 and s["bound_fallback"] == 0 and s["flag_writes"] == batched["flag_writes"])
                await ctl("ReloadModel")
                fresh = await expect("new generation and new model", lambda s:
                      s["generation"] > g0 and s["invalid"] == s["collisions"] == 2 and s["calls"] == 0 and s["title"] == "Z")
                await ctl("FocusSurface")
                click(28,118)
                click(222,120)
                await expect("new generation receives once", lambda s:s["calls"] == 1 and s["wrong_sender"] == 0)
                await ctl("DropModel")
                await ctl("FocusSurface")
                click(222,120)
                click(369,120)
                await expect("freed model tombstones only its exact routes", lambda s:
                      "title" not in s and s["fallback"] == 3 and s["bound_fallback"] == 0 and s["generation"] == fresh["generation"])
            proof["final"] = await state()
            await ctl("Quit")
        assert app.wait(10) == 0
        return proof
    finally:
        if app.poll() is None:
            app.kill()
        app.close()


async def main(args):
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(args.lib)
    with TestDesktop() as d:
        report = {"exe": artifact(args.exe), "dll": artifact(args.lib),
                  "evidence": "PID-scoped Autopilot + addressed real Rune HWND + Win32 PrintWindow, not scanout"}
        for mode in args.mode or ["model","legacy","list"]:
            report[mode] = await scenario(args,mode,d)
            (args.out / "report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2))


if __name__ == "__main__":
    asyncio.run(main(parse_args(__doc__, configure=lambda p:
        p.add_argument("--mode", choices=["legacy","model","list"], action="append"))))
