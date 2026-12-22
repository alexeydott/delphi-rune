"""Independent exact-input MFC projection checks stacked over the unchanged Wave 1 oracle."""
from __future__ import annotations

from collections import Counter, defaultdict
from copy import deepcopy
from xml.etree import ElementTree as ET

from ribbon_wave1_reference import NAMESPACE, by_id, require
from ribbon_wave1_reference import verify_delta as verify_wave1_delta

SOURCE_TYPES = {"Edit", "ComboBox", "ComboBox_Font", "FontComboBox"}
EDITOR_KINDS = {"editBox", "comboBox", "spinBox", "fontComboBox"}
RAW_FIELDS = ("ELEMENT_NAME","EDIT_BOX","SPIN_BUTTONS","DROPDOWN_LIST","DROPDOWN_LIST_RESIZE",
              "WIDTH","WIDTH_FLOATY","STYLE","VALUE","MIN","MAX","STEP","FONT_TYPE","CHAR_SET",
              "PITCH_AND_FAMILY","MAX_LENGTH","READ_ONLY","ALWAYS_LARGE")
LICENSED = {
    # original command id -> stable Ribbon id / kind / static count
    "bim": {"32800":("mfc_c1_p3_e2","comboBox",0),"32837":("mfc_c3_p2_e1","comboBox",0)},
    "fbx": {"32789":("mfc_c3_p3_e2","comboBox",4),"32775":("mfc_c4_p1_e3","comboBox",0)},
    "gadgets": {"32888":("mfc_c4_p2_e1_e3","editBox",0),
                "32909":("mfc_c5_p1_e1","editBox",0),"32913":("mfc_c5_p2_e1","editBox",0),
                "32910":("mfc_c5_p1_e2","spinBox",0),"32914":("mfc_c5_p2_e2","spinBox",0),
                "32911":("mfc_c5_p1_e3","comboBox",21),"32915":("mfc_c5_p2_e3","comboBox",21),
                "32916":("mfc_c5_p3_e1","fontComboBox",0)},
    "tulip": {},
}


def raw(node, name):
    child = node.find(name)
    return None if child is None else child.text or ""


def flag(node, name):
    return (raw(node, name) or "").strip().upper() in ("TRUE", "1")


def source_editors(source):
    def visit(node, path):
        if node.tag == "ELEMENT" and (raw(node,"ELEMENT_NAME") or "").strip() in SOURCE_TYPES:
            yield path, node
        sibling_counts = Counter()
        for child in node:
            sibling_counts[child.tag] += 1
            yield from visit(child, f"{path}/{child.tag}[{sibling_counts[child.tag]}]")
    root = ET.fromstring(source)
    return dict(visit(root, root.tag))


def check_one(context, node, element, row, warnings):
    source_kind = (raw(node,"ELEMENT_NAME") or "").strip()
    font = source_kind in ("ComboBox_Font","FontComboBox")
    combo = source_kind == "ComboBox" or font
    popup = raw(node,"DROPDOWN_LIST") is None or flag(node,"DROPDOWN_LIST")
    expected = ("fontComboBox" if font else "comboBox") if combo and popup else (
        "spinBox" if not combo and flag(node,"SPIN_BUTTONS") else "editBox")
    ident = row["id"]
    require(row["kind"] == expected and row["role"] == expected and element.tag == NAMESPACE+expected,
            f"{context}: projected {ident} as {row['kind']}, expected {expected}")
    require(row.get("mfc_input") == {k:raw(node,k) for k in RAW_FIELDS if raw(node,k) is not None},
            f"{context}: missing or fabricated raw input metadata for {ident}")
    tag = (raw(node,"ID/NAME") or "").strip() or (raw(node,"ID/VALUE") or "").strip()
    require(element.get("onAction") is None and element.get("onChange") == ("MfcCommand" if tag else None)
            and element.get("tag") == (tag or None), f"{context}: wrong owner command route {ident}")
    if not tag:
        require(element.get("enabled") == "false", f"{context}: unbound editor enabled")
    original_caption = raw(node,"TEXT") or raw(node,"NAME") or ""
    if not original_caption.strip():
        require(element.get("label") == "", f"{context}: nameless editor became a command number")
    width = int(raw(node,"WIDTH") or 0)
    require(element.get("width") == (str(width) if 24 <= width <= 2048 else None),
            f"{context}: width is neither exact nor omitted")
    if width and not 24 <= width <= 2048:
        require("input-width" in warnings, f"{context}: out-of-range authored width lost silently")
    if int(raw(node,"WIDTH_FLOATY") or 0) or flag(node,"DROPDOWN_LIST_RESIZE") or flag(node,"READ_ONLY"):
        require("native-input-hints" in warnings, f"{context}: unsupported MFC style lost silently")
    initial = raw(node,"VALUE")
    inputs = node.findall("ITEMS/ITEM")
    items = list(element)
    if expected != "comboBox":
        require(not items, f"{context}: fabricated static choices under {ident}")
    if expected == "spinBox":
        lo = int(raw(node,"MIN") or 0)
        wanted = (lo, int(raw(node,"MAX") or 100), int(raw(node,"STEP") or 1),
                  int(initial) if initial is not None else lo)
        require(tuple(int(element.get(k)) for k in ("min","max","step","value")) == wanted
                and element.get("text") is None, f"{context}: changed signed range or value")
    elif expected == "fontComboBox":
        require(element.get("text") == initial and element.get("selectedId") is None,
                f"{context}: requested source font value lost or invented")
        if any(raw(node,k) is not None for k in ("FONT_TYPE","CHAR_SET","PITCH_AND_FAMILY")):
            require("native-font-filter" in warnings, f"{context}: false native font-filter support")
    elif expected == "editBox":
        require(element.get("text") == initial, f"{context}: initial edit buffer trimmed or changed")
    else:
        editable = flag(node,"EDIT_BOX")
        require(element.get("editable") == str(editable).lower(),f"{context}: original editability lost")
        require(len(items)==len(inputs),f"{context}: static choices were invented or omitted")
        matches=[]
        for i,(before,after) in enumerate(zip(inputs,items),1):
            label=raw(before,"TEXT")
            if label is None: label=raw(before,"LABEL")
            if label is None: label=before.text or ""
            iid=f"{ident}_i{i}"
            require(after.tag == NAMESPACE+"item" and after.get("id")==iid and after.get("label")==label,
                    f"{context}: static item order/ID/text changed at {ident}/{i}")
            for property in ("enabled","visible"):
                original=(raw(before,property.upper()) or "true").strip().upper() not in ("FALSE","0")
                result=after.get(property,"true")!="false"
                require(result==original, f"{context}: static item state changed at {ident}/{i}: {property}")
            if initial is not None and label==initial and after.get("enabled")!="false" and after.get("visible")!="false":
                matches.append(iid)
        selected=matches[0] if len(matches)==1 else None
        require(element.get("selectedId")==selected and element.get("text")==(
                    initial if editable and selected is None else None),
                f"{context}: ambiguous/hidden/free value turned into the wrong static choice")
        if not inputs:
            require("runtime-items" in warnings,f"{context}: forgot runtime choice source disclosure")
        if len(matches)>1 or (not editable and initial and selected is None):
            require("unresolved-selection" in warnings,f"{context}: unresolved static selection not reported")
    if raw(node,"MAX_LENGTH") is not None and expected!="spinBox":
        require(element.get("maxLength")==str(int(raw(node,"MAX_LENGTH"))),
                f"{context}: authored text scalar limit lost")
    return ident, expected, len(items)


