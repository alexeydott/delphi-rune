"""Black-box acceptance for the compiled Delphi/FPC MfcRibbonToRibbonX CLI.

Run from any directory:
  python tests/acceptance/verify_mfc_ribbon_pascal.py --converter /path/to/compiled/exe

No compilations, no source changes, no runtime dependency other than Python's
stdlib. The frozen pre-port Python implementation is only the comparison oracle; every
actual result comes from a distinct process running --converter.
"""
from __future__ import annotations

import argparse
from collections import Counter
import contextlib
import ctypes
import hashlib
from html import escape
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

from ribbon_wave1_reference import verify_licensed_summary
from ribbon_wave2_reference import EDITOR_KINDS
from ribbon_wave3_reference import verify_licensed, verify_synthetic, verify_typed_chrome

ROOT = Path(__file__).resolve().parents[2]
NS = "http://schemas.microsoft.com/office/2009/07/customui"
NAMESPACE = "{" + NS + "}"
LICENSED = {"bim": (3, 7), "fbx": (4, 10), "gadgets": (6, 19), "tulip": (6, 26)}
MAX_INPUT = 4 * 1024 * 1024
MAX_OUTPUT = 1024 * 1024
PREVIOUS_XML = b"previous XML must survive\n"
PREVIOUS_REPORT = b'{"sentinel":"previous report must survive"}\n'


def require(condition, reason):
    if not condition:
        raise AssertionError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_reference(project):
    source = project / "tests" / "acceptance" / "reference" / "mfc_ribbon_to_ribbonx.py"
    spec = importlib.util.spec_from_file_location("mfc_ribbon_python_oracle", source)
    require(spec is not None and spec.loader is not None, f"Reference unavailable: {source}")
    module = importlib.util.module_from_spec(spec)
    saved = sys.dont_write_bytecode
    try:
        sys.dont_write_bytecode = True
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = saved
    return module


def load_report(raw):
    def no_duplicates(pairs):
        values = {}
        for key, value in pairs:
            require(key not in values, f"duplicate JSON member: {key}")
            values[key] = value
        return values
    return json.loads(raw.decode("utf-8"), object_pairs_hook=no_duplicates)


def tree_view(root):
    # The BOM/line endings/empty-element spacing are deliberately checked
    # separately on the shipped goldens. Here preserve order and attributes.
    return (root.tag, dict(root.attrib), (root.text or "").strip(),
            [(tree_view(c), (c.tail or "").strip()) for c in root])


def source_index(raw):
    out = {}
    def walk(node, path):
        out[path] = node
        seen = Counter()
        for child in node:
            seen[child.tag] += 1
            walk(child, f"{path}/{child.tag}[{seen[child.tag]}]")
    root = ET.fromstring(raw)
    walk(root, root.tag)
    return out


def identity(node):
    return tuple((node.findtext(key) or "").strip() or None for key in ("ID/NAME", "ID/VALUE"))


def semantic_report(report):
    result = report.copy()
    notices = []
    for warning in result["warnings"]:
        require(isinstance(warning.get("detail"), str) and warning["detail"].strip(),
                f"mapping warning without human-readable detail: {warning!r}")
        # Prose need not be byte-for-byte identical across implementations;
        # machine code, source path, original IDs and order are contractual.
        notices.append({k: v for k, v in warning.items() if k != "detail"})
    result["warnings"] = notices
    return result


def compare_report(actual, reference, context):
    a, r = semantic_report(actual), semantic_report(reference)
    require(a.keys() == r.keys(), f"{context}: report keys differ: {sorted(a.keys() ^ r.keys())}")
    for key in a:
        if a[key] == r[key]:
            continue
        if isinstance(a[key], list) and isinstance(r[key], list):
            first = next((i for i, (x, y) in enumerate(zip(a[key], r[key])) if x != y), None)
            if first is not None:
                raise AssertionError(f"{context}: {key}[{first}] actual {a[key][first]!r}, expected {r[key][first]!r}")
            raise AssertionError(f"{context}: {key} length {len(a[key])}, expected {len(r[key])}")
        raise AssertionError(f"{context}: {key}: actual {a[key]!r}, expected {r[key]!r}")


