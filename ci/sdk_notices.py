"""Build the shipped component index from locked, target-specific Cargo dependencies.

Manifest paths are local evidence, never distribution output. Project terms are
not assigned to third-party packages. Do not copy dependency trees or demo assets.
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


# The values below are relative to the repository's licenses/ directory. They
# name reviewed inputs, not a license or a shipping list for every target.
PROJECT_LICENSE_FILES = ("LICENSE", "NOTICE", "COMMERCIAL-LICENSE.md", "THIRD_PARTY_NOTICES.md")
PROJECT_SPDX = "PolyForm-Noncommercial-1.0.0"
CURSOR_SHA256 = "efc458bd61742edc994e4b28a2260f6a7f15f329b5ae211b7806a7992b44b4ba"
LICENSE_SHA256 = "c0ea4a896d2c8c394b29f9427589996db826cd501c512279ff0ed3ef48fabbe5"
NOTICE_DIGESTS = {
    "AccessKit-MIT.txt": "23f18e03dc49df91622fe2a76176497404e46ced8a715d9d2b67a7446571cca3",
    "AccessKit-Chromium-BSD-3-Clause.txt": "845022e0c1db1abb41a6ba4cd3c4b674ec290f3359d9d3c78ae558d4c0ed9308",
    "kurbo-MIT.txt": "23c23145f6eac25c28cdcc03d38506a5712a9a8cffb5bd5301457f6173ea696e",
    "Unicode-15-SpecialCasing.txt": "68f5b9f5ea36881a0942ba02f558e9e1faf76cc09cb165ad801744c61b738844",
    "Unicode-17.txt": "abf84f74dea2812799e1dbef7f0581adf7db244881e4febb8684f441568da0ad",
    "RuneHighlights-NOTICE.txt": "39d0825be530e8b8aaeb1610c096aaa3c556941c635df77551c45b78cbbcc9a9",
    "RuneHighlights-Apache-2.0.txt": "13d92be18d5ceac526f33cc96b6902a14d168f3e1d4b16be738f0fa70da7fe98",
    "RuneHighlights-Attribution.txt": "3d62a154761520749b6818fe1a1b029b1ac89751bffd30e7fd6b92fd689e55b8",
    "Rune-MIT.txt": "b1fe69afe2f6fe0884efc8936dab69bbdf3a319b3828a965ee1304fbd6a60021",
    "Rune-SVG-BSD-3-Clause.txt": "5fb1e4a535731721f4ce7d0518479f928a154abb12147a958e372055bd1639d9",
    "Inter-OFL.txt": "262481e844521b326f5ecd053e59b98c8b2da78c8ee1bdbb6e8174305e54935a",
    "roxmltree-MIT.txt": "fffe218c1e349e1d482a05677f2ce850502f88298174d77f6ac7c04821db7899",
    "roxmltree-APACHE-2.0.txt": "a60eea817514531668d7e00765731449fe14d059d3249e0bc93b36de45f759f2",
}
SOURCE_WITNESSES = {
    "rune": ("LICENSE", NOTICE_DIGESTS["Rune-MIT.txt"]),
    "rune-svg": ("crates/rune-svg/LICENSE-BSD-3-CLAUSE", NOTICE_DIGESTS["Rune-SVG-BSD-3-Clause.txt"]),
    "rune-a11y": ("crates/rune-a11y/THIRD_PARTY_NOTICES.md", "9d913071222ef70d1c88f162256ff5b0e487eca5cfa70672f06ade2931828966"),
    "rune-win32": ("crates/rune-win32/LICENSE-MIT", "c2cfccb812fe482101a8f04597dfc5a9991a6b2748266c47ac91b6a5aae15383"),
    "rune-i18n": ("CLDR-generated-table-notices", "64b5b9a45c28c71c34d53b3f1bcc5e3996e5b085f3f9dd0a723a059da17e9638"),
    "rune-unicode": ("UCD-17.0.0-generated-table-notice", "b3a203fc8ee5ce4c21d85ec86bec06383ce212d5db2c152cc40e2920790c6295"),
}
SOURCE_WITNESSES["rune-font"] = SOURCE_WITNESSES["rune-unicode"]
NOTICE_SOURCE_FILES = tuple(sorted(NOTICE_DIGESTS))
NATIVE_TARGETS = {"win64": "x86_64-pc-windows-msvc", "linux-x64": "x86_64-unknown-linux-gnu"}
NATIVE_SUBJECTS = {
    "rune_bridge": "",
    "rune-compare-native": "examples/rust/rune-compare-native",
    "rune-animation-native": "examples/rust/rune-animation-native",
    "rusigns-native": "examples/rust/rusigns-native",
}
# All current alternatives supply a full attributable MIT text. An unexpected
# future expression must be reviewed, not guessed from a file name or parsed
# by choosing an arbitrary side of an arbitrary SPDX expression.
MIT_OPTIONS = {
    "0BSD OR MIT OR Apache-2.0", "Apache-2.0 OR MIT", "MIT OR Apache-2.0",
    "Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT", "MIT/Apache-2.0",
    "MIT OR Apache-2.0 OR Zlib", "MIT OR Zlib OR Apache-2.0",
    "Zlib OR Apache-2.0 OR MIT", "Unlicense OR MIT",
}
AND_MATERIALS = {
    ("rune-svg", "MIT AND BSD-3-Clause"): ("BSD-3-Clause", "Rune-SVG-BSD-3-Clause.txt"),
    ("rune-highlights", "MIT AND Apache-2.0"): ("Apache-2.0", "RuneHighlights-Apache-2.0.txt"),
    ("rune-text-fonts", "MIT AND OFL-1.1"): ("OFL-1.1", "Inter-OFL.txt"),
}


NAMED_BY_COMPONENT = {
    "rune": ("Rune-MIT.txt",),
    "rune-svg": ("Rune-SVG-BSD-3-Clause.txt",),
    "rune-highlights": ("RuneHighlights-Apache-2.0.txt", "RuneHighlights-Attribution.txt", "RuneHighlights-NOTICE.txt"),
    "rune-text-fonts": ("Inter-OFL.txt",),
    "rune-i18n": ("Unicode-17.txt",),
    "rune-unicode": ("Unicode-17.txt",),
    "rune-font": ("Unicode-17.txt",),
    "rune-a11y": ("AccessKit-MIT.txt", "AccessKit-Chromium-BSD-3-Clause.txt", "kurbo-MIT.txt"),
    "roxmltree": ("roxmltree-MIT.txt", "roxmltree-APACHE-2.0.txt"),
}


def supplemental_path(name):
    return "notices/Highlights/NOTICE.md" if name == "RuneHighlights-NOTICE.txt" else "notices/" + name


# Source bundles contain Pascal code but no compiled FPC/LCL programs. These
# additional texts are requested only by the retail Pascal packet, never by
# native Rust subjects, a compiler available on a test host, or source alone.
FPC_PIN = "0d122c49534b480be9284c21bd60b53d99904346"
LAZARUS_PIN = "98f9c7a7a102139e43b39050ebbb5c48d805f59f"
PASCAL_RUNTIME_INPUTS = {
    "FPC-3.2.2-LGPL-2.1.txt": ("fpc/FPCSource", FPC_PIN, "rtl/COPYING.txt", "3cf7652df6cd6736097af4eca6a8c35ef2fb2d103c647d817c152baa5c8dd9da"),
    "FPC-3.2.2-Linking-Exception.txt": ("fpc/FPCSource", FPC_PIN, "rtl/COPYING.FPC", "f65c27c43c289a842185f7948820a01b8eda29021cb0ec0dcdd3d646def9cf69"),
    "Lazarus-4.4-LGPL-2.0.txt": ("fpc/Lazarus", LAZARUS_PIN, "COPYING.LGPL.txt", "7a4436f9ec37603356791c87de3bc444989befd2682d29efb3d97604e04c1852"),
    "Lazarus-4.4-Linking-Exception.txt": ("fpc/Lazarus", LAZARUS_PIN, "COPYING.modifiedLGPL.txt", "0624a5291021279446fbea96cdd33527d09c64c87d5616f789b2521e2a9e3d71"),
    "Lazarus-4.4-Licensing-Overview.txt": ("fpc/Lazarus", LAZARUS_PIN, "COPYING.txt", "b84ee66f877fd6f3223a3f1aea9ab47f950070bade396c6ceaa7246cb800dd1f"),
}
PASCAL_RUNTIME_SOURCE_FILES = tuple(sorted(PASCAL_RUNTIME_INPUTS))


def _pascal_runtime_index(compiler_version, lcl_version):
    if compiler_version != "3.2.2":
        raise ValueError(f"unreviewed Free Pascal runtime {compiler_version!r}; verify its original runtime notices before packaging")
    if lcl_version is not None and lcl_version not in {"4.4", "4.4.0"}:
        raise ValueError(f"unreviewed Lazarus runtime {lcl_version!r}; verify the actual linked LCL version and notices before packaging")
    groups = [("Free Pascal RTL/FCL", compiler_version, "FPC-", "RTL and applicable FCL units; LGPL 2.1 with the supplied linking exception.")]
    if lcl_version:
        groups.append(("Lazarus LCL GTK2", lcl_version, "Lazarus-", "LCL and applicable LazUtils units; Library GPL v2 with the supplied exception, subject to individual file notices."))
    records = []
    for name, version, prefix, scope in groups:
        texts = {}
        for filename, (repo, rev, original, checksum) in sorted(PASCAL_RUNTIME_INPUTS.items()):
            if filename.startswith(prefix):
                texts["notices/" + filename] = {"sha256": checksum, "source":
                    f"https://github.com/{repo}/blob/{rev}/{original}"}
        records.append({"name": name, "version": version, "scope": scope, "notices": texts})
    return {"format": 1, "compiler_version": compiler_version, "lcl_version": lcl_version, "components": records,
            "scope": "Upstream terms for runtime code in the named retail Pascal programs, not a license for every unit "
                     "or the full compiler/IDE. Separately licensed units, custom changes, OS GTK and installed codecs "
                     "are not relicensed by this inventory."}


def fpc_runtime_notices(project_licenses, *, compiler_version, lcl_version=None):
    """Emit the proper retail-only texts for the producer's observed FPC and optional LCL versions."""
    info = _pascal_runtime_index(compiler_version, lcl_version)
    out = {"notices/PASCAL-RUNTIME.json": json_bytes(info)}
    for component in info["components"]:
        for dest, witness in component["notices"].items():
            data = project_licenses.get(dest.removeprefix("notices/"))
            if not isinstance(data, bytes) or digest(data) != witness["sha256"]:
                raise ValueError(f"missing or incorrect Pascal runtime notice: {dest}")
            out[dest] = data
    return out


