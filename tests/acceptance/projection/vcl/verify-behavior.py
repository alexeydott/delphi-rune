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
            'late root wheel blocks edit','removing the unsupported callbacks restores the valid route',
            'late hover is rejected until reload','proper hover payload and original sender',
            'reject nonempty invalid and trailing hover data','reserve opposite and native tracking companions',
            'disabled tracked target','hidden tracked ancestor','late native child invalidates captured leaf','retired hover claim stays consumed'}
 required={m+' unmapped: '+s for m in ('fixed','responsive') for s in sentinels}
 required|={m+' shortcuts: '+s for m in ('fixed','responsive') for s in (
            'primary only on nested list externally owned registered action',
            'secondary only on nested list externally owned registered action',
            'read-only preflight did not create an empty secondary list',
            'action manager registered shortcut','failed shortcut replacement preserves preceding document and receiver',
            'late shortcut cannot escape into fallback or another receiver',
            'late manager registration rejects existing route','action-linked button still executes its actual action once',
            'native list boundary ignores nested unvisited list')}
 required|={m+' update: '+s for m in ('fixed','responsive') for s in (
            'native own update disables and re-enables button then executes',
            'native external list update disables and re-enables button then executes',
            'native application update disables and re-enables button then executes',
            'mapped own update refused','mapped external list update refused','mapped application update refused',
            'rejected replacement preserves previous document receiver',
            'late mapped update invokes no callback or fallback','late update invalidates captured edit route',
            'removed update restores ordinary mapped action','late linking to previously unlinked update action rejects press')}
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
   haw={}
   for mode in ('native','fixed','responsive','measured'):
    dr=out/('hover-'+mode);app=desktop.spawn(exe,['--hover-'+mode,str(dr)],exe.parent)
    try:
     hrc=app.wait(35);data=read(dr/'hover.json');assert hrc==0 and data.get('complete') is True,(mode,hrc,(dr/'failure.txt').read_text('utf-8-sig') if (dr/'failure.txt').exists() else data)
     if mode!='native':assert Path(data['dll']).samefile(lib),(data['dll'],lib)
     haw[mode]=data
    finally:
     if app.poll() is None:app.kill()
     app.close()
   order=['enter:Entry','leave:Entry','enter:Apply','leave:Apply','enter:HintLeaf','leave:HintLeaf','enter:Flag','leave:Flag']
   for mode in ('native','fixed','responsive'):
    assert haw[mode]['leaf_sequence']==order
    if mode!='native':assert haw[mode]['clicks']==1 and haw[mode]['pointer_fallbacks']==0
   trials=haw['measured']['measured'];assert len(trials)==24 and {(x['source_ppi'],x['bottom_anchor']) for x in trials}=={(dpi,a) for dpi in (96,144,192) for a in (False,True)} and sum(x['edge_probes'] for x in trials)==192
   result['physical_hover']=haw
   result['documents']={mode:document_run(desktop,exe,lib,out/('document-'+mode),mode)
                        for mode in ('hybrid','fixed','responsive')}
  assert rc==0,result['audit'];validate_audit(result['audit']);result['passed']=True
 finally:(out/'receipt.json').write_text(json.dumps(result,indent=2),encoding='utf8')
 print('PASS: VCL capability bounds, leaf hover, measured AutoSize edit and three document workflows (13 OS close requests).')
if __name__=='__main__':run()