def inspect_contract(source, wire, report, show_contexts):
    root = ET.fromstring(wire)
    require(root.tag == NAMESPACE + "customUI", "not an Office 2009 RibbonX root")
    require(root.find(f"{NAMESPACE}ribbon/{NAMESPACE}tabs") is not None, "missing Ribbon tabs root")
    require(wire.endswith(b"\n") and b"\r" not in wire and len(wire) <= MAX_OUTPUT,
            "output is not bounded deterministic UTF-8/LF RibbonX")
    require(report["schema"] == 1 and report["source_format"] == "AFX_RIBBON", "wrong report version")
    require(report["target_namespace"] == NS and report["on_action"] == "MfcCommand", "wrong report routing")
    require(report["show_contexts"] is show_contexts, "incorrect show_contexts flag")
    require(report["source_sha256"] == sha(source), "source_sha256 does not match exact original bytes")
    require(report["ribbonx_sha256"] == sha(wire), "ribbonx_sha256 does not match exact emitted bytes")

    controls = [node for node in root.iter() if "id" in node.attrib]
    ids = [node.get("id") for node in controls]
    require(len(ids) == len(set(ids)) <= 8192, "duplicate or excessive output IDs")
    require(ids == [node["id"] for node in report["nodes"]], "report node order/identity differs from XML")
    require(dict(Counter(n.tag.removeprefix(NAMESPACE) for n in controls)) == report["counts"],
            "report counts do not match actual XML")

    original = source_index(source)
    parents = {child:parent for parent in root.iter() for child in parent}
    for xml_node, row in zip(controls, report["nodes"]):
        kind = xml_node.tag.removeprefix(NAMESPACE)
        require(row["kind"] == kind, f"{row['id']}: kind mismatch")
        src = original.get(row["source"])
        require(src is not None, f"{row['id']}: report source path does not resolve: {row['source']!r}")
        name, number = identity(src)
        require((name, number) == (row["mfc_id_name"], row["mfc_id_value"]), f"{row['id']}: command provenance")
        if "occurrence_source" in row:
            occurrence = original.get(row["occurrence_source"])
            require(occurrence is not None and identity(occurrence) ==
                    (row["occurrence_mfc_id_name"], row["occurrence_mfc_id_value"]),
                    f"{row['id']}: wrong originating occurrence")
        if row["role"] == "context-category":
            context = original.get(row["context_source"])
            require(context is not None and identity(context) == (row["context_id_name"], row["context_id_value"]),
                    f"{row['id']}: contextual source/ID lost")
            host = parents.get(xml_node)
            require(host is not None and host.tag == NAMESPACE+"contextGroup"
                    and (host.get("visible")=="true")==show_contexts,
                    f"{row['id']}: default contextual state must belong to its real wrapper")
        if xml_node.get("onAction") is not None:
            require(xml_node.get("onAction") == "MfcCommand" and kind in ("button", "toggleButton", "dropDown", "slider", "hyperlink",
                                 "colorPalette", "gallery", "undoList")
                    and xml_node.get("tag") == (name or number) and (name or number),
                    f"{row['id']}: false or unidentified executable action")
        if xml_node.get("onChange") is not None:
            require(kind in EDITOR_KINDS and xml_node.get("onChange") == "MfcCommand"
                    and xml_node.get("tag") == (name or number) and (name or number)
                    and xml_node.get("onAction") is None,
                    f"{row['id']}: false or unidentified editor change route")
        if kind == "splitButton":
            require(len(xml_node) == 2 and xml_node[0].tag in (NAMESPACE + "button", NAMESPACE + "toggleButton")
                    and xml_node[1].tag == NAMESPACE + "menu" and xml_node.get("onAction") is None,
                    f"{row['id']}: ambiguous split command")
        require(xml_node.get("imageMso") == row.get("semantic_icon"), f"{row['id']}: guessed/unreported symbolic icon")
    for resource in report["bitmap_resources"]:
        node = original.get(resource["source"])
        require(node is not None and identity(node) == (resource["mfc_id_name"], resource["mfc_id_value"]),
                f"bitmap provenance lost: {resource!r}")
    for warning in report["warnings"]:
        node = original.get(warning["at"])
        require(node is not None and identity(node) == (warning.get("mfc_id_name"), warning.get("mfc_id_value")),
                f"warning provenance lost: {warning!r}")
    for update in report["initial_patch"]["controls"]:
        node = controls_by_id.get(update["id"])
        require(node is not None and node.tag == NAMESPACE + "dropDown", f"initial selection not for a dropdown: {update!r}")
        item = next((el for el in node if el.get("id") == update["selected_id"]), None)
        require(item is not None and item.tag == NAMESPACE + "item"
                and item.get("visible") != "false" and item.get("enabled") != "false",
                f"initial selection points at hidden, unavailable or foreign item: {update!r}")
    return root


def element(kind, text="", name="", number="", rest=""):
    ident = f"<ID><NAME>{escape(name)}</NAME><VALUE>{escape(number)}</VALUE></ID>" if name or number else ""
    return (f"<ELEMENT><ELEMENT_NAME>{kind}</ELEMENT_NAME>{ident}"
            f"<TEXT>{escape(text)}</TEXT>{rest}</ELEMENT>")


def category(name, elements):
    return (f"<CATEGORY><NAME>{escape(name)}</NAME><PANELS><PANEL><NAME>Tools</NAME>"
            f"<ELEMENTS>{elements}</ELEMENTS></PANEL></PANELS></CATEGORY>")


def wrap(elements, extra="", heading="Home"):
    return ('<AFX_RIBBON><HEADER><VERSION>1</VERSION></HEADER><RIBBON_BAR>'
            f'<CATEGORIES>{category(heading, elements)}</CATEGORIES>{extra}</RIBBON_BAR></AFX_RIBBON>')


