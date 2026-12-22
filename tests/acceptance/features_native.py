"""Production entry: exact uninstrumented binary, no arguments; private Win32 input only."""
from pathlib import Path
import ctypes as C, ctypes.wintypes as W,time,json,uuid,sys,hashlib,argparse
from feature_test_paths import PROJECT as BASE, WORK
sys.path.insert(0,str(BASE/"tests/acceptance"))
import native_gui_probe as ng
from atlas_native_edges import Session
from gallery_adaptive_native import color_extent,rgb
from isolated_win32 import TestDesktop, api
from visual_probe import require
def hashf(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def region(s,f,x,y,w,h):return f.region(*s.d.physical(x,y),*s.d.physical(w,h))
def diff(a,b):
    if len(a)!=len(b): return -1
    return sum(a[i:i+3]!=b[i:i+3] for i in range(0,len(a),3))
def probe(s,w,h,key,log,out):
    s.d.resize(w,h);time.sleep(.32)
    s.click(571,16);time.sleep(.23)
    tabs=['inputs','data','overlays','events'];frames={}
    for i,name in enumerate(tabs):
        # The public FMX frame has a full-client four-item Kit strip with a max 224 DIP.
        slot=min(w/4,224+3);cx=int(slot*i+slot*.49)
        s.click(cx,53);time.sleep(.30)
        frame=s.d.frame();box=(20,90,min(550,w-40),min(255,h-140))
        pix=region(s,frame,*box)
        for label,other in frames.items():
            n=diff(pix,other);log.append({"view":key,"switch":[label,name],"changed":n})
            require(n>160,f"{key}: {name} not independently visible/interactive vs {label} at {cx},53 ({n} pixels)")
        frames[name]=pix
        frame.save(out/(key+'-'+name+'.png'))
    f=s.d.frame();marker=color_extent(f,rgb('ffb361'))
    require(marker is not None,"Events tab lacks visible FMX animated marker")
    ref=marker
    s.click(94,226)
    # Detect motion at multiple distinct x values before the selected endpoint.
    coords=[ref[0]]; snapshots=[]
    until=time.monotonic()+1.1
    while time.monotonic()<until:
        f=s.d.frame();p=color_extent(f,rgb('ffb361'))
        if p is not None:
            v=p[0]
            if v!=coords[-1]:coords.append(v)
        time.sleep(.025)
    require(len(coords)>=2 and abs(coords[-1]-coords[0])>=int(300*s.d.scale()),f"{key}: no complete marker movement {coords}")
    final=s.d.frame();final.save(out/(key+'-motion-finished.png'))
    # Independent isolated patched scene vs unchanged real SVG; only at reference height.
    if h>=640:
        a=region(s,final,16,341,230,110);b=region(s,final,280,341,150,114)
        s.click(264,225);time.sleep(.25);f=s.d.frame()
        n=diff(a,region(s,f,16,341,230,110));same=diff(b,region(s,f,280,341,150,114))
        require(n>1000 and same==0,f"Canvas and SVG not independently rendered: {n} changes, {same} unrelated")
        f.save(out/(key+'-drawing.png'))
        ink=lambda s:f.rgb.count(bytes.fromhex(s)*3)
        require(ink('ffb965')>=8 and ink('fdab66')+ink('46bcb2')>=90,"Direct pixel evidence for compass SVG and vector paths absent")
        log.append({"view":key,"vector_changed_px":n,"svg_changed_px":same})
    log.append({"view":key,"animation_unique_positions_px":coords,"dpi":int(s.d.scale()*96)})

def taskbar_identity(s):
    """Check all top-level HWNDs, including visible zero-size FMX helpers."""
    u = C.WinDLL("user32", use_last_error=True)
    get_ex_style = api(u, "GetWindowLongPtrW", C.c_ssize_t, W.HWND, C.c_int)
    windows = []
    @s.win.visit
    def collect(hwnd, _):
        if s.win.owner(hwnd) == s.d.process.pid:
            name = C.create_unicode_buffer(256)
            s.win.get_class(hwnd, name, len(name))
            windows.append(dict(hwnd=hwnd, klass=name.value, title=s.win.title(hwnd),
                                visible=bool(s.win.visible(hwnd)), ex=get_ex_style(hwnd, -20),
                                owner=s.wnd_owner(hwnd, 4)))
        return True
    require(s.win.enum(s.win.desktop.handle, collect, 0), "Cannot enumerate demo windows")
    fmx = [w for w in windows if w["klass"] == "TFMAppClass"]
    require(len(fmx) == 1 and not fmx[0]["visible"] and
            not (fmx[0]["ex"] & 0x40000) and (fmx[0]["ex"] & 0x80),
            f"FMX helper can appear on the taskbar: {windows}")
    # Structural eligibility on a private desktop, not Explorer's actual UI.
    # App windows may request a taskbar entry even when owned; implicit
    # candidates must be visible, unowned and neither tool nor no-activate.
    eligible = [w for w in windows if w["visible"] and
                ((w["ex"] & 0x40000) or (not w["owner"] and not (w["ex"] & 0x08000080)))]
    require([w["hwnd"] for w in eligible] == [s.d.hwnd],
            f"Expected exactly one taskbar-eligible window: {eligible}; all windows: {windows}")
    return windows

def taskbar_lifecycle(s):
    # WM_SYSCOMMAND is directed only to our own HWND on the inactive test desktop.
    is_iconic = api(C.WinDLL("user32", use_last_error=True), "IsIconic", W.BOOL, W.HWND)
    hwnd = s.d.hwnd
    require(s.win.post(hwnd, 0x0112, 0xF020, 0), "Cannot post SC_MINIMIZE")
    ng.await_observed("Rune minimized", lambda: is_iconic(hwnd))
    taskbar_identity(s)
    require(s.win.post(hwnd, 0x0112, 0xF120, 0), "Cannot post SC_RESTORE")
    ng.await_observed("Rune restored", lambda: not is_iconic(hwnd))
    taskbar_identity(s)
    s.click(145, 111)
    dialog = ng.await_observed("real Open chooser", s.modal, 9)
    require(s.wnd_owner(dialog[0], 4) == hwnd, "Open chooser is not owned by Rune")
    taskbar_identity(s)
    s.dismiss(dialog, 2)
    taskbar_identity(s)


def main(exe):
    exe=exe.resolve(strict=True);out=WORK/'evidence'/('native-entry-'+uuid.uuid4().hex)
    out.mkdir(parents=True,exist_ok=False)
    report={'pass':False,'exe_sha256':hashf(exe),'dll_sha256':hashf(exe.with_name('rune_bridge.dll')),'steps':[],'note':'No argument production entry, targeted HWND on private, inactive desktop; not global user input.'}; print(out,flush=True)
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop);prev=win.set_dpi(C.c_void_p(-4));s=None
        try:
            s=Session(win,exe,out/'native-session')
            from feature_module_witness import witness
            report["loaded_bridge"]=witness(s.d.process.pid,exe.with_name("rune_bridge.dll"))
            require(report["loaded_bridge"]["sha256"]==report["dll_sha256"],"Loaded DLL hash mismatch")
            report['taskbar_windows']=taskbar_identity(s)
            taskbar_lifecycle(s)
            report['taskbar_minimize_restore_and_owned_chooser']=True
            report['private_desktop']=desktop.name
            for w,h in ((940,640),(640,420),(1120,700)):
                probe(s,w,h,f'{w}x{h}',report['steps'],out)
            taskbar_identity(s)
            s.finished();s=None;report['pass']=True
        except BaseException as e:
            report['error']=repr(e)
            if s:
                try:s.d.frame().save(out/'failure.png')
                except Exception:pass
            raise
        finally:
            if s:s.abort()
            if prev:win.set_dpi(prev)
            (out/'report.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('exe',type=Path);main(a.parse_args().exe)
