"""Open a normal (no-args) owned window on an inactive desktop. Never send global input."""
from __future__ import annotations
import time, argparse,ctypes as C, ctypes.wintypes as W, json, os, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from binding_probe_support import Windows, TestDesktop, await_observed, artifact, parse_args, ROOT
sys.path.insert(0,str(ROOT/'benchmarks/rune-compare'))
from win_driver import get_modules
from isolated_win32 import api
def main():
    opts=parse_args(__doc__,autopilot=False,configure=lambda p:p.add_argument('--kind',choices=['projection','slot'],default='slot'))
    exe,dll,out=opts.exe,opts.lib,opts.out
    cwd=out/'pristine-working-directory';cwd.mkdir()
    os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
    receipt={'exe':artifact(exe),'bridge':artifact(dll),'input':'PID-scoped, private desktop','args':[]}
    with TestDesktop() as d:
        app=d.spawn(exe,[],cwd);win=Windows(d,app.pid)
        try:
            title='VCL DFM projected by Rune' if opts.kind=='projection' else 'VCL document: Untitled'
            h=await_observed('normal no-argument window',lambda:next((hw for hw,t in win.sys.windows(app.pid) if t==title),None),20)
            initial=win.sys.windows(app.pid);assert len(initial)==1,initial
            loaded=[p for p in get_modules(app) if p.name.lower()=='rune_bridge.dll']
            assert len(loaded)==1 and loaded[0].samefile(dll),loaded
            receipt.update(initial_title=title,visible_top_levels=1,exact_loaded_dll=True)
            if opts.kind=='slot':
                edit=await_observed('native stock VCL TEdit',lambda:win.child(h,'TEdit'))
                child=await_observed('Rune VCL native child',lambda:win.child(h,'TRuneVclHost'))
                time.sleep(.65)  # Native startup and the first embedded-surface frame are asynchronous.
                win.click(edit,30,10)
                # WM_SETTEXT addressed only to the own VCL edit; its ordinary EN_CHANGE handler updates the Ribbon label.
                settext=api(win.u,'SendMessageTimeoutW',W.LPARAM,W.HWND,W.UINT,W.WPARAM,C.c_void_p,W.UINT,W.UINT,C.POINTER(C.c_size_t))
                txt=C.create_unicode_buffer('Owner title');r=C.c_size_t()
                assert settext(edit,0x0c,0,C.addressof(txt),2,3000,C.byref(r)) and r.value
                await_observed('native edit changed title',lambda:('VCL document: Owner title' in [t for _,t in win.sys.windows(app.pid)]))
                time.sleep(.35)  # Allow the native label change to reach the displayed Rune scene.
                win.click(child,36,60)
                await_observed('first real Rune button hit after native edit',lambda:('VCL document: Applied in Rune' in [t for _,t in win.sys.windows(app.pid)]))
                receipt['bidir_and_first_click']=True
            assert win.sys.post(h,0x10,0,0); assert app.wait(15)==0
        finally:
            if app.poll() is None:app.kill()
            app.close()
    assert not list(cwd.iterdir()),list(cwd.iterdir())
    receipt['pristine_working_directory']=True;receipt['normal_exit']=True
    (out/'receipt.json').write_text(json.dumps(receipt,indent=2),encoding='utf-8');print(json.dumps(receipt,indent=2))
if __name__=='__main__':main()
