"""Receipt/scope failure gates for a local Win64 candidate; synthetic PE bytes are never loaded or executed."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"ci"))
import build_bridge_release as release
import cargo_win64_artifacts as cargo
import stage_win_candidate as check


def put(path, data):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_bytes(data)
    return hashlib.sha256(data).hexdigest()


def obj(path, value):
    return put(path,(json.dumps(value,sort_keys=True)+"\n").encode())


class WindowsCandidateTests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home=Path(tmp.name).resolve()
        source=home/"checkout"
        inputs={"Cargo.toml":b'[package]\nrust-version="1.99.1"\n',"Cargo.lock":b"pinned",
                "build.rs":b"build",".cargo/config.toml":b"real config","src/lib.rs":b"native",
                "crates/rune-frame-meter/Cargo.toml":b"meter","crates/rune-frame-meter/src/lib.rs":b"measure",
                "examples/rust/render-stress/main.rs":b"exe","examples/pascal/RuneGuiDemo/assets/alpine.png":b"image",
                "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4":b"fixture"}
        source_rows=[(k,put(source/k,v)) for k,v in inputs.items()]
        for name in release.PATCHES:
            put(source/"benchmarks/rune-compare"/name,(release.ROOT/"benchmarks/rune-compare"/name).read_bytes())
        self.enterContext(patch.object(release,"ROOT",source))
        base=home/"candidate"; self.base=base; self.source=source
        self.fresh=home/"fresh/oracle.json"
        oracle_hash=put(self.fresh,b"fresh fixture bytes\n")
        self.enterContext(patch.object(check,"FMX",oracle_hash))
        self.rec=base/"candidate-complete.json"
        self.leaves={}
        for key,(_,_,name) in cargo.LEAVES.items():
            f=base/"bridge/verified-native"/name
            self.leaves[key]={"path":str(f),"sha256":put(f,b"MZ"+key.encode()+bytes(2100))}
        rows,stamp=check.abi.contract()
        proof={"abi_sha256":stamp.hex(),"binary_sha256":self.leaves["rune_bridge"]["sha256"],
               "app_exports":42,"diagnostic_exports":4,"exports":sorted(x["name"] for x in rows)}
        def suite(n,ignored=0,filtered=0):
            return f"test result: ok. {n} passed; 0 failed; {ignored} ignored; 0 measured; {filtered} filtered out; finished in 0.01s"
        self.raw={"source":"1"*40,"engine":{"manifest":"local"},"sdk_contract_sha256":stamp.hex(),
            "target":cargo.TARGET,"toolchain":"1.99.1-"+cargo.TARGET,"features":sorted(cargo.FEATURES),"leaves":self.leaves,
            "source_manifest_sha256":hashlib.sha256(json.dumps(sorted(source_rows),separators=(",",":")).encode()).hexdigest(),
            "native_contract_sha256":obj(base/"native-contract.json",proof),"normal_dependencies_sha256":obj(base/"normal-dependencies-portable.json",{}),
            "test_sha256":put(base/"verified-tests.exe",b"root-tests"),"meter_test_sha256":put(base/"verified-meter-tests.exe", b"helper-tests"),
            "suite":suite(3,1),"oracle":suite(1,0,3),"meter_suite":suite(2),"oracle_sha256":oracle_hash}
        obj(base/"normal-dependencies.json",{})
        self.media_hash=obj(base/"media-compiler.json",{})
        put(base/"full.log",(self.raw["suite"]+"\n").encode())
        put(base/"oracle.log",("test layout::fmx::tests::real_delphi_fmx_layout_oracle ... ok\n"+self.raw["oracle"]+"\n").encode())
        self.meter_lines=("test tests::actual_frame_completions_are_counted_and_drain_to_zero ... ok\n"
                         "test tests::passive_meter_retains_total_when_idle ... ok\n")
        put(base/"meter-suite.log",(self.meter_lines+self.raw["meter_suite"]+"\n").encode())
        self.seal()

    def seal(self, **overrides):
        self.report=dict(self.raw,compiled_media_sha256=self.media_hash,native_guard_receipt_sha256=obj(self.base/"candidate.json",self.raw))
        self.report["engine"]=dict(self.raw["engine"],engine_revision=release.PIN,patches=release.PATCHES,patch_order=list(release.PATCHES))
        self.report.update(overrides)
        obj(self.rec,self.report)

    def verify(self):
        return check.checked_leaves(self.rec,self.fresh)

    def test_exact_frozen_leaves_and_checkout_without_generated_patch_config(self):
        self.assertEqual(self.verify()["leaves"],self.leaves)
        self.assertEqual(list(self.fresh.parent.glob("native-source-check-*")),[])

    def test_unsealed_relative_and_wrong_filename(self):
        for path in (self.base/"candidate.json",Path("candidate-complete.json")):
            with self.subTest(path=path),self.assertRaises(ValueError):
                check.checked_leaves(path,self.fresh)

    def test_edited_or_unbound_receipt(self):
        self.seal(suite="test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.01s")
        with self.assertRaisesRegex(ValueError,"original native guard"):self.verify()
        self.seal(native_guard_receipt_sha256="0"*64)
        with self.assertRaisesRegex(ValueError,"identify its original"):self.verify()

    def test_both_frozen_hashes_and_location(self):
        for key,entry in self.leaves.items():
            with self.subTest(key=key):
                path=Path(entry["path"]);previous=path.read_bytes()
                path.write_bytes(previous+b"stale")
                with self.assertRaisesRegex(ValueError,"digest mismatch"):self.verify()
                path.write_bytes(previous)
                other=self.base/"elsewhere"/path.name;put(other,previous)
                self.leaves[key]["path"]=str(other);self.seal()
                with self.assertRaisesRegex(ValueError,"unexpected frozen"):self.verify()
                self.leaves[key]["path"]=str(path);self.seal()

    def test_no_extra_or_missing_leaf(self):
        saved=self.leaves.pop("RuneRenderStress");self.seal()
        with self.assertRaisesRegex(ValueError,"exactly"):self.verify()
        self.leaves.update(RuneRenderStress=saved,other=saved);self.seal()
        with self.assertRaisesRegex(ValueError,"exactly"):self.verify()

    def test_failed_or_filtered_or_missing_evidence(self):
        for key in ("suite","oracle","meter_suite"):
            with self.subTest(key=key):
                old=self.raw[key];self.raw[key]=old.replace("0 failed","1 failed");self.seal()
                with self.assertRaisesRegex(ValueError,"no passing"):self.verify()
                self.raw[key]=old
        self.raw["meter_suite"]=self.raw["meter_suite"].replace("0 filtered out","1 filtered out");self.seal()
        with self.assertRaisesRegex(ValueError,"incomplete"):self.verify()
        del self.raw["meter_suite"];self.seal()
        with self.assertRaises(KeyError):self.verify()

    def test_wrong_oracle_bytes_fails_even_with_correct_test_line(self):
        self.fresh.write_bytes(b"stale fixture bytes")
        with self.assertRaisesRegex(ValueError,"fresh Delphi FMX oracle"):self.verify()

    def test_log_and_test_executable_provenance(self):
        old=(self.base/"meter-suite.log").read_bytes()
        (self.base/"meter-suite.log").write_bytes(old.replace(b"retains_total", b"misses_total"))
        with self.assertRaisesRegex(ValueError,"missing the accepted test"):self.verify()
        (self.base/"meter-suite.log").write_bytes(old.replace(b"test tests::", b"test wrong_tests::"))
        with self.assertRaisesRegex(ValueError,"missing the accepted test"):self.verify()
        (self.base/"meter-suite.log").write_bytes(old+b"test result: FAILED.\n")
        with self.assertRaisesRegex(ValueError,"sealed meter_suite result"):self.verify()
        (self.base/"meter-suite.log").write_bytes(old)
        (self.base/"verified-meter-tests.exe").write_bytes(b"foreign")
        with self.assertRaisesRegex(ValueError,"verified-meter-tests.exe digest"):self.verify()

    def test_target_toolchain_feature_mismatch(self):
        for key,bad in (("target","i686-pc-windows-msvc"),("toolchain","nightly-"+cargo.TARGET),
                        ("features",["live-render-switch"]),("features",sorted(cargo.FEATURES)*2)):
            with self.subTest(key=key):
                old=self.raw[key];self.raw[key]=bad;self.seal()
                with self.assertRaises(ValueError):self.verify()
                self.raw[key]=old

    def test_wrong_abi_or_patch_order(self):
        self.report["engine"]["patch_order"].reverse();obj(self.rec,self.report)
        with self.assertRaisesRegex(ValueError,"patch order"):self.verify()
        self.raw["sdk_contract_sha256"]="0"*64;self.seal()
        with self.assertRaisesRegex(ValueError,"contract"):self.verify()

    def test_drift_in_checkout_source_or_tracked_cargo_config(self):
        for rel in (".cargo/config.toml","crates/rune-frame-meter/src/lib.rs","src/lib.rs"):
            with self.subTest(rel=rel):
                f=self.source/rel;original=f.read_bytes();f.write_bytes(b"changed")
                with self.assertRaisesRegex(ValueError,"input manifest"):self.verify()
                f.write_bytes(original)

    def test_linked_candidate_sidecar_and_native_leaf(self):
        for path in (self.base/"native-contract.json",Path(self.leaves["RuneRenderStress"]["path"])):
            with self.subTest(path=path):
                real=path.with_suffix(".original");path.rename(real)
                try:
                    try:path.symlink_to(real)
                    except OSError as err:
                        self.skipTest(f"file symlinks unavailable on this host: {err}")
                    with self.assertRaisesRegex(ValueError,"links and reparse points"):self.verify()
                finally:
                    if path.is_symlink():path.unlink()
                    real.rename(path)

    @unittest.skipUnless(os.name=="nt","junctions are a Windows filesystem feature")
    def test_windows_junction_ancestor(self):
        import _winapi
        real=self.base/"bridge";link=self.base/"junction"
        _winapi.CreateJunction(str(real),str(link))
        try:
            path=Path(self.leaves["rune_bridge"]["path"]);self.leaves["rune_bridge"]["path"]=str(link/path.relative_to(real));self.seal()
            with self.assertRaisesRegex(ValueError,"links and reparse points"):self.verify()
        finally:link.rmdir()

    def test_linked_ancestor_directory(self):
        real=self.base/"bridge";link=self.base/"redirect"
        try:link.symlink_to(real,target_is_directory=True)
        except OSError as err:self.skipTest(f"directory symlinks unavailable on this host: {err}")
        try:
            path=Path(self.leaves["rune_bridge"]["path"]);self.leaves["rune_bridge"]["path"]=str(link/path.relative_to(real));self.seal()
            with self.assertRaisesRegex(ValueError,"links and reparse points"):self.verify()
        finally:link.unlink()


if __name__=="__main__":
    unittest.main()
