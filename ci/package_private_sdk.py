#!/usr/bin/env python3
"""Build a reproducible private desktop SDK from two already accepted native builds.

No compilation, downloading, installation, binary rewriting, signing or publication.
Use a *new* .zip filename for each packing. Python 3.11+ and Git are sufficient.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import posixpath
import re
import stat
import struct
import subprocess
import sys
import zipfile

from sdk_notices import digest, json_bytes, validate_notice_bundle
from sdk_source_scope import canonical_optional_include_span, is_owned_source
from distribution_notices import legal_files, explicit_notices, rust_standard_notice_bytes, packaged_legal_metadata, validate_inventory

ROOT = Path(__file__).resolve().parents[1]
APP = "rune_bridge"
C = ("include/rune_bridge.h","include/rune_bridge_contract.h","include/rune_bridge_exports.inc")
C_EXAMPLE = ("README.md","rune_example.c","rune_loader.c","rune_loader.h")
P_EXAMPLES = {
    "examples/pascal/RuneOwnerWindowExample/RuneOwnerWindowExample.dpr",
    "examples/pascal/RuneOwnerWindowExample/RuneOwnerWindowExample.dproj",
    "examples/pascal/RuneOwnerWindowExample/Layout.json",
    "examples/pascal/RuneOwnerWindowExample/README.md",
    "examples/pascal/RuneOwnerDataModelExample/RuneOwnerDataModelExample.dpr",
    "examples/pascal/RuneOwnerDataModelExample/RuneOwnerDataModelExample.dproj",
    "examples/pascal/RuneOwnerDataModelExample/Layout.json",
    "examples/pascal/RuneOwnerDataModelExample/README.md",

    "examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr",
    "examples/pascal/RuneMvvmExample/RuneMvvmExample.dproj",
    "examples/pascal/RuneMvvmExample/README.md",
    "examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dpr",
    "examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dproj",
    "examples/pascal/RuneOwnerTableExample/README.md",
    "examples/pascal/RuneHeaderCompanionExample/RuneHeaderCompanionExample.dpr",
    "examples/pascal/RuneHeaderCompanionExample/RuneHeaderCompanionExample.dproj",
    "examples/pascal/RuneHeaderCompanionExample/RuneHeaderModelFixtureTests.pas",
    "examples/pascal/RuneHeaderCompanionExample/README.md",
    "examples/pascal/RuneProjectionLcl/README.md",
    "examples/pascal/RuneProjectionVcl/README.md",
    "examples/pascal/RuneControllerLclExample/README.md",
    "examples/pascal/RuneSdkExample.dpr",
    "examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr",
    "examples/pascal/RuneControllerDemo/RuneControllerDemo.dproj",
    "examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dpr",
    "examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dproj",
    "examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dpr",
    "examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dproj",
    "examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr",
    "examples/pascal/RuneProjectionVcl/RuneProjectionVcl.dpr",
    "examples/pascal/RuneProjectionVcl/RuneProjectionVcl.dproj",
    "examples/pascal/RuneProjectionVcl/ProjectionVclFixture.pas",
    "examples/pascal/RuneProjectionVcl/ProjectionVclFixture.dfm",
    "examples/pascal/RuneProjectionLcl/RuneProjectionLcl.lpr",
    "examples/pascal/RuneProjectionLcl/ProjectionLclFixture.pas",
    "examples/pascal/RuneProjectionLcl/ProjectionLclFixture.lfm",
    "examples/pascal/RuneProjectionLcl/ProjectionLclSelfTest.inc",
}
CONTRACT = "sdk/rune_bridge_contract.json"
PORTABLE = set("""RuneBridge RuneControls RuneErrors RuneFpcFloatEnv RuneIdentity RuneMfcDigest
RuneMfcRibbonAssets RuneMfcRibbonFiles RuneMfcRibbonImport RuneMfcRibbonOutput RuneMfcXml
RuneRibbon RuneRichControls RuneTheme RuneWireUtf8 RuneEmbedded RuneProjection RuneProjectionAdapters RuneProjectionFamilies RuneProjectionStandard RuneProjectionSync RuneHostController RuneApplication RuneViewModel RuneBindingJson RuneBindings RuneRibbonCommandBindings RuneTableModel RuneTableController RuneTableCellModel RuneTableCellController RuneTableCellPresentation RuneButtonFaces RuneManagedMenus
RuneRibbonDates RuneRibbonSources RuneOwnerEditors RuneOwnerWindowModel RuneOwnerWindowScope RuneTreeController RuneTreeModel RuneTreePageScope RuneTreePages RuneTableHeaderModel RuneTableHeaderController RuneTableHeaderCompanion RuneIntegratedDetailTreeLane RuneIntegratedDetailTreeV2Selection RuneIntegratedGridController RuneIntegratedHeaderModel RuneNativeImeFence""".split())
FMX = set("""FmxToRuneJson RuneControlsFmx RuneDataNavigation RuneEventDispatch RuneEventGraphics
RuneInputs RuneOverlayControls RuneRibbonFmx RuneEmbeddedFmx RuneControllerFmx""".split())
WINDOWS = {"RuneEmbeddedWin", "RuneEmbeddedVcl", "VclToRuneJson", "RuneControllerQueue", "RuneControllerBinding", "RuneControllerVcl", "RuneVclPopupRegion", "RuneVclRibbonOverlay", "RuneVclManagedMenus", "RuneProjectionStandardVcl", "RuneVclRibbonSources", "RuneOwnerWindowController", "RuneVclOwnerEditorSources"}
LCL = {"RuneEmbeddedLcl", "LclToRuneJson", "RuneControllerLcl", "RuneLclDispatchQueue", "RuneProjectionStandardLcl"}
GUIDES = """PRIVATE-SDK CONTROLS-PASCAL CONTROLS-RICH-PASCAL CONTROLS-WAVE4 CONTROLS-WAVE5
RIBBON-COMMANDS-PASCAL RIBBON-EDITORS-PASCAL RIBBON-EDITORS RIBBON-MFC-RESOURCES RIBBON-SURFACES RIBBON-SEARCH-PASCAL
RIBBON-UI THEMES EMBEDDED-CONTROLS EMBEDDED-POPUPS PROJECTION HOST-CONTROLLER VCL-MIGRATION MVVM OWNER-TABLE OWNER-CELL OWNER-WINDOW OWNER-TREE OWNER-EDITOR OWNER-HEADER INTEGRATED-OWNER-HEADER-DEV""".split()
WIN = "bin/win64/rune_bridge.dll"
ELF = "bin/linux-x64/librune_bridge.so"
FORMATS = {"win64":WIN,"linux-x64":ELF}
INCLUDE = re.compile(r"\{\$\s*(?:i|include)\s+([^}]+)\}",re.I)
SHA = re.compile("[0-9a-f]{64}")
REV = re.compile("[0-9a-f]{40}")


def need(ok,msg):
    if not ok:
        raise ValueError(msg)


def pairs(rows):
    out={}
    for k,v in rows:
        need(k not in out, f"duplicate JSON key {k!r}")
        out[k]=v
    return out


def json_read(raw):
    return json.loads(raw,object_pairs_hook=pairs,parse_constant=lambda k: (_ for _ in ()).throw(ValueError('nonfinite JSON value '+k)))


def git(*args):
    return subprocess.check_output(["git","-C",str(ROOT),*args])


def tracked(rootrev,filename):
    return git("show",f"{rootrev}:{filename}")


def tree(rootrev):
    return set(git("ls-tree","-r","--name-only","-z",rootrev).decode().split("\0"))-{""}


# Historical paths must also be compared when the accepted native revision
# predates the example consolidation. All native source crates are covered.
NATIVE_FREEZE_INPUTS = (
    "src", "Cargo.toml", "Cargo.lock", "build.rs", ".cargo/config.toml", "sdk",
    "benchmarks/rune-compare/*.patch", "examples/rust/render-stress/main.rs",
    "examples/rust/rune-compare-native/live.rs", "crates", "examples/pascal/RuneGuiDemo/assets",
    "benchmarks/render-stress/main.rs", "benchmarks/rune-compare/live.rs", "delphi/demo/RuneGuiDemo/assets",
)


def require_native_freeze(native, rev, *, git_call=git):
    changes=git_call("diff","--name-only",native,rev,"--",*NATIVE_FREEZE_INPUTS).decode().splitlines()
    need(not changes,"release inputs changed after native freeze: "+", ".join(changes))


def include_names(key, data):
    source=data.decode("utf-8-sig")
    optional=canonical_optional_include_span(key, source)
    for match in INCLUDE.finditer(source):
        name=match[1].strip().strip('"\'')
        if name.casefold()=="user_defines.inc":
            need(match.span()==optional, "noncanonical user_defines.inc include in "+key)
            continue
        yield name


def src_payload(rev):
    tracked_names=tree(rev)
    docs={"docs/"+x+".md" for x in GUIDES}
    initial={"delphi/"+u+".pas" for u in PORTABLE|FMX|WINDOWS|LCL}
    # Each newly added public unit needs a deliberate portable, FMX, Windows or LCL classification.
    present={p for p in tracked_names if re.fullmatch(r"delphi/[^/]+\.pas",p,re.I)}
    need(initial==present, "classify all and only current root Pascal units: "+repr(sorted(initial^present)))
    need(not any(PurePosixPath(p).name.casefold()=="user_defines.inc" for p in tracked_names),
         "local user_defines.inc must never be committed")
    todo=initial.copy()
    items={}
    while todo:
        key=todo.pop()
        if key in items: continue
        data=tracked(rev,key)
        items[key]=data
        for name in include_names(key, data):
            need(re.fullmatch(r"[a-zA-Z0-9._-]+\.inc",name,re.I),"unsupported or external include in "+key+": "+name)
            dest="delphi/"+name
            need(dest in tracked_names, f"missing committed include {dest} from {key}")
            if dest not in items: todo.add(dest)
    includes={p for p in tracked_names if re.fullmatch(r"delphi/[^/]+\.inc",p,re.I)}
    need(includes=={p for p in items if p.endswith(".inc")},"unreferenced root include; review its shipping scope")
    same=docs|set(C)|P_EXAMPLES|{CONTRACT}|{"examples/c/"+p for p in C_EXAMPLE}
    for key in sorted(same): items[key]=tracked(rev,key)
    # Validate optional include use in the selected Pascal examples as well.
    for key in P_EXAMPLES:
        if PurePosixPath(key).suffix.lower() in (".pas",".dpr",".lpr",".inc"):
            for name in include_names(key, items[key]):
                need(re.fullmatch(r"[a-zA-Z0-9._-]+\.inc",name,re.I),"unsupported or external include in "+key+": "+name)
                choices={str(PurePosixPath(key).parent/name), "delphi/"+name}&set(items)
                need(len(choices)==1,"missing or ambiguous packaged include "+name+" from "+key)
    roots=legal_files(lambda name: tracked(rev,name))
    bundled=set(items)|set(roots)
    def link(key,m):
        title, link=m[1],m[2]
        if ":" in link or link.startswith("#"):return m[0]
        dest,sep,frag=link.partition("#")
        rel=posixpath.normpath(posixpath.join(posixpath.dirname(key),dest))
        if rel in bundled or not dest:return m[0]
        # Do not publish broken local links or pretend that repo-only demos and
        # test runners ship with this SDK. The native source commit is in the manifest.
        return f"{title} (source repository: `{rel}`)"
    for key in sorted(k for k in items if k.endswith(".md")):
        s=items[key].decode("utf-8-sig")
        items[key]=re.sub(r"\[([^\[\]\n]+)\]\(([^ )\n]+)\)",lambda m:link(key,m),s).encode()
    items.update(roots)
    return items


def elf_needed_libraries(elf):
    """Read direct DT_NEEDED names from the ELF64 loader's active PT_DYNAMIC segment."""
    need(len(elf)>=64 and elf[:6]==b"\x7fELF\x02\x01" and elf[16:20]==b"\x03\0\x3e\0",
         "expected Linux x86-64 shared library")
    off=struct.unpack_from("<Q",elf,32)[0]
    size,n=struct.unpack_from("<HH",elf,54)
    need(size==56 and 0<n and off+n*size<=len(elf),"invalid ELF program headers")
    loads=[]; dynamic=[]
    for i in range(n):
        kind,_,pos,va,_,used,mem,_=struct.unpack_from("<IIQQQQQQ",elf,off+i*size)
        if kind in (1,2):  # PT_LOAD / PT_DYNAMIC
            need(used<=mem and pos+used<=len(elf),"out-of-file ELF load segment")
            (loads if kind==1 else dynamic).append((pos,va,used))

    def mapped(address,length):
        matches={pos+address-va for pos,va,used in loads if va<=address and address+length<=va+used}
        need(len(matches)==1,"unmapped or ambiguous loader address")
        return matches.pop()

    need(len(dynamic)==1,"expected one PT_DYNAMIC segment")
    pos,va,length=dynamic[0]
    need(length>=16 and length%16==0 and mapped(va,length)==pos,"invalid dynamic segment")
    offsets=[]; strings=None; string_size=None
    for cur in range(pos,pos+length,16):
        tag,val=struct.unpack_from("<qQ",elf,cur)
        if tag==0: break
        if tag==1: offsets.append(val)
        if tag==5:
            need(strings is None,"duplicate DT_STRTAB")
            strings=val
        if tag==10:
            need(string_size is None,"duplicate DT_STRSZ")
            string_size=val
    else: raise ValueError("unterminated ELF dynamic table")
    need(strings is not None and string_size and offsets,"missing ELF dynamic strings/dependencies")
    start=mapped(strings,string_size); names=[]
    for index in offsets:
        need(index<string_size,"DT_NEEDED outside dynamic string table")
        end=elf.find(b"\0",start+index,start+string_size)
        need(end>=start+index,"unterminated DT_NEEDED")
        name=elf[start+index:end]
        need(re.fullmatch(rb"[A-Za-z0-9][A-Za-z0-9._+-]{0,254}",name),"nonportable DT_NEEDED library name")
        names.append(name.decode("ascii"))
    return sorted(set(names))


