"""Native Win64 Wave 1 acceptance on an isolated, never activated desktop.

Uses the installed Delphi Ribbon gallery trace and Rune's actual HWND message
pipeline. UI Automation only discovers owned-window geometry and semantics;
none of its data-changing methods are used. No physical input or shell action.
"""
from __future__ import annotations

import argparse
import base64
import csv
import ctypes as C
from ctypes import wintypes as W
import json
import os
from pathlib import Path
import subprocess
import time

import native_gui_probe as ng
from isolated_win32 import TestDesktop
from verify_mfc_ribbon_pascal import require, sha


TITLE="Ribbon Gallery - Delphi / Rune"
OTHER="mfc_c6"
BUTTONS="mfc_c1"
NORMAL=OTHER+"_p4_e2"
ZOOM=OTHER+"_p4_e5"
LINK=OTHER+"_p3_e3"
PROGRESS=OTHER+"_p5_e2"
BUSY=OTHER+"_p5_e6"
VK_ESCAPE,VK_F10,VK_HOME,VK_END,VK_RIGHT=0x1b,0x79,0x24,0x23,0x27


def ps_quote(s):
    return "'" + str(s).replace("'","''") + "'"


def trace(path):
    if not path.exists():
        return []
    lines=path.read_bytes().split(b"\n")[:-1]
    result=[]
    for line in lines:
        text=line.decode("utf-8").rstrip("\r")
        if text.startswith(("RibbonEvent: ","RibbonOwner: ")):
            result.append(json.loads(text.split(": ",1)[1]))
    return result


def events(path,index=0,ident=None,kind=None):
    return [row for row in trace(path)[index:]
            if (ident is None or row.get("id")==ident) and (kind is None or row.get("event")==kind)]


def wait_event(path,index,ident,kind):
    return ng.await_observed(f"{kind} for {ident}",lambda: next(iter(events(path,index,ident,kind)),None),5)


def verify_owned_module_after_launch(demo, dll):
    # Reuse the repository's existing Win32 module enumerator; hashing only
    # what the process actually loaded avoids trusting an environment override.
    import sys
    root=Path(__file__).resolve().parents[2]
    sys.path.insert(0,str(root/"benchmarks"/"rune-compare"))
    from win_driver import get_modules
    mods=[m for m in get_modules(demo.process) if m.name.lower()=="rune_bridge.dll"]
    require(len(mods)==1 and mods[0].samefile(dll),f"gallery loaded another bridge: {mods!r}")
    return mods[0].resolve()


def ui_observation(desktop,demo,out,tag):
    """Call UIA in the same inactive desktop, scope only to the fixture PID/HWND."""
    demo.check_target()
    target=out/f"{tag}-uia.json"
    ps=Path(os.environ["WINDIR"])/"System32"/"WindowsPowerShell"/"v1.0"/"powershell.exe"
    code=("$ErrorActionPreference='Stop';"
          "Add-Type -AssemblyName UIAutomationClient;"
          "Add-Type -AssemblyName UIAutomationTypes;"
          f"$a=[System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]{demo.hwnd});"
          f"if($null -eq $a -or $a.Current.ProcessId -ne {demo.process.pid}){{throw 'UIA owner mismatch'}};"
          r"""
$all=$a.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
$rows=@(foreach($e in $all) {
  try {
    $q=$e.Current
    $t=$q.ControlType.ProgrammaticName
    if($t -notmatch '\.(Slider|ProgressBar|Text|Hyperlink|Button|MenuItem|TabItem|Group|Edit)$'){continue}
    $r=$q.BoundingRectangle
    if($r.IsEmpty -or [double]::IsInfinity($r.X) -or [double]::IsInfinity($r.Width)){continue}
    $range=$null
    if($e.TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern,[ref]$range)) {
      $m=$range.Current
      $rr=@{value=$m.Value;min=$m.Minimum;max=$m.Maximum;readonly=$m.IsReadOnly}
    }else{$rr=$null}
    @{name=$q.Name;type=$t.Substring(12);visible=(-not $q.IsOffscreen);focusable=$q.IsKeyboardFocusable;
      enabled=$q.IsEnabled;focus=$q.HasKeyboardFocus;rect=@($r.X,$r.Y,$r.Width,$r.Height);range=$rr}
  } catch [System.Windows.Automation.ElementNotAvailableException] {continue}
})
"""+f"$rows | ConvertTo-Json -AsArray -Depth 7 -Compress | Set-Content -LiteralPath {ps_quote(target)} -Encoding UTF8")
    # Windows PowerShell 5.1 lacks ConvertTo-Json -AsArray; -InputObject
    # retains an array, even if the UIA tree has only one relevant result.
    code=code.replace("$rows | ConvertTo-Json -AsArray","ConvertTo-Json -InputObject $rows")
    encoded=base64.b64encode(code.encode("utf-16-le")).decode("ascii")
    child=desktop.spawn(ps,["-NoLogo","-NoProfile","-NonInteractive","-EncodedCommand",encoded],out)
    try:
        require(child.wait(timeout=12)==0 and target.is_file(),f"owned UIA helper failed: {tag}")
        return json.loads(target.read_text(encoding="utf-8-sig"))
    finally:
        if child.poll() is None: child.kill()
        child.close()


