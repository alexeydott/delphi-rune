"""Stage or audit the Windows Field Atlas resources. Python stdlib only.

From the checkout: python -B ci/atlas_assets.py [--stage DIR | --verify-stage DIR]
DIR is the atlas-samples directory itself. Unknown files are never deleted.
"""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import struct
import tempfile
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[1]
KEYS = ("alpine", "dunes", "tidal", "midnight", "mesa", "polar")
CLIP = "observatory-transit.mp4"
# Byte-pinned source, not a path from imported user markup. Decode/track oracle:
# python -B tests/fixtures/generate_observatory_clip.py --verify (FFmpeg optional here).
CLIP_SHA = "8968f5079fc9869c932c2085caccfabd5ca0640b44f11fcd3508298aaa719789"
PNG = b"\x89PNG\r\n\x1a\n"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def is_link(path):
    if path.is_symlink():
        return True
    if not path.exists():
        return False
    return bool(getattr(path.lstat(), "st_file_attributes", 0)
                & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400))


def plain_path(path):
    for p in (path, *path.parents):
        require(not is_link(p), f"Atlas assets cannot use a link: {p}")
    return path


def file_bytes(path, limit):
    plain_path(path)
    require(path.is_file() and 0 < path.stat().st_size <= limit,
            f"Missing or out-of-range Atlas resource: {path}")
    return path.read_bytes()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def rgb_scanlines(data, dims, what):
    """Read these generated fixtures only, not a general PNG importer."""
    require(data.startswith(PNG), f"{what}: PNG signature")
    pos = 8
    chunks = []
    while pos < len(data):
        require(pos + 12 <= len(data), f"{what}: truncated chunk")
        n, kind = struct.unpack_from(">I4s", data, pos)
        end = pos + 8 + n
        require(end + 4 <= len(data), f"{what}: invalid chunk length")
        payload = data[pos + 8:end]
        crc, = struct.unpack_from(">I", data, end)
        require(zlib.crc32(kind + payload) & 0xFFFFFFFF == crc, f"{what}: CRC")
        chunks.append((kind, payload))
        pos = end + 4
    require([k for k, _ in chunks] == [b"IHDR", b"IDAT", b"IEND"]
            and chunks[-1][1] == b"", f"{what}: not a generated single-frame RGB PNG")
    require(chunks[0][1] == struct.pack(">IIBBBBB", *dims, 8, 2, 0, 0, 0),
            f"{what}: expected {dims[0]}x{dims[1]} RGB")
    stride = 1 + dims[0] * 3
    d = zlib.decompressobj()
    raw = d.decompress(chunks[1][1], stride * dims[1] + 1)
    require(d.eof and not d.unused_data and len(raw) == stride * dims[1],
            f"{what}: invalid pixels")
    require(not any(raw[y * stride] for y in range(dims[1])), f"{what}: unexpected scanline filter")
    return [raw[y * stride + 1:(y + 1) * stride] for y in range(dims[1])]


def verify_pixels(full, thumb, key):
    """Independent inverse-gamma area oracle: verify every output channel."""
    big = rgb_scanlines(full, (480, 250), key)
    small = rgb_scanlines(thumb, (240, 125), f"{key} thumbnail")
    linear = tuple(v / (255 * 12.92) if v <= 10 else ((v / 255 + 0.055) / 1.055) ** 2.4
                   for v in range(256))
    for y, row in enumerate(small):
        top, bottom = big[2 * y:2 * y + 2]
        for x in range(240):
            i = x * 6
            for c in range(3):
                a, b = top[i + c], top[i + 3 + c]
                d, e = bottom[i + c], bottom[i + 3 + c]
                if a == b == d == e:
                    expected = a
                else:
                    luma = (linear[a] + linear[b] + linear[d] + linear[e]) / 4
                    srgb = 12.92 * luma if luma <= 0.0031308 else 1.055 * luma ** (1 / 2.4) - 0.055
                    expected = int(255 * srgb + 0.5)
                if row[3 * x + c] != expected:
                    raise ValueError(f"{key}: wrong thumbnail pixel at {x},{y}, channel {c}")


def check_ribbon(xml):
    root = ET.fromstring(xml)
    galleries = [e for e in root.iter() if e.tag.rsplit("}", 1)[-1] == "gallery"
                 and e.get("id") == "studyGallery"]
    require(len(galleries) == 1, "Missing or duplicate studyGallery")
    entries = [e for e in galleries[0].iter() if e.tag.rsplit("}", 1)[-1] == "item"]
    require([(e.get("id"), e.get("tag")) for e in entries] == [(k, k) for k in KEYS],
            "Atlas Ribbon gallery IDs/tags do not match the six original studies in order")
    require(all((e.get("label") or "").strip() for e in entries), "Study must have a label")


