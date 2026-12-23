"""Check native attach failure cleanup on RAD 23's default Direct2D canvas in its own private process."""
from pathlib import Path
import json, os, sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from binding_probe_support import Windows,TestDesktop,await_observed,artifact,GuiThreadInfo,parse_args

def run(args):
    exe,dll = args.exe, args.lib
    os.environ['RUNE_BRIDGE_LIB_PATH']=str(dll)
    target=args.out/'canvas-rejection-result.txt'
    if target.exists():target.unlink()
    with TestDesktop() as desk:
        p=desk.spawn(exe,['--probe-rejected-canvas',str(target)],exe.parent)
        try: status=p.wait(18)
        finally:
            if p.poll() is None:p.kill()
            p.close()
    result=dict(row.split('=',1) for row in target.read_text(encoding='utf-8-sig').splitlines())
    assert status==0 and result.get('pass')=='True',(status,result)
    proof={'dll':artifact(dll),'exe':artifact(exe),'private_desktop':True,**result}
    (args.out/'rollback.json').write_text(json.dumps(proof,indent=2),encoding='utf8')
    target.unlink();print(proof)
if __name__=='__main__':run(parse_args(__doc__,autopilot=False))
