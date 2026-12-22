"""Stage a disposable instrumented test target; production sources/binaries remain untouched."""
import argparse, json, re, shutil
from pathlib import Path
here=Path(__file__).resolve().parent
import sys
sys.path.insert(0,str(here.parents[1]))
from feature_test_paths import PROJECT as root, WORK as qa
def only_replace(path, old, new):
    raw=path.read_bytes()
    text=raw.decode("utf-8-sig").replace("\r\n","\n")
    if text.count(old)!=1:
        raise RuntimeError(f"Expected exactly one validated test instrumentation point in {path.name}: {old[:90]}")
    path.write_bytes((b"\xef\xbb\xbf" if raw.startswith(b"\xef\xbb\xbf") else b"")+text.replace(old,new).encode("utf-8"))
def stage(source,label,mapping):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,47}",label): raise ValueError("Invalid run label")
    if source!=root and root not in source.parents: raise ValueError("Only a local Rune FMX source tree")
    dest=qa/"stages"/label
    if dest.exists(): raise ValueError(f"{dest} already exists; choose a fresh label")
    dest.mkdir(parents=True)
    shutil.copytree(source/"delphi",dest/"delphi",ignore=shutil.ignore_patterns("*.dcu","*.exe","*.rsm","__pycache__"))
    tests=dest/"tests/acceptance"; tests.mkdir(parents=True)
    src_tests=source/"tests/acceptance"
    for src in src_tests.glob("*.py"): shutil.copyfile(src,tests/src.name)
    ap=tests/"autopilot"
    shutil.copytree(src_tests/"autopilot",ap,ignore=shutil.ignore_patterns("*.dcu","*.exe","*.rsm","__pycache__"))
    for name in ("RuneQATrace.pas","RuneQAWinInput.pas","RuneQAShellDrop.pas"):
        shutil.copyfile(here/name,ap/name)
    sites=json.loads(mapping.read_text(encoding="utf-8-sig"))
    assert isinstance(sites,dict) and 1<=len(sites)<=180
    lines=[]
    for name,pos in sites.items():
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_.-]{0,63}",name): raise ValueError(name)
        if not isinstance(pos,list) or len(pos)!=2 or not all(type(v) is int and -1600<=v<=1600 for v in pos): raise ValueError(pos)
        x=str(pos[0]) if pos[0]>=0 else f"W{pos[0]}"; y=str(pos[1]) if pos[1]>=0 else f"Ht{pos[1]}"
        lines.append(("if " if not lines else "else if ")+f"Name='{name}' then P:=Point({x},{y})")
    (ap/"RuneQASites.inc").write_text("\n".join(lines)+"\n",encoding="ascii")
    dispatch=dest/"delphi/RuneEventDispatch.pas"
    only_replace(dispatch,"FmxToRuneJson, RuneIdentity;","FmxToRuneJson, RuneIdentity, RuneQATrace;")
    old="""    if FHandlers.TryGetValue(MakeKey(AControlName, AEventKind), Handler) then
      Handler(APayload)
    else if not TryInvokeRtti(AControlName, AEventKind, APayload) then
      TryInvokeControlOnClick(AControlName, AEventKind);"""
    new="""    if FHandlers.TryGetValue(MakeKey(AControlName, AEventKind), Handler) then
    begin Handler(APayload); QAObserved(AControlName,AEventKind,APayload,'registered') end
    else if TryInvokeRtti(AControlName,AEventKind,APayload) then
      QAObserved(AControlName,AEventKind,APayload,'rtti')
    else if TryInvokeControlOnClick(AControlName,AEventKind) then
      QAObserved(AControlName,AEventKind,APayload,'onclick')
    else QAObserved(AControlName,AEventKind,APayload,'unhandled');"""
    only_replace(dispatch,old,new)
    host=ap/"RuneAutopilotHost.pas"
    only_replace(host,"Winapi.Messages, Autopilot.Bridge.Commands;","Winapi.Messages, Autopilot.Bridge.Commands, RuneQAWinInput;")
    only_replace(host,"  Dpi := GetDpiForWindow(H);\n  if Dpi <= 0","  if Copy(Op,1,3)='qa_' then Exit(QAWinInput(H,Args));\n  Dpi := GetDpiForWindow(H);\n  if Dpi <= 0")
    only_replace(host,"  if FTimer <> 0 then KillTimer(0, FTimer);","  QAReleaseResources;\n  if FTimer <> 0 then KillTimer(0, FTimer);")
    from stamp_stages import code_stamp
    (dest/"qa-source-manifest.json").write_text(json.dumps(code_stamp(source),indent=2),encoding="utf-8")
    return dest
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("source",type=Path);p.add_argument("label");p.add_argument("sites",type=Path)
    opt=p.parse_args();print(stage(opt.source.resolve(),opt.label,opt.sites.resolve()))
