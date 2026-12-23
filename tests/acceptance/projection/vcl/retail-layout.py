"""Check the shipped VCL example: fixed/design frame vs responsive, resize the real input/button, and verify exact routed input."""
import argparse,ctypes as C,ctypes.wintypes as W,hashlib,importlib.util,json,os,subprocess,sys,time
from pathlib import Path
from PIL import Image,ImageChops
module=Path(__file__).with_name('responsive-proof.py');spec=importlib.util.spec_from_file_location('responsive_geometry',module)
g=importlib.util.module_from_spec(spec);spec.loader.exec_module(g)
def run():
 p=argparse.ArgumentParser()
 for n in ('exe','lib','capture-dll','out'):p.add_argument('--'+n,type=Path,required=True)
 a=p.parse_args();e=a.exe.resolve(strict=True);lib=a.lib.resolve(strict=True);cap=a.capture_dll.resolve(strict=True);out=a.out.resolve()
 out.mkdir(parents=True,exist_ok=False);os.environ['RUNE_BRIDGE_LIB_PATH']=str(lib)
 proof={'passed':False,'exe_sha':hashlib.file_digest(open(e,'rb'),'sha256').hexdigest(),'dll_sha':hashlib.file_digest(open(lib,'rb'),'sha256').hexdigest(),'runs':[]}
 try:
  for mode in ('fixed','responsive'):
   d=out/mode;nums=[510] if mode=='fixed' else [510,630,450,510];f={'mode':mode,'frames':[]};proof['runs'].append(f)
   with g.wd.Current() as desk:
    proc=desk.spawn(e,(['--fixed'] if mode=='fixed' else [])+['--gui',str(d)],str(e.parent));sysw=g.wd.WindowSystem(desk);old=sysw.set_dpi(C.c_void_p(-4));h=None
    try:
     def find():
      if proc.poll() is not None:raise RuntimeError('demo exited: '+str(proc.poll())+' '+((d/'failure.txt').read_text(encoding='utf-8-sig') if (d/'failure.txt').exists() else ''))
      return next((k for k,s in sysw.windows(proc.pid) if s=='VCL DFM projected by Rune'),None)
     h=g.wait(find,22);dpi=sysw.get_dpi(h);f['dpi']=dpi
     def own():assert proc.poll() is None and sysw.windows(proc.pid)==[(h,'VCL DFM projected by Rune')] and sysw.owner(h)==proc.pid
     own();dll=[m for m in g.wd.get_modules(proc) if m.name.lower()=='rune_bridge.dll'];assert len(dll)==1 and dll[0].samefile(lib)
     s=g.wait(lambda:g.load(d/'scene.json'));logical={}
     def visit(n,x,y):
      x+=n['x'];y+=n['y'];logical[n['name']]=[x,y,x+n['w'],y+n['h']]
      for ch in n.get('children',[]):visit(ch,x,y)
     visit(s,0,0);assert bool(s.get('fmx_layout',False))==(mode=='responsive')
     wr=g.api(C.windll.user32,'GetWindowRect',W.BOOL,W.HWND,C.POINTER(W.RECT));sp=g.api(C.windll.user32,'SetWindowPos',W.BOOL,W.HWND,W.HWND,C.c_int,C.c_int,C.c_int,C.c_int,W.UINT)
     def client():
      r=W.RECT();g.check_os(sysw.get_client(h,C.byref(r)),'Rune client');return r.right,r.bottom
     observed=None
     for k,wd in enumerate(nums):
      own();cw,ch=client();target=(round(wd*dpi/96),round(300*dpi/96));r=W.RECT();g.check_os(wr(h,C.byref(r)),'outer')
      g.check_os(sp(h,None,0,0,target[0]+r.right-r.left-cw,target[1]+r.bottom-r.top-ch,0x16),'resize owned window');g.wait(lambda:client()==target,5);time.sleep(.55)
      pp=d/f'frame-{k}.png';tick=int(subprocess.check_output([sys.executable,'-B',str(module),'--capture-one',str(cap),str(h),str(proc.pid),*[str(v) for v in target],str(pp)],timeout=14))
      nodes=[];shift=wd-510
      for id,klass in (('Draft','TEdit'),('Apply','TButton')):
       box=logical[id].copy()
       if id=='Apply':box[0]+=shift
       box[2]+=shift;nodes.append(dict(id=id,**{'class':klass},box=box))
      with Image.open(pp) as pic:observed=g.measure(pic,nodes,dpi/96)
      assert all(v['unique_region'] and max(map(abs,v['edge_errors_px']))<=max(2,dpi/96+.5) for v in observed.values()),(k,observed)
      f['frames'].append(dict(width_dip=wd,capture_qpc=tick,observed=observed))
     if mode=='responsive':
      def post(m,w,l):own();g.check_os(sysw.post(h,m,w,l),'post only to owned Rune window')
      def click(id):
       l,t,r,b=observed[id]['rune_observed_px'];xy=(round((t+b)/2)<<16)|round((l+r)/2)
       post(0x200,0,xy);time.sleep(.05);post(0x201,1,xy);time.sleep(.05);post(0x202,0,xy);time.sleep(.1)
      click('Draft');post(0x100,0x23,1);post(0x101,0x23,0xc0000001);post(0x102,ord('\u03a9'),1)
      g.wait(lambda:'\u03a9' in g.load(d/'state.json').get('title',''));click('Apply')
      def applied():
       st=g.load(d/'state.json');return st if st and st.get('status')=='Applied: '+st['title'] else None
      st=g.wait(applied);assert st['edits']==st['applies']==1 and st['events']==2 and st['vcl_shows']==0 and not st['vcl_window_visible'];f['events']=st
     own();sysw.post(h,0x10,0,0);assert proc.wait(12)==0
    finally:
     if h and proc.poll() is None and sysw.owner(h)==proc.pid:sysw.post(h,0x10,0,0)
     try:proc.wait(5)
     except subprocess.TimeoutExpired:proc.kill();proc.wait(5)
     proc.close();sysw.set_dpi(old)
  with Image.open(out/'fixed/frame-0.png') as fixed,Image.open(out/'responsive/frame-0.png') as resp:
   diff=ImageChops.difference(fixed.convert('RGB'),resp.convert('RGB'));proof['design_frame_rgb_diff_box']=diff.getbbox()
   # Owned client areas only; non-client and other windows are never captured.
   proof['design_frame_different_pixels']=sum(1 for px in diff.getdata() if px!=(0,0,0))
  for id in ('Draft','Apply'):
   assert proof['runs'][0]['frames'][0]['observed'][id]['rune_observed_px']==proof['runs'][1]['frames'][0]['observed'][id]['rune_observed_px']
  proof['passed']=True
 finally:(out/'receipt.json').write_text(json.dumps(proof,indent=2),encoding='utf8')
 print(json.dumps({k:proof[k] for k in ('passed','design_frame_different_pixels','design_frame_rgb_diff_box')}))
if __name__=='__main__':run()
