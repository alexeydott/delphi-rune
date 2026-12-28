"""Audit local RAD XML against its actual declared English API, not a list of method names.

RAD omits devnotes on array/pointer aliases. Audit those against the declaration
in Pascal, and check the Linux-only FPC declarations at source (not as Win64 XML).
"""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

FPC_ONLY = ("TRuneFpcFloatEnvironment", "ERuneFloatEnvironmentError",
            "EnterRuneFpcFloatEnvironment", "LeaveRuneFpcFloatEnvironment")
LCL_ONLY = ("TRuneLclSurfaceError", "TRuneEmbeddedLclControl", "Create", "Destroy",
            "AttachHost", "DetachHost", "RefreshRune", "RequestFrame", "DrawnFrames", "SurfaceBound", "SessionId",
            "Generation", "LastError", "OnFrame", "OnSurfaceError", "OnCloseRequested",
            "CreateWnd", "DestroyWnd", "Resize", "DoEnter", "DoExit", "KeyDown", "KeyUp", "UTF8KeyPress",
            "HostAttached", "AttachmentSerial", "BeforeDestruction", "VisibleChanged", "CMShowingChanged",
            "EnabledChanged", "OnEnter", "OnExit")
FPC_SOURCE_ONLY = {
    "RuneFpcFloatEnv": FPC_ONLY,
    "RuneEmbeddedLcl": LCL_ONLY,
    "LclToRuneJson": ("TLclRuneProjection", "CreateProjection", "Destroy", "Notification", "ToJson", "DispatchRuneEvent",
                     "DispatchHostEvent", "FindWireId", "SourceInfo", "DiagnosticCount", "Diagnostics", "SerializeLclFormToRuneJson", "LoadLclForm"),
    "RuneControllerLcl": ("TRuneLclControllerError", "TRuneLclBinding", "Create", "BeforeDestruction",
                          "Destroy", "Close", "WatchErrors", "Active", "Notification", "BindRuneLcl"),
    "RuneLclDispatchQueue": ("IRuneLclQueuedDelivery", "SignalHandler", "Cancel", "CreateRuneLclQueuedDelivery"),
    "RuneProjectionStandardLcl": ("TRuneLclProgressBarAdapter", "CaptureFamily", "RegisterRuneLclStandardScalarAdapters"),
}
# These units are also compiled and audited by RAD. Only these individual
# interface declarations are conditional on FPC and absent from the Win64 XML.
FPC_MEMBERS_IN_SHARED_UNITS = {
    "RuneWireUtf8": ("TryRuneUtf8Path", "WireJsonUtf8", "WireJsonString"),
}
# RAD 23 emits no namespace node at all for these straightforward Pascal type synonyms.
# Require their exact public targets and their own summaries directly beside the declarations.
SOURCE_SYNONYMS = {
    "RuneControllerFmx": (("TRuneFmxControllerError", "TRuneBindingError"),),
    "RuneControllerVcl": (("TRuneVclControllerError", "TRuneBindingError"),),
    "RuneManagedMenus": (("TRuneManagedMenuDeclarations", "array of TRuneManagedMenuDeclaration"),
                         ("TRuneManagedCheckedRows", "array of TRuneManagedCheckedRow")),
    "RuneTreeModel": (("TRuneTreeVersion", "TRuneTableVersion"),
                      ("TRuneTreeKey", "TRuneTableKey"),
                      ("TRuneTreeSelection", "TRuneTableSelection")),
}
INTERNAL_MFC = {"RuneMfcDigest", "RuneMfcRibbonOutput", "RuneMfcXml"}
INTERNAL_NATIVE_INPUT = {"RuneNativeImeFence"}
INTERNAL = INTERNAL_MFC | INTERNAL_NATIVE_INPUT
LANG = re.compile(f"[{chr(0x400)}-{chr(0x52F)}]")
TOP = {"array", "pointer", "type", "enum", "set", "struct", "class", "anonMethod",
       "procedure", "function", "interface", "const"}
ROUTINE = {"procedure","function","constructor","destructor","property","operator","event"}


def need(test, message):
    if not test:
        raise ValueError(message)


def source_note(src, name):
    # Only the immediately preceding XMLDoc belongs to this declaration. Never
    # borrow an annotation from a same-named member or an implementation body.
    syntax = src.split("\nimplementation", 1)[0]
    m = re.search(r"(?im)^((?:[ \t]*///[^\n]*\n)+)[ \t]*(?:(?:function|procedure|constructor|destructor|property)\s+)?"
                  + re.escape(name) + r"\b", syntax)
    need(m is not None, "missing source XMLDoc: " + name)
    lines = "\n".join(re.sub(r"^[ \t]*/// ?", "", line) for line in m[1].splitlines())
    xml = ET.fromstring("<devnotes>" + lines + "</devnotes>")
    return xml


