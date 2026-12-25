"""Check actual Pascal static imports, dynamic function-table casts and public raw declarations."""
from __future__ import annotations

import re

FLAGS = re.I | re.S | re.M
DECL = (r"^\s*(function|procedure)\s+(\w+)\s*\(([^()]*)\)\s*"
        r"(?::\s*(\w+))?\s*;\s*cdecl\s*;")
ALIAS = (r"^\s*(?:type\s+)?(\w+)\s*=\s*(function|procedure)\s*\(([^()]*)\)\s*"
         r"(?::\s*(\w+))?\s*;\s*cdecl\s*;")
NATIVE = {
    "code": "integer", "void": "void", "host": "prunehost", "utf8": "pansichar",
    "utf8_out": "pansichar", "bytes": "pbyte", "bytes_out": "pbyte",
    "u32": "cardinal", "u32_out": "pcardinal", "f32": "single", "context": "pointer",
    "event_callback": "truneeventcallback", "close_query": "truneclosequery",
    "size": "nativeuint", "animation_info": "pointer",
    "u64": "uint64", "u64_out": "pruneembedsessionid", "uintptr": "nativeuint",
    "embed_surface": "pruneembedsurfacev1", "embed_input": "pruneembedinputv1", "embed_wake": "truneembedwakev1",
    "embed_input_v2": "pruneembedinputv2", "embed_input_v1_value": "truneembedinputv1",
    "embed_popup_snapshot": "pruneembedpopupsnapshotv1", "popup_rects33": "array[0..32] of truneembedpopuprectv1",
    "table_cell_claim": "prunetablecellclaimv1", "table_cell_reply": "prunetablecellreplyv1",
    "ribbon_source_claim": "pruneribbonsourceclaimv1",
    "bytes256": "array[0..255] of byte",
}
STATUS = {"OK":"OK", "NO_CALLBACK":"NO_CALLBACK", "STALE":"STALE", "BAD_ARGUMENT":"BAD_ARGUMENT",
          "BAD_UTF8":"BAD_UTF8", "INVALID_SCHEMA":"BAD_DATA", "IO_ERROR":"IO_ERROR",
          "UNKNOWN_CONTROL":"BAD_TARGET", "OUT_OF_RANGE":"BAD_RANGE", "HOST_ERROR":"RUNTIME_ERROR",
          "BUFFER_SHORT":"BUFFER_TOO_SMALL", "BUSY":"BUSY", "WRONG_THREAD":"WRONG_THREAD", "UNSUPPORTED":"UNSUPPORTED"}


def clean(src):
    # Directive branches are inspected together; both must expose the same ABI.
    return re.sub(r"(?m)//[^\n]*|\{[^}]*\}|\(\*[\s\S]*?\*\)", "", src)


def params(text):
    result = []
    for group in text.split(";"):
        if not group.strip():
            continue
        names, typ = group.split(":", 1)
        if not re.fullmatch(r"\s*\w+\s*(?:,\s*\w+\s*)*", names) or not re.fullmatch(r"\s*\w+\s*", typ):
            raise ValueError(f"unrecognized Pascal parameter group: {group}")
        result += [typ.strip().lower()] * len(names.split(","))
    return result


def declare(return_type, func_type, arguments):
    return ((return_type or "void").lower(), *params(arguments)) if func_type.lower() == "function" else (
        "void", *params(arguments))


def same(name, actual, sig):
    expected = (NATIVE[sig["result"]], *(NATIVE[t] for _,t in sig["args"]))
    # The existing private-font entry accepts raw bytes as an explicitly
    # sized Pointer rather than PByte. No numerical or universal pointer
    # conversions are accepted for any other parameter.
    if name == "rune_bridge_register_font_v1" and actual[1:2] == ("pointer",):
        actual = (actual[0], "pbyte", *actual[2:])
    if actual != expected:
        raise ValueError(f"Pascal ABI mismatch in {name}: {actual} != {expected}")


def exact_keys(label, rows, expected):
    if set(rows) != set(expected):
        raise ValueError(f"{label} symbol set differs: {sorted(set(rows)^set(expected))}")


