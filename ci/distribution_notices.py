"""Shared license payload and integrity rules for native and Pascal packages."""
from __future__ import annotations

import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import tomllib

import sdk_notices as notices

ROOT=Path(__file__).resolve().parents[1]
SPDX="PolyForm-Noncommercial-1.0.0"
INTER_FONT_SHA="40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82"
PASCAL_DATA_USERS={"MfcRibbonToRibbonX.exe","mfc-ribbon-to-ribbonx","RuneRibbonGallery.exe","rune-ribbon-gallery"}
RUST_STD_SHA={"1.99.1":"5647be074c8edf7339fd863055923a8fc80bc5610a8d4661ec3b767b9d392c27"}
PLATFORM={"x86_64-pc-windows-msvc":"win64", "x86_64-unknown-linux-gnu":"linux-x64"}


def need(ok, reason):
    if not ok:
        raise ValueError(reason)


def repo_reader(root=ROOT, rev="HEAD"):
    """Read canonical Git bytes, rejecting an edited licensing input."""
    root=Path(root)
    def read(name):
        p=root/name
        need(p.is_file() and not p.is_symlink(),"missing or redirected notice input: "+name)
        source=subprocess.check_output(["git","-C",str(root),"show",rev+":"+name])
        need(source.replace(b"\r\n",b"\n")==p.read_bytes().replace(b"\r\n",b"\n"),
             "licensing input differs from selected source revision: "+name)
        return source
    return read


def legal_files(reader):
    payload={name:reader(name) for name in notices.PROJECT_LICENSE_FILES}
    for path,data in payload.items():
        need(0<len(data)<1024*1024 and b"\0" not in data, "missing or invalid project material: "+path)
        data.decode("utf-8-sig")
    need(notices.digest(payload["LICENSE"])==notices.LICENSE_SHA256,"noncanonical PolyForm license text")
    return payload


def explicit_notices(inventories, upstream, reader, *, include_pascal=False, subject="rune_bridge"):
    paths={name:reader("licenses/"+name) for name in notices.NOTICE_SOURCE_FILES}
    payload=notices.collect_notices(inventories,upstream,paths,subject=subject)
    if include_pascal:
        payload.update(notices.pascal_special_casing_notices(paths))
    return payload


def rust_standard_notice_bytes(path):
    path=Path(path)
    data=path.read_bytes()
    need(path.name=="COPYRIGHT-library.html" and 0<len(data)<4_000_000 and
         b"<title>Copyright notices for The Rust Standard Library</title>" in data and
         b"<script" not in data.lower(),"expected canonical Rust standard library notice")
    validate_standard(data)
    return data


def validate_standard(data):
    tool=tomllib.loads((ROOT/"Cargo.toml").read_text(encoding="utf-8"))["package"]["rust-version"]
    need(RUST_STD_SHA.get(tool)==notices.digest(data),"Rust standard library notice changed; verify toolchain and update pinned copyright")


def toolchain_notice(toolchain):
    base=subprocess.check_output(["rustup","run",toolchain,"rustc","--print","sysroot"],text=True).strip()
    return rust_standard_notice_bytes(Path(base)/"share/doc/rust/COPYRIGHT-library.html")


def packaged_legal_metadata(payload, owned_source=(), owned_binary_portions=()):
    return {"project_standard_license":SPDX,"commercial_alternative":"individual agreement only",
            "scope":"Project-owned Rust and Pascal code only; binary entries identify its portions, not the whole mixed-license file.",
            "project_materials":{p:notices.digest(payload[p]) for p in notices.PROJECT_LICENSE_FILES},
            "owned_source_files":sorted(owned_source),
            "binaries_containing_owned_code":sorted(owned_binary_portions),
            "third_party_materials":"notices/COMPONENTS.json"}


def bundle_from_inventory(inventories, upstream, reader, standard, *, subject="rune_bridge", include_pascal=False):
    payload=legal_files(reader)
    payload.update(explicit_notices(inventories,upstream,reader,include_pascal=include_pascal,subject=subject))
    for label,(_,public) in inventories.items():
        payload["notices/dependencies-"+label+".json"]=notices.json_bytes(public)
    payload["notices/Rust-Standard-Library.html"]=standard
    notices.validate_notice_bundle(payload,subject=subject,require_pascal=include_pascal)
    for label in inventories: validate_inventory(payload,label,subject)
    return payload


def clean_member(name):
    p=PurePosixPath(name)
    need(not p.is_absolute() and p.as_posix()==name and
         all(re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9._-]*",part) and not part.endswith(".") for part in p.parts)
         and ".." not in p.parts and p.name.casefold()!="user_defines.inc","unsafe distribution member: "+name)
    return p


