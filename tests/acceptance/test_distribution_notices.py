"""Offline license material, archive and local optional-include boundary tests."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import tempfile
import sys
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"ci"))
import build_bridge_release as release
import distribution_notices as dist
import package_private_sdk as sdk
import sdk_notices as notices

HEADER=b"// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>\n// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0\n"
UNIT=HEADER+b"unit RuneBridge;\ninterface\n"
HOOK=b"{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}\n"


class DistributionTests(unittest.TestCase):
    def setUp(self):
        parent=ROOT/"target"
        parent.mkdir(exist_ok=True)
        self.tmp=Path(self.enterContext(tempfile.TemporaryDirectory(prefix="license-regression-",dir=parent)))
        self.enterContext(patch.object(dist,"RUST_STD_SHA",{"1.99.1":notices.digest(b"fixture Rust notice")}))
        self.legal={name:(ROOT/name).read_bytes().replace(b"\r\n",b"\n") for name in notices.PROJECT_LICENSE_FILES}

    def fixture(self):
        text=b"fixture notice\n"
        leaves={**self.legal,"notices/Rust-Standard-Library.html":b"fixture Rust notice",
                "notices/dependencies-win64.json":b"{}"}
        name="notices/text/"+notices.digest(text)+".txt"
        leaves[name]=text
        leaves["notices/COMPONENTS.json"]=notices.json_bytes({"components":[{"name":"fixture","version":"1",
            "notices":{"LICENSE":name},"supplemental_notices":[],"selected_license_evidence":{"MIT":[name]}}]})
        return leaves

    def test_exact_unit_include_only(self):
        data=UNIT+HOOK+b"{$I Required.inc}\nimplementation\nend.\n"
        self.assertEqual(list(sdk.include_names("delphi/RuneBridge.pas",data)),["Required.inc"])
        for incorrect in (
                UNIT+b"{$I user_defines.inc}\nimplementation\nend.",
                UNIT+b"{$IFDEF OTHER}{$I user_defines.inc}{$ENDIF}\nimplementation\nend.",
                UNIT+HOOK+HOOK+b"implementation\nend.",
                UNIT+b"implementation\n"+HOOK+b"end.",
                UNIT+HOOK+b"implementation\n{$I user_defines.inc}\nend."):
            with self.subTest(data=incorrect), self.assertRaisesRegex(ValueError,"noncanonical"):
                list(sdk.include_names("delphi/RuneBridge.pas",incorrect))
        with self.assertRaisesRegex(ValueError,"noncanonical"):
            list(sdk.include_names("delphi/RuneSdkContract.inc",HOOK))

    def test_src_payload_tracked_include_and_no_local_file(self):
        unit="delphi/RuneBridge.pas"
        required="delphi/Required.inc"
        files={unit:UNIT+HOOK+b"{$I Required.inc}\nimplementation\nend.\n",
               required:b"// required\n",sdk.CONTRACT:b"{}",**self.legal}
        with patch.object(sdk,"PORTABLE",{"RuneBridge"}), patch.object(sdk,"FMX",set()),\
             patch.object(sdk,"WINDOWS",set()),patch.object(sdk,"LCL",set()),\
             patch.object(sdk,"GUIDES",[]),patch.object(sdk,"P_EXAMPLES",set()),\
             patch.object(sdk,"C",()),patch.object(sdk,"C_EXAMPLE",()),\
             patch.object(sdk,"tree",lambda rev:set(files)),patch.object(sdk,"tracked",lambda rev,key:files[key]):
            a=sdk.src_payload("fixture")
            self.assertIn(required,a)
            # Worktree-only user data must not be read or alter tracked package bytes.
            external=self.tmp/"user_defines.inc"; external.write_text("PRIVATE SENTINEL")
            self.assertEqual(a,sdk.src_payload("fixture"))
            files["delphi/user_defines.inc"]=b"private"
            with self.assertRaisesRegex(ValueError,"never be committed"):
                sdk.src_payload("fixture")
            del files["delphi/user_defines.inc"]
            del files[required]
            with self.assertRaisesRegex(ValueError,"missing committed include"):
                sdk.src_payload("fixture")

    def test_legal_payload_and_missing_notice(self):
        payload=self.fixture()
        dist.validate_bundle(payload,label="win64")
        for key in ["LICENSE","NOTICE","COMMERCIAL-LICENSE.md","THIRD_PARTY_NOTICES.md",
                    "notices/COMPONENTS.json","notices/Rust-Standard-Library.html",
                    next(k for k in payload if k.startswith("notices/text/"))]:
            with self.subTest(key=key),self.assertRaises(ValueError):
                dist.validate_bundle({k:v for k,v in payload.items() if k!=key},label="win64")
        with self.assertRaises(ValueError):
            dist.validate_bundle(dict(payload,LICENSE=b"changed"))
        with self.assertRaises(ValueError):
            dist.validate_bundle(dict(payload,**{"user_defines.inc":b"local"}))

    def test_deterministic_zip_and_tar_and_validation(self):
        for label,target,filename,ext in (
            ("win64","x86_64-pc-windows-msvc","rune_bridge.dll",".zip"),
            ("linux-x64","x86_64-unknown-linux-gnu","librune_bridge.so",".tar.gz")):
            payload=self.fixture()
            if label!="win64":
                payload["notices/dependencies-linux-x64.json"]=payload.pop("notices/dependencies-win64.json")
            index=json.loads(payload["notices/COMPONENTS.json"])
            index.update(format=2,subject="rune_bridge",targets={label:target},additional_notices=[])
            index["components"][0].update(source="fixture-origin",license_expression="MIT",platforms=[label])
            payload["notices/COMPONENTS.json"]=notices.json_bytes(index)
            payload["notices/dependencies-"+label+".json"]=notices.json_bytes({"target":target,"packages":[
                {"name":"rune_bridge","version":"0.4.8","origin":"bridge","license":dist.SPDX},
                {"name":"fixture","version":"1","origin":"fixture-origin","license":"MIT"}]})
            # A deliberately tiny fake crate graph exercises serialization and
            # archive allowlists; the actual notice validator has its own hermetic tests.
            self.enterContext(patch.object(notices,"validate_notice_bundle"))
            payload[filename]=b"MZ or ELF fixture"
            meta={"target":target,"binary_sha256":notices.digest(payload[filename]),
                  "normal_dependencies_sha256":notices.digest(payload["notices/dependencies-"+label+".json"]),
                  "licensing":dist.packaged_legal_metadata(payload,owned_binary_portions=[filename])}
            payload["build-metadata.json"]=notices.json_bytes(meta)
            payload["SHA256SUMS.txt"]=dist.checksum_map(payload)
            a,b=self.tmp/("a"+ext),self.tmp/("b"+ext)
            release.write_archive(a,payload,executable=filename)
            release.write_archive(b,dict(reversed(list(payload.items()))),executable=filename)
            self.assertEqual(a.read_bytes(),b.read_bytes())
            self.assertEqual(meta,dist.verify_platform_archive(a,expected_binary_sha=meta["binary_sha256"]))
            corrupt={**payload,"LICENSE":b"tampered"}
            bad=self.tmp/("c"+ext)
            release.write_archive(bad,corrupt,executable=filename)
            with self.assertRaisesRegex(ValueError,"checksum"):
                dist.verify_platform_archive(bad)
            del corrupt["LICENSE"];del corrupt["SHA256SUMS.txt"]
            corrupt["SHA256SUMS.txt"]=dist.checksum_map(corrupt)
            bad=self.tmp/("d"+ext)
            release.write_archive(bad,corrupt,executable=filename)
            with self.assertRaisesRegex(ValueError,"missing license material"):
                dist.verify_platform_archive(bad)
            extra={**payload,"unlisted.txt":b"unexpected"}
            del extra["SHA256SUMS.txt"];extra["SHA256SUMS.txt"]=dist.checksum_map(extra)
            bad=self.tmp/("e"+ext)
            release.write_archive(bad,extra,executable=filename)
            with self.assertRaisesRegex(ValueError,"unexpected native archive member"):
                dist.verify_platform_archive(bad)

    def test_internal_cache_rejects_unmanaged_members_even_with_refreshed_manifest(self):
        payload=self.fixture(); label="win64"; target="x86_64-pc-windows-msvc"
        index=json.loads(payload["notices/COMPONENTS.json"])
        index.update(format=2,subject="rune_bridge",targets={label:target},additional_notices=[])
        payload["notices/COMPONENTS.json"]=notices.json_bytes(index)
        proof={"subject":"rune_bridge","target":target,
               "normal_dependencies_sha256":notices.digest(payload["notices/dependencies-win64.json"])}
        payload["notices/BUILD-rune_bridge.json"]=notices.json_bytes(proof)
        out=self.tmp/"native-bundle"
        # This small synthetic fixture isolates path allowlisting from the real
        # component inventory tests and canonical notice text checks.
        with patch.object(notices,"validate_notice_bundle"),patch.object(dist,"validate_inventory"):
            dist.write_bundle(out,payload)
            payload["private-receipt.json"]=b'{"private_build_path":"local"}'
            (out/"private-receipt.json").write_bytes(payload["private-receipt.json"])
            (out/"SHA256SUMS.txt").write_bytes(dist.checksum_map(payload))
            with self.assertRaisesRegex(ValueError,"unexpected internal native notice bundle member"):
                dist.read_bundle(out)

    def test_retail_failure_restores_previous_legal_files(self):
        from types import SimpleNamespace
        out=self.tmp/"retail";out.mkdir()
        old=self.fixture()
        old["notices/RETAIL.json"]=notices.json_bytes({"notice_files":{name:notices.digest(data) for name,data in old.items()}})
        for name,value in old.items():
            dest=out/name;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(value)
        # New otherwise-valid license payload, with an authored NOTICE update.
        new={**old,"NOTICE":old["NOTICE"]+b"\nnew note\n"}
        new["notices/RETAIL.json"]=notices.json_bytes({"notice_files":{name:notices.digest(data) for name,data in new.items() if name!="notices/RETAIL.json"}})
        with patch.object(dist,"build_retail_payload",return_value=new), \
             patch.object(dist,"verify_retail",side_effect=RuntimeError("injected final failure")):
            with self.assertRaisesRegex(RuntimeError,"injected final failure"):
                dist.install_retail(SimpleNamespace(out=out,bundle=[]))
        self.assertEqual({p.relative_to(out).as_posix():p.read_bytes() for p in out.rglob("*") if p.is_file()},old)
        self.assertEqual(list(self.tmp.glob("rune-notice-install-*")),[])

    def test_retail_mandatory_pascal_data_and_separate_inter_notice(self):
        out=self.tmp/"extras";out.mkdir()
        (out/"MfcRibbonToRibbonX.exe").write_bytes(b"fixture")
        with self.assertRaisesRegex(ValueError,"Pascal Unicode data license missing"):
            dist.validate_retail_data_notices(out,{})
        name="Unicode-15-SpecialCasing.txt"
        expected=notices.pascal_special_casing_notices({name:(ROOT/"licenses"/name).read_bytes()})
        dist.validate_retail_data_notices(out,expected)
        (out/"Inter-Regular.ttf").write_bytes(b"fixture")
        with self.assertRaisesRegex(ValueError,"Inter notice evidence missing"):
            dist.validate_retail_data_notices(out,expected)
        ofl=(ROOT/"licenses/Inter-OFL.txt").read_bytes()
        expected.update({"notices/Inter-OFL.txt":ofl,"notices/INTER-FONT.json":notices.json_bytes({
            "file":"Inter-Regular.ttf","notice":"notices/Inter-OFL.txt","file_sha256":notices.digest(b"fixture")})})
        with patch.object(dist,"INTER_FONT_SHA",notices.digest(b"fixture")):
            dist.validate_retail_data_notices(out,expected)
            expected["notices/Inter-OFL.txt"]=b"wrong"
            with self.assertRaisesRegex(ValueError,"original OFL differs"):
                dist.validate_retail_data_notices(out,expected)

    def test_exact_xml_source_exclusion(self):
        ps=(ROOT/"build-delphi-docs.ps1").read_text(encoding="utf-8-sig")
        audit=(ROOT/"ci/verify_delphi_xmldoc.py").read_text(encoding="utf-8")
        self.assertIn("$_.Name -ine 'user_defines.inc'",ps)
        self.assertIn('p.name.casefold() != "user_defines.inc"',audit)

if __name__=="__main__":
    unittest.main()
