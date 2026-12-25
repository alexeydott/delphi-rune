#!/usr/bin/env python3
"""Build/check the matched private x64 SDK candidate in a fresh stage, sharing dependencies only."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib

import build_bridge_release as release
import build_fpc_native as fpc
import cargo_win64_artifacts as witness
import native_inventory as inventory
import native_release_paths as native_paths
import verify_native_contract as sdk
import rune_date_patch_cache as date_cache

ROOT = release.ROOT
FMX = "1dc49f1c676e9291306d8f67e2ad5cea88e64e22a3e30c54c7c410d065c4006d"


def checked(args, *, cwd=None, env=None):
    return subprocess.check_output(args,cwd=cwd,env=env,text=True,encoding="utf-8").strip()


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def repo_git():
    # A Windows-created worktree imported into WSL has a drive-letter gitdir;
    # Git itself must be shown its local spelling. Don't alter the index.
    dot=ROOT/".git"
    if os.name!="nt" and dot.is_file():
        value=dot.read_text("utf-8").strip().removeprefix("gitdir: ")
        if re.match(r"^[A-Za-z]:[\\/]",value):
            gd=checked(["wslpath","-u",value])
            return ["git","--no-optional-locks","-c","core.filemode=false","--git-dir",gd,"--work-tree",str(ROOT)]
    return ["git","--no-optional-locks","-C",str(ROOT)]


def checked_test_leaf(m, name, package, manifest, features, final, shared, target):
    """Match the actual harness, not a regular rlib or a similarly named cached binary."""
    t=m["target"]; kinds=["lib"] if name=="rune_frame_meter" else ["cdylib","rlib"]
    checks={
        "package":m.get("package_id")==package,
        "manifest":Path(m["manifest_path"]).resolve(strict=True)==manifest,
        "source":Path(t["src_path"]).resolve(strict=True)==manifest.parent/"src/lib.rs",
        "target":t["name"]==name and sorted(t["kind"])==sorted(kinds) and sorted(t["crate_types"])==sorted(kinds),
        "test-profile":m["profile"]["test"] is True,
        "features":set(m["features"])==features,
        "fresh":m.get("fresh") is False,
        "executable":bool(m.get("executable")),
    }
    bad=[k for k,ok in checks.items() if not ok]
    require(not bad, f"Unverified {name} Cargo harness ({', '.join(bad)}): {json.dumps(m)}")
    exe=Path(m["executable"])
    require(exe==exe.resolve(strict=True) and exe.is_file() and
            exe.parent in (final/target/"release/deps",shared/target/"release/deps") and
            re.fullmatch(re.escape(name)+r"-[0-9a-f]{16}"+(r"\.exe" if os.name=="nt" else ""),exe.name) and
            sum(Path(f)==exe for f in m["filenames"])==1, f"Unexpected {name} harness: {exe}")
    return exe


def allowed_meter_clean_path(path,shared,final,target):
    # Check every path Cargo reports. A dependency, a retail leaf, another
    # package or a broader directory must never slip through a clean command.
    p=Path(path)
    if not p.is_absolute() or p!=p.resolve() or ".." in p.parts: return False
    for cache in (shared,final):
        base=cache/target/"release"
        if not p.is_relative_to(base): continue
        parts=p.relative_to(base).parts
        if len(parts) in (2,3) and parts[0]==".fingerprint":
            return re.fullmatch(r"rune-frame-meter-[0-9a-f]{16}",parts[1]) is not None
        if len(parts)==2 and parts[0]=="deps":
            return re.fullmatch(r"(?:lib)?rune_frame_meter-[0-9a-f]{16}(?:[.][A-Za-z0-9_.-]+)?",parts[1]) is not None
    return False


def clean_meter_test_inputs(cargo,stage,shared,final,meter_pkg,env,target,attempt):
    """Use Cargo's locked, package-scoped cleaner, never remove a cache directory ourselves."""
    require(Path(env["CARGO_BUILD_BUILD_DIR"]).resolve(strict=True)==shared and
            shared==shared.resolve(strict=True) and shared not in (Path(shared.anchor),Path.home()) and
            final.is_relative_to(attempt) and not final.exists(),"Unexpected helper cache or final directory")
    manifest=stage/"Cargo.toml"
    # Cargo clean scopes by *name*, even if given a URL/version. Resolve the name
    # unambiguously to our staged package before asking Cargo to clean that name.
    name="rune-frame-meter"
    package=checked([*cargo,"pkgid","--offline","--locked","--manifest-path",str(manifest),"-p",name],
                    cwd=stage,env=env)
    require(package==meter_pkg,"The scoped clean would target a different package")
    cmd=[*cargo,"clean","--manifest-path",str(manifest),"-p",name,"--release","--target",target,
         "--target-dir",str(final),"--locked","--offline"]
    preview=subprocess.run([*cmd,"--dry-run","--verbose"],cwd=stage,env=env,capture_output=True,
                           encoding="utf-8",check=True)
    (attempt/"meter-clean-preview.log").write_text(preview.stdout+preview.stderr,"utf-8")
    for line in preview.stdout.splitlines():
        require(allowed_meter_clean_path(line,shared,final,target),"Out-of-scope package clean: "+line)
    with (attempt/"meter-clean.log").open("x",encoding="utf-8") as log:
        subprocess.run(cmd,cwd=stage,env=env,stdout=log,stderr=subprocess.STDOUT,check=True)