def validate_fpc_runtime_notices(payload, *, compiler_version, lcl_version=None):
    """Check original bytes and scope, not just self-consistency of a supplied checksum manifest."""
    expected = _pascal_runtime_index(compiler_version, lcl_version)
    if payload.get("notices/PASCAL-RUNTIME.json") != json_bytes(expected):
        raise ValueError("incorrect Pascal runtime version, scope or notice index")
    active = {path: w["sha256"] for row in expected["components"] for path, w in row["notices"].items()}
    known = {"notices/" + name for name in PASCAL_RUNTIME_SOURCE_FILES}
    if set(payload).intersection(known) != set(active):
        raise ValueError("incorrect or extraneous runtime license for selected FPC/LCL products")
    for path, checksum in active.items():
        if digest(payload[path]) != checksum:
            raise ValueError(f"missing or corrupt Pascal runtime notice: {path}")


def reviewed_source(sources, name):
    data = sources.get(name)
    if not isinstance(data, bytes) or digest(data) != NOTICE_DIGESTS[name]:
        raise ValueError(f"missing or incorrect reviewed notice: {name}")
    return data


def pascal_special_casing_notices(project_licenses):
    """Add only for distributions containing this Pascal data or its compiled use."""
    name = "Unicode-15-SpecialCasing.txt"
    path = "notices/" + name
    data = reviewed_source(project_licenses, name)
    return {path: data, "notices/PASCAL-DATA.json": json_bytes({
        "name": "Unicode SpecialCasing uppercase expansion mappings", "version": "15.0.0",
        "source": "https://www.unicode.org/Public/15.0.0/ucd/SpecialCasing.txt",
        "input_copyright": "Copyright 2022 Unicode, Inc.", "derived_file": "delphi/RuneMfcUpperSpecial.inc",
        "input_sha256": "78b29c64b5840d25c11a9f31b665ee551b8a499eca6c70d770fcad7dd710f494",
        "derived_source_sha256": "3634825d78ab6b58409c7898bc6304ff03101453eb91fac77a361dd8d4d4660d",
        "license_expression": "Unicode-DFS-2016", "license_text": path, "license_sha256": digest(data),
    })}