def clean_projection(tree, report, scope, ids, *, incoming):
    for parent in tree.iter():
        for child in tuple(parent):
            if child.get("id") in ids:
                parent.remove(child)
    local_warning = lambda warning: scope(warning["at"]) or (
        warning["code"]=="empty-panel" and scope(warning["at"],ancestor=True))
    copy=deepcopy(report)
    copy["nodes"]=[row for row in report["nodes"] if not scope(row["source"])]
    # Only a moved, verified legacy static selection can be removed here.
    local_updates=[u for u in report["initial_patch"]["controls"] if u["id"] in ids]
    if incoming:
        require(not local_updates,"Wave 2 inline selection must not also apply an owner patch")
    copy["initial_patch"]["controls"]=[u for u in report["initial_patch"]["controls"] if u["id"] not in ids]
    copy["warnings"]=[w for w in report["warnings"] if not local_warning(w)]
    copy["counts"]=dict(Counter(n.tag.removeprefix(NAMESPACE) for n in by_id(tree).values()))
    return ET.tostring(tree,encoding="utf-8"),copy


def verify_delta(source, xml, report, reference_xml, reference_report, *, context, licensed=None):
    original=source_editors(source)
    if not original:
        require(licensed is None or LICENSED[licensed]=={},f"{context}: licensed source editor disappeared")
        return {"wave1":verify_wave1_delta(source,xml,report,reference_xml,reference_report,context=context),
                "wave2":{},"static_items":0}
    actual_tree, legacy_tree = ET.fromstring(xml), ET.fromstring(reference_xml)
    actual_by_id=by_id(actual_tree)
    grouped=defaultdict(list)
    for row in report["nodes"]: grouped[row["source"]].append(row)
    notes=defaultdict(set)
    for w in report["warnings"]: notes[w["at"]].add(w["code"])
    seen={}
    for path,node in original.items():
        rows=grouped[path]
        require(len(rows)==1,f"{context}: expected exactly one real editor from {path}: {rows!r}")
        row=rows[0]
        # Multiple custom placements may use the same MFC command. The licensed
        # inventory additionally has a fixed one-per-command witness.
        key=((raw(node,"ID/VALUE") or "").strip() or path) if licensed else path
        require(key not in seen,f"{context}: duplicate source occurrence for {key}")
        seen[key]=check_one(context,node,actual_by_id[row["id"]],row,notes[path])
        for i,item in enumerate(actual_by_id[row["id"]],1):
            item_source=f"{path}/ITEMS[1]/ITEM[{i}]"
            actual_rows=grouped[item_source]
            require(len(actual_rows)==1 and actual_rows[0]["id"]==item.get("id")
                    and actual_rows[0]["kind"]=="item",f"{context}: ordered item provenance lost at {item_source}")
    if licensed is not None:
        require(seen==LICENSED[licensed],f"{context}: unexpected licensed editor/ID/item inventory {seen!r}")
    # Differences are justified by source identity, not by output label/kind alone.
    descendants=tuple(path+"/ITEMS[" for path in original)
    def belongs(path,ancestor=False):
        if ancestor: return any(p.startswith(path+"/") for p in original)
        return path in original or path.startswith(descendants)
    # Strip only outer input controls from each XML. Their child items are
    # removed with them; matching child provenance remains in the exact report checks above.
    new={row["id"] for row in report["nodes"] if row["source"] in original}
    old={row["id"] for row in reference_report["nodes"] if row["source"] in original}
    clean, cr=clean_projection(actual_tree,report,belongs,new,incoming=True)
    ref, rr=clean_projection(legacy_tree,reference_report,belongs,old,incoming=False)
    return {"wave1":verify_wave1_delta(source,clean,cr,ref,rr,context=context),
            "wave2":dict(Counter(v[1] for v in seen.values())), "static_items":sum(v[2] for v in seen.values())}
