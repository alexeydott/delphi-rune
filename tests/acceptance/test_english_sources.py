"""Language guard regression tests; Unicode examples are escaped intentionally."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ci.check_english_sources import has_cyrillic, in_scope, ribbon_caption_findings


class EnglishSourcePolicy(unittest.TestCase):
    def test_plain_and_encoded_cyrillic(self):
        self.assertTrue(has_cyrillic("Text = '\u0410'", ".pas"))
        self.assertTrue(has_cyrillic("Text = #1043#1086", ".fmx"))
        self.assertTrue(has_cyrillic("Caption = #1043#1086", ".lfm"))
        self.assertTrue(has_cyrillic("Caption = '\u0410'", ".lfm"))
        self.assertTrue(has_cyrillic("Text = #$0410", ".pas"))
        self.assertTrue(has_cyrillic("label='&#x0410;'", ".xml"))
        self.assertTrue(has_cyrillic("label='&#1040;'", ".xml"))
        self.assertTrue(has_cyrillic("&#x0410;", ".md"))
        self.assertTrue(has_cyrillic("<Name>&#1040;</Name>", ".dproj"))
        self.assertTrue(has_cyrillic(r'{"label":"\u0410"}', ".json"))
        self.assertTrue(has_cyrillic(r'"\u0410"', ".c"))
        self.assertTrue(has_cyrillic(r'"\u{0410}"', ".rs"))
        self.assertTrue(has_cyrillic(r'"\U00000410"', ".py"))

    def test_english_and_non_cyrillic_symbols(self):
        self.assertFalse(has_cyrillic("Text = 'Save \u2192'", ".fmx"))
        self.assertFalse(has_cyrillic("#32#65#$20", ".pas"))
        self.assertFalse(has_cyrillic("Price: 1040", ".md"))
        self.assertFalse(has_cyrillic(r'{"label":"\u2192"}', ".json"))

    def test_ribbon_caption_language(self):
        self.assertEqual(ribbon_caption_findings('<customUI><button id="Save" label="Save"/></customUI>'), [])
        self.assertEqual(ribbon_caption_findings('<customUI><button id="Save" label="&#x4fdd;&#x5b58;"/></customUI>'), ['Save@label'])
        self.assertEqual(ribbon_caption_findings('<fixture><item label="&#x4fdd;"/></fixture>'), [])

    def test_scope(self):
        for path in ("README.md", "docs/THEMES.md", "tests/GALLERY-DRAG.md",
                     "examples/pascal/RuneGuiDemo/RuneAtlasView.fmx", "examples/pascal/RuneProjectionLcl/ProjectionLclFixture.lfm",
                     "examples/pascal/RuneRibbonGallery/samples/commands.xml",
                     "examples/rust/render-stress/main.rs", "build-win64.ps1",
                     "benchmarks/rune-compare/capture/build.cmd", "benchmarks/rune-compare/capture/main.cpp",
                     "tools/generate_sdk_contract.py", "examples/pascal/RuneSignsOther/invalid.pas",
                     ".github/workflows/release-bridge.yml"):
            self.assertTrue(in_scope(path), path)
        for path in ("tests/ru-signs-font/specimen.html", "examples/rust/rusigns-native/src/view.rs",
                     "examples/pascal/RuneSignsBridge/RuneSignWindow.pas",
                     "examples/pascal/RuneSignsFmx/RuSignsFmxView.pas",
                     "examples/pascal/shared/RuneSignCatalog.pas",
                     "src/bridge_tests.rs", "tests/acceptance/UnicodeProbe.dpr",
                     "benchmarks/rune-compare/rune-live-render.patch",
                     "examples/pascal/RuneRibbonGallery/samples/source.mfcribbon-ms"):
            self.assertFalse(in_scope(path), path)


if __name__ == "__main__":
    unittest.main()