def client_at(demo, row, fraction=.5):
    x,y,w,h=row["rect"]
    pt=W.POINT(round(x+fraction*w),round(y+h*.5))
    u=C.WinDLL("user32",use_last_error=True)
    u.ScreenToClient.argtypes,u.ScreenToClient.restype=[W.HWND,C.POINTER(W.POINT)],W.BOOL
    require(bool(u.ScreenToClient(demo.hwnd,C.byref(pt))),"cannot map own-window accessibility position")
    scale=demo.scale()
    actual_w,actual_h=demo.client()
    require(0<=pt.x<actual_w and 0<=pt.y<actual_h,f"UIA point outside owned gallery: {row!r}")
    return round(pt.x/scale),round(pt.y/scale)


def choose(rows,name,types):
    matches=[r for r in rows if r["visible"] and r["type"] in types and r["name"]==name]
    require(len(matches)==1,f"expected exactly one visible {name!r} ({types}): {matches!r}")
    return matches[0]


def click_row(demo,row):
    demo.click(*client_at(demo,row))


def drag_start(demo,row,a,b):
    x,y=demo.physical(*client_at(demo,row,a))
    latest=demo.physical(*client_at(demo,row,b))
    pos=ng.pack_pt(x,y)
    demo.post(ng.WM_MOUSEMOVE,0,pos)
    time.sleep(.045)
    demo.post(ng.WM_LBUTTONDOWN,1,pos)
    time.sleep(.055)
    demo.post(ng.WM_MOUSEMOVE,1,ng.pack_pt(*latest))
    return latest


def notepad_pids():
    # Intrusiveness check: only the process name and PID, no windows or file IO.
    p=subprocess.run(["tasklist.exe","/FI","IMAGENAME eq notepad.exe","/FO","CSV","/NH"],
                     capture_output=True,text=True,errors="replace",check=True,timeout=5,
                     creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))
    return {int(row[1]) for row in csv.reader(p.stdout.splitlines())
            if len(row)>1 and row[0].lower()=="notepad.exe" and row[1].isdigit()}


def commit(path,first,ident):
    row=wait_event(path,first,ident,"ribbon_change")
    # Catch duplicate releases or a presenter echo, not just first success.
    time.sleep(.18)
    require(events(path,first,ident,"ribbon_change")==[row],f"duplicate slider commit {ident}")
    require(row["phase"]=="commit" and row["callback"]=="MfcCommand" and isinstance(row["value"],int)
            and row["snapshot_value"]==row["value"] and row["snapshot_revision"]==row["revision"],
            f"commit published after callback or lost typed state: {row!r}")
    return row


def static_box(demo):
    # Captures save the whole real HWND but only wait for the tab band.
    # An indeterminate progress bar is expected to keep painting elsewhere.
    return (0,90,demo.logical_size()[0]-2,25)


