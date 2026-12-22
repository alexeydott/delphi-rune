#!/usr/bin/env python3
"""Project an MFC Ribbon Designer AFX_RIBBON resource onto Rune's RibbonX subset.

For the generated tabs/controls, Delphi receives onAction="MfcCommand" and the
original command symbol (or numeric ID) in tag. IDs identify occurrences, not
commands: synchronize repeated commands in the owner if appropriate.
No MFC executable, .rc file, image or external XML resource is opened.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import unicodedata
import xml.etree.ElementTree as ET
from xml.parsers import expat

NS = "http://schemas.microsoft.com/office/2009/07/customui"
MAX_INPUT = 4 * 1024 * 1024
MAX_OUTPUT = 1024 * 1024
MAX_ELEMENTS = 80000
MAX_INPUT_DEPTH = 96
MAX_CONTROLS = MAX_ITEMS = 4096
MAX_LABEL = 2048
# Conservative semantics, not an attempt to decode MFC bitmap-strip indices.
# Only exact, standard command NAME values have a local Rune symbol.
STANDARD_COMMAND_ICONS = {
    "ID_EDIT_PASTE": "Paste", "ID_EDIT_COPY": "Copy", "ID_EDIT_CUT": "Cut",
    "ID_EDIT_SELECT_ALL": "SelectAll",
    "ID_EDIT_UNDO": "Undo", "ID_EDIT_REDO": "Redo",
    "ID_FILE_NEW": "FileNew", "ID_FILE_OPEN": "FileOpen",
    "ID_FILE_SAVE": "FileSave", "ID_FILE_SAVE_AS": "FileSaveAs", "ID_FILE_PRINT": "FilePrint",
    "ID_FILE_PRINT_DIRECT": "FilePrintQuick", "ID_FILE_PRINT_PREVIEW": "FilePrintPreview",
}


class ConversionError(ValueError):
    """The input is outside the safely supported MFC/RibbonX contract."""


def parse_resource(data: bytes) -> ET.Element:
    if not isinstance(data, bytes):
        raise ConversionError("input must be bytes (preserve the XML encoding/BOM)")
    if len(data) > MAX_INPUT:
        raise ConversionError("input exceeds the 4 MiB limit")
    builder = ET.TreeBuilder()
    parser = expat.ParserCreate()
    depth = count = 0

    def begin(name, attrs):
        nonlocal depth, count
        count += 1
        depth += 1
        if count > MAX_ELEMENTS or depth > MAX_INPUT_DEPTH:
            raise ConversionError("input XML element/depth limit exceeded")
        if len(name) > 64 or len(attrs) > 32:
            raise ConversionError("input XML tag/attribute bound exceeded")
        if ":" in name or "xmlns" in attrs or any(k.startswith("xmlns:") for k in attrs):
            raise ConversionError("expected unqualified MFC Ribbon Designer XML")
        builder.start(name, attrs)

    def end(name):
        nonlocal depth
        builder.end(name)
        depth -= 1

    def forbidden(*_):
        raise ConversionError("DTD and external entities are not accepted")

    parser.StartElementHandler = begin
    parser.EndElementHandler = end
    parser.CharacterDataHandler = builder.data
    parser.StartDoctypeDeclHandler = forbidden
    parser.EntityDeclHandler = forbidden
    parser.ExternalEntityRefHandler = forbidden
    parser.SetParamEntityParsing(expat.XML_PARAM_ENTITY_PARSING_NEVER)
    try:
        parser.Parse(data, True)
        root = builder.close()
    except (expat.ExpatError, LookupError) as err:
        raise ConversionError(f"invalid MFC XML: {err}") from err
    if root.tag != "AFX_RIBBON" or len(root.findall("RIBBON_BAR")) != 1:
        raise ConversionError("expected AFX_RIBBON with exactly one RIBBON_BAR")
    return root


def val(node, field, fallback=""):
    return (node.findtext(field) or "").strip() or fallback


def identity(node):
    return val(node, "ID/NAME"), val(node, "ID/VALUE")


def elements(node):
    return [child for key in ("ELEMENTS", "SUBITEMS") for child in node.findall(key + "/ELEMENT")]


def caption(raw, fallback):
    # '&X' is an accelerator, '&&' a literal &, and localized labels often end in '(&X)'.
    value = re.sub(r"\s*\(&([^&()\s])\)", "", raw).strip()
    value = re.sub(r"&&|&(?=\S)", lambda m: "&" if m.group() == "&&" else "", value)
    return " ".join((value or fallback).split())


def safe_text(text, field):
    if any(unicodedata.category(c) == "Cc" for c in text) or len(text.encode("utf-8")) > MAX_LABEL:
        raise ConversionError(f"{field} cannot be represented in Rune's 2048-byte text field")
    return text


class Locations:
    """Store O(nodes) compact parent/ordinal links; construct paths only for report entries."""
    def __init__(self, root):
        self.parents = {root: (None, 0)}
        for p in root.iter():
            seen = {}
            for child in p:
                seen[child.tag] = seen.get(child.tag, 0) + 1
                self.parents[child] = (p, seen[child.tag])

    def __getitem__(self, node):
        parts = []
        while node is not None:
            parent, i = self.parents[node]
            parts.append(f"{node.tag}[{i}]" if i else node.tag)
            node = parent
        result = "/".join(reversed(parts))
        if len(result) > 2048:
            raise ConversionError("source path length exceeds supported depth/length budget")
        return result


BUTTONS = {"Button", "Button_Main_Panel", "Button_Launch"}
CHECKS = {"Button_Check", "Button_Radio"}
COMBOS = {"ComboBox", "ComboBox_Font", "FontComboBox"}


class Converter:
    def __init__(self, src, show_contexts):
        self.src = src
        self.show_contexts = show_contexts
        self.bar = src.find("RIBBON_BAR")
        self.loc = Locations(src)
        self.resources = []
        self.root = ET.Element("customUI", {"xmlns": NS})
        self.tabs = ET.SubElement(ET.SubElement(self.root, "ribbon"), "tabs")
        self.nctrl = self.nitems = 0
        self.by_id = {}
        self.used_ids = set()
        self.warnings = []
        self.nodes = []
        self.counts = {}
        self.tab_n = self.group_n = 0
        self.warn_once = set()
        for e in src.iter("ELEMENT"):
            cmd, value = identity(e)
            if val(e, "ELEMENT_NAME") in BUTTONS | CHECKS | COMBOS:
                if cmd:
                    self.by_id.setdefault(("name", cmd), e)
                if value:
                    self.by_id.setdefault(("value", value), e)

    def warn(self, code, src, detail):
        key = (code, self.loc[src], detail)
        if key not in self.warn_once:
            if len(self.warnings) >= 8192:
                raise ConversionError("too many mapping notices (maximum 8192)")
            self.warn_once.add(key)
            name, number = identity(src)
            self.warnings.append({"code": code, "at": self.loc[src], "detail": detail,
                                  **({"mfc_id_name": name} if name else {}),
                                  **({"mfc_id_value": number} if number else {})})

    def add(self, parent, kind, key, src, label="", attributes=None, role="", origin=None):
        if kind == "item":
            self.nitems += 1
            if self.nitems > MAX_ITEMS:
                raise ConversionError("generated dropdown items exceed Rune's 4096-item limit")
        else:
            self.nctrl += 1
            if self.nctrl > MAX_CONTROLS:
                raise ConversionError("generated controls exceed Rune's 4096-control limit")
        if key in self.used_ids or len(key) > 256:
            raise ConversionError("generated ID collision/length overflow: " + key)
        self.used_ids.add(key)
        attrs = {"id": key}
        if label:
            attrs["label"] = safe_text(label, self.loc[src] + " label")
        if attributes:
            attrs.update(attributes)
        name, number = identity(src)
        semantic_icon = STANDARD_COMMAND_ICONS.get(name) if kind in ("button", "toggleButton", "menu", "splitButton") and role != "split-menu" else None
        if semantic_icon:
            attrs["imageMso"] = semantic_icon
        out = ET.SubElement(parent, kind, attrs)
        self.nodes.append({"id": key, "kind": kind, "source": self.loc[src], "role": role or kind,
                           "mfc_id_name": name or None, "mfc_id_value": number or None,
                           **({"semantic_icon": semantic_icon} if semantic_icon else {}),
                           **({key_: val(src, tag) for tag, key_ in (("INDEX_SMALL", "mfc_index_small"), ("INDEX_LARGE", "mfc_index_large"))
                               if val(src, tag) not in ("", "-1")}),
                           **({"occurrence_source": self.loc[origin], "occurrence_mfc_id_name": identity(origin)[0] or None,
                               "occurrence_mfc_id_value": identity(origin)[1] or None} if origin is not None else {})})
        self.counts[kind] = self.counts.get(kind, 0) + 1
        return out

    def state(self, src, include_size=False):
        result = {}
        def optional_bool(xml_name, target):
            raw = val(src, xml_name)
            if raw:
                if raw.upper() in ("TRUE", "FALSE", "1", "0"):
                    result[target] = "true" if raw.upper() in ("TRUE", "1") else "false"
                else:
                    self.warn("invalid-state", src, f"{xml_name}={raw!r} ignored")
        optional_bool("ENABLED", "enabled")
        optional_bool("VISIBLE", "visible")
        key = val(src, "KEYS")
        if key:
            if key.upper().isalnum() and len(key.upper()) <= 3:
                result["keytip"] = key.upper()
            else:
                self.warn("unrepresentable-keytip", src, "MFC KEYS is not a 1..3 character Rune keytip")
        if include_size and val(src, "ALWAYS_LARGE").upper() in ("TRUE", "1"):
            result["size"] = "large"
        return result

    def command_attrs(self, src, attrs, route, fallback=False):
        name, number = identity(src)
        original = name or number
        if original:
            attrs["tag"] = safe_text(original, "original command tag")
            if route:
                attrs["onAction"] = "MfcCommand"
        elif route:
            attrs["enabled"] = "false"
            self.warn("unbound-command", src, "No original command ID; displayed without an action")
        if fallback:
            self.warn("projected-radio", src, "Radio is projected to a toggle; the owner must enforce mutual exclusion")
        return attrs

    def emit_element(self, parent, src, key, *, origin=None):
        typ = val(src, "ELEMENT_NAME")
        children = elements(src)
        name, number = identity(src)
        label = caption(val(src, "TEXT", val(src, "NAME")), name or number or typ or "Unnamed")
        if typ == "Group":
            self.warn("flattened-group", src, "MFC element group is flattened into its parent, preserving order")
            if val(src, "VISIBLE", "TRUE").upper() in ("FALSE", "0") or val(src, "ENABLED", "TRUE").upper() in ("FALSE", "0"):
                self.warn("group-state", src, "Group-level visibility/enabled state is inherited by the flattened children")
            inherited = self.state(src)
            start = len(parent)
            for i, child in enumerate(children, 1):
                self.emit_element(parent, child, f"{key}_e{i}", origin=origin)
            for child in list(parent)[start:]:
                for field in ("visible", "enabled"):
                    if inherited.get(field) == "false" and not (field == "enabled" and child.tag in ("separator", "menuSeparator")):
                        child.set(field, "false")
            return
        if typ == "Separator":
            kind = "menuSeparator" if parent.tag == "menu" else "separator"
            self.add(parent, kind, key, src, attributes=self.state(src), origin=origin)
            return
        if typ in COMBOS:
            attrs = self.command_attrs(src, self.state(src), True)
            dst = self.add(parent, "dropDown", key, src, label, attrs, origin=origin)
            items = src.findall("ITEMS/ITEM")
            if not items:
                self.warn("runtime-items", src, "No static items in the resource; Delphi must supply the choices with SetItems")
            if typ != "ComboBox" or val(src, "EDIT_BOX").upper() in ("TRUE", "1"):
                self.warn("selection-only", src, "Only dropdown choices are projected; editing/font enumeration requires owner code")
            options = []
            for i, item in enumerate(items, 1):
                # List values are literal strings, not menu mnemonic labels (e.g. 'A&B').
                raw = val(item, "TEXT", val(item, "LABEL", (item.text or "").strip()))
                if not raw:
                    raise ConversionError(f"dropdown item without representable text at {self.loc[item]}")
                item_attrs = {k: v for k, v in self.state(item).items() if k in ("enabled", "visible")}
                item_id = f"{key}_i{i}"
                self.add(dst, "item", item_id, item, " ".join(raw.split()), item_attrs, origin=origin)
                options.append((raw, item_id, item_attrs))
            initial = val(src, "VALUE")
            if initial:
                matches = [ident for raw, ident, st in options if raw == initial and "false" not in st.values()]
                default = next((ident for _, ident, st in options if "false" not in st.values()), None)
                if len(matches) == 1 and default != matches[0]:
                    self.initial.append({"id": key, "selected_id": matches[0]})
                    self.warn("initial-selection", src, "Apply report.initial_patch after import to restore this MFC selection")
                elif len(matches) != 1:
                    self.warn("unresolved-selection", src, "MFC VALUE is not one unique enabled static item; owner must resolve it")
            return
        if typ == "Label":
            # Never turn descriptive text into an active command.
            self.add(parent, "button", key, src, label, {**self.state(src), "enabled": "false"}, "label-placeholder", origin)
            self.warn("label-placeholder", src, "Read-only MFC label shown as a disabled caption; RibbonX v1 has no label control")
            return
        if typ not in BUTTONS | CHECKS:
            self.warn("unsupported-control", src, f"{typ or '(missing ELEMENT_NAME)'} widget is not implemented; no substitute command is executed")
            if children:
                self.warn("preserved-children", src, "Children of an unsupported widget are preserved in an ordinary menu")
                menu = self.add(parent, "menu", key, src, label, self.command_attrs(src, self.state(src), False), origin=origin)
                for i, child in enumerate(children, 1):
                    self.emit_element(menu, child, f"{key}_e{i}", origin=origin)
            return
        kind = "toggleButton" if typ in CHECKS else "button"
        common = self.state(src, True)
        if children:
            # MFC DEFAULT_COMMAND defaults to true: clicking main invokes the command;
            # the arrow opens the children. Without a real ID it can only be a menu.
            default_cmd = val(src, "DEFAULT_COMMAND", "TRUE").upper()
            if default_cmd not in ("TRUE", "FALSE", "0", "1"):
                raise ConversionError("invalid DEFAULT_COMMAND at " + self.loc[src])
            if (name or number) and default_cmd in ("TRUE", "1"):
                split = self.add(parent, "splitButton", key, src, label, self.command_attrs(src, common.copy(), False), origin=origin)
                action = self.command_attrs(src, {}, True, typ == "Button_Radio")
                self.pressed(src, action, kind)
                self.add(split, kind, key + "_action", src, label, action, "split-command", origin)
                arrow_attrs = {}
                arrow_key = val(src, "MENU_KEYS")
                if arrow_key and arrow_key.upper().isalnum() and len(arrow_key.upper()) <= 3:
                    arrow_attrs["keytip"] = arrow_key.upper()
                menu = self.add(split, "menu", key + "_menu", src, label, arrow_attrs, "split-menu", origin)
            else:
                menu = self.add(parent, "menu", key, src, label, self.command_attrs(src, common, False), origin=origin)
            for i, child in enumerate(children, 1):
                self.emit_element(menu, child, f"{key}_e{i}", origin=origin)
            return
        attrs = self.command_attrs(src, common, True, typ == "Button_Radio")
        self.pressed(src, attrs, kind)
        self.add(parent, kind, key, src, label, attrs, origin=origin)

    @staticmethod
    def pressed(src, attrs, kind):
        if kind == "toggleButton" and val(src, "CHECKED").upper() in ("TRUE", "1"):
            attrs["pressed"] = "true"

    def category(self, src, key, context=None):
        self.tab_n += 1
        label = caption(val(src, "NAME", val(src, "TEXT")), f"Tab {self.tab_n}")
        if context is not None:
            prefix = caption(val(context, "TEXT", val(context, "NAME")), "Context")
            label = prefix + ": " + label
            self.warn("context-as-tab", src, ("Contextual category shown as an ordinary tab by explicit --show-contexts preview"
                                              if self.show_contexts else "Contextual category starts hidden. Delphi must activate the proper context with SetVisible"))
        attrs = self.state(src)
        if context is not None and not self.show_contexts:
            attrs["visible"] = "false"
        tab = self.add(self.tabs, "tab", key, src, label, attrs, "context-category" if context is not None else "category")
        if context is not None:
            self.nodes[-1].update({"context_source": self.loc[context], "context_id_name": identity(context)[0] or None,
                                   "context_id_value": identity(context)[1] or None, "context_label": val(context, "TEXT", val(context, "NAME"))})
        for i, panel in enumerate(src.findall("PANELS/PANEL"), 1):
            self.group_n += 1
            gkey = f"{key}_p{i}"
            g = self.add(tab, "group", gkey, panel, caption(val(panel, "NAME"), f"Panel {i}"), self.state(panel), "panel")
            for j, entry in enumerate(elements(panel), 1):
                self.emit_element(g, entry, f"{gkey}_e{j}")
            for launcher_tag in ("LAUNCH_BUTTON", "BUTTON_LAUNCH"):
                for j, launcher in enumerate(panel.findall(launcher_tag), 1):
                    source = launcher.find("ELEMENT")
                    if source is None:
                        source = launcher
                    if any(identity(source)):
                        self.warn("panel-launcher", launcher, "Dialog launcher is shown as an ordinary command")
                        self.emit_element(g, source, f"{gkey}_{launcher_tag.lower()}{j}")
            if not len(g):
                self.warn("empty-panel", panel, "No supported visible widget was projected; this panel has no executable replacement")
        hidden = elements(src)
        if hidden:
            self.warn("category-hidden", src, "Category-level hidden/customization commands are kept in a hidden group, not promoted to visible commands")
            g = self.add(tab, "group", key + "_hidden", src, "Additional commands", {"visible": "false"}, "hidden-category-commands")
            for i, entry in enumerate(hidden, 1):
                self.emit_element(g, entry, f"{key}_h{i}")

    def extras(self):
        main = self.bar.find("CATEGORY_MAIN")
        qt = self.bar.find("QAT_ELEMENTS")
        te = self.bar.find("TAB_ELEMENTS")
        if not (main is not None and elements(main) or qt is not None and qt.findall("ITEMS/ITEM") or te is not None and elements(te)):
            return
        t = self.add(self.tabs, "tab", "mfc_aux", self.bar, "Application", role="projected-auxiliary-tab")
        if main is not None and elements(main):
            self.warn("file-as-group", main, "Application/File menu commands projected to an ordinary group; no native backstage or recent-files service")
            g = self.add(t, "group", "mfc_aux_file", main, caption(val(main, "NAME"), "File"), role="application-menu")
            for i, e in enumerate(elements(main), 1):
                self.emit_element(g, e, f"mfc_aux_f{i}")
        if qt is not None and qt.findall("ITEMS/ITEM"):
            self.warn("qat-as-group", qt, "Quick Access is an ordinary group; repeated command state must be synchronized by the Delphi owner via original ID")
            g = self.add(t, "group", "mfc_aux_qat", qt, "Quick Access", role="qat")
            for i, ref in enumerate(qt.findall("ITEMS/ITEM"), 1):
                key = f"mfc_aux_q{i}"
                name, number = identity(ref)
                defn = self.by_id.get(("name", name)) if name else None
                if defn is None and number:
                    defn = self.by_id.get(("value", number))
                if defn is None:
                    self.warn("unresolved-qat", ref, "No control definition matched this Quick Access command; using original ID as its caption")
                    self.add(g, "button", key, ref, name or number or "Unknown", self.command_attrs(ref, self.state(ref), True), "qat-reference")
                else:
                    before = len(g)
                    self.emit_element(g, defn, key, origin=ref)
                    for e in list(g)[before:]:
                        e.attrib.update({k: v for k, v in self.state(ref).items() if k in ("visible", "enabled")})
        if te is not None and elements(te):
            self.warn("tab-elements-as-group", te, "Tab-row controls are projected to an ordinary group")
            g = self.add(t, "group", "mfc_aux_tabs", te, "Tab commands", role="tab-elements")
            for i, e in enumerate(elements(te), 1):
                self.emit_element(g, e, f"mfc_aux_t{i}")

    def run(self):
        self.initial = []
        version = val(self.src, "HEADER/VERSION")
        if version and version != "1":
            self.warn("resource-version", self.src, "Unrecognized MFC resource version: projecting only recognized structures")
        for i, c in enumerate(self.bar.findall("CATEGORIES/CATEGORY"), 1):
            self.category(c, f"mfc_c{i}")
        for i, ctx in enumerate(self.bar.findall("CONTEXTS/CONTEXT"), 1):
            for j, c in enumerate(ctx.findall("CATEGORIES/CATEGORY"), 1):
                self.category(c, f"mfc_x{i}_c{j}", ctx)
        self.extras()
        if not len(self.tabs):
            raise ConversionError("no supported MFC categories, main menu, QAT or tab-row controls")
        for node in self.src.iter():
            if node.tag in ("IMAGE", "IMAGE_SMALL", "IMAGE_LARGE", "IMAGE_HOT", "IMAGE_HC") and any(identity(node)):
                self.resources.append({"source": self.loc[node], "mfc_id_name": identity(node)[0] or None, "mfc_id_value": identity(node)[1] or None})
                self.warn("bitmap-resource", node, "MFC bitmap strip not embedded; supply an appropriate Rune icon or render the control without it")
            if node.tag == "RECENT_FILE_LIST" and val(node, "ENABLE").upper() in ("TRUE", "1"):
                self.warn("recent-files", node, "Recent files are populated by the MFC application, not stored in the markup")
        if any((n.text or "").strip() not in ("", "-1") for key in ("INDEX_SMALL", "INDEX_LARGE") for n in self.bar.iter(key)):
            self.warn("image-indices", self.bar, "Image-strip indices cannot be resolved from the XML alone; any imageMso assigned uses an exact standard command NAME, not the bitmap index")
        for n in self.bar:
            if n.tag not in {"ELEMENT_NAME","ENABLE_TOOLTIPS","ENABLE_TOOLTIPS_DESCRIPTION","ENABLE_KEYS",
                             "ENABLE_PRINTPREVIEW","ENABLE_DRAWUSINGFONT","IMAGE","BUTTON_MAIN",
                             "CATEGORY_MAIN","QAT_ELEMENTS","TAB_ELEMENTS","CATEGORIES","CONTEXTS"}:
                self.warn("unknown-ribbon-section", n, f"Ribbon-level section {n.tag} is not projected")
        if any(n.tag == "STATUS_BAR" for n in self.src):
            self.warn("status-bar", self.src, "MFC status bar is outside the Ribbon container")
        def validate_depth(parent, depth):
            if depth > 32:
                raise ConversionError("generated Ribbon controls exceed Rune's 32-level depth limit")
            for n in parent:
                if n.tag != "item":
                    validate_depth(n, depth + 1)
        for t in self.tabs:
            validate_depth(t, 1)
        ET.indent(self.root, space="  ")
        xml = ET.tostring(self.root, encoding="utf-8", xml_declaration=True) + b"\n"
        if len(xml) > MAX_OUTPUT:
            raise ConversionError("generated Ribbon XML exceeds Rune's 1 MiB limit")
        report = {"schema": 1, "source_format": "AFX_RIBBON", "source_version": val(self.src, "HEADER/VERSION") or None,
                  "target_namespace": NS, "counts": dict(sorted(self.counts.items())),
                  "source_categories": self.tab_n, "source_panels": self.group_n,
                  "show_contexts": self.show_contexts, "on_action": "MfcCommand", "initial_patch": {"controls": self.initial},
                  "nodes": self.nodes, "bitmap_resources": self.resources, "warnings": self.warnings}
        return xml, report


def convert(data: bytes, *, show_contexts=False):
    """Return UTF-8 RibbonX and its report. Context tabs stay hidden unless preview is requested."""
    xml, report = Converter(parse_resource(data), show_contexts).run()
    report["source_sha256"] = hashlib.sha256(data).hexdigest()
    report["ribbonx_sha256"] = hashlib.sha256(xml).hexdigest()
    return xml, report


def same_path(a: Path, b: Path) -> bool:
    return a.resolve() == b.resolve() or (a.exists() and b.exists() and a.samefile(b))


def publish(outputs):
    # Stage every destination before its first replacement. Each replacement is atomic; two
    # paths cannot be replaced atomically together. Consumers of initial_patch must verify
    # ribbonx_sha256 against the exact XML. A locked XML must not publish a new sidecar.
    pending = []
    try:
        for path, data in outputs:
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
                pending.append((Path(out.name), path))
                out.write(data)
        for tmp, dest in pending:
            os.replace(tmp, dest)
    finally:
        for tmp, _ in pending:
            tmp.unlink(missing_ok=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", type=Path, help="Local .mfcribbon-ms resource")
    ap.add_argument("-o", "--output", type=Path, required=True, help="Destination RibbonX XML")
    ap.add_argument("--report", type=Path, help="JSON with original command IDs, mappings and losses")
    ap.add_argument("--show-contexts", action="store_true", help="Gallery mode: show contextual tabs without an MFC document context (normally hidden)")
    args = ap.parse_args(argv)
    try:
        files = [args.input, args.output] + ([args.report] if args.report else [])
        if any(same_path(a, b) for i, a in enumerate(files) for b in files[i + 1:]):
            raise ConversionError("source, output and report must be different files")
        for path in files[1:]:
            if not path.parent.is_dir() or path.is_dir():
                raise ConversionError(f"not a writable file destination: {path}")
        with args.input.open("rb") as f:
            xml, report = convert(f.read(MAX_INPUT + 1), show_contexts=args.show_contexts)
        outputs = [(args.output, xml)]
        if args.report:
            outputs.append((args.report, (json.dumps(report, ensure_ascii=False, indent=2) + "\n").encode("utf-8")))
        publish(outputs)
        print(f"{report['source_categories']} categories, {report['source_panels']} panels, "
              f"{len(report['nodes'])} exported nodes; {len(report['warnings'])} mapping notices.", file=sys.stderr)
        if not args.report:
            for w in report['warnings']:
                print(f"{w['code']}: {w['at']}: {w['detail']}", file=sys.stderr)
        return 0
    except (OSError, ValueError, TypeError) as err:
        print(f"Conversion failed: {err}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
