#!/usr/bin/env python3
"""Stage and update LCL-only retail executables without replacing the native subject."""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import shutil
import tempfile
import os

import distribution_notices as licensing

MANIFEST = "RuneCurrent-SHA256SUMS.txt"
DEMOS = {"RuneHybridLcl", "RuneProjectionLcl"}


def regular(root, name):
    member = root / licensing.clean_member(name)
    if (member.is_symlink() or not member.is_file()
            or any(p.is_symlink() for p in member.parents if p.is_relative_to(root))):
        raise ValueError(f"Invalid managed retail member: {name}")
    return member


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def current(out):
    if not any(out.iterdir()):
        return {}
    if not (out / MANIFEST).is_file() or not (out / "notices/RETAIL.json").is_file():
        raise ValueError("Existing output has no verified retail license receipt; use build-linux.sh --lcl or an empty OUT_DIR.")
    table = licensing.read_manifest(out, MANIFEST)
    regular(out, MANIFEST)
    for name, expected in table.items():
        if digest(regular(out, name)) != expected:
            raise ValueError(f"Previous retail checksum differs: {name}")
    legal = set(licensing.verify_retail(out))
    known = set(licensing.linked_retail_subjects(out))
    if known - {"librune_bridge.so"}:
        raise ValueError("Unexpected non-Linux native subject in the LCL package")
    known |= {p.name for p in out.iterdir() if p.name in licensing.PASCAL_RETAIL and p.is_file()}
    if not (legal | known) <= set(table):
        raise ValueError("Previous retail manifest omits recognized binaries or notice members")
    return table


def prepare(out, scratch):
    if out.is_symlink() or scratch.is_symlink():
        raise ValueError("Redirected LCL retail directory")
    out = out.resolve(strict=True)
    stage = scratch / "prospective"
    table = current(out)
    stage.mkdir(exist_ok=False)
    for name in sorted(table):
        dest = stage / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(regular(out, name), dest)
    if table:
        shutil.copy2(regular(out, MANIFEST), scratch / "previous-manifest")


def replace_member(source, dest):
    """Use a unique sibling temporary file and preserve the executable mode."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(prefix=".lcl-pending-", dir=dest.parent, delete=False) as f:
        pending = Path(f.name)
    try:
        shutil.copy2(source, pending)
        os.replace(pending, dest)
    finally:
        pending.unlink(missing_ok=True)


def publish(out, scratch, demos, compiler_version, lcl_version):
    out = out.resolve(strict=True)
    stage = scratch / "prospective"
    previous = scratch / "previous-manifest"
    old = current(out)
    if previous.is_file() != bool(old) or (old and previous.read_bytes() != regular(out, MANIFEST).read_bytes()):
        raise ValueError("Retail output changed after LCL build preparation")
    compile_dir = scratch / "compiled"
    for name in demos:
        if name not in DEMOS:
            raise ValueError(f"Unexpected LCL retail binary: {name}")
        shutil.copy2(regular(compile_dir, name), stage / name)
    # No new native leaf: reuse exact subject evidence or initialize a Pascal-only package.
    licensing.install_retail(argparse.Namespace(out=stage, bundle=[], reuse_existing=bool(old), compiler_version=compiler_version, lcl_version=lcl_version))
    legal = set(licensing.verify_retail(stage))
    names = set(old) | set(demos) | legal
    if {p.relative_to(stage).as_posix() for p in stage.rglob("*") if p.is_file()} != names:
        raise ValueError("Unexpected prospective LCL package members")
    new = {name: digest(regular(stage, name)) for name in sorted(names)}
    (stage / MANIFEST).write_bytes("".join(f"{sha}  {name}\n" for name, sha in new.items()).encode("ascii"))

    changed = [name for name, sha in new.items() if old.get(name) != sha]
    for name in changed:
        dest = out / name
        if any(p.is_symlink() for p in dest.parents if p.is_relative_to(out)) or dest.is_symlink():
            raise ValueError(f"Redirected LCL retail member: {name}")
        if name not in old and dest.exists():
            raise ValueError(f"Unmanaged retail member conflicts with update: {name}")
    backup = scratch / "backup"
    backup.mkdir(exist_ok=False)
    saved = []
    try:
        for name in [*changed, MANIFEST]:
            dest = out / name
            existed = dest.exists()
            if existed:
                copy = backup / name
                copy.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(regular(out, name), copy)
            saved.append((name, existed))
            replace_member(regular(stage, name), dest)
        if current(out) != new:
            raise ValueError("Installed LCL retail payload differs from the verified prospective package")
    except BaseException:
        for name, existed in reversed(saved):
            dest = out / name
            if existed:
                replace_member(backup / name, dest)
            else:
                dest.unlink(missing_ok=True)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare", "publish"))
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--scratch", type=Path, required=True)
    parser.add_argument("--projection", action="store_true")
    parser.add_argument("--compiler-version")
    parser.add_argument("--lcl-version")
    args = parser.parse_args()
    try:
        if args.action == "prepare":
            prepare(args.out, args.scratch)
        else:
            demos = ["RuneHybridLcl"] + (["RuneProjectionLcl"] if args.projection else [])
            if not args.compiler_version or not args.lcl_version:
                parser.error("A retail LCL publication requires observed FPC and LCL versions")
            publish(args.out, args.scratch, demos, args.compiler_version, args.lcl_version)
    except (OSError, KeyError, ValueError) as error:
        parser.exit(1, f"Could not publish LCL retail package: {error}\n")


if __name__ == "__main__":
    main()