def progress_roi(demo,bar):
    x,y,w,h=bar["rect"]
    ul=W.POINT(round(x+w*.1),round(y+h*.28))
    br=W.POINT(round(x+w*.9),round(y+h*.72))
    u=C.WinDLL("user32",use_last_error=True)
    u.ScreenToClient.argtypes,u.ScreenToClient.restype=[W.HWND,C.POINTER(W.POINT)],W.BOOL
    require(bool(u.ScreenToClient(demo.hwnd,C.byref(ul))) and bool(u.ScreenToClient(demo.hwnd,C.byref(br))),
            "cannot identify the progress ROI in client pixels")
    width,height=demo.client()
    require(0<=ul.x<br.x<=width and 0<=ul.y<br.y<=height,"progress ROI is not visible in the owned window")
    roi=(ul.x,ul.y,br.x-ul.x,br.y-ul.y)
    hashes=[]
    for delay in (0,.16,.22,.21):
        if delay: time.sleep(delay)
        hashes.append(sha(demo.frame().region(*roi)))
    return dict(client_pixels=roi, samples=hashes, observed_pixel_motion=len(set(hashes))>1)


def native_hide_restore(demo):
    # This verifies actual window lifecycle on the inactive test desktop.
    # Without renderer telemetry a minimized window cannot prove zero wakes.
    demo.check_target()
    u=C.WinDLL("user32",use_last_error=True)
    u.ShowWindow.argtypes,u.ShowWindow.restype=[W.HWND,C.c_int],W.BOOL
    u.IsIconic.argtypes,u.IsIconic.restype=[W.HWND],W.BOOL
    u.ShowWindow(demo.hwnd,7)  # SW_SHOWMINNOACTIVE, no desktop takeover.
    ng.await_observed("owned HWND is truly minimized",lambda: bool(u.IsIconic(demo.hwnd)),4)
    start=time.monotonic()
    time.sleep(.65)
    still_hidden=bool(u.IsIconic(demo.hwnd))
    # SW_RESTORE is confined to the same nonactive, task-owned desktop.
    demo.check_target()
    u.ShowWindow(demo.hwnd,9)
    ng.await_observed("owned HWND is truly restored",lambda: not u.IsIconic(demo.hwnd),4)
    require(still_hidden,"owned HWND did not stay minimized for the hidden interval")
    return dict(minimized=True,restored=True,hidden_seconds_lower_bound=.65,
                observed_round_trip_seconds=round(time.monotonic()-start,3))