CLDR_HEADERS = {
    "crates/rune-i18n/src/cldr/lang_subtags.rs": "b625b1b6bf9dc9d5cd9fe3d3234b0f70bd3a73c469318b14f1a2db8f35ba6619",
    "crates/rune-i18n/src/cldr/likely.rs": "1e0aa4873d4e8ae1ffb14ddaeff9f1ebcb9e9a1628afd0b3b1c31a11511c93a3",
    "crates/rune-i18n/src/cldr/lists.rs": "82a5e889679428b179684b912653f1a4d5b764d46f577b287814b906afd1bddf",
    "crates/rune-i18n/src/cldr/numbers.rs": "18a03bc92dbadbaddd1719151889bf29af0f33e44c7ad79aa7165ffa3bde782e",
    "crates/rune-i18n/src/cldr/plurals.rs": "cbe0a3436fc002b47262894f6507cd21733c9a5432dcb5eb98575c591ecaf3f0",
}

CLDR_DATA_SOURCES = {
    "crates/rune-i18n/src/cldr.rs": "f1d809db4249a56d5220017a33d9353ca91ab76dfc0c38d4c9bb4454c0986bbd",
    "crates/rune-i18n/src/format/names_data.rs": "df7fd149b41ea503b785954943cf35e608176809ef095fb4c193f47216b86fbd",
    "crates/rune-i18n/src/format/relative_data.rs": "ac7bcde5f6d2f85350dcf669e3fe3ec42844180e645f85758eaa7c6d125bd1a0",
}
CLDR_DATA_WITNESS = ("CLDR-date-and-locale-source-witness", "2426c1020d5463fb0675e27dd6bf141a1a8e00a6b494c6fa0e0905426f6f96b9")


