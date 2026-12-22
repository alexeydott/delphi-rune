"""Independent, narrowly scoped comparison to the frozen pre-Wave-1 converter.

Only actual MFC Label/Slider/Progress/Button_LinkCtrl occurrences may differ.
Beware: this is not a second converter. All unaffected output shape and
machine-report data, including source IDs, ordering and sidecars, must agree.
"""
from collections import Counter, defaultdict
from xml.etree import ElementTree as ET

NAMESPACE = "{http://schemas.microsoft.com/office/2009/07/customui}"
SOURCE_KINDS = {"Label": "label", "Slider": "slider", "Progress": "progress", "Button_LinkCtrl": "hyperlink"}
EXPECTED_LICENSED = {
    "bim": {"label": 1},
    "fbx": {"label": 1},
    "gadgets": {"label": 9, "slider": 2, "progress": 2, "hyperlink": 3},
    "tulip": {"label": 1},
}


def require(ok, message):
    if not ok:
        raise AssertionError(message)


def original_occurrences(source):
    def visit(node, path):
        if node.tag == "ELEMENT":
            t = (node.findtext("ELEMENT_NAME") or "").strip()
            if t in SOURCE_KINDS:
                yield path, (t, node)
        seen = Counter()
        for child in node:
            seen[child.tag] += 1
            yield from visit(child, f"{path}/{child.tag}[{seen[child.tag]}]")
    root = ET.fromstring(source)
    return dict(visit(root, root.tag))


def value(node, name, default=""):
    return (node.findtext(name) or "").strip() or default


def truth(s):
    return s.strip().upper() in ("TRUE", "1")


def by_id(root):
    return {e.get("id"):e for e in root.iter() if e.get("id") is not None}


def tree_view(root, excluded):
    # Skip only explicitly verified source occurrences. Compare the remaining
    # actual parent structure, attributes/captions and order, not a row set.
    return (root.tag, dict(root.attrib), (root.text or "").strip(),
            [(tree_view(c, excluded), (c.tail or "").strip()) for c in root if c.get("id") not in excluded])


def verify_delta(source, xml, report, reference_xml, reference_report, *, context):
    fresh = ET.fromstring(xml)
    old = ET.fromstring(reference_xml)
    real, legacy = by_id(fresh), by_id(old)
    wave = original_occurrences(source)
    reference_ids = defaultdict(list)
    projected = defaultdict(list)
    for row in reference_report["nodes"]:
        reference_ids[row["source"]].append(row)
    for row in report["nodes"]:
        projected[row["source"]].append(row)
    new_ids, old_ids = set(), set()
    observed = Counter()
    nested_file_labels = 0

    for at, (src_type, node) in wave.items():
        kind = SOURCE_KINDS[src_type]
        out = projected[at]
        require(len(out) == 1, f"{context}: expected exactly one {kind} for {at}, got {out!r}")
        row = out[0]
        ident = row["id"]
        el = real.get(ident)
        require(el is not None and el.tag == NAMESPACE + kind and row["kind"] == kind,
                f"{context}: {at} projected to the wrong type: {row!r}")
        require(ident not in new_ids, f"{context}: two Wave-1 source occurrences share {ident}")
        observed[kind] += 1
        new_ids.add(ident)
        name, number = value(node, "ID/NAME") or None, value(node, "ID/VALUE") or None
        require((row["mfc_id_name"],row["mfc_id_value"]) == (name,number), f"{context}: lost original id at {at}")
        if kind == "label":
            former = reference_ids[at]
            require(len(former)==1 and former[0]["role"] == "label-placeholder" and former[0]["id"] == ident,
                    f"{context}: passive label lost its legacy occurrence identity {at}")
            old_ids.add(ident)
            require(el.get("label") == legacy[ident].get("label"), f"{context}: label text changed at {at}")
            require(el.get("onAction") is None and el.get("onPreview") is None and el.get("keytip") is None,
                    f"{context}: static label has an executable/focus shortcut at {at}")
            require(el.get("enabled") != "false" or value(node,"ENABLED") in ("FALSE","0"),
                    f"{context}: label stayed artificially disabled at {at}")
            nested_file_labels += int("/CATEGORY_MAIN[" in at)
        elif kind in ("slider","progress"):
            require(not reference_ids[at], f"{context}: unexpected legacy {kind} definition at {at}")
            lo,hi = int(value(node,"MIN","0")),int(value(node,"MAX","100"))
            position = int(value(node,"POS",str(lo)))
            typed=(int(el.get("min","0")),int(el.get("max","100")),int(el.get("value",el.get("min","0"))))
            require(typed == (lo,hi,position), f"{context}: wrong range/position at {at}: {typed!r}")
            if kind=="slider":
                require(int(el.get("step","1")) == 1 and truth(el.get("zoomButtons","false")) == truth(value(node,"ZOOM_BUTTONS")),
                        f"{context}: slider step or +/- semantic lost at {at}")
                require(el.get("onAction")=="MfcCommand" and el.get("tag")== (name or number),
                        f"{context}: slider commit is not bound to its original owner command at {at}")
            else:
                require(truth(el.get("indeterminate","false")) == truth(value(node,"INFINITE")),
                        f"{context}: INFINITE flag lost at {at}")
                require(el.get("onAction") is None and el.get("onPreview") is None and el.get("keytip") is None,
                        f"{context}: display-only progress has an action at {at}")
        elif kind == "hyperlink":
            require(not reference_ids[at], f"{context}: unexpected legacy hyperlink at {at}")
            require(el.get("href") == value(node,"LINK") and el.get("onAction") == "MfcCommand"
                    and el.get("tag") == (name or number),
                    f"{context}: hyperlink went beyond/suppressed inert original metadata at {at}")

    require(tree_view(fresh,new_ids)==tree_view(old,old_ids), f"{context}: unrelated Ribbon XML changed outside Wave 1")
    require([x for x in report["nodes"] if x["source"] not in wave] ==
            [x for x in reference_report["nodes"] if x["source"] not in wave],
            f"{context}: non-Wave-1 report node metadata/order changed")

    for warning in report["warnings"]:
        require(not (warning["at"] in wave and warning["code"] in ("unsupported-control","label-placeholder")),
                f"{context}: typed control still reported as missing/placeholder at {warning['at']}")
    def local_warning(w):
        at, code = w["at"], w["code"]
        return at in wave or (code=="empty-panel" and any(p.startswith(at+"/") for p in wave))
    def global_warnings(r):
        return [{k:v for k,v in w.items() if k != "detail"} for w in r["warnings"] if not local_warning(w)]
    require(global_warnings(report)==global_warnings(reference_report),
            f"{context}: unrelated warnings, codes or paths changed")
    skip={"nodes","warnings","counts","ribbonx_sha256"}
    require({k:v for k,v in report.items() if k not in skip} ==
            {k:v for k,v in reference_report.items() if k not in skip},
            f"{context}: non-Wave-1 report/sidecar/digest metadata changed")
    require(dict(Counter(n.tag.removeprefix(NAMESPACE) for n in real.values())) == report["counts"],
            f"{context}: report counts differ from exact XML")
    return {"types":dict(observed),"nested_file_labels":nested_file_labels}


def verify_licensed_summary(name, coverage):
    require(coverage["types"]==EXPECTED_LICENSED[name],
            f"{name}: licensed fixture restored the wrong controls: {coverage['types']!r}")
