from pathlib import Path
import argparse,ctypes as C,time,sys,csv,json
from ctypes import wintypes as W
p=argparse.ArgumentParser(description='Probe a real Win64 animation window in an isolated desktop; not a comparative timing measurement.')
p.add_argument('--root',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--exe',type=Path,required=True);p.add_argument('--dll',type=Path,required=True);p.add_argument('--renderer',choices=('cpu','gpu','auto'),default='cpu');p.add_argument('--expect-class',default='')
a=p.parse_args();r=a.root.resolve(strict=True);exe=a.exe.resolve(strict=True);dll=a.dll.resolve(strict=True);out=a.out.resolve();out.mkdir();print(out,flush=True)
sys.path.insert(0,str(r/'tests/acceptance'));from isolated_win32 import TestDesktop,api
from native_gui_probe import WindowSystem,Demo
u=C.WinDLL('user32',use_last_error=True); show=api(u,'ShowWindowAsync',W.BOOL,W.HWND,C.c_int)
vis=api(u,'IsWindowVisible',W.BOOL,W.HWND);icon=api(u,'IsIconic',W.BOOL,W.HWND)
def cmd(hwnd,value):
    if not show(hwnd,value):raise C.WinError(C.get_last_error())
    pred={0:lambda:not vis(hwnd),6:lambda:icon(hwnd),9:lambda:bool(vis(hwnd)) and not icon(hwnd),5:lambda:bool(vis(hwnd))}[value]
    deadline=time.monotonic()+2
    while not pred():
        if time.monotonic()>deadline:raise AssertionError(('show',value))
        time.sleep(.01)
k=C.WinDLL('kernel32',use_last_error=True);proc_times=api(k,'GetProcessTimes',W.BOOL,W.HANDLE,*([C.POINTER(C.c_uint64)]*4))
def cputime(handle):
    times=[C.c_uint64() for _ in range(4)]
    if not proc_times(handle,*[C.byref(t) for t in times]): raise C.WinError(C.get_last_error())
    return (times[2].value+times[3].value)/10_000 # milliseconds
cpu_samples=[]
def hidden_sample(d,hide,restore,span):
    cmd(d.hwnd,hide);v=bool(vis(d.hwnd));i=bool(icon(d.hwnd));assert (hide==0 and not v and not i) or (hide==6 and i),('incorrect hidden state',hide,v,i);time.sleep(.35);a=cputime(d.process.handle);t=time.monotonic();time.sleep(span-.35);z=cputime(d.process.handle);cpu_samples.append(dict(command=hide,visible=v,iconic=i,stable_s=round(time.monotonic()-t,3),process_cpu_ms=z-a));cmd(d.hwnd,restore)
trace=out/'app.csv'; flags=['--'+a.renderer,'--count','40','--load','--trace',str(trace),'--bridge-dll',str(dll)]
with TestDesktop() as desktop:
  w=WindowSystem(desktop);prev=w.set_dpi(C.c_void_p(-4))
  try:
    with Demo(w,exe,'Rune Animation - Bridge',out/'win',flags,metric_suffix=True) as d:
      d.start()
      hidden_sample(d,0,5,.9);time.sleep(1.6)
      hidden_sample(d,6,9,2.4);time.sleep(1.55)
      hidden_sample(d,0,5,2.4);time.sleep(1.35)
      if a.renderer=='cpu':
        def pose():
            f=d.frame()
            return tuple(f.pixel(*d.physical(x,95)) for x in range(30,68))
        left=pose();time.sleep(.23);right=pose();assert left!=right,'restored scene did not move'
      hidden_sample(d,0,5,1.9);time.sleep(1.15)
      d.click(204,36);time.sleep(.1);d.close()
  finally:
    if prev:w.set_dpi(prev)
with trace.open(encoding='utf-8-sig',newline='') as f: rows=list(csv.reader(f))
group=lambda key:[x for x in rows if x[0]==key]
v=group('visibility');ev=group('event');legs=group('leg');frames=group('frame')
freq=int([r0[2] for r0 in group('meta') if r0[1]=='qpc_frequency'][0])
assert not group('error') and len(v)==8 and [x[2] for x in v]==['0','1']*4,(v,group('error'))
assert len(ev)==2 and ev[0][2]=='start' and ev[1][2]=='stop',ev
assert int(ev[0][1])>=int(v[1][1]),('load ran before visible',ev,v)
classes=[b[2] for b in group('backend')]
if a.expect_class:assert a.expect_class in classes,('wrong actual backend',classes)
print('CPU windows',cpu_samples,'actual backends',classes,flush=True)
proof=[]
for j,(v0,z) in enumerate(zip(v[::2],v[1::2])):
    begin,end=int(v0[1]),int(z[1])
    hidden_legs=[l for l in legs if begin<=int(l[4])<end]
    hidden_frame=[x for x in frames if begin+freq//4<=int(x[1])<end-freq//50]
    assert not hidden_legs and not hidden_frame,(begin,end,hidden_legs,hidden_frame[:5],len(hidden_frame))
    next_hide=int(v[(j+1)*2][1]) if (j+1)*2<len(v) else int(ev[1][1])
    restored=[f for f in frames if end<=int(f[1])<next_hide]
    assert len(restored)>=2,'no completed stream after restore'
    proof.append(dict(hidden_s=(end-begin)/freq,hidden_drawn=len(hidden_frame),hidden_submissions=len(hidden_legs),resumed_drawn=len(restored)))
(out/'visibility-proof.json').write_text(json.dumps({'actual_backends':classes,'samples':cpu_samples,'intervals':proof},indent=2),encoding='utf-8')
print('PASS hidden cold autostart, minimize, two active hides and restored frame streams',proof,flush=True)