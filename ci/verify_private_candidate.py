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


def run_test_binaries(cargo, options, stage, shared, pkg, meter_pkg, env, target, out):
    final=out/"test-final"
    cmd=[*cargo,"test","--lib","--no-run","-p","rune_bridge","-p","rune-frame-meter",*options,"--target-dir",str(final),"--message-format=json"]
    leaves=[]; meter_leaves=[]; complete=False;script=False
    os.utime(stage/"build.rs", None)
    with (out/"test-compiler.log").open("w",encoding="utf-8") as compiler, \
         (out/"test-issues.log").open("w",encoding="utf-8") as issues, \
         subprocess.Popen(cmd,cwd=stage,env=env,stdout=subprocess.PIPE,stderr=compiler,text=True,encoding="utf-8") as process:
        assert process.stdout is not None
        for line in process.stdout:
            m=json.loads(line)
            if m["reason"]=="build-finished": complete=m["success"] is True
            if m.get("package_id")==meter_pkg:
                if m["reason"]=="compiler-message":
                    issues.write(m["message"].get("rendered") or str(m["message"]))
                elif m["reason"]=="compiler-artifact" and m["profile"]["test"]:
                    helper=stage/"crates/rune-frame-meter"
                    require(m["target"]["name"]=="rune_frame_meter" and m["target"]["kind"]==["lib"]
                            and Path(m["manifest_path"]).resolve()==helper/"Cargo.toml"
                            and Path(m["target"]["src_path"]).resolve()==helper/"src/lib.rs"
                            and m["fresh"] is False, "Wrong private frame-meter test crate")
                    meter_leaves.append(Path(m["executable"]).resolve(strict=True))
                continue
            if m.get("package_id")!=pkg: continue
            if m["reason"]=="compiler-message":
                issues.write(m["message"].get("rendered") or str(m["message"]))
            elif m["reason"]=="build-script-executed":
                witness.checked_script(m,shared,env["RUNE_BRIDGE_BUILD_INPUT_ID"]);script=True
            elif m["reason"]=="compiler-artifact" and m["target"]["name"]=="rune_bridge" and m["profile"]["test"]:
                require(m["fresh"] is False and Path(m["manifest_path"]).resolve()==stage/"Cargo.toml"
                        and Path(m["target"]["src_path"]).resolve()==stage/"src/lib.rs"
                        and set(m["features"])==witness.FEATURES, "Wrong test crate")
                leaves.append(Path(m["executable"]).resolve(strict=True))
        rc=process.wait()
    require(rc==0 and complete and script and len(leaves)==1 and len(meter_leaves)==1, "Cargo failed the current root/meter test attestation")
    leaf=leaves[0]
    require(leaf.is_relative_to(final) or (leaf.parent==shared/target/"release/deps" and
            re.fullmatch(r"rune_bridge-[0-9a-f]{16}(?:\.exe)?", leaf.name)), "Unexpected root test artifact location")
    dest=out/("verified-tests.exe" if os.name=="nt" else "verified-tests")
    sha=witness.freeze(leaf,dest)
    meter=meter_leaves[0]
    require(meter.is_relative_to(final) or (meter.parent==shared/target/"release/deps" and
            re.fullmatch(r"rune_frame_meter-[0-9a-f]{16}(?:\.exe)?", meter.name)), "Unexpected meter test artifact location")
    meter_dest=out/("verified-meter-tests.exe" if os.name=="nt" else "verified-meter-tests")
    meter_sha=witness.freeze(meter,meter_dest)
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


