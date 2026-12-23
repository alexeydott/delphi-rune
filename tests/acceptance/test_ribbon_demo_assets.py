from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
from ribbon_demo_assets import SOURCE, payload


class RibbonPayloadTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.source = Path(temp.name) / "source"
        self.target = Path(temp.name) / "target"
        shutil.copytree(SOURCE, self.source)

    def test_exact_set_never_picks_up_scratch_or_old_diagnostics(self):
        for name in ("ribbon-sample-scratch.xml", "ribbon-sample-extra.txt",
                     "ribbon-sample-mfc-fbx.json", "dcc-inputs.json"):
            (self.source / name).write_text("not for distribution", encoding="utf-8")
        self.assertEqual(payload(self.source, self.target, stage=True), 23)
        self.assertEqual(payload(self.source, self.target, stage=False), 23)
        self.assertEqual(len(list(self.target.glob("*.xml"))), 10)
        self.assertEqual(len(list(self.target.iterdir())), 23)

    def test_existing_extra_is_neither_published_nor_deleted(self):
        self.target.mkdir()
        stray = self.target / "ribbon-sample-local.json"
        stray.write_text("local work", encoding="ascii")
        with self.assertRaisesRegex(ValueError, "Unexpected existing"):
            payload(self.source, self.target, stage=True)
        self.assertEqual(stray.read_text(), "local work")
        self.assertEqual(list(self.target.iterdir()), [stray])

    def test_compiler_xml_is_not_a_ribbon(self):
        (self.source / "ribbon-sample-icons.xml").write_text('<namespace name="Example"/>', encoding="ascii")
        with self.assertRaisesRegex(ValueError, "Not an authored Ribbon layout"):
            payload(self.source, self.target, stage=True)
        self.assertFalse(self.target.exists())


if __name__ == "__main__":
    unittest.main()
