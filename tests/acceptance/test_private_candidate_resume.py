"""Narrow, offline guards for candidate test leaves and resumable source provenance."""
from __future__ import annotations

import copy
import json
import shutil
import subprocess
import time
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"ci"))
import verify_private_candidate as verifier


class CandidateInputs(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve()
        self.stage=self.root/"stage"
        self.helper=self.stage/"crates/rune-frame-meter"
        (self.helper/"src").mkdir(parents=True)
        for name in ("Cargo.toml","src/lib.rs"):
            (self.helper/name).write_text(name,encoding="utf-8")
        self.target="x86_64-pc-windows-msvc" if os.name=="nt" else "x86_64-unknown-linux-gnu"
        self.exe=self.root/"cache"/self.target/"release/deps"/("rune_frame_meter-0123456789abcdef"+(".exe" if os.name=="nt" else ""))
        self.exe.parent.mkdir(parents=True)
        self.exe.write_bytes(b"fixture")
        self.message={"package_id":"id#meter","target":{"name":"rune_frame_meter","kind":["lib"],
            "crate_types":["lib"],"src_path":str(self.helper/"src/lib.rs")},"manifest_path":str(self.helper/"Cargo.toml"),
            "executable":str(self.exe),"filenames":[str(self.exe)],"profile":{"test":True},"features":[],"fresh":False}

    def leaf(self,m):
        return verifier.checked_test_leaf(m,"rune_frame_meter","id#meter",self.helper/"Cargo.toml",
            set(),self.root/"final",self.root/"cache",self.target)

    def test_license_aware_producer_paths_are_pinned_including_sealer(self):
        names=("ci/distribution_notices.py", "ci/sdk_notices.py", "ci/seal_native_receipt.py")
        self.assertTrue(set(names) <= set(verifier.NATIVE_INPUT_SPEC))
        repo=self.root/"producer-pin"; (repo/"ci").mkdir(parents=True)
        def git(*args):
            return subprocess.check_output(["git","-C",str(repo),*args],stderr=subprocess.DEVNULL).decode().strip()
        git("init"); git("config","user.name","Native input fixture"); git("config","user.email","fixture@example.invalid")
        for name in (*names,"ci/verify_private_candidate.py"):
            (repo/name).write_text("original\n",encoding="utf-8")
        git("add","ci");git("-c","commit.gpgsign=false","commit","-m","pin")
        rev=git("rev-parse","HEAD")
        with patch.object(verifier,"ROOT",repo):
            verifier.require_pinned_input_paths(rev)
            for name in names:
                with self.subTest(dirty=name):
                    (repo/name).write_text("changed\n",encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError,name): verifier.require_pinned_input_paths(rev)
                    (repo/name).write_text("original\n",encoding="utf-8")
            # Resume may use a committed verifier repair, never a changed notice producer.
            (repo/"ci/verify_private_candidate.py").write_text("repair\n",encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError,"ci/verify_private_candidate.py"):
                verifier.require_pinned_input_paths(rev,allow_changed_verifier=True)
            git("add","ci");git("-c","commit.gpgsign=false","commit","-m","repair verifier")
            verifier.require_pinned_input_paths(rev,allow_changed_verifier=True)
            (repo/names[0]).write_text("changed\n",encoding="utf-8")
            git("add","ci");git("-c","commit.gpgsign=false","commit","-m","change producer")
            with self.assertRaisesRegex(RuntimeError,names[0]):
                verifier.require_pinned_input_paths(rev,allow_changed_verifier=True)

    def test_correct_fresh_harness(self):
        self.assertEqual(self.leaf(self.message),self.exe)

    def test_each_identity_field_remains_required(self):
        for updates in ({"fresh":True},{"profile":{"test":False}},{"package_id":"id#other"},
                        {"features":["unreviewed"]},{"manifest_path":str(self.helper/"src/lib.rs")},
                        {"executable":None},{"filenames":[]},
                        {"target":dict(self.message["target"],kind=["bin"])},
                        {"target":dict(self.message["target"],src_path=str(self.helper/"Cargo.toml"))}):
            with self.subTest(updates=updates),self.assertRaises(RuntimeError):
                self.leaf(dict(copy.deepcopy(self.message),**updates))

    def test_cache_name_and_directory_are_not_optional(self):
        for changed in (self.exe.with_name("wrong.exe"),self.root/self.exe.name):
            changed.write_bytes(b"fixture")
            with self.assertRaises(RuntimeError):
                self.leaf(dict(self.message,executable=str(changed),filenames=[str(changed)]))

    def test_scoped_clean_path_rejects_retail_leaves_and_other_packages(self):
        cache=self.root/"cache"; final=self.root/"final"; base=cache/self.target/"release"
        allow=lambda path:verifier.allowed_meter_clean_path(path,cache,final,self.target)
        self.assertTrue(allow(base/".fingerprint/rune-frame-meter-0123456789abcdef/dep-test-lib-rune_frame_meter"))
        self.assertTrue(allow(base/"deps/librune_frame_meter-0123456789abcdef.rlib"))
        self.assertFalse(allow(base/"rune_bridge.dll"))
        self.assertFalse(allow(base/".fingerprint"))
        self.assertFalse(allow(base/"deps/rune_bridge-0123456789abcdef.exe"))
        self.assertFalse(allow(self.root/"unrelated"))
        self.assertFalse(allow(cache/"release/.fingerprint/rune-frame-meter-0123456789abcdef"))

    def test_real_nested_workspace_cache_reuse_and_scoped_cleanup(self):
        # The real release places BOTH stages below the shared dependency
        # build-dir. Cargo then records an old stage relative to the build-dir
        # rather than recording src/lib.rs relative to the package manifest.
        rustup=shutil.which("rustup")
        if not rustup: self.skipTest("requires rustup and the locally installed pinned toolchain")
        toolchain="1.99.1-"+self.target
        # Probe without downloading a toolchain or using the user's default.
        installed=subprocess.run([rustup,"which","--toolchain",toolchain,"cargo"],capture_output=True,text=True)
        if installed.returncode: self.skipTest("requires locally installed "+toolchain)
        cargo=[rustup,"run",toolchain,"cargo"]
        version=subprocess.check_output([*cargo,"--version"],text=True)
        self.assertTrue(version.startswith("cargo 1.99.1 "),version)
        host=subprocess.check_output([rustup,"run",toolchain,"rustc","-vV"],text=True)
        self.assertIn("host: "+self.target,host)
        cache=self.root/"nested-cache"; seed=cache/"old-study/bridge"; current=cache/"new-candidate/bridge"
        helper=Path("crates/rune-frame-meter"); vendor=self.root/"vendor"; (vendor/"src").mkdir(parents=True)
        def put(path,data):
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text(data,"utf-8",newline="\n")
        put(vendor/"Cargo.toml",'[package]\nname="outside-dep"\nversion="0.1.0"\nedition="2021"\n')
        put(vendor/"src/lib.rs","pub fn value()->u32 { 4 }\n")
        put(seed/"Cargo.toml",'[package]\nname="rune_bridge"\nversion="0.1.0"\nedition="2021"\n'
            '[workspace]\nmembers=["crates/rune-frame-meter"]\nresolver="2"\n'
            '[dependencies]\nrune-frame-meter={path="crates/rune-frame-meter"}\n')
        put(seed/"src/lib.rs","#[test] fn root() { assert_eq!(rune_frame_meter::frame(),4); }\n")
        put(seed/helper/"Cargo.toml",'[package]\nname="rune-frame-meter"\nversion="0.1.0"\nedition="2021"\n'
            '[dependencies]\noutside-dep={path='+json.dumps(vendor.as_posix())+'}\n')
        put(seed/helper/"src/lib.rs","pub fn frame()->u32 { outside_dep::value() } #[test] fn meter() { assert_eq!(frame(),4); }\n")
        for path in seed.rglob("*"):
            if path.is_file(): os.utime(path,(time.time()-3600,)*2)
        shutil.copytree(seed,current)
        env=dict(os.environ,CARGO_BUILD_BUILD_DIR=str(cache),CARGO_INCREMENTAL="0",
                 CARGO_HOME=str(self.root/"cargo-home"),CARGO_NET_OFFLINE="true")
        def compile_tests(stage,final):
            raw=subprocess.run([*cargo,"test","--lib","--no-run","--release","-p","rune_bridge","-p","rune-frame-meter",
                "--offline","--target",self.target,"--target-dir",str(final),"--message-format=json"],
                cwd=stage,env=env,capture_output=True,encoding="utf-8")
            self.assertEqual(raw.returncode,0,raw.stderr)
            return {(m["target"]["name"],m["profile"]["test"]):m for line in raw.stdout.splitlines()
                    if (m:=json.loads(line))["reason"]=="compiler-artifact"}
        first=compile_tests(seed,self.root/"seed-final")
        os.utime(current/helper/"src/lib.rs",None)
        prior=compile_tests(current,self.root/"warm-final")
        self.assertFalse(first["rune_frame_meter",True]["fresh"])
        self.assertTrue(prior["rune_frame_meter",True]["fresh"],"fixture must reproduce nested-stage reuse")
        self.assertEqual(Path(prior["rune_frame_meter",True]["target"]["src_path"]),current/helper/"src/lib.rs")
        attempt=self.root/"test-proof";attempt.mkdir(); final=attempt/"test-final"
        verifier.clean_meter_test_inputs(cargo,current,cache,final,prior["rune_frame_meter",True]["package_id"],
                                         env,self.target,attempt)
        fixed=compile_tests(current,final)
        self.assertFalse(fixed["rune_frame_meter",True]["fresh"])
        self.assertFalse(fixed["rune_bridge",True]["fresh"])
        self.assertTrue(fixed["outside_dep",False]["fresh"],"unrelated dependencies must not rebuild")


    def test_frozen_inventory_detects_injected_changed_and_missing_source(self):
        cfg=self.stage/"rune-patch.toml"; cfg.write_bytes(b"[patch]")
        peer=self.root/"canon-patch.toml"; peer.write_bytes(cfg.read_bytes())
        sources={p.relative_to(self.stage).as_posix():verifier.inventory.sha(p)
                 for p in self.helper.rglob("*") if p.is_file()}
        verifier.resume_source_inventory(self.stage,sources,peer)
        extra=self.stage/".cargo-config"
        extra.write_bytes(b"extra")
        with self.assertRaisesRegex(RuntimeError,"closure changed"): verifier.resume_source_inventory(self.stage,sources,peer)
        extra.unlink()
        cfg.write_bytes(b"[other]")
        with self.assertRaisesRegex(RuntimeError,"patch configuration"): verifier.resume_source_inventory(self.stage,sources,peer)
        cfg.write_bytes(peer.read_bytes())
        lib=self.helper/"src/lib.rs"; lib.write_bytes(b"changed")
        with self.assertRaisesRegex(RuntimeError,"Changed frozen source"): verifier.resume_source_inventory(self.stage,sources,peer)
        lib.unlink()
        with self.assertRaisesRegex(RuntimeError,"closure changed"): verifier.resume_source_inventory(self.stage,sources,peer)


if __name__=="__main__":
    unittest.main()
