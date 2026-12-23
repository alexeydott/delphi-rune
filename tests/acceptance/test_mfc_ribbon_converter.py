"""MFC Ribbon resource -> Rune RibbonX functional and contract regressions (stdlib only)."""
from __future__ import annotations

import contextlib
import ctypes
import hashlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock
import sys
import xml.etree.ElementTree as ET

from ribbon_wave1_reference import verify_licensed_summary
from ribbon_wave3_reference import verify_licensed

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent / "reference"))
import mfc_ribbon_to_ribbonx as mfc

DEMO = ROOT / "examples" / "pascal" / "RuneRibbonGallery" / "samples"
BASES = {"fbx": (4, 10), "bim": (3, 7), "tulip": (6, 26), "gadgets": (6, 19)}


def sample(name):
    return DEMO / f"ribbon-sample-mfc-{name}.mfcribbon-ms"


def elem(typ, cmd="", text="", rest=""):
    ident = f"<ID><NAME>{cmd}</NAME><VALUE>8000</VALUE></ID>" if cmd else ""
    return f"<ELEMENT><ELEMENT_NAME>{typ}</ELEMENT_NAME>{ident}<TEXT>{text}</TEXT>{rest}</ELEMENT>"


def wrap(body, extra=""):
    return ('<AFX_RIBBON><HEADER><VERSION>1</VERSION></HEADER><RIBBON_BAR>'
            '<CATEGORIES><CATEGORY><NAME>Home</NAME><PANELS><PANEL><NAME>Tools</NAME><ELEMENTS>' + body +
            '</ELEMENTS></PANEL></PANELS></CATEGORY></CATEGORIES>' + extra + '</RIBBON_BAR></AFX_RIBBON>')


def unns(xml):
    root = ET.fromstring(xml)
    for n in root.iter():
        n.tag = n.tag.removeprefix("{" + mfc.NS + "}")
    return root


