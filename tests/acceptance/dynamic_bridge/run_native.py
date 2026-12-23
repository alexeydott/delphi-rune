"""Independent dynamic/static loader acceptance. Run with --help; see the adjacent README.md."""
import argparse, os, sys, json, shutil, subprocess, hashlib, traceback, tempfile
from datetime import datetime, timezone
from pathlib import Path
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

if w: RAD,MSVC=windows_tools()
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
    return {f:digest(args.core/f) for f in ('RuneBridge.pas','RuneErrors.pas','RuneTheme.pas','RuneBridge.Imports.inc','RuneBridge.Loader.inc','RuneBridge.Forwards.inc')}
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
    # Use an independently readable export manifest and omit the final entry in
    # RuneBridge.Imports.inc (set_enabled), not the first. All aliases are inert:
    # these declarations only exercise loader enumeration, never called as ABI functions.
    exported = ('rune_host_create rune_bridge_set_overlay_open rune_host_destroy rune_bridge_load_tree '
                'rune_bridge_patch_visibility rune_bridge_push_text rune_bridge_patch_list_items rune_bridge_patch_edit '
                'rune_bridge_patch_input rune_bridge_data_nav rune_bridge_render_headless_png rune_bridge_emit_test_event '
                'rune_bridge_edit_input rune_bridge_get_edit rune_bridge_press rune_bridge_select_item rune_bridge_set_image_png '
                'rune_bridge_validate_png rune_bridge_patch_canvas rune_bridge_set_value rune_bridge_run_window_checked rune_bridge_run_window').split()
    last_export.parent.mkdir(exist_ok=True)
    spec=fx/'late_export.c'
    decl='__declspec(dllexport)' if w else '__attribute__((visibility("default")))'
    spec.write_text('/* Symbol-only negative test. Never call these stubs. */\n'+'\n'.join(f'{decl} int {name}(void) {{return 0;}}' for name in exported),encoding='ascii')
    if w:
        obj=fx/'late.obj'
        run([bindir/'x64'/'cl.exe','/nologo','/c','/GS-','/O1','/Fo'+str(obj),spec])
        run([bindir/'x64'/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:x64','/out:'+str(last_export),'/implib:'+str(fx/'late.lib'),obj])
        names,_=run([bindir/'x64'/'dumpbin.exe','/nologo','/exports',last_export])
    else:
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-o',last_export,spec])
        names,_=run(['nm','-D','--defined-only',last_export])
        # Ordinary client DSO linked to the genuine official Rune library. It is not
        # itself a Rune bridge: missing own exports must not be inherited transitively.
        adapter.parent.mkdir(exist_ok=True)
        client=fx/'normal_adapter.c'
        client.write_text('extern void rune_host_destroy(void*); void qa_adapter_noop(void){rune_host_destroy((void*)0);}',encoding='ascii')
        run(['gcc','-fPIC','-shared','-o',adapter,client,'-L'+str(pathgood.parent),'-Wl,-rpath,$ORIGIN/../path-good','-l:'+libname])
        own,_=run(['nm','-D','--defined-only',adapter]); needed,_=run(['readelf','-d',adapter])
        ensure('qa_adapter_noop' in own and 'rune_host_create' not in own and libname in needed,'client adapter fixture malformed')
    ensure(all(n in names for n in exported) and 'rune_bridge_set_enabled' not in names, 'late-export fixture manifest mismatch')
    # A complete *baseline* library still loads without layout v1. Its inert stubs
    # are used for symbol enumeration only; the probe calls no baseline export.
    legacy = base/'baseline-only'/libname
    legacy.parent.mkdir(exist_ok=True)
    spec=fx/'baseline_only.c'
    required=exported+['rune_bridge_set_enabled']
    spec.write_text('/* Symbol-only legacy ABI; do not call. */\n'+'\n'.join(
        f'{decl} int {name}(void) {{return 0;}}' for name in required),encoding='ascii')
    if w:
        obj=fx/'baseline.obj'
        run([bindir/'x64'/'cl.exe','/nologo','/c','/GS-','/O1','/Fo'+str(obj),spec])
        run([bindir/'x64'/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:x64',
             '/out:'+str(legacy),'/implib:'+str(fx/'baseline.lib'),obj])
    else:
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-o',legacy,spec])
    # Neither a standalone Ribbon load nor a theme setter constitutes a complete optional group.
    # None of their symbol-only stubs may be reached through any wrapper.
    partial=base/'ribbon-partial'/libname
    partial.parent.mkdir(exist_ok=True)
    spec=fx/'ribbon_partial.c'
    spec.write_text('\n'.join(f'{decl} int {name}(void) {{return 0;}}' for name in
                              required+['rune_bridge_ribbon_load_v1','rune_bridge_set_theme_v1','rune_bridge_control_patch_v1']),encoding='ascii')
    if w:
        obj=fx/'ribbon_partial.obj'
        run([bindir/'x64'/'cl.exe','/nologo','/c','/GS-','/O1','/Fo'+str(obj),spec])
        run([bindir/'x64'/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:x64',
             '/out:'+str(partial),'/implib:'+str(fx/'ribbon_partial.lib'),obj])
    else:
        run(['gcc','-fPIC','-shared','-fvisibility=hidden','-o',partial,spec])
    # Complement the setter-only fixture with a getter-only library and a callable
    # pair that reports internally contradictory metadata. Only these explicitly
    # typed ABI functions are invoked; the other required names remain inert.
    for flavor in ('getter-only','bad-theme'):
        folder=base/flavor; folder.mkdir(exist_ok=True)
        dst=folder/libname; c=fx/(flavor+'.c')
        rest=[n for n in required if n not in ('rune_host_create','rune_host_destroy')]
        body=[f'{decl} int {n}(void) {{return 0;}}' for n in rest]
        body+=['static unsigned token;',
               f'{decl} void *rune_host_create(void *cb, void *owner) {{return &token;}}',
               f'{decl} void rune_host_destroy(void *host) {{}}',
               f'{decl} int rune_bridge_get_theme_v1(void *host,unsigned *r,unsigned *e,unsigned *s) '
               '{if (!host || !r || !e || !s) return -1; *r=1; *e=2; *s=0; return 0;}']
        if flavor=='getter-only':
            body+=[f'{decl} int rune_bridge_control_get_v1(void) {{return 0;}}']
        if flavor=='bad-theme':
            body+=[f'{decl} int rune_bridge_set_theme_v1(void *host,unsigned request) {{return 0;}}']
        c.write_text(chr(10).join(body),encoding='ascii')
        if w:
            obj=fx/(flavor+'.obj')
            run([bindir/'x64'/'cl.exe','/nologo','/c','/GS-','/O1','/Fo'+str(obj),c])
            run([bindir/'x64'/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:x64',
                 '/out:'+str(dst),'/implib:'+str(fx/(flavor+'.lib')),obj])
        else:
            run(['gcc','-fPIC','-shared','-fvisibility=hidden','-o',dst,c])
    build_info['source_inputs_before']=source_input_hashes()
    build_info['library']=str(args.lib); build_info['source_sha256']=digest(args.lib)
    build_info['utc']=datetime.now(timezone.utc).isoformat(); build_info['core']=str(args.core)
def build():
    if w: exe='LoaderProbe.exe'
    else: exe='LoaderProbe'
    src=here/'LoaderProbe.dpr'
    for mode in ('plain','static'):
        out=base/mode; units=out/'units'; units.mkdir(exist_ok=True)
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
def suite():
    absent=base/'absent'/libname
    def layout(mode, application=None):
        p=base/'baseline-only'/libname if mode=='layout-legacy' else good
        v=invoke(mode,*([p] if application is None else []),app=application)
        legacy=(mode=='layout-legacy')
        ensure(v.get('layout_supported')==('0' if legacy else '1') and
               v.get('layout_status')==('-11' if legacy else '0'),v)
        return v
    def ribbon(library, legacy, application=None):
        v=invoke('ribbon-legacy' if legacy else 'ribbon-current',
                 *([library] if application is None else []),app=application)
        ensure(v.get('ribbon_supported')==('0' if legacy else '1') and
               v.get('ribbon_status')==('-12' if legacy else '0'),v)
    def theme(library, legacy, application=None):
        v=invoke('theme-legacy' if legacy else 'theme-current',
                 *([library] if application is None else []),app=application)
        ensure(v.get('theme_supported')==('0' if legacy else '1') and
               v.get('theme_status')==('-13' if legacy else '0'),v)
        return v
    test('missing theme pair reports typed unavailability',lambda:theme(base/'baseline-only'/libname,True))
    test('partial theme pair does not dispatch its setter',lambda:theme(base/'ribbon-partial'/libname,True))
    test('partial theme pair does not dispatch its getter',lambda:theme(base/'getter-only'/libname,True))
    def bad_theme():
        v=invoke('theme-malformed',base/'bad-theme'/libname); ensure(v.get('protocol_error')=='1',v); return v
    test('typed theme client rejects a contradictory native snapshot',bad_theme)
    test('current theme snapshot and explicit policy: dynamic',lambda:theme(good,False))
    test('current theme snapshot and explicit policy: static',lambda:theme(good,False,base/'static'/exe))
    test('missing Ribbon group reports typed unavailability',lambda:ribbon(base/'baseline-only'/libname,True))
    test('partial Ribbon group cannot dispatch a write',lambda:ribbon(base/'ribbon-partial'/libname,True))
    test('current Ribbon load/patch/get: dynamic',lambda:ribbon(good,False))
    test('current Ribbon load/patch/get: static',lambda:ribbon(good,False,base/'static'/exe))
    test('old 23-export baseline loads: layout v1 reports typed unavailability',lambda:layout('layout-legacy'))
    test('retained layout v1: optional dynamic dispatch preserves edit state',lambda:layout('layout-current'))
    test('retained layout v1: static import preserves edit state',lambda:layout('layout-current',base/'static'/exe))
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
    if w: failure('x86 fixture rejected by real x64 host', 'load',wrong,envlib=good,code=193,terms=[str(wrong)])
    def tryerr():
        v=invoke('try',broken,envlib=good)
        ensure(v.get('try')=='0' and v.get('errorcode')=='127' and 'class' not in v and v['loaded']=='' and str(broken).casefold() in v['error'].casefold(),v); return v
    test('nonthrowing diagnostic API has missing-export detail',tryerr)
    def retry():
        v=invoke('retry',last_export,good,envlib=good)
        fail(v,127,[str(last_export),'rune_bridge_set_enabled'])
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
    test('legacy static executable loads portable DLL and edits tree',st)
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
