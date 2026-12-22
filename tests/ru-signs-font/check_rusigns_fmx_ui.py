"""Repeatable UI parity/regression gate: official FMX Autopilot plus input limited to one task-owned HWND on a private desktop."""
import argparse,asyncio,base64,ctypes as C,ctypes.wintypes as W,hashlib,io,json,os,re,sys,time
from pathlib import Path
from mcp import ClientSession,StdioServerParameters
from mcp.client.stdio import stdio_client
from PIL import Image,ImageChops

async def run(a):
    sys.path.insert(0,str(a.project/'tests'/'acceptance'))
    from isolated_win32 import TestDesktop
    from native_gui_probe import WindowSystem,pack_pt
    out=a.out.resolve();out.mkdir(parents=True,exist_ok=True)
    records=[];info={'exe_sha256':hashlib.sha256(a.exe.read_bytes()).hexdigest(),'renderer':a.renderer,'force_private':a.explicit_private,'checks':records}
    def ok(value,description):
        if not value: raise AssertionError(description)
        records.append(description)
    def same(i,j):return i.size==j.size and ImageChops.difference(i,j).getbbox() is None
    def chrom(i):return sum(n for n,v in i.getcolors(i.width*i.height) if max(v)-min(v)>55)
    args=(['--explicit-private'] if a.explicit_private else [])+(['--'+a.renderer] if a.renderer else [])
    with TestDesktop() as desktop:
        p=desktop.spawn(a.exe.resolve(),args,Path(os.environ['SystemRoot'])/'System32')
        w=WindowSystem(desktop);root='RuSignsFmx.'
        try:
            async with stdio_client(StdioServerParameters(command=str(a.autopilot_exe))) as (r,sw):
              async with ClientSession(r,sw) as s:
                await s.initialize()
                async def cmd(name,values):
                    res=await s.call_tool(name,{'pid':p.pid,**values})
                    texts=[v.text for v in res.content if v.type=='text']
                    if getattr(res,'isError',False):raise RuntimeError(name+': '+str(texts))
                    val=None
                    if texts:
                        try:val=json.loads(texts[0])
                        except ValueError:val=texts[0]
                    if isinstance(val,dict) and (val.get('error') or val.get('stoppedReason')):raise RuntimeError(name+': '+str(val))
                    return (val.get('result',val) if isinstance(val,dict) else val),res
                async def read(id):
                    v,_=await cmd('get_text',dict(path=root+id));return v.get('text',v.get('value','')) if isinstance(v,dict) else v
                async def change(id,text):await cmd('set_text',dict(path=root+id,text=text))
                async def click(id):await cmd('click',dict(path=root+id))
                async def prop(id,key,value):await cmd('set_property',dict(path=root+id if id else 'RuSignsFmx',propName=key,value=str(value)))
                async def img(id='',save=''):
                    await asyncio.sleep(.075)
                    opts=dict(path=root+id) if id else dict(form='RuSignsFmx')
                    _,res=await cmd('screenshot',opts);raw=base64.b64decode(next(b for b in res.content if b.type=='image').data)
                    im=Image.open(io.BytesIO(raw)).convert('RGB')
                    if save:im.save(out/(save+'.png'))
                    return im
                def title():return w.title(hwnd)
                def counter():
                    m=re.search(r'\| (.*?) \| FPS \(painted\): (\d+) \| frames: (\d+)$',title())
                    return (m.group(1),int(m.group(2)),int(m.group(3))) if m else ('',-1,-1)
                async def until(pred,limit=4):
                    start=time.monotonic()
                    while time.monotonic()<start+limit:
                        v=pred()
                        if v:return v
                        await asyncio.sleep(.07)
                    return None
                def locate():return next((h for h,t in w.windows(p.pid) if t.startswith('Road Signs - FMX')),None)
                hwnd=await until(locate,12);ok(hwnd,'Native specimen window started from unrelated current directory')
                await asyncio.sleep(.25)
                actual_count=await read('ShownCount');ok(actual_count=='Показано 332 из 332',actual_count)
                ok('RuSignsFont Hybrid' in await read('FontStatus'),'Verified local font family recorded')
                main=await img(save='initial');info['initial_client']=main.size;ok(main.size==(1040,730),f'Default client 1040×730, observed {main.size}')
                def loc(role):
                    rect=W.RECT();w.get_client(hwnd,C.byref(rect));return rect.right/main.width,rect.bottom/main.height
                sx,sy=loc('client')
                def pointer(x,y):
                    pt=pack_pt(round(x*sx),round(y*sy));w.post(hwnd,0x200,0,pt);w.post(hwnd,0x201,1,pt);w.post(hwnd,0x202,0,pt)
                # Compare the native window's screenshot (not generic images): both exact same raster.
                def section(im,x,y,width,height):return im.crop((x,y,x+width,y+height))
                window=main.getpixel((4,4));ok(window in ((247,248,251),(21,26,34)),'Theme is a known Light/Dark palette')
                border=main.getpixel((90,96));edge=(129,144,163) if window==(247,248,251) else (101,118,139)
                ok(max(abs(v-ref) for v,ref in zip(border,edge))<=4,'Edit outline matches the shared theme edge: '+str(border))
                row_color=(255,255,255) if window==(247,248,251) else (38,53,74)
                raw0=section(main,76,132,410,111);direct0=section(main,556,132,410,111)
                ok(same(raw0,direct0) and chrom(raw0)>50,'GSUB and private-use previews match, contain real coloured pixels')
                c1=section(main,32,315,65,112);c2=section(main,103,315,65,112)
                ok(same(c1,c2) and chrom(c1)>30,'First card shows two simultaneous matching road signs')
                def columns(im):
                    line=im.crop((0,293,im.width,294));n=0;counts=[]
                    for px in line.get_flattened_data():
                        if px==row_color:n+=1
                        else:
                            if n>80:counts.append(n)
                            n=0
                    if n>80:counts.append(n)
                    return len(counts)
                ok(columns(main)==6,'Six complete gallery cards across at 1040 DIP')
                # Use runtime property on each real styled control; assures a private family setting, not a copied font only.
                faces=[]
                for id in ('Heading','CodeInput','CodeFilter','SizeDown','SizeUp','SizeLabel'):
                    v,_=await cmd('read_property',dict(path=root+id,propName='Font.Family'))
                    faces.append(str(v.get('value',v) if isinstance(v,dict) else v))
                info['ui_families']=faces;ok(len(set(faces))==1 and ('Inter' in faces[0] or re.search('I[0-9A-F]{4}',faces[0])),'One private Inter face on headings, edits, buttons and size')
                pointer(242,344);await asyncio.sleep(.12);ok(await read('CodeInput')=='1.2','Second card click inserts the actual dotted code')
                await change('CodeInput','bad');ok('bad' in await read('Validation'),'Invalid input is diagnosed')
                invalid=await img();empty=section(invalid,76,132,410,111);ok(chrom(empty)==0 and not same(empty,raw0),'Invalid input clears both old signs')
                await change('CodeInput','1.10');valid=await img();ok(await read('Validation')=='' and not same(section(valid,76,132,410,111),raw0),'Longer prefix 1.10 renders a different sign and clears the error')
                await change('CodeInput','1.10 BAD 8.4.3.1');mixed=await img(save='mixed');ok('BAD' in await read('Validation'),'Mixed sequence lists only invalid tokens')
                await change('CodeInput','1.10\u00a08.4.3.1');good=await img()
                ok(same(section(mixed,76,132,410,111),section(good,76,132,410,111)) and same(section(good,76,132,410,111), section(good,556,132,410,111)),'Mixed valid tokens preserve order and Unicode whitespace in both independent previews')
                await change('CodeInput','1.4.1');tall=await img('LigaturePreview')
                thumb=tall.crop((0,0,65,111));ink=thumb.convert('L').point(lambda x:255 if x<125 else 0).getbbox()
                ok(ink is not None and 0<ink[1]<ink[3]<thumb.height,'Tall sign fits without vertical cropping')
                await change('CodeFilter','8.4.3.1');ok(await read('ShownCount')=='Показано 1 из 332','Filter narrows to one nested code')
                await change('CodeFilter','none');ok(await read('ShownCount')=='Показано 0 из 332','Nonmatching filter clears cards')
                await change('CodeFilter','');await change('CodeInput','1.1');ok(await read('ShownCount')=='Показано 332 из 332','Clearing filter restores complete gallery')
                await click('SizeUp');ok(await read('SizeLabel')=='72 px','Plus button increases both gallery and previews by 8 px')
                await click('SizeDown');ok(await read('SizeLabel')=='64 px','Minus button restores both at 64px')
                for target,expect in ((1030,5),(1032,6),(900,5),(640,3),(1040,6)):
                    await prop('','ClientWidth',target);await prop('','ClientHeight',420 if target==640 else (730 if target==1040 else 600))
                    im=await img(save='compact' if target==640 else '');ok(im.width==target and columns(im)==expect,f'Grid reflows to {expect} at {target} DIP')
                    if target==640:
                        ok(same(section(main,20,74,228,20),section(im,20,74,228,20)),'Full code field label, not an ellipsis, in the compact client')
                        ok(same(section(main,20,136,35,17),section(im,12,136,35,17)),'Complete GSUB heading matches at 1040 and 640 DIP')
                await cmd('send_keys',dict(path=root+'SignGrid',keys='End'));await cmd('send_keys',dict(path=root+'SignGrid',keys='Enter'))
                ok(await read('CodeInput')=='8.26','End + Enter reaches last sign in full scrollable grid')
                await cmd('send_keys',dict(path=root+'SignGrid',keys='Home'));await cmd('send_keys',dict(path=root+'SignGrid',keys='Enter'))
                ok(await read('CodeInput')=='1.1','Home + Enter returns to first sign')
                # Each viewport must be independently scrollable, not just contain a long offscreen backing surface.
                import numpy as np, cv2
                await change('CodeInput','8.26');ref=await img()
                template=np.array(section(ref,76+2,135,58,87))
                def hit(im,x):return float(cv2.matchTemplate(np.array(section(im,x,132,410,104)),template,cv2.TM_CCOEFF_NORMED).max())
                await change('CodeInput','1.1 '*24+'8.26');long_start=await img()
                ok(max(hit(long_start,76),hit(long_start,556))<.91,'Distinct last sign initially lies outside both horizontal viewports')
                await cmd('send_keys',dict(path=root+'LigaturePreview',keys='End'));await asyncio.sleep(.2);long_left=await img()
                ok(hit(long_left,76)>.95 and hit(long_left,556)<.91,'End scrolls GSUB to the real last sign without moving PUA: '+str([hit(long_left,x) for x in (76,556)]))
                await cmd('send_keys',dict(path=root+'PuaPreview',keys='End'));await asyncio.sleep(.2);long_both=await img()
                ok(min(hit(long_both,76),hit(long_both,556))>.95,'PUA can separately scroll to the same last glyph')
                await change('CodeInput','1.1')
                # A non-edit control has focus to exclude a genuinely blinking text caret.
                await cmd('send_keys',dict(path=root+'SignGrid',keys='Home'))
                deadline=await until(lambda:counter() if counter()[1]==0 and counter()[2]>0 else None,6)
                ok(deadline,'Idle title reaches zero painted frames/s after prior real work: '+title())
                _,_,before=deadline;await asyncio.sleep(1.05);backend,fps,frames=counter()
                ok(backend and before==frames and fps==0,'Title sampler alone does not paint any client frames')
                await prop('','ClientWidth',1018);await until(lambda: counter()[2]>before,4)
                after=counter();ok(after[2]>before,'A real same-window resize increments the painted-frame count')
                info['frames']={'idle_total':before,'after_resize':after[2],'backend':after[0],'idle_fps':0}
                await prop('','ClientWidth',1040)
                info['passed']=True;print(f'{len(records)} checks passed',flush=True)
        finally:
            (out/'autopilot.json').write_text(json.dumps(info,ensure_ascii=False,indent=2),'utf8')
            for h,t in w.windows(p.pid):
                if t.startswith('Road Signs - FMX'): w.post(h,0x10,0,0);break
            try:p.wait(7)
            except Exception:
                if p.poll() is None:p.kill();p.wait(3)
            p.close()

if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('--exe',type=Path,required=True);a.add_argument('--project',type=Path,required=True)
    a.add_argument('--autopilot-exe',type=Path,required=True);a.add_argument('--out',type=Path,required=True)
    a.add_argument('--renderer',choices=['cpu','gpu','auto']);a.add_argument('--explicit-private',action='store_true');asyncio.run(run(a.parse_args()))
