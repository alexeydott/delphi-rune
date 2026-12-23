"""Local non-GUI ABI fixture: test checked-close veto/exception/allow order; never package this library."""
import json, os, re, subprocess
from pathlib import Path

def build(repo, out):
    win=os.name=='nt'; out.mkdir(parents=True,exist_ok=True)
    manifest=json.loads((repo/'sdk/rune_bridge_contract.json').read_text())
    symbols={e['name']:e['result'] for e in manifest['exports']}
    assert symbols.get('rune_host_destroy')=='code', 'Current alpha SDK requires checked destruction'
    stamp=bytes.fromhex(re.search(r"RUNE_SDK_CONTRACT_HEX[^=]*=\s*'([0-9a-f]{64})'",(repo/'delphi/RuneSdkContract.inc').read_text()).group(1))
    code=['#ifdef _WIN32\n#define FN __declspec(dllexport)\n#else\n#define FN __attribute__((visibility("default")))\n#endif',
          'typedef void (*event_cb)(void *, const char *, const char *, const char *);',
          'typedef int (*close_cb)(void *); static unsigned stable;',
          'static const unsigned char stamp[32]={'+','.join(map(str,stamp))+'};']
    live={
      'rune_host_create':'FN void *rune_host_create(event_cb cb,void *ctx){ (void)cb;(void)ctx;return &stable;}',
      'rune_host_destroy':'FN int rune_host_destroy(void *h){(void)h;return 0;}',
      'rune_bridge_sdk_contract_v1':'FN int rune_bridge_sdk_contract_v1(unsigned char*p,unsigned n){unsigned i;if(!p||n<32)return -8;for(i=0;i<32;++i)p[i]=stamp[i];return 0;}',
      'rune_bridge_load_tree':'FN int rune_bridge_load_tree(void*h,const char*tree){return h&&tree&&*tree?0:-1;}',
      'rune_bridge_run_window_checked':'''FN int rune_bridge_run_window_checked(void*h,const char*t,unsigned w,unsigned d,close_cb query,void*ctx){
        if(!h||!t||!w||!d||!query) return -1;
        /* @ followed by expected votes drives the installed Pascal callback. Unlike an OS loop,
           the synthetic driver can return after a permanently vetoed script. */
        if(*t=='@'){
          if(!*++t) return -8;
          for(;*t;++t) if((*t!='0'&&*t!='1') || query(ctx)!=*t-'0') return -3;
          return 0;
        }
        if(query(ctx)!=0 || query(ctx)!=0) return -3;
        return query(ctx)==1?0:-3;
      }'''
    }
    for s in sorted(symbols): code.append(live[s] if s in live else 'FN void '+s+'(void){}') # uninvoked manifest names for binding only
    src=out/'loop.c'; src.write_text('\n'.join(code)+'\n',encoding='ascii')
    lib=out/('rune_bridge.dll' if win else 'librune_bridge.so')
    if win:
        vf=os.environ.get('VCToolsInstallDir')
        if vf: tools=Path(vf)/'bin/Hostx64/x64'
        else:
            pf=os.environ.get('ProgramFiles(x86)') or os.environ['ProgramFiles']
            finder=Path(pf)/'Microsoft Visual Studio/Installer/vswhere.exe'
            vs=Path(subprocess.check_output([finder,'-latest','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath','-utf8'],encoding='utf8').strip())
            candidates=[p for p in (vs/'VC/Tools/MSVC').iterdir() if (p/'bin/Hostx64/x64/cl.exe').is_file()]
            tools=max(candidates,key=lambda p:tuple(int(x) for x in p.name.split('.')))/'bin/Hostx64/x64'
        subprocess.run([tools/'cl.exe','/nologo','/c','/GS-','/Od','/Foloop.obj',str(src)],cwd=out,check=True,stdout=subprocess.PIPE)
        subprocess.run([tools/'link.exe','/nologo','/dll','/noentry','/nodefaultlib','/machine:x64','/out:'+str(lib),'loop.obj'],cwd=out,check=True,stdout=subprocess.PIPE)
    else: subprocess.run(['cc','-std=c99','-Wall','-Werror','-shared','-fPIC','-fvisibility=hidden','-o',lib,src],cwd=out,check=True)
    return lib
