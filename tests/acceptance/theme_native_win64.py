"""Independent real-Win64 Theme Lab acceptance; no OS theme changes or physical input.

Run from any directory (Python 3.11+):
  python -B theme_native_win64.py --exe .../RuneThemeDemo.exe --exe-sha ... --dll-sha ... --out <new-dir>
Uses GetDpiForWindow, a live Rune HWND on a private Win32 desktop, CPU/GDI
PrintWindow captures and read-only Windows UI Automation. This is not a DWM
scanout or an actual two-monitor DPI transition. Only our PID/HWND is touched.
"""
from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time

from feature_module_witness import witness
from isolated_win32 import TestDesktop, api, check_os
import native_gui_probe as ng

TITLE = "Theme Lab - Delphi / Rune"


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def build_client(out):
    framework = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319"
    refs = [framework / "WPF" / item for item in
            ("UIAutomationClient.dll", "UIAutomationTypes.dll", "WindowsBase.dll")]
    refs.append(framework / "System.Web.Extensions.dll")
    output = out / "ThemeUiSnapshot.exe"
    src = Path(__file__).with_name("ThemeUiSnapshot.cs")
    subprocess.run([str(framework / "csc.exe"), "/nologo", "/target:exe", "/platform:x64",
                    *(f"/r:{p}" for p in refs), f"/out:{output}", str(src)],
                   cwd=out, check=True, timeout=30)
    return output


def ui_snapshot(d, client, tag, timeout=8, *, tree=False, hwnd=None):
    target = d.hwnd if hwnd is None else hwnd
    d.check_target()
    if not d.win.is_window(target) or d.win.owner(target) != d.process.pid:
        raise AssertionError("UIA target is not an owned live window")
    dest = d.evidence / (tag + "-uia.json")
    args = [str(target), str(d.process.pid), str(dest)]
    proc = d.win.desktop.spawn(client, [*args, "--tree"] if tree else args, d.evidence)
    try:
        rc = proc.wait(timeout)
        if rc:
            error = Path(str(dest) + ".error")
            raise RuntimeError(error.read_text("utf-8-sig") if error.exists() else f"UIA returned {rc}")
        return json.loads(dest.read_text("utf-8-sig"))
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(3)
        proc.close()


def labels(rows):
    return [e["name"] for e in rows if e["name"]]


def callbacks(rows):
    values = [int(m[1]) for row in rows
              if (m := re.fullmatch(r"Callbacks: (\d+)", row["name"]))]
    if len(values) != 1:
        raise AssertionError(f"Expected one real owner callback counter, found {values}: {labels(rows)}")
    return values[0]


def status(rows):
    options = [n for n in labels(rows) if re.fullmatch(
        r"(?:System|Light|Dark) / (?:Light|Dark) \((?:system|fallback|explicit)\)", n)]
    if len(options) != 1:
        raise AssertionError(f"Expected effective host theme in visible status: {options}; {labels(rows)}")
    return options[0]


def roi(d, f, box):
    return f.region(*d.physical(*box[:2]), *d.physical(*box[2:]))


def changed(a, b):
    if len(a) != len(b):
        raise AssertionError("Incompatible witness regions")
    return sum(a[i:i+3] != b[i:i+3] for i in range(0, len(a), 3))


def dismiss_modal_once(d, client, tag, theme, box, before, dialog):
    """Observe one Escape on an actually focused owned HWND; never retry the key."""
    d.check_target()
    user = C.WinDLL("user32", use_last_error=True)
    attach = api(user, "AttachThreadInput", W.BOOL, W.DWORD, W.DWORD, W.BOOL)
    set_active = api(user, "SetActiveWindow", W.HWND, W.HWND)
    set_focus = api(user, "SetFocus", W.HWND, W.HWND)
    get_focus = api(user, "GetFocus", W.HWND)
    pid = W.DWORD()
    target = d.win.pid(d.hwnd, C.byref(pid))
    thread = d.win.desktop.get_thread()
    if not target or pid.value != d.process.pid:
        raise AssertionError("Only the private test application's input queue is eligible")
    shown = roi(d, dialog, box)
    opened_diff = changed(roi(d, before, box), shown)
    if opened_diff < len(shown) // 15:  # at least a fifth of this region's pixels
        raise AssertionError("Modal was not visibly distinct before Escape")
    background = bytes((247,248,251) if theme.startswith("Light /") else (21,26,34))
    samples = []
    # Our thread and child share the inactive TestDesktop, never the interactive desktop.
    check_os(attach(thread,target,True), "Attach only the owned Theme Lab input queue")
    try:
        set_active(d.hwnd); set_focus(d.hwnd)
        if get_focus() != d.hwnd:
            raise AssertionError("Owned Theme Lab window did not receive keyboard focus")
        start = time.monotonic()
        d.key(0x1B)
        deadline = start + 4
        while (remaining := deadline-time.monotonic()) > 0:
            try:
                rows = ui_snapshot(d,client,f"{tag}-after-escape-{len(samples)}",timeout=remaining)
            except subprocess.TimeoutExpired:
                break
            frame = d.frame()
            delta = changed(roi(d,frame,box),shown)
            # Blank form background, outside the controls and the modal. The open dialog
            # dims this swatch. Reject a black/intermediate/unpainted replacement frame.
            swatch = roi(d,frame,(760,463,8,7))
            restored = sum(swatch[i:i+3] == background for i in range(0,len(swatch),3))
            names = labels(rows)
            dialog_gone = not any("Theme details" in n for n in names)
            shell_present = theme in names and "Open details" in names
            samples.append({"after_ms":round((time.monotonic()-start)*1000),
                            "uia_dialog_gone":dialog_gone,"owner_present":shell_present,
                            "changed_pixels":delta,"background_pixels":restored})
            if (dialog_gone and shell_present and restored >= len(swatch)//3 * .8
                    and delta >= opened_diff * .7 and time.monotonic() <= deadline):
                return {"theme":status(rows),"opened_pixels":opened_diff,
                        "keyboard_focus_verified":True,"after_one_escape":samples}
            time.sleep(.05)
        d.save_frame(tag+"-escape-timeout")
        raise AssertionError(f"Single focused Escape did not restore the UIA owner and pixels: {samples}")
    finally:
        check_os(attach(thread,target,False), "Detach owned input queue")