def synthetic(heading="Редактор"):
    copy = element("Button", "R&&D (&R)", "ID_EDIT_COPY", "8000",
                   "<INDEX_SMALL>6</INDEX_SMALL><KEYS>R</KEYS><ALWAYS_LARGE>TRUE</ALWAYS_LARGE>")
    lookalike = element("Button", "Copy label only", "ID_OTHER_COPY", "8001", "<INDEX_SMALL>6</INDEX_SMALL>")
    duplicate = element("Button", "Repeated occurrence", "ID_EDIT_COPY", "8000")
    split = element("Button", "Экспорт", number="7059",
                    rest=f"<DEFAULT_COMMAND>TRUE</DEFAULT_COMMAND><MENU_KEYS>X</MENU_KEYS>"
                         f"<ELEMENTS>{duplicate}{element('Separator')}</ELEMENTS>")
    group = element("Group", "Inert group", rest="<ENABLED>FALSE</ENABLED><ELEMENTS>"
                    + element("Button_Check", "Включено", "ID_TOGGLE", "8100", "<CHECKED>TRUE</CHECKED>")
                    + "</ELEMENTS>")
    raw = '版本 <二> & "три"'
    drop = element("ComboBox", "Format", "ID_FORMAT", "8400", "<EDIT_BOX>TRUE</EDIT_BOX>"
                   f"<ITEMS><ITEM>A&amp;B</ITEM><ITEM>{escape(raw)}</ITEM></ITEMS><VALUE>{escape(raw)}</VALUE>")
    unsupported = element("FancyWidget", "Unsupported widget caption", "ID_UNSUPPORTED", "8600",
                          "<ELEMENTS>"+element("Button", "Preserved child", "ID_CHILD", "8601")+"</ELEMENTS>")
    helper = element("Label", "Visible instruction") + element("Button", "Missing original ID")
    contexts = ('<CONTEXTS><CONTEXT><ID><NAME>ID_CONTEXT</NAME><VALUE>8009</VALUE></ID>'
                f'<TEXT>Работа</TEXT><CATEGORIES>{category("Extra", duplicate)}</CATEGORIES>'
                '</CONTEXT></CONTEXTS>')
    qat = ('<QAT_ELEMENTS><ITEMS><ITEM><ID><NAME>ID_EDIT_COPY</NAME><VALUE>8000</VALUE></ID>'
           '<VISIBLE>FALSE</VISIBLE></ITEM></ITEMS></QAT_ELEMENTS>')
    return wrap(copy + lookalike + split + group + drop + unsupported + helper, qat + contexts, heading)


class Command:
    def __init__(self, exe):
        self.exe = exe
        self.invocations = 0

    def run(self, source, output, report=None, show=False, cwd=None, invalid=False):
        args = [str(self.exe), str(source), "-o", str(output)]
        if report is not None:
            args += ["--report", str(report)]
        if show:
            args += ["--show-contexts"]
        self.invocations += 1
        proc = subprocess.run(args, cwd=cwd or output.parent, stdin=subprocess.DEVNULL,
                              capture_output=True, timeout=15, check=False)
        brief = (proc.stderr or proc.stdout).decode("utf-8", errors="replace").strip()[-320:]
        if invalid:
            require(proc.returncode in (1, 2) and brief,
                    f"expected a diagnosed refusal (not a crash/silent success), got {proc.returncode}: {brief}")
        else:
            require(proc.returncode == 0, f"conversion failed ({proc.returncode}): {brief}")
        return brief


