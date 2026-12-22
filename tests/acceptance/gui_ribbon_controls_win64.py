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
VK_ESCAPE,VK_RETURN,VK_HOME,VK_END,VK_RIGHT=0x1b,0x0d,0x24,0x23,0x27
VK_PRIOR,VK_NEXT=0x21,0x22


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


def gallery_appearance(desktop,demo,out,trace_path):
    """Use the actual integrated Delphi buttons; do not inject theme FFI state."""
    first=len(trace(trace_path))
    modes=("System","Dark","Light")
    def current(tag):
        rows=ui_observation(desktop,demo,out,"theme-"+tag)
        return {name:choose(rows,name,("Button",)) for name in modes}
    rows=current("initial")
    start=[name for name,control in rows.items() if not control["enabled"]]
    require(start==["System"],f"real policy selector initial state should be System: {start!r}")
    x,y=demo.physical(0,90)
    w,h=demo.physical(demo.logical_size()[0]-2,132)
    region=(0,90,demo.logical_size()[0]-2,132)
    afterward={}
    for i,theme in enumerate(("Dark","Light","Dark","System"),1):
        require(rows[theme]["enabled"] and rows[theme]["focusable"],
                f"cannot reach the actual {theme} policy control")
        click_row(demo,rows[theme])
        frame=demo.stable_frame(region,f"theme-{i}-{theme.lower()}")
        snapshot=frame.region(x,y,w,h)
        rows=current(f"{i}-{theme.lower()}")
        require([name for name,control in rows.items() if not control["enabled"]]==[theme],
                f"real owner did not change the selected {theme} policy")
        afterward[i]=snapshot
    changed=sum(afterward[1][off:off+3]!=afterward[2][off:off+3]
                for off in range(0,len(afterward[1]),3))
    require(changed>w*h//10,"Gallery theme buttons do not repaint the real value-controls Ribbon band")
    require(afterward[1]==afterward[3],"restored Gallery Dark differs at the same UI geometry")
    require(not events(trace_path,first),"appearance buttons echoed a Ribbon command or changed its tab")
    return dict(control_band_pixels_changed=changed,actual_native_buttons=True,
                policies=("System","Dark","Light","Dark","System"),owner_echo=0)


def client_area_animation_allowed():
    # The same read-only SPI used by Rune's Windows reduced-motion preference.
    # No desktop state mutation. Lack of a result is not proof of motion policy.
    u=C.WinDLL("user32",use_last_error=True)
    u.SystemParametersInfoW.argtypes=[W.UINT,W.UINT,C.c_void_p,W.UINT]
    u.SystemParametersInfoW.restype=W.BOOL
    allowed=W.BOOL()
    require(bool(u.SystemParametersInfoW(0x1042,0,C.byref(allowed),0)),
            "cannot read Windows client animation preference")
    return bool(allowed.value)


def progress_pair(demo, rows, allowed):
    bars=[r for r in rows if r["visible"] and r["type"]=="ProgressBar"]
    require(len(bars)==2 and all(not r["focusable"] for r in bars),"progress missing or focusable")
    samples=[dict(uia=r, pixels=progress_roi(demo,r)) for r in bars]
    # Some UIA versions expose a default range even when no current value is
    # asserted. Require exactly one visibly moving track in normal motion
    # mode, or neither when reduced motion was observed, without guessing
    # which bar is busy when UIA omits that distinction.
    require(sum(s["pixels"]["observed_pixel_motion"] for s in samples)==int(allowed),
            f"active Other bar animation contradicts Windows preference: {samples!r}")
    no_numeric=[s for s in samples if s["uia"]["range"] is None]
    if allowed and len(no_numeric)==1:
        require(no_numeric[0]["pixels"]["observed_pixel_motion"],
                "the determinate bar animates while indeterminate does not")
    return samples


def process_idle_interval(demo, still=None):
    # Reuse the runner's process cycle/native time API on its own open process
    # handle. No new polling thread in the app, no new DLL feature, no claim of
    # zero frames from a zero (coarse timer) CPU-time reading.
    from win_driver import F, snap
    demo.check_target()
    first=snap(demo.process)
    time.sleep(.8)
    last=snap(demo.process)
    demo.check_target()
    require(still is None or still(),"owned window state changed during load measurement")
    elapsed=(last["tick"]-first["tick"])/F
    cycles=last["process_cycles"]-first["process_cycles"]
    cpu=last["cpu_100ns"]-first["cpu_100ns"]
    require(elapsed>=.75 and cycles>=0 and cpu>=0,"non-monotonic owned process diagnostic")
    return dict(seconds=round(elapsed,4),cycles=cycles,
                cycles_per_second=round(cycles/elapsed),cpu_ms=round(cpu/10_000,3))


def native_hide_restore(demo, explicit=False):
    # Distinguish taskbar minimize from literally hiding an otherwise
    # unminimized HWND. Both operations are confined to the same test desktop.
    demo.check_target()
    u=C.WinDLL("user32",use_last_error=True)
    u.ShowWindow.argtypes,u.ShowWindow.restype=[W.HWND,C.c_int],W.BOOL
    u.IsIconic.argtypes,u.IsIconic.restype=[W.HWND],W.BOOL
    u.IsWindowVisible.argtypes,u.IsWindowVisible.restype=[W.HWND],W.BOOL
    if explicit:
        u.ShowWindow(demo.hwnd,0)  # SW_HIDE
        quiet=lambda: not u.IsWindowVisible(demo.hwnd) and not u.IsIconic(demo.hwnd)
    else:
        u.ShowWindow(demo.hwnd,7)  # SW_SHOWMINNOACTIVE
        quiet=lambda: bool(u.IsIconic(demo.hwnd))
    state="hidden" if explicit else "minimized"
    try:
        ng.await_observed(f"owned HWND is truly {state}",quiet,4)
        # Exclude transition work before comparing two adjacent steady windows.
        time.sleep(.45)
        diagnostic=[process_idle_interval(demo,quiet) for _ in range(2)]
    finally:
        demo.check_target()
        u.ShowWindow(demo.hwnd,8 if explicit else 9)  # SW_SHOWNA / SW_RESTORE
    ng.await_observed("owned HWND is truly restored",
                      lambda: bool(u.IsWindowVisible(demo.hwnd)) and not u.IsIconic(demo.hwnd),4)
    return dict(native_state=state,restored=True,settle_seconds=.45,process=diagnostic)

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
                passive=[choose(rows,name,("Text",))
                         for name in ("Label 1","Label 2","Label 3","This is a multi-line label")]
                require(all(not label["focusable"] for label in passive),
                        "passive Label became keyboard focusable")
                label=passive[0]
                result["actual_passive_accessible_labels"]=[r["name"] for r in passive]
                sliders=sorted((r for r in rows if r["visible"] and r["type"]=="Slider"),
                               key=lambda r:(round(r["rect"][0]),round(r["rect"][1])))
                require(len(sliders)==2 and all(r["focusable"] and r["enabled"] for r in sliders),
                        f"missing real interactive sliders: {sliders!r}")
                # Both authored values are distinct; don't rely on left-to-right
                # packing order. Role+optional range values are read-only UIA.
                zero=[r for r in sliders if r["range"] and r["range"]["value"]==0]
                simple=zero[0] if len(zero)==1 else sliders[0]
                zoom=next(r for r in sliders if r is not simple)
                allow_animation=client_area_animation_allowed()
                result["windows_client_area_animation_enabled"]=allow_animation
                result["active_progress_roi"]=progress_pair(demo,rows,allow_animation)
                result["visible_active_process"]=process_idle_interval(demo)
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
                # End/Home reach exact boundaries; PageUp/Down differ from one tick.
                for code,wanted,name in ((VK_END,100,"End"),(VK_HOME,0,"Home"),(VK_RIGHT,1,"Right"),
                                         (VK_PRIOR,11,"PageUp"),(VK_NEXT,1,"PageDown")):
                    first=len(trace(trace_path)); demo.key(code)
                    row=commit(trace_path,first,NORMAL)
                    require(row["value"]==wanted,f"{name} produced {row['value']}, expected {wanted}")
                    result["keyboard_"+name]=row

                # Verify accessible action names and physical placement,
                # not just an anonymous button near the current slider.
                rows=ui_observation(desktop,demo,out,"before-zoom")
                zx,zy,zw,zh=zoom["rect"]
                minus=choose(rows,"Decrease Slider",("Button",))
                plus=choose(rows,"Increase Slider",("Button",))
                for b,is_minus in ((minus,True),(plus,False)):
                    x,y,w,h=b["rect"]
                    require(b["enabled"] and b["focusable"]
                            and abs((y+h/2)-(zy+zh/2))<=max(12,zh*.65)
                            and (zx-55<=x+w/2<zx+zw/2 if is_minus else zx+zw/2<x+w/2<=zx+zw+55),
                            f"zoom button not operable beside the owned slider: {b!r}")
                for b,wanted,direction in ((minus,49,"minus"),(plus,50,"plus")):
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
                first=len(trace(trace_path)); demo.key(VK_RETURN)
                keyboard_link=wait_event(trace_path,first,LINK,"ribbon_action")
                require(keyboard_link==href and notepad_pids()==pids,
                        f"Enter did not preserve the same inert owner event: {keyboard_link!r}")
                result["hyperlink_keyboard"]=keyboard_link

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
                if opt.require_theme_buttons:
                    result["native_gallery_appearance"]=gallery_appearance(desktop,demo,out,trace_path)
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
                # Matched test desktop, HWND geometry, slot values and styles.
                # Only this progress loop is armed in the later pass.
                result["minimized_no_motion"]=native_hide_restore(demo)
                demo.stable_frame(static_box(demo),"02a-other-steady-restored")
                result["explicit_hide_no_motion"]=native_hide_restore(demo,explicit=True)
                demo.stable_frame(static_box(demo),"02b-other-steady-unhidden")
                restored=ui_observation(desktop,demo,out,"restored")
                first=len(trace(trace_path)); click_row(demo,choose(restored,"Buttons",("TabItem","Button")))
                wait_event(trace_path,first,BUTTONS,"ribbon_select_tab")
                demo.stable_frame(static_box(demo),"05-other-inactive")
                inactive=ui_observation(desktop,demo,out,"inactive")
                require(not any(r["visible"] and r["type"] in ("Slider","ProgressBar") for r in inactive),
                        "Other contributions are still visible while the Buttons tab is active")
                result["inactive_progress_process"]=process_idle_interval(demo)
                first=len(trace(trace_path)); click_row(demo,choose(inactive,"Other",("TabItem","Button")))
                wait_event(trace_path,first,OTHER,"ribbon_select_tab")
                demo.stable_frame(static_box(demo),"06-other-before-hide")
                other_again=ui_observation(desktop,demo,out,"other-again")
                first=len(trace(trace_path)); click_row(demo,choose(other_again,"Show Progress 2",("Button",)))
                require(wait_event(trace_path,first,BUSY,"progress_update")["indeterminate"] is True,
                        "fixture did not put real progress into indeterminate mode before hiding")
                result["inactive_other_hides_typed_controls"]=True
                result["minimized"]=native_hide_restore(demo)
                demo.stable_frame(static_box(demo),"07-other-after-minimize")
                result["explicit_hide"]=native_hide_restore(demo,explicit=True)
                demo.stable_frame(static_box(demo),"08-other-after-hide")
                final_rows=ui_observation(desktop,demo,out,"after-window-restore")
                result["restored_progress_roi"]=progress_pair(demo,final_rows,allow_animation)
                result["wide_roles"]={"sliders":len(sliders),"progress":len(result["active_progress_roi"]),
                                      "label":label,"hyperlink":link}
                demo.close()
        finally:
            if startup:
                win.set_dpi(startup)
    compare={}
    for mode in ("minimized","explicit_hide"):
        baseline=max(w["cycles_per_second"] for w in result[mode+"_no_motion"]["process"])
        busy=min(w["cycles_per_second"] for w in result[mode]["process"])
        # Avoid promoting coarse CPU time or a single transition to a frame
        # count. Flag only strong sustained excess in *both* post-settle windows.
        limit=max(baseline+10_000_000,baseline*3)
        compare[mode]=dict(max_static_cycles_per_sec=baseline,min_busy_cycles_per_sec=busy,
                           sustained_excess=busy>limit)
    result["hidden_process_comparison"]=compare
    result["ok"]=not any(v["sustained_excess"] for v in compare.values())
    result["note"]="Native input, inactive tab, explicit hide/minimize, and physical progress ROI. Matched owned process cycles can flag sustained excess, not count OS frames; require the separate renderer lifecycle/reduced-motion gate."
    (out/"report.json").write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding="utf-8")
    require(result["ok"],f"sustained hidden process activity with indeterminate progress: {compare!r}")
    print("PASS real Win64 Wave-1 controls: passive semantics, cancel, keyboard/zoom, inert hyperlink, progress and resize")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("gallery","bridge","samples-dir","out"):
        p.add_argument("--"+name,type=Path,required=True)
    p.add_argument("--exe-sha256",required=True)
    p.add_argument("--bridge-sha256",required=True)
    p.add_argument("--expect-dpi",type=int)
    p.add_argument("--require-theme-buttons",action="store_true",
                   help="require the merged Gallery's real System/Light/Dark controls")
    run(p.parse_args())
