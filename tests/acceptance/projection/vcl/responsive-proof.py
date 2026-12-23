from __future__ import annotations
import argparse,ctypes as C,ctypes.wintypes as W,hashlib,json,os,subprocess,sys,time
from pathlib import Path
from PIL import Image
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


import numpy as np
from scipy import ndimage
def load(path):
  try:return json.loads(path.read_text(encoding='utf-8-sig'))
  except (OSError,ValueError):return {}
def measure(image,nodes,scale):
  """Observe connected flat-color interiors. Native bounds only choose a near-center seed; edges are measured globally."""
  im=np.asarray(image.convert('RGB'),dtype=np.uint32);packed=(im[:,:,0]<<16)|(im[:,:,1]<<8)|im[:,:,2]
  colors={};claimed=set();results={};h,w=packed.shape
  for node in nodes:
    l,t,r,b=expected=[k*scale for k in node['box']]
    # Sample right of edit text regardless of focus; inside a real button, not at a styled corner.
    x=round((.38*l+.62*r) if node['class']=='TEdit' else (l+r)/2);y=round((t+b)/2)
    if not (2<=x<w-2 and 2<=y<h-2):raise AssertionError(('sample outside viewport',node['id'],expected,packed.shape))
    p=packed[y-2:y+3,x-2:x+3];v,count=np.unique(p,return_counts=True);v=int(v[count.argmax()])
    if v not in colors:
      labels,_=ndimage.label(packed==v);slices=ndimage.find_objects(labels);colors[v]=(labels,slices)
    labels,slices=colors[v];seed=labels[y-2:y+3,x-2:x+3][p==v];component=int(np.bincount(seed).argmax())
    if component==0:raise AssertionError(('no component',node['id']))
    ys,xs=slices[component-1];box=[xs.start,ys.start,xs.stop,ys.stop]
    results[node['id']]={'native_expected_screen_px':expected,'rune_observed_px':box,'edge_errors_px':[round(j-i,3) for i,j in zip(expected,box)],'interior_rgb':f'{v:06x}','unique_region':(v,component) not in claimed}
    claimed.add((v,component))
  return results
