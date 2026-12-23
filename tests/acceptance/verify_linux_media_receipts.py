"""Validate the exact staged Linux library's three public-ABI media receipts."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys


def sha(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(directory: Path, library: Path):
    digest = sha(library)
    for scenario, policy in (("play", "auto"), ("bad-cursor", "auto"), ("cpu", "only")):
        reports = list((directory / scenario).glob("*/result.json"))
        require(len(reports) == 1, f"Missing unique {scenario} media report")
        report = reports[0]
        r = json.loads(report.read_text(encoding="utf-8"))
        require(r.get("passed") is True and r.get("library_sha256") == digest
                and r.get("policy") == policy, f"{scenario}: wrong distribution or policy")
        o = r["observations"]
        if scenario == "play":
            # The short probe checks that remap/resume did not restart at blue.
            # Teal may only begin after the probe finishes; it is independently
            # observed by the harness on the same window before the EOS readback.
            phases = o.get("explicit_resume_phases", [])
            require(o.get("remap_without_replay") is True
                    and o.get("blue_roi_pixels_changed", 0) >= 7
                    and isinstance(phases, list) and bool(phases)
                    and all(p in ("amber", "teal") for p in phases),
                    f"Missing real motion or correct resume: {o}")
            require(o.get("terminal_phase") == "teal"
                    and (report.parent / "teal.png").is_file()
                    and sha(report.parent / "teal.png") == o.get("terminal_image_sha256"),
                    "Missing verified post-resume physical teal frame")
            require(o.get("ended_ms", 0) >= 4800
                    and o.get("final_status") == "ended"
                    and o.get("final_transport") == "stopped"
                    and o.get("final_position_ms", 0) >= 4800
                    and 0 < o.get("explicit_resume_ms", 0) <= o.get("resumed_playing_ms", 0)
                    < o.get("ended_callback_ms", 0),
                    f"Missing causal resume/EOS readback: {o}")
            callbacks = r.get("status_callbacks", [])
            for timestamp, status in ((o["resumed_playing_ms"], "playing"),
                                      (o["ended_callback_ms"], "ended")):
                require(any(x.get("t_ms") == timestamp and x.get("kind") == "control_status"
                            and x.get("detail", {}).get("status") == status for x in callbacks),
                        f"Missing actual {status} callback at {timestamp}ms")
        elif scenario == "bad-cursor":
            require("past the end" in o.get("error", "") and o.get("duration_ms") == 5000
                    and o.get("position_ms") == 5000,
                    "Invalid cursor was not checked against the real decoded duration")
        else:
            require("GPU" in o.get("error", ""),
                    "CPU rejection did not report the video-surface limitation")
        print(scenario, digest, o, r["status_count"], "status callbacks")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: verify_linux_media_receipts.py evidence-dir exact.so")
    try:
        verify(Path(sys.argv[1]), Path(sys.argv[2]))
    except (ValueError, KeyError, OSError) as ex:
        raise SystemExit(str(ex)) from ex
