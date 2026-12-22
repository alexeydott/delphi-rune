"""Verify Rune Drawn / Delphi FMX Painted FPS against a saved CSV trace.

This verifies a trailing-second counter, not GPU time or display scanout.
"""

from __future__ import annotations

import argparse
from bisect import bisect_right
import csv
import hashlib
import json
from pathlib import Path


FRAME_KINDS = {"Drawn", "Painted"}


def inspect_trace(path: Path, require_idle: bool = False) -> dict:
    frames: list[int] = []
    kinds: set[str] = set()
    errors: list[str] = []
    borderline = 0
    sample_count = 0
    exact = 0
    last_sample = -1
    max_fps = 0
    saw_idle_after_activity = False
    clock_headers = 0
    with path.open(encoding="utf-8-sig", newline="") as stream:
        for i, record in enumerate(csv.reader(stream, strict=True), 1):
            if not record:
                continue
            tag = record[0]
            if tag in {"wall_ns", "clock"}:
                clock_headers += 1
            if tag == "frame" and len(record) >= 3 and record[2] in FRAME_KINDS:
                if len(record) < 4:
                    errors.append(f"line {i}: frame has no completion timestamp")
                    continue
                try:
                    ts = int(record[3])
                except ValueError:
                    errors.append(f"line {i}: invalid completion timestamp")
                    continue
                if ts < 0 or (frames and ts < frames[-1]):
                    errors.append(f"line {i}: frame completion clock went backwards")
                    continue
                frames.append(ts)
                kinds.add(record[2])
            elif tag == "fps":
                sample_count += 1
                try:
                    if len(record) != 5:
                        raise ValueError
                    at, start, shown, total = map(int, record[1:])
                except ValueError:
                    errors.append(f"line {i}: malformed FPS sample")
                    continue
                if min(at, start, shown, total) < 0 or at < last_sample or start > at:
                    errors.append(f"line {i}: invalid or nonmonotonic FPS window")
                    continue
                last_sample = at
                if abs(start - max(0, at - 1_000_000)) > 1:
                    errors.append(f"line {i}: not a trailing one-second window")
                if total != len(frames):
                    errors.append(f"line {i}: cumulative {total}, traced {len(frames)}")
                # A counted frame and a boundary can quantize to the same integer
                # microsecond. A start of zero is also the trace's clamped origin.
                lo = 0 if start == 0 else bisect_right(frames, start)
                hi = bisect_right(frames, at)
                n = hi - lo
                if n == shown:
                    exact += 1
                else:
                    least = max(0, bisect_right(frames, at - 1)
                                - (0 if start == 0 else bisect_right(frames, start + 1)))
                    most = bisect_right(frames, at + 1) - (
                        0 if start == 0 else bisect_right(frames, start - 1))
                    if least <= shown <= most:
                        borderline += 1
                    else:
                        errors.append(f"line {i}: displayed {shown}, independently counted {n}")
                if shown == 0 and max_fps > 0:
                    saw_idle_after_activity = True
                max_fps = max(max_fps, shown)
    if clock_headers != 1 or len(kinds) != 1 or not sample_count or not max_fps:
        errors.append("expected one clock, a single counted frame type, FPS samples and actual activity")
    if require_idle and not saw_idle_after_activity:
        errors.append("capture did not return to zero FPS after activity")
    return {
        "pass": not errors,
        "frame_kind": next(iter(kinds)) if len(kinds) == 1 else None,
        "counted_frames": len(frames),
        "fps_samples": sample_count,
        "exact_samples": exact,
        "timestamp_rounded_samples": borderline,
        "peak_drawn_or_painted_fps": max_fps,
        "saw_idle_after_activity": saw_idle_after_activity,
        "errors": errors,
    }


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("trace", type=Path)
    p.add_argument("--require-idle", action="store_true")
    args = p.parse_args()
    result = inspect_trace(args.trace, args.require_idle)
    with args.trace.open("rb") as stream:
        result["trace_sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
    print(json.dumps(result, indent=2))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())

