"""Functional Win64 native-FMX smoke; never move the user's cursor or open a visible desktop.
No throughput ranking is made. --exe names an already built stock RuneAnimationFmx.exe.
The only permanent output is the requested new report; temporary trace/working dir are cleaned.
"""
from pathlib import Path
import argparse, csv, ctypes as C, ctypes.wintypes as W, hashlib, json, math, sys
import tempfile, threading, time
sys.dont_write_bytecode=True
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from isolated_win32 import TestDesktop,api
from native_gui_probe import WindowSystem,pack_pt
from feature_module_witness import MODULEENTRY32W,snapshot,first,next_,close

def need(ok,message):
    if not ok: raise RuntimeError(message)
def wait_for(fn,why,timeout=8):
    deadline=time.monotonic()+timeout
    while time.monotonic()<deadline:
        result=fn()
        if result:return result
        time.sleep(.04)
    raise RuntimeError(why)
def loaded_modules(pid):
    h=C.c_void_p(-1).value
    for _ in range(8):
        h=snapshot(0x18,pid)
        if h!=C.c_void_p(-1).value:break
        if C.get_last_error()!=24:raise C.WinError(C.get_last_error())
        time.sleep(.03)
    if h==C.c_void_p(-1).value:raise C.WinError(C.get_last_error())
    try:
        m=MODULEENTRY32W();m.dwSize=C.sizeof(m);ok=first(h,C.byref(m));mods=[]
        while ok:
            need(m.th32ProcessID==pid,'foreign HWND module');mods.append(m.szModule.lower())
            ok=next_(h,C.byref(m))
        if C.get_last_error()!=18:raise C.WinError(C.get_last_error())
        return mods
    finally:close(h)
