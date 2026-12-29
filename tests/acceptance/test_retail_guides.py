"""Offline release regression: runtime guide links must resolve on both platforms."""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import stage_retail_guides as guides


# Independent exact shipping guide roster. Do not silently accept a shorter
# set by comparing only the count derived by the stage writer itself.
EXPECTED_GUIDES = (
    "RIBBON-UI RIBBON-EDITORS RIBBON-EDITORS-PASCAL RIBBON-SURFACES "
    "RIBBON-COMMANDS-PASCAL RIBBON-SEARCH-PASCAL RIBBON-MFC-RESOURCES "
    "CONTROLS-WAVE4 CONTROLS-PASCAL CONTROLS-WAVE5 CONTROLS-RICH-PASCAL "
    "OBSERVATORY THEMES EMBEDDED-CONTROLS HOST-CONTROLLER PROJECTION "
    "VCL-MIGRATION MVVM INTEGRATED-OWNER-HEADER-DEV"
).split()
EXPECTED_GUIDES = tuple(name + ".md" for name in EXPECTED_GUIDES)


class RetailGuideTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "source"
        self.out = Path(temp.name) / "out" / "docs"
        (self.root / "docs").mkdir(parents=True)
        for name in guides.GUIDES:
            (self.root / "docs" / name).write_text("# Test\n", encoding="utf-8")
        (self.root / "docs" / "PRIVATE-SDK.md").write_text("## Start\n", encoding="utf-8")
        self.source = self.root / "docs" / "EMBEDDED-CONTROLS.md"
        self.source.write_text("# Test\n[SDK](PRIVATE-SDK.md#start) [ordinary](THEMES.md#test)\n"
                               "`[literal](absent.pas)`\n~~~pascal\n[literal](absent.pas)\n~~~\n", encoding="utf-8")

    def read(self):
        return (self.out / self.source.name).read_text(encoding="utf-8")

    def test_archive_without_pin_and_explicit_pin(self):
        self.assertEqual(guides.stage(self.root, self.out), EXPECTED_GUIDES)
        self.assertIn("source repository: `docs/PRIVATE-SDK.md#start`", self.read())
        self.assertIn("[ordinary](THEMES.md#test)", self.read())
        self.assertEqual(self.read().count("[literal](absent.pas)"), 2)
        guides.stage(self.root, self.out, "a" * 40)
        self.assertIn(guides.REPOSITORY + "a" * 40 + "/docs/PRIVATE-SDK.md#start", self.read())
        with self.assertRaisesRegex(ValueError, "40-hex"):
            guides.stage(self.root, self.out, "main")

    @unittest.skipUnless(shutil.which("git"), "requires a local git binary")
    def test_checkout_exact_commit_and_untracked_reference(self):
        def run(*args):
            return subprocess.check_output(["git", "-C", str(self.root), *args])
        run("init", "--quiet")
        run("add", "docs")
        run("-c", "user.name=Retail test", "-c", "user.email=local@example.invalid",
            "-c", "commit.gpgsign=false", "commit", "-qm", "test fixture")
        head = run("rev-parse", "HEAD").decode().strip()
        (self.root / "docs" / "draft.pas").write_text("unit draft;\n", encoding="utf-8")
        with self.source.open("a", encoding="utf-8") as f:
            f.write("[uncommitted](draft.pas)\n")
        guides.stage(self.root, self.out)
        self.assertIn(guides.REPOSITORY + head + "/docs/PRIVATE-SDK.md#start", self.read())
        self.assertIn("source repository: `docs/draft.pas`", self.read())
        with self.assertRaisesRegex(ValueError, "differs"):
            guides.stage(self.root, self.out, "1" * 40)

    def test_missing_and_external_path_refused_without_output(self):
        for link in ("missing.pas", "../../outside.pas", "file:///C:/bad.pas"):
            with self.subTest(link=link):
                self.source.write_text(f"[bad]({link})", encoding="utf-8")
                with self.assertRaises(ValueError):
                    guides.stage(self.root, self.out)
                self.assertFalse(self.out.exists())

    def test_real_guides_on_both_build_paths(self):
        names = guides.stage(ROOT, self.out)
        self.assertEqual(names, EXPECTED_GUIDES)
        self.assertIn("(INTEGRATED-OWNER-HEADER-DEV.md)", (self.out / "VCL-MIGRATION.md").read_text(encoding="utf-8"))
        self.assertIn("MVVM.md", names)
        self.assertTrue(all((self.out / n).is_file() for n in names))
        # Independently follow every relative Markdown file link in the built docs, not just
        # the known B8 examples. Current retained guide anchors have plain-English headings.
        from urllib.parse import urlsplit
        for name in names:
            text = (self.out / name).read_text(encoding="utf-8")
            for raw in re.findall(r"\[[^\]\n]+\]\(([^ )\n]+)\)", text):
                url = urlsplit(raw)
                if url.scheme or not url.path:
                    continue
                target = self.out / url.path
                self.assertTrue(target.is_file(), f"{name}: {raw}")
                if url.fragment:
                    headings = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in
                                re.findall(r"^#{1,6}\s+(.+)$", target.read_text(encoding="utf-8"), flags=re.M)}
                    self.assertIn(url.fragment, headings, f"{name}: {raw}")
        for name in ("CONTROLS-PASCAL.md", "CONTROLS-RICH-PASCAL.md"):
            self.assertNotIn("](PRIVATE-SDK.md#", (self.out / name).read_text(encoding="utf-8"))
            self.assertIn("PRIVATE-SDK.md#start-without-an-ide-project", (self.out / name).read_text(encoding="utf-8"))
        self.assertNotIn("](../", (self.out / "EMBEDDED-CONTROLS.md").read_text(encoding="utf-8"))
        for name in ("build-all-win64.ps1", "build-linux.sh"):
            self.assertIn("ci/stage_retail_guides.py", (ROOT / name).read_text(encoding="utf-8-sig"))


if __name__ == "__main__":
    unittest.main()