def checksum_map(items):
    return "".join(f"{notices.digest(data)}  {name}\n" for name,data in sorted(items.items())).encode("ascii")


def validate_bundle(payload, *, label=None, native=True):
    """Check material presence and exact component notice references."""
    required=set(notices.PROJECT_LICENSE_FILES)|{"notices/COMPONENTS.json"}
    if native: required.add("notices/Rust-Standard-Library.html")
    need(required<=set(payload),"missing license material: "+repr(sorted(required-set(payload))))
    if native:
        validate_standard(payload["notices/Rust-Standard-Library.html"])
    for name in payload:
        clean_member(name)
    rows=json.loads(payload["notices/COMPONENTS.json"])["components"]
    need(bool(rows)==native,"unexpected native third-party component index")
    for row in rows:
        for path in [*row.get("notices",{}).values(), *row.get("supplemental_notices",[]),
                     *(p for paths in row.get("selected_license_evidence",{}).values() for p in paths)]:
            need(path in payload,"missing component notice: "+path)
            if path.startswith("notices/text/"):
                need(PurePosixPath(path).stem==notices.digest(payload[path]),"component notice hash mismatch: "+path)
    need(notices.digest(payload["LICENSE"])==notices.LICENSE_SHA256,"noncanonical packaged project license")
    for name,value in payload.items():
        basename=PurePosixPath(name).name
        if name.startswith("notices/") and basename in notices.NOTICE_DIGESTS:
            need(notices.digest(value)==notices.NOTICE_DIGESTS[basename],"reviewed license notice hash mismatch: "+name)
    if "notices/PASCAL-DATA.json" in payload:
        data=json.loads(payload["notices/PASCAL-DATA.json"])
        text=data["license_text"]
        need(text in payload and data["license_sha256"]==notices.digest(payload[text]),"missing or incorrect Pascal data license")
    if label:
        need("notices/dependencies-"+label+".json" in payload,"missing platform dependency inventory")


def validate_inventory(payload, label, subject, *, suffix=""):
    """Match every portable observed library to its subject and target index."""
    key="notices/dependencies-"+label+suffix+".json"
    inv=json.loads(payload[key])
    need(inv["target"]==notices.NATIVE_TARGETS[label],"portable dependency target differs")
    rows={}
    for row in inv["packages"]:
        identity=(row["name"],row["version"])
        need(identity not in rows,"duplicate portable dependency")
        rows[identity]=row
    expected_origin="bridge" if subject=="rune_bridge" else "bridge:examples/rust/"+subject
    own=[row for row in rows.values() if row["name"]==subject and row["origin"]==expected_origin]
    need(len(own)==1 and own[0]["license"]==SPDX,"missing or unlicensed project build subject")
    roots={subject}
    for row in rows.values():
        if row["name"]=="rune-frame-meter" and row["origin"]=="bridge:crates/rune-frame-meter":
            need(row["license"]==SPDX,"unlicensed project frame meter")
            roots.add(row["name"])
    remaining={key:(row["origin"],row["license"]) for key,row in rows.items() if row["name"] not in roots}
    component_rows=json.loads(payload["notices/COMPONENTS.json"])["components"]
    components={(row["name"],row["version"]):(row["source"],row["license_expression"]) for row in component_rows if label in row["platforms"]}
    need(remaining==components,"portable dependency inventory does not match actual notice components")


def read_manifest(directory, name="SHA256SUMS.txt"):
    table={}
    for line in (Path(directory)/name).read_text(encoding="ascii").splitlines():
        m=re.fullmatch(r"([0-9a-f]{64})  (.+)",line)
        need(m is not None,"malformed license payload manifest")
        digest, key=m.groups(); clean_member(key)
        need(key not in table,"duplicate packaged license member: "+key)
        table[key]=digest
    return table


