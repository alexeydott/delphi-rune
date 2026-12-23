"""Inventory runtime Rust dependencies on an exact target+feature resolution, for notices."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import tomllib


def sha(path):
    with Path(path).open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def write_json(path, obj):
    Path(path).write_text(json.dumps(obj, indent=2, sort_keys=True, ensure_ascii=False)+"\n",
                          encoding="utf-8", newline="\n")


def project_crate_origin(package, manifest, stage):
    # Only the reviewed, staged project-owned helper may bypass registry/upstream
    # attribution. A same-named external crate is not a project source.
    helper = (stage / "crates/rune-frame-meter/Cargo.toml").resolve()
    if (package["name"] == "rune-frame-meter" and package["source"] is None
            and manifest == helper):
        return "bridge:crates/rune-frame-meter"
    return None


def collect(metadata, selected, stage, upstream, engine, target, out, *, subject="rune_bridge", project_root=None):
    stage, upstream=Path(stage).resolve(strict=True), Path(upstream).resolve(strict=True)
    project_root=Path(project_root or stage).resolve(strict=True)
    allowed={"rune_bridge","rune-compare-native","rune-animation-native","rusigns-native"}
    if subject not in allowed:
        raise RuntimeError("Unknown native distribution subject")
    if subject!="rune_bridge" and stage!=project_root/"examples/rust"/subject:
        raise RuntimeError("Unexpected standalone source root")
    edges = {p["id"]: p["deps"] for p in metadata["resolve"]["nodes"]}
    packages = {p["id"]: p for p in metadata["packages"]}
    root = metadata["resolve"]["root"]
    if packages[root]["name"]!=subject or Path(packages[root]["manifest_path"]).resolve(strict=True)!=stage/"Cargo.toml":
        raise RuntimeError("Compiler metadata is for the wrong subject")
    if packages[root].get("source") is not None:
        raise RuntimeError("The subject is not owned project source")
    # The input is cargo metadata --filter-platform with release features. Only
    # walk ordinary library edges: tests, build scripts and host proc-macro-only
    # subtrees are not runtime libraries. Cross-check actual Cargo artifacts too.
    pending, visited = [root], set()
    while pending:
        ident = pending.pop()
        if ident in visited:
            continue
        p = packages[ident]
        if ident!=root and all("proc-macro" in t["kind"] or any(k in {"bin","test","example","bench","custom-build"}
                                                 for k in t["kind"]) for t in p["targets"]):
            continue
        visited.add(ident)
        pending.extend(e["pkg"] for e in edges[ident] if any(d["kind"] is None for d in e["dep_kinds"]))
    compiler = {e["package_id"] for e in selected if e["reason"] == "compiler-artifact" and
                e["profile"]["test"] is False and (set(e["target"]["kind"]) & {"lib","rlib","cdylib","dylib","staticlib"}
                or (e["package_id"]==root and "bin" in e["target"]["kind"]))}
    absent = visited - compiler
    if absent:
        # Metadata is a superset for some target-conditioned paths. These
        # records were not part of this link and are not represented as such.
        visited &= compiler
    if root not in visited or (subject=="rune_bridge" and not any(packages[k]["name"] == "rune-media-av" for k in visited)):
        raise RuntimeError("The compiler record does not contain its root and selected media provider")
    with (stage/"Cargo.lock").open("rb") as f:
        lock = tomllib.load(f)
    sums = {(p["name"], p["version"], p.get("source")):p.get("checksum") for p in lock["package"]}
    public, local = [], []
    for ident in sorted(visited, key=lambda x:(packages[x]["name"], packages[x]["version"], str(packages[x]["source"]))):
        p = packages[ident]; manifest = Path(p["manifest_path"]).resolve(strict=True)
        row = dict(name=p["name"], version=p["version"], license=p.get("license"),
                   source=p["source"], license_file=p.get("license_file"))
        local.append(dict(row, manifest_path=str(manifest)))
        if ident == root:
            origin = "bridge" if subject=="rune_bridge" else "bridge:examples/rust/"+subject
        elif project_origin := project_crate_origin(p, manifest, project_root):
            origin = project_origin
        elif manifest.is_relative_to(upstream):
            origin = f"rune:{engine}/"+manifest.parent.relative_to(upstream).as_posix()
        elif p["source"] and p["source"].startswith("registry+") and sums.get((p["name"], p["version"], p["source"])):
            origin = p["source"]+"#"+sums[p["name"], p["version"], p["source"]]
        else:
            raise RuntimeError(f"No reproducible origin for normal crate {p['name']}")
        public.append(dict(name=p["name"], version=p["version"], license=p.get("license"), origin=origin))
    write_json(out/"normal-dependencies.json", {"scope":"normal libraries observed by Cargo; excludes build/dev/proc-macro-only", "target":target, "packages":local})
    publish=out/"normal-dependencies-portable.json"
    write_json(publish, {"scope":"normal libraries observed by Cargo; excludes build/dev/proc-macro-only", "target":target, "packages":public})
    return {"normal_dependencies_sha256":sha(publish), "normal_dependencies_count":len(public)}
