"""Measure only real sequential bridge submission and reset cost at a chosen grid density; not a three-mode FPS score."""
import argparse,csv,ctypes as C,json,sys,time
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--dll',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--root',type=Path,required=True);p.add_argument('--grid',type=int,required=True);p.add_argument('--count',type=int);a=p.parse_args()
g=a.grid;m=g*g if a.count is None else a.count
if not (20<=g<=160 and 1<=m<=g*g):p.error('invalid grid or count')
out=a.out.resolve();out.mkdir();src=a.root.resolve();sys.path.insert(0,str(src/'tests/acceptance'))
from isolated_win32 import TestDesktop
from native_gui_probe import WindowSystem,Demo,WM_CLOSE
tr=out/'app.csv'; flags=['--cpu','--grid',str(g),'--count',str(m),'--trace',str(tr),'--load','--bridge-dll',str(a.dll.resolve(strict=True))]
with TestDesktop() as desktop:
  w=WindowSystem(desktop);prev=w.set_dpi(C.c_void_p(-4))
  try:
    with Demo(w,a.exe.resolve(strict=True),'Rune Animation - Bridge',out/'win',flags,metric_suffix=True) as d:
      d.start()
      d.watchdog.cancel() # explicit bounded startup + close below; only kill the fixture we created
      end=time.monotonic()+35
      while 'active '+str(m)+'/'+str(g*g) not in w.title(d.hwnd):
        if time.monotonic()>end:raise AssertionError('no observed native frame before startup timeout')
        time.sleep(.025)
      time.sleep(2.4)
      d.post(WM_CLOSE);rc=d.process.wait(timeout=120)
      if rc!=0:raise AssertionError(('fixture exited',rc))
  finally:
    if prev:w.set_dpi(prev)
with tr.open(encoding='utf-8-sig',newline='') as h: rows=list(csv.reader(h))
meta={r[1]:r[2] for r in rows if r[0]=='meta'};freq=int(meta['qpc_frequency'])
if not any(r[0]=='leg' for r in rows) or any(r[0]=='error' for r in rows):raise AssertionError('incomplete trial')
def as_ms(t):return t*1000/freq
legs=[as_ms(int(r[5])-int(r[4])) for r in rows if r[0]=='leg']
outcome={'grid':g,'total':g*g,'active':m,'leg_submit_ms':legs,'reset_ms':[as_ms(int(r[3])-int(r[2])) for r in rows if r[0]=='reset'],'stable_whole_ms':[max(0,1000-z) for z in legs],'has_whole_scene_steady_interval_all_legs':all(z<1000 for z in legs)}
print(json.dumps(outcome));(out/'submit.json').write_text(json.dumps(outcome,indent=2),encoding='utf-8')