class Bridge:
    """Optional actual Ribbon ABI check; never uses the reference XML."""

    def __init__(self, path):
        self.path = path.resolve(strict=True)
        require(self.path.is_file(), f"Bridge DLL/SO not found: {self.path}")
        self.sha256 = sha(self.path.read_bytes())
        self.dll = ctypes.CDLL(str(self.path))
        self.checks = []
        p, s, u, i = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32, ctypes.c_int
        functions = {
            "create": ("rune_host_create", p, [p, p]),
            "destroy": ("rune_host_destroy", ctypes.c_int32, [p]),
            "tree": ("rune_bridge_load_tree", i, [p, s]),
            "load": ("rune_bridge_ribbon_load_v1", i, [p, s, s]),
            "patch": ("rune_bridge_ribbon_patch_v1", i, [p, s, s]),
            "get": ("rune_bridge_ribbon_get_v1", i, [p, s, p, u, ctypes.POINTER(u)]),
        }
        for short, (name, ret, args) in functions.items():
            f = getattr(self.dll, name)
            f.restype, f.argtypes = ret, args
            setattr(self, short, f)

    def state(self, host, target):
        needed = ctypes.c_uint32()
        rc = self.get(host, target, None, 0, ctypes.byref(needed))
        require(rc == 0 and 1 < needed.value <= 8 * 1024 * 1024,
                f"bridge state size: code={rc}, needed={needed.value}")
        buf = ctypes.create_string_buffer(needed.value)
        rc = self.get(host, target, buf, len(buf), ctypes.byref(needed))
        require(rc == 0 and len(buf.value) + 1 == needed.value,
                f"bridge state read: code={rc}, needed={needed.value}")
        return load_report(buf.value)

    @staticmethod
    def verify_typed_state(name, xml, state):
        """For each actual converted row, check values, not merely its ID."""
        seen = Counter()
        for row in ET.fromstring(xml).iter():
            kind = row.tag.rsplit("}", 1)[-1]
            if kind not in ("label", "labelControl", "slider", "progress", "hyperlink") and kind not in EDITOR_KINDS:
                continue
            if kind == "labelControl":
                kind = "label"
            c = state["controls"][row.attrib["id"]]
            expected = dict(kind=kind, label=row.get("label", row.attrib["id"]), tooltip=row.get("tooltip"),
                            on_action=row.get("onAction"), href=row.get("href"))
            if kind in ("slider", "progress", "spinBox"):
                lo = int(row.get("min", "0"))
                expected.update(min=lo, max=int(row.get("max", "100")),
                                value=int(row.get("value", str(lo))), get_value=row.get("getValue"))
            if kind == "slider":
                expected.update(step=int(row.get("step", "1")),
                                zoom_buttons=row.get("zoomButtons") in ("true", "1"),
                                on_preview=row.get("onPreview"))
            if kind == "progress":
                expected.update(indeterminate=row.get("indeterminate") in ("true", "1"),
                                get_indeterminate=row.get("getIndeterminate"))
            if kind in EDITOR_KINDS:
                expected.update(width=int(row.get("width", "120")), on_change=row.get("onChange"))
                if kind=="spinBox":
                    expected.update(step=int(row.get("step", "1")), text=None, max_length=None, get_text=None)
                else:
                    expected.update(max_length=int(row.get("maxLength", "256")), get_text=row.get("getText"))
                    value=row.get("text", "")
                    if kind=="comboBox":
                        options=[(opt.get("id"),opt.get("label"),opt.get("visible","true") not in ("false","0"),
                                  opt.get("enabled","true") not in ("false","0")) for opt in row]
                        require(options==[(it["id"],it["label"],it["visible"],it["enabled"]) for it in c["items"]],
                                f"{name}: imported combo static identity/visibility/enabled state changed")
                        selected=row.get("selectedId")
                        expected.update(editable=row.get("editable", "true") in ("true", "1"),
                                        selected_index=None if selected is None else
                                        next(i for i,opt in enumerate(options) if opt[0]==selected))
                        if selected is not None:
                            value=options[expected["selected_index"]][1]
                    if kind=="fontComboBox":
                        families=state["font_families"]
                        actual=next((family for family in families if family.casefold()==value.casefold()),None)
                        expected.update(font_available=actual is not None,
                                        font_source=state["font_sources"].get(actual))
                        require(not c["items"], f"{name}: actual font selector populated a fake authored item")
                        value=actual or value
                    expected["text"]=value
            if kind in ("label", "progress"):
                require(c["keytip"] == "", f"{name}: passive row acquired a native shortcut {c['id']!r}")
            got = {k: c[k] for k in expected}
            require(got == expected, f"{name}: bridge lost a restored {kind} {c['id']!r}: {got!r} != {expected!r}")
            seen[kind] += 1
        return dict(sorted(seen.items()))

    def verify(self, name, actual_xml, actual_report):
        require(actual_report["ribbonx_sha256"] == sha(actual_xml),
                f"{name}: must not apply sidecar to different XML bytes")
        host = self.create(None, None)
        require(host, f"{name}: create bridge host")
        target = b"Tools"
        tree = (b'{"kind":"form","name":"MfcImportTest","w":740,"h":300,"children":'
                b'[{"kind":"ribbon","name":"Tools","w":740,"h":132}]}')
        try:
            rc = self.tree(host, tree)
            require(rc == 0, f"{name}: prepare bridge tree returned {rc}")
            rc = self.load(host, target, actual_xml)
            require(rc == 0, f"{name}: compiled converter output rejected by Ribbon ABI: {rc}")
            before = self.state(host, target)
            expected_controls = {r["id"] for r in actual_report["nodes"]
                                 if r["kind"] not in ("item","itemGroup","qat")}
            expected_tabs = [r["id"] for r in actual_report["nodes"] if r["kind"] == "tab"]
            require(set(before["controls"]) == expected_controls and before["tabs"] == expected_tabs,
                    f"{name}: actual bridge control IDs/tab order mismatches compiled converter report")
            typed = self.verify_typed_state(name, actual_xml, before)
            typed_surfaces = verify_typed_chrome(name, actual_xml, before)
            owner_patch = dict(actual_report["initial_patch"])
            owner_patch.update(generation=before["generation"], revision=before["revision"])
            wire = json.dumps(owner_patch, ensure_ascii=False, separators=(",",":")).encode()
            rc = self.patch(host, target, wire)
            require(rc == 0, f"{name}: apply bound actual initial_patch returned {rc}")
            after = self.state(host, target)
            require(after["generation"] == before["generation"] and after["tabs"] == expected_tabs
                    and after["active_tab"] == before["active_tab"]
                    and set(after["controls"]) == expected_controls,
                    f"{name}: applying initial_patch changed the Ribbon structure")
            selections = []
            for entry in actual_report["initial_patch"]["controls"]:
                control = after["controls"][entry["id"]]
                picked = control["selected_index"]
                require(isinstance(picked, int) and not isinstance(picked, bool) and
                        0 <= picked < len(control["items"])
                        and control["items"][picked]["id"] == entry["selected_id"],
                        f"{name}: bridge did not restore actual initial selection {entry!r}")
                selections.append((entry["id"], entry["selected_id"]))
            self.checks.append(dict(case=name, controls=len(expected_controls),
                                    tabs=len(expected_tabs), verified_selections=selections,
                                    verified_typed_controls=typed, verified_wave3_surfaces=typed_surfaces))
        finally:
            if self.destroy(host) != 0: raise RuntimeError("idle host was not consumed")


