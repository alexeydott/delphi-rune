"""Audit visible FPS labels against committed stage events. No screen/display FPS is inferred."""

import argparse
import bisect
import json
import re
from pathlib import Path

from animation_trace import trial_trace

FPS = re.compile(r"\b(\d+(?:[.,]\d+)?)\s+FPS\s+(?:drawn|painted)\b", re.IGNORECASE)
TOTAL = re.compile(r"\bframes\s+(\d+)\b", re.IGNORECASE)


def possible_rolling(draws, lo, hi, f):
    """Cover every change point, not just 2 endpoints: the count is not monotone."""
    left = bisect.bisect_left(draws, lo)
    right = bisect.bisect_right(draws, hi)
    old_left = bisect.bisect_left(draws, lo - f)
    old_right = bisect.bisect_right(draws, hi - f)
    points = {lo, hi, *draws[left:right], *(t + f for t in draws[old_left:old_right])}
    return {
        bisect.bisect_right(draws, t) - bisect.bisect_right(draws, t - f)
        for t in points
    }


def valid_total_window(draws, n, lo, hi):
    if n < 0 or n > len(draws):
        return None
    if n:
        lo = max(lo, draws[n - 1])
    if n < len(draws):
        hi = min(hi, draws[n] - 1)
    return (lo, hi) if lo <= hi else None


def audit(trace, driver):
    f = int(trace["meta"]["qpc_frequency"])
    mode = trace["meta"]["mode"]
    draws = [r[0] for r in trace["frame"]]
    if draws != sorted(draws):
        raise ValueError("nonmonotone stage trace")
    samples = sorted(
        (z for z in driver.get("foreground", []) if z.get("title")),
        key=lambda z: z["tick"],
    )
    mismatches = []
    checked = offsets = bridges = 0
    good_active = False
    quiet_zero = False
    previous = None
    last = None
    a, b = driver.get("measurement", [0, 0])
    idle = driver.get("idle", {}).get("after")
    for s in samples:
        match = FPS.search(s["title"])
        if not match:
            continue
        n = float(match.group(1).replace(",", "."))
        lo_read = s.get("title_read_begin", s["tick"])
        hi = s["tick"]
        is_current = a <= hi <= b
        is_quiet = bool(
            idle
            and idle[0] <= hi <= idle[1]
            and not any(idle[0] <= q < hi for q in draws)
        )
        if mode != "bridge":
            # 250 ms nominal title publication + 100 ms scheduler allowance; timestamps from same QPC domain.
            lo = lo_read - round(0.35 * f)
            possibles = possible_rolling(draws, lo, hi, f)
            valid = n in possibles
            checked += 1
            if not valid:
                mismatches.append(
                    {
                        "tick": hi,
                        "shown": n,
                        "allowed_range": [min(possibles), max(possibles)],
                        "reason": "rolling Drawn count",
                    }
                )
            if valid and n > 0 and is_current:
                good_active = True
            if valid and n == 0 and is_quiet:
                quiet_zero = True
        else:
            mt = TOTAL.search(s["title"])
            if not mt:
                continue
            total = int(mt.group(1))
            if (
                previous
                and previous["total"] != total
                and lo_read - previous["end"] <= 0.55 * f
            ):
                # A changed title was published after the last sample with the old value.
                bracket = valid_total_window(draws, total, previous["begin"], hi)
                offsets += 1
                if bracket is None:
                    mismatches.append(
                        {
                            "tick": hi,
                            "shown_total": total,
                            "reason": "published total not in committed Drawn trace during title-change bracket",
                        }
                    )
                if bracket and last:
                    delta = total - last["total"]
                    if delta > 0 and n > 0 and last["bracket"]:
                        l, h = last["bracket"]
                        elapsed_min = max(0, (bracket[0] - h) / f)
                        elapsed_max = (bracket[1] - l) / f
                        expected_min = delta / (n + 0.051)
                        expected_max = delta / max(0.00001, n - 0.051)
                        # If title observer missed a whole 0.9s publication, do not blame a per-bucket rate.
                        if elapsed_max < 1.75:
                            valid = max(elapsed_min, expected_min) <= min(
                                elapsed_max, expected_max
                            )
                            bridges += 1
                            checked += 1
                            if not valid:
                                mismatches.append(
                                    {
                                        "tick": hi,
                                        "shown": n,
                                        "delta_frames": delta,
                                        "elapsed_range_s": [elapsed_min, elapsed_max],
                                        "implied_duration_s": [
                                            expected_min,
                                            expected_max,
                                        ],
                                        "reason": "bucket FPS disagrees with traced Drawn count",
                                    }
                                )
                            if valid and is_current:
                                good_active = True
                last = {"total": total, "bracket": bracket}
            if n == 0 and is_quiet and total == bisect.bisect_right(draws, hi):
                quiet_zero = True
            previous = {"total": total, "begin": lo_read, "end": hi}
    status = (
        "inconsistent_with_sampling_bounds"
        if mismatches
        else (
            "consistent"
            if checked > 0 and good_active and quiet_zero
            else "inconclusive"
        )
    )
    return {
        "mode": mode,
        "status": status,
        "samples_with_title": len(samples),
        "checked_counts_or_rates": checked,
        "changed_total_checks": offsets,
        "independent_bucket_rate_checks": bridges,
        "active_nonzero_verified": good_active,
        "idle_zero_verified": quiet_zero,
        "examples": mismatches[:10],
        "mismatches": len(mismatches),
        "note": "Nonclient title timestamps bracket reads, not physical scanout. Rolling acceptance allows a 350ms publication lag; missed bucket or stale title is inconclusive, never recomputed as an invented exact sample.",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trial", type=Path)
    parser.add_argument("--out", type=Path)
    a = parser.parse_args()
    t, d = trial_trace(a.trial)
    r = audit(t, d)
    if a.out:
        with a.out.open("x", encoding="utf-8") as f:
            json.dump(r, f, indent=2, allow_nan=False)
    else:
        print(json.dumps(r, indent=2))
    return 0 if r["status"] == "consistent" else 2


if __name__ == "__main__":
    raise SystemExit(main())
