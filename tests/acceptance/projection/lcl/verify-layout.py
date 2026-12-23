"""Differential: a real GTK2 form oracle versus pixels and XTest on a separate standalone Rune process."""
import argparse,ctypes as C,hashlib,json,os,re,subprocess as S,sys,time
from pathlib import Path
from PIL import Image,ImageChops,ImageDraw
HERE=Path(__file__).resolve().parent
REPO=next(p for p in (HERE,*HERE.parents) if (p/'tests/acceptance/LinuxRibbonX11.py').is_file())
sys.path.insert(0,str(REPO/'tests/acceptance'))
from LinuxRibbonX11 import Window,bind
from verify_hybrid_lcl_x11 import capture
NAMES='North South West East FixedNW MoveNE StretchEdit StretchV StretchBoth MoveSW MoveSE'.split()
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def read(f):
    try:return json.loads(f.read_text())
    except (FileNotFoundError,json.JSONDecodeError):return {}
def box(im,seed):
    # Independently segment the complete connected component at the specified interior sample.
    # We use its pixel bounds, never the size of the expected sample region.
    x,y=seed
    color=im.getpixel((x,y))
    ch=ImageChops.difference(im,Image.new('RGB',im.size,color)).split()
    mask=ImageChops.lighter(ch[0],ImageChops.lighter(ch[1],ch[2])).point([255]+[0]*255)
    ImageDraw.floodfill(mask,(x,y),128)
    return mask.point([255 if n==128 else 0 for n in range(256)]).getbbox(),color
def run(a):
    out=a.out.resolve();exe=a.exe.resolve(strict=True);lib=a.lib.resolve(strict=True);out.mkdir(parents=True,exist_ok=True)
    if not os.environ.get('RUNE_LCL_LAYOUT_PRIVATE'):
        env={k:v for k,v in os.environ.items() if k not in ('DISPLAY','WAYLAND_DISPLAY','WAYLAND_SOCKET','DBUS_SESSION_BUS_ADDRESS','DBUS_SESSION_BUS_PID')}
        env['RUNE_LCL_LAYOUT_PRIVATE']='1';env['GDK_DPI_SCALE']='1'
        S.run(['xvfb-run','-a','-s',f'-screen 0 1800x1050x24 -dpi {a.dpi}','dbus-run-session','--',sys.executable,'-B',
               str(Path(__file__).resolve()),'--dpi',str(a.dpi),'--out',str(out),'--exe',str(exe),'--lib',str(lib)],env=env,check=True,timeout=150)
        return
    assert re.fullmatch(r':\d+(?:\.0)?',os.environ['DISPLAY'])
    S.run(['xrdb','-merge','-'],input=f'Xft.dpi: {a.dpi}\n',text=True,check=True)
    env=dict(os.environ,RUNE_BRIDGE_LIB_PATH=str(lib),RUNE_CPU_FIRST='only',RUNE_UNIX_BACKEND='x11',XDG_CONFIG_HOME=str(out/'config'),XDG_CACHE_HOME=str(out/'cache'))
    ref=S.run([str(exe),'--oracle',str(out)],env=env,capture_output=True,text=True,timeout=30);assert ref.returncode==0,(ref.stdout,ref.stderr)
    native=read(out/'oracle.json');assert len(native)==5,native
    assert native[1]['rects']['MoveSE']!=native[0]['rects']['MoveSE'],'the GTK form oracle did not reflow'
    assert native[-1]['rects']==native[0]['rects'],'the GTK form did not restore its physical layout'
    rows=[];total=0;pressed=0;edits=0
    with Window(exe,['--gui',str(out)],'Lazarus responsive layout oracle',lib,out) as w:
        size=lambda:[int(re.search(r'^\s*'+v+r':\s*(\d+)',S.check_output(['xwininfo','-id',str(w.xid)],text=True),re.M)[1]) for v in ('Width','Height')]
        ow,oh=size();sx,sy=ow/620,oh/390
        resize=bind(w.x,'XResizeWindow',C.c_int,C.c_void_p,C.c_ulong,C.c_uint,C.c_uint)
        scene=read(out/'scene.json');assert scene['fmx_layout'] and not read(out/'state.json')['visible']
        for i,datum in enumerate(native):
            ppi=datum['ppi']; assert ppi==a.dpi,(a.dpi,ppi)
            ws,hs=datum['w'],datum['h'];expect=[round(ws*sx), round(hs*sy)]
            assert resize(w.d,w.xid,*expect);w.sync(w.d,0);w.wait(lambda:size()==expect,'resized X11 client')
            w.move(expect[0]+8,expect[1]+8);time.sleep(.15)
            im=capture(w,w.xid,expect).convert('RGB');im.save(out/f'layout-{i}.png')
            row={'logical_client':[ws,hs],'source_dpi':ppi,'rune_px':expect,'native_px':[datum['actual_width'],datum['actual_height']],'controls':{}}
            for name in NAMES:
                x,y,dx,dy=datum['rects'][name];lx=x*96/ppi*sx;ty=y*96/ppi*sy;rx=(x+dx)*96/ppi*sx;by=(y+dy)*96/ppi*sy
                seed=(round(rx-min(11,(rx-lx)/3)), round(ty+min(6,(by-ty)/3)))
                actual,fill=box(im,seed);error=max(abs(aa-bb) for aa,bb in zip(actual,[lx,ty,rx,by]))
                # The text input has a 1px frame outside its flat fill. Allow a physical pixel of GTK/Pascal rounding at 144dpi.
                assert error <= 1+max(sx,sy)*.71,(i,name,ppi,[lx,ty,rx,by],actual,fill,error)
                row['controls'][name]={'gtk_rect_px':datum['rects'][name],'rune_fill_bounds_px':actual,'max_edge_px':round(error,4)}
                total=max(total,error)
                if name!='StretchEdit':
                    # Use the newly painted edge on stretch/move cases, not a stale reference-origin click.
                    w.click(round(rx-min(12,(rx-lx)/3)),round((ty+by)/2));pressed+=1
                    w.wait(lambda:(lambda s:s.get('presses')==pressed and s.get('last')==name)(read(out/'state.json')),'authored '+name+' exactly once')
                else:
                    w.click(round(rx-9),round((ty+by)/2));w.key('End');w.key('x');edits+=1
                    w.wait(lambda:(lambda s:s.get('text')=='Field'+'x'*edits)(read(out/'state.json')),'editable stretched field -> LCL')
            rows.append(row)
        state=read(out/'state.json');assert not state['visible'] and state['presses']==50 and state['edits']==5 and state['text']=='Fieldxxxxx',state
        assert 'Hidden LCL layout blueprint' not in S.check_output(['xwininfo','-root','-tree'],text=True),'projected LCL reference was unexpectedly visible'
        w.close()
    r={'status':'PASS','render':'CPU / Rune standalone X11; separate real native Lazarus GTK2 reference','dpi':a.dpi,'scale':[sx,sy],
       'max_edge_error_window_px':round(total,4),'button_actions':pressed,'text_changes':edits,'state':state,'rows':rows,
       'exe_sha256':sha(exe),'so_sha256':sha(lib)}
    (out/'result.json').write_text(json.dumps(r,indent=2)+'\n')
    print(json.dumps({k:v for k,v in r.items() if k!='rows'}))
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--dpi',type=int,choices=(96,144),default=96);p.add_argument('--out',type=Path,required=True)
    p.add_argument('--exe',type=Path,required=True);p.add_argument('--lib',type=Path,default=REPO/'build/linux-x64/librune_bridge.so')
    run(p.parse_args())
