"""Compile tiny local, non-rendering fixtures for SDK contract rejection tests.

The application exports here are inert names for loader inspection. Only the
explicitly typed bootstrap, host, theme and snapshot-readback functions are
ever invoked. Never ship these fixtures.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import subprocess


def build(core, out, msvc=None):
    core, out = Path(core).resolve(strict=True), Path(out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    symbols = re.findall(r"'(rune_(?:bridge|host)_[a-z0-9_]+)'",
                         (core / "RuneBridge.Imports.inc").read_text(encoding="utf-8-sig"))
    assert len(symbols) == len(set(symbols)) == 35 and symbols[0] == "rune_bridge_sdk_contract_v1"
    word = re.search(r"(?i)RUNE_SDK_CONTRACT_HEX\s*(?::[^=;]+)?=\s*'([0-9a-f]{64})'",
                     (core / "RuneSdkContract.inc").read_text(encoding="utf-8-sig"))
    if not word:
        raise ValueError("Missing canonical SDK digest")
    expected = bytes.fromhex(word[1])
    windows = os.name == "nt"
    leaf = "rune_bridge.dll" if windows else "librune_bridge.so"
    if windows:
        msvc = Path(msvc).resolve(strict=True)
        for name in ("cl.exe", "link.exe"):
            if not (msvc / name).is_file():
                raise FileNotFoundError(msvc / name)
    receipt = {}
    for case in ("missing-marker", "wrong-stamp", "missing-required", "bad-marker-status", "bad-theme", "snapshot-readback"):
        directory = out / case
        directory.mkdir(exist_ok=True)
        lib, src = directory / leaf, directory / "fixture.c"
        actual = bytes([expected[0] ^ 1]) + expected[1:] if case == "wrong-stamp" else expected
        body = [
            "/* LOCAL FUNCTIONAL TEST ONLY. No UI, external calls or files. */",
            '#ifdef _WIN32\n#define FN __declspec(dllexport)\n#else\n#define FN __attribute__((visibility("default")))\n#endif',
            "static unsigned int calls;",
            "FN unsigned int qa_host_create_calls(void) { return calls; }",
            "typedef void (*qa_callback)(void*,const char*,const char*,const char*);",
            "FN void *rune_host_create(qa_callback cb,void *owner) {(void)cb;(void)owner;++calls;return &calls;}",
            "FN void rune_host_destroy(void *host) {(void)host;}",
        ]
        if case != "missing-marker":
            body += ["static const unsigned char bytes[32] = {" + ",".join(map(str, actual)) + "};" if case != "bad-marker-status" else "/* explicit bootstrap failure */",
                     "FN int rune_bridge_sdk_contract_v1(unsigned char *dst,unsigned int capacity) {",
                     "  if(!dst) { return -1; }","  if(capacity<32) { return -8; }",
                     "  return -8; }" if case == "bad-marker-status" else
                     "  { unsigned i; for(i=0;i<32;++i) { dst[i]=bytes[i]; } } return 0; }"]
        for symbol in symbols[1:]:
            if symbol in {"rune_host_create","rune_host_destroy"}:
                continue
            if case == "missing-required" and symbol == "rune_bridge_control_get_v1":
                continue
            if case == "snapshot-readback" and symbol == "rune_bridge_ribbon_get_v1":
                # Deliberately deterministic test oracle: the bound name carries the test JSON.
                # It honors the real size/read contract; no external state, files or OS calls.
                body += [
                    "FN int rune_bridge_ribbon_get_v1(void *h,const char *name,char *out,unsigned cap,unsigned *need) {",
                    "  unsigned i,n=0; if(!h||!name||!need) { return -1; }",
                    "  while(name[n]!=0) { if(n>=1048576u) { return -6; } ++n; } ++n; *need=n;",
                    "  if(!out) { return cap==0 ? 0 : -1; } if(cap<n) { return -8; }",
                    "  for(i=0;i<n;++i) { out[i]=name[i]; } return 0; }"]
            elif case == "bad-theme" and symbol == "rune_bridge_get_theme_v1":
                body.append("FN int rune_bridge_get_theme_v1(void *h,unsigned *r,unsigned *e,unsigned *s) "
                            "{if(!h||!r||!e||!s)return -1;*r=1;*e=2;*s=0;return 0;}")
            else:
                body.append("FN void " + symbol + "(void) {}")  # resolved, never called
        src.write_text("\n".join(body)+"\n", encoding="ascii")
        if windows:
            obj=directory/"fixture.obj"
            subprocess.run([str(msvc/"cl.exe"),"/nologo","/c","/GS-","/Od",
                            "/Fo"+str(obj),str(src)],cwd=directory,check=True)
            subprocess.run([str(msvc/"link.exe"),"/nologo","/dll","/noentry","/nodefaultlib","/machine:x64",
                            "/out:"+str(lib),"/implib:"+str(directory/"fixture.lib"),str(obj)],cwd=directory,check=True)
        else:
            subprocess.run(["cc","-Wall","-fPIC","-shared","-fvisibility=hidden","-o",str(lib),str(src)],cwd=directory,check=True)
        receipt[case]={"path":str(lib),"sha256":hashlib.sha256(lib.read_bytes()).hexdigest(),
                       "calls_symbol":"qa_host_create_calls"}
    (out/"fixtures.json").write_text(json.dumps({"contract":expected.hex(),"fixtures":receipt},indent=2)+"\n",encoding="utf-8")
    return {k:Path(v["path"]) for k,v in receipt.items()}


if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--units",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--msvc",type=Path,help="Windows compiler x64 tools directory containing cl.exe and link.exe")
    a=p.parse_args()
    build(a.units,a.out,a.msvc)