def move(d, x, y):
    d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(*d.physical(x,y)))


def wheel(d, x, y, steps):
    u = C.WinDLL("user32", use_last_error=True)
    ct = api(u, "ClientToScreen", W.BOOL, W.HWND, C.POINTER(W.POINT))
    point = W.POINT(*d.physical(x,y))
    check_os(ct(d.hwnd, C.byref(point)), "ClientToScreen on test window")
    encoded = (point.x & 0xFFFF) | ((point.y & 0xFFFF) << 16)
    for i in range(abs(steps)):
        # On an inactive private desktop Windows immediately posts MouseLeave.
        # Deliver the owned pointer point adjacent to each wheel packet.
        move(d,x+(i%2),y)
        wp = ((120 if steps > 0 else -120) & 0xFFFF) << 16
        d.post(0x020A,wp,encoded)
        time.sleep(0.06)


def retained(rows):
    # The viewport may expose one adjacent preloaded row. Compare key order,
    # selected flags and toggle values across modes, not a hardcoded count.
    entries=[v for v in rows if v["role"]=="ControlType.ListItem"]
    def toggle(label):
        values=[v["toggle"] for v in rows if v["name"]==label]
        if len(values)!=1: raise AssertionError(f"Unclear toggle {label!r}: {values}")
        return values[0]
    return {"rows":[v["name"] for v in entries],
            "selected":[v["name"] for v in entries if v["selected"]],
            "pin":toggle("Pin"), "flag":toggle("Selected state")}


