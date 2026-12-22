"""Exercise the shipped uninstrumented FMX binary and its sibling assets.
No Delphi or Python modules beyond stdlib are needed. Never modifies the bundle.
"""
from pathlib import Path
import argparse, csv, hashlib, json, os, shutil, subprocess, tempfile

def require(condition,detail):
    if not condition: raise AssertionError(detail)

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--exe',type=Path,required=True)
    ap.add_argument('--out',type=Path,required=True)
    ap.add_argument('--expect-color-count',type=int,metavar='N',
                    help='Require this many colour renderings in each backend (255 on the certified Windows workstation).')
    opt=ap.parse_args(); exe=opt.exe.resolve(); out=opt.out.resolve();out.mkdir(parents=True,exist_ok=True)
    assets=exe.parent/'ru-signs-font'; catalog=assets/'signs-catalog.json'; ttf=assets/'RuSignsFont-Regular.ttf'
    other=Path(os.environ['SystemRoot'])/'System32'
    def run(args):return subprocess.run([str(exe),*map(str,args)],cwd=other,timeout=240,check=False).returncode
    result=[]
    report=out/'fmx-all.csv'
    if report.exists(): raise FileExistsError(report)
    with tempfile.TemporaryDirectory(dir=out) as td:
        tmp=Path(td)
        require(not (tmp/'unused.ttf').exists(),'invalid missing-file fixture')
        rc=run(['--verify-render',report,'--error-log',tmp/'error.txt'])
        require(rc==0,(rc, (tmp/'error.txt').read_text('utf-8-sig') if (tmp/'error.txt').is_file() else 'inspect '+str(report)))
        rows=list(csv.DictReader(report.read_text('utf-8-sig').splitlines()))
        expected=json.loads(catalog.read_text('utf-8-sig'))['signs']
        require([x['code'] for x in rows]==[x['code'] for x in expected],'Code/order differs from reference manifest')
        require(len(rows)==len(set(x['pua'] for x in rows))==332,'Unexpected number of distinct signs')
        require(all(int(x['liga_on_clusters'])==1 and int(x['liga_off_clusters'])==len(x['code']) and
                   int(x['different_pixels'])==0 and int(x['ink_pixels'])>30 and x['pass'].lower()=='true' for x in rows),'Native raster or negative ligature control failed')
        result+=['332 numerically sorted nonblank FMX images match direct PUA, exact pixels',
                 '332 DirectWrite negative controls switch from 1 cluster to source-character count',
                 'Default assets resolved from EXE directory with unrelated CWD']
        collision=out/'fmx-explicit-private.csv'
        if collision.exists(): raise FileExistsError(collision)
        rc=run(['--explicit-private','--verify-render',collision,'--error-log',tmp/'private-error.txt'])
        require(rc==0,(rc, (tmp/'private-error.txt').read_text('utf-8-sig') if (tmp/'private-error.txt').is_file() else 'inspect '+str(collision)))
        forced=list(csv.DictReader(collision.read_text('utf-8-sig').splitlines()))
        require([x['code'] for x in forced]==[x['code'] for x in rows],'Explicit private run did not cover identical codes')
        require(all(int(x['different_pixels'])==0 and int(x['ink_pixels'])>30 and x['pass'].lower()=='true' for x in forced),'Explicit private raster differs from native PUA')
        result.append('332/332 raster matches with explicit private-only collection (same-name collision route; no system font installed)')
        # Clone just the executable to a disposable directory. A missing/modified UI
        # font must not silently resolve to a system installation or the test CWD.
        clone=tmp/'standalone';clone.mkdir();fixture=clone/exe.name;shutil.copyfile(exe,fixture)
        def rejects_ui(label,reason):
            diag=tmp/(label+'.txt'); falseout=tmp/(label+'.csv')
            rc=subprocess.run([str(fixture),'--assets',str(assets),'--verify-render',str(falseout),'--error-log',str(diag)],cwd=other,timeout=60,check=False).returncode
            require(rc!=0 and diag.exists() and reason in diag.read_text('utf-8-sig') and not falseout.exists(), (label,rc))
            result.append(label+': '+reason)
        rejects_ui('missing-ui-font','Missing UI font')
        ib=bytearray((exe.parent/'Inter-Regular.ttf').read_bytes());ib[-1]^=1
        (clone/'Inter-Regular.ttf').write_bytes(ib)
        rejects_ui('modified-ui-font','Unexpected SHA-256 for private Inter')

        def rejects(label,args,why):
            diagnostic=tmp/(label+'.txt'); falseout=tmp/(label+'.csv')
            rc=run([*args,'--verify-render',falseout,'--error-log',diagnostic])
            require(rc!=0 and diagnostic.is_file() and why in diagnostic.read_text('utf-8-sig') and not falseout.exists(), (label,rc))
            result.append(label+': '+why)
        rejects('missing-font',['--font',tmp/'unused.ttf'],'Missing font')
        rejects('missing-catalog',['--catalog',tmp/'unused.json'],'Missing catalog')
        f=tmp/'invalid.ttf';f.write_bytes(b'bad')
        rejects('wrong-size',['--font',f],'Unexpected TTF size')
        data=bytearray(ttf.read_bytes());data[-1]^=1;f.write_bytes(data)
        rejects('wrong-digest',['--font',f],'verified specimen snapshot')
        wrong=tmp/'swapped.json';j=json.loads(catalog.read_text('utf-8-sig'))
        a,b=j['signs'][:2];a['pua'],b['pua']=b['pua'],a['pua']
        wrong.write_text(json.dumps(j),'utf-8')
        rejects('wrong-catalog-binding',['--catalog',wrong],'Catalog bindings do not match')
    summary={'exe':exe.name,'exe_sha256':hashlib.sha256(exe.read_bytes()).hexdigest(),'font_sha256':hashlib.sha256(ttf.read_bytes()).hexdigest(),
             'signs':len(rows),'positive_color_probes':sum(int(x['color_pixels'])>18 for x in rows),
             'positive_color_explicit_collection':sum(int(x['color_pixels'])>18 for x in forced),
             'checks':result}
    if opt.expect_color_count is not None:
        counts=(summary['positive_color_probes'],summary['positive_color_explicit_collection'])
        require(counts==(opt.expect_color_count,opt.expect_color_count),('Colour-regression sentinel',counts,opt.expect_color_count))
        result.append(f'Certified colour count: {opt.expect_color_count} in each render path')
    (out/'fmx-release.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2),'utf-8')
    print(json.dumps(summary,ensure_ascii=True))
if __name__=='__main__':main()