def glibc_requirement(elf):
    """Minimum GLIBC symbol version from ELF64 DT_VERNEED sections, not arbitrary strings."""
    need(elf[:6] == b"\x7fELF\x02\x01" and len(elf)>=64,"expected little-endian ELF64")
    off=struct.unpack_from("<Q",elf,40)[0]
    size,n=struct.unpack_from("<HH",elf,58)
    need(size==64 and 0<n and off+n*size<=len(elf),"invalid ELF section table")
    sections=[struct.unpack_from("<IIQQQQIIQQ",elf,off+i*size) for i in range(n)]
    versions=[]
    def section(s):
        begin,length=s[4:6]
        need(begin+length<=len(elf),"truncated ELF section")
        return elf[begin:begin+length]
    for s in sections:
        if s[1] != 0x6ffffffe: continue  # SHT_GNU_verneed
        need(s[6]<n and sections[s[6]][1]==3,"invalid version string-table link")
        strings=section(sections[s[6]]); records=section(s); pos=0
        while True:
            need(pos+16<=len(records),"truncated ELF verneed")
            version,count,lib,first,next_rec=struct.unpack_from("<HHIII",records,pos)
            need(version==1 and count>0 and first>=16,"invalid version-needed record")
            cur=pos+first
            for i in range(count):
                need(cur+16<=len(records),"truncated ELF vernaux")
                hash_,flags,other,name,nxt=struct.unpack_from("<IHHII",records,cur)
                need(name<len(strings) and b"\0" in strings[name:],"invalid ELF version name")
                label=strings[name:strings.index(0,name)]
                if m:=re.fullmatch(rb"GLIBC_([0-9]+(?:\.[0-9]+)+)",label):
                    versions.append(tuple(map(int,m[1].split(b"."))))
                if i+1<count:
                    need(nxt>=16,"broken ELF version-needed chain");cur+=nxt
            if not next_rec: break
            need(next_rec>=16,"invalid next version record");pos+=next_rec
    need(versions,"Linux library has no glibc version requirements")
    return ".".join(map(str,max(versions)))