def run_test_binaries(cargo, options, stage, shared, pkg, meter_pkg, env, target, out):
    attempt=Path(tempfile.mkdtemp(prefix="test-proof-",dir=out))
    final=attempt/"test-final"
    cmd=[*cargo,"test","--lib","--no-run","-p","rune_bridge","-p","rune-frame-meter",*options,"--target-dir",str(final),"--message-format=json"]
    complete=False; scripts=[]; harnesses={pkg:[],meter_pkg:[]}
    # When staged sources live under the shared build-dir, Cargo dep-info can
    # point at the previous stage. Touching this stage's identically named Rust
    # file is then insufficient. Clean only the selected helper's release cache
    # before one feature-unified test build. The frozen retail leaves stay outside this scoped clean.
    clean_meter_test_inputs(cargo,stage,shared,final,meter_pkg,env,target,attempt)
    os.utime(stage/"build.rs",None)
    env=dict(env,RUNE_BRIDGE_BUILD_INPUT_ID=hashlib.sha256(
        (env["RUNE_BRIDGE_BUILD_INPUT_ID"]+" tests "+attempt.name).encode()).hexdigest())
    with (attempt/"compiler.log").open("x",encoding="utf-8") as compiler, \
         (attempt/"issues.log").open("x",encoding="utf-8") as issues, \
         (attempt/"selected-artifacts.jsonl").open("x",encoding="utf-8") as records, \
         subprocess.Popen(cmd,cwd=stage,env=env,stdout=subprocess.PIPE,stderr=compiler,text=True,encoding="utf-8") as process:
        assert process.stdout is not None
        for line in process.stdout:
            m=json.loads(line); reason=m["reason"]; ident=m.get("package_id")
            if reason=="build-finished": complete=m["success"] is True
            if ident not in harnesses: continue
            if reason=="compiler-message":
                issues.write(m["message"].get("rendered") or str(m["message"]))
            elif reason=="build-script-executed" and ident==pkg:
                scripts.append(m)
            elif reason=="compiler-artifact" and m["profile"]["test"]:
                records.write(line); records.flush(); harnesses[ident].append(m)
        rc=process.wait()
    require(rc==0 and complete and len(scripts)==1 and all(len(v)==1 for v in harnesses.values()),
            f"Cargo did not finish one root and one meter test harness; see {attempt}")
    witness.checked_script(scripts[0],shared,env["RUNE_BRIDGE_BUILD_INPUT_ID"])
    leaf=checked_test_leaf(harnesses[pkg][0],"rune_bridge",pkg,stage/"Cargo.toml",witness.FEATURES,final,shared,target)
    meter=checked_test_leaf(harnesses[meter_pkg][0],"rune_frame_meter",meter_pkg,
                            stage/"crates/rune-frame-meter/Cargo.toml",set(),final,shared,target)
    dest=out/("verified-tests.exe" if os.name=="nt" else "verified-tests")
    meter_dest=out/("verified-meter-tests.exe" if os.name=="nt" else "verified-meter-tests")
    sha=witness.freeze(leaf,dest); meter_sha=witness.freeze(meter,meter_dest)
    if os.name!="nt":
        dest.chmod(0o755)
        meter_dest.chmod(0o755)
    return dest,sha,meter_dest,meter_sha


