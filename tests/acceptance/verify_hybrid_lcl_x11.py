"""Live GTK2/X11 acceptance for the Delphi-Rune hybrid LCL application.

Usage: python3 verify_hybrid_lcl_x11.py EXE LIB [--dpi 96|144] [--evidence DIR]
Only sends native input to a fresh, private Xvfb. Requires GTK2/X11, XTest, Pillow.
"""
import argparse
import ctypes as C
import errno
import json
import os
from pathlib import Path
import re
import subprocess as S
import sys
import tempfile
import time
from PIL import Image, ImageChops
from LinuxRibbonX11 import Window, bind


TITLE = "Rune Hybrid - Lazarus GTK2 / X11"


class XImage(C.Structure):
    _fields_ = [(k, C.c_int) for k in ("width", "height", "xoffset", "format")] + [
        ("data", C.c_void_p)] + [(k, C.c_int) for k in (
        "byte_order", "bitmap_unit", "bitmap_bit_order", "bitmap_pad", "depth", "bytes_per_line", "bits_per_pixel")] + [
        (k, C.c_ulong) for k in ("red_mask", "green_mask", "blue_mask")]


def capture(w, drawable, size):
    width, height = size
    address = w.get_image(w.d, drawable, 0, 0, width, height, C.c_ulong(-1).value, 2)
    assert address, "XGetImage failed"
    try:
        raw = XImage.from_address(address)
        fmt = (raw.bits_per_pixel, raw.byte_order, raw.red_mask, raw.green_mask, raw.blue_mask)
        assert fmt == (32, 0, 0xff0000, 0xff00, 0xff), f"Expected Xvfb TrueColor: {fmt}"
        data = C.string_at(raw.data, raw.bytes_per_line * height)
        return Image.frombytes("RGB", size, data, "raw", "BGRX", raw.bytes_per_line).copy()
    finally:
        w.drop_image(address)


def child_window(w, width, height):
    result = S.run(["xwininfo", "-tree", "-id", str(w.xid)], check=True, text=True, capture_output=True).stdout
    ids = re.findall(r"^\s+(0x[0-9a-fA-F]+)\s+[^\n]*?\s" + str(width) + "x" + str(height) + r"\+0\+0\s", result, re.M)
    assert len(ids) == 1, f"Expected one real child of size {width}x{height} at 0,0: {result}"
    child = int(ids[0], 16)
    info = S.run(["xwininfo", "-id", str(child)], check=True, text=True, capture_output=True).stdout
    assert child != w.xid and "InputOutput" in info and "IsViewable" in info
    return child


def clipboard():
    g = C.CDLL("libgtk-x11-2.0.so.0"); d = C.CDLL("libgdk-x11-2.0.so.0")
    v = C.c_void_p
    assert bind(g, "gtk_init_check", C.c_int, v, v)(None, None)
    a = bind(d, "gdk_atom_intern_static_string", v, C.c_char_p)(b"CLIPBOARD")
    cb = bind(g, "gtk_clipboard_get", v, v)(a)
    txt = bind(g, "gtk_clipboard_wait_for_text", v, v)(cb)
    if not txt:
        return ""
    try:
        return C.string_at(txt).decode("utf8")
    finally:
        bind(C.CDLL("libglib-2.0.so.0"), "g_free", None, v)(txt)