def contract_export_profile(contract):
    """Exact names and groups from the selected SDK contract, not a historical count."""
    rows=contract.get("exports") if isinstance(contract,dict) else None
    need(isinstance(rows,list) and bool(rows),"missing SDK contract exports")
    profile={}
    for row in rows:
        need(isinstance(row,dict) and isinstance(row.get("name"),str) and
             re.fullmatch(r"rune_[a-zA-Z0-9_]+",row["name"]) and
             row.get("group") in ("app","diagnostic") and row["name"] not in profile,
             "invalid or duplicate SDK contract export")
        profile[row["name"]]=row["group"]
    need("app" in profile.values() and "diagnostic" in profile.values(),"missing SDK export group")
    return profile


def validate_native_exports(checked,profile,platform):
    expected_app=sum(group=="app" for group in profile.values())
    expected_diag=sum(group=="diagnostic" for group in profile.values())
    actual=checked.get("exports") if isinstance(checked,dict) else None
    need(isinstance(actual,list) and all(isinstance(name,str) for name in actual) and
         len(actual)==len(profile) and len(set(actual))==len(actual) and set(actual)==set(profile) and
         type(checked.get("app_exports")) is int and checked["app_exports"]==expected_app and
         type(checked.get("diagnostic_exports")) is int and checked["diagnostic_exports"]==expected_diag,
         platform+": unverified exported interface")


