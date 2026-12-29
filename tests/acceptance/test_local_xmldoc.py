"""Tests for local compiler documentation and the retail/SDK boundary."""
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/"ci"))
import verify_delphi_xmldoc as audit


class LocalHelpTests(unittest.TestCase):
    def setUp(self):
        t = ROOT/"target"
        t.mkdir(exist_ok=True)
        self.owner = tempfile.TemporaryDirectory(dir=t)
        self.addCleanup(self.owner.cleanup)
        self.work = Path(self.owner.name)
        self.sources = self.work/"delphi"
        self.sources.mkdir()
        (self.sources/"Example.pas").write_text(
            "unit Example;\ninterface\n/// <summary>Ordered entries.</summary>\n"
            "TEntries = array of string;\nimplementation\nend.\n", encoding="utf-8")
        self.xml = self.work/"Example.xml"

    def compile_shape(self, body):
        self.xml.write_text('<namespace name="Example" platform="Win64">'+body+'</namespace>')
        return audit.audit_file(self.xml, self.sources)

    def test_overload_not_satisfied_by_other_declaration_or_inherited_member(self):
        doc = "<devnotes><summary>Convert text.</summary></devnotes>"
        base = ('<class name="TExample" file="Example.pas">' + doc +
                '<ancestor><methodref name="Convert" visibility="public"/></ancestor>'
                '<function name="Convert" visibility="public" file="Example.pas">'+doc+'</function>'
                '<function name="Convert" visibility="public" file="Example.pas">{}</function></class>')
        with self.assertRaisesRegex(ValueError, "TExample.Convert"):
            self.compile_shape(base.format(""))
        self.assertEqual((3,0),self.compile_shape(base.format(doc)))

    def test_alias_notes_must_be_immediately_attached_to_current_source(self):
        node = '<array name="TEntries" file="Example.pas"/>'
        top = '<class name="TExample" file="Example.pas"><devnotes><summary>Owner.</summary></devnotes></class>'
        self.assertEqual((1,1),self.compile_shape(top+node))
        p=self.sources/"Example.pas"
        p.write_text(p.read_text().replace("TEntries =", "TOther= Integer;\nTEntries ="), encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"TEntries"): self.compile_shape(top+node)

    def test_fpc_only_visibility_and_focus_hooks_have_attached_source_docs(self):
        # These hooks are real LCL declarations but cannot appear in DCC64 XML.
        source = (ROOT / "delphi/RuneEmbeddedLcl.pas").read_text(encoding="utf-8-sig")
        for name in ("VisibleChanged", "CMShowingChanged", "EnabledChanged", "OnEnter", "OnExit"):
            with self.subTest(name=name):
                self.assertIn(name, audit.FPC_SOURCE_ONLY["RuneEmbeddedLcl"])
                audit.check_note(audit.source_note(source, name), "RuneEmbeddedLcl." + name)
        detached, count = re.subn(
            r"(?mi)^([ \t]*)procedure\s+VisibleChanged\s*;\s*override\s*;",
            lambda m: m[1] + "procedure OtherHook;\n" + m[0], source)
        self.assertEqual(1, count, "the negative test must detach an actual declaration")
        with self.assertRaisesRegex(ValueError, "VisibleChanged"):
            audit.source_note(detached, "VisibleChanged")

    def test_shared_wire_unit_requires_win64_and_fpc_only_declarations(self):
        from unittest.mock import patch
        shared = self.work / "mixed"
        shared.mkdir()
        unit = "RuneWireUtf8"
        src = shared / (unit + ".pas")
        source = (ROOT / "delphi" / src.name).read_text(encoding="utf-8-sig")
        src.write_text(source, encoding="utf-8")
        xml = self.work / (unit + ".xml")
        summary = "<devnotes><summary>Encode wire text.</summary></devnotes>"
        shape = ('<namespace name="RuneWireUtf8" platform="Win64">'
                 '<function name="WireEncode" file="RuneWireUtf8.pas">{}</function></namespace>')
        xml.write_text(shape.format(summary), encoding="utf-8")
        # Isolate this shared unit without hiding future additions to its FPC surface.
        names = audit.FPC_MEMBERS_IN_SHARED_UNITS[unit]
        self.assertTrue({"TryRuneUtf8Path", "WireJsonUtf8", "WireJsonString"} <= set(names))
        with (patch.dict(audit.FPC_SOURCE_ONLY, clear=True), patch.dict(audit.SOURCE_SYNONYMS, clear=True),
              patch.dict(audit.FPC_MEMBERS_IN_SHARED_UNITS, {unit: names}, clear=True)):
            result = audit.check_coverage(self.work, shared, [unit])
            self.assertEqual(1, result["compiled_declaration_summaries"])
            self.assertEqual(len(names), result["fpc_only_source_summaries"])
            xml.write_text(shape.format(""), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "RuneWireUtf8.WireEncode"):
                audit.check_coverage(self.work, shared, [unit])
            xml.write_text(shape.format(summary), encoding="utf-8")
            src.write_text(source.replace("function TryRuneUtf8Path(",
                                          "procedure Unrelated;\nfunction TryRuneUtf8Path(", 1), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "TryRuneUtf8Path"):
                audit.check_coverage(self.work, shared, [unit])

    def test_unknown_or_duplicate_parameter_rejected(self):
        method=('<procedure name="Notify" file="Example.pas"><devnotes><summary>Notify owner.</summary>{}'
                '</devnotes><parameters><parameter name="Owner"/></parameters></procedure>')
        for bad in ('<param name="Wrong">...</param>', '<param name="Owner">x</param><param name="Owner">y</param>'):
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "param"):
                self.compile_shape(method.format(bad))
        self.assertEqual((1,0), self.compile_shape(method.format('<param name="Owner">Recipient.</param>')))

    def test_detail_family_help_and_semantic_receipt_are_in_current_build(self):
        script = (ROOT / "build-delphi-docs.ps1").read_text(encoding="utf-8-sig")
        required = {
            "RuneIntegratedDetailTreeLane": ("TRuneIntegratedDetailTreeLane", "Pump", "RequestClose"),
            "RuneIntegratedDetailTreeV2Selection": ("TRuneDetailTreeV2Selection", "TRuneDetailTreeV2Family", "AddSettledMount"),
            "RuneIntegratedHeaderModel": ("TRuneDetailTreeV2Witness", "TRuneDetailTreeV2Snapshot", "TRuneDetailTreeV2FamilyState"),
            "RuneIntegratedGridController": ("AttachCustodialPagedFacetFilters", "EnableDetailTree", "EnableDetailTreeV2", "ReadDetailTreeV2SelectionAfter"),
            "RuneHostController": ("RegisterIntegratedDetailTreeV2Transport", "EndIntegratedDetailTreeV2LeafTerminal"),
        }
        for unit, names in required.items():
            block = re.search(r"(?ms)^    " + unit + r" = @\((.*?)\)(?=\s*(?:\n    [A-Za-z_]|\n}))", script)
            self.assertIsNotNone(block, unit)
            for name in names:
                self.assertIn("'" + name + "'", block[1], unit)
        self.assertIn("tools/generate_sdk_contract.py", script)
        self.assertIn("RUNE_SDK_CONTRACT_HEX", script)
        self.assertIn("sdk_contract=$docContractAfter", script)
        self.assertLess(script.index("$docContractBefore = Get-RuneDocContract"), script.index("Invoke-RuneDelphiWin64Build"))
        self.assertLess(script.index("$docContractAfter = Get-RuneDocContract"), script.index("Copy-Item -LiteralPath $file.FullName"))

    def test_actual_index_contains_no_compiler_help_or_local_receipt(self):
        data=subprocess.check_output(["git","-C",str(ROOT),"ls-files","-z"]).split(b"\x00")
        for raw in filter(None,data):
            path=raw.decode()
            self.assertNotEqual(Path(path).name.lower(),"dcc-inputs.json",path)
            if path.lower().endswith(".xml"):
                blob=subprocess.check_output(["git","-C",str(ROOT),"show",":"+path])
                root=ET.fromstring(blob)
                self.assertFalse(root.tag=="namespace" and "platform" in root.attrib,
                                 f"Compiler output is tracked: {path}")

    @unittest.skipUnless(os.name=="nt" and shutil.which("pwsh"), "requires Windows PowerShell/Core filesystem")
    def test_fresh_install_and_previous_migration(self):
        # Exercise the very functions invoked by the installer, not simulated hash logic.
        src = self.sources/"RuneBridge.pas"
        src.write_text("unit RuneBridge; interface implementation end.")
        env = dict(os.environ, XMLDOC_TEST_ROOT=str(self.work))
        command = r"""
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. './ci/retail-xmldoc.ps1'
$root=$env:XMLDOC_TEST_ROOT
$b=Get-RuneRealChildDirectory $root 'build'
$out=Get-RuneRealChildDirectory $b 'win64'
if(@(Save-RunePreviousXmlDoc $root $out).Count -ne 0){throw 'Fresh installation unexpectedly has help'}
$docs=Get-RuneRealChildDirectory $out 'docs'
$nested=Get-RuneRealChildDirectory $docs 'xml'
$layouts=Get-RuneRealChildDirectory $out 'ribbon-samples'
[IO.File]::WriteAllText((Join-Path $docs 'guide.md'),'# Authored help')
[IO.File]::WriteAllText((Join-Path $nested 'RuneBridge.xml'),'<namespace name="RuneBridge" platform="Win64"/>')
[IO.File]::WriteAllText((Join-Path $nested 'dcc-inputs.json'),'{"format":1,"compiler":"DCC64","platform":"Win64","pascal_sources":{},"xml":{}}')
[IO.File]::WriteAllText((Join-Path $layouts 'demo.xml'),'<customUI/>')
$unknown=Join-Path $docs 'User.xml'
[IO.File]::WriteAllText($unknown,'<my-notes/>')
$refused=$false
try{Save-RunePreviousXmlDoc $root $out}catch{$refused=$true}
if(-not $refused -or -not (Test-Path -LiteralPath $unknown)){throw 'Unknown XML not protected'}
Remove-Item -LiteralPath $unknown
$refused=$false
try{Assert-RuneRetailDocs $out}catch{$refused=$true}
if(-not $refused){throw 'Nested compiler files were allowed to ship'}
$records=@(Save-RunePreviousXmlDoc $root $out)
if($records.Count -ne 2){throw 'Missing compiler artifacts'}
Remove-RuneArchivedDocCopies $records
Assert-RuneRetailDocs $out
foreach($row in $records){if((Test-Path -LiteralPath $row.Source) -or (Get-FileHash -LiteralPath $row.Saved).Hash -ine $row.Hash){throw 'Archive mismatch'}}
if(-not (Test-Path -LiteralPath (Join-Path $layouts 'demo.xml'))){throw 'Authored layout lost'}
if(@(Save-RunePreviousXmlDoc $root $out).Count -ne 0){throw 'Migration not idempotent'}
$row=$records[0];$original=Get-Item -LiteralPath (Join-Path $layouts 'demo.xml')
Assert-RuneRetailManifestEntry 'ribbon-samples/ribbon-sample-icons.xml' $original
foreach($bad in @('ribbon-samples/ribbon-sample-temp.json','ribbon-samples/ribbon-sample-untracked.txt','licenses/RuneBridge.xml','ribbon-samples/RuneBridge.xml','docs/Api.xml')){
    $refused=$false;try{Assert-RuneRetailManifestEntry $bad $original}catch{$refused=$true}
    if(-not $refused){throw "Unexpected release entry accepted: $bad"}
}
$compiled=$records|Where-Object {$_.Saved.EndsWith('.xml')}|Select-Object -First 1
$refused=$false;try{Assert-RuneRetailManifestEntry 'atlas-samples/atlas-ribbon.xml' (Get-Item -LiteralPath $compiled.Saved)}catch{$refused=$true}
if(-not $refused){throw 'Compiler XML disguised as an authored layout was accepted'}
$fixture=Join-Path $root 'tests/fixtures/mfc-ribbon-fbx/converted.json'
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $fixture))
Copy-Item -LiteralPath './tests/fixtures/mfc-ribbon-fbx/converted.json' -Destination $fixture
$stale=Join-Path $layouts 'ribbon-sample-mfc-fbx.json'
[IO.File]::WriteAllText($stale,'not a known report')
$refused=$false;try{Get-RuneSupersededRibbonReport $root $out}catch{$refused=$true}
if(-not $refused -or -not (Test-Path -LiteralPath $stale)){throw 'Unknown report not preserved'}
Copy-Item -LiteralPath $fixture -Destination $stale -Force
$refused=$false;try{Assert-RuneRetailManifestEntry 'ribbon-samples/ribbon-sample-mfc-fbx.json' (Get-Item -LiteralPath $stale)}catch{$refused=$true}
if(-not $refused){throw 'Obsolete FBX conversion report accepted'}
$prior=@(Get-RuneSupersededRibbonReport $root $out)
Remove-RuneArchivedDocCopies $prior
if((Test-Path -LiteralPath $stale) -or -not (Test-Path -LiteralPath $fixture -PathType Leaf)){throw 'Recognized report not safely retired'}
$receipt=$records|Where-Object {$_.Saved.EndsWith('.json')}|Select-Object -First 1
$refused=$false;try{Assert-RuneRetailManifestEntry 'ribbon-samples/dcc-inputs.json' (Get-Item -LiteralPath $receipt.Saved)}catch{$refused=$true}
if(-not $refused){throw 'Hidden local receipt was accepted'}
"""
        subprocess.run(["pwsh","-NoProfile","-Command",command], env=env, cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