def suite(cmd,env,log):
    with log.open("w",encoding="utf-8") as f:
        result=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,env=env)
    text=log.read_text("utf-8",errors="replace")
    matches=re.findall(r"^test result: ok\. [1-9]\d* passed; 0 failed;.*$",text,re.M)
    require(result.returncode==0 and len(matches)==1,f"Test failed: {log}\n{text[-1000:]}")
    return matches[0]


def native_source_manifest(stage,config):
    files=[p for p in stage.rglob("*") if p.is_file() and p!=config]
    pairs=sorted((p.relative_to(stage).as_posix(),inventory.sha(p)) for p in files)
    for name,value in pairs:
        require(inventory.sha(ROOT/name)==value,"Staged source mismatch "+name)
    return dict(pairs),hashlib.sha256(json.dumps(pairs,separators=(",",":")).encode()).hexdigest()


def resume_source_inventory(stage, sources, reference_cfg):
    # Compile only the canonical project files, never a modified or injected
    # Cargo input. Exclude only the builder's *known* top-level output names.
    allowed_outputs={"release-artifacts.jsonl"}
    if os.name=="nt": allowed_outputs.update(("verified-native","cargo-finals"))
    observed=set()
    for entry in stage.iterdir():
        if entry.name in allowed_outputs: continue
        paths=[entry]
        if entry.is_dir():
            paths.extend(entry.rglob("*"))
        for path in paths:
            require(path==path.resolve(strict=True),"Redirected stage entry: "+str(path))
            if path.is_file(): observed.add(path.relative_to(stage).as_posix())
    expected=set(sources)|{"rune-patch.toml"}
    require(observed==expected,"Staged input closure changed: "+repr(sorted(expected^observed)))
    for name,value in sources.items():
        # Cargo normalized references to the local Rune tree when it ran locked
        # metadata on the frozen stage. Compare exact canonicalized bytes below.
        if name!="Cargo.lock": require(inventory.sha(stage/name)==value,"Changed frozen source: "+name)
    require((stage/"rune-patch.toml").read_bytes()==reference_cfg.read_bytes(),"Changed Cargo patch configuration")


def verified_resume_leaves(frozen,out,stage,roots):
    target_files=({"rune_bridge":stage/"verified-native/rune_bridge.dll",
                   "RuneRenderStress":stage/"verified-native/RuneRenderStress.exe"} if os.name=="nt" else
                  {"rune_bridge":out/"verified-native/librune_bridge.so"})
    leaves=frozen["leaves"]; privacy={}
    require(isinstance(leaves,dict) and set(leaves)==set(target_files),"Unexpected frozen release targets")
    for name,path in target_files.items():
        require(path.resolve(strict=True)==path and Path(leaves[name]["path"])==path and path.is_file() and
                inventory.sha(path)==leaves[name]["sha256"],"Frozen native leaf changed: "+name)
        privacy[name]=native_paths.verify_binary(path,roots)
    return leaves,privacy


# build_bridge_release imports the shared notice code; the seal imports the same
# verifier and build graph. Pin these producer modules alongside the compiler
# inputs. Legal texts are separately verified against the package source by
# distribution_notices.repo_reader (they are not linked native inputs).
LICENSE_AWARE_PRODUCER_SCRIPTS = (
    "ci/distribution_notices.py", "ci/sdk_notices.py", "ci/seal_native_receipt.py",
)
NATIVE_INPUT_SPEC = ("Cargo.toml", "Cargo.lock", "build.rs", ".cargo/config.toml", "src",
                  "sdk/rune_bridge_contract.json", "tools/generate_sdk_contract.py",
                  "include/rune_bridge_contract.h", "include/rune_bridge_exports.inc",
                  "delphi/RuneSdkContract.inc", "examples/pascal/RuneGuiDemo/assets/alpine.png",
                  "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4", "examples/rust/render-stress/main.rs",
                  "crates/rune-frame-meter/Cargo.toml", "crates/rune-frame-meter/src", "benchmarks/rune-compare/*.patch",
                  "ci/verify_native_contract.py", "ci/verify_private_candidate.py",
                  "ci/native_inventory.py", "ci/native_release_paths.py", "ci/build_bridge_release.py",
                  *LICENSE_AWARE_PRODUCER_SCRIPTS,
                  "ci/build_fpc_native.py", "ci/rune_date_patch_cache.py", "ci/cargo_win64_artifacts.py", "ci/verify_bridge_win64.ps1",
                  "build-win64-common.ps1", "tests/acceptance/check_exports_win64.ps1",
                  "tests/acceptance/check_runtime_win64.ps1")