def read_native(platform,library,candidate,contract,profile):
    need(library.is_file() and not library.is_symlink(),"expected exact regular native leaf")
    data=library.read_bytes()
    need(1024<len(data)<150*1024*1024,"native size")
    marker=b"MZ" if platform=="win64" else b"\x7fELF\x02\x01"
    need(data.startswith(marker),"wrong native format for "+platform)
    need(candidate.is_file() and not candidate.is_symlink(),"expected exact regular release candidate receipt")
    rec=json_read(candidate.read_bytes())
    need(isinstance(rec,dict) and isinstance(rec.get("leaves"),dict) and APP in rec["leaves"],
         "sealed release candidate receipt required; local native acceptance is not a release receipt")
    sha=digest(data)
    need(rec["leaves"][APP]["sha256"].lower()==sha,f"{platform}: native bytes do not match build receipt")
    need(rec["sdk_contract_sha256"].lower()==contract,f"{platform}: native bootstrap not the packaged SDK contract")
    target={"win64":"x86_64-pc-windows-msvc","linux-x64":"x86_64-unknown-linux-gnu"}[platform]
    need(rec["target"]==target,platform+": compiler target mismatch")
    tool=rec["toolchain"]
    need(re.fullmatch(r"[a-z0-9._-]+",tool),"unsafe toolchain identifier")
    raw_check=(candidate.parent/"native-contract.json").read_bytes()
    checked=json_read(raw_check)
    need(rec["native_contract_sha256"]==digest(raw_check) and checked["binary_sha256"]==sha and
         checked["abi_sha256"]==contract,platform+": unverified native contract")
    validate_native_exports(checked,profile,platform)
    portable_file=candidate.parent/"normal-dependencies-portable.json"
    private_file=candidate.parent/"normal-dependencies.json"
    po=portable_file.read_bytes()
    need(rec["normal_dependencies_sha256"].lower()==digest(po),f"{platform}: dependency inventory not bound to native receipt")
    native_src=rec["source"].lower()
    need(REV.fullmatch(native_src) and SHA.fullmatch(rec["source_manifest_sha256"]),f"{platform}: missing native source identity")
    e=rec["engine"]
    need(REV.fullmatch(e["engine_revision"]) and e["patches"] and all(
        re.fullmatch(r"[a-zA-Z0-9._-]+\.patch",p) and SHA.fullmatch(h) for p,h in e["patches"].items()),"invalid engine inputs")
    features=rec["features"]
    need(features and all(re.fullmatch(r"[a-z0-9_-]+",f) for f in features),"invalid native feature receipt")
    out={"file":FORMATS[platform],"sha256":sha,"native_source":native_src,
         "native_source_manifest_sha256":rec["source_manifest_sha256"],"features":sorted(features),
         "normal_dependency_inventory_sha256":digest(po),"rune_revision":e["engine_revision"],
         "rune_patches":e["patches"],"observed_sdk_contract_sha256":contract}
    if platform=="linux-x64":
        out["glibc_required"]=glibc_requirement(data)
        out["needed_libraries"]=elf_needed_libraries(data)
    need(isinstance(e["patch_order"],list) and len(e["patch_order"])==len(e["patches"]) and
         set(e["patch_order"])==set(e["patches"]),"missing ordered engine patch proof")
    out.update({"toolchain":tool,"target":target,"native_contract_report_sha256":digest(raw_check),
                "rune_patch_order":e["patch_order"],"observed_app_exports":checked["app_exports"],
                "observed_diagnostic_exports":checked["diagnostic_exports"]})
    out["normal_dependency_inventory_file"]="notices/dependencies-"+platform+".json"
    return data,out,(json_read(private_file.read_bytes()),json_read(po)),po


