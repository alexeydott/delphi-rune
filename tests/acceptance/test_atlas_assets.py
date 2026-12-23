"""Regression tests for the shipped Atlas gallery. Run: python -B tests/acceptance/test_atlas_assets.py"""
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import atlas_assets as assets


class AtlasResources(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.demo = ROOT / "examples" / "pascal" / "RuneGuiDemo"
        cls.plan = assets.source_plan(cls.demo)
        cls.scratch_parent = assets.plain_path(ROOT / "target")
        cls.scratch_parent.mkdir(exist_ok=True)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="atlas-resource-test-", dir=self.scratch_parent)
        self.temp = Path(tmp.name).resolve(strict=True)
        self.assertEqual(self.temp.parent, self.scratch_parent)
        self.addCleanup(tmp.cleanup)

    def test_exact_stage_and_repeat(self):
        folder = self.temp / "atlas-samples"
        assets.copy_stage(folder, self.plan)
        expected = {"atlas-ribbon.xml", "sample.atlas.json", "observatory-transit.mp4"}
        expected.update(f"{key}.png" for key in assets.KEYS)
        expected.update(f"thumbs/{key}.png" for key in assets.KEYS)
        self.assertEqual(assets.contents(folder), expected)
        stamps = {r: (folder/r).stat().st_mtime_ns for r in expected}
        assets.copy_stage(folder, self.plan)
        self.assertEqual(stamps, {r: (folder/r).stat().st_mtime_ns for r in expected})
        assets.verify_stage(folder, self.plan)

    def test_swapped_thumbnails_do_not_pass_pixel_oracle(self):
        original = self.plan["alpine.png"].read_bytes()
        with self.assertRaisesRegex(ValueError, "wrong thumbnail pixel"):
            assets.verify_pixels(original, self.plan["thumbs/polar.png"].read_bytes(), "alpine")
        with self.assertRaisesRegex(ValueError, "expected 240x125"):
            assets.verify_pixels(original, original, "alpine")
        broken = bytearray(self.plan["thumbs/alpine.png"].read_bytes())
        broken[47] ^= 0x10
        with self.assertRaisesRegex(ValueError, "CRC"):
            assets.verify_pixels(original, broken, "alpine")

    def test_ribbon_tag_order_duplicates_and_labels(self):
        source = self.plan["atlas-ribbon.xml"].read_bytes()
        for change in ("wrong-tag", "wrong-id", "reordered", "duplicate", "absent-label"):
            with self.subTest(change=change):
                tree = ET.fromstring(source)
                gallery = next(e for e in tree.iter() if e.get("id") == "studyGallery")
                items = [e for e in gallery if e.tag.rsplit("}",1)[-1] == "item"]
                if change == "wrong-tag": items[0].set("tag", "polar")
                elif change == "wrong-id": items[0].set("id", "polar")
                elif change == "reordered":
                    gallery.remove(items[0]); gallery.append(items[0])
                elif change == "duplicate": gallery.append(items[0])
                else: items[0].set("label", " ")
                with self.assertRaises(ValueError):
                    assets.check_ribbon(ET.tostring(tree))

    def test_missing_stale_unknown_and_non_destructive_staging(self):
        folder = self.temp / "atlas-samples"
        assets.copy_stage(folder, self.plan)
        stale = folder / "thumbs" / "alpine.png"
        stale.write_bytes(self.plan["thumbs/polar.png"].read_bytes())
        with self.assertRaisesRegex(ValueError, "differs"):
            assets.verify_stage(folder, self.plan)
        stale.unlink()
        with self.assertRaisesRegex(ValueError, "missing"):
            assets.verify_stage(folder, self.plan)
        extra = folder / "personal.txt"
        extra.write_bytes(b"untouched")
        with self.assertRaisesRegex(ValueError, "Unexpected files"):
            assets.copy_stage(folder, self.plan)
        self.assertEqual(extra.read_bytes(), b"untouched")
        self.assertFalse(stale.exists())

    def test_replacing_known_stale_file_preserves_external_hardlink(self):
        folder = self.temp / "atlas-samples"
        (folder / "thumbs").mkdir(parents=True)
        other = self.temp / "unrelated.png"
        other.write_bytes(b"untouched")
        dest = folder / "thumbs" / "polar.png"
        try:
            os.link(other, dest)
        except (NotImplementedError, OSError) as exc:
            self.skipTest(f"hard links unavailable in test filesystem: {exc}")
        assets.copy_stage(folder, self.plan)
        self.assertEqual(other.read_bytes(), b"untouched")
        self.assertEqual(dest.read_bytes(), self.plan["thumbs/polar.png"].read_bytes())
        self.assertFalse(dest.samefile(other))

    def copy_source_fixture(self):
        (self.temp / "assets").mkdir()
        for f in self.plan.values():
            shutil.copyfile(f, self.temp / "assets" / f.name)
        # The checked-in sample pin belongs to its real Delphi owner, not to the
        # runtime directory; the owner source itself never belongs in the package.
        shutil.copyfile(self.demo/"RuneObservatory.pas", self.temp/"RuneObservatory.pas")

    def test_clip_pin_rejects_replaced_bytes_and_outdated_owner(self):
        self.copy_source_fixture()
        clip = self.temp / "assets" / "observatory-transit.mp4"
        source = self.temp/"RuneObservatory.pas"
        original, owner = clip.read_bytes(), source.read_bytes()
        clip.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
        with self.assertRaisesRegex(ValueError, "Unexpected bytes"):
            assets.source_plan(self.temp)
        clip.write_bytes(original)
        pinned = assets.CLIP_SHA.encode("ascii")
        self.assertIn(pinned, owner)
        source.write_bytes(owner.replace(pinned, b"0"*len(pinned)))
        with self.assertRaisesRegex(ValueError, "owner and package disagree"):
            assets.source_plan(self.temp)

    def test_starter_embeds_matching_original(self):
        self.copy_source_fixture()
        starter = self.temp / "assets" / "sample.atlas.json"
        doc = json.loads(starter.read_bytes())
        doc["cards"][0]["png"] = doc["cards"][1]["png"]
        starter.write_text(json.dumps(doc), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "starter embeds a different image"):
            assets.source_plan(self.temp)


if __name__ == "__main__":
    unittest.main()