def source_plan(project):
    """Map authored assets to installed names and check the owning Pascal unit."""
    demo = project / "assets"
    plan = {"atlas-ribbon.xml": demo / "atlas-ribbon.xml", "sample.atlas.json": demo / "sample.atlas.json"}
    clip = file_bytes(demo / CLIP, 128 * 1024)
    require(sha(clip) == CLIP_SHA, "Unexpected bytes in the known local observatory recording")
    owner = file_bytes(project / "RuneObservatory.pas", 256 * 1024).decode("utf-8-sig")
    require(f"ClipSha = '{CLIP_SHA}';" in owner, "Delphi owner and package disagree about the clip pin")
    plan[CLIP] = demo / CLIP
    xml = file_bytes(plan["atlas-ribbon.xml"], 1024 * 1024)
    check_ribbon(xml)
    doc = json.loads(file_bytes(plan["sample.atlas.json"], 12 * 1024 * 1024))
    require(doc.get("format") == "rune-field-atlas" and doc.get("version") == 1, "Wrong starter document")
    cards = doc.get("cards", [])
    require([c.get("key") for c in cards] == list(KEYS[:3]), "Wrong starter study IDs/order")
    originals = []
    thumbs = []
    for i, key in enumerate(KEYS):
        full_path, thumb_path = demo / f"{key}.png", demo / f"atlas-thumb-{key}.png"
        full = file_bytes(full_path, 2 * 1024 * 1024)
        thumb = file_bytes(thumb_path, 65536)
        verify_pixels(full, thumb, key)
        if i < len(cards):
            require(base64.b64decode(cards[i]["png"], validate=True) == full,
                    f"{key}: starter embeds a different image")
        plan[f"{key}.png"] = full_path
        plan[f"thumbs/{key}.png"] = thumb_path
        originals.append(sha(full))
        thumbs.append(sha(thumb))
    require(len(set(originals)) == len(set(thumbs)) == len(KEYS), "Duplicate study artwork")
    return plan


def contents(folder):
    plain_path(folder)
    if not folder.exists():
        return set()
    require(folder.is_dir(), f"Not a directory: {folder}")
    found = set()
    def visit(here):
        for p in here.iterdir():
            require(not is_link(p), f"Atlas stage contains a link: {p}")
            if p.is_file():
                found.add(p.relative_to(folder).as_posix())
            elif p.is_dir():
                require(p == folder / "thumbs", f"Unexpected Atlas subdirectory: {p}")
                visit(p)
            else:
                raise ValueError(f"Unexpected Atlas asset: {p}")
    visit(folder)
    return found


def verify_stage(folder, plan):
    actual = contents(folder)
    require(actual == set(plan),
            f"Atlas stage mismatch; missing={sorted(set(plan)-actual)}, extra={sorted(actual-set(plan))}")
    for name, src in plan.items():
        dest = folder / name
        require(dest.stat().st_size == src.stat().st_size and dest.read_bytes() == src.read_bytes(),
                f"Staged Atlas resource differs from the checked-in source: {name}")


def copy_stage(folder, plan):
    actual = contents(folder)
    require(actual <= set(plan), f"Unexpected files in Atlas stage, not deleting: {sorted(actual-set(plan))}")
    for name, src in plan.items():
        dest = plain_path(folder / name)
        dest.parent.mkdir(parents=True, exist_ok=True)
        if (not dest.exists() or dest.stat().st_size != src.stat().st_size
                or dest.read_bytes() != src.read_bytes()):
            # Replace the directory entry, not its contents: never overwrite an
            # unrelated hard-link target or silently leave a truncated image.
            scratch = None
            try:
                with tempfile.NamedTemporaryFile(dir=dest.parent, prefix=".atlas-",
                                                 suffix=".tmp", delete=False) as out:
                    scratch = Path(out.name)
                    with src.open("rb") as source:
                        shutil.copyfileobj(source, out)
                os.replace(scratch, dest)
            finally:
                if scratch is not None:
                    scratch.unlink(missing_ok=True)
    verify_stage(folder, plan)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    op = parser.add_mutually_exclusive_group()
    op.add_argument("--stage", type=Path, help="copy the verified resources to this atlas-samples directory")
    op.add_argument("--verify-stage", type=Path, help="read-only check of an already staged atlas-samples")
    args = parser.parse_args()
    plan = source_plan(ROOT / "examples" / "pascal" / "RuneGuiDemo")
    if args.stage:
        copy_stage(args.stage.absolute(), plan)
    elif args.verify_stage:
        verify_stage(args.verify_stage.absolute(), plan)
    print(f"PASS: {len(KEYS)} original 480x250 studies and 240x125 RGB Ribbon previews, "
          f"{len(KEYS)*240*125:,} thumbnail pixels, {len(plan)} Atlas resources")


if __name__ == "__main__":
    main()