def validate_links(items):
    for key,blob in items.items():
        if not key.endswith(".md"): continue
        for match in re.finditer(r"\[[^\[\]\n]+\]\(([^ )\n]+)\)", blob.decode("utf-8-sig")):
            link=match[1]
            if ":" in link or link.startswith("#"): continue
            relative=posixpath.normpath(posixpath.join(posixpath.dirname(key),link.split("#",1)[0]))
            need(relative in items,f"broken local SDK link {key}: {link}")


def validate_private_paths(items, roots):
    # Build/shell directories are never useful to a consumer, even as strings
    # inside a release binary. The native build remaps them before compilation.
    needles=set()
    for path in roots:
        text=str(path.resolve()).rstrip("/\\")
        if len(text)<6: continue
        spellings={text,text.replace("\\","/")}
        if re.match(r"^[A-Za-z]:[\\/]",text):
            spellings.add("/mnt/"+text[0].lower()+"/"+text[3:].replace("\\","/"))
        for s in spellings:
            for enc in ("utf-8","utf-16-le"): needles.add(s.lower().encode(enc))
    secrets=re.compile(rb"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----|\b(?:github_pat_[A-Za-z0-9_]{50,}|ghp_[A-Za-z0-9]{36}|AKIA[A-Z0-9]{16})\b")
    for name,b in items.items():
        lower=b.lower()
        need(not any(n in lower for n in needles),"local build path in "+name)
        if name not in FORMATS.values():
            need(not secrets.search(b),"credential-like string in "+name)


