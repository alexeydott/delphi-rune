"""Compile and exercise the same non-GUI consumer against a specified genuine current SDK."""
import argparse, hashlib, json, os, re, subprocess, sys, tempfile
from loop_fixture import build as make_fixture
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument('library', type=Path)
p.add_argument('--source',default='RuneHostControllerTests.dpr')
p.add_argument('--rad',type=Path,default=Path(r'D:\Embarcadero RAD Studio\23.0'))
p.add_argument('--only', choices=['direct','lazy'])
p.add_argument('--output',type=Path,help='Isolated local reports and build products')
a=p.parse_args()
tests=Path(__file__).resolve().parent; base=tests.parent
repo=next(d for d in tests.parents if (d/'sdk/rune_bridge_contract.json').is_file())
src=tests/a.source;lib=a.library.resolve(strict=True)
win=os.name=='nt';platform='win64' if win else 'linux64';core=repo/'delphi'
sdk=base/'core' if (base/'core/RuneHostController.pas').is_file() else core
scratch=a.output.resolve() if a.output else (base/'out' if sdk!=core else repo/'target/controller-acceptance')
scratch.mkdir(parents=True,exist_ok=True)
def digest(f): return hashlib.sha256(f.read_bytes()).hexdigest()
receipt={'library':str(lib),'sha256':digest(lib),'source':a.source,'tests':{}}
for mode in ([a.only] if a.only else ['lazy','direct']):
    out=scratch/(platform+'-'+mode); out.mkdir(parents=True,exist_ok=True); units=out/'units';units.mkdir(exist_ok=True)
    env=os.environ.copy()
    if win:
        rad=a.rad
        cmd=[rad/'bin'/'dcc64.exe','-Q','-B','-NSSystem;System.Win;Winapi','-U'+str(sdk)+';'+str(core)+';'+str(rad/'lib'/'win64'/'release'),'-I'+str(core),'-E'+str(out),'-N0'+str(units)]
        env['PATH']=str(lib.parent)+';'+str(rad/'bin')+';'+env['PATH']
        if mode=='direct':cmd.append('-DRUNE_BRIDGE_STATIC')
        exe=out/(src.stem+'.exe')
    else:
        cmd=['fpc','-B','-O1','-Fu'+str(sdk),'-Fu'+str(core),'-Fi'+str(core),'-FU'+str(units),'-FE'+str(out),'-Fl'+str(lib.parent)]
        if mode=='direct':cmd.append('-dRUNE_BRIDGE_STATIC')
        env['LD_LIBRARY_PATH']=str(lib.parent)+(':'+env['LD_LIBRARY_PATH'] if env.get('LD_LIBRARY_PATH') else '')
        exe=out/src.stem
    c=subprocess.run(list(map(str,[*cmd,src])),cwd=out,env=env,capture_output=True)
    log=(c.stdout+c.stderr).decode('utf-8','replace')
    (out/'compile.log').write_text(log,encoding='utf-8')
    if c.returncode: print(log[-4000:]);sys.exit(c.returncode)
    if (out/lib.name).exists():raise SystemExit('Ambiguous native library beside executable: '+str(out/lib.name))
    def check(candidate, flags):
        e=env.copy();key='PATH' if win else 'LD_LIBRARY_PATH'
        e['RUNE_BRIDGE_LIB_PATH']=str(candidate);e[key]=str(candidate.parent)+(os.pathsep+e[key] if e.get(key) else '')
        result=subprocess.run([str(exe),*flags],cwd=out,env=e,capture_output=True,timeout=60)
        summary=(result.stdout+result.stderr).decode('utf8','replace').strip()
        if result.returncode or not re.search(r'PASS [1-9]\d* controller assertions',summary):
            raise SystemExit(f'{exe.name}: exit={result.returncode} '+summary[-1800:])
        return summary
    genuine=check(lib,[])
    with tempfile.TemporaryDirectory(dir=scratch,prefix='local-close-fixture-') as tmp:
        fixture=make_fixture(repo,Path(tmp))
        synthetic=check(fixture,['--loop-fixture'])
    receipt['tests'][mode]={'genuine':genuine,'close_query_fixture':synthetic}
    print(mode,receipt['tests'][mode],flush=True)
assert digest(lib)==receipt['sha256']
(scratch/('result-'+platform+'.json')).write_text(json.dumps(receipt,indent=2)+'\n',encoding='utf-8')
