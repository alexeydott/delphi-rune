"""Drive the real Rune+Delphi process on an isolated non-interactive Win32 desktop (no real pointer or clipboard).
Example: python gui_ru_signs_rune.py --exe build/win64/RuneSignsBridge.exe --out NEW_DIR
"""
import argparse,ctypes as C,hashlib,json,os,re,subprocess,sys,time
from pathlib import Path
from PIL import Image,ImageChops
sys.dont_write_bytecode=True
def require(flag,msg):
    if not flag: raise RuntimeError(msg)
def check_legacy_start(exe,lib,evidence,ng,TestDesktop):
    # Confirm the behaviour seen by a user, as opposed to just calling SupportsLayout.
    lib=lib.resolve(strict=True);exe=exe.resolve(strict=True)
    opt='RUNE_BRIDGE_LIB_PATH';old=os.environ.get(opt);os.environ[opt]=str(lib)
    try:
        with TestDesktop() as desktop:
            win=ng.WindowSystem(desktop);p=desktop.spawn(exe,[],evidence)
            try:
                def dialog():
                    for hwnd,name in win.windows(p.pid):
                        klass=C.create_unicode_buffer(256)
                        win.get_class(hwnd,klass,len(klass))
                        require(klass.value!='RuneWindow','A nonfunctional gallery was opened')
                        if klass.value=='#32770' and name=='Road Signs - Rune Bridge':return hwnd
                    require(p.poll() is None,'App exited without a visible missing-layout diagnosis')
                hwnd=ng.await_observed('matching DLL startup message',dialog,7)
                user=C.WinDLL('user32',use_last_error=True)
                enum=ng.api(user,'EnumChildWindows',C.wintypes.BOOL,C.wintypes.HWND,win.visit,C.wintypes.LPARAM)
                get=ng.api(user,'SendMessageTimeoutW',C.c_size_t,C.wintypes.HWND,C.wintypes.UINT,
                           C.c_size_t,C.c_void_p,C.wintypes.UINT,C.wintypes.UINT,C.POINTER(C.c_size_t))
                texts=[];buttons=[]
                @win.visit
                def collect(h,_):
                    klass=C.create_unicode_buffer(128);win.get_class(h,klass,len(klass))
                    if klass.value=='Button':buttons.append(h)
                    buf=C.create_unicode_buffer(2048);copied=C.c_size_t()
                    if get(h,0x000D,len(buf),C.cast(buf,C.c_void_p),2,400,C.byref(copied)) and copied.value:
                        texts.append(buf.value)
                    return True
                enum(hwnd,collect,0);message=' '.join(texts)
                require('ERuneLayoutUnavailableError' in message and 'rune_bridge.dll' in message
                        and 'layout v1' in message,'Unexpected startup diagnosis: '+message)
                require(len(buttons)==1,'Expected one acknowledgement button')
                require(win.post(buttons[0],0x00F5,0,0),'Cannot acknowledge the owned dialog') # BM_CLICK
                try:rc=p.wait(2)
                except subprocess.TimeoutExpired:
                    require(win.post(hwnd,0x0010,0,0),'Cannot dismiss the owned error dialog')
                    rc=p.wait(5)
                require(rc==1,'Missing dependency must return nonzero exit code 1')
            finally:
                if p.poll() is None:p.kill();p.wait(3)
                p.close()
    finally:
        if old is None:os.environ.pop(opt,None)
        else:os.environ[opt]=old
    result=dict(exe_sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),
                legacy_dll_sha256=hashlib.sha256(lib.read_bytes()).hexdigest(),
                native_gallery_opened=False,exit_code=rc,diagnosis=message)
    (evidence/'result.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    print(result)
def run():
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--exe',type=Path,required=True);ap.add_argument('--out',type=Path,required=True)
    scope=ap.add_mutually_exclusive_group()
    scope.add_argument('--zoom-only',action='store_true',help='Stop after validating filtered draft and scrolled-gallery zoom round trips.')
    scope.add_argument('--legacy-dll',type=Path,help='Instead of the normal gallery suite, check fail-fast on a real library with private fonts and no layout v1.')
    ap.add_argument('--helpers',type=Path,default=Path(__file__).parent);op=ap.parse_args()
    sys.path.insert(0,str(op.helpers.resolve()))
    import native_gui_probe as ng
    from isolated_win32 import TestDesktop
    ev=op.out.resolve();ev.mkdir(parents=True,exist_ok=False)
    if op.legacy_dll:return check_legacy_start(op.exe,op.legacy_dll,ev,ng,TestDesktop)
    exe=op.exe.resolve();res={k:hashlib.sha256(v.read_bytes()).hexdigest() for k,v in {
        'exe_sha256':exe, 'dll_sha256':exe.parent/'rune_bridge.dll',
        'font_sha256':exe.parent/'ru-signs-font/RuSignsFont-Regular.ttf'}.items()}; tag='Road Signs - Rune Bridge'
    with TestDesktop() as dst:
        win=ng.WindowSystem(dst);prev=win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win,exe,tag,ev/'unrelated-cwd',[],metric_suffix=True) as d:
                try: d.start()
                except Exception:
                    print('owned Windows:',win.windows(d.process.pid),flush=True);raise
                time.sleep(.8); scale=d.scale();res['dpi']=round(96*scale)
                def shot():
                    f=win.capture(d.hwnd,*d.client());return Image.frombytes('RGB',(f.width,f.height),f.rgb)
                def section(img,x,y,w,h):
                    return img.crop((round(x*scale),round(y*scale),round((x+w)*scale),round((y+h)*scale)))
                def preview(im):
                    return section(im,76,132,410,111),section(im,556,132,410,111)
                def chrom(im):
                    return sum(n for n,v in im.getcolors(im.width*im.height) if max(v)-min(v)>55)
                def same(a,b):
                    return ImageChops.difference(a,b).getbbox() is None
                def take(label,pred):
                    before=time.monotonic();last=None
                    while time.monotonic()-before<6:
                        last=shot()
                        if pred(last):
                            last.save(ev/(label+'.png'));print(label,flush=True);return last
                        time.sleep(.14)
                    if last is not None:last.save(ev/(label+'-FAIL.png'))
                    raise RuntimeError('No matching actual pixels: '+label)
                def twins(im):
                    a,b=preview(im);return same(a,b) and chrom(a)>40
                def clear(x,y,n):
                    d.click(x,y); time.sleep(.1); d.key(0x23)
                    for _ in range(n):
                        d.key(0x08);time.sleep(.035)
                def meter():
                    m=re.search(r'FPS \(drawn\): (\d+) \| frames: (\d+)',win.title(d.hwnd))
                    return tuple(map(int,m.groups())) if m else None
                init=take('01-initial',twins);a0,b0=preview(init)
                ng.await_observed('passive frame meter',lambda:meter() and meter()[0]==0 and meter()[1]>0,5)
                before_total=meter()[1]
                time.sleep(1.3)
                require(meter()==(0,before_total),'title meter generated idle redraws')
                # Both the direct code and the filtered tile must choose the
                # same catalog mapping, not a stale/global slot index.
                d.click(268,365)
                picked=take('01b-click-second',lambda im:twins(im) and not same(preview(im)[0],a0))
                d.click(105,365)
                take('01c-click-first',lambda im:twins(im) and same(preview(im)[0],a0))
                # Keyboard navigation from the focused first card to the next.
                d.key(0x09);d.key(0x0d)
                take('01d-keyboard-card',lambda im:twins(im) and same(preview(im)[0],preview(picked)[0]))
                clear(95,111,8);d.text('BAD');time.sleep(.18)
                invalid=take('02-invalid',lambda im: len(preview(im)[0].getcolors(20) or [])==1 and same(*preview(im))
                    and chrom(section(im,20,245,700,25))>15)
                clear(95,111,4);d.text('1.10')
                valid=take('03-prefix',lambda im: twins(im) and not same(preview(im)[0],a0) and chrom(section(im,20,245,700,25))==0)
                d.text(' BAD 8.4.1')
                mixed=take('04-mixed',lambda im: twins(im) and not same(preview(im)[0],preview(valid)[0]) and chrom(section(im,20,245,700,25))>10)
                d.click(740,110);d.text('8.4')
                fil=take('05-filter',lambda im: not same(section(im,842,72,187,24),section(mixed,842,72,187,24)) and not same(section(im,30,300,90,100),section(mixed,30,300,90,100)) and twins(im))
                d.click(105,365)
                filtered_pick=take('05b-filtered-card-click',lambda im:same(*preview(im)) and len(preview(im)[0].getcolors(20) or [])!=1 and len(section(im,180,132,300,111).getcolors(20) or [])==1 and not same(preview(im)[0],preview(fil)[0]))
                clear(95,111,8);d.text('8.4.1')
                take('05c-filtered-code-match',lambda im:same(*preview(im)) and same(preview(im)[0],preview(filtered_pick)[0]))
                clear(95,111,8);d.text('1.10 BAD 8.4.1')
                filtered_base=take('05d-mixed-restored',lambda im:twins(im) and same(preview(im)[0],preview(mixed)[0]))
                def zoom_roundtrip(before,stem,invariant):
                    chip=lambda im:section(im,951,98,77,30)
                    original=chip(before)
                    d.click(923,113)
                    take(stem+'-up',lambda im:not same(chip(im),original))
                    d.click(871,113)
                    return take(stem+'-back',lambda im:same(chip(im),original) and invariant(im))
                # Both the invalid/valid mixed input and the mapped filtered slot must survive.
                # Compare rendered state, not the caret (a real button press legitimately changes focus).
                zoom_roundtrip(filtered_base,'05e-filter-zoom',lambda im:twins(im)
                    and same(preview(im)[0],preview(filtered_base)[0])
                    and same(section(im,20,245,700,25),section(filtered_base,20,245,700,25))
                    and same(section(im,842,72,187,24),section(filtered_base,842,72,187,24))
                    and same(section(im,30,305,58,98),section(filtered_base,30,305,58,98)))
                clear(740,110,4)
                restored=take('06-filter-clear',lambda im:same(section(im,842,72,187,24),section(mixed,842,72,187,24)) and twins(im))
                # Address the native scroll area via wheel messages, not direct app-state mutation.
                pt=C.wintypes.POINT();c2s=win.user.ClientToScreen if hasattr(win,'user') else C.windll.user32.ClientToScreen
                c2s.argtypes=[C.wintypes.HWND,C.POINTER(C.wintypes.POINT)]
                for k in range(10):
                    x,y=d.physical(465,410);x+=k%2;pt=C.wintypes.POINT(x,y);require(c2s(d.hwnd,C.byref(pt)),'ClientToScreen')
                    d.post(0x200,0,ng.pack_pt(x,y));d.post(0x20A,((-120)&65535)<<16,ng.pack_pt(pt.x,pt.y));time.sleep(.075)
                sc=take('07-scroll',lambda im:not same(section(im,32,279,850,214),section(restored,32,279,850,214)) and twins(im))
                # Zoom at an interior—not clamped—vertical offset. A remount restores the top;
                # a retained patch returns the same two independent visible row fragments.
                def rows(im):
                    return section(im,48,476,332,95),section(im,520,560,275,109)
                # Wheel delivery is asynchronous and the native surface scrolls with inertia.
                # Capturing a baseline on its last moving frame would misattribute motion to zoom.
                last_rows=rows(sc);stable_since=time.monotonic()
                def stopped(im):
                    nonlocal last_rows,stable_since
                    current=rows(im)
                    if not all(same(a,b) for a,b in zip(current,last_rows)):
                        last_rows=current;stable_since=time.monotonic();return False
                    return time.monotonic()-stable_since>=.35
                sc=take('07-scroll-settled',stopped)
                r_before=rows(sc)
                require(not all(same(a,b) for a,b in zip(r_before,rows(restored))),
                        'Scroll did not actually move the sampled visible rows')
                zoom_roundtrip(sc,'07a-scrolled-zoom',lambda im:twins(im)
                    and all(same(a,b) for a,b in zip(rows(im),r_before)))
                res['retained_zoom']={'mixed_draft_and_filter':True,'interior_vertical_offset':True}
                if op.zoom_only:
                    d.close();res['scope']='retained zoom at filtered and interior-scroll states'
                    (ev/'result.json').write_text(json.dumps(res,indent=2),encoding='utf-8')
                    print(res);return
                # A real native scroll applied; reset via a known filter and record the actual last glyph.
                d.click(740,110);d.text('8.26')
                last=take('07b-last-filter',lambda im:not same(section(im,842,72,187,24),section(restored,842,72,187,24)) and twins(im))
                last_thumb=section(last,32,315,66,100)
                require(len(last_thumb.getcolors(1000) or [0]*1000)>4,'Last glyph was not painted')
                clear(740,110,5)
                home=take('07c-reset',lambda im:same(section(im,842,72,187,24),section(restored,842,72,187,24)) and twins(im))
                def wheel(k,delta):
                    x,y=d.physical(465,410);x+=k%2;pt=C.wintypes.POINT(x,y);require(c2s(d.hwnd,C.byref(pt)),'ClientToScreen')
                    d.post(0x200,0,ng.pack_pt(x,y));d.post(0x20A,(delta&65535)<<16,ng.pack_pt(pt.x,pt.y));time.sleep(.095)
                # Bounce once to ensure the selected window owns the wheel target.
                for k in range(10):wheel(k,-12000)
                import cv2,numpy as np
                templ=np.array(last_thumb)
                def tail_confidence(im):
                    # 8.26 occupies slot #331, second column of the final six-column row.
                    strip=section(im,192,286,80,430)
                    return float(cv2.matchTemplate(np.array(strip),templ,cv2.TM_CCOEFF_NORMED).max())
                tail=take('07d-last-full-grid',lambda im:tail_confidence(im)>.987)
                res['last_sign_template_correlation']=tail_confidence(tail)
                for k in range(10):wheel(k,12000)
                first=take('07e-top',lambda im:same(section(im,30,300,90,100),section(init,30,300,90,100)))
                def columns(im):
                    y=round(293*scale);line=im.crop((0,y,im.width,y+1))
                    runs=[];cur=0
                    for pixel in (line.get_flattened_data() if hasattr(line,"get_flattened_data") else line.getdata()):
                        if pixel in ((255,255,255),(38,53,74)):cur+=1  # @row in either theme
                        elif cur:
                            if cur>80*scale:runs.append(cur)
                            cur=0
                    return len(runs)
                require(columns(first)==6,'Initial gallery must show six complete cards')
                d.resize(900,600);time.sleep(.26);z=shot();z.save(ev/'08-resize.png')
                require(columns(z)==5,'Gallery did not reflow to five complete columns')
                require(abs(z.width/scale-900)<2 and abs(z.height/scale-600)<2,'Resize not applied')
                d.resize(640,420);time.sleep(.3);small=shot();small.save(ev/'08b-minimum.png')
                require(columns(small)==3,'Minimum width did not show three complete columns')
                # Verify header controls still work in minimum viewport after their responsive reposition.
                d.click(523,113);time.sleep(.35);d.click(472,113);time.sleep(.35)
                d.resize(1040,730);back=take('09-resize-back',lambda im:twins(im) and columns(im)==6);res['columns']=[6,5,3,6]
                d.click(923,113);time.sleep(.5);sz=shot();sz.save(ev/'10-font-size.png')
                require(not same(section(sz,950,95,80,36),section(mixed,950,95,80,36)),'Font size did not change')
                # Reset zoom and verify both independent, real horizontal viewports reach a
                # distinctive last glyph which the initial visible slice cannot contain.
                d.click(871,113);time.sleep(.4);clear(95,111,20);d.text('8.26')
                last_ref=take('11-final-sign-reference',lambda im:same(*preview(im)) and len(preview(im)[0].getcolors(2000) or [])>10 and chrom(section(im,20,245,700,25))==0 and not same(a0,preview(im)[0]))
                tpl=np.array(section(last_ref,76,142,64,88))
                clear(95,111,6);d.text('1.1 '*24+'8.26')
                def match_strip(im,x):
                    strip=np.array(section(im,x,138,410,96))
                    return float(cv2.matchTemplate(strip,tpl,cv2.TM_CCOEFF_NORMED).max())
                long_top=take('12-long-at-first',lambda im:twins(im) and match_strip(im,76)<.88)
                def hscroll(xdip):
                    for k in range(10):
                        x,y=d.physical(xdip,180);x+=k%2;pt=C.wintypes.POINT(x,y);require(c2s(d.hwnd,C.byref(pt)),'ClientToScreen')
                        d.post(0x200,0,ng.pack_pt(x,y));d.post(0x20A,((-12000)&65535)<<16,ng.pack_pt(pt.x,pt.y));time.sleep(.08)
                hscroll(201)
                left=take('13-long-left-last',lambda im:match_strip(im,76)>.98 and match_strip(im,556)<.88)
                hscroll(650)
                tails=take('14-long-both-last',lambda im:min(match_strip(im,76),match_strip(im,556))>.98)
                res['long_sequence']={'valid_tokens':25,'last_code':'8.26','raw_last_confidence':match_strip(tails,76),
                    'pua_last_confidence':match_strip(tails,556),'independent_scroll':True}
                ng.await_observed('idle after input',lambda:meter() and meter()[0]==0 and meter()[1]>before_total,5)
                res['frame_meter']={'idle_fps':0,'initial_total':before_total,'final_total':meter()[1]}
                d.close();res.update(dict(fresh_cwd=True,initial_single=True,prefix_distinct=True,invalid_clears=True,
                    mixed_validated=True,filter_restored=True,scroll=True,resize=True,zoom=True))
        finally:win.set_dpi(prev)
    (ev/'result.json').write_text(json.dumps(res,indent=2));print(res)
if __name__=='__main__':run()