def run(opt):
    exe=opt.gallery.resolve(strict=True)
    dll=opt.bridge.resolve(strict=True)
    samples=opt.samples_dir.resolve(strict=True)
    out=opt.out.resolve()
    out.mkdir(parents=False,exist_ok=False)
    exe_sha,dll_sha=sha(exe.read_bytes()),sha(dll.read_bytes())
    require(exe_sha==opt.exe_sha256.lower() and dll_sha==opt.bridge_sha256.lower(),"wrong exact gallery or bridge SHA")
    trace_path=out/"window"/"events.txt"
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(dll)
    result=dict(exe_sha256=exe_sha,bridge_sha256=dll_sha,no_physical_input=True)
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop)
        startup=win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win,exe,TITLE,out/"window",
                         ["--samples-dir",str(samples),"--sample","mfc-gadgets","--trace",str(trace_path)]) as demo:
                demo.start()
                ng.await_observed("real RibbonGadgets mounted",lambda: trace_path.is_file()
                                  and b"Opened: RibbonGadgets" in trace_path.read_bytes(),6)
                result["actual_loaded_bridge"]=str(verify_owned_module_after_launch(demo,dll))
                actual_dpi=round(demo.scale()*96)
                if opt.expect_dpi:
                    require(actual_dpi==opt.expect_dpi,f"wanted {opt.expect_dpi} DPI, got {actual_dpi}")
                result["actual_window_dpi"]=actual_dpi
                initial=ui_observation(desktop,demo,out,"initial")
                other=choose(initial,"Other",("TabItem","Button"))
                first=len(trace(trace_path)); click_row(demo,other)
                wait_event(trace_path,first,OTHER,"ribbon_select_tab")
                demo.stable_frame(static_box(demo),"01-other-wide")

                rows=ui_observation(desktop,demo,out,"wide")
                label=choose(rows,"Label 1",("Text",))
                require(not label["focusable"],"passive Label became keyboard focusable")
                sliders=sorted((r for r in rows if r["visible"] and r["type"]=="Slider"),
                               key=lambda r:(round(r["rect"][0]),round(r["rect"][1])))
                require(len(sliders)==2 and all(r["focusable"] and r["enabled"] for r in sliders),
                        f"missing real interactive sliders: {sliders!r}")
                # Both authored values are distinct; don't rely on left-to-right
                # packing order. Role+optional range values are read-only UIA.
                zero=[r for r in sliders if r["range"] and r["range"]["value"]==0]
                simple=zero[0] if len(zero)==1 else sliders[0]
                zoom=next(r for r in sliders if r is not simple)
                bars=[r for r in rows if r["visible"] and r["type"]=="ProgressBar"]
                require(len(bars)==2 and all(not r["focusable"] for r in bars),"progress missing or focusable")
                unspecified=[r for r in bars if r["range"] is None]
                if len(unspecified)==1:
                    result["indeterminate_roi"]=progress_roi(demo,unspecified[0])
                else:
                    # An adapter may expose an indeterminate bar's range via
                    # UIA despite no current value. Record both physically.
                    result["progress_rois"]=[progress_roi(demo,r) for r in bars]
                link=choose(rows,"Launch Notepad",("Hyperlink",))
                require(link["focusable"] and link["enabled"],"hyperlink not a real keyboard-focusable control")

                # Cancel an actual captured user drag: previews are transient,
                # repeated samples coalesce, even a subsequent release cannot commit.
                first=len(trace(trace_path))
                xy=drag_start(demo,simple,.22,.71)
                preview=wait_event(trace_path,first,NORMAL,"ribbon_preview")
                require(preview["phase"]=="preview" and preview["callback"]=="MfcPreview" and preview["snapshot_value"]==0
                        and preview["snapshot_revision"]==preview["revision"],f"preview mutated owner state {preview!r}")
                time.sleep(.11)
                prior=events(trace_path,first,NORMAL,"ribbon_preview")
                for _ in range(3): demo.post(ng.WM_MOUSEMOVE,1,ng.pack_pt(*xy))
                time.sleep(.17)
                require(events(trace_path,first,NORMAL,"ribbon_preview")==prior,"same snapped position emitted again")
                demo.key(VK_ESCAPE)
                demo.post(ng.WM_LBUTTONUP,0,ng.pack_pt(*xy))
                time.sleep(.19)
                require(not events(trace_path,first,NORMAL,"ribbon_change"),"Escape drag committed")
                result["cancel_previews"]=prior

                first=len(trace(trace_path))
                xy=drag_start(demo,simple,.31,.64)
                draft=wait_event(trace_path,first,NORMAL,"ribbon_preview")
                require(draft["snapshot_value"]==0,"cancelled draft leaked into the next gesture")
                demo.post(ng.WM_LBUTTONUP,0,ng.pack_pt(*xy))
                accepted=commit(trace_path,first,NORMAL)
                require(accepted["revision"]==draft["revision"]+1,"drag revision differs from one commit")
                result["accepted_drag"]=accepted

                # A captured slider retains keyboard focus on its real HWND:
                # actual native End/Home reach exact boundaries; Right leaves min.
                for code,wanted,name in ((VK_END,100,"End"),(VK_HOME,0,"Home"),(VK_RIGHT,1,"Right")):
                    first=len(trace(trace_path)); demo.key(code)
                    row=commit(trace_path,first,NORMAL)
                    require(row["value"]==wanted,f"{name} produced {row['value']}, expected {wanted}")
                    result["keyboard_"+name]=row

                # Locate +/- around the actual UIA slider, not by screenshot
                # pixel guesses. The surrounding group has no other buttons.
                rows=ui_observation(desktop,demo,out,"before-zoom")
                zx,zy,zw,zh=zoom["rect"]
                near=[]
                for b in rows:
                    x,y,w,h=b["rect"]
                    if (b["visible"] and b["type"]=="Button" and abs((y+h/2)-(zy+zh/2))<=max(12,zh*.65)
                            and zx-55<=x+w/2<=zx+zw+55):
                        near.append(b)
                left=[b for b in near if b["rect"][0]+b["rect"][2]/2<zx+zw/2]
                right=[b for b in near if b["rect"][0]+b["rect"][2]/2>=zx+zw/2]
                require(len(left)==len(right)==1,f"zoom +/- not individually accessible around the owned slider: {near!r}")
                for b,wanted,direction in ((left[0],49,"minus"),(right[0],50,"plus")):
                    first=len(trace(trace_path)); click_row(demo,b)
                    row=commit(trace_path,first,ZOOM)
                    require(row["value"]==wanted,f"zoom {direction} committed {row['value']}, expected {wanted}")
                    result["zoom_"+direction]=row

                first=len(trace(trace_path)); pids=notepad_pids()
                click_row(demo,link)
                href=wait_event(trace_path,first,LINK,"ribbon_action")
                require(href["href"]=="notepad" and href["value"] is None and href["phase"] is None,
                        f"owner lost inert hyperlink metadata: {href!r}")
                require(notepad_pids()==pids,"fixture unexpectedly started another Notepad process")
                result["hyperlink"]=href

                for name,ident,wanted in (("Show Progress 1",PROGRESS,{"value":10,"indeterminate":False}),
                                         ("Show Progress 2",BUSY,{"indeterminate":False})):
                    first=len(trace(trace_path)); button=choose(rows,name,("Button",))
                    click_row(demo,button)
                    changed=wait_event(trace_path,first,ident,"progress_update")
                    require(all(changed[k]==v for k,v in wanted.items()),
                            f"owner progress metadata after {name}: {changed!r}")
                    require(not events(trace_path,first,ident,"ribbon_change"),"progress owner update echoed as user input")
                    result[f"progress/{ident}"]=changed
                demo.stable_frame(static_box(demo),"02-other-wide-after")
                demo.resize(520,510)
                demo.stable_frame(static_box(demo),"03-other-narrow")
                crowded=ui_observation(desktop,demo,out,"narrow")
                shown=[r for r in crowded if r["visible"] and r["type"]=="Slider"]
                if not shown:
                    collapsed=choose(crowded,"Sliders",("Button","MenuItem"))
                    click_row(demo,collapsed)
                    popup=ui_observation(desktop,demo,out,"narrow-sliders-menu")
                    require(any(r["visible"] and r["type"]=="Slider" for r in popup),
                            "narrow group preserved a label but no reachable slider")
                    demo.key(VK_ESCAPE)
                demo.resize(1080,510)
                demo.stable_frame(static_box(demo),"04-other-restored")
                restored=ui_observation(desktop,demo,out,"restored")
                first=len(trace(trace_path)); click_row(demo,choose(restored,"Buttons",("TabItem","Button")))
                wait_event(trace_path,first,BUTTONS,"ribbon_select_tab")
                demo.stable_frame(static_box(demo),"05-other-inactive")
                inactive=ui_observation(desktop,demo,out,"inactive")
                require(not any(r["visible"] and r["type"] in ("Slider","ProgressBar") for r in inactive),
                        "Other contributions are still visible while the Buttons tab is active")
                first=len(trace(trace_path)); click_row(demo,choose(inactive,"Other",("TabItem","Button")))
                wait_event(trace_path,first,OTHER,"ribbon_select_tab")
                demo.stable_frame(static_box(demo),"06-other-before-hide")
                other_again=ui_observation(desktop,demo,out,"other-again")
                first=len(trace(trace_path)); click_row(demo,choose(other_again,"Show Progress 2",("Button",)))
                require(wait_event(trace_path,first,BUSY,"progress_update")["indeterminate"] is True,
                        "fixture did not put real progress into indeterminate mode before hiding")
                result["inactive_other_hides_typed_controls"]=True
                result["window_visibility"]=native_hide_restore(demo)
                demo.stable_frame(static_box(demo),"07-other-after-restore")
                result["wide_roles"]={"sliders":len(sliders),"progress":len(bars),"label":label,"hyperlink":link}
                demo.close()
        finally:
            if startup:
                win.set_dpi(startup)
    result["ok"]=True
    result["note"]="Actual native input, inactive tab/minimized HWND and physical progress ROI. Static pixels or a minimized window alone do not prove zero animation wakes; require the separate renderer lifecycle/reduced-motion test."
    (out/"report.json").write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding="utf-8")
    print("PASS real Win64 Wave-1 controls: passive semantics, cancel, keyboard/zoom, inert hyperlink, progress and resize")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("gallery","bridge","samples-dir","out"):
        p.add_argument("--"+name,type=Path,required=True)
    p.add_argument("--exe-sha256",required=True)
    p.add_argument("--bridge-sha256",required=True)
    p.add_argument("--expect-dpi",type=int)
    run(p.parse_args())
