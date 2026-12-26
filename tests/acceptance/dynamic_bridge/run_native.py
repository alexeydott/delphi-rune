"""Independent dynamic/static loader acceptance. Run with --help; see the adjacent README.md."""
import argparse, os, sys, json, shutil, subprocess, hashlib, traceback, tempfile
from datetime import datetime, timezone
from pathlib import Path
from contract_fixtures import build as build_contract_fixtures
from snapshot_shape import cases as snapshot_shape_cases
w = os.name == 'nt'
here = Path(__file__).resolve().parent
libname = 'rune_bridge.dll' if w else 'librune_bridge.so'
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--root',type=Path,required=True,help='Rune FMX repository root')
parser.add_argument('--library',dest='lib',type=Path,help='Genuine, complete native bridge')
parser.add_argument('--units',dest='core',type=Path,help='Pascal units under test (default ROOT/delphi)')
parser.add_argument('--output',type=Path,help='Parent for reports and isolated scratch (default ROOT/target/loader-acceptance)')
parser.add_argument('--delphi-root',type=Path,help='RAD Studio installation (or BDS); Windows only')
parser.add_argument('--msvc-bin',type=Path,help='Windows MSVC bin/Hostx64 containing x64/ and x86/; normally found automatically')
parser.add_argument('--fpc',default='fpc',help='Linux Free Pascal executable')
args=parser.parse_args()
repo=args.root.resolve(strict=True)
args.core=(args.core or repo/'delphi').resolve(strict=True)
args.lib=(args.lib or repo/'build'/('win64' if w else 'linux-x64')/libname).resolve(strict=True)
report_dir=((args.output or repo/'target'/'loader-acceptance')/('win64' if w else 'linux64')).resolve()
report_dir.mkdir(parents=True,exist_ok=True)
logfile=report_dir/'commands.log'

def windows_tools():
    configured=args.delphi_root or os.environ.get('BDS')
    if not configured: parser.error('Windows Delphi requires --delphi-root or BDS')
    rad=Path(configured).resolve(strict=True)
    if args.msvc_bin:
        msvc=args.msvc_bin
    else:
        vf=os.environ.get('VCToolsInstallDir')
        if vf:
            msvc=Path(vf)/'bin'/'Hostx64'
        else:
            vs=os.environ.get('VSINSTALLDIR')
            if not vs:
                basepf=os.environ.get('ProgramFiles(x86)') or os.environ.get('ProgramFiles')
                if not basepf: parser.error('Specify --msvc-bin for the installed MSVC x64/x86 compiler')
                finder=Path(basepf)/'Microsoft Visual Studio'/'Installer'/'vswhere.exe'
                if not finder.is_file(): parser.error('vswhere.exe not found; specify --msvc-bin')
                vs=subprocess.check_output([finder,'-latest','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath','-utf8'],encoding='utf8').strip()
            if not vs: parser.error('No MSVC x64/x86 installation; specify --msvc-bin')
            tools=Path(vs)/'VC'/'Tools'/'MSVC'
            variants=sorted((p for p in tools.iterdir() if (p/'bin'/'Hostx64'/'x64'/'cl.exe').is_file()),
                            key=lambda p:tuple(int(part) for part in p.name.split('.') if part.isdigit()),reverse=True)
            if not variants: parser.error('No MSVC x64/x86 compiler; specify --msvc-bin')
            msvc=variants[0]/'bin'/'Hostx64'
    msvc=msvc.resolve(strict=True)
    for binary in (rad/'bin'/'dcc64.exe',msvc/'x64'/'cl.exe',msvc/'x86'/'cl.exe',msvc/'x64'/'link.exe',msvc/'x86'/'link.exe',msvc/'x64'/'dumpbin.exe'):
        if not binary.is_file(): parser.error('Missing compiler tool: '+str(binary))
    return rad,msvc

if w:
    import ctypes
    ctypes.windll.kernel32.SetErrorMode(ctypes.windll.kernel32.GetErrorMode() | 0x0001 | 0x0002 | 0x8000)
    RAD,MSVC=windows_tools()