def manifest(data):
    return "".join(f"{digest(blob)}  {name}\n" for name,blob in sorted(data.items())).encode()


def write_zip(path,items):
    """Exclusive creation. ZIP_STORED avoids compressor/version-specific byte differences."""
    created=False
    try:
        with path.open("xb") as f:
            created=True
            with zipfile.ZipFile(f,"w",compression=zipfile.ZIP_STORED,allowZip64=False) as z:
                folded=set()
                for name,blob in sorted(items.items()):
                    p=PurePosixPath(name)
                    # Standalone SDK uses authored guides and XMLDoc in the units.
                    # There are no runtime XML layouts in this source SDK. Retail
                    # demos do ship authored Ribbon layouts via their own packager.
                    need(p.suffix.lower() != ".xml" and p.name.casefold() not in ("dcc-inputs.json","user_defines.inc"),
                         "local XMLDoc artifact cannot ship in the SDK: "+name)
                    need(not p.is_absolute() and p.as_posix()==name and all(
                        re.fullmatch(r"[A-Za-z0-9._-]+",part) and not part.startswith(".") for part in p.parts),
                        "invalid archive name: "+name)
                    need(name.casefold() not in folded and not any(
                        part.endswith(".") or re.fullmatch(r"(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])",part.split(".")[0])
                        for part in p.parts),"ambiguous archive name on Windows: "+name)
                    folded.add(name.casefold())
                    info=zipfile.ZipInfo(name,date_time=(1980,1,1,0,0,0))
                    info.create_system=3
                    info.external_attr=(stat.S_IFREG | (0o755 if name==ELF else 0o644))<<16
                    z.writestr(info,blob,compress_type=zipfile.ZIP_STORED)
    except BaseException:
        if created: path.unlink(missing_ok=True)
        raise


