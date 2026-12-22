"""Independent off-timing viewport oracle. No screenshots of the desktop/other processes."""

from pathlib import Path

from PIL import Image, ImageChops


def top_values(seq):
    # Closed form: each position changes upon the first K updates in every 4-operation cycle.
    counts = (1, 4, 40, 400)
    cycles, rem = divmod(seq, 4)
    return [
        ((cycles * sum(i < n for n in counts) + sum(i < n for n in counts[:rem])) % 2)
        == 1
        for i in range(400)
    ]


def get_img(path):
    with Image.open(path) as im:
        return im.convert("RGB")


def label_fit(im, dpi):
    """Catches missing/clipped final digits: 400 model IDs must yield 400 distinct nonempty glyph masks."""
    from hashlib import sha256

    signatures = set()
    empty = []
    right = []
    for i in range(400):
        row, col = divmod(i, 20)
        x = 30 + 44 * col
        y = 80 + 24 * row
        box = tuple(round(v * dpi / 96) for v in (x, y, x + 40, y + 20))
        ink = im.crop(box).convert("L").point(lambda v: 255 if v > 108 else 0)
        bounds = ink.getbbox()
        if bounds is None:
            empty.append(i)
        else:
            right.append(ink.width - bounds[2])
            # Normalize positional raster differences; the stimulus has stable A#### content.
            glyph = ink.crop(bounds)
            signatures.add((glyph.size, sha256(glyph.tobytes()).digest()))
    return {
        "pass_": not empty and len(signatures) == 400,
        "unique_nonempty_glyph_masks": len(signatures),
        "empty": empty,
        "minimum_right_margin_px": min(right, default=None),
    }


def check(folder, profile, dpi, sequence):
    folder = Path(folder)
    top = folder / "witness-scroll-top.png"
    legacy = False
    if not top.is_file():
        # Prior label traces: top returns to original iff every visible toggle bit is zero.
        if any(top_values(sequence)):
            return {"pass_": False, "reason": "no independent known top screenshot"}
        top = folder / "witness-0.png"
        legacy = True
    before, below, after = map(
        get_img, (top, folder / "witness-scrolled.png", folder / "witness-resize0.png")
    )
    if before.size != below.size or after.size != before.size:
        return {"pass_": False, "reason": "incompatible client sizes"}

    def sc(x):
        return round(x * dpi / 96)

    def box(i):
        y, x = divmod(i, 20)
        return tuple(
            sc(n) for n in (30 + 44 * x, 80 + 24 * y, 70 + 44 * x, 100 + 24 * y)
        )

    if profile == "labels":

        def mask(a, b):
            r, g, bb = ImageChops.difference(a, b).split()
            diff = ImageChops.lighter(ImageChops.lighter(r, g), bb)
            return [
                i for i in range(400) if sum(diff.crop(box(i)).histogram()[13:]) >= 3
            ]

        changed = mask(before, below)
        restore = mask(before, after)
        return {
            "pass_": len(changed) >= 380 and not restore,
            "method": "400 glyph-only boxes; no scrollbar, toolbar or window borders",
            "different_cells_at_bottom": len(changed),
            "unrestored_indices": restore,
            "legacy_known_baseline": legacy,
        }
    off, on = (41, 69, 98), (57, 81, 108)
    bits = top_values(sequence)
    errors = []
    nb = sum(bits)
    if nb < 300:
        return {
            "pass_": False,
            "reason": "top/bottom do not carry a distinctive sentinel pattern",
            "lit": nb,
        }
    for i, bit in enumerate(bits):
        x1, y1, x2, y2 = box(i)
        xy = ((x1 + x2) // 2, (y1 + y2) // 2)
        expected = on if bit else off
        if (
            before.getpixel(xy) != expected
            or below.getpixel(xy) != off
            or after.getpixel(xy) != expected
        ):
            errors.append(i)
    return {
        "pass_": not errors,
        "method": "all 400 centers match expected patterned top, all-A lower page, restored top",
        "different_tiles_expected": nb,
        "invalid_indices": errors,
    }
