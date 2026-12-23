"""Trusted VCL DFM projection: only our own native Rune HWND gets messages and compositor capture."""
from __future__ import annotations
import argparse,ctypes as C,ctypes.wintypes as W,hashlib,json,os,subprocess,sys,time
from pathlib import Path
from PIL import Image, ImageChops
stage=Path(__file__).resolve().parent
repo=next(p for p in stage.parents if (p/'delphi/RuneBridge.pas').is_file())

def wait(fn,seconds=10):
 end=time.monotonic()+seconds
 while time.monotonic()<end:
  result=fn()
  if result:return result
  time.sleep(.045)
 raise TimeoutError(getattr(fn,'__name__',repr(fn)))
def cap(dll,hwnd,pid,w,h,path):
 awareness=C.windll.user32.SetThreadDpiAwarenessContext;awareness.argtypes=[C.c_void_p];awareness.restype=C.c_void_p
 assert awareness(C.c_void_p(-4)), "WGC observer needs per-monitor V2 coordinates"
 lib=C.CDLL(str(dll));lib.wgc_start.argtypes=[C.c_void_p,C.c_uint32,C.POINTER(C.c_void_p)];lib.wgc_start.restype=C.c_int32
 lib.wgc_read.argtypes=[C.c_void_p,C.c_void_p,C.c_int,C.c_int,C.POINTER(C.c_int64),C.POINTER(C.c_int)]
 lib.wgc_read.restype=C.c_int32;lib.wgc_close.argtypes=[C.c_void_p];lib.wgc_close.restype=None
 handle=C.c_void_p();rc=lib.wgc_start(hwnd,pid,C.byref(handle))
 if rc:raise OSError('WGC start %08x'%(rc&0xffffffff))
 try:
  raw=C.create_string_buffer(3*w*h);tick=C.c_int64();fresh=C.c_int()
  def frame():
   code=lib.wgc_read(handle,raw,w,h,C.byref(tick),C.byref(fresh))
   if code and (code&0xffffffff)!=0x800700e8: raise OSError('WGC read %08x'%(code&0xffffffff))
   return code==0 and tick.value>0
  wait(frame,4);Image.frombytes('RGB',(w,h),raw.raw).save(path);print(tick.value)
 finally:lib.wgc_close(handle)
if __name__=='__main__' and len(sys.argv)>1 and sys.argv[1]=='--capture-one':
 _,_,d,h,p,x,y,o=sys.argv;cap(Path(d),int(h),int(p),int(x),int(y),Path(o));sys.exit(0)

sys.path[:0]=[str(repo/'benchmarks/rune-compare'),str(repo/'tests/acceptance')]
import win_driver as wd
from isolated_win32 import api,check_os