def first_result(cmd, reference, source, case, *, show=False, golden=None, twice=False, licensed=None):
    base = case / "different name A"
    base.mkdir(parents=True, exist_ok=False)
    xml, report = base / "ribbon result.xml", base / "mapping result.json"
    frozen_source = source.read_bytes()
    cmd.run(source, xml, report, show, cwd=base)
    wire, sidecar = xml.read_bytes(), report.read_bytes()
    require(source.read_bytes() == frozen_source, f"{case.name}: changed source bytes")
    require({p.name for p in base.iterdir()} == {xml.name, report.name}, "stray staging files")
    actual = load_report(sidecar)
    root = inspect_contract(frozen_source, wire, actual, show)
    if licensed is not None:
        verify_licensed(frozen_source, wire, actual, licensed, show)
    else:
        oracle_xml, oracle_report = reference.convert(frozen_source, show_contexts=show)
        verify_synthetic(frozen_source, wire, actual, oracle_xml, oracle_report, show, case.name)
    if golden is not None:
        golden_xml, golden_json = golden
        require(wire == golden_xml.read_bytes(),
                f"{case.name}: required byte parity with checked-in XML failed (actual {sha(wire)}, golden {sha(golden_xml.read_bytes())})")
        require(sidecar == golden_json.read_bytes(), case.name + ": byte parity with checked-in JSON failed")
        compare_report(actual, load_report(golden_json.read_bytes()), case.name + " checked-in JSON")
    if twice:
        alt = case / "independent cwd B"
        dest = alt / "different file names"
        dest.mkdir(parents=True, exist_ok=False)
        x2, r2 = dest / "second.xml", dest / "second.json"
        cmd.run(source, x2, r2, show, cwd=alt)
        require(wire == x2.read_bytes() and sidecar == r2.read_bytes(), f"{case.name}: nondeterministic outputs")
        require({p.name for p in dest.iterdir()} == {x2.name, r2.name}, "stray staging files on repeat")
        require({p.name for p in alt.iterdir()} == {dest.name}, "output escaped the requested directory")
        require(source.read_bytes() == frozen_source, f"{case.name}: repeat changed source")
    return wire, actual, root


def licensed_cases(cmd, reference, project, dest, bridge=None):
    demo = project / "examples" / "pascal" / "RuneRibbonGallery" / "samples"
    receipts = []
    for name, counts in LICENSED.items():
        slug = f"ribbon-sample-mfc-{name}"
        origin = demo / (slug + ".mfcribbon-ms")
        license_file = demo / (slug + "-LICENSE.txt")
        require(license_file.is_file() and license_file.stat().st_size > 0, f"{name}: licensed fixture notice missing")
        # Give the compiled process only a byte-exact scratch copy of the
        # input; even a regression cannot overwrite the checked-in fixture.
        fixture_dir = dest / slug
        fixture_dir.mkdir(parents=True, exist_ok=False)
        local_source = fixture_dir / (slug + ".mfcribbon-ms")
        local_source.write_bytes(origin.read_bytes())
        pair = {}
        for show in (False, True):
            mode = "published" if show else "default"
            raw = (project / "tests/fixtures/mfc-ribbon-fbx/converted" if name == "fbx" else demo / slug)
            golden = (raw.with_suffix(".xml"), raw.with_suffix(".json")) if show else None
            wire, r, root = first_result(cmd, reference, local_source, fixture_dir / mode,
                                         show=show, golden=golden, twice=True, licensed=name)
            require((r["source_categories"], r["source_panels"]) == counts, f"{name}: panel/category count changed")
            require(r["bitmap_resources"], f"{name}: bitmap references lost")
            added = {k:v for k,v in r["counts"].items() if k in ("label","slider","progress","hyperlink")}
            verify_licensed_summary(name, {"types":added})
            nested = sum(1 for n in r["nodes"] if n["kind"]=="label" and "/CATEGORY_MAIN[" in n["source"])
            mapping = verify_licensed(origin.read_bytes(),wire,r,name,show)
            receipts.append(dict(fixture=name, show_contexts=show, source_sha256=r["source_sha256"],
                                 ribbonx_sha256=sha(wire), wave1_types=added, nested_file_labels=nested,
                                 wave2_types={k:v for k,v in r["counts"].items() if k in EDITOR_KINDS},
                                 wave2_static_items=sum(len(n) for n in root.iter(NAMESPACE+"comboBox")),
                                 wave3=mapping))
            pair[show] = (wire, r, root)
            if bridge is not None:
                bridge.verify(f"{name}/{mode}", wire, r)
        if name == "tulip":
            _, a, default = pair[False]
            _, b, preview = pair[True]
            ids = [n["id"] for n in a["nodes"] if n["role"] == "context-category"]
            require(len(ids) == 4 and [n["id"] for n in b["nodes"] if n["role"] == "context-category"] == ids,
                    "Tulip expected four stable contextual tabs")
            for ident in ids:
                wrapper = ident.rsplit("_",1)[0]
                query = f".//{NAMESPACE}contextGroup[@id='{wrapper}']"
                require(default.find(query).get("visible") == "false"
                        and preview.find(query).get("visible") == "true",
                        f"Tulip context ancestor must stay hidden by default: {wrapper}")
        print(f"PASS {name}: both modes deterministic; raw XML/JSON byte parity; report provenance")
    return receipts


