"""Black-box Win64 acceptance. Uses only Python's standard library and the public C ABI.

python tests/acceptance/visual_probe.py build/win64/rune_bridge.dll
Optionally preserve PNGs and a JSON report with --out target/visual-probe.
A run always uses a fresh subdirectory, never pre-existing screenshots.
"""

from __future__ import annotations

import argparse
import ctypes as C
import json
import struct
import subprocess
import tempfile
import threading
import zlib
from pathlib import Path


def require(condition, why):
    if not condition:
        raise AssertionError(why)


class Frame:
    def __init__(self, path, size):
        data = Path(path).read_bytes()
        require(data.startswith(b"\x89PNG\r\n\x1a\n"), "invalid PNG signature")
        pos, payload, ended = 8, bytearray(), False
        while pos + 12 <= len(data):
            (n,) = struct.unpack_from(">I", data, pos)
            kind = data[pos + 4 : pos + 8]
            body = data[pos + 8 : pos + 8 + n]
            require(len(body) == n and pos + n + 12 <= len(data), "truncated PNG chunk")
            (crc,) = struct.unpack_from(">I", data, pos + 8 + n)
            require(crc == zlib.crc32(kind + body), "PNG chunk CRC mismatch")
            if kind == b"IHDR":
                w, h, depth, typ, comp, filt, interlace = struct.unpack(
                    ">IIBBBBB", body
                )
                require(
                    (w, h) == size, f"wrong PNG dimensions {(w, h)}, expected {size}"
                )
                require(
                    depth == 8
                    and typ in (2, 6)
                    and (comp, filt, interlace) == (0, 0, 0),
                    "expected 8-bit RGB/RGBA noninterlaced PNG",
                )
                self.width, self.height, self.channels = w, h, 3 if typ == 2 else 4
            elif kind == b"IDAT":
                payload.extend(body)
            elif kind == b"IEND":
                require(n == 0 and pos + n + 12 == len(data), "invalid PNG end")
                ended = True
                break
            pos += n + 12
        require(ended and hasattr(self, "channels"), "missing PNG header or end")
        raw, ch = zlib.decompress(payload), self.channels
        stride = self.width * ch
        require(len(raw) == self.height * (stride + 1), "PNG scanline length mismatch")
        self.rows, prev = [], bytes(stride)
        for y in range(self.height):
            k = y * (stride + 1)
            f, row = raw[k], bytearray(raw[k + 1 : k + 1 + stride])
            require(f <= 4, "bad PNG filter")
            if f:
                for i in range(stride):
                    a, b = (row[i - ch] if i >= ch else 0), prev[i]
                    c = prev[i - ch] if i >= ch else 0
                    if f == 1:
                        pred = a
                    elif f == 2:
                        pred = b
                    elif f == 3:
                        pred = (a + b) // 2
                    else:
                        p = a + b - c
                        da, db, dc = abs(p - a), abs(p - b), abs(p - c)
                        pred = a if da <= db and da <= dc else b if db <= dc else c
                    row[i] = (row[i] + pred) & 255
            self.rows.append(row)
            prev = row

    def crop(self, box):
        x0, y0, x1, y1 = box
        return b"".join(
            row[x0 * self.channels : x1 * self.channels] for row in self.rows[y0:y1]
        )

    def bbox_rgb(self, rgb):
        xs, ys = [], []
        target = bytes(rgb)
        for y, row in enumerate(self.rows):
            for x in range(self.width):
                i = x * self.channels
                if row[i : i + 3] == target:
                    xs.append(x)
                    ys.append(y)
        return (min(xs), min(ys), max(xs) + 1, max(ys) + 1) if xs else None