def run():
 args=argparse.ArgumentParser();args.add_argument('--exe',type=Path,required=True);args.add_argument('--bridge',type=Path,required=True)
 args.add_argument('--capture-dll',type=Path,required=True);args.add_argument('--out',type=Path,required=True)
 a=args.parse_args();dll=a.bridge.resolve(strict=True);capture=a.capture_dll.resolve(strict=True);exe=a.exe.resolve(strict=True);out=a.out.resolve()
 out.mkdir(parents=True,exist_ok=False);os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
 result={'passed':False,'input':'targeted Win32 mouse/key/committed text messages, not global SendInput','capture':'Windows Graphics Capture of native Rune HWND, never monitor'}
 def load(name):
  try:return json.loads((out/name).read_text(encoding='utf-8-sig'))
  except (OSError,ValueError):return {}
 with wd.Current() as desktop:
  current=desktop.spawn(exe,['--gui',str(out)],str(exe.parent))
  win=wd.WindowSystem(desktop);prev=win.set_dpi(C.c_void_p(-4));hwnd=None
  try:
   def found():
    if current.poll() is not None:raise RuntimeError('demo exited before window: '+str(current.poll()))
    return next((h for h,title in win.windows(current.pid) if title=='VCL DFM projected by Rune'),None)
   hwnd=wait(found,25)
   def own():
    assert current.poll() is None and win.owner(hwnd)==current.pid
    assert win.windows(current.pid)==[(hwnd,'VCL DFM projected by Rune')],'an additional visible native window appeared'
   own()
   mods=[p for p in wd.get_modules(current) if p.name.lower()=='rune_bridge.dll'];assert len(mods)==1 and mods[0].samefile(dll)
   result['dll_sha256']=hashlib.file_digest(open(dll,'rb'),'sha256').hexdigest()
   dpi=win.get_dpi(hwnd)
   r=W.RECT();check_os(win.get_client(hwnd,C.byref(r)),'Rune client rect');cw,ch=r.right,r.bottom
   result.update(hwnd=hex(hwnd),pid=current.pid,dpi=dpi,client_pixels=[cw,ch],visible_top_levels=[t for _,t in win.windows(current.pid)])
   seen=wait(lambda:load('scene.json'));assert seen['kind']=='form';coords={}
   def visit(n,x=0,y=0):
    x+=n.get('x',0);y+=n.get('y',0);coords[n['name']]=[x+n['w']/2,y+n['h']/2]
    for c in n.get('children',[]):visit(c,x,y)
   visit(seen)
   def post(m,w=0,l=0):
    own();check_os(win.post(hwnd,m,w,l),'post to owned Rune window')
   def click(id):
    x,y=(round(v*dpi/96) for v in coords[id]);assert 0<x<cw and 0<y<ch
    point=(y<<16)|x;post(0x200,0,point);time.sleep(.06);post(0x201,1,point);time.sleep(.06);post(0x202,0,point);time.sleep(.08)
   def observe(label):
    own();path=out/(label+'.png')
    tick=int(subprocess.check_output([sys.executable,'-B',str(Path(__file__)),'--capture-one',str(capture),str(hwnd),str(current.pid),str(cw),str(ch),str(path)],timeout=13))
    result.setdefault('capture_ticks',{})[label]=tick;return Image.open(path).convert('RGB')
   time.sleep(.6);b=observe('01-project')
   assert len(b.getcolors(maxcolors=cw*ch))>30,'empty Rune surface'
   def state(pred):
    def check():
     s=load('state.json');return s if s and pred(s) else None
    return wait(check,6)
   s0=state(lambda s:not s['vcl_window_visible'] and not s['vcl_shows'])
   click('HiddenButton');click('BlockedButton');sd=state(lambda s:s['events']==s0['events'])
   assert sd['forbidden']==0 and not sd['vcl_window_visible']
   click('Draft');post(0x100,0x23,1);post(0x101,0x23,0xc0000001);post(0x102,ord('\u03a9'),1)
   s1=state(lambda s:'\u03a9' in s['title']);assert s1['edits']==1 and s1['events']==1
   click('Included');s2=state(lambda s:s['checked']);assert s2['toggles']==1 and s2['events']==2
   click('Apply');s3=state(lambda s:s['status']=='Applied: '+s['title'])
   assert s3['applies']==1 and s3['events']==3 and not s3['vcl_shows'] and not s3['vcl_window_visible']
   time.sleep(.4);e=observe('02-applied')
   # The label is not a native VCL window; sample only the projected Rune label's own bounds.
   x,y=coords['Details'];n=next(n for n in seen['children'][0]['children'] if n['name']=='Details')
   box=tuple(round(v*dpi/96) for v in (x-n['w']/2,y-n['h']/2,x+n['w']/2,y+n['h']/2))
   d=ImageChops.difference(b.crop(box),e.crop(box));m=ImageChops.lighter(ImageChops.lighter(d.getchannel('R'),d.getchannel('G')),d.getchannel('B'))
   changed=m.width*m.height-m.histogram()[0];assert changed>100,('stale projected label pixels',changed)
   result['changed_label_pixels']=changed;result['final']=s3
   assert result['capture_ticks']['02-applied']>result['capture_ticks']['01-project']
   post(0x10);assert current.wait(10)==0;result['passed']=True
  finally:
   if hwnd and current.poll() is None and win.owner(hwnd)==current.pid:win.post(hwnd,0x10,0,0)
   try:current.wait(5)
   except subprocess.TimeoutExpired:current.kill();current.wait(5);result['passed']=False
   result['exit']=current.poll();current.close();win.set_dpi(prev)
   (out/'gui-evidence.json').write_text(json.dumps(result,ensure_ascii=True,indent=2))
 print(out/'gui-evidence.json')
if __name__=='__main__':run()