def read_bundle(directory):
    directory=Path(directory)
    table=read_manifest(directory)
    for path in [directory,*directory.rglob("*")]:
        attrs=getattr(path.lstat(),"st_file_attributes",0)
        need(not path.is_symlink() and not attrs&0x400,"redirected packaged license member")
    observed={p.relative_to(directory).as_posix() for p in directory.rglob("*") if p.is_file()}-{"SHA256SUMS.txt"}
    need(observed==table.keys(),"license payload membership mismatch")
    data={}
    for key,digest in table.items():
        path=directory/key; need(path.is_file() and not path.is_symlink(),"invalid packaged license leaf: "+key)
        raw=path.read_bytes(); need(notices.digest(raw)==digest,"license payload hash mismatch: "+key); data[key]=raw
    validate_bundle(data)
    index=json.loads(data["notices/COMPONENTS.json"])
    notices.validate_notice_bundle(data,subject=index["subject"])
    need(len(index["targets"])==1,"internal native bundle must identify one build target")
    for label in index["targets"]: validate_inventory(data,label,index["subject"])
    proof_path=subject_build_file(index["subject"])
    proof=json.loads(data[proof_path])
    label=PLATFORM[proof["target"]]
    inv="notices/dependencies-"+label+".json"
    need(set(index["targets"])=={label} and proof["subject"]==index["subject"] and
         notices.digest(data[inv])==proof["normal_dependencies_sha256"],"internal bundle build identity differs")
    refs={ref for row in index["components"] for ref in row["notices"].values()}
    expected=set(notices.PROJECT_LICENSE_FILES)|{"notices/COMPONENTS.json",inv,
        "notices/Rust-Standard-Library.html",proof_path}|refs|set(index["additional_notices"])
    need(set(data)==expected,"unexpected internal native notice bundle member")
    return data


def write_bundle(directory, payload):
    """Write an independent internal notice bundle, never a private path receipt."""
    validate_bundle(payload)
    directory=Path(directory); directory.mkdir(parents=True,exist_ok=False)
    for name, data in payload.items():
        dest=directory/clean_member(name); dest.parent.mkdir(parents=True,exist_ok=True)
        dest.write_bytes(data)
    (directory/"SHA256SUMS.txt").write_bytes(checksum_map(payload))
    read_bundle(directory)


SUBJECTS={"rune_bridge","rune-compare-native","rune-animation-native","rusigns-native"}
PASCAL_RETAIL=set("""RuneGuiDemo.exe RuneHeadlessDemo.exe RuneRenderStress.exe RuneCompareFmx.exe
RuneCompareBridge.exe RuneSignsFmx.exe RuneSignsBridge.exe RuneAnimationFmx.exe RuneAnimationBridge.exe
RuneGridDemo.exe RuneRibbonDemo.exe RuneRibbonGallery.exe RuneThemeDemo.exe RuneControlGallery.exe RuneHybridVcl.exe
RuneHybridFmx.exe RuneControllerDemo.exe RuneMvvmExample.exe RuneProjectionVcl.exe MfcRibbonToRibbonX.exe rune-fpc-demo
rune-theme-demo rune-control-gallery rune-ribbon-demo rune-ribbon-gallery mfc-ribbon-to-ribbonx
rune-controller-demo rune-mvvm-example RuneHybridLcl RuneProjectionLcl""".split())
WIN_NAMES={"rune-compare-native":"RuneCompareNative.exe","rune-animation-native":"RuneAnimationNative.exe",
           "rusigns-native":"RuneSignsNative.exe"}


def subject_build_file(subject):
    need(subject in SUBJECTS,"unknown component build subject")
    return "notices/BUILD-"+subject+".json"


def bundle_for_link(subject, target, toolchain, inventory, upstream, standard, leaves):
    reader=repo_reader()
    label=PLATFORM[target]
    payload=bundle_from_inventory({label:inventory},upstream,reader,standard,subject=subject)
    proof={"subject":subject,"target":target,"toolchain":toolchain,
           "leaves":leaves,
           "normal_dependencies_sha256":notices.digest(payload["notices/dependencies-"+label+".json"])}
    payload[subject_build_file(subject)]=notices.json_bytes(proof)
    return payload


def linked_leaves(subject, metadata, messages, stage, paths):
    root=metadata["resolve"]["root"]
    artifact={}
    for m in messages:
        if m.get("reason")!="compiler-artifact" or m.get("package_id")!=root or m["profile"]["test"]:
            continue
        need(Path(m["manifest_path"]).resolve(strict=True)==stage/"Cargo.toml",
             "compiler artifact does not match the selected root")
        for raw in m["filenames"]:
            p=Path(raw)
            if p.suffix.lower() not in (".dll",".so",".exe") or not p.is_file():
                continue
            artifact.setdefault(p.name,set()).add(notices.digest(p.read_bytes()))
    leaves={}
    for path in paths:
        path=Path(path).resolve(strict=True)
        name=path.name; digest=notices.digest(path.read_bytes())
        need(artifact.get(name)=={digest},"distribution leaf does not match the observed compiled artifact: "+name)
        name="RuneRenderStressRust.exe" if name=="RuneRenderStress.exe" else name
        need(name not in leaves,"repeated linked leaf: "+name)
        leaves[name]=digest
    expected=({"rune_bridge.dll","RuneRenderStressRust.exe"} if any(n.endswith(".dll") for n in leaves)
              else {"librune_bridge.so"}) if subject=="rune_bridge" else {WIN_NAMES[subject]}
    need(set(leaves)==expected,"wrong native distribution leaf set")
    return leaves