def require_pinned_input_paths(pin, input_spec=NATIVE_INPUT_SPEC, *, allow_changed_verifier=False):
    status=checked([*repo_git(),"status","--porcelain","--untracked-files=all","--",*input_spec],cwd=ROOT)
    # A test-verifier repair may resume an older native pin. All other inputs
    # remain exactly pinned, and even that repair must be committed and clean.
    pinned=[n for n in input_spec if not allow_changed_verifier or n!="ci/verify_private_candidate.py"]
    changed=checked([*repo_git(),"diff","--name-only",pin,"--",*pinned],cwd=ROOT)
    require(not changed,"Native input differs from the requested commit:\n"+changed)
    require(not status,"Native sources or their verification tools differ from the pin:\n"+status)


def build(target,shared,upstream,pin,oracle,resume=None,frozen_sha=None,verify_only=False):
    upstream=date_cache.ordinary_path(upstream)
    caches=[shared, shared.parent, ROOT/"target", ROOT/"target/linux"]
    if os.environ.get("RUNE_LINUX_CACHE"):
        caches.append(Path(os.environ["RUNE_LINUX_CACHE"]))
    with date_cache.owned_read_lease(upstream,caches):
        return _build_unleased(target,shared,upstream,pin,oracle,resume,frozen_sha,verify_only)


def _build_unleased(target,shared,upstream,pin,oracle,resume=None,frozen_sha=None,verify_only=False):
    require((resume is None)==(frozen_sha is None) and (not verify_only or resume is not None),
            "Use --resume-frozen and its independently recorded --frozen-sha256 together")
    shared=shared.resolve(strict=True);upstream=upstream.resolve(strict=True);oracle=oracle.resolve(strict=True)
    require(target==(witness.TARGET if os.name=="nt" else fpc.TARGET),"Must build on the named x64 host")
    require(re.fullmatch(r"[a-f0-9]{40}",pin) and
            subprocess.run([*repo_git(),"merge-base","--is-ancestor",pin,"HEAD"]).returncode==0,
            "The required source pin is not a commit in this checkout")
    require(inventory.sha(oracle)==FMX,"Unknown FMX reference fixture")
    require_pinned_input_paths(pin, allow_changed_verifier=resume is not None)
    subprocess.run([sys.executable,"-B",str(ROOT/"tools/generate_sdk_contract.py"),"--check"],check=True,cwd=ROOT)
    parent=ROOT/"target";parent.mkdir(exist_ok=True)
    family="sdk-final-"+("windows-" if os.name=="nt" else "linux-")
    frozen=None
    if resume is None:
        out=Path(tempfile.mkdtemp(prefix=family,dir=parent))
        (parent/(family+"stage.txt")).write_text(str(out),"utf-8")
    else:
        require(resume.is_absolute() and resume==resume.resolve(strict=True) and resume.is_file() and
                resume.name=="frozen-native.json" and resume.parent.parent==parent and
                resume.parent.name.startswith(family),"Expected this checkout's original frozen native stage")
        require(re.fullmatch(r"[a-fA-F0-9]{64}",frozen_sha) and inventory.sha(resume)==frozen_sha.lower(),
                "Frozen native receipt differs from the independently recorded digest")
        out=resume.parent; frozen=json.loads(resume.read_bytes())
        require(frozen["source"]==pin and frozen["target"]==target,"The frozen receipt is for another native pin or target")
        forbidden=("candidate.json","candidate-complete.json","verified-tests","verified-tests.exe",
                   "verified-meter-tests","verified-meter-tests.exe")
        require(not any((out/n).exists() or (out/n).is_symlink() for n in forbidden),
                "Refusing to overwrite an existing complete or partially frozen test witness")
    print(f"Native {target} verified stage {out}, source {pin}",flush=True)
    # The receipt is never rewritten on resume. Recreate every pre-test record
    # in scratch and compare it to its original before compiling any test.
    with tempfile.TemporaryDirectory(prefix="native-audit-",dir=out) as d:
        return check_stage(target,shared,upstream,pin,oracle,out,Path(d),frozen,verify_only)