def fresh_native_copy(w, expected, focus_title, trace_tail, on_failure, timeout=6):
    """Inspect the actual GtkEntry via XTest/CLIPBOARD, never via the Pascal model."""
    xid = C.c_ulong
    atom = bind(w.x, "XInternAtom", xid, C.c_void_p, C.c_char_p, C.c_int)(w.d, b"CLIPBOARD", 0)
    owner = bind(w.x, "XGetSelectionOwner", xid, C.c_void_p, xid)
    set_owner = bind(w.x, "XSetSelectionOwner", C.c_int, C.c_void_p, xid, xid, xid)
    # This test owns its new private Xvfb. Clearing the previous owner prevents a
    # stale match when the same title is checked again after a theme/handle change.
    if os.environ.get("RUNE_HYBRID_PRIVATE") != "1":
        raise AssertionError("refusing to touch a non-test clipboard")
    set_owner(w.d, atom, 0, 0)
    w.sync(w.d, 0)
    if owner(w.d, atom):
        raise AssertionError("private clipboard did not relinquish its previous owner")
    last, current_owner, copies, read_timeouts = None, 0, 0, 0
    try:
        focus_title()  # exactly ONE physical click; do not repeat a button or application action
        deadline = time.monotonic()+timeout
        # A GTK selection request may block a reader. Keep even a broken responder
        # within this deadline; start the helper only when an actual owner appears.
        reader = ("import json,sys;sys.path.insert(0,sys.argv[1]);"
                  "from verify_hybrid_lcl_x11 import clipboard;print(json.dumps(clipboard()))")
        next_copy = 0.
        while time.monotonic() < deadline:
            if w.proc.poll() is not None:
                raise AssertionError(f"application exited with {w.proc.returncode}")
            now=time.monotonic()
            if now >= next_copy:
                pulse(w,"Control_L","a"); pulse(w,"Control_L","c")
                copies += 1; next_copy=now+.32
            current_owner=owner(w.d,atom)
            if current_owner:
                try:
                    result=S.run([sys.executable,"-B","-c",reader,str(Path(__file__).resolve().parent)],
                                 capture_output=True,text=True,timeout=min(1.,max(.01,deadline-time.monotonic())))
                except S.TimeoutExpired:
                    read_timeouts += 1
                else:
                    if result.returncode:
                        raise AssertionError(f"GTK clipboard reader failed: {result.stderr[-300:]}")
                    last=json.loads(result.stdout)
                    if last==expected and owner(w.d,atom)==current_owner:
                        return
            time.sleep(.025)
        raise AssertionError("fresh clipboard content did not match")
    except Exception as err:
        on_failure()
        raise AssertionError(f"native title: expected {expected!r}, observed {last!r}; "
                             f"clipboard_owner={current_owner:#x}, copies={copies}, read_timeouts={read_timeouts}, XID={w.xid:#x}; "
                             f"{err}; trace={trace_tail()}") from err


def reject_invalid_xid(w, library):
    # A real X connection plus an invalid drawable must return BAD_ARGUMENT, not invoke
    # the process-wide fatal Xlib error handler or allocate a session/generation.
    native=C.CDLL(str(library));V=C.c_void_p;U=C.c_uint32
    class Surface(C.Structure):
        _fields_=[("size",U),("kind",U),("display",C.c_size_t),("window",C.c_size_t),
                  ("w",U),("h",U),("scale",C.c_float),("reserved",U)]
    host=bind(native,"rune_host_create",V,V,V)(None,None);assert host
    callback=C.CFUNCTYPE(None,V,C.c_uint64,U)(lambda *args:None)
    op=bind(native,"rune_bridge_embed_open_v1",C.c_int,V,C.POINTER(Surface),type(callback),V,C.POINTER(C.c_uint64),C.POINTER(U))
    try:
        assert bind(native,"rune_bridge_load_tree",C.c_int,V,C.c_char_p)(
            host,b'{"name":"root","kind":"form","w":40,"h":30,"children":[]}')==0
        for xid in (0xffffffff,w.root):
            sess=C.c_uint64(17);generation=U(17)
            desc=Surface(C.sizeof(Surface),2,w.d,xid,40,30,1.,0)
            status=op(host,C.byref(desc),callback,None,C.byref(sess),C.byref(generation))
            if status==0:bind(native,"rune_bridge_embed_close_v1",C.c_int,C.c_uint64)(sess.value)
            assert (status,sess.value,generation.value)==(-1,0,0),(xid,status,sess.value,generation.value)
    finally:
        if bind(native,"rune_host_destroy",C.c_int32,V)(host) != 0: raise RuntimeError("idle host was not consumed")


def pulse(w, modifier, key):
    vk = w.code(w.d, w.symbol(modifier.encode("ascii")))
    assert w.key_os(w.d, vk, 1, 0); w.sync(w.d, 0)
    w.key(key)
    assert w.key_os(w.d, vk, 0, 0); w.sync(w.d, 0)