def collect_link(args):
    import tempfile
    import native_inventory
    import build_bridge_release as release
    stage=Path(args.stage).resolve(strict=True)
    metadata=json.loads(args.metadata.read_bytes())
    messages=[json.loads(line) for line in args.records.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    leaves=linked_leaves(args.subject,metadata,messages,stage,args.leaf)
    args.out.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="notice-inventory-",dir=args.out.parent) as tmp:
        tmp=Path(tmp)
        native_inventory.collect(metadata,messages,stage,args.upstream,release.PIN,args.target,tmp,
                                 subject=args.subject,project_root=args.project_root)
        inventory=(json.loads((tmp/"normal-dependencies.json").read_bytes()),
                   json.loads((tmp/"normal-dependencies-portable.json").read_bytes()))
    standard=rust_standard_notice_bytes(args.rust_std_notice) if args.rust_std_notice else toolchain_notice(args.toolchain)
    write_bundle(args.out,bundle_for_link(args.subject,args.target,args.toolchain,inventory,args.upstream,standard,leaves))


def collect_candidate(args):
    from package_private_sdk import read_native, require_native_freeze
    import verify_native_contract as abi
    receipt=args.receipt.resolve(strict=True)
    rec=json.loads(receipt.read_bytes())
    need(receipt.name=="candidate-complete.json" and "native_guard_receipt_sha256" in rec and
         notices.digest((receipt.parent/"candidate.json").read_bytes())==rec["native_guard_receipt_sha256"],
         "expected sealed native candidate")
    label=PLATFORM[rec["target"]]
    revision=subprocess.check_output(["git","-C",str(ROOT),"rev-parse","HEAD"],text=True).strip()
    require_native_freeze(rec["source"],revision)
    lib=Path(rec["leaves"]["rune_bridge"]["path"])
    _,stamp=abi.contract()
    _,proof,inventory,_=read_native(label,lib,receipt,stamp.hex())
    leaves={}
    for name,row in rec["leaves"].items():
        path=Path(row["path"])
        actual=notices.digest(path.read_bytes())
        need(actual==row["sha256"],"candidate leaf changed")
        leaf_name="RuneRenderStressRust.exe" if name=="RuneRenderStress" else path.name
        leaves[leaf_name]=actual
    # Candidate validation checks the current input manifest in each retail
    # builder before this function. Do not accept unstamped subject binaries.
    need(proof["sha256"]==leaves[lib.name],"candidate ABI hash mismatch")
    toolchain=rec["toolchain"]
    if args.toolchain:
        need(args.toolchain==toolchain or args.toolchain+"-"+rec["target"]==toolchain,"different Rust toolchain")
    standard=rust_standard_notice_bytes(args.rust_std_notice) if args.rust_std_notice else toolchain_notice(toolchain)
    write_bundle(args.out,bundle_for_link("rune_bridge",rec["target"],toolchain,inventory,args.upstream,standard,leaves))


def linked_retail_subjects(out):
    by_name={"rune_bridge.dll":"rune_bridge","librune_bridge.so":"rune_bridge","RuneRenderStressRust.exe":"rune_bridge"}
    by_name.update({name:subject for subject,name in WIN_NAMES.items()})
    return {name:subject for name,subject in by_name.items() if (out/name).is_file()}


def runtime_notices(out, compiler_version, lcl_version):
    linux_pascal={name for name in PASCAL_RETAIL if not name.endswith(".exe")}
    if not any((out/name).is_file() for name in linux_pascal):
        need(not compiler_version and not lcl_version,"Pascal runtime evidence is not applicable")
        return {}
    with_lcl=any((out/name).is_file() for name in ("RuneHybridLcl","RuneProjectionLcl"))
    need(compiler_version and bool(lcl_version)==with_lcl,"explicit FPC/Lazarus version evidence is required for installed Pascal demos")
    reader=repo_reader()
    paths={name:reader("licenses/"+name) for name in notices.PASCAL_RUNTIME_SOURCE_FILES}
    return notices.fpc_runtime_notices(paths,compiler_version=compiler_version,lcl_version=lcl_version)