def encode(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


class Bridge:
    def __init__(self, dll, path):
        self.dll, self.path, self.seq = C.CDLL(str(dll)), path, 0
        self.cb_type = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p, C.c_char_p, C.c_char_p)
        self.declare("rune_host_create", C.c_void_p, self.cb_type, C.c_void_p)
        self.declare("rune_host_destroy", C.c_int32, C.c_void_p)
        self.declare("rune_bridge_load_tree", C.c_int, C.c_void_p, C.c_char_p)
        self.declare(
            "rune_bridge_patch_edit", C.c_int, C.c_void_p, C.c_char_p, C.c_char_p
        )
        self.declare(
            "rune_bridge_push_text", C.c_int, C.c_void_p, C.c_char_p, C.c_char_p
        )
        self.declare(
            "rune_bridge_patch_list_items", C.c_int, C.c_void_p, C.c_char_p, C.c_char_p
        )
        self.declare(
            "rune_bridge_emit_test_event",
            C.c_int,
            C.c_void_p,
            C.c_char_p,
            C.c_char_p,
            C.c_char_p,
        )
        self.declare(
            "rune_bridge_render_headless_png",
            C.c_int,
            C.c_void_p,
            C.c_uint32,
            C.c_uint32,
            C.c_char_p,
        )

    def declare(self, name, restype, *argtypes):
        func = getattr(self.dll, name)
        func.restype, func.argtypes = restype, argtypes

    def render(self, h, name, size=(300, 160)):
        self.seq += 1
        path = self.path / f"{self.seq:03}_{name}.png"
        require(not path.exists(), "PNG test path reused")
        rc = self.dll.rune_bridge_render_headless_png(
            h, *size, str(path).encode("utf-8")
        )
        require(rc == 0, f"render returned {rc} for {name}")
        return Frame(path, size)

    def on_host(self, fn, callback=None):
        cb = self.cb_type(callback or (lambda *args: None))
        h = self.dll.rune_host_create(cb, 0xDEAD)
        require(h, "host was not created")
        try:
            return fn(h)
        finally:
            if self.dll.rune_host_destroy(h) != 0: raise RuntimeError("idle host was not consumed")

    def load(self, h, tree):
        rc = self.dll.rune_bridge_load_tree(h, encode(tree))
        require(rc == 0, f"load_tree returned {rc}")

    def reference(self, tree, name, size=(300, 160)):
        def draw(h):
            self.load(h, tree)
            return self.render(h, name, size)

        return self.on_host(draw)


def scene(edit="ALPHA", label="HELLO", item="APPLE", selected=False):
    return {
        "name": "Form",
        "kind": "form",
        "w": 300,
        "h": 160,
        "children": [
            {
                "name": "Editor",
                "kind": "edit",
                "x": 12,
                "y": 12,
                "w": 115,
                "h": 27,
                "text": edit,
            },
            {
                "name": "Caption",
                "kind": "label",
                "x": 12,
                "y": 52,
                "w": 128,
                "h": 27,
                "text": label,
            },
            {
                "name": "Choices",
                "kind": "list",
                "x": 150,
                "y": 12,
                "w": 135,
                "h": 78,
                "item_height": 30,
                "items": [{"key": "one", "text": item, "selected": selected}],
            },
            {
                "name": "Кнопка",
                "kind": "button",
                "x": 12,
                "y": 95,
                "w": 120,
                "h": 32,
                "text": "Go",
            },
        ],
    }


EDIT = (12, 12, 127, 39)
CAPTION = (12, 52, 140, 79)
ROW = (150, 12, 285, 42)


