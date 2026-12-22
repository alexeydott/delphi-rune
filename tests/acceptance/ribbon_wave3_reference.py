"""Independent Wave 3 deltas with the unaffected sections pinned to accepted Wave 2."""
from __future__ import annotations

from collections import Counter
import hashlib
import json
from pathlib import Path
from xml.etree import ElementTree as ET

from ribbon_wave1_reference import NAMESPACE as NS, original_occurrences, require
from ribbon_wave2_reference import source_editors
from ribbon_wave3_inventory import BAR, SOURCE_COMPOUNDS, FIXTURES, iter_paths, licensed_inventory, scalar, flag


PINNED_WAVE2 = "1389a176eef35be7a9427cb829ca89924f9e763e"
BASELINE = Path(__file__).with_name("ribbon_wave3_wave2_fingerprints.json")
CHROME = {"qat", "backstage", "page", "contextGroup", "commands"}
FILE_ROOT = f"{BAR}/CATEGORY_MAIN[1]"
QAT_ROOT = f"{BAR}/QAT_ELEMENTS[1]"
TABS_ROOT = f"{BAR}/CONTEXTS[1]"
MAIN_BUTTON = f"{BAR}/BUTTON_MAIN[1]"
BITMAP_LOCATION = ("source","mfc_id_name","mfc_id_value")
CANONICAL_PINS = {
    "bim": ("mfc_aux_f1","mfc_aux_f2"),
    "fbx": ("mfc_aux_f1","mfc_aux_f2","mfc_aux_f3","mfc_aux_f5_e2"),
    "gadgets": ("mfc_aux_f1","mfc_aux_f2","mfc_aux_f3","mfc_aux_f4","mfc_aux_f5_e3","mfc_aux_f5_e4"),
    "tulip": ("mfc_aux_f1_action","mfc_c1_p2_e1","mfc_c1_p2_e2","mfc_aux_f2","mfc_aux_f3","mfc_aux_f5_e2"),
}
COLLECTION_SCALARS = ("ELEMENT_NAME","DEFAULT_COMMAND","BUTTON_MODE","MENU_RESIZE",
                      "MENU_RESIZE_VERTICAL","ICONS_IN_ROW","SIZE_ICON","COLOR","SIMPLE_LOOK",
                      "PALETTE_TOP","ALWAYS_LARGE","INDEX_SMALL","INDEX_LARGE")


def kind(n):
    return n.tag.removeprefix(NS)


def fingerprint(value):
    canonical = json.dumps(value,ensure_ascii=True,sort_keys=True,separators=(",",":")).encode("ascii")
    return hashlib.sha256(canonical).hexdigest()


def document(xml, report):
    root = ET.fromstring(xml)
    DOM = [n for n in root.iter() if n.get("id") is not None]
    ids = {n.get("id"): n for n in DOM}
    objects = {row["id"]: row for row in report["nodes"]}
    require(len(DOM)==len(ids)==len(objects) and list(ids)==list(objects),
            "report and RibbonX disagree on actual occurrence IDs or document order")
    require(dict(Counter(kind(n) for n in DOM))==report["counts"],
            "report counts differ from the actual typed controls")
    parents = {child:parent for parent in root.iter() for child in parent}
    return root, ids, objects, parents


def source_lens(data):
    src=dict(iter_paths(ET.fromstring(data)))
    compound_paths={p for p,n in src.items() if n.tag=="ELEMENT" and scalar(n,"ELEMENT_NAME") in SOURCE_COMPOUNDS}
    # These are the only parents that may become nonempty solely because
    # formerly unmapped controls gained actual shapes. Other panel grouping,
    # including the one with three preserved gallery child commands, is stable.
    newly_populated_panels={
        p for p,n in src.items() if n.tag=="PANEL"
        and (elements:=list(n.iter("ELEMENT")))
        and all(scalar(e,"ELEMENT_NAME") in SOURCE_COMPOUNDS for e in elements)
    }
    context_headers={p for p,n in src.items() if n.tag=="CONTEXT" or
                     (n.tag=="CATEGORY" and p.startswith(TABS_ROOT))}
    return src,compound_paths,newly_populated_panels,context_headers