def build_retail_payload(out, bundles, *, compiler_version=None, lcl_version=None):
    # Preserve each verified subject index/target inventory. An aggregate index
    # includes the subject on each row instead of erasing feature distinctions.
    payload=legal_files(repo_reader()); rows=[]; builds={}; subjects=set()
    expected=linked_retail_subjects(out)
    claimed={}
    for directory in bundles:
        data=read_bundle(directory)
        proof_names=[p for p in data if p.startswith("notices/BUILD-") and p.endswith(".json")]
        need(len(proof_names)==1,"one native build per receipt bundle required")
        proof=json.loads(data[proof_names[0]]); subject=proof["subject"]
        need(subject not in subjects and proof_names[0]==subject_build_file(subject),"duplicate or invalid native notice subject")
        subjects.add(subject)
        label=PLATFORM[proof["target"]]
        inv="notices/dependencies-"+label+".json"
        need(notices.digest(data[inv])==proof["normal_dependencies_sha256"],"native dependency notice inventory mismatch")
        index=json.loads(data.pop("notices/COMPONENTS.json"))
        seen={}
        for name,sha in proof["leaves"].items():
            if name not in expected and name=="RuneRenderStressRust.exe" and subject=="rune_bridge":
                continue
            need(expected.get(name)==subject and name not in claimed and
                 notices.digest((out/name).read_bytes())==sha,"retail leaf changed or missing: "+name)
            claimed[name]=subject; seen[name]=sha
        need(seen,"notice receipt is not for any present retail leaf")
        proof={**proof,"leaves":seen}
        data[proof_names[0]]=notices.json_bytes(proof)
        data["notices/components-"+subject+".json"]=notices.json_bytes(index)
        if subject!="rune_bridge":
            data["notices/dependencies-"+label+"-"+subject+".json"]=data.pop(inv)
        for key,value in data.items():
            need(key not in payload or payload[key]==value,"inconsistent shared notice bytes: "+key)
            payload[key]=value
        rows.extend(dict(r,subject=subject) for r in index["components"])
        builds[subject]=proof
    need(expected==claimed,"missing notice receipt for a shipped native leaf: "+repr(sorted(set(expected)-set(claimed))))
    # The Pascal SDK and converter use the independently attributed Unicode
    # table. The standalone Rune EXEs do not use that Pascal source.
    reader=repo_reader()
    paths={name:reader("licenses/"+name) for name in notices.NOTICE_SOURCE_FILES}
    if any((out/name).is_file() for name in PASCAL_DATA_USERS):
        payload.update(notices.pascal_special_casing_notices(paths))
    if (out/"Inter-Regular.ttf").is_file():
        need(notices.digest((out/"Inter-Regular.ttf").read_bytes())==INTER_FONT_SHA,"retail Inter font differs from pinned Rune source")
        payload["notices/Inter-OFL.txt"]=notices.reviewed_source(paths,"Inter-OFL.txt")
        payload["notices/INTER-FONT.json"]=notices.json_bytes({"source":"Pinned Rune Inter-Regular.ttf",
            "file":"Inter-Regular.ttf","file_sha256":notices.digest((out/"Inter-Regular.ttf").read_bytes()),
            "license":"SIL Open Font License 1.1","notice":"notices/Inter-OFL.txt"})
    payload.update(runtime_notices(out,compiler_version,lcl_version))
    payload["notices/COMPONENTS.json"]=notices.json_bytes({"scope":"Per-subject actual target-specific normal dependency closures; not every system dependency is embedded or supplied.",
                            "builds":builds,"components":sorted(rows,key=lambda x:(x["subject"],x["name"],x["version"]))})
    payload["notices/RETAIL.json"]=notices.json_bytes({
        "license_scope":packaged_legal_metadata(payload,owned_binary_portions=sorted(
            p.name for p in out.iterdir() if p.is_file() and (p.name in expected or p.name in PASCAL_RETAIL))),
        "native_builds":builds, "notice_files":{name:notices.digest(value) for name,value in sorted(payload.items())}})
    validate_bundle(payload,native=bool(expected))
    return payload


def validate_retail_data_notices(out,payload):
    """Mandatory notices for actual Pascal converter use and separately shipped fonts."""
    if any((out/name).is_file() for name in PASCAL_DATA_USERS):
        name="Unicode-15-SpecialCasing.txt"; key="notices/"+name
        need(key in payload and "notices/PASCAL-DATA.json" in payload,"Pascal Unicode data license missing")
        expected=notices.pascal_special_casing_notices({name:payload[key]})
        need(all(payload.get(p)==v for p,v in expected.items()),"Pascal Unicode data notice or source attribution differs")
    present=(out/"Inter-Regular.ttf").is_file()
    if present:
        need("notices/INTER-FONT.json" in payload and "notices/Inter-OFL.txt" in payload,"Inter notice evidence missing")
        font=json.loads(payload["notices/INTER-FONT.json"])
        need(font.get("file")=="Inter-Regular.ttf" and font.get("notice")=="notices/Inter-OFL.txt" and
             notices.digest(payload["notices/Inter-OFL.txt"])==notices.NOTICE_DIGESTS["Inter-OFL.txt"] and
             notices.digest((out/"Inter-Regular.ttf").read_bytes())==font.get("file_sha256")==INTER_FONT_SHA,
             "retail Inter font or original OFL differs")
    else:
        need("notices/INTER-FONT.json" not in payload,"separate Inter font receipt has no font")