def cldr_data_source_witness(rev, read_blob):
    # These source files explicitly describe CLDR-derived data, but unlike the
    # generated CLDR tables they have no separate source copyright header.
    # Do not invent one. Retain exact source provenance AND the actual Unicode
    # v3 permission text and five original generated table notices.
    if rev != "d2cf2fd99fc7b7307d5809ee8af0edaabce84461":
        raise ValueError("unreviewed CLDR date data revision")
    for path, expected in CLDR_DATA_SOURCES.items():
        if digest(read_blob(path)) != expected:
            raise ValueError("CLDR date data source differs: " + path)
    text = ("Pinned Rune CLDR-derived locale data source witness (not an additional copyright notice).\n"
            + "Rune revision: " + rev + "\n"
            + "".join(f"{sha}  {path}\n" for path, sha in sorted(CLDR_DATA_SOURCES.items()))).encode("ascii")
    if digest(text) != CLDR_DATA_WITNESS[1]:
        raise ValueError("aggregate CLDR date data source witness differs")
    return text


def cldr_source_notice(read_blob):
    """Exact separately attributed CLDR source notices, not a UCD version claim."""
    result = []
    for path, expected in sorted(CLDR_HEADERS.items()):
        lines = read_blob(path).split(b"\n")
        if lines[0] != b"// @generated -- DO NOT EDIT BY HAND.":
            raise ValueError("unexpected CLDR table notice header: " + path)
        end = next((i for i, line in enumerate(lines[1:], 1)
                    if not (line.startswith(b"//") and not line.startswith(b"//!"))), None)
        if end is None or end != 26:
            raise ValueError("unexpected CLDR table notice layout: " + path)
        header = b"\n".join(lines[1:end]) + b"\n"
        if digest(header) != expected:
            raise ValueError("CLDR source attribution differs: " + path)
        text = b"\n".join(line[2:].removeprefix(b" ") for line in lines[1:end]) + b"\n"
        result.append(path.encode("ascii") + b"\n" + text)
    data = b"\n".join(result)
    if digest(data) != SOURCE_WITNESSES["rune-i18n"][1]:
        raise ValueError("aggregate CLDR source attribution differs")
    return data


