"""Record exact input code fingerprint for disposable QE builds; no production writes."""
from pathlib import Path
import hashlib,json,sys
def code_stamp(base):
    files=sorted(set([base/'Cargo.toml',base/'Cargo.lock']+
        list((base/'src').rglob('*.rs'))+[p for p in (base/'delphi').rglob('*') if p.is_file() and p.suffix.lower() in {'.dpr','.pas','.dfm','.fmx','.dproj','.lpr'}]))
    h=hashlib.sha256();d={}
    for p in files:
        key=p.relative_to(base).as_posix()
        dh=hashlib.sha256(p.read_bytes()).hexdigest();d[key]=dh
        h.update(key.encode('utf-8')+b'\0'+dh.encode('ascii')+b'\n')
    return {'sha256':h.hexdigest(),'file_sha256':d}
if __name__=='__main__':print(code_stamp(Path(sys.argv[1]).resolve())['sha256'])