def projection(data, xml, report, *, compare_earlier_projection=False):
    """Fingerprint exactly the above-contract unaffected XML/report streams.

    Keep stable XML parent IDs and row order separately for ordinary and relocated
    File commands. Permit no ordinary controls to be skipped just because they
    are visually grouped underneath a new surface.
    """
    _, ids, rows, parents=document(xml,report)
    src,compound,empty_panels,context_headers=source_lens(data)
    lens={"normal":[],"file_commands":[],"tab_row":[],"warnings":[],"headers":{}}
    older_sources=set(original_occurrences(data)) | set(source_editors(data)) if compare_earlier_projection else set()
    older_ids={i for i,v in rows.items() if v["source"] in older_sources}
    older_items_prefix=tuple(p+"/ITEMS[" for p in older_sources)
    def older(p):
        return p in older_sources or p.startswith(older_items_prefix)
    def qat_ancestor(n):
        while n is not None:
            if n.get("id")=="mfc_aux_qat" or kind(n)=="qat":
                return True
            n=parents.get(n)
        return False

    for ident,row in rows.items():
        n=ids[ident]
        p=row["source"]
        k=kind(n)
        require(p in src, f"{ident}: fabricated source occurrence {p}")
        if (qat_ancestor(n) or k in CHROME or ident=="mfc_aux_file"
            or ident=="mfc_aux" and not any(p.startswith(f"{BAR}/TAB_ELEMENTS") for p in src)):
            continue  # These structures have their own positive contract below.
        if older(p) or p in compound or p in empty_panels or (k in ("item","itemGroup") and parents.get(n) is not None
                                                 and rows.get(parents[n].get("id"),{}).get("source") in compound):
            continue  # A typed counterpart replaces exactly the audited native compound.
        attrs=dict(n.attrib)
        parent=parents.get(n)
        pid=parent.get("id") if parent is not None else None
        section="normal"
        if p.startswith(FILE_ROOT+"/"):
            section="file_commands"
            if pid in ("mfc_aux_file","mfc_aux_file_page"):
                pid="@file"
        elif f"{BAR}/TAB_ELEMENTS" in p:
            section="tab_row"  # not a new QAT, nor a request to discard these old support commands
        if p in context_headers and k=="tab":
            pid="@context"
            attrs.pop("visible",None)  # moved onto real group: independently checked
            attrs.pop("label",None)    # legacy projected context prefix is removed
        if pid is None and parent is not None:
            pid="@"+kind(parent)
        lens[section].append([k,pid,attrs,(n.text or "").strip(),row])
    for warning in report["warnings"]:
        p=warning["at"]
        require(p in src, f"mapping warning without actual MFC source: {p}")
        if (older(p) or p in compound or p in context_headers or p in (FILE_ROOT,MAIN_BUTTON)
            or p.startswith(QAT_ROOT) or p==TABS_ROOT
            or p.startswith(FILE_ROOT+"/RECENT_FILE_LIST")
            or p in empty_panels and warning["code"]=="empty-panel"
            or any(p.startswith(c+"/IMAGE") or p.startswith(c+"/AUTOMATIC_BTN") or
                   p.startswith(c+"/OTHER_BTN") for c in compound)):
            continue
        lens["warnings"].append({k:v for k,v in warning.items() if k!="detail"})
    # These root metadata values should not drift when the same source is
    # converted with a different set of presentation controls.
    for field in ("schema","source_format","source_version","source_categories","source_panels",
                  "source_sha256","target_namespace","on_action","bitmap_resources","initial_patch"):
        lens["headers"][field]=report[field]
    lens["headers"]["bitmap_resources"]=[{k:r[k] for k in BITMAP_LOCATION}
                                           for r in report["bitmap_resources"]]
    if compare_earlier_projection:
        # The synthetic fixture independently asserts its specific prior-wave
        # editor/selection below the new native shell. Only its known moved
        # combo-ID patch is removed when comparing to the frozen Python path.
        old_patch=report["initial_patch"]
        lens["headers"]["initial_patch"]={**old_patch,
            "controls":[v for v in old_patch["controls"] if v["id"] not in older_ids]}
    return {section: fingerprint(content) for section,content in lens.items()}


def rgb(xs):
    return "#"+"".join(f"{n:02X}" for n in xs)


def mnemonic(text):
    return text.replace("&&","\0").replace("&","").replace("\0","&")


def true_attr(n, key, fallback=False):
    return n.get(key,str(fallback).lower()) in ("true", "1")