def poses(frame,grid,scale):
    """Sample each real cell from a single snapshot, never a named synthetic control."""
    cell=20/grid; out=[]
    for i in range(grid*grid):
        bx=30+44*cell*(i%grid);y=math.floor((90+24*cell*(i//grid)+6*cell)*scale)
        lo=math.floor((bx-.65*cell)*scale);hi=math.ceil((bx+41*cell)*scale)
        hits=[x for x in range(lo,hi) if frame.pixel(x,y)[1]-26>27]
        need(bool(hits),f'missing actual rectangle {i} on {grid}x{grid}')
        color=frame.pixel(hits[len(hits)//2],y)
        out.append(((hits[0]+.5)/scale-bx,tuple(color)))
    return out

def run(exe,count,report_dir,grid=20):
    need(20<=grid<=160 and 1<=count<=grid*grid,'invalid smoke fixture')
    total=grid*grid;cell=20/grid
    show=api(C.WinDLL('user32',use_last_error=True),'ShowWindowAsync',W.BOOL,W.HWND,C.c_int)
    qpc=api(C.WinDLL('kernel32',use_last_error=True),'QueryPerformanceCounter',W.BOOL,C.POINTER(C.c_longlong))
    def now():
        value=C.c_longlong();need(qpc(C.byref(value)),'QueryPerformanceCounter');return value.value
    visibility_windows=[]
    base='Rune Animation - FMX'; trace=report_dir/'trace.csv'
    with TestDesktop() as desktop:
        win=WindowSystem(desktop);ctx=win.set_dpi(C.c_void_p(-4));child=desktop.spawn(exe,['--cpu','--count',str(count),*(['--grid',str(grid)] if grid!=20 else []),'--trace',str(trace)],report_dir)
        guard=threading.Timer(40,lambda:child.kill() if child.poll() is None else None);guard.daemon=True;guard.start()
        try:
            def getwin():
                need(child.poll() is None,'FMX process exited early')
                found=[h for h,t in win.windows(child.pid) if t==base or t.startswith(base+' | ')]
                need(len(found)<=1,'ambiguous presenter');return found[0] if found else None
            h=wait_for(getwin,'No FMX window',10);scale=win.get_dpi(h)/96.0
            dpi=round(scale*96)
            def capture():
                need(win.owner(h)==child.pid,'unexpected HWND owner');r=W.RECT()
                need(win.get_client(h,C.byref(r)),'GetClientRect')
                return win.capture(h,r.right-r.left,r.bottom-r.top)
            def click(x):
                need(win.owner(h)==child.pid,'unexpected input owner')
                p=pack_pt(round(x*scale),round(36*scale))
                for msg,wparam in ((0x200,0),(0x201,1),(0x202,0)):
                    need(win.post(h,msg,wparam,p),'PostMessage');time.sleep(.030)
            time.sleep(.7);frame=capture()
            need(abs(frame.width/scale-960)<1 and abs(frame.height/scale-600)<1,'different physical geometry')
            initial=poses(frame,grid,scale)
            need(all(abs(x)<1.5 and max(abs(c[k]-v) for k,v in enumerate((88,182,199)))<=3 for x,c in initial),'not the agreed visible grid')
            need(frame.pixel(round(25*scale),round(94*scale))==(21,26,34),'wrong scene background')
            mods=loaded_modules(child.pid);need(not any('rune_bridge' in m or 'rune_compare_bridge' in m for m in mods),'stand loaded a Rune DLL')
            idle=wait_for(lambda: (t if '0 FPS painted' in (t:=win.title(h)) and 'idle' in t else None),'idle FPS did not return to zero',4)
            need(f'{count}/{total}' in idle and f'{grid}\u00d7{grid}' in idle,'wrong grid or active/total in HUD')
            click(460);click(530);time.sleep(.30)
            need(f'{count}/{total}' in win.title(h) and f'{grid}\u00d7{grid}' in win.title(h),'trace scene changed before measurement')
            click(73)
            def active():
                p=poses(capture(),grid,scale)
                if not (4*cell <= p[0][0] <= 20*cell+1):return None
                if any(abs(x-initial[i][0])<min(2,2*cell) or rgb[1]>=initial[i][1][1]-7 for i,(x,rgb) in enumerate(p[:count])):return None
                need(p[count:]==initial[count:],'inactive rectangle moved or faded')
                return p
            moving=wait_for(active,'did not observe native movement and opacity',4)
            wait_for(lambda:'running' in win.title(h),'active HUD missing')
            # Exercise WM_SIZE and SW_HIDE independently. External QPC bounds let us
            # validate the form's actual visibility receipts, not infer them from FPS.
            for action,hide,restore in [('minimize',6,9),('hide',0,5)]:
                t0=now();need(show(h,hide),action)
                wait_for(lambda:'suspended | 0 FPS' in win.title(h),'hidden HUD did not suspend')
                t1=now();time.sleep(.25);t2=now();need(show(h,restore),'restore '+action)
                wait_for(lambda:'running' in win.title(h),'visible HUD did not resume')
                visibility_windows.append((action,t0,t1,t2,now()))
            time.sleep(2.2);click(201)
            end=wait_for(lambda: ('restored' if poses(capture(),grid,scale)==initial else None),'stop did not restore every rectangle')
            wait_for(lambda:'idle' in win.title(h) and '0 FPS painted' in win.title(h),'stopped HUD did not reach zero')
            need(win.post(h,0x10,0,0),'WM_CLOSE');need(child.wait(7)==0,'FMX did not close normally')
        finally:
            guard.cancel();guard.join(1)
            if child.poll() is None:child.kill();child.wait(4)
            child.close();win.set_dpi(ctx)
    with trace.open(encoding='utf-8-sig',newline='') as f: rows=list(csv.reader(f))
    need(not any(r[0]=='error' for r in rows),'trace contains error')
    meta={r[1]:r[2] for r in rows if r[0]=='meta'}
    need(meta['mode']=='fmx' and meta['protocol']=='rune-animation-1' and int(meta['count'])==count,'wrong manifest')
    need(int(meta['grid'])==grid and int(meta['total'])==total,'incorrect grid trace manifest')
    builds=[r for r in rows if r[0]=='build'];need(len(builds)==1 and int(builds[0][3])==total,'build count is not total')
    resets=[r for r in rows if r[0]=='stop_submission'];need(len(resets)==1 and int(resets[0][4])==count,'reset count is not active')
    need(any(r[0]=='geometry' and list(map(int,r[2:5]))==[frame.width,frame.height,dpi] for r in rows),'trace geometry missing')
    be=[r for r in rows if r[0]=='backend'];need(len(be)==1 and be[0][2]=='SoftwareCpu','not actual pure CPU FMX')
    events=[r[2] for r in rows if r[0]=='event'];need(events==['start','stop'],'invalid start/stop events')
    receipts=[(int(r[1]),r[2],int(r[3]),r[4]) for r in rows if r[0]=='control_origin']
    need(receipts==[(int(r[3]),r[2],int(r[1]),'button') for r in rows if r[0]=='event'],'actual button event origins/ticks differ')
    ff=[r for r in rows if r[0]=='frame'];seq=[int(r[3]) for r in ff];ticks=[int(r[1]) for r in ff];need(seq==list(range(1,len(seq)+1)) and all(a<b for a,b in zip(ticks,ticks[1:])),'invalid painted frame ordinals/ticks')
    active_frames=sum(r[-1]=='1' for r in ff);need(active_frames>=4,'no active PaintRects evidence')
    visibility=[(int(r[1]),int(r[2])) for r in rows if r[0]=='visibility']
    need(visibility and all(b[0]>=a[0] and b[1]!=a[1] for a,b in zip(visibility,visibility[1:])),'duplicate/out-of-order visibility receipts')
    for action,t0,t1,t2,t3 in visibility_windows:
        events_in_window=[(q,v) for q,v in visibility if t0<=q<=t3]
        need(len(events_in_window)==2 and t0<=events_in_window[0][0]<=t1 and events_in_window[0][1]==0 and
             t2<=events_in_window[1][0]<=t3 and events_in_window[1][1]==1,action+': incorrect QPC visibility edges')
        need(not any(t1<int(r[1])<t2 for r in ff),action+': completed paint while suspended')
    turns=[r for r in rows if r[0]=='turn'];need([r[3] for r in turns[:2]]==['reverse','forward'],'missing actual native turns')
    submits=[r for r in rows if r[0]=='submission'];need(len(submits)==1 and int(submits[0][2])<=int(submits[0][3]) and int(submits[0][4])==count,'bad native loop submission')
    need(not any(r[0]=='leg' for r in rows),'fabricated native submission per leg')
    def denied(args):
        # Even if the parser regresses, a wrongly accepted case never shows a form to the user.
        with TestDesktop() as desktop:
            p=desktop.spawn(exe,list(map(str,args)),report_dir)
            try:return p.wait(4)!=0
            finally:
                if p.poll() is None:p.kill();p.wait(4)
                p.close()
    before=trace.read_bytes();need(denied(['--trace',trace]) and trace.read_bytes()==before,'existing trace overwritten')
    bad=(['--count','0'],['--count','401'],['--count','442','--grid','21'],['--grid','19'],['--grid','161'],
         ['--grid','20','--grid','20'],['--count','1','--count','1'],['--grid','0x20'],['--count','2.3'],
         ['--grid','9999999999999999'],['--cpu','--gpu'],['--trace','relative.csv'])
    for args in bad:need(denied(args),f'invalid CLI accepted: {args}')
    return dict(result='pass',exe_sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),backend=be[0][2:],physical=[frame.width,frame.height],dpi=dpi,grid=grid,count=count,controls=total,active_seen=count,stationary_verified=total-count,first_active_x_delta=moving[0][0],first_active_rgb=moving[0][1],start_stop=events,observed_direction_changes=[r[3] for r in turns],active_completed_paints=active_frames,restored=end,idle_zero=True,verified_visibility_transitions=len(visibility_windows)*2,rune_dll_loaded=False,physical_display_frames=None,limits='Short isolated desktop functional smoke; not a performance result.')
def check_close_origin(exe,folder):
    """No Start or Stop click: the trace must say --load/auto then teardown/close."""
    path=folder/'origin-auto-close.csv'
    with TestDesktop() as desktop:
        win=WindowSystem(desktop);p=desktop.spawn(exe,['--cpu','--grid','20','--count','1','--load','--trace',str(path)],folder)
        try:
            def active():
                need(p.poll() is None,'auto-start process failed')
                return next((h for h,t in win.windows(p.pid) if t.startswith('Rune Animation - FMX |') and 'running' in t),None)
            h=wait_for(active,'--load did not start');need(win.owner(h)==p.pid and win.post(h,0x10,0,0),'close active form')
            need(p.wait(8)==0,'active form failed to close')
        finally:
            if p.poll() is None:p.kill();p.wait(4)
            p.close()
    with path.open(encoding='utf-8-sig',newline='') as f: rows=list(csv.reader(f))
    need(not any(r[0]=='error' for r in rows),'auto/close trace contains error')
    events=[(int(r[3]),r[2],int(r[1])) for r in rows if r[0]=='event']
    origins=[(int(r[1]),r[2],int(r[3]),r[4]) for r in rows if r[0]=='control_origin']
    need([(r,s) for r,s,t in events]==[(1,'start'),(1,'stop')],'unexpected auto/close events')
    need(origins==[(*e,o) for e,o in zip(events,('auto','close'))],'implicit close incorrectly credited to button')
    return [o[3] for o in origins]

def run_toolbar(exe,folder):
    checks=[]
    for args,initial_grid,initial_active in [(['--grid','25'],25,625),(['--grid','41','--count','1'],41,1)]:
        with TestDesktop() as desktop:
            win=WindowSystem(desktop);ctx=win.set_dpi(C.c_void_p(-4));p=desktop.spawn(exe,['--cpu',*args],folder)
            try:
                def own():
                    need(p.poll() is None,'interactive FMX ended unexpectedly')
                    return next((h for h,t in win.windows(p.pid) if t.startswith('Rune Animation - FMX')),None)
                h=wait_for(own,'interactive FMX did not open',12);sc=win.get_dpi(h)/96.0
                def expect(n,a,state='idle'):
                    label=f'{n}×{n} | {a}/{n*n} | {state}'
                    wait_for(lambda:label in win.title(h),'expected '+label,12);checks.append(label)
                def click(x):
                    need(win.owner(h)==p.pid,'foreign HWND')
                    pt=pack_pt(round(x*sc),round(36*sc))
                    for msg,wparam in ((0x200,0),(0x201,1),(0x202,0)):
                        need(win.post(h,msg,wparam,pt),'toolbar input');time.sleep(.035)
                def visible(n):
                    r=W.RECT();need(win.get_client(h,C.byref(r)),'GetClientRect')
                    cells=poses(win.capture(h,r.right,r.bottom),n,sc);need(len(cells)==n*n,'wrong actual cell count')
                    need(all(abs(x)<1.5 for x,rgb in cells),'misplaced grid after interactive rebuild')
                expect(initial_grid,initial_active);visible(initial_grid)
                if initial_grid==25:
                    click(596);expect(25,63) # 62.5 rounds UP.
                    click(460);expect(40,160);visible(40)
                    click(530);expect(40,16);click(670);expect(40,1600)
                    click(73);expect(40,1600,'running');click(300);click(530);time.sleep(.35);expect(40,1600,'running')
                    click(201);expect(40,1600);click(300);expect(20,400);visible(20)
                else:
                    # Do not let min-one at 20x20 overwrite CLI intent 1/1681.
                    for x,n,a in [(300,40,1),(300,20,1),(460,40,1),(460,80,4)]:
                        click(x);expect(n,a)
                need(win.post(h,0x10,0,0),'close');need(p.wait(10)==0,'interactive close')
            finally:
                if p.poll() is None:p.kill();p.wait(4)
                p.close();win.set_dpi(ctx)
    return dict(result='pass',exe_sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),private_desktop=True,toolbar_states=checks)

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--exe',type=Path,required=True);ap.add_argument('--report',type=Path,required=True);ap.add_argument('--count',type=int,default=4);ap.add_argument('--grid',type=int,default=20);ap.add_argument('--toolbar-only',action='store_true');o=ap.parse_args()
    with tempfile.TemporaryDirectory(prefix='rune-animation-fmx-qa-') as td:
        exe=o.exe.resolve(strict=True);result=run_toolbar(exe,Path(td)) if o.toolbar_only else run(exe,o.count,Path(td),o.grid)
        if not o.toolbar_only: result['auto_close_origins']=check_close_origin(exe,Path(td))
    with o.report.open('x',encoding='utf8') as f:json.dump(result,f,indent=2)
    print(json.dumps(result))
