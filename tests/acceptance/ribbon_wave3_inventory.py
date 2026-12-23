"""Read-only Wave 3 inventory of the four licensed, immutable MFC inputs."""
from __future__ import annotations

from collections import Counter
import hashlib
import json
from pathlib import Path
import re
from xml.etree import ElementTree as ET

from ribbon_wave1_reference import require


ROOT = Path(__file__).resolve().parents[2]
BAR = "AFX_RIBBON/RIBBON_BAR[1]"
FIXTURES = ("bim", "fbx", "gadgets", "tulip")
SOURCE_SHA256 = {
    "bim": "bb5ce4fff1ad12bbb4874f7e9940b279104b9c65239a58ea82db9e4fd06aa787",
    "fbx": "bf3c28aad96dee0fcd6294a18464193f9e8dde3b03dd93775e24d397e0751c30",
    "gadgets": "3ce5f324a1335e35ec070b24d4a072c89d4a07ef90c4ce2c7183c8f08eee0c93",
    "tulip": "c18b30bbd5702b51c53696a8f3ba3d0fa7bdbdfe098948afdcd673845a9cf195",
}
SOURCE_COMPOUNDS = {"Button_Color": "colorPalette", "Button_Gallery": "gallery", "Button_Undo": "undoList"}
ORDINARY_SLOT = re.compile(
    rf"{re.escape(BAR)}/CATEGORIES\[1\]/CATEGORY\[(\d+)\]/PANELS\[1\]/PANEL\[(\d+)\]/ELEMENTS\[1\]/ELEMENT\[(\d+)\]"
)
EXPECTED_SLOTS = {
    "bim": {},
    "fbx": {"32786": ("mfc_c1_p3_e2", "colorPalette")},
    "gadgets": {
        "32881": ("mfc_c2_p1_e1", "gallery"), "32882": ("mfc_c2_p1_e2", "gallery"),
        "32883": ("mfc_c2_p2_e1", "gallery"), "32884": ("mfc_c2_p2_e2", "gallery"),
        "32885": ("mfc_c2_p2_e3", "gallery"),
        "32901": ("mfc_c3_p1_e1", "colorPalette"), "32902": ("mfc_c3_p1_e2", "colorPalette"),
        "32900": ("mfc_c3_p1_e3", "colorPalette"), "32903": ("mfc_c3_p2_e1", "colorPalette"),
        "32904": ("mfc_c3_p2_e2", "colorPalette"), "32905": ("mfc_c3_p2_e3", "colorPalette"),
        "32906": ("mfc_c3_p3_e1", "colorPalette"), "32907": ("mfc_c3_p3_e2", "colorPalette"),
        "32908": ("mfc_c3_p3_e3", "colorPalette"), "32930": ("mfc_c3_p4_e1", "colorPalette"),
        "32919": ("mfc_c6_p1_e1", "undoList"),
    },
    "tulip": {},
}
EXPECTED_PINS = {
    "bim": ("57600", "57601"),
    "fbx": ("57600", "57601", "57603", "57608"),
    "gadgets": ("57600", "57601", "57603", "57604", "57608", "57609"),
    "tulip": ("57600", "57643", "57644", "57601", "57603", "57608"),
}
EXPECTED_UNPINNED = {"gadgets": ("57601", "57603", "57609")}
EXPECTED_IMAGES = {"bim": 10, "fbx": 8, "gadgets": 22, "tulip": 15}
EXPECTED_TAB_BAR = {"bim": 6, "fbx": 7, "gadgets": 6, "tulip": 13}
EXPECTED_FILE_COUNTS = {
    "bim": {"Button": 3, "Button_Main_Panel": 1},
    "fbx": {"Button": 9, "Button_Main_Panel": 1, "Label": 1, "Separator": 1},
    "gadgets": {"Button": 8, "Button_Main_Panel": 2, "Label": 1},
    "tulip": {"Button": 17, "Button_Main_Panel": 1, "Label": 1, "Separator": 2},
}
EXPECTED_CONTEXTS = {
    "tulip": (("32818", "Dialog"), ("32805", "Flowchart"), ("32804", "Network"), ("32803", "UML")),
}


def iter_paths(node, path=None):
    """Provide one-based physical source paths, even for repeated command IDs."""
    path = path or node.tag
    yield path, node
    siblings = Counter()
    for c in node:
        siblings[c.tag] += 1
        yield from iter_paths(c, f"{path}/{c.tag}[{siblings[c.tag]}]")


