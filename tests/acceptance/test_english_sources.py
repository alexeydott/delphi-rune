"""Language guard regression tests; Unicode examples are escaped intentionally."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ci.check_english_sources import has_cyrillic, in_scope


class EnglishSourcePolicy(unittest.TestCase):
    def test_plain_and_encoded_cyrillic(self):
        self.assertTrue(has_cyrillic("Text = '\u0410'", ".pas"))
        self.assertTrue(has_cyrillic("Text = #1043#1086", ".fmx"))
        self.assertTrue(has_cyrillic("Text = #$0410", ".pas"))
        self.assertTrue(has_cyrillic("label='&#x0410;'", ".xml"))
        self.assertTrue(has_cyrillic("label='&#1040;'", ".xml"))
        self.assertTrue(has_cyrillic(r'{"label":"\u0410"}', ".json"))

    def test_english_and_non_cyrillic_symbols(self):
        self.assertFalse(has_cyrillic("Text = 'Save \u2192'", ".fmx"))
        self.assertFalse(has_cyrillic("#32#65#$20", ".pas"))
        self.assertFalse(has_cyrillic("Price: 1040", ".md"))
        self.assertFalse(has_cyrillic(r'{"label":"\u2192"}', ".json"))

    def test_scope(self):
        for path in ("README.md", "docs/THEMES.md", "tests/GALLERY-DRAG.md",
                     "delphi/demo/RuneGuiDemo/RuneAtlasView.fmx",
                     "delphi/demo/RuneRibbonGallery/samples/commands.xml",
                     "benchmarks/render-stress/main.rs", "build-win64.ps1",
                     ".github/workflows/release-bridge.yml"):
            self.assertTrue(in_scope(path), path)
        for path in ("tests/ru-signs-font/specimen.html", "demos/rusigns-native/src/view.rs",
                     "delphi/demo/RuneSignsBridge/RuneSignWindow.pas",
                     "delphi/demo/RuneSignsFmx/RuSignsFmxView.pas",
                     "delphi/demo/shared/RuneSignCatalog.pas",
                     "src/bridge_tests.rs", "tests/acceptance/UnicodeProbe.dpr",
                     "benchmarks/rune-compare/rune-live-render.patch",
                     "delphi/demo/RuneRibbonGallery/samples/source.mfcribbon-ms"):
            self.assertFalse(in_scope(path), path)


if __name__ == "__main__":
    unittest.main()
