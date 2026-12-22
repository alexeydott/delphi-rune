"""Reproduce the six original Field Atlas landscape thumbnails (standard library)."""

import base64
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


if __name__ == "__main__":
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