def scalar(n, key, default=""):
    return n.findtext(key, default).strip()


def flag(n, key, default=False):
    raw = scalar(n, key)
    if not raw:
        return default
    require(raw.upper() in ("TRUE", "FALSE", "1", "0"), f"unexpected native source bool: {key}={raw!r}")
    return raw.upper() in ("TRUE", "1")


def numeric_components(raw, count):
    if not raw:
        return None
    parts = tuple(int(c.strip()) for c in raw.split(","))
    require(len(parts) == count, f"invalid authored component count: {raw!r}")
    return parts


def source_slot(path):
    match = ORDINARY_SLOT.fullmatch(path)
    require(match is not None, f"licensed compound moved outside its expected ordinary MFC slot: {path}")
    cat, panel, occurrence = match.groups()
    return f"mfc_c{cat}_p{panel}_e{occurrence}"


def compound(path, node, source_kind):
    out = {
        "source": path, "id": source_slot(path), "kind": SOURCE_COMPOUNDS[source_kind],
        "command_name": scalar(node, "ID/NAME") or None, "command_number": scalar(node, "ID/VALUE") or None,
        "caption": scalar(node, "TEXT"), "inline": not flag(node, "BUTTON_MODE"),
        "default_command": flag(node, "DEFAULT_COMMAND"), "large": flag(node, "ALWAYS_LARGE"),
        "simple_look": flag(node, "SIMPLE_LOOK"), "columns": int(scalar(node, "ICONS_IN_ROW")),
        "item_size": numeric_components(scalar(node, "SIZE_ICON"), 2),
        "resource_number": scalar(node, "IMAGE/ID/VALUE") or None,
        "menu_resize": ("vertical" if flag(node, "MENU_RESIZE_VERTICAL") else "both")
                       if flag(node, "MENU_RESIZE") else "none",
        "explicit_items": len(node.findall("ITEMS/ITEM")),
        "secondary": [(scalar(c, "ID/VALUE"), scalar(c, "TEXT")) for c in node.findall("ELEMENTS/ELEMENT")],
    }
    if source_kind == "Button_Color":
        rgb = numeric_components(scalar(node, "COLOR"), 3)
        require(rgb is not None and all(0 <= c <= 255 for c in rgb), f"bad original RGB at {path}")
        automatic_ink = numeric_components(scalar(node, "AUTOMATIC_BTN/COLOR"), 3)
        require(automatic_ink is not None, f"no original automatic/no-color visual token at {path}")
        out.update(rgb=rgb, automatic_ink=automatic_ink,
                   automatic_label=scalar(node, "AUTOMATIC_BTN/LABEL"),
                   automatic_tooltip=scalar(node, "AUTOMATIC_BTN/TOOLTIP"),
                   automatic_top=flag(node, "AUTOMATIC_BTN/PALETTE_TOP"),
                   automatic_border=flag(node, "AUTOMATIC_BTN/BORDER"),
                   other_label=scalar(node, "OTHER_BTN/LABEL"), other_tooltip=scalar(node, "OTHER_BTN/TOOLTIP"))
    return out


