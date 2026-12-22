"""Shared identity/CLI contract for legacy and scalable animation workloads."""

import re

DEFAULT_GRID = 20
MAX_GRID = 160


def integer(value, label):
    if type(value) is int:
        return value
    if isinstance(value, str) and re.fullmatch(r"[0-9]+", value):
        return int(value)
    raise ValueError(f"{label} must be an unsigned integer")


def checked_grid(value):
    n = integer(value, "grid")
    if not DEFAULT_GRID <= n <= MAX_GRID:
        raise ValueError("grid must be 20..160")
    return n


def shape(meta):
    keys = "grid" in meta, "total" in meta
    if keys == (False, False):
        return 20, 400  # legacy protocol-1, which cannot describe another grid
    if not all(keys):
        raise ValueError("grid and total must be reported together")
    g = checked_grid(meta["grid"])
    total = integer(meta["total"], "total")
    if total != g * g:
        raise ValueError("total != grid squared")
    return g, total


def checked_count(value, grid):
    c = integer(value, "count")
    if not 1 <= c <= checked_grid(grid) ** 2:
        raise ValueError(f"count must be 1..{grid**2} for grid {grid}")
    return c


def cases(grids, specs):
    """Select a finite product; G:M targets one grid. Integer percentages round halves upwards."""
    gs = [checked_grid(g) for g in grids]
    if not gs or len(set(gs)) != len(gs):
        raise ValueError("empty or duplicate grid")
    if specs is None:
        return [(g, g * g) for g in gs]
    pairs = []
    for spec in map(str, specs):
        parts = spec.split(":")
        if len(parts) == 1:
            applicable, token = gs, parts[0]
        elif len(parts) == 2:
            g, token = checked_grid(parts[0]), parts[1]
            if g not in gs:
                raise ValueError(f"count targets unselected grid {g}")
            applicable = [g]
        else:
            raise ValueError("use M, P%, G:M or G:P%")
        for g in applicable:
            if token.endswith("%"):
                p = integer(token[:-1], "percent")
                if not 1 <= p <= 100:
                    raise ValueError("percent must be 1..100")
                c = (g * g * p + 50) // 100
            else:
                c = checked_count(token, g)
            if (g, c) in pairs:
                raise ValueError(f"duplicate count {c} for grid {g}")
            pairs.append((g, c))
    if any(not any(n == g for n, _ in pairs) for g in gs):
        raise ValueError("every grid needs at least one selected count")
    return pairs