def required_crates(subject, platform):
    expected = {"rune", "rune-text-fonts", "rune-unicode", "rune-font"}
    if subject == "rune_bridge":
        expected |= {"rune-svg", "rune-highlights", "roxmltree", "rune-i18n"}
    if platform == "win64":
        expected |= {"rune-a11y", "rune-win32"}
    return expected


def project_root(rows, origins, subject):
    roots = [r for r in rows if r["name"] == subject]
    if len(roots) != 1:
        raise ValueError(f"expected exactly one project root: {subject}")
    row = roots[0]
    suffix = NATIVE_SUBJECTS[subject]
    expected = "bridge:" + suffix if suffix else "bridge"
    info = origins[(subject, row["version"])]
    manifest = host_path(row["manifest_path"]).resolve(strict=True)
    package = tomllib.loads(manifest.read_text(encoding="utf-8-sig"))["package"]
    if (row.get("source") is not None or info["origin"] != expected or manifest.name != "Cargo.toml"
            or package["name"] != subject or package["version"] != row["version"]
            or info.get("license") != PROJECT_SPDX or row.get("license") != PROJECT_SPDX
            or package.get("license") != PROJECT_SPDX):
        raise ValueError(f"{subject}: unexpected project origin or source license")
    if suffix:
        parts = Path(suffix).parts
        if manifest.parent.parts[-len(parts):] != parts or package.get("publish") is not False:
            raise ValueError(f"{subject}: root is not the recognized standalone demo")
        return manifest.parents[len(parts)]
    return manifest.parent


def license_choice(row, leaves):
    expr = row["license_expression"]
    name = row["name"]
    mit = []
    for path in sorted(set(row["notices"].values())):
        blob = b" ".join(leaves[path].lower().split())
        if all(marker in blob for marker in (b"permission is hereby granted", b"free of charge", b"without restriction")):
            mit.append(path)
    if not mit:
        raise ValueError(f"{name}: no attributable MIT text for selected license")
    witness = {"MIT": mit}
    if expr in MIT_OPTIONS or expr == "MIT":
        return "MIT", witness
    extra = AND_MATERIALS.get((name, expr))
    if not extra or not row["source"].startswith("rune:"):
        raise ValueError(f"{name}: unreviewed SPDX expression {expr!r}")
    identifier, filename = extra
    path = "notices/" + filename
    if path not in leaves:
        raise ValueError(f"{name}: missing required AND text {filename}")
    witness[identifier] = [path]
    return expr, witness


