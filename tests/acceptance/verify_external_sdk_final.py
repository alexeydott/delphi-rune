"""Independent acceptance of two same-input private SDK ZIP builds.

This uses only shipped bytes. It neither builds the SDK nor treats an archived
file name, DLL product version, chart preview, or provided manifest as proof of
an ABI. After verification it extracts one fresh consumer tree. Real compiler
and loader fixtures run separately from that tree.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import struct
import unicodedata
import zipfile


WIN = "bin/win64/rune_bridge.dll"
ELF = "bin/linux-x64/librune_bridge.so"
MARKER = "rune_bridge_sdk_contract_v1"
HEADERS = (
    "include/rune_bridge.h",
    "include/rune_bridge_contract.h",
    "include/rune_bridge_exports.inc",
)
REQUIRED = {
    WIN, ELF, *HEADERS, "PROVENANCE.json", "SHA256SUMS.txt",
    "delphi/RuneBridge.pas",
}
TEXT_TYPES = {".md", ".txt", ".json", ".h", ".inc", ".pas", ".dpr", ".lpr", ".xml",
              ".c", ".hpp", ".cmake", ".fmx", ".dproj"}
BUILD_ARTIFACTS = {".pdb", ".map", ".dcu", ".ppu", ".dcp", ".obj", ".o", ".pyc",
                   ".psess", ".user", ".local", ".tlog", ".log", ".rsm"}
MAX_MEMBERS = 1024
MAX_BYTES = 280 * 1024 * 1024
MAX_FILE = 140 * 1024 * 1024
PUBLISHER_PATHS = (b"d:\\projects\\externals\\rune-fmx", b"c:\\users\\atemu",
                   b"/mnt/d/projects/externals/rune-fmx", b"/home/atemu/",
                   b"/.tmp/external-sdk-final/", b"\\.tmp\\external-sdk-final\\")
# Only report the archive member/rule, never matching token bytes.
CREDENTIALS = re.compile(
    r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----|"
    r"\b(?:ghp_[0-9A-Za-z]{36}|github_pat_[0-9A-Za-z_]{50,}|"
    r"sk-(?:live|proj)-[0-9A-Za-z_-]{20,}|AKIA[A-Z0-9]{16})\b")
DEV = re.compile(r"^(?:con|prn|aux|nul|com[0-9¹²³]|lpt[0-9¹²³])$", re.I)


def require(ok, message):
    if not ok:
        raise AssertionError(message)


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def key(name):
    return unicodedata.normalize("NFC", name).casefold()


def safe_name(name):
    require(name and name==unicodedata.normalize("NFC",name), "noncanonical archive name")
    path=PurePosixPath(name.rstrip("/"))
    words=name.rstrip("/").split("/")
    require(not path.is_absolute() and all(words),f"invalid ZIP relative name: {name!r}")
    require(not any(c in name for c in '\\\\:\0\x01\x1f<>|?*"'),f"unsafe ZIP separator: {name!r}")
    for part in words:
        require(part not in {".",".."} and not part.startswith(".") and part.rstrip(". ")==part
                and all(ord(c)>=32 for c in part) and not DEV.fullmatch(part.split(".")[0]),
                f"unsafe, ambiguous or hidden ZIP component: {name!r}")
    return path.as_posix()


def pairs(rows):
    out={}
    for k,v in rows:
        require(k not in out,f"duplicate JSON key {k!r}")
        out[k]=v
    return out


def load_json(text):
    return json.loads(text,object_pairs_hook=pairs,parse_constant=lambda p:
                      (_ for _ in ()).throw(AssertionError(f"nonfinite JSON value {p}")))


def strings(obj):
    if isinstance(obj,dict):
        for v in obj.values():
            yield from strings(v)
    elif isinstance(obj,list):
        for v in obj:
            yield from strings(v)
    elif isinstance(obj,str):
        yield obj


def index(archive):
    seen={}
    regular={}
    total=0
    infos=archive.infolist()
    require(0<len(infos)<=MAX_MEMBERS,"archive entry budget exceeded")
    for item in infos:
        require(item.orig_filename==item.filename,"truncated ZIP filename")
        name=safe_name(item.filename)
        twin=key(name)
        require(twin not in seen,f"duplicate ZIP name ignoring consumer filesystem case: {name}")
        seen[twin]=name
        mode=item.external_attr >> 16
        kind=stat.S_IFMT(mode)
        require(kind in ({0,stat.S_IFDIR} if item.is_dir() else {0,stat.S_IFREG}),
                f"special file or link in SDK ZIP: {name}")
        require(not item.flag_bits & 1,"encrypted member prevents reproducible verification")
        require(0<=item.file_size<=MAX_FILE,f"entry is oversized: {name}")
        if item.is_dir():
            continue
        total+=item.file_size
        require(total<=MAX_BYTES,"ZIP extracted byte budget exceeded")
        suffix=PurePosixPath(name).suffix.casefold()
        require(suffix not in BUILD_ARTIFACTS and "debug" not in name.casefold().split("/"),
                f"debug/build artifact shipped: {name}")
        require(suffix in TEXT_TYPES or name in (WIN,ELF),
                f"unreviewed SDK member type: {name}")
        regular[name]=item
    for name in regular:
        for parent in PurePosixPath(name).parents:
            require(parent.as_posix() not in regular,f"file blocks archive path {name}")
    require(REQUIRED<=set(regular),f"SDK essentials missing: {sorted(REQUIRED-set(regular))}")
    return regular,total


def hashes(archive,data):
    manifest=archive.read("SHA256SUMS.txt").decode("utf-8-sig")
    wanted={}
    for line in manifest.splitlines():
        if not line.strip():
            continue
        m=re.fullmatch(r"([0-9a-fA-F]{64}) [ *](.+)",line)
        require(m is not None,"malformed SDK SHA256SUMS member")
        name=safe_name(m[2])
        require(name not in wanted,f"duplicate manifest entry: {name}")
        wanted[name]=m[1].lower()
    difference=wanted.keys()^(data.keys()-{"SHA256SUMS.txt"})
    require(not difference,f"SHA256SUMS inventory differs: {sorted(difference)}")
    out={}
    for name in sorted(wanted):
        with archive.open(data[name]) as f:
            out[name]=hashlib.file_digest(f,"sha256").hexdigest()
        require(out[name]==wanted[name],f"recorded digest differs: {name}")
    return out


def binary_header(archive,name):
    with archive.open(name) as f:
        h=f.read(64)
        if name==ELF:
            require(h[:6]==b"\x7fELF\x02\x01" and h[16:20]==b"\x03\0\x3e\0",
                    "Linux payload is not ELF64 x86-64 ET_DYN")
            shoff=struct.unpack_from("<Q",h,40)[0]
            shsize,shn,strn=struct.unpack_from("<HHH",h,58)
            require(shsize==64 and 0<shoff and 0<strn<shn<=256,"ambiguous ELF section table")
            f.seek(shoff+strn*shsize)
            entry=f.read(64)
            off,size=struct.unpack_from("<QQ",entry,24)
            require(0<size<=65536,"unexpected ELF section-name string pool")
            f.seek(off)
            names=f.read(size).split(b"\0")
            require(not any(n.startswith((b".debug",b".zdebug")) for n in names),
                    "ELF carried Debug sections")
        else:
            require(h[:2]==b"MZ","Windows payload is not a PE")
            off=struct.unpack_from("<I",h,60)[0]
            require(64<=off<=65536,"unreasonable PE header offset")
            f.seek(off)
            pe=f.read(120)
            require(pe[:4]==b"PE\0\0" and pe[4:6]==b"\x64\x86" and
                    (struct.unpack_from("<H",pe,22)[0]&0x2000)!=0 and pe[24:26]==b"\x0b\x02",
                    "Windows payload is not a Win64 PE DLL")
    # Search for local publisher paths (either ASCII/UTF-8 or UTF-16LE),
    # even when a path accidentally survived in binary resource/debug data.
    tokens=PUBLISHER_PATHS+tuple(x.decode().encode("utf-16-le") for x in PUBLISHER_PATHS)
    keep=max(map(len,tokens))-1
    tail=b""
    with archive.open(name) as f:
        while part:=f.read(1024*1024):
            chunk=(tail+part).lower()
            require(not any(t in chunk for t in tokens),f"private publishing path in {name}")
            tail=chunk[-keep:]


def read_contract(archive, paths):
    match=[p for p in paths if PurePosixPath(p).name=="rune_bridge_contract.json"]
    require(len(match)==1,"one canonical ABI contract JSON must be in the actual SDK")
    obj=load_json(archive.read(match[0]).decode("utf-8-sig"))
    wire=json.dumps(obj,sort_keys=True,ensure_ascii=False,separators=(",",":"),
                    allow_nan=False).encode("utf-8")
    digest=hashlib.sha256(wire).hexdigest()
    rows=obj["exports"]
    declared={r["name"]:r["group"] for r in rows}
    require(len(rows)==len(declared)==39 and set(declared.values())=={"app","diagnostic"}
            and sum(g=="app" for g in declared.values())==35
            and declared.get(MARKER)=="app","missing, duplicate or unclassified ABI exports")
    inc=archive.read(HEADERS[2]).decode("utf-8-sig")
    parsed=re.findall(r"^\s*RUNE_SDK_(APP|DIAGNOSTIC)\s*\(\s*(\w+)\s*,",inc,re.M)
    require(len(parsed)==39 and {n:g.lower() for g,n in parsed}==declared,
            "shipped C prototypes do not cover the same app/diagnostic export sets")
    for path in (HEADERS[1],"delphi/RuneSdkContract.inc"):
        require(path in paths and digest in archive.read(path).decode("utf-8-sig").casefold(),
                f"cross-language canonical ABI identity differs: {path}")
    return digest,declared,match[0]


def verify(a,b,source,win,elf,expected_contract,out):
    require(not a.samefile(b),"two independent packings are required, not the same inode")
    az,bz=sha(a),sha(b)
    require(az==bz,"two same-input SDK packings differ at the ZIP byte level")
    with zipfile.ZipFile(a) as z, zipfile.ZipFile(b) as w:
        data,total=index(z)
        other,other_total=index(w)
        require(data.keys()==other.keys() and total==other_total,
                "same-input SDK package inventories differ")
        receipts=hashes(z,data)
        require(receipts[WIN]==win and receipts[ELF]==elf,"archive has the wrong immutable binaries")
        provenance=load_json(z.read("PROVENANCE.json").decode("utf-8-sig"))
        require(source in {s.lower() for s in strings(provenance)},
                "package provenance does not identify the exact expected source revision")
        require(any(k.startswith("examples/c/") and k.endswith(".c") for k in data)
                and any(k.startswith("examples/pascal/") and k.endswith((".dpr",".lpr",".pas")) for k in data),
                "external C/Pascal example sources are missing")
        require(any(k.startswith("docs/xml/") and k.endswith(".xml") for k in data),
                "generated Pascal API documentation is missing")
        require(any("/" in k and PurePosixPath(k).parts[0] in ("notices","licenses") for k in data),
                "component notices are missing")
        for filename,member in data.items():
            if filename in (WIN,ELF):
                binary_header(z,filename)
            else:
                require(member.file_size<=4*1024*1024,f"unexpected large text member {filename}")
                contents=z.read(filename).decode("utf-8-sig")
                sample=contents.encode("utf-8").lower()
                require(not any(p in sample for p in PUBLISHER_PATHS) and not CREDENTIALS.search(contents),
                        f"publishing path or credential-shaped content in {filename}")
        stamp, exports, manifest=read_contract(z,data.keys())
        require(stamp==expected_contract,"archive uses the wrong frozen SDK contract")
        out.mkdir(exist_ok=False,parents=False)
        sdk=out/"sdk"
        sdk.mkdir(exist_ok=False)
        for name, info in data.items():
            dest=sdk.joinpath(*PurePosixPath(name).parts)
            dest.parent.mkdir(exist_ok=True,parents=True)
            require(dest.parent.resolve(strict=True)==dest.parent,
                    "archive extraction target is outside the fresh consumer directory")
            with z.open(info) as origin,dest.open("xb") as target:
                shutil.copyfileobj(origin,target)
            if name in receipts:
                require(sha(dest)==receipts[name],f"extracted file failed independent readback: {name}")
        result={"ok":True,"scope":"Archive and identity only. Native compiler, loader and GUI checks separate.",
                "zip_rebuild_a_sha256":az,"zip_rebuild_b_sha256":bz,"archive_entries":len(data),
                "unpacked_bytes":total,"source_commit":source,"dll_sha256":win,"elf_sha256":elf,
                "canonical_contract_sha256":stamp,"contract_manifest_member":manifest,
                "mandatory_app_exports":35,"separate_diagnostic_exports":4,
                "exports":exports,"member_sha256":receipts}
        (out/"archive-receipt.json").write_text(json.dumps(result,indent=2,ensure_ascii=False)+"\n",
                                              encoding="utf-8",newline="\n")
        print(f"PASS SDK archive: {len(data)} files; {len(exports)} exports; contract {stamp}; ZIP {az}")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--zip-a",type=Path,required=True)
    p.add_argument("--zip-b",type=Path,required=True)
    p.add_argument("--source-commit",required=True)
    p.add_argument("--win-sha",required=True)
    p.add_argument("--linux-sha",required=True)
    p.add_argument("--contract-sha",required=True)
    p.add_argument("--out",type=Path,required=True)
    a=p.parse_args()
    require(re.fullmatch(r"[a-fA-F0-9]{40}",a.source_commit) and
            all(re.fullmatch(r"[a-fA-F0-9]{64}",v) for v in (a.win_sha,a.linux_sha,a.contract_sha)),
            "full source and native artifact pins are required")
    verify(a.zip_a.resolve(strict=True),a.zip_b.resolve(strict=True),a.source_commit.lower(),
           a.win_sha.lower(),a.linux_sha.lower(),a.contract_sha.lower(),a.out.resolve())


if __name__=="__main__":
    main()
