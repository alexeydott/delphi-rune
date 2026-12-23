"""Exercise a real compiled Lazarus LFM projected into a standalone Rune X11 window."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess as S
import sys
import time
import tempfile
from PIL import Image, ImageChops

HERE = Path(__file__).resolve().parent
REPO = next(p for p in (HERE, *HERE.parents) if (p/'build-linux.sh').is_file() and (p/'tests/acceptance/LinuxRibbonX11.py').is_file())
sys.path.insert(0,str(REPO/'tests/acceptance'))
from LinuxRibbonX11 import Window
from verify_hybrid_lcl_x11 import capture,pulse
TITLE="LCL LFM projected by Rune"

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def read(path):
    return json.loads(path.read_text())

def verify(dpi,out,exe,lib):
    exe,lib=exe.resolve(strict=True),lib.resolve(strict=True); out.mkdir(parents=True,exist_ok=True)
    if not os.environ.get("LCL_PROJECTION_PRIVATE"):
        env={k:v for k,v in os.environ.items() if k not in ('DISPLAY','WAYLAND_DISPLAY','WAYLAND_SOCKET','DBUS_SESSION_BUS_ADDRESS','DBUS_SESSION_BUS_PID')}
        env['LCL_PROJECTION_PRIVATE']='1'; env['GDK_DPI_SCALE']='1'
        S.run(['xvfb-run','-a','-s',f'-screen 0 1600x950x24 -dpi {dpi}','dbus-run-session','--',
               sys.executable,'-B',str(Path(__file__).resolve()),'--dpi',str(dpi),'--out',str(out),'--exe',str(exe),'--lib',str(lib)],env=env,check=True)
        return
    assert re.fullmatch(r':\d+(\.0)?',os.environ['DISPLAY'])
    # GTK2 uses Xft DPI when available; set the resource ONLY on this temporary Xvfb.
    if dpi!=96: S.run(['xrdb','-merge','-'],input=f'Xft.dpi: {dpi}\n',text=True,check=True)
    env=dict(os.environ,RUNE_BRIDGE_LIB_PATH=str(lib),RUNE_CPU_FIRST='only',RUNE_UNIX_BACKEND='x11',
             XDG_CONFIG_HOME=str(out/'config'),XDG_CACHE_HOME=str(out/'cache'))
    hd=out/'headless';hd.mkdir(exist_ok=True)
    result=S.run([str(exe),'--self-test',str(hd)],env=env,text=True,capture_output=True)
    if result.returncode: raise AssertionError((result.returncode,result.stdout,result.stderr))
    head=read(hd/'state.json'); scene=read(hd/'scene.json')
    def walk(n,px=0,py=0):
        x=px+n.get('x',0); y=py+n.get('y',0)
        yield n['name'],(n,x,y)
        for c in n.get('children',[]): yield from walk(c,x,y)
    nodes=dict(walk(scene))
    assert list(nodes.keys())[0]=='Blueprint',nodes.keys()
    assert head['edits']==1 and head['toggles']==1 and head['applies']==1 and head['forbidden']==0 and not head['lcl_visible'],head
    assert nodes['Draft'][0]['text']=='Blueprint title' and nodes['Draft'][0]['max_length']==32
    assert not nodes['HiddenGroup'][0]['visible'] and nodes['HiddenButton'][0]['visible']
    assert not nodes['DisabledGroup'][0]['enabled'] and nodes['BlockedButton'][0]['enabled']
    assert nodes['Apply'][0]['kind']=='button' and nodes['Included'][0]['kind']=='checkbox'
    for name,expected in {'Draft':(16,42,302,28),'Apply':(336,42,112,30),'Included':(16,91,200,28),'Details':(16,140,430,28)}.items():
        assert all(abs(nodes[name][0][key]-expected[i])<=0.5 for i,key in enumerate(('x','y','w','h'))),(dpi,name,nodes[name])
    assert abs(scene['w']-head['width']*96/head['source_dpi'])<.01
    im0,im1=[Image.open(hd/j).convert('RGB') for j in ('before.png','after.png')]
    assert im0.size==im1.size==(510,300)
    assert ImageChops.difference(im0,im1).getbbox(), 'same headless frames'
    actual=out/'actual';actual.mkdir(exist_ok=True)
    with Window(exe,['--gui',str(actual)],TITLE,lib,actual) as w:
        geom=S.check_output(['xwininfo','-id',str(w.xid)],text=True)
        width,height=(int(re.search(r'^\s*'+key+r':\s*(\d+)',geom,re.M)[1]) for key in ('Width','Height'))
        # Use actual standalone-window client dimensions rather than a guessed OS DPI factor.
        scale_x=width/510;scale_y=height/300
        nodes=dict(walk(read(actual/'scene.json')))
        def check(checker,description):
            return w.wait(lambda:(lambda v:v if checker(v) else None)(read(actual/'state.json')),description)
        def click(name):
            n,x,y=nodes[name];w.click(round((x+n['w']*.42)*scale_x),round((y+n['h']*.50)*scale_y))
        def clip(name):
            n,x,y=nodes[name];return tuple(round(v) for v in (x*scale_x,y*scale_y,(x+n['w'])*scale_x,(y+n['h'])*scale_y))
        def ui_im():return capture(w,w.xid,(width,height))
        base=ui_im();base.save(actual/'initial.png');initial=read(actual/'state.json')
        assert initial['applies']==0 and initial['edits']==0 and initial['toggles']==0 and not initial['lcl_visible'],initial
        assert initial['screen_dpi']==dpi,(dpi,initial)
        assert abs(scene['w']-510)<1 and abs(scene['h']-300)<1 and abs(initial['width']*96/initial['source_dpi']-510)<1 and abs(initial['height']*96/initial['source_dpi']-300)<1,(scene['w'],scene['h'],initial)
        order=[]
        click('Draft'); w.key('End');w.key('x')
        s=check(lambda v:v['title']=='Blueprint titlex','one real Rune key into authored LCL edit')
        assert s['edits']==1 and s['status']=='Edited: Blueprint titlex',s
        order.append('edit')
        click('Included');s=check(lambda v:v['checked'],'one real Rune checkbox change into LCL');assert s['toggles']==1,s
        order.append('checkbox')
        prior=ui_im().crop(clip('Details'))
        click('Apply');s=check(lambda v:v['applies']==1,'one Rune press into compiled LCL OnClick')
        assert s['edits']==s['toggles']==s['applies']==1 and s['events']==3 and s['status']=='Applied: Blueprint titlex',s
        def new_pixels():
            wait_img=ui_im();roi=wait_img.crop(clip('Details')); changed=roi.width*roi.height-ImageChops.difference(roi,prior).convert('L').histogram()[0]
            return (wait_img,changed) if changed>30 else None
        final,changed=w.wait(new_pixels,'updated outgoing LCL state reached Rune label pixels')
        final.save(actual/'applied.png');order.append('press')
        click('HiddenButton');click('BlockedButton');time.sleep(.15)
        s=read(actual/'state.json');assert s['edits']==s['toggles']==s['applies']==1 and s['events']==3 and s['forbidden']==0 and s['lcl_shows']==0 and not s['lcl_visible'],s
        wins=S.check_output(['xwininfo','-root','-tree'],text=True)
        assert TITLE in wins and 'Hidden LCL projection fixture' not in wins,wins
        w.close();assert w.proc.poll()==0
        # Also start the default no-argument binary: no report in cwd and no GTK form.
        with tempfile.TemporaryDirectory(dir=out) as temporary:
            empty=Path(temporary)
            default=S.Popen([str(exe)],cwd=empty,env=env,stdout=S.DEVNULL,stderr=S.DEVNULL)
            try:
                w.proc=default;w.xid=w.wait(w.window,'default standalone projected window',12)
                assert not list(empty.iterdir()),list(empty.iterdir())
                w.close()
                assert default.returncode==0 and not list(empty.iterdir())
            finally:
                if default.poll() is None:
                    default.terminate();default.wait(5)
        receipt={'status':'PASS','toolkit':'FPC 3.2.2 / Lazarus GTK2 / X11','dpi':dpi,'source_layout_ppi':initial['source_dpi'],'x11_client_px':[width,height],
                 'events':order,'no_arg_clean_launch':True,'lcl':s,'label_changed_pixels':changed,'mapped_library_sha256':digest(lib),'exe_sha256':digest(exe),
                 'screenshot_sha256':digest(actual/'applied.png'),'headless_geometry':[scene['w'],scene['h']]}
        (out/'result.json').write_text(json.dumps(receipt,indent=2)+'\n');print(json.dumps(receipt))
if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--dpi',type=int,choices=(96,144),default=96);ap.add_argument('--out',type=Path,required=True)
    ap.add_argument('--exe',type=Path,default=REPO/'build/linux-x64/RuneProjectionLcl')
    ap.add_argument('--lib',type=Path,default=REPO/'build/linux-x64/librune_bridge.so')
    a=ap.parse_args();verify(a.dpi,a.out.resolve(),a.exe,a.lib)