def collect_notices(inventories, upstream, project_licenses, *, subject="rune_bridge"):
    """Use actual component names; common licence texts are carried only once."""
    if not inventories or set(inventories) - NATIVE_TARGETS.keys() or subject not in NATIVE_SUBJECTS:
        raise ValueError(f"unrecognized native notice targets or subject: {subject}")
    upstream = Path(upstream).resolve(strict=True)
    leaves, components = {}, {}
    public = {}
    local = {}
    for platform, (inventory, portable) in inventories.items():
        if inventory.get("target") != NATIVE_TARGETS[platform] or portable.get("target") != NATIVE_TARGETS[platform]:
            raise ValueError(f"{platform}: dependency target mismatch")
        if any(data.get("subject", subject) != subject for data in (inventory, portable)):
            raise ValueError(f"{subject}: dependency subject mismatch")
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
        owning_root = project_root(local[platform], origins, subject)
        for row in sorted(local[platform], key=lambda x:(x["name"],x["version"])):
            name, ver = row["name"], row["version"]
            if not re.fullmatch(r"[a-zA-Z0-9._-]+",name) or not re.fullmatch(r"[a-zA-Z0-9.+_-]+",ver):
                raise ValueError("Invalid dependency identity")
            info = origins[(name,ver)]
            if name == subject:
                continue  # Validated above; project terms are packaged separately.
            if name == "rune-frame-meter" and info["origin"] == "bridge:crates/rune-frame-meter":
                helper = host_path(row["manifest_path"]).resolve(strict=True)
                if (row.get("source") is not None or info.get("license") != PROJECT_SPDX
                        or row.get("license") != PROJECT_SPDX
                        or helper != owning_root / "crates/rune-frame-meter/Cargo.toml"):
                    raise ValueError("unexpected project-owned frame meter identity")
                cargo = tomllib.loads(helper.read_text(encoding="utf-8-sig"))["package"]
                if (cargo["name"] != name or cargo["version"] != ver or cargo.get("publish") is not False
                        or cargo.get("license") != PROJECT_SPDX):
                    raise ValueError("frame meter manifest identity mismatch")
                continue
            manifest = host_path(row["manifest_path"]).resolve(strict=True)
            if manifest.name != "Cargo.toml":
                raise ValueError(f"{name}: expected Cargo.toml")
            location = manifest.parent
            engine = location.is_relative_to(upstream)
            if name in (set(NAMED_BY_COMPONENT) - {"roxmltree"}) | {"rune-win32"}:
                if not engine or location != upstream / "crates" / name:
                    raise ValueError(f"{name}: expected the named crate in the pinned Rune source")
            if not engine and row.get("source") is None:
                raise ValueError(f"{name}: unknown local dependency origin")
            src = "pinned Rune workspace" if engine else row["source"]
            if src != "pinned Rune workspace" and src != "registry+https://github.com/rust-lang/crates.io-index":
                raise ValueError(f"{name}: unreviewed external dependency origin")
            if info.get("license") != row.get("license"):
                raise ValueError(f"{name}: mismatched SPDX between compiler inventories")
            origin=info["origin"]
            if engine:
                if not origin.startswith("rune:"):
                    raise ValueError(f"{name}: missing Rune source identity")
                rev,sub=origin.removeprefix("rune:").split("/",1)
                if (not re.fullmatch(r"[a-f0-9]{40}",rev) or
                        (upstream/sub).resolve(strict=True)!=location):
                    raise ValueError(f"{name}: dependency differs from the verified Rune crate")
            else:
                if not origin.startswith(src+"#"):
                    raise ValueError(f"{name}: invalid registry source identity")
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
            if engine and name == "rune-i18n":
                def cldr_blob(rel):
                    canonical = subprocess.check_output(["git", "-C", str(upstream), "show", rev + ":" + rel])
                    if (upstream / rel).read_bytes().replace(b"\r\n", b"\n") != canonical:
                        raise ValueError("checked-out CLDR source differs from pinned Rune source")
                    return canonical
                text = cldr_source_notice(cldr_blob)
                dest = "notices/text/" + digest(text) + ".txt"
                leaves[dest] = text
                notices[SOURCE_WITNESSES[name][0]] = dest
                data_source = cldr_data_source_witness(rev, cldr_blob)
                dest = "notices/text/" + digest(data_source) + ".txt"
                leaves[dest] = data_source
                notices[CLDR_DATA_WITNESS[0]] = dest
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

    referenced = {ref for row, _ in components.values() for ref in row["notices"].values()}
    leaves = {dest: data for dest, data in leaves.items() if dest in referenced}
    source_revs = {row["source"].split(":", 1)[1].split("/", 1)[0] for row, _ in components.values()
                   if row["source"].startswith("rune:")}
    if len(source_revs) != 1:
        raise ValueError("inconsistent Rune copyright revision")
    rev = next(iter(source_revs))
    original = subprocess.check_output(["git", "-C", str(upstream), "show", rev + ":THIRD_PARTY_NOTICES.md"])
    text = original.decode("utf-8")
    headings = list(re.finditer(r"(?m)^## [0-9]+\. ([^\n]+)", text))
    which = [i for i, h in enumerate(headings) if h[1].startswith("Chromium Windows Cursor Bitmaps")]
    if len(which) != 1:
        raise ValueError("missing or ambiguous pinned Rune cursor attribution")
    i = which[0]
    excerpt = text[headings[i].start():headings[i+1].start() if i+1 < len(headings) else len(text)]
    leaves["notices/Rune-Cursors.md"] = (excerpt.rstrip().removesuffix("---").rstrip() + "\n").encode()

    selected = []
    for _, (row, platforms) in sorted(components.items()):
        name = row["name"]
        supplemental = []
        for source in NAMED_BY_COMPONENT.get(name, ()):
            # Preserve the upstream npm NOTICE's relative link to its LICENSE.md.
            dest = supplemental_path(source)
            leaves[dest] = reviewed_source(project_licenses, source)
            supplemental.append(dest)
        if name == "rune-highlights":
            dest = "notices/Highlights/LICENSE.md"
            leaves[dest] = leaves["notices/RuneHighlights-Apache-2.0.txt"]
            supplemental.append(dest)
        if name == "rune":
            supplemental.append("notices/Rune-Cursors.md")
        if name == "rune-win32" and not any(p.endswith("/rune-win32/LICENSE-MIT") for p in row["notices"]):
            raise ValueError("missing Microsoft notice for Win32 FFI adaptations")
        if name == "roxmltree":
            for key, named_file in (("LICENSE-APACHE", "roxmltree-APACHE-2.0.txt"), ("LICENSE-MIT", "roxmltree-MIT.txt")):
                if leaves.get(row["notices"].get(key)) != leaves["notices/" + named_file]:
                    raise ValueError(f"{name}: project copy differs from locked crate notice")
        selected_license, witness = license_choice(row, leaves)
        selected.append(dict(row, platforms=platforms, supplemental_notices=supplemental,
                             selected_license_expression=selected_license, selected_license_evidence=witness))

    platforms = sorted(inventories)
    for platform in platforms:
        present = {row["name"] for row in selected if platform in row["platforms"]}
        missing = required_crates(subject, platform) - present
        if missing:
            raise ValueError(f"{subject}/{platform}: missing expected runtime crates: {sorted(missing)}")
    leaves["notices/COMPONENTS.json"] = json_bytes({
        "format": 2, "subject": subject, "targets": {p: NATIVE_TARGETS[p] for p in platforms},
        "scope": "Normal Cargo libraries observed for this native subject and target; not a byte-level linker map. "
                 "Excludes build/dev/proc-macro-only and externally installed system components. "
                 "Project-owned portions and other files are not relicensed by this inventory; see NOTICE.",
        "components": selected,
        "additional_notices": sorted({p for row in selected for p in row["supplemental_notices"]}),
    })
    validate_notice_bundle(leaves, subject=subject, require_project=False)
    return leaves

