"""Copy and verify only the authored, redistributable Ribbon Gallery files."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import stat
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "examples/pascal/RuneRibbonGallery/samples"
ALLOWLIST = Path(__file__).with_name("ribbon-demo-files.txt")


def plain(path: Path, *, directory=False) -> bool:
    info = path.lstat()
    return (not getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
            and ((stat.S_ISDIR if directory else stat.S_ISREG)(info.st_mode)))


def payload(source: Path, destination: Path, *, stage: bool) -> int:
    names = ALLOWLIST.read_text("ascii").splitlines()
    if (not names or len(set(names)) != len(names) or
            any(not re.fullmatch(r"ribbon-sample-[a-zA-Z0-9.-]+", n) for n in names)):
        raise ValueError("Invalid Ribbon sample allowlist")
    if not plain(source, directory=True):
        raise ValueError(f"Expected a real source directory: {source}")
    files = {}
    for name in names:  # Never enumerate untracked or generated source candidates.
        path = source / name
        if not plain(path) or path.stat().st_size > 4_000_000:
            raise ValueError(f"Expected a regular bounded sample: {name}")
        data = path.read_bytes()
        if path.suffix.lower() in (".xml", ".ribbonx"):
            text = data.decode("utf-8-sig")
            if "<!DOCTYPE" in text.upper() or ET.fromstring(text).tag.split("}")[-1] != "customUI":
                raise ValueError(f"Not an authored Ribbon layout: {name}")
        files[name] = data
    if stage:
        destination.mkdir(parents=True, exist_ok=True)
    if not plain(destination, directory=True):
        raise ValueError(f"Not a real Ribbon payload directory: {destination}")
    occupants = {p.name for p in destination.iterdir()}
    if occupants - files.keys():
        raise ValueError("Unexpected existing Ribbon payload (left untouched): " +
                         ", ".join(sorted(occupants - files.keys())))
    for name in occupants:
        if not plain(destination / name):
            raise ValueError(f"Not a regular staged sample: {name}")
    for name, data in files.items():
        dst = destination / name
        if stage and (name not in occupants or dst.read_bytes() != data):
            with tempfile.NamedTemporaryFile(dir=destination, delete=False) as output:
                tmp = Path(output.name)
            try:
                tmp.write_bytes(data)
                tmp.chmod(0o644)
                os.replace(tmp, dst)
            finally:
                tmp.unlink(missing_ok=True)
        if dst.read_bytes() != data:
            raise ValueError(f"Staged Ribbon data differs from its authored source: {name}")
    return len(files)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    action = ap.add_mutually_exclusive_group(required=True)
    action.add_argument("--stage", metavar="DIR", type=Path)
    action.add_argument("--verify-stage", metavar="DIR", type=Path)
    options = ap.parse_args()
    try:
        n = payload(SOURCE, options.stage or options.verify_stage, stage=options.stage is not None)
    except (OSError, UnicodeError, ValueError, ET.ParseError) as error:
        ap.exit(1, f"Ribbon Gallery payload rejected: {error}\n")
    print(f"Verified {n} allowlisted Ribbon Gallery files")