def synthetic_cases(cmd, reference, dest, bridge=None):
    text = synthetic()
    suite = [
        ("utf8", text.encode("utf-8"), False),
        ("utf8-bom", b"\xef\xbb\xbf" + text.encode("utf-8"), False),
        ("utf16-le", b"\xff\xfe" + text.encode("utf-16-le"), False),
        ("utf16-be", b"\xfe\xff" + text.encode("utf-16-be"), False),
        ("context-preview", text.encode("utf-8"), True),
        ("locale-changed", synthetic("编辑器").encode("utf-8"), False),
    ]
    snapshots = {}
    for name, payload, show in suite:
        case = dest / name
        case.mkdir(parents=True, exist_ok=False)
        source = case / "исходный MFC resource.xml"
        source.write_bytes(payload)
        snapshots[name] = first_result(cmd, reference, source, case / "converted", show=show, twice=name=="utf8")
    initial, base_report, expected_xml = snapshots["utf8"]
    require(all(snapshots[k][0] == initial for k in ("utf8-bom", "utf16-le", "utf16-be")),
            "BOM/encoding changed rendered RibbonX bytes")
    require(len({snapshots[k][1]["source_sha256"] for k in ("utf8", "utf8-bom", "utf16-le", "utf16-be")}) == 4,
            "BOM/encoding normalization corrupted exact source digest")
    require([n["id"] for n in snapshots["locale-changed"][1]["nodes"]] == [n["id"] for n in base_report["nodes"]],
            "localizing text changed occurrence IDs")
    copy = [n for n in expected_xml.iter() if n.get("tag") == "ID_EDIT_COPY" and n.get("onAction")]
    pin=expected_xml.find(f".//{NAMESPACE}qat/{NAMESPACE}item")
    require(len(copy) == 3 and len({n.get("id") for n in copy}) == 3
            and pin is not None and pin.get("ref")==copy[0].get("id") and pin.get("pinned")=="false",
            "true repeated source actions and the unpinned QAT reference no longer agree")
    require(copy[0].get("label") == "R&D" and copy[0].get("size") == "large"
            and copy[0].get("keytip") == "R", "mnemonic/literal ampersand/size not preserved")
    guess = [n for n in expected_xml.iter() if n.get("tag") == "ID_OTHER_COPY"]
    require(copy[0].get("imageMso") == "Copy" and len(guess) == 1 and guess[0].get("imageMso") is None,
            "an opaque bitmap index was mistaken for a recognized command icon")
    require(not any(n.get("tag") == "ID_UNSUPPORTED" and n.get("onAction") for n in expected_xml.iter())
            and any(n.get("tag") == "ID_CHILD" and n.get("onAction") for n in expected_xml.iter()),
            "unsupported widget fabricated an action or dropped its supported child")
    toggle = next(n for n in expected_xml.iter() if n.get("tag") == "ID_TOGGLE")
    require(toggle.get("pressed") == "true" and toggle.get("enabled") == "false", "inherited disabled/pressed state lost")
    combo = next(n for n in expected_xml.iter() if n.get("tag") == "ID_FORMAT")
    source_combo = next(n for n in ET.fromstring(text).iter("ELEMENT") if n.findtext("ID/NAME") == "ID_FORMAT")
    require(combo.tag == NAMESPACE+"comboBox" and combo.get("editable") == "true"
            and len(combo) == 2 and combo[1].get("label")==source_combo.findtext("VALUE")
            and combo.get("selectedId")==combo[1].get("id") and not base_report["initial_patch"]["controls"],
            "Wave 2 static list lost Unicode selection identity or applied it twice")
    _, preview, _ = snapshots["context-preview"]
    require("context-category" in {r["role"] for r in preview["nodes"]}, "synthetic context coverage missing")
    no_sidecar = dest / "no report requested"
    no_sidecar.mkdir()
    target = no_sidecar / "xml-only.xml"
    cmd.run(dest / "utf8" / "исходный MFC resource.xml", target, cwd=no_sidecar)
    require(target.read_bytes() == initial and {p.name for p in no_sidecar.iterdir()} == {target.name},
            "optional report-free CLI generated a different XML or unexpected file")
    if bridge is not None:
        bridge.verify("synthetic/wave2-inline-selected-id", initial, base_report)
        # Keep a separate historical compatibility specimen for the previously
        # emitted nonempty dropDown selection sidecar. It is not a new CLI output.
        legacy_xml, legacy_report = reference.convert(text.encode("utf-8"))
        bridge.verify("legacy/nonempty-selection-sidecar", legacy_xml, legacy_report)
        require(bridge.checks[-1]["verified_selections"], "missing historical sidecar selection regression")
    print("PASS synthetic: encodings, occurrence IDs, Unicode, mnemonics, split, QAT, loss metadata, selection and no-report mode")