def check(src, manifest):
    expected = {e["name"]: e for e in manifest["exports"] if e["group"] == "app"}
    unit = clean(src["RuneBridge.pas"])
    imports = clean(src["RuneBridge.Imports.inc"])
    all_code = "\n".join((unit, imports, clean(src["RuneBridge.Forwards.inc"]), clean(src["RuneBridge.Contract.inc"])))
    direct = {}
    raw = {}
    intf = re.split(r"^\s*implementation\b", unit, maxsplit=1, flags=re.I|re.M)[0]
    for kind,name,args,ret in re.findall(DECL, intf, FLAGS):
        if name.startswith("rune_"):
            raw[name] = declare(ret, kind, args)
    # Animation deliberately publishes the typed TRuneAnimation wrapper instead
    # of exposing its mutable info Pointer as a second public raw API.
    exact_keys("public Pascal raw API", raw, set(expected)-{"rune_bridge_animation_v1"})
    for name,sig in raw.items():
        same(name, sig, expected[name])
    for kind,local,args,ret,native in re.findall(DECL+r"\s*external\s+RUNE_BRIDGE_DLL(?:\s+name\s+'(\w+)')?\s*;", all_code, FLAGS):
        name = native or local
        if name in direct:
            raise ValueError("duplicate static import "+name)
        direct[name] = declare(ret, kind, args)
    exact_keys("static Pascal imports", direct, expected)
    for name,sig in direct.items():
        same(name, sig, expected[name])

    procedures = {name.lower(): declare(ret, kind, args)
                  for name,kind,args,ret in re.findall(ALIAS, all_code, FLAGS)}
    enum = re.search(r"TBridgeSymbol\s*=\s*\(([^)]+)\)", imports, FLAGS)
    table = re.search(r"BridgeExport\s*:\s*array\s*\[\s*TBridgeSymbol\s*\]\s+of\s+PAnsiChar\s*=\s*\(([^)]+)\)", imports, FLAGS)
    if not enum or not table:
        raise ValueError("missing Pascal import table")
    symbols = [s.strip().lower() for s in enum[1].split(",")]
    actual_names = re.findall(r"'(\w+)'", table[1])
    if len(set(symbols)) != len(symbols) or len(actual_names) != len(symbols) or len(set(actual_names)) != len(actual_names):
        raise ValueError("invalid Pascal import table cardinality")
    slots = dict(zip(symbols,actual_names))
    exact_keys("dynamic Pascal imports", actual_names, expected)
    casts = re.findall(r"\b(\w+)\s*\(\s*RequireBridgeProc\s*\(\s*(rb\w+)\s*\)\s*\)", all_code, FLAGS)
    cast_slots = set()
    for alias,slot in casts:
        name = slots[slot.lower()]
        if alias.lower() not in procedures:
            raise ValueError(f"{name} has no cdecl Pascal type {alias}")
        same(name, procedures[alias.lower()], expected[name])
        cast_slots.add(slot.lower())
    exact_keys("typed dynamic Pascal calls", cast_slots, slots)
    for name in ("RuneEventCallback","RuneCloseQuery","RuneEmbedWakeV1"):
        same(name, procedures["t"+name.lower()], manifest["callbacks"][name])
    if not re.search(r"\bPRuneHost\s*=\s*Pointer\s*;",unit,FLAGS):
        raise ValueError("PRuneHost is not an opaque pointer")
    for native, pascal in (("RuneAnimationInfo", "TNativeAnimationInfo"),
                           ("RuneEmbedSurfaceV1", "TRuneEmbedSurfaceV1"),
                           ("RuneEmbedInputV1", "TRuneEmbedInputV1"),
                           ("RuneEmbedInputV2", "TRuneEmbedInputV2"),
                           ("RuneEmbedPopupRectV1", "TRuneEmbedPopupRectV1"),
                           ("RuneEmbedPopupSnapshotV1", "TRuneEmbedPopupSnapshotV1"),
                           ("RuneTableCellClaimV1", "TRuneTableCellClaimV1"),
                           ("RuneTableCellReplyV1", "TRuneTableCellReplyV1"),
                           ("RuneRibbonSourceClaimV1", "TRuneRibbonSourceClaimV1")):
        info = re.search(pascal+r"\s*=\s*record\b(.*?)\bend\s*;", unit, FLAGS)
        if not info:
            raise ValueError("missing Pascal native layout: "+pascal)
        layout = []
        for line in info[1].strip().rstrip(";").split(";"):
            names,typ = line.split(":")
            layout.extend((name.strip().lower().replace("_",""),typ.strip().lower()) for name in names.split(","))
        fields = manifest["structs"][native]["fields"]
        if layout != [(name.replace("_",""),NATIVE[typ]) for name,typ,_ in fields]:
            raise ValueError("Pascal native layout differs: "+pascal)
    if not re.search(r"\bPRuneEmbedSessionId\s*=\s*\^UInt64\s*;",unit,FLAGS):
        raise ValueError("Pascal session output does not point at UInt64")
    for key,value in manifest["status"].items():
        if not re.search(r"\bRUNE_"+STATUS[key]+r"\s*=\s*"+str(value)+r"\s*;", intf, FLAGS):
            raise ValueError("Pascal status differs: "+key)


def sources(root):
    return {f:(root / "delphi" / f).read_text(encoding="utf-8-sig")
            for f in ("RuneBridge.pas","RuneBridge.Forwards.inc","RuneBridge.Contract.inc","RuneBridge.Imports.inc")}