def build(target,shared,upstream,pin,oracle):
    shared=shared.resolve(strict=True);upstream=upstream.resolve(strict=True);oracle=oracle.resolve(strict=True)
    require(target==(witness.TARGET if os.name=="nt" else fpc.TARGET),"Must build on the named x64 host")
    require(re.fullmatch(r"[a-f0-9]{40}",pin) and
            subprocess.run([*repo_git(),"merge-base","--is-ancestor",pin,"HEAD"]).returncode==0,
            "The required source pin is not a commit in this checkout")
    require(inventory.sha(oracle)==FMX,"Unknown FMX reference fixture")
    # Verify the whole native input closure and the code that verifies it. A
    # documentation or external-client test outside this list cannot change
    # the isolated compiler source, and need not stall independent verification.
    input_spec = ["Cargo.toml", "Cargo.lock", "build.rs", ".cargo/config.toml", "src",
                  "sdk/rune_bridge_contract.json", "tools/generate_sdk_contract.py",
                  "include/rune_bridge_contract.h", "include/rune_bridge_exports.inc",
                  "delphi/RuneSdkContract.inc", "examples/pascal/RuneGuiDemo/assets/alpine.png",
                  "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4", "examples/rust/render-stress/main.rs",
                  "crates/rune-frame-meter/Cargo.toml", "crates/rune-frame-meter/src", "benchmarks/rune-compare/*.patch",
                  "ci/verify_native_contract.py", "ci/verify_private_candidate.py",
                  "ci/native_inventory.py", "ci/native_release_paths.py", "ci/build_bridge_release.py",
                  "ci/build_fpc_native.py", "ci/cargo_win64_artifacts.py", "ci/verify_bridge_win64.ps1",
                  "build-win64-common.ps1", "tests/acceptance/check_exports_win64.ps1",
                  "tests/acceptance/check_runtime_win64.ps1"]
    status=checked([*repo_git(),"status","--porcelain","--untracked-files=all","--",*input_spec],cwd=ROOT)
    changed=checked([*repo_git(),"diff","--name-only",pin,"--",*input_spec],cwd=ROOT)
    require(not changed,"Native input differs from the requested commit:\n"+changed)
    require(not status,"Native sources or their verification tools differ from the pin:\n"+status)
    subprocess.run([sys.executable,"-B",str(ROOT/"tools/generate_sdk_contract.py"),"--check"],check=True,cwd=ROOT)
    parent=ROOT/"target";parent.mkdir(exist_ok=True)
    out=Path(tempfile.mkdtemp(prefix="sdk-final-"+("windows-" if os.name=="nt" else "linux-"),dir=parent))
    print(f"Native {target} verified stage {out}, source {pin}",flush=True)
    (parent/("sdk-final-windows-stage.txt" if os.name=="nt" else "sdk-final-linux-stage.txt")).write_text(str(out),"utf-8")
    if os.name!="nt":
        with tempfile.TemporaryDirectory(prefix="upstream-proof-",dir=out) as d:
            fpc.verify_tree(upstream,Path(d))
    stage,cfg=release.stage_bridge(out,upstream)
    source_files=[p for p in stage.rglob("*") if p.is_file() and p!=cfg]
    names=sorted((p.relative_to(stage).as_posix(),inventory.sha(p)) for p in source_files)
    for name,h in names:require(inventory.sha(ROOT/name)==h,"Staged source mismatch "+name)
    digest=hashlib.sha256(json.dumps(names,separators=(",",":")).encode()).hexdigest()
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
    checked(md,cwd=stage,env=env)
    require(release.registry_entries(ROOT/"Cargo.lock")==release.registry_entries(stage/"Cargo.lock"),"Registry/lock drift")
    metadata=json.loads(checked([*md,"--locked"],cwd=stage,env=env))
    inventory.write_json(out/"locked-metadata-local.json",metadata)
    engine=release.resolved_media(metadata,upstream); inventory.write_json(out/"media-resolution.json",engine)
    for name,value in release.PATCHES.items():
        require(inventory.sha(ROOT/"benchmarks/rune-compare"/name)==value,"Changed dependency patch "+name)
    pkg=metadata["resolve"]["root"]
    opts=["--locked","--offline","--release","--target",target,"--features",release.FEATURES]
    env["RUNE_BRIDGE_BUILD_INPUT_ID"]=witness.build_input_id(stage/"Cargo.toml",[p for p in stage.rglob("*") if p.is_file()])
    if os.name=="nt":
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
        report=out/"native-contract.json"
        subprocess.run(["pwsh","-NoProfile","-File",str(ROOT/"ci/verify_bridge_win64.ps1"),
                        "-Dll",str(lib),"-ContractReceipt",str(report)],check=True)
        proof=json.loads(report.read_bytes())
    else:
        proof=sdk.verify(lib,source_check=False);inventory.write_json(out/"native-contract.json",proof)
    require(proof["binary_sha256"]==leaves["rune_bridge"]["sha256"],"The ABI gate did not load the frozen leaf")
    messages=[json.loads(line) for line in (stage/"release-artifacts.jsonl").read_text("utf-8").splitlines()]
    normal=inventory.collect(metadata,messages,stage,upstream,release.PIN,target,out)
    dep=[m for m in messages if m["package_id"]==engine["package_id"] and "lib" in m["target"]["kind"] and not m["profile"]["test"]]
    require(len(dep)==1 and Path(dep[0]["manifest_path"]).resolve()==Path(engine["manifest"]).resolve(),"Missing the selected media dependency in the live link")
    engine_artifacts=[{"name":Path(f).name,"sha256":inventory.sha(f)} for f in dep[0]["filenames"] if Path(f).suffix in (".rlib",".rmeta")]
    require(any(a["name"].endswith(".rlib") for a in engine_artifacts),"Missing linked media rlib")
    inventory.write_json(out/"media-compiler.json",{"fresh":dep[0]["fresh"],"artifacts":engine_artifacts,"source_sha256":engine["source_sha256"]})
    candidate=dict(source=pin,source_manifest_sha256=digest,features=sorted(witness.FEATURES),
                   target=target,toolchain=toolchain,leaves=leaves,engine=engine,privacy=privacy,
                   sdk_contract_sha256=proof["abi_sha256"],app_exports=proof["app_exports"],
                   diagnostic_exports=proof["diagnostic_exports"],native_contract_sha256=inventory.sha(out/"native-contract.json"),**normal)
    inventory.write_json(out/"frozen-native.json",candidate)
    print("Frozen "+target+": "+json.dumps({k:v["sha256"] for k,v in leaves.items()}),flush=True)
    # A separate compile signal keeps test-leaf provenance independent of --lib.
    env["RUNE_BRIDGE_BUILD_INPUT_ID"]=hashlib.sha256((env["RUNE_BRIDGE_BUILD_INPUT_ID"]+"tests").encode()).hexdigest()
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
    args=parser.parse_args();build(args.target,args.shared,args.upstream,args.pin,args.oracle)