def inner(exe, lib, evidence, dpi, scratch):
    opts = {"RUNE_CPU_FIRST": "auto", "GTK_IM_MODULE": "simple", "LC_ALL": "C.UTF-8"}
    results = {"dpi": dpi}
    if evidence:
        evidence.mkdir(parents=True, exist_ok=True)
    w = Window(exe, [], TITLE, lib, scratch, opts)
    try:
        with w:
            last = ""
            def trace():
                nonlocal last
                try:
                    value = w.trace.read_text(encoding="utf8", errors="replace")
                    if len(value) >= len(last): last = value
                except OSError as e:
                    if e.errno not in (errno.ENODATA, errno.EAGAIN): raise
                assert not re.search(r"^error ", last, re.M), last
                return last

            def geo():
                items = re.findall(r"^geometry (.+)$", trace(), re.M)
                if not items: return {}
                return {name: tuple(map(int, text.split(","))) for name, text in re.findall(r"(\w+)=([\d,]+)", items[-1])}

            def sampled():
                m=re.findall(r"^frame id=(\d+) gen=(\d+) drawn=(\d+)$",trace(),re.M)
                return tuple(map(int,m[-1])) if m else (0,0,0)

            def rect_point(name, frac=(.5,.5)):
                x,y,width,height=geo()[name]
                return x+int(frac[0]*width),y+int(frac[1]*height)

            def ui_click(name, frac=(.5,.5)): w.click(*rect_point(name, frac))
            def ribbon(x,y): w.click(round(x*dpi/96),round(y*dpi/96))
            def child_shot():
                _,_,width,height=geo()["slot"]
                return capture(w,child_window(w,width,height),(width,height))
            def changed(left,right):
                diff=ImageChops.difference(left,right).convert("L")
                hist=diff.histogram()
                return sum(hist[12:])
            def native_text_contrast(im):
                def lum(rgb):
                    def l(v):
                        v=v/255
                        return v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4
                    return sum(f*l(v) for f,v in zip((.2126,.7152,.0722),rgb))
                for name in ("apply","theme"):
                    x,y,width,height=geo()[name];d=dpi/96
                    # Only glyph interiors: exclude GTK bevel, focus rectangle and combo arrow.
                    box=(x+round(6*d),y+round(6*d),
                         x+(width-round(6*d) if name=="apply" else round(54*d)), y+height-round(6*d))
                    roi=im.crop(box);colors=roi.getcolors(roi.width*roi.height)
                    bg=lum(max(colors)[1]);good=0
                    for count,rgb in colors:
                        t=lum(rgb);ratio=(max(bg,t)+.05)/(min(bg,t)+.05)
                        if ratio>=4.5:good+=count
                    assert good>=max(8,round(8*d*d)),f"{name}: unreadable native control text for its OS-painted background"
            def save(name, img):
                if evidence:img.save(evidence/f"{name}-{dpi}.png")
            def loghas(text):return text in trace()
            def title_read(expected):
                def title_presented():
                    # Exclude the bevel and caret: require text ink spanning multiple columns.
                    x,y,width,height=geo()["title"]
                    inset=max(4,round(5*dpi/96))
                    roi=capture(w,w.xid,geo()["form"]).crop((x+inset,y+inset,
                              x+min(width-inset,round(210*dpi/96)),y+height-inset))
                    colors=roi.getcolors(roi.width*roi.height)
                    if not colors:return False
                    bg=max(colors)[1]
                    cols={i%roi.width for i,p in enumerate(roi.get_flattened_data() if hasattr(roi,"get_flattened_data") else roi.getdata())
                          if max(abs(p[c]-bg[c]) for c in (0,1,2))>55}
                    return len(cols)>=12 and max(cols)-min(cols)>24
                def focus_title():
                    w.wait(title_presented,"native title glyphs beside the presented Rune surface",10)
                    ui_click("title")
                    def focused():
                        visits=re.findall(r"^focus (\w+)$",trace(),re.M)
                        return visits and visits[-1]=="title"
                    w.wait(focused,"GTK focus on the actual native title editor",5)
                def snapshot():
                    if evidence and w.proc.poll() is None:
                        try:save("native-title-failure",capture(w,w.xid,geo()["form"]))
                        except Exception:pass  # retain the primary diagnostic if the window was destroyed
                fresh_native_copy(w,expected,focus_title,lambda:trace().splitlines()[-8:],snapshot)

            w.wait(lambda: geo() and sampled()[2]>0,"completed embedded frame",35)
            reject_invalid_xid(w,lib);results['invalid_and_root_xid_rejected']=True
            s0,g0,f0=sampled()
            assert geo()["ppi"]==(dpi,)
            a=child_shot();save("initial-ribbon",a);save("initial-window",capture(w,w.xid,geo()["form"]))
            assert len(a.getcolors(a.width*a.height))>12,"dedicated surface is blank"
            title_read("Native Pascal document")
            # Keep pointer/focus outside the Ribbon before both captures. No hover/selection is a label witness.
            time.sleep(.15)
            b=child_shot()
            for c in "quartz":w.key(c)
            w.wait(lambda:loghas("title=quartz"),"native edit changed shared model")
            region=tuple(round(t*dpi/96) for t in (4,30,144,125))
            def reverse():
                q=child_shot()
                return q if changed(b.crop(region),q.crop(region))>36 else None
            q=w.wait(reverse,"native edit changes real Ribbon label pixels")
            save("native-edit-ribbon",q)
            # Large Apply command on Home, not the label in the native form.
            ribbon(36,71)
            w.wait(lambda:loghas("Ribbon Apply -> native edit"),"real Rune command to LCL edit")
            title_read("From Rune: ApplyNative")
            # Apply using the separate genuine native button and verify without reading only model state.
            ui_click("apply")
            w.wait(lambda:loghas("Native button -> Rune label"),"native button event")
            title_read("From native button")
            ui_click("checkbox")
            w.wait(lambda:loghas("included=0"),"native checkbox")
            # Theme via native combobox; the GPU surface itself must change.
            before=child_shot();ui_click("theme");w.key("End");w.key("Return")
            w.wait(lambda:loghas("theme=2"),"native dark theme")
            time.sleep(.23);before=child_shot()
            dark_window=capture(w,w.xid,geo()["form"]);save("hybrid-lcl-dark",dark_window);native_text_contrast(dark_window)
            ui_click("theme");w.key("Home");w.key("Down");w.key("Return")
            w.wait(lambda:loghas("theme=1"),"native light theme")
            light=w.wait(lambda:(img:=child_shot()) and changed(before,img)>before.width*before.height*.1 and img,"theme changed pixels")
            save("light-window",capture(w,w.xid,geo()["form"]))
            ui_click("checkbox");w.wait(lambda: "included=1" in [v for v in trace().splitlines() if v.startswith("model events=")][-1],"gallery selection restored")
            # Stable documentation reference: known Light theme, an actual Rune-to-native edit, pointer away.
            before_apply=trace().count("status=Ribbon Apply -> native edit")
            ribbon(36,71);w.wait(lambda:trace().count("status=Ribbon Apply -> native edit")==before_apply+1,"Light reference state")
            title_read("From Rune: ApplyNative")
            w.key("End")  # retain the independently read native text, without a selected-text overlay in the reference
            w.move(5,geo()["form"][1]-6);time.sleep(.3)
            light_window=capture(w,w.xid,geo()["form"]);save("hybrid-lcl-light",light_window);native_text_contrast(light_window)
            # The native editor owns a Unicode sentinel, then a genuine Tab moves to the Rune child.
            ui_click("title");time.sleep(.12);pulse(w,"Control_L","a");w.key("k")
            def modkey(name,state):
                keycode=w.code(w.d,w.symbol(name.encode("ascii")))
                assert w.key_os(w.d,keycode,state,0);w.sync(w.d,0)
            modkey("Control_L",1);modkey("Shift_L",1);w.key("u");modkey("Shift_L",0);modkey("Control_L",0)
            for keyname in ("0","3","b","1","Return"):w.key(keyname)
            w.wait(lambda:loghas("title=kα"),"actual native Unicode edit before keyboard transfer")
            visits=trace().count("focus rune");w.key("Tab")
            w.wait(lambda:trace().count("focus rune")>visits,"native-to-Rune Tab focus")
            time.sleep(.15);closed_menu=child_shot()
            for keyname in ("F10","h","o"):w.key(keyname);time.sleep(.12)
            area=(0,round(58*dpi/96),round(400*dpi/96),round(202*dpi/96))
            def menu_open():
                img=child_shot()
                return img if changed(closed_menu.crop(area),img.crop(area))>200 else None
            opened=w.wait(menu_open,"keyboard opens the actual Ribbon popup")
            w.key("Escape")
            w.wait(lambda:changed(opened.crop(area),child_shot().crop(area))>180,"Escape dismisses popup pixels")
            # Bare Alt must be recognized as a logical modifier tap, independently of F10.
            n=trace().count("status=Ribbon Apply -> native edit")
            for keyname in ("Alt_L","h","a"):w.key(keyname);time.sleep(.13)
            w.wait(lambda:trace().count("status=Ribbon Apply -> native edit")==n+1,"one Ribbon accelerator callback")
            notes_before=trace().count("focus notes")
            for _ in range(22):
                w.key("Tab");time.sleep(.065)
                if trace().count("focus notes")>notes_before:break
            assert trace().count("focus notes")>notes_before,"Tab failed to leave Rune for the native memo"
            visits=trace().count("focus rune");pulse(w,"Shift_L","Tab")
            w.wait(lambda:trace().count("focus rune")>visits,"Shift+Tab returns from native memo")
            results.update(native_unicode="kα",keytip_menu=True,escape=True,bare_alt=True,accelerator_callbacks=1,reverse_tab=True)
            # Sample the actual X server, not the GtkDrawingArea's own mapped flag.
            # A native ancestor may be unmapped while logical Surface.Visible is still true.
            hidden_child=child_window(w,*geo()["slot"][2:])
            def map_state(xid):
                info=S.check_output(["xwininfo","-id",str(xid)],text=True,timeout=3)
                state=re.search(r"Map State: (IsViewable|IsUnMapped|IsUnviewable)",info)
                if not state:raise AssertionError(f"no map state for {xid:#x}: {info}")
                return state[1]
            def frame_counts():
                rows=re.findall(r"^frame id=([0-9]+) gen=([0-9]+) drawn=([0-9]+)$",trace(),re.M)
                return len(rows), int(rows[-1][2])
            def assert_hidden(xid,label):
                w.wait(lambda:map_state(xid)!="IsViewable",label+" actual X unmap")
                start=frame_counts();end=time.monotonic()+.50
                while True:
                    state=map_state(xid);now=frame_counts()
                    assert state!="IsViewable" and now==start, (
                        f"{label}: {xid:#x} {state}, callbacks/drawn {start} -> {now}; "
                        f"{trace().splitlines()[-10:]}")
                    if time.monotonic()>=end:break
                    time.sleep(.025)
                return now[0]
            ui_click("toggle");w.wait(lambda:loghas("visible 0"),"native hide action")
            at=assert_hidden(hidden_child,"hidden LCL control")
            # Also reject frames between LCL's synchronous acknowledgement and our first X11 sample.
            assert not re.search(r"^frame ",trace().rsplit("visible 0\n",1)[-1],re.M), (
                "frame after LCL hide returned: "+str(trace().splitlines()[-10:]))
            ui_click("toggle")
            w.wait(lambda:loghas("visible 1") and map_state(hidden_child)=="IsViewable"
                   and frame_counts()[0]>at,"same child remapped with fresh callbacks")

            # A bare hover is not necessarily animated on every theme. Hold a real
            # command press while unmapping: prove advancing painted frames, then
            # release on an unmapped surface and require no application action.
            w.move(round(5*dpi/96),round(275*dpi/96));time.sleep(.30)
            initial_apply=trace().count("status=Ribbon Apply -> native edit")
            counts=frame_counts();w.move(round(36*dpi/96),round(71*dpi/96))
            w.wait(lambda:frame_counts()[1]>counts[1],"painted pointer over Rune command")
            w.button(True)
            w.wait(lambda:all(a>=b+2 for a,b in zip(frame_counts(),counts)),
                   "active painted Rune command press before ancestor unmap")
            xunmap=bind(w.x,"XUnmapWindow",C.c_int,C.c_void_p,C.c_ulong)
            xmap=bind(w.x,"XMapWindow",C.c_int,C.c_void_p,C.c_ulong)
            xunmap(w.d,w.xid);w.sync(w.d,0)
            assert map_state(w.xid)=="IsUnMapped"
            w.button(False)
            at=assert_hidden(hidden_child,"unmapped native ancestor")
            assert trace().count("status=Ribbon Apply -> native edit")==initial_apply,"hidden release invoked Rune"
            xmap(w.d,w.xid);w.sync(w.d,0)
            w.wait(lambda:map_state(hidden_child)=="IsViewable" and frame_counts()[0]>at,
                   "original child resumes after ancestor remap")
            bind(w.x,"XSetInputFocus",C.c_int,C.c_void_p,C.c_ulong,C.c_int,C.c_ulong)(w.d,w.xid,2,0)
            w.sync(w.d,0)
            before_apply=trace().count("status=Ribbon Apply -> native edit")
            ribbon(36,71)
            w.wait(lambda:trace().count("status=Ribbon Apply -> native edit")==before_apply+1,
                   "one actual command from the restored original surface")
            assert sampled()[:2]==(s0,g0) and child_window(w,*geo()["slot"][2:])==hidden_child
            results.update(ancestor_hidden_callbacks=0,ancestor_hidden_drawn=0,
                           hidden_drawn=0,ancestor_restored_same_session=True)
            # Elicit real resize and compare drawable extent with actual native geometry.
            resize=bind(w.x,"XResizeWindow",C.c_int,C.c_void_p,C.c_ulong,C.c_uint,C.c_uint)
            width,height=geo()["form"];assert resize(w.d,w.xid,width-50,height+24);w.sync(w.d,0)
            w.wait(lambda:geo()["form"]==(width-50,height+24),"native form resize")
            restored=child_shot();save("resized-ribbon",restored)
            old=child_window(w,*geo()["slot"][2:]);ui_click("renew")
            w.wait(lambda:sampled()[0]==s0 and sampled()[1]>g0,"same session, new surface generation",30)
            new=child_window(w,*geo()["slot"][2:]);assert old!=new
            before_apply=trace().count("status=Ribbon Apply -> native edit")
            ribbon(36,71);w.wait(lambda:trace().count("status=Ribbon Apply -> native edit")==before_apply+1,"command after XID recreation")
            title_read("From Rune: ApplyNative")
            final=capture(w,w.xid,geo()["form"]);save("recreated-window",final)
            results.update(session_stable=True,generation_from=g0,generation_to=sampled()[1],
                           child_before=hex(old),child_after=hex(new),initial_drawn=f0,
                           reverse_label_pixels=changed(b.crop(region),q.crop(region)),hidden_callbacks=0)
            w.close();assert loghas("closed")
    finally:
        if evidence:
            for p in (w.log,w.trace):
                if p.exists():(evidence/f"{p.name}-{dpi}.txt").write_bytes(p.read_bytes())
    print(json.dumps(results,indent=2))
    if evidence:(evidence/f"result-{dpi}.json").write_text(json.dumps(results,indent=2)+"\n")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("exe",type=Path);p.add_argument("lib",type=Path)
    p.add_argument("--evidence",type=Path);p.add_argument("--dpi",type=int,choices=[96,144],default=96)
    p.add_argument("--private",action="store_true",help=argparse.SUPPRESS)
    a=p.parse_args();exe=a.exe.resolve(strict=True);lib=a.lib.resolve(strict=True)
    evidence=a.evidence.resolve() if a.evidence else None
    if a.private:
        assert os.environ.get("RUNE_HYBRID_PRIVATE")=="1" and re.fullmatch(r":\d+(?:\.0)?",os.environ["DISPLAY"])
        with tempfile.TemporaryDirectory(prefix="hybrid-lcl-",dir=Path.cwd()) as d:
            inner(exe,lib,evidence,a.dpi,Path(d))
        return 0
    env=dict(os.environ,RUNE_HYBRID_PRIVATE="1",PYTHONDONTWRITEBYTECODE="1")
    for k in ("DISPLAY","WAYLAND_DISPLAY","WAYLAND_SOCKET","DBUS_SESSION_BUS_ADDRESS","DBUS_SESSION_BUS_PID"):env.pop(k,None)
    cmd=["dbus-run-session","--","xvfb-run","-a","-s",f"-screen 0 1600x1100x24 -dpi {a.dpi}",
         sys.executable,"-B",str(Path(__file__).resolve()),str(exe),str(lib),"--private","--dpi",str(a.dpi)]
    if evidence:cmd+=["--evidence",str(evidence)]
    return S.run(cmd,env=env).returncode

if __name__=="__main__":raise SystemExit(main())