def verify_retail(out, *, allow_pascal_changes=False):
    out=Path(out).resolve(strict=True)
    receipt=json.loads((out/"notices/RETAIL.json").read_bytes())
    table=receipt["notice_files"]
    payload={}
    for key,sha in table.items():
        path=out/clean_member(key)
        need(path.is_file() and not path.is_symlink() and notices.digest(path.read_bytes())==sha,
             "retail notice missing or altered: "+key)
        payload[key]=path.read_bytes()
    validate_bundle(payload,native=bool(receipt["native_builds"]))
    claimed={}
    for subject,proof in receipt["native_builds"].items():
        need(subject in SUBJECTS and proof["subject"]==subject and proof["leaves"],"invalid retail native subject")
        for name,sha in proof["leaves"].items():
            need(name not in claimed and (out/name).is_file() and notices.digest((out/name).read_bytes())==sha,
                 "missing or altered retail native leaf: "+name)
            claimed[name]=subject
    expected=linked_retail_subjects(out)
    need(claimed==expected,"retail native notice receipt mismatch")
    license_scope=packaged_legal_metadata(payload,owned_binary_portions=sorted(
        p.name for p in out.iterdir() if p.is_file() and (p.name in expected or p.name in PASCAL_RETAIL)))
    recorded=receipt["license_scope"]
    if allow_pascal_changes:
        old=recorded["binaries_containing_owned_code"]
        need(all(name in expected or name in PASCAL_RETAIL for name in old) and set(expected)<=set(old),
             "invalid earlier retail own-code portion list")
        license_scope["binaries_containing_owned_code"]=old
    need(recorded==license_scope,"retail own-code portion scope differs")
    index_rows=[]
    for subject,proof in receipt["native_builds"].items():
        index_path="notices/components-"+subject+".json"
        index=json.loads(payload[index_path])
        index_rows.extend(dict(r,subject=subject) for r in index["components"])
        related={ref for row in index["components"] for ref in row["notices"].values()}
        # Exclude another subject's content-addressed texts from this check.
        slice_={k:v for k,v in payload.items() if not k.startswith("notices/text/") or k in related}
        slice_["notices/COMPONENTS.json"]=payload[index_path]
        notices.validate_notice_bundle(slice_,subject=subject)
        label=PLATFORM[proof["target"]]
        suffix="" if subject=="rune_bridge" else "-"+subject
        validate_inventory(slice_,label,subject,suffix=suffix)
        key="notices/dependencies-"+label+suffix+".json"
        need(notices.digest(payload[key])==proof["normal_dependencies_sha256"],"retail dependency inventory differs: "+subject)
    aggregate=json.loads(payload["notices/COMPONENTS.json"])
    need(aggregate["builds"]==receipt["native_builds"] and
         aggregate["components"]==sorted(index_rows,key=lambda x:(x["subject"],x["name"],x["version"])),
         "aggregate retail component scope differs from exact subject evidence")
    validate_retail_data_notices(out,payload)
    linux_pascal={name for name in PASCAL_RETAIL if not name.endswith(".exe")}
    has_pascal=any((out/name).is_file() for name in linux_pascal)
    runtime_key="notices/PASCAL-RUNTIME.json"
    previous_has_pascal=any(name in linux_pascal for name in receipt["license_scope"]["binaries_containing_owned_code"])
    if has_pascal and (not allow_pascal_changes or previous_has_pascal):
        need(runtime_key in payload,"FPC runtime notice evidence missing")
    if runtime_key in payload:
        info=json.loads(payload[runtime_key])
        lcl=any((out/name).is_file() for name in ("RuneHybridLcl","RuneProjectionLcl"))
        need((has_pascal and lcl==bool(info["lcl_version"])) or allow_pascal_changes,
             "retail LCL runtime evidence does not match installed programs")
        notices.validate_fpc_runtime_notices(payload,compiler_version=info["compiler_version"],lcl_version=info["lcl_version"])
    else:
        need(not any("notices/"+name in payload for name in notices.PASCAL_RUNTIME_SOURCE_FILES),
             "unindexed Pascal runtime notice")
    # Only managed notice leaves belong in the recursive manifest.
    actual={p.relative_to(out).as_posix() for p in (out/"notices").rglob("*") if p.is_file()}
    need(actual=={k for k in table if k.startswith("notices/")}|{"notices/RETAIL.json"},
         "unrecognized or stale retail notice material")
    return sorted(set(table)|{"notices/RETAIL.json"})