def check_compounds(data, inventory, ids, rows):
    raw_nodes=dict(iter_paths(ET.fromstring(data)))
    counts=Counter()
    for no,want in inventory["compounds"].items():
        ident=want["id"]
        n=ids.get(ident)
        require(n is not None and kind(n)==want["kind"],
                f"{ident}/{no}: missing real {want['kind']}, or fell back to label/button/menu")
        row=rows[ident]
        require(row["source"]==want["source"] and row["mfc_id_value"]==no
                and row["mfc_id_name"]==want["command_name"]
                and n.get("tag")== (want["command_name"] or no) and n.get("onAction")=="MfcCommand",
                f"{ident}: original source and owner command not retained")
        origin=raw_nodes[want["source"]]
        described={k:scalar(origin,k) for k in COLLECTION_SCALARS if origin.find(k) is not None}
        for target,path in (("AUTOMATIC_BTN","AUTOMATIC_BTN"),("OTHER_BTN","OTHER_BTN"),("IMAGE_ID","IMAGE/ID")):
            n0=origin.find(path)
            if n0 is not None:
                described[target]={c.tag:(c.text or "").strip() for c in n0}
        require(row.get("mfc_collection")==described,
                f"{ident}: original compound hints/unsupported MFC metadata lost")
        require(n.get("label")==mnemonic(want["caption"]) and n.get("onChange") is None
                and true_attr(n,"inline")==want["inline"]
                and int(n.get("columns","0"))==max(0,want["columns"])
                and n.get("menuResize","none")==want["menu_resize"]
                and true_attr(n,"defaultCommand")==want["default_command"]
                and (n.get("size")=="large")==want["large"]
                and n.get("onPreview")=="MfcPreview",
                f"{ident}: original routing, layout, previews or split primary attributes changed")
        iw,ih=want["item_size"]
        require((int(n.get("itemWidth",0)),int(n.get("itemHeight",0)))==(iw,ih),
                f"{ident}: tile size changed or blank source size was fabricated")
        if want["kind"]=="colorPalette":
            require(n.get("color")==rgb(want["rgb"]) and true_attr(n,"simpleLook")==want["simple_look"],
                    f"{ident}: authored RGB/simple-look metadata changed")
            for key,raw in (("automaticLabel","automatic_label"),("otherLabel","other_label"),
                            ("automaticTooltip","automatic_tooltip"),("otherTooltip","other_tooltip")):
                v=want[raw]
                expected=(mnemonic(v) if "Label" in key else v) or None
                require(n.get(key)==expected,f"{ident}: missing or invented {key}")
            if want["automatic_label"]:
                require(n.get("automaticColor")==rgb(want["automatic_ink"])
                        and true_attr(n,"automaticTop",True)==want["automatic_top"]
                        and true_attr(n,"automaticBorder")==want["automatic_border"],
                        f"{ident}: automatic/no-color visual token or placement changed")
            require(n.get("noneLabel") is None and not true_attr(n,"noColor"),
                    f"{ident}: inferred a new authored no-color semantic from a legacy automatic caption")
        else:
            require(n.get("resourceRef")==want["resource_number"] and
                    not any(kind(e) in ("item","itemGroup") for e in n),
                    f"{ident}: missing resource or fictitious image/history entries")
        children=[(rows[c.attrib["id"]]["mfc_id_value"],c.get("label")) for c in n if kind(c)=="button"]
        require(children==want["secondary"], f"{ident}: lost/reordered real secondary menu actions")
        counts[want["kind"]]+=1
    return dict(counts)


