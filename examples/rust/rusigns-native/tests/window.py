"""Exercise real Win32 input and verify the native window against Rune's encoded-frame events.
Run from an inactive test desktop; no clipboard, no global cursor movement or injections into other apps.
Requires Python/Pillow/numpy/opencv plus the project's tests/acceptance helpers.
"""
import argparse, csv, ctypes as C, ctypes.wintypes as W, hashlib, json, re, sys, time
from pathlib import Path
from PIL import Image,ImageChops
import cv2,numpy as np
sys.dont_write_bytecode=True

def check(ok,why):
    if not ok: raise RuntimeError(why)
def until(fn,why,t=5):
    due=time.monotonic()+t
    while time.monotonic()<due:
        val=fn()
        if val:return val
        time.sleep(.075)
    raise RuntimeError(why)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe',required=True,type=Path)
    parser.add_argument('--out',required=True,type=Path)
    mode=parser.add_mutually_exclusive_group()
    mode.add_argument('--auto',action='store_true');mode.add_argument('--gpu',action='store_true')
    parser.add_argument('--helpers',type=Path,help='Directory containing the Win32 acceptance helpers.')
    a=parser.parse_args()
    from repo_paths import acceptance_helpers
    sys.path.insert(0,str(acceptance_helpers(a.helpers)))
    import native_gui_probe as ng
    from isolated_win32 import TestDesktop
    exe=a.exe.resolve();out=a.out.resolve();out.mkdir(parents=True,exist_ok=False);trace=out/'drawn.csv';observed=[]
    sha=lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
    result={'exe_sha256':sha(exe),'font_sha256':sha(exe.parent/'ru-signs-font/RuSignsFont-Regular.ttf'),
            'inter_sha256':sha(exe.parent/'Inter-Regular.ttf'),'checks':[]}
    def passed(x):result['checks'].append(x);print(x,flush=True)
    titles=re.compile(r'^Road Signs - Native Rune \| (.+) \| FPS \(drawn\): (\d+) \| frames: (\d+)$')
    with TestDesktop() as dst:
        win=ng.WindowSystem(dst);prev=win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win,exe,'Road Signs - Native Rune',out/'empty-cwd',
                    ['--auto' if a.auto else ('--gpu' if a.gpu else '--cpu'),'--trace',str(trace)],metric_suffix=True) as d:
                d.start();scale=d.scale()
                def title():
                    m=titles.match(win.title(d.hwnd))
                    if m:
                        v=m.group(1),int(m.group(2)),int(m.group(3));observed.append(v);return v
                idle=until(lambda:(lambda v:v if v and v[1]==0 and v[2]>0 and v[0] not in ('Starting','Unknown renderer')else None)(title()),
                    'actual renderer / idle title')
                time.sleep(.48);check(title()==idle,'title created endless idle frames');passed('real title, zero idle FPS, stable cumulative frames')
                def frame():
                    f=win.capture(d.hwnd,*d.client());return Image.frombytes('RGB',(f.width,f.height),f.rgb)
                def box(im,x,y,w,h):return im.crop(tuple(round(k*scale) for k in (x,y,x+w,y+h)))
                def same(a,b):return ImageChops.difference(a,b).getbbox() is None
                def twins(im):
                    # Stay clear of transient native thumb/focus ink.
                    return same(box(im,76,132,410,97),box(im,556,132,410,97))
                def snap(name,pred):
                    state=[None]
                    def step():
                        state[0]=frame();title()
                        return state[0] if pred(state[0]) else None
                    try:im=until(step,'Missing visual condition: '+name)
                    except RuntimeError:
                        if state[0]:state[0].save(out/(name+'-FAIL.png'))
                        raise
                    im.save(out/(name+'.png'));return im
                def colors(im):return len(im.getcolors(im.width*im.height) or [])
                def clear(x,y,n):
                    d.click(x,y);time.sleep(.12);d.key(0x23)
                    for _ in range(n):d.key(8);time.sleep(.028)
                def cols(im):
                    yy=round(293*scale);white=[pix==[255,255,255] for pix in np.asarray(im)[yy].tolist()]
                    r=[];n=0
                    for v in white+[False]:
                        if v:n+=1
                        elif n:r.append(n);n=0
                    return sum(v>=80*scale for v in r)
                # Exercise the real per-window selector rather than depending on the
                # test workstation's OS theme. The older wrap oracle expects white rows.
                sys_frame=snap('00-system',lambda im:twins(im) and colors(box(im,76,132,65,86))>10)
                def backdrop(im):return im.getpixel((round(11*scale),round(44*scale)))
                def glyph(im):return box(im,77,133,61,97)
                sys_bg=backdrop(sys_frame)
                check(sys_bg in ((21,26,34),(247,248,251)),f'unknown System backdrop: {sys_bg}')
                d.click(987,25);dark=snap('00-dark',lambda im:backdrop(im)==(21,26,34))
                d.click(920,25);light=snap('00-light',lambda im:backdrop(im)==(247,248,251))
                check(same(glyph(dark),glyph(light)) and colors(glyph(light))>10,'semantic theme recolored the private sign glyph')
                d.click(847,25);snap('00-restored-system',lambda im:backdrop(im)==sys_bg)
                d.click(920,25);snap('00-explicit-light',lambda im:backdrop(im)==(247,248,251))
                passed('native System/Light/Dark select on real window, private glyph pixels survive; restored OS palette')
                initial=snap('01-start',lambda im:twins(im) and colors(box(im,76,132,66,100))>10 and cols(im)==6)
                d.click(230,337);picked=snap('02-picked',lambda im:twins(im) and not same(box(im,76,132,66,100),box(initial,76,132,66,100)))
                passed('click on sign selects its literal code and changes both previews')
                clear(90,112,5);d.text('BAD');invalid=snap('03-invalid',lambda im:twins(im) and colors(box(im,76,132,410,97))==1 and colors(box(im,20,245,460,24))>10)
                clear(90,112,5);d.text('1.10');valid=snap('04-valid',lambda im:twins(im) and colors(box(im,76,132,66,100))>10 and
                    colors(box(im,20,245,460,24))==1 and not same(box(im,76,132,66,100),box(initial,76,132,66,100)))
                d.text(' BAD 8.4.1');mixed=snap('05-mixed',lambda im:twins(im) and colors(box(im,20,245,460,24))>10 and
                    not same(box(im,76,132,200,97),box(valid,76,132,200,97)))
                passed('invalid clears glyphs; 1.1 and 1.10 distinct; mixed tokens accepted separately')
                d.click(730,112);d.text('8.26');filtered=snap('06-last-filter',lambda im:not same(box(im,842,72,187,24),box(mixed,842,72,187,24)) and
                    colors(box(im,32,315,66,100))>10 and colors(box(im,196,315,66,100))==1)
                # Select this isolated last sign as the independent template.
                d.click(77,330); ref=snap('07-ref',lambda im:twins(im) and colors(box(im,20,245,460,24))==1 and colors(box(im,76,132,64,100))>10)
                tpl=np.array(box(ref,76,142,64,86))
                gridtpl=np.array(box(filtered,32,315,66,100));clear(730,112,6)
                snap('08-filter-back',lambda im:same(box(im,842,72,187,24),box(initial,842,72,187,24)))
                def wheel(xdip,ydip,amount,steps=9):
                    u=C.windll.user32.ClientToScreen;u.argtypes=[W.HWND,C.POINTER(W.POINT)]
                    for k in range(steps):
                        x,y=d.physical(xdip,ydip);x+=k%2;pt=W.POINT(x,y);check(u(d.hwnd,C.byref(pt)),'ClientToScreen')
                        d.post(0x200,0,ng.pack_pt(x,y));d.post(0x20a,((amount)&65535)<<16,ng.pack_pt(pt.x,pt.y));time.sleep(.075)
                def gmatch(im):return float(cv2.matchTemplate(np.array(box(im,192,286,80,430)),gridtpl,cv2.TM_CCOEFF_NORMED).max())
                wheel(465,410,-12000);bottom=snap('09-grid-bottom',lambda im:gmatch(im)>.98);result['last_card_correlation']=gmatch(bottom)
                wheel(465,410,12000);snap('10-top',lambda im:same(box(im,32,315,66,100),box(initial,32,315,66,100)))
                passed('filtered last code 8.26 reachable in full scrollable catalog')
                for width,height,expected in [(900,600,5),(640,420,3),(1040,730,6)]:
                    d.resize(width,height);time.sleep(.2);snap(f'11-{width}',lambda im:cols(im)==expected)
                passed('responsive column counts 6 -> 5 -> 3 -> 6')
                d.click(925,111);snap('12-size-up',lambda im:not same(box(im,953,95,78,36),box(initial,953,95,78,36)))
                d.click(872,111);snap('13-size-back',lambda im:same(box(im,953,95,78,36),box(initial,953,95,78,36)))
                clear(90,112,6);d.text('1.1 '*24+'8.26')
                def pscore(im,x):return float(cv2.matchTemplate(np.array(box(im,x,138,410,96)),tpl,cv2.TM_CCOEFF_NORMED).max())
                snap('14-long-start',lambda im:pscore(im,76)<.88 and pscore(im,556)<.88)
                wheel(201,180,-12000);snap('15-long-left-last',lambda im:pscore(im,76)>.98 and pscore(im,556)<.88)
                wheel(650,180,-12000);end=snap('16-long-pair-last',lambda im:min(pscore(im,76),pscore(im,556))>.98)
                result['long_last']=[pscore(end,76),pscore(end,556)];passed('25 signs; independent horizontal scroll reaches exact final glyph in raw and PUA')
                settled=until(lambda:(lambda v:v if v and v[1]==0 and v[2]>idle[2] else None)(title()),'stats settle after GUI events')
                time.sleep(.45);check(settled==title(),'idle title should not draw again');result['backend']=settled[0];d.close()
        finally:win.set_dpi(prev)
    with trace.open() as f:rows=list(csv.reader(f))
    recent=[];derived=[];last=-1;sequence=0
    for row in rows:
        if row[0]=='drawn':
            at,seq=map(int,row[1:]);check(seq==sequence+1 and at>=last,'non-monotone frame record');sequence=seq;last=at;recent.append(at)
        if row[0]=='title':
            at,total,fps=map(int,row[1:4]);check(total==sequence,'title total is not real Drawn count')
            check(fps==sum(at-10**9<t<=at for t in recent),'title FPS is not rolling 1 second Drawn count');derived.append((row[4],fps,total))
    check(any(x[1]>0 for x in derived) and all(t in derived for t in observed),'native window caption/event trace mismatch')
    result['cumulative_drawn']=sequence;result['validated_title_updates']=len(derived);passed('every title counter independently recomputed from actual Drawn completions')
    (out/'acceptance.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
if __name__=='__main__':main()