rows=[]; build_info={}
def digest(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for chunk in iter(lambda:f.read(1<<20),b''): h.update(chunk)
    return h.hexdigest()
def run(cmd, *, cwd=here, env=None, ok=True, timeout=60):
    cmd=list(map(str,cmd)); p=subprocess.run(cmd,cwd=cwd,env=env,capture_output=True,timeout=timeout)
    out=p.stdout.decode('utf-8','replace')+'\n'+p.stderr.decode('utf-8','replace')
    with logfile.open('a',encoding='utf-8') as f:
        f.write('cwd: '+str(cwd)+'\n'+repr(cmd)+'\n'+out+'\nexit='+str(p.returncode)+'\n')
    if ok and p.returncode: raise RuntimeError(f'{cmd[0]} returned {p.returncode}\n{out[-2700:]}')
    return out, p.returncode
def source_input_hashes():
    return {f:digest(args.core/f) for f in ('RuneBridge.pas','RuneEmbedded.pas','RuneFpcFloatEnv.pas','RuneErrors.pas','RuneTheme.pas','RuneWireUtf8.pas','RuneBridge.Imports.inc','RuneBridge.Loader.inc','RuneBridge.Contract.inc','RuneSdkContract.inc','RuneBridge.Forwards.inc','RuneRibbon.pas','RuneRibbon.SurfaceTypes.inc','RuneRibbon.SurfaceWire.inc')}
def ensure(a, reason):
    if not a: raise AssertionError(str(reason))
def hardlink_or_copy(src,dest):
    dest.parent.mkdir(parents=True,exist_ok=True)
    if dest.exists():
        # Hardlinks and copies may come from an older checkout. Only replace this QA-owned file.
        if src.samefile(dest) or digest(src)==digest(dest): return
        dest.unlink()
    try: os.link(src,dest)
    except OSError: shutil.copy2(src,dest)
def configure_paths():
    global good,pathgood,portable,cdir,broken,missingdep,wrong,last_export,adapter
    good=base/'unicode-Проект 音'/libname
    pathgood=base/'path-good'/libname
    portable=base/'portable'/libname
    cdir=base/'untrusted-working-dir'
    broken=base/'missing-export'/libname; missingdep=base/'orphaned-dependency'/libname
    wrong=base/'wrong-arch'/libname
    last_export=base/'missing-last-export'/libname
    adapter=base/'official-abi-adapter'/'libqa_link_adapter.so'
    for p in [good.parent,pathgood.parent,portable.parent,cdir,broken.parent,missingdep.parent,wrong.parent,base/'plain',base/'static',base/'fixtures']:
        p.mkdir(parents=True,exist_ok=True)
def prepare():
    ensure(args.lib.is_file(),args.lib); ensure(args.core.is_dir(),args.core)
    # Force two distinct physical good binary files, independent of OS inode aliasing.
    hardlink_or_copy(args.lib,good)
    if not pathgood.exists() or digest(pathgood)!=digest(args.lib): shutil.copy2(args.lib,pathgood)
    hardlink_or_copy(args.lib,portable)
    hardlink_or_copy(args.lib,cdir/libname)
    hardlink_or_copy(args.lib,base/'static'/libname)
    c=here/'qa_stub.c'; fx=base/'fixtures'
    if w:
        bindir=MSVC
        for machine,cflags,tag,export,dep in [('x64',[],'partial',broken,None), ('x64',['/DQA_DEP'],'private',fx/'qa_private.dll',None),
                                      ('x64',['/DQA_LINK_DEP'],'depconsumer',missingdep,fx/'qa_private.lib'),
                                      ('x86',[],'wrongmachine',wrong,None)]:
            obj=fx/(tag+'.obj'); importlib=fx/(('qa_private' if tag=='private' else tag)+'.lib')
            run([bindir/machine/'cl.exe','/nologo','/c','/GS-','/O1',*cflags,'/Fo'+str(obj),c])
            link=[bindir/machine/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:'+machine,'/out:'+str(export),'/implib:'+str(importlib),obj]
            if dep: link.append(dep)
            run(link)
        depimports,_=run([bindir/'x64'/'dumpbin.exe','/nologo','/imports',missingdep])
        ensure('qa_private.dll' in depimports.lower(), 'isolated missing-dependency fixture did not import its private dependency')
    else:
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-o',broken,c])
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-DQA_DEP','-Wl,-soname,libqa_private.so','-o',fx/'libqa_private.so',c])
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-DQA_LINK_DEP','-o',missingdep,c,'-L'+str(fx),'-lqa_private'])
        deps,_=run(['readelf','-d',missingdep]); ensure('libqa_private.so' in deps, 'missing private ELF dependency not linked')
    global fixtures, last_export
    fixtures=build_contract_fixtures(args.core,base/'contract-fixtures',MSVC/'x64' if w else None,manifest=repo/'sdk'/'rune_bridge_contract.json')
    last_export=fixtures['missing-required']
    if not w:
        # Ordinary client DSO linked to the genuine official Rune library. It is not
        # itself a Rune bridge: missing own exports must not be inherited transitively.
        adapter.parent.mkdir(exist_ok=True)
        client=fx/'normal_adapter.c'
        client.write_text('#include <stdint.h>\nextern int32_t rune_host_destroy(void*); void qa_adapter_noop(void){(void)rune_host_destroy((void*)0);}',encoding='ascii')
        run(['gcc','-fPIC','-shared','-o',adapter,client,'-L'+str(pathgood.parent),'-Wl,-rpath,$ORIGIN/../path-good','-l:'+libname])
        own,_=run(['nm','-D','--defined-only',adapter]); needed,_=run(['readelf','-d',adapter])
        ensure('qa_adapter_noop' in own and 'rune_host_create' not in own and libname in needed,'client adapter fixture malformed')
    build_info['source_inputs_before']=source_input_hashes()
    build_info['library']=str(args.lib); build_info['source_sha256']=digest(args.lib)
    build_info['utc']=datetime.now(timezone.utc).isoformat(); build_info['core']=str(args.core)
def compile_pascal(src, out, mode):
    units=out/'units'; units.mkdir(exist_ok=True)
    if w:
        rad=RAD
        env=os.environ.copy()
        env.update(BDS=str(rad), BDSINCLUDE=str(rad/'include'),
                   BDSCOMMONDIR=str(Path(env['PUBLIC'])/'Documents'/'Embarcadero'/'Studio'/'23.0'),
                   LANGDIR='EN', PATH=str(rad/'bin')+os.pathsep+env.get('PATH',''))
        msbuild=Path(env['WINDIR'])/'Microsoft.NET'/'Framework'/'v4.0.30319'/'MSBuild.exe'
        defines='RUNE_PROJECT_MANIFEST'+('%3BRUNE_BRIDGE_STATIC' if mode=='static' else '')
        cmd=[msbuild,src.with_suffix('.dproj'),'/t:Rebuild','/p:Config=Release','/p:Platform=Win64',
             '/p:DCC_UnitSearchPath='+str(args.core),'/p:DCC_ExeOutput='+str(out),
             '/p:DCC_DcuOutput='+str(units),'/p:BRCC_OutputDir='+str(units)+'\\',
             '/p:DCC_Define='+defines,'/v:minimal']
        run(cmd,env=env,timeout=100)
    else:
        cmd=[args.fpc,'-B','-O1','-Fu'+str(args.core),'-FU'+str(units),'-FE'+str(out),'-Fl'+str(out),'-k-rpath=$ORIGIN']
        if mode=='static': cmd+=['-dRUNE_BRIDGE_STATIC']
        run([*cmd,src], timeout=100)
def build():
    if w: exe='LoaderProbe.exe'
    else: exe='LoaderProbe'
    src=here/'LoaderProbe.dpr'
    for mode in ('plain','static'):
        out=base/mode
        compile_pascal(src, out, mode)
        ensure((out/exe).is_file() and (out/exe).stat().st_size>10000, f'{mode} probe missing')
        if w: imports,_=run([MSVC/'x64'/'dumpbin.exe','/nologo','/dependents',out/exe])
        else: imports,_=run(['readelf','-d',out/exe])
        found=libname.lower() in imports.lower()
        ensure(found==(mode=='static'), f'Static import check for {mode} returned {found}')
        build_info[mode+'_has_native_import']=found
    hardlink_or_copy(base/'plain'/exe,base/'portable'/exe)
    return exe
def invoke(mode,*p,envlib=None,paths=(),cwd=None,app=None,systemroot=True):
    env=os.environ.copy()
    for key in ('RUNE_BRIDGE_LIB_PATH','LD_LIBRARY_PATH','LD_PRELOAD'): env.pop(key,None)
    if envlib is not None: env['RUNE_BRIDGE_LIB_PATH']=str(envlib)
    sep=';' if w else ':'
    entries=list(map(str,paths))
    if w and systemroot: entries.append(str(Path(os.environ['SYSTEMROOT'])/'System32'))
    env['PATH']=sep.join(entries)
    cwd=cwd or base/'fixtures'; app=app or base/'plain'/exe
    stdout,_=run([app,mode,*p],cwd=cwd,env=env,timeout=24)
    kv={}
    for line in stdout.splitlines():
        if '=' not in line: continue
        key,value=line.split('=',1)
        if key in ['loaded','retry_path','error','fatal_detail']: value=bytes.fromhex(value).decode('utf8')
        kv[key]=value
    ensure('fatal' not in kv,kv)
    return kv
def eqpath(a,b): return os.path.normcase(os.path.normpath(a))==os.path.normcase(os.path.normpath(str(b)))
def loaded(v, path):
    ensure(v.get('code')=='0' and eqpath(v.get('loaded',''),path) and v.get('abi_ok')=='1',v)
def fail(v,code, detail):
    ensure(v.get('class')=='EBridgeLoadError' and v.get('loaded')=='',v)
    ensure(int(v.get('errorcode','0'))==code,v)
    for x in detail: ensure(str(x).casefold() in v.get('error','').casefold(),v)
def test(name,fn):
    try: detail=fn(); rows.append(dict(name=name,status='PASS',evidence=detail))
    except Exception as e:
        rows.append(dict(name=name,status='FAIL',error=str(e),traceback=traceback.format_exc(limit=2)))
    print(rows[-1]['status'],name,flush=True)
def success(label,*p, expect=None,**kw):
    def one():
        v=invoke('load',*p,**kw); loaded(v,expect); return v
    test(label,one)
def failure(label, mode,*p, code, terms,**kwargs):
    def one():
        v=invoke(mode,*p,**kwargs); fail(v,code,terms); return v
    test(label,one)
def embed_owner_fixture():
    # The fixture checks ABI values, not rendering. Genuine toolkit runs are separate.
    results={}
    for mode in ('plain','static'):
        out=base/('embed-'+mode)
        out.mkdir()
        src=here.parent/'RuneEmbeddedSdkTests.dpr'
        hardlink_or_copy(fixtures['embed-session'],out/libname)
        compile_pascal(src,out,mode)
        app=out/(src.stem+('.exe' if w else ''))
        env=os.environ.copy()
        for k in ('RUNE_BRIDGE_LIB_PATH','LD_PRELOAD','LD_LIBRARY_PATH'):
            env.pop(k,None)
        text,_=run([app]+([] if mode=='static' else [out/libname]),cwd=out,env=env)
        ensure('PASS embedded Pascal ABI:' in text,mode+': '+text)
        results[mode+'_fixture']=text.strip()
        if w and mode == 'plain':
            text,_=run([app,'--win-frame-flags',out/libname],cwd=out,env=env)
            ensure('PASS embedded Pascal ABI:' in text, text)
            results['win_scheduler_frame_flags']=text.strip()
        # Exercise all seven *real* exports without a display or fake HWND/XID.
        actual=base/('embed-real-'+mode)
        actual.mkdir()
        hardlink_or_copy(args.lib,actual/libname)
        real_app=actual/app.name
        hardlink_or_copy(app,real_app)
        text,_=run([real_app,'--native-invalid']+([] if mode=='static' else [actual/libname]),cwd=actual,env=env)
        ensure('PASS embedded Pascal ABI:' in text,mode+': '+text)
        results[mode+'_real_negative']=text.strip()
    return results

def suite():
    test('Pascal embedding ABI/lifecycle and real invalid/stale paths, both bindings',embed_owner_fixture)
    absent=base/'absent'/libname
    for flavor,code,needle in (('missing-marker',127,'rune_bridge_sdk_contract_v1'),
                               ('wrong-stamp',1306,'actual'),('missing-required',127,'rune_bridge_control_get_v1'),
                               ('bad-marker-status',1306,'status -8')):
        def rejected(flavor=flavor,code=code,needle=needle):
            v=invoke('contract',fixtures[flavor],envlib=fixtures[flavor])
            fail(v,code,[str(fixtures[flavor]),needle]);ensure(v.get('hostcalls')=='0',v)
            if flavor=='wrong-stamp':ensure('expected' in v['error'] and 'actual' in v['error'],v)
            return v
        test('alpha rejects '+flavor+' without calling host or publishing a table',rejected)
    def bad_theme():
        v=invoke('theme-malformed',fixtures['bad-theme']);ensure(v.get('protocol_error')=='1',v);return v
    test('current contract still rejects contradictory theme readback',bad_theme)
    def snapshot_shapes():
        real=invoke('snapshot-capture',good,repo/'tests/acceptance/RibbonSurfaceConsumer.xml')
        original=json.loads(bytes.fromhex(real['snapshot']).decode('utf8'))
        rows_path=base/'snapshot-shapes.tsv'
        count=snapshot_shape_cases(original,rows_path)
        v=invoke('snapshot-shapes',fixtures['snapshot-readback'],rows_path)
        ensure(v.get('accepted')=='2' and v.get('rejected')==str(count),v)
        return {'real_shape_mutations_rejected':count,'real_and_explicit_null_accepted':2}
    test('strict Ribbon snapshots use the actual serialized schema, not older defaults',snapshot_shapes)

    def read_only_combo():
        xml = base / 'combo-readback.xml'
        xml.write_text(
            '<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Group">'
            '<comboBox id="empty" editable="false"><item id="e" label="E"/></comboBox>'
            '<comboBox id="chosen" editable="false" selectedId="c"><item id="c" label="Choice"/></comboBox>'
            '<comboBox id="typed" editable="true" text="Free"><item id="t" label="T"/></comboBox>'
            '</group></tab></tabs></ribbon></customUI>', encoding='utf-8')
        capture = invoke('snapshot-capture', good, xml)
        snapshot = json.loads(bytes.fromhex(capture['snapshot']).decode('utf-8'))
        rows = snapshot['controls']
        for name, expected in [('empty', (False, None, '')), ('chosen', (False, 0, 'Choice')),
                               ('typed', (True, None, 'Free'))]:
            actual = rows[name]
            ensure((actual['editable'], actual['selected_index'], actual['text']) == expected, name)
        # The genuine snapshot has three valid controls. Change this one field on a separate wire row.
        valid = json.dumps(snapshot, ensure_ascii=True, separators=(',', ':'))
        rows['empty']['text'] = 'unlisted'
        invalid = json.dumps(snapshot, ensure_ascii=True, separators=(',', ':'))
        row_file = base / 'combo-readback.tsv'
        row_file.write_text('-\t' + valid + '\nread-only combo text\t' + invalid + '\n', encoding='ascii')
        counters = invoke('snapshot-shapes', fixtures['snapshot-readback'], row_file)
        ensure(counters.get('accepted') == '1' and counters.get('rejected') == '1', counters)
        return {'valid_snapshots': 1, 'invalid_snapshots': 1}

    test('read-only ComboBox rejects nonempty text without a selection', read_only_combo)
    for name in ('layout','ribbon','theme'):
        def current(name=name,static=False):
            v=invoke(name+'-current',*(() if static else (good,)),app=base/'static'/exe if static else None)
            ensure(v[name+'_status']=='0', v);return v
        test('current '+name+' through dynamic loader',current)
        test('current '+name+' through direct imports',lambda current=current:current(static=True))
    for flavor in ('wrong-stamp','missing-marker','missing-required'):
        def incompatible_direct(flavor=flavor):
            application=fixtures[flavor].parent/exe;hardlink_or_copy(base/'static'/exe,application)
            env=dict(os.environ);env.pop('LD_PRELOAD',None);env['LD_LIBRARY_PATH']=str(application.parent)
            out,rc=run([application,'static'],cwd=application.parent,env=env,ok=False,timeout=20)
            ensure(rc!=0 and 'abi_ok=1' not in out,(flavor,rc,out))
            if flavor=='wrong-stamp':
                ensure('SDK contract mismatch' in out and 'expected' in out and 'actual' in out,(rc,out))
            return {'nonzero_exit':rc,'detail':out[-550:]}
        test('direct OS import refuses '+flavor+' before main',incompatible_direct)
    test('lazy absent unit load + nil destructor',lambda: idle_test())
    failure('lazy ABI access while not installed', 'first',code=2,terms=[libname],cwd=cdir)
    failure('working directory not implicit and no PATH/current-dir fallback','load','',code=2,terms=[libname],cwd=cdir)
    failure('empty and relative PATH elements do not enable CWD','load','',code=2,terms=[libname],paths=['','.'],cwd=cdir)
    success('explicit Unicode path overrides env / PATH / exe directory',good,envlib=broken,paths=[pathgood.parent],cwd=cdir,app=base/'portable'/exe,expect=good)
    success('env overrides PATH and portable', '',envlib=good,paths=[pathgood.parent],app=base/'portable'/exe,expect=good)
    success('missing explicit path falls back to env',absent,envlib=good,paths=[pathgood.parent],expect=good)
    success('missing explicit and env fall back to PATH',absent,envlib=absent,paths=[pathgood.parent],app=base/'portable'/exe,expect=pathgood)
    success('portable application dir without PATH', '',cwd=cdir,app=base/'portable'/exe,expect=portable)
    failure('existing explicit bad export cannot mix with good fallback','load',broken,envlib=good,paths=[pathgood.parent],code=127,terms=[str(broken), 'rune_'])
    failure('existing bad env cannot fall through to good PATH','load','',envlib=broken,paths=[pathgood.parent],code=127,terms=[str(broken), 'rune_'])
    failure('absent native transitive dependency is reported, not mixed','load',missingdep,envlib=good,code=126,terms=[str(missingdep)])
    if not w:
        def link_up():
            p=base/'link-up'; app=p/'app'; bindir=p/'release'/'bin'; real=p/'release'/'lib'/libname
            app.mkdir(parents=True,exist_ok=True); bindir.mkdir(parents=True,exist_ok=True)
            hardlink_or_copy(args.lib,real)
            link=app/'bin'
            if not link.is_symlink(): link.symlink_to('../release/bin',target_is_directory=True)
            spelled=link/'..'/'lib'/libname
            ensure(os.path.samefile(spelled,real) and not (app/'lib'/libname).exists(),'POSIX path semantics fixture invalid')
            v=invoke('load',spelled,envlib=None)
            ensure(v.get('code')=='0' and v.get('abi_ok')=='1' and os.path.samefile(v['loaded'],real),v)
            return v
        test('symlink component before dotdot follows filesystem resolution',link_up)
    if not w:
        def replaced_loaded_path():
            # A normal deployment may atomically rename a new DLL/SO over
            # its old name. Only private byte-identical copies are involved.
            folder=base/'atomic-replacement'
            folder.mkdir()
            original=folder/libname
            replacement=folder/('next-'+libname)
            shutil.copyfile(args.lib,original)
            shutil.copyfile(args.lib,replacement)
            ensure(not original.samefile(replacement),'replacement requires a new inode')
            v=invoke('replace',original,replacement)
            ensure(v.get('initial')=='0' and v.get('try')=='0' and
                   v.get('errorcode')=='183' and 'cannot replace' in v.get('error','') and
                   eqpath(v.get('loaded',''),original) and v.get('abi_ok')=='1',v)
            return v
        test('atomic replacement at the loaded path does not report a reload',replaced_loaded_path)
    if not w: failure('a real client linked to the official bridge is not itself a bridge', 'load',adapter,envlib=good,code=127,terms=[str(adapter),'rune_'])
    if w:
        def extpath(long):
            candidate=good
            if long:
                candidate=base/'very-long'/('segment_'*12)/('segment_'*12)/('segment_'*12)/libname
                hardlink_or_copy(args.lib,Path(chr(92)*2+'?'+chr(92)+str(candidate)))
                ensure(len(str(candidate))>300, 'long path fixture too short')
            extended=chr(92)*2+'?'+chr(92)+str(candidate)
            v=invoke('load',extended)
            ensure(v.get('code')=='0' and v.get('abi_ok')=='1' and os.path.samefile(v['loaded'] if v['loaded'].startswith(chr(92)*2+'?') else chr(92)*2+'?'+chr(92)+v['loaded'],extended),v)
            return v
        test('extended absolute local drive path', lambda:extpath(False))
        test('extended absolute local drive path exceeding MAX_PATH', lambda:extpath(True))
        def forbidden():
            ns=chr(92)*2+'?'+chr(92)+'GLOBALROOT'+chr(92)+'RuneQaNoSuchDevice'
            v=invoke('try',ns)
            ensure(v.get('try')=='0' and v.get('errorcode')=='2' and v.get('loaded')=='',v)
            ensure('not an absolute' in v['error'].lower() or 'unsupported' in v['error'].lower(),v)
            return v
        test('arbitrary device namespace is not treated as normal absolute path',forbidden)
    if w:
        failure('x86 fixture rejected by real x64 host', 'load',wrong,envlib=good,code=193,terms=[str(wrong)])
        def bad_image_no_dialog():
            # This does NOT inherit the runner's suppression as a false positive:
            # the fixture clears its own process mode and exercises two caller modes.
            sys.path.insert(0,str(here.parent))
            from windows_loader_dialog import quiet_child
            bad=base/'fixtures'/'invalid-test-library.dll'
            bad.write_bytes(b'non-PE fixture')
            observations=[]
            for mode in (0,0x8000):
                report=base/'fixtures'/f'error-mode-{mode}.txt'
                witness=quiet_child(base/'plain'/exe,['error-mode',bad,good,report,mode],base/'fixtures')
                lines=report.read_text(encoding='utf-8-sig').splitlines()
                expected=[f'before={mode},0','try_error=193',f'after_try={mode},0',
                          'throw_error=193',f'after_throw={mode},0',f'after_good={mode},0',
                          f'after_host={mode},0','PASS']
                ensure(lines==expected,lines)
                observations.append(dict(witness,mode=mode,trace=lines))
            return observations
        test('malformed PE returns status 193 without modal; caller error modes preserved',bad_image_no_dialog)
    def tryerr():
        v=invoke('try',broken,envlib=good)
        ensure(v.get('try')=='0' and v.get('errorcode')=='127' and 'class' not in v and v['loaded']=='' and str(broken).casefold() in v['error'].casefold(),v); return v
    test('nonthrowing diagnostic API has missing-export detail',tryerr)
    def retry():
        v=invoke('retry',last_export,good,envlib=good)
        fail(v,127,[str(last_export),'rune_bridge_control_get_v1'])
        if w: ensure(v.get('retained')=='0',v)
        ensure(v.get('retrycode')=='0' and eqpath(v.get('retry_path',''),good) and v.get('abi_ok')=='1',v); return v
    test('failed table is rolled back; same process can load valid path',retry)
    def rc(A,B):
        out=[]
        for i in range(5):
            v=invoke('mix',A,B)
            picked=v['loaded']; ensure(eqpath(picked,A) or eqpath(picked,B),v)
            for k in range(16):
                status,kind,detail=v['thread'+str(k)].split(':',2); p=A if k%2==0 else B
                if eqpath(picked,p): ensure(status=='0' and kind=='',v)
                else: ensure(status=='183' and kind=='EBridgeLoadError' and detail!='',v)
            ensure(v.get('abi_ok')=='1',v)
            out.append(dict(selected=picked,successes=sum(v['thread'+str(k)].startswith('0:') for k in range(16))))
        return out
    def lazy_race():
        v=invoke('mix','@AUTO',good,envlib=good); ensure(eqpath(v['loaded'],good) and v.get('abi_ok')=='1',v)
        ensure(all(v.get('thread'+str(i),'')=='0::' for i in range(16)),v); return {'successes':16, 'selected':v['loaded']}
    test('barrier: eight implicit ABI calls and eight explicit initializations',lazy_race)
    test('16 same-path first loads x5 + real ABI',lambda:rc(good,good))
    if w:
        alias = pathgood.with_name(pathgood.name.upper())
        if alias.exists() and os.path.samefile(alias,pathgood):
            test('Windows same file with case-only variation is idempotent',lambda:rc(pathgood,alias))
        else:
            # Case-sensitive directory: the alternative is another physical file.
            if not alias.exists(): shutil.copyfile(pathgood,alias)
            ensure(not os.path.samefile(pathgood,alias),'case-sensitive NTFS fixture invalid')
            def case_sensitive():
                v=invoke('mix',pathgood,alias)
                winner=Path(v['loaded'])
                for i in range(16):
                    asked=pathgood if i%2==0 else alias
                    code,cls,details=v['thread'+str(i)].split(':',2)
                    if os.path.samefile(asked,winner): ensure(code=='0' and cls=='',v)
                    else: ensure(code=='183' and cls=='EBridgeLoadError',v)
                return dict(physical=2,winner=str(winner))
            test('Windows case-sensitive files remain distinct',case_sensitive)
    test('16 conflicting first loads x5, one retained ABI',lambda:rc(good,pathgood))
    def st():
        v=invoke('static',app=base/'static'/exe); ensure(v.get('abi_ok')=='1',v); return v
    test('current static executable loads paired library and edits tree',st)
def idle_test():
    v=invoke('idle',cwd=cdir);ensure(v.get('idle')=='1' and v.get('loaded')=='',v);return v
def execute():
    global exe
    try:
        prepare()
        exe=build()
        suite()
    except Exception as error:
        rows.append(dict(name='prepare/build both compilers',status='FAIL',error=str(error),traceback=traceback.format_exc(limit=3)))
    finally:
        build_info['source_inputs_after']=source_input_hashes()
        build_info['inputs_stable']=build_info.get('source_inputs_before')==build_info['source_inputs_after']
        if not build_info['inputs_stable']:
            rows.append(dict(name='stable Pascal source during run',status='FAIL',error='Source changed or setup failed before fingerprinting'))
        build_info.update(tests=rows,test_count=len(rows),passed=sum(r['status']=='PASS' for r in rows))
        (report_dir/'results.json').write_text(json.dumps(build_info,ensure_ascii=False,indent=2),encoding='utf8')
        print(str(report_dir/'results.json'), build_info['passed'], '/', len(rows), flush=True)
    return 0 if rows and all(t['status']=='PASS' for t in rows) else 1

if __name__=='__main__':
    logfile.write_text('',encoding='utf8')
    with tempfile.TemporaryDirectory(prefix='run-', dir=report_dir) as temporary:
        base=Path(temporary).resolve()
        if base.parent != report_dir or not base.name.startswith('run-'):
            raise RuntimeError('Unexpected scratch directory: '+str(base))
        configure_paths()
        rc=execute()
    sys.exit(rc)
