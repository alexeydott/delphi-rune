"""Independent per-cell raster observations, with a predeclared spatial observability floor.

Does not inspect scene state, perform template alignment, downsample or fit a separate phase per cell.
A scalar/global image metric cannot qualify a dense workload.
"""


def resolution(grid, dpi):
    f = 20 / grid
    s = dpi / 96
    width, height, travel = 18 * f * s, 12 * f * s, 20 * f * s
    # At least two horizontally adjacent whole pixels and one complete row regardless
    # of the origin's fractional phase; also require distinct start/end positions.
    available = width >= 3.2 and height >= 2.1 and travel >= 3.5
    return {
        "available": available,
        "grid": grid,
        "width_px": width,
        "height_px": height,
        "motion_px": travel,
        "min_width_px": 3.2,
        "min_height_px": 2.1,
        "min_motion_px": 3.5,
        "method": "disjoint physical pixel lanes, measured peak-colour core pair and ink centroids",
    }


def inspect_dense(image, dpi, grid, bg):
    import numpy as np

    s, f, n = dpi / 96, 20 / grid, grid * grid
    res = resolution(grid, dpi)
    if not res["available"]:
        raise ValueError(f"actual resolution cannot qualify dense raster: {res}")
    rgb = np.asarray(image.convert("RGB"), dtype=np.int16)
    top = round(75 * s)
    arena = rgb[top:, :, :]
    dev = np.max(np.abs(arena - np.asarray(bg, dtype=np.int16)), axis=2)
    yy, xx = np.nonzero(dev >= 12)
    yy = yy + top
    col = np.floor(((xx + 0.5) / s - (30 - 3 * f)) / (44 * f)).astype(np.int32)
    row = np.floor(((yy + 0.5) / s - (90 - 6 * f)) / (24 * f)).astype(np.int32)
    inside = (col >= 0) & (col < grid) & (row >= 0) & (row < grid)
    outside = len(xx) - int(inside.sum())
    xx, yy = xx[inside], yy[inside]
    bins = (row[inside] * grid + col[inside]).astype(np.intp)
    c = rgb[yy, xx]
    # Lightest projected fill in the lane. The blue-channel signal is monotone
    # for both predeclared blend models, with positive contrast at alpha=.35.
    weight = np.maximum(0, c[:, 2] - bg[2]).astype(np.float64)

    def sums(values=None):
        return np.bincount(bins, weights=values, minlength=n)

    area = sums()
    mass = sums(weight)
    peak = np.zeros(n)
    np.maximum.at(peak, bins, weight)
    cx = sums((xx + 0.5) * weight) / np.maximum(mass, 1)
    cy = sums((yy + 0.5) * weight) / np.maximum(mass, 1)
    left = np.full(n, image.width, np.int32)
    right = np.full(n, -1, np.int32)
    up = np.full(n, image.height, np.int32)
    bottom = np.full(n, -1, np.int32)
    np.minimum.at(left, bins, xx)
    np.maximum.at(right, bins, xx)
    np.minimum.at(up, bins, yy)
    np.maximum.at(bottom, bins, yy)
    # Derive colour only from the actual plateau near the geometric centre.
    # An antialiased edge can therefore never stand in for the fully covered fill.
    bw, bh = res["width_px"], res["height_px"]
    hot = (
        (weight >= peak[bins] - 1)
        & (weight > 0)
        & (np.abs((xx + 0.5) - cx[bins]) <= bw / 2 - 0.32)
        & (np.abs((yy + 0.5) - cy[bins]) <= bh / 2 - 0.32)
    )
    # Scanline-adjacent full-colour samples for each *individual* object; the
    # two pixels must be in the same lane and row, with <=2/channel discrepancy.
    pair = (
        hot[:-1]
        & hot[1:]
        & (yy[:-1] == yy[1:])
        & (xx[1:] == xx[:-1] + 1)
        & (bins[:-1] == bins[1:])
        & (np.max(np.abs(c[:-1] - c[1:]), axis=1) <= 2)
    )
    nbr = np.bincount(bins[:-1][pair], minlength=n)
    # Y never moves. Every physical scanline wholly inside the prescribed
    # rectangle must show its interior; a shorter, otherwise correct rectangle
    # must not pass a generous bounding-box / integrated-ink tolerance.
    y0 = (90 + 24 * f * (np.arange(n) // grid)) * s
    ymin = np.ceil(y0 - 1e-7).astype(np.int32)
    ymax = np.floor(y0 + bh + 1e-7).astype(np.int32)  # exclusive
    full = (yy >= ymin[bins]) & (yy < ymax[bins])
    row_hot = (
        full
        & (weight >= np.maximum(2.0, peak[bins] * 0.955))
        & (np.abs((xx + 0.5) - cx[bins]) <= bw / 2 - 0.28)
    )
    row_pair = (
        row_hot[:-1]
        & row_hot[1:]
        & (yy[:-1] == yy[1:])
        & (xx[1:] == xx[:-1] + 1)
        & (bins[:-1] == bins[1:])
    )
    seen = np.unique(bins[:-1][row_pair] * image.height + yy[:-1][row_pair])
    rows_seen = np.bincount(seen // image.height, minlength=n)
    # Strong colour entirely outside the fixed vertical extent means an
    # oversized/shifted rectangle; subthreshold antialias fringes are allowed.
    outside_y = ((yy + 1 <= y0[bins] + 1e-7) | (yy >= y0[bins] + bh - 1e-7)) & (
        weight > 0.55 * peak[bins]
    )
    y_spill = np.bincount(bins[outside_y], minlength=n)
    vertical_ok = (rows_seen == (ymax - ymin)) & (y_spill == 0)
    # On a fully covered row a flat-fill rectangle of width W covers W pixels
    # (or floor/ceil W under integer rasterization). Check this independently
    # of the total-bbox tolerance. In sRGB or linear blending one channel may
    # be rounded near AA edges; keep .35 px for edge colour/threshold.
    effective_w = (
        np.bincount(bins[full], weights=weight[full], minlength=n)
        / np.maximum(peak, 1)
        / np.maximum(ymax - ymin, 1)
    )
    min_w = np.floor(bw + 1e-7) - 0.35
    max_w = np.ceil(bw - 1e-7) + 0.35
    # An isolated, weak AA pixel just outside the ideal vertical extent can
    # extend the thresholded bounding box by a whole row. Do not demand that
    # the rest of this *uncovered* row contain ink. Instead demand the full
    # width independently on every wholly covered row. A hole, short row or
    # oversized full row is still rejected, even if its neighbours compensate.
    row_ids, row_inverse = np.unique(
        bins[full] * image.height + yy[full], return_inverse=True
    )
    row_width = np.bincount(row_inverse, weights=weight[full]) / np.maximum(
        peak[row_ids // image.height], 1
    )
    bad_rows = np.bincount(
        row_ids[(row_width < min_w) | (row_width > max_w)] // image.height,
        minlength=n,
    )
    width_ok = (effective_w >= min_w) & (effective_w <= max_w) & (bad_rows == 0)
    rgb_mid = np.column_stack(
        [np.bincount(bins[hot], weights=c[hot, k], minlength=n) for k in range(3)]
    )
    rgb_mid = rgb_mid.astype(np.float64, copy=False)
    rgb_mid /= np.maximum(1, np.bincount(bins[hot], minlength=n))[:, None]
    ww, hh = right - left + 1, bottom - up + 1
    bx = 30 + 44 * f * (np.arange(n) % grid) + 9 * f
    by = 90 + 24 * f * (np.arange(n) // grid) + 6 * f
    x, y = cx / s - bx, cy / s - by
    # Two independent silhouette tests: overall bbox (including ghosts) and
    # filled area. Integer-edge/cpu and AA/gpu raster policies may differ by
    # one physical pixel on an edge; the same tolerance applies to all modes.
    # A true 3.375px interval can overlap FIVE pixels (two AA edges).
    # Do not use the occupancy of an AA-expanded bounding box as a proxy for
    # rectangularity: every fully covered row is checked above, and the mass,
    # extent, continuity and strong vertical spill checks stay independent.
    gaps = (yy[:-1] == yy[1:]) & (bins[:-1] == bins[1:]) & (xx[1:] - xx[:-1] > 1)
    connected = np.bincount(bins[:-1][gaps], minlength=n) == 0
    width_extent = (ww >= np.floor(bw + 1e-7)) & (ww <= np.ceil(bw - 1e-7) + 1)
    height_extent = (hh >= np.floor(bh + 1e-7)) & (hh <= np.ceil(bh - 1e-7) + 1)
    geom = (
        vertical_ok
        & width_ok
        & connected
        & width_extent
        & height_extent
        & (area > 0)
        & (np.abs(y) <= 0.74 / s)
        & (np.abs(mass / np.maximum(peak, 1) - bw * bh) <= 0.72 * (bw + bh) + 0.40)
    )
    out = [
        {
            "shape": bool(geom[i] and nbr[i]),
            "x": float(x[i]),
            "cy": float(y[i]),
            "rgb": rgb_mid[i].tolist(),
            "core": int(nbr[i]),
            "covered_y_rows": int(rows_seen[i]),
            "expected_y_rows": int(ymax[i] - ymin[i]),
            "effective_width_px": float(effective_w[i]),
            "bad_full_width_rows": int(bad_rows[i]),
            "px_tol_DIP": 0.67 / s,
            "reason": (
                "absent"
                if not area[i]
                else "shape/geometry"
                if not geom[i]
                else "no adjacent full-colour core"
                if not nbr[i]
                else None
            ),
        }
        for i in range(n)
    ]
    if outside:
        out[0] = {
            "shape": False,
            "reason": f"unexpected ink outside disjoint lanes ({outside}px)",
        }
    return out
