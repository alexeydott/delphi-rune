"""Summarize Rune's reported repaint plan, not pixel differences or physical scanout.

Input: a bridge RUNE_COMPARE_CAPTURE_DAMAGE=1 render sidecar, collected separately
from timing. Coordinates in Rune's plan are view points. Join strictly on the emitted
application marker AND Rune's native frame sequence; clip/union at physical pixels.
"""
from __future__ import annotations

import argparse
import csv
import math
import sys
from pathlib import Path


def bounds_px(x: float, y: float, w: float, h: float, scale: float):
    if not all(map(math.isfinite, (x, y, w, h, scale))) or min(w, h) < 0 or scale <= 0:
        raise ValueError("invalid physical rectangle")
    # Rune supplied bounds, converted integer pixels -> DIP: recover inclusive/
    # exclusive endpoints rather than independently rounding widths at high DPI.
    return tuple(math.floor(n * scale + 0.5) for n in (x, y, x + w, y + h))


def clip(a, b):
    return max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3])


def area(a):
    return max(0, a[2] - a[0]) * max(0, a[3] - a[1])


def union(rects, region):
    """Integer-pixel area of a union of half-open rectangles inside region."""
    events = []
    for r in rects:
        x0, y0, x1, y1 = clip(r, region)
        if x1 > x0 and y1 > y0:
            events.extend([(x0, 1, y0, y1), (x1, -1, y0, y1)])
    from collections import Counter
    active = Counter()
    total = prev = 0
    for x, change, y0, y1 in sorted(events):
        if x != prev:
            length, last = 0, None
            for lo, hi in sorted(active):
                lo = lo if last is None else max(last, lo)
                length += max(hi - lo, 0)
                last = hi if last is None else max(last, hi)
            total += (x - prev) * length
            prev = x
        active[(y0, y1)] += change
        if not active[(y0, y1)]:
            del active[(y0, y1)]
    return total


def analyze(rows, roi=None):
    """Returns per-encoded-frame rows. A missing plan stays 'unreported'."""
    meta, frames, plans, raw = {}, {}, {}, {}
    for z in rows:
        if not z:
            continue
        if z[0] == "meta":
            if z[1] in meta and meta[z[1]] != z[2]:
                raise ValueError("inconsistent metadata")
            meta[z[1]] = z[2]
        elif z[0] == "error":
            raise ValueError("incomplete render trace: " + ",".join(z[1:]))
        elif z[0] == "frame" and z[2] == "encoded":
            seq, host = int(z[1]), int(z[8])
            if host in frames:
                raise ValueError("duplicate host frame")
            tick, w, h, dpi = map(int, z[3:7])
            if min(tick, w, h, dpi) <= 0:
                raise ValueError("invalid frame geometry")
            frames[host] = seq, tick, w, h, dpi
        elif z[0] in ("damage_geometry", "damage_rect"):
            key = int(z[1]), int(z[2])
            if z[0] == "damage_rect":
                if len(z) != 7:
                    raise ValueError("bad damage rectangle")
                raw.setdefault(key, []).append(tuple(map(float, z[3:])))
            else:
                if key in plans:
                    raise ValueError("duplicate damage plan")
                plans[key] = z[3], z[4] if len(z) > 4 else ""
    if meta.get("diagnostic_damage") != "1":
        raise ValueError("expected separate diagnostic_damage=1 trace, not timed results")
    if not frames:
        raise ValueError("no encoded frames")
    if not (plans.keys() | raw.keys()) <= {(seq, host) for host, (seq,*_) in frames.items()}:
        raise ValueError("damage plan names different frame or snapshot")
    result = []
    for host, (seq, tick, w, h, dpi) in sorted(frames.items()):
        key = seq, host
        kind, payload = plans.get(key, ("unreported", ""))
        source = raw.get(key, ())
        client = 0, 0, w, h
        region = client if roi is None else clip(client, bounds_px(*roi, dpi / 96.0))
        cpx, rpx = w*h, area(region)
        c = r = ""
        if kind == "whole":
            if source:
                raise ValueError("whole frame also has rectangles")
            c, r = cpx, rpx
        elif kind == "rects":
            if len(source) != int(payload):
                raise ValueError("rectangle count mismatch")
            rects = [bounds_px(*rect, dpi/96.0) for rect in source]
            c = union(rects, client)
            r = c if region == client else union(rects, region)
        elif kind not in ("unknown", "unreported") or source:
            raise ValueError("unsupported or missing plan with rectangles")
        result.append(dict(seq=seq, host_frame=host, encoded_qpc=tick, width_px=w,
            height_px=h, dpi=dpi, plan=kind, rect_count=len(source) if kind=="rects" else "",
            client_redrawn_px=c, client_px=cpx, client_redrawn_pct="" if c=="" else 100*c/cpx,
            roi_redrawn_px=r, roi_px=rpx, roi_redrawn_pct="" if r=="" or rpx==0 else 100*r/rpx,
            whole_reason=payload if kind=="whole" else ""))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    parser.add_argument("--roi", nargs=4, type=float, metavar=("X","Y","W","H"),
                        help="additional physical-window ROI expressed in client DIP")
    parser.add_argument("--out", type=Path, help="write a new CSV; default stdout")
    args = parser.parse_args()
    with args.trace.open(encoding="utf-8-sig", newline="") as stream:
        rows = analyze(csv.reader(stream), args.roi)
    out = sys.stdout if args.out is None else args.out.open("x", encoding="utf-8", newline="")
    try:
        w=csv.DictWriter(out, list(rows[0])); w.writeheader(); w.writerows(rows)
    finally:
        if out is not sys.stdout:
            out.close()


if __name__ == "__main__":
    main()