def check_group(bridge, group):
    b = bridge
    dll = b.dll
    if group == "glyphs":
        a = b.reference(scene(), "glyphs-a")
        bframe = b.reference(
            scene(edit="OMEGA", label="WORLD", item="GRAPE"), "glyphs-b"
        )
        for what, rect in (("edit", EDIT), ("label", CAPTION), ("list", ROW)):
            require(
                a.crop(rect) != bframe.crop(rect),
                f"{what}: same-length different words produce identical pixels",
            )
        empty = b.reference(scene(edit="", label="", item=""), "glyphs-empty")
        require(
            all(a.crop(r) != empty.crop(r) for r in (EDIT, CAPTION, ROW)),
            "empty/nonempty control has identical pixels",
        )
    elif group == "cyrillic":
        a = b.reference(scene(label="МАМА"), "cyr-mama")
        other = b.reference(scene(label="ПАПА"), "cyr-papa")
        empty = b.reference(scene(label=""), "cyr-empty")
        require(
            a.crop(CAPTION) != other.crop(CAPTION),
            "distinct Cyrillic words rendered as identical glyphs",
        )
        require(
            a.crop(CAPTION) != empty.crop(CAPTION), "Cyrillic caption rendered as blank"
        )
    elif group == "edit_revision":
        old = b.reference(scene(edit="ALPHA"), "edit-ref-old").crop(EDIT)
        wanted = b.reference(scene(edit="OMEGA"), "edit-ref-new").crop(EDIT)
        forced = b.reference(scene(edit="FORCE"), "edit-ref-force").crop(EDIT)
        require(
            len({old, wanted, forced}) == 3,
            "three independent reference words must be visually distinguishable",
        )

        def run(h):
            b.load(h, scene())
            rc = dll.rune_bridge_patch_edit(
                h, b"Editor", encode({"rev": 11, "text": "OMEGA"})
            )
            require(rc == 0, f"new edit rejected: {rc}")
            require(
                b.render(h, "edit-rev11").crop(EDIT) == wanted,
                "accepted rev=11 not rendered",
            )
            dll.rune_bridge_patch_edit(
                h, b"Editor", encode({"rev": 10, "text": "STALE"})
            )
            require(
                b.render(h, "edit-rev10-stale").crop(EDIT) == wanted,
                "old rev=10 replaced accepted rev=11",
            )
            rc = dll.rune_bridge_patch_edit(
                h, b"Editor", encode({"rev": 10, "text": "FORCE", "force": True})
            )
            require(rc == 0, f"forced edit rejected: {rc}")
            require(
                b.render(h, "edit-rev10-forced").crop(EDIT) == forced,
                "force did not reach rendered tree",
            )

        b.on_host(run)
    elif group == "list_patch":
        expected = b.reference(scene(item="GRAPE", selected=True), "list-ref").crop(ROW)
        other = b.reference(
            scene(item="GRAPE", selected=False), "list-ref-unselected"
        ).crop(ROW)
        require(expected != other, "list selection has no visible state")

        def run(h):
            b.load(h, scene(item="APPLE", selected=False))
            rc = dll.rune_bridge_patch_list_items(
                h,
                b"Choices",
                encode([{"key": "one", "text": "GRAPE", "selected": True}]),
            )
            require(rc == 0, f"list patch rejected: {rc}")
            require(
                b.render(h, "list-patch").crop(ROW) == expected,
                "list patch differs from independently authored reference row",
            )

        b.on_host(run)
    elif group == "queue_barrier":
        frames = {
            w: b.reference(scene(label=w), "queue-ref-" + w).crop(CAPTION)
            for w in ("WORLD", "HELLO")
        }
        require(
            frames["WORLD"] != frames["HELLO"],
            "queue oracle cannot distinguish control text",
        )

        def run(h):
            b.load(h, scene())
            for i, word in enumerate(("WORLD", "HELLO") * 5):
                rc = dll.rune_bridge_push_text(h, b"Caption", word.encode())
                require(rc == 0, f"text push returned {rc}")
                require(
                    b.render(h, "queue-" + str(i)).crop(CAPTION) == frames[word],
                    f"render overtook label update {i}",
                )

        b.on_host(run)
    elif group == "nested_scroll":
        magenta, lime = (219, 31, 159), (31, 219, 159)

        def scrolls(ox, oy, ix, iy):
            return {
                "name": "Form",
                "kind": "form",
                "w": 224,
                "h": 144,
                "children": [
                    {
                        "name": "Outer",
                        "kind": "scroll",
                        "x": 24,
                        "y": 16,
                        "w": 128,
                        "h": 100,
                        "axis": "both",
                        "scroll_x": ox,
                        "scroll_y": oy,
                        "children": [
                            {
                                "name": "Inner",
                                "kind": "scroll",
                                "x": 19,
                                "y": 17,
                                "w": 70,
                                "h": 44,
                                "axis": "both",
                                "scroll_x": ix,
                                "scroll_y": iy,
                                "children": [
                                    {
                                        "name": "Marker",
                                        "kind": "rect",
                                        "x": 8,
                                        "y": 13,
                                        "w": 16,
                                        "h": 10,
                                        "fill": "#db1f9fff",
                                    },
                                    {
                                        "name": "Clip",
                                        "kind": "rect",
                                        "x": 60,
                                        "y": 27,
                                        "w": 25,
                                        "h": 8,
                                        "fill": "#1fdb9fff",
                                    },
                                ],
                            }
                        ],
                    }
                ],
            }

        for offsets, expected_m, expected_l in (
            ((0, 0, 0, 0), (51, 46, 67, 56), (103, 60, 113, 68)),
            ((5, 7, 4, 6), (42, 33, 58, 43), (94, 47, 108, 55)),
        ):
            frame = b.reference(
                scrolls(*offsets), "nested-" + str(offsets[0]), (224, 144)
            )
            actual = (frame.bbox_rgb(magenta), frame.bbox_rgb(lime))
            require(
                actual == (expected_m, expected_l),
                f"nested scroll {offsets}: marker and clipped edge {actual} != {(expected_m, expected_l)}",
            )
            # A *visible* sibling triggers the initialized Kit snapshot runtime.
            # It must only change its own pixels, not either authored scroll axis
            # or clipping in the existing viewports.
            mixed = scrolls(*offsets)
            mixed["children"].append({"name": "Memo", "kind": "edit", "multiline": True,
                                       "x": 154, "y": 2, "w": 68, "h": 52, "text": "one\\ntwo"})
            with_memo = b.reference(mixed, "nested-memo-" + str(offsets[0]), (224, 144))
            require(with_memo.crop((0, 0, 153, 144)) == frame.crop((0, 0, 153, 144)),
                    f"visible memo changed adjacent scrolls at {offsets}")
            require(with_memo.crop((154, 2, 222, 54)) != frame.crop((154, 2, 222, 54)),
                    "the extended memo did not actually paint")
    elif group == "callback_utf8":
        got, signal = [], threading.Event()
        payload = encode({"text": "ёжик 汉字 🌍"})

        def cb(user, control, kind, data):
            got.append((user, control, kind, data))
            signal.set()

        def run(h):
            b.load(h, scene())
            rc = dll.rune_bridge_emit_test_event(
                h, "Кнопка".encode(), b"press", payload
            )
            require(rc == 0 and signal.wait(1), f"callback missing or rejected ({rc})")
            require(
                got == [(0xDEAD, "Кнопка".encode(), b"press", payload)],
                f"wrong callback data: {got}",
            )

        b.on_host(run, cb)
    else:
        raise ValueError(group)


