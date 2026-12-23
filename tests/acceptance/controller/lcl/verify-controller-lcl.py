"""Physical input acceptance for the Lazarus/GTK2 embedded controller binding."""
import argparse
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
from LinuxRibbonX11 import Window
from verify_hybrid_lcl_x11 import capture,pulse,clipboard
TITLE="Rune controller - Lazarus GTK2"
def run(exe,lib,out):
    out.mkdir(parents=True,exist_ok=True);exe,lib=exe.resolve(strict=True),lib.resolve(strict=True)
    if os.environ.get('PRIVATE_CONTROLLER_LCL')!='1':
        env={k:v for k,v in os.environ.items() if k not in ('DISPLAY','WAYLAND_DISPLAY','WAYLAND_SOCKET','DBUS_SESSION_BUS_ADDRESS','DBUS_SESSION_BUS_PID')}
        env['PRIVATE_CONTROLLER_LCL']='1'
        return S.run(['xvfb-run','-a','-s','-screen 0 1280x825x24 -dpi 96','dbus-run-session','--',sys.executable,'-B',str(Path(__file__).resolve()),
               '--exe',str(exe),'--lib',str(lib),'--out',str(out)],env=env).returncode
    assert re.fullmatch(r':\d+(\.0)?',os.environ['DISPLAY'])
    with Window(exe,[],TITLE,lib,out) as w:
        def read():return json.loads(w.trace.read_text())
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
        # A real Ribbon button, not a direct host command.
        w.click(42,66);a=expect(lambda s:s['applied']==1,'Rune Ribbon to GTK text');assert a['title']=='Written by Rune' and a['queue_checks']==1
        w.click(102,233);time.sleep(.1);pulse(w,'Control_L','a');pulse(w,'Control_L','c');time.sleep(.13)
        w.wait(lambda:clipboard()=='Written by Rune','real GTK edit focused / native clipboard');
        for k in ('t','i','t','l','e'):w.key(k)
        time.sleep(.08);pulse(w,'Control_L','a');pulse(w,'Control_L','c');time.sleep(.13)
        w.wait(lambda:clipboard()=='title','actual edited GTK entry');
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
        w.close();assert w.proc.returncode==0 and read()['closing']
        # A second real app: the actual short public example has no test hooks, trace, or extra buttons.
        example=exe.with_name('RuneControllerLclExample')
        w.title='Rune Ribbon and Lazarus controls'
        demo=S.Popen([str(example)],cwd=out,env=w.env,stdout=S.DEVNULL,stderr=S.DEVNULL)
        try:
            w.proc=demo;w.xid=w.wait(w.window,'public native LCL + Rune example',12)
            w.wait(lambda:len(set(w.pixels(0,0,220,135)))>=3,'public example Rune paint')
            w.click(42,66);time.sleep(.12);w.click(100,183);time.sleep(.1);pulse(w,'Control_L','a');pulse(w,'Control_L','c')
            w.wait(lambda:clipboard()=='Updated by Rune','actual GTK clipboard readback after the example Ribbon click')
            # Edit contents through real GTK, then cause the native button to update the Rune caption.
            old_ex=w.pixels(12,37,113,82,1)
            for k in ('a','l','p','h','a'):w.key(k)
            w.click(415,184)
            ex_delta=w.wait(lambda:(lambda seq:sum(x!=y for x,y in zip(seq,old_ex)))(w.pixels(12,37,113,82,1))>15,'example native-to-Rune update')
            w.close();assert demo.returncode==0
        finally:
            if demo.poll() is None:demo.terminate();demo.wait(6)
        report={'status':'PASS','mapped_so_sha256':hashlib.sha256(lib.read_bytes()).hexdigest(),'exe_sha256':hashlib.sha256(exe.read_bytes()).hexdigest(),'returned':last,
                'short_example_actual_clipboard':'Updated by Rune','short_example_visual_update':bool(ex_delta),'label_changed_pixels':delta,'width_px':size[0],'height_px':size[1]}
        (out/'result.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))
    return 0
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--exe',type=Path,required=True);a.add_argument('--lib',type=Path,required=True);a.add_argument('--out',type=Path,required=True);v=a.parse_args()
    raise SystemExit(run(v.exe,v.lib,v.out.resolve()))
