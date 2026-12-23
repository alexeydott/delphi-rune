"""Live VCL/Rune acceptance. A new owned, foreground window; real pointer/keys and WGC.
Build with AutopilotBridgePath set to the local Autopilot bridge source. Use
--operator-approved on an idle visible desktop. No clipboard access or monitor capture.
The WGC helper is built from benchmarks/rune-animation/window_capture.cpp.
"""
from __future__ import annotations

import argparse
import asyncio
import ctypes as C
from ctypes import wintypes as W
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "benchmarks/rune-animation"), str(ROOT / "benchmarks/rune-compare")]
import win_driver as wd
from isolated_win32 import api, check_os
from run_animation import make_target
from visible_witness import WindowPixels

U = wd.U
C2S = wd.cts
fg = api(U, "GetForegroundWindow", W.HWND)
hit_at = api(U, "WindowFromPoint", W.HWND, W.POINT)
parent = api(U, "GetParent", W.HWND, W.HWND)
pos = api(U, "GetCursorPos", W.BOOL, C.POINTER(W.POINT))
move = api(U, "SetCursorPos", W.BOOL, C.c_int, C.c_int)
msg = api(U, "SendMessageW", C.c_ssize_t, W.HWND, W.UINT, W.WPARAM, W.LPARAM)
show = api(U, "ShowWindow", W.BOOL, W.HWND, C.c_int)
new_pos = api(U, "SetWindowPos", W.BOOL, W.HWND, W.HWND, C.c_int, C.c_int, C.c_int, C.c_int, W.UINT)
is_iconic = api(U, "IsIconic", W.BOOL, W.HWND)
is_enabled = api(U, "IsWindowEnabled", W.BOOL, W.HWND)


class Mouse(C.Structure):
    _fields_ = [("dx", W.LONG), ("dy", W.LONG), ("data", W.DWORD), ("flags", W.DWORD),
                ("time", W.DWORD), ("extra", C.c_size_t)]


class Key(C.Structure):
    _fields_ = [("vk", W.WORD), ("scan", W.WORD), ("flags", W.DWORD),
                ("time", W.DWORD), ("extra", C.c_size_t)]


class Data(C.Union):
    _fields_ = [("mouse", Mouse), ("key", Key)]


class Input(C.Structure):
    _fields_ = [("kind", W.DWORD), ("data", Data)]


class Gui(C.Structure):
    _fields_ = [("cb", W.DWORD), ("flags", W.DWORD)] + [
        (name, W.HWND) for name in ("active", "focus", "capture", "menu", "move", "caret")
    ] + [("caret_rect", W.RECT)]


send = api(U, "SendInput", W.UINT, W.UINT, C.POINTER(Input), C.c_int)
gui = api(U, "GetGUIThreadInfo", W.BOOL, W.DWORD, C.POINTER(Gui))


def require(value, why):
    if not value:
        raise RuntimeError(why)
    return value


def until(label, observation, seconds=5):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        value = observation()
        if value:
            return value
        time.sleep(.035)
    raise TimeoutError(label)


def cursor():
    p = W.POINT()
    check_os(pos(C.byref(p)), "cursor position")
    return p.x, p.y


def native_text(hwnd):
    buf = C.create_unicode_buffer(1024)
    msg(hwnd, 13, len(buf), C.addressof(buf))  # WM_GETTEXT; OS marshals this system message.
    return buf.value


def size(hwnd, target):
    r = W.RECT()
    check_os(target.win.get_client(hwnd, C.byref(r)), "client rectangle")
    return r.right, r.bottom


def children(t):
    out = {}
    enum = api(U, "EnumChildWindows", W.BOOL, W.HWND, t.win.visit, W.LPARAM)

    @t.win.visit
    def see(h, _):
        b = C.create_unicode_buffer(256)
        t.win.get_class(h, b, len(b))
        if t.win.owner(h) == t.p.pid:
            key = (b.value, native_text(h) if b.value == "TButton" else "")
            out[key] = h
        return True

    enum(t.h, see, 0)
    return out


