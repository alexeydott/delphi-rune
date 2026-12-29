"""Fast package invariants, no native build or private artifacts required."""
from pathlib import Path
import hashlib
import os
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import package_private_sdk as sdk
import native_inventory


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        target = ROOT / "target"
        target.mkdir(exist_ok=True)
        self.scratch = tempfile.TemporaryDirectory(dir=target)
        self.addCleanup(self.scratch.cleanup)
        self.tmp = Path(self.scratch.name)

    def test_project_helper_origin_is_bound_to_exact_staged_manifest(self):
        manifest = self.tmp / "crates/rune-frame-meter/Cargo.toml"
        manifest.parent.mkdir(parents=True)
        manifest.write_text('[package]\nname = "rune-frame-meter"\n', encoding="utf-8")
        package = {"name": "rune-frame-meter", "source": None}
        self.assertEqual(native_inventory.project_crate_origin(package, manifest, self.tmp),
                         "bridge:crates/rune-frame-meter")
        self.assertIsNone(native_inventory.project_crate_origin(package, self.tmp / "Cargo.toml", self.tmp))
        self.assertIsNone(native_inventory.project_crate_origin(dict(package, source="registry+elsewhere"), manifest, self.tmp))
        self.assertIsNone(native_inventory.project_crate_origin(dict(package, name="unreviewed"), manifest, self.tmp))

    def test_tracked_helper_change_rejects_stale_native_freeze(self):
        def git(*args):
            return subprocess.check_output(["git", "-C", str(self.tmp), *args], stderr=subprocess.DEVNULL)
        git("init")
        git("config", "user.name", "SDK fixture")
        git("config", "user.email", "sdk-fixture@example.invalid")
        helper = self.tmp / "crates/rune-frame-meter/src/lib.rs"
        helper.parent.mkdir(parents=True)
        helper.write_text("pub fn frame() {}\n", encoding="utf-8")
        git("add", ".")
        git("commit", "-m", "native source")
        old = git("rev-parse", "HEAD").decode().strip()
        (self.tmp / "README.md").write_text("consumer guide", encoding="utf-8")
        git("add", "README.md")
        git("commit", "-m", "docs only")
        doc = git("rev-parse", "HEAD").decode().strip()
        sdk.require_native_freeze(old, doc, git_call=git)
        helper.write_text("pub fn frame() { /* changed */ }\n", encoding="utf-8")
        git("add", ".")
        git("commit", "-m", "new helper")
        new = git("rev-parse", "HEAD").decode().strip()
        with self.assertRaisesRegex(ValueError, "crates/rune-frame-meter/src/lib.rs"):
            sdk.require_native_freeze(old, new, git_call=git)

    def test_exact_stored_reproducibility_and_no_clobber(self):
        member = {"README.md": b"private\n", sdk.ELF: b"binary"}
        member["SHA256SUMS.txt"] = sdk.manifest(member)
        a,b = self.tmp/"a.zip", self.tmp/"b.zip"
        sdk.write_zip(a, member)
        sdk.write_zip(b, dict(reversed(member.items())))
        self.assertEqual(a.read_bytes(), b.read_bytes())
        with zipfile.ZipFile(a) as z:
            self.assertEqual(z.namelist(), sorted(member))
            self.assertEqual(z.testzip(), None)
            for i in z.infolist():
                self.assertEqual(i.compress_type, zipfile.ZIP_STORED)
                self.assertEqual(i.date_time, (1980,1,1,0,0,0))
                self.assertEqual(i.external_attr >> 16,0o100755 if i.filename==sdk.ELF else 0o100644)
        with self.assertRaises(FileExistsError):
            sdk.write_zip(a, {})
        self.assertEqual(a.read_bytes(), b.read_bytes())

    def test_invalid_archive_name_removes_partial_output(self):
        for i,name in enumerate(("../bad","/abs",".git/config","dir//bad","C:/temp/file","dir\\bad")):
            dest=self.tmp/(str(i)+".zip")
            with self.assertRaises(ValueError): sdk.write_zip(dest, {"A":b"prior", name:b"x"})
            self.assertFalse(dest.exists())

    def test_windows_extraction_aliases_rejected(self):
        for i,items in enumerate(({"ReadMe":b"x","README":b"y"},{"docs/CON.txt":b"device"},{"README.":b"alias"})):
            dest=self.tmp/(str(i)+".zip")
            with self.assertRaisesRegex(ValueError,"ambiguous"): sdk.write_zip(dest,items)
            self.assertFalse(dest.exists())

    def test_dangling_link_cannot_ship(self):
        sdk.validate_links({"docs/a.md":b"[ok](../README.md#b)","README.md":b"[local](#x)"})
        with self.assertRaisesRegex(ValueError,"broken"):
            sdk.validate_links({"README.md":b"[nope](absent.md)"})

    def test_mvvm_starter_and_guide_are_in_the_source_package(self):
        starter = "examples/pascal/RuneMvvmExample/"
        self.assertTrue({starter + f for f in ("RuneMvvmExample.dpr", "RuneMvvmExample.dproj", "README.md")} <= sdk.P_EXAMPLES)
        self.assertIn("MVVM", sdk.GUIDES)
        self.assertTrue({"RuneViewModel", "RuneBindings", "RuneBindingJson", "RuneProjectionSync", "RuneProjectionAdapters", "RuneProjectionFamilies", "RuneProjectionStandard", "RuneRibbonCommandBindings", "RuneButtonFaces", "RuneTableCellPresentation"} <= sdk.PORTABLE)
        self.assertIn("RuneProjectionStandardVcl", sdk.WINDOWS)
        self.assertIn("RuneProjectionStandardLcl", sdk.LCL)
        guide = (ROOT / "docs/MVVM.md").read_text(encoding="utf-8")
        self.assertIn("(../" + starter + "README.md)", guide)

    def test_owner_header_companion_uses_bundled_typed_sources_and_starter(self):
        starter = "examples/pascal/RuneHeaderCompanionExample/"
        expected = {starter + f for f in ("RuneHeaderCompanionExample.dpr",
                    "RuneHeaderCompanionExample.dproj", "RuneHeaderModelFixtureTests.pas", "README.md")}
        self.assertTrue(expected <= sdk.P_EXAMPLES)
        self.assertTrue({"RuneTableHeaderModel", "RuneTableHeaderController",
                         "RuneTableHeaderCompanion"} <= sdk.PORTABLE)
        self.assertIn("OWNER-HEADER", sdk.GUIDES)
        guide = (ROOT / "docs/OWNER-HEADER.md").read_text(encoding="utf-8")
        self.assertIn("(../" + starter + "README.md)", guide)
        self.assertIn("not physical expansion/collapse", guide)
        for name in expected:
            self.assertTrue((ROOT / name).is_file(), name)

    def test_embedded_first_use_links_point_to_bundled_starters(self):
        # A first-use embedded guide must lead to the actual SDK examples rather
        # than only to an absent, separately distributed, extended demo.
        import re
        guide = ROOT / "docs" / "EMBEDDED-CONTROLS.md"
        links = {
            (guide.parent / dest).resolve().relative_to(ROOT.resolve()).as_posix()
            for dest in re.findall(r"\[[^\]\n]+\]\(([^ )\n#]+)", guide.read_text(encoding="utf-8-sig"))
            if dest.startswith("../examples/pascal/")
        }
        starters = {
            "examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dpr",
            "examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dpr",
            "examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr",
        }
        self.assertTrue(starters <= links, sorted(starters - links))
        # The linked build guide must provide the two bundled Windows projects,
        # not just the source listings.
        builds = {"examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dproj",
                  "examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dproj"}
        build_guide = (ROOT / "docs" / "HOST-CONTROLLER.md").read_text(encoding="utf-8-sig")
        for name in builds:
            self.assertIn("(../" + name + ")", build_guide)
        required = starters | builds
        self.assertTrue(required <= sdk.P_EXAMPLES, sorted(required - sdk.P_EXAMPLES))
        for name in required:
            self.assertTrue((ROOT / name).is_file(), name)

    @unittest.skipUnless(os.name == "posix", "Linux Bash compile recipes")
    def test_lcl_guide_recipes_handle_optional_isolated_units(self):
        # Exercise the actual fenced recipes, not a second hand-written command.
        # A recording compiler avoids requiring proprietary or GUI toolchains
        # for this packaging-only test; real compilation/GUI acceptance is separate.
        import json
        import re
        recipes = {
            "docs/HOST-CONTROLLER.md": "RuneControllerLclExample",
            "examples/pascal/RuneProjectionLcl/README.md": "RuneProjectionLcl",
        }
        fpc = self.tmp / "tool" / "fpc"
        fpc.parent.mkdir()
        fpc.write_text(
            "#!/usr/bin/env python3\n"
            "import json, os, sys\n"
            "from pathlib import Path\n"
            "Path(os.environ['COMPILER_LOG']).write_text(json.dumps(sys.argv[1:]))\n"
            "sys.exit(int(os.environ['COMPILER_STATUS']))\n",
            encoding="utf-8")
        fpc.chmod(0o755)
        laz = self.tmp / "Lazarus units"
        mandatory = [
            laz / d for d in (
                "lcl/units/x86_64-linux/gtk2", "lcl/units/x86_64-linux",
                "components/lazutils/lib/x86_64-linux", "packager/units/x86_64-linux",
            )
        ]
        for unit_dir in mandatory:
            unit_dir.mkdir(parents=True, exist_ok=True)
        extra = self.tmp / "Isolated FPC units"
        for name in ("gtk2", "misc units"):
            (extra / name).mkdir(parents=True)
        (extra / "not a unit directory").touch()

        for guide, project in recipes.items():
            text = (ROOT / guide).read_text(encoding="utf-8-sig")
            blocks = re.findall(r"^```bash\s*\n(.*?)\n```", text, re.S | re.M)
            command, = [block for block in blocks if project + ".lpr" in block]
            for scenario in ("system", "isolated", "bad-path", "compiler-error"):
                with self.subTest(guide=guide, scenario=scenario):
                    work = self.tmp / project / scenario
                    work.mkdir(parents=True)
                    compiler_log, launch_log = work / "compiler.json", work / "launch.txt"
                    # A stale EXE would expose accidental launch after a failed compile.
                    stale = work / "out" / project
                    stale.parent.mkdir()
                    stale.write_text('#!/bin/sh\nprintf "%s\n" "$RUNE_BRIDGE_LIB_PATH" > "$LAUNCH_LOG"\n',
                                     encoding="utf-8")
                    stale.chmod(0o755)
                    env = dict(os.environ, PATH=str(fpc.parent) + os.pathsep + os.environ["PATH"],
                               LAZARUS_DIR=str(laz), COMPILER_LOG=str(compiler_log),
                               LAUNCH_LOG=str(launch_log), COMPILER_STATUS="9" if scenario == "compiler-error" else "0")
                    env.pop("FPC_UNITS_DIR", None)
                    if scenario == "isolated":
                        env["FPC_UNITS_DIR"] = str(extra)
                    elif scenario == "bad-path":
                        env["FPC_UNITS_DIR"] = str(self.tmp / "missing")
                    result = subprocess.run(["bash", "-c", command], cwd=work, env=env,
                                            capture_output=True, text=True, timeout=15)
                    if scenario == "bad-path":
                        self.assertNotEqual(result.returncode, 0)
                        self.assertFalse(compiler_log.exists())
                        self.assertFalse(launch_log.exists())
                        continue
                    args = json.loads(compiler_log.read_text(encoding="utf-8"))
                    required = {"-B", "-Mobjfpc", "-dLCL", "-dLCLgtk2", "-Fudelphi", "-Fidelphi"}
                    required.update("-Fu" + str(d) for d in mandatory)
                    required.add("examples/pascal/" + project + "/" + project + ".lpr")
                    self.assertTrue(required <= set(args), sorted(required - set(args)))
                    isolated_args = {arg for arg in args if arg.startswith("-Fu" + str(extra))}
                    expected = {"-Fu" + str(d) for d in extra.iterdir() if d.is_dir()}
                    self.assertEqual(isolated_args, expected if scenario == "isolated" else set())
                    self.assertEqual(result.returncode, 9 if scenario == "compiler-error" else 0,
                                     result.stderr)
                    if project == "RuneControllerLclExample" and scenario != "compiler-error":
                        self.assertTrue(launch_log.exists())
                        self.assertEqual(launch_log.read_text().strip(),
                                         str(work / "bin/linux-x64/librune_bridge.so"))
                    else:
                        self.assertFalse(launch_log.exists())

    def test_private_paths_ascii_utf16_and_credentials(self):
        for encoding in ("utf-8","utf-16-le"):
            with self.assertRaisesRegex(ValueError,"local build path"):
                sdk.validate_private_paths({sdk.ELF: str(self.tmp).upper().encode(encoding)},[self.tmp])
        with self.assertRaisesRegex(ValueError,"credential-like"):
            sdk.validate_private_paths({"README.md":b"ghp_"+b"X"*36},[self.tmp])
        sdk.validate_private_paths({"README.md":b"/rune-build/home/ordinary"},[self.tmp])

    def test_duplicate_keys_and_invalid_native_receipt(self):
        for b in (b'{"v":4,"v":6}',b'{"v":NaN}'):
            with self.assertRaises(ValueError): sdk.json_read(b)
        dll=self.tmp/"test.dll"; dll.write_bytes(b"MZ"+b"A"*2000)
        cand=self.tmp/"candidate.json"
        cand.write_text('{"leaves":{"rune_bridge":{"sha256":"bad"}}}',encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"native bytes"):
            sdk.read_native("win64",dll,cand,"a"*64,sdk.contract_export_profile(sdk.json_read((ROOT/sdk.CONTRACT).read_bytes())))
        cand.write_text('{"leaves":{"rune_bridge":{"sha256":"'+hashlib.sha256(dll.read_bytes()).hexdigest()+'"}},"sdk_contract_sha256":"b"}',encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"bootstrap"):
            sdk.read_native("win64",dll,cand,"a"*64,sdk.contract_export_profile(sdk.json_read((ROOT/sdk.CONTRACT).read_bytes())))
        cand.write_text('{"binary_sha256":"'+hashlib.sha256(dll.read_bytes()).hexdigest()+'","abi_sha256":"'+'a'*64+'"}',encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"sealed release candidate"):
            sdk.read_native("win64",dll,cand,"a"*64,sdk.contract_export_profile(sdk.json_read((ROOT/sdk.CONTRACT).read_bytes())))

    def test_current_contract_exact_export_profile_and_alien_names(self):
        contract=sdk.json_read((ROOT/sdk.CONTRACT).read_bytes())
        profile=sdk.contract_export_profile(contract)
        self.assertEqual(sum(g=="app" for g in profile.values()),65)
        self.assertEqual(sum(g=="diagnostic" for g in profile.values()),4)
        for name in ("rune_bridge_owner_window_v1","rune_bridge_owner_table_header_v1",
                     "rune_bridge_owner_editor_v1",
                     "rune_bridge_owner_tree_get_v1","rune_bridge_owner_tree_patch_v1"):
            self.assertEqual(profile[name],"app")
        report={"exports":sorted(profile),"app_exports":65,"diagnostic_exports":4}
        sdk.validate_native_exports(report,profile,"win64")
        sdk.validate_native_exports(dict(report,exports=list(reversed(report["exports"]))),profile,"linux-x64")
        for wrong in (dict(report,app_exports=42),
                      dict(report,exports=report["exports"][:-1]+["rune_alien_symbol"]),
                      dict(report,exports=report["exports"][:-1]+[report["exports"][0]]),
                      dict(report,diagnostic_exports=5),dict(report,exports=report["exports"][:-1])):
            with self.subTest(wrong=wrong),self.assertRaisesRegex(ValueError,"unverified exported interface"):
                sdk.validate_native_exports(wrong,profile,"win64")
        for malformed in (dict(contract,exports=contract["exports"]+[contract["exports"][0]]),
                          dict(contract,exports=[dict(contract["exports"][0],group="unknown")])):
            with self.assertRaisesRegex(ValueError,"invalid or duplicate SDK contract export"):
                sdk.contract_export_profile(malformed)

    def test_generated_help_and_local_receipt_cannot_ship(self):
        for i, name in enumerate(("docs/xml/RuneBridge.xml", "docs/RuneBridge.XML",
                                  "docs/dcc-inputs.json", "other/DCC-INPUTS.JSON")):
            dest = self.tmp / ("doc-" + str(i) + ".zip")
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "local XMLDoc"):
                sdk.write_zip(dest, {"README.md": b"ok", name: b"local"})
            self.assertFalse(dest.exists())
        good = self.tmp / "authored.zip"
        files = {"delphi/RuneBridge.pas": b"/// <summary>Public API.</summary>",
                 "docs/PRIVATE-SDK.md": b"# Authored guide"}
        sdk.write_zip(good, files)
        with zipfile.ZipFile(good) as z:
            self.assertEqual(set(z.namelist()), set(files))

    def test_elf_needed_reads_loader_metadata_not_arbitrary_binary_strings(self):
        # PT_DYNAMIC and SHT_DYNAMIC are independent views used by producer and verifier.
        import verify_external_sdk_final as audit
        obj=bytearray(512);obj[:6]=b"\x7fELF\x02\x01";obj[16:20]=b"\x03\0\x3e\0"
        struct.pack_into("<QQ",obj,32,64,320)
        struct.pack_into("<HHHH",obj,54,56,2,64,3)
        table=b"\0libz.so.1\0liba.so.2\0unused-fake.so\0"
        strings,dynamic=184,224;obj[strings:strings+len(table)]=table
        records=[(1,1),(1,11),(5,0x1000+strings),(10,len(table)),(0,0)]
        for i,rec in enumerate(records): struct.pack_into("<qQ",obj,dynamic+16*i,*rec)
        struct.pack_into("<IIQQQQQQ",obj,64,1,4,0,0x1000,0,len(obj),len(obj),8)
        struct.pack_into("<IIQQQQQQ",obj,120,2,4,dynamic,0x1000+dynamic,0,80,80,8)
        struct.pack_into("<IIQQQQIIQQ",obj,384,0,3,2,0x1000+strings,strings,len(table),0,0,1,0)
        struct.pack_into("<IIQQQQIIQQ",obj,448,0,6,2,0x1000+dynamic,dynamic,80,1,0,8,16)
        actual=sdk.elf_needed_libraries(obj);self.assertEqual(actual,["liba.so.2","libz.so.1"])
        audit.verify_needed_libraries(obj,actual)
        for wrong in (None, actual[::-1], ["libz.so.1"], actual+["unused-fake.so"]):
            with self.subTest(wrong=wrong), self.assertRaisesRegex(AssertionError,"recorded Linux DT_NEEDED"):
                audit.verify_needed_libraries(obj,wrong)
        for pos,raw in ((dynamic+8,struct.pack("<Q",9999)),(strings+1,b"/"),
                        (dynamic+40,struct.pack("<Q",99999)),(dynamic+64,struct.pack("<q",1))):
            bad=bytearray(obj);bad[pos:pos+len(raw)]=raw
            with self.subTest(pos=pos),self.assertRaises(ValueError): sdk.elf_needed_libraries(bad)

    def test_elf_glibc_verneed_not_embedded_text(self):
        # Minimal ELF64 with a real string table + GNU version-needed record.
        obj=bytearray(64+3*64)
        obj[:6]=b"\x7fELF\x02\x01"
        struct.pack_into("<Q",obj,40,64)
        struct.pack_into("<HH",obj,58,64,3)
        table=b"\0GLIBC_2.9\0GLIBC_2.36\0GLIBC_99.99\0"
        ofs=len(obj); obj.extend(table)
        record=struct.pack("<HHIII",1,2,0,16,0)+struct.pack("<IHHII",0,0,1,1,16)+struct.pack("<IHHII",0,0,2,11,0)
        rec=len(obj); obj.extend(record)
        struct.pack_into("<IIQQQQIIQQ",obj,128,0,3,0,0,ofs,len(table),0,0,0,0)
        struct.pack_into("<IIQQQQIIQQ",obj,192,0,0x6ffffffe,0,0,rec,len(record),1,0,0,0)
        self.assertEqual(sdk.glibc_requirement(obj),"2.36")
        with self.assertRaises(ValueError): sdk.glibc_requirement(obj[:-24])


if __name__=="__main__":
    unittest.main()
