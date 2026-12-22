"""Independent Win64 PNG tests: public C ABI, six FMX wrap modes, alpha and rejection.

Run: python tests/acceptance/atlas_image_modes.py build/win64/rune_bridge.dll
The non-symmetric RGBA fixture and expected samples are independent of the renderer.
"""

import ctypes as C
import json
import struct
import sys
import tempfile
import zlib
from pathlib import Path

from visual_probe import Bridge, require


def new_run(prefix):
    base = Path(__file__).resolve().parents[2] / "target" / "atlas-acceptance"
    base.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=prefix, dir=base))


def png_bytes(w=32, h=16):
    # Red | Blue | 50% green | transparent magenta. Transparent RGB must not bleed onto background.
    colors = [
        (234, 18, 47, 255),
        (22, 49, 224, 255),
        (31, 234, 58, 128),
        (254, 1, 206, 0),
    ]

    def part(n, b):
        return struct.pack(">I", len(b)) + n + b + struct.pack(">I", zlib.crc32(n + b))

    rows = [
        b"\x00" + b"".join(bytes(colors[min(3, (x * 4) // w)]) for x in range(w))
        for y in range(h)
    ]
    return (
        b"\x89PNG\r\n\x1a\n"
        + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
        + part(b"IDAT", zlib.compress(b"".join(rows)))
        + part(b"IEND", b"")
    )


BKG = (24, 43, 61)
RED = (234, 18, 47)
BLUE = (22, 49, 224)


def eq(a, b, t=2):
    return max(abs(x - y) for x, y in zip(a, b)) <= t


def pixel(f, x, y):
    return tuple(f.rows[y][f.channels * x : f.channels * x + 3])


def main(dll):
    out = new_run("image-")
    b = Bridge(dll, out)
    cb = b.dll
    data = png_bytes()
    a = C.create_string_buffer(data)
    envsize = (108, 104)
    steps = []
    b.declare(
        "rune_bridge_set_image_png",
        C.c_int,
        C.c_void_p,
        C.c_char_p,
        C.c_void_p,
        C.c_size_t,
    )
    b.declare("rune_bridge_validate_png", C.c_int, C.c_void_p, C.c_size_t)

    def run(h):
        require(cb.rune_bridge_validate_png(a, len(data)) == 0, "valid memory PNG")
        require(cb.rune_bridge_validate_png(a, 16) < 0, "truncated PNG accepted")
        steps.append("validate")

        def tree(m):
            return {
                "name": "form",
                "kind": "form",
                "w": 108,
                "h": 104,
                "fill": "#182b3d",
                "children": [
                    {
                        "name": "art",
                        "kind": "image",
                        "x": 20,
                        "y": 20,
                        "w": 64,
                        "h": 64,
                        "image_mode": m,
                    }
                ],
            }

        # origin, X/Y scales and outside-letterbox points for all six modes.
        cases = {
            "fit": [(25, 48), (42, 48), (60, 48), (79, 48), (25, 23)],
            "stretch": [(25, 23), (42, 23), (60, 23), (79, 23), (17, 23)],
            "original": [(23, 27), (31, 27), (39, 27), (47, 27), (58, 45)],
            "center": [(39, 50), (47, 50), (55, 50), (63, 50), (23, 23)],
            "place": [(39, 50), (47, 50), (55, 50), (63, 50), (23, 23)],
            "tile": [(55, 44), (63, 44), (71, 44), (79, 44), (15, 44)],
        }
        for mode, coords in cases.items():
            b.load(h, tree(mode))
            require(cb.rune_bridge_set_image_png(h, b"art", a, len(data)) == 0, mode)
            f = b.render(h, mode, envsize)
            got = [pixel(f, *xy) for xy in coords]
            red, blue, mix, clear, outside = got
            require(
                eq(red, RED) and eq(blue, BLUE) and eq(clear, BKG) and eq(outside, BKG),
                f"{mode} colors/origin/clip: {got}",
            )
            require(
                mix[0] < 65 and BKG[1] + 35 < mix[1] < 225 and abs(mix[2] - 60) < 25,
                f"{mode} partial alpha: {mix}",
            )
            steps.append(mode)
        stable = f.crop((20, 20, 84, 84))
        require(
            cb.rune_bridge_set_image_png(h, b"art", a, 16) < 0,
            "bad replacement accepted",
        )
        require(
            b.render(h, "failure_preserves", envsize).crop((20, 20, 84, 84)) == stable,
            "bad replacement changed old pixels",
        )
        steps.append("failed replacement unchanged")
        require(cb.rune_bridge_set_image_png(h, b"art", None, 0) == 0, "clear")
        f = b.render(h, "cleared", envsize)
        require(eq(pixel(f, 23, 27), BKG), "clear did not clear")
        steps.append("clear")

    try:
        b.on_host(run)
        print("PASS", steps)
    finally:
        (out / "checks.json").write_text(json.dumps(steps), encoding="utf-8")
        print(out)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
