"""Independent acceptance of two same-input private SDK ZIP builds.

This uses only shipped bytes. It neither builds the SDK nor treats an archived
file name, DLL product version, chart preview, or provided manifest as proof of
an ABI. After verification it extracts one fresh consumer tree. Real compiler
and loader fixtures run separately from that tree.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import struct
import sys
import unicodedata
import zipfile


WIN = "bin/win64/rune_bridge.dll"
ELF = "bin/linux-x64/librune_bridge.so"
MARKER = "rune_bridge_sdk_contract_v1"
HEADERS = (
    "include/rune_bridge.h",
    "include/rune_bridge_contract.h",
    "include/rune_bridge_exports.inc",
)
PROJECT_FILES={"LICENSE","NOTICE","COMMERCIAL-LICENSE.md","THIRD_PARTY_NOTICES.md"}
PROJECT_LICENSE_SHA="c0ea4a896d2c8c394b29f9427589996db826cd501c512279ff0ed3ef48fabbe5"
REQUIRED = {
    "examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr",
    "examples/pascal/RuneMvvmExample/RuneMvvmExample.dproj",
    "examples/pascal/RuneMvvmExample/README.md",
    "delphi/RuneViewModel.pas", "delphi/RuneBindings.pas", "delphi/RuneBindingJson.pas",
    "delphi/RuneRibbonCommandBindings.pas",
    "delphi/RuneProjectionSync.pas", "delphi/RuneProjectionAdapters.pas", "delphi/RuneProjectionFamilies.pas", "delphi/RuneProjectionStandard.pas",
    "delphi/RuneProjectionStandardVcl.pas", "delphi/RuneProjectionStandardLcl.pas", "docs/MVVM.md",
    *PROJECT_FILES, "notices/PASCAL-DATA.json","notices/Unicode-15-SpecialCasing.txt",
    WIN, ELF, *HEADERS, "PROVENANCE.json", "SHA256SUMS.txt",
    "delphi/RuneBridge.pas", "delphi/RuneEmbedded.pas", "delphi/RuneEmbeddedWin.pas",
    "delphi/RuneEmbeddedFmx.pas", "delphi/RuneEmbeddedVcl.pas", "delphi/RuneEmbeddedLcl.pas",
    "delphi/RuneEmbeddedLcl.Gtk2.inc", "delphi/RuneProjection.pas", "delphi/VclToRuneJson.pas",
    "delphi/LclToRuneJson.pas", "delphi/RuneHostController.pas", "delphi/RuneApplication.pas",
    "delphi/RuneControllerVcl.pas", "delphi/RuneControllerFmx.pas", "delphi/RuneControllerLcl.pas",
    "delphi/RuneControllerBinding.pas", "delphi/RuneControllerQueue.pas", "delphi/RuneLclDispatchQueue.pas",
    "delphi/RuneManagedMenus.pas", "delphi/RuneVclManagedMenus.pas", "docs/RIBBON-UI.md",
    "delphi/RuneTableCellModel.pas", "delphi/RuneTableCellController.pas", "delphi/RuneTableCellPresentation.pas",
    "delphi/RuneButtonFaces.pas", "docs/OWNER-CELL.md",
    "examples/pascal/RuneControllerLclExample/README.md",
    "examples/pascal/RuneProjectionVcl/README.md",
    "examples/pascal/RuneProjectionLcl/README.md",
    "docs/PROJECTION.md", "docs/HOST-CONTROLLER.md", "docs/VCL-MIGRATION.md",
    "examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr",
    "examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dpr",
    "examples/pascal/RuneControllerFmxExample/RuneControllerFmxExample.dpr",
    "examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr",
    "examples/pascal/RuneProjectionVcl/ProjectionVclFixture.dfm",
    "examples/pascal/RuneProjectionLcl/ProjectionLclFixture.lfm",
    "examples/pascal/RuneProjectionLcl/ProjectionLclSelfTest.inc", "docs/EMBEDDED-CONTROLS.md", "notices/Rust-Standard-Library.html",
}
TEXT_TYPES = {".md", ".txt", ".json", ".h", ".inc", ".pas", ".dpr", ".lpr", ".xml",
              ".c", ".hpp", ".cmake", ".fmx", ".dfm", ".lfm", ".dproj"}
BUILD_ARTIFACTS = {".pdb", ".map", ".dcu", ".ppu", ".dcp", ".obj", ".o", ".pyc",
                   ".psess", ".user", ".local", ".tlog", ".log", ".rsm"}
MAX_MEMBERS = 1024
MAX_BYTES = 280 * 1024 * 1024
MAX_FILE = 140 * 1024 * 1024
# This acceptance may run on a computer different from the publisher.
# Recognize private-root classes independently of a particular disk or account.
# Canonical /rune-build/* remaps and ordinary platform system paths are allowed.
PRIVATE_ROOT_PATTERN = re.compile(
    r"[a-z]:[\\/](?:users|documents and settings|projects|workspaces?|repos?|"
    r"_work|work|checkouts?|builds|agents?|runners?|sources?|src|dev|tools|temp)[\\/]"
    r"|/mnt/[a-z]/"
    r"|/(?:home|users)/[^/\\\x00\r\n<>]{1,256}/"
    r"|/(?:private/)?var/folders/[^/\\\x00\r\n<>]{1,128}/"
    r"|(?:^|(?<=[\x00'\"\s:=]))/(?:workspaces?|projects|repos?|_work|builds)/"
    r"|[\\/]\.tmp[\\/]external-sdk-final(?:[\\/]|$)",
    re.IGNORECASE,
)


# A remapped source may legitimately have a relative subdirectory named home,
# users, mnt, etc. Recognize an actual neutral prefix, not an arbitrary
# previous printable string. A malformed or overlong prefix never suppresses
# a finding. Exact additional publisher roots remain forbidden everywhere.
VIRTUAL_SOURCE_PREFIX = re.compile(
    r"(?:home|tmp|runner|checkout|bridge|artifacts|cargo|toolchains|rune|source|test)"
    r"(?:[\\/][^\\/\x00\r\n\t ':\"<>;|]+)*$"
)


def neutral_path_context(text, start, match):
    if not match.startswith("/") or match.startswith("/.tmp/"):
        return False
    # The generic match may start at the separator before the remapped label,
    # e.g. /rune-build/home/... . For other labels it must be nested beneath a
    # known virtual root, with only path components between the two.
    before = text.rfind("/rune-build/", max(0, start - 32768), start + 1)
    if before < 0:
        return False
    relative = text[before + len("/rune-build/"):start]
    if not relative:
        return match.casefold().startswith("/home/")
    return bool(VIRTUAL_SOURCE_PREFIX.fullmatch(relative))


class PublishingPaths:
    """Bounded scanner for private roots in text and unaligned binary strings.

    Known roots on this verifier are supplementary; generic publisher-root
    classes are still checked on another machine. A release operator may add
    exact foreign roots without storing them in source control or receipts.
    Only the failing archive member, never the matched path, is reported.
    """

    def __init__(self, publisher_roots=()):
        sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
        from native_release_paths import spellings

        known = {str(Path(__file__).resolve().parents[2]), str(Path.home())}
        for name in ("USERPROFILE", "HOME", "GITHUB_WORKSPACE", "RUNNER_TEMP",
                     "TEMP", "TMPDIR", "TMP", "CARGO_HOME", "RUSTUP_HOME"):
            value = os.environ.get(name)
            if value:
                known.add(value)
        for hint in publisher_roots:
            value = str(hint)
            require(re.match(r"^(?:[a-zA-Z]:[\\/]|/|\\\\)", value) and
                    len(value.rstrip("/\\")) >= 8,
                    "publisher-root must be a specific absolute path")
            known.add(value)
        roots = set()
        for value in known:
            # Bare /tmp, a drive root, etc. are not sufficiently specific.
            # Windows hints can be checked by a Linux verifier and vice versa.
            if (not re.match(r"^(?:[a-zA-Z]:[\\/]|/|\\\\)", value)
                    or len(value.rstrip("/\\")) < 8):
                continue
            roots.update(x.rstrip("/\\") for x in spellings(value))
        self.roots = tuple(sorted(x.casefold() for x in roots if x))
        self.needles = tuple(sorted({
            variant.encode(encoding).lower()
            for root in roots for variant in (root, root.casefold())
            for encoding in ("utf-8", "utf-16-le")
        }))
        # Generic prefixes are bounded to at most 256 characters. Preserve
        # overlap across 1 MiB boundaries, including arbitrary-width path hints.
        self.overlap = max(4096, *(len(n) for n in self.needles)) if self.needles else 4096

    def text_contains(self, text):
        folded = text.casefold()
        if any(root in folded for root in self.roots):
            return True
        return any(not neutral_path_context(text, m.start(), m.group())
                   for m in PRIVATE_ROOT_PATTERN.finditer(text))

    def contains(self, blob):
        lower = blob.lower()
        if any(needle in lower for needle in self.needles):
            return True
        if self.text_contains(blob.decode("utf-8", errors="replace")):
            return True
        # A PE resource or packed text need not start at an even file offset.
        for offset in (0, 1):
            stop = len(blob) - (len(blob) - offset) % 2
            if stop > offset and self.text_contains(blob[offset:stop].decode("utf-16-le", errors="replace")):
                return True
        return False

    def check_stream(self, stream, name, block_size=1024*1024):
        tail = b""
        while part := stream.read(block_size):
            chunk = tail + part
            require(not self.contains(chunk), f"private publishing path in {name}")
            tail = chunk[-self.overlap:]

# Only report the archive member/rule, never matching token bytes.
CREDENTIALS = re.compile(
    r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----|"
    r"\b(?:ghp_[0-9A-Za-z]{36}|github_pat_[0-9A-Za-z_]{50,}|"
    r"sk-(?:live|proj)-[0-9A-Za-z_-]{20,}|AKIA[A-Z0-9]{16})\b")
DEV = re.compile(r"^(?:con|prn|aux|nul|com[0-9Р В РІР‚в„ўР Р†РІР‚С›РІР‚вЂњР В РІР‚в„ўР В РІР‚В Р В РІР‚в„ўР РЋРІР‚вЂњ]|lpt[0-9Р В РІР‚в„ўР Р†РІР‚С›РІР‚вЂњР В РІР‚в„ўР В РІР‚В Р В РІР‚в„ўР РЋРІР‚вЂњ])$", re.I)


def require(ok, message):
    if not ok:
        raise AssertionError(message)


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def key(name):
    return unicodedata.normalize("NFC", name).casefold()


def safe_name(name):
    require(name and name==unicodedata.normalize("NFC",name), "noncanonical archive name")
    path=PurePosixPath(name.rstrip("/"))
    words=name.rstrip("/").split("/")
    require(not path.is_absolute() and all(words),f"invalid ZIP relative name: {name!r}")
    require(not any(c in name for c in '\\\\:\0\x01\x1f<>|?*"'),f"unsafe ZIP separator: {name!r}")
    for part in words:
        require(part not in {".",".."} and not part.startswith(".") and part.rstrip(". ")==part
                and all(ord(c)>=32 for c in part) and not DEV.fullmatch(part.split(".")[0]),
                f"unsafe, ambiguous or hidden ZIP component: {name!r}")
    return path.as_posix()


def pairs(rows):
    out={}
    for k,v in rows:
        require(k not in out,f"duplicate JSON key {k!r}")
        out[k]=v
    return out


def load_json(text):
    return json.loads(text,object_pairs_hook=pairs,parse_constant=lambda p:
                      (_ for _ in ()).throw(AssertionError(f"nonfinite JSON value {p}")))


def index(archive):
    seen={}
    regular={}
    total=0
    infos=archive.infolist()
    require(0<len(infos)<=MAX_MEMBERS,"archive entry budget exceeded")
    require([i.filename for i in infos]==sorted(i.filename for i in infos),
            "deterministic ZIP not in sorted member order")
    for item in infos:
        require(item.orig_filename==item.filename,"truncated ZIP filename")
        name=safe_name(item.filename)
        twin=key(name)
        require(twin not in seen,f"duplicate ZIP name ignoring consumer filesystem case: {name}")
        seen[twin]=name
        mode=item.external_attr >> 16
        kind=stat.S_IFMT(mode)
        require(kind in ({0,stat.S_IFDIR} if item.is_dir() else {0,stat.S_IFREG}),
                f"special file or link in SDK ZIP: {name}")
        require(not item.flag_bits & 1,"encrypted member prevents reproducible verification")
        require(item.date_time==(1980,1,1,0,0,0) and item.compress_type==zipfile.ZIP_STORED
                and item.create_system==3,"documented deterministic archive metadata differs")
        require(0<=item.file_size<=MAX_FILE,f"entry is oversized: {name}")
        if item.is_dir():
            continue
        total+=item.file_size
        require(total<=MAX_BYTES,"ZIP extracted byte budget exceeded")
        suffix=PurePosixPath(name).suffix.casefold()
        require(suffix not in BUILD_ARTIFACTS and "debug" not in name.casefold().split("/"),
                f"debug/build artifact shipped: {name}")
        require(suffix in TEXT_TYPES or name in (WIN,ELF,"LICENSE","NOTICE","notices/Rust-Standard-Library.html"),
                f"unreviewed SDK member type: {name}")
        require(PurePosixPath(name).name.casefold()!="user_defines.inc","local user defines file shipped")
        regular[name]=item
    for name in regular:
        for parent in PurePosixPath(name).parents:
            require(parent.as_posix() not in regular,f"file blocks archive path {name}")
    require(REQUIRED<=set(regular),f"SDK essentials missing: {sorted(REQUIRED-set(regular))}")
    return regular,total


def hashes(archive,data):
    manifest=archive.read("SHA256SUMS.txt").decode("utf-8-sig")
    wanted={}
    for line in manifest.splitlines():
        if not line.strip():
            continue
        m=re.fullmatch(r"([0-9a-fA-F]{64}) [ *](.+)",line)
        require(m is not None,"malformed SDK SHA256SUMS member")
        name=safe_name(m[2])
        require(name not in wanted,f"duplicate manifest entry: {name}")
        wanted[name]=m[1].lower()
    difference=wanted.keys()^(data.keys()-{"SHA256SUMS.txt"})
    require(not difference,f"SHA256SUMS inventory differs: {sorted(difference)}")
    out={}
    for name in sorted(wanted):
        with archive.open(data[name]) as f:
            out[name]=hashlib.file_digest(f,"sha256").hexdigest()
        require(out[name]==wanted[name],f"recorded digest differs: {name}")
    return out


def verify_needed_libraries(elf, recorded):
    """Independently read the allocated SHT_DYNAMIC and its linked string table."""
    require(len(elf)>=64 and elf[:6]==b"\x7fELF\x02\x01", "bad ELF for dependency inventory")
    off=struct.unpack_from("<Q",elf,40)[0]
    size,n=struct.unpack_from("<HH",elf,58)
    require(size==64 and 0<n and off+n*size<=len(elf),"invalid dependency section table")
    sections=[struct.unpack_from("<IIQQQQIIQQ",elf,off+i*size) for i in range(n)]
    dynamic=[s for s in sections if s[1]==6 and s[2]&2]  # SHT_DYNAMIC / SHF_ALLOC
    require(len(dynamic)==1,"missing/ambiguous allocated dynamic section")
    section=dynamic[0]
    require(section[6]<n and sections[section[6]][1]==3 and section[9]==16,
            "invalid dynamic section link or entry size")
    def contents(s):
        start,length=s[4:6]
        require(start+length<=len(elf),"truncated ELF dependency section")
        return elf[start:start+length]
    records=contents(section); strings=contents(sections[section[6]])
    require(len(records)%16==0,"truncated ELF dependency entry")
    names=set()
    for tag,val in struct.iter_unpack("<qQ",records):
        if tag==0: break
        if tag!=1: continue
        end=strings.find(b"\0",val)
        require(0<=val<end and re.fullmatch(rb"[A-Za-z0-9][A-Za-z0-9._+-]{0,254}",strings[val:end]),
                "invalid ELF shared-library dependency")
        names.add(strings[val:end].decode("ascii"))
    else: raise ValueError("unterminated ELF dynamic section")
    require(names and recorded==sorted(names),"recorded Linux DT_NEEDED differs from the native file")


def binary_header(archive, name, path_check=None):
    with archive.open(name) as f:
        h=f.read(64)
        if name==ELF:
            require(h[:6]==b"\x7fELF\x02\x01" and h[16:20]==b"\x03\0\x3e\0",
                    "Linux payload is not ELF64 x86-64 ET_DYN")
            shoff=struct.unpack_from("<Q",h,40)[0]
            shsize,shn,strn=struct.unpack_from("<HHH",h,58)
            require(shsize==64 and 0<shoff and 0<strn<shn<=256,"ambiguous ELF section table")
            f.seek(shoff+strn*shsize)
            entry=f.read(64)
            off,size=struct.unpack_from("<QQ",entry,24)
            require(0<size<=65536,"unexpected ELF section-name string pool")
            f.seek(off)
            names=f.read(size).split(b"\0")
            require(not any(n.startswith((b".debug",b".zdebug")) for n in names),
                    "ELF carried Debug sections")
        else:
            require(h[:2]==b"MZ","Windows payload is not a PE")
            off=struct.unpack_from("<I",h,60)[0]
            require(64<=off<=65536,"unreasonable PE header offset")
            f.seek(off)
            pe=f.read(120)
            require(pe[:4]==b"PE\0\0" and pe[4:6]==b"\x64\x86" and
                    (struct.unpack_from("<H",pe,22)[0]&0x2000)!=0 and pe[24:26]==b"\x0b\x02",
                    "Windows payload is not a Win64 PE DLL")
    # Search for local publisher paths (either ASCII/UTF-8 or UTF-16LE),
    # even when a path accidentally survived in binary resource/debug data.
    check = path_check if path_check is not None else PublishingPaths()
    with archive.open(name) as f:
        check.check_stream(f, name)


def require_advertised_detail_tree_sources(contract, paths):
    # Older canonical contracts do not advertise the V2 family. Preserve
    # their existing archive acceptance; do not key this to a release name
    # or a local diagnostic digest.
    if "wire" not in contract:
        return
    wire = contract["wire"]
    require(isinstance(wire, dict), "malformed contract wire capability")
    if "data_navigation" not in wire:
        return
    nav = wire["data_navigation"]
    require(isinstance(nav, dict), "malformed contract data_navigation capability")
    if "owner_header" not in nav:
        return
    owner = nav["owner_header"]
    require(isinstance(owner, dict), "malformed contract owner_header capability")
    if "detail_tree_v2" not in owner:
        return
    capability = owner["detail_tree_v2"]
    require(isinstance(capability, dict), "malformed advertised V2 detail-tree contract")
    bounds = capability.get("bounds")
    ops = capability.get("operations")
    required_ops = {
        "enable", "rebind", "state", "child", "child_current",
        "begin_read", "returned", "reject", "cancel", "resolve",
        "adopt", "discard", "collapse", "disable", "ack",
        "leaf_begin", "leaf_pre_effect_decline", "leaf_effect", "leaf_returned",
        "leaf_resolve", "leaf_adopt", "leaf_state", "leaf_child",
    }
    require(isinstance(bounds, dict) and type(bounds.get("version")) is int
            and bounds["version"] == 2 and isinstance(ops, dict)
            and required_ops <= set(ops),
            "malformed advertised V2 detail-tree lifecycle")
    require(all(isinstance(alternatives, list) and alternatives
                and all(isinstance(mask, list) and mask
                        and all(isinstance(field, str) and field.strip() for field in mask)
                        and len(set(mask)) == len(mask)
                        for mask in alternatives)
                for alternatives in ops.values()),
            "malformed advertised V2 detail-tree operation field masks")
    required = {
        "delphi/RuneIntegratedGridController.pas",
        "delphi/RuneIntegratedHeaderModel.pas",
        "delphi/RuneIntegratedDetailTreeLane.pas",
        "delphi/RuneIntegratedDetailTreeV2Selection.pas",
        "docs/INTEGRATED-OWNER-HEADER-DEV.md",
    }
    missing = required - set(paths)
    require(not missing, f"advertised V2 detail-tree SDK sources missing: {sorted(missing)}")


def read_contract(archive, paths):
    match=[p for p in paths if PurePosixPath(p).name=="rune_bridge_contract.json"]
    require(len(match)==1,"one canonical ABI contract JSON must be in the actual SDK")
    obj=load_json(archive.read(match[0]).decode("utf-8-sig"))
    wire=json.dumps(obj,sort_keys=True,ensure_ascii=False,separators=(",",":"),
                    allow_nan=False).encode("utf-8")
    digest=hashlib.sha256(wire).hexdigest()
    rows=obj["exports"]
    declared={r["name"]:r["group"] for r in rows}
    required_embed = {"rune_bridge_embed_" + op + "_v1" for op in ("open","bind","unbind","close","resize","frame","input","popup_mode","popup_snapshot","popup_dismiss")}
    required_embed.add("rune_bridge_embed_popup_dismiss_v2")
    require(len(rows)==len(declared) and set(declared.values())=={"app","diagnostic"}
            and all(declared.get(n)=="app" for n in required_embed | {"rune_bridge_ribbon_menu_"+op+"_v1" for op in ("register","next","claim","reply","finish")} | {"rune_bridge_table_cell_"+op+"_v1" for op in ("get","patch","claim","reply")} | {MARKER,"rune_bridge_embed_input_v2","rune_bridge_table_get_v1","rune_bridge_table_patch_v1"}),
            "missing, duplicate or unclassified ABI exports")
    inc=archive.read(HEADERS[2]).decode("utf-8-sig")
    parsed=re.findall(r"^\s*RUNE_SDK_(APP|DIAGNOSTIC)\s*\(\s*(\w+)\s*,\s*"
                      r"([^,\r\n]+),\s*\(([^\r\n]*)\)\s*\)[ \t]*$",inc,re.M)
    require(len(parsed)==len(declared) and {n:g.lower() for g,n,_,_ in parsed}==declared,
            "shipped C prototypes do not cover the same app/diagnostic export sets")
    # Independent x64 public ABI widths, indirection and constness; do not
    # compare the generator's output with itself, or count names alone.
    ctype={"code":"int32_t","void":"void","host":"RuneHost *",
           "u32":"uint32_t","u32_out":"uint32_t *","u64_out":"uint64_t *",
           "utf8":"const char *","utf8_out":"char *","bytes":"const uint8_t *",
           "bytes_out":"uint8_t *","size":"size_t","f32":"float","context":"void *",
           "animation_info":"RuneAnimationInfo *","close_query":"RuneCloseQuery",
           "event_callback":"RuneEventCallback","u64":"uint64_t","uintptr":"uintptr_t",
           "embed_surface":"const RuneEmbedSurfaceV1 *","embed_input":"const RuneEmbedInputV1 *",
           "embed_input_v2":"const RuneEmbedInputV2 *","embed_input_v1_value":"RuneEmbedInputV1",
           "embed_wake":"RuneEmbedWakeV1","embed_popup_snapshot":"RuneEmbedPopupSnapshotV1 *",
           "ribbon_source_claim":"const RuneRibbonSourceClaimV1 *",
           "table_cell_claim":"RuneTableCellClaimV1 *","table_cell_reply":"RuneTableCellReplyV1 *"}
    prototypes={n:(ret,args) for _,n,ret,args in parsed}
    sig=lambda text: re.sub(r"\s*([*,])\s*",r"\1"," ".join(text.split()))
    for r in rows:
        ret,args=prototypes[r["name"]]
        wanted=",".join(f"{ctype[typ]} {name}" for name,typ in r["args"]) or "void"
        require(sig(ret)==sig(ctype[r["result"]]) and sig(args)==sig(wanted),
                f"C parameter/result ABI differs from the canonical contract: {r['name']}")
    for path,pattern,byte in ((HEADERS[1],r"RUNE_BRIDGE_CONTRACT_BYTES\s*\{([^}]+)\}",r"0x([0-9a-f]{2})"),
                             ("delphi/RuneSdkContract.inc",r"RUNE_SDK_CONTRACT_V1[^=]+=\s*\(([^)]+)\)",r"\$([0-9a-f]{2})")):
        require(path in paths,f"required generated file is not shipped: {path}")
        contents=archive.read(path).decode("utf-8-sig")
        m=re.search(pattern,contents)
        require(m is not None and digest in contents.casefold() and
                "".join(re.findall(byte,m[1].casefold()))==digest,
                f"cross-language canonical ABI identity differs: {path}")
    require_advertised_detail_tree_sources(obj, paths)
    return digest,declared,match[0]


# Current native SDK includes pinned Rune UCD data and the AccessKit/Chromium
# attribution inside Rune's a11y component, not just package-level SPDX.
NOTICE_WITNESSES={
    "rune-a11y": ("crates/rune-a11y/THIRD_PARTY_NOTICES.md",
        "9d913071222ef70d1c88f162256ff5b0e487eca5cfa70672f06ade2931828966"),
    "rune-font": ("UCD-17.0.0-generated-table-notice",
        "b3a203fc8ee5ce4c21d85ec86bec06383ce212d5db2c152cc40e2920790c6295"),
    "rune-unicode": ("UCD-17.0.0-generated-table-notice",
        "b3a203fc8ee5ce4c21d85ec86bec06383ce212d5db2c152cc40e2920790c6295"),
}


def notice_inventory(archive,data,receipts):
    path="notices/COMPONENTS.json"
    require(path in data,"component notice inventory is missing")
    rows=load_json(archive.read(path).decode("utf-8-sig"))["components"]
    identities=set()
    targets=set()
    referenced=set()
    witnesses=set()
    for r in rows:
        name=r["name"]
        identity=(name,r["version"])
        if name in NOTICE_WITNESSES:
            kind,expected=NOTICE_WITNESSES[name]
            require(r["notices"].get(kind)==f"notices/text/{expected}.txt",
                    f"required compiled code/data attribution differs: {name}")
            witnesses.add(name)
        require(identity not in identities,f"duplicate component notice: {identity}")
        identities.add(identity)
        uses=set(r["platforms"])
        require(uses and uses<={"win64","linux-x64"},f"invalid component targets: {identity}")
        targets.update(uses)
        for ref in r["notices"].values():
            require(ref.startswith("notices/text/") and ref in data and
                    PurePosixPath(ref).stem==receipts[ref],
                    f"invalid/missing referenced dependency notice: {identity}")
            referenced.add(ref)
    require({"rune","rune-svg","rune-highlights","rune-text-fonts","roxmltree"}
            <={name for name,_ in identities}, "important shipped code assets are absent from notices")
    require(witnesses==set(NOTICE_WITNESSES) and targets=={"win64","linux-x64"} and
            referenced=={x for x in data if x.startswith("notices/text/")},
            "notice references, active asset attributions or target coverage are incomplete")
    return len(identities),len(referenced)


def verify(a,b,source,native_source,win,elf,expected_contract,out,publisher_roots=()):
    path_check = PublishingPaths(publisher_roots)
    require(not a.samefile(b),"two independent packings are required, not the same inode")
    az,bz=sha(a),sha(b)
    require(az==bz,"two same-input SDK packings differ at the ZIP byte level")
    with zipfile.ZipFile(a) as z, zipfile.ZipFile(b) as w:
        data,total=index(z)
        other,other_total=index(w)
        require(data.keys()==other.keys() and total==other_total,
                "same-input SDK package inventories differ")
        receipts=hashes(z,data)
        require(receipts[WIN]==win and receipts[ELF]==elf,"archive has the wrong immutable binaries")
        provenance=load_json(z.read("PROVENANCE.json").decode("utf-8-sig"))
        require(provenance["sdk_source_revision"].lower()==source,
                "package provenance does not identify the exact SDK source revision")
        require(provenance["abi_contract_sha256"].lower()==expected_contract,
                "package provenance does not identify the frozen ABI")
        for label,file,expected in (("win64",WIN,win),("linux-x64",ELF,elf)):
            native=provenance["native_binaries"][label]
            require(native["file"]==file and native["sha256"].lower()==expected and
                    native["native_source"].lower()==native_source and
                    native["observed_sdk_contract_sha256"].lower()==expected_contract,
                    f"native provenance does not attest the exact {label} input")
        verify_needed_libraries(z.read(ELF), provenance["native_binaries"]["linux-x64"].get("needed_libraries"))
        component_count,notice_files=notice_inventory(z,data,receipts)
        licensing=provenance["licensing"]
        require(receipts["LICENSE"]==PROJECT_LICENSE_SHA and
                licensing["project_materials"]=={key:receipts[key] for key in PROJECT_FILES} and
                licensing["project_standard_license"]=="PolyForm-Noncommercial-1.0.0" and
                licensing["commercial_alternative"]=="individual agreement only",
                "project licensing evidence or scope differs")
        require(set(licensing["binaries_containing_owned_code"])=={WIN,ELF},
                "native licensing must describe project-owned portions only")
        sys.path.insert(0,str(Path(__file__).resolve().parents[2]/"ci"))
        import sdk_source_scope as source_scope
        import sdk_notices as notice_rules
        import distribution_notices as dist
        require(set(licensing["owned_source_files"])=={name for name in data if source_scope.is_owned_source(name)},
                "incorrect project-owned source inventory")
        for name in licensing["owned_source_files"]:
            contents=z.read(name).decode("utf-8-sig").replace("\r\n","\n")
            require(contents.startswith(source_scope.AUTHOR+"\n"+source_scope.TAG+"\n"),"missing project source header: "+name)
        for name in data:
            if source_scope.source_kind(name) in {"external-unicode","c-api","external-source"} or name.endswith((".h",".c")):
                require(source_scope.AUTHOR.encode() not in z.read(name),"foreign or excluded source was relicensed: "+name)
        notice_rules.validate_notice_bundle({name:z.read(name) for name in data if name.startswith("notices/") or name in PROJECT_FILES or name=="delphi/RuneMfcUpperSpecial.inc"},subject="rune_bridge",require_pascal=True)
        for label in ("win64","linux-x64"):
            dist.validate_inventory({name:z.read(name) for name in data if name.startswith("notices/")},label,"rune_bridge")
        dist.validate_standard(z.read("notices/Rust-Standard-Library.html"))
        pascal=load_json(z.read("notices/PASCAL-DATA.json"))
        pascal_text=pascal["license_text"]
        require(pascal["derived_file"]=="delphi/RuneMfcUpperSpecial.inc" and
                receipts[pascal_text]==pascal["license_sha256"]==notice_rules.NOTICE_DIGESTS["Unicode-15-SpecialCasing.txt"],
                "Pascal Unicode data license differs")
        for row in load_json(z.read("notices/COMPONENTS.json"))["components"]:
            require(row.get("selected_license_expression") and row.get("selected_license_evidence"),"missing selected license evidence")
            for ref in [*row["supplemental_notices"],*(p for v in row["selected_license_evidence"].values() for p in v)]:
                require(ref in receipts,"missing supplementary license notice: "+ref)
                name=PurePosixPath(ref).name
                if name in notice_rules.NOTICE_DIGESTS:
                    require(receipts[ref]==notice_rules.NOTICE_DIGESTS[name],"changed full third-party license: "+name)
        require(provenance["rust_standard_library"]["notice_sha256"]==
                receipts["notices/Rust-Standard-Library.html"],
                "the original Rust standard library notice differs from its toolchain receipt")
        require(any(k.startswith("examples/c/") and k.endswith(".c") for k in data)
                and any(k.startswith("examples/pascal/") and k.endswith((".dpr",".lpr",".pas")) for k in data),
                "external C/Pascal example sources are missing")
        require(not any(PurePosixPath(k).suffix.lower() == ".xml" or
                        PurePosixPath(k).name.casefold() == "dcc-inputs.json" for k in data),
                "generated Pascal XMLDoc and its validation receipt are local-only")
        require(b"/// <summary>" in z.read("delphi/RuneBridge.pas") and
                "docs/PRIVATE-SDK.md" in data,
                "authored Pascal XMLDoc or the SDK setup guide is missing")
        require(any("/" in k and PurePosixPath(k).parts[0] in ("notices","licenses") for k in data),
                "component notices are missing")
        for filename,member in data.items():
            if filename in (WIN,ELF):
                binary_header(z, filename, path_check)
            else:
                require(member.file_size<=4*1024*1024,f"unexpected large text member {filename}")
                contents=z.read(filename).decode("utf-8-sig")
                require(not path_check.text_contains(contents) and not CREDENTIALS.search(contents),
                        f"publishing path or credential-shaped content in {filename}")
        stamp, exports, manifest=read_contract(z,data.keys())
        require(stamp==expected_contract,"archive uses the wrong frozen SDK contract")
        out.mkdir(exist_ok=False,parents=False)
        sdk=out/"sdk"
        sdk.mkdir(exist_ok=False)
        for name, info in data.items():
            dest=sdk.joinpath(*PurePosixPath(name).parts)
            dest.parent.mkdir(exist_ok=True,parents=True)
            require(dest.parent.resolve(strict=True)==dest.parent,
                    "archive extraction target is outside the fresh consumer directory")
            with z.open(info) as origin,dest.open("xb") as target:
                shutil.copyfileobj(origin,target)
            if name in receipts:
                require(sha(dest)==receipts[name],f"extracted file failed independent readback: {name}")
        result={"ok":True,"scope":"Archive and identity only. Native compiler, loader and GUI checks separate.",
                "zip_rebuild_a_sha256":az,"zip_rebuild_b_sha256":bz,"archive_entries":len(data),
                "unpacked_bytes":total,"source_commit":source,"native_source_commit":native_source,
                "components_in_notice_inventory":component_count,"matched_notice_text_files":notice_files,
                "dll_sha256":win,"elf_sha256":elf,
                "canonical_contract_sha256":stamp,"contract_manifest_member":manifest,
                "mandatory_app_exports":sum(v=="app" for v in exports.values()),
                "separate_diagnostic_exports":sum(v=="diagnostic" for v in exports.values()),
                "exports":exports,"member_sha256":receipts}
        (out/"archive-receipt.json").write_text(json.dumps(result,indent=2,ensure_ascii=False)+"\n",
                                              encoding="utf-8",newline="\n")
        print(f"PASS SDK archive: {len(data)} files; {len(exports)} exports; contract {stamp}; ZIP {az}")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--zip-a",type=Path,required=True)
    p.add_argument("--zip-b",type=Path,required=True)
    p.add_argument("--source-commit",required=True)
    p.add_argument("--native-source-commit",required=True)
    p.add_argument("--win-sha",required=True)
    p.add_argument("--linux-sha",required=True)
    p.add_argument("--contract-sha",required=True)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--publisher-root", action="append", default=[], metavar="ABSOLUTE-PATH",
                   help="Additional foreign publisher build root to reject; repeat for each root")
    a=p.parse_args()
    require(all(re.fullmatch(r"[a-fA-F0-9]{40}",v) for v in (a.source_commit,a.native_source_commit)) and
            all(re.fullmatch(r"[a-fA-F0-9]{64}",v) for v in (a.win_sha,a.linux_sha,a.contract_sha)),
            "full source and native artifact pins are required")
    verify(a.zip_a.resolve(strict=True),a.zip_b.resolve(strict=True),a.source_commit.lower(),
           a.native_source_commit.lower(),a.win_sha.lower(),a.linux_sha.lower(),
           a.contract_sha.lower(),a.out.resolve(),a.publisher_root)


if __name__=="__main__":
    main()