def check_stage(target,shared,upstream,pin,oracle,out,scratch,frozen,verify_only):
    evidence=scratch if frozen is not None else out
    with tempfile.TemporaryDirectory(prefix="upstream-proof-",dir=scratch) as d:
        fpc.verify_tree(upstream,Path(d))
    reference,reference_cfg=release.stage_bridge(evidence,upstream)
    sources,digest=native_source_manifest(reference,reference_cfg)
    if frozen is None:
        stage,cfg=reference,reference_cfg
    else:
        stage=out/"bridge";cfg=stage/"rune-patch.toml"
        require(stage==stage.resolve(strict=True) and digest==frozen["source_manifest_sha256"],
                "Current compiler inputs differ from the frozen source manifest")
        resume_source_inventory(stage,sources,reference_cfg)
    toolchain=tomllib.loads((ROOT/"Cargo.toml").read_text("utf-8"))["package"]["rust-version"]+"-"+target
    if os.name=="nt":cargo=["rustup","run",toolchain,"cargo","--config",str(cfg)]
    else:
        bin_dir=Path(os.environ["RUSTUP_HOME"])/"toolchains"/toolchain/"bin"
        os.environ["PATH"]=str(bin_dir)+os.pathsep+os.environ.get("PATH","")
        cargo=[str(bin_dir/"cargo"),"--config",str(cfg)]
    # All source paths in compiler output must be neutral on both platforms.
    env,roots=native_paths.release_environment(target,shared,upstream)
    env.update(CARGO_BUILD_BUILD_DIR=str(shared), CARGO_NET_OFFLINE="true")
    md=[*cargo,"metadata","--offline","--format-version","1","--filter-platform",target,"--features",release.FEATURES]
    checked(md,cwd=reference,env=env)
    if frozen is not None:
        require((reference/"Cargo.lock").read_bytes()==(stage/"Cargo.lock").read_bytes(),
                "Normalized frozen Cargo.lock differs from independently resolved staged inputs")
    require(release.registry_entries(ROOT/"Cargo.lock")==release.registry_entries(stage/"Cargo.lock"),"Registry/lock drift")
    metadata=json.loads(checked([*md,"--locked"],cwd=stage,env=env))
    inventory.write_json(evidence/"locked-metadata-local.json",metadata)
    engine=release.resolved_media(metadata,upstream); inventory.write_json(evidence/"media-resolution.json",engine)
    for name,value in release.PATCHES.items():
        require(inventory.sha(ROOT/"benchmarks/rune-compare"/name)==value,"Changed dependency patch "+name)
    pkg=metadata["resolve"]["root"]
    opts=["--locked","--offline","--release","--target",target,"--features",release.FEATURES]
    env["RUNE_BRIDGE_BUILD_INPUT_ID"]=witness.build_input_id(stage/"Cargo.toml",[*(stage/name for name in sources),cfg])
    if frozen is not None:
        leaves,privacy=verified_resume_leaves(frozen,out,stage,roots)
    elif os.name=="nt":
        linked=witness.build(stage/"Cargo.toml",shared,toolchain,cfg)
        leaves=linked["leaves"];privacy=linked["privacy"]
        checked(["pwsh","-NoProfile","-File",str(ROOT/"tests/acceptance/check_runtime_win64.ps1"),
                 "-Path",leaves["RuneRenderStress"]["path"]])
    else:
        lib=fpc.compile_leaf(cargo,opts,stage,shared,pkg,env)
        leaf=out/"verified-native"/lib.name;leaf.parent.mkdir()
        leaves={"rune_bridge":{"path":str(leaf),"sha256":witness.freeze(lib,leaf)}}
        privacy={"rune_bridge":native_paths.verify_binary(leaf,roots)}
    lib=Path(leaves["rune_bridge"]["path"])
    if os.name=="nt":
        report=evidence/"native-contract.json"
        subprocess.run(["pwsh","-NoProfile","-File",str(ROOT/"ci/verify_bridge_win64.ps1"),
                        "-Dll",str(lib),"-ContractReceipt",str(report)],check=True)
        proof=json.loads(report.read_bytes())
    else:
        proof=sdk.verify(lib,source_check=False);inventory.write_json(evidence/"native-contract.json",proof)
    require(proof["binary_sha256"]==leaves["rune_bridge"]["sha256"],"The ABI gate did not load the frozen leaf")
    messages=[json.loads(line) for line in (stage/"release-artifacts.jsonl").read_text("utf-8").splitlines()]
    normal=inventory.collect(metadata,messages,stage,upstream,release.PIN,target,evidence)
    dep=[m for m in messages if m["package_id"]==engine["package_id"] and "lib" in m["target"]["kind"] and not m["profile"]["test"]]
    require(len(dep)==1 and Path(dep[0]["manifest_path"]).resolve()==Path(engine["manifest"]).resolve(),"Missing the selected media dependency in the live link")
    engine_artifacts=[{"name":Path(f).name,"sha256":inventory.sha(f)} for f in dep[0]["filenames"] if Path(f).suffix in (".rlib",".rmeta")]
    require(any(a["name"].endswith(".rlib") for a in engine_artifacts),"Missing linked media rlib")
    inventory.write_json(evidence/"media-compiler.json",{"fresh":dep[0]["fresh"],"artifacts":engine_artifacts,"source_sha256":engine["source_sha256"]})
    candidate=dict(source=pin,source_manifest_sha256=digest,features=sorted(witness.FEATURES),
                   target=target,toolchain=toolchain,leaves=leaves,engine=engine,privacy=privacy,
                   sdk_contract_sha256=proof["abi_sha256"],app_exports=proof["app_exports"],
                   diagnostic_exports=proof["diagnostic_exports"],native_contract_sha256=inventory.sha(evidence/"native-contract.json"),**normal)
    if frozen is not None:
        require(candidate==frozen,"Current native pre-test evidence differs from the pinned frozen receipt")
        for name in ("native-contract.json","normal-dependencies.json","normal-dependencies-portable.json",
                     "media-resolution.json","media-compiler.json","locked-metadata-local.json"):
            require(inventory.sha(out/name)==inventory.sha(evidence/name),"Changed frozen evidence: "+name)
        if verify_only:
            print("Frozen native inputs, leaves and receipts independently reverified; no tests compiled.",flush=True)
            return out
    else:
        inventory.write_json(out/"frozen-native.json",candidate)
    print("Frozen "+target+": "+json.dumps({k:v["sha256"] for k,v in leaves.items()}),flush=True)
    meter_manifest=stage/"crates/rune-frame-meter/Cargo.toml"
    meter_ids=[p["id"] for p in metadata["packages"] if p["name"]=="rune-frame-meter"
               and p["source"] is None and Path(p["manifest_path"]).resolve()==meter_manifest]
    require(len(meter_ids)==1, "Missing or ambiguous private frame-meter package")
    testexe,test_sha,meter_exe,meter_sha=run_test_binaries(cargo,opts,stage,shared,pkg,meter_ids[0],env,target,out)
    prefix=[] if os.name=="nt" else ["xvfb-run","-a","-s","-screen 0 1280x900x24"]
    candidate.update(meter_test_sha256=meter_sha,
                     meter_suite=suite([*prefix,str(meter_exe),"--test-threads=1"],env,out/"meter-suite.log"),
                     test_sha256=test_sha,suite=suite([*prefix,str(testexe),"--test-threads=1"],env,out/"full.log"),
                     oracle=suite([*prefix,str(testexe),"real_delphi_fmx_layout_oracle","--ignored","--test-threads=1"],
                                  dict(env,RUNE_FMX_LAYOUT_ORACLE=str(oracle)),out/"oracle.log"),oracle_sha256=FMX)
    inventory.write_json(out/"candidate.json",candidate)
    print(candidate["suite"]);print(candidate["oracle"]);print("Receipt",inventory.sha(out/"candidate.json"),flush=True)
    return out


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target",required=True)
    parser.add_argument("--shared",type=Path,required=True)
    parser.add_argument("--upstream",type=Path,required=True)
    parser.add_argument("--pin",required=True)
    parser.add_argument("--oracle",type=Path,required=True)
    parser.add_argument("--resume-frozen",type=Path,help="Complete only the tests for this exact frozen-native.json")
    parser.add_argument("--frozen-sha256",help="Independently recorded SHA-256 of the original frozen-native.json")
    parser.add_argument("--verify-frozen-only",action="store_true",help="Perform resume preflight without compiling tests")
    a=parser.parse_args()
    build(a.target,a.shared,a.upstream,a.pin,a.oracle,a.resume_frozen,a.frozen_sha256,a.verify_frozen_only)
