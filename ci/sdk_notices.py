"""Build the shipped component index from locked, target-specific Cargo dependencies.

Manifest paths are used only on the maintainer's machine. No licence is assigned
to rune_bridge. Do not copy entire dependency trees, Cargo caches or demo assets.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tomllib


def digest(b):
    return hashlib.sha256(b).hexdigest()


def json_bytes(obj):
    return (json.dumps(obj, indent=2, sort_keys=True, ensure_ascii=False,
                       allow_nan=False) + "\n").encode()


def host_path(value):
    """Allow a Windows packager to inspect receipts for WSL files on the same drive."""
    text = os.fspath(value)
    if os.name == "nt" and (m := re.match(r"^/mnt/([a-zA-Z])/(.*)$", text)):
        text = m[1].upper() + ":/" + m[2]
    return Path(text)


def license_files(directory):
    pattern = re.compile(r"(?:licen[sc]es?|copying|unlicen[sc]e|notices?|copyright|third[ _-]party[ _-](?:notices?|licen[sc]es?))(?:[._ -].*|$)", re.I)
    for p in sorted(directory.iterdir(), key=lambda p:p.name):
        if not pattern.fullmatch(p.name) or p.is_symlink():
            continue
        if p.is_file():
            yield p
        elif p.is_dir():
            for child in sorted(p.rglob("*")):
                if child.is_file() and not child.is_symlink() and child.suffix.casefold() in ("", ".md", ".txt"):
                    yield child


def collect_notices(inventories, upstream, project_licenses):
    """Use actual component names; common licence texts are carried only once."""
    upstream = Path(upstream).resolve(strict=True)
    leaves, components = {}, {}
    public = {}
    local = {}
    for platform, (inventory, portable) in inventories.items():
        local[platform] = inventory["packages"]
        public[platform] = portable["packages"]
        def identities(items):
            keys = {(x["name"],x["version"]) for x in items}
            if len(keys) != len(items):
                raise ValueError(f"{platform}: ambiguous dependency name/version")
            return keys
        if identities(local[platform]) != identities(public[platform]):
            raise ValueError(f"{platform}: local and portable dependency inventories differ")

    def add_code(path):
        data = path.read_bytes()
        if not 0 < len(data) <= 1024*1024 or b"\0" in data:
            raise ValueError(f"Not a bounded text notice: {path.name}")
        # No transcoding or deduplication by licence type: preserve original copyright text.
        data.decode("utf-8-sig")
        dest = "notices/text/" + digest(data) + ".txt"
        leaves[dest] = data
        return dest

    for platform in sorted(local):
        origins={(p["name"],p["version"]):p for p in public[platform]}
        for row in sorted(local[platform], key=lambda x:(x["name"],x["version"])):
            name, ver = row["name"], row["version"]
            if not re.fullmatch(r"[a-zA-Z0-9._-]+",name) or not re.fullmatch(r"[a-zA-Z0-9.+_-]+",ver):
                raise ValueError("Invalid dependency identity")
            info = origins[(name,ver)]
            if name == "rune_bridge":
                if info["origin"] != "bridge" or row.get("source") is not None:
                    raise ValueError("unexpected bridge origin")
                continue
            if name == "rune-frame-meter" and info["origin"] == "bridge:crates/rune-frame-meter":
                roots = [r for r in local[platform] if r["name"] == "rune_bridge"]
                if len(roots) != 1 or row.get("source") is not None or info.get("license") != row.get("license"):
                    raise ValueError("unexpected project-owned frame meter identity")
                root_manifest = host_path(roots[0]["manifest_path"]).resolve(strict=True)
                helper_manifest = host_path(row["manifest_path"]).resolve(strict=True)
                if helper_manifest != root_manifest.parent / "crates/rune-frame-meter/Cargo.toml":
                    raise ValueError("frame meter outside staged bridge sources")
                cargo = tomllib.loads(helper_manifest.read_text(encoding="utf-8"))["package"]
                if cargo["name"] != name or cargo["version"] != ver or cargo.get("publish") is not False:
                    raise ValueError("frame meter manifest identity mismatch")
                continue
            manifest = host_path(row["manifest_path"]).resolve(strict=True)
            if manifest.name != "Cargo.toml":
                raise ValueError(f"{name}: expected Cargo.toml")
            location = manifest.parent
            engine = location.is_relative_to(upstream)
            if not engine and row.get("source") is None:
                raise ValueError(f"{name}: unknown local dependency origin")
            src = "pinned Rune workspace" if engine else row["source"]
            if src != "pinned Rune workspace" and src != "registry+https://github.com/rust-lang/crates.io-index":
                raise ValueError(f"{name}: unreviewed external dependency origin")
            if info.get("license") != row.get("license"):
                raise ValueError(f"{name}: mismatched SPDX between compiler inventories")
            origin=info["origin"]
            if engine:
                rev,sub=origin.removeprefix("rune:").split("/",1)
                if (not re.fullmatch(r"[a-f0-9]{40}",rev) or
                        (upstream/sub).resolve(strict=True)!=location):
                    raise ValueError(f"{name}: dependency differs from the verified Rune crate")
            else:
                checksum=origin.removeprefix(src+"#")
                if not re.fullmatch("[a-f0-9]{64}",checksum):
                    raise ValueError(f"{name}: missing locked archive checksum")
                cargo=tomllib.loads(manifest.read_text(encoding="utf-8"))["package"]
                if cargo["name"]!=name or cargo["version"]!=ver:
                    raise ValueError(f"{name}: manifest does not describe the selected registry package")
            paths = set(license_files(location))
            if row.get("license_file"):
                p = host_path(row["license_file"])
                p = (location/p).resolve(strict=True)
                if not p.is_relative_to(upstream if engine else location):
                    raise ValueError(f"{name}: external licence path")
                paths.add(p)
            if engine:
                paths.add(upstream/"LICENSE")
            if not paths:
                raise ValueError(f"{name} {ver}: no attributable license text in the locked package")
            notices = {}
            for p in sorted(paths):
                if not p.is_file():
                    raise ValueError(f"{name}: missing licence text {p.name}")
                relative = p.relative_to(upstream if engine else location).as_posix()
                notices[relative] = add_code(p)
            if engine:
                for rel,dest in notices.items():
                    # Git adds no machine checkout line-ending conversions here.
                    canonical=subprocess.check_output(["git","-C",str(upstream),"show",rev+":"+rel])
                    if canonical.replace(b"\r\n",b"\n")!=leaves[dest].replace(b"\r\n",b"\n"):
                        raise ValueError(f"{name}: checked-out notice differs from pinned Rune source")
                    fixed="notices/text/"+digest(canonical)+".txt"
                    leaves[fixed]=canonical; notices[rel]=fixed
            else:
                archive=location.parents[2]/"cache"/location.parent.name/(name+"-"+ver+".crate")
                with archive.open("rb") as f:
                    if hashlib.file_digest(f,"sha256").hexdigest()!=checksum:
                        raise ValueError(f"{name}: unexpected cached crate archive")
                    f.seek(0)
                    with tarfile.open(fileobj=f,mode="r:gz") as t:
                        for rel,dest in notices.items():
                            obj=t.getmember(name+"-"+ver+"/"+rel)
                            if not obj.isfile() or not 0<obj.size<=1024*1024:
                                raise ValueError(f"{name}: invalid archived notice")
                            if t.extractfile(obj).read()!=leaves[dest]:
                                raise ValueError(f"{name}: notice differs from locked crate archive")
            if engine and name in {"rune-unicode","rune-font"}:
                # The crate declarations describe the implementation. The actual generated
                # Unicode property / shaping tables carry a separate UCD data permission.
                table=subprocess.check_output(["git","-C",str(upstream),"show",rev+
                    ":crates/rune-unicode/src/tables/ascii.rs"])
                header=table.split(b"\n\n",1)[0].splitlines()
                if not all(line.startswith(b"//") for line in header):
                    raise ValueError("unexpected Unicode table notice layout")
                text=b"\n".join(line[2:].removeprefix(b" ") for line in header[1:])+b"\n"
                if not all(phrase in text for phrase in (b"SPDX-License-Identifier: Unicode-3.0",
                           b"UNICODE LICENSE V3",b"17.0.0",b"OF THE DATA FILES OR SOFTWARE.")):
                    raise ValueError("incomplete upstream Unicode data notice")
                dest="notices/text/"+digest(text)+".txt"
                leaves[dest]=text
                notices["UCD-17.0.0-generated-table-notice"]=dest
            if engine and name=="rune-a11y":
                if not any(n.endswith("/THIRD_PARTY_NOTICES.md") and all(t in leaves[d] for t in
                           (b"AccessKit",b"Chromium",b"kurbo")) for n,d in notices.items()):
                    raise ValueError("missing upstream accessibility implementation attributions")
            key = (name,ver)
            value = {"name":name,"version":ver,"source":origin,
                     "license_expression":row.get("license"),
                     "notices":notices}
            if key not in components:
                components[key] = (value,[])
            if components[key][0] != value:
                raise ValueError(f"{name} {ver}: notice or license differs between target builds")
            components[key][1].append(platform)

    referenced={dest for component,targets in components.values() for dest in component["notices"].values()}
    leaves={dest:data for dest,data in leaves.items() if dest in referenced}
    # These texts concern build-selected upstream code/resources, not all of
    # Rune's repository examples. In particular do not ship MFC sample licences,
    # Microsoft fonts, inactive KaTeX math, GStreamer/FFmpeg binaries or an SDK licence.
    names = {name for name,version in components}
    if not {"rune","rune-svg","rune-highlights","rune-text-fonts","rune-unicode","rune-font","rune-a11y","roxmltree"} <= names:
        raise ValueError("Expected feature-bearing crates missing from runtime closure")
    for name in ("Rune-MIT.txt","Rune-SVG-BSD-3-Clause.txt","RuneHighlights-Apache-2.0.txt",
                 "RuneHighlights-Attribution.txt","Inter-OFL.txt","roxmltree-MIT.txt","roxmltree-APACHE-2.0.txt"):
        leaves["notices/"+name] = project_licenses[name]
    # The upstream project explicitly attributes the compiled native cursor
    # resources; omit unrelated opt-in math data/third-party notices sections.
    source_rev = {r["origin"].split(":",1)[1].split("/",1)[0] for rows in public.values() for r in rows if r["origin"].startswith("rune:")}
    if len(source_rev)!=1: raise ValueError("inconsistent Rune copyright revision")
    text = subprocess.check_output(["git","-C",str(upstream),"show",next(iter(source_rev))+":THIRD_PARTY_NOTICES.md"]).decode("utf-8")
    headings = list(re.finditer(r"(?m)^## [0-9]+\. ([^\n]+)", text))
    which = [i for i,h in enumerate(headings) if h[1].startswith("Chromium Windows Cursor Bitmaps")]
    if len(which)!=1:
        raise ValueError("Missing or ambiguous pinned Rune cursor attribution")
    i=which[0]
    excerpt = text[headings[i].start():headings[i+1].start() if i+1<len(headings) else len(text)]
    leaves["notices/Rune-Cursors.md"]=(excerpt.rstrip().removesuffix("---").rstrip()+"\n").encode()
    leaves["notices/COMPONENTS.json"] = json_bytes({
        "scope":"Locked target-specific normal dependency closures of these two native builds, not a byte-level linker map. Entries do not include inactive root dev/build-only packages or separately installed OS components. Project-owned source is not assigned a licence here.",
        "components":[dict(data,platforms=platforms) for _k,(data,platforms) in sorted(components.items())],
        "additional_notices":["Embedded Inter sans font","Rune cursor resources","Native Rune SVG and Highlights implementation",
                              "Unicode 17.0.0 UCD tables (Rune Unicode and font shaping)",
                              "Adapted accessibility code (AccessKit, Chromium and kurbo)"],
    })
    return leaves
