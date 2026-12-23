"""Exercise authored LCL projection input constraints and real standalone X11 close votes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "tests" / "acceptance"))
from LinuxRibbonX11 import Window


def read_state(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}


def run(args):
    exe, lib, out = args.exe.resolve(strict=True), args.lib.resolve(strict=True), args.out.resolve()
    if not args.private_xvfb:
        out.mkdir(parents=True, exist_ok=False)
        env = {k: v for k, v in os.environ.items() if k not in (
            "DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SESSION_BUS_PID")}
        return subprocess.call(["xvfb-run", "-a", "-s", "-screen 0 1280x825x24 -dpi 96",
                                "dbus-run-session", "--", sys.executable, "-B", str(Path(__file__).resolve()),
                                "--private-xvfb", "--exe", str(exe), "--lib", str(lib), "--out", str(out)], env=env)
    if os.environ.get("WAYLAND_DISPLAY") or not re.fullmatch(r":\d+(?:\.0)?", os.environ.get("DISPLAY", "")):
        raise ValueError("The projection close probe requires its own Xvfb display")
    env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(lib))
    result = subprocess.run([str(exe), "--self-test"], env=env, capture_output=True, text=True, timeout=30)
    if result.returncode or not re.search(r"PASS [1-9]\d* LCL projection interaction assertions", result.stdout):
        raise RuntimeError(result.stdout + result.stderr)
    digest = hashlib.sha256()
    with lib.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    report = {"self_test": result.stdout.strip(), "library_sha256": digest.hexdigest()}
    for mode in ("close", "retired-close", "dispose-during-close"):
        case = out / mode
        case.mkdir()
        state = case / "state.json"
        with Window(exe, ["--" + mode, str(case)], "LCL projection close policy", lib, case) as window:
            def snapshot():
                return read_state(state)
            def received(n):
                observed = snapshot()
                return observed if observed.get("owner") == n else None
            initial = window.wait(lambda: received(0), "initial close policy state")
            assert initial["owner"] == initial["source"] == 0 and not initial["form_visible"]
            replies = []
            attempts = 3 if mode == "close" else 2
            for n in range(1, attempts):
                window.request_close()
                s = window.wait(lambda: received(n), "veto from captured policy after close request")
                assert not s["form_visible"] and s["close_body_calls"] == 0, s
                assert s["source"] == (n if mode == "close" else 0 if mode == "retired-close" else 1), s
                assert s["form_alive"] == (mode == "close") and window.window() == window.xid, s
                replies.append(s)
            window.request_close()
            assert window.proc.wait(10) == 0, window.log.read_text()
            accepted = snapshot()
            assert accepted["source"] == (3 if mode == "close" else 0 if mode == "retired-close" else 1), accepted
            assert accepted["owner"] == attempts and accepted["form_alive"] == (mode == "close") and not accepted["form_visible"], accepted
            replies.append(accepted)
            report[mode] = replies
    report["status"] = "PASS"
    (out / "receipt.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(report["self_test"] + "; three real close-policy scenarios passed")
    return 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--exe", type=Path, required=True)
    ap.add_argument("--lib", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True, help="new directory for this run")
    ap.add_argument("--private-xvfb", action="store_true", help=argparse.SUPPRESS)
    raise SystemExit(run(ap.parse_args()))