@contextlib.contextmanager
def lock_replace_on_windows(path):
    if os.name != "nt":
        yield False
        return
    from ctypes import wintypes as W
    k = ctypes.WinDLL("kernel32", use_last_error=True)
    k.CreateFileW.argtypes = [W.LPCWSTR, W.DWORD, W.DWORD, W.LPVOID, W.DWORD, W.DWORD, W.HANDLE]
    k.CreateFileW.restype = W.HANDLE
    k.CloseHandle.argtypes, k.CloseHandle.restype = [W.HANDLE], W.BOOL
    handle = k.CreateFileW(str(path), 0x80000000, 3, None, 3, 0x80, None)  # read; share read/write, no DELETE
    if handle in (None, ctypes.c_void_p(-1).value):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        yield True
    finally:
        k.CloseHandle(handle)


def rejected_cases(cmd, reference, dest):
    base = wrap(element("Button", "Save", "ID_SAVE", "42")).encode()
    deep = element("Button", "Nested", "ID_DEEP", "90")
    for _ in range(32):
        deep = element("Button", "Menu", rest=f"<ELEMENTS>{deep}</ELEMENTS>")
    bad = {
        "wrong root": b"<customUI/>",
        "invalid XML": b"<AFX_RIBBON>",
        "duplicate bar": b"<AFX_RIBBON><RIBBON_BAR/><RIBBON_BAR/></AFX_RIBBON>",
        "qualified namespace": base.replace(b"<AFX_RIBBON>", b'<AFX_RIBBON xmlns="urn:qa:mfc">', 1),
        "disallowed DOCTYPE": ("<!DOCTYPE AFX_RIBBON>"+base.decode()).encode("utf-16-le"),
        "invalid UTF-8": base.replace(b"Save", b"\xff", 1),
        "input bytes limit": b" " * (MAX_INPUT+1),
        "input depth": base.replace(b"</RIBBON_BAR>", b"<A>"*96+b"</A>"*96+b"</RIBBON_BAR>"),
        "oversized multibyte label": wrap(element("Button", "界"*683, "ID_LONG", "45")).encode(),
        "control limit": wrap(element("Button", "X", "ID_X", "51")*4097).encode(),
        "projected depth": wrap(deep).encode(),
        "invalid default command": wrap(element("Button", "Default", "ID_PARENT", "52",
            "<DEFAULT_COMMAND>UNKNOWN</DEFAULT_COMMAND><ELEMENTS>"+element("Button","Child","ID_CHILD","53")+"</ELEMENTS>")).encode(),
        "empty static choice": wrap(element("ComboBox", "Choice", "ID_CHOICE", "54", "<ITEMS><ITEM/></ITEMS>")).encode(),
    }
    # Keep UTF-16 DOCTYPE unambiguous: reject the construct, not an absent byte-order marker.
    bad["disallowed DOCTYPE"] = b"\xff\xfe" + bad["disallowed DOCTYPE"]

    dest.mkdir(parents=True, exist_ok=False)
    src, out, report = [dest / n for n in ("input fixture.xml", "converted.xml", "report.json")]
    out.write_bytes(PREVIOUS_XML)
    report.write_bytes(PREVIOUS_REPORT)
    notes = []

    def refuse(label, payload, output=None, sidecar=None, extra=(), diagnostic=None):
        src.write_bytes(payload)
        files = [src, out, report, *extra]
        expected = {p: p.read_bytes() for p in files}
        old_entries = {p.name for p in dest.iterdir()}
        got=cmd.run(src, out if output is None else output, report if sidecar is None else sidecar,
                    cwd=dest, invalid=True)
        if diagnostic:
            require(diagnostic.lower() in got.lower(),f"{label}: wrong refusal reason: {got!r}")
        require(all(p.is_file() and p.read_bytes() == before for p, before in expected.items()),
                f"{label}: rejection changed a source/previous output")
        require({p.name for p in dest.iterdir()} == old_entries, f"{label}: rejection left output/staging debris")
        notes.append(label)

    for name, payload in bad.items():
        try:
            reference.convert(payload)
        except reference.ConversionError:
            pass
        else:
            raise AssertionError(f"oracle fixture is not invalid: {name}")
        refuse(name, payload)

    # The historical group-like projection silently cloned repeated QAT
    # references. The new true toolbar may not emit an unloadable graph.
    def source_pin(name,no,pinned=True):
        return (f"<ITEM><ID><NAME>{name}</NAME><VALUE>{no}</VALUE></ID>"
                f"<VISIBLE>{'TRUE' if pinned else 'FALSE'}</VISIBLE></ITEM>")
    def source_qat(rows):
        return "<QAT_ELEMENTS><QAT_TOP>TRUE</QAT_TOP><ITEMS>"+"".join(rows)+"</ITEMS></QAT_ELEMENTS>"
    duplicate=wrap(element("Button","Save","ID_QSAVE","642"),source_qat(
        [source_pin("ID_QSAVE","642"),source_pin("ID_QSAVE","642",False)])).encode()
    refuse("duplicate canonical Quick Access reference",duplicate,diagnostic="Duplicate Quick Access command")
    commands=[(f"ID_QA_{i}",str(3600+i)) for i in range(257)]
    too_many=wrap("".join(element("Button","Command",name,no) for name,no in commands),
                  source_qat([source_pin(name,no) for name,no in commands])).encode()
    refuse("Quick Access exceeds exact pin limit",too_many,diagnostic="256")
    shadow = dest / "alias segment"
    shadow.mkdir()
    refuse("source/output same file", base, output=src)
    refuse("source/report same file", base, sidecar=src)
    refuse("output/report same file with path alias", base, sidecar=shadow / ".." / out.name)
    refuse("report preflight failure", base, sidecar=dest / "missing folder" / "report.json")
    refuse("directory as report", base, sidecar=shadow)
    refuse("directory as XML", base, output=shadow)

    hardlink = dest / "hardlink to input.xml"
    try:
        os.link(src, hardlink)
    except OSError as err:
        print(f"SKIP hard-link alias: local filesystem/runner denied own scratch hard-link ({err})")
    else:
        refuse("source/output same physical file (hard link)", base, output=hardlink, extra=(hardlink,))
    with lock_replace_on_windows(out) as locked:
        if locked:
            refuse("locked XML replacement must not publish the report", base)
        else:
            print("SKIP locked XML replacement: Windows sharing contract only")

    # Observe a valid replacement on the same pair after the refusals/unlock.
    cmd.run(src, out, report, cwd=dest)
    require(out.read_bytes() != PREVIOUS_XML and report.read_bytes() != PREVIOUS_REPORT,
            "previous refused paths cannot be reused after a valid conversion")
    inspect_contract(base, out.read_bytes(), load_report(report.read_bytes()), False)
    print(f"PASS {len(notes)} refusals, previous source/output/report preserved; valid replacement recovered")
    return notes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--converter", required=True, type=Path, help="already-built standalone MfcRibbonToRibbonX")
    parser.add_argument("--converter-sha256", help="optional exact binary digest from the build receipt")
    parser.add_argument("--bridge", type=Path, default=os.environ.get("RUNE_BRIDGE_LIB_PATH") or None,
                        help="optional actual win64 DLL/Linux SO; defaults to RUNE_BRIDGE_LIB_PATH")
    parser.add_argument("--repo-root", type=Path, default=ROOT, help="checkout with checked-in fixtures and the Python oracle")
    parser.add_argument("--tmp-dir", type=Path, help="existing test scratch parent; defaults to OS temporary directory")
    args = parser.parse_args()
    exe = args.converter.resolve(strict=True)
    require(exe.is_file() and exe.suffix.lower() not in (".py", ".ps1", ".cmd", ".bat", ".sh"),
            "--converter must identify the compiled CLI, not an interpreter wrapper")
    binary_sha = sha(exe.read_bytes())
    if args.converter_sha256:
        require(re.fullmatch(r"[a-fA-F0-9]{64}", args.converter_sha256) is not None
                and binary_sha == args.converter_sha256.lower(), "converter identity differs from requested SHA")
    project = args.repo_root.resolve(strict=True)
    reference = read_reference(project)
    parent = (args.tmp_dir or Path(tempfile.gettempdir())).resolve(strict=True)
    require(parent.is_dir(), "scratch parent is not a directory")
    cmd = Command(exe)
    bridge = Bridge(args.bridge) if args.bridge is not None else None
    with tempfile.TemporaryDirectory(prefix="rune-mfc-pascal-oracle-", dir=parent) as work:
        temp = Path(work).resolve(strict=True)
        require(temp.parent == parent and temp.name.startswith("rune-mfc-pascal-oracle-"),
                "runner scratch path unexpectedly escaped its selected parent")
        receipts = licensed_cases(cmd, reference, project, temp / "licensed", bridge=bridge)
        synthetic_cases(cmd, reference, temp / "synthetic", bridge=bridge)
        negatives = rejected_cases(cmd, reference, temp / "negative")
    require(sha(exe.read_bytes()) == binary_sha, "compiled CLI changed while tests were running")
    if bridge is not None:
        require(len(bridge.checks) == 10, f"expected 8 licensed+2 synthetic bridge validations, got {bridge.checks!r}")
        require(sha(bridge.path.read_bytes()) == bridge.sha256, "bridge library changed during validation")
        print("PASS companion Ribbon ABI: 8 compiled licensed outputs, inline editor selection and legacy sidecar")
    print(json.dumps({"ok":True,"converter_sha256":binary_sha,"cli_invocations":cmd.invocations,
                      "licensed":receipts,"safe_refusal_cases":negatives,
                      "bridge":None if bridge is None else dict(sha256=bridge.sha256,checks=bridge.checks)},
                     ensure_ascii=False))


if __name__ == "__main__":
    main()