class Physical:
    """Never target a window just because it is foreground. Check owner and hit on every action."""
    def __init__(self, t):
        self.t = t
        self.original = cursor()
        self.last = None

    def guard(self):
        self.t.check()
        require(self.t.focused(), "Fixture lost foreground; input aborted")
        if self.last:
            require(self.last == cursor(), "Pointer moved independently; input aborted")

    def focus(self):
        i = Gui(C.sizeof(Gui))
        check_os(gui(self.t.win.pid(self.t.h, None), C.byref(i)), "GetGUIThreadInfo")
        return i.focus

    def batch(self, events):
        self.guard()
        packets = (Input * len(events))(*events)
        require(send(len(packets), packets, C.sizeof(Input)) == len(events), "SendInput rejected")

    def click(self, hwnd, x=None, y=None, *, allowed_hits=None):
        self.guard()
        width, height = size(hwnd, self.t)
        q = W.POINT(width//2 if x is None else round(x*self.t.dpi/96),
                    height//2 if y is None else round(y*self.t.dpi/96))
        require(0 <= q.x < width and 0 <= q.y < height, "Point outside owned client")
        check_os(C2S(hwnd, C.byref(q)), "owned client->screen")
        allowed={hwnd} if allowed_hits is None else set(allowed_hits)
        require(all(self.t.win.owner(h)==self.t.p.pid for h in allowed) and hit_at(q) in allowed, "Owned point occluded")
        check_os(move(q.x, q.y), "SetCursorPos")
        self.last = q.x, q.y
        time.sleep(.06)
        require(hit_at(q) in allowed and self.last == cursor(), "Target changed")
        self.batch([Input(0, Data(mouse=Mouse(flags=2))), Input(0, Data(mouse=Mouse(flags=4)))])
        time.sleep(.07)

    def press(self, vk, modifier=None):
        seq = []
        modifiers=() if modifier is None else ((modifier,) if isinstance(modifier,int) else modifier)
        seq.extend((v,0) for v in modifiers)
        seq.extend([(vk, 0), (vk, 2)])
        seq.extend((v,2) for v in reversed(modifiers))
        self.batch([Input(1, Data(key=Key(vk=v, flags=f))) for v, f in seq])
        time.sleep(.06)

    def unicode(self, text, native):
        require(self.focus() == native, "Unicode input not addressed to the owned editor")
        units = text.encode("utf-16-le")
        self.batch([Input(1, Data(key=Key(scan=int.from_bytes(units[i:i+2], "little"), flags=f)))
                    for i in range(0, len(units), 2) for f in (4, 6)])
        time.sleep(.15)

    def restore(self):
        if self.last and cursor() == self.last:
            move(*self.original)


def activate_owned(t):
    """An ordinary first click into a verified, unobscured NEW fixture, not a focus-lock bypass."""
    if t.focused():return
    # VCL makes early Form.Show visible before its first real DWM frame/activation.
    time.sleep(1)
    if t.focused() or (t.ask_foreground() and t.focused()):return
    # Do not attach to another app's input queue, alter system focus settings,
    # force a topmost window, or synthesize an Alt key for an unrelated app.
    check_os(new_pos(t.h,0,0,0,0,0,0x0010|0x0001|0x0002|0x0040),"show own window")
    time.sleep(.15)
    own=children(t)
    def unobscured():
        for key in (("TEdit",""),("TMemo","")):
            h=own.get(key)
            if not h or t.win.owner(h)!=t.p.pid: continue
            w,hg=size(h,t)
            for fx in (.1,.5,.9):
                for fy in (.35,.8):
                    pt=W.POINT(round(w*fx),round(hg*fy));check_os(C2S(h,C.byref(pt)),"activation coordinate")
                    if hit_at(pt)==h:return h,pt
        # If only the caption is exposed, use a genuine title-bar click, never a button or another app.
        w,hg=size(t.h,t)
        for fx in (.18,.4,.61):
            pt=W.POINT(round(w*fx),-round(12*t.dpi/96));check_os(C2S(t.h,C.byref(pt)),"caption coordinate")
            if hit_at(pt)==t.h and msg(t.h,0x84,0,((pt.y&65535)<<16)|(pt.x&65535))==2:return t.h,pt
        return None
    exposed=unobscured()
    if not exposed:
        # Move only this disposable, newly launched non-topmost form inside its work area.
        work=W.RECT();outer=W.RECT()
        spi=api(U,"SystemParametersInfoW",W.BOOL,W.UINT,W.UINT,C.c_void_p,W.UINT)
        check_os(spi(0x30,0,C.byref(work),0),"desktop work area")
        check_os(t.win.get_outer(t.h,C.byref(outer)),"owned window bounds")
        xs=[work.left+8,max(work.left+8,work.right-(outer.right-outer.left)-8)]
        ys=[work.top+8,max(work.top+8,work.bottom-(outer.bottom-outer.top)-8)]
        for x,y in ((xs[0],ys[0]),(xs[-1],ys[0]),(xs[0],ys[-1]),(xs[-1],ys[-1])):
            check_os(new_pos(t.h,0,x,y,0,0,0x0001|0x0010|0x0040),"position our fixture without activating")
            time.sleep(.3)
            if t.focused():return
            exposed=unobscured()
            if exposed:break
    require(exposed,"all tested positions of the test edit, memo and caption are obscured; no input sent")
    receiver,point=exposed
    original=cursor()
    try:
        check_os(move(point.x,point.y),"activation pointer")
        require(hit_at(point)==receiver and cursor()==(point.x,point.y),"activation target changed")
        packets=(Input*2)(Input(0,Data(mouse=Mouse(flags=2))),Input(0,Data(mouse=Mouse(flags=4))))
        require(send(2,packets,C.sizeof(Input))==2,"activation click rejected")
        until("native activation click did not gain foreground",t.focused)
    finally:
        if cursor()==(point.x,point.y):move(*original)


async def trial(a, t, observer, out, receipt):
    from mcp import ClientSession, StdioServerParameters
    from mcp.client.stdio import stdio_client
    from PIL import Image, ImageChops

    physical = Physical(t)
    child = until("all native controls", lambda: children(t) if len(children(t)) >= 8 else None)
    island = child["TRuneVclHost", ""]
    edit, memo = child["TEdit", ""], child["TMemo", ""]
    check, lst = child["TCheckBox", ""], child["TListBox", ""]
    recreate = child["TButton", "Recreate surface"]
    own = lambda: [h for h, _ in t.win.windows(t.p.pid)]
    require(own() == [t.h], "unexpected nonempty visible top-level window")
    threads = [t.win.pid(w, None) for w in (t.h, island, edit, memo, check, lst, recreate)]
    require(len(set(threads)) == 1, "controls not owned by one GUI thread")
    receipt["top_level"] = [hex(h) for h in own()]
    receipt["native_direct_children"] = [str(k) for k,h in child.items() if parent(h)==t.h]
    ribbon_parent=child["TPanel",""]
    require(parent(island)==ribbon_parent and parent(ribbon_parent)==t.h,"Rune island has no real intermediate parent")
    receipt["surface_parent_chain"] = [hex(island),hex(ribbon_parent),hex(t.h)]
    receipt["gui_thread"] = threads[0]
    receipt["dpi"], receipt["client"] = t.dpi, t.size()
    receipt["per_monitor_v2"] = t.per_monitor_v2
    require(all(abs(px-round(dip*t.dpi/96))<=3 for px,dip in zip(t.size(),(900,620))),"programmatic VCL client not scaled from authored DIPs")
    from types import SimpleNamespace
    ph=api(wd.K,"OpenProcess",W.HANDLE,W.DWORD,W.BOOL,W.DWORD)(0x0410,False,t.p.pid)
    check_os(ph,"OpenProcess own fixture to verify loaded module")
    try:
        bridges=[p for p in wd.get_modules(SimpleNamespace(handle=ph)) if p.name.lower()=="rune_bridge.dll"]
        require(len(bridges)==1,"expected exactly one rune_bridge.dll in the disposable demo")
        receipt["loaded_bridge"]=str(bridges[0])
    finally:api(wd.K,"CloseHandle",W.BOOL,W.HANDLE)(ph)
    require(Path(receipt["loaded_bridge"]).samefile(a.bridge), "Unexpected loaded DLL")
    receipt["bridge_sha256"] = wd.filehash(a.bridge)
    receipt["exe_sha256"] = wd.filehash(a.exe)
    scale = t.dpi / 96
    last_source = [0]

    def image(label):
        require(t.win.owner(island) == t.p.pid and t.focused(), "capture target changed")
        # New frame pool after resize; only the child's owner window is captured.
        # Repeated WinRT capture pool creation in the same Python thread can fail even after
        # the previous session closed. Isolate each observer; never substitute PrintWindow.
        dst=out/(label+".png")
        raw=subprocess.check_output([sys.executable,"-B",__file__,"--wgc-one",str(t.h),str(t.p.pid),
                                     str(a.capture_dll),str(dst)],text=True,timeout=14,
                                    creationflags=subprocess.CREATE_NO_WINDOW)
        one=json.loads(raw)
        q=one["source_tick"]
        observer.log.append(one)
        require(q > last_source[0], "WGC did not provide a later source timestamp")
        last_source[0] = q
        with Image.open(dst) as read: im=read.copy()
        receipt.setdefault("captures", {})[label] = q
        return im

    def pixels(a, b, rect):
        box = tuple(round(v * scale) for v in rect)
        da, db = a.crop(box), b.crop(box)
        require(da.size == db.size, "ROI mismatch")
        diff=ImageChops.difference(da,db).convert("RGB")
        mask=ImageChops.lighter(ImageChops.lighter(diff.getchannel("R"),diff.getchannel("G")),diff.getchannel("B"))
        return mask.width*mask.height-mask.histogram()[0]

    async with stdio_client(StdioServerParameters(command=str(a.autopilot), args=[])) as (r, w):
        async with ClientSession(r, w) as s:
            await s.initialize()

            async def bridge(tool, args):
                result = await s.call_tool(tool, {**args, "pid": t.p.pid})
                require(not getattr(result, "isError", getattr(result, "is_error", False)), str(result.content))
                text = "\n".join(x.text for x in result.content if hasattr(x, "text"))
                obj = json.loads(text)
                return obj.get("result", obj)

            async def evidence():
                raw = (await bridge("read_property", {"path":"HybridVcl", "propName":"SurfaceWitness"}))["value"]
                sid, gen, calls, armed, events, theme, applies, status = raw.split("|", 7)
                return dict(id=int(sid), generation=int(gen), frames=int(calls), armed=int(armed),
                            events=int(events), theme=int(theme), native_applies=int(applies), status=status)

            async def wait_state(label, predicate, timeout=6):
                start=time.monotonic()
                while time.monotonic()-start<timeout:
                    state=await evidence()
                    if predicate(state):
                        return state
                    await asyncio.sleep(.04)
                raise TimeoutError(f"{label}: last state {state!r}")

            try:
                first = await wait_state("visible first frame", lambda x: x["id"] and x["frames"], 25)
                receipt["first"] = first
                # Autopilot sets a real VCL checkbox, so the shared Ribbon's availability changes
                # through its production event handler (no test method changes the Rust model).
                await bridge("set_checked", {"path":"HybridVcl.IncludeCheck", "checked":False})
                state = await wait_state("native checkbox event", lambda z:"checkbox" in z["status"])
                require(state["events"] == first["events"], "native checkbox forged a Rune user event")
                await bridge("set_checked", {"path":"HybridVcl.IncludeCheck", "checked":True})
                await asyncio.sleep(.3)
                start_image = image("01-start")
                physical.click(island, 38, 64)
                until("Rune Apply -> real VCL title", lambda: native_text(edit) == "From Rune: ApplyNative")
                state = await wait_state("exactly one Apply callback", lambda x:x["events"] == first["events"]+1)
                receipt["rune_to_vcl"] = state
                physical.click(edit); physical.press(65, 17); physical.unicode("Live VCL \u03a9", edit)
                until("exact Unicode native edit", lambda:native_text(edit) == "Live VCL \u03a9")
                await asyncio.sleep(.3)
                edit_image = image("02-native-title")
                changed = pixels(start_image, edit_image, (1, 75, 160, 112))
                require(changed > 45, f"stale Rune caption pixels: {changed}")
                receipt["vcl_to_rune_caption_pixels"] = changed
                # Inspect is a fresh page. Wait past its transition, invoke the newly visible
                # Report command, and require the native memo to reflect current form data.
                physical.click(island, 82, 13); await asyncio.sleep(.45)
                inspect = image("03-inspect")
                moved = pixels(edit_image, inspect, (0, 21, 270, 132))
                require(moved > 180, "Inspect render remained on Home")
                physical.click(island, 38, 64)
                until("Inspect Report -> memo", lambda: "Title: Live VCL \u03a9" in native_text(memo))
                receipt["inspect_report"] = native_text(memo)
                physical.click(island, 24, 13); await asyncio.sleep(.4)
                # Theme button coordinates in the reusable hybrid fixture are in DIPs.
                # Resolve through two actual theme commands; a mislabeled point must fail state and pixels.
                for name, x, y, value in a.theme_points:
                    physical.click(island, x, y)
                    await wait_state(name, lambda z:z["theme"]==value)
                    await asyncio.sleep(.32)
                    if value == 1: light = image("04-light")
                    elif value == 2: dark = image("05-dark")
                changed = pixels(light, dark, (20, 146, 440, 205))
                native_changed = pixels(light, dark, (27, 389, 315, 450))
                require(changed > 1000 and native_changed > 1000, "both native and Rune surfaces must recolor")
                receipt["theme_rune_pixels"] = changed; receipt["theme_native_pixels"] = native_changed
                # Matched documentation proof: actual Ribbon action in both real toolkit palettes.
                physical.click(island,38,64)
                until("document from Rune",lambda:native_text(edit)=="From Rune: ApplyNative")
                for name,x,y,value in reversed(a.theme_points):
                    physical.click(island,x,y)
                    await wait_state(name,lambda z:z["theme"]==value)
                    await asyncio.sleep(.35)
                    image("doc-"+name.lower())
                physical.click(edit);physical.press(65,17);physical.unicode("Live VCL \u03a9",edit)
                await bridge("set_property",{"path":"HybridVcl.RibbonPanel","propName":"Enabled","value":"False"})
                require(not is_enabled(ribbon_parent),"native ancestor was not disabled")
                disabled=await evidence()
                physical.click(island,38,64,allowed_hits={island,ribbon_parent,t.h})
                await asyncio.sleep(.2)
                require((await evidence())["events"]==disabled["events"] and native_text(edit)=="Live VCL \u03a9",
                        "disabled ancestor still executed the embedded command")
                await bridge("set_property",{"path":"HybridVcl.RibbonPanel","propName":"Enabled","value":"True"})
                require(is_enabled(ribbon_parent),"native ancestor was not reenabled")
                receipt["disabled_ancestor_blocks_input"]=True
                before = size(island, t)
                outer = W.RECT(); t.win.get_outer(t.h, C.byref(outer))
                check_os(new_pos(t.h,None,0,0,outer.right-outer.left+85,outer.bottom-outer.top+48,6), "resize owned form")
                until("surface grew", lambda:size(island,t)[0]>before[0])
                await asyncio.sleep(.35)
                bigger = image("06-resized")
                ix = size(island,t)[0]-6
                require(bigger.getpixel((ix,round(175*scale))) == bigger.getpixel((ix-60,round(175*scale))),
                        "newly exposed edge is stale")
                receipt["resize"] = [before,size(island,t)]
                old = await evidence()
                for i in range(a.recreates):
                    prev = island
                    await bridge("click",{"path":"HybridVcl.RecreateButton"})
                    island=until("new island HWND",lambda:(lambda v:v if v and v!=prev else None)(children(t).get(("TRuneVclHost",""))))
                    st=await wait_state("new generation",lambda x:x["id"]==old["id"] and x["generation"]>old["generation"])
                    require(native_text(edit)=="Live VCL \u03a9", "native buffer lost across binding")
                    old=st
                receipt["recreates"]=a.recreates; receipt["retained_session_id"]=old["id"]
                # Settle, then sample read-only scheduler diagnostics while hidden/minimized.
                # These count calls into Frame, not refresh rate or GPU presents.
                await bridge("set_property",{"path":"HybridVcl.RibbonPanel","propName":"Visible","value":"False"})
                await asyncio.sleep(.4)
                s1=await evidence(); await asyncio.sleep(.7); s2=await evidence()
                require(s1["frames"]==s2["frames"] and not s1["armed"] and not s2["armed"],
                        "hidden intermediate TPanel consumed frames or timer")
                await bridge("set_property",{"path":"HybridVcl.RibbonPanel","propName":"Visible","value":"True"})
                await wait_state("visible Rune child after intermediate TPanel restored",
                                 lambda z:z["frames"]>s2["frames"] and z["id"]==s2["id"])
                receipt["intermediate_parent_hidden"]=[s1,s2]
                for style, name in ((0, "hidden"), (6, "minimized")):
                    show(t.h, style); await asyncio.sleep(.45)
                    s1=await evidence(); await asyncio.sleep(.75); s2=await evidence()
                    require(s1["frames"]==s2["frames"] and not s1["armed"] and not s2["armed"], name+" consumed frames/timer")
                    receipt[name]={"first":s1,"last":s2}
                    show(t.h,9); activate_owned(t)
                    await asyncio.sleep(.35)
                physical.click(island, 38, 64)
                until("post-restore action", lambda:native_text(edit)=="From Rune: ApplyNative")
                await asyncio.sleep(.35)
                image("07-restored")
                # Probe keyboard routing through VCL's CN_KEYDOWN pretranslation (not PostMessage).
                physical.click(edit); physical.press(65,17);physical.unicode("Live VCL \u03a9",edit)
                physical.press(9, 16)
                until("Shift+Tab enters Rune", lambda:physical.focus()==island)
                before_menu=image("keyboard-home")
                physical.press(0x79); physical.press(ord("H")); physical.press(ord("O"))
                await asyncio.sleep(.35)
                menu=image("keyboard-options")
                menu_changed=pixels(before_menu,menu,(150,40,370,160))
                require(menu_changed>150,"F10 H O did not show the embedded options popup")
                physical.press(27); await asyncio.sleep(.33)
                closed=image("keyboard-escape")
                require(pixels(menu,closed,(150,40,370,160))>140 and physical.focus()==island,
                        "Escape did not close the popup and retain focus in the Rune island")
                receipt["keyboard_options_pixels"]=menu_changed
                names={hwnd:str(key) for key,hwnd in children(t).items()}
                receipt["tab_focus_path"]=[]
                for i in range(24):
                    physical.press(9)
                    focused=physical.focus()
                    receipt["tab_focus_path"].append(names.get(focused,str(focused)))
                    if focused!=island: break
                require(physical.focus()==edit, f"forward Tab after Escape: expected native edit; got {receipt['tab_focus_path']}")
                receipt["tab_steps_to_native"] = i+1
                physical.press(9,16)
                until("reverse Tab from native edit",lambda:physical.focus()==island)
                old_cmd=await evidence()
                physical.press(13,(17,16))
                command=await wait_state("real VCL shortcut exactly once",lambda z:z["native_applies"]==old_cmd["native_applies"]+1)
                require(command["events"]==old_cmd["events"] and native_text(edit)=="From native button",
                        "native shortcut also fired a Rune command")
                await asyncio.sleep(.20)
                require((await evidence())["native_applies"]==command["native_applies"],"duplicate native shortcut")
                receipt["native_shortcut"]=command
                if a.alt_keytips:
                    physical.click(edit); physical.press(9,16)
                    until("VCL returns focus to Rune for Alt",lambda:physical.focus()==island)
                    home=image("alt-home")
                    physical.press(18); physical.press(ord("H")); physical.press(ord("O"))
                    await asyncio.sleep(.35)
                    popup=image("alt-options")
                    require(pixels(home,popup,(150,40,370,160))>150,"bare Alt,H,O did not open the options menu")
                    physical.press(27);await asyncio.sleep(.30)
                    require(physical.focus()==island and pixels(popup,image("alt-escape"),(150,40,370,160))>140,
                            "bare-Alt menu did not close or retain native host focus")
                    receipt["bare_alt_options_escape"]=True
                physical.click(edit);physical.press(65,17);physical.unicode("Live VCL \u03a9",edit)
                require(own()==[t.h], "extra visible top-level after lifecycle")
                receipt["pass"] = True
            except BaseException:
                if t.focused() and not is_iconic(t.h):
                    try: image("failed")
                    except Exception: pass
                raise
            finally: physical.restore()


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--exe",type=Path,required=True);ap.add_argument("--bridge",type=Path,required=True)
    ap.add_argument("--capture-dll",type=Path,required=True);ap.add_argument("--autopilot",type=Path,required=True)
    ap.add_argument("--out",type=Path,required=True);ap.add_argument("--recreates",type=int,default=20)
    ap.add_argument("--operator-approved",action="store_true",required=True)
    ap.add_argument("--alt-keytips",action="store_true",help="also require a real bare Alt release to open Ribbon KeyTips")
    # Layout fixture; interpretation is verified via a read-only model and visible pixels, not coordinates alone.
    ap.add_argument("--light-at",nargs=2,type=float,default=(267,70),metavar=("X","Y"))
    ap.add_argument("--dark-at",nargs=2,type=float,default=(267,96),metavar=("X","Y"))
    a=ap.parse_args()
    for name in ("exe","bridge","capture_dll","autopilot"):
        setattr(a,name,getattr(a,name).resolve(strict=True))
    require(1<=a.recreates<=1000, "recreation count must be 1..1000")
    require(a.exe.name=="RuneHybridVcl.exe","only the disposable VCL demo is supported")
    a.theme_points=(("Light",*a.light_at,1),("Dark",*a.dark_at,2))
    a.out.mkdir(parents=True,exist_ok=False)
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(a.bridge)
    receipt={"pass":False,"method":"Autopilot + foreground SendInput + owned WGC; no PrintWindow"}
    old_focus=fg()
    def actual_vcl_form(desktop, proc):
        win=wd.WindowSystem(desktop)
        getclass=lambda h: (lambda b: (win.get_class(h,b,len(b)),b.value)[1])(C.create_unicode_buffer(128))
        for h, title in win.windows(proc.pid):
            if title != "delphi-rune | Hybrid VCL": continue
            if getclass(h) == "THybridVclForm": return h
            if getclass(h) == "#32770":
                labels=[]
                @win.visit
                def collect(c,_):
                    if getclass(c)=="Static" and win.owner(c)==proc.pid:labels.append(native_text(c))
                    return True
                api(U,"EnumChildWindows",W.BOOL,W.HWND,win.visit,W.LPARAM)(h,collect,0)
                raise RuntimeError("VCL startup dialog: "+" | ".join(filter(None,labels)))
        return None
    with wd.Current() as desk:
        # The shared benchmark launcher deliberately starts passive measurement windows
        # with SW_SHOWNOACTIVATE. This explicitly operator-approved functional test
        # instead opens its one GUI fixture normally, as when launched by the user.
        p=subprocess.Popen([str(a.exe)],cwd=str(a.exe.parent))

        t=None;observer=WindowPixels(a.capture_dll,True)
        try:
            until("real THybridVclForm never opened",lambda:actual_vcl_form(desk,p),28)
            t=make_target(wd,desk,p,"delphi-rune | Hybrid VCL",timeout=28)
            activate_owned(t)
            asyncio.run(trial(a,t,observer,a.out,receipt))
        except BaseException as exc:
            receipt["error"]=repr(exc)
            raise
        finally:
            retained=bool(t and fg()==t.h)
            observer.close()
            if t and p.poll() is None and t.win.owner(t.h)==p.pid: t.post(0x10,0,0)
            try: p.wait(6)
            except subprocess.TimeoutExpired:
                if p.poll() is None: p.kill(); p.wait(5)
                receipt["pass"]=False;receipt["forced_close"]=True
            receipt["exit_code"]=p.poll()
            if p.poll()!=0:receipt["pass"]=False
            receipt["wgc"]=observer.evidence()
            (a.out/"receipt.json").write_text(json.dumps(receipt,ensure_ascii=False,indent=2),encoding="utf-8")
            if old_focus and retained and t.win.is_window(old_focus):
                api(U,"SetForegroundWindow",W.BOOL,W.HWND)(old_focus)
            if t:t.win.set_dpi(t.dpi_context)
    require(receipt["pass"], "normal process exit was not verified")
    print(a.out/"receipt.json")


def wgc_one(hwnd,pid,dll,dst):
    """In a separate observer process: capture only the already-verified demo form."""
    from types import SimpleNamespace
    from PIL import Image
    with wd.Current() as desk:
        win=wd.WindowSystem(desk)
        prev=win.set_dpi(C.c_void_p(-4))
        t=wd.Target.__new__(wd.Target)
        t.win=win; t.h=hwnd; t.title="delphi-rune | Hybrid VCL"
        t.p=SimpleNamespace(pid=pid,poll=lambda: None if win.owner(hwnd)==pid else 1)
        t.focused=lambda: fg()==hwnd
        t.check()
        ob=WindowPixels(Path(dll),True)
        try:
            _,_,f=ob.capture(wd,t)
            Image.frombytes("RGB",(f.width,f.height),f.rgb).save(dst)
            print(json.dumps(ob.log[-1]))
        finally:
            ob.close();win.set_dpi(prev)


if __name__=="__main__":
    if len(sys.argv)==6 and sys.argv[1]=="--wgc-one":
        wgc_one(int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5])
    else:
        main()