def validate_notice_bundle(payload, *, subject=None, require_project=True, require_pascal=False):
    """Verify legal leaves from decompressed bytes, even if an outer manifest was regenerated."""
    def need(ok, message):
        if not ok:
            raise ValueError(message)
    def read_json(path):
        data = payload.get(path)
        need(isinstance(data, bytes), "missing notice inventory: " + path)
        def unique(rows):
            result = {}
            for key, value in rows:
                need(key not in result, "duplicate key in " + path)
                result[key] = value
            return result
        return json.loads(data, object_pairs_hook=unique)

    if require_project:
        for path in PROJECT_LICENSE_FILES:
            need(isinstance(payload.get(path), bytes) and payload[path], "missing project material: " + path)
        need(digest(payload["LICENSE"]) == LICENSE_SHA256, "official project license differs")
        need(b"Required Notice: Copyright (c) 2026 alexeydott (https://github.com/alexeydott)" in
             payload["NOTICE"].splitlines(), "required project attribution is missing")
    if require_pascal:
        c = read_json("notices/PASCAL-DATA.json")
        name = "Unicode-15-SpecialCasing.txt"
        path = "notices/" + name
        need(c.get("version") == "15.0.0" and c.get("license_expression") == "Unicode-DFS-2016"
             and c.get("derived_file") == "delphi/RuneMfcUpperSpecial.inc"
             and c.get("license_text") == path and c.get("license_sha256") == NOTICE_DIGESTS[name]
             and digest(payload.get(path, b"")) == NOTICE_DIGESTS[name], "incorrect Pascal Unicode 15 notice")
        expected_derived = "3634825d78ab6b58409c7898bc6304ff03101453eb91fac77a361dd8d4d4660d"
        need(c.get("derived_source_sha256") == expected_derived and c.get("input_sha256") ==
             "78b29c64b5840d25c11a9f31b665ee551b8a499eca6c70d770fcad7dd710f494", "incorrect Pascal Unicode source provenance")
        if c["derived_file"] in payload:
            need(digest(payload[c["derived_file"]]) == expected_derived, "unreviewed shipped Pascal Unicode mappings")
    index = read_json("notices/COMPONENTS.json")
    actual_subject = index.get("subject")
    need(index.get("format") == 2 and actual_subject in NATIVE_SUBJECTS
         and (subject is None or subject == actual_subject), "unexpected notice subject/format")
    platforms = index.get("targets", {})
    need(isinstance(platforms, dict) and platforms and all(NATIVE_TARGETS.get(k) == v for k,v in platforms.items()),
         "invalid notice targets")
    identities, references, supplemental = set(), set(), set()
    observed = {p: set() for p in platforms}
    for row in index["components"]:
        name, version = row["name"], row["version"]
        identity = name, version
        need(identity not in identities, "duplicate listed component")
        identities.add(identity)
        uses = row["platforms"]
        need(isinstance(uses, list) and uses and len(set(uses)) == len(uses) and set(uses) <= platforms.keys(),
             "invalid notice component targets")
        for p in uses:
            observed[p].add(name)
        for ref in row["notices"].values():
            match = re.fullmatch(r"notices/text/([0-9a-f]{64})\.txt", ref)
            need(match and isinstance(payload.get(ref), bytes) and digest(payload[ref]) == match[1],
                 "missing or corrupt source notice for " + name)
            references.add(ref)
        if name in SOURCE_WITNESSES:
            label, checksum = SOURCE_WITNESSES[name]
            need(row["notices"].get(label) == "notices/text/" + checksum + ".txt",
                 "missing pinned project-specific attribution: " + name)
        if name == "rune-i18n":
            label, checksum = CLDR_DATA_WITNESS
            need(row["notices"].get(label) == "notices/text/" + checksum + ".txt",
                 "missing pinned CLDR date and locale source provenance")
        expected = set()
        for filename in NAMED_BY_COMPONENT.get(name, ()):
            path = supplemental_path(filename)
            need(digest(payload.get(path, b"")) == NOTICE_DIGESTS[filename], "missing or corrupt named notice: " + path)
            expected.add(path)
        if name == "rune":
            p = "notices/Rune-Cursors.md"
            need(digest(payload.get(p,b"")) == CURSOR_SHA256, "missing or corrupt original cursor notice")
            expected.add(p)
        if name == "rune-highlights":
            p = "notices/Highlights/LICENSE.md"
            need(digest(payload.get(p,b"")) == NOTICE_DIGESTS["RuneHighlights-Apache-2.0.txt"], "missing Highlights license")
            expected.add(p)
        need(expected == set(row.get("supplemental_notices", ())), "incomplete supplemental scope: " + name)
        supplemental.update(expected)
        expr, witness = license_choice(row, payload)
        need(row.get("selected_license_expression") == expr and row.get("selected_license_evidence") == witness,
             "wrong license selection/evidence: " + name)
    for platform, names in observed.items():
        need(required_crates(actual_subject, platform) <= names, "incomplete components: " + platform)
    need(references == {p for p in payload if p.startswith("notices/text/")}, "unindexed dependency notice")
    need(supplemental == set(index.get("additional_notices", ())), "incomplete additional notice index")