def check_note(notes, label):
    need(notes is not None, "missing XMLDoc for " + label)
    summary = notes.find("summary")
    need(summary is not None and "".join(summary.itertext()).strip(), "empty summary for " + label)
    need(not LANG.search("".join(notes.itertext())), "non-English XMLDoc for " + label)


def audit_file(path, source):
    data = path.read_bytes()
    need(b"<!DOCTYPE" not in data.upper(), "unexpected DTD in " + str(path))
    root = ET.fromstring(data)
    need(root.tag == "namespace" and root.get("name") == path.stem and root.get("platform") == "Win64",
         "invalid RAD namespace: " + path.name)
    known = set()
    for p in source.iterdir():
        if p.suffix.lower() in {".inc", ".pas"} and p.name.casefold() != "user_defines.inc": known.add(p.name)
    compiled = aliases = 0

    if path.stem == 'RuneBridge':
        # Bind the new raw receipt coverage to the exact actual DCC layout,
        # not to similarly named fields on a different native record.
        claim = root.find("struct[@name='TRuneRibbonSourceClaimV1']")
        need(claim is not None and claim.get('size') == '96' and claim.get('file') == 'RuneBridge.pas',
             'missing or changed TRuneRibbonSourceClaimV1 layout')
        expected = [('StructSize', 0, 4), ('Operation', 4, 4), ('Kind', 8, 4), ('Permission', 12, 4),
                    ('Receiver', 16, 8), ('Serial', 24, 8), ('Reserved', 32, 8), ('NativeSession', 40, 8),
                    ('NativeBinding', 48, 8), ('NativeViewport', 56, 8), ('NativeFrame', 64, 8), ('NativePopup', 72, 8),
                    ('StripLeft', 80, 4), ('StripTop', 84, 4), ('StripRight', 88, 4), ('StripBottom', 92, 4)]
        actual = [(f.get('name'), int(f.get('offset', '-1')), int(f.get('size', '-1')))
                  for f in claim.findall('field')]
        need(actual == expected and all(f.get('visibility') == 'public' and f.get('file') == 'RuneBridge.pas'
                                        for f in claim.findall('field')),
             'missing or changed TRuneRibbonSourceClaimV1 documented fields')

        # Paired printable metadata deliberately reuses the actual V2 prefix.
        # Verify both old and new records, not loosely same-named fields.
        embedded = {
            'TRuneEmbedInputV1': (48, [
                ('Size', 0, 4), ('Kind', 4, 4), ('Modifiers', 8, 4), ('Code', 12, 4),
                ('X', 16, 4), ('Y', 20, 4), ('DX', 24, 4), ('DY', 28, 4),
                ('Text', 32, 8), ('TextLen', 40, 4), ('Reserved', 44, 4)]),
            'TRuneEmbedInputV2': (88, [
                ('Input', 0, 48), ('AttachmentGeneration', 48, 4), ('Origin', 52, 4),
                ('NativeSequence', 56, 8), ('NativeTimeMs', 64, 8), ('PointerId', 72, 8),
                ('Button', 80, 4), ('Flags', 84, 4)]),
        }
        for name, (size, expected_fields) in embedded.items():
            record = root.find(f"struct[@name='{name}']")
            need(record is not None and record.get('size') == str(size) and record.get('file') == 'RuneBridge.pas',
                 'missing or changed embedded input layout: ' + name)
            fields = record.findall('field')
            actual_fields = [(f.get('name'), int(f.get('offset', '-1')), int(f.get('size', '-1'))) for f in fields]
            need(actual_fields == expected_fields and all(f.get('visibility') == 'public' and
                 f.get('file') == 'RuneBridge.pas' for f in fields),
                 'missing or changed embedded input documented fields: ' + name)
        v1_code = root.find("struct[@name='TRuneEmbedInputV1']/field[@name='Code']/devnotes")
        v2_input = root.find("struct[@name='TRuneEmbedInputV2']/field[@name='Input']/devnotes")
        v2_entry = root.find("function[@name='rune_bridge_embed_input_v2']/devnotes")
        for notes, required_text, label in [
            (v1_code, ('paired v2', 'bit 31', 'bits 0..7', 'bits 8..16', 'bits 17..18', 'bits 19..30', 'nological'), 'V1.Code'),
            (v2_input, ('paired printable', 'packed input.code'), 'V2.Input'),
            (v2_entry, ('actual native cancellation', 'space', 'not strict owner-cell'), 'native V2 entry'),
        ]:
            need(notes is not None and all(term in ' '.join(notes.itertext()).lower() for term in required_text),
                 'missing paired native input contract XMLDoc: ' + label)

    def visit(n, owner):
        nonlocal compiled, aliases
        name = n.attrib["name"]; label = f"{owner}.{name}"
        notes = n.find("devnotes")
        if n.tag in {"array","pointer"} and notes is None:
            file = "RuneBridge.pas" if n.tag == "pointer" and name == "PRuneHost" else n.get("file")
            need(file in known, "unknown source for " + label)
            notes = source_note((source/file).read_text(encoding="utf-8-sig"), name)
            aliases += 1
        else:
            compiled += 1
        check_note(notes, label)
        if n.tag in ROUTINE | {"type","anonMethod"}:
            actual = {p.get("name","").lower() for p in n.findall("parameters/parameter")}
            docs = [p.get("name","").lower() for p in notes.findall("param")]
            need(len(docs) == len(set(docs)) and set(docs) <= actual, "unknown or duplicate <param> in " + label)
            if n.tag in {"procedure","destructor","constructor"}:
                need(notes.find("returns") is None, "<returns> on " + label)

    for n in root:
        name=n.get("name")
        if not name: continue
        opaque = path.stem == "RuneBridge" and n.tag == "pointer" and name == "PRuneHost"
        if not opaque and n.get("file") not in known: continue
        if n.tag not in TOP: continue
        # Enumerators are additionally emitted at the namespace root without
        # declared visibility. Their declaring enumeration carries the summary.
        if n.tag == "const" and n.get("visibility") not in {"public","published"}: continue
        visit(n,path.stem)
        if n.tag not in {"class", "struct", "interface"}: continue  # ignore compiler-synthesized anonMethod.Invoke
        # RAD emits class members in a <members> wrapper, while some
        # structs use direct children. Exclude inherited RTL/FMX methodrefs.
        for m in list(n) + n.findall("members/*"):
            documented_struct_field = name in {"TRuneEmbedSurfaceV1", "TRuneEmbedInputV1", "TRuneEmbedInputV2", "TRuneEmbedPopupRectV1", "TRuneEmbedPopupSnapshotV1", "TRuneRibbonSourceClaimV1", "TRuneTableCellClaimV1", "TRuneTableCellReplyV1", "TRuneManagedCheckedRow", "TRuneManagedMenuDeclaration", "TRuneManagedMenuOffer", "TRuneManagedMenuReply", "TRuneChoiceItem", "TRuneRouteKey"} and m.tag == "field"
            if (m.tag in ROUTINE or documented_struct_field) and m.get("file") in known and m.get("visibility") in {"public","published"}:
                visit(m, path.stem+"."+name)
    need(compiled>0, "no public summaries in " + path.name)
    return compiled,aliases


