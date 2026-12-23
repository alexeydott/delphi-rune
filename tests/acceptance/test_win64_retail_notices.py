"""Narrow Win64 retail license regressions (no compiler, dependency download, or installed app needed)."""
from __future__ import annotations

from hashlib import sha256
import json
import os
import shutil
import subprocess
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"ci"))
import retail_win64_notices as win
import distribution_notices as dist


class RetailWinTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.out=self.root/"active";self.out.mkdir()
        self.shelf=self.root/"private-cache";self.space="fixture-keyspace"

    def _powershell(self, body, env=None):
        ps=shutil.which("pwsh") or shutil.which("powershell")
        if not ps:self.skipTest("PowerShell unavailable")
        env=dict(os.environ, RUNE_FIXTURE_COMMON=str(ROOT/"build-win64-common.ps1"),
                 RUNE_FIXTURE_ROOT=str(self.root), **(env or {}))
        result=subprocess.run([ps,"-NoLogo","-NoProfile","-NonInteractive","-Command",
                               "$ErrorActionPreference='Stop'; . $env:RUNE_FIXTURE_COMMON\n"+body],
                              cwd=self.root,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                              text=True,errors="replace",timeout=120)
        self.assertEqual(result.returncode,0,result.stdout)
        return result.stdout

    def test_official_delphi_rejects_reserved_symbol_before_touching_outputs(self):
        # Even with a real local include and an existing EXE, the normal package entry point
        # must stop before resolving a compiler/project or mutating any output.
        (self.root/"user_defines.inc").write_text("{$MESSAGE FATAL 'private include leaked'}")
        sentinel=self.out/"Fixture.exe";sentinel.write_bytes(b"previous accepted EXE")
        self._powershell(r"""
$env:DCC_Define='AUTOPILOT;MY_USER_DEFINES_INC;USER_DEFINES_INC_EXTRA'
$env:DCC_AdditionalSwitches='-I"C:\USER_DEFINES_INC\my-includes" -DOTHER'
Assert-RuneOfficialDelphiDefines @('/p:OtherSetting=USER_DEFINES_INC')
if ($env:DCC_Define -cne 'AUTOPILOT;MY_USER_DEFINES_INC;USER_DEFINES_INC_EXTRA'){throw 'Unrelated flags were changed'}
function Expect-Rejected([string]$defines,[string]$switches,[string[]]$properties) {
    $env:DCC_Define=$defines; $env:DCC_AdditionalSwitches=$switches
    try {
        Invoke-RuneDelphiWin64Build 'missing-compiler' (Join-Path $env:RUNE_FIXTURE_ROOT 'Fixture.dpr') (Join-Path $env:RUNE_FIXTURE_ROOT 'active') (Join-Path $env:RUNE_FIXTURE_ROOT 'dcu') $properties
    } catch { if($_.Exception.Message -like '*must not enable USER_DEFINES_INC*'){return}; throw }
    throw 'Reserved symbol was accepted'
}
Expect-Rejected 'AUTOPILOT;uSeR_DeFiNeS_iNc' '' @()
Expect-Rejected 'AUTOPILOT' '' @('/p:DCC_Define=AUTOPILOT%3Buser_defines_inc')
Expect-Rejected 'AUTOPILOT' '-D"debug;USER_DEFINES_INC"' @()
Expect-Rejected '' '' @('/property:Config=Release;DCC_AdditionalSwitches=-DUSER_DEFINES_INC')
""")
        self.assertEqual(sentinel.read_bytes(),b"previous accepted EXE")
        self.assertFalse((self.root/"dcu").exists())

    @unittest.skipUnless(os.name=="nt" and os.environ.get("RUNE_TEST_DELPHI_ROOT"),
                         "set RUNE_TEST_DELPHI_ROOT for a real isolated RAD Win64 compiler check")
    def test_actual_rad_preserves_other_defines_and_rejects_private_include(self):
        # A tiny genuine .dproj, not one of the product builds; no DLL or GUI is required.
        from xml.etree import ElementTree as ET
        tree=ET.parse(ROOT/"examples/pascal/RuneRibbonDemo/RuneRibbonDemo.dproj")
        ns="{http://schemas.microsoft.com/developer/msbuild/2003}"
        ET.register_namespace("",ns[1:-1])
        for node in tree.iter():
            if node.text:node.text=node.text.replace("RuneRibbonDemo","Fixture")
        for group in tree.findall(ns+"ItemGroup"):
            for ref in list(group.findall(ns+"DCCReference")):group.remove(ref)
        tree.write(self.root/"Fixture.dproj",encoding="utf-8",xml_declaration=True)
        (self.root/"Fixture.dpr").write_text("program Fixture;\n{$APPTYPE CONSOLE}\n{$R *.res}\n"
             "uses FixtureUnit;\nbegin Writeln(Value); end.\n",encoding="ascii")
        (self.root/"FixtureUnit.pas").write_text("unit FixtureUnit;\ninterface\n"
             "{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}\n"
             "{$IFNDEF AUTOPILOT}{$MESSAGE FATAL 'lost AUTOPILOT'}{$ENDIF}\n"
             "{$IFNDEF MY_USER_DEFINES_INC}{$MESSAGE FATAL 'lost unrelated suffix'}{$ENDIF}\n"
             "const Value = 41;\nimplementation\nend.\n",encoding="ascii")
        (self.root/"user_defines.inc").write_text("{$MESSAGE FATAL 'unexpected private include'}\n",encoding="ascii")
        self._powershell(r"""
$env:DCC_Define='AUTOPILOT;MY_USER_DEFINES_INC'; $env:DCC_AdditionalSwitches=''
$p=Join-Path $env:RUNE_FIXTURE_ROOT 'Fixture.dpr'; $o=Join-Path $env:RUNE_FIXTURE_ROOT 'active'
$d=Join-Path $env:RUNE_FIXTURE_ROOT 'dcu'
Invoke-RuneDelphiWin64Build $env:RUNE_TEST_DELPHI_ROOT $p $o $d
$exe=Join-Path $o 'Fixture.exe'
if ((& $exe) -ne '41') {throw 'Real fixture did not use the expected unit'}
$before=(Get-FileHash -LiteralPath $exe).Hash
$env:DCC_Define='AUTOPILOT;USER_DEFINES_INC'
try {
    Invoke-RuneDelphiWin64Build $env:RUNE_TEST_DELPHI_ROOT $p $o $d
    throw 'Private include unexpectedly allowed'
} catch {if($_.Exception.Message -notlike '*must not enable USER_DEFINES_INC*'){throw}}
if((Get-FileHash -LiteralPath $exe).Hash -cne $before){throw 'Rejected rebuild changed previous EXE'}
""")

    def fake_link(self, subject, files):
        names={k:sha256(v).hexdigest() for k,v in files.items()}
        key=sha256(json.dumps(names,sort_keys=True).encode()).hexdigest()[:16]
        folder=self.root/(subject+"-"+key)
        own_origin="bridge" if subject=="rune_bridge" else "bridge:examples/rust/"+subject
        other={"name":"fixture","version":"1","origin":"registry+example#evidence","license":"MIT"}
        inventory=json.dumps({"target":win.TARGET,"packages":[{"name":subject,"version":"1",
                        "origin":own_origin,"license":dist.SPDX},other]}).encode()
        component={"name":other["name"],"version":other["version"],"source":other["origin"],
                   "license_expression":other["license"],"platforms":["win64"],"notices":{}}
        index={"format":2,"subject":subject,"targets":{"win64":win.TARGET},"components":[component],"additional_notices":[]}
        payload={p:b"fixture material" for p in dist.notices.PROJECT_LICENSE_FILES}
        payload.update({"notices/COMPONENTS.json":json.dumps(index).encode(),
                        "notices/Rust-Standard-Library.html":b"fixture Rust std",
                        "notices/dependencies-win64.json":inventory,
                        dist.subject_build_file(subject):json.dumps({"subject":subject,"target":win.TARGET,
                            "leaves":names,"normal_dependencies_sha256":sha256(inventory).hexdigest()}).encode()})
        dist.write_bundle(folder,payload)
        win.remember(folder,self.shelf,self.space)
        return folder

    def test_native_receipts_independent_bound_to_actual_bytes(self):
        extras={"RuneCompareNative.exe":b"comparison","RuneAnimationNative.exe":b"animation",
                "RuneSignsNative.exe":b"specimen"}
        # Synthetic link subjects have no third-party source checkout. The collector suite
        # validates upstream text/SPDX selection; keep all cache, member and leaf hash checks real.
        with patch.object(dist.notices,"LICENSE_SHA256",sha256(b"fixture material").hexdigest()), \
             patch.object(dist,"validate_standard",return_value=None), \
             patch.object(dist.notices,"validate_notice_bundle",return_value=None):
            self.fake_link("rune_bridge",{"rune_bridge.dll":b"DLL","RuneRenderStressRust.exe":b"stress"})
            (self.out/"rune_bridge.dll").write_bytes(b"DLL")
            self.assertEqual(len(win.resolve(self.out,shelf=self.shelf,space=self.space)),1)
            (self.out/"RuneRenderStressRust.exe").write_bytes(b"stress")
            for name,data in extras.items():
                self.fake_link(win.NAMES[name],{name:data});(self.out/name).write_bytes(data)
            chosen=win.resolve(self.out,shelf=self.shelf,space=self.space)
            self.assertEqual(len(set(chosen)),4)
            self.assertEqual({next(k for k in dist.read_bundle(b) if k.startswith("notices/BUILD-"))
                              for b in chosen},{dist.subject_build_file(s) for s in dist.SUBJECTS})
            (self.out/"RuneSignsNative.exe").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError,"No exact notice evidence"):
                win.resolve(self.out,shelf=self.shelf,space=self.space)
            replacement=self.root/"in.exe";replacement.write_bytes(extras["RuneSignsNative.exe"])
            self.assertEqual(win.resolve(self.out,["RuneSignsNative.exe="+str(replacement)],
                                        shelf=self.shelf,space=self.space),chosen)
            with self.assertRaisesRegex(ValueError,"No exact notice evidence"):
                win.resolve(self.out,["RuneSignsNative.exe="+str(replacement)],shelf=self.shelf,space="other-legal-set")

    def test_no_rust_in_pure_pascal_and_no_guessed_bin(self):
        (self.out/"MfcRibbonToRibbonX.exe").write_bytes(b"Delphi")
        self.assertEqual(win.resolve(self.out,shelf=self.shelf,space=self.space),[])
        (self.out/"RuneRenderStressRust.exe").write_bytes(b"not a DLL")
        with self.assertRaisesRegex(ValueError,"no canonical bridge"):
            win.resolve(self.out,shelf=self.shelf,space=self.space)

    def test_conflicting_unmanaged_old_legal_file_must_not_be_replaced(self):
        st=self.root/"new";st.mkdir();(st/"NOTICE").write_bytes(b"current")
        (self.out/"NOTICE").write_bytes(b"not ours")
        with patch.object(dist,"verify_retail",return_value=["NOTICE"]):
            with self.assertRaisesRegex(ValueError,"unmanaged file collides"):
                win.old_paths(self.out,st)
        self.assertEqual((self.out/"NOTICE").read_bytes(),b"not ours")

    def _runner(self, successful):
        subject="rune-compare-native";canonical=self.root/"examples/rust"/subject;canonical.mkdir(parents=True)
        args=SimpleNamespace(project_root=self.root,manifest=canonical/"Cargo.toml",subject=subject,
                             binary="RuneCompareNative.exe",shared=self.root,out_leaf=self.out/"RuneCompareNative.exe")
        args.manifest.write_text("[package]\n",encoding="utf-8")
        driver=self.root/"mock-cargo.py"
        driver.write_text('''import json,sys
from pathlib import Path
a=sys.argv; out=Path(a[a.index("--target-dir")+1])/a[a.index("--target")+1]/"release"/(a[a.index("--bin")+1]+".exe")
assert "--locked" in a and "--release" in a and "--message-format=json" in a
out.parent.mkdir(parents=True);out.write_bytes(b"exact compiler leaf")
for pkg in ("only-this-example","fresh-root"):
 print(json.dumps({"reason":"compiler-artifact","package_id":pkg,"manifest_path":a[a.index("--manifest-path")+1],"profile":{"test":False},"target":{"name":out.stem,"kind":["bin"]},"executable":str(out),"filenames":[str(out)]}))
print(json.dumps({"reason":"build-finished","success":''' + str(successful) + '''}))
''',encoding="utf-8")
        observed=[]
        def md(a, out): out.write_text('{"resolve":{"root":"fresh-root"}}',encoding="utf-8")
        def collect(a, dest, meta, records, leaves):
            self.assertEqual(a.subject,subject);self.assertEqual([p.read_bytes() for p in leaves],[b"exact compiler leaf"])
            observed.extend(json.loads(l)["package_id"] for l in records.read_text().splitlines())
        with patch.object(win,"cargo_base",return_value=[sys.executable,str(driver)]), \
             patch.object(win,"metadata",side_effect=md), patch.object(win,"collect",side_effect=collect):
            if successful:win.standalone(args)
            else:
                with self.assertRaisesRegex(ValueError,"did not finish"):win.standalone(args)
        return observed,args.out_leaf

    def test_independent_cargo_messages_and_frozen_leaf(self):
        observed,out=self._runner(True)
        self.assertEqual(observed,["only-this-example","fresh-root"]);self.assertEqual(out.read_bytes(),b"exact compiler leaf")

    def test_failed_link_never_records_or_installs(self):
        observed,out=self._runner(False);self.assertEqual(observed,[]);self.assertFalse(out.exists())


if __name__=="__main__":
    unittest.main()
