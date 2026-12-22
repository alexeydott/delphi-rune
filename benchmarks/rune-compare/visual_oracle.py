"""Independent visual correctness gate for the default Rune Compare scene.

Use CLIENT-area PNGs (same size, DPI, scroll position zero), taken AFTER a
settled witness step and outside timed intervals. This checks which grid
cells changed, not glyph equivalence across graphics stacks or display FPS.
"""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageChops

CLIENT = (960, 600)
ROWS, COLS = 20, 20
STEP_COUNTS = (1, 4, 40, 400)

def cell_box(i, scale):
    r, c = divmod(i, COLS)
    x, y = 20 + 10 + c * 44, 80 + r * 24
    return tuple(round(v * scale) for v in (x, y, x + 40, y + 20))

def read(path):
    with Image.open(path) as im:
        return im.convert("RGB")

def check_pair(before, after, dpi, expected_count, threshold=12, min_pixels=3):
    scale = dpi / 96
    expected_size = tuple(round(v * scale) for v in CLIENT)
    if before.size != after.size or any(abs(a-b)>1 for a,b in zip(before.size, expected_size)):
        raise ValueError(f"mismatched client size: {before.size}, {after.size}, expected {expected_size}")
    if expected_count not in (0, *STEP_COUNTS):
        raise ValueError("invalid expected count")
    diff = ImageChops.difference(before, after)
    bands = diff.split()
    magnitude = ImageChops.lighter(ImageChops.lighter(*bands[:2]), bands[2])
    changed = {}
    for i in range(ROWS*COLS):
        crop = magnitude.crop(cell_box(i, scale))
        pixels = sum(crop.histogram()[threshold+1:])
        if pixels >= min_pixels:
            changed[i] = pixels
    expected = set(range(expected_count))
    actual = set(changed)
    return dict(pass_=actual==expected, expected_count=expected_count,
                actual_count=len(changed), missing=sorted(expected-actual),
                unexpected=sorted(actual-expected), changed_pixels=changed,
                client_px=before.size, dpi=dpi)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dpi", type=int, required=True)
    parser.add_argument("--out", type=Path)
    parser.add_argument("images", type=Path, nargs=5,
                        help="five settled client PNGs: before and after each of first four Step actions")
    args = parser.parse_args()
    if args.dpi <= 0:
        parser.error("DPI must be positive")
    images = [read(path) for path in args.images]
    checks = [check_pair(a,b,args.dpi,n) for a,b,n in zip(images,images[1:],STEP_COUNTS)]
    result = dict(pass_=all(x["pass_"] for x in checks), checks=checks,
                  note="within-implementation cell changes; not cross-framework pixel equality")
    data = json.dumps(result, indent=2)
    if args.out:
        with args.out.open("x", encoding="utf-8") as file:
            file.write(data)
    print(data)
    return 0 if result["pass_"] else 1

if __name__ == "__main__":
    raise SystemExit(main())
