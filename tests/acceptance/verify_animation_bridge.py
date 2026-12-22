"""Functional Win64 validation only. Captures repeatedly; never use its FPS for comparisons."""
import argparse
from pathlib import Path
import ctypes as C, csv, json, statistics, sys, time, uuid
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--exe',type=Path,required=True,help='RuneAnimationBridge.exe')
p.add_argument('--dll',type=Path,required=True,help='matching bench-telemetry rune_bridge.dll')
p.add_argument('--evidence',type=Path,required=True,help='new output directory')
p.add_argument('--root',type=Path,help='existing Rune-FMX root (for shared stock GUI test helpers)')
args=p.parse_args()
root=args.root.resolve() if args.root else next((d for d in Path(__file__).resolve().parents if (d/'tests/acceptance/native_gui_probe.py').is_file()),None)
if root is None: p.error('supply --root when running outside the project')
sys.path.insert(0,str(root/'tests'/'acceptance'))
from isolated_win32 import TestDesktop
from native_gui_probe import Demo, WindowSystem
exe=args.exe.resolve(strict=True);dll=args.dll.resolve(strict=True);out=args.evidence.resolve()
if not exe.is_file() or not dll.is_file():p.error('supply existing executable and DLL')
out.mkdir()
bg=(0x15,0x1a,0x22); fill=(0x58,0xb6,0xc7)
print(out,flush=True)
def require(cond,msg):
    if not cond: raise AssertionError(msg)
def case(ws,n,auto):
    trace=out/f'{n}.csv'
    args=['--cpu','--count',str(n),'--trace',str(trace),'--bridge-dll',str(dll)]
    if auto:args+=['--load']
    with Demo(ws,exe,'Rune Animation - Bridge',out/f'shots-{n}',args,metric_suffix=True) as d:
        d.start()
        require(d.logical_size()==(960,600),('client',d.logical_size()))
        deadline=time.monotonic()+3
        # All windows must show a first painted frame, including an auto-started one.
        while True:
            probe=d.frame()
            if probe.pixel(*d.physical(35,90+24*19+5))==fill:break
            if time.monotonic()>=deadline: raise AssertionError('No initial painted grid')
            time.sleep(.025)
        if not auto:
            deadline=time.monotonic()+2;first=None
            while time.monotonic()<deadline:
                f=d.frame()
                if f.pixel(*d.physical(35,95))==fill: first=f;break
                time.sleep(.025)
            require(first is not None,('no initial cell',f.pixel(*d.physical(35,95))))
            d.click(76,36)
        deadline=time.monotonic()+2.65
        observed=[]
        while time.monotonic()<deadline:
            f=d.frame()
            row=[f.pixel(*d.physical(x,95)) for x in (31,35,43,51,59)];observed.append(row)
            if n<400:
                j=n; x=30+44*(j%20)+5;y=90+24*(j//20)+5
                require(f.pixel(*d.physical(x,y))==fill,('inactive cell changed',j))
            time.sleep(.09)
        require(any(row[0]==bg and any(x!=bg and x!=fill for x in row[1:]) for row in observed),('motion and opacity not simultaneously visible',n,observed[:6]))
        title=ws.title(d.hwnd)
        require('SoftwareCpu' in title and 'FPS drawn' in title,title)
        d.click(204,36);time.sleep(.35)
        f=d.frame(); require(f.pixel(*d.physical(35,95))==fill and f.pixel(*d.physical(52,95))==bg,('stop reset',f.pixel(*d.physical(35,95)),f.pixel(*d.physical(52,95))))
        d.close()
    with trace.open(encoding='utf-8-sig',newline='') as f: rows=list(csv.reader(f))
    require(not any(r[0]=='error' for r in rows),[r for r in rows if r[0]=='error'])
    get=lambda key:[r for r in rows if r[0]==key]
    fr=get('frame');ev=get('event');legs=get('leg');bounds=get('submit_bounds');freq=int(dict((r[1],r[2]) for r in get('meta'))['qpc_frequency'])
    require(len(ev)==2 and [r[2] for r in ev]==['start','stop'] and {r[3] for r in ev}=={'1'},ev)
    require(len(legs)>=3 and [r[3] for r in legs[:3]]==['forward','reverse','forward'],legs)
    require(fr and all((int(r[4])==int(int(ev[0][1])<=int(r[1])<int(ev[1][1]))) for r in fr),fr[:4])
    require(len({r[3] for r in fr})==len(fr),('duplicate hosts',len(fr)))
    require(any(r[2]=='SoftwareCpu' for r in get('backend')),get('backend'))
    require(all(int(a[3])<=int(a[4])<=int(a[5])<=int(a[6]) for a in bounds),bounds)
    ms=[(int(l[5])-int(l[4]))*1000/freq for l in legs]
    return dict(count=n,actual=title,autostart=auto,legs=len(legs),host_frames=len(fr),active_frames=sum(int(r[4])!=0 for r in fr),per_leg_submit_ms=ms)
with TestDesktop() as desktop:
    ws=WindowSystem(desktop); prev=ws.set_dpi(C.c_void_p(-4))
    try:
        cases=[]
        for n in (40,4,400):
            case_result=case(ws,n,n==4);cases.append(case_result);print(case_result,flush=True)
        (out/'results.json').write_text(json.dumps(cases,indent=2),encoding='utf-8')
    finally:
        if prev:ws.set_dpi(prev)