def run(args):
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    exe=args.exe.resolve(strict=True)
    dll=exe.with_name("rune_bridge.dll").resolve(strict=True)
    if exe.name.lower() != 'runethemedemo.exe':
        raise ValueError("This test must target the actual RuneThemeDemo.exe")
    if sha(exe)!=args.exe_sha.lower() or sha(dll)!=args.dll_sha.lower():
        raise ValueError("Refusing to benchmark a different EXE/DLL than the frozen candidate")
    client=build_client(out)
    result={"exe":str(exe),"exe_sha256":sha(exe),"dll_sha256":sha(dll),"checks":[],
            "scope":"Actual privately launched native HWND; PID-targeted messages, real UIA, PrintWindow. Not compositor scanout."}
    def passed(name, proof):
        result["checks"].append({"name":name,"evidence":proof})
        print("PASS:",name,flush=True)
    try:
        with TestDesktop() as desktop:
            win=ng.WindowSystem(desktop)
            old=win.set_dpi(C.c_void_p(-4))
            try:
                with ng.Demo(win,exe,TITLE,out/"window",[]) as d:
                    d.start()
                    result["module"]=witness(d.process.pid,dll)
                    result["hwnd"]=d.hwnd
                    result["dpi"]=round(96*d.scale())
                    result["client_px"]=d.client()
                    result["client_dip"]=d.logical_size()
                    if result["module"]["sha256"] != args.dll_sha.lower():
                        raise AssertionError("Live process loaded an unexpected bridge")
                    ng.await_observed("real colored Theme Lab window",d.visible_frame,8)
                    d.stable_frame((10,7,770,150),"00-system")
                    # An AccessKit/UIA provider can publish descendants asynchronously
                    # after its first client connects. Poll only our private HWND.
                    def want_initial():
                        nonlocal serial
                        serial+=1
                        ui=ui_snapshot(d,client,"initial-"+str(serial))
                        return ui if any(n.startswith("Callbacks:") for n in labels(ui)) else None
                    serial=0
                    a=ng.await_observed("UIA publishes the Delphi counter and scene",want_initial,5)
                    result["initial_labels"]=labels(a)
                    if args.inspect_only:
                        print("UIA:",[(v['role'],v['name'],v['value'],v['toggle']) for v in a],flush=True)
                        d.close()
                        return
                    if not(status(a).startswith("System / ") and callbacks(a)==0):
                        raise AssertionError(f"Unexpected launch state: {status(a)}, {callbacks(a)}")
                    passed("System startup, no owner callbacks and verified loaded DLL",status(a))
                    def pause():
                        time.sleep(.20)
                    def state(tag):
                        pause()
                        return ui_snapshot(d,client,tag)
                    def switch(x,want,tag,baseline):
                        d.click(x,27)
                        move(d,775,465)
                        after=state(tag)
                        if status(after)!=want or callbacks(after)!=baseline+1:
                            raise AssertionError(f"Unexpected actual theme/callbacks {status(after)}, {callbacks(after)}; expected {want}/{baseline+1}")
                        return after
                    dark=switch(295,"Dark / Dark (explicit)","01-dark",callbacks(a))
                    frame_dark=d.stable_frame((9,49,774,126),"01-dark")
                    # Real hit testing against disabled and enabled controls. Avoid caret/clock areas.
                    disabled=next((x for x in dark if x["name"]=="Disabled" and x["role"].endswith("Button")),None)
                    if disabled is None or disabled["enabled"]:
                        raise AssertionError("Disabled button not exposed as such by real UIA")
                    d.click(560,300)
                    no=state("02-disabled")
                    if callbacks(no)!=callbacks(dark):
                        raise AssertionError("Click delivered an event on disabled button")
                    dframe=d.frame()
                    if changed(roi(d,frame_dark,(516,289,210,25)),roi(d,dframe,(516,289,210,25)))!=0:
                        raise AssertionError("A disabled button incorrectly entered hover/pressed styling")
                    # An inactive desktop emits WM_MOUSELEAVE independent of the posted
                    # pointer messages. Sample within the movement, not after a real
                    # physical cursor would have been declared outside our test HWND.
                    def hover_witness():
                        for j in range(30):
                            move(d,561+(j%2),345)
                            if j%5==0: time.sleep(.001)
                            sample=d.frame()
                            if changed(roi(d,dframe,(512,335,220,28)),roi(d,sample,(512,335,220,28)))>100:
                                return sample
                        return None
                    hover=ng.await_observed("hover in owned HWND during pointer movement",hover_witness,3)
                    hover.save(d.evidence/"03-hover.png")
                    passed("Disabled is inert; enabled hover visibly changes",changed(roi(d,dframe,(512,335,220,28)),roi(d,hover,(512,335,220,28))))
                    # Known authored first/second rows are both initially visible.
                    d.click(95,329)
                    move(d,775,465); pause()
                    before_scroll=d.frame()
                    wheel(d,120,350,-6)
                    move(d,775,465)
                    scrolled=d.changed_region(before_scroll,(28,288,200,105),"04-nonzero-list-scroll",stable=True)
                    scrolled_state=state("04-scroll")
                    if retained(scrolled_state)["rows"]==retained(dark)["rows"]:
                        raise AssertionError("Paint changed, but UIA still reports the initial list viewport")
                    passed("Wheel moves the real list viewport",{"changed_pixels":changed(roi(d,before_scroll,(28,288,200,105)),roi(d,scrolled,(28,288,200,105))),
                                                               "rows_after":retained(scrolled_state)["rows"]})
                    # Select a visible lower row and toggle Ribbon at a real mouse location.
                    d.click(100,332)
                    move(d,775,465)
                    row_state=state("05-selection")
                    if callbacks(row_state)<=callbacks(scrolled_state):
                        raise AssertionError("A real list selection did not reach Delphi")
                    d.click(47,98)
                    move(d,775,465); pin=state("06-pin")
                    if callbacks(pin)!=callbacks(row_state)+1 or "Last event: Tools / ribbon_action" not in labels(pin):
                        raise AssertionError(f"Expected a real Ribbon action, got {labels(pin)}")
                    dark_saved=d.stable_frame((12,56,740,122),"06-dark-state")
                    light=switch(184,"Light / Light (explicit)","07-light",callbacks(pin))
                    light_saved=d.stable_frame((12,56,740,122),"07-light-state")
                    regions={"scene":(4,45,787,372),"ordinary":(18,229,720,173),"ribbon":(17,58,760,116)}
                    differences={k:changed(roi(d,dark_saved,b),roi(d,light_saved,b)) for k,b in regions.items()}
                    if any(n<1500 for n in differences.values()):
                        raise AssertionError(f"Switch did not recolor every declared scene region: {differences}")
                    returned=switch(295,"Dark / Dark (explicit)","08-dark-return",callbacks(light))
                    dark_again=d.stable_frame((12,56,740,122),"08-dark-return")
                    saved_state=retained(pin)
                    if len(saved_state["selected"])!=1 or saved_state["pin"]!="On" or saved_state["flag"]!="On":
                        raise AssertionError(f"No preexisting true interaction state: {saved_state}")
                    if saved_state!=retained(light) or saved_state!=retained(returned):
                        raise AssertionError("UIA list viewport, selection or checked states changed during A/B/A")
                    result["retained_owner_state"]=saved_state
                    for box in ((20,285,454,115),(15,56,765,120),(510,235,236,35)):
                        if roi(d,dark_saved,box)!=roi(d,dark_again,box):
                            raise AssertionError(f"Selection, scroll or Ribbon state changed in roundtrip: ROI {box}")
                    passed("Painted ordinary controls + Ribbon change; selection, scroll and flag survive A/B/A",differences)
                    d.click(556,398) # switch theme inside the next genuine edit callback
                    d.click(132,251); d.key(ng.VK_END); d.text("X")
                    first=state("09-edit-first")
                    if status(first)!="Light / Light (explicit)" or "Last event: Draft / change" not in labels(first):
                        raise AssertionError(f"First edit did not switch in-place: {labels(first)}")
                    d.text("Y")
                    second=state("10-edit-second")
                    edits=[v for v in second if v["role"].endswith(".Edit")]
                    values=[str(v["value"] or v["name"]) for v in edits]
                    if not any("Unsaved draftXY" in v for v in values):
                        raise AssertionError(f"Typing without refocus lost caret/draft on switch: {values}")
                    if callbacks(first)!=callbacks(returned)+2:  # exactly Arm, then Draft change
                        raise AssertionError("First edited character caused extra callbacks during reentrant theme switch")
                    if callbacks(second)!=callbacks(first)+1 or status(second)!=status(first):
                        raise AssertionError("Spurious event or second theme switch during next keystroke")
                    d.save_frame("10-focused-live-draft")
                    passed("Active editor survives a theme switch at the caret and accepts the next key",values)
                    for tag,x,theme in (("11-modal-light",184,"Light / Light (explicit)"),("12-modal-dark",295,"Dark / Dark (explicit)")):
                        previous=state(tag+"-before")
                        if status(previous)!=theme:
                            previous=switch(x,theme,tag+"-set",callbacks(previous))
                        b=d.frame(); d.click(559,350)
                        dlg=d.changed_region(b,(218,162,362,157),tag,stable=True)
                        visible=state(tag+"-shown")
                        if "Theme details" not in labels(visible) and not any("Theme details" in n for n in labels(visible)):
                            raise AssertionError(f"Missing modal accessibility title: {labels(visible)}")
                        proof=dismiss_modal_once(d,client,tag,theme,(218,162,362,157),b,dlg)
                        passed(tag+" opens and dismisses",proof)
                    d.resize(710,450)
                    d.stable_frame((10,52,686,125),"13-resize-narrow")
                    d.resize(925,555)
                    d.stable_frame((10,52,770,125),"14-resize-wide")
                    res=state("14-resize")
                    if not any("Unsaved draftXY" in str(v["value"] or v["name"]) for v in res if v["role"].endswith(".Edit")):
                        raise AssertionError("Resize lost committed owner edit")
                    if retained(res)!=saved_state:
                        raise AssertionError("Focused edit, modal or native resize reset checked/selected/scroll state")
                    if d.hwnd!=result["hwnd"] or result["module"]["pid"]!=d.process.pid:
                        raise AssertionError("The live process/HWND was recreated")
                    prior=callbacks(res); d.click(65,27); end=state("15-system")
                    if callbacks(end)!=prior+1 or not status(end).startswith("System / "):
                        raise AssertionError("System reset failed or emitted unexpected callbacks")
                    passed("Resizes and System reset preserve the owned HWND, process and edited data",
                           {"logical_dip":d.logical_size(),"physical_px":d.client(),"window_dpi":round(d.scale()*96),"status":status(end)})
                    d.close()
                    result["pass"]=True
            finally:
                if old: win.set_dpi(old)
    finally:
        (out/"report.json").write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding="utf-8")
    print("REPORT:",out/"report.json",flush=True)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--exe",required=True,type=Path)
    p.add_argument("--exe-sha",required=True)
    p.add_argument("--dll-sha",required=True)
    p.add_argument("--out",required=True,type=Path)
    p.add_argument("--inspect-only",action="store_true")
    run(p.parse_args())
