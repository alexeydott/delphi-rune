"""Functional raster transport/restore oracle for first, middle and last live control, unrelated to FPS."""
import argparse, csv, ctypes as C, hashlib, json, statistics, sys, time
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__)
for o in ('root','exe','dll','out'): p.add_argument('--'+o,type=Path,required=True)
a=p.parse_args();out=a.out.resolve();out.mkdir();root=a.root.resolve(strict=True)
sys.path.insert(0,str(root/'tests/acceptance'))
from isolated_win32 import TestDesktop
from native_gui_probe import Demo,WindowSystem
def digest(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
result={'exe_sha256':digest(a.exe),'dll_sha256':digest(a.dll),'cases':[]}
def save(): (out/'raster.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
def measure(frame,scale,g,i):
 f=20.0/g;r,c=divmod(i,g);x=30+44*f*c;y=90+24*f*r
 # Spatially disjoint cell corridor covers the full journey. Integrate blue excess
 # over background (no threshold matching to one antialiasing edge or one pixel).
 mass=0.;moment=0.
 import math
 for yp in range(math.ceil((y-3*f)*scale-.5),math.ceil((y+15*f)*scale-.5)):
  for xp in range(math.ceil((x-1*f)*scale-.5),math.ceil((x+43*f)*scale-.5)):
   b=frame.pixel(xp,yp)[2];w=max(0,b-0x22)
   if w>3:mass+=w; moment+=w*((xp+.5)/scale-x)
 return (moment/mass if mass else None,mass)
def case(win,g):
 n=g*g;gt=20/g;sel=[0,n//2+g//2,n-1];scale=None
 tr=out/('g%d.csv'%g);flags=['--cpu','--grid',str(g),'--count',str(n),'--trace',str(tr),'--bridge-dll',str(a.dll.resolve())]
 with Demo(win,a.exe.resolve(),'Rune Animation - Bridge',out/('gui%d'%g),flags,metric_suffix=True) as d:
  d.start();d.watchdog.cancel();scale=d.scale()
  end=time.monotonic()+14
  while True:
   fr=d.frame();base=[measure(fr,scale,g,i) for i in sel]
   if all(x[0] is not None and x[1]>20 for x in base) and 'SoftwareCpu' in win.title(d.hwnd):break
   if time.monotonic()>=end:raise AssertionError(('initial raster',g,base))
   time.sleep(.075)
  d.click(76,36)
  observed=[];ok=[False]*len(sel);end=time.monotonic()+12
  while time.monotonic()<end:
   fr=d.frame();samples=[measure(fr,scale,g,i) for i in sel];x=[]
   for j,((center,mass),(bcenter,bmass)) in enumerate(zip(samples,base)):
    shift=None if center is None else center-bcenter;alpha=mass/bmass;x.append([shift,alpha])
    if shift is not None and shift>.25*20*gt and .12<alpha<.88:ok[j]=True
   observed.append(x)
   if all(ok):break
   time.sleep(.045)
  if not all(ok):raise AssertionError(('motion/alpha evidence',g,sel,ok,base,observed[:8],observed[-3:]))
  d.click(204,36);end=time.monotonic()+12
  while True:
   fr=d.frame();rst=[measure(fr,scale,g,i) for i in sel]
   if all(x is not None and abs(x-bx)<.18 and abs(y/by-1)<.06 for (x,y),(bx,by) in zip(rst,base)):break
   if time.monotonic()>=end:raise AssertionError(('reset did not restore raster',g,base,rst))
   time.sleep(.07)
  d.close()
 with tr.open(encoding='utf-8-sig',newline='') as h:rows=list(csv.reader(h))
 if [r[2] for r in rows if r[0]=='event']!=['start','stop'] or any(r[0]=='error' for r in rows) or not any(r[0]=='leg' and r[6]==str(n) for r in rows):raise AssertionError('missing real operations')
 return {'grid':g,'selected':sel,'dpi_scale':scale,'base':[list(x) for x in base],'observed_shift_dip_and_alpha':observed,'reset':[list(x) for x in rst],'trace_sha256':digest(tr),'meaning':'motion and opacity verified independently at first/center/last; Stop restored each. Not a performance run.'}
with TestDesktop() as desk:
 win=WindowSystem(desk);prev=win.set_dpi(C.c_void_p(-4))
 try:
  for g in (20,160):
   result['cases'].append(case(win,g));save();print('PASS',g,result['cases'][-1]['selected'],flush=True)
 finally:
  if prev:win.set_dpi(prev)
