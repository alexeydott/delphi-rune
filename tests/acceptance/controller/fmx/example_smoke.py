"""Noninstrumented consumer smoke on a private desktop. Addressed messages, not physical-input evidence."""
import ctypes as C, json, os, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from binding_probe_support import Windows,TestDesktop,await_observed,artifact,GuiThreadInfo,parse_args

def run(args):
    exe,dll = args.exe, args.lib
    os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
    proof={'exe':artifact(exe),'dll':artifact(dll),'autopilot_linked':False,'private_desktop':True}
    with TestDesktop() as d:
        app=d.spawn(exe,[],exe.parent)
        try:
            win=Windows(d,app.pid)
            form=await_observed('third-party FMX form',lambda:next((h for h,t in win.sys.windows(app.pid)
                if t=='FMX document: Untitled' and win.class_name(h)=='FMTDocumentForm'),None),16)
            edit=await_observed('native FMX edit',lambda:win.child(form,'TWinNativeEdit'))
            slot=await_observed('real Rune child',lambda:win.child(form,'TRuneFmxPresentation'))
            assert win.get_parent(edit)==win.get_parent(slot)==form
            scale=win.sys.get_dpi(form)/96
            def roi():
                frame=win.sys.capture(form,*win.client(form))
                return frame.region(*[round(k*scale) for k in (8,85,150,23)])
            def get():
                b=C.create_unicode_buffer(100)
                win.message(edit,0xD,len(b),C.addressof(b));return b.value
            def ready():
                rgb=roi()
                return len(set(zip(rgb[::3],rgb[1::3],rgb[2::3])))>15
            await_observed('Rune command label actually painted',ready,14)
            win.click(slot,32,62)
            await_observed('first Ribbon click updates edit',lambda:get()=='Applied in Rune')
            win.click(edit,12,10)
            def edit_settled():
                g=GuiThreadInfo();g.size=C.sizeof(g);assert win.get_info(win.sys.pid(form,None),C.byref(g))
                return g.focus==edit and not g.capture
            await_observed('native edit owns focus and mouse capture has ended',edit_settled)
            before=roi();start=get();win.message(edit,0xB1,0,-1)
            await_observed('native text selected',lambda:win.message(edit,0xB0)==(len(start)<<16))
            value='Draft О©'
            for n,ch in enumerate(value):
                win.message(edit,0x102,ord(ch),1)
                await_observed('native change processed',lambda:get()==value[:n+1] and win.sys.title(form)=='FMX document: '+value[:n+1])
            await_observed('visible Rune action caption changed',lambda:roi()!=before)
            win.key(edit,9,shift=True)
            await_observed('native Shift+Tab transferred focus into Rune',lambda:win.focus(form)==slot)
            win.click(slot,32,62);await_observed('Rune command back to native document',lambda:get()=='Applied in Rune')
            win.sys.post(form,0x10,0,0)
            assert app.wait(12)==0
            proof.update(shared_parent_hwnd=True,native_unicode=value,rune_caption_pixels_changed=True,
                         keyboard_focus_transfer=True,after_rune_click='Applied in Rune',normal_exit=True)
        finally:
            if app.poll() is None:app.kill()
            app.close()
    (args.out/'example-smoke.json').write_text(json.dumps(proof,indent=2),encoding='utf8');print(json.dumps(proof,ensure_ascii=True))
if __name__=='__main__':run(parse_args(__doc__,autopilot=False))