def check_chrome(data, root, ids, rows, parents, show, licensed=None):
    ribbon=root.find(NS+"ribbon")
    tabs=ribbon.find(NS+"tabs")
    raw=ET.fromstring(data).find("RIBBON_BAR")
    source_path=dict(iter_paths(ET.fromstring(data)))
    qat=raw.find("QAT_ELEMENTS")
    if qat is not None:
        q=ids.get("mfc_aux_qat")
        require(q is not None and kind(q)=="qat" and parents[q] is ribbon,
                "QAT projected as an ordinary group or absent")
        expect_pos="above" if flag(qat,"QAT_TOP",True) else "below"
        require(q.get("position","above")==expect_pos, "original QAT placement was lost")
        pins=qat.findall("ITEMS/ITEM")
        require(len(q)==len(pins),"QAT did not retain all known original refs")
        for i,(before,after) in enumerate(zip(pins,q),1):
            ident=f"mfc_aux_q{i}"
            ref=after.get("ref")
            require(kind(after)=="item" and after.get("id")==ident and ref in ids and
                    kind(ids[ref]) in ("button","toggleButton","hyperlink") and
                    true_attr(after,"pinned",True)==flag(before,"VISIBLE",True) and
                    after.get("onAction") is None,f"{ident}: fake/cloned or incorrect QAT command")
            mfc=rows[ref]
            require((not scalar(before,"ID/VALUE") or mfc["mfc_id_value"]==scalar(before,"ID/VALUE"))
                    and (not scalar(before,"ID/NAME") or mfc["mfc_id_name"]==scalar(before,"ID/NAME")),
                    f"{ident}: QAT canonical reference may be the wrong original command")
            pin_path=f"{QAT_ROOT}/ITEMS[1]/ITEM[{i}]"
            require(rows[ident]["source"]==pin_path and pin_path in source_path,
                    f"{ident}: original pin occurrence lost")
        require(len({a.get("ref") for a in q})==len(q),"multiple independent QAT entries for the same target")
        if licensed:
            require(tuple(a.get("ref") for a in q)==CANONICAL_PINS[licensed],
                    f"{licensed}: QAT routed to a different occurrence of a repeated command")
    else:
        require(not any(kind(n)=="qat" for n in ribbon),"invented a QAT without source declarations")
    file=raw.find("CATEGORY_MAIN")
    if file is not None:
        b=ids.get("mfc_aux_file")
        p=ids.get("mfc_aux_file_page")
        require(b is not None and kind(b)=="backstage" and parents[b] is ribbon
                and b.get("label")==mnemonic(scalar(file,"NAME")) and
                b.get("keytip")==scalar(raw,"BUTTON_MAIN/KEYS").upper() and not true_attr(b,"open")
                and p is not None and kind(p)=="page" and parents[p] is b,
                "File source did not become genuine closed Backstage/page")
        l=file.find("RECENT_FILE_LIST")
        if l is not None and flag(l,"ENABLE"):
            require(true_attr(p,"recent") and p.get("recentLabel")==scalar(l,"LABEL")
                    and int(p.get("recentWidth","300"))==int(scalar(l,"WIDTH","300"))
                    and not any(kind(c)=="item" for c in p),
                    "recent metadata lost or fabricated recent documents")
    else:
        require(not any(kind(n)=="backstage" for n in ribbon),"invented a File surface without source declarations")
    ctx=raw.findall("CONTEXTS/CONTEXT")
    actual=[n for n in tabs if kind(n)=="contextGroup"]
    require(len(actual)==len(ctx),"context wrappers are missing, invented, or still flat tabs")
    for i,(before,after) in enumerate(zip(ctx,actual),1):
        p=f"{TABS_ROOT}/CONTEXT[{i}]"
        ident=f"mfc_x{i}"
        require(after.get("id")==ident and rows[ident]["source"]==p and
                after.get("label")==mnemonic(scalar(before,"TEXT")) and true_attr(after,"visible")==show
                and after.get("accent") is None and rows[ident].get("mfc_context_color")==(
                    scalar(before,"COLOR") or None),  # native numeric context color is not a literal RGB
                f"{ident}: context label/visibility/identity changed or invented accent")
        authored=before.findall("CATEGORIES/CATEGORY")
        require(len(after)==len(authored),f"{ident}: context lost its actual pages")
        for j,(origin,child) in enumerate(zip(authored,after),1):
            cid=f"{ident}_c{j}"
            require(child.get("id")==cid and kind(child)=="tab" and
                    child.get("label")==mnemonic(scalar(origin,"NAME")) and true_attr(child,"visible",True)
                    and rows[cid]["source"]==f"{p}/CATEGORIES[1]/CATEGORY[{j}]" and rows[cid]["context_source"]==p,
                    f"{cid}: fake prefix, wrong source, or ancestor visibility duplicated into tab")
    return {"qat_items": len(qat.findall("ITEMS/ITEM")) if qat is not None else 0,
            "backstage": b is not None if file is not None else False, "context_groups": len(ctx)}


def verify_licensed(data, xml, report, fixture, show):
    inventory=licensed_inventory(data,fixture)
    root,ids,rows,parents=document(xml,report)
    compounds=check_compounds(data,inventory,ids,rows)
    chrome=check_chrome(data,root,ids,rows,parents,show,fixture)
    require(report["bitmap_resources"]==[
        dict(r,resolution="unresolved",supplied_uses=0) for r in inventory["bitmap_resources"]],
        f"{fixture}: original bitmap locations/IDs changed or unavailable pixels marked as present")
    warnings={x["code"] for x in report["warnings"]}
    require(not {"file-as-group","qat-as-group","context-as-tab"} & warnings,
            f"{fixture}: obsolete flattened structure was still described")
    role_codes={"gallery":"owner-gallery-items","colorPalette":"owner-color-palette","undoList":"owner-undo-history"}
    for row in inventory["compounds"].values():
        codes={w["code"] for w in report["warnings"] if w["at"]==row["source"]}
        require(role_codes[row["kind"]] in codes and "unsupported-control" not in codes,
                f"{row['id']}: restored compound not explained honestly")
    hashes=json.loads(BASELINE.read_text(encoding="utf-8"))
    require(hashes["source_commit"]==PINNED_WAVE2,"wrong prior licensed projection fingerprint")
    base=hashes["fixtures"][fixture]
    got=projection(data,xml,report)
    for k in base:
        require(got[k]==base[k],f"{fixture}/{k}: changed accepted Wave 2 projection outside the audited Wave 3 delta")
    return {"compounds": compounds, **chrome}


