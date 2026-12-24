"""Compile and exercise the same non-GUI consumer against a specified genuine current SDK."""
import argparse, hashlib, json, os, re, subprocess, sys, tempfile
from loop_fixture import build as make_fixture
from pathlib import Path
def resolve_rad(requested):
    # Selection follows build-win64-common.ps1: an invalid explicit or BDS
    # selection never falls through to some other installed compiler.
    chosen = requested
    origin = '--rad'
    if chosen is None and os.environ.get('BDS', '').strip():
        chosen = Path(os.environ['BDS'].strip())
        origin = 'BDS'
    if chosen is None:
        import winreg
        found = {}
        key = r'Software\Embarcadero\BDS\23.0'
        for hive, view in (
            (winreg.HKEY_CURRENT_USER, 0),
            (winreg.HKEY_LOCAL_MACHINE, winreg.KEY_WOW64_32KEY),
            (winreg.HKEY_LOCAL_MACHINE, winreg.KEY_WOW64_64KEY),
        ):
            try:
                with winreg.OpenKey(hive, key, 0, winreg.KEY_READ | view) as handle:
                    value, _ = winreg.QueryValueEx(handle, 'RootDir')
                candidate = Path(os.path.expandvars(str(value))).resolve(strict=True)
                if (candidate / 'bin/dcc64.exe').is_file():
                    found[os.path.normcase(str(candidate))] = candidate
            except (OSError, ValueError, TypeError):
                continue
        if len(found) != 1:
            raise SystemExit('Cannot select one RAD Studio 23.0 Win64 installation; open its RAD command prompt or pass --rad <installation-root>.')
        chosen = next(iter(found.values()))
        origin = 'RAD Studio 23.0 registry'
    rad = chosen.resolve()
    for relative in ('bin/dcc64.exe', 'bin/CodeGear.Delphi.Targets', 'lib/win64/release/System.dcu'):
        if not (rad / relative).is_file():
            raise SystemExit(f'Invalid Win64 Delphi installation selected by {origin}: missing {relative}. Pass --rad <installation-root>.')
    try:
        info = subprocess.run([str(rad / 'bin/dcc64.exe'), '-?'], capture_output=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        raise SystemExit(f'Cannot identify the Win64 Delphi compiler selected by {origin}; pass --rad <installation-root>.')
    lines = (info.stdout + info.stderr).decode('utf-8', errors='replace').splitlines()
    match = re.search(r'\b(?P<major>\d+)\.\d+(?:\.\d+)*\s*$', lines[0]) if lines else None
    if info.returncode or not match or match.group('major') != '36':
        if origin != '--rad':
            raise SystemExit(f'{origin} does not identify RAD Studio 23.0 / Delphi 12 Win64 compiler 36.x; pass --rad explicitly.')
        print('Warning: explicitly selected compiler is outside the tested RAD Studio 23.0 matrix.', file=sys.stderr)
    return rad


p=argparse.ArgumentParser()
p.add_argument('library', type=Path)
p.add_argument('--source',default='RuneHostControllerTests.dpr')
p.add_argument('--rad', type=Path, help='RAD Studio Win64 installation root; defaults to BDS or the unique RAD 23.0 registry installation')
p.add_argument('--only', choices=['direct','lazy'])
p.add_argument('--output',type=Path,help='Isolated local reports and build products')
a=p.parse_args()
tests=Path(__file__).resolve().parent; base=tests.parent
repo=next(d for d in tests.parents if (d/'sdk/rune_bridge_contract.json').is_file())
src=tests/a.source;lib=a.library.resolve(strict=True)
win=os.name=='nt';platform='win64' if win else 'linux64';core=repo/'delphi'
rad=resolve_rad(a.rad) if win else None
sdk=base/'core' if (base/'core/RuneHostController.pas').is_file() else core
scratch=a.output.resolve() if a.output else (base/'out' if sdk!=core else repo/'target/controller-acceptance')
scratch.mkdir(parents=True,exist_ok=True)
def digest(f): return hashlib.sha256(f.read_bytes()).hexdigest()
receipt={'library':str(lib),'sha256':digest(lib),'source':a.source,'tests':{}}
for mode in ([a.only] if a.only else ['lazy','direct']):
    out=scratch/(platform+'-'+mode); out.mkdir(parents=True,exist_ok=True); units=out/'units';units.mkdir(exist_ok=True)
    env=os.environ.copy()
    if win:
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