def check_coverage(xml_dir, source, units):
    present = {p.stem for p in source.glob("*.pas")}
    need(set(FPC_SOURCE_ONLY) <= present, "missing Linux-only SDK units: "+", ".join(sorted(set(FPC_SOURCE_ONLY)-present)))
    expected = present - INTERNAL - set(FPC_SOURCE_ONLY)
    need(len(units)==len(set(units)) and set(units)==expected,
         "unclassified or missing public units: " + ", ".join(sorted(expected ^ set(units))))
    checked = [audit_file(xml_dir/(u+".xml"), source) for u in units]
    for unit, synonyms in SOURCE_SYNONYMS.items():
        src = (source/(unit+".pas")).read_text(encoding="utf-8-sig").split("\nimplementation",1)[0]
        for alias, target in synonyms:
            matches = re.findall(r"(?im)^\s*"+re.escape(alias)+r"\s*=\s*"+re.escape(target)+r"\s*;",src)
            need(len(matches)==1, "missing or changed public alias: "+unit+"."+alias)
            check_note(source_note(src,alias),unit+"."+alias)
    need(set(FPC_MEMBERS_IN_SHARED_UNITS) <= set(units), "FPC members of a shared unit cannot replace its Win64 XML")
    fpc_notes = 0
    for unit, names in (*FPC_SOURCE_ONLY.items(), *FPC_MEMBERS_IN_SHARED_UNITS.items()):
        src = (source/(unit+".pas")).read_text(encoding="utf-8-sig")
        for name in names:
            check_note(source_note(src,name),unit+"."+name)
            fpc_notes += 1
    return {"win64_units":len(units), "compiled_declaration_summaries":sum(c for c,_ in checked),
            "source_checked_aliases":sum(a for _,a in checked), "source_checked_type_synonyms":sum(map(len, SOURCE_SYNONYMS.values())), "fpc_only_source_summaries":fpc_notes,
            "internal_mfc_implementation_units":sorted(INTERNAL_MFC),
            "internal_native_input_implementation_units":sorted(INTERNAL_NATIVE_INPUT)}


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--xml-dir",type=Path,required=True)
    p.add_argument("--source",type=Path,required=True)
    p.add_argument("--units",nargs="+",required=True)
    a=p.parse_args()
    try: print(json.dumps(check_coverage(a.xml_dir,a.source,a.units),sort_keys=True))
    except (ValueError,OSError,ET.ParseError) as exc: p.exit(1, f"XMLDoc check failed: {exc}\n")