def install_retail(args):
    import os
    import shutil
    import tempfile
    out=args.out.resolve(strict=True)
    if getattr(args,"reuse_existing",False):
        need(not args.bundle,"existing native receipt cannot be mixed with new subject receipts")
        verify_retail(out,allow_pascal_changes=True)
        receipt=json.loads((out/"notices/RETAIL.json").read_bytes())
        payload={name:(out/name).read_bytes() for name in receipt["notice_files"]}
        expected=linked_retail_subjects(out)
        receipt["license_scope"]=packaged_legal_metadata(payload,owned_binary_portions=sorted(
            p.name for p in out.iterdir() if p.is_file() and (p.name in expected or p.name in PASCAL_RETAIL)))
        if getattr(args,"compiler_version",None):
            for name in notices.PASCAL_RUNTIME_SOURCE_FILES:
                payload.pop("notices/"+name,None)
            payload.pop("notices/PASCAL-RUNTIME.json",None)
            payload.update(runtime_notices(out,args.compiler_version,getattr(args,"lcl_version",None)))
            receipt["notice_files"]={name:notices.digest(value) for name,value in sorted(payload.items())}
        payload["notices/RETAIL.json"]=notices.json_bytes(receipt)
    else:
        payload=build_retail_payload(out,args.bundle,compiler_version=getattr(args,"compiler_version",None),lcl_version=getattr(args,"lcl_version",None))
    current=out/"notices/RETAIL.json"
    old={}
    prior_dir=out/"notices"
    # Check every existing directory entry as well, including dangling links.
    for path in [prior_dir,*prior_dir.rglob("*")]:
        attrs=getattr(path.lstat(),"st_file_attributes",0) if path.exists() or path.is_symlink() else 0
        need(not path.is_symlink() and not (attrs&0x400),"redirected retail notice entry")
    if current.is_file():
        old=json.loads(current.read_bytes())["notice_files"]
        for key,sha in old.items():
            need(key in notices.PROJECT_LICENSE_FILES or key.startswith("notices/"),"previous notice manifest has invalid member")
            p=out/clean_member(key)
            need(p.is_file() and not p.is_symlink() and notices.digest(p.read_bytes())==sha,
                 "previous notice payload was changed: "+key)
    for name in payload:
        dest=out/clean_member(name)
        need(not dest.is_symlink() and all(not p.is_symlink() for p in dest.parents if p.is_relative_to(out)),
             "redirected retail notice path: "+name)
        if dest.exists() and name not in old and name!="notices/RETAIL.json":
            need(dest.is_file() and dest.read_bytes()==payload[name],"retail notice conflicts with unmanaged file: "+name)
    unknown={p.relative_to(out).as_posix() for p in prior_dir.rglob("*") if p.is_file()}-set(old)-set(payload)
    need(not unknown,"unmanaged notice files in retail output")
    # Prepare the complete replacement in a fresh sibling on the same volume.
    # Roll back every renamed item if a write, rename or final verification fails.
    # A rollback failure retains the backup directory for explicit recovery.
    scratch=Path(tempfile.mkdtemp(prefix="rune-notice-install-",dir=out.parent))
    fresh=scratch/"fresh"; backup=scratch/"backup"; backup.mkdir()
    promoted=[]; saved=[]
    keep=False
    try:
        for name,data in payload.items():
            dest=fresh/clean_member(name);dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(data)
            need(dest.read_bytes()==data,"stage notice write differs: "+name)
        for name in (*notices.PROJECT_LICENSE_FILES,"notices"):
            dest=out/name
            if dest.exists():
                os.replace(dest,backup/name)
                saved.append(name)
            os.replace(fresh/name,dest)
            promoted.append(name)
        paths=verify_retail(out)
    except BaseException:
        try:
            for name in reversed(promoted):
                os.replace(out/name,fresh/name)
            for name in reversed(saved):
                os.replace(backup/name,out/name)
        except BaseException:
            keep=True
            print("Notice installation rollback needs recovery from "+str(scratch),file=__import__("sys").stderr)
            raise
        raise
    finally:
        if not keep:
            shutil.rmtree(scratch)
    for name in paths:
        print(name)


