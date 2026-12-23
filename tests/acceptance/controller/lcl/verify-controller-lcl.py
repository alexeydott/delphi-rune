"""Physical input acceptance for the Lazarus/GTK2 embedded controller binding."""
import argparse
import ctypes as C
from collections import Counter
import errno
import json
import os
from pathlib import Path
import re
import subprocess as S
import sys
import time
import hashlib
from PIL import ImageChops
HERE=Path(__file__).resolve().parent
REPO=next(p for p in (HERE,*HERE.parents) if (p/'build-linux.sh').is_file() and (p/'tests/acceptance/LinuxRibbonX11.py').is_file())
sys.path.insert(0,str(REPO/'tests/acceptance'))
from LinuxRibbonX11 import Window,bind
from verify_hybrid_lcl_x11 import capture,pulse,clipboard
TITLE="Rune controller - Lazarus GTK2"
def glyph_mask(pixels):
    """Foreground silhouettes relative to the local fill, independent of the current theme."""
    if not pixels:return ()
    bg=Counter(pixels).most_common(1)[0][0]
    def contrast(rgb):
        return max(abs(((rgb>>shift)&255)-((bg>>shift)&255)) for shift in (0,8,16))
    return tuple(contrast(rgb)>50 for rgb in pixels)

def native_ready(w,edit_roi,button_roi):
    # All three must be presented: the real Rune command icon AND native text in both GTK siblings.
    # A mapped XID (or three colors in the Rune half) routinely appears before GTK's first expose.
    return (sum(glyph_mask(w.pixels(18,43,39,40,2)))>=14
            and sum(glyph_mask(w.pixels(*edit_roi,1)))>=20
            and sum(glyph_mask(w.pixels(*button_roi,1)))>=20)

def focus_window(w):
    bind(w.x,'XSetInputFocus',C.c_int,C.c_void_p,C.c_ulong,C.c_int,C.c_ulong)(w.d,w.xid,2,0);w.sync(w.d,0)

def fresh_clipboard():
    # A separate GTK reader cannot return this verifier's cached GtkTextBuffer selection when
    # switching between a GtkTextView (native status memo) and a GtkEntry (document title).
    return S.check_output([sys.executable,'-B','-c',
        'from verify_hybrid_lcl_x11 import clipboard; print(clipboard(), end="")'],
        cwd=REPO/'tests'/'acceptance',text=True,timeout=4)

def read_entry(w,x,y,expected,reader=clipboard):
    # One physical click per focus transition. Only idempotent select/copy is replayed if GTK has
    # not yet processed the selection/focus change. Never retry a Ribbon/application action.
    w.click(x,y)
    start=time.monotonic();next_copy=start+.06;last=''
    while time.monotonic()-start<5:
        if w.proc.poll() is not None:raise AssertionError(f'{w.title}: example exited during native text readback')
        if time.monotonic()>=next_copy:
            pulse(w,'Control_L','a');pulse(w,'Control_L','c');next_copy=time.monotonic()+.35
        if time.monotonic()-start>.09:
            last=reader()
            if last==expected:return
        time.sleep(.025)
    raise AssertionError(f'{w.title}: expected GTK field {expected!r}, observed system clipboard {last!r} after one native click; XID {w.xid:#x}')

