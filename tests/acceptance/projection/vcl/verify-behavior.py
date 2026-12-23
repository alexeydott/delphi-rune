"""VCL projection: trusted capability checks and both close vetoes on a private native desktop."""
import argparse,hashlib,json,os,sys,time,subprocess
from pathlib import Path
here=Path(__file__).resolve().parent
repo=next(p for p in here.parents if (p/'delphi/RuneBridge.pas').is_file())
sys.path[:0]=[str(repo/'tests/acceptance/autopilot'),str(repo/'tests/acceptance'),str(repo/'benchmarks/rune-compare')]
from hybrid_fmx import TestDesktop,Windows,await_observed
from win_driver import get_modules
from document_probe import document_run
def validate_audit(matrix):
 # A successful but older executable can still support the document GUI modes.
 # Require the contract witnesses, not simply exit code zero or a pre-existing audit file.
 sentinels={'real RAD23 mouse and drag properties surveyed','preflight did not invoke handlers',
            'TForm.OnMouseWheel','TEdit.OnMouseDown','TButton.OnDragDrop','TPanel.OnGetSiteInfo',
            'late target mouse down blocks edit','late ancestor drag over blocks edit',
            'late root wheel blocks edit','removing the unsupported callbacks restores the valid route'}
 required={m+' unmapped: '+s for m in ('fixed','responsive') for s in sentinels}
 missing=sorted(required-set(matrix))
 failed=[k for k,v in matrix.items() if not (v is True or (isinstance(v,dict) and v.get('correct') is True))]
 if missing or failed:raise AssertionError(f'VCL capability matrix: missing={missing}, failed={failed}')

def run():
 p=argparse.ArgumentParser()
 for n in ('exe','lib','out'):p.add_argument('--'+n,type=Path,required=True)
 a=p.parse_args();exe=a.exe.resolve(strict=True);lib=a.lib.resolve(strict=True);out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
 os.environ['RUNE_BRIDGE_LIB_PATH']=str(lib);os.environ['RUNE_CPU_FIRST']='only'
 result={'passed':False,'exe_sha256':hashlib.file_digest(open(exe,'rb'),'sha256').hexdigest(),'lib_sha256':hashlib.file_digest(open(lib,'rb'),'sha256').hexdigest(),'input':'PID-scoped window messages on an inactive private desktop; no global input'}
 def read(file):
  try:return json.loads(file.read_text(encoding='utf-8-sig'))
  except (OSError,ValueError):return {}
 try:
  with TestDesktop() as desktop:
   app=desktop.spawn(exe,['--audit',str(out/'audit')],exe.parent)
   try:rc=app.wait(20);result['audit']=read(out/'audit/audit.json');result['audit_exit']=rc
   finally:
    if app.poll() is None:app.kill()
    app.close()
   for mode,count in (('close',3),('close-retire',2),('close-late-action',2)):
    dr=out/mode;app=desktop.spawn(exe,['--'+mode,str(dr)],exe.parent);h=None;win=Windows(desktop,app.pid)
    stages=[];result[mode]=stages
    try:
     h=await_observed('one native standalone projection window',lambda:next((h for h,t in win.sys.windows(app.pid) if t=='Projection close ownership'),None),20)
     def own():assert app.poll() is None and win.sys.owner(h)==app.pid and win.sys.windows(app.pid)==[(h,'Projection close ownership')],'wrong native window'
     own();mods=[m for m in get_modules(app) if m.name.lower()=='rune_bridge.dll'];assert len(mods)==1 and mods[0].samefile(lib)
     assert not read(dr/'ready.json')['native_visible']
     for attempt in range(1,count+1):
      own();assert win.sys.post(h,0x10,0,0),'could not request close on owned Rune HWND'
      vote=await_observed('close request '+str(attempt),lambda:read(dr/f'vote-{attempt}.json') or None,6);stages.append(vote)
      source_queries={'close':attempt,'close-retire':1,'close-late-action':attempt-1}[mode]
      source_allows={'close':attempt>=2,'close-retire':True,'close-late-action':attempt>1}[mode]
      expected=dict(source_queries=source_queries,controller_queries=attempt,source_allows=source_allows,controller_allows=(mode!='close' or attempt!=2),native_alive=mode!='close-retire',native_visible=False,close_body_calls=0)
      assert vote==expected,(mode,attempt,vote,expected)
      if attempt<count:
       time.sleep(.15);own()
     try:exit_code=app.wait(15)
     except subprocess.TimeoutExpired:
      result[mode+'_timeout']={'process':app.poll(),'windows':[(hex(x),t) for x,t in win.sys.windows(app.pid)],'returned':read(dr/'returned.json'),'done':read(dr/'done.json')};raise
     assert exit_code==0 and read(dr/'done.json')['source_queries']==source_queries
    finally:
     if app.poll() is None:app.kill()
     app.close()
   result['documents']={mode:document_run(desktop,exe,lib,out/('document-'+mode),mode)
                        for mode in ('hybrid','fixed','responsive')}
  assert rc==0,result['audit'];validate_audit(result['audit']);result['passed']=True
 finally:(out/'receipt.json').write_text(json.dumps(result,indent=2),encoding='utf8')
 print('PASS: VCL capability bounds, close ownership and three document workflows (13 OS close requests).')
if __name__=='__main__':run()
