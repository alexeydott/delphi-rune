"""Reproduce the six original Field Atlas landscapes and their Ribbon previews."""

import argparse
import base64
import bisect
import json
import math
import struct
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
STUDIES = [
    (
        "alpine",
        "Alpine dusk",
        "The last crest before night.",
        ["24364e", "7895a4", "f8ce90", "405b70", "233e55", "142a3e"],
    ),
    (
        "dunes",
        "Copper dunes",
        "Wind traces in the copper sand.",
        ["9d6c6d", "e1b794", "ffe1b0", "ac7861", "895653", "5a3842"],
    ),
    (
        "tidal",
        "Tidal pool",
        "A survey of the coast at low tide.",
        ["356477", "a4c4a7", "f0d39d", "578e89", "346d78", "264958"],
    ),
    (
        "midnight",
        "Midnight",
        "Looking north from the observatory.",
        ["222743", "806f99", "edc9a7", "494970", "333853", "20263f"],
    ),
    (
        "mesa",
        "Pink mesa",
        "Two mesas above a dry riverbed.",
        ["895f79", "e6b6ad", "ecd3a3", "aa6e78", "89576e", "5a3d57"],
    ),
    (
        "polar",
        "Polar lake",
        "Late sun over the inlet.",
        ["345473", "a6c2c6", "f8d6a5", "668ca1", "496988", "324b68"],
    ),
]


def chunk(kind, data):
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


def raster(i, p):
    w, h = 480, 250
    colors = [bytes.fromhex(c) for c in p]
    rows = []
    for y in range(h):
        weight = y / h
        sky = tuple(
            int(a * (1 - weight) + b * weight) for a, b in zip(colors[0], colors[1])
        )
        row = bytearray([0])
        for x in range(w):
            t = x / w
            ink = sky
            if ((x - (347 - i * 27)) ** 2 + (y - (68 + i * 4)) ** 2) < (
                31 + i % 3 * 3
            ) ** 2:
                ink = colors[2]
            for band, (base, amp) in enumerate([(133, 34), (161, 23), (197, 16)]):
                # Three independent silhouettes at different spatial scales.
                k = t * (3.3 - band * 0.33) + i * 0.12 + band * 0.45
                tri = 1 - abs((k % 1) * 2 - 1)
                yy = base - amp * tri + math.sin(t * 7 + i + band) * 12
                if y >= yy:
                    ink = colors[3 + band]
            row.extend(ink)
        rows.append(row)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
        + chunk(b"IEND", b"")
    )


def _linear(n):
    v = n / 255.0
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


_LINEAR = tuple(_linear(v) for v in range(256))
# Boundaries in sums of four linear-light samples; ties round upward.
_THRESHOLDS = tuple(4.0 * _linear(v + 0.5) for v in range(255))


def ribbon_thumbnail(source):
    """Halve our shipped, opaque, unfiltered RGB landscape with exact area coverage.

    Read the actual original PNG, not a crop or a second procedural rendering.
    Accept only the simple three-chunk shape produced by raster() above.
    """
    raw = source.read_bytes()
    ihdr = struct.pack(">IIBBBBB", 480, 250, 8, 2, 0, 0, 0)
    if (len(raw) < 57 or len(raw) > 2 * 1024 * 1024
            or raw[:8] != b"\x89PNG\r\n\x1a\n"
            or raw[8:33] != chunk(b"IHDR", ihdr) or raw[37:41] != b"IDAT"
            or raw[-12:] != chunk(b"IEND", b"")):
        raise ValueError(f"{source}: expected an original 480x250 Field Atlas RGB PNG")
    size = int.from_bytes(raw[33:37], "big")
    if len(raw) != 57 + size or raw[33:-12] != chunk(b"IDAT", raw[41:41 + size]):
        raise ValueError(f"{source}: invalid IDAT length or checksum")
    stride = 1 + 480 * 3
    stream = zlib.decompressobj()
    rgb = stream.decompress(raw[41:41 + size], stride * 250 + 1)
    if (len(rgb) != stride * 250 or not stream.eof or stream.unused_data
            or any(rgb[y * stride] for y in range(250))):
        raise ValueError(f"{source}: expected exactly 250 unfiltered scanlines")
    rows = bytearray()
    for y in range(0, 250, 2):
        top = y * stride + 1
        rows.append(0)
        for x in range(0, 480, 2):
            pos = top + x * 3
            for channel in range(3):
                i = pos + channel
                a, b = rgb[i], rgb[i + 3]
                c, d = rgb[i + stride], rgb[i + stride + 3]
                rows.append(a if a == b == c == d else bisect.bisect_right(
                    _THRESHOLDS, _LINEAR[a] + _LINEAR[b] + _LINEAR[c] + _LINEAR[d]))
    return (raw[:8] + chunk(b"IHDR", struct.pack(">IIBBBBB", 240, 125, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def make_originals():
    cards = []
    for i, (key, title, caption, p) in enumerate(STUDIES):
        b = raster(i, p)
        (HERE / (key + ".png")).write_bytes(b)
        if i < 3:
            cards.append(
                {
                    "key": key,
                    "title": title,
                    "caption": caption,
                    "ready": i == 0,
                    "png": base64.b64encode(b).decode(),
                }
            )
    (HERE / "sample.atlas.json").write_text(
        json.dumps(
            {"format": "rune-field-atlas", "version": 1, "cards": cards},
            ensure_ascii=False,
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--thumbs-only", action="store_true",
                        help="leave all full-size PNGs and sample.atlas.json untouched")
    if not parser.parse_args().thumbs_only:
        make_originals()
    for key, *_ in STUDIES:
        (HERE / f"atlas-thumb-{key}.png").write_bytes(ribbon_thumbnail(HERE / f"{key}.png"))