def verify_synthetic(data, xml, report, reference_xml, reference_report, show, context):
    """Preserve prior synthetic corpus while requiring the new QAT/context shapes."""
    root,ids,rows,parents=document(xml,report)
    check_chrome(data,root,ids,rows,parents,show)
    wanted=projection(data,reference_xml,reference_report,compare_earlier_projection=True)
    actual=projection(data,xml,report,compare_earlier_projection=True)
    for k in wanted:
        require(actual[k]==wanted[k],f"{context}/{k}: unexpected unrelated synthetic MFC delta")


def verify_typed_chrome(name, xml, model):
    root=ET.fromstring(xml)
    wire=root.find(NS+"ribbon")
    verified={}
    q=wire.find(NS+"qat")
    if q is not None:
        a=model["qat"]
        require(a is not None and a["id"]==q.get("id") and a["position"]==q.get("position","above")
                and [(r["id"],r["command_id"],r["pinned"]) for r in a["items"]]==
                [(n.get("id"),n.get("ref"),true_attr(n,"pinned",True)) for n in q],
                f"{name}: imported QAT references/order did not survive live ABI")
        verified["qat_items"]=len(q)
    b=wire.find(NS+"backstage")
    if b is not None:
        a=model["backstage"]
        require(a is not None and a["id"]==b.get("id") and a["open"]==true_attr(b,"open")
                and a["pages"]==[n.get("id") for n in b],f"{name}: imported Backstage pages lost")
        for n in b:
            c=model["controls"][n.get("id")]
            require(c["kind"]=="page" and c["parent"]==b.get("id")
                    and c["recent"]==true_attr(n,"recent") and c["recent_label"]==n.get("recentLabel")
                    and c["recent_width"]==int(n.get("recentWidth","300" if c["recent"] else "0")),
                    f"{name}: imported native page ownership/recent metadata lost")
        verified["backstage_pages"]=len(b)
    contexts=wire.find(NS+"tabs").findall(NS+"contextGroup")
    if contexts:
        require(model["context_groups"]==[n.get("id") for n in contexts],
                f"{name}: imported context group detached from tab order")
        for c in contexts:
            s=model["controls"][c.get("id")]
            require(s["kind"]=="contextGroup" and s["visible"]==true_attr(c,"visible",True)
                    and s["children"]==[n.get("id") for n in c],f"{name}: context wrapper lost live visibility/children")
        verified["context_groups"]=len(contexts)
    views=Counter()
    for n in wire.iter():
        k=kind(n)
        if k not in SOURCE_COMPOUNDS.values():
            continue
        row=model["controls"][n.get("id")]
        v=row["collection"]
        require(row["kind"]==k and v["inline"]==true_attr(n,"inline")
                and v["item_width"]==int(n.get("itemWidth","32")) and v["columns"]==int(n.get("columns","0"))
                and v["item_height"]==int(n.get("itemHeight","32")) and v["resource_ref"]==n.get("resourceRef")
                and v["menu_resize"]==n.get("menuResize","none")
                and v["default_command"]==true_attr(n,"defaultCommand")
                and row["on_preview"]==n.get("onPreview"),
                f"{name}: imported {k} metadata, primary or preview callback lost")
        if k=="colorPalette":
            require(v["color"]==n.get("color") and v["automatic_label"]==n.get("automaticLabel")
                    and v["automatic_color"]==n.get("automaticColor") and v["other_label"]==n.get("otherLabel")
                    and v["no_color"]==true_attr(n,"noColor") and v["none_label"]==n.get("noneLabel"),
                    f"{name}: imported RGB or automatic/Other special surface lost")
        else:
            require(len(v["entries"])==len(n.findall(".//"+NS+"item")),
                    f"{name}: imported authored gallery/history entries were fabricated or dropped")
        views[k]+=1
    verified.update(views)
    return verified