def run():
 p=argparse.ArgumentParser();p.add_argument('--exe',type=Path,required=True);p.add_argument('--lib','--bridge',dest='bridge',type=Path,required=True);p.add_argument('--capture-dll',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--ppi',nargs='+',type=int,default=[96,144,192]);a=p.parse_args()
 out=a.out.resolve();out.mkdir(parents=True,exist_ok=False);dll=a.bridge.resolve(strict=True);caplib=a.capture_dll.resolve(strict=True);exe=a.exe.resolve(strict=True);os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
 final={'passed':False,'dpi_scope':'source design/layout PPI varied, screen is one actual monitor; not a physical monitor transition','input':'targeted Win32 messages, no system cursor or global keyboard','oracle':'trusted normal hidden DFM form real bounds; independent WGC of standalone native Rune window','exe_sha':hashlib.file_digest(open(exe,'rb'),'sha256').hexdigest(),'dll_sha':hashlib.file_digest(open(dll,'rb'),'sha256').hexdigest(),'runs':[]}
 try:
  for ppi in a.ppi:
   loc=out/f'layout-{ppi}';loc.mkdir();o=loc/'native';g=loc/'rune'
   proc=subprocess.run([str(exe),'--oracle',str(o),str(ppi)],cwd=exe.parent,timeout=25)
   if proc.returncode:raise RuntimeError('native oracle: '+((o/'failure.txt').read_text(encoding='utf-8-sig') if (o/'failure.txt').exists() else str(proc.returncode)))
   native=load(o/'oracle.json');assert native['ppi']==ppi and native['shown']==0 and len(native['states'])==4
   detail={'source_ppi':ppi,'states':[]};final['runs'].append(detail)
   with wd.Current() as desktop:
    pr=desktop.spawn(exe,['--gui',str(g),str(ppi)],str(exe.parent));win=wd.WindowSystem(desktop);old=win.set_dpi(C.c_void_p(-4));hwnd=None
    try:
     def locate():
      if pr.poll() is not None:raise RuntimeError('compiled Rune demo exited: '+((g/'failure.txt').read_text(encoding='utf-8-sig') if (g/'failure.txt').exists() else str(pr.poll())))
      return next((h for h,s in win.windows(pr.pid) if s=='VCL responsive projection'),None)
     hwnd=wait(locate,25)
     def own():
      assert pr.poll() is None and win.owner(hwnd)==pr.pid and win.windows(pr.pid)==[(hwnd,'VCL responsive projection')],'window ownership changed'
     own();mods=[k for k in wd.get_modules(pr) if k.name.lower()=='rune_bridge.dll'];assert len(mods)==1 and mods[0].samefile(dll)
     dpi=win.get_dpi(hwnd);detail.update(screen_dpi=dpi,hwnd=hex(hwnd),pid=pr.pid)
     rect=api(C.windll.user32,'GetWindowRect',W.BOOL,W.HWND,C.POINTER(W.RECT));pos=api(C.windll.user32,'SetWindowPos',W.BOOL,W.HWND,W.HWND,C.c_int,C.c_int,C.c_int,C.c_int,W.UINT)
     def client():
      r=W.RECT();check_os(win.get_client(hwnd,C.byref(r)),'get owned Rune client');return (r.right,r.bottom)
     def post(m,w=0,l=0):own();check_os(win.post(hwnd,m,w,l),'target own standalone Rune window')
     def text(char,box,focus):
      if focus:
       x=round(.5*(box[0]+box[2]));y=round(.5*(box[1]+box[3]));point=(y<<16)|x;post(0x200,0,point);time.sleep(.07);post(0x201,1,point);time.sleep(.07);post(0x202,0,point);time.sleep(.10)
       post(0x100,0x23,1);post(0x101,0x23,0xc0000001)
      post(0x102,ord(char),1)
     time.sleep(.55)
     for k,ref in enumerate(native['states']):
      own();target=tuple(round(q*dpi/96) for q in ref['dip']);cw,ch=client();r=W.RECT();check_os(rect(hwnd,C.byref(r)),'window bounds')
      check_os(pos(hwnd,None,0,0,target[0]+r.right-r.left-cw,target[1]+r.bottom-r.top-ch,0x16),'resize only own Rune window')
      wait(lambda:client()==target,6);time.sleep(.45)
      path=loc/f'view-{k}.png';stamp=int(subprocess.check_output([sys.executable,'-B',str(Path(__file__)),'--capture-one',str(caplib),str(hwnd),str(pr.pid),*[str(q) for q in target],str(path)],timeout=15))
      with Image.open(path) as pic: boxes=measure(pic,ref['nodes'],dpi/ppi)
      assert len(boxes)==15
      row={'client_px':target,'capture_qpc':stamp,'controls':boxes};detail['states'].append(row)
      if k in (0,3):
       sentinel='\u03a9' if k==0 else '\u03a3';text(sentinel,boxes['StretchEdit']['native_expected_screen_px'],k==0)
       def observed():
        v=load(g/'state.json');return v if v and sentinel in v['text'] else None
       e=wait(observed,6);assert e['source_shows']==0 and e['source_visible']==False and e['edits']==(1 if k==0 else 2),e
       row['authoritative_edit']=e
     assert len({i['capture_qpc'] for i in detail['states']})==4
     post(0x10);assert pr.wait(12)==0;detail['closed_cleanly']=True
    finally:
     if hwnd and pr.poll() is None and win.owner(hwnd)==pr.pid:win.post(hwnd,0x10,0,0)
     try:pr.wait(5)
     except subprocess.TimeoutExpired:pr.kill();pr.wait(5)
     pr.close();win.set_dpi(old)
   worst=0;delta=0;duplicate_regions=0
   for row in detail['states']:
    for id,node in row['controls'].items():
     worst=max(worst,max(map(abs,node['edge_errors_px'])));duplicate_regions+=not node['unique_region']
     base=detail['states'][0]['controls'][id]['edge_errors_px'];delta=max(delta,max(abs(i-j) for i,j in zip(base,node['edge_errors_px'])))
   detail.update(max_raster_edge_error_px=worst,max_interstate_delta_error_px=delta,duplicate_components=duplicate_regions)
   if not (worst<=max(2,dpi/96+.5) and delta<=1 and duplicate_regions==0):raise AssertionError(('visible Rune vs actual VCL geometry differs',ppi,worst,delta,duplicate_regions))
  final['passed']=True
 finally:(out/'receipt.json').write_text(json.dumps(final,indent=2),encoding='utf8')
 print(json.dumps([{k:d[k] for k in ('source_ppi','screen_dpi','max_raster_edge_error_px','max_interstate_delta_error_px')} for d in final['runs']]))
if __name__=='__main__':run()