def run(exe,lib,out):
    out.mkdir(parents=True,exist_ok=True);exe,lib=exe.resolve(strict=True),lib.resolve(strict=True)
    if os.environ.get('PRIVATE_CONTROLLER_LCL')!='1':
        env={k:v for k,v in os.environ.items() if k not in ('DISPLAY','WAYLAND_DISPLAY','WAYLAND_SOCKET','DBUS_SESSION_BUS_ADDRESS','DBUS_SESSION_BUS_PID')}
        env['PRIVATE_CONTROLLER_LCL']='1'
        return S.run(['xvfb-run','-a','-s','-screen 0 1280x825x24 -dpi 96','dbus-run-session','--',sys.executable,'-B',str(Path(__file__).resolve()),
               '--exe',str(exe),'--lib',str(lib),'--out',str(out)],env=env).returncode
    assert re.fullmatch(r':\d+(\.0)?',os.environ['DISPLAY'])
    with Window(exe,[],TITLE,lib,out) as w:
        def read():
            # drvfs can transiently return ENODATA across the producer's atomic rename.
            # Only retry this IO race; no stale sample is accepted or written back.
            for attempt in range(5):
                try:
                    return json.loads(w.trace.read_text())
                except OSError as err:
                    if err.errno not in (errno.ENODATA,errno.EAGAIN) or attempt==4:
                        raise
                    time.sleep(.025)
        def expect(fn,desc):
            def take():
                # WSL/drvfs rename-over-existing can briefly make the filepath unavailable.
                try:s=read()
                except (FileNotFoundError,json.JSONDecodeError):return None
                return s if fn(s) else None
            return w.wait(take,desc)
        state=expect(lambda s:s['lifecycle'] and s['bound'] and s['frames']>0,'actual child Rune layer plus startup rollback/lifecycle tests')
        geom=S.check_output(['xwininfo','-id',str(w.xid)],text=True)
        size=tuple(int(re.search(r'^\s*'+v+r':\s*(\d+)',geom,re.M)[1]) for v in ('Width','Height'))
        im=lambda:capture(w,w.xid,size)
        base=im();base.save(out/'initial.png')
        w.wait(lambda:native_ready(w,(18,222,205,20),(357,224,114,20)),'mapped Rune command and both real GTK sibling widgets')
        read_entry(w,102,233,'Native GTK document')
        # A real Ribbon button, not a direct host command.
        w.click(42,66);a=expect(lambda s:s['applied']==1,'Rune Ribbon to GTK text');assert a['title']=='Written by Rune' and a['queue_checks']==1
        read_entry(w,102,233,'Written by Rune')
        for k in ('t','i','t','l','e'):w.key(k)
        read_entry(w,102,233,'title')
        w.key('F6');expect(lambda s:s['shortcut']==1,'pre-existing native F6 shortcut')
        w.click(407,233);e=expect(lambda s:s['native']==1,'native GTK edit/button to Rune Ribbon');assert e['title']=='title',e
        roi=(4,35,130,122);old=base.crop(roi)
        def different():
            img=im();p=img.crop(roi)
            changed=p.width*p.height-ImageChops.difference(old,p).convert('L').histogram()[0]
            return (img,changed) if changed>15 else None
        img,delta=w.wait(different,'actual native-to-Rune changed label pixels');img.save(out/'native-to-rune.png')
        w.click(64,170);err=expect(lambda s:s['errors']==1,'one deferred exception in GTK owner loop')
        assert err['error_class']=='ERuneDispatchError' and not err['error_inside_callback']
        w.click(201,170);expect(lambda s:s['guard']==1,'reentrant Close rejected, same binding active')
        w.click(554,233);after=expect(lambda s:s['rebound']==1 and s['bound'] and s['sid']!=state['sid'],'true binding teardown then new X11 child session')
        assert after['serial']>state['serial'] and after['errors']==1,after
        w.click(42,66);last=expect(lambda s:s['applied']==2,'reattached Ribbon still invokes exactly one callback')
        w.close();last=read();assert w.proc.returncode==0 and last['closing']
        # A second real app: the actual short public example has no test hooks, trace, or extra buttons.
        example=exe.with_name('RuneControllerLclExample')
        w.title='Rune Ribbon and Lazarus controls'
        demo=S.Popen([str(example)],cwd=out,env=w.env,stdout=S.DEVNULL,stderr=S.DEVNULL)
        try:
            w.proc=demo;w.xid=w.wait(w.window,'public native LCL + Rune example',12)
            # No original probe telemetry can establish readiness or focus in this new process.
            w.trace=out/'short-example.trace'
            assert str(lib) in {line.split(None,5)[5] for line in Path(f'/proc/{demo.pid}/maps').read_text().splitlines() if len(line.split(None,5))==6}
            w.wait(lambda:native_ready(w,(17,173,205,17),(365,176,126,16)), 'actual public Rune command plus native GTK edit/button')
            focus_window(w);read_entry(w,100,183,'Native document')
            w.click(42,66);read_entry(w,100,183,'Updated by Rune')
            # Edit contents through real GTK, then cause the native button to update the Rune caption.
            def caption():return glyph_mask(w.pixels(7,89,59,19,1))
            old_ex=caption()
            for k in ('a','l','p','h','a'):w.key(k)
            read_entry(w,100,183,'alpha')
            w.click(415,184)
            def caption_changed():
                delta=sum(x!=y for x,y in zip(old_ex,caption()))
                return delta if delta>15 else None
            ex_delta=w.wait(caption_changed,'changed glyphs in the real public Rune command caption (not hover fill)')
            w.close();assert demo.returncode==0
        finally:
            if demo.poll() is None:demo.terminate();demo.wait(6)
        # A failed first frame is asynchronous. Suppress Vulkan ICDs for this process only:
        # the ordinary GUI must display the real surface error, not claim that binding/painting succeeded.
        w.title='Rune Ribbon unavailable'
        absent=out/'nonexistent-vulkan-icd.json'
        assert not absent.exists(), 'negative test requires a nonexistent Vulkan driver file'
        negative_env=dict(w.env,VK_DRIVER_FILES=str(absent),VK_ICD_FILENAMES=str(absent))
        with (out/'short-example-surface.stderr').open('wb') as errlog:
            failed=S.Popen([str(example)],cwd=out,env=negative_env,stdout=S.DEVNULL,stderr=errlog)
            try:
                w.proc=failed;w.xid=w.wait(w.window,'visible public example surface failure',12)
                focus_window(w)
                error_text=('The embedded Ribbon needs GTK2/X11 and a working Vulkan compositor.\n'
                            'embed open failed (rune_bridge status -11): requested native surface/backend is unavailable')
                w.wait(lambda:sum(glyph_mask(w.pixels(17,173,205,17,1)))>=20
                       and sum(glyph_mask(w.pixels(18,213,510,37,2)))>=40,
                       'rendered native title and visible diagnostic text')
                read_entry(w,100,183,'Native document',fresh_clipboard)
                read_entry(w,112,226,error_text,fresh_clipboard)
                w.close();assert failed.returncode==0
            finally:
                if failed.poll() is None:failed.terminate();failed.wait(6)
        report={'status':'PASS','short_example_visible_surface_error':error_text,'mapped_so_sha256':hashlib.sha256(lib.read_bytes()).hexdigest(),'exe_sha256':hashlib.sha256(exe.read_bytes()).hexdigest(),'returned':last,
                'short_example_actual_clipboard':'Updated by Rune','short_example_initial_clipboard':'Native document','short_example_native_title':'alpha','short_example_visual_update':bool(ex_delta),'short_example_changed_caption_pixels':ex_delta,'label_changed_pixels':delta,'width_px':size[0],'height_px':size[1]}
        (out/'result.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))
    return 0
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--exe',type=Path,required=True);a.add_argument('--lib',type=Path,required=True);a.add_argument('--out',type=Path,required=True);v=a.parse_args()
    raise SystemExit(run(v.exe,v.lib,v.out.resolve()))
