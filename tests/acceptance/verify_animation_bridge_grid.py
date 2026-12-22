"""Independent Win64 functional oracle for the Delphi animation grid. Never use capture timings for benchmarking."""
import argparse, csv, ctypes as C, hashlib, json, sys, time
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--exe',type=Path,required=True);p.add_argument('--dll',type=Path,required=True)
p.add_argument('--out',type=Path,required=True);p.add_argument('--root',type=Path);args=p.parse_args()
root=args.root.resolve() if args.root else next((d for d in Path(__file__).resolve().parents if (d/'tests/acceptance/native_gui_probe.py').is_file()),None)
if root is None:p.error('supply --root outside project')
sys.path.insert(0,str(root/'tests/acceptance'))
from isolated_win32 import TestDesktop
from native_gui_probe import Demo,WindowSystem,await_observed
exe=args.exe.resolve(strict=True);dll=args.dll.resolve(strict=True);out=args.out.resolve();out.mkdir()
def require(value,message):
    if not value:raise AssertionError(message)
def neg(flags):
    with TestDesktop() as desktop:
        q=desktop.spawn(exe,['--cpu','--bridge-dll',str(dll),*flags],out)
        try:require(q.wait(5)!=0,('invalid CLI accepted',flags))
        finally:
            if q.poll() is None:q.kill();q.wait(4)
            q.close()
for flags in (['--grid','19'],['--grid','161'],['--grid','20','--count','401'],['--count','401','--grid','20'],
              ['--grid','20','--grid','20'],['--count','1','--count','1'],['--grid','20.5'],['--count','0'],['--grid','160','--count','25601']):
    neg(flags)
def rects(d,g):
    f=d.frame();scale=d.scale();factor=20/g;fg=(0x58,0xb6,0xc7);bg=(0x15,0x1a,0x22)
    ok=blank=0;bad=[]
    def best(x,y,color):
        xx=round(x*scale-.5);yy=round(y*scale-.5)
        return min(max(abs(v-k) for v,k in zip(f.pixel(xx+dx,yy+dy),color)) for dx,dy in ((0,0),(-1,0),(1,0),(0,1),(0,-1)))
    for r in range(g):
        for c in range(g):
            x=30+44*factor*c;y=90+24*factor*r+6*factor
            if best(x+9*factor,y,fg)<=12:ok+=1
            elif len(bad)<4:bad.append((r,c))
            if best(x+31*factor,y,bg)<=12:blank+=1
    return ok,blank,bad
observations=[]
def title(d,g,a,state='idle'):
    mark=f'{g}\u00d7{g} | active {a}/{g*g} | {state} |'
    try:observed=await_observed(mark,lambda: t if mark in (t:=d.win.title(d.hwnd)) else None,14)
    except AssertionError as error: raise AssertionError(f'{error}; actual={d.win.title(d.hwnd)!r}') from error
    observations.append({'grid':g,'active':a,'state':state,'title':observed});return observed
def spawn(win,g,a,folder,trace=None,autostart=False):
    f=['--cpu','--bridge-dll',str(dll)]
    if a is not None:f+=['--count',str(a)]
    if g is not None:f+=['--grid',str(g)] # --count deliberately occurs first
    if trace:f+=['--trace',str(trace)]
    if autostart:f+=['--load']
    return Demo(win,exe,'Rune Animation - Bridge',out/folder,f,metric_suffix=True)
def ownership(rows,expected):
    events=[(int(r[3]),r[2],int(r[1])) for r in rows if r[0]=='event']
    receipts=[(int(r[1]),r[2],int(r[3]),r[4]) for r in rows if r[0]=='control_origin']
    require([(r,op) for r,op,t in events]==[(1,'start'),(1,'stop')],('wrong actual events',events))
    require(receipts==[(*e,o) for e,o in zip(events,expected)],('wrong source or event timestamp',events,receipts))
records=[]
with TestDesktop() as desktop:
    win=WindowSystem(desktop);prev=win.set_dpi(C.c_void_p(-4))
    try:
        # CLI N between presets; keep exact initial 2/441, then preserve new 1% intent.
        with spawn(win,21,2,'custom') as d:
            d.start();title(d,21,2);d.click(300,36);title(d,20,2)
            d.click(460,36);title(d,40,7);d.click(530,36);title(d,40,16)
            d.click(460,36);title(d,80,64);d.click(596,36);title(d,80,640)
            d.click(76,36);title(d,80,640,'running')
            d.click(666,36);d.click(460,36);time.sleep(.35);title(d,80,640,'running')
            d.click(204,36);title(d,80,640);d.click(666,36);title(d,80,6400)
            d.click(300,36);title(d,40,1600);d.close()
        for g,a in ((20,None),(160,1)):
            path=out/f'g{g}.csv'
            with spawn(win,None if g==20 else g,a,f'fixed{g}',path) as d:
                d.start();count=g*g if a is None else a;title(d,g,count)
                ok,blank,bad=rects(d,g)
                require(ok==g*g and blank==g*g,('independent all-cell/all-gap pixel oracle',g,ok,blank,bad))
                d.click(300,36);d.click(596,36);time.sleep(.14);title(d,g,count) # immutable trace
                d.click(76,36);title(d,g,count,'running');time.sleep(.55);d.click(204,36);title(d,g,count);d.close()
            with path.open(encoding='utf-8-sig',newline='') as h: rows=list(csv.reader(h))
            meta={r[1]:r[2] for r in rows if r[0]=='meta'}
            require(not any(r[0]=='error' for r in rows),[r for r in rows if r[0]=='error'])
            require(meta['grid']==str(g) and meta['count']==str(count) and meta['total']==str(g*g),meta)
            require([r[3] for r in rows if r[0]=='build']==[str(g*g)],'wrong number built')
            require(all(r[6]==str(count) for r in rows if r[0]=='leg') and any(r[0]=='leg' for r in rows),'wrong number submitted')
            ownership(rows,('button','button'))
            records.append(dict(grid=g,count=count,verified_cells=ok,verified_gaps=blank,origins=['button','button']))
        path=out/'origin-auto-close.csv'
        with spawn(win,20,1,'origin-auto-close',path,autostart=True) as d:
            d.start();title(d,20,1,'running');d.close()
        with path.open(encoding='utf-8-sig',newline='') as h: rows=list(csv.reader(h))
        require(not any(r[0]=='error' for r in rows),'auto/close failed')
        ownership(rows,('auto','close'))
        records.append(dict(grid=20,count=1,origins=['auto','close']))
    finally:
        if prev:win.set_dpi(prev)
(out/'grid-proof.json').write_text(json.dumps(records,indent=2),encoding='utf-8')
def sha(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
(out/'readiness-receipt.json').write_text(json.dumps(dict(result='pass',exe_sha256=sha(exe),dll_sha256=sha(dll),
    renderer='--cpu',private_desktop=True,coverage=records,toolbar_observations=observations),indent=2),encoding='utf-8')
print('PASS invalid CLI, order independence, edit/rebuild/lock toolbar, all independent pixel centers+gaps:',records)