class ConverterTests(unittest.TestCase):
    def assert_contract(self, root, report):
        ids = [e.get("id") for e in root.findall(".//*[@id]")]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(ids, [n["id"] for n in report["nodes"]])
        self.assertEqual(set(report["counts"]), {e.tag for e in root.findall(".//*[@id]")})
        self.assertLessEqual(len(ids), mfc.MAX_CONTROLS + mfc.MAX_ITEMS)
        for node in root.findall(".//*[@onAction]"):
            self.assertEqual(node.get("onAction"), "MfcCommand")
            self.assertTrue(node.get("tag"))
            self.assertIn(node.tag, ("button", "toggleButton", "dropDown"))
        for split in root.iter("splitButton"):
            self.assertIn(split[0].tag, ("button", "toggleButton"))
            self.assertEqual([x.tag for x in split][1:], ["menu"])

    def test_known_semantic_icons_are_exact_not_bitmap_guesses(self):
        data = wrap(elem("Button", "ID_EDIT_COPY", "Copier", "<INDEX_SMALL>6</INDEX_SMALL>") +
                    elem("Button", "ID_OTHER_COPY", "Copy", "<INDEX_SMALL>6</INDEX_SMALL>") +
                    elem("Button", "ID_FILE_OPEN", "Open")).encode()
        xml, report = mfc.convert(data)
        buttons = unns(xml).findall(".//button")
        self.assertEqual([x.get("imageMso") for x in buttons], ["Copy", None, "FileOpen"])
        by_id = {n["id"]: n for n in report["nodes"]}
        self.assertEqual(by_id[buttons[0].get("id")]["semantic_icon"], "Copy")
        self.assertNotIn("semantic_icon", by_id[buttons[1].get("id")])

    def test_authored_kinds_unicode_mnemonics_repeated_ids(self):
        kids = "<ELEMENTS>" + elem("Button", "ID_REPEAT", "Child") + "</ELEMENTS>"
        static = "<EDIT_BOX>TRUE</EDIT_BOX><ITEMS><ITEM>A&amp;B</ITEM><ITEM>二</ITEM></ITEMS><VALUE>二</VALUE>"
        source = wrap(elem("Button", "ID_REPEAT", "R&amp;&amp;D (&amp;R)", "<ALWAYS_LARGE>TRUE</ALWAYS_LARGE><KEYS>R</KEYS>") +
                      elem("Button_Check", "ID_TOGGLE", "On", "<CHECKED>TRUE</CHECKED>") +
                      elem("Button", "ID_PRIMARY", "Split", "<DEFAULT_COMMAND>TRUE</DEFAULT_COMMAND>" + kids) +
                      elem("Button", "", "Menu", "<DEFAULT_COMMAND>FALSE</DEFAULT_COMMAND>" + kids) +
                      elem("ComboBox", "ID_LIST", "List", static) + elem("Separator"),
                      "<QAT_ELEMENTS><ITEMS><ITEM><ID><NAME>ID_REPEAT</NAME><VALUE>8000</VALUE></ID>"
                      "<VISIBLE>FALSE</VISIBLE></ITEM></ITEMS></QAT_ELEMENTS>")
        xml, r = mfc.convert(source.encode("utf-16"))  # UTF-16 BOM, not only UTF-8 input.
        root = unns(xml)
        self.assert_contract(root, r)
        btn = root.find(".//button[@tag='ID_REPEAT']")
        self.assertEqual(btn.get("label"), "R&D")
        self.assertEqual(btn.get("size"), "large")
        self.assertEqual(btn.get("keytip"), "R")
        self.assertEqual(root.find(".//toggleButton").get("pressed"), "true")
        copies = root.findall(".//*[@onAction][@tag='ID_REPEAT']")
        self.assertEqual(len(copies), 4)
        self.assertEqual(copies[-1].get("visible"), "false")
        self.assertEqual([x.get("label") for x in root.findall(".//item")], ["A&B", "二"])
        self.assertEqual(r["initial_patch"]["controls"][0]["selected_id"], root.findall(".//item")[1].get("id"))
        self.assertTrue({"selection-only", "initial-selection", "qat-as-group"} <= {w["code"] for w in r["warnings"]})
        ids = [x.get("id") for x in root.iter()]
        translated = unns(mfc.convert(source.replace("Home", "Inicio").replace("Child", "Ребёнок").encode())[0])
        self.assertEqual(ids, [x.get("id") for x in translated.iter()])

    def test_unsupported_is_visible_in_report_and_not_executable(self):
        raw = wrap(elem("NotAWidget", "ID_X", "Unknown") + elem("ComboBox", "ID_Y", "Empty") +
                   elem("Label", "", "Caption") + elem("Button", "", "No ID"))
        root, report = mfc.convert(raw.encode())
        self.assertFalse(unns(root).findall(".//*[@onAction][@tag='ID_X']"))
        self.assertEqual(unns(root).find(".//button[@label='Caption']").get("enabled"), "false")
        self.assertTrue({"unsupported-control", "runtime-items", "unbound-command", "label-placeholder"} <=
                        {w["code"] for w in report["warnings"]})
        self.assertEqual(next(w for w in report["warnings"] if w["code"] == "unsupported-control")["mfc_id_name"], "ID_X")

    def test_bad_input_and_bounds(self):
        ok = wrap(elem("Button", "ID_X", "X"))
        for data in (b"<customUI/>", b"<AFX_RIBBON/>", b"<AFX_RIBBON><RIBBON_BAR/><RIBBON_BAR/></AFX_RIBBON>",
                     ("<!DOCTYPE AFX_RIBBON>" + ok).encode("utf-16"), ok.replace("<PANELS>", "<p:PANELS>", 1).encode(),
                     b"x" * (mfc.MAX_INPUT + 1), ok.replace("Home", "X"*2049).encode(),
                     wrap(elem("Button", "ID_X", "X") * 4097).encode(),
                     ("<a>" * 97 + "</a>" * 97).encode(), b"<r>\xff</r>"):
            with self.subTest(length=len(data), prefix=data[:14]):
                with self.assertRaises(mfc.ConversionError):
                    mfc.convert(data)

    def test_source_location_and_projected_depth_limits(self):
        too_long = "x" * 65
        with self.assertRaisesRegex(mfc.ConversionError, "tag/attribute"):
            mfc.convert(wrap("", f"<{too_long}/>").encode())
        # Location links are compact and lazy: the root remains accessible even if
        # an ignored leaf could not be represented in the bounded report.
        tree = parent = ET.Element("root")
        for _ in range(40):
            parent = ET.SubElement(parent, "x" * 60)
        locations = mfc.Locations(tree)
        self.assertEqual(locations[tree], "root")
        with self.assertRaisesRegex(mfc.ConversionError, "source path"):
            _ = locations[parent]
        item = elem("Button", "ID_NEW", "New")
        for _ in range(32):
            item = elem("Button", "", "Menu", "<ELEMENTS>" + item + "</ELEMENTS>")
        with self.assertRaisesRegex(mfc.ConversionError, "32-level"):
            mfc.convert(wrap(item).encode())

    def test_cli_writes_and_rejects_alias_or_bad_source_without_truncating(self):
        files = os.environ.get("MFC_RIBBON_TEST_TMP")
        with tempfile.TemporaryDirectory(dir=files) as temp, contextlib.redirect_stderr(io.StringIO()):
            src, xml, report = [Path(temp) / name for name in ("source.xml", "converted.xml", "report.json")]
            src.write_bytes(wrap(elem("Button", "ID_SAVE", "Save")).encode())
            self.assertEqual(mfc.main([str(src), "-o", str(xml), "--report", str(report)]), 0)
            expected = xml.read_bytes()
            self.assertEqual(unns(expected).tag, "customUI")
            self.assertEqual(json.loads(report.read_bytes())["schema"], 1)
            self.assertEqual(mfc.main([str(src), "-o", str(src)]), 2)
            self.assertEqual(mfc.main([str(src), "-o", str(xml), "--report", str(xml)]), 2)
            previous_report = report.read_bytes()
            src.write_bytes(wrap(elem("Button", "ID_NEW", "Different")).encode())
            with mock.patch.object(mfc.os, "replace", side_effect=PermissionError("XML locked")):
                self.assertEqual(mfc.main([str(src), "-o", str(xml), "--report", str(report)]), 2)
            self.assertEqual(report.read_bytes(), previous_report)
            self.assertEqual(xml.read_bytes(), expected)
            self.assertEqual({p.name for p in Path(temp).iterdir()}, {src.name, xml.name, report.name})
            src.write_bytes(b"<broken>")
            self.assertEqual(mfc.main([str(src), "-o", str(xml), "--report", str(report)]), 2)
            self.assertEqual(xml.read_bytes(), expected)

    def test_real_licensed_sources_categories_panels_ids_and_semantics(self):
        for name, (cats, panels) in BASES.items():
            with self.subTest(name=name):
                data = sample(name).read_bytes()
                xml, report = mfc.convert(data)
                self.assertEqual(mfc.convert(data), (xml, report))
                self.assertEqual((report["source_categories"], report["source_panels"]), (cats, panels))
                root = unns(xml)
                self.assert_contract(root, report)
                self.assertGreater(len(report["bitmap_resources"]), 0)
                self.assertTrue(root.findall(".//button[@onAction]"))
                self.assertEqual(len(root.findall(".//tab")), cats + 1)
                self.assertIn("image-indices", {w["code"] for w in report["warnings"]})
                if name == "fbx":
                    self.assertEqual(len(root.findall(".//toggleButton")), 12)
                    self.assertGreaterEqual(len(root.findall(".//dropDown/item")), 4)
                if name == "tulip":
                    self.assertEqual(sum(w["code"] == "context-as-tab" for w in report["warnings"]), 4)
                    cmds = [e.get("tag") for e in root.findall(".//*[@onAction]")]
                    self.assertGreater(len(cmds), len(set(cmds)))
                if name == "gadgets":
                    self.assertGreater(len(root.findall(".//item")), 30)
                    self.assertGreaterEqual(len(root.findall(".//splitButton")), 3)
                    self.assertIn("unsupported-control", {w["code"] for w in report["warnings"]})

    def test_tulip_contexts_hidden_by_default_but_available_to_gallery(self):
        data = sample("tulip").read_bytes()
        base, r = mfc.convert(data)
        preview, pr = mfc.convert(data, show_contexts=True)
        self.assertNotEqual(base, preview)
        self.assertFalse(r["show_contexts"])
        self.assertTrue(pr["show_contexts"])
        contexts = [n for n in r["nodes"] if n["role"] == "context-category"]
        self.assertEqual(len(contexts), 4)
        original = unns(base)
        shown = unns(preview)
        for c in contexts:
            self.assertTrue(c["context_id_name"] or c["context_id_value"])
            q = ".//tab[@id='%s']" % c["id"]
            self.assertEqual(original.find(q).get("visible"), "false")
            self.assertNotEqual(shown.find(q).get("visible"), "false")
        self.assertEqual(r["source_sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual(pr["ribbonx_sha256"], hashlib.sha256(preview).hexdigest())

    def test_fbx_english_gallery_localizes_only_display_properties(self):
        sys.path.insert(0, str(ROOT / "tools"))
        try:
            from localize_fbx_gallery import project
        finally:
            sys.path.pop(0)
        raw = (ROOT / "tests/fixtures/mfc-ribbon-fbx/converted.xml").read_bytes()
        installed = sample("fbx").with_suffix(".xml").read_bytes()
        self.assertEqual(project(raw), installed)
        with self.assertRaises(ValueError):
            project(raw + b" ")
        expected, shown = list(ET.fromstring(raw).iter()), list(ET.fromstring(installed).iter())
        self.assertEqual(len(expected), len(shown))
        updated = 0
        for old, new in zip(expected, shown):
            self.assertEqual((old.tag, old.text, old.tail, set(old.attrib)),
                             (new.tag, new.text, new.tail, set(new.attrib)))
            for key, original in old.attrib.items():
                translated = new.attrib[key]
                if original == translated:
                    continue
                self.assertIn(key, {"label", "otherLabel", "recentLabel"})
                self.assertTrue(translated.isascii() and translated.strip())
                updated += 1
        self.assertEqual(updated, 64)
        self.assertTrue(installed.isascii())
        items = {n.get("id"): n for n in shown if "id" in n.attrib}
        self.assertEqual(items["mfc_c3"].get("label"), "Effects")
        self.assertEqual(items["mfc_c3_p3_e2_i2"].get("label"), "Reflection")
        self.assertEqual(items["mfc_c1_p3_e2"].get("otherLabel"), "Other...")
        self.assertEqual(items["mfc_aux_file_page"].get("recentLabel"), "Recent documents")

    def test_shipped_conversions_match_frozen_reference_outside_declared_wave_deltas(self):
        for name in BASES:
            with self.subTest(name=name):
                raw = sample(name).read_bytes()
                golden = ((ROOT / "tests/fixtures/mfc-ribbon-fbx/converted") if name == "fbx" else sample(name))
                actual = golden.with_suffix(".xml").read_bytes()
                report = json.loads(golden.with_suffix(".json").read_bytes())
                self.assertEqual(report["source_sha256"], hashlib.sha256(raw).hexdigest())
                self.assertEqual(report["ribbonx_sha256"], hashlib.sha256(actual).hexdigest())
                verify_licensed(raw, actual, report, name, show=True)
                verify_licensed_summary(name,{"types":{
                    k:v for k,v in report["counts"].items() if k in ("label","slider","progress","hyperlink")}})

    @unittest.skipUnless(os.environ.get("RUNE_BRIDGE_LIB_PATH"), "set RUNE_BRIDGE_LIB_PATH to test the installed native ABI")
    def test_real_sources_import_into_paired_bridge_and_patches_roundtrip(self):
        lib = ctypes.CDLL(os.path.abspath(os.environ["RUNE_BRIDGE_LIB_PATH"]))
        ptr, cstr, u32 = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32
        signatures = {"rune_host_create": ([ptr, ptr], ptr), "rune_host_destroy": ([ptr], ctypes.c_int32),
                      "rune_bridge_load_tree": ([ptr, cstr], ctypes.c_int),
                      "rune_bridge_ribbon_load_v1": ([ptr, cstr, cstr], ctypes.c_int),
                      "rune_bridge_ribbon_patch_v1": ([ptr, cstr, cstr], ctypes.c_int),
                      "rune_bridge_ribbon_get_v1": ([ptr, cstr, ptr, u32, ctypes.POINTER(u32)], ctypes.c_int)}
        for fn, (args, ret) in signatures.items():
            method = getattr(lib, fn)
            method.argtypes, method.restype = args, ret
        host = lib.rune_host_create(None, None)
        self.assertTrue(host)
        try:
            self.assertEqual(lib.rune_bridge_load_tree(host, b'{"kind":"form","name":"Root","w":700,"h":300,"children":[{"kind":"ribbon","name":"Tools","w":700,"h":160}]}'), 0)
            for name in BASES:
                with self.subTest(name=name):
                    xml, report = mfc.convert(sample(name).read_bytes())
                    self.assertEqual(lib.rune_bridge_ribbon_load_v1(host, b"Tools", xml), 0)
                    ab = unns(xml).find(".//toggleButton").get("id")
                    patch = {"controls": [{"id": ab, "label": "Owner", "pressed": True}]}
                    self.assertEqual(lib.rune_bridge_ribbon_patch_v1(host, b"Tools", json.dumps(patch).encode()), 0)
                    length = u32()
                    self.assertEqual(lib.rune_bridge_ribbon_get_v1(host, b"Tools", None, 0, ctypes.byref(length)), 0)
                    buf = ctypes.create_string_buffer(length.value)
                    self.assertEqual(lib.rune_bridge_ribbon_get_v1(host, b"Tools", buf, len(buf), ctypes.byref(length)), 0)
                    state = json.loads(buf.value)
                    self.assertEqual(len(state["tabs"]), report["source_categories"] + 1)
                    self.assertEqual(state["controls"][ab]["label"], "Owner")
                    self.assertTrue(state["controls"][ab]["pressed"])
        finally:
            if lib.rune_host_destroy(host) != 0: raise RuntimeError("idle host was not consumed")


if __name__ == "__main__":
    unittest.main()