def licensed_inventory(data, fixture):
    identity = hashlib.sha256(data).hexdigest()
    require(identity == SOURCE_SHA256[fixture],
            f"{fixture}: source fixture identity changed; review its actual data instead of updating an expectation silently")
    root = ET.fromstring(data)
    bar = root.find("RIBBON_BAR")
    require(root.tag == "AFX_RIBBON" and bar is not None, f"{fixture}: wrong MFC source shape")
    records, bitmap = {}, []
    for path, node in iter_paths(root):
        kind = scalar(node, "ELEMENT_NAME") if node.tag == "ELEMENT" else ""
        if kind in SOURCE_COMPOUNDS:
            row = compound(path, node, kind)
            command = row["command_number"]
            require(command and command not in records, f"{fixture}: duplicate or missing licensed command number at {path}")
            records[command] = row
        if node.tag in ("IMAGE", "IMAGE_SMALL", "IMAGE_LARGE") and node.find("ID") is not None:
            bitmap.append({"source": path, "mfc_id_name": scalar(node, "ID/NAME") or None,
                           "mfc_id_value": scalar(node, "ID/VALUE") or None})
    require({k: (v["id"], v["kind"]) for k,v in records.items()} == EXPECTED_SLOTS[fixture],
            f"{fixture}: not the exact licensed compound inventory")
    # The source contains the bitmap IDs, not the pixels or five lists of image items.
    require(all(v["resource_number"] == "164" and v["explicit_items"] == 0
                for v in records.values() if v["kind"] == "gallery"), f"{fixture}: unexpected authored gallery asset list")
    if fixture == "gadgets":
        require(records["32885"]["secondary"] == [("32864", "Item 1"), ("32865", "Item 2"), ("32866", "Item 3")]
                and records["32919"]["explicit_items"] == 0 and not records["32919"]["secondary"]
                and records["32930"]["automatic_label"] == "&No Color", "complex licensed cases lost")
    require(len(bitmap) == EXPECTED_IMAGES[fixture], f"{fixture}: wrong count of original bitmap resource references")
    pins, qat = [], bar.find("QAT_ELEMENTS")
    require(qat is not None and flag(qat, "QAT_TOP"), f"{fixture}: original QAT position/shape changed")
    for i, n in enumerate(qat.findall("ITEMS/ITEM"), 1):
        pins.append({"source": f"{BAR}/QAT_ELEMENTS[1]/ITEMS[1]/ITEM[{i}]", "id": f"mfc_aux_q{i}",
                     "command_name": scalar(n, "ID/NAME") or None, "command_number": scalar(n, "ID/VALUE"),
                     "pinned": flag(n, "VISIBLE", True)})
    require(tuple(p["command_number"] for p in pins) == EXPECTED_PINS[fixture] and
            tuple(p["command_number"] for p in pins if not p["pinned"]) == EXPECTED_UNPINNED.get(fixture, ()),
            f"{fixture}: changed exact QAT order/default visibility")
    recent, file = {}, bar.find("CATEGORY_MAIN")
    require(file is not None, f"{fixture}: application menu fixture disappeared")
    source_file_roles = Counter(scalar(n, "ELEMENT_NAME") for n in file.iter("ELEMENT"))
    require(source_file_roles == EXPECTED_FILE_COUNTS[fixture], f"{fixture}: original File subtree differs")
    native_mru = file.find("RECENT_FILE_LIST")
    require(native_mru is not None and flag(native_mru, "ENABLE"),
            f"{fixture}: explicit recent-list slot disappeared")
    recent = {"label": scalar(native_mru,"LABEL"), "width": int(scalar(native_mru,"WIDTH")),
              "authored_items": len(native_mru.findall("ITEMS/ITEM"))}
    require(recent["width"] == 300 and recent["authored_items"] == 0 and recent["label"],
            f"{fixture}: do not count arbitrary application recent documents from a resource declaration")
    contexts = [{
        "source": f"{BAR}/CONTEXTS[1]/CONTEXT[{i}]",
        "number": scalar(n, "ID/VALUE"), "name": scalar(n, "ID/NAME"), "label": scalar(n, "TEXT"),
        "color_code": scalar(n, "COLOR"), "tab_ids": [f"mfc_x{i}_c{t}" for t,_ in enumerate(n.findall("CATEGORIES/CATEGORY"),1)],
    } for i,n in enumerate(bar.findall("CONTEXTS/CONTEXT"),1)]
    require(tuple((v["number"], v["label"]) for v in contexts) == EXPECTED_CONTEXTS.get(fixture, ()),
            f"{fixture}: exact native context order/labels lost")
    require(all(len(c["tab_ids"]) == 1 for c in contexts), f"{fixture}: context tab placement changed")
    tab_bar = len(bar.findall("TAB_ELEMENTS//ELEMENT"))
    require(tab_bar == EXPECTED_TAB_BAR[fixture], f"{fixture}: raw unrelated tab-row commands were not counted")
    return {"source_sha256": identity, "compounds": records, "qat": {"position": "above", "items": pins},
            "backstage": {"title": scalar(file,"NAME"),"mfc_keytip": scalar(bar,"BUTTON_MAIN/KEYS"),
                          "source_file_roles": dict(source_file_roles),"recent": recent},
            "contexts": contexts, "bitmap_resources": bitmap, "unrelated_tab_row_source_elements": tab_bar}


def main():
    report = {}
    for name in FIXTURES:
        file = ROOT / "examples" / "pascal" / "RuneRibbonGallery" / "samples" / f"ribbon-sample-mfc-{name}.mfcribbon-ms"
        report[name] = licensed_inventory(file.read_bytes(), name)
    print(json.dumps(report,indent=2))


if __name__ == "__main__":
    main()
