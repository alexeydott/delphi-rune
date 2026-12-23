"""Short hardware/backend and idle check; no performance benchmarking or global input."""
from pathlib import Path
import argparse, csv, ctypes as C, hashlib, json, re, sys, time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--mode", choices=("cpu", "auto", "gpu"), required=True)
    parser.add_argument("--require-hardware", action="store_true")
    parser.add_argument("--helpers", type=Path, help="Directory containing the Win32 acceptance helpers.")
    args = parser.parse_args()
    sys.dont_write_bytecode = True
    from repo_paths import acceptance_helpers
    sys.path.insert(0, str(acceptance_helpers(args.helpers)))
    exe = args.exe.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    import native_gui_probe as ng
    from isolated_win32 import TestDesktop
    pat = re.compile(r"^Road Signs - Native Rune \| (?P<backend>[^|]+) \| FPS \(drawn\): (?P<fps>\d+) \| frames: (?P<total>\d+)$")
    trace = out / "drawn.csv"
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        prev = win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win, exe, "Road Signs - Native Rune", out / "other-cwd",
                         ["--" + args.mode, "--trace", str(trace)], metric_suffix=True) as d:
                d.start()
                def wait_settled(min_total):
                    limit = time.monotonic() + 15
                    while time.monotonic() < limit:
                        title = win.title(d.hwnd)
                        m = pat.fullmatch(title)
                        if (m and m['backend'] not in ("Unknown renderer", "Starting") and
                            (not args.require_hardware or m['backend'].startswith("GPU ")) and
                            int(m['fps']) == 0 and int(m['total']) >= min_total):
                            time.sleep(.4)
                            if title == win.title(d.hwnd):
                                return m['backend'], int(m['total'])
                        time.sleep(.08)
                    raise RuntimeError(f"No settled expected renderer: {win.title(d.hwnd)!r}")
                backend, before = wait_settled(1)
                d.resize(900, 600)
                _, after = wait_settled(before + 1)
                d.close()
        finally:
            win.set_dpi(prev)
    with trace.open(encoding="utf-8") as f:
        rows = list(csv.reader(f))
    totals = [int(x[2]) for x in rows if x[0] == "drawn"]
    if totals != list(range(1, len(totals)+1)) or after > len(totals):
        raise RuntimeError("actual draw trace and title disagree")
    report = {"exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
              "requested": args.mode, "actual_backend": backend, "idle_fps": 0,
              "frames_before_resize": before, "frames_after_resize": after, "total_drawn": len(totals)}
    (out / "result.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