def assemble(a):
    rev=git("rev-parse","--verify",a.source+"^{commit}").decode().strip()
    need(REV.fullmatch(rev),"expected exact Git source")
    packager={}
    for key in ("ci/package_private_sdk.py","ci/sdk_notices.py","ci/distribution_notices.py","ci/sdk_source_scope.py","ci/sdk_source_scope.tsv"):
        committed=tracked(rev,key)
        need((ROOT/key).read_bytes().replace(b"\r\n",b"\n")==committed.replace(b"\r\n",b"\n"),
             "checkout must use the packaging rules from the selected SDK revision: "+key)
        packager[key]=digest(committed)
    payload=src_payload(rev)
    contract=json_read(payload[CONTRACT])
    canonical=json.dumps(contract,sort_keys=True,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode()
    stamp=digest(canonical)
    profile=contract_export_profile(contract)
    need(all(stamp.encode() in payload[n].lower() for n in (C[1],"delphi/RuneSdkContract.inc")),"source header or Delphi stamp mismatch")
    version=re.search(r'(?m)^version\s*=\s*"([^"]+)"',tracked(rev,"Cargo.toml").decode())[1]
    binaries, deps={},{}
    for plat,lib,candidate in [("win64",a.win_lib,a.win_candidate),("linux-x64",a.linux_lib,a.linux_candidate)]:
        data,info,inventory,po=read_native(plat,lib,candidate,stamp,profile)
        payload[info["normal_dependency_inventory_file"]]=po
        payload[FORMATS[plat]]=data
        binaries[plat]=info; deps[plat]=inventory
    for key in ("native_source","native_source_manifest_sha256","rune_revision","rune_patches","rune_patch_order"):
        need(binaries["win64"][key]==binaries["linux-x64"][key],"different binary pair: "+key)
    # Native and SDK commits may differ only by packaging/docs/tests etc.;
    # guard against accidentally shipping an ABI-compatible but stale library.
    native=binaries["win64"]["native_source"]
    need(subprocess.run(["git","-C",str(ROOT),"merge-base","--is-ancestor",native,rev]).returncode==0,
         "SDK commit must contain the native build commit")
    require_native_freeze(native,rev)
    notices=explicit_notices(deps,a.upstream,lambda name:tracked(rev,name),include_pascal=True)
    payload.update(notices)
    toolchains={b["toolchain"].split("-x86_64-")[0] for b in binaries.values()}
    need(len(toolchains)==1 and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",next(iter(toolchains))),
         "the two native runtimes need the same identifiable Rust standard library notice")
    standard=rust_standard_notice_bytes(a.rust_std_notice)
    payload['notices/Rust-Standard-Library.html']=standard
    validate_notice_bundle(payload,subject="rune_bridge",require_pascal=True)
    for label in deps: validate_inventory(payload,label,"rune_bridge")
    payload["README.md"]=(f"# Private Delphi Rune SDK {version}\n\n"
        "Start with [the setup and run instructions](docs/PRIVATE-SDK.md).\n\n"
        "The [project terms](NOTICE) apply only to the project-owned portions; preserve the accompanying notices.\n\n"
        f"Supplied libraries: Windows x64; Linux x86-64, glibc {binaries['linux-x64']['glibc_required']} or newer "
        "(the highest required GLIBC symbol version found in this exact ELF). "
        "These binaries are not a macOS, 32-bit or musl build.\n").encode()
    scoped=packaged_legal_metadata(payload, sorted(p for p in payload if is_owned_source(p)), list(FORMATS.values()))
    payload["PROVENANCE.json"]=json_bytes({"format":2,"licensing":scoped,"product":"Private Delphi Rune SDK","product_version":version,
        "sdk_source_revision":rev,"abi_contract_sha256":stamp,"abi_contract_file":CONTRACT,
        "native_binaries":binaries,"packaging_rules":packager,
        "rust_standard_library":{"release":next(iter(toolchains)),"notice_sha256":digest(standard)},
        "packaging":"Stored ZIP, sorted regular entries, 1980-01-01 UTC, deterministic permissions; no release signature."})
    validate_links(payload)
    validate_private_paths(payload,[ROOT,Path.home(),a.upstream.resolve().parent])
    payload["SHA256SUMS.txt"]=manifest(payload)
    write_zip(a.out,payload)
    with a.out.open("rb") as f: final=hashlib.file_digest(f,"sha256").hexdigest()
    print(f"{final}  {a.out.name}\n{len(payload)} members, {a.out.stat().st_size} bytes, contract {stamp}")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--source",default="HEAD",help="Git revision of SDK source and docs (must contain native source)")
    for name in ("win-lib","linux-lib","win-candidate","linux-candidate","upstream","rust-std-notice","out"):
        p.add_argument("--"+name,required=True,type=Path,help={"upstream":"verified patched Rune checkout for third-party notice text","out":"new ZIP file"} .get(name))
    a=p.parse_args()
    assemble(a)


if __name__=="__main__":
    try: main()
    except (OSError,ValueError,KeyError,subprocess.CalledProcessError) as error:
        sys.exit(f"SDK not packaged: {error}")
