"""Independent live input test, on a private Win32 desktop (never switches the real display)."""
from pathlib import Path
import sys,time,json,uuid,ctypes
import native_gui_probe as ng
from isolated_win32 import TestDesktop
from visual_probe import require

def main():
    exe=Path(sys.argv[1]).resolve();out=Path(sys.argv[2]).resolve()/('nav-'+uuid.uuid4().hex[:8])
    out.parent.mkdir(parents=True,exist_ok=True)
    log=out/'events.log'
    with TestDesktop() as desktop:
      win=ng.WindowSystem(desktop);win.set_dpi(ctypes.c_void_p(-4))
      with ng.Demo(win,exe,'Rune FMX - data acceptance',out,[str(log)]+(['--four'] if '--four' in sys.argv else [])) as demo:
        demo.start();demo.resize(900,520)
        time.sleep(.45)
        def hint(code,desc):
          print(code,desc,flush=True)
          demo.save_frame(code)
        def drag(x,y,x2,y2):
          move,down,up=0x200,0x201,0x202
          point=lambda a,b: ng.pack_pt(*demo.physical(a,b))
          demo.post(move,0,point(x,y));time.sleep(.07);demo.post(down,1,point(x,y));time.sleep(.08)
          for u in range(1,9):
            demo.post(move,1,point(x+(x2-x)*u/8,y+(y2-y)*u/8));time.sleep(.027)
          demo.post(up,0,point(x2,y2));time.sleep(.14)
        def logs():return log.read_text('utf-8-sig').splitlines() if log.exists() else []
        def check(name,kind,pred):
          def seen():
            for n in logs():
              if not n.startswith(name+' '+kind+' '):continue
              data=json.loads(n.split(' ',2)[2])
              if pred(data): return data
            return None
          return ng.await_observed(name+' '+kind+' in '+str(log),seen,3)
        hint('00-base',str(out))
        if '--four' in sys.argv:
          demo.resize(640,440);time.sleep(.25)
          for x,key in [(245,'DataTabNotes'),(400,'DataTabExtra3'),(560,'DataTabExtra4'),(75,'DataTabCatalogue')]:
            demo.click(x,49);check('DataTabStrip','select',lambda v,k=key:v['key']==k)
          hint('four-tabs-at-640','four distinct categories reached without scrolling at 640 DIP')
          demo.close()
          print('PASS four tab strip',out);return
        demo.click(260,50);check('DataTabStrip','select',lambda v:v['key']=='DataTabNotes')
        hint('01-notes','genuine tab selected and Rune shows its authored page')
        demo.click(35,50);check('DataTabStrip','select',lambda v:v['key']=='DataTabCatalogue')
        demo.click(56,102);check('DataTree','select',lambda v:v['key']=='DataCityA')
        demo.click(12,80);check('DataTree','expand',lambda v:v['key']=='DataCity' and not v['open'])
        demo.click(350,82);check('DataGrid','sort',lambda v:v['key']=='DataNameCol' and not v['descending'])
        demo.click(350,82);check('DataGrid','sort',lambda v:v['key']=='DataNameCol' and v['descending'])
        demo.click(358,168);check('DataGrid','select',lambda v:v['key'].startswith('row.'))
        drag(474,82,528,82);check('DataGrid','columns',lambda v:any(k=='DataNameCol' and w>163 for k,w in v['widths']))
        drag(315,220,428,220);check('DataSplit','split',lambda v:v['ratio']>.41)
        demo.click(58,430);check('DataDetails','disclosure',lambda v:not v['open'])
        time.sleep(.45);hint('02-edited','data window after table, split and disclosure')
        demo.resize(680,440);time.sleep(.15);hint('03-narrow','resized')
        require(not any(i.startswith('ERROR') for i in logs()),str(logs()))
        demo.close()
    with TestDesktop() as desktop:
      designer=out/'designer.log';child=desktop.spawn(exe,[str(designer),'--designer'],out)
      try:
        require(child.wait(7)==0,'nested designer test returned an error')
        require('PRESERVED independent tags' in designer.read_text('utf-8-sig') and 'VERIFIED nested designer body, owner patch, active-only dispatch and OnClick' in designer.read_text('utf-8-sig'),str(designer))
      finally:
        if child.poll() is None:child.kill()
        child.close()
    print('PASS',out,flush=True)
if __name__=='__main__':main()