GROUPS = (
    "glyphs",
    "cyrillic",
    "edit_revision",
    "list_patch",
    "queue_barrier",
    "nested_scroll",
    "callback_utf8",
)


def verify_demo_pixels(bridge, exe):
    """Run each real Delphi entry point on a fresh output and compare its words to an independently authored tree."""
    require(
        exe.parent.joinpath("rune_bridge.dll").resolve()
        == Path(bridge.dll._name).resolve(),
        "the tested DLL and demo EXE must be in the same directory",
    )
    for mode in ("direct", "fmx"):
        runtime = mode == "fmx"
        work = bridge.path / ("delphi-" + mode)
        work.mkdir()
        completed = subprocess.run(
            [str(exe)] + (["--fmx"] if runtime else []),
            cwd=work,
            capture_output=True,
            timeout=30,
            check=False,
        )
        require(
            completed.returncode == 0,
            f"Delphi {mode} exited {completed.returncode}: {completed.stderr.decode(errors='replace')}",
        )
        size = (640, 400)
        actual = Frame(
            work / ("fmx_preview.png" if runtime else "headless_preview.png"), size
        )
        ex, ey, ew, eh = (16, 80, 260, 34) if runtime else (16, 88, 300, 36)
        lx, ly, lw, lh = (24, 178, 580, 150) if runtime else (16, 140, 608, 220)
        expected = {
            "name": "Independent",
            "kind": "form",
            "w": 640,
            "h": 400,
            "children": [
                {
                    "name": "Edit",
                    "kind": "edit",
                    "x": ex,
                    "y": ey,
                    "w": ew,
                    "h": eh,
                    "text": "Ready",
                },
                {
                    "name": "Rows",
                    "kind": "list",
                    "x": lx,
                    "y": ly,
                    "w": lw,
                    "h": lh,
                    "item_height": 32,
                    "items": [
                        {"key": "1", "text": "Order 1", "detail": "Ready"},
                        {
                            "key": "2",
                            "text": "Order 2",
                            "detail": "Next",
                            "selected": True,
                        },
                    ],
                },
            ],
        }
        regions = [
            ("edited word", (ex + 4, ey + 4, ex + 110, ey + eh - 4)),
            ("first list row", (lx + 2, ly + 2, lx + 105, ly + 15)),
            ("second list row", (lx + 2, ly + 34, lx + 105, ly + 47)),
        ]
        if runtime:
            expected["children"].append(
                {
                    "name": "Header",
                    "kind": "rect",
                    "x": 16,
                    "y": 16,
                    "w": 608,
                    "h": 52,
                    "fill": "#22304aff",
                    "radius": 7,
                    "children": [
                        {
                            "name": "Title",
                            "kind": "label",
                            "x": 8,
                            "y": 8,
                            "w": 160,
                            "h": 32,
                            "text_color": "#f3f6faff",
                            "text": "Orders",
                        }
                    ],
                }
            )
            regions.append(("FMX title", (24, 27, 178, 53)))
        reference = bridge.reference(expected, mode + "-authored-reference", size)
        for word, region in regions:
            require(
                actual.crop(region) == reference.crop(region),
                f"Delphi {mode} {word} PNG differs from independent Unicode reference in {region}",
            )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dll", type=Path)
    parser.add_argument(
        "--out",
        type=Path,
        help="evidence directory (each run uses its own subdirectory)",
    )
    parser.add_argument(
        "--case",
        choices=GROUPS,
        action="append",
        help="run only this assertion group; repeatable",
    )
    parser.add_argument(
        "--demo-exe",
        type=Path,
        help="also run and verify the actual demo PNGs; EXE and DLL must be colocated",
    )
    args = parser.parse_args()
    exe = args.demo_exe.resolve(strict=True) if args.demo_exe else None
    dll = args.dll.resolve(strict=True)
    require(C.sizeof(C.c_void_p) == 8, "use 64-bit Python for the Win64 DLL")
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)
        dst = Path(tempfile.mkdtemp(prefix="run-", dir=args.out)).resolve()
        return execute(dll, dst, args.case or GROUPS, True, exe)
    with tempfile.TemporaryDirectory(prefix="rune-visual-") as tmp:
        return execute(dll, Path(tmp), args.case or GROUPS, False, exe)


def execute(dll, dst, groups, keep, exe=None):
    bridge = Bridge(dll, dst)
    results = {}
    for group in list(groups) + (["delphi_demo_pixels"] if exe else []):
        try:
            if group == "delphi_demo_pixels":
                verify_demo_pixels(bridge, exe)
            else:
                check_group(bridge, group)
        except (
            AssertionError,
            OSError,
            ValueError,
            zlib.error,
            subprocess.TimeoutExpired,
        ) as error:
            results[group] = {"ok": False, "message": str(error)}
        else:
            results[group] = {"ok": True}
        print(
            ("PASS " if results[group]["ok"] else "FAIL ")
            + group
            + ": "
            + results[group].get("message", "OK")
        )
    if keep:
        (dst / "report.json").write_text(
            json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8"
        )
        print("Evidence:", dst)
    return int(any(not row["ok"] for row in results.values()))


if __name__ == "__main__":
    raise SystemExit(main())