def verify_platform_archive(path, *, expected_binary_sha=None):
    """Read each member from a standalone archive, require canonical names/hashes and
    compare the included build receipt with the exact native leaf. No extraction to
    arbitrary filesystem paths.
    """
    import zipfile
    import tarfile
    import stat
    path=Path(path); items={}; total=0
    def add(name, size, data):
        nonlocal total
        total+=size
        need(len(items)<1024 and total<=280*1024*1024,"native archive size budget exceeded")
        clean_member(name)
        need(name not in items and 0<=size<=150*1024*1024 and len(data)==size,"invalid native archive member")
        items[name]=data
    if path.suffix==".zip":
        with zipfile.ZipFile(path) as z:
            for info in z.infolist():
                need(not info.is_dir() and stat.S_IFMT(info.external_attr>>16)==stat.S_IFREG,
                     "unexpected native ZIP entry")
                need(info.file_size<=150*1024*1024,"oversized native ZIP entry")
                add(info.filename,info.file_size,z.read(info))
    else:
        with tarfile.open(path,"r:gz") as t:
            for info in t:
                need(info.isfile() and info.size<=150*1024*1024,"unexpected native TAR entry")
                add(info.name,info.size,t.extractfile(info).read())
    need(list(items)==sorted(items) and len({n.casefold() for n in items})==len(items),"noncanonical archive ordering or duplicate name")
    checks=items.pop("SHA256SUMS.txt")
    need(checks==checksum_map(items),"native archive checksum inventory differs")
    metadata=json.loads(items["build-metadata.json"]); label=PLATFORM[metadata["target"]]
    leaf="rune_bridge.dll" if label=="win64" else "librune_bridge.so"
    need(notices.digest(items[leaf])==metadata["binary_sha256"] and
         expected_binary_sha in (None,metadata["binary_sha256"]),"native archive does not identify the expected linked library")
    needs=items["notices/dependencies-"+label+".json"]
    need(notices.digest(needs)==metadata["normal_dependencies_sha256"],"native dependency inventory mismatch")
    validate_bundle(items,label=label)
    notices.validate_notice_bundle(items,subject="rune_bridge")
    index=json.loads(items["notices/COMPONENTS.json"])
    need(set(index["targets"])=={label},"archive target notice inventory differs")
    validate_inventory(items,label,"rune_bridge")
    refs={ref for row in index["components"] for ref in row["notices"].values()}
    named=set(index["additional_notices"])
    expected=set(notices.PROJECT_LICENSE_FILES)|{leaf,"build-metadata.json","notices/COMPONENTS.json",
        "notices/dependencies-"+label+".json","notices/Rust-Standard-Library.html"}|refs|named
    need(set(items)==expected,"unexpected native archive member")
    need(metadata["licensing"]==packaged_legal_metadata(items,owned_binary_portions=[leaf]),"native license metadata differs")
    return metadata


def main():
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    subs=parser.add_subparsers(dest="action",required=True)
    a=subs.add_parser("collect")
    for arg in ("stage","upstream","metadata","records","out"):
        a.add_argument("--"+arg,type=Path,required=True)
    a.add_argument("--project-root",type=Path)
    a.add_argument("--target",choices=PLATFORM,required=True)
    a.add_argument("--toolchain",required=True)
    a.add_argument("--subject",choices=SUBJECTS,required=True)
    a.add_argument("--leaf",type=Path,action="append",required=True)
    a.add_argument("--rust-std-notice",type=Path)
    a.set_defaults(func=collect_link)
    a=subs.add_parser("candidate")
    for arg in ("receipt","upstream","out"):
        a.add_argument("--"+arg,type=Path,required=True)
    a.add_argument("--toolchain")
    a.add_argument("--rust-std-notice",type=Path)
    a.set_defaults(func=collect_candidate)
    a=subs.add_parser("retail")
    a.add_argument("--out",type=Path,required=True)
    a.add_argument("--bundle",type=Path,action="append",default=[])
    a.add_argument("--reuse-existing",action="store_true")
    a.add_argument("--compiler-version")
    a.add_argument("--lcl-version")
    a.set_defaults(func=install_retail)
    a=subs.add_parser("verify-platform")
    a.add_argument("archive",type=Path)
    a.set_defaults(func=lambda args: print(json.dumps(verify_platform_archive(args.archive),sort_keys=True)))
    a=subs.add_parser("verify-retail")
    a.add_argument("--out",type=Path,required=True)
    a.set_defaults(func=lambda args:print("\n".join(verify_retail(args.out))))
    args=parser.parse_args()
    args.func(args)


if __name__=="__main__":
    main()
