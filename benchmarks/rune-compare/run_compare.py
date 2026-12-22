"""Independent three-process GUI benchmark: one isolated owned window per balanced trial.
Example: python -B run_compare.py run --project-root D:/projects/externals/rune-fmx --bin <verified-bin> --out <new-folder>
"""

import argparse
import datetime
import hashlib
import importlib.util
import json
import os
import random
import sys
import traceback
from pathlib import Path

from analysis_core import from_dir, quantiles

HERE = Path(__file__).resolve().parent
MATRIX = [
    "fmx-cpu",
    "bridge-cpu",
    "rune-cpu",
    "fmx-default",
    "bridge-auto",
    "rune-auto",
]
NAMES = {
    "fmx": "RuneCompareFmx.exe",
    "bridge": "RuneCompareBridge.exe",
    "rune": "RuneCompareNative.exe",
}


def jsonfile(path, obj):
    path.write_text(json.dumps(obj, indent=2, ensure_ascii=False), encoding="utf-8")


def comparison(reports):
    """Preserve each process; never pool per-operation outliers across unlike stages/frameworks."""
    groups = {}
    for r in reports:
        if "measured_counts" not in r:
            continue
        groups.setdefault((r.get("profile", "labels"), r["backend_class"]), []).append(
            r
        )
    out = {}
    for (profile, backend), rows in groups.items():
        by_mode = {m: [r for r in rows if r["mode"] == m] for m in NAMES}
        dims = {tuple(tuple(d) for d in r["measured_geometry"]) for r in rows}
        sizes = {r["measured_counts"].get("sent", 0) for r in rows}
        adapters = {r.get("adapter_identity") for r in rows}
        identities = {
            m: len(
                {(r.get("exe_sha256"), tuple(r.get("bridge_sha256", []))) for r in rs}
            )
            == 1
            and all(r.get("exe_sha256") for r in rs)
            for m, rs in by_mode.items()
        }
        unique = all(
            len({r["trial"] for r in rs}) == len(rs) for rs in by_mode.values()
        )
        cfg = {json.dumps(r.get("driver_contract"), sort_keys=True) for r in rows}
        same_gpu = backend != "hardware-gpu" or (
            len(adapters) == 1 and None not in adapters
        )
        gates = (
            unique
            and all(identities.values())
            and len(cfg) == 1
            and same_gpu
            and backend in ("cpu", "hardware-gpu")
            and all(len(rs) >= 3 for rs in by_mode.values())
            and len({len(rs) for rs in by_mode.values()}) == 1
            and len(dims) == 1
            and len(sizes) == 1
            and all(r["comparison_eligible"] for r in rows)
        )
        out[profile + "-" + backend] = {
            "three_mode_measurement_eligible": gates,
            "same_actual_gpu_or_cpu": same_gpu,
            "recorded_adapters": sorted(a for a in adapters if a),
            "exact_runner_contract_shared": len(cfg) == 1,
            "one_binary_version_per_mode": identities,
            "unique_trial_ids": unique,
            "per_mode_build_ms": {
                m: quantiles(
                    [r["build_ms"] for r in rs if r.get("build_ms") is not None]
                )
                for m, rs in by_mode.items()
            },
            "trials_by_mode": {m: len(rs) for m, rs in by_mode.items()},
            "rows": [
                {
                    "mode": r["mode"],
                    "trial": r["trial"],
                    "actual_backend": r["actual_backend"],
                    "valid": r["valid_cell_operations"],
                    "eligible": r["comparison_eligible"],
                    "stage": r["frame_stage"],
                    "build_ms": r["build_ms"],
                    "measured": r["measured_counts"],
                    "dirty100_mutation_ms": r["by_operation"]
                    .get("dirty100", {})
                    .get("mutation_ms"),
                }
                for r in rows
            ],
        }
    return {
        "groups": out,
        "note": "No combined FPS ranking: painted is not encoded; neither proves display/presentation. See per-op percentiles in each report.",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    rep = sub.add_parser(
        "report", help="offline recomputation from raw CSV and driver JSON"
    )
    rep.add_argument("trial", type=Path)
    rep.add_argument("--out", type=Path)
    run = sub.add_parser("run")
    run.add_argument(
        "--out",
        type=Path,
        required=True,
        help="new output directory; never overwritten",
    )
    run.add_argument("--project-root", type=Path)
    run.add_argument("--oracle-dir", type=Path)
    run.add_argument("--bin", type=Path, default=HERE)
    run.add_argument("--fmx-exe", type=Path)
    run.add_argument("--bridge-exe", type=Path)
    run.add_argument("--rune-exe", type=Path)
    run.add_argument(
        "--profiles",
        nargs="+",
        choices=["labels", "tiles"],
        default=["labels", "tiles"],
    )
    run.add_argument(
        "--posted-wheel",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="FMX opt-in addressed wheel hit route; never sets scroll position directly",
    )
    run.add_argument("--bridge-dll", type=Path)
    run.add_argument("--modes", nargs="+", choices=MATRIX+["fmx-auto","fmx-gpu","bridge-gpu","rune-gpu"], default=MATRIX)
    run.add_argument(
        "--desktop",
        choices=["visible", "private"],
        default="private",
        help="private is functional only; visible never sends desktop-global input",
    )
    run.add_argument("--repeats", type=int, default=1)
    run.add_argument(
        "--cycles", type=int, default=20, help="one input of each kind per cycle"
    )
    run.add_argument("--warmup-cycles", type=int, default=4)
    run.add_argument("--period-ms", type=float, default=125)
    run.add_argument("--hold-ms", type=float, default=45)
    run.add_argument("--budget-ms", type=float, default=16.667)
    run.add_argument("--startup-ms", type=float, default=2200)
    run.add_argument("--settle-ms", type=float, default=250)
    run.add_argument("--interaction-ms", type=float, default=1800)
    run.add_argument(
        "--interaction-repeats",
        type=int,
        default=2,
        help="paired bottom/top or large/normal viewport",
    )
    run.add_argument("--idle-ms", type=float, default=1500)
    run.add_argument("--seed", type=int, default=92301)
    a = parser.parse_args()
    if a.cmd == "report":
        obj = from_dir(a.trial)
        if a.out:
            with a.out.open("x", encoding="utf-8") as f:
                json.dump(obj, f, indent=2)
        else:
            print(json.dumps(obj, indent=2))
        return 0 if obj["all_required_workloads_verified"] else 2
    if os.name != "nt" or sys.maxsize < 2**32:
        parser.error("run requires Windows 64-bit Python")
    import math

    for v in (
        "repeats",
        "cycles",
        "warmup_cycles",
        "period_ms",
        "hold_ms",
        "budget_ms",
        "startup_ms",
        "settle_ms",
        "interaction_ms",
        "interaction_repeats",
        "idle_ms",
    ):
        if not math.isfinite(getattr(a, v)) or getattr(a, v) <= 0:
            parser.error(v + " must be finite and positive")
    if a.period_ms <= a.hold_ms:
        parser.error("period must exceed hold")
    if len(set(a.profiles)) != len(a.profiles):
        parser.error("duplicate profile")
    if len(set(a.modes)) != len(a.modes):
        parser.error("duplicate mode")
    a.out = a.out.resolve()
    root = a.project_root or next(
        (
            p
            for p in (HERE, *HERE.parents)
            if (p / "tests" / "acceptance" / "native_gui_probe.py").is_file()
        ),
        None,
    )
    if (
        not root
        or not (root / "tests" / "acceptance" / "native_gui_probe.py").is_file()
    ):
        parser.error("supply --project-root containing tests/acceptance helpers")
    oracle = a.oracle_dir or next(
        (
            p
            for p in (HERE, HERE.parent / "oracle", root / "benchmarks" / "compare")
            if (p / "visual_oracle.py").is_file()
        ),
        None,
    )
    if not oracle:
        parser.error("supply --oracle-dir containing visual_oracle.py")
    sys.path.insert(0, str(root / "tests" / "acceptance"))
    sys.path.insert(0, str(oracle))

    for module in ("PIL", "visual_oracle", "tile_oracle", "native_gui_probe"):
        if importlib.util.find_spec(module) is None:
            parser.error("benchmark dependency missing: " + module)
    if os.environ.get("RUNE_COMPARE_CAPTURE_DAMAGE") == "1":
        parser.error(
            "clear RUNE_COMPARE_CAPTURE_DAMAGE for the timing driver; diagnostic clone overhead is not part of this workload"
        )
    from win_driver import trial

    exes = {}
    dll = (a.bridge_dll or a.bin / "rune_bridge.dll").resolve()
    for name in a.modes:
        m = name.split("-")[0]
        p = (getattr(a, m + "_exe") or a.bin / NAMES[m]).resolve()
        if not p.is_file():
            parser.error("executable missing: " + str(p))
        exes[m] = p
        if m == "bridge" and not dll.is_file():
            parser.error("bridge DLL missing: " + str(dll))
    a.out.mkdir(parents=True, exist_ok=False)
    order = a.modes[:]
    random.Random(a.seed).shuffle(order)
    plan = []
    for i in range(a.repeats):
        # Rotation avoids fixed position confounding; reversal alone only balances two positions.
        off = i % len(order)
        rnd = order[off:] + order[:off]
        if (i // len(order)) % 2:
            rnd = list(reversed(rnd))
        plan += [
            (i + 1, mode, profile)
            for mode in rnd
            for profile in (a.profiles if i % 2 == 0 else list(reversed(a.profiles)))
        ]
    sourcefiles = [
        *(
            HERE / n
            for n in (
                "run_compare.py",
                "win_driver.py",
                "scroll_images.py",
                "analysis_core.py",
            )
        ),
        *[oracle / n for n in ("tile_oracle.py", "visual_oracle.py")],
        *[
            root / "tests" / "acceptance" / n
            for n in ("native_gui_probe.py", "visual_probe.py", "isolated_win32.py")
        ],
    ]
    manifest = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sourcefiles}
    jsonfile(
        a.out / "plan.json",
        {
            "plan": plan,
            "started_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "driver_and_oracle_sources_sha256": manifest,
            "args": {
                k: str(v) if isinstance(v, Path) else v for k, v in vars(a).items()
            },
            "seed": a.seed,
            "ordering": "random base plus rotation; when repeats < number of configurations this is an incomplete block, not fully balanced",
        },
    )
    results = []
    stopped = False
    for n, key, profile in plan:
        if (a.out / "STOP_AFTER_TRIAL").exists():
            stopped = True
            print("Stopping before next process: STOP_AFTER_TRIAL", flush=True)
            break
        mode, req = key.split("-")
        folder = a.out / f"{n:02d}-{key}-{profile}"
        try:
            print("start", folder, flush=True)
            trial(a, mode, req, n, folder, exes[mode], dll, profile)
            r = from_dir(folder)
        except Exception as exc:  # noqa: BLE001 -- preserve failed trial evidence and continue a planned block
            r = {
                "mode": mode,
                "trial": n,
                "valid_cell_operations": False,
                "comparison_eligible": False,
                "errors": [str(exc)],
                "exception": traceback.format_exc(),
            }
        folder.mkdir(exist_ok=True)
        jsonfile(folder / "report.json", r)
        results.append(r)
        print(
            "verified cells:",
            r["valid_cell_operations"],
            "backend:",
            r.get("actual_backend"),
            "errors:",
            r["errors"][:3],
            flush=True,
        )
    jsonfile(
        a.out / "matrix.json",
        comparison(results)
        | {
            "planned_trials": len(plan),
            "completed_trials": len(results),
            "stopped_after_trial": stopped,
        },
    )
    return (
        0
        if not stopped
        and len(results) == len(plan)
        and all(r.get("all_required_workloads_verified", False) for r in results)
        else 2
    )


if __name__ == "__main__":
    raise SystemExit(main())
